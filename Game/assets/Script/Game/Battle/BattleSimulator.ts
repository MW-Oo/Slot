/**
 * 60Hz 实时战斗模拟（纯逻辑层，不引 cc，可在 Node 下跑）。
 *
 * 【为什么要重写】旧的 `BattleSim.resolveBattle()` 只是「双方总战力比大小 + 掷骰子」，
 * 单位不会移动、不会攻击、不会死，画面只能靠视图层假动画撑着。本模块按原版
 * `battlefield.lua` 的 `bf:_updateBig` 语义做真正的逐 tick 模拟，输出 BattleFrame[]
 * 供 Main.ts 逐帧播放（位置 / 动画 / 血量 / 飘字 / 死亡全部来自真实模拟结果）。
 *
 * 【确定性】除 opts.rng() 外不使用 Math.random；相同输入 + 相同 rng 序列结果完全一致。
 * 【性能防护】maxSec 默认 60、frameStride 默认 2（30fps 快照）、单侧单位上限 40。
 */

import {
    SpawnUnit, Side, CombatUnitState, BattleFrame, BattleEvent,
    SimResult, SimOptions, BattleMods, BattlePhase, AnimKind,
    SimContext, ConditionEffect, neutralBattleMods, ProjectileState,
} from './BattleTypes';
import {
    evaluateConditions, ConditionContext, neutralConditionContext,
} from './BattleConditions';
import { spawnPosition, BATTLE_W } from './WaveFactory';
import { computeRandomOptionAtkMul } from './RandomOptionMods';
import { neutralImprintAgg } from './ImprintRuntime';
import { power } from '../Power';

/** 敌军入场偏移（原版 ui.battle.enemyOffscreenSpawn.offsetPx / variancePx） */
const ENEMY_SPAWN_OFFSET_PX = 30;
const ENEMY_SPAWN_VARIANCE_PX = 24;
/** 友军索敌边界：敌军走到 0.80*BATTLE_W 以内才会被锁定（config.lua enemyDetectXFrac=0.80） */
const ALLY_DETECT_X = BATTLE_W * 0.80;

interface SimUnit extends CombatUnitState {
    dmg: number;
    atkPeriod: number;
    distance: number;
    speed: number;
    /** 原版入场演出：spawnT 累计秒数；spawnRamp=0.15+random*0.10 随机加速时长；spawnGrace=0.25s 索敌延迟 */
    spawnT: number;
    spawnRamp: number;
    spawnGrace: number;
    role: string;
    passThrough: boolean;
    /** 本场已复活过（每单位每场最多 1 次） */
    revived: boolean;
    /** 束缚剩余秒数（bindTargets / bindDuration 效果） */
    boundT: number;
    /** 一次免死额度（survivalDuration 效果） */
    survivalUsed: boolean;

    // ---- 技能运行时（SkillData.runtime 通用驱动） ----
    skill: any | null;
    rank: number;
    skillCd: number;
    /** 无敌 / 减伤 / 沉默 / 减速 / 增攻 / 嘲讽 的剩余秒数 */
    invulnT: number;
    suppressT: number;
    slowT: number;
    slowFrac: number;
    atkBuffT: number;
    atkBuffFrac: number;
    dmgReduceT: number;
    dmgReduce: number;
    tauntT: number;
    reflectFrac: number;
    /** 流血 DOT */
    bleedT: number;
    bleedDps: number;
    bleedAcc: number;
    /** 出生随机词条（ATK 动态乘区用） */
    options: any[] | null;
    hasAttacked: boolean;
    /** 训练书 37 / 38 */
    engageDR: number;
    engageDRT: number;
    engageDRDur: number;
    volleyEvery: number;
    volleyBonus: number;
    atkCount: number;
    /** 印记聚合参数 */
    imp: any;
    quakeIcdT: number;
    exploded: boolean;
    /** 召唤狼（Grimwolf Orc）：冲出战场不扣基地 HP（battlefield.lua noBaseDamage） */
    noBaseDamage: boolean;
    /** 召唤物存活时限（原版 Wolf 15s，battlefield_update_big_chunk 10408）；<=0 无限制 */
    lifeT: number;
}

/** 飞行中的投射物（远程攻击：先发射、飞行后结算，battlefield.lua arrow 语义） */
interface SimProj {
    id: number;
    side: Side;
    srcId: number;
    targetId: number;
    x: number;
    y: number;
    tx: number;
    ty: number;
    dmg: number;
    text?: string;
    speed: number;
    kind: number;
    life: number;
}

function clampNum(v: any, lo: number, hi: number, def: number): number {
    const n = Number(v);
    if (!isFinite(n)) return def;
    return Math.max(lo, Math.min(hi, n));
}

/** 固定种子 LCG，保证不传 rng 时也可复现（禁止 Math.random） */
function makeRng(seed: number): () => number {
    let s = (seed >>> 0) || 123456789;
    return function (): number {
        s = (Math.imul(s, 1664525) + 1013904223) >>> 0;
        return s / 4294967296;
    };
}

function toState(u: SimUnit): CombatUnitState {
    return {
        id: u.id, side: u.side, kind: u.kind,
        x: u.x, y: u.y, hp: u.hp, maxHp: u.maxHp,
        alive: u.alive, anim: u.anim, animT: u.animT,
        targetId: u.targetId, atkCd: u.atkCd,
    };
}

