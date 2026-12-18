/**
 * 单位吸收（合并 / 印记选择）模式视图（复刻原版 imprint.lua 3341-4054 印记槽面板 +
 * tooltip.lua 4707-5333 悬停说明 + config.lua ui.imprintPanel / ui.battle.absorb +
 * main.lua 15098-15128 slotOverBlink 超容量提示）。
 * 只负责确认面板、行列表、悬浮说明、超容量提示与吸收模式开关的界面/输入；
 * 战场槽位、场景节点、字体、音效等公共服务由宿主 Main 提供。
 */
import {
    Color, Graphics, Label, Node, Sprite, SpriteFrame, Texture2D, UITransform, UIOpacity, resources,
} from 'cc';
import type { Main } from '../Main';
import { LUA_W, LUA_H } from './Layout';
import { rosterSystem } from '../Game/Battle/RosterSystem';
import { gameManager } from '../Manager/GameManager';
import { getMark } from '../Game/Marks/MarkRegistry';
import { tutorialSystem, STEP as TUTORIAL_STEP } from '../Game/Systems/TutorialSystem';
import {
    t, tf, classDisplayName, imprintDisplayName, imprintShortDesc, imprintDesc,
} from '../Model/Language';

// 吸收预览面板（原版 imprint.lua 3341-4054 + config.lua ui.imprintPanel）：
// slotX=15 / slotY=96 / slotBg offset(4,11) / Imprintslot 152x46 / slotGap=-1
// → 行左上角 Lua (16,88)，行距 45；转 Cocos 后行中心 x=-228、首行 y=69。
const ABSORB_ROW_X = -228, ABSORB_ROW_TOP = 69, ABSORB_ROW_PITCH = 45;
const ABSORB_ICON_X = -295;                          // 图标中心（Lua 25，图标 14x14：floor(18*0.8)）
const ABSORB_ICON_SIZE = 14;
const ABSORB_TEXT_X = -270, ABSORB_TEXT_W = 103;      // 名称左缘（Lua 50 = slotX 12 + iconW 32 + 6）
const ABSORB_DESC_X = -270, ABSORB_DESC_W = 103;      // 描述左缘同名称，宽度到槽内右缘
const ABSORB_BTN_X = -135;                           // 行内动作按钮中心（Lua 185）
/** 印记 id → icons/imprinticons 里的贴图（原版命名：稀有度数字+英文名） */
const IMPRINT_ICON_FILE: Record<string, string> = {
    amplify: '01Amplify', brace: '01Brace', diffusion: '01Diffusion', fortify: '01Fortify',
    overdrive: '01Overdrive', pierce: '01Pierce', relentless: '01Relentless', volley: '01Volley',
    bash: '02Bash', blind: '02Blind', block: '02Block', knockback: '02Knockback',
    lifesteal: '02Lifesteal', poison: '02Poison',
    chain: '03Chain', chill: '03Chill', enlarge: '03Enlarge', execute: '03Execute',
    fear: '03Fear', self_destruct: '03SelfDestruct',
    annihilation: '04Annihilation', earthquake: '04Earthquake', meteor: '04Meteor',
    panther_fury: '04PantherFury', revival: '04Revival', shadow_clone: '04ShadowClone',
    colossus_descent: '05ColossusDescent', majesty: '05Majesty', overlord: '05Overlord',
    ruin: '05Ruin', timeless: '05Timeless', undying_soul: '05UndyingSoul',
};
/** 原版 getRomanNumeral：印记等级用罗马数字显示 */
const ROMAN_LEVEL = ['', 'I', 'II', 'III', 'IV', 'V', 'VI'];
/**
 * 印记槽按稀有度换色：原版 imprint.lua 260-400 用 3 组调色板重映射 shader
 * （advanced/rare/legendary 各一条，distance<0.05 的浮点容差匹配）。
 * Cocos 侧离线生成等价贴图（同一套容差），文件名追加稀有度后缀。
 * prism 是随时间流动的彩虹箔 shader，静态贴图无法等价，暂时保留原色。
 */
const IMPRINT_SLOT_TINT: Record<string, string> = {
    advanced: 'Imprintslot_advanced',
    rare: 'Imprintslot_rare',
    legendary: 'Imprintslot_legendary',
};

