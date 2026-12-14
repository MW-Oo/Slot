/**
 * 持久化部队系统（纯逻辑，不引 cc）。
 *
 * 对齐原版 battlefield.lua：
 *   - rosterUnits 跨波持久（endBattle 时从 roster 具现化 allies，战斗死亡不回写 roster）；
 *   - 每次胜利把 1 个单位的「连线步」生成到 roster：spawn(symbol, count)（L5148-5286）；
 *   - 吸收由玩家拖拽触发（L3517-4055）；规则本身（absorbLV 增长 / rank 阈值 / class select）逐行复刻；
 *   - class select 的选项由 PromotionOptions.getPromotionOptions(unit, targetRank) 生成。
 */

import { RNG } from '../../Utils/RNG';
import { GradeKey, SymbolKey } from '../../Model/Config/GameConfig';
import { rollGrade } from '../Progression/Economy';
import { stoneSystem } from '../Systems/StoneSystem';
import { absorbSystem } from '../Systems/AbsorbSystem';
import {
    getPromotionOptions, PromotionOption,
} from '../Progression/PromotionOptions';
import { eventBus } from '../../Manager/EventBus';
import {
    RosterUnit, createRosterUnit, updateRankFromAbsorbLv, applyClassSelection,
    absorbLvMultipliers, BaseStatsSnapshot,
} from './RosterUnit';
import { rollList, RolledOption } from '../../Model/Config/RandomOptionData';
import {
    computeRandomOptionHpMul, computeRandomOptionAspdMul,
    computeRandomOptionRangeMul, computeRandomOptionSpeedMul,
} from './RandomOptionMods';

/** 单个单位出生的随机词条（原版 rollForSpawn → randomOptions[1]） */
function rollSpawnOption(rng: RNG, grade: string): { id: string; value: number; raw?: RolledOption } | null {
    try {
        const list = rollList(1, () => rng.next(), grade);
        const ro = list && list[0];
        if (!ro) return null;
        const raw = String((ro.variant && ro.variant.value) || '0');
        const m = /(-?\d+(?:\.\d+)?)/.exec(raw);
        const n = m ? Number(m[1]) : 0;
        const pct = raw.indexOf('%') >= 0 ? n / 100 : n;
        return { id: String(ro.id), value: isFinite(pct) ? pct : 0, raw: ro };
    } catch (e) {
        return null;
    }
}

function optionNumber(id: string, opts: any[]): number {
    let sum = 0;
    for (let i = 0; i < opts.length; i++) {
        const o = opts[i];
        if (o && String(o.id) === id) sum += Number(o.value) || 0;
    }
    return sum;
}

/** class select 待选项（同一时间只处理一个单位） */
export interface PendingClassSelect {
    unit: RosterUnit;
    targetRank: number;
    prevRank: number;
    base: BaseStatsSnapshot;
    options: PromotionOption[];
}

export class RosterSystem {
    units: RosterUnit[] = [];
    /** 当前打开中的 class select（供 UI 选择后回调） */
    current: PendingClassSelect | null = null;

    reset(): void {
        this.units = [];
        this.current = null;
    }

    /** 部队总战力（UI / 结算用） */
    totalPower(): number {
        let p = 0;
        for (let i = 0; i < this.units.length; i++) p += this.units[i].power;
        return p;
    }

    summary(): string {
        let maxRank = 1;
        let maxLv = 1;
        for (let i = 0; i < this.units.length; i++) {
            const u = this.units[i];
            if (u.rank > maxRank) maxRank = u.rank;
            if (u.absorbLv > maxLv) maxLv = u.absorbLv;
        }
        return 'UNITS ' + this.units.length + '  MAX R' + maxRank + '  ALV' + maxLv;
    }

