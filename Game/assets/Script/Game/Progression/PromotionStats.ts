/**
 * 晋升数值 —— 忠实移植自 SlotBound（LÖVE 原型）src/game/promotion_stats.lua。
 *
 * 对应关系（原版行号）：
 *   - L5-7    M.getPromotionMultipliers（当前恒返回 1,1,1,1,false：晋升本身无额外乘区）
 *   - L12-104 M.subclassStats（69 项子类绝对基础属性表）
 *   - L108-130 M.getSubclassBaseStats（含 ID 别名归一化）
 *   - L132-358 原版已整体注释（getPromotionMultipliers_disabled），不参与运行，故不移植
 *
 * 纯数据 + 纯函数：不 import 'cc'，不依赖任何其它模块。
 * 数值（hp / atk / aspd / distance）与键名逐项一致；返回 nil 用 undefined 表示。
 */

/** 子类基础属性（对应 Lua subclassStats[key]） */
export interface SubclassBaseStats {
    hp: number;
    atk: number;
    aspd: number;
    distance: number;
}

/**
 * promotion_stats.lua L5-7：
 * 返回 [fHP, fATK, fASPD, pwrMult, usedGenericRank]。
 * 晋升时无属性乘区 —— 吸收等级加成在别处单独应用。
 */
export function getPromotionMultipliers(
    args?: unknown
): [number, number, number, number, boolean] {
    return [1.0, 1.0, 1.0, 1.0, false];
}

/**
 * promotion_stats.lua L12-104：子类绝对初始属性表（晋升后属性直接取固定值）。
 * ASPD 为内部值（显示值 / displayScale 20）；distance 缺省时沿用原单位 distance。
 */
