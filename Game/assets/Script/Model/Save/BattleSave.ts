/**
 * 战斗模块存档切片（独立，不修改 SaveSchema.ts）。
 *
 * 持久化内容：已通关最高波次、累计战斗/胜利次数、单位花名册摘要。
 * 兼容性：migrate(raw) 对所有字段做默认值 + clamp，脏档 / 缺字段不崩。
 */

export interface BattleRosterEntry {
    symbol: string;
    grade: string;
    rank: number;
    absorbLv: number;
    power: number;
}

export interface BattleSaveData {
    version: number;
    highestWaveCleared: number;
    totalBattles: number;
    wins: number;
    roster: BattleRosterEntry[];
}

const BATTLE_SAVE_VERSION = 1;

export function defaultBattleSave(): BattleSaveData {
    return {
        version: BATTLE_SAVE_VERSION,
        highestWaveCleared: 0,
        totalBattles: 0,
        wins: 0,
        roster: [],
    };
}

function clampInt(v: any, min: number, max: number, def: number): number {
    const n = Math.floor(Number(v));
    if (!Number.isFinite(n)) return def;
    return Math.max(min, Math.min(max, n));
}

function clampStr(v: any, def: string): string {
    return typeof v === 'string' && v.length > 0 ? v : def;
}

/** 把任意旧档（可能缺字段 / 脏数据）规整为合法 BattleSaveData。 */
export function migrate(raw: any): BattleSaveData {
    const d = defaultBattleSave();
    if (!raw || typeof raw !== 'object') return d;

    d.highestWaveCleared = clampInt(raw.highestWaveCleared, 0, 1_000_000, 0);
    d.totalBattles = clampInt(raw.totalBattles, 0, Number.MAX_SAFE_INTEGER, 0);
    d.wins = clampInt(raw.wins, 0, Number.MAX_SAFE_INTEGER, 0);

    if (Array.isArray(raw.roster)) {
        const list: BattleRosterEntry[] = [];
        for (const e of raw.roster) {
            if (!e || typeof e !== 'object') continue;
            list.push({
                symbol: clampStr(e.symbol, 'W'),
                grade: clampStr(e.grade, 'normal'),
                rank: clampInt(e.rank, 1, 3, 1),
                absorbLv: clampInt(e.absorbLv, 0, 999, 0),
                power: Math.max(0, Number(e.power) || 0),
            });
        }
        d.roster = list.slice(0, 200);
    }

    d.version = BATTLE_SAVE_VERSION;
    return d;
}