    /**
     * 一次胜利召唤单位进 roster（原版 battlefield:spawn，1 步 = 1 单位）。
     * 品阶按石头概率 roll（StoneSystem），并给每个单位 roll 一个出生随机词条。
     */
    spawnFromWin(symbol: SymbolKey, count: number, rng: RNG, jungsu: number = 0): RosterUnit[] {
        const n = Math.max(1, Math.min(10, Math.floor(Number(count) || 1)));
        // 原版没有硬性人口上限：超过 ui.maxUnit 只让顶栏数字变红提示（render.lua），
        // 召唤出的单位照常入队，不丢弃连线奖励。
        const probs = stoneSystem.spawnProbabilities() as any;
        const spawned: RosterUnit[] = [];
        for (let i = 0; i < n; i++) {
            let grade: GradeKey = 'normal';
            try { grade = rollGrade(rng, probs); } catch (e) { grade = 'normal'; }
            const unit = createRosterUnit(symbol, grade, 1, 1);
            const opt = rollSpawnOption(rng, grade);
            if (opt) unit.randomOptions.push({ id: opt.id, value: opt.value });
            unit.maxImprintSlots = unit.maxImprintSlots || 1;
            // 出生随机词条 → 静态乘区（HP / ASPD / 射程 / 移速；ATK 类在战斗中逐次计算）
            applyStaticRandomOptions(unit, jungsu);
            this.units.push(unit);
            spawned.push(unit);
        }
        // 原版不做自动合并：吸收完全由玩家在战场预览里拖拽触发（L3517-4055）。
        eventBus.emit('rosterChanged' as any, this.units);
        return spawned;
    }

    /**
     * 吸收预览（原版 battlefield.lua 3616-3712 computeAbsorbPreview 的简化版）：
     * 在确认界面里展示吸收 LV 增量、被吸收单位带来的印记及其处理方式，
     * 印记槽已满时让玩家选择「替换哪个槽」或「转换成吸收 LV」。
     */
    previewAbsorb(absorber: RosterUnit, victim: RosterUnit): {
        lvGain: number;
        incoming: any | null;
        action: 'none' | 'insert' | 'upgrade' | 'max' | 'replace';
        slot: number;
        maxSlots: number;
        convertBonus: number;
        needsChoice: boolean;
    } {
        const grant = absorbSystem.onAbsorb();
        let lvGain = 1 + Math.floor(Math.max(0, victim && victim.absorbLv) / 10);
        lvGain += Math.max(0, Math.floor(optionNumber('12', (victim && victim.randomOptions) as any)));
        if (grant.absorbLv > 0) lvGain += grant.absorbLv;

        const maxSlots = Math.max(1, Math.min(5, Number(absorber && absorber.maxImprintSlots) || 1));
        const src: any[] = (victim && Array.isArray(victim.imprints)) ? victim.imprints : [];
        const mine: any[] = (absorber && Array.isArray(absorber.imprints)) ? absorber.imprints : [];
        let incoming: any = null;
        for (let i = 0; i < src.length; i++) {
            if (src[i] && src[i].id) { incoming = src[i]; break; }
        }
        let action: 'none' | 'insert' | 'upgrade' | 'max' | 'replace' = 'none';
        let slot = 1;
        if (incoming) {
            let same = -1;
            for (let i = 0; i < mine.length; i++) {
                if (mine[i] && mine[i].id === incoming.id) { same = i; break; }
            }
            if (same >= 0) {
                const cur = Number(mine[same].level) || 1;
                const maxLv = Number(mine[same].maxLevel) || Number(incoming.maxLevel) || 5;
                slot = same + 1;
                action = cur >= maxLv ? 'max' : 'upgrade';
            } else {
                let free = -1;
                for (let i = 0; i < maxSlots; i++) { if (!mine[i]) { free = i; break; } }
                if (free >= 0) { slot = free + 1; action = 'insert'; }
                else { slot = 1; action = 'replace'; }
            }
        }
        return {
            lvGain: Math.max(0, lvGain),
            incoming,
            action,
            slot,
            maxSlots,
            convertBonus: incoming ? 1 : 0,
            needsChoice: action === 'replace',
        };
    }

