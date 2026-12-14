/**
 * 印记注册表（数据驱动）。
 *
 * 忠实移植自 LÖVE2D 原型 SlotBound：
 *   - 32 条单位【印记】来自 src/data/constants.lua 的 M.imprint.definitions
 *     （fortify / pierce / brace / volley / blind / transfer / overdrive / relentless /
 *      bash / knockback / poison / block / lifesteal / self_destruct / fear / chain /
 *      chill / enlarge / execute / earthquake / annihilation / meteor / shadow_clone /
 *      panther_fury / revival / majesty / ruin / colossus_descent / overlord /
 *      undying_soul / timeless / amplify）
 *   - 其余【元印记】来自 src/data/randomoption.lua（전투 본능 등 22 条升级选项），
 *     以及原型“印记升级(imprint)”概念的品阶/暴击类永久升级。
 *
 * effect.type 覆盖：'combat'（单位战斗行为）、'stat_mult'（HP/ATK/ASPD/power 乘区）、
 *   'spawn_prob'（刷出品阶概率）、'score_mult'、'coin_mult'、'crit'。
 *
 * 本文件不依赖 Cocos，可在 Node 下直接加载（测试用）。
 */

import { GAME_CONFIG } from '../../Model/Config/GameConfig';
import type { GradeKey, SymbolKey } from '../../Model/Config/GameConfig';

export interface MarkEffect {
    type: string;
    params: any;
}

export interface MarkDef {
    id: string;
    key: string;
    name: string;
    desc: string;
    /** 0..1 RGBA，与 Lua / GAME_CONFIG 配色一致；Cocos 侧使用前需 *255 */
    glowColor?: [number, number, number, number];
    /** 可选：绑定到某个 slot 符号；缺省为全局印记 */
    symbol?: SymbolKey;
    effect: MarkEffect;
}

export type StatBlock = { hp: number; atk: number; aspd: number; power: number };

const GLOW: Record<string, [number, number, number, number]> = {
    buff: [0.6, 0.85, 0.65, 1],    // advanced 绿
    spawn: [0.6, 0.75, 1.0, 1],    // rare 蓝
    body: [1.0, 0.65, 0.25, 1],    // legendary 橙
    debuff: [0.8, 0.4, 1.0, 1],    // prism 紫
};

// ---- 32 条单位战斗印记（来自 constants.lua M.imprint.definitions）----
interface RawMark {
    id: string;
    key: string;
    name: string;
    desc: string;
    tag: string;
    effect: MarkEffect;
    symbol?: SymbolKey;
}

