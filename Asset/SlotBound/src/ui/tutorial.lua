local Tutorial = {}
local lang = require('src.data.language')

local function tutorialText(key)
  return lang.getText('tutorial_' .. tostring(key), _G.currentGameLang or 'ko')
end

local state = {
  active = false,
  pending = false,
  running = false,
  skipped = false,
  step = 0,
  t = 0,
  hovered = nil,
  buttons = nil,
}

local bodyFont
local windowImage
local titleImage
local coreButtonImage
local coreButtonData
local outlineShader
local alphaDiscardShader
local goldIcon
local mouseIcons = {}
local judgementIcon
local bossIcon

STEP_SLOT = 1
STEP_GOLD = 2
STEP_ARCHER_WIN = 3
STEP_SECOND_SPIN = 4
STEP_SECOND_SPINNING = 5
STEP_WARRIOR_WIN = 6
STEP_UNIT_HOVER = 7
STEP_POSITION = 8
STEP_BATTLE_READY = 9
STEP_BATTLE_FREE = 10
STEP_WAVE_REWARD = 11
STEP_REWARD_SPIN = 12
STEP_REWARD_SPINNING = 13
STEP_MORE_SPIN = 14
STEP_MORE_SPINNING = 15
STEP_NUDGE_MISS = 16
STEP_NUDGE_ACTION = 17
STEP_NUDGE_WIN = 18
STEP_ABSORB_BUTTON = 19
STEP_ABSORB_DRAG = 20
STEP_ABSORB_MODAL = 21
STEP_IMPRINT_INSPECT = 22
STEP_FINAL_READY = 23
STEP_CORE_COUNTER = 24
STEP_CORE_SPIN = 25
STEP_CORE_SPINNING = 26
STEP_CORE_SELECT = 27
STEP_POST_CORE_SLOT = 28
STEP_POST_CORE_SPINNING = 29
STEP_POST_CORE_ARCHER_WIN = 30
STEP_POST_CORE_SECOND_SPIN = 31
STEP_POST_CORE_SECOND_SPINNING = 32
STEP_SLOT_BROKEN = 33
STEP_MAX_UNIT_NOTICE = 34
STEP_FREE_ABSORB_BUTTON = 35
STEP_FREE_ABSORB = 36
STEP_CLASS_PROMOTION = 37
STEP_CLASS_SKILL_HOVER = 38
STEP_CLASS_CHOOSE = 39
STEP_PROMOTED_ARCHER = 40
STEP_SHOP_INTRO = 41
STEP_SHOP_CURRENCY = 42
STEP_SHOP_BUY = 43
STEP_SHOP_ITEM_BOUGHT = 44
STEP_SHOP_RETURN = 45
STEP_WAVE_TYPES = 46
STEP_TUTORIAL_COMPLETE = 47
local CONTINUE_DELAY = 1.2
local WELCOME_SKIP_LOCK_SEC = 5
local UNIT_HOVER_CONFIRM_SEC = 1.5

local function isWelcomeSkipUnlocked()
  return (state.skipLockElapsed or 0) >= WELCOME_SKIP_LOCK_SEC
end

local function loadFont(path)
  if not (love and love.graphics and love.graphics.newFont) then return nil end
  local FontResolver = require('src.data.font_resolver')
  path = FontResolver.resolve(path)
  local ok, font = pcall(love.graphics.newFont, path)
  if ok and font then
    font:setFilter('nearest', 'nearest')
    return font
  end
  return nil
end

local function ensureFonts()
  bodyFont = bodyFont or loadFont('src/data/font/Galmuri9W.fnt')
end

local function ensureWindowImage()
  if windowImage then return windowImage end
  if not (love and love.graphics and love.graphics.newImage) then return nil end
  local ok, image = pcall(love.graphics.newImage, 'src/sprites/background/mainbackground/tutorialwindow.png')
  if ok and image then
    image:setFilter('nearest', 'nearest')
    windowImage = image
  end
  return windowImage
end

local function ensureTitleImage()
  if titleImage then return titleImage end
  if not (love and love.graphics and love.graphics.newImage) then return nil end
  local ok, image = pcall(love.graphics.newImage, 'src/sprites/mainmenu/tutorial.png')
  if ok and image then
    image:setFilter('nearest', 'nearest')
    titleImage = image
  end
  return titleImage
end

local function ensureGoldIcon()
  if goldIcon then return goldIcon end
  if not (love and love.graphics and love.graphics.newImage) then return nil end
  local paths = {
    'src/sprites/icons/tooltip/gold.png',
    'src/sprites/icons/menu/gold.png',
  }
  for _, path in ipairs(paths) do
    local ok, image = pcall(love.graphics.newImage, path)
    if ok and image then
      image:setFilter('nearest', 'nearest')
      goldIcon = image
      return goldIcon
    end
  end
  return nil
end

local function ensureMouseIcon(kind)
  kind = kind == 'mouseLeft' and 'mouseLeft' or 'mouseRight'
  if mouseIcons[kind] then return mouseIcons[kind] end
  if not (love and love.graphics and love.graphics.newImage) then return nil end
  local filename = kind == 'mouseLeft' and 'mouserleftsmall.png' or 'mouserightsmall.png'
  local ok, image = pcall(love.graphics.newImage, 'src/sprites/icons/tooltip/' .. filename)
  if ok and image then
    image:setFilter('nearest', 'nearest')
    mouseIcons[kind] = image
  end
  return mouseIcons[kind]
end

local function ensureWaveTypeIcon(kind)
  if kind == 'judgement' and judgementIcon then return judgementIcon end
  if kind == 'boss' and bossIcon then return bossIcon end
  if not (love and love.graphics and love.graphics.newImage) then return nil end
  local path = kind == 'judgement'
      and 'src/sprites/icons/battlefieldicons/battle_small.png'
      or 'src/sprites/icons/battlefieldicons/boss.png'
  local ok, image = pcall(love.graphics.newImage, path)
  if ok and image then
    image:setFilter('nearest', 'nearest')
    if kind == 'judgement' then judgementIcon = image else bossIcon = image end
    return image
  end
  return nil
end

local function ensureCoreButton()
  if not coreButtonImage and love and love.graphics then
    local path = 'src/sprites/background/button/corescrollbutton.png'
    local ok, image = pcall(love.graphics.newImage, path)
    if ok and image then
      image:setFilter('nearest', 'nearest')
      coreButtonImage = image
    end
    if love.image and love.image.newImageData then
      local okData, data = pcall(love.image.newImageData, path)
      if okData then coreButtonData = data end
    end
  end
  return coreButtonImage
end

local function ensureOutlineShader()
  if outlineShader or not (love and love.graphics and love.graphics.newShader) then return outlineShader end
  local code = [[
    extern vec2 texelStep;
    extern vec4 outlineColor;
    extern float threshold;
    extern float radiusPx;
    vec4 effect(vec4 color, Image tex, vec2 tc, vec2 sc) {
      float a0 = Texel(tex, tc).a;
      if (a0 <= threshold) {
        vec2 s = texelStep;
        float a1 = Texel(tex, tc + vec2( s.x, 0.0)).a;
        float a2 = Texel(tex, tc + vec2(-s.x, 0.0)).a;
        float a3 = Texel(tex, tc + vec2(0.0,  s.y)).a;
        float a4 = Texel(tex, tc + vec2(0.0, -s.y)).a;
        float a5 = Texel(tex, tc + vec2( s.x,  s.y)).a;
        float a6 = Texel(tex, tc + vec2(-s.x, -s.y)).a;
        float a7 = Texel(tex, tc + vec2( s.x, -s.y)).a;
        float a8 = Texel(tex, tc + vec2(-s.x,  s.y)).a;
        float neighbor = max(max(max(a1,a2),max(a3,a4)), max(max(a5,a6),max(a7,a8)));
        if (radiusPx > 1.5) {
          vec2 t = s * 2.0;
          float b1 = Texel(tex, tc + vec2( t.x, 0.0)).a;
          float b2 = Texel(tex, tc + vec2(-t.x, 0.0)).a;
          float b3 = Texel(tex, tc + vec2(0.0,  t.y)).a;
          float b4 = Texel(tex, tc + vec2(0.0, -t.y)).a;
          float b5 = Texel(tex, tc + vec2( t.x,  t.y)).a;
          float b6 = Texel(tex, tc + vec2(-t.x, -t.y)).a;
          float b7 = Texel(tex, tc + vec2( t.x, -t.y)).a;
          float b8 = Texel(tex, tc + vec2(-t.x,  t.y)).a;
          float neighbor2 = max(max(max(b1,b2),max(b3,b4)), max(max(b5,b6),max(b7,b8)));
          neighbor = max(neighbor, neighbor2);
        }
        if (neighbor > threshold) return outlineColor;
      }
      return vec4(0.0);
    }
  ]]
  local ok, shader = pcall(love.graphics.newShader, code)
  if ok then outlineShader = shader end
  return outlineShader
end

local function ensureAlphaDiscardShader()
  if alphaDiscardShader or not (love and love.graphics and love.graphics.newShader) then return alphaDiscardShader end
  local code = [[
    extern float threshold;
    vec4 effect(vec4 color, Image tex, vec2 tc, vec2 sc) {
      vec4 px = Texel(tex, tc) * color;
      if (px.a <= threshold) discard;
      return px;
    }
  ]]
  local ok, shader = pcall(love.graphics.newShader, code)
  if ok then
    alphaDiscardShader = shader
    alphaDiscardShader:send('threshold', 0.01)
  end
  return alphaDiscardShader
end

local function inside(x, y, r)
  return r and x >= r.x and x <= r.x + r.w and y >= r.y and y <= r.y + r.h
end

local function getUnitPixelSize(ui)
  if ui and ui.battle and tonumber(ui.battle.allySize32) and ui.battle.allySize32 > 0 then
    return math.max(1, math.floor(ui.battle.allySize32 / 32 + 0.5))
  end
  return math.max(1, math.floor(tonumber(ui and ui.battle and ui.battle.unitScale) or 2))
end

local function getLayout(ui)
  local W = (ui and ui.virtual and ui.virtual.W) or 640
  local H = (ui and ui.virtual and ui.virtual.H) or 360
  local grid = getUnitPixelSize(ui)
  local image = ensureWindowImage()
  local button = ensureCoreButton()
  local panelW = (image and image:getWidth() or 107) * grid
  local panelH = (image and image:getHeight() or 109) * grid
  local buttonScale = (ui and ui.coreSelect and ui.coreSelect.buttons and ui.coreSelect.buttons.scale) or 2
  local buttonW = (button and button:getWidth() or 64) * buttonScale
  local buttonH = (button and button:getHeight() or 16) * buttonScale
  local gap = (ui and ui.coreSelect and ui.coreSelect.buttons and ui.coreSelect.buttons.gapPx) or 20
  local buttonGapY = 8
  local totalH = panelH + buttonGapY + buttonH
  local panelX = math.floor(((W - panelW) * 0.5) / grid + 0.5) * grid
  local panelY = math.floor(((H - totalH) * 0.5) / grid + 0.5) * grid
  local buttonsX = math.floor((W - (buttonW * 2 + gap)) * 0.5 + 0.5)
  local buttonsY = panelY + panelH + buttonGapY
  return {
    W = W, H = H,
    panel = { x = panelX, y = panelY, w = panelW, h = panelH, scale = grid },
    buttonScale = buttonScale,
    start = { x = buttonsX, y = buttonsY, w = buttonW, h = buttonH },
    skip = { x = buttonsX + buttonW + gap, y = buttonsY, w = buttonW, h = buttonH },
  }
end

local function displayedButtonRect(layout, key, ui)
  local src = layout and layout[key]
  if not src then return nil end
  local bcfg = (ui and ui.coreSelect and ui.coreSelect.buttons) or {}
  local liftPx = (bcfg.hover and bcfg.hover.liftPx) or 4
  local u = key == 'start' and (state.hoverStart or 0) or (state.hoverSkip or 0)
  return { x = src.x, y = src.y - math.floor(liftPx * u + 0.5), w = src.w, h = src.h }
end

local function buttonHit(vx, vy, rect, scale)
  if not inside(vx, vy, rect) then return false end
  if not coreButtonData then return true end
  local px = math.floor((vx - rect.x) / scale)
  local py = math.floor((vy - rect.y) / scale)
  local iw, ih = coreButtonData:getDimensions()
  if px < 0 or py < 0 or px >= iw or py >= ih then return false end
  local _, _, _, alpha = coreButtonData:getPixel(px, py)
  return (alpha or 0) > 0.05
end

function Tutorial.beginForRun(stage, difficulty, ui)
  local enabled = not (ui and ui.menuSettings and ui.menuSettings.tutorialEnabled == false)
  if not enabled or tonumber(stage) ~= 1 or tonumber(difficulty) ~= 1 then
    state.active = false
    state.pending = false
    state.running = false
    return false
  end
  -- Let the in-game entrance sequence finish before opening the modal.
  state.active = false
  state.pending = true
  state.running = false
  state.skipped = false
  state.step = 0
  state.t = 0
  state.skipLockElapsed = 0
  state.stepElapsed = 0
  state.hovered = nil
  state.hoverStart = 0
  state.hoverSkip = 0
  state.buttons = nil
  state.winRosterIndex = nil
  state.archerRosterIndex = nil
  state.archerRef = nil
  state.warriorRosterIndex = nil
  state.mageRosterIndex = nil
  state.spearRosterIndex = nil
  state.extraWarriorRosterIndex = nil
  state.postCoreArcherRosterIndex = nil
  state.postCoreArcherRef = nil
  state.promotedUnitRef = nil
  state.postCoreSpearCount = 0
  state.classSkillHovered = nil
  state.classSkillCompleteT = nil
  state.promotedName = nil
  state.unitHoverT = 0
  state.movedArcher = false
  state.movedWarrior = false
  state.dragStartRef, state.dragStartX, state.dragStartY = nil, nil, nil
  return true
end

function Tutorial.isPending()
  return state.pending == true
end

function Tutorial.activatePending()
  if not state.pending then return false end
  state.pending = false
  state.active = true
  state.t = 0
  state.skipLockElapsed = 0
  state.hovered = nil
  state.hoverStart = 0
  state.hoverSkip = 0
  state.buttons = nil
  return true
end

function Tutorial.isActive()
  return state.active == true
end

function Tutorial.isRunning()
  return state.running == true
end

function Tutorial.isOverlayVisible()
  return state.active == true or
      (state.running == true and state.step ~= STEP_BATTLE_FREE
        and state.step >= STEP_SLOT and state.step <= STEP_TUTORIAL_COMPLETE)
end

function Tutorial.stop(ui)
  state.active = false
  state.pending = false
  state.running = false
  state.skipped = false
  state.step = 0
  state.t = 0
  state.skipLockElapsed = 0
  state.stepT = 0
  state.stepElapsed = 0
  state.spinStarted = false
  state.hovered = nil
  state.buttons = nil
  state.winLayout = nil
  state.winRosterIndex = nil
  state.archerRosterIndex = nil
  state.archerRef = nil
  state.warriorRosterIndex = nil
  state.mageRosterIndex = nil
  state.spearRosterIndex = nil
  state.extraWarriorRosterIndex = nil
  state.postCoreArcherRosterIndex = nil
  state.postCoreArcherRef = nil
  state.promotedUnitRef = nil
  state.postCoreSpearCount = 0
  state.classSkillHovered = nil
  state.classSkillCompleteT = nil
  state.promotedName = nil
  state.unitHoverT = 0
  state.movedArcher = false
  state.movedWarrior = false
  state.dragStartRef, state.dragStartX, state.dragStartY = nil, nil, nil
  local slot = rawget(_G, 'slot')
  if slot then
    slot._tutorialSpin = false
    slot.stopTimes = nil
    if slot._coreSpinMods then slot._coreSpinMods.forceCells = nil end
  end
  if ui then
    ui._tutorialBlockNonSlot = false
    ui._tutorialAllowReadyIcon = false
    ui._tutorialAllowUnitInteraction = false
    ui._tutorialCursorX = nil
    ui._tutorialCursorY = nil
    ui._tutorialRunning = nil
    ui._tutorialShopIntroFocus = nil
    ui._tutorialBattleReturnFocus = nil
  end
  return true
