-- Slot Tactics Prototype (LÖVE 11.x)
-- Core layout: 3x3 slot machine on middle-left, battlefield placeholder on right.

local constants = require('src.data.constants')
local assets = require('src.data.assets')
local lang = require('src.data.language')
local uiConfig = require('src.ui.config')
local imgPauseBg = uiAssets and uiAssets.pauseBackground
local layout = require('src.ui.layout')
local render = require('src.ui.render')
-- IMPORTANT (Lua 5.1): avoid adding more upvalues to love.update (hard cap ~60).
-- Keep render2 on the global table so love.update doesn't capture another local.
Render2 = Render2 or require('src.ui.render2')
Tutorial = Tutorial or require('src.ui.tutorial')
local tooltipMod = require('src.ui.tooltip')
local slotGame = require('src.game.slot')
local battlefieldMod = require('src.game.battlefield')
local postprocess = require('src.game.postprocess_v4')
local mainMenu = require('src.ui.mainmenu')
local upgradeScene = require('src.ui.upgrade')
local questMod = require('src.game.quest')

local function isReleaseBuildPackage()
  if not (love and love.filesystem and love.filesystem.getInfo) then return false end
  return love.filesystem.getInfo('release.flag', 'file') ~= nil
      or love.filesystem.getInfo('build_release.flag', 'file') ~= nil
end

local DISABLE_BUILD_DEV_FUNCTION_KEYS = isReleaseBuildPackage()
local saveCurrentProgressNow

local function normalizeLanguageCode(value)
  local s = tostring(value or ''):lower()
  s = s:gsub('_', '-')
  if s:match('^ko') then return 'ko' end
  if s:match('^en') then return 'en' end
  return 'en'
end

local function getWindowsLocaleName()
  local okFfi, ffi = pcall(require, 'ffi')
  if not okFfi or not ffi then return nil end
  local okCdef = pcall(function()
    ffi.cdef [[
      typedef unsigned short WCHAR;
      int GetUserDefaultLocaleName(WCHAR* lpLocaleName, int cchLocaleName);
    ]]
  end)
  if not okCdef then return nil end
  local okLoad, kernel32 = pcall(ffi.load, 'kernel32')
  if not okLoad or not kernel32 then return nil end
  local buf = ffi.new('WCHAR[85]')
  local okCall, n = pcall(kernel32.GetUserDefaultLocaleName, buf, 85)
  if okCall and tonumber(n or 0) > 0 then
    local out = {}
    for i = 0, math.min(84, tonumber(n or 0) - 1) do
      local cp = tonumber(buf[i]) or 0
      if cp == 0 then break end
      if cp < 128 then
        out[#out + 1] = string.char(cp)
      end
    end
    return table.concat(out)
  end
  return nil
end

local function detectInitialLanguage(args)
  if type(args) == 'table' then
    for _, arg in ipairs(args) do
      local value = tostring(arg or ''):match('^%-%-system%-language=(.+)$')
      if value and value ~= '' then
        return normalizeLanguageCode(value)
      end
    end
  end

  if os and os.getenv then
    local candidates = {
      os.getenv('LANGUAGE'),
      os.getenv('LC_ALL'),
      os.getenv('LC_MESSAGES'),
      os.getenv('LANG'),
    }
    for _, value in ipairs(candidates) do
      if value and value ~= '' then
        return normalizeLanguageCode(value)
      end
    end
  end

  return normalizeLanguageCode(getWindowsLocaleName())
end

local DEBUG_WEB = false
local function webBootLog(message)
  if not DEBUG_WEB then return end
  local osName = love and love.system and love.system.getOS and love.system.getOS() or nil
  if osName == 'Web' or osName == 'HTML5' or (jit and jit.os == 'Emscripten') then
    print('[web boot] ' .. tostring(message or ''))
  end
end

ui = nil
canvas = nil
screenScale = 1
screenScaleX, screenScaleY = 1, 1
screenOffsetX, screenOffsetY = 0, 0
-- Physical px the low-res canvas blit expands past nominal vw*scale × vh*scale (pairs with drawLetterboxBars).
-- Extra physical px the low-res canvas blit extends past vW*scale × vH*scale (pairs with love.draw blit).
local GAME_CANVAS_BLIT_BLEED_PX = 2

local __slotCreditsFontTintShader
local function __slotGetCreditsFontTintShader()
  if __slotCreditsFontTintShader then return __slotCreditsFontTintShader end
  if not (love and love.graphics and love.graphics.newShader) then return nil end
  local ok, shader = pcall(love.graphics.newShader, [[
    extern vec4 tintColor;
    vec4 effect(vec4 color, Image tex, vec2 tc, vec2 sc) {
      float a = Texel(tex, tc).a;
      return vec4(tintColor.rgb, tintColor.a * a);
    }
  ]])
  if ok and shader then __slotCreditsFontTintShader = shader end
  return __slotCreditsFontTintShader
end

-- Draw solid black rectangles over any area outside the scaled game region.
-- This must be called while masterCanvas is still the active render target,
-- just before the final setCanvas() / present step.
--
-- Uses the same math as the canvas blit (screenScaleX/Y, not rounded vW*scale), otherwise
-- letterbox bars can paint over the outermost game pixels (rim FX looks “cut off”).
local function drawLetterboxBars(canvasBleedPx)
  if not (ui and ui.virtual) then return end
  local bleedPx = math.max(0, tonumber(canvasBleedPx) or 0)
  local W = masterCanvas and masterCanvas:getWidth() or love.graphics.getWidth()
  local H = masterCanvas and masterCanvas:getHeight() or love.graphics.getHeight()
  local scx = screenScaleX or screenScale or 1
  local scy = screenScaleY or screenScale or 1
  local vW, vH = ui.virtual.W, ui.virtual.H
  local ox, oy = screenOffsetX, screenOffsetY

  love.graphics.setShader()
  love.graphics.setColor(0, 0, 0, 1)

  local gx0 = ox - bleedPx
  local gy0 = oy - bleedPx
  local gx1 = ox + vW * scx + bleedPx
  local gy1 = oy + vH * scy + bleedPx

  local topH = math.max(0, math.floor(gy0 + 1e-4))
  if topH > 0 then
    love.graphics.rectangle('fill', 0, 0, W, topH)
  end

  local botY = math.min(H, math.ceil(gy1 - 1e-4))
  if botY < H then
    love.graphics.rectangle('fill', 0, botY, W, H - botY)
  end

  local leftW = math.max(0, math.floor(gx0 + 1e-4))
  if leftW > 0 then
    love.graphics.rectangle('fill', 0, 0, leftW, H)
  end

  local rightX = math.min(W, math.ceil(gx1 - 1e-4))
  if rightX < W then
    love.graphics.rectangle('fill', rightX, 0, W - rightX, H)
  end

  love.graphics.setColor(1, 1, 1, 1)
end

function __slotDrawCreditsScroll(uiState, imgCreditsBg, bgX, bgY, bgScale, alpha)
  local cfg = uiState and uiState.pauseOverlay and uiState.pauseOverlay.creditsText
  if not (cfg and cfg.enabled ~= false and imgCreditsBg) then return end

  local area = cfg.scrollArea or {}
  local scalePos = (cfg.scaleWithBackground == false) and 1 or (bgScale or 1)
  local textScaleMul = (cfg.textScaleWithBackground == false) and 1 or (bgScale or 1)
  local ax = math.floor((bgX or 0) + ((area.x or 0) * scalePos) + (cfg.offsetX or 0) + 0.5)
  local ay = math.floor((bgY or 0) + ((area.y or 0) * scalePos) + (cfg.offsetY or 0) + 0.5)
  local aw = math.max(1, math.floor(((area.w or imgCreditsBg:getWidth()) * scalePos) + 0.5))
  local ah = math.max(1, math.floor(((area.h or imgCreditsBg:getHeight()) * scalePos) + 0.5))
  local langCode = (_G.currentGameLang or (uiState and uiState.menuSettings and uiState.menuSettings.language) or 'ko')
  local isEn = langCode == 'en'
  local isJa = langCode == 'ja'
  local isZh = langCode == 'zh'
  local title = isZh and (cfg.titleZh or cfg.titleEn or 'CREDITS')
      or (isJa and (cfg.titleJa or 'クレジット') or (isEn and (cfg.titleEn or 'CREDITS') or (cfg.titleKo or '크레딧')))
  local body = isZh and (cfg.bodyZh or cfg.bodyEn or {})
      or (isJa and (cfg.bodyJa or {}) or (isEn and (cfg.bodyEn or {}) or (cfg.bodyKo or {})))
  local a = math.max(0, math.min(1, tonumber(alpha) or 1))
  if a <= 0 then return end

  local prevFont = love.graphics.getFont()
  local titleFont = cfg.titleFont or (uiState and (uiState.fontPauseTitle or uiState.fontTitle or uiState.font)) or prevFont
  local bodyFont = cfg.bodyFont or (uiState and (uiState.fontPauseTitle or uiState.fontTitle or uiState.font)) or prevFont
  local titleScale = (cfg.titleScale or 1) * textScaleMul
  local bodyScale = (cfg.bodyScale or 1) * textScaleMul
  local bodyH = ((bodyFont and bodyFont:getHeight()) or 12) * bodyScale
  local lineGap = (cfg.lineGapPx or 2) * textScaleMul
  local blankGap = (cfg.blankLineGapPx or 10) * textScaleMul
  local titleCfg = cfg.title or {}
  local tx = math.floor((bgX or 0) + ((titleCfg.x or area.x or 0) * scalePos) + ((cfg.titleOffsetX or 0) * textScaleMul) + 0.5)
  local ty = math.floor((bgY or 0) + ((titleCfg.y or area.y or 0) * scalePos) + ((cfg.titleOffsetY or 0) * textScaleMul) + 0.5)
  local twArea = math.max(1, math.floor(((titleCfg.w or area.w or imgCreditsBg:getWidth()) * scalePos) + 0.5))
  local bodyY = ay
  local bodyHClip = ah

  local contentH = 0
  for _, line in ipairs(body) do
    if tostring(line or '') == '' then
      contentH = contentH + blankGap
    else
      contentH = contentH + bodyH + lineGap
    end
  end
  local resetGap = (cfg.resetGapPx or 20) * textScaleMul
  local cycle = math.max(1, contentH + resetGap)
  local now = love.timer and love.timer.getTime and love.timer.getTime() or 0
  uiState._creditsScrollStartTime = uiState._creditsScrollStartTime or now
  local progress = (((now - uiState._creditsScrollStartTime) * (cfg.speedPxPerSec or 12)) + (cfg.startOffsetPx or 0)) % cycle
  local yStart = bodyY - progress

  local function drawLineIn(font, text, originX, width, yy, scale, color, extraX)
    text = tostring(text or '')
    if font then love.graphics.setFont(font) end
    local tw = font and font:getWidth(text) or 0
    local x = originX + (extraX or cfg.textOffsetX or 0)
    if cfg.align ~= 'left' then
      x = math.floor(originX + (width - tw * scale) * 0.5 + (extraX or cfg.textOffsetX or 0) + 0.5)
    end
    local col = color or { 1, 1, 1, 1 }
    local oldShader = love.graphics.getShader and love.graphics.getShader() or nil
    local tintShader = __slotGetCreditsFontTintShader()
    if tintShader and tintShader.send then
      tintShader:send('tintColor', { col[1] or 1, col[2] or 1, col[3] or 1, (col[4] or 1) * a })
      love.graphics.setShader(tintShader)
      love.graphics.setColor(1, 1, 1, 1)
    else
      love.graphics.setColor(col[1] or 1, col[2] or 1, col[3] or 1, (col[4] or 1) * a)
    end
    love.graphics.print(text, x, math.floor(yy + 0.5), 0, scale, scale)
    if tintShader then love.graphics.setShader(oldShader) end
  end
  local function drawLine(font, text, yy, scale, color)
    drawLineIn(font, text, ax, aw, yy, scale, color, 0)
  end
  local function bodyLineColor(line, index)
    local p = cfg.palette or {}
    local s = tostring(line or '')
    if index == 1 or index == 3 or index == 6 or index == 9 then
      return p.heading or p.label or cfg.bodyColor
    end
    if index == 4 or index == 7 or index == 10 then
      return p.name or p.credit or cfg.bodyColor
    end
    if (isEn and (index == 12 or index == 14)) or (isJa and (index == 12 or index == 13 or index == 15)) or ((not isEn and not isJa) and (index == 12 or index == 13 or index == 15)) then
      return p.footer or p.thanks or cfg.bodyColor
    end
    if index == 1 then return p.brand or cfg.bodyColor end
    if index == 3 or index == 9 then return p.label or cfg.bodyColor end
    if index == 6 then return p.music or p.label or cfg.bodyColor end
    if index == 4 or index == 7 or index == 10 then return p.credit or cfg.bodyColor end
    if (isEn and index == 12) or ((not isEn) and (index == 12 or index == 13)) then
      return p.thanks or cfg.bodyColor
    end
    if (isEn and index == 14) or ((not isEn) and index == 15) then
      return p.copyright or cfg.bodyColor
    end
    if s == 'Slotbound' then return p.brand or cfg.bodyColor end
    if s == '제작' or s == 'Created by' or s == '制作' or s == 'Special Thanks' then return p.label or cfg.bodyColor end
    if s == '스테이지 음악' or s == 'Stage Music' or s == 'ステージ音楽' then return p.music or p.label or cfg.bodyColor end
    if s == '김민 / Optima Arch' or s == 'Min Kim / Optima Arch'
        or s == '류형준' or s == 'Hyeongjun Lyu' or s == 'ミン・キム / Optima Arch' or s == 'リュ・ヒョンジュン' or s == 'Tsiya' then
      return p.credit or cfg.bodyColor
    end
    if s == '플레이해주셔서' or s == '감사합니다.' or s == '플레이해주셔서 감사합니다.'
        or s == 'Thank you for playing.' or s == '遊んでいただき' or s == 'ありがとうございます。' or s == '遊んでいただきありがとうございます。' then
      return p.thanks or cfg.bodyColor
    end
    if s:sub(1, 2) == '© ' then return p.copyright or cfg.bodyColor end
    return cfg.bodyColor
  end

  drawLineIn(titleFont, title, tx, twArea, ty, titleScale, cfg.titleColor, 0)

  local oldX, oldY, oldW, oldH = love.graphics.getScissor()
  if cfg.clip ~= false then
    local sx = screenScaleX or screenScale or 1
    local sy = screenScaleY or screenScale or 1
    love.graphics.setScissor(
      math.floor((screenOffsetX or 0) + ax * sx + 0.5),
      math.floor((screenOffsetY or 0) + bodyY * sy + 0.5),
      math.floor(aw * sx + 0.5),
      math.floor(bodyHClip * sy + 0.5)
    )
  end

  local function drawBodyBlock(startY)
    local y = startY
    for i, line in ipairs(body) do
      if tostring(line or '') == '' then
        y = y + blankGap
      else
        drawLine(bodyFont, line, y, bodyScale, bodyLineColor(line, i))
        y = y + bodyH + lineGap
      end
    end
  end
  drawBodyBlock(yStart)
  drawBodyBlock(yStart + contentH + resetGap)

  love.graphics.setScissor(oldX, oldY, oldW, oldH)
  if uiState._creditsTextEditor and uiState._creditsTextEditor.active then
    local b = { x = ax, y = ay, w = aw, h = ah }
    love.graphics.setColor(0.95, 0.90, 0.55, 0.18 * a)
    love.graphics.rectangle('fill', b.x, b.y, b.w, b.h)
    love.graphics.setColor(0.98, 0.92, 0.58, 0.95 * a)
    love.graphics.rectangle('line', b.x + 0.5, b.y + 0.5, b.w - 1, b.h - 1)
    love.graphics.setColor(0.98, 0.92, 0.58, 1 * a)
    local hs = 5
    love.graphics.rectangle('fill', b.x + b.w - hs, b.y + b.h - hs, hs, hs)
    love.graphics.rectangle('fill', b.x + b.w - hs, b.y + math.floor(b.h * 0.5) - 2, hs, hs)
    love.graphics.rectangle('fill', b.x + math.floor(b.w * 0.5) - 2, b.y + b.h - hs, hs, hs)
    local btn = { x = b.x + math.floor((b.w - 64) * 0.5 + 0.5), y = b.y + b.h + 8, w = 64, h = 16 }
    uiState._creditsTextEditor.saveRect = btn
    love.graphics.setColor(0.18, 0.15, 0.20, 0.88 * a)
    love.graphics.rectangle('fill', btn.x, btn.y, btn.w, btn.h)
    love.graphics.setColor(0.72, 0.66, 0.74, 0.95 * a)
    love.graphics.rectangle('line', btn.x + 0.5, btn.y + 0.5, btn.w - 1, btn.h - 1)
    love.graphics.setColor(0.88, 0.84, 0.76, 1 * a)
    local label = isEn and 'Save' or '저장'
    local f = love.graphics.getFont()
    local tw = f and f:getWidth(label) or 0
    local th = f and f:getHeight() or 10
    love.graphics.print(label, math.floor(btn.x + (btn.w - tw) * 0.5), math.floor(btn.y + (btn.h - th) * 0.5 - 1))
    if (uiState._creditsTextEditor.savedUntil or 0) > now then
      love.graphics.setColor(0.78, 0.95, 0.72, 1 * a)
      love.graphics.print(isEn and 'Saved' or '저장됨', btn.x + btn.w + 6, btn.y + 1)
    end
  end
  love.graphics.setColor(1, 1, 1, 1)
  if prevFont then love.graphics.setFont(prevFont) end
end

local function __slotCreditsPointInRect(x, y, r)
  return r and x and y and x >= r.x and x <= r.x + r.w and y >= r.y and y <= r.y + r.h
end

function __slotGetCreditsEditorRect(uiState, imgCreditsBg, bgX, bgY, bgScale)
  local cfg = uiState and uiState.pauseOverlay and uiState.pauseOverlay.creditsText
  if not (cfg and imgCreditsBg) then return nil end
  local area = cfg.scrollArea or {}
  local scalePos = (cfg.scaleWithBackground == false) and 1 or (bgScale or 1)
  return {
    x = math.floor((bgX or 0) + ((area.x or 0) * scalePos) + (cfg.offsetX or 0) + 0.5),
    y = math.floor((bgY or 0) + ((area.y or 0) * scalePos) + (cfg.offsetY or 0) + 0.5),
    w = math.max(1, math.floor(((area.w or imgCreditsBg:getWidth()) * scalePos) + 0.5)),
    h = math.max(1, math.floor(((area.h or imgCreditsBg:getHeight()) * scalePos) + 0.5)),
    bgX = bgX or 0,
    bgY = bgY or 0,
    scale = scalePos,
  }
end

function __slotSaveCreditsTextTuning(uiState)
  local cfg = uiState and uiState.pauseOverlay and uiState.pauseOverlay.creditsText
  local area = cfg and cfg.scrollArea
  local fs = love and love.filesystem
  if not (cfg and area and fs and fs.write) then return false end
  local function n(v) return tonumber(v or 0) or 0 end
  local body = string.format(
    "return {\n  creditsText = {\n    bodyOnly = true,\n    scrollArea = { x = %.3f, y = %.3f, w = %.3f, h = %.3f },\n  },\n}\n",
    n(area.x), n(area.y), n(area.w), n(area.h)
  )
  return fs.write('credits_scroll_tuning.lua', body) == true
end

function __slotToggleCreditsTextEditor(uiState)
  if not uiState then return false end
  uiState._creditsTextEditor = uiState._creditsTextEditor or {}
  local ed = uiState._creditsTextEditor
  ed.active = not (ed.active == true)
  ed.drag = nil
  return true
end

function __slotHandleCreditsTextEditorMousePressed(uiState, imgCreditsBg, bgX, bgY, bgScale, mx, my, button)
  if button ~= 1 then return false end
  local ed = uiState and uiState._creditsTextEditor
  if not (ed and ed.active) then return false end
  if __slotCreditsPointInRect(mx, my, ed.saveRect) then
    if __slotSaveCreditsTextTuning(uiState) then
      ed.savedUntil = (love.timer and love.timer.getTime and love.timer.getTime() or 0) + 1.2
    end
    return true
  end
  local r = __slotGetCreditsEditorRect(uiState, imgCreditsBg, bgX, bgY, bgScale)
  if not r then return false end
  local hs = 8
  local mode
  if mx >= r.x + r.w - hs and my >= r.y + r.h - hs and mx <= r.x + r.w + hs and my <= r.y + r.h + hs then
    mode = 'resize-both'
  elseif mx >= r.x + r.w - hs and mx <= r.x + r.w + hs and my >= r.y and my <= r.y + r.h then
    mode = 'resize-w'
  elseif my >= r.y + r.h - hs and my <= r.y + r.h + hs and mx >= r.x and mx <= r.x + r.w then
    mode = 'resize-h'
  elseif __slotCreditsPointInRect(mx, my, r) then
    mode = 'move'
  end
  if not mode then return false end
  local cfg = uiState.pauseOverlay and uiState.pauseOverlay.creditsText
  local area = cfg and cfg.scrollArea
  if not area then return false end
  ed.drag = {
    mode = mode,
    mx = mx,
    my = my,
    x = area.x or 0,
    y = area.y or 0,
    w = area.w or r.w,
    h = area.h or r.h,
    scale = math.max(0.0001, r.scale or 1),
  }
  return true
end

function __slotHandleCreditsTextEditorMouseMoved(uiState, mx, my)
  local ed = uiState and uiState._creditsTextEditor
  local drag = ed and ed.drag
  local cfg = uiState and uiState.pauseOverlay and uiState.pauseOverlay.creditsText
  local area = cfg and cfg.scrollArea
  if not (drag and area) then return false end
  local dx = (mx - drag.mx) / drag.scale
  local dy = (my - drag.my) / drag.scale
  if drag.mode == 'move' then
    area.x = math.floor(drag.x + dx + 0.5)
    area.y = math.floor(drag.y + dy + 0.5)
  elseif drag.mode == 'resize-w' then
    area.w = math.max(24, math.floor(drag.w + dx + 0.5))
  elseif drag.mode == 'resize-h' then
    area.h = math.max(24, math.floor(drag.h + dy + 0.5))
  elseif drag.mode == 'resize-both' then
    area.w = math.max(24, math.floor(drag.w + dx + 0.5))
    area.h = math.max(24, math.floor(drag.h + dy + 0.5))
  end
  return true
end

function __slotHandleCreditsTextEditorMouseReleased(uiState)
  local ed = uiState and uiState._creditsTextEditor
  if not (ed and ed.drag) then return false end
  ed.drag = nil
  return true
end

function __slotGetCurrentCreditsBackgroundRect(uiState, assetsState)
  local st = uiState and uiState.pauseOverlayState
  local img = assetsState and assetsState.ui and assetsState.ui.creditsBackground
  local cfg = uiState and uiState.pauseOverlay and uiState.pauseOverlay.creditsBackground
  if not (st and st.active and img and cfg and cfg.enabled ~= false) then return nil end
  if st.settingsMode == true then return nil end
  local pendingSettings = st._settingsPending and (not st.settingsMode)
  local delaySettings = (uiState.pauseOverlay and uiState.pauseOverlay.settingsDelaySec) or 0.35
  local tPending = st._settingsT or 0
  local pPending = pendingSettings and math.min(1, tPending / math.max(0.0001, delaySettings)) or 0
  local fadeP = 1 - (1 - pPending) * (1 - pPending) * (1 - pPending)
  local s = cfg.scale or 1.0
  local bx = math.floor((cfg.offsetX or 0) + 0.5)
  local byBase = math.floor((cfg.offsetY or 0) + 0.5)
  local by = byBase - 28 * fadeP
  return { img = img, x = bx, y = math.floor((st.y or 0) + by + 0.5), scale = s }
end
-- Custom cursor
cursorImage = nil
cursorHotspotX, cursorHotspotY = 0, 0
_linuxGameCursorImageData = nil
_linuxGameCursorScale = nil
_linuxGameCursorAppliedScale = nil
-- Fully-transparent 1×1 hardware cursor; set once so macOS never shows the
-- system arrow even when the window regains focus or exits fullscreen.
_blankCursor = nil
function applyLinuxGameCursorHardware()
  if not (love and love.system and love.system.getOS and love.system.getOS() == 'Linux') then
    return false
  end
  if not (_linuxGameCursorImageData and love.mouse and love.mouse.newCursor and love.image) then
    return false
  end

  local scale = math.max(1, math.floor((screenScale or 1) + 0.5))
  if scale > 8 then scale = 8 end
  if _linuxGameCursorAppliedScale == scale then
    if love.mouse.setVisible then love.mouse.setVisible(true) end
    return true
  end

  local ok = pcall(function()
    local src = _linuxGameCursorImageData
    local sw, sh = src:getWidth(), src:getHeight()
    local dst = love.image.newImageData(sw * scale, sh * scale)
    for y = 0, (sh * scale) - 1 do
      local sy = math.floor(y / scale)
      for x = 0, (sw * scale) - 1 do
        local sx = math.floor(x / scale)
        dst:setPixel(x, y, src:getPixel(sx, sy))
      end
    end
    local hx = math.max(0, math.min(sw * scale - 1, math.floor((cursorHotspotX or 0) * scale + 0.5)))
    local hy = math.max(0, math.min(sh * scale - 1, math.floor((cursorHotspotY or 0) * scale + 0.5)))
    local c = love.mouse.newCursor(dst, hx, hy)
    love.mouse.setCursor(c)
    love.mouse.setVisible(true)
    _linuxGameCursorAppliedScale = scale
    _linuxGameCursorScale = scale
  end)
  return ok
end
backgroundMainImage = nil
backgroundSettingBarImage = nil
backgroundCoreImage = nil
backgroundCoreNumberImage = nil
backgroundSlotImage = nil
backgroundSlotColourFilterImage = nil
backgroundSlotRopeImage = nil
backgroundSymbolOddsImage = nil
backgroundSlotLeftImage = nil
backgroundMonsterBodyImage = nil
backgroundMonsterHeadShadowImage = nil
backgroundMonsterHeadImage = nil
backgroundMonsterHeadData = nil
backgroundMonsterHeadLaughImage = nil
backgroundMonsterHeadLaughData = nil
monsterHeadAnim = nil
backgroundMonsterEyeShineImage = nil      -- monstereyeshine.png (single sprite, drawn twice)
backgroundFiremanBgImage = nil            -- firemanbackground.png (full-screen)
backgroundFiremanBgData = nil             -- ImageData for alpha hit-test
firemanSpriteImage = nil                  -- fireman.png (20x20 frames)
firemanSpriteImageData = nil              -- ImageData for alpha hit-test
fireman = nil                             -- fireman sprite state/animations
backgroundShopBackgroundImage = nil       -- shopbackground.png (shown only in shop mode above paperfront)
backgroundShopInvenBackgroundImage = nil  -- shopbackgroundinvenbackground.png (inventory area overlay, above shopbackground)
shopkeeper = nil                          -- shopkeeper.png (63x68 x4 frames, 2x draw in shop mode)
backgroundShopInfoBackgroundImage = nil   -- shopbackgroundinfobackground.png (info overlay, must be above shopbackground & coreScrollMessage)
backgroundStoneQuestBackgroundImage = nil -- stonequestbackground.png (drawn in stone mode)
-- (Deprecated spin button sprites removed; using spinstick instead)
backgroundSpinBtnData = nil               -- item variable kept to avoid nil errors in older code paths
backgroundSpinBtnImage = nil
backgroundSpinBtnOutlineImage = nil
backgroundSpinBtnPressedImage = nil
backgroundSlotShadowImage = nil
backgroundWaveCounterImage = nil -- wavecounter.png (full-screen wave counter overlay)
-- ImageData for pixel-perfect hit-testing of item panel
backgroundItemPanelData = nil
backgroundItemPanelBrokenImage = nil
backgroundItemPanelShadowUncommonImage = nil
-- Character panel (always-visible at leftmost active slot)
backgroundCharacterPanelImage = nil
backgroundCharacterPanelData = nil
-- Cooltime overlay ImageData + visible (non-transparent) vertical bounds
backgroundItemPanelCooltimeData = nil
backgroundItemPanelCooltimeBBox = nil
-- Intro animation for slot background (drop -> bounce -> settle)
slotBgAnim = { y = 0, t = 0, state = 'init', dropDur = 0.85, bounceDur = 0.24, settleY = -10 }
-- Scroll intro animation (plays once when game starts; slides in after slot machine drops)
scrollIntroAnim = { active = false, t = 0, frame = 0, fps = 8, done = true, slideState = 'done', slideY = 0, slideT = 0, spinCountdown = 5, countdownModalPending = false, countdownModalTriggered = false, squashT = -1, pulseStartT = -1, countupAnim = nil }
-- Core background intro: hidden initially, then rises from bottom after slot drop completes
coreBgAnim = { y = 0, t = 0, state = 'wait', riseDur = 0.45 }
-- Absorb glow fade animation (smooth in/out with radius expansion)
absorbGlowAnim = { active = false, fadeT = 0, fadeDur = 0.6, radiusT = 0, radiusDur = 0.5, state = 'off' }

local function isWebBuild()
  return love and love.filesystem and love.filesystem.getInfo and love.filesystem.getInfo('web.flag', 'file') ~= nil
end

-- Copy fatal error text to clipboard and show an in-game error screen.
function love.errorhandler(msg)
  msg = tostring(msg)
  local trace = debug and debug.traceback and debug.traceback("", 2) or ""
  local full = ("SlotBound crashed:\n\n%s\n%s"):format(msg, trace)

  -- Auto-copy to clipboard (best-effort).
  if love and love.system and love.system.setClipboardText then
    pcall(love.system.setClipboardText, full)
  end

  -- Minimal error screen (blue background, readable text).
  if not (love and love.graphics and love.event) then
    return function() return end
  end

  pcall(function()
    if love.mouse and love.mouse.setVisible then love.mouse.setVisible(true) end
    if (not isWebBuild()) and love.audio and love.audio.stop then love.audio.stop() end
    if love.graphics and love.graphics.reset then love.graphics.reset() end
    if love.window and love.window.setMode then
      local w, h = 960, 540
      if love.graphics and love.graphics.getDimensions then
        local cw, ch = love.graphics.getDimensions()
        if cw and ch and cw > 0 and ch > 0 then w, h = cw, ch end
      end
      love.window.setMode(w, h, { resizable = true, vsync = 1 })
    end
  end)

  local function draw()
    local w, h = love.graphics.getDimensions()
    love.graphics.clear(0.10, 0.20, 0.65, 1.0)
    love.graphics.setColor(1, 1, 1, 1)
    local padding = 24
    local title = "오류가 발생했습니다. 오류 내용은 클립보드에 복사되었습니다."
    love.graphics.print(title, padding, padding)
    local y = padding + 28
    local wrapW = math.max(100, w - padding * 2)
    love.graphics.printf(full, padding, y, wrapW)
    love.graphics.print("ESC: 종료", padding, h - padding - 18)
  end

  return function()
    while true do
      love.event.pump()
      for e, a, b, c, d in love.event.poll() do
        if e == "quit" then return 1 end
        if e == "keypressed" and a == "escape" then return 1 end
      end
      love.graphics.origin()
      draw()
      love.graphics.present()
      if love.timer then love.timer.sleep(0.01) end
    end
  end
end


function resetAbsorbGlowAnim()
  absorbGlowAnim.active = false
  absorbGlowAnim.state = 'off'
  absorbGlowAnim.fadeT = 0
  absorbGlowAnim.radiusT = 0
  absorbGlowAnim.fadeDur = 0.6
  absorbGlowAnim.radiusDur = 0.5
end

-- Main menu BGM (global to avoid love.update upvalues)
MainMenuBgm = MainMenuBgm or { src = nil, path = 'src/audio/soundtrack/mainmenu.ogg' }
function ensureMainMenuBgm()
  if isWebBuild() then return end
  if MainMenuBgm.src then return end
  local ok, src = pcall(love.audio.newSource, MainMenuBgm.path, 'stream')
  if not ok or not src then
    local alt = 'audio/soundtrack/mainmenu.ogg'
    ok, src = pcall(love.audio.newSource, alt, 'stream')
    if ok and src then MainMenuBgm.path = alt end
  end
  if ok and src then
    if src.setLooping then src:setLooping(true) end
    MainMenuBgm.src = src
  end
end

-- Stage 1 BGM (global to avoid love.update upvalues)
Stage1Bgm = Stage1Bgm or { src = nil, path = 'src/audio/soundtrack/stage1.mp3' }
function ensureStage1Bgm()
  if isWebBuild() then return end
  if Stage1Bgm.src then return end
  local ok, src = pcall(love.audio.newSource, Stage1Bgm.path, 'stream')
  if not ok or not src then
    local alt = 'audio/soundtrack/stage1.mp3'
    ok, src = pcall(love.audio.newSource, alt, 'stream')
    if ok and src then Stage1Bgm.path = alt end
  end
  if ok and src then
    if src.setLooping then src:setLooping(true) end
    Stage1Bgm.src = src
  end
end

-- Stage 2 BGM (global to avoid love.update upvalues)
Stage2Bgm = Stage2Bgm or { src = nil, path = 'src/audio/soundtrack/stage2.mp3' }
function ensureStage2Bgm()
  if isWebBuild() then return end
  if Stage2Bgm.src then return end
  local ok, src = pcall(love.audio.newSource, Stage2Bgm.path, 'stream')
  if not ok or not src then
    local alt = 'audio/soundtrack/stage2.mp3'
    ok, src = pcall(love.audio.newSource, alt, 'stream')
    if ok and src then Stage2Bgm.path = alt end
  end
  if ok and src then
    if src.setLooping then src:setLooping(true) end
    Stage2Bgm.src = src
  end
end

-- Battle BGM (global to avoid love.update upvalues)
BattleBgm = BattleBgm or { src = nil, path = 'src/audio/soundtrack/battle.ogg' }
function ensureBattleBgm()
  if isWebBuild() then return end
  if BattleBgm.src then return end
  local ok, src = pcall(love.audio.newSource, BattleBgm.path, 'stream')
  if not ok or not src then
    local alt = 'audio/soundtrack/battle.ogg'
    ok, src = pcall(love.audio.newSource, alt, 'stream')
    if ok and src then BattleBgm.path = alt end
  end
  if ok and src then
    if src.setLooping then src:setLooping(true) end
    BattleBgm.src = src
  end
end

-- Judgement BGM (global to avoid love.update upvalues)
JudgementBgm = JudgementBgm or { src = nil, path = 'src/audio/soundtrack/judgement.ogg' }
function ensureJudgementBgm()
  if isWebBuild() then return end
  if JudgementBgm.src then return end
  local ok, src = pcall(love.audio.newSource, JudgementBgm.path, 'stream')
  if not ok or not src then
    local alt = 'audio/soundtrack/judgement.ogg'
    ok, src = pcall(love.audio.newSource, alt, 'stream')
    if ok and src then JudgementBgm.path = alt end
  end
  if ok and src then
    if src.setLooping then src:setLooping(true) end
    JudgementBgm.src = src
  end
end

-- Boss BGM (global to avoid love.update upvalues)
BossBgm = BossBgm or { src = nil, path = 'src/audio/soundtrack/boss.ogg' }
function ensureBossBgm()
  if isWebBuild() then return end
  if BossBgm.src then return end
  local ok, src = pcall(love.audio.newSource, BossBgm.path, 'stream')
  if not ok or not src then
    local alt = 'audio/soundtrack/boss.ogg'
    ok, src = pcall(love.audio.newSource, alt, 'stream')
    if ok and src then BossBgm.path = alt end
  end
  if ok and src then
    if src.setLooping then src:setLooping(true) end
    BossBgm.src = src
  end
end

-- BGM mixer (global to avoid love.update upvalues)
BgmMixState = BgmMixState or
  { menu = 0, stage1 = 0, stage2 = 0, battle = 0, judgement = 0, boss = 0, fadeSpeed = 0.7, gapDelay = 0, gapDur = 0.4, masterMul = 0.3, stage1VolumeMul = 1.08, stage2VolumeMul = 2.0, menuVolumeMul = 1.25, pauseMul = 1.0, pauseDuck = 0.55, pauseFadeSpeed = 1.8 }

-- Stone slot mod sound state for fading (global to avoid love.update upvalues)
StoneSlotModSoundState = { volume = 0, target = 0, fadeSpeed = 1.8 }

function updateStoneSlotModFade(dt)
  if isWebBuild() then return end
  local st = StoneSlotModSoundState
  local s = loadedAssets and loadedAssets.audio and loadedAssets.audio.stoneSlotMod
  if not (st and s) then return end

  local step = st.fadeSpeed * (dt or 0)
  if st.volume < st.target then
    st.volume = math.min(st.target, st.volume + step)
  elseif st.volume > st.target then
    st.volume = math.max(st.target, st.volume - step)
  end

  local baseGain = (loadedAssets and loadedAssets.audioBaseGain and loadedAssets.audioBaseGain.stoneSlotMod) or 1.0
  local masterSfx = (ui and ui.menuSettings and ui.menuSettings.sfxVolume) or 1.0
  s:setVolume(st.volume * baseGain * masterSfx)

  if st.volume <= 0 and st.target == 0 and s:isPlaying() then
    s:stop()
  end
end

function updateBgmMix(dt, curPhase, uiRef, bf)
  if isWebBuild() then return end
  local baseV = (uiRef and uiRef.menuSettings and uiRef.menuSettings.bgmVolume) or 1.0
  local bgmMul = (BgmMixState and BgmMixState.masterMul) or 1.0
  local pauseActive = (uiRef and uiRef.pauseOverlayState and uiRef.pauseOverlayState.active) == true
  local bfMode = bf and bf.mode or nil
  local inGame = (curPhase == 'spin' or curPhase == 'prep' or curPhase == 'battle')
      or (bfMode == 'battle')
  local selectedStage = tonumber((bf and (bf.stage or bf.currentStage)) or CurrentStage) or 1
  local targetMenu, targetStage1, targetStage2, targetBattle, targetJudgement, targetBoss = 0, 0, 0, 0, 0, 0
  if curPhase == 'menu' or curPhase == 'upgrade' then
    targetMenu = 1
  elseif inGame then
    -- Keep the selected stage BGM playing throughout all in-game phases.
    if selectedStage == 2 then
      targetStage2 = 1
    else
      targetStage1 = 1
    end
  end

  -- Detect BGM transitions and insert gap
  local prevTarget = BgmMixState._prevTarget or 'none'
  local curTarget = 'none'
  if targetBoss == 1 then
    curTarget = 'boss'
  elseif targetJudgement == 1 then
    curTarget = 'judgement'
  elseif targetBattle == 1 then
    curTarget = 'battle'
  elseif targetStage2 == 1 then
    curTarget = 'stage2'
  elseif targetStage1 == 1 then
    curTarget = 'stage1'
  elseif targetMenu == 1 then
    curTarget = 'menu'
  end
  -- If switching between menu and in-game, or between stage1 and battle, start gap timer
  if ((prevTarget == 'stage1' and (curTarget == 'battle' or curTarget == 'judgement' or curTarget == 'boss'))
        or ((prevTarget == 'battle' or prevTarget == 'judgement' or prevTarget == 'boss') and curTarget == 'stage1')
        or (prevTarget == 'battle' and (curTarget == 'judgement' or curTarget == 'boss'))
        or (prevTarget == 'judgement' and (curTarget == 'battle' or curTarget == 'boss'))
        or (prevTarget == 'boss' and (curTarget == 'battle' or curTarget == 'judgement'))
        or (prevTarget == 'menu' and (curTarget == 'stage1' or curTarget == 'stage2' or curTarget == 'battle'))
        or ((prevTarget == 'stage1' or prevTarget == 'stage2' or prevTarget == 'battle' or prevTarget == 'judgement' or prevTarget == 'boss') and curTarget == 'menu')) then
    if BgmMixState._transitionGap == nil then
      BgmMixState._transitionGap = BgmMixState.gapDur or 0.4
    end
  end
  BgmMixState._prevTarget = curTarget

  -- During gap: fade out old, don't fade in new yet
  local inGap = (BgmMixState._transitionGap or 0) > 0
  if inGap then
    BgmMixState._transitionGap = BgmMixState._transitionGap - (dt or 0)
    if BgmMixState._transitionGap <= 0 then
      BgmMixState._transitionGap = nil
    end
    -- During gap, target everything to 0 except menu
    if curTarget ~= 'menu' then
      targetStage1 = 0
      targetStage2 = 0
      targetBattle = 0
      targetJudgement = 0
      targetBoss = 0
    end
  end

  local function approach(cur, tgt, step)
    if cur < tgt then
      cur = cur + step
      if cur > tgt then cur = tgt end
    elseif cur > tgt then
      cur = cur - step
      if cur < tgt then cur = tgt end
    end
    return cur
  end
  local step = (BgmMixState.fadeSpeed or 0.7) * (dt or 0)
  BgmMixState.menu = approach(BgmMixState.menu or 0, targetMenu, step)
  if (targetStage1 or 0) > (BgmMixState.stage1 or 0) then
    BgmMixState.stage1 = targetStage1
  else
    BgmMixState.stage1 = approach(BgmMixState.stage1 or 0, targetStage1, step)
  end
  if (targetStage2 or 0) > (BgmMixState.stage2 or 0) then
    BgmMixState.stage2 = targetStage2
  else
    BgmMixState.stage2 = approach(BgmMixState.stage2 or 0, targetStage2, step)
  end
  BgmMixState.battle = approach(BgmMixState.battle or 0, targetBattle, step)
  BgmMixState.judgement = approach(BgmMixState.judgement or 0, targetJudgement, step)
  BgmMixState.boss = approach(BgmMixState.boss or 0, targetBoss, step)

  local pauseTarget = pauseActive and (BgmMixState.pauseDuck or 0.45) or 1.0
  local pauseStep = (BgmMixState.pauseFadeSpeed or 1.8) * (dt or 0)
  BgmMixState.pauseMul = approach(BgmMixState.pauseMul or 1.0, pauseTarget, pauseStep)
  local v = baseV * bgmMul * (BgmMixState.pauseMul or 1.0)

  -- Menu BGM
  if BgmMixState.menu > 0 then ensureMainMenuBgm() end
  local m = MainMenuBgm and MainMenuBgm.src
  if m then
    if m.setLooping then m:setLooping(true) end
    if m.setVolume then m:setVolume(v * (BgmMixState.menuVolumeMul or 1.25) * BgmMixState.menu) end
    if m.isPlaying and (not m:isPlaying()) and (BgmMixState.menu > 0.001) then m:play() end
    if m.isPlaying and m:isPlaying() and (BgmMixState.menu <= 0.0005) then m:stop() end
  end

  -- Stage 1 BGM
  if BgmMixState.stage1 > 0 then ensureStage1Bgm() end
  local s1 = Stage1Bgm and Stage1Bgm.src
  if s1 then
    if s1.setLooping then s1:setLooping(true) end
    if s1.setVolume then s1:setVolume(v * (BgmMixState.stage1VolumeMul or 1.0) * BgmMixState.stage1) end
    if s1.isPlaying and (not s1:isPlaying()) and (BgmMixState.stage1 > 0.001) then s1:play() end
    if s1.isPlaying and s1:isPlaying() and (BgmMixState.stage1 <= 0.0005) then s1:stop() end
  end

  -- Stage 2 BGM
  if BgmMixState.stage2 > 0 then ensureStage2Bgm() end
  local s2 = Stage2Bgm and Stage2Bgm.src
  if s2 then
    if s2.setLooping then s2:setLooping(true) end
    if s2.setVolume then s2:setVolume(v * (BgmMixState.stage2VolumeMul or 1.0) * BgmMixState.stage2) end
    if s2.isPlaying and (not s2:isPlaying()) and (BgmMixState.stage2 > 0.001) then s2:play() end
    if s2.isPlaying and s2:isPlaying() and (BgmMixState.stage2 <= 0.0005) then s2:stop() end
  end

  -- Battle BGM
  if BgmMixState.battle > 0 then ensureBattleBgm() end
  local b = BattleBgm and BattleBgm.src
  if b then
    if b.setLooping then b:setLooping(true) end
    if b.setVolume then b:setVolume(v * BgmMixState.battle) end
    if b.isPlaying and (not b:isPlaying()) and (BgmMixState.battle > 0.001) then b:play() end
    if b.isPlaying and b:isPlaying() and (BgmMixState.battle <= 0.0005) then b:stop() end
  end

  -- Judgement BGM
  if BgmMixState.judgement > 0 then ensureJudgementBgm() end
  local j = JudgementBgm and JudgementBgm.src
  if j then
    if j.setLooping then j:setLooping(true) end
    if j.setVolume then j:setVolume(v * BgmMixState.judgement) end
    if j.isPlaying and (not j:isPlaying()) and (BgmMixState.judgement > 0.001) then j:play() end
    if j.isPlaying and j:isPlaying() and (BgmMixState.judgement <= 0.0005) then j:stop() end
  end

  -- Boss BGM
  if BgmMixState.boss > 0 then ensureBossBgm() end
  local bo = BossBgm and BossBgm.src
  if bo then
    if bo.setLooping then bo:setLooping(true) end
    if bo.setVolume then bo:setVolume(v * BgmMixState.boss) end
    if bo.isPlaying and (not bo:isPlaying()) and (BgmMixState.boss > 0.001) then bo:play() end
    if bo.isPlaying and bo:isPlaying() and (BgmMixState.boss <= 0.0005) then bo:stop() end
  end
end

-- Core background number overlay: slides in from left after core background appears
coreNumAnim = { x = 0, t = 0, state = 'wait', slideDur = 0.45, fromX = 0, startAfter = 'rise', startDelay = 0 }
slot = nil
battlefield = nil
loadedAssets = nil
spinCount = 0
coreSelectionsMade = 0
coreFreeRerollsRemaining = 0
lastLayout = nil
pendingBattle = { active = false, t = 0, delay = 0 } -- deprecated by Start Button system
-- Pre-battle wave timer (for UI overlay around battle-ready icon)
waveTimer = { t = 0, dur = 60, state = 'countdown', fadeT = 0, fadeDur = 0.6, appearT = 0, appearDur = 0.35 }

local function getPrepTimerDuration()
  local bonus = (upgradeScene and upgradeScene.getPrepTimeBonusSec and upgradeScene.getPrepTimeBonusSec()) or 0
  return 60 + math.max(0, tonumber(bonus) or 0)
end

local function getStartingGold()
  local bonus = (upgradeScene and upgradeScene.getStartGoldBonus and upgradeScene.getStartGoldBonus()) or 0
  return 450 + math.max(0, tonumber(bonus) or 0)
end

local function getComebackGoldBonus()
  return (upgradeScene and upgradeScene.getComebackGoldBonus and upgradeScene.getComebackGoldBonus()) or 0
end

local function getCoreFreeRerollBonus()
  return (upgradeScene and upgradeScene.getCoreFreeRerollBonus and upgradeScene.getCoreFreeRerollBonus()) or 0
end

local function getFirstCoreSpinReqDelta()
  return (upgradeScene and upgradeScene.getFirstCoreSpinReqDelta and upgradeScene.getFirstCoreSpinReqDelta()) or 0
end

function hasFirstCoreUncommonGuarantee()
  return ((upgradeScene and upgradeScene.getFirstCoreUncommonGuarantee
    and upgradeScene.getFirstCoreUncommonGuarantee()) or 0) > 0
end

local function getShopFirstRerollDiscount()
  return (upgradeScene and upgradeScene.getShopFirstRerollDiscount and upgradeScene.getShopFirstRerollDiscount()) or 0
end

local function getItemShopInitialRerollCost()
  local discount = math.max(0, math.floor(tonumber(getShopFirstRerollDiscount()) or 0))
  return math.max(0, 2 - discount)
end

function getItemInventoryCapacity()
  local add = (upgradeScene and upgradeScene.getItemInventoryAdd and upgradeScene.getItemInventoryAdd()) or 0
  add = math.max(0, math.floor(tonumber(add) or 0))
  return math.min(8, 6 + add)
end

function getItemRefundRate()
  return (upgradeScene and upgradeScene.getItemRefundRate and upgradeScene.getItemRefundRate()) or 0.5
end

local function isPrepTimerDisabled()
  return (upgradeScene and upgradeScene.isPrepTimerDisabled and upgradeScene.isPrepTimerDisabled()) == true
end

local function grantTacticalInterest()
  local maxBonus = (upgradeScene and upgradeScene.getMaxInterestBonus and upgradeScene.getMaxInterestBonus()) or 0
  maxBonus = math.max(0, tonumber(maxBonus) or 0)
  if maxBonus <= 0 then return 0 end

  local heldGold = math.max(0, tonumber(coins) or 0)
  local bonus = math.min(maxBonus, math.floor(heldGold / 100) * 10)
  if bonus <= 0 then return 0 end

  coins = math.max(0, heldGold + bonus)
  if ui then ui.coinsBalanceTarget = coins end
  if addCoinPopup then addCoinPopup(bonus) end
  return bonus
end

local function beginBattleWithInterest(area)
  if _G.Render2 and _G.Render2.closeDpsWindow then
    _G.Render2.closeDpsWindow(ui, false)
  end
  grantTacticalInterest()
  battlefield:beginBattle(area)
end

-- Phase management: 'spin' -> 'prep' (Start Button) -> 'battle'
phase = 'menu'
-- Current selected stage (1-based). Used for BGM routing even before wave id is set.
CurrentStage = CurrentStage or 1
-- Persisted first-reach state for Originite gate rewards.
-- Shape: [stage][difficulty][gateIndex] = true, where gateIndex = wave / 5.
OriginiteFirstReachedGates = OriginiteFirstReachedGates or {}
-- Upgrade transition state
upgradeTransition = {
  active = false,
  state = 'idle', -- 'in', 'out'
  t = 0,
  dur = 0.15,     -- Even faster transition (was 0.3)
  cx = 0,
  cy = 0,
  maxR = 0
}

-- Display-mode transition (windowed <-> fullscreen/borderless).
-- Fades to black, switches, then fades back to avoid screen-tearing on macOS.
displayModeTransition = {
  active    = false,
  phase     = 'idle',  -- 'fade_in' | 'switch' | 'fade_out'
  alpha     = 0,
  fadeDur   = 0.12,    -- seconds for each fade half
  t         = 0,
  targetMode = nil,    -- 'fullscreen' | 'windowed' | 'borderless'
  -- Saved virtual mouse coords to restore after switch
  vx = 0, vy = 0,
}

function getBorderlessDesktopArea()
  local okFfi, ffi = pcall(require, 'ffi')
  if okFfi and ffi then
    pcall(function()
      ffi.cdef [[
        int GetSystemMetrics(int nIndex);
      ]]
    end)
    local okLoad, user32 = pcall(ffi.load, 'user32')
    if okLoad and user32 then
      local w = tonumber(user32.GetSystemMetrics(0))
      local h = tonumber(user32.GetSystemMetrics(1))
      if w and h and w > 0 and h > 0 then return 0, 0, w, h end
    end
  end
  if love.window and love.window.getDesktopDimensions then
    local ok, w, h = pcall(love.window.getDesktopDimensions)
    if ok and w and h and w > 0 and h > 0 then return 0, 0, w, h end
  end
  return 0, 0, 1280, 720
end

function applyDisplayMode(mode)
  local v = (mode == 'fullscreen' or mode == 'borderless') and mode or 'windowed'
  if v == 'fullscreen' then
    if love.window and love.window.setFullscreen then
      love.window.setFullscreen(true, 'desktop')
    end
    return
  end

  local w, h = 1280, 720
  local wx, wy = 0, 0
  local borderless = false
  if v == 'borderless' then
    wx, wy, w, h = getBorderlessDesktopArea()
    wx = (wx or 0) - 1
    wy = (wy or 0) - 1
    w = (w or 1280) + 2
    h = (h or 720) + 2
    borderless = true
  end
  if love.window and love.window.setMode then
    pcall(love.window.setMode, w, h, {
      fullscreen = false,
      fullscreentype = 'desktop',
      borderless = borderless,
      resizable = false,
      vsync = 1,
      highdpi = true,
      usedpiscale = false,
    })
  elseif love.window and love.window.setFullscreen then
    love.window.setFullscreen(false)
  end
  if borderless and love.window and love.window.setPosition then
    pcall(love.window.setPosition, wx or 0, wy or 0)
  end
end

-- Sudden-death (judgement/boss) alert banner helpers.
-- NOTE: Lua 5.1 has a hard cap on upvalues per function; keep these as globals
-- so love.update doesn't capture additional locals.
SuddenDeathAlertBanner = SuddenDeathAlertBanner or {}

-- D-2/D-1 슬라이드 정보창 비활성화 (심판까지 남은 수는 judgementWavesLeftHud 텍스트만 사용)
function SuddenDeathAlertBanner.start(uiRef, bf)
  return
end

function SuddenDeathAlertBanner.sandboxTrigger(uiRef, bf)
  return
end

function SuddenDeathAlertBanner.update(uiRef, dt)
  if not (uiRef and uiRef._suddenDeathAlertBanner) then return end
  local banner = uiRef._suddenDeathAlertBanner
  local cfg = uiRef.suddenDeathAlert or {}
  uiRef.suddenDeathAlertState = uiRef.suddenDeathAlertState or {}

  -- Hold timer controls whether the banner should be visible (spring handles motion)
  banner.holdT = (banner.holdT or 0) + (dt or 0)
  if (banner.show == true) and ((banner.holdT or 0) >= (banner.holdDur or 2.0)) then
    banner.show = false
  end

  -- Spring update (match info overlay feel)
  local spring = cfg.spring or {}
  local k = (spring.k or 90)
  local d = (spring.damping or 12)
  local maxV = (spring.maxVel or 2000)
  local hiddenY = (uiRef.infoOverlay and uiRef.infoOverlay.hiddenY) or ((cfg.hiddenY ~= nil) and cfg.hiddenY) or
      -((uiRef.virtual and uiRef.virtual.H) or 128)
  local visibleY = (uiRef.infoOverlay and uiRef.infoOverlay.visibleY) or ((cfg.visibleY ~= nil) and cfg.visibleY) or 0
  local target = (banner.show == true) and visibleY or hiddenY

  local st = uiRef.suddenDeathAlertState
  local y = st.y or hiddenY
  local v = st.v or 0
  local a = (target - y) * k - d * v
  v = v + a * (dt or 0)
  if maxV and maxV > 0 then
    if v > maxV then v = maxV elseif v < -maxV then v = -maxV end
  end
  y = y + v * (dt or 0)
  st.y, st.v = y, v

  -- Banner is considered active while visible OR still sliding out
  banner.active = (banner.show == true) or (y > hiddenY + 0.5)

  -- Cleanup when fully hidden
  local eps = (cfg.snapEps or 0.5)
  if banner.show ~= true and math.abs(v) < 0.02 and math.abs(y - hiddenY) < eps then
    uiRef._suddenDeathAlertBanner = nil
  end
end

local function setUpgradeTransitionCenterToMenuUpgrade(ui)
  local rect = mainMenu and mainMenu.upgradeRect or nil
  if rect then
    upgradeTransition.cx = rect.x + rect.w / 2
    upgradeTransition.cy = rect.y + rect.h / 2
  else
    upgradeTransition.cx = (ui and ui.virtual and ui.virtual.W or 1280) / 2
    upgradeTransition.cy = (ui and ui.virtual and ui.virtual.H or 720) / 2
  end
  -- Calculate max radius to cover screen
  local w = (ui and ui.virtual and ui.virtual.W or 1280)
  local h = (ui and ui.virtual and ui.virtual.H or 720)
  local dx = math.max(upgradeTransition.cx, w - upgradeTransition.cx)
  local dy = math.max(upgradeTransition.cy, h - upgradeTransition.cy)
  upgradeTransition.maxR = math.sqrt(dx * dx + dy * dy)
end

-- Forward declaration so the menu->game transition can call it.
local resetIntroAnimations

-- Menu -> In-game transition (stage select / play): fade out -> brief black -> fade in
menuPlayTransition = {
  active = false,
  state = 'idle', -- 'out' | 'black' | 'in'
  t = 0,
  durOut = 0.26,
  hold = 0.00,
  durIn = 0.26,
  stage = 1
}

function menuPlayEaseInOutCubic(u)
  u = math.max(0, math.min(1, u or 0))
  if u < 0.5 then
    return 4 * u * u * u
  end
  local k = -2 * u + 2
  return 1 - (k * k * k) / 2
end

function menuPlayFadeAlpha()
  if not (menuPlayTransition and menuPlayTransition.active) then return 0 end
  local st = menuPlayTransition.state
  if st == 'out' then
    local u = (menuPlayTransition.durOut and menuPlayTransition.durOut > 0) and
        (menuPlayTransition.t / menuPlayTransition.durOut) or 1
    return menuPlayEaseInOutCubic(u)
  elseif st == 'black' then
    return 1
  elseif st == 'in' then
    local u = (menuPlayTransition.durIn and menuPlayTransition.durIn > 0) and
        (menuPlayTransition.t / menuPlayTransition.durIn) or 1
    return 1 - menuPlayEaseInOutCubic(u)
  end
  return 0
end

function drawMenuPlayFadeOverlay()
  local a = menuPlayFadeAlpha()
  if not a or a <= 0 then return end
  local w, h = love.graphics.getDimensions()
  love.graphics.setShader()
  -- Match in-game clear color (#2e222f) to avoid harsh black flicker.
  love.graphics.setColor(46 / 255, 34 / 255, 47 / 255, math.max(0, math.min(1, a)))
  love.graphics.rectangle('fill', 0, 0, w, h)
  love.graphics.setColor(1, 1, 1, 1)
end

-- Black overlay drawn on top of everything during windowed<->fullscreen switch.
-- Called after setCanvas() so it draws directly to the screen framebuffer.
function drawDisplayModeTransitionOverlay()
  if not displayModeTransition or not displayModeTransition.active then return end
  local a = displayModeTransition.alpha or 0
  if a <= 0 then return end
  local w, h = love.graphics.getDimensions()
  love.graphics.setShader()
  love.graphics.setColor(0, 0, 0, math.max(0, math.min(1, a)))
  love.graphics.rectangle('fill', 0, 0, w, h)
  love.graphics.setColor(1, 1, 1, 1)
end

local function maybeShowWindowAfterRender()
  if not windowShowPending then return end
  -- If it's a number, countdown to ensure we have rendered a few frames
  if type(windowShowPending) == 'number' and windowShowPending > 0 then
    windowShowPending = windowShowPending - 1
    return
  end

  -- Now show the window using standard API
  if love.window and love.window.setVisible then
    if not love.window.isVisible() then
      love.window.setVisible(true)
    end
  elseif love.window and love.window.show then
    -- Fallback for item/custom builds
    pcall(love.window.show)
  end
  windowShowPending = false
end

function startMenuPlayTransition(stage, difficulty)
  if menuPlayTransition.active then return end
  -- Ensure previous run result overlays never leak into a fresh run from menu.
  if ui then
    ui._victorySprite = nil
    ui._defeatSprite = nil
  end
  local s = tonumber(stage or 1) or 1
  s = math.max(1, math.floor(s))
  menuPlayTransition.stage = s
  menuPlayTransition.difficulty = tonumber(difficulty or 1) or 1
  CurrentStage = s
  menuPlayTransition.active = true
  menuPlayTransition.state = 'out'
  menuPlayTransition.t = 0

  -- If stage select overlay is open, start closing it under the fade.
  if phase == 'menu' and mainMenu and mainMenu.isStageSelectOpen and mainMenu.isStageSelectOpen() then
    -- if mainMenu.closeStageSelect then mainMenu.closeStageSelect() end
  end
end

function updateMenuPlayTransition(dt)
  if not menuPlayTransition.active then return end
  menuPlayTransition.t = (menuPlayTransition.t or 0) + (dt or 0)
  if menuPlayTransition.state == 'out' then
    if menuPlayTransition.t >= (menuPlayTransition.durOut or 0) then
      -- Switch while fully faded.
      local stage = menuPlayTransition.stage or 1
      local difficulty = menuPlayTransition.difficulty or 1
      if battlefield then
        battlefield.gameOver = false
        battlefield.gameClear = false
        battlefield.clearWaveTarget = nil
        battlefield.clearRewardGranted = false
        battlefield.originiteEarnedThisRun = 0
        battlefield._earlyBaseShieldUsed = false
        battlefield._comebackGuaranteedSpinUsed = false
        battlefield._comebackGuaranteedSpinPending = false
        battlefield.gameOverT = 0
        if battlefield.wave then
          -- Stage 2 currently reuses Open Forest gameplay; only the battlefield background changes.
          local gameplayStage = (stage == 2) and 1 or stage
          battlefield.wave.id = gameplayStage - 1
        end
        battlefield.stage = stage
        battlefield.currentStage = stage
        battlefield.difficulty = difficulty
        -- Permanent upgrades define the run's starting values. Apply them before
        -- entering gameplay so they are not presented as an in-run stat gain.
        battlefield.baseHP = 5 + ((upgradeScene.getBaseHPBonus and upgradeScene.getBaseHPBonus()) or 0)
        battlefield._prevBaseHP = battlefield.baseHP
        coins = getStartingGold()
        displayCoins = coins
        if ui then
          ui._hpCountImpact = { value = battlefield.baseHP }
          ui.coinsBalanceTarget = coins
        end
      end
      if _G.Render2 and _G.Render2.resetDpsWindow then
        _G.Render2.resetDpsWindow(ui, battlefield)
      end
      phase = 'spin'
      if waveTimer then
        waveTimer.dur = getPrepTimerDuration()
        waveTimer.t = 0
        waveTimer.state = 'countdown'
      end
      -- Ensure no previous-run sudden-death alert banner leaks into a new run.
      if ui then
        ui._suddenDeathAlertBanner = nil
        ui.suddenDeathAlertState = nil
      end
      resetIntroAnimations()
      -- Enter tutorial-pending state immediately so no spin can slip through
      -- while the entrance animations are playing behind the fade.
      if Tutorial and Tutorial.beginForRun then
        Tutorial.beginForRun(stage, difficulty, ui)
      end
      if (menuPlayTransition.hold or 0) > 0 then
        menuPlayTransition.state = 'black'
      else
        menuPlayTransition.state = 'in'
      end
      menuPlayTransition.t = 0
    end
  elseif menuPlayTransition.state == 'black' then
    if menuPlayTransition.t >= (menuPlayTransition.hold or 0) then
      menuPlayTransition.state = 'in'
      menuPlayTransition.t = 0
    end
  elseif menuPlayTransition.state == 'in' then
    if menuPlayTransition.t >= (menuPlayTransition.durIn or 0) then
      menuPlayTransition.active = false
      menuPlayTransition.state = 'idle'
      menuPlayTransition.t = 0
    end
  end
end

-- Preparation Phase UX state
prepIdleT = 0    -- time since last action in prep
heartbeatT = 0   -- button pulse timer
uiLocked = false -- retained for compatibility (not used)
-- Micro screen shake on battle start (no flash)
startShake = { active = false, t = 0, dur = 0.20, amp = 1.5 }
lastBattleMode = 'spin'
tooltip = nil
drag = { active = false, ref = nil, ox = 0, oy = 0 }
-- Sandbox: drag the spinstick hit area overlay (right-click)
spinHitRectDrag = { active = false, ox = 0, oy = 0 }
econ = constants.economy or {}
coins = getStartingGold()
-- Separate shop currency: 정수 (starts at 0)
jungsu = 0
-- Displayed 정수 amount (animates toward target)
displayJungsu = 0
jungsuAnim = { t = 0, start = 0, target = 0, active = false }
-- Displayed coin amount (animates toward real coins)
displayCoins = 0
coinAnim = { t = 0, start = 0, target = 0, active = false }
spinsInWave = 0
-- Spin cap per wave to prevent infinite spins; shown on UI using pink number font
spinsLeft = 6
paidBought = 0
paidSpinsInWave = 0
-- Spin pricing: starts at 100 and increases by 50 after each spin
spinCost = 100
spinCostStep = 50
lastSpinWasPaid = false
lastSpinWasFirstPaid = false
lastPaidSpinCost = 0
lastPaidSpinCoinsBefore = 0
lastPaidSpinIndex = 0
lastPaidSpinCostIncreaseApplied = 0
-- Bank of free spin credits (consumed before charging coins)
freeSpinCredits = 0
nudgeSpinDiscountPending = false
-- Forward declaration so handlers defined earlier can call it
local tryStartSpin
local openCoreSelectModal

local function getCoreSpinIntervalForOrder(order)
  order = math.max(1, math.floor(tonumber(order or 1) or 1))
  local intervals = { 5, 10, 10, 15, 15, 15, 20, 20 }
  local interval = intervals[order] or 25
  if order == 1 then
    interval = interval + math.floor(tonumber(getFirstCoreSpinReqDelta()) or 0)
  end
  return math.max(1, interval)
end

local function getNextCoreSpinCountdown()
  return getCoreSpinIntervalForOrder((coreSelectionsMade or 0) + 1)
end

local function resolveJokerLineSymbol(a, b, c)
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

local function resetCoreSpinCountdownAfterSelection()
  if not scrollIntroAnim then return end
  local nextCountdown = getNextCoreSpinCountdown()
  scrollIntroAnim.spinCountdown = nextCountdown
  scrollIntroAnim.countupAnim = {
    target = nextCountdown,
    current = nextCountdown,
    tickT = 0,
    stamped = false,
    stampT = love.timer.getTime(),
  }
  scrollIntroAnim.countdownModalPending = false
  scrollIntroAnim.countdownModalTriggered = false
end

-- Grouping popups to save upvalues; global to avoid Lua 5.1 upvalue limit
coinPopups = {}
jungsuPopups = {} -- Popups for essence (jungsu)
hpPopups = {}     -- Popups for baseHP decrement
spinBtnPressed = false
-- Gentle slot spin shake (kept tiny and smoothed)
spinShake = { t = 0, amp = 0, x = 0, y = 0 }
-- Slow horizontal sway as if hanging and moving in the wind
slotSway = { t = 0, x = 0, period = 8.0, ampPx = 0 }
-- One-shot impact shake applied to the slot background when spin starts (press)
spinPressShake = { active = false, t = 0, dur = 0.18, ampPx = 3, freq = 8, y = 0 }
-- Feedback when a spin is rejected because the player cannot afford its price.
spinGoldDenyFX = { active = false, t = 0, dur = 0.34, ampPx = 3, freq = 19, x = 0 }
-- Spinstick animation state (replaces item spin button animation): plays once per click
spinStickAnim = { playing = false, t = 0, frame = 1, speed = 0.05 }
function playRollingSound()
  if ui and ui.pauseOverlayState and ui.pauseOverlayState.active then return end
  local s = loadedAssets and loadedAssets.audio and loadedAssets.audio.rolling
  if s then
    if s.setLooping then s:setLooping(true) end
    if s.setPitch then s:setPitch(0.85) end
    if not s:isPlaying() then s:play() end
  end
end

function stopRollingSound()
  local s = loadedAssets and loadedAssets.audio and loadedAssets.audio.rolling
  if s and s:isPlaying() then s:stop() end
end

function playStoneSlotModSound()
  if ui and ui.pauseOverlayState and ui.pauseOverlayState.active then return end
  local s = loadedAssets and loadedAssets.audio and loadedAssets.audio.stoneSlotMod
  if s then
    if s.setLooping then s:setLooping(true) end
    if not s:isPlaying() then
      s:play()
      s:setVolume(0)
      if StoneSlotModSoundState then StoneSlotModSoundState.volume = 0 end
    end
    if StoneSlotModSoundState then StoneSlotModSoundState.target = 1.0 end
  end
end

function stopStoneSlotModSound()
  if StoneSlotModSoundState then StoneSlotModSoundState.target = 0 end
end

function stopSlotMachineSounds()
  stopRollingSound()
  stopStoneSlotModSound()
  local a = loadedAssets and loadedAssets.audio
  if a then
    local list = { a.reelStop, a.leverSound }
    for _, s in ipairs(list) do
      if s and s.isPlaying and s:isPlaying() then s:stop() end
    end
  end
end

function stopHolyRaySound()
  local s = loadedAssets and loadedAssets.audio and loadedAssets.audio.holyRay
  if s and s.isPlaying and s:isPlaying() then s:stop() end
  if battlefield and battlefield._holyRayFade then
    battlefield._holyRayFade = nil
  end
end

function playUnitEnteringSound()
  if ui and ui.pauseOverlayState and ui.pauseOverlayState.active then return end
  if battlefield and battlefield.mode ~= 'spin' then return end
  local s = loadedAssets and loadedAssets.audio and loadedAssets.audio.unitEntering
  if s then
    local baseVol = (ui and ui.menuSettings and ui.menuSettings.sfxVolume) or 1.0
    local baseGain = (loadedAssets and loadedAssets.audioBaseGain and loadedAssets.audioBaseGain.unitEntering) or 1.0
    if s.setVolume then s:setVolume(baseVol * baseGain) end
    if s.isPlaying and s:isPlaying() then s:stop() end
    s:play()
  end
end

function playWoodDropSound()
  local s = loadedAssets and loadedAssets.audio and loadedAssets.audio.woodDrop
  if s then
    local baseVol = (ui and ui.menuSettings and ui.menuSettings.sfxVolume) or 1.0
    local baseGain = (loadedAssets and loadedAssets.audioBaseGain and loadedAssets.audioBaseGain.woodDrop) or 1.0
    if s.setVolume then s:setVolume(baseVol * baseGain) end
    if s.setPitch then s:setPitch(1.0) end
    if s.isPlaying and s:isPlaying() then s:stop() end
    s:play()
  end
end

function scheduleSfx(delaySec, fn)
  if not ui then return end
  ui._sfxTimers = ui._sfxTimers or {}
  table.insert(ui._sfxTimers, { t = delaySec or 0, fn = fn })
end

function playButtonHoverSound()
  local s = loadedAssets and loadedAssets.audio and loadedAssets.audio.buttonHover
  if s then
    local baseVol = (ui and ui.menuSettings and ui.menuSettings.sfxVolume) or 1.0
    if s.setVolume then s:setVolume(baseVol * 1.6) end
    if s.isPlaying and s:isPlaying() then s:stop() end
    s:play()
  end
end

function playButtonClickSound()
  local s = loadedAssets and loadedAssets.audio and loadedAssets.audio.buttonClick
  if s then
    local baseVol = (ui and ui.menuSettings and ui.menuSettings.sfxVolume) or 1.0
    if s.setVolume then s:setVolume(baseVol * 1.6) end
    if s.isPlaying and s:isPlaying() then s:stop() end
    s:play()
  end
end

function playWoodDropSoundDelayed(delaySec)
  scheduleSfx(delaySec or 0.20, playWoodDropSound)
end

function playWoodUpSound()
  local s = loadedAssets and loadedAssets.audio and loadedAssets.audio.woodDropUp
  if s then
    local baseVol = (ui and ui.menuSettings and ui.menuSettings.sfxVolume) or 1.0
    local baseGain = (loadedAssets and loadedAssets.audioBaseGain and loadedAssets.audioBaseGain.woodDropUp) or 1.0
    if s.setVolume then s:setVolume(baseVol * baseGain) end
    if s.setPitch then s:setPitch(0.75) end
    if s.isPlaying and s:isPlaying() then s:stop() end
    s:play()
  end
end

function triggerSlotDropSound()
  if slotBgAnim and slotBgAnim._dropSfxPlayed then return end
  if slotBgAnim then
    slotBgAnim._playDropSfx = playWoodDropSound
    slotBgAnim._dropSfxPlayed = false
    slotBgAnim._dropSfxPending = true
    slotBgAnim._dropSfxT = 0
    slotBgAnim._dropSfxDelay = 2.80
  end
end

nudgeBtnAnims = {
  { active = false, t = 0, dur = 0.3 },
  { active = false, t = 0, dur = 0.3 },
  { active = false, t = 0, dur = 0.3 },
}
-- Brief squash/stretch of slot background when revealing 3rd+ winning lines
slotBgSquash = { active = false, t = 0, dur = 0.40, sx = 1.0, sy = 1.0 }
-- Brief vibration for the slot machine during 3rd+ line squash
slotBgJitter = { active = false, t = 0, dur = 0.22, ampPx = 2.0, freq = 16, axis = 'xy', x = 0, y = 0 }
-- Whole-screen shake for 3rd/4th/5th line hits
screenLineShake = { active = false, t = 0, dur = 0.16, ampPx = 1.2, freq = 22, axis = 'xy', x = 0, y = 0 }
-- Over-cap blink for slot background (broken red blink when unit count > max)
local slotOverBlink = { active = false, t = 0, speedHz = 2.2, minAlpha = 0.20, maxAlpha = 0.65, enabled = true }
local slotColourFilterFlash = { active = false, t = 0, dur = 0.46, grade = 'normal', color = { 1, 1, 1 } }
local function getSlotColourFilterFlashColor(grade)
  if grade == 'advanced' then return { 0.50, 1.00, 0.50 } end
  if grade == 'rare' then return { 0.30, 0.70, 1.00 } end
  if grade == 'legendary' then return { 1.00, 0.76, 0.16 } end
  if grade == 'prism' then return { 1.00, 0.95, 1.00 } end
  return nil
end
local function triggerSlotColourFilterFlash(grade)
  local color = getSlotColourFilterFlashColor(grade)
  if not color then return end
  
  -- Grade-specific durations (in seconds) to keep higher rarities visible longer
  local dur = 0.46
  if grade == 'prism' then
    dur = 1.6
  elseif grade == 'legendary' then
    dur = 1.0
  elseif grade == 'rare' then
    dur = 0.8
  elseif grade == 'advanced' then
    dur = 0.65
  end
  
  slotColourFilterFlash.active = true
  slotColourFilterFlash.t = 0
  slotColourFilterFlash.dur = dur
  slotColourFilterFlash.grade = grade
  slotColourFilterFlash.color = color
end
local function smoothSlotFlashAlpha(u, grade)
  u = math.max(0, math.min(1, u or 0))
  
  -- Create a smooth asymmetric attack/decay curve:
  -- - Fast attack (fade-in) to peak
  -- - Smooth peak with no flat plateau
  -- - Gradual decay (fade-out) to 0
  local attack = (grade == 'prism') and 0.25 or 0.20
  local intensity = 0
  
  if u < attack then
    local t = u / attack
    intensity = t * t * (3 - 2 * t) -- smoothstep rise
  else
    local t = (u - attack) / (1 - attack)
    intensity = 1 - t * t * (3 - 2 * t) -- smoothstep decay
  end
  
  -- Lower peak opacities to preserve slot background texture details
  local peak = 0.35
  if grade == 'prism' then
    peak = 0.45      -- Rainbow filter: highly visible but lets background details shine through
  elseif grade == 'legendary' then
    peak = 0.38
  elseif grade == 'rare' then
    peak = 0.28
  elseif grade == 'advanced' then
    peak = 0.20
  end
  
  return peak * intensity
end
-- Heart overlay intro animation (drops after slot finishes)
local heartDropAnim = {
  y = 0,
  t = 0,
  state = 'idle',
  dropDur = (slotBgAnim and slotBgAnim.dropDur) or 0.85,
  bounceDur = (slotBgAnim and slotBgAnim.bounceDur) or
      0.24,
  settleY = (slotBgAnim and slotBgAnim.settleY) or -6
}
-- Heart horizontal shake on BaseHP decrement
local heartShake = { active = false, t = 0, dur = 0.22, ampPx = 2, freq = 20, jx = 0 }
local baseDamageDanger = { active = false, t = 0, dur = 0.34, intensity = 0, alpha = 0 }
-- Heart idle vertical bob phase timer
local heartIdleT = 0
-- Monster head idle vertical bob timer
local monsterHeadIdleT = 0
-- Eyeshine FX state (jackpot): scale-in then sustain while banner is active
local eyesShineFX = { active = false, t = 0, dur = 0.35, scaleFrom = 0.10, scaleTo = 1.00, fadeIn = 0.25, pulseT = 0, sustainUntilBannerEnd = false, seenBanner = false }
-- Onboarding: guarantee at least one unit within the first 3 spins of the session
local first3Guarantee = { active = true, spins = 0, won = false }
local pureWinPity = { missedWaves = 0, currentWaveWon = false, currentWaveHadSpin = false, guaranteePending = false }
local getSpinPrice

local function resetPureWinPity()
  pureWinPity = { missedWaves = 0, currentWaveWon = false, currentWaveHadSpin = false, guaranteePending = false }
end

local function estimatePureWinPityFutureSpinCount()
  local remaining = math.max(0, math.floor(tonumber(spinsLeft or 0) or 0))
  if remaining <= 0 then return 0 end

  local savedSpinCost = spinCost
  local savedCoins = coins
  local savedNudgeDiscount = nudgeSpinDiscountPending
  local simSpinCost = (tonumber(spinCost or 0) or 0)
  local simCoins = math.max(0, tonumber(coins or 0) or 0)
  local simCredits = math.max(0, math.floor(tonumber(freeSpinCredits or 0) or 0))
  local simNudgeDiscount = (nudgeSpinDiscountPending == true)
  if lastSpinWasPaid then
    simSpinCost = simSpinCost + math.max(0, tonumber(spinCostStep or 0) or 0)
  end

  local count = 0
  while remaining > 0 do
    if simCredits > 0 then
      simCredits = simCredits - 1
      count = count + 1
      remaining = remaining - 1
    else
      spinCost = simSpinCost
      coins = simCoins
      nudgeSpinDiscountPending = simNudgeDiscount
      local price = math.max(0, tonumber(getSpinPrice() or 0) or 0)
      if simCoins < price then break end
      simCoins = simCoins - price
      count = count + 1
      remaining = remaining - 1
      simSpinCost = simSpinCost + math.max(0, tonumber(spinCostStep or 0) or 0)
      simNudgeDiscount = false
    end
  end

  spinCost = savedSpinCost
  coins = savedCoins
  nudgeSpinDiscountPending = savedNudgeDiscount
  return count
end

local function armPureWinPityIfNeeded(isStoneSpin)
  if isStoneSpin then return end
  if not (pureWinPity and pureWinPity.guaranteePending) then return end
  if slot then
    local futureSpins = estimatePureWinPityFutureSpinCount()
    local opportunities = math.max(1, futureSpins + 1)
    if futureSpins <= 0 or love.math.random() < (1 / opportunities) then
      slot.forceWinOnce = true
      pureWinPity.guaranteePending = false
    end
  end
end

local function notePureSpinResult(result)
  pureWinPity = pureWinPity or {}
  pureWinPity.currentWaveHadSpin = true
  if result and result.checked and result.won then
    pureWinPity.currentWaveWon = true
  end
end

local function finishPureWinPityWave()
  pureWinPity = pureWinPity or {}
  if pureWinPity.currentWaveHadSpin then
    if pureWinPity.currentWaveWon then
      pureWinPity.missedWaves = 0
      pureWinPity.guaranteePending = false
    else
      pureWinPity.missedWaves = (pureWinPity.missedWaves or 0) + 1
      if pureWinPity.missedWaves >= 2 then
        pureWinPity.missedWaves = 0
        pureWinPity.guaranteePending = true
      end
    end
  end
  pureWinPity.currentWaveWon = false
  pureWinPity.currentWaveHadSpin = false
end
-- Forward declaration so key handlers can call before the definition below
local firemanSetAnim
-- Forward declarations for helpers used in love.draw before their definitions
local getFiremanRect, getFiremanDrawParams, hitTestFiremanSpriteAlpha, hitTestFiremanBackgroundSeatAlpha

-- Stage Start Cinematic Banner
stageIntroBanner = {
  active = false,
  state = 'idle', -- 'enter' | 'hold' | 'exit' | 'idle'
  t = 0,
  durEnter = 0.35,
  durHold = 1.5,
  durExit = 0.35,
  stage = 1,
  difficulty = 1,
  maxH = 64
}

local function bannerEaseOutCubic(t)
  return 1 - math.pow(1 - t, 3)
end

local function bannerEaseInCubic(t)
  return t * t * t
end

function triggerStageIntroBanner(stage, difficulty)
  stageIntroBanner.active = true
  stageIntroBanner.state = 'enter'
  stageIntroBanner.t = 0
  stageIntroBanner.stage = stage or (battlefield and battlefield.stage) or 1
  stageIntroBanner.difficulty = difficulty or (battlefield and battlefield.difficulty) or 1
end

-- Reset intro animations (slot bg drop, core bg rise, number slide, heart drop)
resetIntroAnimations = function()
  if not (ui and ui.virtual) then return end
  -- Slot background starts above the screen and drops
  if slotBgAnim then
    slotBgAnim.y = -ui.virtual.H
    slotBgAnim.t = 0
    slotBgAnim.state = 'drop'
    slotBgAnim._dropSfxPlayed = nil
    triggerSlotDropSound()
  end
  -- Core background waits below, then rises after slot settles
  if coreBgAnim then
    coreBgAnim.y = ui.virtual.H
    coreBgAnim.t = 0
    coreBgAnim.state = 'wait'
  end
  -- Core number overlay starts off-screen to the left
  if coreNumAnim then
    coreNumAnim.x = -ui.virtual.W
    coreNumAnim.t = 0
    coreNumAnim.state = 'wait'
  end
  -- Heart overlay starts above and drops after slot settles
  if heartDropAnim then
    heartDropAnim.y = -ui.virtual.H
    heartDropAnim.t = 0
    heartDropAnim.state = 'wait'
  end
  -- Scroll intro animation: wait for slot machine to finish dropping, then slide in
  if scrollIntroAnim then
    scrollIntroAnim.active = false
    scrollIntroAnim.t = 0
    scrollIntroAnim.frame = 0
    scrollIntroAnim.done = false
    scrollIntroAnim.slideState = 'wait'
    scrollIntroAnim.slideY = -50
    scrollIntroAnim.slideT = 0
    scrollIntroAnim.spinCountdown = getNextCoreSpinCountdown()
    scrollIntroAnim.countdownModalPending = false
    scrollIntroAnim.countdownModalTriggered = false
  end
  -- Ensure grid sticks to slot bg from the first frame after reset
  ui.slot = ui.slot or {}
  ui.slot.bgAnimX = 0
  ui.slot.bgAnimY = slotBgAnim and slotBgAnim.y or 0

  if phase == 'spin' then
    local currentStage = (battlefield and battlefield.stage) or 1
    local currentDifficulty = (battlefield and battlefield.difficulty) or 1
    triggerStageIntroBanner(currentStage, currentDifficulty)
  end
end

openCoreSelectModal = function(opts)
  opts = opts or {}
  if not ui then return false end
  if ui._coreSelect and ui._coreSelect.active then return true end

  local ok, Cores = pcall(require, 'src.game.cores')
  if not ok or not Cores or not Cores.offer then return false end

  local curWid = (battlefield and battlefield.wave and battlefield.wave.id) or 0
  local coreSelectOrder = (coreSelectionsMade or 0) + 1
  local cached = ui._coreSelectOffersCache
  local offers
  if cached and cached.waveId == curWid and cached.order == coreSelectOrder and cached.offers then
    offers = cached.offers
  else
    local list = Cores.offer(3, coreSelectOrder, hasFirstCoreUncommonGuarantee())
    offers = { list[1], list[2], list[3] }
    ui._coreSelectOffersCache = { waveId = curWid, order = coreSelectOrder, offers = offers }
  end

  local hasAny = false
  for i = 1, 3 do
    if offers[i] then
      hasAny = true
      break
    end
  end
  if not hasAny then return false end

  local baseRerollCost = math.max(1, math.floor(tonumber(ui._coreSelectRerollCost ~= nil and ui._coreSelectRerollCost or 1) or 1))
  local usesUpgradeFreeReroll = (coreFreeRerollsRemaining or 0) > 0 and baseRerollCost > 0
  ui._coreSelect = {
    active = true,
    startT = love.timer.getTime(),
    offers = offers,
    fromCountdown = opts.fromCountdown == true,
    rerollCost = usesUpgradeFreeReroll and 0 or baseRerollCost,
    _paidRerollCost = baseRerollCost,
    _usesUpgradeFreeReroll = usesUpgradeFreeReroll,
  }
  if ui._coreMsg and ui._coreMsg.typeStartT and ui._coreMsg.phase == 'hold' then
    ui._coreSelect.typeElapsed = love.timer.getTime() - ui._coreMsg.typeStartT
  end
  return true
end

local function applyCorePostEvaluate(result)
  local ok, Cores = pcall(require, 'src.game.cores')
  if not (ok and Cores and Cores.applyPostEvaluate and slot) then return end
  local ctx = {
    grid = slot.grid,
    waveId = battlefield and battlefield.wave and battlefield.wave.id or 0,
    isPaidSpin = (lastSpinWasPaid == true),
    isFirstPaidSpin = (lastSpinWasPaid == true and lastSpinWasFirstPaid == true),
    paidSpinIndex = lastPaidSpinIndex,
    deferAnimation = true,
  }
  local plan = Cores.applyPostEvaluate(result, ctx)
  if type(plan) == 'table' and plan.reels and slot.startMultiReelRespin then
    local function startMultiRespin()
      slot:startMultiReelRespin(plan.reels, {
        delay = 0,
        timing = {
          stopAt = 0.34,
          vmax = 20,
          accelTime = 0.10,
          decelTime = 0.22,
          settleTime = 0.18,
        },
        twistedBellReroll = plan.key == 'TwistedBell',
      })
      playRollingSound()
    end
    local inst = plan.inst
    if inst and ui then
      local cfg = ui.coreEquipped and ui.coreEquipped.preSpin or {}
      ui._preSpinSeq = {
        active = true,
        queue = { inst },
        i = 1,
        phase = 'init',
        t = 0,
        moveSec = cfg.moveSec or 0.25,
        holdSec = cfg.holdSec or 0.30,
        returnSec = cfg.returnSec or 0.25,
        shake = cfg.shake or { ampPx = 2.0, freqHz = 9.0, quantize = true, pixelStep = 1 },
        pendingPaid = false,
        onComplete = startMultiRespin,
      }
      return true
    end
    startMultiRespin()
    return true
  elseif type(plan) == 'table' and plan.col and plan.newSymbol and slot.startSingleReelRespin then
    local col = tonumber(plan.col) or 2
    local target = {}
    for row = 1, 3 do
      target[row] = slot.grid and slot.grid[row] and slot.grid[row][col]
    end
    target[tonumber(plan.row or 2) or 2] = plan.newSymbol
    local function startBellRespin()
      slot:startSingleReelRespin(col, target, {
        delay = 0,
        timing = {
          stopAt = 0.34,
          vmax = 20,
          accelTime = 0.10,
          decelTime = 0.22,
          settleTime = 0.18,
        }
      })
      playRollingSound()
    end
    local inst = plan.inst
    if inst and ui then
      local cfg = ui.coreEquipped and ui.coreEquipped.preSpin or {}
      ui._preSpinSeq = {
        active = true,
        queue = { inst },
        i = 1,
        phase = 'init',
        t = 0,
        moveSec = cfg.moveSec or 0.25,
        holdSec = cfg.holdSec or 0.30,
        returnSec = cfg.returnSec or 0.25,
        shake = cfg.shake or { ampPx = 2.0, freqHz = 9.0, quantize = true, pixelStep = 1 },
        pendingPaid = false,
        onComplete = startBellRespin,
      }
      return true
    end
    startBellRespin()
    return true
  elseif plan == true then
    slot.previousWinningLines = result and result.winningLines or nil
    return true
  end
  return false
end

-- Helper: spawn units with per-unit core conversions (e.g., Stellar Blessing prism conversion)
-- Applies per-unit conversion chance to prism (specialJackpot5th=true) when active via slot._coreSpinMods.prismConvertChance
-- Preserves existing jackpot tagging and stat buffs; splits batch spawns so only some convert.
local function spawnWithPrism(sym, count, opts)
  if not battlefield or not battlefield.spawn then return end
  local n = math.max(0, tonumber(count or 0) or 0)
  if n <= 0 then return end
  local baseOpts = opts -- may be nil
  -- If caller forces a grade (sandbox), spawn as-is and bypass prism conversion logic
  if baseOpts and baseOpts.grade then
    if baseOpts.grade == 'prism' and baseOpts.specialJackpot5th ~= true then
      baseOpts.specialJackpot5th = true
    end
    playUnitEnteringSound()
    battlefield:spawn(sym, n, baseOpts)
    return
  end
  -- If caller already marks as jackpot-foil, do not alter; spawn as-is
  if baseOpts and baseOpts.specialJackpot5th == true then
    playUnitEnteringSound()
    battlefield:spawn(sym, n, baseOpts)
    return
  end
  local p = 0
  if slot and slot._coreSpinMods and tonumber(slot._coreSpinMods.prismConvertChance or 0) then
    p = math.max(0, math.min(1, slot._coreSpinMods.prismConvertChance or 0))
  end
  if p <= 0 then
    playUnitEnteringSound()
    battlefield:spawn(sym, n, baseOpts)
    return
  end
  -- Roll per unit
  local nPrism, nNorm = 0, 0
  for i = 1, n do
    if love.math.random() < p then nPrism = nPrism + 1 else nNorm = nNorm + 1 end
  end
  -- Shallow-copy helper for opts
  local function copyOpts(t)
    if not t then return nil end
    local o = {}
    for k, v in pairs(t) do o[k] = v end
    return o
  end
  if nNorm > 0 then
    playUnitEnteringSound()
    battlefield:spawn(sym, nNorm, baseOpts)
  end
  if nPrism > 0 then
    local prismOpts = copyOpts(baseOpts) or {}
    prismOpts.specialJackpot5th = true
    playUnitEnteringSound()
    battlefield:spawn(sym, nPrism, prismOpts)
    -- UI: pulse Stellar Blessing on first successful conversion this spin
    if slot and slot._coreSpinMods and (not slot._coreSpinMods._stellarPulseUsed) then
      local ok, Cores = pcall(require, 'src.game.cores')
      if ok and Cores and Cores.getActive then
        local list = Cores.getActive() or {}
        local now = love.timer.getTime and love.timer.getTime() or 0
        for _, inst in ipairs(list) do
          if inst and inst.key == 'StellarBlessing' then
            inst._uiTrigger = true
            inst._uiPulseT0 = now
            inst._uiPulseDur = 0.6
          end
        end
      end
      slot._coreSpinMods._stellarPulseUsed = true
    end
  end
end

-- Lock spinning in the last N seconds before battle start
local PRE_BATTLE_LOCK_SECS = 2.5
local function spinDisabledByPreBattle()
  if isPrepTimerDisabled() then return false end
  local timer = battlefield and battlefield.waveTimer
  if not timer or not timer.dur or timer.dur <= 0 then return false end
  -- During fade to battle, always lock
  if timer.state == 'fading' then return true end
  -- In countdown, lock when remaining time is within threshold
  local remaining = (timer.dur or 0) - (timer.t or 0)
  return remaining <= PRE_BATTLE_LOCK_SECS
end

-- Session play time (seconds), accumulates only during active gameplay (not paused/modals)
local sessionPlayTimeSec = 0

-- Format seconds as HH:MM:SS
local function formatHMS(sec)
  sec = math.max(0, math.floor(sec or 0))
  local h = math.floor(sec / 3600)
  local m = math.floor((sec % 3600) / 60)
  local s = sec % 60
  local function pad(n) return (n < 10) and ("0" .. tostring(n)) or tostring(n) end
  return pad(h) .. ":" .. pad(m) .. ":" .. pad(s)
end

-- Compute current spin price considering passive bonuses.
function getSpinPrice()
  local base = math.max(0, tonumber(spinCost or 0) or 0)
  local discount = 0
  -- Random Option 15: VIP Pass (매 라운드 첫 스핀 비용 -20%)
  -- Applies when spinCost is at its base starting value for the wave
  local startCost = 100
  if econ and econ.spins and econ.spins.paidStartCost then
    startCost = econ.spins.paidStartCost
  end

  if base == startCost then
    local hasVIP = false
    if battlefield and battlefield.rosterUnits then
      for _, ru in ipairs(battlefield.rosterUnits) do
        if ru and ru.randomOptions then
          for _, opt in ipairs(ru.randomOptions) do
            if opt and opt.id == "15" then
              hasVIP = true
              break
            end
          end
        end
        if hasVIP then break end
      end
    end
    if hasVIP then
      -- VIP Pass gives a 20% discount on the first spin.
      -- We add it to existing discounts or take the max?
      -- Given it's a Legendary random option, it should probably stack or be significant.
      -- The existing item logic uses math.max, but let's make it additive for now
      -- to ensure the player feels the benefit specifically on the first spin.
      discount = discount + 0.20
    end
  end

  do
    local ok, Cores = pcall(require, 'src.game.cores')
    if ok and Cores and Cores.getSpinPriceDiscount then
      local wid = battlefield and battlefield.wave and battlefield.wave.id or 0
      discount = discount + math.max(0, tonumber(Cores.getSpinPriceDiscount(wid, {
        coins = coins,
        nextPaidSpinIndex = (paidSpinsInWave or 0) + 1,
      }) or 0) or 0)
    end
  end

  if discount > 0 then
    -- Floor after discount to keep integer pricing
    base = math.floor(base * (1.0 - discount))
    if base < 0 then base = 0 end
  end

  do
    local ok, Cores = pcall(require, 'src.game.cores')
    if ok and Cores and Cores.getSpinPriceFlatReduction then
      local wid = battlefield and battlefield.wave and battlefield.wave.id or 0
      local flatReduction = math.max(0, tonumber(Cores.getSpinPriceFlatReduction(wid, { coins = coins }) or 0) or 0)
      base = math.max(0, base - flatReduction)
    end
  end

  if nudgeSpinDiscountPending then
    base = math.max(0, base - 50)
  end

  if discount > 0 then
    local price = base
    if price < 0 then price = 0 end
    return price
  end
  return base
end

local function getItemPurchasePrice(def, existingItem)
  if not def then return nil end
  local nextLevel = ((existingItem and existingItem.level) or 0) + 1
  if type(def.prices) == 'table' then
    return def.prices[nextLevel] or def.prices[#def.prices] or def.price
  end
  return def.price
end

local function getItemInvestedPrice(def)
  if not def then return 0 end
  local level = math.max(1, math.floor(tonumber(def.level or 1) or 1))
  if type(def.prices) == 'table' then
    local total = 0
    for i = 1, level do
      total = total + (def.prices[i] or def.prices[#def.prices] or def.price or 0)
    end
    return total
  end
  return (def.price or 0) * level
end

-- Unified spin start handler (keyboard/mouse): consumes free spin if available,
-- otherwise pays coins; decrements spinsLeft immediately so UI updates; bumps
-- next spin price only for paid spins.
tryStartSpin = function(trigger)
  if uiLocked then return false end
  if Tutorial and ((Tutorial.isPending and Tutorial.isPending())
        or (Tutorial.isActive and Tutorial.isActive())) then
    return false
  end
  if Tutorial and Tutorial.isRunning and Tutorial.isRunning()
      and not (Tutorial.canSpin and Tutorial.canSpin()) then
    return false
  end
  -- Do not accept any spin input until the slot machine has fully finished
  -- its entrance drop and settling bounce.
  if slotBgAnim and slotBgAnim.state ~= 'done' then return false end
  -- Block spin entirely when machine is "broken" (over max unit count)
  if slotOverBlink and slotOverBlink.active and ui and ui.slotBlink and (ui.slotBlink.lockSpin ~= false) then
    return false
  end
  -- Block initiating or queueing a spin while pre-spin core animation is running
  if ui and ui._preSpinSeq and ui._preSpinSeq.active then
    return false
  end
  -- Block spin during battle only (allow spins during pre-battle countdown/fade)
  -- NEW: Block spin while a previous winning sequence is still spawning units line-by-line.
  -- This prevents cancelling remaining unit spawns by starting a new spin early.
  if slot and slot.result and slot.result.winSeq and slot.result.winSeq.active then
    return false
  end
  if battlefield.mode == 'battle' or battlefield.gameOver then return false end
  if slot.spin.active then return false end
  local sa = ui and ui._stoneActivated
  -- Treat as a "stone spin" only while the stone is armed (waiting for the spin).
  -- During fadeout (after the stone spin), spins should behave normally.
  local isStoneSpin = (sa and sa.active and (sa.phase == 'fadein' or sa.phase == 'active')) or false
  if (not isStoneSpin) and (spinsLeft or 0) <= 0 then return false end
  -- Require either a free credit or enough coins
  local hasCredit = (freeSpinCredits or 0) > 0
  if not hasCredit then
    local priceNow = getSpinPrice()
    if coins < priceNow then
      spinGoldDenyFX.active = true
      spinGoldDenyFX.t = 0
      spinGoldDenyFX.x = 0
      return false
    end
  end

  -- Any action resets prep idle timer
  prepIdleT = 0

  -- Apply payment/credit
  local usedFree = false
  if hasCredit then
    freeSpinCredits = (freeSpinCredits or 0) - 1
    usedFree = true
    lastSpinWasPaid = false
    lastSpinWasFirstPaid = false
    lastPaidSpinCost = 0
    lastPaidSpinCoinsBefore = 0
    lastPaidSpinIndex = 0
    lastPaidSpinCostIncreaseApplied = 0
  else
    local priceNow = getSpinPrice()
    lastPaidSpinCoinsBefore = coins
    coins = coins - priceNow
    if priceNow > 0 then addCoinPopup(-priceNow) end
    lastSpinWasPaid = true
    lastSpinWasFirstPaid = ((paidSpinsInWave or 0) == 0)
    paidSpinsInWave = (paidSpinsInWave or 0) + 1
    lastPaidSpinCost = priceNow
    lastPaidSpinIndex = paidSpinsInWave
    lastPaidSpinCostIncreaseApplied = 0
    nudgeSpinDiscountPending = false
  end

  -- Decrement remaining spins immediately (reflect in UI right away)
  -- BUT: stone-activated spins must not consume the wave spin quota.
  if not isStoneSpin then
    spinsLeft = math.max(0, (spinsLeft or 0) - 1)
  end

  -- Comeback Lever: consume the once-per-run pending guarantee on the next valid spin.
  if battlefield and battlefield._comebackGuaranteedSpinPending then
    slot.forceWinOnce = true
    battlefield._comebackGuaranteedSpinPending = false
  end

  armPureWinPityIfNeeded(isStoneSpin)

  -- Onboarding guarantee: force win on exactly the 3rd spin if not yet won
  if first3Guarantee.active and (first3Guarantee.spins + 1) == 3 and not first3Guarantee.won then
    slot.forceWinOnce = true
  end

  -- Stone activation: guarantee at least 1 winner when stone is active
  -- Also override unit grade probabilities with stone probs
  do
    if sa and sa.active and sa.probs then
      slot.forceWinOnce = true
      -- Override constants.unitGrades.probabilities with stone's probs
      local constants = require('src.data.constants')
      if constants and constants.unitGrades and constants.unitGrades.probabilities then
        -- Save original probs if not already saved
        if not sa._origProbs then
          sa._origProbs = {}
          for k, v in pairs(constants.unitGrades.probabilities) do
            sa._origProbs[k] = v
          end
        end
        -- Apply stone probs
        for k, v in pairs(sa.probs) do
          constants.unitGrades.probabilities[k] = v
        end
      end
    end
  end

  -- Spin-start FX
  do
    local sp = (ui and ui.slot and ui.slot.spinPressFX) or {}
    local emulateIndex = tonumber(sp.emulateLineIndex or 3) or 3
    local opts = {
      squash = { ampMul = (sp.squash and sp.squash.ampMul) or 1.0, durMul = (sp.squash and sp.squash.durMul) or 1.0 },
      jitter = { ampMul = (sp.jitter and sp.jitter.ampMul) or 1.0, durMul = (sp.jitter and sp.jitter.durMul) or 1.0, freqMul = (sp.jitter and sp.jitter.freqMul) or 1.0, axis = sp.jitter and sp.jitter.axis },
      screenShake = { ampMul = (sp.screenShake and sp.screenShake.ampMul) or 1.0, durMul = (sp.screenShake and sp.screenShake.durMul) or 1.0, freqMul = (sp.screenShake and sp.screenShake.freqMul) or 1.0, axis = sp.screenShake and sp.screenShake.axis }
    }
    triggerLineHitFX(emulateIndex, opts)
  end

  -- Apply Core spin modifiers for this spin
  do
    local ok, Cores = pcall(require, 'src.game.cores')
    if ok and Cores and Cores.prepareSpin then
      local ctx = {
        waveId = battlefield and battlefield.wave and battlefield.wave.id or 0,
        isPaidSpin = (lastSpinWasPaid == true),
        isFirstSpin = ((spinsInWave or 0) == 0),
        isFirstPaidSpin = (lastSpinWasPaid == true and lastSpinWasFirstPaid == true),
        spinIndexInWave = (spinsInWave or 0) + 1,
        paidSpinIndex = lastPaidSpinIndex,
        paidCost = lastPaidSpinCost,
        spinCostStep = spinCostStep,
        coinsBeforeSpin = lastPaidSpinCoinsBefore,
      }
      slot._coreSpinMods = Cores.prepareSpin(ctx)
      -- If a core requested an exact number of winning lines, apply via slot sandbox override
      if slot and slot._coreSpinMods and tonumber(slot._coreSpinMods.forceExactWinningLines or 0) and (slot._coreSpinMods.forceExactWinningLines or 0) > 0 then
        slot.sandboxNextWinLines = math.max(0, math.min(5, math.floor(slot._coreSpinMods.forceExactWinningLines)))
      end
      -- If a core requested a guaranteed win (non-jackpot), arm the one-shot flag on the slot
      if slot and slot._coreSpinMods and (slot._coreSpinMods.forceWinOnce == true) then
        slot.forceWinOnce = true
      end

      -- Build pre-spin core activation animation queue (eligible and in inventory order)
      do
        local cfg = ui and ui.coreEquipped and ui.coreEquipped.preSpin
        local enabled = cfg and (cfg.enabled ~= false)
        if enabled then
          local list = Cores.getActive and Cores.getActive() or {}
          local excludeSet = {}
          if cfg.exclude and type(cfg.exclude) == 'table' then
            for _, k in ipairs(cfg.exclude) do excludeSet[k] = true end
          end
          excludeSet.JokerSeed = true
          excludeSet.Wildcard = true
          excludeSet.OldCrown = true
          excludeSet.HarvestFlag = true
          local queue = {}
          for _, inst in ipairs(list or {}) do
            if inst and inst._uiActiveThisSpin and (not excludeSet[inst.key]) then
              table.insert(queue, inst)
            end
          end
          if #queue > 0 then
            ui._preSpinSeq = {
              active = true,
              queue = queue,
              i = 1,
              phase = 'init',
              t = 0,
              moveSec = (cfg.moveSec or 0.22),
              holdSec = (cfg.holdSec or 0.28),
              returnSec = (cfg.returnSec or 0.20),
              shake = cfg.shake or { ampPx = 2.0, freqHz = 9.0, quantize = true, pixelStep = 1 },
              pendingPaid = lastSpinWasPaid == true
            }
          end
        end
      end
    end
  end

  -- Tutorial spins use deterministic layouts: first a horizontal Archer line,
  -- then a single vertical Warrior line.
  if Tutorial and Tutorial.canSpin and Tutorial.canSpin() then
    local guideKind = (Tutorial.getGuidedSpinKind and Tutorial.getGuidedSpinKind()) or 'archer'
    slot._coreSpinMods = slot._coreSpinMods or {}
    if guideKind == 'mage_spear' then
      slot._coreSpinMods.forceCells = {
        { row = 1, col = 1, symbol = 'S' }, { row = 1, col = 2, symbol = 'W' }, { row = 1, col = 3, symbol = 'A' },
        { row = 2, col = 1, symbol = 'M' }, { row = 2, col = 2, symbol = 'S' }, { row = 2, col = 3, symbol = 'W' },
        { row = 3, col = 1, symbol = 'A' }, { row = 3, col = 2, symbol = 'M' }, { row = 3, col = 3, symbol = 'S' },
      }
      slot.stopTimes = { 1.45, 1.90, 2.35 }
    elseif guideKind == 'nudge_setup' then
      slot._coreSpinMods.forceCells = {
        { row = 1, col = 1, symbol = 'S' }, { row = 1, col = 2, symbol = 'W' }, { row = 1, col = 3, symbol = 'A' },
        { row = 2, col = 1, symbol = 'W' }, { row = 2, col = 2, symbol = 'A' }, { row = 2, col = 3, symbol = 'W' },
        { row = 3, col = 1, symbol = 'S' }, { row = 3, col = 2, symbol = 'M' }, { row = 3, col = 3, symbol = 'M' },
      }
      slot.stopTimes = { 1.25, 1.65, 2.05 }
    elseif guideKind == 'core_no_win' then
      slot._coreSpinMods.forceCells = {
        { row = 1, col = 1, symbol = 'W' }, { row = 1, col = 2, symbol = 'S' }, { row = 1, col = 3, symbol = 'A' },
        { row = 2, col = 1, symbol = 'S' }, { row = 2, col = 2, symbol = 'A' }, { row = 2, col = 3, symbol = 'W' },
        { row = 3, col = 1, symbol = 'W' }, { row = 3, col = 2, symbol = 'M' }, { row = 3, col = 3, symbol = 'S' },
      }
      slot.stopTimes = { 1.45, 1.90, 2.35 }
    elseif guideKind == 'post_core_archer' then
      slot._coreSpinMods.forceCells = {
        { row = 1, col = 1, symbol = 'W' }, { row = 1, col = 2, symbol = 'S' }, { row = 1, col = 3, symbol = 'W' },
        { row = 2, col = 1, symbol = 'A' }, { row = 2, col = 2, symbol = 'A' }, { row = 2, col = 3, symbol = 'A' },
        { row = 3, col = 1, symbol = 'S' }, { row = 3, col = 2, symbol = 'W' }, { row = 3, col = 3, symbol = 'S' },
      }
      slot.stopTimes = { 1.45, 1.90, 2.35 }
    elseif guideKind == 'post_core_spears' then
      slot._coreSpinMods.forceCells = {
        { row = 1, col = 1, symbol = 'S' }, { row = 1, col = 2, symbol = 'A' }, { row = 1, col = 3, symbol = 'S' },
        { row = 2, col = 1, symbol = 'S' }, { row = 2, col = 2, symbol = 'W' }, { row = 2, col = 3, symbol = 'S' },
        { row = 3, col = 1, symbol = 'S' }, { row = 3, col = 2, symbol = 'A' }, { row = 3, col = 3, symbol = 'S' },
      }
      slot.stopTimes = { 1.45, 1.90, 2.35 }
    elseif guideKind == 'warrior' then
      slot._coreSpinMods.forceCells = {
        { row = 1, col = 1, symbol = 'A' }, { row = 1, col = 2, symbol = 'W' }, { row = 1, col = 3, symbol = 'S' },
        { row = 2, col = 1, symbol = 'S' }, { row = 2, col = 2, symbol = 'W' }, { row = 2, col = 3, symbol = 'A' },
        { row = 3, col = 1, symbol = 'A' }, { row = 3, col = 2, symbol = 'W' }, { row = 3, col = 3, symbol = 'S' },
      }
      slot.stopTimes = { 1.45, 1.90, 2.35 }
    else
      slot._coreSpinMods.forceCells = {
        { row = 1, col = 1, symbol = 'W' }, { row = 1, col = 2, symbol = 'S' }, { row = 1, col = 3, symbol = 'W' },
        { row = 2, col = 1, symbol = 'A' }, { row = 2, col = 2, symbol = 'A' }, { row = 2, col = 3, symbol = 'A' },
        { row = 3, col = 1, symbol = 'S' }, { row = 3, col = 2, symbol = 'W' }, { row = 3, col = 3, symbol = 'S' },
      }
      slot.stopTimes = { 1.85, 2.55, 3.25 }
    end
    slot._tutorialSpin = guideKind
  end

  -- Decrement scroll countdown on each spin and arm automatic core selection at zero.
  if scrollIntroAnim and not scrollIntroAnim.countdownModalTriggered then
    local nextCountdown = math.max(0, (scrollIntroAnim.spinCountdown or 0) - 1)
    scrollIntroAnim.spinCountdown = nextCountdown
    scrollIntroAnim.squashT = love.timer.getTime()  -- trigger squash-stretch on change
    -- Trigger fresh 3-pulse sequence when entering urgent zone
    local _urgentThr = (ui and ui.scrollIntroAnim and ui.scrollIntroAnim.label and ui.scrollIntroAnim.label.urgentThreshold) or 2
    if nextCountdown <= _urgentThr and nextCountdown > 0 then
      scrollIntroAnim.pulseStartT = love.timer.getTime()
    end
    if nextCountdown <= 0 then
      scrollIntroAnim.countdownModalPending = true
    end
  end

  -- Start the spin
  -- Hide JACKPOT banner immediately when a new spin begins
  if ui and ui.jackpotBannerState then
    ui.jackpotBannerState.active = false
    ui.jackpotBannerState.t = 0
  end
  -- Defer spin start if pre-spin core sequence is active
  if ui and ui._preSpinSeq and ui._preSpinSeq.active then
    -- spin will begin automatically after the sequence completes in love.update
  else
    if Tutorial and Tutorial.onSpinStarted then Tutorial.onSpinStarted() end
    slot:startSpin()
    if slot and slot._tutorialSpin then slot.stopTimes = nil end
    playRollingSound()
    -- Track spin for quest progress
    if questMod and questMod.onSpinUsed then questMod.onSpinUsed(1) end
    -- Next spin gets pricier only when the spin was paid with coins
    if lastSpinWasPaid then
      local reduction = slot and slot._coreSpinMods and tonumber(slot._coreSpinMods.costStepReduction or 0) or 0
      local increase = math.max(0, (spinCostStep or 0) - reduction)
      lastPaidSpinCostIncreaseApplied = increase
      spinCost = spinCost + increase
    end
  end
  return true
end

local DrawFX = {}

-- God Ray Shader for Legendary/Prism spawn
local _godRayShader
function DrawFX.getGodRayShader()
  if _godRayShader then return _godRayShader end
  local code = [[
    extern number time;
    extern vec4 rayColor;
    extern number density; // Number of rays
    extern number speed;   // Rotation speed
    extern number pixelSize; // Pixelation factor

    vec4 effect(vec4 color, Image tex, vec2 tc, vec2 sc) {
        // Pixelate coordinates for that blocky feel
        vec2 p_tc = floor(tc * pixelSize) / pixelSize;

        // Adjust UV to squash vertically and SCALE UP (making the effect smaller)
        vec2 uv = (p_tc - 0.5) * 2.5;
        uv.y *= 2.0; // Squash vertically

        // Convert to polar
        float angle = atan(uv.y, uv.x);
        float dist = length(uv);

        // Rotation
        float rotAngle = angle + time * speed;

        // Sharp stepped rays
        float rayValue = sin(rotAngle * density);
        float ray = step(0.2, rayValue);

        // Radial fade (adjusted for the smaller size)
        float fade = 1.0 - smoothstep(0.0, 0.8, dist);

        // ADDITIVE BLENDING SIMULATION: Boost the output color significantly
        // This ensures it glows and stays bright even against dark backgrounds
        vec4 finalColor = rayColor * ray * fade * 2.0;
        finalColor.a = rayColor.a * ray * fade;

        return finalColor;
    }
  ]]
  _godRayShader = love.graphics.newShader(code)
  return _godRayShader
end

-- Thin 1-screen-pixel outline shader for button hover (independent of texture scale)
local _btnHoverOutlineShader
function DrawFX.getBtnHoverOutlineShader()
  if _btnHoverOutlineShader then return _btnHoverOutlineShader end
  local code = [[
    extern vec2 texelStep;      // texture coord offset equal to 1 screen pixel
    extern vec4 outlineColor;   // RGBA
    extern float threshold;     // alpha threshold
    extern float radiusPx;      // 1 = 1px, 2 = 2px
    vec4 effect(vec4 color, Image tex, vec2 tc, vec2 sc){
      float a0 = Texel(tex, tc).a;
      if (a0 <= threshold){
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
        // Optional 2px radius: sample at 2*step
        if (radiusPx > 1.5){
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
        if (neighbor > threshold){ return outlineColor; }
      }
      return vec4(0.0);
    }
  ]]
  _btnHoverOutlineShader = love.graphics.newShader(code)
  return _btnHoverOutlineShader
end

-- Thin outline shader around opaque parts of a sprite, thickness in SCREEN pixels (reuse from scroll cards)
local _imgOutlineShader
function DrawFX.getImageOutlineShader()
  if _imgOutlineShader then return _imgOutlineShader end
  local code = [[
    extern vec2 texelStep;      // texture coord offset equal to 1 screen pixel
    extern vec4 outlineColor;   // RGBA
    extern float threshold;     // alpha threshold
    extern float radiusPx;      // outline radius in px (1=1px)
    vec4 effect(vec4 color, Image tex, vec2 tc, vec2 sc){
      float a0 = Texel(tex, tc).a;
      if (a0 <= threshold){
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
        if (radiusPx > 1.5){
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
        if (neighbor > threshold){ return outlineColor; }
      }
      return vec4(0.0);
    }
  ]]
  _imgOutlineShader = love.graphics.newShader(code)
  return _imgOutlineShader
end

-- Rainbow cycling outline shader for slot book border (used when Fate Stone is active)
local _rainbowOutlineShader
function DrawFX.getRainbowOutlineShader()
  if _rainbowOutlineShader then return _rainbowOutlineShader end
  local code = [[
    extern vec2  texelStep;   // texture coord offset equal to 1 screen pixel
    extern float threshold;  // alpha threshold
    extern float radiusPx;   // outline radius in px
    extern float u_time;     // elapsed seconds for color animation
    // Prism unit outline formula (matches getPrismBorderShader in render.lua)
    vec3 prismColor(vec2 sc, float t){
      float p = (sc.x * 0.06 + sc.y * 0.04) + t * 1.5;
      return vec3(
        0.70 + 0.30 * sin(p + 0.0),
        0.65 + 0.35 * sin(p + 2.1),
        0.75 + 0.25 * sin(p + 4.2)
      );
    }
    vec4 effect(vec4 color, Image tex, vec2 tc, vec2 sc){
      float a0 = Texel(tex, tc).a;
      if (a0 <= threshold){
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
        if (radiusPx > 1.5){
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
        if (neighbor > threshold){
          // Prism color using screen coords (same formula as prism unit border)
          vec3 col = prismColor(sc, u_time);
          return vec4(col, 1.0);
        }
      }
      return vec4(0.0);
    }
  ]]
  _rainbowOutlineShader = love.graphics.newShader(code)
  return _rainbowOutlineShader
end

local _stoneSlotBackEffectShader
function DrawFX.getStoneSlotBackEffectShader()
  if _stoneSlotBackEffectShader then return _stoneSlotBackEffectShader end
  local code = [[
    extern float u_time;
    extern vec2 u_center; // in window pixels
    extern vec2 u_resolution;
    extern float u_intensity;
    // 0 = OriginStone, 1 = MileStone, 2 = BlessingStone
    extern float u_stone_type;

    vec4 effect(vec4 color, Image tex, vec2 tc, vec2 sc) {
        float minDim = min(u_resolution.y, u_resolution.x);
        vec2 uv = (sc.xy - u_center) / minDim;

        float dist     = length(uv);
        float rawAngle = atan(uv.y, uv.x);
        float t        = u_time;

        // ── Per-stone globals ──
        // OriginStone (0) + MileStone (1): small, simple, no micro-tendrils
        // BlessingStone (2): full organic deform
        bool isSimple = (u_stone_type < 1.5);  // Origin or Mile
        float warpAmp  = isSimple ? 0.45 : 1.0;
        float microAmp = isSimple ? 0.0  : 1.0;

        // ── Domain warp pass 1: large-scale organic deformation, pinned at origin ──
        float w1 = t * 0.52;
        float w2 = t * 0.37;
        vec2 warpUV = uv + dist * warpAmp * vec2(
            sin(uv.y * 2.6 + dist * 1.4 + w1) * 0.22 +
            cos(uv.x * 3.3 - dist * 1.9 + w2) * 0.14,
            cos(uv.x * 2.3 + dist * 1.7 - w1) * 0.18 +
            sin(uv.y * 3.8 + dist * 0.8 + w2) * 0.12
        );
        float wDist0 = length(warpUV);

        // ── Domain warp pass 2: medium wrinkles, pinned at origin ──
        vec2 warpUV2 = warpUV + wDist0 * warpAmp * vec2(
            sin(warpUV.y * 5.1 - dist * 3.2 + t * 0.81) * 0.08,
            cos(warpUV.x * 4.7 + dist * 2.8 - t * 0.64) * 0.07
        );
        float wDist1 = length(warpUV2);

        // ── Domain warp pass 3: fine local twist for Balatro-style curling tips ──
        vec2 warpUV3 = warpUV2 + wDist1 * warpAmp * vec2(
            cos(warpUV2.x * 8.3 + warpUV2.y * 3.7 - t * 1.20) * 0.04,
            sin(warpUV2.y * 7.1 - warpUV2.x * 4.2 + t * 0.95) * 0.04
        );

        float wDist = length(warpUV3);
        float angle = atan(warpUV3.y, warpUV3.x) + wDist * 3.4;

        // ── Layer A: primary 4-arm body (3 async sub-layers) ──
        float f1 = sin(angle * 4.0 + wDist *  8.5 + t * 2.10);
        float f2 = sin(angle * 4.0 - wDist *  6.2 - t * 1.73 + 1.05);
        float f3 = sin(angle * 4.0 + wDist * 11.0 + t * 2.90 + 2.09);
        // 2-arm sub-harmonic: asymmetric weight so the 4 arms breathe unevenly
        float fs = sin(angle * 2.0 + wDist * 4.8 - t * 1.40 + 0.52);
        float body = f1 * 0.38 + f2 * 0.32 + f3 * 0.22 + fs * 0.28;

        // ── Layer B: surface fiber texture (integer angular freq = no atan seam) ──
        float fd1 = sin(angle * 4.0 + wDist * 18.0 + t * 5.10);
        float fd2 = sin(angle * 8.0 - wDist * 14.0 - t * 3.80 + 1.80);
        float fd3 = sin(angle * 4.0 + wDist * 22.0 - t * 6.20 + 0.95);
        float fd4 = sin(angle * 8.0 + wDist * 30.0 + t * 7.50 + 3.14);
        float fiber = fd1 * 0.35 + fd2 * 0.28 + fd3 * 0.22 + fd4 * 0.15;

        // Mix body + fiber → raw signal
        float combo = body * 0.62 + fiber * 0.38;
        combo = combo * 0.5 + 0.5;   // remap to [0,1]

        // Narrow-band threshold → wide dark gaps, sharp arm edges (~4 arms)
        float mainShape = smoothstep(0.50, 0.80, combo);

        // ── Volumetric ribbon profile ──
        // ramp: 0 at arm center, 1 at flanks — gives Balatro-style thick glowing ribbons
        float armCenter = 0.65;
        float ramp = clamp(abs(combo - armCenter) * 3.2, 0.0, 1.0);
        float softCore = exp(-ramp * ramp * 3.5);        // wide luminous core
        float edgeRing = exp(-ramp * ramp * 14.0) * 0.6; // tight bright edge ring
        float volumetric = mainShape * (0.55 + softCore * 0.80 + edgeRing);

        // ── Layer C: micro sub-tendrils (2x warped space, finer branches) ──
        // Computed in a separately-warped coordinate so they feel independent
        vec2 microUV = warpUV2 * 2.1 + vec2(
            sin(t * 0.44 + wDist1 * 2.0) * wDist1 * 0.05,
            cos(t * 0.33 - wDist1 * 1.6) * wDist1 * 0.05
        );
        float mDist  = length(microUV);
        float mAngle = atan(microUV.y, microUV.x) + mDist * 2.8;
        float mb1 = sin(mAngle * 4.0 + mDist * 12.0 + t * 3.40);
        float mb2 = sin(mAngle * 4.0 - mDist *  9.0 - t * 2.60 + 1.57);
        float mb3 = sin(mAngle * 8.0 + mDist * 20.0 + t * 4.80 + 0.78);
        float micro = (mb1 * 0.45 + mb2 * 0.35 + mb3 * 0.20) * 0.5 + 0.5;
        float microShape = smoothstep(0.54, 0.76, micro) * 0.40 * microAmp;

        float finalShape = clamp(volumetric + microShape, 0.0, 1.8);

        // ── Per-stone radius scale ──
        // Origin + Mile: tighter radius; BlessingStone: full radius
        float radiusScale = isSimple ? 0.62 : 1.0;
        float outerEdge   = 1.10 * radiusScale;
        float innerEdge   = 0.30 * radiusScale;

        // ── Radial fades: hollow center + soft outer edge ──
        float innerFade = smoothstep(0.00, 0.18, dist);
        float outerFade = smoothstep(outerEdge, innerEdge, dist);
        finalShape *= innerFade * outerFade;

        // ── Origin + Mile: suppress overall brightness for simpler look ──
        if (isSimple) {
            finalShape *= 0.80;
        }

        // ── Prism color (all angular multipliers = integers → no seam) ──
        float p_val = wDist * 4.0 - rawAngle * 1.0 + t * 1.90;
        vec3 rainbow = vec3(
            0.5 + 0.5 * sin(p_val + 0.00),
            0.5 + 0.5 * sin(p_val + 2.09),
            0.5 + 0.5 * sin(p_val + 4.18)
        );
        // Per-arm hue shift: adjacent arms get different colour temperature
        float ctShift = sin(rawAngle * 2.0 + t * 0.80) * 0.30;
        rainbow = clamp(rainbow + ctShift * vec3(0.30, -0.08, 0.40), 0.0, 1.0);

        // ── OriginStone: desaturate to white/silver, gentle cool tint ──
        if (u_stone_type < 0.5) {
            float lum = dot(rainbow, vec3(0.299, 0.587, 0.114));
            rainbow = mix(vec3(lum), rainbow, 0.10) + vec3(0.05, 0.06, 0.12);
            rainbow = clamp(rainbow, 0.0, 1.0);
        }
        // ── MileStone: tint to #367f63 green, low saturation variation ──
        if (u_stone_type > 0.5 && u_stone_type < 1.5) {
            float lum = dot(rainbow, vec3(0.299, 0.587, 0.114));
            // #367f63 = (0.212, 0.498, 0.388) — blend desaturated base toward this hue
            vec3 mileGreen = vec3(0.212, 0.498, 0.388);
            rainbow = mix(vec3(lum) * mileGreen * 2.0, mileGreen, 0.55);
            // Allow a subtle luminance shimmer (lum variation preserves depth)
            rainbow *= 0.80 + 0.20 * lum;
            rainbow = clamp(rainbow, 0.0, 1.0);
        }
        // ── BlessingStone: gold (#ffc300) mixed with warm white ──
        if (u_stone_type > 1.5) {
            float lum = dot(rainbow, vec3(0.299, 0.587, 0.114));
            // #ffc300 = (1.0, 0.765, 0.0)
            vec3 gold  = vec3(1.00, 0.765, 0.00);
            vec3 warm  = vec3(1.00, 0.95,  0.80);  // soft warm white highlight
            // Core of arm → warm white; body → gold; blend by lum so bright parts gleam
            vec3 blessColor = mix(gold, warm, smoothstep(0.3, 0.85, lum));
            // Keep a tiny amount of the original luminance variation for depth
            blessColor *= 0.75 + 0.25 * lum;
            rainbow = clamp(blessColor, 0.0, 1.0);
        }

        // Core brighter & more saturated; edges tinted cooler/darker
        vec3 coreColor = rainbow * 2.0;
        vec3 edgeColor = rainbow * 0.80 + vec3(0.04, 0.02, 0.14);
        vec3 baseColor = mix(edgeColor, coreColor, softCore);

        // Sparkle: 2-axis shimmer — fine fibres catch light differently
        float shimmer = sin(wDist * 26.0 + t * 8.0) * sin(angle * 6.0 + t * 3.2);
        shimmer = shimmer * 0.09 + 0.91;
        // Slow pulse that makes the whole effect breathe (Balatro-style energy)
        // Origin + Mile pulse slower and calmer; BlessingStone is more energetic
        float pulseFreq = isSimple ? 0.9 : 1.7;
        float pulseAmp  = isSimple ? 0.07 : 0.12;
        float pulse = (1.0 - pulseAmp) + pulseAmp * sin(t * pulseFreq + dist * 2.0);
        baseColor *= shimmer * pulse;

        vec3 finalCol = baseColor * finalShape * u_intensity;
        float alpha   = clamp(finalShape * u_intensity * 0.95, 0.0, 1.0);

        return vec4(finalCol, alpha);
    }
  ]]
  _stoneSlotBackEffectShader = love.graphics.newShader(code)
  return _stoneSlotBackEffectShader
end

-- Soft outward glow shader around opaque alpha region (excludes interior fill)
local _imgGlowShader
function DrawFX.getImageGlowShader()
  if _imgGlowShader then return _imgGlowShader end
  local code = [[
    extern vec2 texelStep;      // size of 1 screen pixel in texture coords
    extern vec4 glowColor;      // RGBA base glow color (alpha scales)
    extern float threshold;     // alpha threshold for considering a pixel opaque
    extern float maxRadius;     // maximum outward radius (in pixels)
    extern float falloff;       // falloff exponent
    extern float baseAlpha;     // base alpha multiplier
    extern float pulse;         // time-based pulse multiplier (0..1)
    // Returns glow only in transparent pixels near opaque pixels, with radial falloff
    vec4 effect(vec4 color, Image tex, vec2 tc, vec2 sc){
      float a0 = Texel(tex, tc).a;
      if (a0 > threshold){
        // Interior: no glow (keep original pass separate if desired)
        return vec4(0.0);
      }
      // Scan outward up to maxRadius in 8 directions; record smallest radius that hits opaque
      float found = 0.0;
      for (float r = 1.0; r <= maxRadius; r += 1.0){
        vec2 s = texelStep * r;
        float a1 = Texel(tex, tc + vec2( s.x, 0.0)).a;
        float a2 = Texel(tex, tc + vec2(-s.x, 0.0)).a;
        float a3 = Texel(tex, tc + vec2(0.0,  s.y)).a;
        float a4 = Texel(tex, tc + vec2(0.0, -s.y)).a;
        float a5 = Texel(tex, tc + vec2( s.x,  s.y)).a;
        float a6 = Texel(tex, tc + vec2(-s.x, -s.y)).a;
        float a7 = Texel(tex, tc + vec2( s.x, -s.y)).a;
        float a8 = Texel(tex, tc + vec2(-s.x,  s.y)).a;
        float neighbor = max(max(max(a1,a2),max(a3,a4)), max(max(a5,a6),max(a7,a8)));
        if (neighbor > threshold){ found = r; break; }
      }
      if (found <= 0.0){ return vec4(0.0); }
      // Alpha falloff: closer = stronger. Map [1,maxRadius] -> [1,0]
      float u = (found - 1.0) / maxRadius; // 0 at inner edge, 1 at outer
      float fade = pow(1.0 - clamp(u, 0.0, 1.0), falloff);
      float a = glowColor.a * baseAlpha * fade * pulse;
      return vec4(glowColor.rgb, a);
    }
  ]]
  _imgGlowShader = love.graphics.newShader(code)
  return _imgGlowShader
end

-- Shader: draw only the alpha mask of an image tinted by a solid color (ignores source RGB)
local _alphaMaskTintShader
function DrawFX.getAlphaMaskTintShader()
  if _alphaMaskTintShader then return _alphaMaskTintShader end
  local code = [[
    extern vec4 tintColor; // RGBA
    vec4 effect(vec4 color, Image tex, vec2 tc, vec2 sc){
      float a = Texel(tex, tc).a;
      // Output solid tint color masked by source alpha
      return vec4(tintColor.rgb, tintColor.a * a);
    }
  ]]
  _alphaMaskTintShader = love.graphics.newShader(code)
  return _alphaMaskTintShader
end

local _slotPrismMaskShader
function DrawFX.getSlotPrismMaskShader()
  if _slotPrismMaskShader then return _slotPrismMaskShader end
  local code = [[
    extern float u_time;
    extern float u_alpha;
    vec4 effect(vec4 color, Image tex, vec2 tc, vec2 sc){
      float a = Texel(tex, tc).a * color.a * clamp(u_alpha, 0.0, 1.0);
      float p = (sc.x * 0.055 + sc.y * 0.040) + u_time * 3.8;
      float r = 0.64 + 0.36 * sin(p + 0.0);
      float g = 0.64 + 0.36 * sin(p + 2.094);
      float b = 0.64 + 0.36 * sin(p + 4.188);
      return vec4(r, g, b, a);
    }
  ]]
  _slotPrismMaskShader = love.graphics.newShader(code)
  return _slotPrismMaskShader
end

-- Alpha-discard shader: discards fragments with alpha < threshold so they don't write to stencil
local _alphaDiscardShader
function DrawFX.getAlphaDiscardShader()
  if _alphaDiscardShader then return _alphaDiscardShader end
  _alphaDiscardShader = love.graphics.newShader([[
    vec4 effect(vec4 color, Image tex, vec2 tc, vec2 sc){
      float a = Texel(tex, tc).a * color.a;
      if (a < 0.01) discard;
      return vec4(1.0);
    }
  ]])
  return _alphaDiscardShader
end

-- Palette Swap Shader for custom slot machine colors during Stone use
local _paletteSwapShader
function DrawFX.getPaletteSwapShader()
  if _paletteSwapShader then return _paletteSwapShader end
  local code = [[
    extern vec4 sourceColors[5];
    extern vec4 targetColors[5];
    extern float threshold;
    extern float u_mix; // Transition progress (0..1)

    vec4 effect(vec4 color, Image tex, vec2 tc, vec2 sc) {
        vec4 texColor = Texel(tex, tc) * color;
        if (texColor.a < 0.01) return texColor;

        for (int i = 0; i < 5; i++) {
            if (distance(texColor.rgb, sourceColors[i].rgb) < threshold) {
                vec3 base = texColor.rgb;
                vec3 swapped = targetColors[i].rgb;
                // Gradually mix between original and stone-themed neutral gray
                return vec4(mix(base, swapped, u_mix), texColor.a);
            }
        }
        return texColor;
    }
  ]]
  _paletteSwapShader = love.graphics.newShader(code)
  return _paletteSwapShader
end

-- Compute vertical jackpot-driven shake (integer px) synchronized with JACKPOT banner visibility
local function getJackpotShakeY()
  local st = ui and ui.jackpotBannerState
  local cfg = ui and ui.jackpotBanner
  if not (st and cfg and st.active) then return 0 end
  local t = st.t or 0
  local fi = cfg.fadeInSec or 0.20
  local ho = cfg.holdSec or 1.00
  local fo = cfg.fadeOutSec or 0.50
  local a = 1
  if t < fi then
    a = math.max(0, math.min(1, t / math.max(0.0001, fi)))
  elseif t < fi + ho then
    a = 1
  else
    local u = (t - fi - ho) / math.max(0.0001, fo)
    a = math.max(0, math.min(1, 1 - u))
  end
  if a <= 0 then return 0 end
  local shk = cfg.machineShake or { ampPx = 2.0, freqHz = 2.8, quantize = true, pixelStep = 1 }
  local amp = math.max(0, tonumber(shk.ampPx or 0) or 0)
  local f = tonumber(shk.freqHz or 0) or 0
  if amp <= 0 or f <= 0 then return 0 end
  local dy = math.sin(2 * math.pi * f * t) * amp * a
  if shk.quantize ~= false then
    local step = math.max(1, math.floor((shk.pixelStep or 1) + 0.0))
    dy = step * math.floor(dy / step + 0.5)
  end
  return math.floor(dy + 0.5)
end

-- Prismatic foil (iridescent) shader for JACKPOT text (matches renderer/tooltip foil)
local _prismFoilShader
function DrawFX.getPrismFoilShader()
  if _prismFoilShader then return _prismFoilShader end
  local code = [[
    extern number u_time;     // seconds
    extern number u_alpha;    // overlay opacity (0..1), masked by sprite alpha
    extern vec2   u_dir;      // normalized drift direction in UV space
    extern number u_cycle;    // seconds per full color cycle (3..5)
    extern number u_scale;    // spatial scale of pattern
    extern number u_grainScale; // grain density (screen-space)
    extern number u_grainAmp; // grain strength (0..1)
    extern number u_filmFreq; // thin-film interference frequency
    extern number u_filmAmp;  // thin-film amplitude
    extern number u_specular; // metallic/specular band strength
    extern number u_fresnelPow; // fresnel shaping power (>=1)
    extern vec4   u_frameUV;  // {minU, minV, sizeU, sizeV}; for fonts leave zeros to use tc
    extern number u_colorGain; // overall color gain (1.0 = neutral)
    extern number u_saturation; // color saturation multiplier (1.0 = neutral)
    extern number u_mixBP;    // mix factor between wide and blue-purple palette (0..1)

    vec3 palette(float x, vec3 a, vec3 b, vec3 c, vec3 d){
      return a + b * cos(6.28318 * (c * x + d));
    }
    float hash(vec2 p){
      return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
    }
    vec4 effect(vec4 color, Image tex, vec2 tc, vec2 sc){
      vec4 base = Texel(tex, tc) * color; // includes source alpha
      if (base.a <= 0.001) return vec4(0.0);
      float alpha = clamp(u_alpha, 0.0, 1.0) * base.a;
      if (alpha <= 0.0) return vec4(0.0);

      vec2 dir = normalize(u_dir);
      vec2 ortho = vec2(-dir.y, dir.x);
      vec2 tcL = tc;
      if (u_frameUV.z > 0.0 && u_frameUV.w > 0.0){
        tcL = (tc - u_frameUV.xy) / u_frameUV.zw;
        tcL = clamp(tcL, 0.0, 1.0);
      }
      float u = dot(tcL, dir) * u_scale + (u_time / max(u_cycle, 0.001));
      float v = dot(tcL, ortho) * u_scale;
      float grainLine = abs(sin(dot(tcL, ortho) * u_grainScale));
      float grainNoise = hash(tcL * 97.0 + vec2(13.3,7.7));
      float grain = mix(grainLine, grainNoise, 0.25);
      float film = u_filmAmp * (0.5 + 0.5 * sin(6.28318 * (u * u_filmFreq + grainNoise * 0.15)));
      float x = u + film;
      vec3 colBP = palette(x,
        vec3(0.55, 0.50, 0.58),
        vec3(0.25, 0.20, 0.28),
        vec3(1.00, 1.00, 1.00),
        vec3(0.10, 0.43, 0.78)
      );
      vec3 colWide = palette(u, vec3(0.52), vec3(0.12), vec3(1.0), vec3(0.00, 0.33, 0.66));
      vec3 foil = mix(colWide, colBP, clamp(u_mixBP, 0.0, 1.0));
      float band = 0.5 + 0.5 * sin(6.28318 * (u * 0.05 + v * 0.03));
      float fres = pow(0.5 + 0.5 * sin(6.28318 * v * 0.10), max(1.0, u_fresnelPow));
      float spec = u_specular * band * (0.2 + 0.8 * fres) * 0.15;
      float grainMul = 1.0 + u_grainAmp * (grain * 0.15 - 0.03);
      vec3 outRGB = foil * grainMul + spec;
      float Y = dot(outRGB, vec3(0.2126, 0.7152, 0.0722));
      outRGB = mix(vec3(Y), outRGB, max(0.0, u_saturation));
      outRGB *= max(0.0, u_colorGain);
      return vec4(outRGB, alpha);
    }
  ]]
  _prismFoilShader = love.graphics.newShader(code)
  return _prismFoilShader
end

local function resetWaveEconomy()
  finishPureWinPityWave()
  spinsInWave = 0
  paidBought = 0
  paidSpinsInWave = 0
  -- Reset spin price each wave per spec
  spinCost = 100
  -- Reset remaining spins per wave cap
  spinsLeft = 6
  lastSpinWasPaid = false
  lastSpinWasFirstPaid = false
  lastPaidSpinCost = 0
  lastPaidSpinCoinsBefore = 0
  lastPaidSpinIndex = 0
  lastPaidSpinCostIncreaseApplied = 0
  -- Reset round-based quest progress (e.g., round_spin_count)
  if questMod and questMod.onRoundStart then questMod.onRoundStart() end
  -- Nudge: reset per-wave usage tracking
  if ui then
    ui._nudgeUsedWaveId = nil
    ui._nudgeUsedSpinWaveId = nil
    ui._nudgeUsedSpinIndex = nil
    ui._nudgeBonusWaveId = nil
    ui._nudgeBonusCount = 0
  end
end

-- Nudge gating helpers
local function getPlayerWaveNumberForUIAndPerWaveRules()
  local wid = (battlefield and battlefield.wave and tonumber(battlefield.wave.id)) or 0
  local active = (battlefield and battlefield.wave and battlefield.wave.active == true) or false
  -- Match wave-counter behavior: in spin mode, show/act on the upcoming wave (id+1).
  local cur = active and wid or (wid + 1)
  -- Game-over: stay on current wave.
  if battlefield and battlefield.gameOver then cur = wid end
  if cur < 1 then cur = 1 end
  return cur
end

local function isAnyReelNudging()
  if not (slot and slot.reels and ui and ui.slot) then return false end
  for c = 1, (ui.slot.cols or 0) do
    local r = slot.reels[c]
    local n = r and r.nudge
    if n and n.active then return true end
  end
  return false
end

local function canUseNudgeNow()
  if not (ui and slot and battlefield) then return false, 'no_state' end
  if battlefield.imprintModal and battlefield.imprintModal.active then return false, 'modal' end
  if ui.pauseOverlayState and ui.pauseOverlayState.active then return false, 'pause' end
  if battlefield.mode == 'battle' then return false, 'battle' end
  if slot.spin and slot.spin.active then return false, 'spinning' end
  if isAnyReelNudging() then return false, 'nudge_anim' end
  if slot.result and slot.result.winSeq and slot.result.winSeq.active then return false, 'win_seq' end
  if (spinsInWave or 0) < 1 then return false, 'need_spin' end
  local waveNum = getPlayerWaveNumberForUIAndPerWaveRules()
  if (ui._nudgeUsedSpinWaveId or -1) == waveNum
      and (ui._nudgeUsedSpinIndex or -1) == (spinsInWave or 0) then
    return false, 'used_this_spin'
  end
  local bonusCount = 0
  if (ui._nudgeBonusWaveId or -1) == waveNum then
    bonusCount = math.max(0, math.floor(tonumber(ui._nudgeBonusCount or 0) or 0))
  end
  if (ui._nudgeUsedWaveId or -1) == waveNum and bonusCount <= 0 then return false, 'used_this_wave' end
  return true, nil
end

local applyCoreSpinResultRewards

function handleNudgeComplete(result, hasNewWin)
  do
    local ok, Cores = pcall(require, 'src.game.cores')
    if ok and Cores and Cores.onNudgeComplete then
      local waveNum = getPlayerWaveNumberForUIAndPerWaveRules()
      local coreResult = Cores.onNudgeComplete(result, {
        waveId = waveNum,
        spinWaveId = battlefield and battlefield.wave and battlefield.wave.id or waveNum,
        spinKey = tostring(battlefield and battlefield.wave and battlefield.wave.id or waveNum) .. ':' .. tostring(spinsInWave or 0),
      })
      if coreResult and coreResult.refundNudge == true and ui then
        if (ui._nudgeBonusWaveId or -1) ~= waveNum then
          ui._nudgeBonusWaveId = waveNum
          ui._nudgeBonusCount = 0
        end
        ui._nudgeBonusCount = math.max(0, math.floor(tonumber(ui._nudgeBonusCount or 0) or 0)) + 1
      end
      if applyCoreSpinResultRewards then
        applyCoreSpinResultRewards(coreResult)
      end
    end
  end
  if hasNewWin == true then return end
  if upgradeScene and upgradeScene.getNudgeMissDiscountEnabled
      and upgradeScene.getNudgeMissDiscountEnabled() then
    nudgeSpinDiscountPending = true
  end
end

-- Forward declaration; actual implementation after hitTestNudgeButton is defined
local updateNudgeButtonRenderState

function addCoinPopup(amount)
  -- Merge with existing popup if one is fresh (within first 0.5s)
  for _, p in ipairs(coinPopups) do
    if p.t < 0.5 then
      p.amt = p.amt + amount
      p.t = 0 -- Reset timer to keep it visible while adding more
      return
    end
  end
  -- Slightly longer duration so the text lingers a bit more
  table.insert(coinPopups, { amt = amount, t = 0, dur = 1.35, yOff = 0 })
end

function addJungsuPopup(amount)
  -- Merge with existing popup if one is fresh (within first 0.5s)
  for _, p in ipairs(jungsuPopups) do
    if p.t < 0.5 then
      p.amt = p.amt + amount
      p.t = 0
      return
    end
  end
  table.insert(jungsuPopups, { amt = amount, t = 0, dur = 1.35 })
end

applyCoreSpinResultRewards = function(coreResult)
  if not coreResult then return end
  local essenceGain = math.max(0, math.floor(tonumber(coreResult.essence or 0) or 0))
  if essenceGain > 0 then
    jungsu = (jungsu or 0) + essenceGain
    if ui then ui.jungsuBalanceTarget = jungsu end
    addJungsuPopup(essenceGain)
    if questMod and questMod.onEssenceChange then questMod.onEssenceChange(jungsu) end
  end
  local goldRefund = math.max(0, math.floor(tonumber(coreResult.goldRefund or 0) or 0))
  if goldRefund > 0 then
    coins = math.max(0, (coins or 0) + goldRefund)
    addCoinPopup(goldRefund)
  end
  local spinCostRollback = math.max(0, math.floor(tonumber(coreResult.spinCostRollback or 0) or 0))
  if spinCostRollback > 0 then
    spinCost = math.max(0, (spinCost or 0) - spinCostRollback)
  end
  local bonusNudge = math.max(0, math.floor(tonumber(coreResult.bonusNudge or 0) or 0))
  if bonusNudge > 0 and ui then
    local waveNum = getPlayerWaveNumberForUIAndPerWaveRules()
    if (ui._nudgeBonusWaveId or -1) ~= waveNum then
      ui._nudgeBonusWaveId = waveNum
      ui._nudgeBonusCount = 0
    end
    ui._nudgeBonusCount = math.max(0, math.floor(tonumber(ui._nudgeBonusCount or 0) or 0)) + bonusNudge
  end
  if coreResult.freeShopReroll == true and ui then
    ui._freeRerollPending = true
  end
  if coreResult.extraSpawnSym and battlefield and battlefield.spawn then
    local opts = nil
    if coreResult.extraSpawnNoAbsorbEssence == true then
      opts = { noAbsorbEssence = true }
    end
    if playUnitEnteringSound then playUnitEnteringSound() end
    battlefield:spawn(coreResult.extraSpawnSym, 1, opts)
  end
end

function addHPPopup(amount)
  table.insert(hpPopups, { amt = amount, t = 0, dur = 1.35 })
end

local function clamp(x, a, b) return math.max(a, math.min(b, x)) end

-- Trigger the exact per-line hit FX (squash + machine jitter + screen shake)
function triggerLineHitFX(lineIndex, opts)
  local i = tonumber(lineIndex or 3) or 3
  local cfg = (ui and ui.slot and ui.slot.lineHitSquash) or { amp = 0.06, dur = 0.40 }
  -- Slot background squash
  do
    slotBgSquash.active = true
    slotBgSquash.t = 0
    slotBgSquash.dur = cfg.dur or 0.40
    local mul = 1.0
    if cfg.ampByLine and type(cfg.ampByLine) == 'table' then
      mul = tonumber(cfg.ampByLine[i] or 1.0) or 1.0
    end
    local sMul = (opts and opts.squash and opts.squash.ampMul) or 1.0
    local sDurMul = (opts and opts.squash and opts.squash.durMul) or 1.0
    slotBgSquash.amp = (cfg.amp or 0.06) * mul * sMul
    slotBgSquash.dur = math.max(0.01, slotBgSquash.dur * sDurMul)
  end


  -- Machine jitter
  do
    local sh = cfg.shake or {}
    slotBgJitter.active = true
    slotBgJitter.t = 0
    local jDurMul = (opts and opts.jitter and opts.jitter.durMul) or 1.0
    local jFreqMul = (opts and opts.jitter and opts.jitter.freqMul) or 1.0
    slotBgJitter.dur = math.max(0.01, (sh.dur or 0.22) * jDurMul)
    slotBgJitter.freq = math.max(0.01, (sh.freq or 16) * jFreqMul)
    slotBgJitter.axis = (opts and opts.jitter and opts.jitter.axis) or sh.axis or 'xy'
    local mul = 1.0
    if sh.byLine and type(sh.byLine) == 'table' then
      mul = tonumber(sh.byLine[i] or 1.0) or 1.0
    end
    local jAmpMul = (opts and opts.jitter and opts.jitter.ampMul) or 1.0
    slotBgJitter.ampPx = (sh.ampPx or 2.0) * mul * jAmpMul
  end
  -- Whole-screen shake
  do
    local sh2 = cfg.screenShake or {}
    local mul2 = 1.0
    if sh2.byLine and type(sh2.byLine) == 'table' then
      mul2 = tonumber(sh2.byLine[i] or 1.0) or 1.0
    end
    local ssDurMul = (opts and opts.screenShake and opts.screenShake.durMul) or 1.0
    local ssFreqMul = (opts and opts.screenShake and opts.screenShake.freqMul) or 1.0
    local ssAmpMul = (opts and opts.screenShake and opts.screenShake.ampMul) or 1.0
    screenLineShake.active = true
    screenLineShake.t = 0
    screenLineShake.dur = math.max(0.01, (sh2.dur or screenLineShake.dur or 0.16) * ssDurMul)
    screenLineShake.freq = math.max(0.01, (sh2.freq or screenLineShake.freq or 22) * ssFreqMul)
    screenLineShake.axis = (opts and opts.screenShake and opts.screenShake.axis) or sh2.axis or screenLineShake.axis or
        'xy'
    screenLineShake.ampPx = ((sh2.ampPx or screenLineShake.ampPx or 1.2) * mul2) * ssAmpMul
    screenLineShake.x, screenLineShake.y = 0, 0
  end
end

function love.load(args)
  webBootLog('love.load start')
  love.graphics.setDefaultFilter('nearest', 'nearest', 1)
  ui = uiConfig.init()
  webBootLog('ui init done')
  -- Expose UI config globally so renderer (render.lua) can access ui.battle.primeStrengthBeam.
  -- Without this, render.lua sees nil (main.lua kept ui local), causing beam to use hardcoded defaults.
  _G.ui = ui
  -- Pass ui config to mainMenu so it can access restartConfirm settings
  if mainMenu and mainMenu.setUI then
    mainMenu.setUI(ui)
  end

  -- Load Save Data
  local save = require('src.save')
  local savedData = save.load()
  webBootLog('save load done')
  local initialLanguage = detectInitialLanguage(args)
  if savedData then
    if savedData.originite and mainMenu.setOriginiteAmount then
      mainMenu.setOriginiteAmount(savedData.originite)
    end
    if savedData.upgrades and upgradeScene.setUpgradeState then
      upgradeScene.setUpgradeState(savedData.upgrades)
    end
    if savedData.unlockedStages and mainMenu.stageSelect then
      mainMenu.stageSelect.unlockedStages = savedData.unlockedStages
      mainMenu.stageSelect.newStages = mainMenu.stageSelect.newStages or {}
      if savedData.newStages then
        mainMenu.stageSelect.newStages = savedData.newStages
      else
        -- Fallback for legacy save files: mark unlocked stages as new
        for i = 2, 3 do
          if savedData.unlockedStages[i] then
            mainMenu.stageSelect.newStages[i] = true
          end
        end
      end
    end
    if savedData.unlockedDifficulties and mainMenu.stageSelect then
      mainMenu.stageSelect.unlockedDifficulties = savedData.unlockedDifficulties
    end
    if savedData.clearedDifficulties and mainMenu.stageSelect then
      mainMenu.stageSelect.clearedDifficulties = savedData.clearedDifficulties
    end
    if type(savedData.originiteFirstReachedGates) == 'table' then
      OriginiteFirstReachedGates = savedData.originiteFirstReachedGates
    end
    if savedData.settings then
      ui.menuSettings = ui.menuSettings or {}
      if savedData.settings.displayMode then ui.menuSettings.displayMode = savedData.settings.displayMode end
      if savedData.settings.masterVolume then ui.menuSettings.masterVolume = savedData.settings.masterVolume end
      if savedData.settings.sfxVolume then ui.menuSettings.sfxVolume = savedData.settings.sfxVolume end
      if savedData.settings.bgmVolume then ui.menuSettings.bgmVolume = savedData.settings.bgmVolume end
      if savedData.settings.language then
        ui.menuSettings.language = savedData.settings.language
        _G.currentGameLang = savedData.settings.language
      end
      if savedData.settings.tutorialEnabled ~= nil then
        ui.menuSettings.tutorialEnabled = savedData.settings.tutorialEnabled == true
      end

      -- Apply volume
      if love.audio and love.audio.setVolume then
        love.audio.setVolume(ui.menuSettings.masterVolume or 1.0)
      end
    end
  else
    ui.menuSettings = ui.menuSettings or {}
    ui.menuSettings.displayMode = 'borderless'
  end
  ui.menuSettings = ui.menuSettings or {}
  if not ui.menuSettings.language then
    ui.menuSettings.language = initialLanguage
  end
  _G.currentGameLang = ui.menuSettings.language or initialLanguage or 'en'
  if uiConfig and uiConfig.reloadLanguageFonts then
    uiConfig.reloadLanguageFonts(ui)
  end
  if Render2 and Render2.reloadLanguageFonts then
    Render2.reloadLanguageFonts(ui)
  end
  if upgradeScene and upgradeScene.reloadLanguageFonts then
    upgradeScene.reloadLanguageFonts(ui)
  end
  if mainMenu and mainMenu.reloadFonts then
    mainMenu.reloadFonts()
  end

  -- Reset session state for a fresh run (coins, spins, prices, timers, overlays, cores, battlefield)
  do
    econ = constants.economy or {}
    coins = getStartingGold()
    -- Initialize 정수 currency balance
    jungsu = 0
    displayJungsu = jungsu
    jungsuAnim.accum = 0
    spinsInWave = 0
    spinsLeft = 6
    paidBought = 0
    paidSpinsInWave = 0
    spinCost = (econ and econ.spins and econ.spins.paidStartCost) or 100
    spinCostStep = (econ and econ.spins and econ.spins.paidCostStep) or 50
    lastSpinWasPaid = false
    lastSpinWasFirstPaid = false
    lastPaidSpinCost = 0
    lastPaidSpinCoinsBefore = 0
    lastPaidSpinIndex = 0
    lastPaidSpinCostIncreaseApplied = 0
    lastSpinWasFirstPaid = false
    freeSpinCredits = 0
    nudgeSpinDiscountPending = false
    spinCount = 0
    coreSelectionsMade = 0
    coreFreeRerollsRemaining = math.max(0, math.floor(tonumber(getCoreFreeRerollBonus()) or 0))
    coinPopups = {}
    jungsuPopups = {}
    hpPopups = {}
    if ui then
      ui._coinPopupsActive = false
      ui._coreSelectRerollCost = nil
    end
    first3Guarantee = { active = true, spins = 0, won = false }
    phase = 'menu'
    -- Reset wave timer visuals/state
    if waveTimer then
      waveTimer.t = 0
      waveTimer.state = 'countdown'
      waveTimer.fadeT = 0
      waveTimer.appearT = 0
    end
    -- Ensure pause overlay is closed and hidden
    ui.pauseOverlayState = {
      y = (ui and ui.pauseOverlay and ui.pauseOverlay.hiddenY) or -((ui and ui.virtual and ui.virtual.H) or 128),
      v = 0,
      active = false,
      settingsMode = false
    }
    -- Clear any pre-spin animation sequence
    if ui._preSpinSeq then ui._preSpinSeq = nil end
    -- Reset cores (clear inventory/stacks)
    local ok, Cores = pcall(require, 'src.game.cores')
    if ok and Cores and Cores.reset then Cores.reset() end
  end
  -- Expose current 정수 balance to UI for rendering
  ui.jungsuBalance = displayJungsu
  ui.jungsuBalanceTarget = jungsu
  -- Apply slot blink parameters from config (after ui is available)
  do
    local cfg = ui and ui.slotBlink or nil
    if cfg then
      slotOverBlink.enabled = (cfg.enabled ~= false)
      if tonumber(cfg.speedHz or 0) and cfg.speedHz > 0 then slotOverBlink.speedHz = cfg.speedHz end
      if tonumber(cfg.minAlpha or 0) then slotOverBlink.minAlpha = cfg.minAlpha end
      if tonumber(cfg.maxAlpha or 0) then slotOverBlink.maxAlpha = cfg.maxAlpha end
      if cfg.color and type(cfg.color) == 'table' then slotOverBlink.color = cfg.color end
    end
  end
  -- Apply configurable core background animation speed if provided
  if coreBgAnim and ui and ui.coreBackground and ui.coreBackground.riseDur then
    coreBgAnim.riseDur = ui.coreBackground.riseDur
  end
  -- Apply configurable number overlay slide parameters
  if ui and ui.coreBackgroundNumber then
    if ui.coreBackgroundNumber.slideDur then coreNumAnim.slideDur = ui.coreBackgroundNumber.slideDur end
    if ui.coreBackgroundNumber.fromX then coreNumAnim.fromX = ui.coreBackgroundNumber.fromX else coreNumAnim.fromX = -32 end
    if ui.coreBackgroundNumber.startAfter then coreNumAnim.startAfter = ui.coreBackgroundNumber.startAfter end
    if ui.coreBackgroundNumber.startDelay then coreNumAnim.startDelay = ui.coreBackgroundNumber.startDelay end
    -- initialize to fromX again after config applied
    coreNumAnim.x = coreNumAnim.fromX or (-ui.virtual.W)
  else
    coreNumAnim.fromX = -32
    coreNumAnim.x = coreNumAnim.fromX
  end
  -- Set default font globally to the configured UI font (loaded from src/data/font if available)
  if ui and ui.font then
    love.graphics.setFont(ui.font)
  end
  -- Initialize info overlay runtime state (hidden off-screen by default)
  ui.infoOverlayState = ui.infoOverlayState or {
    y = (ui and ui.infoOverlay and ui.infoOverlay.hiddenY) or -((ui and ui.virtual and ui.virtual.H) or 128),
    v = 0
  }
  -- Initialize item info overlay state (hidden off-screen by default)
  ui.itemInfoOverlayState = ui.itemInfoOverlayState or {
    y = (ui and ui.itemInfoOverlay and ui.itemInfoOverlay.hiddenY) or -((ui and ui.virtual and ui.virtual.H) or 128),
    v = 0
  }
  -- Initialize shop overlay state (slides like information overlay; hidden by default)
  ui.shopOverlayState = ui.shopOverlayState or {
    y = (ui and ui.infoOverlay and ui.infoOverlay.hiddenY) or -((ui and ui.virtual and ui.virtual.H) or 128),
    v = 0
  }
  -- Initialize pause option window overlay state (hidden by default)
  ui.pauseOverlayState = ui.pauseOverlayState or {
    y = (ui and ui.pauseOverlay and ui.pauseOverlay.hiddenY) or -((ui and ui.virtual and ui.virtual.H) or 128),
    v = 0,
    active = false,
    settingsMode = false
  }
  -- Load custom cursor sprite and hide the system cursor if available.
  -- The game draws this sprite itself so it can scale with the low-resolution
  -- canvas. Hardware cursors stay at native pixel size on Linux/WSLg and look
  -- too small compared with the in-game UI.
  do
    local p = 'src/sprites/background/cursor.png'
    local osName = love.system and love.system.getOS and love.system.getOS() or nil
    local info = love.filesystem.getInfo(p)
    if info then
      cursorImage = love.graphics.newImage(p)
      cursorImage:setFilter('nearest', 'nearest')
      if osName == 'Linux' and love.image and love.image.newImageData then
        local okData, imgData = pcall(love.image.newImageData, p)
        if okData and imgData then
          _linuxGameCursorImageData = imgData
          _linuxGameCursorAppliedScale = nil
        end
      end
      -- Hide OS cursor since we draw our own.
      -- setVisible(false) alone is not enough on macOS: the system can silently
      -- restore the cursor when the app regains focus, switches spaces, or exits
      -- fullscreen.  Instead we install a fully-transparent 16x16 hardware cursor
      -- so that even if macOS "shows" the cursor it remains invisible.
      pcall(function()
        if love.mouse.newCursor and love.image then
          -- macOS often rejects 1x1 hardware cursors; 16x16 is a safe minimum.
          -- newly created ImageData is transparent (0,0,0,0) by default.
          local imgData = love.image.newImageData(16, 16)
          _blankCursor = love.mouse.newCursor(imgData, 0, 0)
        end
      end)
      
      -- Install a transparent hardware cursor when possible, but still keep the OS
      -- cursor hidden. Some Linux/WSLg compositors ignore transparent SDL cursors
      -- while honoring setVisible(false), otherwise the native cursor can appear
      -- together with the game's drawn cursor.
      if _blankCursor then
        pcall(love.mouse.setCursor, _blankCursor)
      end
      love.mouse.setVisible(false)
      -- Set hotspot:
      -- 1) Prefer explicit ui.cursor.hotspotX/Y
      -- 2) Otherwise, use a pixel-stable center: (size-1)/2
      --    (For even-sized sprites this avoids a 0.5px bias that can feel like "clicks are to the right".)
      do
        local iw = cursorImage:getWidth()
        local ih = cursorImage:getHeight()
        local hsx = nil
        local hsy = nil
        if ui and ui.cursor then
          hsx = ui.cursor.hotspotX
          hsy = ui.cursor.hotspotY
        end
        if hsx == nil or hsy == nil then
          hsx = math.floor((iw - 1) / 2)
          hsy = math.floor((ih - 1) / 2)

          -- Small calibration: our cursor sprite has slight visual padding, so
          -- shifting hotspot a bit left better matches perceived center.
          hsx = hsx - 2
          if hsx < 0 then hsx = 0 end
          if hsx > (iw - 1) then hsx = iw - 1 end
        end
        cursorHotspotX = hsx
        cursorHotspotY = hsy
        -- Expose cursor metrics to UI so tooltips can measure from sprite bounds (not just point)
        ui.cursor = ui.cursor or {}
        ui.cursor.spriteW = iw
        ui.cursor.spriteH = ih
        -- Keep explicit hotspot overrides if provided; otherwise record the resolved defaults
        if ui.cursor.hotspotX == nil then ui.cursor.hotspotX = hsx end
        if ui.cursor.hotspotY == nil then ui.cursor.hotspotY = hsy end
      end
      if osName == 'Linux' and _linuxGameCursorImageData then
        cursorImage = nil
        if applyLinuxGameCursorHardware then applyLinuxGameCursorHardware() end
      end
    else
      -- Fallback: keep system cursor visible if sprite is missing
      love.mouse.setVisible(true)
    end
  end
  -- Fireman shake shared state (used by both background and sprite for synchronized motion)
  ui.firemanShake = ui.firemanShake or { active = false, t = 0, dur = 0, jx = 0, ampPx = 2, freq = 18 }
  -- Heart shake shared state (used by heart overlay and heart number)
  do
    local cfg = ui.heartShake or {}
    heartShake.active = false
    heartShake.t = 0
    heartShake.dur = cfg.dur or heartShake.dur
    heartShake.ampPx = cfg.ampPx or heartShake.ampPx
    heartShake.freq = cfg.freq or heartShake.freq
    heartShake.jx = 0
  end
  canvas = love.graphics.newCanvas(ui.virtual.W, ui.virtual.H)
  canvas:setFilter('nearest', 'nearest')
  webBootLog('main canvas created')
  -- Initialize slot background animation starting above the screen
  slotBgAnim.y = -ui.virtual.H
  slotBgAnim.t = 0
  slotBgAnim.state = 'drop'
  slotBgAnim._dropSfxPlayed = nil
  triggerSlotDropSound()
  -- Prepare core background below the screen (hidden) until slot finishes dropping
  coreBgAnim.y = ui.virtual.H
  coreBgAnim.t = 0
  coreBgAnim.state = 'wait'
  -- Prepare core number overlay off-screen to the left; will slide in after core bg appears
  coreNumAnim.x = -ui.virtual.W
  coreNumAnim.t = 0
  coreNumAnim.state = 'wait'
  -- Prepare heart overlay above the screen; it will drop after slot finishes
  heartDropAnim.y = -ui.virtual.H
  heartDropAnim.t = 0
  heartDropAnim.state = 'wait'
  -- Ensure slot grid is attached to the slot background from the very first frame
  do
    ui.slot = ui.slot or {}
    ui.slot.bgAnimX = 0
    ui.slot.bgAnimY = slotBgAnim.y or (-ui.virtual.H)
  end
  -- Load full-screen background images (pixel-perfect)
  do
    local p = 'src/sprites/background/mainbackground/mainbackground.png'
    local info = love.filesystem.getInfo(p)
    if info then
      backgroundMainImage = love.graphics.newImage(p)
      backgroundMainImage:setFilter('nearest', 'nearest')
    end
  end
  -- Load settingbar handle image
  do
    local p = 'src/sprites/background/menu/settingbar.png'
    local info = love.filesystem.getInfo(p)
    if info then
      backgroundSettingBarImage = love.graphics.newImage(p)
      backgroundSettingBarImage:setFilter('nearest', 'nearest')
    end
  end
  -- Load mainbackgroundpaper.png (drawn above mainbackground, below battlefield sprites)
  do
    local p = 'src/sprites/background/mainbackground/mainbackgroundpaper.png'
    local info = love.filesystem.getInfo(p)
    if info then
      backgroundMainPaperImage = love.graphics.newImage(p)
      backgroundMainPaperImage:setFilter('nearest', 'nearest')
    end
  end
  -- Removed iteminvertory.png (no longer used)
  -- Load item panel, panel shadow, and cooldown overlay (drawn behind paperfront for purchased relics; cooltime overlay drawn above panel+shadow)
  do
    local p1 = 'src/sprites/background/button/itempanel.png'
    local i1 = love.filesystem.getInfo(p1)
    if i1 then
      backgroundItemPanelImage = love.graphics.newImage(p1)
      backgroundItemPanelImage:setFilter('nearest', 'nearest')
      -- Also load ImageData for pixel-accurate hover hit-test
      local ok, id = pcall(love.image.newImageData, p1)
      if ok and id then backgroundItemPanelData = id end
    end
    local pBroken = 'src/sprites/background/button/itempanelbroken.png'
    local iBroken = love.filesystem.getInfo(pBroken)
    if iBroken then
      backgroundItemPanelBrokenImage = love.graphics.newImage(pBroken)
      backgroundItemPanelBrokenImage:setFilter('nearest', 'nearest')
    end
    -- Stone Passive Panel Color Swap Shader
    _stonePassivePanelShader = love.graphics.newShader([[
      extern vec3 cIn1;
      extern vec3 cOut1;
      extern vec3 cIn2;
      extern vec3 cOut2;
      vec4 effect(vec4 color, Image tex, vec2 texture_coords, vec2 screen_coords) {
          vec4 texColor = Texel(tex, texture_coords);
          vec3 c = texColor.rgb;
          float d1 = distance(c, cIn1);
          float d2 = distance(c, cIn2);
          if (d1 < 0.05) { return color * vec4(cOut1, texColor.a); }
          if (d2 < 0.05) { return color * vec4(cOut2, texColor.a); }
          return color * texColor;
      }
    ]])
    local p2 = 'src/sprites/background/button/itempanelshadow.png'
    local i2 = love.filesystem.getInfo(p2)
    if i2 then
      backgroundItemPanelShadowImage = love.graphics.newImage(p2)
      backgroundItemPanelShadowImage:setFilter('nearest', 'nearest')
    end
    local p2Uncommon = 'src/sprites/background/button/itempanelshadowuncommon.png'
    local i2Uncommon = love.filesystem.getInfo(p2Uncommon)
    if i2Uncommon then
      backgroundItemPanelShadowUncommonImage = love.graphics.newImage(p2Uncommon)
      backgroundItemPanelShadowUncommonImage:setFilter('nearest', 'nearest')
    end
    -- Character panel sprite (leftmost slot anchor)
    local pChar = 'src/sprites/background/button/chracterpanel.png'
    local iChar = love.filesystem.getInfo(pChar)
    if iChar then
      backgroundCharacterPanelImage = love.graphics.newImage(pChar)
      backgroundCharacterPanelImage:setFilter('nearest', 'nearest')
      local okC, idC = pcall(love.image.newImageData, pChar)
      if okC and idC then backgroundCharacterPanelData = idC end
    end
    -- Cooltime overlay sprite (drawn above panel & shadow, below icon)
    local p3 = 'src/sprites/background/button/itempanelcooltime.png'
    local i3 = love.filesystem.getInfo(p3)
    if i3 then
      backgroundItemPanelCooltimeImage = love.graphics.newImage(p3)
      backgroundItemPanelCooltimeImage:setFilter('nearest', 'nearest')
      -- Load ImageData to measure the exact visible (non-transparent) vertical span
      local ok, id = pcall(love.image.newImageData, p3)
      if ok and id then
        backgroundItemPanelCooltimeData = id
        local w, h = id:getWidth(), id:getHeight()
        local threshold = 0.05
        local top = h
        local bottom = -1
        local rowSpans = {}
        for y = 0, h - 1 do
          local rowHas = false
          local x = 0
          local segments = {}
          while x < w do
            local _, _, _, a = id:getPixel(x, y)
            if a and a > threshold then
              rowHas = true
              local startX = x
              x = x + 1
              while x < w do
                local _, _, _, a2 = id:getPixel(x, y)
                if not (a2 and a2 > threshold) then break end
                x = x + 1
              end
              local endX = x - 1
              table.insert(segments, { start = startX, finish = endX })
            else
              x = x + 1
            end
          end
          if rowHas then
            if y < top then top = y end
            if y > bottom then bottom = y end
            rowSpans[y] = { segments = segments }
          end
        end
        if bottom >= top and top >= 0 and bottom < h then
          backgroundItemPanelCooltimeBBox = { top = top, bottom = bottom, height = (bottom - top + 1) }
          -- Collapse to ordered array of spans from top downward (only visible rows)
          local ordered = {}
          for y = top, bottom do
            local rs = rowSpans[y]
            if rs and rs.segments and #rs.segments > 0 then
              -- Precompute pixel height =1 row; store y for later scaling
              rs.y = y
              table.insert(ordered, rs)
            end
          end
          backgroundItemPanelCooltimeRowSpans = ordered
        end
      end
    end
  end
  -- Load mainbackgroundpaperfront.png (drawn above icons and mainbackgroundpaper, but below battlefield1 sprites)
  do
    local p = 'src/sprites/background/mainbackground/mainbackgroundpaperfront.png'
    local info = love.filesystem.getInfo(p)
    if info then
      backgroundMainPaperFrontImage = love.graphics.newImage(p)
      backgroundMainPaperFrontImage:setFilter('nearest', 'nearest')
    end
  end
  -- Load shopbackground.png (drawn only in shop mode, above paperfront layer)
  do
    local p = 'src/sprites/background/mainbackground/shopbackground.png'
    local info = love.filesystem.getInfo(p)
    if info then
      backgroundShopBackgroundImage = love.graphics.newImage(p)
      backgroundShopBackgroundImage:setFilter('nearest', 'nearest')
    end
  end
  -- Load shopbackgroundinvenbackground.png (drawn only in shop mode above shopbackground)
  do
    local p = 'src/sprites/background/mainbackground/shopbackgroundinvenbackground.png'
    local info = love.filesystem.getInfo(p)
    if info then
      backgroundShopInvenBackgroundImage = love.graphics.newImage(p)
      backgroundShopInvenBackgroundImage:setFilter('nearest', 'nearest')
    end
  end
  -- Load shopkeeper.png (4 frames @ 63x68, animated in shop mode above inven background)
  do
    local paths = {
      'src/sprites/background/mainbackground/shopkeeper.png',
      'sprites/background/mainbackground/shopkeeper.png',
    }
    local img
    for _, p in ipairs(paths) do
      if love.filesystem.getInfo(p) then
        local ok, loaded = pcall(love.graphics.newImage, p)
        if ok and loaded then
          img = loaded
          break
        end
      end
    end
    if img then
      img:setFilter('nearest', 'nearest')
      local iw, ih = img:getWidth(), img:getHeight()
      local fw, fh = 63, 68
      local frameCount = 4
      local quads = {}
      for i = 1, frameCount do
        quads[i] = love.graphics.newQuad((i - 1) * fw, 0, fw, fh, iw, ih)
      end
      shopkeeper = {
        image = img,
        frameW = fw,
        frameH = fh,
        frameCount = frameCount,
        quads = quads,
        anim = { t = 0, frame = 1 },
      }
    end
  end
  -- Load shopbackgroundinfobackground.png (drawn only in shop mode above coreScrollMessage & shopbackground)
  do
    local p = 'src/sprites/background/mainbackground/shopbackgroundinfobackground.png'
    local info = love.filesystem.getInfo(p)
    if info then
      backgroundShopInfoBackgroundImage = love.graphics.newImage(p)
      backgroundShopInfoBackgroundImage:setFilter('nearest', 'nearest')
    end
  end
  -- Load stonequestbackground.png (drawn only in stone mode)
  do
    local p = 'src/sprites/background/mainbackground/stonequestbackground.png'
    local info = love.filesystem.getInfo(p)
    if info then
      backgroundStoneQuestBackgroundImage = love.graphics.newImage(p)
      backgroundStoneQuestBackgroundImage:setFilter('nearest', 'nearest')
    end
  end
  -- Load core background (full-screen, rendered as-is on the virtual canvas)
  do
    local p = 'src/sprites/background/mainbackground/corebackground.png'
    local info = love.filesystem.getInfo(p)
    if info then
      backgroundCoreImage = love.graphics.newImage(p)
      backgroundCoreImage:setFilter('nearest', 'nearest')
    end
  end
  -- Load core background number overlay (full-screen, authored at virtual size)
  do
    local p1 = 'src/sprites/background/mainbackground/corebackgroundnumber.png'
    local info1 = love.filesystem.getInfo(p1)
    if info1 then
      backgroundCoreNumberImage = love.graphics.newImage(p1)
      backgroundCoreNumberImage:setFilter('nearest', 'nearest')
    else
      -- Fallback to item filename with space if present
      local p2 = 'src/sprites/background/mainbackground/corebackground number.png'
      local info2 = love.filesystem.getInfo(p2)
      if info2 then
        backgroundCoreNumberImage = love.graphics.newImage(p2)
        backgroundCoreNumberImage:setFilter('nearest', 'nearest')
      end
    end
  end
  -- Slot background (drawn with sticky offset)
  do
    local p = 'src/sprites/background/mainbackground/slotbackground.png'
    local info = love.filesystem.getInfo(p)
    if info then
      backgroundSlotImage = love.graphics.newImage(p)
      backgroundSlotImage:setFilter('nearest', 'nearest')
    end
  end
  do
    local p = 'src/sprites/background/mainbackground/slotbackgroundcolourfilter.png'
    local info = love.filesystem.getInfo(p)
    if info then
      backgroundSlotColourFilterImage = love.graphics.newImage(p)
      backgroundSlotColourFilterImage:setFilter('nearest', 'nearest')
    end
  end
  -- Slot rope overlay (sticks to slot background)
  do
    local p = 'src/sprites/background/mainbackground/slotrope.png'
    local info = love.filesystem.getInfo(p)
    if info then
      backgroundSlotRopeImage = love.graphics.newImage(p)
      backgroundSlotRopeImage:setFilter('nearest', 'nearest')
    end
  end
  -- Slot shadow overlay (sticks to slot background)
  do
    local p = 'src/sprites/background/mainbackground/slotshadow.png'
    local info = love.filesystem.getInfo(p)
    if info then
      backgroundSlotShadowImage = love.graphics.newImage(p)
      backgroundSlotShadowImage:setFilter('nearest', 'nearest')
    end
  end
  do
    -- Left-side overlay background, must stick to slot background motion
    local p = 'src/sprites/background/mainbackground/slotleftbackground.png'
    local info = love.filesystem.getInfo(p)
    if info then
      backgroundSlotLeftImage = love.graphics.newImage(p)
      backgroundSlotLeftImage:setFilter('nearest', 'nearest')
    end
  end
  -- Slot symbol odds overlay (full-screen, sticky with slot background)
  do
    local candidates = {
      'src/sprites/background/mainbackground/symbolodds.png.png',
      'src/sprites/background/mainbackground/symbolodds.png',
    }
    for _, p in ipairs(candidates) do
      local info = love.filesystem.getInfo(p)
      if info then
        backgroundSymbolOddsImage = love.graphics.newImage(p)
        backgroundSymbolOddsImage:setFilter('nearest', 'nearest')
        break
      end
    end
  end
  -- Load monster body overlay (full-screen, sticky with slot background)
  do
    local p = 'src/sprites/background/mainbackground/monsterbody.png'
    local info = love.filesystem.getInfo(p)
    if info then
      backgroundMonsterBodyImage = love.graphics.newImage(p)
      backgroundMonsterBodyImage:setFilter('nearest', 'nearest')
    end
  end
  -- Load monster head overlay (full-screen, sticky with slot background)
  do
    local p = 'src/sprites/background/mainbackground/monsterheadshadow.png'
    local info = love.filesystem.getInfo(p)
    if info then
      backgroundMonsterHeadShadowImage = love.graphics.newImage(p)
      backgroundMonsterHeadShadowImage:setFilter('nearest', 'nearest')
    end
  end
  do
    local p = 'src/sprites/background/mainbackground/monsterhead.png'
    local info = love.filesystem.getInfo(p)
    if info then
      backgroundMonsterHeadImage = love.graphics.newImage(p)
      backgroundMonsterHeadImage:setFilter('nearest', 'nearest')
      local okData, idata = pcall(love.image.newImageData, p)
      if okData then backgroundMonsterHeadData = idata end
    end
  end
  -- Load monster head (laugh variant) and init animation state
  do
    local p = 'src/sprites/background/mainbackground/monsterheadlaugh.png'
    local info = love.filesystem.getInfo(p)
    if info then
      backgroundMonsterHeadLaughImage = love.graphics.newImage(p)
      backgroundMonsterHeadLaughImage:setFilter('nearest', 'nearest')
      local okData, idata = pcall(love.image.newImageData, p)
      if okData then backgroundMonsterHeadLaughData = idata end
    end
    local cfg = (ui and ui.monster and ui.monster.headLaugh) or {}
    monsterHeadAnim = {
      mode = 'idle',
      t = 0,
      dur = cfg.dur or 0.7,
      ampPx = cfg.ampPx or 2,
      freq = cfg.freq or 4
    }
  end
  -- Load monster eyeshine sprite (drawn twice over monster head on jackpot)
  do
    local p = 'src/sprites/background/mainbackground/monstereyeshine.png'
    local info = love.filesystem.getInfo(p)
    if info then
      backgroundMonsterEyeShineImage = love.graphics.newImage(p)
      backgroundMonsterEyeShineImage:setFilter('nearest', 'nearest')
    end
    -- Apply config defaults for eyeshine FX
    if ui and ui.monster and ui.monster.eyesShine then
      local cfg = ui.monster.eyesShine
      eyesShineFX.dur = cfg.dur or eyesShineFX.dur
      eyesShineFX.scaleFrom = (cfg.scaleFrom ~= nil) and cfg.scaleFrom or eyesShineFX.scaleFrom
      eyesShineFX.scaleTo = (cfg.scaleTo ~= nil) and cfg.scaleTo or eyesShineFX.scaleTo
      eyesShineFX.fadeIn = (cfg.fadeIn ~= nil) and cfg.fadeIn or eyesShineFX.fadeIn
    end
  end
  -- Load wave counter full-screen overlay (sticks to slot background like other backgrounds)
  do
    local p = 'src/sprites/background/mainbackground/wavecounter.png'
    local info = love.filesystem.getInfo(p)
    if info then
      backgroundWaveCounterImage = love.graphics.newImage(p)
      backgroundWaveCounterImage:setFilter('nearest', 'nearest')
    end
  end
  -- Load fireman full-screen background (sticky with slot background)
  do
    local p = 'src/sprites/background/mainbackground/firemanbackground.png'
    local info = love.filesystem.getInfo(p)
    if info then
      backgroundFiremanBgImage = love.graphics.newImage(p)
      backgroundFiremanBgImage:setFilter('nearest', 'nearest')
      -- Load ImageData for precise alpha hit-testing
      local ok, idata = pcall(love.image.newImageData, p)
      if ok and idata then backgroundFiremanBgData = idata end
    end
  end
  -- Load fireman sprite sheet (20x20 frames) and build per-row quads
  do
    local p = 'src/sprites/background/mainbackground/fireman.png'
    local info = love.filesystem.getInfo(p)
    if info then
      firemanSpriteImage = love.graphics.newImage(p)
      firemanSpriteImage:setFilter('nearest', 'nearest')
      -- ImageData for alpha hit-testing
      local ok, idata = pcall(love.image.newImageData, p)
      if ok and idata then firemanSpriteImageData = idata end
      local iw, ih = firemanSpriteImage:getWidth(), firemanSpriteImage:getHeight()
      local fw, fh = 20, 20
      if iw > 0 and ih > 0 then
        local cols = math.max(1, math.floor(iw / fw))
        local rows = math.max(1, math.floor(ih / fh))
        fireman = {
          image = firemanSpriteImage,
          frameW = fw,
          frameH = fh,
          rows = {}, -- rows[r] = { quads... }
          anim = { name = 'offidle', t = 0, frame = 1 },
          animations = {
            offidle = { row = 1, frames = 1, speed = 0.20, loop = true },
            on      = { row = 2, frames = 5, speed = 0.10, loop = false },
            onidle  = { row = 3, frames = 5, speed = 0.12, loop = true },
            off     = { row = 4, frames = 5, speed = 0.10, loop = false },
          }
        }
        for r = 1, rows do
          fireman.rows[r] = {}
          for c = 1, cols do
            local q = love.graphics.newQuad((c - 1) * fw, (r - 1) * fh, fw, fh, iw, ih)
            table.insert(fireman.rows[r], q)
          end
        end
      end
    end
  end
  -- (Removed spin button image loads; spinstick sprite from assets.lua used instead)
  updateScreenScale()
  webBootLog('screen scale updated')
  loadedAssets = assets.load()
  webBootLog('assets.load done')
  if mainMenu and mainMenu.setAssets then
    mainMenu.setAssets(loadedAssets)
  end
  if loadedAssets and loadedAssets.audio and ui and ui.menuSettings then
    local v = ui.menuSettings.sfxVolume or 1.0
    local gains = loadedAssets.audioBaseGain
    for k, src in pairs(loadedAssets.audio) do
      if type(src) == 'userdata' and src.setVolume then
        local bg = (gains and gains[k]) or 1.0
        src:setVolume(v * bg)
      end
    end
  end
  -- Window starts hidden (conf.lua). We'll show it after the first fully-rendered
  -- frame to avoid a brief black/blank flash.
  windowShowPending = 10
  -- Expose fireman background to renderer so it can be layered above battlefield1
  if loadedAssets then
    loadedAssets.ui = loadedAssets.ui or {}
    loadedAssets.ui.firemanBackground = backgroundFiremanBgImage
    loadedAssets.ui.firemanBackgroundData = backgroundFiremanBgData
  end
  slot = slotGame.new(ui)
  slot:initGrid()
  webBootLog('slot init done')
  slot.onNudgeComplete = handleNudgeComplete
  slot.reelStopSfx = loadedAssets and loadedAssets.audio and loadedAssets.audio.reelStop
  battlefield = battlefieldMod.new(ui)
  webBootLog('battlefield init done')
  ui.battlefield = battlefield
  if _G.Render2 and _G.Render2.resetDpsWindow then
    _G.Render2.resetDpsWindow(ui, battlefield)
  end
  -- pass assets reference for animated units
  battlefield.assets = loadedAssets
  -- expose wave timer to battlefield for UI rendering
  battlefield.waveTimer = waveTimer
  -- Economy hooks from battlefield
  battlefield.onCoinEvent = function(info)
    local amt = (info and info.amount) or 0
    if amt ~= 0 then
      coins = math.max(0, coins + amt)
    end
    addCoinPopup(amt)
  end
  battlefield.onSymbolsChange = function(maxSameCount, uniqueCount, absorbedCount, maxImprintCount, maxRankCount,
                                         maxAbsorbedUniqueSymbols, hasMelee, hasRanged)
    if questMod and questMod.onUnitsChange then
      questMod.onUnitsChange(maxSameCount)
    end
    if questMod and questMod.onUniqueUnitsChange then
      questMod.onUniqueUnitsChange(uniqueCount)
    end
    if questMod and questMod.onRosterAbsorbChange then
      questMod.onRosterAbsorbChange(absorbedCount)
    end
    if questMod and questMod.onMaxImprintsChange then
      questMod.onMaxImprintsChange(maxImprintCount)
    end
    if questMod and questMod.onMaxRankChange then
      questMod.onMaxRankChange(maxRankCount)
    end
    if questMod and questMod.onMaxAbsorbedUniqueSymbolsChange then
      questMod.onMaxAbsorbedUniqueSymbolsChange(maxAbsorbedUniqueSymbols)
    end
    if questMod and questMod.onRosterCompositionChange then
      questMod.onRosterCompositionChange(hasMelee, hasRanged)
    end
  end
  -- Award 정수 on each successful absorb
  battlefield.onAbsorb = function(info)
    if Tutorial and Tutorial.onAbsorbCompleted then Tutorial.onAbsorbCompleted(ui, info) end
    do
      local ok, Cores = pcall(require, 'src.game.cores')
      if ok and Cores and Cores.onAbsorb then
        local coreResult = Cores.onAbsorb({
          waveId = battlefield and battlefield.wave and battlefield.wave.id or 0,
          info = info,
        })
        applyCoreSpinResultRewards(coreResult)
      end
    end
    local extra = 0
    local extraGold = 0
    if info and info.victim and info.victim.noAbsorbEssence == true then
      -- Core bonus units can opt out of absorb essence rewards.
    elseif info and info.victim and info.victim.randomOptions then
      for _, opt in ipairs(info.victim.randomOptions) do
        if opt and opt.id == "13" then
          local valStr = tostring(opt.variant and opt.variant.value or "0")
          local num = tonumber(valStr:match('[-+]?%d+')) or 0
          extra = extra + num
        elseif opt and opt.id == "18" then
          local valStr = tostring(opt.variant and opt.variant.value or "0")
          local num = tonumber(valStr:match('[-+]?%d+')) or 0
          extraGold = extraGold + num
        end
      end
    end
    local gain = extra
    if gain > 0 then
      jungsu = (jungsu or 0) + gain
      ui.jungsuBalanceTarget = jungsu
      if questMod and questMod.onEssenceChange then questMod.onEssenceChange(jungsu) end
      addJungsuPopup(gain)
    end
    if questMod and questMod.onAbsorb then questMod.onAbsorb() end

    if extraGold > 0 then
      coins = (coins or 0) + extraGold
      ui.coinsBalanceTarget = coins
      addCoinPopup(extraGold)
    end
  end
  battlefield.onWaveEnd = function(summary)
    -- Compute wave-end coin rewards based on time and ally deaths
    local waveCfg = (econ and econ.wave) or {}
    local base = waveCfg.baseClear or 0
    local fastMax = waveCfg.fastClearBonusMax or 0
    local fastTime = waveCfg.fastClearTime or 20.0
    local survivalMax = waveCfg.survivalBonusMax or 0
    local condolence = waveCfg.condolenceOnFail or 0
    local victory = summary and summary.victory

    local wid = tonumber((summary and summary.waveId) or (battlefield and battlefield.wave and battlefield.wave.id) or 0) or
        0
    local dur = (summary and summary.duration) or 0
    local deaths = (summary and summary.allyDeaths) or 0

    if questMod and questMod.onWaveEnd then
      questMod.onWaveEnd(summary)
    end

    awardOriginiteForGate(summary)

    -- Random Option 16: Regular Customer (단골 손님 - 웨이브 생존 시 다음 상점 리롤 무료)
    if victory and wid > 0 then
      local hasRegularBenefit = false
      if battlefield and battlefield.rosterUnits then
        for _, ru in ipairs(battlefield.rosterUnits) do
          if ru and ru.randomOptions then
            for _, opt in ipairs(ru.randomOptions) do
              if opt and opt.id == "16" then
                hasRegularBenefit = true
                break
              end
            end
          end
          if hasRegularBenefit then break end
        end
      end
      if hasRegularBenefit then
        ui._freeRerollPending = true
      end
    end

    -- Award 정수 at wave end (base + special bonuses).
    -- Do this early so it still happens even if later coin/UI logic errors.
    do
      ui._lastWaveEndJungsuWaveId = ui._lastWaveEndJungsuWaveId or -1
      if wid ~= (ui._lastWaveEndJungsuWaveId or -1) then
        local gain = 1 -- base gain: +1 정수 per completed wave
        if victory then
          if (wid % 10) == 0 then
            gain = gain + 5 -- Boss wave clear bonus
          elseif (wid % 10) == 5 then
            gain = gain + 3 -- Judgement wave clear bonus
          end
        end
        if gain > 0 then
          jungsu = (jungsu or 0) + gain
          ui.jungsuBalanceTarget = jungsu
          if questMod and questMod.onEssenceChange then questMod.onEssenceChange(jungsu) end
          addJungsuPopup(gain)
        end
        ui._lastWaveEndJungsuWaveId = wid
      end
    end

    local reward = 0
    if victory then
      reward = reward + base
      -- Fast clear: linear from dur=0 -> fastMax, dur>=fastTime -> 0
      if fastMax > 0 and fastTime > 0 then
        local t = math.max(0, math.min(fastTime, dur))
        local frac = 1 - (t / fastTime)
        reward = reward + math.floor(fastMax * frac + 0.5)
      end
      -- Survival: linear from deaths=0 -> survivalMax, deaths>=3 -> 0 (cap at 3 deaths for now)
      if survivalMax > 0 then
        local dfrac = 1 - math.max(0, math.min(1, deaths / 3))
        reward = reward + math.floor(survivalMax * dfrac + 0.5)
      end
    else
      reward = reward + condolence
      if battlefield and not battlefield.gameOver then
        reward = reward + math.max(0, tonumber(getComebackGoldBonus()) or 0)
      end
    end
    if reward ~= 0 then coins = math.max(0, coins + reward) end
    if reward ~= 0 then addCoinPopup(reward) end
    -- Core: grant a non-stacking free spin at wave end for Triggerchest
    do
      local ok, Cores = pcall(require, 'src.game.cores')
      if ok and Cores and type(Cores.getActive) == 'function' then
        local list = Cores.getActive()
        local hasTrigger = false
        for _, inst in ipairs(list or {}) do
          if inst and (inst.key == 'Triggerchest') then
            hasTrigger = true
            break
          end
        end
        if hasTrigger then
          -- Free spins from Triggerchest do NOT stack across waves: always overwrite with exactly 1.
          freeSpinCredits = 1
        end
      end
    end
    -- Base payout granted at end of every wave, in addition to wave rewards
    do
      local baseExtra = 400
      coins = math.max(0, coins + baseExtra)
      addCoinPopup(baseExtra)
    end
    if Tutorial and Tutorial.onWaveEnded then
      Tutorial.onWaveEnded(ui, summary, reward + 400)
    end
    -- Reset spin economy for next wave
    resetWaveEconomy()
    -- Return to spin phase after battle
    phase = 'spin'
    prepIdleT = 0
    uiLocked = false
    -- Reset pre-battle timer on wave end (prep for next wave)
    if waveTimer then
      waveTimer.t = 0
      waveTimer.state = 'countdown'
      waveTimer.fadeT = 0
      waveTimer.appearT = 0
    end
    markRunClearedIfFinalWave(summary)
  end
  -- Tooltip init
  tooltip = tooltipMod.new(ui)
  tooltip.battlefield = battlefield -- Pass battlefield reference for icon access
  ui.tooltip = tooltip
  -- Start with no units and no battle (per request)
  battlefield.rosterSymbols = {}
  battlefield.rosterUnits = {}
  battlefield.waves = {}
  battlefield.waveId = 1
  battlefield.mode = 'spin'
  battlefield.gameOver = false
  battlefield.gameClear = false
  battlefield.clearWaveTarget = nil
  battlefield.clearRewardGranted = false
  battlefield.originiteEarnedThisRun = 0
  battlefield._earlyBaseShieldUsed = false
  battlefield._comebackGuaranteedSpinUsed = false
  battlefield._comebackGuaranteedSpinPending = false
  slot.onPostEvaluate = applyCorePostEvaluate
  -- Spawn units when a win occurs: sequentially reveal each winning line and spawn 1 unit per line
  -- Example: if 3 lines win, highlight line1 and spawn 1 unit, then line2 spawn 1, then line3 spawn 1.
  slot.onWin = function(result)
    if not (result and result.won and result.winningLines) then return end
    if slot._spinInitiatedNearBattleStart then
      if questMod and questMod.onClutchWin then
        questMod.onClutchWin()
      end
    end
    -- Prefer newWinningLines if available (from nudge), otherwise use all winningLines
    local winners = result.newWinningLines or result.winningLines
    if not winners or #winners == 0 then return end
    -- Build ordered steps: { lineId=id, sym='W'|'A'|'S'|'M' }
    -- 1..3 rows, 4..5 diagonals, 6..8 columns
    local lines = {
      { { 1, 1 }, { 1, 2 }, { 1, 3 } },
      { { 2, 1 }, { 2, 2 }, { 2, 3 } },
      { { 3, 1 }, { 3, 2 }, { 3, 3 } },
      { { 1, 1 }, { 2, 2 }, { 3, 3 } },
      { { 1, 3 }, { 2, 2 }, { 3, 1 } },
      { { 1, 1 }, { 2, 1 }, { 3, 1 } },
      { { 1, 2 }, { 2, 2 }, { 3, 2 } },
      { { 1, 3 }, { 2, 3 }, { 3, 3 } },
    }
    local grid = slot.grid or result.grid
    local steps = {}
    if grid then
      for _, id in ipairs(winners) do
        local L = lines[id]
        if L then
          local a = grid[L[1][1]][L[1][2]]
          local b = grid[L[2][1]][L[2][2]]
          local c = grid[L[3][1]][L[3][2]]
          local sym = resolveJokerLineSymbol(a, b, c)
          if sym then
            table.insert(steps, { lineId = id, sym = sym })
          end
        end
      end
    end
    if #steps == 0 then return end
    -- Special case: 3x3 all symbols identical
    local allSame3x3 = false
    do
      if grid then
        local v = grid[1] and grid[1][1]
        if v then
          allSame3x3 = true
          for i = 1, 3 do
            for j = 1, 3 do
              if grid[i] == nil or grid[i][j] ~= v then
                allSame3x3 = false
                break
              end
            end
            if not allSame3x3 then break end
          end
        end
      end
    end
    -- Initialize sequence state on result
    result.winSeq = {
      active = true,
      i = 0,      -- 0 means not started; will increment to 1 on first tick
      t = 0,
      dur = 0.55, -- seconds to display each line
      steps = steps,
      spawnedForStep = false,
    }
    if slot and slot._tutorialSpin then
      result.winSeq.dur = 1.05
      result.winSeq.spawnDelay = 0.48
    end
    -- Ensure highlight system uses per-line list
    result.visibleWinningLines = nil
    result.highlightActive = false
    result.ht = 0
    -- Mark onboarding guarantee satisfied on any win within first 3 spins
    if first3Guarantee.active and first3Guarantee.spins < 3 then
      first3Guarantee.won = true
    end
    -- On any win: default to laugh, but if 3x3 all-same then skip laugh and show eyeshine immediately
    if allSame3x3 then
      if ui and ui.monster and ui.monster.eyesShine and (ui.monster.eyesShine.enabled ~= false) then
        eyesShineFX.active = true
        eyesShineFX.t = 0
        eyesShineFX.pulseT = 0
        eyesShineFX.sustainUntilBannerEnd = true
        eyesShineFX.seenBanner = false
      end
    else
      if monsterHeadAnim then
        monsterHeadAnim.mode = 'laugh'
        monsterHeadAnim.t = 0
      end
    end
  end
  -- After each spin, schedule a battle automatically (no free spin phase)
  slot.onSpinEnd = function(result)
    stopRollingSound()
    -- Notify Core manager about spin outcome (for stacking, rerolls, jackpots, etc.)
    do
      local ok, Cores = pcall(require, 'src.game.cores')
      if ok and Cores and Cores.onSpinResult then
        local ctx = {
          grid = slot.grid,
          waveId = battlefield and battlefield.wave and battlefield.wave.id or 0,
          isPaidSpin = (lastSpinWasPaid == true),
          isFirstPaidSpin = (lastSpinWasPaid == true and lastSpinWasFirstPaid == true),
          paidSpinIndex = lastPaidSpinIndex,
          spinKey = tostring(battlefield and battlefield.wave and battlefield.wave.id or 0) .. ':' .. tostring((spinsInWave or 0) + 1),
          paidCost = lastPaidSpinCost,
          spinCostIncreaseApplied = lastPaidSpinCostIncreaseApplied,
        }
        local coreResult = Cores.onSpinResult(result, ctx)
        applyCoreSpinResultRewards(coreResult)
      end
    end
    -- UI: trigger a short pulse on any core that flagged an activation this spin
    do
      local ok, Cores = pcall(require, 'src.game.cores')
      if ok and Cores and Cores.getActive then
        local list = Cores.getActive()
        if list and #list > 0 then
          local now = love.timer.getTime()
          for _, inst in ipairs(list) do
            -- Any core that flagged a one-shot trigger should get a visible pulse
            if inst and inst._uiTrigger then
              inst._uiPulseT0 = now
              inst._uiPulseDur = 0.6 -- seconds
            end
          end
        end
      end
    end
    -- Award 정수 on jackpot: treat 5 winning lines as jackpot
    do
      if result and result.won and result.winningLines then
        local winners = result.winningLines
        local maxLines = 0
        for _ in ipairs(winners) do maxLines = maxLines + 1 end
        if maxLines >= 5 then
          jungsu = (jungsu or 0) + 2
          ui.jungsuBalanceTarget = jungsu
          if questMod and questMod.onEssenceChange then questMod.onEssenceChange(jungsu) end
        end
      end
    end
    spinCount = spinCount + 1
    spinsInWave = spinsInWave + 1
    notePureSpinResult(result)
    -- Stone activation: transition to fadeout after spin completes
    do
      local sa = ui and ui._stoneActivated
      if sa and sa.active and (sa.phase == 'spinning' or sa.phase == 'active') then
        sa.phase = 'fadeout'
        sa.t = 0
      end
    end
    -- Track onboarding guarantee spin count
    if first3Guarantee.active then
      first3Guarantee.spins = first3Guarantee.spins + 1
      if first3Guarantee.spins >= 3 or first3Guarantee.won then
        first3Guarantee.active = false
      end
    end
    -- Refund on fail
    if result and result.checked and (not result.won) then
      local refund = (econ.spins and econ.spins.refundOnFail) or 0
      if refund and refund > 0 then
        coins = math.max(0, coins + refund)
        addCoinPopup(refund)
      end
    end
    -- Core: Entropy Spoon auto reroll on fail (10%)
    do
      if result and result._coreAutoReroll and (not battlefield.gameOver) and battlefield.mode ~= 'battle' then
        -- Grant a free credit and restore one spin so the auto reroll doesn't consume the wave quota
        freeSpinCredits = math.max(0, (freeSpinCredits or 0)) + 1
        spinsLeft = math.max(0, (spinsLeft or 0)) + 1
        -- Immediately start the reroll if allowed (pre-battle gating may block very late in countdown)
        tryStartSpin('core-reroll')
        return -- avoid running battle-start logic for the failed spin; reroll will handle flow
      end
    end
    -- Removed: old Stellar Blessing bonus-spawn path (now handled as per-unit conversion at spawn sites)
    -- Remaining spins are decremented on spin start; here we only check for battle start when exhausted
    if (not battlefield.gameOver) and battlefield.mode ~= 'battle' and spinsLeft <= 0 then
      -- If a win sequence is running, defer battle start until it completes
      local seqActive = slot and slot.result and slot.result.winSeq and slot.result.winSeq.active
      if seqActive then
        pendingBattle.deferStart = true
      else
        local L = computeLayout()
        if L and L.right then
          -- New wave starting: clear cached core offers
          if ui then ui._coreSelectOffersCache = nil end
          beginBattleWithInterest(L.right)
          phase = 'battle'
        else
          -- Fallback: start without layout (battlefield will compute on first draw)
          if ui then ui._coreSelectOffersCache = nil end
          beginBattleWithInterest({ x = 0, y = 0, w = ui.virtual.W, h = ui.virtual.H })
          phase = 'battle'
        end
      end
    end
  end
  -- Initialize displayed coins to current coins
  displayCoins = coins
  -- Track previous BaseHP to trigger heart shake on decrement
  if battlefield and battlefield.baseHP then
    battlefield._prevBaseHP = battlefield.baseHP
  end
  webBootLog('love.load done')
end

-- Alpha hit test for spin button: only clickable on non-transparent pixels of spinbutton.png
-- Pixel-perfect hit test for spinstick (frame 1) using alpha channel
local function hitTestSpinStick(vx, vy)
  if Tutorial and ((Tutorial.isPending and Tutorial.isPending())
        or (Tutorial.isActive and Tutorial.isActive())) then
    return false
  end
  -- Suppress both clicking and hover feedback during the entrance animation.
  if slotBgAnim and slotBgAnim.state ~= 'done' then return false end
  -- Block hover/hit if imprint modal is active or paused
  if battlefield and battlefield.imprintModal and battlefield.imprintModal.active then return false end
  if ui and ui.pauseOverlayState and ui.pauseOverlayState.active then return false end

  local stick = loadedAssets and loadedAssets.ui and loadedAssets.ui.spinstick
  if not stick or not stick.image or not stick.imageData or not stick.quads or not stick.quads[1] or not lastLayout or not lastLayout.slotPanel then
    return false
  end
  -- If animation is playing, disable hover hit-test entirely
  if spinStickAnim and spinStickAnim.playing then
    return false
  end
  local sp = lastLayout.slotPanel
  local cfg = (ui and ui.spinstick) or {}
  local baseX = sp.x + sp.w + (cfg.offsetX or 4)
  local baseY = sp.y + (cfg.offsetY or 0)
  local jx = (slotBgJitter and slotBgJitter.x) or 0
  local jy = (slotBgJitter and slotBgJitter.y) or 0
  local drawX = math.floor(baseX + (spinShake.x or 0) + jx + 0.5)
  local drawY = math.floor(baseY + (slotBgAnim and slotBgAnim.y or 0) + (spinShake.y or 0) +
    ((ui and ui.slot and ui.slot.stickyOffsetY) or 0) + getJackpotShakeY() + jy + 0.5)
  local frameW, frameH = stick.frameW, stick.frameH
  -- Expanded hit area around sprite
  local exAll = tonumber(cfg.hitExpandPx or 0) or 0
  local exX = tonumber(cfg.hitExpandX or exAll) or 0
  local exY = tonumber(cfg.hitExpandY or exAll) or 0
  local offX = tonumber(cfg.hitOffsetX or 0) or 0
  local offY = tonumber(cfg.hitOffsetY or 0) or 0
  local hx0 = drawX + offX
  local hy0 = drawY + offY
  -- If within expanded rect, consider it a hit (even if not on opaque pixels)
  if vx >= (hx0 - exX) and vx <= (hx0 + frameW + exX) and vy >= (hy0 - exY) and vy <= (hy0 + frameH + exY) then
    return true
  end
  -- Local coords inside the drawn frame
  local lx = vx - drawX
  local ly = vy - drawY
  if lx < 0 or ly < 0 or lx >= frameW or ly >= frameH then return false end
  -- Determine current frame being displayed for accurate alpha test
  local totalFrames = stick.frames or #stick.quads or 1
  local curFrame = 1
  if spinStickAnim and spinStickAnim.playing and totalFrames > 1 then
    -- While playing we already early-returned false; keep logic for completeness if reused elsewhere
    curFrame = math.max(1, math.min(totalFrames, spinStickAnim.frame or 1))
  end
  local q = stick.quads[curFrame] or stick.quads[1]
  local qx, qy = 0, 0
  if q and q.getViewport then
    local vx0, vy0 = q:getViewport()
    qx, qy = vx0 or 0, vy0 or 0
  end
  -- Alpha test inside the atlas at the quad's position
  local px = qx + lx
  local py = qy + ly
  local iw, ih = stick.iw, stick.ih
  if px < 0 or py < 0 or px >= iw or py >= ih then return false end
  local _, _, _, a = stick.imageData:getPixel(px, py)
  return a and a > 0.05
end

-- Pixel-perfect hit test for nudge button sprites (frame 1), accounting for machine squash + motion.
local function hitTestNudgeButton(vx, vy, idx)
  if not lastLayout or not lastLayout.nudgeBtns then return false end
  do
    local ok = canUseNudgeNow()
    if ok ~= true then return false end
  end
  local btn = lastLayout.nudgeBtns[idx]
  if not btn then return false end
  local nd = loadedAssets and loadedAssets.ui and loadedAssets.ui.nudgeButtonData
  local iscale = math.max(1, math.floor(((ui and ui.scale) or 1) + 0.5))

  -- Use the exact same offsets used in the last draw call for perfect sync.
  local extraX = (ui and ui.slot and ui.slot.lastNudgeExtraX) or 0
  local extraY = (ui and ui.slot and ui.slot.lastNudgeExtraY) or 0

  -- Invert machine squash (scale around anchor). Translation is handled by extraX/extraY.
  do
    local gfx = (ui and ui.slot and ui.slot.gridFX) or nil
    if gfx and gfx.active == true then
      local ax = gfx.ax or 0
      local ay = gfx.ay or 0
      local sx = gfx.sx or 1.0
      local sy = gfx.sy or 1.0
      if sx ~= 0 and sy ~= 0 then
        vx = ax + (vx - ax) / sx
        vy = ay + (vy - ay) / sy
      end
    end
  end

  -- Calculate the top-left position of the button as it was drawn (un-squashed space)
  -- render.lua: dx = math.floor((btn.x + extraX) + 0.5)
  local drawX = math.floor((btn.x + extraX) + 0.5)
  local drawY = math.floor((btn.y + extraY) + 0.5)

  -- Convert mouse position to sprite-local coordinates
  -- The sprite is drawn with scale 'iscale' at (drawX, drawY)
  local lx = math.floor((vx - drawX) / iscale)
  local ly = math.floor((vy - drawY) / iscale)

  -- Check bounds (39x28 is the sprite size)
  if lx < 0 or ly < 0 or lx >= 39 or ly >= 28 then return false end

  -- If we have ImageData, require alpha>0 on the sprite pixel
  if nd then
    -- Check which frame is currently visible (pressed or unpressed)
    local anim = nudgeBtnAnims and nudgeBtnAnims[idx]
    local isPressed = anim and anim.active
    local frameOffset = isPressed and 39 or 0

    local _, _, _, a = nd:getPixel(lx + frameOffset, ly)
    return (a or 0) > 0.05
  end

  -- Fallback: rect only
  return true
end

-- Helper to update nudge button render state (extracted to reduce upvalues in love.update)
function updateNudgeButtonRenderState()
  if not ui then return end
  local enabled = (canUseNudgeNow() == true)
  ui._nudgeEnabled = enabled
  local nbc = ui.nudgeButtons
  ui._nudgeDisabledDimMul = tonumber((nbc and nbc.disabledDimMul) or 0.72) or 0.72
  local pulseAlpha = 0
  local pulseCol = { 1, 1, 1 }
  local hoverIdx = 0
  if enabled then
    local cfg = (nbc and nbc.enabledPulse) or {}
    if cfg.enabled ~= false then
      local t = love.timer.getTime()
      local f = tonumber(cfg.freqHz or 1.15) or 1.15
      local a0 = tonumber(cfg.alphaMin or 0.06) or 0.06
      local a1 = tonumber(cfg.alphaMax or 0.20) or 0.20
      local u = 0.5 + 0.5 * math.sin((2 * math.pi) * (f * t))
      pulseAlpha = a0 + (a1 - a0) * u
      pulseCol = cfg.color or pulseCol
    end
    -- Hover check for enabled buttons
    if lastLayout and lastLayout.nudgeBtns then
      local mx, my = love.mouse.getPosition()
      local vx = (mx - screenOffsetX) / (screenScaleX or screenScale)
      local vy = (my - screenOffsetY) / (screenScaleY or screenScale)
      for i = 1, #lastLayout.nudgeBtns do
        if hitTestNudgeButton(vx, vy, i) then
          hoverIdx = i
          break
        end
      end
    end
  end
  ui._nudgePulseAlpha = pulseAlpha
  ui._nudgePulseCol = pulseCol
  ui._nudgeHoverIdx = hoverIdx
end

-- In-place game session restart without closing the application
-- opts:
--   targetPhase: 'spin' | 'menu' | 'upgrade' (default: 'spin')
--   skipIntro: boolean (default: false) - skips resetIntroAnimations
function restartGameSession(opts)
  local targetPhase = 'spin'
  local skipIntro = false
  if type(opts) == 'table' then
    if type(opts.targetPhase) == 'string' then targetPhase = opts.targetPhase end
    skipIntro = (opts.skipIntro == true)
  elseif type(opts) == 'string' then
    targetPhase = opts
  end

  stopSlotMachineSounds()

  -- Reinitialize economy/spin session variables similar to love.load() block
  econ = constants.economy or {}
  coins = getStartingGold()

  -- Avoid any visible "absorb glow turning off" during restart/new game.
  resetAbsorbGlowAnim()
  -- Full reset: clear 정수(Shop currency) and purchased item panels/state
  jungsu = 0
  if ui then
    displayJungsu = jungsu
    jungsuAnim.accum = 0
    ui.jungsuBalance = displayJungsu
    ui.jungsuBalanceTarget = jungsu
    ui._coreSelectRerollCost = nil
    -- Clear previous-run result overlays so they cannot persist into restart/new game.
    ui._victorySprite = nil
    ui._defeatSprite = nil
    -- Nudge: restart should reset per-wave usage tracking (ui persists across restarts)
    ui._nudgeUsedWaveId = nil
    ui._nudgeUsedSpinWaveId = nil
    ui._nudgeUsedSpinIndex = nil
    ui._nudgeBonusWaveId = nil
    ui._nudgeBonusCount = 0
    ui._nudgeEnabled = false
    ui._nudgeHoverIdx = 0
    ui._nudgePulseAlpha = 0
    ui._itemPurchased = nil
    ui._itemPurchasedKeys = nil
    ui._itemShopPurchased = nil
    ui._itemOffers = nil
    ui._deleteMode = false
    ui._itemPanelDrop = nil
    ui._itemPanelHover = nil
    ui._itemPanelCooldown = nil
    ui._itemPanelClickPop = nil
    ui._itemPanelRipple = nil
    ui._itemPanelShapeRipple = nil
    ui._itemPanelShake = nil
    -- Ensure restart shows battlefield view, not shop
    ui._shopMode = false
    ui._stoneMode = false
    -- Stone activation/grey-out/palette swap must never persist across restarts.
    ui._stoneActivated = nil
    ui._stoneT = nil
    ui._stoneQuests = nil
    ui._stoneQuestHoverProgs = nil
    ui._ownedStones = nil
    ui._stoneQuestCardHitAreas = nil
    ui.shopNotification = false
    ui._shopRefreshAnim = nil
    ui._coreSelect = nil
    ui._coreSelectOffersCache = nil
    ui._coreMsg = nil
    -- Reset unit spawn banner (grade spawn message) so it doesn't persist across restarts
    ui.unitSpawnBannerState = nil
    -- Reset sudden-death alert banner so it doesn't persist across restarts/new sessions.
    ui._suddenDeathAlertBanner = nil
    ui.suddenDeathAlertState = nil
    ui._coreScrollHoverHard = false
    ui.gameOverButtons = nil
    if ui.shopOverlayState and ui.shopOverlay and ui.shopOverlay.hiddenY then
      ui.shopOverlayState.y = ui.shopOverlay.hiddenY
      ui.shopOverlayState.v = 0
    end
  end
  if questMod and questMod.resetAllProgress then
    questMod.resetAllProgress()
  end
  -- Reset session playtime
  sessionPlayTimeSec = 0
  resetPureWinPity()
  spinsInWave = 0
  spinsLeft = 6
  paidBought = 0
  paidSpinsInWave = 0
  spinCost = (econ and econ.spins and econ.spins.paidStartCost) or 100
  spinCostStep = (econ and econ.spins and econ.spins.paidCostStep) or 50
  lastSpinWasPaid = false
  lastSpinWasFirstPaid = false
  lastPaidSpinCost = 0
  lastPaidSpinCoinsBefore = 0
  lastPaidSpinIndex = 0
  lastPaidSpinCostIncreaseApplied = 0
  freeSpinCredits = 0
  nudgeSpinDiscountPending = false
  spinCount = 0
  coreSelectionsMade = 0
  coreFreeRerollsRemaining = math.max(0, math.floor(tonumber(getCoreFreeRerollBonus()) or 0))
  coinPopups = {}
  if ui then ui._coinPopupsActive = false end
  first3Guarantee = { active = true, spins = 0, won = false }
  phase = targetPhase
  -- Restart the intro visuals for a clean in-game entry
  if (not skipIntro) and phase == 'spin' then
    resetIntroAnimations()
  end
  -- Reset wave timer visuals/state if present
  if waveTimer then
    waveTimer.t = 0
    waveTimer.state = 'countdown'
    waveTimer.fadeT = 0
    waveTimer.appearT = 0
  end
  -- Close pause overlay
  if ui and ui.pauseOverlayState then
    -- IMPORTANT: settingsMode must be reset too.
    -- render.hitTestBattlefieldSectionIcons blocks interaction when
    -- (pauseOverlayState.settingsMode or pauseOverlayState.active) is true.
    ui.pauseOverlayState.active = false
    ui.pauseOverlayState.settingsMode = false
    ui.pauseOverlayState._settingsPending = false
    ui.pauseOverlayState._settingsT = 0
    ui.pauseOverlayState.settingsPaperT = 0

    ui.pauseOverlayState.playHovered = false
    ui.pauseOverlayState.replayHovered = false
    ui.pauseOverlayState.wikiHovered = false
    ui.pauseOverlayState.optionHovered = false
    ui.pauseOverlayState.toMainHovered = false
    ui.pauseOverlayState.buttonRopeDrop = {}

    ui.pauseOverlayState.v = 0
    ui.pauseOverlayState.y = (ui.pauseOverlay and ui.pauseOverlay.hiddenY) or -((ui.virtual and ui.virtual.H) or 128)
  end
  stopHolyRaySound()
  -- Clear pre-spin sequence
  if ui and ui._preSpinSeq then ui._preSpinSeq = nil end
  -- Reset cores inventory/state if available
  do
    local ok, Cores = pcall(require, 'src.game.cores')
    if ok and Cores and Cores.reset then Cores.reset() end
  end
  -- Fully recreate slot & battlefield (root-cause fix for missing unit spawns post-restart)
  local prevDifficulty = (battlefield and battlefield.difficulty) or 1
  local prevStage = (battlefield and (battlefield.stage or battlefield.currentStage)) or CurrentStage or 1
  slot = slotGame.new(ui)
  slot:initGrid()
  slot.onNudgeComplete = handleNudgeComplete
  slot.reelStopSfx = loadedAssets and loadedAssets.audio and loadedAssets.audio.reelStop
  battlefield = battlefieldMod.new(ui)
  battlefield.difficulty = prevDifficulty
  battlefield.stage = prevStage
  battlefield.currentStage = prevStage
  ui.battlefield = battlefield
  if _G.Render2 and _G.Render2.resetDpsWindow then
    _G.Render2.resetDpsWindow(ui, battlefield)
  end
  battlefield.assets = loadedAssets
  battlefield.waveTimer = waveTimer
  battlefield.gameClear = false
  battlefield.clearWaveTarget = nil
  battlefield.clearRewardGranted = false
  battlefield.originiteEarnedThisRun = 0
  battlefield._earlyBaseShieldUsed = false
  battlefield._comebackGuaranteedSpinUsed = false
  battlefield._comebackGuaranteedSpinPending = false
  -- Economy hooks
  battlefield.onCoinEvent = function(info)
    local amt = (info and info.amount) or 0
    if amt ~= 0 then coins = math.max(0, coins + amt) end
    addCoinPopup(amt)
  end
  battlefield.onSymbolsChange = function(maxSameCount, uniqueCount, absorbedCount, maxImprintCount, maxRankCount,
                                         maxAbsorbedUniqueSymbols, hasMelee, hasRanged)
    if questMod and questMod.onUnitsChange then
      questMod.onUnitsChange(maxSameCount)
    end
    if questMod and questMod.onUniqueUnitsChange then
      questMod.onUniqueUnitsChange(uniqueCount)
    end
    if questMod and questMod.onRosterAbsorbChange then
      questMod.onRosterAbsorbChange(absorbedCount)
    end
    if questMod and questMod.onMaxImprintsChange then
      questMod.onMaxImprintsChange(maxImprintCount)
    end
    if questMod and questMod.onMaxRankChange then
      questMod.onMaxRankChange(maxRankCount)
    end
    if questMod and questMod.onMaxAbsorbUniqueSymbolsChange then
      questMod.onMaxAbsorbUniqueSymbolsChange(maxAbsorbedUniqueSymbols)
    end
    if questMod and questMod.onMaxAbsorbedUniqueSymbolsChange then
      questMod.onMaxAbsorbedUniqueSymbolsChange(maxAbsorbedUniqueSymbols)
    end
    if questMod and questMod.onRosterCompositionChange then
      questMod.onRosterCompositionChange(hasMelee, hasRanged)
    end
  end
  -- Award 정수 on each successful absorb
  battlefield.onAbsorb = function(info)
    if Tutorial and Tutorial.onAbsorbCompleted then Tutorial.onAbsorbCompleted(ui, info) end
    do
      local ok, Cores = pcall(require, 'src.game.cores')
      if ok and Cores and Cores.onAbsorb then
        local coreResult = Cores.onAbsorb({
          waveId = battlefield and battlefield.wave and battlefield.wave.id or 0,
          info = info,
        })
        applyCoreSpinResultRewards(coreResult)
      end
    end
    local extra = 0
    local extraGold = 0
    if info and info.victim and info.victim.noAbsorbEssence == true then
      -- Core bonus units can opt out of absorb essence rewards.
    elseif info and info.victim and info.victim.randomOptions then
      for _, opt in ipairs(info.victim.randomOptions) do
        if opt and opt.id == "13" then
          local valStr = tostring(opt.variant and opt.variant.value or "0")
          local num = tonumber(valStr:match('[-+]?%d+')) or 0
          extra = extra + num
        elseif opt and opt.id == "18" then
          local valStr = tostring(opt.variant and opt.variant.value or "0")
          local num = tonumber(valStr:match('[-+]?%d+')) or 0
          extraGold = extraGold + num
        end
      end
    end
    local gain = extra
    if gain > 0 then
      jungsu = (jungsu or 0) + gain
      ui.jungsuBalanceTarget = jungsu
      if questMod and questMod.onEssenceChange then questMod.onEssenceChange(jungsu) end
      addJungsuPopup(gain)
    end
    if questMod and questMod.onAbsorb then questMod.onAbsorb() end

    if extraGold > 0 then
      coins = (coins or 0) + extraGold
      ui.coinsBalanceTarget = coins
      addCoinPopup(extraGold)
    end
  end
  battlefield.onWaveEnd = function(summary)
    local wid = tonumber((summary and summary.waveId) or (battlefield and battlefield.wave and battlefield.wave.id) or 0) or
        0
    local waveCfg = (econ and econ.wave) or {}
    local base = waveCfg.baseClear or 0
    local fastMax = waveCfg.fastClearBonusMax or 0
    local fastTime = waveCfg.fastClearTime or 20.0
    local survivalMax = waveCfg.survivalBonusMax or 0
    local condolence = waveCfg.condolenceOnFail or 0
    local victory = summary and summary.victory

    local dur = (summary and summary.duration) or 0
    local deaths = (summary and summary.allyDeaths) or 0

    if questMod and questMod.onWaveEnd then
      questMod.onWaveEnd(summary)
    end

    awardOriginiteForGate(summary)

    -- Award 정수 at wave end (base + special bonuses) - restart path.
    do
      ui._lastWaveEndJungsuWaveId = ui._lastWaveEndJungsuWaveId or -1
      if wid ~= (ui._lastWaveEndJungsuWaveId or -1) then
        local gain = 1
        if victory then
          if (wid % 10) == 0 then
            gain = gain + 5
          elseif (wid % 10) == 5 then
            gain = gain + 3
          end
        end
        if gain > 0 then
          jungsu = (jungsu or 0) + gain
          ui.jungsuBalanceTarget = jungsu
          if questMod and questMod.onEssenceChange then questMod.onEssenceChange(jungsu) end
          addJungsuPopup(gain)
        end
        ui._lastWaveEndJungsuWaveId = wid
      end
    end

    local reward = 0
    if victory then
      reward = reward + base
      if fastMax > 0 and fastTime > 0 then
        local t = math.max(0, math.min(fastTime, dur))
        local frac = 1 - (t / fastTime)
        reward = reward + math.floor(fastMax * frac + 0.5)
      end
      if survivalMax > 0 then
        local dfrac = 1 - math.max(0, math.min(1, deaths / 3))
        reward = reward + math.floor(survivalMax * dfrac + 0.5)
      end
    else
      reward = reward + condolence
      if battlefield and not battlefield.gameOver then
        reward = reward + math.max(0, tonumber(getComebackGoldBonus()) or 0)
      end
    end
    if reward ~= 0 then coins = math.max(0, coins + reward) end
    if reward ~= 0 then addCoinPopup(reward) end
    -- Core: Triggerchest non-stacking free spin on wave end (restart path)
    do
      local ok2, Cores2 = pcall(require, 'src.game.cores')
      if ok2 and Cores2 and type(Cores2.getActive) == 'function' then
        local list = Cores2.getActive()
        local hasTrigger = false
        for _, inst in ipairs(list or {}) do
          if inst and (inst.key == 'Triggerchest') then
            hasTrigger = true
            break
          end
        end
        if hasTrigger then
          freeSpinCredits = 1
        end
      end
    end
    do
      local baseExtra = 400
      coins = math.max(0, coins + baseExtra)
      addCoinPopup(baseExtra)
    end
    if Tutorial and Tutorial.onWaveEnded then
      Tutorial.onWaveEnded(ui, summary, reward + 400)
    end
    resetWaveEconomy()
    phase = 'spin'
    prepIdleT = 0
    uiLocked = false
    if waveTimer then
      waveTimer.t = 0
      waveTimer.state = 'countdown'
      waveTimer.fadeT = 0
      waveTimer.appearT = 0
    end
    markRunClearedIfFinalWave(summary)
  end
  -- Tooltip battlefield reference refresh (if tooltip already exists)
  if tooltip then tooltip.battlefield = battlefield end
  -- Start clean battlefield state
  battlefield.rosterSymbols = {}
  battlefield.rosterUnits = {}
  battlefield.waves = {}
  battlefield.waveId = 1
  battlefield.mode = 'spin'
  battlefield.gameOver = false
  battlefield.gameClear = false
  battlefield.clearWaveTarget = nil
  battlefield.clearRewardGranted = false
  slot.onPostEvaluate = applyCorePostEvaluate
  -- Reassign slot win and spin-end handlers
  slot.onWin = function(result)
    if not (result and result.won and result.winningLines) then return end
    if slot._spinInitiatedNearBattleStart then
      if questMod and questMod.onClutchWin then
        questMod.onClutchWin()
      end
    end
    local winners = result.newWinningLines or result.winningLines
    if not winners or #winners == 0 then return end
    local lines = {
      { { 1, 1 }, { 1, 2 }, { 1, 3 } },
      { { 2, 1 }, { 2, 2 }, { 2, 3 } },
      { { 3, 1 }, { 3, 2 }, { 3, 3 } },
      { { 1, 1 }, { 2, 2 }, { 3, 3 } },
      { { 1, 3 }, { 2, 2 }, { 3, 1 } },
      { { 1, 1 }, { 2, 1 }, { 3, 1 } },
      { { 1, 2 }, { 2, 2 }, { 3, 2 } },
      { { 1, 3 }, { 2, 3 }, { 3, 3 } },
    }
    local grid = slot.grid or result.grid
    local steps = {}
    if grid then
      for _, id in ipairs(winners) do
        local L = lines[id]
        if L then
          local a = grid[L[1][1]][L[1][2]]
          local b = grid[L[2][1]][L[2][2]]
          local c = grid[L[3][1]][L[3][2]]
          local sym = resolveJokerLineSymbol(a, b, c)
          if sym then
            table.insert(steps, { lineId = id, sym = sym })
          end
        end
      end
    end
    if #steps == 0 then return end
    local allSame3x3 = false
    do
      if grid then
        local v = grid[1] and grid[1][1]
        if v then
          allSame3x3 = true
          for i = 1, 3 do
            for j = 1, 3 do
              if grid[i] == nil or grid[i][j] ~= v then
                allSame3x3 = false
                break
              end
            end
            if not allSame3x3 then break end
          end
        end
      end
    end
    result.winSeq = { active = true, i = 0, t = 0, dur = 0.55, steps = steps, spawnedForStep = false }
    result.visibleWinningLines = nil
    result.highlightActive = false
    result.ht = 0
    if first3Guarantee.active and first3Guarantee.spins < 3 then first3Guarantee.won = true end
    if allSame3x3 then
      if ui and ui.monster and ui.monster.eyesShine and (ui.monster.eyesShine.enabled ~= false) then
        eyesShineFX.active = true
        eyesShineFX.t = 0
        eyesShineFX.pulseT = 0
        eyesShineFX.sustainUntilBannerEnd = true
        eyesShineFX.seenBanner = false
      end
    else
      if monsterHeadAnim then
        monsterHeadAnim.mode = 'laugh'
        monsterHeadAnim.t = 0
      end
    end
  end
  slot.onSpinEnd = function(result)
    do
      local ok, Cores = pcall(require, 'src.game.cores')
      if ok and Cores and Cores.onSpinResult then
        local ctx = {
          grid = slot.grid,
          waveId = battlefield and battlefield.wave and battlefield.wave.id or 0,
          isPaidSpin = (lastSpinWasPaid == true),
          isFirstPaidSpin = (lastSpinWasPaid == true and lastSpinWasFirstPaid == true),
          paidSpinIndex = lastPaidSpinIndex,
          spinKey = tostring(battlefield and battlefield.wave and battlefield.wave.id or 0) .. ':' .. tostring((spinsInWave or 0) + 1),
          paidCost = lastPaidSpinCost,
          spinCostIncreaseApplied = lastPaidSpinCostIncreaseApplied,
        }
        local coreResult = Cores.onSpinResult(result, ctx)
        applyCoreSpinResultRewards(coreResult)
      end
    end
    do
      local ok, Cores = pcall(require, 'src.game.cores')
      if ok and Cores and Cores.getActive then
        local list = Cores.getActive()
        if list and #list > 0 then
          local now = love.timer.getTime()
          for _, inst in ipairs(list) do
            if inst and inst._uiTrigger then
              inst._uiPulseT0 = now
              inst._uiPulseDur = 0.6
            end
          end
        end
      end
    end
    spinCount = spinCount + 1
    spinsInWave = spinsInWave + 1
    notePureSpinResult(result)
    -- Stone activation: transition to fadeout after spin completes
    do
      local sa = ui and ui._stoneActivated
      if sa and sa.active and (sa.phase == 'spinning' or sa.phase == 'active') then
        sa.phase = 'fadeout'
        sa.t = 0
      end
    end
    if first3Guarantee.active then
      first3Guarantee.spins = first3Guarantee.spins + 1
      if first3Guarantee.spins >= 3 or first3Guarantee.won then first3Guarantee.active = false end
    end
    if result and result.checked and (not result.won) then
      local refund = (econ.spins and econ.spins.refundOnFail) or 0
      if refund and refund > 0 then
        coins = math.max(0, coins + refund)
        addCoinPopup(refund)
      end
    end
    do
      if result and result._coreAutoReroll and (not battlefield.gameOver) and battlefield.mode ~= 'battle' then
        freeSpinCredits = math.max(0, (freeSpinCredits or 0)) + 1
        spinsLeft = math.max(0, (spinsLeft or 0)) + 1
        tryStartSpin('core-reroll')
        return
      end
    end
    if (not battlefield.gameOver) and battlefield.mode ~= 'battle' and spinsLeft <= 0 then
      local seqActive = slot and slot.result and slot.result.winSeq and slot.result.winSeq.active
      if seqActive then
        pendingBattle.deferStart = true
      else
        local L = computeLayout()
        if L and L.right then
          if ui then ui._coreSelectOffersCache = nil end
          beginBattleWithInterest(L.right)
          phase = 'battle'
        else
          if ui then ui._coreSelectOffersCache = nil end
          beginBattleWithInterest({ x = 0, y = 0, w = ui.virtual.W, h = ui.virtual.H })
          phase = 'battle'
        end
      end
    end
  end
  -- Intro sequence visuals reset once at load
  resetIntroAnimations()
  -- Reset hover states for overlay dark buttons
  if ui and ui.pauseOverlayState then
    ui.pauseOverlayState.playHovered = false
    ui.pauseOverlayState.replayHovered = false
    ui.pauseOverlayState.wikiHovered = false
    ui.pauseOverlayState.optionHovered = false
    ui.pauseOverlayState.toMainHovered = false
    ui.pauseOverlayState.buttonRopeDrop = {}
  end
  displayCoins = coins
  if battlefield and battlefield.baseHP then battlefield._prevBaseHP = battlefield.baseHP end
end

-- Compute draw params for the slot book icon (positioned at slot panel bottom-center)
local function getBookIconDrawParams()
  local cfg = ui and ui.slotBookIcon
  local uiAssets = loadedAssets and loadedAssets.ui
  local book = uiAssets and uiAssets.slotBook
  local shadow = uiAssets and uiAssets.slotBookShadow
  if not (cfg and (cfg.enabled ~= false) and book and shadow and lastLayout and lastLayout.slotPanel) then
    return nil
  end
  local sp = lastLayout.slotPanel
  local anchorX = sp.x + sp.w
  local anchorY = sp.y
  local scale = cfg.scale or 1.0
  -- Sticky offsets: move together with slot background motion
  local jx = (slotBgJitter and slotBgJitter.x) or 0
  local jy = (slotBgJitter and slotBgJitter.y) or 0
  local offX = math.floor(((spinShake.x or 0) + jx) + 0.0)
  local offY = math.floor(((slotBgAnim and slotBgAnim.y or 0) + (spinShake.y or 0) + ((ui and ui.slot and ui.slot.stickyOffsetY) or 0) + getJackpotShakeY() + jy) +
    0.5)
  local bw, bh = book:getWidth(), book:getHeight()
  local dx = math.floor(anchorX - (bw * scale) * 0.5 + (cfg.offsetX or 0) + offX + 0.5)
  local dy = math.floor(anchorY - (bh * scale) + (cfg.offsetY or 0) + offY + 0.5)
  return {
    dx = dx,
    dy = dy,
    scale = scale,
    bw = bw,
    bh = bh,
    book = book,
    shadow = shadow,
    bookData = uiAssets and uiAssets.slotBookData
  }
end

-- Pixel-perfect alpha hit test for the book icon (uses ImageData when available)
local function hitTestBookIconAlpha(vx, vy)
  -- Block hover/hit if imprint modal is active or paused
  if battlefield and battlefield.gameOver then return false end
  if battlefield and battlefield.imprintModal and battlefield.imprintModal.active then return false end
  if ui and ui.pauseOverlayState and ui.pauseOverlayState.active then return false end

  local info = getBookIconDrawParams()
  if not info then return false end
  local dx, dy, scale, bw, bh = info.dx, info.dy, info.scale, info.bw, info.bh
  local lx = (vx - dx) / math.max(0.0001, scale)
  local ly = (vy - dy) / math.max(0.0001, scale)
  if lx < 0 or ly < 0 or lx >= bw or ly >= bh then return false end
  if info.bookData and info.bookData.getPixel then
    local px = math.floor(lx)
    local py = math.floor(ly)
    local _, _, _, a = info.bookData:getPixel(px, py)
    return a and a > 0.05
  else
    -- Fallback: simple rectangle hit-test
    return true
  end
end

local SLOT_LEFT_BG_ALPHA_BOUNDS = { x = 27, y = 68, w = 31, h = 22 }

local function getSpinLeftBackgroundRect()
  if not backgroundSlotLeftImage then return nil end
  local jx = (slotBgJitter and slotBgJitter.x) or 0
  local jy = (slotBgJitter and slotBgJitter.y) or 0
  local offX = math.floor(((spinShake and spinShake.x or 0) + jx) + 0.0)
  local offY = math.floor(((slotBgAnim and slotBgAnim.y or 0) + (spinShake and spinShake.y or 0)
    + ((ui and ui.slot and ui.slot.stickyOffsetY) or 0) + getJackpotShakeY() + jy) + 0.5)
  local b = SLOT_LEFT_BG_ALPHA_BOUNDS
  return { x = offX + b.x, y = offY + b.y, w = b.w, h = b.h }
end

local function hitTestSpinLeftBackground(vx, vy)
  if battlefield and battlefield.imprintModal and battlefield.imprintModal.active then return false end
  if ui and ui.pauseOverlayState and ui.pauseOverlayState.active then return false end
  local r = getSpinLeftBackgroundRect()
  return r and vx >= r.x and vx <= r.x + r.w and vy >= r.y and vy <= r.y + r.h
end

local function drawSpinLeftBackgroundTooltip()
  local st = ui and ui.spinLeftTooltipState
  local fade = st and tonumber(st.fade or 0) or 0
  if fade <= 0.001 or not (ui and ui.tooltip and ui.virtual) then return end
  local r = st.rect or getSpinLeftBackgroundRect()
  if not r then return end
  local langMod = require('src.data.language')
  local text = langMod.getText('slot_remaining_spins_tooltip', _G.currentGameLang or 'ko')
  local font = (ui.tooltip and ui.tooltip.font) or ui.font
  if not (font and text) then return end
  love.graphics.setFont(font)
  local pad, gap = 4, 4
  local boxW = math.floor(font:getWidth(text) + pad * 2 + 0.5)
  local boxH = math.floor(font:getHeight() + pad * 2 + 0.5)
  local x = math.floor(r.x + r.w * 0.5 - boxW * 0.5 + 0.5)
  local y = math.floor(r.y - boxH - gap + 0.5)
  if y < 0 then y = math.floor(r.y + r.h + gap + 0.5) end
  x = math.max(0, math.min(x, ui.virtual.W - boxW))
  y = math.max(0, math.min(y, ui.virtual.H - boxH))
  if ui.tooltip.drawPixelRoundedRect then
    ui.tooltip:drawPixelRoundedRect(x, y, boxW, boxH, { 0, 0, 0, 0.95 * fade }, nil)
  else
    love.graphics.setColor(0, 0, 0, 0.95 * fade)
    love.graphics.rectangle('fill', x, y, boxW, boxH)
  end
  local keyword = langMod.getText('keyword_core', _G.currentGameLang or 'ko')
  local keyStart, keyEnd = tostring(text):find(keyword, 1, true)
  local drawX = x + pad
  local drawY = y + pad - 1
  local normalCol = { 1, 1, 1, fade }
  local coreCol = { 0.95, 0.74, 0.32, fade }
  if keyStart and keyEnd then
    local before = text:sub(1, keyStart - 1)
    local keyText = text:sub(keyStart, keyEnd)
    local after = text:sub(keyEnd + 1)
    if before ~= '' then
      love.graphics.setColor(normalCol)
      love.graphics.print(before, drawX, drawY)
      drawX = drawX + font:getWidth(before)
    end
    love.graphics.setColor(coreCol)
    love.graphics.print(keyText, drawX, drawY)
    drawX = drawX + font:getWidth(keyText)
    if after ~= '' then
      love.graphics.setColor(normalCol)
      love.graphics.print(after, drawX, drawY)
    end
  else
    love.graphics.setColor(normalCol)
    love.graphics.print(text, drawX, drawY)
  end
  love.graphics.setColor(1, 1, 1, 1)
end

local function getCoreScrollCountdownRect()
  local anim = scrollIntroAnim
  local animData = loadedAssets and loadedAssets.ui and loadedAssets.ui.scrollIntroAnim
  if not (anim and animData and (anim.slideState == 'slide' or anim.slideState == 'done')) then return nil end
  local fw = animData.frameW
  local fh = animData.frameH
  if not (fw and fh and fw > 0 and fh > 0) then return nil end
  local cfg = ui and ui.scrollIntroAnim
  local scale = (cfg and cfg.scale) or 1
  local vw = (ui and ui.virtual and ui.virtual.W) or 640
  local vh = (ui and ui.virtual and ui.virtual.H) or 360
  local defaultX = math.floor((vw - fw * scale) * 0.5 + 0.5)
  local defaultY = math.floor((vh - fh * scale) * 0.5 + 0.5)
  local dx = (cfg and cfg.x ~= nil) and cfg.x or defaultX
  local dy = ((cfg and cfg.y ~= nil) and cfg.y or defaultY) + (anim.slideY or 0)
  return {
    x = math.floor(dx + 0.5),
    y = math.floor(dy + 0.5),
    w = math.floor(fw * scale + 0.5),
    h = math.floor(fh * scale + 0.5),
  }
end

local function hitTestCoreScrollCountdown(vx, vy)
  if battlefield and battlefield.imprintModal and battlefield.imprintModal.active then return false end
  if ui and ui.pauseOverlayState and ui.pauseOverlayState.active then return false end
  if battlefield and battlefield.classSelect then return false end
  local r = getCoreScrollCountdownRect()
  return r and vx >= r.x and vx <= r.x + r.w and vy >= r.y and vy <= r.y + r.h
end

local function drawCoreScrollCountdownTooltip()
  local st = ui and ui.coreScrollTooltipState
  local fade = st and tonumber(st.fade or 0) or 0
  if fade <= 0.001 or not (ui and ui.tooltip and ui.virtual) then return end
  local r = st.rect or getCoreScrollCountdownRect()
  if not r then return end
  local langMod = require('src.data.language')
  local text = langMod.getText('core_scroll_remaining_spins_tooltip', _G.currentGameLang or 'ko')
  local font = (ui.tooltip and ui.tooltip.font) or ui.font
  if not (font and text) then return end
  love.graphics.setFont(font)
  local pad, gap = 4, 4
  local boxW = math.floor(font:getWidth(text) + pad * 2 + 0.5)
  local boxH = math.floor(font:getHeight() + pad * 2 + 0.5)
  local x = math.floor(r.x + r.w * 0.5 - boxW * 0.5 + 0.5)
  local y = math.floor(r.y + r.h + gap + 0.5)
  if y + boxH > ui.virtual.H then y = math.floor(r.y - boxH - gap + 0.5) end
  x = math.max(0, math.min(x, ui.virtual.W - boxW))
  y = math.max(0, math.min(y, ui.virtual.H - boxH))
  if ui.tooltip.drawPixelRoundedRect then
    ui.tooltip:drawPixelRoundedRect(x, y, boxW, boxH, { 0, 0, 0, 0.95 * fade }, nil)
  else
    love.graphics.setColor(0, 0, 0, 0.95 * fade)
    love.graphics.rectangle('fill', x, y, boxW, boxH)
  end
  love.graphics.setColor(1, 1, 1, fade)
  love.graphics.print(text, x + pad, y + pad - 1)
  love.graphics.setColor(1, 1, 1, 1)
end

local function fmtBookPercent(p)
  p = tonumber(p) or 0
  local nearest = math.floor(p + 0.5)
  if math.abs(p - nearest) < 0.05 then
    return string.format("%d%%", nearest)
  end
  return string.format("%.1f%%", p)
end

local function getCurrentJokerChance()
  local jokerChance = 0
  if slot and slot._coreSpinMods and tonumber(slot._coreSpinMods.jokerChance or 0) then
    jokerChance = tonumber(slot._coreSpinMods.jokerChance or 0) or 0
  else
    local okC, Cores = pcall(require, 'src.game.cores')
    local active = okC and Cores and Cores.getActive and Cores.getActive() or nil
    if type(active) == 'table' then
      for _, inst in ipairs(active) do
        if inst and inst.key == 'Wildcard' then
          jokerChance = math.max(jokerChance, 0.03)
        elseif inst and inst.key == 'JokerSeed' then
          jokerChance = math.max(jokerChance, 0.02)
        end
      end
    end
  end
  return math.max(0, math.min(0.05, jokerChance or 0))
end

local function getCurrentSymbolOddsRows()
  local symbolOrder = {
    { key = 'W', iconKey = 'W' },
    { key = 'A', iconKey = 'A' },
    { key = 'S', iconKey = 'S' },
    { key = 'H', iconKey = 'H' },
    { key = 'M', iconKey = 'M' },
    { key = 'D', iconKey = 'D' },
    { key = 'Joker', iconKey = 'joker_tooltip' },
  }
  local symbolWeights = (constants and constants.slot and constants.slot.symbolWeights) or {}
  local baseWeights = symbolWeights
  do
    local okC, Cores = pcall(require, 'src.game.cores')
    if okC and Cores and Cores.getProjectedSymbolWeights then
      local wid = battlefield and battlefield.wave and battlefield.wave.id or 0
      local nextIsPaidSpin = (freeSpinCredits or 0) <= 0
      local projected, base = Cores.getProjectedSymbolWeights(wid, { isPaidSpin = nextIsPaidSpin })
      if projected then symbolWeights = projected end
      if base then baseWeights = base end
    end
  end
  local baseSum, currentSum = 0, 0
  for _, it in ipairs(symbolOrder) do
    if it.key ~= 'Joker' then
      baseSum = baseSum + math.max(0, tonumber(baseWeights[it.key] or 0) or 0)
      currentSum = currentSum + math.max(0, tonumber(symbolWeights[it.key] or 0) or 0)
    end
  end
  local jokerChance = getCurrentJokerChance()
  local rows = {}
  for _, it in ipairs(symbolOrder) do
    local p = 0
    local baseP = 0
    if it.key == 'Joker' then
      p = jokerChance * 100
      baseP = 0
    elseif currentSum > 0 then
      p = (math.max(0, tonumber(symbolWeights[it.key] or 0) or 0) / currentSum) * (1 - jokerChance) * 100
      if baseSum > 0 then
        baseP = (math.max(0, tonumber(baseWeights[it.key] or 0) or 0) / baseSum) * (1 - jokerChance) * 100
      else
        baseP = (1 / 6) * (1 - jokerChance) * 100
      end
    else
      p = (1 / 6) * (1 - jokerChance) * 100
      baseP = (1 / 6) * (1 - jokerChance) * 100
    end
    local icon = (it.key == 'Joker')
        and (loadedAssets and loadedAssets.tooltipStatIcons and loadedAssets.tooltipStatIcons.joker_tooltip)
        or (loadedAssets and loadedAssets.iconsSmall and loadedAssets.iconsSmall[it.iconKey])
    table.insert(rows, { key = it.key, icon = icon, text = fmtBookPercent(p), locked = p <= 0.0001, boosted = p > (baseP + 0.05) })
  end
  return rows
end

local alphaBoundsCache = alphaBoundsCache or {}
local function getImageAlphaBounds(imgData, threshold)
  if not imgData then return nil end
  threshold = threshold or 0.01
  local key = tostring(imgData) .. ':' .. tostring(threshold)
  if alphaBoundsCache[key] then return alphaBoundsCache[key] end

  local w, h = imgData:getDimensions()
  local minX, minY, maxX, maxY = w, h, -1, -1
  for y = 0, h - 1 do
    for x = 0, w - 1 do
      local _, _, _, a = imgData:getPixel(x, y)
      if a > threshold then
        if x < minX then minX = x end
        if y < minY then minY = y end
        if x > maxX then maxX = x end
        if y > maxY then maxY = y end
      end
    end
  end
  if maxX < minX or maxY < minY then return nil end
  local bounds = { x = minX, y = minY, w = maxX - minX + 1, h = maxY - minY + 1 }
  alphaBoundsCache[key] = bounds
  return bounds
end

local function drawSymbolOddsTooltipPanel(anchor, anchorY, fade)
  local rows = getCurrentSymbolOddsRows()
  local font = (ui and ui.tooltip and ui.tooltip.font) or ui.font
  if font then love.graphics.setFont(font) end
  local function measureSlotBookText(text)
    local mixedMeasure = rawget(_G, 'measureChineseMixedTextWidth')
    if type(mixedMeasure) == 'function' then
      local ok, w = pcall(mixedMeasure, text, font)
      if ok and type(w) == 'number' then return w end
    end
    return font and font:getWidth(text) or 0
  end
  fade = fade or 1
  local pad = (ui and ui.tooltip and ui.tooltip.padPx) or math.floor(6 * (ui.scale or 1) + 0.5)
  local rowGap = math.max(1, math.floor(5 * (ui.scale or 1) + 0.5))
  local textH = font and font:getHeight() or 8
  local iconSize = math.max(8, math.floor(textH * 0.92 + 0.5))
  local iconGap = math.max(5, math.floor(7 * (ui.scale or 1) + 0.5))
  local lockImage = loadedAssets and loadedAssets.ui and loadedAssets.ui.slotLock
  local lockScale = lockImage and ((ui and ui.slotBookIcon and ui.slotBookIcon.tooltipLockScale) or 1.0) or 1
  local lockW = lockImage and math.floor(lockImage:getWidth() * lockScale + 0.5) or math.max(8, math.floor(textH * 0.75 + 0.5))
  local lockH = lockImage and math.floor(lockImage:getHeight() * lockScale + 0.5) or math.max(7, math.floor(textH * 0.70 + 0.5))
  local title = lang.getText('slot_symbols_title', _G.currentGameLang or 'ko')
  local titleH = textH
  local titleRuleGap = rowGap + 2
  local titleRowsGap = rowGap + 2
  local titleBlockH = titleH + titleRuleGap + 1 + titleRowsGap

  local contentW = measureSlotBookText(title)
  local contentH = titleBlockH
  for _, row in ipairs(rows) do
    local iw, ih = iconSize, iconSize
    if row.icon then
      local rawW, rawH = row.icon:getDimensions()
      local iscale = math.max(1, math.floor(iconSize / math.max(1, rawH) + 0.5))
      iw, ih = rawW * iscale, rawH * iscale
      row._iconScale = iscale
      row._iconW = iw
      row._iconH = ih
    end
    row._rowH = math.max(textH, ih, row.locked and lockH or 0)
    local valueW = row.locked and lockW or measureSlotBookText(row.text)
    contentW = math.max(contentW, iw + iconGap + valueW)
    contentH = contentH + row._rowH
  end
  contentH = contentH + math.max(0, #rows - 1) * rowGap

  local extraLeft = (ui and ui.slotBookIcon and ui.slotBookIcon.tooltipPadLeftPx) or math.floor(2 * (ui.scale or 1) + 0.5)
  local extraRight = (ui and ui.slotBookIcon and ui.slotBookIcon.tooltipPadRightPx) or math.floor(2 * (ui.scale or 1) + 0.5)
  local extraTop = (ui and ui.slotBookIcon and ui.slotBookIcon.tooltipPadTopPx) or math.floor(2 * (ui.scale or 1) + 0.5)
  local extraBot = (ui and ui.slotBookIcon and ui.slotBookIcon.tooltipPadBottomPx) or math.floor(3 * (ui.scale or 1) + 0.5)
  local boxW = pad * 2 + extraLeft + extraRight + contentW
  local boxH = pad * 2 + extraTop + extraBot + contentH
  local gap = (ui and ui.slotBookIcon and ui.slotBookIcon.tooltipGapPx) or math.floor(6 * (ui.scale or 1) + 0.5)
  local px, py
  if type(anchor) == 'table' then
    px = math.floor((anchor.x or 0) + (((anchor.w or 0) - boxW) * 0.5) + 0.5)
    py = math.floor((anchor.y or 0) + (anchor.h or 0) + gap + 0.5)
  else
    px = math.floor((anchor or 0) + gap + 0.5)
    py = math.floor((anchorY or 0) + gap + 0.5)
  end
  if px + boxW > (ui.virtual.W - 2) then px = (ui.virtual.W - 2) - boxW end
  if py + boxH > (ui.virtual.H - 2) then py = (ui.virtual.H - 2) - boxH end
  if px < 2 then px = 2 end
  if py < 2 then py = 2 end

  do
    local fx = math.floor(px + 0.5)
    local fy = math.floor(py + 0.5)
    local fc = { 0, 0, 0, math.min(1, 0.85 * fade) }
    if ui and ui.tooltip and ui.tooltip.drawPixelRoundedRect then
      ui.tooltip:drawPixelRoundedRect(fx, fy, boxW, boxH, fc, nil)
    else
      love.graphics.setColor(fc[1], fc[2], fc[3], fc[4])
      love.graphics.rectangle('fill', fx, fy, boxW, boxH, 6, 6)
    end
  end

  local cx = math.floor(px + pad + extraLeft + 0.5)
  local cy = math.floor(py + pad + extraTop + 0.5)
  love.graphics.setColor(0.83, 0.78, 0.64, fade)
  love.graphics.print(title, cx, cy)
  local ruleY = math.floor(cy + titleH + titleRuleGap + 1 + 0.5)
  love.graphics.setColor(0.35, 0.35, 0.35, 0.8 * fade)
  love.graphics.rectangle('fill', cx, ruleY, contentW, 1)
  cy = cy + titleBlockH

  local function drawSymbolOddsLockIcon(x, y, alpha)
    if lockImage then
      love.graphics.setColor(1, 1, 1, alpha or 1)
      love.graphics.draw(lockImage, math.floor(x + 0.5), math.floor(y + 0.5), 0, lockScale, lockScale)
      return
    end
    local w, h = lockW, lockH
    local bodyW = math.max(7, math.floor(w * 0.92 + 0.5))
    local bodyH = math.max(5, math.floor(h * 0.50 + 0.5))
    local bodyX = math.floor(x + (w - bodyW) * 0.5 + 0.5)
    local bodyY = math.floor(y + h - bodyH + 0.5)
    local shackleW = math.max(5, bodyW - 3)
    local shackleH = math.max(4, math.floor(h * 0.48 + 0.5))
    local shackleX = math.floor(x + (w - shackleW) * 0.5 + 0.5)
    local shackleY = math.floor(y + 0.5)
    local stroke = math.max(1, math.floor((ui.scale or 1) + 0.5))
    love.graphics.setColor(0.58, 0.58, 0.58, alpha or 1)
    love.graphics.rectangle('fill', shackleX, shackleY, shackleW, stroke)
    love.graphics.rectangle('fill', shackleX, shackleY, stroke, shackleH)
    love.graphics.rectangle('fill', shackleX + shackleW - stroke, shackleY, stroke, shackleH)
    love.graphics.setColor(0.48, 0.48, 0.48, alpha or 1)
    love.graphics.rectangle('fill', bodyX, bodyY, bodyW, bodyH)
    love.graphics.setColor(0.28, 0.28, 0.28, alpha or 1)
    love.graphics.rectangle('fill', bodyX + math.floor(bodyW * 0.5), bodyY + 2, stroke, math.max(1, bodyH - 3))
  end

  local pctX = cx + contentW
  for _, row in ipairs(rows) do
    local rowH = row._rowH or textH
    local iconY = cy + math.floor((rowH - (row._iconH or iconSize)) * 0.5 + 0.5)
    if row.icon then
      local iscale = row._iconScale or 1
      love.graphics.setColor(1, 1, 1, fade)
      love.graphics.draw(row.icon, cx, iconY, 0, iscale, iscale)
    end
    if row.locked then
      local lx = pctX - lockW
      local ly = cy + math.floor((rowH - lockH) * 0.5 + 0.5)
      drawSymbolOddsLockIcon(lx, ly, fade)
    else
      local ty = cy + math.floor((rowH - textH) * 0.5 + 0.5) - 1
      local tw = measureSlotBookText(row.text)
      if row.boosted then
        love.graphics.setColor(0.60, 1.00, 0.60, fade)
      else
        love.graphics.setColor(1, 1, 1, fade)
      end
      love.graphics.print(row.text, pctX - tw, ty)
    end
    cy = cy + rowH + rowGap
  end
  love.graphics.setColor(1, 1, 1, 1)
end


-- Recalculate scale and offsets.
--
-- Strategy: "fractional contain" – scale uniformly so the game fills as much
-- of the screen as possible without cropping anything.
-- On Retina/HiDPI displays (MacBook etc.) each logical pixel is backed by 4+
-- physical pixels, so sub-pixel irregularity at fractional scales is invisible
-- to the naked eye.
-- Any remaining letterbox bars are filled with the game background colour.
function updateScreenScale()
  local W, H = love.graphics.getWidth(), love.graphics.getHeight()
  local vW   = ui.virtual.W
  local vH   = ui.virtual.H

  local fs = love.window and love.window.getFullscreen and love.window.getFullscreen()
  local borderless = false
  if love.window and love.window.getMode then
    local ok, modeW, modeH, flags = pcall(love.window.getMode)
    borderless = ok and flags and flags.borderless == true
  end
  local osName = love.system and love.system.getOS and love.system.getOS() or nil
  local isMac = osName == 'OS X' or (jit and jit.os == 'OSX')
  local integerScale = ui and ui.integerScale ~= false
  local windowIntegerScale = ui and ui.windowIntegerScale ~= false
  local fitScale = math.min(W / vW, H / vH)
  local function bestIntegerScale()
    local ix = math.floor(W / vW)
    local iy = math.floor(H / vH)
    local si = math.min(ix, iy)
    if si >= 1 then return si end
    return nil
  end

  local s
  if isMac and (fs or borderless) then
    -- macOS Retina desktop sizes often leave large black side bars with
    -- integer-only scaling, so fullscreen/borderless uses fractional fit there.
    s = math.max(0.1, fitScale)
  elseif fs then
    -- Fullscreen also honors integer scaling so nearest-filtered pixel sprites
    -- do not shimmer on fractional laptop/monitor resolutions.
    s = integerScale and bestIntegerScale() or nil
    if not s then s = math.max(0.1, fitScale) end
  else
    -- Windowed: prefer integer scale for crispness; fall back to fractional
    -- only when no integer fits (window is smaller than the virtual canvas).
    s = windowIntegerScale and bestIntegerScale() or nil
    if not s then s = math.max(0.1, fitScale) end
  end

  screenScale   = s
  screenScaleX  = s
  screenScaleY  = s
  screenOffsetX = math.floor((W - vW * s) * 0.5 + 0.5)
  screenOffsetY = math.floor((H - vH * s) * 0.5 + 0.5)

  if masterCanvas then masterCanvas:release() end
  masterCanvas = love.graphics.newCanvas(W, H)
  if applyLinuxGameCursorHardware then applyLinuxGameCursorHardware() end
end

local function drawPanel(x, y, w, h, radius)
  render.drawPanel(ui, x, y, w, h, radius)
end

local function computeLayout()
  return layout.compute(ui)
end

-- Compute rects for sandbox "next spin winning lines" control on the slot side
-- Returns table { label={x,y}, minus={x,y,w,h}, plus={x,y,w,h}, valueX, valueY } in virtual coords, sticky to slot background
local function getSandboxNextLinesRects()
  if not lastLayout then return nil end
  local sx           = lastLayout.slotPanel.x
  local sy           = lastLayout.slotPanel.y
  local sw           = lastLayout.slotPanel.w
  -- Place near the spin count display area (top-left of slot panel), slightly below it
  local cfg          = (ui and ui.sandboxNextLines) or {}
  local baseX        = math.floor(sx + 8 + (cfg.offsetX or 0))
  local baseY        = math.floor(sy + 18 + (cfg.offsetY or 0))
  -- Apply the same sticky offsets used by other slot overlays so it moves with the slot background
  local stickyNudgeY = math.floor(((ui and ui.slot and ui.slot.stickyOffsetY) or 0) + 0.5)
  local offX         = math.floor((spinShake.x or 0) + 0.0)
  local offY         = math.floor(((slotBgAnim and slotBgAnim.y or 0) + (spinShake.y or 0) + stickyNudgeY) + 0.5)
  local x            = baseX + offX
  local y            = baseY + offY
  local labelDY      = cfg.labelDY or math.floor(6 * (ui.scale or 1))
  local controlsDY   = (cfg.controlsDY ~= nil) and cfg.controlsDY or labelDY
  local btnW         = cfg.btnW or math.floor(14 * (ui.scale or 1))
  local btnH         = cfg.btnH or math.floor(10 * (ui.scale or 1))
  local gap          = cfg.gap or math.floor(4 * (ui.scale or 1))
  -- Layout: [label]  [-] [value] [+]
  local labelX       = x
  local minusX       = x + math.floor(64 * (ui.scale or 1))
  local plusX        = minusX + btnW + gap + math.floor(18 * (ui.scale or 1))
  return {
    label  = { x = labelX, y = y + labelDY },
    valueX = minusX + btnW + gap,
    valueY = y + controlsDY,
    minus  = { x = minusX, y = y + controlsDY, w = btnW, h = btnH },
    plus   = { x = plusX, y = y + controlsDY, w = btnW, h = btnH },
  }
end

-- Compute rects for sandbox 정수 add control on the slot side
-- Returns { label={x,y}, minus={x,y,w,h}, plus={x,y,w,h}, valueX, valueY, add={x,y,w,h} }
local function getSandboxJungsuRects()
  if not lastLayout then return nil end
  local sx           = lastLayout.slotPanel.x
  local sy           = lastLayout.slotPanel.y
  -- Place below the next-lines block by default
  local cfg          = (ui and ui.sandboxJungsu) or {}
  local baseX        = math.floor(sx + 8 + (cfg.offsetX or 0))
  local baseY        = math.floor(sy + 18 + (cfg.offsetY or 0))
  local stickyNudgeY = math.floor(((ui and ui.slot and ui.slot.stickyOffsetY) or 0) + 0.5)
  local offX         = math.floor((spinShake.x or 0) + 0.0)
  local offY         = math.floor(((slotBgAnim and slotBgAnim.y or 0) + (spinShake.y or 0) + stickyNudgeY) + 0.5)
  local x            = baseX + offX
  local y            = baseY + offY
  local ref          = (ui and ui.sandboxNextLines) or {}
  local btnW         = cfg.btnW or ref.btnW or math.floor(14 * (ui.scale or 1))
  local btnH         = cfg.btnH or ref.btnH or math.floor(10 * (ui.scale or 1))
  local gap          = cfg.gap or ref.gap or math.floor(4 * (ui.scale or 1))
  local addW         = cfg.addW or math.floor(30 * (ui.scale or 1))
  local addH         = cfg.addH or math.floor(12 * (ui.scale or 1))
  -- Layout: [정수:]  [-] [value] [+]  [추가]
  local labelX       = x
  local labelY       = y + math.floor(6 * (ui.scale or 1))
  local minusX       = x + math.floor(64 * (ui.scale or 1))
  local valueX       = minusX + btnW + gap
  local plusX        = valueX + math.floor(18 * (ui.scale or 1))
  local addX         = plusX + btnW + math.floor(10 * (ui.scale or 1))
  local rowY         = y + math.floor(6 * (ui.scale or 1))
  return {
    label  = { x = labelX, y = labelY },
    valueX = valueX,
    valueY = rowY,
    minus  = { x = minusX, y = rowY, w = btnW, h = btnH },
    plus   = { x = plusX, y = rowY, w = btnW, h = btnH },
    add    = { x = addX, y = rowY - 1, w = addW, h = addH },
  }
end

-- Compute rects for sandbox gold add control on the slot side
local function getSandboxGoldRects()
  local r = getSandboxJungsuRects()
  if not r then return nil end
  local cfg = (ui and ui.sandboxGold) or {}
  local rowGap = cfg.rowGap or math.floor(16 * (ui.scale or 1))
  local out = {
    label = { x = r.label.x, y = r.label.y + rowGap },
    valueX = r.valueX,
    valueY = r.valueY + rowGap,
    minus = { x = r.minus.x, y = r.minus.y + rowGap, w = r.minus.w, h = r.minus.h },
    plus = { x = r.plus.x, y = r.plus.y + rowGap, w = r.plus.w, h = r.plus.h },
    add = { x = r.add.x, y = r.add.y + rowGap, w = r.add.w, h = r.add.h },
  }
  return out
end

-- Compute rects for sandbox core equip control below the battlefield panel
-- Layout: [코어ID]  [-] [value] [+]   [장착]
local function getSandboxCoreEquipRects()
  if not lastLayout then return nil end
  if not (battlefield and battlefield.sandboxMode and battlefield.mode ~= 'battle') then return nil end
  local bf = lastLayout.right
  if not bf then return nil end
  local cfg        = (ui and ui.sandboxCoreEquip) or {}
  local baseX      = math.floor(bf.x + (cfg.offsetX or 0))
  local baseY      = math.floor(bf.y + bf.h + (cfg.offsetY or 0))
  local labelDY    = cfg.labelDY or math.floor(6 * (ui.scale or 1))
  local controlsDY = (cfg.controlsDY ~= nil) and cfg.controlsDY or labelDY
  local btnW       = cfg.btnW or math.floor(14 * (ui.scale or 1))
  local btnH       = cfg.btnH or math.floor(10 * (ui.scale or 1))
  local gap        = cfg.gap or math.floor(4 * (ui.scale or 1))
  local equipW     = cfg.equipW or math.floor(40 * (ui.scale or 1))
  local equipH     = cfg.equipH or math.floor(12 * (ui.scale or 1))
  local alertW     = cfg.alertW or math.floor(44 * (ui.scale or 1))
  local alertH     = cfg.alertH or equipH
  local alertGap   = cfg.alertGap or math.floor(10 * (ui.scale or 1))
  -- Layout positions
  local labelX     = baseX
  local minusX     = labelX + math.floor(64 * (ui.scale or 1))
  local valueX     = minusX + btnW + gap
  local plusX      = valueX + math.floor(18 * (ui.scale or 1))
  local equipX     = plusX + btnW + math.floor(10 * (ui.scale or 1))
  local alertX     = equipX + equipW + alertGap
  return {
    label  = { x = labelX, y = baseY + labelDY },
    valueX = valueX,
    valueY = baseY + controlsDY,
    minus  = { x = minusX, y = baseY + controlsDY, w = btnW, h = btnH },
    plus   = { x = plusX, y = baseY + controlsDY, w = btnW, h = btnH },
    equip  = { x = equipX, y = baseY + controlsDY - 1, w = equipW, h = equipH },
    alert  = { x = alertX, y = baseY + controlsDY - 1, w = alertW, h = alertH },
  }
end

function getVictoryClearWaveForDifficulty(difficulty)
  local d = tonumber(difficulty or 1) or 1
  if d <= 1 then return 10 end
  if d == 2 then return 20 end
  return 30
end

local ORIGINITE_STAGE_MULTIPLIERS = { 1, 2, 4, 6, 9, 13, 18, 24 }
local ORIGINITE_DIFFICULTY_MULTIPLIERS = { 1, 2, 3 }

function awardOriginiteForGate(summary)
  if not (battlefield and summary and summary.victory) then return nil end

  local waveId = math.floor(tonumber(summary.waveId or (battlefield.wave and battlefield.wave.id) or 0) or 0)
  if waveId <= 0 or (waveId % 5) ~= 0 then return nil end

  local stage = math.max(1, math.min(8,
    math.floor(tonumber(battlefield.stage or battlefield.currentStage or CurrentStage or 1) or 1)))
  local difficulty = math.max(1, math.min(3,
    math.floor(tonumber(battlefield.difficulty or 1) or 1)))
  local gateIndex = math.floor(waveId / 5)
  local baseReward = gateIndex
      * (ORIGINITE_STAGE_MULTIPLIERS[stage] or 1)
      * (ORIGINITE_DIFFICULTY_MULTIPLIERS[difficulty] or 1)

  OriginiteFirstReachedGates[stage] = OriginiteFirstReachedGates[stage] or {}
  OriginiteFirstReachedGates[stage][difficulty] = OriginiteFirstReachedGates[stage][difficulty] or {}
  local reached = OriginiteFirstReachedGates[stage][difficulty]
  local isFirstReach = reached[gateIndex] ~= true
  if isFirstReach then reached[gateIndex] = true end

  local firstReachBonus = isFirstReach and baseReward or 0
  local totalReward = baseReward + firstReachBonus
  if totalReward > 0 and mainMenu and mainMenu.addOriginite then
    pcall(mainMenu.addOriginite, totalReward)
    if saveCurrentProgressNow then
      pcall(saveCurrentProgressNow)
    end
  end
  battlefield.originiteEarnedThisRun = math.max(0,
    (tonumber(battlefield.originiteEarnedThisRun) or 0) + totalReward)

  if ui and ui._victorySprite then
    ui._victorySprite.originiteReward = {
      kind = ((waveId % 10) == 0) and 'boss' or 'judgement',
      amount = baseReward,
      firstReachBonus = firstReachBonus,
    }
  end

  return totalReward
end

function showSandboxOriginiteVictoryPreview(kind)
  if not (battlefield and battlefield.sandboxMode and ui) then return false end

  local isBoss = kind == 'boss'
  local stage = math.max(1, math.min(8,
    math.floor(tonumber(battlefield.stage or battlefield.currentStage or CurrentStage or 1) or 1)))
  local difficulty = math.max(1, math.min(3,
    math.floor(tonumber(battlefield.difficulty or 1) or 1)))
  local gateIndex = isBoss and 2 or 1
  local amount = gateIndex
      * (ORIGINITE_STAGE_MULTIPLIERS[stage] or 1)
      * (ORIGINITE_DIFFICULTY_MULTIPLIERS[difficulty] or 1)
  local dur = (ui.victorySprite and ui.victorySprite.dur) or 2.0

  ui._defeatSprite = nil
  ui._victorySprite = {
    active = true,
    t = 0,
    dur = dur,
    originiteReward = {
      kind = isBoss and 'boss' or 'judgement',
      amount = amount,
      firstReachBonus = amount,
    },
  }
  return true
end

function markRunClearedIfFinalWave(summary)
  if not (battlefield and summary and summary.victory) then return false end
  local wid = tonumber(summary.waveId or (battlefield.wave and battlefield.wave.id) or 0) or 0
  local target = getVictoryClearWaveForDifficulty(battlefield.difficulty)
  if wid < target then return false end

  battlefield.gameOver = true
  battlefield.gameClear = true
  battlefield.clearWaveTarget = target
  battlefield.gameOverT = 0
  battlefield.clearRewardGranted = true
  if mainMenu and mainMenu.markDifficultyCleared then
    pcall(mainMenu.markDifficultyCleared, battlefield.stage or battlefield.currentStage or CurrentStage or 1, battlefield.difficulty or 1)
  end
  if battlefield.wave then battlefield.wave.active = false end
  uiLocked = false
  return true
end

local function getSandboxNextItemRects()
  local core = getSandboxCoreEquipRects()
  if not core then return nil end
  local scale = ui.scale or 1
  local y = core.minus.y + math.floor(17 * scale)
  local btnW, btnH = core.minus.w, core.minus.h
  local gap = math.floor(4 * scale)
  local valueX = core.minus.x + btnW + gap
  local plusX = valueX + math.floor(110 * scale)
  local clearX = plusX + btnW + math.floor(8 * scale)
  return {
    label = { x = core.label.x, y = y },
    valueX = valueX,
    valueY = y,
    minus = { x = core.minus.x, y = y, w = btnW, h = btnH },
    plus = { x = plusX, y = y, w = btnW, h = btnH },
    clear = { x = clearX, y = y - 1, w = math.floor(34 * scale), h = math.floor(12 * scale) },
  }
end

local function drawGrid(gridRect)
  local win
  if slot.result and slot.result.highlightActive and slot.result.winningLines then
    -- convert winning line ids to a cell map for quick lookup
    local lines = {
      { { 1, 1 }, { 1, 2 }, { 1, 3 } },
      { { 2, 1 }, { 2, 2 }, { 2, 3 } },
      { { 3, 1 }, { 3, 2 }, { 3, 3 } },
      { { 1, 1 }, { 2, 2 }, { 3, 3 } },
      { { 1, 3 }, { 2, 2 }, { 3, 1 } },
      { { 1, 1 }, { 2, 1 }, { 3, 1 } },
      { { 1, 2 }, { 2, 2 }, { 3, 2 } },
      { { 1, 3 }, { 2, 3 }, { 3, 3 } },
    }
    local cells = { [1] = {}, [2] = {}, [3] = {} }
    local list = slot.result.visibleWinningLines or slot.result.winningLines
    for _, id in ipairs(list) do
      local line = lines[id]
      if line then
        for _, rc in ipairs(line) do
          local r, c = rc[1], rc[2]
          cells[r][c] = true
        end
      end
    end
    -- Determine win grade from per-step spawn announcement grade flags
    local winGrade = 'normal'
    local seq = slot.result.winSeq
    if seq and seq.i and seq.i > 0 and seq.steps then
      -- Currently cycling through a specific step
      local si = seq.i
      if seq._prismByStep and seq._prismByStep[si] then
        winGrade = 'prism'
      elseif seq._legendByStep and seq._legendByStep[si] then
        winGrade = 'legendary'
      elseif seq._rareByStep and seq._rareByStep[si] then
        winGrade = 'rare'
      elseif seq._advByStep and seq._advByStep[si] then
        winGrade = 'advanced'
      end
    elseif seq and seq.steps then
      -- All lines shown: use highest grade across all steps
      for i = 1, #seq.steps do
        if seq._prismByStep and seq._prismByStep[i] then
          winGrade = 'prism'; break
        elseif seq._legendByStep and seq._legendByStep[i] then
          if winGrade ~= 'prism' then winGrade = 'legendary' end
        elseif seq._rareByStep and seq._rareByStep[i] then
          if winGrade ~= 'prism' and winGrade ~= 'legendary' then winGrade = 'rare' end
        elseif seq._advByStep and seq._advByStep[i] then
          if winGrade == 'normal' then winGrade = 'advanced' end
        end
      end
    end
    win = { active = true, cells = cells, t = slot.result.ht or 0, d = slot.result.hd or 0.35, winGrade = winGrade }
  end
  render.drawGrid(ui, gridRect, slot.grid, loadedAssets, slot.reels, win)
  if Render2 and Render2.drawSlotWinEffects then
    Render2.drawSlotWinEffects(ui, gridRect)
  end
end

-- Draw currently equipped core icons below the slot machine (inside the slot panel, above the spin button)
local function drawEquippedCoresBar(L)
  -- Always reset hit-test rects each frame to avoid stale clicks on removed cores
  if ui then ui._equippedCoreRects = {} end
  if not L or not L.slotPanel or not L.grid or not L.spinBtn then return end
  local ok, Cores = pcall(require, 'src.game.cores')
  if not ok or not Cores or type(Cores.getActive) ~= 'function' then return end
  local list = Cores.getActive()
  if not list or #list == 0 then return end
  -- Config and sizing
  local cfg                  = (ui and ui.coreEquipped) or { gapPx = 4, anchor = 'below' }
  local cs                   = ui and ui.coreSelect or {}
  local scl                  = cs.scale or 2
  local iconCfg              = cs.content and cs.content.icon or {}
  local size                 = math.max(1, math.floor((iconCfg.sizePx or (16 * scl)) + 0.5))
  local gap                  = math.max(0, math.floor((cfg.gapPx or 4) + 0.5))
  local padYAbove, padYBelow = 0, 0
  -- Fixed on screen (no sticky offsets)
  local offX, offY           = 0, 0
  local n                    = #list
  local align                = (cfg.align or 'left')
  -- Starting X
  local startX
  if cfg.x ~= nil then
    if align == 'left' then
      startX = math.floor((cfg.x or 0) + 0.5) + offX
    else
      local totalW = n * size + (n - 1) * gap
      startX = math.floor((cfg.x or 0) - totalW * 0.5 + 0.5) + offX
    end
  else
    if align == 'left' then
      startX = math.floor(L.slotPanel.x + L.slotPanel.w * 0.5 - size * 0.5 + 0.5) + offX
    else
      local totalW = n * size + (n - 1) * gap
      startX = L.slotPanel.x + math.floor((L.slotPanel.w - totalW) / 2 + 0.5) + offX
    end
  end
  -- Y position
  local baseY
  if cfg.y ~= nil then
    baseY = math.floor((cfg.y or 0) + 0.5) + offY
  else
    if (cfg.anchor == 'below') then
      baseY = L.spinBtn.y + L.spinBtn.h + padYBelow + offY
    else
      baseY = L.spinBtn.y - padYAbove - size + offY
    end
  end
  -- Wrapping
  local wrapCols = math.max(1, math.floor((cfg.wrapCols or 4) + 0.0))
  local rowGap = math.max(0, math.floor((cfg.rowGapPx or gap) + 0.5))
  -- Spin state
  local isSpinning = (slot and slot.spin and slot.spin.active) and true or false
  -- Draw
  for i = 1, n do
    local inst = list[i]
    local def = inst and inst.def
    local img = def and Cores.getIcon(def)
    if img then
      -- Hide icon in the bar while it is traveling for pre-spin animation
      if inst._uiHideInBar then
        -- Still publish a rect so we can find origin once (but skip drawing)
        local iw, ih = img:getWidth(), img:getHeight()
        local sx = size / math.max(1, iw)
        local sy = size / math.max(1, ih)
        local row = math.floor((i - 1) / wrapCols)
        local col = (i - 1) % wrapCols
        local x
        if align == 'center' then
          local remaining = n - row * wrapCols
          local colsThis = math.max(1, math.min(wrapCols, remaining))
          local rowW = colsThis * size + (colsThis - 1) * gap
          local rowStartX
          if cfg.x ~= nil then
            rowStartX = math.floor((cfg.x or 0) - rowW * 0.5 + 0.5) + offX
          else
            rowStartX = L.slotPanel.x + math.floor((L.slotPanel.w - rowW) / 2 + 0.5) + offX
          end
          x = rowStartX + col * (size + gap)
        else
          x = startX + col * (size + gap)
        end
        local yy = baseY + row * (size + rowGap)
        -- Publish rect and data for origin lookup
        ui._equippedCoreRects = ui._equippedCoreRects or {}
        local cx = math.floor(x + (iw * sx) * 0.5 + 0.5)
        local cy = math.floor(yy + (ih * sy) * 0.5 + 0.5)
        local okCores, CoresMod = pcall(require, 'src.game.cores')
        local idata = okCores and CoresMod and CoresMod.getIconData and CoresMod.getIconData(def) or nil
        table.insert(ui._equippedCoreRects,
          { def = def, cx = cx, cy = cy, sx = sx, sy = sy, iw = iw, ih = ih, idata = idata })
      else
        local iw, ih = img:getWidth(), img:getHeight()
      local sx = size / math.max(1, iw)
      local sy = size / math.max(1, ih)
      local row = math.floor((i - 1) / wrapCols)
      local col = (i - 1) % wrapCols
      local x
      if align == 'center' then
        local remaining = n - row * wrapCols
        local colsThis = math.max(1, math.min(wrapCols, remaining))
        local rowW = colsThis * size + (colsThis - 1) * gap
        local rowStartX
        if cfg.x ~= nil then
          rowStartX = math.floor((cfg.x or 0) - rowW * 0.5 + 0.5) + offX
        else
          rowStartX = L.slotPanel.x + math.floor((L.slotPanel.w - rowW) / 2 + 0.5) + offX
        end
        x = rowStartX + col * (size + gap)
      else
        x = startX + col * (size + gap)
      end
      local yy = baseY + row * (size + rowGap)
      -- Scale-only pulse: sustain during spin, or one-shot pulse window (e.g., Chainshroom extra spawn)
      local scaleMul = 1.0
      local fxs = (ui and ui.coreEquipped and ui.coreEquipped.fx and ui.coreEquipped.fx.scale) or {}
      local amp = fxs.amp or 0.08
      local speed = fxs.speedHz or 2.0
      local now = love.timer.getTime()
      if inst._uiSustainSpin and isSpinning then
        -- Continuous pulse for spin-affecting cores during the entire spin
        scaleMul = 1.0 + amp * math.sin(2 * math.pi * speed * now + i * 0.3)
      elseif inst._uiPulseT0 and inst._uiPulseDur and (now - (inst._uiPulseT0 or 0)) <= (inst._uiPulseDur or 0) then
        -- One-shot pulse window: use same waveform but time-anchored to pulse start
        local t = now - (inst._uiPulseT0 or 0)
        scaleMul = 1.0 + amp * math.sin(2 * math.pi * speed * t + i * 0.3)
      end
      local sxEff = sx * scaleMul
      local syEff = sy * scaleMul
      local baseCX = math.floor(x + (iw * sx) * 0.5 + 0.5)
      local baseCY = math.floor(yy + (ih * sy) * 0.5 + 0.5)
      -- Hover lift like classcard: gently float up when cursor hovers the icon (pixel-perfect alpha)
      do
        local mx = ui and ui.tooltip and ui.tooltip.mouseX or nil
        local my = ui and ui.tooltip and ui.tooltip.mouseY or nil
        local hoverLiftPx = 6
        local hoveredNow = false
        -- Disable hover while spinning, during battle, or when pause overlay is active
        local hoverEnabled = (not isSpinning) and (not battlefield or battlefield.mode ~= 'battle') and
            not (ui and ui.pauseOverlayState and ui.pauseOverlayState.active) and
            not (battlefield and battlefield.imprintModal and battlefield.imprintModal.active)
        -- Also disable if core selection modal is active or Game Over
        if ui and ui._coreSelect and ui._coreSelect.active then hoverEnabled = false end
        if battlefield and battlefield.gameOver then hoverEnabled = false end

        if hoverEnabled and mx and my then
          -- Pixel-perfect alpha test against the actual icon sprite
          local okCores, CoresMod = pcall(require, 'src.game.cores')
          local idata = okCores and CoresMod and CoresMod.getIconData and CoresMod.getIconData(def) or nil
          if idata and ui and ui.tooltip and ui.tooltip.hitTestImageAlpha then
            hoveredNow = ui.tooltip:hitTestImageAlpha(idata, baseCX, baseCY, sxEff, syEff, iw * 0.5, ih * 0.5, mx, my, 0.05)
          else
            -- Fallback: rectangle hit-test (only if ImageData unavailable)
            local halfW = (iw * sxEff) * 0.5
            local halfH = (ih * syEff) * 0.5
            local left, right = baseCX - halfW, baseCX + halfW
            local top, bottom = baseCY - halfH, baseCY + halfH
            hoveredNow = (mx >= left and mx <= right and my >= top and my <= bottom)
          end
        end
        inst._uiHoverHard = hoveredNow
        local targetU = hoveredNow and 1.0 or 0.0
        inst._uiHoverU = (inst._uiHoverU or 0) + (targetU - (inst._uiHoverU or 0)) * 0.25
        local lift = -math.floor(hoverLiftPx * (inst._uiHoverU or 0) + 0.5)
        yy = yy + lift
        baseCY = math.floor(yy + (ih * sy) * 0.5 + 0.5)
      end
      -- Outline
      do
        local _, rcolor = Cores.getRarity(def)
        local sh = DrawFX.getImageOutlineShader()
        love.graphics.setShader(sh)
        sh:send('texelStep', { 1.0 / (math.max(1, iw) * sxEff), 1.0 / (math.max(1, ih) * syEff) })
        sh:send('outlineColor', rcolor or { 1, 1, 1, 1 })
        sh:send('threshold', 0.01)
        sh:send('radiusPx', 1.0)
        love.graphics.setColor(1, 1, 1, 1)
        -- Draw centered so scale originates at the sprite center
        love.graphics.draw(img, baseCX, baseCY, 0, sxEff, syEff, iw * 0.5, ih * 0.5)
        love.graphics.setShader()
      end
      -- Base icon
      love.graphics.setColor(1, 1, 1, 1)
      -- Draw centered so scale originates at the sprite center
      love.graphics.draw(img, baseCX, baseCY, 0, sxEff, syEff, iw * 0.5, ih * 0.5)

      -- Spawn VFX (upon first placed into inventory): multi-phase flash + glow tail
      do
        local vfx = inst._uiSpawnVFX
        if vfx then
          local tnow = love.timer and love.timer.getTime and love.timer.getTime() or 0
          local t0 = vfx.startT or tnow
          -- Phases: [flash, glow, settle]; use provided dur[] if present, else fallback
          local d1 = (vfx.dur and vfx.dur[1]) or 0.45
          local d2 = (vfx.dur and vfx.dur[2]) or 0.35
          local d3 = (vfx.dur and vfx.dur[3]) or 0.25
          local el = math.max(0, tnow - t0)
          local pxH = ih * syEff
          local drawCX = baseCX
          local drawCY = baseCY
          -- Phase 1: full-white silhouette flash masked by icon alpha
          if el < d1 then
            local u = (d1 > 0) and (el / d1) or 1
            -- Ease the falloff to stay bright a bit longer: (1-u)^2 keeps it bright early
            local intensity = math.max(0, (1 - u)) ^ 2
            if intensity > 0.001 and render.getWhiteFlashShader then
              local sh = render.getWhiteFlashShader()
              love.graphics.setShader(sh)
              sh:send('u_intensity', intensity)
              love.graphics.setColor(1, 1, 1, 1)
              love.graphics.draw(img, drawCX, drawCY, 0, sxEff, syEff, iw * 0.5, ih * 0.5)
              love.graphics.setShader()
              love.graphics.setColor(1, 1, 1, 1)
            end
          elseif el < d1 + d2 then
            -- Phase 2: additive tinted glow that fades out
            local t2 = el - d1
            local u2 = (d2 > 0) and (t2 / d2) or 1
            local glow = math.max(0, 1 - u2)
            -- Slight ease
            glow = glow * glow
            local r, g, b = 1, 1, 1
            if vfx.tint and #vfx.tint >= 3 then r, g, b = vfx.tint[1], vfx.tint[2], vfx.tint[3] end
            -- Draw over base with additive blending
            local prevBlend, prevAlpha = love.graphics.getBlendMode()
            love.graphics.setBlendMode('add', 'alphamultiply')
            love.graphics.setColor(r or 1, g or 1, b or 1, 0.45 * glow)
            love.graphics.draw(img, drawCX, drawCY, 0, sxEff, syEff, iw * 0.5, ih * 0.5)
            -- Add a soft outer glow ring using outline shader
            if DrawFX.getImageOutlineShader then
              local shO = DrawFX.getImageOutlineShader()
              love.graphics.setShader(shO)
              shO:send('texelStep', { 1.0 / (math.max(1, iw) * sxEff), 1.0 / (math.max(1, ih) * syEff) })
              shO:send('outlineColor', { r or 1, g or 1, b or 1, 0.85 })
              shO:send('threshold', 0.01)
              shO:send('radiusPx', 1.5)
              love.graphics.setColor(1, 1, 1, 0.35 * glow)
              love.graphics.draw(img, drawCX, drawCY, 0, sxEff, syEff, iw * 0.5, ih * 0.5)
              love.graphics.setShader()
            end
            -- Subtle scale-bounce additive pass to feel more kinetic
            local bounce = 0.06 * glow
            if bounce > 0.001 then
              love.graphics.setColor(r or 1, g or 1, b or 1, 0.22 * glow)
              love.graphics.draw(img, drawCX, drawCY, 0, sxEff * (1 + bounce), syEff * (1 + bounce), iw * 0.5, ih * 0.5)
            end
            love.graphics.setColor(1, 1, 1, 1)
            love.graphics.setBlendMode(prevBlend or 'alpha', prevAlpha or 'alphamultiply')
          elseif el < d1 + d2 + d3 then
            -- Phase 3: subtle settle pulse (very light additive pass)
            local t3 = el - d1 - d2
            local u3 = (d3 > 0) and (t3 / d3) or 1
            -- Single small bump: use a half-sine shaped pulse at start
            local pulse = 0
            if u3 < 0.5 then
              local v = math.sin(u3 * math.pi)
              pulse = 0.20 * v * v
            end
            if pulse > 0.001 then
              local prevBlend, prevAlpha = love.graphics.getBlendMode()
              love.graphics.setBlendMode('add', 'alphamultiply')
              love.graphics.setColor(1, 1, 1, 0.18 * pulse)
              love.graphics.draw(img, drawCX, drawCY, 0, sxEff, syEff, iw * 0.5, ih * 0.5)
              love.graphics.setColor(1, 1, 1, 1)
              love.graphics.setBlendMode(prevBlend or 'alpha', prevAlpha or 'alphamultiply')
            end
          else
            -- Done after all phases
            inst._uiSpawnVFX = nil
          end
        end
      end
      -- Old Crown: show the boosted symbol as a small tooltip-style icon.
      do
        local boostedSym = (inst.key == 'OldCrown') and inst._oldCrownTargetSym or nil
        if boostedSym and boostedSym ~= '' then
          local badgeSize = math.max(8, math.floor(size * 0.42 + 0.5))
          local iconRight = baseCX + (iw * sxEff) * 0.5
          local iconBottom = baseCY + (ih * syEff) * 0.5
          local bx = math.floor(iconRight - badgeSize + 2 + 0.5)
          local by = math.floor(iconBottom - badgeSize + 2 + 0.5)
          love.graphics.setShader()
          local mini = loadedAssets and loadedAssets.iconsSmall and loadedAssets.iconsSmall[boostedSym]
          if mini then
            local miw, mih = mini:getWidth(), mini:getHeight()
            local maxMini = math.max(1, badgeSize)
            local ms = math.min(1, maxMini / math.max(1, miw), maxMini / math.max(1, mih))
            local mx = math.floor(bx + (badgeSize - miw * ms) * 0.5 + 0.5)
            local my = math.floor(by + (badgeSize - mih * ms) * 0.5 + 0.5)
            love.graphics.setColor(0, 0, 0, 1)
            love.graphics.draw(mini, mx - 1, my, 0, ms, ms)
            love.graphics.draw(mini, mx + 1, my, 0, ms, ms)
            love.graphics.draw(mini, mx, my - 1, 0, ms, ms)
            love.graphics.draw(mini, mx, my + 1, 0, ms, ms)
            love.graphics.setColor(1, 1, 1, 1)
            love.graphics.draw(mini, mx, my, 0, ms, ms)
          else
            render.drawSymbol(boostedSym, bx, by, math.max(1, badgeSize), loadedAssets)
          end
          love.graphics.setColor(1, 1, 1, 1)
        end
      end
      -- Publish rect and data for click hit-testing (per-pixel)
      do
        ui._equippedCoreRects = ui._equippedCoreRects or {}
        local okCores, CoresMod = pcall(require, 'src.game.cores')
        local idata = okCores and CoresMod and CoresMod.getIconData and CoresMod.getIconData(def) or nil
        table.insert(ui._equippedCoreRects,
          { def = def, cx = baseCX, cy = baseCY, sx = sxEff, sy = syEff, iw = iw, ih = ih, idata = idata })
      end
      end
    end
  end
end


-- Symbols: Warrior (W), Archer (A), Spear (S)
-- game logic moved to slot module
local function isBattleFastForwardButtonVisible(area)
  if not (area and ui and battlefield and loadedAssets and loadedAssets.ui and loadedAssets.ui.fastForwardButton) then return false end
  local inGameStage = (phase == 'spin' or phase == 'prep' or phase == 'battle')
  if not inGameStage or battlefield.gameOver then return false end
  if ui._shopMode or ui._stoneMode then return false end
  if Tutorial and Tutorial.isRunning and Tutorial.isRunning() then return false end
  return true
end

local function isBattleFastForwardButtonEnabled(area)
  if not isBattleFastForwardButtonVisible(area) then return false end
  if ui.pauseOverlayState and ui.pauseOverlayState.active then return false end
  return true
end

local function getBattleFastForwardButtonRect(area)
  local img = loadedAssets and loadedAssets.ui and loadedAssets.ui.fastForwardButton
  if not (area and img) then return nil end
  local ffCfg = (ui and ui.fastForwardButton) or {}
  local scale = 1
  local margin = math.floor(5 * ((ui and ui.scale) or 1) + 0.5)
  local offsetX = tonumber(ffCfg.offsetX) or 0
  local offsetY = tonumber(ffCfg.offsetY) or 0
  local w = math.floor(img:getWidth() * scale + 0.5)
  local h = math.floor(img:getHeight() * scale + 0.5)
  return {
    x = math.floor((area.x or 0) + (area.w or 0) - w - margin + offsetX + 0.5),
    y = math.floor((area.y or 0) + margin + offsetY + 0.5),
    w = w,
    h = h,
    scale = scale,
  }
end

local function hitTestBattleFastForwardButton(area, vx, vy)
  if not isBattleFastForwardButtonEnabled(area) then return false end
  local rect = getBattleFastForwardButtonRect(area)
  if not rect or vx < rect.x or vx > rect.x + rect.w or vy < rect.y or vy > rect.y + rect.h then return false end
  local idata = loadedAssets and loadedAssets.ui and loadedAssets.ui.fastForwardButtonData
  if idata then
    local lx = (vx - rect.x) / math.max(0.0001, rect.scale or 1)
    local ly = (vy - rect.y) / math.max(0.0001, rect.scale or 1)
    if lx < 0 or ly < 0 or lx >= idata:getWidth() or ly >= idata:getHeight() then return false end
    local _, _, _, alpha = idata:getPixel(math.floor(lx), math.floor(ly))
    return (alpha or 0) > 0.05
  end
  return true
end
_G.__slotHitTestBattleFastForwardButton = hitTestBattleFastForwardButton

local function drawBattleFastForwardButton(area)
  if not isBattleFastForwardButtonVisible(area) then
    if ui then ui._battleFastForwardButtonRect = nil end
    return
  end
  local uiAssets = loadedAssets and loadedAssets.ui
  local active = battlefield and battlefield.battleFastForward == true
  local baseImg = active and (uiAssets and uiAssets.fastForwardButtonActive) or (uiAssets and uiAssets.fastForwardButton)
  local img = baseImg
  do
    local ps = ui and ui._battleFastForwardPressState
    if ps and (ps.untilTime or 0) > love.timer.getTime() then
      if ps.wasActive then
        img = (uiAssets and uiAssets.fastForwardButtonActivePressed) or baseImg
      else
        img = (uiAssets and uiAssets.fastForwardButtonPressed) or baseImg
      end
    end
  end
  local rect = getBattleFastForwardButtonRect(area)
  if not (img and rect) then return end
  ui._battleFastForwardButtonRect = rect
  if isBattleFastForwardButtonEnabled(area) then
    love.graphics.setColor(1, 1, 1, 1)
  else
    love.graphics.setColor(1, 1, 1, 1)
  end
  love.graphics.draw(img, rect.x, rect.y, 0, rect.scale or 1, rect.scale or 1)

  -- Hover outline: match absorb-style button outline behavior.
  do
    local hovered = false
    if isBattleFastForwardButtonEnabled(area) and tooltip and tooltip.mouseX and tooltip.mouseY then
      hovered = hitTestBattleFastForwardButton(area, tooltip.mouseX, tooltip.mouseY)
    end
    if hovered and DrawFX and DrawFX.getBtnHoverOutlineShader then
      local sh = DrawFX.getBtnHoverOutlineShader()
      if sh then
        local iw, ih = img:getWidth(), img:getHeight()
        local scale = rect.scale or 1
        love.graphics.setShader(sh)
        sh:send('texelStep', { 1.0 / math.max(1, iw * scale), 1.0 / math.max(1, ih * scale) })
        sh:send('outlineColor', { 237 / 255, 230 / 255, 243 / 255, 1.0 })
        sh:send('threshold', 0.01)
        sh:send('radiusPx', 2.0)
        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.draw(img, rect.x, rect.y, 0, scale, scale)
        love.graphics.setShader()
      end
    end
  end

  love.graphics.setColor(1, 1, 1, 1)
end
_G.__slotDrawBattleFastForwardButton = drawBattleFastForwardButton

local function drawBattlefield(area)
  if _G.Render2 and _G.Render2.preDrawBattlefield then
    _G.Render2.preDrawBattlefield(area, battlefield)
  end
  local inGame = (phase == 'spin' or phase == 'prep' or phase == 'battle')
  local showJudgementHud = inGame and battlefield
  render.drawBattlefield(ui, area, battlefield, loadedAssets, showJudgementHud)

  if _G.Render2 and _G.Render2.postDrawBattlefield then
    _G.Render2.postDrawBattlefield()
  end
end

-- Main-menu settings overlay (separate from in-game pause overlay).
-- Uses the same layout values (ui.pauseOverlay) and the same sprites, but keeps its own state.
-- NOTE: these are globals to avoid Lua 5.1's 60-upvalue limit in large callback functions.
function ensureMenuSettingsOverlayState()
  if not ui then return nil end
  ui.menuSettingsOverlayState = ui.menuSettingsOverlayState or {}
  local st = ui.menuSettingsOverlayState
  local cfg = ui.pauseOverlay or {}
  local hiddenY = cfg.hiddenY or -((ui and ui.virtual and ui.virtual.H) or 128)
  if st.y == nil then st.y = hiddenY end
  if st.v == nil then st.v = 0 end
  if st.open == nil then st.open = false end
  if st.paperT == nil then st.paperT = 0 end
  if st.settingsScrollY == nil then st.settingsScrollY = 0 end
  if st.settingsScrollMax == nil then st.settingsScrollMax = 0 end
  if st.langDropdownOpen == nil then st.langDropdownOpen = false end
  ui.menuSettings = ui.menuSettings or {}
  do
    local ms = ui.menuSettings
    if ms.masterVolume == nil then ms.masterVolume = 1.0 end
    if ms.bgmVolume == nil then ms.bgmVolume = 1.0 end
    if ms.sfxVolume == nil then ms.sfxVolume = 1.0 end
    if ms.language == nil then ms.language = 'ko' end
    if ms.tutorialEnabled == nil then ms.tutorialEnabled = true end
    if ms.displayMode == nil then
      local fs = love.window and love.window.getFullscreen and love.window.getFullscreen() or false
      local _, _, flags = love.window and love.window.getMode and love.window.getMode()
      ms.displayMode = fs and 'fullscreen' or ((flags and flags.borderless) and 'borderless' or 'windowed')
    end
  end
  return st
end

local function openRestartConfirmModal(action, promptText)
  if not (ui and ui.virtual) then return end
  local uiAssets = loadedAssets and loadedAssets.ui
  local win = uiAssets and uiAssets.messageWindow
  local ih = (win and win:getHeight()) or 160
  local rc = (ui and ui.restartConfirm) or {}
  local cy = rc.centerY or math.floor(ui.virtual.H * (rc.centerFracY or 0.5) + 0.5)
  local boardOffY = rc.boardOffsetY or 0
  local targetY = math.floor(cy - ih * 0.5 + boardOffY + 0.5)
  ui._restartConfirm = {
    active = true,
    y = targetY,
    v = 0,
    targetY = targetY,
    rectYes = nil,
    rectNo = nil,
    action = action,
    prompt = promptText,
  }
end

local function resetSavedDataFromSettings()
  local defaultLanguage = detectInitialLanguage() or 'en'
  local defaultSettings = {
    displayMode = 'borderless',
    masterVolume = 1.0,
    sfxVolume = 1.0,
    bgmVolume = 1.0,
    language = defaultLanguage,
    tutorialEnabled = true,
  }

  ui = ui or {}
  ui.menuSettings = {
    displayMode = defaultSettings.displayMode,
    masterVolume = defaultSettings.masterVolume,
    sfxVolume = defaultSettings.sfxVolume,
    bgmVolume = defaultSettings.bgmVolume,
    language = defaultSettings.language,
    tutorialEnabled = defaultSettings.tutorialEnabled,
  }
  _G.currentGameLang = defaultSettings.language
  if love.audio and love.audio.setVolume then
    love.audio.setVolume(defaultSettings.masterVolume)
  end
  if displayModeTransition then
    displayModeTransition.active = false
    displayModeTransition.phase = 'idle'
    displayModeTransition.alpha = 0
  end
  if applyDisplayMode then applyDisplayMode(defaultSettings.displayMode) end
  if updateScreenScale then updateScreenScale() end

  if mainMenu and mainMenu.setOriginiteAmount then
    mainMenu.setOriginiteAmount(0)
  end
  if upgradeScene and upgradeScene.setUpgradeState then
    upgradeScene.setUpgradeState({})
  end

  local defaultUnlockedStages = { [1] = true, [2] = false, [3] = false, [4] = false, [5] = false }
  local defaultUnlockedDifficulties = {
    [1] = { [1] = true, [2] = false, [3] = false },
    [2] = { [1] = true, [2] = false, [3] = false },
    [3] = { [1] = true, [2] = false, [3] = false },
  }
  local defaultClearedDifficulties = {
    [1] = {},
    [2] = {},
    [3] = {},
  }

  if mainMenu and mainMenu.stageSelect then
    local st = mainMenu.stageSelect
    st.unlockedStages = defaultUnlockedStages
    st.newStages = {}
    st.unlockedDifficulties = defaultUnlockedDifficulties
    st.clearedDifficulties = defaultClearedDifficulties
  end

  OriginiteFirstReachedGates = {}

  local okSave, save = pcall(require, 'src.save')
  if not (okSave and save and save.save) then return false end

  local payload = {
    originite = 0,
    upgrades = {},
    unlockedStages = defaultUnlockedStages,
    unlockedDifficulties = defaultUnlockedDifficulties,
    newStages = {},
    clearedDifficulties = defaultClearedDifficulties,
    originiteFirstReachedGates = OriginiteFirstReachedGates,
    settings = defaultSettings,
  }
  local okCall, saved = pcall(save.save, payload)
  return okCall and saved == true
end

local function getMenuSettingsItems(context)
  local items = {}
  local currentLang = (ui and ui.menuSettings and ui.menuSettings.language) or 'ko'
  local fromPauseSettings = context == 'pause'

  -- Display mode (mutually exclusive)
  table.insert(items, {
    key = 'displayMode',
    label = lang.getText('settings_display_mode', currentLang),
    kind = 'radio',
    options = {
      { value = 'windowed',   label = lang.getText('settings_windowed', currentLang) },
      { value = 'borderless', label = lang.getText('settings_borderless', currentLang) },
      { value = 'fullscreen', label = lang.getText('settings_fullscreen', currentLang) },
    },
    get = function() return (ui and ui.menuSettings and ui.menuSettings.displayMode) or 'windowed' end,
    set = function(v)
      if not ui or not ui.menuSettings then return end
      if v ~= 'windowed' and v ~= 'fullscreen' and v ~= 'borderless' then return end
      -- Same mode, no-op.
      if ui.menuSettings.displayMode == v then return end

      -- Capture virtual mouse coords now so we can restore them after switch.
      local mx, my = love.mouse.getPosition()
      local vx, vy = 0, 0
      if toVirtual then
        vx, vy = toVirtual(mx, my)
      else
        vx = (mx - (screenOffsetX or 0)) / (screenScale or 1)
        vy = (my - (screenOffsetY or 0)) / (screenScale or 1)
      end

      -- Start a fade-to-black transition so the actual setFullscreen() call
      -- is hidden behind a black frame (prevents macOS screen tearing).
      displayModeTransition.active     = true
      displayModeTransition.phase      = 'fade_in'
      displayModeTransition.alpha      = 0
      displayModeTransition.t          = 0
      displayModeTransition.targetMode = v
      displayModeTransition.vx         = vx
      displayModeTransition.vy         = vy
    end
  })
  -- Audio
  table.insert(items, {
    key = 'bgmVolume',
    label = lang.getText('settings_bgm_volume', currentLang),
    kind = 'slider',
    min = 0,
    max = 1,
    step = 0.01,
    get = function() return (ui and ui.menuSettings and ui.menuSettings.bgmVolume) or 1.0 end,
    set = function(v)
      if not ui or not ui.menuSettings then return end
      v = tonumber(v) or 1.0
      if v < 0 then v = 0 elseif v > 1 then v = 1 end
      ui.menuSettings.bgmVolume = v
    end
  })
  table.insert(items, {
    key = 'sfxVolume',
    label = lang.getText('settings_sfx_volume', currentLang),
    kind = 'slider',
    min = 0,
    max = 1,
    step = 0.01,
    get = function() return (ui and ui.menuSettings and ui.menuSettings.sfxVolume) or 1.0 end,
    set = function(v)
      if not ui or not ui.menuSettings then return end
      v = tonumber(v) or 1.0
      if v < 0 then v = 0 elseif v > 1 then v = 1 end
      ui.menuSettings.sfxVolume = v
      -- Apply to known SFX sources if present
      local a = loadedAssets and loadedAssets.audio
      local gains = loadedAssets and loadedAssets.audioBaseGain
      if a then
        for k, src in pairs(a) do
          if type(src) == 'userdata' and src.setVolume then
            -- Use the stored base gain to maintain relative DB levels
            local bg = (gains and gains[k]) or 1.0
            src:setVolume(v * bg)
          end
        end
      end
    end
  })
  -- Language dropdown
  table.insert(items, {
    key = 'language',
    label = lang.getText('settings_language', currentLang),
    kind = 'dropdown',
    options = {
      { value = 'ko', label = lang.getText('settings_korean', 'ko'), fontLang = 'ko' },
      { value = 'en', label = lang.getText('settings_english', 'en'), fontLang = 'en' },
      { value = 'ja', label = lang.getText('settings_japanese', 'ja'), fontLang = 'ja' },
      { value = 'zh', label = lang.getText('settings_chinese', 'zh'), fontLang = 'zh' },
    },
    get = function() return (ui and ui.menuSettings and ui.menuSettings.language) or 'ko' end,
    set = function(v)
      if not ui or not ui.menuSettings then return end
      ui.menuSettings.language = v
      _G.currentGameLang = v
      if uiConfig and uiConfig.reloadLanguageFonts then
        uiConfig.reloadLanguageFonts(ui)
      end
      if Render2 and Render2.reloadLanguageFonts then
        Render2.reloadLanguageFonts(ui)
      end
      if upgradeScene and upgradeScene.reloadLanguageFonts then
        upgradeScene.reloadLanguageFonts(ui)
      end
      if mainMenu and mainMenu.reloadFonts then
        mainMenu.reloadFonts()
      end
    end
  })
  -- Tutorial toggle (enabled by default for new and legacy save files).
  table.insert(items, {
    key = 'tutorialEnabled',
    label = lang.getText('settings_tutorial', currentLang),
    kind = 'radio',
    options = {
      { value = true, label = lang.getText('settings_enabled', currentLang) },
      { value = false, label = lang.getText('settings_disabled', currentLang) },
    },
    get = function()
      return not (ui and ui.menuSettings and ui.menuSettings.tutorialEnabled == false)
    end,
    set = function(v)
      if not ui then return end
      ui.menuSettings = ui.menuSettings or {}
      ui.menuSettings.tutorialEnabled = v == true
    end
  })

  table.insert(items, {
    key = 'resetSaveData',
    kind = 'button',
    label = lang.getText('settings_reset_save_data', currentLang),
    disabled = fromPauseSettings,
    set = function()
      if fromPauseSettings then return end
      if mainMenu and mainMenu.openConfirm then
        mainMenu.openConfirm(ui, 'resetsave', lang.getText('settings_reset_save_data_prompt', currentLang))
      end
    end,
  })

  return items
end

local function computeOptionPaperContentRect(paperX, paperY, paperW, paperH, cfgOP)
  local c = (cfgOP and cfgOP.content) or {}
  local padX = tonumber(c.padX) or 72
  local padY = tonumber(c.padY) or 48
  local extraTop = tonumber(c.extraTop) or 16
  local offX = tonumber(c.offsetX) or 0
  local offY = tonumber(c.offsetY) or 0

  local widthAlign = tostring(c.widthAlign or 'center')
  local widthPx = tonumber(c.widthPx)
  local hasWidthPx = (widthPx ~= nil)

  local baseW = math.max(1, paperW - padX * 2)
  local contentW = baseW
  if hasWidthPx then
    if widthPx > 0 then
      contentW = widthPx
    elseif widthPx < 0 then
      contentW = baseW + widthPx
    end
  end
  contentW = math.max(1, math.min(contentW, paperW))

  local contentX
  if hasWidthPx and widthAlign == 'center' then
    contentX = paperX + math.floor((paperW - contentW) * 0.5 + 0.5) + offX
  else
    contentX = paperX + padX + offX
  end

  local contentY = paperY + padY + extraTop + offY
  local contentH = math.max(1, paperH - padY * 2 - extraTop)
  return contentX, contentY, contentW, contentH
end

local function computeMenuSettingsPaperRects(st, cfgAll, uiAssets)
  if not (st and cfgAll and uiAssets) then return nil end
  local img = uiAssets.optionPaperBackground
  local cfgOP = cfgAll.optionPaperBackground
  if not (img and cfgOP and cfgOP.enabled ~= false) then return nil end

  local hiddenY = cfgAll.hiddenY or -((ui and ui.virtual and ui.virtual.H) or 128)
  local oy = math.floor((st.y or hiddenY) + 0.5)

  local function easeOutCubic(p)
    return 1 - (1 - p) * (1 - p) * (1 - p)
  end

  local dropDelay = 0.08
  local dropDur = 0.45
  local tPaper = st.paperT or 0
  if tPaper < dropDelay then return nil end
  local p = math.min(1, (tPaper - dropDelay) / dropDur)
  local pe = easeOutCubic(p)
  local extraY = -40 * (1 - pe)

  local s = cfgOP.scale or 1.0
  local iw, ih = img:getWidth(), img:getHeight()
  local paperW = math.floor(iw * s + 0.5)
  local px = math.floor((ui.virtual.W - paperW) / 2)
  local py = math.floor((cfgOP.offsetY or 0) + 0.5)
  local paperX = px
  local paperY = math.floor(oy + py + extraY + 0.5)
  local paperH = math.floor(ih * s + 0.5)

  local contentX, contentY, contentW, contentH = computeOptionPaperContentRect(paperX, paperY, paperW, paperH, cfgOP)

  return {
    paper = { x = paperX, y = paperY, w = paperW, h = paperH, s = s },
    content = { x = contentX, y = contentY, w = contentW, h = contentH },
  }
end

function isMenuSettingsOverlayBlocking()
  local st = ui and ui.menuSettingsOverlayState
  local cfg = ui and ui.pauseOverlay
  if not st or not cfg then return false end
  local hiddenY = cfg.hiddenY or -((ui and ui.virtual and ui.virtual.H) or 128)
  local y = st.y or hiddenY
  local v = st.v or 0
  if st.open then return true end
  if math.abs(v) > 0.02 then return true end
  if math.abs(y - hiddenY) > ((cfg and cfg.snapEps) or 0.5) then return true end
  return false
end

function openMenuSettingsOverlay()
  local st = ensureMenuSettingsOverlayState()
  if not st then return end
  st.open = true
  st.paperT = 0
  st.settingsScrollY = 0
  st.draggingSettingsScrollbar = nil
  st.draggingSlider = nil
  st.langDropdownOpen = false
  playWoodDropSoundDelayed(0.20)
end

function closeMenuSettingsOverlay()
  local st = ensureMenuSettingsOverlayState()
  if not st then return end
  if st.open then
    playWoodUpSound()
  end
  st.open = false
end

function getSettingsScrollbarGeometry(cx, cy, cw, ch, st)
  if not st then return nil end
  local maxY = st.settingsScrollMax or 0
  local trackW = 5
  local trackX = math.floor(cx + cw - 8 + 0.5)
  local trackY = math.floor(cy + 6 + 0.5)
  local trackH = math.max(1, math.floor(ch - 12 + 0.5))
  local viewH = math.max(1, ch)
  local totalH = viewH + maxY
  local thumbH = math.max(16, math.floor(trackH * (viewH / math.max(1, totalH)) + 0.5))
  thumbH = math.min(trackH, thumbH)
  local travel = math.max(0, trackH - thumbH)
  local scrollY = math.max(0, math.min(maxY, st.settingsScrollY or 0))
  local thumbY = trackY
  if maxY > 0 and travel > 0 then
    thumbY = math.floor(trackY + (scrollY / maxY) * travel + 0.5)
  end
  return {
    trackX = trackX,
    trackY = trackY,
    trackW = trackW,
    trackH = trackH,
    thumbX = trackX - 1,
    thumbY = thumbY,
    thumbW = trackW + 2,
    thumbH = thumbH,
  }
end

local function getSettingsListViewport(cx, cy, cw, ch)
  local viewH = math.min(ch, 108)
  local nudgeX = 3
  return cx + nudgeX, cy, cw, viewH
end

local function getSettingsItemsTotalHeight(items, st)
  local rowH = 26
  local totalH = #(items or {}) * rowH
  return totalH
end

local function scrollSettingsState(st, dy, step)
  if not st or not dy or dy == 0 then return false end
  local maxY = st.settingsScrollMax or 0
  if maxY <= 0 then return true end
  st.settingsScrollY = (st.settingsScrollY or 0) + (-dy) * (step or 24)
  if st.settingsScrollY < 0 then st.settingsScrollY = 0 end
  if st.settingsScrollY > maxY then st.settingsScrollY = maxY end
  return true
end

local function beginSettingsScrollbarDrag(st, cx, cy, cw, ch, vx, vy)
  local geom = getSettingsScrollbarGeometry(cx, cy, cw, ch, st)
  if not geom then return false end
  if (st.settingsScrollMax or 0) <= 0 then return false end

  local hitPad = 5
  local inTrack = vx >= (geom.trackX - hitPad) and vx <= (geom.trackX + geom.trackW + hitPad)
      and vy >= geom.trackY and vy <= (geom.trackY + geom.trackH)
  if not inTrack then return false end

  local onThumb = vx >= (geom.thumbX - hitPad) and vx <= (geom.thumbX + geom.thumbW + hitPad)
      and vy >= geom.thumbY and vy <= (geom.thumbY + geom.thumbH)
  local grabY = onThumb and (vy - geom.thumbY) or (geom.thumbH * 0.5)
  st.draggingSettingsScrollbar = { grabY = grabY }

  if not onThumb then
    local maxY = st.settingsScrollMax or 0
    local travel = math.max(1, geom.trackH - geom.thumbH)
    local thumbY = vy - grabY
    local t = (thumbY - geom.trackY) / travel
    t = math.max(0, math.min(1, t))
    st.settingsScrollY = t * maxY
  end

  return true
end

function updateSettingsDrag(st, rects)
  if st and st.draggingSettingsScrollbar then
    if not love.mouse.isDown(1) then
      st.draggingSettingsScrollbar = nil
      return
    end

    if not rects then return end
    local drag = st.draggingSettingsScrollbar
    local cx, cy, cw, ch = rects.content.x, rects.content.y, rects.content.w, rects.content.h
    local geom = getSettingsScrollbarGeometry(cx, cy, cw, ch, st)
    if not geom then
      st.draggingSettingsScrollbar = nil
      return
    end

    local mx, my = love.mouse.getPosition()
    local _, vy = toVirtual(mx, my)
    local maxY = st.settingsScrollMax or 0
    local travel = math.max(1, geom.trackH - geom.thumbH)
    local thumbY = vy - (drag.grabY or geom.thumbH * 0.5)
    local t = (thumbY - geom.trackY) / travel
    t = math.max(0, math.min(1, t))
    st.settingsScrollY = t * maxY
    return
  end

  if not st or not st.draggingSlider then return end
  if not love.mouse.isDown(1) then
    st.draggingSlider = nil
    return
  end

  local drag = st.draggingSlider
  local item = (type(drag) == 'table' and drag.item) or drag
  if type(item) ~= 'table' then
    st.draggingSlider = nil
    return
  end
  local grabDx = (type(drag) == 'table' and drag.grabDx) or 0
  if not rects then return end

  local cx, cy, cw, ch = rects.content.x, rects.content.y, rects.content.w, rects.content.h
  local mx, my = love.mouse.getPosition()
  local vx, vy = toVirtual(mx, my)

  -- We need to find the slider's barX again.
  -- This is a bit inefficient but safe. We iterate to find the item's row.
  local items = getMenuSettingsItems()
  local rowH = 26
  local scrollY = st.settingsScrollY or 0
  local yCursor = 0

  local targetKey = item.key or (type(drag) == 'table' and drag.key) or nil
  for _, it in ipairs(items) do
    if targetKey and it.key == targetKey then
      -- Found it
      local rowY = cy + yCursor - scrollY
      local barW = (type(drag) == 'table' and drag.barW) or 100
      local handleW = (type(drag) == 'table' and drag.handleW) or 8
      local barX = (type(drag) == 'table' and drag.barX) or (cx + cw - barW - 10)
      barX = math.floor(barX + 0.5)
      local desiredCenterX = vx - (grabDx or 0)
      local t = (desiredCenterX - (barX + handleW / 2)) / math.max(1, barW - handleW)
      t = math.max(0, math.min(1, t))
      item.set(t)
      break
    end
    yCursor = yCursor + rowH

  end
end

function updateMenuSettingsOverlay(dt)
  local st = ensureMenuSettingsOverlayState()
  local cfg = ui and ui.pauseOverlay
  if not st or not cfg then return end
  local hiddenY = cfg.hiddenY or -((ui and ui.virtual and ui.virtual.H) or 128)
  local visibleY = cfg.visibleY or 0
  local target = (st.open and visibleY) or hiddenY
  local k = (cfg.spring and cfg.spring.k) or 90
  local d = (cfg.spring and cfg.spring.damping) or 12
  local maxV = (cfg.spring and cfg.spring.maxVel) or 2000
  local y = st.y or hiddenY
  local v = st.v or 0
  local a = (target - y) * k - d * v
  v = v + a * (dt or 0)
  if maxV and maxV > 0 then
    if v > maxV then v = maxV elseif v < -maxV then v = -maxV end
  end
  y = y + v * (dt or 0)
  local eps = (cfg and cfg.snapEps) or 0.5
  if math.abs(v) < 0.02 and math.abs(target - y) < eps then
    y = target
    v = 0
  end
  st.y = y
  st.v = v

  -- Settings paper/background drop-in timing (mirror in-game settings drop)
  if st.open then
    st.paperT = (st.paperT or 0) + (dt or 0)
  end

  -- Clamp scroll range for settings list
  do
    local uiAssets = loadedAssets and loadedAssets.ui
    local rects = computeMenuSettingsPaperRects(st, cfg, uiAssets)
    if rects and st.open == true then
      local vx, vy, vw, vh = getSettingsListViewport(rects.content.x, rects.content.y, rects.content.w, rects.content.h)
      updateSettingsDrag(st, { content = { x = vx, y = vy, w = vw, h = vh } })
      local items = getMenuSettingsItems()
      local totalH = getSettingsItemsTotalHeight(items, st)
      st.settingsScrollMax = math.max(0, totalH - vh)
      if st.settingsScrollY < 0 then st.settingsScrollY = 0 end
      if st.settingsScrollY > st.settingsScrollMax then st.settingsScrollY = st.settingsScrollMax end
    else
      st.settingsScrollMax = 0
      if st.settingsScrollY < 0 then st.settingsScrollY = 0 end
    end
  end

  -- Hover detection for top rope buttons (menu settings overlay)
  do
    st.buttonRopeDrop = st.buttonRopeDrop or {}
    st.menuButtonsHovered = st.menuButtonsHovered or { back = false, option = false }
    local prevBack = st.menuButtonsHovered.back
    local prevOption = st.menuButtonsHovered.option
    st.menuButtonsHovered.back = false
    st.menuButtonsHovered.option = false

    local uiAssets = loadedAssets and loadedAssets.ui
    local ropesCfg = cfg.buttonRopes or {}
    local positions = ropesCfg.positions or {}
    -- Use the two left-most rope positions (matches in-game mapping style)
    local order = {}
    do
      local offXTmp = math.floor((ropesCfg.offsetX or 0) + 0.5)
      for i, p in ipairs(positions) do
        local x = math.floor((p.x or 0) + offXTmp + 0.5)
        table.insert(order, { idx = i, x = x })
      end
      table.sort(order, function(a, b) return a.x < b.x end)
    end
    local idx1 = order[1] and order[1].idx or nil
    local idx2 = order[2] and order[2].idx or nil
    local p1 = idx1 and positions[idx1] or nil
    local p2 = idx2 and positions[idx2] or nil
    if uiAssets and p1 and p2 and st.open == true then
      local mx, my = love.mouse.getPosition()
      local vx, vy = toVirtual(mx, my)

      local function ropeOsc(i)
        local m = ropesCfg.motion or {}
        if m.enabled == false then return 0 end
        local amp = tonumber(m.amplitudePx) or 0
        local period = tonumber(m.periodSec) or 0
        if amp == 0 or period == 0 then return 0 end
        local step = tonumber(m.phaseStep) or 0
        local base = tonumber(m.basePhase) or 0
        local t = (love.timer and love.timer.getTime and love.timer.getTime()) or 0
        local phase = base + (i or 1) * step
        return amp * math.sin((t / period) * (2 * math.pi) + phase)
      end

      local function alphaHit(img, idata, x, y, s)
        if not img then return false end
        s = s or 1
        local iw, ih = img:getWidth(), img:getHeight()
        if vx < x or vx >= x + iw * s or vy < y or vy >= y + ih * s then return false end
        if not idata then return true end
        local lx = math.floor((vx - x) / s)
        local ly = math.floor((vy - y) / s)
        if lx < 0 or ly < 0 or lx >= iw or ly >= ih then return false end
        local _, _, _, a = idata:getPixel(lx, ly)
        return (a or 0) > 0.05
      end

      local offX = math.floor((ropesCfg.offsetX or 0) + 0.5)
      local offY = math.floor((ropesCfg.offsetY or 0) + 0.5)
      local ropeS = ropesCfg.scale or 1.0

      local cfgBack = cfg.playButtonDark or { offsetX = 22, offsetY = 20, scale = 1.0, hoverDropPx = 6 }
      local cfgOpt = cfg.optionButtonDark or { offsetX = 22, offsetY = 20, scale = 1.0, hoverDropPx = 6 }

      local function centeredDrawX(baseX, img, s, alignCenterX)
        if not alignCenterX then return baseX end
        local iw = img and img:getWidth() or 0
        return math.floor(baseX - (iw * (s or 1)) * 0.5 + 0.5)
      end

      local function computeHover(which, ropeIdx, p, btnCfg, img, idata)
        local drop = st.buttonRopeDrop[ropeIdx] or 0
        local rx = math.floor((p.x or 0) + offX + 0.5)
        local ry = math.floor((p.y or 0) + offY + (st.y or 0) + ropeOsc(ropeIdx) + drop + 0.5)
        local baseX = math.floor(rx + (btnCfg.offsetX or 0) + 0.5)
        local by = math.floor(ry + (btnCfg.offsetY or 0) + 0.5)
        local bs = btnCfg.scale or 1.0
        local bx = centeredDrawX(baseX, img, bs, btnCfg.alignCenterX)
        if alphaHit(img, idata, bx, by, bs) then
          st.menuButtonsHovered[which] = true
          return true
        end
        return false
      end

      local imgBack = uiAssets.pauseBackButtonDark or uiAssets.pauseBackButton
      local idBack = uiAssets.pauseBackButtonDarkData or uiAssets.pauseBackButtonData
      -- Hit-test against the bright option image for correct geometry
      local imgOpt = uiAssets.optionButton
      local idOpt = uiAssets.optionButtonData

      local backHovered = computeHover('back', idx1, p1, cfgBack, imgBack, idBack)
      local optHovered = computeHover('option', idx2, p2, cfgOpt, imgOpt, idOpt)

      if (backHovered and not prevBack) or (optHovered and not prevOption) then
        playButtonHoverSound()
      end

      local function updateDrop(i, hovered, btnCfg)
        local target = (hovered and (btnCfg.hoverDropPx or 6)) or 0
        local cur = st.buttonRopeDrop[i] or 0
        local speed = 18
        local a = math.min(1, (dt or 0) * speed)
        st.buttonRopeDrop[i] = cur + (target - cur) * a
      end

      updateDrop(idx1, backHovered, cfgBack)
      updateDrop(idx2, optHovered, cfgOpt)
    else
      -- Ease rope drops back to 0 when not open
      for i = 1, #positions do
        local cur = st.buttonRopeDrop[i] or 0
        local a = math.min(1, (dt or 0) * 18)
        st.buttonRopeDrop[i] = cur + (0 - cur) * a
      end
    end
  end
end

local function drawSettingsScrollbar(cx, cy, cw, ch, st)
  local geom = getSettingsScrollbarGeometry(cx, cy, cw, ch, st)
  if not geom then return end

  love.graphics.setColor(50 / 255, 43 / 255, 56 / 255, 0.40)
  love.graphics.rectangle('fill', geom.trackX, geom.trackY, geom.trackW, geom.trackH)

  love.graphics.setColor(184 / 255, 173 / 255, 131 / 255, 0.95)
  love.graphics.rectangle('fill', geom.thumbX + 1, geom.thumbY, geom.thumbW - 2, geom.thumbH)
  love.graphics.rectangle('fill', geom.thumbX, geom.thumbY + 1, geom.thumbW, geom.thumbH - 2)

  love.graphics.setColor(58 / 255, 49 / 255, 66 / 255, 0.98)
  love.graphics.rectangle('fill', geom.thumbX + 1, geom.thumbY, geom.thumbW - 2, 1)
  love.graphics.rectangle('fill', geom.thumbX + 1, geom.thumbY + geom.thumbH - 1, geom.thumbW - 2, 1)
  love.graphics.rectangle('fill', geom.thumbX, geom.thumbY + 1, 1, geom.thumbH - 2)
  love.graphics.rectangle('fill', geom.thumbX + geom.thumbW - 1, geom.thumbY + 1, 1, geom.thumbH - 2)

  if geom.thumbH >= 14 then
    local gripW = math.max(3, geom.thumbW - 4)
    local gripX = math.floor(geom.thumbX + (geom.thumbW - gripW) * 0.5 + 0.5)
    local gripY = math.floor(geom.thumbY + geom.thumbH * 0.5 - 2 + 0.5)
    love.graphics.setColor(91 / 255, 74 / 255, 95 / 255, 0.95)
    love.graphics.rectangle('fill', gripX, gripY, gripW, 1)
    love.graphics.rectangle('fill', gripX, gripY + 4, gripW, 1)
  end
end

local settingsLanguageOptionFonts = {}
local function getSettingsLanguageOptionFont(langCode, fallbackFont)
  langCode = tostring(langCode or '')
  if langCode == '' then return fallbackFont end
  if langCode == (_G.currentGameLang or 'ko') and langCode ~= 'zh' then return fallbackFont end
  local cached = settingsLanguageOptionFonts[langCode]
  if cached ~= nil then
    return cached or fallbackFont
  end

  local path
  if langCode == 'zh' then
    path = 'src/data/font/Chinese/arkpixel10.ttf'
  else
    local okResolver, FontResolver = pcall(require, 'src.data.font_resolver')
    if not (okResolver and FontResolver and FontResolver.resolve) then
      settingsLanguageOptionFonts[langCode] = false
      return fallbackFont
    end
    path = FontResolver.resolve('src/data/font/Galmuri9W.fnt', langCode)
  end
  if type(path) ~= 'string' or path == '' or not love.filesystem.getInfo(path) then
    settingsLanguageOptionFonts[langCode] = false
    return fallbackFont
  end

  local okFont, loaded
  local lower = path:lower()
  if lower:match('%.ttf$') or lower:match('%.otf$') then
    okFont, loaded = pcall(love.graphics.newFont, path, 10, 'normal')
  else
    okFont, loaded = pcall(love.graphics.newFont, path)
  end
  if okFont and loaded then
    loaded:setFilter('nearest', 'nearest')
    settingsLanguageOptionFonts[langCode] = loaded
    return loaded
  end

  settingsLanguageOptionFonts[langCode] = false
  return fallbackFont
end

local function drawSettingsWidgets(cx, cy, cw, ch, scrollY, items, st)
  local fullCW = cw
  local hasScrollbar = st ~= nil
  if hasScrollbar then
    cw = math.max(1, cw - 20)
  end

  love.graphics.stencil(function()
    love.graphics.rectangle('fill', cx, cy, cw, ch)
  end, 'replace', 1)
  love.graphics.setStencilTest('greater', 0)

  love.graphics.setLineWidth(1)
  local rowH = 26
  local yCursor = 0
  local fontPrev = love.graphics.getFont()
  local font = (ui and ui.font) or fontPrev
  if font then love.graphics.setFont(font) end
  local fontH = (font and font.getHeight and font:getHeight()) or 12

  local function drawText(text, x, y)
    love.graphics.setColor(0, 0, 0, 0.92)
    love.graphics.print(text, x, y)
  end

  local function drawLanguageText(text, langCode, x, y)
    local prev = love.graphics.getFont()
    local langFont = getSettingsLanguageOptionFont(langCode, font)
    if langFont then love.graphics.setFont(langFont) end
    love.graphics.setColor(0, 0, 0, 0.92)
    love.graphics.print(text, x, y)
    if prev then love.graphics.setFont(prev) end
  end

  local function languageFontHeight(langCode)
    local langFont = getSettingsLanguageOptionFont(langCode, font)
    return (langFont and langFont.getHeight and langFont:getHeight()) or fontH
  end

  local function drawBox(x, y, w, h)
    -- Fill color: #bbb799
    love.graphics.setColor(187 / 255, 183 / 255, 153 / 255, 1.0)
    -- Multi-rectangle fill to skip corner pixels
    love.graphics.rectangle('fill', x + 1, y, w - 2, h)
    love.graphics.rectangle('fill', x, y + 1, w, h - 2)

    -- Border color: #3e3546
    love.graphics.setColor(62 / 255, 53 / 255, 70 / 255, 1.0)
    -- Draw lines manually to skip corners
    love.graphics.rectangle('fill', x + 1, y, w - 2, 1)         -- Top
    love.graphics.rectangle('fill', x + 1, y + h - 1, w - 2, 1) -- Bottom
    love.graphics.rectangle('fill', x, y + 1, 1, h - 2)         -- Left
    love.graphics.rectangle('fill', x + w - 1, y + 1, 1, h - 2) -- Right
  end

  local function drawSlider(x, y, w, h, t)
    t = math.max(0, math.min(1, t or 0))
    local sw = 8 -- target handle width for centering
    local kx = math.floor(x + t * (w - sw) + 0.5)
    local barThickness = 2
    local barY = y + h / 2 - barThickness / 2

    -- Track color: #a29e85
    love.graphics.setColor(162 / 255, 158 / 255, 133 / 255, 1.0)
    love.graphics.rectangle('fill', x, barY, w, barThickness)

    -- Draw handle (square without corner pixels)
    local handleW = sw
    local handleH = h + 4
    local hx, hy = kx, y - 2

    -- Handle Fill: #eee9c3
    love.graphics.setColor(238 / 255, 233 / 255, 195 / 255, 1.0)
    love.graphics.rectangle('fill', hx + 1, hy, handleW - 2, handleH)
    love.graphics.rectangle('fill', hx, hy + 1, handleW, handleH - 2)

    -- Handle Border: #3e3546
    love.graphics.setColor(62 / 255, 53 / 255, 70 / 255, 1.0)
    love.graphics.rectangle('fill', hx + 1, hy, handleW - 2, 1)               -- Top
    love.graphics.rectangle('fill', hx + 1, hy + handleH - 1, handleW - 2, 1) -- Bottom
    love.graphics.rectangle('fill', hx, hy + 1, 1, handleH - 2)               -- Left
    love.graphics.rectangle('fill', hx + handleW - 1, hy + 1, 1, handleH - 2) -- Right
  end

  local function drawRadio(x, y, label, selected)
    local boxSize = math.min(12, rowH - 8)
    if boxSize < 6 then boxSize = 6 end
    local by = y + math.floor((fontH - boxSize) * 0.5 + 0.5) + 1

    -- Outline box (uses the updated drawBox for corner-free rendering)
    drawBox(x, by, boxSize, boxSize)

    -- Filled inner square when selected
    if selected then
      local inset = 3
      local inner = math.max(2, boxSize - inset * 2)
      -- Selected inner color: #3e3546
      love.graphics.setColor(62 / 255, 53 / 255, 70 / 255, 1.0)
      love.graphics.rectangle('fill', x + inset, by + inset, inner, inner)
    end
    drawText(tostring(label or ''), x + boxSize + 6, y)
  end

  local function drawDropdown(x, y, w, h, label, labelLang)
    -- Fill color: #eee9c3 (Match slider handle interior)
    love.graphics.setColor(238 / 255, 233 / 255, 195 / 255, 1.0)
    love.graphics.rectangle('fill', x + 1, y, w - 2, h)
    love.graphics.rectangle('fill', x, y + 1, w, h - 2)

    -- Border color: #3e3546
    love.graphics.setColor(62 / 255, 53 / 255, 70 / 255, 1.0)
    love.graphics.rectangle('fill', x + 1, y, w - 2, 1)         -- Top
    love.graphics.rectangle('fill', x + 1, y + h - 1, w - 2, 1) -- Bottom
    love.graphics.rectangle('fill', x, y + 1, 1, h - 2)         -- Left
    love.graphics.rectangle('fill', x + w - 1, y + 1, 1, h - 2) -- Right

    local labelH = labelLang and languageFontHeight(labelLang) or fontH
    local ty = y + math.floor((h - labelH) * 0.5 + 0.5)
    -- Font baseline makes these look slightly low; nudge up.
    if labelLang then
      drawLanguageText(label, labelLang, x + 8, ty - 1)
    else
      drawText(label, x + 8, ty - 1)
    end
    local arrowY = y + math.floor((h - fontH) * 0.5 + 0.5)
    drawText('v', x + w - 12, arrowY - 2)
  end

  for _, item in ipairs(items) do
    local y = math.floor(cy + yCursor - scrollY + 0.5)
    local itemLabel = item.label
    if type(itemLabel) == 'function' then
      itemLabel = itemLabel()
    end
    itemLabel = tostring(itemLabel or '')
    if y + rowH >= cy and y <= cy + ch then
      local rowY = y
      local textY = rowY + math.floor((rowH - fontH) * 0.5 + 0.5)
      if item.kind ~= 'button' then
        drawText(itemLabel, cx, textY)
      end

      -- Align all right-side controls based on the *volume control block* center.
      -- (The slider is visually paired with the percentage label; using the bar-only center shifts things right.)
      local rightPad = 10
      local sliderBarW = 100
      local sliderBarX = math.floor((cx + cw - sliderBarW - rightPad) + 0.5)
      local pctLabelOffsetX = 36 -- matches the drawText('%') placement: barX - 36
      local blockLeftX = sliderBarX - pctLabelOffsetX
      local blockRightX = sliderBarX + sliderBarW
      local controlsCenterX = (blockLeftX + blockRightX) * 0.5

      -- Use a fixed right-column width for radio controls.
      local controlW = 140
      local rightX = math.floor(controlsCenterX - controlW * 0.5 + 0.5)
      local radioNudgeX = 6
      local radioX = rightX + radioNudgeX

      if item.kind == 'radio' and item.options then
        local cur = nil
        if item.get then cur = item.get() end
        local label = item.options[1] and item.options[1].label or ''
        for _, opt in ipairs(item.options) do
          if opt.value == cur then
            label = opt.label
          end
        end
        local arrowW = 14
        local valueW = 112
        local arrowY = textY - 1
        local leftX = math.floor(controlsCenterX - (arrowW + valueW + arrowW) * 0.5 + 0.5)
        local valueX = leftX + arrowW
        local rightArrowX = valueX + valueW
        drawText('<', leftX + 4, arrowY)
        local tw = font:getWidth(tostring(label))
        drawText(tostring(label), valueX + math.floor((valueW - tw) * 0.5 + 0.5), textY)
        drawText('>', rightArrowX + 4, arrowY)
      elseif item.kind == 'slider' then
        local v = item.get and item.get() or 0
        local barW = sliderBarW
        local barH = 10
        local barX = sliderBarX
        local barY = rowY + math.floor((rowH - barH) * 0.5 + 0.5)
        drawSlider(barX, barY, barW, barH, v)
        drawText(string.format('%d%%', math.floor((v or 0) * 100 + 0.5)), barX - 36, textY)
      elseif item.kind == 'dropdown' and item.options then
        local cur = item.get and item.get() or 'ko'
        local labelLang = item.options[1] and (item.options[1].fontLang or item.options[1].value) or nil
        local label = item.options[1] and item.options[1].label or '한국어'
        for _, opt in ipairs(item.options) do
          if opt.value == cur then
            label = opt.label
            labelLang = opt.fontLang or opt.value
          end
        end
        local boxW = 120
        local boxH = rowH - 8
        local boxX = math.floor(controlsCenterX - boxW * 0.5 + 0.5)
        local boxY = rowY + 4
        drawDropdown(boxX, boxY, boxW, boxH, label, labelLang)
      elseif item.kind == 'button' then
        local boxW = math.min(cw - 4, 170)
        local boxH = rowH - 8
        local boxX = math.floor(cx + (cw - boxW) * 0.5 + 0.5)
        local boxY = rowY + 4
        if item.disabled then
          love.graphics.setColor(173 / 255, 169 / 255, 145 / 255, 0.85)
          love.graphics.rectangle('fill', boxX + 1, boxY, boxW - 2, boxH)
          love.graphics.rectangle('fill', boxX, boxY + 1, boxW, boxH - 2)
          love.graphics.setColor(122 / 255, 116 / 255, 104 / 255, 0.95)
          love.graphics.rectangle('fill', boxX + 1, boxY, boxW - 2, 1)
          love.graphics.rectangle('fill', boxX + 1, boxY + boxH - 1, boxW - 2, 1)
          love.graphics.rectangle('fill', boxX, boxY + 1, 1, boxH - 2)
          love.graphics.rectangle('fill', boxX + boxW - 1, boxY + 1, 1, boxH - 2)
        else
          drawBox(boxX, boxY, boxW, boxH)
        end
        local tw = font:getWidth(itemLabel)
        local tx = boxX + math.floor((boxW - tw) * 0.5 + 0.5)
        local ty = boxY + math.floor((boxH - fontH) * 0.5 + 0.5) - 1
        if item.disabled then
          love.graphics.setColor(86 / 255, 82 / 255, 76 / 255, 0.78)
        else
          love.graphics.setColor(163 / 255, 58 / 255, 58 / 255, 1.0)
        end
        love.graphics.print(itemLabel, tx, ty)
      end
    end
    yCursor = yCursor + rowH
  end

  love.graphics.setStencilTest()

  -- Draw dropdown list on top if open
  if st and st.langDropdownOpen then
    -- Re-iterate to find the dropdown item and draw its options
    yCursor = 0
    for _, item in ipairs(items) do
      if item.kind == 'dropdown' and item.options then
        local y = math.floor(cy + yCursor - scrollY + 0.5)
        if y + rowH >= cy and y <= cy + ch then
          local boxW = 120
          local rightPad = 10
          local sliderBarW = 100
          local sliderBarX = math.floor((cx + cw - sliderBarW - rightPad) + 0.5)
          local pctLabelOffsetX = 36
          local blockLeftX = sliderBarX - pctLabelOffsetX
          local blockRightX = sliderBarX + sliderBarW
          local controlsCenterX = (blockLeftX + blockRightX) * 0.5
          local boxX = math.floor(controlsCenterX - boxW * 0.5 + 0.5)
          local boxY = y + 4 + (rowH - 8) -- below the box

          -- Draw options
          for i, opt in ipairs(item.options) do
            local optY = boxY + (i - 1) * rowH

            -- Handle color: #eee9c3 (same as slider handle interior)
            love.graphics.setColor(238 / 255, 233 / 255, 195 / 255, 1.0)
            love.graphics.rectangle('fill', boxX + 1, optY, boxW - 2, rowH)
            love.graphics.rectangle('fill', boxX, optY + 1, boxW, rowH - 2)

            -- Border color: #3e3546
            love.graphics.setColor(62 / 255, 53 / 255, 70 / 255, 1.0)
            -- Draw lines manually to skip corners
            love.graphics.rectangle('fill', boxX + 1, optY, boxW - 2, 1)            -- Top
            love.graphics.rectangle('fill', boxX + 1, optY + rowH - 1, boxW - 2, 1) -- Bottom
            love.graphics.rectangle('fill', boxX, optY + 1, 1, rowH - 2)            -- Left
            love.graphics.rectangle('fill', boxX + boxW - 1, optY + 1, 1, rowH - 2) -- Right

            -- Match dropdown box baseline nudge so top/bottom padding looks even.
            local optLang = opt.fontLang or opt.value
            local optFontH = languageFontHeight(optLang)
            drawLanguageText(opt.label, optLang, boxX + 8, optY + math.floor((rowH - optFontH) * 0.5 + 0.5) - 1)
          end

          -- Keep the dropdown side borders continuous across item seams.
          love.graphics.setColor(62 / 255, 53 / 255, 70 / 255, 1.0)
          local listH = #item.options * rowH
          love.graphics.rectangle('fill', boxX, boxY, 1, listH)
          love.graphics.rectangle('fill', boxX + boxW - 1, boxY, 1, listH)
        end
      end
      yCursor = yCursor + rowH
    end
  end

  if fontPrev then love.graphics.setFont(fontPrev) end
  if hasScrollbar then
    drawSettingsScrollbar(cx, cy, fullCW, ch, st)
  end
end

local function handleSettingsWidgetsClick(vx, vy, cx, cy, cw, ch, scrollY, items, st)
  if st then
    cw = math.max(1, cw - 20)
  end

  local rowH = 26
  local yCursor = 0

  local function hitRow(y0, h)
    local localY = (vy - cy) + scrollY
    return localY >= y0 and localY < (y0 + h)
  end

  for _, item in ipairs(items) do
    if hitRow(yCursor, rowH) then
      -- Align all right-side controls based on the *volume control block* center.
      local rightPad = 10
      local sliderBarW = 100
      local sliderBarX = math.floor((cx + cw - sliderBarW - rightPad) + 0.5)
      local pctLabelOffsetX = 36
      local blockLeftX = sliderBarX - pctLabelOffsetX
      local blockRightX = sliderBarX + sliderBarW
      local controlsCenterX = (blockLeftX + blockRightX) * 0.5

      -- Use a fixed right-column width for radio controls.
      local controlW = 140
      local rightX = math.floor(controlsCenterX - controlW * 0.5 + 0.5)
      local radioNudgeX = 6
      local radioX = rightX + radioNudgeX

      if item.kind == 'radio' and item.options and item.set then
        local cur = nil
        if item.get then cur = item.get() end
        local curIdx = 1
        for idx, opt in ipairs(item.options) do
          if opt.value == cur then
            curIdx = idx
            break
          end
        end
        local rowY = cy + yCursor - scrollY
        local arrowW = 14
        local valueW = 112
        local leftX = math.floor(controlsCenterX - (arrowW + valueW + arrowW) * 0.5 + 0.5)
        local valueX = leftX + arrowW
        local rightArrowX = valueX + valueW
        local function setIndex(idx)
          local n = #item.options
          if n <= 0 then return end
          while idx < 1 do idx = idx + n end
          while idx > n do idx = idx - n end
          item.set(item.options[idx].value)
        end
        if vy >= rowY and vy <= (rowY + rowH) and vx >= leftX and vx <= (leftX + arrowW) then
          setIndex(curIdx - 1)
          playButtonClickSound()
          return true
        end
        if vy >= rowY and vy <= (rowY + rowH) and vx >= rightArrowX and vx <= (rightArrowX + arrowW) then
          setIndex(curIdx + 1)
          playButtonClickSound()
          return true
        end
        if vy >= rowY and vy <= (rowY + rowH) and vx >= valueX and vx <= (valueX + valueW) then
          setIndex(curIdx + 1)
          playButtonClickSound()
          return true
        end
      elseif item.kind == 'slider' and item.set and item.get then
        local rowY = cy + yCursor - scrollY
        local barW = 100
        local handleW = 8
        local barH = 10
        local barX = math.floor((cx + cw - barW - 10) + 0.5)
        local barY = rowY + math.floor((rowH - barH) * 0.5 + 0.5)
        if vx >= barX and vx <= (barX + barW) and vy >= barY - 6 and vy <= (barY + barH + 6) then
          local cur = item.get() or 0
          cur = math.max(0, math.min(1, cur))
          -- Match draw rounding so hit-testing aligns with rendered knob position.
          local handleLeft = math.floor(barX + cur * (barW - handleW) + 0.5)
          -- Expand knob hit box to match the click tolerance used for the slider.
          local handleTop = barY - 6
          local handleH = barH + 12
          local handleCenterX = handleLeft + handleW / 2

          -- If the click starts on the knob, do NOT change the value on mousepress.
          -- Just start dragging while preserving the exact grab offset.
          if vx >= handleLeft and vx <= (handleLeft + handleW) and vy >= handleTop and vy <= (handleTop + handleH) then
            local grabDx = vx - handleCenterX
            st.draggingSlider = {
              key = item.key,
              item = item,
              grabDx = grabDx,
              barX = barX,
              barW = barW,
              handleW =
                  handleW
            }
            playButtonClickSound()
            return true
          end

          -- Track click: jump immediately to the clicked position, then start dragging.
          do
            local grabDx = 0
            local desiredCenterX = vx - grabDx
            local t = (desiredCenterX - (barX + handleW / 2)) / math.max(1, barW - handleW)
            t = math.max(0, math.min(1, t))
            item.set(t)
            st.draggingSlider = { key = item.key, item = item, grabDx = 0, barX = barX, barW = barW, handleW = handleW }
            playButtonClickSound()
            return true
          end
        end
      elseif item.kind == 'dropdown' and item.options and item.set then
        -- Toggle open/close when clicking the dropdown box
        local rowY = cy + yCursor - scrollY
        local boxW = 120
        local boxX = math.floor(controlsCenterX - boxW * 0.5 + 0.5)
        local boxY = rowY + 4
        local boxH = rowH - 8
        if vx >= boxX and vx <= (boxX + boxW) and vy >= boxY and vy <= (boxY + boxH) then
          st.langDropdownOpen = not (st.langDropdownOpen == true)
          playButtonClickSound()
          return true
        end
      elseif item.kind == 'button' and item.set then
        local rowY = cy + yCursor - scrollY
        local boxW = math.min(cw - 4, 170)
        local boxH = rowH - 8
        local boxX = math.floor(cx + (cw - boxW) * 0.5 + 0.5)
        local boxY = rowY + 4
        if vx >= boxX and vx <= (boxX + boxW) and vy >= boxY and vy <= (boxY + boxH) then
          if item.disabled then return true end
          item.set()
          playButtonClickSound()
          return true
        end
      end
    end

    yCursor = yCursor + rowH

    -- Dropdown floats above the scroll list; it does not add rows to the list height.
    if item.kind == 'dropdown' and st.langDropdownOpen == true and item.options then
      for oi, opt in ipairs(item.options) do
        local rowY = cy + (yCursor - rowH) - scrollY
        local boxW = 120
        local rightPad = 10
        local sliderBarW = 100
        local sliderBarX = math.floor((cx + cw - sliderBarW - rightPad) + 0.5)
        local pctLabelOffsetX = 36
        local blockLeftX = sliderBarX - pctLabelOffsetX
        local blockRightX = sliderBarX + sliderBarW
        local controlsCenterX = (blockLeftX + blockRightX) * 0.5
        local boxX = math.floor(controlsCenterX - boxW * 0.5 + 0.5)
        local boxY = rowY + 4 + (rowH - 8) + (oi - 1) * rowH
        if vx >= boxX and vx <= (boxX + boxW) and vy >= boxY and vy <= (boxY + rowH) then
          item.set(opt.value)
          st.langDropdownOpen = false
          playButtonClickSound()
          return true
        end
      end
    end
  end
  return false
end

function menuSettingsOverlayMousepressed(vx, vy, button)
  local st = ui and ui.menuSettingsOverlayState
  local cfg = ui and ui.pauseOverlay
  local uiAssets = loadedAssets and loadedAssets.ui
  if not st or not cfg or not uiAssets then return true end
  if st.open ~= true then return true end
  if button ~= 1 then return true end

  local ropesCfg = cfg.buttonRopes or {}
  local positions = ropesCfg.positions or {}
  -- Use the two left-most rope positions (consistent with draw/hover)
  local order = {}
  do
    local offXTmp = math.floor((ropesCfg.offsetX or 0) + 0.5)
    for i, p in ipairs(positions) do
      local x = math.floor((p.x or 0) + offXTmp + 0.5)
      table.insert(order, { idx = i, x = x })
    end
    table.sort(order, function(a, b) return a.x < b.x end)
  end
  local idx1 = order[1] and order[1].idx or nil
  local idx2 = order[2] and order[2].idx or nil
  local p1 = idx1 and positions[idx1] or nil
  local p2 = idx2 and positions[idx2] or nil
  if not (p1 and p2) then return true end

  local function ropeOsc(i)
    local m = ropesCfg.motion or {}
    if m.enabled == false then return 0 end
    local amp = tonumber(m.amplitudePx) or 0
    local period = tonumber(m.periodSec) or 0
    if amp == 0 or period == 0 then return 0 end
    local step = tonumber(m.phaseStep) or 0
    local base = tonumber(m.basePhase) or 0
    local t = (love.timer and love.timer.getTime and love.timer.getTime()) or 0
    local phase = base + (i or 1) * step
    return amp * math.sin((t / period) * (2 * math.pi) + phase)
  end

  local function alphaHit(img, idata, x, y, s)
    if not img then return false end
    s = s or 1
    local iw, ih = img:getWidth(), img:getHeight()
    if vx < x or vx >= x + iw * s or vy < y or vy >= y + ih * s then return false end
    if not idata then return true end
    local lx = math.floor((vx - x) / s)
    local ly = math.floor((vy - y) / s)
    if lx < 0 or ly < 0 or lx >= iw or ly >= ih then return false end
    local _, _, _, a = idata:getPixel(lx, ly)
    return (a or 0) > 0.05
  end

  local offX = math.floor((ropesCfg.offsetX or 0) + 0.5)
  local offY = math.floor((ropesCfg.offsetY or 0) + 0.5)
  st.buttonRopeDrop = st.buttonRopeDrop or {}

  local cfgBack = cfg.playButtonDark or { offsetX = 22, offsetY = 20, scale = 1.0 }
  local cfgOpt = cfg.optionButtonDark or { offsetX = 22, offsetY = 20, scale = 1.0 }

  local function centeredDrawX(baseX, img, s, alignCenterX)
    if not alignCenterX then return baseX end
    local iw = img and img:getWidth() or 0
    return math.floor(baseX - (iw * (s or 1)) * 0.5 + 0.5)
  end

  local function isHit(ropeIdx, p, btnCfg, img, idata)
    local drop = st.buttonRopeDrop[ropeIdx] or 0
    local rx = math.floor((p.x or 0) + offX + 0.5)
    local ry = math.floor((p.y or 0) + offY + (st.y or 0) + ropeOsc(ropeIdx) + drop + 0.5)
    local baseX = math.floor(rx + (btnCfg.offsetX or 0) + 0.5)
    local by = math.floor(ry + (btnCfg.offsetY or 0) + 0.5)
    local bs = btnCfg.scale or 1.0
    local bx = centeredDrawX(baseX, img, bs, btnCfg.alignCenterX)
    return alphaHit(img, idata, bx, by, bs)
  end

  local hitBack = isHit(
    idx1,
    p1,
    cfgBack,
    (uiAssets.pauseBackButtonDark or uiAssets.pauseBackButton),
    (uiAssets.pauseBackButtonDarkData or uiAssets.pauseBackButtonData)
  )
  if hitBack then
    playButtonClickSound()
    closeMenuSettingsOverlay()
    return true
  end

  local hitOpt = isHit(idx2, p2, cfgOpt, uiAssets.optionButton, uiAssets.optionButtonData)
  if hitOpt then
    playButtonClickSound()
    -- Already in settings overlay; consume click.
    return true
  end

  -- Settings list click-to-toggle
  do
    local rects = computeMenuSettingsPaperRects(st, cfg, uiAssets)
    if rects then
      local cx, cy, cw, ch = getSettingsListViewport(rects.content.x, rects.content.y, rects.content.w, rects.content.h)
      local items = getMenuSettingsItems()
      local scrollY = st.settingsScrollY or 0
      if st.langDropdownOpen == true and handleSettingsWidgetsClick(vx, vy, cx, cy, cw, ch, scrollY, items, st) then
        return true
      end
      if vx >= cx and vx <= (cx + cw) and vy >= cy and vy <= (cy + ch) then
        if beginSettingsScrollbarDrag(st, cx, cy, cw, ch, vx, vy) then
          return true
        end
        if handleSettingsWidgetsClick(vx, vy, cx, cy, cw, ch, scrollY, items, st) then
          return true
        end
      end
    end
  end

  return true
end

function drawMenuSettingsOverlay()
  local st = ui and ui.menuSettingsOverlayState
  local cfgAll = ui and ui.pauseOverlay
  if not st or not cfgAll then return end
  local uiAssets = loadedAssets and loadedAssets.ui
  if not uiAssets then return end
  local imgRope = uiAssets.optionWindowRope
  local imgWin = uiAssets.optionWindow
  local imgPauseBg = uiAssets.pauseBackground
  local imgOptionPaperBg = uiAssets.optionPaperBackground
  local imgTop = uiAssets.optionWindowTopbar
  local imgBtnRope = uiAssets.optionButtonRope
  local imgBackBtn = uiAssets.pauseBackButton
  local imgBackBtnDark = uiAssets.pauseBackButtonDark
  local imgOptBtn = uiAssets.optionButton
  local imgOptBtnDark = uiAssets.optionButtonDark
  if (not imgWin) and (not imgRope) then return end

  local hiddenY = cfgAll.hiddenY or -((ui and ui.virtual and ui.virtual.H) or 128)
  local visibleY = cfgAll.visibleY or 0
  local oy = math.floor((st.y or hiddenY) + 0.5)

  local function easeOutCubic(p)
    return 1 - (1 - p) * (1 - p) * (1 - p)
  end

  -- Dim background (no fade in/out). Remove immediately on close.
  do
    if st.open == true then
      love.graphics.setColor(0, 0, 0, 0.65)
      love.graphics.rectangle('fill', 0, 0, ui.virtual.W, ui.virtual.H)
      love.graphics.setColor(1, 1, 1, 1)
    end
  end

  -- Window
  if imgWin then
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.draw(imgWin, 0, oy)
  end

  -- Drop-in animation parameters (match in-game settings drop)
  local dropDelay = 0.08
  local dropDur = 0.45
  local tPaper = st.paperT or 0
  local paperActive = (tPaper >= dropDelay)
  local extraY = -40
  if paperActive then
    local p = math.min(1, (tPaper - dropDelay) / dropDur)
    local pe = easeOutCubic(p)
    extraY = -40 * (1 - pe)
  end

  -- Pause background (also drops in so the title behavior matches settings-mode)
  do
    local cfgPB = cfgAll.pauseBackground
    if imgPauseBg and cfgPB and cfgPB.enabled ~= false then
      local s = cfgPB.scale or 1.0
      local bx = math.floor((cfgPB.offsetX or 0) + 0.5)
      local byBase = math.floor((cfgPB.offsetY or 0) + 0.5)
      if paperActive then
        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.draw(imgPauseBg, bx, oy + byBase + extraY, 0, s, s)
        love.graphics.setColor(1, 1, 1, 1)
      end
    end
  end

  -- Option paper background (settings content background)
  do
    local cfgOP = cfgAll.optionPaperBackground
    if imgOptionPaperBg and cfgOP and cfgOP.enabled ~= false then
      local s = cfgOP.scale or 1.0
      local bx = math.floor((cfgOP.offsetX or 0) + 0.5)
      local byBase = math.floor((cfgOP.offsetY or 0) + 0.5)
      if paperActive then
        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.draw(imgOptionPaperBg, bx, oy + byBase + extraY, 0, s, s)
        love.graphics.setColor(1, 1, 1, 1)
      end
    end
  end

  -- Settings list (scrollable) drawn on top of optionPaperBackground
  do
    if paperActive then
      local rects = computeMenuSettingsPaperRects(st, cfgAll, uiAssets)
      if rects then
        local items = getMenuSettingsItems()
        local scrollY = st.settingsScrollY or 0
        local cx, cy, cw, ch = getSettingsListViewport(rects.content.x, rects.content.y, rects.content.w, rects.content.h)

        drawSettingsWidgets(cx, cy, cw, ch, scrollY, items, st)

        love.graphics.setColor(1, 1, 1, 1)
      end
    end
  end

  -- Title text (use same config as in-game, but always show settings text)
  do
    local cfgTitle = cfgAll.pauseTitle
    local cfgPB = cfgAll.pauseBackground
    if cfgTitle and cfgPB and imgPauseBg and (cfgTitle.enabled ~= false) then
      local fontPrev = love.graphics.getFont()
      local font = (ui and ui.fontPauseTitle) or fontPrev
      if font then love.graphics.setFont(font) end
      local currentLang = (ui and ui.menuSettings and ui.menuSettings.language) or 'ko'
      local text = tostring(cfgTitle.settingsText or lang.getText('settings_title', currentLang))
      local ts = cfgTitle.scale or 1.0
      local iw, ih = imgPauseBg:getWidth(), imgPauseBg:getHeight()
      local bx = math.floor((cfgPB.offsetX or 0) + 0.5)
      local byBase = math.floor((cfgPB.offsetY or 0) + 0.5)
      local cx = bx + math.floor(iw * 0.5 + 0.5)
      local baseY = byBase + extraY + math.floor((cfgTitle.yFrac or 0.22) * ih + 0.5)
      local tw = font and font:getWidth(text) or 0
      local x
      if cfgTitle.align == 'left' then
        x = bx + (cfgTitle.offsetX or 0)
      else
        x = math.floor(cx - (tw * ts) * 0.5 + (cfgTitle.offsetX or 0) + 0.5)
      end
      local y = math.floor(oy + baseY + (cfgTitle.offsetY or 0) + 0.5)
      local col = cfgTitle.color or { 1, 1, 1, 1 }
      if paperActive then
        love.graphics.setColor(col[1] or 1, col[2] or 1, col[3] or 1, (col[4] or 1))
        love.graphics.print(text, x, y, 0, ts, ts)
        love.graphics.setColor(1, 1, 1, 1)
      end
      if fontPrev then love.graphics.setFont(fontPrev) end
    end
  end

  -- Top rope buttons (match in-game pause overlay style): left=back, right=option
  do
    local ropesCfg = cfgAll.buttonRopes or {}
    if ropesCfg.enabled ~= false and imgBtnRope then
      local positions = ropesCfg.positions or {}
      -- Use the two left-most rope positions
      local order = {}
      do
        local offXTmp = math.floor((ropesCfg.offsetX or 0) + 0.5)
        for i, p in ipairs(positions) do
          local x = math.floor((p.x or 0) + offXTmp + 0.5)
          table.insert(order, { idx = i, x = x })
        end
        table.sort(order, function(a, b) return a.x < b.x end)
      end
      local idx1 = order[1] and order[1].idx or nil
      local idx2 = order[2] and order[2].idx or nil
      local p1 = idx1 and positions[idx1] or nil
      local p2 = idx2 and positions[idx2] or nil

      if p1 and p2 and idx1 and idx2 then
        local function ropeOsc(i)
          local m = ropesCfg.motion or {}
          if m.enabled == false then return 0 end
          local amp = tonumber(m.amplitudePx) or 0
          local period = tonumber(m.periodSec) or 0
          if amp == 0 or period == 0 then return 0 end
          local step = tonumber(m.phaseStep) or 0
          local base = tonumber(m.basePhase) or 0
          local t = (love.timer and love.timer.getTime and love.timer.getTime()) or 0
          local phase = base + (i or 1) * step
          return amp * math.sin((t / period) * (2 * math.pi) + phase)
        end

        local offX = math.floor((ropesCfg.offsetX or 0) + 0.5)
        local offY = math.floor((ropesCfg.offsetY or 0) + 0.5)
        local sR = ropesCfg.scale or 1.0
        st.buttonRopeDrop = st.buttonRopeDrop or {}
        local drop1 = st.buttonRopeDrop[idx1] or 0
        local drop2 = st.buttonRopeDrop[idx2] or 0

        local rx1 = math.floor((p1.x or 0) + offX + 0.5)
        local ry1 = math.floor((p1.y or 0) + offY + oy + ropeOsc(idx1) + drop1 + 0.5)
        local rx2 = math.floor((p2.x or 0) + offX + 0.5)
        local ry2 = math.floor((p2.y or 0) + offY + oy + ropeOsc(idx2) + drop2 + 0.5)

        -- Draw dark buttons first (under ropes), then ropes, then bright hovered buttons
        local cfgBack = cfgAll.playButtonDark or { offsetX = 22, offsetY = 20, scale = 1.0 }
        local cfgOpt = cfgAll.optionButtonDark or { offsetX = 22, offsetY = 20, scale = 1.0 }

        local function centeredDrawX(baseX, img, s, alignCenterX)
          if not alignCenterX then return baseX end
          local iw = img and img:getWidth() or 0
          return math.floor(baseX - (iw * (s or 1)) * 0.5 + 0.5)
        end

        local baseX1 = math.floor(rx1 + (cfgBack.offsetX or 0) + 0.5)
        local by1 = math.floor(ry1 + (cfgBack.offsetY or 0) + 0.5)
        local bs1 = cfgBack.scale or 1.0
        -- Center using dark width as baseline (matches in-game pause overlay)
        local backAlignImg = imgBackBtnDark or imgBackBtn
        local bx1 = centeredDrawX(baseX1, backAlignImg, bs1, cfgBack.alignCenterX)

        local baseX2 = math.floor(rx2 + (cfgOpt.offsetX or 0) + 0.5)
        local by2 = math.floor(ry2 + (cfgOpt.offsetY or 0) + 0.5)
        local bs2 = cfgOpt.scale or 1.0
        -- Center based on the bright option button width
        local bx2 = centeredDrawX(baseX2, imgOptBtn, bs2, cfgOpt.alignCenterX)

        love.graphics.setColor(1, 1, 1, 1)
        -- Back button: default dark, bright only on hover (rope must stay on top)
        do
          local hovered = st.menuButtonsHovered or {}
          if hovered.back and imgBackBtn then
            love.graphics.draw(imgBackBtn, bx1, by1, 0, bs1, bs1)
          elseif imgBackBtnDark then
            love.graphics.draw(imgBackBtnDark, bx1, by1, 0, bs1, bs1)
          elseif imgBackBtn then
            -- Fallback if dark missing
            love.graphics.draw(imgBackBtn, bx1, by1, 0, bs1, bs1)
          end
        end
        -- Draw dark underlay for option, then always bright on top (we are in settings overlay)
        if imgOptBtnDark then
          love.graphics.draw(imgOptBtnDark, bx2, by2, 0, bs2, bs2)
        end
        if imgOptBtn then
          love.graphics.draw(imgOptBtn, bx2, by2, 0, bs2, bs2)
        end

        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.draw(imgBtnRope, rx1, ry1, 0, sR, sR)
        love.graphics.draw(imgBtnRope, rx2, ry2, 0, sR, sR)

        -- Option button stays bright even when not hovered (handled above)
        love.graphics.setColor(1, 1, 1, 1)
      end
    end
  end

  -- Topbar, then rope on top (same z-order as in-game)
  if imgTop then
    local toff = cfgAll.topbarYOffsetPx or 0
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.draw(imgTop, 0, oy + toff)
  end
  if imgRope then
    local roff = cfgAll.ropeYOffsetPx or 0
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.draw(imgRope, 0, oy + roff)
  end
end

function love.draw()
  if not _webLoggedFirstDraw then
    _webLoggedFirstDraw = true
    webBootLog('first draw start')
  end
  maybeShowWindowAfterRender()

  -- On focus-regain (e.g. alt-tab back), rebuild canvases so OBS/GPU gets a
  -- fresh render target and doesn't show a stale black frame.
  if _canvasRefreshPending then
    _canvasRefreshPending = false
    updateScreenScale() -- rebuilds masterCanvas
    if canvas and ui and ui.virtual then
      local prev = canvas
      canvas = love.graphics.newCanvas(ui.virtual.W, ui.virtual.H)
      canvas:setFilter('nearest', 'nearest')
      prev:release()
    end
  end

  -- Capture everything to master canvas for global post-processing
  if not masterCanvas then updateScreenScale() end
  love.graphics.setCanvas({ masterCanvas, stencil = true })
  -- IMPORTANT: also clear stencil buffer (otherwise old stencil values can leak
  -- and reveal upgrade scene sprites outside the transition circle).
  local maj = 0
  if love and love.getVersion then
    maj = select(1, love.getVersion()) or 0
  end
  if maj >= 11 then
    love.graphics.clear(0, 0, 0, 1, 1, 0)
  else
    love.graphics.clear(0, 0, 0, 1)
  end

  -- Draw everything into the virtual canvas
  love.graphics.setCanvas(canvas)
  -- In-game background color: #2e222f (RGB: 46, 34, 47)
  love.graphics.clear(46 / 255, 34 / 255, 47 / 255, 1)

  -- Temporarily suppress tooltip mouse position for hover checks if paused.
  -- This blocks background elements from responding to hover while the menu is up.
  local overlayActive = (ui and ui.pauseOverlayState and ui.pauseOverlayState.active)
      or (Tutorial and Tutorial.isActive and Tutorial.isActive())
  local oldMX, oldMY
  if tooltip then
    oldMX, oldMY = tooltip.mouseX, tooltip.mouseY
    if overlayActive then
      tooltip.mouseX, tooltip.mouseY = -9999, -9999
    end
  end

  if phase == 'menu' then
    -- Draw everything into masterCanvas; background goes inside the scale transform
    -- so its coordinate space matches the upgrade-transition rendering (no size jump).
    love.graphics.setCanvas({ masterCanvas, stencil = true })
    love.graphics.clear(0, 0, 0, 1)

    love.graphics.push()
    love.graphics.translate(screenOffsetX, screenOffsetY)
    love.graphics.scale(screenScaleX or screenScale, screenScaleY or screenScale)

    -- Background drawn in virtual space so it always matches upgrade-transition size.
    mainMenu.drawBackground(ui.virtual.W, ui.virtual.H)

    mainMenu.drawUI(ui)

    if upgradeTransition.active and upgradeTransition.state == 'in' then
      -- Draw Upgrade Scene directly (High Res) masked by Circle Stencil
      love.graphics.stencil(function()
        local r = (upgradeTransition.t / upgradeTransition.dur) * upgradeTransition.maxR
        love.graphics.circle('fill', upgradeTransition.cx, upgradeTransition.cy, r)
      end, 'replace', 1)

      love.graphics.setStencilTest('greater', 0)
      upgradeScene.draw(ui, mainMenu.getOriginiteAmount and mainMenu.getOriginiteAmount() or 0, true)
      love.graphics.setStencilTest()
    end

    -- Originite HUD only on the permanent upgrade screen (see phase == 'upgrade')

    -- Draw main-menu settings overlay above the menu UI (but below cursor)
    drawMenuSettingsOverlay()

    -- Draw confirmation modal above settings overlay so settings actions can ask safely.
    mainMenu.drawExitConfirm(ui, loadedAssets)

    love.graphics.pop()

    -- Draw custom cursor
    if cursorImage and tooltip and tooltip.mouseX and tooltip.mouseY then
      love.graphics.setColor(1, 1, 1, 1)
      love.graphics.setShader()
      local mx, my = love.mouse.getPosition()
      local csx = screenScaleX or screenScale
      local csy = screenScaleY or screenScale
      local x = math.floor(mx - (cursorHotspotX or 0) * csx + 0.5)
      local y = math.floor(my - (cursorHotspotY or 0) * csy + 0.5)
      love.graphics.draw(cursorImage, x, y, 0, csx, csy)
    end

    -- Finalize master canvas and draw to screen with post-processing
    drawLetterboxBars()
    love.graphics.setCanvas()
    if postprocess then
      postprocess.draw(masterCanvas)
    else
      love.graphics.setColor(1, 1, 1, 1)
      love.graphics.draw(masterCanvas, 0, 0)
    end
    drawDisplayModeTransitionOverlay()
    return
  end

  if phase == 'upgrade' then
    love.graphics.setCanvas({ masterCanvas, stencil = true })

    love.graphics.push()
    love.graphics.translate(screenOffsetX, screenOffsetY)
    love.graphics.scale(screenScaleX or screenScale, screenScaleY or screenScale)

    if upgradeTransition.active and upgradeTransition.state == 'out' then
      -- Draw Menu Background (behind)
      mainMenu.drawBackground(ui.virtual.W, ui.virtual.H)
      mainMenu.drawUI(ui)

      -- Draw Upgrade Scene directly (High Res) masked by shrinking circle
      love.graphics.stencil(function()
        local progress = 1 - (upgradeTransition.t / upgradeTransition.dur)
        local r = progress * upgradeTransition.maxR
        love.graphics.circle('fill', upgradeTransition.cx, upgradeTransition.cy, r)
      end, 'replace', 1)

      love.graphics.setStencilTest('greater', 0)
      -- Skip currency in upgrade scene during 'out' transition
      upgradeScene.draw(ui, mainMenu.getOriginiteAmount and mainMenu.getOriginiteAmount() or 0, true)
      love.graphics.setStencilTest()
    else
      -- Idle: permanent upgrade screen — originite icon + amount drawn inside upgradeScene
      upgradeScene.draw(ui, mainMenu.getOriginiteAmount and mainMenu.getOriginiteAmount() or 0, false)
    end

    love.graphics.pop()

    -- Draw custom cursor
    if cursorImage and tooltip and tooltip.mouseX and tooltip.mouseY then
      love.graphics.setColor(1, 1, 1, 1)
      love.graphics.setShader()
      local mx, my = love.mouse.getPosition()
      local x = math.floor(mx - (cursorHotspotX or 0) * screenScale + 0.5)
      local y = math.floor(my - (cursorHotspotY or 0) * screenScale + 0.5)
      love.graphics.draw(cursorImage, x, y, 0, screenScale, screenScale)
    end

    -- Finalize master canvas and draw to screen with post-processing
    drawLetterboxBars(0)
    love.graphics.setCanvas()
    if postprocess then
      postprocess.draw(masterCanvas)
    else
      love.graphics.setColor(1, 1, 1, 1)
      love.graphics.draw(masterCanvas, 0, 0)
    end

    return
  end

  -- IN-GAME: Draw parallax background FIRST (on canvas), then clear only alpha to preserve it
  -- mainMenu.drawBackground(ui.virtual.W, ui.virtual.H)

  -- Global sticky nudge so all slot backgrounds/UI move down together
  local stickyNudgeY = math.floor(((ui and ui.slot and ui.slot.stickyOffsetY) or 0) + 0.5)
  -- Extra shake while JACKPOT banner is visible (vertical-only), scaled by its fade envelope
  local jackpotShakeY = 0
  do
    local st = ui and ui.jackpotBannerState
    local cfg = ui and ui.jackpotBanner
    if st and st.active and cfg then
      local t = st.t or 0
      local fi = cfg.fadeInSec or 0.20
      local ho = cfg.holdSec or 1.00
      local fo = cfg.fadeOutSec or 0.50
      local a = 1
      if t < fi then
        a = math.max(0, math.min(1, t / math.max(0.0001, fi)))
      elseif t < fi + ho then
        a = 1
      else
        local u = (t - fi - ho) / math.max(0.0001, fo)
        a = math.max(0, math.min(1, 1 - u))
      end
      if a > 0 then
        local shk = cfg.machineShake or { ampPx = 2.0, freqHz = 2.8, quantize = true, pixelStep = 1 }
        local amp = math.max(0, tonumber(shk.ampPx or 0) or 0)
        local f = tonumber(shk.freqHz or 0) or 0
        if amp > 0 and f > 0 then
          local dy = math.sin(2 * math.pi * f * t) * amp * a
          if shk.quantize then
            local step = math.max(1, math.floor((shk.pixelStep or 1) + 0.0))
            dy = step * math.floor(dy / step + 0.5)
          end
          jackpotShakeY = math.floor(dy + 0.5)
        end
      end
    end
  end
  -- Rope-specific nudge (negative raises it up)
  local ropeNudgeY = math.floor(((ui and ui.slot and ui.slot.ropeOffsetY) or 0) + 0.5)
  -- Short-lived press shake Y offset (APPLIES ONLY TO slot background image)
  local pressY = math.floor(((spinPressShake and spinPressShake.y) or 0) + 0.5)
  -- Draw background covering the virtual canvas (draw both if present)
  local function drawFullScreen(img, brightness)
    if not img then return end
    local iw, ih = img:getWidth(), img:getHeight()
    if iw > 0 and ih > 0 then
      local b = tonumber(brightness) or 1
      love.graphics.setColor(b, b, b, 1)
      if iw == ui.virtual.W and ih == ui.virtual.H then
        love.graphics.draw(img, 0, 0)
      else
        local sx = ui.virtual.W / iw
        local sy = ui.virtual.H / ih
        love.graphics.draw(img, 0, 0, 0, sx, sy)
      end
    end
  end
  local function drawFullScreenAt(img, ox, oy)
    if not img then return end
    local iw, ih = img:getWidth(), img:getHeight()
    if iw > 0 and ih > 0 then
      love.graphics.setColor(1, 1, 1, 1)
      if iw == ui.virtual.W and ih == ui.virtual.H then
        love.graphics.draw(img, ox or 0, oy or 0)
      else
        local sx = ui.virtual.W / iw
        local sy = ui.virtual.H / ih
        love.graphics.draw(img, ox or 0, oy or 0, 0, sx, sy)
      end
    end
  end
  local function drawFullScreenAtScaled(img, ox, oy, msx, msy)
    if not img then return end
    local iw, ih = img:getWidth(), img:getHeight()
    if iw > 0 and ih > 0 then
      love.graphics.setColor(1, 1, 1, 1)
      if iw == ui.virtual.W and ih == ui.virtual.H then
        love.graphics.draw(img, ox or 0, oy or 0, 0, msx or 1, msy or 1)
      else
        local sx = ui.virtual.W / iw
        local sy = ui.virtual.H / ih
        love.graphics.draw(img, ox or 0, oy or 0, 0, (sx * (msx or 1)), (sy * (msy or 1)))
      end
    end
  end
  -- Draw full-screen image with additional scale around an arbitrary anchor in virtual coords.
  local function drawFullScreenAtScaledAnchored(img, baseOffX, baseOffY, anchorX, anchorY, msx, msy)
    if not img then return end
    local iw, ih = img:getWidth(), img:getHeight()
    if iw <= 0 or ih <= 0 then return end
    local sx = (ui and ui.virtual and ui.virtual.W or iw) / iw
    local sy = (ui and ui.virtual and ui.virtual.H or ih) / ih
    local mx = msx or 1
    local my = msy or 1
    -- Keep the anchor fixed: newPos = base + (1 - m) * anchor
    local x = (baseOffX or 0) + (1 - mx) * (anchorX or 0)
    local y = (baseOffY or 0) + (1 - my) * (anchorY or 0)
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.draw(img, x, y, 0, sx * mx, sy * my)
  end
  -- Base main background is now drawn at the very start (before this section)
  -- Draw mainbackgroundpaper.png on top of mainbackground; paperfront will be drawn later for z-ordering
  -- drawFullScreen(backgroundMainPaperImage)
  -- Draw mainbackground.png (static) on top of parallax but behind paper
  local tutorialMainBackgroundAlpha = Tutorial and Tutorial.getMainBackgroundDimAlpha
      and Tutorial.getMainBackgroundDimAlpha()
  if tutorialMainBackgroundAlpha == nil then
    local tutorialDimsMainBackground = Tutorial and Tutorial.shouldDimMainBackground
        and Tutorial.shouldDimMainBackground()
    tutorialMainBackgroundAlpha = tutorialDimsMainBackground and 0.35 or 1
  end
  drawFullScreen(backgroundMainImage, tutorialMainBackgroundAlpha)
  love.graphics.setColor(1, 1, 1, 1)
  -- Draw mainbackgroundpaperfront.png on top of paper (and parallax)
  -- drawFullScreen(backgroundMainPaperFrontImage)
  -- Absorb mode: soft purple glow with smooth fade in/out and radius expansion
  do
    -- Resolve config for glow timing and pulse
    local cfg = (ui and ui.battle and ui.battle.absorb) or (ui and ui.absorb) or {}
    -- Update glow animation state based on absorbMode
    local targetOn = (battlefield and battlefield.absorbMode) or false
    if targetOn and absorbGlowAnim.state == 'off' then
      absorbGlowAnim.state = 'fadein'
      absorbGlowAnim.fadeT = 0
      absorbGlowAnim.radiusT = 0
      absorbGlowAnim.fadeDur = cfg.glowFadeInSec or 0.6
      absorbGlowAnim.radiusDur = cfg.glowRadiusInSec or 0.5
      absorbGlowAnim.active = true
    elseif not targetOn and (absorbGlowAnim.state == 'on' or absorbGlowAnim.state == 'fadein') then
      absorbGlowAnim.state = 'fadeout'
      absorbGlowAnim.fadeT = 0
      absorbGlowAnim.radiusT = 0
      absorbGlowAnim.fadeDur = cfg.glowFadeOutSec or 0.6
      absorbGlowAnim.radiusDur = cfg.glowRadiusOutSec or 0.5
    end
    -- Draw glow only if active or fading
    if absorbGlowAnim.active and backgroundMainPaperImage and ui and ui.virtual then
      local iw, ih = backgroundMainPaperImage:getWidth(), backgroundMainPaperImage:getHeight()
      if iw > 0 and ih > 0 then
        local sx = (iw == ui.virtual.W) and 1 or (ui.virtual.W / iw)
        local sy = (ih == ui.virtual.H) and 1 or (ui.virtual.H / ih)
        local cfg = (ui and ui.battle and ui.battle.absorb) or (ui and ui.absorb) or {}
        local col = cfg.borderColor or { 0.525, 0.294, 0.757, 1.0 }
        local maxR = cfg.glowMaxRadiusPx or 20
        local falloff = cfg.glowFalloff or 0.6
        local baseAlpha = cfg.glowAlpha or 0.90
        local thresh = cfg.outlineAlphaThreshold or 0.01
        -- Compute fade progress (0..1)
        local fadeU = math.min(1, absorbGlowAnim.fadeT / absorbGlowAnim.fadeDur)
        local alphaFade = 1.0
        if absorbGlowAnim.state == 'fadein' then
          alphaFade = fadeU
        elseif absorbGlowAnim.state == 'fadeout' then
          alphaFade = 1.0 - fadeU
        end
        -- Compute radius expansion (starts from center, expands outward)
        local radiusU = math.min(1, absorbGlowAnim.radiusT / absorbGlowAnim.radiusDur)
        local radiusMul = 1.0
        if absorbGlowAnim.state == 'fadein' then
          radiusMul = radiusU
        elseif absorbGlowAnim.state == 'fadeout' then
          radiusMul = 1.0 - radiusU
        end
        local effectiveMaxR = maxR * radiusMul
        if effectiveMaxR < 0.5 then effectiveMaxR = 0.5 end
        -- First draw subtle inner tint (multiplying sprite color by purple)
        do
          love.graphics.setBlendMode('alpha', 'alphamultiply')
          local tintA = (cfg.innerTintAlpha or 0.25) * alphaFade
          love.graphics.setColor(col[1] or 1, col[2] or 1, col[3] or 1, tintA)
          love.graphics.draw(backgroundMainPaperImage, 0, 0, 0, sx, sy)
          love.graphics.setColor(1, 1, 1, 1)
        end
        -- Glow shader pass (additive)
        local sh = DrawFX.getImageGlowShader and DrawFX.getImageGlowShader()
        if sh then
          love.graphics.setBlendMode('add', 'alphamultiply')
          love.graphics.setShader(sh)
          sh:send('texelStep', { 1.0 / (iw * sx), 1.0 / (ih * sy) })
          sh:send('glowColor', { col[1] or 1, col[2] or 1, col[3] or 1, col[4] or 1 })
          sh:send('threshold', thresh)
          sh:send('maxRadius', effectiveMaxR)
          sh:send('falloff', falloff)
          sh:send('baseAlpha', baseAlpha * alphaFade)
          -- Slow breathing pulse (약 1.2Hz), 0.6~1.0 범위로 요동
          do
            local t = love.timer.getTime()
            local freq = cfg.glowPulseHz or 1.2
            local s = (math.sin(2 * math.pi * freq * t) * 0.5 + 0.5) -- 0..1
            local p = 0.6 + 0.4 * s
            sh:send('pulse', p)
          end
          love.graphics.setColor(1, 1, 1, 1)
          love.graphics.draw(backgroundMainPaperImage, 0, 0, 0, sx, sy)
          love.graphics.setShader()
          love.graphics.setBlendMode('alpha', 'alphamultiply')
        end
      end
    end
  end
  -- (moved) shopbackground is drawn above paperfront later to restore original look
  -- Draw core background with intro rise animation (starts off-screen, rises after slot settles)
  do
    local y = math.floor(((coreBgAnim and coreBgAnim.y) or 0) + 0.5)
    -- First draw the number overlay BEHIND the core background (z-order behind)
    local nx = math.floor(((coreNumAnim and coreNumAnim.x) or 0) + 0.5)
    drawFullScreenAt(backgroundCoreNumberImage, nx, y)
    -- Core count label (e.g., "0/8") next to the corebackground number art
    do
      local cfg = ui and ui.coreCountDisplay
      if cfg then
        -- Determine current core count
        local cur = 0
        local okC, Cores = pcall(require, 'src.game.cores')
        if okC and Cores and type(Cores.getActive) == 'function' then
          local list = Cores.getActive()
          if list and type(list) == 'table' then cur = #list end
        end
        local maxv = cfg.max or 8
        local s = tostring(cur) .. "/" .. tostring(maxv)
        -- Choose font
        local font = cfg.font or (ui.coreMessage and ui.coreMessage.font) or
            (ui.infoOverlay and ui.infoOverlay.text and ui.infoOverlay.text.titleFont) or ui.font
        if font then love.graphics.setFont(font) end
        local scale = cfg.scale or 1.0
        local color = cfg.color or { 1, 1, 1, 1 }
        love.graphics.setColor(color)
        -- Sync text position with the number overlay (both X slide and Y rise)
        -- Draw BEFORE the core background so it stays behind and only shows through intended windows
        local x = math.floor(((cfg.x or 0) + ((coreNumAnim and coreNumAnim.x) or 0)) + 0.5)
        local baseY = math.floor((cfg.y or 0) + 0.5)
        -- Move with the core background rise so it appears together
        local yy = baseY + y
        if font and (cfg.align == 'right') then
          local w = font:getWidth(s) * (scale or 1)
          x = x - math.floor(w + 0.5)
        end
        love.graphics.print(s, x, yy, 0, scale, scale)
        love.graphics.setColor(1, 1, 1, 1)
      end
    end
    -- Finally draw the core background on top so it occludes the number until it slides in view
    drawFullScreenAt(backgroundCoreImage, 0, y)
  end
  -- Precompute blink wave (used by slot bg + money bg + left bg + symbols)
  local blinkActive, blinkAlpha, blinkCol
  do
    if slotOverBlink and slotOverBlink.active and slotOverBlink.enabled ~= false then
      local spd = slotOverBlink.speedHz or 2.2
      local phase = (slotOverBlink.t or 0) * spd
      local waveShape = ui and ui.slotBlink and ui.slotBlink.waveShape or 'abs-sin'
      local wave
      if waveShape == 'sin' then
        wave = (math.sin(2 * math.pi * phase) * 0.5 + 0.5)
      elseif waveShape == 'pulse' then
        wave = (math.sin(math.pi * phase) > 0) and 1 or 0
      else
        wave = math.abs(math.sin(math.pi * phase))
      end
      local minA = slotOverBlink.minAlpha or 0.2
      local maxA = slotOverBlink.maxAlpha or 0.65
      blinkAlpha = minA + (maxA - minA) * wave
      local col = slotOverBlink.color or { 1.0, 0.4196078431, 0.3686274510, 1.0 }
      blinkCol = { col[1] or 1, col[2] or 1, col[3] or 1 }
      blinkActive = true
    end
  end

  -- Stone Palette Swap (slot machine + nudge buttons)
  local sa_stone = (ui and ui._stoneActivated)
  local stoneKey = sa_stone and sa_stone.stoneKey
  local useSwap = sa_stone and sa_stone.active and
      (stoneKey == 'OriginStone' or stoneKey == 'MileStone' or stoneKey == 'BlessingStone')
  local swapSh = useSwap and DrawFX.getPaletteSwapShader()
  if swapSh then
    -- Smooth transition (mysterious gradual change)
    local mixFactor = 0
    if sa_stone.phase == 'fadein' then
      mixFactor = math.min(1, (sa_stone.t or 0) / math.max(0.001, sa_stone.fadeInDur or 0.5))
    elseif sa_stone.phase == 'fadeout' then
      mixFactor = math.max(0, 1 - (sa_stone.t or 0) / math.max(0.001, sa_stone.fadeOutDur or 0.4))
    else
      mixFactor = 1
    end
    -- Add a very subtle "mysterious" pulse when fully active
    if mixFactor >= 1 then
      local pulse = math.sin(love.timer.getTime() * 1.5) * 0.04
      mixFactor = 1.0 + pulse
    end

    love.graphics.setShader(swapSh)
    swapSh:send('u_mix', mixFactor)
    swapSh:send('sourceColors',
      { 87 / 255, 64 / 255, 79 / 255, 1.0 },  -- #57404f
      { 52 / 255, 39 / 255, 48 / 255, 1.0 },  -- #342730
      { 107 / 255, 80 / 255, 91 / 255, 1.0 }, -- #6b505b
      { 118 / 255, 89 / 255, 97 / 255, 1.0 }, -- #765961
      { 62 / 255, 53 / 255, 70 / 255, 1.0 }   -- #3e3546 (Nudge button base)
    )
    if stoneKey == 'MileStone' then
      -- MileStone palette (green theme)
      -- 57404f > 2a604c
      -- 342730 > 132825
      -- 6b505b > 367f63
      -- 765961 > 439c7a
      swapSh:send('targetColors',
        { 42 / 255, 96 / 255, 76 / 255, 1.0 },   -- #2a604c
        { 19 / 255, 40 / 255, 37 / 255, 1.0 },   -- #132825
        { 54 / 255, 127 / 255, 99 / 255, 1.0 },  -- #367f63
        { 67 / 255, 156 / 255, 122 / 255, 1.0 }, -- #439c7a
        { 19 / 255, 40 / 255, 37 / 255, 1.0 }    -- nudge base -> #132825
      )
    elseif stoneKey == 'BlessingStone' then
      -- BlessingStone palette (gold theme)
      -- 57404f > be7000
      -- 342730 > 4f2e00
      -- 6b505b > c39500
      -- 765961 > d2a000
      swapSh:send('targetColors',
        { 190 / 255, 112 / 255, 0 / 255, 1.0 }, -- #be7000
        { 79 / 255, 46 / 255, 0 / 255, 1.0 },   -- #4f2e00
        { 195 / 255, 149 / 255, 0 / 255, 1.0 }, -- #c39500
        { 210 / 255, 160 / 255, 0 / 255, 1.0 }, -- #d2a000
        { 79 / 255, 46 / 255, 0 / 255, 1.0 }    -- nudge base -> #4f2e00
      )
    else
      -- OriginStone palette (neutral/stone grey theme)
      swapSh:send('targetColors',
        { 82 / 255, 82 / 255, 82 / 255, 1.0 },    -- #525252
        { 54 / 255, 54 / 255, 54 / 255, 1.0 },    -- #363636
        { 102 / 255, 102 / 255, 102 / 255, 1.0 }, -- #666666
        { 133 / 255, 133 / 255, 133 / 255, 1.0 }, -- #858585
        { 54 / 255, 70 / 255, 53 / 255, 1.0 }     -- #364635
      )
    end
    swapSh:send('threshold', 0.01) -- Strict threshold to only match exact colors
    love.graphics.setShader()
  end

  -- Apply squash scaling to slot background when active (slight, around top-left origin)
  do
    local msx = slotBgSquash and slotBgSquash.sx or 1
    local msy = slotBgSquash and slotBgSquash.sy or 1
    local jx = (slotBgJitter and slotBgJitter.x) or 0
    -- IMPORTANT: don't add jackpotShakeY twice; keep it only in baseY (consistent with other layers)
    local jy = (slotBgJitter and slotBgJitter.y) or 0
    local baseX = math.floor((spinShake.x or 0) + 0.0) + jx
    local baseY = math.floor(((slotBgAnim and slotBgAnim.y or 0) + (spinShake.y or 0) + pressY + stickyNudgeY + jackpotShakeY) +
      0.5) + jy
    -- Anchor at the slot panel center (plus fine offsets) so the squash feels centered on the machine
    local ax, ay = 0, 0
    if lastLayout and lastLayout.slotPanel then
      local cfg = (ui and ui.slot and ui.slot.lineHitSquash) or {}
      local sp = lastLayout.slotPanel
      ax = sp.x + sp.w * 0.5 + (cfg.anchorOffsetX or 0)
      ay = sp.y + sp.h * 0.5 + (cfg.anchorOffsetY or 0)
    else
      -- Fallback: screen center
      ax = (ui and ui.virtual and ui.virtual.W or 0) * 0.5
      ay = (ui and ui.virtual and ui.virtual.H or 0) * 0.5
    end

    -- Origin Stone Palette Swap (Ethereal Blue Theme)
    if swapSh then
      love.graphics.setShader(swapSh)
    end

    drawFullScreenAtScaledAnchored(backgroundSlotImage, baseX, baseY, ax, ay, msx, msy)

    if swapSh then love.graphics.setShader() end

    -- Broken red blink overlay when unit count exceeds max (slot background only)
    if blinkActive then
      local sh = DrawFX.getAlphaMaskTintShader(); love.graphics.setShader(sh)
      sh:send('tintColor',
        { (blinkCol and blinkCol[1]) or 1, (blinkCol and blinkCol[2]) or 1, (blinkCol and blinkCol[3]) or 1, blinkAlpha or
        0 })
      love.graphics.setColor(1, 1, 1, 1)
      drawFullScreenAtScaledAnchored(backgroundSlotImage, baseX, baseY, ax, ay, msx, msy)
      love.graphics.setShader()
    end

    if backgroundSlotColourFilterImage then
      if slotColourFilterFlash and slotColourFilterFlash.active then
        local dur = math.max(0.001, slotColourFilterFlash.dur or 0.46)
        local u = math.max(0, math.min(1, (slotColourFilterFlash.t or 0) / dur))
        local alpha = smoothSlotFlashAlpha(u, slotColourFilterFlash.grade)
        if alpha > 0.001 then
          local sh
          if slotColourFilterFlash.grade == 'prism' then
            sh = DrawFX.getSlotPrismMaskShader(); love.graphics.setShader(sh)
            sh:send('u_time', love.timer.getTime())
            sh:send('u_alpha', alpha)
          else
            local col = slotColourFilterFlash.color or { 1, 1, 1 }
            sh = DrawFX.getAlphaMaskTintShader(); love.graphics.setShader(sh)
            sh:send('tintColor', { col[1] or 1, col[2] or 1, col[3] or 1, alpha })
          end
          love.graphics.setColor(1, 1, 1, 1)
          drawFullScreenAtScaledAnchored(backgroundSlotColourFilterImage, baseX, baseY, ax, ay, msx, msy)
          love.graphics.setShader()
        end
      end
    end
  end
  -- Slot rope overlay should be above slotbackground but behind monster body
  if swapSh then love.graphics.setShader(swapSh) end
  drawFullScreenAt(backgroundSlotRopeImage,
    math.floor((spinShake.x or 0) + 0.0) + ((slotBgJitter and slotBgJitter.x) or 0),
    math.floor(((slotBgAnim and slotBgAnim.y or 0) + (spinShake.y or 0) + stickyNudgeY + jackpotShakeY + ropeNudgeY) +
      0.5) + ((slotBgJitter and slotBgJitter.y) or 0))
  -- Monster body overlay (designed at full screen), stick to slot background motion
  drawFullScreenAt(backgroundMonsterBodyImage,
    math.floor(((spinShake.x or 0) + ((slotBgJitter and slotBgJitter.x) or 0)) + 0.0),
    math.floor(((slotBgAnim and slotBgAnim.y or 0) + (spinShake.y or 0) + stickyNudgeY + jackpotShakeY + ((slotBgJitter and slotBgJitter.y) or 0)) +
      0.5))
  -- Monster head overlay (switches to laugh on win), stick to slot background motion
  do
    local img = backgroundMonsterHeadImage
    local imgData = backgroundMonsterHeadData
    if monsterHeadAnim and monsterHeadAnim.mode == 'laugh' and backgroundMonsterHeadLaughImage then
      img = backgroundMonsterHeadLaughImage
      imgData = backgroundMonsterHeadLaughData or imgData
    end
    local yOff = 0
    -- Idle breathing: subtle vertical bob when not laughing
    do
      local cfg = (ui and ui.monster and ui.monster.headIdle) or { ampPx = 1, freq = 0.5 }
      local amp = math.max(0, cfg.ampPx or 1)
      local f = cfg.freq or 0.5
      if amp > 0 and f > 0 then
        -- While laughing, prefer laugh wave; otherwise use idle bob
        if monsterHeadAnim and monsterHeadAnim.mode == 'laugh' then
          local lamp = (monsterHeadAnim.ampPx or 2)
          local lfreq = (monsterHeadAnim.freq or 12)
          yOff = math.floor(math.sin(2 * math.pi * lfreq * (monsterHeadAnim.t or 0)) * lamp + 0.5)
        else
          yOff = math.floor(math.sin(2 * math.pi * f * (monsterHeadIdleT or 0)) * amp + 0.5)
        end
      end
    end
    local headBaseX = math.floor(((spinShake.x or 0) + ((slotBgJitter and slotBgJitter.x) or 0)) + 0.0)
    local headBaseY = math.floor(((slotBgAnim and slotBgAnim.y or 0) + (spinShake.y or 0) + stickyNudgeY + jackpotShakeY + yOff + ((slotBgJitter and slotBgJitter.y) or 0)) +
      0.5)

    drawFullScreenAt(backgroundMonsterHeadShadowImage, headBaseX, headBaseY)
    drawFullScreenAt(img, headBaseX, headBaseY)

    -- Pixel-perfect hover outline: transparent pixels in monsterhead.png do not count.
    do
      local monsterHeadHovered = false
      local monsterHeadTooltipAnchor = nil
      local mx = tooltip and tooltip.mouseX
      local my = tooltip and tooltip.mouseY
      if img and imgData and mx and my then
        local iw, ih = img:getWidth(), img:getHeight()
        local sx = (iw == ui.virtual.W) and 1 or (ui.virtual.W / iw)
        local sy = (ih == ui.virtual.H) and 1 or (ui.virtual.H / ih)
        local ix = math.floor((mx - headBaseX) / sx)
        local iy = math.floor((my - headBaseY) / sy)
        if ix >= 0 and iy >= 0 and ix < iw and iy < ih then
          local _, _, _, a = imgData:getPixel(ix, iy)
          local cfg = (ui and ui.monster and ui.monster.headHover) or {}
          local threshold = cfg.alphaThreshold or 0.01
          if a > threshold then
            monsterHeadHovered = true
            local bounds = getImageAlphaBounds(imgData, threshold)
            if bounds then
              monsterHeadTooltipAnchor = {
                x = headBaseX + bounds.x * sx,
                y = headBaseY + bounds.y * sy,
                w = bounds.w * sx,
                h = bounds.h * sy,
              }
            else
              monsterHeadTooltipAnchor = { x = headBaseX, y = headBaseY, w = iw * sx, h = ih * sy }
            end
            local sh = DrawFX.getImageOutlineShader and DrawFX.getImageOutlineShader()
            if sh then
              love.graphics.setShader(sh)
              sh:send('texelStep', { 1 / math.max(1, iw * sx), 1 / math.max(1, ih * sy) })
              sh:send('outlineColor', cfg.outlineColor or { 237 / 255, 230 / 255, 243 / 255, 1.0 })
              sh:send('threshold', threshold)
              sh:send('radiusPx', cfg.outlineRadiusPx or 2)
              love.graphics.setColor(1, 1, 1, 1)
              drawFullScreenAt(img, headBaseX, headBaseY)
              if swapSh then love.graphics.setShader(swapSh) else love.graphics.setShader() end
            end
          end
        end
      end
      if ui then
        ui._monsterHeadHovered = monsterHeadHovered
        if monsterHeadTooltipAnchor then
          ui._monsterHeadTooltipAnchor = monsterHeadTooltipAnchor
        end
      end
    end

    -- Eyeshine overlay: appears on jackpot, scale-in then pulse
    do
      local cfg = ui and ui.monster and ui.monster.eyesShine
      local st = ui and ui.jackpotBannerState
      local enabled = cfg and (cfg.enabled ~= false) and backgroundMonsterEyeShineImage ~= nil
      if enabled then
        -- Advance FX timer when active; auto-activate if banner just became active (trigger handled elsewhere too)
        if eyesShineFX.active then
          eyesShineFX.t = (eyesShineFX.t or 0) + 0 -- advanced in update when needed
        end
        -- Determine whether to draw: if active at all (pre/post scale-in) or while banner is visible
        local showNow = (eyesShineFX.active) or (st and st.active)
        if showNow then
          local iw, ih = backgroundMonsterEyeShineImage:getWidth(), backgroundMonsterEyeShineImage:getHeight()
          local t = math.max(0, math.min((eyesShineFX.t or 0) / math.max(0.0001, eyesShineFX.dur or 0.35), 1))
          -- Ease-out cubic for scale-in
          local e = 1 - (1 - t) * (1 - t) * (1 - t)
          local s0 = eyesShineFX.scaleFrom or 0.10
          local s1 = eyesShineFX.scaleTo or 1.00
          local scale = s0 + (s1 - s0) * e
          -- Apply continuous pulsing after initial scale-in while banner is visible
          do
            local pulse = cfg and cfg.pulse
            if t >= 1 and pulse then
              local freq = tonumber(pulse.freq or 0) or 0
              local s = 0
              if freq > 0 then
                s = math.sin((eyesShineFX.pulseT or 0) * (2 * math.pi) * freq)
              end
              local minS = tonumber(pulse.minScale or 0)
              local maxS = tonumber(pulse.maxScale or 0)
              if minS and maxS and minS > 0 and maxS > 0 then
                if minS > maxS then minS, maxS = maxS, minS end
                -- Map sine (-1..1) to 0..1 then lerp between [minS, maxS]
                local u = 0.5 * (s + 1)
                scale = minS + (maxS - minS) * u
              else
                local amp = tonumber(pulse.amp or 0) or 0
                if amp > 0 and freq > 0 then
                  scale = scale * (1 + amp * s)
                end
              end
            end
          end
          -- Optional fade-in synced to beginning
          local a = 1.0
          local fd = eyesShineFX.fadeIn or 0.0
          if fd and fd > 0 then
            local tf = math.max(0, math.min((eyesShineFX.t or 0) / fd, 1))
            a = tf
          end
          love.graphics.setColor(1, 1, 1, a)
          -- Left
          do
            local px = (cfg.left and cfg.left.x) or 0
            local py = (cfg.left and cfg.left.y) or 0
            love.graphics.draw(backgroundMonsterEyeShineImage,
              math.floor(headBaseX + px + 0.5), math.floor(headBaseY + py + 0.5),
              0, scale, scale, iw * 0.5, ih * 0.5)
          end
          -- Right
          do
            local px = (cfg.right and cfg.right.x) or 0
            local py = (cfg.right and cfg.right.y) or 0
            love.graphics.draw(backgroundMonsterEyeShineImage,
              math.floor(headBaseX + px + 0.5), math.floor(headBaseY + py + 0.5),
              0, scale, scale, iw * 0.5, ih * 0.5)
          end
          love.graphics.setColor(1, 1, 1, 1)
        end
      end
    end
  end
  -- Left overlay background (max spin count panel) + blink overlay
  do
    local lx = math.floor(((spinShake.x or 0) + ((slotBgJitter and slotBgJitter.x) or 0)) + 0.0)
    local ly = math.floor(((slotBgAnim and slotBgAnim.y or 0) + (spinShake.y or 0) + stickyNudgeY + jackpotShakeY + ((slotBgJitter and slotBgJitter.y) or 0)) +
      0.5)

    drawFullScreenAt(backgroundSlotLeftImage, lx, ly)

    if blinkActive then
      local sh = DrawFX.getAlphaMaskTintShader(); love.graphics.setShader(sh)
      sh:send('tintColor',
        { (blinkCol and blinkCol[1]) or 1, (blinkCol and blinkCol[2]) or 1, (blinkCol and blinkCol[3]) or 1, blinkAlpha or
        0 })
      love.graphics.setColor(1, 1, 1, 1)
      drawFullScreenAt(backgroundSlotLeftImage, lx, ly)
      love.graphics.setShader()
    end
  end
  local offY = math.floor(((slotBgAnim and slotBgAnim.y or 0) + (spinShake.y or 0) + pressY + stickyNudgeY + jackpotShakeY + ((slotBgJitter and slotBgJitter.y) or 0)) +
    0.5)
  -- (Moved fireman background draw into renderer; sprite will be drawn after battlefield below)
  if tooltip then tooltip:beginFrame() end
  local L = computeLayout()
  lastLayout = L
  if ui then
    ui._deferSlotBookTooltip = nil
    ui._deferSymbolOddsTooltip = nil
  end

  -- Left area (for clarity; panel will be drawn by slot panel)
  -- drawPanel(L.left.x, L.left.y, L.left.w, L.left.h, 10)

  -- Remove navy GUI frame for slot area; draw directly on background
  -- (Keep grid's own white inner background in render.drawGrid)

  -- Publish grid-wide FX (squash + jitter) so the slot grid synchronizes with the machine
  do
    ui.slot = ui.slot or {}
    local cfg = (ui and ui.slot and ui.slot.lineHitSquash) or {}
    local sp = lastLayout and lastLayout.slotPanel
    local ax, ay
    if sp then
      ax = sp.x + sp.w * 0.5 + (cfg.anchorOffsetX or 0)
      ay = sp.y + sp.h * 0.5 + (cfg.anchorOffsetY or 0)
    else
      ax = (ui and ui.virtual and ui.virtual.W or 0) * 0.5
      ay = (ui and ui.virtual and ui.virtual.H or 0) * 0.5
    end
    local gsx = (slotBgSquash and slotBgSquash.sx) or 1.0
    local gsy = (slotBgSquash and slotBgSquash.sy) or 1.0
    local jx = (slotBgJitter and slotBgJitter.x) or 0
    local jy = (slotBgJitter and slotBgJitter.y) or 0
    ui.slot.gridFX = {
      active = (((slotBgSquash and slotBgSquash.active) or (slotBgJitter and slotBgJitter.active)) or (jackpotShakeY ~= 0)) and
          true or false,
      sx = gsx,
      sy = gsy,
      jx = jx,
      jy = jy,
      ax = ax,
      ay = ay
    }
  end
  -- Shift the grid rectangle vertically by jackpot-driven shake so the slot area visibly moves with the background
  local gridRectShaken = L.grid and { x = L.grid.x, y = L.grid.y + jackpotShakeY, w = L.grid.w, h = L.grid.h } or L.grid
  -- Draw slot symbols (they stick to the slotbackground via ui.slot.bgAnimY)
  drawGrid(gridRectShaken or L.grid)

  -- Blink overlay pass for slot symbols (image masked). Fallback shapes get simple tinted fill.
  if blinkActive and render and render.drawGridBlinkOverlay then
    render.drawGridBlinkOverlay(ui, gridRectShaken or L.grid, slot.grid, loadedAssets, slot.reels, blinkAlpha or 0,
      blinkCol)
  end

  -- Slot shadow overlay: full-screen image designed to match virtual size
  -- Draw ABOVE slot symbols, and sticky with slot background motion
  do
    local msx = slotBgSquash and slotBgSquash.sx or 1
    local msy = slotBgSquash and slotBgSquash.sy or 1
    local offX = math.floor((spinShake.x or 0) + 0.0) + ((slotBgJitter and slotBgJitter.x) or 0)
    local offY = math.floor(((slotBgAnim and slotBgAnim.y or 0) + (spinShake.y or 0) + stickyNudgeY + jackpotShakeY) +
      0.5) + ((slotBgJitter and slotBgJitter.y) or 0)
    -- Use the same anchor as the slot background so squash appears synchronized
    local ax, ay = 0, 0
    if lastLayout and lastLayout.slotPanel then
      local cfg = (ui and ui.slot and ui.slot.lineHitSquash) or {}
      local sp = lastLayout.slotPanel
      ax = sp.x + sp.w * 0.5 + (cfg.anchorOffsetX or 0)
      ay = sp.y + sp.h * 0.5 + (cfg.anchorOffsetY or 0)
    else
      ax = (ui and ui.virtual and ui.virtual.W or 0) * 0.5
      ay = (ui and ui.virtual and ui.virtual.H or 0) * 0.5
    end

    drawFullScreenAtScaledAnchored(backgroundSlotShadowImage, offX, offY, ax, ay, msx, msy)

    -- Show the symbol odds tooltip only while hovering the actual non-transparent monster head pixels.
    local slotBusy = (slot and slot.spin and slot.spin.active)
        or (slot and slot.result and slot.result.winSeq and slot.result.winSeq.active)
        or (slot and slot.result and slot.result.highlightActive)
    local oddsState = ui and ui.symbolOddsTooltipState
    if ui and oddsState and (oddsState.fade or 0) > 0 and not slotBusy then
      local anchor = oddsState.cursor
      local fade = oddsState.fade or 0
      ui._deferSymbolOddsTooltip = function()
        if anchor then
          drawSymbolOddsTooltipPanel(anchor.x, anchor.y, fade)
        end
      end
    end
  end

  -- Draw nudge buttons ABOVE slotshadow.png (and synced with machine motion/squash)
  if L.nudgeBtns and render and render.drawNudgeButtons then
    local jx = (slotBgJitter and slotBgJitter.x) or 0
    local jy = (slotBgJitter and slotBgJitter.y) or 0
    -- Match the slotshadow/machine transform so buttons stay sticky.
    local nx = math.floor(((spinShake.x or 0) + jx) + 0.5)
    local ny = math.floor(((slotBgAnim and slotBgAnim.y or 0) + (spinShake.y or 0) + (stickyNudgeY or 0) + (jackpotShakeY or 0) + jy) +
      0.5)
    -- Store for hit testing to ensure perfect synchronization
    if ui and ui.slot then
      ui.slot.lastNudgeExtraX = nx
      ui.slot.lastNudgeExtraY = ny
    end

    local nudgeEnabled = (ui and ui._nudgeEnabled) == true
    local pulseAlpha = (ui and ui._nudgePulseAlpha) or 0
    local pulseCol = (ui and ui._nudgePulseCol) or { 1, 1, 1 }
    local disabledMul = (ui and ui._nudgeDisabledDimMul) or 0.72

    if swapSh then love.graphics.setShader(swapSh) end
    render.drawNudgeButtons(ui, L.nudgeBtns, loadedAssets, nudgeBtnAnims, {
      dx = nx,
      dy = ny,
      blinkAlpha = blinkAlpha,
      blinkCol = blinkCol,
      nudgeEnabled = nudgeEnabled,
      pulseAlpha = pulseAlpha,
      pulseCol = pulseCol,
      disabledDimMul = disabledMul,
      hoverIdx = (ui and ui._nudgeHoverIdx) or 0,
    })
    if swapSh then love.graphics.setShader() end
  end

  -- Draw spinstick (replaces item spin button). Shows hover outline and triggers spin on click.
  do
    local stick = loadedAssets and loadedAssets.ui and loadedAssets.ui.spinstick
    if stick and stick.image and stick.quads and stick.quads[1] and lastLayout and lastLayout.slotPanel then
      local sp = lastLayout.slotPanel
      local cfg = (ui and ui.spinstick) or {}
      local baseX = sp.x + sp.w + (cfg.offsetX or 4)
      local baseY = sp.y + (cfg.offsetY or 0)
      local jx = (slotBgJitter and slotBgJitter.x) or 0
      local jy = (slotBgJitter and slotBgJitter.y) or 0
      local stickX = math.floor(baseX + (spinShake.x or 0) + jx + 0.5)
      local stickY = math.floor(baseY + (slotBgAnim and slotBgAnim.y or 0) + (spinShake.y or 0) +
        ((ui and ui.slot and ui.slot.stickyOffsetY) or 0) + jackpotShakeY + jy + 0.5)
      -- Advance one-shot animation frame selection (handled in love.update for time; fallback here if needed)
      local totalFrames = stick.frames or #stick.quads
      local curFrame = 1
      if spinStickAnim and spinStickAnim.playing and totalFrames and totalFrames > 1 then
        curFrame = math.max(1, math.min(totalFrames, spinStickAnim.frame or 1))
      end
      local q = stick.quads[curFrame] or stick.quads[1]
      love.graphics.setColor(1, 1, 1, 1)
      love.graphics.draw(stick.image, q, stickX, stickY)
      -- Hover outline (disabled during battle or pre-battle lock)
      local coreActive = (ui and ui._coreSelect and ui._coreSelect.active)
      local modalActive = (battlefield and battlefield.imprintModal and battlefield.imprintModal.active)
      -- Removed msgActive check to allow hover while message is visible
      -- local msgActive = (ui and ui._coreMsg and ui._coreMsg.phase and ui._coreMsg.phase ~= 'idle')
      local tutorialPulse = Tutorial and Tutorial.getSpinStickOutlinePulse and Tutorial.getSpinStickOutlinePulse()
      if (tooltip and tooltip.mouseX and tooltip.mouseY or tutorialPulse) and (not battlefield or battlefield.mode ~= 'battle') and (not spinDisabledByPreBattle()) and not (ui and ui.pauseOverlayState and ui.pauseOverlayState.active) and (not coreActive) and (not modalActive) and not (battlefield and battlefield.gameOver) then
        local tutorialSlotStep = Tutorial and Tutorial.isSlotStep and Tutorial.isSlotStep()
        local vx = (tutorialSlotStep and ui and ui._tutorialCursorX) or (tooltip and tooltip.mouseX)
        local vy = (tutorialSlotStep and ui and ui._tutorialCursorY) or (tooltip and tooltip.mouseY)
        local tutorialAllowsSpin = (not tutorialSlotStep) or (Tutorial and Tutorial.canSpin and Tutorial.canSpin())
        local forceTutorialOutline = tutorialPulse ~= nil
        if tutorialAllowsSpin and (forceTutorialOutline or hitTestSpinStick(vx, vy)) then
          local sh = DrawFX.getBtnHoverOutlineShader()
          love.graphics.setShader(sh)
          -- Compute texelStep for frame; since we draw via quad, use full image dimensions
          local iw, ih = stick.iw, stick.ih
          sh:send('texelStep', { 1.0 / iw, 1.0 / ih })
          sh:send('outlineColor', { 1, 1, 1, tutorialPulse and tutorialPulse.alpha or 1.0 })
          sh:send('threshold', 0.01)
          sh:send('radiusPx', tutorialPulse and tutorialPulse.radius or 2.0)
          love.graphics.setColor(1, 1, 1, 1)
          love.graphics.draw(stick.image, q, stickX, stickY)
          love.graphics.setShader()
        end
      end
      -- Sandbox debug: visualize and drag the expanded hit area rectangle
      if battlefield and battlefield.sandboxMode and (not battlefield or battlefield.mode ~= 'battle') then
        local frameW, frameH = stick.frameW, stick.frameH
        local cfg = ui and ui.spinstick or {}
        local exAll = tonumber(cfg.hitExpandPx or 0) or 0
        local exX = tonumber(cfg.hitExpandX or exAll) or 0
        local exY = tonumber(cfg.hitExpandY or exAll) or 0
        local offX = tonumber(cfg.hitOffsetX or 0) or 0
        local offY = tonumber(cfg.hitOffsetY or 0) or 0
        local hx0 = stickX + offX
        local hy0 = stickY + offY
        local rw = frameW + exX * 2
        local rh = frameH + exY * 2
        love.graphics.setColor(0, 1, 0, 0.12)
        love.graphics.rectangle('fill', math.floor(hx0 - exX + 0.5), math.floor(hy0 - exY + 0.5), rw, rh)
        love.graphics.setColor(0.1, 0.95, 0.2, 0.9)
        love.graphics.rectangle('line', math.floor(hx0 - exX + 0.5), math.floor(hy0 - exY + 0.5), rw, rh)
        love.graphics.setColor(1, 1, 1, 1)
      end
    end
  end

  -- Book icons overlay: draw above the slot machine (shadow first, then book),
  -- positioned at the slot panel bottom-center with sticky offsets and config
  do
    local info = getBookIconDrawParams()
    if info then
      local dim = 1
      do
        local st = ui and ui.pauseOverlayState
        if st then
          local cfg = ui and ui.pauseOverlay or {}
          local hiddenY = (cfg and cfg.hiddenY) or -((ui and ui.virtual and ui.virtual.H) or 128)
          local visibleY = (cfg and cfg.visibleY) or 0
          local oy = math.floor((st.y or 0) + 0.5)
          local denom = math.max(1, math.abs(visibleY - hiddenY))
          local p = math.max(0, math.min(1, (oy - hiddenY) / denom))
          dim = 1 - 0.5 * p
        end
      end
      love.graphics.setColor(dim, dim, dim, 1)
      -- Draw shadow first (hidden when stone mode is active)
      local _stoneMode = ui and ui._stoneActivated and ui._stoneActivated.active
      if not _stoneMode then
        love.graphics.draw(info.shadow, info.dx, info.dy, 0, info.scale, info.scale)
      end
      -- Then draw the book icon above
      love.graphics.draw(info.book, info.dx, info.dy, 0, info.scale, info.scale)
      -- Stone active: draw rainbow outline around book border
      do
        local sa = ui and ui._stoneActivated
        if sa and sa.active then
          local sh = DrawFX.getRainbowOutlineShader()
          love.graphics.setShader(sh)
          local iw, ih = info.bw, info.bh
          local sxEff, syEff = info.scale, info.scale
          sh:send('texelStep', { 1.0 / (math.max(1, iw) * sxEff), 1.0 / (math.max(1, ih) * syEff) })
          sh:send('threshold', 0.01)
          local rpx = (ui and ui.slotBookIcon and ui.slotBookIcon.stoneOutlineRadiusPx)
              or (ui and ui.slotBookIcon and ui.slotBookIcon.outlineRadiusPx) or 2.5
          sh:send('radiusPx', rpx)
          sh:send('u_time', love.timer.getTime())
          love.graphics.setColor(1, 1, 1, 1)
          love.graphics.draw(info.book, info.dx, info.dy, 0, info.scale, info.scale)
          love.graphics.setShader()
        end
      end
      -- If slot machine is in broken-blink state, tint the book and shadow with the same blink overlay
      if blinkActive then
        local sh = DrawFX.getAlphaMaskTintShader(); love.graphics.setShader(sh)
        sh:send('tintColor',
          { (blinkCol and blinkCol[1]) or 1, (blinkCol and blinkCol[2]) or 1, (blinkCol and blinkCol[3]) or 1, blinkAlpha or
          0 })
        love.graphics.setColor(dim, dim, dim, 1)
        if not _stoneMode then
          love.graphics.draw(info.shadow, info.dx, info.dy, 0, info.scale, info.scale)
        end
        love.graphics.draw(info.book, info.dx, info.dy, 0, info.scale, info.scale)
        love.graphics.setShader()
      end
      -- Hover outline + probability tooltip (always enabled when mouse is over, even during battle)
      local modalActive = (battlefield and battlefield.imprintModal and battlefield.imprintModal.active)
      if tooltip and tooltip.mouseX and tooltip.mouseY and not (ui and ui.pauseOverlayState and ui.pauseOverlayState.active) and (not modalActive) and not (battlefield and battlefield.gameOver) then
        local vx, vy = tooltip.mouseX, tooltip.mouseY
        local hovered = hitTestBookIconAlpha(vx, vy)
        if hovered then
          -- Outline around book sprite in screen pixels
          local sh = DrawFX.getImageOutlineShader()
          love.graphics.setShader(sh)
          local iw, ih = info.bw, info.bh
          local sxEff, syEff = info.scale, info.scale
          sh:send('texelStep', { 1.0 / (math.max(1, iw) * sxEff), 1.0 / (math.max(1, ih) * syEff) })
          sh:send('outlineColor', { 237 / 255, 230 / 255, 243 / 255, 1.0 })
          sh:send('threshold', 0.01)
          local rpx = (ui and ui.slotBookIcon and ui.slotBookIcon.outlineRadiusPx) or 2.5
          sh:send('radiusPx', rpx)
          love.graphics.setColor(1, 1, 1, 1)
          love.graphics.draw(info.book, info.dx, info.dy, 0, info.scale, info.scale)
          love.graphics.setShader()
        end
        -- Tooltip: list probabilities vertically in order W, S, A, M, H, D
        do
          -- Use fade alpha like unit tooltips (updated in love.update)
          local fade = (ui and ui.slotBookIconState and ui.slotBookIconState.fade) or (hovered and 1 or 0)
          if fade and fade > 0 then
            local function drawSlotBookTooltipPanel()
            local ug = (constants and constants.unitGrades)
            local order = (ug and ug.order) or { 'normal', 'advanced', 'rare', 'legendary', 'prism' }
            local labels = (ug and ug.labels) or {}
            local probs = (ug and ug.probabilities) or {}
            local colors = (ug and ug.colors) or {}

            -- Override probabilities with stone's probabilities when stone is activated
            do
              local sa = ui and ui._stoneActivated
              if sa and sa.active and sa.probs then
                probs = sa.probs
              end
            end

            local font = (ui and ui.tooltip and ui.tooltip.font) or ui.font
            if font then love.graphics.setFont(font) end
            local function measureSlotBookText(text)
              local mixedMeasure = rawget(_G, 'measureChineseMixedTextWidth')
              if type(mixedMeasure) == 'function' then
                local ok, w = pcall(mixedMeasure, text, font)
                if ok and type(w) == 'number' then return w end
              end
              return font and font:getWidth(text) or 0
            end
            local pad = (ui and ui.tooltip and ui.tooltip.padPx) or math.floor(6 * (ui.scale or 1) + 0.5)
            local rowGap = (ui and ui.slotBookIcon and ui.slotBookIcon.tooltipRowGapPx)
                or math.floor(4 * (ui.scale or 1) + 0.5)
            local textH = (font and font:getHeight() or 8)
            -- Gap between grade label and percentage text
            local labelGap = (ui and ui.slotBookIcon and ui.slotBookIcon.tooltipIconGapPx)
                or math.floor(12 * (ui.scale or 1) + 0.5)
            local lockImage = loadedAssets and loadedAssets.ui and loadedAssets.ui.slotLock
            local lockScale = lockImage and ((ui and ui.slotBookIcon and ui.slotBookIcon.tooltipLockScale) or 1.0) or 1
            local lockW = lockImage and math.floor(lockImage:getWidth() * lockScale + 0.5)
                or math.max(9, math.floor(textH * 0.95 + 0.5))
            local lockH = lockImage and math.floor(lockImage:getHeight() * lockScale + 0.5)
                or math.max(9, math.floor(textH * 0.90 + 0.5))
            local function fmtBookPercent(p)
              p = tonumber(p) or 0
              local nearest = math.floor(p + 0.5)
              if math.abs(p - nearest) < 0.05 then
                return string.format("%d%%", nearest)
              end
              return string.format("%.1f%%", p)
            end
 
            -- Measure rarity rows only; symbol odds are drawn on symbolodds.png instead.
            local rows = {}
            local contentW, contentH = 0, 0
            local maxLabelW = 0
            for _, k in ipairs(order) do
              local label = lang.getGradeLabel(k, labels[k] or k, _G.currentGameLang or 'ko')
              local lw = measureSlotBookText(label)
              maxLabelW = math.max(maxLabelW, lw)
            end

            local gradeContentW, gradeContentH = 0, 0
            for _, k in ipairs(order) do
              local p = (probs[k] or 0) * 100
              local pct = fmtBookPercent(p)
              local locked = (p <= 0) or (pct == '0%') or (pct == '0.0%')

              local label = lang.getGradeLabel(k, labels[k] or k, _G.currentGameLang or 'ko')
              local tw = locked and lockW or measureSlotBookText(pct)
              local rowH = locked and math.max(textH, lockH) or textH
              local rowW = maxLabelW + labelGap + tw
              gradeContentW = math.max(gradeContentW, rowW)
              gradeContentH = gradeContentH + rowH
              table.insert(rows,
                {
                  key = k,
                  label = label,
                  color = colors[k] or { 1, 1, 1, 1 },
                  text = pct,
                  locked = locked,
                  rowH = rowH,
                  rowW = rowW,
                  tw =
                      tw
                })
            end
            gradeContentH = gradeContentH + math.max(0, #rows - 1) * rowGap

            local symbolRows = {}
            local symbolOrder = {
              { key = 'W', iconKey = 'W' },
              { key = 'A', iconKey = 'A' },
              { key = 'S', iconKey = 'S' },
              { key = 'H', iconKey = 'H' },
              { key = 'M', iconKey = 'M' },
              { key = 'D', iconKey = 'D' },
              { key = 'Joker', iconKey = 'joker_tooltip' },
            }
            local symbolWeights = (constants and constants.slot and constants.slot.symbolWeights) or {}
            local baseSum = 0
            for _, it in ipairs(symbolOrder) do
              if it.key ~= 'Joker' then
                baseSum = baseSum + math.max(0, tonumber(symbolWeights[it.key] or 0) or 0)
              end
            end
            local jokerChance = 0
            if slot and slot._coreSpinMods and tonumber(slot._coreSpinMods.jokerChance or 0) then
              jokerChance = tonumber(slot._coreSpinMods.jokerChance or 0) or 0
            else
              local okC, Cores = pcall(require, 'src.game.cores')
              local active = okC and Cores and Cores.getActive and Cores.getActive() or nil
              if type(active) == 'table' then
                for _, inst in ipairs(active) do
                  if inst and inst.key == 'Wildcard' then
                    jokerChance = math.max(jokerChance, 0.03)
                  elseif inst and inst.key == 'JokerSeed' then
                    jokerChance = math.max(jokerChance, 0.02)
                  end
                end
              end
            end
            jokerChance = math.max(0, math.min(0.05, jokerChance or 0))

            local symbolIconGap = math.max(4, math.floor(5 * (ui.scale or 1) + 0.5))
            local symbolContentW, symbolContentH = 0, 0
            local symbolIconSize = math.max(8, math.floor(textH * 0.92 + 0.5))
            for _, it in ipairs(symbolOrder) do
              local p = 0
              if it.key == 'Joker' then
                p = jokerChance * 100
              elseif baseSum > 0 then
                p = (math.max(0, tonumber(symbolWeights[it.key] or 0) or 0) / baseSum) * (1 - jokerChance) * 100
              else
                p = (1 / 6) * (1 - jokerChance) * 100
              end
              local pct = fmtBookPercent(p)
              local icon = (it.key == 'Joker')
                  and (loadedAssets and loadedAssets.tooltipStatIcons and loadedAssets.tooltipStatIcons.joker_tooltip)
                  or (loadedAssets and loadedAssets.iconsSmall and loadedAssets.iconsSmall[it.iconKey])
              local iw, ih = symbolIconSize, symbolIconSize
              local iscale = 1
              if icon then
                local rawW, rawH = icon:getDimensions()
                iscale = math.max(1, math.floor(symbolIconSize / math.max(1, rawH) + 0.5))
                iw, ih = rawW * iscale, rawH * iscale
              end
              local pctW = measureSlotBookText(pct)
              local rowH = math.max(textH, ih)
              local rowW = iw + symbolIconGap + pctW
              symbolContentW = math.max(symbolContentW, rowW)
              symbolContentH = symbolContentH + rowH
              table.insert(symbolRows, { key = it.key, icon = icon, iconScale = iscale, iconW = iw, iconH = ih, text = pct, rowH = rowH })
            end
            symbolContentH = symbolContentH + math.max(0, #symbolRows - 1) * rowGap

            local titleScale = 1
            local titleH = textH
            local titleRuleGap = rowGap + 1
            local titleRowsGap = rowGap + 2
            local titleBlockH = titleH + titleRuleGap + 1 + titleRowsGap
            local rarityTitle = lang.getText('rarity_title', _G.currentGameLang or 'ko')
            gradeContentW = math.max(gradeContentW, measureSlotBookText(rarityTitle))
            contentW = gradeContentW
            contentH = titleBlockH + gradeContentH
            local boxW = pad * 2 + contentW
            -- Extra left/right padding (configurable)
            local extraLeft = (ui and ui.slotBookIcon and ui.slotBookIcon.tooltipPadLeftPx) or
                math.floor(2 * (ui.scale or 1) + 0.5)
            local extraRight = (ui and ui.slotBookIcon and ui.slotBookIcon.tooltipPadRightPx) or
                math.floor(2 * (ui.scale or 1) + 0.5)
            boxW = boxW + extraLeft + extraRight
            -- Add extra top/bottom vertical padding (configurable)
            local extraTop = (ui and ui.slotBookIcon and ui.slotBookIcon.tooltipPadTopPx) or
                math.floor(2 * (ui.scale or 1) + 0.5)
            extraTop = math.max(0, extraTop - 1)
            local extraBot = (ui and ui.slotBookIcon and ui.slotBookIcon.tooltipPadBottomPx) or
                math.floor(3 * (ui.scale or 1) + 0.5)
            local boxH = pad * 2 + extraTop + extraBot + contentH
            -- Place above the book; center horizontally over the book; clamp to screen if needed
            local gap = (ui and ui.slotBookIcon and ui.slotBookIcon.tooltipGapPx)
                or math.floor(6 * (ui.scale or 1) + 0.5)
            local bx, by = info.dx, info.dy
            local bw, bh = info.bw * info.scale, info.bh * info.scale
            local px = bx + math.floor((bw - boxW) * 0.5 + 0.5)
            local py = by + bh + gap
            -- Fine placement offsets from config (applied after base placement)
            local offX = (ui and ui.slotBookIcon and ui.slotBookIcon.tooltipOffsetX) or 0
            local offY = (ui and ui.slotBookIcon and ui.slotBookIcon.tooltipOffsetY) or 0
            px = px + offX
            py = py + offY
            -- Clamp within screen bounds
            if px + boxW > (ui.virtual.W - 2) then px = (ui.virtual.W - 2) - boxW end
            if px < 2 then px = 2 end
            if py + boxH > (ui.virtual.H - 2) then py = (ui.virtual.H - 2) - boxH end
            if py < 2 then py = 2 end
            -- Draw panel background only (no border stroke) using the exact same
            -- pixel-rounded corners as unit tooltips (matches radius and pixel size)
            do
              local fx = math.floor(px + 0.5)
              local fy = math.floor(py + 0.5)
              local fc = { 0, 0, 0, math.min(1, 0.85 * fade) }
              if ui and ui.tooltip and ui.tooltip.drawPixelRoundedRect then
                ui.tooltip:drawPixelRoundedRect(fx, fy, boxW, boxH, fc, nil)
              else
                -- Fallback: simple rounded rectangle with config radius
                love.graphics.setColor(fc[1], fc[2], fc[3], fc[4])
                local cornerR = (ui and ui.tooltip and ui.tooltip.cornerRadiusPx) or 6
                love.graphics.rectangle('fill', fx, fy, boxW, boxH, cornerR, cornerR)
              end
            end
            -- Draw lines
            local cx = math.floor(px + pad + extraLeft + 0.5)
            local cy = math.floor(py + pad + extraTop + 0.5)
            local function drawSlotBookLockIcon(x, y, alpha)
              if lockImage then
                love.graphics.setColor(1, 1, 1, alpha or 1)
                love.graphics.draw(lockImage, math.floor(x + 0.5), math.floor(y + 0.5), 0, lockScale, lockScale)
                return
              end

              local w, h = lockW, lockH
              local bodyW = math.max(7, math.floor(w * 0.92 + 0.5))
              local bodyH = math.max(5, math.floor(h * 0.50 + 0.5))
              local bodyX = math.floor(x + (w - bodyW) * 0.5 + 0.5)
              local bodyY = math.floor(y + h - bodyH + 0.5)
              local shackleW = math.max(5, bodyW - 3)
              local shackleH = math.max(4, math.floor(h * 0.48 + 0.5))
              local shackleX = math.floor(x + (w - shackleW) * 0.5 + 0.5)
              local shackleY = math.floor(y + 0.5)
              local stroke = math.max(1, math.floor((ui.scale or 1) + 0.5))

              -- Pixel-lock silhouette: square U-shackle plus a solid rectangular body.
              love.graphics.setColor(0.58, 0.58, 0.58, alpha or 1)
              love.graphics.rectangle('fill', shackleX, shackleY, shackleW, stroke)
              love.graphics.rectangle('fill', shackleX, shackleY, stroke, shackleH)
              love.graphics.rectangle('fill', shackleX + shackleW - stroke, shackleY, stroke, shackleH)
              love.graphics.setColor(0.48, 0.48, 0.48, alpha or 1)
              love.graphics.rectangle('fill', bodyX, bodyY, bodyW, bodyH)
              love.graphics.setColor(0.28, 0.28, 0.28, alpha or 1)
              love.graphics.rectangle('fill', bodyX + math.floor(bodyW * 0.5), bodyY + 2, stroke, math.max(1, bodyH - 3))
            end
            local titleColor = { 0.83, 0.78, 0.64, fade }
            love.graphics.setColor(titleColor)
            local rarityColX = cx
            love.graphics.print(rarityTitle, rarityColX, cy, 0, titleScale, titleScale)
            local ruleY = math.floor(cy + titleH + titleRuleGap + 1 + 0.5)
            love.graphics.setColor(0.35, 0.35, 0.35, 0.8 * fade)
            love.graphics.rectangle('fill', rarityColX, ruleY, gradeContentW, 1)
            cy = cy + titleBlockH

            local gradeY = cy
            for i, row in ipairs(rows) do
              local yTop = gradeY
              local rowH = row.rowH or textH

              -- Label draw
              local lx = rarityColX
              local ly = yTop + math.floor((rowH - textH) * 0.5 + 0.5) - 1
              local c = row.color
              if row.key == 'prism' then
                -- Rainbow effect for Prism
                local t = love.timer.getAtTime and love.timer.getAtTime() or (love.timer.getTime() or 0)
                local phase = (t * 0.5) % 1.0
                local twoPi = 2 * math.pi
                local pr = 0.7 + 0.3 * math.cos(twoPi * (phase + 0.00))
                local pg = 0.7 + 0.3 * math.cos(twoPi * (phase + 0.33))
                local pb = 0.7 + 0.3 * math.cos(twoPi * (phase + 0.66))
                love.graphics.setColor(pr, pg, pb, fade)
              else
                love.graphics.setColor(c[1], c[2], c[3], fade)
              end
              love.graphics.print(row.label, lx, ly)

              -- Text draw (percentage) - aligned to maxLabelW
              local tx = lx + maxLabelW + labelGap
              local ty = ly
              if row.locked then
                drawSlotBookLockIcon(tx, ty + math.floor((textH - lockH) * 0.5 + 0.5), fade)
              else
                -- Use green color (matching stone tooltip style) when stone is active
                local sa2 = ui and ui._stoneActivated
                if sa2 and sa2.active and sa2.probs then
                  love.graphics.setColor(0.6, 1.0, 0.6, fade)
                else
                  love.graphics.setColor(1, 1, 1, fade)
                end
                love.graphics.print(row.text, tx, ty)
              end

              -- Advance to next row
              gradeY = gradeY + rowH + rowGap
            end

            -- Reset color
            love.graphics.setColor(1, 1, 1, 1)
            end
            ui._deferSlotBookTooltip = drawSlotBookTooltipPanel
          end
        end
      end
    end
  end
  do
    local st = ui.jackpotBannerState
    local cfg = ui.jackpotBanner or {}
    if st and st.active and lastLayout and lastLayout.slotPanel and ui.fontJackpot then
      local sp = lastLayout.slotPanel
      local cx = sp.x + sp.w * 0.5 + (cfg.offsetX or 0)
      local cy = sp.y + sp.h * 0.5 + (cfg.offsetY or 0) + jackpotShakeY
      local text = "JACKPOT"
      local font = ui.fontJackpot
      local scale = (ui.fontJackpotScale or 1)
      -- Time since JACKPOT banner started (used by multiple effects)
      local t = st.t or 0
      -- Scale pulse: smooth sine mode (fractional) or item integer step mode
      local scaleEff = scale
      do
        local sp = cfg.scalePulse or {}
        if sp.enabled ~= false then
          local fsp = tonumber(sp.freqHz or 0) or 0
          local phase = tonumber(sp.phase or 0) or 0
          if sp.smooth then
            local amp = tonumber(sp.amp or 0) or 0
            if fsp > 0 and amp ~= 0 then
              local u = 2 * math.pi * (fsp * t + phase)
              local mul = 1 + amp * math.sin(u)
              local minMul = tonumber(sp.minMul or 0)
              if minMul and minMul > 0 then
                mul = math.max(minMul, mul)
              end
              scaleEff = scale * mul
            end
          else
            -- Item integer step pulse
            local step = math.max(0, math.floor((sp.step or 0) + 0.0))
            local duty = math.max(0, math.min(1, tonumber(sp.duty or 0.18) or 0.18))
            if step > 0 and fsp > 0 and duty > 0 then
              local u = fsp * t + phase
              u = u - math.floor(u) -- fract
              if u < duty then
                scaleEff = math.max(1, math.floor(scale + step + 0.0))
              end
            end
          end
        end
      end
      love.graphics.setFont(font)
      -- Envelope for alpha (fade in -> hold -> fade out)
      local fi = cfg.fadeInSec or 0.20
      local ho = cfg.holdSec or 1.00
      local fo = cfg.fadeOutSec or 0.50
      local a = 1
      if t < fi then
        a = math.max(0, math.min(1, t / math.max(0.0001, fi)))
      elseif t < fi + ho then
        a = 1
      else
        local u = (t - fi - ho) / math.max(0.0001, fo)
        a = math.max(0, math.min(1, 1 - u))
      end
      -- Compute centered position
      local tw = font:getWidth(text) * scaleEff
      local th = font:getHeight() * scaleEff
      local x = math.floor(cx - tw * 0.5 + 0.5)
      local y = math.floor(cy - th * 0.5 + 0.5)
      -- Overall baseline vertical shake (additive to per-letter wave)
      do
        local shk = cfg.shake or {}
        if shk.enabled ~= false then
          local amp = math.max(0, tonumber(shk.ampPx or 0) or 0)
          local f = tonumber(shk.freqHz or 0) or 0
          if amp > 0 and f > 0 then
            local dy = math.sin(2 * math.pi * f * t) * amp
            if shk.quantize then
              local step = math.max(1, math.floor(shk.pixelStep or 1 + 0.0))
              dy = step * math.floor(dy / step + 0.5)
            end
            y = y + math.floor(dy + 0.5)
          end
        end
      end
      -- Per-letter wave draw (shadow -> outline -> fill), centered overall
      local wave = cfg.wave or { ampPx = 3, freqHz = 4.0, phaseShift = 0.45 }
      local amp = math.max(0, wave.ampPx or 0)
      local f = wave.freqHz or 0
      local ps = wave.phaseShift or 0.45
      local perDelay = wave.perCharDelaySec -- when set, use sequential "piano" mode
      local bounceDur = wave.bounceDurSec or 0.28
      local restDur = wave.restDurSec or 0.00
      local x0 = x
      for i = 1, #text do
        local ch = text:sub(i, i)
        local cw = font:getWidth(ch) * scaleEff
        local dyOff = 0
        if amp > 0 then
          if perDelay and perDelay > 0 then
            -- Piano mode: letters bounce one-by-one from left to right like piano keys
            local n = #text
            local cycle = n * perDelay + bounceDur + restDur
            local tt = (cycle > 0) and (t % cycle) or t
            local startT = (i - 1) * perDelay
            local li = tt - startT
            if li >= 0 and li < bounceDur then
              local u = li / math.max(0.0001, bounceDur) -- 0..1 within bounce
              -- Smooth up and down: sin(pi*u) gives 0->1->0
              local y = math.sin(math.pi * u) * amp
              -- Move UP first (negative Y in screen coords), then settle back
              dyOff = -math.floor(y + 0.5)
            else
              dyOff = 0
            end
          else
            -- Item sine wave mode (continuous)
            if f > 0 then
              local phase = 2 * math.pi * (f * t - (i - 1) * ps)
              -- Move UP first instead of down
              dyOff = -math.floor(math.sin(phase) * amp + 0.5)
            end
          end
        end
        local cxp = math.floor(x0 + 0.5)
        local cyp = math.floor(y + dyOff + 0.5)
        -- Shadow per-letter
        if cfg.shadow and cfg.shadow.color then
          local sc = cfg.shadow.color
          local sdx = cfg.shadow.dx or 1
          local sdy = cfg.shadow.dy or 1
          love.graphics.setColor(sc[1], sc[2], sc[3], (sc[4] or 1) * a)
          love.graphics.print(ch, cxp + sdx, cyp + sdy, 0, scaleEff, scaleEff)
        end
        -- Outline per-letter (8-direction)
        if cfg.outline and cfg.outline.color then
          local oc = cfg.outline.color
          local r = math.max(1, math.floor((cfg.outline.radiusPx or 1) + 0.5))
          love.graphics.setColor(oc[1], oc[2], oc[3], (oc[4] or 1) * a)
          love.graphics.print(ch, cxp - r, cyp, 0, scaleEff, scaleEff)
          love.graphics.print(ch, cxp + r, cyp, 0, scaleEff, scaleEff)
          love.graphics.print(ch, cxp, cyp - r, 0, scaleEff, scaleEff)
          love.graphics.print(ch, cxp, cyp + r, 0, scaleEff, scaleEff)
          love.graphics.print(ch, cxp - r, cyp - r, 0, scaleEff, scaleEff)
          love.graphics.print(ch, cxp - r, cyp + r, 0, scaleEff, scaleEff)
          love.graphics.print(ch, cxp + r, cyp - r, 0, scaleEff, scaleEff)
          love.graphics.print(ch, cxp + r, cyp + r, 0, scaleEff, scaleEff)
        end
        -- Fill per-letter
        do
          local c = cfg.color or { 1, 1, 1, 1 }
          love.graphics.setColor(c[1], c[2], c[3], (c[4] or 1) * a)
          love.graphics.print(ch, cxp, cyp, 0, scaleEff, scaleEff)
        end
        -- Foil overlay per-letter (additive), masked by glyph alpha
        do
          local fc = cfg.foil or {}
          local alpha = (fc.alpha or 0) * a
          if alpha and alpha > 0 then
            local sh = DrawFX.getPrismFoilShader()
            love.graphics.setShader(sh)
            local ang = ((fc.angleDeg or 20) * math.pi / 180)
            local dirx, diry = math.cos(ang), math.sin(ang)
            sh:send('u_time', love.timer.getTime() % 10000)
            sh:send('u_alpha', alpha)
            sh:send('u_dir', { dirx, diry })
            sh:send('u_cycle', (fc.cycleSec or 4.0))
            sh:send('u_scale', (fc.scale or 2.5))
            local grain = fc.grain or {}
            local film = fc.film or {}
            sh:send('u_grainScale', (grain.scale or 3.0))
            sh:send('u_grainAmp', (grain.amp or 0.20))
            sh:send('u_filmFreq', (film.freq or 2.0))
            sh:send('u_filmAmp', (film.amp or 0.25))
            sh:send('u_specular', (fc.specular or 0.35))
            sh:send('u_fresnelPow', (fc.fresnelPow or 2.5))
            sh:send('u_colorGain', (fc.colorGain or 1.0))
            sh:send('u_saturation', (fc.saturation or 1.0))
            sh:send('u_mixBP', (fc.mixBP or 0.55))
            -- For font glyphs via print, we don't have per-glyph frame UVs; leave zeros to use tc
            sh:send('u_frameUV', { 0, 0, 0, 0 })
            love.graphics.setColor(1, 1, 1, 1)
            -- Use standard alpha blending so foil tints the white fill instead of clipping to white
            love.graphics.print(ch, cxp, cyp, 0, scaleEff, scaleEff)
            love.graphics.setShader()
          end
        end
        x0 = x0 + cw
      end
      love.graphics.setColor(1, 1, 1, 1)
    end
  end

  -- Draw purchased item panels and icons behind paperfront, left-to-right
  do
    if ui then ui._itemHoverDef = nil end
    if ui then ui._tutorialPurchasedItemRect = nil end
    local list = ui and ui._itemPurchased
    local imgPanel = backgroundItemPanelImage
    local imgShadow = backgroundItemPanelShadowImage
    if imgPanel then
      -- Initialize hover states and time base
      ui._itemPanelHover = ui._itemPanelHover or {}
      local now = love.timer and love.timer.getTime and love.timer.getTime() or 0
      local lastT = ui._itemPanelHoverLastT or now
      local dtHover = math.max(0, now - lastT)
      ui._itemPanelHoverLastT = now
      local cfg = (ui and ui.itemInventory) or {}
      local pc = cfg.panel or {}
      local ic = cfg.icon or {}
      -- Determine anchor position (support battlefield/screen bottom anchoring)
      local scale = pc.scale or 1
      local iw, ih = imgPanel:getWidth(), imgPanel:getHeight()
      local baseX, baseY
      if pc.anchor == 'battlefield-bottom-left' and lastLayout and lastLayout.right then
        local r = lastLayout.right
        baseX = (r.x or 0) + (pc.offsetX or 0)
        baseY = (r.y or 0) + (r.h or 0) - ih * scale - (pc.offsetY or 0)
      elseif pc.anchor == 'screen-bottom-left' and ui and ui.virtual then
        baseX = (pc.x or 0) + (pc.offsetX or 0)
        baseY = (ui.virtual.H or 0) - ih * scale - (pc.offsetY or 0)
      else
        baseX = (pc.x or 20)
        baseY = (pc.y or 90)
      end
      local x = math.floor(baseX + 0.5)
      local y = math.floor(baseY + 0.5)
      local gapX = pc.gapX or 8
      -- Horizontal step between panels
      -- (uses panel width at current scale plus configured gap)
      local iw_full = math.floor(iw * scale + 0.5)
      local step = math.floor(iw_full + gapX + 0.5)
      do
        local brokenImg = backgroundItemPanelBrokenImage
        if brokenImg then
          love.graphics.setColor(1, 1, 1, 1)
          local sox = math.floor((pc.shadowOffsetX or 0) + 0.5)
          local soy = math.floor((pc.shadowOffsetY or 0) + 0.5)
          local capacity = getItemInventoryCapacity()
          for blockedSlot = capacity, 7 do
            local bx = x + step * blockedSlot
            love.graphics.draw(brokenImg, bx, y, 0, scale, scale)
            if imgShadow then
              love.graphics.draw(imgShadow, bx + sox, y + soy, 0, scale, scale)
            end
          end
        end
      end
      -- Lazy require for item icon loader
      local okItem, Item = pcall(require, 'src.game.item')
      local n = math.min((list and #list) or 0, getItemInventoryCapacity())
      local hoveredItemDef = nil
      local hoveredItemKey = nil
      for i = 1, n do
        local def = list[i]
        if def then
          local slotIndex = i - 1

          -- Per-panel stable key (prevents state-sharing across duplicate defs)
          local keyArr = ui._itemPurchasedKeys or {}
          local key = keyArr[i] or def
          local panelImg = imgPanel
          local panelData = backgroundItemPanelData
          -- Cooldown config reference (used for shadow greyout factor)
          local cdCfg = pc.cooldown or {}
          -- Track whether shadow should be dimmed (same conditions as panel greyout)
          local shadowDim = false
          -- Apply shake if delete mode is active
          local shakeX, shakeY = 0, 0
          if ui and ui._deleteMode then
            local t = love.timer.getTime()
            -- Use stable key number for randomization if available, else index
            local kNum = i
            if type(key) == 'string' and key:sub(1, 1) == 'p' then
              kNum = tonumber(key:sub(2)) or i
            end
            -- Randomize frequency and phase per panel for chaotic "buzzing" feel
            local myFreq = 20 + (kNum * 13 % 15)
            local amp = 0.8
            local phaseX = kNum * 1234.567
            local phaseY = kNum * 8765.432
            shakeX = math.sin(t * myFreq + phaseX) * amp
            shakeY = math.cos(t * (myFreq * 0.8) + phaseY) * amp
          end

          -- Apply delayed shift offset if a deletion occurred to the left
          local shiftOffset = 0
          if ui and ui._itemShift then
            local s = ui._itemShift
            if i >= s.index then
              local t = love.timer.getTime()
              local dt = t - s.startTime
              local dir = 1
              if dt < s.delay then
                -- Wait phase: keep full offset
                shiftOffset = s.step * dir
              elseif dt < s.delay + s.dur then
                -- Slide phase
                local u = (dt - s.delay) / s.dur
                local e = 1 - (1 - u) * (1 - u) * (1 - u) -- ease out cubic
                shiftOffset = s.step * dir * (1 - e)
              else
                -- Done
                shiftOffset = 0
              end
            end
          end

          local dx = x + step * slotIndex + shakeX + shiftOffset
          local dyBase = y + shakeY
          -- Pixel-accurate hover test on the panel sprite (alpha > threshold), with exclusive winner
          local hovered = false
          local cdActive = false
          do
            local mx = tooltip and tooltip.mouseX or nil
            local my = tooltip and tooltip.mouseY or nil
            local hoveredCandidate = false
            -- Disable hover if blocking screens are active (Core Selection, Settings, or Unit Info Overlay)
            local blockHover = false
            if ui then
              if ui._coreSelect and ui._coreSelect.active then blockHover = true end
              -- Removed _coreMsg check to allow hover while message is visible
              -- if ui._coreMsg and ui._coreMsg.phase ~= 'idle' then blockHover = true end
              if ui.pauseOverlayState and (ui.pauseOverlayState.settingsMode or ui.pauseOverlayState.active) then blockHover = true end
              if ui._infoOverlayUnit then blockHover = true end
              if battlefield and battlefield.gameOver then blockHover = true end
              -- Also block hover during shop mode
              -- if ui._shopMode then blockHover = true end
            end
            if mx and my and panelData and not blockHover then
              local lx = (mx - dx) / scale
              local ly = (my - dyBase) / scale
              if lx >= 0 and ly >= 0 and lx < iw and ly < ih then
                local px = math.floor(lx)
                local py = math.floor(ly)
                local _, _, _, a = panelData:getPixel(px, py)
                if (a or 0) > 0.05 then hoveredCandidate = true end
              end
            end
            -- Track cooldown active but DO NOT disable hover; we still show info and adjust position
            do
              local cds = ui and ui._itemPanelCooldown
              local cst = cds and (cds[key] or cds[def])
              if cst and (not cst.done) then cdActive = true end
            end
            if hoveredCandidate and (not hoveredItemDef) then
              hoveredItemDef = def
              hoveredItemKey = key
            end
            -- Enforce exclusive hover: only the first hit (hoveredItemKey) remains hovered
            hovered = hoveredCandidate and ((hoveredItemKey == nil) or (hoveredItemKey == key))
          end
          -- Smooth hover progress update (dt-based), per item
          local hoverY = 0
          do
            local st = (ui._itemPanelHover and ui._itemPanelHover[key]) or
                (ui._itemPanelHover and ui._itemPanelHover[def])
            if not st then
              st = { u = 0 }; ui._itemPanelHover = ui._itemPanelHover or {}; ui._itemPanelHover[key] = st
            end
            -- Settings overlay active: suppress ALL hover animation/response for item panels
            local settingsActive = ui and ui.pauseOverlayState and ui.pauseOverlayState.active and
                ui.pauseOverlayState.settingsMode
            if settingsActive then
              st.u = 0
              hovered = false
              hoverY = 0
            else
              local inRate = pc.hoverInRate or 12 -- per second
              local outRate = pc.hoverOutRate or 10
              -- If a cooldown panel is not hovered, decay faster so it settles immediately
              if (not hovered) and cdActive then
                local mul = pc.hoverOutRateCooldownMul or 3.5
                outRate = outRate * mul
              end
              local du = (hovered and inRate or -outRate) * dtHover
              st.u = st.u + du
              if st.u < 0 then st.u = 0 elseif st.u > 1 then st.u = 1 end
              -- Hover offset: downward normally; upward when cooldown is active
              local downPx = pc.hoverDownPx or 3
              local upPx = pc.hoverUpOnCooldownPx or downPx
              -- During cooldown, keep the offset direction upward even as u decays, avoiding a pop
              local amp = cdActive and upPx or downPx
              local sign = cdActive and -1 or 1
              hoverY = sign * math.floor(amp * st.u + 0.5)
              -- When not hovered and cooling, snap to rest once visually negligible
              if (not hovered) and cdActive and (math.abs(hoverY) <= 1) then
                hoverY = 0
                st.u = 0
              end
            end
          end
          -- Apply per-item drop animation from configurable start->end offsets (relative to base)
          local dropY = 0
          do
            local drops = ui and ui._itemPanelDrop
            local st = drops and (drops[key] or drops[def])
            if st then
              local dur = math.max(0.001, st.dur or (pc.dropDur or 0.35))
              local u = math.min(1, (st.t or 0) / dur)
              local e = 1 - (1 - u) * (1 - u) * (1 - u)
              local startOff = st.start
              if startOff == nil then
                startOff = (pc.dropStartOffsetPx ~= nil) and pc.dropStartOffsetPx or
                    -((pc.dropOffsetPx or 16))
              end
              local endOff = st.finish
              if endOff == nil then endOff = (pc.dropEndOffsetPx ~= nil) and pc.dropEndOffsetPx or 0 end
              -- Lerp start->end with easing
              dropY = math.floor(startOff + (endOff - startOff) * e + 0.5)
            end
          end
          -- Add click-pop offset (panel + icon only; shadow stays fixed)
          local clickOffY = 0
          do
            local pops = ui and ui._itemPanelClickPop
            local st = pops and (pops[key] or pops[def])
            if st and st.offsetY then
              clickOffY = math.floor(st.offsetY + 0.5)
            end
          end
          local dyPanel = dyBase + dropY + hoverY + clickOffY
          local dyShadow = dyBase + dropY -- shadow does NOT get hover offset
          if def.key == 'SturdyFist' then
            ui._tutorialPurchasedItemRect = {
              x = math.floor(dx + 0.5), y = math.floor(dyPanel + 0.5),
              w = math.floor(iw * scale + 0.5), h = math.floor(ih * scale + 0.5),
            }
          end

          -- Panel-shaped ripple (behind panel)
          do
            local rip = ui and ui._itemPanelShapeRipple and ui._itemPanelShapeRipple[key]
            if rip and rip.t and rip.dur then
              local elapsed = (rip.t or 0) - (rip.delay or 0)
              local u = math.max(0, math.min(1, elapsed / math.max(0.0001, rip.dur)))
              if elapsed >= 0 and u < 1 then
                local cx = dx + (iw * scale) * 0.5
                local cy = dyPanel + (ih * scale) * 0.5

                -- Pixel-art impact: two stepped silhouettes with a fast leading edge.
                local steps = rip.impact and 6 or 8
                local stepIndex = math.floor(u * steps)
                local steppedU = stepIndex / steps

                -- Use solid color silhouette shader
                local sh = DrawFX.getAlphaMaskTintShader()
                love.graphics.setShader(sh)
                love.graphics.setBlendMode('add')

                if rip.impact then
                  local outerAlpha = 0.72 * (1 - u) * (1 - u)
                  local innerAlpha = 0.90 * math.max(0, 1 - u * 1.65)
                  if outerAlpha > 0 then
                    local outerScale = scale * (1 + steppedU * 0.42)
                    sh:send('tintColor', { 0.48, 0.34, 0.58, outerAlpha })
                    love.graphics.draw(panelImg, cx, cy, 0, outerScale, outerScale, iw * 0.5, ih * 0.5)
                  end
                  if innerAlpha > 0 then
                    local innerScale = scale * (1 + steppedU * 0.20)
                    sh:send('tintColor', { 0.94, 0.84, 1.0, innerAlpha })
                    love.graphics.draw(panelImg, cx, cy, 0, innerScale, innerScale, iw * 0.5, ih * 0.5)
                  end
                else
                  local alpha = 0.6 * (1 - u)
                  if alpha > 0 then
                    local rScale = scale * (1 + steppedU * 0.35)
                    sh:send('tintColor', { 0.56, 0.49, 0.60, alpha })
                    love.graphics.draw(panelImg, cx, cy, 0, rScale, rScale, iw * 0.5, ih * 0.5)
                  end
                end

                love.graphics.setBlendMode('alpha')
                love.graphics.setShader()
              elseif elapsed >= (rip.dur or 0) then
                ui._itemPanelShapeRipple[key] = nil
              end
            end
          end

          -- Draw panel first, then shadow above it (z-order: panel < shadow)
          local drawScale = scale
          do
            local rip = ui and ui._itemPanelRipple and ui._itemPanelRipple[key]
            if rip and rip.t and rip.dur and not rip.done then
              local u = math.max(0, math.min(1, rip.t / math.max(0.0001, rip.dur)))
              -- Damped oscillation scale pulse: starts >1 then settles to 1
              local freq = 10.5
              local amp = 0.10 -- initial overshoot
              local damp = 4.2
              local pulse = amp * math.exp(-damp * u) * math.sin(freq * u)
              drawScale = scale * (1 + math.max(-0.06, pulse))
            end
          end
          -- Passive item gear background icon disabled per request (00 gear.png 제거)
          if false then
            if not itemPassiveGearIconImage then
              local pg = 'src/sprites/icons/relics icon/item icons/00 gear.png'
              local ig = love.filesystem.getInfo(pg)
              if ig then
                itemPassiveGearIconImage = love.graphics.newImage(pg)
                itemPassiveGearIconImage:setFilter('nearest', 'nearest')
              end
            end
            local gearImg = itemPassiveGearIconImage
            if gearImg then
              local gcfg = {}
              local panelW = iw * scale
              local panelH = ih * scale
              local gscale = (gcfg.scale or 1) * scale
              local gw, gh = gearImg:getWidth(), gearImg:getHeight()
              local drawW = gw * gscale
              local drawH = gh * gscale
              local anchor = gcfg.anchor or 'bottom-center'
              local ax, ay
              if anchor == 'bottom-center' then
                ax = dx + (panelW - drawW) * 0.5
                ay = dyPanel + panelH - drawH
              elseif anchor == 'bottom-left' then
                ax = dx
                ay = dyPanel + panelH - drawH
              elseif anchor == 'bottom-right' then
                ax = dx + panelW - drawW
                ay = dyPanel + panelH - drawH
              elseif anchor == 'center' then
                ax = dx + (panelW - drawW) * 0.5
                ay = dyPanel + (panelH - drawH) * 0.5
              elseif anchor == 'top-center' then
                ax = dx + (panelW - drawW) * 0.5
                ay = dyPanel
              elseif anchor == 'top-left' then
                ax = dx
                ay = dyPanel
              elseif anchor == 'top-right' then
                ax = dx + panelW - drawW
                ay = dyPanel
              else
                ax = dx + (panelW - drawW) * 0.5
                ay = dyPanel + panelH - drawH
              end
              ax = ax + (gcfg.offsetX or 0)
              ay = ay + (gcfg.offsetY or 0)
              local alpha = (gcfg.alpha or 1)
              love.graphics.setColor(1, 1, 1, alpha)
              love.graphics.draw(gearImg, math.floor(ax + 0.5), math.floor(ay + 0.5), gcfg.rotation or 0, gscale, gscale)
            end
          end
          love.graphics.setColor(1, 1, 1, 1)
          local isStone = def and def.id and type(def.id) == 'string' and def.id:sub(1, 6) == 'stone_'
          local isUncommonItem = def and def.rarity == 'U' and not isStone
          if (isStone or isUncommonItem) and _stonePassivePanelShader then
            love.graphics.setShader(_stonePassivePanelShader)
            _stonePassivePanelShader:send('cIn1', { 98 / 255, 85 / 255, 101 / 255 })
            _stonePassivePanelShader:send('cIn2', { 57 / 255, 44 / 255, 58 / 255 })
            if isUncommonItem then
              _stonePassivePanelShader:send('cOut1', { 110 / 255, 138 / 255, 111 / 255 })
              _stonePassivePanelShader:send('cOut2', { 62 / 255, 90 / 255, 63 / 255 })
            else
              _stonePassivePanelShader:send('cOut1', { 0.333, 0.396, 0.333 })
              _stonePassivePanelShader:send('cOut2', { 0.173, 0.227, 0.173 })
            end
          end
          love.graphics.draw(panelImg, dx, dyPanel, 0, drawScale, drawScale)
          if isStone or isUncommonItem then love.graphics.setShader() end
          -- Ripple rings (behind icon, above panel)
          do
            local rip = ui and ui._itemPanelRipple and ui._itemPanelRipple[key]
            if rip and rip.t and rip.dur and not rip.done then
              local u = math.max(0, math.min(1, rip.t / math.max(0.0001, rip.dur)))
              local cx = dx + (iw * scale) * 0.5
              local cy = dyPanel + (ih * scale) * 0.5
              local baseR = math.min(iw, ih) * scale * 0.30
              local ringCount = 3
              love.graphics.setBlendMode('add')
              for rgi = 1, ringCount do
                local ru = (u + (rgi - 1) * 0.10)
                if ru <= 1.2 then
                  local radius = baseR + (ru * (iw * scale * 0.55))
                  local fade = math.max(0, 1 - ru)
                  local thickness = 1 + (1 - fade) * 2
                  love.graphics.setColor(0.85, 0.90, 1.0, 0.22 * fade)
                  -- Draw ring as multiple thin circles for a soft watery edge
                  for tix = 0, thickness do
                    love.graphics.circle('line', math.floor(cx + 0.5), math.floor(cy + 0.5), radius + tix, 32)
                  end
                end
              end
              love.graphics.setBlendMode('alpha')
              love.graphics.setColor(1, 1, 1, 1)
            end
          end
          -- (shadow deferred until after cooldown mask so it stays visible during cooldown)
          -- Cooltime base sprite suppressed (pink hidden); only fill drawn.
          -- Draw relic icon above the panel
          if okItem and Item and type(Item.getIcon) == 'function' then
            local icon = Item.getIcon(def)
            if icon then
              local iscale = (def and def.iconScale) or ic.scale or 1
              local ox = math.floor((ic.offsetX or 0) + 0.5)
              local oy = math.floor((ic.offsetY or 0) + 0.5)
              local px = dx + ox
              local py = dyPanel + oy
              if ic.center then
                local pw = iw * scale
                local iw2 = icon:getWidth() * iscale
                px = dx + math.floor((pw - iw2) / 2 + 0.5) + ox
              end
              love.graphics.setColor(1, 1, 1, 1)
              love.graphics.draw(icon, px, py, 0, iscale, iscale)
            end
          end
          -- Cooldown / disabled overlay darkening (panel alpha mask) drawn AFTER shadow (doesn't cover shadow)
          -- NOTE: 실제 쿨타임 시간 진행은 전투 중에만 main 루프에서 st.t를 증가시킨다.
          local shadowDimCooldown = false
          do
            local cds = ui and ui._itemPanelCooldown
            local st = cds and (cds[key] or cds[def])
            local cdCfg = pc.cooldown or {}
            local inBattle = (battlefield and battlefield.mode == 'battle')
            local onCooldown = st and (not st.done)
            local isStoneItem = def and def.id and type(def.id) == 'string' and def.id:sub(1, 6) == 'stone_'
            -- 쿨타임 처리와 일반 회색(비활성/패시브) 처리 분리
            if onCooldown then
              local dur = math.max(0.0001, (st and st.dur) or cdCfg.durSec or 0)
              local u = math.max(0, math.min(1, (st and st.t or 0) / dur))
              local remain = 1 - u
              -- 패널 전체 어둡기 (쿨타임 중에만)
              do
                local baseAlpha = cdCfg.baseAlpha or 0.40
                love.graphics.setColor(0, 0, 0, baseAlpha)
                if (isStoneItem or isUncommonItem) and _stonePassivePanelShader then
                  love.graphics.setShader(_stonePassivePanelShader)
                end
                love.graphics.draw(panelImg, dx, dyPanel, 0, scale, scale)
                if isStoneItem or isUncommonItem then love.graphics.setShader() end
                love.graphics.setColor(1, 1, 1, 1)
              end
              shadowDim = true
              shadowDimCooldown = true
              -- 진행 바 (쿨타임 중 & 패시브 제외)
              do
                local bbox = backgroundItemPanelCooltimeBBox
                local spans = backgroundItemPanelCooltimeRowSpans
                if bbox and spans and #spans > 0 then
                  local totalRows = #spans
                  local rowsToFill = math.min(totalRows, math.floor(totalRows * remain + 0.5))
                  if rowsToFill > 0 then
                    local col = cdCfg.progressColor or cdCfg.color or { 0, 0, 0, 1 }
                    local alpha = cdCfg.progressAlpha or cdCfg.alpha or 0.45
                    love.graphics.setColor(col[1] or 0, col[2] or 0, col[3] or 0, alpha)
                    local cOffY = (pc and pc.cooltimeOffsetY) or 0
                    for ri = 1, rowsToFill do
                      local rs = spans[ri]
                      local rowY = rs.y
                      local yPix = dyPanel + cOffY + (rowY * scale)
                      for _, seg in ipairs(rs.segments) do
                        local sxPix = dx + seg.start * scale
                        local wPix = (seg.finish - seg.start + 1) * scale
                        love.graphics.rectangle('fill', sxPix, yPix, wPix, scale)
                      end
                    end
                    love.graphics.setColor(1, 1, 1, 1)
                  end
                end
              end
            elseif isStoneItem and inBattle then
              -- 스톤 패널은 전투에서만 greyout
              local baseAlpha = cdCfg.baseAlpha or 0.40
              love.graphics.setColor(0, 0, 0, baseAlpha)
              if (isStoneItem or isUncommonItem) and _stonePassivePanelShader then
                love.graphics.setShader(_stonePassivePanelShader)
              end
              love.graphics.draw(panelImg, dx, dyPanel, 0, scale, scale)
              if isStoneItem or isUncommonItem then love.graphics.setShader() end
              love.graphics.setColor(1, 1, 1, 1)
              shadowDim = true
            end
          end
          -- Draw shadow after dark/overlay; apply proper grey darkening when shadowDim
          if imgShadow then
            local sox = math.floor((pc.shadowOffsetX or 0) + 0.5)
            local soy = math.floor((pc.shadowOffsetY or 0) + 0.5)
            local shadowCfg = pc.shadow or {}
            local shadowImage = (isUncommonItem and backgroundItemPanelShadowUncommonImage) or imgShadow
            if shadowDim then
              local b
              if shadowDimCooldown then
                -- 쿨타임일 때는 더 어둡게 (0.5)
                b = shadowCfg.greyoutBrightnessCooldown or 0.5
              else
                -- 스톤 패널이 전투 중 비활성일 때는 보통 어둡기 (0.7)
                b = shadowCfg.greyoutBrightness or 0.7
              end
              love.graphics.setColor(b, b, b, 1)
            else
              love.graphics.setColor(1, 1, 1, 1)
            end
            if isStone and _stonePassivePanelShader then
              love.graphics.setShader(_stonePassivePanelShader)
            end
            love.graphics.draw(shadowImage, dx + sox, dyShadow + soy, 0, scale, scale)
            if isStone then love.graphics.setShader() end
          end
        end
      end
      ui._itemHoverDef = hoveredItemDef
      if hoveredItemDef then ui._itemHoverSource = 'inventory' end
    end

    -- Draw deleting item panels (animating out)
    do
      local list = ui and ui._itemDeleting
      if list and #list > 0 and imgPanel then
        local now = love.timer and love.timer.getTime and love.timer.getTime() or 0
        local i = 1
        while i <= #list do
          local item = list[i]
          if not item then
            i = i + 1
          else
            if shadowDim then
            -- Darken shadow instead of lightening: scale brightness down
            -- Use cooldown baseAlpha to drive darkness (higher baseAlpha => darker shadow)
            local baseAlpha = cdCfg and cdCfg.baseAlpha or 0.40
            local darkMul = math.max(0, 1 - baseAlpha * 1.2) -- baseAlpha 0.40 => 0.52
            love.graphics.setColor(darkMul, darkMul, darkMul, 1)
          else
            love.graphics.setColor(1, 1, 1, 1)
          end
          local dt = now - (item.lastT or now)
          item.lastT = now
          item.t = item.t + dt
          if item.t >= item.dur then
            table.remove(list, i)
          else
            local u = item.t / item.dur
            -- Ease out cubic
            local e = 1 - (1 - u) * (1 - u) * (1 - u)
            -- Move up by 40px (no fade out)
            local moveUp = 40 * e
            local alpha = 1 -- No fade out
            local scale = item.scale or 1
            local dx = item.x
            local dy = item.y - moveUp

            love.graphics.setColor(1, 1, 1, alpha)
            love.graphics.draw(imgPanel, dx, dy, 0, scale, scale)

            -- Draw icon if available
            local okItem, Item = pcall(require, 'src.game.item')
            if okItem and Item and type(Item.getIcon) == 'function' then
              local icon = Item.getIcon(item.def)
              if icon then
                local ic = (ui and ui.itemInventory and ui.itemInventory.icon) or {}
                local iscale = (item.def and item.def.iconScale) or ic.scale or 1
                local ox = math.floor((ic.offsetX or 0) + 0.5)
                local oy = math.floor((ic.offsetY or 0) + 0.5)
                local px = dx + ox
                local py = dy + oy
                local iw = imgPanel:getWidth()
                if ic.center then
                  local pw = iw * scale
                  local iw2 = icon:getWidth() * iscale
                  px = dx + math.floor((pw - iw2) / 2 + 0.5) + ox
                end
                love.graphics.setColor(1, 1, 1, alpha)
                love.graphics.draw(icon, px, py, 0, iscale, iscale)
              end
            end
            i = i + 1
          end
          end
        end
        love.graphics.setColor(1, 1, 1, 1)
      end
    end
  end
  -- Battlefield section/shop icons should be drawn below paperfront and battlefield1 sprites
  if render and render.drawBattlefieldSectionIcons and lastLayout and lastLayout.right then
    render.drawBattlefieldSectionIcons(ui, lastLayout.right, loadedAssets)
  end
  -- Draw mainbackgroundpaperfront above icons and mainbackgroundpaper, but below battlefield1 layers
  drawFullScreen(backgroundMainPaperFrontImage)
  -- Draw background above paperfront in shop mode/stone mode
  if ui and (ui._shopMode or ui._stoneMode) then
    if ui._stoneMode then
      ui._stoneT = (ui._stoneT or 0) + love.timer.getDelta()
      if backgroundStoneQuestBackgroundImage then drawFullScreen(backgroundStoneQuestBackgroundImage) end
    else
      ui._stoneT = nil
      if backgroundShopBackgroundImage then drawFullScreen(backgroundShopBackgroundImage) end
      -- Inventory background above base shop background
      if backgroundShopInvenBackgroundImage then
        if ui and ui._deleteMode then
          love.graphics.setColor(0.5, 0.5, 0.5, 1)
        else
          love.graphics.setColor(1, 1, 1, 1)
        end
        -- Manual draw to preserve color (drawFullScreen resets color to white)
        local img = backgroundShopInvenBackgroundImage
        local iw, ih = img:getWidth(), img:getHeight()
        if iw > 0 and ih > 0 then
          if iw == ui.virtual.W and ih == ui.virtual.H then
            love.graphics.draw(img, 0, 0)
          else
            local sx = ui.virtual.W / iw
            local sy = ui.virtual.H / ih
            love.graphics.draw(img, 0, 0, 0, sx, sy)
          end
        end
        love.graphics.setColor(1, 1, 1, 1)
      end
      -- Shopkeeper sprite (4-frame idle) above inventory background
      if render and render.drawShopKeeper then render.drawShopKeeper(ui) end
      -- Info background now drawn inside canvas BEFORE hover text so hover text renders above it
      if backgroundShopInfoBackgroundImage then drawFullScreen(backgroundShopInfoBackgroundImage) end
    end
  end
  -- Battlefield on right (draws battlefield1 layers and the rest, on top of paperfront)
  -- NOTE: Even in shop mode we still draw the battlefield so that
  -- corner scroll and maxunit panels remain visible.
  -- Class selection modal is drawn as a high-res overlay later (same path as main menu UI)
  -- to prevent pixel shimmering/breaking during scaling.
  if ui then
    ui._classSelectHighResOverlay = (battlefield and battlefield.classSelect) and true or nil
  end
  drawBattlefield(L.right)
  if ui and ui._deferSlotBookTooltip then
    ui._deferSlotBookTooltip()
    ui._deferSlotBookTooltip = nil
  end
  drawSpinLeftBackgroundTooltip()
  -- Draw classtitle.png AFTER battlefield1 layers so it appears above them
  do
    local isClassSelect = battlefield and battlefield.classSelect
    local isStoneMode = ui and ui._stoneMode
    if (isClassSelect or isStoneMode) and loadedAssets and loadedAssets.ui and loadedAssets.ui.classTitle and not (ui and ui._classSelectHighResOverlay) then
      -- Fade-in appear for classtitle.png (simple alpha ramp)
      local fadeCfg = (ui and ui.classTitleFade) or { dur = 0.15, startAlpha = 0.0 }
      local tFade = (isClassSelect and battlefield.classSelect.t) or (isStoneMode and (ui._stoneT or 0.5)) or 0
      local dur = fadeCfg.dur or 0.5
      if dur <= 0 then dur = 0.0001 end
      local u = math.min(1, tFade / dur)
      -- Ease optionally (linear by default; override with fadeCfg.ease = 'outCubic')
      local function easeOutCubic(x) return 1 - (1 - x) * (1 - x) * (1 - x) end
      if fadeCfg.ease == 'outCubic' then u = easeOutCubic(u) end
      local alpha = 1.0
      do
        local img = loadedAssets.ui.classTitle
        if img then
          local iw, ih = img:getWidth(), img:getHeight()
          if iw > 0 and ih > 0 then
            love.graphics.setColor(1, 1, 1, alpha)
            if ui and ui.virtual and iw == ui.virtual.W and ih == ui.virtual.H then
              love.graphics.draw(img, 0, 0)
            else
              local sx = (ui and ui.virtual and ui.virtual.W or iw) / iw
              local sy = (ui and ui.virtual and ui.virtual.H or ih) / ih
              love.graphics.draw(img, 0, 0, 0, sx, sy)
            end
            love.graphics.setColor(1, 1, 1, 1)
          end
        end
      end
      -- Overlay configurable title text confined to opaque (alpha>0.05) region of the sprite
      local idata = loadedAssets.ui.classTitleData
      local bounds = loadedAssets.ui.classTitleBounds
      local uiState = ui
      if bounds and uiState and uiState.virtual then
        local vw, vh = uiState.virtual.W, uiState.virtual.H
        local iw, ih = bounds.iw, bounds.ih
        if iw > 0 and ih > 0 then
          -- Full-screen scaling factors (image authored at virtual size usually 1:1; still compute generically)
          local sx = vw / iw
          local sy = vh / ih
          -- Map bounds to screen space
          local bx = math.floor(bounds.x * sx + 0.5)
          local by = math.floor(bounds.y * sy + 0.5)
          local bw = math.floor(bounds.w * sx + 0.5)
          local bh = math.floor(bounds.h * sy + 0.5)
          local cfg = uiState.classTitleText or {}
          local inset = math.max(0, cfg.insetPx or 0)
          bx = bx + inset; by = by + inset; bw = math.max(1, bw - inset * 2); bh = math.max(1, bh - inset * 2)
          -- Choose font (title font preferred)
          local font = uiState.fontTitle or love.graphics.getFont()
          if font then love.graphics.setFont(font) end
          local text = isStoneMode and lang.getText('stone_panel_title', _G.currentGameLang or 'ko') or
          lang.getText('class_promotion', _G.currentGameLang or 'ko')
          local tw = font and font:getWidth(text) or 0
          local th = font and font:getHeight() or 0
          local pad = math.max(0, cfg.maxWidthPadPx or 0)
          local scale = 1
          if cfg.scaleOverride and (cfg.scaleOverride > 0) then
            scale = cfg.scaleOverride
          else
            if tw > (bw - pad) then
              scale = (bw - pad) / math.max(1, tw)
            end
          end
          local tx
          if cfg.align == 'left' then
            tx = bx + pad / 2
          elseif cfg.align == 'right' then
            tx = bx + bw - pad / 2 - tw * scale
          else -- center
            tx = bx + math.floor((bw - tw * scale) / 2 + 0.5)
          end
          local ty = by + math.floor((bh - th * scale) / 2 + 0.5)
          tx = tx + math.floor((cfg.offsetX or 0) + 0.5)
          ty = ty + math.floor(((cfg.offsetY or 0) + (cfg.baselineShiftPx or 0)) + 0.5)
          -- Outline passes
          local outline = cfg.outline or {}
          local oColor = outline.color or { 0, 0, 0, 1 }
          local oThick = math.max(1, outline.thicknessPx or 1)
          local passes = math.max(1, outline.passes or 4)
          local drawDiag = outline.diagonal or false
          love.graphics.setColor(oColor[1], oColor[2], oColor[3], (oColor[4] or 1) * alpha)
          local function drawStroke(dx, dy)
            love.graphics.print(text, tx + dx, ty + dy, 0, scale, scale)
          end
          -- Cardinal directions
          drawStroke(-oThick, 0); drawStroke(oThick, 0); drawStroke(0, -oThick); drawStroke(0, oThick)
          if drawDiag then
            drawStroke(-oThick, -oThick); drawStroke(oThick, oThick); drawStroke(-oThick, oThick); drawStroke(oThick,
              -oThick)
          end
          -- Fill
          local col = cfg.color or { 1, 1, 1, 1 }
          love.graphics.setColor(col[1], col[2], col[3], (col[4] or 1) * alpha)
          love.graphics.print(text, tx, ty, 0, scale, scale)
          love.graphics.setColor(1, 1, 1, 1)
        end
      end
      -- Draw deferred class selection hover preview tooltip ABOVE classtitle.png
      if ui and ui.classSelectHoverPreview and tooltip and tooltip.drawCustom then
        local hp = ui.classSelectHoverPreview
        local ba = battlefield.assets
        local optsAssets = ba
        if ba then
          local mergedAssets = {}
          for k, v in pairs(ba) do
            mergedAssets[k] = v
          end
          local baseTi = ba.tooltipStatIcons or {}
          local ccTi = ba.tooltipStatIconsClassCard
          local ti = {}
          for kk, vv in pairs(baseTi) do
            ti[kk] = vv
          end
          if ccTi then
            for kk, vv in pairs(ccTi) do
              ti[kk] = vv
            end
          end
          mergedAssets.tooltipStatIcons = ti
          optsAssets = mergedAssets
        end
        tooltip:drawCustom(hp.title, hp.iconSym, hp.items, hp.anchorX, hp.anchorY,
          { assets = optsAssets })
        ui.classSelectHoverPreview = nil -- consume for this frame
      end
    end
  end

  -- When modal is active, avoid drawing tooltips above it
  local modalActive = ui and ui._coreSelect and ui._coreSelect.active
  -- Fireman background hover outline (silhouette) on hover; outline only on background
  do
    local hovered = false
    local imprintModalActive = battlefield and battlefield.imprintModal and battlefield.imprintModal.active
    if tooltip and tooltip.mouseX and tooltip.mouseY and battlefield and battlefield.mode ~= 'battle' and not battlefield.classSelect and not (ui and ui._tutorialBlockNonSlot and not ui._tutorialAllowFiremanHover) and not (ui and ui.pauseOverlayState and ui.pauseOverlayState.active) and not (ui and (ui._shopMode or ui._stoneMode)) and not (ui and ui._stoneActivated and ui._stoneActivated.active) and not modalActive and not imprintModalActive then
      local mx, my = tooltip.mouseX, tooltip.mouseY
      hovered = hitTestFiremanSpriteAlpha(mx, my) or hitTestFiremanBackgroundSeatAlpha(mx, my)
    end
    if hovered and loadedAssets and loadedAssets.ui and loadedAssets.ui.firemanBackground then
      local seat = getFiremanRect()
      if seat then
        local pad = math.max(1, math.floor((ui and ui.fireman and ui.fireman.scaleStep or 2)))
        local extraBottom = math.max(0, math.floor((ui and ui.fireman and ui.fireman.shadowExtraPx or 8)))
        local scx = math.floor(seat.x - pad + 0.5)
        local scy = math.floor(seat.y - pad + 0.5)
        local scw = seat.w + pad * 2
        local sch = seat.h + pad * 2 + extraBottom
        love.graphics.setScissor(scx, scy, scw, sch)
        local ox = (ui and ui.firemanShake and ui.firemanShake.jx) or 0
        -- Compute unit pixel scale (match allies) to set outline thickness in screen pixels
        local pixelScale = 1
        do
          local area = lastLayout and lastLayout.right
          if area and loadedAssets and loadedAssets.units then
            local basePx = 32
            local padX = math.floor(10 * ui.scale)
            local gw = area.w - padX * 2
            local gh = area.h - padX * 2 - math.floor(22 * ui.scale)
            local aSize
            if ui.battle and ui.battle.allySize32 and ui.battle.allySize32 > 0 then
              aSize = math.max(basePx, math.floor(ui.battle.allySize32 / basePx) * basePx)
            else
              local targetA = math.floor(math.min(gw, gh) * 0.12 * ((ui.battle and ui.battle.unitScale) or 1))
              local aMul = math.max(1, math.ceil(targetA / basePx))
              aSize = basePx * aMul
            end
            local ref = loadedAssets.units.MiniSwordMan or loadedAssets.units.MiniArcherMan or
                loadedAssets.units.MiniSpearMan
            local frameW = (ref and ref.frameW) or basePx
            pixelScale = math.max(1, aSize / math.max(1, frameW))
          end
        end
        -- Use hover-outline shader with radius in SCREEN pixels equal to unit pixel size
        local sh = DrawFX.getBtnHoverOutlineShader()
        love.graphics.setShader(sh)
        local img = loadedAssets.ui.firemanBackground
        local iw, ih = img:getWidth(), img:getHeight()
        local sx, sy = 1, 1
        sh:send('texelStep', { 1.0 / (iw * sx), 1.0 / (ih * sy) })
        sh:send('outlineColor', { 237 / 255, 230 / 255, 243 / 255, 1.0 })
        sh:send('threshold', 0.01)
        sh:send('radiusPx', pixelScale)
        love.graphics.setColor(1, 1, 1, 1)

        -- Check if max units reached for pulsing zoom effect (sync with render.lua)
        local isMax = false
        if battlefield and ui and ui.maxUnit then
          local count = (battlefield.getOwnedUnitCount and battlefield:getOwnedUnitCount()) or 0
          local maxv = 5 + (upgradeScene.getMaxUnitBonus and upgradeScene.getMaxUnitBonus() or 0)
          if count > maxv then
            isMax = true
          end
        end

        if isMax then
          -- Use cached bounds from render.lua if available, or fallback to center
          local cx, cy
          if ui._firemanBounds then
            cx, cy = math.floor(ui._firemanBounds.cx), math.floor(ui._firemanBounds.cy)
          else
            cx, cy = math.floor(iw * 0.5), math.floor(ih * 0.5)
          end

          local t = love.timer.getTime()
          local scaleBase = 1.0
          local scaleAmp = 0.06
          local scaleSpeed = 10.0
          local s = scaleBase + math.sin(t * scaleSpeed) * scaleAmp

          -- Draw scaled around center to match the sprite pulse
          love.graphics.draw(img, math.floor(ox + cx), math.floor(cy), 0, s, s, cx, cy)
        else
          -- Draw only outline (shader emits just outlineColor); align with horizontal shake
          love.graphics.draw(img, ox, 0, 0, sx, sy)
        end

        love.graphics.setShader()
        love.graphics.setScissor()
      end
    end
  end

  -- Fireman sprite is now drawn inside the battlefield renderer to sit behind modal overlays

  -- Win indicator removed per request

  -- Old fallback button removed: spin button is now entirely sprite-based

  -- Footer hint removed per request

  -- Start button visuals removed: battle auto-starts when ready

  -- Pause overlay: moved to topmost draw pass (see end of love.draw)

  love.graphics.setCanvas({ masterCanvas, stencil = true })

  -- (Moved info background draw after main canvas blit)

  -- Clear screen with black for letterbox bars.
  love.graphics.clear(0, 0, 0, 1)
  love.graphics.setColor(1, 1, 1, 1)
  love.graphics.push()
  love.graphics.translate(screenOffsetX, screenOffsetY)
  love.graphics.scale(screenScaleX or screenScale, screenScaleY or screenScale)
  -- Apply a subtle, short screen shake right after battle starts
  if startShake and startShake.active then
    local u = math.max(0, math.min(1, (startShake.t or 0) / (startShake.dur or 0.2)))
    local amp = (startShake.amp or 1.5) * (1 - u)
    local dx = math.floor((love.math.random() - 0.5) * 2 * amp)
    local dy = math.floor((love.math.random() - 0.5) * 2 * amp)
    love.graphics.translate(dx, dy)
  end
  -- Apply per-line screen shake for 3rd+ winning lines (post-canvas)
  if screenLineShake and screenLineShake.active then
    love.graphics.translate(screenLineShake.x or 0, screenLineShake.y or 0)
  end
  -- Expand canvas blit by GAME_CANVAS_BLIT_BLEED_PX (physical) per edge; letterbox uses same bounds.
  do
    local bleedPx = GAME_CANVAS_BLIT_BLEED_PX
    local scx = screenScaleX or screenScale or 1
    local scy = screenScaleY or screenScale or 1
    local vwDraw = (ui and ui.virtual and ui.virtual.W) or canvas:getWidth()
    local vhDraw = (ui and ui.virtual and ui.virtual.H) or canvas:getHeight()
    local bx = bleedPx / math.max(scx, 1e-4)
    local by = bleedPx / math.max(scy, 1e-4)
    love.graphics.draw(canvas, -bx, -by, 0, (vwDraw + bx * 2) / vwDraw, (vhDraw + by * 2) / vhDraw)
  end

  if _G.Render2 and _G.Render2.drawDpsTitleOverlay then
    _G.Render2.drawDpsTitleOverlay(ui)
  end

  -- Class selection modal: draw as high-res overlay on masterCanvas (NOT on low-res canvas)
  do
    local area = lastLayout and lastLayout.right
    if battlefield and battlefield.classSelect and render and render.drawClassSelectionModal and ui and area and loadedAssets then
      -- Provide a local shadow helper so class selection sprites render with ground shadows
      local Shadow = require('src.ui.shadow')
      local shadowCfg = (ui and ui.battle and ui.battle.shadow) or {}
      local shadowSizeCache = {}
      local unitFootprintCache = {}
      local function getUnitFootprintPx(unit)
        if not unit then return 16 end
        local key = tostring(unit.image)
        local cached = unitFootprintCache[key]
        if cached then return cached end
        local width
        if unit.bounds and unit.bounds.idle and unit.bounds.idle[1] and unit.bounds.idle[1].w then
          width = unit.bounds.idle[1].w
        else
          for _, frames in pairs(unit.bounds or {}) do
            if type(frames) == 'table' and frames[1] and frames[1].w then
              width = frames[1].w
              break
            end
          end
        end
        width = width or unit.frameW or 16
        unitFootprintCache[key] = width
        return width
      end
      local function getShadowSize(unit)
        if not unit then return 11, 7 end
        local key = tostring(unit.image)
        local cached = shadowSizeCache[key]
        if cached then return cached.w, cached.h end
        local footprint = getUnitFootprintPx(unit)
        local widthMul = shadowCfg.widthMul or 0.75
        local width = math.floor(footprint * widthMul + 0.5)
        if shadowCfg.minWidthPx then width = math.max(width, shadowCfg.minWidthPx) end
        if shadowCfg.maxWidthPx and shadowCfg.maxWidthPx > 0 then
          width = math.min(width, shadowCfg.maxWidthPx)
        end
        if width % 2 == 0 then
          if (not shadowCfg.maxWidthPx or width + 1 <= shadowCfg.maxWidthPx) then
            width = width + 1
          else
            width = math.max(1, width - 1)
          end
        end
        if width < 1 then width = 1 end
        local height = math.floor(width * (shadowCfg.heightRatio or 0.4) + 0.5)
        if shadowCfg.minHeightPx then height = math.max(height, shadowCfg.minHeightPx) end
        if shadowCfg.maxHeightPx and shadowCfg.maxHeightPx > 0 then
          height = math.min(height, shadowCfg.maxHeightPx)
        end
        if height % 2 == 0 then
          if (not shadowCfg.maxHeightPx or height + 1 <= shadowCfg.maxHeightPx) then
            height = height + 1
          else
            height = math.max(1, height - 1)
          end
        end
        if height < 1 then height = 1 end
        local size = { w = width, h = height }
        shadowSizeCache[key] = size
        return width, height
      end
      local function drawUnitShadow(unit, spriteScale, bottomX, bottomY, isDying, alphaMul)
        if not unit or not spriteScale or spriteScale <= 0 then return end
        local alpha = isDying and (shadowCfg.dyingStrength or shadowCfg.strength or 0.9) or (shadowCfg.strength or 0.9)
        if alphaMul then alpha = alpha * alphaMul end
        local yoff = shadowCfg.yOffsetPx or 0
        local widthPx, heightPx = getShadowSize(unit)
        Shadow.draw(bottomX, bottomY + yoff, widthPx, heightPx, spriteScale, alpha)
      end

      render.drawClassSelectionModal(ui, area, battlefield, loadedAssets, area.x, area.y, area.w, area.h, drawUnitShadow)
      -- Draw corescrollshadow + corescroll above the greyout+cards on masterCanvas.
      if ui._deferCoreScrollShadow and ui._deferCoreScrollShadow.image then
        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.draw(ui._deferCoreScrollShadow.image, 0, 0)
        ui._deferCoreScrollShadow = nil
      end
      if ui._deferCoreScroll and ui._deferCoreScroll.image then
        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.draw(ui._deferCoreScroll.image, 0, 0)
        ui._deferCoreScroll = nil
      end
    end
  end

  -- Scroll intro animation overlay (same z-order as corescroll.png)
  -- Drawn here so it is covered by stone grey-out, shop, pause, and other overlays
  -- just like corescroll.png; hover and interaction are naturally blocked by those layers.
  -- Waits for the slot machine to finish dropping, then slides in from above.
  do
    local anim = scrollIntroAnim
    local animData = loadedAssets and loadedAssets.ui and loadedAssets.ui.scrollIntroAnim
    if anim and animData and (anim.slideState == 'slide' or anim.slideState == 'done') then
      local img = animData.image
      local fw = animData.frameW
      local fh = animData.frameH
      local quads = animData.quads
      local frame = (anim.frame or 0) + 1
      if frame < 1 then frame = 1 end
      local maxFrame = animData.frameCount or 1
      if frame > maxFrame then frame = maxFrame end
      local q = quads and quads[frame]
      if img and q then
        local cfg = ui and ui.scrollIntroAnim
        local scale = (cfg and cfg.scale) or 1
        local vw = (ui and ui.virtual and ui.virtual.W) or 640
        local vh = (ui and ui.virtual and ui.virtual.H) or 360
        local defaultX = math.floor((vw - fw * scale) * 0.5 + 0.5)
        local defaultY = math.floor((vh - fh * scale) * 0.5 + 0.5)
        local dx = (cfg and cfg.x ~= nil) and cfg.x or defaultX
        local dy = ((cfg and cfg.y ~= nil) and cfg.y or defaultY) + (anim.slideY or 0)
        love.graphics.setShader()
        love.graphics.setColor(1, 1, 1, 1)
        -- Shared squash-stretch: calculated once, applied to both sprite and number label
        local sqScaleX, sqScaleY = 1, 1
        do
          -- Tick impact: sharp snappy punch per countup tick (fast decay, no wobble)
          local hitT = anim.tickImpactT or -1
          local sqT  = anim.squashT or -1
          local elapsed, decay, freq, sqAmp, dur
          if hitT >= 0 and (sqT < 0 or hitT > sqT) then
            -- Countup tick: quick horizontal squash then snap back
            elapsed = love.timer.getTime() - hitT
            dur = 0.10
            decay = 28.0
            freq  = 0.0   -- no wobble, just a single punch
            sqAmp = 0.15  -- positive = wide horizontal first
          else
            elapsed = love.timer.getTime() - sqT
            dur = 0.85
            decay = 3.5
            freq  = 1.4
            sqAmp = -0.15
          end
          if sqT >= 0 or hitT >= 0 then
            if elapsed < dur then
              if freq == 0.0 then
                -- Single-direction decay (horizontal punch)
                local s = sqAmp * math.exp(-decay * elapsed)
                sqScaleX = 1 + s
                sqScaleY = 1 / math.max(sqScaleX, 0.1)
              else
                sqScaleY = 1 + sqAmp * math.exp(-decay * elapsed) * math.cos(freq * 2 * math.pi * elapsed)
                sqScaleX = 1 / math.max(sqScaleY, 0.1)
              end
            end
          end
        end
        -- Draw sprite squashed around its own centre
        local sprCX = dx + fw * scale * 0.5
        local sprCY = dy + fh * scale * 0.5
        love.graphics.push()
        love.graphics.translate(sprCX, sprCY)
        love.graphics.scale(sqScaleX, sqScaleY)
        love.graphics.draw(img, q, -fw * scale * 0.5, -fh * scale * 0.5, 0, scale, scale)
        love.graphics.pop()
        -- Draw number label on top of the sprite (same sprite font as wavecounter.png)
        -- Only visible after the frame animation has fully completed
        do
          local lbl = cfg and cfg.label
          local labelText = tostring(anim.spinCountdown or 0)
          if lbl and labelText ~= '' and anim.done then
            local sf = loadedAssets and loadedAssets.ui and loadedAssets.ui.m6x11
            local countdown = anim.spinCountdown or 0
            local ls = lbl.scale or 2
            local urgentThreshold = lbl.urgentThreshold or 2
            local isUrgent = countdown <= urgentThreshold and countdown > 0
            local pulseActive = false
            local pulseT = 0  -- 0..1 within each cycle
            if isUrgent then
              local pulseFreq  = lbl.pulseFreq  or 1.6
              local pulseAmp   = lbl.pulseAmp   or 0.22
              local pulseCount = lbl.pulseCount or 3
              local pStartT    = anim.pulseStartT or -1
              if pStartT >= 0 then
                local elapsed = love.timer.getTime() - pStartT
                local pDur = pulseCount / pulseFreq
                if elapsed < pDur then
                  local pulse = 0.5 - 0.5 * math.cos(elapsed * pulseFreq * 2 * math.pi)
                  ls = ls * (1.0 + pulseAmp * pulse)
                  pulseActive = true
                  pulseT = pulse
                end
              end
            end
            local sprW = fw * scale
            local sprH = fh * scale
            if sf then
              local lsp = lbl.letterSpacing or 0
              -- Fix center anchor so pulse scales symmetrically from the middle
              local cx = math.floor(dx + sprW * 0.5 + (lbl.offsetX or 0) + 0.5)
              local cy = math.floor(dy + sprH * 0.5 + (lbl.offsetY or 0) + 0.5)
              -- Measure at base scale=1 so the draw offset is independent of pulse scale
              local tw0, th0 = sf:measure(labelText, { scale = 1, spacing = lsp })
              local drawX = -math.floor(tw0 * 0.5 + 0.5)
              local drawY = -math.floor(th0 * 0.5 + 0.5)
              -- Lerp color between base and urgentColor following pulse cycle
              local baseCol   = lbl.color or { 0.4235294118, 0.2980392157, 0.168627451, 1.0 }
              local urgentCol = lbl.urgentColor or baseCol
              local col
              if pulseActive then
                local t = pulseT  -- 0 at base, 1 at urgent peak
                col = {
                  baseCol[1] + (urgentCol[1] - baseCol[1]) * t,
                  baseCol[2] + (urgentCol[2] - baseCol[2]) * t,
                  baseCol[3] + (urgentCol[3] - baseCol[3]) * t,
                  (baseCol[4] or 1) + ((urgentCol[4] or 1) - (baseCol[4] or 1)) * t,
                }
              else
                col = baseCol
              end
              love.graphics.setColor(col[1], col[2], col[3], col[4] or 1)
              -- Stamp effect: when countup just finishes, scale up big then slam to normal
              local stampScale = 1.0
              local ca = anim.countupAnim
              if ca and ca.stampT and ca.stampT >= 0 then
                local se = love.timer.getTime() - ca.stampT
                local stampDur = 0.30
                if se < stampDur then
                  -- Quick grow (0→0.4 of dur) then slam down (0.4→1.0)
                  local peak = 0.4
                  if se < stampDur * peak then
                    stampScale = 1.0 + 0.7 * (se / (stampDur * peak))
                  else
                    local t2 = (se - stampDur * peak) / (stampDur * (1 - peak))
                    local e2 = 1 - (1 - t2) * (1 - t2)
                    stampScale = 1.7 - 0.7 * e2
                  end
                else
                  -- Done: clear stamp so it doesn't keep running
                  ca.stampT = -1
                  ca.countupAnim = nil
                  anim.countupAnim = nil
                  -- Trigger squash-stretch at landing
                  anim.squashT = love.timer.getTime()
                end
              end
              -- Squash-stretch: reuse shared sqScaleX/sqScaleY from sprite draw above
              love.graphics.push()
              love.graphics.translate(cx, cy)
              love.graphics.scale(ls * sqScaleX * stampScale, ls * sqScaleY * stampScale)
              sf:draw(labelText, drawX, drawY, { scale = 1, spacing = lsp })
              love.graphics.pop()
              love.graphics.setColor(1, 1, 1, 1)
            end
          end
        end
      end
    end
  end
  drawCoreScrollCountdownTooltip()

  -- Draw classtitle.png above the class selection greyout overlay
  do
    if battlefield and battlefield.classSelect and loadedAssets and loadedAssets.ui and loadedAssets.ui.classTitle then
      local fadeCfg = (ui and ui.classTitleFade) or { dur = 0.15, startAlpha = 0.0 }
      local tFade = (battlefield.classSelect and battlefield.classSelect.t) or 0
      local dur = fadeCfg.dur or 0.5
      if dur <= 0 then dur = 0.0001 end
      local u = math.min(1, tFade / dur)
      local function easeOutCubic(x) return 1 - (1 - x) * (1 - x) * (1 - x) end
      if fadeCfg.ease == 'outCubic' then u = easeOutCubic(u) end
      local alpha = 1.0
      do
        local img = loadedAssets.ui.classTitle
        if img then
          local iw, ih = img:getWidth(), img:getHeight()
          if iw > 0 and ih > 0 then
            love.graphics.setColor(1, 1, 1, alpha)
            if ui and ui.virtual and iw == ui.virtual.W and ih == ui.virtual.H then
              love.graphics.draw(img, 0, 0)
            else
              local sx = (ui and ui.virtual and ui.virtual.W or iw) / iw
              local sy = (ui and ui.virtual and ui.virtual.H or ih) / ih
              love.graphics.draw(img, 0, 0, 0, sx, sy)
            end
            love.graphics.setColor(1, 1, 1, 1)
          end
        end
      end
      -- Overlay configurable title text confined to opaque (alpha>0.05) region of the sprite
      local bounds = loadedAssets.ui.classTitleBounds
      local uiState = ui
      if bounds and uiState and uiState.virtual then
        local vw, vh = uiState.virtual.W, uiState.virtual.H
        local iw, ih = bounds.iw, bounds.ih
        if iw > 0 and ih > 0 then
          local sx = vw / iw
          local sy = vh / ih
          local bx = math.floor(bounds.x * sx + 0.5)
          local by = math.floor(bounds.y * sy + 0.5)
          local bw = math.floor(bounds.w * sx + 0.5)
          local bh = math.floor(bounds.h * sy + 0.5)
          local cfg = uiState.classTitleText or {}
          local inset = math.max(0, cfg.insetPx or 0)
          bx = bx + inset; by = by + inset; bw = math.max(1, bw - inset * 2); bh = math.max(1, bh - inset * 2)
          local font = uiState.fontTitle or love.graphics.getFont()
          if font then love.graphics.setFont(font) end
          local text = lang.getText('class_promotion', _G.currentGameLang or 'ko')
          local tw = font and font:getWidth(text) or 0
          local th = font and font:getHeight() or 0
          local pad = math.max(0, cfg.maxWidthPadPx or 0)
          local scale = 1
          if cfg.scaleOverride and (cfg.scaleOverride > 0) then
            scale = cfg.scaleOverride
          else
            if tw > (bw - pad) then
              scale = (bw - pad) / math.max(1, tw)
            end
          end
          local tx
          if cfg.align == 'left' then
            tx = bx + pad / 2
          elseif cfg.align == 'right' then
            tx = bx + bw - pad / 2 - tw * scale
          else
            tx = bx + math.floor((bw - tw * scale) / 2 + 0.5)
          end
          local ty = by + math.floor((bh - th * scale) / 2 + 0.5)
          tx = tx + math.floor((cfg.offsetX or 0) + 0.5)
          ty = ty + math.floor(((cfg.offsetY or 0) + (cfg.baselineShiftPx or 0)) + 0.5)
          local outline = cfg.outline or {}
          local oColor = outline.color or { 0, 0, 0, 1 }
          local oThick = math.max(1, outline.thicknessPx or 1)
          local drawDiag = outline.diagonal or false
          love.graphics.setColor(oColor[1], oColor[2], oColor[3], (oColor[4] or 1) * alpha)
          local function drawStroke(dx, dy)
            love.graphics.print(text, tx + dx, ty + dy, 0, scale, scale)
          end
          drawStroke(-oThick, 0); drawStroke(oThick, 0); drawStroke(0, -oThick); drawStroke(0, oThick)
          if drawDiag then
            drawStroke(-oThick, -oThick); drawStroke(oThick, oThick); drawStroke(-oThick, oThick); drawStroke(oThick,
              -oThick)
          end
          local col = cfg.color or { 1, 1, 1, 1 }
          love.graphics.setColor(col[1], col[2], col[3], (col[4] or 1) * alpha)
          love.graphics.print(text, tx, ty, 0, scale, scale)
          love.graphics.setColor(1, 1, 1, 1)
        end
      end
    end
  end

  -- Victory sprite: draw as high-res overlay (Horizontal center alignment at spawn text height)
  -- Hide in shop/stone mode so the overlay doesn't cover those panels
  if ui._victorySprite and ui._victorySprite.active and loadedAssets and loadedAssets.ui and loadedAssets.ui.victory
      and not ui._shopMode and not ui._stoneMode then
    local st = ui._victorySprite
    local img = loadedAssets.ui.victory
    local cfg = (ui and ui.victorySprite) or (ui and ui.unitSpawnBanner) or {}
    local area = lastLayout and lastLayout.right

    local x, y
    local cx = area and (area.x + area.w * 0.5) or (ui.virtual.W * 0.5)
    x = math.floor(cx + (cfg.offsetX or 0) + 0.5)
    y = math.floor((area and area.y or 0) + (cfg.offsetY or 60) + 0.5)

    local alpha = 1
    local t = st.t or 0
    local dur = st.dur or (cfg.dur or 2.0)
    if t < 0.2 then
      alpha = t / 0.2
    elseif t > dur - 0.3 then
      alpha = math.max(0, (dur - t) / 0.3)
    end

    love.graphics.push('all')
    love.graphics.setShader()
    love.graphics.setColor(1, 1, 1, alpha)
    local iw, ih = img:getDimensions()
    local scale = cfg.scale or 1.0
    love.graphics.draw(img, x, y, 0, scale, scale, iw * 0.5, ih * 0.5)

    local originiteReward = st.originiteReward
    if originiteReward and (originiteReward.amount or 0) > 0 then
      local oldFont = love.graphics.getFont()
      local rewardFont = (upgradeScene.getOriginiteFont and upgradeScene.getOriginiteFont())
          or (ui and ui.coreMessage and ui.coreMessage.font) or (ui and ui.font) or oldFont
      love.graphics.setFont(rewardFont)

      local rows = {
        {
          label = lang.getText((originiteReward.kind == 'boss') and 'originite_boss_clear' or 'originite_judgement_clear', _G.currentGameLang or 'ko'),
          targetAmount = math.max(0, math.floor(tonumber(originiteReward.amount) or 0)),
        },
      }
      if (originiteReward.firstReachBonus or 0) > 0 then
        rows[#rows + 1] = {
          label = lang.getText('originite_first_reach_bonus', _G.currentGameLang or 'ko'),
          targetAmount = math.max(0, math.floor(tonumber(originiteReward.firstReachBonus) or 0)),
        }
      end

      local textScale = cfg.rewardTextScale or 1
      local originiteIcon = loadedAssets and loadedAssets.ui and loadedAssets.ui.originiteIcon
      local iconScale = cfg.rewardIconScale or 1.0
      local iconW = originiteIcon and originiteIcon:getWidth() * iconScale or 0
      local iconH = originiteIcon and originiteIcon:getHeight() * iconScale or 0
      local iconGap = originiteIcon and (cfg.rewardIconGap or 3) or 0
      local numberGap = originiteIcon and (cfg.rewardNumberGap or 1) or 0
      local contentHeight = math.max(rewardFont:getHeight() * textScale, iconH)
      local lineHeight = contentHeight + (cfg.rewardLineGap or 2)
      local textY = y + ih * scale * 0.5 + (cfg.rewardOffsetY or 7)
      -- Match the in-game gold counter: linear interpolation for one second, rounded to nearest integer.
      local countDur = cfg.rewardCountDuration or 0.45
      local countProgress = math.min(1, math.max(0, (st.t or 0) / math.max(0.001, countDur)))
      for i, row in ipairs(rows) do
        local displayedAmount = row.targetAmount
        if row.targetAmount >= 1 then
          displayedAmount = math.floor(row.targetAmount * countProgress + 0.5)
        end
        local amountText = '+' .. tostring(displayedAmount)
        local finalAmountText = '+' .. tostring(row.targetAmount)
        local labelW = rewardFont:getWidth(row.label) * textScale
        -- Reserve the final number width so the row does not shift while counting up.
        local amountW = rewardFont:getWidth(finalAmountText) * textScale
        local groupW = labelW + iconGap + iconW + numberGap + amountW
        local groupX = math.floor(x - groupW * 0.5 + 0.5)
        local labelX = groupX
        local iconX = math.floor(labelX + labelW + iconGap + 0.5)
        local amountX = math.floor(iconX + iconW + numberGap + 0.5)
        local rowY = textY + (i - 1) * lineHeight
        local lineY = math.floor(rowY + (contentHeight - rewardFont:getHeight() * textScale) * 0.5 + 0.5)
        if i == 1 then
          love.graphics.setColor(0.92, 0.96, 1.0, alpha)
        else
          love.graphics.setColor(1.0, 0.86, 0.35, alpha)
        end
        love.graphics.print(row.label, labelX, lineY, 0, textScale, textScale)
        local numberColor = cfg.rewardNumberColor or { 0.45, 1.0, 0.65, 1.0 }
        love.graphics.setColor(numberColor[1], numberColor[2], numberColor[3], (numberColor[4] or 1) * alpha)
        local tickElapsed = (st.t or 0) - (st.rewardTickImpactT or -10)
        local tickImpact = 0
        if tickElapsed >= 0 and tickElapsed < 0.09 then
          tickImpact = math.exp(-32 * tickElapsed)
        end
        local tickDir = (((st.rewardTickSerial or 0) % 2) == 0) and -1 or 1
        local numberScaleX = textScale * (1 + 0.18 * tickImpact)
        local numberScaleY = textScale * (1 - 0.09 * tickImpact)
        local baseNumberW = rewardFont:getWidth(amountText) * textScale
        local punchedNumberW = rewardFont:getWidth(amountText) * numberScaleX
        local numberX = amountX + (baseNumberW - punchedNumberW) * 0.5 + tickDir * 1.5 * tickImpact
        local numberY = lineY + rewardFont:getHeight() * (textScale - numberScaleY) * 0.5
        love.graphics.print(amountText, math.floor(numberX + 0.5), math.floor(numberY + 0.5), 0,
          numberScaleX, numberScaleY)
        if originiteIcon then
          local iconY = math.floor(rowY + (contentHeight - iconH) * 0.5 + (cfg.rewardIconOffsetY or 2) + 0.5)
          love.graphics.setColor(1, 1, 1, alpha)
          love.graphics.draw(originiteIcon, iconX, iconY, 0, iconScale, iconScale)
        end
      end
      love.graphics.setFont(oldFont)
    end
    love.graphics.pop()
  end
  -- Defeat sprite: draw as high-res overlay (same position/scale as victory)
  -- Hide in shop/stone mode so the overlay doesn't cover those panels
  if ui._defeatSprite and ui._defeatSprite.active and loadedAssets and loadedAssets.ui and loadedAssets.ui.defeat
      and not ui._shopMode and not ui._stoneMode then
    local st = ui._defeatSprite
    local img = loadedAssets.ui.defeat
    local cfg = (ui and ui.defeatSprite) or (ui and ui.unitSpawnBanner) or {}
    local area = lastLayout and lastLayout.right

    local x, y
    local cx = area and (area.x + area.w * 0.5) or (ui.virtual.W * 0.5)
    x = math.floor(cx + (cfg.offsetX or 0) + 0.5)
    y = math.floor((area and area.y or 0) + (cfg.offsetY or 60) + 0.5)

    local alpha = 1
    local t = st.t or 0
    local dur = st.dur or (cfg.dur or 2.0)
    if t < 0.2 then
      alpha = t / 0.2
    elseif t > dur - 0.3 then
      alpha = math.max(0, (dur - t) / 0.3)
    end

    love.graphics.push('all')
    love.graphics.setShader()
    love.graphics.setColor(1, 1, 1, alpha)
    local iw, ih = img:getDimensions()
    local scale = cfg.scale or 1.0
    love.graphics.draw(img, x, y, 0, scale, scale, iw * 0.5, ih * 0.5)
    love.graphics.pop()
  end

  -- Unit spawn banner: draw as high-res overlay (same rendering path as main menu UI)
  do
    local st = ui and ui.unitSpawnBannerState
    if st and st.active and (st.text1 or st.text2) and lastLayout and lastLayout.right then
      local cfg = (ui and ui.unitSpawnBanner) or {}
      local area = lastLayout.right
      local prevFont = love.graphics.getFont()
      local font = (ui and ui.fontGameOver) or (ui and ui.font) or prevFont

      love.graphics.push('all')
      love.graphics.setShader()
      if font then
        font:setFilter('nearest', 'nearest')
        love.graphics.setFont(font)
      end

      local x, y
      if cfg.anchor == 'battlefield_top' and area then
        local cx = area.x + area.w * 0.5
        x = math.floor(cx + (cfg.offsetX or 0) + 0.5)
        y = math.floor(area.y + (cfg.offsetY or 0) + 0.5)
      else
        x = math.floor(((cfg.x ~= nil) and cfg.x or 16) + (cfg.offsetX or 0) + 0.5)
        y = math.floor(((cfg.y ~= nil) and cfg.y or 16) + (cfg.offsetY or 0) + 0.5)
      end

      -- Fade in/out alpha
      local alpha = 1
      local dur = st.dur or 2.0
      local t = st.t or 0
      if t < 0.2 then
        alpha = t / 0.2
      elseif t > dur - 0.3 then
        alpha = (dur - t) / 0.3
      end

      local line1 = st.text1 or ""
      local line2 = st.text2 or ""
      local gc = st.gradeColor or { 1, 1, 1, 1 }
      local isPrism = (st.isPrism == true)

      local function prismRainbowRGB(phase)
        local twoPi = 2 * math.pi
        local r = 0.5 + 0.5 * math.cos(twoPi * (phase + 0.00))
        local g = 0.5 + 0.5 * math.cos(twoPi * (phase + 0.33))
        local b = 0.5 + 0.5 * math.cos(twoPi * (phase + 0.66))
        return r, g, b
      end

      -- Same font, but second line smaller via scale
      local baseScale = cfg.scale or 1.0
      local s1 = (cfg.text1Scale or 1.0) * baseScale
      local s2 = (cfg.text2Scale or 0.75) * baseScale
      local w1 = font:getWidth(line1) * s1
      local w2 = font:getWidth(line2) * s2
      local fh = font:getHeight()
      local h1 = fh * s1
      local h2 = fh * s2
      local maxW = math.max(w1, w2)
      local paddingX = 24 * baseScale
      local paddingY = 6 * baseScale
      local bannerW = math.floor(maxW + paddingX * 2)
      local gapPx = math.floor(((cfg and cfg.gapPx) or 6) * baseScale + 0.5)
      local bannerH = math.floor(h1 + h2 + gapPx + paddingY * 2 + 4 * baseScale)

      local rectX = math.floor(x - bannerW * 0.5)
      local rectY = math.floor(y - paddingY)

      -- God Ray Effect (Behind Banner)
      local grade = st.grade
      if (grade == 'legendary' or grade == 'prism') and DrawFX.getGodRayShader then
        local sh = DrawFX.getGodRayShader()
        if sh then
          if ui and not ui._unitSpawnBannerWhitePixel and love and love.image and love.image.newImageData then
            local id = love.image.newImageData(1, 1)
            id:setPixel(0, 0, 1, 1, 1, 1)
            ui._unitSpawnBannerWhitePixel = love.graphics.newImage(id)
            ui._unitSpawnBannerWhitePixel:setFilter('nearest', 'nearest')
          end
          local wp = ui and ui._unitSpawnBannerWhitePixel
          if wp then
            love.graphics.setBlendMode('add') -- Additive blending for maximum glow
            love.graphics.setShader(sh)
            sh:send('time', love.timer.getTime() % 10000)
            sh:send('density', 12.0)
            sh:send('speed', 0.5)
            sh:send('pixelSize', 256.0)

            local rayColor = { 1.0, 1.0, 0.0, 1.0 * alpha } -- Legendary: Pure Yellow
            if grade == 'prism' then
              rayColor = { 1.0, 1.0, 1.0, 1.0 * alpha }     -- Prism: Pure White
            end
            sh:send('rayColor', rayColor)

            local raySize = math.max(bannerW, bannerH) * 2.5
            love.graphics.setColor(1, 1, 1, 1)
            -- Draw centered on banner center
            local cx = rectX + bannerW * 0.5
            local cy = rectY + bannerH * 0.5
            love.graphics.draw(wp, cx, cy, 0, raySize, raySize, 0.5, 0.5)
            love.graphics.setShader()
            love.graphics.setBlendMode('alpha') -- Reset to default
          end
        end
      end

      -- Pixel-rounded helper (tooltip-like), used for clean border rings
      local function bannerUnitPx()
        local unitPx = 1
        local area2 = lastLayout and lastLayout.right
        if ui and area2 and loadedAssets and loadedAssets.units then
          local basePx = 32
          local padX = math.floor(10 * (ui.scale or 1))
          local gw = area2.w - padX * 2
          local gh = area2.h - padX * 2 - math.floor(22 * (ui.scale or 1))
          local aSize
          if ui.battle and ui.battle.allySize32 and ui.battle.allySize32 > 0 then
            aSize = math.max(basePx, math.floor(ui.battle.allySize32 / basePx) * basePx)
          else
            local targetA = math.floor(math.min(gw, gh) * 0.12 * ((ui.battle and ui.battle.unitScale) or 1))
            local aMul = math.max(1, math.ceil(targetA / basePx))
            aSize = basePx * aMul
          end
          local ref = loadedAssets.units.MiniSwordMan or loadedAssets.units.MiniArcherMan or
              loadedAssets.units.MiniSpearMan
          local frameW = (ref and ref.frameW) or basePx
          local pxScale = aSize / math.max(1, frameW)
          unitPx = math.max(1, math.floor(pxScale + 0.5))
        end
        return unitPx
      end
      local _unitPx = bannerUnitPx()

      local function computeOuterRadiusPx(w, h)
        local baseRadius = 3 * baseScale
        local k = math.max(1, math.floor(((baseRadius or 3) / _unitPx) + 0.5))
        local maxK = math.min(math.floor(w / (2 * _unitPx)), math.floor(h / (2 * _unitPx)))
        if maxK < 1 then maxK = 1 end
        if k > maxK then k = maxK end
        return k * _unitPx
      end

      local function drawPixelRoundedFillWithRadiusPx(x0, y0, w, h, rPx)
        if w <= 0 or h <= 0 then return end
        rPx = math.max(0, math.floor((rPx or 0) + 0.5))
        local maxR = math.floor(math.min(w, h) / 2)
        if rPx > maxR then rPx = maxR end
        -- Quantize radius to unit pixels so corners stay crisp
        local k = math.max(0, math.floor((rPx / _unitPx) + 0.5))
        if k < 1 then
          love.graphics.rectangle('fill', math.floor(x0 + 0.5), math.floor(y0 + 0.5), math.floor(w + 0.5),
            math.floor(h + 0.5))
          return
        end
        local r = k * _unitPx
        if r > maxR then r = maxR end

        local fx = math.floor(x0 + 0.5)
        local fy = math.floor(y0 + 0.5)
        local fw = math.floor(w + 0.5)
        local fh2 = math.floor(h + 0.5)

        if fh2 - 2 * r > 0 then
          love.graphics.rectangle('fill', fx + r, fy + r, fw - 2 * r, fh2 - 2 * r)
          love.graphics.rectangle('fill', fx, fy + r, r, fh2 - 2 * r)
          love.graphics.rectangle('fill', fx + fw - r, fy + r, r, fh2 - 2 * r)
        end
        for i = 0, (k - 1) do
          local inset = r - (i + 1) * _unitPx
          if inset < 0 then inset = 0 end
          local rowW = fw - 2 * inset
          if rowW > 0 then
            love.graphics.rectangle('fill', fx + inset, fy + i * _unitPx, rowW, _unitPx)
            love.graphics.rectangle('fill', fx + inset, fy + fh2 - (i + 1) * _unitPx, rowW, _unitPx)
          end
        end
      end

      -- Background + border (pixel-snapped)
      local rOuter = computeOuterRadiusPx(bannerW, bannerH)

      if isPrism then
        -- Prism foil background: reuse the same shader style as tooltip prism icons.
        -- Clip using the same pixel-rounded corner logic as unit tooltips.
        love.graphics.stencil(function()
          drawPixelRoundedFillWithRadiusPx(rectX, rectY, bannerW, bannerH, rOuter)
        end, 'replace', 1)
        love.graphics.setStencilTest('greater', 0)

        -- Slight dark base so the foil reads as "premium" rather than neon.
        love.graphics.setColor(0, 0, 0, 0.35 * alpha)
        love.graphics.rectangle('fill', rectX, rectY, bannerW, bannerH)

        if ui and not ui._unitSpawnBannerWhitePixel and love and love.image and love.image.newImageData then
          local id = love.image.newImageData(1, 1)
          id:setPixel(0, 0, 1, 1, 1, 1)
          ui._unitSpawnBannerWhitePixel = love.graphics.newImage(id)
          ui._unitSpawnBannerWhitePixel:setFilter('nearest', 'nearest')
        end
        local wp = ui and ui._unitSpawnBannerWhitePixel
        local sh = DrawFX.getPrismFoilShader and DrawFX.getPrismFoilShader() or nil
        if wp and sh then
          local cfgFoil = (ui and ui.tooltipCfg and ui.tooltipCfg.iconFoil)
              or (ui and ui.tooltip and ui.tooltip.iconFoil)
              or {}
          local ang = math.rad((cfgFoil.angleDeg or 20))
          local dx = math.cos(ang)
          local dy = math.sin(ang)

          love.graphics.setShader(sh)
          sh:send('u_time', love.timer.getTime() % 10000)
          sh:send('u_alpha', math.max(0, math.min(1, (cfgFoil.alpha or 0.70) * 1.05)) * alpha)
          sh:send('u_dir', { dx, dy })
          sh:send('u_cycle', (cfgFoil.cycleSec or 3.2))
          -- Banner is much larger than the tooltip icon; boost scale so multiple colors appear at once.
          sh:send('u_scale', (cfgFoil.scale or 0.5) * 2.2)
          sh:send('u_grainScale', (cfgFoil.grain and cfgFoil.grain.scale) or 2.0)
          sh:send('u_grainAmp', (cfgFoil.grain and cfgFoil.grain.amp) or 0.04)
          sh:send('u_filmFreq', (cfgFoil.film and cfgFoil.film.freq) or 2.0)
          sh:send('u_filmAmp', (cfgFoil.film and cfgFoil.film.amp) or 0.10)
          sh:send('u_specular', (cfgFoil.specular or 0.04))
          sh:send('u_fresnelPow', (cfgFoil.fresnelPow or 2.0))
          sh:send('u_frameUV', { 0, 0, 1, 1 })
          sh:send('u_colorGain', (cfgFoil.colorGain or 1.35))
          sh:send('u_saturation', (cfgFoil.saturation or 1.35))
          sh:send('u_mixBP', (cfgFoil.mixBP or 0.72))

          love.graphics.setColor(1, 1, 1, 1)
          love.graphics.draw(wp, rectX, rectY, 0, bannerW, bannerH)
          love.graphics.setShader()
        end

        -- Final dark glaze for readability while keeping the foil visible.
        love.graphics.setColor(0, 0, 0, 0.18 * alpha)
        love.graphics.rectangle('fill', rectX, rectY, bannerW, bannerH)

        love.graphics.setStencilTest()

        -- Border: inward ring, keep inner corners rounded (avoid square-looking fill).
        local borderCol = { gc[1], gc[2], gc[3], 0.60 * alpha }
        local tpx = math.max(1, math.floor(2 * baseScale + 0.5))
        love.graphics.setShader()
        love.graphics.setColor(1, 1, 1, 1)
        -- rOuter already calculated
        love.graphics.stencil(function()
          drawPixelRoundedFillWithRadiusPx(rectX, rectY, bannerW, bannerH, rOuter)
        end, 'replace', 1)
        love.graphics.stencil(function()
          local ix, iy = rectX + tpx, rectY + tpx
          local iw, ih = bannerW - 2 * tpx, bannerH - 2 * tpx
          if iw > 0 and ih > 0 then
            -- Keep inner rounding similar to outer; clamp if the inner box is too small.
            local rInner = math.min(rOuter, math.floor(math.min(iw, ih) / 2))
            drawPixelRoundedFillWithRadiusPx(ix, iy, iw, ih, rInner)
          end
        end, 'replace', 0, true)
        love.graphics.setStencilTest('equal', 1)
        love.graphics.setColor(borderCol[1], borderCol[2], borderCol[3], borderCol[4])
        love.graphics.rectangle('fill', rectX, rectY, bannerW, bannerH)
        love.graphics.setStencilTest()

        -- Sweep Effect for Prism/Legendary
        local grade = st.grade
        if grade == 'prism' or grade == 'legendary' then
          local sweepDur = 0.8
          local sweepInterval = 3.0
          local sweepT = (love.timer.getTime() % sweepInterval)
          if sweepT < sweepDur then
            local progress = sweepT / sweepDur
            love.graphics.stencil(function()
              drawPixelRoundedFillWithRadiusPx(rectX, rectY, bannerW, bannerH, rOuter)
            end, 'replace', 1)
            love.graphics.setStencilTest('greater', 0)

            love.graphics.setColor(1, 1, 1, 0.4 * (1 - math.abs(progress - 0.5) * 2) * alpha)
            local bandW = 40 * baseScale
            local startX = rectX - bandW
            local endX = rectX + bannerW + bandW
            local sweepX = startX + (endX - startX) * progress

            love.graphics.push()
            love.graphics.translate(sweepX, rectY + bannerH * 0.5)
            love.graphics.rotate(-0.5)
            local sweepH = bannerH * 4
            love.graphics.rectangle('fill', -bandW / 2, -sweepH / 2, bandW, sweepH)
            love.graphics.pop()
            love.graphics.setStencilTest()
          end
        end
      else
        -- Use a darker tint of the grade color for the fill
        local bgMul = 0.18
        local fillCol = {
          math.min(1, (gc[1] or 1) * bgMul),
          math.min(1, (gc[2] or 1) * bgMul),
          math.min(1, (gc[3] or 1) * bgMul),
          0.85 * alpha
        }
        local borderCol = { gc[1], gc[2], gc[3], 0.60 * alpha }

        love.graphics.setColor(fillCol[1], fillCol[2], fillCol[3], fillCol[4])
        drawPixelRoundedFillWithRadiusPx(rectX, rectY, bannerW, bannerH, rOuter)

        -- Uniform inward border ring; keep inner corners rounded
        local tpx = math.max(1, math.floor(2 * baseScale + 0.5))
        love.graphics.setShader()
        love.graphics.setColor(1, 1, 1, 1)
        -- rOuter already calculated
        love.graphics.stencil(function()
          drawPixelRoundedFillWithRadiusPx(rectX, rectY, bannerW, bannerH, rOuter)
        end, 'replace', 1)
        love.graphics.stencil(function()
          local ix, iy = rectX + tpx, rectY + tpx
          local iw, ih = bannerW - 2 * tpx, bannerH - 2 * tpx
          if iw > 0 and ih > 0 then
            local rInner = math.min(rOuter, math.floor(math.min(iw, ih) / 2))
            drawPixelRoundedFillWithRadiusPx(ix, iy, iw, ih, rInner)
          end
        end, 'replace', 0, true)
        love.graphics.setStencilTest('equal', 1)
        love.graphics.setColor(borderCol[1], borderCol[2], borderCol[3], borderCol[4])
        love.graphics.rectangle('fill', rectX, rectY, bannerW, bannerH)
        love.graphics.setStencilTest()

        -- Sweep Effect for Legendary
        local grade = st.grade
        if grade == 'legendary' then
          local sweepDur = 0.8
          local sweepInterval = 3.0
          local sweepT = (love.timer.getTime() % sweepInterval)
          if sweepT < sweepDur then
            local progress = sweepT / sweepDur
            love.graphics.stencil(function()
              drawPixelRoundedFillWithRadiusPx(rectX, rectY, bannerW, bannerH, rOuter)
            end, 'replace', 1)
            love.graphics.setStencilTest('greater', 0)

            love.graphics.setColor(1, 1, 1, 0.4 * (1 - math.abs(progress - 0.5) * 2) * alpha)
            local bandW = 40 * baseScale
            local startX = rectX - bandW
            local endX = rectX + bannerW + bandW
            local sweepX = startX + (endX - startX) * progress

            love.graphics.push()
            love.graphics.translate(sweepX, rectY + bannerH * 0.5)
            love.graphics.rotate(-0.5)
            local sweepH = bannerH * 4
            love.graphics.rectangle('fill', -bandW / 2, -sweepH / 2, bandW, sweepH)
            love.graphics.pop()
            love.graphics.setStencilTest()
          end
        end
      end

      -- Text: centered, pixel-snapped, no shadow
      local function printCentered(txt, cx, cy, scale, col, a)
        local ox = math.floor(font:getWidth(txt) / 2)
        local oy = math.floor(font:getHeight() / 2)
        local px = math.floor(cx + 0.5)
        local py = math.floor(cy + 0.5)
        love.graphics.setColor(col[1], col[2], col[3], a)
        love.graphics.print(txt, px, py, 0, scale, scale, ox, oy)
      end

      local function printCenteredPrismRainbow(txt, cx, cy, scale, a)
        if txt == '' then return end
        local oy = math.floor(font:getHeight() / 2)
        local px = math.floor(cx + 0.5)
        local py = math.floor(cy + 0.5)

        local totalW = font:getWidth(txt) * scale
        local startX = math.floor((px - totalW * 0.5) + 0.5)

        local cfgFoil = (ui and ui.tooltipCfg and ui.tooltipCfg.iconFoil)
            or (ui and ui.tooltip and ui.tooltip.iconFoil)
            or {}
        local cycleSec = (cfgFoil.cycleSec or 3.2)
        local speed = 1 / math.max(0.1, cycleSec)
        local stripeScale = 2.0
        local tNow = love.timer.getTime()
        local timePhase = tNow * speed

        local cursorX = startX
        local pos = 1
        -- Readability tuning: shift rainbow toward brighter pastel
        local prismTextWhiteMix = 0.58
        local prismTextGain = 1.10
        while pos <= #txt do
          local nextPos = (utf8 and utf8.offset and utf8.offset(txt, 2, pos))
          if not nextPos then nextPos = #txt + 1 end
          local ch = string.sub(txt, pos, nextPos - 1)
          local cw = font:getWidth(ch) * scale

          local centerRel = 0
          if totalW > 1e-6 then
            centerRel = ((cursorX - startX) + cw * 0.5) / totalW
          end
          local phase = timePhase + centerRel * stripeScale
          local pr, pg, pb = prismRainbowRGB(phase)
          pr = pr * (1 - prismTextWhiteMix) + prismTextWhiteMix
          pg = pg * (1 - prismTextWhiteMix) + prismTextWhiteMix
          pb = pb * (1 - prismTextWhiteMix) + prismTextWhiteMix
          pr = math.min(1, pr * prismTextGain)
          pg = math.min(1, pg * prismTextGain)
          pb = math.min(1, pb * prismTextGain)
          love.graphics.setColor(pr, pg, pb, a)
          love.graphics.print(ch, math.floor(cursorX + 0.5), py, 0, scale, scale, 0, oy)

          cursorX = cursorX + cw
          pos = nextPos
        end
      end

      local tx = x + (cfg.textOffsetX or 0)
      local ty = y + (cfg.textOffsetY or 0)
      local line1CY = ty + h1 * 0.5
      local line2CY = ty + h1 + gapPx + h2 * 0.5
      if isPrism then
        printCenteredPrismRainbow(line1, tx, line1CY, s1, alpha)
        printCenteredPrismRainbow(line2, tx, line2CY, s2, 0.9 * alpha)
      else
        printCentered(line1, tx, line1CY, s1, gc, alpha)
        printCentered(line2, tx, line2CY, s2, gc, 0.9 * alpha)
      end

      love.graphics.pop()
      if prevFont then love.graphics.setFont(prevFont) end
    end
  end

  -- (Info background moved earlier inside shop mode block to allow hover text to appear above it)
  -- Overlay coin/free info in virtual space (same transform)
  love.graphics.setColor(1, 1, 1, 1)
  if lastLayout then
    -- Compute dim factor for HUD numbers when pause overlay is open
    local hudDim = 1
    do
      local st = ui and ui.pauseOverlayState
      if st then
        local cfg = ui and ui.pauseOverlay or {}
        local hiddenY = (cfg and cfg.hiddenY) or -((ui and ui.virtual and ui.virtual.H) or 128)
        local visibleY = (cfg and cfg.visibleY) or 0
        local oy = math.floor((st.y or 0) + 0.5)
        local denom = math.max(1, math.abs(visibleY - hiddenY))
        local p = math.max(0, math.min(1, (oy - hiddenY) / denom))
        -- Match background dim strength (up to 50%), but as RGB darken
        hudDim = 1 - 0.5 * p
      end
    end
    local sx = lastLayout.slotPanel.x
    local sy = lastLayout.slotPanel.y
    local sw = lastLayout.slotPanel.w
    -- Coin display (sticky to slotbackground motion)
    local coinStr = tostring(displayCoins)
    local coinColor = { 0.8431372549, 0.7058823529, 0.4156862745, 1 }
    local coinDigits = loadedAssets and loadedAssets.ui and loadedAssets.ui.coinDigits
    local coinTargetH = 8
    local ctw = 0
    if coinDigits then
      local fw, fh = coinDigits.frameW, coinDigits.frameH
      local scale = (fh > 0) and (coinTargetH / fh) or 1
      -- measure width
      for i = 1, #coinStr do
        local ch = coinStr:sub(i, i)
        if ch:match('%d') then
          ctw = ctw + fw * scale
        end
      end
    else
      local coinFont = ui.fontCoin or ui.font
      local coinScale = ui.fontCoinScale or 1
      love.graphics.setFont(coinFont)
      local mixedMeasure = rawget(_G, 'measureChineseMixedTextWidth')
      if type(mixedMeasure) == 'function' then
        local okMixed, mixedW = pcall(mixedMeasure, coinStr, coinFont)
        ctw = ((okMixed and type(mixedW) == 'number') and mixedW or coinFont:getWidth(coinStr)) * coinScale
      else
        ctw = coinFont:getWidth(coinStr) * coinScale
      end
    end
    local cfg = ui.moneyDisplay or {}
    if cfg.enabled ~= false then
      local baseX = sx + sw + (cfg.offsetX or -12)
      local baseY = sy + (cfg.offsetY or 10)
      -- Sticky offsets (same motion as slotbackground)
      local offX = math.floor(((spinShake.x or 0) + ((slotBgJitter and slotBgJitter.x) or 0)) + 0.0)
      local offY = math.floor(((slotBgAnim and slotBgAnim.y or 0) + (spinShake.y or 0) + stickyNudgeY + jackpotShakeY + ((slotBgJitter and slotBgJitter.y) or 0)) +
        0.5)
      local cx
      if (cfg.align or 'right') == 'right' then
        cx = math.floor(baseX - ctw)
      else
        cx = math.floor(baseX)
      end
      local cy = math.floor(baseY)
      cx = cx + offX
      cy = cy + offY
      if coinDigits then
        local fw, fh = coinDigits.frameW, coinDigits.frameH
        local scale = (fh > 0) and (coinTargetH / fh) or 1
        -- Use the PNG's original colors (includes its own shadow/art); no tinting
        love.graphics.setColor(hudDim, hudDim, hudDim, 1)
        local x = cx
        for i = 1, #coinStr do
          local ch = coinStr:sub(i, i)
          if ch:match('%d') then
            local idx
            if ch == '0' then idx = 10 else idx = tonumber(ch) end
            local q = coinDigits.quads[idx]
            if q then
              love.graphics.draw(coinDigits.image, q, math.floor(x + 0.5), math.floor(cy + 0.5), 0, scale, scale)
              x = x + fw * scale
            end
          end
        end
      else
        local coinFont = ui.fontCoin or ui.font
        local coinScale = ui.fontCoinScale or 1
        love.graphics.setFont(coinFont)
        -- Font fallback: apply coin color tint
        love.graphics.setColor((coinColor[1] or 1) * hudDim, (coinColor[2] or 1) * hudDim, (coinColor[3] or 1) * hudDim,
          coinColor[4] or 1)
        love.graphics.print(coinStr, cx, cy, 0, coinScale, coinScale)
      end
    end
    -- (Moved) Free spin indicator removed here; now shown in spin price area below slot machine.
    -- Remaining spins cap display (numbers) on top of slotleftbackground, sticky to slot bg
    do
      local cfg = ui.spinCountDisplay or { offsetX = 0, offsetY = 0, align = 'left', targetH = 8 }
      local offX = math.floor(((spinShake.x or 0) + ((slotBgJitter and slotBgJitter.x) or 0)) + 0.0)
      local offY = math.floor(((slotBgAnim and slotBgAnim.y or 0) + (spinShake.y or 0) + stickyNudgeY + jackpotShakeY + ((slotBgJitter and slotBgJitter.y) or 0)) +
        0.5)
      -- Anchor at slot panel top-left, then apply configured offsets
      local baseX = math.floor(sx + (cfg.offsetX or 0))
      local baseY = math.floor(sy + (cfg.offsetY or 0))
      local x = baseX + offX
      local y = baseY + offY
      -- Compose the string: use '-' when 0 (sprite font lacks '0')
      local rem = math.max(0, tonumber(spinsLeft or 0) or 0)
      local s = tostring(rem)
      if rem == 0 then s = '-' end
      local fontSet = loadedAssets and loadedAssets.ui and loadedAssets.ui.spinDigitsPink
      if fontSet then
        local fw, fh = fontSet.frameW, fontSet.frameH
        local targetH = cfg.targetH or 8
        local scale = (fh > 0) and (targetH / fh) or 1
        -- left or right alignment pre-measure
        local totalW = 0
        for i = 1, #s do totalW = totalW + fw * scale end
        if (cfg.align or 'left') == 'right' then x = x - totalW end
        local startX = x
        love.graphics.setColor(hudDim, hudDim, hudDim, 1)
        for i = 1, #s do
          local ch = s:sub(i, i)
          local idx
          if ch == '-' then idx = 10 elseif ch == '0' then idx = 10 else idx = tonumber(ch) end
          local q = fontSet.quads[idx]
          if q then
            love.graphics.draw(fontSet.image, q, math.floor(x + 0.5), math.floor(y + 0.5), 0, scale, scale)
            x = x + fw * scale
          end
        end
        -- Broken red blink overlay pass (same filter as slotbackground)
        if blinkActive and blinkCol and blinkAlpha and blinkAlpha > 0 then
          local sh = DrawFX.getAlphaMaskTintShader(); love.graphics.setShader(sh)
          sh:send('tintColor', { (blinkCol[1] or 1), (blinkCol[2] or 1), (blinkCol[3] or 1), (blinkAlpha or 0) })
          love.graphics.setColor(1, 1, 1, 1)
          local xx = startX
          for i = 1, #s do
            local ch = s:sub(i, i)
            local idx
            if ch == '-' then idx = 10 elseif ch == '0' then idx = 10 else idx = tonumber(ch) end
            local q = fontSet.quads[idx]
            if q then
              love.graphics.draw(fontSet.image, q, math.floor(xx + 0.5), math.floor(y + 0.5), 0, scale, scale)
              xx = xx + fw * scale
            end
          end
          love.graphics.setShader()
        end
      else
        -- Fallback to default font
        local px = math.floor(x + 0.5)
        local py = math.floor(y + 0.5)
        love.graphics.setColor(1 * hudDim, 0.6 * hudDim, 0.8 * hudDim, 1)
        love.graphics.setFont(ui.font)
        love.graphics.print(s, px, py)
        -- Broken red blink overlay pass (same filter as slotbackground)
        if blinkActive and blinkCol and blinkAlpha and blinkAlpha > 0 then
          local sh = DrawFX.getAlphaMaskTintShader(); love.graphics.setShader(sh)
          sh:send('tintColor', { (blinkCol[1] or 1), (blinkCol[2] or 1), (blinkCol[3] or 1), (blinkAlpha or 0) })
          love.graphics.setColor(1, 1, 1, 1)
          love.graphics.print(s, px, py)
          love.graphics.setShader()
        end
      end
    end
    -- Current spin price display below the slot (now shows '무료' when a free spin credit is available)
    do
      local cfg = ui.spinPriceDisplay or { offsetX = 0, offsetY = 8, align = 'center', targetH = 8 }
      local showFree = ((freeSpinCredits or 0) > 0) or (getSpinPrice() <= 0) -- free credit or core-discounted free spin
      -- Sync with slot motion (shake/jitter/press)
      local jx = (slotBgJitter and slotBgJitter.x) or 0
      local jy = (slotBgJitter and slotBgJitter.y) or 0
      local offX = math.floor(((spinShake.x or 0) + jx) + 0.0)
      local offY = math.floor(((slotBgAnim and slotBgAnim.y or 0) + (spinShake.y or 0) + (pressY or 0) + stickyNudgeY + jackpotShakeY + jy) +
        0.5)
      local baseX = math.floor(sx + sw * 0.5 + (cfg.offsetX or 0) + 0.5)
      local baseY = math.floor(sy + lastLayout.slotPanel.h + (cfg.offsetY or 0) + 0.5)
      local x = baseX + offX
      local y = baseY + offY
      local fontSet = loadedAssets and loadedAssets.ui and loadedAssets.ui.coinDigits
      local denyActive = spinGoldDenyFX and spinGoldDenyFX.active and not showFree
      local denyPulse = 0
      if denyActive then
        local denyT = spinGoldDenyFX.t or 0
        denyPulse = 0.45 + 0.55 * math.abs(math.sin(denyT * math.pi * 16))
      end
      local function setSpinPriceColor()
        if denyActive then
          -- Muted wine-red warning that fits the UI palette without becoming neon red.
          love.graphics.setColor(
            0.65 + 0.12 * denyPulse,
            0.36 - 0.08 * denyPulse,
            0.40 - 0.08 * denyPulse,
            1
          )
        else
          love.graphics.setColor(hudDim, hudDim, hudDim, 1)
        end
      end
      if showFree and fontSet and fontSet.order and fontSet.order:find('F', 1, true) then
        -- Draw "FREE" using coin sprite font (requires extended order 1234567890FRE)
        local text = 'FREE'
        local fw, fh = fontSet.frameW, fontSet.frameH
        local targetH = cfg.targetH or 8
        local scale = (fh > 0) and (targetH / fh) or 1
        local totalW = fw * scale * #text
        local align = cfg.align or 'center'
        if align == 'center' then
          x = x - math.floor(totalW / 2 + 0.5)
        elseif align == 'right' then
          x = x - totalW
        end
        local startX = x
        love.graphics.setColor(hudDim, hudDim, hudDim, 1)
        local xx = x
        for i = 1, #text do
          local ch = text:sub(i, i)
          local pos = fontSet.order:find(ch, 1, true)
          if pos then
            local q = fontSet.quads[pos]
            if q then
              love.graphics.draw(fontSet.image, q, math.floor(xx + 0.5), math.floor(y + 0.5), 0, scale, scale)
              xx = xx + fw * scale
            end
          end
        end
        -- Broken red blink overlay pass (same filter as slotbackground)
        if blinkActive and blinkCol and blinkAlpha and blinkAlpha > 0 then
          local sh = DrawFX.getAlphaMaskTintShader(); love.graphics.setShader(sh)
          sh:send('tintColor', { (blinkCol[1] or 1), (blinkCol[2] or 1), (blinkCol[3] or 1), (blinkAlpha or 0) })
          love.graphics.setColor(1, 1, 1, 1)
          local ox = startX
          for i = 1, #text do
            local ch = text:sub(i, i)
            local pos = fontSet.order:find(ch, 1, true)
            if pos then
              local q = fontSet.quads[pos]
              if q then
                love.graphics.draw(fontSet.image, q, math.floor(ox + 0.5), math.floor(y + 0.5), 0, scale, scale)
                ox = ox + fw * scale
              end
            end
          end
          love.graphics.setShader()
        end
      else
        -- Prefer coin sprite digits for numeric price when available; fallback to HUD font
        local price = getSpinPrice()
        local s = tostring(price)
        if (not showFree) and fontSet then
          local fw, fh = fontSet.frameW, fontSet.frameH
          local targetH = cfg.targetH or 8
          local scale = (fh > 0) and (targetH / fh) or 1
          local totalW = 0
          for i = 1, #s do
            local ch = s:sub(i, i)
            local pos = fontSet.order and fontSet.order:find(ch, 1, true)
            if pos then totalW = totalW + fw * scale end
          end
          local align = cfg.align or 'center'
          if align == 'center' then
            x = x - math.floor(totalW / 2 + 0.5)
          elseif align == 'right' then
            x = x - totalW
          end
          local startX = x
          setSpinPriceColor()
          local xx = x
          for i = 1, #s do
            local ch = s:sub(i, i)
            local pos = fontSet.order and fontSet.order:find(ch, 1, true)
            if pos then
              local q = fontSet.quads[pos]
              if q then
                love.graphics.draw(fontSet.image, q, math.floor(xx + 0.5), math.floor(y + 0.5), 0, scale, scale)
                xx = xx + fw * scale
              end
            end
          end
          -- Broken red blink overlay pass (same filter as slotbackground)
          if blinkActive and blinkCol and blinkAlpha and blinkAlpha > 0 then
            local sh = DrawFX.getAlphaMaskTintShader(); love.graphics.setShader(sh)
            sh:send('tintColor', { (blinkCol[1] or 1), (blinkCol[2] or 1), (blinkCol[3] or 1), (blinkAlpha or 0) })
            love.graphics.setColor(1, 1, 1, 1)
            local ox = startX
            for i = 1, #s do
              local ch = s:sub(i, i)
              local pos = fontSet.order and fontSet.order:find(ch, 1, true)
              if pos then
                local q = fontSet.quads[pos]
                if q then
                  love.graphics.draw(fontSet.image, q, math.floor(ox + 0.5), math.floor(y + 0.5), 0, scale, scale)
                  ox = ox + fw * scale
                end
              end
            end
            love.graphics.setShader()
          end
        else
          -- Fallback: HUD/coin font for text (FREE or number)
          local priceFont = (ui and ui.fontHudYS) or ui.fontCoin or ui.font or love.graphics.getFont()
          local priceScale = (ui and ui.fontHudYSScale) or ui.fontCoinScale or 1
          love.graphics.setFont(priceFont)
          local text = showFree and 'FREE' or s
          local tw = priceFont:getWidth(text) * priceScale
          local align = cfg.align or 'center'
          if align == 'center' then
            x = x - math.floor(tw / 2 + 0.5)
          elseif align == 'right' then
            x = x - tw
          end
          local px = math.floor(x + 0.5)
          local py = math.floor(y + 0.5)
          setSpinPriceColor()
          love.graphics.print(text, px, py, 0, priceScale, priceScale)
          -- Broken red blink overlay pass (same filter as slotbackground)
          if blinkActive and blinkCol and blinkAlpha and blinkAlpha > 0 then
            local sh = DrawFX.getAlphaMaskTintShader(); love.graphics.setShader(sh)
            sh:send('tintColor', { (blinkCol[1] or 1), (blinkCol[2] or 1), (blinkCol[3] or 1), (blinkAlpha or 0) })
            love.graphics.setColor(1, 1, 1, 1)
            love.graphics.print(text, px, py, 0, priceScale, priceScale)
            love.graphics.setShader()
          end
        end
      end
    end
  end
  if ui and ui._deferSymbolOddsTooltip then
    ui._deferSymbolOddsTooltip()
    ui._deferSymbolOddsTooltip = nil
  end
  -- Equipped core bar and pre-spin icon overlay (post-canvas; z-above all slot layers)
  do
    if lastLayout then
      drawEquippedCoresBar(lastLayout)
    end
    -- Pre-spin core icon overlay (travel -> shake -> return)
    do
      local seq = ui and ui._preSpinSeq
      if seq and seq.active and (seq.phase ~= 'init') and seq.cur and seq.queue and seq.queue[seq.i] then
        local inst = seq.queue[seq.i]
        local def = inst and inst.def
        local okC, CoresMod = pcall(require, 'src.game.cores')
        local img = okC and CoresMod and def and CoresMod.getIcon(def)
        if img then
          local iw, ih = img:getWidth(), img:getHeight()
          local sx = seq.cur.sx or 1
          local sy = seq.cur.sy or sx
          -- Compute destination anchor under slot (stick to slot motion)
          local cfg = ui and ui.coreEquipped and ui.coreEquipped.preSpin
          local ax = lastLayout and lastLayout.slotPanel and (lastLayout.slotPanel.x + lastLayout.slotPanel.w * 0.5) or
              (ui.virtual.W * 0.5)
          local ay = lastLayout and lastLayout.slotPanel and (lastLayout.slotPanel.y + lastLayout.slotPanel.h) or
              (ui.virtual.H * 0.5)
          local offYAnchor = math.floor(((slotBgAnim and slotBgAnim.y or 0) + (spinShake.y or 0) + stickyNudgeY + jackpotShakeY + ((slotBgJitter and slotBgJitter.y) or 0)) +
            0.5)
          if cfg and cfg.dest and cfg.dest.anchor == 'slot-bottom-center' then
            ax = ax + (cfg.dest.offsetX or 0)
            ay = ay + (cfg.dest.offsetY or 0) + offYAnchor
          else
            ay = ay + offYAnchor
          end
          local function easeOutCubic(u)
            if u <= 0 then return 0 end
            if u >= 1 then return 1 end
            local v = 1 - (1 - u) * (1 - u) * (1 - u)
            return v
          end
          local cx, cy
          if seq.phase == 'move' then
            local u = easeOutCubic(math.max(0, math.min(1, (seq.t or 0) / math.max(0.0001, seq.moveSec or 0.22))))
            cx = (seq.cur.ox or 0) + (ax - (seq.cur.ox or 0)) * u
            cy = (seq.cur.oy or 0) + (ay - (seq.cur.oy or 0)) * u
          elseif seq.phase == 'hold' then
            cx, cy = ax, ay
            local s = seq.shake or { ampPx = 2.0, freqHz = 9.0, quantize = true, pixelStep = 1 }
            local amp = math.max(0, s.ampPx or 0)
            local f = s.freqHz or 0
            if amp > 0 and f > 0 then
              local t = love.timer.getTime()
              local ox = amp * math.sin(2 * math.pi * f * t)
              local oy = amp * math.cos(2 * math.pi * f * t)
              if s.quantize then
                local step = math.max(1, math.floor((s.pixelStep or 1) + 0.0))
                ox = step * math.floor(ox / step + 0.5)
                oy = step * math.floor(oy / step + 0.5)
              end
              cx = cx + ox
              cy = cy + oy
            end
          elseif seq.phase == 'return' then
            local u = easeOutCubic(math.max(0, math.min(1, (seq.t or 0) / math.max(0.0001, seq.returnSec or 0.20))))
            cx = ax + ((seq.cur.ox or 0) - ax) * u
            cy = ay + ((seq.cur.oy or 0) - ay) * u
          else
            cx, cy = seq.cur.ox or 0, seq.cur.oy or 0
          end
          -- Outline with rarity color (match bar outline color during travel)
          do
            local sh = DrawFX.getImageOutlineShader()
            love.graphics.setShader(sh)
            sh:send('texelStep', { 1.0 / (math.max(1, iw) * sx), 1.0 / (math.max(1, ih) * sy) })
            local rcolor = nil
            if okC and CoresMod and CoresMod.getRarity then
              local _, rc = CoresMod.getRarity(def)
              rcolor = rc
            end
            sh:send('outlineColor', rcolor or { 1, 1, 1, 1 })
            sh:send('threshold', 0.01)
            sh:send('radiusPx', 1.0)
            love.graphics.setColor(1, 1, 1, 1)
            love.graphics.draw(img, math.floor(cx + 0.5), math.floor(cy + 0.5), 0, sx, sy, iw * 0.5, ih * 0.5)
            love.graphics.setShader()
          end
          love.graphics.setColor(1, 1, 1, 1)
          love.graphics.draw(img, math.floor(cx + 0.5), math.floor(cy + 0.5), 0, sx, sy, iw * 0.5, ih * 0.5)
        end
      end
    end
  end

  -- Sandbox: next-spin winning lines control on the slot side (not on battlefield)
  do
    if battlefield and battlefield.sandboxMode and battlefield.mode ~= 'battle' then
      local rects = getSandboxNextLinesRects()
      if rects then
        -- Draw label and +/- buttons with current value (0..5 or '-')
        local v = (slot and type(slot.sandboxNextWinLines) == 'number') and
            math.max(0, math.min(5, math.floor(slot.sandboxNextWinLines))) or nil
        local label = "승리줄:"
        love.graphics.setColor(1, 1, 1, 0.9)
        love.graphics.setFont(ui.font)
        love.graphics.print(label, rects.label.x, rects.label.y)
        -- minus button box
        love.graphics.setColor(0, 0, 0, 0.35)
        love.graphics.rectangle('fill', rects.minus.x, rects.minus.y, rects.minus.w, rects.minus.h, 2, 2)
        love.graphics.setColor(1, 1, 1, 0.9)
        love.graphics.rectangle('line', rects.minus.x, rects.minus.y, rects.minus.w, rects.minus.h, 2, 2)
        love.graphics.print('-', rects.minus.x + 3, rects.minus.y - 1)
        -- value
        local vs = v and tostring(v) or '-'
        love.graphics.setColor(1, 1, 1, 0.95)
        love.graphics.print(vs, rects.valueX, rects.valueY)
        -- plus button box
        love.graphics.setColor(0, 0, 0, 0.35)
        love.graphics.rectangle('fill', rects.plus.x, rects.plus.y, rects.plus.w, rects.plus.h, 2, 2)
        love.graphics.setColor(1, 1, 1, 0.9)
        love.graphics.rectangle('line', rects.plus.x, rects.plus.y, rects.plus.w, rects.plus.h, 2, 2)
        love.graphics.print('+', rects.plus.x + 3, rects.plus.y - 1)
        -- Symbol picker directly below: cycle symbol used for forced winning lines (persistent)
        do
          local sy = rects.label.y + math.floor(54 * (ui.scale or 1)) -- place below existing debug lines
          local sx = rects.label.x
          local pickerLabel = '심볼:'
          love.graphics.setColor(1, 1, 1, 0.9)
          love.graphics.setFont(ui.font)
          love.graphics.print(pickerLabel, sx, sy)
          local symbolsList = { 'W', 'A', 'S', 'M', 'H', 'D' }
          local cur = slot.sandboxNextWinSymbol
          -- Draw a compact row of buttons
          local btnW = math.floor(16 * (ui.scale or 1))
          local btnH = math.floor(12 * (ui.scale or 1))
          local gap = math.floor(4 * (ui.scale or 1))
          local bx = sx + 44
          for i, sym in ipairs(symbolsList) do
            local x = bx + (i - 1) * (btnW + gap)
            love.graphics.setColor(0, 0, 0, 0.35)
            love.graphics.rectangle('fill', x, sy - 2, btnW, btnH, 2, 2)
            if cur == sym then
              love.graphics.setColor(1, 1, 1, 0.95)
            else
              love.graphics.setColor(1, 1, 1, 0.5)
            end
            love.graphics.rectangle('line', x, sy - 2, btnW, btnH, 2, 2)
            local fw = ui.font:getWidth(sym)
            love.graphics.print(sym, x + math.floor((btnW - fw) / 2), sy - 3)
          end
          -- '랜덤' toggle button at end (clears selection)
          local rx = bx + (#symbolsList) * (btnW + gap)
          love.graphics.setColor(0, 0, 0, 0.35)
          love.graphics.rectangle('fill', rx, sy - 2, btnW + 12, btnH, 2, 2)
          love.graphics.setColor((cur == nil) and 1 or 1, (cur == nil) and 1 or 1, (cur == nil) and 1 or 1,
            (cur == nil) and 0.95 or 0.5)
          love.graphics.rectangle('line', rx, sy - 2, btnW + 12, btnH, 2, 2)
          local randLabel = '랜덤'
          love.graphics.print(randLabel, rx + 2, sy - 3)
          -- Cache picker button bounds for click handling
          slot._sandboxSymbolPicker = {
            x = bx,
            y = sy - 2,
            w = (#symbolsList) * (btnW + gap) - gap,
            h = btnH,
            btnW =
                btnW,
            btnH = btnH,
            gap = gap,
            symbols = symbolsList,
            randX = rx,
            randW = btnW + 12
          }
        end
        -- Rarity picker below symbol picker: force unit grade for next spawns
        do
          local sy = rects.label.y + math.floor(70 * (ui.scale or 1))
          local sx = rects.label.x
          local pickerLabel = '희귀도:'
          love.graphics.setColor(1, 1, 1, 0.9)
          love.graphics.setFont(ui.font)
          love.graphics.print(pickerLabel, sx, sy)
          local items = {
            { key = 'normal', label = '일반' },
            { key = 'advanced', label = '고급' },
            { key = 'rare', label = '희귀' },
            { key = 'legendary', label = '전설' },
            { key = 'prism', label = '프리즘' },
          }
          local cur = slot.sandboxNextWinGrade
          local btnW = math.floor(30 * (ui.scale or 1))
          local btnH = math.floor(12 * (ui.scale or 1))
          local gap = math.floor(4 * (ui.scale or 1))
          local bx = sx + math.floor(52 * (ui.scale or 1))
          for i, it in ipairs(items) do
            local x = bx + (i - 1) * (btnW + gap)
            love.graphics.setColor(0, 0, 0, 0.35)
            love.graphics.rectangle('fill', x, sy - 2, btnW, btnH, 2, 2)
            if cur == it.key then
              love.graphics.setColor(1, 1, 1, 0.95)
            else
              love.graphics.setColor(1, 1, 1, 0.5)
            end
            love.graphics.rectangle('line', x, sy - 2, btnW, btnH, 2, 2)
            local fw = ui.font:getWidth(it.label)
            love.graphics.print(it.label, x + math.floor((btnW - fw) / 2), sy - 3)
          end
          -- '랜덤' toggle button at end (clears selection)
          local rx = bx + (#items) * (btnW + gap)
          love.graphics.setColor(0, 0, 0, 0.35)
          love.graphics.rectangle('fill', rx, sy - 2, btnW + 12, btnH, 2, 2)
          love.graphics.setColor((cur == nil) and 1 or 1, (cur == nil) and 1 or 1, (cur == nil) and 1 or 1,
            (cur == nil) and 0.95 or 0.5)
          love.graphics.rectangle('line', rx, sy - 2, btnW + 12, btnH, 2, 2)
          local randLabel = '랜덤'
          love.graphics.print(randLabel, rx + 2, sy - 3)
          -- Cache picker button bounds for click handling
          slot._sandboxRarityPicker = {
            x = bx,
            y = sy - 2,
            w = (#items) * (btnW + gap) - gap,
            h = btnH,
            btnW = btnW,
            btnH =
                btnH,
            gap = gap,
            items = items,
            randX = rx,
            randW = btnW + 12
          }
        end
        -- Debug (Sandbox): show estimated natural line win probability
        -- Sandbox grade probability weights. Used when rarity picker above is set to random.
        do
          local sy = rects.label.y + math.floor(88 * (ui.scale or 1))
          local sx = rects.label.x
          local scale = ui.scale or 1
          local order = { 'normal', 'advanced', 'rare', 'legendary', 'prism' }
          local short = { normal = 'N', advanced = 'A', rare = 'R', legendary = 'L', prism = 'P' }
          local probs = (battlefield.getSandboxGradeProbabilities and battlefield:getSandboxGradeProbabilities()) or {}
          local cur = battlefield.sandboxGradeWeightKey or 'normal'
          local btnW = math.floor(14 * scale)
          local btnH = math.floor(12 * scale)
          local gap = math.floor(4 * scale)
          love.graphics.setColor(1, 1, 1, 0.9)
          love.graphics.setFont(ui.font)
          love.graphics.print('Grade%', sx, sy)

          local prevX = sx + math.floor(48 * scale)
          local valueX = prevX + btnW + gap
          local nextX = valueX + math.floor(30 * scale) + gap
          local minusX = nextX + btnW + gap * 2
          local plusX = minusX + btnW + gap
          local resetX = plusX + btnW + gap
          local y = sy - 2
          local function drawBox(x, w, text, active)
            love.graphics.setColor(0, 0, 0, 0.35)
            love.graphics.rectangle('fill', x, y, w, btnH, 2, 2)
            love.graphics.setColor(1, 1, 1, active and 0.95 or 0.65)
            love.graphics.rectangle('line', x, y, w, btnH, 2, 2)
            local fw = ui.font:getWidth(text)
            love.graphics.print(text, x + math.floor((w - fw) / 2), y - 1)
          end
          drawBox(prevX, btnW, '<', true)
          drawBox(valueX, math.floor(30 * scale), short[cur] or '?', true)
          drawBox(nextX, btnW, '>', true)
          drawBox(minusX, btnW, '-', true)
          drawBox(plusX, btnW, '+', true)
          drawBox(resetX, math.floor(22 * scale), 'RST', true)

          local listX = resetX + math.floor(28 * scale)
          local parts = {}
          for _, k in ipairs(order) do
            table.insert(parts, string.format('%s%d', short[k] or '?', math.floor(((probs[k] or 0) * 100) + 0.5)))
          end
          love.graphics.setColor(1, 1, 1, 0.78)
          love.graphics.print(table.concat(parts, ' '), listX, sy)
          slot._sandboxGradeProbControl = {
            prev = { x = prevX, y = y, w = btnW, h = btnH },
            next = { x = nextX, y = y, w = btnW, h = btnH },
            minus = { x = minusX, y = y, w = btnW, h = btnH },
            plus = { x = plusX, y = y, w = btnW, h = btnH },
            reset = { x = resetX, y = y, w = math.floor(22 * scale), h = btnH },
          }
        end

        -- Debug (Sandbox): show estimated line win probability INCLUDING the in-game suppression logic
        do
          ui._sandboxLineProb = ui._sandboxLineProb or { p = nil, t = 0, trials = 0 }
          local now = (love.timer and love.timer.getTime and love.timer.getTime()) or 0
          if (ui._sandboxLineProb.p == nil) or ((now - (ui._sandboxLineProb.t or 0)) > 2.0) then
            local okSim, Sim = pcall(require, 'src.game.sim')
            if okSim and Sim and type(Sim.simulateEffective) == 'function' then
              -- Keep this small to avoid hitches; refreshed occasionally.
              local res = Sim.simulateEffective(5000)
              ui._sandboxLineProb.p = (res and res.effectiveAtLeastOne) or 0
              ui._sandboxLineProb.trials = (res and res.trials) or 0
              ui._sandboxLineProb.t = now
            else
              ui._sandboxLineProb.p = 0
              ui._sandboxLineProb.trials = 0
              ui._sandboxLineProb.t = now
            end
          end
          local p = tonumber(ui._sandboxLineProb.p or 0) or 0
          local pct = math.max(0, math.min(100, p * 100))
          local text = string.format('라인 확률(자연): %.1f%%', pct)
          love.graphics.setColor(1, 1, 1, 0.85)
          love.graphics.setFont(ui.font)
          -- Place just below the controls row to avoid overlap
          local baseY = math.max(rects.label.y, rects.minus.y + rects.minus.h)
          if slot and slot._sandboxRarityPicker then
            baseY = math.max(baseY, slot._sandboxRarityPicker.y + slot._sandboxRarityPicker.h)
          elseif slot and slot._sandboxSymbolPicker then
            baseY = math.max(baseY, slot._sandboxSymbolPicker.y + slot._sandboxSymbolPicker.h)
          end
          if slot and slot._sandboxGradeProbControl and slot._sandboxGradeProbControl.reset then
            baseY = math.max(baseY, slot._sandboxGradeProbControl.reset.y + slot._sandboxGradeProbControl.reset.h)
          end
          local gapY = math.floor(4 * (ui.scale or 1))
          love.graphics.print(text, rects.label.x, baseY + gapY)
        end
        -- Disabled legacy Wishlamp jackpot-chain debug block.
        if false then
          local ok, Cores = pcall(require, 'src.game.cores')
          local pending = false
          local activeNow, successNow = false, false
          if ok and Cores and type(Cores.getActive) == 'function' then
            local list = Cores.getActive()
            for _, inst in ipairs(list or {}) do
              if inst and inst.key == 'Wishlamp' then
                if inst._wishJackpotNext then pending = true end
                if inst._uiActiveThisSpin then activeNow = true end
                if inst._uiActiveThisSpin and inst._uiTrigger then successNow = true end
              end
            end
          end
          local label
          if pending then
            label = '연속 잭팟 확률: 10% (대기)'
          elseif activeNow and successNow then
            label = '연속 잭팟: 성공 (강제 5줄)'
          elseif activeNow then
            label = '연속 잭팟: 시도 중 (10%)'
          else
            label = '연속 잭팟 확률: 0%'
          end
          love.graphics.setColor(1, 1, 0.8, 0.85)
          love.graphics.setFont(ui.font)
          local baseY = math.max(rects.label.y, rects.minus.y + rects.minus.h)
          local gapY = math.floor(4 * (ui.scale or 1))
          love.graphics.print(label, rects.label.x, baseY + gapY + 12)
        end
        -- Debug: show overall jackpot probability for the next spin (Resonoscope + Purusa + Sandbox override)
        do
          local pJack = 0.0
          local note = nil
          -- Sandbox override: if user set exact 5 winning lines, it's guaranteed
          if v and v == 5 then
            pJack = 1.0
            note = '(샌드박스)'
          else
            local ok, Cores = pcall(require, 'src.game.cores')
            if ok and Cores and type(Cores.getActive) == 'function' then
              local list = Cores.getActive()
              local wid = (battlefield and battlefield.wave and tonumber(battlefield.wave.id)) or nil
              local pReso, pPurusa = 0.0, 0.0
              for _, inst in ipairs(list or {}) do
                if inst then
                  if inst.key == 'Resonoscope' and inst._resonoJackpotNext then pReso = 0.01 end
                  -- Purusa's Verdict: first spin of wave has a 0.4% chance to force a jackpot
                  if wid ~= nil and inst.key == 'PurusaVerdict' and (inst._purusaUsedWave or -1) ~= wid then pPurusa = 0.004 end
                  -- If any already triggered this spin (prepareSpin), jackpot is forced
                  if inst._uiActiveThisSpin and inst._uiTrigger and (inst.key == 'Resonoscope' or inst.key == 'PurusaVerdict') then
                    pJack = 1.0
                  end
                end
              end
              if pJack < 1.0 then
                pJack = 1 - (1 - pReso) * (1 - pPurusa)
              end
            end
          end
          local pct = math.max(0, math.min(100, (pJack or 0) * 100))
          local text
          if pJack >= 1.0 then
            text = '잭팟 확률: 100% ' .. (note or '(강제)')
          else
            text = string.format('잭팟 확률: %.1f%%', pct)
          end
          love.graphics.setColor(0.8, 1, 0.9, 0.9)
          love.graphics.setFont(ui.font)
          local baseY = math.max(rects.label.y, rects.minus.y + rects.minus.h)
          local gapY = math.floor(4 * (ui.scale or 1))
          love.graphics.print(text, rects.label.x, baseY + gapY + 24)
        end
      end
      -- Sandbox: 정수 add control (slot side)
      do
        local r2 = getSandboxJungsuRects()
        if r2 then
          ui._sandboxJungsuAmt = ui._sandboxJungsuAmt or 1
          if ui._sandboxJungsuAmt < 0 then ui._sandboxJungsuAmt = 0 end
          local amt = ui._sandboxJungsuAmt
          local isEn = (_G.currentGameLang or 'ko') == 'en'
          love.graphics.setColor(1, 1, 1, 0.9)
          love.graphics.setFont(ui.font)
          love.graphics.print(isEn and 'Essence:' or '정수:', r2.label.x, r2.label.y)
          -- minus
          love.graphics.setColor(0, 0, 0, 0.35)
          love.graphics.rectangle('fill', r2.minus.x, r2.minus.y, r2.minus.w, r2.minus.h, 2, 2)
          love.graphics.setColor(1, 1, 1, 0.9)
          love.graphics.rectangle('line', r2.minus.x, r2.minus.y, r2.minus.w, r2.minus.h, 2, 2)
          love.graphics.print('-', r2.minus.x + 3, r2.minus.y - 1)
          -- value
          love.graphics.setColor(1, 1, 1, 0.95)
          love.graphics.print(tostring(amt), r2.valueX, r2.valueY)
          -- plus
          love.graphics.setColor(0, 0, 0, 0.35)
          love.graphics.rectangle('fill', r2.plus.x, r2.plus.y, r2.plus.w, r2.plus.h, 2, 2)
          love.graphics.setColor(1, 1, 1, 0.9)
          love.graphics.rectangle('line', r2.plus.x, r2.plus.y, r2.plus.w, r2.plus.h, 2, 2)
          love.graphics.print('+', r2.plus.x + 3, r2.plus.y - 1)
          -- add button
          love.graphics.setColor(0, 0, 0, 0.35)
          love.graphics.rectangle('fill', r2.add.x, r2.add.y, r2.add.w, r2.add.h, 2, 2)
          love.graphics.setColor(1, 1, 1, 0.9)
          love.graphics.rectangle('line', r2.add.x, r2.add.y, r2.add.w, r2.add.h, 2, 2)
          love.graphics.print(isEn and 'Add' or '추가', r2.add.x + 3, r2.add.y - 1)
        end
      end
      -- Sandbox: gold add control (slot side)
      do
        local r3 = getSandboxGoldRects()
        if r3 then
          ui._sandboxGoldAmt = ui._sandboxGoldAmt or 100
          if ui._sandboxGoldAmt < 0 then ui._sandboxGoldAmt = 0 end
          local amt = ui._sandboxGoldAmt
          local isEn = (_G.currentGameLang or 'ko') == 'en'
          love.graphics.setColor(1, 1, 1, 0.9)
          love.graphics.setFont(ui.font)
          love.graphics.print(isEn and 'Gold:' or '골드:', r3.label.x, r3.label.y)
          love.graphics.setColor(0, 0, 0, 0.35)
          love.graphics.rectangle('fill', r3.minus.x, r3.minus.y, r3.minus.w, r3.minus.h, 2, 2)
          love.graphics.setColor(1, 1, 1, 0.9)
          love.graphics.rectangle('line', r3.minus.x, r3.minus.y, r3.minus.w, r3.minus.h, 2, 2)
          love.graphics.print('-', r3.minus.x + 3, r3.minus.y - 1)
          love.graphics.setColor(1, 1, 1, 0.95)
          love.graphics.print(tostring(amt), r3.valueX, r3.valueY)
          love.graphics.setColor(0, 0, 0, 0.35)
          love.graphics.rectangle('fill', r3.plus.x, r3.plus.y, r3.plus.w, r3.plus.h, 2, 2)
          love.graphics.setColor(1, 1, 1, 0.9)
          love.graphics.rectangle('line', r3.plus.x, r3.plus.y, r3.plus.w, r3.plus.h, 2, 2)
          love.graphics.print('+', r3.plus.x + 3, r3.plus.y - 1)
          love.graphics.setColor(0, 0, 0, 0.35)
          love.graphics.rectangle('fill', r3.add.x, r3.add.y, r3.add.w, r3.add.h, 2, 2)
          love.graphics.setColor(1, 1, 1, 0.9)
          love.graphics.rectangle('line', r3.add.x, r3.add.y, r3.add.w, r3.add.h, 2, 2)
          love.graphics.print(isEn and 'Add' or '추가', r3.add.x + 3, r3.add.y - 1)
        end
      end
    end
  end
  -- Sandbox: core equip control below battlefield
  do
    if battlefield and battlefield.sandboxMode and battlefield.mode ~= 'battle' then
      local rects = getSandboxCoreEquipRects()
      if rects then
        -- Initialize selectable core IDs
        battlefield._coreIds = battlefield._coreIds or (function()
          local ok, Cores = pcall(require, 'src.game.cores')
          local ids = (ok and Cores and Cores.getIds and Cores.getIds()) or {}
          return (#ids > 0) and ids or { '01' }
        end)()
        battlefield._coreIdx = math.max(1, math.floor(battlefield._coreIdx or 1))
        if battlefield._coreIdx > #battlefield._coreIds then battlefield._coreIdx = #battlefield._coreIds end
        local curId = battlefield._coreIds[battlefield._coreIdx] or '-'
        local isEn = (_G.currentGameLang or 'ko') == 'en'
        -- Draw label and controls
        love.graphics.setColor(1, 1, 1, 0.9)
        love.graphics.setFont(ui.font)
        love.graphics.print(isEn and 'Core ID:' or '코어ID:', rects.label.x, rects.label.y)
        -- minus button box
        love.graphics.setColor(0, 0, 0, 0.35)
        love.graphics.rectangle('fill', rects.minus.x, rects.minus.y, rects.minus.w, rects.minus.h, 2, 2)
        love.graphics.setColor(1, 1, 1, 0.9)
        love.graphics.rectangle('line', rects.minus.x, rects.minus.y, rects.minus.w, rects.minus.h, 2, 2)
        love.graphics.print('-', rects.minus.x + 3, rects.minus.y - 1)
        -- value (ID)
        love.graphics.setColor(1, 1, 1, 0.95)
        love.graphics.print(tostring(curId), rects.valueX, rects.valueY)
        -- plus button box
        love.graphics.setColor(0, 0, 0, 0.35)
        love.graphics.rectangle('fill', rects.plus.x, rects.plus.y, rects.plus.w, rects.plus.h, 2, 2)
        love.graphics.setColor(1, 1, 1, 0.9)
        love.graphics.rectangle('line', rects.plus.x, rects.plus.y, rects.plus.w, rects.plus.h, 2, 2)
        love.graphics.print('+', rects.plus.x + 3, rects.plus.y - 1)
        -- equip button
        love.graphics.setColor(0, 0, 0, 0.35)
        love.graphics.rectangle('fill', rects.equip.x, rects.equip.y, rects.equip.w, rects.equip.h, 2, 2)
        love.graphics.setColor(1, 1, 1, 0.9)
        love.graphics.rectangle('line', rects.equip.x, rects.equip.y, rects.equip.w, rects.equip.h, 2, 2)
        love.graphics.print(isEn and 'Equip' or '장착', rects.equip.x + 4, rects.equip.y - 1)

        -- alert test button
        if rects.alert then
          love.graphics.setColor(0, 0, 0, 0.35)
          love.graphics.rectangle('fill', rects.alert.x, rects.alert.y, rects.alert.w, rects.alert.h, 2, 2)
          love.graphics.setColor(1, 1, 1, 0.9)
          love.graphics.rectangle('line', rects.alert.x, rects.alert.y, rects.alert.w, rects.alert.h, 2, 2)
          love.graphics.print('ALERT', rects.alert.x + 4, rects.alert.y - 1)
        end
      end
    end
  end
  -- Sandbox: item guaranteed on the next successful shop reroll.
  do
    if battlefield and battlefield.sandboxMode and battlefield.mode ~= 'battle' then
      local rects = getSandboxNextItemRects()
      if rects then
        local ok, Item = pcall(require, 'src.game.item')
        local defs = (ok and Item and Item.getAll and Item.getAll()) or {}
        battlefield._sandboxItemIndex = math.max(1, math.floor(battlefield._sandboxItemIndex or 1))
        if #defs > 0 and battlefield._sandboxItemIndex > #defs then battlefield._sandboxItemIndex = #defs end
        local pending = ui and ui._sandboxForcedNextItemId
        local selected = pending and Item and Item.getById and Item.getById(pending)
            or (#defs > 0 and defs[battlefield._sandboxItemIndex] or nil)
        local currentLang = _G.currentGameLang or 'ko'
        local text = '-'
        if selected then
          local rawItemName = tostring(selected.name or '')
          local displayItemName = lang.getItemName(selected.id, rawItemName, currentLang)
          if currentLang ~= 'en' then
            displayItemName = tostring(displayItemName or ''):gsub('%s*%b()$', '')
          end
          text = tostring(selected.id) .. ' ' .. tostring(displayItemName or '')
        end

        love.graphics.setFont(ui.font)
        love.graphics.setColor(1, 1, 1, 0.9)
        love.graphics.print(lang.getText('next_item_label', currentLang), rects.label.x, rects.label.y)
        for _, r in ipairs({ rects.minus, rects.plus, rects.clear }) do
          love.graphics.setColor(0, 0, 0, 0.35)
          love.graphics.rectangle('fill', r.x, r.y, r.w, r.h, 2, 2)
          love.graphics.setColor(1, 1, 1, 0.9)
          love.graphics.rectangle('line', r.x, r.y, r.w, r.h, 2, 2)
        end
        love.graphics.print('-', rects.minus.x + 3, rects.minus.y - 1)
        love.graphics.print('+', rects.plus.x + 3, rects.plus.y - 1)
        love.graphics.print(lang.getText('clear_label', currentLang), rects.clear.x + 4, rects.clear.y - 1)
        love.graphics.setColor(pending and 1.0 or 0.72, pending and 0.84 or 0.72, pending and 0.32 or 0.72, 1)
        love.graphics.print(text, rects.valueX, rects.valueY)
      end
    end
  end
  local overlayActive = ui and ui.pauseOverlayState and ui.pauseOverlayState.active
  local suddenAlertActive = (ui and ui._suddenDeathAlertBanner and ui._suddenDeathAlertBanner.active) or false

  -- Sudden-death alert banner (슬라이드 정보창 — 현재 비활성)
  if render and render.drawSuddenDeathAlertBanner then
    render.drawSuddenDeathAlertBanner(ui, battlefield, loadedAssets)
  end
  
  if drawStageIntroBanner then drawStageIntroBanner() end
  
  love.graphics.pop()

  -- Draw core selection modal at the very end so it sits on top of everything
  if render and render.drawCoreSelectModal then
    love.graphics.push()
    love.graphics.translate(screenOffsetX, screenOffsetY)
    love.graphics.scale(screenScaleX or screenScale, screenScaleY or screenScale)
    render.drawCoreSelectModal(ui, loadedAssets)
    love.graphics.pop()
  end

  -- Always allow tooltip/imprint to draw; it handles its own internal modal state (greyout/rendering).
  -- Note: Drawn before Pause overlay and Game Over screen so it can be dimmed by them.
  -- NEW: Skip if gameOver is active so we can draw it on top of the dim overlay later.
  if (not suddenAlertActive) and tooltip and battlefield and (not battlefield.gameOver) then
    love.graphics.push()
    love.graphics.translate(screenOffsetX, screenOffsetY)
    love.graphics.scale(screenScaleX or screenScale, screenScaleY or screenScale)
    tooltip:draw(battlefield)
    love.graphics.pop()
  end
  -- Defensive: tooltip rendering may leave stencil test or shader active.
  -- Reset both to prevent them from bleeding into the stone grey-out overlay
  -- or the pause window draws that follow.
  love.graphics.setStencilTest()
  love.graphics.setShader()

  -- Restore tooltip mouse position after game elements but before pause/cursor.
  if tooltip and oldMX then
    tooltip.mouseX, tooltip.mouseY = oldMX, oldMY
  end

  -- Draw pause option overlay ABOVE everything else (except the cursor)
  local function drawPauseOptionOverlay(skipDim)
    local uiAssets         = loadedAssets and loadedAssets.ui
    local imgRope          = uiAssets and uiAssets.optionWindowRope
    local imgWin           = uiAssets and uiAssets.optionWindow
    local imgPauseBg       = uiAssets and uiAssets.pauseBackground
    local imgOptionPaperBg = uiAssets and uiAssets.optionPaperBackground
    local imgTop           = uiAssets and uiAssets.optionWindowTopbar
    local imgPlaytimeBg    = uiAssets and uiAssets.playtimeBackground
    local imgCreditsBg     = uiAssets and uiAssets.creditsBackground
    local imgBtnRope       = uiAssets and uiAssets.optionButtonRope
    local imgPlayDark      = uiAssets and uiAssets.playButtonDark
    local imgPlayBright    = uiAssets and uiAssets.playButton
    local imgReplayDark    = uiAssets and uiAssets.replayButtonDark
    local imgReplayBright  = uiAssets and uiAssets.replayButton
    local imgWikiDark      = uiAssets and uiAssets.wikiButtonDark
    local imgWikiBright    = uiAssets and uiAssets.wikiButton
    local imgOptionDark    = uiAssets and uiAssets.optionButtonDark
    local imgOptionBright  = uiAssets and uiAssets.optionButton
    local imgToMainDark    = uiAssets and uiAssets.toMainMenuButtonDark
    local imgToMainBright  = uiAssets and uiAssets.toMainMenuButton
    local st               = ui and ui.pauseOverlayState
    if st and (imgRope or imgWin) then
      love.graphics.push()
      love.graphics.translate(screenOffsetX, screenOffsetY)
      love.graphics.scale(screenScaleX or screenScale, screenScaleY or screenScale)
      local oy = math.floor((st.y or 0) + 0.5)
      local isSettings = st and (st.settingsMode == true)
      local pendingSettings = st and st._settingsPending and (not st.settingsMode)
      local cfgAll = ui and ui.pauseOverlay or {}
      local delaySettings = (cfgAll and cfgAll.settingsDelaySec) or 0.35
      local tPending = (st and st._settingsT) or 0
      local pPending = pendingSettings and math.min(1, tPending / math.max(0.0001, delaySettings)) or 0
      local function easeOutCubic(p) return 1 - (1 - p) * (1 - p) * (1 - p) end
      local fadeP = easeOutCubic(pPending)
      local floatUpPx = 28 -- upward travel while fading out
      -- Dim whole virtual screen over everything drawn so far (based on open progress)
      if not skipDim then
        do
          local cfg = ui and ui.pauseOverlay or {}
          local hiddenY = (cfg and cfg.hiddenY) or -((ui and ui.virtual and ui.virtual.H) or 128)
          local visibleY = (cfg and cfg.visibleY) or 0
          local denom = math.max(1, math.abs(visibleY - hiddenY))
          local p = math.max(0, math.min(1, (oy - hiddenY) / denom))
          local alpha = 0.65 * p
          if alpha > 0 then
            love.graphics.setColor(0, 0, 0, alpha)
            love.graphics.rectangle('fill', 0, 0, ui.virtual.W, ui.virtual.H)
            love.graphics.setColor(1, 1, 1, 1)
          end
        end
      end
      -- Draw window
      if imgWin then
        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.draw(imgWin, 0, oy)
      end
      -- Draw pause background ABOVE optionwindow
      -- - Normal pause view: static.
      -- - Pending settings: float up + fade out together with label.
      -- - Settings mode: delayed drop-in like optionPaperBackground.
      do
        local cfgPB = ui and ui.pauseOverlay and ui.pauseOverlay.pauseBackground
        if imgPauseBg and cfgPB and cfgPB.enabled ~= false then
          local s = cfgPB.scale or 1.0
          local bx = math.floor((cfgPB.offsetX or 0) + 0.5)
          local byBase = math.floor((cfgPB.offsetY or 0) + 0.5)
          local by = byBase
          local alpha = 1
          if pendingSettings and (not isSettings) then
            -- Same float-up + fade-out as the pause title
            by = byBase - floatUpPx * fadeP
            alpha = 1 - fadeP
          elseif isSettings then
            -- Mirror optionPaperBackground behavior when settings mode is active
            local dropDelay = 0.08
            local dropDur = 0.45
            local tPaper = st.settingsPaperT or 0
            local extraY
            if tPaper < dropDelay then
              alpha = 0
              extraY = -40
            else
              local p = math.min(1, (tPaper - dropDelay) / dropDur)
              local pe = easeOutCubic(p)
              alpha = p
              extraY = -40 * (1 - pe)
            end
            by = byBase + extraY
          end
          love.graphics.setColor(1, 1, 1, alpha)
          love.graphics.draw(imgPauseBg, bx, oy + by, 0, s, s)
          love.graphics.setColor(1, 1, 1, 1)
        end
      end
      -- Draw playtime background ABOVE optionwindow when NOT in settings mode (animate fade+float during pending settings)
      do
        if not isSettings then
          local cfgPT = ui and ui.pauseOverlay and ui.pauseOverlay.playtimeBackground
          if imgPlaytimeBg and cfgPT and cfgPT.enabled ~= false then
            local s = cfgPT.scale or 1.0
            local bx = math.floor((cfgPT.offsetX or 0) + 0.5)
            local byBase = math.floor((cfgPT.offsetY or 0) + 0.5)
            local by = byBase - floatUpPx * fadeP
            local alpha = 1 - fadeP
            love.graphics.setColor(1, 1, 1, alpha)
            love.graphics.draw(imgPlaytimeBg, bx, oy + by, 0, s, s)
            love.graphics.setColor(1, 1, 1, 1)
          end
        end
      end
      -- Draw credits background ABOVE optionwindow when NOT in settings mode (animate fade+float during pending settings)
      do
        if not isSettings then
          local cfgCR = ui and ui.pauseOverlay and ui.pauseOverlay.creditsBackground
          if imgCreditsBg and cfgCR and cfgCR.enabled ~= false then
            local s = cfgCR.scale or 1.0
            local bx = math.floor((cfgCR.offsetX or 0) + 0.5)
            local byBase = math.floor((cfgCR.offsetY or 0) + 0.5)
            local by = byBase - floatUpPx * fadeP
            local alpha = 1 - fadeP
            love.graphics.setColor(1, 1, 1, alpha)
            love.graphics.draw(imgCreditsBg, bx, oy + by, 0, s, s)
            love.graphics.setColor(1, 1, 1, 1)
            if __slotDrawCreditsScroll then
              __slotDrawCreditsScroll(ui, imgCreditsBg, bx, oy + by, s, alpha)
            end
          end
        end
      end
      -- Draw option paper background ABOVE optionwindow only in settings mode
      do
        if isSettings then
          local cfgOP = ui and ui.pauseOverlay and ui.pauseOverlay.optionPaperBackground
          if imgOptionPaperBg and cfgOP and cfgOP.enabled ~= false then
            local s = cfgOP.scale or 1.0
            local paperW = math.floor(imgOptionPaperBg:getWidth() * s + 0.5)
            local bx = math.floor((ui.virtual.W - paperW) / 2)
            local byBase = math.floor((cfgOP.offsetY or 0) + 0.5)
            -- Delayed drop-in animation after settings activate
            local dropDelay = 0.08
            local dropDur = 0.45
            local tPaper = st.settingsPaperT or 0
            local alpha, extraY
            if tPaper < dropDelay then
              alpha = 0
              extraY = -40
            else
              local p = math.min(1, (tPaper - dropDelay) / dropDur)
              local pe = easeOutCubic(p)
              alpha = p
              extraY = -40 * (1 - pe)
            end
            local by = byBase + extraY
            love.graphics.setColor(1, 1, 1, alpha)
            love.graphics.draw(imgOptionPaperBg, bx, oy + by, 0, s, s)
            love.graphics.setColor(1, 1, 1, 1)

            -- Draw settings widgets if in settings mode
            if isSettings and alpha > 0 then
              local paperW = math.floor(imgOptionPaperBg:getWidth() * s + 0.5)
              local paperH = math.floor(imgOptionPaperBg:getHeight() * s + 0.5)

              local contentX, contentY, contentW, contentH = computeOptionPaperContentRect(bx, oy + by, paperW, paperH,
                cfgOP)
              contentX, contentY, contentW, contentH = getSettingsListViewport(contentX, contentY, contentW, contentH)

              local items = getMenuSettingsItems('pause')
              local scrollY = st.settingsScrollY or 0

              drawSettingsWidgets(contentX, contentY, contentW, contentH, scrollY, items, st)
              love.graphics.setColor(1, 1, 1, 1)
            end
          end
        end
      end
      -- Draw playtime title and time text centered on playtimebackground (hidden in settings mode; animate fade+float during pending settings)
      do
        local cfgText = ui and ui.pauseOverlay and ui.pauseOverlay.playtimeText
        local cfgPT = ui and ui.pauseOverlay and ui.pauseOverlay.playtimeBackground
        if (not isSettings) and cfgText and (cfgText.enabled ~= false) and imgPlaytimeBg and cfgPT then
          local fontPrev = love.graphics.getFont()
          local font = (ui and ui.fontPauseTitle) or fontPrev
          if font then love.graphics.setFont(font) end
          local iw, ih = imgPlaytimeBg:getWidth(), imgPlaytimeBg:getHeight()
          local bx = math.floor((cfgPT.offsetX or 0) + 0.5)
          local byBase = math.floor((cfgPT.offsetY or 0) + 0.5)
          local by = byBase - floatUpPx * fadeP
          local alpha = 1 - fadeP
          local cx = bx + math.floor(iw * 0.5 + 0.5)
          -- Title
          do
            local text = lang.getText('play_time_label', _G.currentGameLang or 'ko')
            if text ~= '' then
              local ts = cfgText.titleScale or 1.0
              local tw = font and font:getWidth(text) or 0
              local x
              if cfgText.align == 'left' then
                x = bx + (cfgText.offsetX or 0)
              else
                x = math.floor(cx - (tw * ts) * 0.5 + (cfgText.offsetX or 0) + 0.5)
              end
              local baseY = by + math.floor((cfgText.yFracTitle or 0.18) * ih + 0.5)
              local y = math.floor(oy + baseY + (cfgText.titleOffsetY or 0) + 0.5)
              local col = cfgText.titleColor or { 1, 1, 1, 1 }
              love.graphics.setColor(col[1] or 1, col[2] or 1, col[3] or 1, (col[4] or 1) * alpha)
              love.graphics.print(text, x, y, 0, ts, ts)
            end
          end
          -- Time
          do
            local text = formatHMS(sessionPlayTimeSec or 0)
            if text ~= '' then
              local ts = cfgText.timeScale or 1.0
              local tw = font and font:getWidth(text) or 0
              local x
              if cfgText.align == 'left' then
                x = bx + (cfgText.offsetX or 0)
              else
                x = math.floor(cx - (tw * ts) * 0.5 + (cfgText.offsetX or 0) + 0.5)
              end
              local baseY = by + math.floor((cfgText.yFracTime or 0.35) * ih + 0.5)
              local y = math.floor(oy + baseY + (cfgText.timeOffsetY or 0) + 0.5)
              local col = cfgText.timeColor or { 1, 1, 1, 1 }
              love.graphics.setColor(col[1] or 1, col[2] or 1, col[3] or 1, (col[4] or 1) * alpha)
              love.graphics.print(text, x, y, 0, ts, ts)
            end
          end
          love.graphics.setColor(1, 1, 1, 1)
          if fontPrev then love.graphics.setFont(fontPrev) end
        end
      end
      -- Draw pause/settings title text on the pause background
      -- - Normal pause view (not settings, not pending): shows '일시정지'.
      -- - Pending settings transition: same label floats up + fades out with pausebackground.
      -- - Settings mode: label reappears as '설정' using the same delayed drop-in as optionPaperBackground.
      do
        local cfgTitle = ui and ui.pauseOverlay and ui.pauseOverlay.pauseTitle
        if cfgTitle and (cfgTitle.enabled ~= false) and imgPauseBg then
          local fontPrev = love.graphics.getFont()
          local font = (ui and ui.fontPauseTitle) or fontPrev
          if font then love.graphics.setFont(font) end

          -- Choose text based on mode
          local currentLang = (ui and ui.menuSettings and ui.menuSettings.language) or 'ko'
          local baseText = lang.getText(cfgTitle.text or 'menu_pause', currentLang)
          local settingsText = cfgTitle.settingsText or lang.getText('settings_title', currentLang)
          local text
          if isSettings then
            text = tostring(settingsText)
          else
            text = tostring(baseText)
          end

          local ts = cfgTitle.scale or 1.0
          local iw, ih = imgPauseBg:getWidth(), imgPauseBg:getHeight()
          local bx = math.floor(((ui and ui.pauseOverlay and ui.pauseOverlay.pauseBackground and ui.pauseOverlay.pauseBackground.offsetX) or 0) +
            0.5)
          local byBase = math.floor(((ui and ui.pauseOverlay and ui.pauseOverlay.pauseBackground and ui.pauseOverlay.pauseBackground.offsetY) or 0) +
            0.5)
          local by = byBase
          local alpha = 1.0

          -- When transitioning into settings, float up and fade out with fadeP.
          if pendingSettings and (not isSettings) then
            by = byBase - floatUpPx * fadeP
            alpha = 1 - fadeP
          elseif isSettings then
            -- In settings mode, mirror optionPaperBackground delayed drop-in.
            local dropDelay = 0.08
            local dropDur = 0.45
            local tPaper = st.settingsPaperT or 0
            if tPaper < dropDelay then
              alpha = 0
              by = byBase - 40
            else
              local p = math.min(1, (tPaper - dropDelay) / dropDur)
              local pe = easeOutCubic(p)
              alpha = p
              by = byBase - 40 * (1 - pe)
            end
          end

          local cx = bx + math.floor(iw * 0.5 + 0.5)
          local baseY = by + math.floor((cfgTitle.yFrac or 0.22) * ih + 0.5)
          local tw = font and font:getWidth(text) or 0
          local x
          if cfgTitle.align == 'left' then
            x = bx + (cfgTitle.offsetX or 0)
          else
            x = math.floor(cx - (tw * ts) * 0.5 + (cfgTitle.offsetX or 0) + 0.5)
          end
          local y = math.floor(oy + baseY + (cfgTitle.offsetY or 0) + 0.5)
          local col = cfgTitle.color or { 1, 1, 1, 1 }
          love.graphics.setColor(col[1] or 1, col[2] or 1, col[3] or 1, alpha * (col[4] or 1))
          love.graphics.print(text, x, y, 0, ts, ts)
          love.graphics.setColor(1, 1, 1, 1)
          if fontPrev then love.graphics.setFont(fontPrev) end
        end
      end
      -- Draw small button-ropes behind the topbar (optional)
      do
        local cfg = ui and ui.pauseOverlay and ui.pauseOverlay.buttonRopes
        if imgBtnRope and cfg and cfg.enabled and cfg.positions then
          local s = cfg.scale or 1.0
          local offX = math.floor((cfg.offsetX or 0) + 0.5)
          local offY = math.floor((cfg.offsetY or 0) + 0.5)
          love.graphics.setColor(1, 1, 1, 1)
          -- Motion settings for gentle vertical oscillation
          local motion = cfg.motion
          local timeNow = (love.timer and love.timer.getTime and love.timer.getTime()) or 0
          local function ropeOscY(idx)
            if motion and motion.enabled and (motion.amplitudePx or 0) > 0 and (motion.periodSec or 0) > 0 then
              local amp = motion.amplitudePx or 0
              local omega = (2 * math.pi) / (motion.periodSec or 1)
              local phase = (motion.basePhase or 0) + (idx - 1) * (motion.phaseStep or 0)
              local val = amp * math.sin(phase + omega * timeNow)
              return math.floor(val + 0.5)
            end
            return 0
          end
          -- First pass: build sorted order of ropes by X (ascending)
          local order = {}
          for i, p in ipairs(cfg.positions) do
            local x = math.floor((p.x or 0) + offX + 0.5)
            table.insert(order, { idx = i, x = x })
          end
          table.sort(order, function(a, b) return a.x < b.x end)
          local idx1 = order[1] and order[1].idx or nil
          local idx2 = order[2] and order[2].idx or nil
          local idx3 = order[3] and order[3].idx or nil
          local idx4 = order[4] and order[4].idx or nil
          local idx5 = order[5] and order[5].idx or nil

          -- If wiki is disabled, shift option and to-main to use idx3 and idx4
          local wb_cfg = ui and ui.pauseOverlay and ui.pauseOverlay.wikiButtonDark
          if wb_cfg and not wb_cfg.enabled then
            idx5 = idx4
            idx4 = idx3
            idx3 = nil
          end

          -- Draw dark play, replay, wiki, option, to-main FIRST so they are behind ropes, synced with oscillation
          do
            local pb = ui and ui.pauseOverlay and ui.pauseOverlay.playButtonDark
            local playHovered = st and st.playHovered or false
            local playDrawX, playDrawY, playScale
            local playExtraDrop = (st and st.buttonRopeDrop and idx1 and st.buttonRopeDrop[idx1]) or 0
            if (imgPlayDark or imgPlayBright) and pb and pb.enabled and idx1 then
              local p = cfg.positions[idx1]
              local sPB = pb.scale or 1.0
              local dx = math.floor((pb.offsetX or 0) + 0.5)
              local dy = math.floor((pb.offsetY or 0) + 0.5)
              local baseX = math.floor((p.x or 0) + offX + dx + 0.5)
              local baseY = math.floor((p.y or 0) + offY + oy + dy + ropeOscY(idx1) + playExtraDrop + 0.5)
              -- Compute intended draw X using dark image width for alignment baseline
              local iwDark = (imgPlayDark and imgPlayDark:getWidth()) or (imgPlayBright and imgPlayBright:getWidth()) or
                  0
              local drawX = baseX
              if pb.alignCenterX then
                drawX = math.floor(baseX - (iwDark * sPB) * 0.5 + 0.5)
              end
              playDrawX, playDrawY, playScale = drawX, baseY, sPB
              love.graphics.setColor(1, 1, 1, 1)
              if playHovered and imgPlayBright then
                love.graphics.draw(imgPlayBright, drawX, baseY, 0, sPB, sPB)
              elseif imgPlayDark then
                love.graphics.draw(imgPlayDark, drawX, baseY, 0, sPB, sPB)
              end
            end
            local rb = ui and ui.pauseOverlay and ui.pauseOverlay.replayButtonDark
            local _modalActive = (ui and ui._restartConfirm and ui._restartConfirm.active) == true
            local isRestartAction = _modalActive and
                (ui._restartConfirm.action == 'restart' or ui._restartConfirm.action == nil)
            local replayHovered = ((st and st.replayHovered) or isRestartAction) and true or false
            local replayExtraDrop = (st and st.buttonRopeDrop and idx2 and st.buttonRopeDrop[idx2]) or 0
            if (imgReplayDark or imgReplayBright) and rb and rb.enabled and idx2 then
              local p2 = cfg.positions[idx2]
              local sRB = rb.scale or 1.0
              local dx2 = math.floor((rb.offsetX or 0) + 0.5)
              local dy2 = math.floor((rb.offsetY or 0) + 0.5)
              local baseX2 = math.floor((p2.x or 0) + offX + dx2 + 0.5)
              local baseY2 = math.floor((p2.y or 0) + offY + oy + dy2 + ropeOscY(idx2) + replayExtraDrop + 0.5)
              local iw2 = (imgReplayDark and imgReplayDark:getWidth()) or
                  (imgReplayBright and imgReplayBright:getWidth()) or 0
              local drawX2 = baseX2
              if rb.alignCenterX then
                drawX2 = math.floor(baseX2 - (iw2 * sRB) * 0.5 + 0.5)
              end
              love.graphics.setColor(1, 1, 1, 1)
              if replayHovered and imgReplayBright then
                love.graphics.draw(imgReplayBright, drawX2, baseY2, 0, sRB, sRB)
              elseif imgReplayDark then
                love.graphics.draw(imgReplayDark, drawX2, baseY2, 0, sRB, sRB)
              end
            end
            local wb = ui and ui.pauseOverlay and ui.pauseOverlay.wikiButtonDark
            local wikiHovered = st and st.wikiHovered or false
            local wikiExtraDrop = (st and st.buttonRopeDrop and idx3 and st.buttonRopeDrop[idx3]) or 0
            if (imgWikiDark or imgWikiBright) and wb and wb.enabled and idx3 then
              local p3 = cfg.positions[idx3]
              local sWB = wb.scale or 1.0
              local dx3 = math.floor((wb.offsetX or 0) + 0.5)
              local dy3 = math.floor((wb.offsetY or 0) + 0.5)
              local baseX3 = math.floor((p3.x or 0) + offX + dx3 + 0.5)
              local baseY3 = math.floor((p3.y or 0) + offY + oy + dy3 + ropeOscY(idx3) + wikiExtraDrop + 0.5)
              local iw3 = (imgWikiDark and imgWikiDark:getWidth()) or (imgWikiBright and imgWikiBright:getWidth()) or 0
              local drawX3 = baseX3
              if wb.alignCenterX then
                drawX3 = math.floor(baseX3 - (iw3 * sWB) * 0.5 + 0.5)
              end
              love.graphics.setColor(1, 1, 1, 1)
              if wikiHovered and imgWikiBright then
                love.graphics.draw(imgWikiBright, drawX3, baseY3, 0, sWB, sWB)
              elseif imgWikiDark then
                love.graphics.draw(imgWikiDark, drawX3, baseY3, 0, sWB, sWB)
              end
            end
            local ob = ui and ui.pauseOverlay and ui.pauseOverlay.optionButtonDark
            local optionHovered = ((st and st.optionHovered) or (isSettings == true)) and true or false
            local optionExtraDrop = (st and st.buttonRopeDrop and idx4 and st.buttonRopeDrop[idx4]) or 0
            if (imgOptionDark or imgOptionBright) and ob and ob.enabled and idx4 then
              local p4 = cfg.positions[idx4]
              local sOB = ob.scale or 1.0
              local dx4 = math.floor((ob.offsetX or 0) + 0.5)
              local dy4 = math.floor((ob.offsetY or 0) + 0.5)
              local baseX4 = math.floor((p4.x or 0) + offX + dx4 + 0.5)
              local baseY4 = math.floor((p4.y or 0) + offY + oy + dy4 + ropeOscY(idx4) + optionExtraDrop + 0.5)
              local iw4 = (imgOptionDark and imgOptionDark:getWidth()) or
                  (imgOptionBright and imgOptionBright:getWidth()) or 0
              local drawX4 = baseX4
              if ob.alignCenterX then
                drawX4 = math.floor(baseX4 - (iw4 * sOB) * 0.5 + 0.5)
              end
              love.graphics.setColor(1, 1, 1, 1)
              if optionHovered and imgOptionBright then
                love.graphics.draw(imgOptionBright, drawX4, baseY4, 0, sOB, sOB)
              elseif imgOptionDark then
                love.graphics.draw(imgOptionDark, drawX4, baseY4, 0, sOB, sOB)
              end
            end
            local mb = ui and ui.pauseOverlay and ui.pauseOverlay.toMainMenuButtonDark
            local toMainHovered = st and st.toMainHovered or false
            local toMainExtraDrop = (st and st.buttonRopeDrop and idx5 and st.buttonRopeDrop[idx5]) or 0
            if (imgToMainDark or imgToMainBright) and mb and mb.enabled and idx5 then
              local p5 = cfg.positions[idx5]
              local sMB = mb.scale or 1.0
              local dx5 = math.floor((mb.offsetX or 0) + 0.5)
              local dy5 = math.floor((mb.offsetY or 0) + 0.5)
              local baseX5 = math.floor((p5.x or 0) + offX + dx5 + 0.5)
              local baseY5 = math.floor((p5.y or 0) + offY + oy + dy5 + ropeOscY(idx5) + toMainExtraDrop + 0.5)
              local iw5 = (imgToMainDark and imgToMainDark:getWidth()) or
                  (imgToMainBright and imgToMainBright:getWidth()) or 0
              local drawX5 = baseX5
              if mb.alignCenterX then
                drawX5 = math.floor(baseX5 - (iw5 * sMB) * 0.5 + 0.5)
              end
              love.graphics.setColor(1, 1, 1, 1)
              if toMainHovered and imgToMainBright then
                love.graphics.draw(imgToMainBright, drawX5, baseY5, 0, sMB, sMB)
              elseif imgToMainDark then
                love.graphics.draw(imgToMainDark, drawX5, baseY5, 0, sMB, sMB)
              end
            end
          end
          -- Second pass: draw ropes on top, applying hover drop for the play-synced rope only
          for i, p in ipairs(cfg.positions) do
            local x = math.floor((p.x or 0) + offX + 0.5)
            local extraDrop = (st and st.buttonRopeDrop and st.buttonRopeDrop[i]) or 0
            local y = math.floor((p.y or 0) + offY + oy + ropeOscY(i) + extraDrop + 0.5)
            love.graphics.draw(imgBtnRope, x, y, 0, s, s)
          end
        end
      end
      -- Draw topbar overlay synced with window (optional)
      if imgTop then
        local toff = (ui and ui.pauseOverlay and ui.pauseOverlay.topbarYOffsetPx) or 0
        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.draw(imgTop, 0, oy + toff)
      end
      -- Buttons removed per request; keep only window and rope
      -- Rope on very top of overlay
      if imgRope then
        local roff = (ui and ui.pauseOverlay and ui.pauseOverlay.ropeYOffsetPx) or 0
        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.draw(imgRope, 0, oy + roff)
      end

      love.graphics.pop()
    end
  end
  drawPauseOptionOverlay(false)

  -- Draw Game Over Screen (high-res overlay). Keep result UI in the same
  -- transformed virtual coordinate space used by other overlays; individual
  -- in-game panels such as DPS/imprint keep their own virtual layout.
  if battlefield and battlefield.gameOver then
    love.graphics.push()
    love.graphics.translate(screenOffsetX, screenOffsetY)
    love.graphics.scale(screenScaleX or screenScale, screenScaleY or screenScale)

    love.graphics.push('all')
    render.drawGameOverScreen(ui, nil, battlefield, loadedAssets)
    love.graphics.pop()

    -- Match the in-game DPS panel path exactly: the panel body/slot list is
    -- drawn on a virtual canvas, while the title text remains a high-res overlay.
    if _G.Render2 and _G.Render2.drawDpsButton and lastLayout and lastLayout.right and ui and ui.virtual then
      local vW = ui.virtual.W or 640
      local vH = ui.virtual.H or 360
      if (not ui._gameOverDpsCanvas)
          or ui._gameOverDpsCanvas:getWidth() ~= vW
          or ui._gameOverDpsCanvas:getHeight() ~= vH then
        ui._gameOverDpsCanvas = love.graphics.newCanvas(vW, vH)
        ui._gameOverDpsCanvas:setFilter('nearest', 'nearest')
      end

      love.graphics.push('all')
      love.graphics.setCanvas(ui._gameOverDpsCanvas)
      love.graphics.origin()
      love.graphics.clear(0, 0, 0, 0)
      _G.Render2.drawDpsButton(ui, lastLayout.right, loadedAssets, false, false, battlefield)
      love.graphics.pop()

      love.graphics.setColor(1, 1, 1, 1)
      love.graphics.draw(ui._gameOverDpsCanvas, 0, 0)
      if _G.Render2.drawDpsTitleOverlay then
        _G.Render2.drawDpsTitleOverlay(ui)
      end
    end

    if tooltip then
      tooltip:draw(battlefield)
    end

    love.graphics.pop()
  end

  -- Upgrade Transition (In) from in-game (e.g., game over -> upgrade)
  if upgradeTransition.active and upgradeTransition.state == 'in' then
    love.graphics.push()
    love.graphics.translate(screenOffsetX, screenOffsetY)
    love.graphics.scale(screenScaleX or screenScale, screenScaleY or screenScale)

    local maxR = upgradeTransition.maxR
    if not maxR or maxR <= 0 then
      local w = (ui and ui.virtual and ui.virtual.W or 1280)
      local h = (ui and ui.virtual and ui.virtual.H or 720)
      local dx = math.max(upgradeTransition.cx or w / 2, w - (upgradeTransition.cx or w / 2))
      local dy = math.max(upgradeTransition.cy or h / 2, h - (upgradeTransition.cy or h / 2))
      maxR = math.sqrt(dx * dx + dy * dy)
    end

    love.graphics.stencil(function()
      local r = (upgradeTransition.dur and upgradeTransition.dur > 0)
          and ((upgradeTransition.t / upgradeTransition.dur) * maxR)
          or maxR
      love.graphics.circle('fill', upgradeTransition.cx, upgradeTransition.cy, r)
    end, 'replace', 1)

    love.graphics.setStencilTest('greater', 0)
    upgradeScene.draw(ui, mainMenu.getOriginiteAmount and mainMenu.getOriginiteAmount() or 0, true)
    love.graphics.setStencilTest()

    love.graphics.pop()
  end

  local function drawRestartConfirmModal()
    local stc = ui and ui._restartConfirm
    local img = loadedAssets and loadedAssets.ui and loadedAssets.ui.messageWindow
    if stc and stc.active and img then
      love.graphics.push()
      love.graphics.translate(screenOffsetX, screenOffsetY)
      love.graphics.scale(screenScaleX or screenScale, screenScaleY or screenScale)
      local iw, ih = img:getWidth(), img:getHeight()
      local rc = (ui and ui.restartConfirm) or {}
      local cx = rc.centerX or math.floor(ui.virtual.W * (rc.centerFracX or 0.5) + 0.5)
      local cy = rc.centerY or math.floor(ui.virtual.H * (rc.centerFracY or 0.5) + 0.5)
      local boardOffX = rc.boardOffsetX or 0
      local boardOffY = rc.boardOffsetY or 0
      local x = math.floor(cx - iw * 0.5 + boardOffX + 0.5)
      local y = math.floor((stc.y or (ui.virtual.H)) + 0.5)
      mainMenu.drawMessageWindow(img, x, y, ui, 1)
      -- Prompt text
      local font = (rc.font) or (ui and ui.coreMessage and ui.coreMessage.font) or ui.font or love.graphics.getFont()
      love.graphics.setFont(font)
      local prompt = stc.prompt or lang.getText('pause_restart_confirm', _G.currentGameLang or 'ko')
      local tw = font:getWidth(prompt)
      local th = font:getHeight()
      local pc = rc.prompt or {}
      local tx = math.floor((ui.virtual.W - tw) * 0.5 + (pc.offsetX or 0) + 0.5)
      local ty = y + math.max(pc.topPadMinPx or 16, math.floor(ih * (pc.yFrac or 0.24))) + (pc.offsetY or 0)
      local pcol = pc.color or { 0.898, 0.886, 0.941, 1.0 }
      love.graphics.setColor(pcol)
      love.graphics.print(prompt, tx, ty)
      -- Yes/No labels near bottom corners
      local labelYes = lang.getText('pause_yes', _G.currentGameLang or 'ko')
      local labelNo  = lang.getText('pause_no', _G.currentGameLang or 'ko')
      local yesW     = font:getWidth(labelYes)
      local noW      = font:getWidth(labelNo)
      local lh       = th
      local padX     = (rc.hitPad and rc.hitPad.x) or 12
      local padY     = (rc.hitPad and rc.hitPad.y) or 6
      local yesC     = rc.yes or {}
      local noC      = rc.no or {}
      local baseY    = y + ih - lh - math.max(rc.bottomPadMinPx or 10, math.floor(ih * (yesC.yFracFromBottom or 0.10)))
      local leftPad  = math.max(rc.sidePadMinPx or 10, math.floor(iw * (yesC.xFrac or 0.06)))
      local rightPad = math.max(rc.sidePadMinPx or 10, math.floor(iw * (noC.xFrac or 0.06)))
      local yesX     = x + leftPad + (yesC.offsetX or 0)
      local noX      = x + iw - rightPad - noW + (noC.offsetX or 0)
      local yesY     = baseY + (yesC.offsetY or 0)
      local noY      = baseY + (noC.offsetY or 0)
      local ycol     = yesC.color or { 0.949, 0.902, 0.788, 1.0 }
      local ncol     = noC.color or { 0.949, 0.902, 0.788, 1.0 }
      love.graphics.setColor(ycol)
      love.graphics.print(labelYes, yesX, yesY)
      love.graphics.setColor(ncol)
      love.graphics.print(labelNo, noX, noY)
      -- Cache click rects
      stc.rectYes = { x = yesX - padX, y = yesY - padY, w = yesW + padX * 2, h = lh + padY * 2 }
      stc.rectNo  = { x = noX - padX, y = noY - padY, w = noW + padX * 2, h = lh + padY * 2 }
      -- Animated hover underline (left-to-right grow using progress vars)
      do
        local hu = rc.hoverUnderline
        if hu and hu.enabled ~= false and (not stc.leaving) then
          local unitScale = (ui and ui.battle and ui.battle.unitScale) or 1
          local thickness = math.max(1, math.floor((hu.thicknessSourcePx or 1) * unitScale + 0.5))
          local gap = hu.gapPx or 2
          local padExtra = hu.padX or 0
          love.graphics.setColor((hu.color) or { 242 / 255, 166 / 255, 94 / 255, 1 })
          if stc.ulYesProg and stc.ulYesProg > 0 then
            local ux = yesX - padX - padExtra
            local fullW = yesW + padX * 2 + padExtra * 2
            local uw = math.max(1, math.floor(fullW * stc.ulYesProg + 0.5))
            local uy = yesY + lh + gap
            love.graphics.rectangle('fill', math.floor(ux + 0.5), math.floor(uy + 0.5), uw, thickness)
          end
          if stc.ulNoProg and stc.ulNoProg > 0 then
            local ux = noX - padX - padExtra
            local fullW = noW + padX * 2 + padExtra * 2
            local uw = math.max(1, math.floor(fullW * stc.ulNoProg + 0.5))
            local uy = noY + lh + gap
            love.graphics.rectangle('fill', math.floor(ux + 0.5), math.floor(uy + 0.5), uw, thickness)
          end
        end
      end
      love.graphics.pop()
    end
  end

  -- Stone activation grey-out overlay: use stencil to grey everything EXCEPT slot machine sprites
  do
    local sa = ui and ui._stoneActivated
    if sa and sa.active and lastLayout then
      local alpha = 0
      if sa.phase == 'fadein' then
        alpha = math.min(1, (sa.t or 0) / math.max(0.001, sa.fadeInDur or 0.5))
      elseif sa.phase == 'fadeout' then
        alpha = math.max(0, 1 - (sa.t or 0) / math.max(0.001, sa.fadeOutDur or 0.4))
      else
        alpha = 1 -- 'active' or 'spinning'
      end
      local maxDark = 0.65
      alpha = alpha * maxDark

      -- When paused, let the stone grey-out fade away after the pause window is fully open.
      do
        local pauseActive2 = ui and ui.pauseOverlayState and ui.pauseOverlayState.active
        if pauseActive2 and sa._pauseReleaseDur and sa._pauseReleaseDur > 0 then
          local mix = math.max(0, math.min(1, (sa._pauseReleaseT or 0) / sa._pauseReleaseDur))
          alpha = alpha * (1 - mix)
        end
      end
      if alpha > 0.001 then
        love.graphics.push()
        love.graphics.translate(screenOffsetX, screenOffsetY)
        love.graphics.scale(screenScaleX or screenScale, screenScaleY or screenScale)
        local vW = (ui and ui.virtual and ui.virtual.W) or 640
        local vH = (ui and ui.virtual and ui.virtual.H) or 360
        local pauseActive = ui and ui.pauseOverlayState and ui.pauseOverlayState.active
        -- Precompute shared offsets for slot sprite positioning
        local _sNY = math.floor(((ui and ui.slot and ui.slot.stickyOffsetY) or 0) + 0.5)
        local _pY = math.floor(((spinPressShake and spinPressShake.y) or 0) + 0.5)
        local _jkY = getJackpotShakeY()
        local _jx = (slotBgJitter and slotBgJitter.x) or 0
        local _jy = (slotBgJitter and slotBgJitter.y) or 0
        local _shx = spinShake.x or 0
        local _shy = spinShake.y or 0
        local _bgY = (slotBgAnim and slotBgAnim.y or 0)
        local _rnY = math.floor(((ui and ui.slot and ui.slot.ropeOffsetY) or 0) + 0.5)
        -- Helper: draw full-screen image at offset
        local function _fs(img, ox, oy)
          if not img then return end
          local iw, ih = img:getWidth(), img:getHeight()
          if iw > 0 and ih > 0 then
            if iw == vW and ih == vH then
              love.graphics.draw(img, ox or 0, oy or 0)
            else
              love.graphics.draw(img, ox or 0, oy or 0, 0, vW / iw, vH / ih)
            end
          end
        end
        -- ── STENCIL PASS ──────────────────────────────────────────────────
        -- Mark every opaque pixel of the slot machine sprites + spinstick
        -- in the stencil buffer. The alpha-discard shader ensures only
        -- pixels with alpha >= 0.01 write to the stencil.
        local alphaDiscardShader = DrawFX.getAlphaDiscardShader()
        love.graphics.stencil(function()
          love.graphics.setShader(alphaDiscardShader)
          love.graphics.setColor(1, 1, 1, 1)
          -- slotbackground.png (with squash scaling)
          do
            local msx = slotBgSquash and slotBgSquash.sx or 1
            local msy = slotBgSquash and slotBgSquash.sy or 1
            local bx = math.floor(_shx + 0.0) + _jx
            local by = math.floor((_bgY + _shy + _pY + _sNY + _jkY) + 0.5) + _jy
            local ax, ay = vW * 0.5, vH * 0.5
            local sp = lastLayout.slotPanel
            if sp then
              local c2 = (ui and ui.slot and ui.slot.lineHitSquash) or {}
              ax = sp.x + sp.w * 0.5 + (c2.anchorOffsetX or 0)
              ay = sp.y + sp.h * 0.5 + (c2.anchorOffsetY or 0)
            end
            if backgroundSlotImage then
              local iw, ih = backgroundSlotImage:getWidth(), backgroundSlotImage:getHeight()
              if iw > 0 and ih > 0 then
                local sx2, sy2 = vW / iw, vH / ih
                love.graphics.draw(backgroundSlotImage, bx + (1 - msx) * ax, by + (1 - msy) * ay, 0, sx2 * msx, sy2 * msy)
              end
            end
          end
          -- slot rope
          _fs(backgroundSlotRopeImage,
            math.floor(_shx + 0.0) + _jx,
            math.floor((_bgY + _shy + _sNY + _jkY + _rnY) + 0.5) + _jy)
          -- monster body
          _fs(backgroundMonsterBodyImage,
            math.floor(_shx + _jx + 0.0),
            math.floor((_bgY + _shy + _sNY + _jkY + _jy) + 0.5))
          -- monster head (with idle bob / laugh)
          do
            local img = backgroundMonsterHeadImage
            if monsterHeadAnim and monsterHeadAnim.mode == 'laugh' and backgroundMonsterHeadLaughImage then
              img = backgroundMonsterHeadLaughImage
            end
            if img then
              local yOff = 0
              local c3 = (ui and ui.monster and ui.monster.headIdle) or { ampPx = 1, freq = 0.5 }
              local amp = math.max(0, c3.ampPx or 1)
              local f = c3.freq or 0.5
              if amp > 0 and f > 0 then
                if monsterHeadAnim and monsterHeadAnim.mode == 'laugh' then
                  yOff = math.floor(math.sin(2 * math.pi * (monsterHeadAnim.freq or 12) * (monsterHeadAnim.t or 0)) *
                    (monsterHeadAnim.ampPx or 2) + 0.5)
                else
                  yOff = math.floor(math.sin(2 * math.pi * f * (monsterHeadIdleT or 0)) * amp + 0.5)
                end
              end
              local hx = math.floor(_shx + _jx + 0.0)
              local hy = math.floor((_bgY + _shy + _sNY + _jkY + yOff + _jy) + 0.5)
              _fs(backgroundMonsterHeadShadowImage, hx, hy)
              _fs(img, hx, hy)
            end
          end
          -- slot left background
          _fs(backgroundSlotLeftImage,
            math.floor(_shx + _jx + 0.0),
            math.floor((_bgY + _shy + _sNY + _jkY + _jy) + 0.5))
          -- slot shadow (with squash)
          do
            local msx = slotBgSquash and slotBgSquash.sx or 1
            local msy = slotBgSquash and slotBgSquash.sy or 1
            local ox = math.floor(_shx + 0.0) + _jx
            local oy = math.floor((_bgY + _shy + _sNY + _jkY) + 0.5) + _jy
            local ax, ay = vW * 0.5, vH * 0.5
            local sp = lastLayout.slotPanel
            if sp then
              local c2 = (ui and ui.slot and ui.slot.lineHitSquash) or {}
              ax = sp.x + sp.w * 0.5 + (c2.anchorOffsetX or 0)
              ay = sp.y + sp.h * 0.5 + (c2.anchorOffsetY or 0)
            end
            if backgroundSlotShadowImage then
              local iw, ih = backgroundSlotShadowImage:getWidth(), backgroundSlotShadowImage:getHeight()
              if iw > 0 and ih > 0 then
                local sx2, sy2 = vW / iw, vH / ih
                love.graphics.draw(backgroundSlotShadowImage, ox + (1 - msx) * ax, oy + (1 - msy) * ay, 0, sx2 * msx,
                  sy2 * msy)
              end
            end
          end
          -- spinstick
          do
            local stick = loadedAssets and loadedAssets.ui and loadedAssets.ui.spinstick
            local sp = lastLayout.slotPanel
            if stick and stick.image and stick.quads and stick.quads[1] and sp then
              local c4 = (ui and ui.spinstick) or {}
              local bx = sp.x + sp.w + (c4.offsetX or 4)
              local by = sp.y + (c4.offsetY or 0)
              local stX = math.floor(bx + _shx + _jx + 0.5)
              local stY = math.floor(by + _bgY + _shy + _sNY + _jkY + _jy + 0.5)
              local tf = stick.frames or #stick.quads
              local cf = 1
              if spinStickAnim and spinStickAnim.playing and tf > 1 then
                cf = math.max(1, math.min(tf, spinStickAnim.frame or 1))
              end
              love.graphics.draw(stick.image, stick.quads[cf] or stick.quads[1], stX, stY)
            end
          end
          -- nudge buttons
          if lastLayout and lastLayout.nudgeBtns then
            local stick = loadedAssets and loadedAssets.ui and loadedAssets.ui.nudgeButton
            local quads = loadedAssets and loadedAssets.ui and loadedAssets.ui.nudgeButtonQuads
            if stick and quads then
              local iscale = math.max(1, math.floor(((ui and ui.scale) or 1) + 0.5))
              local nx = math.floor(_shx + _jx + 0.5)
              local ny = math.floor((_bgY + _shy + _sNY + _jkY + _pY) + _jy + 0.5)
              for _, btn in ipairs(lastLayout.nudgeBtns) do
                local dx = math.floor((btn.x + nx) + 0.5)
                local dy = math.floor((btn.y + ny) + 0.5)
                love.graphics.draw(stick, quads[1], dx, dy, 0, iscale, iscale)
              end
            end
          end
          love.graphics.setShader()
        end, 'replace', 1)
        -- ── DRAW GREY OVERLAY only where stencil == 0 (non-slot areas) ──
        love.graphics.setStencilTest('equal', 0)
        love.graphics.setColor(0, 0, 0, alpha)
        love.graphics.rectangle('fill', 0, 0, vW, vH)
        -- ── AAA Rainbow prism effect: after grey-out, still masked to non-slot areas ──
        -- Stencil test is still 'equal, 0' here, so the effect is clipped by the slot
        -- machine sprites (they are stencil=1).  This keeps the effect behind the slot
        -- machine while being completely unaffected by the grey-out overlay.
        do
          local bsh = DrawFX.getStoneSlotBackEffectShader()
          if bsh then
            local _ax, _ay = vW * 0.5, vH * 0.5
            local sp = lastLayout and lastLayout.slotPanel
            if sp then
              local c2 = (ui and ui.slot and ui.slot.lineHitSquash) or {}
              _ax = sp.x + sp.w * 0.5 + (c2.anchorOffsetX or 0)
              _ay = sp.y + sp.h * 0.5 + (c2.anchorOffsetY or 0)
            end
            local intensity = 1
            if sa.phase == 'fadein' then
              intensity = math.min(1, (sa.t or 0) / math.max(0.001, sa.fadeInDur or 0.5))
            elseif sa.phase == 'fadeout' then
              intensity = math.max(0, 1 - (sa.t or 0) / math.max(0.001, sa.fadeOutDur or 0.4))
            end
            local oldMode, oldAlphaMode = love.graphics.getBlendMode()
            love.graphics.setShader(bsh)
            love.graphics.setBlendMode('add', 'alphamultiply')
            bsh:send('u_time', love.timer.getTime())
            -- Grey-out block draws to masterCanvas (window resolution), so sc in the shader
            -- is in actual window pixels.  Convert virtual center/resolution accordingly.
            local _sc_cx = screenOffsetX + _ax * screenScale
            local _sc_cy = screenOffsetY + _ay * screenScale
            local _sc_w  = screenOffsetX * 2 + vW * screenScale
            local _sc_h  = screenOffsetY * 2 + vH * screenScale
            bsh:send('u_center', { _sc_cx, _sc_cy })
            bsh:send('u_resolution', { _sc_w, _sc_h })
            bsh:send('u_intensity', intensity)
            -- 0=OriginStone, 1=MileStone, 2=BlessingStone
            local _stoneTypeVal = 1.0
            local _sKey = sa and sa.stoneKey
            if _sKey == 'OriginStone' then
              _stoneTypeVal = 0.0
            elseif _sKey == 'MileStone' then
              _stoneTypeVal = 1.0
            elseif _sKey == 'BlessingStone' then
              _stoneTypeVal = 2.0
            end
            bsh:send('u_stone_type', _stoneTypeVal)
            if ui and not ui._unitSpawnBannerWhitePixel then
              local id = love.image.newImageData(1, 1)
              id:setPixel(0, 0, 1, 1, 1, 1)
              ui._unitSpawnBannerWhitePixel = love.graphics.newImage(id)
            end
            local wp = ui and ui._unitSpawnBannerWhitePixel
            if wp then
              love.graphics.setColor(1, 1, 1, 1)
              local effectSize = math.max(vW, vH) * 1.5
              love.graphics.draw(wp, _ax, _ay, 0, effectSize, effectSize, 0.5, 0.5)
            end
            love.graphics.setBlendMode(oldMode, oldAlphaMode)
            love.graphics.setShader()
          end
        end
        love.graphics.setStencilTest()
        love.graphics.setShader()
        if not pauseActive and not (battlefield and battlefield.gameOver) then
          -- ── Re-draw spinstick hover outline on top ──
          do
            local stick = loadedAssets and loadedAssets.ui and loadedAssets.ui.spinstick
            local sp = lastLayout.slotPanel
            if stick and stick.image and stick.quads and stick.quads[1] and sp then
              local tutorialPulse = Tutorial and Tutorial.getSpinStickOutlinePulse and Tutorial.getSpinStickOutlinePulse()
              if tutorialPulse or (tooltip and tooltip.mouseX and tooltip.mouseY and hitTestSpinStick(tooltip.mouseX, tooltip.mouseY)) then
                local c4 = (ui and ui.spinstick) or {}
                local bx = sp.x + sp.w + (c4.offsetX or 4)
                local by = sp.y + (c4.offsetY or 0)
                local stX = math.floor(bx + _shx + _jx + 0.5)
                local stY = math.floor(by + _bgY + _shy + _sNY + _jkY + _jy + 0.5)
                local tf = stick.frames or #stick.quads
                local cf = 1
                if spinStickAnim and spinStickAnim.playing and tf > 1 then
                  cf = math.max(1, math.min(tf, spinStickAnim.frame or 1))
                end
                local sh = DrawFX.getBtnHoverOutlineShader()
                love.graphics.setShader(sh)
                sh:send('texelStep', { 1.0 / stick.iw, 1.0 / stick.ih })
                sh:send('outlineColor', { 1, 1, 1, tutorialPulse and tutorialPulse.alpha or 1.0 })
                sh:send('threshold', 0.01)
                sh:send('radiusPx', tutorialPulse and tutorialPulse.radius or 2.0)
                love.graphics.setColor(1, 1, 1, 1)
                love.graphics.draw(stick.image, stick.quads[cf] or stick.quads[1], stX, stY)
                love.graphics.setShader()
              end
            end
          end
          -- Re-draw spin count display (remaining spins) on top of grey overlay
          do
            local sp = lastLayout.slotPanel
            if sp then
              local cfgSC = ui.spinCountDisplay or { offsetX = 0, offsetY = 0, align = 'left', targetH = 8 }
              local scOffX = math.floor((_shx + _jx) + 0.0)
              local scOffY = math.floor((_bgY + _shy + _sNY + _jkY + _jy) + 0.5)
              local scBaseX = math.floor(sp.x + (cfgSC.offsetX or 0))
              local scBaseY = math.floor(sp.y + (cfgSC.offsetY or 0))
              local scX = scBaseX + scOffX
              local scY = scBaseY + scOffY
              local rem = math.max(0, tonumber(spinsLeft or 0) or 0)
              local scStr = tostring(rem)
              if rem == 0 then scStr = '-' end
              local fontSet = loadedAssets and loadedAssets.ui and loadedAssets.ui.spinDigitsPink
              if fontSet then
                local fw, fh = fontSet.frameW, fontSet.frameH
                local targetH = cfgSC.targetH or 8
                local scScale = (fh > 0) and (targetH / fh) or 1
                local totalW = 0
                for i = 1, #scStr do totalW = totalW + fw * scScale end
                if (cfgSC.align or 'left') == 'right' then scX = scX - totalW end
                love.graphics.setColor(1, 1, 1, 1)
                for i = 1, #scStr do
                  local ch = scStr:sub(i, i)
                  local idx
                  if ch == '-' then idx = 10 elseif ch == '0' then idx = 10 else idx = tonumber(ch) end
                  local q = fontSet.quads[idx]
                  if q then
                    love.graphics.draw(fontSet.image, q, math.floor(scX + 0.5), math.floor(scY + 0.5), 0, scScale,
                      scScale)
                    scX = scX + fw * scScale
                  end
                end
              end
            end
          end
          -- Re-draw spin price display on top of grey overlay
          do
            local sp = lastLayout.slotPanel
            if sp then
              local cfgSP = ui.spinPriceDisplay or { offsetX = 0, offsetY = 8, align = 'center', targetH = 8 }
              local showFree = ((freeSpinCredits or 0) > 0) or (getSpinPrice() <= 0)
              local spJx = _jx
              local spJy = _jy
              local spOffX = math.floor((_shx + spJx) + 0.0)
              local spOffY = math.floor((_bgY + _shy + _pY + _sNY + _jkY + spJy) + 0.5)
              local spBaseX = math.floor(sp.x + sp.w * 0.5 + (cfgSP.offsetX or 0) + 0.5)
              local spBaseY = math.floor(sp.y + sp.h + (cfgSP.offsetY or 0) + 0.5)
              local spX = spBaseX + spOffX
              local spY = spBaseY + spOffY
              local coinFontSet = loadedAssets and loadedAssets.ui and loadedAssets.ui.coinDigits
              if showFree and coinFontSet and coinFontSet.order and coinFontSet.order:find('F', 1, true) then
                local text = 'FREE'
                local fw, fh = coinFontSet.frameW, coinFontSet.frameH
                local targetH = cfgSP.targetH or 8
                local scl = (fh > 0) and (targetH / fh) or 1
                local totalW = fw * scl * #text
                local align = cfgSP.align or 'center'
                if align == 'center' then
                  spX = spX - math.floor(totalW / 2 + 0.5)
                elseif align == 'right' then
                  spX = spX - totalW
                end
                love.graphics.setColor(1, 1, 1, 1)
                for i = 1, #text do
                  local ch = text:sub(i, i)
                  local pos = coinFontSet.order:find(ch, 1, true)
                  if pos then
                    local q = coinFontSet.quads[pos]
                    if q then
                      love.graphics.draw(coinFontSet.image, q, math.floor(spX + 0.5), math.floor(spY + 0.5), 0, scl, scl)
                      spX = spX + fw * scl
                    end
                  end
                end
              elseif coinFontSet then
                local price = getSpinPrice()
                local s = tostring(price)
                local fw, fh = coinFontSet.frameW, coinFontSet.frameH
                local targetH = cfgSP.targetH or 8
                local scl = (fh > 0) and (targetH / fh) or 1
                local totalW = 0
                for i = 1, #s do
                  local ch = s:sub(i, i)
                  local pos = coinFontSet.order and coinFontSet.order:find(ch, 1, true)
                  if pos then totalW = totalW + fw * scl end
                end
                local align = cfgSP.align or 'center'
                if align == 'center' then
                  spX = spX - math.floor(totalW / 2 + 0.5)
                elseif align == 'right' then
                  spX = spX - totalW
                end
                love.graphics.setColor(1, 1, 1, 1)
                for i = 1, #s do
                  local ch = s:sub(i, i)
                  local pos = coinFontSet.order and coinFontSet.order:find(ch, 1, true)
                  if pos then
                    local q = coinFontSet.quads[pos]
                    if q then
                      love.graphics.draw(coinFontSet.image, q, math.floor(spX + 0.5), math.floor(spY + 0.5), 0, scl, scl)
                      spX = spX + fw * scl
                    end
                  end
                end
              end
            end
          end
          -- Book icon
          do
            local info = getBookIconDrawParams()
            if info then
              love.graphics.setColor(1, 1, 1, 1)
              local _stoneModeHere = ui and ui._stoneActivated and ui._stoneActivated.active
              if not _stoneModeHere then
                love.graphics.draw(info.shadow, info.dx, info.dy, 0, info.scale, info.scale)
              end
              love.graphics.draw(info.book, info.dx, info.dy, 0, info.scale, info.scale)
            end
          end
        end
        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.pop()
      end
    end
  end

  -- If pause overlay (or its settings sub-view) is visible while stone grey-out is
  -- active, re-draw it on top so buttons stay full-colour.
  -- Checks both .active AND .settingsMode so the settings panel is also protected.
  do
    local _st = ui and ui._stoneActivated
    local _po = ui and ui.pauseOverlayState
    local _pauseVisible = _po and (_po.active or _po.settingsMode)
    if _st and _st.active and _pauseVisible and drawPauseOptionOverlay then
      drawPauseOptionOverlay(false)
    end
  end

  -- Draw confirmation modal on top of the pause overlay
  if drawRestartConfirmModal then
    drawRestartConfirmModal()
  end

  -- Tutorial overlays sit above gameplay and every regular overlay, but below the custom cursor.
  local tutorialPauseVisible = ui and ui.pauseOverlayState
      and (ui.pauseOverlayState.active or ui.pauseOverlayState.settingsMode)
  if (not tutorialPauseVisible) and Tutorial and Tutorial.draw
      and Tutorial.isOverlayVisible and Tutorial.isOverlayVisible() then
    love.graphics.push()
    love.graphics.translate(screenOffsetX, screenOffsetY)
    love.graphics.scale(screenScaleX or screenScale, screenScaleY or screenScale)
    love.graphics.setShader()
    if ui and getFiremanRect then ui._tutorialFiremanRect = getFiremanRect() end
    Tutorial.draw(ui, lastLayout)
    if tooltip and tooltip.drawClassSelectRandomOptionOverlay and battlefield and battlefield.classSelect then
      -- Class-card random option tooltips must remain readable above tutorial
      -- guide windows while the promotion tutorial is active.
      love.graphics.setStencilTest()
      love.graphics.setShader()
      tooltip:drawClassSelectRandomOptionOverlay(battlefield)
      love.graphics.setStencilTest()
      love.graphics.setShader()
    end
    local tutorialTooltipOnTop = (Tutorial.isUnitHoverStep and Tutorial.isUnitHoverStep())
        or (Tutorial.isPromotedUnitStep and Tutorial.isPromotedUnitStep())
        or (Tutorial.isImprintInspectStep and Tutorial.isImprintInspectStep())
        or (Tutorial.isFinalReadyStep and Tutorial.isFinalReadyStep())
        or (Tutorial.isFreeAbsorbStep and Tutorial.isFreeAbsorbStep())
    if tutorialTooltipOnTop and tooltip and battlefield then
      -- Keep the unit stat panel readable above the tutorial dim while the
      -- player is being taught to inspect a unit.
      love.graphics.setStencilTest()
      love.graphics.setShader()
      tooltip:draw(battlefield)
      love.graphics.setStencilTest()
      love.graphics.setShader()
    end
    local tutorialPulse = Tutorial and Tutorial.getSpinStickOutlinePulse and Tutorial.getSpinStickOutlinePulse()
    if Tutorial.canSpin and Tutorial.canSpin() and lastLayout and lastLayout.slotPanel
        and not (battlefield and battlefield.gameOver)
        and (tutorialPulse or (ui and ui._tutorialCursorX and ui._tutorialCursorY
          and hitTestSpinStick(ui._tutorialCursorX, ui._tutorialCursorY))) then
      local stick = loadedAssets and loadedAssets.ui and loadedAssets.ui.spinstick
      local sp = lastLayout.slotPanel
      if stick and stick.image and stick.quads and stick.quads[1] and sp then
        local cfg = (ui and ui.spinstick) or {}
        local baseX = sp.x + sp.w + (cfg.offsetX or 4)
        local baseY = sp.y + (cfg.offsetY or 0)
        local jx = (slotBgJitter and slotBgJitter.x) or 0
        local jy = (slotBgJitter and slotBgJitter.y) or 0
        local stickX = math.floor(baseX + (spinShake.x or 0) + jx + 0.5)
        local stickY = math.floor(baseY + (slotBgAnim and slotBgAnim.y or 0) + (spinShake.y or 0) +
          ((ui and ui.slot and ui.slot.stickyOffsetY) or 0) + getJackpotShakeY() + jy + 0.5)
        local totalFrames = stick.frames or #stick.quads
        local curFrame = 1
        if spinStickAnim and spinStickAnim.playing and totalFrames and totalFrames > 1 then
          curFrame = math.max(1, math.min(totalFrames, spinStickAnim.frame or 1))
        end
        local q = stick.quads[curFrame] or stick.quads[1]
        local sh = DrawFX.getBtnHoverOutlineShader()
        love.graphics.setShader(sh)
        sh:send('texelStep', { 1.0 / stick.iw, 1.0 / stick.ih })
        sh:send('outlineColor', { 1, 1, 1, tutorialPulse and tutorialPulse.alpha or 1.0 })
        sh:send('threshold', 0.01)
        sh:send('radiusPx', tutorialPulse and tutorialPulse.radius or 2.0)
        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.draw(stick.image, q, stickX, stickY)
        love.graphics.setShader()
      end
    end
    love.graphics.pop()
  end

  -- Draw custom cursor truly last so it appears above even the modal
  if cursorImage and tooltip and tooltip.mouseX and tooltip.mouseY then
    love.graphics.push()
    love.graphics.translate(screenOffsetX, screenOffsetY)
    love.graphics.scale(screenScaleX or screenScale, screenScaleY or screenScale)
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.setShader()
    local tutorialActive = (not tutorialPauseVisible) and Tutorial
      and Tutorial.isOverlayVisible and Tutorial.isOverlayVisible()
    local cursorX = tutorialActive and ui and ui._tutorialCursorX or tooltip.mouseX
    local cursorY = tutorialActive and ui and ui._tutorialCursorY or tooltip.mouseY
    local x = math.floor((cursorX or 0) - (cursorHotspotX or 0) + 0.5)
    local y = math.floor((cursorY or 0) - (cursorHotspotY or 0) + 0.5)
    love.graphics.draw(cursorImage, x, y)
    love.graphics.pop()
  end

  if baseDamageDanger and (baseDamageDanger.alpha or 0) > 0 then
    local a = baseDamageDanger.alpha or 0
    local w = masterCanvas and masterCanvas:getWidth() or love.graphics.getWidth()
    local h = masterCanvas and masterCanvas:getHeight() or love.graphics.getHeight()
    love.graphics.setShader()
    love.graphics.setColor(0.82, 0.04, 0.03, a)
    love.graphics.rectangle('fill', 0, 0, w, h)
    love.graphics.setColor(1, 1, 1, 1)
  end

  -- Finalize master canvas and draw to screen with post-processing
  drawLetterboxBars(GAME_CANVAS_BLIT_BLEED_PX)
  love.graphics.setCanvas()
  if postprocess then
    postprocess.draw(masterCanvas)
  else
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.draw(masterCanvas, 0, 0)
  end

  -- Smooth transition overlay (menu -> in-game)
  drawMenuPlayFadeOverlay()
  drawDisplayModeTransitionOverlay()
end

function saveCurrentProgressNow()
  local ok, save = pcall(require, 'src.save')
  if not ok or not save or not save.save then return false end
  local data = {
    originite = mainMenu and mainMenu.getOriginiteAmount and mainMenu.getOriginiteAmount() or 0,
    upgrades = upgradeScene and upgradeScene.getUpgradeState and upgradeScene.getUpgradeState() or {},
    unlockedStages = (mainMenu and mainMenu.stageSelect and mainMenu.stageSelect.unlockedStages) or nil,
    unlockedDifficulties = (mainMenu and mainMenu.stageSelect and mainMenu.stageSelect.unlockedDifficulties) or nil,
    newStages = (mainMenu and mainMenu.stageSelect and mainMenu.stageSelect.newStages) or nil,
    clearedDifficulties = (mainMenu and mainMenu.stageSelect and mainMenu.stageSelect.clearedDifficulties) or nil,
    originiteFirstReachedGates = OriginiteFirstReachedGates,
    settings = {
      displayMode = (ui and ui.menuSettings and ui.menuSettings.displayMode) or
          ((love.window and love.window.getFullscreen and love.window.getFullscreen()) and 'fullscreen' or 'windowed'),
      masterVolume = (ui and ui.menuSettings and ui.menuSettings.masterVolume) or 1.0,
      sfxVolume = (ui and ui.menuSettings and ui.menuSettings.sfxVolume) or 1.0,
      bgmVolume = (ui and ui.menuSettings and ui.menuSettings.bgmVolume) or 1.0,
      language = (ui and ui.menuSettings and ui.menuSettings.language) or _G.currentGameLang or 'ko',
      tutorialEnabled = not (ui and ui.menuSettings and ui.menuSettings.tutorialEnabled == false),
    },
  }
  return pcall(save.save, data)
end

local function disableTutorialAndSave()
  ui = ui or {}
  ui.menuSettings = ui.menuSettings or {}
  ui.menuSettings.tutorialEnabled = false
  saveCurrentProgressNow()
end

local function isTutorialSlotStepActive()
  return Tutorial and Tutorial.isSlotStep and Tutorial.isSlotStep()
end

local function isTutorialSpinAllowed()
  return Tutorial and Tutorial.canSpin and Tutorial.canSpin()
end

local function isPauseOverlayVisible()
  local st = ui and ui.pauseOverlayState
  return st and (st.active == true or st.settingsMode == true)
end

local function clearTutorialBlockedHover(vx, vy)
  if not ui then return end
  ui._tutorialCursorX, ui._tutorialCursorY = vx, vy
  ui._tutorialBlockNonSlot = true
  local readyStep = Tutorial and Tutorial.isBattleReadyStep and Tutorial.isBattleReadyStep()
  local unitInteraction = Tutorial and Tutorial.allowsUnitHover and Tutorial.allowsUnitHover()
  local absorbButtonStep = Tutorial and Tutorial.isAbsorbButtonStep and Tutorial.isAbsorbButtonStep()
  local classPromotionStep = Tutorial and Tutorial.isClassPromotionStep and Tutorial.isClassPromotionStep()
  local shopIntroStep = Tutorial and Tutorial.isShopIntroStep and Tutorial.isShopIntroStep()
  local shopBuyStep = Tutorial and Tutorial.isShopBuyStep and Tutorial.isShopBuyStep()
  local shopReturnStep = Tutorial and Tutorial.isShopReturnStep and Tutorial.isShopReturnStep()
  ui._tutorialAllowReadyIcon = readyStep == true
  ui._tutorialAllowUnitInteraction = unitInteraction == true
  ui._tutorialAllowFiremanHover = absorbButtonStep == true
  ui._nudgeHoverIdx = nil
  ui._monsterHeadHovered = false
  ui._itemHoverDef = nil
  ui._itemHoverKey = nil
  ui._coreScrollHoverHard = false
  if ui.slotBookIconState then
    ui.slotBookIconState.hovered = false
    ui.slotBookIconState.fade = 0
  end
  if ui.symbolOddsTooltipState then
    ui.symbolOddsTooltipState.hovered = false
    ui.symbolOddsTooltipState.fade = 0
    ui.symbolOddsTooltipState.cursor = nil
  end
  if ui._itemPanelHover then
    for _, hoverState in pairs(ui._itemPanelHover) do
      if type(hoverState) == 'table' then
        hoverState.u = 0
        hoverState.hoverY = 0
      end
    end
  end
  if tooltip then
    if unitInteraction or classPromotionStep then
      -- Preserve the normal hover state machine so its show delay can finish
      -- and the unit stat tooltip can actually become visible.
      tooltip.mouseX, tooltip.mouseY = vx, vy
    else
      local keepCursorForFocusHover = readyStep or absorbButtonStep
          or shopIntroStep or shopBuyStep or shopReturnStep
      tooltip.mouseX = keepCursorForFocusHover and vx or -9999
      tooltip.mouseY = keepCursorForFocusHover and vy or -9999
      tooltip.candidate = nil
      tooltip.target = nil
      tooltip.fade = 0
      tooltip.state = 'IDLE'
    end
  end
end

function love.keypressed(key)
  if DISABLE_BUILD_DEV_FUNCTION_KEYS then
    local fn = type(key) == 'string' and key:match('^f(%d+)$')
    fn = fn and tonumber(fn) or nil
    if fn and fn >= 1 and fn <= 12 then
      return
    end
  end

  if Tutorial and Tutorial.isActive and Tutorial.isActive() and key ~= 'escape' then
    local action = Tutorial.keypressed and Tutorial.keypressed(key) or 'blocked'
    if action == 'start' or action == 'skip' then playButtonClickSound() end
    if action == 'skip' then disableTutorialAndSave() end
    return
  end
  -- While waiting for the welcome panel, the entrance scene is visual-only.
  if Tutorial and Tutorial.isPending and Tutorial.isPending() and key ~= 'escape' then return end
  if isTutorialSlotStepActive() and key ~= 'escape' and (key ~= 's' or not isTutorialSpinAllowed()) then return end
  -- Menu: ESC closes the settings overlay first (modal), then stage select overlay.
  if phase == 'menu' and key == 'escape' then
    if isMenuSettingsOverlayBlocking() then
      closeMenuSettingsOverlay()
      return
    end
    if mainMenu and mainMenu.isStageSelectOpen and mainMenu.isStageSelectOpen() then
      if mainMenu.closeStageSelect then mainMenu.closeStageSelect() end
      return
    end
  end

  -- Dev hot-reload: refresh imprint panel config without restarting.
  -- Reason: config.lua is loaded via require() and is cached; edits won't apply until restart.
  if key == 'f9' then
    if ui then
      local ok, err = pcall(function()
        package.loaded['src.ui.config'] = nil
        local cfg = require('src.ui.config')
        if cfg and cfg.init then
          local fresh = cfg.init()
          if fresh and fresh.imprintPanel then
            ui.imprintPanel = fresh.imprintPanel
            print('[ui] Reloaded imprintPanel config (F9).')
          else
            print('[ui] Reload imprintPanel failed: fresh config missing imprintPanel.')
          end
        end
      end)
      if not ok then
        print('[ui] Reload imprintPanel failed: ' .. tostring(err))
      end
    end
    return
  end

  -- Global hotkeys (work in all phases, including upgrade)
  if key == 'f2' then
    do
      local cr = __slotGetCurrentCreditsBackgroundRect and __slotGetCurrentCreditsBackgroundRect(ui, loadedAssets)
      if cr and ui and ui.pauseOverlayState and ui.pauseOverlayState.active then
        __slotToggleCreditsTextEditor(ui)
        return
      end
    end

    -- Toggle Stage Select Debug Lock Panel when in menu stage select overlay
    if phase == 'menu' and mainMenu and mainMenu.isStageSelectOpen and mainMenu.isStageSelectOpen() then
      if mainMenu.toggleDebugUnlockPanel then
        mainMenu.toggleDebugUnlockPanel()
      end
      return
    end

    -- In upgrade scene, F2 is reserved for the upgrade-scene sandbox toggle.
    -- (Otherwise the global handler consumes it and the upgrade sandbox never activates.)
    if phase == 'upgrade' then
      if upgradeScene and upgradeScene.keypressed then
        upgradeScene.keypressed(key)
      end
      return
    end
    -- Toggle sandbox mode via keyboard (no on-screen button).
    -- Keep this available during battle so F2 can hide battle sandbox controls too.
    if battlefield then
      battlefield.sandboxMode = not (battlefield.sandboxMode == true)
      if not battlefield.sandboxMode then
        battlefield._sandboxQuickRects = nil
        battlefield._sandboxClassRects = nil
        battlefield._enemySpawnUI = nil
      end
    end
    return
  elseif key == 'f3' then
    -- Force Game Over (Result Screen)
    if battlefield then
      -- Force defeat condition so endBattle triggers rewards/gameover logic.
      -- Note: endBattle() calls onWaveEnd via pcall; if that errors, phase may not change.
      battlefield.baseHP = 0
      battlefield:endBattle()

      -- Guarantee the result screen can actually render (menu/upgrade draw paths early-return).
      if phase == 'menu' or phase == 'upgrade' then
        phase = 'spin'
      end

      -- Ensure we are not in battle mode to prevent conflicts.
      if battlefield.mode == 'battle' then
        battlefield.mode = 'spin'
      end

      -- Defensive: ensure gameOver timing starts from 0 for consistent UI.
      if battlefield.gameOver then
        battlefield.gameOverT = 0
      end

      -- Cancel menu play fade if it was mid-transition.
      if menuPlayTransition and menuPlayTransition.active then
        menuPlayTransition.active = false
        menuPlayTransition.state = 'idle'
        menuPlayTransition.t = 0
      end
    end
    return
  elseif key == 'f4' then
    -- Force Victory Result Screen for visual testing.
    if battlefield then
      local targetWave = getVictoryClearWaveForDifficulty and getVictoryClearWaveForDifficulty(battlefield.difficulty) or 10
      battlefield.gameOver = true
      battlefield.gameClear = true
      battlefield.clearWaveTarget = targetWave
      battlefield.gameOverT = 0
      battlefield.baseHP = math.max(1, tonumber(battlefield.baseHP or 1) or 1)
      battlefield.mode = 'spin'
      if battlefield.wave then
        battlefield.wave.id = targetWave
        battlefield.wave.active = false
      end

      if phase == 'menu' or phase == 'upgrade' then
        phase = 'spin'
      end
      if ui then
        ui._victorySprite = nil
        ui._defeatSprite = nil
        ui.gameOverButtons = nil
        ui.pendingGameOverAction = nil
      end
      if menuPlayTransition and menuPlayTransition.active then
        menuPlayTransition.active = false
        menuPlayTransition.state = 'idle'
        menuPlayTransition.t = 0
      end
    end
    return
  elseif key == 'f5' then
    -- Sandbox visual preview: Judgement Victory + Originite reward toast.
    if battlefield and battlefield.sandboxMode then
      showSandboxOriginiteVictoryPreview('judgement')
    end
    return
  elseif key == 'f6' then
    -- Sandbox visual preview: Boss Victory + Originite reward toast.
    if battlefield and battlefield.sandboxMode then
      showSandboxOriginiteVictoryPreview('boss')
    end
    return
  end

  if menuPlayTransition.active then return end

  if phase == 'upgrade' then
    if not upgradeTransition.active then
      local action = upgradeScene.keypressed(key)
      if action == 'back' then
        setUpgradeTransitionCenterToMenuUpgrade(ui)
        upgradeTransition.state = 'out'
        upgradeTransition.active = true
        upgradeTransition.t = 0
        -- Keep phase as 'upgrade' until transition finishes
      end
    end
    return
  end

  if key == 'd' then
    -- Toggle absorb mode via keyboard (disabled during battle)
    if battlefield and battlefield.mode ~= 'battle' then
      if ui and ui._stoneActivated and ui._stoneActivated.active then return end
      -- Respect 0.5s cooldown between toggles
      battlefield._absorbToggleCooldown = battlefield._absorbToggleCooldown or 0
      if (battlefield._absorbToggleCooldown or 0) > 0 then return end
      local newMode = not (battlefield.absorbMode == true)
      battlefield.absorbMode = newMode
      if newMode then
        firemanSetAnim('on')
      else
        firemanSetAnim('off')
        -- Clear any absorb prediction UI when turning off
        if ui and ui.tooltip then
          local tt = ui.tooltip
          tt._predActive = false; tt._predSrcSym = nil; tt._predTarget = nil; tt._predTargetSym = nil
        end
      end
      -- Start cooldown
      battlefield._absorbToggleCooldown = 0.5
    end
  elseif key == 's' then
    -- Treat 'S' as if the spinstick was clicked
    if (battlefield and battlefield.mode ~= 'battle')
        and not battlefield.gameOver
        and (not slotBgAnim or slotBgAnim.state == 'done')
        and not (Tutorial and Tutorial.isPending and Tutorial.isPending())
        and not (ui and ui.pauseOverlayState and ui.pauseOverlayState.active) then
      -- Play the same press animation and subtle shake as mouse click (always)
      if loadedAssets and loadedAssets.ui and loadedAssets.ui.spinstick then
        spinBtnPressed = true
        spinStickAnim.playing = true
        spinStickAnim.t = 0
        spinStickAnim.frame = 1
        -- Subtle press shake
        spinPressShake.active = true
        spinPressShake.t = 0
        spinPressShake.y = 0
      end
      -- Attempt to start spin using the same trigger as mouse
      if not battlefield.gameOver then
        local _ = tryStartSpin('mouse')
      end
    end
  elseif key == 'escape' then
    -- Disable ESC in main menu
    if phase == 'menu' then return end

    -- If restart confirmation modal is active, suppress ESC toggle entirely
    local stc = ui and ui._restartConfirm
    if stc and stc.active then return end
    -- Suppress ESC while core selection modal or inventory core detail is open
    local coreSel = ui and ui._coreSelect
    if coreSel and coreSel.active then return end

    -- Suppress ESC if Game Over screen is active
    if battlefield and battlefield.gameOver then return end

    -- Otherwise toggle pause option window overlay
    if ui and ui.pauseOverlayState then
      local newActive = not (ui.pauseOverlayState.active == true)
      ui.pauseOverlayState.active = newActive
      if newActive then
        ui._creditsScrollStartTime = nil
        ui._creditsTextEditor = ui._creditsTextEditor or {}
        ui._creditsTextEditor.drag = nil
        stopSlotMachineSounds()
        stopHolyRaySound()
        playWoodDropSoundDelayed(0.20)
        ui.pauseOverlayState.settingsMode = false
        ui.pauseOverlayState._settingsPending = false
        ui.pauseOverlayState._settingsT = 0
        -- Clear any unit hover/outline when entering pause/settings overlay
        if ui and ui.tooltip then
          local tt = ui.tooltip
          tt.locked = false
          tt.state = 'IDLE'
          tt.target = nil
          tt.candidate = nil
          tt.fade = 0
          tt.pinSide = nil
        end
      else
        ui._creditsScrollStartTime = nil
        if ui._creditsTextEditor then
          ui._creditsTextEditor.active = false
          ui._creditsTextEditor.drag = nil
        end
        playWoodUpSound()
        -- When closing, ensure settingsMode is cleared so it doesn't block input
        ui.pauseOverlayState.settingsMode = false
      end
    end
  end
end

-- Flag set when the window regains focus; canvases are rebuilt at the start
-- of the next love.draw() call (safer than rebuilding mid-focus callback).
local _canvasRefreshPending = false
local _cursorEnforceTimer = 0
-- Heartbeat: re-enforce blank cursor every N seconds even when no OS event fires.
-- macOS can silently restore the arrow cursor via notifications, accessibility
-- events, screen-saver wake, etc. — none of which trigger a LÖVE callback.
local _CURSOR_HEARTBEAT_INTERVAL = 4.0
local _cursorHeartbeat = _CURSOR_HEARTBEAT_INTERVAL

local function enforceBlankCursor()
  -- macOS/SDL2 bug: occasionally the OS cursor gets stuck as the default arrow
  -- after returning from Cmd+Tab or a Space transition. SDL caches the active
  -- cursor, so calling setCursor(_blankCursor) does nothing if SDL thinks it's
  -- already active. By creating a *brand new* transparent cursor object every
  -- time, we bypass SDL's pointer-equality cache and force it to issue a native
  -- macOS API call to apply it, without flickering an arrow.
  if cursorImage and love.mouse then
    pcall(function()
      if love.mouse.newCursor and love.image then
        local imgData = love.image.newImageData(16, 16)
        local freshBlank = love.mouse.newCursor(imgData, 0, 0)
        love.mouse.setCursor(freshBlank)
      end
    end)
    love.mouse.setVisible(false)
  end
end

function love.focus(f)
  if f then
    _canvasRefreshPending = true
    -- Trigger multiple cursor enforcements over the next 1.5s to outlast
    -- the macOS Cmd+Tab/Spaces transition animation which restores the arrow late.
    _cursorEnforceTimer = 1.5
    enforceBlankCursor()
  end
end

function love.mousefocus(f)
  if f then
    _cursorEnforceTimer = 1.5
    enforceBlankCursor()
  end
end

-- macOS: window resize events (e.g. fullscreen toggle via the green button,
-- dragging the window to another Space) can cause SDL2 to silently restore
-- the system cursor.  Re-enforce the blank hardware cursor on every resize.
function love.resize(w, h)
  updateScreenScale()
  _cursorEnforceTimer = 1.5
  enforceBlankCursor()
end

-- macOS hides/shows the window when entering/leaving Mission Control or when
-- the app is minimised.  Both transitions can restore the system cursor.
function love.visible(v)
  if v then
    _cursorEnforceTimer = 1.5
    enforceBlankCursor()
  end
end

function toVirtual(mx, my)
  -- Adjust for letterboxing offset and scale
  local x = (mx - screenOffsetX) / screenScale
  local y = (my - screenOffsetY) / screenScale
  return x, y
end

-- Fireman helper: compute draw rect in virtual space (for hit-test)
function getFiremanRect()
  if not (fireman and fireman.image and lastLayout and lastLayout.right) then return nil end
  local fw, fh = fireman.frameW or 20, fireman.frameH or 20
  local cfg = ui.fireman or {}
  local scale = math.max(1, math.floor(cfg.scaleStep or 2))
  local ar = lastLayout.right
  local baseX = ar.x + (cfg.offsetX or 16)
  local baseY = ar.y + ar.h + (cfg.offsetY or -16) - fh * scale
  -- Include synchronized horizontal shake so hit/hover follow visuals
  local shakeX = (ui and ui.firemanShake and ui.firemanShake.jx) or 0
  local x = math.floor(baseX + shakeX + 0.5)
  local y = math.floor(baseY + 0.5)
  return { x = x, y = y, w = fw * scale, h = fh * scale }
end

-- Fireman helper: compute current draw params (position, scale, anim frame, quad)
function getFiremanDrawParams()
  if not (fireman and fireman.image and lastLayout and lastLayout.right) then return nil end
  local fw, fh = fireman.frameW or 20, fireman.frameH or 20
  local cfg = ui.fireman or {}
  local scale = math.max(1, math.floor(cfg.scaleStep or 2))
  local ar = lastLayout.right
  local baseX = ar.x + (cfg.offsetX or 16)
  local baseY = ar.y + ar.h + (cfg.offsetY or -16) - fh * scale
  local shakeX = (ui and ui.firemanShake and ui.firemanShake.jx) or 0
  local x = math.floor(baseX + shakeX + 0.5)
  local y = math.floor(baseY + 0.5)
  local a = fireman.animations[fireman.anim.name] or fireman.animations.onidle
  local row = (a and a.row) or 3
  local framesAvail = (fireman.rows[row] and #fireman.rows[row]) or 1
  local frames = math.max(1, math.min((a and a.frames) or framesAvail, framesAvail))
  local frame = math.max(1, math.min(fireman.anim.frame or 1, frames))
  local q = fireman.rows[row] and fireman.rows[row][frame]
  return { x = x, y = y, scale = scale, frameW = fw, frameH = fh, animName = fireman.anim.name, frame = frame, quad = q }
end

-- Pixel-perfect alpha hit-test on fireman sprite (current frame)
function hitTestFiremanSpriteAlpha(mx, my)
  if battlefield and battlefield.imprintModal and battlefield.imprintModal.active then return false end
  if ui and ui.pauseOverlayState and ui.pauseOverlayState.active then return false end
  if ui and ui._coinPopupsActive then return false end
  if battlefield and battlefield.gameOver then return false end
  if not (firemanSpriteImageData and fireman and fireman.image) then return false end
  local p = getFiremanDrawParams()
  if not (p and p.quad) then return false end
  -- Convert mouse to local frame coords
  local u = (mx - p.x) / math.max(1e-9, p.scale)
  local v = (my - p.y) / math.max(1e-9, p.scale)
  if u < 0 or v < 0 or u >= p.frameW or v >= p.frameH then return false end
  -- Map to spritesheet pixel
  local iw, ih = fireman.image:getDimensions()
  local qx, qy = p.quad:getViewport()
  local px = math.floor(qx + u)
  local py = math.floor(qy + v)
  if px < 0 or py < 0 or px >= iw or py >= ih then return false end
  local _, _, _, a = firemanSpriteImageData:getPixel(px, py)
  return (a or 0) > 0.01
end

-- Pixel-perfect alpha hit-test on fireman background seat area only
function hitTestFiremanBackgroundSeatAlpha(mx, my)
  if battlefield and battlefield.imprintModal and battlefield.imprintModal.active then return false end
  if ui and ui.pauseOverlayState and ui.pauseOverlayState.active then return false end
  if ui and ui._coinPopupsActive then return false end
  if battlefield and battlefield.gameOver then return false end
  if not backgroundFiremanBgData then return false end
  -- Restrict to seat ROI to avoid matching any other bg parts
  local r = getFiremanRect()
  if not r then return false end
  -- Slightly padded ROI for usability
  local pad = math.max(1, math.floor((ui and ui.fireman and ui.fireman.scaleStep or 2)))
  local extraBottom = math.max(0, math.floor((ui and ui.fireman and ui.fireman.shadowExtraPx or 8)))
  local left, top = r.x - pad, r.y - pad
  local right, bottom = r.x + r.w + pad, r.y + r.h + pad + extraBottom
  if mx < left or mx > right or my < top or my > bottom then return false end
  -- Background image draws at (ox, 0) with 1:1 scale in render.lua
  local ox = (ui and ui.firemanShake and ui.firemanShake.jx) or 0
  local idata = backgroundFiremanBgData
  -- Map to image pixel coords
  local px = math.floor(mx - ox + 0.5)
  local py = math.floor(my + 0.5)
  local iw, ih = idata:getDimensions()
  if px < 0 or py < 0 or px >= iw or py >= ih then return false end
  local _, _, _, a = idata:getPixel(px, py)
  return (a or 0) > 0.01
end

-- Fireman helper: set animation and reset timer/frame
function firemanSetAnim(name)
  if not fireman then return end
  if fireman.anim and fireman.anim.name == name then return end
  fireman.anim.name = name
  fireman.anim.t = 0
  fireman.anim.frame = 1
  -- Start synchronized shake on transition animations for impact
  if ui and ui.firemanShake and (name == 'on' or name == 'off') then
    local a = fireman.animations and fireman.animations[name]
    local dur = 0.25
    if a and a.frames and a.speed then dur = a.frames * a.speed end
    ui.firemanShake.active = true
    ui.firemanShake.t = 0
    ui.firemanShake.dur = dur
    -- amplitude configurable via ui.fireman.shakeAmpPx if present
    local cfg = ui.fireman or {}
    ui.firemanShake.ampPx = math.max(1, math.floor((cfg.shakeAmpPx or 2) + 0.5))
    ui.firemanShake.freq = (cfg.shakeFreq or 18)
  end
end

-- Auto-save every 60 seconds so forced-quit on macOS doesn't lose progress.
local _autoSaveTimer = 0
local _AUTO_SAVE_INTERVAL = 60

local function doAutoSave()
  local ok, save = pcall(require, 'src.save')
  if not ok or not save then return end
  local ok2, mainMenuMod = pcall(require, 'src.ui.mainmenu')
  -- Use globals already loaded in memory (mainMenu, upgradeScene, ui).
  if not (mainMenu and upgradeScene and ui) then return end
  local data = {
    originite = mainMenu.getOriginiteAmount and mainMenu.getOriginiteAmount() or 0,
    upgrades  = upgradeScene.getUpgradeState and upgradeScene.getUpgradeState() or {},
    unlockedStages = (mainMenu and mainMenu.stageSelect and mainMenu.stageSelect.unlockedStages) or nil,
    unlockedDifficulties = (mainMenu and mainMenu.stageSelect and mainMenu.stageSelect.unlockedDifficulties) or nil,
    newStages = (mainMenu and mainMenu.stageSelect and mainMenu.stageSelect.newStages) or nil,
    clearedDifficulties = (mainMenu and mainMenu.stageSelect and mainMenu.stageSelect.clearedDifficulties) or nil,
    originiteFirstReachedGates = OriginiteFirstReachedGates,
    settings  = {
      displayMode  = (ui.menuSettings and ui.menuSettings.displayMode)
                     or ((love.window and love.window.getFullscreen and love.window.getFullscreen()) and 'fullscreen' or 'windowed'),
      masterVolume = (ui.menuSettings and ui.menuSettings.masterVolume) or 1.0,
      sfxVolume    = (ui.menuSettings and ui.menuSettings.sfxVolume)    or 1.0,
      bgmVolume    = (ui.menuSettings and ui.menuSettings.bgmVolume)    or 1.0,
      language     = (ui.menuSettings and ui.menuSettings.language)     or _G.currentGameLang or 'ko',
      tutorialEnabled = not (ui.menuSettings and ui.menuSettings.tutorialEnabled == false),
    }
  }
  pcall(save.save, data)
end

function updateStageIntroBanner(dt)
  if not stageIntroBanner.active then return end
  
  -- Gate intro banner progression when the pause menu overlay is active
  if ui and ui.pauseOverlayState and ui.pauseOverlayState.active then
    return
  end

  stageIntroBanner.t = stageIntroBanner.t + dt

  if stageIntroBanner.state == 'enter' then
    if stageIntroBanner.t >= stageIntroBanner.durEnter then
      stageIntroBanner.state = 'hold'
      stageIntroBanner.t = 0
    end
  elseif stageIntroBanner.state == 'hold' then
    if stageIntroBanner.t >= stageIntroBanner.durHold then
      stageIntroBanner.state = 'exit'
      stageIntroBanner.t = 0
    end
  elseif stageIntroBanner.state == 'exit' then
    if stageIntroBanner.t >= stageIntroBanner.durExit then
      stageIntroBanner.state = 'idle'
      stageIntroBanner.active = false
      stageIntroBanner.t = 0
    end
  end
end

local function resolveStageName(stage, langKey)
  local lang = require('src.data.language')
  local key = "menu_stage_name_" .. tostring(stage)
  local resolved = lang.getText(key, langKey)
  if resolved == key then
    if langKey == "en" then
      if stage == 1 then return "Open Forest"
      elseif stage == 2 then return "Deep Cave"
      elseif stage == 3 then return "Wasteland"
      else return "Stage " .. tostring(stage) end
    else
      if stage == 1 then return "열린 숲"
      elseif stage == 2 then return "깊은 동굴"
      elseif stage == 3 then return "메마른 황야"
      else return "스테이지 " .. tostring(stage) end
    end
  end
  return resolved
end

local function resolveDifficultyName(difficulty, langKey)
  if langKey ~= "ko" then
    local lang = require('src.data.language')
    local diffKey = (difficulty == 1 and 'difficulty_easy')
        or (difficulty == 2 and 'difficulty_normal')
        or (difficulty == 3 and 'difficulty_hard')
        or nil
    local label = lang.getText('difficulty_label', langKey)
    if label == 'difficulty_label' then label = 'Difficulty' end
    local name = diffKey and lang.getText(diffKey, langKey) or nil
    if not name or name == diffKey then
      name = (difficulty == 1 and 'Easy') or (difficulty == 2 and 'Normal') or (difficulty == 3 and 'Hard') or ''
    end
    return (name ~= '') and (label .. " - " .. name) or label
  end
  if langKey == "en" then
    if difficulty == 1 then return "Difficulty - Easy"
    elseif difficulty == 2 then return "Difficulty - Normal"
    elseif difficulty == 3 then return "Difficulty - Hard"
    else return "Difficulty" end
  elseif langKey == "ja" then
    if difficulty == 1 then return "難易度 - イージー"
    elseif difficulty == 2 then return "難易度 - ノーマル"
    elseif difficulty == 3 then return "難易度 - ハード"
    else return "難易度" end
  else
    if difficulty == 1 then return "난이도 - 쉬움"
    elseif difficulty == 2 then return "난이도 - 보통"
    elseif difficulty == 3 then return "난이도 - 어려움"
    else return "난이도" end
  end
end

local function drawIntroText(text, font, y, scale, color)
  love.graphics.setFont(font)
  local tw = font:getWidth(text) * scale
  local th = font:getHeight() * scale
  local tx = (ui.virtual.W - tw) / 2
  local ty = y - th / 2
  love.graphics.setColor(color[1], color[2], color[3], color[4])
  love.graphics.print(text, math.floor(tx + 0.5), math.floor(ty + 0.5), 0, scale, scale)
end

function drawStageIntroBanner()
  if not stageIntroBanner.active then return end

  local heightScale = 0
  local bgOpacityScale = 0
  local textAlpha = 0

  if stageIntroBanner.state == 'enter' then
    local ratio = math.min(1, stageIntroBanner.t / stageIntroBanner.durEnter)
    heightScale = 1 - math.pow(1 - ratio, 3) -- easeOutCubic
    bgOpacityScale = heightScale
    textAlpha = math.max(0, math.min(1, (ratio - 0.4) / 0.6))
  elseif stageIntroBanner.state == 'hold' then
    heightScale = 1.0
    bgOpacityScale = 1.0
    textAlpha = 1.0
  elseif stageIntroBanner.state == 'exit' then
    local ratio = math.min(1, stageIntroBanner.t / stageIntroBanner.durExit)
    heightScale = 1.0 - (ratio * ratio * ratio) -- 1 - easeInCubic
    bgOpacityScale = heightScale
    textAlpha = math.max(0, math.min(1, 1 - ratio / 0.6))
  end

  -- 1. Background grey-out (low opacity dark overlay covering full virtual resolution 640x360)
  if bgOpacityScale > 0 and ui and ui.virtual then
    love.graphics.setColor(0, 0, 0, 0.25 * bgOpacityScale)
    love.graphics.rectangle('fill', 0, 0, ui.virtual.W, ui.virtual.H)
  end

  -- 2. Banner background (full width, semi-transparent black rgba(0,0,0,0.75))
  local h = stageIntroBanner.maxH * heightScale
  if h > 0 and ui and ui.virtual then
    local cy = ui.virtual.H / 2
    love.graphics.setColor(0, 0, 0, 0.75)
    love.graphics.rectangle('fill', 0, cy - h / 2, ui.virtual.W, h)

    -- 3. Draw text lines
    if textAlpha > 0 and h > 15 then
      local currentLang = _G.currentGameLang or (ui and ui.menuSettings and ui.menuSettings.language) or 'ko'
      local stageText = resolveStageName(stageIntroBanner.stage, currentLang)
      local diffText = resolveDifficultyName(stageIntroBanner.difficulty, currentLang)

      local bodyFont = ui.fontGameOver or ui.font or love.graphics.getFont()
      local titleFont = bodyFont
      
      local titleScale = 2.2
      local bodyScale = 1.2

      -- Draw Stage Name (White)
      drawIntroText(stageText, titleFont, cy - 14, titleScale, { 1, 1, 1, textAlpha })

      -- Resolve difficulty color dynamically: Green for Easy, Amber Gold for Normal, Crimson Red for Hard
      local diffColor = { 1, 1, 1, textAlpha }
      if stageIntroBanner.difficulty == 1 then
        diffColor = { 0.45, 0.92, 0.55, textAlpha }
      elseif stageIntroBanner.difficulty == 2 then
        diffColor = { 0.95, 0.70, 0.30, textAlpha }
      elseif stageIntroBanner.difficulty == 3 then
        diffColor = { 1.00, 0.40, 0.35, textAlpha }
      end

      -- Draw Difficulty
      drawIntroText(diffText, bodyFont, cy + 14, bodyScale, diffColor)
    end
  end

  -- Reset color to white so we don't mess up subsequent draw passes
  love.graphics.setColor(1, 1, 1, 1)
end

function love.update(dt)
  if Render2 and Render2.updateSlotWinEffects then
    Render2.updateSlotWinEffects(dt)
  end
  if slotColourFilterFlash and slotColourFilterFlash.active then
    slotColourFilterFlash.t = (slotColourFilterFlash.t or 0) + (dt or 0)
    if slotColourFilterFlash.t >= (slotColourFilterFlash.dur or 0.46) then
      slotColourFilterFlash.active = false
      slotColourFilterFlash.t = 0
    end
  end
  if not _webLoggedFirstUpdate then
    _webLoggedFirstUpdate = true
    webBootLog('first update start')
  end
  _G.frameCount = (_G.frameCount or 0) + 1
  if updateStageIntroBanner then updateStageIntroBanner(dt) end
  if postprocess and postprocess.update then postprocess.update(dt) end

  if _cursorEnforceTimer > 0 then
    local prev = _cursorEnforceTimer
    _cursorEnforceTimer = _cursorEnforceTimer - dt
    -- Fire enforcement multiple times: at 1.5s, 1.2s, 0.9s, 0.6s, 0.3s, and 0s
    -- This guarantees we bypass the SDL cache exactly when the OS animation finishes.
    if math.floor(prev / 0.3) ~= math.floor(_cursorEnforceTimer / 0.3) then
      if enforceBlankCursor then enforceBlankCursor() end
    end
  end

  -- Heartbeat: silently re-enforce the blank cursor every few seconds.
  -- macOS can restore the arrow cursor via notifications, accessibility events,
  -- screen-saver deactivation, etc. without firing any LÖVE callback.
  -- This low-frequency check catches those cases before the player notices.
  if cursorImage then
    _cursorHeartbeat = _cursorHeartbeat - dt
    if _cursorHeartbeat <= 0 then
      _cursorHeartbeat = _CURSOR_HEARTBEAT_INTERVAL
      enforceBlankCursor()
    end
  end

  -- Auto-save on interval (macOS Cmd+Q / force-quit safety net)
  _autoSaveTimer = _autoSaveTimer + dt
  if _autoSaveTimer >= _AUTO_SAVE_INTERVAL then
    _autoSaveTimer = 0
    doAutoSave()
  end

  -- Display-mode transition (fade-black -> switch -> fade-in)
  if displayModeTransition.active then
    local dmt = displayModeTransition
    dmt.t = dmt.t + dt

    if dmt.phase == 'fade_in' then
      dmt.alpha = math.min(1, dmt.t / dmt.fadeDur)
      if dmt.t >= dmt.fadeDur then
        -- Screen fully black: now perform the actual mode switch.
        dmt.phase = 'switch'
        dmt.t = 0
        local v = dmt.targetMode
        if ui and ui.menuSettings then
          ui.menuSettings.displayMode = v
        end
        if applyDisplayMode then applyDisplayMode(v) end
        if updateScreenScale then updateScreenScale() end
        -- Restore mouse position to match the same virtual coordinates.
        local newMX = dmt.vx * (screenScale or 1) + (screenOffsetX or 0)
        local newMY = dmt.vy * (screenScale or 1) + (screenOffsetY or 0)
        if love.mouse and love.mouse.setPosition then
          love.mouse.setPosition(newMX, newMY)
        end
        if enforceBlankCursor then enforceBlankCursor() end
      end

    elseif dmt.phase == 'switch' then
      -- Give the GPU one full frame to settle before fading back.
      dmt.phase = 'fade_out'
      dmt.t = 0
      dmt.alpha = 1

    elseif dmt.phase == 'fade_out' then
      dmt.alpha = math.max(0, 1 - dmt.t / dmt.fadeDur)
      if dmt.t >= dmt.fadeDur then
        dmt.active = false
        dmt.phase  = 'idle'
        dmt.alpha  = 0
        if enforceBlankCursor then enforceBlankCursor() end
      end
    end
  end

  if updateBgmMix then updateBgmMix(dt, phase, ui, battlefield) end
  if updateStoneSlotModFade then updateStoneSlotModFade(dt) end

  if ui and ui._sfxTimers then
    for i = #ui._sfxTimers, 1, -1 do
      local it = ui._sfxTimers[i]
      it.t = (it.t or 0) - dt
      if it.t <= 0 then
        local fn = it.fn
        table.remove(ui._sfxTimers, i)
        if fn then fn() end
      end
    end
  end

  -- Menu -> in-game transition (runs regardless of phase)
  updateMenuPlayTransition(dt)

  -- Open the tutorial only after every in-game entrance animation has settled.
  if Tutorial and Tutorial.isPending and Tutorial.isPending() then
    local introReady = phase == 'spin'
        and not isPauseOverlayVisible()
        and (not menuPlayTransition.active)
        and (not stageIntroBanner or not stageIntroBanner.active)
        and (not slotBgAnim or slotBgAnim.state == 'done')
        and (not coreBgAnim or coreBgAnim.state == 'done')
        and (not coreNumAnim or coreNumAnim.state == 'done')
        and (not heartDropAnim or heartDropAnim.state == 'done')
        and (not scrollIntroAnim or (scrollIntroAnim.slideState == 'done' and scrollIntroAnim.done == true))
    if introReady and Tutorial.activatePending then
      Tutorial.activatePending()
    end
  end

  -- The tutorial welcome panel pauses gameplay after the entrance sequence.
  if (not isPauseOverlayVisible()) and Tutorial and Tutorial.isActive and Tutorial.isActive() then
    local mx, my = love.mouse.getPosition()
    local vx = (mx - screenOffsetX) / (screenScaleX or screenScale)
    local vy = (my - screenOffsetY) / (screenScaleY or screenScale)
    if ui then
      -- Keep the custom cursor responsive without exposing its coordinates to
      -- gameplay hover tests rendered behind the modal.
      ui._tutorialCursorX, ui._tutorialCursorY = vx, vy
      ui._nudgeHoverIdx = 0
      ui._monsterHeadHovered = false
      ui._itemHoverDef = nil
      ui._itemHoverKey = nil
      ui._coreScrollHoverHard = false
      if ui.slotBookIconState then
        ui.slotBookIconState.hovered = false
        ui.slotBookIconState.fade = 0
        ui.slotBookIconState.cursor = nil
      end
      if ui.symbolOddsTooltipState then
        ui.symbolOddsTooltipState.hovered = false
        ui.symbolOddsTooltipState.fade = 0
        ui.symbolOddsTooltipState.cursor = nil
      end
      if ui._itemPanelHover then
        for _, hoverState in pairs(ui._itemPanelHover) do
          if type(hoverState) == 'table' then
            hoverState.u = 0
            hoverState.hoverY = 0
          end
        end
      end
    end
    if tooltip then
      tooltip.mouseX, tooltip.mouseY = -9999, -9999
      tooltip.candidate = nil
      tooltip.target = nil
      tooltip.fade = 0
      tooltip.state = 'IDLE'
    end
    Tutorial.update(dt, vx, vy, ui)
    mainMenu.updateCurrency(dt)
    return
  end

  -- Upgrade Transition Update
  if upgradeTransition.active then
    upgradeTransition.t = upgradeTransition.t + dt
    if upgradeTransition.t >= upgradeTransition.dur then
      upgradeTransition.active = false
      if upgradeTransition.state == 'in' then
        phase = 'upgrade'
        -- If we came from game over, reset the run AFTER entering upgrade.
        -- This avoids breaking the in-game->upgrade circle animation.
        if ui and ui._restartAfterUpgradeEnter == true then
          ui._restartAfterUpgradeEnter = false
          restartGameSession({ targetPhase = 'upgrade', skipIntro = true })
        end
      elseif upgradeTransition.state == 'out' then
        phase = 'menu'
        -- Do NOT reset logo animation when returning from upgrade
        -- mainMenu.resetLogoAnim()
      end
      upgradeTransition.state = 'idle'
    end
  end

  if phase == 'upgrade' then
    local mx, my = love.mouse.getPosition()
    local vx = (mx - screenOffsetX) / screenScale
    local vy = (my - screenOffsetY) / screenScale
    local action = upgradeScene.update(dt, vx, vy)
    if action == 'back' then
      if not upgradeTransition.active then
        setUpgradeTransitionCenterToMenuUpgrade(ui)
        upgradeTransition.state = 'out'
        upgradeTransition.active = true
        upgradeTransition.t = 0
      end
    end
    -- Update currency animations (floating text, rolling numbers)
    mainMenu.updateCurrency(dt)
    return
  end

  if phase == 'menu' then
    -- Menu settings overlay: update alongside the menu (do NOT block menu interaction).
    ensureMenuSettingsOverlayState()
    updateMenuSettingsOverlay(dt)

    -- Block menu interaction while fading out to game.
    if menuPlayTransition.active then
      local mx, my = love.mouse.getPosition()
      local vx = (mx - screenOffsetX) / screenScale
      local vy = (my - screenOffsetY) / screenScale
      -- Keep menu animations advancing (including stage-select closing), but ignore actions.
      mainMenu.update(dt, vx, vy)
      mainMenu.updateCurrency(dt)
      return
    end
    local mx, my = love.mouse.getPosition()
    local vx = (mx - screenOffsetX) / screenScale
    local vy = (my - screenOffsetY) / screenScale
    local overlayOpen = (ui and ui.menuSettingsOverlayState and ui.menuSettingsOverlayState.open) == true
    local menuVX, menuVY = vx, vy
    if overlayOpen then
      -- Prevent hover while settings overlay is open.
      menuVX, menuVY = -10000, -10000
      if mainMenu and mainMenu.exitConfirm and mainMenu.exitConfirm.active then
        menuVX, menuVY = vx, vy
      end
    end
    local action = mainMenu.update(dt, menuVX, menuVY)
    if (not overlayOpen) and action then
      if action == 'play' or (type(action) == 'table' and action.type == 'play') then
        local stage = 1
        local difficulty = 1
        if type(action) == 'table' then
          stage = tonumber(action.stage or 1) or 1
          difficulty = tonumber(action.difficulty or 1) or 1
        end
        startMenuPlayTransition(stage, difficulty)
      elseif action == 'upgrade' then
        -- Start transition to upgrade scene
        upgradeScene.resetCamera()
        local rect = mainMenu.upgradeRect
        if rect then
          upgradeTransition.cx = rect.x + rect.w / 2
          upgradeTransition.cy = rect.y + rect.h / 2
        else
          upgradeTransition.cx = (ui and ui.virtual and ui.virtual.W or 1280) / 2
          upgradeTransition.cy = (ui and ui.virtual and ui.virtual.H or 720) / 2
        end
        -- Calculate max radius to cover screen
        local w = (ui and ui.virtual and ui.virtual.W or 1280)
        local h = (ui and ui.virtual and ui.virtual.H or 720)
        local dx = math.max(upgradeTransition.cx, w - upgradeTransition.cx)
        local dy = math.max(upgradeTransition.cy, h - upgradeTransition.cy)
        upgradeTransition.maxR = math.sqrt(dx * dx + dy * dy)

        upgradeTransition.state = 'in'
        upgradeTransition.active = true
        upgradeTransition.t = 0
      elseif action == 'collection' then
        -- Placeholder for collection
        print("Collection clicked")
      elseif action == 'achievement' then
        -- Placeholder for achievements
        print("Achievement clicked")
      elseif action == 'settings' then
        openMenuSettingsOverlay()
      end
    end
    if tooltip then
      tooltip.mouseX, tooltip.mouseY = vx, vy
    end
    return
  end

  if isTutorialSlotStepActive() and not isPauseOverlayVisible() then
    local mx, my = love.mouse.getPosition()
    local vx = (mx - screenOffsetX) / screenScale
    local vy = (my - screenOffsetY) / screenScale
    Tutorial.update(dt, vx, vy, ui)
    clearTutorialBlockedHover(vx, vy)
  elseif ui then
    ui._tutorialBlockNonSlot = false
    ui._tutorialAllowReadyIcon = false
    ui._tutorialAllowUnitInteraction = false
    ui._tutorialAllowFiremanHover = false
  end

  -- Central flag: block ALL hover interactions while ESC settings screen is open.
  local settingsHoverBlocked = (ui and ui.pauseOverlayState and ui.pauseOverlayState.active and ui.pauseOverlayState.settingsMode) ==
      true or (isTutorialSlotStepActive() and not isPauseOverlayVisible()
        and not (Tutorial and Tutorial.allowsUnitHover and Tutorial.allowsUnitHover())
        and not (Tutorial and Tutorial.isAbsorbModalStep and Tutorial.isAbsorbModalStep()))
  -- Pause overlay: if active, update its spring and pause the rest of the game
  do
    local st = ui and ui.pauseOverlayState
    local cfg = ui and ui.pauseOverlay
    if st and st.active and cfg then
      -- Spring update toward visible/hidden target
      local target = (st.active and (cfg.visibleY or 0)) or
          (cfg.hiddenY or -((ui and ui.virtual and ui.virtual.H) or 128))
      local k = (cfg.spring and cfg.spring.k) or 90
      local d = (cfg.spring and cfg.spring.damping) or 12
      local maxV = (cfg.spring and cfg.spring.maxVel) or 2000
      local y = st.y or 0
      local v = st.v or 0
      local a = (target - y) * k - d * v
      v = v + a * (dt or 0)
      if maxV and maxV > 0 then
        if v > maxV then v = maxV elseif v < -maxV then v = -maxV end
      end
      y = y + v * (dt or 0)
      local eps = (cfg and cfg.snapEps) or 0.5
      if math.abs(v) < 0.02 and math.abs(target - y) < eps then
        y = target
        v = 0
      end
      st.y = y
      st.v = v
      -- Settings-mode delayed entry after clicking option button
      if st._settingsPending and not st.settingsMode then
        st._settingsT = (st._settingsT or 0) + (dt or 0)
        local delay = (cfg and cfg.settingsDelaySec) or 0.35
        if (st._settingsT or 0) >= delay then
          st.settingsMode = true
          st._settingsPending = false
          st._settingsT = 0
          st.settingsPaperT = 0 -- initiate paper background drop animation timing
        end
      end
      -- Track paper background animation time while fully in settings mode
      if st.settingsMode then
        st.settingsPaperT = (st.settingsPaperT or 0) + (dt or 0)

        -- Clamp scroll range for settings list
        local uiAssets = loadedAssets and loadedAssets.ui
        local imgOptionPaperBg = uiAssets and uiAssets.optionPaperBackground
        local cfgOP = cfg.optionPaperBackground
        if imgOptionPaperBg and cfgOP then
          local s = cfgOP.scale or 1.0

          -- Calculate rects for drag update (mirroring draw/click logic)
          local paperW = math.floor(imgOptionPaperBg:getWidth() * s + 0.5)
          local bx = math.floor((ui.virtual.W - paperW) / 2)
          local byBase = math.floor((cfgOP.offsetY or 0) + 0.5)
          local dropDelay = 0.08
          local dropDur = 0.45
          local tPaper = st.settingsPaperT or 0
          local extraY = -40
          if tPaper >= dropDelay then
            local p = math.min(1, (tPaper - dropDelay) / dropDur)
            local pe = 1 - (1 - p) * (1 - p) * (1 - p)
            extraY = -40 * (1 - pe)
          end
          local oy = math.floor((st.y or 0) + 0.5)
          local by = byBase + extraY
          local paperH = math.floor(imgOptionPaperBg:getHeight() * s + 0.5)

          local contentX, contentY, contentW, contentH = computeOptionPaperContentRect(bx, oy + by, paperW, paperH, cfgOP)
          contentX, contentY, contentW, contentH = getSettingsListViewport(contentX, contentY, contentW, contentH)

          updateSettingsDrag(st, { content = { x = contentX, y = contentY, w = contentW, h = contentH } })

          local items = getMenuSettingsItems('pause')
          local totalH = getSettingsItemsTotalHeight(items, st)

          st.settingsScrollMax = math.max(0, totalH - contentH)
          st.settingsScrollY = st.settingsScrollY or 0
          if st.settingsScrollY < 0 then st.settingsScrollY = 0 end
          if st.settingsScrollY > st.settingsScrollMax then st.settingsScrollY = st.settingsScrollMax end
        end
      else
        st.settingsPaperT = nil
        st.settingsScrollMax = 0
        if st.settingsScrollY and st.settingsScrollY < 0 then st.settingsScrollY = 0 end
      end
      -- Keep tooltip mouse position fresh for custom cursor, but disable hover/candidates while overlay is open
      local mx, my = love.mouse.getPosition()
      local vx = (mx - screenOffsetX) / screenScale
      local vy = (my - screenOffsetY) / screenScale
      if tooltip then
        tooltip.mouseX, tooltip.mouseY = vx, vy
        tooltip.candidate = nil
        if tooltip.state then tooltip.state = 'IDLE' end
      end
      -- Smooth rope drop for play, replay, wiki, option, and main-menu button hover (dt-based easing)
      do
        local uiAssets = loadedAssets and loadedAssets.ui
        local imgBtnRope = uiAssets and uiAssets.optionButtonRope
        local idataPlayDark = uiAssets and uiAssets.playButtonDarkData
        local idataReplayDark = uiAssets and uiAssets.replayButtonDarkData
        local idataWikiDark = uiAssets and uiAssets.wikiButtonDarkData
        local idataOptionDark = uiAssets and uiAssets.optionButtonDarkData
        local idataMainDark = uiAssets and uiAssets.toMainMenuButtonDarkData
        local ropes = ui and ui.pauseOverlay and ui.pauseOverlay.buttonRopes
        local pb = ui and ui.pauseOverlay and ui.pauseOverlay.playButtonDark
        local rb = ui and ui.pauseOverlay and ui.pauseOverlay.replayButtonDark
        local wb = ui and ui.pauseOverlay and ui.pauseOverlay.wikiButtonDark
        local ob = ui and ui.pauseOverlay and ui.pauseOverlay.optionButtonDark
        local mb = ui and ui.pauseOverlay and ui.pauseOverlay.toMainMenuButtonDark
        if imgBtnRope and ropes and ropes.positions then
          local prevPlay = st.playHovered
          local prevReplay = st.replayHovered
          local prevWiki = st.wikiHovered
          local prevOption = st.optionHovered
          local prevToMain = st.toMainHovered
          local offX = math.floor((ropes.offsetX or 0) + 0.5)
          local offY = math.floor((ropes.offsetY or 0) + 0.5)
          -- Sort ropes by X once
          local order = {}
          for i, p in ipairs(ropes.positions) do
            local x = math.floor((p.x or 0) + offX + 0.5)
            table.insert(order, { idx = i, x = x })
          end
          table.sort(order, function(a, b) return a.x < b.x end)
          local idx1 = order[1] and order[1].idx or nil
          local idx2 = order[2] and order[2].idx or nil
          local idx3 = order[3] and order[3].idx or nil
          local idx4 = order[4] and order[4].idx or nil
          local idx5 = order[5] and order[5].idx or nil

          -- If wiki is disabled, shift option and to-main to use idx3 and idx4
          local wb_cfg = ui and ui.pauseOverlay and ui.pauseOverlay.wikiButtonDark
          if wb_cfg and not wb_cfg.enabled then
            idx5 = idx4
            idx4 = idx3
            idx3 = nil
          end

          local oy = math.floor((st.y or 0) + 0.5)
          local motion = ropes.motion
          local function ropeOscY(idx)
            if motion and motion.enabled and (motion.amplitudePx or 0) > 0 and (motion.periodSec or 0) > 0 then
              local amp = motion.amplitudePx or 0
              local omega = (2 * math.pi) / (motion.periodSec or 1)
              local phase = (motion.basePhase or 0) + (idx - 1) * (motion.phaseStep or 0)
              local val = amp *
                  math.sin(phase + omega * ((love.timer and love.timer.getTime and love.timer.getTime()) or 0))
              return math.floor(val + 0.5)
            end
            return 0
          end
          st.buttonRopeDrop = st.buttonRopeDrop or {}
          -- Play hover/droop
          do
            local hovered = false
            if pb and pb.enabled and idataPlayDark and idx1 then
              local p1 = ropes.positions[idx1]
              local sPB = pb.scale or 1.0
              local baseX = math.floor((p1.x or 0) + offX + (pb.offsetX or 0) + 0.5)
              local baseY = math.floor((p1.y or 0) + offY + oy + (pb.offsetY or 0) + ropeOscY(idx1) + 0.5)
              local iwDark = idataPlayDark:getWidth()
              local drawX = baseX
              if pb.alignCenterX then
                drawX = math.floor(baseX - (iwDark * sPB) * 0.5 + 0.5)
              end
              local lx = (vx - drawX) / math.max(0.0001, sPB)
              local ly = (vy - baseY) / math.max(0.0001, sPB)
              local iw, ih = idataPlayDark:getDimensions()
              if lx >= 0 and ly >= 0 and lx < iw and ly < ih then
                local _, _, _, a = idataPlayDark:getPixel(math.floor(lx), math.floor(ly))
                hovered = (a or 0) > 0.05
              end
            end
            st.playHovered = hovered
            if idx1 then
              local cur = st.buttonRopeDrop[idx1] or 0
              local target = hovered and math.max(0, math.floor(((pb and pb.hoverDropPx) or 6) + 0.5)) or 0
              local rate = (target > cur) and 18 or 16
              st.buttonRopeDrop[idx1] = cur + (target - cur) * math.min(1, rate * (dt or 0))
            end
          end
          -- Replay hover/droop
          do
            local hovered2 = false
            if rb and rb.enabled and idataReplayDark and idx2 then
              local p2 = ropes.positions[idx2]
              local sRB = rb.scale or 1.0
              local baseX2 = math.floor((p2.x or 0) + offX + (rb.offsetX or 0) + 0.5)
              local baseY2 = math.floor((p2.y or 0) + offY + oy + (rb.offsetY or 0) + ropeOscY(idx2) + 0.5)
              local iwDark2 = idataReplayDark:getWidth()
              local drawX2 = baseX2
              if rb.alignCenterX then
                drawX2 = math.floor(baseX2 - (iwDark2 * sRB) * 0.5 + 0.5)
              end
              local lx2 = (vx - drawX2) / math.max(0.0001, sRB)
              local ly2 = (vy - baseY2) / math.max(0.0001, sRB)
              local iw2, ih2 = idataReplayDark:getDimensions()
              if lx2 >= 0 and ly2 >= 0 and lx2 < iw2 and ly2 < ih2 then
                local _, _, _, a2 = idataReplayDark:getPixel(math.floor(lx2), math.floor(ly2))
                hovered2 = (a2 or 0) > 0.05
              end
            end
            local modalActive = (ui and ui._restartConfirm and ui._restartConfirm.active) == true
            local isRestartAction = modalActive and
                (ui._restartConfirm.action == 'restart' or ui._restartConfirm.action == nil)
            st.replayHovered = hovered2 or isRestartAction
            if idx2 then
              local cur2 = st.buttonRopeDrop[idx2] or 0
              local target2 = ((hovered2 or isRestartAction) and true or false) and
                  math.max(0, math.floor(((rb and rb.hoverDropPx) or 6) + 0.5)) or 0
              local rate2 = (target2 > cur2) and 18 or 16
              st.buttonRopeDrop[idx2] = cur2 + (target2 - cur2) * math.min(1, rate2 * (dt or 0))
            end
          end
          -- Wiki hover/droop
          do
            local hovered3 = false
            if wb and wb.enabled and idataWikiDark and idx3 then
              local p3 = ropes.positions[idx3]
              local sWB = wb.scale or 1.0
              local baseX3 = math.floor((p3.x or 0) + offX + (wb.offsetX or 0) + 0.5)
              local baseY3 = math.floor((p3.y or 0) + offY + oy + (wb.offsetY or 0) + ropeOscY(idx3) + 0.5)
              local iwDark3 = idataWikiDark:getWidth()
              local drawX3 = baseX3
              if wb.alignCenterX then
                drawX3 = math.floor(baseX3 - (iwDark3 * sWB) * 0.5 + 0.5)
              end
              local lx3 = (vx - drawX3) / math.max(0.0001, sWB)
              local ly3 = (vy - baseY3) / math.max(0.0001, sWB)
              local iw3, ih3 = idataWikiDark:getDimensions()
              if lx3 >= 0 and ly3 >= 0 and lx3 < iw3 and ly3 < ih3 then
                local _, _, _, a3 = idataWikiDark:getPixel(math.floor(lx3), math.floor(ly3))
                hovered3 = (a3 or 0) > 0.05
              end
            end
            st.wikiHovered = hovered3
            if idx3 then
              local cur3 = st.buttonRopeDrop[idx3] or 0
              local target3 = hovered3 and math.max(0, math.floor(((wb and wb.hoverDropPx) or 6) + 0.5)) or 0
              local rate3 = (target3 > cur3) and 18 or 16
              st.buttonRopeDrop[idx3] = cur3 + (target3 - cur3) * math.min(1, rate3 * (dt or 0))
            end
          end
          -- Option hover/droop
          do
            local hovered4 = false
            if ob and ob.enabled and idataOptionDark and idx4 then
              local p4 = ropes.positions[idx4]
              local sOB = ob.scale or 1.0
              local baseX4 = math.floor((p4.x or 0) + offX + (ob.offsetX or 0) + 0.5)
              local baseY4 = math.floor((p4.y or 0) + offY + oy + (ob.offsetY or 0) + ropeOscY(idx4) + 0.5)
              local iwDark4 = idataOptionDark:getWidth()
              local drawX4 = baseX4
              if ob.alignCenterX then
                drawX4 = math.floor(baseX4 - (iwDark4 * sOB) * 0.5 + 0.5)
              end
              local lx4 = (vx - drawX4) / math.max(0.0001, sOB)
              local ly4 = (vy - baseY4) / math.max(0.0001, sOB)
              local iw4, ih4 = idataOptionDark:getDimensions()
              if lx4 >= 0 and ly4 >= 0 and lx4 < iw4 and ly4 < ih4 then
                local _, _, _, a4 = idataOptionDark:getPixel(math.floor(lx4), math.floor(ly4))
                hovered4 = (a4 or 0) > 0.05
              end
            end
            st.optionHovered = hovered4 or (st and st.settingsMode == true)
            if idx4 then
              local cur4 = st.buttonRopeDrop[idx4] or 0
              local target4 = ((hovered4 or (st and st.settingsMode == true)) and true or false) and
                  math.max(0, math.floor(((ob and ob.hoverDropPx) or 6) + 0.5)) or 0
              local rate4 = (target4 > cur4) and 18 or 16
              st.buttonRopeDrop[idx4] = cur4 + (target4 - cur4) * math.min(1, rate4 * (dt or 0))
            end
          end
          -- Main-menu hover/droop
          do
            local hovered5 = false
            if mb and mb.enabled and idataMainDark and idx5 then
              local p5 = ropes.positions[idx5]
              local sMB = mb.scale or 1.0
              local baseX5 = math.floor((p5.x or 0) + offX + (mb.offsetX or 0) + 0.5)
              local baseY5 = math.floor((p5.y or 0) + offY + oy + (mb.offsetY or 0) + ropeOscY(idx5) + 0.5)
              local iwDark5 = idataMainDark:getWidth()
              local drawX5 = baseX5
              if mb.alignCenterX then
                drawX5 = math.floor(baseX5 - (iwDark5 * sMB) * 0.5 + 0.5)
              end
              local lx5 = (vx - drawX5) / math.max(0.0001, sMB)
              local ly5 = (vy - baseY5) / math.max(0.0001, sMB)
              local iw5, ih5 = idataMainDark:getDimensions()
              if lx5 >= 0 and ly5 >= 0 and lx5 < iw5 and ly5 < ih5 then
                local _, _, _, a5 = idataMainDark:getPixel(math.floor(lx5), math.floor(ly5))
                hovered5 = (a5 or 0) > 0.05
              end
            end
            local modalActive = (ui and ui._restartConfirm and ui._restartConfirm.active) == true
            local isMainMenuAction = modalActive and (ui._restartConfirm.action == 'mainmenu')
            st.toMainHovered = hovered5 or isMainMenuAction
            if idx5 then
              local cur5 = st.buttonRopeDrop[idx5] or 0
              local target5 = (hovered5 or isMainMenuAction) and
                  math.max(0, math.floor(((mb and mb.hoverDropPx) or 6) + 0.5)) or 0
              local rate5 = (target5 > cur5) and 18 or 16
              st.buttonRopeDrop[idx5] = cur5 + (target5 - cur5) * math.min(1, rate5 * (dt or 0))
            end
          end

          do
            if (st.playHovered and not prevPlay)
                or (st.replayHovered and not prevReplay)
                or (st.wikiHovered and not prevWiki)
                or (st.optionHovered and not prevOption)
                or (st.toMainHovered and not prevToMain) then
              playButtonHoverSound()
            end
          end
          -- Decay all other rope drops toward 0
          for k, v0 in pairs(st.buttonRopeDrop) do
            if not ((idx1 and k == idx1) or (idx2 and k == idx2) or (idx3 and k == idx3) or (idx4 and k == idx4) or (idx5 and k == idx5)) then
              local nv = v0 + (0 - v0) * math.min(1, 16 * (dt or 0))
              if math.abs(nv) < 0.01 then nv = 0 end
              st.buttonRopeDrop[k] = nv
            end
          end
        else
          -- If unavailable, clear hover and drops
          st.playHovered = false
          st.replayHovered = false
          st.wikiHovered = false
          st.optionHovered = false
          st.toMainHovered = false
        end
      end
      -- Also update the restart confirm modal while overlay is open
      do
        local m = ui and ui._restartConfirm
        if m and m.active then
          local rc = (ui and ui.restartConfirm) or {}
          local spring = rc.spring or {}
          local k = spring.k or 90
          local d = spring.damping or 12
          local maxV = spring.maxVel or 2000
          local y = m.y or (ui.virtual.H)
          local v = m.v or 0
          local target = m.targetY or 0
          local a2 = (target - y) * k - d * v
          v = v + a2 * (dt or 0)
          if v > maxV then v = maxV elseif v < -maxV then v = -maxV end
          y = y + v * (dt or 0)
          -- If leaving and it has moved off-screen, deactivate immediately to avoid swallowing clicks
          if m.leaving then
            local H = (ui and ui.virtual and ui.virtual.H) or 720
            if y >= (H - 1) then
              m.active = false
            end
          end
          if math.abs(v) < 0.02 and math.abs(target - y) < 0.5 then
            y, v = target, 0
            -- If leaving and we've reached bottom, deactivate the modal
            if m.leaving then
              -- Consider anything at or below the target as settled
              m.active = false
            end
          end
          m.y, m.v = y, v
          -- Underline animation state update (hover grow / retract)
          local hu = rc.hoverUnderline
          if hu and hu.enabled ~= false and (not m.leaving) then
            -- Ensure progress fields exist
            m.ulYesProg  = m.ulYesProg or 0
            m.ulNoProg   = m.ulNoProg or 0
            -- We need rects to evaluate hover; rects are set in draw phase previous frame
            local mx, my = love.mouse.getPosition()
            local vx     = (mx - screenOffsetX) / screenScale
            local vy     = (my - screenOffsetY) / screenScale
            local function over(r)
              return r and vx >= r.x and vx <= r.x + r.w and vy >= r.y and vy <= r.y + r.h
            end
            local hoverYes   = over(m.rectYes)
            local hoverNo    = over(m.rectNo)
            local drawDur    = math.max(hu.drawDurSec or 0.15, 0.001)
            local retractDur = math.max(hu.retractDurSec or 0.10, 0.001)
            local growRate   = (dt or 0) / drawDur
            local shrinkRate = (dt or 0) / retractDur
            if hoverYes then
              m.ulYesProg = m.ulYesProg + growRate
            else
              m.ulYesProg = m.ulYesProg - shrinkRate
            end
            if hoverNo then
              m.ulNoProg = m.ulNoProg + growRate
            else
              m.ulNoProg = m.ulNoProg - shrinkRate
            end
            if m.ulYesProg < 0 then m.ulYesProg = 0 elseif m.ulYesProg > 1 then m.ulYesProg = 1 end
            if m.ulNoProg < 0 then m.ulNoProg = 0 elseif m.ulNoProg > 1 then m.ulNoProg = 1 end
          end
        end
      end
      return
    end
  end
  -- Pause all background/game updates while the core selection modal is active
  local modalActive = ui and ui._coreSelect and ui._coreSelect.active
  if modalActive then
    -- Update mouse position only (custom cursor tracking), but clear hover so units don't highlight
    local mx, my = love.mouse.getPosition()
    local vx = (mx - screenOffsetX) / screenScale
    local vy = (my - screenOffsetY) / screenScale
    if tooltip then
      tooltip.mouseX, tooltip.mouseY = vx, vy
      tooltip.candidate = nil
      tooltip.target = nil
      tooltip.fade = 0
      tooltip.state = 'IDLE'
    end
    return
  end
  do
    local pendingCountdownModal = scrollIntroAnim and scrollIntroAnim.countdownModalPending
    local spinActive = slot and slot.spin and slot.spin.active
    local seqActive = slot and slot.result and slot.result.winSeq and slot.result.winSeq.active
    local preSpinSeqActive = ui and ui._preSpinSeq and ui._preSpinSeq.active
    local blocked = (battlefield and (battlefield.mode == 'battle' or battlefield.gameOver or battlefield.classSelect))
        or (ui and ui.pauseOverlayState and ui.pauseOverlayState.active)
    if pendingCountdownModal and (not spinActive) and (not seqActive) and (not preSpinSeqActive) and (not blocked) then
      if openCoreSelectModal({ fromCountdown = true }) then
        scrollIntroAnim.countdownModalPending = false
        scrollIntroAnim.countdownModalTriggered = true
      end
    end
  end
  -- Accumulate session play time only when not paused and no modal is open
  do
    -- Stop updating play time if game over
    if not (battlefield and battlefield.gameOver) then
      sessionPlayTimeSec = (sessionPlayTimeSec or 0) + (dt or 0)
      if ui then ui.sessionPlayTimeSec = sessionPlayTimeSec end
    end
  end
  -- Over-cap blink trigger: active when unit count exceeds configured max
  do
    local cfgBlink = ui and ui.slotBlink
    local enabled = (cfgBlink and cfgBlink.enabled) ~= false -- default ON
    local maxv = 5 + (upgradeScene.getMaxUnitBonus and upgradeScene.getMaxUnitBonus() or 0)

    -- Use owned roster count for over-cap detection; do not drop on battle deaths
    local count = 0
    if battlefield then
      count = (battlefield.getOwnedUnitCount and battlefield:getOwnedUnitCount()) or 0
    end
    slotOverBlink.enabled = enabled
    slotOverBlink.speedHz = (cfgBlink and cfgBlink.speedHz) or slotOverBlink.speedHz or 2.2
    slotOverBlink.minAlpha = (cfgBlink and cfgBlink.minAlpha) or slotOverBlink.minAlpha or 0.20
    slotOverBlink.maxAlpha = (cfgBlink and cfgBlink.maxAlpha) or slotOverBlink.maxAlpha or 0.65
    -- Determine tint color (config override -> ui.maxUnit.overColor -> hardcoded fallback)
    slotOverBlink.color = (cfgBlink and cfgBlink.color)
        or (ui and ui.maxUnit and ui.maxUnit.overColor)
        or { 1.0, 0.4196078431, 0.3686274510, 1.0 }

    local wasOver = slotOverBlink.active
    slotOverBlink.active = enabled and (count > maxv)

    if slotOverBlink.active then
      slotOverBlink.t = (slotOverBlink.t or 0) + (dt or 0)
      -- Auto-activate absorb mode if machine "breaks" (goes over-cap)
      if not wasOver and battlefield and not battlefield.absorbMode
          and not (Tutorial and Tutorial.isSlotStep and Tutorial.isSlotStep()) then
        battlefield.absorbMode = true
        if firemanSetAnim then firemanSetAnim('on') end
      end
    else
      -- Reset timer so phase starts cleanly next activation
      slotOverBlink.t = 0
    end
  end
  -- Over-cap shake: when unit count exceeds max, make the slot machine vibrate continuously
  do
    local cfgBlink = ui and ui.slotBlink
    local s = cfgBlink and cfgBlink.shake
    local wantShake = (slotOverBlink and slotOverBlink.active) and s and (s.enabled ~= false)
    if wantShake then
      -- Enable persistent jitter with configured parameters; no decay while active
      slotBgJitter.active = true
      slotBgJitter.persistent = true
      if s.ampPx then slotBgJitter.ampPx = s.ampPx end
      if s.freq then slotBgJitter.freq = s.freq end
      if s.axis then slotBgJitter.axis = s.axis end
      -- Do not reset t here; keep phase continuous
    else
      -- If we were in persistent mode due to over-cap, stop and clear offsets
      if slotBgJitter and slotBgJitter.persistent then
        slotBgJitter.persistent = false
        slotBgJitter.active = false
        slotBgJitter.t = 0
        slotBgJitter.x = 0; slotBgJitter.y = 0
      end
    end
  end
  -- Update scroll intro animation slide-in (waits for slot drop, then slides down)
  if scrollIntroAnim then
    -- Count-up animation after core selection (0 → target, then stamp)
    local ca = scrollIntroAnim.countupAnim
    if ca then
      if ca.current < ca.target then
        ca.tickT = (ca.tickT or 0) + dt
        if ca.tickT >= (ca.tickInterval or 0.055) then
          ca.tickT = ca.tickT - (ca.tickInterval or 0.055)
          ca.current = ca.current + 1
          scrollIntroAnim.spinCountdown = ca.current
          scrollIntroAnim.tickImpactT = love.timer.getTime()  -- sharp tick impact per number
          if ca.current >= ca.target then
            -- Trigger stamp effect
            ca.stampT = love.timer.getTime()
          end
        end
      end
    end
    if scrollIntroAnim.slideState == 'wait' then
      -- Start sliding in once the slot machine drop is past halfway (no need to wait for full settle)
      local dropProgress = 0
      if slotBgAnim then
        if slotBgAnim.state == 'done' then
          dropProgress = 1
        elseif slotBgAnim.state == 'bounce' then
          dropProgress = 1
        elseif slotBgAnim.state == 'drop' then
          dropProgress = math.min(1, slotBgAnim.t / math.max(0.001, slotBgAnim.dropDur or 0.55))
        end
      end
      if dropProgress >= 0.5 then
        local cfg = ui and ui.scrollIntroAnim
        scrollIntroAnim.slideState = 'slide'
        scrollIntroAnim.slideT = 0
        scrollIntroAnim.slideY = (cfg and cfg.slideFromY) or -50
      end
    elseif scrollIntroAnim.slideState == 'slide' then
      scrollIntroAnim.slideT = (scrollIntroAnim.slideT or 0) + (dt or 0)
      local cfg = ui and ui.scrollIntroAnim
      local slideDur = (cfg and cfg.slideDur) or 0.38
      local fromY = (cfg and cfg.slideFromY) or -50
      local u = math.min(1, scrollIntroAnim.slideT / math.max(0.001, slideDur))
      local e = 1 - (1 - u) * (1 - u) * (1 - u) -- easeOutCubic
      scrollIntroAnim.slideY = math.floor(fromY * (1 - e) + 0.5)
      if u >= 1 then
        scrollIntroAnim.slideState = 'done'
        scrollIntroAnim.slideY = 0
        -- Slide finished: now kick off frame animation
        scrollIntroAnim.active = true
        scrollIntroAnim.t = 0
        scrollIntroAnim.frame = 0
        scrollIntroAnim.done = false
      end
    end
  end
  -- Update scroll intro animation frame (only runs after slide is complete)
  if scrollIntroAnim and scrollIntroAnim.active and not scrollIntroAnim.done then
    scrollIntroAnim.t = scrollIntroAnim.t + (dt or 0)
    local animData = loadedAssets and loadedAssets.ui and loadedAssets.ui.scrollIntroAnim
    local frameCount = (animData and animData.frameCount) or 1
    local fps = scrollIntroAnim.fps or 8
    local newFrame = math.floor(scrollIntroAnim.t * fps)
    if newFrame >= frameCount then
      scrollIntroAnim.frame = frameCount - 1
      scrollIntroAnim.done = true
      scrollIntroAnim.active = false
    else
      scrollIntroAnim.frame = newFrame
    end
  end
  -- Update intro animation for slot background and sticky grid offset
  if slotBgAnim and slotBgAnim.state ~= 'done' then
    slotBgAnim.t = slotBgAnim.t + dt
    if slotBgAnim._dropSfxPending then
      slotBgAnim._dropSfxT = (slotBgAnim._dropSfxT or 0) + dt
      if (slotBgAnim._dropSfxT or 0) >= (slotBgAnim._dropSfxDelay or 0.08) then
        if slotBgAnim._playDropSfx then slotBgAnim._playDropSfx() end
        slotBgAnim._dropSfxPending = false
        slotBgAnim._dropSfxPlayed = true
      end
    end
    if slotBgAnim.state == 'drop' then
      local u = math.min(1, slotBgAnim.t / (slotBgAnim.dropDur or 0.55))
      -- easeOutCubic
      local e = 1 - (1 - u) * (1 - u) * (1 - u)
      slotBgAnim.y = -ui.virtual.H * (1 - e)
      if u >= 1 then
        slotBgAnim.state = 'bounce'
        slotBgAnim.t = 0
      end
    elseif slotBgAnim.state == 'bounce' then
      local u = math.min(1, slotBgAnim.t / (slotBgAnim.bounceDur or 0.18))
      -- easeOutQuad from 0 -> settleY (negative)
      local e = 1 - (1 - u) * (1 - u)
      local sy = slotBgAnim.settleY or -6
      slotBgAnim.y = 0 + (sy - 0) * e
      if u >= 1 then
        slotBgAnim.state = 'done'
        slotBgAnim.t = 0
      end
    end
  end
  -- After slot drop completes, animate core background rising from bottom
  do
    if coreBgAnim then
      if coreBgAnim.state == 'wait' then
        if slotBgAnim then
          local startPhase = (ui and ui.coreBackground and ui.coreBackground.startPhase) or 'done'
          local startU = (ui and ui.coreBackground and ui.coreBackground.startU) or 0.0
          local shouldStart = false
          if startPhase == 'bounce' and slotBgAnim.state == 'bounce' then
            local dur = slotBgAnim.bounceDur or 0.24
            local u = (dur > 0) and math.min(1, (slotBgAnim.t or 0) / dur) or 1
            shouldStart = u >= startU
          elseif startPhase == 'drop' and slotBgAnim.state == 'drop' then
            local dur = slotBgAnim.dropDur or 0.85
            local u = (dur > 0) and math.min(1, (slotBgAnim.t or 0) / dur) or 1
            shouldStart = u >= startU
          elseif startPhase == 'done' then
            shouldStart = slotBgAnim.state == 'done'
          else
            -- Fallback to starting when done if unknown phase specified
            shouldStart = slotBgAnim.state == 'done'
          end
          if shouldStart then
            coreBgAnim.state = 'rise'
            coreBgAnim.t = 0
            coreBgAnim.y = ui.virtual.H
          end
        end
      elseif coreBgAnim.state == 'rise' then
        coreBgAnim.t = (coreBgAnim.t or 0) + (dt or 0)
        local u = math.min(1, (coreBgAnim.t or 0) / math.max(0.001, coreBgAnim.riseDur or 0.45))
        local e = 1 - (1 - u) * (1 - u) * (1 - u) -- easeOutCubic
        coreBgAnim.y = ui.virtual.H * (1 - e)
        if u >= 1 then
          coreBgAnim.state = 'done'
          coreBgAnim.t = 0
          coreBgAnim.y = 0
        end
      end
    end
  end
  -- Core number overlay slide-in after core background appears
  do
    if coreNumAnim then
      if coreNumAnim.state == 'wait' then
        local cond = coreNumAnim.startAfter or 'rise'
        local ready = false
        if cond == 'rise' then
          ready = (coreBgAnim and coreBgAnim.state == 'rise')
        elseif cond == 'done' then
          ready = (coreBgAnim and coreBgAnim.state == 'done')
        else
          ready = (coreBgAnim and coreBgAnim.state ~= 'wait')
        end
        if ready then
          coreNumAnim.t = (coreNumAnim.t or 0) + (dt or 0)
          if (coreNumAnim.t or 0) >= (coreNumAnim.startDelay or 0) then
            coreNumAnim.state = 'slide'
            coreNumAnim.t = 0
            -- ensure starting X offset set
            coreNumAnim.x = coreNumAnim.fromX or (-ui.virtual.W)
          end
        end
      elseif coreNumAnim.state == 'slide' then
        coreNumAnim.t = (coreNumAnim.t or 0) + (dt or 0)
        local dur = math.max(0.001, coreNumAnim.slideDur or 0.45)
        local u = math.min(1, (coreNumAnim.t or 0) / dur)
        local e = 1 - (1 - u) * (1 - u) * (1 - u) -- easeOutCubic
        local from = coreNumAnim.fromX or (-ui.virtual.W)
        coreNumAnim.x = math.floor(from + (0 - from) * e + 0.5)
        if u >= 1 then
          coreNumAnim.state = 'done'
          coreNumAnim.t = 0
          coreNumAnim.x = 0
        end
      end
    end
  end
  -- Update purchased item panel drop animations (per-item)
  do
    local drops = ui and ui._itemPanelDrop
    if drops then
      local consumeDoneKeys = {}
      for key, st in pairs(drops) do
        if st then
          local dur = math.max(0.001, st.dur or 0.35)
          if (st.t or 0) < dur then
            st.t = (st.t or 0) + (dt or 0)
            if st.t > dur then st.t = dur end
          end
          if (st.t or 0) >= dur then
            if st.consumeOnDone then
              consumeDoneKeys[#consumeDoneKeys + 1] = key
            end
            drops[key] = nil
          end
        end
      end
      if #consumeDoneKeys > 0 and ui and ui._itemPurchased then
        local list = ui._itemPurchased
        local keyArr = ui._itemPurchasedKeys
        for _, rkey in ipairs(consumeDoneKeys) do
          local ridx = nil
          if keyArr then
            for i, k in ipairs(keyArr) do
              if k == rkey then
                ridx = i
                break
              end
            end
          end
          if (not ridx) and type(rkey) == 'table' then
            for i, d in ipairs(list) do
              if d == rkey then
                ridx = i
                break
              end
            end
          end
          if ridx then
            local removedDef = list[ridx]
            table.remove(list, ridx)
            if keyArr then table.remove(keyArr, ridx) end
            if ui._itemHoverDef == removedDef then ui._itemHoverDef = nil end
            if ui._itemHoverDefLast == removedDef then ui._itemHoverDefLast = nil end
            do
              local cds = ui._itemPanelCooldown
              if cds then
                cds[rkey] = nil
                cds[removedDef] = nil
              end
              local pops = ui._itemPanelClickPop
              if pops then
                pops[rkey] = nil
                pops[removedDef] = nil
              end
              local hov = ui._itemPanelHover
              if hov then
                hov[rkey] = nil
                hov[removedDef] = nil
              end
              local rip = ui._itemPanelShapeRipple
              if rip then rip[rkey] = nil end
            end
          end
        end
      end
    end
  end
  -- Update item panel cooldown timers (per-item)
  -- 요청: 전투 시가 아닐 때는 쿨타임이 멈추도록 함.
  do
    local cds = ui and ui._itemPanelCooldown
    if cds and battlefield and battlefield.mode == 'battle' then
      for def, st in pairs(cds) do
        if st and (not st.done) then
          st.t = (st.t or 0) + (dt or 0)
          if st.t >= (st.dur or 0) then
            st.t = st.dur or st.t
            st.done = true
          end
        end
      end
    end
  end
  -- Update purchased item panel click-pop animations (per-item)
  do
    local pops = ui and ui._itemPanelClickPop
    if pops then
      for def, st in pairs(pops) do
        if st and st.phase and st.phase ~= 'done' then
          st.t = (st.t or 0) + (dt or 0)
          local pc = (ui and ui.itemInventory and ui.itemInventory.panel) or {}
          local cp = pc.clickPop or {}
          local upDur = math.max(0.001, st.upDurSec or cp.upDurSec or 0.08)
          local dnDur = math.max(0.001, st.downDurSec or cp.downDurSec or 0.12)
          local upPx = st.upPx or cp.upPx or 14
          if st.phase == 'press' then
            local dur = math.max(0.001, st.pressDurSec or 0.10)
            local u = math.min(1, (st.t or 0) / dur)
            local e = u * u * (3 - 2 * u)
            st.offsetY = (st.pressPx or 5) * e
            if u >= 1 then
              st.phase = 'rebound'; st.t = 0
            end
          elseif st.phase == 'rebound' then
            local dur = math.max(0.001, st.reboundDurSec or 0.12)
            local u = math.min(1, (st.t or 0) / dur)
            local e = 1 - (1 - u) * (1 - u) * (1 - u)
            local fromY = st.pressPx or 5
            local toY = -(st.reboundPx or 4)
            st.offsetY = fromY + (toY - fromY) * e
            if u >= 1 then
              st.phase = 'settle'; st.t = 0
            end
          elseif st.phase == 'settle' then
            local dur = math.max(0.001, st.settleDurSec or 0.18)
            local u = math.min(1, (st.t or 0) / dur)
            local e = 1 - (1 - u) * (1 - u) * (1 - u)
            st.offsetY = -(st.reboundPx or 4) * (1 - e)
            if u >= 1 then
              st.phase = 'done'; st.t = 0; st.offsetY = 0
            end
          elseif st.phase == 'wait' then
            local waitSec = math.max(0, st.waitSec or 0.08)
            st.offsetY = 0
            if (st.t or 0) >= waitSec then
              st.phase = 'up'
              st.t = 0
            end
          elseif st.phase == 'up' then
            local u = math.min(1, (st.t or 0) / upDur)
            local e = 1 - (1 - u) * (1 - u) * (1 - u) -- easeOutCubic
            st.offsetY = -upPx * e
            if u >= 1 then
              st.phase = 'down'; st.t = 0
            end
          elseif st.phase == 'down' then
            local u = math.min(1, (st.t or 0) / dnDur)
            local e = 1 - (1 - u) * (1 - u) * (1 - u) -- easeOutCubic back to 0
            st.offsetY = -upPx * (1 - e)
            if u >= 1 then
              st.phase = 'done'; st.t = 0; st.offsetY = 0
            end
          end
        end
      end
    end
  end
  -- Update water ripple timers (panel press feedback)
  do
    local rip = ui and ui._itemPanelRipple
    if rip then
      for key, st in pairs(rip) do
        if st and not st.done then
          st.t = (st.t or 0) + (dt or 0)
          if st.t >= (st.dur or 0.6) then
            st.t = st.dur or st.t
            st.done = true
          end
        end
      end
    end
  end
  -- Update panel-shaped ripple timers
  do
    local rip = ui and ui._itemPanelShapeRipple
    if rip then
      for key, st in pairs(rip) do
        if st then
          st.t = (st.t or 0) + (dt or 0)
        end
      end
    end
  end
  -- If battle start auto-disabled absorb mode while it was ON, play the OFF animation once
  if battlefield and battlefield._requestAbsorbOffAnim then
    firemanSetAnim('off')
    battlefield._requestAbsorbOffAnim = nil
    -- Clear any absorb prediction UI when turning off
    if ui and ui.tooltip then
      local tt = ui.tooltip
      tt._predActive = false; tt._predSrcSym = nil; tt._predTarget = nil; tt._predTargetSym = nil
      tt.state = 'IDLE'; tt.target = nil; tt.fade = 0
    end
  end
  -- Propagate sticky offset to slot grid so symbols stay attached to slotbackground
  if ui and ui.slot then
    -- Compute subtle shake when spinning
    local target = (slot and slot.spin and slot.spin.active) and 1 or 0
    -- Smooth amplitude toward target
    local k = 6 -- lower responsiveness for heavier inertia
    spinShake.amp = spinShake.amp + (target - spinShake.amp) * math.min(1, k * (dt or 0))
    -- Advance phase continuously
    spinShake.t = (spinShake.t or 0) + (dt or 0)
    -- Configurable max amplitude (in screen pixels), blended sin for natural feel
    local cfgShake = (ui.slot and ui.slot.spinShake) or {}
    local baseAmpPx = cfgShake.ampPx or 2
    local maxPx = math.max(1, math.floor(baseAmpPx * ui.scale + 0.2))
    local ampPx = math.floor(maxPx * spinShake.amp + 0.5)
    local dx, dy = 0, 0
    if ampPx > 0 then
      local t = spinShake.t
      -- Vertical-only gentle tremor (keep X fixed), configurable blend of two sines
      local mixA = cfgShake.mixA or 0.7
      local fA = cfgShake.freqA or 2.1
      local fB = cfgShake.freqB or 3.0
      local pB = cfgShake.phaseB or 0.8
      local yw = mixA * math.sin(2 * math.pi * fA * t) + (1 - mixA) * math.sin(2 * math.pi * fB * t + pB)
      dy = math.floor(ampPx * yw + 0.5)
    end
    -- One-shot press shake: additive quick-decay vertical jitter
    local pressDY = 0
    if spinPressShake and spinPressShake.active then
      spinPressShake.t = (spinPressShake.t or 0) + (dt or 0)
      local u = math.max(0, math.min(1, (spinPressShake.t or 0) / math.max(0.001, spinPressShake.dur or 0.18)))
      -- Heavier feel: quadratic ease-out retains early energy longer
      local env = (1 - u) * (1 - u)
      local amp = (spinPressShake.ampPx or 3) * env
      -- Lower freq for weightier press
      local f = spinPressShake.freq or 8
      local osc = math.sin(2 * math.pi * f * (spinPressShake.t or 0))
      -- Slight downward bias to feel like a press/settle rather than buzzy jitter
      local bias = amp * 0.50
      pressDY = math.floor(amp * osc - bias + 0.5)
      spinPressShake.y = pressDY
      if (spinPressShake.t or 0) >= (spinPressShake.dur or 0.18) then
        spinPressShake.active = false
        spinPressShake.t = 0
        spinPressShake.y = 0
      end
    else
      spinPressShake.y = 0
    end
    -- Short horizontal refusal shake when the player cannot afford a spin.
    local denyDX = 0
    if spinGoldDenyFX and spinGoldDenyFX.active then
      spinGoldDenyFX.t = (spinGoldDenyFX.t or 0) + (dt or 0)
      local denyDur = math.max(0.001, spinGoldDenyFX.dur or 0.34)
      local denyU = math.max(0, math.min(1, spinGoldDenyFX.t / denyDur))
      local denyEnv = (1 - denyU) * (1 - denyU)
      local denyWave = math.sin(2 * math.pi * (spinGoldDenyFX.freq or 19) * spinGoldDenyFX.t)
      denyDX = math.floor((spinGoldDenyFX.ampPx or 3) * denyEnv * denyWave + 0.5)
      spinGoldDenyFX.x = denyDX
      if spinGoldDenyFX.t >= denyDur then
        spinGoldDenyFX.active = false
        spinGoldDenyFX.t = 0
        spinGoldDenyFX.x = 0
        denyDX = 0
      end
    elseif spinGoldDenyFX then
      spinGoldDenyFX.x = 0
    end
    -- Normal spin motion stays vertical; refusal feedback supplies the brief X motion.
    spinShake.x, spinShake.y = denyDX, dy
    if slotSway then slotSway.x = 0 end
    -- Apply to grid offsets so grid sticks to slot background motion (no X sway)
    ui.slot.bgAnimX = 0
    -- IMPORTANT: Press-shake should move only the slot background art, not the grid/symbols
    ui.slot.bgAnimY = math.floor((slotBgAnim and slotBgAnim.y or 0) + dy + 0.5)
    -- Update heart overlay animation: starts after slot drop/bounce is done
    if heartDropAnim then
      if heartDropAnim.state == 'wait' then
        if slotBgAnim and slotBgAnim.state == 'done' then
          -- Match timings and settle offset to slot machine
          heartDropAnim.dropDur = slotBgAnim.dropDur or heartDropAnim.dropDur
          heartDropAnim.bounceDur = slotBgAnim.bounceDur or heartDropAnim.bounceDur
          heartDropAnim.settleY = slotBgAnim.settleY or heartDropAnim.settleY
          heartDropAnim.state = 'drop'
          heartDropAnim.t = 0
          heartDropAnim.y = -ui.virtual.H
        end
      elseif heartDropAnim.state == 'drop' then
        heartDropAnim.t = heartDropAnim.t + (dt or 0)
        local u = math.min(1, heartDropAnim.t / (heartDropAnim.dropDur or 0.85))
        local e = 1 - (1 - u) * (1 - u) * (1 - u) -- easeOutCubic
        heartDropAnim.y = -ui.virtual.H * (1 - e)
        if u >= 1 then
          heartDropAnim.state = 'bounce'
          heartDropAnim.t = 0
        end
      elseif heartDropAnim.state == 'bounce' then
        heartDropAnim.t = heartDropAnim.t + (dt or 0)
        local u = math.min(1, heartDropAnim.t / (heartDropAnim.bounceDur or 0.18))
        local e = 1 - (1 - u) * (1 - u)       -- easeOutQuad
        local sy = heartDropAnim.settleY or 0 -- settle at 0 (no offset)
        heartDropAnim.y = 0 + (sy - 0) * e
        if u >= 1 then
          heartDropAnim.state = 'done'
          heartDropAnim.t = 0
        end
      end
      -- Compute subtle idle bobbing only after intro finishes
      if heartDropAnim.state == 'done' then
        heartIdleT = (heartIdleT or 0) + (dt or 0)
      end
      local oyBob = 0
      do
        local cfg = ui and ui.heartIdle or { ampPx = 2, freq = 0.6 }
        if heartDropAnim.state == 'done' then
          local amp = math.max(0, (cfg.ampPx or 2))
          local f = cfg.freq or 0.6
          if amp > 0 and f > 0 then
            oyBob = math.sin(2 * math.pi * f * (heartIdleT or 0)) * amp
          end
        end
      end
      -- Expose heart Y to renderer (no slot spin shake; add idle bob when settled), keep fractional for smoothness
      ui.slot.heartAnimY = (heartDropAnim.y or 0) + oyBob
    end
  end
  slot:update(dt)
  if slot and slot.spin and not slot.spin.active then
    stopRollingSound()
  end

  -- Stone activation overlay: advance timer and manage phases
  do
    local sa = ui and ui._stoneActivated
    if sa and sa.active then
      sa.t = (sa.t or 0) + (dt or 0)

      -- If pause overlay is open, fade out the stone grey-out only AFTER the pause window
      -- is fully open (prevents the grey-out from feeling attached to the moving window).
      do
        local st = ui and ui.pauseOverlayState
        local cfg = ui and ui.pauseOverlay or {}
        local hiddenY = (cfg and cfg.hiddenY) or -((ui and ui.virtual and ui.virtual.H) or 128)
        local visibleY = (cfg and cfg.visibleY) or 0
        local y = (st and st.y) or hiddenY
        local snapEps = (cfg and cfg.snapEps) or 0.5
        local fullyOpen = (st and st.active) and (math.abs((y or 0) - (visibleY or 0)) <= snapEps)
        sa._pauseReleaseDur = sa._pauseReleaseDur or 0.45
        if fullyOpen then
          sa._pauseReleaseT = math.min(sa._pauseReleaseDur, (sa._pauseReleaseT or 0) + (dt or 0))
        else
          sa._pauseReleaseT = 0
        end
      end

      if sa.phase == 'fadein' then
        if sa.t >= (sa.fadeInDur or 0.5) then
          sa.phase = 'active'
          sa.t = 0
        end
      elseif sa.phase == 'active' then
        -- Waiting for player to spin; track if spin starts
        if slot and slot.spin and slot.spin.active then
          sa.phase = 'spinning'
        end
      elseif sa.phase == 'spinning' then
        -- Wait for spin to finish; onSpinEnd callback handles transition to fadeout
      elseif sa.phase == 'fadeout' then
        if sa.t >= (sa.fadeOutDur or 0.4) then
          -- Restore original unit grade probabilities
          if sa._origProbs then
            local constants = require('src.data.constants')
            if constants and constants.unitGrades and constants.unitGrades.probabilities then
              for k, v in pairs(sa._origProbs) do
                constants.unitGrades.probabilities[k] = v
              end
            end
          end
          -- Done: consume the stone panel (reverse-drop out and remove)
          local key = sa.panelKey
          local def = sa.def
          local pc2 = sa.panelConfig or {}
          -- Activate stone item effect
          do
            local ok, Item = pcall(require, 'src.game.item')
            if ok and Item and type(Item.activate) == 'function' then
              Item.activate(def, battlefield, ui)
            end
          end
          -- Start reverse-drop animation to consume
          ui._itemPanelDrop = ui._itemPanelDrop or {}
          local startOff = (pc2.dropStartOffsetPx ~= nil) and pc2.dropStartOffsetPx or -((pc2.dropOffsetPx or 16))
          local endOff = (pc2.dropEndOffsetPx ~= nil) and pc2.dropEndOffsetPx or 0
          ui._itemPanelDrop[key] = {
            t = 0,
            dur = (pc2.dropDur or 0.35),
            start = endOff,
            finish = startOff,
            consumeOnDone = true,
          }
          ui._stoneActivated = nil
          stopStoneSlotModSound()
        end
      end
    end
  end

  -- Also defer if stone activation overlay is active.
  do
    if pendingBattle and pendingBattle.deferStart then
      local spinActive = slot and slot.spin and slot.spin.active
      local seqActive = slot and slot.result and slot.result.winSeq and slot.result.winSeq.active
      local stoneActive = (ui and ui._stoneActivated and ui._stoneActivated.active) or false
      if (not spinActive) and (not seqActive) and (not stoneActive) then
        if not battlefield.gameOver then
          local L = computeLayout()
          if L and L.right then
            if ui then ui._coreSelectOffersCache = nil end
            beginBattleWithInterest(L.right)
            phase = 'battle'
          else
            if ui then ui._coreSelectOffersCache = nil end
            beginBattleWithInterest({ x = 0, y = 0, w = ui.virtual.W, h = ui.virtual.H })
            phase = 'battle'
          end
        end
        if waveTimer then
          waveTimer.t = 0
          waveTimer.state = 'countdown'
          waveTimer.fadeT = 0
          waveTimer.appearT = 0
          waveTimer.manualStart = false
        end
        pendingBattle.deferStart = false
      end
    end
  end

  -- Nudge button render state (cached for love.draw to avoid extra upvalues)
  updateNudgeButtonRenderState()

  -- Advance per-line win reveal sequence (if any)
  do
    local r = slot and slot.result
    local seq = r and r.winSeq
    if seq and seq.active and seq.steps and #seq.steps > 0 then
      -- Start step if needed
      if seq.i <= 0 then
        seq.i = 1
        seq.t = 0
        seq.spawnedForStep = false
      end
      local cur = seq.steps[seq.i]
      if cur then
        -- Show only this line
        r.visibleWinningLines = { cur.lineId }
        -- Trigger highlight pulse at step start
        if not r.highlightActive or r.ht == 0 then
          r.highlightActive = true
          r.ht = 0
          r.hd = math.max(0.1, seq.dur or 0.55)
          -- Trigger JACKPOT banner when all base 5 lines (rows+diagonals) are present
          -- and this step is the last reveal among those 5, regardless of extra column wins
          if seq.steps then
            local baseIdxs = {}
            for idx, st in ipairs(seq.steps) do
              if st and st.lineId and st.lineId <= 5 then table.insert(baseIdxs, idx) end
            end
            table.sort(baseIdxs)
            if #baseIdxs == 5 and seq.i == baseIdxs[#baseIdxs] then
              local jbs = ui.jackpotBannerState or {}
              ui.jackpotBannerState = jbs
              if not jbs.active then
                jbs.active = true
                jbs.t = 0
                -- Award 2 정수 on jackpot
                jungsu = (jungsu or 0) + 2
                ui.jungsuBalanceTarget = jungsu
                if questMod and questMod.onEssenceChange then questMod.onEssenceChange(jungsu) end
                addJungsuPopup(2)
                -- Eyeshine: don't reset if already active; sustain through banner duration
                local mon = ui.monster
                if mon and mon.eyesShine and (mon.eyesShine.enabled ~= false) then
                  if not eyesShineFX.active then
                    eyesShineFX.active = true
                    eyesShineFX.t = 0
                    eyesShineFX.pulseT = 0
                  end
                  eyesShineFX.sustainUntilBannerEnd = true
                  eyesShineFX.seenBanner = false
                end
              end
            end
          end
        end
        -- Spawn one unit at the beginning of the step
        if not seq.spawnedForStep and battlefield and cur.sym and (not seq.spawnDelay or (seq.t or 0) >= seq.spawnDelay) then
          -- Jackpot bonus: if base 5 lines are all present and this is the very last step, tag the spawn
          local isJackpot5th = false
          if seq.steps then
            local baseIdxs = {}
            for idx, st in ipairs(seq.steps) do
              if st and st.lineId and st.lineId <= 5 then table.insert(baseIdxs, idx) end
            end
            table.sort(baseIdxs)
            if #baseIdxs == 5 and seq.i == #seq.steps then isJackpot5th = true end
          end
          -- Track spawn announcements created during this step to detect rare units
          local announceStart = 0
          if battlefield.spawnAnnouncements and #battlefield.spawnAnnouncements > 0 then
            announceStart = #battlefield.spawnAnnouncements
          end
          local baseCount = 1
          -- Apply sandboxNextWinGrade regardless of sandboxMode so settings made before F2 still
          -- take effect on the very next spin (sandboxNextWinLines is already one-shot in slot.lua).
          local forceGrade = (slot and slot.sandboxNextWinGrade) or nil
          local forceNonPrism = forceGrade and forceGrade ~= 'prism'
          local function applySandboxGrade(o)
            if not forceGrade then return o end
            o = o or {}
            o.grade = forceGrade
            local displayChance = nil
            if battlefield and battlefield.getSandboxGradeProbabilities then
              local probs = battlefield:getSandboxGradeProbabilities()
              displayChance = probs and probs[forceGrade]
            end
            o.gradeChance = tonumber(displayChance) or nil
            o.sandboxForcedGrade = true
            if forceGrade == 'prism' then o.specialJackpot5th = true end
            return o
          end
          local mul = 1
          if slot and slot._coreSpinMods and tonumber(slot._coreSpinMods.rewardMul or 1) and (slot._coreSpinMods.rewardMul or 1) > 1 then
            mul = math.max(1, math.floor(slot._coreSpinMods.rewardMul))
          end
          local count = baseCount * mul
          -- Build spawn opts: Prosperfang stat buff for this spin, plus jackpot 5th tag when applicable
          local pfMul = (slot and slot._coreSpinMods and tonumber(slot._coreSpinMods.allyStatMul or 1)) or 1
          local opts = nil
          if pfMul and pfMul > 1 then opts = { statBuffMul = pfMul } end
          opts = applySandboxGrade(opts)
          if isJackpot5th and (not forceNonPrism) then
            if opts then opts.specialJackpot5th = true else opts = { specialJackpot5th = true } end
          end
          local tutorialRosterIndex = nil
          local tutorialSpinKind = slot and slot._tutorialSpin or nil
          local tutorialExpectedSym = (tutorialSpinKind == 'warrior' or tutorialSpinKind == 'nudge_setup') and 'W'
              or ((tutorialSpinKind == 'mage_spear' or tutorialSpinKind == 'post_core_spears') and 'S' or 'A')
          local tutorialExpected = (tutorialSpinKind == 'mage_spear' or tutorialSpinKind == 'post_core_spears')
              and cur.sym == 'S' or (cur.sym == tutorialExpectedSym)
          if tutorialSpinKind and tutorialExpected and battlefield.rosterSymbols then
            tutorialRosterIndex = #battlefield.rosterSymbols + 1
          end
          if isJackpot5th and (not forceNonPrism) then
            spawnWithPrism(cur.sym, count, opts or { specialJackpot5th = true })
          else
            spawnWithPrism(cur.sym, count, opts)
          end
          -- Core: Echo Mirror per-unit duplication (10% per unit)
          do
            local ok, Cores = pcall(require, 'src.game.cores')
            if ok and Cores and Cores.getActive then
              local list = Cores.getActive()
              local hasEcho = false
              for _, inst in ipairs(list or {}) do
                if inst and inst.key == 'EchoMirror' then
                  hasEcho = true; break
                end
              end
              if hasEcho then
                local extra = 0
                for i = 1, math.max(0, tonumber(count or 0) or 0) do
                  if love.math.random() < 0.10 then extra = extra + 1 end
                end
                if extra > 0 then
                  local dupOpts = nil
                  local pfMul = (slot and slot._coreSpinMods and tonumber(slot._coreSpinMods.allyStatMul or 1)) or 1
                  if pfMul and pfMul > 1 then dupOpts = { statBuffMul = pfMul } end
                  dupOpts = applySandboxGrade(dupOpts)
                  -- If this is the 5th jackpot reveal, duplicates should also be prism/foil
                  if isJackpot5th and (not forceNonPrism) then
                    dupOpts = dupOpts or {}
                    dupOpts.specialJackpot5th = true
                  end
                  spawnWithPrism(cur.sym, extra, dupOpts)
                  -- UI: trigger a short pulse on Echo Mirror when duplicates occur
                  local now = love.timer.getTime()
                  for _, inst in ipairs(list or {}) do
                    if inst and inst.key == 'EchoMirror' then
                      inst._uiTrigger = true
                      inst._uiPulseT0 = now
                      inst._uiPulseDur = 0.6 -- seconds
                    end
                  end
                end
              end
            end
          end
          -- Core: Chainshroom extra spawn (after 2 consecutive wins)
          do
            local r = slot and slot.result
            if r and r._coreExtraSpawnPending and (not r._coreExtraSpawnConsumed) and r._coreExtraSpawnSym and (r._coreExtraSpawnSym == cur.sym) then
              local opts = nil
              local pfMul = (slot and slot._coreSpinMods and tonumber(slot._coreSpinMods.allyStatMul or 1)) or 1
              if pfMul and pfMul > 1 then opts = { statBuffMul = pfMul } end
              opts = applySandboxGrade(opts)
              -- If this is the 5th jackpot reveal, Chainshroom extra should also be prism/foil
              if isJackpot5th and (not forceNonPrism) then
                opts = opts or {}
                opts.specialJackpot5th = true
              end
              if r._coreExtraSpawnNoAbsorbEssence == true then
                opts = opts or {}
                opts.noAbsorbEssence = true
              end
              spawnWithPrism(cur.sym, 1, opts)
              r._coreExtraSpawnConsumed = true
              -- UI: trigger a short pulse on Chainshroom icon exactly when the extra spawn happens
              local ok, Cores = pcall(require, 'src.game.cores')
              if ok and Cores and Cores.getActive then
                local list = Cores.getActive()
                local now = love.timer.getTime()
                for _, inst in ipairs(list or {}) do
                  if inst and (inst.key == 'Chainshroom' or inst.key == 'EchoLantern' or inst.key == 'ResonantAnvil') then
                    inst._uiPulseT0 = now
                    inst._uiPulseDur = 0.6 -- seconds
                  end
                end
                -- Echo Mirror also applies to this extra unit (10% chance for +1)
                do
                  local hasEcho = false
                  for _, inst in ipairs(list or {}) do
                    if inst and inst.key == 'EchoMirror' then
                      hasEcho = true; break
                    end
                  end
                  if hasEcho and love.math.random() < 0.10 then
                    local dupOpts = nil
                    local pfMul2 = (slot and slot._coreSpinMods and tonumber(slot._coreSpinMods.allyStatMul or 1)) or 1
                    if pfMul2 and pfMul2 > 1 then dupOpts = { statBuffMul = pfMul2 } end
                    dupOpts = applySandboxGrade(dupOpts)
                    -- 5th jackpot reveal: duplicate of Chainshroom extra should also be prism/foil
                    if isJackpot5th and (not forceNonPrism) then
                      dupOpts = dupOpts or {}
                      dupOpts.specialJackpot5th = true
                    end
                    spawnWithPrism(cur.sym, 1, dupOpts)
                    -- Pulse Echo Mirror on success
                    local now2 = love.timer.getTime()
                    for _, inst in ipairs(list or {}) do
                      if inst and inst.key == 'EchoMirror' then
                        inst._uiTrigger = true
                        inst._uiPulseT0 = now2
                        inst._uiPulseDur = 0.6
                      end
                    end
                  end
                end
              end
            end
          end
          -- Record whether any spawned unit this step was advanced/rare/legendary/prism
          local advForStep = false
          local rareForStep = false
          local legendForStep = false
          local prismForStep = false
          if battlefield.spawnAnnouncements and #battlefield.spawnAnnouncements > announceStart then
            for i = announceStart + 1, #battlefield.spawnAnnouncements do
              local ev = battlefield.spawnAnnouncements[i]
              if ev and (ev.grade == 'prism' or ev.specialJackpot5th == true) then
                prismForStep = true
                break
              elseif ev and ev.grade == 'legendary' then
                legendForStep = true
                break
              elseif ev and ev.grade == 'rare' then
                rareForStep = true
              elseif ev and ev.grade == 'advanced' then
                advForStep = true
              end
            end
          end
          seq._advByStep = seq._advByStep or {}
          seq._rareByStep = seq._rareByStep or {}
          seq._legendByStep = seq._legendByStep or {}
          seq._prismByStep = seq._prismByStep or {}
          seq._advByStep[seq.i] = advForStep
          seq._rareByStep[seq.i] = rareForStep
          seq._legendByStep[seq.i] = legendForStep
          seq._prismByStep[seq.i] = prismForStep
          seq.spawnedForStep = true
          if tutorialSpinKind and tutorialExpected and Tutorial and Tutorial.onTutorialWinSpawned then
            local tutLayout = computeLayout and computeLayout() or nil
            local tutorialSequenceDone = Tutorial.onTutorialWinSpawned(ui, tutLayout, tutorialRosterIndex, tutorialSpinKind)
            if tutorialSequenceDone then slot._tutorialSpin = false end
          end
          -- Trigger slot background squash and screen shake (rarity based)
          local cfg = (ui and ui.slot and ui.slot.lineHitSquash) or { amp = 0.06, dur = 0.40, startIndex = 3 }
          local startIndex = math.max(1, tonumber(cfg.startIndex or 3) or 3)
          local hasSpecialGrade = advForStep or rareForStep or legendForStep or prismForStep

          if seq.i >= startIndex or hasSpecialGrade then
            local rarityAmpMul = 1.0
            local rarityDurMul = 1.0

            if prismForStep then
              rarityAmpMul = 2.5
              rarityDurMul = 1.5
            elseif legendForStep then
              rarityAmpMul = 2.0
              rarityDurMul = 1.3
            elseif rareForStep then
              rarityAmpMul = 1.5
              rarityDurMul = 1.2
            elseif advForStep then
              rarityAmpMul = 1.2
              rarityDurMul = 1.1
            end

            slotBgSquash.active = true
            slotBgSquash.t = 0
            slotBgSquash.dur = (cfg.dur or 0.40) * rarityDurMul
            -- Per-line squash strength multiplier
            do
              local mul = 1.0
              if cfg.ampByLine and type(cfg.ampByLine) == 'table' then
                mul = tonumber(cfg.ampByLine[seq.i] or 1.0) or 1.0
              end
              slotBgSquash.amp = (cfg.amp or 0.06) * mul * rarityAmpMul
            end
            -- Synchronized vibration (per-line scaling)
            do
              local sh = cfg.shake or {}
              slotBgJitter.active = true
              slotBgJitter.t = 0
              slotBgJitter.dur = (sh.dur or 0.22) * rarityDurMul
              slotBgJitter.freq = sh.freq or 16
              slotBgJitter.axis = sh.axis or 'xy'
              local mul = 1.0
              if sh.byLine and type(sh.byLine) == 'table' then
                mul = tonumber(sh.byLine[seq.i] or 1.0) or 1.0
              end
              slotBgJitter.ampPx = (sh.ampPx or 2.0) * mul * rarityAmpMul
            end
            -- Whole-screen shake (post-canvas) with per-line multiplier
            do
              local sh2 = cfg.screenShake or {}
              local mul2 = 1.0
              if sh2.byLine and type(sh2.byLine) == 'table' then
                mul2 = tonumber(sh2.byLine[seq.i] or 1.0) or 1.0
              end
              screenLineShake.active = true
              screenLineShake.t = 0
              screenLineShake.dur = (sh2.dur or screenLineShake.dur or 0.16) * rarityDurMul
              screenLineShake.freq = sh2.freq or screenLineShake.freq or 22
              screenLineShake.axis = sh2.axis or screenLineShake.axis or 'xy'
              screenLineShake.ampPx = (sh2.ampPx or screenLineShake.ampPx or 1.2) * mul2 * rarityAmpMul
              screenLineShake.x, screenLineShake.y = 0, 0
            end
          end
        end
        -- Per-line win SFX with rising pitch (1..8)
        if seq._lastWinSfxStep ~= seq.i then
          local paused = ui and ui.pauseOverlayState and ui.pauseOverlayState.active
          local audio = loadedAssets and loadedAssets.audio
          local prismStep = seq._prismByStep and seq._prismByStep[seq.i]
          local legendStep = seq._legendByStep and seq._legendByStep[seq.i]
          local rareStep = seq._rareByStep and seq._rareByStep[seq.i]
          local sfx = (not paused) and audio and (
            (prismStep and (audio.winprism or audio.winlegend or audio.winrare or audio.win))
            or (legendStep and (audio.winlegend or audio.winrare or audio.win))
            or (rareStep and (audio.winrare or audio.win))
            or audio.win
          )
          if sfx then
            local stepIdx = math.max(1, math.min(8, tonumber(seq.i or 1) or 1))
            local pitch = 1.0 + 0.06 * (stepIdx - 1)
            if sfx.setPitch then sfx:setPitch(pitch) end
            if sfx:isPlaying() then sfx:stop() end
            sfx:play()
          end
          if Render2 and Render2.triggerSlotWinEffects and cur then
            local winGrade = 'normal'
            if prismStep then
              winGrade = 'prism'
            elseif legendStep then
              winGrade = 'legendary'
            elseif rareStep then
              winGrade = 'rare'
            elseif seq._advByStep and seq._advByStep[seq.i] then
              winGrade = 'advanced'
            end
            triggerSlotColourFilterFlash(winGrade)
            Render2.triggerSlotWinEffects(ui, lastLayout and lastLayout.grid, cur.lineId, winGrade)
          end
          seq._lastWinSfxStep = seq.i
        end
        -- Advance timer and move to next line when time elapses
        seq.t = seq.t + (dt or 0)
        local dur = math.max(0.1, seq.dur or 0.55)
        if seq.t >= dur then
          seq.i = seq.i + 1
          seq.t = 0
          seq.spawnedForStep = false
          -- reset highlight so next step retriggers pulse
          r.highlightActive = false
          r.ht = 0
        end
      end
      -- End sequence when all steps done
      if seq.i > #seq.steps then
        seq.active = false
        r.visibleWinningLines = nil
        r.highlightActive = false
        r.ht = 0
        -- Trigger JACKPOT banner if all base 5 lines were present (even when extra columns won)
        if seq.steps then
          local basePresent = { false, false, false, false, false }
          for _, st in ipairs(seq.steps) do
            if st and st.lineId and st.lineId >= 1 and st.lineId <= 5 then basePresent[st.lineId] = true end
          end
          local all5 = true
          for i = 1, 5 do
            if not basePresent[i] then
              all5 = false; break
            end
          end
          if all5 then
            ui.jackpotBannerState = ui.jackpotBannerState or {}
            if not ui.jackpotBannerState.active then
              ui.jackpotBannerState.active = true
              ui.jackpotBannerState.t = 0
              -- Award 2 정수 on jackpot (end-of-sequence trigger)
              jungsu = (jungsu or 0) + 2
              ui.jungsuBalanceTarget = jungsu
              if questMod and questMod.onEssenceChange then questMod.onEssenceChange(jungsu) end
              addJungsuPopup(2)
              -- Eyeshine: fallback trigger when sequence ends (no reset if already active)
              if ui and ui.monster and ui.monster.eyesShine and (ui.monster.eyesShine.enabled ~= false) then
                if not eyesShineFX.active then
                  eyesShineFX.active = true
                  eyesShineFX.t = 0
                  eyesShineFX.pulseT = 0
                end
                eyesShineFX.sustainUntilBannerEnd = true
                eyesShineFX.seenBanner = false
              end
            end
          end
        end
        -- If a core scheduled an extra spawn but it wasn't consumed (e.g., symbol didn't match any step),
        -- do a safe fallback: spawn one extra of the first step's symbol immediately
        do
          local r = slot and slot.result
          if r and r._coreExtraSpawnPending and (not r._coreExtraSpawnConsumed) and seq and seq.steps and #seq.steps > 0 then
            local sym = seq.steps[1] and seq.steps[1].sym
            if sym then
              local opts = nil
              local pfMul = (slot and slot._coreSpinMods and tonumber(slot._coreSpinMods.allyStatMul or 1)) or 1
              if pfMul and pfMul > 1 then opts = { statBuffMul = pfMul } end
              if r._coreExtraSpawnNoAbsorbEssence == true then
                opts = opts or {}
                opts.noAbsorbEssence = true
              end
              spawnWithPrism(sym, 1, opts)
              -- Echo Mirror applies to fallback extra spawn as well (10%)
              local ok, Cores = pcall(require, 'src.game.cores')
              if ok and Cores and Cores.getActive then
                local list = Cores.getActive()
                local hasEcho = false
                for _, inst in ipairs(list or {}) do
                  if inst and inst.key == 'EchoMirror' then
                    hasEcho = true; break
                  end
                end
                if hasEcho and love.math.random() < 0.10 then
                  local dupOpts = nil
                  local pfMul2 = (slot and slot._coreSpinMods and tonumber(slot._coreSpinMods.allyStatMul or 1)) or 1
                  if pfMul2 and pfMul2 > 1 then dupOpts = { statBuffMul = pfMul2 } end
                  spawnWithPrism(sym, 1, dupOpts)
                  -- Pulse Echo Mirror on success
                  local now = love.timer.getTime()
                  for _, inst in ipairs(list or {}) do
                    if inst and inst.key == 'EchoMirror' then
                      inst._uiTrigger = true
                      inst._uiPulseT0 = now
                      inst._uiPulseDur = 0.6
                    end
                  end
                end
              end
            end
            r._coreExtraSpawnConsumed = true
          end
        end
        -- Removed: item Stellar Blessing scheduled prism spawn fallback
        -- If there's a deferred battle start waiting (from spin cap or wave timer), start it now
        if pendingBattle and pendingBattle.deferStart then
          if not battlefield.gameOver then
            local L = computeLayout()
            if L and L.right then
              -- New wave starting (deferred): clear cached core offers
              if ui then ui._coreSelectOffersCache = nil end
              beginBattleWithInterest(L.right)
              phase = 'battle'
            else
              if ui then ui._coreSelectOffersCache = nil end
              beginBattleWithInterest({ x = 0, y = 0, w = ui.virtual.W, h = ui.virtual.H })
              phase = 'battle'
            end
          end
          -- reset pending flags and wave timer to countdown
          if waveTimer then
            waveTimer.t = 0
            waveTimer.state = 'countdown'
            waveTimer.fadeT = 0
            waveTimer.appearT = 0
            waveTimer.manualStart = false
          end
          pendingBattle.deferStart = false
        end
      end
    end
  end

  do
    local overlayActive = ui and ui.pauseOverlayState and ui.pauseOverlayState.active
    if overlayActive then
      stopSlotMachineSounds()
    else
      if slot and slot.spin and slot.spin.active then
        playRollingSound()
      end
      if ui and ui._stoneActivated and ui._stoneActivated.active then
        playStoneSlotModSound()
      end
    end
  end
  -- Advance slot background squash animation
  do
    if slotBgSquash and slotBgSquash.active then
      local cfg = (ui and ui.slot and ui.slot.lineHitSquash) or { amp = 0.06, dur = 0.40 }
      local amp = math.max(0, (slotBgSquash.amp or cfg.amp or 0.06))
      slotBgSquash.t = (slotBgSquash.t or 0) + (dt or 0)
      local dur = math.max(0.05, slotBgSquash.dur or cfg.dur or 0.40)
      local u = math.max(0, math.min(1, (slotBgSquash.t or 0) / dur))
      local sx, sy = 1.0, 1.0
      if u < 0.5 then
        -- Vertical squash phase (0..0.5): height reduces then returns to 1 at 0.5
        local p = u * 2                 -- 0..1
        local s = math.sin(math.pi * p) -- 0..1..0
        sy = 1 - amp * s
        sx = 1 + (amp * 0.6) * s
      else
        -- Horizontal squash phase (0.5..1.0): width reduces then returns to 1 at 1.0
        local p = (u - 0.5) * 2         -- 0..1
        local s = math.sin(math.pi * p) -- 0..1..0
        sx = 1 - amp * s
        sy = 1 + (amp * 0.4) * s
      end
      slotBgSquash.sx = sx
      slotBgSquash.sy = sy
      if (slotBgSquash.t or 0) >= dur then
        slotBgSquash.active = false
        slotBgSquash.t = 0
        slotBgSquash.sx = 1.0
        slotBgSquash.sy = 1.0
      end
    else
      slotBgSquash.sx = 1.0
      slotBgSquash.sy = 1.0
    end
  end
  -- Advance slot background jitter (vibration) animation
  do
    if slotBgJitter and slotBgJitter.active then
      slotBgJitter.t = (slotBgJitter.t or 0) + (dt or 0)
      local dur = math.max(0.05, slotBgJitter.dur or 0.22)
      local u = math.max(0, math.min(1, (slotBgJitter.t or 0) / dur))
      -- Envelope: persistent mode (over-cap) disables decay; otherwise ease-out
      local env = (slotBgJitter.persistent and 1) or (1 - u)
      local a = (slotBgJitter.ampPx or 2.0) * env
      local f = slotBgJitter.freq or 16
      local t = slotBgJitter.t or 0
      local ax = slotBgJitter.axis or 'xy'
      local jx, jy = 0, 0
      if ax == 'x' then
        jx = math.floor(a * math.sin(2 * math.pi * f * t) + 0.5)
      elseif ax == 'y' then
        jy = math.floor(a * math.sin(2 * math.pi * f * t) + 0.5)
      else -- 'xy'
        jx = math.floor(a * math.sin(2 * math.pi * f * t) + 0.5)
        jy = math.floor(a * 0.6 * math.sin(2 * math.pi * f * t + math.pi / 2) + 0.5)
      end
      slotBgJitter.x, slotBgJitter.y = jx, jy
      if (not slotBgJitter.persistent) and ((slotBgJitter.t or 0) >= dur) then
        slotBgJitter.active = false
        slotBgJitter.t = 0
        slotBgJitter.x = 0; slotBgJitter.y = 0
      end
    else
      slotBgJitter.x = 0; slotBgJitter.y = 0
    end
  end
  -- Advance whole-screen line-hit shake animation
  do
    if screenLineShake and screenLineShake.active then
      screenLineShake.t = (screenLineShake.t or 0) + (dt or 0)
      local dur = math.max(0.05, screenLineShake.dur or 0.16)
      local u = math.max(0, math.min(1, (screenLineShake.t or 0) / dur))
      local env = 1 - u
      local a = (screenLineShake.ampPx or 1.2) * env
      local f = screenLineShake.freq or 22
      local t = screenLineShake.t or 0
      local ax = screenLineShake.axis or 'xy'
      local jx, jy = 0, 0
      if ax == 'x' then
        jx = math.floor(a * math.sin(2 * math.pi * f * t) + 0.5)
      elseif ax == 'y' then
        jy = math.floor(a * math.sin(2 * math.pi * f * t) + 0.5)
      else
        jx = math.floor(a * math.sin(2 * math.pi * f * t) + 0.5)
        jy = math.floor(a * 0.7 * math.sin(2 * math.pi * f * t + math.pi / 2) + 0.5)
      end
      screenLineShake.x, screenLineShake.y = jx, jy
      if (screenLineShake.t or 0) >= dur then
        screenLineShake.active = false
        screenLineShake.t = 0
        screenLineShake.x, screenLineShake.y = 0, 0
      end
    else
      screenLineShake.x, screenLineShake.y = 0, 0
    end
  end
  -- Advance eyeshine FX timer while active or while jackpot banner is visible
  do
    local cfg = ui and ui.monster and ui.monster.eyesShine
    local st = ui and ui.jackpotBannerState
    if cfg and (cfg.enabled ~= false) then
      if eyesShineFX.active then
        eyesShineFX.t = (eyesShineFX.t or 0) + (dt or 0)
      end
      -- If banner just ended and FX finished, auto-stop
      local doneScale = (eyesShineFX.t or 0) >= (eyesShineFX.dur or 0.35)
      local bannerOn = st and st.active
      -- Note if the banner has been visible at least once
      if bannerOn then eyesShineFX.seenBanner = true end
      -- Advance pulse timer whenever eyeshine is active or the banner is on
      if bannerOn or eyesShineFX.active then
        eyesShineFX.pulseT = (eyesShineFX.pulseT or 0) + (dt or 0)
      end
      -- Deactivate behavior
      if not bannerOn then
        if eyesShineFX.seenBanner and eyesShineFX.sustainUntilBannerEnd then
          -- Banner just ended (after having been shown): hide immediately
          eyesShineFX.active = false
          eyesShineFX.t = 0
          eyesShineFX.pulseT = 0
          eyesShineFX.sustainUntilBannerEnd = false
          eyesShineFX.seenBanner = false
        elseif doneScale and (not eyesShineFX.sustainUntilBannerEnd) then
          -- Normal case: after scale-in completes and no sustain requested
          eyesShineFX.active = false
          eyesShineFX.t = 0
          eyesShineFX.pulseT = 0
        end
      end
    end
  end
  -- Advance monster head laugh animation
  if monsterHeadAnim and monsterHeadAnim.mode == 'laugh' then
    monsterHeadAnim.t = (monsterHeadAnim.t or 0) + (dt or 0)
    if (monsterHeadAnim.t or 0) >= (monsterHeadAnim.dur or 0.6) then
      monsterHeadAnim.mode = 'idle'
      monsterHeadAnim.t = 0
    end
  end
  -- Pre-spin core activation sequence (travel -> shake -> return)
  do
    local seq = ui and ui._preSpinSeq
    if seq and seq.active then
      -- Ensure current item initialized with origin and hide in bar
      local cur = seq.queue[seq.i]
      if not cur then
        -- Safety: no current item, finish
        seq.active = false
      else
        if seq.phase == 'init' then
          -- Clear any previous item's cached origin so draw can't render the next icon
          -- using stale coordinates (prevents one-frame wrong-icon flicker).
          seq.cur = nil
          -- Find origin from last published rects (from previous draw)
          local ox, oy, osx, osy, oiw, oih
          if ui and ui._equippedCoreRects then
            for _, r in ipairs(ui._equippedCoreRects) do
              if r.def == (cur.def or cur) then
                ox, oy, osx, osy, oiw, oih = r.cx, r.cy, r.sx, r.sy, r.iw, r.ih
                break
              end
            end
          end
          -- If we couldn't find the rect, skip anim for this item
          if not ox or not oy then
            seq.i = seq.i + 1
            seq.phase = 'init'
            seq.t = 0
          else
            seq.cur = { ox = ox, oy = oy, sx = osx or 1, sy = osy or osx or 1, iw = oiw or 32, ih = oih or 32 }
            -- Hide this icon in the bar while animating
            cur._uiHideInBar = true
            seq.phase = 'move'
            seq.t = 0
          end
        else
          -- Advance timer
          seq.t = (seq.t or 0) + (dt or 0)
          local doneStep = false
          if seq.phase == 'move' then
            if (seq.t or 0) >= (seq.moveSec or 0.22) then
              doneStep = true; seq.phase = 'hold'; seq.t = 0
            end
          elseif seq.phase == 'hold' then
            if (seq.t or 0) >= (seq.holdSec or 0.28) then
              doneStep = true; seq.phase = 'return'; seq.t = 0
            end
          elseif seq.phase == 'return' then
            if (seq.t or 0) >= (seq.returnSec or 0.20) then
              -- Return finished for this icon
              cur._uiHideInBar = nil
              seq.i = seq.i + 1
              seq.phase = 'init'
              seq.t = 0
              seq.cur = nil
              -- If this was the last item, finish and start the spin
              if seq.i > #seq.queue then
                seq.active = false
                if type(seq.onComplete) == 'function' then
                  pcall(seq.onComplete)
                else
                  -- Start spin now (and apply paid increment if needed)
                  if Tutorial and Tutorial.onSpinStarted then Tutorial.onSpinStarted() end
                  slot:startSpin()
                  if slot and slot._tutorialSpin then slot.stopTimes = nil end
                  playRollingSound()
                  -- Track spin for quest progress
                  if questMod and questMod.onSpinUsed then questMod.onSpinUsed(1) end
                  if seq.pendingPaid then
                    local reduction = slot and slot._coreSpinMods and tonumber(slot._coreSpinMods.costStepReduction or 0) or 0
                    local increase = math.max(0, (spinCostStep or 0) - reduction)
                    lastPaidSpinCostIncreaseApplied = increase
                    spinCost = spinCost + increase
                  end
                end
                ui._preSpinSeq = nil
              end
            end
          end
        end
      end
    end
  end
  -- Advance spinstick one-shot animation
  do
    local stick = loadedAssets and loadedAssets.ui and loadedAssets.ui.spinstick
    if stick and spinStickAnim then
      -- Allow config override for speed
      local spd = (ui and ui.spinstick and ui.spinstick.animSpeedSecPerFrame) or spinStickAnim.speed or 0.05
      if spinStickAnim.playing then
        spinStickAnim.t = (spinStickAnim.t or 0) + (dt or 0)
        while (spinStickAnim.t or 0) >= (spd or 0.05) do
          spinStickAnim.t = (spinStickAnim.t or 0) - (spd or 0.05)
          spinStickAnim.frame = (spinStickAnim.frame or 1) + 1
          if spinStickAnim.frame > (stick.frames or #stick.quads or 1) then
            -- Stop at last frame and revert to idle after finishing once
            spinStickAnim.playing = false
            spinStickAnim.frame = 1
            spinStickAnim.t = 0
            break
          end
        end
      else
        -- Ensure idle frame when not playing
        spinStickAnim.frame = 1
      end
    end
  end

  -- Advance nudge button animations
  if nudgeBtnAnims then
    for i = 1, #nudgeBtnAnims do
      local anim = nudgeBtnAnims[i]
      if anim.active then
        anim.t = anim.t + dt
        if anim.t >= anim.dur then
          anim.active = false
          anim.t = 0
        end
      end
    end
  end
  -- Advance monster head idle bob timer (runs always; laugh uses its own timer)
  monsterHeadIdleT = (monsterHeadIdleT or 0) + (dt or 0)
  -- Advance shopkeeper animation while shop mode is open (play once, pause, repeat)
  if shopkeeper and shopkeeper.image and ui and ui._shopMode then
    local cfg = (ui and ui.shopKeeper) or {}
    local frameCount = math.max(1, shopkeeper.frameCount or 4)
    local spd = tonumber(cfg.frameDur) or 0.12
    local pauseDur = tonumber(cfg.pauseDur) or 1.4
    local holdFrame = math.max(1, math.min(frameCount, math.floor(tonumber(cfg.holdFrame) or 1)))
    shopkeeper.anim = shopkeeper.anim or { t = 0, frame = 1, phase = 'play' }
    local anim = shopkeeper.anim
    anim.phase = anim.phase or 'play'
    anim.t = (anim.t or 0) + (dt or 0)
    if anim.phase == 'pause' then
      anim.frame = holdFrame
      if anim.t >= pauseDur then
        anim.t = 0
        anim.phase = 'play'
        anim.frame = 1
      end
    else
      while anim.t >= spd do
        anim.t = anim.t - spd
        local nf = (anim.frame or 1) + 1
        if nf > frameCount then
          anim.phase = 'pause'
          anim.frame = holdFrame
          anim.t = 0
          break
        end
        anim.frame = nf
      end
    end
  elseif shopkeeper and shopkeeper.anim then
    shopkeeper.anim = { t = 0, frame = 1, phase = 'play' }
  end

  -- Advance fireman animation and handle transitions (offidle <-> onidle via on/off)
  if fireman and fireman.image then
    local a = fireman.animations[fireman.anim.name] or fireman.animations.onidle
    local spd = (a and a.speed) or 0.12
    fireman.anim.t = (fireman.anim.t or 0) + (dt or 0)
    while fireman.anim.t >= spd do
      fireman.anim.t = fireman.anim.t - spd
      local row = (a and a.row) or 3
      local framesAvail = (fireman.rows[row] and #fireman.rows[row]) or 1
      local frames = math.max(1, math.min((a and a.frames) or framesAvail, framesAvail))
      local nf = (fireman.anim.frame or 1) + 1
      if nf > frames then
        if a and a.loop then
          nf = 1
        else
          nf = frames
        end
      end
      fireman.anim.frame = nf
    end
    -- Transition to idle after one-shot anims
    if a and (not a.loop) then
      local row = a.row or 3
      local framesAvail = (fireman.rows[row] and #fireman.rows[row]) or 1
      local frames = math.max(1, math.min(a.frames or framesAvail, framesAvail))
      if fireman.anim.frame >= frames then
        if fireman.anim.name == 'on' then
          firemanSetAnim('onidle')
        elseif fireman.anim.name == 'off' then
          firemanSetAnim('offidle')
        end
      end
    else
      -- Keep idle state synced with absorbMode when not running transitions
      if battlefield and battlefield.absorbMode == true then
        if fireman.anim.name == 'offidle' then firemanSetAnim('onidle') end
      else
        if fireman.anim.name == 'onidle' then firemanSetAnim('offidle') end
      end
    end
  end

  -- Update synchronized fireman shake offset (used by background and sprite together)
  if ui and ui.firemanShake then
    local s = ui.firemanShake
    if s.active then
      s.t = (s.t or 0) + (dt or 0)
      local u = math.max(0, math.min(1, (s.t or 0) / math.max(0.001, s.dur or 0.25)))
      -- ease-out envelope for a quick, subtle hit feel
      local env = 1 - u
      local amp = (s.ampPx or 2) * env
      local f = s.freq or 18
      local osc = math.sin(2 * math.pi * f * (s.t or 0))
      s.jx = math.floor(amp * osc + 0.5)
      if s.t >= (s.dur or 0.25) then
        s.active = false
        s.t = 0
        s.jx = 0
      end
    else
      s.jx = 0
    end
  end
  -- Update heart shake (horizontal jiggle on BaseHP change)
  do
    -- Detect BaseHP decrement (trigger shake)
    if battlefield and battlefield.baseHP ~= nil then
      local prev = battlefield._prevBaseHP
      local curr = battlefield.baseHP
      if prev ~= nil and curr ~= nil and curr < prev then
        local cfg = ui and ui.heartShake or {}
        heartShake.active = true
        heartShake.t = 0
        heartShake.dur = cfg.dur or heartShake.dur or 0.22
        -- If more than 1 dropped at once, bump amplitude slightly
        local delta = math.max(1, (prev - curr))
        local baseAmp = cfg.ampPx or heartShake.ampPx or 2
        heartShake.ampPx = math.min(baseAmp + (delta - 1), baseAmp * 2)
        heartShake.freq = cfg.freq or heartShake.freq or 20

        baseDamageDanger.active = true
        baseDamageDanger.t = 0
        baseDamageDanger.dur = 0.34
        baseDamageDanger.intensity = math.min(1.0, 0.75 + (delta - 1) * 0.12)
        if screenLineShake then
          screenLineShake.active = true
          screenLineShake.t = 0
          screenLineShake.dur = 0.22
          screenLineShake.freq = 24
          screenLineShake.axis = 'xy'
          screenLineShake.ampPx = math.min(4.0, 2.2 + (delta - 1) * 0.6)
          screenLineShake.x, screenLineShake.y = 0, 0
        end

        -- Add floating popup for HP loss
        addHPPopup(curr - prev)
      elseif prev ~= nil and curr ~= nil and curr > prev then
        -- Add floating popup for HP recovery (피해 복구 등)
        addHPPopup(curr - prev)
      end
      battlefield._prevBaseHP = curr
    end
    -- Animate shake
    if heartShake.active then
      heartShake.t = (heartShake.t or 0) + (dt or 0)
      local u = math.max(0, math.min(1, (heartShake.t or 0) / math.max(0.001, heartShake.dur or 0.22)))
      local env = 1 - u -- ease-out envelope
      local amp = (heartShake.ampPx or 2) * env
      local f = heartShake.freq or 20
      local osc = math.sin(2 * math.pi * f * (heartShake.t or 0))
      heartShake.jx = math.floor(amp * osc + 0.5)
      if heartShake.t >= (heartShake.dur or 0.22) then
        heartShake.active = false
        heartShake.t = 0
        heartShake.jx = 0
      end
    else
      heartShake.jx = 0
    end
    -- Expose to UI for rendering
    ui.slot.heartAnimX = heartShake.jx or 0
  end
  do
    if baseDamageDanger.active then
      baseDamageDanger.t = (baseDamageDanger.t or 0) + (dt or 0)
      local dur = math.max(0.001, baseDamageDanger.dur or 0.34)
      local u = math.max(0, math.min(1, (baseDamageDanger.t or 0) / dur))
      local attack = 0.16
      local env
      if u < attack then
        local a = u / attack
        env = a * a * (3 - 2 * a)
      else
        local d = (u - attack) / (1 - attack)
        env = 1 - d * d * (3 - 2 * d)
      end
      baseDamageDanger.alpha = math.max(0, math.min(0.32, env * (baseDamageDanger.intensity or 1) * 0.32))
      if u >= 1 then
        baseDamageDanger.active = false
        baseDamageDanger.t = 0
        baseDamageDanger.alpha = 0
      end
    else
      baseDamageDanger.alpha = 0
    end
  end
  -- Heartbeat timer always runs
  heartbeatT = heartbeatT + dt
  if heartbeatT > math.pi * 10 then heartbeatT = heartbeatT - math.pi * 10 end

  -- Advance coin popup animations and cull
  do
    local keep = {}
    for _, p in ipairs(coinPopups) do
      p.t = p.t + dt
      if p.t < p.dur then table.insert(keep, p) end
    end
    coinPopups = keep
    if ui then
      ui._coinPopupsActive = (#coinPopups > 0)
      ui._goldPopups = coinPopups
      ui.goldBalance = displayCoins
    end
  end
  -- Advance jungsu popup animations and cull
  do
    local keep = {}
    for _, p in ipairs(jungsuPopups) do
      p.t = p.t + dt
      if p.t < p.dur then table.insert(keep, p) end
    end
    jungsuPopups = keep
    if ui then
      ui._jungsuPopups = jungsuPopups
      ui.jungsuBalance = displayJungsu
    end
  end

  -- Advance HP popup animations and cull
  do
    local keep = {}
    for _, p in ipairs(hpPopups) do
      p.t = p.t + dt
      if p.t < p.dur then table.insert(keep, p) end
    end
    hpPopups = keep
    if ui then
      ui._hpPopups = hpPopups
    end
  end

  -- Animate displayed coins toward actual coins in a fixed 2-second duration
  do
    local target = (coins or 0)
    if coinAnim.target ~= target then
      coinAnim.start = (displayCoins or 0)
      coinAnim.target = target
      coinAnim.t = 0
      coinAnim.active = true
    end
    if coinAnim.active then
      coinAnim.t = coinAnim.t + (dt or 0)
      local animDur = 1.0
      local u = math.min(1, coinAnim.t / math.max(0.001, animDur))
      local v = coinAnim.start + (coinAnim.target - coinAnim.start) * u
      displayCoins = math.floor(v + 0.5)
      if u >= 1 then
        displayCoins = coinAnim.target
        coinAnim.active = false
      end
    else
      displayCoins = target
    end
  end

  -- Animate displayed 정수 toward target in a fixed 2-second duration
  do
    local target = (ui and ui.jungsuBalanceTarget)
    if target == nil then target = (jungsu or 0) end
    if jungsuAnim.target ~= target then
      jungsuAnim.start = (displayJungsu or 0)
      jungsuAnim.target = target
      jungsuAnim.t = 0
      jungsuAnim.active = true
    end
    if jungsuAnim.active then
      jungsuAnim.t = jungsuAnim.t + (dt or 0)
      local animDur = 1.0
      local u = math.min(1, jungsuAnim.t / math.max(0.001, animDur))
      local v = jungsuAnim.start + (jungsuAnim.target - jungsuAnim.start) * u
      displayJungsu = math.floor(v + 0.5)
      if u >= 1 then
        displayJungsu = jungsuAnim.target
        jungsuAnim.active = false
      end
    else
      displayJungsu = target
    end
    if ui then ui.jungsuBalance = displayJungsu end
  end
  local function updateGameOverUI(dt)
    if not (battlefield and battlefield.gameOver) then
      return
    end
    battlefield.gameOverT = (battlefield.gameOverT or 0) + dt

    -- Update Game Over Button Animations
    if ui and ui.gameOverButtons then
      ui.gameOverButtonState = ui.gameOverButtonState or {
        replay = { scale = 1.0, pressed = false },
        upgrade = { scale = 1.0, pressed = false },
        main = { scale = 1.0, pressed = false }
      }

      local mx, my = love.mouse.getPosition()
      local vx = (mx - screenOffsetX) / screenScale
      local vy = (my - screenOffsetY) / screenScale

      local function isHover(r)
        return r and vx >= r.x and vx < r.x + r.w and vy >= r.y and vy < r.y + r.h
      end

      local function updateBtn(key, rect)
        local st = ui.gameOverButtonState[key]
        if not st then return end
        local hovering = isHover(rect)
        local target = 1.0

        if st.pressed then
          target = 0.95
          st.scale = st.scale + (target - st.scale) * math.min(1, dt * 20)
        elseif hovering then
          target = 1.15
          st.scale = st.scale + (target - st.scale) * math.min(1, dt * 12)
        else
          target = 1.0
          st.scale = st.scale + (target - st.scale) * math.min(1, dt * 10)
        end
      end

      updateBtn('replay', ui.gameOverButtons.replay)
      updateBtn('upgrade', ui.gameOverButtons.upgrade)
      updateBtn('main', ui.gameOverButtons.main)
    end

    -- Handle Pending Game Over Action
    if ui.pendingGameOverAction then
      ui.pendingGameOverTimer = (ui.pendingGameOverTimer or 0) - dt
      if ui.pendingGameOverTimer <= 0 then
        local action = ui.pendingGameOverAction
        ui.pendingGameOverAction = nil
        ui.gameOverButtonState.replay.pressed = false
        ui.gameOverButtonState.upgrade.pressed = false
        ui.gameOverButtonState.main.pressed = false

        if action == 'restart' then
          restartGameSession()
          if Tutorial and Tutorial.beginForRun then
            Tutorial.beginForRun(
              (battlefield and (battlefield.stage or battlefield.currentStage)) or 1,
              (battlefield and battlefield.difficulty) or 1,
              ui
            )
          end
        elseif action == 'upgrade' then
          if Tutorial and Tutorial.stop then Tutorial.stop(ui) end
          -- Transition to upgrade scene (circle) originating from the upgrade button.
          upgradeScene.resetCamera()

          -- Ensure main menu UI is in a stable, non-entering state for the upgrade->menu transition.
          if mainMenu and mainMenu.resetMenuState then
            mainMenu.resetMenuState(ui)
          end

          local c = ui._pendingGameOverUpgradeCenter
          ui._pendingGameOverUpgradeCenter = nil
          upgradeTransition.cx = (c and c.x) or ((ui and ui.virtual and ui.virtual.W or 1280) / 2)
          upgradeTransition.cy = (c and c.y) or ((ui and ui.virtual and ui.virtual.H or 720) / 2)

          -- Calculate max radius to cover the whole screen.
          local w = (ui and ui.virtual and ui.virtual.W or 1280)
          local h = (ui and ui.virtual and ui.virtual.H or 720)
          local dx = math.max(upgradeTransition.cx, w - upgradeTransition.cx)
          local dy = math.max(upgradeTransition.cy, h - upgradeTransition.cy)
          upgradeTransition.maxR = math.sqrt(dx * dx + dy * dy)

          upgradeTransition.active = true
          upgradeTransition.t = 0
          upgradeTransition.state = 'in'

          -- Defer run reset until after we fully enter upgrade.
          ui._restartAfterUpgradeEnter = true
        elseif action == 'menu' then
          if Tutorial and Tutorial.stop then Tutorial.stop(ui) end
          restartGameSession()
          mainMenu.resetLogoAnim()
          if mainMenu and mainMenu.resetMenuState then mainMenu.resetMenuState(ui) end
          phase = 'menu'
        end
      end
    end
  end

  if battlefield and lastLayout and lastLayout.right then
    local modalActive = (battlefield.imprintModal and battlefield.imprintModal.active)
    -- Stone activation: only freeze battlefield updates during fadein/active phases (before spin).
    -- During spinning/fadeout, allow updates so newly spawned units get their positions,
    -- grade colors (spawnVFX), and animations initialized properly instead of teleporting.
    local sa = ui and ui._stoneActivated
    local stoneFreeze = (sa and sa.active and (sa.phase == 'fadein' or sa.phase == 'active')) or false
    if not modalActive and not stoneFreeze then
      battlefield:update(dt, lastLayout.right)
    end

    -- VFX timers that should keep running even if battle update is gated by a modal.
    if _G.Render2 and _G.Render2.updateBattle then
      _G.Render2.updateBattle(dt, battlefield)
    end

    -- Unit spawn banner update logic
    if ui and battlefield.spawnAnnouncements and #battlefield.spawnAnnouncements > 0 then
      ui.unitSpawnBannerState = ui.unitSpawnBannerState or { active = false, t = 0, dur = 2.0, queue = {} }
      for _, ev in ipairs(battlefield.spawnAnnouncements) do
        table.insert(ui.unitSpawnBannerState.queue, ev)
      end
      battlefield.spawnAnnouncements = {}
    end

    local st = ui and ui.unitSpawnBannerState
    if st then
      if st.active then
        st.t = st.t + dt
        local dur = st.dur or 2.0
        if #st.queue > 0 then dur = 0.5 end -- Speed up if queue is full
        if st.t >= dur then
          st.active = false
          st.t = 0
        end
      end

      if not st.active and #st.queue > 0 then
        local ev = table.remove(st.queue, 1)
        st.active = true
        st.t = 0

        local sym = ev and ev.sym
        local grade = ev and ev.grade
        local _scgl = _G.currentGameLang or 'ko'
        local rawName = (ev and ev.name) or ((type(_G.classNameBy) == 'function' and _G.classNameBy(sym, 1, grade)) or tostring(sym or ''))
        local name = lang.translateUnitName(rawName, _scgl)
        st.isPrism = (grade == 'prism') or ((ev and ev.specialJackpot5th) == true)
        local gradeColor = { 1, 1, 1, 1 }
        local gradeLabel = lang.getGradeLabel('normal', '일반', _scgl)

        if grade == 'advanced' then
          gradeLabel = lang.getGradeLabel('advanced', '고급', _scgl)
          gradeColor = { 0.6, 1.0, 0.6, 1 }
        elseif grade == 'rare' then
          gradeLabel = lang.getGradeLabel('rare', '희귀', _scgl)
          gradeColor = { 0.6, 0.75, 1.0, 1 }
        elseif grade == 'legendary' then
          gradeLabel = lang.getGradeLabel('legendary', '전설', _scgl)
          gradeColor = { 1.0, 0.65, 0.25, 1 }
        elseif grade == 'prism' then
          gradeLabel = lang.getGradeLabel('prism', '프리즘', _scgl)
          gradeColor = { 0.8, 0.4, 1.0, 1 }
        end

        local chance = tonumber(ev and ev.gradeChance)
        local chanceText = ""
        if grade == 'prism' and not (ev and ev.sandboxForcedGrade == true) then
          chanceText = lang.getText('spawn_jackpot_only', _scgl)
        elseif chance and chance >= 0 then
          local pct = chance * 100
          if math.abs(pct - math.floor(pct + 0.5)) < 1e-9 then
            chanceText = string.format('%d%%', math.floor(pct + 0.5))
          else
            chanceText = string.format('%.1f%%', pct)
          end
        end

        st.text1 = string.format("%s (%s)", name, gradeLabel)
        st.text2 = string.format(lang.getText('spawn_chance_fmt', _scgl), chanceText)
        st.gradeColor = gradeColor
        st.grade = grade
        st.dur = 3.5
      end
    end

    updateGameOverUI(dt)
    -- Detect transition into battle to trigger micro screen shake
    if lastBattleMode ~= 'battle' and battlefield.mode == 'battle' then
      startShake.active = true
      startShake.t = 0
      startShake.dur = 0.20
      startShake.amp = 1.5
    end
    -- Detect transition OUT of battle to prep/spin: prepare icon fade-in
    if lastBattleMode == 'battle' and battlefield.mode ~= 'battle' then
      if waveTimer then
        waveTimer.t = 0
        waveTimer.state = 'countdown'
        waveTimer.fadeT = 0
        waveTimer.appearT = 0
        waveTimer.manualStart = false
      end

    end
    lastBattleMode = battlefield.mode
    -- Detect end of battle to reset roster or game over
    if battlefield.mode == 'spin' and spinCount > 0 then
      -- Battle ended: reset roster symbols (units return to base, dead revived)
      -- Keep existing roster; per spec, reset to "제자리" implies health reset, which we do on next beginBattle
      -- If baseHP <= 0, mark game over.
      -- IMPORTANT: only set gameOverT=0 if gameOver wasn't already active.
      -- If gameOver is already true (e.g. triggered by F3 or endBattle), resetting gameOverT
      -- every frame would prevent the result screen animation from ever progressing.
      if battlefield.baseHP <= 0 then
        if not battlefield.gameOver then
          battlefield.gameOver = true
          battlefield.gameOverT = 0
        end
      end
    end
  end

  if battlefield and battlefield.gameOver and not (lastLayout and lastLayout.right) then
    updateGameOverUI(dt)
  end
  -- Update tooltip after battlefield to get fresh positions
  do
    local mx, my = love.mouse.getPosition()
    local vx = (mx - screenOffsetX) / screenScale
    local vy = (my - screenOffsetY) / screenScale
    if tooltip and battlefield then
      if _G.Render2 and _G.Render2.updateDpsHoverUnit and lastLayout and lastLayout.right then
        _G.Render2.updateDpsHoverUnit(ui, lastLayout.right, loadedAssets, battlefield, vx, vy)
      elseif ui then
        ui._dpsHoverUnit = nil
        ui._dpsHoverRow = nil
        ui._dpsHoverRowIndex = nil
        ui._dpsHoverTarget = nil
        ui._dpsDamageHoverTip = nil
      end
      local suddenAlertActive = (ui and ui._suddenDeathAlertBanner and ui._suddenDeathAlertBanner.active) or false
      local overlayActive = (ui and ui.pauseOverlayState and ui.pauseOverlayState.active)
          or (ui and ui._coreSelect and ui._coreSelect.active)
      local stoneSpinActive = ui and ui._stoneActivated and ui._stoneActivated.active
      if settingsHoverBlocked or suddenAlertActive or stoneSpinActive then
        -- Hard clear tooltip state so nothing persists underneath settings.
        tooltip.mouseX, tooltip.mouseY = vx, vy
        tooltip.candidate = nil
        tooltip.target = nil
        tooltip.fade = 0
        tooltip.state = 'IDLE'
      elseif overlayActive then
        -- Clear tooltip state while paused or core select is open
        tooltip.mouseX, tooltip.mouseY = vx, vy
        tooltip.candidate = nil
        tooltip.target = nil
        tooltip.fade = 0
        tooltip.state = 'IDLE'
      else
        tooltip:update(dt, vx, vy, battlefield)
      end
    end
  end

  -- Update sudden-death alert banner animation
  if SuddenDeathAlertBanner and SuddenDeathAlertBanner.update then
    SuddenDeathAlertBanner.update(ui, dt)
  end

  -- Update tooltip even during Game Over so the best unit's imprint panel remains interactive
  if battlefield and battlefield.gameOver and tooltip then
    local coreSelectOpen = ui and ui._coreSelect and ui._coreSelect.active
    if not coreSelectOpen then
      local mx, my = love.mouse.getPosition()
      local vx = (mx - screenOffsetX) / screenScale
      local vy = (my - screenOffsetY) / screenScale
      tooltip:update(dt, vx, vy, battlefield)
    end
  end

  -- Update book probability tooltip fade (match unit tooltip fade in/out feel)
  do
    ui.slotBookIconState = ui.slotBookIconState or { fade = 0, hovered = false }
    local st = ui.slotBookIconState
    local canShow = (not settingsHoverBlocked) and tooltip and tooltip.mouseX and tooltip.mouseY
    local hovered = false
    if canShow then
      hovered = hitTestBookIconAlpha(tooltip.mouseX, tooltip.mouseY)
    end
    st.hovered = hovered
    local target = hovered and 1 or 0
    local FADE_TIME = 0.150
    if target > st.fade then
      st.fade = math.min(1, st.fade + (dt or 0) / FADE_TIME)
    elseif target < st.fade then
      st.fade = math.max(0, st.fade - (dt or 0) / FADE_TIME)
    end
  end

  -- Update remaining-spin panel tooltip fade.
  do
    ui.spinLeftTooltipState = ui.spinLeftTooltipState or { fade = 0, hovered = false, rect = nil }
    local st = ui.spinLeftTooltipState
    local canShow = (not settingsHoverBlocked) and tooltip and tooltip.mouseX and tooltip.mouseY
    local hovered = false
    if canShow then
      hovered = hitTestSpinLeftBackground(tooltip.mouseX, tooltip.mouseY)
    end
    st.hovered = hovered
    if hovered then st.rect = getSpinLeftBackgroundRect() end
    local target = hovered and 1 or 0
    local FADE_TIME = 0.150
    if target > st.fade then
      st.fade = math.min(1, st.fade + (dt or 0) / FADE_TIME)
    elseif target < st.fade then
      st.fade = math.max(0, st.fade - (dt or 0) / FADE_TIME)
    end
    if st.fade <= 0 then st.rect = nil end
  end

  -- Update next-core countdown scroll tooltip fade.
  do
    ui.coreScrollTooltipState = ui.coreScrollTooltipState or { fade = 0, hovered = false, rect = nil }
    local st = ui.coreScrollTooltipState
    local canShow = (not settingsHoverBlocked) and tooltip and tooltip.mouseX and tooltip.mouseY
    local hovered = false
    if canShow then
      hovered = hitTestCoreScrollCountdown(tooltip.mouseX, tooltip.mouseY)
    end
    st.hovered = hovered
    if hovered then st.rect = getCoreScrollCountdownRect() end
    local target = hovered and 1 or 0
    local FADE_TIME = 0.150
    if target > st.fade then
      st.fade = math.min(1, st.fade + (dt or 0) / FADE_TIME)
    elseif target < st.fade then
      st.fade = math.max(0, st.fade - (dt or 0) / FADE_TIME)
    end
    if st.fade <= 0 then st.rect = nil end
  end

  -- Update monster head symbol-odds tooltip fade using the same timing as the book tooltip.
  do
    ui.symbolOddsTooltipState = ui.symbolOddsTooltipState or { fade = 0, hovered = false, cursor = nil }
    local st = ui.symbolOddsTooltipState
    local slotBusy = (slot and slot.spin and slot.spin.active)
        or (slot and slot.result and slot.result.winSeq and slot.result.winSeq.active)
        or (slot and slot.result and slot.result.highlightActive)
    local hovered = (not settingsHoverBlocked) and (not slotBusy) and (ui._monsterHeadHovered == true)
    st.hovered = hovered
    if hovered and tooltip and tooltip.mouseX and tooltip.mouseY then
      st.cursor = { x = tooltip.mouseX, y = tooltip.mouseY }
    end
    local target = hovered and 1 or 0
    local FADE_TIME = 0.150
    if target > st.fade then
      st.fade = math.min(1, st.fade + (dt or 0) / FADE_TIME)
    elseif target < st.fade then
      st.fade = math.max(0, st.fade - (dt or 0) / FADE_TIME)
    end
    if st.fade <= 0 then st.cursor = nil end
  end

  -- Update information overlay slide animation (spring) based on hover state
  do
    local show = false
    if battlefield and battlefield.mode ~= 'battle' and (not battlefield.classSelect) and tooltip and tooltip.candidate then
      if tooltip.candidate.kind == 'roster' and tooltip.candidate.ref then
        -- Always show info overlay for roster units (tier 1-2 use hitorder variant, tier>=3 use existing panel)
        show = true
      end
    end
    local cfg = ui and ui.infoOverlay or {}
    local st = ui and ui.infoOverlayState
    if st and cfg then
      local target = show and (cfg.visibleY or 0) or (cfg.hiddenY or -((ui.virtual and ui.virtual.H) or 128))
      local k = (cfg.spring and cfg.spring.k) or 90
      local d = (cfg.spring and cfg.spring.damping) or 12
      local maxV = (cfg.spring and cfg.spring.maxVel) or 2000
      local y = st.y or 0
      local v = st.v or 0
      -- Damped spring toward target: a = k*(target - y) - d*v
      local a = (target - y) * k - d * v
      v = v + a * (dt or 0)
      if maxV and maxV > 0 then
        if v > maxV then v = maxV elseif v < -maxV then v = -maxV end
      end
      y = y + v * (dt or 0)
      -- Snap to target when very close and slow
      local eps = cfg.snapEps or 0.5
      if math.abs(v) < 0.02 and math.abs(target - y) < eps then
        y = target
        v = 0
      end
      st.y = y
      st.v = v
    end
  end

  -- Update item information overlay slide animation based on item hover (disabled during shop mode)
  do
    local show = (not settingsHoverBlocked) and (ui and ui._itemHoverDef) and (not (ui and ui._shopMode)) and true or
        false
    local cfg = ui and ui.itemInfoOverlay or {}
    local st = ui and ui.itemInfoOverlayState
    if st and cfg then
      local target = show and (cfg.visibleY or 0) or (cfg.hiddenY or -((ui and ui.virtual and ui.virtual.H) or 128))
      local k = (cfg.spring and cfg.spring.k) or 90
      local d = (cfg.spring and cfg.spring.damping) or 14
      local maxV = (cfg.spring and cfg.spring.maxVel) or 2000
      local y = st.y or 0
      local v = st.v or 0
      local a = (target - y) * k - d * v
      v = v + a * (dt or 0)
      if maxV and maxV > 0 then
        if v > maxV then v = maxV elseif v < -maxV then v = -maxV end
      end
      y = y + v * (dt or 0)
      local eps = cfg.snapEps or 0.5
      if math.abs(v) < 0.02 and math.abs(target - y) < eps then
        y = target
        v = 0
      end
      st.y = y
      st.v = v
    end
  end

  -- Update shop overlay slide animation based on shop mode (supports linear speeds or spring)
  do
    local show = (ui and ui._shopMode) == true
    local cfgShop = (ui and ui.shopOverlay) or {}
    local cfgInfo = (ui and ui.infoOverlay) or {}
    local cfg = cfgShop -- prefer shop-specific config
    local st = ui and ui.shopOverlayState
    if st and cfg then
      local visibleY = (cfg.visibleY ~= nil) and cfg.visibleY or (cfgInfo.visibleY or 0)
      local hiddenY  = (cfg.hiddenY ~= nil) and cfg.hiddenY or
          (cfgInfo.hiddenY or -((ui.virtual and ui.virtual.H) or 128))
      local target   = show and visibleY or hiddenY
      local y        = st.y or hiddenY
      local v        = st.v or 0
      local speedIn  = cfg.speedInPx or nil
      local speedOut = cfg.speedOutPx or nil
      if (speedIn or speedOut) then
        local spd = show and (speedIn or speedOut or 1200) or (speedOut or speedIn or 1200)
        local dir = (target > y) and 1 or -1
        local step = spd * (dt or 0) * dir
        local nextY = y + step
        if (dir > 0 and nextY > target) or (dir < 0 and nextY < target) then nextY = target end
        y = nextY
        v = 0
      else
        local k = (cfg.spring and cfg.spring.k) or (cfgInfo.spring and cfgInfo.spring.k) or 90
        local d = (cfg.spring and cfg.spring.damping) or (cfgInfo.spring and cfgInfo.spring.damping) or 12
        local maxV = (cfg.spring and cfg.spring.maxVel) or (cfgInfo.spring and cfgInfo.spring.maxVel) or 2000
        local a = (target - y) * k - d * v
        v = v + a * (dt or 0)
        if maxV and maxV > 0 then
          if v > maxV then v = maxV elseif v < -maxV then v = -maxV end
        end
        y = y + v * (dt or 0)
        local eps = (cfg.snapEps or cfgInfo.snapEps or 0.5)
        if math.abs(v) < 0.02 and math.abs(target - y) < eps then
          y = target
          v = 0
        end
      end
      st.y, st.v = y, v
    end
  end

  -- Update pause option window overlay spring toward target based on ESC toggle
  do
    local cfg = ui and ui.pauseOverlay or {}
    local st = ui and ui.pauseOverlayState
    if st and cfg then
      local target = (st.active and (cfg.visibleY or 0)) or (cfg.hiddenY or -((ui.virtual and ui.virtual.H) or 128))
      local k = (cfg.spring and cfg.spring.k) or 90
      local d = (cfg.spring and cfg.spring.damping) or 12
      local maxV = (cfg.spring and cfg.spring.maxVel) or 2000
      local y = st.y or 0
      local v = st.v or 0
      local a = (target - y) * k - d * v
      v = v + a * (dt or 0)
      if maxV and maxV > 0 then
        if v > maxV then v = maxV elseif v < -maxV then v = -maxV end
      end
      y = y + v * (dt or 0)
      local eps = cfg.snapEps or 0.5
      if math.abs(v) < 0.02 and math.abs(target - y) < eps then
        y = target
        v = 0
      end
      st.y = y
      st.v = v
    end
  end

  -- Update JACKPOT banner timing
  do
    local st = ui.jackpotBannerState
    local cfg = ui.jackpotBanner or {}
    if st and st.active then
      st.t = (st.t or 0) + (dt or 0)
      local total = (cfg.fadeInSec or 0.20) + (cfg.holdSec or 1.00) + (cfg.fadeOutSec or 0.50)
      if st.t >= total then
        st.active = false
      end
    end
  end

  -- Cooldown timer for manual ready icon clicks
  if battlefield and battlefield._readyClickCooldown and battlefield._readyClickCooldown > 0 then
    battlefield._readyClickCooldown = math.max(0, (battlefield._readyClickCooldown or 0) - (dt or 0))
  end
  -- Cooldown timer for absorb toggle (fireman button + D key)
  if battlefield and battlefield._absorbToggleCooldown and battlefield._absorbToggleCooldown > 0 then
    battlefield._absorbToggleCooldown = math.max(0, (battlefield._absorbToggleCooldown or 0) - (dt or 0))
  end

  -- Update absorb glow animation timers
  do
    if absorbGlowAnim.state == 'fadein' then
      absorbGlowAnim.fadeT = absorbGlowAnim.fadeT + (dt or 0)
      absorbGlowAnim.radiusT = absorbGlowAnim.radiusT + (dt or 0)
      if absorbGlowAnim.fadeT >= absorbGlowAnim.fadeDur then
        absorbGlowAnim.state = 'on'
      end
    elseif absorbGlowAnim.state == 'fadeout' then
      absorbGlowAnim.fadeT = absorbGlowAnim.fadeT + (dt or 0)
      absorbGlowAnim.radiusT = absorbGlowAnim.radiusT + (dt or 0)
      if absorbGlowAnim.fadeT >= absorbGlowAnim.fadeDur then
        absorbGlowAnim.state = 'off'
        absorbGlowAnim.active = false
      end
    end
  end



  -- Track inactivity in Preparation Phase (no actions for 6s triggers mood)
  if phase == 'prep' and battlefield.mode ~= 'battle' and not uiLocked then
    prepIdleT = math.min(60, (prepIdleT or 0) + dt)
  else
    prepIdleT = 0
  end

  -- Advance pre-battle wave timer only when not in battle, no modal is open,
  -- and not in shop mode (shopmode에서 battleclock 멈춤).
  local modalActive = (battlefield.classSelect) or
      (battlefield.imprintModal and battlefield.imprintModal.active) or
      (ui and ui._coreSelect and ui._coreSelect.active) or
      (ui and ui.pauseOverlayState and ui.pauseOverlayState.active)
  if waveTimer then
    waveTimer.disabled = isPrepTimerDisabled()
  end
  if battlefield and battlefield.mode ~= 'battle' and isTutorialSlotStepActive()
      and waveTimer and waveTimer.dur and waveTimer.dur > 0 and waveTimer.state == 'countdown' then
    local ad = waveTimer.appearDur or 0.35
    waveTimer.appearT = math.min(ad, (waveTimer.appearT or 0) + dt)
  end
  if battlefield and battlefield.mode ~= 'battle' and not isTutorialSlotStepActive() and not modalActive and not (ui and (ui._shopMode or ui._stoneMode)) and not battlefield.gameOver and #coinPopups == 0 and not (ui and ui._stoneActivated and ui._stoneActivated.active) then
    if waveTimer and waveTimer.dur and waveTimer.dur > 0 then
      if waveTimer.state == 'countdown' then
        -- Advance fade-in for icon/ring appearance
        local ad = waveTimer.appearDur or 0.35
        waveTimer.appearT = math.min(ad, (waveTimer.appearT or 0) + dt)
        if not waveTimer.disabled then
          waveTimer.t = (waveTimer.t or 0) + dt
          if waveTimer.t >= waveTimer.dur then
            -- Enter fading phase: show open-eye + full ring then fade out before starting battle
            waveTimer.state = 'fading'
            waveTimer.fadeT = 0
            waveTimer.manualStart = false
          end
        end
      elseif waveTimer.state == 'fading' then
        waveTimer.fadeT = (waveTimer.fadeT or 0) + dt
        if (waveTimer.fadeT or 0) >= (waveTimer.fadeDur or 0.6) then
          -- Defer battle while spin is still rolling or win-sequence spawns are still running.
          local spinActive = slot and slot.spin and slot.spin.active
          local seqActive = slot and slot.result and slot.result.winSeq and slot.result.winSeq.active
          if spinActive or seqActive then
            pendingBattle.deferStart = true
          else
            if not battlefield.gameOver then
              local L = computeLayout()
              if L and L.right then
                -- New wave starting: clear cached core offers
                if ui then ui._coreSelectOffersCache = nil end
                beginBattleWithInterest(L.right)
                phase = 'battle'
              end
            end
            -- Reset to next countdown
            waveTimer.t = 0
            waveTimer.dur = getPrepTimerDuration()
            waveTimer.fadeT = 0
            waveTimer.state = 'countdown'
            waveTimer.manualStart = false
          end
        end
      end
    end
  end

  -- Expose waveTimer on ui for render helpers (e.g., battlefield/shop section button).
  if ui then
    ui._waveTimer = waveTimer
    -- Sync promotion selection state to UI for render helpers (blocks shop button)
    ui._promotionSelect = battlefield and battlefield.classSelect
    if ui._promotionSelect then ui._promotionSelect.active = true end
  end

  -- Advance micro screen shake timer
  if startShake and startShake.active then
    startShake.t = (startShake.t or 0) + dt
    if (startShake.t or 0) >= (startShake.dur or 0.2) then
      startShake.active = false
    end
  end

  -- Victory Sprite Update
  if ui and ui._victorySprite and ui._victorySprite.active then
    ui._victorySprite.t = ui._victorySprite.t + dt
    local cfg = ui.victorySprite or {}
    local reward = ui._victorySprite.originiteReward
    if reward then
      local countDur = cfg.rewardCountDuration or 0.45
      local progress = math.min(1, math.max(0,
        (ui._victorySprite.t or 0) / math.max(0.001, countDur)))
      local maxTarget = math.max(tonumber(reward.amount) or 0, tonumber(reward.firstReachBonus) or 0)
      local tickValue = math.floor(maxTarget * progress + 0.5)
      local previousTick = ui._victorySprite.rewardDisplayedTick or 0
      if tickValue > previousTick then
        ui._victorySprite.rewardDisplayedTick = tickValue
        ui._victorySprite.rewardTickImpactT = ui._victorySprite.t
        ui._victorySprite.rewardTickSerial = (ui._victorySprite.rewardTickSerial or 0) + 1

        -- A short, throttled UI tick gives the count-up a mechanical "drdrdr" cadence.
        local lastSoundT = ui._victorySprite.rewardTickSoundT or -10
        if (ui._victorySprite.t - lastSoundT) >= 0.035 or progress >= 1 then
          local baseSound = loadedAssets and loadedAssets.audio and loadedAssets.audio.buttonHover
          if baseSound and baseSound.clone then
            local tickSound = baseSound:clone()
            local sfxVolume = (ui.menuSettings and ui.menuSettings.sfxVolume) or 1.0
            if tickSound.setVolume then tickSound:setVolume(sfxVolume * 0.28) end
            if tickSound.setPitch then
              tickSound:setPitch(1.15 + 0.18 * progress + 0.03 * ((ui._victorySprite.rewardTickSerial or 0) % 2))
            end
            tickSound:play()
            ui._victorySprite.rewardTickSounds = ui._victorySprite.rewardTickSounds or {}
            table.insert(ui._victorySprite.rewardTickSounds, tickSound)
          end
          ui._victorySprite.rewardTickSoundT = ui._victorySprite.t
        end
      end

      if ui._victorySprite.rewardTickSounds then
        local playing = {}
        for _, source in ipairs(ui._victorySprite.rewardTickSounds) do
          if source and source.isPlaying and source:isPlaying() then
            playing[#playing + 1] = source
          end
        end
        ui._victorySprite.rewardTickSounds = playing
      end
    end
    local dur = ui._victorySprite.dur or (cfg.dur or 2.0)
    if ui._victorySprite.t >= dur then
      ui._victorySprite.active = false
    end
  end
  -- Defeat Sprite Update
  if ui and ui._defeatSprite and ui._defeatSprite.active then
    ui._defeatSprite.t = ui._defeatSprite.t + dt
    local cfg = ui.defeatSprite or {}
    local dur = ui._defeatSprite.dur or (cfg.dur or 2.0)
    if ui._defeatSprite.t >= dur then
      ui._defeatSprite.active = false
    end
  end
end

-- Mouse wheel changes attack target preference of hovered roster unit (spin mode)
function love.wheelmoved(dx, dy)
  -- Menu settings overlay scroll
  do
    local st = ui and ui.menuSettingsOverlayState
    if phase == 'menu' and st and st.open == true then
      scrollSettingsState(st, dy, 24)
      return
    end
  end

  -- In-game pause settings overlay scroll
  do
    local st = ui and ui.pauseOverlayState
    if st and st.active == true and st.settingsMode == true then
      scrollSettingsState(st, dy, 24)
      return
    end
  end

  -- DPS panel scroll has priority while the panel is open.
  do
    local handled = _G.Render2 and _G.Render2.handleDpsWheel
        and lastLayout and lastLayout.right
        and _G.Render2.handleDpsWheel(ui, lastLayout.right, loadedAssets, battlefield, ui and ui.tooltip and ui.tooltip.mouseX, ui and ui.tooltip and ui.tooltip.mouseY, dy)
    if handled then return end
  end

  -- The pause/settings overlay is above the tutorial and must keep input priority.
  if not isPauseOverlayVisible() then
    if Tutorial and ((Tutorial.isActive and Tutorial.isActive())
          or (Tutorial.isPending and Tutorial.isPending())) then return end
    if isTutorialSlotStepActive() then return end
  end

  if ui and ui.pauseOverlayState and ui.pauseOverlayState.active then return end
  if ui and ui._stoneActivated and ui._stoneActivated.active then return end
  if uiLocked then return end
  if not (ui and tooltip and battlefield) then return end
  -- Only in non-battle, no modal
  if battlefield.mode == 'battle' or battlefield.classSelect then return end

  -- Disabled target selection via mouse wheel per user request
  if true then return end

  local cand = tooltip and tooltip.candidate
  if not (cand and cand.kind == 'roster' and cand.ref) then return end
  local ru = cand.ref
  -- Define options order
  local opts = { '가까운', '먼', '약한', '강한' }
  -- Initialize state if missing
  if not ru.attackTarget or type(ru.attackTarget) ~= 'string' then
    ru.attackTarget = '가까운'
    ru._uiAttackTargetDisplay = ru.attackTarget
  end
  -- Find current index
  local idx = 1
  for i, v in ipairs(opts) do
    if v == ru.attackTarget then
      idx = i; break
    end
  end
  -- Wheel up/down cycles options; dy>0 usually scroll up
  local delta = 0
  if dy and dy ~= 0 then delta = -math.floor(dy) end
  if dx and dx ~= 0 and delta == 0 then delta = -math.floor(dx) end
  if delta == 0 then return end
  local n = #opts
  idx = ((idx - 1 + delta) % n) + 1
  ru.attackTarget = opts[idx]
  ru._uiAttackTargetDisplay = ru.attackTarget
end

function love.mousepressed(x, y, button)
  local vx, vy = toVirtual(x, y)

  local pauseOverlayVisible = isPauseOverlayVisible()
  if (not pauseOverlayVisible) and Tutorial and Tutorial.isActive and Tutorial.isActive() then
    local action = Tutorial.mousepressed and Tutorial.mousepressed(vx, vy, button, ui) or 'blocked'
    if action == 'start' or action == 'skip' then playButtonClickSound() end
    if action == 'skip' then disableTutorialAndSave() end
    return
  end
  if (not pauseOverlayVisible) and Tutorial and Tutorial.isPending and Tutorial.isPending() then return end
  if (not pauseOverlayVisible) and isTutorialSlotStepActive() then
    local winContinue = Tutorial and Tutorial.canContinueFromWin and Tutorial.canContinueFromWin()
    local readyStep = Tutorial and Tutorial.isBattleReadyStep and Tutorial.isBattleReadyStep()
    local finalReadyStep = Tutorial and Tutorial.isFinalReadyStep and Tutorial.isFinalReadyStep()
    local positionStep = Tutorial and Tutorial.isPositionStep and Tutorial.isPositionStep()
    local nudgeStep = Tutorial and Tutorial.isNudgeActionStep and Tutorial.isNudgeActionStep()
    local absorbButtonStep = Tutorial and Tutorial.isAbsorbButtonStep and Tutorial.isAbsorbButtonStep()
    local absorbDragStep = Tutorial and Tutorial.isAbsorbDragStep and Tutorial.isAbsorbDragStep()
    local freeAbsorbStep = Tutorial and Tutorial.isFreeAbsorbStep and Tutorial.isFreeAbsorbStep()
    local absorbModalStep = Tutorial and Tutorial.isAbsorbModalStep and Tutorial.isAbsorbModalStep()
    local imprintStep = Tutorial and Tutorial.isImprintInspectStep and Tutorial.isImprintInspectStep()
    local coreSelectStep = Tutorial and Tutorial.isCoreSelectStep and Tutorial.isCoreSelectStep()
    local classSkillStep = Tutorial and Tutorial.isClassSkillHoverStep and Tutorial.isClassSkillHoverStep()
    local classChooseStep = Tutorial and Tutorial.isClassChooseStep and Tutorial.isClassChooseStep()
    local shopIntroStep = Tutorial and Tutorial.isShopIntroStep and Tutorial.isShopIntroStep()
    local shopBuyStep = Tutorial and Tutorial.isShopBuyStep and Tutorial.isShopBuyStep()
    local shopReturnStep = Tutorial and Tutorial.isShopReturnStep and Tutorial.isShopReturnStep()
    if winContinue and button == 1 then
      local continued = Tutorial.continueFromWin and Tutorial.continueFromWin()
      if continued then playButtonClickSound() end
      if continued == 'complete' then disableTutorialAndSave() end
      return
    elseif coreSelectStep then
      -- Let the normal core-selection modal handle its own cards/buttons.
    elseif classSkillStep then
      -- Hover-only step: class cards stay visible, but selection is blocked until both skill icons are inspected.
      return
    elseif classChooseStep then
      -- Let the normal class-selection modal handle the chosen card.
    elseif shopIntroStep then
      local overShop = Tutorial and Tutorial.hitTestShopIntro and Tutorial.hitTestShopIntro(ui, lastLayout, vx, vy)
      if not overShop then return end
    elseif shopBuyStep then
      local overItem = Tutorial and Tutorial.hitTestShopBuy and Tutorial.hitTestShopBuy(ui, vx, vy)
      if not overItem then return end
    elseif shopReturnStep then
      local overBattlefield = Tutorial and Tutorial.hitTestBattlefieldReturn
          and Tutorial.hitTestBattlefieldReturn(ui, lastLayout, vx, vy)
      if not overBattlefield then return end
    elseif finalReadyStep then
      local overReady = Tutorial.hitTestBattleReady and Tutorial.hitTestBattleReady(ui, lastLayout, vx, vy)
      if not overReady then
        overReady = render and render.hitTestReadyIcon and lastLayout and lastLayout.right
            and render.hitTestReadyIcon(ui, lastLayout.right, battlefield, loadedAssets, vx, vy)
      end
      local candidate = tooltip and tooltip.candidate
      local rosterClick = candidate and candidate.kind == 'roster' and candidate.ref
      local overAbsorb = hitTestFiremanSpriteAlpha(vx, vy) or hitTestFiremanBackgroundSeatAlpha(vx, vy)
      if overAbsorb then return end
      if not (overReady or rosterClick) then
        -- Empty battlefield clicks should still clear selected units, but this
        -- tutorial step must not reopen other UI such as absorb/shop/core.
        if tooltip and tooltip.mousepressed then tooltip:mousepressed(vx, vy, button) end
        return
      end
    elseif readyStep then
      local overReady = Tutorial.hitTestBattleReady and Tutorial.hitTestBattleReady(ui, lastLayout, vx, vy)
      if not overReady then
        overReady = render and render.hitTestReadyIcon and lastLayout and lastLayout.right
            and render.hitTestReadyIcon(ui, lastLayout.right, battlefield, loadedAssets, vx, vy)
      end
      if not overReady then return end
    elseif positionStep then
      local candidate = tooltip and tooltip.candidate
      local ref = candidate and candidate.kind == 'roster' and candidate.ref or nil
      if not (ref and Tutorial.isTutorialRosterUnit and Tutorial.isTutorialRosterUnit(ref)) then return end
    elseif nudgeStep then
      if button ~= 1 or not hitTestNudgeButton(vx, vy, 2) then return end
    elseif absorbButtonStep then
      local overAbsorb = hitTestFiremanSpriteAlpha(vx, vy) or hitTestFiremanBackgroundSeatAlpha(vx, vy)
      if button ~= 1 or not overAbsorb then return end
    elseif absorbDragStep then
      local candidate = tooltip and tooltip.candidate
      local ref = candidate and candidate.kind == 'roster' and candidate.ref or nil
      if button ~= 1 or not (ref and Tutorial.isAllowedAbsorbVictim and Tutorial.isAllowedAbsorbVictim(ref)) then return end
    elseif freeAbsorbStep then
      local overAbsorb = hitTestFiremanSpriteAlpha(vx, vy) or hitTestFiremanBackgroundSeatAlpha(vx, vy)
      if overAbsorb then return end
    elseif absorbModalStep then
      -- The modal consumes the click; its cancel actions are disabled below.
    elseif imprintStep then
      local candidate = tooltip and tooltip.candidate
      local ref = candidate and candidate.kind == 'roster' and candidate.ref or nil
      if button ~= 2 or not (ref and Tutorial.isArcherUnit and Tutorial.isArcherUnit(ref)) then return end
    elseif not (hitTestSpinStick(vx, vy) and isTutorialSpinAllowed()) then
      return
    end
  end

  -- Allow tooltip-driven UI interactions (e.g., imprint replace buttons)
  if ui and ui.tooltip and ui.tooltip.mousepressed then
    local consumed = ui.tooltip:mousepressed(vx, vy, button)
    if consumed == true then return end
  end

  -- If an imprint selection modal is active, block all other input.
  -- But allow input to pass through if the pause overlay is active on top of it.
  if battlefield and battlefield.imprintModal and battlefield.imprintModal.active then
    if not (ui and ui.pauseOverlayState and ui.pauseOverlayState.active) then
      return
    end
  end

  if menuPlayTransition.active then return end

  do
    local cr = __slotGetCurrentCreditsBackgroundRect and __slotGetCurrentCreditsBackgroundRect(ui, loadedAssets)
    local handled = cr and __slotHandleCreditsTextEditorMousePressed
        and __slotHandleCreditsTextEditorMousePressed(ui, cr.img, cr.x, cr.y, cr.scale, vx, vy, button)
    if handled then
      playButtonClickSound()
      return
    end
  end

  do
    local handled = button == 1
        and _G.Render2 and _G.Render2.handleDpsSandboxTuningMousePressed
        and lastLayout and lastLayout.right
        and _G.Render2.handleDpsSandboxTuningMousePressed(ui, lastLayout.right, loadedAssets, battlefield, vx, vy, button)
    if handled then
      playButtonClickSound()
      return
    end
  end

  do
    local overDpsRow = button == 1
        and _G.Render2 and _G.Render2.hitTestDpsSlotList
        and lastLayout and lastLayout.right
        and _G.Render2.hitTestDpsSlotList(ui, lastLayout.right, loadedAssets, battlefield, vx, vy)
    if overDpsRow then return end
  end

  do
    local overDps = button == 1
        and _G.Render2 and _G.Render2.hitTestDpsButton
        and lastLayout and lastLayout.right
        and _G.Render2.hitTestDpsButton(ui, lastLayout.right, loadedAssets, vx, vy, battlefield)
    if overDps then
      if _G.Render2.toggleDpsWindow then _G.Render2.toggleDpsWindow(ui, battlefield) end
      playButtonClickSound()
      return
    end
  end

  -- Game Over Input Handling
  if battlefield and battlefield.gameOver and ui and ui.gameOverButtons then
    -- Block input if action is already pending
    if ui.pendingGameOverAction then return end

    local r1 = ui.gameOverButtons.replay
    local r2 = ui.gameOverButtons.upgrade
    local r3 = ui.gameOverButtons.main

    local function isHit(r)
      return vx >= r.x and vx < r.x + r.w and vy >= r.y and vy < r.y + r.h
    end

    if r1 and isHit(r1) then
      -- Trigger Restart Animation
      if ui.gameOverButtonState and ui.gameOverButtonState.replay then
        ui.gameOverButtonState.replay.pressed = true
      end
      ui.pendingGameOverAction = 'restart'
      ui.pendingGameOverTimer = 0.15
      return
    end

    if r2 and isHit(r2) then
      -- Trigger Upgrade Animation
      if ui.gameOverButtonState and ui.gameOverButtonState.upgrade then
        ui.gameOverButtonState.upgrade.pressed = true
      end
      ui.pendingGameOverAction = 'upgrade'
      ui.pendingGameOverTimer = 0.15
      -- Store the button center so the circle transition always originates from it.
      ui._pendingGameOverUpgradeCenter = { x = r2.x + r2.w / 2, y = r2.y + r2.h / 2 }
      return
    end

    if r3 and isHit(r3) then
      -- Trigger Menu Animation
      if ui.gameOverButtonState and ui.gameOverButtonState.main then
        ui.gameOverButtonState.main.pressed = true
      end
      ui.pendingGameOverAction = 'menu'
      ui.pendingGameOverTimer = 0.15
      return
    end

    return -- Block other inputs
  end

  if phase == 'upgrade' then
    local vx, vy = toVirtual(x, y)
    if upgradeScene.mousepressed then
      local result = upgradeScene.mousepressed(vx, vy, button)
      if result == 'back' then
        if not upgradeTransition.active then
          setUpgradeTransitionCenterToMenuUpgrade(ui)
          upgradeTransition.state = 'out'
          upgradeTransition.active = true
          upgradeTransition.t = 0
        end
      elseif result and result.action == 'add_originite' then
        mainMenu.addOriginite(result.amount)
      end
    end
    return
  end

  if phase == 'menu' then
    if (ui and ui.menuSettingsOverlayState and ui.menuSettingsOverlayState.open) == true then
      if mainMenu and mainMenu.exitConfirm and mainMenu.exitConfirm.active then
        local action = mainMenu.mousepressed(vx, vy, button)
        if action == 'resetsave' then
          if resetSavedDataFromSettings() then
            ui.menuSettingsOverlayState.open = false
            if Tutorial and Tutorial.stop then Tutorial.stop(ui) end
            phase = 'menu'
            restartGameSession()
            phase = 'menu'
            mainMenu.resetLogoAnim()
            if mainMenu and mainMenu.resetMenuState then mainMenu.resetMenuState(ui) end
          end
        elseif action == 'exit' then
          love.event.quit()
        end
        return
      end
      menuSettingsOverlayMousepressed(vx, vy, button)
      return
    end
    local action = mainMenu.mousepressed(vx, vy, button)
    if action == 'play' or (type(action) == 'table' and action.type == 'play') then
      local stage = 1
      local difficulty = 1
      if type(action) == 'table' then
        stage = tonumber(action.stage or 1) or 1
        difficulty = tonumber(action.difficulty or 1) or 1
      end
      startMenuPlayTransition(stage, difficulty)
    elseif action == 'upgrade' then
      -- Placeholder for upgrade
      print("Upgrade clicked")
    elseif action == 'collection' then
      -- Placeholder for collection
      print("Collection clicked")
    elseif action == 'achievement' then
      -- Placeholder for achievements
      print("Achievement clicked")
    elseif action == 'settings' then
      openMenuSettingsOverlay()
    elseif action == 'exit' then
      love.event.quit()
    elseif action == 'resetsave' then
      if resetSavedDataFromSettings() then
        if ui and ui.menuSettingsOverlayState then ui.menuSettingsOverlayState.open = false end
        if Tutorial and Tutorial.stop then Tutorial.stop(ui) end
        phase = 'menu'
        restartGameSession()
        phase = 'menu'
        mainMenu.resetLogoAnim()
        if mainMenu and mainMenu.resetMenuState then mainMenu.resetMenuState(ui) end
      end
    end
    return
  end

  if button == 1 and battlefield and lastLayout and lastLayout.right
      and _G.__slotHitTestBattleFastForwardButton
      and _G.__slotHitTestBattleFastForwardButton(lastLayout.right, vx, vy) then
    local wasActive = (battlefield.battleFastForward == true)
    battlefield.battleFastForward = not (battlefield.battleFastForward == true)
    ui._battleFastForwardPressState = ui._battleFastForwardPressState or {}
    ui._battleFastForwardPressState.wasActive = wasActive
    do
      local ffCfg = (ui and ui.fastForwardButton) or {}
      local dur = tonumber(ffCfg.pressDur) or 0.10
      if dur < 0 then dur = 0 end
      ui._battleFastForwardPressState.untilTime = love.timer.getTime() + dur
    end
    playButtonClickSound()
    return
  end

  -- Restart confirmation modal click handling (highest priority)
  do
    local stc = ui and ui._restartConfirm
    if stc and stc.active then
      if button ~= 1 then return end
      -- If the modal is sliding out, let clicks pass through once it's off-screen
      if stc.leaving then
        local H = (ui and ui.virtual and ui.virtual.H) or 720
        if (stc.y or (H + 1)) >= (H - 1) then
          stc.active = false
          -- fall through to allow the click to reach the pause overlay buttons
        else
          return
        end
      end
      local vx, vy = toVirtual(x, y)
      local function hit(r)
        return r and vx >= r.x and vx <= r.x + r.w and vy >= r.y and vy <= r.y + r.h
      end
      if hit(stc.rectYes) then
        playButtonClickSound()
        -- Close both confirm and pause overlay, then execute action
        stc.active = false
        if ui and ui.pauseOverlayState then ui.pauseOverlayState.active = false end

        if stc.action == 'resetsave' then
          if resetSavedDataFromSettings() then
            if ui and ui.menuSettingsOverlayState then
              ui.menuSettingsOverlayState.open = false
            end
            if Tutorial and Tutorial.stop then Tutorial.stop(ui) end
            phase = 'menu'
            restartGameSession()
            phase = 'menu'
            mainMenu.resetLogoAnim()
            if mainMenu and mainMenu.resetMenuState then mainMenu.resetMenuState(ui) end
          end
        elseif stc.action == 'mainmenu' then
          saveCurrentProgressNow()
          if Tutorial and Tutorial.stop then Tutorial.stop(ui) end
          phase = 'menu'
          -- Reset game session to ensure clean state when starting again
          restartGameSession()
          -- But force phase back to menu because restartGameSession sets it to 'spin'
          phase = 'menu'
          -- Reset logo animation for re-entry
          mainMenu.resetLogoAnim()
          if mainMenu and mainMenu.resetMenuState then mainMenu.resetMenuState(ui) end
        else
          saveCurrentProgressNow()
          restartGameSession()
          if Tutorial and Tutorial.beginForRun then
            Tutorial.beginForRun(
              (battlefield and (battlefield.stage or battlefield.currentStage)) or 1,
              (battlefield and battlefield.difficulty) or 1,
              ui
            )
          end
        end
        return
      elseif hit(stc.rectNo) then
        playButtonClickSound()
        -- Slide the confirm down smoothly and then deactivate; keep pause overlay open
        stc.leaving = true
        stc.targetY = (ui and ui.virtual and ui.virtual.H or 720) + 10
        -- Optional: clear hit rects to avoid interactions while leaving
        stc.rectYes, stc.rectNo = nil, nil
        return
      else
        -- Consume clicks while confirm is open
        return
      end
    end
  end
  -- Pause overlay click handling (consume clicks on its buttons)
  do
    local st = ui and ui.pauseOverlayState
    if st and st.active then
      local sfxClick = loadedAssets and loadedAssets.audio and loadedAssets.audio.buttonClick
      if button ~= 1 then return end
      -- If play button hovered, treat as ESC toggle (close overlay only)
      if st.playHovered then
        playButtonClickSound()
        st.active = false
        playWoodUpSound()
        st.settingsMode = false
        st._settingsPending = false
        st._settingsT = 0
        return
      end
      -- If replay button hovered, open confirmation modal instead of immediate restart
      if st.replayHovered then
        playButtonClickSound()
        -- Open modal
        local uiAssets = loadedAssets and loadedAssets.ui
        local win = uiAssets and uiAssets.messageWindow
        local ih = (win and win:getHeight()) or 160
        local rc = (ui and ui.restartConfirm) or {}
        local cy = rc.centerY or math.floor(ui.virtual.H * (rc.centerFracY or 0.5) + 0.5)
        local boardOffY = rc.boardOffsetY or 0
        local targetY = math.floor(cy - ih * 0.5 + boardOffY + 0.5)
        ui._restartConfirm = {
          active = true,
          y = ui.virtual.H + 10,
          v = 0,
          targetY = targetY,
          rectYes = nil,
          rectNo = nil,
          action = 'restart',
          prompt = lang.getText('pause_restart_confirm', _G.currentGameLang or 'ko')
        }
        return
      end
      -- If toMain button hovered, open confirmation modal
      if st.toMainHovered then
        playButtonClickSound()
        -- Open modal
        local uiAssets = loadedAssets and loadedAssets.ui
        local win = uiAssets and uiAssets.messageWindow
        local ih = (win and win:getHeight()) or 160
        local rc = (ui and ui.restartConfirm) or {}
        local cy = rc.centerY or math.floor(ui.virtual.H * (rc.centerFracY or 0.5) + 0.5)
        local boardOffY = rc.boardOffsetY or 0
        local targetY = math.floor(cy - ih * 0.5 + boardOffY + 0.5)
        ui._restartConfirm = {
          active = true,
          y = ui.virtual.H + 10,
          v = 0,
          targetY = targetY,
          rectYes = nil,
          rectNo = nil,
          action = 'mainmenu',
          prompt = lang.getText('pause_mainmenu_confirm', _G.currentGameLang or 'ko')
        }
        return
      end
      -- If option button hovered, enter settings immediately (no pending delay)
      -- IMPORTANT: if we're already in settingsMode, do NOT consume the click here;
      -- otherwise it blocks interacting with settings widgets.
      if st.optionHovered and (not st.settingsMode) then
        playButtonClickSound()
        st.settingsMode = true
        st._settingsPending = false
        st._settingsT = 0
        st.settingsPaperT = 0 -- start drop-in animation once
        return
      end

      -- Handle settings widget clicks
      if st.settingsMode then
        local cfgOP = ui and ui.pauseOverlay and ui.pauseOverlay.optionPaperBackground
        local imgOptionPaperBg = loadedAssets and loadedAssets.ui and loadedAssets.ui.optionPaperBackground
        if cfgOP and imgOptionPaperBg then
          local s = cfgOP.scale or 1.0
          local paperW = math.floor(imgOptionPaperBg:getWidth() * s + 0.5)
          local bx = math.floor((ui.virtual.W - paperW) / 2)
          local byBase = math.floor((cfgOP.offsetY or 0) + 0.5)

          -- Recompute drop-in Y offset (same logic as draw)
          local dropDelay = 0.08
          local dropDur = 0.45
          local tPaper = st.settingsPaperT or 0
          local extraY = -40
          if tPaper >= dropDelay then
            local p = math.min(1, (tPaper - dropDelay) / dropDur)
            local pe = 1 - (1 - p) * (1 - p) * (1 - p) -- easeOutCubic
            extraY = -40 * (1 - pe)
          end

          local oy = math.floor((st.y or 0) + 0.5)
          local by = byBase + extraY
          local paperH = math.floor(imgOptionPaperBg:getHeight() * s + 0.5)

          local contentX, contentY, contentW, contentH = computeOptionPaperContentRect(bx, oy + by, paperW, paperH, cfgOP)
          contentX, contentY, contentW, contentH = getSettingsListViewport(contentX, contentY, contentW, contentH)

          local items = getMenuSettingsItems('pause')
          local scrollY = st.settingsScrollY or 0

          if st.langDropdownOpen == true and
              handleSettingsWidgetsClick(vx, vy, contentX, contentY, contentW, contentH, scrollY, items, st) then
            return
          end

          if beginSettingsScrollbarDrag(st, contentX, contentY, contentW, contentH, vx, vy) then
            return
          end

          if handleSettingsWidgetsClick(vx, vy, contentX, contentY, contentW, contentH, scrollY, items, st) then
            return
          end
        end
      end

      -- Other button clicks currently consume without action
      return
    end
  end
  -- Right-click drag of spinstick hit area (sandbox mode only)
  if button == 2 then
    if uiLocked then return end
    local vx, vy = toVirtual(x, y)
    if battlefield and battlefield.sandboxMode and (not battlefield or battlefield.mode ~= 'battle') then
      local stick = loadedAssets and loadedAssets.ui and loadedAssets.ui.spinstick
      if stick and lastLayout and lastLayout.slotPanel then
        local sp             = lastLayout.slotPanel
        local cfg            = (ui and ui.spinstick) or {}
        local baseX          = sp.x + sp.w + (cfg.offsetX or 4)
        local baseY          = sp.y + (cfg.offsetY or 0)
        local drawX          = math.floor(baseX + (spinShake.x or 0) + 0.5)
        local drawY          = math.floor(baseY + (slotBgAnim and slotBgAnim.y or 0) + (spinShake.y or 0) +
          ((ui and ui.slot and ui.slot.stickyOffsetY) or 0) + getJackpotShakeY() + 0.5)
        local exAll          = tonumber(cfg.hitExpandPx or 0) or 0
        local exX            = tonumber(cfg.hitExpandX or exAll) or 0
        local exY            = tonumber(cfg.hitExpandY or exAll) or 0
        local offX           = tonumber(cfg.hitOffsetX or 0) or 0
        local offY           = tonumber(cfg.hitOffsetY or 0) or 0
        local hx0            = drawX + offX
        local hy0            = drawY + offY
        local frameW, frameH = stick.frameW, stick.frameH
        local left           = hx0 - exX
        local top            = hy0 - exY
        local right          = hx0 + frameW + exX
        local bottom         = hy0 + frameH + exY
        if vx >= left and vx <= right and vy >= top and vy <= bottom then
          spinHitRectDrag.active = true
          spinHitRectDrag.ox = vx - left
          spinHitRectDrag.oy = vy - top
          return
        end
      end
    end
    return
  end
  if button ~= 1 then return end
  if uiLocked then return end
  local vx, vy = toVirtual(x, y)
  -- Click on purchased item panels: trigger per-panel pop and a subtle screen shake
  do
    -- Block item clicks if Core Scroll Selection is active (overlay priority)
    local coreActive = (ui and ui._coreSelect and ui._coreSelect.active)
    -- Removed msgActive check to allow item clicks while message is visible
    -- local msgActive = (ui and ui._coreMsg and ui._coreMsg.phase and ui._coreMsg.phase ~= 'idle')

    -- Block item clicks if Settings menu is active
    local settingsActive = (ui and ui.pauseOverlayState and ui.pauseOverlayState.settingsMode)

    local canClick = ui and (not coreActive) and (not settingsActive)

    if canClick then
      local list = ui and ui._itemPurchased
      local imgPanel = backgroundItemPanelImage
      if list and imgPanel and #list > 0 then
        local cfg = (ui and ui.itemInventory) or {}
        local pc = cfg.panel or {}
        local scale = pc.scale or 1
        local iw, ih = imgPanel:getWidth(), imgPanel:getHeight()
        -- Determine anchor
        local baseX, baseY
        if pc.anchor == 'battlefield-bottom-left' and lastLayout and lastLayout.right then
          local r = lastLayout.right
          baseX = (r.x or 0) + (pc.offsetX or 0)
          baseY = (r.y or 0) + (r.h or 0) - ih * scale - (pc.offsetY or 0)
        elseif pc.anchor == 'screen-bottom-left' and ui and ui.virtual then
          baseX = (pc.x or 0) + (pc.offsetX or 0)
          baseY = (ui.virtual.H or 0) - ih * scale - (pc.offsetY or 0)
        else
          baseX = (pc.x or 20)
          baseY = (pc.y or 90)
        end
        local x0 = math.floor(baseX + 0.5)
        local y0 = math.floor(baseY + 0.5)
        local gapX = pc.gapX or 8
        local iw_full = math.floor(iw * scale + 0.5)
        local step = math.floor(iw_full + gapX + 0.5)
        for i = 1, math.min(#list, getItemInventoryCapacity()) do
          local def = list[i]
          if def then
            local slotIndex = i - 1

            -- Stable key for this instance (aligned with draw order)
            local keyArr = ui._itemPurchasedKeys or {}
            local key = keyArr[i] or def
            local dx = x0 + step * slotIndex
            local dy = y0
            -- Rect pre-check then pixel alpha test
            if vx >= dx and vx <= dx + iw * scale and vy >= dy and vy <= dy + ih * scale then
              local okAlpha = false
              if backgroundItemPanelData then
                local lx = (vx - dx) / math.max(0.0001, scale)
                local ly = (vy - dy) / math.max(0.0001, scale)
                if lx >= 0 and ly >= 0 and lx < iw and ly < ih then
                  local _, _, _, a = backgroundItemPanelData:getPixel(math.floor(lx), math.floor(ly))
                  okAlpha = (a or 0) > 0.05
                end
              else
                okAlpha = true
              end
              if okAlpha then
                -- Handle deletion if in delete mode
                if ui and ui._deleteMode then
                  local refund = math.floor(getItemInvestedPrice(def) * getItemRefundRate())
                  jungsu = (jungsu or 0) + refund
                  ui.jungsuBalanceTarget = jungsu
                  if refund > 0 then addJungsuPopup(refund) end

                  -- Add to deleting list for animation
                  ui._itemDeleting = ui._itemDeleting or {}
                  table.insert(ui._itemDeleting, {
                    def = def,
                    x = dx,
                    y = dy,
                    scale = scale,
                    t = 0,
                    dur = 0.5,
                    lastT = love.timer.getTime()
                  })

                  -- Trigger delayed shift for remaining items
                  ui._itemShift = {
                    index = i,              -- Items from this index onwards (which are now shifted left in the array) need to visually wait
                    deletedType = def.type, -- Store type to selectively shift
                    startTime = love.timer.getTime(),
                    delay = 0.5,            -- Wait for delete animation
                    dur = 0.3,              -- Slide duration
                    step = step
                  }

                  -- Remove from purchased list
                  table.remove(list, i)
                  if ui._itemPurchasedKeys then
                    table.remove(ui._itemPurchasedKeys, i)
                  end
                  if battlefield and __slotApplySturdyShieldMaxHp then
                    __slotApplySturdyShieldMaxHp(battlefield)
                  end

                  -- Clear hover definition if we just deleted the hovered item
                  if ui._itemHoverDef == def then
                    ui._itemHoverDef = nil
                  end

                  return
                end

                -- Only allow clicking the currently hovered item (exclusive)
                local onlyDef = ui and ui._itemHoverDef
                if onlyDef and onlyDef ~= def then
                  -- Not the active hovered item; ignore this click target
                else
                  local isStoneItem = def and def.id and type(def.id) == 'string' and def.id:sub(1, 6) == 'stone_'
                  local inBattle = battlefield and battlefield.mode == 'battle'
                  -- Block ALL panel clicks while stone activation overlay is active
                  if ui and ui._stoneActivated and ui._stoneActivated.active then
                    return
                  end
                  -- Purchased item panels stay inactive; fate stone panels are the exception.
                  if not isStoneItem then
                    break
                  end
                  if inBattle then
                    return
                  end
                  -- Ignore clicks while this panel is cooling down
                  do
                    local cds = ui and ui._itemPanelCooldown
                    local cst = cds and (cds[key] or cds[def])
                    if cst and (not cst.done) then
                      return
                    end
                  end
                  local pc2 = (ui and ui.itemInventory and ui.itemInventory.panel) or {}
                  if isStoneItem then
                    -- Keep press feedback for stones too
                    ui._itemPanelClickPop = ui._itemPanelClickPop or {}
                    ui._itemPanelClickPop[key] = { phase = 'wait', t = 0, offsetY = 0, waitSec = 0.08 }
                    -- Panel-shaped ripple + impact shake (same feedback as normal item)
                    ui._itemPanelShapeRipple = ui._itemPanelShapeRipple or {}
                    ui._itemPanelShapeRipple[key] = { t = 0, dur = 0.55 }
                    screenLineShake.active = true
                    screenLineShake.t = 0
                    screenLineShake.dur = 0.09
                    screenLineShake.freq = 22
                    screenLineShake.axis = 'y'
                    screenLineShake.ampPx = 0.9
                    screenLineShake.x, screenLineShake.y = 0, 0
                    -- Stone activation: enter special overlay mode.
                    -- Grey-out everything except slot machine; book shows stone probs;
                    -- next spin forces at least 1 win. Stone is consumed after spin ends.
                    do
                      local stoneKey = def.id:sub(7) -- strip 'stone_' prefix
                      local Stone = require('src.game.stone')
                      local stoneDef = Stone.get(stoneKey)
                      local probs = stoneDef and stoneDef.effect and stoneDef.effect.type == 'unit_spawn_probability'
                          and stoneDef.effect.probabilities or nil
                      ui._stoneActivated = {
                        active = true,
                        t = 0,
                        fadeInDur = 0.5,  -- seconds to grey-out fade in
                        fadeOutDur = 0.4, -- seconds to grey-out fade out
                        phase = 'fadein', -- 'fadein' -> 'active' -> 'spinning' -> 'fadeout' -> done
                        stoneKey = stoneKey,
                        probs = probs,
                        def = def,
                        panelKey = key,
                        panelConfig = pc2,
                      }
                      -- Force at least 1 winner on the next spin
                      if slot then
                        slot.forceWinOnce = true
                      end
                      -- Grant a free spin credit so the stone spin costs nothing
                      freeSpinCredits = math.max(0, (freeSpinCredits or 0)) + 1
                      playStoneSlotModSound()
                    end
                    return
                  end
                  -- Start click-pop animation for this panel
                  ui._itemPanelClickPop = ui._itemPanelClickPop or {}
                  ui._itemPanelClickPop[key] = { phase = 'up', t = 0, offsetY = 0 }
                  -- Start cooldown overlay timer for this panel
                  ui._itemPanelCooldown = ui._itemPanelCooldown or {}
                  -- Prefer the item def's own cooldown; fallback to panel config or 3.0
                  local cdur = (def and def.cooldownSec) or (pc2.cooldown and pc2.cooldown.durSec) or 3.0
                  ui._itemPanelCooldown[key] = { t = 0, dur = cdur }
                  -- Activate the item's actual effect, if defined
                  do
                    local ok, Item = pcall(require, 'src.game.item')
                    if ok and Item and type(Item.activate) == 'function' then
                      Item.activate(def, battlefield, ui) -- apply item
                      if questMod and questMod.onItemUsed then questMod.onItemUsed() end
                      -- Panel-shaped ripple state (will render behind panel using its sprite mask)
                      ui._itemPanelShapeRipple = ui._itemPanelShapeRipple or {}
                      ui._itemPanelShapeRipple[key] = { t = 0, dur = 0.55 }
                      -- Gentle micro-shake (reduced amplitude for premium subtle feel)
                      screenLineShake.active = true
                      screenLineShake.t = 0
                      screenLineShake.dur = 0.09
                      screenLineShake.freq = 22
                      screenLineShake.axis = 'y'
                      screenLineShake.ampPx = 0.9
                      screenLineShake.x, screenLineShake.y = 0, 0
                    end
                  end
                  -- (Removed second generic shake to avoid double stacking with impact shake)
                  return
                end
              end
            end
          end
        end
      end
    end
  end
  -- Block all other interactions while core selection modal is open
  if ui and ui._coreSelect and ui._coreSelect.active then
    -- If modal is open, handle Back/Reroll buttons first
    if render and render.hitTestCoreSelectButtons then
      local which = render.hitTestCoreSelectButtons(ui, loadedAssets, vx, vy)
      if which == 'back' and ui._coreSelect.mode == 'detail' then
        ui._coreSelect._discardConfirm = nil
        ui._coreSelect.active = false
        ui._coreSelect = nil
        return
      elseif which == 'reroll' then
        if Tutorial and Tutorial.isRunning and Tutorial.isRunning() then
          return
        end
        -- Reroll offers and restart scroll animations
        local ok, Cores = pcall(require, 'src.game.cores')
        if ok and Cores and Cores.offer then
          local coreSelectOrder = (coreSelectionsMade or 0) + 1
          local defaultRerollCost = 1
          local rawRerollCost = ui._coreSelect.rerollCost
          if rawRerollCost == nil then rawRerollCost = ui._coreSelectRerollCost end
          if rawRerollCost == nil then rawRerollCost = defaultRerollCost end
          local rerollCost = math.max(0, math.floor(tonumber(rawRerollCost) or defaultRerollCost))
          local usesUpgradeFreeReroll = ui._coreSelect._usesUpgradeFreeReroll == true and (coreFreeRerollsRemaining or 0) > 0
          local paidRerollCost = math.max(0, math.floor(tonumber(ui._coreSelect._paidRerollCost or defaultRerollCost) or defaultRerollCost))
          if (not usesUpgradeFreeReroll) and (jungsu or 0) < rerollCost then
            ui._coreSelect._rerollDenyT = love.timer.getTime()
            return
          end
          local list = Cores.offer(3, coreSelectOrder, hasFirstCoreUncommonGuarantee())
          local nextOffers = { list[1], list[2], list[3] }
          local hasAny = false
          for i = 1, 3 do
            if nextOffers[i] then
              hasAny = true; break
            end
          end
          if hasAny then
            if usesUpgradeFreeReroll then
              coreFreeRerollsRemaining = math.max(0, (coreFreeRerollsRemaining or 0) - 1)
            else
              jungsu = math.max(0, (jungsu or 0) - rerollCost)
            end
            displayJungsu = jungsu
            ui.jungsuBalance = displayJungsu
            ui.jungsuBalanceTarget = jungsu
            ui._coreSelect.rerollCost = (usesUpgradeFreeReroll and paidRerollCost or rerollCost) + 1
            ui._coreSelect._paidRerollCost = ui._coreSelect.rerollCost
            ui._coreSelect._usesUpgradeFreeReroll = false
            ui._coreSelectRerollCost = ui._coreSelect.rerollCost
            ui._coreSelect.offers = nextOffers
            -- Update per-wave cache so reopening in the same wave shows this rerolled set
            local curWid = (battlefield and battlefield.wave and battlefield.wave.id) or 0
            ui._coreSelectOffersCache = { waveId = curWid, order = coreSelectOrder, offers = ui._coreSelect.offers }
            ui._coreSelect.startT = love.timer.getTime()
            ui._coreSelect.left = nil
            ui._coreSelect.mid = nil
            ui._coreSelect.right = nil
            ui._coreSelect._rerollDenyT = nil
          else
            -- No valid offers -> close modal
            ui._coreSelect.active = false
            ui._coreSelect = nil
          end
        end
        return
      elseif which == 'discard' then
        -- Discard the core shown in the detail modal
        local sel = ui._coreSelect
        if not (sel and sel._discardConfirm == true) then
          if sel then
            sel._discardConfirm = true
            sel._discardConfirmT = love.timer.getTime()
          end
          return
        end
        local def = sel and sel.offers and sel.offers[2]
        if def then
          local ok, Cores = pcall(require, 'src.game.cores')
          if ok and Cores and Cores.remove then
            Cores.remove(def)
          end
          -- Award 정수 based on discarded core rarity: U=1, R=2, L=3
          do
            local rarity = def.rarity or def.tier or nil
            local gain = 0
            if rarity == 'U' then
              gain = 1
            elseif rarity == 'R' then
              gain = 2
            elseif rarity == 'L' then
              gain = 3
            end
            if gain > 0 then
              jungsu = (jungsu or 0) + gain
              ui.jungsuBalanceTarget = jungsu
              if questMod and questMod.onEssenceChange then questMod.onEssenceChange(jungsu) end
              addJungsuPopup(gain)
            end
          end
        end
        ui._coreSelect.active = false
        ui._coreSelect = nil
        return
      end
    end
    -- Detail modal: ignore clicks on the scroll itself; only Back/Discard buttons perform actions
    if ui._coreSelect and ui._coreSelect.mode == 'detail' then
      return
    end
    -- Then allow clicking on a scroll card to select (disabled during battle/spin)
    if render and render.hitTestCoreSelectChoice then
      if (slot and slot.spin and slot.spin.active) or (battlefield and battlefield.mode == 'battle') then
        return
      end
      local choice = render.hitTestCoreSelectChoice(ui, loadedAssets, vx, vy)
      if choice then
        local offers = ui._coreSelect and ui._coreSelect.offers
        local def = offers and offers[choice]
        if def then
          local ok, Cores = pcall(require, 'src.game.cores')
          if ok and Cores then
            -- Prevent selection if at max equipped cores; trigger a short shake on the tapped scroll
            local getActive = Cores.getActive
            local activeList = (getActive and getActive()) or {}
            local curCount = (type(activeList) == 'table') and #activeList or 0
            local maxCap = (ui and ui.coreCountDisplay and ui.coreCountDisplay.max) or 8
            if curCount >= maxCap then
              if ui and ui._coreSelect then
                local which = (choice == 1 and 'left') or (choice == 2 and 'mid') or 'right'
                ui._coreSelect._denyShake = {
                  which = which,
                  t0 = love.timer.getTime(),
                  dur = 0.35,
                  amp = 3,
                  freq = 14
                }
              end
              return
            end
            if Cores.select then
              local wid = (battlefield and battlefield.wave and battlefield.wave.id or 0) + 1
              Cores.select(def, wid)
              coreSelectionsMade = (coreSelectionsMade or 0) + 1
              ui._coreSelectRerollCost = nil
            end
          end
        end
        -- Close modal and dismiss message overlay
        ui._coreSelect.active = false
        ui._coreSelect = nil
        if ui then ui._coreSelectOffersCache = nil end
        if ui._coreMsg then
          ui._coreMsg.phase = 'leave'; ui._coreMsg.startT = love.timer.getTime()
        end
        resetCoreSpinCountdownAfterSelection()
        if Tutorial and Tutorial.onCoreSelected then Tutorial.onCoreSelected(ui) end
        return
      end
    end
    -- Block all other clicks if modal is active
    return
  end
  -- Core scroll message click: open core selection modal when message is visible
  do
    local msgVisible = ui and ui._coreMsg and ui._coreMsg.phase and ui._coreMsg.phase ~= 'idle'
    if msgVisible then
      if render and render.hitTestCoreScroll and render.hitTestCoreScroll(ui, loadedAssets, vx, vy) then
        openCoreSelectModal()
        return
      end
    end
  end
  -- Clicking an equipped core icon (in the bar) opens a detail modal for that core (single scroll, no hover)
  -- Battlefield section/shop icon clicks: toggle shop mode and hide/show battlefield sprites
  do
    local inGame = (phase == 'spin' or phase == 'prep' or phase == 'battle')
    -- Block battlefield/shop icon clicks if core selection modal is active
    local blockBfIcons = (ui and ui._coreSelect and ui._coreSelect.active) and true or false
    if isTutorialSlotStepActive()
        and not (Tutorial and Tutorial.isShopIntroStep and Tutorial.isShopIntroStep())
        and not (Tutorial and Tutorial.isShopReturnStep and Tutorial.isShopReturnStep()) then
      blockBfIcons = true
    end

    if inGame and (not blockBfIcons) and render and render.hitTestBattlefieldSectionIcons and lastLayout and lastLayout.right then
      -- Always run hit-test so deny-shake can trigger during countdown/battle.
      local which = render.hitTestBattlefieldSectionIcons(ui, lastLayout.right, loadedAssets, vx, vy)
      local inBattle = (battlefield and battlefield.mode == 'battle') or false
      -- If in battle and a mode icon area was clicked, manually trigger deny-shake and exit.
      if inBattle and (which == 'shop' or which == 'stone') then
        local cfg = ui and ui.battlefieldSections or {}
        local cycles = (cfg.preBattleClickShakeCycles or 2)
        local freq = (cfg.preBattleClickShakeHz or 10)
        ui._bfSecDenyShake = ui._bfSecDenyShake or {}
        ui._bfSecDenyShake[which] = {
          t0 = love.timer.getTime(),
          dur = math.max(0.05, cycles / math.max(0.001, freq)),
          amp = (cfg.preBattleClickShakeAmp or 2),
          freq = freq,
        }
        return
      end
      -- Toggle only when not in battle; hitTest already blocks during countdown/lock and triggers shake.
      if which == 'shop' and (not inBattle) then
        ui.shopNotification = false
        ui._shopMode = true
        ui._stoneMode = false
        if Tutorial and Tutorial.onShopIntroOpened then Tutorial.onShopIntroOpened() end
        if Tutorial and Tutorial.isRunning and Tutorial.isRunning() then
          if (jungsu or 0) <= 2 then
            jungsu = 2
            displayJungsu = jungsu
            ui.jungsuBalance = displayJungsu
            ui.jungsuBalanceTarget = jungsu
            if questMod and questMod.onEssenceChange then questMod.onEssenceChange(jungsu) end
          end
        end
        if shopkeeper then
          shopkeeper.anim = { t = 0, frame = 1, phase = 'play' }
        end
        -- Clear any roster-unit hover/tooltip immediately when entering shop
        -- so hover outline/tooltip can't visually carry over.
        if ui and ui.tooltip then
          local tt = ui.tooltip
          tt.locked = false
          tt.state = 'IDLE'
          tt.target = nil
          tt.candidate = nil
          tt.fade = 0
          tt.pinSide = nil
          tt.hoverT = 0
          tt.hideT = 0
          tt.crossPrevLayout = nil
          tt.crossPrevInfo = nil
          tt.crossT = 0
          tt._predActive = false
          tt._predSrcSym = nil
          tt._predTarget = nil
          tt._predTargetSym = nil
          tt._heldRef = nil
          tt._heldSym = nil
        end
        -- Initialize item shop offers lazily when entering shop mode
        do
          local wid = (battlefield and battlefield.wave and battlefield.wave.id) or 0
          -- Refresh offers only every 2 waves (1-2 share, 3-4 share, ...)
          local shopCycle = math.max(0, math.floor((wid - 1) / 2))
          -- Only regenerate if cycle changed (and not pre-loaded for next cycle) or offers missing
          -- Allow _itemOfferCycleId to be shopCycle + 1 (pre-loaded by coreScrollMessage)
          local isFuture = (ui._itemOfferCycleId == shopCycle + 1)
          if ((ui._itemOfferCycleId ~= shopCycle) and (not isFuture)) or (not ui._itemOffers) or (#ui._itemOffers == 0) then
            local ok, Item = pcall(require, 'src.game.item')
            if ok and Item and Item.offer then
              local offers = Item.offer(3, wid, ui._itemPurchased) or {}
              -- Ensure array holes are nil but table exists
              ui._itemOffers = offers
              ui._itemOfferCycleId = shopCycle
              -- Reset per-cycle purchase state so previously greyed slots clear on new batch
              ui._itemShopPurchased = {}
              -- Reset reroll cost every 2-wave shop cycle.
              ui._itemRerollCost = getItemShopInitialRerollCost()
              ui._freeRerollPending = false
            else
              ui._itemOffers = {}
              ui._itemOfferCycleId = shopCycle
              ui._itemShopPurchased = {}
              ui._itemRerollCost = getItemShopInitialRerollCost()
              ui._freeRerollPending = false
            end
          end
        end
        if Tutorial and Tutorial.prepareShopOffers then Tutorial.prepareShopOffers(ui) end
        return
      elseif which == 'stone' and (not inBattle) then
        ui._shopMode = false
        ui._stoneMode = true
        return
      elseif which == 'battlefield' then
        if ui and (ui._shopMode or ui._stoneMode) and (not inBattle) then
          ui._shopMode = false
          ui._stoneMode = false
          ui._deleteMode = false -- Auto-cancel delete mode when leaving shop
          if Tutorial and Tutorial.onBattlefieldReturned then Tutorial.onBattlefieldReturned() end
          return
        end
      end
    end
  end
  -- Stone quest card click: claim completed quest
  do
    if ui and ui._stoneMode and ui._stoneQuestCardHitAreas then
      for idx, area in pairs(ui._stoneQuestCardHitAreas) do
        if area.canClaim and area.stoneDef then
          if vx >= area.x and vx < area.x + area.w and vy >= area.y and vy < area.y + area.h then
            local stoneDef = area.stoneDef
            -- Add to item panel (same as shop purchase)
            ui._itemPurchased = ui._itemPurchased or {}
            local rawName = stoneDef.name
            local displayName = rawName:match("^(.-)%s*%(") or rawName
            local newItem = {
              id = 'stone_' .. stoneDef.key,
              name = displayName,
              icon = stoneDef.icon,
              type = 'ACTIVE',
              level = 1,
              desc = stoneDef.desc or '',
              rarity = 'C',
              iconScale = 2,
            }
            -- Check if already owned (stack level)
            local existingItem = nil
            for _, item in ipairs(ui._itemPurchased) do
              if item.id == newItem.id then
                existingItem = item
                break
              end
            end
            if (not existingItem) and #ui._itemPurchased >= getItemInventoryCapacity() then
              ui._itemPanelShake = { active = true, t = 0 }
              return
            end
            -- Increment owned stone count after confirming the item can fit or stack
            ui._ownedStones = ui._ownedStones or { 0, 0, 0 }
            ui._ownedStones[idx] = (ui._ownedStones[idx] or 0) + 1
            if existingItem then
              existingItem.level = (existingItem.level or 1) + 1
            else
              table.insert(ui._itemPurchased, newItem)
              ui._itemPurchasedKeys = ui._itemPurchasedKeys or {}
              ui._itemPanelNextId = (ui._itemPanelNextId or 0) + 1
              local newKey = 'p' .. tostring(ui._itemPanelNextId)
              table.insert(ui._itemPurchasedKeys, newKey)
              -- Drop animation
              do
                ui._itemPanelDrop = ui._itemPanelDrop or {}
                local pc = (ui and ui.itemInventory and ui.itemInventory.panel) or {}
                local startOff = (pc.dropStartOffsetPx ~= nil) and pc.dropStartOffsetPx or -((pc.dropOffsetPx or 16))
                ui._itemPanelDrop[newKey] = { t = 0, dur = (pc.dropDur or 0.35), start = startOff }
              end
            end
            -- Reset quest progress after claiming
            local Stone = require('src.game.stone')
            local qNum = ui._stoneQuests and ui._stoneQuests[stoneDef.key]
            local qDef = Stone.getQuestDef(stoneDef.key, qNum)
            if qDef then
              qDef.current = 0
              qDef.completed = false
            end
            -- Re-roll a new quest for this stone
            local questState = {}
            if battlefield then
              questState.wave = battlefield.wave and battlefield.wave.id or 1
              questState.essence = battlefield.essence or 0
            end
            questState.activeQuests = {}
            if ui._stoneQuests then
              for k, v in pairs(ui._stoneQuests) do
                if k ~= stoneDef.key then
                  questState.activeQuests[k] = v
                end
              end
            end
            ui._stoneQuests[stoneDef.key] = Stone.getRandomQuestNumber(stoneDef.key, questState)
            return
          end
        end
      end
    end
  end
  -- Sandbox: stone quest progress +/- buttons
  do
    if ui and ui._stoneMode and battlefield and battlefield.sandboxMode and ui._stoneQuestSandboxBtns then
      local Stone = require('src.game.stone')
      local allStones = Stone.getAll()
      for idx, btns in pairs(ui._stoneQuestSandboxBtns) do
        local stoneDef = allStones[idx]
        if stoneDef then
          local qNum = ui._stoneQuests and ui._stoneQuests[stoneDef.key]
          local qDef = Stone.getQuestDef(stoneDef.key, qNum)
          if qDef then
            if btns.plus then
              local b = btns.plus
              if vx >= b.x and vx < b.x + b.w and vy >= b.y and vy < b.y + b.h then
                qDef.current = math.min(qDef.target, (qDef.current or 0) + 1)
                qDef.completed = (qDef.current >= qDef.target)
                return
              end
            end
            if btns.minus then
              local b = btns.minus
              if vx >= b.x and vx < b.x + b.w and vy >= b.y and vy < b.y + b.h then
                qDef.current = math.max(0, (qDef.current or 0) - 1)
                qDef.completed = (qDef.current >= qDef.target)
                return
              end
            end
          end
        end
      end
    end
  end
  -- Item shop interactions while in shop mode: buy and reroll
  do
    -- Block item shop interactions if core selection modal is active
    local blockItem = (ui and ui._coreSelect and ui._coreSelect.active) and true or false

    if (not blockItem) and ui and ui._shopMode and render and render.hitTestItemShopSlots then
      local hit = render.hitTestItemShopSlots(ui, loadedAssets, vx, vy)
      if hit and hit.kind == 'sell' then
        local idx = hit.index or 0
        local offers = ui._itemOffers or {}
        local def = offers[idx]
        if not def then
          return
        end
        ui._itemShopPurchased = ui._itemShopPurchased or {}
        -- If already purchased this slot in current cycle, ignore click
        if ui._itemShopPurchased[idx] then
          return
        end

        -- Check if inventory is full (base 6 usable item panels; upgrades can unlock broken slots)
        ui._itemPurchased = ui._itemPurchased or {}

        local existingItem = nil
        for _, item in ipairs(ui._itemPurchased) do
          if item.id == def.id then
            existingItem = item
            break
          end
        end

        if (not existingItem) and #ui._itemPurchased >= getItemInventoryCapacity() then
          -- Trigger deny shake for this specific slot
          ui._itemShopDenyShake = ui._itemShopDenyShake or {}
          ui._itemShopDenyShake[idx] = { t = 0, dur = 0.4, amp = 2, freq = 13 }
          return
        end

        local purchasePrice = getItemPurchasePrice(def, existingItem)
        if def and purchasePrice and jungsu >= purchasePrice then
          -- Pay with 정수 and acquire (record purchase, keep slot but mark as purchased)
          jungsu = math.max(0, jungsu - purchasePrice)
          ui.jungsuBalanceTarget = jungsu
          if questMod and questMod.onEssenceChange then questMod.onEssenceChange(jungsu) end
          if purchasePrice > 0 then addJungsuPopup(-purchasePrice) end
          ui._itemPurchased = ui._itemPurchased or {}

          if existingItem then
            existingItem.level = (existingItem.level or 1) + 1
            if existingItem.updateEffectString then existingItem:updateEffectString() end
          else
            local newItem = {}
            for k, v in pairs(def) do newItem[k] = v end
            newItem.level = 1
            if newItem.updateEffectString then newItem:updateEffectString() end
            table.insert(ui._itemPurchased, newItem)
            -- Maintain per-instance keys aligned with purchased list order
            ui._itemPurchasedKeys = ui._itemPurchasedKeys or {}
            ui._itemPanelNextId = (ui._itemPanelNextId or 0) + 1
            local newKey = 'p' .. tostring(ui._itemPanelNextId)
            table.insert(ui._itemPurchasedKeys, newKey)
            -- Initialize per-item drop animation with configurable start/end offsets
            do
              ui._itemPanelDrop = ui._itemPanelDrop or {}
              local pc = (ui and ui.itemInventory and ui.itemInventory.panel) or {}
              local startOff = (pc.dropStartOffsetPx ~= nil) and pc.dropStartOffsetPx or -((pc.dropOffsetPx or 16))
              ui._itemPanelDrop[newKey] = { t = 0, dur = (pc.dropDur or 0.35), start = startOff }
            end
          end
          if battlefield and __slotApplySturdyShieldMaxHp then
            __slotApplySturdyShieldMaxHp(battlefield)
          end

          -- Mark this shop slot as purchased so it can be rendered greyed-out
          ui._itemShopPurchased[idx] = true
          ui._itemOffers = offers
          if Tutorial and Tutorial.onShopItemPurchased then
            Tutorial.onShopItemPurchased(def, idx, ui)
          end
          if questMod and questMod.onShopUsed then questMod.onShopUsed() end
        else
          -- Optional: could add a deny-shake here; for now, just ignore
        end
        return
      elseif hit and hit.kind == 'delete' then
        ui._deleteMode = not ui._deleteMode
        if ui._deleteMode then
          -- Start shake animation for existing panels
          ui._itemPanelShake = { active = true, t = 0 }
        else
          ui._itemPanelShake = nil
        end
        return
      elseif hit and hit.kind == 'reroll' then
        if Tutorial and Tutorial.isRunning and Tutorial.isRunning() then
          return
        end
        local cost = (ui and ui._itemRerollCost) or getItemShopInitialRerollCost()
        local isFree = (ui and ui._freeRerollPending == true)
        local finalCost = isFree and 0 or cost

        if jungsu >= finalCost then
          if finalCost > 0 then
            jungsu = math.max(0, jungsu - finalCost)
            ui.jungsuBalanceTarget = jungsu
            if questMod and questMod.onEssenceChange then questMod.onEssenceChange(jungsu) end
            addJungsuPopup(-(finalCost))
          end
          -- Consume free reroll if used
          if isFree then ui._freeRerollPending = false end

          local ok, Item = pcall(require, 'src.game.item')
          if ok and Item and Item.offer then
            local wid = (battlefield and battlefield.wave and battlefield.wave.id) or 0
            local forcedItemId = (battlefield and battlefield.sandboxMode)
                and ui._sandboxForcedNextItemId or nil
            local list = Item.offer(3, wid, ui._itemPurchased, forcedItemId) or {}
            ui._itemOffers = list
            if forcedItemId then ui._sandboxForcedNextItemId = nil end
            -- Reroll resets purchase state within same cycle
            ui._itemShopPurchased = {}
            -- Increment reroll cost by 1 for next reroll (only if it wasn't a free reroll)
            if not isFree then
              ui._itemRerollCost = cost + 1
            end
            if questMod and questMod.onShopUsed then questMod.onShopUsed() end
          end
        else
          -- Not enough coins: ignore for now
        end
        return
      end
    end
  end

  -- Clicking an equipped core icon (in the bar) opens a detail modal for that core (single scroll, no hover)
  do
    -- Disable core detail opening from inventory while spinning or during battle
    if (slot and slot.spin and slot.spin.active) or (battlefield and battlefield.mode == 'battle') then
      -- skip inventory core clicks
    elseif ui and ui._coreSelect and ui._coreSelect.active then
      -- skip inventory core clicks if modal is active
    elseif ui and ui._equippedCoreRects and #ui._equippedCoreRects > 0 then
      local mx, my = vx, vy
      for _, r in ipairs(ui._equippedCoreRects) do
        -- Per-pixel alpha test using stored center and scale
        local cx, cy = r.cx, r.cy
        local sx, sy = r.sx, r.sy
        local iw, ih = r.iw, r.ih
        local idata = r.idata
        if idata and iw and ih and sx and sy then
          -- Map mouse to sprite local coords centered at (0,0)
          local lx = (mx - cx) / sx
          local ly = (my - cy) / sy
          local px = math.floor(lx + iw * 0.5 + 0.0)
          local py = math.floor(ly + ih * 0.5 + 0.0)
          if px >= 0 and py >= 0 and px < iw and py < ih then
            local _, _, _, a = idata:getPixel(px, py)
            if (a or 0) > 0.05 then
              -- Open detail modal for this core
              local def = r.def
              -- Open detail modal setup (original simplified behavior)
              ui._coreSelect = { active = true, mode = 'detail', startT = love.timer.getTime(), offers = { nil, def, nil } }
              return
            end -- if alpha > threshold
          end   -- if within pixel bounds
        end     -- if idata and dimensions
      end       -- for each equipped core rect
    end         -- elseif equipped core rects available
  end           -- do (equipped core icon click handling)
  -- Start Battle button removed: no UI click handling
  -- Modal handling (e.g., class selection) has highest priority
  if battlefield and battlefield.handleClick and not (ui and ui._stoneActivated and ui._stoneActivated.active) then
    if lastLayout and lastLayout.right then
      local consumed = battlefield:handleClick(vx, vy, lastLayout.right)
      if consumed then return end
    end
  end
  -- Sandbox: handle clicks on slot-side next-win-lines control (avoid adding battlefield buttons)
  do
    if battlefield and battlefield.sandboxMode and battlefield.mode ~= 'battle' then
      local rects = getSandboxNextLinesRects()
      if rects then
        local function hit(r)
          return vx >= r.x and vx <= r.x + r.w and vy >= r.y and vy <= r.y + r.h
        end
        if hit(rects.minus) then
          local cur = tonumber(slot.sandboxNextWinLines or 0) or 0
          cur = math.max(0, math.min(5, math.floor(cur)))
          cur = math.max(0, cur - 1)
          slot.sandboxNextWinLines = cur
          return
        elseif hit(rects.plus) then
          local cur = tonumber(slot.sandboxNextWinLines or 0) or 0
          cur = math.max(0, math.min(5, math.floor(cur)))
          cur = math.min(5, cur + 1)
          slot.sandboxNextWinLines = cur
          return
        end
        -- Symbol picker clicks (W/A/S/M/H/D and '랜덤')
        do
          local p = slot and slot._sandboxSymbolPicker
          if p then
            -- Click on one of the symbol buttons in the row
            if vx >= p.x and vx <= p.x + p.w and vy >= p.y and vy <= p.y + p.h then
              local rel = vx - p.x
              local step = p.btnW + p.gap
              local idx = math.floor(rel / step) + 1
              if idx >= 1 and idx <= #p.symbols then
                -- Ensure we're not in the gap area by verifying inside the button's box
                local bx = p.x + (idx - 1) * step
                if vx <= bx + p.btnW then
                  slot.sandboxNextWinSymbol = p.symbols[idx]
                  return
                end
              end
            end
            -- Click on the '랜덤' button to clear selection
            if vx >= p.randX and vx <= p.randX + p.randW and vy >= p.y and vy <= p.y + p.h then
              slot.sandboxNextWinSymbol = nil
              return
            end
          end
        end
        -- Rarity picker clicks (일반/고급/희귀/전설/프리즘 and '랜덤')
        do
          local p = slot and slot._sandboxRarityPicker
          if p then
            if vx >= p.x and vx <= p.x + p.w and vy >= p.y and vy <= p.y + p.h then
              local rel = vx - p.x
              local step = p.btnW + p.gap
              local idx = math.floor(rel / step) + 1
              if idx >= 1 and idx <= #p.items then
                local bx = p.x + (idx - 1) * step
                if vx <= bx + p.btnW then
                  slot.sandboxNextWinGrade = p.items[idx].key
                  return
                end
              end
            end
            if vx >= p.randX and vx <= p.randX + p.randW and vy >= p.y and vy <= p.y + p.h then
              slot.sandboxNextWinGrade = nil
              return
            end
          end
        end
        -- Grade probability control clicks. +/- changes selected grade weight by 5%.
        do
          local p = slot and slot._sandboxGradeProbControl
          if p and battlefield then
            local function hit(r)
              return r and vx >= r.x and vx <= r.x + r.w and vy >= r.y and vy <= r.y + r.h
            end
            if hit(p.prev) then
              if battlefield.cycleSandboxGradeWeightKey then battlefield:cycleSandboxGradeWeightKey(-1) end
              return
            elseif hit(p.next) then
              if battlefield.cycleSandboxGradeWeightKey then battlefield:cycleSandboxGradeWeightKey(1) end
              return
            elseif hit(p.minus) then
              if battlefield.adjustSandboxGradeWeight then
                battlefield:adjustSandboxGradeWeight(battlefield.sandboxGradeWeightKey, -0.05)
              end
              return
            elseif hit(p.plus) then
              if battlefield.adjustSandboxGradeWeight then
                battlefield:adjustSandboxGradeWeight(battlefield.sandboxGradeWeightKey, 0.05)
              end
              return
            elseif hit(p.reset) then
              if battlefield.resetSandboxGradeWeights then battlefield:resetSandboxGradeWeights() end
              return
            end
          end
        end
      end
      -- Core equip control clicks
      do
        local rects2 = getSandboxCoreEquipRects()
        if rects2 then
          local function hit(r)
            return vx >= r.x and vx <= r.x + r.w and vy >= r.y and vy <= r.y + r.h
          end
          -- Ensure ids & idx are initialized
          battlefield._coreIds = battlefield._coreIds or (function()
            local ok, Cores = pcall(require, 'src.game.cores')
            local ids = (ok and Cores and Cores.getIds and Cores.getIds()) or {}
            return (#ids > 0) and ids or { '01' }
          end)()
          battlefield._coreIdx = math.max(1, math.floor(battlefield._coreIdx or 1))
          if battlefield._coreIdx > #battlefield._coreIds then battlefield._coreIdx = #battlefield._coreIds end
          if hit(rects2.minus) then
            battlefield._coreIdx = battlefield._coreIdx - 1
            if battlefield._coreIdx < 1 then battlefield._coreIdx = #battlefield._coreIds end
            return
          elseif hit(rects2.plus) then
            battlefield._coreIdx = battlefield._coreIdx + 1
            if battlefield._coreIdx > #battlefield._coreIds then battlefield._coreIdx = 1 end
            return
          elseif hit(rects2.equip) then
            local id = battlefield._coreIds[battlefield._coreIdx]
            if id then
              local ok, Cores = pcall(require, 'src.game.cores')
              if ok and Cores and Cores.getById and Cores.select then
                local def = Cores.getById(id)
                if def then
                  local wid = (battlefield and battlefield.wave and battlefield.wave.id or 0) + 1
                  Cores.select(def, wid)
                end
              end
            end
            return
          elseif rects2.alert and hit(rects2.alert) then
            if SuddenDeathAlertBanner and SuddenDeathAlertBanner.sandboxTrigger then
              SuddenDeathAlertBanner.sandboxTrigger(ui, battlefield)
            end
            return
          end
        end
      end
      -- Select the item guaranteed on the next successful shop reroll.
      do
        local rects4 = getSandboxNextItemRects()
        if rects4 and battlefield then
          local function hit(r)
            return r and vx >= r.x and vx <= r.x + r.w and vy >= r.y and vy <= r.y + r.h
          end
          local ok, Item = pcall(require, 'src.game.item')
          local defs = (ok and Item and Item.getAll and Item.getAll()) or {}
          if #defs > 0 then
            battlefield._sandboxItemIndex = math.max(1,
              math.min(#defs, math.floor(battlefield._sandboxItemIndex or 1)))
            if hit(rects4.minus) then
              battlefield._sandboxItemIndex = battlefield._sandboxItemIndex - 1
              if battlefield._sandboxItemIndex < 1 then battlefield._sandboxItemIndex = #defs end
              ui._sandboxForcedNextItemId = defs[battlefield._sandboxItemIndex].id
              return
            elseif hit(rects4.plus) then
              battlefield._sandboxItemIndex = battlefield._sandboxItemIndex + 1
              if battlefield._sandboxItemIndex > #defs then battlefield._sandboxItemIndex = 1 end
              ui._sandboxForcedNextItemId = defs[battlefield._sandboxItemIndex].id
              return
            elseif hit(rects4.clear) then
              ui._sandboxForcedNextItemId = nil
              return
            end
          end
        end
      end
      -- Handle clicks for sandbox 정수 control
      do
        local r2 = getSandboxJungsuRects()
        if r2 then
          -- minus
          if vx >= r2.minus.x and vx <= r2.minus.x + r2.minus.w and vy >= r2.minus.y and vy <= r2.minus.y + r2.minus.h then
            ui._sandboxJungsuAmt = math.max(0,
              (ui._sandboxJungsuAmt or 1) - (love.keyboard.isDown('lshift', 'rshift') and 10 or 1))
            return
          end
          -- plus
          if vx >= r2.plus.x and vx <= r2.plus.x + r2.plus.w and vy >= r2.plus.y and vy <= r2.plus.y + r2.plus.h then
            ui._sandboxJungsuAmt = math.min(9999,
              (ui._sandboxJungsuAmt or 1) + (love.keyboard.isDown('lshift', 'rshift') and 10 or 1))
            return
          end
          -- add
          if vx >= r2.add.x and vx <= r2.add.x + r2.add.w and vy >= r2.add.y and vy <= r2.add.y + r2.add.h then
            local add = math.max(0, math.floor((ui._sandboxJungsuAmt or 0) + 0))
            if add > 0 then
              jungsu = (jungsu or 0) + add
              ui.jungsuBalanceTarget = jungsu
              addJungsuPopup(add)
            end
            return
          end
        end
      end
      -- Handle clicks for sandbox gold control
      do
        local r3 = getSandboxGoldRects()
        if r3 then
          local step = love.keyboard.isDown('lshift', 'rshift') and 100 or 10
          if vx >= r3.minus.x and vx <= r3.minus.x + r3.minus.w and vy >= r3.minus.y and vy <= r3.minus.y + r3.minus.h then
            ui._sandboxGoldAmt = math.max(0, (ui._sandboxGoldAmt or 100) - step)
            return
          end
          if vx >= r3.plus.x and vx <= r3.plus.x + r3.plus.w and vy >= r3.plus.y and vy <= r3.plus.y + r3.plus.h then
            ui._sandboxGoldAmt = math.min(999999, (ui._sandboxGoldAmt or 100) + step)
            return
          end
          if vx >= r3.add.x and vx <= r3.add.x + r3.add.w and vy >= r3.add.y and vy <= r3.add.y + r3.add.h then
            local add = math.max(0, math.floor((ui._sandboxGoldAmt or 0) + 0))
            if add > 0 then
              coins = math.max(0, (coins or 0) + add)
              addCoinPopup(add)
            end
            return
          end
        end
      end
    end
  end

  -- Nudge buttons click handling
  if lastLayout and lastLayout.nudgeBtns then
    for i, btn in ipairs(lastLayout.nudgeBtns) do
      if hitTestNudgeButton(vx, vy, i) then
        do
          local ok = canUseNudgeNow()
          if ok ~= true then return end
        end
        if nudgeBtnAnims and nudgeBtnAnims[i] then
          local cfg = (ui and ui.nudgeButtons) or {}
          local pd = tonumber(cfg.pressAnimDurSec or 0) or 0
          if pd > 0 then nudgeBtnAnims[i].dur = pd end
          nudgeBtnAnims[i].active = true
          nudgeBtnAnims[i].t = 0
          -- Play sound if available
          if loadedAssets and loadedAssets.audio and loadedAssets.audio.ui and loadedAssets.audio.ui.click then
            loadedAssets.audio.ui.click:stop()
            loadedAssets.audio.ui.click:play()
          end
          -- Apply nudge: move the matching column down by 1.
          -- Block if we're mid-battle or a win sequence is currently spawning.
          if battlefield and battlefield.mode == 'battle' then return end
          if slot and slot.result and slot.result.winSeq and slot.result.winSeq.active then return end
          if slot and slot.nudgeColumn then
            local tutorialNudgePressed = false
            if Tutorial and Tutorial.isNudgeActionStep and Tutorial.isNudgeActionStep()
                and Tutorial.onNudgePressed and i == 2 then
              tutorialNudgePressed = Tutorial.onNudgePressed(i) == true
            end
            local ok2 = slot:nudgeColumn(i)
            if ok2 and ui then
              local waveNum = getPlayerWaveNumberForUIAndPerWaveRules()
              if (ui._nudgeUsedWaveId or -1) == waveNum then
                local bonusCount = 0
                if (ui._nudgeBonusWaveId or -1) == waveNum then
                  bonusCount = math.max(0, math.floor(tonumber(ui._nudgeBonusCount or 0) or 0))
                end
                ui._nudgeBonusWaveId = waveNum
                ui._nudgeBonusCount = math.max(0, bonusCount - 1)
              else
                ui._nudgeUsedWaveId = waveNum
              end
              ui._nudgeUsedSpinWaveId = waveNum
              ui._nudgeUsedSpinIndex = spinsInWave or 0
              if (not tutorialNudgePressed) and Tutorial and Tutorial.onNudgePressed then
                Tutorial.onNudgePressed(i)
              end
            end
          end
          return
        end
      end
    end
  end

  -- Click on spin button sprite only where the sprite has visible pixels (alpha > 0)
  -- Disabled entirely during battle
  -- Spinstick click -> start spin (pixel alpha hit test)
  do
    if (battlefield and battlefield.mode ~= 'battle') and hitTestSpinStick(vx, vy) then
      spinBtnPressed = true
      local leverSfx = loadedAssets and loadedAssets.audio and loadedAssets.audio.leverSound
      if leverSfx then
        if leverSfx:isPlaying() then leverSfx:stop() end
        leverSfx:play()
      end
      if not battlefield.gameOver then
        -- During pre-spin core animation, do NOT start or queue a spin
        if not (ui and ui._preSpinSeq and ui._preSpinSeq.active) then
          -- Attempt to start spin (internal guard will block if win sequence or pre-battle lock is active)
          local _ = tryStartSpin('mouse')
        end
      end
      -- Always play the press animation and a slight vibration, even if spin is blocked
      if loadedAssets and loadedAssets.ui and loadedAssets.ui.spinstick then
        spinStickAnim.playing = true
        spinStickAnim.t = 0
        spinStickAnim.frame = 1
        -- Subtle press shake
        spinPressShake.active = true
        spinPressShake.t = 0
        spinPressShake.y = 0
      end
      return
    end
  end
  -- Fireman (absorb toggle) button: click to toggle absorbMode with transition anims
  do
    local tutorialPositionStep = Tutorial and Tutorial.isPositionStep and Tutorial.isPositionStep()
    local tutorialReadyStep = Tutorial and Tutorial.isBattleReadyStep and Tutorial.isBattleReadyStep()
    local tutorialAbsorbButtonStep = Tutorial and Tutorial.isAbsorbButtonStep and Tutorial.isAbsorbButtonStep()
    local tutorialAbsorbDragStep = Tutorial and Tutorial.isAbsorbDragStep and Tutorial.isAbsorbDragStep()
    local tutorialFreeAbsorbStep = Tutorial and Tutorial.isFreeAbsorbStep and Tutorial.isFreeAbsorbStep()
    local tutorialAbsorbModalStep = Tutorial and Tutorial.isAbsorbModalStep and Tutorial.isAbsorbModalStep()
    local tutorialFinalReadyStep = Tutorial and Tutorial.isFinalReadyStep and Tutorial.isFinalReadyStep()
    if isTutorialSlotStepActive() and not tutorialPositionStep and not tutorialReadyStep
        and not tutorialAbsorbButtonStep and not tutorialAbsorbDragStep and not tutorialFreeAbsorbStep
        and not tutorialAbsorbModalStep then return end
    if tutorialFinalReadyStep then
      local overAbsorb = hitTestFiremanSpriteAlpha(vx, vy) or hitTestFiremanBackgroundSeatAlpha(vx, vy)
      if overAbsorb then return end
    end
    if tutorialFreeAbsorbStep then
      local over = hitTestFiremanSpriteAlpha(vx, vy) or hitTestFiremanBackgroundSeatAlpha(vx, vy)
      if over then return end
    end
    if (tutorialAbsorbButtonStep or (not isTutorialSlotStepActive())) and battlefield and battlefield.mode ~= 'battle' then
      if ui and ui._stoneActivated and ui._stoneActivated.active then return end
      -- Block interactions while class selection modal is open
      if battlefield.classSelect then return end
      -- Block interactions WHILE modal is active (absorption UI)
      if battlefield.imprintModal and battlefield.imprintModal.active then return end
      -- Block interactions while core selection modal is open
      if ui and ui._coreSelect and ui._coreSelect.active then return end
      -- Block all absorb interactions during shop mode/stone mode
      if ui and (ui._shopMode or ui._stoneMode) then return end
      -- Respect 1s cooldown between toggles
      battlefield._absorbToggleCooldown = battlefield._absorbToggleCooldown or 0
      if (battlefield._absorbToggleCooldown or 0) > 0 then return end
      local over = hitTestFiremanSpriteAlpha(vx, vy) or hitTestFiremanBackgroundSeatAlpha(vx, vy)
      if over then
        -- Toggle absorb mode and play appropriate transition
        local newMode = not (battlefield.absorbMode == true)
        battlefield.absorbMode = newMode
        if newMode and Tutorial and Tutorial.onAbsorbButtonPressed then Tutorial.onAbsorbButtonPressed() end
        if newMode then
          firemanSetAnim('on')
        else
          firemanSetAnim('off')
          -- Clear any absorb prediction UI similar to battlefield toggle
          if ui and ui.tooltip then
            local tt = ui.tooltip
            tt._predActive = false; tt._predSrcSym = nil; tt._predTarget = nil; tt._predTargetSym = nil
          end
          -- Hide battlefield imprint preview
          local Imprint = require('src.ui.imprint')
          if Imprint and Imprint.hideBattlefieldPreview then
            Imprint.hideBattlefieldPreview()
          end
        end
        -- Start cooldown
        battlefield._absorbToggleCooldown = 0.5
        return
      end
    end
  end
  -- Begin drag on hovered roster unit only when not spinning and not in battle
  -- NEW: Manual wave start by clicking the battle-ready icon (regardless of remaining time)
  do
    local tutorialReadyStep = Tutorial and Tutorial.isBattleReadyStep and Tutorial.isBattleReadyStep()
    local tutorialFinalReadyStep = Tutorial and Tutorial.isFinalReadyStep and Tutorial.isFinalReadyStep()
    local tutorialPositionStep = Tutorial and Tutorial.isPositionStep and Tutorial.isPositionStep()
    local tutorialAbsorbDragStep = Tutorial and Tutorial.isAbsorbDragStep and Tutorial.isAbsorbDragStep()
    local tutorialFreeAbsorbStep = Tutorial and Tutorial.isFreeAbsorbStep and Tutorial.isFreeAbsorbStep()
    if isTutorialSlotStepActive() and not tutorialReadyStep and not tutorialPositionStep
        and not tutorialAbsorbDragStep and not tutorialFreeAbsorbStep then return end
    local imprintModalActive = battlefield and battlefield.imprintModal and battlefield.imprintModal.active
    if battlefield and battlefield.mode ~= 'battle' and loadedAssets and not battlefield.classSelect and not imprintModalActive then
      if ui and ui._stoneActivated and ui._stoneActivated.active then return end
      local L2 = computeLayout()
      local tutorialReadyHit = tutorialReadyStep and Tutorial and Tutorial.hitTestBattleReady
          and Tutorial.hitTestBattleReady(ui, L2, vx, vy)
      local normalReadyHit = L2 and L2.right and render.hitTestReadyIcon
          and render.hitTestReadyIcon(ui, L2.right, battlefield, loadedAssets, vx, vy)
      if tutorialReadyHit or normalReadyHit then
        -- Prevent duplicate clicks: if already fading or in cooldown, ignore
        local cooldown = (ui and ui.battle and ui.battle.readyIcon and ui.battle.readyIcon.cooldown) or 0.6
        battlefield._readyClickCooldown = battlefield._readyClickCooldown or 0
        if (battlefield.waveTimer and battlefield.waveTimer.state == 'fading') or (battlefield._readyClickCooldown or 0) > 0 then
          return
        end
        -- Manual start: open-eye + fade-out at current progress, do NOT fill the ring
        if battlefield.waveTimer then
          battlefield.waveTimer.state = 'fading'
          battlefield.waveTimer.fadeT = 0
          -- mark that fading was triggered manually so ring keeps current progress during fade
          battlefield.waveTimer.manualStart = true
          -- Immediately lock shop toggle for the duration of fade (and a small buffer)
          do
            local fd = battlefield.waveTimer.fadeDur or 0.6
            local buf = ((ui and ui.battlefieldSections and ui.battlefieldSections.postStartLockBufferSec) or 0.05)
            ui._shopModeLockUntil = love.timer.getTime() + fd + buf
          end
          -- start cooldown
          battlefield._readyClickCooldown = cooldown
        end
        if tutorialReadyStep and Tutorial and Tutorial.onBattleStarted then Tutorial.onBattleStarted(ui) end
        return
      end
    end
    if tutorialReadyStep and not tutorialFinalReadyStep then return end
  end
  -- Begin drag on hovered roster unit only when not spinning and not in battle
  if battlefield and battlefield.mode ~= 'battle' and not slot.spin.active and not pendingBattle.active and not battlefield.gameOver and not (ui and ui._stoneActivated and ui._stoneActivated.active) then
    prepIdleT = 0
    if battlefield.classSelect and not battlefield.classSelect.resolving then return end -- block drag while modal open
    if tooltip and tooltip.candidate and tooltip.candidate.kind == 'roster' and tooltip.candidate.ref then
      if Tutorial and Tutorial.isPositionStep and Tutorial.isPositionStep()
          and Tutorial.isTutorialRosterUnit and not Tutorial.isTutorialRosterUnit(tooltip.candidate.ref) then
        return
      end
      if Tutorial and Tutorial.isAbsorbDragStep and Tutorial.isAbsorbDragStep()
          and Tutorial.isAllowedAbsorbVictim and not Tutorial.isAllowedAbsorbVictim(tooltip.candidate.ref) then
        return
      end
      drag.active = true
      drag.ref = tooltip.candidate.ref -- roster unit table
      if Tutorial and Tutorial.isPositionStep and Tutorial.isPositionStep()
          and Tutorial.onRosterDragStarted then Tutorial.onRosterDragStarted(drag.ref) end
      drag.ox = vx - (drag.ref.x or vx)
      drag.oy = vy - (drag.ref.y or vy)
      -- Begin lift/held state for visual feedback
      if battlefield.beginRosterLift then battlefield:beginRosterLift(drag.ref) end
      if battlefield.setRosterHeld then battlefield:setRosterHeld(drag.ref, true) end
    end
  end
end

function love.mousemoved(x, y, dx, dy)
  if phase == 'upgrade' then
    local vx, vy = toVirtual(x, y)
    -- Calculate virtual dx, dy
    -- Since toVirtual scales coordinates, we can approximate virtual delta by scaling dx, dy
    -- Assuming uniform scaling for simplicity, or just use current - last virtual pos if we tracked it.
    -- Better: pass raw x,y and let upgradeScene handle it, OR calculate virtual delta.
    -- Let's calculate virtual delta:
    local vx2, vy2 = toVirtual(x - dx, y - dy)
    local vdx, vdy = vx - vx2, vy - vy2

    if upgradeScene.mousemoved then
      upgradeScene.mousemoved(vx, vy, vdx, vdy)
    end
    return
  end

  do
    local vx, vy = toVirtual(x, y)
    local handled = __slotHandleCreditsTextEditorMouseMoved
        and __slotHandleCreditsTextEditorMouseMoved(ui, vx, vy)
    if handled then return end
  end

  do
    local vx, vy = toVirtual(x, y)
    local handled = _G.Render2 and _G.Render2.handleDpsSandboxTuningMouseMoved
        and lastLayout and lastLayout.right
        and _G.Render2.handleDpsSandboxTuningMouseMoved(ui, lastLayout.right, loadedAssets, battlefield, vx, vy)
    if handled then return end
  end

  -- Hover sound for battlefield/shop buttons (in-game only)
  local inGame = (phase == 'spin' or phase == 'prep' or phase == 'battle')
  if inGame and (not isTutorialSlotStepActive()) and render and render.hitTestBattlefieldSectionIcons and lastLayout and lastLayout.right then
    local vx, vy = toVirtual(x, y)
    local which = render.hitTestBattlefieldSectionIcons(ui, lastLayout.right, loadedAssets, vx, vy)

    -- State tracking for hover
    ui._lastHoveredSection = ui._lastHoveredSection or nil

    if which and which ~= ui._lastHoveredSection then
      -- Check if the hovered section is currently "dark" (inactive)
      local isDark = false
      if which == 'battlefield' then
        isDark = (ui and (ui._shopMode or ui._stoneMode))
      elseif which == 'shop' then
        isDark = not (ui and ui._shopMode)
      elseif which == 'stone' then
        isDark = not (ui and ui._stoneMode)
      end

      -- Only play sound if dark (i.e. inactive) and NOT game over
      if isDark and not (ui and ui._coreSelect and ui._coreSelect.active) and not (battlefield and battlefield.gameOver) then
        -- Play sound
        if loadedAssets and loadedAssets.audio and loadedAssets.audio.paperHover then
          local s = loadedAssets.audio.paperHover
          if s:isPlaying() then s:stop() end
          s:play()
        end
      end
    end
    ui._lastHoveredSection = which
  end

  -- Drag expanded spinstick hit area (sandbox)
  if spinHitRectDrag and spinHitRectDrag.active then
    if not lastLayout or not lastLayout.slotPanel then return end
    local vx, vy            = toVirtual(x, y)
    local sp                = lastLayout.slotPanel
    local cfg               = (ui and ui.spinstick) or {}
    local baseX             = sp.x + sp.w + (cfg.offsetX or 4)
    local baseY             = sp.y + (cfg.offsetY or 0)
    local drawX             = math.floor(baseX + (spinShake.x or 0) + 0.5)
    local drawY             = math.floor(baseY + (slotBgAnim and slotBgAnim.y or 0) + (spinShake.y or 0) +
      ((ui and ui.slot and ui.slot.stickyOffsetY) or 0) + getJackpotShakeY() + 0.5)
    local exAll             = tonumber(cfg.hitExpandPx or 0) or 0
    local exX               = tonumber(cfg.hitExpandX or exAll) or 0
    local exY               = tonumber(cfg.hitExpandY or exAll) or 0
    local leftTarget        = vx - (spinHitRectDrag.ox or 0)
    local topTarget         = vy - (spinHitRectDrag.oy or 0)
    local newOffX           = (leftTarget + exX) - drawX
    local newOffY           = (topTarget + exY) - drawY
    ui.spinstick            = ui.spinstick or {}
    ui.spinstick.hitOffsetX = math.floor(newOffX + 0.5)
    ui.spinstick.hitOffsetY = math.floor(newOffY + 0.5)
    return
  end
  if ui and ui._stoneActivated and ui._stoneActivated.active then
    if drag.active and drag.ref and battlefield and battlefield.setRosterHeld then
      battlefield:setRosterHeld(drag.ref, false)
    end
    drag.active = false
    drag.ref = nil
    return
  end
  if not drag.active or not drag.ref then return end
  if uiLocked then return end
  if not lastLayout or not lastLayout.right then return end
  local vx, vy = toVirtual(x, y)
  local targetX = vx - drag.ox
  local targetY = vy - drag.oy
  local minAX, maxAX, minAY, maxAY = 0, 0, 0, 0
  if battlefield and battlefield.getRosterClamp then
    minAX, maxAX, minAY, maxAY = battlefield:getRosterClamp(lastLayout.right)
  end
  if targetX < minAX then targetX = minAX elseif targetX > maxAX then targetX = maxAX end
  if targetY < minAY then targetY = minAY elseif targetY > maxAY then targetY = maxAY end
  drag.ref.x = targetX
  drag.ref.y = targetY
  if drag.ref.promoteVis then
    drag.ref.promoteVis.prevX = targetX
    drag.ref.promoteVis.prevY = targetY
  end
  if battlefield and battlefield.setRosterHeld then battlefield:setRosterHeld(drag.ref, true) end
end

function love.mousereleased(x, y, button)
  do
    local handled = __slotHandleCreditsTextEditorMouseReleased
        and __slotHandleCreditsTextEditorMouseReleased(ui)
    if handled then return end
  end

  do
    local handled = _G.Render2 and _G.Render2.handleDpsSandboxTuningMouseReleased
        and _G.Render2.handleDpsSandboxTuningMouseReleased(ui)
    if handled then return end
  end

  if Tutorial and ((Tutorial.isActive and Tutorial.isActive())
        or (Tutorial.isPending and Tutorial.isPending())) then return end
  local tutorialPositionStep = Tutorial and Tutorial.isPositionStep and Tutorial.isPositionStep()
  local tutorialAbsorbDragStep = Tutorial and Tutorial.isAbsorbDragStep and Tutorial.isAbsorbDragStep()
  local tutorialFreeAbsorbStep = Tutorial and Tutorial.isFreeAbsorbStep and Tutorial.isFreeAbsorbStep()
  local tutorialFinalReadyStep = Tutorial and Tutorial.isFinalReadyStep and Tutorial.isFinalReadyStep()
  if isTutorialSlotStepActive() and not tutorialPositionStep and not tutorialAbsorbDragStep
      and not tutorialFreeAbsorbStep and not tutorialFinalReadyStep then return end
  if ui and ui.pauseOverlayState and ui.pauseOverlayState.active then return end
  if upgradeTransition.active then return end
  if menuPlayTransition.active then return end

  if phase == 'upgrade' then
    local vx, vy = toVirtual(x, y)
    if upgradeScene.mousereleased then
      upgradeScene.mousereleased(vx, vy, button)
    end
    return
  end

  if phase == 'menu' then
    if (ui and ui.menuSettingsOverlayState and ui.menuSettingsOverlayState.open) == true then
      return
    end
    local vx, vy = toVirtual(x, y)
    local action = mainMenu.mousereleased(vx, vy, button)
    if action == 'play' or (type(action) == 'table' and action.type == 'play') then
      local stage = 1
      local difficulty = 1
      if type(action) == 'table' then
        stage = tonumber(action.stage or 1) or 1
        difficulty = tonumber(action.difficulty or 1) or 1
      end
      startMenuPlayTransition(stage, difficulty)
    elseif action == 'upgrade' then
      -- phase = 'upgrade' -- Delayed until transition finishes
      upgradeTransition.active = true
      upgradeTransition.t = 0
      upgradeTransition.state = 'in'
      upgradeTransition.cx = vx
      upgradeTransition.cy = vy
      upgradeScene.resetCamera()
    elseif action == 'collection' then
      -- Placeholder for collection
      print("Collection clicked")
    elseif action == 'achievement' then
      -- Placeholder for achievements
      print("Achievement clicked")
    elseif action == 'settings' then
      openMenuSettingsOverlay()
    elseif action == 'exit' then
      love.event.quit()
    end
    return
  end

  if button ~= 1 then return end
  if uiLocked then return end
  spinBtnPressed = false
  -- End any sandbox drag for hit area regardless of button
  if spinHitRectDrag and spinHitRectDrag.active then
    spinHitRectDrag.active = false
  end
  if drag.active then
    local droppedRef = drag.ref
    -- Final clamp on drop
    if lastLayout and lastLayout.right and drag.ref then
      local vx, vy = toVirtual(x, y)
      local targetX = vx - drag.ox
      local targetY = vy - drag.oy
      local minAX, maxAX, minAY, maxAY = 0, 0, 0, 0
      if battlefield and battlefield.getRosterClamp then
        minAX, maxAX, minAY, maxAY = battlefield:getRosterClamp(lastLayout.right)
      end
      if targetX < minAX then targetX = minAX elseif targetX > maxAX then targetX = maxAX end
      if targetY < minAY then targetY = minAY elseif targetY > maxAY then targetY = maxAY end
      drag.ref.x = targetX
      drag.ref.y = targetY
      if drag.ref.promoteVis then
        drag.ref.promoteVis.prevX = targetX
        drag.ref.promoteVis.prevY = targetY
      end
    end
    drag.active = false
    if battlefield and battlefield.dropRoster then battlefield:dropRoster(drag.ref) end
    if battlefield and battlefield.setRosterHeld then battlefield:setRosterHeld(drag.ref, false) end
    drag.ref = nil
    if tutorialPositionStep and Tutorial and Tutorial.onRosterDropped then
      Tutorial.onRosterDropped(droppedRef)
    end
  end
end

function love.quit()
  stopSlotMachineSounds()
  if (not isWebBuild()) and love.audio and love.audio.stop then love.audio.stop() end
  if saveCurrentProgressNow then saveCurrentProgressNow() end
end
