-- Core (Relic) system: definitions, selection, and runtime effects
-- Exposes a small API used by UI and game flow:
--  - Cores.getIcon(def) -> love.image (lazy-loaded, cached)
--  - Cores.getRarity(def) -> label, colorRGBA
--  - Cores.offer(n) -> {def1, def2, def3...} unique unlocked non-owned offers
--  - Cores.select(def, waveIdNext) -> activate a core starting next wave for def.duration waves
--  - Cores.prepareSpin(ctx) -> apply per-spin modifiers (e.g., win-prob boost for next spin)
--  - Cores.onSpinResult(result, ctx) -> handle stacking/reset, cleanup, and revert temp modifiers
--  - Cores.onNudgeComplete(result, ctx) -> handle nudge-result effects

local constants = require('src.data.constants')

local M = {}

-- Rarity palette and labels (C/U/R/L)
local RARITY = {
	C = { label = 'COMMON',   color = {1.0, 1.0, 1.0, 1.0} },      -- Common (white)
	U = { label = 'UNCOMMON', color = {0.55, 0.90, 0.55, 1.0} },    -- Uncommon (green)
	R = { label = 'RARE',     color = {0.55, 0.65, 0.95, 1.0} },    -- Rare (blue)
	L = { label = 'LEGEND',   color = {0.95, 0.65, 0.25, 1.0} },    -- Legendary (orange)
}

local OFFER_RARITY_ORDER = { 'C', 'U', 'R', 'L' }
local OFFER_RARITY_INDEX = { C = 1, U = 2, R = 3, L = 4 }
local OFFER_RARITY_WEIGHTS_BY_ORDER = {
	{ C = 80, U = 18, R = 2,   L = 0   },
	{ C = 74, U = 21, R = 4.5, L = 0.5 },
	{ C = 68, U = 24, R = 7,   L = 1   },
	{ C = 60, U = 28, R = 10,  L = 2   },
	{ C = 52, U = 31, R = 14,  L = 3   },
	{ C = 44, U = 33, R = 19,  L = 4   },
	{ C = 36, U = 34, R = 24,  L = 6   },
	{ C = 30, U = 35, R = 28,  L = 7   },
}

local INITIAL_OFFER_CORE_IDS = {
	['01'] = true, ['02'] = true, ['03'] = true, ['04'] = true,
	['05'] = true, ['06'] = true, ['08'] = true, ['09'] = true,
	['11'] = true, ['12'] = true, ['19'] = true, ['20'] = true,
	['25'] = true, ['26'] = true, ['39'] = true, ['40'] = true,
	['42'] = true, ['44'] = true, ['45'] = true, ['50'] = true,
	['51'] = true, ['55'] = true, ['59'] = true, ['64'] = true,
}

