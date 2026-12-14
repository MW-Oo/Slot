/**
 * 表现层效果状态机（完整复刻第 7 轮）。
 *
 * 【职责】把「飘字 / 中奖彩带 / 屏幕震动 / 全屏闪光 / 暗角 / 金币数字跳动 /
 * 单位阴影 / tooltip 长按」全部收敛成一个纯数据、dt 驱动的状态机。
 * 本文件不 import cc、不持有任何 Node/Sprite/Label/Graphics 引用，
 * 因此可以直接在无头 Node 里跑断言（其它 System 层模块也是这个约定）。
 *
 * 【渲染分工】assets/main.scene 里的 FxLayer 节点树提供全部渲染载体：
 *   fxGraphics   —— 阴影椭圆 / 彩带矩形 / 暗角边框（每帧 clear 重画）
 *   fxFlash      —— 全屏白图 Sprite，仅改 Color.a
 *   fx_float_0..11 —— 固定 12 个 Label 槽位，按 active 显隐
 *   FxTooltip    —— 长按 0.4s 显示的说明卡
 * Main.ts 的 bindFxUI() / updateFx() 只做「状态 → 节点属性」的单向映射，
 * 绝不 new Node / addComponent 拼 UI（可视化编辑优先铁律）。
 *
 * 【确定性】内部 LCG，不使用 Math.random；同一 seed + 同一 dt 序列结果完全一致。
 *
 * 【坐标系】所有 x/y 都是 Content 局部坐标（中心原点、y 向上，虚拟 640x360），
 * 与 main.scene 里 FxLayer 的 UITransform 一致。
 */
export const FX_FLOAT_SLOTS = 12;
export const FX_PARTICLE_SLOTS = 48;
export const FX_TOOLTIP_HOLD = 0.4;

export interface FxRGB {
    r: number;
    g: number;
    b: number;
}

export const FX_COLORS: Record<string, FxRGB> = {
    gold: { r: 235, g: 209, b: 115 },
    damage: { r: 255, g: 128, b: 118 },
    crit: { r: 255, g: 224, b: 128 },
    heal: { r: 150, g: 235, b: 170 },
    coin: { r: 212, g: 180, b: 106 },
    info: { r: 225, g: 230, b: 245 },
    danger: { r: 235, g: 100, b: 100 },
};

/** 中奖彩带调色板：原版 win 高亮淡金 + 品阶色 */
const CONFETTI_PALETTE: FxRGB[] = [
    { r: 235, g: 209, b: 115 },
    { r: 255, g: 236, b: 170 },
    { r: 215, g: 180, b: 106 },
    { r: 190, g: 226, b: 245 },
    { r: 232, g: 176, b: 196 },
    { r: 255, g: 255, b: 255 },
];

export interface FxFloat {
    active: boolean;
    text: string;
    x: number;
    y: number;
    vx: number;
    vy: number;
    life: number;
    maxLife: number;
    r: number;
    g: number;
    b: number;
    scale: number;
}

export interface FxParticle {
    active: boolean;
    x: number;
    y: number;
    vx: number;
    vy: number;
    life: number;
    maxLife: number;
    size: number;
    rot: number;
    spin: number;
    r: number;
    g: number;
    b: number;
}

/** 单位脚下的椭圆阴影，由 Main 每帧从战场单位槽位采集 */
export interface FxShadow {
    x: number;
    y: number;
    rx: number;
    ry: number;
    alpha: number;
}

export interface FxTooltip {
    title: string;
    body: string;
}

/**
 * HUD 说明文案（全英文：像素字体 ark-pixel-10px 只支持拉丁字符）。
 * 键与 main.scene 里的节点名一一对应，便于场景里直接改文案。
 */
