/**
 * 语言运行时（单例无状态，直接读 menuSystem.language）。
 *
 * - t(keyOrEnglish)：语义键或英文原文 → 当前语言文案；查不到时原样返回。
 * - tf(...)：在 t 的基础上替换 {0} {1} ... 占位符。
 * - unitName / classDisplayName / itemName / itemEffect / stoneName / stoneDesc / enemyName / imprintName：
 *   数据层（UnitData / ItemData / StoneData）的多语言出口。
 *
 * 纯函数 + 读 MenuSystem，不 import 'cc'，可在 Node 下直接跑。
 */

import { menuSystem } from '../Game/Systems/MenuSystem';
import { IMPRINT_SHORT, IMPRINT_DESC } from './Config/ImprintTextData';
import {
    TEXT, UPGRADE_TEXT, ITEM_NAME, ITEM_EFFECT, STONE_NAME, STONE_DESC, ENEMY_NAME, IMPRINT_NAME,
    CORE_TEXT, CORE_DESC, CORE_TRIGGER,
    UNIT_KO_EN, ASSET_EN, UNIT_WORDS_JA, UNIT_WORDS_ZH, Lang, Loc,
} from './Config/LanguageData';

export type { Lang };

export function currentLang(): Lang {
    const l = String(menuSystem.language || 'en');
    if (l === 'ko' || l === 'ja' || l === 'zh') return l;
    return 'en';
}

function pick(loc: Loc | undefined, fallback: string): string {
    if (!loc) return fallback;
    const lang = currentLang();
    const s = (loc as any)[lang];
    return (typeof s === 'string' && s.length > 0) ? s : (loc.en || fallback);
}

/** 英文原文 → 语义键（供场景静态文本 / toast 反查） */
const TEXT_INDEX: Record<string, string> = (() => {
    const out: Record<string, string> = {};
    const add = (table: Record<string, Loc>): void => {
        for (const k in table) {
            const en = table[k].en;
            if (en && !(en in out)) out[en] = k;
        }
    };
    add(TEXT);
    add(UPGRADE_TEXT);
    add(ITEM_NAME);
    add(STONE_NAME);
    add(ENEMY_NAME);
    add(IMPRINT_NAME);
    return out;
})();

export function hasKey(key: string): boolean {
    return !!TEXT[key] || !!UPGRADE_TEXT[key];
}

/** 语义键或英文原文 → 当前语言 */
export function t(keyOrEnglish: string): string {
    if (!keyOrEnglish) return '';
    const direct = TEXT[keyOrEnglish] || UPGRADE_TEXT[keyOrEnglish];
    if (direct) return pick(direct, keyOrEnglish);
    const key = TEXT_INDEX[keyOrEnglish];
    if (key) return pick(TEXT[key] || UPGRADE_TEXT[key], keyOrEnglish);
    return keyOrEnglish;
}

/** 带占位符：tf('ui_absorb_lv', 2) → "ABSORB  LV +2" */
export function tf(keyOrEnglish: string, ...args: Array<string | number>): string {
    let s = t(keyOrEnglish);
    for (let i = 0; i < args.length; i++) {
        const re = new RegExp('\\{' + i + '\\}', 'g');
        s = s.replace(re, String(args[i]));
    }
    return s;
}

/** 去掉 "한글 (English)" 里的括号部分 */
function stripParen(s: string): string {
    return String(s || '').replace(/\s*\([^()]*\)\s*$/, '').trim();
}

function hasHangul(s: string): boolean {
    for (let i = 0; i < s.length; i++) {
        const c = s.charCodeAt(i);
        if (c >= 0xAC00 && c <= 0xD7A3) return true;
    }
    return false;
}

function koFromEn(en: string): string {
    for (const k in UNIT_KO_EN) {
        if (UNIT_KO_EN[k] === en) return k;
    }
    return en;
}

