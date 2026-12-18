/**
 * 核心三选一面板（复刻原版 render.lua drawCoreSelectModal 1641-2492 / config.lua ui.coreSelect）。
 * 全屏遮罩 + 三张翻卷卡（悬浮上浮 / 描边 / 拒绝抖动）+ 重抽按钮（文字 + essence 图标 + 价格）+ 关闭按钮。
 * 只负责自身界面与输入；场景节点、字体、货币显示等公共服务由宿主 Main 提供。
 */
import {
    Color, Label, Node, Rect, RichText, Size, Sprite, SpriteFrame, Texture2D, UITransform, resources,
} from 'cc';
import type { Main } from '../Main';
import { LUA_W, LUA_H } from './Layout';
import { t, tf, coreDisplayName, coreDisplayDesc, coreDisplayTrigger } from '../Model/Language';
import {
    getCore, CORE_TEXT_EN, CORE_RARITY_EN, CORE_ICON_FILE,
} from '../Model/Config/CoreData';
import { gameManager } from '../Manager/GameManager';
import { coreSystem } from '../Game/Systems/CoreSystem';

/** 核心三选一卡牌视图（render.lua drawCoreSelectModal） */
interface CoreCardView {
    root: Node;                 // 卡牌容器：顶端锚点，含翻卷抖动 / 悬浮上浮 / 拒绝抖动
    frame: Sprite;              // scrollscreenani 6 帧 94x133（scale 2）
    outlineNodes: Node[];       // 悬浮描边（8 向剪影副本，默认隐藏）
    outlineFrame: Sprite[];     // 与 frame 同步的副本 Sprite
    content: Node;              // 图标 + 文案（动画结束后才显示）
    icon: Sprite;
    name: Label;
    rarity: Label;
    desc: RichText;
    durLabel: Label;
    durValue: Label;
    baseX: number;              // 卡牌左上角（Lua 坐标）
    baseY: number;
}

export class CoreSelectView {
    private cards: CoreCardView[] = [];
    private cardStart: number[] = [-1, -1, -1];   // 相对本面板打开时刻的动画起点
    private cardFrame: number[] = [1, 1, 1];
    private cardDone: boolean[] = [false, false, false];
    private hoverU: number[] = [0, 0, 0];
    private denyWhich = -1;
    private denyT = 0;
    private rerollDenyT = 0;
    private animT = 0;
    private btnRoot: Node | null = null;
    private btnFrame: Sprite | null = null;
    private btnOutline: Sprite[] = [];
    private btnOutlineNodes: Node[] = [];
    private btnLift = 0;
    private btnLabel: Label | null = null;
    private btnPrice: Label | null = null;
    private btnIcon: Sprite | null = null;
    private btnIconFrame: SpriteFrame | null = null;
    private scrollFrames: SpriteFrame[] = [];
    private iconFrames: Record<string, SpriteFrame> = {};
    private btnFrameData: SpriteFrame | null = null;
    private essenceFrame: SpriteFrame | null = null;

    // ---- 核心选择倒计时（main.lua L1415-1427：5/10/10/15/15/15/20/20/25 旋） ----
    private countdown = 5;
    private selections = 0;
    /** 待弹出标志：宿主 update 在空闲时检查后调用 open() */
    pending = false;
    /** 核心三选一 reroll 费用：每波从 1 开始，每次重抽 +1（原版 L18334-18365） */
    private rerollCost = 1;

    msgLabel: Label | null = null;
    names: Label[] = [];
    descs: Label[] = [];

    constructor(private readonly main: Main) {}