export const TOOLTIPS: Record<string, FxTooltip> = {
    spinstick: { title: 'SPIN', body: '6 SPINS PER WAVE.\nCOST 100 > 150 > 200 > 250 > 300 > 350.' },
    nudge0: { title: 'NUDGE 1', body: 'PUSH COLUMN 1 DOWN\nONE CELL AFTER A SPIN.' },
    nudge1: { title: 'NUDGE 2', body: 'PUSH COLUMN 2 DOWN\nONE CELL AFTER A SPIN.' },
    nudge2: { title: 'NUDGE 3', body: 'PUSH COLUMN 3 DOWN\nONE CELL AFTER A SPIN.' },
    btn_battle: { title: 'BATTLE', body: 'SEND THE WHOLE ARMY\nAGAINST THIS WAVE.' },
    btn_units: { title: 'UNITS', body: 'PROMOTE OR EVOLVE\nYOUR SUMMONED UNITS.' },
    btn_quests: { title: 'QUESTS', body: 'CLAIM REWARDS AND\nUNLOCK TASK STONES.' },
    btn_marks: { title: 'MARKS', body: 'IMPRINTS GIVE PASSIVE\nBONUSES TO EVERY RUN.' },
    btn_menu: { title: 'MENU', body: 'BACK TO THE TITLE SCREEN.' },
    btn_shop: { title: 'SHOP', body: 'BUY ITEMS WITH COINS.\nITEMS PERSIST FOR THE RUN.' },
    btn_core: { title: 'CORE', body: 'CHOOSE ONE RELIC.\nONE FREE REROLL.' },
    btn_upgrade: { title: 'UPGRADES', body: 'SPEND STONES ON\nPERMANENT BONUSES.' },
    btn_settings: { title: 'SETTINGS', body: 'TOGGLE THE TUTORIAL.' },
    coins: { title: 'COINS', body: 'WON AT WAVE SETTLEMENT,\nNEVER FROM A SLOT WIN.' },
    spins: { title: 'SPINS LEFT', body: 'THE WAVE ENDS AFTER\nALL SPINS ARE USED.' },
    jungsu: { title: 'JUNGSU', body: '+1 EACH WAVE. +5 BOSS,\n+3 JUDGEMENT, +2 JACKPOT.' },
    base_hp: { title: 'BASE HP', body: 'LOSING A WAVE COSTS HP.\nAT 0 THE RUN ENDS.' },
    spin_cost: { title: 'SPIN COST', body: 'RISES BY 50 EACH SPIN,\nRESET EVERY WAVE.' },
    wave2: { title: 'WAVE', body: 'CLEAR 10 / 20 / 30 WAVES\nON EASY / NORMAL / HARD.' },
};

function blankFloat(): FxFloat {
    return {
        active: false, text: '', x: 0, y: 0, vx: 0, vy: 0,
        life: 0, maxLife: 1, r: 255, g: 255, b: 255, scale: 1,
    };
}

function blankParticle(): FxParticle {
    return {
        active: false, x: 0, y: 0, vx: 0, vy: 0,
        life: 0, maxLife: 1, size: 3, rot: 0, spin: 0,
        r: 255, g: 255, b: 255,
    };
}

function clamp01(v: number): number {
    return v < 0 ? 0 : (v > 1 ? 1 : v);
}

export class FxSystem {
    floats: FxFloat[] = [];
    particles: FxParticle[] = [];
    shadows: FxShadow[] = [];

    // 屏幕震动
    shakeAmp = 0;
    shakeDur = 0;
    shakeLeft = 0;
    shakeX = 0;
    shakeY = 0;

    // 全屏闪光
    flashR = 255;
    flashG = 255;
    flashB = 255;
    flashMaxA = 0;
    flashA = 0;
    flashLeft = 0;
    flashDur = 0;

    /** 受击暗角 0..1，线性衰减 */
    vignette = 0;

    // 金币数字跳动
    coinDisplay = 0;
    coinTarget = 0;
    coinFrom = 0;
    coinT = 0;
    coinDur = 0.45;
    coinInit = false;
    coinPop = 0;

    baseHP = 5;

    // tooltip 长按
    tooltipKey = '';
    tooltipX = 0;
    tooltipY = 0;
    tooltipHold = 0;
    private tooltipPending = '';

