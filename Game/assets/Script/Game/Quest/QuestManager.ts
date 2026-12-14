/**
 * QuestManager —— 任务进度跟踪 / 可接查询 / 完成领奖。
 *
 * 设计要点：
 *   - 直接订阅 eventBus 推进 progress（不修改 EventBus.ts / GameManager.ts）。
 *   - 新事件（如 'battleEnd'）一律用 `as any`，不污染已有类型。
 *   - 进度评估逐条对齐 quest.lua 的 onSpinUsed / onEssenceChange / onUnitsChange /
 *     onWaveEnd / onAbsorb 等回调；完成即发 'questChanged' 供 UI 与石头解锁刷新。
 *   - 领奖（claim）要求目标已完成且未领过；重复领奖返回 ok:false。
 *   - 存档经 QuestSave.migrate 规整，脏档不崩。
 */

import { eventBus } from '../../Manager/EventBus';
import {
    QuestDef,
    QuestDifficulty,
    QuestReward,
    byDifficulty,
    getQuest,
    allQuests,
} from './QuestData';
import { migrate as migrateQuestSave, defaultQuestSave, QuestSaveData } from '../../Model/Save/QuestSave';
import { rosterSystem } from '../Battle/RosterSystem';

export interface ClaimResult {
    ok: boolean;
    reward?: QuestReward;
    reason?: string;
}

class QuestManager {
    /** 各任务当前进度 */
    private progress: Record<number, number> = {};
    /** 目标已达成（objective 满足） */
    private completed: Set<number> = new Set();
    /** 奖励已领取 */
    private claimed: Set<number> = new Set();
    /** 用于评估 appearanceCondition 的游戏状态（由外部 setState 注入） */
    private state: any = {};

    /** 本轮（一次 run）内是否发生过对应行为，用于 no_*_waves 系列 */
    private waveAbsorbed = false;
    private waveNudged = false;
    private waveShopped = false;
    private waveItemUsed = false;

    constructor() {
        // spin 类目标：每次 spinStart 累计 1；round_spin_count 在新一轮开始时清零
        eventBus.on('spinStart', () => this.handleSpin());
        eventBus.on('runStart' as any, () => { this.resetRoundSpin(); this.resetWaveFlags(); });
        eventBus.on('waveChanged' as any, () => this.resetWaveFlags());

        // 战斗结算 / 部队变化 / 经济 / 行为事件 —— 逐项对齐 quest.lua 的 on* 回调
        eventBus.on('battleEnd' as any, (payload?: any) => this.handleBattleEnd(payload));
        eventBus.on('rosterChanged' as any, () => this.handleRoster());
        eventBus.on('jungsuChanged' as any, (v?: any) => this.setTypeProgress('essence_count', Number(v) || 0));
        eventBus.on('absorbCompleted' as any, () => {
            this.waveAbsorbed = true;
            this.addTypeProgress('total_absorb_count', 1);
            this.setTypeProgress('no_absorb_waves', 0);
            this.handleRoster();
        });
        eventBus.on('classSelected' as any, (p?: any) => {
            if (p && Number(p.rank) >= 3) this.addTypeProgress('advanced_promotion', 1);
            this.handleRoster();
        });
        eventBus.on('nudge' as any, () => {
            this.waveNudged = true;
            this.setTypeProgress('no_nudge_waves', 0);
        });
        eventBus.on('shopOpened' as any, () => {
            this.waveShopped = true;
            this.setTypeProgress('no_shop_waves', 0);
        });
        eventBus.on('itemPurchased' as any, () => {
            this.waveItemUsed = true;
            this.setTypeProgress('no_item_waves', 0);
        });
    }

    /** 注入用于 appearanceCondition 评估的游戏状态（合并，不覆盖已有派生字段） */
    setState(state: any): void {
        this.state = Object.assign({}, this.state, state || {});
        // activeQuests 由当前可接任务推导，供互斥条件使用
        if (!Array.isArray(this.state.activeQuests)) {
            this.state.activeQuests = this.getAvailable().map((q) => q.number);
        }
    }

    private resetRoundSpin(): void {
        for (const q of allQuests) {
            if (q.objective.type === 'round_spin_count') {
                this.progress[q.number] = 0;
                this.completed.delete(q.number);
            }
        }
    }

