/**
 * 卷轴滚动 / 中奖高亮 / 落定回弹 / nudge 按钮 / 拉杆摇杆（复刻原版 src/game/slot.lua 527-1050、
 * render.lua drawGrid 2967-3217、main.lua winSeq / nudgeBtnAnims / spinstick）。
 * 只负责老虎机本体的动画与描边；场景节点、资源缓存、字体等服务由宿主 Main 提供。
 */
import {
    Color, Graphics, Mask, Node, Rect, Sprite, SpriteFrame, Texture2D, resources,
} from 'cc';
import type { Main } from '../Main';
import { luaPos } from './Layout';
import { SLOT_LINES } from '../Game/Slot/SlotCore';
import { REEL_VMAX, REEL_ACCEL_SEC } from '../Game/Slot/SlotMachine';
import { gameManager } from '../Manager/GameManager';
import { battleManager } from '../Game/Battle/BattleManager';

// ui.slot: cellSize=floor(96*0.8*0.58)=44, gutter=2 => gridW=132（与宿主 cell0..cell8 场景几何一致）
const GRID_X = 26, GRID_Y = 100, CELL = 44;
const SYMBOL_DRAW = 32;     // drawSymbol: 32x32 图标按 s=1 原尺寸居中

const NUDGE_W = 39, NUDGE_H = 28;    // nudgebutton.png 左/右半各 39x28
const STICK_W = 38, STICK_H = 150;   // spinstick.png 7 帧，每帧 38x150

const NUDGE_SLIDE_SEC = 0.18;                       // nudge 滑格动画时长
const NUDGE_BTN_SEC = 0.12;                         // nudge 按钮按下态停留时长
const STICK_FRAME_SEC = 0.08;                       // config.lua ui.spinstick.animSpeedSecPerFrame

// 卷轴滚动（原版 src/game/slot.lua 527-538：vmax=18 格/秒，accelTime=0.15，settleTime=0.20）
// REEL_VMAX / REEL_ACCEL_SEC 由 SlotMachine 导出（时序以逻辑层为准），此处只留视图参数。
const REEL_COLS_PER_WINDOW = 5;                      // 每列裁剪窗口内的符号精灵数
const REEL_HIT_SEC = 0.50;                           // 落定回弹时长（slot.lua hit.dur）
const REEL_HIT_AMP_CELL = 0.20;                      // 落定回弹幅度（单位=格）

// 中奖高亮（render.lua drawGrid 3108-3217 / config.lua 1464-1481 / main.lua 5157 winSeq）
const WIN_SEQ_DUR = 0.55;                           // main.lua winSeq.dur，期间锁 spin
const WIN_HL_DUR = 0.35;                            // render.lua win.d，脉冲时长
const WIN_PULSE_AMP = 0.12;                         // config.lua ui.slot.winPulse.amp
const WIN_OUTLINE_PX = 2;                           // config.lua winOutlinePixelMul=2.0
const WIN_WOBBLE_AMP = 3.0;                         // config.lua winSymbolWobble.ampPx
const WIN_WOBBLE_HZ = 5.0;                          // config.lua winSymbolWobble.freq
const WIN_OUTLINE_RGB = { r: 235, g: 209, b: 115 }; // render.lua normal 品阶 {0.92,0.82,0.45}
// 中奖描边按品阶着色（render.lua 3188-3195：normal 淡金 / advanced 绿 / rare 蓝 / legendary 金 / prism 浅紫）
const WIN_GRADE_RGB: Record<string, { r: number; g: number; b: number }> = {
    normal:    { r: 235, g: 209, b: 115 },  // {0.92, 0.82, 0.45}
    advanced:  { r: 140, g: 217, b: 140 },  // {0.55, 0.85, 0.55}
    rare:      { r: 112, g: 173, b: 245 },  // {0.44, 0.68, 0.96}
    legendary: { r: 252, g: 204, b: 56 },   // {0.99, 0.80, 0.22}
    prism:     { r: 179, g: 166, b: 191 },  // 非 shader 兜底 {0.70, 0.65, 0.75}
};

// 旋转中机器抖动 + 启动冲击（config.lua 1451-1463 spinShake / spinImpact）
const SPIN_SHAKE_AMP = 4, SPIN_SHAKE_FA = 1.0, SPIN_SHAKE_FB = 1.6, SPIN_SHAKE_MIXA = 0.70, SPIN_SHAKE_PB = 0.8;
const SPIN_IMPACT_AMP = 3.6, SPIN_IMPACT_DUR = 0.18, SPIN_IMPACT_FREQ = 12;  // spinImpact 仅给 amp/dur，freq 取快速 thump

