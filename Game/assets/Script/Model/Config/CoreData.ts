/**
 * 核心（遗物）数据表 —— 忠实移植自 SlotBound（LÖVE 原型）src/game/cores.lua。
 * 数据：L25-34 OFFER_RARITY_WEIGHTS_BY_ORDER（8 档）、L36-43 INITIAL_OFFER_CORE_IDS（24 个默认解锁）、
 *       L46-423 defs（32 个核心）。
 * 逻辑：offer 手工复刻自 cores.lua L645-751（按档位权重抽不重复核心，仅从 INITIAL_OFFER_CORE_IDS 选）。
 * 纯 TS 数据 + 类型，自包含，不 import 'cc'，不 import 任何项目模块。
 */

export type CoreRarity = 'C' | 'U' | 'R' | 'L';
export type RNG = () => number;

export interface RarityWeight {
    C: number;
    U: number;
    R: number;
    L: number;
}

export interface CoreDef {
    id: string;
    key: string;
    name: string;
    nameKo?: string;
    rarity: CoreRarity;
    spawnChance: number;
    duration: number;
    desc: string;
    triggerText?: string;
    icon?: string;
    iconW?: number;
    iconH?: number;
}

/** cores.lua L25-34，8 档 selectionOrder 权重 */
export const OFFER_RARITY_WEIGHTS_BY_ORDER: RarityWeight[] = [
  {
    C: 80,
    U: 18,
    R: 2,
    L: 0
  },
  {
    C: 74,
    U: 21,
    R: 4.5,
    L: 0.5
  },
  {
    C: 68,
    U: 24,
    R: 7,
    L: 1
  },
  {
    C: 60,
    U: 28,
    R: 10,
    L: 2
  },
  {
    C: 52,
    U: 31,
    R: 14,
    L: 3
  },
  {
    C: 44,
    U: 33,
    R: 19,
    L: 4
  },
  {
    C: 36,
    U: 34,
    R: 24,
    L: 6
  },
  {
    C: 30,
    U: 35,
    R: 28,
    L: 7
  }
];

/** cores.lua L36-43，24 个默认解锁核心 id */
export const INITIAL_OFFER_CORE_IDS: string[] = [
  "01",
  "02",
  "03",
  "04",
  "05",
  "06",
  "08",
  "09",
  "11",
  "12",
  "19",
  "20",
  "25",
  "26",
  "39",
  "40",
  "42",
  "44",
  "45",
  "50",
  "51",
  "55",
  "59",
  "64"
];