    seed = 0x1a2b3c4d;
    time = 0;

    constructor() {
        this.reset();
    }

    /** 固定种子 LCG：保证预览图 / 单测 / 真机三层表现一致 */
    rand(): number {
        this.seed = (Math.imul(this.seed, 1664525) + 1013904223) >>> 0;
        return this.seed / 4294967296;
    }

    reset(): void {
        this.floats = [];
        this.particles = [];
        for (let i = 0; i < FX_FLOAT_SLOTS; i++) this.floats.push(blankFloat());
        for (let i = 0; i < FX_PARTICLE_SLOTS; i++) this.particles.push(blankParticle());
        this.shadows = [];
        this.shakeAmp = 0;
        this.shakeDur = 0;
        this.shakeLeft = 0;
        this.shakeX = 0;
        this.shakeY = 0;
        this.flashMaxA = 0;
        this.flashA = 0;
        this.flashLeft = 0;
        this.flashDur = 0;
        this.vignette = 0;
        this.coinDisplay = 0;
        this.coinTarget = 0;
        this.coinFrom = 0;
        this.coinT = 0;
        this.coinInit = false;
        this.coinPop = 0;
        this.baseHP = 5;
        this.tooltipKey = '';
        this.tooltipX = 0;
        this.tooltipY = 0;
        this.tooltipHold = 0;
        this.tooltipPending = '';
        this.seed = 0x1a2b3c4d;
        this.time = 0;
    }

    // ---------------- 触发器 ----------------

    /** 飘字：优先取空闲槽，池满时抢占剩余寿命最短的那个 */
    float(text: string, x: number, y: number, color: FxRGB, scale?: number): number {
        let slot = -1;
        let oldest = Number.POSITIVE_INFINITY;
        for (let i = 0; i < this.floats.length; i++) {
            const f = this.floats[i];
            if (!f.active) { slot = i; break; }
            if (f.life < oldest) { oldest = f.life; slot = i; }
        }
        if (slot < 0) return -1;
        const f = this.floats[slot];
        f.active = true;
        f.text = String(text);
        f.x = x;
        f.y = y;
        f.vx = (this.rand() * 2 - 1) * 16;
        f.vy = 34 + this.rand() * 14;
        f.maxLife = 0.85;
        f.life = f.maxLife;
        f.r = color.r; f.g = color.g; f.b = color.b;
        f.scale = scale || 1;
        return slot;
    }

    /** 命中飘字：-N / CRIT -N */
    hit(value: number, x: number, y: number, crit: boolean): number {
        const dmg = Math.max(1, Math.round(Number(value) || 1));
        const label = crit ? `CRIT -${dmg}` : `-${dmg}`;
        return this.float(label, x, y, crit ? FX_COLORS.crit : FX_COLORS.damage, crit ? 1.35 : 1);
    }

    /** 彩带爆发：从 (x,y) 向四周抛粒子；返回实际生成数 */
    burst(x: number, y: number, count: number): number {
        let spawned = 0;
        const want = Math.max(0, Math.floor(count));
        for (let k = 0; k < want; k++) {
            let slot = -1;
            for (let i = 0; i < this.particles.length; i++) {
                if (!this.particles[i].active) { slot = i; break; }
            }
            if (slot < 0) break;
            const p = this.particles[slot];
            const ang = this.rand() * Math.PI * 2;
            const spd = 55 + this.rand() * 145;
            const c = CONFETTI_PALETTE[Math.floor(this.rand() * CONFETTI_PALETTE.length)];
            p.active = true;
            p.x = x + (this.rand() * 2 - 1) * 26;
            p.y = y + (this.rand() * 2 - 1) * 16;
            p.vx = Math.cos(ang) * spd;
            p.vy = Math.abs(Math.sin(ang) * spd) + 45;
            p.maxLife = 0.7 + this.rand() * 0.7;
            p.life = p.maxLife;
            p.size = 2 + this.rand() * 3;
            p.rot = this.rand() * Math.PI;
            p.spin = (this.rand() * 2 - 1) * 9;
            p.r = c.r; p.g = c.g; p.b = c.b;
            spawned++;
        }
        return spawned;
    }

