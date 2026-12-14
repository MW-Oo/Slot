/**
 * UnitData —— 单位 / 敌人 / 波次数据表（纯数据 / 引擎无关，不 import 'cc'）。
 *
 * 忠实移植自 LÖVE 原型：
 *   - src/game/battlefield.lua  L5289-5309（友方预设 allyPresets）
 *   - src/game/battlefield.lua  L5310-5391（敌方预设 enemyPresets）
 *   - src/game/battlefield.lua  L5393-5406（Howl Orc 运行时覆写）
 *   - src/game/battlefield.lua  L5891-5958（Stage 2 / difficulty 1 波次）
 *   - src/game/battlefield.lua  L5960-6019（Stage 1 / difficulty 1 Easy 波次）
 *   - src/game/battlefield.lua  L6021-6256（Stage 1 / difficulty 2 Normal 波次）
 *   - src/game/battlefield.lua  L6258-6439（Stage 1 / difficulty 3 Hard 波次）
 *   - src/game/battlefield.lua  L7113-7124（boss / judgement / sudden-death 判定）
 *   - src/game/battlefield.lua  L1513-1516、L11049-11050（站位）
 *   - src/ui/config.lua         L3380-3384（difficultyMaxWaves）
 *   - src/data/assets.lua       L346-351（动画帧）
 *
 * 说明：battlefield.lua 的波次用 `composition({kind, n}, ...)` 展开成「扁平 kind 数组」，
 * 这里统一存成 `{kind, n}[]` 组合；`expandWaveComposition()` 可还原成扁平 kind 数组。
 * 含随机 options 的波，原版用 `options[rnd(1, #options)]` 均匀抽一个（battlefield.lua
 * L6015-6017 / L6143-6145 / L6435-6437 等），本表把每个 option 都保留成一个 WaveVariant。
 *
 * 注意（battlefield.lua L6148-6255）：Stage1/difficulty2 里还有第二段 W1-20 的波次表，
 * 但它位于 `if waveId >= 1 and waveId <= 20 then ... end`（L6036-6146）之后，而该块内
 * W1-20 的每条分支都已 return，因此第二段为不可达的死代码。这里以真正生效的 L6036-6146
 * 为准，不移植死代码。
 */

import { RNG } from '../../Utils/RNG';

// ============================================================================
// 友方预设（battlefield.lua L5289-5309）
// ============================================================================

export interface AllyPreset {
    sym: string;        // 符号 W/A/S/M/H/D（对齐 SymbolKey）
    HP: number;
    DMG: number;
    distance: number;
    atkPeriod: number;  // 攻击周期（秒）= 1 / ASPD
    speed: number;
    role: string;       // warrior / archer / spear
}

/** 6 个职业预设；字段与 battlefield.lua L5294-5303 逐一对应。 */
export const ALLY_PRESETS: AllyPreset[] = [
    // L5294：전사 √(70×9×1.5)=30.7
    { sym: 'W', HP: 70,  DMG: 9,  distance: 50,  atkPeriod: 1 / 1.5,   speed: 55, role: 'warrior' },
    // L5295：궁수（Lua 值 dmg=8，注释里的 10 仅为旧稿）
    { sym: 'A', HP: 40,  DMG: 8,  distance: 150, atkPeriod: 1 / 1.3,   speed: 45, role: 'archer' },
    // L5296：창병
    { sym: 'S', HP: 65,  DMG: 12, distance: 55,  atkPeriod: 1 / 1.25,  speed: 40, role: 'spear' },
    // L5299：메이지（ASPD≈1.135，复用 archer 远程 AI）
    { sym: 'M', HP: 55,  DMG: 17, distance: 140, atkPeriod: 1 / 1.135, speed: 45, role: 'archer' },
    // L5301：기병（临时数值，近战 warrior）
    { sym: 'H', HP: 90,  DMG: 17, distance: 55,  atkPeriod: 1 / 1.135, speed: 70, role: 'warrior' },
    // L5303：결투사
    { sym: 'D', HP: 120, DMG: 23, distance: 60,  atkPeriod: 1 / 1.20,  speed: 55, role: 'warrior' },
];

// ============================================================================
// 敌方预设（battlefield.lua L5310-5391 + L5393-5406 覆写）
// ============================================================================

export interface EnemyPreset {
    kind: string;
    hp: number;
    dmg: number;
    atkPeriod: number;
    distance?: number;
    speed?: number;
    isBoss?: boolean;
    passThrough?: boolean;
    displayName?: string;  // Lua 的 nameKo（韩文显示名）
    fixedPower?: number;   // 部分敌人写了固定 PWR（L5350/5354/5358/5362/5366）
}

