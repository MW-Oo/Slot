/**
 * 随机选项数据表 —— 忠实移植自 SlotBound（LÖVE 原型）src/data/randomoption.lua。
 * 数据：L3-312 M.catalog（22 项）。
 * 逻辑：pickWeighted L322-339、pickByRarity L341-401、rollForSpawn L403-457、
 *       rollForSpawnExcluding L501-566、rollList L568-575（含参数顺序陷阱，已手工复刻）。
 * 纯 TS 数据 + 类型，自包含，不 import 'cc'，不 import 任何项目模块。
 * 标准 variants 权重 0.40/0.25/0.18/0.12/0.05，dmgTaken 为可选字段。
 */

export type OptionRarity = 'common' | 'rare' | 'legend';
export type OptionSource = 'Spawn' | 'Promotion' | 'Both';
export type RNG = () => number;

export interface Variant {
    value: string;
    chance: number;
    dmgTaken?: string;
}

export interface RandomOption {
    id: string;
    name: string;
    nameKo?: string;
    rarity: OptionRarity;
    source: OptionSource;
    effect: string;
    icon: string;
    permittedGrades?: string[];
    variants: Variant[];
}

/** roll 系列返回的已抽取结果（附带被选中的 variant） */
export interface RolledOption {
    id: string;
    name: string;
    rarity: OptionRarity;
    effect: string;
    source: OptionSource;
    icon: string;
    variant: { value: string; dmgTaken?: string };
}

