-- Item (아이템) system: definitions and helpers
-- Similar to src/game/cores.lua but scoped for the 'Item' relic type
-- Exposes a small API used by UI/game flow (can be extended later):
--  - Item.getAll() -> array of defs
--  - Item.getById(idOrKey) -> def or nil
--  - Item.getIcon(def) -> love.graphics.Image (lazy, cached)
--  - Item.getIconData(def) -> love.image.ImageData (lazy, cached)
--  - Item.getRarity(def) -> label, colorRGBA
--  - Item.getType(def) -> labelKo, labelEn

local assets = require('src.data.assets')
local M = {}

-- Rarity palette and labels (reuse Cores style for consistency)
local RARITY = {
  C = { label = 'COMMON',   color = {1.0, 1.0, 1.0, 1.0} },      -- Common (white)
  U = { label = 'UNCOMMON', color = {0.55, 0.90, 0.55, 1.0} },    -- Uncommon (green)
  R = { label = 'RARE',     color = {0.55, 0.65, 0.95, 1.0} },    -- Rare (blue)
  L = { label = 'LEGEND',   color = {0.95, 0.65, 0.25, 1.0} },    -- Legendary (orange)
}

-- Type labels for items
local TYPE = {
  BATTLE = { ko = '전투', en = 'BATTLE' },
  TRAINING = { ko = '훈련', en = 'TRAINING' },
}

-- Internal caches
local _iconCache = {}
local _iconDataCache = {}

