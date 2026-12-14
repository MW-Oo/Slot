local M = {}
local SkillData = require('src.data.skill')

-- Wave messages (expandable): strings to display on coreScrollMessage overlay
-- Use UTF-8 strings; renderer will pick one randomly when triggered.
M.waveMessages = {
  -- 1 문장
  "균형이 흔들린다",
  -- 2 문장
  "흐름이 변하고 있다",
  -- 3 문장
  "새로운 회로가 열렸다",
  -- 4 문장
  "기운이 응축된다",
  -- 5 문장
  "형태가 바뀌기 시작한다",
  -- 6 문장
  "기운이 응축된다",
  -- 7 문장
  "조용한 진동이 퍼진다",
  -- 8 문장
  "빛의 결이 달라졌다",
  -- 9 문장
  "다른 층위가 감지된다",
  -- 10 문장
  "정지된 파동이 깨어난다",
  -- 세번째 문장
  "계산되지 않은 변화가 다가온다",
  -- 네번째 문장
  "고요 속에 진동이 남는다",
  -- 세번째 문장
  "공기가 흔들린다",
  -- 네번째 문장
  "새로운 패턴이 떠오른다",

}

-- Returns a random message for the given wave id (or nil if none configured)
-- For future: could vary by waveId; currently uniform random from waveMessages.
function M.getRandomWaveMessage(waveId)
  local t = M.waveMessages or {}
  if not t or #t == 0 then return nil end
  local idx = love.math.random(1, #t)
  return t[idx]
end

-- Resolve dominant upgrade axis from weighted absorb counts with tie-breakers
-- Returns one of 'hp' | 'atk' | 'aspd'
function M.resolveDominantAxis(u)
  if not u then return 'hp' end
  local hp = u.HP_count or 0
  local atk = u.ATK_count or 0
  local aspd = u.ASPD_count or 0
  -- Minimum threshold to emphasize clear preferences
  local TH = 2.0
  local candidates = {}
  if hp >= TH or (hp >= atk and hp >= aspd) then table.insert(candidates, 'hp') end
  if atk >= TH or (atk >= hp and atk >= aspd) then table.insert(candidates, 'atk') end
  if aspd >= TH or (aspd >= hp and aspd >= atk) then table.insert(candidates, 'aspd') end
  -- Deduplicate
  do
    local seen, uniq = {}, {}
    for _, k in ipairs(candidates) do
      if not seen[k] then
        seen[k] = true; table.insert(uniq, k)
      end
    end
    candidates = uniq
  end
  if #candidates == 1 then return candidates[1] end
  -- Tie-breaker 1: most recent absorb type
  local function axisOfSym(sym)
    if sym == 'W' then return 'hp' elseif sym == 'S' then return 'atk' elseif sym == 'A' then return 'aspd' end
    return nil
  end
  local lastAxis = axisOfSym(u.lastAbsorbType)
  if lastAxis then
    for _, ax in ipairs(candidates) do if ax == lastAxis then return ax end end
  end
  -- Tie-breaker 2: origin line (unit base sym)
  local originAxis = axisOfSym(u.sym)
  if originAxis then
    for _, ax in ipairs(candidates) do if ax == originAxis then return ax end end
  end
  -- Final: RNG
  local idx = love.math.random(1, #candidates)
  return candidates[idx]
end

-- Build 3-card options for Warrior based on chosen axis
-- Returns array of 3 entries: { {id=..., name=...}, ... }
function M.buildKnightOptionsForAxis(axis)
  local axisRep = {
    hp   = { id = 'MiniSwordMan03', name = '기사' },
    atk  = { id = '공허기사', name = '공허기사' },
    aspd = { id = '엘프기사', name = '엘프기사' },
  }
  local axisOthers = {
    hp   = { { id = '암기사', name = '암기사' }, { id = '성기사', name = '성기사' } },
    atk  = { { id = '화염기사', name = '화염기사' }, { id = '사신기사', name = '사신기사' } },
    aspd = { { id = '해골 투사', name = '해골 투사' }, { id = '야수기사', name = '야수기사' } },
  }
  local allPool = {
    { id = 'MiniSwordMan03', name = '기사' },
    { id = '암기사', name = '암기사' },
    { id = '성기사', name = '성기사' },
    { id = '공허기사', name = '공허기사' },
    { id = '화염기사', name = '화염기사' },
    { id = '사신기사', name = '사신기사' },
    { id = '엘프기사', name = '엘프기사' },
    { id = '해골 투사', name = '해골 투사' },
    { id = '야수기사', name = '야수기사' },
  }
  local rep = axisRep[axis] or axisRep.hp
  local others = axisOthers[axis] or axisOthers.hp
  -- slot1: fixed representative (01)
  local slot1 = rep
  -- slot2: random among the two others (02/03)
  local i2 = love.math.random(1, #others)
  local slot2 = others[i2]
  -- slot3: global random among 9, excluding duplicates
  local pool = {}
  local function notChosen(c)
    return c.id ~= slot1.id and c.id ~= slot2.id
  end
  for _, c in ipairs(allPool) do if notChosen(c) then table.insert(pool, c) end end
  local slot3 = pool[love.math.random(1, #pool)]
  return { slot1, slot2, slot3 }
end

-- Dispatcher: return 3-card options for absorber based on its sym
function M.getPromotionOptions(absorber, targetRank)
  if not absorber then return nil end
  local function applySkillIcon(option)
    if not option then return option end
    if option.skillIcon and option.skillIcon ~= '' then return option end

    local skills = SkillData.getSkillsForUnit({
      subclass = option.id,
      subclassKey = option.asset or option.id,
      subclassName = option.name,
      id = option.id,
      name = option.name,
    })

    if skills and skills[1] and skills[1].icon then
      option.skillIcon = skills[1].icon
    end
    return option
  end

  local function finalizeOptions(opts)
    for _, o in ipairs(opts) do
      applySkillIcon(o)
    end
    return opts
  end
  if absorber.sym == 'W' then
    -- Warrior rank 5: 4성(크루세이더/플레어/팔라딘/레버넌트) -> 5성 클래스 선택
    if targetRank == 5 then
      local isCrusader = (absorber.subclass == '크루세이더' or absorber.subclassName == '크루세이더' or absorber.subclassKey == '크루세이더')
      local isFlare = (absorber.subclass == '플레어' or absorber.subclassName == '플레어' or absorber.subclassKey == '플레어')
      local isPaladin = (absorber.subclass == '팔라딘' or absorber.subclassName == '팔라딘' or absorber.subclassKey == '팔라딘')
      local isRevenant = (absorber.subclass == '레버넌트' or absorber.subclassName == '레버넌트' or absorber.subclassKey == '레버넌트')
      local isBagg = (absorber.subclass == '드루이드' or absorber.subclassName == '드루이드' or absorber.subclassKey == '드루이드')
      local isScout = (absorber.subclass == '스카우트' or absorber.subclassName == '스카우트' or absorber.subclassKey == '스카우트')
      local isDarkSwordsman = (absorber.subclass == '암검사' or absorber.subclassName == '암검사' or absorber.subclassKey == '암검사')
      local isMagicSwordsman = (absorber.subclass == '마검사' or absorber.subclassName == '마검사' or absorber.subclassKey == '마검사')
      if isCrusader or isFlare or isPaladin or isRevenant then
        return finalizeOptions({
          {
            id = '베일',
            name = '베일',
            asset = '베일',
          }
        })
      elseif isBagg or isScout or isDarkSwordsman or isMagicSwordsman then
        return finalizeOptions({
          {
            id = '마그누스',
            name = '마그누스',
            asset = '마그누스',
          }
        })
      end
    end
    -- Warrior rank 4: 기사 -> 크루세이더 / 플레어, 성기사 -> 팔라딘 / 레버넌트
    if targetRank == 4 then
      local isKnight = (absorber.subclass == 'MiniSwordMan03' or absorber.subclassName == '기사' or absorber.subclassKey == 'MiniSwordMan03')
      local isHolyKnight = (absorber.subclass == '성기사' or absorber.subclassName == '성기사' or absorber.subclassKey == '성기사')
      local isElfKnight = (absorber.subclass == '엘프기사' or absorber.subclassName == '엘프기사' or absorber.subclassKey == '엘프기사')
      local isSkullKnight = (absorber.subclass == '해골 투사' or absorber.subclassName == '해골 투사' or absorber.subclassKey == '해골 투사'
        or absorber.subclass == '해골기사' or absorber.subclassName == '해골기사' or absorber.subclassKey == '해골기사')
      if isKnight then
        return finalizeOptions({
          {
            id = '크루세이더',
            name = '크루세이더',
            asset = '크루세이더',
          },
          {
            id = '플레어',
            name = '플레어',
            asset = '플레어',
          }
        })
      elseif isHolyKnight then
        return finalizeOptions({
          {
            id = '팔라딘',
            name = '팔라딘',
            asset = '팔라딘',
            skillName = '천상의 보호',
            skillDesc = '3초마다 모든 아군에게 2초간 받는 피해 20% 감소 보호막 부여'
          },
          {
            id = '레버넌트',
            name = '레버넌트',
            asset = '레버넌트',
            skillName = '심연의 복수',
            skillDesc = '공격 시 20% 확률로 준 피해의 50%만큼 광역 피해'
          }
        })
      elseif isElfKnight then
        return finalizeOptions({
          {
            id = '드루이드',
            name = '드루이드',
            asset = '드루이드',
            skillName = '바람의 상처',
            skillDesc = '공격 시 25% 확률로 대상을 관통하는 검기 발사'
          },
          {
            id = '스카우트',
            name = '스카우트',
            asset = '스카우트',
            skillName = '신속한 정찰',
            skillDesc = '공격 시마다 3초간 자신의 공격 속도 5% 증가 (최대 5중첩)'
          }
        })
      elseif isSkullKnight then
        return finalizeOptions({
          {
            id = '마검사',
            name = '마검사',
            asset = '마검사',
            skillName = '공포의 시선',
            skillDesc = '3초마다 주변 적들에게 ATK 60% 피해를 입히고 1초간 둔화시킵니다'
          },
          {
            id = '암검사',
            name = '암검사',
            asset = '암검사',
            skillName = '어둠의 침묵',
            skillDesc = '공격 시 15% 확률로 대상을 1.5초간 침묵 상태로 만듭니다'
          }
        })
      end
    end
    if targetRank == 2 then
      local isCrusader = (absorber.subclass == '크루세이더' or absorber.subclassName == '크루세이더' or absorber.subclassKey == '크루세이더')
      local isMaceSoldier = (absorber.subclass == '철퇴병' or absorber.subclassName == '철퇴병' or absorber.subclassKey == '철퇴병')
      local isFighter = (absorber.subclass == '투사' or absorber.subclassName == '투사' or absorber.subclassKey == '투사')
      local isSkullFighter = (absorber.subclass == '해골 투사' or absorber.subclassName == '해골 투사' or absorber.subclassKey == '해골 투사'
        or absorber.subclass == '해골기사' or absorber.subclassName == '해골기사' or absorber.subclassKey == '해골기사')
      return finalizeOptions({
        {
          id = isCrusader and '스펙터' or (isMaceSoldier and '엘프병사' or (isFighter and '성기사' or (isSkullFighter and '마검사' or 'MiniSwordMan02'))),
          name = isCrusader and '스펙터' or (isMaceSoldier and '엘프병사' or (isFighter and '성기사' or (isSkullFighter and '마검사' or '병사'))),
          asset = isCrusader and '스펙터' or (isMaceSoldier and '엘프병사' or (isFighter and '성기사' or (isSkullFighter and '마검사' or 'MiniSwordMan02'))),
          skillName = '승급 특성',
          skillDesc = isCrusader and '프리즘 전사 상위 승급' or (isMaceSoldier and '민첩 특화 승급' or (isFighter and '성역 수호 특화 승급' or (isSkullFighter and '공포 시선 특화 승급' or '기본 전사 상위 승급')))
        },
          {
            id = isCrusader and '스카우트' or (isMaceSoldier and '사수 병사' or (isFighter and '염투사' or (isSkullFighter and '암검사' or '해적'))),
            name = isCrusader and '스카우트' or (isMaceSoldier and '사수 병사' or (isFighter and '염투사' or (isSkullFighter and '암검사' or '해적'))),
            asset = isCrusader and '스카우트' or (isMaceSoldier and '사수 병사' or (isFighter and '염투사' or (isSkullFighter and '암검사' or '해적'))),
            skillName = isCrusader and '승급 특성' or (isMaceSoldier and '승급 특성' or (isFighter and '승급 특성' or (isSkullFighter and '승급 특성' or '칼날 파동'))),
            skillDesc = isCrusader and '정찰 특화 승급' or (isMaceSoldier and '자연 특화 승급' or (isFighter and '화염 수호 특화 승급' or (isSkullFighter and '침묵 오라 특화 승급' or '4초마다 공격력 100%를 최대 2명에게 파동 타격')))
          }
      })
    end
    -- Soldier -> rank 3: only 기사
    if absorber.subclass == 'MiniSwordMan02' or absorber.subclassName == '병사' or absorber.subclassKey == 'MiniSwordMan02' then
      return finalizeOptions({
        {
          id = 'MiniSwordMan03',
          name = '기사',
          asset = 'MiniSwordMan03',
          skillName = '반격 태세',
          skillDesc = '4초마다 1.5초간 모든 피해를 막고 공격한 적에게 피해 반사'
        }
      })
    end
    -- 해적 -> rank 3: only 해적왕
    if absorber.subclass == '해적' or absorber.subclassName == '해적' or absorber.subclassKey == '해적' then
      return finalizeOptions({
        {
          id = '해적왕',
          name = '해적왕',
          asset = '해적왕',
          skillName = '폭풍의 칼날',
          skillDesc = '전방으로 ATK 130% 폭풍의 칼날을 날려 최대 3명 피해'
        }
      })
    end
    -- 엘프병사 -> rank 3: only 엘프기사
    if absorber.subclass == '엘프병사' or absorber.subclassName == '엘프병사' or absorber.subclassKey == '엘프병사' then
      return finalizeOptions({
        {
          id = '엘프기사',
          name = '엘프기사',
          asset = '엘프기사',
          skillName = '질풍 연격',
          skillDesc = '1.5초마다 ATK 110% 연속 베기'
        }
      })
    end
    -- 사수 병사 -> rank 3: only 바그
    if absorber.subclass == '사수 병사' or absorber.subclassName == '사수 병사' or absorber.subclassKey == '사수 병사' then
      return finalizeOptions({
        {
          id = '바그',
          name = '바그',
          asset = '바그',
          skillName = '자연의 맹세',
          skillDesc = '자연의 힘으로 각성한 상위 승급'
        }
      })
    end
    -- 성기사 -> rank 3: only 오딘
    if absorber.subclass == '성기사' or absorber.subclassName == '성기사' or absorber.subclassKey == '성기사' then
      return finalizeOptions({
        {
          id = '오딘',
          name = '오딘',
          asset = '오딘',
          skillName = '신성 강림',
          skillDesc = '신격에 각성한 단일 상위 승급'
        }
      })
    end
    -- 염투사 -> rank 3: only 플레어
    if absorber.subclass == '염투사' or absorber.subclassName == '염투사' or absorber.subclassKey == '염투사' then
      return finalizeOptions({
        {
          id = '플레어',
          name = '플레어',
          asset = '플레어',
          skillName = '화염 각성',
          skillDesc = '화염의 힘으로 각성한 단일 상위 승급'
        }
      })
    end
    -- 마검사 -> rank 3: only 게이즈
    if absorber.subclass == '마검사' or absorber.subclassName == '마검사' or absorber.subclassKey == '마검사' then
      return finalizeOptions({
        {
          id = '게이즈',
          name = '게이즈',
          asset = '게이즈',
          skillName = '심연의 응시',
          skillDesc = '심연의 눈을 뜬 단일 상위 승급'
        }
      })
    end
    -- 암검사 -> rank 3: only 마그누스
    if absorber.subclass == '암검사' or absorber.subclassName == '암검사' or absorber.subclassKey == '암검사' then
      return finalizeOptions({
        {
          id = '마그누스',
          name = '마그누스',
          asset = '마그누스',
          skillName = '심연의 군주',
          skillDesc = '어둠의 힘을 완성한 단일 상위 승급'
        }
      })
    end
    -- 스펙터 -> rank 3: only 베일
    if absorber.subclass == '스펙터' or absorber.subclassName == '스펙터' or absorber.subclassKey == '스펙터' then
      return finalizeOptions({
        {
          id = '베일',
          name = '베일',
          asset = '베일',
          skillName = '공허 잠행',
          skillDesc = '공허에 잠식된 단일 상위 승급'
        }
      })
    end
    -- 스카우트 -> rank 3: only 라이스
    if absorber.subclass == '스카우트' or absorber.subclassName == '스카우트' or absorber.subclassKey == '스카우트' then
      return finalizeOptions({
        {
          id = '라이스',
          name = '라이스',
          asset = '라이스',
          skillName = '공허 돌진',
          skillDesc = '공허의 검격으로 각성한 단일 상위 승급'
        }
      })
    end
    -- Default Warrior 3★ options
    local slot1 = {
      id = 'MiniSwordMan03',
      name = '기사',
      asset = 'MiniSwordMan03',
      skillName = '반격 태세',
      skillDesc = '4초마다 1.5초간 모든 피해를 막고 공격한 적에게 피해 반사'
    }
    local others = {
      { id = '암기사', name = '암기사', asset = '암기사', skillName = '암영 흡혈', skillDesc = '다음 공격 피해의 25% 회복 (재사용 2초)' },
      { id = '성기사', name = '성기사', asset = '성기사', skillName = '성스러운 회복', skillDesc = '1초마다 최저 체력 아군 HP 2% 회복' },
    }
    local i2 = love.math.random(1, #others)
    local slot2 = others[i2]
    local slot3 = others[(i2 == 1) and 2 or 1]
    return finalizeOptions({ slot1, slot2, slot3 })
  elseif absorber.sym == 'A' then
    if targetRank == 2 then
      local isScout = (absorber.subclass == '정찰병' or absorber.subclassName == '정찰병' or absorber.subclassKey == '정찰병')
      if isScout then
        return finalizeOptions({
          {
            id = '엘프 궁수',
            name = '엘프 궁수',
            asset = '엘프 궁수',
            skillName = '승급 특성',
            skillDesc = '자연의 기운을 깃든 정찰병 상위 승급'
          },
          {
            id = '레인저',
            name = '레인저',
            asset = '레인저',
            skillName = '승급 특성',
            skillDesc = '빠른 연사력을 지닌 정찰병 상위 승급'
          }
        })
      end
      return finalizeOptions({
        {
          id = 'MiniArcherMan02',
          name = '석궁수',
          asset = 'MiniArcherMan02',
          skillName = '멀티샷',
          skillDesc = '2개의 화살로 최대 2명에게 각 80% 피해'
        },
        {
          id = '순찰자',
          name = '순찰자',
          asset = '순찰자',
          skillName = '정밀 사격',
          skillDesc = '적의 약점을 노려 ATK 180% 피해'
        }
      })
    end
    if targetRank == 3 then
      local isCrossbowman = (absorber.subclass == 'MiniArcherMan02' or absorber.subclassName == '석궁수' or absorber.subclassKey == 'MiniArcherMan02')
      local isPatroller = (absorber.subclass == '순찰자' or absorber.subclassName == '순찰자' or absorber.subclassKey == '순찰자')
      local isElfArcher = (absorber.subclass == '엘프궁수' or absorber.subclassName == '엘프궁수' or absorber.subclassKey == '엘프궁수' or absorber.subclass == '엘프 궁수' or absorber.subclassName == '엘프 궁수' or absorber.subclassKey == '엘프 궁수')
      local isRanger = (absorber.subclass == '레인저' or absorber.subclassName == '레인저' or absorber.subclassKey == '레인저')
      if isCrossbowman then
        return finalizeOptions({
          {
            id = 'MiniArcherMan03',
            name = '장궁병',
            asset = 'MiniArcherMan03',
            skillName = '트리플샷',
            skillDesc = '3개의 화살로 최대 3명에게 각 100% 피해'
          }
        })
      end
      if isPatroller then
        return finalizeOptions({
          {
            id = '명사수',
            name = '명사수',
            asset = '명사수',
            skillName = '정밀 사격',
            skillDesc = '적의 약점을 노려 공격력의 180% 피해'
          }
        })
      end
      if isElfArcher then
        return finalizeOptions({
          { id='하이 엘프', name='하이 엘프', asset='하이 엘프' },
        })
      end
      if isRanger then
        return finalizeOptions({
          { id='데드아이', name='데드아이', asset='데드아이' },
        })
      end
    end
    if targetRank == 4 then
      local isLongbowman = (absorber.subclass == 'MiniArcherMan03' or absorber.subclassName == '장궁병' or absorber.subclassKey == 'MiniArcherMan03')
      local isSkilledArcher = (absorber.subclass == '순찰자' or absorber.subclassName == '순찰자' or absorber.subclassKey == '순찰자')
      local isElfSharpshooter = (absorber.subclass == '엘프 사수' or absorber.subclassName == '엘프 사수' or absorber.subclassKey == '엘프 사수')
      local isSkullSharpshooter = (absorber.subclass == '해골 사수' or absorber.subclassName == '해골 사수' or absorber.subclassKey == '해골 사수')
      if isLongbowman or isSkilledArcher then
        return finalizeOptions({
          {
            id = '로빈 후드',
            name = '로빈 후드',
            asset = '로빈 후드'
          }
        })
      elseif isElfSharpshooter or isSkullSharpshooter then
        return finalizeOptions({
          {
            id = '바이올',
            name = '바이올',
            asset = '바이올'
          }
        })
      end
    end
    if targetRank == 5 then
      local isRobinHood = (absorber.subclass == '로빈 후드' or absorber.subclassName == '로빈 후드' or absorber.subclassKey == '로빈 후드')
      local isViolet = (absorber.subclass == '바이올' or absorber.subclassName == '바이올' or absorber.subclassKey == '바이올')
      if isRobinHood then
        return finalizeOptions({
          {
            id = '그린 섀도우',
            name = '그린 섀도우',
            asset = '그린 섀도우'
          }
        })
      end
      if isViolet then
        return finalizeOptions({
          {
            id = '바이올렛 둠',
            name = '바이올렛 둠',
            asset = '바이올렛 둠'
          }
        })
      end
    end
    -- Archer 3★ options: 장궁병 + 명사수
    local function buildArcherOptionsForAxis(axis)
      local slot1 = { id='MiniArcherMan03', name='장궁병', asset='MiniArcherMan03' }
      local slot2 = { id='명사수', name='명사수', asset='명사수', skillName='헤드샷', skillDesc='약해진 적을 노려 강한 한 발을 발사' }
      return { slot1, slot2 }
    end
    local axis = M.resolveDominantAxis(absorber)
    return finalizeOptions(buildArcherOptionsForAxis(axis))
  elseif absorber.sym == 'D' then
    if targetRank == 2 then
      -- D 심볼 고급 1성 드루이드 → 2성: 클래스 승급, 1번째 옵션 엔트
      local advGrade = absorber.grade
      if type(advGrade) == 'string' then advGrade = advGrade:lower() end
      local isDruidAdv = (absorber.subclass == '드루이드' or absorber.subclassName == '드루이드' or absorber.subclassKey == '드루이드')
          and advGrade == 'advanced'
      if isDruidAdv then
        -- 선택지 2개: 자연(엔트) / 빅터(02AdvancePrinceMan_02)
        return finalizeOptions({
          {
            id = '엔트',
            name = '엔트',
            asset = '엔트',
            skillName = '숲의 각성',
            skillDesc = '고대 수목의 힘으로 결투사의 형태를 완성합니다.'
          },
          {
            id = '빅터',
            name = '빅터',
            asset = '빅터',
            skillName = '피의 각성',
            skillDesc = '칼 끝에서 피가 타오르는 결투사로 각성합니다.'
          }
        })
      end
      return finalizeOptions({
        {
          id = '황제',
          name = '황제',
          asset = '황제',
          skillName = '승급 특성',
          skillDesc = '기본 결투사 상위 승급'
        },
        {
          id = '베테랑',
          name = '베테랑',
          asset = '베테랑',
          skillName = '승급 특성',
          skillDesc = '기본 결투사 분기 승급'
        }
      })
    end
    if targetRank == 3 then
      local isEmperor = (absorber.subclass == '황제' or absorber.subclassName == '황제' or absorber.subclassKey == '황제')
      if isEmperor then
        return finalizeOptions({
          {
            id = '검황',
            name = '검황',
            asset = '검황',
          }
        })
      end
      local isVeteran = (absorber.subclass == '베테랑' or absorber.subclassName == '베테랑' or absorber.subclassKey == '베테랑')
      if isVeteran then
        return finalizeOptions({
          {
            id = '장군',
            name = '장군',
            asset = '장군',
          }
        })
      end
      -- D 심볼: 엔트(고급 2성) → 엔트로드만
      local isEnt = (absorber.subclass == '엔트' or absorber.subclassName == '엔트' or absorber.subclassKey == '엔트')
      if isEnt then
        return finalizeOptions({
          {
            id = '엔트로드',
            name = '엔트로드',
            asset = '엔트로드',
            skillName = '숲주의 계승',
            skillDesc = '고대 수목의 정수를 이어받은 최종 분기입니다.'
          }
        })
      end
      -- D 심볼: 빅터(고급 2성) → 프랑켄슈타인만
      local isVictor = (absorber.subclass == '빅터' or absorber.subclassName == '빅터' or absorber.subclassKey == '빅터')
      if isVictor then
        return finalizeOptions({
          {
            id = '프랑켄슈타인',
            name = '프랑켄슈타인',
            asset = '프랑켄슈타인',
            skillName = '인조 각성',
            skillDesc = '금단의 힘으로 완성된 괴물 보디입니다.'
          }
        })
      end
      -- D 심볼: 드루이드(고급 1성 잔류, D 심볼) → 바그
      local isDruidLine = (absorber.subclass == '드루이드' or absorber.subclassName == '드루이드' or absorber.subclassKey == '드루이드')
      if isDruidLine then
        return finalizeOptions({
          {
            id = '바그',
            name = '바그',
            asset = '바그',
            skillName = '자연의 맹세',
            skillDesc = '자연의 힘으로 각성한 상위 승급'
          }
        })
      end
      local isPirateKing = (absorber.subclass == '해적왕' or absorber.subclassName == '해적왕' or absorber.subclassKey == '해적왕')
      if isPirateKing then
        return finalizeOptions({
          {
            id = '검황',
            name = '검황',
            asset = '검황',
          },
          {
            id = '망령',
            name = '망령',
            asset = '망령',
          }
        })
      end
    end
    if targetRank == 5 then
      local isGlory = (absorber.subclass == '글로리' or absorber.subclassName == '글로리' or absorber.subclassKey == '글로리')
      local isGloom = (absorber.subclass == '글룸' or absorber.subclassName == '글룸' or absorber.subclassKey == '글룸')
      if isGlory then
        return finalizeOptions({
          {
            id = '루시엘',
            name = '루시엘',
            asset = '루시엘',
          }
        })
      end
      if isGloom then
        return finalizeOptions({
          {
            id = '카오스',
            name = '카오스',
            asset = '카오스',
          }
        })
      end
    end
    if targetRank == 4 then
      local isHolyEmperor = (absorber.subclass == '성황' or absorber.subclassName == '성황' or absorber.subclassKey == '성황')
      local isSwordEmperor = (absorber.subclass == '검성제' or absorber.subclassName == '검성제' or absorber.subclassKey == '검성제')
      local isWarlord = (absorber.subclass == '검황' or absorber.subclassName == '검황' or absorber.subclassKey == '검황')
      local isWraith = (absorber.subclass == '망령' or absorber.subclassName == '망령' or absorber.subclassKey == '망령')
      if isHolyEmperor or isSwordEmperor then
        return finalizeOptions({
          {
            id = '글로리',
            name = '글로리',
            asset = '글로리',
          }
        })
      end
      if isWarlord or isWraith then
        return finalizeOptions({
          {
            id = '글룸',
            name = '글룸',
            asset = '글룸',
          }
        })
      end
    end
    -- Duelist 3★ options
    -- HP axis: Warlord (검황) / Darklord (암흑장군)
    local axis = M.resolveDominantAxis(absorber)
    
    local warlord = {
      id = '검황',
      name = '검황',
      asset = '검황'
    }
    local darklord = {
      id = '암흑장군',
      name = '암흑장군',
      asset = '암흑장군',
      skillName = '어둠의 구체',
      skillDesc = '4초마다, 구체로 적 최대 3명에게 ATK 120% 피해를 주고 1초간 스턴.'
    }
    local woodwarden = {
      id = '우드워든',
      name = '우드워든',
      asset = '우드워든',
      skillName = '뿌리 일격',
      skillDesc = '4초마다, 지면에서 뿌리가 튀어나와 적 최대 3명에게 ATK 140% 피해.'
    }
    
    -- Always offer both options regardless of axis
    local slots = { warlord, darklord, woodwarden }
    local pick = love.math.random(1, #slots)
    local third = slots[pick]
    -- Ensure unique 3 options if possible, but here we have 3 distinct ones now.
    -- If we want to show all 3, we can just return them.
    return finalizeOptions({ warlord, darklord, woodwarden })
  elseif absorber.sym == 'S' then
    if targetRank == 5 then
      local isCrusher = (absorber.subclass == '크러셔' or absorber.subclassName == '크러셔' or absorber.subclassKey == '크러셔')
      local isSoulReaper = (absorber.subclass == '소울 리퍼' or absorber.subclassName == '소울 리퍼' or absorber.subclassKey == '소울 리퍼')

      if isCrusher then
        return finalizeOptions({
          {
            id = '젠',
            name = '젠',
            asset = '젠',
          }
        })
      end
      if isSoulReaper then
        return finalizeOptions({
          {
            id = '나이트메어',
            name = '나이트메어',
            asset = '나이트메어',
          }
        })
      end
    end
    if targetRank == 2 then
      local isInfantry = (absorber.subclass == '보병' or absorber.subclassName == '보병' or absorber.subclassKey == '보병')
      if isInfantry then
        return finalizeOptions({
          {
            id = '엘프 보병',
            name = '엘프 보병',
            asset = '엘프 보병',
            skillName = '승급 특성',
            skillDesc = '정예 엘프 보병으로 승급'
          },
          {
            id = '바이킹',
            name = '바이킹',
            asset = '바이킹',
            skillName = '승급 특성',
            skillDesc = '강인한 전사로 승급'
          }
        })
      end
      return finalizeOptions({
        {
          id = 'MiniSpearMan02',
          name = '창위병',
          asset = 'MiniSpearMan02',
          skillName = '승급 특성',
          skillDesc = '기본 창병 상위 승급'
        },
        {
          id = '약탈자',
          name = '약탈자',
          asset = '약탈자',
          skillName = '승급 특성',
          skillDesc = '약탈 특화 승급'
        }
      })
    end
    if targetRank == 4 then
      local isRoyalGuard = (absorber.subclass == 'MiniSpearMan03' or absorber.subclassName == '근위병' or absorber.subclassKey == 'MiniSpearMan03')
      local isHuskarl = (absorber.subclass == '허스칼' or absorber.subclassName == '허스칼' or absorber.subclassKey == '허스칼')
      local isElfRoyalGuard = (absorber.subclass == '엘프 근위병' or absorber.subclassName == '엘프 근위병' or absorber.subclassKey == '엘프 근위병')
      local isSkeletonRoyalGuard = (absorber.subclass == '해골 근위병' or absorber.subclassName == '해골 근위병' or absorber.subclassKey == '해골 근위병')
      if isRoyalGuard or isHuskarl then
        return finalizeOptions({
          {
            id = '크러셔',
            name = '크러셔',
            asset = '크러셔',
          }
        })
      elseif isElfRoyalGuard or isSkeletonRoyalGuard then
        return finalizeOptions({
          {
            id = '소울 리퍼',
            name = '소울 리퍼',
            asset = '소울 리퍼',
          }
        })
      end
    end
    if targetRank == 3 then
      local isSpearGuard = (absorber.subclass == 'MiniSpearMan02' or absorber.subclassName == '창위병' or absorber.subclassKey == 'MiniSpearMan02')
      local isRaider = (absorber.subclass == '약탈자' or absorber.subclassName == '약탈자' or absorber.subclassKey == '약탈자')
      local isElfInfantry = (absorber.subclass == '엘프 보병' or absorber.subclassName == '엘프 보병' or absorber.subclassKey == '엘프 보병')
      local isViking = (absorber.subclass == '바이킹' or absorber.subclassName == '바이킹' or absorber.subclassKey == '바이킹')
      local isElfSpear = (absorber.subclass == '엘프창병' or absorber.subclassName == '엘프창병' or absorber.subclassKey == '엘프창병')
      if isElfInfantry then
        return finalizeOptions({
          {
            id = '하이 엘프 보병',
            name = '하이 엘프 보병',
            asset = '하이 엘프 보병',
            skillName = '승급 특성',
            skillDesc = '하이 엘프 보병으로 승급'
          }
        })
      end
      if isViking then
        return finalizeOptions({
          {
            id = '바바리안',
            name = '바바리안',
            asset = '바바리안',
            skillName = '승급 특성',
            skillDesc = '바바리안으로 승급'
          }
        })
      end
      if isSpearGuard then
        return finalizeOptions({
          {
            id = 'MiniSpearMan03',
            name = '근위병',
            asset = 'MiniSpearMan03',
            skillName = '결벽의 방진',
            skillDesc = '2초마다 1초간 받는 피해 -40%. 해당 시간 피격 시 즉시 반격 (ATK 50%)'
          }
        })
      end
      if isRaider then
        return finalizeOptions({
          {
            id = '무법자',
            name = '무법자',
            asset = '무법자',
            skillName = '승급 특성',
            skillDesc = '무법자 특화 승급'
          }
        })
      end
      if isElfSpear then
        return finalizeOptions({
          { id = '엘프 근위병', name = '엘프 근위병', asset = '엘프 근위병' },
          { id = '해골 근위병', name = '해골 근위병', asset = '해골 근위병' },
        })
      end
    end
    -- Spear 3★ options: 근위병 / 허스칼
    local royalGuard = {
      id = 'MiniSpearMan03',
      name = '근위병',
      asset = 'MiniSpearMan03',
      skillName = '결벽의 방진',
      skillDesc =
      '2초마다 1초간 받는 피해 -40%. 해당 시간 피격 시 즉시 반격 (ATK 50%)'
    }
    local huskarl = {
      id = '허스칼',
      name = '허스칼',
      asset = '허스칼',
      skillName = '승급 특성',
      skillDesc = '상위 창병 승급'
    }
    return finalizeOptions({ royalGuard, huskarl })
  elseif absorber.sym == 'M' then
    if targetRank == 2 then
      local isMadosa = (absorber.subclass == '마도사' or absorber.subclassName == '마도사' or absorber.subclassKey == '마도사')
      if isMadosa then
        return finalizeOptions({
          {
            id = '엘프법사',
            name = '엘프법사',
            asset = '엘프법사',
            skillName = '승급 특성',
            skillDesc = '엘프 마법사 상위 승급'
          },
          {
            id = '야생법사',
            name = '야생법사',
            asset = '야생법사',
            skillName = '마력 구체',
            skillDesc = '4초마다 마력 구체를 발사해 최대 3명의 적에게 ATK 110% 피해'
          },
        })
      end
      return finalizeOptions({
        {
          id = '주술사',
          name = '주술사',
          asset = '주술사',
          skillName = '마력 구체',
          skillDesc = '4초마다 마력 구체를 발사해 최대 3명의 적에게 ATK 110% 피해'
        },
        {
          id = '치유술사',
          name = '치유술사',
          asset = '치유술사',
          skillName = '치유의 장',
          skillDesc = '치유의 장을 생성해, 3초 동안 범위 내 체력이 가장 낮은 아군 2명의 체력을 5%씩 회복'
        }
      })
    end
    if targetRank == 3 then
      local isShaman = (absorber.subclass == '주술사' or absorber.subclassName == '주술사' or absorber.subclassKey == '주술사')
      if isShaman then
        return finalizeOptions({
          {
            id = '대주술사',
            name = '대주술사',
            asset = '대주술사',
            skillName = '승급 특성',
            skillDesc = '대주술사 승급'
          }
        })
      end
        local isHealer = (absorber.subclass == '치유술사' or absorber.subclassName == '치유술사' or absorber.subclassKey == '치유술사')
        if isHealer then
          return finalizeOptions({
            {
              id = '대사제',
              name = '대사제',
              asset = '대사제',
              skillName = '치유 성역',
              skillDesc = '치유 성역을 생성해, 3초 동안 범위 내 체력이 가장 낮은 아군 3명의 체력을 7%씩 회복'
            }
          })
        end
      -- 고급 2★ 야생법사: 3★ 승급 시 클래스 선택 — 원시법사만
      local isWildMage = (absorber.subclass == '야생법사' or absorber.subclassName == '야생법사' or absorber.subclassKey == '야생법사')
      if isWildMage then
        return finalizeOptions({
          {
            id = '원시법사',
            name = '원시법사',
            asset = '원시법사',
            skillName = '승급 특성',
            skillDesc = '원시법사 승급'
          },
        })
      end
      -- 고급 2★ 엘프법사(마도사 분기): 3★ 승급 시 클래스 선택 — 엘프 현자만
      local isElfMageLaw = (absorber.subclass == '엘프법사' or absorber.subclassName == '엘프법사' or absorber.subclassKey == '엘프법사')
      if isElfMageLaw then
        return finalizeOptions({
          {
            id = '엘프 현자',
            name = '엘프 현자',
            asset = '엘프 현자',
            skillName = '승급 특성',
            skillDesc = '엘프 현자 승급'
          },
        })
      end
      local isElfMageShaman = (absorber.subclass == '엘프 주술사' or absorber.subclassName == '엘프 주술사' or absorber.subclassKey == '엘프 주술사')
      if isElfMageShaman then
        return finalizeOptions({
          {
            id = '엘프 현자',
            name = '엘프 현자',
            asset = '엘프 현자',
            skillName = '승급 특성',
            skillDesc = '엘프 현자 승급'
          },
          {
            id = '해골 마도사',
            name = '해골 마도사',
            asset = '해골 마도사',
            skillName = '승급 특성',
            skillDesc = '해골 마도사 승급'
          }
        })
      end
    end
    if targetRank == 4 then
      local isArchMage = (absorber.subclass == '대주술사' or absorber.subclassName == '대주술사' or absorber.subclassKey == '대주술사')
      local isHealer = (absorber.subclass == '치유술사' or absorber.subclassName == '치유술사' or absorber.subclassKey == '치유술사')
      local isElfSage = (absorber.subclass == '엘프 현자' or absorber.subclassName == '엘프 현자' or absorber.subclassKey == '엘프 현자')
      local isSkeletonMage = (absorber.subclass == '해골 마도사' or absorber.subclassName == '해골 마도사' or absorber.subclassKey == '해골 마도사')
      local isPrimitiveMage = (absorber.subclass == '원시법사' or absorber.subclassName == '원시법사' or absorber.subclassKey == '원시법사')
      if isElfSage or isSkeletonMage or isPrimitiveMage then
        return finalizeOptions({
          {
            id = '리치',
            name = '리치',
            asset = '리치',
            skillName = '승급 특성',
            skillDesc = '리치 승급'
          }
        })
      end
      if isArchMage or isHealer then
        return finalizeOptions({
          {
            id = '루나 현자',
            name = '루나 현자',
            asset = '루나 현자',
            skillName = '승급 특성',
            skillDesc = '루나 현자 승급'
          }
        })
      end
    end
    if targetRank == 5 then
      local isLunaSage = (absorber.subclass == '루나 현자' or absorber.subclassName == '루나 현자' or absorber.subclassKey == '루나 현자')
      local isLich = (absorber.subclass == '리치' or absorber.subclassName == '리치' or absorber.subclassKey == '리치')
      if isLunaSage then
        return finalizeOptions({
          {
            id = '안틀러',
            name = '안틀러',
            asset = '안틀러',
            skillName = '승급 특성',
            skillDesc = '안틀러 승급'
          }
        })
      end
      if isLich then
        return finalizeOptions({
          {
            id = '네크로 로드',
            name = '네크로 로드',
            asset = '네크로 로드',
            skillName = '승급 특성',
            skillDesc = '네크로 로드 승급'
          }
        })
      end
    end
    -- Mage 3★ options (현자 엘프 업글): Spirit Blessing 4초 주기 3초 지속
    local axis = M.resolveDominantAxis(absorber)
    if axis == 'hp' then
      local slot1 = { id='현자 엘프', name='현자 엘프', asset='현자 엘프', skillName='정령의 축복', skillDesc='4초마다 아군 중 ATK 가장 높은 유닛 1명에게 3초간 ATK +30%' }
      local hpOthers = {
        { id='암흑술사', name='암흑술사', asset='암흑술사', skillName='어둠의 탄환', skillDesc='3초마다 ATK 170% 강화된 어둠의 탄환 발사' },
        { id='본메이지', name='본메이지', asset='본메이지', skillName='부패의 저주', skillDesc='4초마다 적 1명에게 3초간 부패의 저주 (받는 피해 +20%)' },
      }
      local allPool = {
        { id='현자 엘프', name='현자 엘프', asset='현자 엘프', skillName='정령의 축복', skillDesc='4초마다 아군 중 ATK 가장 높은 유닛 1명에게 3초간 ATK +30%' },
        { id='암흑술사', name='암흑술사', asset='암흑술사', skillName='어둠의 탄환', skillDesc='3초마다 ATK 170% 강화된 어둠의 탄환 발사' },
        { id='본메이지', name='본메이지', asset='본메이지', skillName='부패의 저주', skillDesc='4초마다 적 1명에게 3초간 부패의 저주 (받는 피해 +20%)' },
      }
      local i2 = love.math.random(1,#hpOthers)
      local slot2 = hpOthers[i2]
      local pool = {}
      local function notChosen(c) return c.id ~= slot1.id and c.id ~= slot2.id end
      for _,c in ipairs(allPool) do if notChosen(c) then table.insert(pool,c) end end
      local slot3 = pool[love.math.random(1,#pool)]
      return finalizeOptions({ slot1, slot2, slot3 })
    else
      local rep = { id='현자 엘프', name='현자 엘프', asset='현자 엘프', skillName='정령의 축복', skillDesc='4초마다 아군 중 ATK 가장 높은 유닛 1명에게 3초간 ATK +30%' }
      local alternates = {
        { id='암흑술사', name='암흑술사', asset='암흑술사', skillName='어둠의 탄환', skillDesc='3초마다 ATK 170% 강화된 어둠의 탄환 발사' },
        { id='본메이지', name='본메이지', asset='본메이지', skillName='부패의 저주', skillDesc='4초마다 적 1명에게 3초간 부패의 저주 (받는 피해 +20%)' },
      }
      local i2 = love.math.random(1,#alternates)
      local slot2 = alternates[i2]
      local pool2 = {}
      for i,c in ipairs(alternates) do if i ~= i2 then table.insert(pool2,c) end end
      local slot3 = pool2[love.math.random(1,#pool2)]
      return finalizeOptions({ rep, slot2, slot3 })
    end
  elseif absorber.sym == 'H' then
    if targetRank == 2 then
      local isIronCavalry = (absorber.subclass == '철기병'
        or absorber.subclassName == '철기병'
        or absorber.subclassKey == '철기병'
        or tostring(absorber.grade or '') == 'advanced')
      if isIronCavalry then
        return finalizeOptions({
          {
            id = '엘프 기병',
            name = '엘프 기병',
            asset = '엘프 기병',
            skillName = '승급 특성',
            skillDesc = '엘프 기병으로 승급'
          },
          {
            id = '야만 기병',
            name = '야만 기병',
            asset = '야만 기병',
            skillName = '승급 특성',
            skillDesc = '야만 기병으로 승급'
          }
        })
      end
      return finalizeOptions({
        {
          id = '돌격병',
          name = '돌격병',
          asset = '돌격병',
          skillName = '승급 특성',
          skillDesc = '기본 기병 상위 승급'
        },
        {
          id = '도끼 기병',
          name = '도끼 기병',
          asset = '도끼 기병',
          skillName = '승급 특성',
          skillDesc = '도끼 기병으로 승급'
        }
      })
    end
    if targetRank == 3 then
      local isChargeCavalry = (absorber.subclass == '돌격병' or absorber.subclassName == '돌격병' or absorber.subclassKey == '돌격병')
      local isElfCavalry = (absorber.subclass == '엘프 기병' or absorber.subclassName == '엘프 기병' or absorber.subclassKey == '엘프 기병')
      local isBarbarianCavalry = (absorber.subclass == '야만 기병' or absorber.subclassName == '야만 기병' or absorber.subclassKey == '야만 기병')
      local isAxeCavalry = (absorber.subclass == '도끼 기병' or absorber.subclassName == '도끼 기병' or absorber.subclassKey == '도끼 기병')
      if isChargeCavalry then
        return finalizeOptions({
          {
            id = 'MiniHorseMan03',
            name = '중기병',
            asset = 'MiniHorseMan03'
          }
        })
      end
      if isAxeCavalry then
        return finalizeOptions({
          {
            id = '무법 기병',
            name = '무법 기병',
            asset = '무법 기병',
            skillName = '승급 특성',
            skillDesc = '무법 기병으로 승급'
          }
        })
      end
      if isBarbarianCavalry then
        return finalizeOptions({
          {
            id = '광폭 기병',
            name = '광폭 기병',
            asset = '광폭 기병',
            skillName = '승급 특성',
            skillDesc = '광폭 기병으로 승급'
          }
        })
      end
      if isElfCavalry then
        return finalizeOptions({
          {
            id = '하이 엘프 기병',
            name = '하이 엘프 기병',
            asset = '하이 엘프 기병',
            skillName = '승급 특성',
            skillDesc = '하이 엘프 기병으로 승급'
          }
        })
      end
    end

    if targetRank == 4 then
      local isHighElfCavalry = (absorber.subclass == '하이 엘프 기병' or absorber.subclassName == '하이 엘프 기병' or absorber.subclassKey == '하이 엘프 기병')
      local isRampageCavalry = (absorber.subclass == '광폭 기병' or absorber.subclassName == '광폭 기병' or absorber.subclassKey == '광폭 기병')
      if isHighElfCavalry or isRampageCavalry then
        return finalizeOptions({
          {
            id = '그리즐',
            name = '그리즐',
            asset = '그리즐'
          }
        })
      end

      local isHeavy = (absorber.subclass == 'MiniHorseMan03' or absorber.subclassName == '중기병' or absorber.subclassKey == 'MiniHorseMan03' or absorber.subclassKey == '중기병')
      local isWarbear = (absorber.subclass == '워베어' or absorber.subclassName == '워베어' or absorber.subclassKey == '워베어')
      if isHeavy or isWarbear then
        return finalizeOptions({
          {
            id = '그리즐',
            name = '그리즐',
            asset = '그리즐'
          }
        })
      end

      local isSkeletonHeavy = (absorber.subclass == '해골 중기병' or absorber.subclassName == '해골 중기병' or absorber.subclassKey == '해골 중기병')
      local isElfHeavy = (absorber.subclass == '엘프 중기병' or absorber.subclassName == '엘프 중기병' or absorber.subclassKey == '엘프 중기병')
      if isSkeletonHeavy or isElfHeavy then
        return finalizeOptions({
          {
            id = '데스 나이트',
            name = '데스 나이트',
            asset = '데스 나이트'
          }
        })
      end
    end

    if targetRank == 5 then
      local isDeathKnight = (absorber.subclass == '데스 나이트' or absorber.subclassName == '데스 나이트' or absorber.subclassKey == '데스 나이트' or absorber.subclass == 'Death Knight')
      local isGrizzle = (absorber.subclass == '그리즐' or absorber.subclassName == '그리즐' or absorber.subclassKey == '그리즐' or absorber.subclass == 'Grizzle')
      if isGrizzle then
        return finalizeOptions({
          {
            id = '우르간',
            name = '우르간',
            asset = '우르간'
          }
        })
      end
      if isDeathKnight then
        return finalizeOptions({
          {
            id = '데스 로드',
            name = '데스 로드',
            asset = '데스 로드'
          }
        })
      end
    end

    -- Cavalry 3★ options: 중기병 / 워베어
    local opt1 = {
      id = 'MiniHorseMan03',
      name = '중기병',
      asset = 'MiniHorseMan03'
    }
    local opt2 = {
      id = '워베어',
      name = '워베어',
      asset = '워베어'
    }

    return finalizeOptions({ opt1, opt2 })
  end
  return finalizeOptions({
    { id = 'C1', name = '클래스 A' },
    { id = 'C2', name = '클래스 B' },
    { id = 'C3', name = '클래스 C' },
  })
end

return M