export class AbsorbView {
    private toggleCd = 0;
    /** 吸收模式战场紫色描边层（View/FiremanButton.build() 建节点后写入） */
    borderGfx: Graphics | null = null;
    private glowT = 0;
    /** 吸收预览/选择界面（原版 absorb preview + imprint modal） */
    confirmRoot: Node | null = null;
    private confirmPrompt: Label | null = null;
    private slotNodes: Node[] = [];
    private slotLabels: Label[] = [];
    /** 每行：印记图标 / 描述 / 行内动作按钮（原版 icon + desc + upgrade|confirm|change） */
    private slotIcons: Sprite[] = [];
    private slotIconId: string[] = ['', '', '', '', ''];
    private slotDescs: Label[] = [];
    private actionBtns: Sprite[] = [];
    /** 战场上方「获得印记」预览卡（Imprintgainbackground + Imprintslot + 图标/名称/描述） */
    private incomingSlot: Node | null = null;
    private incomingIcon: Sprite | null = null;
    private incomingName: Label | null = null;
    private incomingDesc: Label | null = null;
    private incomingIconId = '';
    private confirmYes: Node | null = null;
    /** 面板左上角：吸收者头像 / 名称 / 吸收 LV（原版 imprint.lua 2433-2625） */
    private headIcon: Sprite | null = null;
    private headName: Label | null = null;
    private headLv: Label | null = null;
    /** 面板整体淡入（0.18s） */
    private panelOpacity: UIOpacity | null = null;
    /** 印记槽行容器（悬停缩放 / 弹入 impact / 浮动 float 的整体变换节点） */
    private rowRoots: Node[] = [];
    private rowBaseY: number[] = [];
    private rowScale: number[] = [1, 1, 1, 1, 1];
    private rowImpact: number[] = [0, 0, 0, 0, 0];
    private rowFloat: number[] = [0, 0, 0, 0, 0];
    /** 悬停 tooltip（原版 tooltip.lua drawImprintSlotTooltip：黑底 0.95 + 0.14s 淡入 + 6px 上浮） */
    private tipRoot: Node | null = null;
    private tipOpacity: UIOpacity | null = null;
    private tipGfx: Graphics | null = null;
    private tipText: Label | null = null;
    private tipKey = '';
    private tipT = 0;
    /** 运行时按需加载的原版贴图缓存（印记图标等） */
    private origFrameCache: Record<string, SpriteFrame> = {};
    private slotBgPending: Record<string, boolean> = {};
    private convertNode: Node | null = null;
    private convertLabel: Label | null = null;
    private yesLabel: Label | null = null;
    private previewInfo: any = null;
    private choiceSlot = 1;
    private choiceConvert = false;
    private pending: { absorber: any; victim: any; absorberIdx: number; victimIdx: number } | null = null;

    // ================= 超员反馈（main.lua 15098-15128 slotOverBlink） =================
    // 原版没有硬性上限：超过 5+升级加成 → 顶栏数字变红 + slotbackground 红色闪烁
    // （2.2Hz，alpha 0.20~0.65）+ 首次超员自动开启吸收模式。不阻止开战。
    private overCapBlinkT = 0;
    private overCapActive = false;

    constructor(private readonly main: Main) {}

