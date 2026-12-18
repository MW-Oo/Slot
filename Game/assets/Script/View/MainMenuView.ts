/**
 * 主菜单（复刻原版 src/ui/mainmenu.lua drawUI / drawBackground）。
 * 背景双层视差序列帧 + logo 下落 + 石板上 PLAY/OPTION/QUIT + 底部角落三个条目 +
 * 右上角 originite + 环境尘埃。只负责自身界面与输入；场景绑定、字体、语言刷新等
 * 公共服务由宿主 Main 提供。
 */
import {
    Color, EffectAsset, Graphics, Label, Material, Node, Rect, Sprite, SpriteFrame, Texture2D,
    UIOpacity, UITransform, resources,
} from 'cc';
import type { Main } from '../Main';
import { LUA_W, LUA_H } from './Layout';
import { t } from '../Model/Language';
import { gameManager } from '../Manager/GameManager';
import { eventBus } from '../Manager/EventBus';

// ================= 主菜单背景尘埃（mainmenu.lua 300-304 / 1665-1678 / 2335-2346 / 3841-3890） =================
// 每个点 = 一个战场 texel ×2，按 360/720 换算后是 2 虚拟像素；原版用 1280×720 空间随机分布后缩到虚拟屏。
const MENU_DUST_MAX = 30;
const MENU_DUST_SIZE = 2;
const MENU_DUST_SPACE_W = 1280;
const MENU_DUST_SPACE_H = 720;

/**
 * 主菜单底部角落条目（mainmenu.lua 359-444 / 4172-4282）：
 * upgrade / collection / achievement 三个「图标 + 标签」整组缩放，collection/achievement 锁定灰显。
 */
interface MenuCornerEntry {
    key: string;
    labelKey: string;
    root: Node;
    icon: Sprite;
    label: Label;
    hit: Node;
    baseX: number;
    baseY: number;
    hover: boolean;
    press: boolean;
    scale: number;
    shakeT: number;
    locked: boolean;
    baseFrame: SpriteFrame | null;
    openFrame: SpriteFrame | null;
    hintAlpha: number;
    hintGfx: Graphics | null;
    hintLabel: Label | null;
}

/** 主菜单背景尘埃（mainmenu.lua 1665-1678 / 2335-2346 / 3841-3890） */
interface MenuDustMote {
    x: number;
    y: number;
    glow: boolean;
    phase: number;
    speedX: number;
    speedY: number;
    alpha: number;
    t: number;
    cells: {
        node: Node;
        sprite: Sprite;
        color: Color;
        copy: number;
        ox: number;
        oy: number;
        kind: number;
    }[];
}

export class MainMenuView {
    private unitsSprite: Sprite | null = null;
    private goblinsSprite: Sprite | null = null;
    private unitsFrames: SpriteFrame[] = [];
    private goblinFrames: SpriteFrame[] = [];
    private unitsT = 0;
    private unitsIdx = 0;
    private goblinsT = 0;
    private goblinIdx = 0;
    private logoNode: Node | null = null;
    private logoBaseY = 0;
    private logoDropT = 0;
    private amountLabel: Label | null = null;
    /** 底部角落三枚条目（upgrade / collection / achievement） */
    private corners: MenuCornerEntry[] = [];
    private dustMotes: MenuDustMote[] = [];
    /** 主菜单调试开关：开启后每局初始金币 / 精气 = 99999 */
    private testGoldOn = false;
    private testLabel: Label | null = null;
    private sprites: Record<string, Sprite> = {};

    constructor(private readonly main: Main) {}