-- Core definition registry
local defs = {
	{
		id = '01',
		key = 'TwistedBell',
		name = '뒤틀린 방울 (Twisted Bell)',
		rarity = 'C',
		icon = 'src/sprites/icons/relics icon/core icons/01 Twisted Bell.png',
		iconW = 32, iconH = 32,
		desc = '매 웨이브 첫 스핀 당첨 실패 시 그 스핀을 무료로 한 번 다시 굴립니다.',
		triggerText = '웨이브당 1회',
		duration = 0,
		spawnChance = 0.06
	},
	{
		id = '02',
		key = 'Rootshroom',
		name = '붙박이버섯 (Rootshroom)',
		rarity = 'C',
		icon = 'src/sprites/icons/relics icon/core icons/02 Rootshroom.png',
		iconW = 32, iconH = 32,
		desc = '당첨 실패가 2회 쌓이면 다음 스핀에서 가장 많이 나온 심볼의 등장 확률이 12% 증가합니다.',
		triggerText = '당첨 실패 2회마다',
		duration = 0,
		spawnChance = 0.06
	},
	{
		id = '03',
		key = 'DiagonalCore',
		name = '대각의 결정 (Diagonal Core)',
		rarity = 'C',
		icon = 'src/sprites/icons/relics icon/core icons/03 Diagonal Core.png',
		iconW = 32, iconH = 32,
		desc = '대각선 라인으로 당첨되면 다음 스핀에서 당첨 심볼의 등장 확률이 10% 증가합니다.',
		triggerText = '스핀당 1회',
		duration = 0,
		spawnChance = 0.055
	},
	{
		id = '04',
		key = 'VerticalCore',
		name = '수직의 결정 (Vertical Core)',
		rarity = 'C',
		icon = 'src/sprites/icons/relics icon/core icons/04 Vertical Core.png',
		iconW = 32, iconH = 32,
		desc = '세로 라인으로 당첨되면 다음 스핀 비용이 오르지 않습니다.',
		triggerText = '스핀당 1회',
		duration = 0,
		spawnChance = 0.05
	},
	{
		id = '05',
		key = 'HorizontalCore',
		name = '수평의 결정 (Horizontal Core)',
		rarity = 'C',
		icon = 'src/sprites/icons/relics icon/core icons/05 Horizontal Core.png',
		iconW = 32, iconH = 32,
		desc = '가로 라인으로 당첨되면 다음 스핀 비용이 40% 감소합니다.',
		triggerText = '스핀당 1회',
		duration = 0,
		spawnChance = 0.05
	},
	{
		id = '06',
		key = 'FinalTrail',
		name = '막판의 꼬리 (Final Trail)',
		rarity = 'C',
		icon = 'src/sprites/icons/relics icon/core icons/06 Final Trail.png',
		iconW = 32, iconH = 32,
		desc = '각 웨이브의 4번째 스핀 비용이 50% 감소합니다.',
		triggerText = '웨이브당 1회',
		duration = 0,
		spawnChance = 0.05
	},
	{
		id = '07',
		key = 'Rushtrail',
		name = '격류의 꼬리 (Rushtrail)',
		rarity = 'U',
		icon = 'src/sprites/icons/relics icon/core icons/07 Rushtrail.png',
		iconW = 32, iconH = 32,
		desc = '연속 당첨마다 확률 +6% 증가합니다. 최대 30%, 실패 시 초기화됩니다.',
		duration = 0,
		spawnChance = 0.04
	},
	{
		id = '08',
		key = 'MultiEchoMirror',
		name = '다중의 거울 (Echo Mirror)',
		rarity = 'C',
		icon = 'src/sprites/icons/relics icon/core icons/08 Echo Mirror.png',
		iconW = 32, iconH = 32,
		desc = '당첨에 실패했지만 같은 심볼이 4개 이상 나오면 {essence.png} +1을 얻습니다.',
		triggerText = '웨이브당 1회',
		duration = 0,
		spawnChance = 0.05
	},
	{
		id = '09',
		key = 'HarvestFlag',
		name = '수확의 깃발 (Harvest Flag)',
		rarity = 'C',
		icon = 'src/sprites/icons/relics icon/core icons/9 Harvest Flag.png',
		iconW = 32, iconH = 32,
		desc = '매 웨이브 첫 당첨 심볼의 등장 확률이 그 웨이브 동안 8% 증가합니다.',
		triggerText = '웨이브당 1회',
		duration = 0,
		spawnChance = 0.05
	},
	{
		id = '10',
		key = 'Firstflag',
		name = '개시의 깃발 (Firstflag)',
		rarity = 'C',
		icon = 'src/sprites/icons/relics icon/core icons/05 Firstflag.png',
		iconW = 32, iconH = 32,
		desc = '웨이브 첫 스핀 실패 시 다음 당첨 확률 +25% 증가합니다.',
		duration = 0,
		spawnChance = 0.05
	},
	{
		id = '11',
		key = 'NutrientLeaf',
		name = '양분의 잎 (Nutrient Leaf)',
		rarity = 'C',
		icon = 'src/sprites/icons/relics icon/core icons/11 Nutrient Leaf.png',
		iconW = 32, iconH = 32,
		desc = '매 웨이브 첫 흡수 후 다음 스핀 비용이 50% 감소합니다.',
		triggerText = '웨이브당 1회',
		duration = 0,
		spawnChance = 0.05
	},
	{
		id = '12',
		key = 'OldCrown',
		name = '낡은 왕관 (Old Crown)',
		rarity = 'C',
		icon = 'src/sprites/icons/relics icon/core icons/12 Old Crown.png',
		iconW = 32, iconH = 32,
		desc = '처음 {pwr.png} 2 유닛을 만들면 그 심볼의 등장 확률이 런 동안 5% 증가합니다.',
		triggerText = '한 판 1회',
		duration = 0,
		spawnChance = 0.05
	},
	{
		id = '13',
		key = 'Resonoscope',
		name = '동조의 망원경 (Resonoscope)',
		rarity = 'R',
		icon = 'src/sprites/icons/relics icon/core icons/19 Resonoscope.png',
		iconW = 32, iconH = 32,
		desc = '3줄 이상 동일 심볼 시 다음 잭팟 확률 +3% 증가합니다. 웨이브당 1회.',
		duration = 0,
		spawnChance = 0.03
	},
	{
		id = '14',
		key = 'Prosperfang',
		name = '풍요의 송곳니 (Prosperfang)',
		rarity = 'R',
		icon = 'src/sprites/icons/relics icon/core icons/14 Prosperfang.png',
		iconW = 32, iconH = 32,
		desc = '3연속 당첨 시 다음 유닛 스탯 +10% 증가합니다.',
		duration = 20,
		spawnChance = 0.028
	},
	{
		id = '15',
		key = 'MirageGoblet',
		name = '환영의 성배 (Mirage Goblet)',
		rarity = 'R',
		icon = 'src/sprites/icons/relics icon/core icons/15 Mirage Goblet.png',
		iconW = 32, iconH = 32,
		desc = '잭팟 후 3회 동안 동일 심볼 등장 확률 +5% 증가합니다.',
		duration = 20,
		spawnChance = 0.028
	},
	{
		id = '16',
		key = 'PurusaVerdict',
		name = '심판의 푸루사 (Purusa’s Verdict)',
		rarity = 'R',
		icon = 'src/sprites/icons/relics icon/core icons/16 Purusa’s Verdict.png',
		iconW = 32, iconH = 32,
		desc = '첫 스핀 당첨 확률 +15%, 잭팟 확률 +0.4% 증가합니다.',
		duration = 0,
		spawnChance = 0.025
	},
	{
		id = '17',
		key = 'ReverseShell',
		name = '역류의 껍질 (Reverse Shell)',
		rarity = 'L',
		icon = 'src/sprites/icons/relics icon/core icons/17 Reverse Shell.png',
		iconW = 32, iconH = 32,
		desc = '3연속 실패 시 다음 스핀은 100% 당첨됩니다.',
		duration = 0,
		spawnChance = 0.018
	},
	{
		id = '18',
		key = 'EntropySpoon',
		name = '혼돈의 숫가락 (Entropy Spoon)',
		rarity = 'L',
		icon = 'src/sprites/icons/relics icon/core icons/18 Entropy Spoon.png',
		iconW = 32, iconH = 32,
		desc = '실패 시 10% 확률로 자동 재굴림이 발생합니다.',
		duration = 0,
		spawnChance = 0.018
	},
	{
		id = '19',
		key = 'ResonoscopeChain',
		name = '동조의 망원경 (Resonoscope)',
		rarity = 'C',
		icon = 'src/sprites/icons/relics icon/core icons/19 Resonoscope.png',
		iconW = 32, iconH = 32,
		desc = '매 웨이브 첫 당첨 후 다음 스핀 비용이 50% 감소합니다.',
		triggerText = '웨이브당 1회',
		duration = 0,
		spawnChance = 0.05
	},
	{
		id = '20',
		key = 'SpareBattery',
		name = '예비 전지 (Spare Battery)',
		rarity = 'C',
		icon = 'src/sprites/icons/relics icon/core icons/20 Spare Battery.png',
		iconW = 32, iconH = 32,
		desc = '넛지로 당첨을 만들지 못하면 넛지를 1회 돌려받습니다.',
		triggerText = '웨이브당 1회',
		duration = 0,
		spawnChance = 0.05
	},
	{
		id = '25',
		key = 'JokerSeed',
		name = '조커의 씨앗 (Joker Seed)',
		rarity = 'U',
		icon = 'src/sprites/icons/relics icon/core icons/25 Joker Seed.png',
		iconW = 32, iconH = 32,
		desc = '슬롯 칸마다 2% 확률로 {joker_tooltip.png} 이 등장합니다.',
		triggerText = '상시',
		duration = 0,
		spawnChance = 0.04
	},
	{
		id = '26',
		key = 'TornNote',
		name = '찢어진 쪽지 (Torn Note)',
		rarity = 'U',
		icon = 'src/sprites/icons/relics icon/core icons/26 Torn Note.png',
		iconW = 32, iconH = 32,
		desc = '스핀 6번째마다 {joker_tooltip.png} 1개가 반드시 등장합니다.',
		triggerText = '6번째 스핀마다',
		duration = 0,
		spawnChance = 0.04
	},
	{
		id = '39',
		key = 'ReboundAxis',
		name = '반동축 (Rebound Axis)',
		rarity = 'U',
		icon = 'src/sprites/icons/relics icon/core icons/39 Rebound Axis.png',
		iconW = 32, iconH = 32,
		desc = '3번째 이후 스핀에서 당첨에 실패하면 넛지를 1회 얻습니다.',
		triggerText = '웨이브당 1회',
		duration = 0,
		spawnChance = 0.04
	},
	{
		id = '40',
		key = 'RewindClock',
		name = '되감는 시계 (Rewind Clock)',
		rarity = 'U',
		icon = 'src/sprites/icons/relics icon/core icons/40 Rewind Clock.png',
		iconW = 32, iconH = 32,
		desc = '당첨에 실패하면 다음 스핀 비용이 {gold.png} 25 감소합니다.',
		triggerText = '당첨 실패 시',
		duration = 0,
		spawnChance = 0.04
	},
	{
		id = '42',
		key = 'DoubleLedger',
		name = '이중 장부 (Double Ledger)',
		rarity = 'U',
		icon = 'src/sprites/icons/relics icon/core icons/42 Double Ledger.png',
		iconW = 32, iconH = 32,
		desc = '한 웨이브에서 두 번째 당첨 스핀이 나오면 다음 상점 리롤 비용이 0이 됩니다.',
		triggerText = '두 번째 당첨',
		duration = 0,
		spawnChance = 0.04
	},
	{
		id = '44',
		key = 'EchoLantern',
		name = '메아리 등불 (Echo Lantern)',
		rarity = 'U',
		icon = 'src/sprites/icons/relics icon/core icons/44 Echo Lantern.png',
		iconW = 32, iconH = 32,
		desc = '직전 당첨과 같은 심볼로 다시 당첨되면 해당 유닛을 1명 추가로 소환합니다.',
		triggerText = '직전 심볼 재당첨',
		duration = 0,
		spawnChance = 0.04
	},
	{
		id = '45',
		key = 'BlackNote',
		name = '검은 쪽지 (Black Note)',
		rarity = 'R',
		icon = 'src/sprites/icons/relics icon/core icons/45 Black Note.png',
		iconW = 32, iconH = 32,
		desc = '매 웨이브 첫 스핀에 {joker_tooltip.png} 1개가 반드시 등장합니다.',
		triggerText = '웨이브 첫 스핀',
		duration = 0,
		spawnChance = 0.03
	},
	{
		id = '50',
		key = 'ResonantAnvil',
		name = '공명의 모루 (Resonant Anvil)',
		rarity = 'R',
		icon = 'src/sprites/icons/relics icon/core icons/50 Resonant Anvil.png',
		iconW = 32, iconH = 32,
		desc = '당첨된 심볼이 슬롯에 4개 이상 있으면 해당 유닛을 1명 추가로 소환합니다.',
		triggerText = '같은 심볼 4개 이상',
		duration = 0,
		spawnChance = 0.03
	},
	{
		id = '51',
		key = 'SplinteredTorch',
		name = '갈라진 횃불 (Splintered Torch)',
		rarity = 'R',
		icon = 'src/sprites/icons/relics icon/core icons/51 Splintered Torch.png',
		iconW = 32, iconH = 32,
		desc = '한 스핀에서 2줄 이상 당첨되면 당첨 유닛 1명을 추가로 소환합니다.',
		triggerText = '2줄 이상 당첨',
		duration = 0,
		spawnChance = 0.03
	},
	{
		id = '55',
		key = 'BloodlineSeal',
		name = '혈통의 인장 (Bloodline Seal)',
		rarity = 'R',
		icon = 'src/sprites/icons/relics icon/core icons/55 Bloodline Seal.png',
		iconW = 32, iconH = 32,
		desc = '매 웨이브 첫 흡수 후, 다음 스핀에 흡수로 사라진 유닛의 계열 심볼 3개가 등장합니다.',
		triggerText = '웨이브 첫 흡수',
		duration = 0,
		spawnChance = 0.03
	},
	{
		id = '59',
		key = 'Wildcard',
		name = '와일드카드 (Wildcard)',
		rarity = 'L',
		icon = 'src/sprites/icons/relics icon/core icons/59 Wildcard.png',
		iconW = 32, iconH = 32,
		desc = '슬롯 칸마다 3% 확률로 {joker_tooltip.png} 가 등장하고, {joker_tooltip.png} 로 당첨되면 당첨된 심볼의 유닛을 1명 추가로 소환합니다.',
		triggerText = '조커 당첨',
		duration = 0,
		spawnChance = 0.02
	},
	{
		id = '64',
		key = 'EntropySpoonFreeSpin',
		name = '혼돈의 숟가락 (Entropy Spoon)',
		rarity = 'L',
		icon = 'src/sprites/icons/relics icon/core icons/64 Entropy Spoon.png',
		iconW = 32, iconH = 32,
		desc = '매 웨이브 첫 유닛 소환 후, 이번 웨이브의 다음 스핀 비용이 0이 됩니다.',
		triggerText = '웨이브 첫 유닛 소환',
		duration = 0,
		spawnChance = 0.02
	},
}
-- Internal runtime state
local state = {
	active = {},          -- list of { def=def, key=def.key, expiryWave=number, stacks=int }
	iconCache = {},       -- path -> love.graphics.Image
	iconDataCache = {},   -- path -> love.image.ImageData (for pixel-perfect hit tests)
	_baseForceProb = nil, -- cached base constants.slot.forceWinProb
	_baseSymbolWeights = nil, -- cached base constants.slot.symbolWeights (deep copy)
	_weightsApplied = false,  -- whether temporary weight bias has been applied for this spin
}

-- Helper: shuffle array in-place
local function shuffle(t)
	for i = #t, 2, -1 do
		local j = love.math.random(1, i)
		t[i], t[j] = t[j], t[i]
	end
	return t
end

