/**
 * 结算 / 失败画面（复刻原版 render.lua drawGameOverScreen 6123-6861
 * + config.lua ui.gameOver 999-1029）。
 * 全屏 0.65 黑遮罩 + gamendscreen(. defeat) 全屏窗 + 标题渐变条 +
 * 波次 / 时长 / 最强单位 / 精气奖励 + 三枚 44x48 按钮，全部按原版时间轴落位。
 */
import {
    Color, Graphics, Label, Node, Sprite, SpriteFrame, Texture2D, UITransform, UIOpacity, resources,
} from 'cc';
import type { Main } from '../Main';
import { LUA_W, LUA_H } from './Layout';
import { t, tf, classDisplayName } from '../Model/Language';
import { gameManager } from '../Manager/GameManager';
import { rosterSystem } from '../Game/Battle/RosterSystem';
import { menuSystem } from '../Game/Systems/MenuSystem';

// gamendscreen.png / gamendscreendefeat.png 均 640x360 全屏窗；整体上移 -20（windowOffsetY），
// 打开 0.2s 后 0.5s 淡入并自下 50px 滑入；各段依次落位 1.2 / 1.9 / 2.6 / 3.3s，按钮 4.0/4.2/4.4s。
// 每段落位用 impact 缩放：1 + 0.5 * exp(-15 * dt)（0.2s 内衰减到 1）。
const GO_WINDOW_OFFSET_Y = -20;
const GO_DIM_MAX = 0.65;
const GO_DIM_RATE = 2.0;
const GO_WIN_IN_DELAY = 0.2;
const GO_SLIDE_PX = 50;
const GO_TITLE_Y = 105;
const GO_LEFT_RATIO = 0.425;
const GO_RIGHT_RATIO = 0.580;
const GO_WAVE_Y = 148;
const GO_BEST_LABEL_Y = 150;
const GO_TIME_LABEL_Y = 185;
const GO_TIME_VALUE_Y = 205;
const GO_SHARED_INFO_Y = 241;
const GO_UNIT_NAME_Y = 237;
const GO_SPRITE_MUL = 2.15;         // 最强单位立绘 32px × 2.15
const GO_SPRITE_OFF_Y = -10;
const GO_BUTTON_Y_OFFSET = -95;
const GO_BUTTON_GAP = 14;
const GO_BTN_W = 44, GO_BTN_H = 48;
const GO_T_WAVE = 1.2, GO_T_TIME = 1.9, GO_T_UNIT = 2.6, GO_T_REWARD = 3.3;
const GO_T_BTN1 = 4.0, GO_T_BTN2 = 4.2, GO_T_BTN3 = 4.4;
const GO_IMPACT_AMP = 0.5, GO_IMPACT_DECAY = 15, GO_IMPACT_SEC = 0.2;
const GO_REWARD_COUNT_SEC = 1.0;
const GO_PRESS_SCALE = 0.95, GO_HOVER_SCALE = 1.15, GO_HOVER_RATE = 12, GO_PRESS_RATE = 20, GO_RELEASE_RATE = 10;
const GO_PENDING_SEC = 0.15;
const GO_TITLE_FONT = 22, GO_WAVE_FONT = 13, GO_BODY_FONT = 12;

/** 结算画面按钮（render.lua 6797-6857 + main.lua 16808-16845 的 hover/pressed 缩放） */
interface GameOverButton {
    root: Node;
    sprite: Sprite;
    kind: 'replay' | 'upgrade' | 'main';
    baseX: number;
    baseY: number;
    scale: number;
    hovered: boolean;
    pressed: boolean;
    opacity: UIOpacity;
}

