/**
 * 道具（遗物）数据表 —— 忠实移植自 SlotBound（LÖVE 原型）src/game/item.lua。
 * 数据：L15-20 RARITY、L23-26 TYPE、L47-481 defs（20 个道具）、L485-491 rarityDist。
 * 逻辑：offer 手工复刻自 item.lua L505-579（三选一 / 排除满级 / 去重 / 空池回退）。
 * 纯 TS 数据 + 类型，自包含，不 import 'cc'，不 import 任何项目模块。
 * effectValues 收纳各效果数值表（number[]）；params 收纳标量调节参数；nameKo 为韩文名可选字段。
 */

export type ItemRarity = 'C' | 'U' | 'R' | 'L';
export type ItemType = 'BATTLE' | 'TRAINING';
export type RNG = () => number;

export interface RarityDef {
    label: string;
    color: number[];
}

export interface ItemTypeDef {
    ko: string;
    en: string;
}

export interface RarityDistRow {
    min: number;
    max: number;
    w: { C: number; U: number; R: number; L: number };
}

export interface ItemDef {
    id: string;
    key: string;
    name: string;
    nameKo?: string;
    rarity: ItemRarity;
    type: ItemType;
    price: number;
    prices: number[];
    maxLevel: number;
    effectValues: Record<string, number[]>;
    params?: Record<string, number>;
    effect?: string;
    icon?: string;
    currency?: string;
    cooldownSec?: number;
    iconW?: number;
    iconH?: number;
}

/** item.lua L15-20 */
export const RARITY: Record<ItemRarity, RarityDef> = {
  C: {
    label: "COMMON",
    color: [
      1.0,
      1.0,
      1.0,
      1.0
    ]
  },
  U: {
    label: "UNCOMMON",
    color: [
      0.55,
      0.90,
      0.55,
      1.0
    ]
  },
  R: {
    label: "RARE",
    color: [
      0.55,
      0.65,
      0.95,
      1.0
    ]
  },
  L: {
    label: "LEGEND",
    color: [
      0.95,
      0.65,
      0.25,
      1.0
    ]
  }
};

/** item.lua L23-26 */
export const TYPE: Record<ItemType, ItemTypeDef> = {
  BATTLE: {
    ko: "전투",
    en: "BATTLE"
  },
  TRAINING: {
    ko: "훈련",
    en: "TRAINING"
  }
};