/** cores.lua L46-423，32 个核心 */
export const CORE_DEFS: CoreDef[] = [
    {
  id: "01",
  key: "TwistedBell",
  name: "뒤틀린 방울 (Twisted Bell)",
  nameKo: "뒤틀린 방울",
  rarity: "C",
  spawnChance: 0.06,
  duration: 0,
  desc: "매 웨이브 첫 스핀 당첨 실패 시 그 스핀을 무료로 한 번 다시 굴립니다.",
  triggerText: "웨이브당 1회",
  icon: "src/sprites/icons/relics icon/core icons/01 Twisted Bell.png",
  iconW: 32,
  iconH: 32
},
    {
  id: "02",
  key: "Rootshroom",
  name: "붙박이버섯 (Rootshroom)",
  nameKo: "붙박이버섯",
  rarity: "C",
  spawnChance: 0.06,
  duration: 0,
  desc: "당첨 실패가 2회 쌓이면 다음 스핀에서 가장 많이 나온 심볼의 등장 확률이 12% 증가합니다.",
  triggerText: "당첨 실패 2회마다",
  icon: "src/sprites/icons/relics icon/core icons/02 Rootshroom.png",
  iconW: 32,
  iconH: 32
},
    {
  id: "03",
  key: "DiagonalCore",
  name: "대각의 결정 (Diagonal Core)",
  nameKo: "대각의 결정",
  rarity: "C",
  spawnChance: 0.055,
  duration: 0,
  desc: "대각선 라인으로 당첨되면 다음 스핀에서 당첨 심볼의 등장 확률이 10% 증가합니다.",
  triggerText: "스핀당 1회",
  icon: "src/sprites/icons/relics icon/core icons/03 Diagonal Core.png",
  iconW: 32,
  iconH: 32
},
    {
  id: "04",
  key: "VerticalCore",
  name: "수직의 결정 (Vertical Core)",
  nameKo: "수직의 결정",
  rarity: "C",
  spawnChance: 0.05,
  duration: 0,
  desc: "세로 라인으로 당첨되면 다음 스핀 비용이 오르지 않습니다.",
  triggerText: "스핀당 1회",
  icon: "src/sprites/icons/relics icon/core icons/04 Vertical Core.png",
  iconW: 32,
  iconH: 32
},
    {
  id: "05",
  key: "HorizontalCore",
  name: "수평의 결정 (Horizontal Core)",
  nameKo: "수평의 결정",
  rarity: "C",
  spawnChance: 0.05,
  duration: 0,
  desc: "가로 라인으로 당첨되면 다음 스핀 비용이 40% 감소합니다.",
  triggerText: "스핀당 1회",
  icon: "src/sprites/icons/relics icon/core icons/05 Horizontal Core.png",
  iconW: 32,
  iconH: 32
},
    {
  id: "06",
  key: "FinalTrail",
  name: "막판의 꼬리 (Final Trail)",
  nameKo: "막판의 꼬리",
  rarity: "C",
  spawnChance: 0.05,
  duration: 0,
  desc: "각 웨이브의 4번째 스핀 비용이 50% 감소합니다.",
  triggerText: "웨이브당 1회",
  icon: "src/sprites/icons/relics icon/core icons/06 Final Trail.png",
  iconW: 32,
  iconH: 32
},
    {
  id: "07",
  key: "Rushtrail",
  name: "격류의 꼬리 (Rushtrail)",
  nameKo: "격류의 꼬리",
  rarity: "U",
  spawnChance: 0.04,
  duration: 0,
  desc: "연속 당첨마다 확률 +6% 증가합니다. 최대 30%, 실패 시 초기화됩니다.",
  icon: "src/sprites/icons/relics icon/core icons/07 Rushtrail.png",
  iconW: 32,
  iconH: 32
},
    {
  id: "08",
  key: "MultiEchoMirror",
  name: "다중의 거울 (Echo Mirror)",
  nameKo: "다중의 거울",
  rarity: "C",
  spawnChance: 0.05,
  duration: 0,
  desc: "당첨에 실패했지만 같은 심볼이 4개 이상 나오면 {essence.png} +1을 얻습니다.",
  triggerText: "웨이브당 1회",
  icon: "src/sprites/icons/relics icon/core icons/08 Echo Mirror.png",
  iconW: 32,
  iconH: 32
},
    {
  id: "09",
  key: "HarvestFlag",
  name: "수확의 깃발 (Harvest Flag)",
  nameKo: "수확의 깃발",
  rarity: "C",
  spawnChance: 0.05,
  duration: 0,
  desc: "매 웨이브 첫 당첨 심볼의 등장 확률이 그 웨이브 동안 8% 증가합니다.",
  triggerText: "웨이브당 1회",
  icon: "src/sprites/icons/relics icon/core icons/9 Harvest Flag.png",
  iconW: 32,
  iconH: 32
},
    {
  id: "10",
  key: "Firstflag",
  name: "개시의 깃발 (Firstflag)",
  nameKo: "개시의 깃발",
  rarity: "C",
  spawnChance: 0.05,
  duration: 0,
  desc: "웨이브 첫 스핀 실패 시 다음 당첨 확률 +25% 증가합니다.",
  icon: "src/sprites/icons/relics icon/core icons/05 Firstflag.png",
  iconW: 32,
  iconH: 32
},
    {
  id: "11",
  key: "NutrientLeaf",
  name: "양분의 잎 (Nutrient Leaf)",
  nameKo: "양분의 잎",
  rarity: "C",
  spawnChance: 0.05,
  duration: 0,
  desc: "매 웨이브 첫 흡수 후 다음 스핀 비용이 50% 감소합니다.",
  triggerText: "웨이브당 1회",
  icon: "src/sprites/icons/relics icon/core icons/11 Nutrient Leaf.png",
  iconW: 32,
  iconH: 32
},
    {
  id: "12",
  key: "OldCrown",
  name: "낡은 왕관 (Old Crown)",
  nameKo: "낡은 왕관",
  rarity: "C",
  spawnChance: 0.05,
  duration: 0,
  desc: "처음 {pwr.png} 2 유닛을 만들면 그 심볼의 등장 확률이 런 동안 5% 증가합니다.",
  triggerText: "한 판 1회",
  icon: "src/sprites/icons/relics icon/core icons/12 Old Crown.png",
  iconW: 32,
  iconH: 32
},
    {
  id: "13",
  key: "Resonoscope",
  name: "동조의 망원경 (Resonoscope)",
  nameKo: "동조의 망원경",
  rarity: "R",
  spawnChance: 0.03,
  duration: 0,
  desc: "3줄 이상 동일 심볼 시 다음 잭팟 확률 +3% 증가합니다. 웨이브당 1회.",
  icon: "src/sprites/icons/relics icon/core icons/19 Resonoscope.png",
  iconW: 32,
  iconH: 32
},
    {
  id: "14",
  key: "Prosperfang",
  name: "풍요의 송곳니 (Prosperfang)",
  nameKo: "풍요의 송곳니",
  rarity: "R",
  spawnChance: 0.028,
  duration: 20,
  desc: "3연속 당첨 시 다음 유닛 스탯 +10% 증가합니다.",
  icon: "src/sprites/icons/relics icon/core icons/14 Prosperfang.png",
  iconW: 32,
  iconH: 32
},
    {
  id: "15",
  key: "MirageGoblet",
  name: "환영의 성배 (Mirage Goblet)",
  nameKo: "환영의 성배",
  rarity: "R",
  spawnChance: 0.028,
  duration: 20,
  desc: "잭팟 후 3회 동안 동일 심볼 등장 확률 +5% 증가합니다.",
  icon: "src/sprites/icons/relics icon/core icons/15 Mirage Goblet.png",
  iconW: 32,
  iconH: 32
},
    {
  id: "16",
  key: "PurusaVerdict",
  name: "심판의 푸루사 (Purusa’s Verdict)",
  nameKo: "심판의 푸루사",
  rarity: "R",
  spawnChance: 0.025,
  duration: 0,
  desc: "첫 스핀 당첨 확률 +15%, 잭팟 확률 +0.4% 증가합니다.",
  icon: "src/sprites/icons/relics icon/core icons/16 Purusa’s Verdict.png",
  iconW: 32,
  iconH: 32
},
    {
  id: "17",
  key: "ReverseShell",
  name: "역류의 껍질 (Reverse Shell)",
  nameKo: "역류의 껍질",
  rarity: "L",
  spawnChance: 0.018,
  duration: 0,
  desc: "3연속 실패 시 다음 스핀은 100% 당첨됩니다.",
  icon: "src/sprites/icons/relics icon/core icons/17 Reverse Shell.png",
  iconW: 32,
  iconH: 32
},
    {
  id: "18",
  key: "EntropySpoon",
  name: "혼돈의 숫가락 (Entropy Spoon)",
  nameKo: "혼돈의 숫가락",
  rarity: "L",
  spawnChance: 0.018,
  duration: 0,
  desc: "실패 시 10% 확률로 자동 재굴림이 발생합니다.",
  icon: "src/sprites/icons/relics icon/core icons/18 Entropy Spoon.png",
  iconW: 32,
  iconH: 32
},
    {
  id: "19",
  key: "ResonoscopeChain",
  name: "동조의 망원경 (Resonoscope)",
  nameKo: "동조의 망원경",
  rarity: "C",
  spawnChance: 0.05,
  duration: 0,
  desc: "매 웨이브 첫 당첨 후 다음 스핀 비용이 50% 감소합니다.",
  triggerText: "웨이브당 1회",
  icon: "src/sprites/icons/relics icon/core icons/19 Resonoscope.png",
  iconW: 32,
  iconH: 32
},
    {
  id: "20",
  key: "SpareBattery",
  name: "예비 전지 (Spare Battery)",
  nameKo: "예비 전지",
  rarity: "C",
  spawnChance: 0.05,
  duration: 0,
  desc: "넛지로 당첨을 만들지 못하면 넛지를 1회 돌려받습니다.",
  triggerText: "웨이브당 1회",
  icon: "src/sprites/icons/relics icon/core icons/20 Spare Battery.png",
  iconW: 32,
  iconH: 32
},
    {
  id: "25",
  key: "JokerSeed",
  name: "조커의 씨앗 (Joker Seed)",
  nameKo: "조커의 씨앗",
  rarity: "U",
  spawnChance: 0.04,
  duration: 0,
  desc: "슬롯 칸마다 2% 확률로 {joker_tooltip.png} 이 등장합니다.",
  triggerText: "상시",
  icon: "src/sprites/icons/relics icon/core icons/25 Joker Seed.png",
  iconW: 32,
  iconH: 32
},
    {
  id: "26",
  key: "TornNote",
  name: "찢어진 쪽지 (Torn Note)",
  nameKo: "찢어진 쪽지",
  rarity: "U",
  spawnChance: 0.04,
  duration: 0,
  desc: "스핀 6번째마다 {joker_tooltip.png} 1개가 반드시 등장합니다.",
  triggerText: "6번째 스핀마다",
  icon: "src/sprites/icons/relics icon/core icons/26 Torn Note.png",
  iconW: 32,
  iconH: 32
},
    {
  id: "39",
  key: "ReboundAxis",
  name: "반동축 (Rebound Axis)",
  nameKo: "반동축",
  rarity: "U",
  spawnChance: 0.04,
  duration: 0,
  desc: "3번째 이후 스핀에서 당첨에 실패하면 넛지를 1회 얻습니다.",
  triggerText: "웨이브당 1회",
  icon: "src/sprites/icons/relics icon/core icons/39 Rebound Axis.png",
  iconW: 32,
  iconH: 32
},
    {
  id: "40",
  key: "RewindClock",
  name: "되감는 시계 (Rewind Clock)",
  nameKo: "되감는 시계",
  rarity: "U",
  spawnChance: 0.04,
  duration: 0,
  desc: "당첨에 실패하면 다음 스핀 비용이 {gold.png} 25 감소합니다.",
  triggerText: "당첨 실패 시",
  icon: "src/sprites/icons/relics icon/core icons/40 Rewind Clock.png",
  iconW: 32,
  iconH: 32
},
    {
  id: "42",
  key: "DoubleLedger",
  name: "이중 장부 (Double Ledger)",
  nameKo: "이중 장부",
  rarity: "U",
  spawnChance: 0.04,
  duration: 0,
  desc: "한 웨이브에서 두 번째 당첨 스핀이 나오면 다음 상점 리롤 비용이 0이 됩니다.",
  triggerText: "두 번째 당첨",
  icon: "src/sprites/icons/relics icon/core icons/42 Double Ledger.png",
  iconW: 32,
  iconH: 32
},
    {
  id: "44",
  key: "EchoLantern",
  name: "메아리 등불 (Echo Lantern)",
  nameKo: "메아리 등불",
  rarity: "U",
  spawnChance: 0.04,
  duration: 0,
  desc: "직전 당첨과 같은 심볼로 다시 당첨되면 해당 유닛을 1명 추가로 소환합니다.",
  triggerText: "직전 심볼 재당첨",
  icon: "src/sprites/icons/relics icon/core icons/44 Echo Lantern.png",
  iconW: 32,
  iconH: 32
},
    {
  id: "45",
  key: "BlackNote",
  name: "검은 쪽지 (Black Note)",
  nameKo: "검은 쪽지",
  rarity: "R",
  spawnChance: 0.03,
  duration: 0,
  desc: "매 웨이브 첫 스핀에 {joker_tooltip.png} 1개가 반드시 등장합니다.",
  triggerText: "웨이브 첫 스핀",
  icon: "src/sprites/icons/relics icon/core icons/45 Black Note.png",
  iconW: 32,
  iconH: 32
},
    {
  id: "50",
  key: "ResonantAnvil",
  name: "공명의 모루 (Resonant Anvil)",
  nameKo: "공명의 모루",
  rarity: "R",
  spawnChance: 0.03,
  duration: 0,
  desc: "당첨된 심볼이 슬롯에 4개 이상 있으면 해당 유닛을 1명 추가로 소환합니다.",
  triggerText: "같은 심볼 4개 이상",
  icon: "src/sprites/icons/relics icon/core icons/50 Resonant Anvil.png",
  iconW: 32,
  iconH: 32
},
    {
  id: "51",
  key: "SplinteredTorch",
  name: "갈라진 횃불 (Splintered Torch)",
  nameKo: "갈라진 횃불",
  rarity: "R",
  spawnChance: 0.03,
  duration: 0,
  desc: "한 스핀에서 2줄 이상 당첨되면 당첨 유닛 1명을 추가로 소환합니다.",
  triggerText: "2줄 이상 당첨",
  icon: "src/sprites/icons/relics icon/core icons/51 Splintered Torch.png",
  iconW: 32,
  iconH: 32
},
    {
  id: "55",
  key: "BloodlineSeal",
  name: "혈통의 인장 (Bloodline Seal)",
  nameKo: "혈통의 인장",
  rarity: "R",
  spawnChance: 0.03,
  duration: 0,
  desc: "매 웨이브 첫 흡수 후, 다음 스핀에 흡수로 사라진 유닛의 계열 심볼 3개가 등장합니다.",
  triggerText: "웨이브 첫 흡수",
  icon: "src/sprites/icons/relics icon/core icons/55 Bloodline Seal.png",
  iconW: 32,
  iconH: 32
},
    {
  id: "59",
  key: "Wildcard",
  name: "와일드카드 (Wildcard)",
  nameKo: "와일드카드",
  rarity: "L",
  spawnChance: 0.02,
  duration: 0,
  desc: "슬롯 칸마다 3% 확률로 {joker_tooltip.png} 가 등장하고, {joker_tooltip.png} 로 당첨되면 당첨된 심볼의 유닛을 1명 추가로 소환합니다.",
  triggerText: "조커 당첨",
  icon: "src/sprites/icons/relics icon/core icons/59 Wildcard.png",
  iconW: 32,
  iconH: 32
},
    {
  id: "64",
  key: "EntropySpoonFreeSpin",
  name: "혼돈의 숟가락 (Entropy Spoon)",
  nameKo: "혼돈의 숟가락",
  rarity: "L",
  spawnChance: 0.02,
  duration: 0,
  desc: "매 웨이브 첫 유닛 소환 후, 이번 웨이브의 다음 스핀 비용이 0이 됩니다.",
  triggerText: "웨이브 첫 유닛 소환",
  icon: "src/sprites/icons/relics icon/core icons/64 Entropy Spoon.png",
  iconW: 32,
  iconH: 32
}
];

