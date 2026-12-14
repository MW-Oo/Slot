/**
 * 随机词条三选一（纯逻辑层，不引 cc，ES2015）。
 *
 * 【接线目的】RandomOptionData.ts 的 22 个词条早已移植，但此前从未被主循环读取。
 * 词条表的 effect 字段是韩文描述（含 {atk.png} 之类图标占位），直接丢给
 * EffectSystem.addOption() 会落到「未知键兜底」里，几乎等于没效果。
 * 因此这里建立一张 **词条 id → 可聚合效果键** 的映射表，让每次选择都真实改变
 * RunModifiers / BattleMods。
 *
 * 【诚实标注】原版有一批词条是「条件触发」（首击 / 低血 / 审判波 / 吸收时…），
 * 当前版本尚未实现条件系统，这类词条按「等价常驻加成」近似，用 approx=true 标出，
 * UI 会显示 ~ 前缀。纯数值与纯标量类词条是精确映射。
 */
import { eventBus } from '../../Manager/EventBus';
import {
    RANDOM_OPTIONS, rollList, RolledOption,
} from '../../Model/Config/RandomOptionData';
import { ConditionId } from '../Battle/BattleTypes';
import { CONDITION_LABELS } from '../Battle/BattleConditions';
import { effectSystem } from './EffectSystem';
import { conditionSystem } from './ConditionSystem';
import { absorbSystem, AbsorbKind } from './AbsorbSystem';

/** 词条效果落点：战斗乘区 / 吸收触发 / 旋转折扣 / 标志位 */
export type OptionChannel = 'battle' | 'absorb' | 'spin' | 'flag';

export interface OptionRule {
    /** 主聚合键（BattleMods 字段 / RunModifiers 标量 / 'rerollFree' 标志；条件类与吸收类为 ''） */
    key: string;
    /** 副聚合键（仅 08 Madness 的 dmgTaken，写入 damageTakenBonus） */
    key2?: string;
    /** 英文短名（像素字体只支持拉丁） */
    name: string;
    /** 是否为近似实现（全部词条现已精确实现，此字段保留仅用于 UI 前缀兼容） */
    approx: boolean;
    /** 条件触发类词条：写入 ConditionSystem，由 60Hz 模拟器逐次命中判定 */
    condition?: ConditionId;
    /** 效果落点通道 */
    channel?: OptionChannel;
    /** 吸收类词条的吸收种类（lv / jungsu / coins） */
    absorbKind?: AbsorbKind;
    /** 展示用标签（缺省回退到 key） */
    label?: string;
    /** 数值展示单位 */
    unit?: 'pct' | 'flat' | 'lv' | 'essence' | 'gold' | 'flag';
}

/**
 * 22 个词条 → 效果键 / 条件 id / 通道。
 * 【第 5 轮】04/05/06/09/10/11/20/21 共 8 个战斗条件类改为真实条件判定；
 * 19/22 是结算期条件，由 Bootstrap 处理。
 * 【第 8 轮】修正 6 个语义错配词条：
 *   08 Madness         —— value 攻击+ / dmgTaken 受伤+（双字段，之前只取了 value 且误当 atkBonus）
 *   12/13/18 Lunch Box / Golden Egg / Emergency Fund —— 被吸收时触发（之前错当常驻 maxHpBonus/startGold）
 *   15 VIP Pass        —— 每波首旋 -20%（之前错当 maxInterest）
 *   16 Regular Customer—— 波次胜利后下次商店 reroll 免费（之前错当 startGold）
 * 至此 22 个词条全部精确实现，不再有 approx 近似。
 */
