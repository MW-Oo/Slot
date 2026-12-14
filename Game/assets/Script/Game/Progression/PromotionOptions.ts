/**
 * 晋升选项生成 —— 忠实移植自 SlotBound（LÖVE 原型）src/game/promotion.lua（1271 行）。
 *
 * 对应关系（原版行号）：
 *   - L6-36      M.waveMessages
 *   - L40-45     M.getRandomWaveMessage
 *   - L49-88     M.resolveDominantAxis
 *   - L92-129    M.buildKnightOptionsForAxis
 *   - L132-1269  M.getPromotionOptions（W/A/D/S/M/H 六个 sym 的各 rank 分支 + 兜底三选）
 *
 * 纯逻辑：不 import 'cc'。唯一外部依赖是 Model/Config/SkillData 的 getSkillsForUnit。
 * 所有 love.math.random(1, n) 改为可注入 rng（返回 [0, 1) 浮点，默认 Math.random），
 * 内部取整数统一用 floor，且保留原版调用顺序，传入同一 rng 即可复现。
 * 韩文 id / name / asset / skillName / skillDesc 与原文逐字一致，不做简化或臆造。
 */

import { getSkillsForUnit } from '../../Model/Config/SkillData';

/** 可注入随机源：返回 [0, 1) 浮点（对应 love.math.random() 无参形式） */
export type PromotionRng = () => number;

/** 单个晋升选项；asset / skillName / skillDesc / skillIcon 仅在原版提供时存在 */
export interface PromotionOption {
    id: string;
    name: string;
    asset?: string;
    skillName?: string;
    skillDesc?: string;
    skillIcon?: string;
}

/**
 * 晋升吸收者（原版 absorber 表被读取的字段）。
 * 全部可选，缺省语义与 Lua 的 nil 一致。
 */
export interface PromotionAbsorber {
    /** 本体符号：'W' | 'A' | 'D' | 'S' | 'M' | 'H'（其它值走兜底） */
    sym?: string;
    /** 品阶；D 分支要求小写 'advanced'，H 分支用 tostring 比较 */
    grade?: string | number;
    /** 目标星级 */
    rank?: number;
    subclass?: string;
    subclassKey?: string;
    subclassName?: string;
    HP_count?: number;
    ATK_count?: number;
    ASPD_count?: number;
    /** 最近吸收的符号（W/S/A），用于主轴 tie-break */
    lastAbsorbType?: string;
}

const DEFAULT_RNG: PromotionRng = Math.random;

/** 对应 love.math.random(a, b)：返回 [a, b] 的整数，使用 floor 语义 */
function rngInt(rng: PromotionRng, a: number, b: number): number {
    return a + Math.floor(rng() * (b - a + 1));
}

/** promotion.lua L6-36：wave 提示文案表（14 条，顺序与原文一致） */
export const WAVE_MESSAGES: string[] = [
    // 1 문장
    '균형이 흔들린다',
    // 2 문장
    '흐름이 변하고 있다',
    // 3 문장
    '새로운 회로가 열렸다',
    // 4 문장
    '기운이 응축된다',
    // 5 문장
    '형태가 바뀌기 시작한다',
    // 6 문장
    '기운이 응축된다',
    // 7 문장
    '조용한 진동이 퍼진다',
    // 8 문장
    '빛의 결이 달라졌다',
    // 9 문장
    '다른 층위가 감지된다',
    // 10 문장
    '정지된 파동이 깨어난다',
    // 세번째 문장
    '계산되지 않은 변화가 다가온다',
    // 네번째 문장
    '고요 속에 진동이 남는다',
    // 세번째 문장
    '공기가 흔들린다',
    // 네번째 문장
    '새로운 패턴이 떠오른다',
];

/**
 * promotion.lua L40-45：按 waveId 取随机提示（waveId 当前未参与随机，仅幂等占位）。
 * 表为空时返回 null（Lua nil）。
 */
export function getRandomWaveMessage(
    waveId: number,
    rng: PromotionRng = DEFAULT_RNG
): string | null {
    const t = WAVE_MESSAGES || [];
    if (!t || t.length === 0) return null;
    const idx = rngInt(rng, 1, t.length);
    return t[idx - 1];
}

export type DominantAxis = 'hp' | 'atk' | 'aspd';

/**
 * promotion.lua L49-88：由加权吸收次数解析主导升级轴。
 * 阈值 TH = 2.0；候选构造 → 去重 → 最近吸收类型 → 本体 sym → 随机。
 */
export function resolveDominantAxis(
    u: PromotionAbsorber | null | undefined,
    rng: PromotionRng = DEFAULT_RNG
): DominantAxis {
    if (!u) return 'hp';
    const hp = u.HP_count ?? 0;
    const atk = u.ATK_count ?? 0;
    const aspd = u.ASPD_count ?? 0;
    // 明确偏好的最低阈值
    const TH = 2.0;
    let candidates: DominantAxis[] = [];
    if (hp >= TH || (hp >= atk && hp >= aspd)) candidates.push('hp');
    if (atk >= TH || (atk >= hp && atk >= aspd)) candidates.push('atk');
    if (aspd >= TH || (aspd >= hp && aspd >= atk)) candidates.push('aspd');
    // 去重（保持首次出现顺序）
    {
        const seen: Record<string, boolean> = {};
        const uniq: DominantAxis[] = [];
        for (const k of candidates) {
            if (!seen[k]) {
                seen[k] = true;
                uniq.push(k);
            }
        }
        candidates = uniq;
    }
    if (candidates.length === 1) return candidates[0];
    // tie-break 1：最近一次吸收类型
    const axisOfSym = (sym?: string): DominantAxis | null => {
        if (sym === 'W') return 'hp';
        if (sym === 'S') return 'atk';
        if (sym === 'A') return 'aspd';
        return null;
    };
    const lastAxis = axisOfSym(u.lastAbsorbType);
    if (lastAxis) {
        for (const ax of candidates) if (ax === lastAxis) return ax;
    }
    // tie-break 2：本体来源（单位基础 sym）
    const originAxis = axisOfSym(u.sym);
    if (originAxis) {
        for (const ax of candidates) if (ax === originAxis) return ax;
    }
    // 最终：随机
    const idx = rngInt(rng, 1, candidates.length);
    return candidates[idx - 1];
}

/**
 * promotion.lua L92-129：按轴构造 Warrior 的 3 张候选。
 * slot1 固定代表；slot2 在另外两个中随机；slot3 在全局 9 池中排除前两张后随机。
 */