// 中奖逐线挤压 + 抖动 + 整屏微震（config.lua lineHitSquash / screenShake）
const WIN_SQUASH_AMP = 0.04, WIN_SQUASH_DUR = 0.40;
const WIN_LHSQUASH_SHAKE_AMP = 2.0, WIN_LHSQUASH_SHAKE_FREQ = 5;
const WIN_SCREEN_AMP = 0.7, WIN_SCREEN_DUR = 0.30, WIN_SCREEN_FREQ = 22;
const WIN_LHSQUASH_BYLINE: number[] = [0, 0.55, 0.75, 1.0, 1.5, 2.0];   // index by nLines(1..5)
const WIN_SCREEN_BYLINE: number[] = [0, 0.5, 0.7, 1.0, 1.25, 1.5];

const ROLL_SYMBOLS: string[] = ['W', 'A', 'S', 'M', 'H', 'D', 'Joker'];

export class ReelView {
    // 3x3 符号格（场景 cell0..cell8）+ 回弹基准 y
    private cellIcons: Sprite[] = [];
    private cellBaseY: number[] = [];
    // 卷轴连续滚动（原版 render.lua 2967 起：按 rc.pos 平滑位移 + 逐列裁剪）
    private cols: { root: Node; syms: Sprite[]; baseX: number; baseY: number }[] = [];
    private seed: number[] = [0, 0, 0];
    private visible: boolean[] = [false, false, false];
    /** 起转瞬间该列原来的三个符号：作为虚拟序列的「当前位置」，避免起步时符号突变 */
    private prev: string[][] = [[], [], []];
    /** 旋转抖动施加在符号区（不是整机贴图）上的 Y 偏移 */
    private shakeY = 0;
    // 中奖连线高亮（render.lua drawGrid outline + winPulse）
    private winGfx: Graphics | null = null;
    private cells: boolean[] = [];
    /** 中奖演出剩余时长（宿主输入门控 `reel.winTimer > 0` 直接读） */
    winTimer = 0;
    // 中奖逐线分阶段揭示（config lineHitSquash 按揭示序取 ampByLine）
    private lines: number[] = [];
    private lineCells: number[][] = [];
    private revealT = 0;
    private revealed = 0;
    private revealStep = 0.09;
    private color: Color = new Color(WIN_OUTLINE_RGB.r, WIN_OUTLINE_RGB.g, WIN_OUTLINE_RGB.b, 255);

    // 旋转触觉反馈：spinShake（整机垂直抖）/ spinImpact（启动整屏 thump）
    private prevSpin = false;
    private impactT = 0;
    /** 旋转启动冲击的整屏偏移（宿主 updateFx 叠加到 Content） */
    impactX = 0;
    impactY = 0;
    // 中奖逐线挤压/抖动/整屏微震（lineHitSquash / screenShake）
    private fxT = 0;
    private fxAmp = 0;
    private fxJit = 0;
    private screenT = 0;
    private screenAmp = 0;
    /** 中奖整屏微震偏移（宿主 updateFx 叠加到 Content） */
    screenX = 0;
    screenY = 0;
    /** 中奖挤压产生的整机抖动偏移（由 updateWinHighlight 写入，JackpotBanner 落位时读取） */
    jitX = 0;
    jitY = 0;

    private stickSheet: SpriteFrame[] = [];
    stickAnimT = 0;
    stickPlaying = false;                   // one-shot，不随 spin.active 循环
    stickFrame = 0;
    private stickSprite: Sprite | null = null;

    // 列停止回弹动画（原版 slot.lua 787-832 hit：amp=0.20 格，dur=0.50，三段挤压回弹）
    private impact: number[] = [0, 0, 0];
    private hitOff: number[] = [0, 0, 0];
    private hitSx: number[] = [1, 1, 1];
    private hitSy: number[] = [1, 1, 1];
    /** 本次旋转是否已触发落定回弹（原版在减速末段 0.15 格前触发） */
    private hitStarted: boolean[] = [false, false, false];
    private wasSpinning: boolean[] = [false, false, false];
    /** nudge 滑格进度（宿主输入门控 `reel.nudgeSlide[col] > 0` 直接读） */
    nudgeSlide: number[] = [0, 0, 0];
    private nudgeSprites: Sprite[] = [];
    private nudgeIdleFrame: SpriteFrame | null = null;
    private nudgeDownFrame: SpriteFrame | null = null;
    private btnAnim: number[] = [0, 0, 0];

    constructor(private readonly main: Main) {}

    // ================= 场景绑定 =================

