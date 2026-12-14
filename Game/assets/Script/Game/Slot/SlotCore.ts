/**
 * 老虎机核心逻辑（纯逻辑，引擎无关，可在 Node 下单测）。
 * 忠实移植自 SlotBound 的 src/game/slot.lua：
 *   - 3x3 网格，八线判定（3 行 + 2 斜 + 3 列）
 *   - Joker 万能符（通配，但三张全 Joker 不算赢）
 *   - 加权随机取符号
 *   - 保底 / 沙盒精确连线 / 强制格 / 锁定列
 *   - nudge 下推一列重判
 *
 * 网格约定：grid[row][col]，row/col ∈ {0,1,2}；符号为 'W'|'A'|'S'|'M'|'H'|'D'|'Joker'|null。
 */

import { RNG } from '../../Utils/RNG';
import { GAME_CONFIG } from '../../Model/Config/GameConfig';

export type Cell = string | null;
export type Grid = Cell[][]; // [row][col], 3x3

export const JOKER = GAME_CONFIG.slot.joker;
const BLANK = 'Blank';

/** 八条判定线（0 索引）：3 行 / 2 斜 / 3 列 */
export const SLOT_LINES: [number, number][][] = [
    [[0, 0], [0, 1], [0, 2]], // 行1
    [[1, 0], [1, 1], [1, 2]], // 行2
    [[2, 0], [2, 1], [2, 2]], // 行3
    [[0, 0], [1, 1], [2, 2]], // 主对角
    [[0, 2], [1, 1], [2, 0]], // 副对角
    [[0, 0], [1, 0], [2, 0]], // 列1
    [[0, 1], [1, 1], [2, 1]], // 列2
    [[0, 2], [1, 2], [2, 2]], // 列3
];

export function newGrid(): Grid {
    return [[null, null, null], [null, null, null], [null, null, null]];
}

/** 解析一条线：3 个相同（Joker 通配）则返基础符号，否则 null */
export function resolveLineSymbol(a: Cell, b: Cell, c: Cell): string | null {
    if (!a || !b || !c) return null;
    if (a === BLANK || b === BLANK || c === BLANK) return null;
    let base: string | null = null;
    let jokerCount = 0;
    for (const sym of [a, b, c]) {
        if (sym === JOKER) {
            jokerCount++;
        } else if (!base) {
            base = sym;
        } else if (sym !== base) {
            return null;
        }
    }
    if (jokerCount === 3) return null;
    return base;
}

/** 统计当前网格的连线数（八线） */
export function countWins(g: Grid): number {
    let n = 0;
    for (const L of SLOT_LINES) {
        const [a, b, c] = L;
        if (resolveLineSymbol(g[a[0]][a[1]], g[b[0]][b[1]], g[c[0]][c[1]])) n++;
    }
    return n;
}

export interface WinResult {
    winners: number[];        // 获胜的线索引（1-based 对外）
    winSymbol: string | null; // 出现的胜利符号
    symbolsByLine: Record<number, string>;
}

/** 判定八线，返回获胜线集合 */
export function evaluateWins(g: Grid): WinResult {
    const winners: number[] = [];
    const symbolsByLine: Record<number, string> = {};
    let winSymbol: string | null = null;
    SLOT_LINES.forEach((line, i) => {
        const [a, b, c] = line;
        const sym = resolveLineSymbol(g[a[0]][a[1]], g[b[0]][b[1]], g[c[0]][c[1]]);
        if (sym) {
            winners.push(i + 1); // 对外 1-based
            symbolsByLine[i + 1] = sym;
            winSymbol = winSymbol || sym;
        }
    });
    return { winners, winSymbol, symbolsByLine };
}

/** 线是否经过某列（0-based） */
export function lineUsesColumn(lineIdx: number, col: number): boolean {
    const line = SLOT_LINES[lineIdx];
    if (!line) return false;
    return line.some(([_, c]) => c === col);
}

function randSymbol(rng: RNG, jokerChance: number): string {
    const jc = Math.max(0, Math.min(0.05, jokerChance || 0));
    if (jc > 0 && rng.next() < jc) return JOKER;
    return rng.weightedPick(GAME_CONFIG.slot.weights, GAME_CONFIG.slot.symbols as unknown as string[]);
}

