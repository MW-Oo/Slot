/**
 * 条件触发词条 —— 战斗内判定契约（纯 TS，不引 cc，ES2015）。
 *
 * 【为什么要有这一层】第 4 轮把 22 个随机词条接进主循环时，一批「条件触发」类
 * （首击 / 最后一个敌人 / 低血 / 审判波 / Boss 波 / 阵亡友军 / 精气 / 失血比例）
 * 只能按常驻加成近似，标了 approx=true。本模块把这些条件做成真正的逐次命中判定。
 *
 * 【层次】本文件属于 Battle 层，只放类型 + 纯函数；状态存储放 Systems/ConditionSystem，
 * 避免 BattleSimulator 反向依赖 Systems 单例。
 */

import { ConditionId, ConditionEffect } from './BattleTypes';

/**
 * 条件 id 语义（与 RandomOptionData 的 22 词条对应）：
 *   openingStrike=04 개시 일격 / finisher=05 마무리 일격 / lastStand=06 배수진 /
 *   bloodbath=09 피의 사투 / essenceHaste=10 정수 가속 / bloodFeud=11 혈전 /
 *   judgementDay=20 결전의 날 / bossSlayer=21 보스 슬레이어 /
 *   damageRecovery=19 피해 복구（结算期）/ accumulatedWealth=22 축적된 풍요（结算期）
 */
/** 战斗中可判定的 8 个（结算期的 2 个不进战斗求值） */
export const BATTLE_CONDITIONS: ConditionId[] = [
    'openingStrike', 'finisher', 'lastStand', 'bloodbath',
    'essenceHaste', 'bloodFeud', 'judgementDay', 'bossSlayer',
];

/** UI 显示用英文短名（像素字体只支持拉丁） */
export const CONDITION_LABELS: Record<ConditionId, string> = {
    openingStrike: 'FIRST HIT',
    finisher: 'LAST ENEMY',
    lastStand: 'HP < 50%',
    bloodbath: 'LOST HP',
    essenceHaste: 'PER ESSENCE',
    bloodFeud: 'PER FALLEN ALLY',
    judgementDay: 'JUDGEMENT WAVE',
    bossSlayer: 'BOSS WAVE',
    damageRecovery: 'ON WAVE LOSS',
    accumulatedWealth: 'ESSENCE 10+',
};

/** 每次命中时的上下文；静态部分由 BattleManager 传入，动态部分由模拟器维护 */
export interface ConditionContext {
    wave: number;
    stage: number;
    difficulty: number;
    jungsu: number;
    isBossWave: boolean;
    isJudgementWave: boolean;
    /** 本场累计命中次数；attack() 内 turns 已自增，1 表示首击 */
    totalHits: number;
    /** 当前存活敌军数 */
    enemyAlive: number;
    /** 本场已阵亡友军数 */
    allyDeaths: number;
    /** 攻击者当前生命比例 0..1 */
    attackerHpFrac: number;
    /** 只有友军享受词条加成 */
    attackerSide: string;
}

export interface ConditionResult {
    /** 加法类伤害加成，直接乘 (1 + damageBonus) */
    damageBonus: number;
    /** 攻速倍率加成，直接乘进攻击 CD 递减速率 */
    aspdBonus: number;
}

export function neutralConditionContext(): ConditionContext {
    return {
        wave: 1, stage: 1, difficulty: 1, jungsu: 0,
        isBossWave: false, isJudgementWave: false,
        totalHits: 0, enemyAlive: 0, allyDeaths: 0,
        attackerHpFrac: 1, attackerSide: 'ally',
    };
}

/** 判定当前这次命中/这次攻击的条件加成。纯函数，同输入同输出。 */
export function evaluateConditions(
    effects: ConditionEffect[],
    ctx: ConditionContext,
): ConditionResult {
    const out: ConditionResult = { damageBonus: 0, aspdBonus: 0 };
    const list: ConditionEffect[] = Array.isArray(effects) ? effects : [];
    if (list.length === 0 || ctx.attackerSide !== 'ally') return out;

    for (let i = 0; i < list.length; i++) {
        const e = list[i];
        if (!e || !isFinite(e.value)) continue;
        const v = e.value;
        switch (e.id) {
            case 'openingStrike':
                if (ctx.totalHits === 1) out.damageBonus += v;
                break;
            case 'finisher':
                if (ctx.enemyAlive <= 1) out.damageBonus += v;
                break;
            case 'lastStand':
                if (ctx.attackerHpFrac < 0.5) out.damageBonus += v;
                break;
            case 'bloodbath':
                out.damageBonus += v * Math.max(0, Math.min(1, 1 - ctx.attackerHpFrac));
                break;
            case 'essenceHaste':
                out.aspdBonus += v * Math.max(0, ctx.jungsu);
                break;
            case 'bloodFeud':
                out.damageBonus += v * Math.max(0, ctx.allyDeaths);
                break;
            case 'judgementDay':
                if (ctx.isJudgementWave) out.damageBonus += v;
                break;
            case 'bossSlayer':
                if (ctx.isBossWave) out.damageBonus += v;
                break;
            default:
                // 结算期条件不在战斗内生效
                break;
        }
    }
    // 防御性 clamp，避免极端叠加把战斗数值打爆
    out.damageBonus = Math.max(-0.9, Math.min(10, out.damageBonus));
    out.aspdBonus = Math.max(-0.9, Math.min(10, out.aspdBonus));
    return out;
}
