/**
 * 【职责】元进度（局外）独立持久化：升级石 / 已购升级 / 已解锁核心 / 最高波次 /
 *          通关次数 / 教程开关 / 累计旋转 / 累计胜利。只存元进度与设置，不存局内状态。
 *          不 import 'cc'，可在纯 Node（CommonJS 产物）下直接 require 运行。
 *
 * 【为何独立 key】
 *   现有 SaveSchema.ts 只有局内字段（coins/wave/freeSpins...），为其扩展元进度字段会
 *   破坏既有 11 条旧档兼容断言。故本模块完全独立，使用独立 key `slot_tactics_meta_v1`
 *   单独持久化，不触碰 SaveSchema.ts / SaveManager.ts / tsconfig / 任何 .meta 文件。
 *
 * 【旧档兼容风格（对齐 SaveSchema.ts / SaveManager.ts）】
 *   - 读档一律经 migrateMeta()：非对象 / 非法 JSON 字符串 / 缺字段 / NaN / 负数 /
 *     超大数 / 数组含非字符串 —— 全部 clamp / 过滤 / 兜底，绝不抛错。
 *   - 整数 clamp 复用 SaveSchema.clampInt 的写法：Math.floor(Number(v)) + Number.isFinite
 *     + 上下限夹取；数值上限 Number.MAX_SAFE_INTEGER。
 *   - version 恒为 1；数组去重、长度上限 200（MAX_ARRAY）。
 *   - 存储层可插拔（configureStorage），默认尝试 localStorage（try/catch 包裹），
 *     不可用时回退到内存 Map —— Node 下 typeof localStorage === 'undefined'，安全。
 *
 * 【与三个单例的耦合】
 *   apply() 把 MetaSave 灌进 upgradeSystem / menuSystem / coreSystem；
 *   harvest() 反向把三个单例的当前状态同步回 MetaSave。
 *   二者都只读写指定字段，不破坏单例的其它字段（screen/stage/difficulty/offers/
 *   selectionOrder 等），且幂等。
 *   - stones            <-> upgradeSystem.stones        （灌值 / 回读）
 *   - ownedUpgrades     <-> upgradeSystem.ownedKeys     （灌值 / 回读，均去重过滤）
 *   - tutorialEnabled   <-> menuSystem.tutorialEnabled  （灌值 / 回读）
 *   - unlockedCores     <-> coreSystem.owned            （合并去重、不覆盖已有，见下）
 *   注：upgradeSystem.grantStones 是「发放到局外单例并广播事件」的入口；本模块的
 *   grantStones() 只改内存 MetaSave.stones（由 apply() 统一灌入单例），二者语义分离，
 *   符合「recordXxx / grantStones 只改内存态、不自动落盘」。
 *
 * 【未规定的实现选择（与字面契约的差异，逐条报告）】
 *   1. apply() 对 stones / ownedKeys / tutorialEnabled 为「直接灌值(set)」；对
 *      coreSystem.owned 为「合并(union)」——保留单例已有项，再补 MetaSave.unlockedCores，
 *      去重且上限 200，即契约的「去重、不覆盖已有」。
 *   2. harvest() 对 unlockedCores 采用「单调合并」（保留 MetaSave 已有解锁 + 并入
 *      coreSystem.owned），而非整段替换，避免丢失元进度解锁，并保证幂等；其它字段为
 *      「读回并规整」。harvest() 不改动 bestWave/clearCount/totalSpins/totalWins。
 *   3. recordWave 的 bestWave 取「历史最大值」；clear=true 时 clearCount++ 并以固定常量
 *      CLEAR_STONE_REWARD=3 发放升级石（契约未规定奖励数额）。
 *   4. reset() = 内存恢复默认 + save() 落盘（写入默认档）；不调用可选的 removeItem。
 *   5. migrateMeta 除处理对象外，还防御性地接受 JSON 字符串（内部 JSON.parse 再规整），
 *      以便 load() 可直接把 storage.getItem 的原始字符串交给它，统一由它兜底坏 JSON。
 *   6. configureStorage 传入无效值（或不传）时回退到全新内存 Map。
 *   7. apply()/harvest() 对灌入/回读的数值再做一次 clamp，保证单例始终拿到合法值。
 */

