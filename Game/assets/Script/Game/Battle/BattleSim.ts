/**
 * 战场战斗结算（纯函数，引擎无关，可单测）。
 *
 * 设计：
 *   - 老虎机赢线后召唤单位组成 army（编排层负责）。
 *   - 每波敌人有总战力（随 wave 递增）与数量。
 *   - resolveBattle 比较双方总战力 + 小幅随机扰动决定胜负；
 *     胜则按 GAME_CONFIG.economy.wave 给奖励（baseClear + 快速/生存奖励占位），
 *     败则 condolenceOnFail 补偿。
 *
 * 纯逻辑、可种子复现：resolveBattle 对同一个 rng 流消耗固定次数的 next()，
 * 因此相同 seed 的同参数调用结果完全一致。
 */

import { RNG } from '../../Utils/RNG';
import { GAME_CONFIG } from '../../Model/Config/GameConfig';
import { UnitModel } from './UnitModel';

export interface WaveDef {
    wave: number;
    enemyPower: number;
    enemyCount: number;
}

export interface BattleResult {
    win: boolean;
    turns: number;
    armyPower: number;
    enemyPower: number;
    casualties: number;
    reward: number;
}

/** 生成一波敌人定义：敌人总战力随 wave 单调递增（线性 + 二次项，保证递增且不溢出）。 */
export function generateWave(wave: number, rng: RNG): WaveDef {
    const w = Math.max(1, Math.floor(Number(wave) || 1));
    const enemyPower = Math.round(50 + 40 * (w - 1) + 5 * (w - 1) * (w - 1));
    const enemyCount = Math.max(1, 3 + Math.floor((w - 1) / 2) + rng.range(0, 2));
    return { wave: w, enemyPower, enemyCount };
}

/** 计算 army 总战力。 */
export function armyPower(army: UnitModel[]): number {
    let sum = 0;
    for (const u of army) sum += u.power;
    return sum;
}

/**
 * 结算一场战斗。
 * 胜负：effectiveArmy = armyPower * (1 + noise)，noise ∈ [-0.15, +0.15]（小幅扰动）。
 *   - 空 army 直接判负（边界）。
 *   - win = effectiveArmy >= enemyPower。
 * 确定性：每次调用恰好消耗 2 次 rng.next()（noise 1 次 + 伤亡 1 次），与分支无关。
 */
export function resolveBattle(army: UnitModel[], waveDef: WaveDef, rng: RNG): BattleResult {
    const ap = armyPower(army);
    const ep = Math.max(0, waveDef.enemyPower);
    const empty = !army || army.length === 0;

    const noise = (rng.next() * 2 - 1) * 0.15;
    const effectiveAp = ap * (1 + noise);
    const win = !empty && effectiveAp >= ep;

    const turns = Math.max(1, (army ? army.length : 0) + waveDef.enemyCount);

    let casualties = 0;
    if (!empty) {
        if (win) {
            // 胜利：少量伤亡，强敌相对越强损失略多
            const lossRate = 0.1 + 0.2 * (ep / (ap + ep));
            casualties = Math.floor(army.length * lossRate * (0.5 + rng.next() * 0.5));
        } else {
            // 失败：大量伤亡
            casualties = Math.floor(army.length * (0.5 + rng.next() * 0.5));
        }
    }
    casualties = Math.max(0, Math.min(army ? army.length : 0, casualties));

    const eco = GAME_CONFIG.economy.wave;
    const reward = win
        ? eco.baseClear + eco.fastClearBonusMax + eco.survivalBonusMax
        : eco.condolenceOnFail;

    return {
        win,
        turns,
        armyPower: ap,
        enemyPower: ep,
        casualties,
        reward,
    };
}
