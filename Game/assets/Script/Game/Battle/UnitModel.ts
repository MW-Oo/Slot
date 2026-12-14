/**
 * 单位实例模型（战斗模块）。
 *
 * 从 SymbolKey + GradeKey + rank(1..3) + absorbLv 计算 HP / ATK / ASPD / Power。
 * 战力一律复用原版权威公式 Game/Power.ts 的 power()（alpha / betaAtk / betaASPD /
 * aspdEff 修正），不再维护第二套简化公式。
 *
 * 数值派生（数据驱动）：
 *   - 每个 Symbol 的基础三围严格对齐原版 ALLY_PRESETS（battlefield.lua L5294-5303）。
 *   - 品阶标量 GRADE_SCALAR、阶级目标 PWR 倍率 rankMultipliers[grade][rank]
 *     都按「目标 PWR 倍率」反解成三围乘数后再应用（见 statScaleForPower）。
 *   - 吸收等级乘区分项叠加。
 * 该派生保证：同符号下 rank 越高 / grade 越高 / absorbLv 越高，Power 严格递增。
 */

import { GAME_CONFIG, SymbolKey, GradeKey } from '../../Model/Config/GameConfig';
import { power as powerOf } from '../Power';

export interface UnitStats {
    hp: number;
    atk: number;
    aspd: number;
}

/**
 * 各符号基础三围 —— 严格对齐原版 battlefield.lua L5294-5303 的 ALLY_PRESETS。
 *
 * 【历史缺陷】这里曾写过一套「归一为内部语义」的自造数值（W=120/15/1.6），
 * 而实时战斗用的 EnemyPreset 却是原版数值。结果友军 W rank1 的 power 变成
 * 185.8，而原版应为 power(70,9,1.5)=88.28；再叠加 rankMult 后失衡被放大到
 * 几十倍。现统一以原版预设为唯一基准。
 */
export const SYMBOL_BASE_STATS: Record<SymbolKey, UnitStats> = {
    W: { hp: 70,  atk: 9,  aspd: 1.5 },   // L5294 전사
    A: { hp: 40,  atk: 8,  aspd: 1.3 },   // L5295 궁수
    S: { hp: 65,  atk: 12, aspd: 1.25 },  // L5296 창병
    M: { hp: 55,  atk: 17, aspd: 1.135 }, // L5299 메이지
    H: { hp: 90,  atk: 17, aspd: 1.135 }, // L5301 기병
    D: { hp: 120, atk: 23, aspd: 1.20 },  // L5303 결투사
};

/**
 * 权威公式 PWR ∝ hp^alpha × atk^betaAtk × aspdEff^betaASPD，三围统一乘 m 时
 * 近似 ∝ m^(alpha + betaAtk + betaASPD) = m^2.4（aspdEff 有 tau 修正，故为近似）。
 * 原版 `rankMultipliers` / `GRADE_SCALAR` 是「目标 PWR 倍率」（见 Promotion.computeStats
 * 的 `power = BASE_POWER * rankMult`），不是三围乘数。直接把倍率乘到三围上会让 power
 * 变成 rankMult^2.2 甚至更高（rank3 实测 29~31 倍），必须反解成三围乘数再应用。
 */
const POWER_EXP = GAME_CONFIG.power.alpha + GAME_CONFIG.power.betaAtk
    + GAME_CONFIG.power.betaASPD; // 0.6 + 0.7 + 1.1 = 2.4

function statScaleForPower(targetPowerMult: number): number {
    return Math.pow(Math.max(1e-9, targetPowerMult), 1 / POWER_EXP);
}

/** 品阶标量（单调递增，使 rank==1 时不同品阶的 Power 也有区分）。 */
export const GRADE_SCALAR: Record<GradeKey, number> = {
    normal: 1.0,
    advanced: 1.4,
    rare: 1.9,
    legendary: 2.6,
    prism: 3.5,
};

/**
 * 战力公式（纯函数，引擎无关）。
 * 【历史缺陷】这里曾有一套 `100*(hp/HP0)^0.6*(atk*aspd/(ATK0*ASPD0))^0.8` 的简化式，
 * 与 Game/Power.ts 的原版权威公式给出不同结果（同样 70/9/1.5：100 vs 88.28），
 * 导致 UnitModel.power 与结算面板 / BattleSimulator 的战力量纲不一致。现在统一委托。
 */
export function computePower(hp: number, atk: number, aspd: number): number {
    return powerOf(hp, atk, aspd);
}

function clampRank(rank: number): number {
    const n = Math.floor(Number(rank));
    if (!Number.isFinite(n)) return 1;
    return Math.max(1, Math.min(3, n));
}

function clampAbsorbLv(v: number): number {
    const n = Math.floor(Number(v));
    if (!Number.isFinite(n)) return 0;
    return Math.max(0, Math.min(999, n));
}

export class UnitModel {
    symbol: SymbolKey;
    grade: GradeKey;
    rank: number;
    absorbLv: number;

    hp: number;
    atk: number;
    aspd: number;
    power: number;

    constructor(symbol: SymbolKey, grade: GradeKey, rank: number, absorbLv: number) {
        this.symbol = symbol;
        this.grade = grade;
        this.rank = clampRank(rank);
        this.absorbLv = clampAbsorbLv(absorbLv);

        const base = SYMBOL_BASE_STATS[this.symbol];
        const am = GAME_CONFIG.evolution.getAbsorbLvMultipliers(this.absorbLv);
        // 目标 PWR 倍率 → 三围乘数（见 statScaleForPower 说明）
        const gradeScale = statScaleForPower(GRADE_SCALAR[this.grade]);
        const rankPowerMult = (GAME_CONFIG.evolution.rankMultipliers as any)[this.grade][this.rank] ?? 1;
        const rankScale = statScaleForPower(rankPowerMult);

        this.hp = Math.max(1, base.hp * gradeScale * rankScale * am.hp);
        this.atk = Math.max(1, base.atk * gradeScale * rankScale * am.atk);
        this.aspd = Math.max(0.1, base.aspd * gradeScale * rankScale * am.aspd);
        this.power = computePower(this.hp, this.atk, this.aspd);
    }

    /** 重算战力（派生量已缓存，这里提供显式接口以备外部刷新）。 */
    computePower(): number {
        this.power = computePower(this.hp, this.atk, this.aspd);
        return this.power;
    }

    toStats(): UnitStats {
        return { hp: this.hp, atk: this.atk, aspd: this.aspd };
    }
}

/** 工厂：创建一个单位实例。 */
export function createUnit(symbol: SymbolKey, grade: GradeKey, rank: number, absorbLv: number): UnitModel {
    return new UnitModel(symbol, grade, rank, absorbLv);
}