    private resetWaveFlags(): void {
        this.waveAbsorbed = false;
        this.waveNudged = false;
        this.waveShopped = false;
        this.waveItemUsed = false;
    }

    private handleSpin(): void {
        for (const q of allQuests) {
            if (q.objective.type === 'round_spin_count' || q.objective.type === 'total_spin_count') {
                this.addProgress(q.number, 1);
            }
        }
    }

    /** 按 objective 类型批量设置进度（setTypeProgress / addTypeProgress 的公共实现） */
    private forEachOfType(type: string, fn: (q: QuestDef) => void): void {
        for (const q of allQuests) {
            if (q.objective.type === type) fn(q);
        }
    }

    private setTypeProgress(type: string, value: number): void {
        this.forEachOfType(type, (q) => this.setProgress(q.number, value));
    }

    private addTypeProgress(type: string, value: number): void {
        this.forEachOfType(type, (q) => this.addProgress(q.number, value));
    }

    /** 部队组成变化：同符号数 / 独特数 / 吸收单位 / 印记 / rank / 吸收符号 / 远近程构成 */
    private handleRoster(): void {
        const units = rosterSystem.units;
        const counts: Record<string, number> = {};
        let maxImprints = 0;
        let maxRank = 0;
        let absorbedUnits = 0;
        let maxAbsorbedSymbols = 0;
        let hasRanged = false;
        let hasMelee = false;

        for (let i = 0; i < units.length; i++) {
            const u: any = units[i];
            counts[u.symbol] = (counts[u.symbol] || 0) + 1;
            const imps = Array.isArray(u.imprints) ? u.imprints.length : 0;
            if (imps > maxImprints) maxImprints = imps;
            const rank = Number(u.rank) || 1;
            if (rank > maxRank) maxRank = rank;
            if ((Number(u.absorbLv) || 1) > 1) absorbedUnits++;
            const syms = u.absorbedSymbols && typeof u.absorbedSymbols === 'object'
                ? Object.keys(u.absorbedSymbols).length : 0;
            if (syms > maxAbsorbedSymbols) maxAbsorbedSymbols = syms;
            if ((Number(u.distance) || 0) >= 70) hasRanged = true; else hasMelee = true;
        }

        let maxSame = 0;
        for (const k of Object.keys(counts)) maxSame = Math.max(maxSame, counts[k]);
        const uniqueCount = Object.keys(counts).length;

        this.setTypeProgress('same_unit_count', maxSame);
        this.setTypeProgress('unique_unit_count', uniqueCount);
        this.setTypeProgress('units_with_absorb_count', absorbedUnits);
        this.setTypeProgress('max_imprint_count', maxImprints >= 3 ? 1 : 0);
        this.setTypeProgress('max_rank_count', maxRank >= 2 ? 1 : 0);
        this.setTypeProgress('absorber_unique_symbols_3', maxAbsorbedSymbols >= 3 ? 1 : 0);
        this.setTypeProgress('ranged_units_only', (hasRanged && !hasMelee) ? 1 : 0);

        // appearanceCondition 需要的实时状态
        this.state.maxSameCount = maxSame;
        this.state.uniqueCount = uniqueCount;
        this.state.maxImprintCount = maxImprints;
        this.state.maxRank = maxRank;
    }