function makeUnit(sp: SpawnUnit, id: number, index: number, count: number, side: Side, mods: BattleMods, rng: () => number): SimUnit {
    const pos = spawnPosition(index, count, side);
    if (typeof sp.spawnX === 'number' && isFinite(sp.spawnX)) pos.x = sp.spawnX;
    if (typeof sp.spawnY === 'number' && isFinite(sp.spawnY)) pos.y = sp.spawnY;
    const mul = side === 'ally' ? mods.allyHpMul : mods.enemyHpMul;
    const maxHp = Math.max(1, clampNum(sp.hp, 1, 1e8, 50) * mul * (1 + mods.maxHpBonus));
    const skill = (Array.isArray(sp.skills) && sp.skills.length > 0) ? sp.skills[0] : null;
    const cd = skill ? clampNum(skill.cooldown, 0.5, 60, 4) : 0;
    return {
        id: id, side: side, kind: String(sp.kind || '?'),
        x: pos.x, y: pos.y, hp: maxHp, maxHp: maxHp, alive: true,
        anim: 'idle' as AnimKind, animT: 0, targetId: -1, atkCd: 0,
        dmg: Math.max(1, clampNum(sp.dmg, 1, 1e7, 8)),
        atkPeriod: clampNum(sp.atkPeriod, 0.12, 5, 0.9),
        distance: clampNum(sp.distance, 1, 400, 55),
        speed: clampNum(sp.speed, 0, 300, 50),
        // 原版 battlefield.lua 5775-5778 / 5842-5843：每个单位独立 0.15~0.25s 的 ease-in 加速，
        // 友军还有 0.25s spawnGrace 索敌延迟 —— 同种敌人起跑速度略有差异属于原版表现。
        spawnT: 0,
        spawnRamp: 0.15 + rng() * 0.10,
        spawnGrace: 0.25,
        role: String(sp.role || 'warrior'),
        passThrough: !!sp.passThrough,
        revived: false, boundT: 0, survivalUsed: false,
        skill: skill,
        rank: Math.max(1, Math.floor(Number(sp.rank) || 1)),
        skillCd: cd,
        invulnT: 0, suppressT: 0, slowT: 0, slowFrac: 0,
        atkBuffT: 0, atkBuffFrac: 0, dmgReduceT: 0, dmgReduce: 0,
        tauntT: 0, reflectFrac: 0,
        bleedT: 0, bleedDps: 0, bleedAcc: 0,
        options: Array.isArray(sp.randomOptions) ? sp.randomOptions : null,
        hasAttacked: false,
        engageDR: clampNum(sp.engageDR, 0, 0.9, 0),
        engageDRT: 0,
        engageDRDur: clampNum(sp.engageDRDur, 1, 20, 6),
        volleyEvery: Math.max(0, Math.floor(Number(sp.volleyEvery) || 0)),
        volleyBonus: clampNum(sp.volleyBonus, 0, 5, 0),
        atkCount: 0,
        imp: sp.imp || neutralImprintAgg(),
        quakeIcdT: 0,
        exploded: false,
        noBaseDamage: !!(sp as any).noBaseDamage,
        lifeT: 0,
    };
}

function setAnim(u: SimUnit, a: AnimKind): void {
    if (u.anim !== a) { u.anim = a; u.animT = 0; }
}

/**
 * 跑一场实时战斗。
 * 返回的 `frames` 是深拷贝快照序列，视图层可按 t 逐帧播放；
 * `BattleEvent` 用于飘字 / 死亡 / 攻击音 / 基地受击。
 */
