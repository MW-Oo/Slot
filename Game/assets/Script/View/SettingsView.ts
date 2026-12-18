/**
 * 设置面板（复刻原版 main.lua drawMenuSettingsOverlay）。
 * 自绘窗口：弹簧滑入 + 纸面下坠 + 6 行设置项 + 语言下拉 + 重置确认窗。
 * 只负责自身界面与输入；场景绑定、字体、语言刷新等公共服务由宿主 Main 提供。
 */
import {
    Color, Graphics, Label, Mask, Node, Sprite, SpriteFrame, Texture2D, UITransform, Vec3, resources,
} from 'cc';
import type { Main } from '../Main';
import { LUA_W, LUA_H } from './Layout';
import { t } from '../Model/Language';
import { menuSystem } from '../Game/Systems/MenuSystem';
import { coreSystem } from '../Game/Systems/CoreSystem';
import { upgradeSystem } from '../Game/Systems/UpgradeSystem';
import { metaProgress } from '../Game/Systems/MetaProgress';

// 层序（自底向上）：dim(0.65, 仅 open) → optionwindow(随弹簧) → pausebackground(-20) →
// optionpaperbackground → 列表(236x108 裁剪) → 语言下拉浮层 → 滚动条 → 标题 →
// back/option 双态按钮 + 小绳扣 → optionwindow_topbar → optionwindowrope(-8) → reset 确认窗。
// 坐标：窗口内按 oy=0 设计（整窗由 y 平移），lua x → local x-320、lua y → local 180-y。
const ROW_H = 26;
const ROWS = 6;
const LIST_X = 210;
const LIST_W = 236;
const LIST_H = 108;
const CONTENT_DY = 154;
const DROP_DELAY = 0.08;
const DROP_DUR = 0.45;
const DROP_PX = 40;
const SPRING_K = 90;
const SPRING_D = 14;
const SPRING_MAXV = 2000;
const BAR_X = 316;
const BAR_W = 100;
const FONT = 10;
const ROPE_BACK = { x: 134, y: 50 };
const ROPE_OPT = { x: 182, y: 45 };
const ROPE_OFF_X = 8;
const ROPE_OFF_Y = -3;
const OSC_AMP = 2;
const OSC_PERIOD = 4;
const OSC_STEP = 0.8;
const BTN_W = 44;
const BTN_H = 52;
const BTN_OFF_Y = 20;
const HOVER_DROP = 6;
const HOVER_RATE = 18;

// 行文案存语义键，绘制时用 t() 取当前语言
const ROW_LABELS = [
    'settings_display_mode', 'settings_bgm_volume', 'settings_sfx_volume',
    'settings_language', 'settings_tutorial', 'settings_reset',
];
const DISPLAY_OPTIONS: [string, string][] = [
    ['windowed', 'settings_windowed'], ['borderless', 'settings_borderless'],
    ['fullscreen', 'settings_fullscreen'],
];
const LANG_OPTIONS: [string, string][] = [
    ['ko', 'settings_korean'], ['en', 'settings_english'],
    ['ja', 'settings_japanese'], ['zh', 'settings_chinese'],
];

// restartConfirm：messagewindow 310x94，中心 (320,300)
const CONFIRM_W = 310;
const CONFIRM_H = 94;
const CONFIRM_X = 165;
const CONFIRM_Y = 253;
const CONFIRM_SPRING_K = 90;
const CONFIRM_SPRING_D = 12;
const CONFIRM_SPRING_MAXV = 2000;
const CONFIRM_LH = 8;
const CONFIRM_PROMPT_Y = CONFIRM_Y + 22;
const CONFIRM_LABEL_Y = CONFIRM_Y + CONFIRM_H - CONFIRM_LH - 20;
const CONFIRM_YES_X = CONFIRM_X + 88;
const CONFIRM_NO_RIGHT = CONFIRM_X + 222;
const CONFIRM_YES_W = 18;
const CONFIRM_NO_W = 12;
const CONFIRM_HIT_PADX = 12;
const CONFIRM_HIT_PADY = 6;

const COL_FILL = new Color(187, 183, 153, 255);
const COL_BORDER = new Color(62, 53, 70, 255);
const COL_TRACK = new Color(162, 158, 133, 255);
const COL_HANDLE = new Color(238, 233, 195, 255);

export class SettingsView {
    private root: Node | null = null;
    private window: Node | null = null;
    private windowBg: Sprite | null = null;
    private dim: Sprite | null = null;
    private pauseBg: Sprite | null = null;
    private paper: Sprite | null = null;
    private topbar: Sprite | null = null;
    private rope: Sprite | null = null;
    private title: Label | null = null;
    private listRoot: Node | null = null;
    private rowsGfx: Graphics | null = null;
    private rowsGfxTop: Graphics | null = null;
    private scrollGfx: Graphics | null = null;
    private dropdownGfx: Graphics | null = null;
    private rowLabels: Label[] = [];
    private ctlLabels: Label[] = [];
    private arrowLeft: Label[] = [];
    private arrowRight: Label[] = [];
    private dropdownLabels: Label[] = [];
    private backDark: Sprite | null = null;
    private backLit: Sprite | null = null;
    private optDark: Sprite | null = null;
    private optLit: Sprite | null = null;
    private ropeBack: Sprite | null = null;
    private ropeOpt: Sprite | null = null;
    private inputBlocker: Node | null = null;
    private confirmRoot: Node | null = null;
    private confirmBg: Sprite | null = null;
    private confirmGfx: Graphics | null = null;
    private confirmPrompt: Label | null = null;
    private confirmYes: Label | null = null;
    private confirmNo: Label | null = null;

    private shown = false;
    private y = -LUA_H;
    private v = 0;
    private paperT = 0;
    private time = 0;
    private extraY = -DROP_PX;
    private scrollY = 0;
    private scrollMax = 0;
    private dropdownOpen = false;
    private dropBack = 0;
    private dropOpt = 0;
    private dragSlider = -1;
    private dragGrabDx = 0;
    private dragScroll = false;
    private scrollGrabY = 0;
    private mouse = new Vec3(-9999, -9999, 0);
    private prevPanel: string | null = null;
    private inRun = false;
    private confirmActive = false;
    private confirmLeaving = false;
    private confirmY = LUA_H + 10;
    private confirmV = 0;
    private ulYes = 0;
    private ulNo = 0;

