/**
 * 单位晋升 / 进化（纯逻辑，可单测）。
 * 数据驱动：全部数值取自 GAME_CONFIG.evolution，无随机依赖，确定性。
 *
 * 与原型对齐（只读参考）：
 *   src/game/promotion.lua         —— 晋升/进化派发（子类选择，本重制用数据表替代）
 *   src/game/promotion_stats.lua    —— getPromotionMultipliers 当前返回 (1,1,1,1)，
 *                                      即晋升本身不额外乘区，倍率由 rankMultipliers 承担。
 *
 * 概念：
 *   grade（品阶 / 稀有度）：normal < advanced < rare < legendary < prism
 *   rank（星）：每品阶内 1..maxRankByGrade[grade]
 *   promote：同品阶内 rank+1，power 倍率 = rankMultipliers[grade][rank]
 *   evolve ：品阶升一阶（按 order 数组），rank 重置为 1，解锁更高倍率潜力
 */

import { GAME_CONFIG, SymbolKey, GradeKey } from '../../Model/Config/GameConfig';

export interface UnitState {
    symbol: SymbolKey;
    grade: GradeKey;
    rank: number;
    absorbLv: number;
}

/** 进化配置本地别名 */
const EVO = GAME_CONFIG.evolution;
/** 品阶顺序（决定 evolve 的下一阶） */
const ORDER: GradeKey[] = GAME_CONFIG.unitGrades.order;
/** 战力基准单位（rank1 任意合法品阶的基础 power） */
const BASE_POWER = 100;

/** 构造一个默认单位（normal / rank1 / 无吸收） */
export function makeUnit(symbol: SymbolKey, grade: GradeKey = 'normal', rank = 1, absorbLv = 0): UnitState {
    return { symbol, grade, rank, absorbLv };
}

/**
 * 计算单位当前属性与战力。
 *   rankMult = rankMultipliers[grade][rank]   —— 品阶×星 的倍率
 *   属性 = baseline × rankMult × getAbsorbLvMultipliers(absorbLv)[axis]
 *   power = BASE_POWER × rankMult              —— 倍率即 rankMultipliers
 * 说明：power 仅由 (grade,rank) 的 rankMultipliers 决定；属性额外叠加吸收等级乘区。
 */
export function computeStats(u: UnitState): { hp: number; atk: number; aspd: number; power: number; rankMult: number } {
    const rankMult = (EVO.rankMultipliers[u.grade] as any)[u.rank] ?? 1.0;
    const abs = EVO.getAbsorbLvMultipliers(u.absorbLv);
    const base = GAME_CONFIG.power.baseline;
    const hp = base.HP0 * rankMult * abs.hp;
    const atk = base.ATK0 * rankMult * abs.atk;
    const aspd = base.ASPD0 * rankMult * abs.aspd;
    const power = BASE_POWER * rankMult;
    return { hp, atk, aspd, power, rankMult };
}

/** 是否可晋升（rank 未达该品阶上限） */
export function canPromote(u: UnitState): boolean {
    return u.rank < EVO.maxRankByGrade[u.grade];
}

/** 晋升到下一级所需的阈值（经验/条件量），不可晋升时返回 null */
export function promoteThreshold(u: UnitState): number | null {
    if (!canPromote(u)) return null;
    const t = (EVO.rankThresholds[u.grade] as any)[u.rank + 1];
    return typeof t === 'number' ? t : null;
}

/**
 * 晋升：rank+1，按 rankMultipliers[grade][newRank] 计算新 power 倍率，
 * 并结合吸收等级乘区给出属性增量 deltaStats。
 */
export function promote(u: UnitState): { ok: boolean; unit: UnitState; deltaStats: any } {
    if (!canPromote(u)) {
        return { ok: false, unit: u, deltaStats: null };
    }
    const before = computeStats(u);
    const newUnit: UnitState = { ...u, rank: u.rank + 1 };
    const after = computeStats(newUnit);
    const deltaStats = {
        hp: after.hp - before.hp,
        atk: after.atk - before.atk,
        aspd: after.aspd - before.aspd,
        power: after.power - before.power,
    };
    return { ok: true, unit: newUnit, deltaStats };
}

/** 是否可进化（品阶未到 prism 且 rank 已满） */
export function canEvolve(u: UnitState): boolean {
    if (u.grade === 'prism') return false;
    return u.rank >= EVO.maxRankByGrade[u.grade];
}

/**
 * 进化：品阶升一阶（按 order 数组），rank 重置为 1，按新阶 rankMultipliers 重新计算。
 */
export function evolve(u: UnitState): { ok: boolean; unit: UnitState; newGrade: GradeKey | null } {
    if (!canEvolve(u)) {
        return { ok: false, unit: u, newGrade: null };
    }
    const idx = ORDER.indexOf(u.grade);
    const newGrade = ORDER[idx + 1];
    const newUnit: UnitState = { ...u, grade: newGrade, rank: 1 };
    return { ok: true, unit: newUnit, newGrade };
}