/**
 * 英文文案（原版 src/language/english.json 的 core.name/desc/trigger.<key>）。
 * 三选一卡面与详情面板都只显示英文（像素字体无韩文字形）。
 */
export const CORE_TEXT_EN: Record<string, { name: string; desc: string; trigger: string }> = {
    TwistedBell: {
        name: 'Twisted Bell',
        desc: 'If the first spin of each wave has no winning lines, reroll that spin once for free.',
        trigger: '1/wave',
    },
    Rootshroom: {
        name: 'Rootshroom',
        desc: 'After 2 failed spins, the most common symbol from the last failed spin has +12% appearance chance on the next spin.',
        trigger: '2 fails',
    },
    DiagonalCore: {
        name: 'Diagonal Core',
        desc: 'Winning on a diagonal line increases the winning symbol\'s appearance chance by 10% on the next spin.',
        trigger: '1/spin',
    },
    VerticalCore: {
        name: 'Vertical Core',
        desc: 'Winning on a vertical line prevents the next spin cost from increasing.',
        trigger: '1/spin',
    },
    HorizontalCore: {
        name: 'Horizontal Core',
        desc: 'Winning on a horizontal line reduces the next spin cost by 40%.',
        trigger: '1/spin',
    },
    FinalTrail: {
        name: 'Final Trail',
        desc: 'The 4th spin of each wave costs 50% less.',
        trigger: '1/wave',
    },
    Rushtrail: {
        name: 'Rushtrail',
        desc: 'Each consecutive win increases next spin\'s win chance by +6%. (Max +30%; resets on fail.)',
        trigger: 'Passive',
    },
    MultiEchoMirror: {
        name: 'Echo Mirror',
        desc: 'If a losing spin contains 4 or more of the same symbol, gain {essence.png} +1.',
        trigger: '1/wave',
    },
    HarvestFlag: {
        name: 'Harvest Flag',
        desc: 'The first winning symbol of each wave gains 8% appearance chance for that wave.',
        trigger: '1/wave',
    },
    Firstflag: {
        name: 'Firstflag',
        desc: 'When the first spin of each round fails, next spin\'s win chance +25%.',
        trigger: 'Passive',
    },
    NutrientLeaf: {
        name: 'Nutrient Leaf',
        desc: 'After the first absorption of each wave, the next spin costs 50% less.',
        trigger: '1/wave',
    },
    OldCrown: {
        name: 'Old Crown',
        desc: 'The first time you create a {pwr.png} 2 unit, that symbol\'s appearance chance increases by 5% for the run.',
        trigger: '1/run',
    },
    Resonoscope: {
        name: 'Resonoscope',
        desc: 'When 3+ rows match the same symbol, next spin\'s jackpot chance +3%. (Once per wave.)',
        trigger: 'Passive',
    },
    Prosperfang: {
        name: 'Prosperfang',
        desc: 'After 3 consecutive wins, units spawned on the next spin gain +10% stats.',
        trigger: 'Passive',
    },
    MirageGoblet: {
        name: 'Mirage Goblet',
        desc: 'For 3 spins after a jackpot, the chance of the same symbol appearing consecutively +5%.',
        trigger: 'Passive',
    },
    PurusaVerdict: {
        name: 'Purusa’s Verdict',
        desc: 'First spin of each round: win chance +15%, jackpot chance +0.4%.',
        trigger: 'Passive',
    },
    ReverseShell: {
        name: 'Reverse Shell',
        desc: 'After 3 consecutive spin failures, the next spin is guaranteed to win.',
        trigger: 'Passive',
    },
    EntropySpoon: {
        name: 'Entropy Spoon',
        desc: 'On spin fail, 10% chance to automatically re-roll.',
        trigger: 'Passive',
    },
    ResonoscopeChain: {
        name: 'Resonoscope',
        desc: 'After the first win of each wave, the next spin costs 50% less.',
        trigger: '1/wave',
    },
    SpareBattery: {
        name: 'Spare Battery',
        desc: 'If a nudge creates no new winning lines, regain 1 nudge.',
        trigger: '1/wave',
    },
    JokerSeed: {
        name: 'Joker Seed',
        desc: 'Each slot has a 2% chance to show a {joker_tooltip.png}.',
        trigger: 'Passive',
    },
    TornNote: {
        name: 'Torn Note',
        desc: 'Every 6th spin is guaranteed to contain 1 {joker_tooltip.png}.',
        trigger: '6th spin',
    },
    ReboundAxis: {
        name: 'Rebound Axis',
        desc: 'After the 3rd spin, a loss grants 1 nudge.',
        trigger: '1/wave',
    },
    RewindClock: {
        name: 'Rewind Clock',
        desc: 'After a loss, the next spin costs {gold.png} 25 less.',
        trigger: 'On fail',
    },
    DoubleLedger: {
        name: 'Double Ledger',
        desc: 'When the second winning spin in a wave occurs, the next shop reroll costs 0.',
        trigger: '2nd win',
    },
    EchoLantern: {
        name: 'Echo Lantern',
        desc: 'Winning again with the previous winning symbol summons 1 additional unit of that symbol.',
        trigger: 'Repeat win',
    },
    BlackNote: {
        name: 'Black Note',
        desc: 'The first spin of each wave is guaranteed to contain 1 {joker_tooltip.png}.',
        trigger: 'First spin',
    },
    ResonantAnvil: {
        name: 'Resonant Anvil',
        desc: 'If the winning symbol appears 4 or more times on the slot, summon 1 additional unit of that symbol.',
        trigger: '4+ same symbol',
    },
    SplinteredTorch: {
        name: 'Splintered Torch',
        desc: 'Winning 2 or more lines summons 1 additional winning unit.',
        trigger: 'Win 2+ lines',
    },
    BloodlineSeal: {
        name: 'Bloodline Seal',
        desc: 'After the first absorption of each wave, the next spin contains 3 symbols from the absorbed unit family.',
        trigger: 'First absorb',
    },
    Wildcard: {
        name: 'Wildcard',
        desc: 'Each slot has a 3% chance to show a {joker_tooltip.png}. Winning with one summons 1 additional winning unit.',
        trigger: 'Joker win',
    },
    EntropySpoonFreeSpin: {
        name: 'Entropy Spoon',
        desc: 'After the first unit summon of each wave, the next spin in that wave costs 0.',
        trigger: 'First summon',
    },
};