    // ================= 构建 =================
    // 原版主菜单是像素画合成：units-sheet(左 353×286) + goblins-sheet(右 166×286) 组成 519×286
    // 等比铺满 640×360 的动态背景；logo 160×60 放大 2.3 顶部居中；中间石板上三枚按钮贴图
    // PLAY/OPTION/QUIT（各 *2）；底部角落三个 32×32 图标 + 英文标签；右上角 originite 货币。
    // 场景里的占位节点全部隐藏，改由本方法按原版坐标重建（Cocos 坐标 = lua - 中心）。
    build(): void {
        const menu = this.main.systemPanels['MainMenu'];
        if (!menu) return;
        // 隐藏场景占位 UI（保留节点避免影响其它绑定）
        for (let i = 0; i < menu.children.length; i++) menu.children[i].active = false;

        // 背景等比：scale = max(640/519, 360/286) = 360/286
        const scale = 360 / 286;

        // 全屏点击拦截（避免穿透到下层老虎机 / 摇杆）
        const blocker = this.main.makeUINode(menu, 'menuBlocker', LUA_W, LUA_H, 0, 0);
        blocker.on(Node.EventType.TOUCH_END, (e: any) => { if (e) e.propagationStopped = true; });

        // 全屏不透明底：即使背景贴图有透明边，也不会透出下层游戏画面
        const backdrop = this.main.makeUISprite(menu, 'menuBackdrop', LUA_W, LUA_H, 0, 0);
        if (this.main.whiteFrame) backdrop.spriteFrame = this.main.whiteFrame;
        backdrop.color = new Color(16, 13, 20, 255);

        // 统一用「自然尺寸 + scale」：避免 sizeMode 在某些情况下把节点重置成贴图原尺寸导致背景铺不满
        const put = (key: string, name: string, nw: number, nh: number, x: number, y: number, s: number): Sprite => {
            const sp = this.main.makeUISprite(menu, name, nw, nh, x, y);
            sp.node.setScale(s, s, 1);
            this.sprites[key] = sp;
            return sp;
        };
        this.unitsSprite = put('bgUnits', 'menuBgUnits', 353, 286, -104, 0, scale);
        this.goblinsSprite = put('bgGoblins', 'menuBgGoblins', 166, 286, 223, 0, scale);

        // 云影 + 区域暗角（原版 menuBgShadowShader 只作用在背景图层上）
        resources.load('effects/menu-bg-shadow', EffectAsset, (err, eff) => {
            if (err || !eff) return;
            for (const sp of [this.unitsSprite, this.goblinsSprite]) {
                if (!sp) continue;
                const mat = new Material();
                mat.initialize({ effectAsset: eff });
                sp.customMaterial = mat;
            }
        });
        // 环境尘埃（原版 drawMainMenuDustOverlay：additive 光点簇 + 单像素浮尘）
        this.buildMenuDust(menu);

        this.logoNode = put('logo', 'menuLogo', 160, 60, 0, 95, 2.3).node;
        this.logoBaseY = 95;

        put('plate', 'menuPlate', 150, 133, 0, -17, 1);
        put('play', 'menuPlay', 45, 12, 0, 20, 2);
        put('option', 'menuOption', 62, 15, 0, -17, 2);
        put('quit', 'menuQuit', 42, 13, 0, -54, 2);

        // 底部角落条目（mainmenu.lua 4172-4282）：图标 + 标签整组缩放；
        // collection / achievement 在原版恒为锁定态（M.collectionLocked/achievementLocked = true），
        // 灰显 0.55、悬停弹「完整版中可用」提示、点击只抖不打开。—— 原版没有对应界面，别自行补。
        this.makeMenuCornerEntry(menu, 'upgrade', 'menuUpgrade', 'Upgrade', 'ui_upgrade', -62, -118, false);
        this.makeMenuCornerEntry(menu, 'collection', 'menuCollection', 'Collection', 'menu_collection', 4, -118, true);
        this.makeMenuCornerEntry(menu, 'achievement', 'menuAchievement', 'Achievement', 'menu_achievement', 66, -118, true);

        put('originite', 'menuOriginite', 16, 16, 272, 148, 1.5);
        this.amountLabel = this.main.makeMenuLabel(menu, 'menuAmount', '0', 300, 148, 11);
        this.amountLabel.horizontalAlign = Label.HorizontalAlign.RIGHT;
        this.amountLabel.node.getComponent(UITransform)!.setAnchorPoint(1, 0.5);

        // 交互：PLAY→选关；OPTION→设置；QUIT→无（网页端不可退出）
        this.bindMenuButton('play', () => { this.main.showScreen('StageSelect'); this.main.hud.refreshStageInfo(); });
        this.bindMenuButton('option', () => this.main.settings.open());
        this.bindMenuButton('quit', () => { /* 原版退出确认，网页端忽略 */ });

        // 测试开关：初始金币/精气 99999（点击切换，仅本次运行有效）
        const testLb = this.main.makeMenuLabel(menu, 'menuTestGold', 'TEST 99999: OFF', -300, 166, 10);
        testLb.node.getComponent(UITransform)!.setContentSize(160, 14);
        testLb.horizontalAlign = Label.HorizontalAlign.LEFT;
        testLb.node.getComponent(UITransform)!.setAnchorPoint(0, 0.5);
        testLb.node.setPosition(-300, 166, 0);
        testLb.color = new Color(150, 150, 160, 255);
        testLb.node.on(Node.EventType.TOUCH_END, (e: any) => {
            if (e) e.propagationStopped = true;
            this.testGoldOn = !this.testGoldOn;
            testLb.string = 'TEST 99999: ' + (this.testGoldOn ? 'ON' : 'OFF');
            testLb.color = this.testGoldOn ? new Color(140, 230, 150, 255) : new Color(150, 150, 160, 255);
            if (this.testGoldOn) this.applyTestGold();
        });
        this.testLabel = testLb;
        this.refreshMainMenuAmount();
        // 保证主菜单在 Content 最上层，避免 SysBar / HudExtras 透出
        if (menu.parent) menu.setSiblingIndex(menu.parent.children.length - 1);
    }