/**
 * 敌方预设。全部取英文 kind（去掉原型里的韩文别名 / 拼写别名键）。
 * 'GoblinTheif'(L5316) 为历史拼写，等价于 'GoblinThief'(L5317)，波次表统一用正确拼写。
 */
export const ENEMY_PRESETS: EnemyPreset[] = [
    // L5314 MiniGoblin 皮肤
    { kind: 'Goblin',          hp: 45,   dmg: 6,  distance: 50,  atkPeriod: 0.85,    speed: 50, displayName: '고블린' },
    // L5317 GoblinThief（L5316 另有误拼 GoblinTheif）
    { kind: 'GoblinThief',     hp: 55,   dmg: 10, distance: 45,  atkPeriod: 0.62,    speed: 60, displayName: '고블린 도적' },
    // L5319
    { kind: 'Orc',             hp: 220,  dmg: 13, distance: 55,  atkPeriod: 0.95,    speed: 35, displayName: '오크' },
    // L5321
    { kind: 'Orc Axe Raider',  hp: 150,  dmg: 15, distance: 120, atkPeriod: 0.92,    speed: 42, displayName: '오크 습격자' },
    // L5324
    { kind: 'Orc Veteran',     hp: 4100, dmg: 33, distance: 60,  atkPeriod: 0.88,    speed: 40, displayName: '정예 오크' },
    // L5328
    { kind: 'Charge Orc',      hp: 360,  dmg: 18, distance: 55,  atkPeriod: 0.82,    speed: 48, displayName: '돌격 오크' },
    // L5332
    { kind: 'Orc War Chief',   hp: 1250, dmg: 30, distance: 60,  atkPeriod: 0.85,    speed: 42, displayName: '오크 족장' },
    // L5335
    { kind: 'Wolf',            hp: 60,   dmg: 7,  distance: 55,  atkPeriod: 0.78,    speed: 80, displayName: '늑대' },
    // L5338
    { kind: 'Eye Crawler',     hp: 70,   dmg: 7,  distance: 50,  atkPeriod: 2 / 3,   speed: 58, displayName: '눈알벌레' },
    // L5342：不攻击，穿过友军直冲基地
    { kind: 'Eye Bat',         hp: 55,   dmg: 0,  distance: 0,   atkPeriod: 1.0,     speed: 90, passThrough: true, displayName: '눈알박쥐' },
    // L5346
    { kind: 'Observer',        hp: 120,  dmg: 16, distance: 180, atkPeriod: 5 / 6,   speed: 36, displayName: '감시자' },
    // L5350
    { kind: 'Gazer',           hp: 560,  dmg: 13, distance: 130, atkPeriod: 10 / 9,  speed: 28, fixedPower: 440,  displayName: '응시자' },
    // L5354
    { kind: 'Stinger Bat',     hp: 55,   dmg: 9,  distance: 70,  atkPeriod: 2 / 3,   speed: 82, passThrough: true, fixedPower: 120, displayName: '독침박쥐' },
    // L5358
    { kind: 'Deceiver',        hp: 260,  dmg: 26, distance: 55,  atkPeriod: 20 / 34, speed: 68, fixedPower: 500,  displayName: '기만자' },
    // L5362
    { kind: 'Cave Brute',      hp: 2200, dmg: 22, distance: 60,  atkPeriod: 20 / 17, speed: 22, fixedPower: 1200, displayName: '동굴괴수' },
    // L5366 Stage2 W10 Boss
    { kind: 'Beholder',        hp: 4200, dmg: 23, distance: 160, atkPeriod: 20 / 21, speed: 24, isBoss: true, fixedPower: 1600, displayName: '백안왕' },
    // L5370
    { kind: 'Goblin Rider',    hp: 260,  dmg: 21, distance: 55,  atkPeriod: 0.78,    speed: 78, displayName: '고블린 라이더' },
    // L5373
    { kind: 'Warg Orc',        hp: 360,  dmg: 30, distance: 55,  atkPeriod: 0.80,    speed: 72, displayName: '워그 오크' },
    // L5376 W10 Boss
    { kind: 'Grimwolf Orc',    hp: 1900, dmg: 20, distance: 75,  atkPeriod: 20 / 21, speed: 32, isBoss: true, displayName: '그림울프 오크' },
    // L5382 原预设 hp=8100/dmg=33/atkPeriod=0.90；
    // L5393-5406 对所有满足该条件的 Boss 运行时覆写为 hp=4800 / dmg=26 / atkPeriod=10/11。
    { kind: 'Howl Orc',        hp: 4800, dmg: 26, distance: 70,  atkPeriod: 10 / 11, speed: 33, isBoss: true, displayName: '하울 오크' },
    // L5385 W30 Boss
    { kind: 'Orc Arch Shaman', hp: 11000, dmg: 34, distance: 160, atkPeriod: 10 / 11, speed: 24, isBoss: true, displayName: '오크 대주술사' },
    // L5389
    { kind: 'Orc Berserker',   hp: 1200, dmg: 30, distance: 100, atkPeriod: 0.75,    speed: 52, displayName: '오크 광전사' },
];

