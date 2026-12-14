/**
 * 战斗编排管理器（子模块）。
 *
 * 【P3 重构】部队不再是「每波重新召唤、开战即清空」，而是持久化 roster：
 *   - 订阅 eventBus 'win' → rosterSystem.spawnFromWin()（1 条连线 = 1 个单位）；
 *   - 吸收由玩家在战场预览里拖拽触发（原始实现只负责生成单位与开战）；
 *   - startBattle() 以整支 roster 对阵本波敌人；战斗结束不清空部队
 *     （原版 endBattle 从 roster 重新具现化 allies，阵亡不会永久损失单位）。
 *
 * 这样「吸收 → 晋升 → 选子类」的主循环才真正成立，而不是每次白板重开。
 */

import { eventBus } from '../../Manager/EventBus';
import { gameManager } from '../../Manager/GameManager';
import { GAME_CONFIG, GradeKey, SymbolKey } from '../../Model/Config/GameConfig';
import { isBossWave, isJudgementWave } from '../../Model/Config/UnitData';
import { BattleResult, WaveDef } from './BattleSim';
import { buildWaveEnemies, buildAllyUnits, isSuddenDeath } from './WaveFactory';
import { simulateBattle } from './BattleSimulator';
import { effectSystem } from '../Systems/EffectSystem';
import { conditionSystem } from '../Systems/ConditionSystem';
import { rosterSystem } from './RosterSystem';
import { RosterUnit } from './RosterUnit';

export class BattleManager {
    /** 本波部队 = 持久 roster（保持旧字段名，UI 订阅的 armyChanged 契约不变） */
    get currentArmy(): RosterUnit[] {
        return rosterSystem.units;
    }

    /** 最近一次 win 召唤单位的最高品阶（供中奖描边 grade 着色） */
    lastWinGrade: GradeKey = 'normal';
    lastWaveDef: WaveDef | null = null;
    lastResult: BattleResult | null = null;
    /** 最近一场 60Hz 实时模拟的完整结果（含逐帧快照，供视图层播放） */
    lastSimulation: any = null;

    constructor() {
        eventBus.on('win' as any, (payload: any) => this.onWin(payload));
    }

    /** 胜利事件：每条中奖线各召唤 1 个「该线符号」的单位进持久 roster */
    onWin(payload: any): void {
        const result = payload && payload.result ? payload.result : null;
        if (!result || !result.won) return;
        // 原版 main.lua 5110-5136 / 15820-15881：中奖后按线逐步结算，
        // 每条线 resolve 出自己的符号（Joker 通配已折算进 symbolsByLine），
        // 每 step baseCount=1 → 召唤 1 个该线符号的单位。
        // 旧实现用「全局 winSymbol × 线数」聚合召唤：多线混符号时给错单位
        // （枪线+盾线 → 2 个刀战士），这里改为逐线符号计数。
        const winners: number[] = Array.isArray(result.winningLines) ? result.winningLines : [];
        const byLine = (result.symbolsByLine || {}) as Record<number, string>;
        if (winners.length === 0) return;

        const countBySym = new Map<string, number>();
        for (const id of winners) {
            const sym = byLine[id];
            if (!sym) continue;
            countBySym.set(sym, (countBySym.get(sym) || 0) + 1);
        }
        if (countBySym.size === 0) return;

        // 不再按人口上限丢弃连线：原版超员只让顶栏数字变红提示，单位照常入队。
        const before = rosterSystem.units.slice();
        const spawned: RosterUnit[] = [];
        for (const [sym, n] of countBySym) {
            const part = rosterSystem.spawnFromWin(
                sym as SymbolKey, n, gameManager.rng, gameManager.jungsu);
            for (let i = 0; i < part.length; i++) spawned.push(part[i]);
            // 按符号分组发事件，保持 unitsSpawned {spawned, symbol, count} 契约
            eventBus.emit('unitsSpawned' as any, { spawned: part, symbol: sym, count: n });
        }

        // 记录本胜局最高品阶（含被吸收后仍保留的原始品阶）
        const all = spawned.concat(before);
        const order: any = GAME_CONFIG.unitGrades.order;
        let bestIdx = 0;
        for (let i = 0; i < all.length; i++) {
            const gi = order.indexOf(all[i].grade);
            if (gi > bestIdx) bestIdx = gi;
        }
        this.lastWinGrade = (order[bestIdx] as GradeKey) || 'normal';

        eventBus.emit('armyChanged' as any, rosterSystem.units);
        if (rosterSystem.hasPendingClassSelect()) {
            eventBus.emit('classSelectPending' as any, rosterSystem.units);
        }
    }

    /**
     * 统一开战结算：整支 roster 对阵本波敌人。
     * 空部队返回 {ok:false, reason:'no_army'}，不 emit battleEnd。
     */
    startBattle(): { ok: boolean; reason?: string } {
        if (!rosterSystem.units || rosterSystem.units.length === 0) {
            return { ok: false, reason: 'no_army' };
        }

        const mods = effectSystem.compute();
        const rng = (): number => gameManager.rng.next();
        const enemies = buildWaveEnemies(
            gameManager.stage, gameManager.difficulty, gameManager.wave, rng);
        const allies = buildAllyUnits(rosterSystem.units);
        const sim = simulateBattle(allies, enemies, {
            rng: rng,
            mods: mods.battle,
            // 原版战斗没有时间上限（打到敌人全灭或基地被破为止），40s 会让血厚的 Boss 波
            // （第 10/20/30 波）被提前判超时，玩家看到清场却拿不到胜利。这里放宽到 180s 保底。
            maxSec: 180,
            frameStride: 2,
            baseHp: gameManager.baseHP,
            conditions: conditionSystem.list(),
            context: {
                wave: gameManager.wave,
                stage: gameManager.stage,
                difficulty: gameManager.difficulty,
                jungsu: gameManager.jungsu,
                isBossWave: isBossWave(gameManager.wave),
                isJudgementWave: isJudgementWave(gameManager.wave),
                isSuddenDeath: isSuddenDeath(gameManager.wave),
            },
        });

        const waveDef: WaveDef = {
            wave: gameManager.wave,
            enemyPower: Math.round(sim.enemyPower),
            enemyCount: enemies.length,
        };
        const battleResult: BattleResult = {
            win: sim.win,
            turns: sim.turns,
            armyPower: sim.armyPower,
            enemyPower: sim.enemyPower,
            casualties: sim.casualties,
            reward: sim.reward,
        };

        this.lastWaveDef = waveDef;
        this.lastResult = battleResult;
        this.lastSimulation = sim;

        const army = rosterSystem.units.slice();
        eventBus.emit('battleEnd' as any, {
            result: battleResult,
            army,
            waveDef,
            wave: gameManager.wave,
            armySize: army.length,
            simulation: sim,
            // 基地剩余 HP（突破扣血已发生在模拟内，由 Bootstrap/GameManager 回写）
            baseHp: sim.baseHpLeft,
        });

        // 持久 roster：战后不清空（阵亡单位在下一波重新具现化）
        eventBus.emit('armyChanged' as any, rosterSystem.units);
        return { ok: true };
    }

    /** 清空部队（仅供新开一局使用） */
    resetArmy(): void {
        rosterSystem.reset();
        eventBus.emit('armyChanged' as any, rosterSystem.units);
    }
}

/** 全局单例。 */
export const battleManager = new BattleManager();