export function buildKnightOptionsForAxis(
    axis: string,
    rng: PromotionRng = DEFAULT_RNG
): PromotionOption[] {
    const axisRep: Record<string, PromotionOption> = {
        hp: { id: 'MiniSwordMan03', name: '기사' },
        atk: { id: '공허기사', name: '공허기사' },
        aspd: { id: '엘프기사', name: '엘프기사' },
    };
    const axisOthers: Record<string, PromotionOption[]> = {
        hp: [
            { id: '암기사', name: '암기사' },
            { id: '성기사', name: '성기사' },
        ],
        atk: [
            { id: '화염기사', name: '화염기사' },
            { id: '사신기사', name: '사신기사' },
        ],
        aspd: [
            { id: '해골 투사', name: '해골 투사' },
            { id: '야수기사', name: '야수기사' },
        ],
    };
    const allPool: PromotionOption[] = [
        { id: 'MiniSwordMan03', name: '기사' },
        { id: '암기사', name: '암기사' },
        { id: '성기사', name: '성기사' },
        { id: '공허기사', name: '공허기사' },
        { id: '화염기사', name: '화염기사' },
        { id: '사신기사', name: '사신기사' },
        { id: '엘프기사', name: '엘프기사' },
        { id: '해골 투사', name: '해골 투사' },
        { id: '야수기사', name: '야수기사' },
    ];
    const hasOwn = (t: Record<string, unknown>, k: string): boolean =>
        Object.prototype.hasOwnProperty.call(t, k);
    const rep = hasOwn(axisRep, axis) ? axisRep[axis] : axisRep.hp;
    const others = hasOwn(axisOthers, axis) ? axisOthers[axis] : axisOthers.hp;
    // slot1：固定代表（01）
    const slot1 = rep;
    // slot2：另外两个中随机（02/03）
    const i2 = rngInt(rng, 1, others.length);
    const slot2 = others[i2 - 1];
    // slot3：全局 9 池随机，排除前两张
    const pool: PromotionOption[] = [];
    const notChosen = (c: PromotionOption): boolean =>
        c.id !== slot1.id && c.id !== slot2.id;
    for (const c of allPool) if (notChosen(c)) pool.push(c);
    const slot3 = pool[rngInt(rng, 1, pool.length) - 1];
    return [slot1, slot2, slot3];
}

/**
 * promotion.lua L132-1269：按 absorber.sym / targetRank 派发 3 张晋升候选。
 * absorber 为空返回 null（Lua nil）。
 */