const COMBAT_RAW: RawMark[] = [
    { id: 'fortify', key: 'fortify', name: 'Fortify', desc: 'DMG taken -15%', tag: 'buff',
        effect: { type: 'combat', params: { ability: 'fortify', stats: { damageReduction: 0.15 } } } },
    { id: 'pierce', key: 'pierce', name: 'Pierce', desc: 'Basic attacks pierce up to 1 additional target', tag: 'buff',
        effect: { type: 'combat', params: { ability: 'pierce', stats: { maxPierceTargets: 1 } } } },
    { id: 'brace', key: 'brace', name: 'Buildup', desc: 'After attacking, empower next hit +25% dmg', tag: 'buff',
        effect: { type: 'combat', params: { ability: 'brace', stats: { nextHitDamageMult: 1.25, afterAttackDelay: 0.25 } } } },
    { id: 'volley', key: 'volley', name: 'Volley', desc: 'Every 3rd attack: strike same target again for 40% dmg', tag: 'spawn',
        effect: { type: 'combat', params: { ability: 'volley', stats: { every: 3, extraHitFrac: 0.40 } } } },
    { id: 'blind', key: 'blind', name: 'Blind', desc: '16% chance on attack: blind target for 0.4s (attacks miss)', tag: 'buff',
        effect: { type: 'combat', params: { ability: 'blind', stats: { chance: 0.16, blindDur: 0.4, icd: 2.0 } } } },
    { id: 'transfer', key: 'transfer', name: 'Transfer', desc: 'On attack: spread 40% dmg to 1 nearby enemy', tag: 'buff',
        effect: { type: 'combat', params: { ability: 'transfer', stats: { spreadFrac: 0.40, spreadTargets: 1, spreadRange: 36 } } } },
    { id: 'overdrive', key: 'overdrive', name: 'Overdrive', desc: 'On kill: next attack +75% dmg', tag: 'buff',
        effect: { type: 'combat', params: { ability: 'overdrive', stats: { killDamageBoost: 0.75 } } } },
    { id: 'relentless', key: 'relentless', name: 'Relentless', desc: 'ASPD +4% per consecutive attack (max 4 stacks)', tag: 'buff',
        effect: { type: 'combat', params: { ability: 'relentless', stats: { aspdPerStack: 0.04, maxStacks: 4, resetAfter: 0.50 } } } },
    { id: 'bash', key: 'bash', name: 'Bash', desc: '18% chance on attack: stun target for 0.5s', tag: 'buff',
        effect: { type: 'combat', params: { ability: 'bash', stats: { chance: 0.18, stunDur: 0.5, icd: 2.0 } } } },
    { id: 'knockback', key: 'knockback', name: 'Knockback', desc: '22% chance on attack: slightly knock back target', tag: 'body',
        effect: { type: 'combat', params: { ability: 'knockback', stats: { chance: 0.22, knockbackDist: 20, icd: 1.5 } } } },
    { id: 'poison', key: 'poison', name: 'Poison', desc: '25% chance on attack: poison target (lasts 2s)', tag: 'buff',
        effect: { type: 'combat', params: { ability: 'poison', stats: { chance: 0.25, duration: 2.0, maxHPFrac: 0.012, maxStacks: 1, tickInterval: 0.5 } } } },
    { id: 'block', key: 'block', name: 'Block', desc: '15% chance to block incoming attacks', tag: 'buff',
        effect: { type: 'combat', params: { ability: 'block', stats: { blockProb: 0.15 } } } },
    { id: 'lifesteal', key: 'lifesteal', name: 'Lifesteal', desc: 'Recover 6% of dmg dealt as HP', tag: 'buff',
        effect: { type: 'combat', params: { ability: 'lifesteal', stats: { stealFrac: 0.06 } } } },
    { id: 'self_destruct', key: 'self_destruct', name: 'Self-Destruct', desc: 'On death: explode dealing 200% ATK to nearby enemies', tag: 'body',
        effect: { type: 'combat', params: { ability: 'self_destruct', stats: { atkDamageFrac: 2.00 } } } },
    { id: 'fear', key: 'fear', name: 'Fear', desc: '12% chance on attack: frighten target to flee briefly', tag: 'body',
        effect: { type: 'combat', params: { ability: 'fear', stats: { chance: 0.12, duration: 0.8 } } } },
    { id: 'chain', key: 'chain', name: 'Chain', desc: 'On hit: chain to 1 nearest enemy', tag: 'spawn',
        effect: { type: 'combat', params: { ability: 'chain', stats: { chance: 0.30, bounceDamageFrac: 0.60, bounces: 1 } } } },
    { id: 'chill', key: 'chill', name: 'Chill', desc: 'On attack: slow target\'s move & ASPD by 30%', tag: 'buff',
        effect: { type: 'combat', params: { ability: 'chill', stats: { slowFrac: 0.30, dur: 2.0 } } } },
    { id: 'enlarge', key: 'enlarge', name: 'Enlarge', desc: '15% chance when hit: become Giant for 4s', tag: 'buff',
        effect: { type: 'combat', params: { ability: 'enlarge', stats: { duration: 4, hpBoost: 0.30, atkBoost: 0.25, chance: 0.15 } } } },
    { id: 'execute', key: 'execute', name: 'Execute', desc: 'On direct attack: instantly kill non-boss at <=12% HP', tag: 'buff',
        effect: { type: 'combat', params: { ability: 'execute', stats: { threshold: 0.12 } } } },
    { id: 'earthquake', key: 'earthquake', name: 'Earthquake', desc: '8% chance on hit: 220% ATK to all enemies + stun', tag: 'body',
        effect: { type: 'combat', params: { ability: 'earthquake', stats: { damageMult: 2.20, chance: 0.08, icd: 6.0, stunDur: 0.8 } } } },
    { id: 'annihilation', key: 'annihilation', name: 'Annihilation', desc: '35% chance: AoE 160% ATK to up to 5 nearby enemies', tag: 'spawn',
        effect: { type: 'combat', params: { ability: 'annihilation', stats: { damageMult: 1.60, chance: 0.35, maxTargets: 5, range: 60 } } } },
    { id: 'meteor', key: 'meteor', name: 'Meteor', desc: '10% chance: drop a Meteor (280% dmg)', tag: 'spawn',
        effect: { type: 'combat', params: { ability: 'meteor', stats: { damageMult: 2.80, chance: 0.10, icd: 8.0 } } } },
    { id: 'shadow_clone', key: 'shadow_clone', name: 'Shadow Clone', desc: 'Summon a clone to fight alongside you. Respawns after 2s', tag: 'spawn',
        effect: { type: 'combat', params: { ability: 'shadow_clone', stats: { hpFrac: 0.55, atkFrac: 0.70, dur: 8, respawn: 2 } } } },
    { id: 'panther_fury', key: 'panther_fury', name: 'Panther Fury', desc: 'Summon a Panther (HP 40%, ATK 55%)', tag: 'spawn',
        effect: { type: 'combat', params: { ability: 'panther_fury', stats: { hpFrac: 0.40, atkFrac: 0.55, dur: 10, cooldown: 5 } } } },
    { id: 'revival', key: 'revival', name: 'Revival', desc: 'Revive once at 40% HP with +20% ATK for 4s', tag: 'buff',
        effect: { type: 'combat', params: { ability: 'revival', stats: { hpFrac: 0.40, atkBoost: 0.20, duration: 4 } } } },
    { id: 'majesty', key: 'majesty', name: 'Majesty', desc: 'Presence: all enemies -12% ATK, -15% Max HP', tag: 'debuff',
        effect: { type: 'combat', params: { ability: 'majesty', stats: { atkDebuff: 0.12, hpDebuff: 0.15 } } } },
    { id: 'ruin', key: 'ruin', name: 'Ruin', desc: 'Presence: all enemies take 6% ATK as DoT/sec', tag: 'buff',
        effect: { type: 'combat', params: { ability: 'ruin', stats: { dotRatio: 0.06 } } } },
    { id: 'colossus_descent', key: 'colossus_descent', name: 'Colossus', desc: 'Summon a Colossus (HP 200%, ATK 40%)', tag: 'spawn',
        effect: { type: 'combat', params: { ability: 'colossus_descent', stats: { hpFrac: 2.00, atkFrac: 0.40, skillDmg: 1.00, stun: 0.0, respawn: 3, skillEvery: 5, skillTargets: 5, knockback: 20 } } } },
    { id: 'overlord', key: 'overlord', name: 'Overlord', desc: 'Turn up to 2 slain enemies into followers', tag: 'spawn',
        effect: { type: 'combat', params: { ability: 'overlord', stats: { maxFollowers: 2, pwrMul: 1.00 } } } },
    { id: 'undying_soul', key: 'undying_soul', name: 'Undying Soul', desc: 'On death: remain in battle as a Soul (40% ATK)', tag: 'buff',
        effect: { type: 'combat', params: { ability: 'undying_soul', stats: { atkFrac: 0.40 } } } },
    { id: 'timeless', key: 'timeless', name: 'Timeless', desc: '8% chance on attack: stop time for 3s', tag: 'buff',
        effect: { type: 'combat', params: { ability: 'timeless', stats: { chance: 0.08, duration: 3, icd: 5 } } } },
    { id: 'amplify', key: 'amplify', name: 'Amplify (Skill)', desc: 'Skill size +30%', tag: 'buff',
        effect: { type: 'combat', params: { ability: 'amplify', stats: { skillRangeMult: 1.30 } } } },
];