end

function Tutorial.getStep()
  return state.step or 0
end

function Tutorial.isSlotStep()
  return state.running == true and state.step ~= STEP_BATTLE_FREE
      and state.step >= STEP_SLOT and state.step <= STEP_TUTORIAL_COMPLETE
end

function Tutorial.isBattleReadyStep()
  return state.running == true and (state.step == STEP_BATTLE_READY or state.step == STEP_FINAL_READY)
end

function Tutorial.isUnitHoverStep()
  return state.running == true and state.step == STEP_UNIT_HOVER
end

function Tutorial.isPromotedUnitStep()
  return state.running == true and state.step == STEP_PROMOTED_ARCHER
end

function Tutorial.isPositionStep()
  return state.running == true and state.step == STEP_POSITION
end

function Tutorial.isNudgeActionStep()
  return state.running == true and state.step == STEP_NUDGE_ACTION
end

function Tutorial.isAbsorbButtonStep()
  return state.running == true and (state.step == STEP_ABSORB_BUTTON or state.step == STEP_FREE_ABSORB_BUTTON)
end

function Tutorial.isAbsorbDragStep()
  return state.running == true and state.step == STEP_ABSORB_DRAG
end

function Tutorial.isFreeAbsorbStep()
  return state.running == true and state.step == STEP_FREE_ABSORB
end

function Tutorial.isAbsorbModalStep()
  return state.running == true and state.step == STEP_ABSORB_MODAL
end

function Tutorial.isImprintInspectStep()
  return state.running == true and state.step == STEP_IMPRINT_INSPECT
end

function Tutorial.isFinalReadyStep()
  return state.running == true and state.step == STEP_FINAL_READY
end

function Tutorial.isCoreSelectStep()
  return state.running == true and state.step == STEP_CORE_SELECT
end

function Tutorial.isClassPromotionStep()
  return state.running == true and (state.step == STEP_CLASS_PROMOTION
      or state.step == STEP_CLASS_SKILL_HOVER or state.step == STEP_CLASS_CHOOSE)
end

function Tutorial.isClassSkillHoverStep()
  return state.running == true and state.step == STEP_CLASS_SKILL_HOVER
end

function Tutorial.isClassChooseStep()
  return state.running == true and state.step == STEP_CLASS_CHOOSE
end

function Tutorial.isShopIntroStep()
  return state.running == true and state.step == STEP_SHOP_INTRO
end

function Tutorial.isShopBuyStep()
  return state.running == true and state.step == STEP_SHOP_BUY
end

function Tutorial.isShopReturnStep()
  return state.running == true and state.step == STEP_SHOP_RETURN
end

function Tutorial.onShopIntroOpened()
  if not Tutorial.isShopIntroStep() then return false end
  state.step = STEP_SHOP_CURRENCY
  state.stepT = 0
  state.stepElapsed = 0
  return true
end

function Tutorial.prepareShopOffers(ui)
  if not (state.running and state.step >= STEP_SHOP_CURRENCY and state.step <= STEP_SHOP_RETURN and ui) then
    return false
  end
  local ok, Item = pcall(require, 'src.game.item')
  if not (ok and Item and Item.getById) then return false end
  local fist = Item.getById('SturdyFist')
  local shield = Item.getById('SturdyShield')
  local aid = Item.getById('FirstAid')
  if not (fist and shield and aid) then return false end
  ui._itemOffers = { fist, shield, aid }
  ui._itemShopPurchased = {}
  state.shopTargetIndex = 1
  return true
end

function Tutorial.hitTestShopBuy(ui, x, y)
  if not Tutorial.isShopBuyStep() then return false end
  local rects = ui and ui._tutorialShopOfferRects
  local r = rects and rects[state.shopTargetIndex or 1]
  return r and x >= r.x and x <= r.x + r.w and y >= r.y and y <= r.y + r.h or false
end

function Tutorial.onShopItemPurchased(def, index)
  if not Tutorial.isShopBuyStep() then return false end
  if not (def and def.key == 'SturdyFist' and tonumber(index) == (state.shopTargetIndex or 1)) then return false end
  state.step = STEP_SHOP_ITEM_BOUGHT
  state.stepT = 0
  state.stepElapsed = 0
  return true
end

function Tutorial.onBattlefieldReturned()
  if not Tutorial.isShopReturnStep() then return false end
  state.step = STEP_WAVE_TYPES
  state.stepT = 0
  state.stepElapsed = 0
  return true
end

function Tutorial.isFreeRosterControlStep()
  return state.running == true and state.step == STEP_FINAL_READY
end

function Tutorial.shouldDimMainBackground()
  if not state.running then return false end
  return state.step == STEP_POSITION
      or state.step == STEP_ABSORB_DRAG
      or state.step == STEP_FREE_ABSORB
      or state.step == STEP_IMPRINT_INSPECT
      or state.step == STEP_FINAL_READY
      or state.step == STEP_WAVE_TYPES
      or state.step == STEP_TUTORIAL_COMPLETE
end

function Tutorial.getMainBackgroundDimAlpha()
  if not Tutorial.shouldDimMainBackground() then return 1 end
  if state.step == STEP_ABSORB_DRAG or state.step == STEP_FREE_ABSORB then
    return 0.62
  end
  return 0.35
end

function Tutorial.requiresAbsorbConfirmOnly()
  return Tutorial.isAbsorbModalStep()
end

function Tutorial.allowsUnitHover()
  return state.running == true and (state.step == STEP_UNIT_HOVER or state.step == STEP_POSITION
      or state.step == STEP_ABSORB_DRAG or state.step == STEP_FREE_ABSORB
      or state.step == STEP_IMPRINT_INSPECT or state.step == STEP_FINAL_READY
      or state.step == STEP_PROMOTED_ARCHER or state.step == STEP_SHOP_INTRO)
end

function Tutorial.getGuidedSpinKind()
  if not state.running then return nil end
  if state.step == STEP_SLOT then return 'archer' end
  if state.step == STEP_SECOND_SPIN then return 'warrior' end
  if state.step == STEP_REWARD_SPIN then return 'mage_spear' end
  if state.step == STEP_MORE_SPIN then return 'nudge_setup' end
  if state.step == STEP_CORE_SPIN then return 'core_no_win' end
  if state.step == STEP_POST_CORE_SLOT then return 'post_core_archer' end
  if state.step == STEP_POST_CORE_SECOND_SPIN then return 'post_core_spears' end
  return nil
end

function Tutorial.canContinueFromWin()
  local winStep = state.step == STEP_ARCHER_WIN or state.step == STEP_WARRIOR_WIN
      or state.step == STEP_WAVE_REWARD or state.step == STEP_NUDGE_MISS or state.step == STEP_NUDGE_WIN
      or state.step == STEP_CORE_COUNTER or state.step == STEP_POST_CORE_ARCHER_WIN
      or state.step == STEP_SLOT_BROKEN or state.step == STEP_MAX_UNIT_NOTICE
      or state.step == STEP_CLASS_PROMOTION or state.step == STEP_PROMOTED_ARCHER
      or state.step == STEP_SHOP_CURRENCY or state.step == STEP_SHOP_ITEM_BOUGHT
      or state.step == STEP_WAVE_TYPES or state.step == STEP_TUTORIAL_COMPLETE
  return state.running == true and winStep and (state.stepElapsed or 0) >= (CONTINUE_DELAY + 0.35)
end

function Tutorial.continueFromWin()
  if not Tutorial.canContinueFromWin() then return false end
  if state.step == STEP_ARCHER_WIN then
    state.step = STEP_SECOND_SPIN
    state.stepT = 0
  elseif state.step == STEP_WARRIOR_WIN then
    state.step = STEP_UNIT_HOVER
    state.unitHoverT = 0
    state.stepT = 1
  elseif state.step == STEP_WAVE_REWARD then
    state.step = STEP_REWARD_SPIN
    state.stepT = 0
  elseif state.step == STEP_NUDGE_MISS then
    state.step = STEP_NUDGE_ACTION
    state.stepT = 0
  elseif state.step == STEP_NUDGE_WIN then
    state.nudgePressed = false
    state.step = STEP_ABSORB_BUTTON
    state.stepT = 0
  elseif state.step == STEP_CORE_COUNTER then
    state.step = STEP_CORE_SPIN
    state.stepT = 0
  elseif state.step == STEP_POST_CORE_ARCHER_WIN then
    state.step = STEP_POST_CORE_SECOND_SPIN
    state.stepT = 0
  elseif state.step == STEP_SLOT_BROKEN then
    state.step = STEP_MAX_UNIT_NOTICE
    state.stepT = 0
  elseif state.step == STEP_MAX_UNIT_NOTICE then
    state.step = STEP_FREE_ABSORB_BUTTON
    state.stepT = 0
  elseif state.step == STEP_CLASS_PROMOTION then
    -- Skip the skill-icon inspection lesson and proceed directly to class choice.
    state.step = STEP_CLASS_CHOOSE
    state.stepT = 0
  elseif state.step == STEP_PROMOTED_ARCHER then
    state.step = STEP_SHOP_INTRO
    state.stepT = 0
  elseif state.step == STEP_SHOP_CURRENCY then
    state.step = STEP_SHOP_BUY
    state.stepT = 0
  elseif state.step == STEP_SHOP_ITEM_BOUGHT then
    state.step = STEP_SHOP_RETURN
    state.stepT = 0
  elseif state.step == STEP_WAVE_TYPES then
    state.step = STEP_TUTORIAL_COMPLETE
    state.stepT = 0
  elseif state.step == STEP_TUTORIAL_COMPLETE then
    Tutorial.stop(rawget(_G, 'ui'))
    return 'complete'
  end
  state.stepElapsed = 0
  return true
end

function Tutorial.canSpin()
  return state.running == true and (state.step == STEP_SLOT or state.step == STEP_SECOND_SPIN
      or state.step == STEP_REWARD_SPIN or state.step == STEP_MORE_SPIN or state.step == STEP_CORE_SPIN
      or state.step == STEP_POST_CORE_SLOT or state.step == STEP_POST_CORE_SECOND_SPIN)
      and state.spinStarted ~= true
end

function Tutorial.getSpinStickOutlinePulse()
  if not Tutorial.canSpin() then return nil end
  local t = 0
  if love and love.timer and love.timer.getTime then
    t = love.timer.getTime()
  else
    t = state.stepElapsed or state.stepT or 0
  end
  local wave = 0.5 + 0.5 * math.sin(t * math.pi * 2.0 * 1.35)
  return {
    alpha = 0.45 + 0.5 * wave,
    radius = 1.8 + 0.8 * wave,
  }
end

function Tutorial.onSpinStarted()
  if not Tutorial.canSpin() then return false end
  local wasSecond = state.step == STEP_SECOND_SPIN
  local wasReward = state.step == STEP_REWARD_SPIN
  local wasMore = state.step == STEP_MORE_SPIN
  local wasCore = state.step == STEP_CORE_SPIN
  local wasPostCore = state.step == STEP_POST_CORE_SLOT
  local wasPostCoreSecond = state.step == STEP_POST_CORE_SECOND_SPIN
  state.spinStarted = true
  if wasMore then state.nudgePressed = false end
  if wasSecond then
    state.step = STEP_SECOND_SPINNING
  elseif wasReward then
    state.step = STEP_REWARD_SPINNING
  elseif wasMore then
    state.step = STEP_MORE_SPINNING
  elseif wasCore then
    state.step = STEP_CORE_SPINNING
  elseif wasPostCore then
    state.step = STEP_POST_CORE_SPINNING
  elseif wasPostCoreSecond then
    state.step = STEP_POST_CORE_SECOND_SPINNING
  else
    state.step = STEP_GOLD
  end
  -- The second-spin prompt remains the same window while the reels start, so
  -- do not replay its floating entrance animation.
  state.stepT = (wasSecond or wasReward or wasMore or wasCore or wasPostCore or wasPostCoreSecond) and 1 or 0
  state.stepElapsed = 0
  return true
end

local getRosterUnit

function Tutorial.onTutorialWinSpawned(ui, gameLayout, rosterIndex, kind)
  if not state.running then return false end
  if kind == 'mage_spear' then
    local bf = rawget(_G, 'battlefield')
    local sym = bf and bf.rosterSymbols and rosterIndex and bf.rosterSymbols[rosterIndex]
    if sym == 'S' then state.spearRosterIndex = rosterIndex end
    if state.spearRosterIndex then
      state.step = STEP_MORE_SPIN
      state.stepT = 0
      state.stepElapsed = 0
      state.spinStarted = false
      state.nudgePressed = false
      state.winLayout = gameLayout
      return true
    end
    return false
  elseif kind == 'post_core_archer' then
    state.step = STEP_POST_CORE_ARCHER_WIN
    state.postCoreArcherRosterIndex = rosterIndex
    state.postCoreArcherRef = getRosterUnit(rosterIndex)
    state.winRosterIndex = rosterIndex
  elseif kind == 'post_core_spears' then
    local bf = rawget(_G, 'battlefield')
    local sym = bf and bf.rosterSymbols and rosterIndex and bf.rosterSymbols[rosterIndex]
    if sym == 'S' then
      state.postCoreSpearCount = (state.postCoreSpearCount or 0) + 1
    end
    state.winLayout = gameLayout
    state.spinStarted = false
    if (state.postCoreSpearCount or 0) >= 2 then
      state.step = STEP_SLOT_BROKEN
      state.stepT = 0
      state.stepElapsed = 0
      return true
    end
    return false
  elseif kind == 'nudge_setup' then
    if state.step == STEP_NUDGE_WIN and state.nudgePressed then
      state.extraWarriorRosterIndex = rosterIndex
      state.winLayout = gameLayout
      state.winRosterIndex = rosterIndex
      state.spinStarted = false
      return true
    end
    state.step = STEP_NUDGE_WIN
    state.extraWarriorRosterIndex = rosterIndex
  elseif kind == 'warrior' then
    state.step = STEP_WARRIOR_WIN
    state.warriorRosterIndex = rosterIndex
  else
    state.step = STEP_ARCHER_WIN
    state.archerRosterIndex = rosterIndex
    state.archerRef = getRosterUnit(rosterIndex)
  end
  state.stepT = 0
  state.stepElapsed = 0
  state.winLayout = gameLayout
  state.winRosterIndex = rosterIndex
  state.spinStarted = false
  return true
end