    /** 原版素材：背景 units/goblins 序列帧 + logo + 按钮贴图 + 角落图标（由 Main.loadAssets 调用） */
    loadAssets(): void {
        resources.load('textures/orig/mainmenu/mainbackground/units-sheet/spriteFrame', SpriteFrame, (err, f) => {
            if (err || !f || !f.texture) return;
            f.texture.setFilters(Texture2D.Filter.NEAREST, Texture2D.Filter.NEAREST);
            this.unitsFrames = [];
            for (let i = 0; i < 9; i++) {
                const sf = new SpriteFrame();
                sf.texture = f.texture;
                sf.rect = new Rect(i * 353, 0, 353, 286);
                this.unitsFrames.push(sf);
            }
            if (this.unitsSprite) this.unitsSprite.spriteFrame = this.unitsFrames[0];
        });
        resources.load('textures/orig/mainmenu/mainbackground/goblins-sheet/spriteFrame', SpriteFrame, (err, f) => {
            if (err || !f || !f.texture) return;
            f.texture.setFilters(Texture2D.Filter.NEAREST, Texture2D.Filter.NEAREST);
            this.goblinFrames = [];
            for (let i = 0; i < 9; i++) {
                const sf = new SpriteFrame();
                sf.texture = f.texture;
                sf.rect = new Rect(i * 166, 0, 166, 286);
                this.goblinFrames.push(sf);
            }
            if (this.goblinsSprite) this.goblinsSprite.spriteFrame = this.goblinFrames[0];
        });
        const menuTex: [string, (sf: SpriteFrame) => void][] = [
            ['textures/orig/mainmenu/logo', (sf) => { if (this.logoNode) this.logoNode.getComponent(Sprite)!.spriteFrame = sf; }],
            ['textures/orig/mainmenu/menubuttonbackground', (sf) => this.setMenuSprite('plate', sf)],
            ['textures/orig/mainmenu/playbutton', (sf) => this.setMenuSprite('play', sf)],
            ['textures/orig/mainmenu/optionbutton', (sf) => this.setMenuSprite('option', sf)],
            ['textures/orig/mainmenu/quitbutton', (sf) => this.setMenuSprite('quit', sf)],
            ['textures/orig/icons/menu/upgrade', (sf) => this.setMenuSprite('upgrade', sf)],
            ['textures/orig/icons/menu/collection', (sf) => this.setMenuSprite('collection', sf)],
            ['textures/orig/icons/menu/achievement', (sf) => this.setMenuSprite('achievement', sf)],
            ['textures/orig/icons/menu/originite', (sf) => this.setMenuSprite('originite', sf)],
        ];
        for (const pair of menuTex) {
            resources.load(pair[0] + '/spriteFrame', SpriteFrame, (err, f) => {
                if (err || !f) return;
                if (f.texture) f.texture.setFilters(Texture2D.Filter.NEAREST, Texture2D.Filter.NEAREST);
                pair[1](this.main.cleanFrame(f));
            });
        }
        // 图鉴条目悬停/按下换用打开态图标（原版 collectionopen.png）
        resources.load('textures/orig/icons/menu/collectionopen/spriteFrame', SpriteFrame, (err, f) => {
            if (err || !f) return;
            if (f.texture) f.texture.setFilters(Texture2D.Filter.NEAREST, Texture2D.Filter.NEAREST);
            const sf = this.main.cleanFrame(f);
            for (const entry of this.corners) {
                if (entry.key === 'collection') entry.openFrame = sf;
            }
        });
    }

