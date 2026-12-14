/**
 * 实时战斗 / 效果系统的共享类型契约。
 *
 * 【职责】只放类型与中性值工厂，不 import 任何项目模块，也不 import 'cc'。
 * 目的：让 BattleSimulator（模拟）、WaveFactory（编排）、EffectSystem（加成聚合）
 * 三个模块在并行开发时共享同一份结构定义，避免接口漂移。
 *
 * 字段语义对齐原版 battlefield.lua 的 bf:_updateBig 60Hz 实时循环：
 *   - 单位有位置 / 攻击距离 / 攻击周期 / 移动速度 / 当前动画。
 *   - 友军从左向右推进，敌军从右向左；敌人突破到最左侧会打基地。
 */

export type Side = 'ally' | 'enemy';
export type AnimKind = 'idle' | 'walk' | 'attack' | 'dead';

/** 条件触发词条 id（判定语义见 BattleConditions.ts 的 CONDITION_LABELS） */
export type ConditionId =
    | 'openingStrike' | 'finisher' | 'lastStand' | 'bloodbath'
    | 'essenceHaste' | 'bloodFeud' | 'judgementDay' | 'bossSlayer'
    | 'damageRecovery' | 'accumulatedWealth';

/** 一条已选中的条件效果；value 来自词条 variant（"+6%" -> 0.06） */
export interface ConditionEffect {
    id: ConditionId;
    value: number;
}
export type BattlePhase = 'approach' | 'fighting' | 'over';

/** 一个待上场单位（由 WaveFactory 从 UnitData 预设/波次组合表生成） */
export interface SpawnUnit {
    side: Side;
    /** 友军为符号 W/A/S/M/H/D；敌军为 EnemyPreset.kind */
    kind: string;
    label?: string;
    hp: number;
    dmg: number;
    /** 攻击周期（秒） */
    atkPeriod: number;
    /** 攻击距离（战场像素，宽 380） */
    distance: number;
    /** 移动速度（像素/秒） */
    speed: number;
    /** warrior / archer / spear / charger / boss */
    role: string;
    isBoss?: boolean;
    /** 原版部分敌人不攻击、直穿友军冲基地 */
    passThrough?: boolean;
    grade?: string;
    rank?: number;
    imprints?: string[];
    /** 子类 id / 名称（用于日志与后续技能扩展） */
    subclass?: string;
    /** 技能定义（SkillData.SkillDef[]；此处用 any 避免 BattleTypes 依赖数据层） */
    skills?: any[];
    /** 单位身上的随机词条（id + variant.value，战斗内用于 ATK 动态乘区） */
    randomOptions?: any[];
    /** 训练书 37（방패술 교본）：首次交战后的减伤与持续时间 */
    engageDR?: number;
    engageDRDur?: number;
    /** 训练书 38（연사 교본）：每 N 次普攻追加 x% 伤害 */
    volleyEvery?: number;
    volleyBonus?: number;
    /** 印记聚合参数（ImprintRuntime.aggregateImprints 输出） */
    imp?: any;
    /** 玩家指定站位（战斗世界坐标；缺省用 spawnPosition 默认阵型） */
    spawnX?: number;
    spawnY?: number;
}

export interface CombatUnitState {
    id: number;
    side: Side;
    kind: string;
    x: number;
    y: number;
    hp: number;
    maxHp: number;
    alive: boolean;
    anim: AnimKind;
    /** 当前动画已播放秒数，视图层据此切序列帧 */
    animT: number;
    targetId: number;
    /** 距离下次攻击的剩余秒数 */
    atkCd: number;
}

export interface BattleEvent {
    t: number;
    type: 'hit' | 'death' | 'spawn' | 'end' | 'skill' | 'heal' | 'baseHit' | 'projectile';
    sourceId?: number;
    targetId?: number;
    value?: number;
    text?: string;
}

/** 飞行中的投射物快照（远程攻击先发射、飞行 xx px/s 后结算，battlefield.lua arrow/bolt） */
export interface ProjectileState {
    id: number;
    side: Side;
    x: number;
    y: number;
    /** 0 = 普通箭矢；1 = Boss/技能弹 */
    kind: number;
}

/** 一帧战斗快照（按 frameStride 从 60Hz tick 抽样，供视图层播放） */
export interface BattleFrame {
    t: number;
    phase: BattlePhase;
    units: CombatUnitState[];
    /** 本帧内发生的事件（飘字 / 死亡 / 攻击音等由视图层消费） */
    events: BattleEvent[];
    allyAlive: number;
    enemyAlive: number;
    baseHp: number;
    /** 本帧在空中的投射物（视图层画箭矢 / 弹道） */
    projectiles?: ProjectileState[];
}

