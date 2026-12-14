/**
 * 印记管理器（子模块）。
 *
 * 持有已解锁印记（按 slot 符号或全局），从 MarkRegistry 取定义。
 * 直接订阅 eventBus（新事件用字符串 cast as any），不经由 GameManager 转发。
 * 注意：不要修改 EventBus.ts / GameManager.ts，本文件只 import 现有导出。
 */

import { eventBus } from '../../Manager/EventBus';
import type { SymbolKey } from '../../Model/Config/GameConfig';
import { getAllMarks, getMark, MarkDef } from './MarkRegistry';

export class MarkManager {
    private unlocked = new Set<string>();
    private winCount = 0;

    constructor() {
        // 可选：订阅胜利事件用于条件解锁统计（原型 'win' 事件）
        eventBus.on('win' as any, () => {
            this.winCount++;
        });
    }

    /** 解锁一条印记；返回是否实际新解锁 */
    unlock(markId: string): boolean {
        const def: MarkDef | undefined = getMark(markId);
        if (!def) return false;
        if (this.unlocked.has(markId)) return false;
        this.unlocked.add(markId);
        return true;
    }

    isUnlocked(id: string): boolean {
        return this.unlocked.has(id);
    }

    /** 返回对某符号生效的已解锁印记（无 symbol 绑定的全局印记对一切符号生效） */
    getActiveForSymbol(symbol: SymbolKey): MarkDef[] {
        return getAllMarks().filter(
            (m) => this.unlocked.has(m.id) && (!m.symbol || m.symbol === symbol),
        );
    }

    listUnlocked(): string[] {
        return Array.from(this.unlocked);
    }

    reset(): void {
        this.unlocked.clear();
        this.winCount = 0;
    }

    /** 已解锁数量（便于 UI 展示 / 测试） */
    count(): number {
        return this.unlocked.size;
    }
}

export const markManager = new MarkManager();