export function getPromotionOptions(
    absorber: PromotionAbsorber | null | undefined,
    targetRank: number,
    rng: PromotionRng = DEFAULT_RNG
): PromotionOption[] | null {
    if (!absorber) return null;

    // L134-150：技能图标回填（仅当选项尚无有效 skillIcon）
    const applySkillIcon = (option: PromotionOption | null): PromotionOption | null => {
        if (!option) return option;
        if (option.skillIcon && option.skillIcon !== '') return option;

        const skills = getSkillsForUnit({
            subclass: option.id,
            subclassKey: option.asset || option.id,
            subclassName: option.name,
            id: option.id,
            name: option.name,
        });

        if (skills && skills[0] && skills[0].icon && skills[0].icon !== '') {
            option.skillIcon = skills[0].icon;
        }
        return option;
    };

    // L152-157：统一回填
    const finalizeOptions = (opts: PromotionOption[]): PromotionOption[] => {
        for (const o of opts) {
            applySkillIcon(o);
        }
        return opts;
    };

    if (absorber.sym === 'W') {
        // L159-186：Warrior rank 5：4성(크루세이더/플레어/팔라딘/레버넌트) -> 5성 클래스 선택
        if (targetRank === 5) {
            const isCrusader =
                absorber.subclass === '크루세이더' ||
                absorber.subclassName === '크루세이더' ||
                absorber.subclassKey === '크루세이더';
            const isFlare =
                absorber.subclass === '플레어' ||
                absorber.subclassName === '플레어' ||
                absorber.subclassKey === '플레어';
            const isPaladin =
                absorber.subclass === '팔라딘' ||
                absorber.subclassName === '팔라딘' ||
                absorber.subclassKey === '팔라딘';
            const isRevenant =
                absorber.subclass === '레버넌트' ||
                absorber.subclassName === '레버넌트' ||
                absorber.subclassKey === '레버넌트';
            const isBagg =
                absorber.subclass === '드루이드' ||
                absorber.subclassName === '드루이드' ||
                absorber.subclassKey === '드루이드';
            const isScout =
                absorber.subclass === '스카우트' ||
                absorber.subclassName === '스카우트' ||
                absorber.subclassKey === '스카우트';
            const isDarkSwordsman =
                absorber.subclass === '암검사' ||
                absorber.subclassName === '암검사' ||
                absorber.subclassKey === '암검사';
            const isMagicSwordsman =
                absorber.subclass === '마검사' ||
                absorber.subclassName === '마검사' ||
                absorber.subclassKey === '마검사';
            if (isCrusader || isFlare || isPaladin || isRevenant) {
                return finalizeOptions([
                    {
                        id: '베일',
                        name: '베일',
                        asset: '베일',
                    },
                ]);
            } else if (isBagg || isScout || isDarkSwordsman || isMagicSwordsman) {
                return finalizeOptions([
                    {
                        id: '마그누스',
                        name: '마그누스',
                        asset: '마그누스',
                    },
                ]);
            }
        }
        // L188-259：Warrior rank 4：기사 -> 크루세이더 / 플레어, 성기사 -> 팔라딘 / 레버넌트
        if (targetRank === 4) {
            const isKnight =
                absorber.subclass === 'MiniSwordMan03' ||
                absorber.subclassName === '기사' ||
                absorber.subclassKey === 'MiniSwordMan03';
            const isHolyKnight =
                absorber.subclass === '성기사' ||
                absorber.subclassName === '성기사' ||
                absorber.subclassKey === '성기사';
            const isElfKnight =
                absorber.subclass === '엘프기사' ||
                absorber.subclassName === '엘프기사' ||
                absorber.subclassKey === '엘프기사';
            const isSkullKnight =
                absorber.subclass === '해골 투사' ||
                absorber.subclassName === '해골 투사' ||
                absorber.subclassKey === '해골 투사' ||
                absorber.subclass === '해골기사' ||
                absorber.subclassName === '해골기사' ||
                absorber.subclassKey === '해골기사';
            if (isKnight) {
                return finalizeOptions([
                    {
                        id: '크루세이더',
                        name: '크루세이더',
                        asset: '크루세이더',
                    },
                    {
                        id: '플레어',
                        name: '플레어',
                        asset: '플레어',
                    },
                ]);
            } else if (isHolyKnight) {
                return finalizeOptions([
                    {
                        id: '팔라딘',
                        name: '팔라딘',
                        asset: '팔라딘',
                        skillName: '천상의 보호',
                        skillDesc: '3초마다 모든 아군에게 2초간 받는 피해 20% 감소 보호막 부여',
                    },
                    {
                        id: '레버넌트',
                        name: '레버넌트',
                        asset: '레버넌트',
                        skillName: '심연의 복수',
                        skillDesc: '공격 시 20% 확률로 준 피해의 50%만큼 광역 피해',
                    },
                ]);
            } else if (isElfKnight) {
                return finalizeOptions([
                    {
                        id: '드루이드',
                        name: '드루이드',
                        asset: '드루이드',
                        skillName: '바람의 상처',
                        skillDesc: '공격 시 25% 확률로 대상을 관통하는 검기 발사',
                    },
                    {
                        id: '스카우트',
                        name: '스카우트',
                        asset: '스카우트',
                        skillName: '신속한 정찰',
                        skillDesc: '공격 시마다 3초간 자신의 공격 속도 5% 증가 (최대 5중첩)',
                    },
                ]);
            } else if (isSkullKnight) {
                return finalizeOptions([
                    {
                        id: '마검사',
                        name: '마검사',
                        asset: '마검사',
                        skillName: '공포의 시선',
                        skillDesc: '3초마다 주변 적들에게 ATK 60% 피해를 입히고 1초간 둔화시킵니다',
                    },
                    {
                        id: '암검사',
                        name: '암검사',
                        asset: '암검사',
                        skillName: '어둠의 침묵',
                        skillDesc: '공격 시 15% 확률로 대상을 1.5초간 침묵 상태로 만듭니다',
                    },
                ]);
            }
        }
        // L260-282：Warrior rank 2
        if (targetRank === 2) {
            const isCrusader =
                absorber.subclass === '크루세이더' ||
                absorber.subclassName === '크루세이더' ||
                absorber.subclassKey === '크루세이더';
            const isMaceSoldier =
                absorber.subclass === '철퇴병' ||
                absorber.subclassName === '철퇴병' ||
                absorber.subclassKey === '철퇴병';
            const isFighter =
                absorber.subclass === '투사' ||
                absorber.subclassName === '투사' ||
                absorber.subclassKey === '투사';
            const isSkullFighter =
                absorber.subclass === '해골 투사' ||
                absorber.subclassName === '해골 투사' ||
                absorber.subclassKey === '해골 투사' ||
                absorber.subclass === '해골기사' ||
                absorber.subclassName === '해골기사' ||
                absorber.subclassKey === '해골기사';
            return finalizeOptions([
                {
                    id: isCrusader
                        ? '스펙터'
                        : isMaceSoldier
                          ? '엘프병사'
                          : isFighter
                            ? '성기사'
                            : isSkullFighter
                              ? '마검사'
                              : 'MiniSwordMan02',
                    name: isCrusader
                        ? '스펙터'
                        : isMaceSoldier
                          ? '엘프병사'
                          : isFighter
                            ? '성기사'
                            : isSkullFighter
                              ? '마검사'
                              : '병사',
                    asset: isCrusader
                        ? '스펙터'
                        : isMaceSoldier
                          ? '엘프병사'
                          : isFighter
                            ? '성기사'
                            : isSkullFighter
                              ? '마검사'
                              : 'MiniSwordMan02',
                    skillName: '승급 특성',
                    skillDesc: isCrusader
                        ? '프리즘 전사 상위 승급'
                        : isMaceSoldier
                          ? '민첩 특화 승급'
                          : isFighter
                            ? '성역 수호 특화 승급'
                            : isSkullFighter
                              ? '공포 시선 특화 승급'
                              : '기본 전사 상위 승급',
                },
                {
                    id: isCrusader
                        ? '스카우트'
                        : isMaceSoldier
                          ? '사수 병사'
                          : isFighter
                            ? '염투사'
                            : isSkullFighter
                              ? '암검사'
                              : '해적',
                    name: isCrusader
                        ? '스카우트'
                        : isMaceSoldier
                          ? '사수 병사'
                          : isFighter
                            ? '염투사'
                            : isSkullFighter
                              ? '암검사'
                              : '해적',
                    asset: isCrusader
                        ? '스카우트'
                        : isMaceSoldier
                          ? '사수 병사'
                          : isFighter
                            ? '염투사'
                            : isSkullFighter
                              ? '암검사'
                              : '해적',
                    skillName: isCrusader
                        ? '승급 특성'
                        : isMaceSoldier
                          ? '승급 특성'
                          : isFighter
                            ? '승급 특성'
                            : isSkullFighter
                              ? '승급 특성'
                              : '칼날 파동',
                    skillDesc: isCrusader
                        ? '정찰 특화 승급'
                        : isMaceSoldier
                          ? '자연 특화 승급'
                          : isFighter
                            ? '화염 수호 특화 승급'
                            : isSkullFighter
                              ? '침묵 오라 특화 승급'
                              : '4초마다 공격력 100%를 최대 2명에게 파동 타격',
                },
            ]);
        }
        // L284-294：Soldier -> rank 3：only 기사
        if (
            absorber.subclass === 'MiniSwordMan02' ||
            absorber.subclassName === '병사' ||
            absorber.subclassKey === 'MiniSwordMan02'
        ) {
            return finalizeOptions([
                {
                    id: 'MiniSwordMan03',
                    name: '기사',
                    asset: 'MiniSwordMan03',
                    skillName: '반격 태세',
                    skillDesc: '4초마다 1.5초간 모든 피해를 막고 공격한 적에게 피해 반사',
                },
            ]);
        }
        // L296-306：해적 -> rank 3：only 해적왕
        if (
            absorber.subclass === '해적' ||
            absorber.subclassName === '해적' ||
            absorber.subclassKey === '해적'
        ) {
            return finalizeOptions([
                {
                    id: '해적왕',
                    name: '해적왕',
                    asset: '해적왕',
                    skillName: '폭풍의 칼날',
                    skillDesc: '전방으로 ATK 130% 폭풍의 칼날을 날려 최대 3명 피해',
                },
            ]);
        }
        // L308-318：엘프병사 -> rank 3：only 엘프기사
        if (
            absorber.subclass === '엘프병사' ||
            absorber.subclassName === '엘프병사' ||
            absorber.subclassKey === '엘프병사'
        ) {
            return finalizeOptions([
                {
                    id: '엘프기사',
                    name: '엘프기사',
                    asset: '엘프기사',
                    skillName: '질풍 연격',
                    skillDesc: '1.5초마다 ATK 110% 연속 베기',
                },
            ]);
        }
        // L320-330：사수 병사 -> rank 3：only 바그
        if (
            absorber.subclass === '사수 병사' ||
            absorber.subclassName === '사수 병사' ||
            absorber.subclassKey === '사수 병사'
        ) {
            return finalizeOptions([
                {
                    id: '바그',
                    name: '바그',
                    asset: '바그',
                    skillName: '자연의 맹세',
                    skillDesc: '자연의 힘으로 각성한 상위 승급',
                },
            ]);
        }
        // L332-342：성기사 -> rank 3：only 오딘
        if (
            absorber.subclass === '성기사' ||
            absorber.subclassName === '성기사' ||
            absorber.subclassKey === '성기사'
        ) {
            return finalizeOptions([
                {
                    id: '오딘',
                    name: '오딘',
                    asset: '오딘',
                    skillName: '신성 강림',
                    skillDesc: '신격에 각성한 단일 상위 승급',
                },
            ]);
        }
        // L344-354：염투사 -> rank 3：only 플레어
        if (
            absorber.subclass === '염투사' ||
            absorber.subclassName === '염투사' ||
            absorber.subclassKey === '염투사'
        ) {
            return finalizeOptions([
                {
                    id: '플레어',
                    name: '플레어',
                    asset: '플레어',
                    skillName: '화염 각성',
                    skillDesc: '화염의 힘으로 각성한 단일 상위 승급',
                },
            ]);
        }
        // L356-366：마검사 -> rank 3：only 게이즈
        if (
            absorber.subclass === '마검사' ||
            absorber.subclassName === '마검사' ||
            absorber.subclassKey === '마검사'
        ) {
            return finalizeOptions([
                {
                    id: '게이즈',
                    name: '게이즈',
                    asset: '게이즈',
                    skillName: '심연의 응시',
                    skillDesc: '심연의 눈을 뜬 단일 상위 승급',
                },
            ]);
        }
        // L368-378：암검사 -> rank 3：only 마그누스
        if (
            absorber.subclass === '암검사' ||
            absorber.subclassName === '암검사' ||
            absorber.subclassKey === '암검사'
        ) {
            return finalizeOptions([
                {
                    id: '마그누스',
                    name: '마그누스',
                    asset: '마그누스',
                    skillName: '심연의 군주',
                    skillDesc: '어둠의 힘을 완성한 단일 상위 승급',
                },
            ]);
        }
        // L380-390：스펙터 -> rank 3：only 베일
        if (
            absorber.subclass === '스펙터' ||
            absorber.subclassName === '스펙터' ||
            absorber.subclassKey === '스펙터'
        ) {
            return finalizeOptions([
                {
                    id: '베일',
                    name: '베일',
                    asset: '베일',
                    skillName: '공허 잠행',
                    skillDesc: '공허에 잠식된 단일 상위 승급',
                },
            ]);
        }
        // L392-402：스카우트 -> rank 3：only 라이스
        if (
            absorber.subclass === '스카우트' ||
            absorber.subclassName === '스카우트' ||
            absorber.subclassKey === '스카우트'
        ) {
            return finalizeOptions([
                {
                    id: '라이스',
                    name: '라이스',
                    asset: '라이스',
                    skillName: '공허 돌진',
                    skillDesc: '공허의 검격으로 각성한 단일 상위 승급',
                },
            ]);
        }
        // L404-418：Default Warrior 3★ options
        const slot1: PromotionOption = {
            id: 'MiniSwordMan03',
            name: '기사',
            asset: 'MiniSwordMan03',
            skillName: '반격 태세',
            skillDesc: '4초마다 1.5초간 모든 피해를 막고 공격한 적에게 피해 반사',
        };
        const others: PromotionOption[] = [
            {
                id: '암기사',
                name: '암기사',
                asset: '암기사',
                skillName: '암영 흡혈',
                skillDesc: '다음 공격 피해의 25% 회복 (재사용 2초)',
            },
            {
                id: '성기사',
                name: '성기사',
                asset: '성기사',
                skillName: '성스러운 회복',
                skillDesc: '1초마다 최저 체력 아군 HP 2% 회복',
            },
        ];
        const i2 = rngInt(rng, 1, others.length);
        const slot2 = others[i2 - 1];
        const slot3 = others[i2 === 1 ? 1 : 0];
        return finalizeOptions([slot1, slot2, slot3]);
    } else if (absorber.sym === 'A') {
        // L420-456：Archer rank 2
        if (targetRank === 2) {
            const isScout =
                absorber.subclass === '정찰병' ||
                absorber.subclassName === '정찰병' ||
                absorber.subclassKey === '정찰병';
            if (isScout) {
                return finalizeOptions([
                    {
                        id: '엘프 궁수',
                        name: '엘프 궁수',
                        asset: '엘프 궁수',
                        skillName: '승급 특성',
                        skillDesc: '자연의 기운을 깃든 정찰병 상위 승급',
                    },
                    {
                        id: '레인저',
                        name: '레인저',
                        asset: '레인저',
                        skillName: '승급 특성',
                        skillDesc: '빠른 연사력을 지닌 정찰병 상위 승급',
                    },
                ]);
            }
            return finalizeOptions([
                {
                    id: 'MiniArcherMan02',
                    name: '석궁수',
                    asset: 'MiniArcherMan02',
                    skillName: '멀티샷',
                    skillDesc: '2개의 화살로 최대 2명에게 각 80% 피해',
                },
                {
                    id: '순찰자',
                    name: '순찰자',
                    asset: '순찰자',
                    skillName: '정밀 사격',
                    skillDesc: '적의 약점을 노려 ATK 180% 피해',
                },
            ]);
        }
        // L457-494：Archer rank 3
        if (targetRank === 3) {
            const isCrossbowman =
                absorber.subclass === 'MiniArcherMan02' ||
                absorber.subclassName === '석궁수' ||
                absorber.subclassKey === 'MiniArcherMan02';
            const isPatroller =
                absorber.subclass === '순찰자' ||
                absorber.subclassName === '순찰자' ||
                absorber.subclassKey === '순찰자';
            const isElfArcher =
                absorber.subclass === '엘프궁수' ||
                absorber.subclassName === '엘프궁수' ||
                absorber.subclassKey === '엘프궁수' ||
                absorber.subclass === '엘프 궁수' ||
                absorber.subclassName === '엘프 궁수' ||
                absorber.subclassKey === '엘프 궁수';
            const isRanger =
                absorber.subclass === '레인저' ||
                absorber.subclassName === '레인저' ||
                absorber.subclassKey === '레인저';
            if (isCrossbowman) {
                return finalizeOptions([
                    {
                        id: 'MiniArcherMan03',
                        name: '장궁병',
                        asset: 'MiniArcherMan03',
                        skillName: '트리플샷',
                        skillDesc: '3개의 화살로 최대 3명에게 각 100% 피해',
                    },
                ]);
            }
            if (isPatroller) {
                return finalizeOptions([
                    {
                        id: '명사수',
                        name: '명사수',
                        asset: '명사수',
                        skillName: '정밀 사격',
                        skillDesc: '적의 약점을 노려 공격력의 180% 피해',
                    },
                ]);
            }
            if (isElfArcher) {
                return finalizeOptions([
                    { id: '하이 엘프', name: '하이 엘프', asset: '하이 엘프' },
                ]);
            }
            if (isRanger) {
                return finalizeOptions([
                    { id: '데드아이', name: '데드아이', asset: '데드아이' },
                ]);
            }
        }
        // L495-517：Archer rank 4
        if (targetRank === 4) {
            const isLongbowman =
                absorber.subclass === 'MiniArcherMan03' ||
                absorber.subclassName === '장궁병' ||
                absorber.subclassKey === 'MiniArcherMan03';
            const isSkilledArcher =
                absorber.subclass === '순찰자' ||
                absorber.subclassName === '순찰자' ||
                absorber.subclassKey === '순찰자';
            const isElfSharpshooter =
                absorber.subclass === '엘프 사수' ||
                absorber.subclassName === '엘프 사수' ||
                absorber.subclassKey === '엘프 사수';
            const isSkullSharpshooter =
                absorber.subclass === '해골 사수' ||
                absorber.subclassName === '해골 사수' ||
                absorber.subclassKey === '해골 사수';
            if (isLongbowman || isSkilledArcher) {
                return finalizeOptions([
                    {
                        id: '로빈 후드',
                        name: '로빈 후드',
                        asset: '로빈 후드',
                    },
                ]);
            } else if (isElfSharpshooter || isSkullSharpshooter) {
                return finalizeOptions([
                    {
                        id: '바이올',
                        name: '바이올',
                        asset: '바이올',
                    },
                ]);
            }
        }
        // L518-539：Archer rank 5
        if (targetRank === 5) {
            const isRobinHood =
                absorber.subclass === '로빈 후드' ||
                absorber.subclassName === '로빈 후드' ||
                absorber.subclassKey === '로빈 후드';
            const isViolet =
                absorber.subclass === '바이올' ||
                absorber.subclassName === '바이올' ||
                absorber.subclassKey === '바이올';
            if (isRobinHood) {
                return finalizeOptions([
                    {
                        id: '그린 섀도우',
                        name: '그린 섀도우',
                        asset: '그린 섀도우',
                    },
                ]);
            }
            if (isViolet) {
                return finalizeOptions([
                    {
                        id: '바이올렛 둠',
                        name: '바이올렛 둠',
                        asset: '바이올렛 둠',
                    },
                ]);
            }
        }
        // L540-547：Archer 3★ options：장궁병 + 명사수
        const buildArcherOptionsForAxis = (_axis: string): PromotionOption[] => {
            const slot1: PromotionOption = {
                id: 'MiniArcherMan03',
                name: '장궁병',
                asset: 'MiniArcherMan03',
            };
            const slot2: PromotionOption = {
                id: '명사수',
                name: '명사수',
                asset: '명사수',
                skillName: '헤드샷',
                skillDesc: '약해진 적을 노려 강한 한 발을 발사',
            };
            return [slot1, slot2];
        };
        const axis = resolveDominantAxis(absorber, rng);
        return finalizeOptions(buildArcherOptionsForAxis(axis));
    } else if (absorber.sym === 'D') {
        // L549-590：D rank 2
        if (targetRank === 2) {
            // D 심볼 고급 1성 드루이드 → 2성：클래스 승급, 1번째 옵션 엔트
            let advGrade: string | number | undefined = absorber.grade;
            if (typeof advGrade === 'string') advGrade = advGrade.toLowerCase();
            const isDruidAdv =
                (absorber.subclass === '드루이드' ||
                    absorber.subclassName === '드루이드' ||
                    absorber.subclassKey === '드루이드') &&
                advGrade === 'advanced';
            if (isDruidAdv) {
                // 선택지 2개：자연(엔트) / 빅터(02AdvancePrinceMan_02)
                return finalizeOptions([
                    {
                        id: '엔트',
                        name: '엔트',
                        asset: '엔트',
                        skillName: '숲의 각성',
                        skillDesc: '고대 수목의 힘으로 결투사의 형태를 완성합니다.',
                    },
                    {
                        id: '빅터',
                        name: '빅터',
                        asset: '빅터',
                        skillName: '피의 각성',
                        skillDesc: '칼 끝에서 피가 타오르는 결투사로 각성합니다.',
                    },
                ]);
            }
            return finalizeOptions([
                {
                    id: '황제',
                    name: '황제',
                    asset: '황제',
                    skillName: '승급 특성',
                    skillDesc: '기본 결투사 상위 승급',
                },
                {
                    id: '베테랑',
                    name: '베테랑',
                    asset: '베테랑',
                    skillName: '승급 특성',
                    skillDesc: '기본 결투사 분기 승급',
                },
            ]);
        }
        // L591-666：D rank 3
        if (targetRank === 3) {
            const isEmperor =
                absorber.subclass === '황제' ||
                absorber.subclassName === '황제' ||
                absorber.subclassKey === '황제';
            if (isEmperor) {
                return finalizeOptions([
                    {
                        id: '검황',
                        name: '검황',
                        asset: '검황',
                    },
                ]);
            }
            const isVeteran =
                absorber.subclass === '베테랑' ||
                absorber.subclassName === '베테랑' ||
                absorber.subclassKey === '베테랑';
            if (isVeteran) {
                return finalizeOptions([
                    {
                        id: '장군',
                        name: '장군',
                        asset: '장군',
                    },
                ]);
            }
            // D 심볼：엔트(고급 2성) → 엔트로드만
            const isEnt =
                absorber.subclass === '엔트' ||
                absorber.subclassName === '엔트' ||
                absorber.subclassKey === '엔트';
            if (isEnt) {
                return finalizeOptions([
                    {
                        id: '엔트로드',
                        name: '엔트로드',
                        asset: '엔트로드',
                        skillName: '숲주의 계승',
                        skillDesc: '고대 수목의 정수를 이어받은 최종 분기입니다.',
                    },
                ]);
            }
            // D 심볼：빅터(고급 2성) → 프랑켄슈타인만
            const isVictor =
                absorber.subclass === '빅터' ||
                absorber.subclassName === '빅터' ||
                absorber.subclassKey === '빅터';
            if (isVictor) {
                return finalizeOptions([
                    {
                        id: '프랑켄슈타인',
                        name: '프랑켄슈타인',
                        asset: '프랑켄슈타인',
                        skillName: '인조 각성',
                        skillDesc: '금단의 힘으로 완성된 괴물 보디입니다.',
                    },
                ]);
            }
            // D 심볼：드루이드(고급 1성 잔류, D 심볼) → 바그
            const isDruidLine =
                absorber.subclass === '드루이드' ||
                absorber.subclassName === '드루이드' ||
                absorber.subclassKey === '드루이드';
            if (isDruidLine) {
                return finalizeOptions([
                    {
                        id: '바그',
                        name: '바그',
                        asset: '바그',
                        skillName: '자연의 맹세',
                        skillDesc: '자연의 힘으로 각성한 상위 승급',
                    },
                ]);
            }
            const isPirateKing =
                absorber.subclass === '해적왕' ||
                absorber.subclassName === '해적왕' ||
                absorber.subclassKey === '해적왕';
            if (isPirateKing) {
                return finalizeOptions([
                    {
                        id: '검황',
                        name: '검황',
                        asset: '검황',
                    },
                    {
                        id: '망령',
                        name: '망령',
                        asset: '망령',
                    },
                ]);
            }
        }
        // L667-688：D rank 5
        if (targetRank === 5) {
            const isGlory =
                absorber.subclass === '글로리' ||
                absorber.subclassName === '글로리' ||
                absorber.subclassKey === '글로리';
            const isGloom =
                absorber.subclass === '글룸' ||
                absorber.subclassName === '글룸' ||
                absorber.subclassKey === '글룸';
            if (isGlory) {
                return finalizeOptions([
                    {
                        id: '루시엘',
                        name: '루시엘',
                        asset: '루시엘',
                    },
                ]);
            }
            if (isGloom) {
                return finalizeOptions([
                    {
                        id: '카오스',
                        name: '카오스',
                        asset: '카오스',
                    },
                ]);
            }
        }
        // L689-712：D rank 4
        if (targetRank === 4) {
            const isHolyEmperor =
                absorber.subclass === '성황' ||
                absorber.subclassName === '성황' ||
                absorber.subclassKey === '성황';
            const isSwordEmperor =
                absorber.subclass === '검성제' ||
                absorber.subclassName === '검성제' ||
                absorber.subclassKey === '검성제';
            const isWarlord =
                absorber.subclass === '검황' ||
                absorber.subclassName === '검황' ||
                absorber.subclassKey === '검황';
            const isWraith =
                absorber.subclass === '망령' ||
                absorber.subclassName === '망령' ||
                absorber.subclassKey === '망령';
            if (isHolyEmperor || isSwordEmperor) {
                return finalizeOptions([
                    {
                        id: '글로리',
                        name: '글로리',
                        asset: '글로리',
                    },
                ]);
            }
            if (isWarlord || isWraith) {
                return finalizeOptions([
                    {
                        id: '글룸',
                        name: '글룸',
                        asset: '글룸',
                    },
                ]);
            }
        }
        // L713-743：Duelist 3★ options（无论轴，始终给出三张）
        // 原版此处调用 resolveDominantAxis 但结果未参与分支；保留调用以维持随机序列一致
        resolveDominantAxis(absorber, rng);
        const warlord: PromotionOption = {
            id: '검황',
            name: '검황',
            asset: '검황',
        };
        const darklord: PromotionOption = {
            id: '암흑장군',
            name: '암흑장군',
            asset: '암흑장군',
            skillName: '어둠의 구체',
            skillDesc: '4초마다, 구체로 적 최대 3명에게 ATK 120% 피해를 주고 1초간 스턴.',
        };
        const woodwarden: PromotionOption = {
            id: '우드워든',
            name: '우드워든',
            asset: '우드워든',
            skillName: '뿌리 일격',
            skillDesc: '4초마다, 지면에서 뿌리가 튀어나와 적 최대 3명에게 ATK 140% 피해.',
        };
        // 原版此处 pick/third 未被使用；保留 RNG 调用以维持随机序列一致
        const slots = [warlord, darklord, woodwarden];
        rngInt(rng, 1, slots.length);
        return finalizeOptions([warlord, darklord, woodwarden]);
    } else if (absorber.sym === 'S') {
        // L745-767：Spear rank 5
        if (targetRank === 5) {
            const isCrusher =
                absorber.subclass === '크러셔' ||
                absorber.subclassName === '크러셔' ||
                absorber.subclassKey === '크러셔';
            const isSoulReaper =
                absorber.subclass === '소울 리퍼' ||
                absorber.subclassName === '소울 리퍼' ||
                absorber.subclassKey === '소울 리퍼';

            if (isCrusher) {
                return finalizeOptions([
                    {
                        id: '젠',
                        name: '젠',
                        asset: '젠',
                    },
                ]);
            }
            if (isSoulReaper) {
                return finalizeOptions([
                    {
                        id: '나이트메어',
                        name: '나이트메어',
                        asset: '나이트메어',
                    },
                ]);
            }
        }
        // L768-804：Spear rank 2
        if (targetRank === 2) {
            const isInfantry =
                absorber.subclass === '보병' ||
                absorber.subclassName === '보병' ||
                absorber.subclassKey === '보병';
            if (isInfantry) {
                return finalizeOptions([
                    {
                        id: '엘프 보병',
                        name: '엘프 보병',
                        asset: '엘프 보병',
                        skillName: '승급 특성',
                        skillDesc: '정예 엘프 보병으로 승급',
                    },
                    {
                        id: '바이킹',
                        name: '바이킹',
                        asset: '바이킹',
                        skillName: '승급 특성',
                        skillDesc: '강인한 전사로 승급',
                    },
                ]);
            }
            return finalizeOptions([
                {
                    id: 'MiniSpearMan02',
                    name: '창위병',
                    asset: 'MiniSpearMan02',
                    skillName: '승급 특성',
                    skillDesc: '기본 창병 상위 승급',
                },
                {
                    id: '약탈자',
                    name: '약탈자',
                    asset: '약탈자',
                    skillName: '승급 특성',
                    skillDesc: '약탈 특화 승급',
                },
            ]);
        }
        // L805-827：Spear rank 4
        if (targetRank === 4) {
            const isRoyalGuard =
                absorber.subclass === 'MiniSpearMan03' ||
                absorber.subclassName === '근위병' ||
                absorber.subclassKey === 'MiniSpearMan03';
            const isHuskarl =
                absorber.subclass === '허스칼' ||
                absorber.subclassName === '허스칼' ||
                absorber.subclassKey === '허스칼';
            const isElfRoyalGuard =
                absorber.subclass === '엘프 근위병' ||
                absorber.subclassName === '엘프 근위병' ||
                absorber.subclassKey === '엘프 근위병';
            const isSkeletonRoyalGuard =
                absorber.subclass === '해골 근위병' ||
                absorber.subclassName === '해골 근위병' ||
                absorber.subclassKey === '해골 근위병';
            if (isRoyalGuard || isHuskarl) {
                return finalizeOptions([
                    {
                        id: '크러셔',
                        name: '크러셔',
                        asset: '크러셔',
                    },
                ]);
            } else if (isElfRoyalGuard || isSkeletonRoyalGuard) {
                return finalizeOptions([
                    {
                        id: '소울 리퍼',
                        name: '소울 리퍼',
                        asset: '소울 리퍼',
                    },
                ]);
            }
        }
        // L828-884：Spear rank 3
        if (targetRank === 3) {
            const isSpearGuard =
                absorber.subclass === 'MiniSpearMan02' ||
                absorber.subclassName === '창위병' ||
                absorber.subclassKey === 'MiniSpearMan02';
            const isRaider =
                absorber.subclass === '약탈자' ||
                absorber.subclassName === '약탈자' ||
                absorber.subclassKey === '약탈자';
            const isElfInfantry =
                absorber.subclass === '엘프 보병' ||
                absorber.subclassName === '엘프 보병' ||
                absorber.subclassKey === '엘프 보병';
            const isViking =
                absorber.subclass === '바이킹' ||
                absorber.subclassName === '바이킹' ||
                absorber.subclassKey === '바이킹';
            const isElfSpear =
                absorber.subclass === '엘프창병' ||
                absorber.subclassName === '엘프창병' ||
                absorber.subclassKey === '엘프창병';
            if (isElfInfantry) {
                return finalizeOptions([
                    {
                        id: '하이 엘프 보병',
                        name: '하이 엘프 보병',
                        asset: '하이 엘프 보병',
                        skillName: '승급 특성',
                        skillDesc: '하이 엘프 보병으로 승급',
                    },
                ]);
            }
            if (isViking) {
                return finalizeOptions([
                    {
                        id: '바바리안',
                        name: '바바리안',
                        asset: '바바리안',
                        skillName: '승급 특성',
                        skillDesc: '바바리안으로 승급',
                    },
                ]);
            }
            if (isSpearGuard) {
                return finalizeOptions([
                    {
                        id: 'MiniSpearMan03',
                        name: '근위병',
                        asset: 'MiniSpearMan03',
                        skillName: '결벽의 방진',
                        skillDesc:
                            '2초마다 1초간 받는 피해 -40%. 해당 시간 피격 시 즉시 반격 (ATK 50%)',
                    },
                ]);
            }
            if (isRaider) {
                return finalizeOptions([
                    {
                        id: '무법자',
                        name: '무법자',
                        asset: '무법자',
                        skillName: '승급 특성',
                        skillDesc: '무법자 특화 승급',
                    },
                ]);
            }
            if (isElfSpear) {
                return finalizeOptions([
                    { id: '엘프 근위병', name: '엘프 근위병', asset: '엘프 근위병' },
                    { id: '해골 근위병', name: '해골 근위병', asset: '해골 근위병' },
                ]);
            }
        }
        // L885-901：Spear 3★ options：근위병 / 허스칼
        const royalGuard: PromotionOption = {
            id: 'MiniSpearMan03',
            name: '근위병',
            asset: 'MiniSpearMan03',
            skillName: '결벽의 방진',
            skillDesc:
                '2초마다 1초간 받는 피해 -40%. 해당 시간 피격 시 즉시 반격 (ATK 50%)',
        };
        const huskarl: PromotionOption = {
            id: '허스칼',
            name: '허스칼',
            asset: '허스칼',
            skillName: '승급 특성',
            skillDesc: '상위 창병 승급',
        };
        return finalizeOptions([royalGuard, huskarl]);
    } else if (absorber.sym === 'M') {
        // L902-939：Mage rank 2
        if (targetRank === 2) {
            const isMadosa =
                absorber.subclass === '마도사' ||
                absorber.subclassName === '마도사' ||
                absorber.subclassKey === '마도사';
            if (isMadosa) {
                return finalizeOptions([
                    {
                        id: '엘프법사',
                        name: '엘프법사',
                        asset: '엘프법사',
                        skillName: '승급 특성',
                        skillDesc: '엘프 마법사 상위 승급',
                    },
                    {
                        id: '야생법사',
                        name: '야생법사',
                        asset: '야생법사',
                        skillName: '마력 구체',
                        skillDesc:
                            '4초마다 마력 구체를 발사해 최대 3명의 적에게 ATK 110% 피해',
                    },
                ]);
            }
            return finalizeOptions([
                {
                    id: '주술사',
                    name: '주술사',
                    asset: '주술사',
                    skillName: '마력 구체',
                    skillDesc:
                        '4초마다 마력 구체를 발사해 최대 3명의 적에게 ATK 110% 피해',
                },
                {
                    id: '치유술사',
                    name: '치유술사',
                    asset: '치유술사',
                    skillName: '치유의 장',
                    skillDesc:
                        '치유의 장을 생성해, 3초 동안 범위 내 체력이 가장 낮은 아군 2명의 체력을 5%씩 회복',
                },
            ]);
        }
        // L940-1010：Mage rank 3
        if (targetRank === 3) {
            const isShaman =
                absorber.subclass === '주술사' ||
                absorber.subclassName === '주술사' ||
                absorber.subclassKey === '주술사';
            if (isShaman) {
                return finalizeOptions([
                    {
                        id: '대주술사',
                        name: '대주술사',
                        asset: '대주술사',
                        skillName: '승급 특성',
                        skillDesc: '대주술사 승급',
                    },
                ]);
            }
            const isHealer =
                absorber.subclass === '치유술사' ||
                absorber.subclassName === '치유술사' ||
                absorber.subclassKey === '치유술사';
            if (isHealer) {
                return finalizeOptions([
                    {
                        id: '대사제',
                        name: '대사제',
                        asset: '대사제',
                        skillName: '치유 성역',
                        skillDesc:
                            '치유 성역을 생성해, 3초 동안 범위 내 체력이 가장 낮은 아군 3명의 체력을 7%씩 회복',
                    },
                ]);
            }
            // 고급 2★ 야생법사：3★ 승급 시 클래스 선택 — 원시법사만
            const isWildMage =
                absorber.subclass === '야생법사' ||
                absorber.subclassName === '야생법사' ||
                absorber.subclassKey === '야생법사';
            if (isWildMage) {
                return finalizeOptions([
                    {
                        id: '원시법사',
                        name: '원시법사',
                        asset: '원시법사',
                        skillName: '승급 특성',
                        skillDesc: '원시법사 승급',
                    },
                ]);
            }
            // 고급 2★ 엘프법사(마도사 분기)：3★ 승급 시 클래스 선택 — 엘프 현자만
            const isElfMageLaw =
                absorber.subclass === '엘프법사' ||
                absorber.subclassName === '엘프법사' ||
                absorber.subclassKey === '엘프법사';
            if (isElfMageLaw) {
                return finalizeOptions([
                    {
                        id: '엘프 현자',
                        name: '엘프 현자',
                        asset: '엘프 현자',
                        skillName: '승급 특성',
                        skillDesc: '엘프 현자 승급',
                    },
                ]);
            }
            const isElfMageShaman =
                absorber.subclass === '엘프 주술사' ||
                absorber.subclassName === '엘프 주술사' ||
                absorber.subclassKey === '엘프 주술사';
            if (isElfMageShaman) {
                return finalizeOptions([
                    {
                        id: '엘프 현자',
                        name: '엘프 현자',
                        asset: '엘프 현자',
                        skillName: '승급 특성',
                        skillDesc: '엘프 현자 승급',
                    },
                    {
                        id: '해골 마도사',
                        name: '해골 마도사',
                        asset: '해골 마도사',
                        skillName: '승급 특성',
                        skillDesc: '해골 마도사 승급',
                    },
                ]);
            }
        }
        // L1011-1039：Mage rank 4
        if (targetRank === 4) {
            const isArchMage =
                absorber.subclass === '대주술사' ||
                absorber.subclassName === '대주술사' ||
                absorber.subclassKey === '대주술사';
            const isHealer =
                absorber.subclass === '치유술사' ||
                absorber.subclassName === '치유술사' ||
                absorber.subclassKey === '치유술사';
            const isElfSage =
                absorber.subclass === '엘프 현자' ||
                absorber.subclassName === '엘프 현자' ||
                absorber.subclassKey === '엘프 현자';
            const isSkeletonMage =
                absorber.subclass === '해골 마도사' ||
                absorber.subclassName === '해골 마도사' ||
                absorber.subclassKey === '해골 마도사';
            const isPrimitiveMage =
                absorber.subclass === '원시법사' ||
                absorber.subclassName === '원시법사' ||
                absorber.subclassKey === '원시법사';
            if (isElfSage || isSkeletonMage || isPrimitiveMage) {
                return finalizeOptions([
                    {
                        id: '리치',
                        name: '리치',
                        asset: '리치',
                        skillName: '승급 특성',
                        skillDesc: '리치 승급',
                    },
                ]);
            }
            if (isArchMage || isHealer) {
                return finalizeOptions([
                    {
                        id: '루나 현자',
                        name: '루나 현자',
                        asset: '루나 현자',
                        skillName: '승급 특성',
                        skillDesc: '루나 현자 승급',
                    },
                ]);
            }
        }
        // L1040-1065：Mage rank 5
        if (targetRank === 5) {
            const isLunaSage =
                absorber.subclass === '루나 현자' ||
                absorber.subclassName === '루나 현자' ||
                absorber.subclassKey === '루나 현자';
            const isLich =
                absorber.subclass === '리치' ||
                absorber.subclassName === '리치' ||
                absorber.subclassKey === '리치';
            if (isLunaSage) {
                return finalizeOptions([
                    {
                        id: '안틀러',
                        name: '안틀러',
                        asset: '안틀러',
                        skillName: '승급 특성',
                        skillDesc: '안틀러 승급',
                    },
                ]);
            }
            if (isLich) {
                return finalizeOptions([
                    {
                        id: '네크로 로드',
                        name: '네크로 로드',
                        asset: '네크로 로드',
                        skillName: '승급 특성',
                        skillDesc: '네크로 로드 승급',
                    },
                ]);
            }
        }
        // L1066-1098：Mage 3★ options（현자 엘프 업글）：Spirit Blessing 4초 주기 3초 지속
        const axis = resolveDominantAxis(absorber, rng);
        if (axis === 'hp') {
            const slot1: PromotionOption = {
                id: '현자 엘프',
                name: '현자 엘프',
                asset: '현자 엘프',
                skillName: '정령의 축복',
                skillDesc: '4초마다 아군 중 ATK 가장 높은 유닛 1명에게 3초간 ATK +30%',
            };
            const hpOthers: PromotionOption[] = [
                {
                    id: '암흑술사',
                    name: '암흑술사',
                    asset: '암흑술사',
                    skillName: '어둠의 탄환',
                    skillDesc: '3초마다 ATK 170% 강화된 어둠의 탄환 발사',
                },
                {
                    id: '본메이지',
                    name: '본메이지',
                    asset: '본메이지',
                    skillName: '부패의 저주',
                    skillDesc: '4초마다 적 1명에게 3초간 부패의 저주 (받는 피해 +20%)',
                },
            ];
            const allPool: PromotionOption[] = [
                {
                    id: '현자 엘프',
                    name: '현자 엘프',
                    asset: '현자 엘프',
                    skillName: '정령의 축복',
                    skillDesc: '4초마다 아군 중 ATK 가장 높은 유닛 1명에게 3초간 ATK +30%',
                },
                {
                    id: '암흑술사',
                    name: '암흑술사',
                    asset: '암흑술사',
                    skillName: '어둠의 탄환',
                    skillDesc: '3초마다 ATK 170% 강화된 어둠의 탄환 발사',
                },
                {
                    id: '본메이지',
                    name: '본메이지',
                    asset: '본메이지',
                    skillName: '부패의 저주',
                    skillDesc: '4초마다 적 1명에게 3초간 부패의 저주 (받는 피해 +20%)',
                },
            ];
            const i2 = rngInt(rng, 1, hpOthers.length);
            const slot2 = hpOthers[i2 - 1];
            const pool: PromotionOption[] = [];
            const notChosen = (c: PromotionOption): boolean =>
                c.id !== slot1.id && c.id !== slot2.id;
            for (const c of allPool) if (notChosen(c)) pool.push(c);
            const slot3 = pool[rngInt(rng, 1, pool.length) - 1];
            return finalizeOptions([slot1, slot2, slot3]);
        } else {
            const rep: PromotionOption = {
                id: '현자 엘프',
                name: '현자 엘프',
                asset: '현자 엘프',
                skillName: '정령의 축복',
                skillDesc: '4초마다 아군 중 ATK 가장 높은 유닛 1명에게 3초간 ATK +30%',
            };
            const alternates: PromotionOption[] = [
                {
                    id: '암흑술사',
                    name: '암흑술사',
                    asset: '암흑술사',
                    skillName: '어둠의 탄환',
                    skillDesc: '3초마다 ATK 170% 강화된 어둠의 탄환 발사',
                },
                {
                    id: '본메이지',
                    name: '본메이지',
                    asset: '본메이지',
                    skillName: '부패의 저주',
                    skillDesc: '4초마다 적 1명에게 3초간 부패의 저주 (받는 피해 +20%)',
                },
            ];
            const i2 = rngInt(rng, 1, alternates.length);
            const slot2 = alternates[i2 - 1];
            const pool2: PromotionOption[] = [];
            for (let i = 1; i <= alternates.length; i++) {
                if (i !== i2) pool2.push(alternates[i - 1]);
            }
            const slot3 = pool2[rngInt(rng, 1, pool2.length) - 1];
            return finalizeOptions([rep, slot2, slot3]);
        }
    } else if (absorber.sym === 'H') {
        // L1100-1139：Cavalry rank 2
        if (targetRank === 2) {
            const isIronCavalry =
                absorber.subclass === '철기병' ||
                absorber.subclassName === '철기병' ||
                absorber.subclassKey === '철기병' ||
                String(absorber.grade ?? '') === 'advanced';
            if (isIronCavalry) {
                return finalizeOptions([
                    {
                        id: '엘프 기병',
                        name: '엘프 기병',
                        asset: '엘프 기병',
                        skillName: '승급 특성',
                        skillDesc: '엘프 기병으로 승급',
                    },
                    {
                        id: '야만 기병',
                        name: '야만 기병',
                        asset: '야만 기병',
                        skillName: '승급 특성',
                        skillDesc: '야만 기병으로 승급',
                    },
                ]);
            }
            return finalizeOptions([
                {
                    id: '돌격병',
                    name: '돌격병',
                    asset: '돌격병',
                    skillName: '승급 특성',
                    skillDesc: '기본 기병 상위 승급',
                },
                {
                    id: '도끼 기병',
                    name: '도끼 기병',
                    asset: '도끼 기병',
                    skillName: '승급 특성',
                    skillDesc: '도끼 기병으로 승급',
                },
            ]);
        }
        // L1140-1187：Cavalry rank 3
        if (targetRank === 3) {
            const isChargeCavalry =
                absorber.subclass === '돌격병' ||
                absorber.subclassName === '돌격병' ||
                absorber.subclassKey === '돌격병';
            const isElfCavalry =
                absorber.subclass === '엘프 기병' ||
                absorber.subclassName === '엘프 기병' ||
                absorber.subclassKey === '엘프 기병';
            const isBarbarianCavalry =
                absorber.subclass === '야만 기병' ||
                absorber.subclassName === '야만 기병' ||
                absorber.subclassKey === '야만 기병';
            const isAxeCavalry =
                absorber.subclass === '도끼 기병' ||
                absorber.subclassName === '도끼 기병' ||
                absorber.subclassKey === '도끼 기병';
            if (isChargeCavalry) {
                return finalizeOptions([
                    {
                        id: 'MiniHorseMan03',
                        name: '중기병',
                        asset: 'MiniHorseMan03',
                    },
                ]);
            }
            if (isAxeCavalry) {
                return finalizeOptions([
                    {
                        id: '무법 기병',
                        name: '무법 기병',
                        asset: '무법 기병',
                        skillName: '승급 특성',
                        skillDesc: '무법 기병으로 승급',
                    },
                ]);
            }
            if (isBarbarianCavalry) {
                return finalizeOptions([
                    {
                        id: '광폭 기병',
                        name: '광폭 기병',
                        asset: '광폭 기병',
                        skillName: '승급 특성',
                        skillDesc: '광폭 기병으로 승급',
                    },
                ]);
            }
            if (isElfCavalry) {
                return finalizeOptions([
                    {
                        id: '하이 엘프 기병',
                        name: '하이 엘프 기병',
                        asset: '하이 엘프 기병',
                        skillName: '승급 특성',
                        skillDesc: '하이 엘프 기병으로 승급',
                    },
                ]);
            }
        }

        // L1189-1225：Cavalry rank 4
        if (targetRank === 4) {
            const isHighElfCavalry =
                absorber.subclass === '하이 엘프 기병' ||
                absorber.subclassName === '하이 엘프 기병' ||
                absorber.subclassKey === '하이 엘프 기병';
            const isRampageCavalry =
                absorber.subclass === '광폭 기병' ||
                absorber.subclassName === '광폭 기병' ||
                absorber.subclassKey === '광폭 기병';
            if (isHighElfCavalry || isRampageCavalry) {
                return finalizeOptions([
                    {
                        id: '그리즐',
                        name: '그리즐',
                        asset: '그리즐',
                    },
                ]);
            }

            const isHeavy =
                absorber.subclass === 'MiniHorseMan03' ||
                absorber.subclassName === '중기병' ||
                absorber.subclassKey === 'MiniHorseMan03' ||
                absorber.subclassKey === '중기병';
            const isWarbear =
                absorber.subclass === '워베어' ||
                absorber.subclassName === '워베어' ||
                absorber.subclassKey === '워베어';
            if (isHeavy || isWarbear) {
                return finalizeOptions([
                    {
                        id: '그리즐',
                        name: '그리즐',
                        asset: '그리즐',
                    },
                ]);
            }

            const isSkeletonHeavy =
                absorber.subclass === '해골 중기병' ||
                absorber.subclassName === '해골 중기병' ||
                absorber.subclassKey === '해골 중기병';
            const isElfHeavy =
                absorber.subclass === '엘프 중기병' ||
                absorber.subclassName === '엘프 중기병' ||
                absorber.subclassKey === '엘프 중기병';
            if (isSkeletonHeavy || isElfHeavy) {
                return finalizeOptions([
                    {
                        id: '데스 나이트',
                        name: '데스 나이트',
                        asset: '데스 나이트',
                    },
                ]);
            }
        }

        // L1227-1248：Cavalry rank 5
        if (targetRank === 5) {
            const isDeathKnight =
                absorber.subclass === '데스 나이트' ||
                absorber.subclassName === '데스 나이트' ||
                absorber.subclassKey === '데스 나이트' ||
                absorber.subclass === 'Death Knight';
            const isGrizzle =
                absorber.subclass === '그리즐' ||
                absorber.subclassName === '그리즐' ||
                absorber.subclassKey === '그리즐' ||
                absorber.subclass === 'Grizzle';
            if (isGrizzle) {
                return finalizeOptions([
                    {
                        id: '우르간',
                        name: '우르간',
                        asset: '우르간',
                    },
                ]);
            }
            if (isDeathKnight) {
                return finalizeOptions([
                    {
                        id: '데스 로드',
                        name: '데스 로드',
                        asset: '데스 로드',
                    },
                ]);
            }
        }

        // L1250-1262：Cavalry 3★ options：중기병 / 워베어
        const opt1: PromotionOption = {
            id: 'MiniHorseMan03',
            name: '중기병',
            asset: 'MiniHorseMan03',
        };
        const opt2: PromotionOption = {
            id: '워베어',
            name: '워베어',
            asset: '워베어',
        };

        return finalizeOptions([opt1, opt2]);
    }
    // L1264-1268：兜底
    return finalizeOptions([
        { id: 'C1', name: '클래스 A' },
        { id: 'C2', name: '클래스 B' },
        { id: 'C3', name: '클래스 C' },
    ]);
}