    private setMenuSprite(key: string, sf: SpriteFrame): void {
        const sp = this.sprites[key];
        if (sp) sp.spriteFrame = sf;
        for (const entry of this.corners) {
            if (entry.key === key) entry.baseFrame = sf;
        }
    }

    private bindMenuButton(key: string, cb: () => void): void {
        const sp = this.sprites[key];
        if (!sp) return;
        const n = sp.node;
        n.on(Node.EventType.TOUCH_END, (e: any) => {
            if (e) e.propagationStopped = true;
            this.main.playClip('click');
            cb();
        });
        const base = n.scale.x;
        n.on(Node.EventType.MOUSE_ENTER, () => {
            this.main.playClip('hover');
            n.setScale(base * 1.06, base * 1.06, 1);
        });
        n.on(Node.EventType.MOUSE_LEAVE, () => n.setScale(base, base, 1));
    }

    /**
     * 主菜单底部角落条目（mainmenu.lua 359-444 / 4172-4282）：
     * 图标 32×32 ×1.5 居中，标签在其下 3px（idleIconH/2 + labelGapPx）居中；
     * 整组以图标中心为原点缩放（hover 1.3/1.15、press 1.05/1.15、松开回 1）。
     * locked = 原版 M.collectionLocked / M.achievementLocked（恒 true）：整组 alpha×0.55、
     * 悬停弹「完整版中可用」提示、点击只横向抖 0.28s 不打开界面。
     */
    private makeMenuCornerEntry(menu: Node, key: string, iconKey: string, name: string,
        labelKey: string, x: number, y: number, locked: boolean): void {
        const root = this.main.makeUINode(menu, 'menuCorner' + name, 48, 63, x, y);
        const icon = this.main.makeUISprite(root, 'menuCorner' + name + 'Icon', 32, 32, 0, 0);
        icon.node.setScale(1.5, 1.5, 1);
        this.sprites[iconKey] = icon;
        const label = this.main.makeMenuLabel(root, 'menuCorner' + name + 'Label',
            t(labelKey).toUpperCase(), 0, -33, 11);
        if (locked) root.addComponent(UIOpacity).opacity = 140;   // 0.55

        // 命中框：图标顶边 → 标签底（原版 hitBlock = max(iconW,textW) × iconH+gap+labelH）
        const hit = this.main.makeUINode(root, 'menuCorner' + name + 'Hit', 48, 63, 0, 24);
        hit.getComponent(UITransform)!.setAnchorPoint(0.5, 1);

        const entry: MenuCornerEntry = {
            key, labelKey, root, icon, label, hit, baseX: x, baseY: y,
            hover: false, press: false, scale: 1, shakeT: -1, locked,
            baseFrame: null, openFrame: null, hintAlpha: 0,
            hintGfx: null, hintLabel: null,
        };
        this.corners.push(entry);
        this.resizeMenuCornerHit(entry);

        hit.on(Node.EventType.TOUCH_START, (e: any) => {
            if (e) e.propagationStopped = true;
            entry.press = true;
        });
        hit.on(Node.EventType.TOUCH_CANCEL, () => { entry.press = false; });
        hit.on(Node.EventType.TOUCH_END, (e: any) => {
            if (e) e.propagationStopped = true;
            entry.press = false;
            this.main.playClip('click');
            if (entry.locked) {
                entry.shakeT = 0;      // 原版：锁定只抖（0.28s / amp 2.5 / freq 58）
                return;
            }
            this.main.progression.openUpgrade();
        });

        if (locked) this.makeMenuCornerHint(menu, entry);
    }

