local M = {}

local function makeQuest(def)
  local quest = {
    number = def.number,
    id = def.id,
    name = def.name,
    description = def.description,
    difficulty = def.difficulty,
    objectiveType = def.objectiveType,
    target = def.target,
    appearanceCondition = def.appearanceCondition,
    current = 0,
    completed = false,
  }

  function quest:getProgressText()
    return string.format('%d/%d', self.current, self.target)
  end

  function quest:isAvailable(state)
    if not self.appearanceCondition then return true end
    return self.appearanceCondition(state)
  end

  function quest:resetRoundProgress()
    self.current = 0
    self.completed = false
  end

  function quest:addProgress(value)
    if self.completed then return end
    local addValue = value or 1
    self.current = math.min(self.target, self.current + addValue)
    self.completed = (self.current >= self.target)
  end

  function quest:setProgress(value)
    if self.completed then return end
    self.current = math.min(self.target, value)
    self.completed = (self.current >= self.target)
  end

  return quest
end

M.byDifficulty = {
  ["하"] = {
    makeQuest({
      number = 1,
      id = 'spin_6_in_one_round',
      name = '한 라운드에 스핀 6회 사용',
      description = '한 라운드에서 슬롯머신 스핀을 6번 할시',
      difficulty = '하',
      objectiveType = 'round_spin_count',
      target = 6,
      appearanceCondition = nil, -- 없음
    }),
    makeQuest({
      number = 2,
      id = 'spin_20_total',
      name = '슬롯머신 총 20회 스핀',
      description = '슬롯머신의 스핀을 총 20번 할시',
      difficulty = '하',
      objectiveType = 'total_spin_count',
      target = 20,
      appearanceCondition = function(state)
        if state and state.activeQuests then
          for _, qNum in pairs(state.activeQuests) do
            if qNum == 13 or qNum == 24 then
              return false
            end
          end
        end
        return true
      end,
    }),
    makeQuest({
      number = 3,
      id = 'essence_15_total',
      name = '정수 15 이상 달성',
      description = '보유 정수가 15개 이상을 달성할 경우',
      difficulty = '하',
      objectiveType = 'essence_count',
      target = 15,
      appearanceCondition = function(state) return (state.essence or 0) <= 5 end,
    }),
    makeQuest({
      number = 4,
      id = 'same_unit_4',
      name = '동일 유닛 4명 소유',
      description = '똑같은 종류의 심볼의 유닛이 4명이나 그 이상을 보유시',
      difficulty = '하',
      objectiveType = 'same_unit_count',
      target = 4,
      appearanceCondition = function(state) return (state.maxSameCount or 0) <= 3 end,
    }),
    makeQuest({
      number = 5,
      id = 'unique_unit_4',
      name = '서로 다른 4종 유닛 소유',
      description = '다른 종류 심볼의 유닛이 4명이나 그 이상을 보유시',
      difficulty = '하',
      objectiveType = 'unique_unit_count',
      target = 4,
      appearanceCondition = function(state) return (state.uniqueCount or 0) <= 3 end,
    }),
    makeQuest({
      number = 6,
      id = 'absorb_5',
      name = '흡수 5회 달성',
      description = '흡수를 5회나 그 이상 달성시',
      difficulty = '하',
      objectiveType = 'total_absorb_count',
      target = 5,
      appearanceCondition = function(state) return (state.wave or 1) >= 1 and (state.wave or 1) <= 10 end,
    }),
    makeQuest({
      number = 7,
      id = '3_units_absorbed_once',
      name = '3명의 유닛에 각각 흡수 1회 이상',
      description = '3명의 유닛에 각각 흡수를 1회 혹은 그 이상을 할시',
      difficulty = '하',
      objectiveType = 'units_with_absorb_count',
      target = 3,
      appearanceCondition = nil, -- 없음
    }),
    makeQuest({
      number = 8,
      id = 'unit_with_3_imprints',
      name = '각인 3개 이상 장착 유닛 보유',
      description = '각인을 3개 이상 장착한 유닛을 보유시',
      difficulty = '하',
      objectiveType = 'max_imprint_count',
      target = 1,
      appearanceCondition = function(state) return (state.maxImprintCount or 0) < 2 end,
    }),
    makeQuest({
      number = 9,
      id = 'rank_up_to_2',
      name = '1성 유닛을 2성까지 성장',
      description = '2성으로 승급된 유닛 보유시',
      difficulty = '하',
      objectiveType = 'max_rank_count',
      target = 1,
      appearanceCondition = function(state) return (state.wave or 1) >= 1 and (state.wave or 1) <= 10 end,
    }),
    makeQuest({
      number = 10,
      id = 'wave_death_limit_1',
      name = '한 웨이브간 전투에서 1명 이하 사망',
      description = '전투시 1명 이하로 사망 했을 경우',
      difficulty = '하',
      objectiveType = 'wave_deaths_le_1',
      target = 1,
      appearanceCondition = function(state) return (state.wave or 1) > 10 end,
    }),
    makeQuest({
      number = 11,
      id = 'win_with_last_unit',
      name = '마지막 유닛 1명 남은채로 승리',
      description = '전투시 1명만 남은채로 승리시',
      difficulty = '하',
      objectiveType = 'win_with_one_survivor',
      target = 1,
      target = 1,
      appearanceCondition = function(state) return (state.wave or 1) >= 3 end,
    }),
    makeQuest({
      number = 12,
      id = 'absorb_3_unique_symbols',
      name = '서로 다른 3종의 유닛을 1명의 유닛에게 흡수',
      description = '종류가 다른 심볼의 3명의 유닛들 1명의 유닛에게 흡수시',
      difficulty = '하',
      objectiveType = 'absorber_unique_symbols_3',
      target = 1,
      appearanceCondition = nil, -- 없음
    }),
  },
  ["중"] = {
    makeQuest({
      number = 13,
      id = 'spin_35_total',
      name = '슬롯머신 35회 스핀',
      description = '슬롯머신의 스핀을 총 35번 할시',
      difficulty = '중',
      objectiveType = 'total_spin_count',
      target = 35,
      appearanceCondition = function(state)
        if state and state.activeQuests then
          for _, qNum in pairs(state.activeQuests) do
            if qNum == 2 or qNum == 24 then
              return false
            end
          end
        end
        return true
      end,
    }),
    makeQuest({
      number = 14,
      id = 'normal_units_only_5_waves',
      name = '5 웨이브 동안 일반 유닛만 사용',
      description = '5웨이브 동안 일반 유닛만 사용 할 시',
      difficulty = '중',
      objectiveType = 'normal_units_only_waves',
      target = 5,
      appearanceCondition = function(state)
        return state and (state.wave or 1) == 1
      end,
    }),
    makeQuest({
      number = 15,
      id = 'no_absorb_5_waves',
      name = '흡수 없이 5 웨이브 생존',
      description = '5 웨이브 동안 흡수를 안할시',
      difficulty = '중',
      objectiveType = 'no_absorb_waves',
      target = 5,
      appearanceCondition = nil, -- 없음
    }),
    makeQuest({
      number = 16,
      id = 'no_nudge_5_waves',
      name = '5 웨이브 동안 넛지 미사용',
      description = '5 웨이브 동안 넛지를 안 사용할시',
      difficulty = '중',
      objectiveType = 'no_nudge_waves',
      target = 5,
      appearanceCondition = function(state)
        local upgradeMod = require('src.ui.upgrade')
        if upgradeMod.getNudgeEnabled then
          return upgradeMod.getNudgeEnabled()
        end
        return false
      end,
    }),
    makeQuest({
      number = 17,
      id = 'advanced_promotion',
      name = '고급 이상 유닛만 흡수하여 유닛 승급',
      description = '고급 이상 유닛만 흡수하여 승급시',
      difficulty = '중',
      objectiveType = 'advanced_promotion',
      target = 1,
      appearanceCondition = nil, -- 없음
    }),
    makeQuest({
      number = 18,
      id = 'no_shop_5_waves',
      name = '5 웨이브 동안 상점 미사용',
      description = '5 웨이브 동안 상점 미사용시',
      difficulty = '중',
      objectiveType = 'no_shop_waves',
      target = 5,
      appearanceCondition = function(state)
        return (state.wave or 1) > 3
      end,
    }),
    makeQuest({
      number = 19,
      id = 'no_item_5_waves',
      name = '5 웨이브 동안 아이템 미사용',
      description = '5 웨이브 동안 아이템 미사용시',
      difficulty = '중',
      objectiveType = 'no_item_waves',
      target = 5,
      appearanceCondition = function(state)
        local ui = state.ui
        if ui and ui._legacyPurchased then
          for _, item in ipairs(ui._legacyPurchased) do
            if item.cooldownSec and item.cooldownSec > 0 then
              return true
            end
          end
        end
        return false
      end,
    }),
    makeQuest({
      number = 20,
      id = 'ranged_units_only',
      name = '원거리 유닛만 유지',
      description = '전장에 원거리 유닛만 있을 경우',
      difficulty = '중',
      objectiveType = 'ranged_units_only',
      target = 1,
      appearanceCondition = function(state)
        local bf = state.battlefield
        if bf and bf.rosterUnits then
          for _, a in ipairs(bf.rosterUnits) do
            local role = a.role or (a.base and a.base.role)
            local dist = a.distance or (a.base and a.base.distance) or 0
            local isRanged = (role == 'archer') or (role == 'mage') or (dist >= 100)
            if not isRanged then
              return true
            end
          end
        end
        return false
      end,
    }),
    makeQuest({
      number = 21,
      id = 'win_with_5_or_fewer_units',
      name = '유닛 5명 이하로 승리',
      description = '유닛 5명 이하로 승리시',
      difficulty = '중',
      objectiveType = 'win_with_5_or_fewer_units',
      target = 1,
      appearanceCondition = function(state)
        return (state.wave or 1) > 5
      end,
    }),
    makeQuest({
      number = 22,
      id = 'clutch_win',
      name = '전투 시작 직전 스핀으로 당첨 만들기',
      description = '웨이브 카운터 전투 시작 2초전에 슬롯머신 스핀 돌렸는데 당첨될시',
      difficulty = '중',
      objectiveType = 'clutch_win',
      target = 1,
      appearanceCondition = nil, -- 없음
    }),
    makeQuest({
      number = 23,
      id = 'reach_wave_10_no_3_star',
      name = '3성 유닛 없이 10 웨이브 도달',
      description = '3성 유닛 없이 10 웨이브 도달시',
      difficulty = '중',
      objectiveType = 'reach_wave_10_no_3_star',
      target = 10,
      appearanceCondition = function(state)
        return state and (state.wave or 1) == 1
      end,
    }),
  },
  ["상"] = {
    makeQuest({
      number = 24,
      id = 'spin_60_total',
      name = '슬롯머신 60회 스핀',
      description = '슬롯머신의 스핀을 총 60번 할시',
      difficulty = '상',
      objectiveType = 'total_spin_count',
      target = 60,
      appearanceCondition = function(state)
        if state and state.activeQuests then
          for _, qNum in pairs(state.activeQuests) do
            if qNum == 2 or qNum == 13 then
              return false
            end
          end
        end
        return true
      end,
    }),
    makeQuest({
      number = 25,
      id = 'win_with_1_hp',
      name = '체력 1 로 웨이브 승리',
      description = '체력이 1인 상태로 웨이브를 승리하거나 체력을 1만 남기고 웨이브 승리시',
      difficulty = '상',
      objectiveType = 'win_with_1_hp',
      target = 1,
      appearanceCondition = nil, -- 없음
    }),
    makeQuest({
      number = 26,
      id = 'normal_units_only_judgement',
      name = '일반 유닛만으로 심판 웨이브 클리어',
      description = '일반 희귀도 유닛만으로 심판 웨이브 클리어시',
      difficulty = '상',
      objectiveType = 'normal_units_only_judgement',
      target = 1,
      appearanceCondition = function(state)
        return state and (state.wave or 1) == 1
      end,
    }),
    makeQuest({
      number = 27,
      id = 'win_with_one_4_star',
      name = '4성 이상 유닛 1명만으로 웨이브 승리',
      description = '전장에 4성 이상 유닛 1명만으로 웨이브 승리시',
      difficulty = '상',
      objectiveType = 'win_with_one_4_star',
      target = 1,
      appearanceCondition = function(state)
        if not state or (state.wave or 1) > 15 then return false end
        local bf = state.battlefield
        if bf and bf.rosterUnits then
          for _, u in ipairs(bf.rosterUnits) do
            if (u.rank or 1) >= 4 then
              return true
            end
          end
        end
        return false
      end,
    }),
    makeQuest({
      number = 28,
      id = 'win_with_3_or_fewer_units',
      name = '유닛 3명 이하로 승리',
      description = '유닛 3명 이하로 승리시',
      difficulty = '상',
      objectiveType = 'win_with_3_or_fewer_units',
      target = 1,
      appearanceCondition = function(state)
        return (state.wave or 1) > 5
      end,
    }),
  },
}

