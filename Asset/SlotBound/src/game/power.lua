local const = require('src.data.constants')

local M = {}

-- ASPD efficiency helper: ASPD_eff = ASPD / (1 + tau * ASPD)
local function getTau()
  local p = (const and const.power) or {}
  return p.aspdTau or 0.10
end

local function aspd_eff(aspd)
  local s = math.max(0, aspd or 0)
  local tau = getTau()
  return s / (1 + tau * s)
end

local function d_aspd_eff(aspd)
  local s = math.max(0, aspd or 0)
  local tau = getTau()
  -- d/ds [ s / (1 + tau*s) ] = 1 / (1 + tau*s)^2
  local denom = 1 + tau * s
  return 1 / (denom * denom)
end

local function getCfg()
  local p = (const and const.power) or {}
  local b = (p and p.baseline) or {}
  return {
    alpha = p.alpha or 0.6,
    betaAtk = p.betaAtk or 0.70,   -- DPS ATK weight (separate)
    betaASPD = p.betaASPD or 1.05, -- DPS ASPD weight (heavier to make ASPD upgrades feel stronger)
    HP0 = b.HP0 or p.HP0 or 70,      -- 리뉴얼: 전사 기준 70
    ATK0 = b.ATK0 or p.ATK0 or 9,    -- 리뉴얼: 전사 기준 9
    ASPD0 = b.ASPD0 or p.ASPD0 or 1.5, -- 리뉴얼: 전사 기준 1.5
  }
end

-- New PWR formula: PWR = sqrt(HP × ATK × ASPD)
function M.powerSimple(hp, atk, aspd)
  local h = math.max(0, hp or 0)
  local a = math.max(0, atk or 0)
  local se = aspd_eff(aspd)
  return math.sqrt(h * a * se)
end

-- Compute partial derivatives for balanced stat increases
function M.computePartials(hp, atk, aspd)
  local h = math.max(1e-9, hp or 1)
  local a = math.max(1e-9, atk or 1)
  local se = math.max(1e-9, aspd_eff(aspd))
  local dse = d_aspd_eff(aspd)
  -- ∂PWR/∂HP = 0.5 × √(ATK × ASPD_eff / HP)
  local dHP = 0.5 * math.sqrt((a * se) / h)
  -- ∂PWR/∂ATK = 0.5 × √(HP × ASPD_eff / ATK)
  local dATK = 0.5 * math.sqrt((h * se) / a)
  -- ∂PWR/∂ASPD = 0.5 × √(HP × ATK / ASPD_eff) × d(ASPD_eff)/d(ASPD)
  local dASPD = 0.5 * math.sqrt((h * a) / se) * dse
  return dHP, dATK, dASPD
end

-- Compute balanced stat increase for a target PWR delta
function M.computeBalancedIncrease(hp, atk, aspd, targetDeltaPWR, absorbType)
  local dHP, dATK, dASPD = M.computePartials(hp, atk, aspd)
  -- Minimum increases to ensure player feels growth
  local minHP = 15
  local minATK = 2
  local minASPD = 0.2
  
  local deltaHP, deltaATK, deltaASPD = 0, 0, 0
  
  if absorbType == 'W' or absorbType == 'warrior' then
    -- Warrior: increase HP
    deltaHP = math.max(minHP, targetDeltaPWR / dHP)
  elseif absorbType == 'S' or absorbType == 'lancer' then
    -- Lancer/Spear: increase ATK
    deltaATK = math.max(minATK, targetDeltaPWR / dATK)
  elseif absorbType == 'A' or absorbType == 'archer' then
    -- Archer: increase ASPD
    deltaASPD = math.max(minASPD, targetDeltaPWR / dASPD)
  end
  
  return deltaHP, deltaATK, deltaASPD
end

function M.dps(atk, aspd)
  return math.max(0, (atk or 0)) * aspd_eff(aspd)
end

function M.norms(hp, atk, aspd)
  local cfg = getCfg()
  local HP0 = math.max(1e-9, cfg.HP0)
  local ATK0 = math.max(1e-9, cfg.ATK0)
  local ASPD0 = math.max(1e-9, cfg.ASPD0)
  local h = math.max(0, (hp or 0)) / HP0
  local aN = math.max(0, (atk or 0)) / ATK0
  local sN = aspd_eff(aspd) / ASPD0
  return h, aN, sN, cfg
end

function M.power(hp, atk, aspd)
  -- Preserve legacy scale and shape for UI/thresholds: 100 * ( (HP/HP0)^alpha * (DPS_eff/DPS0)^beta )
  -- Updated: split DPS normalization into ATK and ASPD_eff components, with separate exponents to boost ASPD impact.
  local h, aN, sN, cfg = M.norms(hp, atk, aspd)
  local raw = 0
  if h > 0 and aN >= 0 and sN >= 0 then
    local d = (aN ^ (cfg.betaAtk or 1)) * (sN ^ (cfg.betaASPD or 1))
    raw = (h ^ (cfg.alpha or 1)) * d
  end
  local power = 100 * raw
  return power
