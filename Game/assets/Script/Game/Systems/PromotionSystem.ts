/**
 * 晋升 / 印记吸收成长（纯逻辑层，不引 cc，ES2015）。
 *
 * 【接线目的】Promotion.ts 的 promote()/evolve() 与 ImprintData.ts 的 32×5 级数据早已移植，
 * 但 BattleManager.summonArmy() 写死 createUnit(symbol, 'normal', rank, 0)，
 * 导致「晋升三选一」「印记吸收」对玩法零影响。
 *
 * 【设计】本项目的部队是每波重新召唤的（开战后 currentArmy 清空），没有跨波单位池，
 * 因此把原版「对某个单位晋升」等价映射为「跨波成长模板」：
 *   - rank      -> 后续召唤单位的星级下限加成
 *   - grade     -> 后续召唤单位的品阶保底
 *   - absorbLv  -> 后续召唤单位的印记吸收等级（UnitModel 会乘 getAbsorbLvMultipliers）
 * 这样每次三选一都永久提升后续所有召唤单位，且仍走 Promotion.ts 的真实晋升/进化逻辑。
 */
import { eventBus } from '../../Manager/EventBus';
import { GradeKey, GAME_CONFIG } from '../../Model/Config/GameConfig';
import {
    UnitState, makeUnit, promote, evolve, canPromote, canEvolve,
} from '../Progression/Promotion';
import { absorbSystem } from './AbsorbSystem';

export type GrowthKey = 'rank' | 'absorb' | 'evolve';

export interface GrowthChoice {
    index: number;
    key: GrowthKey;
    name: string;
    desc: string;
    available: boolean;
}

export interface GrowthState {
    grade: GradeKey;
    rank: number;
    absorbLv: number;
    /** 已完成的进化次数。原版进化是「解锁更高成长上限」，不应让已获得的战力归零 */
    evolveCount: number;
}

const MAX_ABSORB = 5;
const ORDER: GradeKey[] = GAME_CONFIG.unitGrades.order;

export class PromotionSystem {
    /** 跨波成长模板；symbol 仅占位，真正生效的是 grade/rank/absorbLv */
    template: UnitState = makeUnit('W', 'normal', 1, 0);
    history: GrowthKey[] = [];
    /**
     * 已完成进化次数。
     * 【历史缺陷】evolve() 按原版语义把 rank 重置为 1，但本项目是「每波重新召唤」，
     * 单位属性由 (grade, rank, absorbLv) 纯派生，rank 3 → 新阶 rank 1 会让战力
     * 直接掉 3~5 倍，「进化」反而变成净削弱，W17 起连败卡关。
     * 召唤侧据此把已获得的星级层级补偿回来（见 BattleManager.summonArmy）。
     */
    evolveCount: number = 0;

    growth(): GrowthState {
        return {
            grade: this.template.grade,
            rank: this.template.rank,
            absorbLv: this.template.absorbLv,
            evolveCount: this.evolveCount,
        };
    }

    /** 品阶顺序下标，供召唤时与石头抽到的品阶比较取高者 */
    gradeIndex(): number {
        const i = ORDER.indexOf(this.template.grade);
        return i < 0 ? 0 : i;
    }

    choices(): GrowthChoice[] {
        const g = this.growth();
        return [
            {
                index: 0, key: 'rank', name: 'PROMOTE',
                desc: 'Rank ' + g.rank + ' -> ' + (g.rank + 1) + '  (all future units)',
                available: canPromote(this.template),
            },
            {
                index: 1, key: 'absorb', name: 'ABSORB IMPRINT',
                desc: 'Absorb Lv ' + g.absorbLv + ' -> ' + (g.absorbLv + 1) + '  (HP/ATK/ASPD)',
                available: g.absorbLv < MAX_ABSORB,
            },
            {
                index: 2, key: 'evolve', name: 'EVOLVE',
                desc: 'Grade up at max rank  (resets rank to 1)',
                available: canEvolve(this.template),
            },
        ];
    }

    /** 应用一次成长；返回是否成功（不可用选项不改动任何状态） */
    apply(key: string): { ok: boolean; reason?: string; state?: GrowthState } {
        if (key === 'rank') {
            const r = promote(this.template);
            if (!r.ok) return { ok: false, reason: 'cannotPromote' };
            this.template = r.unit;
        } else if (key === 'absorb') {
            if (this.template.absorbLv >= MAX_ABSORB) {
                return { ok: false, reason: 'absorbMaxed' };
            }
            // 词条12 Lunch Box：被吸收时吸收LV 额外 +N（AbsorbSystem 持有，整局持续）
            const grant = absorbSystem.onAbsorb();
            const newLv = Math.min(MAX_ABSORB, this.template.absorbLv + 1 + grant.absorbLv);
            this.template = {
                symbol: this.template.symbol, grade: this.template.grade,
                rank: this.template.rank, absorbLv: newLv,
            };
            // 词条13/18：被吸收时额外授予精气 / 金币，通过事件交给 Bootstrap 落账
            if (grant.jungsu > 0 || grant.coins > 0) {
                eventBus.emit('absorbCompleted' as any, { jungsu: grant.jungsu, coins: grant.coins });
            }
        } else if (key === 'evolve') {
            const r = evolve(this.template);
            if (!r.ok) return { ok: false, reason: 'cannotEvolve' };
            this.template = r.unit;
            this.evolveCount++;
        } else {
            return { ok: false, reason: 'unknownKey' };
        }
        this.history.push(key as GrowthKey);
        const state = this.growth();
        eventBus.emit('growthChanged' as any, state);
        return { ok: true, state: state };
    }

    /** 供 UI：当前成长摘要（英文，像素字体安全） */
    summary(): string {
        const g = this.growth();
        return 'GRADE ' + String(g.grade).toUpperCase() +
            '  RANK ' + g.rank + '  ABSORB ' + g.absorbLv;
    }

    reset(): void {
        this.template = makeUnit('W', 'normal', 1, 0);
        this.history = [];
        this.evolveCount = 0;
    }
}

export const promotionSystem = new PromotionSystem();
