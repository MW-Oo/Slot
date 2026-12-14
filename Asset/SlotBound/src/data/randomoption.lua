local M = {}

M.catalog = {
  {
    id = "01",
    name = "전투 본능",
    rarity = "common",
    effect = "{atk.png} +6~10%",
    source = "Spawn",
    icon = "src/sprites/icons/randomoption/01attackup.png",
    variants = {
      { value = "+6%", chance = 0.40 },
      { value = "+7%", chance = 0.25 },
      { value = "+8%", chance = 0.18 },
      { value = "+9%", chance = 0.12 },
      { value = "+10%", chance = 0.05 },
    },
  },
  {
    id = "02",
    name = "생존 본능",
    rarity = "common",
    effect = "{hp.png} +8~12%",
    source = "Spawn",
    icon = "src/sprites/icons/randomoption/02hpup.png",
    variants = {
      { value = "+8%", chance = 0.40 },
      { value = "+9%", chance = 0.25 },
      { value = "+10%", chance = 0.18 },
      { value = "+11%", chance = 0.12 },
      { value = "+12%", chance = 0.05 },
    },
  },
  {
    id = "03",
    name = "반사 신경",
    rarity = "common",
    effect = "{aspd.png} +4~8%",
    source = "Spawn",
    icon = "src/sprites/icons/randomoption/03aspdup.png",
    variants = {
      { value = "+4%", chance = 0.40 },
      { value = "+5%", chance = 0.25 },
      { value = "+6%", chance = 0.18 },
      { value = "+7%", chance = 0.12 },
      { value = "+8%", chance = 0.05 },
    },
  },  {
    id = "04",
    name = "개시 일격",
    rarity = "common",
    effect = "첫 공격 피해 {atk.png} +25~45%",
    source = "Both",
    icon = "src/sprites/icons/randomoption/04firsthit.png",
    variants = {
      { value = "+25%", chance = 0.40 },
      { value = "+30%", chance = 0.25 },
      { value = "+35%", chance = 0.18 },
      { value = "+40%", chance = 0.12 },
      { value = "+45%", chance = 0.05 },
    },
  },
  {
    id = "05",
    name = "마무리 일격",
    rarity = "common",
    effect = "마지막 적 피해 {atk.png} +15~35%",
    source = "Both",
    icon = "src/sprites/icons/randomoption/05lasthit.png",
    variants = {
      { value = "+15%", chance = 0.40 },
      { value = "+20%", chance = 0.25 },
      { value = "+25%", chance = 0.18 },
      { value = "+30%", chance = 0.12 },
      { value = "+35%", chance = 0.05 },
    },
  },
  {
    id = "06",
    name = "배수진",
    rarity = "rare",
    effect = "체력 50% 이하 시 {atk.png} +20~40%",
    source = "Both",
    icon = "src/sprites/icons/randomoption/06lowhp.png",
    variants = {
      { value = "+20%", chance = 0.40 },
      { value = "+25%", chance = 0.25 },
      { value = "+30%", chance = 0.18 },
      { value = "+35%", chance = 0.12 },
      { value = "+40%", chance = 0.05 },
    },
  },
  {
    id = "07",
    name = "불굴",
    rarity = "common",
    effect = "사망시 {hp.png} 1로 한번 생존",
    source = "Both",
    icon = "src/sprites/icons/randomoption/07survive.png",
    variants = {
      { value = "1회", chance = 1.0 },
    },
  },
  {
    id = "08",
    name = "광기",
    rarity = "rare",
    effect = "{atk.png} +18~32% / 받는 피해 +10~18%",
    source = "Both",
    icon = "src/sprites/icons/randomoption/08berserk.png",
    variants = {
      { value = "+18%", dmgTaken = "+10%", chance = 0.40 },
      { value = "+22%", dmgTaken = "+12%", chance = 0.25 },
      { value = "+26%", dmgTaken = "+14%", chance = 0.18 },
      { value = "+29%", dmgTaken = "+16%", chance = 0.12 },
      { value = "+32%", dmgTaken = "+18%", chance = 0.05 },
    },
  },
  {
    id = "09",
    name = "피의 사투",
    rarity = "rare",
    effect = "잃은 체력 비례 {atk.png} 최대 +30~62%",
    source = "Both",
    icon = "src/sprites/icons/randomoption/09bloodrage.png",
    variants = {
      { value = "+30%", chance = 0.40 },
      { value = "+38%", chance = 0.25 },
      { value = "+46%", chance = 0.18 },
      { value = "+54%", chance = 0.12 },
      { value = "+62%", chance = 0.05 },
    },
  },
  {
    id = "10",
    name = "정수 가속",
    rarity = "rare",
    effect = "보유 정수 1개당 {aspd.png} +0.4~0.8%",
    source = "Both",
    icon = "src/sprites/icons/randomoption/10jungsuaspd.png",
    variants = {
      { value = "+0.4%", chance = 0.40 },
      { value = "+0.5%", chance = 0.25 },
      { value = "+0.6%", chance = 0.18 },
      { value = "+0.7%", chance = 0.12 },
      { value = "+0.8%", chance = 0.05 },
    },
  },
  {
    id = "11",
    name = "혈전",
    rarity = "rare",
    effect = "쓰러진 아군 1명당 {atk.png} +4~8%",
    source = "Both",
    icon = "src/sprites/icons/randomoption/11allydeath.png",
    variants = {
      { value = "+4%", chance = 0.40 },
      { value = "+5%", chance = 0.25 },
      { value = "+6%", chance = 0.18 },
      { value = "+7%", chance = 0.12 },
      { value = "+8%", chance = 0.05 },
    },
  },
  {
    id = "12",
    name = "도시락",
    rarity = "common",
    effect = "흡수될 시 흡수 LV +1~5",
    source = "Spawn",
    icon = "src/sprites/icons/randomoption/12concentrate.png",
    permittedGrades = { normal = true, advanced = true, rare = true },
    variants = {
      { value = "+1", chance = 0.40 },
      { value = "+2", chance = 0.25 },
      { value = "+3", chance = 0.18 },
      { value = "+4", chance = 0.12 },
      { value = "+5", chance = 0.05 },
    },
  },
  {
    id = "13",
    name = "황금알",
    rarity = "common",
    effect = "흡수될 시 {essence.png} +1~5",
    source = "Spawn",
    icon = "src/sprites/icons/randomoption/13jungsu.png",
    permittedGrades = { normal = true, advanced = true, rare = true },
    variants = {
      { value = "+1", chance = 0.40 },
      { value = "+2", chance = 0.25 },
      { value = "+3", chance = 0.18 },
      { value = "+4", chance = 0.12 },
      { value = "+5", chance = 0.05 },
    },
  },
  {
    id = "14",
    name = "통솔력",
    rarity = "legend",
    effect = "최대 유닛수에 해당 유닛 미적용",
    source = "Promotion",
    icon = "src/sprites/icons/randomoption/14slotsplus.png",
    variants = {
      { value = "적용", chance = 1.0 },
    },
  },
  {
    id = "15",
    name = "VIP 패스",
    rarity = "legend",
    effect = "매 라운드 첫 스핀 비용 -20%",
    source = "Promotion",
    icon = "src/sprites/icons/randomoption/15spinbonus.png",
    variants = {
      { value = "-20%", chance = 1.0 },
    },
  },
  {
    id = "16",
    name = "단골 손님",
    rarity = "rare",
    effect = "웨이브 생존 시 다음 상점 리롤 무료",
    source = "Promotion",
    icon = "src/sprites/icons/randomoption/16shopregular.png",
    variants = {
      { value = "무료", chance = 1.0 },
    },
  },
  {
    id = "17",
    name = "환경 적응",
    rarity = "rare",
    effect = "{dist.png} / {spd.png} +15%",
    source = "Promotion",
    icon = "src/sprites/icons/randomoption/17terrain.png",
    variants = {
      { value = "+15%", chance = 1.0 },
    },
  },
  {
    id = "18",
    name = "비상금",
    rarity = "common",
    effect = "흡수될 시 {gold.png} +50~250",
    source = "Spawn",
    icon = "src/sprites/icons/randomoption/18gold.png",
    permittedGrades = { normal = true, advanced = true, rare = true },
    variants = {
      { value = "+50", chance = 0.40 },
      { value = "+75", chance = 0.25 },
      { value = "+100", chance = 0.18 },
      { value = "+150", chance = 0.12 },
      { value = "+250", chance = 0.05 },
    },
  },
  {
    id = "19",
    name = "피해 복구",
    rarity = "rare",
    effect = "웨이브 패배시, 피해를 1만큼 회복",
    source = "Promotion",
    icon = "src/sprites/icons/randomoption/19health.png",
    variants = {
      { value = "+1", chance = 1.0 },
    },
  },
  {
    id = "20",
    name = "결전의 날",
    rarity = "legend",
    effect = "심판 웨이브 전투시 {atk.png} +30~50%",
    source = "Both",
    icon = "src/sprites/icons/randomoption/20judgementprep.png",
    variants = {
      { value = "+30%", chance = 0.40 },
      { value = "+35%", chance = 0.25 },
      { value = "+40%", chance = 0.18 },
      { value = "+45%", chance = 0.12 },
      { value = "+50%", chance = 0.05 },
    },
  },
  {
    id = "21",
    name = "보스 슬레이어",
    rarity = "legend",
    effect = "보스 웨이브 전투시 {atk.png} +30~50%",
    source = "Both",
    icon = "src/sprites/icons/randomoption/21bossprep.png",
    variants = {
      { value = "+30%", chance = 0.40 },
      { value = "+35%", chance = 0.25 },
      { value = "+40%", chance = 0.18 },
      { value = "+45%", chance = 0.12 },
      { value = "+50%", chance = 0.05 },
    },
  },
  {
    id = "22",
    name = "축적된 풍요",
    rarity = "rare",
    effect = "{essence.png} 10개 이상 보유 시, 웨이브 종료마다 {gold.png} +30~50",
    source = "Promotion",
    icon = "src/sprites/icons/randomoption/22savings.png",
    variants = {
      { value = "+30", chance = 0.40 },
      { value = "+35", chance = 0.25 },
      { value = "+40", chance = 0.18 },
      { value = "+45", chance = 0.12 },
      { value = "+50", chance = 0.05 },
    },
  },
}