/** item.lua L47-481，20 个道具 */
export const ITEM_DEFS: ItemDef[] = [
    {
  id: "01",
  key: "SturdyFist",
  name: "굳센 주먹 (Sturdy Fist)",
  nameKo: "굳센 주먹",
  rarity: "C",
  type: "BATTLE",
  price: 2,
  prices: [
    2,
    3,
    4
  ],
  maxLevel: 3,
  effect: "모든 아군의 기본 공격 피해가 5% 증가합니다. (Lv.1)",
  icon: "src/sprites/icons/relics icon/item icons/01 Sturdy Fist.png",
  currency: "정수",
  cooldownSec: 0,
  iconW: 32,
  iconH: 32,
  effectValues: {
    basicAttackDamageBonus: [
      0.05,
      0.08,
      0.12
    ]
  }
},
    {
  id: "02",
  key: "SturdyShield",
  name: "튼튼한 방패 (Sturdy Shield)",
  nameKo: "튼튼한 방패",
  rarity: "C",
  type: "BATTLE",
  price: 2,
  prices: [
    2,
    3,
    4
  ],
  maxLevel: 3,
  effect: "모든 아군의 최대 {hp.png} +5%. (Lv.1)",
  icon: "src/sprites/icons/relics icon/item icons/02 Sturdy Shield.png",
  currency: "정수",
  cooldownSec: 0,
  iconW: 32,
  iconH: 32,
  effectValues: {
    maxHpBonus: [
      0.05,
      0.08,
      0.12
    ]
  }
},
    {
  id: "03",
  key: "FirstAid",
  name: "응급 처치 (First Aid)",
  nameKo: "응급 처치",
  rarity: "C",
  type: "BATTLE",
  price: 2,
  prices: [
    2,
    3,
    4
  ],
  maxLevel: 3,
  effect: "전투당 1회, {hp.png} 30% 이하 아군 1명을 최대 {hp.png} 10% 회복. (Lv.1)",
  icon: "src/sprites/icons/relics icon/item icons/03 First Aid.png",
  currency: "정수",
  cooldownSec: 0,
  iconW: 32,
  iconH: 32,
  effectValues: {
    healPct: [
      0.10,
      0.16,
      0.22
    ]
  }
},
    {
  id: "04",
  key: "BrokenShield",
  name: "부서진 방패 (Broken Shield)",
  nameKo: "부서진 방패",
  rarity: "C",
  type: "BATTLE",
  price: 2,
  prices: [
    2,
    3,
    4
  ],
  maxLevel: 3,
  effect: "전투당 1회, 처음 공격받은 아군이 3초 동안 받는 피해 -10%. (Lv.1)",
  icon: "src/sprites/icons/relics icon/item icons/04 Broken Shield.png",
  currency: "정수",
  cooldownSec: 0,
  iconW: 32,
  iconH: 32,
  effectValues: {
    damageReduction: [
      0.10,
      0.15,
      0.20
    ]
  }
},
    {
  id: "05",
  key: "HuntersMark",
  name: "사냥꾼의 표식 (Hunter's Mark)",
  nameKo: "사냥꾼의 표식",
  rarity: "C",
  type: "BATTLE",
  price: 2,
  prices: [
    2,
    3,
    4
  ],
  maxLevel: 3,
  effect: "가장 체력이 높은 적 1명이 받는 피해 +8%. (Lv.1)",
  icon: "src/sprites/icons/relics icon/item icons/05 Hunter's Mark.png",
  currency: "정수",
  cooldownSec: 0,
  iconW: 32,
  iconH: 32,
  effectValues: {
    damageTakenBonus: [
      0.08,
      0.12,
      0.16
    ]
  }
},
    {
  id: "06",
  key: "FrontlineArmor",
  name: "전열 갑옷 (Frontline Armor)",
  nameKo: "전열 갑옷",
  rarity: "C",
  type: "BATTLE",
  price: 2,
  prices: [
    2,
    3,
    4
  ],
  maxLevel: 3,
  effect: "가장 앞의 아군 1명이 받는 피해 -7%. (Lv.1)",
  icon: "src/sprites/icons/relics icon/item icons/06 Frontline Armor.png",
  currency: "정수",
  cooldownSec: 0,
  iconW: 32,
  iconH: 32,
  effectValues: {
    damageReduction: [
      0.07,
      0.10,
      0.13
    ]
  }
},
    {
  id: "07",
  key: "DustCloak",
  name: "먼지 망토 (Dust Cloak)",
  nameKo: "먼지 망토",
  rarity: "C",
  type: "BATTLE",
  price: 2,
  prices: [
    2,
    3,
    4
  ],
  maxLevel: 3,
  effect: "원거리 아군이 원거리 적에게 받는 피해 -8%. (Lv.1)",
  icon: "src/sprites/icons/relics icon/item icons/07 Dust Cloak.png",
  currency: "정수",
  cooldownSec: 0,
  iconW: 32,
  iconH: 32,
  effectValues: {
    damageReduction: [
      0.08,
      0.12,
      0.16
    ]
  },
  params: {
    rangeThreshold: 70
  }
},
    {
  id: "08",
  key: "CursedMushroom",
  name: "저주버섯 (Cursed Mushroom)",
  nameKo: "저주버섯",
  rarity: "C",
  type: "BATTLE",
  price: 2,
  prices: [
    2,
    3,
    4
  ],
  maxLevel: 3,
  effect: "전투당 1회, 적이 6명 이상이면 모든 적에게 현재 체력의 5% 피해. (Lv.1)",
  icon: "src/sprites/icons/relics icon/item icons/08 Cursed Mushroom.png",
  currency: "정수",
  cooldownSec: 0,
  iconW: 32,
  iconH: 32,
  effectValues: {
    currentHpDamage: [
      0.05,
      0.07,
      0.09
    ]
  },
  params: {
    triggerEnemyCount: 6,
    bossDamageMul: 0.30
  }
},
    {
  id: "12",
  key: "GateNet",
  name: "방범 그물 (Gate Net)",
  nameKo: "방범 그물",
  rarity: "U",
  type: "BATTLE",
  price: 3,
  prices: [
    3,
    4,
    5
  ],
  maxLevel: 3,
  effect: "전투당 1회, 기지에 가까워진 적 1명을 1.5초 속박합니다. (Lv.1)",
  icon: "src/sprites/icons/relics icon/item icons/12 Gate Net.png",
  currency: "정수",
  cooldownSec: 0,
  iconW: 32,
  iconH: 32,
  effectValues: {
    bindTargets: [
      1,
      2,
      3
    ],
    bindDuration: [
      1.5,
      1.8,
      2.0
    ]
  },
  params: {
    triggerDistanceFraction: 0.22
  }
},
    {
  id: "14",
  key: "OathHelm",
  name: "맹세의 투구 (Oath Helm)",
  nameKo: "맹세의 투구",
  rarity: "U",
  type: "BATTLE",
  price: 3,
  prices: [
    3,
    4,
    5
  ],
  maxLevel: 3,
  effect: "전투당 1회, 죽을 피해를 받은 아군이 {hp.png} 1로 버티고 1.5초 동안 쓰러지지 않습니다. (Lv.1)",
  icon: "src/sprites/icons/relics icon/item icons/14 Oath Helm.png",
  currency: "정수",
  cooldownSec: 0,
  iconW: 32,
  iconH: 32,
  effectValues: {
    survivalDuration: [
      1.5,
      2.0,
      2.5
    ]
  }
},
    {
  id: "15",
  key: "BattleCryItem",
  name: "전투의 함성 (Battle Cry)",
  nameKo: "전투의 함성",
  rarity: "U",
  type: "BATTLE",
  price: 3,
  prices: [
    3,
    4,
    5
  ],
  maxLevel: 3,
  effect: "아군이 5명 이상이면 모든 아군 {atk.png} +10%. (Lv.1)",
  icon: "src/sprites/icons/relics icon/item icons/15 Battle Cry.png",
  currency: "정수",
  cooldownSec: 0,
  iconW: 32,
  iconH: 32,
  effectValues: {
    atkBonus: [
      0.10,
      0.15,
      0.20
    ]
  },
  params: {
    requiredAllies: 5
  }
},
    {
  id: "16",
  key: "SolitaryOath",
  name: "고독한 맹세 (Solitary Oath)",
  nameKo: "고독한 맹세",
  rarity: "U",
  type: "BATTLE",
  price: 3,
  prices: [
    3,
    4,
    5
  ],
  maxLevel: 3,
  effect: "아군이 3명 이하이면 모든 아군 {atk.png} +12%, 받는 피해 -6%. (Lv.1)",
  icon: "src/sprites/icons/relics icon/item icons/16 Solitary Oath.png",
  currency: "정수",
  cooldownSec: 0,
  iconW: 32,
  iconH: 32,
  effectValues: {
    atkBonus: [
      0.12,
      0.18,
      0.24
    ],
    damageReduction: [
      0.06,
      0.09,
      0.12
    ]
  },
  params: {
    maxAllies: 3
  }
},
    {
  id: "31",
  key: "WarriorTraining",
  name: "전사 훈련서 (Warrior Manual)",
  nameKo: "전사 훈련서",
  rarity: "C",
  type: "TRAINING",
  price: 3,
  prices: [
    3,
    4,
    5
  ],
  maxLevel: 3,
  effect: "전사 계열 최대 {hp.png} +6%. (Lv.1)",
  icon: "src/sprites/icons/relics icon/item icons/31 Warrior Manual.png",
  currency: "정수",
  cooldownSec: 0,
  iconW: 32,
  iconH: 32,
  effectValues: {
    maxHpBonus: [
      0.06,
      0.12,
      0.18
    ]
  },
  params: {
    engagementDamageReduction: 0.05,
    engagementDuration: 3.0
  }
},
    {
  id: "32",
  key: "ArcherTraining",
  name: "궁수 훈련서 (Archer Manual)",
  nameKo: "궁수 훈련서",
  rarity: "C",
  type: "TRAINING",
  price: 3,
  prices: [
    3,
    4,
    5
  ],
  maxLevel: 3,
  effect: "궁수 계열 {aspd.png} +5%. (Lv.1)",
  icon: "src/sprites/icons/relics icon/item icons/32 Archer Manual.png",
  currency: "정수",
  cooldownSec: 0,
  iconW: 32,
  iconH: 32,
  effectValues: {
    aspdBonus: [
      0.05,
      0.10,
      0.15
    ]
  },
  params: {
    openingAttackCount: 3,
    openingAspdBonus: 0.10
  }
},
    {
  id: "33",
  key: "SpearmanTraining",
  name: "창병 훈련서 (Spearman Manual)",
  nameKo: "창병 훈련서",
  rarity: "C",
  type: "TRAINING",
  price: 3,
  prices: [
    3,
    4,
    5
  ],
  maxLevel: 3,
  effect: "창병 계열 {atk.png} +6%. (Lv.1)",
  icon: "src/sprites/icons/relics icon/item icons/33 Spearman Manual.png",
  currency: "정수",
  cooldownSec: 0,
  iconW: 32,
  iconH: 32,
  effectValues: {
    atkBonus: [
      0.06,
      0.12,
      0.18
    ]
  },
  params: {
    firstAttackMoveSlow: 0.20,
    firstAttackSlowDuration: 1.5
  }
},
    {
  id: "34",
  key: "MageTraining",
  name: "마법사 훈련서 (Mage Manual)",
  nameKo: "마법사 훈련서",
  rarity: "C",
  type: "TRAINING",
  price: 3,
  prices: [
    3,
    4,
    5
  ],
  maxLevel: 3,
  effect: "마법사 계열 {atk.png} +5%, {aspd.png} +4%. (Lv.1)",
  icon: "src/sprites/icons/relics icon/item icons/34 Mage Manual.png",
  currency: "정수",
  cooldownSec: 0,
  iconW: 32,
  iconH: 32,
  effectValues: {
    atkBonus: [
      0.05,
      0.10,
      0.15
    ],
    aspdBonus: [
      0.04,
      0.08,
      0.12
    ]
  }
},
    {
  id: "35",
  key: "CavalryTraining",
  name: "기병 훈련서 (Cavalry Manual)",
  nameKo: "기병 훈련서",
  rarity: "C",
  type: "TRAINING",
  price: 3,
  prices: [
    3,
    4,
    5
  ],
  maxLevel: 3,
  effect: "기병 계열 최대 {hp.png}와 {atk.png} +4%. (Lv.1)",
  icon: "src/sprites/icons/relics icon/item icons/35 Cavalry Manual.png",
  currency: "정수",
  cooldownSec: 0,
  iconW: 32,
  iconH: 32,
  effectValues: {
    maxHpBonus: [
      0.04,
      0.08,
      0.12
    ],
    atkBonus: [
      0.04,
      0.08,
      0.12
    ]
  },
  params: {
    firstAttackDamageBonus: 0.10
  }
},
    {
  id: "36",
  key: "DuelistTraining",
  name: "결투사 훈련서 (Duelist Manual)",
  nameKo: "결투사 훈련서",
  rarity: "C",
  type: "TRAINING",
  price: 3,
  prices: [
    3,
    4,
    5
  ],
  maxLevel: 3,
  effect: "결투사 계열 {atk.png} +6%. (Lv.1)",
  icon: "src/sprites/icons/relics icon/item icons/36 Duelist Manual.png",
  currency: "정수",
  cooldownSec: 0,
  iconW: 32,
  iconH: 32,
  effectValues: {
    atkBonus: [
      0.06,
      0.12,
      0.18
    ]
  },
  params: {
    consecutiveAttackCount: 3,
    consecutiveBonusDamage: 0.40
  }
},
    {
  id: "37",
  key: "ShieldManual",
  name: "방패술 교본 (Shield Manual)",
  nameKo: "방패술 교본",
  rarity: "U",
  type: "TRAINING",
  price: 4,
  prices: [
    4,
    6
  ],
  maxLevel: 2,
  effect: "전사 계열이 첫 교전 후 6초 동안 받는 피해가 10% 감소합니다. (Lv.1)",
  icon: "src/sprites/icons/relics icon/item icons/37 Shield Manual.png",
  currency: "정수",
  cooldownSec: 0,
  iconW: 32,
  iconH: 32,
  effectValues: {
    damageReduction: [
      0.10,
      0.18
    ]
  },
  params: {
    engagementDuration: 6.0
  }
},
    {
  id: "38",
  key: "VolleyManual",
  name: "연사 교본 (Volley Manual)",
  nameKo: "연사 교본",
  rarity: "U",
  type: "TRAINING",
  price: 4,
  prices: [
    4,
    6
  ],
  maxLevel: 2,
  effect: "궁수 계열이 기본 공격 5회마다 추가로 {atk.png} 45% 피해를 줍니다. (Lv.1)",
  icon: "src/sprites/icons/relics icon/item icons/38 Volley Manual.png",
  currency: "정수",
  cooldownSec: 0,
  iconW: 32,
  iconH: 32,
  effectValues: {
    bonusDamage: [
      0.45,
      0.75
    ]
  },
  params: {
    attackCount: 5
  }
}
];

