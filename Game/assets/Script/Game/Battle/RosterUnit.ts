/**
 * 持久化部队单位（Roster Unit）—— 忠实移植自 SlotBound battlefield.lua 的 rosterUnits 结构。
 *
 * 【为什么需要它】旧实现的部队是「每波重新召唤」，战斗结束即清空，导致原版最核心的
 * 「跨波养单位 / 吸收成长 / 晋升选子类」三条主循环完全不存在。本文件按原版语义实现：
 *   - 单位跨波持久存在（战斗死亡不会从部队移除，见 battlefield.lua endBattle）；
 *   - 吸收（absorb）只提升 absorbLV，rank 由 absorbLV 阈值推导（L765-1022）；
 *   - rank 达到 2（全部职业）/ 3（分支职业）时进入 class select，选完子类才结算属性（L4332-4579）。
 *
 * 数值口径（逐行对齐）：
 *   - 初始三围 = ALLY_PRESETS（battlefield.lua L5289-5303），品阶起始乘区恒为 1（L592-599）；
 *   - 吸收等级乘区 = evolution.getAbsorbLvMultipliers(level - 1)，1 级无加成（L1024-1046）；
 *   - 子类覆盖 = PromotionStats.getSubclassBaseStats × 吸收等级乘区（L9636-9649 / L4564-4576）；
 *   - 晋升属性 = 目标 PWR 倍率（rankMultipliers）反解回三围（L909-993 / L4394-4515）。
 */

import { GAME_CONFIG, GradeKey, SymbolKey } from '../../Model/Config/GameConfig';
import { getAllyPreset } from '../../Model/Config/UnitData';
import {
    power as powerOf, solveDeltaHP, solveDeltaATK, solveDeltaASPD,
} from '../Power';
import { getSubclassBaseStats } from '../Progression/PromotionStats';
import { applyToUnit, SkillDef } from '../../Model/Config/SkillData';
import { getImprintForUnit } from '../../Model/Config/ImprintData';

/** 单位携带的随机词条实例（原版 roster 单位的 randomOptions 元素） */
export interface RosterRandomOption {
    id: string;
    value?: number;
}

const ORDER: GradeKey[] = GAME_CONFIG.unitGrades.order;
const EVO = GAME_CONFIG.evolution;

let NEXT_ID = 1;

/** 单位 id（原版没有全局 id，视图层需要稳定键，这里自增） */
export function nextRosterId(): number {
    return NEXT_ID++;
}

/** 吸收等级乘区：level 从 1 开始，1 级无加成（原版 applyAbsorbLvToRosterStats） */
export function absorbLvMultipliers(absorberLevel: number): { hp: number; atk: number; aspd: number } {
    const eff = Math.max(0, Math.floor(Number(absorberLevel) || 1) - 1);
    return EVO.getAbsorbLvMultipliers(eff);
}

/** 品阶对应的印记槽位（constants.lua L37-44） */
export function imprintSlotsForGrade(grade: GradeKey): number {
    const slots: Record<string, number> = {
        normal: 1, advanced: 2, rare: 3, legendary: 4, prism: 5,
    };
    return slots[grade] || 1;
}

/**
 * rank 升级时是否需要玩家选择子类（battlefield.lua L866-895）。
 * rank2：六个职业全部触发；rank3：仅特定分支子类触发（maxRank=3，故无 4/5）。
 */
export function needsClassSelectAt(u: RosterUnit, rank: number): boolean {
    if (rank === 2) return true;
    if (rank !== 3) return false;
    const sc = u.subclass;
    const KEY: Record<string, string[]> = {
        W: ['MiniSwordMan02', '병사', '해적', '엘프병사', '사수 병사', '성기사', '염투사',
            '마검사', '암검사', '스펙터', '스카우트'],
        S: ['MiniSpearMan02', '창위병', '엘프창병', '약탈자', '엘프 보병', '바이킹'],
        A: ['MiniArcherMan02', '석궁수', '엘프궁수', '엘프 궁수', '순찰자', '레인저'],
        M: ['주술사', '치유술사', '엘프법사'],
        D: ['황제', '엔트', '빅터', '드루이드', '베테랑', '해적왕'],
        H: ['돌격병', '엘프 기병', '야만 기병', '도끼 기병'],
    };
    const list = KEY[u.symbol] || [];
    return list.indexOf(sc) >= 0;
}

/** 原版 classSelectBaseStats：进入 class select 时快照，用于结算晋升属性 */
export interface BaseStatsSnapshot {
    hp: number;
    atk: number;
    aspd: number;
}

export class RosterUnit {
    id: number;
    symbol: SymbolKey;
    grade: GradeKey;
    rank: number = 1;
    /** 吸收等级，初始 1（1 级无属性加成） */
    absorbLv: number = 1;

