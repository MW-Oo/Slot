/**
 * 老虎机状态机（纯逻辑，引擎无关，可在 Node 下单测）。
 * 管理 3 列滚轮的生命周期与单次判定；视觉滚动由视图层（SlotView）驱动，
 * 本类只负责：构建结果网格 -> 按列错峰停止 -> 结算八线 -> 触发回调。
 *
 * 回调（遵循开发规范"子模块直接订阅事件"）：
 *   onWin(result)        : 本次旋转成赢时触发一次
 *   onSpinEnd(result)    : 旋转结束（无论胜负）触发
 *   onNudgeComplete(res, hasNewWin) : nudge 结算后触发
 */

import { RNG } from '../../Utils/RNG';
import {
    Grid, buildResultGrid, evaluateWins, applyNudge, lineUsesColumn, WinResult,
} from './SlotCore';
import { GAME_CONFIG } from '../../Model/Config/GameConfig';

export interface SpinOptions {
    forceWinOnce?: boolean;
    sandboxNextWinLines?: number;
    sandboxNextWinSymbol?: string;
    jokerChance?: number;
    forceCells?: { row: number; col: number; symbol: string }[];
    lockedReels?: boolean[];
}

export interface SpinResult extends WinResult {
    checked: boolean;
    won: boolean;
    winningLines: number[];
    symbol: string | null;
    awarded: boolean;
    highlightActive: boolean;
}

/** 卷轴滚动时序（对齐原版 src/game/slot.lua：vmax=18 格/秒，accelTime=0.15，settleTime=0.20） */
export const REEL_VMAX = 18;
export const REEL_ACCEL_SEC = 0.15;
/** 原版 slot.lua settleTime=0.20：减速到整数格后再用 easeOutCubic 收尾（本实现解析式已停在整格，仅作停顿） */
export const REEL_SETTLE_SEC = 0.20;

export interface Reel {
    spinning: boolean;
    stopped: boolean;
    /** 开始减速的时刻（原版 stopAt 语义：不是停稳时刻！），自 spin.t=0 起 */
    stopAt: number;
    finalSymbols: [string | null, string | null, string | null];
    /** 本次旋转的匀减速滑行格数（原版 remainMin=4+(c-1)..remainMax=6+(c-1)） */
    dist: number;
    /** 停稳时的连续偏移，整格；pos 从 0 单调增到 target */
    target: number;
    /** 减速开始瞬间的偏移（解析式，供视图层复算位置） */
    posAtDecel: number;
    /** 匀减速时长 = 2*(target-posAtDecel)/vmax */
    decelSec: number;
    /** 完全停稳时刻 = stopAt + decelSec + settleSec */
    stopDoneAt: number;
}

export class SlotMachine {
    rng: RNG;
    grid: Grid;
    pendingGrid: Grid | null = null;
    reels: Reel[] = [];
    spin = { active: false, t: 0 };
    result: SpinResult = SlotMachine.emptyResult();
    private stopTimes = [0.6, 0.9, 1.2]; // 左到右错峰

    onWin: ((r: SpinResult) => void) | null = null;
    onSpinEnd: ((r: SpinResult) => void) | null = null;
    onNudgeComplete: ((r: SpinResult, hasNewWin: boolean) => void) | null = null;

    constructor(rng: RNG) {
        this.rng = rng;
        this.grid = buildResultGrid(rng); // 初始网格
    }

    private static emptyResult(): SpinResult {
        return {
            checked: false, won: false, winningLines: [], symbol: null,
            awarded: false, highlightActive: false, winners: [], winSymbol: null, symbolsByLine: {},
        };
    }

    get cols(): number { return GAME_CONFIG.slot.symbols.length >= 3 ? 3 : 3; }

