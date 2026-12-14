/**
 * StoneData —— 石头（Stone）定义表（纯数据 / 引擎无关，不 import 'cc'）。
 *
 * 忠实移植自 LÖVE 原型 src/game/stone.lua：
 *   - L4-75    M.defs（3 个石头）
 *   - L83-90   M.get(keyOrId)
 *   - L149-155 M.applySpawnEffect(stoneKey, defaultProbs)
 *
 * 品阶概率与 GAME_CONFIG.unitGrades.order 的 5 档一致：
 *   normal / advanced / rare / legendary / prism
 *
 * ── 补充：Stone 的另一半效果（不在 stone.lua，而在 main.lua）──────────────
 * 激活石头后「下一次 spin 免费 + 至少 1 条中奖线」：
 *   - main.lua L2244-2247：isStoneSpin 判定（stone 处于 fadein/active 阶段）。
 *     L2248 `if (not isStoneSpin) and (spinsLeft or 0) <= 0 then return false end`
 *     -> 石头 spin 不检查 spinsLeft 配额，即「免费」。
 *   - main.lua L2291-2293：`if not isStoneSpin then spinsLeft = ... - 1 end`
 *     -> 石头 spin 不消耗本波 spin 配额。
 *   - main.lua L2308-2313：`slot.forceWinOnce = true` 并用石头 probs 覆写
 *     constants.unitGrades.probabilities -> 保证「至少 1 条中奖线」并改品阶概率。
 *   - main.lua L4309 / L4534 / L5065 / L5234 等处：`freeSpinCredits = ... + 1`
 *     发放免费 spin 信用。
 * 本文件只描述数据；上述 spin 期效果由 Slot / Main 侧实现，此处仅存档说明。
 */

/** 与 GameConfig.ts 的 GradeKey 对齐（避免跨目录耦合，这里本地声明同一字面量联合） */
export type StoneGradeKey = 'normal' | 'advanced' | 'rare' | 'legendary' | 'prism';

export type SpawnProbabilities = Record<StoneGradeKey, number>;

export interface StoneQuestRequirement {
    /** 原型难度词：'하' / '중' / '상'（对齐 QuestData.ts 的 low/mid/high） */
    difficulty: string;
    questNumbers: number[];
}

export interface StoneEffect {
    type: 'unit_spawn_probability';
    probabilities: SpawnProbabilities;
}

export interface StoneDef {
    id: string;                 // '01' / '08' / '14'
    key: string;                // OriginStone / MileStone / BlessingStone
    name: string;               // Lua 的显示名
    icon: string;
    color: string;              // 中文色名（对应下方 glowColor）
    glowColor: number[];        // 0..1 RGBA（stone.lua L16/39/62）
    questRequirements: StoneQuestRequirement;
    effect: StoneEffect;
    desc: string;
}

/**
 * 3 个石头定义，逐字段对齐 stone.lua L4-75。
 * 各 probabilities 之和均为 1。
 */
export const STONES: StoneDef[] = [
    // stone.lua L5-28：하(低)难度任务 1/2/6/11，天蓝 aura
    {
        id: '01',
        key: 'OriginStone',
        name: '근원 스톤 (Origin Stone)',
        icon: 'src/sprites/icons/stoneicon/01Origin Stone.png',
        color: '天蓝',
        glowColor: [0.35, 0.75, 1.0, 1.0], // L16 sky-blue aura
        questRequirements: {
            difficulty: '하',
            questNumbers: [1, 2, 6, 11],    // L13
        },
        effect: {
            type: 'unit_spawn_probability',
            probabilities: {                 // L19-25
                normal: 0.60,
                advanced: 0.30,
                rare: 0.085,
                legendary: 0.01,
                prism: 0.005,
            },
        },
        desc: '유닛 스폰 확률이 변경됩니다: 일반 60%, 고급 30%, 희귀 8.5%, 전설 1%, 프리즘 0.5%', // L27
    },
    // stone.lua L29-51：중(中)难度任务 13-23，银白 aura
    {
        id: '08',
        key: 'MileStone',
        name: '마일 스톤 (MileStone)',
        icon: 'src/sprites/icons/stoneicon/08Milestone.png',
        color: '银白',
        glowColor: [0.8, 0.8, 0.8, 1.0],   // L39 silver/white aura
        questRequirements: {
            difficulty: '중',
            questNumbers: [13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23], // L37
        },
        effect: {
            type: 'unit_spawn_probability',
            probabilities: {                 // L42-48
                normal: 0.50,
                advanced: 0.35,
                rare: 0.135,
                legendary: 0.01,
                prism: 0.005,
            },
        },
        desc: '유닛 스폰 확률이 변경됩니다: 일반 50%, 고급 35%, 희귀 13.5%, 전설 1%, 프리즘 0.5%', // L50
    },
    // stone.lua L52-74：상(高)难度任务 24-28，金色 aura
    {
        id: '14',
        key: 'BlessingStone',
        name: '축복 스톤 (Blessing Stone)',
        icon: 'src/sprites/icons/stoneicon/14Blessing Stone.png',
        color: '金',
        glowColor: [1.0, 0.84, 0.0, 1.0],  // L62 gold aura
        questRequirements: {
            difficulty: '상',
            questNumbers: [24, 25, 26, 27, 28], // L60
        },
        effect: {
            type: 'unit_spawn_probability',
            probabilities: {                 // L65-71
                normal: 0.40,
                advanced: 0.40,
                rare: 0.165,
                legendary: 0.03,
                prism: 0.005,
            },
        },
        desc: '유닛 스폰 확률이 변경됩니다: 일반 40%, 고급 40%, 희귀 16.5%, 전설 3%, 프리즘 0.5%', // L73
    },
];

/**
 * 按 id 或 key 取石头定义。
 * Lua: M.get -> stone.lua L83-90（id == keyOrId or key == keyOrId）。
 */
export function getStone(idOrKey: string): StoneDef | undefined {
    return STONES.find(s => s.id === idOrKey || s.key === idOrKey);
}

/**
 * 应用石头对单位品阶概率的覆写。
 * Lua: M.applySpawnEffect -> stone.lua L149-155
 *   若 def.effect.type == 'unit_spawn_probability' 返回石头概率，否则返回 defaultProbs。
 */
export function applySpawnEffect(key: string, defaultProbs: SpawnProbabilities): SpawnProbabilities {
    const def = getStone(key);
    if (def && def.effect && def.effect.type === 'unit_spawn_probability') {
        return def.effect.probabilities;
    }
    return defaultProbs;
}

/**
 * 任务难度 -> 石头 key 的映射。
 * 难度词沿用 QuestData.ts 的约定：'하'->low / '중'->mid / '상'->high
 * （QuestData.ts L7-10、L94-95）。对应 stone.lua 的 questRequirements.difficulty。
 */
export type QuestDifficulty = 'low' | 'mid' | 'high';

export const QUEST_STONE_REQUIREMENTS: Record<QuestDifficulty, string> = {
    low: 'OriginStone',      // '하' -> OriginStone（stone.lua L12-13）
    mid: 'MileStone',        // '중' -> MileStone（stone.lua L35-37）
    high: 'BlessingStone',   // '상' -> BlessingStone（stone.lua L58-60）
};