export class GameOverView {
    private root: Node | null = null;
    private dim: Sprite | null = null;
    private window: Node | null = null;
    private winOpacity: UIOpacity | null = null;
    private bg: Sprite | null = null;
    private title: Label | null = null;
    private titleGfx: Node | null = null;
    private wave: Label | null = null;
    private timeLabel: Label | null = null;
    private timeValue: Label | null = null;
    private unitLabel: Label | null = null;
    private unitSprite: Sprite | null = null;
    private unitName: Label | null = null;
    private unitShadow: Graphics | null = null;
    private rewardIcon: Sprite | null = null;
    private rewardPlus: Label | null = null;
    private rewardNum: Label | null = null;
    private waveOpacity: UIOpacity | null = null;
    private timeOpacity: UIOpacity | null = null;
    private unitOpacity: UIOpacity | null = null;
    private rewardOpacity: UIOpacity | null = null;
    private btns: GameOverButton[] = [];
    private frames: Record<string, SpriteFrame> = {};
    private elapsed = 0;
    private active = false;
    private isClear = false;
    private pendingAction: string | null = null;
    private pendingT = 0;
    private bestUnit: any = null;
    private rewardTotal = 0;

    constructor(private readonly main: Main) {}

    // ================= 构建 =================
    build(): void {
        if (!this.main.content) return;
        const root = this.main.makeUINode(this.main.content, 'GameOverRoot', LUA_W, LUA_H, 0, 0);
        root.active = false;
        this.root = root;

        // 遮罩：同时吞掉点击，避免穿透到下方的拉杆 / 单位槽
        const dim = this.main.makeUISprite(root, 'goDim', LUA_W, LUA_H, 0, 0);
        dim.spriteFrame = this.main.whiteFrame;
        dim.color = new Color(0, 0, 0, 0);
        dim.node.on(Node.EventType.TOUCH_START, (e: any) => { if (e) e.propagationStopped = true; });
        dim.node.on(Node.EventType.TOUCH_END, (e: any) => { if (e) e.propagationStopped = true; });
        this.dim = dim;

        const win = this.main.makeUINode(root, 'goWindow', LUA_W, LUA_H, 0, -GO_WINDOW_OFFSET_Y);
        this.window = win;
        const winOp = win.addComponent(UIOpacity);
        winOp.opacity = 0;
        this.winOpacity = winOp;

        const bg = this.main.makeUISprite(win, 'goBg', LUA_W, LUA_H, 0, 0);
        this.bg = bg;

        // 标题背后的横向渐变条（左右透明 → 中间 0.8 黑）+ 上下 1px #625565 渐隐细线
        // 子节点局部 y = 180 - off：off 为相对窗口顶边(drawY)的原版偏移，窗口节点在世界 y=20
        const grad = this.main.makeUINode(win, 'goTitleGrad', 128, 42, 0, 180 - (GO_TITLE_Y + 13.5));
        this.titleGfx = grad;
        const gradW = 128, nStrip = 8, stripH = 42;
        for (let i = 0; i < nStrip; i++) {
            const u = (i + 0.5) / nStrip;
            const a = 1 - Math.abs(u - 0.5) * 2;      // 0（边缘）→ 1（中间）
            const sx = -gradW / 2 + gradW * (i + 0.5) / nStrip;
            const fill = this.main.makeUISprite(grad, 'goGrad' + i, gradW / nStrip + 0.5, stripH, sx, 0);
            fill.spriteFrame = this.main.whiteFrame;
            fill.color = new Color(0, 0, 0, Math.round(0.8 * a * 255));
            const top = this.main.makeUISprite(grad, 'goBarT' + i, gradW / nStrip + 0.5, 1, sx, stripH / 2 - 0.5);
            top.spriteFrame = this.main.whiteFrame;
            top.color = new Color(98, 85, 101, Math.round(a * 255));
            const bot = this.main.makeUISprite(grad, 'goBarB' + i, gradW / nStrip + 0.5, 1, sx, -stripH / 2 + 0.5);
            bot.spriteFrame = this.main.whiteFrame;
            bot.color = new Color(98, 85, 101, Math.round(a * 255));
        }

        const mkLabel = (nm: string, size: number, color: Color, x: number, y: number): Label => {
            const n = this.main.makeUINode(win, nm, 240, size + 4, x, y);
            n.getComponent(UITransform)!.setAnchorPoint(0.5, 0.5);
            const lb = n.addComponent(Label);
            lb.fontSize = size;
            lb.lineHeight = size + 2;
            lb.color = color;
            lb.horizontalAlign = Label.HorizontalAlign.CENTER;
            lb.verticalAlign = Label.VerticalAlign.CENTER;
            lb.overflow = Label.Overflow.NONE;
            if (this.main.pixelFont) this.main.setUiFontLb(lb);
            return lb;
        };

        this.title = mkLabel('goTitle', GO_TITLE_FONT, new Color(204, 102, 115, 255),
            0, 180 - (GO_TITLE_Y + GO_TITLE_FONT / 2));

        const leftX = LUA_W * GO_LEFT_RATIO - LUA_W / 2;
        const rightX = LUA_W * GO_RIGHT_RATIO - LUA_W / 2;

        this.wave = mkLabel('goWave', GO_WAVE_FONT, new Color(204, 204, 204, 255),
            leftX, 180 - (GO_WAVE_Y + GO_WAVE_FONT / 2));
        this.waveOpacity = this.wave.node.addComponent(UIOpacity);
        this.timeLabel = mkLabel('goTimeLabel', GO_BODY_FONT, new Color(179, 179, 179, 255),
            leftX, 180 - (GO_TIME_LABEL_Y + GO_BODY_FONT / 2));
        this.timeOpacity = this.timeLabel.node.addComponent(UIOpacity);
        this.timeValue = mkLabel('goTimeValue', GO_BODY_FONT, new Color(255, 255, 255, 255),
            leftX, 180 - (GO_TIME_VALUE_Y + GO_BODY_FONT / 2));
        this.unitLabel = mkLabel('goUnitLabel', GO_BODY_FONT, new Color(255, 217, 102, 255),
            rightX, 180 - (GO_BEST_LABEL_Y + GO_BODY_FONT / 2));
        this.unitLabel.string = t('ui_best_unit');
        this.unitOpacity = this.unitLabel.node.addComponent(UIOpacity);
        this.unitName = mkLabel('goUnitName', GO_BODY_FONT, new Color(255, 255, 255, 255),
            rightX, 180 - (GO_UNIT_NAME_Y + GO_BODY_FONT / 2));
        this.unitName.string = '-';

        // 最强单位立绘：32x32 idle 帧 × 2.15
        const spriteH = 32 * GO_SPRITE_MUL;
        const spriteCenterY = 180 - (GO_UNIT_NAME_Y + GO_SPRITE_OFF_Y) + spriteH / 2;
        const usp = this.main.makeUISprite(win, 'goUnitSprite', spriteH, spriteH, rightX, spriteCenterY);
        this.unitSprite = usp;

        // 脚底阴影（原版 Shadow.draw：宽 25 × 高 10 的椭圆）
        const shNode = this.main.makeUINode(win, 'goUnitShadow', 40, 20,
            rightX, 180 - (GO_UNIT_NAME_Y + GO_SPRITE_OFF_Y));
        const sh = shNode.addComponent(Graphics);
        sh.fillColor = new Color(0, 0, 0, 120);
        sh.ellipse(0, 0, 12.5, 5);
        sh.fill();
        this.unitShadow = sh;

        // 奖励块（originite 图标 1.5x + "+N"）：整体居中对齐左列
        const reward = this.main.makeUINode(win, 'goReward', 200, 24, leftX, 180 - (GO_SHARED_INFO_Y + 6));
        const icon = this.main.makeUISprite(reward, 'goRewardIcon', 24, 24, 0, -4);
        this.rewardIcon = icon;
        const plus = this.main.makeUINode(reward, 'goRewardPlus', 20, 16, 0, 0);
        plus.getComponent(UITransform)!.setAnchorPoint(0, 0.5);
        const plusLb = plus.addComponent(Label);
        plusLb.fontSize = GO_BODY_FONT;
        plusLb.lineHeight = GO_BODY_FONT + 2;
        plusLb.color = new Color(255, 255, 255, 255);
        plusLb.overflow = Label.Overflow.NONE;
        plusLb.string = '+';
        this.main.setUiFontLb(plusLb);
        this.rewardPlus = plusLb;
        const num = this.main.makeUINode(reward, 'goRewardNum', 120, 16, 0, 0);
        num.getComponent(UITransform)!.setAnchorPoint(0, 0.5);
        const numLb = num.addComponent(Label);
        numLb.fontSize = GO_BODY_FONT;
        numLb.lineHeight = GO_BODY_FONT + 2;
        numLb.color = new Color(255, 255, 255, 255);
        numLb.overflow = Label.Overflow.NONE;
        numLb.string = '0';
        this.main.setUiFontLb(numLb);
        this.rewardNum = numLb;

        // 按钮（gamendscreenagain / upgrade / next，44x48）
        const btnY = 180 - (360 + GO_BUTTON_Y_OFFSET + GO_BTN_H / 2);
        const kinds: ('replay' | 'upgrade' | 'main')[] = ['replay', 'upgrade', 'main'];
        for (let i = 0; i < 3; i++) {
            const sp = this.main.makeUISprite(win, 'goBtn' + i, GO_BTN_W, GO_BTN_H, 0, btnY);
            sp.node.active = false;
            const op = sp.node.addComponent(UIOpacity);
            op.opacity = 0;
            const btn: GameOverButton = {
                root: sp.node, sprite: sp, kind: kinds[i], baseX: 0, baseY: btnY,
                scale: 1, hovered: false, pressed: false, opacity: op,
            };
            sp.node.on(Node.EventType.MOUSE_ENTER, () => { btn.hovered = true; });
            sp.node.on(Node.EventType.MOUSE_LEAVE, () => { btn.hovered = false; });
            sp.node.on(Node.EventType.TOUCH_START, (e: any) => {
                if (e) e.propagationStopped = true;
                if (this.elapsed < GO_T_BTN1 || this.pendingAction) return;
                btn.pressed = true;
            });
            sp.node.on(Node.EventType.TOUCH_END, (e: any) => {
                if (e) e.propagationStopped = true;
                if (this.elapsed < GO_T_BTN1 || this.pendingAction) { btn.pressed = false; return; }
                this.onButton(btn.kind);
            });
            sp.node.on(Node.EventType.TOUCH_CANCEL, () => { btn.pressed = false; });
            this.btns.push(btn);
        }

        // 资源：窗背景 / 三按钮 / 精气图标
        const load = (key: string, path: string): void => {
            resources.load(path + '/spriteFrame', SpriteFrame, (err, f) => {
                if (err || !f) return;
                if (f.texture) f.texture.setFilters(Texture2D.Filter.NEAREST, Texture2D.Filter.NEAREST);
                this.frames[key] = this.main.cleanFrame(f);
                if (!this.active) return;
                if (key === 'clear' && this.isClear && this.bg) {
                    this.bg.spriteFrame = this.frames[key];
                } else if (key === 'defeat' && !this.isClear && this.bg) {
                    this.bg.spriteFrame = this.frames[key];
                } else if (key === 'icon' && this.rewardIcon) {
                    this.rewardIcon.spriteFrame = this.frames[key];
                }
            });
        };
        load('clear', 'textures/orig/background/menu/gamendscreen');
        load('defeat', 'textures/orig/background/menu/gamendscreendefeat');
        load('again', 'textures/orig/background/menu/gamendscreenagain');
        load('upgrade', 'textures/orig/background/menu/gamendscreenupgrade');
        load('next', 'textures/orig/background/menu/gamendscreennext');
        load('icon', 'textures/orig/icons/menu/originite');
        if (this.rewardIcon) this.rewardIcon.spriteFrame = this.frames['icon'] || null;
    }

