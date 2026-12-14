/**
 * 波次编排（纯逻辑层，不引 cc）。
 *
 * 【职责】把 `Model/Config/UnitData.ts` 里从原版 battlefield.lua 逐条移植的
 *   - 6 个友军职业预设 ALLY_PRESETS
 *   - 22 个敌人预设 ENEMY_PRESETS
 *   - stage × difficulty × waveId 硬编码组合表 WAVE_COMPOSITIONS
 *   - BATTLE_LAYOUT 站位比例
 * 转成实时战斗引擎能直接消费的 SpawnUnit[]。
 *
 * 【为什么要有回退】组合表只覆盖 s1/d1 W1-10、s1/d2 W1-20、s1/d3 W1-30、s2/d1 W1-10，
 * 其余 stage/difficulty/超波次必须回退，且**永远不能返回空数组**（空敌军会立刻判胜、破坏玩法）。
 *
 * 【坐标】局部战场坐标，宽 380 / 高 260，x 从左(友军)到右(敌军)，y 向下为地面纵深。
 * 视图层 Main.ts 会把它映射到 Cocos 的 Battlefield 节点局部坐标。
 */

import { SpawnUnit, Side } from './BattleTypes';
import {
    BATTLE_LAYOUT,
    getAllyPreset,
    getEnemyPreset,
    getWaveCompositionVariants,
    expandWaveComposition,
    isBossWave,
    isJudgementWave,
    isSuddenDeathWave,
} from '../../Model/Config/UnitData';
import { trainingModsFor, trainingExtrasFor } from './ItemRuntime';
import { aggregateImprints } from './ImprintRuntime';

export const BATTLE_W = 380;
export const BATTLE_H = 260;

/** 当前波次是否审判/Boss 这类「破防即败」的波次（WaveFactory/Simulator 共用） */
export function isSuddenDeath(wave: number): boolean {
    const w = Math.floor(clampNum(wave, 1, 9999, 1));
    return isSuddenDeathWave(w) || isBossWave(w) || isJudgementWave(w);
}

/** 单侧单位上限，防止极端波次把模拟拖垮 */
const MAX_SIDE_UNITS = 40;

function clampNum(v: any, lo: number, hi: number, def: number): number {
    const n = Number(v);
    if (!isFinite(n)) return def;
    return Math.max(lo, Math.min(hi, n));
}

function rngOf(rng?: () => number): () => number {
    return typeof rng === 'function' ? rng : () => 0.5;
}

/**
 * 上场站位：友军在左 2%~46%，敌军在右 78%~92%；y 分三条地面带交错，
 * 避免所有单位叠在同一点导致互相碰撞判定退化。
 */
export function spawnPosition(index: number, total: number, side: Side): { x: number; y: number } {
    const t = Math.max(1, Math.floor(total || 1));
    const i = clampNum(index, 0, t - 1, 0);
    const fx = t <= 1 ? 0.5 : i / (t - 1);

    const minX = side === 'ally'
        ? BATTLE_LAYOUT.ALLY_MIN_X_FRACTION
        : BATTLE_LAYOUT.ENEMY_MIN_X_FRACTION;
    const maxX = side === 'ally'
        ? BATTLE_LAYOUT.ALLY_MAX_X_FRACTION
        : BATTLE_LAYOUT.ENEMY_MAX_X_FRACTION;
    const x = (minX + (maxX - minX) * fx) * BATTLE_W;

    const lane = i % 3;
    const row = Math.floor(i / 3) % 2;
    const fy = 0.12 + lane * 0.30 + row * 0.06;
    const yMin = BATTLE_LAYOUT.GROUND_TOP_FRACTION * BATTLE_H;
    const yMax = BATTLE_LAYOUT.GROUND_BOTTOM_FRACTION * BATTLE_H;
    const y = yMin + (yMax - yMin) * clampNum(fy, 0, 1, 0.5);
    return { x: x, y: y };
}