export interface SimResult {
    win: boolean;
    frames: BattleFrame[];
    durationSec: number;
    allyDeaths: number;
    enemyDeaths: number;
    casualties: number;
    turns: number;
    armyPower: number;
    enemyPower: number;
    reward: number;
    allyHpLeft: number;
    enemyHpLeft: number;
    /** 战斗结束时基地剩余 HP（敌人突破会扣，由 Manager 回写 gameManager.baseHP） */
    baseHpLeft: number;
    /** 结束原因，便于 UI 与测试诊断 */
    reason: 'enemies_cleared' | 'army_wiped' | 'base_destroyed' | 'timeout';
}

/** 战斗乘区：由 EffectSystem 聚合道具 / 核心 / 升级 / 印记 / 词条得出 */
export interface BattleMods {
    allyHpMul: number;
    allyDmgMul: number;
    allyAspdMul: number;
    enemyHpMul: number;
    enemyDmgMul: number;
    critChance: number;
    critMult: number;
    lifesteal: number;
    /** 穿透：可同时命中的额外目标数 */
    pierce: number;
    damageReduction: number;
    basicAttackDamageBonus: number;
    bonusDamage: number;
    healPct: number;
    bindTargets: number;
    bindDuration: number;
    reviveChance: number;
    maxHpBonus: number;
    atkBonus: number;
    aspdBonus: number;
    damageTakenBonus: number;
    /** 按目标当前生命百分比追加伤害 */
    currentHpDamage: number;
    survivalDuration: number;
    // ---- 商店道具（ITEM_DEFS）派生 ----
    /** Hunter's Mark：敌方受到伤害加成（≠ damageTakenBonus，后者是友军受伤） */
    enemyDamageTaken: number;
    /** Battle Cry：友军 >= N 时全队 ATK 加成 */
    battleCryAtk: number;
    battleCryMinAllies: number;
    /** Solitary Oath：友军 <= N 时全队 ATK 加成 / 减伤 */
    solitaryAtk: number;
    solitaryDR: number;
    solitaryMaxAllies: number;
    /** Frontline Armor：最前排友军减伤 */
    frontlineDR: number;
    /** Dust Cloak：远程友军受远程敌人伤害减免 */
    rangedDR: number;
    /** Cursed Mushroom：敌人数 >= N 时开场对全体敌人造成当前 HP x% 伤害 */
    mushroomPct: number;
    mushroomMinEnemies: number;
    /** First Aid：每战一次，为 HP 低于 30% 的友军回复最大 HP x% */
    firstAidPct: number;
    /** Broken Shield：首次被攻击的友军获得 3 秒减伤 */
    brokenShieldDR: number;
}

/** 中性乘区：乘法项 1、加法项 0，保证「无任何加成」时战斗数值不变 */
export function neutralBattleMods(): BattleMods {
    return {
        allyHpMul: 1,
        allyDmgMul: 1,
        allyAspdMul: 1,
        enemyHpMul: 1,
        enemyDmgMul: 1,
        critChance: 0,
        critMult: 1.5,
        lifesteal: 0,
        pierce: 0,
        damageReduction: 0,
        basicAttackDamageBonus: 0,
        bonusDamage: 0,
        healPct: 0,
        bindTargets: 0,
        bindDuration: 0,
        reviveChance: 0,
        maxHpBonus: 0,
        atkBonus: 0,
        aspdBonus: 0,
        damageTakenBonus: 0,
        currentHpDamage: 0,
        survivalDuration: 0,
        enemyDamageTaken: 0,
        battleCryAtk: 0,
        battleCryMinAllies: 5,
        solitaryAtk: 0,
        solitaryDR: 0,
        solitaryMaxAllies: 3,
        frontlineDR: 0,
        rangedDR: 0,
        mushroomPct: 0,
        mushroomMinEnemies: 6,
        firstAidPct: 0,
        brokenShieldDR: 0,
    };
}

/** 波次静态上下文，供条件触发词条判定（审判波 / Boss 波 / 精气数） */
export interface SimContext {
    wave: number;
    stage: number;
    difficulty: number;
    jungsu: number;
    isBossWave: boolean;
    isJudgementWave: boolean;
    /** 审判波 / Boss 波：任何敌人突破 = 立即失败（battlefield.lua suddenDeathWave） */
    isSuddenDeath?: boolean;
}

export interface SimOptions {
    mods?: BattleMods;
    /** 已选中的条件触发词条（战斗内逐次命中判定） */
    conditions?: ConditionEffect[];
    /** 波次静态上下文 */
    context?: SimContext;
    /** 单场战斗最长模拟秒数，默认 60，防止卡死 */
    maxSec?: number;
    /** 默认 60Hz，对齐原版 bf:_updateBig */
    tickHz?: number;
    /** 每 N tick 存一帧，默认 2（30fps 快照） */
    frameStride?: number;
    rng?: () => number;
    baseHp?: number;
}
