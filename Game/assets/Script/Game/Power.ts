/**
 * Power —— 战力公式（纯函数 / 引擎无关，不 import 'cc'）。
 *
 * 完整移植自 LÖVE 原型：
 *   - src/game/power.lua                L1-213
 *   - src/data/constants.lua            L544-577（power 配置）、L601-607（evolution.aspdGrowth）
 *
 * 所有数值一律从 GAME_CONFIG 读取（power / evolution 字段已存在）。
 * 注意：power.lua 内部自带一套 fallback 常量（L5-36：betaASPD=1.05 / aspdTau=0.10），
 * 与 constants.lua 实际值（betaASPD=1.10 / aspdTau=0.08，见 constants.lua L549-553）不一致；
 * 本移植严格以 GAME_CONFIG 为准，不使用 power.lua 的 fallback。
 */

import { GAME_CONFIG } from '../Model/Config/GameConfig';

/** Lua: getTau() -> power.lua L6-9；实际取 constants.lua L553 的 aspdTau = 0.08 */
function getTau(): number {
    return GAME_CONFIG.power.aspdTau;
}

/** Lua: getCfg() -> power.lua L25-36；本移植直接读 GAME_CONFIG.power / baseline */
function getCfg() {
    const p = GAME_CONFIG.power;
    const b = p.baseline;
    return {
        alpha: p.alpha,          // constants.lua L547 = 0.6
        betaAtk: p.betaAtk,      // constants.lua L549 = 0.70
        betaASPD: p.betaASPD,    // constants.lua L550 = 1.10（fallback 1.05 不用）
        HP0: b.HP0,              // constants.lua L555 = 70
        ATK0: b.ATK0,            // constants.lua L556 = 9
        ASPD0: b.ASPD0,          // constants.lua L557 = 1.5
    };
}

/**
 * ASPD 效率：ASPD_eff = s / (1 + tau * s)
 * Lua: aspd_eff -> power.lua L11-15（含 s = max(0, aspd) 的裁剪）
 */
export function aspdEff(aspd: number): number {
    const s = Math.max(0, aspd || 0);
    const tau = getTau();
    return s / (1 + tau * s);
}

/**
 * d/ds [ s / (1 + tau*s) ] = 1 / (1 + tau*s)^2
 * Lua: d_aspd_eff -> power.lua L17-23（含 s = max(0, aspd) 的裁剪）
 */
export function dAspdEff(aspd: number): number {
    const s = Math.max(0, aspd || 0);
    const tau = getTau();
    const denom = 1 + tau * s;
    return 1 / (denom * denom);
}

/**
 * 旧版简易战力：PWR = sqrt(HP × ATK × ASPD_eff)
 * Lua: M.powerSimple -> power.lua L39-44
 */
export function powerSimple(hp: number, atk: number, aspd: number): number {
    const h = Math.max(0, hp || 0);
    const a = Math.max(0, atk || 0);
    const se = aspdEff(aspd);
    return Math.sqrt(h * a * se);
}

/**
 * DPS = ATK × ASPD_eff
 * Lua: M.dps -> power.lua L85-87
 */
export function dps(atk: number, aspd: number): number {
    return Math.max(0, atk || 0) * aspdEff(aspd);
}

/** norms 返回结构（Lua norms 还返回 cfg，本移植省略，见 power.lua L89-98） */
export interface Norms {
    h: number;   // max(0,HP) / HP0
    aN: number;  // max(0,ATK) / ATK0
    sN: number;  // aspdEff(ASPD) / ASPD0
}

/**
 * 归一化三因子。
 * Lua: M.norms -> power.lua L89-98（返回值 h, aN, sN, cfg）
 */
export function norms(hp: number, atk: number, aspd: number): Norms {
    const cfg = getCfg();
    const HP0 = Math.max(1e-9, cfg.HP0);
    const ATK0 = Math.max(1e-9, cfg.ATK0);
    const ASPD0 = Math.max(1e-9, cfg.ASPD0);
    const h = Math.max(0, hp || 0) / HP0;
    const aN = Math.max(0, atk || 0) / ATK0;
    const sN = aspdEff(aspd) / ASPD0;
    return { h, aN, sN };
}