/** randomoption.lua L3-312，22 项 */
export const RANDOM_OPTIONS: RandomOption[] = [
    {
  id: "01",
  name: "전투 본능",
  nameKo: "전투 본능",
  rarity: "common",
  source: "Spawn",
  effect: "{atk.png} +6~10%",
  icon: "src/sprites/icons/randomoption/01attackup.png",
  variants: [
    {
      value: "+6%",
      chance: 0.40
    },
    {
      value: "+7%",
      chance: 0.25
    },
    {
      value: "+8%",
      chance: 0.18
    },
    {
      value: "+9%",
      chance: 0.12
    },
    {
      value: "+10%",
      chance: 0.05
    }
  ]
},
    {
  id: "02",
  name: "생존 본능",
  nameKo: "생존 본능",
  rarity: "common",
  source: "Spawn",
  effect: "{hp.png} +8~12%",
  icon: "src/sprites/icons/randomoption/02hpup.png",
  variants: [
    {
      value: "+8%",
      chance: 0.40
    },
    {
      value: "+9%",
      chance: 0.25
    },
    {
      value: "+10%",
      chance: 0.18
    },
    {
      value: "+11%",
      chance: 0.12
    },
    {
      value: "+12%",
      chance: 0.05
    }
  ]
},
    {
  id: "03",
  name: "반사 신경",
  nameKo: "반사 신경",
  rarity: "common",
  source: "Spawn",
  effect: "{aspd.png} +4~8%",
  icon: "src/sprites/icons/randomoption/03aspdup.png",
  variants: [
    {
      value: "+4%",
      chance: 0.40
    },
    {
      value: "+5%",
      chance: 0.25
    },
    {
      value: "+6%",
      chance: 0.18
    },
    {
      value: "+7%",
      chance: 0.12
    },
    {
      value: "+8%",
      chance: 0.05
    }
  ]
},
    {
  id: "04",
  name: "개시 일격",
  nameKo: "개시 일격",
  rarity: "common",
  source: "Both",
  effect: "첫 공격 피해 {atk.png} +25~45%",
  icon: "src/sprites/icons/randomoption/04firsthit.png",
  variants: [
    {
      value: "+25%",
      chance: 0.40
    },
    {
      value: "+30%",
      chance: 0.25
    },
    {
      value: "+35%",
      chance: 0.18
    },
    {
      value: "+40%",
      chance: 0.12
    },
    {
      value: "+45%",
      chance: 0.05
    }
  ]
},
    {
  id: "05",
  name: "마무리 일격",
  nameKo: "마무리 일격",
  rarity: "common",
  source: "Both",
  effect: "마지막 적 피해 {atk.png} +15~35%",
  icon: "src/sprites/icons/randomoption/05lasthit.png",
  variants: [
    {
      value: "+15%",
      chance: 0.40
    },
    {
      value: "+20%",
      chance: 0.25
    },
    {
      value: "+25%",
      chance: 0.18
    },
    {
      value: "+30%",
      chance: 0.12
    },
    {
      value: "+35%",
      chance: 0.05
    }
  ]
},
    {
  id: "06",
  name: "배수진",
  nameKo: "배수진",
  rarity: "rare",
  source: "Both",
  effect: "체력 50% 이하 시 {atk.png} +20~40%",
  icon: "src/sprites/icons/randomoption/06lowhp.png",
  variants: [
    {
      value: "+20%",
      chance: 0.40
    },
    {
      value: "+25%",
      chance: 0.25
    },
    {
      value: "+30%",
      chance: 0.18
    },
    {
      value: "+35%",
      chance: 0.12
    },
    {
      value: "+40%",
      chance: 0.05
    }
  ]
},
    {
  id: "07",
  name: "불굴",
  nameKo: "불굴",
  rarity: "common",
  source: "Both",
  effect: "사망시 {hp.png} 1로 한번 생존",
  icon: "src/sprites/icons/randomoption/07survive.png",
  variants: [
    {
      value: "1회",
      chance: 1.0
    }
  ]
},
    {
  id: "08",
  name: "광기",
  nameKo: "광기",
  rarity: "rare",
  source: "Both",
  effect: "{atk.png} +18~32% / 받는 피해 +10~18%",
  icon: "src/sprites/icons/randomoption/08berserk.png",
  variants: [
    {
      value: "+18%",
      dmgTaken: "+10%",
      chance: 0.40
    },
    {
      value: "+22%",
      dmgTaken: "+12%",
      chance: 0.25
    },
    {
      value: "+26%",
      dmgTaken: "+14%",
      chance: 0.18
    },
    {
      value: "+29%",
      dmgTaken: "+16%",
      chance: 0.12
    },
    {
      value: "+32%",
      dmgTaken: "+18%",
      chance: 0.05
    }
  ]
},
    {
  id: "09",
  name: "피의 사투",
  nameKo: "피의 사투",
  rarity: "rare",
  source: "Both",
  effect: "잃은 체력 비례 {atk.png} 최대 +30~62%",
  icon: "src/sprites/icons/randomoption/09bloodrage.png",
  variants: [
    {
      value: "+30%",
      chance: 0.40
    },
    {
      value: "+38%",
      chance: 0.25
    },
    {
      value: "+46%",
      chance: 0.18
    },
    {
      value: "+54%",
      chance: 0.12
    },
    {
      value: "+62%",
      chance: 0.05
    }
  ]
},
    {
  id: "10",
  name: "정수 가속",
  nameKo: "정수 가속",
  rarity: "rare",
  source: "Both",
  effect: "보유 정수 1개당 {aspd.png} +0.4~0.8%",
  icon: "src/sprites/icons/randomoption/10jungsuaspd.png",
  variants: [
    {
      value: "+0.4%",
      chance: 0.40
    },
    {
      value: "+0.5%",
      chance: 0.25
    },
    {
      value: "+0.6%",
      chance: 0.18
    },
    {
      value: "+0.7%",
      chance: 0.12
    },
    {
      value: "+0.8%",
      chance: 0.05
    }
  ]
},
    {
  id: "11",
  name: "혈전",
  nameKo: "혈전",
  rarity: "rare",
  source: "Both",
  effect: "쓰러진 아군 1명당 {atk.png} +4~8%",
  icon: "src/sprites/icons/randomoption/11allydeath.png",
  variants: [
    {
      value: "+4%",
      chance: 0.40
    },
    {
      value: "+5%",
      chance: 0.25
    },
    {
      value: "+6%",
      chance: 0.18
    },
    {
      value: "+7%",
      chance: 0.12
    },
    {
      value: "+8%",
      chance: 0.05
    }
  ]
},
    {
  id: "12",
  name: "도시락",
  nameKo: "도시락",
  rarity: "common",
  source: "Spawn",
  effect: "흡수될 시 흡수 LV +1~5",
  icon: "src/sprites/icons/randomoption/12concentrate.png",
  permittedGrades: [
    "normal",
    "advanced",
    "rare"
  ],
  variants: [
    {
      value: "+1",
      chance: 0.40
    },
    {
      value: "+2",
      chance: 0.25
    },
    {
      value: "+3",
      chance: 0.18
    },
    {
      value: "+4",
      chance: 0.12
    },
    {
      value: "+5",
      chance: 0.05
    }
  ]
},
    {
  id: "13",
  name: "황금알",
  nameKo: "황금알",
  rarity: "common",
  source: "Spawn",
  effect: "흡수될 시 {essence.png} +1~5",
  icon: "src/sprites/icons/randomoption/13jungsu.png",
  permittedGrades: [
    "normal",
    "advanced",
    "rare"
  ],
  variants: [
    {
      value: "+1",
      chance: 0.40
    },
    {
      value: "+2",
      chance: 0.25
    },
    {
      value: "+3",
      chance: 0.18
    },
    {
      value: "+4",
      chance: 0.12
    },
    {
      value: "+5",
      chance: 0.05
    }
  ]
},
    {
  id: "14",
  name: "통솔력",
  nameKo: "통솔력",
  rarity: "legend",
  source: "Promotion",
  effect: "최대 유닛수에 해당 유닛 미적용",
  icon: "src/sprites/icons/randomoption/14slotsplus.png",
  variants: [
    {
      value: "적용",
      chance: 1.0
    }
  ]
},
    {
  id: "15",
  name: "VIP 패스",
  nameKo: "VIP 패스",
  rarity: "legend",
  source: "Promotion",
  effect: "매 라운드 첫 스핀 비용 -20%",
  icon: "src/sprites/icons/randomoption/15spinbonus.png",
  variants: [
    {
      value: "-20%",
      chance: 1.0
    }
  ]
},
    {
  id: "16",
  name: "단골 손님",
  nameKo: "단골 손님",
  rarity: "rare",
  source: "Promotion",
  effect: "웨이브 생존 시 다음 상점 리롤 무료",
  icon: "src/sprites/icons/randomoption/16shopregular.png",
  variants: [
    {
      value: "무료",
      chance: 1.0
    }
  ]
},
    {
  id: "17",
  name: "환경 적응",
  nameKo: "환경 적응",
  rarity: "rare",
  source: "Promotion",
  effect: "{dist.png} / {spd.png} +15%",
  icon: "src/sprites/icons/randomoption/17terrain.png",
  variants: [
    {
      value: "+15%",
      chance: 1.0
    }
  ]
},
    {
  id: "18",
  name: "비상금",
  nameKo: "비상금",
  rarity: "common",
  source: "Spawn",
  effect: "흡수될 시 {gold.png} +50~250",
  icon: "src/sprites/icons/randomoption/18gold.png",
  permittedGrades: [
    "normal",
    "advanced",
    "rare"
  ],
  variants: [
    {
      value: "+50",
      chance: 0.40
    },
    {
      value: "+75",
      chance: 0.25
    },
    {
      value: "+100",
      chance: 0.18
    },
    {
      value: "+150",
      chance: 0.12
    },
    {
      value: "+250",
      chance: 0.05
    }
  ]
},
    {
  id: "19",
  name: "피해 복구",
  nameKo: "피해 복구",
  rarity: "rare",
  source: "Promotion",
  effect: "웨이브 패배시, 피해를 1만큼 회복",
  icon: "src/sprites/icons/randomoption/19health.png",
  variants: [
    {
      value: "+1",
      chance: 1.0
    }
  ]
},
    {
  id: "20",
  name: "결전의 날",
  nameKo: "결전의 날",
  rarity: "legend",
  source: "Both",
  effect: "심판 웨이브 전투시 {atk.png} +30~50%",
  icon: "src/sprites/icons/randomoption/20judgementprep.png",
  variants: [
    {
      value: "+30%",
      chance: 0.40
    },
    {
      value: "+35%",
      chance: 0.25
    },
    {
      value: "+40%",
      chance: 0.18
    },
    {
      value: "+45%",
      chance: 0.12
    },
    {
      value: "+50%",
      chance: 0.05
    }
  ]
},
    {
  id: "21",
  name: "보스 슬레이어",
  nameKo: "보스 슬레이어",
  rarity: "legend",
  source: "Both",
  effect: "보스 웨이브 전투시 {atk.png} +30~50%",
  icon: "src/sprites/icons/randomoption/21bossprep.png",
  variants: [
    {
      value: "+30%",
      chance: 0.40
    },
    {
      value: "+35%",
      chance: 0.25
    },
    {
      value: "+40%",
      chance: 0.18
    },
    {
      value: "+45%",
      chance: 0.12
    },
    {
      value: "+50%",
      chance: 0.05
    }
  ]
},
    {
  id: "22",
  name: "축적된 풍요",
  nameKo: "축적된 풍요",
  rarity: "rare",
  source: "Promotion",
  effect: "{essence.png} 10개 이상 보유 시, 웨이브 종료마다 {gold.png} +30~50",
  icon: "src/sprites/icons/randomoption/22savings.png",
  variants: [
    {
      value: "+30",
      chance: 0.40
    },
    {
      value: "+35",
      chance: 0.25
    },
    {
      value: "+40",
      chance: 0.18
    },
    {
      value: "+45",
      chance: 0.12
    },
    {
      value: "+50",
      chance: 0.05
    }
  ]
}
];

