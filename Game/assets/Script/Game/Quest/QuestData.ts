/**
 * QuestData —— 任务数据定义（数据驱动）。
 *
 * 忠实移植自 LÖVE 原型 src/game/quest.lua（任务主文件）与 src/game/stone.lua（石头需求）。
 * 纯数据 / 纯 TS，不依赖 Cocos，可在 Node 下直接加载（供测试）。
 *
 * 难度映射（对齐原型韩国难度词）：
 *   '하' (下)  -> 'low'
 *   '중' (中)  -> 'mid'
 *   '상' (上)  -> 'high'
 *
 * 石头需求（对齐 stone.lua 的 questRequirements）：
 *   OriginStone   -> 难度 '하'，任务 {1,2,6,11}
 *   MileStone     -> 难度 '중'，任务 {13..23}
 *   BlessingStone -> 难度 '상'，任务 {24..28}
 *
 * appearanceCondition 仅以 `state:any` 为输入，不依赖任何外部模块（原型里个别条件
 * 用 require 拉 UI 模块，重制版改为从 state 读取对应字段，保持 Node 可跑）。
 */

export type QuestDifficulty = 'low' | 'mid' | 'high';

export type QuestObjectiveType =
    | 'round_spin_count'
    | 'total_spin_count'
    | 'essence_count'
    | 'same_unit_count'
    | 'unique_unit_count'
    | 'total_absorb_count'
    | 'units_with_absorb_count'
    | 'max_imprint_count'
    | 'max_rank_count'
    | 'wave_deaths_le_1'
    | 'win_with_one_survivor'
    | 'absorber_unique_symbols_3'
    | 'normal_units_only_waves'
    | 'no_absorb_waves'
    | 'no_nudge_waves'
    | 'no_shop_waves'
    | 'no_item_waves'
    | 'ranged_units_only'
    | 'win_with_5_or_fewer_units'
    | 'clutch_win'
    | 'reach_wave_10_no_3_star'
    | 'advanced_promotion'
    | 'win_with_1_hp'
    | 'normal_units_only_judgement'
    | 'win_with_one_4_star'
    | 'win_with_3_or_fewer_units';

export interface QuestReward {
    coins: number;
    spins?: number;
    markId?: string;
    stoneKey?: string;
}

export interface QuestDef {
    number: number;
    difficulty: QuestDifficulty;
    name: string;
    desc: string;
    objective: { type: QuestObjectiveType; target: number };
    reward: QuestReward;
    appearanceCondition?: (state: any) => boolean;
}

/** 石头 -> 需求任务号（严格对齐 stone.lua 的 questRequirements.questNumbers） */
const STONE_QUESTS: Record<string, number[]> = {
    OriginStone: [1, 2, 6, 11],
    MileStone: [13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23],
    BlessingStone: [24, 25, 26, 27, 28],
};

function noActive(state: any, ...nums: number[]): boolean {
    const active: number[] = state?.activeQuests ?? [];
    return !nums.some((n) => active.indexOf(n) !== -1);
}

interface DefInput {
    number: number;
    difficulty: QuestDifficulty;
    id: string;
    name: string;
    desc: string;
    objType: QuestObjectiveType;
    target: number;
    coins: number;
    spins?: number;
    appearanceCondition?: (state: any) => boolean;
}

function def(d: DefInput): QuestDef {
    const stoneKey =
        d.difficulty === 'low' ? 'OriginStone' : d.difficulty === 'mid' ? 'MileStone' : 'BlessingStone';
    const reward: QuestReward = { coins: d.coins };
    if (d.spins !== undefined) reward.spins = d.spins;
    reward.markId = d.id;
    reward.stoneKey = stoneKey;
    return {
        number: d.number,
        difficulty: d.difficulty,
        name: d.name,
        desc: d.desc,
        objective: { type: d.objType, target: d.target },
        reward,
        appearanceCondition: d.appearanceCondition,
    };
}