    /** 3x3 符号网格（场景唯一命名 cell0..cell8，回弹基准 y 取节点初始位置）+ 卷轴裁剪列 */
    build(root: Node): void {
        for (let i = 0; i < 9; i++) {
            const n = this.main.mustNode(root, 'cell' + i);
            this.cellIcons[i] = this.main.mustSprite(n);
            this.cellBaseY[i] = n.getPosition().y;
        }
        this.buildColumns(root);
    }

    /**
     * 每列一个裁剪窗口（Mask GRAPHICS_RECT）+ 5 个符号精灵：
     * 原版 drawGrid 用 scissor 裁列、用 rc.pos 连续位移，符号是「滚」过去的，
     * 而不是本项目旧实现的「原地换贴图」。窗口盖在 cell 行之上，旋转时接管该列。
     */
    buildColumns(root: Node): void {
        const h = 3 * CELL;
        for (let c = 0; c < 3; c++) {
            const cellTop = this.cellIcons[c] ? this.cellIcons[c].node : null;
            const cellMid = this.cellIcons[3 + c] ? this.cellIcons[3 + c].node : null;
            if (!cellTop || !cellMid) continue;
            const node = this.main.makeUINode(root, 'reelCol' + c, CELL, h,
                cellTop.getPosition().x, cellMid.getPosition().y);
            const mask = node.addComponent(Mask);
            mask.type = Mask.Type.GRAPHICS_RECT;
            const syms: Sprite[] = [];
            for (let i = 0; i < REEL_COLS_PER_WINDOW; i++) {
                syms.push(this.main.makeUISprite(node, 'reelSym' + i, SYMBOL_DRAW, SYMBOL_DRAW, 0, 0));
            }
            node.active = false;
            // 与符号格同层（cell8 之后），不要盖住 HUD / 面板
            const lastCell = this.cellIcons[8] ? this.cellIcons[8].node : cellMid;
            node.setSiblingIndex(lastCell.getSiblingIndex() + 1);
            this.cols.push({
                root: node, syms: syms,
                baseX: cellTop.getPosition().x, baseY: cellMid.getPosition().y,
            });
        }
    }

    /** 中奖描边层 / nudge 按钮 / 摇杆节点引用（场景节点，FAIL FAST） */
    bind(root: Node): void {
        // 4) 中奖连线描边层
        const hl = this.main.mustNode(root, 'winHighlight');
        const g = hl.getComponent(Graphics);
        if (!g) throw new Error('[Main] main.scene node "winHighlight" missing cc.Graphics');
        this.winGfx = g;

        // 5) nudge 按钮 / 摇杆
        for (let i = 0; i < 3; i++) {
            this.nudgeSprites[i] = this.main.mustSprite(this.main.mustNode(root, 'nudge' + i));
        }
        this.stickSprite = this.main.mustSprite(this.main.mustNode(root, 'spinstick'));
    }

    /** nudge 按钮（78x28：左半 idle / 右半按下态，各 39x28）与 spinstick（266x150，7 帧 38x150）贴图 */
    loadAssets(): void {
        resources.load('textures/button/nudgebutton/spriteFrame', SpriteFrame, (err, f) => {
            if (!err && f && f.texture) {
                f.texture.setFilters(Texture2D.Filter.NEAREST, Texture2D.Filter.NEAREST);
                const idle = new SpriteFrame();
                idle.texture = f.texture;
                idle.rect = new Rect(0, 0, NUDGE_W, NUDGE_H);
                const down = new SpriteFrame();
                down.texture = f.texture;
                down.rect = new Rect(NUDGE_W, 0, NUDGE_W, NUDGE_H);
                this.nudgeIdleFrame = idle;
                this.nudgeDownFrame = down;
                for (let i = 0; i < this.nudgeSprites.length; i++) {
                    const sp = this.nudgeSprites[i];
                    if (sp) sp.spriteFrame = idle;
                }
            }
        });
        resources.load('textures/button/spinstick/spriteFrame', SpriteFrame, (err, f) => {
            if (!err && f && f.texture) {
                f.texture.setFilters(Texture2D.Filter.NEAREST, Texture2D.Filter.NEAREST);
                this.stickSheet = [];
                for (let i = 0; i < 7; i++) {
                    const sf = new SpriteFrame();
                    sf.texture = f.texture;
                    sf.rect = new Rect(i * STICK_W, 0, STICK_W, STICK_H);
                    this.stickSheet.push(sf);
                }
                if (this.stickSprite && this.stickSheet.length > 0) this.stickSprite.spriteFrame = this.stickSheet[0];
            }
        });
    }

    // ================= 逐帧 =================

    /** 卷轴滚动 + 中奖高亮（原宿主 update 中两者相邻，同一入口保持同帧副作用顺序） */
    update(dt: number): void {
        this.updateReels(dt);
        this.updateWinHighlight(dt);
    }