    /** 命中框宽度随语言文案变化（max(图标 48, 文本宽)） */
    private resizeMenuCornerHit(entry: MenuCornerEntry): void {
        const w = Math.max(48, this.menuTextWidth(entry.label.string, 11));
        entry.hit.getComponent(UITransform)!.setContentSize(Math.ceil(w), 63);
    }

    /** 像素字体文本宽度估算（命中框 / 提示框尺寸用；CJK 全角≈字号，其余≈0.55 字号） */
    private menuTextWidth(s: string, size: number): number {
        let w = 0;
        for (let i = 0; i < s.length; i++) {
            const c = s.charCodeAt(i);
            w += c >= 0x2e80 ? size : size * 0.55;
        }
        return w;
    }

    /** 锁定提示：条目上方黑底小框（mainmenu.lua drawCornerLockedHint 2524-2569） */
    private makeMenuCornerHint(menu: Node, entry: MenuCornerEntry): void {
        const gfx = this.main.makeUINode(menu, 'menuCornerHint_' + entry.key, LUA_W, LUA_H, 0, 0)
            .addComponent(Graphics);
        entry.hintGfx = gfx;
        const n = this.main.makeUINode(menu, 'menuCornerHintText_' + entry.key, 200, 14, 0, 0);
        const lb = n.addComponent(Label);
        lb.fontSize = 11;
        lb.lineHeight = 12;
        lb.horizontalAlign = Label.HorizontalAlign.LEFT;
        lb.verticalAlign = Label.VerticalAlign.TOP;
        lb.color = new Color(242, 230, 199, 255);
        if (this.main.pixelFont) this.main.setUiFontLb(lb);
        n.getComponent(UITransform)!.setAnchorPoint(0, 1);
        entry.hintLabel = lb;
        gfx.node.active = false;
        n.active = false;
    }