// ============================================================================
// 战场站位（battlefield.lua L1513-1516、L11049-11050）
// ============================================================================

export const BATTLE_LAYOUT = {
    GROUND_TOP_FRACTION: 0.45,     // L1513
    GROUND_BOTTOM_FRACTION: 0.97,  // L1514
    ALLY_MIN_X_FRACTION: 0.02,     // L1515
    ALLY_MAX_X_FRACTION: 0.46,     // L1516
    ENEMY_MIN_X_FRACTION: 0.78,    // L11049（area.w * 0.78）
    ENEMY_MAX_X_FRACTION: 0.92,    // L11050（area.w * 0.92）
};

// ============================================================================
// 动画帧（src/data/assets.lua L346-351，MiniSwordMan 基准）
// ============================================================================

export interface AnimFrames {
    row: number;
    frames: number;
    speed: number;
    loop: boolean;
}

export const ANIM_FRAMES: Record<string, AnimFrames> = {
    idle:   { row: 1, frames: 4, speed: 0.15, loop: true },   // L346
    walk:   { row: 2, frames: 6, speed: 0.10, loop: true },   // L347
    jump:   { row: 3, frames: 3, speed: 0.12, loop: false },  // L348
    attack: { row: 4, frames: 6, speed: 0.08, loop: false },  // L349
    hit:    { row: 5, frames: 3, speed: 0.12, loop: false },  // L350
    death:  { row: 6, frames: 4, speed: 0.15, loop: false },  // L351
};

// ============================================================================
// 波次组合表（stage × difficulty × waveId -> 若干 option）
// ============================================================================

/** 一个敌人分组，等价于 Lua composition() 的一个 { kind, n } 参数 */
export interface WaveGroup {
    kind: string;
    n: number;
}
/** 一个 option（一次 composition(...) 调用的结果，按 group 存储） */
export type WaveVariant = WaveGroup[];
/** WAVE_COMPOSITIONS[stage][difficulty][waveId] = 该波的所有 option */
export type WaveCompositionTable = Record<number, Record<number, Record<number, WaveVariant[]>>>;

/** 简写：把 [kind, n][] 变成 WaveVariant（对齐 Lua composition(...) 的展开前形态） */
function C(...groups: Array<[string, number]>): WaveVariant {
    return groups.map(g => ({ kind: g[0], n: g[1] }));
}

/**
 * 逐波照抄 battlefield.lua 的敌人组合。
 * - Easy（difficulty 1）原版用扁平数组，此处等价改写成 {kind,n} 分组。
 * - Normal / Hard / Stage2 原版用 composition({kind,n},...)，直接对应 C(...)。
 * - 含多个 option 的波，按原版顺序全部保留；getWaveComposition 传 RNG 可复现均匀抽取。
 */