    /** 卷轴滚动：每列未停止时快速轮换符号，停止后显示 finalSymbols 并带回弹 */
    private updateReels(dt: number): void {
        const sm = gameManager.slot;
        const reels = sm.reels;
        // 旋转启动冲击检测：active 上升沿触发整屏 thump（config spinImpact）
        if (sm.spin.active && !this.prevSpin) {
            this.impactT = SPIN_IMPACT_DUR;
        }
        this.prevSpin = sm.spin.active;
        // 旋转中垂直抖动（config spinShake：双频混合、vertical-only）——原版只抖动
        // 符号区（drawGrid 的 baseX/baseY 加 spinShake），老虎机贴图本身不跟着上下走。
        const spinT = sm.spin.t;
        let shakeY = 0;
        if (sm.spin.active) {
            shakeY = SPIN_SHAKE_AMP * (
                SPIN_SHAKE_MIXA * Math.sin(2 * Math.PI * SPIN_SHAKE_FA * spinT) +
                (1 - SPIN_SHAKE_MIXA) * Math.sin(2 * Math.PI * SPIN_SHAKE_FB * spinT + SPIN_SHAKE_PB)
            );
        }
        this.shakeY = shakeY;
        for (let c = 0; c < 3; c++) {
            const spinning = !!(reels[c] && reels[c].spinning && sm.spin.active);
            // 原版 slot.lua 1000-1015：减速剩余 <=0.15 格时就启动 hit 回弹（不是等停稳再弹）
            const rcCol: any = reels[c];
            if (spinning && rcCol && !this.hitStarted[c]) {
                const oNow = this.posAt(rcCol);
                const left = (Number(rcCol.target) || 0) - oNow;
                if (left <= 0.15) {
                    this.impact[c] = 0.0001;
                    this.hitStarted[c] = true;
                }
            }
            // 本列刚停稳（兜底：若上面没触发，停稳瞬间也弹一次）
            if (this.wasSpinning[c] && !spinning && !this.hitStarted[c]) {
                this.impact[c] = 0.0001;
            }
            if (spinning && !this.wasSpinning[c]) {
                this.seed[c] = Math.floor(Math.random() * ROLL_SYMBOLS.length);
                this.hitStarted[c] = false;
                // 记录起转前的三个符号（此刻 sm.grid 还是上一轮结果）
                this.prev[c] = [
                    (sm.grid && sm.grid[0] && sm.grid[0][c]) || '',
                    (sm.grid && sm.grid[1] && sm.grid[1][c]) || '',
                    (sm.grid && sm.grid[2] && sm.grid[2][c]) || '',
                ];
            }
            this.wasSpinning[c] = spinning;
            this.stepHit(c, dt);
            const hitOff = this.hitOff[c];
            // nudge：applyNudge 把整列「下推」一格（row0 补新符号，原 row0→row1、row1→row2）。
            // Cocos y 向上，符号要从各自上方一格滑到新位置必须用 +CELL；
            // 写成 -CELL 会变成从下往上滚，与下推语义相反（用户反馈的「方向反了」）。
            let ny = 0;
            if (this.nudgeSlide[c] > 0) {
                this.nudgeSlide[c] += dt;
                if (this.nudgeSlide[c] >= NUDGE_SLIDE_SEC) {
                    this.nudgeSlide[c] = 0;
                } else {
                    const p2 = 1 - this.nudgeSlide[c] / NUDGE_SLIDE_SEC;
                    ny = CELL * p2 * p2;
                }
            }
            // 连续滚动：旋转期间由裁剪列接管该列符号，符号格隐藏（原版 scissor + rc.pos）
            this.updateScroll(c, spinning);
            const reelOn = this.visible[c];
            for (let r = 0; r < 3; r++) {
                const sp = this.cellIcons[r * 3 + c];
                if (!sp) continue;
                if (sp.node.active === reelOn) sp.node.active = !reelOn;
                if (reelOn) continue;
                let sym: string | null;
                if (spinning) {
                    const k = Math.floor(sm.spin.t * 18 + r * 3 + c * 5) % ROLL_SYMBOLS.length;
                    sym = ROLL_SYMBOLS[k];
                } else if (sm.spin.active) {
                    // 本列已停、其他列还在转：显示本列最终结果
                    sym = (reels[c] && reels[c].finalSymbols[r]) || (sm.grid && sm.grid[r][c]) || null;
                } else {
                    // 完全停稳（含 nudge 之后）：一律以 grid 为准
                    sym = (sm.grid && sm.grid[r][c]) || null;
                }
                sp.spriteFrame = sym ? (this.main.frames[sym] || null) : null;
                sp.node.setPosition(sp.node.getPosition().x,
                    this.cellBaseY[r * 3 + c] - hitOff + ny + shakeY - this.main.jackpot.shakeY, 0);
            }
        }

        // 旋转启动整屏冲击：衰减包络叠加到 Content（不覆盖 fxSystem 战斗震动通道）
        this.impactX = 0;
        this.impactY = 0;
        if (this.impactT > 0) {
            this.impactT -= dt;
            if (this.impactT < 0) this.impactT = 0;
            const k = this.impactT / SPIN_IMPACT_DUR;     // 1 → 0
            const env = k * k;                                 // 衰减包络
            const osc = Math.sin(2 * Math.PI * SPIN_IMPACT_FREQ * (SPIN_IMPACT_DUR - this.impactT));
            this.impactY = SPIN_IMPACT_AMP * env * osc;
        }
    }