    /** 吸收确认界面：messagewindow + 是/否（运行时浮层，与火焰人按钮同一套运行时 UI） */
    build(): void {
        const root = this.main.makeUINode(this.main.content as Node, 'absorbConfirm', LUA_W, LUA_H, 0, 0);
        root.active = false;
        this.confirmRoot = root;
        this.panelOpacity = root.addComponent(UIOpacity);
        this.panelOpacity.opacity = 255;
        // 全屏拦截层（挡住底下的拖拽 / 点击）
        const dim = this.main.makeUISprite(root, 'absorbDim', LUA_W, LUA_H, 0, 0);
        dim.spriteFrame = this.main.whiteFrame;
        dim.color = new Color(0, 0, 0, 150);
        dim.node.on(Node.EventType.TOUCH_END, (e: any) => { if (e) e.propagationStopped = true; });
        // 原版吸收/印记面板底图（Imprintbackground 640x360），不是自绘色块
        const bg = this.main.makeUISprite(root, 'absorbBg', LUA_W, LUA_H, 0, 0);
        this.main.loadOrigFrame(bg, 'textures/orig/background/mainbackground/Imprintbackground');

        // 原版面板没有居中标题：顶部留给战场侧「获得印记」预览卡
        // 左上角：吸收者头像（1.5x）+ 名称 + 吸收 LV（原版 name(24,26) / absorbLv(26,65)）
        const headIcon = this.main.makeUISprite(root, 'absorbHeadIcon', 48, 48, -277, 135);
        headIcon.spriteFrame = null;
        this.headIcon = headIcon;
        this.headName = this.main.makeLabelBox(root, 'absorbHeadName', -251, 147, 150, 16, 12);
        this.headLv = this.main.makeLabelBox(root, 'absorbHeadLv', -299, 120, 210, 14, 11);

        // 5 行印记槽（原版 imprint.lua 3341-4054）：每行「图标 + 名称·罗马等级 + 简述 + 行内动作按钮」
        // 槽底/图标/文字放进行容器（悬停 1.15 缩放、弹入 impact、浮动 float 整体做变换）；
        // 行内动作按钮留在容器外（原版按钮独立缩放，只跟随 floatY 平移）。
        for (let i = 0; i < 5; i++) {
            const y = ABSORB_ROW_TOP - i * ABSORB_ROW_PITCH;
            const rowRoot = this.main.makeUINode(root, 'absorbRow' + i, 152, 46, ABSORB_ROW_X, y);
            const row = this.main.makeUISprite(rowRoot, 'absorbSlot' + i, 152, 46, 0, 0);
            this.main.loadOrigFrame(row, 'textures/orig/background/mainbackground/Imprintslot');
            row.node.on(Node.EventType.TOUCH_END, (e: any) => {
                if (e) e.propagationStopped = true;
                if (!this.previewInfo || !this.previewInfo.needsChoice) return;
                this.choiceSlot = i + 1;
                this.choiceConvert = false;
                this.refresh();
            });
            // 图标 32x32（原版 icons/imprinticons 原生尺寸，图标宽决定文字起始 X）
            const icon = this.main.makeUISprite(rowRoot, 'absorbSlotIcon' + i, ABSORB_ICON_SIZE, ABSORB_ICON_SIZE,
                ABSORB_ICON_X - ABSORB_ROW_X, 0);
            icon.node.active = false;
            // 名称（黄色）与简述（灰）都在图标右侧，左对齐
            const name = this.main.makeLabelBox(rowRoot, 'absorbSlotLabel' + i,
                ABSORB_TEXT_X - ABSORB_ROW_X, 7, ABSORB_TEXT_W, 11, 11);
            const desc = this.main.makeLabelBox(rowRoot, 'absorbSlotDesc' + i,
                ABSORB_DESC_X - ABSORB_ROW_X, -8, ABSORB_DESC_W, 16, 8);
            desc.enableWrapText = true;
            // 行内动作按钮（imprintupgrade / imprintconfirm / imprintchange，40x46）
            const btn = this.main.makeUISprite(root, 'absorbAction' + i, 40, 46, ABSORB_BTN_X, y);
            btn.node.active = false;
            btn.node.on(Node.EventType.TOUCH_END, (e: any) => {
                if (e) e.propagationStopped = true;
                this.choiceSlot = i + 1;
                this.choiceConvert = false;
                this.resolveAbsorbConfirm(true);
            });
            this.rowRoots.push(rowRoot);
            this.rowBaseY.push(y);
            this.slotNodes.push(row.node);
            this.slotLabels.push(name);
            this.slotDescs.push(desc);
            this.slotIcons.push(icon);
            this.actionBtns.push(btn);
        }

        // 战场上方「获得印记」预览卡：Imprintgainbackground(170x80) 作底 + Imprintslot(152x46)
        const inBg = this.main.makeUISprite(root, 'absorbIncomingBg', 170, 80, 88, 127);
        this.main.loadOrigFrame(inBg, 'textures/orig/background/mainbackground/Imprintgainbackground');
        const inSlot = this.main.makeUISprite(root, 'absorbIncoming', 152, 46, 88, 117);
        this.main.loadOrigFrame(inSlot, 'textures/orig/background/mainbackground/Imprintslot');
        const inIcon = this.main.makeUISprite(root, 'absorbIncomingIcon', 32, 32, 33, 117);
        inIcon.node.active = false;
        const inName = this.main.makeLabelBox(root, 'absorbIncomingName', 50, 125, 103, 11, 11);
        const inDesc = this.main.makeLabelBox(root, 'absorbIncomingDesc', 50, 110, 103, 16, 8);
        inDesc.enableWrapText = true;
        this.incomingSlot = inSlot.node;
        this.incomingIcon = inIcon;
        this.incomingName = inName;
        this.incomingDesc = inDesc;

        // 说明文案（面板底部中央，不遮挡预览卡与按钮）
        const info = this.main.makeMenuLabel(root, 'absorbInfo', '', 88, -150, 9);
        info.node.getComponent(UITransform)!.setContentSize(300, 30);
        info.lineHeight = 11;
        info.color = new Color(240, 234, 214, 255);
        this.confirmPrompt = info;

        // 按钮（原版 drawBattlefieldPreview：预览卡下方竖排、与卡同宽 168x24）
        // 确认（插入/升级/保留当前槽）——之前缺这个按钮，普通吸收根本没法完成
        const yes = this.main.makeUISprite(root, 'absorbYes', 168, 24, 88, 82);
        this.main.loadOrigFrame(yes, 'textures/orig/background/button/cancelbutton');
        yes.node.on(Node.EventType.TOUCH_END, (e: any) => {
            if (e) e.propagationStopped = true;
            this.resolveAbsorbConfirm(true);
        });
        this.yesLabel = this.main.makeMenuLabel(root, 'absorbYesLabel', '', 88, 82, 9);

        const chg = this.main.makeUISprite(root, 'absorbConvert', 168, 24, 88, 54);
        this.main.loadOrigFrame(chg, 'textures/orig/background/button/cancelbutton');
        chg.node.on(Node.EventType.TOUCH_END, (e: any) => {
            if (e) e.propagationStopped = true;
            // 原版「转换」是即时动作：把印记转换成吸收等级（不留二次确认，否则点了像没反应）
            this.choiceConvert = true;
            this.choiceSlot = 0;
            this.resolveAbsorbConfirm(true);
        });
        this.convertNode = chg.node;
        const chgLb = this.main.makeMenuLabel(root, 'absorbConvertLabel', '', 88, 54, 9);
        chgLb.color = new Color(210, 235, 210, 255);
        this.convertLabel = chgLb;

        const no = this.main.makeUISprite(root, 'absorbNo', 168, 24, 88, 26);
        this.main.loadOrigFrame(no, 'textures/orig/background/button/cancelbutton');
        no.node.on(Node.EventType.TOUCH_END, (e: any) => {
            if (e) e.propagationStopped = true;
            this.resolveAbsorbConfirm(false);
        });

        // 悬停 tooltip（原版 tooltip.lua 4707-5333：悬停印记槽时在槽下方弹出完整描述）
        const tip = this.main.makeUINode(root, 'absorbTooltip', 172, 40, 0, 0);
        tip.active = false;
        this.tipRoot = tip;
        this.tipOpacity = tip.addComponent(UIOpacity);
        this.tipGfx = this.main.makeUINode(tip, 'absorbTooltipBox', LUA_W, LUA_H, 0, 0).addComponent(Graphics);
        const tipTextN = this.main.makeUINode(tip, 'absorbTooltipText', 162, 10, 0, 0);
        tipTextN.getComponent(UITransform)!.setAnchorPoint(0, 1);
        const tipLb = tipTextN.addComponent(Label);
        tipLb.string = '';
        tipLb.fontSize = 9;
        tipLb.lineHeight = 14;                 // 原版 fh(≈9) + lineSpacing 5
        tipLb.color = new Color(230, 230, 230, 255);
        tipLb.horizontalAlign = Label.HorizontalAlign.LEFT;
        tipLb.verticalAlign = Label.VerticalAlign.TOP;
        tipLb.overflow = Label.Overflow.NONE;  // 按内容自动撑高，box 高度据此计算
        tipLb.enableWrapText = true;
        if (this.main.pixelFont) this.main.setUiFontLb(tipLb);
        this.tipText = tipLb;

        root.setSiblingIndex((this.main.content as Node).children.length - 1);
    }

