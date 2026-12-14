/**
 * 任务石系统（纯逻辑层，不引 cc，ES2015）。
 *
 * 【接线目的】原版 stone.lua：完成指定任务组后解锁石头，石头覆写「召唤单位的品阶概率」。
 * 数据表 StoneData.ts / QuestData.ts 早已移植，但此前没有任何模块读取它们，
 * BattleManager.summonArmy() 里写死 'normal'，导致石头与任务系统对玩法零影响。
 * 本模块把「任务完成 → 石头解锁 → 品阶概率」这条链补上。
 *
 * 【契约】
 *   - syncFromQuests(completedNumbers) 用已完成/已领取的任务号列表刷新解锁状态。
 *   - stoneChanged / stoneUnlocked 事件用 as any（不污染 EventBus 的既有类型）。
 *   - spawnProbabilities() 永远返回拷贝，调用方可以安全地交给 rollGrade。
 */
import { eventBus } from '../../Manager/EventBus';
import {
    STONES, applySpawnEffect, SpawnProbabilities,
} from '../../Model/Config/StoneData';
import { questForStone } from '../Quest/QuestData';
import { defaultGradeProbabilities } from '../Progression/Economy';

export interface StoneStatus {
    key: string;
    name: string;
    required: number[];
    done: number[];
    unlocked: boolean;
    active: boolean;
}

export class StoneSystem {
    /** 已解锁石头的 key（OriginStone / MileStone / BlessingStone） */
    unlocked: string[] = [];
    /** 当前生效的石头 key，空串表示未装备（走配置默认概率） */
    activeKey: string = '';
    /** 本局可用（已解锁且未消耗）的石头物品；对应原版 itemInventory 里的 stone_* 面板 */
    available: string[] = [];
    /** 已激活、等待下一次 spin 消耗的石头（原版 ui._stoneActivated） */
    pendingKey: string = '';

    /** 用已完成任务号刷新解锁状态，返回本次新解锁的 key 列表 */
    syncFromQuests(completed: number[]): string[] {
        const done: number[] = Array.isArray(completed) ? completed : [];
        const newly: string[] = [];
        for (let i = 0; i < STONES.length; i++) {
            const s = STONES[i];
            const req = questForStone(s.key);
            if (req.length === 0) continue;
            let all = true;
            for (let j = 0; j < req.length; j++) {
                if (done.indexOf(req[j]) < 0) { all = false; break; }
            }
            if (!all) continue;
            if (this.unlocked.indexOf(s.key) < 0) {
                this.unlocked.push(s.key);
                newly.push(s.key);
                // 解锁即获得一次性石头物品（原版 inventory 的 stone_* 面板）
                if (this.available.indexOf(s.key) < 0) this.available.push(s.key);
            }
        }
        for (let i = 0; i < newly.length; i++) {
            eventBus.emit('stoneUnlocked' as any, newly[i]);
        }
        // 不再自动装备：石头是一次性特殊 spin（原版点击物品面板激活后才生效）
        return newly;
    }

    /** 激活一块石头（下一次 spin 变为石头 spin）；返回是否成功 */
    armNext(): { ok: boolean; key?: string } {
        if (this.pendingKey) return { ok: true, key: this.pendingKey };
        if (this.available.length === 0) return { ok: false };
        // STONES 按低→高排列，优先使用最高级
        let best = this.available[0];
        let bestIdx = -1;
        for (let i = 0; i < this.available.length; i++) {
            const key = this.available[i];
            let idx = -1;
            for (let k = 0; k < STONES.length; k++) {
                if (STONES[k].key === key) { idx = k; break; }
            }
            if (idx > bestIdx) { bestIdx = idx; best = key; }
        }
        this.pendingKey = best;
        this.activeKey = best;
        eventBus.emit('stoneChanged' as any, best);
        return { ok: true, key: best };
    }

    /** 石头 spin 结束后消耗 */
    consumePending(): void {
        const key = this.pendingKey;
        if (!key) return;
        const i = this.available.indexOf(key);
        if (i >= 0) this.available.splice(i, 1);
        this.pendingKey = '';
        this.activeKey = '';
        eventBus.emit('stoneConsumed' as any, key);
        eventBus.emit('stoneChanged' as any, '');
    }

    hasPending(): boolean {
        return this.pendingKey !== '';
    }

    /** 可用石头数量（UI 提示） */
    availableCount(): number {
        return this.available.length + (this.pendingKey ? 1 : 0);
    }

    /** 装备石头；未解锁返回 false。传空字符串可卸下。 */
    setActive(key: string): boolean {
        if (!key) {
            if (this.activeKey === '') return true;
            this.activeKey = '';
            eventBus.emit('stoneChanged' as any, '');
            return true;
        }
        if (this.unlocked.indexOf(key) < 0) return false;
        if (this.activeKey === key) return true;
        this.activeKey = key;
        eventBus.emit('stoneChanged' as any, key);
        return true;
    }

    /** 当前石头 spin 的品阶概率（无激活石头时返回 GameConfig 默认，绝不返回共享引用） */
    spawnProbabilities(): SpawnProbabilities {
        const base = defaultGradeProbabilities();
        const out = applySpawnEffect(this.pendingKey, base);
        const copy: any = {};
        const keys = Object.keys(out);
        for (let i = 0; i < keys.length; i++) copy[keys[i]] = (out as any)[keys[i]];
        return copy as SpawnProbabilities;
    }

    /** UI / 存档用：三个石头的解锁进度；completed 为已完成任务号列表 */
    status(completed?: number[]): StoneStatus[] {
        const done: number[] = Array.isArray(completed) ? completed : [];
        const out: StoneStatus[] = [];
        for (let i = 0; i < STONES.length; i++) {
            const s = STONES[i];
            const req = s.questRequirements.questNumbers || [];
            const hit: number[] = [];
            for (let j = 0; j < req.length; j++) {
                if (done.indexOf(req[j]) >= 0) hit.push(req[j]);
            }
            out.push({
                key: s.key,
                name: s.name,
                required: req.slice(),
                done: hit,
                unlocked: this.unlocked.indexOf(s.key) >= 0,
                active: this.activeKey === s.key,
            });
        }
        return out;
    }

    reset(): void {
        this.unlocked = [];
        this.activeKey = '';
        this.available = [];
        this.pendingKey = '';
    }
}

export const stoneSystem = new StoneSystem();