    /** 执行一次吸收（victim 被 absorber 吃掉），逐行对齐 battlefield.lua L3616-4055：
     *   lvGain = 1 + floor(victim.absorbLv / 10) + 午餐盒词条 + 印记加成
     *   absorber.absorbLv += lvGain → 乘区增量 → rank 阈值推导（可能触发 class select）
     * @param plan 确认界面里的选择：replaceSlot(1-based) 指定被替换的印记槽；convert 表示把印记转成吸收 LV
     */
    absorb(absorber: RosterUnit, victim: RosterUnit,
        plan?: { replaceSlot?: number; convert?: boolean; convertBonus?: number }): { ok: boolean; lvGain?: number; rankUp?: number } {
        if (!absorber || !victim || absorber === victim) return { ok: false };
        if (victim.needsClassSelect) return { ok: false }; // 待选子类期间不可被吸收
        if (this.units.indexOf(absorber) < 0 || this.units.indexOf(victim) < 0) return { ok: false };

        let lvGain = 1 + Math.floor(Math.max(0, victim.absorbLv) / 10);

        // 午餐盒（词条 12）：被吸收时吸收 LV 额外 +N
        lvGain += Math.max(0, Math.floor(optionNumber('12', victim.randomOptions as any)));

        // 印记搬运 / 转换（原版连印记一起吸收，槽位满时由玩家选择）
        if (plan && plan.convert) lvGain += Math.max(0, Number(plan.convertBonus) || 0);
        this.mergeImprints(absorber, victim, plan);

        // 局内词条 13 / 18（Golden Egg / Emergency Fund）：每次吸收额外奖励
        const grant = absorbSystem.onAbsorb();
        // 被吸收单位自带的 13 / 18 词条
        const victimJungsu = Math.max(0, Math.floor(optionNumber('13', victim.randomOptions as any)));
        const victimCoins = Math.max(0, Math.floor(optionNumber('18', victim.randomOptions as any)));
        const jungsuGain = (grant.jungsu || 0) + victimJungsu;
        const coinGain = (grant.coins || 0) + victimCoins;
        if (grant.absorbLv > 0) lvGain += grant.absorbLv;

        const oldLv = absorber.absorbLv;
        absorber.absorbLv = Math.max(1, oldLv + Math.max(0, lvGain));

        // 吸收等级乘区增量（ratio = new / old，1 级无加成）
        const oldM = absorbLvMul(oldLv);
        const newM = absorbLvMul(absorber.absorbLv);
        absorber.applyAbsorbLvMultiplier({
            hp: oldM.hp > 0 ? newM.hp / oldM.hp : newM.hp,
            atk: oldM.atk > 0 ? newM.atk / oldM.atk : newM.atk,
            aspd: oldM.aspd > 0 ? newM.aspd / oldM.aspd : newM.aspd,
        });

        absorber.absorbedSymbols[victim.symbol] = true;

        // 移除 victim（含其印记随吸收转移）
        const idx = this.units.indexOf(victim);
        if (idx >= 0) this.units.splice(idx, 1);

        // rank 推导（可能触发 class select）
        const rankUp = updateRankFromAbsorbLv(absorber);

        if (jungsuGain > 0 || coinGain > 0) {
            eventBus.emit('absorbCompleted' as any, { jungsu: jungsuGain, coins: coinGain });
        }
        eventBus.emit('rosterChanged' as any, this.units);
        return { ok: true, lvGain: lvGain, rankUp: rankUp };
    }

    /** 印记搬运：同 id 升级；否则塞空槽；无空槽时按玩家选择替换指定槽或转换（丢弃） */
    private mergeImprints(absorber: RosterUnit, victim: RosterUnit,
        plan?: { replaceSlot?: number; convert?: boolean }): void {
        const incoming = Array.isArray(victim.imprints) ? victim.imprints : [];
        absorber.imprints = absorber.imprints || [];
        const maxSlots = Math.max(1, Math.min(5, Number(absorber.maxImprintSlots) || 1));
        let replaceSlot = (plan && typeof plan.replaceSlot === 'number') ? plan.replaceSlot - 1 : -1;
        for (let i = 0; i < incoming.length; i++) {
            const imp = incoming[i];
            if (!imp || !imp.id) continue;
            let existing: any = null;
            for (let s = 0; s < absorber.imprints.length; s++) {
                if (absorber.imprints[s] && absorber.imprints[s].id === imp.id) {
                    existing = absorber.imprints[s];
                    break;
                }
            }
            if (existing) {
                const maxLv = Number(existing.maxLevel) || Number(imp.maxLevel) || 5;
                existing.level = Math.min(maxLv, (Number(existing.level) || 1) + 1);
            } else if (absorber.imprints.length < maxSlots) {
                absorber.imprints.push(imp);
            } else if (replaceSlot >= 0 && replaceSlot < maxSlots) {
                absorber.imprints[replaceSlot] = imp;
                replaceSlot = -1;
            }
            // 其余情况：玩家选择「转换」或直接丢弃（转换的 LV 奖励在 absorb() 里结算）
        }
    }

    /** 是否有待处理的 class select */
    hasPendingClassSelect(): boolean {
        for (let i = 0; i < this.units.length; i++) {
            if (this.units[i].needsClassSelect) return true;
        }
        return false;
    }