/** item.lua L485-491，波次稀有度权重 5 档 */
export const RARITY_DIST: RarityDistRow[] = [
  {
    min: 1,
    max: 4,
    w: {
      C: 92,
      U: 8,
      R: 0,
      L: 0
    }
  },
  {
    min: 5,
    max: 9,
    w: {
      C: 85,
      U: 15,
      R: 0,
      L: 0
    }
  },
  {
    min: 10,
    max: 14,
    w: {
      C: 78,
      U: 20,
      R: 2,
      L: 0
    }
  },
  {
    min: 15,
    max: 19,
    w: {
      C: 68,
      U: 28,
      R: 4,
      L: 0
    }
  },
  {
    min: 20,
    max: 9999,
    w: {
      C: 58,
      U: 35,
      R: 7,
      L: 0
    }
  }
];

/** item.lua 英文效果文案（对应 language.lua itemEffectFnMap，商店/物品栏悬浮说明用） */
const EFFECT_EN: Record<string, (lv: number) => string> = {
    '01': (lv) => `All allies basic attack damage +${[5, 8, 12][lv - 1] || 12}%. (Lv.${lv})`,
    '02': (lv) => `All allies max hp +${[5, 8, 12][lv - 1] || 12}%. (Lv.${lv})`,
    '03': (lv) => `Once per battle, heals one ally at 30% hp or less for ${[10, 16, 22][lv - 1] || 22}% max hp. (Lv.${lv})`,
    '04': (lv) => `Once per battle, the first ally hit takes ${[10, 15, 20][lv - 1] || 20}% less damage for 3s. (Lv.${lv})`,
    '05': (lv) => `Enemy with the highest max HP takes +${[8, 12, 16][lv - 1] || 16}% damage. (Lv.${lv})`,
    '06': (lv) => `Frontmost ally takes ${[7, 10, 13][lv - 1] || 13}% less damage. (Lv.${lv})`,
    '07': (lv) => `Ranged allies take ${[8, 12, 16][lv - 1] || 16}% less damage from ranged enemies. (Lv.${lv})`,
    '08': (lv) => `Once per battle, when there are 6+ enemies, all enemies take ${[5, 7, 9][lv - 1] || 9}% of current hp. (Lv.${lv})`,
    '12': (lv) => `Once per battle, binds ${[1, 2, 3][lv - 1] || 3} enemy near the base for 1.5s. (Lv.${lv})`,
    '14': (lv) => `Once per battle, an ally taking lethal damage survives at 1 hp and cannot fall for ${[1.5, 2.0, 2.5][lv - 1] || 2.5}s. (Lv.${lv})`,
    '15': (lv) => `While 5 or more allies are alive, all allies atk +${[10, 15, 20][lv - 1]}%. (Lv.${lv})`,
    '16': (lv) => `While 3 or fewer allies are alive, all allies atk +${[12, 18, 24][lv - 1]}% and damage taken -${[6, 9, 12][lv - 1]}%. (Lv.${lv})`,
    '31': (lv) => `Warriors max hp +${[6, 12, 18][lv - 1]}%.${lv >= 3 ? ' After first engagement, damage taken -5% for 3s.' : ''} (Lv.${lv})`,
    '32': (lv) => `Archers aspd +${[5, 10, 15][lv - 1]}%.${lv >= 3 ? ' First 3 basic attacks gain an additional 10% aspd.' : ''} (Lv.${lv})`,
    '33': (lv) => `Spearmen atk +${[6, 12, 18][lv - 1]}%.${lv >= 3 ? ' First attack slows movement by 20% for 1.5s.' : ''} (Lv.${lv})`,
    '34': (lv) => `Mages atk +${[5, 10, 15][lv - 1]}% and aspd +${[4, 8, 12][lv - 1]}%. (Lv.${lv})`,
    '35': (lv) => `Cavalry max hp and atk +${[4, 8, 12][lv - 1]}%.${lv >= 3 ? ' First attack damage +10%.' : ''} (Lv.${lv})`,
    '36': (lv) => `Duelists atk +${[6, 12, 18][lv - 1]}%.${lv >= 3 ? ' Every 3rd consecutive basic attack against the same target deals an additional 40% atk damage.' : ''} (Lv.${lv})`,
    '37': (lv) => `After their first engagement, warriors take ${[10, 18][lv - 1] || 18}% less damage for 6s. (Lv.${lv})`,
    '38': (lv) => `Every 5th basic attack by each archer deals an additional ${[45, 75][lv - 1] || 75}% atk damage. (Lv.${lv})`,
};

