/**
 * QuestSave —— 任务模块存档切片（独立存放，不修改 SaveSchema.ts）。
 *
 * 仅持久化「已完成任务号数组」。脏档兼容策略：
 *   - raw 缺字段 / 非对象            -> 返回默认（空数组）
 *   - completedQuests 非数组        -> 忽略，返回空数组
 *   - 元素非有限数 / 负数 / 重复    -> 过滤并去重（floor 取整、clamp 非负）
 * 保证任何脏档读取都不会崩，且产物一定是「合法非负整数去重数组」。
 */

export interface QuestSaveData {
    /** 已完成任务编号列表（非负整数，已去重） */
    completedQuests: number[];
}

export function defaultQuestSave(): QuestSaveData {
    return { completedQuests: [] };
}

/** 把任意（可能缺字段 / 脏数据）的旧档规整为合法 QuestSaveData */
export function migrate(raw: any): QuestSaveData {
    const d = defaultQuestSave();
    if (!raw || typeof raw !== 'object') return d;

    const arr = raw.completedQuests;
    if (Array.isArray(arr)) {
        const seen = new Set<number>();
        for (const v of arr) {
            const n = Math.floor(Number(v));
            if (Number.isFinite(n) && n >= 0 && !seen.has(n)) {
                seen.add(n);
                d.completedQuests.push(n);
            }
        }
        d.completedQuests.sort((a, b) => a - b);
    }
    return d;
}