export const SUBCLASS_STATS: Record<string, SubclassBaseStats> = {
    투사: { hp: 140, atk: 25, aspd: 1.5, distance: 50 },
    철퇴병: { hp: 100, atk: 16, aspd: 1.4, distance: 50 },
    병사: { hp: 120, atk: 15, aspd: 1.6, distance: 50 },
    엘프병사: { hp: 160, atk: 26, aspd: 1.6, distance: 50 },
    '사수 병사': { hp: 150, atk: 20, aspd: 1.8, distance: 50 },
    // 드루이드 (D 고급 2성 / 결투사 분기)：표시 ASPD 26 → 내부 1.3, DIST 60
    드루이드: { hp: 160, atk: 34, aspd: 1.3, distance: 60 },
    // 엔트 (D 고급 2성 · 방어형)：표시 ASPD 22 → 내부 1.1
    엔트: { hp: 300, atk: 48, aspd: 1.1, distance: 60 },
    // 엔트로드 (D 고급 3성 · 방어형)：표시 ASPD 22 → 내부 1.1
    엔트로드: { hp: 480, atk: 68, aspd: 1.1, distance: 60 },
    // 빅터 (D 고급 2성 · 범위형)：표시 ASPD 24 → 내부 1.2
    빅터: { hp: 180, atk: 40, aspd: 1.2, distance: 60 },
    // 프랑켄슈타인 (D 고급 3성 · 범위형)：표시 ASPD 24 → 내부 1.2
    프랑켄슈타인: { hp: 280, atk: 65, aspd: 1.2, distance: 60 },
    엘프기사: { hp: 320, atk: 32, aspd: 1.5, distance: 50 },
    바그: { hp: 280, atk: 40, aspd: 1.5, distance: 50 },
    해적: { hp: 90, atk: 22, aspd: 1.7, distance: 50 },
    정찰병: { hp: 60, atk: 14, aspd: 1.2, distance: 150 },
    보병: { hp: 90, atk: 21, aspd: 1.2, distance: 55 },
    '엘프 보병': { hp: 165, atk: 24, aspd: 1.4, distance: 55 },
    // 바이킹 (공격형)：표시 ASPD 24 -> 내부 aspd 1.2 (displayScale 20)
    바이킹: { hp: 135, atk: 36, aspd: 1.2, distance: 55 },
    // 하이 엘프 보병 (방어형)：표시 ASPD 32 -> 내부 aspd 1.6 (displayScale 20)
    '하이 엘프 보병': { hp: 290, atk: 30, aspd: 1.6, distance: 55 },
    // 바바리안 (공격형)：표시 ASPD 24 -> 내부 aspd 1.2 (displayScale 20)
    바바리안: { hp: 200, atk: 60, aspd: 1.2, distance: 55 },
    석궁수: { hp: 70, atk: 16, aspd: 1.1, distance: 150 },
    순찰자: { hp: 60, atk: 12, aspd: 1.6, distance: 150 },
    '엘프 궁수': { hp: 90, atk: 18, aspd: 1.7, distance: 150 },
    '하이 엘프': { hp: 170, atk: 26, aspd: 1.9, distance: 150 },
    데드아이: { hp: 150, atk: 68, aspd: 0.85, distance: 110 },
    레인저: { hp: 85, atk: 32, aspd: 0.8, distance: 110 },
    장궁병: { hp: 120, atk: 26, aspd: 1.2, distance: 150 },
    명사수: { hp: 110, atk: 24, aspd: 1.5, distance: 150 },
    창위병: { hp: 120, atk: 18, aspd: 1.35, distance: 55 },
    약탈자: { hp: 95, atk: 20, aspd: 1.5, distance: 55 },
    근위병: { hp: 240, atk: 26, aspd: 1.25, distance: 55 },
    무법자: { hp: 180, atk: 34, aspd: 1.5, distance: 55 },
    // 돌격병 (균형형)：표시 ASPD 24 -> 내부 aspd 1.2 (displayScale 20)
    돌격병: { hp: 150, atk: 28, aspd: 1.2, distance: 55 },
    // 철기병 (H 심볼 고급 1성)：기병과 돌격병 사이 쪽 밸런스
    철기병: { hp: 125, atk: 25, aspd: 1.22, distance: 55 },
    // 엘프 기병 (2성, 균형형)：표시 ASPD 28 -> 내부 aspd 1.4 (displayScale 20)
    '엘프 기병': { hp: 190, atk: 30, aspd: 1.4, distance: 55 },
    // 야만 기병 (2성, 공격형)：표시 ASPD 23 -> 내부 aspd 1.15
    '야만 기병': { hp: 150, atk: 50, aspd: 1.15, distance: 55 },
    // 하이 엘프 기병 (3성, 균형형)：표시 ASPD 30 -> 내부 aspd 1.5
    '하이 엘프 기병': { hp: 340, atk: 38, aspd: 1.5, distance: 55 },
    // 광폭 기병 (3성, 공격형)：표시 ASPD 24 -> 내부 aspd 1.2
    '광폭 기병': { hp: 220, atk: 75, aspd: 1.2, distance: 55 },
    // 중기병 (방어형)：표시 ASPD 22 -> 내부 aspd 1.1 (displayScale 20)
    중기병: { hp: 320, atk: 34, aspd: 1.1, distance: 55 },
    // 도끼 기병 (공격형)：표시 ASPD 24 -> 내부 aspd 1.2 (displayScale 20)
    '도끼 기병': { hp: 110, atk: 38, aspd: 1.2, distance: 55 },
    // 무법 기병 (공격형)：표시 ASPD 24 -> 내부 aspd 1.2 (displayScale 20)
    '무법 기병': { hp: 180, atk: 58, aspd: 1.2, distance: 55 },
    주술사: { hp: 80, atk: 25, aspd: 1.2, distance: 140 },
    // 마도사 (M 고급 1성)：HP 80, ATK 25, 표시 ASPD 24 -> 내부 aspd 1.2, DIST 140
    마도사: { hp: 80, atk: 25, aspd: 1.2, distance: 140 },
    // 엘프법사 (M 고급 2성, 공속형)：표시 ASPD 27 → 내부 1.35, DIST 140
    엘프법사: { hp: 100, atk: 30, aspd: 1.35, distance: 140 },
    // 야생법사 (M 고급 2성, 소환형)：표시 ASPD 20 → 내부 1.0, DIST 50
    야생법사: { hp: 130, atk: 42, aspd: 1.0, distance: 50 },
    // 엘프 현자 (M 고급 3성, 공속형)：표시 ASPD 32 → 내부 1.6, DIST 140
    '엘프 현자': { hp: 150, atk: 40, aspd: 1.6, distance: 140 },
    // 원시법사 (M 고급 3성, 소환형)：표시 ASPD 18 → 내부 0.9, DIST 50
    원시법사: { hp: 230, atk: 75, aspd: 0.9, distance: 50 },
    치유술사: { hp: 90, atk: 18, aspd: 1.3, distance: 115 },
    대주술사: { hp: 140, atk: 36, aspd: 1.2, distance: 140 },
    대사제: { hp: 160, atk: 30, aspd: 1.3, distance: 115 },
    황제: { hp: 180, atk: 34, aspd: 1.25, distance: 60 },
    베테랑: { hp: 210, atk: 30, aspd: 1.2, distance: 60 },
    검황: { hp: 260, atk: 44, aspd: 1.4, distance: 60 },
    장군: { hp: 360, atk: 40, aspd: 1.2, distance: 60 },
    기사: { hp: 300, atk: 25, aspd: 1.3, distance: 50 },
    성기사: { hp: 240, atk: 32, aspd: 1.5, distance: 50 },
    염투사: { hp: 190, atk: 40, aspd: 1.7, distance: 50 },
    오딘: { hp: 420, atk: 44, aspd: 1.4, distance: 50 },
    크루세이더: { hp: 230, atk: 42, aspd: 1.7, distance: 50 },
    스펙터: { hp: 310, atk: 64, aspd: 1.9, distance: 50 },
    스카우트: { hp: 280, atk: 68, aspd: 1.8, distance: 50 },
    플레어: { hp: 260, atk: 64, aspd: 1.7, distance: 50 },
    '해골 투사': { hp: 170, atk: 34, aspd: 1.7, distance: 50 },
    암검사: { hp: 220, atk: 52, aspd: 1.8, distance: 50 },
    마검사: { hp: 260, atk: 48, aspd: 1.7, distance: 50 },
    게이즈: { hp: 340, atk: 72, aspd: 1.8, distance: 50 },
    베일: { hp: 380, atk: 96, aspd: 1.8, distance: 50 },
    마그누스: { hp: 420, atk: 82, aspd: 1.5, distance: 50 },
    라이스: { hp: 520, atk: 104, aspd: 1.5, distance: 50 },
    해적왕: { hp: 160, atk: 36, aspd: 1.8, distance: 50 },
};