    /** 标题 / 波次 / 时长 / 最强单位 / 奖励 一次性写入（原版 drawGameOverScreen 静态部分） */
    show(isClear: boolean): void {
        if (!this.root || this.active) return;
        this.active = true;
        this.isClear = isClear;
        this.elapsed = 0;
        this.pendingAction = null;
        this.pendingT = 0;
        this.main.showScreen(null);
        this.main.activePanel = 'GameOver';
        this.root.active = true;
        if (this.main.content) this.root.setSiblingIndex(this.main.content.children.length - 1);

        if (this.bg) this.bg.spriteFrame = this.frames[isClear ? 'clear' : 'defeat'] || null;

        if (this.title) {
            this.title.string = t(isClear ? 'ui_victory' : 'ui_defeat');
            this.title.color = isClear
                ? new Color(122, 209, 143, 255)      // 0.48 / 0.82 / 0.56
                : new Color(204, 102, 115, 255);     // 0.80 / 0.40 / 0.45
        }
        if (this.wave) this.wave.string = tf('ui_wave_fmt', gameManager.wave);
        const sec = Math.max(0, Math.floor(gameManager.runTimeSec));
        const mm = Math.floor(sec / 60), ss = sec % 60;
        if (this.timeLabel) this.timeLabel.string = t('ui_play_time');
        if (this.timeValue) {
            this.timeValue.string = (mm < 10 ? '0' : '') + mm + ':' + (ss < 10 ? '0' : '') + ss;
        }

        // 最强单位 = 战力最高的 roster 单位（原版 Power.powerSimple 取 max）
        let best: any = null, bestPower = -1;
        const units = rosterSystem.units || [];
        for (let i = 0; i < units.length; i++) {
            const u = units[i];
            const pw = Number(u && u.power) || 0;
            if (pw > bestPower) { bestPower = pw; best = u; }
        }
        this.bestUnit = best;
        if (this.unitSprite) {
            const arr = best ? this.main.battlefield.unitFrames[String(best.symbol)] : null;
            this.unitSprite.spriteFrame = (arr && arr[0]) || null;
            this.unitSprite.node.active = !!best && !!arr;
        }
        if (this.unitShadow) {
            this.unitShadow.node.active = !!best;
        }
        if (this.unitName) {
            this.unitName.string = best ? this.unitNameEn(best) : '-';
            this.unitName.color = this.gradeColor(best);
        }

        this.rewardTotal = Math.max(0, Math.floor(Number(gameManager.jungsuEarnedThisRun) || 0));
        if (this.rewardNum) this.rewardNum.string = '0';
        if (this.rewardIcon) this.rewardIcon.spriteFrame = this.frames['icon'] || null;

        // 按钮布局：失败三枚（重开 / 升级 / 主菜单），通关两枚（升级 / 主菜单，整体居中）
        const bw = GO_BTN_W, gap = GO_BUTTON_GAP;
        for (let i = 0; i < this.btns.length; i++) {
            const b = this.btns[i];
            let x = 0, active = true;
            if (isClear) {
                // 通关只有升级 / 主菜单两枚，整体居中（btn2X = -bw-gap/2，btn3X = +gap/2 → 中心 ±(bw/2+gap/2)）
                if (b.kind === 'replay') active = false;
                else x = b.kind === 'upgrade' ? -(bw / 2 + gap / 2) : (bw / 2 + gap / 2);
            } else {
                // 失败三枚：btn1X=-1.5bw-gap / btn2X=-bw/2 / btn3X=+bw/2+gap（均为左边，中心再加 bw/2）
                x = b.kind === 'replay' ? -(bw + gap) : (b.kind === 'upgrade' ? 0 : (bw + gap));
            }
            b.root.active = active;
            b.baseX = x;
            b.root.setPosition(x, b.baseY, 0);
            b.scale = 1;
            b.hovered = false;
            b.pressed = false;
            b.root.setScale(1, 1, 1);
            b.opacity.opacity = 0;
            const key = b.kind === 'replay' ? 'again' : (b.kind === 'upgrade' ? 'upgrade' : 'next');
            b.sprite.spriteFrame = this.frames[key] || null;
        }
        this.layoutReward(0);
    }