    constructor(private readonly main: Main) {}

    get isOpen(): boolean {
        return this.shown;
    }

    // ================= 构建 =================
    build(): void {
        const panel = this.main.systemPanels['SettingsPanel'];
        if (!panel) return;
        for (const c of panel.children.slice()) c.active = false;

        const root = this.main.makeUINode(panel, 'setRoot', LUA_W, LUA_H, 0, 0);
        this.root = root;

        const dim = this.main.makeUISprite(root, 'setDim', LUA_W, LUA_H, 0, 0);
        dim.spriteFrame = this.main.whiteFrame;
        dim.color = new Color(0, 0, 0, 166);
        this.dim = dim;

        const win = this.main.makeUINode(root, 'setWindow', LUA_W, LUA_H, 0, 0);
        this.window = win;
        this.windowBg = this.main.makeUISprite(win, 'setWindowBg', LUA_W, LUA_H, 0, 0);
        this.pauseBg = this.main.makeUISprite(win, 'setPauseBg', LUA_W, LUA_H, -20, 0);
        this.paper = this.main.makeUISprite(win, 'setPaper', LUA_W, LUA_H, 0, 0);

        const mkLabel = (parent: Node, name: string, x: number, anchorX: number,
            width: number, align: number): Label => {
            const n = this.main.makeUINode(parent, name, width, FONT + 2, x, 0);
            n.getComponent(UITransform)!.setAnchorPoint(anchorX, 0.5);
            const lb = n.addComponent(Label);
            lb.fontSize = FONT;
            lb.lineHeight = FONT + 2;
            lb.color = new Color(0, 0, 0, 235);
            lb.overflow = Label.Overflow.NONE;
            lb.horizontalAlign = align;
            lb.verticalAlign = Label.VerticalAlign.CENTER;
            if (this.main.pixelFont) this.main.setUiFontLb(lb);
            return lb;
        };

        // 列表裁剪区（stencil replace）：只显示 108px 视口内的行
        const list = this.main.makeUINode(win, 'setList', LIST_W, LIST_H, 8, -28);
        this.listRoot = list;
        const mask = list.addComponent(Mask);
        mask.type = Mask.Type.GRAPHICS_RECT;

        this.rowsGfx = this.main.makeUINode(list, 'setGfx', LIST_W, LIST_H, 0, 0).addComponent(Graphics);
        for (let i = 0; i < ROWS; i++) {
            this.rowLabels[i] = mkLabel(list, 'setRowLabel' + i, -118, 0, 140, Label.HorizontalAlign.LEFT);
        }

        // Reset 行的盒子绘制在文字之上（原版先画 label 再画控件）
        this.rowsGfxTop = this.main.makeUINode(list, 'setGfxTop', LIST_W, LIST_H, 0, 0).addComponent(Graphics);

        for (let i = 0; i < ROWS; i++) {
            let ctlX = 20, ctlAnchor = 0.5, ctlW = 112;
            if (i === 1 || i === 2) { ctlX = -48; ctlAnchor = 0; ctlW = 40; }
            else if (i === 3) { ctlX = -32; ctlAnchor = 0; ctlW = 90; }
            else if (i === 5) { ctlX = -10; ctlAnchor = 0.5; ctlW = 164; }
            this.ctlLabels[i] = mkLabel(list, 'setCtl' + i, ctlX, ctlAnchor, ctlW, Label.HorizontalAlign.CENTER);
            this.arrowLeft[i] = mkLabel(list, 'setArrowL' + i, -46, 0, 20, Label.HorizontalAlign.LEFT);
            this.arrowRight[i] = mkLabel(list, 'setArrowR' + i, 84, 0, 20, Label.HorizontalAlign.LEFT);
        }

        // 语言下拉浮层（不参与裁剪，随纸面下坠一起移动）
        const dd = this.main.makeUINode(win, 'setDropdown', LUA_W, LUA_H, 0, 0);
        this.dropdownGfx = dd.addComponent(Graphics);
        for (let i = 0; i < LANG_OPTIONS.length; i++) {
            this.dropdownLabels[i] = mkLabel(dd, 'setDropLabel' + i, -24, 0, 100, Label.HorizontalAlign.LEFT);
        }

        this.scrollGfx = this.main.makeUINode(win, 'setScrollbar', LUA_W, LUA_H, 0, 0).addComponent(Graphics);

        const title = mkLabel(win, 'setTitle', 86, 0.5, 200, Label.HorizontalAlign.CENTER);
        title.string = t('settings_title');
        title.color = new Color(46, 34, 47, 255);
        this.title = title;

        // 顶部绳扣按钮（44x52）：左=back / 右=option
        const mkBtn = (name: string, x: number, y: number): Sprite =>
            this.main.makeUISprite(win, name, BTN_W, BTN_H, x, y);
        this.backDark = mkBtn('setBackDark', -156, 87);
        this.backLit = mkBtn('setBackLit', -156, 87);
        this.optDark = mkBtn('setOptDark', -108, 92);
        this.optLit = mkBtn('setOptLit', -108, 92);
        this.ropeBack = mkBtn('setRopeBack', -156, 107);
        this.ropeOpt = mkBtn('setRopeOpt', -108, 112);
        this.topbar = this.main.makeUISprite(win, 'setTopbar', LUA_W, LUA_H, 0, 0);
        this.rope = this.main.makeUISprite(win, 'setRopeOverlay', LUA_W, LUA_H, 0, 8);

        // reset 确认窗（messagewindow 310x94，弹簧上下滑）
        const cf = this.main.makeUINode(win, 'setConfirm', LUA_W, LUA_H, 0, 0);
        cf.active = false;
        this.confirmRoot = cf;
        this.confirmBg = this.main.makeUISprite(cf, 'setConfirmBg', CONFIRM_W, CONFIRM_H, 0, -120);
        this.confirmGfx = this.main.makeUINode(cf, 'setConfirmGfx', LUA_W, LUA_H, 0, 0).addComponent(Graphics);
        const prompt = mkLabel(cf, 'setConfirmPrompt', 0, 0.5, 300, Label.HorizontalAlign.CENTER);
        prompt.string = t('settings_confirm_reset');
        prompt.color = new Color(229, 226, 240, 255);
        prompt.node.setPosition(0, 180 - (CONFIRM_PROMPT_Y + FONT / 2), 0);
        this.confirmPrompt = prompt;
        const yes = mkLabel(cf, 'setConfirmYes', CONFIRM_YES_X - LUA_W / 2, 0, 60, Label.HorizontalAlign.LEFT);
        yes.string = t('menu_yes');
        yes.color = new Color(242, 230, 201, 255);
        yes.node.setPosition(CONFIRM_YES_X - LUA_W / 2, 180 - (CONFIRM_LABEL_Y + FONT / 2), 0);
        this.confirmYes = yes;
        const no = mkLabel(cf, 'setConfirmNo', CONFIRM_NO_RIGHT - LUA_W / 2, 1, 40, Label.HorizontalAlign.RIGHT);
        no.string = t('menu_no');
        no.color = new Color(242, 230, 201, 255);
        no.node.setPosition(CONFIRM_NO_RIGHT - LUA_W / 2, 180 - (CONFIRM_LABEL_Y + FONT / 2), 0);
        this.confirmNo = no;

        // 全屏输入拦截层（最上层）：点击 / 拖拽 / 滚轮都在这里换算成 lua 坐标处理
        const inpN = this.main.makeUINode(root, 'setInput', LUA_W, LUA_H, 0, 0);
        const inp = inpN.addComponent(Sprite);
        inp.type = Sprite.Type.SIMPLE;
        inp.sizeMode = Sprite.SizeMode.CUSTOM;
        inp.spriteFrame = this.main.whiteFrame;
        inp.color = new Color(255, 255, 255, 0);
        this.inputBlocker = inpN;
        inpN.on(Node.EventType.TOUCH_START, (e: any) => {
            if (e) e.propagationStopped = true;
            const p = this.uiXY(e);
            this.pointerDown(p.x, p.y);
        });
        inpN.on(Node.EventType.TOUCH_MOVE, (e: any) => {
            const p = this.uiXY(e);
            this.mouse.set(p.x, p.y, 0);
            this.pointerMove(p.x, p.y);
        });
        inpN.on(Node.EventType.TOUCH_END, (e: any) => {
            if (e) e.propagationStopped = true;
            this.pointerUp();
        });
        inpN.on(Node.EventType.TOUCH_CANCEL, () => this.pointerUp());
        inpN.on(Node.EventType.MOUSE_MOVE, (e: any) => {
            const p = this.uiXY(e);
            this.mouse.set(p.x, p.y, 0);
        });
        inpN.on(Node.EventType.MOUSE_WHEEL, (e: any) => {
            if (!this.shown) return;
            const dy = e && typeof e.getScrollY === 'function' ? Number(e.getScrollY()) : 0;
            if (!dy) return;
            this.scrollY = Math.max(0, Math.min(this.scrollMax, this.scrollY + (-dy) * 24));
        });

        this.loadTextures();
    }