/**
 * 新版战力公式：
 *   PWR = 100 * (max(0,HP)/HP0)^alpha * (max(0,ATK)/ATK0)^betaAtk * (ASPD_eff/ASPD0)^betaASPD
 * Lua: M.power -> power.lua L100-111
 * 任一因子无效（HP<=0 / 非有限 / 负归一化值）时返回 0（对齐 Lua `raw = 0` 初值）。
 */
export function power(hp: number, atk: number, aspd: number): number {
    const n = norms(hp, atk, aspd);
    const cfg = getCfg();
    if (!(n.h > 0) || !isFinite(n.h) || !isFinite(n.aN) || !isFinite(n.sN)
        || n.aN < 0 || n.sN < 0) {
        return 0;
    }
    const d = Math.pow(n.aN, cfg.betaAtk) * Math.pow(n.sN, cfg.betaASPD);
    const raw = Math.pow(n.h, cfg.alpha) * d;
    return isFinite(raw) ? 100 * raw : 0;
}

/** computePartials 返回结构（Lua 返回 3 个标量，见 power.lua L47-59） */
export interface Partials {
    dHP: number;
    dATK: number;
    dASPD: number;
}

/**
 * 平衡成长用的偏导数（基于 powerSimple 的 √ 形态）。
 * Lua: M.computePartials -> power.lua L47-59
 *   ∂PWR/∂HP   = 0.5 * sqrt(ATK * ASPD_eff / HP)
 *   ∂PWR/∂ATK  = 0.5 * sqrt(HP * ASPD_eff / ATK)
 *   ∂PWR/∂ASPD = 0.5 * sqrt(HP * ATK / ASPD_eff) * d(ASPD_eff)/d(ASPD)
 */
export function computePartials(hp: number, atk: number, aspd: number): Partials {
    const h = Math.max(1e-9, hp || 1);
    const a = Math.max(1e-9, atk || 1);
    const se = Math.max(1e-9, aspdEff(aspd));
    const dse = dAspdEff(aspd);
    const dHP = 0.5 * Math.sqrt((a * se) / h);
    const dATK = 0.5 * Math.sqrt((h * se) / a);
    const dASPD = 0.5 * Math.sqrt((h * a) / se) * dse;
    return { dHP, dATK, dASPD };
}

/** computeBalancedIncrease 返回结构（Lua 返回 3 个标量，见 power.lua L62-83） */
export interface BalancedIncrease {
    deltaHP: number;
    deltaATK: number;
    deltaASPD: number;
}

/**
 * 按吸收类型把目标 ΔPWR 分配到单一属性，带最小成长保底。
 * Lua: M.computeBalancedIncrease -> power.lua L62-83
 *   minHP = 15, minATK = 2, minASPD = 0.2（L65-67）
 *   W / warrior -> HP；S / lancer -> ATK；A / archer -> ASPD（L71-80）
 */
export function computeBalancedIncrease(
    hp: number,
    atk: number,
    aspd: number,
    deltaP: number,
    absorbType: string,
): BalancedIncrease {
    const p = computePartials(hp, atk, aspd);
    const minHP = 15;
    const minATK = 2;
    const minASPD = 0.2;
    let deltaHP = 0;
    let deltaATK = 0;
    let deltaASPD = 0;
    if (absorbType === 'W' || absorbType === 'warrior') {
        deltaHP = Math.max(minHP, deltaP / p.dHP);
    } else if (absorbType === 'S' || absorbType === 'lancer') {
        deltaATK = Math.max(minATK, deltaP / p.dATK);
    } else if (absorbType === 'A' || absorbType === 'archer') {
        deltaASPD = Math.max(minASPD, deltaP / p.dASPD);
    }
    return { deltaHP, deltaATK, deltaASPD };
}

/**
 * 单调求解器：二分找 Δ 使 f(Δ) ≈ target。
 * Lua: solveDelta -> power.lua L114-135
 *   - baseP 为 Lua 传入但未被使用的形参（保留以对齐签名）
 *   - hi 每次 ×2，最多 16 次，上限 1e9（L119-123）
 *   - 二分 20 次，容差 0.01（L117, L128-134）
 */
