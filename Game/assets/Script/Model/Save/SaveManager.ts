/**
 * 存档读写。存储层可插拔（Cocos 侧用 sys.localStorage 注入），默认回退到内存 / 浏览器 localStorage。
 * 读档一律经过 migrate 做旧档兼容。
 */

import { SaveData, migrate, defaultSave } from './SaveSchema';

export interface Storage {
    getItem(key: string): string | null;
    setItem(key: string, value: string): void;
    removeItem?(key: string): void;
}

function defaultStorage(): Storage {
    try {
        if (typeof localStorage !== 'undefined' && localStorage) return localStorage as unknown as Storage;
    } catch { /* ignore */ }
    const m = new Map<string, string>();
    return {
        getItem: (k) => m.get(k) ?? null,
        setItem: (k, v) => { m.set(k, v); },
        removeItem: (k) => { m.delete(k); },
    };
}

let storage: Storage = defaultStorage();
export function configureStorage(s: Storage): void { storage = s; }

export const SAVE_KEY = 'slot_tactics_save';

export function save(data: SaveData): void {
    storage.setItem(SAVE_KEY, JSON.stringify(data));
}

/** 读取并规整（旧档兼容）；无档返回默认 */
export function load(): SaveData {
    const raw = storage.getItem(SAVE_KEY);
    if (!raw) return defaultSave();
    try {
        return migrate(JSON.parse(raw));
    } catch {
        return defaultSave();
    }
}

export function wipe(): void {
    storage.removeItem?.(SAVE_KEY);
}