import { upgradeSystem } from './UpgradeSystem';
import { menuSystem } from './MenuSystem';
import { coreSystem } from './CoreSystem';

/** 独立持久化 key（不与 SaveManager.SAVE_KEY = 'slot_tactics_save' 混用） */
const META_KEY = 'slot_tactics_meta_v1';
/** 数组长度上限（迁移 / 合并共用） */
const MAX_ARRAY = 200;
/** 数值上限，对齐 SaveSchema 的 clamp 风格 */
const MAX_COUNT = Number.MAX_SAFE_INTEGER;
export interface MetaSave {
    version: number;
    stones: number;
    ownedUpgrades: string[];
    unlockedCores: string[];
    bestWave: number;
    clearCount: number;
    tutorialEnabled: boolean;
    totalSpins: number;
    totalWins: number;
    /** 已领取首达奖励的闸门，key = `${stage}:${difficulty}:${gateIndex}`（main.lua OriginiteFirstReachedGates） */
    firstReachedGates: string[];
    /** 已通关的「关卡:难度」列表（原版 stageSelect.clearedDifficulties，key = `${stage}:${difficulty}`） */
    clearedDifficulties: string[];
    /** 设置：显示模式（windowed / borderless / fullscreen） */
    displayMode: string;
    /** 设置：BGM 音量 0..1 */
    bgmVolume: number;
    /** 设置：音效音量 0..1 */
    sfxVolume: number;
    /** 设置：语言 ko / en / ja / zh */
    language: string;
}

export interface MetaStorage {
    getItem(k: string): string | null;
    setItem(k: string, v: string): void;
    removeItem?(k: string): void;
}

/** 干净的默认档 */
function defaultMeta(): MetaSave {
    return {
        version: 1,
        stones: 0,
        ownedUpgrades: [],
        unlockedCores: [],
        bestWave: 0,
        clearCount: 0,
        tutorialEnabled: true,
        totalSpins: 0,
        totalWins: 0,
        firstReachedGates: [],
        clearedDifficulties: [],
        displayMode: 'windowed',
        bgmVolume: 1,
        sfxVolume: 1,
        language: 'en',
    };
}

/** 整数 clamp：NaN/Infinity/undefined -> 0；负数 -> 0；超大 -> MAX_COUNT。绝不抛错。 */
function clampCount(v: any): number {
    const n = Math.floor(Number(v));
    if (!Number.isFinite(n)) return 0;
    if (n < 0) return 0;
    if (n > MAX_COUNT) return MAX_COUNT;
    return n;
}

/** 0..1 clamp（音量）；非法值回退 def。 */
function clamp01(v: any, def: number): number {
    const n = Number(v);
    if (!Number.isFinite(n)) return def;
    if (n < 0) return 0;
    if (n > 1) return 1;
    return n;
}

/** 枚举字符串：只接受 allow 中的值，否则回退 def。 */
function pickString(v: any, allow: string[], def: string): string {
    if (typeof v !== 'string') return def;
    for (let i = 0; i < allow.length; i++) {
        if (allow[i] === v) return v;
    }
    return def;
}

/** 规整字符串数组：非数组 -> []；过滤非字符串；去重；上限 MAX_ARRAY。绝不抛错。 */
function normArray(v: any): string[] {
    const out: string[] = [];
    if (!Array.isArray(v)) return out;
    for (let i = 0; i < v.length; i++) {
        const x = v[i];
        if (typeof x !== 'string') continue;
        if (out.indexOf(x) >= 0) continue;
        out.push(x);
        if (out.length >= MAX_ARRAY) break;
    }
    return out;
}

/** 合并两个「可能脏」的字符串序列：base 优先、extra 追加，去重、上限 MAX_ARRAY。 */
function mergeStrings(base: any, extra: any): string[] {
    const out: string[] = [];
    const add = function (v: any): void {
        if (typeof v !== 'string') return;
        if (out.indexOf(v) >= 0) return;
        if (out.length >= MAX_ARRAY) return;
        out.push(v);
    };
    if (Array.isArray(base)) {
        for (let i = 0; i < base.length; i++) add(base[i]);
    }
    if (Array.isArray(extra)) {
        for (let i = 0; i < extra.length; i++) add(extra[i]);
    }
    return out;
}