// ---- 元印记（来自 randomoption.lua + 原型“印记升级”概念的品阶/暴击永久升级）----
const META_RAW: RawMark[] = [
    // stat_mult · ATK
    { id: 'meta_atk_instinct', key: 'atk_instinct', name: 'Battle Instinct', desc: 'ATK +8%', tag: 'buff',
        effect: { type: 'stat_mult', params: { stat: 'atk', mult: 1.08 } } },
    { id: 'meta_atk_judgment', key: 'atk_judgment', name: 'Decisive Day', desc: 'ATK +40% on Judge waves', tag: 'buff',
        effect: { type: 'stat_mult', params: { stat: 'atk', mult: 1.40 } } },
    { id: 'meta_atk_boss', key: 'atk_boss', name: 'Boss Slayer', desc: 'ATK +40% on Boss waves', tag: 'buff',
        effect: { type: 'stat_mult', params: { stat: 'atk', mult: 1.40 } } },
    { id: 'meta_atk_frenzy', key: 'atk_frenzy', name: 'Frenzy', desc: 'ATK +25%, damage taken +12%', tag: 'buff',
        effect: { type: 'stat_mult', params: { stat: 'atk', mult: 1.25 } } },
    { id: 'meta_atk_desperate', key: 'atk_desperate', name: 'Last Stand', desc: 'ATK +30% below 50% HP', tag: 'buff',
        effect: { type: 'stat_mult', params: { stat: 'atk', mult: 1.30 } } },
    { id: 'meta_atk_finish', key: 'atk_finish', name: 'Finishing Blow', desc: 'ATK +20% on the last enemy', tag: 'buff',
        effect: { type: 'stat_mult', params: { stat: 'atk', mult: 1.20 } } },
    { id: 'meta_atk_bloodbath', key: 'atk_bloodbath', name: 'Blood Tribute', desc: 'ATK up to +45% by lost HP', tag: 'buff',
        effect: { type: 'stat_mult', params: { stat: 'atk', mult: 1.45 } } },
    { id: 'meta_atk_bloodbattle', key: 'atk_bloodbattle', name: 'Bloodbath', desc: 'ATK +6% per fallen ally', tag: 'buff',
        effect: { type: 'stat_mult', params: { stat: 'atk', mult: 1.06 } } },
    // stat_mult · HP
    { id: 'meta_hp_survival', key: 'hp_survival', name: 'Survival Instinct', desc: 'HP +10%', tag: 'buff',
        effect: { type: 'stat_mult', params: { stat: 'hp', mult: 1.10 } } },
    { id: 'meta_hp_lunchbox', key: 'hp_lunchbox', name: 'Lunchbox', desc: 'HP +2% on absorb', tag: 'buff',
        effect: { type: 'stat_mult', params: { stat: 'hp', mult: 1.02 } } },
    // stat_mult · ASPD
    { id: 'meta_aspd_reflex', key: 'aspd_reflex', name: 'Reflexes', desc: 'ASPD +6%', tag: 'buff',
        effect: { type: 'stat_mult', params: { stat: 'aspd', mult: 1.06 } } },
    { id: 'meta_aspd_essence', key: 'aspd_essence', name: 'Essence Surge', desc: 'ASPD +5% per essence held', tag: 'buff',
        effect: { type: 'stat_mult', params: { stat: 'aspd', mult: 1.05 } } },
    { id: 'meta_aspd_adapt', key: 'aspd_adapt', name: 'Adaptation', desc: 'Move & attack speed +5%', tag: 'buff',
        effect: { type: 'stat_mult', params: { stat: 'aspd', mult: 1.05 } } },
    // coin_mult
    { id: 'meta_coin_goldegg', key: 'coin_goldegg', name: 'Golden Egg', desc: 'Gold +10% on absorb', tag: 'buff',
        effect: { type: 'coin_mult', params: { mult: 1.10 } } },
    { id: 'meta_coin_emergency', key: 'coin_emergency', name: 'Emergency Fund', desc: 'Gold +15% on absorb', tag: 'buff',
        effect: { type: 'coin_mult', params: { mult: 1.15 } } },
    { id: 'meta_coin_abundance', key: 'coin_abundance', name: 'Stored Abundance', desc: 'Gold +10% per wave clear with enough essences', tag: 'buff',
        effect: { type: 'coin_mult', params: { mult: 1.10 } } },
    { id: 'meta_coin_vip', key: 'coin_vip', name: 'VIP Pass', desc: 'First spin cost -20% each round', tag: 'buff',
        effect: { type: 'coin_mult', params: { mult: 0.80 } } },
    // score_mult
    { id: 'meta_score_regular', key: 'score_regular', name: 'Regular Customer', desc: 'Free shop reroll on wave survive (score +5%)', tag: 'buff',
        effect: { type: 'score_mult', params: { mult: 1.05 } } },
    // spawn_prob（原型“印记升级”概念的品阶永久升级）
    { id: 'meta_spawn_adv', key: 'spawn_adv', name: 'Quality Up I', desc: 'Higher advanced unit spawn chance', tag: 'spawn',
        effect: { type: 'spawn_prob', params: { grades: { advanced: 0.10 } } } },
    { id: 'meta_spawn_rare', key: 'spawn_rare', name: 'Quality Up II', desc: 'Higher rare unit spawn chance', tag: 'spawn',
        effect: { type: 'spawn_prob', params: { grades: { rare: 0.05 } } } },
    { id: 'meta_spawn_legend', key: 'spawn_legend', name: 'Omen of Legend', desc: 'Higher legendary unit spawn chance', tag: 'spawn',
        effect: { type: 'spawn_prob', params: { grades: { legendary: 0.02 } } } },
];

