/**
 * 印记 → 单位战斗属性聚合（源：constants.lua M.imprint / IMPRINT_BY_UNIT）。
 *
 * 原版每个 roster 单位出生时带一个默认印记（getImprintFromUnit(sym, grade)），
 * 吸收时可把对方印记升级 / 搬运；印记数值在 battlefield.lua 中逐项参与战斗。
 * 本模块把「单位身上的印记列表」折算成一组平铺参数，供 WaveFactory / BattleSimulator 消费。
 */

import { getImprint } from '../../Model/Config/ImprintData';

export interface ImprintAgg {
    hpFrac: number;
    atkFrac: number;
    pwrMul: number;
    rangeAdd: number;
    dr: number;
    blockProb: number;
    maxTargets: number;
    extraHitFrac: number;
    extraHitEvery: number;
    stunChance: number;
    stunDur: number;
    knockbackDist: number;
    slowFrac: number;
    slowDur: number;
    dotRatio: number;
    dotDur: number;
    dotTick: number;
    stealFrac: number;
    nextHitMult: number;
    killBoost: number;
    spreadFrac: number;
    spreadTargets: number;
    spreadRange: number;
    skillDmg: number;
    /** 自爆：死亡时对周围敌人造成 自身 ATK x 倍伤害 */
    atkDamageFrac: number;
    /** 地震：攻击时 chance 触发 AoE + 眩晕，icd 秒冷却 */
    quakeChance: number;
    quakeMult: number;
    quakeStun: number;
    quakeIcd: number;
    /** 威严：光环削弱全体敌人 ATK / 最大 HP */
    atkDebuff: number;
    hpDebuff: number;
}

export function neutralImprintAgg(): ImprintAgg {
    return {
        hpFrac: 0, atkFrac: 0, pwrMul: 1, rangeAdd: 0, dr: 0, blockProb: 0,
        maxTargets: 1, extraHitFrac: 0, extraHitEvery: 0,
        stunChance: 0, stunDur: 0, knockbackDist: 0,
        slowFrac: 0, slowDur: 0, dotRatio: 0, dotDur: 0, dotTick: 1,
        stealFrac: 0, nextHitMult: 1, killBoost: 0,
        spreadFrac: 0, spreadTargets: 0, spreadRange: 0, skillDmg: 0,
        atkDamageFrac: 0, quakeChance: 0, quakeMult: 0, quakeStun: 0, quakeIcd: 0,
        atkDebuff: 0, hpDebuff: 0,
    };
}

function num(stats: any, key: string): number {
    const v = Number(stats && stats[key]);
    return isFinite(v) ? v : 0;
}

/** 聚合单位身上所有印记（同一 id 取实例 level） */
export function aggregateImprints(imprints: any[] | null | undefined): ImprintAgg {
    const agg = neutralImprintAgg();
    if (!Array.isArray(imprints)) return agg;
    const seen: Record<string, boolean> = {};
    for (let i = 0; i < imprints.length; i++) {
        const inst: any = imprints[i];
        if (!inst) continue;
        const id = String(inst.id || inst);
        if (!id || seen[id]) continue;
        seen[id] = true;
        const def = getImprint(id);
        if (!def) continue;
        const level = Math.max(1, Math.min(def.levels.length, Math.floor(Number(inst.level) || 1)));
        const stats: any = (def.levels[level - 1] && def.levels[level - 1].stats) || {};

        agg.hpFrac += num(stats, 'hpFrac') + num(stats, 'hpBoost');
        agg.atkFrac += num(stats, 'atkFrac') + num(stats, 'atkBoost');
        const pm = num(stats, 'pwrMul');
        if (pm > 0) agg.pwrMul *= pm;
        agg.rangeAdd += num(stats, 'range');
        agg.dr += num(stats, 'damageReduction');
        agg.blockProb = Math.max(agg.blockProb, num(stats, 'blockProb'));
        const mt = num(stats, 'maxTargets') || num(stats, 'maxPierceTargets');
        if (mt > 0) agg.maxTargets = Math.max(agg.maxTargets, mt);
        agg.extraHitFrac = Math.max(agg.extraHitFrac, num(stats, 'extraHitFrac'));
        agg.extraHitEvery = Math.max(agg.extraHitEvery, num(stats, 'every'));
        const stun = num(stats, 'stun') || (num(stats, 'chance') && num(stats, 'stunDur') ? num(stats, 'chance') : 0);
        if (stun > 0) {
            agg.stunChance = Math.max(agg.stunChance, Math.min(1, stun));
            agg.stunDur = Math.max(agg.stunDur, num(stats, 'stunDur') || num(stats, 'dur'));
        }
        agg.knockbackDist = Math.max(agg.knockbackDist, num(stats, 'knockbackDist') || num(stats, 'knockback'));
        agg.slowFrac = Math.max(agg.slowFrac, num(stats, 'slowFrac'));
        agg.slowDur = Math.max(agg.slowDur, num(stats, 'dur') || num(stats, 'duration'));
        agg.dotRatio = Math.max(agg.dotRatio, num(stats, 'dotRatio'));
        agg.dotDur = Math.max(agg.dotDur, num(stats, 'duration') || num(stats, 'dur'));
        agg.dotTick = Math.max(0.1, num(stats, 'tickInterval') || agg.dotTick);
        agg.stealFrac = Math.max(agg.stealFrac, num(stats, 'stealFrac'));
        const nh = num(stats, 'nextHitDamageMult');
        if (nh > 0) agg.nextHitMult = Math.max(agg.nextHitMult, nh);
        agg.killBoost = Math.max(agg.killBoost, num(stats, 'killDamageBoost'));
        agg.spreadFrac = Math.max(agg.spreadFrac, num(stats, 'spreadFrac'));
        agg.spreadTargets = Math.max(agg.spreadTargets, num(stats, 'spreadTargets'));
        agg.spreadRange = Math.max(agg.spreadRange, num(stats, 'spreadRange'));
        agg.skillDmg = Math.max(agg.skillDmg, num(stats, 'skillDmg'));
        agg.atkDamageFrac = Math.max(agg.atkDamageFrac, num(stats, 'atkDamageFrac'));
        const dm = num(stats, 'damageMult');
        const ch = num(stats, 'chance');
        if (dm > 0 && ch > 0) {
            agg.quakeChance = Math.max(agg.quakeChance, Math.min(1, ch));
            agg.quakeMult = Math.max(agg.quakeMult, dm);
            agg.quakeStun = Math.max(agg.quakeStun, num(stats, 'stunDur'));
            agg.quakeIcd = Math.max(agg.quakeIcd, num(stats, 'icd'));
        }
        agg.atkDebuff = Math.max(agg.atkDebuff, num(stats, 'atkDebuff'));
        agg.hpDebuff = Math.max(agg.hpDebuff, num(stats, 'hpDebuff'));
    }
    return agg;
}