function Tutorial.onWaveEnded(ui, summary, reward)
  local waveId = tonumber(summary and summary.waveId) or 0
  if not (state.running and state.step == STEP_BATTLE_FREE and summary and summary.victory) then
    return false
  end
  if waveId == 1 then
    state.step = STEP_WAVE_REWARD
  elseif waveId == 2 then
    state.step = STEP_CORE_COUNTER
    local scroll = rawget(_G, 'scrollIntroAnim')
    if scroll then
      scroll.spinCountdown = 1
      scroll.countdownModalPending = false
      scroll.countdownModalTriggered = false
      scroll.squashT = love and love.timer and love.timer.getTime and love.timer.getTime() or scroll.squashT
    end
  else
    return false
  end
  state.stepT = 0
  state.stepElapsed = 0
  state.waveReward = tonumber(reward) or 0
  if ui then
    ui._shopMode = false
    ui._stoneMode = false
  end
  return true
end

function Tutorial.onCoreSelected(ui)
  if not Tutorial.isCoreSelectStep() then return false end
  state.step = STEP_POST_CORE_SLOT
  state.stepT = 0
  state.stepElapsed = 0
  state.spinStarted = false
  return true
end

function Tutorial.onNudgePressed(index)
  if not (state.running and state.step == STEP_NUDGE_ACTION and index == 2) then return false end
  state.step = STEP_NUDGE_WIN
  state.stepT = 0
  state.stepElapsed = 0
  state.nudgePressed = true
  return true
end

function Tutorial.onAbsorbButtonPressed()
  if not Tutorial.isAbsorbButtonStep() then return false end
  if state.step == STEP_FREE_ABSORB_BUTTON then
    state.step = STEP_FREE_ABSORB
  else
    state.step = STEP_ABSORB_DRAG
  end
  state.stepT = 0
  state.stepElapsed = 0
  return true
end

function Tutorial.onAbsorbModalOpened()
  if not Tutorial.isAbsorbDragStep() then return false end
  state.step = STEP_ABSORB_MODAL
  state.stepT = 1
  return true
end

local function hasAnyImprint(ref)
  if not (ref and type(ref.imprints) == 'table') then return false end
  for _, imp in pairs(ref.imprints) do
    if imp ~= nil then return true end
  end
  return false
end

local function isArcherRosterRef(ref)
  return ref ~= nil and (ref.sym == 'A'
      or ref == getRosterUnit(state.archerRosterIndex)
      or ref == state.archerRef
      or ref == getRosterUnit(state.postCoreArcherRosterIndex)
      or ref == state.postCoreArcherRef
      or ref == state.promotedUnitRef)
end

local function getFreeAbsorbReceiver()
  local candidates = {
    getRosterUnit(state.archerRosterIndex),
    state.archerRef,
    getRosterUnit(state.postCoreArcherRosterIndex),
    state.postCoreArcherRef,
    state.promotedUnitRef,
  }
  local bf = rawget(_G, 'battlefield')
  if bf and bf.rosterUnits then
    for _, ru in ipairs(bf.rosterUnits) do
      if ru and ru.sym == 'A' then
        table.insert(candidates, ru)
      end
    end
  end
  for _, ref in ipairs(candidates) do
    if isArcherRosterRef(ref) and hasAnyImprint(ref) then
      return ref
    end
  end
  return nil
end

function Tutorial.isAllowedAbsorbVictim(ref)
  if ref == nil then return false end
  if state.running and state.step == STEP_FREE_ABSORB then
    -- In the free absorb tutorial, an archer that already owns an imprint must
    -- stay movable only.  Dragging it over another unit should not open/trigger
    -- absorb; the normal white placement outline remains.
    if isArcherRosterRef(ref) and hasAnyImprint(ref) then return false end
    return true
  end
  return ref == getRosterUnit(state.spearRosterIndex)
end

function Tutorial.isAllowedAbsorbPair(victim, absorber)
  if not (victim and absorber) then return false end
  if state.running and state.step == STEP_FREE_ABSORB then
    return Tutorial.isAllowedAbsorbVictim(victim) and absorber == getFreeAbsorbReceiver()
  end
  return Tutorial.isAllowedAbsorbVictim(victim) and absorber == getRosterUnit(state.archerRosterIndex)
end

function Tutorial.onAbsorbCompleted(ui, info)
  if state.running and state.step == STEP_FREE_ABSORB then
    return true
  end
  if not (state.running and (state.step == STEP_ABSORB_MODAL or state.step == STEP_ABSORB_DRAG)) then return false end
  if not info or info.absorber ~= getRosterUnit(state.archerRosterIndex) then return false end
  state.step = STEP_IMPRINT_INSPECT
  state.stepT = 0
  state.stepElapsed = 0
  state.imprintInspectT = 0
  local bf = rawget(_G, 'battlefield')
  if bf then bf.absorbMode = false end
  return true
end

getRosterUnit = function(index)
  local bf = rawget(_G, 'battlefield')
  return bf and bf.rosterUnits and index and bf.rosterUnits[index] or nil
end

function Tutorial.isTutorialRosterUnit(ref)
  return ref ~= nil and (ref == getRosterUnit(state.archerRosterIndex) or ref == getRosterUnit(state.warriorRosterIndex))
end

function Tutorial.isArcherUnit(ref)
  return ref ~= nil and (ref == getRosterUnit(state.archerRosterIndex)
      or ref == state.archerRef
      or ref == getRosterUnit(state.postCoreArcherRosterIndex)
      or ref == state.postCoreArcherRef
      or ref == state.promotedUnitRef)
end

function Tutorial.onClassSkillHovered(index)
  if not (state.running and state.step == STEP_CLASS_SKILL_HOVER) then return false end
  index = tonumber(index) or 0
  if index <= 0 then return false end
  state.classSkillHovered = state.classSkillHovered or {}
  state.classSkillHovered[index] = true
  if state.classSkillHovered[1] and state.classSkillHovered[2] then
    -- Let the player read the second skill tooltip before replacing this guide.
    if state.classSkillCompleteT == nil then state.classSkillCompleteT = 0 end
  end
  return true
end

function Tutorial.onRosterDragStarted(ref)
  if not (state.running and state.step == STEP_POSITION and Tutorial.isTutorialRosterUnit(ref)) then return false end
  state.dragStartRef = ref
  state.dragStartX = ref.x
  state.dragStartY = ref.y
  return true
end

function Tutorial.onRosterDropped(ref)
  if not (state.running and state.step == STEP_POSITION and ref) then return false end
  local archer = getRosterUnit(state.archerRosterIndex)
  local warrior = getRosterUnit(state.warriorRosterIndex)
  local moved = state.dragStartRef == ref and
      (math.abs((ref.x or 0) - (state.dragStartX or ref.x or 0)) >= 2
        or math.abs((ref.y or 0) - (state.dragStartY or ref.y or 0)) >= 2)
  state.dragStartRef, state.dragStartX, state.dragStartY = nil, nil, nil
  if moved and ref == archer then state.movedArcher = true end
  if moved and ref == warrior then state.movedWarrior = true end
  if state.movedArcher and state.movedWarrior and archer and warrior
      and (warrior.x or 0) > (archer.x or 0) + 4 then
    state.step = STEP_BATTLE_READY
    state.stepT = 0
    state.stepElapsed = 0
    return true
  end
  return false
end

function Tutorial.update(dt, vx, vy, ui)
  if ui then
    ui._tutorialShopIntroFocus = state.running == true and state.step == STEP_SHOP_INTRO or nil
    ui._tutorialBattleReturnFocus = state.running == true and state.step == STEP_SHOP_RETURN or nil
    ui._tutorialRunning = state.running == true or nil
  end
  if state.running then
    state.stepT = math.min(1, (state.stepT or 0) + (dt or 0) * 3.0)
    state.stepElapsed = (state.stepElapsed or 0) + (dt or 0)
    if state.step == STEP_UNIT_HOVER then
      local size = tonumber(ui and ui.battle and ui.battle.allySize32) or 64
      local hovered = false
      for _, index in ipairs({ state.archerRosterIndex, state.warriorRosterIndex }) do
        local unit = getRosterUnit(index)
        if unit and unit.x and unit.y and math.abs((vx or -9999) - unit.x) <= size * 0.5
            and math.abs((vy or -9999) - unit.y) <= size * 0.5 then
          hovered = true
          break
        end
      end
      if hovered then
        state.unitHoverT = math.min(2, (state.unitHoverT or 0) + (dt or 0))
      else
        state.unitHoverT = 0
      end
      if (state.unitHoverT or 0) >= UNIT_HOVER_CONFIRM_SEC then
        state.step = STEP_POSITION
        state.stepT = 0
        state.stepElapsed = 0
      end
    elseif state.step == STEP_MORE_SPINNING then
      local slot = rawget(_G, 'slot')
      if not state.nudgePressed and slot and slot.spin and not slot.spin.active and slot.result and slot.result.checked
          and not slot.result.won and not (slot.result.winSeq and slot.result.winSeq.active) then
        state.step = STEP_NUDGE_ACTION
        state.stepT = 0
        state.stepElapsed = 0
        state.spinStarted = false
      end
    elseif state.step == STEP_CORE_SPINNING then
      if ui and ui._coreSelect and ui._coreSelect.active then
        state.step = STEP_CORE_SELECT
        state.stepT = 0
        state.stepElapsed = 0
        state.spinStarted = false
        state.coreSelectTipReady = false
      end
    elseif state.step == STEP_POST_CORE_SPINNING then
      local slot = rawget(_G, 'slot')
      if slot and slot.spin and not slot.spin.active and slot.result and slot.result.checked
          and not (slot.result.winSeq and slot.result.winSeq.active) then
        state.step = STEP_POST_CORE_ARCHER_WIN
        state.stepT = 0
        state.stepElapsed = 0
        state.spinStarted = false
      end
    elseif state.step == STEP_POST_CORE_SECOND_SPINNING then
      local slot = rawget(_G, 'slot')
      if slot and slot.spin and not slot.spin.active and slot.result and slot.result.checked
          and not (slot.result.winSeq and slot.result.winSeq.active) then
        state.step = STEP_SLOT_BROKEN
        state.stepT = 0
        state.stepElapsed = 0
        state.spinStarted = false
      end
    elseif state.step == STEP_FREE_ABSORB then
      local bf = rawget(_G, 'battlefield')
      local ru = bf and bf.classSelect and bf.classSelect.ru
      if ru and ru.sym == 'A' then
        state.promotedUnitRef = ru
        state.step = STEP_CLASS_PROMOTION
        state.stepT = 0
        state.stepElapsed = 0
        state.classSkillHovered = {}
      end
    elseif state.step == STEP_CLASS_SKILL_HOVER then
      local bf = rawget(_G, 'battlefield')
      local hovered = bf and bf.classSelect and bf.classSelect._hoveredSkill
      if hovered and hovered.cardIndex then
        Tutorial.onClassSkillHovered(hovered.cardIndex)
      end
      if state.classSkillCompleteT ~= nil then
        state.classSkillCompleteT = state.classSkillCompleteT + math.max(0, dt or 0)
        if state.classSkillCompleteT >= 0.7 then
          state.step = STEP_CLASS_CHOOSE
          state.stepT = 0
          state.stepElapsed = 0
          state.classSkillCompleteT = nil
        end
      end
    elseif state.step == STEP_CLASS_CHOOSE then
      local bf = rawget(_G, 'battlefield')
      if not (bf and bf.classSelect) then
        local archer = state.promotedUnitRef or state.postCoreArcherRef or getRosterUnit(state.postCoreArcherRosterIndex)
        local promotedRawName = archer and (archer.subclassName or archer.subclass or archer.subclassKey or archer.name)
            or tutorialText('unit_archer')
        state.promotedName = lang.translateUnitName(tostring(promotedRawName), _G.currentGameLang or 'ko')
        if bf then bf.absorbMode = false end
        local setAnim = rawget(_G, 'firemanSetAnim')
        if setAnim then pcall(setAnim, 'off') end
        state.step = STEP_PROMOTED_ARCHER
        state.stepT = 0
        state.stepElapsed = 0
      end
    elseif state.step == STEP_ABSORB_DRAG then
      local bf = rawget(_G, 'battlefield')
      if bf and bf.imprintModal and bf.imprintModal.active then Tutorial.onAbsorbModalOpened() end
    elseif state.step == STEP_IMPRINT_INSPECT then
      local tooltip = ui and ui.tooltip
      local archer = getRosterUnit(state.archerRosterIndex)
      if tooltip and tooltip.locked and tooltip.target and tooltip.target.ref == archer then
        state.imprintInspectT = (state.imprintInspectT or 0) + (dt or 0)
      else
        state.imprintInspectT = 0
      end
      if (state.imprintInspectT or 0) >= 3.0 then
        state.step = STEP_FINAL_READY
        state.stepT = 0
        state.stepElapsed = 0
      end
    end
    return
  end
  if not state.active then return end
  state.t = math.min(1, (state.t or 0) + (dt or 0) * 3.2)
  state.skipLockElapsed = math.min(WELCOME_SKIP_LOCK_SEC,
    (state.skipLockElapsed or 0) + math.max(0, dt or 0))
  local layout = getLayout(ui)
  state.buttons = layout
  if buttonHit(vx or -9999, vy or -9999, layout.start, layout.buttonScale) then
    state.hovered = 'start'
  elseif isWelcomeSkipUnlocked()
      and buttonHit(vx or -9999, vy or -9999, layout.skip, layout.buttonScale) then
    state.hovered = 'skip'
  else
    state.hovered = nil
  end
  state.hoverStart = (state.hoverStart or 0) + ((state.hovered == 'start' and 1 or 0) - (state.hoverStart or 0)) * 0.25
  state.hoverSkip = (state.hoverSkip or 0) + ((state.hovered == 'skip' and 1 or 0) - (state.hoverSkip or 0)) * 0.25
end

local function choose(action)
  if not state.active then return nil end
  state.pending = false
  if action == 'start' then
    state.active = false
    state.running = true
    state.skipped = false
    state.step = STEP_SLOT
    state.spinStarted = false
    state.stepT = 0
    state.stepElapsed = 0
    state.winLayout = nil
    state.winRosterIndex = nil
    state.archerRosterIndex = nil
    state.archerRef = nil
    state.warriorRosterIndex = nil
    state.mageRosterIndex = nil
    state.spearRosterIndex = nil
    state.extraWarriorRosterIndex = nil
    state.postCoreArcherRosterIndex = nil
    state.postCoreArcherRef = nil
    state.promotedUnitRef = nil
    state.postCoreSpearCount = 0
    state.classSkillHovered = nil
    state.classSkillCompleteT = nil
    state.promotedName = nil
    state.unitHoverT = 0
    state.movedArcher = false
    state.movedWarrior = false
    state.dragStartRef, state.dragStartX, state.dragStartY = nil, nil, nil
    return 'start'
  elseif action == 'skip' then
    state.active = false
    state.running = false
    state.skipped = true
    state.step = 0
    return 'skip'
  end
  return nil
end

function Tutorial.mousepressed(vx, vy, button, ui)
  if not state.active then return nil end
  if button ~= 1 then return 'blocked' end
  if (state.t or 0) < 0.82 then return 'blocked' end
  local layout = state.buttons or getLayout(ui)
  local startRect = displayedButtonRect(layout, 'start', ui)
  local skipRect = displayedButtonRect(layout, 'skip', ui)
  if buttonHit(vx, vy, startRect, layout.buttonScale) then return choose('start') end
  if isWelcomeSkipUnlocked() and buttonHit(vx, vy, skipRect, layout.buttonScale) then return choose('skip') end
  return 'blocked'
end

function Tutorial.keypressed(key)
  if not state.active then return nil end
  if (state.t or 0) < 0.82 then return 'blocked' end
  if key == 'return' or key == 'kpenter' or key == 'space' then
    return choose('start')
  end
  return 'blocked'
end