    /** id → 印记图标（原版 icons/imprinticons/0X<EnglishName>.png） */
    private imprintIconFrame(id: string): SpriteFrame | null {
        const file = IMPRINT_ICON_FILE[id];
        return file ? this.origFrameCache['icon:' + file] || null : null;
    }

    private ensureImprintIcon(id: string): void {
        const file = IMPRINT_ICON_FILE[id];
        if (!file) return;
        const key = 'icon:' + file;
        if (this.origFrameCache[key]) return;
        resources.load('textures/orig/icons/imprinticons/' + file + '/spriteFrame', SpriteFrame,
            (err: any, f: any) => {
                if (err || !f) return;
                if (f.texture) f.texture.setFilters(Texture2D.Filter.NEAREST, Texture2D.Filter.NEAREST);
                this.origFrameCache[key] = this.main.cleanFrame(f);
                if (this.confirmRoot && this.confirmRoot.active) this.refresh();
            });
    }

    /** 印记槽底图（Imprintslot / 按稀有度换色版本），按文件名缓存，缺帧时返回 null 保持原贴图 */
    private slotBgFrame(file: string): SpriteFrame | null {
        const key = 'slotbg:' + file;
        const cached = this.origFrameCache[key];
        if (cached) return cached;
        if (this.slotBgPending[key]) return null;
        this.slotBgPending[key] = true;
        resources.load('textures/orig/background/mainbackground/' + file + '/spriteFrame', SpriteFrame,
            (err: any, f: any) => {
                this.slotBgPending[key] = false;
                if (err || !f) return;
                if (f.texture) f.texture.setFilters(Texture2D.Filter.NEAREST, Texture2D.Filter.NEAREST);
                this.origFrameCache[key] = this.main.cleanFrame(f);
                if (this.confirmRoot && this.confirmRoot.active) this.refresh();
            });
        return null;
    }

    /**
     * 印记槽动效（原版 imprint.lua 2174-2183 / 3361-3369）：
     *   悬停 → 1.15 缩放（每帧 lerp dt*12）；impact 弹入每帧 -dt*3，最终 scale += impact*0.1；
     *   floatOffsets 以 exp(-dt*10) 回零（新印记落位时从 -8 上浮）。
     * 行内动作按钮不跟缩放（原版按钮独立变换），只跟随 floatY。
     */
    private updateRows(dt: number): void {
        const pv: any = this.previewInfo;
        if (!pv) return;
        const pending = this.pending;
        const mine: any[] = (pending && pending.absorber && Array.isArray(pending.absorber.imprints))
            ? pending.absorber.imprints : [];
        const maxSlots = Math.max(1, Math.min(5, Number(pv.maxSlots) || 1));
        const mx = this.main.shop.mouseX, my = this.main.shop.mouseY;
        let hover = -1;
        for (let i = 0; i < 5; i++) {
            const rowY = this.rowBaseY[i];
            if (rowY === undefined) continue;
            const locked = i >= maxSlots;
            // 原版只对「未锁定且非空」的槽做悬停判定
            const hv = !locked && !!mine[i]
                && mx >= ABSORB_ROW_X - 76 && mx <= ABSORB_ROW_X + 76
                && my >= rowY - 23 && my <= rowY + 23;
            if (hv) hover = i;
            const target = hv ? 1.15 : 1.0;
            this.rowScale[i] += (target - this.rowScale[i]) * Math.min(1, dt * 12);
            if (this.rowImpact[i] > 0) {
                this.rowImpact[i] = Math.max(0, this.rowImpact[i] - dt * 3);
            }
            if (this.rowFloat[i] !== 0) {
                this.rowFloat[i] *= Math.exp(-dt * 10);
                if (Math.abs(this.rowFloat[i]) < 0.1) this.rowFloat[i] = 0;
            }
            const sc = this.rowScale[i] + this.rowImpact[i] * 0.1;
            const fy = this.rowFloat[i];      // Lua 系：负值 = 上浮
            const rowRoot = this.rowRoots[i];
            if (rowRoot) {
                rowRoot.setScale(sc, sc, 1);
                rowRoot.setPosition(ABSORB_ROW_X, rowY - fy, 0);
            }
            const btn = this.actionBtns[i];
            if (btn) btn.node.setPosition(ABSORB_BTN_X, rowY - fy, 0);
        }
        this.updateTooltip(dt, hover);
    }

