/**
 * 技能数据表 —— 忠实移植自 SlotBound（LÖVE 原型）src/data/skill.lua（完整 1441 行）。
 *
 * 对应关系（原版行号）：
 *   - L4-73      M.definitions 初始两项（guard_stance / counter_stance）
 *   - L75-1310   M.definitions 逐项追加（共 48 个技能定义）
 *   - L1312-1371 M.byOwner（按 owner / ownerKey 映射到技能 id 数组）
 *   - L1373      M.byOwner['하이 엘프 기병'] = { 'assault_barrier' }（文件末尾追加项）
 *   - L1375-1399 collectSkillIds
 *   - L1401-1403 M.get
 *   - L1405-1411 M.getSkillsForUnit
 *   - L1413-1439 M.applyToUnit
 *
 * 纯数据 + 纯函数：不 import 'cc'，不 import 任何其它项目模块，自包含。
 * 所有字符串、数值、布尔均与 Lua 原文逐字/逐值一致；不做任何简化或臆造。
 * name / nameEn / description 保留原版韩文与英文原文。
 */

/** 技能版块（对应 Lua effects 表；仅部分技能带有） */
export interface SkillEffects {
    invulnerable?: boolean;
    reflect?: boolean;
    [key: string]: boolean | undefined;
}

/**
 * 技能运行时参数（对应 Lua runtime 表）。
 * kind / minRank / cooldown 在所有 runtime 中均存在；
 * 其余字段按技能差异出现，全部声明为可选，字段名与 Lua 完全一致。
 */
export interface SkillRuntime {
    kind: string;
    minRank: number;
    cooldown: number;
    duration?: number;
    preDuration?: number;
    requireNearbyEnemy?: boolean;
    triggerRangePadding?: number;
    invulnerableWhilePrecast?: boolean;
    invulnerableWhileActive?: boolean;
    suppressAttackWhileActive?: boolean;
    activeAnim?: string;
    showBarInBattle?: boolean;
    alwaysShowBarInBattle?: boolean;
    hpBarLiftBars?: number;
    reflectFrac?: number;
    dmgMul?: number;
    maxTargets?: number;
    moveSlowFrac?: number;
    damageTakenFrac?: number;
    hitDmgMul?: number;
    hitDmgMulBleeding?: number;
    bleedDmgMulPerTick?: number;
    bleedDur?: number;
    bleedTickInterval?: number;
    hpCostFrac?: number;
    bonusDmgMul?: number;
    bindDur?: number;
    summonSym?: string;
    summonSkin?: string;
    summonHpFrac?: number;
    summonAtkFrac?: number;
    healFrac?: number;
    healAmount?: number;
    summonFrame?: number;
    tauntRadius?: number;
    range?: number;
    interval?: number;
    atkBuffFrac?: number;
    atkDebuffFrac?: number;
    hitCount?: number;
    hitInterval?: number;
    preAnim?: string;
    aspdSlowFrac?: number;
    damageReduction?: number;
    allyRange?: number;
    healFracOfMaxHp?: number;
    radius?: number;
    splashDmgMul?: number;
    transferDmgMul?: number;
    transferTargets?: number;
    stunDur?: number;
    aspdBonus?: number;
    blockDuration?: number;
}

/** 单个技能定义（对应 Lua M.definitions[id]） */
export interface SkillDef {
    id: string;
    owner: string;
    /** arcane_core 在原版中未提供 ownerKey */
    ownerKey?: string;
    name: string;
    nameEn: string;
    target: string;
    activationType: string;
    category: string;
    cooldown: number;
    /** 部分技能无 duration 字段（如 blade_wave / emperors_roar） */
    duration?: number;
    description: string;
    icon: string;
    /** 仅 guard_stance / counter_stance / arcane_core 显式提供 */
    effects?: SkillEffects;
    runtime: SkillRuntime;
}

/** applyToUnit 的输入：仅描述按 owner 查表所需字段，其余字段原样透传保存 */
export interface SkillOwnerUnit {
    subclass?: string;
    subclassKey?: string;
    subclassName?: string;
    name?: string;
    id?: string;
}

/** applyToUnit 写入后的单位字段（无技能时全部为 undefined，等价 Lua 的 nil） */
export interface SkillAppliedUnit extends SkillOwnerUnit {
    skillDefs?: SkillDef[];
    primarySkillDef?: SkillDef;
    skillName?: string;
    skillDesc?: string;
    skillIcon?: string;
    showSkillBarInBattle?: boolean;
    alwaysShowBarInBattle?: boolean;
    hpBarLiftBars?: number;
}