    /**
     * 主菜单背景尘埃（mainmenu.lua 1665-1678 / 3841-3890）：
     * 30 个点，42% 是 3×3 additive 光点簇（中心/上下左右/斜角三层亮度），其余是单格浮尘；
     * 位置在 1280×720 空间漂移、越界回绕，绘制时 ×0.5 缩到 640×360 并横向循环补第二份。
     */
    private buildMenuDust(menu: Node): void {
        this.dustMotes = [];
        const root = this.main.makeUINode(menu, 'menuDust', LUA_W, LUA_H, 0, 0);
        const glowSprites: Sprite[] = [];
        const rnd = (): number => Math.random();
        for (let i = 0; i < MENU_DUST_MAX; i++) {
            const glow = rnd() < 0.42;
            const mote: MenuDustMote = {
                x: rnd() * MENU_DUST_SPACE_W,
                y: rnd() * MENU_DUST_SPACE_H,
                glow,
                phase: rnd() * Math.PI * 2,
                speedX: (glow ? (rnd() * 70 - 35) : (rnd() * 100 - 50)) / 10,
                speedY: (glow ? (rnd() * 30 - 15) : (rnd() * 40 - 20)) / 10,
                alpha: rnd() * 0.45 + (glow ? 0.35 : 0.22),
                t: rnd() * 100,
                cells: [],
            };
            // 原版 while(drawX < w)：startX-640 与 startX 两份
            const offs: Array<[number, number, number]> = glow
                ? [[0, 0, 0], [1, 0, 1], [-1, 0, 1], [0, 1, 1], [0, -1, 1],
                    [1, 1, 2], [-1, 1, 2], [1, -1, 2], [-1, -1, 2]]
                : [[0, 0, 0]];
            for (let copy = 0; copy < 2; copy++) {
                for (const o of offs) {
                    const n = this.main.makeUINode(root, 'dust', MENU_DUST_SIZE, MENU_DUST_SIZE, 0, 0);
                    n.getComponent(UITransform)!.setAnchorPoint(0, 1);
                    const sp = n.addComponent(Sprite);
                    sp.sizeMode = Sprite.SizeMode.CUSTOM;
                    sp.spriteFrame = this.main.whiteFrame;
                    if (glow) glowSprites.push(sp);
                    mote.cells.push({
                        node: n, sprite: sp, color: new Color(255, 255, 255, 255),
                        copy, ox: o[0], oy: o[1], kind: o[2],
                    });
                }
            }
            this.dustMotes.push(mote);
        }
        // 光点簇用加色材质（原版 blend 'add'）：effect 自带 blendState，运行时无需改 pipeline
        resources.load('effects/dust-add', EffectAsset, (err, eff) => {
            if (err || !eff) return;
            const mat = new Material();
            mat.initialize({ effectAsset: eff });
            for (const sp of glowSprites) sp.customMaterial = mat;
        });
    }

    private updateMenuDust(dt: number): void {
        if (!this.dustMotes.length) return;
        const A = MENU_DUST_SIZE;
        for (const mote of this.dustMotes) {
            mote.x += mote.speedX * dt;
            mote.y += mote.speedY * dt;
            mote.t += dt;
            if (mote.x < 0) mote.x = MENU_DUST_SPACE_W;
            else if (mote.x > MENU_DUST_SPACE_W) mote.x = 0;
            if (mote.y < 0) mote.y = MENU_DUST_SPACE_H;
            else if (mote.y > MENU_DUST_SPACE_H) mote.y = 0;

            const vx = Math.floor(mote.x);
            const vy = Math.floor(mote.y);
            const startX = (vx * 0.5) % LUA_W;
            const pY = Math.floor(vy * 0.5 + 0.5);
            const pulse = 0.52 + 0.48 * Math.sin(mote.t * 2.6 + mote.phase);
            const baseA = mote.glow ? Math.max(0.08, Math.min(1, mote.alpha * pulse)) : 0;
            const flatA = mote.glow ? 0
                : Math.max(0.06, Math.min(1, mote.alpha + Math.sin(mote.t * 2.0) * 0.1));

            for (const cell of mote.cells) {
                const dx = Math.floor(startX + cell.copy * LUA_W - LUA_W + 0.5);
                cell.node.setPosition(dx + cell.ox * A - LUA_W / 2,
                    LUA_H / 2 - (pY + cell.oy * A), 0);
                if (mote.glow) {
                    const al = cell.kind === 0 ? baseA * 0.50
                        : (cell.kind === 1 ? baseA * 0.27 : baseA * 0.13);
                    if (cell.kind === 0) { cell.color.r = 255; cell.color.g = 242; cell.color.b = 209; }
                    else if (cell.kind === 1) { cell.color.r = 255; cell.color.g = 199; cell.color.b = 107; }
                    else { cell.color.r = 255; cell.color.g = 184; cell.color.b = 97; }
                    cell.color.a = Math.round(255 * al);
                } else {
                    cell.color.r = 255; cell.color.g = 242; cell.color.b = 204;
                    cell.color.a = Math.round(255 * flatA);
                }
                cell.sprite.color = cell.color;
            }
        }
    }