    private loadTextures(): void {
        const load = (file: string, apply: (sf: SpriteFrame) => void): void => {
            resources.load('textures/orig/background/menu/' + file + '/spriteFrame',
                SpriteFrame, (err, f) => {
                    if (err || !f) return;
                    if (f.texture) f.texture.setFilters(Texture2D.Filter.NEAREST, Texture2D.Filter.NEAREST);
                    apply(this.main.cleanFrame(f));
                });
        };
        load('optionwindow', (sf) => { if (this.windowBg) this.windowBg.spriteFrame = sf; });
        load('pausebackground', (sf) => { if (this.pauseBg) this.pauseBg.spriteFrame = sf; });
        load('optionpaperbackground', (sf) => { if (this.paper) this.paper.spriteFrame = sf; });
        load('optionwindow_topbar', (sf) => { if (this.topbar) this.topbar.spriteFrame = sf; });
        load('optionwindowrope', (sf) => { if (this.rope) this.rope.spriteFrame = sf; });
        load('optionbutton', (sf) => { if (this.optLit) this.optLit.spriteFrame = sf; });
        load('optionbutton_dark', (sf) => { if (this.optDark) this.optDark.spriteFrame = sf; });
        load('pausebackbutton', (sf) => { if (this.backLit) this.backLit.spriteFrame = sf; });
        load('pausebackbutton_dark', (sf) => { if (this.backDark) this.backDark.spriteFrame = sf; });
        load('optionbuttonrope', (sf) => {
            if (this.ropeBack) this.ropeBack.spriteFrame = sf;
            if (this.ropeOpt) this.ropeOpt.spriteFrame = sf;
        });
        load('messagewindow', (sf) => { if (this.confirmBg) this.confirmBg.spriteFrame = sf; });
    }

    /** 语言切换后刷新静态文案 */
    refreshLanguage(): void {
        if (this.title) this.title.string = t('settings_title');
        if (this.confirmPrompt) this.confirmPrompt.string = t('settings_confirm_reset');
        if (this.confirmYes) this.confirmYes.string = t('menu_yes');
        if (this.confirmNo) this.confirmNo.string = t('menu_no');
    }

    // ================= 开关 =================
    open(): void {
        if (!this.root) return;
        if (this.main.activePanel === 'SettingsPanel') return;
        // 原版设置浮层叠加在当前菜单之上，不能 showScreen（会把 MainMenu 一起隐藏）
        const prev = this.main.activePanel;
        this.prevPanel = prev;
        this.inRun = prev !== 'MainMenu' && prev !== 'StageSelect';
        this.shown = true;
        this.paperT = 0;
        this.scrollY = 0;
        this.scrollMax = ROWS * ROW_H - LIST_H;
        this.dropdownOpen = false;
        this.dragSlider = -1;
        this.dragScroll = false;
        this.mouse.set(-9999, -9999, 0);
        this.confirmActive = false;
        this.confirmLeaving = false;
        this.root.active = true;
        this.main.activePanel = 'SettingsPanel';
        const pnl = this.main.systemPanels['SettingsPanel'];
        if (pnl) {
            pnl.active = true;
            const p = pnl.parent;
            if (p) pnl.setSiblingIndex(p.children.length - 1);
        }
    }

