local const = require('src.data.constants')
local FontResolver = require('src.data.font_resolver')
local M = {}
local CHINESE_FONT_PATH = 'src/data/font/Chinese/arkpixel10.ttf'
local CHINESE_TTF_HINTING = 'normal'

local function installChineseFontShadow()
  if _G.__slotboundChineseFontShadowInstalled then return end
  _G.__slotboundChineseFontShadowInstalled = true

  local shadowFonts = setmetatable({}, { __mode = 'k' })
  local latinFallbackFonts = setmetatable({}, { __mode = 'k' })
  _G.__slotboundChineseShadowFonts = shadowFonts
  _G.__slotboundChineseLatinFallbackFonts = latinFallbackFonts

  local defaultShadowStyle = {
    lang = 'zh',
    alpha = 0.62,
    offsets = { { 0, 1 } },
    largeAtScale = 1.3,
    largeAlpha = 0.70,
    largeOffsets = { { 0, 1 } },
  }

  local zhSLineTtfStyle = {
    langs = { zh = true },
    uniformAlpha = true,
    shadowAlpha = 1.0,
    shadowOffsets = { { 0, 1 } },
    shadowIncludesStroke = true,
    strokeAlpha = 1.0,
    strokeOffsets = {
      { -1, -1 }, { 0, -1 }, { 1, -1 },
      { -1, 0 },             { 1, 0 },
      { -1, 1 },  { 0, 1 },  { 1, 1 },
    },
  }

  _G.registerChineseShadowFont = function(font, style)
    if font then
      shadowFonts[font] = style or defaultShadowStyle
    end
    return font
  end

  _G.registerTextEffectFont = function(font, style)
    if font and style then
      shadowFonts[font] = style
    end
    return font
  end

  _G.registerChineseLatinFallbackFont = function(font, fallback)
    if font and fallback then
      latinFallbackFonts[font] = fallback
    end
    return font
  end

  _G.resolveChineseLatinFallbackPath = function(path)
    return path
  end

  _G.registerSLineTtfTextEffect = function(font)
    if font and (_G.currentGameLang or 'ko') == 'zh' then
      shadowFonts[font] = zhSLineTtfStyle
    end
    return font
  end

  _G.maybeRegisterSLineTtfTextEffect = function(font, basePath, resolvedPath, langCode)
    if not font then return font end
    langCode = langCode or (_G.currentGameLang or 'ko')
    if langCode ~= 'zh' then return font end
    local base = tostring(basePath or ''):lower()
    if not base:find('sline', 1, true) then return font end
    shadowFonts[font] = zhSLineTtfStyle
    return font
  end

  _G.clearChineseShadowFonts = function()
    shadowFonts = setmetatable({}, { __mode = 'k' })
    latinFallbackFonts = setmetatable({}, { __mode = 'k' })
    _G.__slotboundChineseShadowFonts = shadowFonts
    _G.__slotboundChineseLatinFallbackFonts = latinFallbackFonts
  end

  local rawPrint = love.graphics.print
  local rawPrintf = love.graphics.printf
  local drawingShadow = false
  local effectCanvas = nil

  local function isAsciiRunChar(ch)
    return type(ch) == 'string' and #ch == 1 and ch:byte() <= 127
  end

  local function mixedTextKey(ch)
    if not isAsciiRunChar(ch) then return 'nonAscii' end
    if ch:match('%s') then return 'space' end
    if ch:match('%a') then return 'letter' end
    if ch:match('%d') or ch == '+' or ch == '-' or ch == '%' then return 'number' end
    return 'punct'
  end

  local function isAsciiKey(key)
    return key ~= nil and key ~= 'nonAscii'
  end

  local function eachUtf8Char(text)
    return tostring(text or ''):gmatch('[%z\1-\127\194-\244][\128-\191]*')
  end

  local function hasNonAsciiChar(text)
    for ch in eachUtf8Char(text) do
      if not isAsciiRunChar(ch) then return true end
    end
    return false
  end

  local function getCurrentLatinFallback()
    if (_G.currentGameLang or 'ko') ~= 'zh' then return nil end
    local font = love.graphics.getFont and love.graphics.getFont() or nil
    return font and latinFallbackFonts[font] or nil
  end

  local function measureMixedText(text, mainFont, fallbackFont)
    local w = 0
    local currentKey = nil
    local lastKey = nil
    local run = {}
    local function flush()
      if #run == 0 then return end
      local font = isAsciiKey(currentKey) and fallbackFont or mainFont
      if lastKey ~= nil and lastKey ~= currentKey then
        if isAsciiKey(lastKey) ~= isAsciiKey(currentKey) then
          w = w + 2
        end
      end
      w = w + (font and font:getWidth(table.concat(run)) or 0)
      lastKey = currentKey
      run = {}
    end
    for ch in eachUtf8Char(text) do
      local key = mixedTextKey(ch)
      if currentKey == nil then
        currentKey = key
      elseif key ~= currentKey then
        flush()
        currentKey = key
      end
      run[#run + 1] = ch
    end
    flush()
    return w
  end

  _G.measureChineseMixedTextWidth = function(text, font)
    if (_G.currentGameLang or 'ko') ~= 'zh' then return nil end
    font = font or (love.graphics.getFont and love.graphics.getFont() or nil)
    local fallbackFont = font and latinFallbackFonts[font] or nil
    if not (font and fallbackFont) then return nil end
    return measureMixedText(text, font, fallbackFont)
  end

  _G.getChineseLatinFallbackFont = function(font)
    if (_G.currentGameLang or 'ko') ~= 'zh' then return nil end
    font = font or (love.graphics.getFont and love.graphics.getFont() or nil)
    return font and latinFallbackFonts[font] or nil
  end

  local function rawPrintMixedWithMode(text, x, y, mode, ...)
    local mainFont = love.graphics.getFont and love.graphics.getFont() or nil
    local fallbackFont = getCurrentLatinFallback()
    if not (mainFont and fallbackFont) then
      return rawPrint(text, x, y, ...)
    end
    local args = { ... }
    local advanceScaleX = math.abs(tonumber(args[2]) or 1)
    local transitionGap = 2 * advanceScaleX

    text = tostring(text or '')
    local cursorX = x or 0
    local currentKey = nil
    local lastKey = nil
    local run = {}
    local function flush()
      if #run == 0 then return end
      local runText = table.concat(run)
      local currentIsAscii = isAsciiKey(currentKey)
      if lastKey ~= nil and lastKey ~= currentKey and isAsciiKey(lastKey) ~= currentIsAscii then
        cursorX = cursorX + transitionGap
      end
      local font = currentIsAscii and fallbackFont or mainFont
      if mode ~= 'nonAsciiOnly' or not currentIsAscii then
        love.graphics.setFont(font)
        rawPrint(runText, cursorX, y, unpack(args))
      end
      cursorX = cursorX + font:getWidth(runText) * advanceScaleX
      lastKey = currentKey
      run = {}
    end

    for ch in eachUtf8Char(text) do
      local key = mixedTextKey(ch)
      if currentKey == nil then
        currentKey = key
      elseif key ~= currentKey then
        flush()
        currentKey = key
      end
      run[#run + 1] = ch
    end
    flush()
    love.graphics.setFont(mainFont)
  end

  local function rawPrintMixed(text, x, y, ...)
    return rawPrintMixedWithMode(text, x, y, 'all', ...)
  end

  local function rawPrintMixedNonAscii(text, x, y, ...)
    return rawPrintMixedWithMode(text, x, y, 'nonAsciiOnly', ...)
  end

  local function rawPrintfMixedWithMode(text, x, y, limit, mode, ...)
    local mainFont = love.graphics.getFont and love.graphics.getFont() or nil
    local fallbackFont = getCurrentLatinFallback()
    if not (mainFont and fallbackFont) then
      return rawPrintf(text, x, y, limit, ...)
    end

    local a1, r, sx, sy, ox, oy, kx, ky = ...
    local align = 'left'
    if type(a1) == 'string' then
      align = a1
      r, sx, sy, ox, oy, kx, ky = select(2, ...)
    else
      r, sx, sy, ox, oy, kx, ky = ...
    end
    r = r or 0
    sx = sx or 1
    sy = sy or sx
    ox = ox or 0
    oy = oy or 0
    kx = kx or 0
    ky = ky or 0

    local function wrapMixedLine(line, maxW, push)
      line = tostring(line or '')
      maxW = tonumber(maxW) or 0
      if maxW <= 0 or measureMixedText(line, mainFont, fallbackFont) <= maxW then
        push(line)
        return
      end
      local cur = ''
      for ch in eachUtf8Char(line) do
        local cand = cur .. ch
        if cur == '' or measureMixedText(cand, mainFont, fallbackFont) <= maxW then
          cur = cand
        else
          push(cur)
          cur = ch
        end
      end
      if cur ~= '' then push(cur) end
    end

    local lines = {}
    for paragraph in (tostring(text or '') .. '\n'):gmatch('(.-)\n') do
      wrapMixedLine(paragraph, limit or 0, function(wrapped) lines[#lines + 1] = wrapped end)
    end
    if #lines == 0 then lines[1] = tostring(text or '') end
    local lineH = hasNonAsciiChar(text) and mainFont:getHeight() or fallbackFont:getHeight()
    for i, line in ipairs(lines or { tostring(text or '') }) do
      local lineW = measureMixedText(line, mainFont, fallbackFont)
      local lineX = x or 0
      if align == 'center' then
        lineX = lineX + math.floor(((limit or 0) - lineW) * sx * 0.5 + 0.5)
      elseif align == 'right' then
        lineX = lineX + math.floor(((limit or 0) - lineW) * sx + 0.5)
      end
      rawPrintMixedWithMode(line, lineX, (y or 0) + (i - 1) * lineH * sy, mode, r, sx, sy, ox, oy, kx, ky)
    end
    love.graphics.setFont(mainFont)
  end

  local function rawPrintfMixed(text, x, y, limit, ...)
    return rawPrintfMixedWithMode(text, x, y, limit, 'all', ...)
  end

  local function rawPrintfMixedNonAscii(text, x, y, limit, ...)
    return rawPrintfMixedWithMode(text, x, y, limit, 'nonAsciiOnly', ...)
  end

  local function getCurrentShadowStyle()
    if drawingShadow then return nil end
    local font = love.graphics.getFont and love.graphics.getFont() or nil
    local style = font and shadowFonts[font] or nil
    if style == true then style = defaultShadowStyle end
    if not style then return nil end
    local langCode = _G.currentGameLang or 'ko'
    if style.lang and style.lang ~= langCode then return nil end
    if style.langs and not style.langs[langCode] then return nil end
    return style
  end

  local function shadowColorFromCurrent(alphaMul)
    local _, _, _, a = love.graphics.getColor()
    return 0, 0, 0, (a or 1) * (alphaMul or 1)
  end

  local function styleForScale(style, scale)
    if not style then return nil, nil end
    if style.shadowOffsets or style.strokeOffsets then
      return style.shadowOffsets or style.offsets, style.shadowAlpha or style.alpha or 1,
        style.strokeOffsets, style.strokeAlpha or 1
    end
    local s = tonumber(scale or 1) or 1
    if s >= (style.largeAtScale or math.huge) then
      return style.largeOffsets or style.offsets or defaultShadowStyle.offsets,
        style.largeAlpha or style.alpha or defaultShadowStyle.alpha
    end
    return style.offsets or defaultShadowStyle.offsets, style.alpha or defaultShadowStyle.alpha
  end

  local function printScaleFromArgs(...)
    local r, sx, sy = ...
    sx = tonumber(sx) or 1
    sy = tonumber(sy) or sx
    return math.max(math.abs(sx), math.abs(sy))
  end

  local function printfScaleFromArgs(...)
    local a1, a2, a3, a4 = ...
    local sx = 1
    local sy = 1
    if type(a1) == 'string' then
      sx = tonumber(a3) or 1
      sy = tonumber(a4) or sx
    else
      sx = tonumber(a2) or 1
      sy = tonumber(a3) or sx
    end
    return math.max(math.abs(sx), math.abs(sy))
  end

  local function currentRenderSize()
    local w, h
    if love.graphics.getCanvas then
      local c = love.graphics.getCanvas()
      if type(c) == 'table' then c = c[1] or c.canvas end
      if c and c.getDimensions then
        w, h = c:getDimensions()
      end
    end
    if not w or not h then
      w, h = love.graphics.getDimensions()
    end
    return math.max(1, math.ceil(tonumber(w) or 1)), math.max(1, math.ceil(tonumber(h) or 1))
  end

  local function getEffectCanvas()
    if not (love.graphics.newCanvas and love.graphics.getDimensions) then return nil end
    local w, h = currentRenderSize()
    if (not effectCanvas) or effectCanvas:getWidth() < w or effectCanvas:getHeight() < h then
      local ok, canvas = pcall(love.graphics.newCanvas, w, h)
      if not ok or not canvas then return nil end
      canvas:setFilter('nearest', 'nearest')
      effectCanvas = canvas
    end
    return effectCanvas, w, h
  end

  local function drawPrintShadowSilhouette(style, text, x, y, alphaMul, shadowOffsets, strokeOffsets, ...)
    love.graphics.setColor(shadowColorFromCurrent(alphaMul))
    for _, off in ipairs(shadowOffsets or defaultShadowStyle.offsets) do
      rawPrintMixedNonAscii(text, (x or 0) + (off[1] or 0), (y or 0) + (off[2] or 0), ...)
      if style and style.shadowIncludesStroke then
        for _, stroke in ipairs(strokeOffsets or {}) do
          rawPrintMixedNonAscii(text,
            (x or 0) + (off[1] or 0) + (stroke[1] or 0),
            (y or 0) + (off[2] or 0) + (stroke[2] or 0),
            ...)
        end
      end
    end
  end

  local function drawPrintfShadowSilhouette(style, text, x, y, limit, alphaMul, shadowOffsets, strokeOffsets, ...)
    love.graphics.setColor(shadowColorFromCurrent(alphaMul))
    for _, off in ipairs(shadowOffsets or defaultShadowStyle.offsets) do
      rawPrintfMixedNonAscii(text, (x or 0) + (off[1] or 0), (y or 0) + (off[2] or 0), limit, ...)
      if style and style.shadowIncludesStroke then
        for _, stroke in ipairs(strokeOffsets or {}) do
          rawPrintfMixedNonAscii(text,
            (x or 0) + (off[1] or 0) + (stroke[1] or 0),
            (y or 0) + (off[2] or 0) + (stroke[2] or 0),
            limit,
            ...)
        end
      end
    end
  end

  local function drawPrintUniformAlpha(style, text, x, y, a, offsets, alphaMul, strokeOffsets, strokeAlpha, ...)
    if not (style and style.uniformAlpha) or (a or 1) >= 0.999 then return false end
    local canvas, w, h = getEffectCanvas()
    if not canvas then return false end
    local r, g, b = love.graphics.getColor()
    love.graphics.push('all')
    love.graphics.setCanvas(canvas)
    love.graphics.clear(0, 0, 0, 0)
    drawingShadow = true
    drawPrintShadowSilhouette(style, text, x, y, alphaMul, offsets, strokeOffsets, ...)
    for _, off in ipairs(strokeOffsets or {}) do
      love.graphics.setColor(0, 0, 0, strokeAlpha or 1)
      rawPrintMixedNonAscii(text, (x or 0) + (off[1] or 0), (y or 0) + (off[2] or 0), ...)
    end
    love.graphics.setColor(r, g, b, 1)
    rawPrintMixed(text, x, y, ...)
    drawingShadow = false
    love.graphics.pop()

    love.graphics.push('all')
    love.graphics.origin()
    love.graphics.setColor(1, 1, 1, a or 1)
    love.graphics.draw(canvas, 0, 0, 0, 1, 1, 0, 0, 0, 0)
    love.graphics.pop()
    return true
  end

  local function drawPrintfUniformAlpha(style, text, x, y, limit, a, offsets, alphaMul, strokeOffsets, strokeAlpha, ...)
    if not (style and style.uniformAlpha) or (a or 1) >= 0.999 then return false end
    local canvas, w, h = getEffectCanvas()
    if not canvas then return false end
    local r, g, b = love.graphics.getColor()
    love.graphics.push('all')
    love.graphics.setCanvas(canvas)
    love.graphics.clear(0, 0, 0, 0)
    drawingShadow = true
    drawPrintfShadowSilhouette(style, text, x, y, limit, alphaMul, offsets, strokeOffsets, ...)
    for _, off in ipairs(strokeOffsets or {}) do
      love.graphics.setColor(0, 0, 0, strokeAlpha or 1)
      rawPrintfMixedNonAscii(text, (x or 0) + (off[1] or 0), (y or 0) + (off[2] or 0), limit, ...)
    end
    love.graphics.setColor(r, g, b, 1)
    rawPrintfMixed(text, x, y, limit, ...)
    drawingShadow = false
    love.graphics.pop()

    love.graphics.push('all')
    love.graphics.origin()
    love.graphics.setColor(1, 1, 1, a or 1)
    love.graphics.draw(canvas, 0, 0, 0, 1, 1, 0, 0, 0, 0)
    love.graphics.pop()
    return true
  end

  love.graphics.print = function(text, x, y, ...)
    local style = getCurrentShadowStyle()
    if style then
      local r, g, b, a = love.graphics.getColor()
      local offsets, alphaMul, strokeOffsets, strokeAlpha = styleForScale(style, printScaleFromArgs(...))
      if drawPrintUniformAlpha(style, text, x, y, a, offsets, alphaMul, strokeOffsets, strokeAlpha, ...) then
        return
      end
      drawingShadow = true
      drawPrintShadowSilhouette(style, text, x, y, alphaMul, offsets, strokeOffsets, ...)
      for _, off in ipairs(strokeOffsets or {}) do
        love.graphics.setColor(shadowColorFromCurrent(strokeAlpha))
        rawPrintMixedNonAscii(text, (x or 0) + (off[1] or 0), (y or 0) + (off[2] or 0), ...)
      end
      love.graphics.setColor(r, g, b, a)
      drawingShadow = false
    end
    return rawPrintMixed(text, x, y, ...)
  end

  love.graphics.printf = function(text, x, y, limit, ...)
    local style = getCurrentShadowStyle()
    if style then
      local r, g, b, a = love.graphics.getColor()
      local offsets, alphaMul, strokeOffsets, strokeAlpha = styleForScale(style, printfScaleFromArgs(...))
      if drawPrintfUniformAlpha(style, text, x, y, limit, a, offsets, alphaMul, strokeOffsets, strokeAlpha, ...) then
        return
      end
      drawingShadow = true
      drawPrintfShadowSilhouette(style, text, x, y, limit, alphaMul, offsets, strokeOffsets, ...)
      for _, off in ipairs(strokeOffsets or {}) do
        love.graphics.setColor(shadowColorFromCurrent(strokeAlpha))
        rawPrintfMixedNonAscii(text, (x or 0) + (off[1] or 0), (y or 0) + (off[2] or 0), limit, ...)
      end
      love.graphics.setColor(r, g, b, a)
      drawingShadow = false
    end
    return rawPrintfMixed(text, x, y, limit, ...)
  end
end

installChineseFontShadow()

function M.init()
  local ui = {}
  ui.scale = 0.8
  ui.language = 'ko' -- Default language ('ko' | 'en' | 'ja' | 'zh')
  -- Snap the final canvas scaling to integer factors when possible (prevents shimmer)
  ui.integerScale = true        -- applies in fullscreen by default
  ui.windowIntegerScale = true -- windowed mode uses integer scaling for crisp pixels
  -- Scaling mode (fullscreen/windowed both use integer scaling for pixel-perfect output).
  -- Letterbox bars are filled with the game background colour, not black.
  ui.fullscreenScaleMode = 'contain'

  -- Nudge buttons (below reels) configuration
  -- Note: offsets are in *sprite pixels* and will be multiplied by the integer scale used for the nudge sprite.
  ui.nudgeButtons = {
    offsetX = 0,            -- per-button horizontal offset (sprite px)
    offsetY = 12,            -- per-button vertical offset (sprite px)
    gapAboveSpin = 3,       -- gap between nudge buttons and the spin button (sprite px)
    reelAnimDurSec = 0.18,  -- slide duration when nudging a reel
    pressAnimDurSec = 0.15, -- how long the button stays on pressed frame

    -- Visual state
    -- Disabled state will render using frame 2 (pressed) + dim.
    disabledDimMul = 0.72,
    -- Enabled state will render using frame 1 + a subtle additive glow pulse.
    enabledPulse = {
      enabled = true,
      freqHz = 1.15,
      alphaMin = 0.06,
      alphaMax = 0.20,
      color = { 1, 1, 1 },
    },
  }

  -- Tutorial welcome window text placement.
  -- Offsets are relative to the tutorial window's top-center in virtual pixels.
  ui.tutorial = {
    numberColor = { 0.96, 0.78, 0.32 },
    unitNameColor = { 1.00, 0.82, 0.36 },
    absorbColor = { 0.78, 0.63, 0.90 },
    unitFocus = {
      padX = 8,
      padY = 6,
    },
    readyFocus = {
      padX = 6,
      padY = 6,
    },
    firemanFocus = {
      pad = 6,
      offsetY = 5,
    },
    -- Moves the complete title/body/prompt group while preserving centering.
    contentOffsetX = 2,
    contentOffsetY = -9,
    titleImage = {
      offsetX = 0,
      offsetY = -10,
      scale = 1,
    },
    bodyLines = {
      { offsetX = 0, offsetY = 37 }, -- SlotBound 에 오신 것을 환영합니다!
      { offsetX = 0, offsetY = 61 }, -- 슬롯을 돌려 유닛을 소환하고,
      { offsetX = 0, offsetY = 77 }, -- 몰려오는 적을 막아봅시다.
    },
    startPrompt = {
      offsetX = 0,
      offsetY = 102, -- 튜토리얼을 살펴볼까요?
    },
    welcomeSkip = {
      lockedAlpha = 0.35,
      counterScale = 1,
      counterGapY = 2,
      counterAlpha = 1,
    },
    slotFocus = {
      offsetX = -20,
      offsetY = -24,
      extraW = 64,
      extraH = 54,
    },
    slotTip = {
      autoSize = true,
      minW = 0,
      minH = 0,
      gapX = -24,
      offsetY = 24,
      padX = 8,
      padY = 8,
      textOffsetX = 0,
      textOffsetY = -1,
      iconScale = 1,
      lineGap = 14,
      iconOffsetY = 2,
    },
    goldFocus = {
      x = 242,
      y = 4,
      w = 52,
      h = 22,
    },
    goldTip = {
      offsetX = 0,
      offsetY = 0,
      gapY = 4,
    },
    coreCounterFocus = {
      x = 164,
      y = -18,
      w = 48,
      h = 44,
      pad = 3,
    },
    coreCounterTip = {
      offsetX = 68,
      offsetY = 0,
      gapY = 8,
    },
    coreSelectTip = {
      y = 8,
      offsetX = 0,
      offsetY = 0,
    },
    winTip = {
      offsetX = 42,
      offsetY = 48,
      unitGap = 8,
      unitOffsetX = 0,
      unitOffsetY = 0,
      padX = 8,
      padY = 8,
      lineGap = 14,
      textOffsetY = -1,
    },
    continuePrompt = {
      gapY = 7,
      offsetX = 0,
      offsetY = 0,
    },
    readyTip = {
      gapY = 8,
      offsetX = 0,
      offsetY = 0,
      padX = 8,
      padY = 8,
      lineGap = 14,
      textOffsetY = -1,
    },
    positionTip = {
      topY = 12,
      offsetX = 0,
      offsetY = 0,
      padX = 8,
      padY = 8,
      lineGap = 14,
      textOffsetY = -1,
    },
  }

  -- Imprint panel configuration
  -- slotW: width of each imprint slot row (in base pixels at ui.scale=1).
  -- Set to 0 or nil to use full panel inner width.
  ui.imprintPanel = {
    slotW = 180,
    slotX = 15,
    slotY = 96,
    slotH = 320,
    slotGap = -1,
    slotBg = {
      offsetX = 4,
      offsetY = 11,
    },
    -- Configurable text for empty/locked slots
    emptyText = {
      offsetX = 70,
      offsetY = 7, -- relative to center Y
    },
    lockedText = {
      offsetX = 70,
      offsetY = 7, -- relative to center Y
    },
    -- Configurable icon position
    iconOffset = {
      x = 11,
      y = 14, -- relative to vertical center
    },
    -- Configurable imprint name/desc inside slots
    imprintName = {
      offsetX = 24, -- relative to icon right edge
      offsetY = 26, -- relative to slot top
    },
    imprintDesc = {
      offsetX = 18, -- relative to icon right edge
      gapY = 8,    -- gap below name
    },
    text = {
      -- Offsets are in base pixels at ui.scale=1.
      -- Unit name label (top line)
      name = { x = 24, y = 26 },
      -- Absorb LV label
      -- If y is nil, it will be placed below the name line using dyFromName + font height.
      absorbLv = { x = 26, y = 65, dyFromName = 2 },
      -- Info icon offset relative to the end of "LV. X" text
      infoIcon = { dx = 0, dy = 3 },
    },
    -- Random option icon (red box area)
    randomOption = {
      x = 34,
      y = 393,
      size = 32,
      gap = 0,
      maxSlots = 5,
      tooltipOffsetY = 14,
      -- Deep charcoal tint (#15151c)
      outlineColor = { 21/255, 21/255, 28/255, 1 },
    },
    -- Skill frame displayed on the right side of the imprint panel
    skillFrame = {
      enabled = true,
      scale = 1,
      rightInsetPx = 432,  -- offset from panel right edge (negative = outside right)
      topOffsetPx = 24,    -- offset from panel top
      offsetX = 0,
      offsetY = 0,
      iconInsetPx = 4,
      iconOffsetX = -2,
      iconOffsetY = -1,
      tooltipOffsetY = 2,
    },
    -- Promotion Progress Bar configuration
    promotionBar = {
      offsetX = 10,
      offsetY = 12,
      width = nil,  -- nil = use slotListW
      height = 14,
      -- Colors (RGBA)
      fillColor = {0.20, 0.88, 0.35, 1}, -- Vivid readable green
      previewColor = {0.35, 1.0, 0.45, 1}, -- Brighter green for prediction overlay
      previewAlphaMin = 0.0,
      previewAlphaMax = 0.95,
      previewPulseHz = 1.6,
      previewWhiteMixMax = 1.0,
      gridColor = {0.02, 0.12, 0.05, 0.55}, -- Darker green separators
      bgColor = {0.03, 0.16, 0.08, 0.85}, -- Deep green-tinted background
      borderColor = {0.6, 0.6, 0.6, 0.8}, -- Light grey
      accentColor = {1, 1, 1, 0.15}, -- Sheen/Inner glow
      -- Stone Quest Card configuration
      -- 3 cards representing 3 quest slots
      stoneQuestCards = {
        -- Shared layout params
        cardW = 180,
        cardH = 320,
        gapMul = 0.20,
        barW = 100, -- Bar width in design pixels (absolute preferred for consistency)
        barH = 3,   -- Bar height in design pixels
        descW = 105, -- Description text wrap width in design pixels
        progTextScale = 1.0, -- Scale for the progress text (e.g., 1.0, 1.5)
        lineSpacing = 7,   -- Vertical gap between text lines in pixels
        completeColor = {0.15, 0.55, 0.25, 1}, -- Deep emerald green for visibility on #d8d3af background
        incompleteColor = {0.58, 0.40, 0.12, 1}, -- Deep muted amber-brown for incomplete progress
        barBgColor = {0.62, 0.58, 0.45, 0.65}, -- Visible but subtle recessed track
        -- Difficulty badge (00C/00B/00A) default placement
        grade = {
          x = -10, -- from card right edge (negative = left)
          y = 12,  -- from card top edge
          scale = 2,
        },
        -- Information icon (000information.png) default placement
        infoIcon = {
          x = 10,  -- from card left edge
          y = 12,  -- from card top edge
          scale = 2,
        },
        -- Slot count text (e.g. "0/1") below each card
        slotText = {
          x = 0,   -- horizontal offset from card center
          y = 11,   -- vertical offset below card bottom edge
          scale = 1, -- text scale
          letterSpacing = 4, -- extra pixels between each character
          color = {1, 1, 1, 1}, -- white
        },

        -- Hover behavior same as class selection cards
        hover = {
          liftPx = 6,
        },
        
        -- Per-card specific offsets (relative to design coordinate space)
        -- Added as requested: icon, name (title), desc (description), bar (progress bar)
        [1] = {
          icon = { x = 2, y = 27 },
          name = { x = 2, y = -14 },
          desc = { x = 0, y = 7 },
          bar = { x = 3, y = 3 },
          progText = { x = 3, y = 18 },
          grade = { x = 4, y = 202 },
          infoIcon = { x = 100, y = 60 },
          status = { x = 3, y = 85 }, -- Position for status text (incomplete/complete)
          slotText = { x = 0, y = 11 },
        },
        [2] = {
          icon = { x = 2, y = 27 },
          name = { x = 2, y = -14 },
          desc = { x = 0, y = 7 },
          bar = { x = 3, y = 3 },
          progText = { x = 3, y = 18 },
          grade = { x = 4, y = 202 },
          infoIcon = { x = 10, y = 12 },
          status = { x = 3, y = 85 },
          slotText = { x = 0, y = 11 },
        },
        [3] = {
          icon = { x = 2, y = 27 },
          name = { x = 2, y = -14 },
          desc = { x = 0, y = 7 },
          bar = { x = 3, y = 3 },
          progText = { x = 3, y = 18 },
          grade = { x = 4, y = 202 },
          infoIcon = { x = 10, y = 12 },
          status = { x = 3, y = 85 },
          slotText = { x = 0, y = 11 },
        },
      },
      -- Bloom (soft glow) around the filled portion
      bloom = {
        enabled = true,
        color = {0.35, 1.0, 0.45, 1}, -- soft green glow
        alpha = 0.06,
        pulseAmp = 0.0,
        pulseHz = 0.0,
        expand = 10,   -- px
        layers = 18,
        softness = 2.8 -- higher = smoother falloff
      },
      -- Text style
      textScale = 0.8,
      textOffsetX = 2, -- Move text left/right (positive = right)
      textOffsetY = 12, -- Move text up/down (negative = up)
      textColor = {1, 1, 1, 1},
      -- Stars under promotion bar (right-aligned)
      starOffsetX = 0, -- Move stars left/right (positive = right)
      starOffsetY = 0.5, -- Move stars up/down (positive = down)
    },
    -- Battlefield Preview (Absorb Mode) configuration
    preview = {
      offsetX = -125, -- horizontal nudge for the entire preview assembly
      offsetY = -5, -- vertical nudge for the entire preview assembly
      gainBg = {
        offsetX = 0,
        offsetY = -10,
      },
      gainLabel = {
        offsetX = -42,
        offsetY = 8,
      },   
      cancelBtn = {
        offsetX = 10,
        offsetY = 16,
      },
      -- Extra downward offset for cancel button only when convert button is visible
      cancelBtnWhenConvert = {
        extraDown = 27,
      },
      -- Absorb LV convert button position (relative to cancel button base)
      convertBtn = {
        offsetX = 0,
        offsetY = 36,
      },
      convertLabel = {
        offsetX = 0,
        offsetY = -5,
      },
      cancelLabel = {
        offsetX = 0,
        offsetY = 5.5,
      }
    }
  }

  -- Cursor configuration (Hotspot at top-left 0,0 for standard pointer accuracy)
  ui.cursor = {
    hotspotX = 4,
    hotspotY = 0,
  }

  -- Try to locate a font resource (prefers bitmap .fnt, falls back to vector formats)
  local function findFontResource()
    -- Force use Galmuri9W.fnt for crisp pixel-perfect rendering
    local forcePath = FontResolver.resolve('src/data/font/Galmuri9W.fnt')
    local info = love.filesystem.getInfo(forcePath)
    if info then
      local ext = tostring(forcePath):match("(%.%a+)$")
      local kind = (ext and ext:lower() == '.fnt') and 'bmfont' or 'vector'
      return { path = forcePath, kind = kind, priority = 0 }
    end
    -- Fallback to original search
    local dirs = { 'src/data/font', 'data/font', 'src/font', 'font' }
    local extMeta = {
      [".fnt"] = { priority = 1, kind = 'bmfont' },
      [".FNT"] = { priority = 1, kind = 'bmfont' },
      [".ttf"] = { priority = 2, kind = 'vector' },
      [".TTF"] = { priority = 2, kind = 'vector' },
      [".otf"] = { priority = 3, kind = 'vector' },
      [".OTF"] = { priority = 3, kind = 'vector' },
    }
    local visited = {}
    local best

    local function consider(path, meta)
      if not meta then return end
      if (not best)
        or (meta.priority < best.priority)
        or (meta.priority == best.priority and path < best.path) then
        best = { path = path, kind = meta.kind, priority = meta.priority }
      end
    end

    local function scanDir(dir)
      if visited[dir] then return end
      visited[dir] = true
      local info = love.filesystem.getInfo(dir, 'directory')
      if not info then return end
      local items = love.filesystem.getDirectoryItems(dir)
      table.sort(items)
      for _, item in ipairs(items) do
        local rel = dir .. "/" .. item
        local itemInfo = love.filesystem.getInfo(rel)
        if itemInfo then
          if itemInfo.type == 'file' then
            local ext = item:match("(%.%a+)$")
            consider(rel, extMeta[ext])
          elseif itemInfo.type == 'directory' then
            scanDir(rel)
          end
        end
      end
    end

    for _, dir in ipairs(dirs) do
      scanDir(dir)
      if best and best.priority == 1 then break end
    end

    return best
  end

  local function loadBitmapFont(path)
    if type(path) ~= 'string' or path == '' then
      return nil, 'missing font path'
    end
    if path:lower():match('%.ttf$') or path:lower():match('%.otf$') then
      local font = love.graphics.newFont(path, 10, CHINESE_TTF_HINTING)
      font:setFilter('nearest', 'nearest')
      return font
    end
    local contents, err = love.filesystem.read(path)
    if not contents then return nil, err end
    local lines = {}
    for line in contents:gmatch("([^\r\n]+)") do
      if not line:match("^%s*#") then
        table.insert(lines, line)
      end
    end
    local sanitized = table.concat(lines, "\n")
    if sanitized == '' then return nil, 'empty font data' end
    if not sanitized:match("\n$") then sanitized = sanitized .. "\n" end
    local fileData = love.filesystem.newFileData(sanitized, path)
    local font = love.graphics.newFont(fileData)
    font:setFilter('nearest', 'nearest')
    return font
  end

  local function loadChineseFont(size, withShadow)
    if not love.filesystem.getInfo(CHINESE_FONT_PATH) then
      return nil, 'missing Chinese font'
    end
    local ok, font = pcall(love.graphics.newFont, CHINESE_FONT_PATH, size or 10, CHINESE_TTF_HINTING)
    if not ok or not font then
      return nil, tostring(font or 'Chinese font load failed')
    end
    font:setFilter('nearest', 'nearest')
    if withShadow and _G.registerChineseShadowFont then
      _G.registerChineseShadowFont(font)
    end
    return font
  end

  local fontInfo = findFontResource()
  ui.fontInfo = fontInfo
  ui.fontPath = fontInfo and fontInfo.path or nil
  ui.fontKind = fontInfo and fontInfo.kind or 'builtin'

  ui.fontScale = 1
  ui.fontTitleScale = 1
  local targetBodySize = math.max(1, math.floor(18 * ui.scale))
  local targetTitleSize = math.max(1, math.floor(28 * ui.scale))

  -- Game Over Screen Layout Configuration
  ui.gameOver = {
    windowOffsetY = -20, -- Move entire window up
    titleY = 105,
    
    -- Column X Positions (0.0 to 1.0 of content width)
    leftColRatio = 0.425,
    rightColRatio = 0.580,
    
    -- Y Positions
    waveY = 148,
    bestUnitLabelY = 150,
    playTimeLabelY = 185,
    playTimeValueY = 205, -- New separate Y for Play Time Value
    
    -- Shared Y position for "Rewards" (Unit Name has its own now)
    sharedInfoY = 241,
    unitNameY = 237, -- Separate Y for Unit Name
    
    -- Sprite positioning
    spriteOffsetX = 0,
    spriteOffsetY = -10, -- Offset relative to the space above unitNameY
    
    rewardIconOffsetX = 0,
    rewardIconOffsetY = -3,
    rewardBlockOffsetX = -2, -- New: Adjust entire reward block X
    
    rewardY = 320, -- Deprecated, now uses sharedInfoY
    rewardYOffset = 30, -- Deprecated but kept for compatibility if needed
    buttonYOffset = -95,
    buttonGap = 14, -- Gap between game over buttons
  }

  if fontInfo and fontInfo.kind == 'bmfont' then
    local okBase, baseFont, err = pcall(loadBitmapFont, fontInfo.path)
    if not okBase then
      baseFont = nil
      err = tostring(baseFont or 'bitmap font load failure')
    end
    if baseFont and type(baseFont) ~= 'function' and baseFont.getHeight then
      ui.font = baseFont
      ui.fontTitle = baseFont
      local baseHeight = math.max(1, baseFont:getHeight())
      local function quantizeScale(target)
        if target <= 0 then return 1 end
        local ratio = target / baseHeight
        local snapped = math.max(1, math.floor(ratio + 0.5))
        return snapped
      end
      ui.fontScale = quantizeScale(targetBodySize)
      ui.fontTitleScale = quantizeScale(targetTitleSize)
      ui.fontBaseLineHeight = baseHeight
    else
      -- Fallback to vector font and note the issue for diagnostics
      ui.fontKind = 'vector'
      ui.fontError = err or 'unknown bitmap font load failure'
    end
  end

  if not ui.font or not ui.fontTitle then
    local function buildFont(size)
      local font
      if fontInfo and fontInfo.path then
        local isChineseTtf = tostring(fontInfo.path):lower():find('arkpixel10%.ttf', 1) ~= nil
        local ok, loaded = pcall(love.graphics.newFont, fontInfo.path, size,
          isChineseTtf and CHINESE_TTF_HINTING or 'normal')
        if ok and loaded and type(loaded) ~= 'function' and loaded.setFilter then font = loaded end
      end
      if not font then
        font = love.graphics.newFont(size)
      end
      if (fontInfo and fontInfo.path and tostring(fontInfo.path):lower():find('arkpixel10%.ttf', 1)) then
        font:setFilter('nearest', 'nearest')
      else
        -- Force linear filtering so vector fonts stay smooth under scaling
        font:setFilter('linear', 'linear')
      end
      return font
    end

    ui.fontTitle = buildFont(targetTitleSize)
    ui.font = buildFont(targetBodySize)
  end
  
  -- Load Galmuri9W for dark title text.
  ui.fontBattlefieldTitle = nil
  do
    local path = FontResolver.resolve('src/data/font/Galmuri9W.fnt')
    local info = love.filesystem.getInfo(path)
    if info then
      local ok, font = pcall(loadBitmapFont, path)
      if ok and font then
        ui.fontBattlefieldTitle = font
      end
    end
  end
  -- Reuse the same title font for pause title text.
  ui.fontPauseTitle = ui.fontBattlefieldTitle or ui.fontTitle

  -- Stage select title font (Galmuri9W)
  ui.fontStageSelectTitle = nil
  do
    local path = FontResolver.resolve('src/data/font/Galmuri9W.fnt')
    local info = love.filesystem.getInfo(path)
    if info then
      local ok, font = pcall(loadBitmapFont, path)
      if ok and font then
        ui.fontStageSelectTitle = font
      end
    end
  end
  ui.fontStageSelectTitle = ui.fontStageSelectTitle or ui.fontTitle

  -- Class selection cards should use the no-shadow bitmap font explicitly.
  ui.fontClassCard = nil
  do
    local path = FontResolver.resolve('src/data/font/Galmuri9W.fnt')
    local info = love.filesystem.getInfo(path)
    if info then
      local ok, font = pcall(loadBitmapFont, path)
      if ok and font then
        ui.fontClassCard = font
      end
    end
  end
  ui.fontClassCard = ui.fontClassCard or ui.font

  -- Load Galmuri9WS.fnt for Game Over screen
  ui.fontGameOver = nil
  do
    local path = FontResolver.resolve('src/data/font/Galmuri9WS.fnt')
    local info = love.filesystem.getInfo(path)
    if info then
      -- Prefer the same loading method as mainmenu.lua (scales cleanly)
      local ok1, font1 = pcall(love.graphics.newFont, path)
      if ok1 and font1 then
        font1:setFilter('nearest', 'nearest')
        ui.fontGameOver = font1
      else
        -- Fallback: use our sanitized bitmap-font loader
        local ok2, font2 = pcall(loadBitmapFont, path)
        if ok2 and font2 then
          ui.fontGameOver = font2
        end
      end
    end
  end
  -- Fallback to main font if not found
  ui.fontGameOver = ui.fontGameOver or ui.font

  -- Main menu logo (src/sprites/mainmenu/logo.png) — virtual resolution pixels.
  ui.mainMenuLogo = ui.mainMenuLogo or {
    scale = 2.3,
    offsetX = 0,
    offsetY = -10,
    -- Y position after the drop animation settles (logo top edge).
    targetY = 16,
  }

  -- Main menu upgrade entry (src/sprites/icons/menu/upgrade.png + upgrade_title label). Virtual px.
  ui.mainMenuUpgradeButton = ui.mainMenuUpgradeButton or {
    iconScale = 1.5,
    labelScale = 1.1,
    labelGapPx = 3,
    paddingRight = 40,
    paddingBottom = 40,
    offsetX = -318,
    offsetY = 2,
    labelOffsetX = 0,
  }

  -- Main menu collection entry (left of upgrade); icon anchor fixed, label follows icon center.
  ui.mainMenuCollectionButton = ui.mainMenuCollectionButton or {
    iconScale = 1.5,
    labelScale = 1.1,
    labelGapPx = 3,
    gapFromUpgradePx = 28,
    offsetX = 142,
    offsetY = 0,
    labelOffsetX = 0,
    lockedHintGapPx = 8,
    lockedHintScale = 0.95,
    lockedHintPadPx = 6,
    lockedHintTextOffsetY = -1,
  }

  -- Main menu achievement entry (right of collection); icon anchor fixed, label follows icon center.
  ui.mainMenuAchievementButton = ui.mainMenuAchievementButton or {
    iconScale = 1.5,
    labelScale = 1.1,
    labelGapPx = 3,
    gapFromCollectionPx = 28,
    offsetX = -14,
    offsetY = 0,
    labelOffsetX = 0,
    lockedHintGapPx = 8,
    lockedHintScale = 0.95,
    lockedHintPadPx = 6,
    lockedHintTextOffsetY = -2,
  }

  -- Main menu fullscreen background: units-sheet (left) + goblins-sheet (right), composite 519×286 per frame.
  ui.mainMenuBackground = ui.mainMenuBackground or {
    unitsFrameDur = 0.26,
    goblinsFrameDur = 0.15,
    -- mainlayers1 / mainlayers2 scroll (texture px/s). Same sign = 같은 방향. mainlayers2만 따로 두려면 mainlayers2ScrollSpeed 설정.
    mainlayers1ScrollSpeed = 5,
    mainlayers2ScrollSpeed = 10,
  }

  -- Stage select overlay (main menu)
  ui.stageSelectOverlay = ui.stageSelectOverlay or {
    title = {
      enabled = true,
      -- stagetitle.png (replaces menu_stage text)
      spriteScale = 1.15,
      -- Position is relative to the stage window sprite height when available.
      yFrac = 0.18,
      offsetX = 0,
      offsetY = -37,
    }
  }

  -- Stage select cards (main menu): 3 copies of stagecard1.png
  -- Values are in "design px" and are multiplied by ui.scale at draw time.
  ui.stageSelectOverlay.stageCards = ui.stageSelectOverlay.stageCards or {
    enabled = true,
    gapPx = 12,    -- horizontal gap between cards
    offsetX = 0,   -- move the whole row left/right
    offsetY = -55    -- move the whole row up/down
  }

  -- Stage 1 card title ("열린 숲") inside the leftmost stage card.
  -- offsetX/offsetY are in design px and multiplied by ui.scale.
  -- yPx is the baseline from the card's top (in card px, before offsets).
  ui.stageSelectOverlay.stage1Title = ui.stageSelectOverlay.stage1Title or {
    enabled = true,
    text = 'menu_stage_1_title',
    scale = 1.15,
    offsetX = 0,
    offsetY = -4,
    yPx = 194,
  }

  -- Stage 2 card title ("깊은 동굴") inside the middle stage card.
  ui.stageSelectOverlay.stage2Title = ui.stageSelectOverlay.stage2Title or {
    enabled = true,
    text = 'menu_stage_name_2',
    scale = 1.15,
    offsetX = 0,
    offsetY = -4,
    yPx = 194,
  }

  -- Stage 3 card title (ko: 메마른 황야 / en: Wasteland) inside the rightmost stage card.
  ui.stageSelectOverlay.stage3Title = ui.stageSelectOverlay.stage3Title or {
    enabled = true,
    text = 'menu_stage_name_3',
    scale = 1.15,
    offsetX = 0,
    offsetY = -4,
    yPx = 194,
  }

  ui.stageSelectOverlay.stageNames = {
      [1] = "STAGE 1",
      [2] = "Deep Cave",
      [3] = "Wasteland",
  }

  -- Difficulty screen title drop (stage1title.png / stage2title.png); light bounce on enter
  ui.stageSelectOverlay.difficultyTitle = ui.stageSelectOverlay.difficultyTitle or {
    startY = -80,
    targetY = 25,
    totalDur = 0.72,
    outDur = 0.48,
    overshoot = 5,
  }

  -- Difficulty Selection Layout (Main Menu)
  ui.stageSelectOverlay.difficultySelect = ui.stageSelectOverlay.difficultySelect or {
    enabled = true,
    scale = 1.00, -- Scale multiplier for the difficulty buttons
    gapPx = 35,    -- horizontal gap between difficulty cards (design px)
    offsetX = 0,   -- move the whole row left/right (design px)
    offsetY = -60,    -- move the whole row up/down (design px)
  }

  -- Dedicated coin amount font: Galmuri7W at fractional scale fixed to exact ~8px height
  ui.fontCoin = nil
  ui.fontCoinScale = 1
  do
    local path = FontResolver.resolve('src/data/font/Galmuri7W.fnt')
    local info = love.filesystem.getInfo(path)
    if info then
      local ok, font = pcall(loadBitmapFont, path)
      if ok and font then
  ui.fontCoin = font
  local baseH = math.max(1, font:getHeight())
  local target = 8 -- desired pixel height (allow fractional scaling)
  ui.fontCoinScale = target / baseH
      end
    end
  end

  -- JACKPOT banner font: Galmuri7WS (slightly stylized)
  ui.fontJackpot = nil
  ui.fontJackpotScale = 1
  do
      local path = FontResolver.resolve('src/data/font/Galmuri7W.fnt')
    local info = love.filesystem.getInfo(path)
    if info then
      local ok, font = pcall(loadBitmapFont, path)
      if ok and font then
        ui.fontJackpot = font
        local baseH = math.max(1, font:getHeight())
        -- Target on-screen pixel height for the JACKPOT banner text
        local target = math.max(8, math.floor(14 * ui.scale))
        -- Quantize scale to an INTEGER factor to avoid shimmering
        local ratio = target / baseH
        local snapped = math.max(1, math.floor(ratio + 0.5))
        ui.fontJackpotScale = snapped
      end
    end
  end

  -- Shop title font: prefer Galmuri7WS; fallback to Galmuri7W
  ui.fontShopTitle = nil
  ui.fontShopTitleScale = 1
  do
    local tryPaths = {
      FontResolver.resolve('src/data/font/Galmuri7WS.fnt'),
      FontResolver.resolve('src/data/font/Galmuri7W.fnt'),
    }
    local loaded
    for _, p in ipairs(tryPaths) do
      local info = love.filesystem.getInfo(p)
      if info then
        local ok, font = pcall(loadBitmapFont, p)
        if ok and font then
          ui.fontShopTitle = font
          local baseH = math.max(1, font:getHeight())
          local target = math.max(8, math.floor(12 * ui.scale))
          local ratio = target / baseH
          local snapped = math.max(1, math.floor(ratio + 0.5))
          ui.fontShopTitleScale = snapped
          loaded = true
          break
        end
      end
    end
    if not loaded then
      -- Fallback to default font if bitmap not found
      ui.fontShopTitle = ui.fontTitle or ui.font
      ui.fontShopTitleScale = 1
    end
  end

  -- JACKPOT banner visual/config
  ui.jackpotBanner = {
    -- Timing (seconds)
    fadeInSec = 0.20,
    holdSec   = 4.00,
    fadeOutSec= 0.50,
    -- Positioning relative to slot panel center
    offsetX = -20,
    offsetY = -25,
    -- Optional drop shadow
    shadow = { dx = 1, dy = 1, color = {0,0,0,0.55} },
    -- Outline stroke
    outline = { radiusPx = 2, color = { 0x34/255, 0x27/255, 0x30/255, 1.0 } },
    -- Text color (set to white for now)
    color = {1, 1, 1, 1.0},
    -- Wave animation
    -- If perCharDelaySec is set, enables sequential "piano" mode (J -> A -> C ...)
    -- Otherwise falls back to continuous sine wave using freqHz/phaseShift.
    wave = {
      ampPx = 8,
      -- Piano mode (sequential):
      perCharDelaySec = 0.08,  -- delay between letters (seconds)
      bounceDurSec = 0.26,     -- duration of each letter's up-and-down bounce
      restDurSec = 0.00,       -- optional pause after the last letter before loop
      -- Item continuous mode (unused when perCharDelaySec is set):
      freqHz = 4.0,
      phaseShift = 0.45
    },
    -- Baseline vertical shake applied to the whole JACKPOT text (in addition to per-letter wave)
    shake = {
      enabled = false,
      ampPx = 1.5,    -- subtle overall wobble amplitude in pixels
      freqHz = 2.2,   -- cycles per second for the wobble
      quantize = true, -- snap wobble to integer pixels to avoid shimmer
      pixelStep = 1
    },
    -- Integer-step scale pulse for stronger impact (keeps pixel-perfect crispness)
    -- The text grows to (baseScale + step) during the crest portion of the cycle.
    scalePulse = {
      enabled = true,
      -- Smooth mode: when true, ignores step/duty and uses a sine wave for continuous scaling
      smooth = true,
      amp = 0.80,     -- fractional amplitude around base scale (e.g., 0.22 => ±22%)
      freqHz = 1.0,   -- cycles per second
      phase = 0.0,    -- phase offset (cycles)
      -- Minimum relative multiplier when shrinking (1.0 = no shrink). Example: 0.85 keeps size >= 85%.
      minMul = 1.50,
      -- Item step mode (used only when smooth=false):
      step = 3,       -- add this many integer scale steps at peak (e.g., 1 => 2x->3x)
      duty = 1.58     -- portion (0..1) of each cycle spent at the larger scale
    },
    -- Shake the entire slot machine while JACKPOT banner is visible
    machineShake = {
      enabled = true,
      ampPx = 3.0,     -- vertical amplitude in pixels
      freqHz = 2.8,    -- cycles per second
      quantize = true, -- snap to integer pixels to avoid shimmer
      pixelStep = 1
    },
    -- Prismatic foil overlay (like prism units); drawn on top of fill using additive blend
    foil = {
      alpha = 0.60,     -- overlay opacity (masked by text alpha), multiplied by fade envelope
      cycleSec = 4.0,   -- seconds per full hue cycle
      angleDeg = 12,    -- drift direction (degrees)
      scale = 1.6,      -- spatial scale of stripes
      grain = { scale = 85.0, amp = 0.12 }, -- subtle anisotropic grain
      film = { freq = 0.8, amp = 0.10 },    -- thin-film interference
      specular = 0.10,  -- metallic band strength
      fresnelPow = 2.0, -- fresnel shaping power
      colorGain = 1.00, -- overall color gain
      saturation = 2.00, -- color saturation multiplier
      mixBP = 0.85      -- mix between wide and blue-purple palette (0..1)
    },
  }
  ui.margin = math.floor(16 * ui.scale)
  ui.slot = {
    cols = 3,
    rows = 3,
    scale = 0.58,
    cellSize = 0,
    gutter = 0,
    panelPad = math.floor(10 * ui.scale),
    -- 오른쪽 끝 컬럼 전체(심볼 + 승리 아웃라인)를 화면 왼쪽/오른쪽으로 미세 이동 (px)
    -- 고장 상태에서 스핀 자체를 막을지 여부 (true=막음)
    lockSpin = true,
    -- 음수면 왼쪽으로, 양수면 오른쪽으로 이동. 0이면 비활성.
    rightmostColOffsetPx = -1,
  -- Fine alignment offsets to match slotbackground sprite framing
  bgOffsetX = -21,
  -- Lower the slot grid a bit on screen (less negative => lower)
  bgOffsetY = -14,
  -- Apply the same downward nudge to all sticky slot backgrounds/UI so they move together
  stickyOffsetY = 14,
  -- Rope sprite specific vertical offset (negative = move up)
  ropeOffsetY = -32,
  -- Shake configuration when slot is spinning (vertical-only)
  spinShake = {
    ampPx = 4,      -- max amplitude in screen pixels (slightly larger)
    freqA = 1.0,    -- primary low frequency (Hz) — slower for heavier feel
    freqB = 1.6,    -- secondary frequency (Hz)
    mixA = 0.70,    -- blend weight for primary frequency [0..1]
    phaseB = 0.8    -- phase offset for secondary wave (radians)
  },
  -- Brief impact shake when a spin starts (applies to the whole screen)
  spinImpact = {
    ampPx = 3.6,   -- peak amplitude in screen pixels (stronger press feel)
    dur = 0.18     -- slightly longer for weightier thump
  },
  -- Win highlight pulse amplitude (fraction of symbol size); smaller = subtler
  winPulse = { amp = 0.12 },
  -- Sprite pixel scale for win outline thickness
  -- 1.0 => exactly one source sprite pixel thick; increase if outline still looks thin at your display scale
  winOutlinePixelMul = 2.0,
  -- Win outline color (RGBA) tuned for background #C4BBB8. Change to adjust highlight visibility.
  -- Default: soft warm accent; alternatives (commented):
  -- {240/255,219/255,127/255,1}, -- brighter gold
  -- {231/255,201/255,176/255,1}, -- peach accent
  -- {63/255,167/255,165/255,1},  -- teal contrast
  -- winOutlineColor removed; outline color is now determined by win-line count (see render.lua drawGrid)
  -- Horizontal inward (negative) shift for entire rightmost slot column (symbols + highlight box)
  -- Applied to column X before drawing symbols and outlines. Set 0 to disable.
  -- Wobble for symbols on the currently highlighted winning line (vertical jiggle)
  winSymbolWobble = {
    ampPx = 3.0,    -- peak vertical offset in pixels
    freq = 5.0,   -- oscillations per second
    decay = true, -- multiply by (1 - t/d) envelope across the highlight duration
    quantize = true, -- snap wobble to integer pixels to avoid shimmer
  },
  -- Per-line hit squash for slot background on each winning line reveal.
  -- Applies from the 1st line so single/double-line wins still feel a clear punch
  -- (early lines are scaled down so big multi-line wins still escalate).
  lineHitSquash = {
    amp = 0.04,     -- max squash/stretch amount (e.g., 0.06 => ±6%)
    dur = 0.40,     -- total duration (seconds)
    startIndex = 1, -- start applying from the 1st line so every win has tactile feedback
    anchorOffsetX = 0, -- fine-tune pivot relative to slot panel center (pixels)
    anchorOffsetY = 0, -- fine-tune pivot relative to slot panel center (pixels)
    -- Per-line multipliers for squash strength. Early lines softer, later lines stronger.
    ampByLine = { [1] = 0.55, [2] = 0.75, [3] = 1.0, [4] = 1.5, [5] = 2.0 },
    -- Short vibration synchronized with squash; configurable and per-line scalable
    shake = {
      ampPx = 2.0,   -- base pixel amplitude of vibration
      dur = 0.40,    -- duration in seconds
      freq = 5,     -- oscillations per second
      axis = 'xy',   -- 'x' | 'y' | 'xy'
      byLine = { [1] = 0.55, [2] = 0.75, [3] = 1.0, [4] = 1.4, [5] = 1.8 } -- multipliers per line index
    },
    -- Whole-screen shake synced with line hits (applies when drawing the final canvas)
    screenShake = {
      ampPx = 0.7,   -- base pixel amplitude on the virtual canvas
      dur = 0.30,    -- duration in seconds
      freq = 22,     -- oscillations per second
      axis = 'xy',   -- 'x' | 'y' | 'xy'
      byLine = { [1] = 0.5, [2] = 0.7, [3] = 1.0, [4] = 1.25, [5] = 1.5 } -- increase for later lines
    }
  },
  -- Spin-press FX tuning: when the spin button is pressed, emulate a given line-hit FX
  -- and optionally scale each component's strength/duration/frequency.
  spinPressFX = {
    emulateLineIndex = 3, -- which line-hit to emulate (3/4/5 recommended)
    squash = { ampMul = 0.6, durMul = 1.0 },
    jitter = { ampMul = 0.8, durMul = 0.8, freqMul = 1.0, axis = nil },
    screenShake = { ampMul = 1.3, durMul = 1.0, freqMul = 1.0, axis = nil }
  },
      -- Runtime animation offsets applied at layout time (sticky to slotbackground)
      bgAnimX = 0,
      bgAnimY = 0,
    title = 'slots'
  }
  ui.slot.cellSize = math.floor(96 * ui.scale * ui.slot.scale)
  ui.slot.gutter = math.floor(6 * ui.scale * ui.slot.scale)
  ui.colors = const.colors
  ui.virtual = const.virtual
  -- Keep a base virtual resolution reference (used by fullscreen 'fit').
  -- Note: const.virtual is a shared table; store a value copy.
  ui.virtualBase = { W = ui.virtual.W, H = ui.virtual.H }
  -- Core background reveal animation tuning
  ui.coreBackground = {
    -- When to start rising relative to the slot background animation:
    -- 'bounce' = start during the bounce phase (earlier), 'drop' = during drop, 'done' = after it settles
    startPhase = 'drop',
    -- Normalized progress threshold (0..1) within the chosen startPhase to trigger the rise
    -- e.g., 0.0 = immediately at bounce start; 0.5 = halfway through bounce
    startU = 0.5,
    -- Duration for the core background to rise from bottom
    riseDur = 1.0
  }

  -- Core background number overlay (full-screen) slide-in settings
  ui.coreBackgroundNumber = {
    -- Start after core background begins rising ('rise') or after it settles ('done')
    startAfter = 'rise',
    -- Optional delay after the start condition (seconds)
    startDelay = 0.90,
    -- Slide-in duration (seconds)
    slideDur = 0.70,
    -- Initial X offset in pixels ㅣ(negative = tucked just to the left, still on-screen if small)
    -- Keep small so it feels like it's coming from "behind" the bg art, not the screen edge
    fromX = -32
  }

  -- Core count display next to the corebackground number art
  ui.coreCountDisplay = {
    -- Absolute screen position in virtual pixels (will move with coreBgAnim.y)
    x = 179,
    y = 330,
    align = 'left',   -- 'left' | 'right'
    scale = 1.0,      -- additional print scale on top of bitmap font
    color = {1,1,1,1},-- white by default
    max = 8           -- maximum number of equipped cores
  }
  -- Monster visuals / animation tuning
  ui.monster = {
    headLaugh = {
      dur = 1.2,   -- seconds to keep the laugh animation active (longer)
      ampPx = 3,   -- vertical shake amplitude in screen pixels (slightly stronger)
      freq = 2     -- shakes per second (lower = slower)
    },
    -- Subtle idle breathing for monster head image
    headIdle = {
      ampPx = 1,   -- vertical amplitude in pixels (very subtle)
      freq = 0.5   -- cycles per second (slow, floaty)
    },
    -- Eyeshine overlay drawn on jackpot over monsterhead.png (two instances)
    eyesShine = {
      enabled = true,
      -- Positions are absolute in virtual pixels relative to the top-left of monsterhead.png
      -- Tune these per art alignment; they will inherit the same sticky offsets as the head
      left  = { x = 101, y = 24 },
      right = { x = 78, y = 24 },
      -- Scale-in effect: starts as a dot and grows to full size
      scaleFrom = 0.10,   -- starting scale (fraction)
      scaleTo   = 1.60,   -- final scale
      dur       = 0.45,   -- seconds to reach full scale
      fadeIn    = 0.25,   -- seconds for alpha fade-in (optional)
      -- Continuous pulse after appearing (grow/shrink loop)
      pulse = {
        amp = 0.32,   -- fractional amplitude around 1.0 (e.g., 0.12 => ±12%)
        freq = 1.8,   -- cycles per second
        -- Optional absolute bounds for pulsing scale. When both are set,
        -- they override amp-based pulsing and the sprite oscillates between them.
        -- Example: minScale = 0.9, maxScale = 1.1
        minScale = 1.10,
        maxScale = 1.60,
      }
    }
  }
  -- Judgement 전용 하늘 재색상(레드 그라디언트) 설정
  ui.judgementSky = {
    enabled = true,
    -- 하늘색을 레드 톤으로 재매핑할 때 사용할 그라디언트 키 컬러들
    dark = {0.32, 0.10, 0.12},   -- 진한 레드 (채도 낮춤)
    mid  = {0.60, 0.22, 0.24},   -- 선명한 중간 레드 (채도 낮춤)
    light= {0.85, 0.45, 0.45},   -- 밝은 레드 (채도 낮춤)
    strengthMul = 0.85,          -- 전체 붉기 강도 조절
    mixKeep = 0.15,              -- 원본색 보존 비율 약간 증가
    blueCut = 0.45,              -- 블루 억제 완화
    previewAlways = false         -- true 로 두면 심판 웨이브가 아니어도 항상 하늘 재색상 적용 (테스트용)
  }
  -- Battlefield visual scales
  ui.battle = {
    rosterScale = 1.8, -- scale factor for roster preview size
    unitScale = 2.0,   -- scale factor for ally unit size in battle
    enemyScale = 2.0,  -- scale factor for enemy size in battle
    -- Optional fixed pixel sizes (multiples of 32) to keep units constant across modes
    allySize32 = 64,   -- if set (>0), allies render at this exact size (e.g., 32, 64, 96, 128)
    -- Hit feedback tuning (타격감)
    hitShake = { ampPx = 4, dur = 0.18 },
    hitFlashDur = 0.16,
    hitFlashMaxAlpha = 0.85,
    hitSquash = { dur = 0.18, amt = 0.08 },
    -- Grade-colored sprite glaze overlay (advanced/rare/legendary). 0 = disabled.
    gradeGlazeAlpha = 0.0,
  -- HP 바 세로 위치 미세 조정 (음수면 위로 올림, 양수면 아래로 내림)
  -- renderer에서 ui.battle.hpbarGap 사용. 기본 0 → 그대로, 권장 -6~-10 사이.
  hpbarGap = 5,
  -- Visual desync for attack animations (seconds). Keeps attack speed the same
  -- but shifts the starting phase so units don't swing in perfect unison.
  animDesync = { attackOffsetMax = 0.12 },
    -- Pixel shadow tuning (uniform scale so shadow pixels stay aligned to sprite pixels)
    shadow = {
      widthMul = 0.78,      -- fraction of idle-frame visible width used for shadow width (in sprite pixels)
      minWidthPx = 11,
      maxWidthPx = 30,
  heightRatio = 0.30,   -- slightly taller to keep ends rounded while still flattened
  minHeightPx = 6,
  maxHeightPx = 10,
      yOffsetPx = 4,        -- small upward nudge (less downward offset)
      strength = 0.9,       -- base alpha multiplier
      dyingStrength = 0.35,
      -- Cavalry (기병) 전용 그림자 X 미세 이동 (px). 음수면 왼쪽, 양수면 오른쪽. 0 이면 비활성.
      cavalryOffsetXPx = -2
    },
    -- Paladin/ally ground aura visual (drawn on ground, between shadow and sprite)
    aura = {
      enabled = false,
      -- Horizontal scale multiplier relative to sprite pixel scale (wider than shadow)
      xScaleMul = 2.2,
      -- Vertical scale multiplier; slightly taller while preserving 2.5D feel
      yScaleMul = 1.3,
      -- Tint color for the aura
      color = {0.55, 0.80, 1.0},
      -- Base intensity for the fill (0..1), combined with additive blending
      alpha = 0.45
    },
      -- 글로우의 맥동 속도(Hz). 낮을수록 느리게 숨쉬는 효과
      glowPulseHz = 1.2,
      -- 나타날 때 페이드 시간(초)
      glowFadeInSec = 0.5,
      -- 사라질 때 페이드 시간(초)
      glowFadeOutSec = 0.5,
      -- 반경이 확장되는 데 걸리는 시간(초)
      glowRadiusInSec = 0.5,
      -- 반경이 수축되는 데 걸리는 시간(초)
      glowRadiusOutSec = 0.5,
    -- Dark Harvest VFX theme color (purple, matches Dark Knight sprite accents)
    darkHarvestColor = {0.70, 0.40, 1.00},
    -- Prime Strength beam (공격력 버프 광선) 설정: render.lua 의 drawPrimeStrengthBeam 에서 사용
    primeStrengthBeam = {
      color = {1.0, 0.45, 0.20},         -- 기본 붉은-주황 색상
      alphaBottom = 0.65,                -- 광선 하단 최대 알파 (0~1)
      alphaTop = 0.0,                    -- 광선 상단 알파 (0~1)
      lengthFactor = 0.65,               -- 세로 길이: aSize * lengthFactor
      widthScale = 1.0,                  -- 불투명 폭 계산 후 추가 스케일
      widthPaddingPx = 0,                -- 폭에 추가 픽셀 패딩
      useOpaqueWidth = true,             -- true면 스프라이트 알파를 검사해 실제 불투명 폭 사용
      opaqueAlphaThresh = 0.20,          -- 불투명 판단 알파 임계값(거의 완전 불투명만 인정, 프린지 완전 제외)
      minOpaqueRunY = 6,                 -- 한 컬럼에서 연속 불투명 픽셀 최소 개수(프린지/가는 선 무시)
      additiveBlend = true,              -- true면 add + alphamultiply 블렌드 사용
      enableSparks = true,               -- 내부 상승 스파크 표시 여부
      sparkCount = 4,                    -- 스파크 개수
      sparkColor = {1.0, 0.55, 0.25},    -- 스파크 색상 (광선보다 약간 밝게)
      sparkDirection = 'up',             -- 'down' 기본값, 'up' 이면 아래에서 위로 상승
      -- 정밀 폭 계산 사용: 전체 컬럼 알파를 스캔해 가장자리 투명 패딩 제거
      preciseWidth = true,               -- true면 bounding-box 방식 사용 (실패 시 기존 방식 폴백)
      preciseAlphaThresh = 0.15,         -- bounding-box 용 알파 임계값 (0.1~0.2 권장, 프린지 포함하되 희미한 픽셀 제외)
      widthEdgePadPx = 10,               -- 정밀 폭 결정 후 좌우에서 추가로 덜어낼 패딩 픽셀(좌/우 각각)
      debugWidth = true,                 -- true면 폭 디버그 박스(테두리) 그리기
    },
    -- Background Rainbow effect (spawned on Prism unit)
    rainbowEffect = {
      duration = 9.0,      -- 무지개 전체 지속 시간 (초). 이 값을 키우면 무지개가 머무르는 시간(뜸들이는 시간)이 길어집니다.
      revealDur = 4.5,     -- 무지개가 나타나는 애니메이션 시간 (초)
      hideDur = 4.5,       -- 무지개가 사라지는 애니메이션 시간 (초)
      saturation = 0.90,   -- 무지개 채도 (1.0=기본, 낮출수록 색이 살짝 빠짐)
      yAnchorRatio = 0.85, -- Base Y position as ratio of area height (0.0=top, 1.0=bottom)
      yOffsetPx = -8,       -- Additional vertical offset in pixels (positive = down)
      arcAmpRatio = 0.5,   -- Arc height as ratio of area height
      bandThickness = 3,   -- Thickness of each color band (in source pixels)
      alphaMax = 0.9,      -- Maximum opacity
      scale = 0.9,         -- Horizontal width scale (0.9 = 90% of screen width)
      -- Dissolve / sand edge effect (모래처럼 자연스럽게 흩어지는 끝부분)
      dissolve = {
        zoneWidth = 18,         -- 디졸브 구간 폭 (pixelSize 배수, 끝부분이 흩어지는 영역 너비)
        fallDistance = 12,      -- 떨어지는 픽셀 최대 낙하 거리 (pixelSize 배수)
        perBandJitter = 3,      -- 밴드별 끝부분 오프셋 랜덤 범위 (pixelSize 배수, 들쭉날쭉)
      },
      -- Pixel dust / sparkle at wipe edge (샤랄라 효과)
      dust = {  
        enabled = true,        -- 픽셀 가루 효과 활성화
        particlesPerBand = 20, -- 각 무지개 색상 밴드당 파티클 수
        spreadX = 20,          -- 수평 흩뿌림 범위 (pixelSize 배수)
        spreadY = 10,          -- 수직 흩뿌림 범위 (pixelSize 배수)
        twinkleSpeed = 4.0,    -- 반짝임 속도 (높을수록 빠름)
        sparkles = 6,          -- 십자형 반짝이 개수
        sparkleSpreadX = 24,   -- 반짝이 수평 범위 (pixelSize 배수)
        sparkleSpreadY = 16,   -- 반짝이 수직 범위 (pixelSize 배수)
        sparkleColor = {1.0, 0.9, 0.3},  -- 반짝이 색상 (금빛 노란색)
      },
      -- Bloom effect (은은한 부드러운 불빛 효과)
      bloom = {
        enabled = true,
        layers = 5,           -- 블룸 레이어 수 (높을수록 부드러움)
        alpha = 0.08,          -- 블룸 기초 투명도 (낮을수록 은은함)
        expand = 4.5,          -- 블룸 확산 범위 (pixelSize 배수)
        softness = 2.0,       -- 외곽 감쇄 계수 (높을수록 가장자리가 부드러움)
      },
    },
    -- Subtle Balatro-like rainbow overlay for jackpot (5th-line) ally
    jackpotRainbow = {
      alpha = 0.18,   -- overlay opacity (masked to sprite alpha)
      speed = 1.45,   -- animation speed (cycles/sec)
      scale = 2.0,    -- spatial scale of the rainbow bands
      angleDeg = 30   -- direction of the gradient in degrees
    },
    -- Prismatic foil (iridescent) overlay for jackpot (preferred). If present, renderer uses this.
    jackpotFoil = {
  alpha = 0.22,     -- 투명도를 낮춰 원래 색상 유지
    cycleSec = 1.6,  -- extremely slow full drift cycle for smooth gradient flow
      angleDeg = 20,    -- drift direction in degrees
  scale = 3.0,      -- cycles across the sprite diagonal (1.2~2.0 shows a clear flowing gradient)
      -- Brushed-metal anisotropic grain
      grain = {
        scale = 2.2,    -- grain density (lower to reduce high-frequency shimmer)
        amp = 0.08      -- grain strength (0..1), keep very subtle to avoid flicker
      },
      -- Thin-film interference feel
      film = {
        freq = 2.0,     -- very low to minimize visible oscillation
        amp = 0.06      -- very subtle color shift
      },
  specular = 0.15,  -- 스펙큘러를 높여 반사광이 더 잘 보이게 함
      fresnelPow = 2.0,  -- gentler angle-response
      -- Optional visibility tuning (also used by tooltip as fallback)
      colorGain = 1.10,  -- 밝기를 다시 조금 높임
      saturation = 2.80, -- 채도를 더 높여 색상을 강조
      mixBP = 0.72       -- blend pivot; lower = more deep blues/purples, higher = more brights
    },

    -- Legendary sprite-top warm foil overlay (전설 유닛 전용 필터)
    -- render.lua 의 drawLegendarySpriteEffects + getLegendaryFoilShader 에서 사용.
    legendaryFoil = {
      alpha = 0.15,       -- 기본 투명도 낮춤 (가독성 향상)
      cycleSec = 2.0,     -- 드리프트/스윕 사이클(초)
      angleDeg = 20,
      scale = 2.5,
      grain = { scale = 3.0, amp = 0.20 },
      film = { freq = 2.0, amp = 0.25 },
      specular = 0.35,
      fresnelPow = 2.5,
      colorGain = 1.0,
      saturation = 0.90,
      mixBP = 0.55,

      -- 전설 필터 전체가 '깜빡이는' 효과 (오버레이 알파 펄스)
      pulse = {
        amp = 0.05,       -- 깜빡임 강도 (0..1) - 최대 밝기 추가 감소
        hz = 0.3,         -- 깜빡임 속도(Hz)
        sharpness = 0.3,  -- 높을수록 더 '툭툭' 깜빡
        minMul = 0.60     -- 최소 밝기 배율 (깜빡임 폭을 줄여 더 안정적으로)
      }
    },
    -- Moon rise configuration (judgement wave) - 스케일 적용 후 픽셀 오프셋
    moonRise = {
      sunDropPx = 120,      -- 태양 하강 거리 (패널 높이 대비)
      finalLiftPx = 10,      -- 최종 달 위치 (0 = 배경 원점, 음수=위, 양수=아래)
      extraStartPx = -10,   -- 시작 위치를 더 위로 올림 (음수값)
      riseSpanPx = 80,      -- 상승 거리도 약간 줄임
      strengthEase = 'linear'
    },
    -- Battle-ready icon placement (bottom-right by default)
    readyIcon = {
      padX = 8,  -- px from right
      padY = 30, -- px from bottom (slightly higher on screen)
      anchor = 'bottom-right',
      cooldown = 0.6 -- seconds to wait between manual clicks to prevent double-press
    },
    -- Heart icon placement (top-left by default)
    heartIcon = {
      padX = 30,   -- px from left/right depending on anchor
      padY = 30,   -- px from top/bottom depending on anchor
      anchor = 'top-left',
      -- Integer step-down for HP number pixel scale.
      -- Final HP number scale = max(1, round(unit pixelScale) - hpScaleSub)
      -- e.g., unit pixelScale=2 and hpScaleSub=1 => HP scale=1
      hpScaleSub = 1
    },
    -- Absorb micro-jitter settings (controls tiny vibration during absorb pulse)
    absorbJitter = {
      ampPx = 1,           -- pixels of jitter at the pulse crest (set 0 to disable)
      peakThreshold = 0.94,-- only jitter very near the crest (higher = shorter window)
      axis = 'x',          -- 'x' | 'y' | 'xy' (prefer 'x' for subtler feel)
      -- Fallback for promotion flash (when no pulse exists)
      flashAmpPx = 0,      -- default off to avoid end-heavy shake on promotions
      flashWindow = {0.40, 0.60}, -- apply only in the middle of the flash
      flashTriThreshold = 0.90    -- how close to the middle to allow jitter
    }
    ,
    -- Absorb mode UI styling (border around mainbackgroundpaper when absorbMode is active)
    absorb = {
      -- 흡수 모드 글로우 색상 (HEX 864bc1 고정)
      borderColor = {0.525, 0.294, 0.757, 1.0},
      -- 더 크게 퍼지는 최대 반경 (px)
      glowMaxRadiusPx = 15,
      -- 감쇠 지수 (낮출수록 멀리까지 잔광 유지)
      glowFalloff = 1.0,
      -- 기본 글로우 밝기 (최종 펄스에 곱해짐)
      glowAlpha = 0.90,
      -- 내부 보라 틴트 강도 (과하면 낮추세요)
      innerTintAlpha = 0.25,
      -- 글로우 맥동 속도(Hz) — 낮출수록 더 느리게 숨쉬는 효과
      glowPulseHz = 0.6,
      -- Alpha threshold for edge detection
      outlineAlphaThreshold = 0.01
    }
    ,
    -- 전투 시작 후 적 스폰까지 지연 시간 (초)
    enemySpawnDelay = 1.0,            -- 일반 웨이브 기본값 (즉시)
    judgementEnemySpawnDelay = 0.0,   -- 심판 웨이브 기본값 (페이드인 완료 후 추가 대기)
    -- 적을 화면 오른쪽 밖에서 등장시켜 걸어오게 하는 설정
    enemyOffscreenSpawn = {
      enabled = true,      -- true면 적을 전장 밖(오른쪽)에서 스폰하여 자연스럽게 진입
      offsetPx = 30,       -- 전장의 오른쪽 경계(area.x+area.w)로부터 얼마나 더 바깥에서 시작할지 기본 오프셋
      variancePx = 24      -- 추가 랜덤 범위 (0이면 모두 동일 위치). 너무 크면 순간 배치가 퍼져 보일 수 있음
    },
    -- 아군이 적을 인식(타겟팅/접근)하기 시작하는 X 경계 값 설정
    -- 적 x <= detectX 일 때만 pickTargetForAlly에 포함됨. (적이 경계선 안으로 충분히 들어왔을 때 전투 시작 느낌)
    -- 우선 순위: enemyDetectXPx (절대 픽셀) > enemyDetectXFrac (전장 너비 비율) > 자동 (0.7 비율)
  enemyDetectXPx = nil,        -- 공통 경계 (절대 픽셀). 설정되면 모든 유닛이 이 값을 사용
  enemyDetectXFrac = 0.80,     -- 공통 경계 (전장 너비 비율). enemyDetectXPx가 nil일 때 사용
  -- Front / Back line 분리 감지 경계 (우선 순위: front/back XPx > front/back Frac > 공통 > 기본 0.70)
  -- 예: 앞라인 근접이 적을 더 빨리 받아치게 하려면 front를 더 오른쪽(큰 픽셀)으로, 뒤라인 원거리 지원은 조금 늦게 킬 수 있게 back을 더 왼쪽(작은 픽셀)
  }
  -- Warlord attack effect position offset (applies to 'WarlordAttackEffect' projectile)
  -- Adjust pixels relative to the projectile spawn point; positive x moves right, positive y moves down.
  ui.battle.warlordEffectOffset = { x = 0, y = 15 }
  -- Tooltip-specific tuning
  ui.tooltip = ui.tooltip or {}
  -- Stronger prism foil on tiny title icons for clear visibility
  -- This is the single authoritative block for tooltip icon foil tuning.
  -- Edit these values to adjust how the prism looks on the tooltip title icon.
  ui.tooltip.iconFoil = {
    alpha = 0.70,    -- overlay opacity (0..1)
    cycleSec = 3.2,  -- drift speed (seconds per full cycle)
    angleDeg = 20,   -- direction of drift
    scale = 0.5,     -- spatial scale of the foil pattern
    grain = { scale = 2.0, amp = 0.04 },
    film  = { freq = 2.0, amp = 0.10 },
    specular = 0.04,
    fresnelPow = 2.0,
    -- Icon-specific visibility boosters used by the tooltip shader
    colorGain = 1.35,  -- 1.0 = no change; higher = brighter colors
    saturation = 1.35, -- 1.0 = original saturation; >1 = more vivid
    mixBP = 0.72       -- blend pivot; lower = more deep blues/purples, higher = more brights
  }
  -- Expose a runtime-safe config alias so game code can attach the Tooltip object to ui.tooltip
  -- without clobbering these settings. Tooltip code will read from ui.tooltipCfg first.
  ui.tooltipCfg = { iconFoil = ui.tooltip.iconFoil }
  -- 공용 둥근 모서리(px) 설정 (툴팁/웨이브 라벨 등에서 재사용)
  -- tooltip.lua 내부 기본값 RADIUS=3 과 별도로 외부에서 통일감을 줄 때 사용
  ui.tooltip.cornerRadiusPx = ui.tooltip.cornerRadiusPx or 6

  -- Sudden-death (judgement/boss) alert banner (slides like unit info overlay)
  ui.suddenDeathAlert = ui.suddenDeathAlert or {}
  ui.suddenDeathAlert.enabled = (ui.suddenDeathAlert.enabled ~= false)
  -- Match unit info overlay motion by default
  ui.suddenDeathAlert.spring = ui.suddenDeathAlert.spring or (ui.infoOverlay and ui.infoOverlay.spring) or {
    k = 90,
    damping = 14,
    maxVel = 2000
  }
  ui.suddenDeathAlert.visibleY = (ui.suddenDeathAlert.visibleY ~= nil) and ui.suddenDeathAlert.visibleY
      or ((ui.infoOverlay and ui.infoOverlay.visibleY) or 0)
  ui.suddenDeathAlert.hiddenY = (ui.suddenDeathAlert.hiddenY ~= nil) and ui.suddenDeathAlert.hiddenY
      or ((ui.infoOverlay and ui.infoOverlay.hiddenY) or -((ui.virtual and ui.virtual.H) or 128))
  -- Keep it longer on screen
  ui.suddenDeathAlert.holdSec = ui.suddenDeathAlert.holdSec or 4.0
  -- Draw rope like the info overlay
  ui.suddenDeathAlert.ropeEnabled = (ui.suddenDeathAlert.ropeEnabled ~= false)
  ui.suddenDeathAlert.ropeYOffsetPx = (ui.suddenDeathAlert.ropeYOffsetPx ~= nil) and ui.suddenDeathAlert.ropeYOffsetPx
      or (((ui.infoOverlay and ui.infoOverlay.ropeYOffsetPx) or 0) - 10)

  -- Text / icon layout (all values are pixel offsets in virtual coordinates)
  ui.suddenDeathAlert.text = ui.suddenDeathAlert.text or {}
  ui.suddenDeathAlert.text.scale = ui.suddenDeathAlert.text.scale or 1
  ui.suddenDeathAlert.text.integerScale = (ui.suddenDeathAlert.text.integerScale ~= false)
  ui.suddenDeathAlert.text.titleX = ui.suddenDeathAlert.text.titleX or 474
  ui.suddenDeathAlert.text.titleY = ui.suddenDeathAlert.text.titleY or 68
  -- Colors (tuned to look good on the dark banner background #3e3546)
  ui.suddenDeathAlert.text.colors = ui.suddenDeathAlert.text.colors or {
    -- Default text color for non-emphasis parts
    base = { 0.95, 0.95, 0.97, 1.0 },
    -- Title keyword colors
    judge = { 0.98, 0.84, 0.55, 1.0 }, -- warm sand
    boss  = { 0.96, 0.58, 0.64, 1.0 }, -- rose
    -- Blink color for the number
    numberBlink = { 0.95, 0.22, 0.26, 1.0 },
    -- Label color for "전력차"
    powerGap = { 0.62, 0.88, 0.80, 1.0 },
  }

  -- Blink the remaining-wave number in the title ("심판 까지 N 남음")
  ui.suddenDeathAlert.text.titleNumberBlink = ui.suddenDeathAlert.text.titleNumberBlink or {
    enabled = true,
    freqHz = 3.0,      -- blink speed
    square = true      -- true = on/off blink, false = smooth pulse (smooth = sin lerp between base and blink)
  }
  ui.suddenDeathAlert.text.dangerX = ui.suddenDeathAlert.text.dangerX or 474
  ui.suddenDeathAlert.text.dangerY = ui.suddenDeathAlert.text.dangerY or 92
  -- Fine Y offset for the '전력차' label only (negative = up)
  ui.suddenDeathAlert.text.dangerLabelYOffsetPx = ui.suddenDeathAlert.text.dangerLabelYOffsetPx or -2
  -- Per-language X offsets (px) for title and power-gap label (applied on top of titleX/dangerX)
  -- Negative = move left, Positive = move right
  ui.suddenDeathAlert.text.titleXOffsetEn  = ui.suddenDeathAlert.text.titleXOffsetEn  or -2
  ui.suddenDeathAlert.text.dangerXOffsetEn = ui.suddenDeathAlert.text.dangerXOffsetEn or -4
  ui.suddenDeathAlert.text.iconStartGapPx = ui.suddenDeathAlert.text.iconStartGapPx or 4
  ui.suddenDeathAlert.text.iconScale = ui.suddenDeathAlert.text.iconScale or 1
  ui.suddenDeathAlert.text.iconGapPx = ui.suddenDeathAlert.text.iconGapPx or 2

  -- "심판 까지 N 남음" 텍스트 (슬라이드 정보창과 무관, 문구 전체의 좌표만 조정)
  -- NOTE: 기존 설정(`judgementWavesLeftHud`)이 있으면 그대로 재사용해 하위호환.
  ui.judgementCountdownText = ui.judgementCountdownText or ui.judgementWavesLeftHud or {}
  ui.judgementCountdownText.enabled = (ui.judgementCountdownText.enabled ~= false)
  ui.judgementCountdownText.x = (ui.judgementCountdownText.x ~= nil) and ui.judgementCountdownText.x or 472
  ui.judgementCountdownText.y = (ui.judgementCountdownText.y ~= nil) and ui.judgementCountdownText.y or 10
  ui.judgementCountdownText.scale = ui.judgementCountdownText.scale or 1
  ui.judgementCountdownText.integerScale = (ui.judgementCountdownText.integerScale ~= false)
  -- Prefix icon (battle_small/boss_small). iconScale is applied on top of text scale.
  ui.judgementCountdownText.iconScale = ui.judgementCountdownText.iconScale or 1
  -- iconGapPx: "<아이콘> 까지 N 남음"일 때 간격
  ui.judgementCountdownText.iconGapPx = (ui.judgementCountdownText.iconGapPx ~= nil) and ui.judgementCountdownText.iconGapPx or 2
  -- inWaveIconGapPx: "<아이콘> 현재 웨이브"일 때만 간격
  ui.judgementCountdownText.inWaveIconGapPx = (ui.judgementCountdownText.inWaveIconGapPx ~= nil) and
      ui.judgementCountdownText.inWaveIconGapPx or 6
  -- When currently in judgement/boss wave battle, show this text instead of "까지 N 남음"
  ui.judgementCountdownText.inWaveText = ui.judgementCountdownText.inWaveText or '현재 웨이브'
  -- Keep this short to match the Korean string width better.
  ui.judgementCountdownText.inWaveTextEn = ui.judgementCountdownText.inWaveTextEn or 'In progress'
  ui.judgementCountdownText.colors = ui.judgementCountdownText.colors or {
    base = { 0.95, 0.95, 0.97, 1.0 },
    judge = { 0.98, 0.84, 0.55, 1.0 },
    numberBlink = { 0.95, 0.22, 0.26, 1.0 },
  }
  -- 2나 1 남았을 때만 숫자 깜빡임
  ui.judgementCountdownText.blink = ui.judgementCountdownText.blink or {
    enabled = true,
    min = 1,
    max = 2,
    freqHz = 3.0,
    square = true,
  }

  -- Common padding (px) for lightweight tooltip panels (applies to book probability tooltip, etc.)
  ui.tooltip.padPx = ui.tooltip.padPx or math.floor(6 * ui.scale)

  -- Unit spawn banner (name / [grade] / probability) shown when battlefield:spawn() runs
  -- Position can be tuned here.
  -- anchor:
  --   'cursor' => follows the in-game cursor (virtual coords)
  --   'fixed'  => uses x/y
  --   'battlefield_top' => centered at top of battlefield
  ui.unitSpawnBanner = ui.unitSpawnBanner or {
    anchor = 'battlefield_top',
    offsetX = 0,
    offsetY = 60,
    x = 16,
    y = 16,
    gapPx = 6,
    scale = 1.0,
    text1Scale = 1.0,
    text2Scale = 0.90,
    textOffsetX = 0,
    textOffsetY = 1,
    singleLine = false
  }
  ui.victorySprite = ui.victorySprite or {
    offsetX = 0,
    offsetY = 100,
    scale = 2.0,
    dur = 3.0
  }
  ui.defeatSprite = ui.defeatSprite or {
    offsetX = 0,
    offsetY = 100,
    scale = 2.0,
    dur = 3.0
  }
  -- Upgrade Scene Tooltip Configuration
  ui.upgrade = ui.upgrade or {}
  ui.upgrade.tooltip = {
      nameOffsetY = 0,
      descOffsetY = 0,
      statOffsetY = 0.7,
      costOffsetY = 0,
      costTextOffsetY = -1
  }

  -- Class selection card UI
  ui.classCard = {
    font = ui.fontClassCard,
    -- Multiplier for description line spacing; 1.0 = no extra gap
    descLineSpacing = 1.45,
    -- Extra side padding specifically for the skill description text (narrows text column)
    descSidePadPx = -2,
    -- Additional right shift for description text block (title stays put)
    descTextOffsetX = 5,
  -- Additional right shift for the skill title only
  titleOffsetX = 8,
  -- Vertical offsets (down is positive)
  titleOffsetY = 6,   -- extra Y offset for the skill title
  descOffsetY = 14,    -- extra Y offset for the skill description block
    -- Horizontal gap between cards as a fraction of card width
    gapMul = 0.20,
    -- Appear animation when the modal opens: cards rise from below in sequence
    appear = {
      offsetPx = 24,  -- how many pixels below the final position to start
      dur = 0.40,     -- faster rise duration per card (seconds)
      delay = 0.40    -- shorter delay between left, middle, right (seconds)
    },
    -- Overlay mask for class selection: leave a top-left cutout undimmed
    overlayMask = {
      holeFracW = 0.053, -- fraction of screen width for the cutout
      holeFracH = 0.075, -- fraction of screen height for the cutout
      padPx = 0        -- extra pixels to expand the cutout (positive enlarges)
    },
    hover = {
      liftPx = 6,
      -- Shrink the enter hitbox by this many pixels on all sides to avoid edge flicker
      insetEnterPx = 6,
      -- Keep hover active until the cursor exits this many pixels beyond the card rect
      leaveExpandPx = 2
    },
    -- Press feedback on click (similar to main menu buttons)
    press = {
      scale = 0.94,
      dur = 0.12
    },
    -- Resolve animation tuning (when a class is chosen)
    resolve = {
      outDurMul = 0.45,
      outTotalMul = 0.45,
      moveDur = 0.35,
      -- Extra punch scale tuning (bigger zoom then slam)
      preScaleAdd = 0.28,  -- anticipation grow: 1.0 -> 1.28
      slamMinScale = 0.75, -- tight slam shrink at impact
      slamMaxScale = 1.30, -- bounce back peak after slam
      settleScale = 0.95,  -- slight settle before returning to 1.0
      -- Nudge the chosen card closer to the center (negative = up)
      targetOffsetX = 0,
      targetOffsetY = 0
    },
    -- Tooltip behavior for class selection previews
    tooltip = {
      -- Consistent gap from mouse to tooltip edge regardless of flip
      gap = 6,
      -- Optional bias for preferred orientation (kept for future tuning)
      followOffsetX = 9,   -- positive biases to the right, negative biases left
      followOffsetY = -4   -- negative biases above, positive biases below
    },
    -- Vertical nudge for the unit sprite inside the card (negative = move up)
    iconOffsetY = -40,
    -- Vertical nudge for the unit name text (negative = move up)
    nameOffsetY = -11.5,
    -- Stat text layout (class selection cards)
    statOffsetX = 3,        -- horizontal shift for stat lines (px)
    statOffsetY = 13,        -- vertical shift for stat lines (px)
    statLabelColor = {0.33, 0.28, 0.22, 1}, -- label color (e.g., "HP:")
    statValueColor = {0.10, 0.10, 0.10, 1}, -- current value color
    statDeltaColor = {0.08, 0.55, 0.22, 1}, -- delta color (darker green for contrast)
    -- Rightmost card content fine-tune: shift sprite and name slightly right
    rightCardNudgeX = 3,
    -- Also allow per-card nudges for left and middle cards
    leftCardNudgeX = 2,
    middleCardNudgeX = 2,
    -- Random option icon size (logic pixels, scaled by ui.scale)
    randomOptionIconSizePx = 32,
    randomOptionIconOffsetX = -55,
    randomOptionIconOffsetY = 158,
    randomOptionTooltipOffsetY = 2.5,
    randomOptionTooltipWidth = 120,
    classSkillTooltipOffsetY = 8,
    classSkillTooltipWidth = 160,
    skillFrame = {
      enabled = true,
      rightInsetPx = -40,
      topOffsetPx = 20,
      offsetX = 0,
      offsetY = 0,
      scale = 1,
      hoverShiftLeftPx = 4,
      hoverLerpIn = 28,
      hoverLerpOut = 20,
      iconInsetPx = 4,
      iconOffsetX = -2,
      iconOffsetY = -1,
    }
  }
  -- Class title overlay text (drawn on top of classtitle.png sprite)
  ui.classTitleText = {
    text = '클래스 승급',   -- displayed string
    offsetX = 0,            -- horizontal shift inside detected alpha bounds (px)
    offsetY = -6.5,            -- vertical shift inside bounds (px)
    insetPx = 0,            -- shrink bounds on all sides before centering (px)
    maxWidthPadPx = 8,      -- padding left+right when auto-fitting width
    scaleOverride = nil,    -- if set (number), use this scale instead of auto-fit
    align = 'center',       -- 'center' | 'left' | 'right'
    baselineShiftPx = 0,    -- shift final Y after centering (positive = down)
    color = {1,1,1,1},
    outline = {
      color = {0,0,0,1},    -- outline color
      thicknessPx = 1,       -- pixel offset for outline strokes
      passes = 4,            -- 4=NES style (L,R,U,D). Set 8 for diagonals too.
      diagonal = false       -- true to also draw diagonal outline strokes
    }
  }
  -- Base HP digits on heart overlay (full-screen)
  ui.heartNumber = {
    -- Position relative to screen origin (top-left) before heartAnimY offset is applied
    -- Slightly more to the right as requested
    x = math.floor(ui.virtual.W * 0.90),
    y = math.floor(ui.virtual.H * 0.22),
    -- Additional fine offsets in pixels
    offsetX = -258,
    offsetY = -69,
    align = 'center',    -- 'left' | 'center' | 'right'
    targetH = 8,         -- desired pixel height for the number (applies to sprite digits or font)
    integerScale = true, -- quantize scale to integer for crisp pixels
    -- (신규) 폰트로 그리기 사용 여부. true면 스프라이트 대신 폰트를 사용합니다.
    useFont = true,
    -- (신규) 폰트 색상 (hex FF8585 ~= {1.0, 0.5216, 0.5216, 1})
    color = {1.0, 0.5215686275, 0.5215686275, 1.0},
    -- (신규) 명시적 폰트 지정 (nil이면 전역 ui.font 사용)
    font = nil
  }
  -- Heart overlay shake when BaseHP decreases (horizontal jiggle)
  ui.heartShake = {
    ampPx = 2,    -- maximum horizontal amplitude in pixels
    dur = 0.22,   -- duration in seconds
    freq = 20     -- oscillations per second
  }
  -- Heart idle vertical bobbing (applies when heart intro drop/bounce is finished)
  ui.heartIdle = {
    ampPx = 2,    -- vertical amplitude in pixels (slightly stronger)
    freq = 0.6    -- cycles per second (slow, floaty)
  }
  -- Heart overlay (full-screen heart.png and heartrope.png) static 
  ui.heartOverlay = {
    -- Negative moves up; adjust as needed
    yOffsetPx = -14,
    xOffsetPx = 0
  }
  -- Money (coins) display position relative to slot panel top-right, then sticky to slotbackground
  ui.moneyDisplay = {
    enabled = false, -- Disabled on slot machine
    -- Fine-tune where the coin amount text sits on top of moneybackground art
    -- These offsets are applied from the slot panel's top-right corner
    offsetX = -50,  -- negative = move left from slot panel right edge
    offsetY = -24,   -- positive = move down from slotd panel top
    align = 'right' -- alignment of the text box relative to computed (x,y)
  }
  -- (New) Gold display on top of maxunit overlay
  ui.goldDisplay = {
    enabled = true,
    x = 288, -- Left of maxunit/jungsu
    y = 10,
    align = 'right',
    scale = 1,
    integerScale = true,
    -- Color #d7b46a (matching coinColor in main.lua)
    color = {0.8431372549, 0.7058823529, 0.4156862745, 1.0},
    font = nil -- Will use same font as maxunit/jungsu
  }
  -- Item inventory panel layout (purchased relic display under paperfront)
  ui.itemInventory = {
    panel = {
      -- Anchor purchased item panels to the battlefield bottom-left
      anchor = 'battlefield-bottom-left',
      offsetX = 5,         -- pixels right from battlefield left edge
      offsetY = -55,         -- pixels up from battlefield bottom edge
      gapX = 0,           -- horizontal gap between panels
      scale = 1,           -- draw scale for panel/shadow
      shadowOffsetX = 0,
      shadowOffsetY = 4,
          -- (신규) itempanelcooltime.png 세로 위치 미세 조정 (px, +이면 아래로, -이면 위로)
          cooltimeOffsetY = 13,
      -- Drop animation (on first appearance per item)
      dropStartOffsetPx = -50,  -- start slightly above final by default (negative = above)
      dropEndOffsetPx   = 0,    -- settle offset relative to baseY (0 = at base)
      dropDur           = 0.70, -- seconds
      -- Click pop animation (on click of a purchased item panel)
      -- Panel jumps up quickly then settles back slightly to original.
      clickPop = {
        upPx = 10,        -- how many pixels upward at peak (negative applied internally)
        upDurSec = 0.16,  -- time to reach peak (faster = snappier)
        downDurSec = 0.16 -- time to settle back to 0
      },
      -- Cooldown overlay settings (dark mask that recedes downward over time)
      cooldown = {
        durSec = 3.0,              -- total cooldown time in seconds
        alpha = 0.45,              -- darkness alpha for base mask (0..1)
        color = {0,0,0,1},         -- overlay tint (usually black)
        progressAlpha = 0.35,      -- fill (remaining cooldown) alpha (slightly transparent)
        progressColor = {0,0,0,1}  -- fill color (matches tint; customize if needed)
      },
      -- Shadow tuning
      shadow = {
        -- Greyout brightness multiplier for shadow when panel is greyed (0=black,1=normal)
        greyoutBrightness = 0.7
      },
      -- Hover animation (pixel-accurate)
      hoverDownPx   = 3,   -- how many pixels to move down on hover (normal)
      hoverUpOnCooldownPx = 4, -- when panel is cooling down, move UP by this many pixels on hover
      hoverInRate   = 12,  -- u increase per second when hovered
      hoverOutRate  = 10   -- u decrease per second when not hovered
    },
    icon = {
      center = true,    -- center icon on panel
      offsetX = 0,      -- fine offset
      offsetY = 13,
      scale = 1         -- icon scale relative to source
    }
  }
  -- Remaining free spins display (rendered on top of slotleftbackground, sticky with slot bg)
  ui.spinCountDisplay = {
    -- Anchor from the slot panel's top-left corner, then add sticky offsets
    offsetX = 28,   -- inside the slot area by default (easier to see)
    offsetY = -24,    -- slightly below the top of the slot panel 
    align = 'right', -- left-align digits starting at computed (x,y)
    targetH = 8     -- desired pixel height for the pink number font
  }
  -- Current spin price display (below the slot machine, centered). Uses coinfont (sprite digits).
  ui.spinPriceDisplay = {
    -- Anchor at the slot panel bottom-center, then apply sticky offsets like other slot UI
    offsetX = -21,     -- horizontal fine-tune from bottom-center (px)
    offsetY = -191,     -- vertical gap below the slot panel (px). Increase to move further down
    align = 'center',-- 'left' | 'center' | 'right' alignment relative to the anchor X
    targetH = 8      -- desired pixel height for the number sprites
  }
  -- Slot book icons overlay (book + shadow), positioned near the top-right of the slot machine
  ui.slotBookIcon = {
    enabled = true,
    -- Anchor is the slot panel top-right; offsets are in screen pixels
    offsetX = -61,     -- +x moves right, -x moves left
    offsetY = -2,    -- positive moves down (inside the slot), negative moves above
    scale = 1.0,     -- additional draw scale for the book icons
    -- Hover outline thickness around book.png in SCREEN pixels
    outlineRadiusPx = 3,
    -- Probability tooltip tuning (optional overrides)
    -- Extra top/bottom padding inside the tooltip box
    tooltipPadTopPx = math.floor(3 * ui.scale),
    tooltipPadBottomPx = math.floor(3 * ui.scale),
    -- Extra left/right padding inside the tooltip box
    tooltipPadLeftPx = math.floor(3 * ui.scale),
    tooltipPadRightPx = math.floor(3 * ui.scale),
    -- Placement tuning
    -- Gap from the book icon to the tooltip box (along the placement direction)
    tooltipGapPx = math.floor(6 * ui.scale),
    -- Fine position offsets applied after anchoring and clamping
    tooltipOffsetX = 0,
    tooltipOffsetY = -5,
  -- Vertical gap between rows in the probability list
  tooltipRowGapPx = math.floor(6 * ui.scale),
    -- Gap between icon and percentage text
    tooltipIconGapPx = math.floor(8 * ui.scale)
  }
  -- Spinstick placement (relative to slot panel; sticks with slot background motion)
  ui.spinstick = {
    -- Base anchor: right edge of the slot panel (x) and top of the slot panel (y)
    -- Positive offsetX pushes further to the right; negative moves into the panel
    offsetX = -40,
    -- Positive offsetY moves down from the top of the slot panel
    offsetY = 6,
    -- Expand the interactive hit area around the stick sprite (pixels on each side).
    -- Set either hitExpandPx for uniform padding, or hitExpandX/Y for axis-specific padding.
    hitExpandPx = 2,
    hitExpandX = nil,
    hitExpandY = -26,
    -- Positional offset for the expanded hit rectangle relative to the sprite's top-left.
    -- This does NOT move the sprite; only shifts the clickable area. Useful for fine tuning.
    hitOffsetX = -3,
    hitOffsetY = -15,
    -- Spinstick one-shot animation speed (seconds per frame). Higher = slower.
    animSpeedSecPerFrame = 0.08
  }
  -- Sandbox: next-spin winning-lines control placement (slot panel side)
  -- Adjust these offsets to move the entire control row (label + [-] value [+]).
  -- Units are virtual screen pixels.
  ui.sandboxNextLines = {
    offsetX = 0,                -- horizontal shift from default anchor
    offsetY = 160,                -- vertical shift from default anchor
    -- Vertical fine-tune for label and controls. If controlsDY is nil, it follows labelDY
    labelDY = math.floor(6 * ui.scale),
    controlsDY = nil,
    -- Optional size/gap overrides (pixels). If nil, sensible defaults are used.
    btnW = nil,
    btnH = nil,
    gap = nil
  }
  -- Sandbox: add 정수 control (slot side)
  ui.sandboxJungsu = {
    -- Positioned near next-lines by default; tune if overlapping
    offsetX = 10,
    offsetY = -70,
    -- Control sizes
    btnW = nil,   -- falls back to next-lines sizes if nil
    btnH = nil,
    gap = nil,
    -- Optional: label and add button widths
    addW = nil,
    addH = nil
  }
  -- Sandbox: quick core equip control (battlefield side)
  ui.sandboxCoreEquip = {
    -- Position the row just below the battlefield panel
    offsetX = 0,      -- horizontal shift from battlefield left edge
    offsetY = 8,      -- pixels below the battlefield bottom
    -- Sizes for small [-] and [+] buttons
    btnW = math.floor(14 * ui.scale),
    btnH = math.floor(10 * ui.scale),
    gap = math.floor(4 * ui.scale),
    -- Width of the '장착' button
    equipW = math.floor(40 * ui.scale),
    equipH = math.floor(12 * ui.scale),
    -- Label vertical offsets
    labelDY = math.floor(6 * ui.scale),
    controlsDY = nil
  }
  -- Fireman overlay configuration (sprite drawn above fireman background)
  ui.fireman = {
    -- Integer pixel scale step for the 20x20 frames (2 = 40x40 on screen)
    scaleStep = 2,
    -- Anchor relative to the battlefield panel; we place near bottom-left by default
    anchor = 'battlefield-bottom-left',
    offsetX = 16,   -- pixels to the right from battlefield left edge
    offsetY = -200   -- pixels upward from battlefield bottom edge
  }
  -- DPS button is attached to the left edge of the DPS window like a sliding tab.
  -- Closed: only the button tab remains visible at the right edge.
  -- Open: the button moves with dpswindow.png and stays attached to the panel.
  ui.dpsButton = {
    scaleStep = 1,
    pressDur = 0.12,
    attachToWindow = true,
    panelLeftX = 493,
    panelAttachX = nil, -- nil = panelLeftX - button width
    alignRight = true,
    followFiremanY = true,
    offsetX = 6.5,
    offsetY = 0,
    shadowOffsetX = 0,
    shadowOffsetY = 0,
    hover = true,
    outlineColor = {237/255, 230/255, 243/255, 1.0},
    outlineRadiusPx = 2,
    outlineThreshold = 0.5,
  }
  -- Battle fast-forward button position (battlefield top-right base anchor)
  ui.fastForwardButton = {
    offsetX = -8, -- +right / -left from default anchor
    offsetY = 18, -- +down / -up from default anchor
    pressDur = 0.10, -- pressed frame hold time before settling to target state
  }
  ui.dpsWindow = {
    slideDur = 0.52,
    ease = 'outCubic',
    offsetX = 0,
    offsetY = 0,
    alpha = 1.0,
    title = {
      textKey = 'dps_window_title',
      text = '지난 전투 피해량',
      x = 510,
      y = 19,
      scale = 1.5,
      highRes = true,
      color = {1.0, 0.9, 0.5, 1.0},
    },
    emptyText = {
      textKey = 'dps_window_empty',
      text = '전투 기록 없음',
      -- DPS window 기준 중앙 좌표. x/y를 조정하면 문구 위치가 이동합니다.
      x = 573,
      y = 126,
      highRes = true,
    },
    slotList = {
      x = 507,
      y = 48,
      scale = 2,
      gap = -2,
      gradePalette = {
        enabled = true,
        threshold = 0.05,
        -- dpsslot.png source pixels recolored with the same palette as imprint slot borders.
        source = {
          {98/255, 85/255, 101/255}, -- #625565
          {46/255, 34/255, 47/255},  -- #2e222f
          {62/255, 53/255, 70/255},  -- #3e3546
        },
        advanced = {
          swaps = {
            { to = {106/255, 140/255, 114/255} }, -- #6a8c72
            { to = {45/255, 61/255, 49/255} },    -- #2d3d31
            { to = {66/255, 92/255, 73/255} },     -- #425c49
          },
        },
        rare = {
          swaps = {
            { to = {92/255, 116/255, 146/255} }, -- #5c7492
            { to = {35/255, 45/255, 61/255} },   -- #232d3d
            { to = {53/255, 75/255, 107/255} },  -- #354b6b
          },
        },
        legendary = {
          swaps = {
            { to = {160/255, 135/255, 90/255} }, -- #a0875a
            { to = {55/255, 42/255, 30/255} },   -- #372a1e
            { to = {110/255, 85/255, 50/255} },  -- #6e5532
          },
        },
        prism = {
          foil = true,
        },
        normal = { enabled = false },
      },
      viewH = 172,
      scrollSpeed = 18,
      wheelW = 131,
      damageBarX = 32,
      damageBarW = 88,
      damageBarH = 6,
      damageBarOffsetY = 15,
      damageBarShadowBottomPx = 2.3,
      damageBarShadowLeftPx = 2.3,
      skillDamageColor = {0x4A/255, 0x8F/255, 0xE7/255, 1},
      damageTextOffsetX = 0,
      damageTextOffsetY = 12,
      portraitX = 6,
      portraitY = 6,
      portraitScale = 2,
      scrollbarX = 634,
      scrollbarY = 48,
      scrollbarW = 2,
      scrollbarH = 172,
      scrollbarTrackColor = {0x2F/255, 0x29/255, 0x38/255, 0.9},
      scrollbarColor = {0x73/255, 0x68/255, 0x7F/255, 0.95},
    },
  }
  do
    local fs = love and love.filesystem
    if fs and fs.getInfo and fs.load and fs.getInfo('dps_scroll_tuning.lua') then
      local okLoad, chunk = pcall(fs.load, 'dps_scroll_tuning.lua')
      if okLoad and chunk then
        local okRun, saved = pcall(chunk)
        if okRun and type(saved) == 'table' and type(saved.slotList) == 'table' then
          local dst = ui.dpsWindow.slotList
          local src = saved.slotList
          local keys = {
            'x', 'y', 'viewH', 'wheelW',
            'scrollbarX', 'scrollbarY', 'scrollbarH'
          }
          for _, k in ipairs(keys) do
            if type(src[k]) == 'number' then dst[k] = src[k] end
          end
        end
      end
    end
  end
  local function applyCreditsScrollTuning(target)
    if not target then return end
    local function loadTuningChunk()
      local fs = love and love.filesystem
      if fs and fs.getInfo
          and (fs.getInfo('release.flag', 'file') or fs.getInfo('build_release.flag', 'file')) then
        return nil
      end
      if fs and fs.getInfo and fs.load and fs.getInfo('credits_scroll_tuning.lua') then
        local okLoad, chunk = pcall(fs.load, 'credits_scroll_tuning.lua')
        if okLoad and chunk then return chunk end
      end
      local candidates = {}
      local appdata = os and os.getenv and os.getenv('APPDATA') or nil
      if appdata and appdata ~= '' then
        candidates[#candidates + 1] = appdata .. '\\LOVE\\slotbound\\credits_scroll_tuning.lua'
        candidates[#candidates + 1] = appdata .. '\\LOVE\\SlotBound\\credits_scroll_tuning.lua'
      end
      local userProfile = os and os.getenv and os.getenv('USERPROFILE') or nil
      if userProfile and userProfile ~= '' then
        candidates[#candidates + 1] = userProfile .. '\\Documents\\SlotBound\\credits_scroll_tuning.lua'
        candidates[#candidates + 1] = userProfile .. '\\문서\\SlotBound\\credits_scroll_tuning.lua'
      end
      for _, path in ipairs(candidates) do
        local f = io and io.open and io.open(path, 'rb') or nil
        if f then
          local content = f:read('*all')
          f:close()
          if content and content ~= '' then
            local chunk = loadstring(content)
            if chunk then return chunk end
          end
        end
      end
      return nil
    end
    local chunk = loadTuningChunk()
    if not chunk then return end
    local okRun, saved = pcall(chunk)
    if not (okRun and type(saved) == 'table') then return end
    local src = saved.creditsText or saved
    if type(src) ~= 'table' then return end
    if type(src.scrollArea) == 'table' then
      target.scrollArea = target.scrollArea or {}
      for _, k in ipairs({ 'x', 'y', 'w', 'h' }) do
        if type(src.scrollArea[k]) == 'number' then
          target.scrollArea[k] = src.scrollArea[k]
        end
      end
    end
    -- Saved F2 tuning only applies the scroll box placement.
    -- Title offsets, timing, spacing, and font sizes stay controlled by config.lua.
  end
  -- Pause option window overlay (optionwindow.png + optionwindowrope.png)
  -- Hidden above the screen by default; toggled by ESC to slide with spring + gentle bounce.
  ui.pauseOverlay = {
    hiddenY = -ui.virtual.H,
    visibleY = 0,
    spring = {
      k = 90,
      damping = 14,
      maxVel = 2000
    },
    -- Delay before switching from pause view to settings mode after clicking the option button
    settingsDelaySec = 0.35,
    snapEps = 0.5,
    -- Pause title text drawn on pausebackground (centered on the sprite)
    pauseTitle = {
      enabled = true,
      text = 'menu_pause',
      color = {46/255, 34/255, 47/255, 1.0},
      scale = 1.0,         -- text scale (bitmap font integer scale recommended)
      yFrac = 0.22,        -- baseline as fraction of pausebackground height
      offsetX = 106,         -- fine-tune X
      offsetY = 15,         -- fine-tune Y
      align = 'center'     -- 'center' or 'left'
    },
    -- Optional pause background drawn ABOVE optionwindow and synced with overlay Y
    pauseBackground = {
      enabled = true,
      offsetX = -20,
      offsetY = 0,
      scale = 1.0
    },
    -- Optional playtime background drawn ABOVE optionwindow and synced with overlay Y
    playtimeBackground = {
      enabled = true,
      offsetX = 0,
      offsetY = 0,
      scale = 1.0
    },
    -- Optional settings-mode paper background drawn ABOVE optionwindow and synced with overlay Y
    optionPaperBackground = {
      enabled = true,
      offsetX = 0,
      offsetY = 0,
      scale = 1.0,

      -- Settings widgets layout inside the paper (applies to BOTH main-menu settings and in-game settings)
      -- Tuning tips:
      -- - Move everything down: increase padY or extraTop
      -- - Make the widgets narrower: increase padX, or set widthPx
      -- - Fine shift: use offsetX/offsetY
      content = {
        padX = 72,       -- left/right inner padding inside the paper
        padY = 48,       -- top/bottom inner padding inside the paper
        extraTop = 16,   -- additional downward shift for the list
        offsetX = 135,     -- additional X shift for the list (after padding)
        offsetY = 90,     -- additional Y shift for the list (after padding)
        -- widthPx:
        --   > 0 : fixed content width in pixels
        --   < 0 : shrink from the natural width (paperW - padX*2) by this amount
        --   nil : natural width (paperW - padX*2)
        widthPx = -260,
        -- When widthPx is used, choose how to place the width inside the paper:
        --   'left'   : keep left edge at (paperX + padX) (labels stay put; controls move left as width shrinks)
        --   'center' : center the content width inside the paper (labels move right; controls move left)
        widthAlign = 'left'
      }
    },
    -- Optional credits background drawn ABOVE optionwindow and synced with overlay Y
    creditsBackground = {
      enabled = true,
      offsetX = 0,
      offsetY = 0,
      scale = 1.0
    },
    -- Credits text drawn over creditsBackground.
    -- scrollArea is relative to creditsBackground, so moving/scaling the image keeps the text synced.
    -- Edit these defaults to ship the same placement on every device.
    creditsText = {
      enabled = true,
      syncWithBackground = true,
      scaleWithBackground = true,
      textScaleWithBackground = true,
      scrollArea = {
        x = 319,
        y = 178,
        w = 124,
        h = 83,
      },
      -- Title is separate from scrollArea. F2 edits only the body scroll box.
      title = {
        x = 318,
        y = 116,
        w = 126,
      },
      titleOffsetX = 0,
      titleOffsetY = 44,
      bodyTopGapPx = 12,
      speedPxPerSec = 13,
      resetGapPx = 40,
      titleScale = 1.0,
      bodyScale = 1.0,
      lineGapPx = 3,
      blankLineGapPx = 10,
      -- Restrained ink colors tuned for the #d8d3af credits paper.
      -- Keep the credits calm: headings, names, and footer only get subtle category shifts.
      titleColor = {0.38, 0.25, 0.14, 1.0},
      bodyColor = {0.29, 0.24, 0.17, 1.0},
      palette = {
        heading = {0.38, 0.25, 0.14, 1.0},
        name = {0.27, 0.30, 0.37, 1.0},
        footer = {0.39, 0.34, 0.24, 1.0},
        brand = {0.38, 0.25, 0.14, 1.0},
        label = {0.38, 0.25, 0.14, 1.0},
        credit = {0.27, 0.30, 0.37, 1.0},
        music = {0.38, 0.25, 0.14, 1.0},
        thanks = {0.39, 0.34, 0.24, 1.0},
        copyright = {0.39, 0.34, 0.24, 1.0},
      },
      align = 'center',
      titleKo = '크레딧',
      titleEn = 'CREDITS',
      titleJa = 'クレジット',
      titleZh = '制作人员',
      bodyKo = {
        'Slotbound',
        '',
        '제작',
        '김민 / Optima Arch',
        '',
        '스테이지 음악',
        'Tsiya',
        '',
        'Special Thanks',
        '류형준',
        '',
        '플레이해주셔서',
        '감사합니다.',
        '',
        '© 2026 Optima Arch',
      },
      bodyEn = {
        'Slotbound',
        '',
        'Created by',
        'Min Kim / Optima Arch',
        '',
        'Stage Music',
        'Tsiya',
        '',
        'Special Thanks',
        'Hyeongjun Lyu',
        '',
        'Thank you for playing.',
        '',
        '© 2026 Optima Arch',
      },
      bodyJa = {
        'Slotbound',
        '',
        '制作',
        'ミン・キム / Optima Arch',
        '',
        'ステージ音楽',
        'Tsiya',
        '',
        'Special Thanks',
        'リュ・ヒョンジュン',
        '',
        '遊んでいただき',
        'ありがとうございます。',
        '',
        '© 2026 Optima Arch',
      },
      bodyZh = {
        'Slotbound',
        '',
        '制作',
        'Min Kim / Optima Arch',
        '',
        '关卡音乐',
        'Tsiya',
        '',
        '特别鸣谢',
        'Hyeongjun Lyu',
        '',
        '感谢游玩。',
        '',
        '© 2026 Optima Arch',
      },
    },
    -- Saved local F2 tuning is applied below after the table is created.
    -- Text over playtimebackground: title + time (e.g., 00:00:00)
    playtimeText = {
      enabled = true,
      -- Strings
      title = '플레이 시간',
      time  = '00:00:00',  -- placeholder; can be updated dynamically elsewhere
      -- Colors
      titleColor = {46/255, 34/255, 47/255, 1.0},
      timeColor  = {46/255, 34/255, 47/255, 1.0},
      -- Scales (integer for crisp bitmap font)
      titleScale = 1.0,
      timeScale  = 1.0,
      -- Horizontal alignment: 'center' or 'left'
      align = 'center',
      -- Baselines as fraction of playtimebackground height
      yFracTitle = 0.18,
      yFracTime  = 0.35,
      -- Fine offsets (pixels)
      offsetX = -81,
      titleOffsetY = 92,
      timeOffsetY  = 50,
    },
    -- Fine vertical offset for the rope only (negative = move up)
    ropeYOffsetPx = -8,
    -- Fine vertical offset for the topbar only (negative = move up)
    topbarYOffsetPx = 0,
    -- Optional small button ropes drawn on the board (positions adjustable)
    buttonRopes = {
      enabled = true,
      offsetX = 8, -- global X offset applied to all items
      offsetY = -3, -- global Y offset applied to all items (relative to window oy)
      scale = 1.0, -- uniform scale for all button ropes
      -- Gentle vertical oscillation for each rope
      motion = {
        enabled = true,      -- set false to disable motion
        amplitudePx = 2,     -- peak vertical offset in pixels
        periodSec = 4.0,     -- full up-down cycle duration in seconds
        phaseStep = 0.8,     -- phase offset added per rope index (radians)
        basePhase = 0.0      -- global phase offset for all ropes (radians)
      },
      -- Default positions (absolute screen coordinates relative to window origin X=0 and Y=0 then +oy)
      -- Adjust these freely; add/remove entries as needed.
      positions = {
        -- Even horizontal spacing for 4 buttons (wiki removed)
        { x = 134, y = 50 },
        { x = 182, y = 45 },
        { x = 230, y = 48 },
        { x = 278, y = 53 },
      }
    },
    -- Dark play button placed under the rope with the smallest X
    playButtonDark = {
      enabled = true,
      offsetX = 22,    -- additional X offset from the chosen rope position
      offsetY = 20,   -- Y offset downward from the chosen rope ("밑쪽")
      scale = 1.0,
      alignCenterX = true,
      hoverDropPx = 6,     -- when hovered, drop the synced rope by this many pixels
    },
    -- Dark replay button placed under the rope with the 2nd-smallest X
    replayButtonDark = {
      enabled = true,
      offsetX = 22,
      offsetY = 20,
      scale = 1.0,
      alignCenterX = true,
      hoverDropPx = 6,     -- when hovered, drop the synced rope by this many pixels
    },
    -- Dark wiki button placed under the rope with the 3rd-smallest X
    wikiButtonDark = {
      enabled = false,
      offsetX = 22,
      offsetY = 20,
      scale = 1.0,
      alignCenterX = true,
      hoverDropPx = 6,     -- when hovered, drop the synced rope by this many pixels
    },
    -- Dark option button placed under the rope with the 4th-smallest X
    optionButtonDark = {
      enabled = true,
      offsetX = 22,
      offsetY = 20,
      scale = 1.0,
      alignCenterX = true,
      hoverDropPx = 6,     -- when hovered, drop the synced rope by this many pixels
    },
    -- Dark to-main-menu button placed under the rope with the 5th-smallest X
    toMainMenuButtonDark = {
      enabled = true,
      offsetX = 22,
      offsetY = 20,
      scale = 1.0,
      alignCenterX = true,
      hoverDropPx = 6,     -- when hovered, drop the synced rope by this many pixels
    },
    -- Buttons rendered above optionwindow (synced with overlay Y)
    buttons = {
      -- Draw order; buttons not found are skipped gracefully
      order = { 'option', 'play', 'replay', 'tomainmenu' },
      -- Auto layout when positions[button] is nil
      startY = 210,    -- first button Y (pixels from top of screen, before overlay oy added)
      gapPx = 12,      -- vertical gap between buttons
      scale = 1.0,     -- uniform draw scale for all buttons
      centerX = true,  -- center horizontally when true; else use positions[].x or 0
      -- Optional absolute positions per button (relative to screen origin)
      -- Example: positions = { play = { x = 600, y = 260 } }
      positions = {},
      hover = {
        liftPx = 4,
        outlineRadiusPx = 0,
        outlineColor = {58/255, 41/255, 57/255, 1.0},
        alphaThreshold = 0.01
      },
      -- Label placement overrides for pause menu buttons
      labels = {
        -- Global offset applied to all labels (pixels)
        offsetX = 10,
        offsetY = -1,
        -- Per-button fine offsets (pixels). Keys match asset keys in main.lua
        -- Positive X moves right; positive Y moves down.
        perButton = {
          optionButton      = { dx = 0, dy = 0 },
          playButton        = { dx = 0, dy = 0 },
          replayButton      = { dx = 0, dy = 0 },
          toMainMenuButton  = { dx = 0, dy = 0 },
        }
      }
    },
  }
  -- Restart confirmation modal (messagewindow.png) layout and animation config
  ui.restartConfirm = {
    -- Diagonal drop shadow behind messagewindow.png (down-right offset)
    shadow = {
      enabled = false,
      offsetX = 4,
      offsetY = 4,
      color = { 0, 0, 0, 0.80 },
    },
    -- Board anchoring: choose absolute center or fractional center of the virtual canvas
    -- If centerX/centerY are nil, uses centerFracX/Y of the virtual screen size.
    centerX = nil,                 -- absolute center X in virtual pixels (nil = use centerFracX)
    centerY = nil,                 -- absolute center Y in virtual pixels (nil = use centerFracY)
    centerFracX = 0.5,             -- fraction of ui.virtual.W for center when centerX is nil
    centerFracY = 0.5,             -- fraction of ui.virtual.H for center when centerY is nil
    -- Fine offsets applied to the board after centering (top-left moves accordingly)
    boardOffsetX = 0,
    boardOffsetY = 120,
    -- Prompt text placement (relative to the board top-left)
    prompt = {
      -- Baseline from the board top edge: max(topPadMinPx, boardH * yFrac)
      yFrac = 0.24,
      topPadMinPx = 16,
      offsetX = 0,
      offsetY = 0,
      color = {0.898, 0.886, 0.941, 1.0},
      -- Optional: 'center' | 'left' (center by default)
      align = 'center',
    },
    -- Yes/No label baseline and per-label offsets
    yes = {
      -- Left margin from board: max(sidePadMinPx, boardW * xFrac)
      xFrac = 0.06,
      -- Baseline from the bottom of the board: max(bottomPadMinPx, boardH * yFracFromBottom)
      yFracFromBottom = 0.10,
      offsetX = 70,
      offsetY = -10,
      color = {0.949, 0.902, 0.788, 1.0},
    },
    no = {
      -- Right margin from board: max(sidePadMinPx, boardW * xFrac)
      xFrac = 0.06,
      -- Uses the same baseline from bottom as 'yes' by default
      yFracFromBottom = 0.10,
      offsetX = -70,
      offsetY = -10,
      color = {0.949, 0.902, 0.788, 1.0},
    },
    -- Hit-rect padding around the Yes/No labels
    hitPad = { x = 12, y = 6 },
    -- Minimum pads used in baseline computations
    sidePadMinPx = 10,
    bottomPadMinPx = 10,
    -- Modal slide spring (vertical only)
    -- Match in-game restart modal feel
    spring = { k = 90, damping = 12, maxVel = 2000 },
    -- Optional dedicated font for the modal; falls back to coreMessage/font
    font = nil,
    -- Hover underline configuration for Yes/No labels
    hoverUnderline = {
      enabled = true,
      -- Underline color (#F2A65E)
      color = {242/255, 166/255, 94/255, 1.0},
      -- Gap between bottom of text and top of underline (virtual pixels)
      gapPx = 8,
      -- Thickness expressed in source sprite pixels (1 source px * unitScale on screen)
      thicknessSourcePx = 1,
      -- Optional horizontal padding extension (adds to underline width on each side)
      padX = 0,
      -- Animation durations (seconds)
      drawDurSec = 0.20,      -- time to fully extend from left when hovered
      retractDurSec = 0.10,   -- time to retract when hover ends
    },
  }
  -- Information overlay slide animation (full-screen information.png + informationrope.png)
  -- Hidden above the screen by default; slides down when hovering a rank-3 roster unit (not in battle)
  ui.infoOverlay = {
    hiddenY = -ui.virtual.H,  -- off-screen above
    visibleY = 0,             -- fully shown, aligned to top
    spring = {
      k = 90,        -- stiffness (higher = snappier)
      damping = 14,  -- damping (lower = bouncier) — slightly increased to soften bounce
      maxVel = 2000  -- clamp velocity to avoid explosive steps
    },
    snapEps = 0.5,     -- snap-to-target threshold in pixels
    -- Gentle vertical bob for the hanging sign
    bob = {
      enabled = true,
      ampPx = 4,      -- peak amplitude in pixels (very subtle)
      freqHz = 0.18,  -- slow sway
      quantize = true,
      pixelStep = 1
    },
    -- Fine vertical offset for the rope only (negative = move up)
    ropeYOffsetPx = -10,
    -- Text block placement and style for the information board
    text = {
      -- Position and width in screen pixels (relative to top-left of the screen)
      x = math.floor(ui.virtual.W * 0.28),
      y = math.floor(ui.virtual.H * 0.22),
      w = math.floor(ui.virtual.W * 0.54),
  -- Additional horizontal offset for skill text only (board art stays put)
  -- Positive moves right, negative moves left. Units: screen pixels.
  xOffsetPx = 300,
  -- Description-only wrap width in pixels. If nil, falls back to w above.
  -- Use this to make body lines wrap sooner so they don't spill out of the board.
  -- Default to a slightly narrower column to keep within the board safely.
  descWrapWidthPx = math.floor(ui.virtual.W * 0.15),
      -- Additional horizontal offset for the description block only (title unaffected)
      -- Applied in addition to xOffsetPx. Units: screen pixels.
      -- Scales are multipliers for the active font metrics
      titleScale = 1.0,
      bodyScale = 1.0,
      -- Additional spacing similar to classCard.descLineSpacing
      lineSpacingMul = 1.45,
      lineGapPx = 1,
      -- Fine vertical nudges
      titleOffsetY = -11,
      descOffsetY = 18,
  -- Colors
  -- Skill title color (#F2E6C9)
  titleColor = {0.949, 0.902, 0.788, 1},
      -- Skill description text color (#E5E2F0)
      bodyColor = {0.898, 0.886, 0.941, 1},
      -- Numeric highlight color inside description (#FFD65A)
      numberColor = {1.0, 0.839, 0.353, 1}
    }
    ,
    -- Target label (for hit order): '공격 < 옵션 >'
    targetLabel = {
      -- Centered near top of the sign; these values are tuned for 1280x720 virtual size
      x = 527,
      y = 68,
      align = 'center',
      scale = 1.0,
      color = {0.949, 0.902, 0.788, 1}, -- same as titleColor by default
      -- For tier>=3 (information.png), draw at the bottom of the board
      -- Distance from the bottom edge of information.png in pixels
      bottomPadPx = 22,
      -- Fine-tune Y position specifically for tier>=3 label.
      -- Positive moves down, negative moves up, applied after bottomPadPx baseline.
      tier3YOffsetPx = -158,
      -- Optional outline similar to board text
      outline = {
        enabled = false,
        color = {58/255, 41/255, 57/255, 1.0},
        basePx = 1,
        scaleWith = true
      }
    }
  }
  -- Item information overlay (for purchased item panels)
  -- Slides down when hovering a purchased item; independent from unit info overlay
  ui.itemInfoOverlay = {
    hiddenY = -ui.virtual.H,
    visibleY = 0,
    spring = { k = 90, damping = 14, maxVel = 2000 },
    snapEps = 0.5,
    -- Fine vertical offset for the rope only (negative = move up)
    ropeYOffsetPx = -10,
    -- Text block placement and style on the iteminformation board
    text = {
      x = 478,
      y = 93,
      w = math.floor(ui.virtual.W * 0.54),
      -- Scales are multipliers for the active font metrics
      titleScale = 1.0,
      bodyScale  = 1.0,
      lineSpacingMul = 1.45,
      lineGapPx = 1,
      -- Colors (match information board defaults)
      titleColor = {0.949, 0.902, 0.788, 1},
      bodyColor  = {0.898, 0.886, 0.941, 1},
      numberColor= {1.0, 0.839, 0.353, 1},
      -- Optional: description wrap width; falls back to w if nil
      descWrapWidthPx = math.floor(ui.virtual.W * 0.54)
    }
  }
  -- Load dedicated font for information board text if available
  do
    local path = FontResolver.resolve('src/data/font/Galmuri9WS.fnt')
    local info = love.filesystem.getInfo(path)
    if info and ui.infoOverlay and ui.infoOverlay.text then
      local ok, font = pcall(loadBitmapFont, path)
      if ok and font then
        ui.infoOverlay.text.titleFont = font
        ui.infoOverlay.text.bodyFont = font
      end
    end
  end
  
  -- Core scroll message overlay behavior (full-screen coresscrollmessage.png)
  -- Hidden above screen by default; appears every N waves with slide-in/out.
  ui.coreMessage = {
    everyWave = 3,        -- show every 3rd wave (3, 6, 9, ...)
    appearDur = 0.25,     -- seconds to slide in from top
    hold = 10000.00,         -- seconds fully visible before sliding away
    leaveDur = 0.20,      -- faster leave so it disappears quickly but visibly
    showText = false,     -- set to false to hide the message text (scroll still animates)
    showSprite = false,   -- set to false to hide the message sprite (scroll still animates)
    -- hiddenY can be overridden; if nil, renderer uses -imageHeight for fully off-screen start
    hiddenY = nil,
    -- Optional text placement on top of the message sprite
    -- Defaults to centered if x/y are nil
    -- If set, x/y are absolute screen coordinates (pixels) for the text's anchor point.
    x = nil,
    y = nil,
    -- If x/y are not set, these offsets are applied from the screen center instead.
    xOffsetPx = 73,
    yOffsetPx = -115,
    -- Text alignment relative to the anchor X (x or screen center). 'left' | 'center'
    align = 'left',
    -- Appear from slightly above the final position (negative moves up)
    appearOffsetPx = -10,
  -- Typing effect speed (characters per second) once the panel arrives
  typeCharsPerSec = 14,
    scale = 1.0,
    -- Text color (#E5E2F0)
    color = {0.898, 0.886, 0.941, 1.0},
    -- Subtle floating animation for message characters
    -- Item float effect (disabled by default; superseded by jitter)
    float = {
      enabled = false,
      ampPx = 0.8,
      speedHz = 0.8,
      phasePerChar = 0.0
    },
    -- New subtle vibration (jitter) effect per character
    jitter = {
      enabled = true,   -- turn on per-character vibration
      ampPx = 0.53,     -- base amplitude in pixels (very subtle; often quantizes to 0)
      minAmpPx = 0.53,   -- allow true rest near anchor (no forced movement)
      speedHz = 4.0,    -- slower for calmer jitter
      ampJitter = 0.15, -- less variability; keeps movement subtle
      freqJitter = 0.10,-- ±10% frequency variation per char
      axis = 'xy',      -- move on both axes for visible but soft jitter
      quantize = true,  -- snap offsets to integer pixels (prevents subpixel vanishing)
      pixelStep = 1     -- quantization step in pixels
    },
    -- Light jitter for the core scroll sprite while message overlay is visible
    scrollJitter = {
      enabled = true,
      ampPx = 2.0,     -- increased amplitude for stronger vibration
      speedHz = 6.5,   -- slightly faster for more energy
      axis = 'xy',     -- jitter on both axes
      quantize = true, -- snap to integer pixels
      pixelStep = 1
    }
  }
  applyCreditsScrollTuning(ui.pauseOverlay.creditsText)
  -- Shop overlay (shoptitle.png + shoprope.png) behavior
  -- Hidden above the screen by default; slides down while in shop mode
  ui.shopOverlay = {
    hiddenY = -ui.virtual.H,   -- off-screen above
    visibleY = 0,              -- fully shown, aligned to top
    offsetX = -4,              -- title window, rope, and SHOP text move together
    -- Leave speeds nil to use spring with a slower, bouncy feel
    speedInPx = nil,
    speedOutPx = nil,
    -- Under-damped spring for gentle bounce and slower motion
    spring = { k = 64, damping = 12, maxVel = 1500 },
    snapEps = 0.5,
    -- Gentle vertical bob (smooth sway)
    bob = {
      enabled = true,
      ampPx = 3,      -- more visible amplitude
      freqHz = 0.45,  -- faster back-and-forth
      quantize = false, -- smooth sub-pixel motion
      pixelStep = 1
    },
    -- SHOP text drawn over shoptitle.png; adjust position as needed
    text = {
      value = 'SHOP',
      x = 385,                  -- pixels from left
      y = 82,                 -- pixels from top of the screen, before overlay offset
      color = {1,1,1,1},
      -- Per-letter "piano" bounce animation (like JACKPOT)
      piano = {
        enabled = true,
        perCharDelaySec = 0.35,  -- delay between letters (seconds)
        bounceDurSec    = 0.26,  -- duration of each letter's bounce
        restDurSec      = 0.00,  -- optional rest after the last letter
        ampPx           = 3,     -- peak upward offset in pixels
        quantize        = true,  -- snap offsets to integer pixels for crispness
        pixelStep       = 1
      }
    }
  }
  -- Shopkeeper sprite (shopkeeper.png: 4 frames 63x68, drawn at drawScale in shop mode)
  ui.shopKeeper = ui.shopKeeper or {
    frameW = 63,
    frameH = 68,
    frameCount = 4,
    drawScale = 2,
    frameDur = 0.50,   -- seconds per frame while playing the cycle
    pauseDur = 1.4,    -- idle gap after one full play-through before replay
    holdFrame = 1,     -- frame shown during the pause (usually first idle pose)
    x = 247,
    y = 54,
    offsetX = 0,
    offsetY = 0,
  }

  -- Item shop slot layout (5 slots: 4 relic sell + 1 reroll)
  ui.itemShop = {
    slots = {
      baseX = 254,          -- leftmost slot X (adjustable)
      baseY = 185,         -- all slots baseline Y (adjustable)
      spacingPx = 6,      -- gap between the first 3 sell slots
      deleteGapPx = 30,    -- gap before the delete slot
      rerollGapPx = 6,    -- gap between delete and reroll slot
      scale = 1,           -- uniform scale for slot sprite
      countSell = 3,       -- always-selling item slots
      countDelete = 1,     -- delete mode toggle slot
      countReroll = 1,     -- reroll slot count (kept for extensibility)
      -- Hover visual behavior for item slots (sell + reroll)
      hover = {
        liftPx = 4,                 -- raise slot upward by this many pixels on hover
        outlineRadiusPx = 2,        -- outline thickness in screen pixels
        outlineColor = {237/255,230/255,243/255,1.0}, -- soft white like corescrollbutton
        outlineThreshold = 0.50,    -- alpha threshold for edge detect (higher = crisper)
        -- When true, derive outline pixel thickness from unit pixel scale (allySize32/32) or unitScale
        useUnitPixelThickness = true
      },
    }
    ,
    -- Typewriter speed for effect description reveal (characters per second)
    typeCharsPerSec = 70,
    -- Per-item layout (icon above slot, price below, name/effect to the right)
    -- Colors use provided hex codes; price color #9dcaf0.
    itemLayout = (function()
      local layout = {}
      -- Icon positioning: center horizontally, raised above slot
      layout.centerIcon = true
      layout.iconOffsetX = 0          -- fine horizontal tweak
      layout.iconOffsetY = 7        -- negative moves above slot top
      layout.iconScale = 1            -- raw pixel size (bitmap font scale style)
      -- Price rendering under the slot
      layout.priceOffsetX = 10         -- inside left a bit
      layout.priceOffsetY = 54        -- below slot (slot height assumed <= 40 px)
      layout.priceScale = 1
      layout.priceColor = {157/255,202/255,240/255,1.0} -- #9dcaf0
      -- Load dedicated price font (Galmuri9WS) if available
      do
        local path = FontResolver.resolve('src/data/font/Galmuri9WS.fnt')
        local info = love.filesystem.getInfo(path)
        if info then
          local ok, font = pcall(function() return layout._loader and layout._loader(path) end)
          -- We cannot reuse previous local loadBitmapFont closure directly here; replicate minimally
          if (not font) then
            local contents = love.filesystem.read(path)
            if contents and contents ~= '' then
              local lines = {}
              for line in contents:gmatch("([^\r\n]+)") do
                if not line:match("^%s*#") then table.insert(lines, line) end
              end
              local sanitized = table.concat(lines, "\n")
              if not sanitized:match("\n$") then sanitized = sanitized .. "\n" end
              local fd = love.filesystem.newFileData(sanitized, path)
              local f = love.graphics.newFont(fd)
              f:setFilter('nearest','nearest')
              layout.priceFont = f
              -- Use the same WS font for name/effect unless explicitly overridden
              layout.nameFont = layout.nameFont or f
              layout.effectFont = layout.effectFont or f
            end
          elseif font then
            layout.priceFont = font
            layout.nameFont = layout.nameFont or font
            layout.effectFont = layout.effectFont or font
          end
        end
      end
      -- Name/effect text positioning to the right of slot
      layout.nameOffsetX = 217         -- slot width + gap
      layout.nameOffsetY = -134
      layout.nameScale = 1
      layout.nameColor = {1.0, 1.0, 1.0, 1.0}
      layout.stripEnglishParen = true
      layout.effectOffsetX = 216
      layout.effectOffsetY = -109
      layout.effectScale = 1
      layout.effectColor = {0.82,0.84,0.86,1.0}
      layout.descMaxWidth = 95
      layout.descLineGapPx = 5
      -- Cooldown text under the description (shop mode)
      layout.cooldown = {
        -- By default, place directly after the wrapped description (dynamic Y)
        -- Set absolute=true to use offsetX/offsetY instead.
        absolute = false,
        -- If set, always place cooldown as if the description
        -- had exactly this many lines (ignores actual line count).
        -- This fixes the position regardless of wrapped height.
        fixedLines = 3,
        -- Absolute anchors relative to the first sell slot (used when absolute=true)
        offsetX = 216,
        offsetY = -130,
        -- Visuals
        scale = 1,
        color = {1.0, 0.839, 0.353, 1.0},
        -- Extra vertical gap from the description when absolute=false
        gapPx = 25
      }
      return layout
    end)()
  }
  -- Wave counter render tuning (sprite font m6x11)
  ui.waveCounter = {
    -- Horizontal pixel offset applied after centering row
    offsetX = -8,
    -- Vertical pixel offset applied after baseline computation
    offsetY = -5,
  -- Extra letter spacing (pixels) between glyphs (0 = tight)
  spacing = 1,
  -- Additional per-wave digit outward spread (pixels). Applied between whole wave numbers.
  waveGapPx = 5,
    -- Duration of slide animation between waves (seconds)
    slideDuration = 0.30,
    -- Scale for current wave number (integer recommended for crisp pixels)
    scaleCurrent = 2,
    -- Scale for non-current wave numbers
    scaleOther = 1,
    -- Easing function choice (currently only 'easeOutCubic' implemented)
    easing = 'easeOutCubic',
    -- How many numbers to show (odd number; spacing still based on 10 logical slots)
    -- Default 5 => show current wave centered with ±2 neighbors
    visibleSlots = 5,
  -- Extra horizontal gap (pixels) added between the CENTER digit and each immediate neighbor.
  -- Keeps scaled-up center (scaleCurrent) from visually crowding its sides.
  centerNeighborGapPx = 0, -- small even number recommended (0 = disabled)
  -- Colors
  colorCurrent = {0.90, 0.92, 0.95, 1.0}, -- bright
  colorOther   = {0.60, 0.62, 0.66, 0.85}, -- dim grey
  -- Outline (stroke) for digits
    outline = {
      enabled = true,
      -- #3a2939
      color = {58/255, 41/255, 57/255, 1.0},
      -- Base pixel offset at scale=1 (stroke thickness approximates one font pixel)
      basePx = 1,
      -- If true, outline step scales with digit scale (e.g., scale=2 -> 2px step)
      scaleWith = true
    }
    ,
    -- Outline style for non-current (greyed) wave digits. Falls back to outline if nil.
    outlineOther = {
      enabled = true,
      color = {40/255, 36/255, 46/255, 0.85}, -- slightly darker, semi-transparent
      basePx = 1,
      scaleWith = true
    }
  }
  -- Wave 시작 라벨("웨이브 N") 표시 시간 설정 (카운터 숫자/아이콘과는 별도)
  -- hideAfterSec: 웨이브 시작(active) 후 몇 초 동안 라벨을 유지할지
  ui.waveLabel = {
    hideAfterSec = 2.5, -- 기본 5초, 0 또는 음수면 즉시 숨김
    scale = 1,          -- 웨이브 라벨 폰트 렌더링 배율 (정수만 사용 권장)
    integerScale = true,-- true면 정수 배율 강제 (픽셀 폰트 선명도 유지)
    font = nil,         -- Galmuri9WS.fnt 로딩 후 할당 (아래 block에서 설정)
    -- 라벨 전체 위치 미세 이동 (px, +x=오른쪽, +y=아래)
    offsetX = 0,
    offsetY = 0,
  -- (신규) 글자 전용 위치 오프셋(px). offsetX/offsetY 이후에 추가로 적용
  textOffsetX = 0,
  textOffsetY = -1,
  -- (신규) 배경 전용 위치 오프셋(px). offsetX/offsetY 이후에 추가로 적용
  bgOffsetX = 0,
  bgOffsetY = 0,
    -- 배경 필(pill) 좌우/상하 패딩(px). nil이면 기존 계산식(8/4 * ui.scale) 사용
    padX = nil,
    padY = nil,
    -- 배경 모서리 둥글기(px). nil이면 ui.tooltip.cornerRadiusPx -> 6 순서대로 사용
    cornerRadiusPx = 4,
  }
  -- Max unit overlay (full-screen maxunit.png) text placement/settings
  ui.maxUnit = {
    enabled = true,   -- if needed to toggle visibility later
    max = 10,         -- 최대 유닛 수
    -- Text appearance (fixed position regardless of sprite size)
    color = {1,1,1,1},
    -- 초과 시 색상 (#ff6b5e)
    overColor = {1.0, 0.4196078431, 0.3686274510, 1.0},
    scale = 1.0,
    -- 텍스트 고정 위치 (픽셀 좌표, 스프라이트 크기와 무관)
    x = 369,          -- 화면 왼쪽 끝으로부터의 픽셀 거리
    y = 10,          -- 화면 위쪽 끝으로부터의 픽셀 거리
    -- 정렬: 'left' | 'center' | 'right' (x 기준점)
    align = 'right',
    -- Optional explicit font; if nil, falls back to coreMessage.font or ui.font
    font = nil,
    -- maxuniticon.png 위치 미세 조정용 오프셋 (아이콘 자체 이동)
    -- 기본값(0,0)은 이미지 원점(0,0)에 그대로 그림
    iconOffsetX = 88,
    iconOffsetY = 0,
    -- 아이콘 오버캡(red filter) 설정: 원본 색을 덮어쓰지 않고 빨간 필터만 씌움
    -- blend: 'alpha'(기본, 투과 레이어) | 'add'(밝아지는 레드) | 'multiply'(더 어두운 레드 필름)
    -- alpha: 필터 강도 (0..1)
    -- color: 필터 색상 지정 시 사용, 없으면 overColor의 RGB 사용
    iconFilter = {
      blend = 'alpha',
      alpha = 0.75,
      color = nil,
    },
    -- "현재 웨이브 / 최종 웨이브" 텍스트 설정
    waveText = {
      enabled = true,
      x = 445,      -- maxUnit.x 와 동일한 x축
      y = 10,       -- 텍스트 높이 조정 (maxUnit과 겹치지 않게 필요시 수정)
      scale = 1.0,  -- 정수 크기 (다른 max unit 글자들과 동일)
      color = {1, 1, 1, 1},
      align = 'center',
      font = nil,   -- 기본 폰트 사용
      -- 난이도별 최종 웨이브 매핑
      difficultyMaxWaves = {
        [1] = 10,   -- 쉬움 (Easy)
        [2] = 20,   -- 보통 (Normal)
        [3] = 30,   -- 어려움 (Hard)
      }
    }
  }
  -- Separate currency (정수) display positioned near maxunit overlay
  ui.jungsuDisplay = {
    enabled = true,
    -- Default position near the maxunit text/icon; tune as needed
    x = 400,
    y = 10,
    align = 'center',
    -- Render scale for the font (integer scaling recommended for bitmap fonts)
    scale = 1,
    integerScale = true,
    -- Color #9dcaf0
    color = {157/255, 202/255, 240/255, 1.0},
    -- Prefer Galmuri9WS.fnt; set below if available
    font = nil
  }
  -- Slot background "broken" red blink (over-cap) 설정
  -- 초과(Battlefield/roster 유닛 수 > ui.maxUnit.max) 시 slotbackground.png 위에 붉은 점등 깜빡임
  ui.slotBlink = {
    enabled = true,                     -- 전체 기능 ON/OFF
    color = {1.0, 0.4196078431, 0.3686274510, 1.0}, -- 기본 틴트 색상 (#ff6b5e). 없으면 ui.maxUnit.overColor 사용
    speedHz = 0.4,                      -- 깜빡임 속도 (사이클/초). 높이면 더 빠르게 점멸
    minAlpha = 0.01,                    -- 최소 투명도 (0=완전 투명)
    maxAlpha = 0.15,                    -- 최대 투명도 (1=불투명). 너무 높으면 원본 색이 많이 가려짐
    -- waveShape: 'abs-sin' | 'sin' | 'pulse' (확장 대비 현재 구현은 abs-sin 만 사용)
    waveShape = 'abs-sin',
    -- 고장난 슬롯머신 진동(떨림) 설정 (유닛 초과 시 지속 진동)
    shake = {
      enabled = true,   -- true면 유닛 초과 동안 slotBgJitter를 지속 모드로 강제
      ampPx = 1.0,      -- 진동 픽셀 크기 (기본 2px). 너무 크면 글씨/아트 판독 어려움
      freq = 6,        -- 진동 주파수 (Hz). 높을수록 빠르게 떤다
      axis = 'xy'       -- 'x' | 'y' | 'xy'
    }
    -- 추후 필요 시 jitterAmpPx, shakeAmpPx 같은 추가 효과를 여기에 확장 가능
  }
  -- Reuse Galmuri9WS.fnt for the core message text if available
  do
    local path = FontResolver.resolve('src/data/font/Galmuri9WS.fnt')
    local info = love.filesystem.getInfo(path)
    if info then
      local ok, font = pcall(loadBitmapFont, path)
      if ok and font then
        ui.coreMessage.font = font
        -- Wave 라벨 전용 폰트로도 사용 (선명한 픽셀 유지)
        if ui.waveLabel then
          ui.waveLabel.font = font
        end
        -- Also use this font for the core count display
        if ui.coreCountDisplay then
          ui.coreCountDisplay.font = font
        end
        -- Also use this font for 정수 (jungsu) display if available
        if ui.jungsuDisplay and not ui.jungsuDisplay.font then
          ui.jungsuDisplay.font = font
        end
      end
    end
    -- Fallback: use information overlay title font if WS font failed
    if (not ui.coreMessage.font) and ui.infoOverlay and ui.infoOverlay.text then
      ui.coreMessage.font = ui.infoOverlay.text.titleFont or ui.fontTitle
    end
    -- If core count font still missing, reuse the same fallback
    if ui.coreCountDisplay and (not ui.coreCountDisplay.font) then
      ui.coreCountDisplay.font = ui.coreMessage.font or (ui.infoOverlay and ui.infoOverlay.text and ui.infoOverlay.text.titleFont) or ui.fontTitle or ui.font
    end
  end
  -- (WS font for core selection was disabled per request; using default UI fonts)
  -- Core selection modal (scrollscreen) placement tuning
  ui.coreSelect = {
    -- Vertical offset for the trio of scrollscreen sprites (negative = move up)
    yOffsetPx = -30,
    -- Seconds per scrollscreen animation frame. Lower = faster.
    animationFrameSec = 0.07,
    -- Hover behavior specifically for the scrollscreen items (independent from classCard)
    hover = {
      -- Increase lift so hovered scroll rises a bit more than before
      liftPx = 10,         -- was 6 px; slightly higher per request
      insetEnterPx = 6,    -- shrink enter hitbox to reduce edge flicker
      leaveExpandPx = 2,   -- expand leave hitbox for stable hover
      outlineRadiusPx = 2  -- keep thin, crisp outline
    },
    -- Optional overrides (kept here for future tuning; renderer uses these if present)
    -- scale = 2,
    -- gap = 8,
    -- Content layout inside each scrollscreen card; all values are pixels
    -- Defaults mirror previous hardcoded layout but are now adjustable here.
    content = (function()
      local cs = ui.coreSelect or {}
      local scale = cs.scale or 2
      return {
        padPx = 8 * scale,
        icon = { x = 0, y = 50, sizePx = 16 * scale },
  -- Name: #6C4C2B
  name = { x = scale, y = 25, color = {0.4235294118, 0.2980392157, 0.1686274510, 1} },
        -- Rarity label uses base text color #2E2A24
        rarity = { x = 0, y = 110, gapPx = 2 * scale, color = {0.1803921569, 0.1647058824, 0.1411764706, 1} },
        -- Description: base text color #2E2A24 and numeric highlight color
        desc = {
          x = 28, y = 120, wrapW = 110, lineGapPx = 2 * scale, maxLines = 5,
          color = {0.1803921569, 0.1647058824, 0.1411764706, 1},
          -- Numbers in description: clean saturated violet, drawn once with no effects
          numberColor = {0.4392156863, 0.2980392157, 0.7058823529, 1}
        },
        -- Trigger info: label #8A7A5F, value #4F4537
        duration = {
          x = 2, y = 220, bottomPadPx = 6 * scale,
          labelColor = {0.5411764706, 0.4784313725, 0.3725490196, 1},
          valueColor = {0.3098039216, 0.2705882353, 0.2156862745, 1}
        }
      }
    end)(),
    -- Buttons under the scroll cards (Back / Reroll)
    buttons = {
      scale = 2,        -- draw corescrollbutton.png at 2x scale
      yOffsetPx = 20,   -- vertical offset from the bottom of scroll cards
      gapPx = 20,       -- horizontal gap between the two buttons
      labelYOffsetPx = -2, -- fine-tune vertical position of the button labels (negative = move up)
      -- Button-specific hover tuning (overrides coreSelect.hover where provided)
      hover = {
        liftPx = 4,          -- smaller lift than cards to make floating feel weaker
        -- insetEnterPx = 6,  -- optional: shrink enter hitbox
        -- leaveExpandPx = 2, -- optional: expand leave hitbox
        -- outlineRadiusPx = 2 -- optional: outline thickness in px
      },
      -- labelScale = 1, -- text scale for labels (optional)
      -- labelColor = {0.12,0.12,0.12,1}, -- label color (optional)
    }
  }
  -- Full-screen post-processing effects (scene-only; UI overlays are not affected)
  ui.postfx = {
    enabled = true,          -- master switch ON by default
    toneMap = { enabled = true, exposure = 1.1, gamma = 2.0 }, -- ACES exposure/gamma tuned for contrast
    bloom = {
      enabled = true,
      threshold = 0.85,    -- capture more highlights for soft glow
      knee = 0.20,           -- softer smoothstep band (used as width)
      strength = 0.80,       -- balanced intensity
      radius = 1.25          -- wider blur footprint for smoother light
      ,
      temporal = { enabled = true, hold = 0.85 } -- stabilize bloom against jitter
    },
    vignette = {
      enabled = true,
      strength = 0.12,       -- subtle to avoid extra wash
      roundness = 0.55
    },
    grainSharpen = {
      enabled = true,
      grain = 0.018,         -- very subtle grain
      sharpen = 0.10         -- mild sharpening to restore micro-contrast
    }
  }
  -- Boss wave HP bar 위치/색상 설정
  -- yOffsetPx: 전장 중앙 기준 추가 Y 이동 (음수면 위로 올림). 기본 -120 으로 꽤 위쪽에 배치
  -- color: 체력바 채우기 색 (고정 빨강 기본). A(알파) 포함 가능
  -- nameGapPx: 체력바 윗쪽 이름과의 간격(px)
  ui.bossBar = {
    yOffsetPx = -60, -- 위치 기본값 (전장 중앙 기준 위로 120px)
    -- 색상: #b2333d (RGB 178,51,61)
    color = {178/255, 51/255, 61/255, 1.0},
    nameGapPx = 10
  }
  -- Battlefield section/shop icons (battlefield side). User can freely adjust positions & scale.
  -- Coordinates are offsets relative to the battlefield panel top-left (area.x, area.y).
  -- Supported anchors: 'battlefield-top-left', 'battlefield-top-right', 'battlefield-bottom-left', 'battlefield-bottom-right'.
  -- When anchor is top-right or bottom-right, x acts as negative offset from the right edge.
  ui.battlefieldSections = {
    enabled = true,          -- master switch
    alpha = 1.0,             -- global alpha multiplier
    battlefield = {          -- Battlefield section icon
      anchor = 'battlefield-top-left',
      x = 376,                 -- pixels from anchor (slightly more left by default)
      y = 230,
      scale = 1.0
    },
    shop = {                 -- Shop section icon
      anchor = 'battlefield-top-left',
      x = 382,                 -- vertically stacked by default
      y = 194,
      scale = 1.0
    },
    stone = {                -- Stone section icon
      anchor = 'battlefield-top-left',
      x = 382,
      y = 158,
      scale = 1.0
    },
    hover = {                -- Optional hover outline settings (shared)
      outlineColor = {237/255,230/255,243/255,1},
      radiusPx = 2,
      liftPx = 4,            -- vertical lift when hovered
      shiftLeftPx = 4,       -- on hover, move dark icons slightly left by this many pixels
      alphaThreshold = 0.05  -- pixel alpha threshold for hover hit-test (if ImageData added later)
    }
  }
  -- Sandbox: on-screen toggles for postfx (slot side, below next-lines). Avoid overlaps by tuning offsets.
  ui.sandboxPostFX = {
    offsetX = 0,
    offsetY = 190,           -- relative to slot panel origin + sticky offsets
    gapX = math.floor(6 * ui.scale),
    btnW = math.floor(26 * ui.scale),
    btnH = math.floor(10 * ui.scale)
  }


  -- Equipped cores icon bar (below slot grid)
  ui.coreEquipped = {
    -- Icon size in screen pixels (scaled from 32x32 source). Prefer multiples of 16 for crisp pixels.
    sizePx = 16,
    -- Horizontal gap between icons in pixels
    gapPx = 4,
    -- Vertical gap between rows when wrapping
    rowGapPx = 4,
    -- Wrap to next row after this many icons (e.g., 5th goes to next line when wrapCols=4)
    wrapCols = 4,
    -- Horizontal alignment: 'left' (keep first icon fixed and add to the right) or 'center'
    align = 'left',
    -- Placement relative to spin button: 'above' | 'below'
    anchor = 'below',
    -- Optional absolute position for first icon (virtual screen coords). When set, overrides pad/anchor.
    -- Icons remain sticky to the slot background motion.
    -- Set these to fine-tune placement manually.
    x = 21,
    y = 290,
    -- Visual FX for equipped icons
    fx = {
      -- Scale-only pulsing during spin for sustain-enabled cores
      scale = { enabled = true, amp = 0.08, speedHz = 2.0 },
      -- Spawn animation (when a core is newly equipped into the bar)
      -- dur: { flash, glow, settle } in seconds; mul scales all three for quick tuning
      spawn = {
        dur = { 0.60, 0.50, 0.40 },
        mul = 1.0,
      },
    },
    -- Pre-spin activation animation for spin-affecting cores
    preSpin = {
      enabled = true,
      -- Excluded core keys (do not animate pre-spin)
      exclude = { 'Triggerchest', 'EchoMirror', 'HarvestFlag', 'Resonoscope', 'StellarBlessing', 'JokerSeed', 'Wildcard' },
      -- Travel target under the slot machine
      dest = {
        anchor = 'slot-bottom-center', -- currently only this anchor is supported
        offsetX = 20,
        offsetY = -42  -- negative to sit slightly inside the slot area
      },
      -- Timings (seconds)
      moveSec = 0.25,
      holdSec = 0.30,
      returnSec = 0.25,
      -- Shake while holding at the destination
      shake = { ampPx = 2.0, freqHz = 9.0, quantize = true, pixelStep = 1 }
    },
  }
  -- Cloud scroll config (background layer idx=1)
  ui.cloudScroll = {
    speedPx = 6,   -- on-screen pixels per second to the left (reduced from 8)
    scale = 2,     -- scale factor relative to original 190x130 tile
    tileW = 190,   -- source tile width
    tileH = 130,   -- source tile height
  }
  -- Scroll intro animation config (scroll.png spritesheet, 21x20 per frame)
  ui.scrollIntroAnim = {
    -- Scale to draw the sprite (1 = pixel-perfect native size)
    scale = 2,
    -- Position in virtual screen coords (nil = centered automatically)
    x = 167,
    y = -16,
    -- Slide-in from above after slot machine finishes dropping
    slideFromY = -30,  -- virtual pixels above the target Y to start from
    slideDur = 0.40,   -- seconds for the slide-in (easeOutCubic)
    -- Number label drawn on top of the sprite (same font/scale as absorb LV in imprint panel)
    label = {
      maxCount = 5,         -- starting countdown value (decrements each spin)
      scale = 1,            -- wavecounter처럼 scaleCurrent=2 기본값
      outlineStep = 1,      -- outline step (wavecounter와 동일)
      color = { 0.4235294118, 0.2980392157, 0.168627451, 1.0 }, -- same as class card type label
      outlineColor = { 58/255, 41/255, 57/255, 1.0 }, -- wavecounter outline color (#3a2939)
      offsetX = 0,      -- offset from sprite center X
      offsetY = 2,    -- offset from sprite center Y
      -- Subtle near-empty pulse when countdown <= urgentThreshold
      urgentThreshold = 2,             -- pulse activates when countdown <= this value
      pulseFreq = 1.6,                 -- pulses per second
      pulseAmp  = 0.22,                -- larger scale amplitude for visibility
      pulseCount = 3,                  -- stop after this many full pulses
      urgentColor = { 0.80, 0.52, 0.18, 1.0 }, -- warm amber-gold: noticeable but not threatening
      letterSpacing = 1,               -- extra pixels between characters (helps 2-digit readability)
    },
  }
  -- Ensure core selection modal uses WS font; define AFTER table assignment so it's not overwritten
  do
    if not (ui.coreSelect and ui.coreSelect.font) then
      if ui.coreMessage and ui.coreMessage.font then
        ui.coreSelect.font = ui.coreMessage.font
      else
        local path = FontResolver.resolve('src/data/font/Galmuri9WS.fnt')
        local info = love.filesystem.getInfo(path)
        if info then
          local ok, font = pcall(loadBitmapFont, path)
          if ok and font then
            ui.coreSelect.font = font
          end
        end
        if (not ui.coreSelect.font) and ui.infoOverlay and ui.infoOverlay.text then
          ui.coreSelect.font = ui.infoOverlay.text.titleFont or ui.fontTitle
        end
      end
    end
  end
  -- Prefer Galmuri9WS.fnt for heartNumber; fallback to Galmuri9W.fnt
  do
    if ui.heartNumber then
      local wsPath = FontResolver.resolve('src/data/font/Galmuri9WS.fnt')
      local wsInfo = love.filesystem.getInfo(wsPath)
      local loaded = false
      if wsInfo then
        local ok, font = pcall(loadBitmapFont, wsPath)
        if ok and font then
          ui.heartNumber.font = font
          loaded = true
        end
      end
      if not loaded then
        local wPath = FontResolver.resolve('src/data/font/Galmuri9W.fnt')
        local wInfo = love.filesystem.getInfo(wPath)
        if wInfo then
          local ok, font = pcall(loadBitmapFont, wPath)
          if ok and font then
            ui.heartNumber.font = font
          end
        end
      end
    end
  end
  M.reloadLanguageFonts = function(targetUi)
    targetUi = targetUi or ui
    if not targetUi then return end

    local function tryBitmap(path, size)
      local resolved = FontResolver.resolve(path)
      if type(resolved) == 'string' and resolved ~= '' and love.filesystem.getInfo(resolved) then
        local lower = tostring(resolved):lower()
        local isTtf = lower:match('%.ttf$') ~= nil or lower:match('%.otf$') ~= nil
        local ok, font
        if isTtf then
          ok, font = pcall(love.graphics.newFont, resolved, size or 10, CHINESE_TTF_HINTING)
          if ok and font and font.setFilter then
            font:setFilter('nearest', 'nearest')
          end
        else
          ok, font = pcall(loadBitmapFont, resolved)
        end
        if ok and font then
          if _G.maybeRegisterSLineTtfTextEffect then
            _G.maybeRegisterSLineTtfTextEffect(font, path, resolved, _G.currentGameLang or 'ko')
          end
          return font, resolved
        end
      end
      return nil, resolved
    end

    local function tryBitmapExact(path)
      if type(path) ~= 'string' or path == '' then return nil end
      if love.filesystem.getInfo(path) then
        local ok, font = pcall(loadBitmapFont, path)
        if ok and font then return font end
      end
      return nil
    end

    local function tryExactFont(path, size)
      if type(path) ~= 'string' or path == '' or not love.filesystem.getInfo(path) then
        return nil
      end
      local lower = tostring(path):lower()
      local ok, font
      if lower:match('%.ttf$') or lower:match('%.otf$') then
        ok, font = pcall(love.graphics.newFont, path, size or 10, CHINESE_TTF_HINTING)
      else
        ok, font = pcall(loadBitmapFont, path)
      end
      if ok and font then
        font:setFilter('nearest', 'nearest')
        return font
      end
      return nil
    end

    local function registerLatinFallback(font, basePath, size)
      if font and _G.registerChineseLatinFallbackFont then
        local fallbackPath = _G.resolveChineseLatinFallbackPath and _G.resolveChineseLatinFallbackPath(basePath) or basePath
        _G.registerChineseLatinFallbackFont(font, tryExactFont(fallbackPath, size))
      end
      return font
    end

    local function setFallback(font, fallback)
      if font and fallback and font.setFallbacks then
        pcall(font.setFallbacks, font, fallback)
      end
      return font
    end

    if (_G.currentGameLang or 'ko') == 'zh' then
      if _G.clearChineseShadowFonts then
        _G.clearChineseShadowFonts()
      end
      local bodyFont = registerLatinFallback(loadChineseFont(10, false), 'src/data/font/Galmuri9W.fnt', 10)
      local titleFont = registerLatinFallback(loadChineseFont(10, false), 'src/data/font/Galmuri9W.fnt', 10)
      local wsFont = registerLatinFallback(loadChineseFont(10, true), 'src/data/font/Galmuri9WS.fnt', 10)
      local compactFont = registerLatinFallback(loadChineseFont(10, false), 'src/data/font/Galmuri7W.fnt', 10)
      local shopFont = registerLatinFallback(loadChineseFont(10, true), 'src/data/font/Galmuri9WS.fnt', 10)
      local shopTitleFont = tryExactFont('src/data/font/Galmuri7WS.fnt', 10)
      local exactBaseFont = tryExactFont('src/data/font/Galmuri9W.fnt', 10)
      local exactWsFont = tryExactFont('src/data/font/Galmuri9WS.fnt', 10)
      local exactCompactFont = tryExactFont('src/data/font/Galmuri7W.fnt', 10)
      local hudNumberFont = exactWsFont or exactBaseFont
      local combatNumberFont = exactBaseFont or exactWsFont

      if bodyFont then
        targetUi.fontInfo = { path = CHINESE_FONT_PATH, kind = 'vector', priority = 0 }
        targetUi.fontPath = CHINESE_FONT_PATH
        targetUi.fontKind = 'vector'
        targetUi.fontScale = 1
        targetUi.fontTitleScale = 1
        targetUi.font = bodyFont
        targetUi.fontTitle = titleFont or bodyFont
        targetUi.fontBattlefieldTitle = titleFont or bodyFont
        targetUi.fontPauseTitle = titleFont or bodyFont
        targetUi.fontStageSelectTitle = titleFont or bodyFont
        targetUi.fontClassCard = bodyFont
        targetUi.fontGameOver = wsFont or bodyFont
        targetUi.fontCoin = exactCompactFont or compactFont or bodyFont
        targetUi.fontCoinScale = 1
        targetUi.fontJackpot = exactCompactFont or compactFont or bodyFont
        targetUi.fontJackpotScale = 1
        targetUi.fontShopTitle = shopTitleFont or shopFont or bodyFont
        targetUi.fontShopTitleScale = 1
        if combatNumberFont then
          targetUi.combatNumberFont = combatNumberFont
        end

        if targetUi.classCard then
          targetUi.classCard.font = bodyFont
        end
        if targetUi.infoOverlay and targetUi.infoOverlay.text then
          targetUi.infoOverlay.text.titleFont = wsFont or titleFont or bodyFont
          targetUi.infoOverlay.text.bodyFont = wsFont or bodyFont
        end
        if targetUi.itemShop and targetUi.itemShop.itemLayout then
          targetUi.itemShop.itemLayout.priceFont = shopFont or bodyFont
          targetUi.itemShop.itemLayout.nameFont = wsFont or bodyFont
          targetUi.itemShop.itemLayout.effectFont = wsFont or bodyFont
        end
        if targetUi.coreMessage then targetUi.coreMessage.font = wsFont or bodyFont end
        if targetUi.waveLabel then targetUi.waveLabel.font = wsFont or bodyFont end
        if targetUi.coreCountDisplay then targetUi.coreCountDisplay.font = wsFont or bodyFont end
        if hudNumberFont and targetUi.goldDisplay then targetUi.goldDisplay.font = hudNumberFont end
        if hudNumberFont and targetUi.jungsuDisplay then targetUi.jungsuDisplay.font = hudNumberFont end
        if targetUi.maxUnit then
          targetUi.maxUnit.font = wsFont or bodyFont
          if targetUi.maxUnit.waveText then
            targetUi.maxUnit.waveText.font = wsFont or bodyFont
          end
        end
        if targetUi.coreSelect then targetUi.coreSelect.font = wsFont or bodyFont end
        if hudNumberFont and targetUi.heartNumber then
          targetUi.heartNumber.font = hudNumberFont
          targetUi.heartNumber.popupFont = hudNumberFont
        end
      end
      return
    end

    if _G.clearChineseShadowFonts then
      _G.clearChineseShadowFonts()
    end

    local useKoreanFallback = (_G.currentGameLang or 'ko') == 'ja'
    local koBaseFallback = useKoreanFallback and tryBitmapExact('src/data/font/Galmuri9W.fnt') or nil
    local koWsFallback = useKoreanFallback and tryBitmapExact('src/data/font/Galmuri9WS.fnt') or nil
    local koCoinFallback = useKoreanFallback and tryBitmapExact('src/data/font/Galmuri7W.fnt') or nil
    local koShopFallback = useKoreanFallback and tryBitmapExact('src/data/font/Galmuri7WS.fnt') or nil

    local baseFont, basePath = tryBitmap('src/data/font/Galmuri9W.fnt')
    if baseFont then
      setFallback(baseFont, koBaseFallback)
      local baseLower = tostring(basePath):lower()
      local baseKind = (baseLower:match('%.ttf$') or baseLower:match('%.otf$')) and 'vector' or 'bmfont'
      targetUi.fontInfo = { path = basePath, kind = baseKind, priority = 0 }
      targetUi.fontPath = basePath
      targetUi.fontKind = baseKind
      targetUi.font = baseFont
      targetUi.fontTitle = baseFont
      targetUi.fontBattlefieldTitle = baseFont
      targetUi.fontPauseTitle = baseFont
      targetUi.fontStageSelectTitle = baseFont
      targetUi.fontClassCard = baseFont
      if targetUi.classCard then
        targetUi.classCard.font = baseFont
      end
    end

    local wsFont = tryBitmap('src/data/font/Galmuri9WS.fnt')
    if wsFont then
      setFallback(wsFont, koWsFallback or koBaseFallback)
      targetUi.fontGameOver = wsFont
      if targetUi.infoOverlay and targetUi.infoOverlay.text then
        targetUi.infoOverlay.text.titleFont = wsFont
        targetUi.infoOverlay.text.bodyFont = wsFont
      end
      if targetUi.itemShop and targetUi.itemShop.itemLayout then
        targetUi.itemShop.itemLayout.priceFont = wsFont
        targetUi.itemShop.itemLayout.nameFont = wsFont
        targetUi.itemShop.itemLayout.effectFont = wsFont
      end
      if targetUi.coreMessage then targetUi.coreMessage.font = wsFont end
      if targetUi.waveLabel then targetUi.waveLabel.font = wsFont end
      if targetUi.coreCountDisplay then targetUi.coreCountDisplay.font = wsFont end
      if targetUi.jungsuDisplay then targetUi.jungsuDisplay.font = wsFont end
      if targetUi.coreSelect then targetUi.coreSelect.font = wsFont end
      if targetUi.heartNumber then targetUi.heartNumber.font = wsFont end
    end

    local coinFont = tryBitmap('src/data/font/Galmuri7W.fnt')
    if coinFont then
      setFallback(coinFont, koCoinFallback or koBaseFallback)
      targetUi.fontCoin = coinFont
      targetUi.fontCoinScale = 8 / math.max(1, coinFont:getHeight())
      targetUi.fontJackpot = coinFont
    end

    local shopFont = tryBitmap('src/data/font/Galmuri7WS.fnt') or coinFont
    if shopFont then
      setFallback(shopFont, koShopFallback or koCoinFallback or koBaseFallback)
      targetUi.fontShopTitle = shopFont
    end
  end
  return ui
end

return M