export const WAVE_COMPOSITIONS: WaveCompositionTable = {
    // ---------------------------------------------------------------- Stage 1
    1: {
        // ---- difficulty 1 / Easy / W1-10（battlefield.lua L5960-6019）----
        1: {
            1:  [C(['Goblin', 1])],                                                                   // L5966
            2:  [C(['Goblin', 2])],                                                                   // L5968
            3:  [C(['Goblin', 3]),                                                                     // L5971
                 C(['Goblin', 1], ['GoblinThief', 1]),                                                 // L5972
                 C(['Goblin', 2], ['GoblinThief', 1])],                                                // L5973
            4:  [C(['Goblin', 4]),                                                                     // L5977
                 C(['Goblin', 2], ['GoblinThief', 1]),                                                 // L5978
                 C(['Goblin', 1], ['GoblinThief', 2])],                                                // L5979
            5:  [C(['Orc', 1], ['Goblin', 2]),                                                         // L5983
                 C(['Orc', 1], ['GoblinThief', 1]),                                                    // L5984
                 C(['Orc', 1], ['GoblinThief', 1], ['Goblin', 1])],                                    // L5985
            6:  [C(['Orc', 2]),                                                                        // L5989
                 C(['Orc', 1], ['GoblinThief', 2]),                                                    // L5990
                 C(['Orc', 1], ['Orc Axe Raider', 1], ['Goblin', 1])],                                 // L5991
            7:  [C(['Orc', 2], ['GoblinThief', 1]),                                                    // L5995
                 C(['Orc', 1], ['Orc Axe Raider', 2]),                                                 // L5996
                 C(['Orc', 1], ['Orc Axe Raider', 1], ['GoblinThief', 2])],                             // L5997
            8:  [C(['Orc', 2], ['Orc Axe Raider', 1]),                                                 // L6001
                 C(['Orc', 1], ['Orc Axe Raider', 2], ['GoblinThief', 1]),                              // L6002
                 C(['Orc', 2], ['GoblinThief', 2])],                                                   // L6003
            9:  [C(['Orc', 2], ['Orc Axe Raider', 2]),                                                 // L6007
                 C(['Orc', 1], ['Orc Axe Raider', 3]),                                                 // L6008
                 C(['Orc', 2], ['Orc Axe Raider', 1], ['GoblinThief', 1])],                             // L6009
            10: [C(['Grimwolf Orc', 1])],                                                              // L6012（Boss）
        },

        // ---- difficulty 2 / Normal / W1-20（battlefield.lua L6036-6146，可达分支）----
        2: {
            1:  [C(['Goblin', 1])],                                                                   // L6038
            2:  [C(['Goblin', 2])],                                                                   // L6040
            3:  [C(['Goblin', 3]),                                                                     // L6043
                 C(['Goblin', 1], ['GoblinThief', 1]),                                                 // L6044
                 C(['Goblin', 2], ['GoblinThief', 1])],                                                // L6045
            4:  [C(['Goblin', 2], ['GoblinThief', 1]),                                                 // L6049
                 C(['Goblin', 1], ['Orc', 1]),                                                         // L6050
                 C(['Goblin', 3], ['GoblinThief', 1])],                                                // L6051
            5:  [C(['Orc', 2]),                                                                        // L6055
                 C(['Orc', 1], ['GoblinThief', 2]),                                                    // L6056
                 C(['Orc', 1], ['Orc Axe Raider', 1], ['Goblin', 1])],                                 // L6057
            6:  [C(['Orc', 2], ['GoblinThief', 1]),                                                    // L6061
                 C(['Orc', 1], ['Orc Axe Raider', 2], ['Goblin', 1]),                                  // L6062
                 C(['Orc', 1], ['GoblinThief', 3])],                                                   // L6063
            7:  [C(['Orc', 2], ['Orc Axe Raider', 1]),                                                 // L6067
                 C(['Orc', 1], ['Orc Axe Raider', 2], ['GoblinThief', 1]),                              // L6068
                 C(['Orc', 2], ['GoblinThief', 2])],                                                   // L6069
            8:  [C(['Orc', 2], ['Orc Axe Raider', 2]),                                                 // L6073
                 C(['Orc', 1], ['Orc Axe Raider', 3], ['GoblinThief', 1]),                              // L6074
                 C(['Orc', 2], ['Orc Axe Raider', 1], ['GoblinThief', 2])],                             // L6075
            9:  [C(['Orc', 2], ['Orc Axe Raider', 2], ['GoblinThief', 1]),                              // L6079
                 C(['Orc', 1], ['Orc Axe Raider', 4]),                                                 // L6080
                 C(['Orc', 3], ['Orc Axe Raider', 1], ['GoblinThief', 1])],                             // L6081
            10: [C(['Grimwolf Orc', 1])],                                                              // L6084（Boss）
            11: [C(['Charge Orc', 1], ['Orc', 2], ['Orc Axe Raider', 1]),                              // L6087
                 C(['Charge Orc', 2], ['Orc', 1]),                                                     // L6088
                 C(['Charge Orc', 1], ['Orc Axe Raider', 2], ['GoblinThief', 1])],                      // L6089
            12: [C(['Charge Orc', 2], ['Orc', 1], ['Orc Axe Raider', 1]),                              // L6093
                 C(['Charge Orc', 1], ['Orc', 2], ['Orc Axe Raider', 2]),                               // L6094
                 C(['Charge Orc', 2], ['Orc Axe Raider', 2], ['GoblinThief', 1])],                      // L6095
            13: [C(['Charge Orc', 2], ['Orc Axe Raider', 2], ['GoblinThief', 2]),                      // L6099
                 C(['Charge Orc', 2], ['Orc', 2], ['Orc Axe Raider', 1]),                               // L6100
                 C(['Charge Orc', 1], ['Goblin Rider', 1], ['Orc Axe Raider', 2], ['GoblinThief', 2])],// L6101
            14: [C(['Goblin Rider', 1], ['Charge Orc', 2], ['Orc Axe Raider', 2]),                     // L6105
                 C(['Goblin Rider', 2], ['Charge Orc', 1], ['Orc', 1], ['Orc Axe Raider', 2]),          // L6106
                 C(['Goblin Rider', 1], ['Charge Orc', 2], ['Orc', 2])],                               // L6107
            15: [C(['Charge Orc', 2], ['Goblin Rider', 1], ['Orc Axe Raider', 2]),                     // L6111
                 C(['Charge Orc', 1], ['Goblin Rider', 2], ['Orc Axe Raider', 2]),                     // L6112
                 C(['Charge Orc', 1], ['Goblin Rider', 1], ['Orc', 2], ['Orc Axe Raider', 2])],         // L6113
            16: [C(['Charge Orc', 2], ['Goblin Rider', 2], ['Orc Axe Raider', 2]),                     // L6117
                 C(['Charge Orc', 1], ['Goblin Rider', 2], ['Warg Orc', 1], ['Orc Axe Raider', 1]),     // L6118
                 C(['Charge Orc', 2], ['Goblin Rider', 1], ['Orc', 2], ['Orc Axe Raider', 1])],         // L6119
            17: [C(['Warg Orc', 1], ['Charge Orc', 2], ['Goblin Rider', 1], ['Orc Axe Raider', 2]),     // L6123
                 C(['Warg Orc', 1], ['Charge Orc', 1], ['Goblin Rider', 2], ['Orc Axe Raider', 2]),     // L6124
                 C(['Warg Orc', 1], ['Charge Orc', 2], ['Orc', 1], ['Orc Axe Raider', 2])],             // L6125
            18: [C(['Warg Orc', 1], ['Goblin Rider', 2], ['Orc Axe Raider', 2]),                        // L6129
                 C(['Warg Orc', 2], ['Goblin Rider', 1], ['Charge Orc', 1], ['Orc Axe Raider', 1]),     // L6130
                 C(['Warg Orc', 1], ['Charge Orc', 2], ['Goblin Rider', 1], ['Orc Axe Raider', 2])],    // L6131
            19: [C(['Warg Orc', 2], ['Goblin Rider', 1], ['Charge Orc', 1], ['Orc Axe Raider', 2]),     // L6135
                 C(['Warg Orc', 1], ['Goblin Rider', 2], ['Charge Orc', 2], ['Orc Axe Raider', 1]),     // L6136
                 C(['Warg Orc', 1], ['Charge Orc', 2], ['Orc', 2], ['Orc Axe Raider', 2])],             // L6137
            20: [C(['Howl Orc', 1])],                                                                  // L6140（Boss）
        },

        // ---- difficulty 3 / Hard / W1-30（battlefield.lua L6258-6439）----
        3: {
            1:  [C(['Goblin', 1])],                                                                   // L6274
            2:  [C(['Goblin', 2])],                                                                   // L6276
            3:  [C(['Goblin', 3]),                                                                     // L6279
                 C(['Goblin', 1], ['GoblinThief', 1]),                                                 // L6280
                 C(['Goblin', 2], ['GoblinThief', 1])],                                                // L6281
            4:  [C(['Goblin', 2], ['GoblinThief', 1]),                                                 // L6285
                 C(['Goblin', 1], ['Orc', 1]),                                                         // L6286
                 C(['Goblin', 2], ['Orc', 1])],                                                        // L6287
            5:  [C(['Orc', 2], ['GoblinThief', 1]),                                                    // L6291
                 C(['Orc', 2]),                                                                        // L6292
                 C(['Orc', 1], ['Orc Axe Raider', 1], ['GoblinThief', 1])],                             // L6293
            6:  [C(['Orc', 2], ['GoblinThief', 2]),                                                    // L6297
                 C(['Orc', 1], ['Orc Axe Raider', 2], ['Goblin', 1]),                                  // L6298
                 C(['Orc', 2], ['Orc Axe Raider', 1], ['GoblinThief', 1])],                             // L6299
            7:  [C(['Orc', 2], ['Orc Axe Raider', 2]),                                                 // L6303
                 C(['Orc', 2], ['Orc Axe Raider', 1], ['GoblinThief', 2]),                              // L6304
                 C(['Orc', 1], ['Orc Axe Raider', 3], ['GoblinThief', 1])],                             // L6305
            8:  [C(['Orc', 2], ['Orc Axe Raider', 3]),                                                 // L6309
                 C(['Orc', 1], ['Orc Axe Raider', 3], ['GoblinThief', 2]),                              // L6310
                 C(['Orc', 3], ['Orc Axe Raider', 1], ['GoblinThief', 1])],                             // L6311
            9:  [C(['Orc', 2], ['Orc Axe Raider', 3], ['GoblinThief', 1]),                              // L6315
                 C(['Orc', 1], ['Orc Axe Raider', 4], ['GoblinThief', 1]),                              // L6316
                 C(['Orc', 3], ['Orc Axe Raider', 2])],                                                // L6317
            10: [C(['Grimwolf Orc', 1])],                                                              // L6320（Boss）
            11: [C(['Charge Orc', 2], ['Orc', 1], ['Orc Axe Raider', 2]),                              // L6323
                 C(['Charge Orc', 1], ['Orc', 2], ['Orc Axe Raider', 2], ['GoblinThief', 1]),            // L6324
                 C(['Charge Orc', 2], ['Orc Axe Raider', 2], ['GoblinThief', 1])],                      // L6325
            12: [C(['Charge Orc', 2], ['Orc', 2], ['Orc Axe Raider', 2]),                              // L6329
                 C(['Charge Orc', 2], ['Orc', 1], ['Orc Axe Raider', 3]),                               // L6330
                 C(['Charge Orc', 3], ['Orc', 1], ['Orc Axe Raider', 1])],                              // L6331
            13: [C(['Charge Orc', 2], ['Goblin Rider', 1], ['Orc Axe Raider', 2], ['GoblinThief', 2]),  // L6335
                 C(['Charge Orc', 2], ['Orc', 2], ['Orc Axe Raider', 2]),                               // L6336
                 C(['Charge Orc', 1], ['Goblin Rider', 2], ['Orc Axe Raider', 2], ['GoblinThief', 1])], // L6337
            14: [C(['Goblin Rider', 2], ['Charge Orc', 2], ['Orc Axe Raider', 2]),                     // L6341
                 C(['Goblin Rider', 3], ['Charge Orc', 1], ['Orc Axe Raider', 2]),                     // L6342
                 C(['Goblin Rider', 2], ['Charge Orc', 2], ['Orc', 1], ['Orc Axe Raider', 2])],         // L6343
            15: [C(['Charge Orc', 2], ['Goblin Rider', 2], ['Orc Axe Raider', 2]),                     // L6347
                 C(['Charge Orc', 2], ['Goblin Rider', 1], ['Orc Axe Raider', 3]),                     // L6348
                 C(['Charge Orc', 1], ['Goblin Rider', 2], ['Orc', 2], ['Orc Axe Raider', 2])],         // L6349
            16: [C(['Charge Orc', 2], ['Goblin Rider', 2], ['Orc Axe Raider', 3]),                     // L6353
                 C(['Charge Orc', 2], ['Goblin Rider', 2], ['Warg Orc', 1], ['Orc Axe Raider', 1]),     // L6354
                 C(['Charge Orc', 2], ['Goblin Rider', 1], ['Orc', 2], ['Orc Axe Raider', 2])],         // L6355
            17: [C(['Warg Orc', 1], ['Charge Orc', 2], ['Goblin Rider', 2], ['Orc Axe Raider', 2]),     // L6359
                 C(['Warg Orc', 2], ['Charge Orc', 1], ['Goblin Rider', 1], ['Orc Axe Raider', 2]),     // L6360
                 C(['Warg Orc', 1], ['Charge Orc', 2], ['Goblin Rider', 1], ['Orc Axe Raider', 3])],    // L6361
            18: [C(['Warg Orc', 2], ['Goblin Rider', 2], ['Orc Axe Raider', 2]),                        // L6365
                 C(['Warg Orc', 2], ['Goblin Rider', 1], ['Charge Orc', 2], ['Orc Axe Raider', 1]),     // L6366
                 C(['Warg Orc', 1], ['Charge Orc', 2], ['Goblin Rider', 2], ['Orc Axe Raider', 2])],    // L6367
            19: [C(['Warg Orc', 2], ['Goblin Rider', 2], ['Charge Orc', 1], ['Orc Axe Raider', 2]),     // L6371
                 C(['Warg Orc', 2], ['Charge Orc', 2], ['Goblin Rider', 1], ['Orc Axe Raider', 2]),     // L6372
                 C(['Warg Orc', 3], ['Charge Orc', 1], ['Goblin Rider', 1], ['Orc Axe Raider', 1])],    // L6373
            20: [C(['Howl Orc', 1])],                                                                  // L6376（Boss）
            21: [C(['Orc War Chief', 1], ['Charge Orc', 2], ['Goblin Rider', 1], ['Orc Axe Raider', 2]),// L6379
                 C(['Orc War Chief', 1], ['Warg Orc', 1], ['Charge Orc', 1], ['Orc Axe Raider', 2]),    // L6380
                 C(['Orc War Chief', 1], ['Goblin Rider', 2], ['Charge Orc', 1], ['Orc', 1], ['Orc Axe Raider', 1])], // L6381
            22: [C(['Orc War Chief', 1], ['Warg Orc', 2], ['Goblin Rider', 1], ['Orc Axe Raider', 2]),  // L6385
                 C(['Orc War Chief', 1], ['Charge Orc', 2], ['Goblin Rider', 2], ['Orc Axe Raider', 2]),// L6386
                 C(['Orc War Chief', 2], ['Orc', 1], ['Orc Axe Raider', 2])],                           // L6387
            23: [C(['Orc War Chief', 2], ['Warg Orc', 1], ['Goblin Rider', 1], ['Orc Axe Raider', 2]),  // L6391
                 C(['Orc War Chief', 1], ['Warg Orc', 2], ['Charge Orc', 2], ['Orc Axe Raider', 1]),    // L6392
                 C(['Orc War Chief', 2], ['Charge Orc', 1], ['Goblin Rider', 2], ['Orc Axe Raider', 1])],// L6393
            24: [C(['Orc War Chief', 2], ['Orc Berserker', 1], ['Warg Orc', 1]),                        // L6397
                 C(['Orc War Chief', 1], ['Orc Berserker', 1], ['Charge Orc', 2], ['Goblin Rider', 1], ['Orc Axe Raider', 1]), // L6398
                 C(['Orc War Chief', 1], ['Orc Berserker', 1], ['Warg Orc', 2], ['Orc Axe Raider', 1])],// L6399
            25: [C(['Orc War Chief', 2], ['Orc Berserker', 1], ['Warg Orc', 1], ['Orc Axe Raider', 1]), // L6403
                 C(['Orc War Chief', 1], ['Orc Berserker', 2], ['Goblin Rider', 1], ['Orc Axe Raider', 1]), // L6404
                 C(['Orc War Chief', 2], ['Orc Berserker', 1], ['Charge Orc', 1], ['Goblin Rider', 1])],// L6405
            26: [C(['Orc Berserker', 2], ['Orc War Chief', 1], ['Warg Orc', 2], ['Orc Axe Raider', 1]), // L6409
                 C(['Orc Berserker', 1], ['Orc War Chief', 2], ['Charge Orc', 2], ['Orc Axe Raider', 1]),// L6410
                 C(['Orc Berserker', 1], ['Orc War Chief', 1], ['Warg Orc', 3], ['Orc Axe Raider', 2])],// L6411
            27: [C(['Orc Veteran', 1], ['Orc War Chief', 1], ['Orc Berserker', 1], ['Goblin Rider', 1], ['Orc Axe Raider', 2]),      // L6415
                 C(['Orc Veteran', 1], ['Orc War Chief', 1], ['Warg Orc', 2], ['Charge Orc', 1], ['Orc Axe Raider', 1]),            // L6416
                 C(['Orc Veteran', 1], ['Orc War Chief', 1], ['Orc Berserker', 1], ['Warg Orc', 1], ['Goblin Rider', 1])],         // L6417
            28: [C(['Orc Veteran', 1], ['Orc War Chief', 2], ['Orc Berserker', 1], ['Warg Orc', 1], ['Orc Axe Raider', 1]),        // L6421
                 C(['Orc Veteran', 1], ['Orc War Chief', 1], ['Orc Berserker', 2], ['Goblin Rider', 1], ['Orc Axe Raider', 1]),    // L6422
                 C(['Orc Veteran', 1], ['Orc War Chief', 1], ['Orc Berserker', 1], ['Warg Orc', 2], ['Goblin Rider', 1])],        // L6423
            29: [C(['Orc Veteran', 1], ['Orc War Chief', 2], ['Orc Berserker', 1], ['Warg Orc', 1], ['Orc Axe Raider', 1]),        // L6427
                 C(['Orc Veteran', 1], ['Orc War Chief', 1], ['Orc Berserker', 2], ['Warg Orc', 1], ['Goblin Rider', 1]),          // L6428
                 C(['Orc Veteran', 1], ['Orc War Chief', 2], ['Orc Berserker', 1], ['Goblin Rider', 1], ['Orc Axe Raider', 2])],  // L6429
            30: [C(['Orc Arch Shaman', 1])],                                                           // L6432（Boss）
        },
    },

    // ---------------------------------------------------------------- Stage 2
    2: {
        // ---- difficulty 1 / W1-10（battlefield.lua L5896-5958）----
        1: {
            1:  [C(['Eye Crawler', 1])],                                                               // L5912
            2:  [C(['Eye Crawler', 2])],                                                               // L5914
            3:  [C(['Eye Crawler', 2], ['Eye Bat', 1])],                                               // L5916
            4:  [C(['Eye Crawler', 4], ['Eye Bat', 1]),                                                // L5919
                 C(['Eye Crawler', 3], ['Eye Bat', 2])],                                               // L5920
            5:  [C(['Eye Crawler', 8])],                                                               // L5923
            6:  [C(['Observer', 1], ['Eye Crawler', 4]),                                               // L5926
                 C(['Observer', 1], ['Eye Crawler', 3], ['Eye Bat', 2]),                               // L5927
                 C(['Observer', 2], ['Eye Crawler', 2], ['Eye Bat', 1])],                              // L5928
            7:  [C(['Observer', 2], ['Eye Crawler', 3], ['Eye Bat', 2]),                               // L5932
                 C(['Observer', 1], ['Eye Crawler', 4], ['Eye Bat', 3]),                               // L5933
                 C(['Observer', 2], ['Eye Crawler', 2], ['Eye Bat', 2])],                              // L5934
            8:  [C(['Observer', 2], ['Eye Crawler', 4], ['Eye Bat', 3]),                               // L5938
                 C(['Observer', 3], ['Eye Crawler', 2], ['Eye Bat', 2]),                               // L5939
                 C(['Observer', 2], ['Eye Crawler', 3], ['Eye Bat', 4])],                              // L5940
            9:  [C(['Observer', 3], ['Eye Crawler', 4], ['Eye Bat', 3]),                               // L5944
                 C(['Observer', 4], ['Eye Crawler', 2], ['Eye Bat', 3]),                               // L5945
                 C(['Observer', 3], ['Eye Crawler', 3], ['Eye Bat', 4])],                              // L5946
            10: [C(['Beholder', 1])],                                                                  // L5949（Boss）
        },
    },
};