    /** 开始关闭：整窗弹簧滑回 hiddenY，滑完才切回来源屏 */
    close(): void {
        if (!this.shown) return;
        this.shown = false;
        this.dropdownOpen = false;
        this.dragSlider = -1;
        this.dragScroll = false;
        this.confirmActive = false;
        this.confirmLeaving = false;
        if (this.confirmRoot) this.confirmRoot.active = false;
    }

    /** 全局鼠标移动（Content 局部坐标）换算成 lua 坐标后驱动 hover / 滑条拖拽 */
    onGlobalMouseMove(cx: number, cy: number): void {
        if (!this.shown || !this.root) return;
        const lx = cx + LUA_W / 2;
        const ly = LUA_H / 2 - cy;
        this.mouse.set(lx, ly, 0);
        this.pointerMove(lx, ly);
    }

    // ================= 每帧 =================
    update(dt: number): void {
        if (!this.root || !this.window) return;
        this.time += dt;

        // 弹簧（k=90 d=14 maxV=2000 snapEps=0.5）
        const target = this.shown ? 0 : -LUA_H;
        let v = this.v + ((target - this.y) * SPRING_K - SPRING_D * this.v) * dt;
        if (v > SPRING_MAXV) v = SPRING_MAXV;
        if (v < -SPRING_MAXV) v = -SPRING_MAXV;
        this.v = v;
        this.y += v * dt;
        if (Math.abs(v) < 0.02 && Math.abs(target - this.y) < 0.5) {
            this.y = target;
            this.v = 0;
        }
        if (this.shown) this.paperT += dt;

        // 关闭动画播完 → 收起面板并恢复来源屏（来源屏从未被隐藏）
        if (!this.shown && this.y <= -LUA_H + 0.5) {
            this.root.active = false;
            const pnl = this.main.systemPanels['SettingsPanel'];
            if (pnl) pnl.active = false;
            this.main.activePanel = this.prevPanel;
            this.prevPanel = null;
            return;
        }

        const oy = Math.round(this.y);
        this.window.setPosition(0, -oy, 0);

        // 纸面下坠：0.08s 后 0.45s easeOutCubic 从 -40 落到 0
        const paperActive = this.paperT >= DROP_DELAY;
        let extraY = -DROP_PX;
        if (paperActive) {
            const p = 1 - Math.pow(1 - Math.min(1, (this.paperT - DROP_DELAY) / DROP_DUR), 3);
            extraY = -DROP_PX * (1 - p);
        }
        this.extraY = extraY;

        if (this.dim) this.dim.node.active = this.shown;
        if (this.pauseBg) {
            this.pauseBg.node.active = paperActive;
            this.pauseBg.node.setPosition(-20, -extraY, 0);
        }
        if (this.paper) {
            this.paper.node.active = paperActive;
            this.paper.node.setPosition(0, -extraY, 0);
        }
        if (this.listRoot) {
            this.listRoot.active = paperActive;
            this.listRoot.setPosition(8, -28 - extraY, 0);
        }
        if (this.dropdownGfx) this.dropdownGfx.node.setPosition(0, -extraY, 0);
        if (this.title) {
            this.title.node.active = paperActive;
            this.title.node.setPosition(86, 81 - extraY, 0);
        }

        // 顶部绳扣：hover → 绳扣下坠 6px（速率 18）
        const rxBack = ROPE_BACK.x + ROPE_OFF_X;
        const rxOpt = ROPE_OPT.x + ROPE_OFF_X;
        const oscBack = this.osc(1);
        const oscOpt = this.osc(2);
        const ryBackHit = Math.floor(ROPE_BACK.y + ROPE_OFF_Y + oy + oscBack + this.dropBack);
        const ryOptHit = Math.floor(ROPE_OPT.y + ROPE_OFF_Y + oy + oscOpt + this.dropOpt);
        const mx = this.mouse.x, my = this.mouse.y;
        let hoverBack = false, hoverOpt = false;
        if (this.shown) {
            hoverBack = mx >= rxBack && mx < rxBack + BTN_W
                && my >= ryBackHit + BTN_OFF_Y && my < ryBackHit + BTN_OFF_Y + BTN_H;
            hoverOpt = mx >= rxOpt && mx < rxOpt + BTN_W
                && my >= ryOptHit + BTN_OFF_Y && my < ryOptHit + BTN_OFF_Y + BTN_H;
        }
        const dropRate = Math.min(1, dt * HOVER_RATE);
        this.dropBack += ((hoverBack ? HOVER_DROP : 0) - this.dropBack) * dropRate;
        this.dropOpt += ((hoverOpt ? HOVER_DROP : 0) - this.dropOpt) * dropRate;

        // 按钮 / 小绳扣位置（local y 与 oy 无关：180 - luaY + oy）
        const yBackBtn = 87 - oscBack - this.dropBack;
        const yOptBtn = 92 - oscOpt - this.dropOpt;
        const setSprite = (sp: Sprite | null, x: number, y: number, on: boolean): void => {
            if (!sp) return;
            sp.node.active = on;
            sp.node.setPosition(x, y, 0);
        };
        setSprite(this.backDark, -156, yBackBtn, !hoverBack);
        setSprite(this.backLit, -156, yBackBtn, hoverBack);
        setSprite(this.optDark, -108, yOptBtn, true);
        setSprite(this.optLit, -108, yOptBtn, true);
        setSprite(this.ropeBack, -156, 107 - oscBack - this.dropBack, true);
        setSprite(this.ropeOpt, -108, 112 - oscOpt - this.dropOpt, true);

        this.drawRows(paperActive, extraY);
        this.updateConfirm(dt);

        // 音量即时生效（BGM 保留 0.55 基准）
        if (this.main.audio) this.main.audio.volume = Math.max(0, Math.min(1, menuSystem.sfxVolume));
        if (this.main.bgm) this.main.bgm.volume = 0.55 * Math.max(0, Math.min(1, menuSystem.bgmVolume));
    }

