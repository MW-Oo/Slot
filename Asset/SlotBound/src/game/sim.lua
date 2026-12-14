local constants = require('src.data.constants')

local Sim = {}

-- Use Love's RNG when available, otherwise fall back to Lua's math.random
local function urand()
  if love and love.math and love.math.random then return love.math.random() end
  return math.random()
end

-- Deterministic symbol picker using current constants.slot.symbolWeights
local function randSymbol()
  local weights = (constants and constants.slot and constants.slot.symbolWeights) or {}
  local choices = {}
  local sum = 0
  for k, w in pairs(weights) do
    local v = tonumber(w or 0) or 0
    if v > 0 then
      choices[#choices+1] = { key = k, w = v }
      sum = sum + v
    end
  end
  if sum <= 1e-12 or #choices == 0 then
    -- Fallback fixed symbol set
    local fallback = { 'W','A','S','M','H','D' }
    return fallback[math.max(1, math.min(#fallback, math.floor(urand()*#fallback)+1))]
  end
  local r = urand() * sum
  for i = 1, #choices do
    local it = choices[i]
    if r < it.w then return it.key end
    r = r - it.w
  end
  return choices[#choices].key
end

local function buildRandomGrid()
  local g = { {}, {}, {} }
  for r=1,3 do
    for c=1,3 do
      g[r][c] = randSymbol()
    end
  end
  return g
end

-- 8-line evaluator (rows, diagonals, columns) — matches evaluateWin() in slot.lua
local function countWins8(g)
  local lines = {
    { {1,1}, {1,2}, {1,3} },
    { {2,1}, {2,2}, {2,3} },
    { {3,1}, {3,2}, {3,3} },
    { {1,1}, {2,2}, {3,3} },
    { {1,3}, {2,2}, {3,1} },
    { {1,1}, {2,1}, {3,1} },
    { {1,2}, {2,2}, {3,2} },
    { {1,3}, {2,3}, {3,3} },
  }
  local n = 0
  for _, L in ipairs(lines) do
    local a = g[L[1][1]][L[1][2]]
    local b = g[L[2][1]][L[2][2]]
    local c = g[L[3][1]][L[3][2]]
    if a and a == b and b == c then n = n + 1 end
  end
  return n
end

-- Simulate the NATURAL (no forced win, no cores) per-spin probabilities
function Sim.simulate(trials)
  trials = math.max(1, math.floor(tonumber(trials or 100000) or 100000))
  -- Temporarily disable forced win
  local oldForce = (constants and constants.slot and constants.slot.forceWinProb) or 0
  if constants and constants.slot then constants.slot.forceWinProb = 0 end

  local winsAtLeastOnce = 0
  local sumWins = 0
  for _=1,trials do
    local g = buildRandomGrid()
    local n = countWins8(g)
    sumWins = sumWins + n
    if n > 0 then winsAtLeastOnce = winsAtLeastOnce + 1 end
  end

  -- Restore
  if constants and constants.slot then constants.slot.forceWinProb = oldForce end

  local pAtLeastOne = winsAtLeastOnce / trials
  local expectedLines = sumWins / trials
  return {
    trials = trials,
    naturalAtLeastOne = pAtLeastOne,
    expectedLinesPerSpin = expectedLines,
  }
end

-- Simulate the effective per-spin probabilities as the game applies them in slot.lua.
-- Natural win suppression is disabled, so effective odds match natural odds unless force-win systems are applied elsewhere.
function Sim.simulateEffective(trials, winSuppressProb)
  trials = math.max(1, math.floor(tonumber(trials or 100000) or 100000))
  winSuppressProb = 0

  -- Temporarily disable forced win
  local oldForce = (constants and constants.slot and constants.slot.forceWinProb) or 0
  if constants and constants.slot then constants.slot.forceWinProb = 0 end

  local winsNatural = 0
  local winsEffective = 0
  local sumWinsEffective = 0

  for _=1,trials do
    local g = buildRandomGrid()
    local n = countWins8(g)
    if n > 0 then winsNatural = winsNatural + 1 end
    if n > 0 then winsEffective = winsEffective + 1 end
    sumWinsEffective = sumWinsEffective + n
  end

  -- Restore
  if constants and constants.slot then constants.slot.forceWinProb = oldForce end

  return {
    trials = trials,
    winSuppressProb = winSuppressProb,
    naturalAtLeastOne = winsNatural / trials,
    effectiveAtLeastOne = winsEffective / trials,
    expectedLinesPerSpin = sumWinsEffective / trials,
  }
end

-- Given a target per-spin win probability (0..1), suggest forceWinProb baseline
-- using the identity: P_total = 1 - (1 - P_force) * (1 - P_natural)
function Sim.suggestForceProb(target, trials)
  local res = Sim.simulate(trials)
  local pNat = res.naturalAtLeastOne or 0
  local t = math.max(0, math.min(1, tonumber(target or 0.25) or 0.25))
  local denom = (1 - pNat)
  if denom <= 1e-9 then
    return { suggested = 0, natural = pNat, note = 'Natural win is ~100%; forcing not needed' }
  end
  local pForce = (t - pNat) / denom
  pForce = math.max(0, math.min(1, pForce))
  return { suggested = pForce, natural = pNat, inputTarget = t, trials = res.trials }
end

return Sim