/** 英文职业名 → 日 / 中（词素组合；未知词素保留原文） */
function composeUnitEn(en: string, lang: Lang): string {
    const words = String(en || '').split(/\s+/);
    const map = lang === 'zh' ? UNIT_WORDS_ZH : UNIT_WORDS_JA;
    let out = '';
    for (let i = 0; i < words.length; i++) {
        const w = words[i];
        if (!w) continue;
        const hit = map[w] || map[w.replace(/[^A-Za-z]/g, '')];
        if (hit) {
            out += hit;
        } else {
            if (out.length > 0 && lang === 'ja') out += ' ';
            out += w;
        }
    }
    return out || en;
}

/**
 * 单位 / 职业显示名。
 * @param nameKoOrEn 原版韩文职业名（PromotionOption.name）
 * @param asset      原版立绘 id（PromotionOption.asset），韩文名缺失时兜底
 */
export function classDisplayName(nameKoOrEn: string, asset?: string): string {
    const lang = currentLang();
    const raw = stripParen(String(nameKoOrEn || ''));
    if (lang === 'ko') {
        if (hasHangul(raw)) return raw;
        const en0 = UNIT_KO_EN[raw] || ASSET_EN[raw] || ASSET_EN[String(asset || '')] || raw;
        return koFromEn(en0);
    }
    let en = UNIT_KO_EN[raw] || ASSET_EN[raw] || ASSET_EN[String(asset || '')] || '';
    if (!en) {
        // 英文名直接透传；其它（纯韩文未收录）用 asset 兜底
        en = /[A-Za-z]/.test(raw) ? raw : (ASSET_EN[String(asset || '')] || 'Unit');
    }
    if (lang === 'en') return en;
    return composeUnitEn(en, lang);
}

/** 道具名（def 只需 id，避免 Model 层循环依赖） */
export function itemDisplayName(id: string, fallback?: string): string {
    const loc = ITEM_NAME[id];
    if (loc) return pick(loc, fallback || loc.en);
    return fallback || id;
}

/** 道具效果（多语言）：id + level → 文案；未知 id 回退英文 */
export function itemEffectText(id: string, level: number, maxLevel: number): string {
    const lang = currentLang();
    const lv = Math.max(1, Math.min(Math.floor(Number(level) || 1), maxLevel || 3));
    const table = ITEM_EFFECT[id];
    if (!table || lang === 'en') return '';
    const arr = table[lang as 'ko' | 'ja' | 'zh'];
    if (!arr || arr.length === 0) return '';
    const tpl = arr[Math.min(arr.length, lv) - 1] || arr[0];
    const args = itemEffectArgs(id, lv);
    return tf(tpl, args[0], args[1], args[2]);
}

