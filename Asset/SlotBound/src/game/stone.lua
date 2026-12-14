local M = {}

-- Stone definition registry
M.defs = {
  {
    id = '01',
    key = 'OriginStone',
    name = '근원 스톤 (Origin Stone)',
    icon = 'src/sprites/icons/stoneicon/01Origin Stone.png',
    -- 획득 퀘스트 리스트: 하 난이도 1, 2, 6, 11 중 하나가 선택됨
    questRequirements = {
      difficulty = '하',
      questNumbers = {1, 2, 6, 11}
    },
    -- Glow FX color for slot machine aura (like absorb mode) when stone is active
    glowColor = {0.35, 0.75, 1.0, 1.0}, -- sky-blue aura
    effect = {
      type = 'unit_spawn_probability',
      probabilities = {
        normal = 0.60,
        advanced = 0.30,
        rare = 0.085,
        legendary = 0.01,
        prism = 0.005
      }
    },
    desc = '유닛 스폰 확률이 변경됩니다: 일반 60%, 고급 30%, 희귀 8.5%, 전설 1%, 프리즘 0.5%'
  },
  {
    id = '08',
    key = 'MileStone',
    name = '마일 스톤 (MileStone)',
    icon = 'src/sprites/icons/stoneicon/08Milestone.png',
    -- 획득 퀘스트 리스트: 중 난이도 전체
    questRequirements = {
      difficulty = '중',
      questNumbers = {13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23}
    },
    glowColor = {0.8, 0.8, 0.8, 1.0}, -- silver/white aura
    effect = {
      type = 'unit_spawn_probability',
      probabilities = {
        normal = 0.50,
        advanced = 0.35,
        rare = 0.135,
        legendary = 0.01,
        prism = 0.005
      }
    },
    desc = '유닛 스폰 확률이 변경됩니다: 일반 50%, 고급 35%, 희귀 13.5%, 전설 1%, 프리즘 0.5%'
  },
  {
    id = '14',
    key = 'BlessingStone',
    name = '축복 스톤 (Blessing Stone)',
    icon = 'src/sprites/icons/stoneicon/14Blessing Stone.png',
    -- 획득 퀘스트 리스트: 상 난이도 전체
    questRequirements = {
      difficulty = '상',
      questNumbers = {24, 25, 26, 27, 28}
    },
    glowColor = {1.0, 0.84, 0.0, 1.0}, -- gold aura
    effect = {
      type = 'unit_spawn_probability',
      probabilities = {
        normal = 0.40,
        advanced = 0.40,
        rare = 0.165,
        legendary = 0.03,
        prism = 0.005
      }
    },
    desc = '유닛 스폰 확률이 변경됩니다: 일반 40%, 고급 40%, 희귀 16.5%, 전설 3%, 프리즘 0.5%'
  },
}

-- Returns all stone definitions
function M.getAll()
  return M.defs
end

-- Returns a stone by its key or id
function M.get(keyOrId)
  for _, def in ipairs(M.defs) do
    if def.id == keyOrId or def.key == keyOrId then
      return def
    end
  end
  return nil
end

-- Selects a random quest number from the requirement list for a given stone.
-- If 'state' is provided, only quests whose appearanceCondition(state) returns true are eligible.
function M.getRandomQuestNumber(stoneKey, state)
  local def = M.get(stoneKey)
  if def and def.questRequirements then
    local qs = def.questRequirements.questNumbers
    if qs and #qs > 0 then
      -- Filter by appearanceCondition when state is available
      if state then
        local questMod = require('src.game.quest')
        local diff = def.questRequirements.difficulty
        local quests = questMod.byDifficulty[diff]
        if quests then
          local eligible = {}
          for _, qn in ipairs(qs) do
            for _, q in ipairs(quests) do
              if q.number == qn then
                if not q.appearanceCondition or q.appearanceCondition(state) then
                  eligible[#eligible + 1] = qn
                end
                break
              end
            end
          end
          if #eligible > 0 then
            return eligible[love.math.random(#eligible)]
          end
          -- Fallback: if no quest is eligible, pick from all (graceful degradation)
        end
      end
      return qs[love.math.random(#qs)]
    end
  end
  return nil
end

-- Returns the quest definition for a stone's selected quest number
function M.getQuestDef(stoneKey, questNumber)
  local def = M.get(stoneKey)
  if not def or not def.questRequirements then return nil end

  local questMod = require('src.game.quest')
  local diff = def.questRequirements.difficulty
  local quests = questMod.byDifficulty[diff]
  if not quests then return nil end

  for _, q in ipairs(quests) do
    if q.number == questNumber then
      return q
    end
  end
  return nil
end

-- Applies stone effects to unit spawn probabilities
-- If the stone has a 'unit_spawn_probability' effect, it returns those probabilities.
-- Otherwise, it returns the default probabilities.
function M.applySpawnEffect(stoneKey, defaultProbs)
  local def = M.get(stoneKey)
  if def and def.effect and def.effect.type == 'unit_spawn_probability' then
    return def.effect.probabilities
  end
  return defaultProbs
end

return M