function randNot(rng: RNG, x: string, jokerChance: number): string {
    let s = randSymbol(rng, jokerChance);
    let guard = 0;
    while (s === x && guard < 10) {
        s = randSymbol(rng, jokerChance);
        guard++;
    }
    return s;
}

export interface BuildGridOptions {
    forceWinOnce?: boolean;          // 若自然 0 胜，强制 1 条线
    sandboxNextWinLines?: number;    // 精确连线数 0..5（一次性）
    sandboxNextWinSymbol?: string;   // 沙盒连线用符号
    jokerChance?: number;            // 单格 Joker 概率 0..0.05
    forceCells?: { row: number; col: number; symbol: string }[];
    lockedReels?: boolean[];         // 按列锁定（沿用 prevGrid）
    prevGrid?: Grid;                 // 锁定列时的旧网格
}

/** 构造一个 3x3 结果网格（不应用，仅供旋转结算使用） */
export function buildResultGrid(rng: RNG, opts: BuildGridOptions = {}): Grid {
    const jokerChance = Math.max(0, Math.min(0.05, opts.jokerChance ?? 0));
    const K = (typeof opts.sandboxNextWinLines === 'number') ? Math.max(0, Math.min(5, Math.floor(opts.sandboxNextWinLines))) : null;

    if (K !== null) {
        return buildGridWithExactWins(rng, K, opts.sandboxNextWinSymbol, jokerChance);
    }

    const g = newGrid();
    for (let r = 0; r < 3; r++) {
        for (let c = 0; c < 3; c++) {
            g[r][c] = randSymbol(rng, jokerChance);
        }
    }
    // 强制格
    if (opts.forceCells) {
        for (const cell of opts.forceCells) {
            const r = Math.max(0, Math.min(2, cell.row | 0));
            const c = Math.max(0, Math.min(2, cell.col | 0));
            if (cell.symbol) g[r][c] = cell.symbol;
        }
    }
    // 锁定列：沿用 prevGrid
    if (opts.lockedReels && opts.prevGrid) {
        for (let c = 0; c < 3; c++) {
            if (opts.lockedReels[c]) {
                for (let r = 0; r < 3; r++) g[r][c] = opts.prevGrid[r][c];
            }
        }
    }
    // 保底：自然 0 胜时强制 1 条主/副线
    const mustWin = !!opts.forceWinOnce;
    const naturalWins = countWins(g);
    if (naturalWins === 0 && mustWin) {
        const lines = [SLOT_LINES[0], SLOT_LINES[1], SLOT_LINES[2], SLOT_LINES[3], SLOT_LINES[4]];
        const li = rng.int(lines.length) - 1;
        const sym = randSymbol(rng, 0);
        for (const [r, c] of lines[li]) g[r][c] = sym;
    }
    return g;
}