    /** 老虎机中奖：连线越多彩带越多 + 淡金闪光 + 轻震动 */
    win(lines: number, x: number, y: number): number {
        const n = this.burst(x, y, 10 + Math.max(0, Math.min(8, lines)) * 6);
        this.flash(235, 209, 115, 0.16, 0.22);
        this.shake(1.6, 0.18);
        return n;
    }

    /** 通关：满屏彩带 */
    stageClear(x: number, y: number): number {
        const n = this.burst(x, y, FX_PARTICLE_SLOTS);
        this.flash(255, 236, 170, 0.34, 0.6);
        return n;
    }

    shake(amp: number, dur: number): void {
        const a = Math.abs(Number(amp) || 0);
        const d = Math.max(0.01, Number(dur) || 0.2);
        // 强震动优先，避免连续轻震动覆盖掉重击
        if (a < this.shakeAmp && this.shakeLeft > 0) return;
        this.shakeAmp = a;
        this.shakeDur = d;
        this.shakeLeft = d;
    }

    flash(r: number, g: number, b: number, alpha: number, dur: number): void {
        const a = clamp01(Number(alpha) || 0);
        if (a <= this.flashA && this.flashLeft > 0) return;
        this.flashR = r; this.flashG = g; this.flashB = b;
        this.flashMaxA = a;
        this.flashA = a;
        this.flashDur = Math.max(0.01, Number(dur) || 0.2);
        this.flashLeft = this.flashDur;
    }

    /** 基地受击：暗角脉冲 + 红闪 + 强震动 */
    baseDamage(): void {
        this.vignette = 1;
        this.flash(235, 70, 70, 0.3, 0.4);
        this.shake(7, 0.42);
    }

    /**
     * 设置基地 HP：下降才触发受击表现，上升（Damage Recovery 词条）显示绿色回血。
     * 返回 HP 变化量。
     */
    setBaseHP(v: number): number {
        const nv = Math.max(0, Math.floor(Number(v) || 0));
        const delta = nv - this.baseHP;
        this.baseHP = nv;
        if (delta < 0) this.baseDamage();
        return delta;
    }

    /** 金币数字跳动：首次调用立即对齐，后续返回变化量供 Main 生成 +N 飘字 */
    setCoins(v: number): number {
        const nv = Math.max(0, Math.floor(Number(v) || 0));
        if (!this.coinInit) {
            this.coinInit = true;
            this.coinDisplay = nv;
            this.coinTarget = nv;
            this.coinFrom = nv;
            this.coinT = this.coinDur;
            return 0;
        }
        const delta = nv - this.coinTarget;
        if (delta === 0) return 0;
        this.coinFrom = this.coinDisplay;
        this.coinTarget = nv;
        this.coinT = 0;
        return delta;
    }

    coinText(): string {
        return `${Math.round(this.coinDisplay)}`;
    }

    setShadows(list: FxShadow[]): void {
        this.shadows = Array.isArray(list) ? list : [];
    }

    // ---------------- tooltip ----------------

    pressTooltip(key: string, x: number, y: number): void {
        if (!TOOLTIPS[key]) return;
        this.tooltipPending = key;
        this.tooltipX = x;
        this.tooltipY = y;
        this.tooltipHold = 0;
    }

    releaseTooltip(): void {
        this.tooltipPending = '';
        this.tooltipKey = '';
        this.tooltipHold = 0;
    }

    tooltip(): FxTooltip | null {
        return this.tooltipKey ? (TOOLTIPS[this.tooltipKey] || null) : null;
    }

    // ---------------- 每帧推进 ----------------