    /** 绳扣轻摆：amp=2 period=4s phaseStep=0.8（按位置索引 1..4） */
    private osc(idx: number): number {
        return OSC_AMP * Math.sin((this.time / OSC_PERIOD) * 2 * Math.PI + idx * OSC_STEP);
    }

    /** 列表 6 行（文字 + Graphics 控件）+ 语言下拉 + 滚动条 */
    private drawRows(paperActive: boolean, extraY: number): void {
        const scrollY = this.scrollY;
        const g = this.rowsGfx;
        if (g) g.clear();
        const gt = this.rowsGfxTop;
        if (gt) gt.clear();

        const fill = (x: number, top: number, w: number, h: number, c: Color): void => {
            if (!g) return;
            g.fillColor = c;
            g.rect(x, top - h, w, h);
            g.fill();
        };
        const box = (x: number, top: number, w: number, h: number, fc: Color, bc: Color): void => {
            fill(x + 1, top, w - 2, h, fc);
            fill(x, top - 1, w, h - 2, fc);
            fill(x + 1, top, w - 2, 1, bc);
            fill(x + 1, top - h + 1, w - 2, 1, bc);
            fill(x, top - h + 1, 1, h - 2, bc);
            fill(x + w - 1, top - h + 1, 1, h - 2, bc);
        };

        const dispLabel = this.displayLabel();
        const langLabel = this.langLabel();
        const tutorialLabel = t(menuSystem.tutorialEnabled ? 'settings_enabled' : 'settings_disabled');
        const pctBgm = Math.floor(menuSystem.bgmVolume * 100 + 0.5) + '%';
        const pctSfx = Math.floor(menuSystem.sfxVolume * 100 + 0.5) + '%';

        for (let i = 0; i < ROWS; i++) {
            const rowTop = 54 - i * ROW_H + scrollY;
            const visible = paperActive && rowTop > -54 - ROW_H && rowTop - ROW_H < 54;
            const y = rowTop - 13;
            const lb = this.rowLabels[i];
            if (lb) {
                lb.node.active = visible;
                if (visible) { lb.node.setPosition(-118, y, 0); lb.string = t(ROW_LABELS[i]); }
            }
            const ctl = this.ctlLabels[i];
            const al = this.arrowLeft[i];
            const ar = this.arrowRight[i];
            if (ctl) {
                ctl.node.active = visible;
                if (visible) ctl.node.setPosition(i === 0 || i === 4 ? 20
                    : (i === 1 || i === 2) ? -48 : i === 3 ? -32 : -10, y, 0);
            }
            if (al) al.node.active = visible && (i === 0 || i === 4);
            if (ar) ar.node.active = visible && (i === 0 || i === 3 || i === 4);
            if (visible) {
                if (al) { al.node.setPosition(-46, y, 0); al.string = '<'; }
                if (ar) { ar.node.setPosition(i === 3 ? 68 : 84, y, 0); ar.string = i === 3 ? 'v' : '>'; }
            }

            if (visible) {
                if (i === 0 && ctl) ctl.string = dispLabel;
                else if (i === 1 && ctl) ctl.string = pctBgm;
                else if (i === 2 && ctl) ctl.string = pctSfx;
                else if (i === 3 && ctl) ctl.string = langLabel;
                else if (i === 4 && ctl) ctl.string = tutorialLabel;
                else if (i === 5 && ctl) {
                    ctl.string = t(ROW_LABELS[5]);
                    const disabled = this.inRun;
                    ctl.color = disabled ? new Color(86, 82, 76, 199) : new Color(163, 58, 58, 255);
                }
                if (i !== 5 && ctl) ctl.color = new Color(0, 0, 0, 235);
            }

            if (!visible) continue;
            if (i === 1 || i === 2) {
                const vol = Math.max(0, Math.min(1, i === 1 ? menuSystem.bgmVolume : menuSystem.sfxVolume));
                fill(-12, rowTop - 8, BAR_W, 2, COL_TRACK);
                const kx = -12 + Math.floor(vol * (BAR_W - 8) + 0.5);
                box(kx, rowTop - 6, 8, 14, COL_HANDLE, COL_BORDER);
            } else if (i === 3) {
                box(-40, rowTop - 4, 120, 18, COL_HANDLE, COL_BORDER);
            } else if (i === 5 && gt) {
                const fillT = (x: number, top: number, w: number, h: number, c: Color): void => {
                    gt.fillColor = c;
                    gt.rect(x, top - h, w, h);
                    gt.fill();
                };
                const boxT = (x: number, top: number, w: number, h: number, fc: Color, bc: Color): void => {
                    fillT(x + 1, top, w - 2, h, fc);
                    fillT(x, top - 1, w, h - 2, fc);
                    fillT(x + 1, top, w - 2, 1, bc);
                    fillT(x + 1, top - h + 1, w - 2, 1, bc);
                    fillT(x, top - h + 1, 1, h - 2, bc);
                    fillT(x + w - 1, top - h + 1, 1, h - 2, bc);
                };
                if (this.inRun) {
                    fillT(-94, rowTop - 4, 168, 18, new Color(173, 169, 145, 217));
                    fillT(-95, rowTop - 3, 170, 16, new Color(173, 169, 145, 217));
                    fillT(-94, rowTop - 4, 168, 1, new Color(122, 116, 104, 242));
                    fillT(-94, rowTop - 21, 168, 1, new Color(122, 116, 104, 242));
                    fillT(-95, rowTop - 3, 1, 16, new Color(122, 116, 104, 242));
                    fillT(74, rowTop - 3, 1, 16, new Color(122, 116, 104, 242));
                } else {
                    boxT(-95, rowTop - 4, 170, 18, COL_FILL, COL_BORDER);
                }
            }
        }

        // 语言下拉浮层（展开时画在列表之上；每项 26 高，侧边框连续）
        // 窗口级坐标：语言行顶 = 54-3*26 = -24（list 局部）+ list 中心偏移 -28 → -52；展开起点再 -22
        const dg = this.dropdownGfx;
        if (dg) dg.clear();
        if (this.dropdownOpen && paperActive && dg) {
            const boxTop = -52 + scrollY - 22;
            for (let i = 0; i < LANG_OPTIONS.length; i++) {
                const optTop = boxTop - i * ROW_H;
                dg.fillColor = COL_HANDLE;
                dg.rect(-31, optTop - ROW_H, 118, ROW_H); dg.fill();
                dg.rect(-32, optTop - ROW_H + 1, 120, ROW_H - 2); dg.fill();
                dg.fillColor = COL_BORDER;
                dg.rect(-31, optTop - 1, 118, 1); dg.fill();
                dg.rect(-31, optTop - ROW_H, 118, 1); dg.fill();
                dg.rect(-32, optTop - ROW_H + 1, 1, ROW_H - 2); dg.fill();
                dg.rect(87, optTop - ROW_H + 1, 1, ROW_H - 2); dg.fill();
                const lb = this.dropdownLabels[i];
                if (lb) {
                    lb.node.active = true;
                    lb.node.setPosition(-24, optTop - 13, 0);
                    lb.string = t(LANG_OPTIONS[i][1]);
                }
            }
        } else {
            for (const lb of this.dropdownLabels) lb.node.active = false;
        }

        // 滚动条（track 5x96，thumb 7 宽）
        const sg = this.scrollGfx;
        if (sg) sg.clear();
        const maxY = this.scrollMax;
        if (sg && paperActive && maxY > 0) {
            const trackTop = 20 - extraY;
            const trackH = LIST_H - 12;
            const totalH = LIST_H + maxY;
            let thumbH = Math.max(16, Math.floor(trackH * (LIST_H / Math.max(1, totalH)) + 0.5));
            if (thumbH > trackH) thumbH = trackH;
            const travel = Math.max(1, trackH - thumbH);
            const frac = Math.max(0, Math.min(1, scrollY / maxY));
            const thumbTop = trackTop - Math.floor(frac * travel + 0.5);
            sg.fillColor = new Color(50, 43, 56, 102);
            sg.rect(118, trackTop - trackH, 5, trackH); sg.fill();
            sg.fillColor = new Color(184, 173, 131, 242);
            sg.rect(118, thumbTop - thumbH, 5, thumbH); sg.fill();
            sg.rect(117, thumbTop - 1 - (thumbH - 2), 7, thumbH - 2); sg.fill();
            sg.fillColor = new Color(58, 49, 66, 250);
            sg.rect(118, thumbTop - 1, 5, 1); sg.fill();
            sg.rect(118, thumbTop - thumbH, 5, 1); sg.fill();
            sg.rect(117, thumbTop - 1 - (thumbH - 2), 1, thumbH - 2); sg.fill();
            sg.rect(123, thumbTop - 1 - (thumbH - 2), 1, thumbH - 2); sg.fill();
            if (thumbH >= 14) {
                const gripTop = thumbTop - Math.floor(thumbH * 0.5 - 2 + 0.5);
                sg.fillColor = new Color(91, 74, 95, 242);
                sg.rect(119, gripTop - 1, 3, 1); sg.fill();
                sg.rect(119, gripTop - 5, 3, 1); sg.fill();
            }
        }
    }

