/**
 * 随机词条 → 单位属性乘区（逐行移植 battlefield.lua L257-380）。
 *
 * 原版每个 roster 单位在出生 / 晋升时 roll 1~N 个 randomOptions，
 * 然后由这些 computeRandomOption*Mul 函数把词条折算成 ATK / HP / ASPD / 射程 / 移速乘区。
 * 之前本项目的词条只存在于「波间三选一」的局内全局词条里，单位身上的词条完全没生效；
 * 本模块补上这条链。
 */

export interface OptionLike {
    id?: string;
    variant?: { value?: string } | null;
    value?: number;
}

/** "12%" / "+8%" / "-5%" → 0.12 / 0.08 / -0.05 */
export function parsePercentValue(v: any): number | null {
    if (typeof v === 'number') return isFinite(v) ? v : null;
    if (typeof v !== 'string') return null;
    const m = /[-+]?\d+(?:\.\d+)?/.exec(v);
    if (!m) return null;
    const n = Number(m[0]);
    if (!isFinite(n)) return null;
    return n / 100;
}

function optValue(o: OptionLike): number | null {
    if (o && o.variant && o.variant.value !== undefined) return parsePercentValue(o.variant.value);
    if (o && o.value !== undefined) return parsePercentValue(o.value);
    return null;
}

export interface AtkContext {
    /** 本场是否已攻击过（词条04 仅首击） */
    firstHitUsed: boolean;
    /** 战斗模式（false = 面板展示，条件类词条不计入） */
    isBattleMode: boolean;
    enemyCount: number;
    currentHp: number;
    maxHp: number;
    deadAllyCount: number;
    isJudgementWave: boolean;
    isBossWave: boolean;
}

/** battlefield.lua L257-311 computeRandomOptionAtkMul */
export function computeRandomOptionAtkMul(options: OptionLike[] | null | undefined, ctx: AtkContext): number {
    if (!Array.isArray(options)) return 1;
    let mul = 1;
    const add = (p: number | null): void => { if (p && p !== 0) mul *= (1 + p); };
    for (const opt of options) {
        if (!opt) continue;
        const id = String(opt.id || '');
        if (id === '01') add(optValue(opt));
        else if (id === '04' && ctx.isBattleMode && !ctx.firstHitUsed) add(optValue(opt));
        else if (id === '05' && ctx.isBattleMode && ctx.enemyCount === 1) add(optValue(opt));
        else if (id === '06' && ctx.isBattleMode && ctx.maxHp > 0 && (ctx.currentHp / ctx.maxHp) <= 0.5) add(optValue(opt));
        else if (id === '08') add(optValue(opt));
        else if (id === '09' && ctx.isBattleMode && ctx.maxHp > 0) {
            const pMax = optValue(opt);
            if (pMax && pMax > 0) {
                const missing = 1 - Math.max(0, Math.min(1, ctx.currentHp / ctx.maxHp));
                mul *= (1 + pMax * missing);
            }
        } else if (id === '11' && ctx.isBattleMode && ctx.deadAllyCount > 0) {
            const per = optValue(opt);
            if (per && per !== 0) mul *= (1 + per * ctx.deadAllyCount);
        } else if (id === '20' && ctx.isBattleMode && ctx.isJudgementWave) add(optValue(opt));
        else if (id === '21' && ctx.isBattleMode && ctx.isBossWave) add(optValue(opt));
    }
    return mul;
}

/** battlefield.lua L313-325 */
export function computeRandomOptionHpMul(options: OptionLike[] | null | undefined): number {
    if (!Array.isArray(options)) return 1;
    let mul = 1;
    for (const opt of options) {
        if (opt && String(opt.id) === '02') {
            const p = optValue(opt);
            if (p && p !== 0) mul *= (1 + p);
        }
    }
    return mul;
}

/** battlefield.lua L327-346 */
export function computeRandomOptionAspdMul(options: OptionLike[] | null | undefined, jungsuCount: number): number {
    if (!Array.isArray(options)) return 1;
    let mul = 1;
    for (const opt of options) {
        if (!opt) continue;
        const id = String(opt.id);
        if (id === '03') {
            const p = optValue(opt);
            if (p && p !== 0) mul *= (1 + p);
        } else if (id === '10') {
            const per = optValue(opt);
            if (per && per !== 0) mul *= (1 + per * (Number(jungsuCount) || 0));
        }
    }
    return mul;
}

/** battlefield.lua L348-363：词条17 对 A/M 是射程 +N% */
export function computeRandomOptionRangeMul(options: OptionLike[] | null | undefined, sym: string): number {
    if (!Array.isArray(options)) return 1;
    if (sym !== 'A' && sym !== 'M') return 1;
    let mul = 1;
    for (const opt of options) {
        if (opt && String(opt.id) === '17') {
            const p = optValue(opt);
            if (p && p !== 0) mul *= (1 + p);
        }
    }
    return mul;
}

/** battlefield.lua L365-380：词条17 对 W/S/H/D 是移速 +N% */
export function computeRandomOptionSpeedMul(options: OptionLike[] | null | undefined, sym: string): number {
    if (!Array.isArray(options)) return 1;
    if (sym !== 'W' && sym !== 'S' && sym !== 'H' && sym !== 'D') return 1;
    let mul = 1;
    for (const opt of options) {
        if (opt && String(opt.id) === '17') {
            const p = optValue(opt);
            if (p && p !== 0) mul *= (1 + p);
        }
    }
    return mul;
}
