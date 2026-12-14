/**
 * EffectSystem —— 运行期加成聚合（纯 TS，不引 cc，ES2015）。
 * 汇总 道具 / 核心 / 升级 / 印记 / 词条 五类来源，产出 RunModifiers 与 BattleMods。
 * compute() 为纯聚合：以 neutralBattleMods() 起步，不修改任何内部状态，可重复调用且结果一致。
 */
import { getItemById } from '../../Model/Config/ItemData';
import { getCore } from '../../Model/Config/CoreData';
import {
    getStartGoldBonus,
    getBaseHPBonus,
    getMaxUnitBonus,
    getPrepTimeBonusSec,
    getMaxInterestBonus,
    getCoreFreeRerollBonus,
    getShopFirstRerollDiscount,
    getItemInventoryAdd,
    getItemRefundRate,
    getComebackGuaranteedSpinEnabled,
    getComebackGoldBonus,
    getEarlyBaseShieldEnabled,
    getNudgeMissDiscountEnabled,
} from '../../Model/Config/UpgradeData';
import { GAME_CONFIG } from '../../Model/Config/GameConfig';
import { IMPRINT_BY_ID } from '../../Model/Config/ImprintData';
import { BattleMods, neutralBattleMods } from '../Battle/BattleTypes';

export interface RunModifiers {
    startGold: number;
    baseHP: number;
    maxUnit: number;
    maxInterest: number;
    prepTimeSec: number;
    coreFreeReroll: number;
    shopFirstRerollDiscount: number;
    itemInventoryAdd: number;
    itemRefundRate: number;
    /** 词条15 VIP Pass：每波首旋费用折扣（0~1，例如 0.2 = -20%） */
    firstSpinDiscount: number;
    /** 局外升级 slotnudge：nudge 未中时下一旋减价金额（0 = 未拥有；原版硬编码 50） */
    nudgeSpinDiscount: number;
    /** EntropySpoon 核心（id 18）：spin 失败后自动免费重转概率（原版 10%） */
    entropyRerollChance: number;
    /** EntropySpoonFreeSpin 核心（id 64）：本波首次召唤后下一旋免费（1 = 拥有） */
    nextSpinFreeAfterSummon: number;
    /** 局外升级 comebackgold：战败且未 gameOver 时的救急金币（原版 getComebackGoldBonus） */
    comebackGold: number;
    /** 局外升级 noviceshield：wave1-4 首次破防免伤一次（原版 _earlyBaseShieldUsed） */
    earlyBaseShield: number;
    jokerChance: number;
    freeSpinChance: number;
    guaranteedWinBonus: number;
    battle: BattleMods;
    sources: string[];
}

type AggKind = 'mul' | 'add';

interface EffectRule {
    field: string;
    kind: AggKind;
}

/** 规范化效果键：小写 + 去掉非字母数字，便于别名匹配 */
function normKey(k: string): string {
    return String(k).toLowerCase().replace(/[^a-z0-9]/g, '');
}