    /**
     * 打开下一个 class select（原版 L9680-9746）：找出第一个 needsClassSelect 的单位，
     * 用 PromotionOptions 生成候选。无候选时清标记并跳过。
     */
    beginClassSelect(random: () => number): PendingClassSelect | null {
        let unit: RosterUnit | null = null;
        for (let i = 0; i < this.units.length; i++) {
            const u = this.units[i];
            if (u.needsClassSelect) { unit = u; break; }
        }
        if (!unit) { this.current = null; return null; }

        const targetRank = Math.max(2, Math.floor(unit.classSelectTargetRank || 2));
        const prevRank = Math.max(1, targetRank - 1);
        const base: BaseStatsSnapshot = unit.classSelectBaseStats
            || { hp: unit.hp, atk: unit.atk, aspd: unit.aspd };

        let options: PromotionOption[] = [];
        try {
            options = getPromotionOptions({
                sym: unit.symbol,
                grade: unit.grade,
                rank: unit.rank,
                subclass: unit.subclass || undefined,
                subclassKey: unit.subclassKey || undefined,
                subclassName: unit.subclassName || undefined,
            }, targetRank, random) || [];
        } catch (e) {
            options = [];
        }

        if (options.length === 0) {
            // 原版无候选时清标记（L9736-9739）
            unit.needsClassSelect = false;
            unit.classSelectTargetRank = 0;
            unit.classSelectBaseStats = null;
            this.current = null;
            return this.beginClassSelect(random);
        }

        this.current = { unit: unit, targetRank: targetRank, prevRank: prevRank, base: base, options: options };
        return this.current;
    }

    /** 应用当前 class select 的第 index 个候选 */
    applyClassOption(index: number): { ok: boolean; choice?: PromotionOption } {
        const cur = this.current;
        if (!cur) return { ok: false };
        const i = Math.floor(Number(index));
        if (!(i >= 0 && i < cur.options.length)) return { ok: false };
        const choice = cur.options[i];
        applyClassSelection(cur.unit, cur.targetRank, cur.prevRank, cur.base, {
            id: choice.id, name: choice.name, asset: choice.asset,
        });
        this.current = null;
        eventBus.emit('rosterChanged' as any, this.units);
        eventBus.emit('classSelected' as any, { unit: cur.unit, choice: choice, rank: cur.targetRank });
        return { ok: true, choice: choice };
    }

    /** 供 UI：每个单位的展示摘要（ASCII） */
    unitSummary(u: RosterUnit): string {
        const cls = u.subclass ? (' ' + asciiLabel(u.subclass)) : '';
        return String(u.symbol) + ' R' + u.rank + ' ALV' + u.absorbLv + cls;
    }
}

/** 把出生词条的静态部分折算进三围（battlefield.lua L382-430） */
function applyStaticRandomOptions(u: RosterUnit, jungsu: number): void {
    const opts: any[] = u.randomOptions || [];
    if (opts.length === 0) return;
    const hpMul = computeRandomOptionHpMul(opts);
    const aspdMul = computeRandomOptionAspdMul(opts, jungsu);
    const rangeMul = computeRandomOptionRangeMul(opts, String(u.symbol));
    const speedMul = computeRandomOptionSpeedMul(opts, String(u.symbol));
    if (hpMul !== 1) u.hp = Math.max(1, Math.floor(u.hp * hpMul + 0.5));
    if (aspdMul !== 1) u.aspd = Math.max(0.05, u.aspd * aspdMul);
    if (rangeMul !== 1) u.distance = Math.max(1, u.distance * rangeMul);
    if (speedMul !== 1) u.speed = Math.max(1, u.speed * speedMul);
}

/** 吸收等级乘区（委托 RosterUnit 的同一实现，避免两套数字） */
function absorbLvMul(level: number): { hp: number; atk: number; aspd: number } {
    return absorbLvMultipliers(level);
}

/** 把韩文/非 ASCII 标签转成占位（像素字体只支持拉丁；后续本地化替换） */
function asciiLabel(s: string): string {
    let ok = true;
    for (let i = 0; i < s.length; i++) {
        const c = s.charCodeAt(i);
        if (c < 32 || c > 126) { ok = false; break; }
    }
    return ok ? s : 'UNIT';
}

export const rosterSystem = new RosterSystem();