export function simulateBattle(
    allies: SpawnUnit[],
    enemies: SpawnUnit[],
    opts: SimOptions = {},
): SimResult {
    const mods: BattleMods = opts.mods || neutralBattleMods();
    const hz = clampNum(opts.tickHz, 10, 240, 60);
    const dt = 1 / hz;
    const maxSec = clampNum(opts.maxSec, 0.2, 180, 60);
    const stride = Math.max(1, Math.floor(clampNum(opts.frameStride, 1, 30, 2)));
    const rng: () => number = typeof opts.rng === 'function' ? opts.rng : makeRng(12345);
    let baseHp = Math.max(1, Math.floor(clampNum(opts.baseHp, 1, 99, 5)));
    const startBaseHp = baseHp;
    /** 突破扣血缓冲（battlefield.lua：0.5s 后统一结算，同帧多突破合并扣一次） */
    let baseDmgBuffer = 0;
    let baseDmgTimer = 0;

    // 条件触发词条：静态波次上下文 + 已选条件列表（由 BattleManager 从 ConditionSystem 传入）
    const conditions: ConditionEffect[] = Array.isArray(opts.conditions) ? opts.conditions : [];
    const sc: SimContext = opts.context || {
        wave: 1, stage: 1, difficulty: 1, jungsu: 0,
        isBossWave: false, isJudgementWave: false,
    };

    // 条件类攻速加成（每个精气 +x%）只依赖静态上下文，整场恒定，先算一次
    const aspdCtx: ConditionContext = neutralConditionContext();
    aspdCtx.wave = sc.wave;
    aspdCtx.stage = sc.stage;
    aspdCtx.difficulty = sc.difficulty;
    aspdCtx.jungsu = sc.jungsu;
    aspdCtx.isBossWave = sc.isBossWave;
    aspdCtx.isJudgementWave = sc.isJudgementWave;
    const condAspdBonus = evaluateConditions(conditions, aspdCtx).aspdBonus;

    const aList: SpawnUnit[] = (Array.isArray(allies) ? allies : []).slice(0, 40);
    const eList: SpawnUnit[] = (Array.isArray(enemies) ? enemies : []).slice(0, 40);

    // 敌军从战场右侧外入场（原版 config.lua ui.battle.enemyOffscreenSpawn：
    // offsetPx=30 / variancePx=24），随后走进战场；只在 y 上沿用 spawnPosition 的地面带。
    // 视图层 simToView 会把 x>BATTLE_W 映射到战场右侧边缘外，形成「从画面右侧走进来」。
    for (let i = 0; i < eList.length; i++) {
        const sp = eList[i];
        if (typeof sp.spawnX !== 'number' || !isFinite(sp.spawnX)) {
            sp.spawnX = BATTLE_W + ENEMY_SPAWN_OFFSET_PX + rng() * ENEMY_SPAWN_VARIANCE_PX;
        }
    }

    const units: SimUnit[] = [];
    for (let i = 0; i < aList.length; i++) units.push(makeUnit(aList[i], units.length, i, aList.length, 'ally', mods, rng));
    for (let i = 0; i < eList.length; i++) units.push(makeUnit(eList[i], units.length, i, eList.length, 'enemy', mods, rng));

    // 印记 威严（majesty）：友军光环削弱全体敌人 ATK / 最大 HP（开场一次性）
    let auraAtkDebuff = 0;
    let auraHpDebuff = 0;
    for (let i = 0; i < units.length; i++) {
        const u = units[i];
        if (u.side !== 'ally' || !u.imp) continue;
        auraAtkDebuff = Math.max(auraAtkDebuff, Number(u.imp.atkDebuff) || 0);
        auraHpDebuff = Math.max(auraHpDebuff, Number(u.imp.hpDebuff) || 0);
    }
    if (auraAtkDebuff > 0 || auraHpDebuff > 0) {
        for (let i = 0; i < units.length; i++) {
            const u = units[i];
            if (u.side !== 'enemy') continue;
            if (auraAtkDebuff > 0) u.dmg *= (1 - Math.min(0.9, auraAtkDebuff));
            if (auraHpDebuff > 0) {
                u.maxHp = Math.max(1, u.maxHp * (1 - Math.min(0.9, auraHpDebuff)));
                u.hp = u.maxHp;
            }
        }
    }

    // 战力必须与 UnitModel.power / 原版 power.lua 保持同一量纲。
    // 早期这里用 maxHp*dmg/atkPeriod，会算出 36000 vs 300 这种失真值并显示到结算面板。
    let armyPower = 0;
    let enemyPower = 0;
    for (let i = 0; i < units.length; i++) {
        const u = units[i];
        const p = power(u.maxHp, u.dmg, 1 / u.atkPeriod);
        if (u.side === 'ally') armyPower += p; else enemyPower += p;
    }

    const frames: BattleFrame[] = [];
    let pending: BattleEvent[] = [];
    /** 空中投射物（远程攻击飞行后结算） */
    const projectiles: SimProj[] = [];
    let projSeq = 1;
    let phase: BattlePhase = 'approach';
    let t = 0;
    let tickIdx = 0;
    let turns = 0;
    let allyDeaths = 0;
    let enemyDeaths = 0;
    let anyAttack = false;
    let healTimer = 0;
    /** 每战一次的商店道具触发标记（对应原版 panel 点击一次） */
    let firstAidUsed = false;
    let brokenShieldUsed = false;

    const pushFrame = (p: BattlePhase, extra?: BattleEvent[]): void => {
        const evs = pending.slice();
        if (extra) for (let i = 0; i < extra.length; i++) evs.push(extra[i]);
        let allyAlive = 0, enemyAlive = 0;
        const snapshot: CombatUnitState[] = [];
        for (let i = 0; i < units.length; i++) {
            snapshot.push(toState(units[i]));
            if (units[i].alive) {
                if (units[i].side === 'ally') allyAlive++; else enemyAlive++;
            }
        }
        frames.push({
            t: t, phase: p, units: snapshot, events: evs,
            allyAlive: allyAlive, enemyAlive: enemyAlive, baseHp: baseHp,
            projectiles: projectiles.map((pr): ProjectileState => ({
                id: pr.id, side: pr.side, x: pr.x, y: pr.y, kind: pr.kind,
            })),
        });
        pending = [];
    };

    // 空输入：不进入主循环，直接给一个结束帧（保证 UI 至少有 1 帧可播）
    if (aList.length === 0 || eList.length === 0) {
        const win = eList.length === 0 && aList.length > 0;
        pushFrame('over', [{ t: 0, type: 'end', text: win ? 'CLEAR' : 'NO ARMY' }]);
        return {
            win: win, frames: frames, durationSec: 0,
            allyDeaths: aList.length, enemyDeaths: 0, casualties: aList.length,
            turns: 0, armyPower: armyPower, enemyPower: enemyPower,
            reward: win ? 500 : 410, allyHpLeft: 0, enemyHpLeft: 0,
            reason: win ? 'enemies_cleared' : 'army_wiped',
            baseHpLeft: baseHp,
        };
    }

    // bindTargets：开局束缚若干敌军
    if (mods.bindTargets > 0 && mods.bindDuration > 0) {
        let bound = 0;
        for (let i = 0; i < units.length && bound < mods.bindTargets; i++) {
            if (units[i].side === 'enemy' && units[i].alive) {
                units[i].boundT = Math.min(10, mods.bindDuration);
                bound++;
            }
        }
    }

    const aliveCount = (side: Side): number => {
        let n = 0;
        for (let i = 0; i < units.length; i++) if (units[i].alive && units[i].side === side) n++;
        return n;
    };
    const hpLeft = (side: Side): number => {
        let n = 0;
        for (let i = 0; i < units.length; i++) if (units[i].alive && units[i].side === side) n += units[i].hp;
        return n;
    };

    // 原版 battlefield_update_big_chunk.lua 5789-5825：任一敌人进入索敌线后，
    // 全体友军永久解除索敌限制（allyDetectUnlocked）；5848-5878：任一友军锁定目标后
    // 广播 globalAggroTarget，全体友军无视距离追击同一目标。
    let allyDetectUnlocked = false;
    let globalAggroId = -1;

    const nearestTarget = (u: SimUnit): SimUnit | null => {
        // 原版 battlefield.lua 6672 / 17397：友军入场后 0.25s 内不索敌（spawnGrace）
        if (u.side === 'ally' && u.spawnT < u.spawnGrace) return null;
        // 嘲讽优先（GuardianChallenge / IronwallChallenge）
        if (u.side === 'enemy') {
            let taunt: SimUnit | null = null;
            let td = Infinity;
            for (let i = 0; i < units.length; i++) {
                const v = units[i];
                if (!v.alive || v.side !== 'ally' || v.tauntT <= 0) continue;
                const dx = v.x - u.x;
                const dy = (v.y - u.y) * 0.35;
                const d = dx * dx + dy * dy;
                if (d < td) { td = d; taunt = v; }
            }
            if (taunt) return taunt;
        }
        // 全局仇恨：已有广播目标且存活时，无视索敌线/距离直接追击（原版 5865-5873）
        if (u.side === 'ally' && globalAggroId >= 0) {
            const g = units[globalAggroId];
            if (g && g.alive && g.side === 'enemy') return g;
            globalAggroId = -1;
        }
        let best: SimUnit | null = null;
        let bestD = Infinity;
        for (let i = 0; i < units.length; i++) {
            const v = units[i];
            if (!v.alive || v.side === u.side) continue;
            if (u.side === 'ally') {
                // 水平接近豁免：|dx| <= max(allyRange, enemyRange, 140) 时无视索敌线（原版 5831-5837）
                const extended = Math.max(u.distance, v.distance, 140);
                const horizClose = Math.abs(v.x - u.x) <= extended;
                if (!horizClose && !allyDetectUnlocked) {
                    if (v.x > ALLY_DETECT_X) continue;
                }
                // 任一敌人进入索敌线 → 全局解锁（原版 5824-5825）
                if (v.x <= ALLY_DETECT_X) allyDetectUnlocked = true;
            }
            const dx = v.x - u.x;
            const dy = (v.y - u.y) * 0.35;
            const d = dx * dx + dy * dy;
            if (d < bestD) { bestD = d; best = v; }
        }
        // 首次锁定 → 发布全局仇恨（原版 5874-5878）
        if (u.side === 'ally' && best && globalAggroId < 0) globalAggroId = best.id;
        return best;
    };

    /** 最近的 k 个敌对单位（可限最大距离；技能多目标用） */
    const nearestTargets = (u: SimUnit, k: number, maxDist: number): SimUnit[] => {
        const list: { v: SimUnit; d: number }[] = [];
        for (let i = 0; i < units.length; i++) {
            const v = units[i];
            if (!v.alive || v.side === u.side) continue;
            if (u.side === 'ally' && !allyDetectUnlocked) {
                const extended = Math.max(u.distance, v.distance, 140);
                if (Math.abs(v.x - u.x) > extended && v.x > ALLY_DETECT_X) continue;
            }
            const dx = v.x - u.x;
            const dy = (v.y - u.y) * 0.35;
            const d = Math.sqrt(dx * dx + dy * dy);
            if (d > maxDist) continue;
            list.push({ v: v, d: d });
        }
        list.sort((a, b) => a.d - b.d);
        const out: SimUnit[] = [];
        for (let i = 0; i < list.length && out.length < k; i++) out.push(list[i].v);
        return out;
    };

    const killOrRevive = (target: SimUnit, attackerId: number): void => {
        if (target.hp > 0) return;
        if (target.side === 'ally' && mods.reviveChance > 0 && !target.revived && rng() < mods.reviveChance) {
            target.revived = true;
            target.hp = target.maxHp * 0.3;
            pending.push({ t: t, type: 'heal', targetId: target.id, value: target.hp, text: 'REVIVE' });
            return;
        }
        // survivalDuration：一次致死免死
        if (target.side === 'ally' && mods.survivalDuration > 0 && !target.survivalUsed) {
            target.survivalUsed = true;
            target.hp = 1;
            pending.push({ t: t, type: 'heal', targetId: target.id, value: 1, text: 'SURVIVE' });
            return;
        }
        target.hp = 0;
        target.alive = false;
        setAnim(target, 'dead');
        if (target.side === 'ally') allyDeaths++; else enemyDeaths++;
        pending.push({ t: t, type: 'death', targetId: target.id, sourceId: attackerId });
        // 印记 自爆（self_destruct）：死亡时对周围敌人造成 ATK x 倍伤害
        const af = target.imp && target.imp.atkDamageFrac ? Number(target.imp.atkDamageFrac) : 0;
        if (af > 0 && !target.exploded) {
            target.exploded = true;
            for (let i = 0; i < units.length; i++) {
                const v = units[i];
                if (!v.alive || v.side === target.side) continue;
                if (Math.abs(v.x - target.x) + Math.abs(v.y - target.y) > 110) continue;
                const d = Math.max(1, target.dmg * af);
                v.hp -= d;
                pending.push({ t: t, type: 'hit', sourceId: target.id, targetId: v.id, value: d, text: 'EXPLODE' });
                killOrRevive(v, target.id);
            }
        }
    };

    const dealDamage = (attacker: SimUnit, target: SimUnit, dmg: number, text?: string): void => {
        if (!target.alive) return;
        // 无敌（방어 태세 / 반격 태세 active 期间）
        if (target.invulnT > 0) {
            pending.push({ t: t, type: 'skill', sourceId: attacker.id, targetId: target.id, text: 'BLOCK' });
            if (target.reflectFrac > 0 && attacker.alive) {
                const r = Math.max(1, dmg * target.reflectFrac);
                attacker.hp -= r;
                pending.push({ t: t, type: 'hit', sourceId: target.id, targetId: attacker.id, value: r, text: 'REFLECT' });
                killOrRevive(attacker, target.id);
            }
            return;
        }
        let applied = Math.max(1, dmg);
        // 印记：格挡（blockProb）与固定减伤（damageReduction）
        if (target.imp) {
            if (target.imp.blockProb > 0 && rng() < target.imp.blockProb) {
                pending.push({ t: t, type: 'skill', sourceId: attacker.id, targetId: target.id, text: 'BLOCK' });
                return;
            }
            if (target.imp.dr > 0) applied *= (1 - Math.max(0, Math.min(0.9, target.imp.dr)));
        }
        if (target.dmgReduceT > 0) applied *= (1 - Math.max(0, Math.min(0.9, target.dmgReduce)));
        // 商店道具：友军受击侧的减伤（06 / 07 / 16 / 37 / 04）
        if (target.side === 'ally') {
            if (mods.frontlineDR > 0) {
                let maxX = -Infinity;
                for (let i = 0; i < units.length; i++) {
                    if (units[i].alive && units[i].side === 'ally' && units[i].x > maxX) maxX = units[i].x;
                }
                if (target.x >= maxX - 0.001) {
                    applied *= (1 - Math.max(0, Math.min(0.9, mods.frontlineDR)));
                }
            }
            if (mods.rangedDR > 0 && target.distance >= 70 && attacker.distance >= 70) {
                applied *= (1 - Math.max(0, Math.min(0.9, mods.rangedDR)));
            }
            if (!brokenShieldUsed && mods.brokenShieldDR > 0) {
                brokenShieldUsed = true;
                target.dmgReduceT = Math.max(target.dmgReduceT, 3);
                target.dmgReduce = Math.max(target.dmgReduce, mods.brokenShieldDR);
            }
            if (mods.solitaryDR > 0 && aliveCount('ally') <= mods.solitaryMaxAllies) {
                applied *= (1 - Math.max(0, Math.min(0.9, mods.solitaryDR)));
            }
            if (target.engageDRT > 0 && target.engageDR > 0) {
                applied *= (1 - Math.max(0, Math.min(0.9, target.engageDR)));
            }
        }
        applied = Math.max(1, applied);
        target.hp -= applied;
        pending.push({
            t: t, type: 'hit', sourceId: attacker.id, targetId: target.id,
            value: applied, text: text,
        });
        if (mods.lifesteal > 0) {
            attacker.hp = Math.min(attacker.maxHp, attacker.hp + applied * mods.lifesteal);
        }
        killOrRevive(target, attacker.id);
    };

    /** 命中后的印记 / 溅射等附加效果（近战立即执行，远程在投射物落地时执行） */
    const applyOnHit = (u: SimUnit, target: SimUnit, dmg: number): void => {
        const imp: any = u.imp || null;
        if (imp) {
            if (target.alive) {
                if (imp.stunChance > 0 && rng() < imp.stunChance) {
                    target.boundT = Math.max(target.boundT, imp.stunDur || 1);
                }
                if (imp.knockbackDist > 0) {
                    const dir = u.side === 'ally' ? 1 : -1;
                    target.x = Math.max(4, Math.min(BATTLE_W - 4, target.x + dir * imp.knockbackDist));
                }
                if (imp.slowFrac > 0) {
                    target.slowT = Math.max(target.slowT, imp.slowDur || 2);
                    target.slowFrac = Math.max(target.slowFrac, imp.slowFrac);
                }
                if (imp.dotRatio > 0) {
                    target.bleedT = Math.max(target.bleedT, imp.dotDur || 3);
                    target.bleedDps = Math.max(target.bleedDps,
                        u.dmg * imp.dotRatio / Math.max(0.1, imp.dotTick || 1));
                }
            } else if (imp.killBoost > 0) {
                u.atkBuffT = Math.max(u.atkBuffT, 4);
                u.atkBuffFrac += imp.killBoost;
            }
            if (imp.stealFrac > 0) {
                u.hp = Math.min(u.maxHp, u.hp + dmg * imp.stealFrac);
            }
            // 多目标 / 溅射
            if (imp.maxTargets > 1) {
                const list = nearestTargets(u, imp.maxTargets, u.distance + 60);
                for (let i = 0; i < list.length; i++) {
                    const v = list[i];
                    if (v === target) continue;
                    dealDamage(u, v, dmg * 0.75, 'MULTI');
                }
            }
            if (imp.spreadTargets > 0 && imp.spreadFrac > 0) {
                const radius = imp.spreadRange || 90;
                let left = imp.spreadTargets;
                for (let i = 0; i < units.length && left > 0; i++) {
                    const v = units[i];
                    if (!v.alive || v.side === u.side || v === target) continue;
                    if (Math.abs(v.x - target.x) + Math.abs(v.y - target.y) > radius) continue;
                    dealDamage(u, v, dmg * imp.spreadFrac, 'SPREAD');
                    left--;
                }
            }
            // 印记 地震（earthquake）：按概率触发 AoE + 眩晕，带 icd
            if (imp.quakeChance > 0 && imp.quakeMult > 0 && u.quakeIcdT <= 0 && rng() < imp.quakeChance) {
                u.quakeIcdT = imp.quakeIcd || 6;
                for (let i = 0; i < units.length; i++) {
                    const v = units[i];
                    if (!v.alive || v.side === u.side) continue;
                    if (Math.abs(v.x - target.x) + Math.abs(v.y - target.y) > 120) continue;
                    dealDamage(u, v, u.dmg * imp.quakeMult, 'QUAKE');
                    if (v.alive && imp.quakeStun > 0) v.boundT = Math.max(v.boundT, imp.quakeStun);
                }
            }
        }

        // pierce：对目标附近其它敌人 50% 溅射（不递归触发溅射）
        if (mods.pierce > 0 && target.side === 'enemy') {
            let extra = Math.floor(mods.pierce);
            for (let i = 0; i < units.length && extra > 0; i++) {
                const v = units[i];
                if (!v.alive || v.side !== 'enemy' || v.id === target.id) continue;
                if (Math.abs(v.x - target.x) + Math.abs(v.y - target.y) > 90) continue;
                v.hp -= Math.max(1, dmg * 0.5);
                pending.push({ t: t, type: 'hit', sourceId: u.id, targetId: v.id, value: dmg * 0.5, text: 'PIERCE' });
                killOrRevive(v, u.id);
                extra--;
            }
        }
    };

    /** 立即结算命中（近战 / 投射物落地共用） */
    const resolveHit = (u: SimUnit, target: SimUnit, dmg: number, text?: string): void => {
        dealDamage(u, target, dmg, text);
        applyOnHit(u, target, dmg);
    };

    const attack = (u: SimUnit, target: SimUnit): void => {
        turns++;
        anyAttack = true;
        // 每次命中重新判定条件：首击 / 最后敌人 / 低血 / 失血比例 / 阵亡友军 / 审判波 / Boss 波
        const ctx: ConditionContext = {
            wave: sc.wave, stage: sc.stage, difficulty: sc.difficulty, jungsu: sc.jungsu,
            isBossWave: sc.isBossWave, isJudgementWave: sc.isJudgementWave,
            totalHits: turns, enemyAlive: aliveCount('enemy'), allyDeaths: allyDeaths,
            attackerHpFrac: Math.max(0, Math.min(1, u.hp / Math.max(1, u.maxHp))),
            attackerSide: u.side,
        };
        const cond = evaluateConditions(conditions, ctx);

        let dmg = u.dmg;
        dmg *= (u.side === 'ally') ? mods.allyDmgMul : mods.enemyDmgMul;
        dmg *= (1 + mods.basicAttackDamageBonus + mods.bonusDamage + mods.atkBonus);
        dmg *= (1 + cond.damageBonus);
        dmg *= (1 + Math.max(0, u.atkBuffFrac));
        // 出生随机词条：01/04/05/06/08/09/11/20/21 的 ATK 动态乘区
        if (u.options && u.options.length > 0) {
            dmg *= computeRandomOptionAtkMul(u.options, {
                firstHitUsed: u.hasAttacked,
                isBattleMode: true,
                enemyCount: aliveCount('enemy'),
                currentHp: u.hp,
                maxHp: u.maxHp,
                deadAllyCount: allyDeaths,
                isJudgementWave: sc.isJudgementWave,
                isBossWave: sc.isBossWave,
            });
        }
        // 攻击计数（印记隔击 / Boss 交替重击 / 训练书 38 连射共用）
        u.atkCount++;
        // 商店道具：Battle Cry / Solitary Oath / 训练书 38 连射 / 37 首次交战
        if (u.side === 'ally') {
            const alive = aliveCount('ally');
            if (mods.battleCryAtk > 0 && alive >= mods.battleCryMinAllies) {
                dmg *= (1 + Math.max(0, mods.battleCryAtk));
            }
            if (mods.solitaryAtk > 0 && alive <= mods.solitaryMaxAllies) {
                dmg *= (1 + Math.max(0, mods.solitaryAtk));
            }
            if (u.volleyEvery > 0 && u.volleyBonus > 0 && (u.atkCount % u.volleyEvery) === 0) {
                dmg *= (1 + u.volleyBonus);
            }
            if (u.engageDR > 0 && !u.hasAttacked) {
                u.engageDRT = Math.max(u.engageDRT, u.engageDRDur || 6);
            }
        }
        // Hunter's Mark：敌方目标承伤加成
        if (target.side === 'enemy' && mods.enemyDamageTaken > 0) {
            dmg *= (1 + Math.max(0, mods.enemyDamageTaken));
        }
        u.hasAttacked = true;
        // damageTakenBonus：友军受伤加成（词条08 Madness 的负面效果），目标为友军时额外加伤
        if (target.side === 'ally') dmg *= (1 + Math.max(0, mods.damageTakenBonus));
        if (target.side === 'ally') dmg *= (1 - Math.max(0, Math.min(0.9, mods.damageReduction)));

        // 印记：隔击强化 / 每 N 击追加
        const imp: any = u.imp || null;
        if (imp) {
            if (imp.nextHitMult > 1 && (u.atkCount % 2) === 0) dmg *= imp.nextHitMult;
            if (imp.extraHitEvery > 0 && imp.extraHitFrac > 0 && (u.atkCount % imp.extraHitEvery) === 0) {
                dmg *= (1 + imp.extraHitFrac);
            }
        }

        let text: string | undefined;
        if (mods.currentHpDamage > 0) dmg += Math.max(0, target.hp) * mods.currentHpDamage;

        // 【审计对齐】原版 boss 没有隐藏的「每 3 次普攻重砸」（ground_slam / crushing_slam
        // 是 돌격병 / 중기병 子类技能，SkillData L456-505），删除本项目自创的 slam 逻辑。

        // 远程（射程 >= 70）先发射投射物，飞行后结算；近战立即命中
        const rangedFire = Math.max(u.distance, target.distance) >= 70 && !u.passThrough;
        if (rangedFire) {
            projectiles.push({
                id: projSeq++, side: u.side, srcId: u.id, targetId: target.id,
                x: u.x, y: u.y, tx: target.x, ty: target.y,
                dmg: dmg, text: text,
                speed: 420 + Math.min(160, u.distance),
                kind: u.role === 'boss' ? 1 : 0,
                life: 3,
            });
            pending.push({ t: t, type: 'projectile', sourceId: u.id, targetId: target.id });
        } else {
            resolveHit(u, target, dmg, text);
        }
    };

    /**
     * 通用技能释放（SkillData.runtime 驱动）。
     * 覆盖原版 48 个技能的主要语义：无敌/反射、增攻/减伤/嘲讽、多目标爆发、
     * 流血/减速/束缚、治疗、召唤。数值全部读 runtime 字段，不为每个技能单独写死。
     */
    const castSkill = (u: SimUnit): void => {
        const sk = u.skill;
        if (!sk || !sk.runtime) return;
        const rt: any = sk.runtime;
        if (u.rank < Math.max(1, Number(rt.minRank) || 1)) {
            u.skillCd = Math.max(0.5, Number(rt.cooldown) || 4);
            return;
        }
        const pad = Number(rt.triggerRangePadding) || 0;
        const rangeExtra = Number(rt.range) || 0;
        const touch = u.distance + pad + rangeExtra;

        if (rt.requireNearbyEnemy) {
            const near = nearestTargets(u, 1, u.distance + pad);
            if (near.length === 0) return; // 保持就绪，等敌人靠近
        }

        const dur = Math.max(0, Number(rt.duration) || 0);
        u.skillCd = Math.max(0.25, Number(rt.cooldown) || 4);
        pending.push({ t: t, type: 'skill', sourceId: u.id, text: String(sk.nameEn || 'SKILL') });

        // 1) 防御：无敌 + 反射 + 禁攻
        if (rt.invulnerableWhileActive) {
            u.invulnT = Math.max(u.invulnT, dur || 1);
            if (rt.suppressAttackWhileActive) u.suppressT = Math.max(u.suppressT, dur || 1);
        }
        if (Number(rt.reflectFrac) > 0) u.reflectFrac = Math.max(u.reflectFrac, Number(rt.reflectFrac));
        if (Number(rt.blockDuration) > 0) u.invulnT = Math.max(u.invulnT, Number(rt.blockDuration));

        // 2) 增攻 / 减伤 / 嘲讽（作用于自己或范围内友军）
        const buffRadius = rangeExtra > 0 ? rangeExtra : 160;
        if (Number(rt.atkBuffFrac) > 0) {
            for (let i = 0; i < units.length; i++) {
                const v = units[i];
                if (!v.alive || v.side !== u.side) continue;
                if (Math.abs(v.x - u.x) + Math.abs(v.y - u.y) > buffRadius) continue;
                v.atkBuffT = Math.max(v.atkBuffT, dur || 3);
                v.atkBuffFrac = Math.max(v.atkBuffFrac, Number(rt.atkBuffFrac));
            }
        }
        if (Number(rt.damageReduction) > 0) {
            u.dmgReduceT = Math.max(u.dmgReduceT, dur || 3);
            u.dmgReduce = Math.max(u.dmgReduce, Number(rt.damageReduction));
        }
        if (Number(rt.tauntRadius) > 0 || /challenge/i.test(String(rt.kind))) {
            u.tauntT = Math.max(u.tauntT, dur || 3);
        }

        // 3) 治疗（HealingField / HealingSanctuary）
        if (Number(rt.healAmount) > 0 || Number(rt.healFrac) > 0 || Number(rt.healFracOfMaxHp) > 0) {
            const maxT = Math.max(1, Number(rt.maxTargets) || 3);
            const tickCount = Math.max(1, Math.round((dur || 0.5) / Math.max(0.1, Number(rt.interval) || 1)));
            let healed = 0;
            for (let i = 0; i < units.length && healed < maxT; i++) {
                const v = units[i];
                if (!v.alive || v.side !== u.side || v === u) continue;
                if (rangeExtra > 0 && Math.abs(v.x - u.x) + Math.abs(v.y - u.y) > rangeExtra) continue;
                const amount = (Number(rt.healAmount) || 0)
                    + v.maxHp * ((Number(rt.healFrac) || 0) + (Number(rt.healFracOfMaxHp) || 0)) * tickCount;
                if (amount <= 0) continue;
                v.hp = Math.min(v.maxHp, v.hp + amount);
                pending.push({ t: t, type: 'heal', sourceId: u.id, targetId: v.id, value: amount });
                healed++;
            }
        }

        // 4) 自体血祭（BloodPrice）
        if (Number(rt.hpCostFrac) > 0) u.hp = Math.max(1, u.hp - u.maxHp * Number(rt.hpCostFrac));

        // 5) 召唤（Druid 召兽 / Grimwolf Orc 召狼）；单场单位总数设上限，防止无限叠单位拖垮模拟
        if (rt.summonSym && units.length < 80) {
            const hpMul = Number(rt.summonHpFrac) || 0.4;
            const atkMul = Number(rt.summonAtkFrac) || 0.4;
            const count = Math.max(1, Math.floor(Number(rt.summonCount) || 1));
            for (let si = 0; si < count && units.length < 80; si++) {
                const summon: SimUnit = {
                    id: units.length, side: u.side, kind: String(rt.summonSym),
                    x: Math.max(4, u.x - 14 - si * 12), y: u.y, hp: u.maxHp * hpMul, maxHp: u.maxHp * hpMul,
                    alive: true, anim: 'idle' as AnimKind, animT: 0, targetId: -1, atkCd: 0,
                    dmg: Math.max(1, u.dmg * atkMul), atkPeriod: 1,
                    spawnT: 0, spawnRamp: 0.15, spawnGrace: 0.25,
                    distance: 40, speed: u.speed, role: 'warrior', passThrough: false,
                    revived: false, boundT: 0, survivalUsed: false,
                    skill: null, rank: 1, skillCd: 0,
                    invulnT: 0, suppressT: 0, slowT: 0, slowFrac: 0,
                    atkBuffT: 0, atkBuffFrac: 0, dmgReduceT: 0, dmgReduce: 0,
                    tauntT: 0, reflectFrac: 0, bleedT: 0, bleedDps: 0, bleedAcc: 0,
                    options: null, hasAttacked: false,
                    engageDR: 0, engageDRT: 0, engageDRDur: 6, volleyEvery: 0, volleyBonus: 0, atkCount: 0,
                    imp: neutralImprintAgg(),
                    quakeIcdT: 0, exploded: false,
                    // 召唤狼冲出战场不扣基地 HP（battlefield.lua noBaseDamage）
                    noBaseDamage: !!rt.summonNoBaseDamage,
                    // 原版召唤物有生存时限（Wolf 15s / battlefield_update_big_chunk 10408）
                    lifeT: Math.max(0, Number(rt.summonLifeSec) || 0),
                };
                units.push(summon);
                pending.push({ t: t, type: 'spawn', sourceId: u.id, targetId: summon.id, text: 'SUMMON' });
            }
        }

        // 6) 爆发/多目标攻击
        if (Number(rt.dmgMul) > 0 || Number(rt.maxTargets) > 0 || rt.target === 'enemy') {
            const maxT = Math.max(1, Number(rt.maxTargets) || 1);
            const targets = nearestTargets(u, maxT, Math.max(touch, u.distance + pad + 60));
            if (targets.length === 0) return;
            const hits = Math.max(1, Number(rt.hitCount) || 1);
            const base = u.dmg * (Number(rt.dmgMul) || 1)
                * (u.side === 'ally' ? mods.allyDmgMul : mods.enemyDmgMul)
                * (1 + Math.max(0, u.atkBuffFrac))
                * (1 + (u.imp && u.imp.skillDmg ? u.imp.skillDmg : 0))
                * (1 + mods.basicAttackDamageBonus + mods.bonusDamage + mods.atkBonus);
            for (let k = 0; k < targets.length; k++) {
                const v = targets[k];
                for (let h = 0; h < hits && v.alive; h++) {
                    dealDamage(u, v, base, String(sk.nameEn || 'SKILL'));
                }
                if (Number(rt.bindDur) > 0 && v.alive) v.boundT = Math.max(v.boundT, Number(rt.bindDur));
                if (Number(rt.moveSlowFrac) > 0 && v.alive) {
                    v.slowT = Math.max(v.slowT, dur || 3);
                    v.slowFrac = Math.max(v.slowFrac, Number(rt.moveSlowFrac));
                }
                if (Number(rt.bleedDur) > 0 && v.alive) {
                    v.bleedT = Math.max(v.bleedT, Number(rt.bleedDur));
                    v.bleedDps = Math.max(v.bleedDps,
                        u.dmg * (Number(rt.bleedDmgMulPerTick) || 0.2) * (1 / Math.max(0.1, Number(rt.bleedTickInterval) || 1)));
                }
            }
        }
    };

    // Cursed Mushroom：敌人数 >= N 时开场对全体敌人造成当前 HP x% 伤害（每战一次）
    if (mods.mushroomPct > 0) {
        let ec = 0;
        for (let i = 0; i < units.length; i++) if (units[i].alive && units[i].side === 'enemy') ec++;
        if (ec >= Math.max(1, mods.mushroomMinEnemies)) {
            for (let i = 0; i < units.length; i++) {
                const v = units[i];
                if (!v.alive || v.side !== 'enemy') continue;
                const dmg = Math.max(1, v.hp * mods.mushroomPct);
                v.hp -= dmg;
                pending.push({ t: 0, type: 'hit', targetId: v.id, value: dmg, text: 'MUSHROOM' });
                if (v.hp <= 0) killOrRevive(v, -1);
            }
        }
    }

    let win = false;
    let reason: SimResult['reason'] = 'timeout';

    while (t < maxSec) {
        // 基地扣血缓冲结算（battlefield.lua baseDamageTimer=0.5 + baseDamageBuffer）
        if (baseDmgTimer > 0) {
            baseDmgTimer -= dt;
            if (baseDmgTimer <= 0 && baseDmgBuffer > 0) {
                // 审判 / Boss 波（suddenDeathWave）：任何破防 → 基地 HP 立即归 0
                baseHp = sc.isSuddenDeath ? 0 : Math.max(0, baseHp - baseDmgBuffer);
                pending.push({ t: t, type: 'baseHit', sourceId: 0, value: baseDmgBuffer, text: 'BASE' });
                baseDmgBuffer = 0;
                baseDmgTimer = 0;
            }
        }
        for (let i = 0; i < units.length; i++) {
            const u = units[i];
            if (!u.alive) continue;
            u.animT += dt;
            // 原版入场加速（battlefield.lua 5715-5717 / 6755-6757）：
            // rampU = min(1, spawnT / spawnRamp)，rampMul = rampU²（ease-in quad）
            u.spawnT += dt;
            const rampU = Math.min(1, u.spawnT / Math.max(0.05, u.spawnRamp));
            const rampMul = rampU * rampU;

            // ---- 技能 / 状态计时 ----
            if (u.invulnT > 0) u.invulnT = Math.max(0, u.invulnT - dt);
            if (u.suppressT > 0) u.suppressT = Math.max(0, u.suppressT - dt);
            if (u.slowT > 0) {
                u.slowT = Math.max(0, u.slowT - dt);
                if (u.slowT <= 0) u.slowFrac = 0;
            }
            if (u.atkBuffT > 0) {
                u.atkBuffT = Math.max(0, u.atkBuffT - dt);
                if (u.atkBuffT <= 0) u.atkBuffFrac = 0;
            }
            if (u.dmgReduceT > 0) {
                u.dmgReduceT = Math.max(0, u.dmgReduceT - dt);
                if (u.dmgReduceT <= 0) u.dmgReduce = 0;
            }
            if (u.tauntT > 0) u.tauntT = Math.max(0, u.tauntT - dt);
            if (u.quakeIcdT > 0) u.quakeIcdT = Math.max(0, u.quakeIcdT - dt);
            if (u.engageDRT > 0) u.engageDRT = Math.max(0, u.engageDRT - dt);
            // First Aid：每战一次，为 HP<=30% 的友军回复最大 HP x%
            if (!firstAidUsed && mods.firstAidPct > 0 && u.side === 'ally') {
                let low: SimUnit | null = null;
                let lowFrac = 0.3;
                for (let k = 0; k < units.length; k++) {
                    const v = units[k];
                    if (!v.alive || v.side !== 'ally') continue;
                    const frac = v.hp / Math.max(1, v.maxHp);
                    if (frac <= lowFrac) { lowFrac = frac; low = v; }
                }
                if (low) {
                    const heal = Math.max(1, low.maxHp * mods.firstAidPct);
                    low.hp = Math.min(low.maxHp, low.hp + heal);
                    pending.push({ t: t, type: 'heal', targetId: low.id, value: heal, text: 'FIRST AID' });
                    firstAidUsed = true;
                }
            }
            if (u.bleedT > 0 && u.bleedDps > 0) {
                u.bleedT = Math.max(0, u.bleedT - dt);
                u.hp -= u.bleedDps * dt;
                u.bleedAcc += dt;
                if (u.bleedAcc >= 0.5) {
                    u.bleedAcc = 0;
                    pending.push({ t: t, type: 'hit', targetId: u.id, value: u.bleedDps * 0.5, text: 'BLEED' });
                }
                if (u.hp <= 0) { killOrRevive(u, -1); continue; }
            }
            if (u.skill && u.suppressT <= 0) {
                u.skillCd -= dt;
                if (u.skillCd <= 0) castSkill(u);
                if (!u.alive) continue;
            }

            if (u.boundT > 0) {
                u.boundT = Math.max(0, u.boundT - dt);
                setAnim(u, 'idle');
                continue;
            }

            // 突破到基地：进入扣血缓冲（battlefield.lua baseDamageTimer=0.5 + baseDamageBuffer），
            // 0.5s 后统一结算 —— 同帧多个突破合并为一次扣血。
            // 召唤狼（Grimwolf Orc 的 noBaseDamage）冲出战场不扣 HP（battlefield.lua 18193）
            if (u.side === 'enemy' && u.x <= 0) {
                if (!u.noBaseDamage) {
                    baseDmgBuffer += 1;
                    baseDmgTimer = 0.5;
                }
                u.alive = false;
                u.hp = 0;
                setAnim(u, 'dead');
                enemyDeaths++;
                continue;
            }

            // 召唤物生存时限（原版 Wolf 15s，超时消失不扣血）
            if (u.lifeT > 0) {
                u.lifeT -= dt;
                if (u.lifeT <= 0) {
                    u.alive = false;
                    u.hp = 0;
                    setAnim(u, 'dead');
                    continue;
                }
            }

            // passThrough 敌人不索敌，直冲基地
            if (u.side === 'enemy' && u.passThrough) {
                u.x -= u.speed * rampMul * dt;
                u.y += Math.sin(t * 2 + u.id) * dt * 4;
                setAnim(u, 'walk');
                u.targetId = -1;
                continue;
            }

            const target = nearestTarget(u);
            if (!target) {
                // 没有敌人目标时：敌军继续向基地推进（原版 pass 判定），友军原地待命
                if (u.side === 'enemy') {
                    setAnim(u, 'walk');
                    u.speed = Math.max(1, u.speed);
                    u.x -= u.speed * rampMul * (1 - Math.max(0, Math.min(0.9, u.slowFrac))) * dt;
                } else {
                    setAnim(u, 'idle');
                }
                u.targetId = -1;
                continue;
            }
            u.targetId = target.id;

            const dx = target.x - u.x;
            const dy = target.y - u.y;
            const dist = Math.sqrt(dx * dx + dy * dy);

            if (dist <= u.distance) {
                if (u.suppressT > 0) {
                    // 防御姿态期间不攻击（guard_stance suppressAttackWhileActive）
                    setAnim(u, 'idle');
                    u.atkCd = Math.max(u.atkCd, 0.1);
                } else {
                    setAnim(u, 'attack');
                    const rate = u.side === 'ally'
                        ? Math.max(0.1, mods.allyAspdMul + mods.aspdBonus + condAspdBonus)
                        : 1;
                    u.atkCd -= dt * rate;
                    if (u.atkCd <= 0) {
                        attack(u, target);
                        u.atkCd = u.atkPeriod;
                    }
                }
            } else {
                setAnim(u, 'walk');
                const step = u.speed * rampMul * (1 - Math.max(0, Math.min(0.9, u.slowFrac))) * dt;
                const mx = Math.min(step, Math.abs(dx));
                const my = Math.min(step * 0.25, Math.abs(dy));
                u.x += (dx > 0 ? 1 : -1) * mx;
                u.y += (dy > 0 ? 1 : -1) * my;
                u.atkCd = Math.max(0, u.atkCd - dt * 0.25);
            }
        }

        // ---- 投射物飞行与落地结算（远程先发射、飞行后命中） ----
        for (let i = projectiles.length - 1; i >= 0; i--) {
            const pr = projectiles[i];
            pr.life -= dt;
            const tgt = units[pr.targetId];
            if (tgt && tgt.alive) { pr.tx = tgt.x; pr.ty = tgt.y; }
            const pdx = pr.tx - pr.x;
            const pdy = pr.ty - pr.y;
            const pd = Math.sqrt(pdx * pdx + pdy * pdy);
            const step = pr.speed * dt;
            if (pr.life <= 0) { projectiles.splice(i, 1); continue; }
            if (pd <= Math.max(step, 10)) {
                projectiles.splice(i, 1);
                if (!tgt || !tgt.alive) continue;   // 目标已死：箭矢落空
                const src = units[pr.srcId];
                if (src && src.alive) {
                    resolveHit(src, tgt, pr.dmg, pr.text);
                } else {
                    tgt.hp -= pr.dmg;
                    pending.push({
                        t: t, type: 'hit', sourceId: pr.srcId, targetId: tgt.id,
                        value: pr.dmg, text: pr.text,
                    });
                    killOrRevive(tgt, pr.srcId);
                }
            } else {
                pr.x += (pdx / pd) * step;
                pr.y += (pdy / pd) * step;
            }
        }

        // healPct：每 5 秒按最大生命百分比给存活友军回血
        if (mods.healPct > 0) {
            healTimer += dt;
            if (healTimer >= 5) {
                healTimer = 0;
                for (let i = 0; i < units.length; i++) {
                    const u = units[i];
                    if (u.alive && u.side === 'ally') {
                        u.hp = Math.min(u.maxHp, u.hp + u.maxHp * mods.healPct);
                    }
                }
                pending.push({ t: t, type: 'heal', value: mods.healPct, text: 'HEAL' });
            }
        }

        if (anyAttack) phase = 'fighting';
        t += dt;
        tickIdx++;
        if (tickIdx % stride === 0) pushFrame(phase);

        // 先判基地（审判/Boss 波破防即 baseHp=0，必须优先于“敌人全灭”判胜）
        if (baseHp <= 0) { win = false; reason = 'base_destroyed'; break; }
        if (aliveCount('enemy') === 0) {
            // 原版 victory = anyAllyAlive or not baseDamaged（battlefield.lua L7924-7939）
            const anyAlly = aliveCount('ally') > 0;
            win = anyAlly || baseHp === startBaseHp;
            reason = win ? 'enemies_cleared' : 'army_wiped';
            break;
        }
        // 友军全灭不再立即结束：敌人会继续推进到基地造成突破伤害（原版行为）
    }

    if (reason === 'timeout') {
        const a = hpLeft('ally');
        const e = hpLeft('enemy');
        win = a >= e && a > 0;
    }

    const allyHp = hpLeft('ally');
    const enemyHp = hpLeft('enemy');
    pushFrame('over', [{ t: t, type: 'end', text: win ? 'VICTORY' : 'DEFEAT' }]);

    return {
        win: win,
        frames: frames,
        durationSec: t,
        allyDeaths: allyDeaths,
        enemyDeaths: enemyDeaths,
        casualties: allyDeaths,
        turns: turns,
        armyPower: armyPower,
        enemyPower: enemyPower,
        reward: win ? 500 : 410,
        allyHpLeft: allyHp,
        enemyHpLeft: enemyHp,
        reason: reason,
        baseHpLeft: baseHp,
    };
}
