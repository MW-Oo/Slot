/**
 * 存档数据结构与旧档兼容。
 * 遵循开发规范：任何持久化字段变更必须做旧档兼容（clamp / 默认值兜底），防读档崩溃或数值溢出。
 */

export const SAVE_VERSION = 1;

export interface SaveData {
    version: number;
    coins: number;
    wave: number;
    freeSpinsLeft: number;
    paidSpinsThisWave: number;
    rngSeedSnapshot: number;
}

export function defaultSave(): SaveData {
    return {
        version: SAVE_VERSION,
        coins: 0,
        wave: 1,
        freeSpinsLeft: 3,
        paidSpinsThisWave: 0,
        rngSeedSnapshot: 1,
    };
}

function clampInt(v: any, min: number, max: number, def: number): number {
    const n = Math.floor(Number(v));
    if (!Number.isFinite(n)) return def;
    return Math.max(min, Math.min(max, n));
}

/** 把任意旧档（可能缺字段 / 脏数据）规整为合法 SaveData */
export function migrate(raw: any): SaveData {
    const d = defaultSave();
    if (!raw || typeof raw !== 'object') return d;
    d.coins = clampInt(raw.coins, 0, Number.MAX_SAFE_INTEGER, 0);
    d.wave = clampInt(raw.wave, 1, Number.MAX_SAFE_INTEGER, 1);
    d.freeSpinsLeft = clampInt(raw.freeSpinsLeft, 0, 99, 3);
    d.paidSpinsThisWave = clampInt(raw.paidSpinsThisWave, 0, 99, 0);
    d.rngSeedSnapshot = clampInt(raw.rngSeedSnapshot, 1, 0xffffffff, 1);
    d.version = SAVE_VERSION;
    return d;
}