export function getRandomOption(id: string): RandomOption | undefined {
    for (const o of RANDOM_OPTIONS) {
        if (o.id === id) return o;
    }
    return undefined;
}

function pickWeighted<T extends { chance: number }>(items: T[], rng: RNG): T | undefined {
    if (!items || items.length === 0) return undefined;
    let total = 0;
    for (const it of items) {
        const w = Number(it.chance) || 1;
        if (w > 0) total += w;
    }
    if (total <= 0) return items[0];
    let r = rng() * total;
    for (const it of items) {
        const w = Number(it.chance) || 1;
        if (w > 0) {
            r -= w;
            if (r <= 0) return it;
        }
    }
    return items[0];
}

/** 基础权重 common=70 / rare=25 / legend=5（randomoption.lua L344-348） */
export const PICK_BY_RARITY_BASE_WEIGHTS: { [k: string]: number } = { common: 70, rare: 25, legend: 5 };

/** targetRank 2..5 的覆盖权重（randomoption.lua L350-358） */
export const PICK_BY_RARITY_RANK_WEIGHTS: { [rank: number]: { [k: string]: number } } = {
    2: { common: 60, rare: 38, legend: 2 },
    3: { common: 40, rare: 50, legend: 10 },
    4: { common: 20, rare: 60, legend: 20 },
    5: { common: 10, rare: 60, legend: 30 },
};