M.roundSpinQuest = M.byDifficulty["하"][1]

function M.onRoundStart()
  for _, questList in pairs(M.byDifficulty) do
    for _, quest in ipairs(questList) do
      if quest.objectiveType == 'round_spin_count' then
        quest:resetRoundProgress()
      end
    end
  end
end

function M.resetAllProgress()
  for _, questList in pairs(M.byDifficulty) do
    for _, quest in ipairs(questList) do
      quest:resetRoundProgress()
    end
  end
end

function M.onSpinUsed(spinCount)
  local added = spinCount or 1
  for _, questList in pairs(M.byDifficulty) do
    for _, quest in ipairs(questList) do
      if quest.objectiveType == 'round_spin_count' or quest.objectiveType == 'total_spin_count' then
        quest:addProgress(added)
      end
    end
  end
end

function M.onEssenceChange(count)
  for _, questList in pairs(M.byDifficulty) do
    for _, quest in ipairs(questList) do
      if quest.objectiveType == 'essence_count' then
        quest:setProgress(count)
      end
    end
  end
end

function M.onUnitsChange(maxSameCount)
  for _, questList in pairs(M.byDifficulty) do
    for _, quest in ipairs(questList) do
      if quest.objectiveType == 'same_unit_count' then
        quest:setProgress(maxSameCount)
      end
    end
  end