    /** 战斗结算：逐条对齐 quest.lua M.onWaveEnd（L563-639） */
    private handleBattleEnd(payload?: any): void {
        if (!payload) return;
        const sim = payload.simulation || null;
        const result = payload.result || null;
        const victory = !!(result ? result.win : (sim && sim.win));
        const army: any[] = Array.isArray(payload.army) ? payload.army : [];
        const rosterCount = army.length;
        const deaths = (sim && typeof sim.allyDeaths === 'number')
            ? sim.allyDeaths
            : (result && typeof result.allyDeaths === 'number' ? result.allyDeaths : 0);
        const survivors = Math.max(0, rosterCount - deaths);
        const baseHp = typeof payload.baseHp === 'number'
            ? payload.baseHp : (sim ? sim.baseHpLeft : 0);
        const waveId = Number(payload.wave) || 0;

        let maxRank = 0;
        let onlyNormal = true;
        let hasRanged = false;
        let hasMelee = false;
        for (let i = 0; i < army.length; i++) {
            const u: any = army[i];
            maxRank = Math.max(maxRank, Number(u.rank) || 1);
            if (String(u.grade) !== 'normal') onlyNormal = false;
            if ((Number(u.distance) || 0) >= 70) hasRanged = true; else hasMelee = true;
        }
        this.state.wave = waveId;

        const set = (type: string, v: number): void => this.setTypeProgress(type, v);
        const add = (type: string, v: number): void => this.addTypeProgress(type, v);

        if (victory) {
            if (deaths <= 1) set('wave_deaths_le_1', 1);
            if (survivors === 1) set('win_with_one_survivor', 1);
            if (baseHp === 1) set('win_with_1_hp', 1);
            if (waveId > 0 && waveId % 10 === 5 && onlyNormal) set('normal_units_only_judgement', 1);
            if (rosterCount === 1 && maxRank >= 4) set('win_with_one_4_star', 1);
            if (rosterCount <= 3) set('win_with_3_or_fewer_units', 1);
            if (rosterCount <= 5) set('win_with_5_or_fewer_units', 1);
            if (hasRanged && !hasMelee) set('ranged_units_only', 1);

            add('no_absorb_waves', 1);
            add('no_nudge_waves', 1);
            add('no_shop_waves', 1);
            add('no_item_waves', 1);

            if (onlyNormal) add('normal_units_only_waves', 1);
            else set('normal_units_only_waves', 0);

            if (maxRank < 3) set('reach_wave_10_no_3_star', waveId);
            else set('reach_wave_10_no_3_star', 0);
        }

        this.handleRoster();
        eventBus.emit('questChanged' as any, this.listCompleted());
    }

    private addProgress(number: number, value: number): void {
        if (this.completed.has(number)) return;
        const def = getQuest(number);
        if (!def) return;
        const cur = (this.progress[number] || 0) + (value || 0);
        this.progress[number] = cur;
        if (cur >= def.objective.target) {
            this.completed.add(number);
            eventBus.emit('questChanged' as any, this.listCompleted());
        }
    }

    /** 供上层精确设置某任务进度（用于战斗类目标） */
    setProgress(number: number, value: number): void {
        if (this.completed.has(number)) return;
        const def = getQuest(number);
        if (!def) return;
        const cur = Math.min(value, def.objective.target);
        this.progress[number] = cur;
        if (cur >= def.objective.target && !this.completed.has(number)) {
            this.completed.add(number);
            eventBus.emit('questChanged' as any, this.listCompleted());
        }
    }

    /** 返回某难度下「当前可接」的任务（按 appearanceCondition 过滤） */
    getAvailable(difficulty?: QuestDifficulty): QuestDef[] {
        if (difficulty) {
            const list = byDifficulty[difficulty] || [];
            return list.filter((q) => this.isEligible(q));
        }
        // 无难度参数：返回所有可接任务
        return allQuests.filter((q) => this.isEligible(q));
    }

    private isEligible(q: QuestDef): boolean {
        if (!q.appearanceCondition) return true;
        try {
            return !!q.appearanceCondition(this.state);
        } catch {
            return false;
        }
    }

    isCompleted(number: number): boolean {
        return this.completed.has(number);
    }

    listCompleted(): number[] {
        return Array.from(this.completed).sort((a, b) => a - b);
    }

    /** 领取奖励：要求已完成且未领过 */
    claim(number: number): ClaimResult {
        const def = getQuest(number);
        if (!def) return { ok: false, reason: 'no-such-quest' };
        if (this.claimed.has(number)) return { ok: false, reason: 'already-claimed' };
        if (!this.completed.has(number)) return { ok: false, reason: 'not-completed' };
        this.claimed.add(number);
        return { ok: true, reward: def.reward };
    }

    /** 重置全部进度（不触碰存档） */
    reset(): void {
        this.progress = {};
        this.completed = new Set();
        this.claimed = new Set();
    }

    // ---- 存档桥接（数据驱动持久化，脏档经 QuestSave.migrate） ----
    serialize(): QuestSaveData {
        return { completedQuests: this.listCompleted() };
    }

    load(raw: any): void {
        const data = migrateQuestSave(raw);
        this.reset();
        for (const n of data.completedQuests) {
            if (getQuest(n)) {
                this.progress[n] = getQuest(n)!.objective.target;
                this.completed.add(n);
            }
        }
    }
}

/** 全局单例 */
export const questManager = new QuestManager();
export { defaultQuestSave };