    private updateConfirm(dt: number): void {
        if (!this.confirmRoot) return;
        this.confirmRoot.active = this.confirmActive;
        if (!this.confirmActive) return;
        if (this.confirmPrompt) this.confirmPrompt.node.active = true;

        // 打开 y = 370 → 253；关闭滑到 370 后隐藏（原版 k=90 d=12）
        const target = this.confirmLeaving ? LUA_H + 10 : CONFIRM_Y;
        let v = this.confirmV + ((target - this.confirmY) * CONFIRM_SPRING_K
            - CONFIRM_SPRING_D * this.confirmV) * dt;
        if (v > CONFIRM_SPRING_MAXV) v = CONFIRM_SPRING_MAXV;
        if (v < -CONFIRM_SPRING_MAXV) v = -CONFIRM_SPRING_MAXV;
        this.confirmV = v;
        this.confirmY += v * dt;
        if (this.confirmLeaving) {
            if (this.confirmY >= LUA_H + 9) {
                this.confirmActive = false;
                this.confirmLeaving = false;
                this.confirmRoot.active = false;
                return;
            }
        } else if (Math.abs(v) < 0.02 && Math.abs(target - this.confirmY) < 0.5) {
            this.confirmY = target;
            this.confirmV = 0;
        }
        this.confirmRoot.setPosition(0, CONFIRM_Y - this.confirmY, 0);

        // YES / NO hover 下划线（0.20s 展开 / 0.10s 收回）
        const yes = this.confirmRectYes();
        const no = this.confirmRectNo();
        const over = (r: number[]): boolean =>
            this.mouse.x >= r[0] && this.mouse.x <= r[0] + r[2]
            && this.mouse.y >= r[1] && this.mouse.y <= r[1] + r[3];
        const hoverYes = !this.confirmLeaving && over(yes);
        const hoverNo = !this.confirmLeaving && over(no);
        const grow = dt / 0.20, shrink = dt / 0.10;
        this.ulYes = Math.max(0, Math.min(1, this.ulYes + (hoverYes ? grow : -shrink)));
        this.ulNo = Math.max(0, Math.min(1, this.ulNo + (hoverNo ? grow : -shrink)));

        const cg = this.confirmGfx;
        if (!cg) return;
        cg.clear();
        cg.fillColor = new Color(242, 166, 94, 255);
        const ulTop = 180 - (CONFIRM_LABEL_Y + CONFIRM_LH + 8);
        if (this.ulYes > 0) {
            const w = Math.max(1, Math.floor((CONFIRM_YES_W + CONFIRM_HIT_PADX * 2) * this.ulYes + 0.5));
            cg.rect(yes[0] - LUA_W / 2, ulTop, w, 1); cg.fill();
        }
        if (this.ulNo > 0) {
            const w = Math.max(1, Math.floor((CONFIRM_NO_W + CONFIRM_HIT_PADX * 2) * this.ulNo + 0.5));
            cg.rect(no[0] - LUA_W / 2, ulTop, w, 1); cg.fill();
        }
    }