/** skill.lua L4-1310：48 个技能定义，按原版顺序 */
export const SKILL_DEFINITIONS: Record<string, SkillDef> = {
    // L5-37
    guard_stance: {
        id: 'guard_stance',
        owner: '병사',
        ownerKey: 'MiniSwordMan02',
        name: '방어 태세',
        nameEn: 'Guard Stance',
        target: 'self',
        activationType: 'active',
        category: 'defense',
        cooldown: 4.0,
        duration: 1.0,
        description: '방패를 들어 1초 동안 모든 피해를 막습니다.',
        icon: 'src/sprites/icons/skills/01GuardStance.png',
        effects: {
            invulnerable: true,
        },
        runtime: {
            kind: 'ShieldWall',
            minRank: 2,
            cooldown: 4.0,
            duration: 1.0,
            preDuration: 0.0,
            requireNearbyEnemy: true,
            triggerRangePadding: 6,
            invulnerableWhilePrecast: false,
            invulnerableWhileActive: true,
            suppressAttackWhileActive: true,
            activeAnim: 'shield',
            showBarInBattle: true,
            alwaysShowBarInBattle: true,
            hpBarLiftBars: 1,
        },
    },
    // L38-72
    counter_stance: {
        id: 'counter_stance',
        owner: '기사',
        ownerKey: 'MiniSwordMan03',
        name: '반격 태세',
        nameEn: 'Counter Stance',
        target: 'self',
        activationType: 'active',
        category: 'defense_counter',
        cooldown: 4.0,
        duration: 1.5,
        description: '방패를 들어 1.5초 동안 모든 피해를 막고, 공격한 적에게 피해를 반사합니다.',
        icon: 'src/sprites/icons/skills/02CounterStance.png',
        effects: {
            invulnerable: true,
            reflect: true,
        },
        runtime: {
            kind: 'CounterStance',
            minRank: 3,
            cooldown: 4.0,
            duration: 1.5,
            preDuration: 0.0,
            requireNearbyEnemy: true,
            triggerRangePadding: 6,
            invulnerableWhilePrecast: false,
            invulnerableWhileActive: true,
            suppressAttackWhileActive: true,
            activeAnim: 'shield',
            showBarInBattle: true,
            alwaysShowBarInBattle: true,
            hpBarLiftBars: 1,
            reflectFrac: 1.0,
        },
    },
    // L75-97
    blade_wave: {
        id: 'blade_wave',
        owner: '해적',
        ownerKey: '해적',
        name: '칼날 파동',
        nameEn: 'Blade Wave',
        target: 'enemy',
        activationType: 'active',
        category: 'attack',
        cooldown: 4.0,
        description: '전방으로 공격력의 100%의 칼날 파동을 날려 최대 2명의 적에게 피해를 입힙니다.',
        icon: 'src/sprites/icons/skills/03BladeWave.png',
        runtime: {
            kind: 'BladeWave',
            minRank: 2,
            cooldown: 4.0,
            dmgMul: 1.00,
            maxTargets: 2,
            showBarInBattle: true,
            alwaysShowBarInBattle: true,
            hpBarLiftBars: 1,
        },
    },
    // L99-121
    storm_blade: {
        id: 'storm_blade',
        owner: '해적왕',
        ownerKey: '해적왕',
        name: '폭풍의 칼날',
        nameEn: 'Storm Blade',
        target: 'enemy',
        activationType: 'active',
        category: 'attack',
        cooldown: 4.0,
        description: '전방으로 공격력의 130%의 폭풍의 칼날을 날려 최대 3명의 적에게 피해를 입힙니다.',
        icon: 'src/sprites/icons/skills/04StormBlade.png',
        runtime: {
            kind: 'StormBlade',
            minRank: 3,
            cooldown: 4.0,
            dmgMul: 1.30,
            maxTargets: 3,
            showBarInBattle: true,
            alwaysShowBarInBattle: true,
            hpBarLiftBars: 1,
        },
    },
    // L123-145
    twin_bolt: {
        id: 'twin_bolt',
        owner: '석궁수',
        ownerKey: 'MiniArcherMan02',
        name: '멀티샷',
        nameEn: 'Multishot',
        target: 'enemy',
        activationType: 'active',
        category: 'attack',
        cooldown: 4.0,
        description: '2개의 화살을 발사해 최대 2명의 적에게 각각 공격력의 80% 피해를 입힙니다.',
        icon: 'src/sprites/icons/skills/05Multishot.png',
        runtime: {
            kind: 'TwinBolt',
            minRank: 2,
            cooldown: 4.0,
            dmgMul: 0.80,
            maxTargets: 2,
            showBarInBattle: true,
            alwaysShowBarInBattle: true,
            hpBarLiftBars: 1,
        },
    },
    // L147-169
    triple_shot: {
        id: 'triple_shot',
        owner: '장궁병',
        ownerKey: 'MiniArcherMan03',
        name: '트리플샷',
        nameEn: 'TripleShot',
        target: 'enemy',
        activationType: 'active',
        category: 'attack',
        cooldown: 4.0,
        description: '3개의 화살을 발사해 최대 3명의 적에게 각각 공격력의 100% 피해를 입힙니다.',
        icon: 'src/sprites/icons/skills/06TripleShot.png',
        runtime: {
            kind: 'TripleShot',
            minRank: 3,
            cooldown: 4.0,
            dmgMul: 1.00,
            maxTargets: 3,
            showBarInBattle: true,
            alwaysShowBarInBattle: true,
            hpBarLiftBars: 1,
        },
    },
    // L171-196
    shackle_arrow: {
        id: 'shackle_arrow',
        owner: '엘프 궁수',
        ownerKey: '엘프 궁수',
        name: '족쇄 화살',
        nameEn: 'Shackle Arrow',
        target: 'enemy',
        activationType: 'active',
        category: 'attack_disrupt',
        cooldown: 4.0,
        duration: 3.0,
        description: '화살을 발사해 {atk.png} 120% 피해를 입히고, 대상에게 {spd.png} -35%를 부여합니다.',
        icon: 'src/sprites/icons/skills/27ShackleArrow.png',
        runtime: {
            kind: 'ShackleArrow',
            minRank: 2,
            cooldown: 4.0,
            duration: 3.0,
            dmgMul: 1.20,
            moveSlowFrac: 0.35,
            maxTargets: 1,
            showBarInBattle: true,
            alwaysShowBarInBattle: true,
            hpBarLiftBars: 1,
        },
    },
    // L198-220
    piercing_bullet: {
        id: 'piercing_bullet',
        owner: '레인저',
        ownerKey: '레인저',
        name: '관통탄',
        nameEn: 'Piercing Bullet',
        target: 'enemy',
        activationType: 'active',
        category: 'attack',
        cooldown: 4.0,
        description: '관통탄을 발사해 최대 2명에게 각각 {atk.png} 120% 피해를 입힙니다.',
        icon: 'src/sprites/icons/skills/28PiercingBullet.png',
        runtime: {
            kind: 'PiercingBullet',
            minRank: 2,
            cooldown: 4.0,
            dmgMul: 1.20,
            maxTargets: 2,
            showBarInBattle: true,
            alwaysShowBarInBattle: true,
            hpBarLiftBars: 1,
        },
    },
    // L222-247
    gale_bow: {
        id: 'gale_bow',
        owner: '하이 엘프',
        ownerKey: '하이 엘프',
        name: '질풍궁',
        nameEn: 'Gale Bow',
        target: 'enemy',
        activationType: 'active',
        category: 'attack_disrupt',
        cooldown: 4.0,
        duration: 2.0,
        description: '빠르게 화살을 쏘아 최대 3명에게 각각 {atk.png} 85% 피해를 입히고, 대상에게 {spd.png} -25%를 부여합니다.',
        icon: 'src/sprites/icons/skills/29GaleBow.png',
        runtime: {
            kind: 'GaleBow',
            minRank: 3,
            cooldown: 4.0,
            duration: 2.0,
            dmgMul: 0.85,
            moveSlowFrac: 0.25,
            maxTargets: 3,
            showBarInBattle: true,
            alwaysShowBarInBattle: true,
            hpBarLiftBars: 1,
        },
    },
    // L249-274
    deadly_bullet: {
        id: 'deadly_bullet',
        owner: '데드아이',
        ownerKey: '데드아이',
        name: '치명탄',
        nameEn: 'Deadly Bullet',
        target: 'enemy',
        activationType: 'active',
        category: 'attack_debuff',
        cooldown: 5.0,
        duration: 3.0,
        description: '가장 체력이 높은 적을 조준해 {atk.png} 200% 피해를 입히고, 대상에게 받는 피해 +15%를 부여합니다.',
        icon: 'src/sprites/icons/skills/30DeadlyBullet.png',
        runtime: {
            kind: 'DeadlyBullet',
            minRank: 3,
            cooldown: 5.0,
            duration: 3.0,
            dmgMul: 2.00,
            damageTakenFrac: 0.15,
            maxTargets: 1,
            showBarInBattle: true,
            alwaysShowBarInBattle: true,
            hpBarLiftBars: 1,
        },
    },
    // L276-298
    precision_shot: {
        id: 'precision_shot',
        owner: '순찰자',
        ownerKey: '순찰자',
        name: '정밀 사격',
        nameEn: 'Precision Shot',
        target: 'enemy',
        activationType: 'active',
        category: 'attack',
        cooldown: 4.0,
        description: '적의 약점을 노려 공격력의 180% 피해를 입힙니다.',
        icon: 'src/sprites/icons/skills/07PrecisionShot.png',
        runtime: {
            kind: 'PrecisionShot',
            minRank: 2,
            cooldown: 4.0,
            dmgMul: 1.80,
            maxTargets: 1,
            showBarInBattle: true,
            alwaysShowBarInBattle: true,
            hpBarLiftBars: 1,
        },
    },
    // L300-322
    down_strike: {
        id: 'down_strike',
        owner: '창위병',
        ownerKey: 'MiniSpearMan02',
        name: '내려치기',
        nameEn: 'Down Strike',
        target: 'enemy',
        activationType: 'active',
        category: 'attack',
        cooldown: 4.0,
        description: '적을 강하게 내려쳐 공격력의 140% 피해를 입힙니다.',
        icon: 'src/sprites/icons/skills/09DownStrike.png',
        runtime: {
            kind: 'DownStrike',
            minRank: 2,
            cooldown: 4.0,
            dmgMul: 1.40,
            maxTargets: 1,
            showBarInBattle: true,
            alwaysShowBarInBattle: true,
            hpBarLiftBars: 1,
        },
    },
    // L324-350
    bleeding_strike: {
        id: 'bleeding_strike',
        owner: '약탈자',
        ownerKey: '약탈자',
        name: '출혈 베기',
        nameEn: 'Bleeding Strike',
        target: 'enemy',
        activationType: 'active',
        category: 'attack_dot',
        cooldown: 4.0,
        duration: 3.0,
        description: '적을 베어 3초 동안 출혈을 일으켜 매초 공격력의 20% 피해를 입힙니다.',
        icon: 'src/sprites/icons/skills/11BleedingStrike.png',
        runtime: {
            kind: 'BleedingStrike',
            minRank: 2,
            cooldown: 4.0,
            hitDmgMul: 0.50,
            bleedDmgMulPerTick: 0.10,
            bleedDur: 3.0,
            bleedTickInterval: 0.5,
            maxTargets: 1,
            showBarInBattle: true,
            alwaysShowBarInBattle: true,
            hpBarLiftBars: 1,
        },
    },
    // L352-375
    blood_price: {
        id: 'blood_price',
        owner: '도끼 기병',
        ownerKey: '도끼 기병',
        name: '피의 대가',
        nameEn: 'Blood Price',
        target: 'enemy',
        activationType: 'active',
        category: 'attack',
        cooldown: 4.0,
        description: '체력을 10% 소모하여 최대 2명의 적에게 공격력의 200% 피해를 입힙니다.',
        icon: 'src/sprites/icons/skills/13BloodPrice.png',
        runtime: {
            kind: 'BloodPrice',
            minRank: 2,
            cooldown: 4.0,
            hpCostFrac: 0.10,
            dmgMul: 2.00,
            maxTargets: 2,
            showBarInBattle: true,
            alwaysShowBarInBattle: true,
            hpBarLiftBars: 1,
        },
    },
    // L377-401
    blood_rampage: {
        id: 'blood_rampage',
        owner: '무법 기병',
        ownerKey: '무법 기병',
        name: '피의 폭주',
        nameEn: 'Blood Rampage',
        target: 'enemy',
        activationType: 'active',
        category: 'attack',
        cooldown: 4.0,
        description: '체력을 15% 소모하여 전방의 최대 3명의 적에게 각각 공격력의 220% 피해를 입힙니다.',
        icon: 'src/sprites/icons/skills/15BloodRampage.png',
        runtime: {
            // 原版注释：Reuse BloodPrice runtime: HP cost + multi-target front strike
            kind: 'BloodPrice',
            minRank: 2,
            cooldown: 4.0,
            hpCostFrac: 0.15,
            dmgMul: 2.20,
            maxTargets: 3,
            showBarInBattle: true,
            alwaysShowBarInBattle: true,
            hpBarLiftBars: 1,
        },
    },
    // L403-425
    impact_strike: {
        id: 'impact_strike',
        owner: '근위병',
        ownerKey: 'MiniSpearMan03',
        name: '충격 타격',
        nameEn: 'Impact Strike',
        target: 'enemy',
        activationType: 'active',
        category: 'attack',
        cooldown: 4.0,
        description: '적을 강하게 내려쳐 공격력의 170% 피해를 입히고, 대상에게 넉백을 가합니다.',
        icon: 'src/sprites/icons/skills/10ImpactStrike.png',
        runtime: {
            kind: 'ImpactStrike',
            minRank: 3,
            cooldown: 4.0,
            dmgMul: 1.70,
            maxTargets: 1,
            showBarInBattle: true,
            alwaysShowBarInBattle: true,
            hpBarLiftBars: 1,
        },
    },
    // L427-454
    savage_slash: {
        id: 'savage_slash',
        owner: '무법자',
        ownerKey: '무법자',
        name: '잔혹 베기',
        nameEn: 'Savage Slash',
        target: 'enemy',
        activationType: 'active',
        category: 'attack_dot',
        cooldown: 4.0,
        duration: 3.0,
        description: '적을 베어 공격력의 130% 피해를 입히고, 더 강한 출혈을 일으켜 매초 공격력의 30% 피해를 입힙니다. 이미 출혈 상태인 적에게는 공격력의 170% 피해를 입힙니다.',
        icon: 'src/sprites/icons/skills/12SavageSlash.png',
        runtime: {
            kind: 'SavageSlash',
            minRank: 3,
            cooldown: 4.0,
            hitDmgMul: 1.30,
            hitDmgMulBleeding: 1.70,
            bleedDmgMulPerTick: 0.15,
            bleedDur: 3.0,
            bleedTickInterval: 0.5,
            maxTargets: 1,
            showBarInBattle: true,
            alwaysShowBarInBattle: true,
            hpBarLiftBars: 1,
        },
    },
    // L456-479
    ground_slam: {
        id: 'ground_slam',
        owner: '돌격병',
        ownerKey: '돌격병',
        name: '지면 강타',
        nameEn: 'Ground Slam',
        target: 'enemy',
        activationType: 'active',
        category: 'attack',
        cooldown: 4.0,
        duration: 0.0,
        description: '지면을 강타해 전방에 충격파를 날려, 최대 2명의 적에게 60%의 피해를 2회 입힙니다.',
        icon: 'src/sprites/icons/skills/13GroundSlam.png',
        runtime: {
            kind: 'GroundSlam',
            minRank: 2,
            cooldown: 4.0,
            dmgMul: 0.60,
            maxTargets: 2,
            showBarInBattle: true,
            alwaysShowBarInBattle: true,
            hpBarLiftBars: 1,
        },
    },
    // L481-505
    crushing_slam: {
        id: 'crushing_slam',
        owner: '중기병',
        ownerKey: '중기병',
        name: '강습 강타',
        nameEn: 'Crushing Slam',
        target: 'enemy',
        activationType: 'active',
        category: 'attack',
        cooldown: 4.0,
        duration: 0.0,
        description: '지면을 강타해 전방에 충격파를 날려, 최대 2명의 적에게 70%의 피해를 2회 입히고, 충격파에 맞은 적은 0.5초간 기절합니다.',
        icon: 'src/sprites/icons/skills/14CrushingSlam.png',
        runtime: {
            kind: 'CrushingSlam',
            minRank: 2,
            cooldown: 4.0,
            dmgMul: 0.70,
            maxTargets: 2,
            stunDur: 0.5,
            showBarInBattle: true,
            alwaysShowBarInBattle: true,
            hpBarLiftBars: 1,
        },
    },
    // L507-530
    headshot: {
        id: 'headshot',
        owner: '명사수',
        ownerKey: '명사수',
        name: '헤드샷',
        nameEn: 'Headshot',
        target: 'enemy',
        activationType: 'active',
        category: 'attack',
        cooldown: 4.0,
        description: '적의 약점을 조준해 공격력의 200% 피해를 입히고, 체력이 50% 이하인 적에게 추가 피해를 입힙니다.',
        icon: 'src/sprites/icons/skills/08Headshot.png',
        runtime: {
            kind: 'Headshot',
            minRank: 2,
            cooldown: 4.0,
            dmgMul: 2.00,
            bonusDmgMul: 0.50,
            maxTargets: 1,
            showBarInBattle: true,
            alwaysShowBarInBattle: true,
            hpBarLiftBars: 1,
        },
    },
    // L532-555
    arcane_orb: {
        id: 'arcane_orb',
        owner: '주술사',
        ownerKey: '주술사',
        name: '마력 구체',
        nameEn: 'Arcane Orb',
        target: 'enemy',
        activationType: 'active',
        category: 'attack',
        cooldown: 4.0,
        duration: 0.0,
        description: '마력 구체를 발사하여 주변 적들에게 공격력의 110% 광역 피해를 입힙니다.',
        icon: 'src/sprites/icons/skills/15ArcaneOrb.png',
        runtime: {
            kind: 'ArcaneOrb',
            minRank: 2,
            cooldown: 4.0,
            dmgMul: 1.10,
            maxTargets: 3,
            showBarInBattle: true,
            alwaysShowBarInBattle: true,
            hpBarLiftBars: 1,
        },
    },
    // L557-582
    binding_bolt: {
        id: 'binding_bolt',
        owner: '엘프 법사',
        ownerKey: '엘프법사',
        name: '구속 마탄',
        nameEn: 'Binding Bolt',
        target: 'enemy',
        activationType: 'active',
        category: 'attack_bind',
        cooldown: 4.0,
        duration: 1.0,
        description: '마탄을 발사해 {atk.png} 125% 피해를 입히고, 1초 동안 구속 시킵니다.',
        icon: 'src/sprites/icons/skills/39BindingBolt.png',
        runtime: {
            kind: 'BindingBolt',
            minRank: 2,
            cooldown: 4.0,
            duration: 1.0,
            dmgMul: 1.25,
            bindDur: 1.0,
            maxTargets: 1,
            showBarInBattle: true,
            alwaysShowBarInBattle: true,
            hpBarLiftBars: 1,
        },
    },
    // L584-614
    savage_tusk: {
        id: 'savage_tusk',
        owner: '야생 법사',
        ownerKey: '야생법사',
        name: '거친 엄니',
        nameEn: 'Savage Tusk',
        target: 'summon',
        activationType: 'active',
        category: 'summon',
        cooldown: 8.0,
        duration: 0.0,
        description: '멧돼지 1마리를 부릅니다. 멧돼지는 죽기 전까지 함께 싸우며, 이미 멧돼지가 있으면 체력을 회복시킵니다.',
        icon: 'src/sprites/icons/skills/40SavageTusk.png',
        runtime: {
            kind: 'SavageTusk',
            minRank: 2,
            cooldown: 8.0,
            summonSym: '멧돼지 (Boar.png)',
            summonSkin: 'Boar',
            summonHpFrac: 0.75,
            summonAtkFrac: 0.80,
            healFrac: 1.0,
            healAmount: 35,
            activeAnim: 'attack',
            summonFrame: 8,
            duration: 1.05,
            showBarInBattle: true,
            alwaysShowBarInBattle: true,
            hpBarLiftBars: 1,
        },
    },
    // L616-646
    mountain_roar: {
        id: 'mountain_roar',
        owner: '원시 법사',
        ownerKey: '원시법사',
        name: '산짐승의 포효',
        nameEn: 'Mountain Roar',
        target: 'summon',
        activationType: 'active',
        category: 'summon_disrupt',
        cooldown: 10.0,
        duration: 0.0,
        description: '곰 1마리를 부릅니다. 곰은 등장 시 주변 적의 공격을 끌어당기며, 이미 곰이 있으면 체력을 회복시킵니다.',
        icon: 'src/sprites/icons/skills/42MountainRoar.png',
        runtime: {
            kind: 'MountainRoar',
            minRank: 3,
            cooldown: 10.0,
            summonSym: '곰 (Bear)',
            summonSkin: 'Bear',
            summonHpFrac: 1.10,
            summonAtkFrac: 0.90,
            healAmount: 50,
            tauntRadius: 150,
            activeAnim: 'attack',
            summonFrame: 8,
            duration: 1.05,
            showBarInBattle: true,
            alwaysShowBarInBattle: true,
            hpBarLiftBars: 1,
        },
    },
    // L648-673
    binding_circle: {
        id: 'binding_circle',
        owner: '엘프 현자',
        ownerKey: '엘프 현자',
        name: '구속 결계',
        nameEn: 'Binding Circle',
        target: 'enemy',
        activationType: 'active',
        category: 'attack_bind',
        cooldown: 5.0,
        duration: 1.2,
        description: '결계를 펼쳐 최대 3명에게 각각 {atk.png} 90% 피해를 입히고, 1초 동안 구속 시킵니다.',
        icon: 'src/sprites/icons/skills/41BindingCircle.png',
        runtime: {
            kind: 'BindingCircle',
            minRank: 3,
            cooldown: 5.0,
            duration: 1.2,
            dmgMul: 0.90,
            bindDur: 1.0,
            maxTargets: 3,
            showBarInBattle: true,
            alwaysShowBarInBattle: true,
            hpBarLiftBars: 1,
        },
    },
    // L675-699
    arcane_core: {
        id: 'arcane_core',
        // 原版未提供 ownerKey
        owner: '대주술사',
        name: '마력핵',
        nameEn: 'Arcane Core',
        target: 'enemy',
        activationType: 'active',
        category: 'attack',
        cooldown: 4.0,
        duration: 2.0,
        description: '2초 동안 주변 적에게 지속적으로 공격력의 40% 피해를 입히는 마력핵을 생성합니다.',
        icon: 'src/sprites/icons/skills/16ArcaneCore.png',
        effects: {},
        runtime: {
            kind: 'ArcaneCore',
            minRank: 2,
            cooldown: 4.0,
            duration: 2.0,
            dmgMul: 0.40,
            maxTargets: 3,
            showBarInBattle: true,
            alwaysShowBarInBattle: true,
            hpBarLiftBars: 1,
        },
    },
    // L701-727
    healing_sanctuary: {
        id: 'healing_sanctuary',
        owner: '대사제',
        ownerKey: '대사제',
        name: '치유 성역',
        nameEn: 'Healing Sanctuary',
        target: 'ally',
        activationType: 'active',
        category: 'heal',
        cooldown: 4.0,
        duration: 3.0,
        description: '치유 성역을 생성해, 3초 동안 범위 내 체력이 가장 낮은 아군 3명의 체력을 7%씩 회복시킵니다.',
        icon: 'src/sprites/icons/skills/18HealingSanctuary.png',
        runtime: {
            kind: 'HealingSanctuary',
            minRank: 2,
            cooldown: 4.0,
            duration: 3.0,
            range: 120,
            healFrac: 0.07,
            interval: 0.5,
            maxTargets: 3,
            showBarInBattle: true,
            alwaysShowBarInBattle: true,
            hpBarLiftBars: 1,
        },
    },
    // L729-756
    battle_cry: {
        id: 'battle_cry',
        owner: '바이킹',
        ownerKey: '바이킹',
        name: '전투 함성',
        nameEn: 'Battle Cry',
        target: 'self_nearby_enemy',
        activationType: 'active',
        category: 'buff_debuff',
        cooldown: 5.0,
        duration: 3.0,
        description: '함성을 질러 3초 동안 자신의 {atk.png} +20%를 얻고, 주변 적 최대 3명에게 {atk.png} -15%를 부여합니다.',
        icon: 'src/sprites/icons/skills/32BattleCry.png',
        runtime: {
            kind: 'BattleCry',
            minRank: 2,
            cooldown: 5.0,
            duration: 3.0,
            atkBuffFrac: 0.20,
            atkDebuffFrac: 0.15,
            range: 140,
            maxTargets: 3,
            activeAnim: 'attack3',
            showBarInBattle: true,
            alwaysShowBarInBattle: true,
            hpBarLiftBars: 1,
        },
    },
    // L758-785
    berserk_axe: {
        id: 'berserk_axe',
        owner: '바바리안',
        ownerKey: '바바리안',
        name: '광전 도끼',
        nameEn: 'Berserk Axe',
        target: 'enemy',
        activationType: 'active',
        category: 'attack_buff',
        cooldown: 5.0,
        duration: 3.0,
        description: '도끼를 던져 {atk.png} 160% 피해를 입히고, 3초 동안 자신의 {atk.png} +25%를 얻습니다.',
        icon: 'src/sprites/icons/skills/34BerserkAxe.png',
        runtime: {
            kind: 'BerserkAxe',
            minRank: 3,
            cooldown: 5.0,
            duration: 3.0,
            dmgMul: 1.60,
            atkBuffFrac: 0.25,
            range: 180,
            maxTargets: 1,
            activeAnim: 'attack2',
            showBarInBattle: true,
            alwaysShowBarInBattle: true,
            hpBarLiftBars: 1,
        },
    },
    // L787-818
    blood_surge: {
        id: 'blood_surge',
        owner: '황제',
        ownerKey: '황제',
        name: '혈기 충전',
        nameEn: 'Blood Surge',
        target: 'enemy',
        activationType: 'active',
        category: 'attack',
        cooldown: 4.0,
        duration: 2.0,
        description: '와인으로 혈기를 올려, 2초간 가까운 적을 맹공하며 공격력의 80% 피해를 3회 입힙니다.',
        icon: 'src/sprites/icons/skills/19BloodSurge.png',
        runtime: {
            kind: 'BloodSurge',
            minRank: 2,
            cooldown: 4.0,
            duration: 2.0,
            preDuration: 0.6,
            dmgMul: 0.80,
            hitCount: 3,
            hitInterval: 0.42,
            maxTargets: 1,
            requireNearbyEnemy: true,
            triggerRangePadding: 6,
            preAnim: 'drink',
            activeAnim: 'attack',
            showBarInBattle: true,
            alwaysShowBarInBattle: true,
            hpBarLiftBars: 1,
        },
    },
    // L820-847
    emperors_roar: {
        id: 'emperors_roar',
        owner: '검황',
        ownerKey: '검황',
        name: '패왕의 포효',
        nameEn: "Emperor's Roar",
        target: 'enemy',
        activationType: 'active',
        category: 'attack',
        cooldown: 5.0,
        description: '포효하며 힘을 끌어올린 뒤, 적에게 공격력의 300% 피해를 입힙니다.',
        icon: 'src/sprites/icons/skills/20EmperorsRoar.png',
        runtime: {
            kind: 'EmperorsRoar',
            minRank: 3,
            cooldown: 5.0,
            preDuration: 1.2,
            dmgMul: 3.00,
            maxTargets: 1,
            requireNearbyEnemy: true,
            triggerRangePadding: 6,
            preAnim: 'attack2',
            activeAnim: 'attack',
            showBarInBattle: true,
            alwaysShowBarInBattle: true,
            hpBarLiftBars: 1,
        },
    },
    // L849-871
    piercing_thrust: {
        id: 'piercing_thrust',
        owner: '베테랑',
        ownerKey: '베테랑',
        name: '관통 찌르기',
        nameEn: 'Piercing Thrust',
        target: 'enemy',
        activationType: 'active',
        category: 'attack',
        cooldown: 4.0,
        description: '전방을 찔러 최대 2명의 적에게 공격력의 120% 관통 피해를 입힙니다.',
        icon: 'src/sprites/icons/skills/21PiercingThrust.png',
        runtime: {
            kind: 'PiercingThrust',
            minRank: 2,
            cooldown: 4.0,
            dmgMul: 1.20,
            maxTargets: 2,
            showBarInBattle: true,
            alwaysShowBarInBattle: true,
            hpBarLiftBars: 1,
        },
    },
    // L873-896
    earth_crush: {
        id: 'earth_crush',
        owner: '장군',
        ownerKey: '장군',
        name: '대지 격파',
        nameEn: 'Earth Crush',
        target: 'enemy',
        activationType: 'active',
        category: 'attack',
        cooldown: 4.0,
        duration: 0.0,
        description: '지면을 강타해 최대 2명의 적에게 각각 공격력의 160% 피해를 줍니다.',
        icon: 'src/sprites/icons/skills/22EarthCrush.png',
        runtime: {
            kind: 'EarthCrush',
            minRank: 2,
            cooldown: 4.0,
            dmgMul: 1.60,
            maxTargets: 2,
            showBarInBattle: true,
            alwaysShowBarInBattle: true,
            hpBarLiftBars: 1,
        },
    },
    // L898-923
    guard_thrust: {
        id: 'guard_thrust',
        owner: '엘프병사',
        ownerKey: '엘프병사',
        name: '견제 찌르기',
        nameEn: 'Guard Thrust',
        target: 'enemy',
        activationType: 'active',
        category: 'attack_debuff',
        cooldown: 4.0,
        duration: 2.0,
        description: '적을 찔러 {atk.png} 120% 피해를 입히고, 대상에게 {aspd.png} -15%를 부여합니다.',
        icon: 'src/sprites/icons/skills/23GuardThrust.png',
        runtime: {
            kind: 'GuardThrust',
            minRank: 2,
            cooldown: 4.0,
            duration: 2.0,
            dmgMul: 1.20,
            aspdSlowFrac: 0.15,
            maxTargets: 1,
            showBarInBattle: true,
            alwaysShowBarInBattle: true,
            hpBarLiftBars: 1,
        },
    },
    // L925-950
    heavy_kick: {
        id: 'heavy_kick',
        owner: '사수 병사',
        ownerKey: '사수 병사',
        name: '묵직한 발차기',
        nameEn: 'Heavy Kick',
        target: 'enemy',
        activationType: 'active',
        category: 'attack_disrupt',
        cooldown: 4.0,
        duration: 4.0,
        description: '적을 걷어차 {atk.png} 100% 피해를 입히고, 대상에게 {spd.png} -30%를 부여합니다.',
        icon: 'src/sprites/icons/skills/24HeavyKick.png',
        runtime: {
            kind: 'HeavyKick',
            minRank: 2,
            cooldown: 4.0,
            duration: 4.0,
            dmgMul: 1.00,
            moveSlowFrac: 0.30,
            maxTargets: 1,
            showBarInBattle: true,
            alwaysShowBarInBattle: true,
            hpBarLiftBars: 1,
        },
    },
    // L952-977
    beast_kick: {
        id: 'beast_kick',
        owner: '바그',
        ownerKey: '바그',
        name: '야수 발차기',
        nameEn: 'Beast Kick',
        target: 'enemy',
        activationType: 'active',
        category: 'attack_disrupt',
        cooldown: 4.0,
        duration: 3.0,
        description: '적 2명을 걷어차 각각 {atk.png} 110% 피해를 입히고, 상대에게 {spd.png} -40%를 부여합니다.',
        icon: 'src/sprites/icons/skills/26BeastKick.png',
        runtime: {
            kind: 'BeastKick',
            minRank: 3,
            cooldown: 4.0,
            duration: 3.0,
            dmgMul: 1.10,
            moveSlowFrac: 0.40,
            maxTargets: 2,
            showBarInBattle: true,
            alwaysShowBarInBattle: true,
            hpBarLiftBars: 1,
        },
    },
    // L979-1004
    guardblade: {
        id: 'guardblade',
        owner: '엘프기사',
        ownerKey: '엘프기사',
        name: '수호검',
        nameEn: 'Guardblade',
        target: 'enemy',
        activationType: 'active',
        category: 'attack_defense',
        cooldown: 4.0,
        duration: 2.0,
        description: '마법검으로 최대 2명에게 {atk.png} 100% 피해를 입히고, 2초 동안 받는 피해 -20%.',
        icon: 'src/sprites/icons/skills/25Guardblade.png',
        runtime: {
            kind: 'Guardblade',
            minRank: 3,
            cooldown: 4.0,
            duration: 2.0,
            dmgMul: 1.00,
            damageReduction: 0.20,
            maxTargets: 2,
            showBarInBattle: true,
            alwaysShowBarInBattle: true,
            hpBarLiftBars: 1,
        },
    },
    // L1006-1031
    assault_guard: {
        id: 'assault_guard',
        owner: '엘프 기병',
        ownerKey: '엘프 기병',
        name: '강습 방어',
        nameEn: 'Assault Guard',
        target: 'enemy',
        activationType: 'active',
        category: 'attack_defense',
        cooldown: 4.0,
        duration: 2.0,
        description: '적을 공격해 {atk.png} 130% 피해를 입히고, 2초 동안 받는 피해 -20%.',
        icon: 'src/sprites/icons/skills/35AssaultGuard.png',
        runtime: {
            kind: 'AssaultGuard',
            minRank: 2,
            cooldown: 4.0,
            duration: 2.0,
            dmgMul: 1.30,
            damageReduction: 0.20,
            maxTargets: 1,
            showBarInBattle: true,
            alwaysShowBarInBattle: true,
            hpBarLiftBars: 1,
        },
    },
    // L1033-1061
    assault_barrier: {
        id: 'assault_barrier',
        owner: '하이 엘프 기병',
        ownerKey: '하이 엘프 기병',
        name: '강습 방벽',
        nameEn: 'Assault Barrier',
        target: 'enemy_ally_self',
        activationType: 'active',
        category: 'attack_defense',
        cooldown: 5.0,
        duration: 2.5,
        description: '날개짓으로 최대 2명에게 각각 {atk.png} 100% 피해를 입히고, 자신과 체력이 가장 낮은 주변 아군 1명이 받는 피해 -20%.',
        icon: 'src/sprites/icons/skills/37AssaultBarrier.png',
        runtime: {
            kind: 'AssaultBarrier',
            minRank: 2,
            cooldown: 5.0,
            duration: 2.5,
            dmgMul: 1.00,
            damageReduction: 0.20,
            maxTargets: 2,
            range: 160,
            allyRange: 120,
            activeAnim: 'fly',
            showBarInBattle: true,
            alwaysShowBarInBattle: true,
            hpBarLiftBars: 1,
        },
    },
    // L1063-1088
    life_sap: {
        id: 'life_sap',
        owner: '엔트',
        ownerKey: '엔트',
        name: '생명의 수액',
        nameEn: 'Life Sap',
        target: 'enemy_self',
        activationType: 'active',
        category: 'attack_heal',
        cooldown: 5.0,
        duration: 0.0,
        description: '적을 후려쳐 {atk.png} 115% 피해를 입히고, 자신의 최대 체력 8%를 회복합니다.',
        icon: 'src/sprites/icons/skills/43LifeSap.png',
        runtime: {
            kind: 'LifeSap',
            minRank: 2,
            cooldown: 5.0,
            duration: 0.5,
            dmgMul: 1.15,
            healFracOfMaxHp: 0.08,
            maxTargets: 1,
            showBarInBattle: true,
            alwaysShowBarInBattle: true,
            hpBarLiftBars: 1,
        },
    },
    // L1090-1117
    root_drain: {
        id: 'root_drain',
        owner: '엔트로드',
        ownerKey: '엔트로드',
        name: '뿌리 흡수',
        nameEn: 'Root Drain',
        target: 'nearby_enemy_self',
        activationType: 'active',
        category: 'attack_heal',
        cooldown: 5.0,
        duration: 0.0,
        description: '뿌리로 주변 최대 3명에게 각각 {atk.png} 80% 피해를 입히고, 피해를 입힌 적 1명당 자신의 최대 체력 4%를 회복합니다.',
        icon: 'src/sprites/icons/skills/45RootDrain.png',
        runtime: {
            kind: 'RootDrain',
            minRank: 3,
            cooldown: 5.0,
            duration: 0.64,
            dmgMul: 0.80,
            healFracOfMaxHp: 0.04,
            maxTargets: 3,
            radius: 110,
            activeAnim: 'attack2',
            showBarInBattle: true,
            alwaysShowBarInBattle: true,
            hpBarLiftBars: 1,
        },
    },
    // L1119-1144
    volt_saw: {
        id: 'volt_saw',
        owner: '빅터',
        ownerKey: '빅터',
        name: '전류 톱날',
        nameEn: 'Volt Saw',
        target: 'enemy',
        activationType: 'active',
        category: 'attack_aoe',
        cooldown: 4.0,
        duration: 0.0,
        description: '전류가 흐르는 톱으로 적을 베어 {atk.png} 150% 피해를 입히고, 주변 최대 2명에게 각각 {atk.png} 80% 피해를 입힙니다.',
        icon: 'src/sprites/icons/skills/44VoltSaw.png',
        runtime: {
            kind: 'VoltSaw',
            minRank: 2,
            cooldown: 4.0,
            duration: 0.4,
            dmgMul: 1.50,
            splashDmgMul: 0.80,
            maxTargets: 3,
            showBarInBattle: true,
            alwaysShowBarInBattle: true,
            hpBarLiftBars: 1,
        },
    },
    // L1146-1172
    overload_discharge: {
        id: 'overload_discharge',
        owner: '프랑켄슈타인',
        ownerKey: '프랑켄슈타인',
        name: '폭주 방전',
        nameEn: 'Overload Discharge',
        target: 'enemy',
        activationType: 'active',
        category: 'attack_chain',
        cooldown: 5.0,
        duration: 0.0,
        description: '전류를 폭주시켜 최대 4명에게 각각 {atk.png} 90% 피해를 입힙니다. 이 피해로 적을 처치하면 가까운 적 최대 2명에게 각각 {atk.png} 45% 피해가 전이됩니다.',
        icon: 'src/sprites/icons/skills/46OverloadDischarge.png',
        runtime: {
            kind: 'OverloadDischarge',
            minRank: 3,
            cooldown: 5.0,
            duration: 0.4,
            dmgMul: 0.90,
            transferDmgMul: 0.45,
            maxTargets: 4,
            transferTargets: 2,
            showBarInBattle: true,
            alwaysShowBarInBattle: true,
            hpBarLiftBars: 1,
        },
    },
    // L1174-1199
    assault_strike: {
        id: 'assault_strike',
        owner: '야만 기병',
        ownerKey: '야만 기병',
        name: '강습 타격',
        nameEn: 'Assault Strike',
        target: 'enemy',
        activationType: 'active',
        category: 'attack_disrupt',
        cooldown: 4.0,
        duration: 0.5,
        description: '적을 강하게 공격해 {atk.png} 160% 피해를 입히고, 짧게 기절시킵니다.',
        icon: 'src/sprites/icons/skills/36AssaultStrike.png',
        runtime: {
            kind: 'AssaultStrike',
            minRank: 2,
            cooldown: 4.0,
            duration: 0.5,
            dmgMul: 1.60,
            stunDur: 0.5,
            maxTargets: 1,
            showBarInBattle: true,
            alwaysShowBarInBattle: true,
            hpBarLiftBars: 1,
        },
    },
    // L1201-1227
    frenzied_assault: {
        id: 'frenzied_assault',
        owner: '광폭 기병',
        ownerKey: '광폭 기병',
        name: '광폭 강습',
        nameEn: 'Frenzied Assault',
        target: 'enemy',
        activationType: 'active',
        category: 'attack_disrupt_buff',
        cooldown: 5.0,
        duration: 2.0,
        description: '적을 강하게 공격해 {atk.png} 180% 피해를 입히고, 짧게 기절시킨 뒤 2초 동안 자신의 {aspd.png} +20%를 얻습니다.',
        icon: 'src/sprites/icons/skills/38FrenziedAssault.png',
        runtime: {
            kind: 'FrenziedAssault',
            minRank: 3,
            cooldown: 5.0,
            duration: 2.0,
            dmgMul: 1.80,
            stunDur: 0.5,
            aspdBonus: 0.20,
            maxTargets: 1,
            showBarInBattle: true,
            alwaysShowBarInBattle: true,
            hpBarLiftBars: 1,
        },
    },
    // L1229-1255
    healing_field: {
        id: 'healing_field',
        owner: '치유술사',
        ownerKey: '치유술사',
        name: '치유의 장',
        nameEn: 'Healing Field',
        target: 'ally',
        activationType: 'active',
        category: 'heal',
        cooldown: 4.0,
        duration: 3.0,
        description: '치유의 장을 생성해, 3초 동안 범위 내 체력이 가장 낮은 아군 2명의 체력을 5%씩 회복시킵니다.',
        icon: 'src/sprites/icons/skills/17HealingField.png',
        runtime: {
            kind: 'HealingField',
            minRank: 2,
            cooldown: 4.0,
            duration: 3.0,
            range: 120,
            healFrac: 0.05,
            interval: 0.5,
            maxTargets: 2,
            showBarInBattle: true,
            alwaysShowBarInBattle: true,
            hpBarLiftBars: 1,
        },
    },
    // L1257-1282
    guardian_challenge: {
        id: 'guardian_challenge',
        owner: '엘프 보병',
        ownerKey: '엘프 보병',
        name: '수호 도발',
        nameEn: 'Guardian Challenge',
        target: 'nearby_enemy_self',
        activationType: 'active',
        category: 'taunt_defense',
        cooldown: 5.0,
        duration: 3.0,
        description: '3초간 주변 최대 3명이 자신을 공격하게 하고, 받는 피해 -30%.',
        icon: 'src/sprites/icons/skills/31GuardianChallenge.png',
        runtime: {
            kind: 'GuardianChallenge',
            minRank: 2,
            cooldown: 5.0,
            duration: 3.0,
            damageReduction: 0.30,
            range: 140,
            maxTargets: 3,
            showBarInBattle: true,
            alwaysShowBarInBattle: true,
            hpBarLiftBars: 1,
        },
    },
    // L1284-1310
    ironwall_challenge: {
        id: 'ironwall_challenge',
        owner: '하이 엘프 보병',
        ownerKey: '하이 엘프 보병',
        name: '철벽 도발',
        nameEn: 'Ironwall Challenge',
        target: 'self_nearby_enemy',
        activationType: 'active',
        category: 'defense_taunt',
        cooldown: 5.0,
        duration: 3.0,
        description: '3초간 주변 최대 4명이 자신을 공격하게 하고, 방패를 들어 1.5초 동안 모든 피해를 막습니다.',
        icon: 'src/sprites/icons/skills/33IronwallChallenge.png',
        runtime: {
            kind: 'IronwallChallenge',
            minRank: 3,
            cooldown: 5.0,
            duration: 3.0,
            blockDuration: 1.5,
            range: 160,
            maxTargets: 4,
            activeAnim: 'shield',
            showBarInBattle: true,
            alwaysShowBarInBattle: true,
            hpBarLiftBars: 1,
        },
    },
};