    subclass: string = '';
    subclassName: string = '';
    subclassKey: string = '';

    hp: number;
    atk: number;
    aspd: number;

    distance: number;
    speed: number;
    role: string;

    imprints: any[] = [];
    maxImprintSlots: number = 1;
    randomOptions: RosterRandomOption[] = [];

    absorbedSymbols: Record<string, boolean> = {};

    /** 玩家在准备阶段摆放的站位（战斗世界坐标；undefined = 用默认阵型） */
    formationX?: number;
    formationY?: number;

    /** class select 待处理标记 */
    needsClassSelect: boolean = false;
    classSelectTargetRank: number = 0;
    classSelectBaseStats: BaseStatsSnapshot | null = null;

    /** 技能（由 SkillData.applyToUnit 根据 subclass / subclassKey 查表写入） */
    skillDefs?: SkillDef[];
    primarySkillDef?: SkillDef;
    skillName?: string;
    skillDesc?: string;
    skillIcon?: string;
    showSkillBarInBattle?: boolean;
    alwaysShowBarInBattle?: boolean;
    hpBarLiftBars?: number;

    constructor(symbol: SymbolKey, grade: GradeKey, rank: number = 1, absorbLv: number = 1) {
        this.id = nextRosterId();
        this.symbol = symbol;
        this.grade = ORDER.indexOf(grade) >= 0 ? grade : 'normal';
        this.rank = Math.max(1, Math.floor(Number(rank) || 1));
        this.absorbLv = Math.max(1, Math.floor(Number(absorbLv) || 1));

        const p = getAllyPreset(this.symbol) || getAllyPreset('W')!;
        this.hp = Math.max(1, p.HP);
        this.atk = Math.max(0, p.DMG);
        this.aspd = Math.max(0.05, p.atkPeriod > 0 ? 1 / p.atkPeriod : 1);
        this.distance = p.distance;
        this.speed = p.speed;
        this.role = p.role;
        this.maxImprintSlots = imprintSlotsForGrade(this.grade);

        // 原版 spawn：品阶乘区恒 1 → 吸收等级乘区 → 子类绝对属性覆盖
        this.applyAbsorbLvMultiplier(absorbLvMultipliers(this.absorbLv));

        // rank1 单位的默认子类（battlefield.lua L23-79）由品阶决定；决定三围与技能
        if (this.rank === 1) this.applyDefaultRankOneSubclass();
        if (this.subclass || this.subclassName) this.applySubclassStats();
        this.applySkills();
        // 默认印记：原版 getImprintFromUnit(sym, grade)（imprint.lua L605-694）
        const imp = getImprintForUnit(this.symbol as any, this.grade as any);
        if (imp && this.imprints.length === 0) {
            // 原版 imprint.lua 688：rarity = 单位品阶（jackpot5th 视为 prism），
            // 印记面板据此给槽位做调色板换色
            this.imprints.push({ id: imp.id, level: 1, name: imp.name, maxLevel: 5, rarity: this.grade });
        }
    }

    /** battlefield.lua L23-79 applyDefaultRankOneSubclass（仅 rank1 且尚未有子类时） */
    applyDefaultRankOneSubclass(): void {
        if (this.rank !== 1) return;
        if (this.subclass || this.subclassName || this.subclassKey) return;
        let cls = '';
        if (this.symbol === 'W') {
            if (this.grade === 'prism') cls = '크루세이더';
            else if (this.grade === 'advanced') cls = '철퇴병';
            else if (this.grade === 'rare') cls = '투사';
            else if (this.grade === 'legendary') cls = '해골 투사';
        } else if (this.grade === 'advanced') {
            if (this.symbol === 'A') cls = '정찰병';
            else if (this.symbol === 'S') cls = '보병';
            else if (this.symbol === 'H') cls = '철기병';
            else if (this.symbol === 'M') cls = '마도사';
            else if (this.symbol === 'D') cls = '드루이드';
        }
        if (!cls) return;
        this.subclass = cls;
        this.subclassName = cls;
        this.subclassKey = cls;
    }

    /** 用 SkillData 写入 skillDefs / primarySkillDef / 展示字段 */
    applySkills(): void {
        const desc: any = {
            subclass: this.subclass || undefined,
            subclassKey: this.subclassKey || undefined,
            subclassName: this.subclassName || undefined,
        };
        applyToUnit(desc);
        this.skillDefs = desc.skillDefs;
        this.primarySkillDef = desc.primarySkillDef;
        this.skillName = desc.skillName;
        this.skillDesc = desc.skillDesc;
        this.skillIcon = desc.skillIcon;
        this.showSkillBarInBattle = desc.showSkillBarInBattle;
        this.alwaysShowBarInBattle = desc.alwaysShowBarInBattle;
        this.hpBarLiftBars = desc.hpBarLiftBars;
    }