    /** 原版 slot.lua 787-832：停稳 hit 回弹（落定下坠挤压 → 回弹横向 squash → 收平） */
    private stepHit(c: number, dt: number): void {
        const t = this.impact[c];
        if (t <= 0) {
            this.hitOff[c] = 0;
            this.hitSx[c] = 1;
            this.hitSy[c] = 1;
            return;
        }
        const dur = REEL_HIT_SEC;
        const u = Math.min(1, t / dur);
        const amp = REEL_HIT_AMP_CELL * CELL;
        let off = 0, sx = 1, sy = 1;
        if (u < 0.3) {
            const k = u / 0.3;
            const e = k * k;
            off = amp * e;
            const sq = 0.20 * e;
            sx = 1 + sq * 0.5;
            sy = 1 - sq;
        } else if (u < 0.65) {
            const k = (u - 0.3) / 0.35;
            const e = 1 - Math.pow(1 - k, 3);
            const ov = Math.sin(k * Math.PI) * 0.15;
            off = amp * (1 - e) - ov * amp;
            const sq = 0.23 * (1 - k);
            sx = 1 - sq;
            sy = 1 + sq * 0.4;
        }
        this.hitOff[c] = off;
        this.hitSx[c] = sx;
        this.hitSy[c] = sy;
        if (t >= dur) {
            this.impact[c] = 0;
            this.hitOff[c] = 0;
            this.hitSx[c] = 1;
            this.hitSy[c] = 1;
        } else {
            this.impact[c] = t + dt;
        }
    }

    /** 推动列偏移并绘制窗口内符号（原版 slot.lua 916-1050：加速/匀速/匀减速/settle 的解析式位置） */
    private updateScroll(c: number, spinning: boolean): void {
        const col = this.cols[c];
        if (!col) return;
        const sm = gameManager.slot;
        const rc: any = (sm.reels && sm.reels[c]) ? sm.reels[c] : null;
        // 视觉上是否滚动完全由 SlotMachine 的 spinning 决定（它已包含「减速 + settle」整段）
        if (!spinning || !rc) {
            if (this.visible[c]) {
                this.visible[c] = false;
                if (col.root.active) col.root.active = false;
            }
            return;
        }
        this.visible[c] = true;
        if (!col.root.active) col.root.active = true;
        col.root.setPosition(col.baseX, col.baseY + this.shakeY - this.main.jackpot.shakeY, 0);
        const o = this.posAt(rc);
        const target = Number(rc.target) || 0;
        const finals: string[] = (Array.isArray(rc.finalSymbols) && rc.finalSymbols.length >= 3)
            ? rc.finalSymbols
            : [(sm.grid && sm.grid[0] && sm.grid[0][c]) || 'W',
                (sm.grid && sm.grid[1] && sm.grid[1][c]) || 'W',
                (sm.grid && sm.grid[2] && sm.grid[2][c]) || 'W'];
        const hitOff = this.hitOff[c] || 0;         // 落定回弹（原版 hit.offset，正=向下）
        const hsx = this.hitSx[c] || 1;
        const hsy = this.hitSy[c] || 1;
        // 原版 yRow=(k-1)+offset（Lua y 向下）→ Cocos y 向上用 CELL-(k+o)*CELL
        const baseK = -Math.ceil(o) - 1;
        for (let i = 0; i < col.syms.length; i++) {
            const k = baseK + i;
            const sp = col.syms[i];
            sp.node.setPosition(0, CELL - (k + o) * CELL - hitOff, 0);
            sp.node.setScale(hsx, hsy, 1);
            const sym = this.symbolAt(c, k, target, finals);
            sp.spriteFrame = sym ? (this.main.frames[sym] || null) : null;
        }
    }