/** skill.lua L1312-1373：owner / ownerKey -> 技能 id 数组（含末尾追加的 '하이 엘프 기병'） */
export const SKILL_BY_OWNER: Record<string, string[]> = {
    ['병사']: ['guard_stance'],
    ['MiniSwordMan02']: ['guard_stance'],
    ['기사']: ['counter_stance'],
    ['MiniSwordMan03']: ['counter_stance'],
    ['해적']: ['blade_wave'],
    ['해적왕']: ['storm_blade'],
    ['석궁수']: ['twin_bolt'],
    ['MiniArcherMan02']: ['twin_bolt'],
    ['장궁병']: ['triple_shot'],
    ['MiniArcherMan03']: ['triple_shot'],
    ['엘프궁수']: ['shackle_arrow'],
    ['엘프 궁수']: ['shackle_arrow'],
    ['레인저']: ['piercing_bullet'],
    ['하이 엘프']: ['gale_bow'],
    ['데드아이']: ['deadly_bullet'],
    ['순찰자']: ['precision_shot'],
    ['명사수']: ['headshot'],
    ['창위병']: ['down_strike'],
    ['MiniSpearMan02']: ['down_strike'],
    ['약탈자']: ['bleeding_strike'],
    ['도끼 기병']: ['blood_price'],
    ['무법 기병']: ['blood_rampage'],
    ['무법자']: ['savage_slash'],
    ['엔트']: ['life_sap'],
    ['엔트로드']: ['root_drain'],
    ['돌격병']: ['ground_slam'],
    ['중기병']: ['crushing_slam'],
    ['주술사']: ['arcane_orb'],
    ['야생법사']: ['savage_tusk'],
    ['야생 법사']: ['savage_tusk'],
    ['원시법사']: ['mountain_roar'],
    ['원시 법사']: ['mountain_roar'],
    ['대주술사']: ['arcane_core'],
    ['치유술사']: ['healing_field'],
    ['대사제']: ['healing_sanctuary'],
    ['바이킹']: ['battle_cry'],
    ['바바리안']: ['berserk_axe'],
    ['근위병']: ['impact_strike'],
    ['MiniSpearMan03']: ['impact_strike'],
    ['황제']: ['blood_surge'],
    ['빅터']: ['volt_saw'],
    ['프랑켄슈타인']: ['overload_discharge'],
    ['검황']: ['emperors_roar'],
    ['베테랑']: ['piercing_thrust'],
    ['장군']: ['earth_crush'],
    ['엘프병사']: ['guard_thrust'],
    ['사수 병사']: ['heavy_kick'],
    ['바그']: ['beast_kick'],
    ['엘프기사']: ['guardblade'],
    ['엘프법사']: ['binding_bolt'],
    ['엘프 법사']: ['binding_bolt'],
    ['엘프 현자']: ['binding_circle'],
    ['엘프 기병']: ['assault_guard'],
    ['엘프기병']: ['assault_guard'],
    ['야만 기병']: ['assault_strike'],
    ['광폭 기병']: ['frenzied_assault'],
    ['엘프 보병']: ['guardian_challenge'],
    ['하이 엘프 보병']: ['ironwall_challenge'],
    // L1373：文件末尾追加
    ['하이 엘프 기병']: ['assault_barrier'],
};