    private confirmRectYes(): number[] {
        return [CONFIRM_YES_X - CONFIRM_HIT_PADX, CONFIRM_LABEL_Y - CONFIRM_HIT_PADY,
            CONFIRM_YES_W + CONFIRM_HIT_PADX * 2, CONFIRM_LH + CONFIRM_HIT_PADY * 2];
    }

    private confirmRectNo(): number[] {
        const noX = CONFIRM_NO_RIGHT - CONFIRM_NO_W;
        return [noX - CONFIRM_HIT_PADX, CONFIRM_LABEL_Y - CONFIRM_HIT_PADY,
            CONFIRM_NO_W + CONFIRM_HIT_PADX * 2, CONFIRM_LH + CONFIRM_HIT_PADY * 2];
    }

    // ================= 输入 =================
    private uiXY(e: any): Vec3 {
        const out = new Vec3(-9999, -9999, 0);
        if (!e || !this.root) return out;
        const p = e.getUILocation ? e.getUILocation() : null;
        if (!p) return out;
        const ut = this.root.getComponent(UITransform);
        if (!ut) return out;
        const v = ut.convertToNodeSpaceAR(new Vec3(p.x, p.y, 0));
        out.set(v.x + LUA_W / 2, LUA_H / 2 - v.y, 0);
        return out;
    }

    private pointerDown(mx: number, my: number): void {
        if (!this.shown) return;
        if (this.confirmActive) {
            if (this.confirmLeaving) return;
            const yes = this.confirmRectYes();
            const no = this.confirmRectNo();
            if (mx >= yes[0] && mx <= yes[0] + yes[2] && my >= yes[1] && my <= yes[1] + yes[3]) {
                this.main.playClip('click');
                this.confirmActive = false;
                this.confirmLeaving = false;
                if (this.confirmRoot) this.confirmRoot.active = false;
                this.resetAllSaveData();
                return;
            }
            if (mx >= no[0] && mx <= no[0] + no[2] && my >= no[1] && my <= no[1] + no[3]) {
                this.main.playClip('click');
                this.confirmLeaving = true;
            }
            return;
        }

        // 顶部绳扣按钮
        const oy = Math.round(this.y);
        const rxBack = ROPE_BACK.x + ROPE_OFF_X;
        const ryBack = Math.floor(ROPE_BACK.y + ROPE_OFF_Y + oy + this.osc(1) + this.dropBack);
        if (mx >= rxBack && mx < rxBack + BTN_W
            && my >= ryBack + BTN_OFF_Y && my < ryBack + BTN_OFF_Y + BTN_H) {
            this.main.playClip('click');
            this.close();
            return;
        }
        const rxOpt = ROPE_OPT.x + ROPE_OFF_X;
        const ryOpt = Math.floor(ROPE_OPT.y + ROPE_OFF_Y + oy + this.osc(2) + this.dropOpt);
        if (mx >= rxOpt && mx < rxOpt + BTN_W
            && my >= ryOpt + BTN_OFF_Y && my < ryOpt + BTN_OFF_Y + BTN_H) {
            this.main.playClip('click');   // 已在设置页：吞掉点击
            return;
        }

        if (this.paperT < DROP_DELAY) return;

        // 下拉展开时优先命中浮层（不受视口限制）
        if (this.dropdownOpen && this.dropdownOptionHit(mx, my)) return;

        const cy = this.y + this.extraY + CONTENT_DY;
        if (mx < LIST_X || mx > LIST_X + LIST_W) return;
        if (my < cy || my > cy + LIST_H) return;

        if (this.scrollbarBegin(mx, my, cy)) return;
        this.rowHit(mx, my, cy);
    }

    private pointerMove(mx: number, my: number): void {
        if (!this.shown) return;
        if (this.dragScroll) {
            const cy = this.y + this.extraY + CONTENT_DY;
            const trackTop = cy + 6;
            const trackH = LIST_H - 12;
            const totalH = LIST_H + this.scrollMax;
            let thumbH = Math.max(16, Math.floor(trackH * (LIST_H / Math.max(1, totalH)) + 0.5));
            if (thumbH > trackH) thumbH = trackH;
            const travel = Math.max(1, trackH - thumbH);
            const thumbY = my - this.scrollGrabY;
            const frac = Math.max(0, Math.min(1, (thumbY - trackTop) / travel));
            this.scrollY = frac * this.scrollMax;
            return;
        }
        if (this.dragSlider >= 0) {
            const barX = BAR_X;
            const desired = mx - this.dragGrabDx;
            const frac = Math.max(0, Math.min(1, (desired - (barX + 4)) / Math.max(1, BAR_W - 8)));
            this.setVolume(this.dragSlider, frac);
        }
    }

    private pointerUp(): void {
        this.dragSlider = -1;
        this.dragScroll = false;
        this.persistMeta();
    }

    private persistMeta(): void {
        metaProgress.harvest();
        metaProgress.save();
    }

    /** 语言下拉展开列表命中（浮层 120x104，起点 = 语言行 +22） */
    private dropdownOptionHit(mx: number, my: number): boolean {
        const cy = this.y + this.extraY + CONTENT_DY;
        const rowTop3 = cy + 3 * ROW_H - this.scrollY;
        const boxTop = rowTop3 + 22;
        if (mx < 288 || mx > 408) return false;
        for (let i = 0; i < LANG_OPTIONS.length; i++) {
            const optY = boxTop + i * ROW_H;
            if (my >= optY && my <= optY + ROW_H) {
                menuSystem.language = LANG_OPTIONS[i][0] as any;
                this.dropdownOpen = false;
                this.main.playClip('click');
                this.persistMeta();
                // 切换后立即重绘全部可见文案
                this.main.applyLanguage();
                return true;
            }
        }
        return false;
    }