    /** 原版 slot.lua 916-1050 的偏移解析式：加速(easeOutQuad) → 匀速 → 匀减速 → 停在整格 target */
    private posAt(rc: any): number {
        const t = (gameManager.slot && gameManager.slot.spin) ? (Number(gameManager.slot.spin.t) || 0) : 0;
        const vmax = REEL_VMAX;
        const accel = REEL_ACCEL_SEC;
        const accelDist = vmax * accel * (2 / 3);
        const stopAt = Number(rc.stopAt) || 0;
        const posAtDecel = (typeof rc.posAtDecel === 'number' && isFinite(rc.posAtDecel))
            ? rc.posAtDecel : accelDist + vmax * Math.max(0, stopAt - accel);
        const target = Number(rc.target) || 0;
        const decelSec = Number(rc.decelSec) || 0;
        if (t <= 0) return 0;
        if (t < accel) {
            const u = t / accel;
            return vmax * accel * (u * u - (u * u * u) / 3);
        }
        if (t < stopAt) return accelDist + vmax * (t - accel);
        const decelDist = Math.max(0.001, target - posAtDecel);
        if (t < stopAt + decelSec) {
            const a = (vmax * vmax) / (2 * decelDist);
            const st = t - stopAt;
            const p = posAtDecel + vmax * st - 0.5 * a * st * st;
            return Math.max(posAtDecel, Math.min(target, p));
        }
        return target;
    }

    /** 滚动中的符号：落点 target 附近显示 finalSymbols，其余取符号池 */
    private symbolAt(c: number, k: number, target: number, finals: string[]): string | null {
        const idx = k + Math.round(target);
        if (idx >= 0 && idx < finals.length) return finals[idx];
        // 起转位置（idx = target..target+2）沿用上一轮符号，保证第一帧不跳变
        const prev = this.prev[c];
        const pi = idx - Math.round(target);
        if (prev && prev.length === 3 && pi >= 0 && pi <= 2 && prev[pi]) return prev[pi];
        const n = ROLL_SYMBOLS.length;
        return ROLL_SYMBOLS[(((k + this.seed[c]) % n) + n) % n];
    }

    /** nudge 按钮按下态：0.12s 后切回 idle 帧（对应原版 nudgeBtnAnims） */
    updateNudgeHover(dt: number): void {
        for (let i = 0; i < this.btnAnim.length; i++) {
            if (this.btnAnim[i] <= 0) continue;
            this.btnAnim[i] += dt;
            if (this.btnAnim[i] >= NUDGE_BTN_SEC) {
                this.btnAnim[i] = 0;
                const sp = this.nudgeSprites[i];
                if (sp && this.nudgeIdleFrame) sp.spriteFrame = this.nudgeIdleFrame;
            }
        }
    }

    /** 拉杆 one-shot 动画（main.lua 16486 / 19194）：点击触发，7 帧 x 0.08s 播完立刻回 idle 帧。 */
    updateStick(dt: number): void {
        // 铁律：不能挂在 spin.active 上循环播放，否则一次旋转会循环 2~3 轮（表现为「播两次」）。
        if (this.stickSprite && this.stickSheet.length > 1) {
            if (this.stickPlaying) {
                this.stickAnimT += dt;
                while (this.stickAnimT >= STICK_FRAME_SEC) {
                    this.stickAnimT -= STICK_FRAME_SEC;
                    this.stickFrame++;
                    if (this.stickFrame >= this.stickSheet.length) {
                        this.stickPlaying = false;
                        this.stickFrame = 0;
                        this.stickAnimT = 0;
                        break;
                    }
                }
                this.stickSprite.spriteFrame = this.stickSheet[this.stickFrame];
            } else if (this.stickSprite.spriteFrame !== this.stickSheet[0]) {
                this.stickSprite.spriteFrame = this.stickSheet[0];
            }
        }
    }

    // ================= nudge =================

    onNudge(col: number): void {
        // 原版：战斗中不接受滑格输入
        if (this.main.simActive) return;
        // 原版 nudge_anim 锁（main.lua 3160）：滑格/中奖演出期间不接受下一次 nudge
        if (this.winTimer > 0 || this.nudgeSlide[col] > 0) return;
        const r = gameManager.nudge(col);
        if (!r.ok) {
            this.main.toast('NUDGE UNAVAILABLE', new Color(235, 180, 110, 255));
            return;
        }
        this.refreshGrid();
        this.nudgeSlide[col] = 0.001;
        // 按钮按下态（原版 nudgeBtnAnims）：0.12s 后恢复 idle 帧
        this.btnAnim[col] = 0.001;
        if (this.nudgeDownFrame && this.nudgeSprites[col]) {
            this.nudgeSprites[col].spriteFrame = this.nudgeDownFrame;
        }
        this.main.toast('NUDGE!', new Color(180, 220, 240, 255));
    }