/**
 * skill.lua L1375-1399 collectSkillIds。
 * 依次按 subclass / subclassKey / subclassName / name / id 查 byOwner，
 * 去重，且只收集在 SKILL_DEFINITIONS 中存在的定义。
 */
function collectSkillIds(unit: SkillOwnerUnit | null | undefined): string[] {
    const out: string[] = [];
    const seen: Record<string, boolean> = {};
    const keys: (string | undefined)[] = [
        unit ? unit.subclass : undefined,
        unit ? unit.subclassKey : undefined,
        unit ? unit.subclassName : undefined,
        unit ? unit.name : undefined,
        unit ? unit.id : undefined,
    ];

    for (const key of keys) {
        const skillIds = key !== undefined ? SKILL_BY_OWNER[key] : undefined;
        if (skillIds) {
            for (const skillId of skillIds) {
                if (SKILL_DEFINITIONS[skillId] && !seen[skillId]) {
                    seen[skillId] = true;
                    out.push(skillId);
                }
            }
        }
    }

    return out;
}

/** skill.lua L1401-1403 M.get */
export function getSkill(id: string): SkillDef | undefined {
    return SKILL_DEFINITIONS[id];
}

/** skill.lua L1405-1411 M.getSkillsForUnit */
export function getSkillsForUnit(unit: SkillOwnerUnit | null | undefined): SkillDef[] {
    const skills: SkillDef[] = [];
    for (const skillId of collectSkillIds(unit)) {
        skills.push(SKILL_DEFINITIONS[skillId]);
    }
    return skills;
}

