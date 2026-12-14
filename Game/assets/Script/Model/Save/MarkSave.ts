/**
 * 印记存档切片（模块独立存档，不修改 SaveSchema.ts / SAVE_VERSION）。
 *
 * 持久化字段：
 *   - unlocked: 已解锁印记 id 列表（字符串数组）
 *   - points:   可用印记点（>= 0 整数）
 * 兼容：旧档缺字段 / 脏字段（负点数、非数组 unlocked）一律兜底为合法默认值，不崩。
 */

export interface MarkSaveData {
    version: number;
    unlocked: string[];
    points: number;
}

export const MARK_SAVE_VERSION = 1;

export function defaultMarkSave(): MarkSaveData {
    return { version: MARK_SAVE_VERSION, unlocked: [], points: 0 };
}

function clampInt(v: any, min: number, def: number): number {
    const n = Math.floor(Number(v));
    if (!Number.isFinite(n)) return def;
    return Math.max(min, n);
}

/** 把任意旧档（可能缺字段 / 脏数据）规整为合法 MarkSaveData */
export function migrate(raw: any): MarkSaveData {
    const d = defaultMarkSave();
    if (!raw || typeof raw !== 'object') return d;

    // unlocked：必须是字符串数组，过滤掉非字符串脏值
    if (Array.isArray(raw.unlocked)) {
        d.unlocked = raw.unlocked.filter((x: any) => typeof x === 'string');
    } else {
        d.unlocked = [];
    }

    // points：>= 0 整数；负数 / 非数字一律兜底 0
    d.points = clampInt(raw.points, 0, 0);

    d.version = MARK_SAVE_VERSION;
    return d;
}