end

-- Monotonic solver: find Δ such that power(x+Δ) - power(x) ~= target within tolerance
local function solveDelta(baseP, fDeltaAt, target, lo, hi)
  if target <= 0 then return 0 end
  -- Expand hi until we cross target or hit a reasonable cap
  local maxIter = 20
  local it = 0
  while it < 16 and fDeltaAt(hi) < target do
    hi = hi * 2
    it = it + 1
    if hi > 1e9 then break end
  end
  if fDeltaAt(hi) < target then
    return hi -- best effort; target too large
  end
  -- Bisection
  for i=1, maxIter do
    local mid = (lo + hi) * 0.5
    local v = fDeltaAt(mid)
    if math.abs(v - target) <= 0.01 then return mid end
    if v < target then lo = mid else hi = mid end
  end
  return (lo + hi) * 0.5
end

-- Solve for ΔHP to achieve target ΔPower
function M.solveDeltaHP(hp, atk, aspd, targetDeltaP)
  local baseP = M.power(hp, atk, aspd)
  local base = (type(baseP) == 'table') and baseP[1] or baseP
  local function f(d)
    local p = M.power(hp + math.max(0,d), atk, aspd)
    local v = (type(p)=='table') and p[1] or p
    return math.max(0, v - base)
  end
  local cfg = getCfg()
  local hi0 = math.max(1, (cfg.HP0 or 70) * 2)  -- 리뉴얼: 전사 기준 70
  return solveDelta(base, f, targetDeltaP, 0, hi0)
end

-- Solve for ΔATK to achieve target ΔPower
function M.solveDeltaATK(hp, atk, aspd, targetDeltaP)
  local baseP = M.power(hp, atk, aspd)
  local base = (type(baseP) == 'table') and baseP[1] or baseP
  local function f(d)
    local p = M.power(hp, atk + math.max(0,d), aspd)
    local v = (type(p)=='table') and p[1] or p
    return math.max(0, v - base)
  end
  local cfg = getCfg()
  local hi0 = math.max(1, (cfg.ATK0 or 9) * 2)  -- 리뉴얼: 전사 기준 9
  return solveDelta(base, f, targetDeltaP, 0, hi0)
end

-- Solve for ΔASPD to achieve target ΔPower
function M.solveDeltaASPD(hp, atk, aspd, targetDeltaP)
  -- Unify with main PWR function so ΔPWR matches target, honoring exponents and tau.
  local T = math.max(0, targetDeltaP or 0)
  if T <= 0 then return 0 end
  local h = math.max(0, hp or 0)
  local a = math.max(0, atk or 0)
  if h <= 0 or a <= 0 then return 0 end

  local baseP = M.power(hp, atk, aspd)
  local base = (type(baseP) == 'table') and baseP[1] or baseP

  -- We'll solve in APPLIED ΔASPD space, then convert back to raw (pre-internalScale)
  local evo = (const and const.evolution) or {}
  local ag = (evo and evo.aspdGrowth) or {}
  local k = ag.internalScale or 1.0
  if k <= 0 then k = 1.0 end

  local function fApplied(dApplied)
    local p = M.power(hp, atk, aspd + math.max(0, dApplied))
    local v = (type(p)=='table') and p[1] or p
    return math.max(0, v - base)
  end

  -- Initial high guess relative to baseline ASPD0
  local cfg = getCfg()
  local hi0 = math.max(0.25, (cfg.ASPD0 or 1.5) * 2.0)
  local dApplied = solveDelta(base, fApplied, T, 0, hi0)

  -- Soft-clip in APPLIED space (smooth shoulder), then convert to RAW (pre-scale)
  do
    local capAbs = ag.maxDeltaPerAbsorb or ag.maxSolveDelta or 1.2
    local relFrac = ag.maxDeltaRel or 0.0          -- optional relative cap vs current ASPD
    local relCap = 0.0
    if relFrac and relFrac > 0 then
      relCap = relFrac * math.max(0.05, aspd or 0)
    end
    -- Choose threshold for soft clipping: prefer absolute if relative not set
    local t = capAbs
    if relCap > 0 then t = math.min(capAbs, relCap) end
    t = math.max(1e-6, t)
    -- Smooth saturating function: y = t * tanh(x/t)
    dApplied = t * math.tanh(dApplied / t)
  end
  local dRaw = dApplied / k
  return dRaw
end

return M