// ============================================================================
//  하 (low)
// ============================================================================
const low: QuestDef[] = [
    def({
        number: 1, difficulty: 'low', id: 'spin_6_in_one_round',
        name: 'Spin 6 Times in One Round',  // 한 라운드에 스핀 6회 사용
        desc: '한 라운드에서 슬롯머신 스핀을 6번 할시',
        objType: 'round_spin_count', target: 6, coins: 60, spins: 1,
    }),
    def({
        number: 2, difficulty: 'low', id: 'spin_20_total',
        name: 'Spin the Slot Machine 20 Times',  // 슬롯머신 총 20회 스핀
        desc: '슬롯머신의 스핀을 총 20번 할시',
        objType: 'total_spin_count', target: 20, coins: 80, spins: 1,
        appearanceCondition: (s) => noActive(s, 13, 24),
    }),
    def({
        number: 3, difficulty: 'low', id: 'essence_15_total',
        name: 'Reach 15 Essence',  // 정수 15 이상 달성
        desc: '보유 정수가 15개 이상을 달성할 경우',
        objType: 'essence_count', target: 15, coins: 50,
        appearanceCondition: (s) => (s?.essence ?? 0) <= 5,
    }),
    def({
        number: 4, difficulty: 'low', id: 'same_unit_4',
        name: 'Own 4 of the Same Unit',  // 동일 유닛 4명 소유
        desc: '똑같은 종류의 심볼의 유닛이 4명이나 그 이상을 보유시',
        objType: 'same_unit_count', target: 4, coins: 50,
        appearanceCondition: (s) => (s?.maxSameCount ?? 0) <= 3,
    }),
    def({
        number: 5, difficulty: 'low', id: 'unique_unit_4',
        name: 'Own 4 Different Unit Types',  // 서로 다른 4종 유닛 소유
        desc: '다른 종류 심볼의 유닛이 4명이나 그 이상을 보유시',
        objType: 'unique_unit_count', target: 4, coins: 50,
        appearanceCondition: (s) => (s?.uniqueCount ?? 0) <= 3,
    }),
    def({
        number: 6, difficulty: 'low', id: 'absorb_5',
        name: 'Absorb 5 Times',  // 흡수 5회 달성
        desc: '흡수를 5회나 그 이상 달성시',
        objType: 'total_absorb_count', target: 5, coins: 70, spins: 1,
        appearanceCondition: (s) => {
            const w = s?.wave ?? 1;
            return w >= 1 && w <= 10;
        },
    }),
    def({
        number: 7, difficulty: 'low', id: '3_units_absorbed_once',
        name: 'Absorb at Least Once into 3 Different Units',  // 3명의 유닛에 각각 흡수 1회 이상
        desc: '3명의 유닛에 각각 흡수를 1회 혹은 그 이상을 할시',
        objType: 'units_with_absorb_count', target: 3, coins: 60,
    }),
    def({
        number: 8, difficulty: 'low', id: 'unit_with_3_imprints',
        name: 'Own a Unit with 3+ Imprints',  // 각인 3개 이상 장착 유닛 보유
        desc: '각인을 3개 이상 장착한 유닛을 보유시',
        objType: 'max_imprint_count', target: 1, coins: 60,
        appearanceCondition: (s) => (s?.maxImprintCount ?? 0) < 2,
    }),
    def({
        number: 9, difficulty: 'low', id: 'rank_up_to_2',
        name: 'Promote a Unit to 2-Star',  // 1성 유닛을 2성까지 성장
        desc: '2성으로 승급된 유닛 보유시',
        objType: 'max_rank_count', target: 1, coins: 70,
        appearanceCondition: (s) => {
            const w = s?.wave ?? 1;
            return w >= 1 && w <= 10;
        },
    }),
    def({
        number: 10, difficulty: 'low', id: 'wave_death_limit_1',
        name: 'Lose 1 or Fewer Units in a Wave',  // 한 웨이브간 전투에서 1명 이하 사망
        desc: '전투시 1명 이하로 사망 했을 경우',
        objType: 'wave_deaths_le_1', target: 1, coins: 80,
        appearanceCondition: (s) => (s?.wave ?? 1) > 10,
    }),
    def({
        number: 11, difficulty: 'low', id: 'win_with_last_unit',
        name: 'Win with Only 1 Unit Remaining',  // 마지막 유닛 1명 남은채로 승리
        desc: '전투시 1명만 남은채로 승리시',
        objType: 'win_with_one_survivor', target: 1, coins: 90,
        appearanceCondition: (s) => (s?.wave ?? 1) >= 3,
    }),
    def({
        number: 12, difficulty: 'low', id: 'absorb_3_unique_symbols',
        name: 'Absorb 3 Different Unit Types into One Unit',  // 서로 다른 3종의 유닛을 1명의 유닛에게 흡수
        desc: '종류가 다른 심볼의 3명의 유닛들 1명의 유닛에게 흡수시',
        objType: 'absorber_unique_symbols_3', target: 1, coins: 70, spins: 1,
    }),
];