    // ================= 中奖高亮 =================

    /** 由 win 事件的 winningLines（1-based 线索引）算出中奖格，并按线索引分阶段揭示 */
    setWinHighlight(result: any): void {
        this.main.jackpot.triggered = false;   // 新的中奖序列可以重新触发 JACKPOT
        const cells: boolean[] = [];
        for (let i = 0; i < 9; i++) cells.push(false);
        const lineIdx: number[] = (result && result.winningLines) || [];
        const lineCells: number[][] = [];
        let any = false;
        for (let i = 0; i < lineIdx.length; i++) {
            const line = SLOT_LINES[lineIdx[i] - 1];
            const arr: number[] = [];
            if (line) {
                for (let k = 0; k < line.length; k++) {
                    const ci = line[k][0] * 3 + line[k][1];
                    cells[ci] = true;
                    arr.push(ci);
                    any = true;
                }
            }
            lineCells.push(arr);
        }
        this.cells = cells;
        this.lines = lineIdx.slice();
        this.lineCells = lineCells;
        this.revealT = 0;
        this.revealed = 0;
        if (any) {
            this.winTimer = WIN_SEQ_DUR;
            // 逐线揭示节奏：在 win 时长内把 N 条线陆续点亮（留尾给脉冲回弹）
            const n = Math.max(1, this.lines.length);
            this.revealStep = Math.min(0.12, (WIN_SEQ_DUR * 0.7) / n);
        }
    }

    /** 第 k 条揭示线触发一次挤压/抖动/微震，按揭示序 k 取 ampByLine 倍率（config lineHitSquash / screenShake） */
    triggerLineSquash(k: number): void {
        const kk = Math.max(1, Math.min(5, k));
        const lm = WIN_LHSQUASH_BYLINE[kk] || 1.0;
        const sm = WIN_SCREEN_BYLINE[kk] || 1.0;
        this.fxT = WIN_SQUASH_DUR;
        this.fxAmp = WIN_SQUASH_AMP * lm;
        this.fxJit = WIN_LHSQUASH_SHAKE_AMP * lm;
        this.screenT = WIN_SCREEN_DUR;
        this.screenAmp = WIN_SCREEN_AMP * sm;
    }