/** 默认存储：可选尝试 localStorage（try/catch），否则内存 Map（Node 安全）。 */
function defaultStorage(): MetaStorage {
    try {
        if (typeof localStorage !== 'undefined' && localStorage) {
            return localStorage as unknown as MetaStorage;
        }
    } catch (e) { /* 环境无 localStorage 或访问受限，忽略，回退内存 Map */ }
    const m = new Map<string, string>();
    return {
        getItem: function (k: string): string | null {
            const v = m.get(k);
            return v === undefined ? null : v;
        },
        setItem: function (k: string, v: string): void { m.set(k, v); },
        removeItem: function (k: string): void { m.delete(k); },
    };
}

/**
 * 把任意旧档（对象 / JSON 字符串 / 脏数据）规整为合法 MetaSave。
 * 全程 try/catch 包裹：JSON 异常、属性读取异常等一律回退默认档，绝不抛错。
 * version 恒为 1。
 */
export function migrateMeta(raw: any): MetaSave {
    try {
        let obj: any = raw;
        if (typeof obj === 'string') {
            obj = JSON.parse(obj);
        }
        if (!obj || typeof obj !== 'object') return defaultMeta();

        const r: MetaSave = defaultMeta();
        r.stones = clampCount(obj.stones);
        r.bestWave = clampCount(obj.bestWave);
        r.clearCount = clampCount(obj.clearCount);
        r.totalSpins = clampCount(obj.totalSpins);
        r.totalWins = clampCount(obj.totalWins);
        r.tutorialEnabled = typeof obj.tutorialEnabled === 'boolean' ? obj.tutorialEnabled : true;
        r.ownedUpgrades = normArray(obj.ownedUpgrades);
        r.unlockedCores = normArray(obj.unlockedCores);
        r.firstReachedGates = normArray(obj.firstReachedGates);
        r.clearedDifficulties = normArray(obj.clearedDifficulties);
        r.displayMode = pickString(obj.displayMode,
            ['windowed', 'borderless', 'fullscreen'], 'windowed');
        r.language = pickString(obj.language, ['ko', 'en', 'ja', 'zh'], 'en');
        r.bgmVolume = clamp01(obj.bgmVolume, 1);
        r.sfxVolume = clamp01(obj.sfxVolume, 1);
        r.version = 1;
        return r;
    } catch (e) {
        return defaultMeta();
    }
}

export class MetaProgress {
    private _data: MetaSave = defaultMeta();
    private _storage: MetaStorage = defaultStorage();

    /** 注入存储；传入无效值（或不传）时回退到全新内存 Map。 */
    configureStorage(s: MetaStorage): void {
        if (s && typeof s.getItem === 'function' && typeof s.setItem === 'function') {
            this._storage = s;
        } else {
            this._storage = defaultStorage();
        }
    }

    /** 读取 storage 并（以新对象）替换内存态；一律经 migrateMeta，坏 JSON / 缺字段不崩。 */
    load(): MetaSave {
        let raw: string | null = null;
        try {
            raw = this._storage.getItem(META_KEY);
        } catch (e) {
            raw = null;
        }
        this._data = migrateMeta(raw);
        return this._data;
    }

    /** 返回当前内存态（引用）。 */
    data(): MetaSave {
        return this._data;
    }

    /** 把当前内存态写 JSON 到 storage；存储异常静默，绝不抛错。 */
    save(): void {
        try {
            this._storage.setItem(META_KEY, JSON.stringify(this._data));
        } catch (e) { /* 存储不可用，忽略 */ }
    }