/**
 * skill.lua L1413-1439 M.applyToUnit。
 *
 * 说明：原版 skillName / skillDesc 通过 lang.getSkillName / lang.getSkillDesc 取本地化文本，
 * 该语言表在 TS 端暂不可用；此处按原版传入的默认值语义（name / description 即默认文案）
 * 直接使用技能自带的 name / description，并在字段上保留原值以便后续接入本地化。
 */
export function applyToUnit(
    unit: SkillAppliedUnit | null | undefined
): SkillDef[] | null {
    if (!unit) return null;

    const skills = getSkillsForUnit(unit);
    if (skills.length === 0) {
        unit.skillDefs = undefined;
        unit.primarySkillDef = undefined;
        unit.skillName = undefined;
        unit.skillDesc = undefined;
        unit.skillIcon = undefined;
        unit.showSkillBarInBattle = undefined;
        unit.alwaysShowBarInBattle = undefined;
        unit.hpBarLiftBars = undefined;
        return null;
    }

    unit.skillDefs = skills;
    unit.primarySkillDef = skills[0];
    // 对应 lang.getSkillName(skills[1].id, skills[1].name, currentLang)，本地化暂缺时回落到 name
    unit.skillName = skills[0].name;
    // 对应 lang.getSkillDesc(skills[1].id, skills[1].description, currentLang)，本地化暂缺时回落到 description
    unit.skillDesc = skills[0].description;
    unit.skillIcon = skills[0].icon;
    unit.showSkillBarInBattle =
        skills[0].runtime && skills[0].runtime.showBarInBattle === true ? true : undefined;
    unit.alwaysShowBarInBattle =
        skills[0].runtime && skills[0].runtime.alwaysShowBarInBattle === true ? true : undefined;
    unit.hpBarLiftBars = skills[0].runtime ? skills[0].runtime.hpBarLiftBars : undefined;
    return skills;
}