end

function M.onUniqueUnitsChange(uniqueCount)
  for _, questList in pairs(M.byDifficulty) do
    for _, quest in ipairs(questList) do
      if quest.objectiveType == 'unique_unit_count' then
        quest:setProgress(uniqueCount)
      end
    end
  end
end

function M.onNudgeUsed()
  for _, questList in pairs(M.byDifficulty) do
    for _, quest in ipairs(questList) do
      if quest.objectiveType == 'no_nudge_waves' then
        quest:setProgress(0)
      end
    end
  end
end

function M.onShopUsed()
  for _, questList in pairs(M.byDifficulty) do
    for _, quest in ipairs(questList) do
      if quest.objectiveType == 'no_shop_waves' then
        quest:setProgress(0)
      end
    end
  end
end

function M.onItemUsed()
  for _, questList in pairs(M.byDifficulty) do
    for _, quest in ipairs(questList) do
      if quest.objectiveType == 'no_item_waves' then
        quest:setProgress(0)
      end
    end
  end
end

function M.onClutchWin()
  for _, questList in pairs(M.byDifficulty) do
    for _, quest in ipairs(questList) do
      if quest.objectiveType == 'clutch_win' then
        quest:setProgress(1)
      end
    end
  end
end

function M.onRosterCompositionChange(hasMelee, hasRanged)
  for _, questList in pairs(M.byDifficulty) do
    for _, quest in ipairs(questList) do
      if quest.objectiveType == 'ranged_units_only' then
        if hasRanged and not hasMelee then
          quest:setProgress(1)
        else
          quest:setProgress(0)
        end
      end
    end
  end
