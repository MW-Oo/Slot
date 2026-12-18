/**
 * JACKPOT 横幅 + 怪物眼睛闪光 + 整机抖动（复刻原版 main.lua 9480-9665 / 3004-3033 /
 * 8810-8881 + config.lua ui.jackpotBanner / ui.monster.eyesShine）。
 * 只负责自身的节点 / 动画时序；场景节点、字体、环境微动画等宿主状态由 Main 提供。
 */
import { Color, Label, Node, Sprite, UIOpacity, UITransform, Vec2 } from 'cc';
import type { Main } from '../Main';
import { LUA_W, LUA_H } from './Layout';

// ================= JACKPOT 横幅（main.lua 9480-9665 / 3004-3033 + config.lua ui.jackpotBanner） =================
// 触发条件：1-5 号基准线（3 行 + 2 对角）全部中奖时弹出，文案恒为 "JACKPOT"。
// 定位：slotPanel 中心 (113,186) + offset(-20,-25) → Cocos (-227,19)。
const JACKPOT_TEXT = 'JACKPOT';
const JACKPOT_X = -227, JACKPOT_Y = 19;
const JACKPOT_FADE_IN = 0.20, JACKPOT_HOLD = 4.00, JACKPOT_FADE_OUT = 0.50;
const JACKPOT_FONT = 11;             // max(8, floor(14*0.8))
// 逐字「钢琴」跳动：每个字母依次上弹 sin(pi*u)*amp，整像素
const JACKPOT_WAVE_AMP = 8, JACKPOT_WAVE_DELAY = 0.08, JACKPOT_WAVE_BOUNCE = 0.26;
// 连续缩放脉冲：mul = max(minMul, 1 + amp*sin(2πft))
const JACKPOT_PULSE_AMP = 0.80, JACKPOT_PULSE_HZ = 1.0, JACKPOT_PULSE_MIN = 1.50;
const JACKPOT_OUTLINE_W = 2;
const JACKPOT_OUTLINE_COLOR = new Color(0x34, 0x27, 0x30, 255);
const JACKPOT_SHADOW_COLOR = new Color(0, 0, 0, 140);       // 0.55 alpha
const JACKPOT_SHADOW_DX = 1, JACKPOT_SHADOW_DY = 1;
// 横幅可见期间整机垂直抖动（整形到整像素，乘横幅 alpha 包络）
const JACKPOT_SHAKE_AMP = 3.0, JACKPOT_SHAKE_HZ = 2.8;
// 怪物眼睛闪光（config.lua ui.monster.eyesShine）：0.10→1.60 缓出缩放 + 1.10..1.60 脉冲
const EYE_SCALE_FROM = 0.10, EYE_SCALE_TO = 1.60, EYE_SCALE_SEC = 0.45, EYE_FADE_SEC = 0.25;
const EYE_PULSE_MIN = 1.10, EYE_PULSE_MAX = 1.60, EYE_PULSE_HZ = 1.8;
const EYE_L_X = 101, EYE_L_Y = 24, EYE_R_X = 78, EYE_R_Y = 24;   // 相对 monsterhead.png 左上角

export class JackpotBanner {
    private active = false;
    private t = 0;
    /** 横幅驱动的整机垂直抖动（Lua 系正=向下，整像素），宿主各层落位时读取 */
    shakeY = 0;
    private node: Node | null = null;
    private opacity: UIOpacity | null = null;
    private letters: Label[] = [];
    private letterX: number[] = [];
    /** 整机各层基准坐标（JACKPOT 抖动叠加用，宿主 bindUI 初始化） */
    basePos: Record<string, { x: number, y: number }> = {};
    /** 本轮中奖序列是否已触发过 JACKPOT（每条胜利序列只触发一次） */
    triggered = false;
    private eyeRoot: Node | null = null;
    private eyeOpacity: UIOpacity | null = null;
    private eyeSprites: Sprite[] = [];
    private eyeT = 0;
    private eyePulseT = 0;
    private eyeActive = false;
    private eyeSeenBanner = false;
    private eyeSustain = false;

    constructor(private readonly main: Main) {}