/** 构造恰好 K 条获胜线的网格（K∈0..5，仅取 3 行 + 2 斜 共 5 条主判定线） */
function buildGridWithExactWins(rng: RNG, K: number, sandboxSymbol: string | undefined, jokerChance: number): Grid {
    const primary = [SLOT_LINES[0], SLOT_LINES[1], SLOT_LINES[2], SLOT_LINES[3], SLOT_LINES[4]]; // 5 条
    const g = newGrid();

    if (K === 0) {
        for (let r = 0; r < 3; r++) for (let c = 0; c < 3; c++) g[r][c] = randSymbol(rng, jokerChance);
        for (let attempt = 0; attempt < 40; attempt++) {
            if (countWins(g) === 0) break;
            // 必须覆盖全部 8 条线：只扫 5 条主线会漏掉 3 条竖线，
            // 使「精确 0 胜」偶尔仍返回带中奖线的网格（首 3 旋保底断言因此偶发失败）。
            for (const L of SLOT_LINES) {
                const [a, b, c] = L;
                if (resolveLineSymbol(g[a[0]][a[1]], g[b[0]][b[1]], g[c[0]][c[1]])) {
                    const pick = rng.int(3) - 1;
                    const cell = L[pick];
                    g[cell[0]][cell[1]] = randNot(rng, g[cell[0]][cell[1]] as string, jokerChance);
                    break;
                }
            }
        }
        if (countWins(g) !== 0) {
            // 兜底：写入八线全不中的固定图案，保证 K=0 的「精确 0 胜」契约
            const s0 = GAME_CONFIG.slot.symbols[0];
            const s1 = GAME_CONFIG.slot.symbols[1];
            const pattern = [[s0, s1, s0], [s1, s1, s0], [s0, s0, s1]];
            for (let r = 0; r < 3; r++) for (let c = 0; c < 3; c++) g[r][c] = pattern[r][c];
        }
        return g;
    }

    // 选 K 条主判定线，并满足：未被选的线至少要有一个格不在被选集合覆盖中
    let chosen: boolean[] | null = null;
    for (let attempt = 0; attempt < 40; attempt++) {
        const idx = [0, 1, 2, 3, 4];
        // 洗牌
        for (let i = idx.length - 1; i > 0; i--) {
            const j = rng.int(i + 1) - 1;
            [idx[i], idx[j]] = [idx[j], idx[i]];
        }
        const pick: boolean[] = [false, false, false, false, false];
        for (let i = 0; i < K; i++) pick[idx[i]] = true;
        const covered: boolean[][] = [[false, false, false], [false, false, false], [false, false, false]];
        for (let i = 0; i < 5; i++) {
            if (pick[i]) for (const [r, c] of primary[i]) covered[r][c] = true;
        }
        let ok = true;
        for (let i = 0; i < 5; i++) {
            if (!pick[i]) {
                let full = true;
                for (const [r, c] of primary[i]) if (!covered[r][c]) { full = false; break; }
                if (full) { ok = false; break; }
            }
        }
        if (ok) { chosen = pick; break; }
    }
    if (!chosen) chosen = [true, false, false, false, false].map((_, i) => i < K);

    const S = sandboxSymbol || randSymbol(rng, 0);
    for (let r = 0; r < 3; r++) for (let c = 0; c < 3; c++) g[r][c] = randNot(rng, S, jokerChance);
    for (let i = 0; i < 5; i++) if (chosen[i]) for (const [r, c] of primary[i]) g[r][c] = S;

    // 清理：未被选的线若意外成赢，翻转一个未覆盖格
    for (let pass = 0; pass < 5; pass++) {
        const n = countWins(g);
        if (n === K) break;
        if (n > K) {
            for (let i2 = 0; i2 < 5; i2++) {
                const L = primary[i2];
                const [a, b, c] = L;
                if (resolveLineSymbol(g[a[0]][a[1]], g[b[0]][b[1]], g[c[0]][c[1]])) {
                    let flipped = false;
                    for (const [r, c2] of L) {
                        let covered = false;
                        for (let k = 0; k < 5; k++) if (chosen[k]) for (const [rr, cc] of primary[k]) if (rr === r && cc === c2) { covered = true; break; }
                        if (!covered) {
                            g[r][c2] = randNot(rng, g[r][c2] as string, jokerChance);
                            flipped = true;
                            break;
                        }
                    }
                    if (flipped) break;
                }
            }
        } else if (n < K) {
            for (let i2 = 0; i2 < 5; i2++) {
                const L = primary[i2];
                const [a, b, c] = L;
                if (!resolveLineSymbol(g[a[0]][a[1]], g[b[0]][b[1]], g[c[0]][c[1]]) && chosen[i2]) {
                    for (const [r, c2] of L) g[r][c2] = S;
                    break;
                }
            }
        }
    }
    return g;
}

/** nudge：把指定列整体下推一格（row3 丢弃，row1 补新符号）。返回新网格与新符号。 */
export function applyNudge(grid: Grid, col: number, rng: RNG, jokerChance = 0): { grid: Grid; newSymbol: string } {
    const c = Math.max(0, Math.min(2, col | 0));
    const old = [grid[0][c], grid[1][c], grid[2][c]];
    const newSymbol = randSymbol(rng, jokerChance);
    const g = newGrid();
    for (let r = 0; r < 3; r++) for (let cc = 0; cc < 3; cc++) g[r][cc] = grid[r][cc];
    g[2][c] = old[1];
    g[1][c] = old[0];
    g[0][c] = newSymbol;
    return { grid: g, newSymbol };
}