    /** 结算奖励块居中（图标 + "+" + 数字），随计数变化重排 */
    private layoutReward(value: number): void {
        if (!this.rewardIcon || !this.rewardPlus || !this.rewardNum) return;
        const iconW = 24;
        const plusW = this.labelWidth(this.rewardPlus);
        const numW = this.labelWidth(this.rewardNum);
        const totalW = iconW + 5 + plusW + 1 + numW;
        const blockX = -totalW / 2 - 2;      // config.lua rewardBlockOffsetX = -2
        this.rewardIcon.node.setPosition(blockX + iconW / 2, 2, 0);
        this.rewardPlus.node.setPosition(blockX + iconW + 5, 0, 0);
        this.rewardNum.node.setPosition(blockX + iconW + 5 + plusW + 1, 0, 0);
        if (this.rewardNum.string !== String(value)) this.rewardNum.string = String(value);
    }

    private labelWidth(lb: Label): number {
        try { (lb as any).updateRenderData(true); } catch (e) { /* 老版本无该 API */ }
        const ut = lb.node.getComponent(UITransform);
        return ut ? ut.contentSize.width : 0;
    }

    /** 单位显示名（原版 lang.translateUnitName + rank 派生名；按当前语言本地化） */
    private unitNameEn(u: any): string {
        if (!u) return '-';
        const sc = String(u.subclassName || u.subclass || '');
        if (sc) return classDisplayName(sc);
        const BY_SYM: Record<string, string> = {
            W: '전사', A: '궁수', S: '창병', M: '마법사', H: '기병', D: '결투사',
        };
        return classDisplayName(BY_SYM[String(u.symbol)] || '유닛');
    }