// ============================================================================
// 查询 / 判定函数
// ============================================================================

/** 取某波的全部 option（供确定性查看，不被 RNG 影响） */
export function getWaveCompositionVariants(
    stage: number,
    difficulty: number,
    waveId: number,
): WaveVariant[] {
    const byDifficulty = WAVE_COMPOSITIONS[stage];
    if (!byDifficulty) return [];
    const byWave = byDifficulty[difficulty];
    if (!byWave) return [];
    return byWave[waveId] || [];
}

/** 均匀抽取一个 option，对齐原版 options[rnd(1, #options)] */
function pickVariant(variants: WaveVariant[], rng: RNG): WaveVariant {
    if (variants.length <= 1) return variants[0];
    const order: string[] = [];
    const weights: Record<string, number> = {};
    for (let i = 0; i < variants.length; i++) {
        const k = String(i);
        order.push(k);
        weights[k] = 1; // 等权重 -> 均匀
    }
    const idx = Number(rng.weightedPick(weights, order));
    return variants[idx] || variants[0];
}

/**
 * 返回指定波次的敌人组合 `{kind, n}[]`。
 * - 不传 rng：返回第一个 option（确定性，便于逐波核对 / 测试）。
 * - 传 rng：用 RNG.weightedPick 等权重抽取，复现原版均匀随机 option 的行为。
 */