-- Helper: remove expired cores based on current wave id
local function purgeExpired(curWave)
	if not curWave or curWave <= 0 then return end
	local keep = {}
	for _, inst in ipairs(state.active) do
		if not inst.expiryWave or curWave <= inst.expiryWave then
			if inst.key == 'HarvestFlag' then
				if inst._harvestWaveId ~= curWave then
					inst._harvestWaveId = nil
					inst._harvestTargetSym = nil
				end
			elseif inst.key == 'NutrientLeaf' then
				if inst._nutrientWaveId ~= curWave then
					inst._nutrientWaveId = nil
					inst._nutrientDiscountPending = nil
				end
			elseif inst.key == 'EntropySpoonFreeSpin' then
				if inst._entropyFreeWaveId ~= curWave then
					inst._entropyFreeWaveId = nil
					inst._entropyFreeDiscountPending = nil
				end
			elseif inst.key == 'ResonoscopeChain' then
				if inst._resonoChainUsedWave ~= curWave then
					inst._resonoChainUsedWave = nil
					inst._resonoChainDiscountPending = nil
				end
			end
			table.insert(keep, inst)
		end
	end
	state.active = keep
end

-- Public: get icon image for a core def (lazy-load, cached)
function M.getIcon(def)
	if not def or not def.icon then return nil end
	local img = state.iconCache[def.icon]
	if img then return img end
	local info = love.filesystem.getInfo(def.icon)
	if not info then return nil end
	local im = love.graphics.newImage(def.icon)
	im:setFilter('nearest','nearest')
	state.iconCache[def.icon] = im
	return im
end

-- Public: get icon imagedata for pixel-perfect hit tests (lazy-load, cached)
function M.getIconData(def)
    if not def or not def.icon then return nil end
    local id = state.iconDataCache[def.icon]
    if id then return id end
    local info = love.filesystem.getInfo(def.icon)
    if not info then return nil end
    local ok, idata = pcall(love.image.newImageData, def.icon)
    if not ok then return nil end
    state.iconDataCache[def.icon] = idata
    return idata
end

-- Public: get rarity label and color (RGBA)
function M.getRarity(def)
	local r = def and def.rarity and RARITY[def.rarity]
	if r then return r.label, r.color end
	return def and (def.rarity or ''), {1,1,1,1}
end

-- Public: get list of currently equipped cores (shallow copy)
function M.getActive()
	local out = {}
	for i, inst in ipairs(state.active) do out[i] = inst end
	return out
end

local function deepCopyWeights(src)
	if not src then return nil end
	local t = {}
	for k, v in pairs(src) do t[k] = v end
	return t
end

local function applySymbolBias(baseW, targetSym, plusProb)
	if not baseW or not targetSym or not plusProb or plusProb <= 0 then return baseW end
	local sum = 0
	for _, v in pairs(baseW) do sum = sum + (tonumber(v or 0) or 0) end
	if sum <= 1e-9 then return baseW end
	local probs = {}
	for k, v in pairs(baseW) do probs[k] = (tonumber(v or 0) or 0) / sum end
	local p0 = probs[targetSym] or 0
	local p1 = math.max(0, math.min(1, p0 + plusProb))
	local denom = 1 - p0
	if denom <= 1e-9 then denom = 1 end
	local scale = (1 - p1) / denom
	local out = {}
	for k, p in pairs(probs) do
		if k == targetSym then out[k] = p1 else out[k] = p * scale end
	end
	return out
end

function M.getProjectedSymbolWeights(curWave, ctx)
	local wid = tonumber(curWave or 0) or 0
	purgeExpired(wid)
	local base = deepCopyWeights((constants and constants.slot and constants.slot.symbolWeights) or {})
	local weights = deepCopyWeights(base)
	local changed = {}
	local function apply(targetSym, plusProb)
		local before = weights and weights[targetSym]
		local biased = applySymbolBias(weights, targetSym, plusProb)
		if biased then
			weights = deepCopyWeights(biased)
			if targetSym then
				changed[targetSym] = true
			end
		end
		return before ~= (weights and weights[targetSym])
	end

	for _, inst in ipairs(state.active) do
		if inst.key == 'MirageGoblet' and (inst._mirageSpins or 0) > 0 and inst._mirageTargetSym then
			apply(inst._mirageTargetSym, 0.05)
		end
	end
	for _, inst in ipairs(state.active) do
		if ctx and ctx.isPaidSpin == true and inst.key == 'Rootshroom' and inst._rootshroomTargetSym then
			apply(inst._rootshroomTargetSym, 0.12)
		end
	end
	for _, inst in ipairs(state.active) do
		if ctx and ctx.isPaidSpin == true and inst.key == 'DiagonalCore' and inst._diagonalTargetSym then
			apply(inst._diagonalTargetSym, 0.10)
		end
	end
	for _, inst in ipairs(state.active) do
		if inst.key == 'HarvestFlag' and inst._harvestWaveId == wid and inst._harvestTargetSym then
			apply(inst._harvestTargetSym, 0.08)
		end
	end
	for _, inst in ipairs(state.active) do
		if inst.key == 'OldCrown' and inst._oldCrownTargetSym then
			apply(inst._oldCrownTargetSym, 0.05)
		end
	end

	return weights, base, changed
end

function M.getSpinPriceDiscount(curWave, ctx)
	purgeExpired(tonumber(curWave or 0) or 0)
	local wid = tonumber(curWave or 0) or 0
	local nextPaidSpinIndex = ctx and tonumber(ctx.nextPaidSpinIndex or ctx.paidSpinIndex or 0) or 0
	local discount = 0
	for _, inst in ipairs(state.active) do
		if inst.key == 'HorizontalCore' and (inst._horizontalDiscountPending or 0) > 0 then
			discount = math.max(discount, tonumber(inst._horizontalDiscountPending or 0) or 0)
		elseif inst.key == 'FinalTrail' and nextPaidSpinIndex == 4 and (inst._finalTrailUsedWave or -1) ~= wid then
			discount = math.max(discount, 0.50)
		elseif inst.key == 'NutrientLeaf' and (inst._nutrientDiscountPending or 0) > 0 then
			discount = math.max(discount, tonumber(inst._nutrientDiscountPending or 0) or 0)
		elseif inst.key == 'ResonoscopeChain' and (inst._resonoChainDiscountPending or 0) > 0 then
			discount = math.max(discount, tonumber(inst._resonoChainDiscountPending or 0) or 0)
		elseif inst.key == 'EntropySpoonFreeSpin' and (inst._entropyFreeDiscountPending or 0) > 0 then
			discount = math.max(discount, tonumber(inst._entropyFreeDiscountPending or 0) or 0)
		end
	end
	return discount
end

function M.getSpinPriceFlatReduction(curWave, ctx)
	purgeExpired(tonumber(curWave or 0) or 0)
	local reduction = 0
	for _, inst in ipairs(state.active) do
		if inst.key == 'RewindClock' and (inst._rewindCostReductionPending or 0) > 0 then
			reduction = math.max(reduction, tonumber(inst._rewindCostReductionPending or 0) or 0)
		end
	end
	return reduction
end

local function isCoreUnlocked(def)
	if not def then return false end
	local id = def.id and tostring(def.id) or nil
	if INITIAL_OFFER_CORE_IDS[id] ~= true then return false end
	if def.locked == true or def.unlocked == false then return false end
	if type(def.unlock) == 'function' then
		local ok, unlocked = pcall(def.unlock)
		return ok and unlocked == true
	end
	if type(def.unlock) == 'string' and state.unlocks then
		return state.unlocks[def.unlock] == true
	end
	return true
end

local function addCoreKeyAliases(set, core)
	if not (set and core) then return end
	local def = core.def or core
	local key = core.key or def.key
	local id = core.id or def.id
	if key then set[key] = true end
	if id then set[id] = true end
end