    /** 名字颜色随品阶（render.lua getBestUnitNameColor） */
    private gradeColor(u: any): Color {
        if (!u) return new Color(255, 255, 255, 255);
        const g = String(u.grade || 'normal');
        if (g === 'prism') return new Color(190, 176, 204, 255);
        if (g === 'advanced') return new Color(133, 224, 158, 255);
        if (g === 'rare') return new Color(112, 173, 245, 255);
        if (g === 'legendary') return new Color(252, 204, 82, 255);
        return new Color(255, 255, 255, 255);
    }

    /** 每帧时间轴：遮罩 / 窗体滑入 / 分段落位 / 奖励计数 / 按钮 hover-press 缩放 */
    update(dt: number): void {
        if (!this.active || !this.window) return;
        this.elapsed += dt;
        const t = this.elapsed;
        const winAlpha = Math.min(1, Math.max(0, (t - GO_WIN_IN_DELAY) * 2.0));

        if (this.dim) {
            const a = Math.min(GO_DIM_MAX, t * GO_DIM_RATE);
            this.dim.color = new Color(0, 0, 0, Math.round(a * 255));
        }
        if (this.winOpacity) this.winOpacity.opacity = Math.round(winAlpha * 255);
        const yOff = Math.floor((1 - winAlpha) * GO_SLIDE_PX);
        this.window.setPosition(0, -GO_WINDOW_OFFSET_Y - yOff, 0);

        const seg = (start: number): { alpha: number; scale: number } => {
            const d = t - start;
            if (d < 0) return { alpha: 0, scale: 1 };
            // 原版 getImpact：alpha 直接取 winAlpha（不做逐段淡入），只有缩放冲击
            const s = d < GO_IMPACT_SEC ? 1 + GO_IMPACT_AMP * Math.exp(-GO_IMPACT_DECAY * d) : 1;
            return { alpha: winAlpha, scale: s };
        };

        const apply = (node: Node | null, op: UIOpacity | null, st: { alpha: number; scale: number }): void => {
            if (!node) return;
            node.active = st.alpha > 0.001;
            node.setScale(st.scale, st.scale, 1);
            if (op) op.opacity = Math.round(Math.max(0, Math.min(1, st.alpha)) * 255);
        };

        // 波次 1.2s / 时长 1.9s / 最强单位 2.6s / 奖励 3.3s
        apply(this.wave ? this.wave.node : null, this.waveOpacity, seg(GO_T_WAVE));
        apply(this.timeLabel ? this.timeLabel.node : null, this.timeOpacity, seg(GO_T_TIME));
        if (this.timeValue) {
            this.timeValue.node.active = t >= GO_T_TIME;
            this.timeValue.node.setScale(seg(GO_T_TIME).scale, seg(GO_T_TIME).scale, 1);
        }
        const unitSt = seg(GO_T_UNIT);
        apply(this.unitLabel ? this.unitLabel.node : null, this.unitOpacity, unitSt);
        if (this.unitName) {
            this.unitName.node.active = unitSt.alpha > 0.001;
            this.unitName.node.setScale(unitSt.scale, unitSt.scale, 1);
        }
        if (this.unitSprite) {
            this.unitSprite.node.active = unitSt.alpha > 0.001 && !!this.bestUnit;
            this.unitSprite.node.setScale(unitSt.scale, unitSt.scale, 1);
            const arr = this.bestUnit ? this.main.battlefield.unitFrames[String(this.bestUnit.symbol)] : null;
            if (arr && arr.length > 0) this.unitSprite.spriteFrame = arr[this.main.battlefield.unitFrameIdx % arr.length];
        }

        const rw = seg(GO_T_REWARD);
        if (this.rewardIcon) {
            this.rewardIcon.node.parent!.active = rw.alpha > 0.001;
            this.rewardIcon.node.parent!.setScale(rw.scale, rw.scale, 1);
            const ac = this.rewardIcon.color;
            this.rewardIcon.color = new Color(ac.r, ac.g, ac.b, Math.round(rw.alpha * 255));
        }
        if (t >= GO_T_REWARD) {
            const countT = t - GO_T_REWARD;
            let p = Math.min(1, countT / GO_REWARD_COUNT_SEC);
            p = 1 - Math.pow(1 - p, 4);      // easeOutQuart
            this.layoutReward(Math.floor(this.rewardTotal * p));
        }

        // 按钮 4.0 / 4.2 / 4.4 依次淡入
        for (let i = 0; i < this.btns.length; i++) {
            const b = this.btns[i];
            if (!b.root.active) continue;
            const startIdx = b.kind === 'replay' ? GO_T_BTN1 : (b.kind === 'upgrade' ? GO_T_BTN2 : GO_T_BTN3);
            const d = t - startIdx;
            const a = d < 0 ? 0 : Math.min(1, d * 2) * winAlpha;
            b.opacity.opacity = Math.round(a * 255);
            const canHover = t >= GO_T_BTN1 && !this.pendingAction;
            const target = b.pressed ? GO_PRESS_SCALE : (canHover && b.hovered ? GO_HOVER_SCALE : 1);
            const rate = b.pressed ? GO_PRESS_RATE : (b.hovered ? GO_HOVER_RATE : GO_RELEASE_RATE);
            b.scale += (target - b.scale) * Math.min(1, dt * rate);
            b.root.setScale(b.scale, b.scale, 1);
        }

        // 待执行动作（原版 pendingGameOverTimer 0.15s → 复位按钮态再切场景）
        if (this.pendingAction) {
            this.pendingT -= dt;
            if (this.pendingT <= 0) {
                const action = this.pendingAction;
                this.pendingAction = null;
                for (let i = 0; i < this.btns.length; i++) this.btns[i].pressed = false;
                this.hide();
                if (action === 'restart') {
                    menuSystem.startRun();
                } else if (action === 'upgrade') {
                    this.main.progression.openUpgrade();
                } else {
                    menuSystem.open('menu');
                }
            }
        }
    }