end

function M.onAbsorb()
  for _, questList in pairs(M.byDifficulty) do
    for _, quest in ipairs(questList) do
      if quest.objectiveType == 'total_absorb_count' then
        quest:addProgress(1)
      elseif quest.objectiveType == 'no_absorb_waves' then
        quest:setProgress(0)
      end
    end
  end
end

function M.onAdvancedPromotion()
  for _, questList in pairs(M.byDifficulty) do
    for _, quest in ipairs(questList) do
      if quest.objectiveType == 'advanced_promotion' then
        quest:addProgress(1)
      end
    end
  end
end

function M.onRosterAbsorbChange(unitsWithAbsorbCount)
  for _, questList in pairs(M.byDifficulty) do
    for _, quest in ipairs(questList) do
      if quest.objectiveType == 'units_with_absorb_count' then
        quest:setProgress(unitsWithAbsorbCount)
      end
    end
  end
end

function M.onWaveEnd(summary)
  local deaths = (summary and summary.allyDeaths) or 0
  local survivors = (summary and summary.survivors) or 0
  local victory = (summary and summary.victory) == true
  local usedOnlyNormalUnits = (summary and summary.usedOnlyNormalUnits) == true
  for _, questList in pairs(M.byDifficulty) do
    for _, quest in ipairs(questList) do
      if quest.objectiveType == 'wave_deaths_le_1' then
        -- Condition: deaths <= 1 (and usually victory is implied or preferred)
        if victory and deaths <= 1 then
          quest:setProgress(1)
        end
      elseif quest.objectiveType == 'win_with_one_survivor' then
        -- Condition: exactly 1 survivor left at win
        if victory and survivors == 1 then
          quest:setProgress(1)
        end
      elseif quest.objectiveType == 'win_with_1_hp' then
        if victory and summary and summary.basehp == 1 then
          quest:setProgress(1)
        end
      elseif quest.objectiveType == 'normal_units_only_judgement' then
        if victory and summary and summary.waveId and (summary.waveId % 10 == 5) and usedOnlyNormalUnits then
          quest:setProgress(1)
        end
      elseif quest.objectiveType == 'win_with_one_4_star' then
        if victory and summary and summary.rosterCount == 1 and summary.maxRank and summary.maxRank >= 4 then
          quest:setProgress(1)
        end
      elseif quest.objectiveType == 'win_with_3_or_fewer_units' then
        if victory and summary and summary.rosterCount and summary.rosterCount <= 3 then
          quest:setProgress(1)
        end
      elseif quest.objectiveType == 'normal_units_only_waves' then
        if victory then
          if usedOnlyNormalUnits then
            quest:addProgress(1)
          else
            quest:setProgress(0)
          end
        end
      elseif quest.objectiveType == 'no_absorb_waves' then
        if victory then
          quest:addProgress(1)
        end
      elseif quest.objectiveType == 'no_nudge_waves' then
        if victory then
          quest:addProgress(1)
        end
      elseif quest.objectiveType == 'no_shop_waves' then
        if victory then
          quest:addProgress(1)
        end
      elseif quest.objectiveType == 'no_item_waves' then
        if victory then
          quest:addProgress(1)
        end
      elseif quest.objectiveType == 'ranged_only' then
        if victory and summary.hasRanged and not summary.hasMelee then
          quest:setProgress(1)
        end
      elseif quest.objectiveType == 'win_with_5_or_fewer_units' then
        if victory and (summary.rosterCount or 0) <= 5 then
          quest:setProgress(1)
        end
      elseif quest.objectiveType == 'reach_wave_10_no_3_star' then
        if victory then
          if (summary.maxRank or 0) < 3 then
            quest:setProgress(summary.waveId or 0)
          else
            quest:setProgress(0)
          end
        end
      end
    end
  end
end

function M.onMaxImprintsChange(maxImprints)
  for _, questList in pairs(M.byDifficulty) do
    for _, quest in ipairs(questList) do
      if quest.objectiveType == 'max_imprint_count' then
        if maxImprints >= 3 then
          quest:setProgress(1)
        else
          quest:setProgress(0)
        end
      end
    end
  end
end

function M.onMaxRankChange(maxRank)
  for _, questList in pairs(M.byDifficulty) do
    for _, quest in ipairs(questList) do
      if quest.objectiveType == 'max_rank_count' then
        if maxRank >= 2 then
          quest:setProgress(1)
        else
          quest:setProgress(0)
        end
      end
    end
  end
end

function M.onMaxAbsorbedUniqueSymbolsChange(maxUnique)
  for _, questList in pairs(M.byDifficulty) do
    for _, quest in ipairs(questList) do
      if quest.objectiveType == 'absorber_unique_symbols_3' then
        if maxUnique >= 3 then
          quest:setProgress(1)
        else
          quest:setProgress(0)
        end
      end
    end
  end
end

return M
