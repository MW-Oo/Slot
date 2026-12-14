/**
 * 游戏数据配置表（数据驱动）。
 * 忠实移植自 SlotBound 的 src/data/constants.lua（LÖVE 原型）。
 * 纯数据 / 纯 TS，不依赖 Cocos，可在 Node 下加载。
 * 颜色为 0..1 的 RGB(A) 分量（与 Lua 一致），Cocos 侧使用前需 *255。
 */

export type SymbolKey = 'W' | 'A' | 'S' | 'M' | 'H' | 'D';
export type GradeKey = 'normal' | 'advanced' | 'rare' | 'legendary' | 'prism';

export const GAME_CONFIG = {
    /** 设计虚拟分辨率（原型 640x360） */
    virtual: { W: 640, H: 360 },

    /** 配色（0..1 分量） */
    colors: {
        bg: [0.18, 0.13, 0.18] as number[],
        panel: [0.14, 0.16, 0.22] as number[],
        panelDark: [0.11, 0.12, 0.17] as number[],
        reelBg: [0.93, 0.90, 0.95] as number[],
        accent: [0.95, 0.77, 0.17] as number[],
        grid: [0.85, 0.88, 0.93] as number[],
        text: [0.92, 0.94, 0.97] as number[],
        subtle: [1, 1, 1, 0.2] as number[],
    },

    ui: {
        aspd: { displayScale: 20 },
        labels: { maxAbsorbText: 'MAX' },
    },

    /** 老虎机 */
    slot: {
        symbols: ['W', 'A', 'S', 'M', 'H', 'D'] as SymbolKey[],
        joker: 'Joker' as const,
        /** 每个格子的符号权重（内部会归一化） */
        weights: {
            W: 0.20, // Warrior 战士
            A: 0.20, // Archer 弓箭手
            S: 0.20, // Spear 长矛
            M: 0.15, // Mage 法师
            H: 0.15, // Horse 骑兵
            D: 0.10, // Duelist 决斗者
        } as Record<SymbolKey, number>,
        /** 强制保底：0 = 关闭（生产默认） */
        forceWinProb: 0.0,
        winSuppressProb: 0.0,
        /** 胜利档位（按连线数） */
        winTiers: [
            { lines: 5, key: 'jackpot', labelKo: '잭팟!', labelEn: 'Jackpot!' },
            { lines: 4, key: 'overdrive', labelKo: '폭주!', labelEn: 'Overdrive!' },
            { lines: 3, key: 'burst', labelKo: '폭발!', labelEn: 'Burst!' },
        ],
        jokerChance: 0.0, // 单格出 Joker 的基准概率（0..0.05）
    },

    /** 单位品阶 */
    unitGrades: {
        order: ['normal', 'advanced', 'rare', 'legendary', 'prism'] as GradeKey[],
        probabilities: {
            normal: 1.0, advanced: 0.0, rare: 0.0, legendary: 0.0, prism: 0.0,
        } as Record<GradeKey, number>,
        labels: {
            normal: '일반', advanced: '고급', rare: '희귀', legendary: '전설', prism: '프리즘',
        } as Record<GradeKey, string>,
        colors: {
            normal: [1, 1, 1, 1],
            advanced: [0.6, 0.85, 0.65, 1],
            rare: [0.6, 0.75, 1.0, 1],
            legendary: [1.0, 0.65, 0.25, 1],
            prism: [0.8, 0.4, 1.0, 1],
        } as Record<GradeKey, number[]>,
    },

    /** 经济 */
    economy: {
        spins: {
            freePerWave: 3,
            paidStartCost: 100,
            paidCostStep: 50,
            paidMaxPerWave: 3,
            refundOnFail: 0,
            /** 每波总旋转配额（原版 spinsLeft，main.lua L1396/3437/4828） */
            spinsPerWave: 6,
            /** nudge 未中时下一旋减价（原版 main.lua L2178/L3199-3203 硬编码 50，需局外升级 slotnudge） */
            nudgeMissDiscount: 50,
            /** EntropySpoon 核心：spin 失败后自动免费重转概率（原版 main.lua L4530-4536 硬编码 10%） */
            entropySpoonRerollChance: 0.1,
        },
        wave: {
            baseClear: 100,
            fastClearBonusMax: 20,
            fastClearTime: 20.0,
            survivalBonusMax: 10,
            condolenceOnFail: 10,
            /** 每波固定额外金币（main.lua L4313-4318） */
            perWaveFixedGold: 400,
        },
        startGold: 450,
        startJungsu: 0,
        baseHP: 5,
        maxUnits: 5,
        tacticalInterest: { goldPerStep: 100, bonusPerStep: 10, maxBonusDefault: 0 },
        jungsu: { perWave: 1, bossWaveBonus: 5, judgementWaveBonus: 3, jackpotBonus: 2 },
        first3GuaranteeSpins: 3,
        /** 难度 → 通关波次（main.lua getVictoryClearWaveForDifficulty L5917） */
        victoryWaves: { 1: 10, 2: 20, 3: 30 },
        /** 源石闸门奖励（main.lua awardOriginiteForGate L5927-5968） */
        originite: {
            /** stage 1..8 倍率（ORIGINITE_STAGE_MULTIPLIERS） */
            stageMultipliers: [1, 2, 4, 6, 9, 13, 18, 24],
            /** difficulty 1..3 倍率（ORIGINITE_DIFFICULTY_MULTIPLIERS） */
            difficultyMultipliers: [1, 2, 3],
        },
    },

    /** 战力公式 Power = 100 * (HP/HP0)^alpha * (DPS/DPS0)^beta */
    power: {
        alpha: 0.6,
        beta: 0.8,
        betaAtk: 0.70,
        betaASPD: 1.10,
        aspdTau: 0.08,
        baseline: { HP0: 70, ATK0: 9, ASPD0: 1.5 },
        absorb: {
            hpPerPower: 0.30,
            atkPerPower: 0.09,
            aspdPerPower: 0.035,
            gaugePerPower: 0.0045,
            equalize: { enabled: true, powerPerPower: 0.60, bonusByVictim: {} },
        },
    },

    /** 进化 / 晋升 */
    evolution: {
        rankThresholds: {
            normal: { 2: 5, 3: 12 },
            advanced: { 2: 6, 3: 14 },
            rare: { 2: 8, 3: 18 },
            legendary: { 2: 10, 3: 20 },
            prism: { 2: 16, 3: 28 },
        },
        maxRankByGrade: {
            normal: 3, advanced: 3, rare: 3, legendary: 3, prism: 3,
        } as Record<GradeKey, number>,
        baseDeltaPWR: { base: 58, scaleByAbsorber: 0.12 },
        aspdGrowth: { internalScale: 0.35, displayDeltaMul: 8.0, maxDeltaPerAbsorb: 1.20, maxDeltaRel: 0.35 },
        maxTierBonus: 1.25,
        /** 吸收等级对 HP/ATK/ASPD 的乘区 */
        getAbsorbLvMultipliers: (absorbLv: number) => {
            const lv = Math.max(0, Math.floor(Number(absorbLv) || 0));
            return { atk: 1.0 + 0.010 * lv, aspd: 1.0 + 0.005 * lv, hp: 1.0 + 0.015 * lv };
        },
        /** 各职业晋升 PWR 加成 */
        classBonus: { W: 0.35, A: 0.35, S: 0.30, M: 0.40, H: 0.30, D: 0.35 },
        /** 各品阶 Rank1->Rank3 的目标 PWR 倍率 */
        rankMultipliers: {
            normal: { 1: 1.0, 2: 2.2, 3: 4.8 },
            advanced: { 1: 1.0, 2: 2.7, 3: 6.0 },
            rare: { 1: 1.0, 2: 3.1, 3: 7.2 },
            legendary: { 1: 1.0, 2: 3.6, 3: 9.5 },
            prism: { 1: 1.0, 2: 4.2, 3: 12.8 },
        },
        /** MAX 阶每次吸收对应职业的即时成长 */
        maxTier: {
            rates: { W: { hp: 0.05 }, S: { atk: 0.04 }, A: { aspd: 0.03 } },
            mins: { hp: 6, atk: 3, aspd: 0.10 },
        },
    },
} as const;

export type GameConfigType = typeof GAME_CONFIG;