/** 稀有度标签与描边色（src/game/cores.lua RARITY） */
export const CORE_RARITY_EN: Record<string, { label: string; color: [number, number, number] }> = {
    C: { label: 'COMMON', color: [255, 255, 255] },
    U: { label: 'UNCOMMON', color: [140, 230, 140] },
    R: { label: 'RARE', color: [140, 166, 242] },
    L: { label: 'LEGEND', color: [242, 166, 64] },
};

/**
 * 核心 id → 已导入图标文件名。原版 data 里的 icon 路径有几处文件名与素材不一致
 * （07 Rushtrail / 05 Firstflag / 18 Entropy Spoon 等），这里按 id 显式对齐素材。
 */
export const CORE_ICON_FILE: Record<string, string> = {
    '01': '01 Twisted Bell',
    '02': '02 Rootshroom',
    '03': '03 Diagonal Core',
    '04': '04 Vertical Core',
    '05': '05 Horizontal Core',
    '06': '06 Final Trail',
    '07': '07 Revoltail',
    '08': '08 Echo Mirror',
    '09': '9 Harvest Flag',
    '10': '9 Harvest Flag',
    '11': '11 Nutrient Leaf',
    '12': '12 Old Crown',
    '13': '19 Resonoscope',
    '14': '14 Prosperfang',
    '15': '15 Mirage Goblet',
    '16': '16 Purusa’s Verdict',
    '17': '17 Reverse Shell',
    '18': '64 Entropy Spoon',
    '19': '19 Resonoscope',
    '20': '20 Spare Battery',
    '25': '25 Joker Seed',
    '26': '26 Torn Note',
    '39': '39 Rebound Axis',
    '40': '40 Rewind Clock',
    '42': '42 Double Ledger',
    '44': '44 Echo Lantern',
    '45': '45 Black Note',
    '50': '50 Resonant Anvil',
    '51': '51 Splintered Torch',
    '55': '55 Bloodline Seal',
    '59': '59 Wildcard',
    '64': '64 Entropy Spoon',
};