    /** 战力（与原版 Power.power 同量纲） */
    get power(): number {
        return powerOf(this.hp, this.atk, this.aspd);
    }

    toStats(): { hp: number; atk: number; aspd: number } {
        return { hp: this.hp, atk: this.atk, aspd: this.aspd };
    }

    /** 直接乘一组乘区（吸收等级增量用） */
    applyAbsorbLvMultiplier(m: { hp: number; atk: number; aspd: number }): void {
        this.hp = Math.max(1, Math.floor(this.hp * m.hp + 0.5));
        this.atk = Math.max(0, this.atk * m.atk);
        this.aspd = Math.max(0.05, this.aspd * m.aspd);
    }

    /** 子类绝对属性覆盖（PromotionStats.getSubclassBaseStats × 吸收等级乘区） */
    applySubclassStats(): void {
        if (!this.subclass && !this.subclassName) return;
        const sb = getSubclassBaseStats({ id: this.subclass, name: this.subclassName });
        if (!sb) return;
        const absM = absorbLvMultipliers(this.absorbLv);
        this.hp = Math.max(1, Math.floor((sb.hp || this.hp) * absM.hp + 0.5));
        this.atk = Math.max(0, (sb.atk || this.atk) * absM.atk);
        this.aspd = Math.max(0.05, (sb.aspd || this.aspd) * absM.aspd);
        if (sb.distance) this.distance = sb.distance;
    }

    summary(): string {
        return String(this.symbol) + ' R' + this.rank + ' ALV' + this.absorbLv;
    }
}

/** 工厂 */
export function createRosterUnit(symbol: SymbolKey, grade: GradeKey, rank: number = 1, absorbLv: number = 1): RosterUnit {
    return new RosterUnit(symbol, grade, rank, absorbLv);
}

function getPWR(hp: number, atk: number, aspd: number): number {
    return powerOf(hp || 0, atk || 0, aspd || 0);
}

/**
 * 按目标 PWR 倍率把三围推到 targetP（battlefield.lua L909-993 / L4463-4510）。
 * 顺序：先按 0.40 / 0.50 / 0.10 权重解 HP / ATK / ASPD，再用 +1 微调兜底。
 */
export function applyTargetPower(u: RosterUnit, targetP: number): void {
    let hp = u.hp;
    let atk = u.atk;
    let aspd = Math.max(0.05, u.aspd);
    const k = Number(EVO.aspdGrowth.internalScale) || 1;

    const applyOnce = (): boolean => {
        let curP = getPWR(hp, atk, aspd);
        let rem = targetP - curP;
        if (rem <= 0.01) return true;

        const shareHP = rem * 0.40;
        let dHP = solveDeltaHP(hp, atk, aspd, shareHP) || 0;
        hp = Math.max(1, Math.floor(hp + Math.max(0, Math.floor(dHP + 0.5)) + 0.5));

        curP = getPWR(hp, atk, aspd);
        rem = targetP - curP;
        if (rem <= 0.01) return true;

        const shareATK = rem * (0.50 / 0.60);
        let dATK = solveDeltaATK(hp, atk, aspd, shareATK) || 0;
        atk = Math.max(0, Math.floor(atk + Math.max(0, Math.floor(dATK + 0.5)) + 0.5));

        curP = getPWR(hp, atk, aspd);
        rem = targetP - curP;
        if (rem <= 0.01) return true;

        const dASPD = solveDeltaASPD(hp, atk, aspd, rem) || 0;
        aspd = Math.max(0.05, aspd + Math.max(0, dASPD * k));
        return (getPWR(hp, atk, aspd) + 0.01) >= targetP;
    };

    for (let i = 0; i < 4; i++) {
        if (applyOnce()) break;
    }

    let guard = 0;
    while (guard < 40) {
        const curP = getPWR(hp, atk, aspd);
        if (curP + 0.01 >= targetP) break;
        const pHP = getPWR(hp + 1, atk, aspd);
        const pATK = getPWR(hp, atk + 1, aspd);
        const pASPD = getPWR(hp, atk, aspd + 0.01);
        if (pATK >= pHP && pATK >= pASPD) atk += 1;
        else if (pHP >= pASPD) hp += 1;
        else aspd += 0.01;
        guard++;
    }

    u.hp = hp;
    u.atk = atk;
    u.aspd = aspd;
}

/**
 * rank 提升时按 rankMultipliers 结算属性（battlefield.lua L909-993）。
 * targetP = (当前 PWR / 上一阶目标倍率) × 本阶目标倍率。
 * 注意：原版这里用 absorbLV（不减 1）反解基准 PWR，逐位复刻。
 */
