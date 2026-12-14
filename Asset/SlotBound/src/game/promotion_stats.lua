local M = {}

-- Returns fHP, fATK, fASPD, pwrMult, usedGenericRank
-- 승급 시 스탯 배수 없음 — 흡수 레벨 보너스는 별도 적용
function M.getPromotionMultipliers(args)
  return 1.0, 1.0, 1.0, 1.0, false
end

-- 서브클래스별 절대 초기 스탯 테이블 (승급 후 스탯을 고정값으로 설정)
-- ASPD는 내부값 (표시값 / displayScale 20)
-- distance 미설정 시 기존 유닛 distance 유지
M.subclassStats = {
  ['투사'] = { hp = 140, atk = 25, aspd = 1.5, distance = 50 },
  ['철퇴병'] = { hp = 100, atk = 16, aspd = 1.4, distance = 50 },
  ['병사'] = { hp = 120, atk = 15, aspd = 1.6, distance = 50 },
  ['엘프병사'] = { hp = 160, atk = 26, aspd = 1.6, distance = 50 },
  ['사수 병사'] = { hp = 150, atk = 20, aspd = 1.8, distance = 50 },
  -- 드루이드 (D 고급 2성 / 결투사 분기): 표시 ASPD 26 → 내부 1.3, DIST 60
  ['드루이드'] = { hp = 160, atk = 34, aspd = 1.3, distance = 60 },
  -- 엔트 (D 고급 2성 · 방어형): 표시 ASPD 22 → 내부 1.1
  ['엔트'] = { hp = 300, atk = 48, aspd = 1.1, distance = 60 },
  -- 엔트로드 (D 고급 3성 · 방어형): 표시 ASPD 22 → 내부 1.1
  ['엔트로드'] = { hp = 480, atk = 68, aspd = 1.1, distance = 60 },
  -- 빅터 (D 고급 2성 · 범위형): 표시 ASPD 24 → 내부 1.2
  ['빅터'] = { hp = 180, atk = 40, aspd = 1.2, distance = 60 },
  -- 프랑켄슈타인 (D 고급 3성 · 범위형): 표시 ASPD 24 → 내부 1.2
  ['프랑켄슈타인'] = { hp = 280, atk = 65, aspd = 1.2, distance = 60 },
  ['엘프기사'] = { hp = 320, atk = 32, aspd = 1.5, distance = 50 },
  ['바그'] = { hp = 280, atk = 40, aspd = 1.5, distance = 50 },
  ['해적'] = { hp =  90, atk = 22, aspd = 1.7, distance = 50 },
  ['정찰병'] = { hp = 60, atk = 14, aspd = 1.2, distance = 150 },
  ['보병'] = { hp = 90, atk = 21, aspd = 1.2, distance = 55 },
  ['엘프 보병'] = { hp = 165, atk = 24, aspd = 1.4, distance = 55 },
  -- 바이킹 (공격형): 표시 ASPD 24 -> 내부 aspd 1.2 (displayScale 20)
  ['바이킹'] = { hp = 135, atk = 36, aspd = 1.2, distance = 55 },
  -- 하이 엘프 보병 (방어형): 표시 ASPD 32 -> 내부 aspd 1.6 (displayScale 20)
  ['하이 엘프 보병'] = { hp = 290, atk = 30, aspd = 1.6, distance = 55 },
  -- 바바리안 (공격형): 표시 ASPD 24 -> 내부 aspd 1.2 (displayScale 20)
  ['바바리안'] = { hp = 200, atk = 60, aspd = 1.2, distance = 55 },
  ['석궁수'] = { hp = 70, atk = 16, aspd = 1.1, distance = 150 },
  ['순찰자'] = { hp = 60, atk = 12, aspd = 1.6, distance = 150 },
  ['엘프 궁수'] = { hp = 90, atk = 18, aspd = 1.7, distance = 150 },
  ['하이 엘프'] = { hp = 170, atk = 26, aspd = 1.9, distance = 150 },
  ['데드아이'] = { hp = 150, atk = 68, aspd = 0.85, distance = 110 },
  ['레인저'] = { hp = 85, atk = 32, aspd = 0.8, distance = 110 },
  ['장궁병'] = { hp = 120, atk = 26, aspd = 1.2, distance = 150 },
  ['명사수'] = { hp = 110, atk = 24, aspd = 1.5, distance = 150 },
  ['창위병'] = { hp = 120, atk = 18, aspd = 1.35, distance = 55 },
  ['약탈자'] = { hp = 95, atk = 20, aspd = 1.5, distance = 55 },
  ['근위병'] = { hp = 240, atk = 26, aspd = 1.25, distance = 55 },
  ['무법자'] = { hp = 180, atk = 34, aspd = 1.5, distance = 55 },
  -- 돌격병 (균형형): 표시 ASPD 24 -> 내부 aspd 1.2 (displayScale 20)
  ['돌격병'] = { hp = 150, atk = 28, aspd = 1.2, distance = 55 },
  -- 철기병 (H 심볼 고급 1성): 기병과 돌격병 사이 쪽 밸런스
  ['철기병'] = { hp = 125, atk = 25, aspd = 1.22, distance = 55 },
  -- 엘프 기병 (2성, 균형형): 표시 ASPD 28 -> 내부 aspd 1.4 (displayScale 20)
  ['엘프 기병'] = { hp = 190, atk = 30, aspd = 1.4, distance = 55 },
  -- 야만 기병 (2성, 공격형): 표시 ASPD 23 -> 내부 aspd 1.15
  ['야만 기병'] = { hp = 150, atk = 50, aspd = 1.15, distance = 55 },
  -- 하이 엘프 기병 (3성, 균형형): 표시 ASPD 30 -> 내부 aspd 1.5
  ['하이 엘프 기병'] = { hp = 340, atk = 38, aspd = 1.5, distance = 55 },
  -- 광폭 기병 (3성, 공격형): 표시 ASPD 24 -> 내부 aspd 1.2
  ['광폭 기병'] = { hp = 220, atk = 75, aspd = 1.2, distance = 55 },
  -- 중기병 (방어형): 표시 ASPD 22 -> 내부 aspd 1.1 (displayScale 20)
  ['중기병'] = { hp = 320, atk = 34, aspd = 1.1, distance = 55 },
  -- 도끼 기병 (공격형): 표시 ASPD 24 -> 내부 aspd 1.2 (displayScale 20)
  ['도끼 기병'] = { hp = 110, atk = 38, aspd = 1.2, distance = 55 },
  -- 무법 기병 (공격형): 표시 ASPD 24 -> 내부 aspd 1.2 (displayScale 20)
  ['무법 기병'] = { hp = 180, atk = 58, aspd = 1.2, distance = 55 },
  ['주술사'] = { hp = 80, atk = 25, aspd = 1.2, distance = 140 },
  -- 마도사 (M 고급 1성): HP 80, ATK 25, 표시 ASPD 24 -> 내부 aspd 1.2, DIST 140
  ['마도사'] = { hp = 80, atk = 25, aspd = 1.2, distance = 140 },
  -- 엘프법사 (M 고급 2성, 공속형): 표시 ASPD 27 → 내부 1.35, DIST 140
  ['엘프법사'] = { hp = 100, atk = 30, aspd = 1.35, distance = 140 },
  -- 야생법사 (M 고급 2성, 소환형): 표시 ASPD 20 → 내부 1.0, DIST 50
  ['야생법사'] = { hp = 130, atk = 42, aspd = 1.0, distance = 50 },
  -- 엘프 현자 (M 고급 3성, 공속형): 표시 ASPD 32 → 내부 1.6, DIST 140
  ['엘프 현자'] = { hp = 150, atk = 40, aspd = 1.6, distance = 140 },
  -- 원시법사 (M 고급 3성, 소환형): 표시 ASPD 18 → 내부 0.9, DIST 50
  ['원시법사'] = { hp = 230, atk = 75, aspd = 0.9, distance = 50 },
  ['치유술사'] = { hp = 90, atk = 18, aspd = 1.3, distance = 115 },
  ['대주술사'] = { hp = 140, atk = 36, aspd = 1.2, distance = 140 },
  ['대사제'] = { hp = 160, atk = 30, aspd = 1.3, distance = 115 },
  ['황제'] = { hp = 180, atk = 34, aspd = 1.25, distance = 60 },
  ['베테랑'] = { hp = 210, atk = 30, aspd = 1.2, distance = 60 },
  ['검황'] = { hp = 260, atk = 44, aspd = 1.4, distance = 60 },
  ['장군'] = { hp = 360, atk = 40, aspd = 1.2, distance = 60 },
  ['기사'] = { hp = 300, atk = 25, aspd = 1.3, distance = 50 },
  ['성기사'] = { hp = 240, atk = 32, aspd = 1.5, distance = 50 },
  ['염투사'] = { hp = 190, atk = 40, aspd = 1.7, distance = 50 },
  ['오딘'] = { hp = 420, atk = 44, aspd = 1.4, distance = 50 },
  ['크루세이더'] = { hp = 230, atk = 42, aspd = 1.7, distance = 50 },
  ['스펙터'] = { hp = 310, atk = 64, aspd = 1.9, distance = 50 },
  ['스카우트'] = { hp = 280, atk = 68, aspd = 1.8, distance = 50 },
  ['플레어'] = { hp = 260, atk = 64, aspd = 1.7, distance = 50 },
  ['해골 투사'] = { hp = 170, atk = 34, aspd = 1.7, distance = 50 },
  ['암검사'] = { hp = 220, atk = 52, aspd = 1.8, distance = 50 },
  ['마검사'] = { hp = 260, atk = 48, aspd = 1.7, distance = 50 },
  ['게이즈'] = { hp = 340, atk = 72, aspd = 1.8, distance = 50 },
  ['베일'] = { hp = 380, atk = 96, aspd = 1.8, distance = 50 },
  ['마그누스'] = { hp = 420, atk = 82, aspd = 1.5, distance = 50 },
  ['라이스'] = { hp = 520, atk = 104, aspd = 1.5, distance = 50 },
  ['해적왕'] = { hp = 160, atk = 36, aspd = 1.8, distance = 50 },
}