export function getCore(idOrKey: string): CoreDef | undefined {
    if (!idOrKey) return undefined;
    for (const d of CORE_DEFS) {
        if (d.id === idOrKey || d.key === idOrKey) return d;
    }
    return undefined;
}

/**
 * 按 selectionOrder 档位权重抽 n 个不重复核心（手工复刻 cores.lua L645-751）。
 * 只从 INITIAL_OFFER_CORE_IDS 中选；传说(L)每次报价最多一个。
 */
export function offer(n: number, selectionOrder: number, rngFn?: RNG): CoreDef[] {
    const rng = rngFn || Math.random;
    const count = Math.max(1, Math.floor(Number(n || 3) || 3));
    const order0 = Math.max(1, Math.floor(Number(selectionOrder || 1) || 1));
    const weights = OFFER_RARITY_WEIGHTS_BY_ORDER[Math.min(order0, OFFER_RARITY_WEIGHTS_BY_ORDER.length) - 1];
    const RARITY_ORDER: CoreRarity[] = ['C', 'U', 'R', 'L'];
    const RARITY_INDEX: { [k: string]: number } = { C: 0, U: 1, R: 2, L: 3 };
    const unlocked: { [id: string]: boolean } = {};
    for (const id of INITIAL_OFFER_CORE_IDS) unlocked[id] = true;
    const pool = CORE_DEFS.filter(d => unlocked[d.id]);
    const picked: { [id: string]: boolean } = {};
    let legendPicked = false;
    const out: CoreDef[] = [];

    function rollRarity(): CoreRarity {
        let total = 0;
        for (const r of RARITY_ORDER) total += Math.max(0, weights[r]);
        if (total <= 0) return 'C';
        let pick = rng() * total;
        for (const r of RARITY_ORDER) {
            const w = Math.max(0, weights[r]);
            if (pick < w) return r;
            pick -= w;
        }
        return 'C';
    }
    function collect(rarity: CoreRarity): CoreDef[] {
        return pool.filter(d => d.rarity === rarity
            && (d.rarity !== 'L' || !legendPicked)
            && !picked[d.id]);
    }
    function pickFrom(rarity: CoreRarity): CoreDef | undefined {
        const p = collect(rarity);
        if (p.length === 0) return undefined;
        return p[Math.floor(rng() * p.length)];
    }
    for (let i = 0; i < count; i++) {
        const rolled = rollRarity();
        let def: CoreDef | undefined;
        for (let idx = RARITY_INDEX[rolled]; idx >= 0; idx--) {
            def = pickFrom(RARITY_ORDER[idx]);
            if (def) break;
        }
        if (!def) {
            for (let idx = 0; idx < RARITY_ORDER.length; idx++) {
                def = pickFrom(RARITY_ORDER[idx]);
                if (def) break;
            }
        }
        if (!def) break;
        out.push(def);
        picked[def.id] = true;
        if (def.rarity === 'L') legendPicked = true;
    }
    return out;
}