    /** 每帧：中奖符号 12% 缩放脉冲 + 2px 品阶描边（render.lua 3209-3217，四角切 1px，颜色随 winGrade） */
    private updateWinHighlight(dt: number): void {
        if (this.winTimer > 0) this.winTimer -= dt;
        const active = this.winTimer > 0;
        const elapsed = WIN_SEQ_DUR - Math.max(0, this.winTimer);
        const phase = Math.min(1, elapsed / WIN_SEQ_DUR);            // 脉冲铺满整段 win（多线揭示期间保持亮）
        const env = active ? Math.sin(phase * Math.PI) : 0;
        const pulse = env * WIN_PULSE_AMP;

        // 逐线揭示：按揭示时钟递增已揭示线数；新揭示线触发一次挤压（按揭示序 k 取 ampByLine）
        let revealed = 0;
        if (active && this.lineCells.length > 0) {
            this.revealT += dt;
            const N = this.lineCells.length;
            revealed = Math.min(N, Math.floor(this.revealT / this.revealStep) + 1);
            if (revealed > this.revealed) {
                for (let k = this.revealed + 1; k <= revealed; k++) this.triggerLineSquash(k);
                this.revealed = revealed;
            }
        } else {
            this.revealed = 0;
        }
        // 当前已揭示格集合（仅这些格参与脉冲 / wobble / 描边）
        const cellActive: boolean[] = [];
        for (let i = 0; i < 9; i++) cellActive.push(false);
        for (let k = 0; k < revealed; k++) {
            const arr = this.lineCells[k];
            for (let j = 0; j < arr.length; j++) cellActive[arr[j]] = true;
        }

        // JACKPOT：1-5 号基准线（3 行 + 2 对角）全部揭示的那一刻弹出横幅
        // （原版 main.lua 15786-15817：baseIdxs 满 5 条且本步是最后一条基准线）
        if (active && !this.main.jackpot.triggered) {
            let base = 0;
            for (let k = 0; k < revealed; k++) {
                const li = this.lines[k];
                if (li >= 1 && li <= 5) base++;
            }
            if (base >= 5) {
                this.main.jackpot.triggered = true;
                this.main.jackpot.trigger();
            }
        }

        // 中奖符号垂直 wobble（render.lua winSymbolWobble：ampPx=3, freq=5Hz, 整像素量化, env 衰减）
        const wobEnv = active ? Math.max(0, 1 - Math.min(1, elapsed / WIN_SEQ_DUR)) : 0;
        const wob = Math.round(WIN_WOBBLE_AMP * wobEnv * Math.sin(2 * Math.PI * WIN_WOBBLE_HZ * elapsed));

        for (let i = 0; i < this.cellIcons.length; i++) {
            const sp = this.cellIcons[i];
            if (!sp) continue;
            const s = (active && cellActive[i]) ? 1 + pulse : 1;
            // 叠加本列停稳回弹的挤压（原版同一帧既画输赢脉冲又画 hit squash）
            const hc = i % 3;
            sp.node.setScale(s * (this.hitSx[hc] || 1), s * (this.hitSy[hc] || 1), 1);
            // wobble 仅作用于中奖符号，叠加在 updateReels 已设的 cellBaseY 之上（updateReels 先跑）
            if (active && cellActive[i]) {
                sp.node.setPosition(sp.node.getPosition().x,
                    this.cellBaseY[i] + wob - this.main.jackpot.shakeY, 0);
            }
        }

        // 中奖逐线挤压 + 抖动 + 整屏微震（config lineHitSquash / screenShake）
        // 整机（slotbackground）挤压回弹 + xy 抖动；整屏微震经 Content 通道叠加（不覆盖 fxSystem / spinImpact）
        let sq = 0, jx = 0, jy = 0;
        if (this.fxT > 0) {
            this.fxT -= dt;
            if (this.fxT < 0) this.fxT = 0;
            const e = this.fxT / WIN_SQUASH_DUR;                       // 1 → 0
            sq = this.fxAmp * Math.sin(Math.PI * (1 - e));             // 0 → amp → 0（挤压回弹）
            const jo = Math.sin(2 * Math.PI * WIN_LHSQUASH_SHAKE_FREQ * (WIN_SQUASH_DUR - this.fxT));
            jx = this.fxJit * e * jo;
            jy = this.fxJit * e * jo;
        }
        const sb = this.main.layerMap['slotbackground'];
        if (sb) {
            // 缩放每帧都设（静止=1）；位置统一在 jackpot.applyShake 里落位（含 win 抖动 + JACKPOT 抖动）
            sb.node.setScale(1 - sq, 1 - sq, 1);
            this.jitX = (this.fxT > 0) ? jx : 0;
            this.jitY = (this.fxT > 0) ? jy : 0;
        }
        if (this.screenT > 0) {
            this.screenT -= dt;
            if (this.screenT < 0) this.screenT = 0;
            const e = this.screenT / WIN_SCREEN_DUR;                   // 1 → 0
            const osc = Math.sin(2 * Math.PI * WIN_SCREEN_FREQ * (WIN_SCREEN_DUR - this.screenT));
            this.screenX = this.screenAmp * e * osc;
            this.screenY = this.screenAmp * e * osc;
        } else {
            this.screenX = 0;
            this.screenY = 0;
        }

        const g = this.winGfx;
        if (!g) return;
        g.clear();
        if (!active) return;
        // 描边颜色随本胜局最高品阶（battleManager.lastWinGrade，对应原版 winGrade）
        const grgb = WIN_GRADE_RGB[battleManager.lastWinGrade] || WIN_OUTLINE_RGB;
        this.color.r = grgb.r;
        this.color.g = grgb.g;
        this.color.b = grgb.b;
        this.color.a = Math.round(255 * Math.min(1, env * 1.6));
        g.fillColor = this.color;
        const half = (SYMBOL_DRAW + 4) / 2;   // padSprite=2 → 36x36 外框
        const px = WIN_OUTLINE_PX;
        const w = half * 2;
        for (let r = 0; r < 3; r++) {
            for (let c = 0; c < 3; c++) {
                if (!this.cells[r * 3 + c]) continue;
                const p = luaPos(GRID_X + (c + 0.5) * CELL, GRID_Y + (r + 0.5) * CELL);
                const x = p.x - half, y = p.y - half - this.main.jackpot.shakeY;
                // Cocos y 向上，顶边在 y + w - px
                g.fillRect(x + px, y + w - px, w - 2 * px, px);
                g.fillRect(x + px, y, w - 2 * px, px);
                g.fillRect(x, y + px, px, w - 2 * px);
                g.fillRect(x + w - px, y + px, px, w - 2 * px);
            }
        }
    }

    // ================= 格子贴图 =================

    refreshGrid(): void {
        const grid = gameManager.slot.grid;
        if (!grid) return;
        for (let r = 0; r < 3; r++) {
            for (let c = 0; c < 3; c++) {
                const sp = this.cellIcons[r * 3 + c];
                if (!sp) continue;
                const sym = grid[r][c];
                sp.spriteFrame = sym ? (this.main.frames[sym] || null) : null;
            }
        }
    }
}