    /**
     * 悬停 tooltip（原版 tooltip.lua drawImprintSlotTooltip 4707-5333）：
     * 宽度 = 槽宽*1.15-2，位置在放大的槽下方（x+2 / y+高+4-8），0.14s easeOutCubic 淡入 + 6px 上浮，
     * 文字为印记当前等级的完整描述。
     */
    private updateTooltip(dt: number, hover: number): void {
        const root = this.tipRoot;
        const lb = this.tipText;
        const gfx = this.tipGfx;
        if (!root || !lb || !gfx) return;
        const pv: any = this.previewInfo;
        const mine: any[] = (this.pending && this.pending.absorber
            && Array.isArray(this.pending.absorber.imprints)) ? this.pending.absorber.imprints : [];
        const imp = (hover >= 0 && pv) ? mine[hover] : null;
        if (!imp) {
            if (root.active) root.active = false;
            this.tipKey = '';
            this.tipT = 0;
            return;
        }
        const id = String(imp.id || '');
        const lv = Math.max(1, Number(imp.level) || 1);
        const key = hover + '|' + id + '|' + lv;
        if (this.tipKey !== key) {
            this.tipKey = key;
            this.tipT = 0;
            const def = getMark(id);
            lb.string = imprintDesc(id, lv, def ? def.desc : '');
        }
        root.active = true;
        this.tipT += dt;
        const p = Math.min(1, this.tipT / 0.14);
        const aIn = 1 - Math.pow(1 - p, 3);
        const drift = Math.round(6 * (1 - aIn));     // 原版 appearDriftY
        if (this.tipOpacity) this.tipOpacity.opacity = Math.round(255 * aIn);

        // 槽放大后的包围盒（tooltipScale 恒为 1.15，原版 3372-3386）
        const rowY = this.rowBaseY[hover] || 0;
        const fy = this.rowFloat[hover];
        const w = Math.floor(152 * 1.15) - 2;        // 172
        let left = ABSORB_ROW_X - 76 * 1.15 + 2;
        let top = rowY - 22.45 - fy + drift;         // 槽底下方（Cocos y 向上）
        const boxH = Math.max(20, Math.ceil(lb.node.getComponent(UITransform)!.height) + 13);
        if (top - boxH < -LUA_H / 2) {
            top = rowY + 26.45 - fy + boxH + 12 + drift;   // 下方放不下 → 翻到槽上方
        }
        left = Math.max(-LUA_W / 2, Math.min(left, LUA_W / 2 - w));
        top = Math.max(-LUA_H / 2 + boxH, Math.min(top, LUA_H / 2));

        // 原版 drawPixelRoundedBox：填充 #000 0.95，6px 圆角用 2px 阶梯近似
        gfx.clear();
        gfx.fillColor = new Color(0, 0, 0, 242);
        const bottom = top - boxH;
        gfx.rect(left + 2, top - 2, w - 4, 2);
        gfx.rect(left + 1, top - 4, w - 2, 2);
        gfx.rect(left, bottom + 4, w, boxH - 8);
        gfx.rect(left + 1, bottom + 2, w - 2, 2);
        gfx.rect(left + 2, bottom, w - 4, 2);
        gfx.fill();

        lb.node.getComponent(UITransform)!.setContentSize(w - 10, lb.node.getComponent(UITransform)!.height);
        lb.node.setPosition(left + 5, top - 5, 0);
    }

    /** 拖到目标身上后先弹「吸收预览」界面：显示 LV 增量、印记处理方式，印记槽满时选槽/转换 */
    ask(absorberIdx: number, victimIdx: number): void {
        const absorber = rosterSystem.units[absorberIdx];
        const victim = rosterSystem.units[victimIdx];
        if (!absorber || !victim || absorberIdx === victimIdx) return;
        this.pending = { absorber, victim, absorberIdx, victimIdx };
        const pv = rosterSystem.previewAbsorb(absorber, victim);
        this.previewInfo = pv;
        this.choiceSlot = pv.needsChoice ? (Number(pv.slot) || 1) : pv.slot;
        this.choiceConvert = false;
        if (this.confirmRoot) this.confirmRoot.active = true;
        if (this.panelOpacity) this.panelOpacity.opacity = 0;
        // 面板重开：清掉上一轮的悬停/浮动状态；新印记落位槽做一次弹入
        // （原版 notifyAbsorb → impactScales=1.0 + floatOffsets=-8，blink 1.0s）
        for (let i = 0; i < 5; i++) {
            this.rowScale[i] = 1;
            this.rowImpact[i] = 0;
            this.rowFloat[i] = 0;
        }
        this.tipKey = '';
        this.tipT = 0;
        if (this.tipRoot) this.tipRoot.active = false;
        const landed = (pv.action === 'insert' || pv.action === 'upgrade') ? (Number(pv.slot) || 0) : 0;
        if (landed >= 1 && landed <= 5) {
            this.rowImpact[landed - 1] = 1.0;
            this.rowFloat[landed - 1] = -8;
        }
        this.refresh();
    }