export const OPTION_RULES: Record<string, OptionRule> = {
    '01': { key: 'atkBonus', name: 'Battle Instinct', approx: false },
    '02': { key: 'maxHpBonus', name: 'Survival Instinct', approx: false },
    '03': { key: 'aspdBonus', name: 'Reflex', approx: false },
    '04': { key: '', name: 'Opening Strike', approx: false, condition: 'openingStrike' },
    '05': { key: '', name: 'Finisher', approx: false, condition: 'finisher' },
    '06': { key: '', name: 'Last Stand', approx: false, condition: 'lastStand' },
    '07': { key: 'survivalDuration', name: 'Indomitable', approx: false },
    '08': { key: 'atkBonus', key2: 'damageTakenBonus', name: 'Madness', approx: false, channel: 'battle', label: 'MADNESS' },
    '09': { key: '', name: 'Bloodbath', approx: false, condition: 'bloodbath' },
    '10': { key: '', name: 'Essence Haste', approx: false, condition: 'essenceHaste' },
    '11': { key: '', name: 'Blood Feud', approx: false, condition: 'bloodFeud' },
    '12': { key: '', name: 'Lunch Box', approx: false, channel: 'absorb', absorbKind: 'lv', label: 'LUNCH BOX', unit: 'lv' },
    '13': { key: '', name: 'Golden Egg', approx: false, channel: 'absorb', absorbKind: 'jungsu', label: 'GOLDEN EGG', unit: 'essence' },
    '14': { key: 'maxUnit', name: 'Leadership', approx: false },
    '15': { key: 'firstSpinDiscount', name: 'VIP Pass', approx: false, channel: 'spin', label: 'VIP PASS', unit: 'pct' },
    '16': { key: 'rerollFree', name: 'Regular Customer', approx: false, channel: 'flag', label: 'REGULAR CUSTOMER', unit: 'flag' },
    '17': { key: 'allyAspdMul', name: 'Adaptation', approx: false },
    '18': { key: '', name: 'Emergency Fund', approx: false, channel: 'absorb', absorbKind: 'coins', label: 'EMERGENCY FUND', unit: 'gold' },
    '19': { key: '', name: 'Damage Recovery', approx: false, condition: 'damageRecovery' },
    '20': { key: '', name: 'Day of Reckoning', approx: false, condition: 'judgementDay' },
    '21': { key: '', name: 'Boss Slayer', approx: false, condition: 'bossSlayer' },
    '22': { key: '', name: 'Accumulated Wealth', approx: false, condition: 'accumulatedWealth' },
};

export interface OptionOffer {
    index: number;
    id: string;
    name: string;
    desc: string;
    rarity: string;
    /** 主聚合键（吸收类/条件类为空串） */
    effectKey: string;
    /** 副聚合键（仅 08 的 damageTakenBonus） */
    effectKey2: string;
    value: number;
    /** 副数值（仅 08 的 dmgTaken） */
    value2: number;
    /** 效果落点通道 */
    channel: OptionChannel;
    /** 吸收种类（仅吸收类词条） */
    absorbKind: AbsorbKind | '';
    approx: boolean;
    condition?: ConditionId;
    raw: RolledOption;
}

/** 需要按「数值」而非百分比显示的效果键 / 条件 */
const SCALAR_KEYS: string[] = ['startGold', 'maxUnit', 'baseHP', 'survivalDuration', 'maxInterest'];

function formatValue(rule: OptionRule, value: number): string {
    if (rule.condition === 'damageRecovery') return '+' + Math.round(value) + ' BASE HP';
    if (rule.condition === 'accumulatedWealth') return '+' + Math.round(value) + ' GOLD';
    if (SCALAR_KEYS.indexOf(rule.key) >= 0) {
        return '+' + (Math.round(value * 100) / 100);
    }
    const pct = '+' + (Math.round(value * 1000) / 10) + '%';
    return rule.condition === 'essenceHaste' ? pct + ' / ESSENCE' : pct;
}

/**
 * 构建词条展示文案：精确区分吸收 / 折扣 / 免费 reroll / 双字段(Madness) 等。
 * 全部为 ASCII（像素字体只支持拉丁）。
 */
function optionDesc(rule: OptionRule, value: number, value2: number): string {
    const prefix = rule.approx ? '~ ' : '';
    if (rule.condition) {
        return prefix + CONDITION_LABELS[rule.condition] + '  ' + formatValue(rule, value);
    }
    const head = rule.label || rule.key || 'OPTION';
    const unit = rule.unit || 'pct';
    let v: string;
    if (unit === 'flag') {
        v = 'WIN -> FREE REROLL';
    } else if (unit === 'lv') {
        v = '+' + value + ' LV';
    } else if (unit === 'essence') {
        v = '+' + value + ' ESSENCE';
    } else if (unit === 'gold') {
        v = '+' + value + ' GOLD';
    } else if (unit === 'flat') {
        v = '+' + (Math.round(value * 100) / 100);
    } else {
        const p = Math.round(value * 1000) / 10;
        v = (p >= 0 ? '+' : '') + p + '%';
    }
    let s = prefix + head + '  ' + v;
    if (value2 !== undefined && value2 !== 0) {
        const p2 = Math.round(value2 * 1000) / 10;
        s += '  / DMG TAKEN ' + (p2 >= 0 ? '+' : '') + p2 + '%';
    }
    return s;
}

/** "+6%" -> 0.06；"1~5" -> 1；"0.4" -> 0.4。取第一个数字，带 % 则除以 100。 */
export function parseVariant(raw: string): number {
    const s = String(raw || '');
    const m = /(-?\d+(?:\.\d+)?)/.exec(s);
    if (!m) return 0;
    const n = Number(m[1]);
    if (!isFinite(n)) return 0;
    return s.indexOf('%') >= 0 ? n / 100 : n;
}