/** 英文名称：优先取 name 括号内的英文，否则回退 id 映射 */
export function itemNameEn(def: ItemDef): string {
    const m = /\(([A-Za-z0-9 .+%'/-]+)\)/.exec(def.name || '');
    return m ? m[1] : (def.name || def.id);
}

/** 英文效果（等级夹紧到 def.maxLevel） */
export function itemEffectEn(def: ItemDef, level: number): string {
    const fn = EFFECT_EN[def.id];
    const lv = Math.max(1, Math.min(Math.floor(Number(level) || 1), def.maxLevel || 3));
    if (fn) return fn(lv);
    return (def.effect || '').replace(/\{[^}]*\}/g, '');
}

export function getItemById(idOrKey: string): ItemDef | undefined {
    if (!idOrKey) return undefined;
    for (const d of ITEM_DEFS) {
        if (d.id === idOrKey || d.key === idOrKey) return d;
    }
    return undefined;
}

/** 波次稀有度权重（item.lua L493-501） */
export function getWeightsForWave(waveId: number): { C: number; U: number; R: number; L: number } {
    const w = Number(waveId || 1) || 1;
    for (const row of RARITY_DIST) {
        if (w >= row.min && w <= row.max) return row.w;
    }
    return RARITY_DIST[RARITY_DIST.length - 1].w;
}

/**
 * 三选一报价（手工复刻 item.lua L505-579）。
 * slotTypes = ['BATTLE', null, 'TRAINING']；排除已满级道具；去重；空池按 C→U→R→L 回退。
 * 参数顺序与原版一致：(n, waveId, inventory, rngFn)；forcedItemId 为可选的第 5 参数（原版第 4 参数）。
 */
export function offer(
    n: number,
    waveId: number,
    inventory?: Array<{ id: string; level?: number }>,
    rngFn?: RNG,
    forcedItemId?: string
): ItemDef[] {
    const rng = rngFn || Math.random;
    const count = Math.max(1, Math.floor(Number(n || 3) || 3));
    const w = getWeightsForWave(waveId);
    const slotTypes: Array<ItemType | null> = ['BATTLE', null, 'TRAINING'];
    const forcedDef = forcedItemId ? getItemById(forcedItemId) : undefined;
    let forcedSlot = 0;
    if (forcedDef) {
        forcedSlot = (forcedDef.type === 'TRAINING') ? 3 : 1;
        if (forcedSlot > count) forcedSlot = Math.min(2, count);
    }

    function rollRarity(): ItemRarity {
        const total = w.C + w.U + w.R + w.L;
        if (total <= 0) return 'C';
        let r = rng() * total;
        const order: ItemRarity[] = ['C', 'U', 'R', 'L'];
        for (const key of order) {
            if (r < w[key]) return key;
            r -= w[key];
        }
        return 'L';
    }

    function isMaxed(def: ItemDef): boolean {
        if (!inventory) return false;
        for (const it of inventory) {
            if (it.id === def.id) return (it.level || 1) >= def.maxLevel;
        }
        return false;
    }

    const out: ItemDef[] = [];
    const selected: { [id: string]: boolean } = {};
    if (forcedDef) selected[forcedDef.id] = true;
    for (let slot = 1; slot <= count; slot++) {
        if (forcedDef && slot === forcedSlot) {
            out.push(forcedDef);
            continue;
        }
        const requiredType = slotTypes[slot - 1];
        const byR: { [k: string]: ItemDef[] } = { C: [], U: [], R: [], L: [] };
        for (const def of ITEM_DEFS) {
            if ((!requiredType || def.type === requiredType)
                && !selected[def.id] && !isMaxed(def) && byR[def.rarity]) {
                byR[def.rarity].push(def);
            }
        }
        const rarity = rollRarity();
        let pool = byR[rarity];
        if (!pool || pool.length === 0) {
            const order: ItemRarity[] = ['C', 'U', 'R', 'L'];
            for (const fr of order) {
                if (byR[fr].length > 0) { pool = byR[fr]; break; }
            }
        }
        if (pool && pool.length > 0) {
            const pick = pool[Math.floor(rng() * pool.length)];
            out.push(pick);
            selected[pick.id] = true;
        }
    }
    return out;
}