    // config.lua ui.coreSelect：scale=2 / gap=8 / yOffsetPx=-30 / 0.07s 每帧；
    // scrollscreenani 6 帧 94x133 → 单卡 188x266；三卡总宽 580 居中 x=30/226/422，
    // y=floor((360-266)/2)-30=17；左→中→右依次翻卷（各帧期间 1px 抖动）。
    // 卡面内容（全部像素单位，卡内左上原点）：pad 16；图标 32 居中 y+50；名称 y+25；
    // 稀有度 y+110；描述 x+28 y+120 宽 110 行距 4；触发信息 y+220。
    // 底部按钮 corescrollbutton 34x18 scale2，距卡底 20，非详情模式只有 REROLL。
    build(): void {
        const panel = this.main.systemPanels['CoreSelectPanel'];
        if (!panel) return;
        for (const c of panel.children.slice()) c.active = false;

        // 全屏 0.65 黑遮罩（同时拦截点击，避免穿透到下层老虎机）
        const dimRoot = this.main.makeUINode(panel, 'coreDim', LUA_W, LUA_H, 0, 0);
        dimRoot.on(Node.EventType.TOUCH_END, (e: any) => { if (e) e.propagationStopped = true; });
        const dim = this.main.makeUISprite(dimRoot, 'coreDimFill', LUA_W, LUA_H, 0, 0);
        dim.spriteFrame = this.main.whiteFrame;
        dim.color = new Color(0, 0, 0, 166);   // 0.65 * 255

        const FW = 94, FH = 133, SCALE = 2, CW = FW * SCALE, CH = FH * SCALE, GAP = 8;
        const totalW = CW * 3 + GAP * 2;                       // 580
        const cx = Math.floor((LUA_W - totalW) / 2 + 0.5);     // 30
        let cy = Math.floor((LUA_H - CH) / 2 + 0.5);           // 47
        cy += -30;                                             // yOffsetPx → 17

        const mkLabel = (parent: Node, nm: string, w: number, h: number, x: number, y: number,
            size: number, color: Color): Label => {
            const n = this.main.makeUINode(parent, nm, w, h, x, y);
            n.getComponent(UITransform)!.setAnchorPoint(0, 1);
            const lb = n.addComponent(Label);
            lb.fontSize = size;
            lb.lineHeight = size + 2;
            lb.color = color;
            lb.horizontalAlign = Label.HorizontalAlign.CENTER;
            lb.overflow = Label.Overflow.CLAMP;
            if (this.main.pixelFont) this.main.setUiFontLb(lb);
            return lb;
        };

        this.cards = [];
        for (let i = 0; i < 3; i++) {
            const bx = cx + i * (CW + GAP);
            const root = this.main.makeUINode(panel, 'coreCardRoot' + i, CW, CH,
                bx - LUA_W / 2, LUA_H / 2 - cy);
            root.getComponent(UITransform)!.setAnchorPoint(0, 1);

            // 悬浮描边：8 向剪影副本（原版 shader outline radius 2px）
            const outlineNodes: Node[] = [];
            const outlineFrame: Sprite[] = [];
            const offs: number[][] = [[-2, 0], [2, 0], [0, -2], [0, 2], [-2, -2], [2, -2], [-2, 2], [2, 2]];
            for (let k = 0; k < offs.length; k++) {
                const on = this.main.makeUISprite(root, 'coreOutline' + k, FW, FH, offs[k][0], offs[k][1]);
                on.node.getComponent(UITransform)!.setAnchorPoint(0, 1);
                on.node.setScale(SCALE, SCALE, 1);
                on.color = new Color(237, 230, 243, 255);
                on.node.active = false;
                outlineNodes.push(on.node);
                outlineFrame.push(on);
            }

            const frame = this.main.makeUISprite(root, 'coreFrame', FW, FH, 0, 0);
            frame.node.getComponent(UITransform)!.setAnchorPoint(0, 1);
            frame.node.setScale(SCALE, SCALE, 1);
            frame.sizeMode = Sprite.SizeMode.CUSTOM;

            const content = this.main.makeUINode(root, 'coreContent', CW, CH, 0, 0);
            content.getComponent(UITransform)!.setAnchorPoint(0, 1);
            content.active = false;

            const icon = this.main.makeUISprite(content, 'coreIcon', 32, 32, (CW - 32) / 2, -66);
            icon.node.getComponent(UITransform)!.setAnchorPoint(0, 1);
            icon.node.active = false;

            // 名称 y=innerY(16)+25=41，居中，色 #6C4C2B
            const name = mkLabel(content, 'coreName', CW, 12, 2, -41, 10, new Color(108, 76, 43, 255));
            // 稀有度 y=110（boxY+110），填充 #2E2A24，描边取稀有度色
            const rarity = mkLabel(content, 'coreRarity', CW, 12, 0, -110, 10, new Color(46, 42, 36, 255));
            rarity.enableOutline = true;
            rarity.outlineWidth = 1;

            // 描述 x=28 y=innerY+120=136，宽 110，数字紫色 #704CB4
            const descN = this.main.makeUINode(content, 'coreDesc', 110, 90, 28, -136);
            descN.getComponent(UITransform)!.setAnchorPoint(0, 1);
            const desc = descN.addComponent(RichText);
            desc.fontSize = 10;
            desc.lineHeight = 14;
            desc.maxWidth = 110;
            desc.fontColor = new Color(46, 42, 36, 255);
            desc.horizontalAlign = RichText.HorizontalAlign.LEFT;
            desc.verticalAlign = RichText.VerticalAlign.TOP;
            this.main.setUiFontRt(desc);

            // 触发行 y=220：标签 #8A7A5F + 值 #4F4537，整体居中（宽度在 refresh 里量）
            const durLabel = mkLabel(content, 'coreDurLabel', 60, 12, 2, -220, 10, new Color(138, 122, 95, 255));
            durLabel.horizontalAlign = Label.HorizontalAlign.LEFT;
            durLabel.overflow = Label.Overflow.NONE;
            const durValue = mkLabel(content, 'coreDurValue', 120, 12, 2, -220, 10, new Color(79, 69, 55, 255));
            durValue.horizontalAlign = Label.HorizontalAlign.LEFT;
            durValue.overflow = Label.Overflow.NONE;

            root.on(Node.EventType.TOUCH_END, (e: any) => {
                if (e) e.propagationStopped = true;
                this.onCardClick(i);
            });

            this.cards.push({
                root, frame, outlineNodes, outlineFrame, content, icon, name, rarity, desc,
                durLabel, durValue, baseX: bx, baseY: cy,
            });
        }

        // 重抽按钮：只有 REROLL（原版非详情模式单按钮居中）
        const bw = 34 * 2, bh = 18 * 2;
        const btnRoot = this.main.makeUINode(panel, 'coreRerollBtn', bw, bh,
            (LUA_W - bw) / 2 - LUA_W / 2, LUA_H / 2 - (cy + CH + 20));
        btnRoot.getComponent(UITransform)!.setAnchorPoint(0, 1);
        this.btnRoot = btnRoot;
        this.btnOutline = [];
        this.btnOutlineNodes = [];
        for (let k = 0; k < 8; k++) {
            const o = this.main.makeUISprite(btnRoot, 'coreBtnOutline' + k, 34, 18, 0, 0);
            o.node.getComponent(UITransform)!.setAnchorPoint(0, 1);
            o.node.setScale(2, 2, 1);
            o.color = new Color(237, 230, 243, 255);
            o.node.active = false;
            this.btnOutlineNodes.push(o.node);
            this.btnOutline.push(o);
        }
        const btnFrame = this.main.makeUISprite(btnRoot, 'coreBtnFrame', 34, 18, 0, 0);
        btnFrame.node.getComponent(UITransform)!.setAnchorPoint(0, 1);
        btnFrame.node.setScale(2, 2, 1);
        this.btnFrame = btnFrame;
        this.btnLabel = mkLabel(btnRoot, 'coreBtnLabel', 30, 12, 0, -10, 10, new Color(31, 31, 31, 255));
        this.btnLabel.horizontalAlign = Label.HorizontalAlign.LEFT;
        this.btnLabel.overflow = Label.Overflow.NONE;
        const iconSpr = this.main.makeUISprite(btnRoot, 'coreBtnIcon', 10, 10, 0, -14);
        iconSpr.node.getComponent(UITransform)!.setAnchorPoint(0, 1);
        iconSpr.node.active = false;
        this.btnIcon = iconSpr;
        this.btnPrice = mkLabel(btnRoot, 'coreBtnPrice', 24, 12, 0, -10, 10, new Color(31, 31, 31, 255));
        this.btnPrice.horizontalAlign = Label.HorizontalAlign.LEFT;
        this.btnPrice.overflow = Label.Overflow.NONE;
        btnRoot.on(Node.EventType.TOUCH_END, (e: any) => {
            if (e) e.propagationStopped = true;
            this.main.playClip('click');
            this.onReroll();
        });

        // 关闭按钮（右上角 X）：自动弹出的三选一必须始终有退出路径，
        // 否则点击被未知层挡住时整个流程卡死（旧场景 core_back 节点已被本视图隐藏，绑定失效）
        const closeBtn = this.main.makeUISprite(panel, 'coreClose', 22, 22, LUA_W / 2 - 24, LUA_H / 2 - 24);
        closeBtn.spriteFrame = this.main.whiteFrame;
        closeBtn.color = new Color(58, 48, 44, 255);
        closeBtn.node.on(Node.EventType.TOUCH_END, (e: any) => {
            if (e) e.propagationStopped = true;
            this.main.playClip('click');
            this.onBack();
        });
        const closeX = this.main.makeMenuLabel(panel, 'coreCloseX', 'X', LUA_W / 2 - 24, LUA_H / 2 - 24, 12);
        closeX.color = new Color(235, 228, 220, 255);

        // 素材：翻卷序列帧 + 按钮底 + essence 图标
        resources.load('textures/orig/background/button/scrollscreenani/spriteFrame', SpriteFrame,
            (err, f) => {
                if (err || !f || !f.texture) return;
                f.texture.setFilters(Texture2D.Filter.NEAREST, Texture2D.Filter.NEAREST);
                this.scrollFrames = [];
                for (let i = 0; i < 6; i++) {
                    const sf = new SpriteFrame();
                    sf.texture = f.texture;
                    sf.rect = new Rect(i * 94, 0, 94, 133);
                    this.scrollFrames.push(sf);
                }
                for (let i = 0; i < this.cards.length; i++) {
                    this.cards[i].frame.spriteFrame = this.scrollFrames[0];
                    for (const o of this.cards[i].outlineFrame) o.spriteFrame = this.scrollFrames[0];
                }
            });
        resources.load('textures/orig/background/button/corescrollbutton/spriteFrame', SpriteFrame,
            (err, f) => {
                if (err || !f) return;
                if (f.texture) f.texture.setFilters(Texture2D.Filter.NEAREST, Texture2D.Filter.NEAREST);
                this.btnFrameData = this.main.cleanFrame(f);
                if (this.btnFrame) this.btnFrame.spriteFrame = this.btnFrameData;
                for (const o of this.btnOutline) o.spriteFrame = this.btnFrameData;
            });
        resources.load('textures/orig/icons/tooltip/essence/spriteFrame', SpriteFrame, (err, f) => {
            if (err || !f) return;
            if (f.texture) f.texture.setFilters(Texture2D.Filter.NEAREST, Texture2D.Filter.NEAREST);
            this.essenceFrame = this.main.cleanFrame(f);
        });

        this.refresh();
    }

