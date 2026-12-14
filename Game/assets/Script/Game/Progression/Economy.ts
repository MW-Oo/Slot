/**
 * 波次经济 + 刷怪品阶概率（纯逻辑，可单测）。
 * 数据驱动：数值取自 GAME_CONFIG.economy / GAME_CONFIG.unitGrades。
 *
 * 与原型对齐（只读参考）：
 *   src/game/stone.lua —— unit_spawn_probability 三套预设（Origin/Mile/Blessing）
 *   （本文件 STONE_SPAWN_PRESETS 与 stone.lua defs 完全一致）
 */

import { GAME_CONFIG, GradeKey } from '../../Model/Config/GameConfig';
import { RNG } from '../../Utils/RNG';

const ECON = GAME_CONFIG.economy;
/** 品阶顺序，用于 rollGrade 的权重抽取顺序 */
const ORDER: GradeKey[] = GAME_CONFIG.unitGrades.order;

export interface WaveReward {
    base: number;
    fastBonus: number;
    survivalBonus: number;
    /** 每波固定额外金币（main.lua L4313-4318） */
    fixedGold: number;
    total: number;
}

/**
 * 波次结算奖励（对齐 main.lua L4208-4294 / L4313-4318）。
 *   base          = baseClear (=100)，与波次无关
 *   fastBonus     = floor(fastClearBonusMax × (1 - min(fastClearTime,dur)/fastClearTime) + 0.5)
 *   survivalBonus = floor(survivalBonusMax × (1 - min(1, deaths/3)) + 0.5)
 *   胜利 total    = base + fastBonus + survivalBonus + perWaveFixedGold
 *   失败 total    = condolenceOnFail + comebackBonus + perWaveFixedGold（其余分项归零）
 * wave 参数保留但不再参与数值（原版奖励与波次无关）。
 */
export function computeWaveReward(
    wave: number,
    clearTimeSec: number,
    survived: boolean,
    deaths: number = 0,
    comebackBonus: number = 0,
): WaveReward {
    const w = ECON.wave;
    const fixedGold = w.perWaveFixedGold;
    if (!survived) {
        return {
            base: 0,
            fastBonus: 0,
            survivalBonus: 0,
            fixedGold,
            total: w.condolenceOnFail + comebackBonus + fixedGold,
        };
    }
    const base = w.baseClear;
    const fastBonus = Math.floor(w.fastClearBonusMax * (1 - Math.min(w.fastClearTime, clearTimeSec) / w.fastClearTime) + 0.5);
    const survivalBonus = Math.floor(w.survivalBonusMax * (1 - Math.min(1, deaths / 3)) + 0.5);
    const total = base + fastBonus + survivalBonus + fixedGold;
    return { base, fastBonus, survivalBonus, fixedGold, total };
}

/** 失败结算金币 = condolenceOnFail + perWaveFixedGold（= 410，按配置值计算） */
export function computeFailCompensation(): number {
    return ECON.wave.condolenceOnFail + ECON.wave.perWaveFixedGold;
}

/** 默认刷怪概率（normal=1，其余 0），返回拷贝不与配置共享引用 */
export function defaultGradeProbabilities(): Record<GradeKey, number> {
    return { ...GAME_CONFIG.unitGrades.probabilities };
}

/**
 * 按权重抽品阶。使用 RNG.weightedPick（内部已归一化），传入 order 保证抽键顺序稳定。
 * probs 不必预先归一化；权重 ≤0 的品阶不会命中。
 */
export function rollGrade(rng: RNG, probs: Record<GradeKey, number>): GradeKey {
    return rng.weightedPick(probs as any, ORDER) as GradeKey;
}

/**
 * 与 stone.lua 对齐的刷怪概率预设（unit_spawn_probability）。
 *   Origin   —— 近源石（근원 스톤）：普通 60% / 高级 30% / 稀有 8.5% / 传说 1% / 棱镜 0.5%
 *   Mile    —— 里程碑石（마일 스톤）：普通 50% / 高级 35% / 稀有 13.5% / 传说 1% / 棱镜 0.5%
 *   Blessing—— 祝福石（축복 스톤）：普通 40% / 高级 40% / 稀有 16.5% / 传说 3% / 棱镜 0.5%
 */
export const STONE_SPAWN_PRESETS: Record<'Origin' | 'Mile' | 'Blessing', Record<GradeKey, number>> = {
    Origin: { normal: 0.60, advanced: 0.30, rare: 0.085, legendary: 0.01, prism: 0.005 },
    Mile: { normal: 0.50, advanced: 0.35, rare: 0.135, legendary: 0.01, prism: 0.005 },
    Blessing: { normal: 0.40, advanced: 0.40, rare: 0.165, legendary: 0.03, prism: 0.005 },
};

/** 取某预设概率（对齐 stone.lua applySpawnEffect） */
export function presetProbabilities(name: 'Origin' | 'Mile' | 'Blessing'): Record<GradeKey, number> {
    return { ...STONE_SPAWN_PRESETS[name] };
}

/** 战术利息（main.lua L1001-1014）：min(maxBonus, floor(coins/goldPerStep)*bonusPerStep) */
export function grantTacticalInterest(coins: number, maxBonus: number): number {
    const t = ECON.tacticalInterest;
    return Math.min(maxBonus, Math.floor(coins / t.goldPerStep) * t.bonusPerStep);
}