    /** 刷新吸收预览面板：每行图标/名称·等级/简述/行内动作按钮 + 右上「获得印记」预览卡 */
    refresh(): void {
        const pv: any = this.previewInfo;
        if (!pv) return;
        const pending = this.pending;
        const mine: any[] = (pending && pending.absorber && Array.isArray(pending.absorber.imprints))
            ? pending.absorber.imprints : [];
        const inc = pv.incoming;
        const incId = inc ? String(inc.id || '') : '';
        const incName = inc ? imprintDisplayName(incId, String(inc.name || incId)) : '';
        const incLv = inc ? (Number(inc.level) || 1) : 1;
        const incMax = inc ? (Number(inc.maxLevel) || 5) : 5;
        if (incId) this.ensureImprintIcon(incId);
        // 动作种类（与原版 imprint.lua 3411-3427 一致）
        const actKind = pv.needsChoice ? 'replace'
            : (pv.action === 'upgrade' ? 'upgrade' : (pv.action === 'insert' ? 'insert' : pv.action));

        const maxSlots = Math.max(1, Math.min(5, Number(pv.maxSlots) || 1));

        // 左上角吸收者信息（头像 / 名称 / 吸收 LV + 本次增量）
        const absorber: any = pending ? pending.absorber : null;
        if (this.headIcon) {
            const sym = absorber ? String(absorber.symbol || '') : '';
            this.headIcon.spriteFrame = sym ? (this.main.frames[sym] || null) : null;
            this.headIcon.node.active = !!sym;
        }
        if (this.headName) {
            const role = absorber ? String(absorber.role || absorber.classKey || '') : '';
            const rk = absorber ? Math.max(1, Math.floor(Number(absorber.rank) || 1)) : 1;
            this.headName.string = role
                ? classDisplayName(role) + ' ' + (ROMAN_LEVEL[rk] || String(rk)) : '';
            this.headName.color = new Color(255, 232, 150, 255);
        }
        if (this.headLv) {
            const lv = absorber ? Math.max(1, Math.floor(Number(absorber.absorbLv) || 1)) : 1;
            const gain = Math.max(0, Math.floor(Number(pv.lvGain) || 0));
            this.headLv.string = 'LV. ' + lv + (gain > 0 ? '   +' + gain : '');
            this.headLv.color = new Color(226, 226, 226, 255);
        }

        for (let i = 0; i < this.slotNodes.length; i++) {
            const locked = i >= maxSlots;
            const imp = mine[i];
            const impId = imp ? String(imp.id || '') : '';
            if (impId) this.ensureImprintIcon(impId);
            const sel = !this.choiceConvert && pv.needsChoice && this.choiceSlot === i + 1;

            // 槽位底图：锁定行压暗（原版 0.5 灰）；未锁定按印记稀有度换色
            // （原版 3544-3591：advanced/rare/legendary 各一套调色板重映射），选中行金黄
            const rowSp = this.slotNodes[i].getComponent(Sprite);
            if (rowSp) {
                const rarity = (!locked && imp) ? String(imp.rarity || '').toLowerCase() : '';
                const fr = this.slotBgFrame(locked ? 'Imprintslot' : (IMPRINT_SLOT_TINT[rarity] || 'Imprintslot'));
                if (fr) rowSp.spriteFrame = fr;
                rowSp.color = locked ? new Color(128, 128, 128, 255)
                    : (sel ? new Color(255, 236, 176, 255) : new Color(255, 255, 255, 255));
            }

            // 图标：锁定行用 00locked（压灰），否则印记图标
            const icon = this.slotIcons[i];
            if (icon) {
                let frame: SpriteFrame | null = null;
                if (locked) {
                    if (!this.origFrameCache['icon:00locked']) {
                        resources.load('textures/orig/icons/imprinticons/00locked/spriteFrame', SpriteFrame,
                            (err: any, f: any) => {
                                if (err || !f) return;
                                if (f.texture) f.texture.setFilters(Texture2D.Filter.NEAREST, Texture2D.Filter.NEAREST);
                                this.origFrameCache['icon:00locked'] = this.main.cleanFrame(f);
                                if (this.confirmRoot && this.confirmRoot.active) this.refresh();
                            });
                    } else {
                        frame = this.origFrameCache['icon:00locked'];
                    }
                } else if (impId) {
                    frame = this.imprintIconFrame(impId);
                }
                icon.spriteFrame = frame;
                icon.node.active = !!frame;
                icon.color = locked ? new Color(128, 128, 128, 255) : new Color(255, 255, 255, 255);
            }

            // 名称：锁定 / 空槽 / 名称 + 罗马等级
            const lb = this.slotLabels[i];
            const desc = this.slotDescs[i];
            if (locked) {
                lb.string = t('ui_imprint_locked');
                lb.color = new Color(178, 178, 178, 255);
                if (desc) desc.string = '';
            } else if (imp) {
                const lv = Math.max(1, Number(imp.level) || 1);
                lb.string = imprintDisplayName(impId, String(imp.name || impId)) + ' ' + (ROMAN_LEVEL[lv] || String(lv));
                lb.color = sel ? new Color(255, 226, 130, 255) : new Color(255, 230, 128, 255);
                if (desc) {
                    // 槽内只放简述（原版 4011 imprintShortDesc），完整逐级描述在悬停 tooltip 里
                    const def = getMark(impId);
                    desc.string = imprintShortDesc(impId, def ? def.desc : '');
                    desc.color = new Color(224, 224, 224, 255);
                }
            } else {
                lb.string = t('ui_imprint_empty');
                lb.color = new Color(226, 226, 226, 255);
                if (desc) desc.string = '';
            }

            // 行内动作按钮
            const btn = this.actionBtns[i];
            if (btn) {
                let file = '';
                if (!locked) {
                    if (actKind === 'upgrade' && pv.slot === i + 1) file = 'imprintupgrade';
                    else if (actKind === 'insert' && !imp) file = 'imprintconfirm';
                    else if (actKind === 'replace' && imp) file = 'imprintchange';
                }
                btn.node.active = !!file;
                if (file) this.main.loadOrigFrame(btn, 'textures/orig/background/button/' + file);
            }
        }

        // 右上「获得印记」预览卡
        const hasInc = !!incId;
        if (this.incomingSlot) {
            this.incomingSlot.active = hasInc;
            const sp = this.incomingSlot.getComponent(Sprite);
            if (sp) {
                const rarity = hasInc ? String((inc && inc.rarity) || '').toLowerCase() : '';
                const fr = this.slotBgFrame(IMPRINT_SLOT_TINT[rarity] || 'Imprintslot');
                if (fr) sp.spriteFrame = fr;
            }
        }
        if (this.incomingIcon) {
            this.incomingIcon.node.active = hasInc;
            if (hasInc) this.incomingIcon.spriteFrame = this.imprintIconFrame(incId);
        }
        if (this.incomingName) {
            this.incomingName.node.active = hasInc;
            this.incomingName.string = hasInc
                ? incName + ' ' + (ROMAN_LEVEL[incLv] || String(incLv)) : '';
            this.incomingName.color = new Color(150, 255, 150, 255);
        }
        if (this.incomingDesc) {
            this.incomingDesc.node.active = hasInc;
            const def = hasInc ? getMark(incId) : null;
            this.incomingDesc.string = hasInc
                ? imprintDesc(incId, incLv, def ? def.desc : '') : '';
            this.incomingDesc.color = new Color(230, 230, 230, 255);
        }

        // 说明文案：吸收 LV 增量 + 印记处理方式（原版 3041-3063）
        let act = '';
        if (pv.action === 'insert') act = tf('ui_absorb_act_insert', pv.slot);
        else if (pv.action === 'upgrade') act = t('ui_absorb_act_upgrade');
        else if (pv.action === 'max') act = t('ui_absorb_act_max');
        else if (pv.action === 'replace') act = t('ui_absorb_act_replace');
        const impLine = hasInc
            ? tf('ui_absorb_imprint_line', incName + ' ' + act)
            : t('ui_absorb_no_imprint');
        let text = tf('ui_absorb_lv_line', pv.lvGain) + '\n' + impLine;
        if (this.choiceConvert && pv.convertBonus > 0) {
            text += '\n' + tf('ui_absorb_convert_on', pv.convertBonus);
        }
        if (this.confirmPrompt) this.confirmPrompt.string = text;

        // 转换按钮：印记存在且（槽位满 or 同印记已满级）时可用
        const canConvert = hasInc && (pv.needsChoice || pv.action === 'max');
        if (this.convertNode) this.convertNode.active = canConvert;
        if (this.convertLabel) {
            this.convertLabel.node.active = canConvert;
            if (canConvert) {
                this.convertLabel.string = tf('ui_absorb_convert_btn', pv.convertBonus);
                this.convertLabel.color = this.choiceConvert
                    ? new Color(255, 220, 120, 255) : new Color(200, 190, 235, 255);
            }
        }
        // 确认按钮文案随动作变化（插入 / 升级 / 替换当前槽）
        if (this.yesLabel) {
            const act = String(pv.action || 'none');
            this.yesLabel.string = act === 'replace'
                ? t('ui_absorb_act_replace') : t('ui_absorb_confirm');
            this.yesLabel.color = new Color(255, 235, 160, 255);
        }
    }