-- args: { id=..., name=... }
-- Returns { hp, atk, aspd, distance } or nil
function M.getSubclassBaseStats(args)
  local id   = args and args.id   or ''
  local name = args and args.name or ''
  -- ID 별칭 정규화 (내부 ID → 표시명 매핑)
  local idAlias = {
    ['MiniSwordMan02'] = '병사',
    ['MiniSwordMan03'] = '기사',
    ['MiniArcherMan02'] = '석궁수',
    ['MiniArcherMan03'] = '장궁병',
    ['MiniSpearMan02'] = '창위병',
    ['MiniSpearMan03'] = '근위병',
    ['MiniHorseMan03'] = '중기병',
    ['엘프 궁수'] = '엘프 궁수',
    ['엘프궁수'] = '엘프 궁수',
  }
  local resolvedId = idAlias[id] or id
  for key, stats in pairs(M.subclassStats) do
    if resolvedId == key or name == key then
      return stats
    end
  end
  return nil
end

--[[  (비활성화된 기존 스탯 테이블)
function M.getPromotionMultipliers_disabled(args)
  local fHP, fATK, fASPD, pwrMult = 1.0, 1.0, 1.0, 1.0
  local usedGenericRank = false
  local id = args.id
  local name = args.name
  local asset = args.asset
  local sym = args.sym
  local targetRank = args.rank or 3
  local choiceIndex = args.choiceIndex -- for Grizzle (1, 2, 3)

  if targetRank == 2 then
    if id == "MiniSwordMan02" or name == "병사" then
      fHP, fATK, fASPD, pwrMult = 1.60, 1.20, 0.80, 2.7
    elseif id == '해적' or name == '해적' then
      fHP, fATK, fASPD, pwrMult = 1.20, 1.50, 1.00, 2.8
    elseif id == "엘프병사" or name == "엘프병사" then
      fHP, fATK, fASPD, pwrMult = 1.30, 1.50, 0.80, 2.8
    elseif id == "MiniArcherMan02" or name == "석궁수" then
      fHP, fATK, fASPD, pwrMult = 1.20, 1.50, 1.00, 2.7
    elseif id == "엘프궁수" or name == "엘프궁수" then
      fHP, fATK, fASPD, pwrMult = 1.20, 1.10, 1.10, 2.8
    elseif sym == 'S' and (id == 'MiniSpearMan02' or name == '창위병') then
      fHP, fATK, fASPD, pwrMult = 1.20, 1.50, 1.00, 2.7
    elseif sym == 'S' and (id == '엘프창병' or name == '엘프창병') then
      fHP, fATK, fASPD, pwrMult = 1.50, 1.20, 1.00, 2.8
    elseif id == '주술사' or name == '주술사' then
      fHP, fATK, fASPD, pwrMult = 1.20, 1.50, 1.00, 2.7
    elseif id == '엘프 주술사' or name == '엘프 주술사' then
      fHP, fATK, fASPD, pwrMult = 0.90, 2.00, 0.80, 2.8
    elseif id == '황제' or name == '황제' then
      fHP, fATK, fASPD, pwrMult = 1.40, 1.30, 1.00, 2.7
    elseif id == '해적왕' or name == '해적왕' then
      fHP, fATK, fASPD, pwrMult = 1.20, 1.50, 1.00, 2.8
    elseif id == '돌격병' or name == '돌격병' then
      fHP, fATK, fASPD, pwrMult = 2.00, 1.00, 0.80, 2.7
    elseif id == '엘프 기병' or name == '엘프 기병' then
      fHP, fATK, fASPD, pwrMult = 1.20, 1.50, 1.00, 2.8
    end
  elseif targetRank >= 3 then 
    if id == "MiniSwordMan03" or name == "기사" then
      fHP, fATK, fASPD, pwrMult = 1.45, 1.35, 0.90, 2.3
    elseif id == '암기사' or name == '암기사' then
      fHP, fATK, fASPD, pwrMult = 1.30, 1.35, 1.10, 2.4
    elseif id == '성기사' or name == '성기사' then
      fHP, fATK, fASPD, pwrMult = 1.55, 1.25, 0.90, 2.2
    elseif id == '엘프기사' or name == '엘프기사' then
      fHP, fATK, fASPD, pwrMult = 1.35, 1.30, 1.05, 2.4
    elseif id == '해골 투사' or name == '해골 투사' or id == '해골기사' or name == '해골기사' then
      fHP, fATK, fASPD, pwrMult = 1.25, 1.50, 0.95, 2.4
    elseif id == 'MiniArcherMan03' or name == '장궁병' then
      fHP, fATK, fASPD, pwrMult = 1.60, 1.10, 0.90, 2.3
    elseif id == '순찰자' or name == '순찰자' then
      fHP, fATK, fASPD, pwrMult = 1.30, 1.30, 1.10, 2.3
    elseif id == '엘프 사수' or name == '엘프 사수' then
      fHP, fATK, fASPD, pwrMult = 1.20, 1.10, 1.20, 2.3
    elseif id == '해골 사수' or name == '해골 사수' then
      fHP, fATK, fASPD, pwrMult = 1.25, 1.50, 0.95, 2.3
    elseif id == '암사수' or name == '암사수' then
      fHP, fATK, fASPD, pwrMult = 1.35, 1.25, 1.10, 2.3
    elseif id == '명사수' or name == '명사수' then
      fHP, fATK, fASPD, pwrMult = 1.40, 1.30, 1.10, 2.4
    elseif id == '로빈 후드' or name == '로빈 후드' then
      fHP, fATK, fASPD, pwrMult = 1.20, 1.20, 1.20, 3.0
      usedGenericRank = "rank4_fixed"
    elseif id == '그린 섀도우' or name == '그린 섀도우' then
      fHP, fATK, fASPD, pwrMult = 1.40, 1.30, 1.00, 3.4
      usedGenericRank = "rank4_fixed"
    elseif id == '바이올' or name == '바이올' then
      fHP, fATK, fASPD, pwrMult = 1.20, 1.80, 0.70, 3.5
      usedGenericRank = "rank4_fixed"
    elseif id == '바이올렛 둠' or name == '바이올렛 둠' then
      fHP, fATK, fASPD, pwrMult = 1.20, 1.40, 1.00, 3.5
      usedGenericRank = "rank4_fixed"
    elseif sym == 'S' and (id == 'MiniSpearMan03' or name == '근위병' or asset == 'MiniSpearMan03') then
      fHP, fATK, fASPD, pwrMult = 1.60, 1.20, 0.90, 2.3
    elseif sym == 'S' and (id == '허스칼' or name == '허스칼' or asset == '허스칼') then
      fHP, fATK, fASPD, pwrMult = 1.30, 1.30, 1.10, 2.3
    elseif sym == 'S' and (id == '엘프 근위병' or name == '엘프 근위병' or asset == '엘프 근위병') then
      fHP, fATK, fASPD, pwrMult = 1.35, 1.30, 1.05, 2.3
    elseif sym == 'S' and (id == '해골 근위병' or name == '해골 근위병' or asset == '해골 근위병') then
      fHP, fATK, fASPD, pwrMult = 1.10, 1.70, 0.90, 2.3
    elseif sym == 'S' and (id == '침묵병' or name == '침묵병' or asset == '침묵병') then
      fHP, fATK, fASPD, pwrMult = 1.45, 1.30, 1.10, 2.4
    elseif sym == 'S' and (id == '엘드가드' or name == '엘드가드' or asset == '엘드가드') then
      fHP, fATK, fASPD, pwrMult = 1.50, 1.25, 1.10, 2.3
    elseif id == '엘프 현자' or name == '엘프 현자' then
      fHP, fATK, fASPD, pwrMult = 1.30, 1.30, 1.10, 3.0
    elseif id == '원시법사' or name == '원시법사' then
      fHP, fATK, fASPD, pwrMult = 1.30, 1.30, 1.10, 3.0
    elseif id == '해골 마도사' or name == '해골 마도사' then
      fHP, fATK, fASPD, pwrMult = 1.20, 1.60, 0.90, 3.0
    elseif id == '리치' or name == '리치' then
      fHP, fATK, fASPD, pwrMult = 1.20, 1.10, 0.70, 3.0
      usedGenericRank = "rank4_fixed"
    elseif id == '현자 엘프' or name == '현자 엘프' then
      fHP, fATK, fASPD, pwrMult = 1.65, 1.20, 1.10, 3.0
    elseif id == '암흑술사' or name == '암흑술사' then
      fHP, fATK, fASPD, pwrMult = 1.55, 1.30, 1.15, 3.1
    elseif id == '본메이지' or name == '본메이지' then
      fHP, fATK, fASPD, pwrMult = 1.60, 1.35, 1.10, 3.2
    elseif id == '대주술사' or name == '대주술사' then
      fHP, fATK, fASPD, pwrMult = 1.20, 1.60, 0.90, 3.0
    elseif id == '치유술사' or name == '치유술사' then
      fHP, fATK, fASPD, pwrMult = 1.40, 0.80, 0.90, 3.0
    elseif id == '루나 현자' or name == '루나 현자' then
      fHP, fATK, fASPD, pwrMult = 1.10, 1.30, 1.20, 3.5
      usedGenericRank = "rank4_fixed"
    elseif id == '안틀러' or name == '안틀러' then
      fHP, fATK, fASPD, pwrMult = 1.30, 1.60, 0.80, 3.5
      usedGenericRank = "rank4_fixed"
    elseif id == '네크로 로드' or name == '네크로 로드' then
      fHP, fATK, fASPD, pwrMult = 1.10, 1.10, 0.80, 3.5
      usedGenericRank = "rank4_fixed"
    elseif sym == 'H' and (id == '하이 엘프 기병' or name == '하이 엘프 기병' or asset == '하이 엘프 기병') then
      fHP, fATK, fASPD, pwrMult = 1.30, 1.40, 1.10, 3.0
    elseif sym == 'H' and (id == 'MiniHorseMan03' or name == '중기병' or asset == 'MiniHorseMan03') then
      fHP, fATK, fASPD, pwrMult = 1.60, 1.20, 0.90, 3.0
    elseif sym == 'H' and (id == '워베어' or name == '워베어' or asset == '워베어') then
      fHP, fATK, fASPD, pwrMult = 1.40, 1.40, 0.90, 3.0
    elseif sym == 'H' and (id == '엘프 중기병' or name == '엘프 중기병' or asset == '엘프 중기병') then
      fHP, fATK, fASPD, pwrMult = 1.20, 1.20, 1.20, 3.0
    elseif sym == 'H' and (id == '해골 중기병' or name == '해골 중기병' or asset == '해골 중기병') then
      fHP, fATK, fASPD, pwrMult = 1.20, 1.50, 0.90, 3.0
    elseif sym == 'H' and (id == '성기병' or name == '성기병' or asset == 'MiniHorseMan03_hp02') then
      fHP, fATK, fASPD, pwrMult = 1.60, 1.30, 1.10, 3.1
    elseif sym == 'H' and (id == '엘프기병' or name == '엘프기병' or asset == 'MiniHorseMan03_hp03') then
      fHP, fATK, fASPD, pwrMult = 1.55, 1.35, 1.15, 3.1
    elseif id == '검황' or name == '검황' then
      fHP, fATK, fASPD, pwrMult = 1.35, 1.30, 1.05, 3.4
    elseif id == '망령' or name == '망령' then
      fHP, fATK, fASPD, pwrMult = 0.90, 1.50, 1.10, 3.4
    elseif id == '암흑장군' or name == '암흑장군' then
      fHP, fATK, fASPD, pwrMult = 1.60, 1.50, 1.15, 3.4
    elseif id == '우드워든' or name == '우드워든' then
      fHP, fATK, fASPD, pwrMult = 1.70, 1.45, 1.10, 3.4
    elseif id == '성황' or name == '성황' then
      fHP, fATK, fASPD, pwrMult = 1.40, 1.40, 0.90, 3.4
    elseif id == '검성제' or name == '검성제' then
      fHP, fATK, fASPD, pwrMult = 1.10, 1.10, 1.30, 3.4
    elseif id == "크루세이더" or name == "크루세이더" then
      fHP, fATK, fASPD, pwrMult = 1.90, 1.20, 0.65, 3.5
      usedGenericRank = "rank4_fixed"
    elseif id == "플레어" or name == "플레어" then
      fHP, fATK, fASPD, pwrMult = 1.40, 1.50, 0.70, 3.5
      usedGenericRank = "rank4_fixed"
    elseif id == "팔라딘" or name == "팔라딘" then
      fHP, fATK, fASPD, pwrMult = 1.80, 1.10, 0.80, 3.5
      usedGenericRank = "rank4_fixed"
    elseif id == "레버넌트" or name == "레버넌트" then
      fHP, fATK, fASPD, pwrMult = 1.55, 1.50, 0.65, 3.5
      usedGenericRank = "rank4_fixed"
    elseif id == "드루이드" or name == "드루이드" then
      fHP, fATK, fASPD, pwrMult = 1.70, 1.20, 0.80, 3.5
      usedGenericRank = "rank4_fixed"
    elseif id == "바그" or name == "바그" then
      fHP, fATK, fASPD, pwrMult = 1.60, 1.40, 0.65, 3.5
      usedGenericRank = "rank4_fixed"
    elseif id == "프랑켄슈타인" or name == "프랑켄슈타인" then
      fHP, fATK, fASPD, pwrMult = 1.55, 1.35, 0.70, 3.5
      usedGenericRank = "rank4_fixed"
    elseif id == "스카우트" or name == "스카우트" then
      fHP, fATK, fASPD, pwrMult = 1.20, 1.80, 0.70, 3.5
      usedGenericRank = "rank4_fixed"
    elseif id == "암검사" or name == "암검사" then
      fHP, fATK, fASPD, pwrMult = 1.2941176471, 1.5294117647, 1.0588235294, 3.5
      usedGenericRank = "rank4_fixed"
     elseif id == "마검사" or name == "마검사" then
       fHP, fATK, fASPD, pwrMult = 1.5294117647, 1.4117647059, 1.00, 3.5
       usedGenericRank = "rank4_fixed"
    elseif id == "베일" or name == "베일" then
       fHP, fATK, fASPD, pwrMult = 1.30, 1.40, 1.00, 3.5
       usedGenericRank = "rank4_fixed"
    elseif id == "마그누스" or name == "마그누스" then
       fHP, fATK, fASPD, pwrMult = 1.70, 1.10, 0.90, 3.5
       usedGenericRank = "rank4_fixed"
    elseif id == "카오스" or name == "카오스" then
       fHP, fATK, fASPD, pwrMult = 1.60, 1.10, 1.00, 3.5
       usedGenericRank = "rank4_fixed"
    elseif id == "크러셔" or name == "크러셔" then
       fHP, fATK, fASPD, pwrMult = 1.70, 1.20, 0.80, 3.5
       usedGenericRank = "rank4_fixed"
    elseif id == "젠" or name == "젠" then
       fHP, fATK, fASPD, pwrMult = 1.60, 1.35, 0.75, 3.5
       usedGenericRank = "rank4_fixed"
    elseif id == "소울 리퍼" or name == "소울 리퍼" then
       fHP, fATK, fASPD, pwrMult = 1.20, 1.70, 0.70, 3.5
       usedGenericRank = "rank4_fixed"
    elseif id == "나이트메어" or name == "나이트메어" then
       fHP, fATK, fASPD, pwrMult = 1.35, 1.30, 1.05, 3.5
       usedGenericRank = "rank4_fixed"
    elseif id == "글로리" or name == "글로리" then
       fHP, fATK, fASPD, pwrMult = 1.10, 1.70, 0.80, 3.5
       usedGenericRank = "rank4_fixed"
    elseif id == "루시엘" or name == "루시엘" then
       fHP, fATK, fASPD, pwrMult = 1.40, 1.40, 0.90, 3.5
       usedGenericRank = "rank4_fixed"
    elseif id == "글룸" or name == "글룸" then
       fHP, fATK, fASPD, pwrMult = 1.70, 1.20, 0.80, 3.5
       usedGenericRank = "rank4_fixed"
    elseif id == "데스 나이트" or name == "데스 나이트" then
       fHP, fATK, fASPD, pwrMult = 1.20, 1.70, 0.80, 4.0
       usedGenericRank = "rank4_fixed"
    elseif id == "데스 로드" or name == "데스 로드" then
       fHP, fATK, fASPD, pwrMult = 1.40, 1.50, 0.80, 4.0
       usedGenericRank = "rank4_fixed"
      elseif id == "우르간" or name == "우르간" or id == "Urgan" or name == "Urgan" then
       -- 우르간 (철벽형): HP +60%, ATK +20%, ASPD -10%
       fHP, fATK, fASPD, pwrMult = 1.60, 1.20, 0.90, 4.0
       usedGenericRank = "rank4_fixed"
    elseif id == "그리즐" or name == "그리즐" or name == "철벽형" or name == "돌격형" or name == "기습형" then
       if name == "철벽형" or (id == "그리즐" and choiceIndex == 1) then
          fHP, fATK, fASPD, pwrMult = 1.80, 1.10, 0.80, 3.5
       elseif name == "돌격형" or (id == "그리즐" and choiceIndex == 2) then
          fHP, fATK, fASPD, pwrMult = 1.25, 1.35, 1.10, 3.5
       elseif name == "기습형" or (id == "그리즐" and choiceIndex == 3) then
          fHP, fATK, fASPD, pwrMult = 1.05, 1.45, 1.20, 3.5
       else
          fHP, fATK, fASPD, pwrMult = 1.80, 1.10, 0.80, 3.5
       end
       usedGenericRank = "rank4_fixed"
    end
  end

  return fHP, fATK, fASPD, pwrMult, usedGenericRank
end
]]--

return M