/** 组合表查不到时的强度递增回退（对齐原版「越后期敌人越多越强」） */
function fallbackKinds(wave: number): string[] {
    const w = Math.max(1, Math.floor(clampNum(wave, 1, 9999, 1)));
    const n = Math.min(14, 2 + Math.floor(w / 2));
    const out: string[] = [];
    for (let i = 0; i < n; i++) {
        if (w >= 15 && i % 5 === 0) out.push('Orc Veteran');
        else if (w >= 8 && i % 4 === 0) out.push('Orc');
        else out.push(i % 3 === 0 ? 'GoblinThief' : 'Goblin');
    }
    if (isBossWave(w)) out.push(w >= 20 ? 'Orc War Chief' : 'Grimwolf Orc');
    return out;
}

function pickKinds(stage: number, difficulty: number, wave: number, rng: () => number): string[] {
    const variants = getWaveCompositionVariants(stage, difficulty, wave);
    if (variants && variants.length > 0) {
        const idx = Math.min(variants.length - 1, Math.max(0, Math.floor(rng() * variants.length)));
        const chosen = variants[idx] || variants[0];
        const flat = expandWaveComposition(chosen);
        if (flat.length > 0) return flat;
    }
    return fallbackKinds(wave);
}

function toEnemy(kind: string, hpScale: number): SpawnUnit {
    const p = getEnemyPreset(kind);
    if (!p) {
        // 组合表里出现未登记 kind 时给一个安全的哥布林，绝不丢单位
        return {
            side: 'enemy' as Side, kind: kind || 'Goblin',
            hp: 45 * hpScale, dmg: 6, atkPeriod: 0.9,
            distance: 50, speed: 45, role: 'warrior',
        };
    }
    const distance = clampNum(p.distance, 20, 300, 50);
    let role = 'warrior';
    if (p.passThrough) role = 'charger';
    else if (p.isBoss) role = 'boss';
    else if (distance > 100) role = 'archer';

    return {
        side: 'enemy' as Side,
        kind: p.kind,
        label: p.displayName,
        hp: Math.max(1, p.hp * hpScale),
        dmg: Math.max(1, p.dmg),
        atkPeriod: clampNum(p.atkPeriod, 0.15, 5, 0.9),
        distance: distance,
        speed: clampNum(p.speed, 10, 200, 45),
        role: role,
        isBoss: !!p.isBoss,
        passThrough: !!p.passThrough,
        // Grimwolf Orc 召狼（battlefield_update_big_chunk 11074-11101：2 只 Wolf，
        // 生存 15s，冲出战场不扣基地 HP —— noBaseDamage）
        skills: p.kind === 'Grimwolf Orc' ? [{
            id: 'grimwolf_summon', name: 'Summon Wolf', nameEn: 'SUMMON WOLF',
            cooldown: 8,
            runtime: {
                kind: 'summon', cooldown: 8, minRank: 1,
                summonSym: 'Wolf', summonHpFrac: 1.0, summonAtkFrac: 1.0,
                summonCount: 2, summonLifeSec: 15, summonNoBaseDamage: true,
            },
        }] : undefined,
    };
}

/**
 * 生成一波敌军。
 * @param hpScale 敌人血量缩放（可选，默认 1）。原版 Orc Veteran 有 4100 HP，
 *                接线层可按难度给 0.5~1 保证实时战斗在合理时长内结束。
 */
export function buildWaveEnemies(
    stage: number,
    difficulty: number,
    wave: number,
    rng?: () => number,
    hpScale: number = 1,
): SpawnUnit[] {
    const r = rngOf(rng);
    const scale = clampNum(hpScale, 0.05, 5, 1);
    const kinds = pickKinds(
        Math.floor(clampNum(stage, 1, 9, 1)),
        Math.floor(clampNum(difficulty, 1, 9, 1)),
        Math.floor(clampNum(wave, 1, 9999, 1)),
        r,
    );
    const out: SpawnUnit[] = [];
    for (let i = 0; i < kinds.length && out.length < MAX_SIDE_UNITS; i++) {
        out.push(toEnemy(kinds[i], scale));
    }
    if (out.length === 0) out.push(toEnemy('Goblin', scale));
    return out;
}

/**
 * 把 BattleManager 累积的 UnitModel[] 转成实时战斗友军。
 * 注意：UnitModel 的 hp/atk/aspd **已经**包含 gradeScalar × rankMult × absorbMult，
 * 这里不再二次缩放，避免数值爆炸；只从 AllyPreset 取 distance/speed/role。
 */