    /** 开始一次旋转 */
    startSpin(opts: SpinOptions = {}): void {
        if (this.spin.active) return;
        this.spin.active = true;
        this.spin.t = 0;
        this.result = SlotMachine.emptyResult();
        this.pendingGrid = buildResultGrid(this.rng, {
            forceWinOnce: opts.forceWinOnce,
            sandboxNextWinLines: opts.sandboxNextWinLines,
            sandboxNextWinSymbol: opts.sandboxNextWinSymbol,
            jokerChance: opts.jokerChance,
            forceCells: opts.forceCells,
            lockedReels: opts.lockedReels,
            prevGrid: this.grid,
        });
        this.reels = [];
        for (let c = 0; c < 3; c++) {
            const stopAt = this.stopTimes[c] ?? (0.6 + 0.3 * c);
            // 加速段（easeOutQuad）与匀速段覆盖的格数：∫0..1 vmax*(2u-u²)du = 2/3*vmax*accelTime
            const accelDist = REEL_VMAX * REEL_ACCEL_SEC * (2 / 3);
            const posAtDecel = accelDist + REEL_VMAX * Math.max(0, stopAt - REEL_ACCEL_SEC);
            // 原版：在 4..6(+列号) 格内随机取整数滑行距离，落到整数格边界
            const dist = 4 + c + this.rng.range(0, 2);
            const target = Math.floor(posAtDecel) + dist;
            const decelDist = Math.max(0.001, target - posAtDecel);
            const decelSec = (2 * decelDist) / REEL_VMAX;
            this.reels[c] = {
                spinning: true,
                stopped: false,
                stopAt: stopAt,
                finalSymbols: [
                    this.pendingGrid[0][c],
                    this.pendingGrid[1][c],
                    this.pendingGrid[2][c],
                ],
                dist: dist,
                target: target,
                posAtDecel: posAtDecel,
                decelSec: decelSec,
                stopDoneAt: stopAt + decelSec + REEL_SETTLE_SEC,
            };
        }
    }

    /** 每帧推进；dt 秒 */
    update(dt: number): void {
        if (this.result.highlightActive) {
            // 高亮计时（视图层用，这里仅状态标记）
        }
        if (!this.spin.active) return;
        this.spin.t += dt;
        let allStopped = true;
        for (let c = 0; c < 3; c++) {
            const r = this.reels[c];
            if (r.spinning) {
                // 原版：减速结束后还有 settle 停顿，完整停稳时刻 = stopDoneAt
                if (this.spin.t >= r.stopDoneAt) {
                    r.spinning = false;
                    r.stopped = true;
                } else {
                    allStopped = false;
                }
            }
        }
        if (allStopped) {
            this.finalizeSpin();
        }
    }

    private finalizeSpin(): void {
        if (!this.pendingGrid) return;
        this.grid = this.pendingGrid.map((row) => row.slice()) as Grid;
        this.pendingGrid = null;
        const res = evaluateWins(this.grid);
        this.result.checked = true;
        this.result.won = res.winners.length > 0;
        this.result.winningLines = res.winners;
        this.result.symbol = res.winSymbol;
        this.result.winners = res.winners;
        this.result.winSymbol = res.winSymbol;
        this.result.symbolsByLine = res.symbolsByLine;
        this.result.highlightActive = this.result.won;
        this.spin.active = false;

        if (this.result.won && !this.result.awarded) {
            if (this.onWin) this.onWin(this.result);
            this.result.awarded = true;
        }
        if (this.onSpinEnd) this.onSpinEnd(this.result);
    }

    /** nudge：把某列下推一格并重判（仅在该列未旋转时可用） */
    nudgeColumn(col: number): { ok: boolean; reason?: string } {
        if (this.spin.active) return { ok: false, reason: 'spinning' };
        if (!this.grid) return { ok: false, reason: 'no_grid' };
        const c = Math.max(0, Math.min(2, col | 0));
        const { grid: newGrid, newSymbol } = applyNudge(this.grid, c, this.rng);
        this.grid = newGrid;

        const after = evaluateWins(this.grid);
        const newWinners = after.winners.filter((lineIdx) => lineUsesColumn(lineIdx - 1, c));
        this.result.checked = true;
        this.result.won = newWinners.length > 0;
        this.result.winningLines = newWinners;
        this.result.symbol = after.winSymbol;
        this.result.winners = after.winners;
        this.result.winSymbol = after.winSymbol;
        this.result.symbolsByLine = after.symbolsByLine;
        this.result.awarded = false;

        const hasNewWin = newWinners.length > 0;
        // 原版 slot.lua 885-888：nudge 中奖走一次 onWin 并置 awarded=true
        if (hasNewWin && this.onWin) {
            this.onWin(this.result);
            this.result.awarded = true;
        }
        if (this.onNudgeComplete) this.onNudgeComplete(this.result, hasNewWin);
        return { ok: true };
    }
}