function solveDelta(
    baseP: number,
    fDeltaAt: (d: number) => number,
    target: number,
    lo: number,
    hi: number,
): number {
    void baseP; // Lua 中该形参未参与运算（power.lua L114）
    if (target <= 0) return 0;
    const maxIter = 20;
    let it = 0;
    while (it < 16 && fDeltaAt(hi) < target) {
        hi = hi * 2;
        it = it + 1;
        if (hi > 1e9) break;
    }
    if (fDeltaAt(hi) < target) {
        return hi; // best effort：目标过大
    }
    for (let i = 1; i <= maxIter; i++) {
        const mid = (lo + hi) * 0.5;
        const v = fDeltaAt(mid);
        if (Math.abs(v - target) <= 0.01) return mid;
        if (v < target) lo = mid; else hi = mid;
    }
    return (lo + hi) * 0.5;
}

/**
 * 求 ΔHP 使 ΔPWR ≈ targetDeltaP。
 * Lua: M.solveDeltaHP -> power.lua L138-149
 *   hi0 = max(1, HP0 * 2) = 140
 */
export function solveDeltaHP(hp: number, atk: number, aspd: number, targetDeltaP: number): number {
    const base = power(hp, atk, aspd);
    const f = (d: number): number => {
        const v = power(hp + Math.max(0, d), atk, aspd);
        return Math.max(0, v - base);
    };
    const cfg = getCfg();
    const hi0 = Math.max(1, cfg.HP0 * 2);
    return solveDelta(base, f, targetDeltaP, 0, hi0);
}

/**
 * 求 ΔATK 使 ΔPWR ≈ targetDeltaP。
 * Lua: M.solveDeltaATK -> power.lua L152-163
 *   hi0 = max(1, ATK0 * 2) = 18
 */
export function solveDeltaATK(hp: number, atk: number, aspd: number, targetDeltaP: number): number {
    const base = power(hp, atk, aspd);
    const f = (d: number): number => {
        const v = power(hp, atk + Math.max(0, d), aspd);
        return Math.max(0, v - base);
    };
    const cfg = getCfg();
    const hi0 = Math.max(1, cfg.ATK0 * 2);
    return solveDelta(base, f, targetDeltaP, 0, hi0);
}

/**
 * 求 ΔASPD 使 ΔPWR ≈ targetDeltaP。
 * Lua: M.solveDeltaASPD -> power.lua L166-211
 *   - 与 power() 统一，尊重指数与 tau（L167）
 *   - 在「已应用」空间求解，hi0 = max(0.25, ASPD0 * 2.0) = 3.0（L190-192）
 *   - 软裁剪（L194-208）：
 *       t = min(maxDeltaPerAbsorb, maxDeltaRel * max(0.05, aspd))，下限 1e-6
 *       dApplied = t * tanh(dApplied / t)
 *   - 最后除以 internalScale 得到 raw ΔASPD（L209-210）
 *   数值全部取 GAME_CONFIG.evolution.aspdGrowth（constants.lua L602-607）：
 *     internalScale = 0.35, maxDeltaPerAbsorb = 1.20, maxDeltaRel = 0.35
 */
export function solveDeltaASPD(hp: number, atk: number, aspd: number, targetDeltaP: number): number {
    const T = Math.max(0, targetDeltaP || 0);
    if (T <= 0) return 0;
    const h = Math.max(0, hp || 0);
    const a = Math.max(0, atk || 0);
    if (h <= 0 || a <= 0) return 0;

    const base = power(hp, atk, aspd);

    const ag = GAME_CONFIG.evolution.aspdGrowth;
    let k: number = ag.internalScale;
    if (k <= 0) k = 1.0;

    const fApplied = (dApplied: number): number => {
        const v = power(hp, atk, aspd + Math.max(0, dApplied));
        return Math.max(0, v - base);
    };

    const cfg = getCfg();
    const hi0 = Math.max(0.25, cfg.ASPD0 * 2.0);
    let dApplied = solveDelta(base, fApplied, T, 0, hi0);

    // 软裁剪（applied 空间）
    const capAbs = ag.maxDeltaPerAbsorb;
    const relFrac = ag.maxDeltaRel;
    let relCap = 0;
    if (relFrac && relFrac > 0) {
        relCap = relFrac * Math.max(0.05, aspd || 0);
    }
    let t: number = capAbs;
    if (relCap > 0) t = Math.min(capAbs, relCap);
    t = Math.max(1e-6, t);
    dApplied = t * Math.tanh(dApplied / t);

    return dApplied / k;
}