export class RandomOptionSystem {
    offers: OptionOffer[] = [];
    selected: OptionOffer[] = [];

    /** 抽三个词条；rng 为 () => number，不传时用固定值保证可复现 */
    open(rng?: () => number): OptionOffer[] {
        const r: () => number = typeof rng === 'function' ? rng : () => 0.5;
        let rolled: RolledOption[] = [];
        try {
            // rollList 内部每次独立抽取，可能返回重复词条；三选一必须先去重
            const raw = rollList(3, r) || [];
            for (let i = 0; i < raw.length; i++) {
                let dup = false;
                for (let j = 0; j < rolled.length; j++) {
                    if (rolled[j].id === raw[i].id) dup = true;
                }
                if (!dup) rolled.push(raw[i]);
            }
        } catch (e) { rolled = []; }

        // 去重后不足 3 个（或池子被过滤空）时，用数据表顺序补足，保证 UI 永远有三张卡
        let k = 0;
        while (rolled.length < 3 && k < RANDOM_OPTIONS.length) {
            const def = RANDOM_OPTIONS[k++];
            if (!def) continue;
            let dup = false;
            for (let i = 0; i < rolled.length; i++) {
                if (rolled[i].id === def.id) dup = true;
            }
            if (dup) continue;
            const v = (def.variants && def.variants.length > 0)
                ? def.variants[0] : { value: '0', dmgTaken: undefined };
            rolled.push({
                id: def.id, name: def.name, rarity: def.rarity,
                effect: def.effect, source: def.source, icon: def.icon,
                variant: { value: v.value, dmgTaken: v.dmgTaken },
            });
        }

        this.offers = [];
        for (let i = 0; i < rolled.length; i++) {
            const ro = rolled[i];
            const rule: OptionRule = OPTION_RULES[ro.id] || { key: 'bonusDamage', name: 'Unknown', approx: false, channel: 'battle' };
            const value = parseVariant(ro.variant && ro.variant.value);
            const value2 = (ro.variant && ro.variant.dmgTaken) ? parseVariant(ro.variant.dmgTaken) : 0;
            this.offers.push({
                index: i, id: ro.id, name: rule.name,
                desc: optionDesc(rule, value, value2),
                rarity: ro.rarity,
                effectKey: rule.key, effectKey2: rule.key2 || '',
                value: value, value2: value2,
                channel: rule.channel || 'battle', absorbKind: rule.absorbKind || '',
                condition: rule.condition, approx: rule.approx, raw: ro,
            });
        }
        eventBus.emit('optionOpened' as any, this.offers);
        eventBus.emit('optionOfferChanged' as any, this.offers);
        return this.offers;
    }

    /** 选择一个词条：按通道把效果累加进对应系统，移除报价并重排 index */
    select(index: number): { ok: boolean; reason?: string; offer?: OptionOffer } {
        const i = Math.floor(Number(index));
        if (!(i >= 0 && i < this.offers.length)) return { ok: false, reason: 'invalidIndex' };
        const offer = this.offers[i];
        // 条件类走 ConditionSystem（战斗内逐次命中判定 / 波次结算）；
        // 吸收类走 AbsorbSystem（被吸收时触发）；
        // 其余（battle / spin / flag）落进 EffectSystem.options（compute 按 key 区分语义）。
        if (offer.condition) {
            conditionSystem.add(offer.condition, offer.value);
        } else if (offer.channel === 'absorb') {
            absorbSystem.add(offer.absorbKind as AbsorbKind, offer.value);
        } else {
            const cur = Number(effectSystem.options[offer.effectKey]) || 0;
            effectSystem.addOption(offer.effectKey, cur + offer.value);
            if (offer.effectKey2) {
                const cur2 = Number(effectSystem.options[offer.effectKey2]) || 0;
                effectSystem.addOption(offer.effectKey2, cur2 + offer.value2);
            }
        }
        this.selected.push(offer);
        this.offers.splice(i, 1);
        this.reindex();
        eventBus.emit('optionSelected' as any, offer);
        eventBus.emit('optionOfferChanged' as any, this.offers);
        return { ok: true, offer: offer };
    }

    close(): void {
        eventBus.emit('optionClosed' as any, undefined);
    }

    reset(): void {
        this.offers = [];
        this.selected = [];
    }

    private reindex(): void {
        for (let i = 0; i < this.offers.length; i++) this.offers[i].index = i;
    }
}

export const randomOptionSystem = new RandomOptionSystem();