    /** 滚动条拖拽起始（track 左右各 5px 容差） */
    private scrollbarBegin(mx: number, my: number, cy: number): boolean {
        if (this.scrollMax <= 0) return false;
        const trackX = LIST_X + LIST_W - 8;
        const trackY = cy + 6;
        const trackH = LIST_H - 12;
        const totalH = LIST_H + this.scrollMax;
        let thumbH = Math.max(16, Math.floor(trackH * (LIST_H / Math.max(1, totalH)) + 0.5));
        if (thumbH > trackH) thumbH = trackH;
        const travel = Math.max(1, trackH - thumbH);
        const thumbY = trackY + Math.floor((this.scrollY / this.scrollMax) * travel + 0.5);
        const pad = 5;
        if (mx < trackX - pad || mx > trackX + 5 + pad) return false;
        if (my < trackY || my > trackY + trackH) return false;
        const onThumb = my >= thumbY && my <= thumbY + thumbH;
        this.scrollGrabY = onThumb ? (my - thumbY) : thumbH * 0.5;
        this.dragScroll = true;
        if (!onThumb) {
            const frac = Math.max(0, Math.min(1, (my - this.scrollGrabY - trackY) / travel));
            this.scrollY = frac * this.scrollMax;
        }
        return true;
    }

    /** 列表行命中与切换（radio 左右箭头/值区循环；slider 拖动；dropdown 展开；button 确认） */
    private rowHit(mx: number, my: number, cy: number): boolean {
        const localY = (my - cy) + this.scrollY;
        if (localY < 0 || localY >= ROWS * ROW_H) return false;
        const idx = Math.floor(localY / ROW_H);
        const rowY = cy + idx * ROW_H - this.scrollY;

        if (idx === 0 || idx === 4) {
            const leftX = 278, valueX = 292, valueW = 112, rightArrowX = 404;
            if (my < rowY || my > rowY + ROW_H) return false;
            let delta = 0;
            if (mx >= leftX && mx <= leftX + 14) delta = -1;
            else if (mx >= valueX && mx <= valueX + valueW) delta = 1;
            else if (mx >= rightArrowX && mx <= rightArrowX + 14) delta = 1;
            if (delta === 0) return false;
            if (idx === 0) this.cycleDisplay(delta);
            else menuSystem.toggleTutorial();
            this.main.playClip('click');
            this.persistMeta();
            return true;
        }

        if (idx === 1 || idx === 2) {
            const barX = BAR_X;
            const barY = rowY + 8;
            if (mx < barX || mx > barX + BAR_W) return false;
            if (my < barY - 6 || my > barY + 16) return false;
            const cur = idx === 1 ? menuSystem.bgmVolume : menuSystem.sfxVolume;
            const handleLeft = Math.floor(barX + cur * (BAR_W - 8) + 0.5);
            if (mx >= handleLeft && mx <= handleLeft + 8) {
                this.dragGrabDx = mx - (handleLeft + 4);
            } else {
                this.dragGrabDx = 0;
                this.setVolume(idx, (mx - (barX + 4)) / (BAR_W - 8));
            }
            this.dragSlider = idx;
            this.main.playClip('click');
            return true;
        }

        if (idx === 3) {
            const boxY = rowY + 4;
            if (mx >= 288 && mx <= 408 && my >= boxY && my <= boxY + 18) {
                this.dropdownOpen = !this.dropdownOpen;
                this.main.playClip('click');
                return true;
            }
            return false;
        }

        if (idx === 5) {
            const boxY = rowY + 4;
            if (mx >= 233 && mx <= 403 && my >= boxY && my <= boxY + 18) {
                if (this.inRun) return true;
                this.main.playClip('click');
                this.openConfirm();
                return true;
            }
        }
        return false;
    }

    private setVolume(idx: number, value: number): void {
        const v = Math.max(0, Math.min(1, value));
        if (idx === 1) menuSystem.bgmVolume = v;
        else menuSystem.sfxVolume = v;
    }

    private cycleDisplay(delta: number): void {
        let cur = 0;
        for (let i = 0; i < DISPLAY_OPTIONS.length; i++) {
            if (DISPLAY_OPTIONS[i][0] === menuSystem.displayMode) { cur = i; break; }
        }
        cur = (cur + delta + DISPLAY_OPTIONS.length) % DISPLAY_OPTIONS.length;
        menuSystem.displayMode = DISPLAY_OPTIONS[cur][0] as any;
    }

    private displayLabel(): string {
        for (const [key, textKey] of DISPLAY_OPTIONS) {
            if (key === menuSystem.displayMode) return t(textKey);
        }
        return t(DISPLAY_OPTIONS[0][1]);
    }

    private langLabel(): string {
        for (const [key, textKey] of LANG_OPTIONS) {
            if (key === menuSystem.language) return t(textKey);
        }
        return t(LANG_OPTIONS[1][1]);
    }

    private openConfirm(): void {
        this.dropdownOpen = false;
        this.confirmActive = true;
        this.confirmLeaving = false;
        this.confirmY = LUA_H + 10;
        this.confirmV = 0;
        this.ulYes = 0;
        this.ulNo = 0;
        if (this.confirmRoot) {
            this.confirmRoot.active = true;
            this.confirmRoot.setPosition(0, CONFIRM_Y - this.confirmY, 0);
        }
    }

    /** 原版 resetSavedDataFromSettings：设置回默认 + 升级/核心/通关记录全部清空 */
    private resetAllSaveData(): void {
        coreSystem.owned = [];
        upgradeSystem.stones = 0;
        upgradeSystem.ownedKeys = [];
        menuSystem.tutorialEnabled = true;
        menuSystem.cleared = [];
        menuSystem.displayMode = 'windowed';
        menuSystem.bgmVolume = 1;
        menuSystem.sfxVolume = 1;
        menuSystem.language = 'en';
        metaProgress.reset();
        metaProgress.apply();
        this.main.refreshEconomy();
        this.main.progressionHud.refreshProgression();
        this.main.progressionHud.refreshQuests();
        this.main.progressionHud.refreshMarks();
        this.main.toast('SAVE DATA RESET', new Color(235, 209, 115, 255));
        this.close();
    }
}