// ============================================================================
//  중 (mid)
// ============================================================================
const mid: QuestDef[] = [
    def({
        number: 13, difficulty: 'mid', id: 'spin_35_total',
        name: 'Spin the Slot Machine 35 Times',  // 슬롯머신 35회 스핀
        desc: '슬롯머신의 스핀을 총 35번 할시',
        objType: 'total_spin_count', target: 35, coins: 150, spins: 2,
        appearanceCondition: (s) => noActive(s, 2, 24),
    }),
    def({
        number: 14, difficulty: 'mid', id: 'normal_units_only_5_waves',
        name: 'Use Only Normal Units for 5 Waves',  // 5 웨이브 동안 일반 유닛만 사용
        desc: '5웨이브 동안 일반 유닛만 사용 할 시',
        objType: 'normal_units_only_waves', target: 5, coins: 160,
        appearanceCondition: (s) => (s?.wave ?? 1) === 1,
    }),
    def({
        number: 15, difficulty: 'mid', id: 'no_absorb_5_waves',
        name: 'Survive 5 Waves Without Absorbing',  // 흡수 없이 5 웨이브 생존
        desc: '5 웨이브 동안 흡수를 안할시',
        objType: 'no_absorb_waves', target: 5, coins: 160,
    }),
    def({
        number: 16, difficulty: 'mid', id: 'no_nudge_5_waves',
        name: 'Don\'t Use Nudge for 5 Waves',  // 5 웨이브 동안 넛지 미사용
        desc: '5 웨이브 동안 넛지를 안 사용할시',
        objType: 'no_nudge_waves', target: 5, coins: 170, spins: 2,
        // 原型 require('src.ui.upgrade').getNudgeEnabled()；重制版改为从 state 读取
        appearanceCondition: (s) => (s?.nudgeEnabled ?? true) === true,
    }),
    def({
        number: 17, difficulty: 'mid', id: 'advanced_promotion',
        name: 'Promote a Unit Using Only Advanced+ Units',  // 고급 이상 유닛만 흡수하여 유닛 승급
        desc: '고급 이상 유닛만 흡수하여 승급시',
        objType: 'advanced_promotion', target: 1, coins: 180,
    }),
    def({
        number: 18, difficulty: 'mid', id: 'no_shop_5_waves',
        name: 'Don\'t Use the Shop for 5 Waves',  // 5 웨이브 동안 상점 미사용
        desc: '5 웨이브 동안 상점 미사용시',
        objType: 'no_shop_waves', target: 5, coins: 160, spins: 1,
        appearanceCondition: (s) => (s?.wave ?? 1) > 3,
    }),
    def({
        number: 19, difficulty: 'mid', id: 'no_item_5_waves',
        name: 'Don\'t Use Items for 5 Waves',  // 5 웨이브 동안 아이템 미사용
        desc: '5 웨이브 동안 아이템 미사용시',
        objType: 'no_item_waves', target: 5, coins: 170,
        // 原型需读取 ui._legacyPurchased；重制版默认可接（偏差详见交付报告）
        appearanceCondition: (s) => (s?.itemsUsed ?? false) === false,
    }),
    def({
        number: 20, difficulty: 'mid', id: 'ranged_units_only',
        name: 'Keep Only Ranged Units',  // 원거리 유닛만 유지
        desc: '전장에 원거리 유닛만 있을 경우',
        objType: 'ranged_units_only', target: 1, coins: 200,
        appearanceCondition: (s) => {
            const bf = s?.battlefield;
            if (!bf || !Array.isArray(bf.rosterUnits)) return false;
            for (const a of bf.rosterUnits) {
                const role = a?.role ?? a?.base?.role;
                const dist = a?.distance ?? a?.base?.distance ?? 0;
                const isRanged = role === 'archer' || role === 'mage' || dist >= 100;
                if (!isRanged) return true; // 存在近战 -> 不可接（仅远程才可接）
            }
            return false;
        },
    }),
    def({
        number: 21, difficulty: 'mid', id: 'win_with_5_or_fewer_units',
        name: 'Win with 5 or Fewer Units',  // 유닛 5명 이하로 승리
        desc: '유닛 5명 이하로 승리시',
        objType: 'win_with_5_or_fewer_units', target: 1, coins: 180, spins: 2,
        appearanceCondition: (s) => (s?.wave ?? 1) > 5,
    }),
    def({
        number: 22, difficulty: 'mid', id: 'clutch_win',
        name: 'Win a Spin in the Last 2 Seconds Before Battle',  // 전투 시작 직전 스핀으로 당첨 만들기
        desc: '웨이브 카운터 전투 시작 2초전에 슬롯머신 스핀 돌렸는데 당첨될시',
        objType: 'clutch_win', target: 1, coins: 200,
    }),
    def({
        number: 23, difficulty: 'mid', id: 'reach_wave_10_no_3_star',
        name: 'Reach Wave 10 Without Any 3-Star Units',  // 3성 유닛 없이 10 웨이브 도달
        desc: '3성 유닛 없이 10 웨이브 도달시',
        objType: 'reach_wave_10_no_3_star', target: 10, coins: 190, spins: 2,
        appearanceCondition: (s) => (s?.wave ?? 1) === 1,
    }),
];