    /** 核心图标按 id 从原版素材加载（先 spriteFrame，失败再退回 texture 重建） */
    private loadIcon(id: string, cb: (sf: SpriteFrame) => void): void {
        const key = String(id);
        const cached = this.iconFrames[key];
        if (cached) { cb(cached); return; }
        const file = CORE_ICON_FILE[key];
        if (!file) return;
        const base = 'textures/orig/icons/relics icon/core icons/' + file;
        resources.load(base + '/spriteFrame', SpriteFrame, (err, f) => {
            if (!err && f) {
                if (f.texture) f.texture.setFilters(Texture2D.Filter.NEAREST, Texture2D.Filter.NEAREST);
                const sf = this.main.cleanFrame(f);
                this.iconFrames[key] = sf;
                cb(sf);
                return;
            }
            resources.load(base + '/texture', Texture2D, (e2, tex) => {
                if (e2 || !tex) return;
                tex.setFilters(Texture2D.Filter.NEAREST, Texture2D.Filter.NEAREST);
                const sf = new SpriteFrame();
                sf.texture = tex;
                sf.rect = new Rect(0, 0, tex.width, tex.height);
                sf.originalSize = new Size(tex.width, tex.height);
                this.iconFrames[key] = sf;
                cb(sf);
            });
        });
    }