local function drawCentered(font, text, centerX, y, color)
  if font then love.graphics.setFont(font) end
  local f = love.graphics.getFont()
  love.graphics.setColor(color)
  love.graphics.print(text, math.floor(centerX - f:getWidth(text) * 0.5 + 0.5), math.floor(y + 0.5))
end

local function clamp01(v)
  if v < 0 then return 0 end
  if v > 1 then return 1 end
  return v
end

local function easeOutCubic(v)
  v = clamp01(v)
  return 1 - (1 - v) * (1 - v) * (1 - v)
end

local function easeSmooth(v)
  v = clamp01(v)
  return v * v * (3 - 2 * v)
end

local function drawCenteredRich(font, parts, centerX, y, defaultColor)
  if font then love.graphics.setFont(font) end
  local f = love.graphics.getFont()
  local totalW = 0
  for _, part in ipairs(parts or {}) do
    totalW = totalW + f:getWidth(part.text or '')
  end
  local x = math.floor(centerX - totalW * 0.5 + 0.5)
  local py = math.floor(y + 0.5)
  for _, part in ipairs(parts or {}) do
    local text = part.text or ''
    love.graphics.setColor(part.color or defaultColor)
    love.graphics.print(text, x, py)
    x = x + f:getWidth(text)
  end
end

local function drawPixelPanel(ui, x, y, w, h, alpha, color)
  local px = math.max(1, math.floor(getUnitPixelSize(ui) + 0.5))
  local steps = 2
  -- Borderless pixel panel: one solid shape with stepped corners.
  local c = color or { 118 / 255, 82 / 255, 91 / 255, 0.98 }
  love.graphics.setColor(c[1] or 1, c[2] or 1, c[3] or 1, (c[4] or 1) * alpha)
  for i = 0, steps - 1 do
    local inset = (steps - i) * px
    love.graphics.rectangle('fill', x + inset, y + i * px, w - inset * 2, px)
    love.graphics.rectangle('fill', x + inset, y + h - (i + 1) * px, w - inset * 2, px)
  end
  love.graphics.rectangle('fill', x, y + steps * px, w, h - steps * px * 2)
end

local function normalizeRichLine(line)
  if type(line) == 'table' and line.parts then return line.parts end
  if type(line) == 'table' and line[1] then return line end
  return { { text = tostring(line or '') } }
end

local function measureRichLine(font, line, iconScale)
  local parts = normalizeRichLine(line)
  local w = 0
  for i, part in ipairs(parts) do
    if part.icon == 'gold' or part.icon == 'mouseRight' or part.icon == 'mouseLeft'
        or part.icon == 'judgement' or part.icon == 'boss' then
      local icon = part.icon == 'gold' and ensureGoldIcon()
          or (part.icon == 'mouseRight' or part.icon == 'mouseLeft') and ensureMouseIcon(part.icon)
          or ensureWaveTypeIcon(part.icon)
      local nextText = parts[i + 1] and parts[i + 1].text or ''
      local gap = tostring(nextText):match('^%s') and 0 or (font and font:getWidth(' ') or 4)
      w = w + ((icon and icon:getWidth() or 8) * iconScale) + gap
    else
      w = w + (font and font:getWidth(part.text or '') or 0)
    end
  end
  return w
end

local function drawRichLine(font, line, x, y, color, alpha, iconScale, iconOffsetY, numberColor)
  if font then love.graphics.setFont(font) end
  local parts = normalizeRichLine(line)
  local cx = x
  for i, part in ipairs(parts) do
    if part.icon == 'gold' or part.icon == 'mouseRight' or part.icon == 'mouseLeft'
        or part.icon == 'judgement' or part.icon == 'boss' then
      local icon = part.icon == 'gold' and ensureGoldIcon()
          or (part.icon == 'mouseRight' or part.icon == 'mouseLeft') and ensureMouseIcon(part.icon)
          or ensureWaveTypeIcon(part.icon)
      if icon then
        local fh = (font and font.getHeight and font:getHeight()) or icon:getHeight()
        local iy = math.floor(y + (fh - icon:getHeight() * iconScale) * 0.5 + (iconOffsetY or 0) + 0.5)
        love.graphics.setColor(1, 1, 1, alpha)
        love.graphics.draw(icon, math.floor(cx + 0.5), iy, 0, iconScale, iconScale)
        local nextText = parts[i + 1] and parts[i + 1].text or ''
        local gap = tostring(nextText):match('^%s') and 0 or (font and font:getWidth(' ') or 4)
        cx = cx + icon:getWidth() * iconScale + gap
      end
    else
      local text = part.text or ''
      local c = part.color or color
      local pos = 1
      while pos <= #text do
        local ns, ne = string.find(text, '%d+', pos)
        local stop = ns and (ns - 1) or #text
        if stop >= pos then
          local chunk = string.sub(text, pos, stop)
          love.graphics.setColor(c[1] or 1, c[2] or 1, c[3] or 1, alpha)
          love.graphics.print(chunk, math.floor(cx + 0.5), math.floor(y + 0.5))
          cx = cx + (font and font:getWidth(chunk) or 0)
        end
        if not ns then break end
        local number = string.sub(text, ns, ne)
        local nc = numberColor or { 0.96, 0.78, 0.32 }
        love.graphics.setColor(nc[1] or 1, nc[2] or 1, nc[3] or 1, alpha)
        love.graphics.print(number, math.floor(cx + 0.5), math.floor(y + 0.5))
        cx = cx + (font and font:getWidth(number) or 0)
        pos = ne + 1
      end
    end
  end
end

local function drawTutorialText(font, text, x, y, color)
  if font then love.graphics.setFont(font) end
  love.graphics.setColor(color)
  love.graphics.print(text, math.floor(x + 0.5), math.floor(y + 0.5))
end

local function getSlotFocusRect(ui, gameLayout)
  local W = (ui and ui.virtual and ui.virtual.W) or 640
  local H = (ui and ui.virtual and ui.virtual.H) or 360
  local sp = gameLayout and gameLayout.slotPanel
  if not sp then
    return { x = 0, y = 0, w = math.floor(W * 0.48), h = H }
  end
  local cfg = (ui and ui.tutorial and ui.tutorial.slotFocus) or {}
  local yOff = (ui and ui.slot and ui.slot.bgAnimY) or 0
  local x = sp.x + (tonumber(cfg.offsetX) or -20)
  local y = sp.y + yOff + (tonumber(cfg.offsetY) or -24)
  local w = sp.w + (tonumber(cfg.extraW) or 64)
  local h = sp.h + (tonumber(cfg.extraH) or 54)
  if x < 0 then w = w + x; x = 0 end
  if y < 0 then h = h + y; y = 0 end
  if x + w > W then w = W - x end
  if y + h > H then h = H - y end
  return { x = math.floor(x + 0.5), y = math.floor(y + 0.5), w = math.floor(w + 0.5), h = math.floor(h + 0.5) }
end

local function drawFullScreenImageMasked(img, ox, oy, vW, vH)
  if not img then return end
  local iw, ih = img:getWidth(), img:getHeight()
  if iw <= 0 or ih <= 0 then return end
  if iw == vW and ih == vH then
    love.graphics.draw(img, ox or 0, oy or 0)
  else
    love.graphics.draw(img, ox or 0, oy or 0, 0, vW / iw, vH / ih)
  end
end

local function drawSlotMachineStencil(ui, gameLayout)
  local shader = ensureAlphaDiscardShader()
  if shader then love.graphics.setShader(shader) end
  love.graphics.setColor(1, 1, 1, 1)

  local vW = (ui and ui.virtual and ui.virtual.W) or 640
  local vH = (ui and ui.virtual and ui.virtual.H) or 360
  local sp = gameLayout and gameLayout.slotPanel
  local shx = (spinShake and spinShake.x) or 0
  local shy = (spinShake and spinShake.y) or 0
  local bgY = (slotBgAnim and slotBgAnim.y) or 0
  local stickyY = ((ui and ui.slot and ui.slot.stickyOffsetY) or 0)
  local pressY = (spinPressShake and spinPressShake.y) or 0
  local jx = (slotBgJitter and slotBgJitter.x) or 0
  local jy = (slotBgJitter and slotBgJitter.y) or 0
  local ropeY = ((ui and ui.slot and ui.slot.ropeOffsetY) or 0)

  do
    local msx = (slotBgSquash and slotBgSquash.sx) or 1
    local msy = (slotBgSquash and slotBgSquash.sy) or 1
    local bx = math.floor(shx + 0.5) + jx
    local by = math.floor(bgY + shy + pressY + stickyY + 0.5) + jy
    local ax, ay = vW * 0.5, vH * 0.5
    if sp then
      local cfg = (ui and ui.slot and ui.slot.lineHitSquash) or {}
      ax = sp.x + sp.w * 0.5 + (cfg.anchorOffsetX or 0)
      ay = sp.y + sp.h * 0.5 + (cfg.anchorOffsetY or 0)
    end
    if backgroundSlotImage then
      local iw, ih = backgroundSlotImage:getWidth(), backgroundSlotImage:getHeight()
      if iw > 0 and ih > 0 then
        love.graphics.draw(backgroundSlotImage, bx + (1 - msx) * ax, by + (1 - msy) * ay, 0, (vW / iw) * msx, (vH / ih) * msy)
      end
    end
  end

  drawFullScreenImageMasked(backgroundSlotRopeImage, math.floor(shx + 0.5) + jx, math.floor(bgY + shy + stickyY + ropeY + 0.5) + jy, vW, vH)
  drawFullScreenImageMasked(backgroundMonsterBodyImage, math.floor(shx + 0.5) + jx, math.floor(bgY + shy + stickyY + 0.5) + jy, vW, vH)
  do
    local img = backgroundMonsterHeadImage
    if monsterHeadAnim and monsterHeadAnim.mode == 'laugh' and backgroundMonsterHeadLaughImage then
      img = backgroundMonsterHeadLaughImage
    end
    local yOff = 0
    local cfg = (ui and ui.monster and ui.monster.headIdle) or { ampPx = 1, freq = 0.5 }
    local amp = math.max(0, cfg.ampPx or 1)
    local freq = cfg.freq or 0.5
    if amp > 0 and freq > 0 then
      if monsterHeadAnim and monsterHeadAnim.mode == 'laugh' then
        yOff = math.floor(math.sin(2 * math.pi * (monsterHeadAnim.freq or 12) * (monsterHeadAnim.t or 0)) * (monsterHeadAnim.ampPx or 2) + 0.5)
      else
        yOff = math.floor(math.sin(2 * math.pi * freq * (monsterHeadIdleT or 0)) * amp + 0.5)
      end
    end
    drawFullScreenImageMasked(backgroundMonsterHeadShadowImage, math.floor(shx + 0.5) + jx, math.floor(bgY + shy + stickyY + yOff + 0.5) + jy, vW, vH)
    drawFullScreenImageMasked(img, math.floor(shx + 0.5) + jx, math.floor(bgY + shy + stickyY + yOff + 0.5) + jy, vW, vH)
  end
  drawFullScreenImageMasked(backgroundSlotLeftImage, math.floor(shx + 0.5) + jx, math.floor(bgY + shy + stickyY + 0.5) + jy, vW, vH)

  do
    local msx = (slotBgSquash and slotBgSquash.sx) or 1
    local msy = (slotBgSquash and slotBgSquash.sy) or 1
    local ox = math.floor(shx + 0.5) + jx
    local oy = math.floor(bgY + shy + stickyY + 0.5) + jy
    local ax, ay = vW * 0.5, vH * 0.5
    if sp then
      local cfg = (ui and ui.slot and ui.slot.lineHitSquash) or {}
      ax = sp.x + sp.w * 0.5 + (cfg.anchorOffsetX or 0)
      ay = sp.y + sp.h * 0.5 + (cfg.anchorOffsetY or 0)
    end
    if backgroundSlotShadowImage then
      local iw, ih = backgroundSlotShadowImage:getWidth(), backgroundSlotShadowImage:getHeight()
      if iw > 0 and ih > 0 then
        love.graphics.draw(backgroundSlotShadowImage, ox + (1 - msx) * ax, oy + (1 - msy) * ay, 0, (vW / iw) * msx, (vH / ih) * msy)
      end
    end
  end

  do
    local stick = loadedAssets and loadedAssets.ui and loadedAssets.ui.spinstick
    if stick and stick.image and stick.quads and stick.quads[1] and sp then
      local cfg = (ui and ui.spinstick) or {}
      local bx = sp.x + sp.w + (cfg.offsetX or 4)
      local by = sp.y + (cfg.offsetY or 0)
      local stX = math.floor(bx + shx + jx + 0.5)
      local stY = math.floor(by + bgY + shy + stickyY + jy + 0.5)
      local frameCount = stick.frames or #stick.quads
      local frame = 1
      if spinStickAnim and spinStickAnim.playing and frameCount > 1 then
        frame = math.max(1, math.min(frameCount, spinStickAnim.frame or 1))
      end
      love.graphics.draw(stick.image, stick.quads[frame] or stick.quads[1], stX, stY)
    end
  end

  if gameLayout and gameLayout.nudgeBtns then
    local img = loadedAssets and loadedAssets.ui and loadedAssets.ui.nudgeButton
    local quads = loadedAssets and loadedAssets.ui and loadedAssets.ui.nudgeButtonQuads
    if img and quads and quads[1] then
      local scale = math.max(1, math.floor(((ui and ui.scale) or 1) + 0.5))
      local nx = math.floor(shx + jx + 0.5)
      local ny = math.floor(bgY + shy + stickyY + pressY + jy + 0.5)
      for _, btn in ipairs(gameLayout.nudgeBtns) do
        love.graphics.draw(img, quads[1], math.floor(btn.x + nx + 0.5), math.floor(btn.y + ny + 0.5), 0, scale, scale)
      end
    end
  end

  love.graphics.setShader()
end

local function drawGoldFocusStencil(ui)
  local cfg = (ui and ui.tutorial and ui.tutorial.goldFocus) or {}
  local gcfg = ui and ui.goldDisplay or {}
  local w = tonumber(cfg.w) or 70
  local h = tonumber(cfg.h) or 22
  local x = tonumber(cfg.x)
  local y = tonumber(cfg.y)
  if not x then
    local gx = tonumber(gcfg.x) or 288
    local align = gcfg.align or 'right'
    x = (align == 'right') and (gx - w) or gx
  end
  if not y then y = (tonumber(gcfg.y) or 10) - 6 end
  love.graphics.rectangle('fill', math.floor(x + 0.5), math.floor(y + 0.5), math.floor(w + 0.5), math.floor(h + 0.5))
end

local function getTutorialUnit(ui)
  local bf = rawget(_G, 'battlefield')
  local unit = nil
  if state.step == STEP_PROMOTED_ARCHER then
    unit = state.promotedUnitRef
  elseif state.step == STEP_POST_CORE_ARCHER_WIN then
    unit = state.postCoreArcherRef or (bf and bf.rosterUnits and state.postCoreArcherRosterIndex and bf.rosterUnits[state.postCoreArcherRosterIndex])
  end
  unit = unit or (bf and bf.rosterUnits and state.winRosterIndex and bf.rosterUnits[state.winRosterIndex])
  return bf, unit
end