    /** 构建逐字 "JACKPOT" 标签 + 怪物眼睛闪光层（原版 main.lua 9480-9665 / 8810-8881） */
    build(root: Node): void {
        const n = this.main.makeUINode(root, 'jackpotBanner', 160, JACKPOT_FONT + 4, JACKPOT_X, JACKPOT_Y);
        this.node = n;
        this.opacity = n.addComponent(UIOpacity);
        this.opacity.opacity = 0;
        for (let i = 0; i < JACKPOT_TEXT.length; i++) {
            const lb = this.main.makeMenuLabel(n, 'jackpotLetter' + i, JACKPOT_TEXT.charAt(i), 0, 0, JACKPOT_FONT);
            lb.color = new Color(255, 255, 255, 255);
            lb.overflow = Label.Overflow.NONE;
            lb.enableOutline = true;
            lb.outlineColor = JACKPOT_OUTLINE_COLOR;
            lb.outlineWidth = JACKPOT_OUTLINE_W;
            lb.enableShadow = true;
            lb.shadowColor = JACKPOT_SHADOW_COLOR;
            lb.shadowOffset = new Vec2(JACKPOT_SHADOW_DX, -JACKPOT_SHADOW_DY);
            this.letters.push(lb);
            this.letterX.push(0);
        }
        n.active = false;
        // 原版 JACKPOT 画在槽位/摇杆之上、功能面板之下：排到 winHighlight 与 spinstick 之后
        const hl = root.getChildByName('winHighlight');
        const stick = root.getChildByName('spinstick');
        const anchorIdx = Math.max(hl ? hl.getSiblingIndex() : 0, stick ? stick.getSiblingIndex() : 0);
        n.setSiblingIndex(Math.min(root.children.length - 1, anchorIdx + 1));

        // 眼睛闪光：作为 monsterhead 子节点（原版 offset 相对 monsterhead.png 左上角）
        const head = this.main.layerMap['monsterhead'] ? this.main.layerMap['monsterhead'].node : null;
        if (head) {
            const er = this.main.makeUINode(head, 'eyeshineRoot', 1, 1, 0, 0);
            er.active = false;
            this.eyeRoot = er;
            this.eyeOpacity = er.addComponent(UIOpacity);
            this.eyeOpacity.opacity = 0;
            const mk = (name: string, lx: number, ly: number) => {
                // monsterhead 节点 640x360、anchor 0.5 → 左上原点 (0,0) 即局部 (-320,180)
                const sp = this.main.makeUISprite(er, name, 11, 11, lx - LUA_W / 2, LUA_H / 2 - ly);
                this.main.loadOrigFrame(sp, 'textures/orig/background/mainbackground/monstereyeshine');
                this.eyeSprites.push(sp);
            };
            mk('eyeshine_l', EYE_L_X, EYE_L_Y);
            mk('eyeshine_r', EYE_R_X, EYE_R_Y);
        }
    }

    /** 触发 JACKPOT：1-5 号基准线（3 行 + 2 对角）全部中奖时弹出，持续 4.7s */
    trigger(): void {
        if (this.active) return;
        this.active = true;
        this.t = 0;
        this.shakeY = 0;
        if (this.node) this.node.active = true;
        this.layout();
        // 眼睛闪光：scale-in 后常驻到横幅结束（原版 eyesShineFX.sustainUntilBannerEnd）
        this.eyeActive = true;
        this.eyeT = 0;
        this.eyePulseT = 0;
        this.eyeSeenBanner = false;
        this.eyeSustain = true;
        if (this.eyeRoot) this.eyeRoot.active = true;
    }

    /** 新一旋开始立即收起横幅（原版 main.lua 2481-2485） */
    hide(): void {
        this.active = false;
        this.t = 0;
        this.shakeY = 0;
        if (this.node && this.node.active) this.node.active = false;
    }

    /** 逐字量宽并居中排布（原版按字形宽度累加后整体居中） */
    private layout(): void {
        const ws: number[] = [];
        let total = 0;
        for (let i = 0; i < this.letters.length; i++) {
            const lb = this.letters[i];
            if (this.main.pixelFont) {
                lb.useSystemFont = false;
                lb.font = this.main.pixelFont;
            }
            lb.updateRenderData(true);
            const ut = lb.node.getComponent(UITransform);
            const w = ut ? ut.contentSize.width : JACKPOT_FONT;
            ws.push(w);
            total += w;
        }
        let x = -total / 2;
        for (let i = 0; i < this.letters.length; i++) {
            this.letterX[i] = x + ws[i] / 2;
            this.letters[i].node.setPosition(this.letterX[i], 0, 0);
            x += ws[i];
        }
    }