function build(raw: RawMark): MarkDef {
    const glow = GLOW[raw.tag] || GLOW.buff;
    return {
        id: raw.id,
        key: raw.key,
        name: raw.name,
        desc: raw.desc,
        glowColor: glow,
        symbol: raw.symbol,
        effect: raw.effect,
    };
}

const MARKS: MarkDef[] = [...COMBAT_RAW, ...META_RAW].map(build);
const MARK_MAP: Map<string, MarkDef> = new Map(MARKS.map((m) => [m.id, m]));

export function getAllMarks(): MarkDef[] {
    return MARKS.slice();
}

export function getMark(id: string): MarkDef | undefined {
    return MARK_MAP.get(id);
}

/**
 * 把 stat_mult 类印记累乘到 base 上，返回新值（不修改入参）。
 * 仅处理 effect.type === 'stat_mult' 且 params.stat ∈ {hp,atk,aspd,power}。
 */
export function applyMarks(base: StatBlock, marks: MarkDef[]): StatBlock {
    const out: StatBlock = { hp: base.hp, atk: base.atk, aspd: base.aspd, power: base.power };
    if (!marks || !Array.isArray(marks)) return out;
    for (const m of marks) {
        if (m.effect && m.effect.type === 'stat_mult') {
            const stat = m.effect.params?.stat;
            const mult = m.effect.params?.mult;
            if (typeof mult === 'number' && Number.isFinite(mult) && stat in out) {
                (out as any)[stat] *= mult;
            }
        }
    }
    return out;
}