/** 效果键 → BattleMods 字段 + 聚合方式。键为 normKey 后的形式。 */
const EFFECT_RULES: Record<string, EffectRule> = {
    // —— 道具 effectValues 的 12 个实际键：全部映射到 BattleMods 同名字段（加法类，直接加）——
    aspdbonus:              { field: 'aspdBonus',              kind: 'add' },
    atkbonus:               { field: 'atkBonus',               kind: 'add' },
    basicattackdamagebonus: { field: 'basicAttackDamageBonus', kind: 'add' },
    bindduration:           { field: 'bindDuration',           kind: 'add' },
    bindtargets:            { field: 'bindTargets',            kind: 'add' },
    bonusdamage:            { field: 'bonusDamage',            kind: 'add' },
    currenthpdamage:        { field: 'currentHpDamage',        kind: 'add' },
    damagereduction:        { field: 'damageReduction',        kind: 'add' },
    damagetakenbonus:       { field: 'damageTakenBonus',       kind: 'add' },
    healpct:                { field: 'healPct',                kind: 'add' },
    maxhpbonus:             { field: 'maxHpBonus',             kind: 'add' },
    survivalduration:       { field: 'survivalDuration',       kind: 'add' },

    // —— BattleMods 其余字段（词条 / 印记 / 核心可识别键）——
    critchance:             { field: 'critChance',             kind: 'add' },
    critmult:               { field: 'critMult',               kind: 'mul' },
    lifesteal:              { field: 'lifesteal',              kind: 'add' },
    pierce:                 { field: 'pierce',                 kind: 'add' },
    revivechance:           { field: 'reviveChance',           kind: 'add' },
    allyhpmul:              { field: 'allyHpMul',              kind: 'mul' },
    allydmgmul:             { field: 'allyDmgMul',             kind: 'mul' },
    allyaspdmul:            { field: 'allyAspdMul',            kind: 'mul' },
    enemyhpmul:             { field: 'enemyHpMul',             kind: 'mul' },
    enemydmgmul:            { field: 'enemyDmgMul',            kind: 'mul' },

    // —— 常见别名表（maxHp / damage / aspd / crit 等）——
    maxhp:                  { field: 'allyHpMul',              kind: 'mul' },
    hp:                     { field: 'allyHpMul',              kind: 'mul' },
    maxhpfrac:              { field: 'allyHpMul',              kind: 'mul' },
    hpboost:                { field: 'allyHpMul',              kind: 'mul' },
    hpfrac:                 { field: 'allyHpMul',              kind: 'mul' },
    damage:                 { field: 'allyDmgMul',             kind: 'mul' },
    dmg:                    { field: 'allyDmgMul',             kind: 'mul' },
    atk:                    { field: 'allyDmgMul',             kind: 'mul' },
    atkboost:               { field: 'allyDmgMul',             kind: 'mul' },
    atkfrac:                { field: 'allyDmgMul',             kind: 'mul' },
    aspd:                   { field: 'allyAspdMul',            kind: 'mul' },
    aspdperstack:           { field: 'allyAspdMul',            kind: 'mul' },
    attackspeed:            { field: 'allyAspdMul',            kind: 'mul' },
    crit:                   { field: 'critChance',             kind: 'add' },
    maxpiercetargets:       { field: 'pierce',                 kind: 'add' },
    stealfrac:              { field: 'lifesteal',              kind: 'add' },
    dotratio:               { field: 'currentHpDamage',        kind: 'add' },
};

/** 每个 BattleMods 字段的 clamp 区间：乘法字段 [0.1,10]，其余按语义取合理范围 */
const CLAMPS: Record<string, number[]> = {
    allyHpMul: [0.1, 10], allyDmgMul: [0.1, 10], allyAspdMul: [0.1, 10],
    enemyHpMul: [0.1, 10], enemyDmgMul: [0.1, 10], critMult: [0.1, 10],
    critChance: [0, 1], lifesteal: [0, 1], damageReduction: [0, 1],
    reviveChance: [0, 1], healPct: [0, 1], currentHpDamage: [0, 1],
    maxHpBonus: [-1, 10], atkBonus: [-1, 10], aspdBonus: [-1, 10],
    damageTakenBonus: [-1, 10], basicAttackDamageBonus: [-1, 10], bonusDamage: [-10, 10],
    bindTargets: [0, 100], bindDuration: [0, 100], survivalDuration: [0, 100], pierce: [0, 100],
};

function clampNum(x: number, lo: number, hi: number): number {
    let y = Number(x);
    if (!isFinite(y)) y = 0;
    if (y < lo) y = lo;
    if (y > hi) y = hi;
    return y;
}

function clampMods(mods: BattleMods): void {
    const m: any = mods;
    for (const f of Object.keys(CLAMPS)) {
        const r = CLAMPS[f];
        m[f] = clampNum(m[f], r[0], r[1]);
    }
}

/**
 * 把一个 (效果键, 数值) 聚合进 BattleMods。
 * - 乘法类：field *= (1 + value)（中性为 1）
 * - 加法类：field += value（中性为 0）
 * - 未知键：按数值大小做温和兜底（clamp 到 ±0.05 后计入 bonusDamage），绝不崩溃
 */