-- Definitions ---------------------------------------------------------------
-- Keep minimal but explicit fields for now, extend as needed when implementing effects.
-- Fields per item:
--   id: string             -- 아이템 id (e.g., '01')
--   key: string            -- unique key (ASCII)
--   name: string           -- Korean + English display name
--   rarity: 'C'|'U'|'R'|'L'
--   type: 'BATTLE'|'TRAINING' (English code)
--   typeKo: '전투'|'훈련' (Korean label)
--   price: number          -- 가격 (정수 개수)
--   currency: string       -- 통화/자원 표기 ('정수')
--   cooldownSec: number    -- 쿨타임 (초)
--   effect: string         -- 효과 설명 (Korean preferred)
--   icon: string           -- sprite path (forward slashes)
--   iconW, iconH: number   -- nominal icon size in px
local defs = {
  {
    id = '01',
    key = 'SturdyFist',
    name = '굳센 주먹 (Sturdy Fist)',
    rarity = 'C',
    type = 'BATTLE',
    typeKo = TYPE.BATTLE.ko,
    price = 2,
    prices = { 2, 3, 4 },
    currency = '정수',
    cooldownSec = 0,
    effect = '모든 아군의 기본 공격 피해가 5% 증가합니다. (Lv.1)',
    maxLevel = 3,
    basicAttackDamageBonus = { 0.05, 0.08, 0.12 },
    getEffectDescription = function(self, level)
        level = level or 1
        local bonuses = self.basicAttackDamageBonus or { 0.05, 0.08, 0.12 }
        local bonus = bonuses[math.max(1, math.min(level, #bonuses))] or bonuses[#bonuses] or 0
        return string.format('모든 아군의 기본 공격 피해가 %d%% 증가합니다. (Lv.%d)', math.floor(bonus * 100 + 0.5), level)
    end,
    updateEffectString = function(self)
        self.effect = self:getEffectDescription(self.level)
    end,
    icon = 'src/sprites/icons/relics icon/item icons/01 Sturdy Fist.png',
    iconW = 32, iconH = 32,
  },
  {
    id = '02',
    key = 'SturdyShield',
    name = '튼튼한 방패 (Sturdy Shield)',
    rarity = 'C',
    type = 'BATTLE',
    typeKo = TYPE.BATTLE.ko,
    price = 2,
    prices = { 2, 3, 4 },
    currency = '정수',
    cooldownSec = 0,
    effect = '모든 아군의 최대 {hp.png} +5%. (Lv.1)',
    maxLevel = 3,
    maxHpBonus = { 0.05, 0.08, 0.12 },
    getEffectDescription = function(self, level)
        level = level or 1
        local bonuses = self.maxHpBonus or { 0.05, 0.08, 0.12 }
        local bonus = bonuses[math.max(1, math.min(level, #bonuses))] or bonuses[#bonuses] or 0
        return string.format('모든 아군의 최대 {hp.png} +%d%%. (Lv.%d)', math.floor(bonus * 100 + 0.5), level)
    end,
    updateEffectString = function(self)
        self.effect = self:getEffectDescription(self.level)
    end,
    icon = 'src/sprites/icons/relics icon/item icons/02 Sturdy Shield.png',
    iconW = 32, iconH = 32,
  },
  {
    id = '03',
    key = 'FirstAid',
    name = '응급 처치 (First Aid)',
    rarity = 'C',
    type = 'BATTLE',
    typeKo = TYPE.BATTLE.ko,
    price = 2,
    prices = { 2, 3, 4 },
    currency = '정수',
    cooldownSec = 0,
    effect = '전투당 1회, {hp.png} 30% 이하 아군 1명을 최대 {hp.png} 10% 회복. (Lv.1)',
    maxLevel = 3,
    healPct = { 0.10, 0.16, 0.22 },
    getEffectDescription = function(self, level)
        level = level or 1
        local values = self.healPct or { 0.10, 0.16, 0.22 }
        local pct = values[math.max(1, math.min(level, #values))] or values[#values] or 0
        return string.format('전투당 1회, {hp.png} 30%% 이하 아군 1명을 최대 {hp.png} %d%% 회복. (Lv.%d)', math.floor(pct * 100 + 0.5), level)
    end,
    updateEffectString = function(self)
        self.effect = self:getEffectDescription(self.level)
    end,
    icon = 'src/sprites/icons/relics icon/item icons/03 First Aid.png',
    iconW = 32, iconH = 32,
  },
  {
    id = '04',
    key = 'BrokenShield',
    name = '부서진 방패 (Broken Shield)',
    rarity = 'C',
    type = 'BATTLE',
    typeKo = TYPE.BATTLE.ko,
    price = 2,
    prices = { 2, 3, 4 },
    currency = '정수',
    cooldownSec = 0,
    effect = '전투당 1회, 처음 공격받은 아군이 3초 동안 받는 피해 -10%. (Lv.1)',
    maxLevel = 3,
    damageReduction = { 0.10, 0.15, 0.20 },
    getEffectDescription = function(self, level)
        level = level or 1
        local values = self.damageReduction or { 0.10, 0.15, 0.20 }
        local dr = values[math.max(1, math.min(level, #values))] or values[#values] or 0
        return string.format('전투당 1회, 처음 공격받은 아군이 3초 동안 받는 피해 -%d%%. (Lv.%d)', math.floor(dr * 100 + 0.5), level)
    end,
    updateEffectString = function(self)
        self.effect = self:getEffectDescription(self.level)
    end,
    icon = 'src/sprites/icons/relics icon/item icons/04 Broken Shield.png',
    iconW = 32, iconH = 32,
  },
  {
    id = '05',
    key = 'HuntersMark',
    name = "사냥꾼의 표식 (Hunter's Mark)",
    rarity = 'C',
    type = 'BATTLE',
    typeKo = TYPE.BATTLE.ko,
    price = 2,
    prices = { 2, 3, 4 },
    currency = '정수',
    cooldownSec = 0,
    effect = '가장 체력이 높은 적 1명이 받는 피해 +8%. (Lv.1)',
    maxLevel = 3,
    damageTakenBonus = { 0.08, 0.12, 0.16 },
    getEffectDescription = function(self, level)
        level = level or 1
        local values = self.damageTakenBonus or { 0.08, 0.12, 0.16 }
        local bonus = values[math.max(1, math.min(level, #values))] or values[#values] or 0
        return string.format('가장 체력이 높은 적 1명이 받는 피해 +%d%%. (Lv.%d)', math.floor(bonus * 100 + 0.5), level)
    end,
    updateEffectString = function(self)
        self.effect = self:getEffectDescription(self.level)
    end,
    icon = "src/sprites/icons/relics icon/item icons/05 Hunter's Mark.png",
    iconW = 32, iconH = 32,
  },
  {
    id = '06',
    key = 'FrontlineArmor',
    name = '전열 갑옷 (Frontline Armor)',
    rarity = 'C',
    type = 'BATTLE',
    typeKo = TYPE.BATTLE.ko,
    price = 2,
    prices = { 2, 3, 4 },
    currency = '정수',
    cooldownSec = 0,
    effect = '가장 앞의 아군 1명이 받는 피해 -7%. (Lv.1)',
    maxLevel = 3,
    damageReduction = { 0.07, 0.10, 0.13 },
    getEffectDescription = function(self, level)
        level = level or 1
        local values = self.damageReduction or { 0.07, 0.10, 0.13 }
        local dr = values[math.max(1, math.min(level, #values))] or values[#values] or 0
        return string.format('가장 앞의 아군 1명이 받는 피해 -%d%%. (Lv.%d)', math.floor(dr * 100 + 0.5), level)
    end,
    updateEffectString = function(self)
        self.effect = self:getEffectDescription(self.level)
    end,
    icon = 'src/sprites/icons/relics icon/item icons/06 Frontline Armor.png',
    iconW = 32, iconH = 32,
  },
  {
    id = '07',
    key = 'DustCloak',
    name = '먼지 망토 (Dust Cloak)',
    rarity = 'C',
    type = 'BATTLE',
    typeKo = TYPE.BATTLE.ko,
    price = 2,
    prices = { 2, 3, 4 },
    currency = '정수',
    cooldownSec = 0,
    effect = '원거리 아군이 원거리 적에게 받는 피해 -8%. (Lv.1)',
    maxLevel = 3,
    damageReduction = { 0.08, 0.12, 0.16 },
    rangeThreshold = 70,
    getEffectDescription = function(self, level)
        level = level or 1
        local values = self.damageReduction or { 0.08, 0.12, 0.16 }
        local dr = values[math.max(1, math.min(level, #values))] or values[#values] or 0
        return string.format('원거리 아군이 원거리 적에게 받는 피해 -%d%%. (Lv.%d)', math.floor(dr * 100 + 0.5), level)
    end,
    updateEffectString = function(self)
        self.effect = self:getEffectDescription(self.level)
    end,
    icon = 'src/sprites/icons/relics icon/item icons/07 Dust Cloak.png',
    iconW = 32, iconH = 32,
  },
  {
    id = '08',
    key = 'CursedMushroom',
    name = '저주버섯 (Cursed Mushroom)',
    rarity = 'C',
    type = 'BATTLE',
    typeKo = TYPE.BATTLE.ko,
    price = 2,
    prices = { 2, 3, 4 },
    currency = '정수',
    cooldownSec = 0,
    effect = '전투당 1회, 적이 6명 이상이면 모든 적에게 현재 체력의 5% 피해. (Lv.1)',
    maxLevel = 3,
    currentHpDamage = { 0.05, 0.07, 0.09 },
    triggerEnemyCount = 6,
    bossDamageMul = 0.30,
    getEffectDescription = function(self, level)
        level = level or 1
        local values = self.currentHpDamage or { 0.05, 0.07, 0.09 }
        local pct = values[math.max(1, math.min(level, #values))] or values[#values] or 0
        return string.format('전투당 1회, 적이 6명 이상이면 모든 적에게 현재 체력의 %d%% 피해. (Lv.%d)', math.floor(pct * 100 + 0.5), level)
    end,
    updateEffectString = function(self)
        self.effect = self:getEffectDescription(self.level)
    end,
    icon = 'src/sprites/icons/relics icon/item icons/08 Cursed Mushroom.png',
    iconW = 32, iconH = 32,
  },
  {
    id = '12',
    key = 'GateNet',
    name = '방범 그물 (Gate Net)',
    rarity = 'U',
    type = 'BATTLE',
    typeKo = TYPE.BATTLE.ko,
    price = 3,
    prices = { 3, 4, 5 },
    currency = '정수',
    cooldownSec = 0,
    effect = '전투당 1회, 기지에 가까워진 적 1명을 1.5초 속박합니다. (Lv.1)',
    maxLevel = 3,
    bindTargets = { 1, 2, 3 },
    bindDuration = { 1.5, 1.8, 2.0 },
    triggerDistanceFraction = 0.22,
    getEffectDescription = function(self, level)
      level = math.max(1, math.min(tonumber(level or 1) or 1, 3))
      local count = self.bindTargets[level] or self.bindTargets[#self.bindTargets] or 1
      local durations = self.bindDuration or { 1.5, 1.8, 2.0 }
      local duration = type(durations) == 'table' and (durations[level] or durations[#durations]) or durations
      duration = tonumber(duration) or 1.5
      return string.format('전투당 1회, 기지에 가까워진 적 %d명을 %.1f초 속박합니다. (Lv.%d)', count, duration, level)
    end,
    updateEffectString = function(self)
      self.effect = self:getEffectDescription(self.level)
    end,
    icon = 'src/sprites/icons/relics icon/item icons/12 Gate Net.png',
    iconW = 32, iconH = 32,
  },
  {
    id = '14',
    key = 'OathHelm',
    name = '맹세의 투구 (Oath Helm)',
    rarity = 'U',
    type = 'BATTLE',
    typeKo = TYPE.BATTLE.ko,
    price = 3,
    prices = { 3, 4, 5 },
    currency = '정수',
    cooldownSec = 0,
    effect = '전투당 1회, 죽을 피해를 받은 아군이 {hp.png} 1로 버티고 1.5초 동안 쓰러지지 않습니다. (Lv.1)',
    maxLevel = 3,
    survivalDuration = { 1.5, 2.0, 2.5 },
    getEffectDescription = function(self, level)
      level = math.max(1, math.min(tonumber(level or 1) or 1, 3))
      local duration = self.survivalDuration[level] or self.survivalDuration[#self.survivalDuration] or 1.5
      return string.format('전투당 1회, 죽을 피해를 받은 아군이 {hp.png} 1로 버티고 %.1f초 동안 쓰러지지 않습니다. (Lv.%d)',
        duration, level)
    end,
    updateEffectString = function(self) self.effect = self:getEffectDescription(self.level) end,
    icon = 'src/sprites/icons/relics icon/item icons/14 Oath Helm.png',
    iconW = 32, iconH = 32,
  },
  {
    id = '15',
    key = 'BattleCryItem',
    name = '전투의 함성 (Battle Cry)',
    rarity = 'U',
    type = 'BATTLE',
    typeKo = TYPE.BATTLE.ko,
    price = 3,
    prices = { 3, 4, 5 },
    currency = '정수',
    cooldownSec = 0,
    effect = '아군이 5명 이상이면 모든 아군 {atk.png} +10%. (Lv.1)',
    maxLevel = 3,
    atkBonus = { 0.10, 0.15, 0.20 },
    requiredAllies = 5,
    getEffectDescription = function(self, level)
      level = math.max(1, math.min(tonumber(level or 1) or 1, 3))
      local pct = math.floor((self.atkBonus[level] or 0) * 100 + 0.5)
      return string.format('아군이 5명 이상이면 모든 아군 {atk.png} +%d%%. (Lv.%d)', pct, level)
    end,
    updateEffectString = function(self) self.effect = self:getEffectDescription(self.level) end,
    icon = 'src/sprites/icons/relics icon/item icons/15 Battle Cry.png',
    iconW = 32, iconH = 32,
  },
  {
    id = '16',
    key = 'SolitaryOath',
    name = '고독한 맹세 (Solitary Oath)',
    rarity = 'U',
    type = 'BATTLE',
    typeKo = TYPE.BATTLE.ko,
    price = 3,
    prices = { 3, 4, 5 },
    currency = '정수',
    cooldownSec = 0,
    effect = '아군이 3명 이하이면 모든 아군 {atk.png} +12%, 받는 피해 -6%. (Lv.1)',
    maxLevel = 3,
    atkBonus = { 0.12, 0.18, 0.24 },
    damageReduction = { 0.06, 0.09, 0.12 },
    maxAllies = 3,
    getEffectDescription = function(self, level)
      level = math.max(1, math.min(tonumber(level or 1) or 1, 3))
      local atk = math.floor((self.atkBonus[level] or 0) * 100 + 0.5)
      local dr = math.floor((self.damageReduction[level] or 0) * 100 + 0.5)
      return string.format('아군이 3명 이하이면 모든 아군 {atk.png} +%d%%, 받는 피해 -%d%%. (Lv.%d)', atk, dr, level)
    end,
    updateEffectString = function(self) self.effect = self:getEffectDescription(self.level) end,
    icon = 'src/sprites/icons/relics icon/item icons/16 Solitary Oath.png',
    iconW = 32, iconH = 32,
  },
  {
    id = '31', key = 'WarriorTraining', name = '전사 훈련서 (Warrior Manual)',
    rarity = 'C', type = 'TRAINING', typeKo = TYPE.TRAINING.ko,
    price = 3, prices = { 3, 4, 5 }, currency = '정수', cooldownSec = 0, maxLevel = 3,
    maxHpBonus = { 0.06, 0.12, 0.18 }, engagementDamageReduction = 0.05, engagementDuration = 3.0,
    effect = '전사 계열 최대 {hp.png} +6%. (Lv.1)',
    getEffectDescription = function(self, level)
      level = math.max(1, math.min(tonumber(level or 1) or 1, 3))
      local pct = math.floor((self.maxHpBonus[level] or 0) * 100 + 0.5)
      local extra = level >= 3 and ' 첫 교전 후 3초간 받는 피해 -5%.' or ''
      return string.format('전사 계열 최대 {hp.png} +%d%%.%s (Lv.%d)', pct, extra, level)
    end,
    updateEffectString = function(self) self.effect = self:getEffectDescription(self.level) end,
    icon = 'src/sprites/icons/relics icon/item icons/31 Warrior Manual.png', iconW = 32, iconH = 32,
  },
  {
    id = '32', key = 'ArcherTraining', name = '궁수 훈련서 (Archer Manual)',
    rarity = 'C', type = 'TRAINING', typeKo = TYPE.TRAINING.ko,
    price = 3, prices = { 3, 4, 5 }, currency = '정수', cooldownSec = 0, maxLevel = 3,
    aspdBonus = { 0.05, 0.10, 0.15 }, openingAttackCount = 3, openingAspdBonus = 0.10,
    effect = '궁수 계열 {aspd.png} +5%. (Lv.1)',
    getEffectDescription = function(self, level)
      level = math.max(1, math.min(tonumber(level or 1) or 1, 3))
      local pct = math.floor((self.aspdBonus[level] or 0) * 100 + 0.5)
      local extra = level >= 3 and ' 첫 3회 기본 공격은 추가로 10% 빠릅니다.' or ''
      return string.format('궁수 계열 {aspd.png} +%d%%.%s (Lv.%d)', pct, extra, level)
    end,
    updateEffectString = function(self) self.effect = self:getEffectDescription(self.level) end,
    icon = 'src/sprites/icons/relics icon/item icons/32 Archer Manual.png', iconW = 32, iconH = 32,
  },
  {
    id = '33', key = 'SpearmanTraining', name = '창병 훈련서 (Spearman Manual)',
    rarity = 'C', type = 'TRAINING', typeKo = TYPE.TRAINING.ko,
    price = 3, prices = { 3, 4, 5 }, currency = '정수', cooldownSec = 0, maxLevel = 3,
    atkBonus = { 0.06, 0.12, 0.18 }, firstAttackMoveSlow = 0.20, firstAttackSlowDuration = 1.5,
    effect = '창병 계열 {atk.png} +6%. (Lv.1)',
    getEffectDescription = function(self, level)
      level = math.max(1, math.min(tonumber(level or 1) or 1, 3))
      local pct = math.floor((self.atkBonus[level] or 0) * 100 + 0.5)
      local extra = level >= 3 and ' 첫 공격 적중 시 이동속도 -20% (1.5초).' or ''
      return string.format('창병 계열 {atk.png} +%d%%.%s (Lv.%d)', pct, extra, level)
    end,
    updateEffectString = function(self) self.effect = self:getEffectDescription(self.level) end,
    icon = 'src/sprites/icons/relics icon/item icons/33 Spearman Manual.png', iconW = 32, iconH = 32,
  },
  {
    id = '34', key = 'MageTraining', name = '마법사 훈련서 (Mage Manual)',
    rarity = 'C', type = 'TRAINING', typeKo = TYPE.TRAINING.ko,
    price = 3, prices = { 3, 4, 5 }, currency = '정수', cooldownSec = 0, maxLevel = 3,
    atkBonus = { 0.05, 0.10, 0.15 }, aspdBonus = { 0.04, 0.08, 0.12 },
    effect = '마법사 계열 {atk.png} +5%, {aspd.png} +4%. (Lv.1)',
    getEffectDescription = function(self, level)
      level = math.max(1, math.min(tonumber(level or 1) or 1, 3))
      return string.format('마법사 계열 {atk.png} +%d%%, {aspd.png} +%d%%. (Lv.%d)',
        math.floor((self.atkBonus[level] or 0) * 100 + 0.5),
        math.floor((self.aspdBonus[level] or 0) * 100 + 0.5), level)
    end,
    updateEffectString = function(self) self.effect = self:getEffectDescription(self.level) end,
    icon = 'src/sprites/icons/relics icon/item icons/34 Mage Manual.png', iconW = 32, iconH = 32,
  },
  {
    id = '35', key = 'CavalryTraining', name = '기병 훈련서 (Cavalry Manual)',
    rarity = 'C', type = 'TRAINING', typeKo = TYPE.TRAINING.ko,
    price = 3, prices = { 3, 4, 5 }, currency = '정수', cooldownSec = 0, maxLevel = 3,
    maxHpBonus = { 0.04, 0.08, 0.12 }, atkBonus = { 0.04, 0.08, 0.12 }, firstAttackDamageBonus = 0.10,
    effect = '기병 계열 최대 {hp.png}와 {atk.png} +4%. (Lv.1)',
    getEffectDescription = function(self, level)
      level = math.max(1, math.min(tonumber(level or 1) or 1, 3))
      local pct = math.floor((self.atkBonus[level] or 0) * 100 + 0.5)
      local extra = level >= 3 and ' 첫 공격 피해 +10%.' or ''
      return string.format('기병 계열 최대 {hp.png}와 {atk.png} +%d%%.%s (Lv.%d)', pct, extra, level)
    end,
    updateEffectString = function(self) self.effect = self:getEffectDescription(self.level) end,
    icon = 'src/sprites/icons/relics icon/item icons/35 Cavalry Manual.png', iconW = 32, iconH = 32,
  },
  {
    id = '36', key = 'DuelistTraining', name = '결투사 훈련서 (Duelist Manual)',
    rarity = 'C', type = 'TRAINING', typeKo = TYPE.TRAINING.ko,
    price = 3, prices = { 3, 4, 5 }, currency = '정수', cooldownSec = 0, maxLevel = 3,
    atkBonus = { 0.06, 0.12, 0.18 }, consecutiveAttackCount = 3, consecutiveBonusDamage = 0.40,
    effect = '결투사 계열 {atk.png} +6%. (Lv.1)',
    getEffectDescription = function(self, level)
      level = math.max(1, math.min(tonumber(level or 1) or 1, 3))
      local pct = math.floor((self.atkBonus[level] or 0) * 100 + 0.5)
      local extra = level >= 3 and ' 같은 대상을 3회 연속 공격하면 3번째 공격에 {atk.png} 40% 추가 피해.' or ''
      return string.format('결투사 계열 {atk.png} +%d%%.%s (Lv.%d)', pct, extra, level)
    end,
    updateEffectString = function(self) self.effect = self:getEffectDescription(self.level) end,
    icon = 'src/sprites/icons/relics icon/item icons/36 Duelist Manual.png', iconW = 32, iconH = 32,
  },
  {
    id = '37', key = 'ShieldManual', name = '방패술 교본 (Shield Manual)',
    rarity = 'U', type = 'TRAINING', typeKo = TYPE.TRAINING.ko,
    price = 4, prices = { 4, 6 }, currency = '정수', cooldownSec = 0, maxLevel = 2,
    damageReduction = { 0.10, 0.18 }, engagementDuration = 6.0,
    effect = '전사 계열이 첫 교전 후 6초 동안 받는 피해가 10% 감소합니다. (Lv.1)',
    getEffectDescription = function(self, level)
      level = math.max(1, math.min(tonumber(level or 1) or 1, 2))
      local pct = math.floor((self.damageReduction[level] or 0) * 100 + 0.5)
      return string.format('전사 계열이 첫 교전 후 6초 동안 받는 피해가 %d%% 감소합니다. (Lv.%d)', pct, level)
    end,
    updateEffectString = function(self) self.effect = self:getEffectDescription(self.level) end,
    icon = 'src/sprites/icons/relics icon/item icons/37 Shield Manual.png', iconW = 32, iconH = 32,
  },
  {
    id = '38', key = 'VolleyManual', name = '연사 교본 (Volley Manual)',
    rarity = 'U', type = 'TRAINING', typeKo = TYPE.TRAINING.ko,
    price = 4, prices = { 4, 6 }, currency = '정수', cooldownSec = 0, maxLevel = 2,
    attackCount = 5, bonusDamage = { 0.45, 0.75 },
    effect = '궁수 계열이 기본 공격 5회마다 추가로 {atk.png} 45% 피해를 줍니다. (Lv.1)',
    getEffectDescription = function(self, level)
      level = math.max(1, math.min(tonumber(level or 1) or 1, 2))
      local pct = math.floor((self.bonusDamage[level] or 0) * 100 + 0.5)
      return string.format('궁수 계열이 기본 공격 5회마다 추가로 {atk.png} %d%% 피해를 줍니다. (Lv.%d)', pct, level)
    end,
    updateEffectString = function(self) self.effect = self:getEffectDescription(self.level) end,
    icon = 'src/sprites/icons/relics icon/item icons/38 Volley Manual.png', iconW = 32, iconH = 32,
  },
}

-- Wave-based rarity distribution (percent -> weights). Wave ranges inclusive.
-- Legendary remains at 0% until a later shop table explicitly enables it.
local rarityDist = {
  { min = 1,  max = 4,    w = { C = 92, U = 8,  R = 0, L = 0 } },
  { min = 5,  max = 9,    w = { C = 85, U = 15, R = 0, L = 0 } },
  { min = 10, max = 14,   w = { C = 78, U = 20, R = 2, L = 0 } },
  { min = 15, max = 19,   w = { C = 68, U = 28, R = 4, L = 0 } },
  { min = 20, max = 9999, w = { C = 58, U = 35, R = 7, L = 0 } },
}

local function getWeightsForWave(wave)
  wave = tonumber(wave or 1) or 1
  for _, row in ipairs(rarityDist) do
    if wave >= row.min and wave <= row.max then
      return row.w
    end
  end
  return rarityDist[#rarityDist].w
end

-- Offer items by shop slot: battle, unrestricted, training.
-- Rarity weights, max-level exclusion, and duplicate prevention apply per offer set.
function M.offer(n, waveId, currentInventory, forcedItemId)
  n = math.max(1, math.floor(tonumber(n or 3) or 3))
  local w = getWeightsForWave(waveId)
  local slotTypes = { 'BATTLE', nil, 'TRAINING' }
  local forcedDef = M.getById(forcedItemId)
  local forcedSlot = nil
  if forcedDef then
    forcedSlot = (forcedDef.type == 'TRAINING') and 3 or 1
    if forcedSlot > n then forcedSlot = math.min(2, n) end
  end

  local function rollRarity()
    local total = (w.C + w.U + w.R + w.L)
    if total <= 0 then return 'C' end
    local r = love.math.random() * total
    local function take(key)
      local v = w[key]
      if r < v then return true end
      r = r - v
      return false
    end
    if take('C') then return 'C' end
    if take('U') then return 'U' end
    if take('R') then return 'R' end
    return 'L'
  end

  local function isMaxed(def)
    if not currentInventory then return false end
    for _, item in ipairs(currentInventory) do
      if item.id == def.id then
        return (item.level or 1) >= (def.maxLevel or 1)
      end
    end
    return false
  end

  local out = {}
  local selected = {}
  if forcedDef then selected[forcedDef.id] = true end
  for slot = 1, n do
    if forcedDef and slot == forcedSlot then
      out[slot] = forcedDef
    else
      local requiredType = slotTypes[slot]
      local byR = { C = {}, U = {}, R = {}, L = {} }
      for _, def in ipairs(defs) do
        if (not requiredType or def.type == requiredType)
            and not selected[def.id]
            and not isMaxed(def)
            and byR[def.rarity] then
          table.insert(byR[def.rarity], def)
        end
      end

      local rarity = rollRarity()
      local pool = byR[rarity]
      if not pool or #pool == 0 then
        for _, fallbackRarity in ipairs({ 'C', 'U', 'R', 'L' }) do
          if #byR[fallbackRarity] > 0 then
            pool = byR[fallbackRarity]
            break
          end
        end
      end

      if pool and #pool > 0 then
        local pick = pool[love.math.random(1, #pool)]
        out[slot] = pick
        selected[pick.id] = true
      end
    end
  end
  return out
end

-- API ----------------------------------------------------------------------
function M.getAll()
  return defs
end

function M.getById(idOrKey)
  if not idOrKey then return nil end
  for _, d in ipairs(defs) do
    if d.id == idOrKey or d.key == idOrKey then return d end
  end
  return nil
end

function M.getIcon(def)
  if not def or not def.icon then return nil end
  local img = _iconCache[def.icon]
  if img then return img end
  local info = love.filesystem.getInfo(def.icon)
  if not info then return nil end
  local im = love.graphics.newImage(def.icon)
  im:setFilter('nearest','nearest')
  _iconCache[def.icon] = im
  return im
end

function M.getIconData(def)
  if not def or not def.icon then return nil end
  local idata = _iconDataCache[def.icon]
  if idata then return idata end
  local info = love.filesystem.getInfo(def.icon)
  if not info then return nil end
  local ok, data = pcall(love.image.newImageData, def.icon)
  if not ok then return nil end
  _iconDataCache[def.icon] = data
  return data
end

function M.getRarity(def)
  local r = def and def.rarity and RARITY[def.rarity]
  if r then return r.label, r.color end
  return def and (def.rarity or ''), {1,1,1,1}
end

function M.getType(def)
  if not def then return TYPE.BATTLE.ko, TYPE.BATTLE.en end
  local t = TYPE[def.type or 'BATTLE'] or TYPE.BATTLE
  return t.ko, t.en
end

-- Invoke item effect if it defines an apply() function.
-- battlefield, ui are forwarded from main.
function M.activate(def, battlefield, ui)
  if not def or type(def.apply) ~= 'function' then return end
  return def:apply(battlefield, ui)
end

return M
