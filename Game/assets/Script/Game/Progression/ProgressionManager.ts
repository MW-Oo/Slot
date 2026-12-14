/**
 * 晋升/经济模块管理器（把 Promotion + Economy 串起来）。
 * 持有单位花名册（每符号一个 UnitState），对外提供晋升/进化/波次结算接口。
 *
 * 与全局 gameManager 解耦：本模块【不直接改 gameManager.coins】，
 * 波次奖励通过 eventBus.emit('coinsChanged' as any, {...}) 通知，由协调层落账。
 * 新事件用 as any（遵循开发规范，不改动 EventBus.ts / GameManager.ts）。
 *
 * 存档：花名册切片由 Model/Save/ProgressionSave.ts 负责（migrate/默认值/clamp），
 * 本模块只负责导出/导入该切片。
 */

import { GAME_CONFIG, SymbolKey, GradeKey } from '../../Model/Config/GameConfig';
import { eventBus } from '../../Manager/EventBus';
import {
    UnitState,
    makeUnit,
    canPromote,
    promote,
    canEvolve,
    evolve,
    computeStats,
} from './Promotion';
import { computeWaveReward, computeFailCompensation } from './Economy';
import { ProgressionSaveData, defaultProgressionSave, migrate } from '../../Model/Save/ProgressionSave';

const SYMBOLS: SymbolKey[] = GAME_CONFIG.slot.symbols;

export class ProgressionManager {
    private roster: Map<SymbolKey, UnitState> = new Map();
    /** 最近一次波次奖励（供协调层/UI 读取） */
    lastReward: any = null;

    constructor() {
        for (const s of SYMBOLS) this.roster.set(s, makeUnit(s));
    }

    getUnit(symbol: SymbolKey): UnitState | undefined {
        return this.roster.get(symbol);
    }

    getAllUnits(): UnitState[] {
        return [...this.roster.values()];
    }

    /** 晋升某符号单位；成功则写回花名册 */
    tryPromote(symbol: SymbolKey): { ok: boolean; unit?: UnitState; deltaStats?: any } {
        const u = this.roster.get(symbol);
        if (!u) return { ok: false };
        if (!canPromote(u)) return { ok: false, unit: u };
        const res = promote(u);
        if (res.ok) this.roster.set(symbol, res.unit);
        return { ok: res.ok, unit: res.unit, deltaStats: res.deltaStats };
    }

    /** 进化某符号单位；成功则写回花名册（品阶升阶、rank 重置） */
    tryEvolve(symbol: SymbolKey): { ok: boolean; unit?: UnitState; newGrade?: GradeKey | null } {
        const u = this.roster.get(symbol);
        if (!u) return { ok: false };
        if (!canEvolve(u)) return { ok: false, unit: u };
        const res = evolve(u);
        if (res.ok) this.roster.set(symbol, res.unit);
        return { ok: res.ok, unit: res.unit, newGrade: res.newGrade };
    }

    /** 将花名册当前属性回读（供 UI 刷新） */
    statsOf(symbol: SymbolKey): ReturnType<typeof computeStats> | null {
        const u = this.roster.get(symbol);
        return u ? computeStats(u) : null;
    }

    /**
     * 波次结算：计算奖励并通过事件总线通知（不直改 gameManager.coins）。
     * 返回奖励对象，便于测试 / 协调层直接消费。
     */
    onWaveClear(wave: number, clearTimeSec: number, survived: boolean): any {
        const reward = computeWaveReward(wave, clearTimeSec, survived);
        this.lastReward = reward;
        eventBus.emit('coinsChanged' as any, { source: 'progression', amount: reward.total, reward });
        return reward;
    }

    /** 失败抚慰金 */
    failCompensation(): number {
        return computeFailCompensation();
    }

    /** 导出花名册存档切片 */
    toSave(): ProgressionSaveData {
        const data = defaultProgressionSave();
        for (const u of this.roster.values()) {
            data.units[u.symbol] = { grade: u.grade, rank: u.rank, absorbLv: u.absorbLv };
        }
        return data;
    }

    /** 从存档切片还原花名册（经 migrate 兜底） */
    applySave(raw: any): void {
        const data = migrate(raw);
        for (const s of SYMBOLS) {
            const su = data.units[s];
            const u = this.roster.get(s);
            if (u && su) {
                u.grade = su.grade;
                u.rank = su.rank;
                u.absorbLv = su.absorbLv;
            }
        }
    }
}

/** 全局单例 */
export const progressionManager = new ProgressionManager();