function applyEffect(mods: BattleMods, key: string, value: number): void {
    const v = Number(value);
    if (!isFinite(v)) return;
    const m: any = mods;
    const rule = EFFECT_RULES[normKey(key)];
    if (!rule) {
        m.bonusDamage = m.bonusDamage + clampNum(v * 0.01, -0.05, 0.05);
        return;
    }
    if (rule.kind === 'mul') {
        m[rule.field] = m[rule.field] * (1 + v);
    } else {
        m[rule.field] = m[rule.field] + v;
    }
}

/** 核心标量关键词 → RunModifiers 标量字段（用 core.spawnChance 作为真实数值来源） */
const JOKER_KEYS: string[] = ['joker'];
const FREESPIN_KEYS: string[] = ['freespin'];
const WIN_KEYS: string[] = ['verdict', 'reverse', 'guaranteed'];
/** EntropySpoon 核心 key 识别（normKey 后）。id 64 带 FreeSpin 后缀，须先于普通版判定 */
const ENTROPY_FREE_KEY = 'entropyspoonfreespin';
const ENTROPY_REROLL_KEY = 'entropyspoon';

function hasAny(text: string, keys: string[]): boolean {
    for (const k of keys) {
        if (text.indexOf(k) >= 0) return true;
    }
    return false;
}

export class EffectSystem {
    items: Record<string, number> = {};        // itemId -> level(1-based)
    cores: string[] = [];
    upgrades: string[] = [];
    imprints: Record<string, number> = {};
    options: Record<string, number> = {};

    addItem(id: string, level?: number): void {
        this.items[id] = (level == null) ? 1 : level;
    }

    /** 用商店背包重建道具等级（同一 id 多次购买 = 升级；clamp 在 compute 内做） */
    syncItemsFromInventory(ids: string[]): void {
        const counts: Record<string, number> = {};
        for (let i = 0; i < (ids || []).length; i++) {
            const id = String(ids[i] || '');
            if (!id) continue;
            counts[id] = (counts[id] || 0) + 1;
        }
        this.items = counts;
    }

    addCore(id: string): void {
        this.cores.push(id);
    }

    addUpgrade(key: string): void {
        this.upgrades.push(key);
    }

    setImprint(id: string, level: number): void {
        this.imprints[id] = level;
    }

    addOption(key: string, value: number): void {
        this.options[key] = value;
    }

    clear(): void {
        this.items = {};
        this.cores = [];
        this.upgrades = [];
        this.imprints = {};
        this.options = {};
    }

    /** 只清局内效果（随机词条 / 印记），保留局外道具 / 核心 / 升级。新开一局时调用。 */
    clearRunEffects(): void {
        this.options = {};
        this.imprints = {};
        // 商店道具是局内物品：新开一局必须清空，否则上一局买过的道具会永久加成
        this.items = {};
    }