/** promotion_stats.lua L112-122：内部 ID → 显示名映射 */
const ID_ALIAS: Record<string, string> = {
    MiniSwordMan02: '병사',
    MiniSwordMan03: '기사',
    MiniArcherMan02: '석궁수',
    MiniArcherMan03: '장궁병',
    MiniSpearMan02: '창위병',
    MiniSpearMan03: '근위병',
    MiniHorseMan03: '중기병',
    '엘프 궁수': '엘프 궁수',
    엘프궁수: '엘프 궁수',
};

/**
 * promotion_stats.lua L108-130：
 * args: { id, name }；按 id 别名归一化后查表，resolvedId 或 name 命中即返回，未命中返回 undefined（Lua nil）。
 * 注意：与 Lua 一样直接返回表内对象本身（非副本）。
 */
export function getSubclassBaseStats(
    args?: { id?: string; name?: string } | null
): SubclassBaseStats | undefined {
    const id = (args && args.id) || '';
    const name = (args && args.name) || '';
    // ID 별칭 정규화 (내부 ID → 표시명 매핑)
    const resolvedId = ID_ALIAS[id] || id;
    for (const key of Object.keys(SUBCLASS_STATS)) {
        if (resolvedId === key || name === key) {
            return SUBCLASS_STATS[key];
        }
    }
    return undefined;
}