local function getRng(rng)
  if rng then return rng end
  if love and love.math and love.math.random then
    return love.math.random
  end
  return math.random
end

local function pickWeighted(items, rng)
  if not items or #items == 0 then return nil end
  local total = 0
  for _, it in ipairs(items) do
    local w = tonumber(it.chance or it.weight) or 1
    if w > 0 then total = total + w end
  end
  if total <= 0 then return items[1] end
  local r = getRng(rng)() * total
  for _, it in ipairs(items) do
    local w = tonumber(it.chance or it.weight) or 1
    if w > 0 then
      r = r - w
      if r <= 0 then return it end
    end
  end
  return items[1]
end

local function pickByRarity(pool, rng, targetRank)
  if not pool or #pool == 0 then return nil end

  local rarityWeights = {
    common = 70,
    rare = 25,
    legend = 5
  }

  if targetRank == 2 then
    rarityWeights = { common = 60, rare = 38, legend = 2 }
  elseif targetRank == 3 then
    rarityWeights = { common = 40, rare = 50, legend = 10 }
  elseif targetRank == 4 then
    rarityWeights = { common = 20, rare = 60, legend = 20 }
  elseif targetRank == 5 then
    rarityWeights = { common = 10, rare = 60, legend = 30 }
  end

  -- Group items by rarity and check which rarities are available in the pool
  local byRarity = {}
  local availableRarities = {}
  local totalWeight = 0

  for _, opt in ipairs(pool) do
    local r = (opt.rarity or "common"):lower()
    if not byRarity[r] then
      byRarity[r] = {}
    end
    table.insert(byRarity[r], opt)
  end

  for r, items in pairs(byRarity) do
    if #items > 0 and rarityWeights[r] then
      table.insert(availableRarities, r)
      totalWeight = totalWeight + rarityWeights[r]
    end
  end

  if totalWeight <= 0 then
    -- Fallback: uniform pick from entire pool if no rarity weights match
    return pool[math.floor(getRng(rng)() * #pool) + 1]
  end

  -- 1. Pick rarity
  local roll = getRng(rng)() * totalWeight
  local chosenRarity = availableRarities[1]
  for _, r in ipairs(availableRarities) do
    local w = rarityWeights[r]
    if roll <= w then
      chosenRarity = r
      break
    else
      roll = roll - w
    end
  end

  -- 2. Pick item uniformly within chosen rarity
  local items = byRarity[chosenRarity]
  return items[math.floor(getRng(rng)() * #items) + 1]
end

function M.rollForSpawn(rng, grade, targetRank)
  -- Helper to detect if first arg is actually a grade string
  local actualRng = rng
  local actualGrade = grade
  if type(actualRng) == 'string' and actualGrade == nil then
    actualGrade = actualRng
    actualRng = nil
  end

  local tutorial = rawget(_G, 'Tutorial')
  local tutorialRunning = tutorial and tutorial.isRunning and tutorial.isRunning() == true
  local pool = {}
  for _, opt in ipairs(M.catalog) do
    -- Tutorial units must not receive Lunchbox (12) or the absorb-essence option (13).
    -- Exclude them before rarity selection so the result remains a normal weighted roll.
    local tutorialOk = not (tutorialRunning and (tostring(opt.id) == '12' or tostring(opt.id) == '13'))
    local gradeOk = not opt.permittedGrades or (actualGrade and opt.permittedGrades[actualGrade])
    local sourceOk = true
    if targetRank then
      sourceOk = (opt.source == "Promotion" or opt.source == "Both")
    else
      sourceOk = (opt.source ~= "Promotion")
    end
    if tutorialOk and gradeOk and sourceOk then
      table.insert(pool, opt)
    end
  end
  if #pool == 0 then
    for _, opt in ipairs(M.catalog) do
      if not (tutorialRunning and (tostring(opt.id) == '12' or tostring(opt.id) == '13')) then
        table.insert(pool, opt)
      end
    end
  end

  local opt = pickByRarity(pool, actualRng, targetRank)
  if not opt then return nil end
  local var = pickWeighted(opt.variants, actualRng)
  if not var then return nil end
  local out = {
    id = opt.id,
    name = opt.name,
    rarity = opt.rarity,
    effect = opt.effect,
    source = opt.source,
    icon = opt.icon,
    variant = {},
  }
  for k, v in pairs(var) do
    if k ~= 'chance' and k ~= 'weight' then
      out.variant[k] = v
    end
  end
  return out
end

-- Roll a variant for a specific option from the catalog
function M.rollForId(id, rng)
  local opt = nil
  for _, o in ipairs(M.catalog) do
    if o.id == id then opt = o break end
  end
  if not opt then return nil end
  local var = pickWeighted(opt.variants, rng)
  if not var then return nil end
  local out = {
    id = opt.id,
    name = opt.name,
    rarity = opt.rarity,
    effect = opt.effect,
    source = opt.source,
    icon = opt.icon,
    variant = {},
  }
  for k, v in pairs(var) do
    if k ~= 'chance' and k ~= 'weight' then
      out.variant[k] = v
    end
  end
  return out
end

local function normalizeExclude(exclude)
  if type(exclude) ~= 'table' then return {} end
  local set = {}
  -- Support both array-style {"01","02"} and set-style { ["01"]=true }
  if #exclude > 0 then
    for _, v in ipairs(exclude) do
      if v ~= nil then set[tostring(v)] = true end
    end
  else
    for k, v in pairs(exclude) do
      if v then set[tostring(k)] = true end
    end
  end
  return set
end

function M.rollForSpawnExcluding(exclude, rng, grade, targetRank)
  -- Helper to detect if second arg is actually a grade string
  local actualRng = rng
  local actualGrade = grade
  if type(actualRng) == 'string' and actualGrade == nil then
    actualGrade = actualRng
    actualRng = nil
  end

  local ex = normalizeExclude(exclude)
  local tutorial = rawget(_G, 'Tutorial')
  local tutorialRunning = tutorial and tutorial.isRunning and tutorial.isRunning() == true
  if tutorialRunning then
    ex['12'] = true
    ex['13'] = true
  end
  local pool = {}
  for _, opt in ipairs(M.catalog or {}) do
    local idOk = opt and opt.id and not ex[tostring(opt.id)]
    local gradeOk = not opt.permittedGrades or (actualGrade and opt.permittedGrades[actualGrade])
    local sourceOk = true
    if targetRank then
      sourceOk = (opt.source == "Promotion" or opt.source == "Both")
    else
      sourceOk = (opt.source ~= "Promotion")
    end
    if idOk and gradeOk and sourceOk then
      table.insert(pool, opt)
    end
  end
  if #pool == 0 and #M.catalog > 0 then
    -- If everything excluded by grade, fallback to exclude-only (respecting source)
    for _, opt in ipairs(M.catalog) do
      local idOk = opt and opt.id and not ex[tostring(opt.id)]
      local sourceOk = true
      if targetRank then
        sourceOk = (opt.source == "Promotion" or opt.source == "Both")
      else
        sourceOk = (opt.source ~= "Promotion")
      end
      if idOk and sourceOk then
        table.insert(pool, opt)
      end
    end
  end

  local opt = pickByRarity(pool, actualRng, targetRank)
  if not opt then return nil end
  local var = pickWeighted(opt.variants, actualRng)
  if not var then return nil end
  local out = {
    id = opt.id,
    name = opt.name,
    rarity = opt.rarity,
    effect = opt.effect,
    source = opt.source,
    icon = opt.icon,
    variant = {},
  }
  for k, v in pairs(var) do
    if k ~= 'chance' and k ~= 'weight' then
      out.variant[k] = v
    end
  end
  return out
end

function M.rollList(count, rng, grade)
  local n = math.max(0, math.min(5, math.floor(tonumber(count) or 0)))
  local out = {}
  for i = 1, n do
    out[i] = M.rollForSpawn(rng, grade)
  end
  return out
end

function M.getIconPath(opt)
  return opt and opt.icon or nil
end

return M