local function drawTutorialUnitFocus(ui)
  local _, ru = getTutorialUnit(ui)
  if not (ru and ru.x and ru.y) then return end
  local size = tonumber(ui and ui.battle and ui.battle.allySize32) or 64
  local cfg = (ui and ui.tutorial and ui.tutorial.unitFocus) or {}
  local padX = tonumber(cfg.padX) or 8
  local padY = tonumber(cfg.padY) or 6
  local x = math.floor(ru.x - size * 0.5 - padX + 0.5)
  local y = math.floor(ru.y - size * 0.5 - padY + 0.5)
  local w = math.floor(size + padX * 2 + 0.5)
  local h = math.floor(size + padY * 2 + 0.5)
  love.graphics.setColor(1, 1, 1, 1)
  love.graphics.rectangle('fill', x, y, w, h)
end

local function drawInfoOverlayFocus(ui)
  local ok, Imprint = pcall(require, 'src.ui.imprint')
  local actual = ok and Imprint and Imprint._panelRect
  if actual and actual.w and actual.h then
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.rectangle('fill', math.floor(actual.x + 0.5), math.floor(actual.y + 0.5),
      math.floor(actual.w + 0.5), math.floor(actual.h + 0.5))
    return
  else
    -- The panel is not currently drawn; do not illuminate an estimated area over
    -- the slot machine. Its exact animated bounds will be used on the next frame.
    return
  end
  local W = (ui and ui.virtual and ui.virtual.W) or 640
  local H = (ui and ui.virtual and ui.virtual.H) or 360
  local cfg = ui and ui.imprintPanel or {}
  local scale = tonumber(ui and ui.scale) or 1
  local bgCfg = cfg.slotBg or {}
  local pad = tonumber(cfg.tutorialFocusPad)
  if not pad then pad = 6 * scale end

  local slotX = (tonumber(cfg.slotX) or 15) * scale
  local slotY = (tonumber(cfg.slotY) or 96) * scale
  local bgOffX = tonumber(bgCfg.offsetX) or 0
  local bgOffY = tonumber(bgCfg.offsetY) or 0
  local slotW = (tonumber(cfg.slotW) or 180) * scale
  local slotH = tonumber(cfg.tutorialFocusSlotH) or 40
  local rows = tonumber(cfg.tutorialFocusRows) or 5
  local gap = tonumber(cfg.slotGap) or -1
  local listH = slotH * rows + gap * math.max(0, rows - 1)

  local x = tonumber(cfg.tutorialFocusX) or (slotX + bgOffX - pad)
  local y = tonumber(cfg.tutorialFocusY) or (slotY + bgOffY - pad)
  local w = tonumber(cfg.tutorialFocusW) or (slotW + pad * 2)
  local h = tonumber(cfg.tutorialFocusH) or (listH + pad * 2)
  x = math.max(0, math.min(W, x))
  y = math.max(0, math.min(H, y))
  w = math.max(0, math.min(W - x, w))
  h = math.max(0, math.min(H - y, h))
  love.graphics.setColor(1, 1, 1, 1)
  love.graphics.rectangle('fill', math.floor(x + 0.5), math.floor(y + 0.5), math.floor(w + 0.5), math.floor(h + 0.5))
end

local function getReadyIconInfo(ui, gameLayout)
  local bf = rawget(_G, 'battlefield')
  local assets = rawget(_G, 'loadedAssets')
  local area = gameLayout and gameLayout.right
  local timer = bf and bf.waveTimer
  if not (bf and assets and assets.ui and area and timer) then return nil end
  local complete = (timer.t or 0) >= (timer.dur or 0) or timer.state == 'fading'
  local icon = complete and (assets.ui.battleReadyOpen or assets.ui.battleReadyClosed)
    or (assets.ui.battleReadyClosed or assets.ui.battleReadyOpen)
  if not icon then return nil end
  local basePx = 32
  local size = tonumber(ui and ui.battle and ui.battle.allySize32) or 64
  local ref = assets.units and (assets.units.MiniSwordMan or assets.units.MiniArcherMan or assets.units.MiniSpearMan)
  local pixelScale = size / math.max(1, (ref and ref.frameW) or basePx)
  local cfg = (ui and ui.battle and ui.battle.readyIcon) or {}
  local uiScale = (ui and ui.scale) or 1
  local padX = math.floor(((cfg.padX ~= nil) and cfg.padX or 8) * uiScale)
  local padY = math.floor(((cfg.padY ~= nil) and cfg.padY or 12) * uiScale)
  local w = math.floor(icon:getWidth() * pixelScale + 0.5)
  local h = math.floor(icon:getHeight() * pixelScale + 0.5)
  local x = math.floor(area.x + area.w - w - padX + 0.5)
  local y
  if (cfg.anchor or 'bottom-right') == 'bottom-right' then
    y = math.floor(area.y + area.h - h - padY + 0.5)
  else
    y = math.floor(area.y + math.max(0, math.floor(area.h * 0.12)) + 0.5)
  end
  return { icon = icon, x = x, y = y, w = w, h = h, scale = pixelScale }
end

function Tutorial.hitTestBattleReady(ui, gameLayout, x, y)
  if not Tutorial.isBattleReadyStep() then return false end
  local info = getReadyIconInfo(ui, gameLayout)
  if not info then return false end
  local pad = 5
  return x >= info.x - pad and x <= info.x + info.w + pad
      and y >= info.y - pad and y <= info.y + info.h + pad
end

function Tutorial.onBattleStarted(ui)
  if not Tutorial.isBattleReadyStep() then return false end
  state.step = STEP_BATTLE_FREE
  state.stepT = 0
  state.stepElapsed = 0
  local slot = rawget(_G, 'slot')
  if slot then
    slot._tutorialSpin = false
    slot.stopTimes = nil
    if slot._coreSpinMods then slot._coreSpinMods.forceCells = nil end
  end
  if ui then
    ui._tutorialBlockNonSlot = false
    ui._tutorialAllowReadyIcon = false
    ui._tutorialAllowUnitInteraction = false
    ui._tutorialCursorX = nil
    ui._tutorialCursorY = nil
  end
  return true
end

local function drawReadyIconFocus(ui, gameLayout)
  local info = getReadyIconInfo(ui, gameLayout)
  if not info then return end
  local cfg = (ui and ui.tutorial and ui.tutorial.readyFocus) or {}
  local padX = tonumber(cfg.padX) or 6
  local padY = tonumber(cfg.padY) or 6
  love.graphics.setColor(1, 1, 1, 1)
  love.graphics.rectangle('fill', math.floor(info.x - padX + 0.5), math.floor(info.y - padY + 0.5),
    math.floor(info.w + padX * 2 + 0.5), math.floor(info.h + padY * 2 + 0.5))
end

local function drawMiddleNudgeFocus(ui, gameLayout)
  local btn = gameLayout and gameLayout.nudgeBtns and gameLayout.nudgeBtns[2]
  if not btn then return end
  local pad = 5
  love.graphics.setColor(1, 1, 1, 1)
  love.graphics.rectangle('fill', btn.x - pad, btn.y - pad, btn.w + pad * 2, btn.h + pad * 2)
end

local function drawFiremanFocus(ui)
  local rect = ui and ui._tutorialFiremanRect
  if not rect then return end
  local cfg = (ui and ui.tutorial and ui.tutorial.firemanFocus) or {}
  local pad = tonumber(cfg.pad) or 6
  local offsetY = tonumber(cfg.offsetY) or 0
  love.graphics.setColor(1, 1, 1, 1)
  love.graphics.rectangle('fill', rect.x - pad, rect.y - pad + offsetY, rect.w + pad * 2, rect.h + pad * 2)
end

local function getMaxUnitFocusRect(ui)
  local cfg = ui and ui.maxUnit or {}
  local anchorX = tonumber(cfg.x) or 369
  local y = tonumber(cfg.y) or 9
  local w = tonumber(cfg.tutorialFocusW) or tonumber(cfg.focusW) or 44
  local h = tonumber(cfg.tutorialFocusH) or tonumber(cfg.focusH) or 22
  local x = tonumber(cfg.tutorialFocusX)
  if not x then
    local align = cfg.align or 'right'
    if align == 'right' then
      x = anchorX - w - 4
    elseif align == 'center' then
      x = anchorX - w * 0.5
    else
      x = anchorX - 4
    end
  end
  local offsetX = tonumber(cfg.tutorialFocusOffsetX) or 8
  local offsetY = tonumber(cfg.tutorialFocusOffsetY) or -5
  return {
    x = math.floor(x + offsetX + 0.5),
    y = math.floor(y + offsetY + 0.5),
    w = math.floor(w + 0.5),
    h = math.floor(h + 0.5),
  }
end

local function drawMaxUnitFocus(ui)
  local r = getMaxUnitFocusRect(ui)
  love.graphics.setColor(1, 1, 1, 1)
  love.graphics.rectangle('fill', r.x, r.y, r.w, r.h)
end

local function getShopFocusRect(ui, gameLayout)
  local right = gameLayout and gameLayout.right
  local cfg = ui and ui.battlefieldSections and ui.battlefieldSections.shop
  if not (right and cfg) then return nil end
  local scale = tonumber(cfg.scale) or 1
  local shopMode = ui and ui._shopMode
  local actualX = shopMode and 376 or (tonumber(cfg.x) or 382)
  local x = right.x + actualX
  if cfg.anchor == 'right' then x = right.x + right.w + (tonumber(cfg.x) or 0) end
  local y = right.y + (tonumber(cfg.y) or 0)
  local w = tonumber(cfg.focusW) or (40 * scale)
  local h = tonumber(cfg.focusH) or (32 * scale)
  return { x = x, y = y, w = w, h = h }
end

local function drawShopFocus(ui, gameLayout)
  local r = getShopFocusRect(ui, gameLayout)
  state.shopFocusRect = r
  if not r then return end
  love.graphics.setColor(1, 1, 1, 1)
  love.graphics.rectangle('fill', math.floor(r.x - 6 + 0.5), math.floor(r.y - 6 + 0.5),
    math.floor(r.w + 12 + 0.5), math.floor(r.h + 12 + 0.5))
end

local function getJungsuFocusRect(ui)
  local cfg = (ui and ui.jungsuDisplay) or {}
  local x = tonumber(cfg.x) or 400
  local y = tonumber(cfg.y) or 10
  return { x = x - 22, y = y - 6, w = 44, h = 23 }
end

local function getShopOfferFocusRect(ui)
  local rects = ui and ui._tutorialShopOfferRects
  return rects and rects[state.shopTargetIndex or 1] or nil
end

local function getPurchasedItemFocusRect(ui)
  return ui and ui._tutorialPurchasedItemRect or nil
end

local function getBattlefieldSectionFocusRect(ui, gameLayout)
  local right = gameLayout and gameLayout.right
  local cfg = ui and ui.battlefieldSections and ui.battlefieldSections.battlefield
  if not (right and cfg) then return nil end
  local scale = tonumber(cfg.scale) or 1
  return {
    x = right.x + ((ui and ui._shopMode) and 382 or (tonumber(cfg.x) or 376)),
    y = right.y + (tonumber(cfg.y) or 230),
    w = (tonumber(cfg.focusW) or 40) * scale,
    h = (tonumber(cfg.focusH) or 32) * scale,
  }
end

local function drawRectFocus(r, pad)
  if not r then return end
  pad = tonumber(pad) or 6
  love.graphics.setColor(1, 1, 1, 1)
  love.graphics.rectangle('fill', math.floor(r.x - pad + 0.5), math.floor(r.y - pad + 0.5),
    math.floor(r.w + pad * 2 + 0.5), math.floor(r.h + pad * 2 + 0.5))
end

function Tutorial.hitTestBattlefieldReturn(ui, gameLayout, x, y)
  if not Tutorial.isShopReturnStep() then return false end
  local r = getBattlefieldSectionFocusRect(ui, gameLayout)
  local pad = 7
  return r and x >= r.x - pad and x <= r.x + r.w + pad
      and y >= r.y - pad and y <= r.y + r.h + pad or false
end

function Tutorial.hitTestShopIntro(ui, gameLayout, x, y)
  if not Tutorial.isShopIntroStep() then return false end
  local r = getShopFocusRect(ui, gameLayout)
  if not r then return false end
  local pad = 8
  return x >= r.x - pad and x <= r.x + r.w + pad
      and y >= r.y - pad and y <= r.y + r.h + pad
end

local function drawClassCardFocus(ui, gameLayout, mode)
  local bf = rawget(_G, 'battlefield')
  local cs = bf and bf.classSelect
  local right = gameLayout and gameLayout.right
  local rects = cs and cs._tutorialCardRects
  if not rects then
    if right then
      local n = 2
      local cardW = math.floor(math.min(180, right.w * 0.28))
      local cardH = math.floor(math.min(320, right.h * 0.80))
      local gap = math.floor(cardW * ((ui and ui.classCard and ui.classCard.gapMul) or 0.20))
      local totalW = cardW * n + gap
      local startX = right.x + math.floor((right.w - totalW) / 2)
      local y = right.y + math.floor((right.h - cardH) / 2)
      rects = {
        { x = startX, y = y, w = cardW, h = cardH },
        { x = startX + cardW + gap, y = y, w = cardW, h = cardH },
      }
    end
  end
  if not rects then return end
  love.graphics.setColor(1, 1, 1, 1)
  for i = 1, 2 do
    local r = (mode == 'skill') and cs and cs._tutorialSkillRects and cs._tutorialSkillRects[i] or rects[i]
    if r then
      local pad = (mode == 'skill') and 5 or 8
      love.graphics.rectangle('fill', math.floor(r.x - pad + 0.5), math.floor(r.y - pad + 0.5),
      math.floor(r.w + pad * 2 + 0.5), math.floor(r.h + pad * 2 + 0.5))
    end
  end
end

local function getCoreCounterFocusRect(ui)
  local cfg = (ui and ui.tutorial and ui.tutorial.coreCounterFocus) or {}
  local scrollCfg = (ui and ui.scrollIntroAnim) or {}
  local anim = rawget(_G, 'scrollIntroAnim')
  local scale = tonumber(scrollCfg.scale) or 2
  local frameW = 21 * scale
  local frameH = 20 * scale
  local x = tonumber(cfg.x)
  local y = tonumber(cfg.y)
  if not x then x = (tonumber(scrollCfg.x) or 167) end
  if not y then y = (tonumber(scrollCfg.y) or -16) + ((anim and tonumber(anim.slideY)) or 0) end
  local w = tonumber(cfg.w) or frameW
  local h = tonumber(cfg.h) or frameH
  return { x = math.floor(x + 0.5), y = math.floor(y + 0.5), w = math.floor(w + 0.5), h = math.floor(h + 0.5) }
end

local function drawCoreCounterFocus(ui)
  local rect = getCoreCounterFocusRect(ui)
  local cfg = (ui and ui.tutorial and ui.tutorial.coreCounterFocus) or {}
  local pad = tonumber(cfg.pad) or 3
  love.graphics.setColor(1, 1, 1, 1)
  love.graphics.rectangle('fill', rect.x - pad, rect.y - pad, rect.w + pad * 2, rect.h + pad * 2)
end

