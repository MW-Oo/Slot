/**
 * 吸收触发链（纯逻辑层，不引 cc，ES2015）。
 *
 * 【职责】原版 SlotBound 的 12/13/18 三个词条是「被吸收时」触发：
 *   - 12 도시락(Lunch Box)      —— 吸收时 吸收LV +N
 *   - 13 황금알(Golden Egg)     —— 吸收时 精气(jungsu) +N
 *   - 18 비상금(Emergency Fund) —— 吸收时 金币 +N
 * 此前这些被错当成常驻加成（maxHpBonus / startGold），完全脱离原版语义。
 *
 * 【设计】本项目的部队是每波重新召唤的，「吸收」动作等价于 PromotionSystem 的成长
 * 'absorb'（把印记吸收等级 +1）。因此：
 *   - RandomOptionSystem 选中 12/13/18 时，把数值累加进本单例（持续整局生效）；
 *   - PromotionSystem.apply('absorb') 调用 onAbsorb() 取回本次授予量，把吸收LV 增量
 *     与额外授予一并落地，并通过事件 'absorbCompleted' 让 Bootstrap 给玩家发精气/金币。
 *
 * 词条每局持续生效（每次吸收都触发），所以 onAbsorb 不清零；开新局时由调用方 reset()。
 */
import { eventBus } from '../../Manager/EventBus';

export type AbsorbKind = 'lv' | 'jungsu' | 'coins';

export class AbsorbSystem {
    /** 吸收时额外增加的吸收LV（词条12 Lunch Box） */
    lvBonus: number = 0;
    /** 吸收时额外授予的精气（词条13 Golden Egg） */
    jungsuBonus: number = 0;
    /** 吸收时额外授予的金币（词条18 Emergency Fund） */
    coinsBonus: number = 0;

    /** 累加一个吸收触发词条的数值 */
    add(kind: AbsorbKind, value: number): void {
        const v = Number(value) || 0;
        if (kind === 'lv') this.lvBonus += v;
        else if (kind === 'jungsu') this.jungsuBonus += v;
        else if (kind === 'coins') this.coinsBonus += v;
    }

    /** 一次吸收发生时调用：返回本次应授予的量（不清零，词条整局持续生效） */
    onAbsorb(): { absorbLv: number; jungsu: number; coins: number } {
        return { absorbLv: this.lvBonus, jungsu: this.jungsuBonus, coins: this.coinsBonus };
    }

    /** 已登记的总量（供测试判断是否有吸收词条生效） */
    total(): number {
        return Math.abs(this.lvBonus) + Math.abs(this.jungsuBonus) + Math.abs(this.coinsBonus);
    }

    reset(): void {
        this.lvBonus = 0;
        this.jungsuBonus = 0;
        this.coinsBonus = 0;
    }
}

export const absorbSystem = new AbsorbSystem();

// 类型补充（供上方 eventBus 占位，避免某些构建链对未使用 import 的告警）
void eventBus;