    update(dtRaw: number): void {
        // 切后台 / 断点回来时 dt 可能非常大，钳制避免一帧清空全部特效
        const dt = Math.max(0, Math.min(0.1, Number(dtRaw) || 0));
        this.time += dt;

        for (let i = 0; i < this.floats.length; i++) {
            const f = this.floats[i];
            if (!f.active) continue;
            f.life -= dt;
            if (f.life <= 0) { f.life = 0; f.active = false; continue; }
            f.x += f.vx * dt;
            f.y += f.vy * dt;
            f.vy -= 34 * dt;
        }

        for (let i = 0; i < this.particles.length; i++) {
            const p = this.particles[i];
            if (!p.active) continue;
            p.life -= dt;
            if (p.life <= 0) { p.life = 0; p.active = false; continue; }
            p.vy -= 210 * dt;
            p.vx -= p.vx * 0.6 * dt;
            p.x += p.vx * dt;
            p.y += p.vy * dt;
            p.rot += p.spin * dt;
        }

        if (this.shakeLeft > 0) {
            this.shakeLeft -= dt;
            const k = Math.max(0, this.shakeLeft / Math.max(0.01, this.shakeDur));
            const amp = this.shakeAmp * k * k;
            this.shakeX = (this.rand() * 2 - 1) * amp;
            this.shakeY = (this.rand() * 2 - 1) * amp;
            if (this.shakeLeft <= 0) {
                this.shakeLeft = 0;
                this.shakeAmp = 0;
                this.shakeX = 0;
                this.shakeY = 0;
            }
        } else {
            this.shakeX = 0;
            this.shakeY = 0;
        }

        if (this.flashLeft > 0) {
            this.flashLeft -= dt;
            this.flashA = this.flashMaxA * Math.max(0, this.flashLeft / Math.max(0.01, this.flashDur));
            if (this.flashLeft <= 0) { this.flashLeft = 0; this.flashA = 0; }
        } else {
            this.flashA = 0;
        }

        if (this.vignette > 0) this.vignette = Math.max(0, this.vignette - dt * 1.8);

        if (this.coinT < this.coinDur) {
            this.coinT += dt;
            const u = clamp01(this.coinT / this.coinDur);
            const e = 1 - Math.pow(1 - u, 3);
            this.coinDisplay = this.coinFrom + (this.coinTarget - this.coinFrom) * e;
            this.coinPop = Math.sin(u * Math.PI);
            if (this.coinT >= this.coinDur) {
                this.coinDisplay = this.coinTarget;
                this.coinPop = 0;
            }
        } else if (this.coinPop > 0) {
            this.coinPop = Math.max(0, this.coinPop - dt * 3);
        }

        if (this.tooltipPending) {
            this.tooltipHold += dt;
            if (this.tooltipHold >= FX_TOOLTIP_HOLD) this.tooltipKey = this.tooltipPending;
        }
    }

    // ---------------- 渲染辅助（纯函数，便于单测） ----------------

    floatAlpha(f: FxFloat): number {
        if (!f.active) return 0;
        return clamp01((f.life / Math.max(0.01, f.maxLife)) * 1.7);
    }

    particleAlpha(p: FxParticle): number {
        if (!p.active) return 0;
        return clamp01((p.life / Math.max(0.01, p.maxLife)) * 1.4);
    }

    /** 粒子翻滚：用 cos/sin 把旋转近似成长宽变化（Graphics.fillRect 不带旋转） */
    particleSize(p: FxParticle): { w: number; h: number } {
        const c = Math.abs(Math.cos(p.rot));
        const s = Math.abs(Math.sin(p.rot));
        return {
            w: Math.max(1, p.size * (0.45 + 0.55 * c)),
            h: Math.max(1, p.size * (0.45 + 0.55 * s)),
        };
    }

    activeFloatCount(): number {
        let n = 0;
        for (let i = 0; i < this.floats.length; i++) if (this.floats[i].active) n++;
        return n;
    }

    activeParticleCount(): number {
        let n = 0;
        for (let i = 0; i < this.particles.length; i++) if (this.particles[i].active) n++;
        return n;
    }
}

export const fxSystem = new FxSystem();