/** 按稀有度权重从池中挑一项（手工复刻 randomoption.lua L341-401） */
export function pickByRarity(pool: RandomOption[], rng?: RNG, targetRank?: number): RandomOption | undefined {
    if (!pool || pool.length === 0) return undefined;
    const rand = rng || Math.random;
    let rarityWeights: { [k: string]: number } = PICK_BY_RARITY_BASE_WEIGHTS;
    if (targetRank != null && PICK_BY_RARITY_RANK_WEIGHTS[targetRank]) {
        rarityWeights = PICK_BY_RARITY_RANK_WEIGHTS[targetRank];
    }
    const byRarity: { [k: string]: RandomOption[] } = {};
    const available: string[] = [];
    let totalWeight = 0;
    for (const opt of pool) {
        const r = String(opt.rarity || 'common').toLowerCase();
        if (!byRarity[r]) byRarity[r] = [];
        byRarity[r].push(opt);
    }
    for (const r in byRarity) {
        if (byRarity[r].length > 0 && rarityWeights[r]) {
            available.push(r);
            totalWeight += rarityWeights[r];
        }
    }
    if (totalWeight <= 0) return pool[Math.floor(rand() * pool.length)];
    let roll = rand() * totalWeight;
    let chosen = available[0];
    for (const r of available) {
        const w = rarityWeights[r];
        if (roll <= w) { chosen = r; break; }
        roll -= w;
    }
    const items = byRarity[chosen];
    return items[Math.floor(rand() * items.length)];
}

function makeRolled(opt: RandomOption, rng: RNG): RolledOption | null {
    const v = pickWeighted(opt.variants, rng);
    if (!v) return null;
    const variant: { value: string; dmgTaken?: string } = { value: v.value };
    if (v.dmgTaken != null) variant.dmgTaken = v.dmgTaken;
    return {
        id: opt.id, name: opt.name, rarity: opt.rarity, effect: opt.effect,
        source: opt.source, icon: opt.icon, variant,
    };
}