    /** 每帧：角落条目缩放 / 抖动 / 打开图标 / 锁定提示（原版 updateMainMenuCornerHover + drawUI） */
    private updateMenuCorners(dt: number): void {
        // hover 判定用全局鼠标位置（等价原版 love.mousemoved），比节点 MOUSE_ENTER 更接近原版，
        // 命中框 = 图标顶边向下到标签底，随当前缩放同步放大。
        const mx = this.main.shop.mouseX;
        const my = this.main.shop.mouseY;
        const canHover = this.main.activePanel === 'MainMenu';
        for (const entry of this.corners) {
            const hw = Math.max(48, this.menuTextWidth(entry.label.string, 11)) * entry.scale;
            const hh = 63 * entry.scale;
            const top = entry.baseY + 24 * entry.scale;
            const left = entry.baseX - hw / 2;
            const hovered = canHover && mx >= left && mx <= left + hw && my <= top && my >= top - hh;
            if (hovered && !entry.hover) this.main.playClip('hover');
            entry.hover = hovered;
            const target = entry.press ? 1.05 / 1.15 : (entry.hover ? 1.3 / 1.15 : 1);
            const rate = entry.press ? 20 : (entry.hover ? 12 : 10);
            entry.scale += (target - entry.scale) * Math.min(1, dt * rate);

            let shakeX = 0;
            if (entry.shakeT >= 0) {
                entry.shakeT += dt;
                const p = Math.min(1, entry.shakeT / 0.28);
                shakeX = Math.sin(entry.shakeT * 58) * 2.5 * (1 - p);
                if (p >= 1) entry.shakeT = -1;
            }
            entry.root.setScale(entry.scale, entry.scale, 1);
            entry.root.setPosition(Math.round(entry.baseX + shakeX), entry.baseY, 0);

            // 悬停/按下换打开图标（collectionopen.png；achievementopen 原版资源缺失）
            if ((entry.hover || entry.press) && entry.openFrame) entry.icon.spriteFrame = entry.openFrame;
            else if (entry.baseFrame) entry.icon.spriteFrame = entry.baseFrame;

            const hintTarget = (entry.locked && entry.hover) ? 1 : 0;
            entry.hintAlpha += (hintTarget - entry.hintAlpha) * Math.min(1, dt * 14);
            if (entry.locked) this.drawMenuCornerHint(entry);
        }
    }