export function buildAllyUnits(army: any[], rng?: () => number): SpawnUnit[] {
    const list: any[] = Array.isArray(army) ? army : [];
    const out: SpawnUnit[] = [];
    for (let i = 0; i < list.length && out.length < MAX_SIDE_UNITS; i++) {
        const u = list[i] || {};
        const sym = String(u.symbol || u.sym || 'W').charAt(0).toUpperCase();
        const p = getAllyPreset(sym) || getAllyPreset('W');
        if (!p) continue;

        let stats: any = null;
        if (typeof u.toStats === 'function') {
            try { stats = u.toStats(); } catch (e) { stats = null; }
        }
        const hp0 = Math.max(1, clampNum(u.hp !== undefined ? u.hp : (stats && stats.hp), 1, 1e7, p.HP));
        const dmg0 = Math.max(1, clampNum(u.atk !== undefined ? u.atk : (stats && stats.atk), 1, 1e7, p.DMG));
        const aspd0 = clampNum(u.aspd !== undefined ? u.aspd : (stats && stats.aspd), 0.1, 20, 1 / p.atkPeriod);
        // 训练书：只作用于对应兵种（ItemRuntime.trainingModsFor）
        const tm = trainingModsFor(sym, typeof u.subclass === 'string' ? u.subclass : undefined);
        const ex = trainingExtrasFor(sym, typeof u.subclass === 'string' ? u.subclass : undefined);
        const imp = aggregateImprints(Array.isArray(u.imprints) ? u.imprints : null);
        const hp = Math.max(1, hp0 * tm.hpMul * (1 + imp.hpFrac) * imp.pwrMul);
        const dmg = Math.max(1, dmg0 * tm.atkMul * (1 + imp.atkFrac) * imp.pwrMul);
        const atkPeriod = Math.max(0.12, 1 / Math.max(0.05, aspd0 * tm.aspdMul));

        out.push({
            side: 'ally' as Side,
            kind: p.sym,
            label: p.role,
            hp: hp,
            dmg: dmg,
            atkPeriod: atkPeriod,
            distance: clampNum(u.distance, 20, 300, p.distance) + Math.max(0, imp.rangeAdd),
            speed: clampNum(u.speed, 10, 200, p.speed),
            role: (typeof u.role === 'string' && u.role) ? u.role : p.role,
            grade: u.grade,
            rank: u.rank,
            imprints: Array.isArray(u.imprints) ? u.imprints.slice() : [],
            subclass: typeof u.subclass === 'string' ? u.subclass : undefined,
            skills: Array.isArray(u.skillDefs) ? u.skillDefs.slice() : undefined,
            randomOptions: Array.isArray(u.randomOptions) ? u.randomOptions.slice() : undefined,
            engageDR: ex.engageDR,
            engageDRDur: ex.engageDRDur,
            volleyEvery: ex.volleyEvery,
            volleyBonus: ex.volleyBonus,
            imp: imp,
            spawnX: (typeof u.formationX === 'number' && isFinite(u.formationX)) ? u.formationX : undefined,
            spawnY: (typeof u.formationY === 'number' && isFinite(u.formationY)) ? u.formationY : undefined,
        });
    }
    return out;
}

/** 波次摘要：给 UI / 结算面板显示，也便于测试核对组合表 */
export function waveSummary(
    stage: number,
    difficulty: number,
    wave: number,
): { count: number; kinds: string[]; boss: boolean; judgement: boolean; suddenDeath: boolean } {
    const w = Math.floor(clampNum(wave, 1, 9999, 1));
    const kinds = pickKinds(
        Math.floor(clampNum(stage, 1, 9, 1)),
        Math.floor(clampNum(difficulty, 1, 9, 1)),
        w,
        () => 0, // 固定取第一个 option，保证摘要稳定
    );
    const uniq: string[] = [];
    for (let i = 0; i < kinds.length; i++) {
        if (uniq.indexOf(kinds[i]) < 0) uniq.push(kinds[i]);
    }
    return {
        count: kinds.length,
        kinds: uniq,
        boss: isBossWave(w),
        judgement: isJudgementWave(w),
        suddenDeath: isSuddenDeathWave(w),
    };
}