/**
 * 抽取一个随机选项（手工复刻 randomoption.lua L403-457）。
 * 兼容原版参数顺序陷阱：第一个参数可能是 grade 字符串（L403-410），此时 rng 视为缺省。
 * 原版依赖全局 _G.Tutorial 排除 12/13 号选项，此处无该全局，按“教程未运行”处理（L412-418）。
 */
export function rollForSpawn(rng?: RNG | string, grade?: string, targetRank?: number): RolledOption | null {
    let actualRng: RNG | undefined = (typeof rng === 'function') ? rng : undefined;
    let actualGrade: string | undefined = grade;
    if (typeof rng === 'string' && grade === undefined) {
        actualGrade = rng as string;
        actualRng = undefined;
    }
    const rand = actualRng || Math.random;
    let pool: RandomOption[] = [];
    for (const opt of RANDOM_OPTIONS) {
        const gradeOk = !opt.permittedGrades || (!!actualGrade && opt.permittedGrades.indexOf(actualGrade) >= 0);
        const sourceOk = targetRank != null
            ? (opt.source === 'Promotion' || opt.source === 'Both')
            : (opt.source !== 'Promotion');
        if (gradeOk && sourceOk) pool.push(opt);
    }
    if (pool.length === 0) {
        for (const opt of RANDOM_OPTIONS) pool.push(opt);
    }
    const opt = pickByRarity(pool, rand, targetRank);
    if (!opt) return null;
    return makeRolled(opt, rand);
}

/**
 * 排除指定 id 后抽取（手工复刻 randomoption.lua L485-566）。
 * exclude 兼容数组 ["01","02"] 与集合 { "01": true } 两种形式（normalizeExclude L485-499）。
 * 兼容参数顺序陷阱：第二个参数可能是 grade 字符串（L501-508）。
 */
export function rollForSpawnExcluding(
    exclude?: string[] | { [id: string]: boolean },
    rng?: RNG | string,
    grade?: string,
    targetRank?: number
): RolledOption | null {
    let actualRng: RNG | undefined = (typeof rng === 'function') ? rng : undefined;
    let actualGrade: string | undefined = grade;
    if (typeof rng === 'string' && grade === undefined) {
        actualGrade = rng as string;
        actualRng = undefined;
    }
    const rand = actualRng || Math.random;
    const ex: { [id: string]: boolean } = {};
    if (Array.isArray(exclude)) {
        for (const v of exclude) ex[String(v)] = true;
    } else if (exclude) {
        for (const k in exclude) { if (exclude[k]) ex[String(k)] = true; }
    }
    let pool: RandomOption[] = [];
    for (const opt of RANDOM_OPTIONS) {
        const idOk = !ex[String(opt.id)];
        const gradeOk = !opt.permittedGrades || (!!actualGrade && opt.permittedGrades.indexOf(actualGrade) >= 0);
        const sourceOk = targetRank != null
            ? (opt.source === 'Promotion' || opt.source === 'Both')
            : (opt.source !== 'Promotion');
        if (idOk && gradeOk && sourceOk) pool.push(opt);
    }
    if (pool.length === 0) {
        // 回退：忽略 grade，仍尊重 exclude 与 source（L531-545）
        for (const opt of RANDOM_OPTIONS) {
            const idOk = !ex[String(opt.id)];
            const sourceOk = targetRank != null
                ? (opt.source === 'Promotion' || opt.source === 'Both')
                : (opt.source !== 'Promotion');
            if (idOk && sourceOk) pool.push(opt);
        }
    }
    const opt = pickByRarity(pool, rand, targetRank);
    if (!opt) return null;
    return makeRolled(opt, rand);
}

/** 抽取 count 个（0..5，L568-575） */
export function rollList(count: number, rng?: RNG, grade?: string): RolledOption[] {
    const n = Math.max(0, Math.min(5, Math.floor(Number(count) || 0)));
    const out: RolledOption[] = [];
    for (let i = 0; i < n; i++) {
        const r = rollForSpawn(rng, grade);
        if (r) out.push(r);
    }
    return out;
}