    private resolveAbsorbConfirm(yes: boolean): void {
        const pending = this.pending;
        const pv: any = this.previewInfo;
        // 需要选槽替换时，未选槽也没转成转换奖励 → 不关闭面板，等玩家点某一行的替换按钮
        if (yes && pv && pv.needsChoice && !this.choiceConvert && !(this.choiceSlot >= 1)) return;
        this.pending = null;
        this.previewInfo = null;
        if (this.confirmRoot) this.confirmRoot.active = false;
        if (!yes || !pending) return;
        const plan: { replaceSlot?: number; convert?: boolean; convertBonus?: number } = {};
        if (pv) {
            if (this.choiceConvert) {
                plan.convert = true;
                plan.convertBonus = pv.convertBonus;
            } else if (pv.needsChoice && this.choiceSlot >= 1) {
                plan.replaceSlot = this.choiceSlot;
            }
        }
        this.main.performAbsorb(pending.absorberIdx, pending.victimIdx, plan);
    }

    /** Esc 关闭吸收面板：等价于点「否」（宿主 View/PauseOverlayView.onEsc 调用） */
    cancel(): void {
        this.resolveAbsorbConfirm(false);
    }

    /** 火焰人按钮（原版 main.lua 19207 fireman）：点击切换吸收模式 */
    toggleMode(): void {
        if (!this.main.battlefield.canPrepDrag() || this.toggleCd > 0) return;
        this.main.absorbMode = !this.main.absorbMode;
        this.toggleCd = 0.5;
        this.main.fireman.setAnim(this.main.absorbMode ? 'on' : 'off');
        this.main.playClip('absorb');
        this.main.toast(this.main.absorbMode ? t('ui_absorb_mode_on') : t('ui_absorb_mode_off'),
            new Color(200, 170, 240, 255));
        if (!this.main.absorbMode && this.main.battlefield.dragIndex >= 0) {
            this.main.battlefield.onAllyDragCancel(this.main.battlefield.dragIndex);
        }
    }