    private onButton(kind: string): void {
        if (this.pendingAction) return;
        this.main.playClip('click');
        for (let i = 0; i < this.btns.length; i++) {
            const b = this.btns[i];
            if (b.kind === kind) b.pressed = true;
        }
        this.pendingAction = kind === 'replay' ? 'restart' : (kind === 'upgrade' ? 'upgrade' : 'menu');
        this.pendingT = GO_PENDING_SEC;
    }

    hide(): void {
        if (!this.active) return;
        this.active = false;
        this.elapsed = 0;
        this.pendingAction = null;
        this.pendingT = 0;
        if (this.root) this.root.active = false;
        if (this.main.activePanel === 'GameOver') this.main.activePanel = null;
    }

    /** 原版 F3/F4 开发键：直接进入失败 / 通关结算（只用于开发调试构建） */
    force(isClear: boolean): void {
        this.main.simActive = false;
        this.main.pendingEnding = null;
        this.main.endingDelay = 0;
        if (isClear) {
            gameManager.gameOver = true;
            gameManager.gameClear = true;
            gameManager.baseHP = Math.max(1, gameManager.baseHP);
            if (gameManager.wave < 10) gameManager.wave = 10;
        } else {
            gameManager.baseHP = 0;
            gameManager.gameOver = true;
            gameManager.gameClear = false;
        }
        this.show(isClear);
    }
}