local function getOfferRarityWeights(selectionOrder)
	local order = math.max(1, math.floor(tonumber(selectionOrder or 1) or 1))
	return OFFER_RARITY_WEIGHTS_BY_ORDER[math.min(order, #OFFER_RARITY_WEIGHTS_BY_ORDER)]
end

local function rollOfferRarity(selectionOrder)
	local weights = getOfferRarityWeights(selectionOrder)
	local total = 0
	for _, r in ipairs(OFFER_RARITY_ORDER) do
		total = total + math.max(0, tonumber(weights[r] or 0) or 0)
	end
	if total <= 0 then return 'C' end
	local pick = love.math.random() * total
	for _, r in ipairs(OFFER_RARITY_ORDER) do
		local w = math.max(0, tonumber(weights[r] or 0) or 0)
		if pick < w then return r end
		pick = pick - w
	end
	return 'C'
end

local function collectOfferPool(rarity, activeSet, pickedSet, legendPicked)
	local pool = {}
	for _, d in ipairs(defs) do
		local key = d.key or d.id
		local id = d.id
		local isPicked = (key and pickedSet[key]) or (id and pickedSet[id])
		local isActive = (key and activeSet[key]) or (id and activeSet[id])
		local rarityOk = (d.rarity or 'C') == rarity
		local legendOk = (d.rarity ~= 'L') or (not legendPicked)
		if rarityOk and legendOk and key and (not isPicked) and (not isActive) and isCoreUnlocked(d) then
			table.insert(pool, d)
		end
	end
	if #pool > 1 then shuffle(pool) end
	return pool
end

local function pickOfferByRarity(rolledRarity, activeSet, pickedSet, legendPicked)
	local startIdx = OFFER_RARITY_INDEX[rolledRarity] or 1
	for idx = startIdx, 1, -1 do
		local pool = collectOfferPool(OFFER_RARITY_ORDER[idx], activeSet, pickedSet, legendPicked)
		if pool[1] then return pool[1] end
	end
	for idx = 1, #OFFER_RARITY_ORDER do
		local pool = collectOfferPool(OFFER_RARITY_ORDER[idx], activeSet, pickedSet, legendPicked)
		if pool[1] then return pool[1] end
	end
	return nil
end

local function rollOfferRarityAtLeastUncommon(selectionOrder)
	local weights = getOfferRarityWeights(selectionOrder)
	local total = 0
	for idx = 2, #OFFER_RARITY_ORDER do
		local rarity = OFFER_RARITY_ORDER[idx]
		total = total + math.max(0, tonumber(weights[rarity] or 0) or 0)
	end
	if total <= 0 then return 'U' end
	local pick = love.math.random() * total
	for idx = 2, #OFFER_RARITY_ORDER do
		local rarity = OFFER_RARITY_ORDER[idx]
		local weight = math.max(0, tonumber(weights[rarity] or 0) or 0)
		if pick < weight then return rarity end
		pick = pick - weight
	end
	return 'U'
end

local function pickOfferAtLeastUncommon(selectionOrder, activeSet, pickedSet, legendPicked)
	local rolledRarity = rollOfferRarityAtLeastUncommon(selectionOrder)
	local startIdx = math.max(2, OFFER_RARITY_INDEX[rolledRarity] or 2)
	for idx = startIdx, 2, -1 do
		local pool = collectOfferPool(OFFER_RARITY_ORDER[idx], activeSet, pickedSet, legendPicked)
		if pool[1] then return pool[1] end
	end
	for idx = 2, #OFFER_RARITY_ORDER do
		local pool = collectOfferPool(OFFER_RARITY_ORDER[idx], activeSet, pickedSet, legendPicked)
		if pool[1] then return pool[1] end
	end
	return nil
end

-- Public: offer core definitions for the selection modal.
-- Each slot rolls rarity first, then picks a unique unlocked non-owned core from that rarity.
function M.offer(n, selectionOrder, guaranteeFirstUncommon)
	n = math.max(1, math.floor(tonumber(n or 3) or 3))
	local order = math.max(1, math.floor(tonumber(selectionOrder or 1) or 1))
	local activeSet = {}
	for _, inst in ipairs(state.active) do
		addCoreKeyAliases(activeSet, inst)
	end
	local out = {}
	local pickedSet = {}
	local legendPicked = false
	for i = 1, n do
		local forceUncommon = guaranteeFirstUncommon == true and order == 1 and i == 1
		local def = forceUncommon
			and pickOfferAtLeastUncommon(order, activeSet, pickedSet, legendPicked)
			or pickOfferByRarity(rollOfferRarity(order), activeSet, pickedSet, legendPicked)
		if not def then break end
		out[i] = def
		addCoreKeyAliases(pickedSet, def)
		if def.rarity == 'L' then legendPicked = true end
	end
	return out
end

-- Public: activate a selected core starting on waveIdNext; sets expiry at waveIdNext + duration - 1
function M.select(def, waveIdNext)
	if not def then return end
	local wid = tonumber(waveIdNext or 0) or 0
	local duration = tonumber(def.duration or 0) or 0
	local inst = {
		def = def,
		key = def.key or def.id,
		stacks = 0,
		maxStacks = 3,
		expiryWave = (duration > 0 and wid + duration - 1) or math.huge,
	}
	table.insert(state.active, inst)
	-- UI: mark as newly added so inventory can play spawn VFX like units
	do
		local _, col = M.getRarity(def)
		inst._uiSpawnVFX = {
			startT = love.timer and love.timer.getTime and love.timer.getTime() or 0,
			-- phase duration triplet; pull from ui.coreEquipped.fx.spawn if available
			-- fallback to previous shorter defaults if config not loaded yet
			dur = (function()
				local okCfg, uiCfg = pcall(require, 'src.ui.config')
				if okCfg and uiCfg and uiCfg._active then -- if config returns instance pattern adjust accordingly (may not)
					-- not used; fallback path below
				end
				-- Attempt to access global ui instance set by main init
				local okMain, mainUi = pcall(function() return _G.ui end)
				if okMain and mainUi and mainUi.coreEquipped and mainUi.coreEquipped.fx and mainUi.coreEquipped.fx.spawn then
					local sp = mainUi.coreEquipped.fx.spawn
					local d = sp.dur or {0.60,0.50,0.40}
					local mul = sp.mul or 1.0
					return { (d[1] or 0.60)*mul, (d[2] or 0.50)*mul, (d[3] or 0.40)*mul }
				end
				return { 0.60, 0.50, 0.40 }
			end)(),
			tint = { (col and col[1]) or 1, (col and col[2]) or 1, (col and col[3]) or 1 },
		}
	end
end

-- Internal: compute extra force-win probability for current spin from active cores
local function computeSpinWinProbBoost(curWave)
	purgeExpired(curWave)
	local boost = 0
	for _, inst in ipairs(state.active) do
		local key = inst.key
	end
	if boost > 0.80 then boost = 0.80 end -- just in case; hard cap safety
	return boost
end

-- Helper: clear all per-spin UI active/sustain flags (call after spin result processed)
local function clearUiSpinFlags()
    for _, inst in ipairs(state.active) do
        inst._uiActiveThisSpin = nil
        inst._uiSustainSpin = nil
    end
end

local function pickUniqueGridCells(n)
	local cells = {}
	for row = 1, 3 do
		for col = 1, 3 do
			table.insert(cells, { row = row, col = col })
		end
	end
	shuffle(cells)
	local out = {}
	local count = math.max(0, math.min(#cells, math.floor(tonumber(n or 0) or 0)))
	for i = 1, count do
		out[i] = cells[i]
	end
	return out
end

local function resolveLineSymbol(a, b, c)
	if not a or not b or not c then return nil end
	if a == 'Blank' or b == 'Blank' or c == 'Blank' then return nil end
	local base = nil
	local jokerCount = 0
	for _, sym in ipairs({ a, b, c }) do
		if sym == 'Joker' or sym == 'J' then
			jokerCount = jokerCount + 1
		elseif not base then
			base = sym
		elseif sym ~= base then
			return nil
		end
	end
	if jokerCount == 3 then return nil end
	return base
end

local function chooseJokerWinningLineSymbol(result, grid)
	if not (result and result.winningLines and type(result.winningLines) == 'table' and grid) then return nil end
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
	local candidates = {}
	for _, id in ipairs(result.winningLines) do
		local line = lines[id]
		if line then
			local symbols = {
				grid[line[1][1]] and grid[line[1][1]][line[1][2]],
				grid[line[2][1]] and grid[line[2][1]][line[2][2]],
				grid[line[3][1]] and grid[line[3][1]][line[3][2]],
			}
			local hasJoker = false
			for _, sym in ipairs(symbols) do
				if sym == 'Joker' or sym == 'J' then
					hasJoker = true
					break
				end
			end
			if hasJoker then
				local resolved = resolveLineSymbol(symbols[1], symbols[2], symbols[3])
				if resolved then table.insert(candidates, resolved) end
			end
		end
	end
	if #candidates <= 0 then return nil end
	return candidates[love.math.random(1, #candidates)]
end

-- Public: called right before a spin is started; apply temporary modifiers for this spin
-- ctx = { waveId = currentWaveId }
function M.prepareSpin(ctx)
	local wid = (ctx and tonumber(ctx.waveId or 0)) or 0
	local base = (constants and constants.slot and constants.slot.forceWinProb) or 0
	if state._baseForceProb == nil then state._baseForceProb = base end
	-- Clear per-spin UI flags
	for _, inst in ipairs(state.active) do
		inst._uiActiveThisSpin = nil
		inst._uiTrigger = nil
		inst._uiSustainSpin = nil
	end
	-- Entropy Spoon: if it just triggered an auto reroll, sustain the icon pulse during this spin
	for _, inst in ipairs(state.active) do
		if inst.key == 'EntropySpoon' and inst._entropySustainNext then
			inst._uiActiveThisSpin = true
			inst._uiSustainSpin = true
			-- clear the marker so it only sustains for this one reroll spin
			inst._entropySustainNext = nil
		end
	end
	for _, inst in ipairs(state.active) do
		if ctx and ctx.isPaidSpin == true and inst.key == 'FinalTrail' and tonumber(ctx.paidSpinIndex or 0) == 4 and (inst._finalTrailUsedWave or -1) ~= wid then
			inst._uiActiveThisSpin = true
			inst._uiSustainSpin = true
			inst._uiTrigger = true
		end
	end
	local jokerChance = 0
	local forceJokerCell = nil
	local forceCells = nil
	for _, inst in ipairs(state.active) do
		if inst.key == 'JokerSeed' then
			jokerChance = jokerChance + 0.02
			inst._uiActiveThisSpin = true
			inst._uiSustainSpin = true
		elseif inst.key == 'Wildcard' then
			jokerChance = jokerChance + 0.03
			inst._uiActiveThisSpin = true
			inst._uiSustainSpin = true
		elseif inst.key == 'TornNote' then
			inst._tornNoteSpinCount = (tonumber(inst._tornNoteSpinCount or 0) or 0) + 1
			if (inst._tornNoteSpinCount % 6) == 0 then
				forceJokerCell = {
					row = love.math.random(1, 3),
					col = love.math.random(1, 3),
				}
				inst._uiActiveThisSpin = true
				inst._uiSustainSpin = true
				inst._uiTrigger = true
			end
		elseif inst.key == 'BlackNote' then
			if ctx and ctx.isFirstSpin == true and (inst._blackNoteUsedWave or -1) ~= wid then
				inst._blackNoteUsedWave = wid
				if not forceJokerCell then
					forceJokerCell = {
						row = love.math.random(1, 3),
						col = love.math.random(1, 3),
					}
				end
				inst._uiActiveThisSpin = true
				inst._uiSustainSpin = true
				inst._uiTrigger = true
			end
		elseif inst.key == 'BloodlineSeal' then
			local sym = inst._bloodlinePendingSym
			if ctx and ctx.isPaidSpin == true and sym then
				forceCells = forceCells or {}
				for _, cell in ipairs(pickUniqueGridCells(3)) do
					table.insert(forceCells, {
						row = cell.row,
						col = cell.col,
						symbol = sym,
					})
				end
				inst._bloodlinePendingSym = nil
				inst._uiActiveThisSpin = true
				inst._uiSustainSpin = true
				inst._uiTrigger = true
			end
		end
	end
	jokerChance = math.max(0, math.min(0.05, jokerChance))
	local add = computeSpinWinProbBoost(wid)
	-- Purusa's Verdict: apply +15% one-shot chance on the first spin of the wave
	for _, inst in ipairs(state.active) do
		if inst.key == 'PurusaVerdict' and (inst._purusaUsedWave or -1) ~= wid then
			-- Arm one-shot boost and jackpot attempt for THIS spin only
			inst._nextWinBoost = math.max(inst._nextWinBoost or 0, 0.15)
			inst._purusaUsedWave = wid
			inst._purusaArmJackpot = true -- mark to roll 0.4% and show UI only this spin
		end
	end
	-- One-shot next-spin win boosts
	local oneShot = 0
	for _, inst in ipairs(state.active) do
		if inst._nextWinBoost and inst._nextWinBoost > 0 then
			-- UI: this spin consumes a boost -> trigger + active + sustain during spin
			inst._uiActiveThisSpin = true
			inst._uiSustainSpin = true
			inst._uiTrigger = true
			oneShot = oneShot + inst._nextWinBoost
			inst._nextWinBoost = nil -- consume
		end
	end
	local newp = math.max(0, math.min(1, base + add + oneShot))
	constants.slot.forceWinProb = newp
	state._appliedThisSpin = true

	local forceExact = nil
	-- Resonoscope: if armed from previous result, roll 3% to force a jackpot on this spin (once per wave arming)
	for _, inst in ipairs(state.active) do
		if inst.key == 'Resonoscope' and inst._resonoJackpotNext then
			-- Visually mark attempt on this spin
			inst._uiActiveThisSpin = true
			inst._uiSustainSpin = true
			-- consume flag regardless of success; only immediate next spin
			inst._resonoJackpotNext = nil
			if love.math.random() < 0.03 then
				forceExact = 5
				-- UI: trigger pulse only on success
				inst._uiTrigger = true
			end
		end
	end
	-- Purusa's Verdict: on the first spin of the wave ONLY, roll 0.4% to force a jackpot
	-- Use a per-spin arm flag so UI effect doesn't repeat on later spins in the same wave
	for _, inst in ipairs(state.active) do
		if inst.key == 'PurusaVerdict' and inst._purusaArmJackpot then
			-- Mark attempt visually for this spin only
			inst._uiActiveThisSpin = true
			inst._uiSustainSpin = true
			if love.math.random() < 0.004 then
				forceExact = 5
				inst._uiTrigger = true
			end
			-- consume arm so subsequent spins this wave don't re-show the attempt UI
			inst._purusaArmJackpot = nil
		end
	end

	-- Oracle's Sigil: Every 6th spin while active, +15% chance to force a jackpot; then reset the counter
	for _, inst in ipairs(state.active) do
		if inst.key == 'OracleSigil' then
			inst._oracleCount = math.max(0, (inst._oracleCount or 0)) + 1
			if (inst._oracleCount % 6) == 0 then
				-- Visually mark attempt on this spin and sustain during spin
				inst._uiActiveThisSpin = true
				inst._uiSustainSpin = true
				-- Roll 1% to force jackpot (5 lines)
				if love.math.random() < 0.01 then
					forceExact = 5
					inst._uiTrigger = true
				end
				-- Reset after activation (regardless of success)
				inst._oracleCount = 0
			end
		end
	end

	-- Reverse Shell: if armed by 3 consecutive failures, guarantee a win on this spin (one-shot)
	local forceWinOnce = false
	for _, inst in ipairs(state.active) do
		if inst.key == 'ReverseShell' and inst._forceNextWinOnce then
			inst._uiActiveThisSpin = true
			inst._uiSustainSpin = true
			inst._uiTrigger = true
			forceWinOnce = true
			inst._forceNextWinOnce = nil -- consume
		end
	end

	-- Mirage Goblet: after a jackpot, for the next 3 spins, increase chance that the jackpot symbol appears again (+5% absolute)
	-- Implementation: temporarily bias constants.slot.symbolWeights toward the stored target symbol by +5% absolute probability, then revert after spin.
	local function deepCopyWeights(src)
		if not src then return nil end
		local t = {}
		for k,v in pairs(src) do t[k] = v end
		return t
	end
	local function applySymbolBias(baseW, targetSym, plusProb)
		if not baseW or not targetSym or not plusProb or plusProb <= 0 then return baseW end
		-- Compute normalized probabilities from weights
		local sum = 0
		for _,v in pairs(baseW) do sum = sum + (tonumber(v or 0) or 0) end
		if sum <= 1e-9 then return baseW end
		local probs = {}
		for k,v in pairs(baseW) do probs[k] = (tonumber(v or 0) or 0) / sum end
		local p0 = probs[targetSym] or 0
		local p1 = math.max(0, math.min(1, p0 + plusProb))
		-- Scale other symbols to keep total = 1
		local scale = (1 - p1)
		local denom = (1 - p0)
		if denom <= 1e-9 then denom = 1 end
		scale = scale / denom
		local out = {}
		for k,p in pairs(probs) do
			if k == targetSym then out[k] = p1 else out[k] = p * scale end
		end
		-- Convert back to weights that sum ~1 (randSymbol normalizes anyway)
		return out
	end
	for _, inst in ipairs(state.active) do
		if inst.key == 'MirageGoblet' and (inst._mirageSpins or 0) > 0 and inst._mirageTargetSym then
			-- Ensure base weights cached once
			if not state._baseSymbolWeights then
				state._baseSymbolWeights = deepCopyWeights(constants.slot.symbolWeights)
			end
			-- Apply +5% absolute probability bias toward target symbol
			local biased = applySymbolBias(state._baseSymbolWeights, inst._mirageTargetSym, 0.05)
			if biased then
				constants.slot.symbolWeights = deepCopyWeights(biased)
				state._weightsApplied = true
				-- Mark UI as active for this spin
				inst._uiActiveThisSpin = true
				inst._uiSustainSpin = true
				-- Consume one charge (spin)
				inst._mirageSpins = math.max(0, (inst._mirageSpins or 0) - 1)
			end
		end
	end
	for _, inst in ipairs(state.active) do
		if ctx and ctx.isPaidSpin == true and inst.key == 'Rootshroom' and inst._rootshroomTargetSym then
			if not state._baseSymbolWeights then
				state._baseSymbolWeights = deepCopyWeights(constants.slot.symbolWeights)
			end
			local biased = applySymbolBias(constants.slot.symbolWeights, inst._rootshroomTargetSym, 0.12)
			if biased then
				constants.slot.symbolWeights = deepCopyWeights(biased)
				state._weightsApplied = true
				inst._uiActiveThisSpin = true
				inst._uiSustainSpin = true
				inst._uiTrigger = true
				inst._rootshroomTargetSym = nil
			end
		end
	end
	for _, inst in ipairs(state.active) do
		if ctx and ctx.isPaidSpin == true and inst.key == 'DiagonalCore' and inst._diagonalTargetSym then
			if not state._baseSymbolWeights then
				state._baseSymbolWeights = deepCopyWeights(constants.slot.symbolWeights)
			end
			local biased = applySymbolBias(constants.slot.symbolWeights, inst._diagonalTargetSym, 0.10)
			if biased then
				constants.slot.symbolWeights = deepCopyWeights(biased)
				state._weightsApplied = true
				inst._uiActiveThisSpin = true
				inst._uiSustainSpin = true
				inst._uiTrigger = true
				inst._diagonalTargetSym = nil
			end
		end
	end
	for _, inst in ipairs(state.active) do
		if inst.key == 'HarvestFlag' and inst._harvestWaveId == wid and inst._harvestTargetSym then
			if not state._baseSymbolWeights then
				state._baseSymbolWeights = deepCopyWeights(constants.slot.symbolWeights)
			end
			local biased = applySymbolBias(constants.slot.symbolWeights, inst._harvestTargetSym, 0.08)
			if biased then
				constants.slot.symbolWeights = deepCopyWeights(biased)
				state._weightsApplied = true
				inst._uiActiveThisSpin = true
				inst._uiSustainSpin = true
			end
		end
	end
	for _, inst in ipairs(state.active) do
		if inst.key == 'OldCrown' and inst._oldCrownTargetSym then
			if not state._baseSymbolWeights then
				state._baseSymbolWeights = deepCopyWeights(constants.slot.symbolWeights)
			end
			local biased = applySymbolBias(constants.slot.symbolWeights, inst._oldCrownTargetSym, 0.05)
			if biased then
				constants.slot.symbolWeights = deepCopyWeights(biased)
				state._weightsApplied = true
				inst._uiActiveThisSpin = true
				inst._uiSustainSpin = true
			end
		end
	end
	local costStepReduction = 0
	for _, inst in ipairs(state.active) do
		if ctx and ctx.isPaidSpin == true and inst.key == 'VerticalCore' and inst._verticalCostStepReduction == true then
			local step = math.max(0, tonumber(ctx and ctx.spinCostStep or 0) or 0)
			costStepReduction = math.max(costStepReduction, step)
			inst._uiActiveThisSpin = true
			inst._uiSustainSpin = true
			inst._uiTrigger = true
			inst._verticalCostStepReduction = nil
		end
	end
	local priceDiscount = 0
	for _, inst in ipairs(state.active) do
		if ctx and ctx.isPaidSpin == true and inst.key == 'HorizontalCore' and (inst._horizontalDiscountPending or 0) > 0 then
			priceDiscount = math.max(priceDiscount, tonumber(inst._horizontalDiscountPending or 0) or 0)
			inst._uiActiveThisSpin = true
			inst._uiSustainSpin = true
			inst._uiTrigger = true
			inst._horizontalDiscountPending = nil
		elseif ctx and ctx.isPaidSpin == true and inst.key == 'FinalTrail' and tonumber(ctx.paidSpinIndex or 0) == 4 and (inst._finalTrailUsedWave or -1) ~= wid then
			priceDiscount = math.max(priceDiscount, 0.50)
			inst._finalTrailUsedWave = wid
			inst._uiActiveThisSpin = true
			inst._uiSustainSpin = true
			inst._uiTrigger = true
		elseif ctx and ctx.isPaidSpin == true and inst.key == 'NutrientLeaf' and (inst._nutrientDiscountPending or 0) > 0 then
			priceDiscount = math.max(priceDiscount, tonumber(inst._nutrientDiscountPending or 0) or 0)
			inst._uiActiveThisSpin = true
			inst._uiSustainSpin = true
			inst._uiTrigger = true
			inst._nutrientDiscountPending = nil
		elseif ctx and ctx.isPaidSpin == true and inst.key == 'ResonoscopeChain' and (inst._resonoChainDiscountPending or 0) > 0 then
			priceDiscount = math.max(priceDiscount, tonumber(inst._resonoChainDiscountPending or 0) or 0)
			inst._uiActiveThisSpin = true
			inst._uiSustainSpin = true
			inst._uiTrigger = true
			inst._resonoChainDiscountPending = nil
		elseif ctx and ctx.isPaidSpin == true and inst.key == 'EntropySpoonFreeSpin' and (inst._entropyFreeDiscountPending or 0) > 0 then
			priceDiscount = math.max(priceDiscount, tonumber(inst._entropyFreeDiscountPending or 0) or 0)
			inst._uiActiveThisSpin = true
			inst._uiSustainSpin = true
			inst._uiTrigger = true
			inst._entropyFreeDiscountPending = nil
		elseif ctx and ctx.isPaidSpin == true and inst.key == 'RewindClock' and (inst._rewindCostReductionPending or 0) > 0 then
			inst._uiActiveThisSpin = true
			inst._uiSustainSpin = true
			inst._uiTrigger = true
			inst._rewindCostReductionPending = nil
		end
	end
	local rewardMul = 1
	-- Prosperfang: if armed from 3-win streak, apply ally stat multiplier for this spin and consume
	local allyStatMul = 1
	for _, inst in ipairs(state.active) do
		if inst.key == 'Prosperfang' and inst._prosperNextMul and inst._prosperNextMul > 1 then
			allyStatMul = math.max(allyStatMul, inst._prosperNextMul or 1)
			inst._prosperNextMul = nil
			-- UI: show as active during this spin (no trigger pulse)
			inst._uiActiveThisSpin = true
			inst._uiSustainSpin = true
		end
	end
	local prismConvertChance = 0
	local lockedReels = nil
	return {
		forceWinProb = newp,
		boost = add,
		boostOneShot = oneShot,
		rewardMul = rewardMul,
		forceExactWinningLines = forceExact,
		allyStatMul = allyStatMul,
		forceWinOnce = forceWinOnce,
		prismConvertChance = prismConvertChance,
		lockedReels = lockedReels,
		costStepReduction = costStepReduction,
		priceDiscount = priceDiscount,
		jokerChance = jokerChance,
		forceJokerCell = forceJokerCell,
		forceCells = forceCells,
	}
end

local function pickWeightedSymbol()
	local weights = (constants and constants.slot and constants.slot.symbolWeights) or {}
	local order = { 'W', 'A', 'S', 'M', 'H', 'D' }
	local sum = 0
	for _, key in ipairs(order) do
		sum = sum + math.max(0, tonumber(weights[key] or 0) or 0)
	end
	if sum <= 0 then
		return order[love.math.random(1, #order)]
	end
	local roll = love.math.random() * sum
	for _, key in ipairs(order) do
		local w = math.max(0, tonumber(weights[key] or 0) or 0)
		if roll < w then return key end
		roll = roll - w
	end
	return order[#order]
end

local function buildRerollTargetForColumn(grid, col)
	local target = {}
	for row = 1, 3 do
		target[row] = pickWeightedSymbol()
	end
	return { col = col, targetFinalSymbols = target }
end

local function computeWinners(grid)
	local winners = {}
	local winSymbol = nil
	if not grid then return winners, winSymbol end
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
	for i, line in ipairs(lines) do
		local a = grid[line[1][1]] and grid[line[1][1]][line[1][2]]
		local b = grid[line[2][1]] and grid[line[2][1]][line[2][2]]
		local c = grid[line[3][1]] and grid[line[3][1]][line[3][2]]
		local sym = resolveLineSymbol(a, b, c)
		if sym then
			table.insert(winners, i)
			winSymbol = winSymbol or sym
		end
	end
	return winners, winSymbol
end

local chooseWinningSymbolWithGridCountAtLeast

function M.applyPostEvaluate(result, ctx)
	if not (result and result.checked) then return false end
	if not (ctx and ctx.grid) then return false end
	local wid = tonumber(ctx.waveId or 0) or 0
	purgeExpired(wid)
	if result.won == true then
		for _, inst in ipairs(state.active) do
			if inst.key == 'EchoLantern' then
				local sym = result.symbol
				if sym then
					if inst._echoLanternLastWinSym == sym then
						result._coreExtraSpawnPending = true
						result._coreExtraSpawnConsumed = false
						result._coreExtraSpawnSym = sym
						inst._uiTrigger = true
					end
					inst._echoLanternLastWinSym = sym
				end
			elseif inst.key == 'ResonantAnvil' then
				local sym = chooseWinningSymbolWithGridCountAtLeast(result, ctx and ctx.grid, 4)
				if sym then
					result._coreExtraSpawnPending = true
					result._coreExtraSpawnConsumed = false
					result._coreExtraSpawnSym = sym
					result._coreExtraSpawnNoAbsorbEssence = true
					inst._uiTrigger = true
				end
			elseif inst.key == 'SplinteredTorch' then
				local lineCount = 0
				if result and result.winningLines and type(result.winningLines) == 'table' then
					for _ in ipairs(result.winningLines) do lineCount = lineCount + 1 end
				end
				if lineCount >= 2 then
					local sym = result.symbol
					if sym then
						result._coreExtraSpawnPending = true
						result._coreExtraSpawnConsumed = false
						result._coreExtraSpawnSym = sym
						result._coreExtraSpawnNoAbsorbEssence = true
						inst._uiTrigger = true
					end
				end
			elseif inst.key == 'Wildcard' then
				local sym = chooseJokerWinningLineSymbol(result, ctx.grid)
				if sym then
					result._coreExtraSpawnPending = true
					result._coreExtraSpawnConsumed = false
					result._coreExtraSpawnSym = sym
					result._coreExtraSpawnNoAbsorbEssence = true
				end
			end
		end
		return false
	end
	for _, inst in ipairs(state.active) do
		if inst.key == 'TwistedBell' and ctx.isFirstPaidSpin == true and (inst._twistedBellUsedWave or -1) ~= wid then
			inst._twistedBellUsedWave = wid
			inst._uiTrigger = true
			inst._uiActiveThisSpin = true
			inst._uiSustainSpin = true
			inst._uiPulseT0 = love.timer and love.timer.getTime and love.timer.getTime() or 0
			inst._uiPulseDur = 0.65
			local rerollSpecs = {
				buildRerollTargetForColumn(ctx.grid, 1),
				buildRerollTargetForColumn(ctx.grid, 2),
				buildRerollTargetForColumn(ctx.grid, 3),
			}
			if ctx.deferAnimation == true then
				return {
					key = inst.key,
					inst = inst,
					reels = rerollSpecs,
				}
			end
			local grid = ctx.grid
			for _, rerollSpec in ipairs(rerollSpecs) do
				local col = rerollSpec.col
				for row = 1, 3 do
					grid[row] = grid[row] or {}
					grid[row][col] = rerollSpec.targetFinalSymbols[row]
				end
			end
			local winners, winSymbol = computeWinners(grid)
			result.checked = true
			result.won = #winners > 0
			result.winningLines = winners
			result.symbol = winSymbol
			result.newWinningLines = nil
			result.visibleWinningLines = nil
			result.highlightActive = false
			result.ht = 0
			result.fxStarted = false
			result._twistedBellRerolled = true
			return true
		end
	end
	return false
end

local applyDoubleLedgerWin

function M.onNudgeComplete(result, ctx)
	local wid = tonumber(ctx and ctx.waveId or 0) or 0
	purgeExpired(wid)
	local hasNewWin = result and result.won == true
	local out = nil
	if hasNewWin then
		local ledgerWid = tonumber(ctx and (ctx.spinWaveId or ctx.waveId) or 0) or 0
		local spinKey = ctx and ctx.spinKey or nil
		for _, inst in ipairs(state.active) do
			if inst.key == 'DoubleLedger' then
				out = applyDoubleLedgerWin(inst, ledgerWid, out, spinKey)
			end
		end
		return out
	end
	for _, inst in ipairs(state.active) do
		if inst.key == 'SpareBattery' and (inst._spareBatteryUsedWave or -1) ~= wid then
			inst._spareBatteryUsedWave = wid
			inst._uiTrigger = true
			inst._uiActiveThisSpin = true
			inst._uiSustainSpin = true
			return {
				key = inst.key,
				inst = inst,
				refundNudge = true,
			}
		end
	end
	return nil
end

function M.onAbsorb(ctx)
	local wid = tonumber(ctx and ctx.waveId or 0) or 0
	local info = ctx and ctx.info or nil
	purgeExpired(wid)
	local out = nil
	for _, inst in ipairs(state.active) do
		if inst.key == 'NutrientLeaf' and (inst._nutrientWaveId or -1) ~= wid then
			inst._nutrientWaveId = wid
			inst._nutrientDiscountPending = math.max(tonumber(inst._nutrientDiscountPending or 0) or 0, 0.50)
			inst._uiTrigger = true
		elseif inst.key == 'OldCrown' and not inst._oldCrownUsed then
			local oldRank = tonumber(info and info.oldRank or 1) or 1
			local newRank = tonumber(info and info.newRank or ((info and info.absorber and info.absorber.rank) or 1)) or 1
			local newPending = tonumber(info and info.newPending or ((info and info.absorber and info.absorber.pendingRank) or newRank)) or newRank
			local achievedRank = math.max(newRank, newPending)
			local sym = info and info.absorber and info.absorber.sym
			if oldRank < 2 and achievedRank >= 2 and sym and sym ~= 'Blank' then
				inst._oldCrownUsed = true
				inst._oldCrownTargetSym = sym
				inst._uiTrigger = true
			end
		elseif inst.key == 'BloodlineSeal' then
			if (inst._bloodlineUsedWave or -1) ~= wid then
				local sym = info and info.victim and info.victim.sym
				if sym and sym ~= 'Blank' and sym ~= 'Joker' and sym ~= 'J' then
					inst._bloodlineUsedWave = wid
					inst._bloodlinePendingSym = sym
					inst._uiTrigger = true
				end
			end
		end
	end
	return out
end

local function chooseRootshroomTargetSymbol(grid)
	if not grid then return nil end
	local counts = {}
	local bestSyms = {}
	local bestCount = 0
	for row = 1, 3 do
		for col = 1, 3 do
			local sym = grid[row] and grid[row][col]
			if sym and sym ~= 'Blank' and sym ~= 'Joker' and sym ~= 'J' then
				counts[sym] = (counts[sym] or 0) + 1
			end
		end
	end
	for sym, count in pairs(counts) do
		if count > bestCount then
			bestCount = count
			bestSyms = { sym }
		elseif count == bestCount then
			table.insert(bestSyms, sym)
		end
	end
	if #bestSyms <= 0 then return nil end
	return bestSyms[love.math.random(1, #bestSyms)]
end

local function hasGridSymbolCountAtLeast(grid, threshold)
	if not grid then return false end
	local need = math.max(1, math.floor(tonumber(threshold or 1) or 1))
	local counts = {}
	for row = 1, 3 do
		for col = 1, 3 do
			local sym = grid[row] and grid[row][col]
			if sym and sym ~= 'Blank' and sym ~= 'Joker' and sym ~= 'J' then
				local n = (counts[sym] or 0) + 1
				if n >= need then return true end
				counts[sym] = n
			end
		end
	end
	return false
end

local function chooseDiagonalWinSymbol(result, grid)
	if not (result and result.winningLines and type(result.winningLines) == 'table' and grid) then return nil end
	local diagonalLines = {
		[4] = { {1,1}, {2,2}, {3,3} },
		[5] = { {1,3}, {2,2}, {3,1} },
	}
	local candidates = {}
	for _, id in ipairs(result.winningLines) do
		local line = diagonalLines[id]
		if line then
			local a = grid[line[1][1]] and grid[line[1][1]][line[1][2]]
			local b = grid[line[2][1]] and grid[line[2][1]][line[2][2]]
			local c = grid[line[3][1]] and grid[line[3][1]][line[3][2]]
			local sym = resolveLineSymbol(a, b, c)
			if sym then
				table.insert(candidates, sym)
			end
		end
	end
	if #candidates <= 0 then return nil end
	return candidates[love.math.random(1, #candidates)]
end

local function chooseFirstWinSymbol(result, grid)
	if result and result.symbol and result.symbol ~= 'Blank' then return result.symbol end
	if not (result and result.winningLines and type(result.winningLines) == 'table' and grid) then return nil end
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
	local id = result.winningLines[1]
	local line = id and lines[id]
	if not line then return nil end
	local a = grid[line[1][1]] and grid[line[1][1]][line[1][2]]
	local b = grid[line[2][1]] and grid[line[2][1]][line[2][2]]
	local c = grid[line[3][1]] and grid[line[3][1]][line[3][2]]
	local sym = resolveLineSymbol(a, b, c)
	if sym then return sym end
	return nil
end

local function countGridSymbol(grid, targetSym)
	if not (grid and targetSym) then return 0 end
	local n = 0
	for row = 1, 3 do
		for col = 1, 3 do
			if grid[row] and grid[row][col] == targetSym then
				n = n + 1
			end
		end
	end
	return n
end

function chooseWinningSymbolWithGridCountAtLeast(result, grid, threshold)
	if not grid then return nil end
	local need = math.max(1, math.floor(tonumber(threshold or 1) or 1))
	local candidates = {}
	local seen = {}
	local function add(sym)
		if sym and sym ~= 'Blank' and sym ~= 'Joker' and sym ~= 'J' and not seen[sym] then
			seen[sym] = true
			table.insert(candidates, sym)
		end
	end
	add(result and result.symbol)
	if result and result.winningLines and type(result.winningLines) == 'table' then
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
		for _, id in ipairs(result.winningLines) do
			local line = lines[id]
			if line then
				local a = grid[line[1][1]] and grid[line[1][1]][line[1][2]]
				local b = grid[line[2][1]] and grid[line[2][1]][line[2][2]]
				local c = grid[line[3][1]] and grid[line[3][1]][line[3][2]]
				add(resolveLineSymbol(a, b, c))
			end
		end
	end
	for _, sym in ipairs(candidates) do
		if countGridSymbol(grid, sym) >= need then
			return sym
		end
	end
	return nil
end

local function hasVerticalWin(result)
	if not (result and result.winningLines and type(result.winningLines) == 'table') then return false end
	for _, id in ipairs(result.winningLines) do
		if id == 6 or id == 7 or id == 8 then return true end
	end
	return false
end

local function hasHorizontalWin(result)
	if not (result and result.winningLines and type(result.winningLines) == 'table') then return false end
	for _, id in ipairs(result.winningLines) do
		if id == 1 or id == 2 or id == 3 then return true end
	end
	return false
end

local function countWinningLines(result)
	if not (result and result.winningLines and type(result.winningLines) == 'table') then return 0 end
	local n = 0
	for _ in ipairs(result.winningLines) do n = n + 1 end
	return n
end

function applyDoubleLedgerWin(inst, wid, out, spinKey)
	if not inst then return out end
	if (inst._doubleLedgerWinWave or -1) ~= wid then
		inst._doubleLedgerWinWave = wid
		inst._doubleLedgerWinCount = 0
		inst._doubleLedgerLastSpinKey = nil
	end
	if spinKey and inst._doubleLedgerLastSpinKey == spinKey then
		return out
	end
	inst._doubleLedgerLastSpinKey = spinKey
	inst._doubleLedgerWinCount = math.max(0, tonumber(inst._doubleLedgerWinCount or 0) or 0) + 1
	if inst._doubleLedgerWinCount >= 2 and (inst._doubleLedgerUsedWave or -1) ~= wid then
		inst._doubleLedgerUsedWave = wid
		inst._uiTrigger = true
		out = out or {}
		out.freeShopReroll = true
	end
	return out
end

-- Public: called after the spin fully resolves (win/lose known)
-- result = { checked=true, won=bool, ... }, ctx = { waveId = currentWaveId }
function M.onSpinResult(result, ctx)
	-- Revert temporary force-win probability to base
	if state._appliedThisSpin then
		local base = (state._baseForceProb ~= nil) and state._baseForceProb or ((constants and constants.slot and constants.slot.forceWinProb) or 0)
		constants.slot.forceWinProb = base
		state._appliedThisSpin = nil
	end
	-- Revert temporary symbol weight bias to base if applied
	if state._weightsApplied and state._baseSymbolWeights then
		constants.slot.symbolWeights = state._baseSymbolWeights
		state._weightsApplied = false
	end

	local wid = (ctx and tonumber(ctx.waveId or 0)) or 0
	purgeExpired(wid)
	local won = result and result.checked and (result.won == true)
	local isPaidSpin = ctx and ctx.isPaidSpin == true
	local out = nil
	for _, inst in ipairs(state.active) do
		if inst.key == 'Rootshroom' then
			if not isPaidSpin then
				-- Rootshroom is based on paid spin failures only.
			elseif not won then
				inst._rootshroomFails = (inst._rootshroomFails or 0) + 1
				if inst._rootshroomFails >= 2 then
					inst._rootshroomTargetSym = chooseRootshroomTargetSymbol(ctx and ctx.grid)
					inst._rootshroomFails = 0
				end
			end
		elseif inst.key == 'DiagonalCore' then
			if isPaidSpin and won then
				local sym = chooseDiagonalWinSymbol(result, ctx and ctx.grid)
				if sym then
					inst._diagonalTargetSym = sym
				end
			end
		elseif inst.key == 'HarvestFlag' then
			if won and inst._harvestWaveId ~= wid then
				local sym = chooseFirstWinSymbol(result, ctx and ctx.grid)
				if sym then
					inst._harvestWaveId = wid
					inst._harvestTargetSym = sym
					inst._uiTrigger = true
				end
			end
		elseif inst.key == 'EntropySpoonFreeSpin' then
			if isPaidSpin and won and (inst._entropyFreeWaveId or -1) ~= wid then
				inst._entropyFreeWaveId = wid
				inst._entropyFreeDiscountPending = 1.0
				inst._uiTrigger = true
			end
		elseif inst.key == 'ResonoscopeChain' then
			if isPaidSpin and won and (inst._resonoChainUsedWave or -1) ~= wid then
				inst._resonoChainUsedWave = wid
				inst._resonoChainDiscountPending = 0.50
				inst._uiTrigger = true
			end
		elseif inst.key == 'VerticalCore' then
			if isPaidSpin and won and hasVerticalWin(result) then
				inst._uiTrigger = true
				out = out or {}
				local applied = math.max(0, tonumber(ctx and ctx.spinCostIncreaseApplied or 0) or 0)
				out.spinCostRollback = math.max(tonumber(out.spinCostRollback or 0) or 0, applied)
			end
		elseif inst.key == 'Firstflag' then
			-- On the first spin failure of each wave, grant +25% force-win chance on the NEXT spin
			local wid = (ctx and tonumber(ctx.waveId or 0)) or 0
			if won then
				-- Do nothing on wins; the first failure in this wave still can trigger later
			else
				if (inst._firstFailWaveUsed or -1) ~= wid then
					inst._nextWinBoost = math.max(inst._nextWinBoost or 0, 0.25)
					inst._firstFailWaveUsed = wid
				end
			end
		elseif inst.key == 'Rushtrail' then
			-- On each consecutive win, grant +6% for the NEXT spin, stacking up to +30%; reset on failure
			if won then
				inst._rushWins = (inst._rushWins or 0) + 1
				local bonus = 0.06 * math.min(inst._rushWins or 0, 5)
				inst._nextWinBoost = math.max(inst._nextWinBoost or 0, bonus)
			else
				inst._rushWins = 0
			end
		elseif inst.key == 'MultiEchoMirror' then
			if not won and countWinningLines(result) == 0 and hasGridSymbolCountAtLeast(ctx and ctx.grid, 4) and (inst._multiEchoUsedWave or -1) ~= wid then
				inst._multiEchoUsedWave = wid
				inst._uiTrigger = true
				out = out or {}
				out.essence = math.max(tonumber(out.essence or 0) or 0, 1)
			end
		elseif inst.key == 'DoubleLedger' then
			if won then
				out = applyDoubleLedgerWin(inst, wid, out, ctx and ctx.spinKey)
			end
		elseif inst.key == 'HorizontalCore' then
			if isPaidSpin and won and hasHorizontalWin(result) then
				inst._horizontalDiscountPending = 0.40
			end
		elseif inst.key == 'RewindClock' then
			if isPaidSpin and not won then
				inst._rewindCostReductionPending = 25
			end
		elseif inst.key == 'ReboundAxis' then
			if isPaidSpin and not won and tonumber(ctx and ctx.paidSpinIndex or 0) >= 3
					and (inst._reboundAxisUsedWave or -1) ~= wid then
				inst._reboundAxisUsedWave = wid
				inst._uiTrigger = true
				out = out or {}
				out.bonusNudge = math.max(tonumber(out.bonusNudge or 0) or 0, 1)
			end
		elseif inst.key == 'MirageGoblet' then
			-- After a jackpot (5 winning lines), arm next 3 spins to bias toward the jackpot symbol
			local isJackpot = false
			if result and result.winningLines and type(result.winningLines) == 'table' then
				local seen = {}
				for _, id in ipairs(result.winningLines) do seen[id] = true end
				isJackpot = seen[1] and seen[2] and seen[3] and seen[4] and seen[5]
			end
			if isJackpot then
				-- Determine the winning symbol; fallback to grid-derived if missing
				local sym = result and result.symbol
				if (not sym) and ctx and ctx.grid and result and result.winningLines then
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
					local id = result.winningLines[1]
					local L = id and lines[id]
					if L then
						local a = ctx.grid[L[1][1]][L[1][2]]
						local b = ctx.grid[L[2][1]][L[2][2]]
						local c = ctx.grid[L[3][1]][L[3][2]]
						sym = resolveLineSymbol(a, b, c) or sym
					end
				end
				if sym then
					inst._mirageTargetSym = sym
					inst._mirageSpins = 3
				end
			end
		elseif inst.key == 'Resonoscope' then
			-- If the same symbol wins on 3 or more lines in this spin, arm +5% jackpot chance for next spin (once per wave)
			if result and result.winningLines and type(result.winningLines) == 'table' and ctx and ctx.grid then
				local wid = (ctx and tonumber(ctx.waveId or 0)) or 0
				if (inst._resonoUsedWave or -1) ~= wid then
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
					local countBySym = {}
					for _, id in ipairs(result.winningLines) do
						local L = lines[id]
						if L then
							local a = ctx.grid[L[1][1]][L[1][2]]
							local b = ctx.grid[L[2][1]][L[2][2]]
							local c = ctx.grid[L[3][1]][L[3][2]]
							local sym = resolveLineSymbol(a, b, c)
							if sym then
								countBySym[sym] = (countBySym[sym] or 0) + 1
							end
						end
					end
					local qualifies = false
					for _, n in pairs(countBySym) do if n >= 3 then qualifies = true; break end end
					if qualifies then
						inst._resonoJackpotNext = true
						inst._resonoUsedWave = wid
					end
				end
			end
		elseif inst.key == 'Prosperfang' then
			-- Track consecutive wins; on 3rd consecutive win, arm +10% ally stat buff for next spin
			if won then
				inst._pfWins = (inst._pfWins or 0) + 1
				if inst._pfWins >= 3 then
					inst._prosperNextMul = math.max(inst._prosperNextMul or 0, 1.10)
					inst._pfWins = 0 -- reset after arming
				end
			else
				inst._pfWins = 0
			end
		elseif inst.key == 'ReverseShell' then
			-- Track consecutive failures; on 3rd consecutive fail, guarantee next spin win (one-shot)
			if won then
				inst._rsFails = 0
			else
				inst._rsFails = (inst._rsFails or 0) + 1
				if inst._rsFails >= 3 then
					inst._forceNextWinOnce = true
					inst._rsFails = 0
				end
			end
		elseif inst.key == 'EntropySpoon' then
			-- On failure, 10% chance to immediately auto-re-roll (handled by main via result flag)
			if not won then
				if love.math.random() < 0.10 then
					result._coreAutoReroll = true
					-- UI: pulse to indicate auto reroll triggered
					inst._uiTrigger = true
					-- Sustain icon pulse on the upcoming reroll spin
					inst._entropySustainNext = true
				end
			end
		end
	end
	-- Clear per-spin UI flags so effects don't persist after spin ends
	clearUiSpinFlags()
	return out
end

-- (flags are cleared inside onSpinResult)

-- Public: remove/discard a core by def table or key/id string. Returns true if removed.
function M.remove(defOrKey)
	local key = defOrKey
	if type(defOrKey) == 'table' then
		key = defOrKey.key or defOrKey.id
	end
	if type(key) ~= 'string' then return false end
	for i = #state.active, 1, -1 do
		local inst = state.active[i]
		local ik = inst and (inst.key or (inst.def and (inst.def.key or inst.def.id)))
		if ik == key then
			table.remove(state.active, i)
			return true
		end
	end
	return false
end

-- Public (sandbox/dev): list all core IDs in definition order
function M.getIds()
	local out = {}
	for i, d in ipairs(defs) do out[i] = d.id or d.key end
	table.sort(out, function(a, b)
		local na = tonumber(a)
		local nb = tonumber(b)
		if na and nb then return na < nb end
		return tostring(a) < tostring(b)
	end)
	return out
end

-- Public (sandbox/dev): get core definition by id or key
function M.getById(idOrKey)
	if not idOrKey then return nil end
	local key = tostring(idOrKey)
	if tonumber(key) then key = string.format('%02d', tonumber(key)) end
	for _, d in ipairs(defs) do
		if d.id == key or d.key == key then return d end
	end
	return nil
end

-- Public: reset all core state (clear active inventory and stacks) for a new session
function M.reset()
	state.active = {}
	state._baseForceProb = nil
	state._baseSymbolWeights = nil
	state._weightsApplied = false
end

return M