    /** 纯聚合：以 neutralBattleMods() 起步，不修改任何内部状态 */
    compute(): RunModifiers {
        const battle = neutralBattleMods();
        const sources: string[] = [];
        const seen: Record<string, boolean> = {};
        const addSource = (s: string): void => {
            if (!seen[s]) { seen[s] = true; sources.push(s); }
        };

        let jokerChance = 0;
        let freeSpinChance = 0;
        let guaranteedWinBonus = 0;
        let entropyRerollChance = 0;
        let nextSpinFreeAfterSummon = 0;

        // 1) 道具：按 ITEM_DEFS 找 id，取 effectValues[key][level-1]，level clamp 到 [1,maxLevel]
        for (const id of Object.keys(this.items)) {
            let level = Math.floor(Number(this.items[id]) || 1);
            if (level < 1) level = 1;
            const def = getItemById(id);
            if (!def) { addSource('item:' + id + '@' + level); continue; }
            const maxLevel = def.maxLevel > 0 ? def.maxLevel : 1;
            if (level > maxLevel) level = maxLevel;
            addSource('item:' + id + '@' + level);
            // TRAINING 类道具只作用于对应兵种，由 WaveFactory.buildAllyUnits 逐单位施加，
            // 不能进全局乘区，否则会成为「全队加成」。
            if (def.type === 'TRAINING') continue;
            // 条件 / 一次性道具必须走专属字段，不能按同名 effectValues key 直接叠加
            const v = (field: string): number => {
                const arr: any = (def.effectValues as any)[field];
                if (!Array.isArray(arr) || arr.length === 0) return 0;
                const i = Math.min(level - 1, arr.length - 1);
                const n = Number(arr[i]);
                return isFinite(n) ? n : 0;
            };
            const params: any = def.params || {};
            if (def.id === '03') { battle.firstAidPct += v('healPct'); continue; }
            if (def.id === '04') { battle.brokenShieldDR += v('damageReduction'); continue; }
            if (def.id === '05') { battle.enemyDamageTaken += v('damageTakenBonus'); continue; }
            if (def.id === '06') { battle.frontlineDR += v('damageReduction'); continue; }
            if (def.id === '07') { battle.rangedDR += v('damageReduction'); continue; }
            if (def.id === '08') {
                battle.mushroomPct += v('currentHpDamage');
                battle.mushroomMinEnemies = Number(params.triggerEnemyCount) || battle.mushroomMinEnemies;
                continue;
            }
            if (def.id === '15') {
                battle.battleCryAtk += v('atkBonus');
                battle.battleCryMinAllies = Number(params.requiredAllies) || battle.battleCryMinAllies;
                continue;
            }
            if (def.id === '16') {
                battle.solitaryAtk += v('atkBonus');
                battle.solitaryDR += v('damageReduction');
                battle.solitaryMaxAllies = Number(params.maxAllies) || battle.solitaryMaxAllies;
                continue;
            }
            const ev = def.effectValues;
            for (const key of Object.keys(ev)) {
                const arr = ev[key];
                if (!arr || arr.length === 0) continue;
                const idx = (level - 1 < arr.length) ? (level - 1) : (arr.length - 1);
                applyEffect(battle, key, arr[idx]);
            }
        }

        // 2) 核心：id/desc 含可识别效果键则聚合（用 spawnChance 作数值）；无法解析也记入 sources
        for (const id of this.cores) {
            addSource('core:' + id);
            const def = getCore(id);
            if (!def) continue;
            const text = normKey(def.key + ' ' + def.id + ' ' + def.desc);
            for (const rk of Object.keys(EFFECT_RULES)) {
                // 只用长度>=5 的规则键做文本包含匹配，避免 {hp.png}/{atk.png} 等图标占位符误命中
                if (rk.length >= 5 && text.indexOf(rk) >= 0) {
                    applyEffect(battle, rk, def.spawnChance);
                }
            }
            // EntropySpoon 系列按 key 精确分流（desc 为韩文，不参与匹配）：
            // id 64 FreeSpin 版 → 本波首召唤后下一旋免费（专属通道，排除通用 freespin 关键词避免双重计数）
            // id 18 普通版 → 失败 10% 免费重转
            const coreKey = normKey(def.key);
            const isEntropyFree = coreKey.indexOf(ENTROPY_FREE_KEY) >= 0;
            if (hasAny(text, JOKER_KEYS)) jokerChance += def.spawnChance;
            if (!isEntropyFree && hasAny(text, FREESPIN_KEYS)) freeSpinChance += def.spawnChance;
            if (hasAny(text, WIN_KEYS)) guaranteedWinBonus += def.spawnChance;
            if (isEntropyFree) nextSpinFreeAfterSummon += 1;
            else if (coreKey.indexOf(ENTROPY_REROLL_KEY) >= 0) {
                entropyRerollChance += GAME_CONFIG.economy.spins.entropySpoonRerollChance;
            }
        }

        // 3) 升级：直接调用 UpgradeData 的真实 getter（参数 = 已满级节点 key 列表）
        const maxed: string[] = [];
        for (const u of this.upgrades) {
            addSource('upgrade:' + u);
            maxed.push(u);
        }
        // 这四个用 let：随机词条（options）也可以写入经济/单位数标量
        let startGold = getStartGoldBonus(maxed);
        let baseHP = getBaseHPBonus(maxed);
        let maxUnit = getMaxUnitBonus(maxed);
        let maxInterest = getMaxInterestBonus(maxed);
        let firstSpinDiscount = 0;
        let nudgeSpinDiscount = getNudgeMissDiscountEnabled(maxed)
            ? GAME_CONFIG.economy.spins.nudgeMissDiscount : 0;
        const prepTimeSec = getPrepTimeBonusSec(maxed);
        const coreFreeReroll = getCoreFreeRerollBonus(maxed);
        const shopFirstRerollDiscount = getShopFirstRerollDiscount(maxed);
        const itemInventoryAdd = getItemInventoryAdd(maxed);
        const itemRefundRate = getItemRefundRate(maxed);
        if (getComebackGuaranteedSpinEnabled(maxed)) guaranteedWinBonus += 1;
        const comebackGold = getComebackGoldBonus(maxed);
        const earlyBaseShield = getEarlyBaseShieldEnabled(maxed) ? 1 : 0;

        // 4) 印记：按 levels[level-1].stats 的键名（经别名表）聚合
        for (const id of Object.keys(this.imprints)) {
            let level = Math.floor(Number(this.imprints[id]) || 1);
            if (level < 1) level = 1;
            const def = IMPRINT_BY_ID[id];
            if (!def) { addSource('imprint:' + id + '@' + level); continue; }
            if (level > def.levels.length) level = def.levels.length;
            addSource('imprint:' + id + '@' + level);
            const stats = def.levels[level - 1].stats;
            for (const k of Object.keys(stats)) applyEffect(battle, k, stats[k]);
        }

        // 5) 词条：key 匹配效果键则聚合，value 直接作为数值；标量键写入 RunModifiers
        for (const k of Object.keys(this.options)) {
            const v = Number(this.options[k]) || 0;
            addSource('option:' + k + '@' + v);
            const nk = normKey(k);
            if (nk === 'jokerchance') jokerChance += v;
            else if (nk === 'freespinchance') freeSpinChance += v;
            else if (nk === 'guaranteedwinbonus') guaranteedWinBonus += v;
            else if (nk === 'startgold') startGold += v;
            else if (nk === 'basehp') baseHP += Math.floor(v);
            else if (nk === 'maxunit') maxUnit += Math.floor(v);
            else if (nk === 'maxinterest') maxInterest += v;
            else if (nk === 'firstspindiscount') firstSpinDiscount += Math.abs(v);
            else if (nk === 'nudgespindiscount') nudgeSpinDiscount += Math.abs(v);
            else if (nk === 'entropyrrerollchance') entropyRerollChance += Math.abs(v);
            else if (nk === 'rerollfree') { /* 词条16 标志位，不进战斗乘区 */ }
            else applyEffect(battle, k, v);
        }

        // 6) 防溢出 clamp
        clampMods(battle);
        jokerChance = clampNum(jokerChance, 0, 1);
        freeSpinChance = clampNum(freeSpinChance, 0, 1);
        guaranteedWinBonus = clampNum(guaranteedWinBonus, 0, 10);
        entropyRerollChance = clampNum(entropyRerollChance, 0, 1);
        nextSpinFreeAfterSummon = clampNum(nextSpinFreeAfterSummon, 0, 1);

        return {
            startGold, baseHP, maxUnit, maxInterest, prepTimeSec,
            coreFreeReroll, shopFirstRerollDiscount, itemInventoryAdd, itemRefundRate,
            firstSpinDiscount, nudgeSpinDiscount, entropyRerollChance, nextSpinFreeAfterSummon,
            comebackGold,
            earlyBaseShield,
            jokerChance, freeSpinChance, guaranteedWinBonus,
            battle, sources,
        };
    }

    toBattleMods(): BattleMods {
        return this.compute().battle;
    }
}

export const effectSystem = new EffectSystem();