    /**
     * 灌值：MetaSave -> 三个单例。只写指定字段，不破坏其它字段，幂等。
     * cores 用合并（保留已有），stones/ownedKeys/tutorial 用设置。
     */
    apply(): void {
        const d = this._data;
        upgradeSystem.stones = clampCount(d.stones);
        upgradeSystem.ownedKeys = normArray(d.ownedUpgrades);
        menuSystem.tutorialEnabled = typeof d.tutorialEnabled === 'boolean' ? d.tutorialEnabled : true;
        menuSystem.cleared = normArray(d.clearedDifficulties);
        menuSystem.displayMode = pickString(d.displayMode,
            ['windowed', 'borderless', 'fullscreen'], 'windowed') as any;
        menuSystem.language = pickString(d.language, ['ko', 'en', 'ja', 'zh'], 'en') as any;
        menuSystem.bgmVolume = clamp01(d.bgmVolume, 1);
        menuSystem.sfxVolume = clamp01(d.sfxVolume, 1);
        coreSystem.owned = mergeStrings(coreSystem.owned, d.unlockedCores);
    }

    /**
     * 反向收集：三个单例 -> MetaSave。只读单例、不写单例，幂等。
     * cores 用单调合并（保留 MetaSave 已有解锁）；其余字段读回并规整。
     * 不触碰 bestWave/clearCount/totalSpins/totalWins。
     */
    harvest(): void {
        const d = this._data;
        d.stones = clampCount(upgradeSystem.stones);
        d.ownedUpgrades = normArray(upgradeSystem.ownedKeys);
        d.tutorialEnabled = typeof menuSystem.tutorialEnabled === 'boolean'
            ? menuSystem.tutorialEnabled : true;
        d.clearedDifficulties = normArray(menuSystem.cleared);
        d.displayMode = pickString(menuSystem.displayMode,
            ['windowed', 'borderless', 'fullscreen'], 'windowed');
        d.language = pickString(menuSystem.language, ['ko', 'en', 'ja', 'zh'], 'en');
        d.bgmVolume = clamp01(menuSystem.bgmVolume, 1);
        d.sfxVolume = clamp01(menuSystem.sfxVolume, 1);
        d.unlockedCores = mergeStrings(d.unlockedCores, coreSystem.owned);
    }

    /** 记录一次旋转（只改内存态，不落盘）。 */
    recordSpin(): void {
        this._data.totalSpins = clampCount(this._data.totalSpins + 1);
    }

    /** 记录一次胜利（只改内存态，不落盘）。 */
    recordWin(): void {
        this._data.totalWins = clampCount(this._data.totalWins + 1);
    }

    /** 记录波次：bestWave 取历史最大；clear=true 时 clearCount++（原版通关不直接发源石，源石只走闸门奖励） */
    recordWave(wave: number, clear: boolean): void {
        const w = clampCount(wave);
        if (w > this._data.bestWave) this._data.bestWave = w;
        if (clear === true) {
            this._data.clearCount = clampCount(this._data.clearCount + 1);
        }
    }

    /** 闸门是否已领过首达奖励（main.lua L5942-5946） */
    isGateReached(stage: number, difficulty: number, gateIndex: number): boolean {
        const key = clampCount(stage) + ':' + clampCount(difficulty) + ':' + clampCount(gateIndex);
        return this._data.firstReachedGates.indexOf(key) >= 0;
    }

    /** 标记闸门首达已领取（只改内存态，由上层 save() 落盘） */
    markGateReached(stage: number, difficulty: number, gateIndex: number): void {
        const key = clampCount(stage) + ':' + clampCount(difficulty) + ':' + clampCount(gateIndex);
        if (this._data.firstReachedGates.indexOf(key) >= 0) return;
        if (this._data.firstReachedGates.length >= MAX_ARRAY) return;
        this._data.firstReachedGates.push(key);
    }

    /** 发放升级石到内存 MetaSave（负数/NaN/超大一律 clamp），不落盘、不广播事件。 */
    grantStones(n: number): void {
        this._data.stones = clampCount(this._data.stones + clampCount(n));
    }

    /** 清空为默认档并落盘。 */
    reset(): void {
        this._data = defaultMeta();
        this.save();
    }
}

/** 全局单例（构造函数内无任何可能抛错的 IO）。 */
export const metaProgress = new MetaProgress();