    /** 每帧：吸收面板淡入 + 印记槽动效 + 吸收模式自动开启 + 火焰人动画 + 战场紫色呼吸描边 */
    updateMode(dt: number): void {
        if (this.toggleCd > 0) this.toggleCd = Math.max(0, this.toggleCd - dt);
        // 吸收面板淡入（原版从左侧滑入；这里用 0.18s 淡入近似，避免「突然切页」的临时感）
        if (this.confirmRoot && this.confirmRoot.active && this.panelOpacity) {
            const op = this.panelOpacity;
            if (op.opacity < 255) op.opacity = Math.min(255, Math.round(op.opacity + dt * (255 / 0.18)));
        }
        // 印记槽动效：悬停缩放 / 弹入 / 浮动 / tooltip
        if (this.confirmRoot && this.confirmRoot.active) this.updateRows(dt);
        // 教程要求「拖到目标身上吸收」：这两个步骤自动打开吸收模式，否则玩家的拖拽只会移动站位
        if (tutorialSystem.isRunning()) {
            const st = tutorialSystem.getStep();
            if ((st === TUTORIAL_STEP.ABSORB_DRAG || st === TUTORIAL_STEP.FREE_ABSORB) && !this.main.absorbMode) {
                this.main.absorbMode = true;
                this.main.fireman.setAnim('onidle');
            }
        }
        // 火焰人只在准备阶段可见（战斗中/面板打开时隐藏）
        if (this.main.fireman.sprite) {
            const show = this.main.battlefield.canPrepDrag();
            if (this.main.fireman.sprite.node.active !== show) this.main.fireman.sprite.node.active = show;
            // 序列帧推进：on/off 0.10s（一次性），onidle 0.12s 循环，offidle 单帧
            if (show) this.main.fireman.tick(dt);
        }
        // 吸收模式：战场紫色呼吸描边
        const g = this.borderGfx;
        if (!g) return;
        const on = this.main.absorbMode && this.main.battlefield.canPrepDrag();
        if (!on) {
            g.clear();
            this.glowT = 0;
            return;
        }
        this.glowT += dt;
        const pulse = 0.55 + 0.35 * Math.sin(2 * Math.PI * 0.6 * this.glowT);
        const ox = this.main.bfOrigin ? this.main.bfOrigin.x : 0;
        const oy = this.main.bfOrigin ? this.main.bfOrigin.y : 0;
        const w = 380, h = 260;
        g.clear();
        g.lineWidth = 2;
        g.strokeColor = new Color(134, 75, 193, Math.round(255 * pulse));
        g.rect(ox - w / 2, oy - h / 2, w, h);
        g.stroke();
        g.lineWidth = 1;
        g.strokeColor = new Color(134, 75, 193, Math.round(120 * pulse));
        g.rect(ox - w / 2 - 3, oy - h / 2 - 3, w + 6, h + 6);
        g.stroke();
    }

    updateOverCap(dt: number): void {
        const maxv = Math.max(1, gameManager.maxUnits);
        const count = rosterSystem.units.length;
        const over = count > maxv;
        const slotBg = this.main.layerMap['slotbackground'];
        if (over) {
            this.overCapBlinkT += dt;
            if (!this.overCapActive) {
                this.overCapActive = true;
                // 首次过载自动开启吸收模式（原版 15123-15127）
                if (!this.main.absorbMode && this.main.battlefield.prepTimerCanRun()) {
                    this.main.absorbMode = true;
                    this.main.fireman.setAnim('on');
                    this.main.toast(t('ui_absorb_mode_on'), new Color(200, 170, 240, 255));
                }
            }
            const k = 0.20 + (0.65 - 0.20) * (0.5 + 0.5 * Math.sin(2 * Math.PI * 2.2 * this.overCapBlinkT));
            if (slotBg) slotBg.color = new Color(255, Math.round(255 * (1 - k)), Math.round(255 * (1 - k)), 255);
        } else if (this.overCapActive) {
            this.overCapActive = false;
            this.overCapBlinkT = 0;
            if (slotBg) slotBg.color = new Color(255, 255, 255, 255);
        }
    }
}