export function applyRankUpStats(u: RosterUnit, newRank: number): void {
    const grade = u.grade || 'normal';
    const mult: any = (EVO.rankMultipliers as any)[grade] || {};
    const targetTotalMult = Number(mult[newRank] || 1) || 1;
    const prevTotalMult = Number(mult[newRank - 1] || 1) || 1;
    const absM = EVO.getAbsorbLvMultipliers(Math.max(0, Math.floor(u.absorbLv || 0)));
    const p0 = getPWR(u.hp / absM.hp, u.atk / absM.atk, u.aspd / absM.aspd);
    const targetP = (p0 / Math.max(1e-9, prevTotalMult)) * targetTotalMult;
    applyTargetPower(u, targetP);
    u.rank = newRank;
}

/**
 * class select 选中后结算（battlefield.lua L4332-4579，maxRank=3 只用通用分支）。
 * @param base classSelectBaseStats（进入选择时的快照）
 */
export function applyClassSelection(
    u: RosterUnit,
    targetRank: number,
    prevRank: number,
    base: BaseStatsSnapshot,
    choice: { id: string; name: string; asset?: string },
): void {
    u.subclass = choice.id;
    u.subclassName = choice.name;
    u.subclassKey = choice.asset || choice.name;
    u.needsClassSelect = false;
    u.classSelectTargetRank = 0;
    u.classSelectBaseStats = null;

    const hp0 = Math.max(1, Number(base && base.hp) || u.hp);
    const atk0 = Math.max(0, Number(base && base.atk) || u.atk);
    const aspd0 = Math.max(0.05, Number(base && base.aspd) || u.aspd);

    u.hp = hp0;
    u.atk = atk0;
    u.aspd = aspd0;

    if (targetRank < 4) {
        // 通用晋升：目标 PWR 倍率反解（L4436-4516）
        const mult: any = (EVO.rankMultipliers as any)[u.grade] || {};
        const targetTotalMult = Number(mult[targetRank] || 1) || 1;
        const prevTotalMult = Number(mult[prevRank] || 1) || 1;
        const absM = EVO.getAbsorbLvMultipliers(Math.max(0, Math.floor(u.absorbLv || 0)));
        const p0 = getPWR(hp0 / absM.hp, atk0 / absM.atk, aspd0 / absM.aspd);
        const targetP = (p0 / Math.max(1e-9, prevTotalMult)) * targetTotalMult;
        u.rank = targetRank;
        applyTargetPower(u, targetP);
    } else {
        // 4/5 阶当前配置不可达（maxRankByGrade=3），保留兜底：直接套用倍率
        const mult: any = (EVO.rankMultipliers as any)[u.grade] || {};
        const targetTotalMult = Number(mult[targetRank] || 1) || 1;
        const prevTotalMult = Number(mult[prevRank] || 1) || 1;
        const scale = targetTotalMult / Math.max(1e-9, prevTotalMult);
        u.hp = Math.max(1, Math.floor(u.hp * scale + 0.5));
        u.atk = Math.max(0, u.atk * scale);
        u.aspd = Math.max(0.05, u.aspd * scale);
        u.rank = targetRank;
        u.applySubclassStats();
    }

    u.maxImprintSlots = imprintSlotsForGrade(u.grade);
    u.applySkills();
}

/**
 * 由吸收等级推导 rank（battlefield.lua L765-1022）。
 * - 若新 rank 需要选子类：只置 needsClassSelect 快照，不立即改 rank / 属性；
 * - 否则立即 rank+1 并按 rankMultipliers 结算属性。
 * @returns 本次提升到的 rank（0 表示没有变化）
 */
export function updateRankFromAbsorbLv(u: RosterUnit): number {
    const thresholds: any = (EVO.rankThresholds as any)[u.grade] || {};
    const maxRank = Number((EVO.maxRankByGrade as any)[u.grade] || 1);
    const lv = Math.max(0, Math.floor(Number(u.absorbLv) || 0));
    let newRank = 1;
    for (let r = 2; r <= maxRank; r++) {
        const thr = Number(thresholds[r]);
        if (thr && lv >= thr) newRank = r;
        else break;
    }
    const oldRank = u.rank || 1;
    if (newRank <= oldRank) return 0;

    for (let r = oldRank + 1; r <= newRank; r++) {
        if (needsClassSelectAt(u, r)) {
            u.needsClassSelect = true;
            u.classSelectTargetRank = r;
            if (!u.classSelectBaseStats) {
                u.classSelectBaseStats = { hp: u.hp, atk: u.atk, aspd: u.aspd };
            }
            return r;
        }
        applyRankUpStats(u, r);
    }
    return newRank;
}