/** 与 ItemData.EFFECT_EN 同口径的数值参数（{0}=主数值 {1}=等级 {2}=附加说明） */
function itemEffectArgs(id: string, lv: number): string[] {
    const at = (arr: number[]): number => arr[lv - 1] || arr[arr.length - 1];
    const extra = (zhText: string): string => zhText;
    switch (id) {
        case '01': return [String(at([5, 8, 12])), String(lv), ''];
        case '02': return [String(at([5, 8, 12])), String(lv), ''];
        case '03': return [String(at([10, 16, 22])), String(lv), ''];
        case '04': return [String(at([10, 15, 20])), String(lv), ''];
        case '05': return [String(at([8, 12, 16])), String(lv), ''];
        case '06': return [String(at([7, 10, 13])), String(lv), ''];
        case '07': return [String(at([8, 12, 16])), String(lv), ''];
        case '08': return [String(at([5, 7, 9])), String(lv), ''];
        case '12': return [String(at([1, 2, 3])), String(lv), ''];
        case '14': return [String(at([1.5, 2.0, 2.5])), String(lv), ''];
        case '15': return [String(at([10, 15, 20])), String(lv), ''];
        case '16': return [String(at([12, 18, 24])), String(lv), String(at([6, 9, 12]))];
        case '31': return [String(at([6, 12, 18])), String(lv),
            lv >= 3 ? extra(currentLang() === 'zh' ? ' 首次交战后 3 秒内受到伤害 -5%。'
                : currentLang() === 'ja' ? ' 最初の交戦後3秒間受けるダメージ -5%。'
                    : ' 첫 교전 후 3초간 받는 피해 -5%.') : ''];
        case '32': return [String(at([5, 10, 15])), String(lv),
            lv >= 3 ? extra(currentLang() === 'zh' ? ' 前 3 次普通攻击额外获得 10% 攻速。'
                : currentLang() === 'ja' ? ' 最初の3回の通常攻撃に追加で攻速+10%。'
                    : ' 처음 3회 기본 공격에 공속 +10% 추가.') : ''];
        case '33': return [String(at([6, 12, 18])), String(lv),
            lv >= 3 ? extra(currentLang() === 'zh' ? ' 首次攻击使敌人移速 -20%，持续 1.5 秒。'
                : currentLang() === 'ja' ? ' 最初の攻撃で移動速度 -20%、1.5秒間。'
                    : ' 첫 공격이 이동속도 -20%, 1.5초.') : ''];
        case '34': return [String(at([5, 10, 15])), String(lv), String(at([4, 8, 12]))];
        case '35': return [String(at([4, 8, 12])), String(lv),
            lv >= 3 ? extra(currentLang() === 'zh' ? ' 首次攻击伤害 +10%。'
                : currentLang() === 'ja' ? ' 最初の攻撃ダメージ +10%。'
                    : ' 첫 공격 피해 +10%.') : ''];
        case '36': return [String(at([6, 12, 18])), String(lv),
            lv >= 3 ? extra(currentLang() === 'zh' ? ' 对同一目标的每第 3 次连续普攻额外造成 40% 攻击力伤害。'
                : currentLang() === 'ja' ? ' 同一対象への3回連続通常攻撃毎に攻撃力40%の追加ダメージ。'
                    : ' 같은 대상에 3번째 연속 기본 공격마다 공격력 40% 추가 피해.') : ''];
        case '37': return [String(at([10, 18])), String(lv), ''];
        case '38': return [String(at([45, 75])), String(lv), ''];
        default: return [String(lv), String(lv), ''];
    }
}

/** 命运石名 / 描述 */
export function stoneDisplayName(key: string, fallback?: string): string {
    return pick(STONE_NAME[key], fallback || key);
}

export function stoneDisplayDesc(key: string, fallback?: string): string {
    return pick(STONE_DESC[key], fallback || '');
}

/** 敌人名 */
export function enemyDisplayName(kind: string, fallback?: string): string {
    return pick(ENEMY_NAME[kind], fallback || kind);
}

/** 印记名（id 优先，其次英文名兜底） */
export function imprintDisplayName(id: string, fallback?: string): string {
    const loc = IMPRINT_NAME[id];
    if (loc) return pick(loc, fallback || loc.en);
    return fallback ? t(fallback) : id;
}

/** 印记简述（原版 lang.getImprintShortDesc，键 = id） */
export function imprintShortDesc(id: string, fallback = ''): string {
    const loc = IMPRINT_SHORT[id];
    if (loc) return pick(loc, fallback || loc.en);
    return fallback || '';
}

/** 印记逐级描述（原版 lang.getImprintDesc，键 = <id>_<level>，缺级回退 1 级） */
export function imprintDesc(id: string, level: number, fallback = ''): string {
    const lv = Math.max(1, Math.floor(Number(level) || 1));
    const loc = IMPRINT_DESC[id + '_' + lv] || IMPRINT_DESC[id + '_1'];
    if (loc) return pick(loc, fallback || loc.en);
    return fallback || '';
}

/** 是否为当前语言可渲染的字符（中文/日文/韩文均用系统字体） */
export function isPrintable(s: string): boolean {
    for (let i = 0; i < s.length; i++) {
        const c = s.charCodeAt(i);
        if (c === 9 || c === 10 || c === 13) continue;
        if (c < 32) return false;
    }
    return true;
}

/** 核心（遗物）名 / 描述 / 触发频率 */
export function coreDisplayName(key: string, fallback: string): string {
    return pick(CORE_TEXT[key], fallback);
}

export function coreDisplayDesc(key: string, fallback: string): string {
    return pick(CORE_DESC[key], fallback);
}

export function coreDisplayTrigger(key: string, fallback: string): string {
    return pick(CORE_TRIGGER[key], fallback);
}