    /** 锁定提示框：宽度随文案，位于条目上方 8px，0.14s 级的 alpha 渐显由 hintAlpha 驱动 */
    private drawMenuCornerHint(entry: MenuCornerEntry): void {
        const gfx = entry.hintGfx;
        const lb = entry.hintLabel;
        if (!gfx || !lb) return;
        const a = entry.hintAlpha;
        const on = a > 0.02;
        if (gfx.node.active !== on) gfx.node.active = on;
        if (lb.node.active !== on) lb.node.active = on;
        if (!on) return;

        const hintKey = entry.key === 'collection'
            ? 'menu_collection_locked_hint' : 'menu_achievement_locked_hint';
        lb.string = t(hintKey);
        const pad = 6, gap = 8, textScale = 0.95;
        const tw = this.menuTextWidth(lb.string, 11) * textScale;
        const boxW = Math.ceil(tw + pad * 2);
        const boxH = Math.ceil(13 * textScale + pad * 2);
        let boxX = Math.round(entry.baseX - boxW / 2);
        boxX = Math.max(-LUA_W / 2 + 6, Math.min(boxX, LUA_W / 2 - 6 - boxW));
        const bottom = entry.baseY + 24 * entry.scale + gap;
        let top = bottom + boxH;
        top = Math.min(top, LUA_H / 2 - 6);

        const fillA = Math.round(255 * 0.92 * a);
        gfx.clear();
        gfx.fillColor = new Color(15, 13, 20, fillA);
        // 6px 圆角用 2px 阶梯近似（同 tooltip drawPixelRoundedBox）
        gfx.rect(boxX + 2, top - 2, boxW - 4, 2);
        gfx.rect(boxX + 1, top - 4, boxW - 2, 2);
        gfx.rect(boxX, top - boxH + 4, boxW, boxH - 8);
        gfx.rect(boxX + 1, top - boxH + 2, boxW - 2, 2);
        gfx.rect(boxX + 2, top - boxH, boxW - 4, 2);
        gfx.fill();

        lb.color = new Color(242, 230, 199, Math.round(255 * a));
        const nudge = entry.key === 'collection' ? -1 : -2;
        lb.node.setPosition(Math.round(boxX + (boxW - tw) / 2), top - pad + nudge, 0);
    }

    /** 调试：主菜单开关打开时把本局初始金币/精气设为 99999 */
    applyTestGold(): void {
        // resetRun 可能晚于 stage_start 才执行 → 把开关同步给 GameManager，让它在重置时兜底覆盖
        (globalThis as any).__slotTestGold = this.testGoldOn;
        if (!this.testGoldOn) return;
        gameManager.coins = 99999;
        gameManager.jungsu = 99999;
        eventBus.emit('jungsuChanged' as any, gameManager.jungsu);
        eventBus.emit('coinsChanged' as any, gameManager.coins);
        if (this.main.shopCoinsLabel) this.main.shopCoinsLabel.string = String(gameManager.jungsu);
    }

    refreshMainMenuAmount(): void {
        if (!this.amountLabel) return;
        this.amountLabel.string = '0';
        if (this.main.pixelFont) this.main.setUiFontLb(this.amountLabel);
    }

    /** 语言切换：角落标签重译（命中框宽度跟着变）+ 货币数字字体 */
    refreshLanguage(): void {
        for (const entry of this.corners) {
            entry.label.string = t(entry.labelKey).toUpperCase();
            this.resizeMenuCornerHit(entry);
        }
        this.refreshMainMenuAmount();
    }

    /** 主菜单动态：背景两套序列帧 + logo 下落（原版 loadLayers / logoAnim） */
    update(dt: number): void {
        this.updateMenuCorners(dt);
        this.updateMenuDust(dt);
        if (!this.unitsSprite && !this.goblinsSprite) return;
        if (this.unitsFrames.length > 0) {
            this.unitsT += dt;
            if (this.unitsT >= 0.26) {
                this.unitsT = 0;
                this.unitsIdx = (this.unitsIdx + 1) % this.unitsFrames.length;
                if (this.unitsSprite) this.unitsSprite.spriteFrame = this.unitsFrames[this.unitsIdx];
            }
        }
        if (this.goblinFrames.length > 0) {
            this.goblinsT += dt;
            if (this.goblinsT >= 0.15) {
                this.goblinsT = 0;
                this.goblinIdx = (this.goblinIdx + 1) % this.goblinFrames.length;
                if (this.goblinsSprite) this.goblinsSprite.spriteFrame = this.goblinFrames[this.goblinIdx];
            }
        }
        if (this.logoNode && this.logoDropT < 0.6) {
            this.logoDropT = Math.min(0.6, this.logoDropT + dt);
            const u = this.logoDropT / 0.6;
            const ease = 1 - Math.pow(1 - u, 3);
            const y = -138 + (this.logoBaseY + 138) * ease;
            this.logoNode.setPosition(0, y, 0);
        }
    }
}