local function drawTutorialTooltip(ui, font, lines, panelX, panelY, cfg, alpha)
  local lineGap = tonumber(cfg.lineGap) or 16
  local padX = tonumber(cfg.padX) or 12
  local padY = tonumber(cfg.padY) or 12
  local iconScale = tonumber(cfg.iconScale) or 1
  local iconOffsetY = tonumber(cfg.iconOffsetY) or 0
  local numberColor = cfg.numberColor or (ui and ui.tutorial and ui.tutorial.numberColor)
  local fontH = (font and font.getHeight and font:getHeight()) or 12
  local maxTextW = 0
  for _, line in ipairs(lines) do
    maxTextW = math.max(maxTextW, measureRichLine(font, line, iconScale))
  end
  local textBlockH = fontH + lineGap * (#lines - 1)
  local panelW = math.max(tonumber(cfg.minW) or 0, math.floor(maxTextW + padX * 2 + 0.5))
  local panelH = math.max(tonumber(cfg.minH) or 0, math.floor(textBlockH + padY * 2 + 0.5))
  if tonumber(cfg.w) and cfg.autoSize == false then panelW = tonumber(cfg.w) end
  if tonumber(cfg.h) and cfg.autoSize == false then panelH = tonumber(cfg.h) end
  drawPixelPanel(ui, panelX, panelY, panelW, panelH, alpha)
  local textX = panelX + padX + (tonumber(cfg.textOffsetX) or 0)
  local textY = panelY + math.floor((panelH - textBlockH) * 0.5 + 0.5) + (tonumber(cfg.textOffsetY) or 0)
  local col = { 236 / 255, 229 / 255, 218 / 255, alpha }
  for i, line in ipairs(lines) do
    drawRichLine(font, line, textX, textY + lineGap * (i - 1), col, alpha, iconScale, iconOffsetY, numberColor)
  end
  return panelW, panelH
end

local function measureTutorialTooltip(font, lines, cfg)
  local lineGap = tonumber(cfg.lineGap) or 16
  local padX = tonumber(cfg.padX) or 12
  local padY = tonumber(cfg.padY) or 12
  local iconScale = tonumber(cfg.iconScale) or 1
  local fontH = (font and font.getHeight and font:getHeight()) or 12
  local maxTextW = 0
  for _, line in ipairs(lines) do
    maxTextW = math.max(maxTextW, measureRichLine(font, line, iconScale))
  end
  local textBlockH = fontH + lineGap * (#lines - 1)
  local panelW = math.max(tonumber(cfg.minW) or 0, math.floor(maxTextW + padX * 2 + 0.5))
  local panelH = math.max(tonumber(cfg.minH) or 0, math.floor(textBlockH + padY * 2 + 0.5))
  if tonumber(cfg.w) and cfg.autoSize == false then panelW = tonumber(cfg.w) end
  if tonumber(cfg.h) and cfg.autoSize == false then panelH = tonumber(cfg.h) end
  return panelW, panelH
end

local function drawSlotTutorialStep(ui, gameLayout)
  ensureFonts()
  local font = (ui and ui.restartConfirm and ui.restartConfirm.font)
    or (ui and ui.coreMessage and ui.coreMessage.font)
    or (ui and ui.font)
    or bodyFont
    or love.graphics.getFont()
  if font and font.setFilter then font:setFilter('nearest', 'nearest') end

  local W = (ui and ui.virtual and ui.virtual.W) or 640
  local H = (ui and ui.virtual and ui.virtual.H) or 360
  local t = easeOutCubic(state.stepT or 0)
  local alpha = t
  local focus = getSlotFocusRect(ui, gameLayout)

  if state.step == STEP_ARCHER_WIN or state.step == STEP_WARRIOR_WIN or state.step == STEP_UNIT_HOVER
      or state.step == STEP_POST_CORE_ARCHER_WIN or state.step == STEP_PROMOTED_ARCHER then
    -- Keep one clean surrounding area fully bright; no gradient bands.
    love.graphics.stencil(function() drawTutorialUnitFocus(ui) end, 'replace', 1)
    love.graphics.setStencilTest('equal', 0)
    love.graphics.setColor(0, 0, 0, 0.65 * alpha)
    love.graphics.rectangle('fill', 0, 0, W, H)
    love.graphics.setStencilTest()
  elseif state.step == STEP_BATTLE_READY then
    love.graphics.stencil(function() drawReadyIconFocus(ui, gameLayout) end, 'replace', 1)
    love.graphics.setStencilTest('equal', 0)
    love.graphics.setColor(0, 0, 0, 0.65 * alpha)
    love.graphics.rectangle('fill', 0, 0, W, H)
    love.graphics.setStencilTest()
  elseif state.step == STEP_POSITION or state.step == STEP_ABSORB_DRAG or state.step == STEP_FREE_ABSORB
      or state.step == STEP_IMPRINT_INSPECT or state.step == STEP_FINAL_READY then
    -- Fade only the battlefield area back in while the surrounding UI stays dim.
    love.graphics.stencil(function()
      local right = gameLayout and gameLayout.right
      if right then love.graphics.rectangle('fill', right.x, right.y, right.w, right.h) end
      if state.step == STEP_FREE_ABSORB then drawInfoOverlayFocus(ui) end
      if state.step == STEP_FINAL_READY then drawReadyIconFocus(ui, gameLayout) end
    end, 'replace', 1)
    love.graphics.setStencilTest('equal', 0)
    love.graphics.setColor(0, 0, 0, 0.65)
    love.graphics.rectangle('fill', 0, 0, W, H)
    love.graphics.setStencilTest('equal', 1)
    love.graphics.setColor(0, 0, 0, 0.65 * (1 - t))
    love.graphics.rectangle('fill', 0, 0, W, H)
    love.graphics.setStencilTest()
  elseif state.step == STEP_NUDGE_ACTION then
    love.graphics.stencil(function() drawMiddleNudgeFocus(ui, gameLayout) end, 'replace', 1)
    love.graphics.setStencilTest('equal', 0)
    love.graphics.setColor(0, 0, 0, 0.65 * alpha)
    love.graphics.rectangle('fill', 0, 0, W, H)
    love.graphics.setStencilTest()
  elseif state.step == STEP_ABSORB_BUTTON or state.step == STEP_FREE_ABSORB_BUTTON then
    love.graphics.stencil(function() drawFiremanFocus(ui) end, 'replace', 1)
    love.graphics.setStencilTest('equal', 0)
    love.graphics.setColor(0, 0, 0, 0.65 * alpha)
    love.graphics.rectangle('fill', 0, 0, W, H)
    love.graphics.setStencilTest()
  elseif state.step == STEP_CORE_COUNTER then
    love.graphics.stencil(function() drawCoreCounterFocus(ui) end, 'replace', 1)
    love.graphics.setStencilTest('equal', 0)
    love.graphics.setColor(0, 0, 0, 0.65 * alpha)
    love.graphics.rectangle('fill', 0, 0, W, H)
    love.graphics.setStencilTest()
  elseif state.step == STEP_CORE_SELECT then
    -- Core selection modal already supplies its own background treatment.
  elseif state.step == STEP_CLASS_PROMOTION or state.step == STEP_CLASS_SKILL_HOVER
      or state.step == STEP_CLASS_CHOOSE then
    -- Keep the class-promotion screen at its normal brightness. Its own modal
    -- already applies the intended soft grey-out to the battlefield behind it.
  elseif state.step == STEP_MAX_UNIT_NOTICE then
    love.graphics.stencil(function() drawMaxUnitFocus(ui) end, 'replace', 1)
    love.graphics.setStencilTest('equal', 0)
    love.graphics.setColor(0, 0, 0, 0.65 * alpha)
    love.graphics.rectangle('fill', 0, 0, W, H)
    love.graphics.setStencilTest()
  elseif state.step == STEP_SHOP_INTRO then
    love.graphics.stencil(function() drawShopFocus(ui, gameLayout) end, 'replace', 1)
    love.graphics.setStencilTest('equal', 0)
    love.graphics.setColor(0, 0, 0, 0.65 * alpha)
    love.graphics.rectangle('fill', 0, 0, W, H)
    love.graphics.setStencilTest()
  elseif state.step == STEP_SHOP_CURRENCY then
    love.graphics.stencil(function() drawRectFocus(getJungsuFocusRect(ui), 5) end, 'replace', 1)
    love.graphics.setStencilTest('equal', 0)
    love.graphics.setColor(0, 0, 0, 0.65 * alpha)
    love.graphics.rectangle('fill', 0, 0, W, H)
    love.graphics.setStencilTest()
  elseif state.step == STEP_SHOP_BUY then
    love.graphics.stencil(function() drawRectFocus(getShopOfferFocusRect(ui), 6) end, 'replace', 1)
    love.graphics.setStencilTest('equal', 0)
    love.graphics.setColor(0, 0, 0, 0.65 * alpha)
    love.graphics.rectangle('fill', 0, 0, W, H)
    love.graphics.setStencilTest()
  elseif state.step == STEP_SHOP_ITEM_BOUGHT then
    love.graphics.stencil(function() drawRectFocus(getPurchasedItemFocusRect(ui), 6) end, 'replace', 1)
    love.graphics.setStencilTest('equal', 0)
    love.graphics.setColor(0, 0, 0, 0.65 * alpha)
    love.graphics.rectangle('fill', 0, 0, W, H)
    love.graphics.setStencilTest()
  elseif state.step == STEP_SHOP_RETURN then
    love.graphics.stencil(function() drawRectFocus(getBattlefieldSectionFocusRect(ui, gameLayout), 6) end, 'replace', 1)
    love.graphics.setStencilTest('equal', 0)
    love.graphics.setColor(0, 0, 0, 0.65 * alpha)
    love.graphics.rectangle('fill', 0, 0, W, H)
    love.graphics.setStencilTest()
  elseif state.step == STEP_WAVE_TYPES or state.step == STEP_TUTORIAL_COMPLETE then
    love.graphics.stencil(function()
      local right = gameLayout and gameLayout.right
      if right then love.graphics.rectangle('fill', right.x, right.y, right.w, right.h) end
    end, 'replace', 1)
    love.graphics.setStencilTest('equal', 0)
    love.graphics.setColor(0, 0, 0, 0.65 * alpha)
    love.graphics.rectangle('fill', 0, 0, W, H)
    love.graphics.setStencilTest()
  elseif state.step == STEP_ABSORB_MODAL then
    -- The absorb confirmation modal supplies its own dim and focus treatment.
  else
    love.graphics.stencil(function()
      if state.step == STEP_SLOT or state.step == STEP_GOLD or state.step == STEP_SECOND_SPIN
          or state.step == STEP_SECOND_SPINNING or state.step == STEP_REWARD_SPIN
          or state.step == STEP_REWARD_SPINNING or state.step == STEP_MORE_SPIN
          or state.step == STEP_MORE_SPINNING or state.step == STEP_NUDGE_MISS or state.step == STEP_NUDGE_WIN
          or state.step == STEP_CORE_SPIN or state.step == STEP_CORE_SPINNING
          or state.step == STEP_POST_CORE_SLOT or state.step == STEP_POST_CORE_SPINNING
          or state.step == STEP_POST_CORE_SECOND_SPIN or state.step == STEP_POST_CORE_SECOND_SPINNING
          or state.step == STEP_SLOT_BROKEN then
        drawSlotMachineStencil(ui, gameLayout)
      end
      if state.step == STEP_GOLD or state.step == STEP_WAVE_REWARD then
        drawGoldFocusStencil(ui)
      end
    end, 'replace', 1)
    love.graphics.setStencilTest('equal', 0)
    love.graphics.setColor(0, 0, 0, 0.65 * alpha)
    love.graphics.rectangle('fill', 0, 0, W, H)
    love.graphics.setStencilTest()
  end

  if state.step == STEP_ABSORB_MODAL then return end

  local cfg = (ui and ui.tutorial and ui.tutorial.slotTip) or {}
  local unitNameColor = (ui and ui.tutorial and ui.tutorial.unitNameColor)
      or { 1.00, 0.82, 0.36 }
  local absorbColor = (ui and ui.tutorial and ui.tutorial.absorbColor)
      or { 0.78, 0.63, 0.90 }
  if state.step == STEP_CORE_SELECT then
    local sel = ui and ui._coreSelect
    local ready = sel and sel.left and sel.left.done and sel.mid and sel.mid.done and sel.right and sel.right.done
    if not ready then return end
    if state.coreSelectTipReady ~= true then
      state.coreSelectTipReady = true
      state.stepT = 0
      state.stepElapsed = 0
    end
  end
  local lines
  if state.step == STEP_GOLD then
    lines = {
      {
        { text = tutorialText('slot_cost_prefix') },
        { icon = 'gold' },
        { text = tutorialText('slot_cost_suffix') },
      },
    }
  elseif state.step == STEP_ARCHER_WIN then
    lines = {
      {
        { text = tutorialText('good_prefix') },
        { text = tutorialText('unit_archer'), color = unitNameColor },
        { text = tutorialText('archer_summoned_suffix') },
      },
    }
  elseif state.step == STEP_SECOND_SPIN or state.step == STEP_SECOND_SPINNING then
    lines = {
      tutorialText('second_spin'),
    }
  elseif state.step == STEP_WARRIOR_WIN then
    lines = {
      {
        { text = tutorialText('this_time_prefix') },
        { text = tutorialText('unit_warrior'), color = unitNameColor },
        { text = tutorialText('warrior_summoned_suffix') },
      },
    }
  elseif state.step == STEP_UNIT_HOVER then
    lines = {
      tutorialText('unit_hover_1'),
      tutorialText('unit_hover_2'),
    }
  elseif state.step == STEP_POSITION then
    lines = {
      tutorialText('position_1'),
      {
        { text = tutorialText('mouse_prefix') },
        { icon = 'mouseLeft' },
        { text = tutorialText('position_drag_suffix') },
      },
      {
        { text = tutorialText('unit_warrior'), color = unitNameColor },
        { text = tutorialText('warrior_front_suffix') },
        { text = ' ' },
        { text = tutorialText('unit_archer'), color = unitNameColor },
        { text = tutorialText('archer_back_suffix') },
      },
    }
  elseif state.step == STEP_WAVE_REWARD then
    lines = {
      {
        { text = tutorialText('wave_reward_prefix') },
        { icon = 'gold' },
        { text = tutorialText('wave_reward_suffix') },
      },
    }
  elseif state.step == STEP_REWARD_SPIN or state.step == STEP_REWARD_SPINNING then
    lines = {
      {
        { text = tutorialText('reward_spin_prefix') },
        { icon = 'gold' },
        { text = tutorialText('reward_spin_suffix') },
      },
    }
  elseif state.step == STEP_MORE_SPIN or state.step == STEP_MORE_SPINNING then
    if state.step == STEP_MORE_SPINNING and state.nudgePressed then
      lines = {
        tutorialText('nudge_win_1'),
        tutorialText('nudge_win_2'),
      }
    else
      lines = {
        tutorialText('more_spin_1'),
        tutorialText('more_spin_2'),
      }
    end
  elseif state.step == STEP_NUDGE_MISS then
    lines = {
      tutorialText('nudge_miss_1'),
      tutorialText('nudge_miss_2'),
    }
  elseif state.step == STEP_NUDGE_ACTION then
    if state.nudgePressed then
      lines = {
        tutorialText('nudge_win_1'),
        tutorialText('nudge_win_2'),
      }
    else
      lines = { tutorialText('nudge_action') }
    end
  elseif state.step == STEP_NUDGE_WIN then
    lines = {
      tutorialText('nudge_win_1'),
      tutorialText('nudge_win_2'),
    }
  elseif state.step == STEP_ABSORB_BUTTON then
    lines = {
      {
        { text = tutorialText('absorb_intro_prefix') },
        { text = tutorialText('absorb_word'), color = absorbColor },
        { text = tutorialText('absorb_intro_suffix') },
      },
      {
        { text = tutorialText('absorb_word'), color = absorbColor },
        { text = tutorialText('absorb_button_suffix') },
      },
    }
  elseif state.step == STEP_ABSORB_DRAG then
    lines = {
      {
        { text = tutorialText('unit_spearman'), color = unitNameColor },
        { text = tutorialText('object_particle') },
        { text = tutorialText('unit_archer'), color = unitNameColor },
        { text = tutorialText('absorb_drag_middle') },
        { text = tutorialText('absorb_word'), color = absorbColor },
        { text = tutorialText('try_suffix') },
      },
    }
  elseif state.step == STEP_IMPRINT_INSPECT then
    lines = {
      {
        { text = tutorialText('unit_archer'), color = unitNameColor },
        { text = tutorialText('subject_particle_space') },
        { text = tutorialText('absorb_word'), color = absorbColor },
        { text = tutorialText('imprint_inspect_1_suffix') },
      },
      {
        { text = tutorialText('mouse_prefix') },
        { icon = 'mouseRight' },
        { text = tutorialText('with_particle') },
        { text = tutorialText('unit_archer'), color = unitNameColor },
        { text = tutorialText('imprint_inspect_2_suffix') },
      },
    }
  elseif state.step == STEP_FINAL_READY then
    lines = { tutorialText('final_ready') }
  elseif state.step == STEP_CORE_COUNTER then
    lines = {
      tutorialText('core_counter_1'),
      tutorialText('core_counter_2'),
    }
  elseif state.step == STEP_CORE_SPIN or state.step == STEP_CORE_SPINNING then
    lines = {
      tutorialText('core_spin'),
    }
  elseif state.step == STEP_CORE_SELECT then
    lines = {
      tutorialText('core_select_1'),
      tutorialText('core_select_2'),
    }
  elseif state.step == STEP_POST_CORE_SLOT or state.step == STEP_POST_CORE_SPINNING then
    lines = { tutorialText('post_core_spin') }
  elseif state.step == STEP_POST_CORE_ARCHER_WIN then
    lines = {
      {
        { text = tutorialText('unit_archer'), color = unitNameColor },
        { text = tutorialText('archer_summoned_suffix') },
      },
    }
  elseif state.step == STEP_POST_CORE_SECOND_SPIN or state.step == STEP_POST_CORE_SECOND_SPINNING then
    lines = { tutorialText('one_more_spin') }
  elseif state.step == STEP_SLOT_BROKEN then
    lines = { tutorialText('slot_broken') }
  elseif state.step == STEP_MAX_UNIT_NOTICE then
    lines = { tutorialText('max_unit_notice') }
  elseif state.step == STEP_FREE_ABSORB_BUTTON then
    lines = {
      {
        { text = tutorialText('absorb_word'), color = absorbColor },
        { text = tutorialText('free_absorb_button_suffix') },
      },
    }
  elseif state.step == STEP_FREE_ABSORB then
    lines = {
      {
        { text = tutorialText('freely_prefix') },
        { text = tutorialText('absorb_word'), color = absorbColor },
        { text = tutorialText('through_particle') },
        { text = tutorialText('unit_archer'), color = unitNameColor },
        { text = tutorialText('free_absorb_suffix') },
      },
    }
  elseif state.step == STEP_CLASS_PROMOTION then
    lines = {
      {
        { text = tutorialText('class_promotion_prefix') },
        { text = tutorialText('unit_archer'), color = unitNameColor },
        { text = tutorialText('class_promotion_middle') },
      },
      tutorialText('class_promotion_2'),
    }
  elseif state.step == STEP_CLASS_SKILL_HOVER then
    lines = {
      tutorialText('class_skill_1'),
      tutorialText('class_skill_2'),
    }
  elseif state.step == STEP_CLASS_CHOOSE then
    lines = { tutorialText('class_choose') }
  elseif state.step == STEP_PROMOTED_ARCHER then
    lines = {
      {
        { text = tutorialText('unit_archer'), color = unitNameColor },
        { text = tutorialText('promoted_archer_suffix') },
      },
      {
        { text = tutorialText('new_class_prefix') },
        { text = tostring(state.promotedName or tutorialText('new_unit_fallback')), color = unitNameColor },
        { text = '"' },
      },
    }
  elseif state.step == STEP_SHOP_INTRO then
    lines = { tutorialText('shop_intro') }
  elseif state.step == STEP_SHOP_CURRENCY then
    lines = {
      tutorialText('shop_currency_1'),
      tutorialText('shop_currency_2'),
    }
  elseif state.step == STEP_SHOP_BUY then
    lines = {
      {
        { text = tutorialText('shop_buy_prefix') },
        { text = tutorialText('item_sturdy_fist'), color = unitNameColor },
        { text = tutorialText('shop_buy_suffix') },
      },
    }
  elseif state.step == STEP_SHOP_ITEM_BOUGHT then
    lines = { tutorialText('shop_item_bought') }
  elseif state.step == STEP_SHOP_RETURN then
    lines = { tutorialText('shop_return') }
  elseif state.step == STEP_WAVE_TYPES then
    lines = {
      {
        { text = tutorialText('wave_types_prefix') },
        { icon = 'judgement' },
        { text = tutorialText('judgement_wave_suffix') },
      },
      {
        { icon = 'boss' },
        { text = tutorialText('boss_wave_suffix') },
      },
      tutorialText('wave_types_3'),
      tutorialText('wave_types_4'),
    }
  elseif state.step == STEP_TUTORIAL_COMPLETE then
    lines = {
      tutorialText('complete_1'),
      tutorialText('complete_2'),
    }
  elseif state.step == STEP_BATTLE_READY then
    lines = {
      tutorialText('battle_ready_1'),
      tutorialText('battle_ready_2'),
    }
  else
    lines = {
      tutorialText('slot_intro_1'),
      tutorialText('slot_intro_2'),
      tutorialText('slot_intro_3'),
    }
  end
  -- Keep the explanation window anchored to the nominal layout. The focus
  -- stencil follows the slot machine motion, but the text panel must not shake
  -- or slide together with the machine.
  local sp = gameLayout and gameLayout.slotPanel
  local focusCfg = (ui and ui.tutorial and ui.tutorial.slotFocus) or {}
  local stableFocusX = sp and (sp.x + (tonumber(focusCfg.offsetX) or -20)) or focus.x
  local stableFocusY = sp and (sp.y + (tonumber(focusCfg.offsetY) or -24)) or focus.y
  local stableFocusW = sp and (sp.w + (tonumber(focusCfg.extraW) or 64)) or focus.w
  local panelX = stableFocusX + stableFocusW + (tonumber(cfg.gapX) or 14)
  local panelY = stableFocusY + (tonumber(cfg.offsetY) or 24)
  if state.step == STEP_ARCHER_WIN or state.step == STEP_WARRIOR_WIN or state.step == STEP_UNIT_HOVER
      or state.step == STEP_POST_CORE_ARCHER_WIN or state.step == STEP_PROMOTED_ARCHER then
    local wcfg = (ui and ui.tutorial and ui.tutorial.winTip) or {}
    local right = (gameLayout and gameLayout.right) or (state.winLayout and state.winLayout.right)
    if right then
      panelX = right.x + (tonumber(wcfg.offsetX) or 56)
      panelY = right.y + (tonumber(wcfg.offsetY) or 58)
    end
  elseif state.step == STEP_POSITION then
    local pcfg = (ui and ui.tutorial and ui.tutorial.positionTip) or {}
    local right = gameLayout and gameLayout.right
    if right then
      panelX = right.x + right.w * 0.5
      panelY = right.y + (tonumber(pcfg.topY) or 12)
    end
  elseif state.step == STEP_NUDGE_ACTION then
    local btn = gameLayout and gameLayout.nudgeBtns and gameLayout.nudgeBtns[2]
    if btn then
      panelX = btn.x + btn.w + 8
      panelY = btn.y
    end
  elseif state.step == STEP_ABSORB_BUTTON or state.step == STEP_FREE_ABSORB_BUTTON then
    local rect = ui and ui._tutorialFiremanRect
    if rect then
      panelX = rect.x + rect.w + 8
      panelY = rect.y
    end
  elseif state.step == STEP_BATTLE_READY then
    local readyCfg = (ui and ui.tutorial and ui.tutorial.readyTip) or {}
    local ready = getReadyIconInfo(ui, gameLayout)
    if ready then
      panelX = ready.x + ready.w * 0.5
      panelY = ready.y - (tonumber(readyCfg.gapY) or 8)
    end
  end
  local riseY = math.floor((1 - t) * 8 + 0.5)
  panelY = panelY + riseY

  local measureCfg = {}
  for k, v in pairs(cfg) do measureCfg[k] = v end
  if state.step == STEP_ARCHER_WIN or state.step == STEP_WARRIOR_WIN or state.step == STEP_UNIT_HOVER
      or state.step == STEP_POST_CORE_ARCHER_WIN or state.step == STEP_PROMOTED_ARCHER then
    local wcfg = (ui and ui.tutorial and ui.tutorial.winTip) or {}
    for k, v in pairs(wcfg) do measureCfg[k] = v end
  elseif state.step == STEP_POSITION or state.step == STEP_ABSORB_DRAG or state.step == STEP_FREE_ABSORB
      or state.step == STEP_IMPRINT_INSPECT or state.step == STEP_FINAL_READY then
    local pcfg = (ui and ui.tutorial and ui.tutorial.positionTip) or {}
    for k, v in pairs(pcfg) do measureCfg[k] = v end
  elseif state.step == STEP_BATTLE_READY then
    local readyCfg = (ui and ui.tutorial and ui.tutorial.readyTip) or {}
    for k, v in pairs(readyCfg) do measureCfg[k] = v end
  end
  local actualW, actualH = measureTutorialTooltip(font, lines, measureCfg)
  if state.step == STEP_GOLD or state.step == STEP_WAVE_REWARD then
    local goldCfg = (ui and ui.tutorial and ui.tutorial.goldFocus) or {}
    local goldTipCfg = (ui and ui.tutorial and ui.tutorial.goldTip) or {}
    local displayCfg = (ui and ui.goldDisplay) or {}
    local goldW = tonumber(goldCfg.w) or 70
    local goldH = tonumber(goldCfg.h) or 22
    local goldX = tonumber(goldCfg.x)
    local goldY = tonumber(goldCfg.y)
    if not goldX then
      local displayX = tonumber(displayCfg.x) or 288
      goldX = ((displayCfg.align or 'right') == 'right') and (displayX - goldW) or displayX
    end
    if not goldY then goldY = (tonumber(displayCfg.y) or 10) - 6 end
    panelX = goldX + goldW * 0.5 - actualW * 0.5 + (tonumber(goldTipCfg.offsetX) or 0)
    panelY = goldY + goldH + (tonumber(goldTipCfg.gapY) or 4)
      + (tonumber(goldTipCfg.offsetY) or 0) + riseY
  elseif state.step == STEP_CORE_COUNTER then
    local rect = getCoreCounterFocusRect(ui)
    local ccfg = (ui and ui.tutorial and ui.tutorial.coreCounterTip) or {}
    panelX = rect.x + rect.w * 0.5 - actualW * 0.5 + (tonumber(ccfg.offsetX) or 0)
    panelY = rect.y + rect.h + (tonumber(ccfg.gapY) or 8) + (tonumber(ccfg.offsetY) or 0) + riseY
  elseif state.step == STEP_CORE_SELECT then
    local csel = (ui and ui.tutorial and ui.tutorial.coreSelectTip) or {}
    panelX = W * 0.5 - actualW * 0.5 + (tonumber(csel.offsetX) or 0)
    panelY = (tonumber(csel.y) or 26) + (tonumber(csel.offsetY) or 0) + riseY
  elseif state.step == STEP_MAX_UNIT_NOTICE then
    local r = getMaxUnitFocusRect(ui)
    panelX = r.x + r.w * 0.5 - actualW * 0.5
    panelY = r.y + r.h + 8 + riseY
  elseif state.step == STEP_CLASS_PROMOTION or state.step == STEP_CLASS_SKILL_HOVER or state.step == STEP_CLASS_CHOOSE then
    local right = gameLayout and gameLayout.right
    if right then
      panelX = right.x + right.w * 0.5 - actualW * 0.5
      panelY = right.y + right.h - actualH - 16 + riseY
    end
  elseif state.step == STEP_SHOP_INTRO then
    local shopRect = state.shopFocusRect
    if shopRect then
      local shopTipCfg = (ui and ui.tutorial and ui.tutorial.shopTip) or {}
      local side = shopTipCfg.side or 'below'
      if side == 'below' then
        panelX = shopRect.x + shopRect.w * 0.5 - actualW * 0.5
        panelY = shopRect.y + shopRect.h + (tonumber(shopTipCfg.gapY) or 8)
          + (tonumber(shopTipCfg.offsetY) or 0) + riseY
      elseif side == 'right' then
        panelX = shopRect.x + shopRect.w + (tonumber(shopTipCfg.gapX) or 8)
        panelY = shopRect.y + shopRect.h * 0.5 - actualH * 0.5
          + (tonumber(shopTipCfg.offsetY) or 0) + riseY
      else
        panelX = shopRect.x - actualW - (tonumber(shopTipCfg.gapX) or 8)
        panelY = shopRect.y + shopRect.h * 0.5 - actualH * 0.5
          + (tonumber(shopTipCfg.offsetY) or 0) + riseY
      end
    end
  elseif state.step == STEP_SHOP_CURRENCY then
    local r = getJungsuFocusRect(ui)
    panelX = r.x + r.w * 0.5 - actualW * 0.5
    panelY = r.y + r.h + 8 + riseY
  elseif state.step == STEP_SHOP_BUY then
    local r = getShopOfferFocusRect(ui)
    if r then
      panelX = r.x + r.w * 0.5 - actualW * 0.5
      panelY = r.y - actualH - 9 + riseY
    end
  elseif state.step == STEP_SHOP_ITEM_BOUGHT then
    local r = getPurchasedItemFocusRect(ui)
    if r then
      panelX = r.x + r.w * 0.5 - actualW * 0.5
      panelY = r.y - actualH - 9 + riseY
    end
  elseif state.step == STEP_SHOP_RETURN then
    local r = getBattlefieldSectionFocusRect(ui, gameLayout)
    if r then
      panelX = r.x - actualW - 9
      panelY = r.y + r.h * 0.5 - actualH * 0.5 + riseY
    end
  elseif state.step == STEP_WAVE_TYPES then
    local right = gameLayout and gameLayout.right
    if right then
      panelX = right.x + right.w * 0.5 - actualW * 0.5
      panelY = right.y + 5 + riseY
    end
  elseif state.step == STEP_TUTORIAL_COMPLETE then
    local right = gameLayout and gameLayout.right
    if right then
      panelX = right.x + right.w * 0.5 - actualW * 0.5
      panelY = right.y + 16 + riseY
    end
  elseif state.step == STEP_ARCHER_WIN or state.step == STEP_WARRIOR_WIN or state.step == STEP_UNIT_HOVER
      or state.step == STEP_POST_CORE_ARCHER_WIN or state.step == STEP_PROMOTED_ARCHER then
    local _, unit = getTutorialUnit(ui)
    if unit and unit.x and unit.y then
      local wcfg = (ui and ui.tutorial and ui.tutorial.winTip) or {}
      local unitSize = tonumber(ui and ui.battle and ui.battle.allySize32) or 64
      local unitGap = tonumber(wcfg.unitGap) or 8
      panelX = unit.x - actualW * 0.5 + (tonumber(wcfg.unitOffsetX) or 0)
      panelY = unit.y - unitSize * 0.5 - actualH - unitGap + (tonumber(wcfg.unitOffsetY) or 0) + riseY
    end
  elseif state.step == STEP_POSITION or state.step == STEP_ABSORB_DRAG or state.step == STEP_FREE_ABSORB
      or state.step == STEP_IMPRINT_INSPECT or state.step == STEP_FINAL_READY then
    local right = gameLayout and gameLayout.right
    local pcfg = (ui and ui.tutorial and ui.tutorial.positionTip) or {}
    if right then
      panelX = right.x + right.w * 0.5 - actualW * 0.5 + (tonumber(pcfg.offsetX) or 0)
      panelY = right.y + (tonumber(pcfg.topY) or 12) + (tonumber(pcfg.offsetY) or 0) + riseY
    end
  elseif state.step == STEP_NUDGE_ACTION then
    local btn = gameLayout and gameLayout.nudgeBtns and gameLayout.nudgeBtns[2]
    if btn then
      panelX = btn.x + btn.w + 8
      panelY = btn.y + btn.h * 0.5 - actualH * 0.5 + riseY
    end
  elseif state.step == STEP_ABSORB_BUTTON or state.step == STEP_FREE_ABSORB_BUTTON then
    local rect = ui and ui._tutorialFiremanRect
    if rect then
      panelX = rect.x + rect.w + 8
      panelY = rect.y + rect.h * 0.5 - actualH * 0.5 + riseY
    end
  elseif state.step == STEP_BATTLE_READY then
    local ready = getReadyIconInfo(ui, gameLayout)
    local readyCfg = (ui and ui.tutorial and ui.tutorial.readyTip) or {}
    if ready then
      panelX = ready.x + ready.w * 0.5 - actualW * 0.5 + (tonumber(readyCfg.offsetX) or 0)
      panelY = ready.y - actualH - (tonumber(readyCfg.gapY) or 8)
        + (tonumber(readyCfg.offsetY) or 0) + riseY
    end
  end
  if panelX + actualW > W - 8 then panelX = W - actualW - 8 end
  if panelX < 8 then panelX = 8 end
  if panelY + actualH > H - 8 then panelY = H - actualH - 8 end
  if panelY < 8 then panelY = 8 end
  drawTutorialTooltip(ui, font, lines, panelX, panelY, measureCfg, alpha)
  if state.step == STEP_ARCHER_WIN or state.step == STEP_WARRIOR_WIN or state.step == STEP_WAVE_REWARD
      or state.step == STEP_NUDGE_MISS or state.step == STEP_NUDGE_WIN or state.step == STEP_CORE_COUNTER
      or state.step == STEP_POST_CORE_ARCHER_WIN or state.step == STEP_SLOT_BROKEN
      or state.step == STEP_MAX_UNIT_NOTICE or state.step == STEP_CLASS_PROMOTION
      or state.step == STEP_PROMOTED_ARCHER or state.step == STEP_SHOP_CURRENCY
      or state.step == STEP_SHOP_ITEM_BOUGHT or state.step == STEP_WAVE_TYPES
      or state.step == STEP_TUTORIAL_COMPLETE then
    local elapsed = state.stepElapsed or 0
    local promptAlpha = math.max(0, math.min(1, (elapsed - CONTINUE_DELAY) / 0.35))
    if promptAlpha > 0 then
      local promptCfg = (ui and ui.tutorial and ui.tutorial.continuePrompt) or {}
      local prompt = state.step == STEP_TUTORIAL_COMPLETE
          and tutorialText('finish_prompt') or tutorialText('continue_prompt')
      love.graphics.setFont(font)
      love.graphics.setColor(220 / 255, 211 / 255, 194 / 255, promptAlpha * alpha)
      local px = panelX + actualW * 0.5 - font:getWidth(prompt) * 0.5 + (tonumber(promptCfg.offsetX) or 0)
      local py
      if state.step == STEP_WAVE_REWARD or state.step == STEP_CORE_COUNTER
          or state.step == STEP_MAX_UNIT_NOTICE or state.step == STEP_CLASS_PROMOTION
          or state.step == STEP_SHOP_CURRENCY or state.step == STEP_SHOP_ITEM_BOUGHT
          or state.step == STEP_WAVE_TYPES or state.step == STEP_TUTORIAL_COMPLETE then
        py = panelY + actualH + (tonumber(promptCfg.gapY) or 7) + (tonumber(promptCfg.offsetY) or 0)
      else
        py = panelY - font:getHeight() - (tonumber(promptCfg.gapY) or 7) + (tonumber(promptCfg.offsetY) or 0)
      end
      if state.step == STEP_WAVE_TYPES or state.step == STEP_TUTORIAL_COMPLETE then
        local padX, padY = 7, 4
        local promptW = font:getWidth(prompt)
        local promptH = font:getHeight()
        local bgX = math.floor(px - padX + 0.5)
        local bgY = math.floor(py - padY + 0.5)
        local bgW = math.floor(promptW + padX * 2 + 0.5)
        local bgH = math.floor(promptH + padY * 2 + 0.5)
        drawPixelPanel(ui, bgX, bgY, bgW, bgH, promptAlpha * alpha,
          { 28 / 255, 27 / 255, 31 / 255, 0.78 })
        love.graphics.setColor(220 / 255, 211 / 255, 194 / 255, promptAlpha * alpha)
      end
      local promptTextOffsetY = (state.step == STEP_WAVE_TYPES or state.step == STEP_TUTORIAL_COMPLETE) and -1 or 0
      love.graphics.print(prompt, math.floor(px + 0.5), math.floor(py + promptTextOffsetY + 0.5))
    end
  end
end

function Tutorial.draw(ui, gameLayout)
  if ui then
    ui._tutorialShopIntroFocus = state.running == true and state.step == STEP_SHOP_INTRO or nil
    ui._tutorialBattleReturnFocus = state.running == true and state.step == STEP_SHOP_RETURN or nil
  end
  if state.running and state.step ~= STEP_BATTLE_FREE
      and state.step >= STEP_SLOT and state.step <= STEP_TUTORIAL_COMPLETE then
    drawSlotTutorialStep(ui, gameLayout)
    return
  end
  if not state.active then return end
  ensureFonts()
  local classCardFont = (ui and ui.classCard and ui.classCard.font)
    or (ui and ui.fontClassCard)
    or bodyFont
    or love.graphics.getFont()
  if classCardFont and classCardFont.setFilter then
    classCardFont:setFilter('nearest', 'nearest')
  end
  local layout = getLayout(ui)
  state.buttons = layout
  local p = layout.panel
  local t = clamp01(state.t or 0)
  local eased = easeOutCubic(t)
  local alpha = eased
  local contentAlpha = easeSmooth((t - 0.18) / 0.82)
  local riseY = math.floor((1 - eased) * 10 + 0.5)
  local pop = math.sin(math.min(1, t) * math.pi) * 0.012
  local panelScale = 0.96 + 0.04 * eased + pop
  local cx = p.x + p.w * 0.5
  local cy = p.y + p.h * 0.5
  local tutorialCfg = (ui and ui.tutorial) or {}
  local contentCX = cx + (tonumber(tutorialCfg.contentOffsetX) or 0)
  local contentOffsetY = tonumber(tutorialCfg.contentOffsetY) or 25
  -- High-contrast ink palette tuned for the warm #d8d3af parchment.
  local palette = {
    body = { 58 / 255, 50 / 255, 64 / 255, contentAlpha },
    brand = { 116 / 255, 67 / 255, 118 / 255, contentAlpha },
    keyword = { 102 / 255, 83 / 255, 146 / 255, contentAlpha },
    prompt = { 55 / 255, 118 / 255, 70 / 255, contentAlpha },
    buttonText = { 48 / 255, 41 / 255, 54 / 255, contentAlpha },
    buttonOutline = { 111 / 255, 68 / 255, 76 / 255, contentAlpha },
    startButtonOutline = { 73 / 255, 126 / 255, 78 / 255, contentAlpha },
  }

  -- Match the fully-open pause window grey-out exactly.
  love.graphics.setColor(0, 0, 0, 0.65 * alpha)
  love.graphics.rectangle('fill', 0, 0, layout.W, layout.H)

  love.graphics.push()
  love.graphics.translate(cx, cy + riseY)
  love.graphics.scale(panelScale, panelScale)
  love.graphics.translate(-cx, -cy)

  local image = ensureWindowImage()
  if image then
    love.graphics.setColor(1, 1, 1, alpha)
    love.graphics.draw(image, p.x, p.y, 0, p.scale, p.scale)
  end

  local title = ensureTitleImage()
  if title then
    local titleCfg = tutorialCfg.titleImage or {}
    local titleScale = tonumber(titleCfg.scale) or 1
    local titleX = math.floor(contentCX + (tonumber(titleCfg.offsetX) or 0) - title:getWidth() * titleScale * 0.5 + 0.5)
    local titleY = math.floor(p.y + (tonumber(titleCfg.offsetY) or 10) + 0.5)
    love.graphics.setColor(1, 1, 1, contentAlpha)
    love.graphics.draw(title, titleX, titleY, 0, titleScale, titleScale)
  end

  local bodyColor = palette.body
  local lineCfg = tutorialCfg.bodyLines or {}
  local currentLang = _G.currentGameLang or 'ko'
  local commaText = currentLang == 'ja' and '、' or ','
  local periodText = currentLang == 'ja' and '。' or '.'
  local bodyLines = {
    {
      parts = {
        { text = 'SlotBound', color = palette.brand },
        { text = tutorialText('welcome_suffix') },
      },
      defaultY = 37,
    },
    {
      parts = {
        { text = tutorialText('welcome_body_1_prefix') },
        { text = tutorialText('welcome_body_1_keyword'), color = palette.keyword },
        { text = commaText },
      },
      defaultY = 61,
    },
    {
      parts = {
        { text = tutorialText('welcome_body_2_prefix') },
        { text = tutorialText('welcome_body_2_keyword'), color = palette.keyword },
        { text = periodText },
      },
      defaultY = 77,
    },
  }
  for i, line in ipairs(bodyLines) do
    local cfg = lineCfg[i] or {}
    local x = contentCX + (tonumber(cfg.offsetX) or 0)
    local y = p.y + contentOffsetY + (tonumber(cfg.offsetY) or line.defaultY)
    if line.parts then
      drawCenteredRich(classCardFont, line.parts, x, y, bodyColor)
    else
      drawCentered(classCardFont, line.text, x, y, bodyColor)
    end
  end

  local promptCfg = tutorialCfg.startPrompt or {}
  drawCentered(
    classCardFont,
    tutorialText('welcome_question'),
    contentCX + (tonumber(promptCfg.offsetX) or 0),
    p.y + contentOffsetY + (tonumber(promptCfg.offsetY) or 121),
    palette.prompt
  )

  local choiceFont = classCardFont
  love.graphics.setFont(choiceFont)
  local startText, skipText = tutorialText('start'), tutorialText('skip')
  local button = ensureCoreButton()
  if button then
    local bcfg = (ui and ui.coreSelect and ui.coreSelect.buttons) or {}
    local welcomeCfg = tutorialCfg.welcomeSkip or {}
    local skipUnlocked = isWelcomeSkipUnlocked()
    local skipLockedAlpha = tonumber(welcomeCfg.lockedAlpha) or 0.35
    local skipLabelAlpha = skipUnlocked and 1 or (tonumber(welcomeCfg.lockedLabelAlpha) or 0.85)
    local skipAlphaMul = skipUnlocked and 1 or skipLockedAlpha
    local liftPx = (bcfg.hover and bcfg.hover.liftPx) or 4
    local startY = layout.start.y - math.floor(liftPx * (state.hoverStart or 0) + 0.5)
    local skipY = layout.skip.y - math.floor(liftPx * (state.hoverSkip or 0) + 0.5)
    love.graphics.setColor(1, 1, 1, contentAlpha)
    love.graphics.draw(button, layout.start.x, startY, 0, layout.buttonScale, layout.buttonScale)
    love.graphics.setColor(1, 1, 1, contentAlpha * skipAlphaMul)
    love.graphics.draw(button, layout.skip.x, skipY, 0, layout.buttonScale, layout.buttonScale)

    local shader = ensureOutlineShader()
    if shader then
      shader:send('texelStep', { 1 / (button:getWidth() * layout.buttonScale), 1 / (button:getHeight() * layout.buttonScale) })
      shader:send('outlineColor', palette.buttonOutline)
      shader:send('threshold', 0.01)
      shader:send('radiusPx', ((bcfg.hover and bcfg.hover.outlineRadiusPx) or 2))
      if (state.hoverStart or 0) > 0.01 then
        shader:send('outlineColor', palette.startButtonOutline)
        love.graphics.setShader(shader)
        love.graphics.draw(button, layout.start.x, startY, 0, layout.buttonScale, layout.buttonScale)
        love.graphics.setShader()
      end
      if skipUnlocked and (state.hoverSkip or 0) > 0.01 then
        shader:send('outlineColor', palette.buttonOutline)
        love.graphics.setShader(shader)
        love.graphics.draw(button, layout.skip.x, skipY, 0, layout.buttonScale, layout.buttonScale)
        love.graphics.setShader()
      end
    end

    local labelScale = bcfg.labelScale or 1
    local labelYOffset = bcfg.labelYOffsetPx or -2
    local function drawLabel(text, rect, y, alphaMul)
      local tw = choiceFont:getWidth(text) * labelScale
      local th = choiceFont:getHeight() * labelScale
      local tx = math.floor(rect.x + (rect.w - tw) * 0.5 + 0.5)
      local ty = math.floor(y + (rect.h - th) * 0.5 + labelYOffset + 0.5)
      love.graphics.setColor(palette.buttonText[1], palette.buttonText[2], palette.buttonText[3],
        (palette.buttonText[4] or 1) * (alphaMul or 1))
      love.graphics.print(text, tx, ty, 0, labelScale, labelScale)
    end
    drawLabel(startText, layout.start, startY)
    drawLabel(skipText, layout.skip, skipY, skipLabelAlpha)

    if not skipUnlocked then
      local remaining = math.max(1, math.ceil(WELCOME_SKIP_LOCK_SEC - (state.skipLockElapsed or 0)))
      local counterText = string.format(tutorialText('skip_countdown_fmt'), remaining)
      local counterFont = (ui and ui.restartConfirm and ui.restartConfirm.font)
          or (ui and ui.coreMessage and ui.coreMessage.font)
          or (ui and ui.font)
          or bodyFont
          or choiceFont
      if counterFont and counterFont.setFilter then counterFont:setFilter('nearest', 'nearest') end
      love.graphics.setFont(counterFont)
      local counterScale = tonumber(welcomeCfg.counterScale) or 1
      local counterGapY = tonumber(welcomeCfg.counterGapY) or 2
      local tw = counterFont:getWidth(counterText) * counterScale
      local tx = math.floor(layout.skip.x + (layout.skip.w - tw) * 0.5 + 0.5)
      local ty = math.floor(skipY + layout.skip.h + counterGapY + 0.5)
      -- Match the tutorial tooltip body text exactly (#ECE5DA), rather than
      -- inheriting the dark parchment text used by the welcome window.
      local counterColor = welcomeCfg.counterColor or { 236 / 255, 229 / 255, 218 / 255, 1 }
      love.graphics.setColor(counterColor[1] or 1, counterColor[2] or 1, counterColor[3] or 1,
        contentAlpha * (tonumber(welcomeCfg.counterAlpha) or 1))
      love.graphics.print(counterText, tx, ty, 0, counterScale, counterScale)
      love.graphics.setFont(choiceFont)
    end
  end

  love.graphics.pop()
  love.graphics.setColor(1, 1, 1, 1)
end

return Tutorial