export function getWaveComposition(
    stage: number,
    difficulty: number,
    waveId: number,
    rng?: RNG,
): WaveGroup[] {
    const variants = getWaveCompositionVariants(stage, difficulty, waveId);
    if (variants.length === 0) return [];
    const chosen = rng ? pickVariant(variants, rng) : variants[0];
    return chosen.map(g => ({ kind: g.kind, n: g.n }));
}

/** 把 `{kind,n}[]` 展开成扁平 kind 数组（等价于 Lua composition(...) 的返回值） */
export function expandWaveComposition(groups: WaveGroup[]): string[] {
    const out: string[] = [];
    for (const g of groups) {
        for (let i = 0; i < g.n; i++) out.push(g.kind);
    }
    return out;
}

/** battlefield.lua L7124：isBossWave = (wave.id % 10 == 0) */
export function isBossWave(waveId: number): boolean {
    return waveId % 10 === 0;
}

/** battlefield.lua L7123：isJudgementWave = (wave.id % 10 == 5) */
export function isJudgementWave(waveId: number): boolean {
    return waveId % 10 === 5;
}

/** battlefield.lua L7122：suddenDeathWave = boss 或 judgement */
export function isSuddenDeathWave(waveId: number): boolean {
    return isBossWave(waveId) || isJudgementWave(waveId);
}

/** src/ui/config.lua L3380-3384 difficultyMaxWaves：Easy 10 / Normal 20 / Hard 30 */
export function getVictoryClearWaveForDifficulty(difficulty: number): number {
    const maxWaves: Record<number, number> = { 1: 10, 2: 20, 3: 30 };
    const v = maxWaves[difficulty];
    return v !== undefined ? v : 10 * Math.max(1, difficulty);
}

// ============================================================================
// 便捷查询
// ============================================================================

export function getAllyPreset(sym: string): AllyPreset | undefined {
    return ALLY_PRESETS.find(p => p.sym === sym);
}

export function getEnemyPreset(kind: string): EnemyPreset | undefined {
    return ENEMY_PRESETS.find(p => p.kind === kind);
}
