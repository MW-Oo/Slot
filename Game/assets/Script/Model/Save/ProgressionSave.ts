/**
 * 晋升模块存档切片（独立于 SaveSchema.ts，单文件管理本模块持久化）。
 * 负责：每符号的 grade / rank / absorbLv 花名册。
 * 兼容：默认值兜底 + clamp，脏档（非法枚举 / 越界数值 / 缺字段）不崩且产出合法结果。
 *
 * 注意：不修改 SaveSchema.ts；本 migrate 仅服务于晋升切片，由上层在读写档时调用。
 */

import { GAME_CONFIG, SymbolKey, GradeKey } from '../Config/GameConfig';

const VALID_GRADES: GradeKey[] = ['normal', 'advanced', 'rare', 'legendary', 'prism'];
const SYMBOLS: SymbolKey[] = GAME_CONFIG.slot.symbols;

export interface ProgressionUnitSave {
    grade: GradeKey;
    rank: number;
    absorbLv: number;
}

export interface ProgressionSaveData {
    units: Record<string, ProgressionUnitSave>;
}

/** 默认晋升存档：每符号 normal/rank1/无吸收 */
export function defaultProgressionSave(): ProgressionSaveData {
    const units: Record<string, ProgressionUnitSave> = {};
    for (const s of SYMBOLS) {
        units[s] = { grade: 'normal', rank: 1, absorbLv: 0 };
    }
    return { units };
}

function clampInt(v: any, min: number, max: number, def: number): number {
    const n = Math.floor(Number(v));
    if (!Number.isFinite(n)) return def;
    return Math.max(min, Math.min(max, n));
}

/**
 * 把任意旧档 / 脏档规整为合法 ProgressionSaveData。
 *   - 非法 grade 枚举 -> 'normal'
 *   - rank 越界（负 / 超过该品阶上限）-> clamp 到 [1, maxRankByGrade[grade]]
 *   - absorbLv 负 -> clamp 到 >=0
 *   - 缺字段 / 缺单位 -> 走默认
 */
export function migrate(raw: any): ProgressionSaveData {
    const d = defaultProgressionSave();
    if (!raw || typeof raw !== 'object') return d;

    if (raw.units && typeof raw.units === 'object') {
        for (const s of SYMBOLS) {
            const ru = raw.units[s];
            if (!ru || typeof ru !== 'object') continue;
            const grade: GradeKey = (VALID_GRADES as string[]).indexOf(ru.grade) !== -1 ? ru.grade : 'normal';
            const maxRank = GAME_CONFIG.evolution.maxRankByGrade[grade];
            d.units[s] = {
                grade,
                rank: clampInt(ru.rank, 1, maxRank, 1),
                absorbLv: clampInt(ru.absorbLv, 0, Number.MAX_SAFE_INTEGER, 0),
            };
        }
    }
    return d;
}