// ============================================================================
//  상 (high)
// ============================================================================
const high: QuestDef[] = [
    def({
        number: 24, difficulty: 'high', id: 'spin_60_total',
        name: 'Spin the Slot Machine 60 Times',  // 슬롯머신 60회 스핀
        desc: '슬롯머신의 스핀을 총 60번 할시',
        objType: 'total_spin_count', target: 60, coins: 300, spins: 3,
        appearanceCondition: (s) => noActive(s, 2, 13),
    }),
    def({
        number: 25, difficulty: 'high', id: 'win_with_1_hp',
        name: 'Win a Wave with 1 HP',  // 체력 1 로 웨이브 승리
        desc: '체력이 1인 상태로 웨이브를 승리하거나 체력을 1만 남기고 웨이브 승리시',
        objType: 'win_with_1_hp', target: 1, coins: 320, spins: 3,
    }),
    def({
        number: 26, difficulty: 'high', id: 'normal_units_only_judgement',
        name: 'Clear a Judgment Wave with Only Normal Units',  // 일반 유닛만으로 심판 웨이브 클리어
        desc: '일반 희귀도 유닛만으로 심판 웨이브 클리어시',
        objType: 'normal_units_only_judgement', target: 1, coins: 350, spins: 3,
        appearanceCondition: (s) => (s?.wave ?? 1) === 1,
    }),
    def({
        number: 27, difficulty: 'high', id: 'win_with_one_4_star',
        name: 'Win a Wave with a Single 4-Star+ Unit',  // 4성 이상 유닛 1명만으로 웨이브 승리
        desc: '전장에 4성 이상 유닛 1명만으로 웨이브 승리시',
        objType: 'win_with_one_4_star', target: 1, coins: 400, spins: 4,
        appearanceCondition: (s) => {
            if (!s || (s?.wave ?? 1) > 15) return false;
            const bf = s?.battlefield;
            if (bf && Array.isArray(bf.rosterUnits)) {
                for (const u of bf.rosterUnits) {
                    if ((u?.rank ?? 1) >= 4) return true;
                }
            }
            return false;
        },
    }),
    def({
        number: 28, difficulty: 'high', id: 'win_with_3_or_fewer_units',
        name: 'Win with 3 or Fewer Units',  // 유닛 3명 이하로 승리
        desc: '유닛 3명 이하로 승리시',
        objType: 'win_with_3_or_fewer_units', target: 1, coins: 500, spins: 5,
        appearanceCondition: (s) => (s?.wave ?? 1) > 5,
    }),
];

export const byDifficulty: Record<QuestDifficulty, QuestDef[]> = { low, mid, high };

/** 全部任务（扁平，便于遍历/持久化） */
export const allQuests: QuestDef[] = [...low, ...mid, ...high];

const byNumber: Map<number, QuestDef> = new Map(allQuests.map((q) => [q.number, q]));

export function getQuest(number: number): QuestDef | undefined {
    return byNumber.get(number);
}

/** 对齐 stone.lua 的 questRequirements.questNumbers；未知石头返回空数组 */
export function questForStone(stoneKey: string): number[] {
    const list = STONE_QUESTS[stoneKey];
    return list ? list.slice() : [];
}