    /** 每帧：横幅 alpha 包络 / 缩放脉冲 / 逐字跳动 / 整机抖动，以及眼睛闪光 */
    update(dt: number): void {
        if (this.active) {
            this.t += dt;
            const tt0 = this.t;
            const total = JACKPOT_FADE_IN + JACKPOT_HOLD + JACKPOT_FADE_OUT;
            if (tt0 >= total) {
                this.hide();
            } else {
                let a = 1;
                if (tt0 < JACKPOT_FADE_IN) {
                    a = tt0 / JACKPOT_FADE_IN;
                } else if (tt0 >= JACKPOT_FADE_IN + JACKPOT_HOLD) {
                    a = 1 - (tt0 - JACKPOT_FADE_IN - JACKPOT_HOLD) / JACKPOT_FADE_OUT;
                }
                a = Math.max(0, Math.min(1, a));
                if (this.opacity) this.opacity.opacity = Math.round(255 * a);
                // 缩放脉冲：mul = max(minMul, 1 + amp*sin(2πft))
                const mul = Math.max(JACKPOT_PULSE_MIN,
                    1 + JACKPOT_PULSE_AMP * Math.sin(2 * Math.PI * JACKPOT_PULSE_HZ * tt0));
                if (this.node) this.node.setScale(mul, mul, 1);
                // 逐字钢琴跳动（J→A→C…）：sin(π*u)*amp 上弹后落回
                const n = this.letters.length;
                const cycle = n * JACKPOT_WAVE_DELAY + JACKPOT_WAVE_BOUNCE;
                const tt = cycle > 0 ? (tt0 % cycle) : tt0;
                for (let i = 0; i < n; i++) {
                    const li = tt - i * JACKPOT_WAVE_DELAY;
                    let dy = 0;
                    if (li >= 0 && li < JACKPOT_WAVE_BOUNCE) {
                        dy = Math.round(Math.sin(Math.PI * li / JACKPOT_WAVE_BOUNCE) * JACKPOT_WAVE_AMP);
                    }
                    this.letters[i].node.setPosition(this.letterX[i], dy, 0);
                }
                // 整机垂直抖动：sin*amp*alpha，量化到整像素
                const sdy = Math.sin(2 * Math.PI * JACKPOT_SHAKE_HZ * tt0) * JACKPOT_SHAKE_AMP * a;
                this.shakeY = Math.floor(sdy + 0.5);
            }
        } else {
            this.shakeY = 0;
        }
        this.updateEyeshine(dt);
    }

    /** 眼睛闪光：0.45s 缓出放大 0.10→1.60，0.25s 淡入；之后 1.10..1.60 脉冲直到横幅结束 */
    private updateEyeshine(dt: number): void {
        if (!this.eyeRoot || this.eyeSprites.length === 0) return;
        const bannerOn = this.active;
        if (this.eyeActive) this.eyeT += dt;
        const doneScale = this.eyeT >= EYE_SCALE_SEC;
        if (bannerOn) this.eyeSeenBanner = true;
        if (bannerOn || this.eyeActive) this.eyePulseT += dt;
        if (!bannerOn) {
            if (this.eyeSeenBanner && this.eyeSustain) {
                this.eyeActive = false;
                this.eyeT = 0;
                this.eyePulseT = 0;
                this.eyeSustain = false;
                this.eyeSeenBanner = false;
            } else if (doneScale && !this.eyeSustain) {
                this.eyeActive = false;
                this.eyeT = 0;
                this.eyePulseT = 0;
            }
        }
        const show = this.eyeActive || bannerOn;
        if (this.eyeRoot.active !== show) this.eyeRoot.active = show;
        if (!show) return;
        const t = Math.max(0, Math.min(this.eyeT / EYE_SCALE_SEC, 1));
        const e = 1 - (1 - t) * (1 - t) * (1 - t);      // ease-out cubic
        let scale = EYE_SCALE_FROM + (EYE_SCALE_TO - EYE_SCALE_FROM) * e;
        if (t >= 1) {
            const u = 0.5 * (Math.sin(this.eyePulseT * 2 * Math.PI * EYE_PULSE_HZ) + 1);
            scale = EYE_PULSE_MIN + (EYE_PULSE_MAX - EYE_PULSE_MIN) * u;
        }
        const alpha = Math.max(0, Math.min(this.eyeT / EYE_FADE_SEC, 1));
        if (this.eyeOpacity) this.eyeOpacity.opacity = Math.round(255 * alpha);
        for (let i = 0; i < this.eyeSprites.length; i++) {
            this.eyeSprites[i].node.setScale(scale, scale, 1);
        }
    }

    /**
     * 把 JACKPOT 抖动叠加到整机各层（原版 getJackpotShakeY 参与 slotbackground / slotrope /
     * monster / nudge / spinstick 的绘制坐标）。Lua 正=向下 → Cocos 取负。
     * 同时统一落位环境微动画（呼吸 / 摆绳）与中奖挤压偏移，避免多处 setPosition 互相覆盖。
     */
    applyShake(): void {
        const content = this.main.content;
        if (!content) return;
        const sh = this.shakeY;
        for (const nm in this.basePos) {
            const node = content.getChildByName(nm);
            if (!node) continue;
            const b = this.basePos[nm];
            let ox = 0, oy = 0;
            if (nm === 'slotbackground') {
                ox = this.main.reel.jitX + this.main.hud.goldDenyDX;
                oy = this.main.reel.jitY;
            } else if (nm === 'monsterhead') {
                oy = this.main.ambient.headBreathY;
            } else if (nm === 'slotrope') {
                oy = this.main.ambient.ropeSwayY;
            }
            node.setPosition(b.x + ox, b.y + oy - sh, 0);
        }
    }
}
