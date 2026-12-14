/**
 * 条件触发词条状态（纯逻辑层，不引 cc，ES2015）。
 *
 * 【职责】保存本局已选的条件类词条，供 BattleManager 传给 60Hz 模拟器逐次命中判定，
 * 以及供 Bootstrap 在波次结算时处理两个「结算期」条件。
 * 战斗判定本身是 BattleConditions.evaluateConditions() 纯函数，本模块不 import cc、不跑循环。
 *
 * 【与 EffectSystem 的分工】常驻数值词条写 EffectSystem.options；
 * 条件类词条写这里。两者都由 RandomOptionSystem.select() 按 OPTION_RULES 分派。
 */
import { eventBus } from '../../Manager/EventBus';
import { ConditionId, ConditionEffect } from '../Battle/BattleTypes';

export class ConditionSystem {
    /** 已选条件（允许同名叠加，对应原版可重复抽到同一词条） */
    effects: ConditionEffect[] = [];

    add(id: ConditionId, value: number): void {
        const v = Number(value);
        if (!id || !isFinite(v)) return;
        this.effects.push({ id: id, value: v });
        eventBus.emit('conditionAdded' as any, { id: id, value: v });
    }

    /** 返回拷贝，避免调用方就地修改内部状态 */
    list(): ConditionEffect[] {
        const out: ConditionEffect[] = [];
        for (let i = 0; i < this.effects.length; i++) {
            out.push({ id: this.effects[i].id, value: this.effects[i].value });
        }
        return out;
    }

    /** 同名条件的合计数值 */
    valueOf(id: ConditionId): number {
        let sum = 0;
        for (let i = 0; i < this.effects.length; i++) {
            if (this.effects[i].id === id) sum += this.effects[i].value;
        }
        return sum;
    }

    has(id: ConditionId): boolean {
        for (let i = 0; i < this.effects.length; i++) {
            if (this.effects[i].id === id) return true;
        }
        return false;
    }

    /** 19 피해 복구：波次失败时恢复的基地 HP（每个词条 1 点，可叠加） */
    waveLossRecovery(): number {
        return this.has('damageRecovery') ? Math.floor(this.valueOf('damageRecovery')) : 0;
    }

    /** 22 축적된 풍요：精气 ≥10 时每波结束获得的金币 */
    waveEndGold(jungsu: number): number {
        if (jungsu < 10 || !this.has('accumulatedWealth')) return 0;
        return Math.max(0, Math.floor(this.valueOf('accumulatedWealth')));
    }

    reset(): void {
        this.effects = [];
    }
}

export const conditionSystem = new ConditionSystem();