    /** 把 {essence.png} 等内联图标占位替换成英文单词（Cocos 文本无内联图标） */
    private descText(desc: string): string {
        return String(desc || '')
            .replace(/\{essence\.png\}/g, 'Essence')
            .replace(/\{gold\.png\}/g, 'Gold')
            .replace(/\{pwr\.png\}/g, 'Power')
            .replace(/\{joker_tooltip\.png\}/g, 'Joker')
            .replace(/\{[^}]*\}/g, '')
            .replace(/\s+/g, ' ')
            .trim();
    }

    /** 数字高亮为紫色（#704CB4），其余为基础色 #2E2A24 */
    private descRich(desc: string): string {
        const text = this.descText(desc);
        const esc = text.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;');
        // 空格放进着色段内：RichText 会吞掉标签前的空格，否则 "contains 4" 会粘成 "contains4"
        return esc.replace(/(\s?[+\-]?\d[\d,.]*%?)/g, '<color=#704CB4>$1</color>');
    }

    /** 按当前 offers 刷新三张卡的文字 / 图标 / 按钮价格 */
    refresh(): void {
        for (let i = 0; i < 3; i++) {
            const v = this.cards[i];
            if (!v) continue;
            const offer = coreSystem.offers[i];
            const def = offer ? getCore(offer.id) : undefined;
            if (!def) {
                v.name.string = '';
                v.rarity.string = '';
                v.desc.string = '';
                v.durLabel.string = '';
                v.durValue.string = '';
                v.icon.node.active = false;
                continue;
            }
            const en = CORE_TEXT_EN[def.key];
            const rar = CORE_RARITY_EN[def.rarity] || CORE_RARITY_EN.C;
            v.name.string = coreDisplayName(def.key, en ? en.name : this.main.displayName(def.name));
            v.rarity.string = t(rar.label);
            v.rarity.outlineColor = new Color(rar.color[0], rar.color[1], rar.color[2], 255);
            v.desc.string = this.descRich(coreDisplayDesc(def.key, en ? en.desc : def.desc));
            v.durLabel.string = t('ui_use');
            v.durValue.string = coreDisplayTrigger(def.key,
                en ? en.trigger : (def.triggerText || t('passive_label')));
            v.icon.node.active = true;
            this.loadIcon(def.id, (sf) => {
                const cur = coreSystem.offers[i];
                if (cur && cur.id === def.id) v.icon.spriteFrame = sf;
            });
        }

        // 按钮价格（原版 drawRerollLabel：文字 + essence 图标 + 数字，整体居中）
        const cost = Math.max(0, Math.floor(this.rerollCost));
        if (this.btnLabel) this.btnLabel.string = t('ui_reroll');
        if (this.btnPrice) this.btnPrice.string = String(cost);
        if (this.btnLabel) this.btnLabel.updateRenderData(true);
        if (this.btnPrice) this.btnPrice.updateRenderData(true);
        const tw = this.btnLabel ? this.btnLabel.node.getComponent(UITransform)!.contentSize.width : 0;
        const pw = this.btnPrice ? this.btnPrice.node.getComponent(UITransform)!.contentSize.width : 0;
        const gap = 4;
        const iconW = this.essenceFrame ? 10 : 0;
        const total = tw + gap + iconW + (iconW > 0 ? 3 : 0) + pw;
        const startX = (68 - total) / 2;
        if (this.btnLabel) this.btnLabel.node.setPosition(startX, -12, 0);
        if (this.btnIcon) {
            this.btnIcon.node.active = !!this.essenceFrame;
            if (this.essenceFrame) this.btnIcon.spriteFrame = this.essenceFrame;
            this.btnIcon.node.setPosition(startX + tw + gap, -13, 0);
        }
        if (this.btnPrice) {
            const poor = gameManager.jungsu < cost;
            this.btnPrice.node.setPosition(startX + tw + gap + iconW + (iconW > 0 ? 3 : 0), -12, 0);
            this.btnPrice.color = poor ? new Color(138, 46, 51, 255) : new Color(31, 31, 31, 255);
        }
    }

    // ---- 核心三选一 ----
    /** 原版 getCoreSpinIntervalForOrder：{5,10,10,15,15,15,20,20}，之后 25 */
    private intervalFor(order: number): number {
        const table = [5, 10, 10, 15, 15, 15, 20, 20];
        const i = Math.max(1, Math.floor(Number(order) || 1));
        return table[i - 1] || 25;
    }

    /** 每次 spinStart 扣 1；归零后置 pending，由 update 在空闲时弹核心三选一 */
    tick(): void {
        if (this.pending) return;
        this.countdown -= 1;
        if (this.countdown <= 0) this.pending = true;
    }

    open(): void {
        this.pending = false;
        coreSystem.open();
        this.resetCards();
        if (this.msgLabel) this.msgLabel.string = '';
        this.main.showScreen('CoreSelectPanel');
        this.refresh();
    }

    /** 重置三张卡的翻卷动画状态（打开 / 重抽共用） */
    resetCards(): void {
        this.animT = 0;
        this.denyWhich = -1;
        this.denyT = 0;
        this.rerollDenyT = 0;
        for (let i = 0; i < 3; i++) {
            this.cardStart[i] = i === 0 ? 0 : -1;
            this.cardFrame[i] = 1;
            this.cardDone[i] = false;
            this.hoverU[i] = 0;
            const v = this.cards[i];
            if (!v) continue;
            v.content.active = false;
            for (const o of v.outlineNodes) o.active = false;
            if (this.scrollFrames.length > 0) v.frame.spriteFrame = this.scrollFrames[0];
        }
    }

    /** 新开局重置：倒计时 / 已选次数 / 待弹出 / 重抽费（顺序与原 Main 一致） */
    resetRun(): void {
        this.countdown = 5;
        this.selections = 0;
        this.pending = false;
        this.rerollCost = 1;
    }

    /** 每波重抽费回到 1 */
    resetRerollCost(): void {
        this.rerollCost = 1;
    }

    /** 三选一逐帧：依次翻卷 + 1px 抖动、悬浮上浮 10px + 描边、核心满 8 个时拒绝抖动 */
    update(dt: number): void {
        this.animT += dt;
        const t = this.animT;
        const SPEED = 0.07;                 // config.lua animationFrameSec
        const FRAMES = 6;
        const SALT = [0.61, 1.73, 2.47];
        // 左卡先翻；左卡完成才开始中卡；中卡完成才启动右卡
        if (this.cardStart[1] < 0 && this.cardDone[0]) this.cardStart[1] = t;
        if (this.cardStart[2] < 0 && this.cardDone[1]) this.cardStart[2] = t;

        const mx = this.main.shop.mouseX, my = this.main.shop.mouseY;
        const lx = mx + LUA_W / 2;          // 换回原版 Lua 坐标做命中
        const ly = LUA_H / 2 - my;
        const maxCap = 8;                   // ui.coreCountDisplay.max

        for (let i = 0; i < 3; i++) {
            const v = this.cards[i];
            if (!v) continue;
            const st = this.cardStart[i];
            if (st < 0) {
                this.cardDone[i] = false;
                continue;
            }
            const el = Math.max(0, t - st);
            const f = Math.min(FRAMES, Math.floor(el / SPEED) + 1);
            const wasDone = this.cardDone[i];
            this.cardFrame[i] = f;
            this.cardDone[i] = f >= FRAMES;
            if (this.scrollFrames.length >= FRAMES) {
                v.frame.spriteFrame = this.scrollFrames[f - 1];
                for (const o of v.outlineFrame) o.spriteFrame = this.scrollFrames[f - 1];
            }
            v.content.active = this.cardDone[i];
            // 翻卷完成的那一帧才做文本量宽（内容节点此前 inactive，无法排版）
            if (!wasDone && this.cardDone[i]) this.layoutDur(i);

            // 悬浮判定（完成 + 未满核心；进入内缩 6px / 离开外扩 2px）
            const CW = 188, CH = 266;
            let hovered = false;
            if (this.cardDone[i] && coreSystem.owned.length < maxCap) {
                const was = this.hoverU[i] > 0.5;
                const inset = was ? -2 : 6;
                hovered = lx >= v.baseX + inset && lx < v.baseX + CW - inset
                    && ly >= v.baseY + inset && ly < v.baseY + CH - inset;
            }
            const targetU = (hovered && this.cardDone[i]) ? 1 : 0;
            this.hoverU[i] += (targetU - this.hoverU[i]) * 0.25;
            const u = this.hoverU[i];

            // 翻卷期间 1px 自然抖动（整像素量化）
            let ox = 0, oy = 0;
            if (st >= 0 && !this.cardDone[i]) {
                ox = Math.round(Math.sin(2 * Math.PI * 2.2 * t + SALT[i]));
                oy = Math.round(Math.sin(2 * Math.PI * 3.3 * t + SALT[i] * 0.7));
            }
            // 满核心点击拒绝抖动（dur 0.35 / amp 3 / freq 14，随时间衰减）
            if (this.denyWhich === i && this.denyT > 0) {
                const dEl = t - this.denyT;
                if (dEl <= 0.35) {
                    const amp = 3 * (1 - dEl / 0.35);
                    ox += Math.round(Math.sin(2 * Math.PI * 14 * dEl) * amp);
                } else {
                    this.denyWhich = -1;
                }
            }
            const lift = Math.round(10 * u);   // config.lua hover.liftPx = 10
            v.root.setPosition(v.baseX + ox - LUA_W / 2, (LUA_H / 2 - (v.baseY + oy)) + lift, 0);
            const showOutline = u > 0.01;
            for (const o of v.outlineNodes) o.active = showOutline;

            // 悬浮描边位置跟随（8 向 2px）
            const offs: number[][] = [[-2, 0], [2, 0], [0, -2], [0, 2], [-2, -2], [2, -2], [-2, 2], [2, 2]];
            for (let k = 0; k < v.outlineNodes.length && k < offs.length; k++) {
                v.outlineNodes[k].setPosition(offs[k][0], offs[k][1], 0);
            }
        }

        // ---- 重抽按钮：悬浮上浮 4px + 描边 + 精气不足红色脉冲 ----
        if (this.btnRoot) {
            const bx = 286, by = this.cards.length > 0 ? (this.cards[0].baseY + 266 + 20) : 303;
            const bw = 68, bh = 36;
            const hov = coreSystem.owned.length < maxCap
                && lx >= bx + 6 && lx < bx + bw - 6 && ly >= by + 6 && ly < by + bh - 6;
            this.btnLift += ((hov ? 1 : 0) - this.btnLift) * 0.25;
            const lift = Math.round(4 * this.btnLift);
            this.btnRoot.setPosition(bx - LUA_W / 2, (LUA_H / 2 - by) + lift, 0);
            const showOutline = this.btnLift > 0.01;
            const offs: number[][] = [[-2, 0], [2, 0], [0, -2], [0, 2], [-2, -2], [2, -2], [-2, 2], [2, 2]];
            for (let k = 0; k < this.btnOutlineNodes.length; k++) {
                this.btnOutlineNodes[k].active = showOutline;
                if (k < offs.length) this.btnOutlineNodes[k].setPosition(offs[k][0], offs[k][1], 0);
            }
            // 价格：贫穷即红；点击未能支付时 0.35s 红色脉冲
            if (this.btnPrice) {
                const cost = Math.max(0, Math.floor(this.rerollCost));
                const poor = gameManager.jungsu < cost;
                let col = poor ? new Color(138, 46, 51, 255) : new Color(31, 31, 31, 255);
                if (this.rerollDenyT > 0) {
                    const dEl = t - this.rerollDenyT;
                    if (dEl <= 0.35) {
                        const p = (0.35 - dEl) / 0.35;
                        col = new Color(Math.floor((0.54 + 0.22 * p) * 255), 46, 51, 255);
                    } else {
                        this.rerollDenyT = 0;
                    }
                }
                this.btnPrice.color = col;
            }
        }
    }

    /** 触发行 "Use: <值>" 整体居中（内容节点 active 后量宽） */
    private layoutDur(i: number): void {
        const v = this.cards[i];
        if (!v) return;
        v.durLabel.updateRenderData(true);
        v.durValue.updateRenderData(true);
        const lw = v.durLabel.node.getComponent(UITransform)!.contentSize.width;
        const vw = v.durValue.node.getComponent(UITransform)!.contentSize.width;
        v.durLabel.node.setPosition(94 - (lw + vw) / 2, -220, 0);
        v.durValue.node.setPosition(94 - (lw + vw) / 2 + lw, -220, 0);
    }

    /** 卡片点击：仅完成态可点；核心满 8 个时只抖动 */
    private onCardClick(i: number): void {
        // 防重入 / 防陈旧事件：面板已关（或刚被本次点击关闭）时忽略后续 TOUCH_END
        if (this.main.activePanel !== 'CoreSelectPanel') return;
        if (!this.cardDone[i]) return;
        if (coreSystem.owned.length >= 8) {
            this.denyWhich = i;
            this.denyT = this.animT;
            return;
        }
        this.main.playClip('click');
        this.onPick(i);
    }

    // ================= 外部按钮回调 =================
    onPick(i: number): void {
        const r = coreSystem.select(i);
        if (!r.ok) return;
        coreSystem.close();
        this.main.showScreen(null);
        // 选择成功：按已选次数重置倒计时（原版 resetCoreSpinCountdownAfterSelection）
        this.selections += 1;
        this.countdown = this.intervalFor(this.selections + 1);
        this.rerollCost = 1;            // 原版选择后 _coreSelectRerollCost = nil
        const def = r.offer ? getCore(r.offer.id) : undefined;
        const en = def ? CORE_TEXT_EN[def.key] : undefined;
        const nm = def ? coreDisplayName(def.key, en ? en.name : this.main.displayName(r.offer ? r.offer.name : '')) : '';
        this.main.toast(tf('ui_core_picked', nm), new Color(180, 220, 240, 255));
    }

    onReroll(): void {
        if (coreSystem.offers.length === 0) return;
        const cost = Math.max(0, Math.floor(this.rerollCost));
        if (gameManager.jungsu < cost || !gameManager.spendJungsu(cost)) {
            this.rerollDenyT = this.animT;
            return;
        }
        if (!coreSystem.rerollPaid()) return;
        this.rerollCost = cost + 1;
        this.main.hud.refreshExtras();
        this.resetCards();                  // 原版：重抽后重播翻卷动画
        this.refresh();
    }

    onBack(): void {
        coreSystem.close();
        this.main.showScreen(null);
        // 手动关闭视为放弃本次核心：重置倒计时，避免 countdown 残留 ≤0
        // 导致下一次 spin 结束后立刻重新弹出（旧实现关了又弹，玩家以为关不掉）
        this.countdown = this.intervalFor(this.selections + 1);
    }
}