/**
 * 合并 spawn_prob 类印记到默认刷出品阶概率，返回归一化（和为 1）的概率表。
 * 每个 spawn_prob 印记的 params.grades 是相对默认值的增量（可正可负）。
 */
export function getSpawnProbabilityOverride(
    marks: MarkDef[],
    defaults: Record<GradeKey, number>,
): Record<GradeKey, number> {
    const grades: GradeKey[] = GAME_CONFIG.unitGrades.order;
    const result: Record<GradeKey, number> = { ...(defaults || ({} as any)) };
    for (const g of grades) {
        if (typeof result[g] !== 'number' || !Number.isFinite(result[g])) result[g] = 0;
    }
    if (marks && Array.isArray(marks)) {
        for (const m of marks) {
            if (m.effect && m.effect.type === 'spawn_prob') {
                const gs = m.effect.params?.grades;
                if (gs && typeof gs === 'object') {
                    for (const g of grades) {
                        const d = gs[g];
                        if (typeof d === 'number' && Number.isFinite(d)) result[g] += d;
                    }
                }
            }
        }
    }
    let sum = 0;
    for (const g of grades) sum += Math.max(0, result[g]);
    const norm: Record<GradeKey, number> = {} as any;
    if (sum <= 1e-9) {
        // 全部非正：回退到默认（自身归一化）
        let dsum = 0;
        for (const g of grades) dsum += Math.max(0, (defaults as any)[g] || 0);
        for (const g of grades) norm[g] = dsum > 1e-9 ? Math.max(0, (defaults as any)[g] || 0) / dsum : 0;
        return norm;
    }
    for (const g of grades) norm[g] = Math.max(0, result[g]) / sum;
    return norm;
}
