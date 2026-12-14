local M = {}
local Upgrade = require('src.ui.upgrade')
local Power = require('src.game.power')
local Imprint = require('src.ui.imprint')
local RandomOption = require('src.data.randomoption')
local Constants = require('src.data.constants')
local PromotionStats = require('src.game.promotion_stats')
local SkillData = require('src.data.skill')
local lang = require('src.data.language')
-- Global on purpose: drawBattlefield is already at LuaJIT's 60-upvalue limit.
CountImpact = CountImpact or require('src.ui.count_impact')

-- Shared resources for beam rendering to reduce allocation
local _sharedBeamMesh = nil
local _scratchCanvas = nil
local _blindXIcon = nil

local function getSharedBeamMesh()
  if not _sharedBeamMesh then
    -- A simple fan/quad with vertical alpha gradient (top=0, bottom=1)
    -- Vertices: x, y, u, v, r, g, b, a
    local verts = {
      { 0, 0, 0, 0, 1, 1, 1, 0 }, -- Top Left
      { 1, 0, 1, 0, 1, 1, 1, 0 }, -- Top Right
      { 1, 1, 1, 1, 1, 1, 1, 1 }, -- Bottom Right
      { 0, 1, 0, 1, 1, 1, 1, 1 }, -- Bottom Left
    }
    _sharedBeamMesh = love.graphics.newMesh(verts, 'fan', 'static')
  end
  return _sharedBeamMesh
end

local function getScratchCanvas(w, h)
  if not _scratchCanvas then
    _scratchCanvas = love.graphics.newCanvas(math.max(w, 256), math.max(h, 256))
  elseif _scratchCanvas:getWidth() < w or _scratchCanvas:getHeight() < h then
    _scratchCanvas = love.graphics.newCanvas(math.max(w, _scratchCanvas:getWidth()),
      math.max(h, _scratchCanvas:getHeight()))
  end
  return _scratchCanvas
end

local _pixelTextTintShader = nil
local function getPixelTextTintShader()
  if _pixelTextTintShader then return _pixelTextTintShader end
  local ok, sh = pcall(love.graphics.newShader, [[
    extern vec4 tintColor;
    vec4 effect(vec4 color, Image tex, vec2 tc, vec2 sc) {
      float a = Texel(tex, tc).a;
      return vec4(tintColor.rgb, tintColor.a * a);
    }
  ]])
  if ok and sh then _pixelTextTintShader = sh end
  return _pixelTextTintShader
end

local function printPixelTextTinted(text, font, x, y, scale, color)
  local sh = getPixelTextTintShader()
  local oldShader = love.graphics.getShader()
  local oldR, oldG, oldB, oldA = love.graphics.getColor()
  if sh and sh.send then
    sh:send('tintColor', {
      color[1] or 1,
      color[2] or 1,
      color[3] or 1,
      color[4] or 1,
    })
    love.graphics.setShader(sh)
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.print(text, x, y, 0, scale, scale)
  else
    love.graphics.setColor(color[1] or 1, color[2] or 1, color[3] or 1, color[4] or 1)
    love.graphics.print(text, x, y, 0, scale, scale)
  end
  love.graphics.setShader(oldShader)
  love.graphics.setColor(oldR, oldG, oldB, oldA)
end
_G.__slotPrintPixelTextTinted = printPixelTextTinted

_G.__slotDrawPixelTextUnifiedFade = function(text, font, x, y, scale, fill, alpha, flashStrength, strongFlash)
  if not text or not font then return end
  scale = scale or 1
  alpha = math.max(0, math.min(1, alpha or 1))
  if alpha <= 0 then return end

  local pad = 3
  local cw = math.max(1, math.ceil((font:getWidth(text) or 0) * scale + pad * 2))
  local ch = math.max(1, math.ceil((font:getHeight() or 0) * scale + pad * 2))
  local canvas = getScratchCanvas(cw, ch)
  if not canvas then
    love.graphics.setColor(fill[1], fill[2], fill[3], alpha)
    love.graphics.print(text, x, y, 0, scale, scale)
    return
  end

  local oldFont = love.graphics.getFont()
  local oldShader = love.graphics.getShader()
  local oldBlend, oldAlpha = love.graphics.getBlendMode()
  local oldR, oldG, oldB, oldA = love.graphics.getColor()
  local oldScX, oldScY, oldScW, oldScH = love.graphics.getScissor()

  canvas:renderTo(function()
    love.graphics.setScissor()
    love.graphics.clear(0, 0, 0, 0)
    love.graphics.setShader()
    love.graphics.setBlendMode('alpha', 'alphamultiply')
    love.graphics.setFont(font)
    flashStrength = math.max(0, math.min(1, tonumber(flashStrength) or 0))
    love.graphics.setShader()
    -- Outline colour: lerp black→white so the border flashes white together with the fill.
    local outR = 0 + flashStrength
    local outG = 0 + flashStrength
    local outB = 0 + flashStrength
    love.graphics.setColor(outR, outG, outB, 1)
    love.graphics.print(text, pad - 1, pad, 0, scale, scale)
    love.graphics.print(text, pad + 1, pad, 0, scale, scale)
    love.graphics.print(text, pad, pad - 1, 0, scale, scale)
    love.graphics.print(text, pad, pad + 1, 0, scale, scale)
    love.graphics.print(text, pad - 1, pad - 1, 0, scale, scale)
    love.graphics.print(text, pad + 1, pad - 1, 0, scale, scale)
    love.graphics.print(text, pad - 1, pad + 1, 0, scale, scale)
    love.graphics.print(text, pad + 1, pad + 1, 0, scale, scale)
    printPixelTextTinted(text, font, pad, pad, scale, { fill[1] or 1, fill[2] or 1, fill[3] or 1, 1 })
  end)

  local quad = love.graphics.newQuad(0, 0, cw, ch, canvas:getWidth(), canvas:getHeight())
  love.graphics.setScissor(oldScX, oldScY, oldScW, oldScH)
  love.graphics.setShader()
  love.graphics.setBlendMode('alpha', 'alphamultiply')
  love.graphics.setColor(1, 1, 1, alpha)
  love.graphics.draw(canvas, quad, math.floor(x - pad + 0.5), math.floor(y - pad + 0.5))
  love.graphics.setBlendMode(oldBlend, oldAlpha)
  love.graphics.setShader(oldShader)
  love.graphics.setFont(oldFont)
  love.graphics.setColor(oldR, oldG, oldB, oldA)
end

function __slotDrawRichTextWithStatIcons(text, x, y, opts)
  opts = opts or {}
  text = tostring(text or '')
  if text:find("{[^}]*$") then
    text = text:gsub("{[^}]*$", "")
  end
  local font = opts.font or love.graphics.getFont()
  local scale = opts.scale or 1
  local bodyColor = opts.bodyColor or { 1, 1, 1, 1 }
  local numberColor = opts.numberColor or bodyColor
  local icons = opts.assets and opts.assets.tooltipStatIcons or nil
  local iconMap = {
    ['hp.png'] = icons and icons.hp or nil,
    ['atk.png'] = icons and icons.atk or nil,
    ['aspd.png'] = icons and icons.aspd or nil,
    ['dist.png'] = icons and icons.dist or nil,
    ['pwr.png'] = icons and icons.pwr or nil,
    ['gold.png'] = icons and icons.gold or nil,
    ['essence.png'] = icons and icons.essence or nil,
  }
  local function drawSegment(seg)
    if seg == '' then return end
    local function segmentWidth(s)
      local mixedMeasure = rawget(_G, 'measureChineseMixedTextWidth')
      if type(mixedMeasure) == 'function' then
        local okMixed, mixedW = pcall(mixedMeasure, s, font)
        if okMixed and type(mixedW) == 'number' then return mixedW * scale end
      end
      return font:getWidth(s) * scale
    end
    local function firstUtf8Char(s)
      return tostring(s or ''):match('[%z\1-\127\194-\244][\128-\191]*')
    end
    local function lastUtf8Char(s)
      local last = nil
      for ch in tostring(s or ''):gmatch('[%z\1-\127\194-\244][\128-\191]*') do
        last = ch
      end
      return last
    end
    local function chunkKey(ch)
      if type(ch) ~= 'string' or ch == '' then return nil end
      if #ch ~= 1 or ch:byte() > 127 then return 'nonAscii' end
      if ch:match('%s') then return 'space' end
      if ch:match('%a') then return 'letter' end
      if ch:match('%d') or ch == '+' or ch == '-' or ch == '%' then return 'number' end
      return 'punct'
    end
    local lastDrawKey = nil
    local lastDrawChar = nil
    local function boundaryGap(nextText)
      if (_G.currentGameLang or 'ko') ~= 'zh' then return 0 end
      local nextKey = chunkKey(firstUtf8Char(nextText))
      if not lastDrawKey or not nextKey or nextKey == 'space' then return 0 end
      local prevAscii = lastDrawKey ~= 'nonAscii'
      local nextAscii = nextKey ~= 'nonAscii'
      if prevAscii ~= nextAscii then return 2 * scale end
      if lastDrawChar == '%' then return 2 * scale end
      return 0
    end
    local function printChunk(text, color)
      text = tostring(text or '')
      if text == '' then return end
      x = x + boundaryGap(text)
      love.graphics.setColor(color)
      love.graphics.print(text, x, y, 0, scale, scale)
      x = x + math.floor(segmentWidth(text) + 0.5)
      lastDrawChar = lastUtf8Char(text) or lastDrawChar
      lastDrawKey = chunkKey(lastDrawChar) or lastDrawKey
    end
    local i = 1
    while i <= #seg do
      local s, e = string.find(seg, "[%+%-]?%d[%d,%.]*", i)
      if not s then
        local rest = seg:sub(i)
        printChunk(rest, bodyColor)
        break
      end
      if s > i then
        local pre = seg:sub(i, s - 1)
        printChunk(pre, bodyColor)
      end
      local ext = e
      local nxt = seg:sub(ext + 1, ext + 1)
      if nxt == '%' or nxt == 'x' or nxt == 'X' then ext = ext + 1 end
      local num = seg:sub(s, ext)
      printChunk(num, numberColor)
      i = ext + 1
    end
  end
  local i = 1
  while i <= #text do
    local s, e, token = string.find(text, "{([%w_%-]+%.png)}", i)
    if not s then
      drawSegment(text:sub(i))
      break
    end
    if s > i then drawSegment(text:sub(i, s - 1)) end
    local img = iconMap[token]
    if img then
      local layoutFont = (type(rawget(_G, 'getChineseLatinFallbackFont')) == 'function' and _G.getChineseLatinFallbackFont(font)) or font
      local fh = layoutFont:getHeight()
      local iscale = opts.iconScale or 1
      local iy = y + math.floor(((fh * scale) - img:getHeight() * iscale) * 0.5 + 0.5) + (opts.iconOffsetY or 1)
      if opts.outline ~= false then
        __slotRichTextIconOutlineShader = __slotRichTextIconOutlineShader or (function()
          local ok, sh = pcall(love.graphics.newShader, [[
            extern vec2 texelStep;
            extern vec4 outlineColor;
            extern float threshold;
            vec4 effect(vec4 color, Image tex, vec2 tc, vec2 sc) {
              float a0 = Texel(tex, tc).a;
              if (a0 <= threshold) {
                vec2 s = texelStep;
                float aL = Texel(tex, tc + vec2(-s.x, 0.0)).a;
                float aR = Texel(tex, tc + vec2( s.x, 0.0)).a;
                float aU = Texel(tex, tc + vec2(0.0, -s.y)).a;
                float aD = Texel(tex, tc + vec2(0.0,  s.y)).a;
                if (max(max(aL, aR), max(aU, aD)) > threshold) {
                  return outlineColor;
                }
              }
              return vec4(0.0);
            }
          ]])
          return ok and sh or false
        end)()
        if __slotRichTextIconOutlineShader then
          local oldShader = love.graphics.getShader()
          love.graphics.setShader(__slotRichTextIconOutlineShader)
          __slotRichTextIconOutlineShader:send('texelStep', {
            1.0 / math.max(1, img:getWidth() * iscale),
            1.0 / math.max(1, img:getHeight() * iscale)
          })
          __slotRichTextIconOutlineShader:send('outlineColor', opts.outlineColor or { 0.1294117647, 0.0980392157, 0.1333333333, 1.0 })
          __slotRichTextIconOutlineShader:send('threshold', 0.02)
          love.graphics.setColor(1, 1, 1, bodyColor[4] or 1)
          love.graphics.draw(img, math.floor(x + 0.5), iy, 0, iscale, iscale)
          love.graphics.setShader(oldShader)
        end
      end
      love.graphics.setColor(1, 1, 1, bodyColor[4] or 1)
      love.graphics.draw(img, math.floor(x + 0.5), iy, 0, iscale, iscale)
      x = x + math.floor(img:getWidth() * iscale + (opts.iconGapPx or 1) + 0.5)
    else
      drawSegment('{' .. token .. '}')
    end
    i = e + 1
  end
  love.graphics.setColor(1, 1, 1, 1)
  return x
end

function __slotRichTextWidthWithStatIcons(text, opts)
  opts = opts or {}
  text = tostring(text or '')
  local font = opts.font or love.graphics.getFont()
  local scale = opts.scale or 1
  local icons = opts.assets and opts.assets.tooltipStatIcons or nil
  local iconMap = {
    ['hp.png'] = icons and icons.hp or nil,
    ['atk.png'] = icons and icons.atk or nil,
    ['aspd.png'] = icons and icons.aspd or nil,
    ['dist.png'] = icons and icons.dist or nil,
    ['pwr.png'] = icons and icons.pwr or nil,
    ['gold.png'] = icons and icons.gold or nil,
    ['essence.png'] = icons and icons.essence or nil,
  }
  local total = 0
  local function textWidth(s)
    s = tostring(s or '')
    local mixedMeasure = rawget(_G, 'measureChineseMixedTextWidth')
    if type(mixedMeasure) == 'function' then
      local okMixed, mixedW = pcall(mixedMeasure, s, font)
      if okMixed and type(mixedW) == 'number' then
        return math.floor(mixedW * scale + 0.5)
      end
    end
    return math.floor(font:getWidth(s) * scale + 0.5)
  end
  local i = 1
  while i <= #text do
    local s, e, token = string.find(text, "{([%w_%-]+%.png)}", i)
    if not s then
      total = total + textWidth(text:sub(i))
      break
    end
    if s > i then
      total = total + textWidth(text:sub(i, s - 1))
    end
    local img = iconMap[token]
    if img then
      local iscale = opts.iconScale or 1
      total = total + math.floor(img:getWidth() * iscale + (opts.iconGapPx or 1) + 0.5)
    else
      total = total + textWidth('{' .. token .. '}')
    end
    i = e + 1
  end
  return total
end

function __slotWrapRichTextWithStatIcons(text, maxW, opts)
  opts = opts or {}
  text = tostring(text or '')
  maxW = math.max(1, tonumber(maxW) or 1)
  if __slotRichTextWidthWithStatIcons(text, opts) <= maxW then return { text } end
  local function splitWrapUnits(word)
    local result = {}
    local i = 1
    while i <= #word do
      local s, e = string.find(word, "{[%w_%-]+%.png}", i)
      if s == i then
        result[#result + 1] = word:sub(s, e)
        i = e + 1
      elseif s and s > i then
        local chunk = word:sub(i, s - 1)
        for ch in chunk:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
          result[#result + 1] = ch
        end
        i = s
      else
        local chunk = word:sub(i)
        for ch in chunk:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
          result[#result + 1] = ch
        end
        break
      end
    end
    return result
  end
  local function appendUnit(out, cur, unit)
    local test = (cur == '' and unit) or (cur .. unit)
    if __slotRichTextWidthWithStatIcons(test, opts) <= maxW then
      return cur, test
    end
    if cur ~= '' then
      out[#out + 1] = cur
      return out, unit
    end
    out[#out + 1] = unit
    return out, ''
  end
  local words = {}
  for w in text:gmatch('%S+') do
    words[#words + 1] = w
  end
  local units = {}
  local wi = 1
  while wi <= #words do
    local w = words[wi]
    local nextW = words[wi + 1]
    if w:match("^%{[%w_%-]+%.png%}$") and nextW and nextW:match("^[%+%-]?%d") then
      units[#units + 1] = w .. ' ' .. nextW
      wi = wi + 2
    else
      units[#units + 1] = w
      wi = wi + 1
    end
  end

  local out, cur = {}, ''
  for _, w in ipairs(units) do
    local test = (cur == '' and w) or (cur .. ' ' .. w)
    if __slotRichTextWidthWithStatIcons(test, opts) <= maxW then
      cur = test
    else
      if cur ~= '' then table.insert(out, cur) end
      if __slotRichTextWidthWithStatIcons(w, opts) <= maxW then
        cur = w
      else
        cur = ''
        for _, unit in ipairs(splitWrapUnits(w)) do
          _, cur = appendUnit(out, cur, unit)
        end
      end
    end
  end
  if cur ~= '' then table.insert(out, cur) end
  return out
end

-- Forward declarations for locals used earlier in the file
local getImageOutlineShader
local getAlphaMaskTintShader
local getFortifySparkShader
local getFortifyRimShader
local _coreResourceOutlineShader
local function getCoreResourceOutlineShader()
  if _coreResourceOutlineShader then return _coreResourceOutlineShader end
  local ok, sh = pcall(love.graphics.newShader, [[
    extern vec2 texelStep;
    extern vec4 outlineColor;
    extern float threshold;
    vec4 effect(vec4 color, Image tex, vec2 tc, vec2 sc) {
      float a0 = Texel(tex, tc).a;
      if (a0 <= threshold) {
        vec2 s = texelStep;
        float aL = Texel(tex, tc + vec2(-s.x, 0.0)).a;
        float aR = Texel(tex, tc + vec2( s.x, 0.0)).a;
        float aU = Texel(tex, tc + vec2(0.0, -s.y)).a;
        float aD = Texel(tex, tc + vec2(0.0,  s.y)).a;
        if (max(max(aL, aR), max(aU, aD)) > threshold) {
          return outlineColor;
        }
      }
      return vec4(0.0);
    }
  ]])
  if ok then _coreResourceOutlineShader = sh end
  return _coreResourceOutlineShader
end
local Cores = require('src.game.cores')
local Item = require('src.game.item')
local Stone = require('src.game.stone')
local Quest = require('src.game.quest')

local function hasImprintId(entity, id)
  local imprints = entity and entity.imprints
  if not imprints then return false end
  for _, imp in pairs(imprints) do
    if imp and imp.id == id then return true end
  end
  return false
end

local function applyFacing(ru, quad, x, y, sx, sy, ox, oy)
  local facing = ru and ru.facing or 1
  if facing == -1 then
    local _, _, qw, qh = quad:getViewport()
    local absSx = math.abs(sx)
    local absSy = math.abs(sy)
    if (not ox or ox == 0) and (not oy or oy == 0) then
      ox = qw * 0.5
      oy = qh * 0.5
      x = x + ox * absSx
      y = y + oy * absSy
    end
    sx = -absSx
  end
  if ru and ru._jumpYOffset then
    y = y - ru._jumpYOffset
  end
  return x, y, sx, sy, ox, oy
end

local function getUniformUnitScale(drawSize, unit)
  local fh = (unit and unit.frameH) or 32
  if fh == 0 then fh = 32 end
  local s = drawSize / fh
  return s, s
end

local function isMagnusEntity(entity, unit, assets)
  if entity then
    if entity.subclass == '마그누스' or entity.subclassName == '마그누스' or entity.subclassKey == '마그누스' then
      return true
    end
  end
  if assets and assets.units and assets.units['마그누스'] and unit == assets.units['마그누스'] then
    return true
  end
  return false
end
local function getStableBoundsCenterOffsetX(unit, scale)
  if not (unit and unit.bounds and unit.bounds.idle and unit.bounds.idle[1]) then return 0 end
  local b = unit.bounds.idle[1]
  local fw = unit.frameW or 0
  return (b.x + b.w * 0.5 - fw * 0.5) * (scale or 1)
end

local function getBoundsCenterOffsetX(unit, animName, frame, scale)
  local b = unit.bounds[animName] and unit.bounds[animName][frame]
  if not b then
    b = unit.bounds.idle and unit.bounds.idle[1]
  end
  if not b then return 0 end
  local fw = unit.frameW or 0
  return (b.x + b.w * 0.5 - fw * 0.5) * (scale or 1)
end

local function getStableBoundsFootOffsetY(unit, scale)
  if not (unit and unit.bounds and unit.bounds.idle and unit.bounds.idle[1]) then return nil end
  local b = unit.bounds.idle[1]
  local fy = (b.y + b.h)
  return (fy or 0) * (scale or 1)
end

local function getMagnusSpriteOffset(ui, scale)
  local cfg = ui and ui.battle and ui.battle.magnusSpriteOffset
  local ox = (cfg and cfg.x) or -3
  local oy = (cfg and cfg.y) or -1
  local s = scale or 1
  return math.floor(ox * s + 0.5), math.floor(oy * s + 0.5)
end

local function getRiceSpriteOffset(scale)
  local s = scale or 1
  return math.floor(3 * s + 0.5), 0
end

local function getFortifyPulseAlpha(entity)
  local start = entity and entity._fortifyPulseStart
  if not start then return nil end
  local tNow = love.timer.getTime()
  local t = tNow - start
  if t < 0 then return nil end
  local dur = 0.35
  if t > dur then return nil end
  local u = t / dur
  -- Snappy but visible
  return math.pow(1 - u, 1.5)
end

local function drawFortifyPulseOutline(ui, entity, unit, animName, frame, dx, dy, sx, sy)
  if not hasImprintId(entity, 'fortify') then return end
  if not (unit and unit.image and unit.quads and unit.quads[animName]) then return end

  local pulseAlpha = getFortifyPulseAlpha(entity) or 0
  if pulseAlpha < 0.01 then return end

  local quad = unit.quads[animName][frame]
  if not quad then return end

  local ox, oy
  dx, dy, sx, sy, ox, oy = applyFacing(entity, quad, dx, dy, sx, sy)

  local oldBlend = love.graphics.getBlendMode()

  -- Fortify "Hard" Hit: Stronger inner rim glint
  local shRim = getFortifyRimShader()
  if shRim then
    local imgW, imgH = unit.image:getDimensions()

    love.graphics.setBlendMode('add', 'alphamultiply')
    love.graphics.setShader(shRim)

    shRim:send('u_texSize', { imgW, imgH })
    -- Increased strength and thickness for visibility
    shRim:send('u_strength', 0.8 * pulseAlpha)
    shRim:send('u_color', { 1.0, 1.0, 1.0 }) -- Pure white for maximum "hard" feel

    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.draw(unit.image, quad, dx, dy, 0, sx, sy, ox, oy)

    love.graphics.setShader()
    love.graphics.setBlendMode(oldBlend)
  end
end

local function drawBraceChargeEffect(ui, entity, unit, animName, frame, dx, dy, sx, sy, ox, oy)
  if not (entity and entity._braceVFXVisible) then return end
  -- Allow Orc War Chief to show the effect even without the internal imprint table
  -- Note: Shadow Minions might have skin='Orc_War_Chief' but no 'brace' imprint.
  if not hasImprintId(entity, 'brace') and not (entity.skin and (entity.skin == 'Orc_War_Chief' or entity.skin == '오크 족장')) then return end
  if not (unit and unit.image) then return end

  -- Resolve actual animation name (fallback to idle if missing)
  local actualAnim = animName
  if not (unit.quads and unit.quads[actualAnim]) then
    actualAnim = 'idle'
  end
  if not (unit.quads and unit.quads[actualAnim]) then return end

  local frames = unit.quads[actualAnim]
  local f = math.max(1, math.min(frame or 1, #frames))
  local quad = frames[f]
  if not quad then return end

  dx, dy, sx, sy, ox, oy = applyFacing(entity, quad, dx, dy, sx, sy, ox, oy)

  ox = ox or 0
  oy = oy or 0

  local time = love.timer.getTime()
  local pulse = 0.5 + 0.5 * math.sin(time * 12)

  -- 1. Subtle Silver/White Glow (matches sprite shape)
  local sh = getAlphaMaskTintShader()
  if sh then
    love.graphics.setShader(sh)
    sh:send('u_tint', { 0.9, 0.95, 1.0 })
    sh:send('u_alpha', 0.12 + 0.08 * pulse)
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.draw(unit.image, quad, dx, dy, 0, sx, sy, ox, oy)
    love.graphics.setShader()
  end

  -- 2. Converging "Energy" lines (Cleaned up: fewer, faster, more focused)
  local oldBlend = love.graphics.getBlendMode()
  local oldLineW = love.graphics.getLineWidth()
  love.graphics.setBlendMode('add')
  love.graphics.setLineWidth(2)

  -- Calculate center in screen space using idle[1] bounds for a stable reference point
  local cpx = unit.frameW * 0.5
  local cpy = unit.frameH * 0.5
  local refB = unit.bounds and unit.bounds.idle and unit.bounds.idle[1]
  if refB then
    cpx = refB.x + refB.w * 0.5
    cpy = refB.y + refB.h * 0.5
  end

  local cx = dx + (cpx - ox) * sx
  local cy = dy + (cpy - oy) * sy
  local r_max = 9 * math.abs(sx)

  for i = 1, 4 do
    local angle = (i / 4) * math.pi * 2 + (time * 0.8) -- Slower rotation to reduce "swirl" feel
    local u = (time * 1.4 + i * 0.25) % 1.0            -- Constant inward flow
    local r = r_max * (1 - u)
    local x = cx + math.cos(angle) * r
    local y = cy + math.sin(angle) * r

    local alpha = (1 - u) * 0.6 -- Fade out as it reaches the center
    love.graphics.setColor(0.9, 0.95, 1.0, alpha)

    -- Line points towards the center; length shrinks as it approaches
    local lineLen = 4 * math.abs(sx) * (1 - u)
    love.graphics.line(x, y, x + math.cos(angle) * lineLen, y + math.sin(angle) * lineLen)
  end

  love.graphics.setLineWidth(oldLineW)
  love.graphics.setBlendMode(oldBlend)
  love.graphics.setColor(1, 1, 1, 1)
end

local function drawRelentlessEffect(ui, entity, unit, animName, frame, dx, dy, sx, sy, ox, oy)
  if not entity then return end
  local stacks = tonumber(entity._relentlessStacks or 0) or 0
  if stacks <= 0 then return end
  if not (unit and unit.image) then return end

  -- Resolve actual animation name
  local actualAnim = animName
  if not (unit.quads and unit.quads[actualAnim]) then
    actualAnim = 'idle'
  end
  if not (unit.quads and unit.quads[actualAnim]) then return end

  local frames = unit.quads[actualAnim]
  local f = math.max(1, math.min(frame or 1, #frames))
  local quad = frames[f]
  if not quad then return end

  dx, dy, sx, sy, ox, oy = applyFacing(entity, quad, dx, dy, sx, sy, ox, oy)

  ox = ox or 0
  oy = oy or 0

  local time = love.timer.getTime()

  -- 1. Frenzy Vibration (Jitter) - Unit looks like they are vibrating from high speed
  local oldBlend = love.graphics.getBlendMode()
  love.graphics.setBlendMode('add')

  -- Jitter intensity scales with stacks
  local jitter = (stacks * 0.4)
  local jx = (math.random() - 0.5) * jitter
  local jy = (math.random() - 0.5) * jitter

  -- 2. Heat Blur / Ghosting (Vibrating around the center)
  local numGhosts = math.min(3, math.floor(stacks / 2) + 1)
  for i = 1, numGhosts do
    local angle = (time * 15 + i * 2.1)
    local dist = (1.0 + stacks * 0.2) * i
    local ox_ghost = math.cos(angle) * dist
    local oy_ghost = math.sin(angle) * dist

    local alpha = (0.12 + (stacks * 0.02)) / i
    -- Orange/Red "Frenzy" heat
    love.graphics.setColor(1.0, 0.3, 0.1, alpha)
    love.graphics.draw(unit.image, quad, dx + ox_ghost + jx, dy + oy_ghost + jy, 0, sx, sy, ox, oy)
  end

  -- 3. Frenzy Aura & Rising Heat (Rising up feeling)
  if stacks >= 1 then
    local cpx = unit.frameW * 0.5
    local cpy = unit.frameH * 0.5
    -- Use current animation frame bounds for precise centering
    local b = unit.bounds and unit.bounds[actualAnim] and unit.bounds[actualAnim][f]
    if b then
      cpx = b.x + b.w * 0.5
      cpy = b.y + b.h * 0.5
    end
    local cx = dx + (cpx - (ox or 0)) * sx
    local cy = dy + (cpy - (oy or 0)) * sy

    -- A. Subtle Heat Glow (Small chunky core)
    if stacks >= 6 then
      local pulse = 0.85 + 0.15 * math.sin(time * 15)
      local sz = math.max(3, math.floor(4 * math.abs(sx) + 0.5)) * pulse
      love.graphics.setColor(1.0, 0.4, 0.0, 0.25)
      love.graphics.rectangle('fill', math.floor(cx - sz / 2), math.floor(cy - sz / 2), math.floor(sz), math.floor(sz))
    end

    -- B. Rising Heat Embers (Moving upwards) - Shrinked and refined
    local numEmbers = math.min(8, math.floor(stacks / 2) + 2)
    for i = 1, numEmbers do
      local speed = 0.8 + (i % 3) * 0.25
      local u = (time * speed + i * 0.23) % 1.0
      local alpha = (1 - u) * math.min(1, stacks * 0.15)

      -- Horizontal sway (narrower)
      local x_sway = math.sin(time * 4 + i) * 4 * math.abs(sx)
      local x_pos = cx + x_sway + ((i % 3) - 1) * 3 * math.abs(sx)

      -- Vertical movement (rising)
      local y_start = cy + (8 * math.abs(sy))
      local y_end = cy - (16 * math.abs(sy))
      local ly = y_start + (y_end - y_start) * u

      -- Color shifts, slightly larger and chunkier (2-3 pixels)
      love.graphics.setColor(1.0, 0.7 * (1 - u), 0.1, alpha * 0.7)
      local baseSz = 2.0 * math.abs(sx)
      local sz = math.max(2, math.floor(baseSz + (i % 2) * 1.0 + 0.5))
      love.graphics.rectangle('fill', math.floor(x_pos - sz / 2), math.floor(ly - sz / 2), sz, sz)
    end
  end

  love.graphics.setBlendMode(oldBlend)
  love.graphics.setColor(1, 1, 1, 1)
end

-- Helper: Draw currency popups with shadow (extracted to reduce function size)
local function drawCurrencyPopups(popups, font, scale, x, y, align, baseYOffset, colorFn, ui)
  if not popups or #popups == 0 then return end

  local popupFont = (ui and ui.combatNumberFont) or
      (ui and ui.fontInfo and ui.fontInfo.path == require('src.data.font_resolver').resolve('src/data/font/Galmuri9W.fnt') and ui.font) or
      love.graphics.getFont()

  local popupTargetH = 8
  local fh = popupFont and popupFont:getHeight() or 10
  local baseY = y + fh * scale + baseYOffset
  for i = #popups, 1, -1 do
    local p = popups[i]
    local u = math.min(1, p.t / p.dur)
    local slideDist = 8 * scale
    local appear = 0.2
    local disappear = 0.8
    local offsetY = 0
    local alpha = 1
    if u < appear then
      local t = u / appear
      offsetY = slideDist * (1 - t)
      alpha = t
    elseif u > disappear then
      local t = (u - disappear) / (1 - disappear)
      offsetY = slideDist * t
      alpha = 1 - t
    end
    local py = baseY + (i - 1) * (popupTargetH + 1) * scale + offsetY
    local pamt = p.amt or 0
    local isPos = (pamt >= 0)
    local sign = isPos and "+" or "-"
    local ps = sign .. tostring(math.abs(pamt))
    local pr, pg, pb = colorFn(isPos)
    if popupFont then love.graphics.setFont(popupFont) end
    local pscale = scale
    local ptw = popupFont and popupFont:getWidth(ps) or 0
    local px
    if align == 'center' then
      px = x - math.floor((ptw * pscale) / 2 + 0.5)
    elseif align == 'right' then
      px = x - math.floor(ptw * pscale + 0.5)
    else
      px = x
    end
    local dx = math.floor(px + 0.5)
    local dy = math.floor(py + 0.5)
    local shadowA = math.min(1, (alpha or 1) * 0.78)

    local drawUnified = rawget(_G, '__slotDrawPixelTextUnifiedFade')
    if type(drawUnified) == 'function' then
      drawUnified(ps, popupFont, dx, dy, pscale, { pr, pg, pb }, math.max(alpha, shadowA), 0, false)
    else
      local off = 1
      love.graphics.setColor(0, 0, 0, shadowA)
      love.graphics.print(ps, dx - off, dy, 0, pscale, pscale)
      love.graphics.print(ps, dx + off, dy, 0, pscale, pscale)
      love.graphics.print(ps, dx, dy - off, 0, pscale, pscale)
      love.graphics.print(ps, dx, dy + off, 0, pscale, pscale)
      love.graphics.print(ps, dx - off, dy - off, 0, pscale, pscale)
      love.graphics.print(ps, dx + off, dy - off, 0, pscale, pscale)
      love.graphics.print(ps, dx - off, dy + off, 0, pscale, pscale)
      love.graphics.print(ps, dx + off, dy + off, 0, pscale, pscale)

      love.graphics.setColor(pr, pg, pb, alpha)
      love.graphics.print(ps, dx, dy, 0, pscale, pscale)
    end
  end
  love.graphics.setColor(1, 1, 1, 1)
end

-- Helper: Draw gold display and popups (extracted to reduce function size)
local function measureUiTextWidth(font, text)
  text = tostring(text or '')
  local mixedMeasure = rawget(_G, 'measureChineseMixedTextWidth')
  if type(mixedMeasure) == 'function' then
    local ok, w = pcall(mixedMeasure, text, font)
    if ok and type(w) == 'number' then return w end
  end
  return font and font:getWidth(text) or 0
end

local function measureUiTextHeight(font)
  local fallbackGetter = rawget(_G, 'getChineseLatinFallbackFont')
  if type(fallbackGetter) == 'function' then
    local ok, fallback = pcall(fallbackGetter, font)
    if ok and fallback and fallback.getHeight then
      return fallback:getHeight()
    end
  end
  return font and font:getHeight() or 0
end
_G.__slotMeasureUiTextWidth = measureUiTextWidth
_G.__slotMeasureUiTextHeight = measureUiTextHeight

local function drawGoldDisplay(ui)
  local gcfg = ui and ui.goldDisplay
  if not gcfg or not gcfg.enabled then return end
  local val = (ui and ui.goldBalance) or 0
  local s = tostring(math.max(0, math.floor(val + 0.0)))
  local font = (gcfg.font)
      or (ui and ui.coreMessage and ui.coreMessage.font)
      or (ui and ui.font)
      or love.graphics.getFont()
  if font then love.graphics.setFont(font) end
  local scale = gcfg.scale or 1
  if gcfg.integerScale then
    scale = math.max(1, math.floor(scale + 0.5))
  end
  local tw = measureUiTextWidth(font, s)
  local x = gcfg.x or 0
  local y = gcfg.y or 0
  local align = gcfg.align or 'left'
  local tx
  if align == 'left' then
    tx = x
  elseif align == 'center' then
    tx = x - math.floor((tw * scale) / 2 + 0.5)
  else
    tx = x - math.floor((tw * scale) + 0.5)
  end
  ui._goldCountImpact = ui._goldCountImpact or {}
  CountImpact.track(ui._goldCountImpact, val, ui)
  local _, _, jitterX = CountImpact.getPunch(ui._goldCountImpact)
  -- This is a tiny bitmap font: fractional squash scaling changes stroke widths and looks corrupted.
  -- Keep its authored integer scale and use a crisp one-pixel lateral impact instead.
  local drawScaleX, drawScaleY = scale, scale
  local pixelJitter = (jitterX >= 0) and math.floor(jitterX + 0.5) or math.ceil(jitterX - 0.5)
  local drawX = tx + pixelJitter
  local drawY = y
  local col = gcfg.color or { 1, 1, 1, 1 }
  love.graphics.setColor(col[1] or 1, col[2] or 1, col[3] or 1, col[4] or 1)
  love.graphics.print(s, math.floor(drawX + 0.5), math.floor(drawY + 0.5), 0, drawScaleX, drawScaleY)
  love.graphics.setColor(1, 1, 1, 1)
  drawCurrencyPopups(ui._goldPopups, font, scale, x, y, align, 4, function(isPos)
    if isPos then return 160 / 255, 230 / 255, 160 / 255 else return 1.0, 0.42, 0.37 end
  end, ui)
end

-- Helper: Draw jungsu display and popups (extracted to reduce function size)
local function drawJungsuDisplay(ui)
  local dcfg = ui and ui.jungsuDisplay
  if not dcfg or not dcfg.enabled then return end
  local val = (ui and ui.jungsuBalance) or 0
  if not val or type(val) ~= 'number' then return end
  local s = tostring(math.max(0, math.floor(val + 0.0)))
  local font = (dcfg.font)
      or (ui and ui.coreMessage and ui.coreMessage.font)
      or (ui and ui.font)
      or love.graphics.getFont()
  if font then love.graphics.setFont(font) end
  local scale = dcfg.scale or 1
  if dcfg.integerScale then
    scale = math.max(1, math.floor(scale + 0.5))
  end
  local tw = measureUiTextWidth(font, s)
  local x = dcfg.x or 0
  local y = dcfg.y or 0
  local align = dcfg.align or 'left'
  local tx
  if align == 'left' then
    tx = x
  elseif align == 'center' then
    tx = x - math.floor((tw * scale) / 2 + 0.5)
  else
    tx = x - math.floor((tw * scale) + 0.5)
  end
  ui._jungsuCountImpact = ui._jungsuCountImpact or {}
  CountImpact.track(ui._jungsuCountImpact, val, ui)
  local _, _, jitterX = CountImpact.getPunch(ui._jungsuCountImpact)
  -- Preserve pixel-perfect glyphs; impact comes from integer translation and sound, not resampling.
  local drawScaleX, drawScaleY = scale, scale
  local pixelJitter = (jitterX >= 0) and math.floor(jitterX + 0.5) or math.ceil(jitterX - 0.5)
  local drawX = tx + pixelJitter
  local drawY = y
  local col = dcfg.color or { 1, 1, 1, 1 }
  love.graphics.setColor(col[1] or 1, col[2] or 1, col[3] or 1, col[4] or 1)
  love.graphics.print(s, math.floor(drawX + 0.5), math.floor(drawY + 0.5), 0, drawScaleX, drawScaleY)
  love.graphics.setColor(1, 1, 1, 1)
  drawCurrencyPopups(ui._jungsuPopups, font, scale, x, y, align, 6, function(isPos)
    if isPos then
      return 160 / 255, 230 / 255, 160 / 255
    else
      local hpCol = (ui and ui.heartNumber and ui.heartNumber.color) or { 1.0, 0.5215686275, 0.5215686275, 1.0 }
      return hpCol[1] or 1, hpCol[2] or 0.52, hpCol[3] or 0.52
    end
  end, ui)
end

-- Sudden-death alert banner (slides down briefly at D-2 / D-1)
function M.drawSuddenDeathAlertBanner(ui, battlefield, assets)
  local st = ui and ui._suddenDeathAlertBanner
  if not (st and st.active) then return end
  local cfg = (ui and ui.suddenDeathAlert) or {}
  local txt = cfg.text or {}
  local bg = assets and assets.ui and assets.ui.judgementAlert
  local icon = assets and assets.ui and assets.ui.alertIcon
  if not (bg and icon) then return end

  -- Match info overlay positioning behavior: use state.y as the slide offset.
  local oy = 0
  if ui and ui.suddenDeathAlertState and ui.suddenDeathAlertState.y then
    oy = math.floor((ui.suddenDeathAlertState.y or 0) + 0.5)
  end

  local W = (ui and ui.virtual and ui.virtual.W) or love.graphics.getWidth()
  local scale = txt.scale or 1
  if txt.integerScale ~= false then
    scale = math.max(1, math.floor(scale + 0.5))
  end

  -- Rope (reuse info overlay rope sprite for consistent look)
  if cfg.ropeEnabled ~= false then
    local imgRope = assets and assets.ui and assets.ui.informationRope
    if imgRope then
      local roff = ((cfg.ropeYOffsetPx ~= nil) and cfg.ropeYOffsetPx) or
          (ui and ui.infoOverlay and ui.infoOverlay.ropeYOffsetPx) or 0
      love.graphics.setColor(1, 1, 1, 1)
      love.graphics.draw(imgRope, 0, oy + roff)
    end
  end

  -- Background board
  love.graphics.push('all')
  love.graphics.setColor(1, 1, 1, 1)
  love.graphics.draw(bg, 0, oy)

  local font = (txt.font)
      or (ui and ui.infoOverlay and ui.infoOverlay.text and (ui.infoOverlay.text.titleFont or ui.infoOverlay.text.bodyFont))
      or (ui and (ui.fontTitle or ui.font))
      or love.graphics.getFont()
  if font then love.graphics.setFont(font) end

  local _gl = _G.currentGameLang or 'ko'
  local kind = st.kind
  local wavesLeft = tonumber(st.wavesLeft or 0) or 0
  local titlePrefix = (kind == 'boss') and lang.getText('wave_countdown_boss', _gl) or
      lang.getText('wave_countdown_judge', _gl)
  local wl = math.max(0, wavesLeft)
  local titleLeft1 = titlePrefix
  local titleLeft2 = lang.getText('wave_countdown_until', _gl)
  local titleNum = tostring(wl)
  local titleRight = lang.getText('wave_countdown_left', _gl)

  local _titleXOff = (_gl == 'en') and (tonumber(txt.titleXOffsetEn or 0) or 0) or 0
  local tx = math.floor((txt.titleX or 0) + _titleXOff + 0.5)
  local ty = oy + math.floor((txt.titleY or 0) + 0.5)

  -- Title (no outline): colorize prefix, blink number in red
  do
    local colors = txt.colors or {}
    local baseCol = colors.base or { 1, 1, 1, 1 }
    local judgeCol = colors.judge or baseCol
    local bossCol = colors.boss or baseCol
    local numBlinkCol = colors.numberBlink or { 1, 0.2, 0.2, 1 }
    local prefixCol = (kind == 'boss') and bossCol or judgeCol

    local blink = txt.titleNumberBlink or {}
    local enabled = (blink.enabled == true)
    local f = tonumber(blink.freqHz or 3.0) or 3.0
    if f <= 0 then f = 3.0 end
    local tnow = (love.timer and love.timer.getTime and love.timer.getTime()) or 0
    local s = math.sin(2 * math.pi * f * tnow)
    local u
    if not enabled then
      u = 0
    elseif blink.square ~= false then
      u = (s >= 0) and 1 or 0
    else
      u = (s + 1) * 0.5
    end

    -- prefix (심판/보스)
    love.graphics.setColor(prefixCol[1], prefixCol[2], prefixCol[3], prefixCol[4] or 1)
    love.graphics.print(titleLeft1, tx, ty, 0, scale, scale)
    local x2 = tx + math.floor((font:getWidth(titleLeft1) * scale) + 0.5)

    -- " 까지 "
    love.graphics.setColor(baseCol[1], baseCol[2], baseCol[3], baseCol[4] or 1)
    love.graphics.print(titleLeft2, x2, ty, 0, scale, scale)
    local xNum = x2 + math.floor((font:getWidth(titleLeft2) * scale) + 0.5)

    -- number: base -> red
    local nr = baseCol[1] + (numBlinkCol[1] - baseCol[1]) * u
    local ng = baseCol[2] + (numBlinkCol[2] - baseCol[2]) * u
    local nb = baseCol[3] + (numBlinkCol[3] - baseCol[3]) * u
    local na = (baseCol[4] or 1) + ((numBlinkCol[4] or 1) - (baseCol[4] or 1)) * u
    love.graphics.setColor(nr, ng, nb, na)
    love.graphics.print(titleNum, xNum, ty, 0, scale, scale)
    local xRight = xNum + math.floor((font:getWidth(titleNum) * scale) + 0.5)

    -- suffix
    love.graphics.setColor(baseCol[1], baseCol[2], baseCol[3], baseCol[4] or 1)
    love.graphics.print(titleRight, xRight, ty, 0, scale, scale)
  end

  -- Power-gap line: "전력차:" + alert icons
  local _dangerXOff = (_gl == 'en') and (tonumber(txt.dangerXOffsetEn or 0) or 0) or 0
  local dangerX = math.floor((txt.dangerX or 0) + _dangerXOff + 0.5)
  local dangerY = oy + math.floor((txt.dangerY or 0) + 0.5)
  local dangerLabelY = dangerY + math.floor(tonumber(txt.dangerLabelYOffsetPx or 0) or 0)
  local label = lang.getText('wave_power_gap_label', _gl)
  local colors = txt.colors or {}
  local baseCol = colors.base or { 1, 1, 1, 1 }
  local powerCol = colors.powerGap or baseCol
  love.graphics.setColor(powerCol[1], powerCol[2], powerCol[3], powerCol[4] or 1)
  love.graphics.print(label, dangerX, dangerLabelY, 0, scale, scale)

  local count = math.max(0, math.floor(tonumber(st.dangerCount or 0) or 0))
  if count > 0 then
    local ix = dangerX +
        math.floor(font:getWidth(label) * scale + math.floor((txt.iconStartGapPx or 10) * scale + 0.5) + 0.5)
    local iy = dangerY
    local iconScale = txt.iconScale or 1
    iconScale = math.max(1, math.floor((iconScale * scale) + 0.5))
    local gap = math.floor((txt.iconGapPx or 4) * scale + 0.5)
    local iw, ih = icon:getWidth() * iconScale, icon:getHeight() * iconScale
    local yAdj = math.floor(((font:getHeight() * scale) - ih) / 2 + 0.5)
    for i = 1, count do
      local dx = ix + (i - 1) * (iw + gap)
      -- Use the original sprite colors (no tint)
      love.graphics.setColor(1, 1, 1, 1)
      love.graphics.draw(icon, dx, iy + yAdj, 0, iconScale, iconScale)
    end
  end

  love.graphics.pop()
end

-- 다음 심판/보스 웨이브까지: '<아이콘> 까지 N 남음' 텍스트만 (배너·전력차·슬라이드 없음)
function M.drawJudgementWavesLeftHud(ui, battlefield, assets, showHud)
  if not showHud then return end
  local cfg = ui and (ui.judgementCountdownText or ui.judgementWavesLeftHud)
  if not (cfg and cfg.enabled ~= false) then return end
  local bf = battlefield
  if not (bf and bf.getNextSuddenDeathWaveInfo) then return end
  local curWid = (bf.wave and tonumber(bf.wave.id)) or 0
  local kind, wl, inWave
  -- Only treat "current wave" while we are actually in battle.
  -- Once battle ends and we are back to spin/prep, immediately show the NEXT sudden-death wave countdown.
  if (bf.mode == 'battle') and curWid > 0 and (curWid % 10) == 5 then
    kind, wl, inWave = 'judgement', 0, true
  elseif (bf.mode == 'battle') and curWid > 0 and (curWid % 10) == 0 then
    kind, wl, inWave = 'boss', 0, true
  else
    local info = bf:getNextSuddenDeathWaveInfo()
    if not info then return end
    kind = info.kind
    wl = math.max(0, (tonumber(info.waveId) or 0) - (tonumber(curWid) or 0))
    inWave = false
  end

  local font = (ui and ui.infoOverlay and ui.infoOverlay.text and (ui.infoOverlay.text.titleFont or ui.infoOverlay.text.bodyFont))
      or (ui and (ui.fontTitle or ui.font))
      or love.graphics.getFont()
  if font then love.graphics.setFont(font) end

  local scale = cfg.scale or 1
  if cfg.integerScale ~= false then
    scale = math.max(1, math.floor(scale + 0.5))
  end

  local _gl = _G.currentGameLang or 'ko'
  local titleLeft2 = lang.getText('wave_countdown_until', _gl)
  local titleNum = tostring(wl)
  local titleRight = lang.getText('wave_countdown_left', _gl)

  local tx = math.floor((cfg.x or 0) + 0.5)
  local ty = math.floor((cfg.y or 0) + 0.5)

  local colors = cfg.colors or {}
  local baseCol = colors.base or { 1, 1, 1, 1 }
  local judgeCol = colors.judge or baseCol
  local numBlinkCol = colors.numberBlink or { 1, 0.2, 0.2, 1 } -- (legacy) kept for compatibility

  local blink = cfg.blink or {}
  local wlMin = tonumber(blink.min) or 1
  local wlMax = tonumber(blink.max) or 2
  local blinkNumber = (blink.enabled ~= false) and (wl >= wlMin) and (wl <= wlMax)
  local f = tonumber(blink.freqHz or 3.0) or 3.0
  if f <= 0 then f = 3.0 end
  local tnow = (love.timer and love.timer.getTime and love.timer.getTime()) or 0
  local s = math.sin(2 * math.pi * f * tnow)
  local u
  if not blinkNumber then
    u = 0
  elseif blink.square ~= false then
    u = (s >= 0) and 1 or 0
  else
    u = (s + 1) * 0.5
  end

  love.graphics.push('all')
  -- Prefix icon (battle_small for judgement, boss_small for boss)
  local icon = assets and assets.ui and ((kind == 'boss') and (assets.ui.waveBossIconSmall or assets.ui.waveBossIcon) or
    (assets.ui.waveBattleIconSmall or assets.ui.waveBattleIcon))
  local x2 = tx
  if icon then
    local iconScale = (tonumber(cfg.iconScale or 1) or 1) * scale
    if cfg.integerScale ~= false then
      iconScale = math.max(1, math.floor(iconScale + 0.5))
    end
    local gap = tonumber((inWave and cfg.inWaveIconGapPx) or cfg.iconGapPx or 6) or 6
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.draw(icon, tx, ty, 0, iconScale, iconScale)
    x2 = tx + math.floor((icon:getWidth() * iconScale) + (gap * scale) + 0.5)
  else
    -- Fallback to old text if icon missing
    local titleLeft1 = (kind == 'boss') and lang.getText('wave_countdown_boss', _gl) or lang.getText('wave_countdown_judge', _gl)
    local prefixCol = (kind == 'boss') and (colors.boss or baseCol) or judgeCol
    love.graphics.setColor(prefixCol[1], prefixCol[2], prefixCol[3], prefixCol[4] or 1)
    love.graphics.print(titleLeft1, tx, ty, 0, scale, scale)
    x2 = tx + math.floor((font:getWidth(titleLeft1) * scale) + 0.5)
  end

  if inWave then
    local inWaveText = (_gl == 'en') and (cfg.inWaveTextEn or cfg.inWaveText) or (cfg.inWaveText or '현재 웨이브')
    love.graphics.setColor(baseCol[1], baseCol[2], baseCol[3], baseCol[4] or 1)
    love.graphics.print(inWaveText, x2, ty, 0, scale, scale)
  else
    love.graphics.setColor(baseCol[1], baseCol[2], baseCol[3], baseCol[4] or 1)
    love.graphics.print(titleLeft2, x2, ty, 0, scale, scale)
    local xNum = x2 + math.floor((font:getWidth(titleLeft2) * scale) + 0.5)

    -- Number color: always match the old judgement/boss prefix "yellow" tone (judgeCol).
    -- Blink is applied via alpha only so the color itself never changes.
    local aHigh = (judgeCol[4] or 1)
    local aLow = aHigh * 0.35
    local na = aHigh - (aHigh - aLow) * u
    love.graphics.setColor(judgeCol[1], judgeCol[2], judgeCol[3], na)
    ui._wavesLeftCountImpact = ui._wavesLeftCountImpact or {}
    CountImpact.track(ui._wavesLeftCountImpact, wl, ui)
    local punchX, punchY, jitterX = CountImpact.getPunch(ui._wavesLeftCountImpact)
    local numberScaleX, numberScaleY = scale * punchX, scale * punchY
    local numberW = font:getWidth(titleNum)
    local numberH = font:getHeight()
    local numberX = xNum + (numberW * scale - numberW * numberScaleX) * 0.5 + jitterX
    local numberY = ty + (numberH * scale - numberH * numberScaleY) * 0.5
    love.graphics.print(titleNum, math.floor(numberX + 0.5), math.floor(numberY + 0.5), 0,
      numberScaleX, numberScaleY)
    local xRight = xNum + math.floor((font:getWidth(titleNum) * scale) + 0.5)

    love.graphics.setColor(baseCol[1], baseCol[2], baseCol[3], baseCol[4] or 1)
    love.graphics.print(titleRight, xRight, ty, 0, scale, scale)
  end
  love.graphics.setColor(1, 1, 1, 1)
  love.graphics.pop()
end

-- Exported helpers for other modules
function M.isCoreMessageVisible(ui)
  return ui and ui._coreMsg and ui._coreMsg.phase and ui._coreMsg.phase ~= 'idle'
end

function M.hitTestCoreScroll(ui, assets, vx, vy)
  local idata = assets and assets.ui and assets.ui.coreScrollData
  if not idata then return false end
  local px = math.floor(vx + 0.5)
  local py = math.floor(vy + 0.5)
  local iw, ih = idata:getDimensions()
  if px < 0 or py < 0 or px >= iw or py >= ih then return false end
  local _, _, _, a = idata:getPixel(px, py)
  return (a or 0) > 0.05
end

-- Draw battlefield section/shop icons (z-order controlled by caller). Draws within given battlefield area.
function M.drawBattlefieldSectionIcons(ui, area, assets)
  local cfg = ui and ui.battlefieldSections
  if not (cfg and cfg.enabled and area and assets) then return nil end
  local alpha = cfg.alpha or 1.0
  local shopMode = (ui and ui._shopMode) or false
  local stoneMode = (ui and ui._stoneMode) or false
  local stoneSectionVisible = ui and ui.battlefield and ui.battlefield.sandboxMode == true
  -- If class/promotion selection modal active, suppress shopMode/stoneMode toggling visuals
  if ui and ui._promotionSelect and ui._promotionSelect.active then
    shopMode = false
    stoneMode = false
  end
  local timer = ui and ui._waveTimer or (ui and ui.battlefield and ui.battlefield.waveTimer)
  local lockSecs = (cfg.preBattleLockSecs or 3.0)
  local remaining
  if timer and timer.dur and timer.dur > 0 then
    remaining = (timer.dur or 0) - (timer.t or 0)
  end
  local preBattleLock = remaining and remaining <= lockSecs
  -- Choose bright/dark variants based on current mode
  local imgBattle
  local imgShop
  local imgStone
  if assets.ui then
    if stoneMode then
      imgBattle = assets.ui.battlefieldSectionDark or assets.ui.battlefieldSection
      imgShop   = assets.ui.shopSectionDark or assets.ui.shopSection
      imgStone  = assets.ui.stoneSection or assets.ui.stoneSectionDark
    elseif shopMode then
      imgBattle = assets.ui.battlefieldSectionDark or assets.ui.battlefieldSection
      imgShop   = assets.ui.shopSection or assets.ui.shopSectionDark
      imgStone  = assets.ui.stoneSectionDark or assets.ui.stoneSection
    else
      imgBattle = assets.ui.battlefieldSection or assets.ui.battlefieldSectionDark
      imgShop   = assets.ui.shopSectionDark or assets.ui.shopSection
      imgStone  = assets.ui.stoneSectionDark or assets.ui.stoneSection
    end
  end
  if not stoneSectionVisible then
    imgStone = nil
  end
  local function anchorPos(iconCfg, img)
    if not iconCfg then return nil end
    local axName = iconCfg.anchor or 'battlefield-top-left'
    local bx, by = area.x, area.y
    local bw, bh = area.w, area.h
    local ix, iy
    if axName == 'battlefield-top-left' then
      ix = bx + (iconCfg.x or 0)
      iy = by + (iconCfg.y or 0)
    elseif axName == 'battlefield-top-right' then
      local iw = img and img:getWidth() or 0
      ix = bx + bw - iw * (iconCfg.scale or 1) - (iconCfg.x or 0)
      iy = by + (iconCfg.y or 0)
    elseif axName == 'battlefield-bottom-left' then
      local ih = img and img:getHeight() or 0
      ix = bx + (iconCfg.x or 0)
      iy = by + bh - ih * (iconCfg.scale or 1) - (iconCfg.y or 0)
    elseif axName == 'battlefield-bottom-right' then
      local iw = img and img:getWidth() or 0
      local ih = img and img:getHeight() or 0
      ix = bx + bw - iw * (iconCfg.scale or 1) - (iconCfg.x or 0)
      iy = by + bh - ih * (iconCfg.scale or 1) - (iconCfg.y or 0)
    else
      ix = bx + (iconCfg.x or 0)
      iy = by + (iconCfg.y or 0)
    end
    return ix, iy
  end
  ui._bfSecHover = ui._bfSecHover or {
    battlefield = { u = 0, hard = false },
    shop = { u = 0, hard = false },
    stone = { u = 0, hard = false }
  }
  local function drawIcon(img, iconCfg, key, isDark)
    if not img or not iconCfg then return end
    local scale = iconCfg.scale or 1.0
    local ix, iy = anchorPos(iconCfg, img)
    if not ix then return end
    local st = ui._bfSecHover[key]
    local mx = (ui and ui.tooltip and ui.tooltip.mouseX) or -9999
    local my = (ui and ui.tooltip and ui.tooltip.mouseY) or -9999
    local iw, ih = img:getWidth(), img:getHeight()
    local bw, bh = math.floor(iw * scale + 0.5), math.floor(ih * scale + 0.5)
    local hovered = false
    local blockHover = false
    if ui then
      if ui._coreSelect and ui._coreSelect.active then blockHover = true end
      if ui._promotionSelect and ui._promotionSelect.active then blockHover = true end
      -- Removed _coreMsg check to allow hover while message is visible
      -- if ui._coreMsg and ui._coreMsg.phase and ui._coreMsg.phase ~= 'idle' then blockHover = true end
      if ui.pauseOverlayState and (ui.pauseOverlayState.settingsMode or ui.pauseOverlayState.active) then blockHover = true end
      if ui._infoOverlayUnit then blockHover = true end
      -- Block hover during Game Over or Imprint Selection Modal
      if ui.battlefield and ui.battlefield.gameOver then blockHover = true end
      if ui.battlefield and ui.battlefield.imprintModal and ui.battlefield.imprintModal.active then blockHover = true end
    end
    if mx ~= -9999 and not blockHover then
      if mx >= ix and mx < ix + bw and my >= iy and my < iy + bh then hovered = true end
    end

    -- Force reset hover state if blocked, to ensure no lingering effects
    if blockHover then
      hovered = false
      st.hard = false
      st.u = 0 -- Instant reset
    end

    st.hard = hovered
    local targetU = hovered and 1.0 or 0.0
    st.u = (st.u or 0) + (targetU - (st.u or 0)) * 0.25
    local shiftLeft = (cfg.hover and cfg.hover.shiftLeftPx) or 4
    local shift = (isDark and shiftLeft or 0) * (st.u or 0)
    local drawX = ix - math.floor(shift + 0.5)
    -- Vertical shake for section icons: short deny-shake on click only (no continuous shake)
    local drawY = iy
    local animScale = 1.0
    local animAlpha = 1.0
    if key == 'shop' and isDark then
      -- During promotion/class selection: no continuous wobble, just disabled state
      -- (Deny shake is handled by click event in hitTestBattlefieldSectionIcons)

      -- Check for persistent shop notification (every 2 waves)
      if ui and ui.shopNotification then
        local now = love.timer.getTime()
        -- Continuous pulse/blink
        animScale = 1.0 + 0.15 * math.abs(math.sin(now * 3))
        animAlpha = 0.5 + 0.5 * math.abs(math.sin(now * 10))
        -- Check for item refresh animation
      elseif ui and ui._shopRefreshAnim then
        local anim = ui._shopRefreshAnim
        local now = love.timer.getTime()
        local dt = now - (anim.startT or now)
        if dt > (anim.duration or 4.0) then
          ui._shopRefreshAnim = nil
        else
          -- Pulse scale: 1.0 to 1.15
          animScale = 1.0 + 0.15 * math.abs(math.sin(dt * 3))
          -- Blink alpha: 0.5 to 1.0
          animAlpha = 0.5 + 0.5 * math.abs(math.sin(dt * 10))
        end
      end
    end
    local denyKey = (key == 'shop' or key == 'stone') and key or nil
    local deny = denyKey and ui._bfSecDenyShake and ui._bfSecDenyShake[denyKey]
    if deny and deny.t0 and deny.dur then
      local now = love.timer.getTime()
      local el = now - (deny.t0 or 0)
      if el <= (deny.dur or 0) then
        local amp = deny.amp or 3
        local freq = deny.freq or 14
        -- ease-out envelope similar to core scroll deny-shake
        local u = math.max(0, math.min(1, el / math.max(0.0001, deny.dur)))
        local env = 1.0 - u
        local dy = math.floor(math.sin(2 * math.pi * freq * el) * amp * env + 0.5)
        drawY = iy + dy
      elseif ui._bfSecDenyShake then
        ui._bfSecDenyShake[denyKey] = nil
      end
    end
    love.graphics.setColor(1, 1, 1, alpha * animAlpha)

    -- Adjust draw position for centered scaling if animating
    local finalScale = scale * animScale
    local finalX = drawX
    local finalY = drawY
    if animScale ~= 1.0 then
      local cx = drawX + (bw / 2)
      local cy = drawY + (bh / 2)
      finalX = cx - (img:getWidth() * finalScale / 2)
      finalY = cy - (img:getHeight() * finalScale / 2)
    end
    love.graphics.draw(img, math.floor(finalX + 0.5), math.floor(finalY + 0.5), 0, finalScale, finalScale)
  end
  local isBattleDark = (assets.ui and imgBattle == assets.ui.battlefieldSectionDark) or false
  local isShopDark   = (assets.ui and imgShop == assets.ui.shopSectionDark) or false
  local isStoneDark  = (assets.ui and imgStone == assets.ui.stoneSectionDark) or false

  -- Override X positions based on which mode is active
  -- Active: 376, Inactive: 382
  local bX, sX, stX  = 382, 382, 382
  if stoneMode then
    stX = 376
  elseif shopMode then
    sX = 376
  else
    bX = 376
  end

  local battleCfg = cfg.battlefield
  local shopCfg   = cfg.shop
  local stoneCfg  = cfg.stone

  if battleCfg then battleCfg = { anchor = battleCfg.anchor, x = bX, y = battleCfg.y, scale = battleCfg.scale } end
  if shopCfg then shopCfg = { anchor = shopCfg.anchor, x = sX, y = shopCfg.y, scale = shopCfg.scale or 1 } end
  if stoneSectionVisible and stoneCfg then stoneCfg = { anchor = stoneCfg.anchor, x = stX, y = stoneCfg.y, scale = stoneCfg.scale } end

  drawIcon(imgBattle, battleCfg, 'battlefield', isBattleDark)
  drawIcon(imgShop, shopCfg, 'shop', isShopDark)
  if stoneSectionVisible then
    drawIcon(imgStone, stoneCfg, 'stone', isStoneDark)
  end

  if (not imgBattle) and cfg.battlefield then
    local scale = cfg.battlefield.scale or 1
    local ix, iy = anchorPos(cfg.battlefield, nil)
    local w, h = 64 * scale, 24 * scale
    love.graphics.setColor(0.18, 0.16, 0.14, alpha * 0.9)
    love.graphics.rectangle('fill', ix, iy, w, h, 4, 4)
    love.graphics.setColor(0.42, 0.30, 0.17, alpha)
    love.graphics.rectangle('line', ix + 0.5, iy + 0.5, w - 1, h - 1, 4, 4)
    local font = (ui and ui.fontTitle) or love.graphics.getFont()
    if font then
      local label = 'Battlefield'
      local tw = font:getWidth(label)
      local th = font:getHeight()
      love.graphics.print(label, math.floor(ix + (w - tw) / 2 + 0.5), math.floor(iy + (h - th) / 2 + 0.5))
    end
  end
  if (not imgShop) and cfg.shop then
    local scale = cfg.shop.scale or 1
    local ix, iy = anchorPos(cfg.shop, nil)
    local w, h = 64 * scale, 24 * scale
    love.graphics.setColor(0.18, 0.16, 0.14, alpha * 0.9)
    love.graphics.rectangle('fill', ix, iy, w, h, 4, 4)
    love.graphics.setColor(0.42, 0.30, 0.17, alpha)
    love.graphics.rectangle('line', ix + 0.5, iy + 0.5, w - 1, h - 1, 4, 4)
    local font = (ui and ui.fontTitle) or love.graphics.getFont()
    if font then
      local label = 'Shop'
      local tw = font:getWidth(label)
      local th = font:getHeight()
      love.graphics.print(label, math.floor(ix + (w - tw) / 2 + 0.5), math.floor(iy + (h - th) / 2 + 0.5))
    end
  end
  if stoneSectionVisible and (not imgStone) and cfg.stone then
    local scale = cfg.stone.scale or 1
    local ix, iy = anchorPos(cfg.stone, nil)
    local w, h = 64 * scale, 24 * scale
    love.graphics.setColor(0.18, 0.16, 0.14, alpha * 0.9)
    love.graphics.rectangle('fill', ix, iy, w, h, 4, 4)
    love.graphics.setColor(0.42, 0.30, 0.17, alpha)
    love.graphics.rectangle('line', ix + 0.5, iy + 0.5, w - 1, h - 1, 4, 4)
    local font = (ui and ui.fontTitle) or love.graphics.getFont()
    if font then
      local label = 'Stone'
      local tw = font:getWidth(label)
      local th = font:getHeight()
      love.graphics.print(label, math.floor(ix + (w - tw) / 2 + 0.5), math.floor(iy + (h - th) / 2 + 0.5))
    end
  end
  love.graphics.setColor(1, 1, 1, 1)
end

-- Hit-test for battlefield/shop icons; returns 'battlefield', 'shop', or nil
function M.hitTestBattlefieldSectionIcons(ui, area, assets, vx, vy)
  local cfg = ui and ui.battlefieldSections
  if not (cfg and cfg.enabled and area and assets and assets.ui) then return nil end
  if ui and ui._tutorialBlockNonSlot
      and not ui._tutorialShopIntroFocus and not ui._tutorialBattleReturnFocus then return nil end
  if ui and ui.pauseOverlayState and (ui.pauseOverlayState.settingsMode or ui.pauseOverlayState.active) then return nil end
  if ui and ui._coreSelect and ui._coreSelect.active then return nil end
  if ui and ui._promotionSelect and ui._promotionSelect.active then return nil end
  if ui and ui.battlefield and ui.battlefield.gameOver then return nil end
  if ui and ui._coinPopupsActive then return nil end
  local function anchorPos(iconCfg, img)
    if not iconCfg then return nil end
    local axName = iconCfg.anchor or 'battlefield-top-left'
    local bx, by = area.x, area.y
    local bw, bh = area.w, area.h
    local ix, iy
    if axName == 'battlefield-top-left' then
      ix = bx + (iconCfg.x or 0)
      iy = by + (iconCfg.y or 0)
    elseif axName == 'battlefield-top-right' then
      local iw = img and img:getWidth() or 0
      ix = bx + bw - iw * (iconCfg.scale or 1) - (iconCfg.x or 0)
      iy = by + (iconCfg.y or 0)
    elseif axName == 'battlefield-bottom-left' then
      local ih = img and img:getHeight() or 0
      ix = bx + (iconCfg.x or 0)
      iy = by + bh - ih * (iconCfg.scale or 1) - (iconCfg.y or 0)
    elseif axName == 'battlefield-bottom-right' then
      local iw = img and img:getWidth() or 0
      local ih = img and img:getHeight() or 0
      ix = bx + bw - iw * (iconCfg.scale or 1) - (iconCfg.x or 0)
      iy = by + bh - ih * (iconCfg.scale or 1) - (iconCfg.y or 0)
    else
      ix = bx + (iconCfg.x or 0)
      iy = by + (iconCfg.y or 0)
    end
    return ix, iy
  end
  local shopMode = (ui and ui._shopMode) or false
  local stoneMode = (ui and ui._stoneMode) or false
  local stoneSectionVisible = ui and ui.battlefield and ui.battlefield.sandboxMode == true
  if ui and ui._promotionSelect and ui._promotionSelect.active then
    -- Disable shop section hit-test entirely during promotion/class selection
    shopMode = false
    stoneMode = false
  end
  local timer = ui and ui._waveTimer or (ui and ui.battlefield and ui.battlefield.waveTimer)
  local lockSecs = (cfg.preBattleLockSecs or 3.0)
  local remaining
  if timer and timer.dur and timer.dur > 0 then
    remaining = (timer.dur or 0) - (timer.t or 0)
  end
  local preBattleLock = remaining and remaining <= lockSecs
  -- Check if shop mode is locked by timestamp set when timer crosses 1s or battle clock is pressed
  local now = love.timer.getTime()
  local pressedLock = (ui and ui._shopModeLockUntil and now <= ui._shopModeLockUntil) or false
  local imgBattle, imgShop, imgStone
  if stoneMode then
    imgBattle = assets.ui.battlefieldSectionDark or assets.ui.battlefieldSection
    imgShop   = assets.ui.shopSectionDark or assets.ui.shopSection
    imgStone  = assets.ui.stoneSection or assets.ui.stoneSectionDark
  elseif shopMode then
    imgBattle = assets.ui.battlefieldSectionDark or assets.ui.battlefieldSection
    imgShop   = assets.ui.shopSection or assets.ui.shopSectionDark
    imgStone  = assets.ui.stoneSectionDark or assets.ui.stoneSection
  else
    imgBattle = assets.ui.battlefieldSection or assets.ui.battlefieldSectionDark
    imgShop   = assets.ui.shopSectionDark or assets.ui.shopSection
    imgStone  = assets.ui.stoneSectionDark or assets.ui.stoneSection
  end
  if not stoneSectionVisible then
    imgStone = nil
  end
  local function hit(img, iconCfg)
    if not (img and iconCfg) then return false end
    local scale = iconCfg.scale or 1
    local ix, iy = anchorPos(iconCfg, img)
    if not ix then return false end
    local iw, ih = img:getWidth(), img:getHeight()
    local bw, bh = math.floor(iw * scale + 0.5), math.floor(ih * scale + 0.5)
    return vx >= ix and vx < ix + bw and vy >= iy and vy < iy + bh
  end

  -- Override X positions based on which mode is active for consistent hit-tests
  -- Active: 376, Inactive: 382
  local bX, sX, stX = 382, 382, 382
  if stoneMode then
    stX = 376
  elseif shopMode then
    sX = 376
  else
    bX = 376
  end

  local battleCfg = cfg.battlefield
  local shopCfg   = cfg.shop
  local stoneCfg  = cfg.stone

  if battleCfg then battleCfg = { anchor = battleCfg.anchor, x = bX, y = battleCfg.y, scale = battleCfg.scale } end
  if shopCfg then shopCfg = { anchor = shopCfg.anchor, x = sX, y = shopCfg.y, scale = shopCfg.scale or 1 } end
  if stoneSectionVisible and stoneCfg then stoneCfg = { anchor = stoneCfg.anchor, x = stX, y = stoneCfg.y, scale = stoneCfg.scale } end

  local battleHit = hit(imgBattle, battleCfg)
  local stoneHit = hit(imgStone, stoneCfg)
  local stoneSpinActive = ui and ui._stoneActivated and ui._stoneActivated.active
  if battleHit then return 'battlefield' end
  if stoneSpinActive then return nil end
  -- During countdown after 1s (pressedLock) or in the final lock window, block stone toggle and trigger deny-shake
  if (pressedLock or preBattleLock) and stoneHit then
    ui._bfSecDenyShake = ui._bfSecDenyShake or {}
    local cycles = (cfg.preBattleClickShakeCycles or 2)
    local freq = (cfg.preBattleClickShakeHz or 10)
    ui._bfSecDenyShake.stone = {
      t0 = love.timer.getTime(),
      dur = math.max(0.05, cycles / math.max(0.001, freq)),
      amp = (cfg.preBattleClickShakeAmp or 2),
      freq = freq,
    }
    return nil
  end
  if stoneHit then return 'stone' end
  -- During countdown after 1s (pressedLock) or in the final lock window, block shop toggle and trigger deny-shake
  if (pressedLock or preBattleLock) and hit(imgShop, shopCfg) then
    -- Trigger one-shot deny-shake: 1-2 vertical oscillations
    ui._bfSecDenyShake = ui._bfSecDenyShake or {}
    local cycles = (cfg.preBattleClickShakeCycles or 2)
    local freq = (cfg.preBattleClickShakeHz or 10)
    ui._bfSecDenyShake.shop = {
      t0 = love.timer.getTime(),
      dur = math.max(0.05, cycles / math.max(0.001, freq)),
      amp = (cfg.preBattleClickShakeAmp or 2),
      freq = freq,
    }
    return nil
  end
  -- Block shop clicks during promotion/class selection with wobble deny (no toggle)
  if ui and ui._promotionSelect and ui._promotionSelect.active then
    if hit(imgShop, shopCfg) then
      -- Trigger one-shot deny-shake: 1-2 vertical oscillations
      ui._bfSecDenyShake = ui._bfSecDenyShake or {}
      local cycles = (cfg.preBattleClickShakeCycles or 2)
      local freq = (cfg.preBattleClickShakeHz or 10)
      ui._bfSecDenyShake.shop = {
        t0 = love.timer.getTime(),
        dur = math.max(0.05, cycles / math.max(0.001, freq)),
        amp = (cfg.preBattleClickShakeAmp or 2),
        freq = freq,
      }
      return nil
    end
  else
    if hit(imgShop, shopCfg) then return 'shop' end
  end
  return nil
end

-- Draw the core selection modal on top of everything: dims background and
-- shows three scrollscreen sprites with sequential one-shot animation.
function M.drawCoreSelectModal(ui, assets)
  if not (ui and ui._coreSelect and ui._coreSelect.active) then return end
  local ss = assets and assets.ui and assets.ui.scrollScreen
  if not ss then return end
  -- Auto-clear when the core message overlay ends (spec gate)
  if ui._coreMsg and ui._coreMsg.phase == 'idle' then
    -- Allow inventory detail modal or countdown-triggered modal to show regardless of coreScrollMessage visibility
    if not (ui._coreSelect and (ui._coreSelect.mode == 'detail' or ui._coreSelect.fromCountdown)) then
      ui._coreSelect = nil
      return
    end
  end
  -- ensure no scissor clipping before full-screen draw
  love.graphics.setScissor()
  -- Dim entire virtual screen
  local W = (ui and ui.virtual and ui.virtual.W) or love.graphics.getWidth()
  local H = (ui and ui.virtual and ui.virtual.H) or love.graphics.getHeight()
  love.graphics.push('all')
  love.graphics.setColor(0, 0, 0, 0.65)
  love.graphics.rectangle('fill', 0, 0, W, H)
  -- Update one-shot sequential animations (left -> mid -> right)
  local now = love.timer.getTime()
  local sel = ui._coreSelect
  local cfgSel = (ui and ui.coreSelect) or {}
  sel.speed = sel.speed or cfgSel.animationFrameSec or 0.07
  sel.frames = ss.frames or 4
  -- Initialize items (detail mode shows only the middle scroll)
  if sel.mode == 'detail' then
    sel.left = nil
    sel.right = nil
    sel.mid = sel.mid or { started = sel.startT or now, done = false, frame = 1 }
  else
    sel.left  = sel.left or { started = sel.startT or now, done = false, frame = 1 }
    sel.mid   = sel.mid or { started = nil, done = false, frame = 1 }
    sel.right = sel.right or { started = nil, done = false, frame = 1 }
  end
  local function advance(item)
    if not item.started then return 1 end
    local el = math.max(0, (now - (item.started or now)))
    local f = math.min(sel.frames, math.floor(el / math.max(1e-6, sel.speed)) + 1)
    if f >= sel.frames then
      f = sel.frames
      item.done = true
    end
    item.frame = f
    return f
  end
  if sel.mode == 'detail' then
    if sel.mid and sel.mid.started and not sel.mid.done then advance(sel.mid) end
  else
    if sel.left and not sel.left.done then advance(sel.left) end
    if sel.left and sel.left.done and not sel.mid.started then sel.mid.started = now end
    if sel.mid and sel.mid.started and not sel.mid.done then advance(sel.mid) end
    if sel.mid and sel.mid.done and not sel.right.started then sel.right.started = now end
    if sel.right and sel.right.started and not sel.right.done then advance(sel.right) end
  end
  -- Compute positions (centered trio) with configurable scale/gap and Y offset
  local fw, fh = ss.frameW, ss.frameH
  local scale = cfgSel.scale or 2
  local gap = cfgSel.gap or 8
  local totalW = fw * scale * 3 + gap * 2
  local cx = math.floor((W - totalW) / 2 + 0.5)
  local cy = math.floor((H - fh * scale) / 2 + 0.5)
  local yOff = math.floor((cfgSel.yOffsetPx or 0) + 0.5)
  cy = cy + yOff
  local xL = cx
  local xM = cx + fw * scale + gap
  local xR = cx + (fw * scale + gap) * 2
  -- Subtle natural shake while animating (quantized to 1px)
  local function shakeOffsets(item, salt)
    if (not item) or (not item.started) or item.done then return 0, 0 end
    local t = now
    local freqA, freqB = 2.2, 3.3
    local amp = 1.0 -- pixels
    local ox = amp * math.sin(2 * math.pi * freqA * t + salt)
    local oy = amp * math.sin(2 * math.pi * freqB * t + salt * 0.7)
    ox = math.floor(ox + 0.5)
    oy = math.floor(oy + 0.5)
    return ox, oy
  end
  -- Draw trio
  love.graphics.setColor(1, 1, 1, 1)
  local function drawOne(item, x, salt)
    local fi = math.max(1, math.min(sel.frames, item.frame or 1))
    local q = ss.quads[fi]
    if q then
      -- Hover logic (active only when animation finished)
      sel._hoverState = sel._hoverState or
          { left = { u = 0, hard = false }, mid = { u = 0, hard = false }, right = { u = 0, hard = false } }
      local hcfg = (ui and ui.coreSelect and ui.coreSelect.hover) or (ui and ui.classCard and ui.classCard.hover) or
          { liftPx = 6, insetEnterPx = 6, leaveExpandPx = 2 }
      local liftPx = hcfg.liftPx or 6
      local insetEnter = hcfg.insetEnterPx or 6
      local leaveExpand = hcfg.leaveExpandPx or 2
      local mx = (ui and ui.tooltip and ui.tooltip.mouseX) or -9999
      local my = (ui and ui.tooltip and ui.tooltip.mouseY) or -9999
      local hoveredNow = false
      local whichKey = (x == xL) and 'left' or ((x == xM) and 'mid' or 'right')
      local stH = sel._hoverState[whichKey]
      -- Compute current draw position with shake
      local jx, jy = shakeOffsets(item, salt)
      local drawX = x + jx
      local drawY = cy + jy
      -- Only test hover if the sprite finished animating and hover is enabled for this modal
      local disableHover = (sel and (sel.disableHover or sel.mode == 'detail')) and true or false

      -- Disable hover if at max capacity (greyed out state)
      local getActive = Cores.getActive
      local activeList = (getActive and getActive()) or {}
      local curCount = #activeList
      local maxCap = (ui and ui.coreCountDisplay and ui.coreCountDisplay.max) or 8
      if curCount >= maxCap then disableHover = true end

      -- Also disable if specific offer is marked greyed
      local idx = (whichKey == 'left') and 1 or ((whichKey == 'mid') and 2 or 3)
      local offer = sel.offers and sel.offers[idx]
      if offer and offer.greyed then disableHover = true end

      if (not disableHover) and item.done and ss.imageData and mx ~= -9999 then
        -- Bounding rect with hysteresis (enter inset, leave expand)
        local bw = fw * scale
        local bh = fh * scale
        local was = stH.hard and true or false
        local function insideRect(px, py, rx, ry, rw, rh)
          return px >= rx and px < (rx + rw) and py >= ry and py < (ry + rh)
        end
        local inEnter = insideRect(mx, my, drawX + insetEnter, drawY + insetEnter, bw - insetEnter * 2, bh - insetEnter *
          2)
        local inLeave = insideRect(mx, my, drawX - leaveExpand, drawY - leaveExpand, bw + leaveExpand * 2,
          bh + leaveExpand * 2)
        local within = (not was) and inEnter or inLeave
        if within then
          -- Map to source pixel and test alpha for current frame
          local u = (mx - drawX) / scale
          local v = (my - drawY) / scale
          if u >= 0 and v >= 0 and u < fw and v < fh then
            local px = math.floor(u + 0.0)
            local py = math.floor(v + 0.0)
            local qx = (fi - 1) * fw
            local qy = 0
            local tx = qx + px
            local ty = qy + py
            local _, _, _, a = ss.imageData:getPixel(tx, ty)
            if (a or 0) > 0.05 then hoveredNow = true end
          end
        end
      end
      stH.hard = hoveredNow
      -- Smooth hover lift
      local targetU = (hoveredNow and item.done) and 1.0 or 0.0
      stH.u = (stH.u or 0) + (targetU - (stH.u or 0)) * 0.25
      local lift = -math.floor(liftPx * (stH.u or 0) + 0.5)
      -- Deny-shake feedback when selection is blocked at max cores
      do
        local ds = sel._denyShake
        if ds and ds.which == whichKey and ds.t0 and ds.dur and ds.amp and ds.freq then
          local t = love.timer.getTime()
          local el = math.max(0, t - (ds.t0 or 0))
          if el <= (ds.dur or 0.35) then
            local u = el / math.max(0.0001, ds.dur)
            local amp = (ds.amp or 3) * (1 - u)
            local dx = math.sin(2 * math.pi * (ds.freq or 14) * el) * amp
            drawX = drawX + math.floor(dx + 0.5)
          else
            -- auto-clear when finished
            sel._denyShake = nil
          end
        end
      end
      -- Draw base sprite with lift applied
      love.graphics.draw(ss.image, q, drawX, drawY + lift, 0, scale, scale)
      -- Publish final drawn top-left position so overlay content can stick to the card
      sel._cardPos = sel._cardPos or { left = {}, mid = {}, right = {} }
      sel._cardPos[whichKey].x = drawX
      sel._cardPos[whichKey].y = drawY + lift
      sel._cardPos[whichKey].done = item.done and true or false
      -- Outline on hover similar to class card (disabled for detail modal)
      if (not disableHover) and (stH.u or 0) > 0.01 then
        local sh = getImageOutlineShader()
        love.graphics.setShader(sh)
        local iw, ih = ss.iw or ss.image:getWidth(), ss.ih or ss.image:getHeight()
        sh:send('texelStep', { 1.0 / (iw * scale), 1.0 / (ih * scale) })
        sh:send('outlineColor', { 237 / 255, 230 / 255, 243 / 255, 1.0 })
        sh:send('threshold', 0.01)
        sh:send('radiusPx', (hcfg.outlineRadiusPx or 2))
        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.draw(ss.image, q, drawX, drawY + lift, 0, scale, scale)
        love.graphics.setShader()
      end
    end
  end
  if sel.left then drawOne(sel.left, xL, 0.61) end
  if sel.mid then drawOne(sel.mid, xM, 1.73) end
  if sel.right then drawOne(sel.right, xR, 2.47) end

  -- Overlay offer content on each scroll screen (icon, name, rarity, desc, duration)
  local offers = ui._coreSelect.offers or {}
  local cards = {
    { slot = sel.left,  x = xL, idx = 1 },
    { slot = sel.mid,   x = xM, idx = 2 },
    { slot = sel.right, x = xR, idx = 3 },
  }
  local function drawOffer(def, baseX, slotItem, whichKey)
    if not def then return end
    -- Draw only after the scroll finished animating so text doesn't jitter with frames
    if not (slotItem and slotItem.done) then return end
    local cfgSel = (ui and ui.coreSelect) or {}
    local scale = cfgSel.scale or 2
    -- Sticky: anchor content to the actual drawn card position (includes shake/lift)
    local slotPos = sel._cardPos
    local p = slotPos and whichKey and slotPos[whichKey]
    local boxX = (p and p.x) or baseX
    local boxY = (p and p.y) or cy
    local content = (cfgSel.content) or {}
    local pad = (content.padPx ~= nil) and content.padPx or (8 * scale)
    local innerX = boxX + pad
    local innerY = boxY + pad
    local innerW = fw * scale - pad * 2
    local innerH = fh * scale - pad * 2
    -- Icon
    do
      local img = Cores.getIcon(def)
      if img then
        local iconCfg = content.icon or {}
        local iconSize = (iconCfg.sizePx or (16 * scale))
        -- Center icon horizontally in the scrollscreen card; iconCfg.x acts as an additional offset from center
        local cardW = fw * scale
        local ix = boxX + math.floor((cardW - iconSize) / 2 + 0.5) + (iconCfg.x or 0)
        local iy = innerY + (iconCfg.y or 0)
        local iw, ih = img:getWidth(), img:getHeight()
        local sx = iconSize / math.max(1, iw)
        local sy = iconSize / math.max(1, ih)
        -- Always-on outline around icon using the same shader as class-card hover
        do
          local _, rcolor = Cores.getRarity(def)
          local sh = getImageOutlineShader()
          love.graphics.setShader(sh)
          sh:send('texelStep', { 1.0 / (math.max(1, iw) * sx), 1.0 / (math.max(1, ih) * sy) })
          sh:send('outlineColor', rcolor or { 1, 1, 1, 1 })
          sh:send('threshold', 0.01)
          sh:send('radiusPx', 1.0)
          love.graphics.setColor(1, 1, 1, 1)
          love.graphics.draw(img, ix, iy, 0, sx, sy)
          love.graphics.setShader()
        end
        -- Draw the icon normally on top
        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.draw(img, ix, iy, 0, sx, sy)
      end
    end
    -- Title line: Name (centered)
    local nameCfg = (content.name) or {}
    local fontTitle = (ui and ui.fontTitle) or love.graphics.getFont()
    if fontTitle then love.graphics.setFont(fontTitle) end
    local defaultDark = { 0.1843137255, 0.1843137255, 0.1843137255, 1 }
    love.graphics.setColor((nameCfg.color) or defaultDark)
    local nameY = innerY + (nameCfg.y or 0)
    -- Prefer localized core names; otherwise strip trailing parenthetical (English) from combined name.
    local _cncgl = _G.currentGameLang or 'ko'
    local rawName = def and def.key and lang.getCoreName(def.key, def.nameKo or def.name, _cncgl) or nil
    if not rawName then
      rawName = (def and (def.nameKo or def.name)) or def.key or ((_cncgl == 'en') and 'Core' or '코어')
      if (not (def and def.nameKo)) and rawName then
        local before = tostring(rawName):match("^(.-)%s*%b()%s*$")
        if before and #before > 0 then rawName = before:gsub("%s+$", "") end
      end
    end
    do
      local cardW = fw * scale
      local tw = measureUiTextWidth(fontTitle, rawName)
      local cx = boxX + math.floor(cardW / 2 + 0.5)
      local nameX = cx - math.floor(tw / 2 + 0.5) + (nameCfg.x or 0)
      love.graphics.print(rawName, nameX, nameY)
    end
    -- Rarity tag with thin outline (outline color = rarity color)
    do
      local rlabel, rcolor = Cores.getRarity(def)
      local rarityCfg = (content.rarity) or {}
      local rx
      local ry
      if rarityCfg.y ~= nil then
        ry = boxY + (rarityCfg.y or 0)
      else
        local gap = (rarityCfg.gapPx ~= nil) and rarityCfg.gapPx or (2 * scale)
        local titleH = measureUiTextHeight(fontTitle)
        if titleH <= 0 then titleH = 12 end
        ry = nameY + titleH + gap
      end
      -- Determine fill color and outline color
      local fillColor = (rarityCfg.color) or { 1, 1, 1, 1 }
      local outlineColor = rcolor or { 1, 1, 1, 1 }
      do
        local cardW = fw * scale
        local fontUse = fontTitle or love.graphics.getFont()
        local tl = rlabel or def.rarity or ''
        local tw = measureUiTextWidth(fontUse, tl)
        local cx = boxX + math.floor(cardW / 2 + 0.5)
        rx = cx - math.floor(tw / 2 + 0.5) + (rarityCfg.x or 0)
        -- Thin outline: draw 4-neighbor offsets by 1px in rarity color
        love.graphics.setColor(outlineColor)
        love.graphics.print(tl, rx - 1, ry)
        love.graphics.print(tl, rx + 1, ry)
        love.graphics.print(tl, rx, ry - 1)
        love.graphics.print(tl, rx, ry + 1)
        -- Fill on top
        love.graphics.setColor(fillColor)
        love.graphics.print(tl, rx, ry)
      end
      if rarityCfg.y == nil then
        local titleH = measureUiTextHeight(fontTitle)
        if titleH <= 0 then titleH = 12 end
        innerY = ry + titleH + (2 * scale)
      end
    end
    -- Description
    do
      local descCfg = (content.desc) or {}
      local fontBody = (ui and ui.font) or love.graphics.getFont()
      if fontBody then love.graphics.setFont(fontBody) end
      local baseColor = descCfg.color or { 0.1843137255, 0.1843137255, 0.1843137255, 1 }
      local numColor = descCfg.numberColor or content.numberColor or { 0.8431372549, 0.6941176471, 0.2901960784, 1 }
      local numShadow = descCfg.numberShadow
      local _cdescgl = _G.currentGameLang or 'ko'
      local desc = lang.getCoreDesc(def and def.key, tostring(def and def.desc or ''), _cdescgl)
      local iconMap = {
        ['gold.png'] = assets and assets.tooltipStatIcons and assets.tooltipStatIcons.gold or nil,
        ['essence.png'] = assets and assets.tooltipStatIcons and assets.tooltipStatIcons.essence or nil,
        ['pwr.png'] = assets and assets.tooltipStatIcons and assets.tooltipStatIcons.pwr or nil,
        ['middle.png'] = assets and assets.tooltipStatIcons and assets.tooltipStatIcons.middle or nil,
        ['joker_tooltip.png'] = assets and assets.tooltipStatIcons and assets.tooltipStatIcons.joker_tooltip or nil,
      }
      local iconNoOutline = {
        ['middle.png'] = true,
      }
      local function iconIntegerScale(img)
        if not img then return 1 end
        local fh = measureUiTextHeight(fontBody)
        if fh <= 0 then fh = 12 end
        local targetH = math.max(1, fh * 1.18)
        return math.max(1, math.floor((targetH / math.max(1, img:getHeight())) + 0.5))
      end
      local function tokenVisualWidth(token)
        local img = iconMap[token]
        if img then
          local scaleIcon = iconIntegerScale(img)
          return math.floor(img:getWidth() * scaleIcon + 0.5) + 2
        end
        local fallback = '{' .. tostring(token or '') .. '}'
        local mixedMeasure = rawget(_G, 'measureChineseMixedTextWidth')
        if fontBody and type(mixedMeasure) == 'function' then
          local okMixed, mixedW = pcall(mixedMeasure, fallback, fontBody)
          if okMixed and type(mixedW) == 'number' then return mixedW end
        end
        return fontBody and fontBody:getWidth(fallback) or 0
      end
      local function plainTextWidth(segment)
        segment = tostring(segment or '')
        local mixedMeasure = rawget(_G, 'measureChineseMixedTextWidth')
        if fontBody and type(mixedMeasure) == 'function' then
          local okMixed, mixedW = pcall(mixedMeasure, segment, fontBody)
          if okMixed and type(mixedW) == 'number' then return mixedW end
        end
        return (fontBody and fontBody:getWidth(segment)) or 0
      end
      local function richTextWidth(text)
        local total = 0
        local i = 1
        while i <= #text do
          local s, e, token = string.find(text, "{([%w_%-]+%.png)}", i)
          if not s then
            total = total + plainTextWidth(text:sub(i))
            break
          end
          if s > i then
            total = total + plainTextWidth(text:sub(i, s - 1))
          end
          total = total + tokenVisualWidth(token)
          i = e + 1
        end
        return total
      end
      local function splitWrapUnits(word)
        local units = {}
        local function isTrailingPunctuation(ch)
          return ch == '.' or ch == ',' or ch == '!' or ch == '?' or ch == ';' or ch == ':'
              or ch == ')' or ch == ']' or ch == '}' or ch == '。' or ch == '、'
              or ch == '，' or ch == '！' or ch == '？'
        end
        local function appendChars(s)
          for ch in s:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
            if isTrailingPunctuation(ch) and #units > 0 then
              units[#units] = units[#units] .. ch
            else
              table.insert(units, ch)
            end
          end
        end
        local i = 1
        while i <= #word do
          local s, e, token = string.find(word, "{([%w_%-]+%.png)}", i)
          if s == i then
            table.insert(units, word:sub(s, e))
            i = e + 1
          else
            if s and s > i then
              appendChars(word:sub(i, s - 1))
              i = s
            else
              appendChars(word:sub(i))
              break
            end
          end
        end
        return units
      end

      local function addWrapUnit(lines, cur, unit, width)
        local test = (cur == '' and unit) or (cur .. unit)
        if richTextWidth(test) <= width then
          return test
        end
        if cur ~= '' then table.insert(lines, cur) end
        return unit
      end

      local function isIconWord(word)
        return type(word) == 'string' and word:match("^%{[%w_%-]+%.png%}$") ~= nil
      end

      local function isQuantityWord(word)
        return type(word) == 'string' and word:match("^[%+%-]?%d") ~= nil
      end

      local function collectWrapWords(text)
        local raw = {}
        for word in tostring(text or ''):gmatch('%S+') do
          table.insert(raw, word)
        end
        local words = {}
        local noBreak = {}
        local i = 1
        while i <= #raw do
          local word = raw[i]
          if isIconWord(word) and isQuantityWord(raw[i + 1]) then
            table.insert(words, word .. ' ' .. raw[i + 1])
            noBreak[#words] = true
            i = i + 2
          elseif isQuantityWord(word) and raw[i + 1] then
            table.insert(words, word .. ' ' .. raw[i + 1])
            noBreak[#words] = true
            i = i + 2
          else
            table.insert(words, word)
            i = i + 1
          end
        end
        return words, noBreak
      end

      -- Wrap card descriptions with Korean-friendly fallback splitting.
      local function wrapText(font, text, width)
        if richTextWidth(text) <= width then return { text } end
        local lines = {}
        local cur = ''
        local words, noBreak = collectWrapWords(text)
        for idx, word in ipairs(words) do
          local test = (cur == '' and word) or (cur .. ' ' .. word)
          if richTextWidth(test) <= width then
            cur = test
          else
            local keepTogether = noBreak and noBreak[idx]
            local wordFits = richTextWidth(word) <= width
            if cur ~= '' then
              if wordFits then
                table.insert(lines, cur)
                cur = word
              else
                table.insert(lines, cur)
                cur = ''
                for _, unit in ipairs(splitWrapUnits(word)) do
                  cur = addWrapUnit(lines, cur, unit, width)
                end
              end
            else
              if keepTogether and wordFits then
                cur = word
              elseif wordFits then
                cur = word
              else
                for _, unit in ipairs(splitWrapUnits(word)) do
                  cur = addWrapUnit(lines, cur, unit, width)
                end
              end
            end
          end
        end
        if cur ~= '' then table.insert(lines, cur) end
        if #lines >= 3 then
          local tail = lines[#lines] or ''
          local tailW = richTextWidth(tail)
          local tinyTailW = plainTextWidth('다.')
          if tailW > 0 and tinyTailW > 0 and tailW <= tinyTailW + 2 then
            lines[#lines - 1] = tostring(lines[#lines - 1] or '') .. tail
            table.remove(lines, #lines)
          end
        end
        return lines
      end
      local function drawRichLine(text, x, y)
        if text == '' then return end
        local lastKey = nil
        local lastChar = nil
        local function firstUtf8Char(s)
          return tostring(s or ''):match('[%z\1-\127\194-\244][\128-\191]*')
        end
        local function lastUtf8Char(s)
          local out = nil
          for ch in tostring(s or ''):gmatch('[%z\1-\127\194-\244][\128-\191]*') do
            out = ch
          end
          return out
        end
        local function chunkKey(ch)
          if type(ch) ~= 'string' or ch == '' then return nil end
          if #ch ~= 1 or ch:byte() > 127 then return 'nonAscii' end
          if ch:match('%s') then return 'space' end
          return 'ascii'
        end
        local function boundaryGap(seg)
          if (_G.currentGameLang or 'ko') ~= 'zh' then return 0 end
          local nextKey = chunkKey(firstUtf8Char(seg))
          if not lastKey or not nextKey or nextKey == 'space' then return 0 end
          if (lastKey ~= 'nonAscii') ~= (nextKey ~= 'nonAscii') then return 2 end
          if lastChar == '%' then return 2 end
          return 0
        end
        local function drawSegment(seg, color, shadow)
          if seg == '' then return end
          x = x + boundaryGap(seg)
          if shadow and shadow.color then
            love.graphics.setColor(shadow.color)
            love.graphics.print(seg, x + (shadow.dx or 1), y + (shadow.dy or 1))
          end
          love.graphics.setColor(color)
          love.graphics.print(seg, x, y)
          x = x + plainTextWidth(seg)
          lastChar = lastUtf8Char(seg) or lastChar
          lastKey = chunkKey(lastChar) or lastKey
        end
        local i = 1
        while i <= #text do
          local ts, te, token = string.find(text, "{([%w_%-]+%.png)}", i)
          local ns, ne = string.find(text, "[%+%-]?%d[%d,%.]*", i)
          if (not ts) and (not ns) then
            drawSegment(text:sub(i), baseColor)
            break
          end
          local useIcon = ts and ((not ns) or ts < ns)
          local s = useIcon and ts or ns
          local e = useIcon and te or ne
          if s > i then drawSegment(text:sub(i, s - 1), baseColor) end
          if useIcon then
            local img = iconMap[token]
            if img then
              local layoutFont = (type(rawget(_G, 'getChineseLatinFallbackFont')) == 'function' and _G.getChineseLatinFallbackFont(fontBody)) or fontBody
              local fh = (layoutFont and layoutFont:getHeight()) or (fontBody and fontBody:getHeight()) or 12
              local scaleIcon = iconIntegerScale(img)
              local ix = math.floor(x + 0.5)
              local iy = y + math.floor((fh - img:getHeight() * scaleIcon) * 0.5 + 0.5) + 1
              if not iconNoOutline[token] then
                local oldShader = love.graphics.getShader()
                local sh = getCoreResourceOutlineShader()
                if sh then
                  love.graphics.setShader(sh)
                  sh:send('texelStep', { 1.0 / math.max(1, img:getWidth() * scaleIcon), 1.0 / math.max(1, img:getHeight() * scaleIcon) })
                  sh:send('outlineColor', { 0.30, 0.22, 0.10, 1.0 })
                  sh:send('threshold', 0.02)
                  love.graphics.setColor(1, 1, 1, 1)
                  love.graphics.draw(img, ix, iy, 0, scaleIcon, scaleIcon)
                  love.graphics.setShader(oldShader)
                end
              end
              love.graphics.setColor(1, 1, 1, 1)
              love.graphics.draw(img, ix, iy, 0, scaleIcon, scaleIcon)
              x = x + math.floor(img:getWidth() * scaleIcon + 0.5) + 2
              lastKey = nil
              lastChar = nil
            else
              drawSegment(text:sub(s, e), baseColor)
            end
          else
            drawSegment(text:sub(s, e), numColor, numShadow)
          end
          i = e + 1
        end
      end
      local wrapW = descCfg.wrapW or innerW
      local dx = innerX + (descCfg.x or 0)
      local dy = innerY + (descCfg.y or 0)
      local lines = wrapText(fontBody, desc, wrapW)
      local lineGap = (descCfg.lineGapPx ~= nil) and descCfg.lineGapPx or (1 * scale)
      for i, line in ipairs(lines) do
        drawRichLine(line, dx, dy)
        local fontH = measureUiTextHeight(fontBody)
        if fontH <= 0 then fontH = 12 end
        dy = dy + fontH + lineGap
        if i >= (descCfg.maxLines or 4) then break end -- avoid overflow
      end
    end
    -- Trigger info
    do
      local durCfg = (content.duration) or {}
      local fontSmall = (ui and ui.font) or love.graphics.getFont()
      if fontSmall then love.graphics.setFont(fontSmall) end
      local labelColor = durCfg.labelColor or { 0.5411764706, 0.4784313725, 0.3725490196, 1 }
      local valueColor = durCfg.valueColor or { 0.3098039216, 0.2705882353, 0.2156862745, 1 }
      local coreLang = _G.currentGameLang or 'ko'
      local labelText = lang.getText('core_trigger_label', coreLang)
      local valueText = lang.getCoreTrigger(def and def.key, tostring(def.triggerText or '상시'), coreLang)
      local dx
      local dy
      if durCfg.y ~= nil then
        dy = boxY + (durCfg.y or 0)
      else
        local padBottom = (durCfg.bottomPadPx ~= nil) and durCfg.bottomPadPx or (6 * scale)
        local smallH = measureUiTextHeight(fontSmall)
        if smallH <= 0 then smallH = 12 end
        dy = boxY + fh * scale - smallH - padBottom
      end
      do
        local cardW = fw * scale
        local maxTextW = math.max(1, cardW - math.floor(12 * scale + 0.5))
        local function fitTextToWidth(text, maxW)
          text = tostring(text or '')
          if not fontSmall or not fontSmall.getWidth or measureUiTextWidth(fontSmall, text) <= maxW then return text end
          local suffix = '..'
          local suffixW = measureUiTextWidth(fontSmall, suffix)
          local limit = math.max(0, maxW - suffixW)
          local out = ''
          local u8 = rawget(_G, 'utf8')
          if u8 and u8.codes then
            for _, code in u8.codes(text) do
              local ch = u8.char(code)
              if measureUiTextWidth(fontSmall, out .. ch) > limit then break end
              out = out .. ch
            end
          else
            for i = 1, #text do
              local ch = text:sub(i, i)
              if measureUiTextWidth(fontSmall, out .. ch) > limit then break end
              out = out .. ch
            end
          end
          if out == '' then return suffix end
          return out .. suffix
        end
        local labelW = measureUiTextWidth(fontSmall, labelText)
        if measureUiTextWidth(fontSmall, labelText .. valueText) > maxTextW then
          local compactLabel = (coreLang == 'en') and '' or labelText
          local compactLabelW = measureUiTextWidth(fontSmall, compactLabel)
          labelText = compactLabel
          labelW = compactLabelW
          valueText = fitTextToWidth(valueText, maxTextW - labelW)
        end
        local valueW = measureUiTextWidth(fontSmall, valueText)
        local tw = labelW + valueW
        local cx = boxX + math.floor(cardW / 2 + 0.5)
        dx = cx - math.floor(tw / 2 + 0.5) + (durCfg.x or 0)
        love.graphics.setColor(labelColor)
        love.graphics.print(labelText, dx, dy)
        love.graphics.setColor(valueColor)
        love.graphics.print(valueText, dx + labelW, dy)
      end
    end
  end
  for _, card in ipairs(cards) do
    local which = (card.idx == 1) and 'left' or ((card.idx == 2) and 'mid' or 'right')
    drawOffer(offers[card.idx], card.x, card.slot, which)
  end
  -- Draw buttons under the scroll cards: Back (left) and Reroll/버리기 (right)
  do
    local btnImg = assets and assets.ui and assets.ui.coreScrollButton
    local btnData = assets and assets.ui and assets.ui.coreScrollButtonData
    if btnImg then
      local bcfg = (ui and ui.coreSelect and ui.coreSelect.buttons) or {}
      local bw, bh = btnImg:getWidth(), btnImg:getHeight()
      local bscale = bcfg.scale or 1
      local isDetail = sel and sel.mode == 'detail'
      local gapBtn = bcfg.gapPx or (cfgSel.gap or 8)
      local totalBtnW = isDetail and (bw * bscale * 2 + gapBtn) or (bw * bscale)
      local cxBtns = math.floor((W - totalBtnW) / 2 + 0.5)
      local baseY = cy + fh * scale + (bcfg.yOffsetPx or 10)
      local bxLeft = cxBtns
      local bxRight = isDetail and (cxBtns + bw * bscale + gapBtn) or cxBtns
      -- Hover state and config (prefer button-specific hover over general coreSelect hover)
      sel._btnHoverState = sel._btnHoverState or {}
      sel._btnHoverState.reroll = sel._btnHoverState.reroll or { u = 0, hard = false }
      sel._btnHoverState.back = sel._btnHoverState.back or { u = 0, hard = false }
      local hcfg = (ui and ui.coreSelect and ui.coreSelect.buttons and ui.coreSelect.buttons.hover)
          or (ui and ui.coreSelect and ui.coreSelect.hover)
          or { liftPx = 6, insetEnterPx = 6, leaveExpandPx = 2, outlineRadiusPx = 2 }
      local liftPx = hcfg.liftPx or 6
      local insetEnter = hcfg.insetEnterPx or 6
      local leaveExpand = hcfg.leaveExpandPx or 2
      local mx = (ui and ui.tooltip and ui.tooltip.mouseX) or -9999
      local my = (ui and ui.tooltip and ui.tooltip.mouseY) or -9999
      local function hoveredFor(btnKey, bx, by)
        if not btnData or mx == -9999 then return false end
        -- Rect hysteresis
        local st = sel._btnHoverState[btnKey]
        local was = st.hard and true or false
        local function inside(px, py, rx, ry, rw, rh)
          return px >= rx and px < rx + rw and py >= ry and py < ry + rh
        end
        local rw, rh = bw * bscale, bh * bscale
        local inEnter = inside(mx, my, bx + insetEnter, by + insetEnter, rw - insetEnter * 2, rh - insetEnter * 2)
        local inLeave = inside(mx, my, bx - leaveExpand, by - leaveExpand, rw + leaveExpand * 2, rh + leaveExpand * 2)
        local within = (not was) and inEnter or inLeave
        if not within then return false end
        -- Alpha test
        local u = (mx - bx) / bscale
        local v = (my - by) / bscale
        if u < 0 or v < 0 or u >= bw or v >= bh then return false end
        local px = math.floor(u + 0.0)
        local py = math.floor(v + 0.0)
        local _, _, _, a = btnData:getPixel(px, py)
        return (a or 0) > 0.05
      end
      -- Compute hover and lift per button
      local stL = sel._btnHoverState.back
      local hoverL = isDetail and hoveredFor('back', bxLeft, baseY) or false
      stL.hard = hoverL
      stL.u = (stL.u or 0) + (((hoverL and 1.0 or 0.0) - (stL.u or 0)) * 0.25)
      local stR = sel._btnHoverState.reroll
      local hoverR = hoveredFor('reroll', bxRight, baseY)
      stR.hard = hoverR
      stR.u = (stR.u or 0) + (((hoverR and 1.0 or 0.0) - (stR.u or 0)) * 0.25)
      local liftR = -math.floor(liftPx * (stR.u or 0) + 0.5)
      local liftL = -math.floor(liftPx * (stL.u or 0) + 0.5)
      -- Draw buttons with lift
      love.graphics.setColor(1, 1, 1, 1)
      local byLeft = baseY + liftL
      local byRight = baseY + liftR
      if isDetail then love.graphics.draw(btnImg, bxLeft, byLeft, 0, bscale, bscale) end
      love.graphics.draw(btnImg, bxRight, byRight, 0, bscale, bscale)
      -- Outline on hover
      if isDetail and (stL.u or 0) > 0.01 then
        local sh = getImageOutlineShader()
        love.graphics.setShader(sh)
        sh:send('texelStep', { 1.0 / (bw * bscale), 1.0 / (bh * bscale) })
        sh:send('outlineColor', { 237 / 255, 230 / 255, 243 / 255, 1.0 })
        sh:send('threshold', 0.01)
        sh:send('radiusPx', (hcfg.outlineRadiusPx or 2))
        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.draw(btnImg, bxLeft, byLeft, 0, bscale, bscale)
        love.graphics.setShader()
      end
      if (stR.u or 0) > 0.01 then
        local sh = getImageOutlineShader()
        love.graphics.setShader(sh)
        local iw, ih = btnImg:getWidth(), btnImg:getHeight()
        sh:send('texelStep', { 1.0 / (iw * bscale), 1.0 / (ih * bscale) })
        sh:send('outlineColor', { 237 / 255, 230 / 255, 243 / 255, 1.0 })
        sh:send('threshold', 0.01)
        sh:send('radiusPx', (hcfg.outlineRadiusPx or 2))
        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.draw(btnImg, bxRight, byRight, 0, bscale, bscale)
        love.graphics.setShader()
      end
      -- Labels
      local font = (bcfg.font) or (ui and ui.fontTitle) or love.graphics.getFont()
      if font then love.graphics.setFont(font) end
      local labelScale = (bcfg.labelScale or 1)
      local function drawCentered(text, x, y, color)
        local tw = font and font:getWidth(text) or 0
        local th = font and font:getHeight() or 0
        local ly = y + (bh * bscale - th * labelScale) / 2 + (bcfg.labelYOffsetPx or 0)
        love.graphics.setColor(color or (bcfg.labelColor or { 0.12, 0.12, 0.12, 1 }))
        love.graphics.print(text, math.floor(x + (bw * bscale - tw * labelScale) / 2 + 0.5), math.floor(ly + 0.5), 0,
          labelScale, labelScale)
      end
      local function drawRerollLabel(x, y)
        local text = lang.getText('btn_reroll', _G.currentGameLang or 'ko')
        local price = math.max(0, math.floor(tonumber(sel.rerollCost or (ui and ui._coreSelectRerollCost) or 0) or 0))
        local icon = assets and assets.tooltipStatIcons and assets.tooltipStatIcons.essence
        local textW = font and font:getWidth(text) or 0
        local priceText = tostring(price)
        local priceW = font and font:getWidth(priceText) or 0
        local th = font and font:getHeight() or 0
        local iconScale = 1
        local iconW, iconH = 0, 0
        if icon then
          local iw, ih = icon:getDimensions()
          local targetH = math.max(8, math.floor(th * labelScale * 0.82 + 0.5))
          iconScale = math.max(1, math.floor(targetH / math.max(1, ih) + 0.5))
          iconW, iconH = iw * iconScale, ih * iconScale
        end
        local gap = math.max(3, math.floor(4 * labelScale + 0.5))
        local totalW = textW * labelScale + gap + iconW + math.max(2, gap - 1) + priceW * labelScale
        local startX = math.floor(x + (bw * bscale - totalW) / 2 + 0.5)
        local ly = math.floor(y + (bh * bscale - th * labelScale) / 2 + (bcfg.labelYOffsetPx or 0) + 0.5)
        local denyAge = sel._rerollDenyT and (love.timer.getTime() - sel._rerollDenyT) or nil
        local poor = (ui and tonumber(ui.jungsuBalanceTarget or ui.jungsuBalance or 0) or 0) < price
        local labelColor = bcfg.labelColor or { 0.12, 0.12, 0.12, 1 }
        love.graphics.setColor(labelColor)
        love.graphics.print(text, startX, ly, 0, labelScale, labelScale)
        local curX = startX + textW * labelScale + gap
        if icon then
          local iy = math.floor(y + (bh * bscale - iconH) / 2 + (bcfg.labelYOffsetPx or 0) + 1.5)
          local oldShader = love.graphics.getShader()
          local sh = getCoreResourceOutlineShader()
          if sh then
            love.graphics.setShader(sh)
            sh:send('texelStep', { 1.0 / math.max(1, icon:getWidth() * iconScale), 1.0 / math.max(1, icon:getHeight() * iconScale) })
            sh:send('outlineColor', { 0.30, 0.22, 0.10, poor and 0.72 or 1.0 })
            sh:send('threshold', 0.02)
            love.graphics.setColor(1, 1, 1, poor and 0.72 or 1)
            love.graphics.draw(icon, curX, iy, 0, iconScale, iconScale)
            love.graphics.setShader(oldShader)
          end
          love.graphics.setColor(1, 1, 1, poor and 0.72 or 1)
          love.graphics.draw(icon, curX, iy, 0, iconScale, iconScale)
          curX = curX + iconW + math.max(2, gap - 1)
        end
        if poor then
          local pulse = denyAge and denyAge < 0.35 and (0.35 - denyAge) / 0.35 or 0
          love.graphics.setColor(0.54 + 0.22 * pulse, 0.18, 0.20, 1)
        else
          love.graphics.setColor(labelColor)
        end
        love.graphics.print(priceText, math.floor(curX + 0.5), ly, 0, labelScale, labelScale)
      end
      if isDetail then
        drawCentered(lang.getText('btn_back', _G.currentGameLang or 'ko'), bxLeft, byLeft)
        if sel and sel._discardConfirm == true then
          local confirmColor = bcfg.confirmColor or { 0.62, 0.10, 0.08, 1 }
          drawCentered(lang.getText('btn_confirm', _G.currentGameLang or 'ko'), bxRight, byRight, confirmColor)
        else
          drawCentered(lang.getText('btn_discard', _G.currentGameLang or 'ko'), bxRight, byRight)
        end
      else
        drawRerollLabel(bxRight, byRight)
      end
      -- Publish rects for hit-testing (optional; separate function also recomputes)
      sel._btnRects = {
        back = isDetail and { x = bxLeft, y = byLeft, w = bw * bscale, h = bh * bscale } or nil,
        reroll = { x = bxRight, y = byRight, w = bw * bscale, h = bh * bscale },
      }
    end
  end
  love.graphics.pop()
end

-- Hit test a click on the core selection modal. Returns index 1..3 when a card is clicked, else nil.
function M.hitTestCoreSelectChoice(ui, assets, vx, vy)
  if not (ui and ui._coreSelect and ui._coreSelect.active) then return nil end
  local ss = assets and assets.ui and assets.ui.scrollScreen
  if not ss then return nil end
  local idata = ss.imageData -- for per-pixel alpha test
  local sel = ui._coreSelect
  local offers = sel.offers or {}
  -- Prevent misclicks: only allow choosing after all 3 scrolls are fully shown.
  -- (Detail mode shows only the middle scroll.)
  local function allShown(s)
    if not s then return false end
    if s.mode == 'detail' then
      return (s.mid and s.mid.done) == true
    end
    return (s.left and s.left.done) == true and (s.mid and s.mid.done) == true and (s.right and s.right.done) == true
  end
  if not allShown(sel) then return nil end
  local fw, fh = ss.frameW, ss.frameH
  local cfgSel = (ui and ui.coreSelect) or {}
  local scale = cfgSel.scale or 2
  local gap = cfgSel.gap or 8
  local W = (ui and ui.virtual and ui.virtual.W) or love.graphics.getWidth()
  local H = (ui and ui.virtual and ui.virtual.H) or love.graphics.getHeight()
  local totalW = fw * scale * 3 + gap * 2
  local cx = math.floor((W - totalW) / 2 + 0.5)
  local cy = math.floor((H - fh * scale) / 2 + 0.5)
  local yOff = math.floor((cfgSel.yOffsetPx or 0) + 0.5)
  cy = cy + yOff
  local rects = {
    { x = cx,                          y = cy, w = fw * scale, h = fh * scale, item = sel.left,  key = 'left',  offerIdx = 1 },
    { x = cx + fw * scale + gap,       y = cy, w = fw * scale, h = fh * scale, item = sel.mid,   key = 'mid',   offerIdx = 2 },
    { x = cx + (fw * scale + gap) * 2, y = cy, w = fw * scale, h = fh * scale, item = sel.right, key = 'right', offerIdx = 3 },
  }
  local mx = math.floor(vx + 0.5)
  local my = math.floor(vy + 0.5)
  for i, r in ipairs(rects) do
    local item = r.item
    local hasOffer = offers[r.offerIdx] ~= nil
    -- Allow click only if the card is fully shown.
    local canClick = (hasOffer and item and item.done) == true
    if canClick then
      -- Prefer the exact last drawn top-left (accounts for shake and hover lift)
      local pos = sel._cardPos and r.key and sel._cardPos[r.key]
      local dx = (pos and pos.x) or r.x
      local dy = (pos and pos.y) or r.y
      -- Quick bounding box reject
      if mx >= dx and mx < dx + r.w and my >= dy and my < dy + r.h then
        if idata and item and item.done then
          -- Map to source frame pixel and test alpha (only when animation is done)
          local u = (mx - dx) / scale
          local v = (my - dy) / scale
          if u >= 0 and v >= 0 and u < fw and v < fh then
            local px = math.floor(u + 0.0)
            local py = math.floor(v + 0.0)
            local fi = math.max(1, math.min(ss.frames or #ss.quads or 1, item.frame or 1))
            local qx = (fi - 1) * fw
            local qy = 0
            local tx = qx + px
            local ty = qy + py
            local _, _, _, a = idata:getPixel(tx, ty)
            if (a or 0) > 0.05 then
              return i
            end
          end
        else
          -- Fallback: if no ImageData or animation not done, accept any click in the bounding rect
          return i
        end
      end
    end
  end
  return nil
end

-- Hit test clicks on Back/Reroll buttons under the core selection scroll
function M.hitTestCoreSelectButtons(ui, assets, vx, vy)
  if not (ui and ui._coreSelect and ui._coreSelect.active) then return nil end
  local ss = assets and assets.ui and assets.ui.scrollScreen
  local btnImg = assets and assets.ui and assets.ui.coreScrollButton
  local btnData = assets and assets.ui and assets.ui.coreScrollButtonData
  if not (ss and btnImg) then return nil end
  local fw, fh = ss.frameW, ss.frameH
  local cfgSel = (ui and ui.coreSelect) or {}
  local scale = cfgSel.scale or 2
  local gap = cfgSel.gap or 8
  local W = (ui and ui.virtual and ui.virtual.W) or love.graphics.getWidth()
  local H = (ui and ui.virtual and ui.virtual.H) or love.graphics.getHeight()
  local totalW = fw * scale * 3 + gap * 2
  local cx = math.floor((W - totalW) / 2 + 0.5)
  local cy = math.floor((H - fh * scale) / 2 + 0.5)
  local yOff = math.floor((cfgSel.yOffsetPx or 0) + 0.5)
  cy = cy + yOff
  local bcfg = (ui and ui.coreSelect and ui.coreSelect.buttons) or {}
  local bw, bh = btnImg:getWidth(), btnImg:getHeight()
  local bscale = bcfg.scale or 1
  local isDetail = ui._coreSelect.mode == 'detail'
  local gapBtn = bcfg.gapPx or (cfgSel.gap or 8)
  local totalBtnW = isDetail and (bw * bscale * 2 + gapBtn) or (bw * bscale)
  local bx = math.floor((W - totalBtnW) / 2 + 0.5)
  local baseY = cy + fh * scale + (bcfg.yOffsetPx or 10)
  -- Include hover lift in hit-test so clicks match the visible sprite position
  local hcfg = (ui and ui.coreSelect and ui.coreSelect.buttons and ui.coreSelect.buttons.hover)
      or (ui and ui.coreSelect and ui.coreSelect.hover)
      or { liftPx = 6 }
  local liftPx = hcfg.liftPx or 6
  local st = ui and ui._coreSelect and ui._coreSelect._btnHoverState
  local uL = (st and st.back and st.back.u) or 0
  local uR = (st and st.reroll and st.reroll.u) or 0
  local byLeft = baseY - math.floor(liftPx * uL + 0.5)
  local byRight = baseY - math.floor(liftPx * uR + 0.5)
  local rects = {
    back = isDetail and { x = bx, y = byLeft, w = bw * bscale, h = bh * bscale } or nil,
    right = { x = isDetail and (bx + bw * bscale + gapBtn) or bx, y = byRight, w = bw * bscale, h = bh * bscale },
  }
  local mx = math.floor(vx + 0.5)
  local my = math.floor(vy + 0.5)
  -- Pixel-perfect alpha test if ImageData is available; else fallback to rects
  if btnData then
    if rects.back then
      local r = rects.back
      if mx >= r.x and mx < r.x + r.w and my >= r.y and my < r.y + r.h then
        local u, v = (mx - r.x) / bscale, (my - r.y) / bscale
        if u >= 0 and v >= 0 and u < bw and v < bh then
          local _, _, _, a = btnData:getPixel(math.floor(u), math.floor(v))
          if (a or 0) > 0.05 then return 'back' end
        end
      end
    end
    do
      local r = rects.right
      if mx >= r.x and mx < r.x + r.w and my >= r.y and my < r.y + r.h then
        local u = (mx - r.x) / bscale
        local v = (my - r.y) / bscale
        if u >= 0 and v >= 0 and u < bw and v < bh then
          local px = math.floor(u + 0.0)
          local py = math.floor(v + 0.0)
          local _, _, _, a = btnData:getPixel(px, py)
          if (a or 0) > 0.05 then
            local isDetail = ui and ui._coreSelect and (ui._coreSelect.mode == 'detail')
            return isDetail and 'discard' or 'reroll'
          end
        end
      end
    end
  else
    if rects.back and mx >= rects.back.x and mx < rects.back.x + rects.back.w
        and my >= rects.back.y and my < rects.back.y + rects.back.h then
      return 'back'
    end
    if mx >= rects.right.x and mx < rects.right.x + rects.right.w and my >= rects.right.y and my < rects.right.y + rects.right.h then
      local isDetail = ui and ui._coreSelect and (ui._coreSelect.mode == 'detail')
      return isDetail and 'discard' or 'reroll'
    end
  end
  return nil
end

local function roundi(v) return math.floor(v + 0.5) end

-- Helper: pick the correct unit asset for a symbol and (optional) rank tier
-- grade: optional (e.g. 'advanced' for D★1 드루이드 일러스트)
local function getUnitForSymbol(assets, sym, rank, subclass, grade)
  if not (assets and assets.units) then return nil end
  if sym == 'W' then
    local r = tonumber(rank or 1) or 1
    if r >= 3 and assets.units.MiniSwordMan03 then
      return assets.units.MiniSwordMan03
    elseif r >= 2 and assets.units.MiniSwordMan02 then
      return assets.units.MiniSwordMan02
    end
    return assets.units.MiniSwordMan
  elseif sym == 'A' then
    local r = tonumber(rank or 1) or 1
    if r >= 3 and assets.units.MiniArcherMan03 then
      return assets.units.MiniArcherMan03
    elseif r >= 2 and assets.units.MiniArcherMan02 then
      return assets.units.MiniArcherMan02
    end
    return assets.units.MiniArcherMan
  elseif sym == 'S' then
    local r = tonumber(rank or 1) or 1
    if r >= 3 then
      if subclass == '우드워든' or subclass == 'WoodWarden' then
        return assets.units['우드워든'] or assets.units.MiniSpearMan03
      end
      return assets.units.MiniSpearMan03
    elseif r >= 2 and assets.units.MiniSpearMan02 then
      return assets.units.MiniSpearMan02
    end
    return assets.units.MiniSpearMan
  elseif sym == 'M' then
    -- Mage: rank 1 advanced / subclass 마도사; 2★=주술사; 3★+=현자 엘프 if available
    local r = tonumber(rank or 1) or 1
    if r >= 3 then
      if subclass == '대주술사' then
        return assets.units['대주술사'] or assets.units['현자 엘프']
      elseif subclass == '치유술사' then
        return assets.units['치유술사'] or assets.units['현자 엘프']
      elseif subclass == '대사제' then
        return assets.units['대사제'] or assets.units['현자 엘프']
      elseif subclass == '암흑술사' then
        return assets.units['암흑술사'] or assets.units['현자 엘프']
      end
      if subclass == '본메이지' or subclass == 'BoneMage' then
        return assets.units['본메이지'] or assets.units['현자 엘프']
      elseif subclass == '엘프 현자' then
        return assets.units['엘프 현자'] or assets.units['현자 엘프']
      elseif subclass == '원시법사' then
        return assets.units['원시법사'] or assets.units['현자 엘프']
      end
      return assets.units['현자 엘프']
    elseif r >= 2 then
      if (subclass == '엘프법사') and assets.units['엘프법사'] then
        return assets.units['엘프법사']
      end
      if (subclass == '야생법사') and assets.units['야생법사'] then
        return assets.units['야생법사']
      end
      if assets.units['주술사'] then return assets.units['주술사'] end
    end
    if (subclass == '마도사') and assets.units['마도사'] then
      return assets.units['마도사']
    end
    return assets.units.MiniMage
  elseif sym == 'H' then
    -- Cavalry: rank-aware. Rank 2+ uses '돌격병' when available; else fallback to '기병'
    local r = tonumber(rank or 1) or 1
    if r <= 1 and (subclass == '철기병') and assets.units['철기병'] then
      return assets.units['철기병']
    end
    if r >= 3 then
      -- Check subclass for specific Rank 3 sprites
      if subclass == '엘프기병' or subclass == 'MiniHorseMan03_hp03' then
        return assets.units['MiniHorseMan03_hp03'] or assets.units['엘프기병 (Elf Cavalry)']
      elseif subclass == '성기병' or subclass == 'MiniHorseMan03_hp02' then
        return assets.units['MiniHorseMan03_hp02'] or assets.units['성기병']
      elseif subclass == '엘프 중기병' then
        return assets.units['엘프 중기병']
      elseif subclass == '해골 중기병' then
        return assets.units['해골 중기병']
      elseif subclass == '워베어' then
        return assets.units['워베어']
      elseif subclass == '중기병' or subclass == 'MiniHorseMan03' then
        return assets.units.MiniHorseMan03
      end
      -- Fallback to default Rank 3 (Iron Cavalry style)
      return assets.units.MiniHorseMan03
    elseif r >= 2 and assets.units['돌격병'] then
      return assets.units['돌격병']
    end
    if assets.units['기병'] then return assets.units['기병'] end
  elseif sym == 'D' then
    -- Duelist: 고급 1★=드루이드, 고급 2★ 분기=엔트 등, 일반 2★=황제, 3★+=현자 엘프
    local r = tonumber(rank or 1) or 1
    if subclass == '드루이드' and assets.units['드루이드'] then
      return assets.units['드루이드']
    end
    if subclass == '엔트' and assets.units['엔트'] then
      return assets.units['엔트']
    end
    if subclass == '빅터' and assets.units['빅터'] then
      return assets.units['빅터']
    end
    if subclass == '엔트로드' and assets.units['엔트로드'] then
      return assets.units['엔트로드']
    end
    if subclass == '프랑켄슈타인' and assets.units['프랑켄슈타인'] then
      return assets.units['프랑켄슈타인']
    end
    if subclass == '검황' and assets.units['검황'] then
      return assets.units['검황']
    end
    if subclass == '암흑장군' and assets.units['암흑장군'] then
      return assets.units['암흑장군']
    end
    if r <= 1 and grade == 'advanced' and assets.units['드루이드'] then
      return assets.units['드루이드']
    end
    if r >= 3 and assets.units['현자 엘프'] then
      return assets.units['현자 엘프']
    elseif r >= 2 and assets.units['황제'] then
      return assets.units['황제']
    end
    return assets.units['결투사']
  elseif type(sym) == 'string' and sym:find('ENEMY_') then
    local kind = sym:sub(7)
    if kind == 'Goblin' then
      return assets.units.MiniGoblin
    elseif kind == 'GoblinThief' or kind == 'GoblinTheif' then
      return assets.units.MiniGoblinThief
    elseif kind == 'Orc' then
      return assets.units.MiniOrc
    elseif kind == 'Orc Axe Raider' then
      return assets.units['Orc Axe Raider']
    elseif kind == 'Charge Orc' then
      return assets.units['Charge Orc']
    elseif kind == 'Grimwolf Orc' then
      return assets.units['Grimwolf Orc']
    elseif kind == 'Orc War Chief' then
      return assets.units['Orc War Chief']
    elseif kind == 'Wolf' then
      return assets.units.Wolf
    elseif kind == 'Goblin Rider' then
      return assets.units['Goblin Rider']
    elseif kind == 'Warg Orc' then
      return assets.units['Warg Orc']
    elseif kind == 'Howl Orc' then
      return assets.units['Howl Orc']
    elseif assets.units[kind] then
      return assets.units[kind]
    elseif assets.units['Mini' .. kind] then
      return assets.units['Mini' .. kind]
    end
  end
  if assets and assets.units and assets.units[sym] then
    return assets.units[sym]
  end
  return nil
end



function M.drawPanel(ui, x, y, w, h, radius)
  radius = radius or 8
  x, y, w, h = roundi(x), roundi(y), roundi(w), roundi(h)
  love.graphics.setColor(ui.colors.panel)
  love.graphics.rectangle('fill', x, y, w, h, radius, radius)
  love.graphics.setColor(ui.colors.subtle)
  love.graphics.setLineWidth(1)
  love.graphics.setLineStyle('rough')
  love.graphics.rectangle('line', x + 1, y + 1, w - 2, h - 2, radius - 1, radius - 1)
end

function M.drawSymbol(sym, x, y, size, assets)
  -- If sprite exists, draw centered in the cell
  if assets and assets.icons and assets.icons[sym] then
    local img = assets.icons[sym]
    local iw, ih = img:getWidth(), img:getHeight()
    -- Scale to fit within cell with a small padding
    local pad = math.floor(size * 0.1)
    local maxW, maxH = size - pad * 2, size - pad * 2
    local s = math.max(1, math.min(math.floor(maxW / iw), math.floor(maxH / ih)))
    local drawW, drawH = iw * s, ih * s
    local dx = x + pad + math.floor((maxW - drawW) / 2)
    local dy = y + pad + math.floor((maxH - drawH) / 2)
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.draw(img, math.floor(dx + 0.5), math.floor(dy + 0.5), 0, s, s)
    return
  end

  -- Fallback vector shapes by symbol type
  local pad = math.floor(size * 0.18)
  local inner = size - pad * 2
  if sym == 'W' then
    love.graphics.setColor(0.95, 0.55, 0.55)
    love.graphics.rectangle('fill', x + pad, y + pad, inner, inner)
    love.graphics.setColor(0.2, 0.2, 0.2, 0.25)
    love.graphics.rectangle('line', x + pad, y + pad, inner, inner)
  elseif sym == 'A' then
    love.graphics.setColor(0.55, 0.85, 0.55)
    love.graphics.circle('fill', x + pad + math.floor(inner / 2), y + pad + math.floor(inner / 2), math.floor(inner / 2))
    love.graphics.setColor(0.2, 0.2, 0.2, 0.25)
    love.graphics.circle('line', x + pad + math.floor(inner / 2), y + pad + math.floor(inner / 2), math.floor(inner / 2))
  elseif sym == 'S' then
    love.graphics.setColor(0.55, 0.65, 0.95)
    love.graphics.polygon('fill',
      x + pad, y + pad + inner,
      x + pad, y + pad + math.floor(inner * 0.35),
      x + pad + math.floor(inner * 0.5), y + pad,
      x + pad + inner, y + pad + math.floor(inner * 0.35),
      x + pad + inner, y + pad + inner
    )
    love.graphics.setColor(0.2, 0.2, 0.2, 0.25)
    love.graphics.polygon('line',
      x + pad, y + pad + inner,
      x + pad, y + pad + math.floor(inner * 0.35),
      x + pad + math.floor(inner * 0.5), y + pad,
      x + pad + inner, y + pad + math.floor(inner * 0.35),
      x + pad + inner, y + pad + inner
    )
  elseif sym == 'M' then
    love.graphics.setColor(0.75, 0.55, 0.95)
    love.graphics.polygon('fill',
      x + pad + math.floor(inner * 0.5), y + pad,
      x + pad + inner, y + pad + math.floor(inner * 0.5),
      x + pad + math.floor(inner * 0.5), y + pad + inner,
      x + pad, y + pad + math.floor(inner * 0.5)
    )
    love.graphics.setColor(0.2, 0.2, 0.2, 0.25)
    love.graphics.polygon('line',
      x + pad + math.floor(inner * 0.5), y + pad,
      x + pad + inner, y + pad + math.floor(inner * 0.5),
      x + pad + math.floor(inner * 0.5), y + pad + inner,
      x + pad, y + pad + math.floor(inner * 0.5)
    )
  end
end

-- Prism slot-win border shader: diagonal rainbow using screen coords (matches unit outline formula)
local _prismBorderShader
local function getPrismBorderShader()
  if _prismBorderShader then return _prismBorderShader end
  _prismBorderShader = love.graphics.newShader([[
    extern float u_time;
    vec4 effect(vec4 color, Image tex, vec2 tc, vec2 sc) {
      float p = (sc.x * 0.06 + sc.y * 0.04) + u_time * 1.5;
      float r = 0.70 + 0.30 * sin(p + 0.0);
      float g = 0.65 + 0.35 * sin(p + 2.1);
      float b = 0.75 + 0.25 * sin(p + 4.2);
      return vec4(r, g, b, color.a);
    }
  ]])
  return _prismBorderShader
end

function M.drawGrid(ui, gridRect, slotGrid, assets, reels, win)
  local s = ui.slot
  -- Remove frame and background; draw directly on slotbackground sprite
  -- Use gridRect as-is for symbol area (no padding/frame)
  local ix = gridRect.x
  local iy = gridRect.y
  local iw = gridRect.w
  local ih = gridRect.h
  local colW = iw / s.cols
  -- Global grid FX (machine-synced squash + jitter) published by main.lua
  local gfx = (ui and ui.slot and ui.slot.gridFX) or nil
  local gActive = gfx and (gfx.active == true) or false
  local gSx = (gfx and gfx.sx) or 1.0
  local gSy = (gfx and gfx.sy) or 1.0
  local gJx = (gfx and gfx.jx) or 0
  local gJy = (gfx and gfx.jy) or 0
  local gAx = (gfx and gfx.ax) or 0
  local gAy = (gfx and gfx.ay) or 0

  local function transformXY(x, y)
    if not gActive then return x, y end
    local tx = gAx + (x - gAx) * gSx + gJx
    local ty = gAy + (y - gAy) * gSy + gJy
    return tx, ty
  end

  -- Draw per column either scrolling reel or final 3-row grid using scissor
  local rowH = ih / s.rows
  local size = math.floor(math.min(colW, rowH) * 0.72)
  -- Optional horizontal shift for the entire rightmost column (symbols + outline)
  local rightmostOffset = (ui and ui.slot and ui.slot.rightmostColOffsetPx) or 0
  for c = 1, s.cols do
    local colX = ix + (c - 1) * colW
    if c == s.cols and rightmostOffset ~= 0 then
      colX = colX + rightmostOffset
    end
    -- Precise integer scissor boundaries to avoid clipping artifacts
    local scissorX = math.floor(colX + 0.5)
    local scissorY = math.floor(iy + 0.5)
    local scissorW = math.floor(colW + 0.5)
    local scissorH = math.floor(ih + 0.5)
    -- If grid-wide transform active, transform per-column scissor rectangle around anchor
    if gActive then
      local left = gAx + (colX - gAx) * gSx + gJx
      local right = gAx + ((colX + colW) - gAx) * gSx + gJx
      local top = gAy + (iy - gAy) * gSy + gJy
      local bottom = gAy + ((iy + ih) - gAy) * gSy + gJy
      local x0 = math.min(left, right)
      local x1 = math.max(left, right)
      local y0 = math.min(top, bottom)
      local y1 = math.max(top, bottom)
      scissorX = math.floor(x0 + 0.5)
      scissorY = math.floor(y0 + 0.5)
      scissorW = math.max(0, math.floor((x1 - x0) + 0.5))
      scissorH = math.max(0, math.floor((y1 - y0) + 0.5))
    end
    love.graphics.setScissor(scissorX, scissorY, scissorW, scissorH)
    if reels and reels[c] and reels[c].spinning then
      local rc = reels[c]
      local sequence = rc.sequence
      local seqLen = rc.sequenceLen or (sequence and #sequence) or 0
      if sequence and seqLen > 0 then
        local cx = math.floor(colX + colW / 2 + 0.5)
        local offset = rc.pos or 0
        local baseShift = math.floor(offset)
        local fractional = offset - baseShift

        -- Check for squash effect even during spin (settle phase)
        local squashX = 1.0
        local squashY = 1.0
        if rc.hit then
          squashX = rc.hit.squashX or 1.0
          squashY = rc.hit.squashY or 1.0
        end

        -- Apply vertical impact offset during settle even while spinning
        local impactOffsetPx = 0
        if rc.hit and rc.hit.active then
          impactOffsetPx = (rc.hit.offset or 0) * rowH
        end

        -- Draw enough symbols to fill viewport even during scroll
        -- Iterate by absolute sequence index k and place each at yRow = (k - 1) + offset
        local function wrapi(idx, len)
          return ((idx - 1) % len) + 1
        end
        local function symAt(k)
          if k >= 1 and k <= seqLen then
            return sequence[k]
          end
          -- For k outside the built sequence, read from the live strip around start
          if rc.strip and rc.stripLen and rc.stripStart then
            local stripIdx = wrapi(rc.stripStart + (k - 1), rc.stripLen)
            return rc.strip[stripIdx]
          end
          return nil
        end
        -- k range that covers [-1, rows+1] visual rows
        local kMin = math.ceil(-offset) -- ensures k=0 when offset in [0,1)
        local kMax = math.floor((s.rows + 1) - offset) + 1
        for k = kMin, kMax do
          local sym = symAt(k)
          if sym then
            local yRow = (k - 1) + offset
            local cy = iy + (yRow + 0.5) * rowH + impactOffsetPx
            -- Apply global grid transform to center, then draw symbol scaled around transformed center
            local tcx, tcy = cx, cy
            if gActive then tcx, tcy = transformXY(cx, cy) end
            local preX = math.floor(tcx - size / 2 + 0.5)
            local preY = math.floor(tcy - size / 2 + 0.5)
            -- Simple cull using original sy bounds (safe even with small global transforms)
            if preY + size >= scissorY - rowH and preY <= scissorY + scissorH + rowH then
              love.graphics.push()
              love.graphics.translate(tcx, tcy)
              love.graphics.scale((squashX or 1) * (gActive and gSx or 1), (squashY or 1) * (gActive and gSy or 1))
              love.graphics.translate(-tcx, -tcy)
              M.drawSymbol(sym, preX, preY, size, assets)
              love.graphics.pop()
            end
          end
        end

        -- Debug overlay removed
      end
    else
      -- Not spinning: draw final symbols for this column
      -- Prefer reel-provided finalSymbols (stable during staggered stops). Fallback to slotGrid.
      local finalSyms
      local impactOffsetPx = 0
      local squashX = 1.0
      local squashY = 1.0
      local nudge
      if reels and reels[c] then
        if reels[c].finalSymbols then finalSyms = reels[c].finalSymbols end
        if reels[c].nudge then nudge = reels[c].nudge end
        if reels[c].hit then
          if reels[c].hit.active then
            impactOffsetPx = (reels[c].hit.offset or 0) * rowH
          end
          -- Always apply squash values if they exist (during settle or post-stop)
          squashX = reels[c].hit.squashX or 1.0
          squashY = reels[c].hit.squashY or 1.0
        end
      end

      -- If this reel is being nudged, animate a slide down by one row.
      if nudge and nudge.active and nudge.oldSymbols then
        local old = nudge.oldSymbols
        local dur = nudge.dur or 0.18
        local u = (dur > 0) and math.max(0, math.min(1, (nudge.t or 0) / dur)) or 1
        local slide = u * rowH

        -- Combined scale (local reel squash * global grid squash)
        local combSX = (squashX or 1) * (gActive and gSx or 1)
        local combSY = (squashY or 1) * (gActive and gSy or 1)

        -- Draw 4 symbols (wrap): bottom symbol starts above and slides into top.
        for rr = 0, s.rows do
          -- rr=0 is the new symbol sliding in from top.
          -- rr=1..3 are the existing symbols sliding down.
          local sym
          if rr == 0 then
            sym = nudge.newSymbol or old[s.rows] -- Use pre-calculated new symbol if available
          else
            sym = old[rr]
          end

          if sym then
            local cx = math.floor(colX + colW / 2 + 0.5)
            local cy = math.floor(iy + (rr - 0.5) * rowH + 0.5 + impactOffsetPx + slide)
            local tcx, tcy = cx, cy
            if gActive then tcx, tcy = transformXY(cx, cy) end
            local drawSize = size
            local preX = math.floor(tcx - drawSize / 2 + 0.5)
            local preY = math.floor(tcy - drawSize / 2 + 0.5)

            love.graphics.push()
            love.graphics.translate(tcx, tcy)
            love.graphics.scale(combSX, combSY)
            love.graphics.translate(-tcx, -tcy)
            M.drawSymbol(sym, preX, preY, drawSize, assets)
            love.graphics.pop()
          end
        end
      else
        for r = 1, s.rows do
          local cx = math.floor(colX + colW / 2 + 0.5)
          local cy = math.floor(iy + (r - 0.5) * rowH + 0.5 + impactOffsetPx)
          -- Transform center by global grid FX
          local tcx, tcy = cx, cy
          if gActive then tcx, tcy = transformXY(cx, cy) end
          local preX = math.floor(tcx - size / 2 + 0.5)
          local preY = math.floor(tcy - size / 2 + 0.5)
          local sym = (finalSyms and finalSyms[r]) or (slotGrid and slotGrid[r] and slotGrid[r][c])
          if sym then
            local drawSize = size
            local outline = false
            local wobbleY = 0
            -- highlight FX for winning lines: restore subtle scale pulse and keep yellow outline
            if win and win.active and win.cells and win.cells[r] and win.cells[r][c] then
              local t = win.t or 0
              local d = win.d or 0.35
              local phase = (d and d > 0) and math.min(1, t / d) or 1
              local amp = (ui and ui.slot and ui.slot.winPulse and ui.slot.winPulse.amp) or 0.08 -- subtle
              local scaleUp = 1 + amp * math.sin(phase * math.pi)
              drawSize = math.floor(size * scaleUp)
              outline = true
              -- vertical wobble while highlighted
              do
                local cfg = (ui and ui.slot and ui.slot.winSymbolWobble) or {}
                local aPx = cfg.ampPx or 0
                local hz = cfg.freq or 8.0
                if aPx and aPx > 0 and hz and hz > 0 then
                  local env = 1.0
                  if cfg.decay ~= false and d and d > 0 then
                    env = math.max(0, 1.0 - math.min(1.0, (t or 0) / d))
                  end
                  local raw = aPx * env * math.sin(2 * math.pi * hz * (t or 0))
                  if cfg.quantize ~= false then
                    wobbleY = math.floor(raw + 0.5)
                  else
                    wobbleY = raw
                  end
                  -- apply wobble only to symbol draw, not to outline rectangle
                  local dcy = tcy + wobbleY
                  preY = math.floor(dcy - drawSize / 2 + 0.5)
                  -- update a local for draw center (keep original tcy for outline)
                  _localDrawCY = dcy
                end
              end
            end

            -- Combined scale (local reel squash * global grid squash)
            local combSX = (squashX or 1) * (gActive and gSx or 1)
            local combSY = (squashY or 1) * (gActive and gSy or 1)
            -- Final on-screen size for outline rect
            local finalSizeX = math.floor(drawSize * combSX + 0.5)
            local finalSizeY = math.floor(drawSize * combSY + 0.5)
            local outX = math.floor(tcx - finalSizeX / 2 + 0.5)
            local outY = math.floor(tcy - finalSizeY / 2 + 0.5)

            -- Draw symbol scaled around transformed center (tcx,tcy)
            love.graphics.push()
            local drawCY = _localDrawCY or tcy
            love.graphics.translate(tcx, drawCY)
            love.graphics.scale(combSX, combSY)
            love.graphics.translate(-tcx, -drawCY)
            M.drawSymbol(sym, preX, preY, drawSize, assets)
            love.graphics.pop()

            if outline then
              -- Winning line highlight: pastel gold, pixel-true thickness, no growth/fade — appears stationary.
              -- Compute rectangle based on BASE symbol size (no pulse), so box does not grow.
              local baseFinalSizeX = math.floor(size * combSX + 0.5)
              local baseFinalSizeY = math.floor(size * combSY + 0.5)
              local baseOutX = math.floor(tcx - baseFinalSizeX / 2 + 0.5)
              local baseOutY = math.floor(tcy - baseFinalSizeY / 2 + 0.5)
              -- Define one "pixel" as one source sprite pixel (default 32x32) scaled to screen.
              local baseSpritePx = (ui and ui.slot and (ui.slot.symbolSourcePx or ui.slot.spritePixelSize)) or 32
              baseSpritePx = math.max(1, baseSpritePx)
              local pxX = baseFinalSizeX / baseSpritePx
              local pxY = baseFinalSizeY / baseSpritePx
              local mul = (ui and ui.slot and ui.slot.winOutlinePixelMul) or 1.0
              local px = math.max(1, math.floor((math.min(pxX, pxY) * mul) + 0.5))
              local padSprite = 2 -- 2 sprite px inset
              local pad = padSprite * px
              -- Outer rect (integer aligned)
              local bx = math.floor(baseOutX - pad + 0.5)
              local by = math.floor(baseOutY - pad + 0.5)
              local bw = math.floor(baseFinalSizeX + pad * 2 + 0.5)
              local bh = math.floor(baseFinalSizeY + pad * 2 + 0.5)
              -- Grade-based outline color: matches the grade of the unit spawned by this win
              local wg = (win and win.winGrade) or 'normal'
              local col
              local usePrismShader = false
              if wg == 'prism' then
                usePrismShader = true
              elseif wg == 'legendary' then
                col = { 0.99, 0.80, 0.22, 1 } -- Legendary: gold
              elseif wg == 'rare' then
                col = { 0.44, 0.68, 0.96, 1 } -- Rare: blue
              elseif wg == 'advanced' then
                col = { 0.55, 0.85, 0.55, 1 } -- Advanced: muted green
              else
                col = { 0.92, 0.82, 0.45, 1 } -- Normal: muted yellow
              end
              if usePrismShader then
                local sh = getPrismBorderShader()
                if sh then
                  sh:send('u_time', love.timer.getTime() % 10000)
                  love.graphics.setShader(sh)
                  love.graphics.setColor(1, 1, 1, 1)
                else
                  love.graphics.setColor(0.70, 0.65, 0.75, 1)
                end
              else
                love.graphics.setColor(col[1] or 1, col[2] or 1, col[3] or 1, col[4] or 1)
              end
              -- Draw 4 filled edges with exact pixel thickness (crisp, no AA)
              -- Corner cut: remove one px block at each corner by shortening top/bottom by px on both ends
              -- Top (omit corner px at left/right)
              love.graphics.rectangle('fill', bx + px, by, math.max(0, bw - 2 * px), px)
              -- Bottom (omit corner px at left/right)
              love.graphics.rectangle('fill', bx + px, by + bh - px, math.max(0, bw - 2 * px), px)
              -- Left
              love.graphics.rectangle('fill', bx, by + px, px, bh - 2 * px)
              -- Right edge (no special per-column shift; any column offset is already applied)
              love.graphics.rectangle('fill', bx + bw - px, by + px, px, bh - 2 * px)
              if usePrismShader then love.graphics.setShader() end
              love.graphics.setColor(1, 1, 1, 1)
            end
          end
        end
      end
    end
    love.graphics.setScissor()
  end
end

function M.drawNudgeButtons(ui, nudgeBtns, assets, anims, fx)
  if not nudgeBtns or not assets or not assets.ui or not assets.ui.nudgeButton or not assets.ui.nudgeButtonQuads then return end
  local img = assets.ui.nudgeButton
  local quads = assets.ui.nudgeButtonQuads
  local iscale = math.max(1, math.floor(((ui and ui.scale) or 1) + 0.5))
  local gfx = (ui and ui.slot and ui.slot.gridFX) or nil
  local gActive = gfx and (gfx.active == true) or false
  local gSx = (gfx and gfx.sx) or 1.0
  local gSy = (gfx and gfx.sy) or 1.0
  local gAx = (gfx and gfx.ax) or 0
  local gAy = (gfx and gfx.ay) or 0
  local extraX = (fx and fx.dx) or 0
  local extraY = (fx and fx.dy) or 0
  local blinkAlpha = (fx and fx.blinkAlpha) or 0
  local blinkCol = (fx and fx.blinkCol) or { 1, 0, 0 }

  local nudgeEnabled = (fx and fx.nudgeEnabled == true) or false
  local pulseAlpha = (nudgeEnabled and (fx and fx.pulseAlpha) or 0) or 0
  local pulseCol = (fx and fx.pulseCol) or { 1, 1, 1 }
  local disabledMul = (fx and fx.disabledDimMul) or 0.72
  local hoverIdx = (fx and fx.hoverIdx) or 0

  love.graphics.setColor(1, 1, 1, 1)
  if gActive then
    love.graphics.push()
    -- Scale around machine anchor (translation/jitter is supplied via extraX/extraY)
    love.graphics.translate(gAx, gAy)
    love.graphics.scale(gSx, gSy)
    love.graphics.translate(-gAx, -gAy)
  end
  for i, btn in ipairs(nudgeBtns) do
    local anim = anims and anims[i]
    local frame
    if nudgeEnabled then
      frame = (anim and anim.active) and 2 or 1
    else
      -- Disabled: always show pressed frame to communicate inactivity.
      frame = 2
    end
    local quad = quads[frame]
    if quad then
      -- Draw at integer coordinates to prevent pixel distortion
      local dx = math.floor((btn.x + extraX) + 0.5)
      local dy = math.floor((btn.y + extraY) + 0.5)

      if nudgeEnabled then
        love.graphics.setColor(1, 1, 1, 1)
      else
        local m = math.max(0, math.min(1, disabledMul or 0.72))
        -- Use darker filter for disabled state, but preserve white for shader if any
        local curShader = love.graphics.getShader()
        if not curShader then
          love.graphics.setColor(m, m, m, 0.95)
        else
          love.graphics.setColor(1, 1, 1, 1)
        end
      end
      love.graphics.draw(img, quad, dx, dy, 0, iscale, iscale)

      -- Hover outline for enabled buttons: edge-outline shader like spinstick (constant outlineColor)
      if nudgeEnabled and hoverIdx == i then
        local sh = getImageOutlineShader and getImageOutlineShader()
        if sh then
          local oldShader = love.graphics.getShader()
          love.graphics.setShader(sh)
          -- 1px in texture coords (full sprite sheet dimensions; works with quads)
          local w = img:getWidth()
          local h = img:getHeight()
          local s = tonumber(iscale) or 1
          if s <= 0 then s = 1 end
          sh:send('texelStep', { 1.0 / (w * s), 1.0 / (h * s) })
          sh:send('outlineColor', { 237 / 255, 230 / 255, 243 / 255, 1.0 })
          sh:send('threshold', 0.01)
          sh:send('radiusPx', 2.0)
          love.graphics.setColor(1, 1, 1, 1)
          love.graphics.draw(img, quad, dx, dy, 0, iscale, iscale)
          love.graphics.setShader(oldShader)
        end
      end

      -- Enabled: subtle AAA-ish "ready" glow using additive overlay (no scaling to keep pixels crisp).
      if nudgeEnabled and pulseAlpha > 0 and (not (anim and anim.active)) then
        local bm, am = love.graphics.getBlendMode()
        love.graphics.setBlendMode('add', 'alphamultiply')
        love.graphics.setColor(pulseCol[1] or 1, pulseCol[2] or 1, pulseCol[3] or 1, pulseAlpha)
        love.graphics.draw(img, quad, dx, dy, 0, iscale, iscale)
        love.graphics.setBlendMode(bm, am)
        love.graphics.setColor(1, 1, 1, 1)
      end

      -- Draw blink overlay if active
      if blinkAlpha > 0 then
        love.graphics.setColor(blinkCol[1], blinkCol[2], blinkCol[3], blinkAlpha)
        -- Use 'add' blend mode for a glowing effect, or default for a tint.
        -- Default alpha blending works well for a "filter" look.
        love.graphics.draw(img, quad, dx, dy, 0, iscale, iscale)
      end
    end
  end
  if gActive then
    love.graphics.pop()
  end
end

-- Draw a red blink overlay masked to symbol alpha over the slot grid.
-- alpha: 0..1 overlay opacity per mask, color: {r,g,b}
function M.drawGridBlinkOverlay(ui, gridRect, slotGrid, assets, reels, alpha, color)
  if not ui or not gridRect or not assets then return end
  local s = ui.slot
  if not s then return end
  local ix, iy, iw, ih = gridRect.x, gridRect.y, gridRect.w, gridRect.h
  local colW = iw / s.cols
  local rowH = ih / s.rows
  local size = math.floor(math.min(colW, rowH) * 0.72)
  if (alpha or 0) <= 0 then return end
  local r = (color and color[1]) or 1
  local g = (color and color[2]) or 1
  local b = (color and color[3]) or 1
  -- Global grid FX from main.lua for synchronized squash/jitter
  local gfx = (ui and ui.slot and ui.slot.gridFX) or nil
  local gActive = gfx and (gfx.active == true) or false
  local gSx = (gfx and gfx.sx) or 1.0
  local gSy = (gfx and gfx.sy) or 1.0
  local gJx = (gfx and gfx.jx) or 0
  local gJy = (gfx and gfx.jy) or 0
  local gAx = (gfx and gfx.ax) or 0
  local gAy = (gfx and gfx.ay) or 0
  local function transformXY(x, y)
    if not gActive then return x, y end
    local tx = gAx + (x - gAx) * gSx + gJx
    local ty = gAy + (y - gAy) * gSy + gJy
    return tx, ty
  end
  -- Resolve shader getter robustly even if local forward-declaration isn't bound in this scope
  local shaderGetter = getAlphaMaskTintShader or (M and M.getAlphaMaskTintShader)
  if not shaderGetter then return end
  local sh = shaderGetter(); if not sh then return end
  love.graphics.setShader(sh)
  sh:send('u_tint', { r, g, b })
  sh:send('u_alpha', alpha)
  love.graphics.setColor(1, 1, 1, 1)
  local rightmostOffset = (ui and ui.slot and ui.slot.rightmostColOffsetPx) or 0
  for c = 1, s.cols do
    local colX = ix + (c - 1) * colW
    if c == s.cols and rightmostOffset ~= 0 then colX = colX + rightmostOffset end
    -- Column scissor (respect global grid transform)
    local scissorX = math.floor(colX + 0.5)
    local scissorY = math.floor(iy + 0.5)
    local scissorW = math.floor(colW + 0.5)
    local scissorH = math.floor(ih + 0.5)
    if gActive then
      local left = gAx + (colX - gAx) * gSx + gJx
      local right = gAx + ((colX + colW) - gAx) * gSx + gJx
      local top = gAy + (iy - gAy) * gSy + gJy
      local bottom = gAy + ((iy + ih) - gAy) * gSy + gJy
      local x0 = math.min(left, right)
      local x1 = math.max(left, right)
      local y0 = math.min(top, bottom)
      local y1 = math.max(top, bottom)
      scissorX = math.floor(x0 + 0.5)
      scissorY = math.floor(y0 + 0.5)
      scissorW = math.max(0, math.floor((x1 - x0) + 0.5))
      scissorH = math.max(0, math.floor((y1 - y0) + 0.5))
    end
    love.graphics.setScissor(scissorX, scissorY, scissorW, scissorH)
    -- Spinning vs final draw
    if reels and reels[c] and reels[c].spinning then
      local rc = reels[c]
      local sequence = rc.sequence
      local seqLen = rc.sequenceLen or (sequence and #sequence) or 0
      if sequence and seqLen > 0 then
        local cx = math.floor(colX + colW / 2 + 0.5)
        local offset = rc.pos or 0
        local function wrapi(idx, len) return ((idx - 1) % len) + 1 end
        local function symAt(k)
          if k >= 1 and k <= seqLen then return sequence[k] end
          if rc.strip and rc.stripLen and rc.stripStart then
            local stripIdx = wrapi(rc.stripStart + (k - 1), rc.stripLen)
            return rc.strip[stripIdx]
          end
          return nil
        end
        local impactOffsetPx = 0; if rc.hit and rc.hit.active then impactOffsetPx = (rc.hit.offset or 0) * rowH end
        local squashX = 1.0; local squashY = 1.0
        if rc.hit then
          squashX = rc.hit.squashX or 1.0; squashY = rc.hit.squashY or 1.0
        end
        local kMin = math.ceil(-offset)
        local kMax = math.floor((s.rows + 1) - offset) + 1
        for k = kMin, kMax do
          local sym = symAt(k)
          if sym then
            local yRow = (k - 1) + offset
            local cy = iy + (yRow + 0.5) * rowH + impactOffsetPx
            local tcx, tcy = cx, cy
            if gActive then tcx, tcy = transformXY(cx, cy) end
            local preX = math.floor(tcx - size / 2 + 0.5)
            local preY = math.floor(tcy - size / 2 + 0.5)
            local img = assets.icons and assets.icons[sym]
            if img then
              love.graphics.push()
              love.graphics.translate(tcx, tcy)
              love.graphics.scale((squashX or 1) * (gActive and gSx or 1), (squashY or 1) * (gActive and gSy or 1))
              love.graphics.translate(-tcx, -tcy)
              local iw, ih = img:getWidth(), img:getHeight()
              local pad = math.floor(size * 0.1)
              local maxW, maxH = size - pad * 2, size - pad * 2
              local scale = math.max(1, math.min(math.floor(maxW / iw), math.floor(maxH / ih)))
              love.graphics.draw(img, preX, preY, 0, scale, scale)
              love.graphics.pop()
            else
              -- Fallback: draw simple filled rect in tint color within the cell area
              local pad = math.floor(size * 0.18)
              local inner = size - pad * 2
              love.graphics.setShader()
              love.graphics.setColor(r, g, b, alpha)
              love.graphics.rectangle('fill', preX + pad, preY + pad, inner, inner)
              love.graphics.setColor(1, 1, 1, 1)
              love.graphics.setShader(sh)
            end
          end
        end
      end
    else
      -- Final symbols overlay
      local finalSyms
      local impactOffsetPx = 0
      local squashX = 1.0
      local squashY = 1.0
      if reels and reels[c] then
        if reels[c].finalSymbols then finalSyms = reels[c].finalSymbols end
        if reels[c].hit then
          if reels[c].hit.active then impactOffsetPx = (reels[c].hit.offset or 0) * rowH end
          squashX = reels[c].hit.squashX or 1.0
          squashY = reels[c].hit.squashY or 1.0
        end
      end
      for rri = 1, s.rows do
        local cx = math.floor(colX + colW / 2 + 0.5)
        local cy = math.floor(iy + (rri - 0.5) * rowH + 0.5 + impactOffsetPx)
        local tcx, tcy = cx, cy
        if gActive then tcx, tcy = transformXY(cx, cy) end
        local preX = math.floor(tcx - size / 2 + 0.5)
        local preY = math.floor(tcy - size / 2 + 0.5)
        local sym = (finalSyms and finalSyms[rri]) or (slotGrid and slotGrid[rri] and slotGrid[rri][c])
        if sym then
          local img = assets.icons and assets.icons[sym]
          if img then
            love.graphics.push()
            love.graphics.translate(tcx, tcy)
            love.graphics.scale((squashX or 1) * (gActive and gSx or 1), (squashY or 1) * (gActive and gSy or 1))
            love.graphics.translate(-tcx, -tcy)
            local iw, ih = img:getWidth(), img:getHeight()
            local pad = math.floor(size * 0.1)
            local maxW, maxH = size - pad * 2, size - pad * 2
            local scale = math.max(1, math.min(math.floor(maxW / iw), math.floor(maxH / ih)))
            love.graphics.draw(img, preX, preY, 0, scale, scale)
            love.graphics.pop()
          else
            local pad = math.floor(size * 0.18)
            local inner = size - pad * 2
            love.graphics.setShader()
            love.graphics.setColor(r, g, b, alpha)
            love.graphics.rectangle('fill', preX + pad, preY + pad, inner, inner)
            love.graphics.setColor(1, 1, 1, 1)
            love.graphics.setShader(sh)
          end
        end
      end
    end
    love.graphics.setScissor()
  end
  love.graphics.setShader()
end

local function clamp(x, a, b) return math.max(a, math.min(b, x)) end

local function getHoverOutlineColorForEntity(ui, e)
  if not e then return { 0.93, 0.90, 0.95, 1.0 } end
  local grade = e.grade
  local isPrism = (e.jackpot5th == true) or (grade == 'prism')
  if isPrism then
    -- Prism hover outline is drawn by the outline shader as a multi-color gradient.
    return { 1, 1, 1, 1.0, prism = true }
  end
  if grade == 'advanced' then
    return { 0.45, 1.00, 0.55, 1.0 }
  elseif grade == 'rare' then
    return { 0.35, 0.75, 1.00, 1.0 }
  elseif grade == 'legendary' then
    return { 0.99, 0.80, 0.22, 1.0 }
  end
  return { 0.93, 0.90, 0.95, 1.0 }
end

local Shadow = require('src.ui.shadow')
local Power = require('src.game.power')
local Const = require('src.data.constants')
local Promotion = require('src.game.promotion')

-- Lazy-initialized dissolve shader for absorb VFX
local _dissolveShader
local function getDissolveShader()
  if _dissolveShader then return _dissolveShader end
  local code = [[
    extern number u_cutoff;
    extern vec3 u_tint;
    extern number u_seed;
    vec4 effect(vec4 color, Image tex, vec2 tc, vec2 sc) {
      vec4 px = Texel(tex, tc) * color;
      if (px.a <= 0.001) { return vec4(0.0); }
      // Cheap hash noise based on texture coord and seed
      float n = fract(sin(dot(tc * vec2(127.1, 311.7) + float(u_seed), vec2(269.5,183.3))) * 43758.5453);
      // Mask: remove pixels below cutoff
      float keep = step(float(u_cutoff), n);
      // Edge glow near cutoff
      float glow = smoothstep(float(u_cutoff) - 0.07, float(u_cutoff), n) * (1.0 - smoothstep(float(u_cutoff), float(u_cutoff) + 0.05, n));
      vec3 rgb = mix(u_tint, px.rgb, 1.0 - glow);
      float alpha = px.a * keep + glow * 0.7;
      return vec4(rgb, alpha);
    }
  ]]
  _dissolveShader = love.graphics.newShader(code)
  return _dissolveShader
end

-- White flash shader: draws the sprite as pure white with alpha scaled by u_intensity
local _whiteFlashShader
local function getWhiteFlashShader()
  if _whiteFlashShader then return _whiteFlashShader end
  local code = [[
    extern number u_intensity;
    vec4 effect(vec4 color, Image tex, vec2 tc, vec2 sc) {
      vec4 px = Texel(tex, tc);
      return vec4(1.0, 1.0, 1.0, px.a * u_intensity) * color;
    }
  ]]
  _whiteFlashShader = love.graphics.newShader(code)
  return _whiteFlashShader
end

-- Simple mask shader for stencil: discards transparent pixels
local _maskShader
local function getMaskShader()
  if _maskShader then return _maskShader end
  local code = [[
    vec4 effect(vec4 color, Image tex, vec2 tc, vec2 sc) {
      if (Texel(tex, tc).a < 0.1) discard;
      return vec4(1.0);
    }
  ]]
  _maskShader = love.graphics.newShader(code)
  return _maskShader
end

local _fortifySparkShader = nil
getFortifySparkShader = function()
  if _fortifySparkShader then return _fortifySparkShader end
  _fortifySparkShader = love.graphics.newShader([[
    extern vec4 u_frameUV;   // {minU,minV,sizeU,sizeV}
    extern vec2 u_framePx;   // {frameW, frameH} in pixels
    extern vec2 u_centerPx;  // center within frame in pixels
    extern float u_u;
    extern vec4 u_sparkColor;

    float lineDist(vec2 p, vec2 a, vec2 b) {
      vec2 pa = p - a, ba = b - a;
      float h = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0);
      return length(pa - ba * h);
    }

    vec4 effect(vec4 color, Image tex, vec2 tc, vec2 sc) {
      vec4 texColor = Texel(tex, tc);
      if (texColor.a < 0.1) discard;

      // Normalize into the quad's local UV (0..1)
      vec2 tcL = tc;
      if (u_frameUV.z > 0.0 && u_frameUV.w > 0.0){
        tcL = (tc - u_frameUV.xy) / u_frameUV.zw;
        tcL = clamp(tcL, 0.0, 1.0);
      }
      // Convert into local pixel coords within the frame
      vec2 p = vec2(tcL.x * u_framePx.x, tcL.y * u_framePx.y);

      // Sizes in SPRITE-PIXEL units (stable under scaling/canvases)
      float r1 = 1.0;
      float r2 = (3.0 + 4.0 * u_u);
      float thickness = 0.6;

      float sparkAlpha = 0.0;

      // 1. Center Flash
      float d = length(p - u_centerPx);
      if (d < 1.5 * (1.0 - u_u)) {
        sparkAlpha = 0.4;
      }

      // 2. 4 Lines
      for(int i=0; i<4; i++) {
        float angle = (float(i) / 4.0) * 6.28318 + (u_u * 0.3);
        vec2 p1 = u_centerPx + vec2(cos(angle), sin(angle)) * r1;
        vec2 p2 = u_centerPx + vec2(cos(angle), sin(angle)) * r2;
        if (lineDist(p, p1, p2) < thickness) {
          sparkAlpha = 1.0;
        }
      }

      if (sparkAlpha > 0.0) {
        float outA = sparkAlpha * u_sparkColor.a * color.a;
        return vec4(u_sparkColor.rgb, outA);
      }
      discard;
    }
  ]])
  return _fortifySparkShader
end

-- Simple alpha-mask tint shader: uses texture alpha as mask, outputs solid u_tint color
local _alphaMaskTintShader
getAlphaMaskTintShader = function()
  if _alphaMaskTintShader then return _alphaMaskTintShader end
  local code = [[
    extern vec3 u_tint;
    extern number u_alpha;
    vec4 effect(vec4 color, Image tex, vec2 tc, vec2 sc) {
      float a = Texel(tex, tc).a * color.a * clamp(u_alpha, 0.0, 2.0);
      return vec4(u_tint, a);
    }
  ]]
  _alphaMaskTintShader = love.graphics.newShader(code)
  return _alphaMaskTintShader
end

-- Fortify rim shader: highlights the inner silhouette edge ("hard" / shield feel)
local _fortifyRimShader
getFortifyRimShader = function()
  if _fortifyRimShader then return _fortifyRimShader end
  local code = [[
    extern vec2   u_texSize;   // texture size in pixels
    extern number u_strength;  // 0..1
    extern vec3   u_color;

    vec4 effect(vec4 color, Image tex, vec2 tc, vec2 sc) {
      vec4 px = Texel(tex, tc);
      float a = px.a * color.a;
      if (a < 0.1) discard;

      vec2 stepUV = vec2(1.0 / max(u_texSize.x, 1.0), 1.0 / max(u_texSize.y, 1.0));

      // Sample alpha in 4-neighborhood
      float aL = Texel(tex, tc + vec2(-stepUV.x, 0.0)).a;
      float aR = Texel(tex, tc + vec2( stepUV.x, 0.0)).a;
      float aU = Texel(tex, tc + vec2(0.0, -stepUV.y)).a;
      float aD = Texel(tex, tc + vec2(0.0,  stepUV.y)).a;

      float minN = min(min(aL, aR), min(aU, aD));

      // Inner edge factor: strong when current pixel is solid but neighbor is transparent
      float edge = clamp((a - minN) * 10.0, 0.0, 1.0);
      edge = pow(edge, 1.2);

      float outA = edge * clamp(u_strength, 0.0, 1.0);
      if (outA <= 0.001) discard;

      return vec4(u_color, outA);
    }
  ]]
  _fortifyRimShader = love.graphics.newShader(code)
  return _fortifyRimShader
end

-- Subtle rainbow mask shader: colors move across the sprite, masked by alpha
local _rainbowMaskShader
local function getRainbowMaskShader()
  if _rainbowMaskShader then return _rainbowMaskShader end
  local code = [[
    extern number u_time;   // seconds
    extern number u_alpha;  // overlay opacity
    extern number u_speed;  // cycles per second
    extern number u_scale;  // spatial scale of stripes
    extern vec2 u_dir;      // normalized direction of motion/gradient
    vec3 rainbow(float x){
      // Smooth rainbow via phase-shifted cosines
      return 0.5 + 0.5 * vec3(cos(6.28318*(x + 0.00)), cos(6.28318*(x + 0.33)), cos(6.28318*(x + 0.66)));
    }
    vec4 effect(vec4 color, Image tex, vec2 tc, vec2 sc){
      vec4 base = Texel(tex, tc);
      float a = base.a * color.a * clamp(u_alpha, 0.0, 1.0);
      if (a <= 0.0) return vec4(0.0);
      float phase = u_time * u_speed + dot(tc, u_dir) * u_scale;
      vec3 col = rainbow(phase);
      return vec4(col, a);
    }
  ]]
  _rainbowMaskShader = love.graphics.newShader(code)
  return _rainbowMaskShader
end

-- Prismatic foil (iridescent) shader: subtle metallic/prism tint with thin-film feel
-- Shader code moved to render2.lua to reduce file size
local _prismFoilShader
local function getPrismFoilShader()
  if _prismFoilShader then return _prismFoilShader end
  -- Use shader from render2.lua
  if _G.Render2 and _G.Render2.getPrismFoilShader then
    _prismFoilShader = _G.Render2.getPrismFoilShader()
    return _prismFoilShader
  end
  return nil
end

-- Thin outline shader around opaque parts of a sprite, with thickness in SCREEN pixels
local _imgOutlineShader
function getImageOutlineShader()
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

-- Dedicated shader for Random Option icons (Imprint style: No diagonals, Sub-pixel cut)
local _roOutlineShader
local function getRandomOptionOutlineShader()
  if _roOutlineShader then return _roOutlineShader end
  local code = [[
    extern vec2 texelStep;      // texture coord offset equal to 1 screen pixel
    extern vec4 outlineColor;   // RGBA
    extern float threshold;     // alpha threshold
    extern float radiusPx;      // outline radius in px (1.0 to 2.0 for sub-pixel logic)
    vec4 effect(vec4 color, Image tex, vec2 tc, vec2 sc){
      float a0 = Texel(tex, tc).a;
      if (a0 <= threshold){
        vec2 s = texelStep;

        // Layer 1: Immediate cardinal neighbors (1px) -> Always Solid
        float aL = Texel(tex, tc + vec2(-s.x, 0.0)).a;
        float aR = Texel(tex, tc + vec2( s.x, 0.0)).a;
        float aU = Texel(tex, tc + vec2(0.0, -s.y)).a;
        float aD = Texel(tex, tc + vec2(0.0,  s.y)).a;

        if (max(max(aL, aR), max(aU, aD)) > threshold) {
            return outlineColor;
        }

        // Layer 2: Sub-pixel extension (Hard Cut)
        // If radius is 1.15, we draw 15% of the 2nd pixel layer solid, then cut off.
        if (radiusPx > 1.0) {
            float extra = radiusPx - 1.0;
            vec2 pos = tc / texelStep;
            vec2 f = fract(pos); // 0..1 within current texel

            // Left-Left Source (Expanding Right)
            float aLL = Texel(tex, tc + vec2(-s.x * 2.0, 0.0)).a;
            if (aLL > threshold && f.x < extra) return outlineColor;

            // Right-Right Source (Expanding Left)
            float aRR = Texel(tex, tc + vec2( s.x * 2.0, 0.0)).a;
            if (aRR > threshold && f.x > (1.0 - extra)) return outlineColor;

            // Up-Up Source (Expanding Down)
            float aUU = Texel(tex, tc + vec2(0.0, -s.y * 2.0)).a;
            if (aUU > threshold && f.y < extra) return outlineColor;

            // Down-Down Source (Expanding Up)
            float aDD = Texel(tex, tc + vec2(0.0,  s.y * 2.0)).a;
            if (aDD > threshold && f.y > (1.0 - extra)) return outlineColor;
        }
      }
      return vec4(0.0);
    }
  ]]
  _roOutlineShader = love.graphics.newShader(code)
  return _roOutlineShader
end

local _roGlowShader
local function getRoGlowShader()
  if _roGlowShader then return _roGlowShader end
  local code = [[
    extern vec4 glowColor;
    vec4 effect(vec4 color, Image texture, vec2 texture_coords, vec2 screen_coords) {
        vec2 uv = (texture_coords - 0.5) * 2.0; // range [-1.0, 1.0]
        float dist = length(uv);
        // Map [0, 1] to [1, 0] with a soft natural curve
        float alpha = clamp(1.0 - dist, 0.0, 1.0);
        // User requested bright center and natural fade
        alpha = pow(alpha, 1.4);
        return glowColor * alpha;
    }
  ]]
  _roGlowShader = love.graphics.newShader(code)
  return _roGlowShader
end

local function getWhitePixel()
  if _gradeWhitePixel then return _gradeWhitePixel end
  local imgData = love.image.newImageData(1, 1)
  imgData:setPixel(0, 0, 1, 1, 1, 1)
  _gradeWhitePixel = love.graphics.newImage(imgData)
  return _gradeWhitePixel
end

-- Unit grade-based color swapping (e.g. MiniSwordMan clothes/shadow)
-- Shader code moved to render2.lua to reduce file size
local _unitColorSwapShader
local function getUnitColorSwapShader()
  if _unitColorSwapShader then return _unitColorSwapShader end
  -- Use shader from render2.lua
  if _G.Render2 and _G.Render2.getUnitColorSwapShader then
    _unitColorSwapShader = _G.Render2.getUnitColorSwapShader()
    return _unitColorSwapShader
  end
  return nil
end

local _gazerGazePaletteShader
local function getGazerGazePaletteShader()
  if _gazerGazePaletteShader then return _gazerGazePaletteShader end
  local code = [[
    vec3 replaceNear(vec3 rgb, vec3 src, vec3 dst, float tolerance) {
      float d = distance(rgb, src);
      float m = 1.0 - smoothstep(tolerance * 0.45, tolerance, d);
      return mix(rgb, dst, m);
    }

    vec3 replaceGazerLaserRed(vec3 rgb) {
      float redDominance = rgb.r - max(rgb.g, rgb.b);
      float hotRed = smoothstep(0.22, 0.42, redDominance) * smoothstep(0.30, 0.78, rgb.r);
      float lowBlue = 1.0 - smoothstep(0.08, 0.22, rgb.b);
      float laserMask = hotRed * lowBlue * (1.0 - smoothstep(0.55, 0.82, rgb.g));
      float v = max(rgb.r, max(rgb.g, rgb.b));
      vec3 yellowDark = vec3(0.72, 0.45, 0.00);
      vec3 yellowMid = vec3(1.00, 0.74, 0.02);
      vec3 yellowHot = vec3(1.00, 0.92, 0.28);
      vec3 yellow = mix(yellowDark, yellowMid, smoothstep(0.35, 0.70, v));
      yellow = mix(yellow, yellowHot, smoothstep(0.70, 0.95, v));
      return mix(rgb, yellow, laserMask);
    }

    vec4 effect(vec4 color, Image tex, vec2 tc, vec2 sc) {
      vec4 px = Texel(tex, tc);
      if (px.a < 0.01) return vec4(0.0);
      vec3 rgb = px.rgb;
      float tol = 2.5 / 255.0;

      // Gazer attack laser reds -> persistent gaze yellows.
      rgb = replaceNear(rgb, vec3(0.564706, 0.062745, 0.000000), vec3(0.721569, 0.454902, 0.000000), tol);
      rgb = replaceNear(rgb, vec3(0.874510, 0.372549, 0.341176), vec3(1.000000, 0.878431, 0.341176), tol);
      rgb = replaceNear(rgb, vec3(0.654902, 0.278431, 0.247059), vec3(0.909804, 0.705882, 0.145098), tol);
      rgb = replaceNear(rgb, vec3(0.815686, 0.062745, 0.000000), vec3(1.000000, 0.784314, 0.000000), tol);
      rgb = replaceGazerLaserRed(rgb);

      return vec4(rgb, px.a) * color;
    }
  ]]
  _gazerGazePaletteShader = love.graphics.newShader(code)
  return _gazerGazePaletteShader
end

local GRADE_UNIT_COLORS = {
  normal = {
    clothesH = { 0.718, 0.604, 0.510 }, -- #B79A82
    clothes = { 0.545, 0.416, 0.310 },  -- #8B6A4F
    shadow = { 0.373, 0.275, 0.200 }    -- #5F4633
  },
  advanced = {
    clothesH = { 0.588, 0.890, 0.639 }, -- #96E3A3
    clothes = { 0.373, 0.682, 0.424 },  -- #5FAE6C
    shadow = { 0.247, 0.490, 0.298 }    -- #3F7D4C
  },
  rare = {
    clothesH = { 0.596, 0.847, 0.973 }, -- #98D8F8
    clothes = { 0.376, 0.596, 0.910 },  -- #6098E8
    shadow = { 0.251, 0.345, 0.753 }    -- #4058C0
  },
  legendary = {
    clothesH = { 0.490, 0.459, 0.427 },    -- #7D756D
    clothes = { 0.227, 0.227, 0.251 },     -- #3A3A40
    shadow = { 0.137, 0.137, 0.165 },      -- #23232A
    cloakH = { 0.416, 0.310, 0.451 },      -- #6A4F73
    cloak = { 0.275, 0.192, 0.302 },       -- #46314D
    ironHighlight = { 1.0, 0.945, 0.702 }, -- #FFF1B3
    ironColor = { 0.886, 0.784, 0.435 },   -- #E2C86F
    ironShadow = { 0.624, 0.494, 0.184 }   -- #9F7E2F
  },
  prism = {
    clothesH = { 1.000, 1.000, 1.000 },    -- #FFFFFF
    clothes = { 0.918, 0.902, 0.855 },     -- #EAE6DA
    shadow = { 0.812, 0.784, 0.722 },      -- #CFC8B8
    cloakH = { 0.902, 0.878, 0.949 },      -- #E6E0F2
    cloak = { 0.722, 0.690, 0.839 },       -- #B8B0D6
    ironHighlight = { 1.0, 0.945, 0.702 }, -- #FFF1B3
    ironColor = { 0.886, 0.784, 0.435 },   -- #E2C86F
    ironShadow = { 0.624, 0.494, 0.184 }   -- #9F7E2F
  }
}

-- Prismatic silhouette glow for prism units (outside the sprite alpha).
-- (Shader code moved to render2.lua to reduce file size)
local function getPrismGlowShader()
  return _G.Render2.getPrismGlowShader()
end

-- True outer-glow around the exact sprite silhouette.
-- Wrap time to prevent GPU float32 precision loss over long sessions.
-- 10000 s ≈ 2.7 h keeps all sin/fract shader math accurate.
local SHADER_TIME_WRAP = 10000
local function getShaderTime()
  return love.timer.getTime() % SHADER_TIME_WRAP
end

-- Important: clamp neighbor sampling to the quad UV rect to avoid sampling adjacent frames.
-- (Shader code moved to render2.lua to reduce file size)
local function getGradeGlowShader()
  return _G.Render2.getGradeGlowShader()
end

local function drawGradeSilhouetteGlow(ui, ru, image, quad, x, y, sx, sy)
  if not (ru and ru.grade) or ru.dying then return end

  -- Support shadow variant images for silhouette
  if ru and ru.customImage then image = ru.customImage end
  if not (image and quad) then return end

  local battlefield = ui and ui.battlefield
  local timeStopActive = battlefield and (battlefield.timeStopT or 0) > 0
  local isTimelessUnit = ru and hasImprintId(ru, "timeless")
  local forceGray = timeStopActive and not isTimelessUnit

  local ox, oy
  x, y, sx, sy, ox, oy = applyFacing(ru, quad, x, y, sx, sy)

  local grade = ru.grade
  local col
  local alpha
  -- Keep silhouette glow thickness identical across grades (screen px)
  local radius = 3.0

  -- Prism units: prismatic silhouette glow (rainbow/foil-like) instead of single-tone.
  local isPrism = (ru.jackpot5th == true) or (grade == 'prism')
  if isPrism then
    local sh = getPrismGlowShader()
    if not sh then return end

    local cfg = (ui and ui.battle and (ui.battle.jackpotFoil or ui.battle.jackpotRainbow)) or {}
    local ang = ((cfg.angleDeg or 20) * math.pi / 180)
    local dirx, diry = math.cos(ang), math.sin(ang)
    local cycleSec = (cfg.cycleSec or 4.0)

    local iw, ih = image:getWidth(), image:getHeight()
    local texelStepX = 1.0 / (math.max(1, iw) * math.max(0.001, math.abs(sx)))
    local texelStepY = 1.0 / (math.max(1, ih) * math.max(0.001, math.abs(sy)))

    do
      local qx, qy, qw, qh = quad:getViewport()
      local minU = (iw > 0) and (qx / iw) or 0
      local minV = (ih > 0) and (qy / ih) or 0
      local sizeU = (iw > 0) and (qw / iw) or 0
      local sizeV = (ih > 0) and (qh / ih) or 0
      sh:send('u_frameUV', { minU, minV, sizeU, sizeV })
    end

    local oldBlend = love.graphics.getBlendMode()
    love.graphics.setBlendMode('alpha')
    love.graphics.setShader(sh)
    sh:send('texelStep', { texelStepX, texelStepY })
    sh:send('threshold', 0.01)
    sh:send('radiusPx', radius)
    sh:send('u_time', getShaderTime())
    -- Slightly softer prism silhouette: reduce harsh saturation/brightness.
    sh:send('u_alpha', 0.92)
    sh:send('u_dir', { dirx, diry })
    sh:send('u_cycle', cycleSec)
    sh:send('u_scale', (cfg.scale or 2.5))
    -- Silhouette brightness/saturation is now independent of the foil filter config.
    sh:send('u_colorGain', 1.25)
    sh:send('u_saturation', forceGray and 0.0 or 1.60)
    sh:send('u_mixBP', (cfg.mixBP or 0.55) * 0.30)

    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.draw(image, quad, x, y, 0, sx, sy, ox, oy)
    love.graphics.setShader()
    love.graphics.setBlendMode(oldBlend)
    return
  end

  -- Configurable glow styles per grade
  if grade == 'advanced' then
    col = { 0.32, 0.68, 0.42 } -- Darker jade/mint
    alpha = 0.85
  elseif grade == 'rare' then
    col = { 0.24, 0.48, 0.76 } -- Darker azure
    alpha = 0.85
  elseif grade == 'legendary' then
    col = { 0.79, 0.60, 0.12 } -- Darker gold
    alpha = 0.85
  else
    return
  end

  -- Judgement wave: apply a red filter to the silhouette glow.
  do
    local battlefield = ui and ui.battlefield
    local jd = battlefield and battlefield.judgement
    local tr = battlefield and battlefield.judgeTransition
    local trActive = tr and tr.active and (tr.progress or 0) > 0.3
    local strength = jd and jd.strength or 0
    local isJudgement = (jd and (jd.active or (strength > 0))) or trActive
    if battlefield and battlefield.gameOver then isJudgement = false end

    if isJudgement then
      if strength <= 0 and trActive then
        local p = tr.progress or 0
        strength = (p - 0.3) / 0.7
      end
      if strength == nil or strength <= 0 then
        if jd then
          local u = math.max(0, math.min(1, (jd.t or 0) / math.max(0.0001, (jd.durIn or jd.durOut or 1))))
          strength = u * u * (3 - 2 * u)
        else
          strength = 0
        end
      end
    else
      strength = 0
    end

    if strength and strength > 0.001 then
      local t = math.max(0, math.min(1, strength))
      -- Very subtle red glaze: keep grade identity, just nudge toward warm.
      local targetR, targetG, targetB = 0.75, 0.30, 0.30
      local mixAmt = 0.18 * t
      col = {
        col[1] * (1 - mixAmt) + targetR * mixAmt,
        col[2] * (1 - mixAmt) + targetG * mixAmt,
        col[3] * (1 - mixAmt) + targetB * mixAmt,
      }
    end
  end

  if forceGray and col then
    local gray = (col[1] * 0.299 + col[2] * 0.587 + col[3] * 0.114)
    col = { gray, gray, gray }
  end

  local sh = getGradeGlowShader()
  if not sh then return end

  local iw, ih = image:getWidth(), image:getHeight()
  local texelStepX = 1.0 / (math.max(1, iw) * math.max(0.001, math.abs(sx)))
  local texelStepY = 1.0 / (math.max(1, ih) * math.max(0.001, math.abs(sy)))

  local qx, qy, qw, qh = quad:getViewport()
  do
    local minU = (iw > 0) and (qx / iw) or 0
    local minV = (ih > 0) and (qy / ih) or 0
    local sizeU = (iw > 0) and (qw / iw) or 0
    local sizeV = (ih > 0) and (qh / ih) or 0
    sh:send('u_frameUV', { minU, minV, sizeU, sizeV })
  end

  local oldBlend = love.graphics.getBlendMode()
  love.graphics.setBlendMode('alpha')
  love.graphics.setShader(sh)
  sh:send('texelStep', { texelStepX, texelStepY })
  sh:send('glowColor', { col[1], col[2], col[3], alpha })
  sh:send('threshold', 0.01)
  sh:send('radiusPx', radius)
  sh:send('u_time', getShaderTime())

  love.graphics.setColor(1, 1, 1, 1)
  love.graphics.draw(image, quad, x, y, 0, sx, sy, ox, oy)
  love.graphics.setShader()
  love.graphics.setBlendMode(oldBlend)
end

local _legendaryShader

-- Per-unit sweep desync: avoid all units sweeping in perfect sync.
-- We compute a stable 0..1 phase value per unit table and reuse it.
local function getUnitSweepPhase01(ru)
  if not ru then return 0 end
  if ru._sweepPhase01 ~= nil then return ru._sweepPhase01 end

  local seed = 0
  do
    local addr = tostring(ru):match('0x%x+')
    if addr then seed = tonumber(addr) or 0 end
  end
  if seed == 0 then
    seed = (ru.x or 0) * 131 + (ru.y or 0) * 313 + (ru.rank or 0) * 17
    if ru.sym then
      seed = seed + (string.byte(ru.sym, 1) or 0) * 101
    end
    if ru.subclass and type(ru.subclass) == 'string' then
      for i = 1, #ru.subclass do
        seed = seed + (string.byte(ru.subclass, i) or 0) * i
      end
    end
  end

  local phase = math.sin(seed * 12.9898) * 43758.5453
  phase = phase - math.floor(phase)
  ru._sweepPhase01 = phase
  return phase
end

local function getPhasedSweepTime(now, ru, cycleSec)
  local c = (cycleSec ~= nil) and cycleSec or 4.0
  local wrapped = now % SHADER_TIME_WRAP
  if c <= 0 then return wrapped end
  return wrapped + getUnitSweepPhase01(ru) * c
end

-- Legendary diagonal highlight sweep ONLY (no rainbow foil base).
-- Uses the same sweep math as the prism foil shader's diagonal gloss band,
-- but outputs only the highlight with a legendary-tinted color.
-- (Shader code moved to render2.lua to reduce file size)
local function getLegendarySweepShader()
  return _G.Render2.getLegendarySweepShader()
end

-- Legendary warm foil overlay (orange/yellow) on top of the sprite.
-- Intentionally mirrors prism foil brightness controls and motion timing,
-- but keeps the colorway in a warm metallic range.
-- (Shader code moved to render2.lua to reduce file size)
local function getLegendaryFoilShader()
  return _G.Render2.getLegendaryFoilShader()
end

-- Grade-tinted foil overlay (advanced/rare): same motion/pulse feel as legendary,
-- but with a per-grade colorway.
-- (Shader code moved to render2.lua to reduce file size)
local function getTintedFoilShader()
  return _G.Render2.getTintedFoilShader()
end

local function getLegendaryShader()
  if _legendaryShader then return _legendaryShader end
  local code = [[
    extern vec4 u_frameUV;   // minU, minV, sizeU, sizeV
    extern vec4 u_color;     // rgb + base alpha
    extern float u_time;
    extern float u_alphaThr;
    extern vec2 u_grid;
    extern float u_starSize;

    float sampleA(Image tex, vec2 tc) {
      vec2 uvMin = u_frameUV.xy;
      vec2 uvMax = u_frameUV.xy + u_frameUV.zw;
      vec2 pad = vec2(0.00001);
      vec2 c = clamp(tc, uvMin + pad, uvMax - pad);
      return Texel(tex, c).a;
    }

    float hash21(vec2 p) {
      return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
    }

    float starMask(vec2 p, float size) {
      vec2 q = abs(p / max(0.0001, size));
      float r = length(q);
      float core = exp(-r * 12.0);
      float thick = 0.025;
      float decay = 8.0;
      float armH = smoothstep(thick, 0.0, q.y) * exp(-q.x * decay);
      float armV = smoothstep(thick, 0.0, q.x) * exp(-q.y * decay);
      return clamp(core + (armH + armV) * 2.0, 0.0, 1.0);
    }

    vec4 effect(vec4 color, Image tex, vec2 tc, vec2 sc) {
      float spriteAlpha = sampleA(tex, tc);

      vec2 uvMin = u_frameUV.xy;
      vec2 uvSize = max(u_frameUV.zw, vec2(0.00001));
      vec2 uv = (tc - uvMin) / uvSize; // 0..1

      // 1. Golden Sweep (Sheen)
      float sweepSpeed = 0.8;
      float sweepT = fract(u_time * sweepSpeed);
      float sweepPos = -0.5 + sweepT * 2.0; // -0.5 to 1.5
      float sweepDist = abs((uv.x + uv.y) * 0.5 - sweepPos);
      float sweep = smoothstep(0.15, 0.0, sweepDist) * 0.6;
      sweep *= spriteAlpha; // Mask sweep to sprite shape

      // 2. Sparkles
      vec2 cell = uv * u_grid;
      vec2 g = floor(cell);
      float totalSparkle = 0.0;

      for (int y = -1; y <= 1; y++) {
        for (int x = -1; x <= 1; x++) {
          vec2 neighbor = vec2(float(x), float(y));
          vec2 currentG = g + neighbor;

          float jx = hash21(currentG + vec2(3.1, 7.7)) - 0.5;
          float jy = hash21(currentG + vec2(9.2, 2.4)) - 0.5;
          vec2 offset = vec2(jx, jy) * 0.4;

          vec2 cellCenterUV = uvMin + ( (currentG + 0.5 + offset) / u_grid ) * uvSize;
          float anchor = sampleA(tex, cellCenterUV);

          if (anchor > u_alphaThr) {
            float r = hash21(currentG);
            float pick = smoothstep(0.75, 0.98, r); // Fewer, but brighter stars

            if (pick > 0.0) {
               float phase = u_time * (2.0 + 1.5 * r) + r * 24.0;
               float s = sin(phase) * 0.5 + 0.5;
               float blink = smoothstep(0.5, 0.98, s);
               blink = blink * blink;

               vec2 f = fract(cell) - neighbor - 0.5 - offset;
               float size = u_starSize * (0.8 + 0.6 * r);
               float flare = starMask(f, size);

               totalSparkle += pick * blink * flare;
            }
          }
        }
      }

      // Combine
      float intensity = sweep + totalSparkle * 3.0;

      // Apply color
      return vec4(u_color.rgb, u_color.a * intensity);
    }
  ]]
  _legendaryShader = love.graphics.newShader(code)
  return _legendaryShader
end

local function drawLegendarySpriteEffects(ui, ru, image, quad, x, y, sx, sy, rot, ox, oy)
  local grade = ru and (ru.grade or ru.rarity)
  if not grade then return end
  grade = tostring(grade):lower()

  -- Normalize grade (legend -> legendary)
  if grade == 'legend' or grade == 'l' then grade = 'legendary' end
  if grade == 'r' then grade = 'rare' end

  if (ru.jackpot5th == true) or (grade == 'prism') then return end
  if not image then return end

  local battlefield = ui and ui.battlefield
  local timeStopActive = battlefield and (battlefield.timeStopT or 0) > 0
  local isTimelessUnit = ru and hasImprintId(ru, "timeless")
  local forceGray = timeStopActive and not isTimelessUnit

  if (grade ~= 'legendary') and (grade ~= 'advanced') and (grade ~= 'rare') then return end

  x, y, sx, sy, ox, oy = applyFacing(ru, quad, x, y, sx, sy, ox, oy)

  -- Use warm foil overlay on top of the sprite (similar to prism, but orange/yellow).
  local cfg = (ui and ui.battle and (ui.battle.legendaryFoil or ui.battle.jackpotFoil or ui.battle.jackpotRainbow)) or {}
  local alpha = (cfg.alpha ~= nil) and cfg.alpha or 0.20

  if alpha <= 0 then return end

  local sh
  if grade == 'legendary' then
    sh = getLegendaryFoilShader()
  else
    sh = getTintedFoilShader()
  end
  if not sh then return end

  rot = rot or 0
  ox = ox or 0
  oy = oy or 0

  local oldShader = love.graphics.getShader()
  local oldBlend, oldAlphaMode = love.graphics.getBlendMode()
  local cr, cg, cb, ca = love.graphics.getColor()

  love.graphics.setShader(sh)
  local ang = ((cfg.angleDeg or 20) * math.pi / 180)
  local dirx, diry = math.cos(ang), math.sin(ang)
  local cycleSec = (cfg.cycleSec or 4.0)
  sh:send('u_time', getPhasedSweepTime(love.timer.getTime(), ru, cycleSec))
  -- Factor in the context alpha (e.g. icon fade-in) into the shader's overlay alpha
  sh:send('u_alpha', alpha * ca)
  sh:send('u_dir', { dirx, diry })
  sh:send('u_cycle', cycleSec)
  sh:send('u_scale', (cfg.scale or 2.5))
  local grain = cfg.grain or {}
  local film = cfg.film or {}
  sh:send('u_grainScale', (grain.scale or 3.0))
  sh:send('u_grainAmp', (grain.amp or 0.20))
  sh:send('u_filmFreq', (film.freq or 2.0))
  sh:send('u_filmAmp', (film.amp or 0.25))
  sh:send('u_specular', (cfg.specular or 0.35))
  sh:send('u_fresnelPow', (cfg.fresnelPow or 2.5))
  -- Reuse prism brightness controls so it matches prism perceived intensity.
  sh:send('u_colorGain', (cfg.colorGain or 1.0))
  sh:send('u_saturation', forceGray and 0.0 or (cfg.saturation or 1.0))
  -- Reuse mixBP as a warmth bias (amber <-> gold).
  do
    local v = (cfg.mixBP or 0.55)
    if sh.hasUniform and sh:hasUniform('u_mixBP') then
      sh:send('u_mixBP', v)
    else
      -- Some shaders may not declare/use u_mixBP (uniform optimized out).
      -- Avoid hard-crashing on send.
      pcall(function() sh:send('u_mixBP', v) end)
    end
  end
  -- Whole-filter blink (legendary only)
  local pulse = cfg.pulse or {}
  sh:send('u_pulseAmp', (pulse.amp or 0.0))
  sh:send('u_pulseHz', (pulse.hz or 0.0))
  sh:send('u_pulseSharpness', (pulse.sharpness or 2.0))
  sh:send('u_pulseMin', (pulse.minMul or 0.65))

  -- Per-grade tint for advanced/rare using the same palette used by silhouette glow.
  if grade ~= 'legendary' then
    -- Rare: Enable diagonal sweep, matching legendary/prism units request.
    -- Advanced: Still NO diagonal sweep (keeps it cleaner).
    local enableSweep = (grade == 'rare') and 1.0 or 0.0
    do
      if sh.hasUniform and sh:hasUniform('u_sweepEnable') then
        sh:send('u_sweepEnable', enableSweep)
      else
        pcall(function() sh:send('u_sweepEnable', enableSweep) end)
      end
    end
    local r, g, b
    if grade == 'advanced' then
      r, g, b = 0.52, 0.88, 0.62
    else
      r, g, b = 0.44, 0.68, 0.96
    end

    if forceGray then
      local gray = (r * 0.299 + g * 0.587 + b * 0.114)
      r, g, b = gray, gray, gray
    end

    local tintLo, tintHi
    if grade == 'rare' then
      -- Rare specifically requests sweep ONLY, no foil filter.
      tintLo = { 0, 0, 0 }
      tintHi = { 0, 0, 0 }
    else
      tintLo = { r * 0.55, g * 0.55, b * 0.55 }
      tintHi = { r * 0.95 + 0.05, g * 0.95 + 0.05, b * 0.95 + 0.05 }
    end

    local sweepLo = { r * 0.55 + 0.45, g * 0.55 + 0.45, b * 0.55 + 0.45 }
    local sweepHi = { 1.0, 1.0, 1.0 }
    sh:send('u_tintLo', tintLo)
    sh:send('u_tintHi', tintHi)
    sh:send('u_sweepLo', sweepLo)
    sh:send('u_sweepHi', sweepHi)
  end

  local iw, ih = image:getWidth(), image:getHeight()
  local qx, qy, qw, qh = 0, 0, iw, ih
  if quad then
    qx, qy, qw, qh = quad:getViewport()
  end

  do
    local minU = (iw > 0) and (qx / iw) or 0
    local minV = (ih > 0) and (qy / ih) or 0
    local sizeU = (iw > 0) and (qw / iw) or 0
    local sizeV = (ih > 0) and (qh / ih) or 0
    sh:send('u_frameUV', { minU, minV, sizeU, sizeV })
  end

  love.graphics.setColor(1, 1, 1, 1)
  if oldAlphaMode ~= nil then
    love.graphics.setBlendMode('add', 'alphamultiply')
  else
    love.graphics.setBlendMode('add')
  end

  if quad then
    love.graphics.draw(image, quad, x, y, rot, sx, sy, ox, oy)
  else
    love.graphics.draw(image, x, y, rot, sx, sy, ox, oy)
  end

  love.graphics.setColor(cr, cg, cb, ca)
  love.graphics.setShader(oldShader)
  if oldAlphaMode ~= nil then
    love.graphics.setBlendMode(oldBlend, oldAlphaMode)
  else
    love.graphics.setBlendMode(oldBlend)
  end
end

-- Subtle grade-colored glaze overlay masked by sprite alpha.
-- Intended to feel like a premium finish (similar to prism, but single-tone per grade).
local function drawGradeSpriteGlaze(ui, ru, image, quad, x, y, sx, sy, rot, ox, oy)
  if not (ru and ru.grade) then return end
  if (ru.jackpot5th == true) or (ru.grade == 'prism') then return end
  if not (image and quad) then return end

  local battlefield = ui and ui.battlefield
  local timeStopActive = battlefield and (battlefield.timeStopT or 0) > 0
  local isTimelessUnit = ru and hasImprintId(ru, "timeless")
  local forceGray = timeStopActive and not isTimelessUnit

  x, y, sx, sy, ox, oy = applyFacing(ru, quad, x, y, sx, sy, ox, oy)

  local grade = ru.grade
  local tint
  if grade == 'advanced' then
    tint = { 0.60, 1.00, 0.60 }
  elseif grade == 'rare' then
    tint = { 0.60, 0.75, 1.00 }
  elseif grade == 'legendary' then
    tint = { 1.00, 0.72, 0.30 }
  else
    return
  end

  if forceGray then
    local gray = (tint[1] * 0.299 + tint[2] * 0.587 + tint[3] * 0.114)
    tint = { gray, gray, gray }
  end

  local sh = getAlphaMaskTintShader(); if not sh then return end

  rot = rot or 0
  ox = ox or 0
  oy = oy or 0

  local oldShader = love.graphics.getShader()
  local oldBlend, oldAlphaMode = love.graphics.getBlendMode()
  local cr, cg, cb, ca = love.graphics.getColor()

  -- Optional grade glaze overlay. (Default: OFF)
  local baseAlpha = (ui and ui.battle and ui.battle.gradeGlazeAlpha)
  if baseAlpha == nil then baseAlpha = 0.0 end
  if baseAlpha <= 0 then return end
  local alphaMul = 1.0
  if grade == 'advanced' then
    alphaMul = 0.90
  elseif grade == 'rare' then
    alphaMul = 1.00
  elseif grade == 'legendary' then
    alphaMul = 1.10
  end

  local finalAlpha = baseAlpha * alphaMul
  if finalAlpha <= 0 then return end

  if oldAlphaMode ~= nil then
    love.graphics.setBlendMode('alpha', oldAlphaMode)
  else
    love.graphics.setBlendMode('alpha')
  end
  love.graphics.setShader(sh)
  sh:send('u_tint', { tint[1], tint[2], tint[3] })
  sh:send('u_alpha', finalAlpha)
  -- Preserve current draw alpha (e.g., spawn fade) but avoid accidental RGB tinting from caller.
  love.graphics.setColor(1, 1, 1, ca)
  love.graphics.draw(image, quad, x, y, rot, sx, sy, ox, oy)

  love.graphics.setColor(cr, cg, cb, ca)
  love.graphics.setShader(oldShader)
  if oldAlphaMode ~= nil then
    love.graphics.setBlendMode(oldBlend, oldAlphaMode)
  else
    love.graphics.setBlendMode(oldBlend)
  end
end

-- Forward declare sweep shader accessor so earlier helpers can capture it as a local upvalue
local getSweepShader

-- Spawn VFX helpers ----------------------------------------------------------
local function getSpawnVFXInfo(entity)
  if not (entity and entity.spawnVFX) then
    return 1.0, 0, 0, nil
  end
  local v = entity.spawnVFX
  local ph = v.phase or 1
  local t = v.t or 0
  local d1 = (v.dur and v.dur[1]) or 0.20
  local d2 = (v.dur and v.dur[2]) or 0.35
  local d3 = (v.dur and v.dur[3]) or 0.25
  local spAlpha, spPhase, spU
  if ph == 1 then
    local dur = math.max(0.001, d1)
    spU = math.max(0, math.min(1, t / dur))
    spAlpha = 0.40 * spU
    spPhase = 1
  elseif ph == 2 then
    local dur = math.max(0.001, d2)
    spU = math.max(0, math.min(1, t / dur))
    spAlpha = 0.40 + (1.0 - 0.40) * spU
    spPhase = 2
  else
    local dur = math.max(0.001, d3)
    spU = math.max(0, math.min(1, t / dur))
    spAlpha = 1.0
    spPhase = 3
  end
  return spAlpha, spPhase, spU, v
end

local function drawSpawnVFXUnder(entity, sizePx, spPhase, spU, data, cxOverride, cyOverride)
  -- Requested: remove the initial circular underlay on spawn. No-op.
  return
end

local function drawSpawnVFXOver(entity, unit, quad, dx, dy, sizePx, sx, sy, spPhase, spU, data, cxOverride, cyOverride)
  if not data then return end

  local ox, oy
  dx, dy, sx, sy, ox, oy = applyFacing(entity, quad, dx, dy, sx, sy)

  local image = (entity and entity.customImage) or (unit and unit.image)
  if not image or not quad then return end

  local pix = math.max(1, math.floor(sizePx / 32 + 0.5))

  local function getOpaqueCenter(u, q, ent)
    -- 1. Try pre-calculated bounds from assets.lua (most accurate)
    if u and u.bounds then
      local animName = (ent and ent.anim and ent.anim.name) or (ent and ent.animName) or 'idle'
      local frame = (ent and ent.anim and ent.anim.frame) or 1
      local b = u.bounds[animName] and u.bounds[animName][frame]

      -- Fallback to first frame of idle if specific frame not found
      if not b then
        b = u.bounds['idle'] and u.bounds['idle'][1]
      end

      if b then
        return b.x + b.w * 0.5, b.y + b.h * 0.5
      end
    end

    -- 2. Fallback: search quads by viewport if anim info is missing
    if u and u.bounds and u.quads and q then
      local qx, qy, qw, qh = q:getViewport()
      for animName, quads in pairs(u.quads) do
        for i, quadRef in ipairs(quads) do
          local rx, ry, rw, rh = quadRef:getViewport()
          if math.abs(qx - rx) < 0.1 and math.abs(qy - ry) < 0.1 then
            local b = u.bounds[animName] and u.bounds[animName][i]
            if b then return b.x + b.w * 0.5, b.y + b.h * 0.5 end
          end
        end
      end
    end

    -- 3. Fallback: geometric center of frame
    if u and u.frameW and u.frameH then
      return u.frameW * 0.5, u.frameH * 0.5
    end
    if q then
      local _, _, qw, qh = q:getViewport()
      return (qw or 0) * 0.5, (qh or 0) * 0.5
    end
    return 16, 16
  end

  local cx
  if cxOverride ~= nil then
    cx = math.floor(cxOverride + 0.5)
  elseif unit and unit.frameW and sx then
    cx = math.floor(dx + (unit.frameW * sx) * 0.5 + 0.5)
  else
    cx = math.floor((entity.x or 0) + 0.5)
  end
  local cy
  if cyOverride ~= nil then
    cy = math.floor(cyOverride + 0.5)
  elseif unit and unit.frameH and sy then
    cy = math.floor(dy + (unit.frameH * sy) * 0.5 + 0.5)
  else
    cy = math.floor((entity.y or 0) + 0.5)
  end

  local grade = entity.grade or 'normal'
  local isHighTier = (grade == 'legendary' or grade == 'prism')

  -- Phase 1: initial full-white silhouette flash (sprite-masked), then fade out
  if spPhase == 1 and unit and quad then
    local intensity = math.max(0, 1 - spU) -- 1.0 at start -> 0.0 at end of phase 1

    -- High tier units flash brighter/longer
    if isHighTier then
      intensity = math.max(0, 1 - spU * 0.7)
    end

    if intensity > 0.001 then
      local sh = getWhiteFlashShader()
      love.graphics.setShader(sh)
      sh:send('u_intensity', intensity)
      love.graphics.setColor(1, 1, 1, 1)
      love.graphics.draw(image, quad, dx, dy, 0, sx, sy, ox, oy)
      love.graphics.setShader()
      love.graphics.setColor(1, 1, 1, 1)

      -- Extra bloom/glow for high tier
      if isHighTier then
        love.graphics.setBlendMode('add')
        love.graphics.setColor(1, 1, 1, intensity * 0.6)
        love.graphics.draw(image, quad, dx, dy, 0, sx, sy, ox, oy)
        love.graphics.setBlendMode('alpha')
      end
    end
  end

  if spPhase == 2 then
    local tint = data.tint or { 1, 1, 1 }
    local r, g, b = tint[1] or 1, tint[2] or 1, tint[3] or 1

    -- Prism rainbow tint override for spawn effect
    if grade == 'prism' then
      local t = love.timer.getTime() * 2.0
      r = 0.5 + 0.5 * math.cos(t)
      g = 0.5 + 0.5 * math.cos(t + 2.09)
      b = 0.5 + 0.5 * math.cos(t + 4.18)
    end

    if unit and quad then
      local spriteH = (unit.frameH or sizePx) * sy
      -- Calculate yTop based on final dy (which might be centered by applyFacing)
      local yTop = (oy and oy > 0) and (dy - oy * sy) or dy
      local yBot = yTop + spriteH
      local sweepAlpha = 0.60 + 0.35 * (1 - math.abs(0.5 - spU) * 2)
      if isHighTier then sweepAlpha = math.min(1.0, sweepAlpha * 1.3) end

      love.graphics.setBlendMode('add')
      do
        local sh = getSweepShader()
        love.graphics.setShader(sh)
        sh:send('u_yTop', yTop)
        sh:send('u_yBot', yBot)
        sh:send('u_pos', 0.25 + 0.45 * spU)
        sh:send('u_band', 0.22)
        sh:send('u_color', { r, g, b })
        sh:send('u_alpha', sweepAlpha)
        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.draw(image, quad, dx, dy, 0, sx, sy, ox, oy)
        love.graphics.setShader()
      end
      local torsoAlpha = 0.20 + 0.25 * (1 - math.abs(0.5 - spU) * 2)
      if isHighTier then torsoAlpha = torsoAlpha * 1.5 end

      if torsoAlpha > 0.01 then
        local sh = getAlphaMaskTintShader()
        love.graphics.setShader(sh)
        sh:send('u_tint', { r, g, b })
        sh:send('u_alpha', torsoAlpha)
        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.draw(image, quad, dx, dy, 0, sx, sy, ox, oy)
        love.graphics.setShader()
      end

      -- Expanding sprite silhouette echo for high tier
      if isHighTier and spU < 0.8 then
        local waveAlpha = (1.0 - spU / 0.8) * 0.5

        local progress = spU / 0.8
        local scaleStart = 1.0
        local scaleEnd = 1.5
        local curScale = scaleStart + (scaleEnd - scaleStart) * progress

        -- Anchor to the true opaque (non-transparent) sprite center, not the frame/quad box.
        local ocx, ocy = getOpaqueCenter(unit, quad, entity)

        -- Screen position of the opaque center (align to true opaque center, not frame center)
        local echoX
        local echoY
        if ocx and ocy then
          echoX = math.floor(dx + ((ocx - (ox or 0)) * (sx or 1)) + 0.5)
          echoY = math.floor(dy + ((ocy - (oy or 0)) * (sy or 1)) + 0.5)
        else
          echoX = cx
          echoY = cy
        end

        local sh = getAlphaMaskTintShader()
        love.graphics.setShader(sh)
        sh:send('u_tint', { r, g, b })

        -- First echo
        sh:send('u_alpha', waveAlpha)
        love.graphics.draw(image, quad, echoX, echoY, 0, sx * curScale, sy * curScale, ocx, ocy)

        -- Second echo (delayed)
        if progress > 0.2 then
          local p2 = (progress - 0.2) / 0.8
          local curScale2 = scaleStart + (scaleEnd - scaleStart) * p2
          sh:send('u_alpha', waveAlpha * 0.6)
          love.graphics.draw(image, quad, echoX, echoY, 0, sx * curScale2, sy * curScale2, ocx, ocy)
        end

        love.graphics.setShader()
      end

      love.graphics.setBlendMode('alpha')
      love.graphics.setColor(1, 1, 1, 1)
    else
      local bandAlpha = 0.80 + 0.20 * (1 - math.abs(0.5 - spU) * 2)
      if data.hl then
        local bandH = math.max(2, pix * 2)
        love.graphics.setBlendMode('add')
        love.graphics.setColor(r, g, b, bandAlpha)
        love.graphics.rectangle('fill', dx - 2, dy + math.floor(sizePx * 0.18), sizePx + 4, bandH)
        love.graphics.setColor(1, 1, 1, bandAlpha * 0.6)
        love.graphics.rectangle('fill', dx - 1, dy + math.floor(sizePx * 0.18) + math.floor(bandH / 2), sizePx + 2,
          math.max(1, pix))
        love.graphics.setBlendMode('alpha')
        love.graphics.setColor(1, 1, 1, 1)
      end
      love.graphics.setBlendMode('add')
      local torsoAlpha = 0.20 + 0.25 * (1 - math.abs(0.5 - spU) * 2)
      love.graphics.setColor(r, g, b, torsoAlpha)
      love.graphics.rectangle('fill', dx, dy + math.floor(sizePx * 0.15), sizePx, math.max(2, pix * 3))
      love.graphics.rectangle('fill', dx + math.floor(sizePx * 0.15), dy + math.floor(sizePx * 0.32),
        math.floor(sizePx * 0.70), math.max(2, pix * 2))
      love.graphics.setBlendMode('alpha')
      love.graphics.setColor(1, 1, 1, 1)
    end
    -- Phase 2 outward particles disabled by request
  end

  if spPhase == 3 then
    local puff = data.puff
    local puffU
    if puff then
      -- Requested: remove circular puff rings; compute progress only for optional fallbacks
      local dur = math.max(0.001, puff.dur or 0.20)
      puffU = math.max(0, math.min(1, (puff.t or 0) / dur))
    end
    if not unit then
      local baseU = puffU or spU
      local edgeAlpha = 0.25 * (1 - baseU)
      if edgeAlpha > 0.01 then
        love.graphics.setBlendMode('add')
        love.graphics.setColor(1, 1, 1, edgeAlpha)
        love.graphics.rectangle('line', dx - 1, dy - 1, sizePx + 2, sizePx + 2)
        love.graphics.rectangle('line', dx - 2, dy - 2, sizePx + 4, sizePx + 4)
        love.graphics.setBlendMode('alpha')
        love.graphics.setColor(1, 1, 1, 1)
      end
    end
  end
end

-- Rank color mapping (used for promotion beam tint)
local function getRankColor(rank)
  local r = tonumber(rank or 1) or 1
  if r == 2 then return 0.6, 1.0, 0.6 end   -- green
  if r == 3 then return 0.6, 0.75, 1.0 end  -- blue
  if r == 4 then return 0.70, 0.40, 1.0 end -- purple
  if r >= 5 then return 1.0, 0.75, 0.30 end -- orange
  return 1, 1, 1
end

-- Draw promotion climax beam + rising square lights at unit feet
local function drawPromoteBeam(cx, footY, pSize, vis, newRank, shadow)
  if not vis then return end
  local u = math.max(0, math.min(1, (vis.t or 0) / (vis.dur or 1.8)))
  -- Envelope: quick rise (10%), long sustain (80%), quick fall (10%)
  local peak
  if u < 0.10 then
    peak = u / 0.10
  elseif u > 0.90 then
    peak = (1.0 - (u - 0.90) / 0.10)
  else
    peak = 1.0
  end
  -- A few blinks across the visible window (gentle, never fully off)
  local pBlink = u
  local blinks = 3
  local blinkPhase = pBlink * blinks
  local blinkOn = (blinkPhase - math.floor(blinkPhase)) < 0.5
  local blinkMul = blinkOn and 1.0 or 0.85
  -- Soft shimmer on top to avoid too-hard steps
  local tt = (vis.t or 0)
  local shimmer = 0.85 + 0.15 * (0.5 + 0.5 * math.sin(2 * math.pi * 6.0 * tt))
  -- beam geometry (use grid of crisp squares; align to integer pixels)
  local bw = math.floor(pSize * 0.44 + 0.5)
  local bh = math.floor(pSize * 1.7 + 0.5)
  local baseY = math.floor(footY - 2 + 0.5) -- start slightly below feet
  local x = math.floor(cx - bw / 2 + 0.5)
  local y = baseY - bh
  local r, g, b = getRankColor(newRank)
  -- Draw a single tall rectangle aura with smooth vertical gradient
  do
    local aBot = 0.85 * peak * blinkMul * shimmer
    local aTop = 0.0
    -- Build a 4-vertex mesh (two triangles) with vertex colors for a vertical gradient
    local verts = {
      { x,      y,      0, 0, r, g, b, aTop },
      { x + bw, y,      1, 0, r, g, b, aTop },
      { x + bw, y + bh, 1, 1, r, g, b, aBot },
      { x,      y + bh, 0, 1, r, g, b, aBot },
    }
    local m = love.graphics.newMesh(verts, 'fan')
    m:setTexture(nil)
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.draw(m)
  end
  -- If shadow params provided, draw a colored base cap matching the unit's shadow shape
  if shadow and shadow.w and shadow.h and shadow.s and shadow.s > 0 then
    local img = Shadow.get(shadow.w, shadow.h)
    if img then
      local sh = getAlphaMaskTintShader()
      love.graphics.setShader(sh)
      sh:send('u_tint', { r, g, b })
      -- Slightly lower alpha for base to keep soft
      local aBase = 0.75 * peak * blinkMul * shimmer
      sh:send('u_alpha', aBase)
      love.graphics.setColor(1, 1, 1, 1)
      local yBottom = math.floor((footY + (shadow.yoff or 0)) + 0.5)
      love.graphics.draw(img, math.floor(cx + 0.5), yBottom, 0, shadow.s, shadow.s, shadow.w / 2, shadow.h)
      love.graphics.setShader()
    end
  end
  love.graphics.setColor(1, 1, 1, 1)
end

-- Prime Strength short attack power beam (red-orange, shorter than promotion beam)
-- Prime Strength beam with configurable parameters
-- Config (override in ui.battle.primeStrengthBeam):
-- {
--   color = {1.0,0.45,0.20},      -- beam base color
--   alphaBottom = 0.65,           -- bottom alpha multiplier (was 0.80)
--   alphaTop = 0.0,               -- top alpha
--   lengthFactor = 0.75,          -- vertical height fraction of aSize (was 0.85)
--   widthScale = 1.0,             -- scale applied after opaque-width calc
--   widthPaddingPx = 0,           -- extra pixels to add to width
--   useOpaqueWidth = true,        -- derive width from opaque sprite area
--   opaqueAlphaThresh = 0.02,     -- alpha threshold for opaque detection
--   additiveBlend = true,         -- use additive blend
--   sparkCount = 4,               -- sparks count
--   enableSparks = true,          -- toggle sparks
--   sparkColor = {1.0,0.55,0.25}, -- spark tint
-- }
local _opaqueWidthCache = {}
local function _getOpaqueWidth(img, quad, thresh, minRun)
  if not (img and quad) then return nil end
  local qx, qy, qw, qh = quad:getViewport()
  local key = qx .. "," .. qy .. "," .. qw .. "," .. qh
  local imgCache = _opaqueWidthCache[img] or {}
  if imgCache[key] then return imgCache[key] end
  -- Preferred path: render the quad into a small canvas and read back alpha once (cached per quad).
  local data
  local dataIsCanvas = false
  do
    local canvas = getScratchCanvas(qw, qh)
    if canvas then
      canvas:renderTo(function()
        love.graphics.clear(0, 0, 0, 0)
        -- Only clear the region we are using if the canvas is reused?
        -- Actually love.graphics.clear clears the whole active canvas.
        -- Since we use a scratch canvas, clearing it is fine.

        local oldShader = love.graphics.getShader()
        local oldBlend, oldAlpha = love.graphics.getBlendMode()
        -- Force nearest sampling and clamp wrap to avoid fringe alpha from atlas neighbors
        local fmin, fmag, faniso = 'nearest', 'nearest', nil
        local okGetFilter, curMin, curMag, curAniso = pcall(img.getFilter, img)
        if okGetFilter then fmin, fmag, faniso = curMin, curMag, curAniso end
        pcall(img.setFilter, img, 'nearest', 'nearest', faniso)
        local okGetWrap, curWH, curWV = pcall(img.getWrap, img)
        if okGetWrap then
          local okClampZero = pcall(img.setWrap, img, 'clampzero', 'clampzero')
          if not okClampZero then pcall(img.setWrap, img, 'clamp', 'clamp') end
        end
        love.graphics.setShader()
        love.graphics.setBlendMode('alpha', 'alphamultiply')
        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.draw(img, quad, 0, 0)
        love.graphics.setBlendMode(oldBlend, oldAlpha)
        love.graphics.setShader(oldShader)
        -- Restore image state
        pcall(img.setFilter, img, fmin, fmag, faniso)
        if okGetWrap then pcall(img.setWrap, img, curWH or 'clamp', curWV or 'clamp') end
      end)
      -- newImageData is still slow, but we avoid newCanvas allocation.
      -- We only need the region (0,0, qw, qh)
      local okID, id = pcall(canvas.newImageData, canvas, 0, 0, 0, 0, qw, qh)
      if okID and id then
        data = id
        dataIsCanvas = true
      end
    end
  end
  -- Fallback path: if canvas readback failed and Image:getData exists (older Love), use it
  if (not data) and img.getData then
    local ok, d = pcall(img.getData, img)
    if ok and d then data = d end
  end
  -- If we still couldn't get pixels, fallback to full quad width
  if not data then
    imgCache[key] = qw
    _opaqueWidthCache[img] = imgCache
    return qw
  end
  local minX, maxX = qw, -1
  local needRun = math.max(1, math.min(minRun or 3, qh))
  local midY = math.floor(qh / 2)
  local scanRadius = math.min(math.floor(qh * 0.4), qh - 1)
  -- Scan from left to find first solid column (center region only)
  for x = 0, qw - 1 do
    local run = 0
    for dy = -scanRadius, scanRadius do
      local y = midY + dy
      if y >= 0 and y < qh then
        local px = dataIsCanvas and x or (qx + x)
        local py = dataIsCanvas and y or (qy + y)
        local _, _, _, a = data:getPixel(px, py)
        if a > thresh then
          run = run + 1
          if run >= needRun then
            minX = x; break
          end
        end
      end
    end
    if minX < qw then break end
  end
  -- Scan from right to find last solid column (center region only)
  for x = qw - 1, 0, -1 do
    local run = 0
    for dy = -scanRadius, scanRadius do
      local y = midY + dy
      if y >= 0 and y < qh then
        local px = dataIsCanvas and x or (qx + x)
        local py = dataIsCanvas and y or (qy + y)
        local _, _, _, a = data:getPixel(px, py)
        if a > thresh then
          run = run + 1
          if run >= needRun then
            maxX = x; break
          end
        end
      end
    end
    if maxX >= 0 then break end
  end
  local opaqueW = (maxX >= minX) and (maxX - minX + 1) or qw
  -- If initial center-band scan failed (returned full width), attempt precise full-column fallback.
  if (maxX < minX) then
    local fallbackThresh = math.max(0.05, thresh * 0.5) -- relax threshold slightly for edges / AA pixels
    local left, right = -1, -1
    -- Scan from left: any pixel over fallbackThresh qualifies
    for x = 0, qw - 1 do
      for y = 0, qh - 1 do
        local px = dataIsCanvas and x or (qx + x)
        local py = dataIsCanvas and y or (qy + y)
        local _, _, _, a = data:getPixel(px, py)
        if a > fallbackThresh then
          left = x; break
        end
      end
      if left >= 0 then break end
    end
    -- Scan from right
    for x = qw - 1, 0, -1 do
      for y = 0, qh - 1 do
        local px = dataIsCanvas and x or (qx + x)
        local py = dataIsCanvas and y or (qy + y)
        local _, _, _, a = data:getPixel(px, py)
        if a > fallbackThresh then
          right = x; break
        end
      end
      if right >= 0 then break end
    end
    if left >= 0 and right >= left then
      opaqueW = right - left + 1
    end
  end
  imgCache[key] = opaqueW
  _opaqueWidthCache[img] = imgCache
  return opaqueW
end

-- Precise bounding-box width: any pixel above threshold counts (no center-only restriction).
-- Returns nil if it cannot sample.
local function _getExactOpaqueWidth(img, quad, thresh)
  if not (img and quad) then return nil end
  local qx, qy, qw, qh = quad:getViewport()
  local canvas = getScratchCanvas(qw, qh)
  local data, dataIsCanvas = nil, false
  if canvas then
    canvas:renderTo(function()
      love.graphics.clear(0, 0, 0, 0)
      local oldShader = love.graphics.getShader()
      local oldBlend, oldAlpha = love.graphics.getBlendMode()
      love.graphics.setShader()
      love.graphics.setBlendMode('alpha', 'alphamultiply')
      love.graphics.setColor(1, 1, 1, 1)
      love.graphics.draw(img, quad, 0, 0)
      love.graphics.setBlendMode(oldBlend, oldAlpha)
      love.graphics.setShader(oldShader)
    end)
    local okID, id = pcall(canvas.newImageData, canvas, 0, 0, 0, 0, qw, qh)
    if okID and id then
      data = id; dataIsCanvas = true
    end
  end
  if not data and img.getData then
    local ok, d = pcall(img.getData, img)
    if ok and d then data = d end
  end
  if not data then return nil end
  local left, right = -1, -1
  for x = 0, qw - 1 do
    for y = 0, qh - 1 do
      local px = dataIsCanvas and x or (qx + x)
      local py = dataIsCanvas and y or (qy + y)
      local _, _, _, a = data:getPixel(px, py)
      if a > thresh then
        left = x; break
      end
    end
    if left >= 0 then break end
  end
  for x = qw - 1, 0, -1 do
    for y = 0, qh - 1 do
      local px = dataIsCanvas and x or (qx + x)
      local py = dataIsCanvas and y or (qy + y)
      local _, _, _, a = data:getPixel(px, py)
      if a > thresh then
        right = x; break
      end
    end
    if right >= 0 then break end
  end
  if left >= 0 and right >= left then return (right - left + 1) end
  return nil
end

local function drawPrimeStrengthBeam(a, unit, quad, dx, dy, sx, sy, aSize, battlefield)
  local buffs = battlefield and battlefield.itemBuffs
  local ps = buffs and buffs.global and buffs.global.primeStrength

  -- Check for Sage Elf Spirit Blessing (specific to this unit)
  local isSage = (a._spiritBlessingMul and a._spiritBlessingStart and a._spiritBlessingDur)
  -- Check for Prime Strength (global)
  local isPrime = (ps and ps.active and ps.t0 and ps.dur)

  if not (isSage or isPrime) then return end

  dx, dy, sx, sy = applyFacing(a, quad, dx, dy, sx, sy)

  local now = love.timer.getTime()
  local elapsed, dur
  local activeSource = nil
  local overrideColor, overrideSpark
  local overrideAdditive = nil
  local overrideAlphaBottom = nil

  if isSage then
    local e = now - a._spiritBlessingStart
    if e >= 0 and e < a._spiritBlessingDur then
      activeSource = 'sage'
      elapsed = e
      dur = a._spiritBlessingDur
      -- Sage Elf aura: Use a darker purple base so additive blending results in the desired #c68df7 glow
      -- Original #c68df7 is too bright for additive (turns white).
      -- Adjusted to approx {0.55, 0.25, 0.95} for a rich purple glow.
      overrideColor = { 0.55, 0.25, 0.95 }
      overrideSpark = { 0.70, 0.40, 1.0 }
      overrideAdditive = true    -- Keep additive for the glow effect (like other beams)
      overrideAlphaBottom = 0.65 -- Standard alpha
    end
  end

  if (not activeSource) and isPrime then
    local e = now - ps.t0
    if e >= 0 and e < ps.dur then
      activeSource = 'prime'
      elapsed = e
      dur = ps.dur
    end
  end

  if not activeSource then return end

  local cfg = (ui and ui.battle and ui.battle.primeStrengthBeam) or {}
  local u = elapsed / dur
  local peak
  if u < 0.12 then peak = u / 0.12 elseif u > 0.88 then peak = (1.0 - (u - 0.88) / 0.12) else peak = 1.0 end
  local lengthFactor = cfg.lengthFactor or 0.75
  local useOpaque = (cfg.useOpaqueWidth ~= false)
  local thresh = (cfg.opaqueAlphaThresh ~= nil) and cfg.opaqueAlphaThresh or 0.90
  local minRunY = cfg.minOpaqueRunY or 6
  local baseColor = overrideColor or cfg.color or { 1.0, 0.45, 0.20 }
  local sparkColor = overrideSpark or cfg.sparkColor or { 1.0, 0.55, 0.25 }
  local alphaBottomMul = overrideAlphaBottom or cfg.alphaBottom or 0.65
  local alphaTopMul = cfg.alphaTop or 0.0
  local widthScale = cfg.widthScale or 1.0
  local widthPad = cfg.widthPaddingPx or 0
  -- Use overrideAdditive if set, otherwise default to config
  local additive = (overrideAdditive ~= nil) and overrideAdditive or (cfg.additiveBlend ~= false)
  local sparkCount = cfg.sparkCount or 4
  local sparksEnabled = (cfg.enableSparks ~= false)
  local cx = math.floor(a.x + 0.5)
  local footY = (a.y - aSize / 2) + aSize - 1 + 1
  -- Determine width from opaque area or fallback to frame width
  -- Prefer quad viewport width (actual frame width), fallback to unit.frameW then aSize
  local frameW = (quad and select(3, quad:getViewport())) or (unit and unit.frameW) or aSize
  local opaqueW = frameW
  -- CRITICAL: Use the exact current quad being drawn (passed from caller) for accurate sprite detection
  -- This ensures the beam width matches the ACTUAL visible unit sprite, not a cached or wrong frame
  if useOpaque and unit and unit.image and quad then
    local ow
    if cfg.preciseWidth then
      ow = _getExactOpaqueWidth(unit.image, quad, (cfg.preciseAlphaThresh or (thresh * 0.6)))
    end
    if not ow then
      ow = _getOpaqueWidth(unit.image, quad, thresh, minRunY)
    end
    if ow and ow > 2 then
      opaqueW = ow
      if cfg.widthEdgePadPx then
        opaqueW = math.max(1, opaqueW - cfg.widthEdgePadPx * 2)
      end
    end
  end
  local effectiveW = math.floor(opaqueW * math.abs(sx) * widthScale + 0.5) + widthPad
  local bw = math.max(2, math.floor(effectiveW + 0.5))
  local bh = math.floor(aSize * lengthFactor + 0.5)
  local x = math.floor(cx - bw / 2 + 0.5)
  local y = math.floor(footY - bh + 0.5)
  local seed = (a.id or 0)
  local pulse = 0.70 + 0.30 * (0.5 + 0.5 * math.sin(now * 11 + seed))
  local shimmer = 0.85 + 0.15 * (0.5 + 0.5 * math.sin(now * 23 + seed * 0.37))
  local aBot = alphaBottomMul * peak * pulse * shimmer
  local aTop = alphaTopMul
  local r, g, b = baseColor[1], baseColor[2], baseColor[3]
  local oldBlend = love.graphics.getBlendMode()
  if additive then
    love.graphics.setBlendMode('add', 'alphamultiply')
  else
    love.graphics.setBlendMode('alpha')
  end
  do
    local m = getSharedBeamMesh()
    m:setTexture(nil)
    -- Use setColor to apply the gradient alpha (Top=0, Bottom=1 in mesh * aBot)
    -- Note: This assumes aTop is 0. If aTop > 0, this optimization is slightly inaccurate but much faster.
    love.graphics.setColor(r, g, b, aBot)
    love.graphics.draw(m, x, y, 0, bw, bh)
  end
  -- Optional debug overlay: visualize computed bounding width
  if cfg.debugWidth then
    love.graphics.setColor(0, 0, 0, 0.35)
    love.graphics.rectangle('line', x + 0.5, y + 0.5, bw - 1, bh - 1)
    love.graphics.setColor(1, 1, 1, 1)
  end
  if sparksEnabled and sparkCount > 0 then
    for i = 1, sparkCount do
      local phase = (now * (1 + i * 0.2) + seed * 0.13 + i * 0.77) % 1.0
      -- Spark vertical movement: default downward, optional upward if cfg.sparkDirection == 'up'
      local upward = (cfg.sparkDirection == 'up' or cfg.sparkUp == true)
      local prog = phase
      if upward then prog = 1 - prog end
      local syOff = math.floor(prog * (bh - 6))
      local rand = ((math.sin(seed + i * 12.345) * 43758.5453) % 1.0)
      local sxOff = math.floor(rand * (bw - 4))
      local spAlpha = (1 - math.abs(phase * 2 - 1)) * aBot * 0.85
      if spAlpha > 0.01 then
        love.graphics.setColor(sparkColor[1], sparkColor[2], sparkColor[3], spAlpha)
        love.graphics.rectangle('fill', x + sxOff + 2, y + syOff + 2, 2, 6)
      end
    end
  end
  love.graphics.setBlendMode(oldBlend)
  love.graphics.setColor(1, 1, 1, 1)
end

local function drawForestFragmentBeam(a, unit, quad, dx, dy, sx, sy, aSize, battlefield)
  local buffs = battlefield and battlefield.itemBuffs
  local ff = buffs and buffs.global and buffs.global.forestFragment
  if not (ff and ff.active and ff.t0 and ff.dur) then return end

  dx, dy, sx, sy = applyFacing(a, quad, dx, dy, sx, sy)

  local now = love.timer.getTime()
  local elapsed = now - ff.t0
  if elapsed < 0 or elapsed >= ff.dur then return end
  -- Only render for ranged units (archer/mage role or distance >= 100)
  local role = a.role or unit.role
  local dist = a.distance or unit.distance or 0
  local isRanged = (role == 'archer') or (role == 'mage') or (dist >= 100)
  if not isRanged then return end
  local cfg = (ui and ui.battle and ui.battle.primeStrengthBeam) or {}
  local u = elapsed / ff.dur
  local peak
  if u < 0.12 then peak = u / 0.12 elseif u > 0.88 then peak = (1.0 - (u - 0.88) / 0.12) else peak = 1.0 end
  local lengthFactor = cfg.lengthFactor or 0.75
  local useOpaque = (cfg.useOpaqueWidth ~= false)
  local thresh = (cfg.opaqueAlphaThresh ~= nil) and cfg.opaqueAlphaThresh or 0.90
  local minRunY = cfg.minOpaqueRunY or 6
  -- Use same orange color as Prime Strength
  local baseColor = { 1.0, 0.45, 0.20 }
  local sparkColor = { 1.0, 0.55, 0.25 }
  local alphaBottomMul = cfg.alphaBottom or 0.65
  local alphaTopMul = cfg.alphaTop or 0.0
  local widthScale = cfg.widthScale or 1.0
  local widthPad = cfg.widthPaddingPx or 0
  local additive = (cfg.additiveBlend ~= false)
  local sparkCount = cfg.sparkCount or 4
  local sparksEnabled = (cfg.enableSparks ~= false)
  local cx = math.floor(a.x + 0.5)
  local footY = (a.y - aSize / 2) + aSize - 1 + 1
  local frameW = (quad and select(3, quad:getViewport())) or (unit and unit.frameW) or aSize
  local opaqueW = frameW
  if useOpaque and unit and unit.image and quad then
    local ow
    if cfg.preciseWidth then
      ow = _getExactOpaqueWidth(unit.image, quad, (cfg.preciseAlphaThresh or (thresh * 0.6)))
    end
    if not ow then
      ow = _getOpaqueWidth(unit.image, quad, thresh, minRunY)
    end
    if ow and ow > 2 then
      opaqueW = ow
      if cfg.widthEdgePadPx then
        opaqueW = math.max(1, opaqueW - cfg.widthEdgePadPx * 2)
      end
    end
  end
  local effectiveW = math.floor(opaqueW * math.abs(sx) * widthScale + 0.5) + widthPad
  local bw = math.max(2, math.floor(effectiveW + 0.5))
  local bh = math.floor(aSize * lengthFactor + 0.5)
  local x = math.floor(cx - bw / 2 + 0.5)
  local y = math.floor(footY - bh + 0.5)
  local seed = (a.id or 0)
  local pulse = 0.70 + 0.30 * (0.5 + 0.5 * math.sin(now * 11 + seed))
  local shimmer = 0.85 + 0.15 * (0.5 + 0.5 * math.sin(now * 23 + seed * 0.37))
  local aBot = alphaBottomMul * peak * pulse * shimmer
  local aTop = alphaTopMul
  local r, g, b = baseColor[1], baseColor[2], baseColor[3]
  local oldBlend
  if additive then
    oldBlend = love.graphics.getBlendMode()
    love.graphics.setBlendMode('add', 'alphamultiply')
  end
  do
    local m = getSharedBeamMesh()
    m:setTexture(nil)
    love.graphics.setColor(r, g, b, aBot)
    love.graphics.draw(m, x, y, 0, bw, bh)
  end
  if cfg.debugWidth then
    love.graphics.setColor(0, 0, 0, 0.35)
    love.graphics.rectangle('line', x + 0.5, y + 0.5, bw - 1, bh - 1)
    love.graphics.setColor(1, 1, 1, 1)
  end
  if sparksEnabled and sparkCount > 0 then
    for i = 1, sparkCount do
      local phase = (now * (1 + i * 0.2) + seed * 0.13 + i * 0.77) % 1.0
      local upward = (cfg.sparkDirection == 'up' or cfg.sparkUp == true)
      local prog = phase
      if upward then prog = 1 - prog end
      local syOff = math.floor(prog * (bh - 6))
      local rand = ((math.sin(seed + i * 12.345) * 43758.5453) % 1.0)
      local sxOff = math.floor(rand * (bw - 4))
      local spAlpha = (1 - math.abs(phase * 2 - 1)) * aBot * 0.85
      if spAlpha > 0.01 then
        love.graphics.setColor(sparkColor[1], sparkColor[2], sparkColor[3], spAlpha)
        love.graphics.rectangle('fill', x + sxOff + 2, y + syOff + 2, 2, 6)
      end
    end
  end
  if additive then
    love.graphics.setBlendMode(oldBlend)
  end
  love.graphics.setColor(1, 1, 1, 1)
end

local function drawBrickShieldBeam(a, unit, quad, dx, dy, sx, sy, aSize, battlefield)
  local buffs = battlefield and battlefield.itemBuffs
  local bs = buffs and buffs.global and buffs.global.brickShield
  if not (bs and bs.active and bs.t0 and bs.dur) then return end

  dx, dy, sx, sy = applyFacing(a, quad, dx, dy, sx, sy)

  local now = love.timer.getTime()
  local elapsed = now - bs.t0
  if elapsed < 0 or elapsed >= bs.dur then return end

  -- Use Prime Strength config for physical properties to ensure exact match
  local cfg = (ui and ui.battle and ui.battle.primeStrengthBeam) or {}

  local u = elapsed / bs.dur
  local peak
  if u < 0.12 then peak = u / 0.12 elseif u > 0.88 then peak = (1.0 - (u - 0.88) / 0.12) else peak = 1.0 end

  local lengthFactor = cfg.lengthFactor or 0.75
  local useOpaque = (cfg.useOpaqueWidth ~= false)
  local thresh = (cfg.opaqueAlphaThresh ~= nil) and cfg.opaqueAlphaThresh or 0.90
  local minRunY = cfg.minOpaqueRunY or 6

  -- Override colors for Brick Shield (Green)
  local baseColor = { 0.2, 1.0, 0.2 }
  local sparkColor = { 0.4, 1.0, 0.4 }

  local alphaBottomMul = cfg.alphaBottom or 0.65
  local alphaTopMul = cfg.alphaTop or 0.0
  local widthScale = cfg.widthScale or 1.0
  local widthPad = cfg.widthPaddingPx or 0
  local additive = (cfg.additiveBlend ~= false)
  local sparkCount = cfg.sparkCount or 4
  local sparksEnabled = (cfg.enableSparks ~= false)

  local cx = math.floor(a.x + 0.5)
  local footY = (a.y - aSize / 2) + aSize - 1 + 1

  local frameW = (quad and select(3, quad:getViewport())) or (unit and unit.frameW) or aSize
  local opaqueW = frameW

  if useOpaque and unit and unit.image and quad then
    local ow
    if cfg.preciseWidth then
      ow = _getExactOpaqueWidth(unit.image, quad, (cfg.preciseAlphaThresh or (thresh * 0.6)))
    end
    if not ow then
      ow = _getOpaqueWidth(unit.image, quad, thresh, minRunY)
    end
    if ow and ow > 2 then
      opaqueW = ow
      if cfg.widthEdgePadPx then
        opaqueW = math.max(1, opaqueW - cfg.widthEdgePadPx * 2)
      end
    end
  end

  local effectiveW = math.floor(opaqueW * math.abs(sx) * widthScale + 0.5) + widthPad
  local bw = math.max(2, math.floor(effectiveW + 0.5))
  local bh = math.floor(aSize * lengthFactor + 0.5)
  local x = math.floor(cx - bw / 2 + 0.5)
  local y = math.floor(footY - bh + 0.5)
  local seed = (a.id or 0)
  local pulse = 0.70 + 0.30 * (0.5 + 0.5 * math.sin(now * 11 + seed))
  local shimmer = 0.85 + 0.15 * (0.5 + 0.5 * math.sin(now * 23 + seed * 0.37))
  local aBot = alphaBottomMul * peak * pulse * shimmer
  local aTop = alphaTopMul
  local r, g, b = baseColor[1], baseColor[2], baseColor[3]
  local oldBlend
  if additive then
    oldBlend = love.graphics.getBlendMode()
    love.graphics.setBlendMode('add', 'alphamultiply')
  end
  do
    local m = getSharedBeamMesh()
    m:setTexture(nil)
    love.graphics.setColor(r, g, b, aBot)
    love.graphics.draw(m, x, y, 0, bw, bh)
  end

  -- Optional debug overlay (same as Prime Strength)
  if cfg.debugWidth then
    love.graphics.setColor(0, 0, 0, 0.35)
    love.graphics.rectangle('line', x + 0.5, y + 0.5, bw - 1, bh - 1)
    love.graphics.setColor(1, 1, 1, 1)
  end

  if sparksEnabled and sparkCount > 0 then
    for i = 1, sparkCount do
      local phase = (now * (1 + i * 0.2) + seed * 0.13 + i * 0.77) % 1.0
      local upward = (cfg.sparkDirection == 'up' or cfg.sparkUp == true)
      local prog = phase
      if upward then prog = 1 - prog end
      local syOff = math.floor(prog * (bh - 6))
      local rand = ((math.sin(seed + i * 12.345) * 43758.5453) % 1.0)
      local sxOff = math.floor(rand * (bw - 4))
      local spAlpha = (1 - math.abs(phase * 2 - 1)) * aBot * 0.85
      if spAlpha > 0.01 then
        love.graphics.setColor(sparkColor[1], sparkColor[2], sparkColor[3], spAlpha)
        love.graphics.rectangle('fill', x + sxOff + 2, y + syOff + 2, 2, 6)
      end
    end
  end
  if additive then
    love.graphics.setBlendMode(oldBlend)
  end
  love.graphics.setColor(1, 1, 1, 1)
end

-- Bottom-to-top light sweep shader: additive glow band masked by sprite alpha
local _sweepShader
getSweepShader = function()
  if _sweepShader then return _sweepShader end
  local code = [[
    extern number u_yTop;   // screen-space top Y of sprite
    extern number u_yBot;   // screen-space bottom Y of sprite
    extern number u_pos;    // 0..1 sweep progress (0 bottom -> 1 top)
    extern number u_band;   // band thickness as fraction of sprite height (e.g., 0.25)
    extern vec3   u_color;  // glow color
    extern number u_alpha;  // overall intensity multiplier
    vec4 effect(vec4 color, Image tex, vec2 tc, vec2 sc) {
      vec4 px = Texel(tex, tc) * color;
      if (px.a <= 0.001) return vec4(0.0);
      float top = float(u_yTop);
      float bot = float(u_yBot);
      float h = max(1.0, bot - top);
      // Center of band, moving bottom -> top
      float cy = bot - clamp(u_pos, 0.0, 1.0) * h;
      float dy = abs(sc.y - cy);
      float halfW = max(1.0, h * clamp(u_band, 0.02, 1.0) * 0.5);
      // Soft profile: 1 at center, fades to 0 at |dy|>=halfW
      float t = clamp(1.0 - dy / halfW, 0.0, 1.0);
      // Sharpen the peak slightly
      float glow = pow(t, 1.5);
      // Multiply by source alpha so only sprite area glows
      float a = glow * px.a * clamp(u_alpha, 0.0, 2.0);
      return vec4(u_color * a, a);
    }
  ]]
  _sweepShader = love.graphics.newShader(code)
  return _sweepShader
end

-- Expose shader getters for reuse (e.g., equipped core icon spawn VFX)
M.getWhiteFlashShader = getWhiteFlashShader
M.getAlphaMaskTintShader = getAlphaMaskTintShader
M.getSweepShader = getSweepShader

-- Gold outline pulse shader: recolor DARK pixels (low luminance) to pulsing gold
-- Avoids eyes and bright interior by targeting only very dark pixels (outline).
local _goldOutlinePulseShader
local function getGoldOutlinePulseShader()
  if _goldOutlinePulseShader then return _goldOutlinePulseShader end
  local code = [[
    extern number u_time;   // seconds
    extern number u_freq;   // Hz
    extern vec3  u_base;    // base dark-gold
    extern vec3  u_peak;    // peak gold
    extern number u_lumaThresh; // luminance threshold (0..1, pixels darker than this get recolored)
    vec4 effect(vec4 color, Image tex, vec2 tc, vec2 sc){
      vec4 px = Texel(tex, tc) * color;
      if (px.a <= 0.001) return vec4(0.0);
      // Calculate luminance (perceived brightness)
      float luma = dot(px.rgb, vec3(0.299, 0.587, 0.114));
      // Only recolor very dark pixels (outline), keep bright pixels (eyes, highlights) unchanged
      if (luma < u_lumaThresh) {
        float s = 0.5 + 0.5 * sin(6.2831853 * u_freq * u_time);
        // Stronger pulse: blend from base to peak more aggressively
        vec3 gold = mix(u_base, u_peak, s * 0.85);
        return vec4(gold, px.a);
      }
      return px;
    }
  ]]
  _goldOutlinePulseShader = love.graphics.newShader(code)
  return _goldOutlinePulseShader
end

local _cavalryAssaultWeaponShader
local function getCavalryAssaultWeaponShader()
  if _cavalryAssaultWeaponShader then return _cavalryAssaultWeaponShader end
  local code = [[
    extern number u_alpha;
    extern vec3 u_color;
    extern vec3 u_palette0;
    extern vec3 u_palette1;
    extern vec3 u_palette2;
    extern vec3 u_palette3;
    vec4 effect(vec4 color, Image tex, vec2 tc, vec2 sc) {
      vec4 px = Texel(tex, tc);
      if (px.a <= 0.05) discard;
      vec3 rgb = floor(px.rgb * 255.0 + 0.5);
      vec3 p0 = floor(u_palette0 * 255.0 + 0.5);
      vec3 p1 = floor(u_palette1 * 255.0 + 0.5);
      vec3 p2 = floor(u_palette2 * 255.0 + 0.5);
      vec3 p3 = floor(u_palette3 * 255.0 + 0.5);
      bool hit0 = all(equal(rgb, p0));
      bool hit1 = all(equal(rgb, p1));
      bool hit2 = all(equal(rgb, p2));
      bool hit3 = all(equal(rgb, p3));
      if (!(hit0 || hit1 || hit2 || hit3)) discard;
      return vec4(u_color, px.a * u_alpha) * color;
    }
  ]]
  _cavalryAssaultWeaponShader = love.graphics.newShader(code)
  return _cavalryAssaultWeaponShader
end
_G.__slotGetCavalryAssaultWeaponShader = getCavalryAssaultWeaponShader

local _highElfBarrierPaletteFlashShader
local function getHighElfBarrierPaletteFlashShader()
  if _highElfBarrierPaletteFlashShader then return _highElfBarrierPaletteFlashShader end
  local code = [[
    extern vec3 u_target;
    extern vec3 u_flash;
    extern number u_alpha;
    extern number u_tolerance;
    vec4 effect(vec4 color, Image tex, vec2 tc, vec2 sc) {
      vec4 px = Texel(tex, tc);
      if (px.a <= 0.05) discard;
      float d = distance(px.rgb, u_target);
      if (d > u_tolerance) discard;
      float edge = 1.0 - smoothstep(u_tolerance * 0.45, u_tolerance, d);
      vec3 outColor = mix(px.rgb, u_flash, 0.86);
      return vec4(outColor, px.a * u_alpha * edge) * color;
    }
  ]]
  _highElfBarrierPaletteFlashShader = love.graphics.newShader(code)
  return _highElfBarrierPaletteFlashShader
end
_G.__slotGetHighElfBarrierPaletteFlashShader = getHighElfBarrierPaletteFlashShader

local _orcArchRagePaletteShader
local function getOrcArchRagePaletteShader()
  if _orcArchRagePaletteShader then return _orcArchRagePaletteShader end
  local code = [[
    extern number u_blend;
    vec4 effect(vec4 color, Image tex, vec2 tc, vec2 sc) {
      vec4 px = Texel(tex, tc);
      if (px.a <= 0.05) discard;
      vec3 rgb = floor(px.rgb * 255.0 + 0.5);
      bool hit0 = all(equal(rgb, vec3(32.0, 152.0, 48.0)));
      bool hit1 = all(equal(rgb, vec3(24.0, 104.0, 32.0)));
      if (!(hit0 || hit1)) discard;
      vec3 rage = vec3(0.86, 0.12, 0.08);
      if (hit1) {
        rage = vec3(0.50, 0.05, 0.06);
      }
      vec3 outColor = mix(px.rgb, rage, clamp(u_blend, 0.0, 1.0));
      return vec4(outColor, px.a * clamp(u_blend, 0.0, 1.0)) * color;
    }
  ]]
  _orcArchRagePaletteShader = love.graphics.newShader(code)
  return _orcArchRagePaletteShader
end
_G.__slotGetOrcArchRagePaletteShader = getOrcArchRagePaletteShader

-- Judgement tint shader: gently shifts colors toward a target crimson while preserving highlights
-- Advanced judgement tint shader: palette-aware hue shift toward a red moon ambiance.
-- Converts to HSV, shifts hue toward targetHue, boosts saturation, adjusts value with shadow bias,
-- preserves highlights and avoids over-tinting mid greens.
local _judgementTintShader
local function getJudgementTintShader()
  if _judgementTintShader then return _judgementTintShader end
  local code = [[
    extern number u_strength;    // global fade 0..1
    extern number u_weight;      // per-layer intensity weight 0..1
    extern number u_targetHue;   // 0..1 hue target (red moon ~0.0 or slightly shifted)
    extern number u_hueBlend;    // how strongly to move hue toward target
    extern number u_satGain;     // additive saturation gain scaled by strength
    extern number u_valDarken;   // darken factor for shadows
  extern number u_highlightPreserve; // 0..1 preserve highlight brightness
  extern number u_greenGuard;  // reduce shift on pure greens (0..1)
  extern number u_redBias;     // extra red lift for midtones (0..1)
  extern vec3  u_fogColor;     // red fog color
  extern number u_fogAmt;      // 0..1 fog blending amount
  extern number u_desat;       // 0..1 desaturate non-red hues

  extern number u_poisonStrength;
  extern number u_chillStrength;
  extern number u_grayscale;
  extern bool u_ts_active;
  extern vec2 u_ts_center;
  extern number u_ts_radius;
  extern number u_ts_softness;

    vec3 rgb2hsv(vec3 c){
      float maxc = max(c.r, max(c.g, c.b));
      float minc = min(c.r, min(c.g, c.b));
      float delta = maxc - minc;
      float h = 0.0;
      if (delta > 1e-5){
        if (maxc == c.r){ h = mod((c.g - c.b) / delta, 6.0); }
        else if (maxc == c.g){ h = ((c.b - c.r) / delta) + 2.0; }
        else { h = ((c.r - c.g) / delta) + 4.0; }
        h /= 6.0;
        if (h < 0.0) h += 1.0;
      }
      float s = (maxc <= 0.0) ? 0.0 : (delta / maxc);
      float v = maxc;
      return vec3(h,s,v);
    }
    vec3 hsv2rgb(vec3 h){
      float H = h.x * 6.0;
      float C = h.z * h.y;
      float X = C * (1.0 - abs(mod(H,2.0)-1.0));
      vec3 rgb = vec3(0.0);
      if (0.0 <= H && H < 1.0) rgb = vec3(C,X,0.0);
      else if (1.0 <= H && H < 2.0) rgb = vec3(X,C,0.0);
      else if (2.0 <= H && H < 3.0) rgb = vec3(0.0,C,X);
      else if (3.0 <= H && H < 4.0) rgb = vec3(0.0,X,C);
      else if (4.0 <= H && H < 5.0) rgb = vec3(X,0.0,C);
      else if (5.0 <= H && H < 6.0) rgb = vec3(C,0.0,X);
      float m = h.z - C;
      return rgb + m;
    }
    vec4 effect(vec4 color, Image tex, vec2 tc, vec2 sc){
      vec4 src = Texel(tex, tc) * color;
      if (src.a < 0.001) return vec4(0.0);
      float strength = u_strength * u_weight;
      vec3 outRGB = src.rgb;
      if (strength > 0.0001) {
        vec3 hsv = rgb2hsv(src.rgb);
        // Guard greens: reduce hue shift for strong green midtones to prevent unnatural magenta
        float greenness = clamp(src.g - max(src.r, src.b), 0.0, 1.0); // >0 if g dominates
        float guard = mix(1.0, 1.0 - u_greenGuard, greenness);
        // Shift hue toward target
        float hueDiff = u_targetHue - hsv.x;
        // wrap shortest path
        if (hueDiff > 0.5) hueDiff -= 1.0; else if (hueDiff < -0.5) hueDiff += 1.0;
        hsv.x += hueDiff * u_hueBlend * strength * guard;
        if (hsv.x < 0.0) hsv.x += 1.0; else if (hsv.x > 1.0) hsv.x -= 1.0;
        // Saturation shaping: boost slightly, but desaturate hues far from target (prevents harsh greens/blues)
        // angular distance in hue space (wrapped)
        float diff = u_targetHue - hsv.x;
        if (diff > 0.5) diff -= 1.0; else if (diff < -0.5) diff += 1.0;
        float ad = abs(diff);
        // k near 1.0 for colors far from red, 0.0 for near red
        float k = smoothstep(0.12, 0.38, ad);
        float desatAmt = u_desat * strength * k;
        hsv.y = clamp(hsv.y + u_satGain * strength - desatAmt, 0.0, 1.0);
        // Avoid contrast boost: minimal value shaping, preserve highlights strongly
        float preserve = smoothstep(0.0, 1.0, hsv.z);
        // tiny lift toward mid to prevent crushed shadows (reduces contrast)
        float lift = 0.03 * strength * (1.0 - preserve * u_highlightPreserve);
        hsv.z = clamp(mix(hsv.z, 0.6, lift), 0.0, 1.0);
        outRGB = hsv2rgb(hsv);
        // Add slight red grade to midtones to ensure perceptible "red moon" feel
        float lumaOut = dot(outRGB, vec3(0.299, 0.587, 0.114));
        float redLift = u_redBias * strength * smoothstep(0.15, 0.85, 1.0 - lumaOut);
        outRGB.r = clamp(outRGB.r + redLift, 0.0, 1.0);
        // Red fog blend to lower contrast and unify palette
        float fogF = u_fogAmt * strength;
        outRGB = mix(outRGB, u_fogColor, fogF);
        // Keep some original detail, but lighter mix to avoid washing out the tint
        float detailMix = 0.06 * strength;
        outRGB = mix(outRGB, src.rgb, detailMix);
      }

      // Poison Tint (Sickly Muddy Green)
      if (u_poisonStrength > 0.001) {
        vec3 sicklyGreen = vec3(0.22, 0.42, 0.10);
        vec3 multiplied = outRGB * sicklyGreen * 1.5;
        outRGB = mix(outRGB, multiplied, u_poisonStrength * 0.85);
        outRGB.g += u_poisonStrength * 0.06;
      }

      // Chill Tint (Blue Filter)
      if (u_chillStrength > 0.001) {
        vec3 chillColor = vec3(0.1, 0.35, 1.0);
        vec3 tinted = outRGB * chillColor * 2.1;
        outRGB = mix(outRGB, tinted, u_chillStrength * 0.7);
      }

      // Time Stop Grayscale (Radial Wave)
      float tsMask = 1.0;
      if (u_ts_active) {
        float dist = distance(sc, u_ts_center);
        float edge = smoothstep(u_ts_radius, u_ts_radius + u_ts_softness, dist);
        tsMask = 1.0 - edge;
      }
      float grayAmt = u_grayscale * tsMask;
      if (grayAmt > 0.001) {
        float gray = dot(outRGB, vec3(0.299, 0.587, 0.114));
        outRGB = mix(outRGB, vec3(gray), grayAmt);
      }

      return vec4(outRGB, src.a);
    }
  ]]
  _judgementTintShader = love.graphics.newShader(code)
  return _judgementTintShader
end
-- Judgement sky recolor shader: remaps original sky pixel luminance to a red gradient palette.
local _judgementSkyShader
local function getJudgementSkyShader()
  if _judgementSkyShader then return _judgementSkyShader end
  local code = [[
    extern number u_strength;      // judgement global strength (0..1)
    extern vec3 u_dark;            // dark red
    extern vec3 u_mid;             // mid red
    extern vec3 u_light;           // light red/pink
  extern number u_strengthMul;   // extra multiplier from config
  extern number u_mixKeep;       // fraction of original color to keep (post gradient)
  extern number u_blueCut;       // how strongly to suppress residual blue/cyan components
    vec4 effect(vec4 color, Image tex, vec2 tc, vec2 sc){
      vec4 src = Texel(tex, tc) * color;
      if (src.a < 0.001) return vec4(0.0);
  float str = clamp(u_strength * u_strengthMul, 0.0, 1.0);
  if (str <= 0.0001) return src; // no change if inactive
      // Use luminance of original pixel to choose gradient position
      float lum = dot(src.rgb, vec3(0.299,0.587,0.114));
      // Three-point gradient: dark -> mid -> light (piecewise blend)
      vec3 target;
      if (lum < 0.5){
        float t = lum / 0.5; // 0..1
        target = mix(u_dark, u_mid, t);
      } else {
        float t = (lum - 0.5) / 0.5; // 0..1
        target = mix(u_mid, u_light, t);
      }
      // Preserve subtle details by partial mix with original based on strength
      // First blend strongly toward target (linear strength for smooth transition)
      vec3 outRGB = mix(src.rgb, target, clamp(str, 0.0, 1.0));
      // Suppress remaining blue/cyan so 하늘색 느낌 제거
      float cut = u_blueCut * str;
      outRGB.b = outRGB.b * (1.0 - 0.85 * cut);
      // Cyan suppression: if G is notably higher than R, pull it slightly toward R
      float cy = max(0.0, (outRGB.g - outRGB.r));
      outRGB.g -= cy * 0.55 * cut;
      // Slight additional red push for near-horizon bright pixels
      float horizonBoost = smoothstep(0.55, 0.95, lum) * (0.10 * str);
      outRGB.r = clamp(outRGB.r + horizonBoost, 0.0, 1.0);
      // Reintroduce tiny portion of original to avoid flat banding
      float keep = clamp(u_mixKeep, 0.0, 1.0);
      outRGB = mix(outRGB, src.rgb, keep * (1.0 - str));
      return vec4(outRGB, src.a);
    }
  ]]
  _judgementSkyShader = love.graphics.newShader(code)
  return _judgementSkyShader
end
-- Helper draws a tinted sprite if judgement active. Keeps parameters uniform.
local function drawJudgementTinted(image, quad, dx, dy, sx, sy, rot, weight, battlefield, ox, oy, poisonStrength,
                                   chillStrength, grayscaleAmt)
  if not image or not quad then return end
  rot = rot or 0
  ox = ox or 0
  oy = oy or 0
  poisonStrength = poisonStrength or 0
  chillStrength = chillStrength or 0
  grayscaleAmt = grayscaleAmt or 0
  if grayscaleAmt == 0 and battlefield and (battlefield.timeStopT or 0) > 0 then
    grayscaleAmt = 1.0
  end

  local jd = battlefield and battlefield.judgement
  local tr = battlefield and battlefield.judgeTransition
  local trActive = tr and tr.active and (tr.progress or 0) > 0.3
  local strength = jd and jd.strength or 0

  local isJudgement = (jd and (jd.active or (strength > 0))) or trActive
  if battlefield and battlefield.gameOver then isJudgement = false end

  if isJudgement then
    if strength <= 0 and trActive then
      local p = tr.progress or 0
      strength = (p - 0.3) / 0.7
    end
    if strength == nil or strength <= 0 then
      if jd then
        local u = math.max(0, math.min(1, (jd.t or 0) / math.max(0.0001, (jd.durIn or jd.durOut or 1))))
        strength = u * u * (3 - 2 * u)
      else
        strength = 0
      end
    end
    if strength and strength > 0.001 or grayscaleAmt > 0.001 then
      local tint = getJudgementTintShader(); love.graphics.setShader(tint)
      tint:send('u_strength', math.max(0.0001, strength))
      tint:send('u_weight', weight or 0.55)
      tint:send('u_targetHue', 0.985)
      tint:send('u_hueBlend', 0.58)
      tint:send('u_satGain', 0.18)
      tint:send('u_highlightPreserve', 0.95)
      tint:send('u_greenGuard', 0.55)
      tint:send('u_redBias', 0.05)
      tint:send('u_fogColor', { 0.60, 0.09, 0.09 })
      tint:send('u_fogAmt', 0.36)
      tint:send('u_desat', 0.28)
      if tint:hasUniform('u_poisonStrength') then
        tint:send('u_poisonStrength', poisonStrength)
      end
      if tint:hasUniform('u_chillStrength') then
        tint:send('u_chillStrength', chillStrength)
      end
      if tint:hasUniform('u_grayscale') then
        tint:send('u_grayscale', grayscaleAmt)
      end
      if _G.Render2 and _G.Render2.applyTimeStopWaveUniforms then
        _G.Render2.applyTimeStopWaveUniforms(tint, battlefield and battlefield.area or nil, battlefield)
      end

      love.graphics.draw(image, quad, dx, dy, rot, sx, sy, ox, oy)
      love.graphics.setShader()
      if _G.__slotDrawVoltSawCharge then
        _G.__slotDrawVoltSawCharge(ru, image, quad, dx, dy, sx, sy, ox, oy)
      end
      return
    end
  end

  if poisonStrength > 0.001 or chillStrength > 0.001 or grayscaleAmt > 0.001 then
    local tint = getJudgementTintShader(); love.graphics.setShader(tint)
    tint:send('u_strength', 0.01) -- effectively inactive judgement
    tint:send('u_weight', 1.0)
    tint:send('u_targetHue', 0)
    tint:send('u_hueBlend', 0)
    tint:send('u_satGain', 0)
    tint:send('u_highlightPreserve', 1.0)
    tint:send('u_greenGuard', 0)
    tint:send('u_redBias', 0)
    tint:send('u_fogColor', { 0, 0, 0 })
    tint:send('u_fogAmt', 0)
    tint:send('u_desat', 0)
    if tint:hasUniform('u_poisonStrength') then
      tint:send('u_poisonStrength', poisonStrength)
    end
    if tint:hasUniform('u_chillStrength') then
      tint:send('u_chillStrength', chillStrength)
    end
    if tint:hasUniform('u_grayscale') then
      tint:send('u_grayscale', grayscaleAmt)
    end
    if _G.Render2 and _G.Render2.applyTimeStopWaveUniforms then
      _G.Render2.applyTimeStopWaveUniforms(tint, battlefield and battlefield.area or nil, battlefield)
    end
    love.graphics.draw(image, quad, dx, dy, rot, sx, sy, ox, oy)
    love.graphics.setShader()
    if _G.__slotDrawVoltSawCharge then
      _G.__slotDrawVoltSawCharge(ru, image, quad, dx, dy, sx, sy, ox, oy)
    end
    return
  end

  love.graphics.draw(image, quad, dx, dy, rot, sx, sy, ox, oy)
  if _G.__slotDrawVoltSawCharge then
    _G.__slotDrawVoltSawCharge(ru, image, quad, dx, dy, sx, sy, ox, oy)
  end
end

-- Helper: Draw unit with grade-specific color swapping (if applicable) and judgement tint.
local function drawUnitWithGradeColor(ui, ru, image, quad, dx, dy, sx, sy, rot, weight, battlefield, ox, oy)
  -- Apply custom texture override (e.g. Shadow Minion custom eyes / sprites)
  if ru and ru.customImage then
    image = ru.customImage
  end

  if not image or not quad then return end

  -- Cache original color to restore later; optionally multiply with ru.color (Shadow Clone support)
  local cr, cg, cb, ca = love.graphics.getColor()
  local colorChanged = false
  if ru and ru.color then
    love.graphics.setColor(ru.color[1] * cr, ru.color[2] * cg, ru.color[3] * cb, (ru.color[4] or 1) * ca)
    colorChanged = true
  end

  -- Imprint: Overlord Shadow Minion visual distinguishing (Purple tint) - REMOVED per request
  if ru and ru.isShadowMinion then
    -- love.graphics.setColor(0.5, 0.4, 0.7, 1.0 * (ca or 1))
    -- colorChanged = true
  end

  dx, dy, sx, sy, ox, oy = applyFacing(ru, quad, dx, dy, sx, sy, ox, oy)

  if _G.Render2 and _G.Render2.drawUnitOverdrivePre then
    _G.Render2.drawUnitOverdrivePre(ru, image, quad, dx, dy, rot, sx, sy, ox, oy)
  end

  local grade = ru and ru.grade or 'normal'
  local colors = GRADE_UNIT_COLORS[grade]

  -- Grade-based color swap disabled (removed per request)
  local sym = ru and (ru.sym or ru.symbol)
  local isSwappable = false

  local bf = battlefield or (ui and ui.battlefield)
  local suppressImprintTint = (bf and bf.classSelect) or (ui and ui._promotionSelect and ui._promotionSelect.active)
  local jd = bf and bf.judgement
  local tr = bf and bf.judgeTransition
  local trActive = tr and tr.active and (tr.progress or 0) > 0.3
  local strength = jd and jd.strength or 0
  local isJudgement = (jd and (jd.active or (strength > 0))) or trActive
  if bf and bf.gameOver then isJudgement = false end

  local isDescent = (not suppressImprintTint) and (ru and hasImprintId(ru, 'colossus_descent'))

  local poisonStrength = 0
  if ru and ru.poison and (ru.poison.dur or 0) > 0 then
    -- Base strength from stack count (e.g., 0.4 at 1 stack, caps at 1.0)
    local stacks = ru.poison.stacks or 1
    local baseI = math.min(1.0, 0.35 + (stacks - 1) * 0.15)
    -- Pulse it slowly to look "sick"
    local pulse = 0.85 + 0.15 * math.sin(love.timer.getTime() * 4.5)
    poisonStrength = baseI * pulse
  end

  local chillStrength = 0
  if ru and ru.chill and (ru.chill.dur or 0) > 0 then
    chillStrength = 1.0
  end

  local isGazerGazePalette = ru and ru._gazerGazeCasting == true
      and (ru.skin == 'Gazer' or ru.kind == 'Gazer' or ru.kind == '응시자' or ru.kind == '응시자 (Gazer)')
      and ru.anim and ru.anim.name == 'attack'

  if isGazerGazePalette then
    local sh = getGazerGazePaletteShader()
    love.graphics.setShader(sh)
    love.graphics.draw(image, quad, dx, dy, rot or 0, sx, sy, ox or 0, oy or 0)
    love.graphics.setShader()
  elseif isSwappable and colors then
    local sh = getUnitColorSwapShader()
    love.graphics.setShader(sh)

    -- Always swap #98D8F8 highlight when present
    sh:send('u_swapClothesH', true)
    sh:send('u_srcClothesH', { 0.596, 0.847, 0.973 }) -- #98d8f8
    sh:send('u_dstClothesH', colors.clothesH or colors.clothes)

    -- PrinceMan (D) has a cloak color swap; keep cloak swap only for D
    if sym == 'D' then
      if colors.cloakH then
        sh:send('u_swapCloak', true)
        sh:send('u_srcCloakH', { 0.816, 0.063, 0.000 }) -- #D01000
        sh:send('u_srcCloakC', { 0.565, 0.063, 0.000 }) -- #901000
        sh:send('u_dstCloakH', colors.cloakH)
        sh:send('u_dstCloakC', colors.cloak)
      else
        sh:send('u_swapCloak', false)
        local dummy = { 0, 0, 0 }
        sh:send('u_srcCloakH', dummy)
        sh:send('u_srcCloakC', dummy)
        sh:send('u_dstCloakH', dummy)
        sh:send('u_dstCloakC', dummy)
      end
    else
      sh:send('u_swapCloak', false)
      local dummy = { 0, 0, 0 }
      sh:send('u_srcCloakH', dummy)
      sh:send('u_srcCloakC', dummy)
      sh:send('u_dstCloakH', dummy)
      sh:send('u_dstCloakC', dummy)
    end

    sh:send('u_srcClothes', { 0.376, 0.596, 0.910 })
    sh:send('u_srcShadow', { 0.251, 0.345, 0.753 })
    sh:send('u_dstClothes', colors.clothes)
    sh:send('u_dstShadow', colors.shadow)

    -- Colossus Descent Skin Swap (Master only usually, or units with the imprint)
    if isDescent then
      sh:send('u_swapSkin', true)
      sh:send('u_srcSkinH', { 0.9725, 0.7529, 0.5647 }) -- #f8c090
      sh:send('u_srcSkinC', { 0.7843, 0.5333, 0.3137 }) -- #c88850
      sh:send('u_dstSkinH', { 0.5333, 0.5333, 0.5686 }) -- #888891
      sh:send('u_dstSkinC', { 0.4, 0.4, 0.4314 })       -- #66666e
    else
      sh:send('u_swapSkin', false)
      local d = { 0, 0, 0 }
      sh:send('u_srcSkinH', d)
      sh:send('u_srcSkinC', d)
      sh:send('u_dstSkinH', d)
      sh:send('u_dstSkinC', d)
    end

    if colors.ironHighlight then
      sh:send('u_swapIron', true)
      sh:send('u_srcIronH', { 0.710, 0.839, 0.871 }) -- #b5d6de
      sh:send('u_srcIronC', { 0.549, 0.678, 0.776 }) -- #8cadc6
      sh:send('u_srcIronS', { 0.353, 0.482, 0.580 }) -- #5a7b94
      sh:send('u_dstIronH', colors.ironHighlight)
      sh:send('u_dstIronC', colors.ironColor)
      sh:send('u_dstIronS', colors.ironShadow)
    else
      sh:send('u_swapIron', false)
      local dummy = { 0, 0, 0 }
      sh:send('u_srcIronH', dummy)
      sh:send('u_srcIronC', dummy)
      sh:send('u_srcIronS', dummy)
      sh:send('u_dstIronH', dummy)
      sh:send('u_dstIronC', dummy)
      sh:send('u_dstIronS', dummy)
    end

    sh:send('u_tolerance', 0.01)
    if sh:hasUniform('u_poisonStrength') then
      sh:send('u_poisonStrength', poisonStrength)
    end
    if sh:hasUniform('u_chillStrength') then
      sh:send('u_chillStrength', chillStrength)
    end
    if sh:hasUniform('u_grayscale') then
      local gray = 0
      local isTimeStopped = bf and (bf.timeStopT or 0) > 0
      if isTimeStopped then
        if not (ru and hasImprintId(ru, 'timeless')) then
          gray = 1.0
        end
      end
      sh:send('u_grayscale', gray)
    end
    if _G.Render2 and _G.Render2.applyTimeStopWaveUniforms then
      _G.Render2.applyTimeStopWaveUniforms(sh, bf and bf.area or nil, bf)
    end

    -- Handle Judgement Tint within the same shader
    if isJudgement then
      if strength <= 0 and trActive then
        local p = tr.progress or 0
        strength = (p - 0.3) / 0.7
      end
      if strength == nil or strength <= 0 then
        if jd then
          local u = math.max(0, math.min(1, (jd.t or 0) / math.max(0.0001, (jd.durIn or jd.durOut or 1))))
          strength = u * u * (3 - 2 * u)
        else
          strength = 0
        end
      end

      if strength and strength > 0.001 then
        sh:send('u_judgementActive', true)
        sh:send('u_strength', strength)
        sh:send('u_weight', weight or 0.55)
        sh:send('u_targetHue', 0.985)
        sh:send('u_hueBlend', 0.58)
        sh:send('u_satGain', 0.18)
        sh:send('u_highlightPreserve', 0.95)
        sh:send('u_greenGuard', 0.55)
        sh:send('u_redBias', 0.05)
        sh:send('u_fogColor', { 0.60, 0.09, 0.09 })
        sh:send('u_fogAmt', 0.36)
        sh:send('u_desat', 0.28)
      else
        sh:send('u_judgementActive', false)
      end
    else
      sh:send('u_judgementActive', false)
    end

    love.graphics.draw(image, quad, dx, dy, rot or 0, sx, sy, ox or 0, oy or 0)
    love.graphics.setShader()
    if _G.__slotDrawVoltSawCharge then
      _G.__slotDrawVoltSawCharge(ru, image, quad, dx, dy, sx, sy, ox, oy)
    end
  else
    -- Fallback to standard drawing
    local gray = 0
    local isTimeStopped = bf and (bf.timeStopT or 0) > 0
    if isTimeStopped then
      if not (ru and hasImprintId(ru, 'timeless')) then
        gray = 1.0
      end
    end
    drawJudgementTinted(image, quad, dx, dy, sx, sy, rot, weight, bf, ox, oy, poisonStrength, chillStrength, gray)
  end

  if _G.Render2 and _G.Render2.drawUnitOverdrivePost then
    _G.Render2.drawUnitOverdrivePost(ru, image, quad, dx, dy, rot, sx, sy, ox, oy)
  end

  -- Restore original color if changed (Shadow Clone support)
  if colorChanged then
    love.graphics.setColor(cr, cg, cb, ca)
  end
end

-- Helper function: Draw Game Over screen (extracted to reduce drawBattlefield size)
function M.drawGameOverScreen(ui, area, battlefield, assets)
  if not battlefield.gameOver then return end
  local isClear = battlefield.gameClear == true

  -- Determine screen center based on virtual resolution if available, otherwise current canvas/window
  local vw, vh
  if ui and ui.virtual then
    vw, vh = ui.virtual.W, ui.virtual.H
  else
    vw, vh = love.graphics.getDimensions()
  end

  -- Fade in background dim
  local t = battlefield.gameOverT or 0
  -- Match Pause Menu dimming (0.65 alpha)
  local alpha = math.min(0.65, t * 2.0)
  love.graphics.setColor(0, 0, 0, alpha)
  love.graphics.rectangle('fill', 0, 0, vw, vh)

  -- Window Animation (Slide up + Fade in)
  local winAlpha = math.min(1, math.max(0, (t - 0.2) * 2.0))
  if winAlpha > 0 then
    love.graphics.setColor(1, 1, 1, winAlpha)
    local bg = ((not isClear) and assets.ui.gameOverDefeatScreen) or assets.ui.gameOverScreen
    if bg then
      local bw, bh = bg:getDimensions()
      -- Use scale=1 because we are drawing in a transformed context (virtual coords)
      local scale = 1

      -- Center on Virtual Screen
      local cx, cy = vw / 2, vh / 2

      -- Slide up effect
      local yOffset = math.floor((1 - winAlpha) * 50)
      local globalYOff = (ui.gameOver and ui.gameOver.windowOffsetY or 0)
      local drawX = math.floor(cx - bw / 2)
      local drawY = math.floor(cy - bh / 2 + yOffset + globalYOff)

      love.graphics.setColor(1, 1, 1, winAlpha)
      love.graphics.draw(bg, drawX, drawY, 0, scale, scale)

      -- Text Layout
      local contentW = bw
      local centerX = drawX + contentW / 2

      -- Text Scales - Match Main Menu style (1.1x relative to base)
      local titleScale = 2.0
      local waveScale = 1.3
      local bodyScale = 1.1

      -- Animation Timings
      local tTitle = 0.5
      local tWave = 1.2
      local tTime = 1.9
      local tUnit = 2.6
      local tReward = 3.3
      local tBtn1 = 4.0
      local tBtn2 = 4.2
      local tBtn3 = 4.4

      -- Impact Animation Helper
      -- Returns: alpha, scaleMultiplier
      local function getImpact(startTime)
        local dt = t - startTime
        if dt < 0 then return 0, 1 end

        -- Instant alpha
        local alpha = winAlpha

        -- Scale punch: Starts big (1.5x), slams down to 1.0x quickly
        local s = 1.0
        if dt < 0.2 then
          -- Exponential decay from 1.5 to 1.0
          s = 1.0 + 0.5 * math.exp(-15 * dt)
        end

        return alpha, s
      end

      -- Helper for sequential fade in (for buttons)
      local function getAlpha(startTime)
        return math.min(1, math.max(0, (t - startTime) * 2.0)) * winAlpha
      end

      -- Helper to center vertically based on scale
      local function getCenterOffset(font, baseScale, curScale)
        local h = font:getHeight()
        return (h * baseScale - h * curScale) / 2
      end

      -- Title: "패배" (Defeat) - Red, Big, Centered
      -- Static display (no impact animation), fades in with window
      local aTitle = winAlpha
      if aTitle > 0 then
        love.graphics.setFont(ui.fontGameOver)
        local currentLang = _G.currentGameLang or 'ko'
        local title = isClear and lang.getText('victory_title', currentLang) or lang.getText('defeat_title', currentLang)
        local titleY = drawY + (ui.gameOver and ui.gameOver.titleY or 30)
        local curScale = titleScale
        local yOff = 0 -- No scale difference

        -- Background Effect (Dark center, transparent edges)
        local fontH = ui.fontGameOver:getHeight() * curScale
        local bgH = fontH + 20
        local bgY = titleY + yOff + (fontH - bgH) / 2 + 2.5

        -- Calculate width relative to the background image (gamendscreen.png)
        -- contentW is the width of the background image (bw)
        -- Make it slightly narrower than the background image (e.g., 80% width)
        local titleCenterX = drawX + (ui.gameOver and ui.gameOver.titleCenterX or contentW * 0.5)
        local bgW = contentW * 0.2
        local cx = titleCenterX

        -- Draw Gradient Background (Mesh)
        -- Left (Transparent) -> Center (Dark) -> Right (Transparent)
        local r, g, b = 0, 0, 0
        local centerAlpha = 0.8 * aTitle
        local mesh = love.graphics.newMesh({
          { cx - bgW / 2, bgY,       0, 0, r, g, b, 0 },
          { cx - bgW / 2, bgY + bgH, 0, 0, r, g, b, 0 },
          { cx,           bgY,       0, 0, r, g, b, centerAlpha },
          { cx,           bgY + bgH, 0, 0, r, g, b, centerAlpha },
          { cx + bgW / 2, bgY,       0, 0, r, g, b, 0 },
          { cx + bgW / 2, bgY + bgH, 0, 0, r, g, b, 0 }
        }, "strip", "static")
        love.graphics.draw(mesh)

        -- Draw Top/Bottom Bars (Fading out)
        local barColor = { 98 / 255, 85 / 255, 101 / 255 } -- #625565
        local br, bg, bb = unpack(barColor)
        local barAlpha = 1.0 * aTitle
        local barH = 1

        -- Top Bar
        local topMesh = love.graphics.newMesh({
          { cx - bgW / 2, bgY,        0, 0, br, bg, bb, 0 },
          { cx - bgW / 2, bgY + barH, 0, 0, br, bg, bb, 0 },
          { cx,           bgY,        0, 0, br, bg, bb, barAlpha },
          { cx,           bgY + barH, 0, 0, br, bg, bb, barAlpha },
          { cx + bgW / 2, bgY,        0, 0, br, bg, bb, 0 },
          { cx + bgW / 2, bgY + barH, 0, 0, br, bg, bb, 0 }
        }, "strip", "static")
        love.graphics.draw(topMesh)

        -- Bottom Bar
        local botMesh = love.graphics.newMesh({
          { cx - bgW / 2, bgY + bgH - barH, 0, 0, br, bg, bb, 0 },
          { cx - bgW / 2, bgY + bgH,        0, 0, br, bg, bb, 0 },
          { cx,           bgY + bgH - barH, 0, 0, br, bg, bb, barAlpha },
          { cx,           bgY + bgH,        0, 0, br, bg, bb, barAlpha },
          { cx + bgW / 2, bgY + bgH - barH, 0, 0, br, bg, bb, 0 },
          { cx + bgW / 2, bgY + bgH,        0, 0, br, bg, bb, 0 }
        }, "strip", "static")
        love.graphics.draw(botMesh)

        -- Main Text
        if isClear then
          love.graphics.setColor(0.48, 0.82, 0.56, aTitle)
        else
          love.graphics.setColor(0.8, 0.4, 0.45, aTitle)
        end
        local titleW = ui.fontGameOver:getWidth(title) * curScale
        love.graphics.print(title, math.floor(titleCenterX - titleW / 2 + 0.5), math.floor(titleY + yOff + 0.5), 0,
          curScale, curScale)
      end

      -- Stats Area (Split Layout)
      -- Use explicit Y positions from config
      local waveY = drawY + (ui.gameOver and ui.gameOver.waveY or 140)
      local playTimeLabelY = drawY + (ui.gameOver and ui.gameOver.playTimeLabelY or 190)
      local playTimeValueY = drawY + (ui.gameOver and ui.gameOver.playTimeValueY or 210)
      local bestUnitLabelY = drawY + (ui.gameOver and ui.gameOver.bestUnitLabelY or 140)
      local sharedInfoY = drawY + (ui.gameOver and ui.gameOver.sharedInfoY or 240)
      local unitNameY = drawY + (ui.gameOver and ui.gameOver.unitNameY or 240)

      -- Define columns relative to center
      local leftColRatio = (ui.gameOver and ui.gameOver.leftColRatio or 0.25)
      local rightColRatio = (ui.gameOver and ui.gameOver.rightColRatio or 0.75)
      local leftColCenterX = drawX + contentW * leftColRatio
      local rightColCenterX = drawX + contentW * rightColRatio

      -- Helper to draw centered text at x, y
      local function drawCenteredText(text, x, y, color, alpha, scale)
        love.graphics.setColor(color[1], color[2], color[3], alpha)
        local w = ui.fontGameOver:getWidth(text) * scale
        love.graphics.print(text, math.floor(x - w / 2), math.floor(y), 0, scale, scale)
      end

      -- Wave (Left Column, Top)
      local aWave, sWave = getImpact(tWave)
      if aWave > 0 then
        local waveId = battlefield.wave and battlefield.wave.id or 0
        local waveStr = string.format("Wave %d", waveId)
        local curScale = waveScale * sWave
        local yOff = getCenterOffset(ui.fontGameOver, waveScale, curScale)
        drawCenteredText(waveStr, leftColCenterX, waveY + yOff, { 0.8, 0.8, 0.8 }, aWave, curScale)
      end

      -- Play Time (Left Column, Below Wave)
      local timeStr = string.format("%02d:%02d", math.floor((ui.sessionPlayTimeSec or 0) / 60),
        math.floor((ui.sessionPlayTimeSec or 0) % 60))
      local aTime, sTime = getImpact(tTime)
      if aTime > 0 then
        local curScale = bodyScale * sTime
        local yOff = getCenterOffset(ui.fontGameOver, bodyScale, curScale)

        drawCenteredText(lang.getText('play_time_label', _G.currentGameLang or 'ko'), leftColCenterX,
          playTimeLabelY + yOff, { 0.7, 0.7, 0.7 }, aTime, curScale)
        drawCenteredText(timeStr, leftColCenterX, playTimeValueY + yOff, { 1, 1, 1 }, aTime, curScale)
      end

      -- Best Unit (Right Column)
      local bestUnit = nil
      local maxPWR = -1
      for _, u in ipairs(battlefield.rosterUnits or {}) do
        local hp = u.stats and u.stats.hp or 0
        local atk = u.stats and u.stats.atk or 0
        local aspd = u.stats and u.stats.aspd or 0
        local pwr = Power.powerSimple(hp, atk, aspd)
        if pwr > maxPWR then
          maxPWR = pwr
          bestUnit = u
        end
      end

      local unitStr = "-"
      local unitColor = { 1, 1, 1, 1 }
      local unitAsset = nil

      local function getBestUnitNameColor(u)
        if not u then return { 1, 1, 1, 1 } end
        local grade = u.grade
        local isPrism = (u.jackpot5th == true) or (grade == 'prism')
        if isPrism then
          local cfg = (ui and ui.battle and (ui.battle.jackpotFoil or ui.battle.jackpotRainbow)) or {}
          local cycleSec = (cfg.cycleSec or 4.0)
          local tt = getPhasedSweepTime(love.timer.getTime(), u, cycleSec)
          local phase = (tt / cycleSec) * 2 * math.pi
          local pr = 0.70 + 0.30 * math.sin(phase + 0.0)
          local pg = 0.65 + 0.35 * math.sin(phase + 2.1)
          local pb = 0.75 + 0.25 * math.sin(phase + 4.2)
          return { clamp(pr, 0, 1), clamp(pg, 0, 1), clamp(pb, 0, 1), 1 }
        end
        if grade == 'advanced' then
          return { 0.52, 0.88, 0.62, 1 }
        elseif grade == 'rare' then
          return { 0.44, 0.68, 0.96, 1 }
        elseif grade == 'legendary' then
          return { 0.99, 0.80, 0.22, 1 }
        end
        return { 1, 1, 1, 1 }
      end

      if bestUnit then
        local dName = bestUnit.subclassName
        local _currentLang = _G.currentGameLang or 'ko'

        -- If subclassName is missing, try to derive from subclass ID or Rank
        if not dName or dName == "?" or dName == "" then
          local sym = bestUnit.sym
          local rank = tonumber(bestUnit.rank or 1) or 1
          local sub = bestUnit.subclass

          if sym == 'W' then
            if rank == 1 and bestUnit.grade == 'legendary' then
              dName = '해골 투사'
            elseif rank == 1 and bestUnit.grade == 'rare' then
              dName = '투사'
            elseif rank == 1 and bestUnit.grade == 'advanced' then
              dName = '철퇴병'
            elseif rank >= 3 then
              dName = "기사"
            elseif rank >= 2 then
              dName = "병사"
            else
              dName = "전사"
            end
          elseif sym == 'A' then
            if rank >= 3 then dName = "명궁" elseif rank >= 2 then dName = "석궁수" else dName = "궁수" end
          elseif sym == 'S' then
            if rank >= 3 then dName = "근위병" elseif rank >= 2 then dName = "창위병" else dName = "창병" end
          elseif sym == 'M' then
            if rank >= 3 then dName = "대마법사" elseif rank >= 2 then dName = "주술사"
            elseif rank == 1 and bestUnit.grade == 'advanced' then dName = '마도사'
            else dName = "마법사" end
          elseif sym == 'H' then
            if rank == 1 and bestUnit.grade == 'advanced' then
              dName = '철기병'
            elseif rank >= 3 then dName = "중기병" elseif rank >= 2 then dName = "돌격병" else dName = "기병" end
          elseif sym == 'D' then
            if sub == '엔트' then
              dName = '엔트'
            elseif sub == '빅터' then
              dName = '빅터'
            elseif sub == '엔트로드' then
              dName = '엔트로드'
            elseif sub == '프랑켄슈타인' then
              dName = '프랑켄슈타인'
            elseif sub == '드루이드' then
              dName = '드루이드'
            elseif rank >= 2 then dName = "황제"
            elseif rank == 1 and bestUnit.grade == 'advanced' then dName = '드루이드'
            else dName = "결투사" end
          else
            dName = "유닛"
          end
        end

        -- Translate name for current language
        dName = lang.translateUnitName(dName, _currentLang)

        -- Removed rank string as requested
        unitStr = dName

        -- Unit name color: reflect grade
        unitColor = getBestUnitNameColor(bestUnit)

        -- Use the actual unit sprite asset
        -- Prioritize explicit subclass keys if available
        if assets and assets.units then
          if bestUnit.subclassKey and assets.units[bestUnit.subclassKey] then
            unitAsset = assets.units[bestUnit.subclassKey]
          elseif bestUnit.subclassName and assets.units[bestUnit.subclassName] then
            unitAsset = assets.units[bestUnit.subclassName]
          elseif bestUnit.subclass and assets.units[bestUnit.subclass] then
            unitAsset = assets.units[bestUnit.subclass]
          end
        end

        if not unitAsset then
          if bestUnit.sym == 'D' and tonumber(bestUnit.rank or 1) == 1 and assets and assets.units then
            if bestUnit.grade == 'advanced' and assets.units['드루이드'] then
              unitAsset = assets.units['드루이드']
            end
          end
        end

        if not unitAsset then
          if bestUnit.sym == 'H' and tonumber(bestUnit.rank or 1) == 1 and assets and assets.units then
            if bestUnit.grade == 'advanced' and assets.units['철기병'] then
              unitAsset = assets.units['철기병']
            end
          end
        end

        if not unitAsset then
          if bestUnit.sym == 'W' and tonumber(bestUnit.rank or 1) == 1 and assets and assets.units then
            if bestUnit.grade == 'legendary' and assets.units['해골 투사'] then
              unitAsset = assets.units['해골 투사']
            elseif bestUnit.grade == 'rare' and assets.units['투사'] then
              unitAsset = assets.units['투사']
            elseif bestUnit.grade == 'advanced' and assets.units['철퇴병'] then
              unitAsset = assets.units['철퇴병']
            end
          end
        end

        if not unitAsset then
          unitAsset = getUnitForSymbol(assets, bestUnit.sym, bestUnit.rank, bestUnit.subclass, bestUnit.grade)
        end
      end

      local aUnit, sUnit = getImpact(tUnit)

      -- Custom draw for Best Unit to include large sprite
      if aUnit > 0 then
        local curScale = bodyScale * sUnit
        local yOff = getCenterOffset(ui.fontGameOver, bodyScale, curScale)
        -- Label "최고 유닛"
        drawCenteredText(lang.translateUnitName('최고 유닛', _G.currentGameLang or 'ko'), rightColCenterX,
          bestUnitLabelY + yOff, { 1.0, 0.85, 0.4 }, aUnit, curScale)

        -- Sprite (Large, AAA style)
        local drawnSprite = false
        if unitAsset and unitAsset.image then
          local spriteScale = 2.15 * sUnit -- 2.15x scale (Pixel Perfect)
          local sx, sy = spriteScale, spriteScale

          -- Get idle animation frame
          local animDef = unitAsset.animations and unitAsset.animations.idle or { frames = 1, speed = 0.15 }
          local quad = nil

          local frames = animDef.frames or 1
          local speed = animDef.speed or 0.15
          local tnow = love.timer.getTime()
          local frame = 1
          if frames and frames > 1 and speed and speed > 0 then
            frame = 1 + (math.floor(tnow / speed) % frames)
          end

          quad = unitAsset.quads['idle'] and unitAsset.quads['idle'][frame] or
              (unitAsset.quads['idle'] and unitAsset.quads['idle'][1])

          if quad then
            drawnSprite = true
            -- Draw sprite centered at rightColCenterX
            -- Position sprite so it sits above the unitNameY line
            local isRiceGO = bestUnit and
                (bestUnit.subclass == '라이스' or bestUnit.subclassName == '라이스' or bestUnit.subclassKey == '라이스')
            local spriteW = unitAsset.frameW * sx
            local spriteH = unitAsset.frameH * sy
            local spriteX = math.floor(rightColCenterX - spriteW / 2 + (ui.gameOver and ui.gameOver.spriteOffsetX or 0))
            -- Base Y is unitNameY (where text is). Sprite should be above it.
            local spriteY = math.floor(unitNameY - spriteH + (ui.gameOver and ui.gameOver.spriteOffsetY or -10))
            if isRiceGO then
              local riceOff = getStableBoundsCenterOffsetX(unitAsset, math.abs(sx))
              local offX = select(1, getRiceSpriteOffset(math.abs(sx)))
              spriteX = spriteX - riceOff + offX
              local footBaseY = unitNameY + (ui.gameOver and ui.gameOver.spriteOffsetY or -10)
              local footOff = getStableBoundsFootOffsetY(unitAsset, sy)
              if footOff then
                spriteY = math.floor(footBaseY - footOff + 0.5)
              end
            end

            -- Foot Shadow (Battlefield Style)
            local shadowCfg = (ui.battle and ui.battle.shadow) or {}
            local footprint = unitAsset.frameW or 16
            if unitAsset.shadowBaseWidth then
              footprint = unitAsset.shadowBaseWidth
            elseif unitAsset.bounds and unitAsset.bounds.idle and unitAsset.bounds.idle[1] and unitAsset.bounds.idle[1].w then
              footprint = unitAsset.bounds.idle[1].w
            end

            local widthMul = shadowCfg.widthMul or 0.75
            if unitAsset.shadowScale then widthMul = widthMul * unitAsset.shadowScale end
            local sW = math.floor(footprint * widthMul + 0.5)

            -- Apply min/max width constraints
            if shadowCfg.minWidthPx then sW = math.max(sW, shadowCfg.minWidthPx) end
            if shadowCfg.maxWidthPx and shadowCfg.maxWidthPx > 0 then sW = math.min(sW, shadowCfg.maxWidthPx) end

            -- Ensure odd width for better centering
            if sW % 2 == 0 then
              if (not shadowCfg.maxWidthPx or sW + 1 <= shadowCfg.maxWidthPx) then
                sW = sW + 1
              else
                sW = math.max(1,
                  sW - 1)
              end
            end
            if sW < 1 then sW = 1 end

            local heightRatio = shadowCfg.heightRatio or 0.4
            local sH = math.floor(sW * heightRatio + 0.5)

            -- Apply min/max height constraints
            if shadowCfg.minHeightPx then sH = math.max(sH, shadowCfg.minHeightPx) end
            if shadowCfg.maxHeightPx and shadowCfg.maxHeightPx > 0 then sH = math.min(sH, shadowCfg.maxHeightPx) end

            if sH % 2 == 0 then
              if (not shadowCfg.maxHeightPx or sH + 1 <= shadowCfg.maxHeightPx) then
                sH = sH + 1
              else
                sH = math.max(1,
                  sH - 1)
              end
            end
            if sH < 1 then sH = 1 end

            -- Allow unit override
            if bestUnit.shadow then
              sW = bestUnit.shadow.w or sW
              sH = bestUnit.shadow.h or sH
            end

            local cx = spriteX + (unitAsset.frameW * sx) / 2
            local cy = spriteY + (unitAsset.frameH * sy)

            -- Apply Y offset from config (crucial for visibility)
            local yOff = shadowCfg.yOffsetPx or 0
            cy = cy + yOff

            -- For Rice: use battlefield-equivalent shadow scale and size
            if isRiceGO then
              local frameH = unitAsset.frameH or 32
              local bfScale
              if ui.battle and ui.battle.allySize32 and ui.battle.allySize32 > 0 then
                local basePx = 32
                local aSize = math.max(basePx, math.floor(ui.battle.allySize32 / basePx) * basePx)
                bfScale = math.max(1, math.floor(aSize / frameH + 0.5))
              else
                local basePx = 32
                local battlePad = math.floor(10 * ui.scale)
                local battleGW = area.w - battlePad * 2
                local battleGH = area.h - battlePad * 2 - math.floor(22 * ui.scale)
                local targetA = math.floor(math.min(battleGW, battleGH) * 0.12 * (ui.battle and ui.battle.unitScale or 1))
                local aMul = math.max(1, math.ceil(targetA / basePx))
                local aSize = basePx * aMul
                bfScale = math.max(1, math.floor(aSize / frameH + 0.5))
              end
              local strength = shadowCfg.strength or 0.9
              local power = unitAsset.shadowPower or (shadowCfg.powerDefault or 2.0)
              local shadowCX = math.floor(rightColCenterX + (ui.gameOver and ui.gameOver.spriteOffsetX or 0) + 0.5)
              local footBaseY = unitNameY + (ui.gameOver and ui.gameOver.spriteOffsetY or -10)
              local footOffShadow = getStableBoundsFootOffsetY(unitAsset, bfScale)
              local shadowBottomY = cy
              if footOffShadow then
                shadowBottomY = math.floor(footBaseY + ((frameH * bfScale) - footOffShadow) + 0.5) + yOff
              end
              Shadow.draw(shadowCX, shadowBottomY, sW, sH, bfScale, aUnit * strength, nil, power)
            else
              -- Draw using Shadow module (matches battlefield rendering)
              local strength = shadowCfg.strength or 0.9
              Shadow.draw(cx, cy, sW, sH, sx, aUnit * strength, nil, unitAsset.shadowPower)
            end

            love.graphics.setColor(1, 1, 1, aUnit)
            -- Grade VFX (match battlefield/roster rendering)
            drawGradeSilhouetteGlow(ui, bestUnit, unitAsset.image, quad, spriteX, spriteY, sx, sy)
            drawUnitWithGradeColor(ui, bestUnit, unitAsset.image, quad, spriteX, spriteY, sx, sy, 0, nil, battlefield)
            drawGradeSpriteGlaze(ui, bestUnit, unitAsset.image, quad, spriteX, spriteY, sx, sy)
            drawLegendarySpriteEffects(ui, bestUnit, unitAsset.image, quad, spriteX, spriteY, sx, sy)

            -- Store sprite hit rect so main.lua can show tooltip on hover
            ui._gameOverBestUnitRect = { x = spriteX, y = spriteY, w = unitAsset.frameW * sx, h = unitAsset.frameH * sy, unit =
            bestUnit, imageData = unitAsset.imageData, quad = quad, sx = sx, sy = sy }

            -- Draw Name Text at unitNameY
            drawCenteredText(unitStr, rightColCenterX, unitNameY + yOff, unitColor, aUnit, curScale)

            -- Prism foil overlay (draw last)
            if bestUnit and ((bestUnit.jackpot5th == true) or (bestUnit.grade == 'prism')) then
              local sh = getPrismFoilShader()
              if sh then
                local cfg = (ui and ui.battle and (ui.battle.jackpotFoil or ui.battle.jackpotRainbow)) or {}
                local alpha = (cfg.alpha ~= nil) and cfg.alpha or 0.32

                love.graphics.setShader(sh)
                local ang = ((cfg.angleDeg or 20) * math.pi / 180)
                local dirx, diry = math.cos(ang), math.sin(ang)

                local cycleSec = (cfg.cycleSec or 4.0)
                sh:send('u_time', getPhasedSweepTime(love.timer.getTime(), bestUnit, cycleSec))
                sh:send('u_alpha', alpha * aUnit) -- Apply fade-in alpha
                sh:send('u_dir', { dirx, diry })
                sh:send('u_cycle', cycleSec)
                sh:send('u_scale', (cfg.scale or 2.5))

                local grain = cfg.grain or {}
                local film = cfg.film or {}
                sh:send('u_grainScale', (grain.scale or 3.0))
                sh:send('u_grainAmp', (grain.amp or 0.20))
                sh:send('u_filmFreq', (film.freq or 2.0))
                sh:send('u_filmAmp', (film.amp or 0.25))
                sh:send('u_specular', (cfg.specular or 0.35))
                sh:send('u_fresnelPow', (cfg.fresnelPow or 2.5))
                sh:send('u_colorGain', (cfg.colorGain or 1.0))
                sh:send('u_saturation', (cfg.saturation or 1.0))
                sh:send('u_mixBP', (cfg.mixBP or 0.55))

                -- Calculate UVs for the quad
                local qx, qy, qw, qh = quad:getViewport()
                local iw, ih = unitAsset.image:getWidth(), unitAsset.image:getHeight()
                local minU = (iw > 0) and (qx / iw) or 0
                local minV = (ih > 0) and (qy / ih) or 0
                local sizeU = (iw > 0) and (qw / iw) or 0
                local sizeV = (ih > 0) and (qh / ih) or 0
                sh:send('u_frameUV', { minU, minV, sizeU, sizeV })

                love.graphics.setColor(1, 1, 1, aUnit)
                local oldBlend = love.graphics.getBlendMode()
                love.graphics.setBlendMode('add', 'alphamultiply')
                love.graphics.draw(unitAsset.image, quad, spriteX, spriteY, 0, sx, sy)
                love.graphics.setBlendMode(oldBlend)
                love.graphics.setShader()
              end
            end
          end
        end

        if not drawnSprite then
          -- Value (Left Aligned) - Fallback
          drawCenteredText(unitStr, rightColCenterX, unitNameY + yOff, unitColor, aUnit, curScale)
        end
      end

      -- Rewards (Left Column, Below Play Time)
      local aReward, sReward = getImpact(tReward)
      if aReward > 0 then
        -- Show the exact amount actually earned from 5-wave gate rewards during this run.
        local finalReward = math.max(0, math.floor(tonumber(battlefield.originiteEarnedThisRun) or 0))

        -- Counting Animation (1.0s duration)
        local countDur = 1.0
        local countT = math.max(0, t - tReward)
        local progress = math.min(1, countT / countDur)
        -- Ease out quart
        progress = 1 - math.pow(1 - progress, 4)

        local currentReward = math.floor(finalReward * progress)
        local plusStr = "+"
        local numStr = tostring(currentReward)

        -- Custom draw for Rewards to include Icon
        -- Use sharedInfoY to align with Unit Name
        local y = sharedInfoY
        local curScale = bodyScale * sReward

        -- Value with Icon (No Label)
        -- Icon: Originite (1.5x scale like Main Menu)
        local icon = assets.ui.originiteIcon
        local iconScale = 1.5 * sReward -- Apply impact scale to icon too
        local iconW = (icon and icon:getWidth() * iconScale) or 0

        -- Calculate widths for centering
        local plusW = ui.fontGameOver:getWidth(plusStr) * curScale
        local numW = ui.fontGameOver:getWidth(numStr) * curScale
        local gap = 1 * sReward -- Slight gap (scaled)
        local valW = plusW + gap + numW

        -- Center the whole block (Icon + Text) at leftColCenterX
        local totalW = iconW + 5 + valW
        local blockX = math.floor(leftColCenterX - totalW / 2 + (ui.gameOver and ui.gameOver.rewardBlockOffsetX or 0))

        if icon then
          love.graphics.setColor(1, 1, 1, aReward)
          local iconX = math.floor(blockX + (ui.gameOver and ui.gameOver.rewardIconOffsetX or 0))
          local iconY = math.floor(y - 4 + (ui.gameOver and ui.gameOver.rewardIconOffsetY or 0))
          love.graphics.draw(icon, iconX, iconY, 0, iconScale, iconScale)
        end

        love.graphics.setColor(1, 1, 1, aReward)
        -- Draw "+"
        love.graphics.print(plusStr, math.floor(blockX + iconW + 5), math.floor(y), 0, curScale, curScale)
        -- Draw Number with gap
        love.graphics.print(numStr, math.floor(blockX + iconW + 5 + plusW + gap), math.floor(y), 0, curScale, curScale)
      end

      -- Buttons
      -- Assuming buttons are roughly centered at the bottom
      local btnY = drawY + bh + (ui.gameOver and ui.gameOver.buttonYOffset or -70)
      local btnW = 0
      local btnH = 0
      if assets.ui.gameOverAgainButton then
        btnW = assets.ui.gameOverAgainButton:getWidth()
        btnH = assets.ui.gameOverAgainButton:getHeight()
      elseif assets.ui.replayButton then
        btnW = assets.ui.replayButton:getWidth()
        btnH = assets.ui.replayButton:getHeight()
      end
      local btnGap = (ui.gameOver and ui.gameOver.buttonGap) or 20

      local btn1X = centerX - btnW * 1.5 - btnGap
      local btn2X = centerX - btnW / 2
      local btn3X = centerX + btnW / 2 + btnGap
      if isClear then
        local clearShiftX = (ui.gameOver and ui.gameOver.clearButtonShiftX) or 0
        btn2X = centerX - btnW - btnGap / 2 + clearShiftX
        btn3X = centerX + btnGap / 2 + clearShiftX
      end

      -- Store button rects for input handling (Virtual Coordinates)
      -- Only enable input if fully visible (or mostly visible)
      if t > tBtn1 then
        ui.gameOverButtons = {
          replay = (not isClear) and { x = btn1X, y = btnY, w = btnW, h = btnH } or nil,
          upgrade = { x = btn2X, y = btnY, w = btnW, h = btnH },
          main = { x = btn3X, y = btnY, w = btnW, h = btnH }
        }
      else
        ui.gameOverButtons = nil
      end

      -- Draw Buttons (check hover)
      local mx, my = love.mouse.getPosition()
      local function isHover(r)
        return r and mx >= r.x and mx < r.x + r.w and my >= r.y and my < r.y + r.h
      end

      local r1 = ui.gameOverButtons and ui.gameOverButtons.replay
      local r2 = ui.gameOverButtons and ui.gameOverButtons.upgrade
      local r3 = ui.gameOverButtons and ui.gameOverButtons.main

      -- Replay Button
      local aBtn1 = getAlpha(tBtn1)
      if (not isClear) and aBtn1 > 0 then
        love.graphics.setColor(1, 1, 1, aBtn1)
        local s = scale
        if ui.gameOverButtonState and ui.gameOverButtonState.replay then
          s = scale * (ui.gameOverButtonState.replay.scale or 1.0)
        end

        -- Draw from center to support scaling
        local cx = btn1X + btnW / 2
        local cy = btnY + btnH / 2

        if assets.ui.gameOverAgainButton then
          -- No tint on hover, scale handles it. But keep tint if desired? Main menu doesn't tint, just scales.
          -- Removing tint to match main menu style, relying on scale.
          love.graphics.draw(assets.ui.gameOverAgainButton, cx, cy, 0, s, s, btnW / 2, btnH / 2)
        elseif isHover(r1) and assets.ui.replayButtonDark then
          love.graphics.draw(assets.ui.replayButtonDark, cx, cy, 0, s, s, btnW / 2, btnH / 2)
        elseif assets.ui.replayButton then
          love.graphics.draw(assets.ui.replayButton, cx, cy, 0, s, s, btnW / 2, btnH / 2)
        end
      end

      -- Upgrade Button
      local aBtn2 = getAlpha(tBtn2)
      if aBtn2 > 0 then
        love.graphics.setColor(1, 1, 1, aBtn2)
        local s = scale
        if ui.gameOverButtonState and ui.gameOverButtonState.upgrade then
          s = scale * (ui.gameOverButtonState.upgrade.scale or 1.0)
        end

        local cx = btn2X + btnW / 2
        local cy = btnY + btnH / 2

        if assets.ui.gameOverUpgradeButton then
          love.graphics.draw(assets.ui.gameOverUpgradeButton, cx, cy, 0, s, s, btnW / 2, btnH / 2)
        end
      end

      -- Main Menu Button
      local aBtn3 = getAlpha(tBtn3)
      if aBtn3 > 0 then
        love.graphics.setColor(1, 1, 1, aBtn3)
        local s = scale
        if ui.gameOverButtonState and ui.gameOverButtonState.main then
          s = scale * (ui.gameOverButtonState.main.scale or 1.0)
        end

        local cx = btn3X + btnW / 2
        local cy = btnY + btnH / 2

        if assets.ui.gameOverNextButton then
          love.graphics.draw(assets.ui.gameOverNextButton, cx, cy, 0, s, s, btnW / 2, btnH / 2)
        elseif isHover(r3) and assets.ui.toMainMenuButtonDark then
          love.graphics.draw(assets.ui.toMainMenuButtonDark, cx, cy, 0, s, s, btnW / 2, btnH / 2)
        elseif assets.ui.toMainMenuButton then
          love.graphics.draw(assets.ui.toMainMenuButton, cx, cy, 0, s, s, btnW / 2, btnH / 2)
        end
      end
    end
  end
  love.graphics.setColor(1, 1, 1, 1)
end

-- Helper function: Draw sandbox control buttons (extracted to reduce drawBattlefield size)
local function drawSandboxControls(ui, area, battlefield)
  local padX = math.floor(10 * ui.scale)
  local padY = math.floor(6 * ui.scale)
  local isSandbox = (battlefield and battlefield.sandboxMode == true)
  local disabled = (battlefield and battlefield.mode == 'battle')
  if not isSandbox then return end

  local btnW = math.floor(70 * ui.scale)
  local btnH = math.floor(22 * ui.scale)
  local btnGap = math.floor(6 * ui.scale)
  local topY = area.y - btnH - padY
  local row2Y = topY
  local row1Y = row2Y - btnH - btnGap
  local startX = area.x + padX

  local function drawSandboxBtn(x, y, label, color)
    love.graphics.setColor(color[1], color[2], color[3], 0.90)
    love.graphics.rectangle('fill', x, y, btnW, btnH, 4, 4)
    love.graphics.setColor(1, 1, 1, 0.90)
    love.graphics.setLineWidth(1)
    love.graphics.rectangle('line', x, y, btnW, btnH, 4, 4)
    love.graphics.setColor(1, 1, 1, 1)
    local ltw = ui.font:getWidth(label)
    local lx = math.floor(x + (btnW - ltw) / 2 + 0.5)
    local ly = math.floor(y + (btnH - ui.font:getHeight()) / 2 + 0.5)
    love.graphics.print(label, lx, ly)
  end

  if not disabled then
    drawSandboxBtn(startX, row1Y, 'W +1', { 0.85, 0.45, 0.45 })
    drawSandboxBtn(startX + btnW + btnGap, row1Y, 'A +1', { 0.45, 0.75, 0.45 })
    drawSandboxBtn(startX + (btnW + btnGap) * 2, row1Y, 'S +1', { 0.45, 0.55, 0.85 })
    drawSandboxBtn(startX + (btnW + btnGap) * 3, row1Y, 'M +1', { 0.75, 0.55, 0.95 })
    drawSandboxBtn(startX, row2Y, 'H +1', { 0.85, 0.65, 0.45 })
    drawSandboxBtn(startX + (btnW + btnGap) * 2, row2Y, 'D +1', { 0.65, 0.45, 0.85 })
    drawSandboxBtn(startX + (btnW + btnGap) * 3, row2Y, 'R Reset', { 0.55, 0.55, 0.60 })
  end

  local waveX = startX + (btnW + btnGap) * 4 + btnGap

  -- Always-visible Sandbox quick controls anchored inside battlefield (top-right)
  do
    local rightX = area.x + area.w - padX
    local topYIn = area.y + padY
    local qBtnW = btnW
    local qBtnH = btnH
    local qGap = btnGap
    local qMsgX = rightX - qBtnW
    local qSpdX = qMsgX - (qBtnW + qGap)
    local isOn = (battlefield and battlefield.sandboxCoreMsgToggle == true)
    local msgLabel = isOn and 'Msg ON' or 'Msg OFF'
    love.graphics.setColor(isOn and 0.30 or 0.35, isOn and 0.70 or 0.35, isOn and 0.35 or 0.40, 0.90)
    love.graphics.rectangle('fill', qMsgX, topYIn, qBtnW, qBtnH, 4, 4)
    love.graphics.setColor(1, 1, 1, 0.90)
    love.graphics.setLineWidth(1)
    love.graphics.rectangle('line', qMsgX, topYIn, qBtnW, qBtnH, 4, 4)
    love.graphics.setColor(1, 1, 1, 1)
    local ltwM = ui.font:getWidth(msgLabel)
    local lxM = math.floor(qMsgX + (qBtnW - ltwM) / 2 + 0.5)
    local lyM = math.floor(topYIn + (qBtnH - ui.font:getHeight()) / 2 + 0.5)
    love.graphics.print(msgLabel, lxM, lyM)
    local spd = (battlefield and battlefield.sandboxBattleSpeedMultiplier) or 1.0
    local spdLabel = string.format('Spd: %.1fx', spd)
    love.graphics.setColor(0.45, 0.45, 0.50, 0.90)
    love.graphics.rectangle('fill', qSpdX, topYIn, qBtnW, qBtnH, 4, 4)
    love.graphics.setColor(1, 1, 1, 0.90)
    love.graphics.setLineWidth(1)
    love.graphics.rectangle('line', qSpdX, topYIn, qBtnW, qBtnH, 4, 4)
    love.graphics.setColor(1, 1, 1, 1)
    local ltwS = ui.font:getWidth(spdLabel)
    local lxS = math.floor(qSpdX + (qBtnW - ltwS) / 2 + 0.5)
    local lyS = math.floor(topYIn + (qBtnH - ui.font:getHeight()) / 2 + 0.5)
    love.graphics.print(spdLabel, lxS, lyS)
    do
      local upMul = (Upgrade and Upgrade.getBattleSpeedMultiplier) and Upgrade.getBattleSpeedMultiplier() or 1.0
      local bonus = (upMul - 1.0) * 100
      local pct = math.floor(((95 + bonus) * spd) + 0.5)
      local pctLabel = string.format('%d%%', pct)
      local smallY = topYIn + qBtnH + math.floor(4 * ui.scale)
      local tw = ui.font:getWidth(pctLabel)
      local tx = math.floor(qSpdX + (qBtnW - tw) / 2 + 0.5)
      love.graphics.setColor(1, 1, 1, 0.95)
      love.graphics.print(pctLabel, tx, smallY)
      love.graphics.setColor(1, 1, 1, 1)
    end
    battlefield._sandboxQuickRects = {
      msg = { x = qMsgX, y = topYIn, w = qBtnW, h = qBtnH },
      spd = { x = qSpdX, y = topYIn, w = qBtnW, h = qBtnH },
    }
  end

  if not disabled then
    do
      local isOn = (battlefield and battlefield.sandboxFoilToggle == true)
      local label = isOn and 'Foil ON' or 'Foil OFF'
      drawSandboxBtn(waveX, row1Y, label, isOn and { 0.30, 0.70, 0.35 } or { 0.35, 0.35, 0.40 })
    end
    local rankVal = (battlefield and battlefield.sandboxSpawnRank) or 1
    local rankLabel = 'Rank: ' .. tostring(rankVal)
    drawSandboxBtn(waveX + btnW + btnGap, row1Y, rankLabel, { 0.40, 0.45, 0.60 })

    do
      local roIdx = (battlefield and battlefield.sandboxSpawnRandomOptionIndex) or 0
      local roLabel = 'RO: Random'
      if roIdx > 0 and RandomOption and RandomOption.catalog then
        local ro = RandomOption.catalog[roIdx]
        if ro then
          roLabel = 'RO: ' .. (ro.name or '??')
        end
      end
      drawSandboxBtn(waveX + btnW + btnGap, row2Y, roLabel, { 0.40, 0.45, 0.60 })
    end

    do
      local g = (battlefield and battlefield.sandboxSpawnGrade) or 'auto'
      local short = (g == 'auto') and 'Auto'
          or (g == 'normal') and 'Norm'
          or (g == 'advanced') and 'Adv'
          or (g == 'rare') and 'Rare'
          or (g == 'legendary') and 'Leg'
          or (g == 'prism') and 'Prism'
          or 'Auto'
      local gradeLabel = 'Grade: ' .. short
      drawSandboxBtn(waveX, row2Y, gradeLabel, { 0.40, 0.45, 0.60 })
    end
  end

  -- Sandbox class selectors (rank-based)
  if not disabled and battlefield and battlefield.getSandboxClassOptions then
    local rankVal = (battlefield and battlefield.sandboxSpawnRank) or 1
    local rows = {
      { sym = 'W', label = '전사' },
      { sym = 'S', label = '창병' },
      { sym = 'A', label = '궁수' },
      { sym = 'H', label = '기병' },
      { sym = 'M', label = '마법' },
      { sym = 'D', label = '결투' },
    }
    local panelX = area.x + padX
    local panelY = area.y + padY + btnH + btnGap
    local rowH = math.floor(20 * ui.scale)
    local rowGap = math.floor(4 * ui.scale)
    local labelW = math.floor(40 * ui.scale)
    local nameW = math.floor(120 * ui.scale)
    local nameGap = math.floor(6 * ui.scale)
    local arrowW = math.floor(16 * ui.scale)
    local arrowH = math.floor((rowH - 2) / 2)
    local function drawArrowBtn(x, y, w, h, text, enabled)
      local col = enabled and { 0.35, 0.35, 0.45 } or { 0.22, 0.22, 0.26 }
      love.graphics.setColor(col[1], col[2], col[3], 0.90)
      love.graphics.rectangle('fill', x, y, w, h, 3, 3)
      love.graphics.setColor(1, 1, 1, 0.90)
      love.graphics.rectangle('line', x, y, w, h, 3, 3)
      local tw = ui.font:getWidth(text)
      local tx = math.floor(x + (w - tw) / 2 + 0.5)
      local ty = math.floor(y + (h - ui.font:getHeight()) / 2 + 0.5)
      love.graphics.print(text, tx, ty)
    end
    battlefield._sandboxClassRects = battlefield._sandboxClassRects or {}
    for i, row in ipairs(rows) do
      local y = panelY + (i - 1) * (rowH + rowGap)
      local opts = battlefield:getSandboxClassOptions(row.sym, rankVal) or {}
      local choice = (battlefield.getSandboxClassSelection and battlefield:getSandboxClassSelection(row.sym, rankVal)) or
          nil
      local name = (choice and choice.name) or '-'
      local nameX = panelX + labelW
      local nameY = y
      love.graphics.setColor(0.25, 0.25, 0.30, 0.85)
      love.graphics.rectangle('fill', nameX, nameY, nameW, rowH, 4, 4)
      love.graphics.setColor(1, 1, 1, 1)
      love.graphics.print(row.label, panelX, math.floor(y + (rowH - ui.font:getHeight()) / 2 + 0.5))
      love.graphics.print(name, nameX + 6, math.floor(y + (rowH - ui.font:getHeight()) / 2 + 0.5))
      local ax = nameX + nameW + nameGap
      local upY = y
      local downY = y + arrowH + 2
      local enabled = (#opts > 1)
      drawArrowBtn(ax, upY, arrowW, arrowH, '▲', enabled)
      drawArrowBtn(ax, downY, arrowW, arrowH, '▼', enabled)
      battlefield._sandboxClassRects[row.sym] = {
        up = { x = ax, y = upY, w = arrowW, h = arrowH },
        down = { x = ax, y = downY, w = arrowW, h = arrowH },
        rank = rankVal,
      }
    end
  end

  do
    local isOn = (battlefield and battlefield.sandboxCoreMsgToggle == true)
    local label = isOn and 'Msg ON' or 'Msg OFF'
    local tx = waveX + (btnW + btnGap) * 2
    drawSandboxBtn(tx, row1Y, label, isOn and { 0.30, 0.70, 0.35 } or { 0.35, 0.35, 0.40 })
    -- Skill trigger button: below Msg OFF (grayed out during cooldown)
    local skillCd = (battlefield and battlefield._sandboxSkillFireCooldown) or 0
    local skillColor = skillCd > 0 and { 0.30, 0.22, 0.38 } or { 0.45, 0.28, 0.65 }
    local skillLabel = skillCd > 0 and string.format('Skill %.1fs', skillCd) or 'Skill!'
    drawSandboxBtn(tx, row2Y, skillLabel, skillColor)
  end
  do
    local spd = (battlefield and battlefield.sandboxBattleSpeedMultiplier) or 1.0
    local label = string.format("Spd: %.1fx", spd)
    local tx = waveX + (btnW + btnGap) * 3
    drawSandboxBtn(tx, row1Y, label, { 0.45, 0.45, 0.50 })
  end

  if not disabled then
    do
      local tgt = (battlefield and battlefield.sandboxWaveTarget) or 1
      local rightX = area.x + area.w - padX
      local bottomY = area.y + area.h - btnH - padY
      local wst = rightX - btnW
      local wxp = wst - (btnW + btnGap)
      local wxl = wxp - (btnW + btnGap)
      local wxm = wxl - (btnW + btnGap)
      local function drawAt(x, label, color)
        love.graphics.setColor(color[1], color[2], color[3], 0.90)
        love.graphics.rectangle('fill', x, bottomY, btnW, btnH, 4, 4)
        love.graphics.setColor(1, 1, 1, 0.90)
        love.graphics.setLineWidth(1)
        love.graphics.rectangle('line', x, bottomY, btnW, btnH, 4, 4)
        love.graphics.setColor(1, 1, 1, 1)
        local ltw = ui.font:getWidth(label)
        local lx = math.floor(x + (btnW - ltw) / 2 + 0.5)
        local ly = math.floor(bottomY + (btnH - ui.font:getHeight()) / 2 + 0.5)
        love.graphics.print(label, lx, ly)
      end
      drawAt(wxm, 'WV -', { 0.40, 0.40, 0.45 })
      drawAt(wxl, 'WV: ' .. tostring(tgt), { 0.28, 0.30, 0.34 })
      drawAt(wxp, 'WV +', { 0.40, 0.40, 0.45 })
      drawAt(wst, 'Start', { 0.30, 0.55, 0.30 })
      battlefield._waveBtnRects = {
        minus = { x = wxm, y = bottomY, w = btnW, h = btnH },
        label = { x = wxl, y = bottomY, w = btnW, h = btnH },
        plus  = { x = wxp, y = bottomY, w = btnW, h = btnH },
        start = { x = wst, y = bottomY, w = btnW, h = btnH },
      }
    end
  end
end

-- Shopkeeper play-then-pause cycle (shopkeeper.png: 4x 63x68, default 2x scale)
function M.drawShopKeeper(ui)
  local sk = _G.shopkeeper
  if not (ui and ui._shopMode and sk and sk.image and sk.quads) then return end
  local cfg = ui.shopKeeper or {}
  local fw = tonumber(cfg.frameW) or sk.frameW or 63
  local fh = tonumber(cfg.frameH) or sk.frameH or 68
  local scale = tonumber(cfg.drawScale) or 2
  scale = math.max(1, math.floor(scale + 0.5))
  local frameCount = math.max(1, tonumber(cfg.frameCount) or sk.frameCount or 4)
  local frame = sk.anim and sk.anim.frame or 1
  if frame < 1 then frame = 1 end
  if frame > frameCount then frame = ((frame - 1) % frameCount) + 1 end
  local q = sk.quads[frame]
  if not q then return end
  local x = math.floor((tonumber(cfg.x) or 28) + (tonumber(cfg.offsetX) or 0) + 0.5)
  local y = math.floor((tonumber(cfg.y) or 132) + (tonumber(cfg.offsetY) or 0) + 0.5)
  love.graphics.setColor(1, 1, 1, 1)
  love.graphics.draw(sk.image, q, x, y, 0, scale, scale)
end

-- Draw Fireman overlay (kept outside to avoid function size limits)
local function drawFiremanOverlay(ui, area, battlefield, shopMode, stoneMode)
  if (not shopMode) and (not stoneMode) and _G.fireman and fireman.image then
    local fw, fh = fireman.frameW or 20, fireman.frameH or 20
    local cfg = (ui and ui.fireman) or {}
    local scale = math.max(1, math.floor(cfg.scaleStep or 2))
    local baseX = area.x + (cfg.offsetX or 16)
    local baseY = area.y + area.h + (cfg.offsetY or -16) - fh * scale
    local shakeX = (ui and ui.firemanShake and ui.firemanShake.jx) or 0
    local x = math.floor(baseX + shakeX + 0.5)
    local y = math.floor(baseY + 0.5)
    local a = fireman.animations and
        (fireman.animations[fireman.anim and fireman.anim.name] or fireman.animations.onidle) or nil
    local row = (a and a.row) or 3
    local framesAvail = (fireman.rows and fireman.rows[row] and #fireman.rows[row]) or 1
    local frames = math.max(1, math.min((a and a.frames) or framesAvail, framesAvail))
    local frame = math.max(1, math.min((fireman.anim and fireman.anim.frame) or 1, frames))
    local q = fireman.rows and fireman.rows[row] and fireman.rows[row][frame]
    if q then
      love.graphics.setColor(1, 1, 1, 1)

      -- Check if max units reached for pulsing zoom effect
      local isMax = false
      if battlefield and ui and ui.maxUnit then
        local count = (battlefield.getOwnedUnitCount and battlefield:getOwnedUnitCount()) or 0
        local maxv = 5 + (Upgrade.getMaxUnitBonus and Upgrade.getMaxUnitBonus() or 0)
        if count > maxv then
          isMax = true
        end
      end

      -- Disable pulse if core selection modal is active
      if ui and ui._coreSelect and ui._coreSelect.active then isMax = false end

      if isMax then
        local t = love.timer.getTime()
        local scaleBase = 1.0
        local scaleAmp = 0.06
        local scaleSpeed = 10.0
        local s = scaleBase + math.sin(t * scaleSpeed) * scaleAmp

        -- Draw scaled around center
        local finalScale = scale * s
        local ox = math.floor(fw * 0.5)
        local oy = math.floor(fh * 0.5)
        -- x, y is top-left. Center is x + ox*scale, y + oy*scale
        local centerX = math.floor(x + ox * scale)
        local centerY = math.floor(y + oy * scale)
        love.graphics.draw(fireman.image, q, centerX, centerY, 0, finalScale, finalScale, ox, oy)
      else
        love.graphics.draw(fireman.image, q, x, y, 0, scale, scale)
      end
    end
  end
end

-- Draw the battle-ready icon overlay (kept outside drawBattlefield to avoid Lua function-size limits)
local function drawBattleReadyIcon(ui, area, battlefield, assets, shopMode)
  local stoneMode = (ui and ui._stoneMode) or false
  if not (battlefield and ui and area) then return end
  if battlefield.mode == 'battle' then return end
  if shopMode or stoneMode then return end

  -- Check timer completion to switch icon
  local timer = battlefield and battlefield.waveTimer
  local timerDisabled = timer and timer.disabled == true
  local timerComplete = not timerDisabled and timer and timer.dur and timer.dur > 0 and (timer.t or 0) >= timer.dur
  local isFading = (timer and timer.state == 'fading') or false
  -- Use open-eye icon when timer complete, closed-eye otherwise
  local icon
  if timerComplete or isFading then
    icon = assets and assets.ui and (assets.ui.battleReadyOpen or assets.ui.battleReadyClosed)
  else
    icon = assets and assets.ui and (assets.ui.battleReadyClosed or assets.ui.battleReadyOpen)
  end
  if not icon then return end

  local iw, ih = icon:getWidth(), icon:getHeight()
  -- Compute unit pixel scale to match icon's on-screen pixel size to unit sprite pixels
  local basePx = 32
  local pad = math.floor(10 * ui.scale)
  local gw = area.w - pad * 2
  local gh = area.h - pad * 2 - math.floor(22 * ui.scale)
  local aSize
  if ui.battle and ui.battle.allySize32 and ui.battle.allySize32 > 0 then
    aSize = math.max(basePx, math.floor(ui.battle.allySize32 / basePx) * basePx)
  else
    local targetA = math.floor(math.min(gw, gh) * 0.12 * (ui.battle and ui.battle.unitScale or 1))
    local aMul = math.max(1, math.ceil(targetA / basePx))
    aSize = basePx * aMul
  end
  local ref = assets and assets.units and
      (assets.units.MiniSwordMan or assets.units.MiniArcherMan or assets.units.MiniSpearMan)
  local frameW = (ref and ref.frameW) or basePx
  local pixelScale = aSize / math.max(1, frameW)

  local cfg = (ui.battle and ui.battle.readyIcon) or {}
  local padX = math.floor(((cfg.padX ~= nil) and cfg.padX or 8) * ui.scale)
  local padY = math.floor(((cfg.padY ~= nil) and cfg.padY or 12) * ui.scale)
  local anchor = cfg.anchor or 'bottom-right'
  -- Base sprite pixel size at current unit pixel scale (before pulse)
  local sw = math.floor(iw * pixelScale + 0.5)
  local sh = math.floor(ih * pixelScale + 0.5)
  local px, py
  if anchor == 'bottom-right' then
    px = math.floor(area.x + area.w - sw - padX + 0.5)
    py = math.floor(area.y + area.h - sh - padY + 0.5)
  else
    px = math.floor(area.x + area.w - sw - padX + 0.5)
    py = math.floor(area.y + math.max(0, math.floor(area.h * 0.12)) + 0.5)
  end

  -- Red timer ring (#c74848) rendered around the icon like a clock (tight to skull)
  -- Draw ring FIRST so icon appears on top; ring is fully transparent background (no base circle)
  if timer and timer.dur and timer.dur > 0 then
    local prog = timerDisabled and 1 or clamp((timer.t or 0) / timer.dur, 0, 1)
    local isFading2 = (timer.state == 'fading')
    local fadeAlpha = 1.0
    if isFading2 then
      local fd = timer.fadeDur or 0.6
      local ft = clamp(timer.fadeT or 0, 0, fd)
      fadeAlpha = clamp(1 - ft / fd, 0, 1)
    end
    local appearAlpha = 1.0
    if not isFading2 then
      local ad = timer.appearDur or 0.35
      local at = clamp(timer.appearT or 0, 0, ad)
      appearAlpha = clamp(at / ad, 0, 1)
    end
    local visAlpha = isFading2 and fadeAlpha or appearAlpha

    -- Gentle natural jitter (sum of sines) starting at 70%
    local tnow = love.timer.getTime()
    local function smoothstep(a, b, x)
      local t = clamp((x - a) / (b - a), 0, 1)
      return t * t * (3 - 2 * t)
    end
    local u = smoothstep(0.70, 1.00, prog)
    -- Reduce intensity: fixed 1px max regardless of unit pixelScale
    local ampMax = 1
    local ampPx = (u > 0.02 and not isFading2 and not timerDisabled) and ampMax or 0 -- no jitter during fade or unlimited prep
    -- Frequencies stay moderate (about 0.9→2.0 Hz)
    local f1 = 0.9 + 1.1 * u
    local f2 = 1.2 + 0.8 * u
    local f3 = 1.0 + 1.0 * u
    local f4 = 1.4 + 0.6 * u
    local s1 = math.sin(2 * math.pi * f1 * tnow)
    local s2 = math.sin(2 * math.pi * f2 * tnow)
    local c1 = math.cos(2 * math.pi * f3 * tnow)
    local c2 = math.sin(2 * math.pi * f4 * tnow)
    -- Blend and constrain to [-1,1] by scaling
    -- Softer blend so hitting +/-1px occurs less often
    local blendX = 0.42 * (s1 + 0.5 * s2)
    local blendY = 0.42 * (c1 + 0.5 * c2)
    local jx = math.floor(ampPx * blendX + 0.5)
    local jy = math.floor(ampPx * blendY + 0.5)

    -- Center aligned to skull (shift a bit left), stick ring to jitter
    local baseCX = px + math.floor(sw / 2 + 0.5)
    local baseCY = py + math.floor(sh / 2 + 0.5)
    local cx = baseCX - math.floor(2.5 * pixelScale + 0.5) + jx
    local cy = baseCY + jy
    -- Fixed radius (tight to skull)
    local r = math.floor((math.max(sw, sh) * 0.24 + 1) + 0.5)
    local lw = math.max(2, math.floor(2.0 * pixelScale + 0.2))

    -- Draw icon OUTLINE on hover first (below ring), then ring, then icon
    do
      local icx = baseCX + jx
      local icy = baseCY + jy
      -- Hover detection using tooltip's virtual mouse position
      local hovered = false
      -- Suppress hover interaction entirely during class selection modal, core selection modal, game over, pause menu, or imprint selection modal
      local allowHover = not (battlefield and battlefield.classSelect) and
          not (ui and ui._coreSelect and ui._coreSelect.active) and not (battlefield and battlefield.gameOver) and
          not (ui and ui.pauseOverlayState and (ui.pauseOverlayState.active or ui.pauseOverlayState.settingsMode)) and
          not (battlefield and battlefield.imprintModal and battlefield.imprintModal.active) and
          not (ui and ui._stoneActivated and ui._stoneActivated.active)
      if allowHover and ui and ui.tooltip and ui.tooltip.mouseX and ui.tooltip.mouseY and visAlpha > 0.05 then
        local mx, my = ui.tooltip.mouseX, ui.tooltip.mouseY
        -- Prefer pixel-perfect alpha hit-test using ImageData when available
        local idata
        if assets and assets.ui then
          if icon == (assets.ui.battleReadyOpen or false) then
            idata = assets.ui.battleReadyOpenData or assets.ui.battleReadyClosedData
          elseif icon == (assets.ui.battleReadyClosed or false) then
            idata = assets.ui.battleReadyClosedData or assets.ui.battleReadyOpenData
          else
            idata = assets.ui.battleReadyOpenData or assets.ui.battleReadyClosedData
          end
        end
        if idata and ui.tooltip.hitTestImageAlpha then
          hovered = ui.tooltip:hitTestImageAlpha(idata, icx, icy, pixelScale, pixelScale, iw / 2, ih / 2, mx, my, 0.05)
        else
          -- Fallback: rectangle hit-test
          local left = math.floor(icx - sw / 2 + 0.5)
          local top = math.floor(icy - sh / 2 + 0.5)
          if mx >= left and mx < (left + sw) and my >= top and my < (top + sh) then
            hovered = true
          end
        end
      end

      -- Also treat the red timer ring band itself as hover area (in addition to icon alpha)
      if allowHover and ui and ui.tooltip and ui.tooltip.mouseX and ui.tooltip.mouseY and visAlpha > 0.05 then
        local mx, my = ui.tooltip.mouseX, ui.tooltip.mouseY
        if not hovered then
          -- Ring annulus test across the FULL circle (include empty segments too)
          local dx = mx - cx
          local dy = my - cy
          local dist = math.sqrt(dx * dx + dy * dy)
          local ringInner = math.max(0, r - lw * 0.5)
          local ringOuter = r + lw * 0.5
          if dist >= ringInner and dist <= ringOuter then hovered = true end
        end
      end

      -- If hovered, draw outline first (under the ring) so the ring remains purely red
      if hovered and ui and ui.tooltip and ui.tooltip.drawOutlineImage then
        local oc = { 1, 1, 1, visAlpha }
        -- Compute ring band (inner/outer) in pixels to exclude outline inside arc
        local ringInner = math.max(0, r - lw * 0.5)
        local ringOuter = r + lw * 0.5
        -- outerOnly=true and ring exclusion to prevent any white inside the timer band
        ui.tooltip:drawOutlineImage(icon, icx, icy, pixelScale, pixelScale, iw / 2, ih / 2, oc, true, cx, cy, ringInner,
          ringOuter)
      end

      -- Draw the red timer ring on top of outline
      love.graphics.setLineStyle('rough')
      love.graphics.setLineWidth(lw)
      love.graphics.setColor(0.780, 0.282, 0.282, 0.95 * visAlpha) -- #c74848
      local startAng = -math.pi / 2
      -- During fade: if manually triggered, keep current progress; if time-complete, show full ring
      local fadeFill = (timer and timer.manualStart) and prog or 1
      local fill = isFading2 and fadeFill or prog
      local endAng = startAng + (2 * math.pi * fill)
      love.graphics.arc('line', 'open', cx, cy, r, startAng, endAng)
      love.graphics.setColor(1, 1, 1, 1)

      -- Draw the icon on top (this will cover inner outlines, leaving only outer edge visible)
      love.graphics.setColor(1, 1, 1, visAlpha)
      love.graphics.draw(icon, math.floor(icx + 0.5), math.floor(icy + 0.5), 0, pixelScale, pixelScale, iw / 2, ih / 2)
      love.graphics.setColor(1, 1, 1, 1)
    end
  else
    -- Fallback (no timer): draw icon normally
    love.graphics.setColor(1, 1, 1, 1)
    local cx = px + sw / 2
    local cy = py + sh / 2
    love.graphics.draw(icon, math.floor(cx + 0.5), math.floor(cy + 0.5), 0, pixelScale, pixelScale, iw / 2, ih / 2)
  end

  if battlefield.sandboxMode == true and timer and timer.dur and timer.dur > 0 then
    local remaining = math.max(0, (timer.dur or 0) - (timer.t or 0))
    local secText = tostring(math.ceil(remaining)) .. "s"
    local prevFont = love.graphics.getFont()
    local font = (ui and (ui.fontTitle or ui.font)) or prevFont
    if font then love.graphics.setFont(font) end
    local scale = math.max(1, math.floor((ui and ui.scale or 1) + 0.5))
    local tw = font:getWidth(secText) * scale
    local th = font:getHeight() * scale
    local tx = math.floor(px + sw * 0.5 - tw * 0.5 + 0.5)
    local ty = math.floor(py - th - math.max(4, math.floor(4 * (ui and ui.scale or 1))) + 0.5)
    love.graphics.setColor(0, 0, 0, 0.85)
    love.graphics.print(secText, tx + 1, ty + 1, 0, scale, scale)
    love.graphics.setColor(1.0, 0.92, 0.35, 1)
    love.graphics.print(secText, tx, ty, 0, scale, scale)
    love.graphics.setColor(1, 1, 1, 1)
    if prevFont then love.graphics.setFont(prevFont) end
  end
end

-- Pixel dust / sparkle effect at rainbow wipe edges (샤랄라 효과)
-- Draws scattered colored pixels and cross-shaped sparkles near the leading edge of the wipe.
local function drawRainbowDust(startX, totalWidth, baseY, amp, pixelSize, bands, bandThickness, colors, alpha, edgePos, t,
                               dustCfg, isHideEdge)
  if not dustCfg or dustCfg.enabled == false then return end

  local pPerBand   = dustCfg.particlesPerBand or 12
  local spreadX    = (dustCfg.spreadX or 20) * pixelSize
  local spreadY    = (dustCfg.spreadY or 10) * pixelSize
  local twinkSpd   = dustCfg.twinkleSpeed or 5.0
  local sparkN     = dustCfg.sparkles or 6
  local spkSpreadX = (dustCfg.sparkleSpreadX or 24) * pixelSize
  local spkSpreadY = (dustCfg.sparkleSpreadY or 16) * pixelSize
  local spkColor   = dustCfg.sparkleColor or { 1.0, 0.9, 0.3 }

  -- Deterministic pseudo-random helper (returns 0..1)
  local function hash(seed)
    local v = math.sin(seed) * 43758.5453
    return v - math.floor(v)
  end

  -- Direction multiplier: reveal scatters rightward (+1), hide scatters leftward (-1)
  local dir = isHideEdge and -1 or 1

  -- 1) Colored pixel dust from each rainbow band — falling downward like sand
  for ci, col in ipairs(colors) do
    for pi = 1, pPerBand do
      local seed = ci * 1317 + pi * 5791
      local hx = hash(seed * 0.1299 + 0.7823)
      local hy = hash(seed * 0.9399 + 0.1623)
      local ha = hash(seed * 0.4516 + 0.1299)

      local offX = hx * spreadX * dir
      local px = edgePos + offX
      -- Vertical: symmetric spread follows the rainbow arc (no gravity bias)
      local vSpread = (hy * 2 - 1) * spreadY

      if px >= 0 and px <= totalWidth then
        local frac = math.max(0, math.min(1, px / totalWidth))
        local arcY = baseY - amp * math.sin(frac * math.pi)

        local bandCenter = -((bands - ci) * bandThickness + bandThickness * 0.5) * pixelSize
        local offY = bandCenter + vSpread

        local drawX = math.floor(startX + px)
        local drawY = math.floor(arcY + offY)

        local dist = math.abs(offX) / spreadX
        local twinkle = 0.5 + 0.5 * math.sin(t * twinkSpd + seed)
        local fadeAlpha = alpha * math.max(0, 1 - dist * dist) * (0.35 + 0.65 * ha) * twinkle

        if fadeAlpha > 0.01 then
          love.graphics.setColor(col[1], col[2], col[3], fadeAlpha)
          love.graphics.rectangle('fill', drawX, drawY, pixelSize, pixelSize)
        end
      end
    end
  end

  -- 2) Cross-shaped sparkles (✦) — golden yellow
  for si = 1, sparkN do
    local seed = si * 9371 + 3137
    local hx = hash(seed * 0.3219 + 0.5512)
    local hy = hash(seed * 0.7831 + 0.2174)
    local ha = hash(seed * 0.1192 + 0.8911)

    local offX = hx * spkSpreadX * dir
    local px = edgePos + offX

    if px >= 0 and px <= totalWidth then
      local frac = math.max(0, math.min(1, px / totalWidth))
      local arcY = baseY - amp * math.sin(frac * math.pi)
      local arcCenter = -(bands * bandThickness * 0.5) * pixelSize
      local offY = (hy * 2 - 1) * spkSpreadY

      local sx = math.floor(startX + px)
      local sy = math.floor(arcY + arcCenter + offY)

      local dist = math.abs(offX) / spkSpreadX
      local pulse = 0.4 + 0.6 * math.abs(math.sin(t * (3.0 + ha * 4.0) + seed))
      local sparkAlpha = alpha * math.max(0, 1 - dist) * pulse

      if sparkAlpha > 0.02 then
        love.graphics.setColor(spkColor[1], spkColor[2], spkColor[3], sparkAlpha)
        love.graphics.rectangle('fill', sx, sy - pixelSize, pixelSize, pixelSize * 3)
        love.graphics.rectangle('fill', sx - pixelSize, sy, pixelSize * 3, pixelSize)
      end
    end
  end
end

-- Helper extraction to fix LuaJIT bytecode limit
local function drawPixelRainbow(x, y, w, h, t, dur, pixelScale, ui)
  if not t or not dur or t >= dur then return end

  -- Config lookup
  local cfg = (ui and ui.battle and ui.battle.rainbowEffect) or {}
  local cYRatio = cfg.yAnchorRatio or 0.85
  local cYOffset = cfg.yOffsetPx or 0
  local cArcAmp = cfg.arcAmpRatio or 0.5
  local cThick = math.max(1, math.floor((cfg.bandThickness or 3)))
  local cAlphaMax = cfg.alphaMax or 0.9
  local cScale = cfg.scale or 0.9
  local cSaturation = cfg.saturation or 1.0

  -- Pixel size matches unit sprite pixel scale (1 source pixel = pixelScale screen pixels)
  local pixelSize = math.max(1, math.floor((pixelScale or 2) + 0.5))

  -- Progress-based Wipe Animation (Left->Right Reveal, then Left->Right Hide)
  local p = t / dur
  local alpha = cAlphaMax -- Constant visibility alpha, controlled by wipe masking

  -- Timings (support both absolute durations and relative ratios)
  local tReveal, tHide
  if cfg.revealDur and cfg.hideDur then
    -- Convert absolute seconds to ratios relative to total duration
    tReveal = math.max(0.01, math.min(0.49, cfg.revealDur / dur))
    tHide = math.max(0.01, math.min(0.49, cfg.hideDur / dur))
  else
    tReveal = cfg.revealRatio or 0.35
    tHide = cfg.hideRatio or 0.35
  end
  local startHide = 1.0 - tHide

  local revealRatio = 1.0 -- How much of the width is revealed (0..1)
  local hideRatio = 0.0   -- How much of the width is hidden from left (0..1)

  if p < tReveal then
    revealRatio = p / tReveal
    -- Ease Out Quad
    revealRatio = revealRatio * (2 - revealRatio)
  elseif p > startHide then
    hideRatio = (p - startHide) / tHide
    -- Ease In Quad
    hideRatio = hideRatio * hideRatio
  end

  -- Rainbow colors (7 bands) — top=Red, bottom=Violet
  -- Each band is drawn with multiple pixel rows for thickness
  local function satColor(col)
    local sat = math.max(0, cSaturation)
    local y = col[1] * 0.2126 + col[2] * 0.7152 + col[3] * 0.0722
    return {
      y + (col[1] - y) * sat,
      y + (col[2] - y) * sat,
      y + (col[3] - y) * sat,
    }
  end
  local colors = {
    satColor({ 0.98, 0.45, 0.45 }), -- Red      (top/outer)
    satColor({ 0.98, 0.68, 0.35 }), -- Orange
    satColor({ 0.98, 0.98, 0.45 }), -- Yellow
    satColor({ 0.45, 0.98, 0.45 }), -- Green
    satColor({ 0.45, 0.98, 0.98 }), -- Cyan/Blue
    satColor({ 0.45, 0.62, 0.98 }), -- Deep Blue
    satColor({ 0.82, 0.45, 0.98 })  -- Violet    (bottom/inner)
  }

  local bandThickness = cThick -- each color band is N pixel-rows thick thick
  local bands = #colors
  local totalWidth = w * cScale
  local startX = x + (w - totalWidth) / 2

  local visMinX = totalWidth * hideRatio
  local visMaxX = totalWidth * revealRatio

  -- Arc shape
  local amp = h * cArcAmp
  local baseY = y + h * cYRatio +
      cYOffset *
      pixelSize -- apply offset in screen pixels (scaled) if desired, or roughly base pixels? Assuming base pixels * scale here for consistency with pixel art.

  -- Pre-compute slope compensation factor per column for uniform perpendicular thickness
  local slopeCompTable = {}
  local piOverW = math.pi / (totalWidth > 0 and totalWidth or 1)
  for curX = 0, totalWidth, pixelSize do
    local frac = curX / totalWidth
    local dydx = -amp * piOverW * math.cos(frac * math.pi)
    local comp = math.sqrt(1 + dydx * dydx)
    slopeCompTable[curX] = math.min(comp, 1.8)
  end

  -- BLOOM PASS: Subtle smooth glow inspired by upgrade scene
  local bloom = cfg.bloom
  if bloom and bloom.enabled then
    local bLayers = bloom.layers or 5
    local bAlpha = bloom.alpha or 0.08
    local bExpand = (bloom.expand or 4.5) * pixelSize
    local bSoft = bloom.softness or 2.0

    local prevMode, prevAlpha = love.graphics.getBlendMode()
    love.graphics.setBlendMode("add", "alphamultiply")

    for i, col in ipairs(colors) do
      local midBandOffset = (bands - i + 0.5) * bandThickness -- middle of the band

      for layer = 1, bLayers do
        local lt = (layer - 0.5) / bLayers
        local pad = bExpand * (lt ^ 1.1)
        local falloff = math.exp(-lt * bSoft)
        local la = bAlpha * falloff * alpha * 0.8

        love.graphics.setColor(col[1], col[2], col[3], la)

        -- Optimized bloom: draw as thicker columns
        for curX = 0, totalWidth, pixelSize * 2 do
          if curX >= visMinX and curX <= visMaxX then
            local frac = curX / totalWidth
            local arcY = baseY - amp * math.sin(frac * math.pi)
            -- Use slope compensation at 0, totalWidth etc to match actual rainbow shape
            local sComp = 1.0
            local xIdx = math.floor(curX / pixelSize) * pixelSize
            if slopeCompTable[xIdx] then sComp = slopeCompTable[xIdx] end

            local bandYOffset = -(midBandOffset * pixelSize * sComp)
            local dX = math.floor(startX + curX)
            local dY = math.floor(arcY + bandYOffset - pad)
            local dW = pixelSize * 2
            local dH = math.ceil((bandThickness * pixelSize * sComp) + pad * 2)

            love.graphics.rectangle('fill', dX, dY, dW, dH)
          end
        end
      end
    end
    love.graphics.setBlendMode(prevMode or "alpha", prevAlpha or "alphamultiply")
  end

  love.graphics.setBlendMode('alpha')

  -- Dissolve config
  local dissolveCfg  = cfg.dissolve or {}
  local dissolveZone = (dissolveCfg.zoneWidth or 18) * pixelSize
  local fallDist     = (dissolveCfg.fallDistance or 12) * pixelSize
  local bandJitter   = (dissolveCfg.perBandJitter or 3) * pixelSize

  -- Deterministic per-pixel hash (returns 0..1) — better distribution to avoid clumpy gaps
  local function pxHash(seed)
    -- integer-based hash for uniform distribution (no sin clustering)
    local n = math.floor(seed * 374761 + 17) % 2147483647
    n = ((n * 1103515245) + 12345) % 2147483647
    return (n % 100000) / 100000
  end

  -- Draw each color band; Red on top (negative offset), Violet at bottom (near baseY)
  -- Pre-compute slope compensation factor per column for uniform perpendicular thickness
  -- At the top of the arc (flat), factor≈1. At steep sides, factor>1 to keep perpendicular thickness constant.
  for i, col in ipairs(colors) do
    -- Per-band jitter: each band's edge is offset slightly differently
    local bandSeed = i * 7919
    local bandEdgeJitter = (pxHash(bandSeed + 0.3127) * 2 - 1) * bandJitter

    -- Base band offset (before slope compensation)
    local baseBandOffset = (bands - i) * bandThickness

    for row = 0, bandThickness - 1 do
      local baseRowOffset = baseBandOffset + (bandThickness - 1 - row)
      local rowSeed = i * 3571 + row * 2137

      for curX = 0, totalWidth, pixelSize do
        -- Per-pixel deterministic hash for dissolve decision
        local colIdx = math.floor(curX / pixelSize)
        local seed = rowSeed + colIdx * 7723

        -- Compute dissolve boundaries (jittered per-band for organic look)
        local revealEdge = visMaxX + bandEdgeJitter
        local distToReveal = curX - revealEdge -- positive = beyond solid area
        local hideEdge = visMinX + bandEdgeJitter
        local distToHide = hideEdge - curX     -- positive = beyond solid area

        -- Visibility: solid inside edges, dissolve outside, fully hidden past dissolve zone
        local visible = true
        local pixelAlpha = alpha
        local fallOffset = 0

        if distToReveal > 0 then
          if distToReveal > dissolveZone then
            visible = false
          else
            local frac = distToReveal / dissolveZone
            local threshold = (1.0 - frac) * (1.0 - frac) * (1.0 + 0.4 * frac)
            local rng = pxHash(seed + 4217)
            visible = rng < threshold
            if visible then
              pixelAlpha = alpha * (1.0 - frac * 0.5)
              -- Neutral vertical spread instead of downward gravity fall
              fallOffset = (pxHash(seed + 8127) * 2 - 1) * frac * frac * fallDist
            end
          end
        elseif distToHide > 0 then
          if distToHide > dissolveZone then
            visible = false
          else
            local frac = distToHide / dissolveZone
            local threshold = (1.0 - frac) * (1.0 - frac) * (1.0 + 0.4 * frac)
            local rng = pxHash(seed + 6129)
            visible = rng < threshold
            if visible then
              pixelAlpha = alpha * (1.0 - frac * 0.5)
              -- Neutral vertical spread instead of downward gravity fall
              fallOffset = (pxHash(seed + 2391) * 2 - 1) * frac * frac * fallDist
            end
          end
        end
        -- else: inside both edges → solid, visible stays true

        if visible then
          local frac = curX / totalWidth
          local arcY = baseY - amp * math.sin(frac * math.pi)
          -- Slope-compensated band offset: scales vertical spacing so perpendicular thickness is uniform
          local slopeComp = slopeCompTable[curX] or 1.0
          local bandYOffset = -(baseRowOffset * pixelSize * slopeComp)

          local drawX = math.floor(startX + curX)
          local drawY = math.floor(arcY + bandYOffset + fallOffset)

          -- Stretch pixel height to fill gaps from slope compensation
          local drawH = math.ceil(pixelSize * slopeComp)
          love.graphics.setColor(col[1], col[2], col[3], pixelAlpha)
          love.graphics.rectangle('fill', drawX, drawY, pixelSize, drawH)
        end
      end
    end
  end

  -- Pixel dust / sparkle at wipe edges (샤랄라 픽셀 가루 효과)
  local dustCfg = cfg.dust
  if dustCfg and dustCfg.enabled ~= false then
    -- During reveal phase: dust scatters at the leading right edge
    if p < tReveal then
      drawRainbowDust(startX, totalWidth, baseY, amp, pixelSize, bands, bandThickness, colors, alpha, visMaxX, t, dustCfg,
        false)
    end
    -- During hide phase: dust scatters at the hide boundary
    if p > startHide then
      drawRainbowDust(startX, totalWidth, baseY, amp, pixelSize, bands, bandThickness, colors, alpha * (1 - hideRatio),
        visMinX, t, dustCfg, true)
    end
  end

  love.graphics.setColor(1, 1, 1, 1)
end

local function drawBattlefieldBackground(ui, area, battlefield, assets)
  local stage = tonumber(battlefield and (battlefield.stage or battlefield.currentStage or battlefield.selectedStage) or 1) or 1
  local bgKey = (stage == 2) and 'battlefield2' or 'battlefield1'
  local bg = assets and assets.backgrounds and (assets.backgrounds[bgKey] or assets.backgrounds.battlefield1)
  local bx, by, bw, bh = area.x, area.y, area.w, area.h
  local function drawBgLayerFit(idx)
    if not bg or not bg.layers or not bg.layers[idx] then return end
    local img = bg.layers[idx].image
    if not img then return end
    local iw, ih = img:getWidth(), img:getHeight()
    -- Cloud layer (idx==1) special handling: horizontal scrolling using seamless tiling
    local cloudScroll = (idx == 1)
    local sx = bw / (iw > 0 and iw or 1)
    local sy = bh / (ih > 0 and ih or 1)
    -- Override scaling for cloud layer: keep original 190x130 aspect and scale it exactly 2x (no stretch)
    local segW, segH, segScale = 190, 130, 2
    local cloudQuad
    if cloudScroll then
      cloudQuad = love.graphics.newQuad(0, 0, segW, segH, iw, ih)
    end
    -- Apply judgement tint per layer when active for more natural, layer-aware redness
    local jd = battlefield and battlefield.judgement
    local tr = battlefield and battlefield.judgeTransition
    local trActive = tr and tr.active and (tr.progress or 0) > 0.3
    local sh
    local skyCfg = ui and ui.judgementSky
    local previewAlways = skyCfg and skyCfg.previewAlways == true
    if (jd and (jd.active or (jd.strength and jd.strength > 0))) or previewAlways or trActive then
      -- Prefer battlefield-provided strength (supports fade-out), fallback to local calc
      local strength = jd and jd.strength or 0

      -- If judgement is not fully active yet, check if we are in the transition phase (moon rising)
      if (strength <= 0) and trActive then
        local p = tr.progress or 0
        strength = (p - 0.3) / 0.7 -- Linear ramp 0..1 during moon rise
      end

      if strength == nil then
        if jd then
          -- Fallback curve only if battlefield hasn't supplied jd.strength yet
          local u = math.max(0, math.min(1, (jd.t or 0) / math.max(0.0001, (jd.durIn or jd.durOut or 1))))
          strength = u * u * (3 - 2 * u)
        else
          strength = 0
        end
      end
      -- If previewAlways is on and there is no active judgement strength, force full preview
      if previewAlways and (not strength or strength <= 0) then strength = 1.0 end
      if strength > 0 then
        local weight            = 0.6
        -- Layer-specific tuning parameters for red moon ambiance
        local targetHue         = 0.985 -- warm red
        local hueBlend          = 0.62  -- reduced
        local satGain           = 0.22  -- slightly lower base saturation push
        local highlightPreserve = 0.95
        local greenGuard        = 0.60
        local redBias           = 0.07                 -- midtone red bias reduced
        local fogColor          = { 0.63, 0.09, 0.09 } -- a bit subtler, less saturated
        local fogAmt            = 0.42                 -- global fog strength reduced
        local desat             = 0.30                 -- slightly less desaturation of non-reds
        if idx == 0 then                               -- sky: use dedicated sky recolor shader instead of generic tint
          if skyCfg and skyCfg.enabled then
            local skySh = getJudgementSkyShader()
            love.graphics.setShader(skySh)
            skySh:send('u_strength', strength)
            skySh:send('u_dark', skyCfg.dark or { 0.28, 0.02, 0.05 })
            skySh:send('u_mid', skyCfg.mid or { 0.45, 0.08, 0.10 })
            skySh:send('u_light', skyCfg.light or { 0.80, 0.35, 0.38 })
            skySh:send('u_strengthMul', skyCfg.strengthMul or 1.0)
            skySh:send('u_mixKeep', skyCfg.mixKeep or 0.12)
            skySh:send('u_blueCut', skyCfg.blueCut or 0.18)
            love.graphics.setColor(1, 1, 1, 1)
            love.graphics.draw(img, bx, by, 0, sx, sy)
            love.graphics.setShader()
            return
          else
            weight = 0.56; hueBlend = 0.58; satGain = 0.20; highlightPreserve = 0.96; greenGuard = 0.45; redBias = 0.05; fogAmt = 0.40; desat = 0.28
          end
        elseif idx == 1 then -- clouds: use same sky recolor shader for authentic red moon feel (supports scroll)
          if skyCfg and skyCfg.enabled then
            local cloudSh = getJudgementSkyShader()
            love.graphics.setShader(cloudSh)
            cloudSh:send('u_strength', strength)
            -- 구름은 하늘보다 조금 더 밝고 부드러운 레드 톤 사용 (채도 완화)
            cloudSh:send('u_dark', { 0.40, 0.15, 0.16 })                      -- 하늘보다 밝은 다크 레드
            cloudSh:send('u_mid', { 0.65, 0.28, 0.30 })                       -- 부드러운 미드 레드
            cloudSh:send('u_light', { 0.90, 0.55, 0.55 })                     -- 밝은 핑크빛 레드
            cloudSh:send('u_strengthMul', (skyCfg.strengthMul or 1.0) * 0.90) -- 강도 유지
            cloudSh:send('u_mixKeep', 0.20)                                   -- 원본 구름 형태 보존율 증가
            cloudSh:send('u_blueCut', 0.40)                                   -- 블루 억제 완화
            love.graphics.setColor(1, 1, 1, 1)
            if cloudScroll then
              local t = love.timer and love.timer.getTime and love.timer.getTime() or 0
              local speedPx = (ui and ui.cloudScroll and ui.cloudScroll.speedPx) or 4
              local tileW = segW * ((ui and ui.cloudScroll and ui.cloudScroll.scale) or segScale)
              local tileH = segH * ((ui and ui.cloudScroll and ui.cloudScroll.scale) or segScale)
              local offset = math.floor((t * speedPx) % tileW + 0.5)
              local startX = bx - offset
              local drawY = by + math.floor((bh - tileH) / 2 + 0.5)
              local scl = (ui and ui.cloudScroll and ui.cloudScroll.scale) or segScale
              love.graphics.draw(img, cloudQuad, startX, drawY, 0, scl, scl)
              love.graphics.draw(img, cloudQuad, startX + tileW, drawY, 0, scl, scl)
            else
              love.graphics.draw(img, bx, by, 0, sx, sy)
            end
            love.graphics.setShader()
            return
          else
            weight = 0.52; hueBlend = 0.56; satGain = 0.22; highlightPreserve = 0.97; greenGuard = 0.45; redBias = 0.05; fogAmt = 0.40; desat = 0.28
          end
        elseif idx == 2 then -- back trees: deeper tint
          weight = 0.74; hueBlend = 0.66; satGain = 0.26; highlightPreserve = 0.93; greenGuard = 0.55; redBias = 0.09; fogAmt = 0.46; desat = 0.34
        elseif idx == 3 then -- front trees: strongest tint
          weight = 0.82; hueBlend = 0.70; satGain = 0.28; highlightPreserve = 0.93; greenGuard = 0.55; redBias = 0.11; fogAmt = 0.50; desat = 0.36
        elseif idx == 4 then -- grass ground: allow more red but guard greens
          weight = 0.78; hueBlend = 0.62; satGain = 0.24; highlightPreserve = 0.95; greenGuard = 0.66; redBias = 0.09; fogAmt = 0.44; desat = 0.36
        end
        sh = getJudgementTintShader()
        love.graphics.setShader(sh)
        sh:send('u_strength', strength)
        sh:send('u_weight', weight)
        sh:send('u_targetHue', targetHue)
        sh:send('u_hueBlend', hueBlend)
        sh:send('u_satGain', satGain)
        sh:send('u_highlightPreserve', highlightPreserve)
        sh:send('u_greenGuard', greenGuard)
        sh:send('u_redBias', redBias)
        sh:send('u_fogColor', fogColor)
        sh:send('u_fogAmt', fogAmt)
        sh:send('u_desat', desat)
      end
    end
    love.graphics.setColor(1, 1, 1, 1)
    if cloudScroll then
      local t = love.timer and love.timer.getTime and love.timer.getTime() or 0
      local speedPx = (ui and ui.cloudScroll and ui.cloudScroll.speedPx) or 4
      local tileW = segW * ((ui and ui.cloudScroll and ui.cloudScroll.scale) or segScale)
      local tileH = segH * ((ui and ui.cloudScroll and ui.cloudScroll.scale) or segScale)
      local offset = math.floor((t * speedPx) % tileW + 0.5)
      local startX = bx - offset
      local drawY = by + math.floor((bh - tileH) / 2 + 0.5)
      local scl = (ui and ui.cloudScroll and ui.cloudScroll.scale) or segScale
      love.graphics.draw(img, cloudQuad, startX, drawY, 0, scl, scl)
      love.graphics.draw(img, cloudQuad, startX + tileW, drawY, 0, scl, scl)
    else
      love.graphics.draw(img, bx, by, 0, sx, sy)
    end
    if sh then love.graphics.setShader() end
  end
  if bg and bg.layers then
    love.graphics.setScissor(bx, by, bw, bh)
    -- Draw layer 0 (sky)
    drawBgLayerFit(0)

    -- RAINBOW EFFECT: Draw between sky (0) and clouds (1)
    if battlefield and battlefield.bgEffects and #battlefield.bgEffects > 0 then
      -- Compute unit pixel scale so rainbow pixels match unit sprite pixels
      local _rbPixScale = 2
      local basePx = 32
      local pad = math.floor(10 * (ui and ui.scale or 1))
      local gw = bw - pad * 2
      local gh = bh - pad * 2 - math.floor(22 * (ui and ui.scale or 1))
      local aSize
      if ui and ui.battle and ui.battle.allySize32 and ui.battle.allySize32 > 0 then
        aSize = math.max(basePx, math.floor(ui.battle.allySize32 / basePx) * basePx)
      else
        local targetA = math.floor(math.min(bw, bh) * 0.12 * (ui and ui.battle and ui.battle.unitScale or 1))
        local aMul = math.max(1, math.ceil(targetA / basePx))
        aSize = basePx * aMul
      end
      _rbPixScale = aSize / basePx

      for _, ef in ipairs(battlefield.bgEffects) do
        if ef.type == 'rainbow' then
          drawPixelRainbow(bx, by, bw, bh, ef.t, ef.dur, _rbPixScale, ui)
        end
      end
    end

    -- Animated sun (layer 2) and rising moon (fractional layer 2.5)
    local tr = battlefield and battlefield.judgeTransition
    local progress = (tr and tr.progress) or 0
    -- Moon rise parameters from config (all in scaled pixels, applied AFTER bg scaling)
    local cfgMoon = ui and ui.battle and ui.battle.moonRise or {}
    local sunDropPx = cfgMoon.sunDropPx or 120
    local moonRisePx = cfgMoon.riseSpanPx or 100
    local moonExtraStart = cfgMoon.extraStartPx or 150
    local moonFinalLift = (cfgMoon.finalLiftPx ~= nil) and cfgMoon.finalLiftPx or -80
    -- Phase split: Sun moves throughout (0~1), Moon moves in upper range (0.3~1.0)
    local sunPhase = progress                             -- maps 0~1 to 0~1
    local moonPhase = math.max(0, (progress - 0.3) / 0.7) -- maps 0.3~1.0 to 0~1
    -- Sun: descends during first phase
    if bg.layers[2] and bg.layers[2].image then
      local img = bg.layers[2].image
      local iw, ih = img:getWidth(), img:getHeight()
      local sx = bw / (iw > 0 and iw or 1)
      local sy = bh / (ih > 0 and ih or 1)
      local offsetY = sunPhase * sunDropPx * sy
      love.graphics.setColor(1, 1, 1, 1)
      love.graphics.draw(img, bx, by + offsetY, 0, sx, sy)
    end
    -- Moon: rises during second phase (moonPhase > 0)
    local moon = bg.moon and bg.moon.image
    if moon and moonPhase > 0 then
      local iw, ih = moon:getWidth(), moon:getHeight()
      local sx = bw / (iw > 0 and iw or 1)
      local sy = bh / (ih > 0 and ih or 1)
      -- Interpolate from deep start to lifted final using moonPhase
      -- Apply scale to offsets so config values are consistent regardless of panel size
      local startY = (moonExtraStart + moonRisePx) * sy
      local endY = moonFinalLift * sy
      local offsetY = (1 - moonPhase) * startY + moonPhase * endY
      -- Always apply judgement sky shader tint
      local skyCfg = ui and ui.judgementSky
      local sh = (skyCfg and skyCfg.enabled) and getJudgementSkyShader() or nil
      if sh then
        local strengthEase = cfgMoon.strengthEase or 'smoothstep'
        local sVal = moonPhase
        if strengthEase == 'smoothstep' then sVal = sVal * sVal * (3 - 2 * sVal) end
        love.graphics.setShader(sh)
        sh:send('u_strength', sVal)
        sh:send('u_dark', skyCfg.dark or { 0.28, 0.02, 0.05 })
        sh:send('u_mid', skyCfg.mid or { 0.45, 0.08, 0.10 })
        sh:send('u_light', skyCfg.light or { 0.80, 0.35, 0.38 })
        sh:send('u_strengthMul', skyCfg.strengthMul or 1.0)
        sh:send('u_mixKeep', skyCfg.mixKeep or 0.12)
        sh:send('u_blueCut', skyCfg.blueCut or 0.18)
      end
      love.graphics.setColor(1, 1, 1, 1)
      love.graphics.draw(moon, bx, by + offsetY, 0, sx, sy)
      if sh then love.graphics.setShader() end
    end
    -- Clouds (layer 1) behind sun/moon ordering per request (moon should appear in front of sun descent)
    drawBgLayerFit(1)

    -- Remaining ground / foreground layers
    drawBgLayerFit(3)
    drawBgLayerFit(4)

    -- Earthquake Animation (same Z-order as battlefield background)
    if _G.Render2 and _G.Render2.drawEarthquakeAnimation then
      _G.Render2.drawEarthquakeAnimation(area)
    end

    love.graphics.setScissor()
  end
end

-- ============================================================================
-- Helper functions extracted from drawBattlefield to reduce function size
-- (avoids LuaJIT "function too long for return fixup" error)
-- ============================================================================

local _bfShadowSizeCache = {}
local _bfUnitFootprintCache = {}

local function _isMagnusUnit(unit)
  return unit and unit.frameW == 66 and unit.frameH == 32
end

local function _getUnitFootprintPx(unit, shadowCfg)
  if not unit then return 16 end
  if unit.shadowBaseWidth then return unit.shadowBaseWidth end
  local key = tostring(unit.image)
  local cached = _bfUnitFootprintCache[key]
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
  if _isMagnusUnit(unit) then
    local mul = (shadowCfg and shadowCfg.magnusWidthMul) or 0.82
    width = math.max(1, math.floor(width * mul + 0.5))
  end
  _bfUnitFootprintCache[key] = width
  return width
end

local function _getShadowSize(unit, shadowCfg)
  if not unit then return 11, 7 end
  local key = tostring(unit.image)
  local cached = _bfShadowSizeCache[key]
  if cached then return cached.w, cached.h end
  local footprint = _getUnitFootprintPx(unit, shadowCfg)
  local widthMul = (shadowCfg and shadowCfg.widthMul) or 0.75
  if unit.shadowScale then widthMul = widthMul * unit.shadowScale end

  local width = math.floor(footprint * widthMul + 0.5)
  if not unit.shadowScale and ((unit.frameW and unit.frameW >= 48) or (unit.frameH and unit.frameH >= 48)) then
    local largeMul = (shadowCfg and shadowCfg.largeUnitWidthMul) or 1.25
    width = math.floor(width * largeMul + 0.5)
  end
  if shadowCfg and shadowCfg.minWidthPx then width = math.max(width, shadowCfg.minWidthPx) end
  if shadowCfg and shadowCfg.maxWidthPx and shadowCfg.maxWidthPx > 0 then
    width = math.min(width, shadowCfg.maxWidthPx)
  end
  if width % 2 == 0 then
    if (not shadowCfg or not shadowCfg.maxWidthPx or width + 1 <= shadowCfg.maxWidthPx) then
      width = width + 1
    else
      width = math.max(1, width - 1)
    end
  end
  if width < 1 then width = 1 end
  local height = math.floor(width * ((shadowCfg and shadowCfg.heightRatio) or 0.4) + 0.5)
  if shadowCfg and shadowCfg.minHeightPx then height = math.max(height, shadowCfg.minHeightPx) end
  if shadowCfg and shadowCfg.maxHeightPx and shadowCfg.maxHeightPx > 0 then
    height = math.min(height, shadowCfg.maxHeightPx)
  end
  if height % 2 == 0 then
    if (not shadowCfg or not shadowCfg.maxHeightPx or height + 1 <= shadowCfg.maxHeightPx) then
      height = height + 1
    else
      height = math.max(1, height - 1)
    end
  end
  if height < 1 then height = 1 end
  local size = { w = width, h = height }
  _bfShadowSizeCache[key] = size
  return width, height
end

local function _drawUnitShadow(unit, spriteScale, bottomX, bottomY, isDying, alphaMul, shadowCfg)
  if not unit or not spriteScale or spriteScale <= 0 then return end
  local alpha = isDying and ((shadowCfg and shadowCfg.dyingStrength) or (shadowCfg and shadowCfg.strength) or 0.9) or
      ((shadowCfg and shadowCfg.strength) or 0.9)
  if alphaMul then alpha = alpha * alphaMul end
  local yoff = (shadowCfg and shadowCfg.yOffsetPx) or 0
  local widthPx, heightPx = _getShadowSize(unit, shadowCfg)
  local power = unit.shadowPower or ((shadowCfg and shadowCfg.powerDefault) or 2.0)
  Shadow.draw(bottomX, bottomY + yoff, widthPx, heightPx, spriteScale, alpha, nil, power)
end

-- HP bar constants
local _BAR_H = 4
local _BAR_W = 20
local _FILL_INSET = 1

local function _colorForFrac(fr)
  if fr > 0.60 then
    return 0.416, 0.824, 0.541
  elseif fr > 0.30 then
    return 0.890, 0.776, 0.353
  else
    return 0.843, 0.420, 0.482
  end
end

local function _getUnitKey(unit)
  if not unit or not unit.image then return tostring(unit) end
  return tostring(unit.image)
end

local function _computeHeadOffsetPx(unit)
  if not (unit and unit.bounds) then return 0 end
  local y
  if unit.bounds.idle and type(unit.bounds.idle) == 'table' and unit.bounds.idle[1] and unit.bounds.idle[1].y ~= nil then
    y = unit.bounds.idle[1].y
  else
    for _, frs in pairs(unit.bounds) do
      if type(frs) == 'table' and frs[1] and frs[1].y ~= nil then
        y = (y == nil) and frs[1].y or math.min(y, frs[1].y)
      end
    end
  end
  return math.floor((y or 0) + 0.5)
end

local function _getHeadOffsetScaled(unit, drawSize)
  if not (unit and unit.frameH) then return 0 end
  local key = _getUnitKey(unit) .. "|idle1"
  M._headOffsetCache = M._headOffsetCache or {}
  local px = M._headOffsetCache[key]
  if px == nil then
    px = _computeHeadOffsetPx(unit)
    M._headOffsetCache[key] = px
  end
  local ideal = drawSize / (unit.frameH or 32)
  local qScale = math.max(1, math.floor(ideal + 0.5))
  return math.floor(((px or 0) * qScale) + 0.5)
end

local function _computeHeadAnchorPx(unit)
  if not unit then return 0 end
  if not (unit.imageData and unit.quads and unit.quads.idle and unit.quads.idle[1]) then
    return _computeHeadOffsetPx(unit)
  end

  local quad = unit.quads.idle[1]
  local qx, qy, qw, qh = quad:getViewport()
  local idata = unit.imageData
  local maxCount = 0
  local rowCounts = {}

  for y = 0, qh - 1 do
    local cnt = 0
    for x = 0, qw - 1 do
      local _, _, _, a = idata:getPixel(qx + x, qy + y)
      if a and a > 0.05 then cnt = cnt + 1 end
    end
    rowCounts[y] = cnt
    if cnt > maxCount then maxCount = cnt end
  end

  if maxCount <= 0 then
    return _computeHeadOffsetPx(unit)
  end

  local threshold = maxCount * 0.35
  local found
  for y = 0, qh - 2 do
    if (rowCounts[y] or 0) >= threshold and (rowCounts[y + 1] or 0) >= threshold then
      found = y
      break
    end
  end
  if found == nil then
    for y = 0, qh - 1 do
      if (rowCounts[y] or 0) >= threshold then
        found = y
        break
      end
    end
  end

  if found == nil then
    found = _computeHeadOffsetPx(unit)
  end
  return math.floor((found or 0) + 0.5)
end

local function _getHeadAnchorOffsetScaled(unit, drawSize)
  if not (unit and unit.frameH) then return 0 end
  local key = _getUnitKey(unit) .. "|headAnchor|idle1"
  M._headAnchorCache = M._headAnchorCache or {}
  local px = M._headAnchorCache[key]
  if px == nil then
    px = _computeHeadAnchorPx(unit)
    M._headAnchorCache[key] = px
  end
  local ideal = drawSize / (unit.frameH or 32)
  local qScale = math.max(1, math.floor(ideal + 0.5))
  return math.floor(((px or 0) * qScale) + 0.5)
end

local function _isHighRankMageEntity(ent)
  if not ent then return false end
  local sym = ent.sym
  local r = tonumber(ent.rank or 1) or 1
  local sub = ent.subclassKey or ent.subclassName or ent.subclass
  if sym == 'M' and r >= 3 then return true end
  if sub == '대주술사' or sub == '치유술사' or sub == '대사제' or sub == '루나 현자' or sub == '엘프 현자' or sub == '원시법사' or sub == '현자 엘프' or sub == '암흑술사' or sub == '본메이지' or sub == '안틀러' then
    return true
  end
  return false
end

local function _getHpBarHeadOffsetScaled(ent, unit, drawSize)
  if not unit then return 0 end
  if _isHighRankMageEntity(ent) then
    local base = _getHeadAnchorOffsetScaled(unit, drawSize)
    if ent and (ent.subclass == '안틀러' or ent.subclassName == '안틀러' or ent.subclassKey == '안틀러') then
      local extra = math.max(1, math.floor(2 * (drawSize / 32) + 0.5))
      return base - extra
    end
    if ent and (ent.subclass == '리치' or ent.subclassName == '리치' or ent.subclassKey == '리치') then
      local extra = math.max(1, math.floor(1 * (drawSize / 32) + 0.5))
      return base - extra
    end
    if ent and (ent.subclass == '대사제' or ent.subclassName == '대사제' or ent.subclassKey == '대사제') then
      local extra = math.max(1, math.floor(4 * (drawSize / 32) + 0.5))
      return base - extra
    end
    return base
  end
  return _getHeadOffsetScaled(unit, drawSize)
end

local function _drawBar(x, y, frac)
  x = math.floor(x + 0.5)
  y = math.floor(y + 0.5)
  local w, h = _BAR_W, _BAR_H
  love.graphics.setColor(0.133, 0.133, 0.133, 0.6)
  love.graphics.rectangle('fill', x, y, w, h)
  local fw = math.max(0, math.floor(w * math.max(0, math.min(1, frac)) + 0.5))
  local r, g, b = _colorForFrac(frac)
  love.graphics.setColor(r, g, b, 1)
  love.graphics.rectangle('fill', x + _FILL_INSET, y + _FILL_INSET, math.max(0, fw - _FILL_INSET * 2),
    h - _FILL_INSET * 2)
  love.graphics.setColor(1, 1, 1, 1)
end

local function _drawTinyPlus(cx, cy, pixelSize, color, alpha)
  local p = math.max(1, math.floor((pixelSize or 1) + 0.5))
  local r, g, b = (color and color[1]) or 0.55, (color and color[2]) or 0.95, (color and color[3]) or 0.70
  local offs = {
    { 0,  0 },
    { -p, 0 },
    { p,  0 },
    { 0,  -p },
    { 0,  p },
  }
  love.graphics.setBlendMode('add')
  love.graphics.setColor(r, g, b, alpha or 0.7)
  for i = 1, #offs do
    local ox, oy = offs[i][1], offs[i][2]
    local x = math.floor(cx + ox - p / 2 + 0.5)
    local y = math.floor(cy + oy - p / 2 + 0.5)
    love.graphics.rectangle('fill', x, y, p, p)
  end
  love.graphics.setBlendMode('alpha')
  love.graphics.setColor(1, 1, 1, 1)
end

local _healSpriteShader = nil
local function getHealSpriteShader()
  if _healSpriteShader then return _healSpriteShader end
  local code = [[
    extern vec4 u_frameUV;
    extern vec2 u_framePx;
    extern number u_u;
    extern number u_alpha;
    extern vec3 u_color;

    vec4 effect(vec4 color, Image tex, vec2 texCoord, vec2 screenCoord)
    {
      vec4 base = Texel(tex, texCoord);
      if (base.a < 0.08) {
        discard;
      }

      vec2 localUv = (texCoord - u_frameUV.xy) / max(u_frameUV.zw, vec2(0.0001));
      vec2 pix = floor(localUv * u_framePx);
      number sweep = fract(localUv.y * 3.0 + u_u * 2.2);
      number band = smoothstep(0.00, 0.12, sweep) * (1.0 - smoothstep(0.18, 0.34, sweep));
      number sparkleSeed = fract(sin(dot(pix + floor(u_u * 16.0), vec2(12.9898, 78.233))) * 43758.5453);
      number sparkle = step(0.965, sparkleSeed) * smoothstep(0.10, 0.55, localUv.y) * (1.0 - smoothstep(0.98, 1.0, localUv.y));
      number edgePulse = step(0.88, fract((pix.x + pix.y) * 0.25 - u_u * 5.0)) * 0.12;
      number a = clamp((band * 0.55 + sparkle * 0.85 + edgePulse) * u_alpha, 0.0, 0.9) * base.a;
      vec3 col = mix(u_color, vec3(0.95, 1.0, 0.45), sparkle * 0.75);
      return vec4(col, a) * color;
    }
  ]]
  local ok, sh = pcall(love.graphics.newShader, code)
  if ok and sh then _healSpriteShader = sh end
  return _healSpriteShader
end

local function _drawHealSpriteTint(ent, unit, quad, dx, dy, sx, sy)
  if not (ent and ent.healPlus and ent.healPlus.t and ent.healPlus.dur and ent.healPlus.spriteTint) then return false end
  if not (unit and unit.image and quad) then return false end
  local sh = getHealSpriteShader()
  if not sh then return false end

  local u = math.max(0, math.min(1, (ent.healPlus.t or 0) / (ent.healPlus.dur or 0.14)))
  local alpha = (ent.healPlus.spriteAlpha or 0.85) * math.pow(1 - u, 0.45)
  if alpha <= 0.01 then return true end
  local col = ent.healPlus.spriteColor or { 0.38, 1.00, 0.50 }
  local qx, qy, qw, qh = quad:getViewport()
  local iw, ih = unit.image:getWidth(), unit.image:getHeight()
  local oldMode, oldAlpha = love.graphics.getBlendMode()

  love.graphics.setShader(sh)
  sh:send('u_frameUV', { (iw > 0) and (qx / iw) or 0, (ih > 0) and (qy / ih) or 0, (iw > 0) and (qw / iw) or 0, (ih > 0) and (qh / ih) or 0 })
  sh:send('u_framePx', { math.max(1, qw), math.max(1, qh) })
  sh:send('u_u', u)
  sh:send('u_alpha', alpha)
  sh:send('u_color', { col[1] or 0.38, col[2] or 1.0, col[3] or 0.5 })
  love.graphics.setBlendMode('add', 'alphamultiply')
  love.graphics.setColor(1, 1, 1, 1)
  love.graphics.draw(unit.image, quad, dx, dy, 0, sx, sy)
  love.graphics.setBlendMode(oldMode, oldAlpha)
  love.graphics.setShader()
  love.graphics.setColor(1, 1, 1, 1)
  return true
end

_G.__slotDrawHealSpriteTint = _drawHealSpriteTint

local _voltSawShader = nil
local function getVoltSawShader()
  if _voltSawShader then return _voltSawShader end
  local code = [[
    extern vec4 u_frameUV;
    extern vec2 u_framePx;
    extern number u_u;
    extern number u_alpha;

    number colorNear(vec3 a, vec3 b)
    {
      vec3 d = abs(a - b);
      return step(max(max(d.r, d.g), d.b), 0.055);
    }

    vec4 effect(vec4 color, Image tex, vec2 texCoord, vec2 screenCoord)
    {
      vec4 base = Texel(tex, texCoord);
      if (base.a < 0.08) {
        discard;
      }

      vec3 c = base.rgb;
      number sawMask = max(colorNear(c, vec3(0.145, 0.137, 0.133)),
        max(colorNear(c, vec3(0.545, 0.671, 0.765)), colorNear(c, vec3(0.702, 0.827, 0.855))));
      if (sawMask < 0.5) {
        discard;
      }

      vec2 localUv = (texCoord - u_frameUV.xy) / max(u_frameUV.zw, vec2(0.0001));
      vec2 pix = floor(localUv * u_framePx);
      number flickerSeed = fract(sin(dot(pix + floor(u_u * 18.0), vec2(12.9898, 78.233))) * 43758.5453);
      number stripe = step(0.50, fract((pix.x + pix.y * 0.6) * 0.23 + u_u * 9.0));
      number spark = step(0.86, flickerSeed);
      number pulse = 0.55 + 0.45 * step(0.5, fract(u_u * 14.0));
      number lit = clamp((stripe * 0.45 + spark * 0.85) * pulse, 0.0, 1.0);
      vec3 yellow = vec3(0.969, 0.969, 0.341);
      vec3 white = vec3(1.0, 1.0, 1.0);
      vec3 outCol = mix(yellow, white, spark * 0.75);
      return vec4(outCol, clamp((0.55 + lit * 0.45) * u_alpha, 0.0, 1.0) * base.a) * color;
    }
  ]]
  local ok, sh = pcall(love.graphics.newShader, code)
  if ok and sh then _voltSawShader = sh end
  return _voltSawShader
end

local function _isVictorVoltSawWindup(ent)
  if not (ent and ent._pendingDuelistHit and ent._pendingDuelistHit.voltSawWindup and ent.anim) then return false end
  return ent.anim.name == 'attack'
end

local function _drawPixelLightningBolt(cx, topY, endY, pixel, phase, alpha)
  pixel = math.max(1, math.floor((pixel or 2) + 0.5))
  topY = math.floor(topY + 0.5)
  endY = math.floor(endY + 0.5)
  if endY <= topY then return end
  local colors = {
    { 0.969, 0.969, 0.341 },
    { 1.000, 1.000, 1.000 },
  }
  local salt = math.floor((phase or 0) * 24)
  local x = math.floor(cx + ((salt % 3) - 1) * pixel + 0.5)
  local y = topY
  local stepY = pixel * 2
  local oldMode, oldAlpha = love.graphics.getBlendMode()
  love.graphics.setBlendMode('add', 'alphamultiply')
  while y < endY do
    local idx = math.floor((y - topY) / stepY)
    local drift = ((idx + salt) % 3) - 1
    x = x + drift * pixel
    local col = colors[((idx + salt) % 2) + 1]
    love.graphics.setColor(col[1], col[2], col[3], alpha or 0.9)
    love.graphics.rectangle('fill', x, y, pixel, pixel)
    if ((idx + salt) % 4) == 1 then
      love.graphics.rectangle('fill', x + pixel, y, pixel, pixel)
    end
    y = y + pixel
    if y < endY then
      love.graphics.rectangle('fill', x, y, pixel, pixel)
    end
    y = y + pixel
  end
  love.graphics.setBlendMode(oldMode, oldAlpha)
end

local function _drawDescendingPixelLightning(cx, topY, targetY, pixel, u, alpha)
  pixel = math.max(1, math.floor((pixel or 1) + 0.5))
  cx = math.floor(cx + 0.5)
  topY = math.floor(topY + 0.5)
  targetY = math.floor(targetY + 0.5)
  if targetY <= topY then return end

  local headU = math.min(1, u / 0.34)
  local tailU = (u <= 0.34) and 0 or math.min(1, (u - 0.34) / 0.38)
  local headY = topY + (targetY - topY) * headU
  local tailY = topY + (targetY - topY) * tailU
  if headY <= tailY + pixel then return end

  local oldMode, oldAlpha = love.graphics.getBlendMode()
  local oldLine = love.graphics.getLineWidth()
  love.graphics.setBlendMode('add', 'alphamultiply')
  local mainW = math.max(pixel + 1, 3)
  local boltYellow = { 0.968627, 0.968627, 0.341176 } -- #f7f757
  local boltLight = { 1.0, 0.96, 0.38 }
  love.graphics.setLineWidth(mainW)

  local segments = 13
  local prevX, prevY = cx + pixel * 4, topY
  local salt = math.floor(u * 17)
  for i = 1, segments do
    local t = i / segments
    local y = topY + (targetY - topY) * t
    local snap = ((i * 7 + salt) % 5) - 2
    local bend = (((i % 3) - 1) * pixel * 2) + snap * pixel
    local x = cx + bend * (1 - t) + (((i % 2) == 0) and pixel or -pixel)
    if i == segments then x, y = cx, targetY end

    local segMin = math.min(prevY, y)
    local segMax = math.max(prevY, y)
    if segMax >= tailY and segMin <= headY then
      local a = alpha * (0.35 + 0.65 * (1 - math.max(0, tailY - segMin) / math.max(1, targetY - topY)))
      if ((i + salt) % 4) == 0 then
        love.graphics.setColor(boltLight[1], boltLight[2], boltLight[3], a * 0.42)
      else
        love.graphics.setColor(boltYellow[1], boltYellow[2], boltYellow[3], a * 1.08)
      end
      love.graphics.line(math.floor(prevX + 0.5), math.floor(prevY + 0.5), math.floor(x + 0.5), math.floor(y + 0.5))

      if (i % 2) == 1 then
        love.graphics.setColor(boltYellow[1], boltYellow[2], boltYellow[3], a * 0.58)
        local side = ((i + salt) % 2 == 0) and -1 or 1
        local px = math.floor(x + side * (mainW + pixel) + 0.5)
        local py = math.floor(y + 0.5)
        love.graphics.rectangle('fill', px, py, math.max(pixel, 2), pixel)
      end

      if i == 4 or i == 8 then
        local bx = math.floor(x + (((i % 2) == 0) and mainW * 2 or -mainW * 2) + 0.5)
        local by = math.floor(y + 0.5)
        love.graphics.setColor(boltYellow[1], boltYellow[2], boltYellow[3], a * 0.42)
        love.graphics.rectangle('fill', bx, by, mainW, pixel)
      end
    end
    prevX, prevY = x, y
  end

  love.graphics.setLineWidth(oldLine)
  love.graphics.setBlendMode(oldMode, oldAlpha)
end

local function _drawVoltSawCharge(ent, unit, quad, dx, dy, sx, sy, ox, oy)
  if not _isVictorVoltSawWindup(ent) then return false end
  local image = unit and unit.image or unit
  if not (image and quad) then return false end
  local info = ent._pendingDuelistHit or {}
  local holdT = info.windupHoldT or 0
  local holdDur = math.max(0.001, info.windupHoldDur or 0.34)
  local u = math.max(0, math.min(1, holdT / holdDur))
  local alpha = 0.82 + 0.18 * (1 - math.abs(0.5 - ((u * 3) % 1)) * 2)
  local qx, qy, qw, qh = quad:getViewport()
  local iw, ih = image:getWidth(), image:getHeight()
  local sh = getVoltSawShader()
  if sh then
    local oldMode, oldAlpha = love.graphics.getBlendMode()
    love.graphics.setShader(sh)
    sh:send('u_frameUV', { (iw > 0) and (qx / iw) or 0, (ih > 0) and (qy / ih) or 0, (iw > 0) and (qw / iw) or 0, (ih > 0) and (qh / ih) or 0 })
    sh:send('u_framePx', { math.max(1, qw), math.max(1, qh) })
    sh:send('u_u', u)
    sh:send('u_alpha', alpha)
    love.graphics.setBlendMode('add', 'alphamultiply')
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.draw(image, quad, dx, dy, 0, sx, sy, ox or 0, oy or 0)
    love.graphics.setBlendMode(oldMode, oldAlpha)
    love.graphics.setShader()
  end

  local pix = math.max(1, math.floor(math.abs(sx or 1) + 0.5))
  local sawLocalX, sawLocalY = 12.0, 13.0 -- exact #252322 pixel on Victor attack frame 2
  local sawX = dx + (sawLocalX - (ox or 0)) * (sx or 1)
  local sawY = dy + (sawLocalY - (oy or 0)) * (sy or 1)
  local oldMode, oldAlpha = love.graphics.getBlendMode()
  local oldLine = love.graphics.getLineWidth()
  love.graphics.setBlendMode('add', 'alphamultiply')
  love.graphics.setLineWidth(math.max(1, pix))
  local flicker = (math.floor(u * 24) % 2 == 0) and 1.0 or 0.72
  local spread = {
    { 0, 0, 1 },
    { -1, 1, 0 },
    { 1, 1, 0 },
    { 0, 2, 1 },
    { -2, 2, 0 },
    { 2, 3, 0 },
    { 1, 4, 1 },
  }
  for si = 1, #spread do
    local s = spread[si]
    if s[3] == 1 then
      love.graphics.setColor(1, 1, 1, alpha * flicker)
    else
      love.graphics.setColor(0.969, 0.969, 0.341, alpha * flicker)
    end
    love.graphics.rectangle('fill', math.floor(sawX + s[1] * pix + 0.5), math.floor(sawY + s[2] * pix + 0.5), pix, pix)
  end
  love.graphics.setLineWidth(oldLine)
  love.graphics.setBlendMode(oldMode, oldAlpha)
  love.graphics.setColor(1, 1, 1, 1)
  return true
end

_G.__slotDrawVoltSawCharge = _drawVoltSawCharge

local function _drawSkillBar(x, y, frac, opts)
  x = math.floor(x + 0.5)
  y = math.floor(y + 0.5)
  local w, h = _BAR_W, _BAR_H
  love.graphics.setColor(0.133, 0.133, 0.133, 0.6)
  love.graphics.rectangle('fill', x, y, w, h)
  local fw = math.max(0, math.floor(w * math.max(0, math.min(1, frac)) + 0.5))
  if opts and opts.passive then
    love.graphics.setColor(0.890, 0.776, 0.353, 1)
  else
    love.graphics.setColor(0.353, 0.655, 0.890, 1)
  end
  love.graphics.rectangle('fill', x + _FILL_INSET, y + _FILL_INSET, math.max(0, fw - _FILL_INSET * 2),
    h - _FILL_INSET * 2)
  love.graphics.setColor(1, 1, 1, 1)
end

-- ============================================================================
-- End of extracted helper functions
-- ============================================================================

-- ============================================================================
-- Additional drawBattlefield helpers to avoid LuaJIT bytecode limits
-- ============================================================================

local function _drawBattlefieldProjectilesAndVfx(ui, area, battlefield, assets, aSize, shopMode)
  local stoneMode = (ui and ui._stoneMode) or false
  if shopMode or stoneMode then return end
  -- Projectiles (draw on top of units for visibility)
  local archerUnit = assets and assets.units and assets.units.MiniArcherMan
  local defaultArrowScale
  if archerUnit and (archerUnit.frameW or 0) > 0 then
    defaultArrowScale = aSize / (archerUnit.frameW or 32)
  else
    defaultArrowScale = aSize / 32
  end
  if (not shopMode) and battlefield and battlefield.projectiles and assets and assets.projectiles then
    for _, p in ipairs(battlefield.projectiles) do
      if p.alive and (p.kind == 'arrow' or p.kind == 'projectile' or p.kind == 'stinger_needle') then
        if p.asset == 'ObserverLaser' then
          local oldMode, oldAlpha = love.graphics.getBlendMode()
          love.graphics.setBlendMode('alpha')
          local rot = p.rot or 0
          local scale = p.scale or (aSize / 32)
          local sx, sy = p.startX or p.x, p.startY or p.y
          local ex, ey
          local maxLen = 28 * scale
          if p.state == 'dying' then
            local u = math.max(0, math.min(1, (p.laserShrinkT or 0) / (p.laserShrinkDur or 0.16)))
            local hx, hy = p.hitX or p.x, p.hitY or p.y
            local lx, ly = hx - sx, hy - sy
            local len = math.sqrt(lx * lx + ly * ly)
            if len > maxLen and len > 1e-5 then
              sx = hx - lx / len * maxLen
              sy = hy - ly / len * maxLen
            end
            sx = sx + (hx - sx) * u
            sy = sy + (hy - sy) * u
            ex, ey = hx, hy
          elseif p.anchoredLaser then
            ex, ey = p.x, p.y
            local lx, ly = ex - sx, ey - sy
            local len = math.sqrt(lx * lx + ly * ly)
            if len > maxLen and len > 1e-5 then
              sx = ex - lx / len * maxLen
              sy = ey - ly / len * maxLen
            end
          else
            local length = 44 * scale
            ex = p.x + math.cos(rot) * length
            ey = p.y + math.sin(rot) * length
            sx, sy = p.x, p.y
          end
          local lc = p.laserColor
          if lc then
            love.graphics.setColor(lc[1] or 1, lc[2] or 1, lc[3] or 1, lc[4] or 1)
          else
            love.graphics.setColor(0.815686, 0.062745, 0.0, 1.0)
          end
          local thicknessMul = p.laserThickness or 1.2
          local h = math.max(1, math.floor(thicknessMul * scale + 0.5))
          local x0 = math.floor(sx + 0.5)
          local y0 = math.floor(sy + 0.5)
          local x1 = math.floor(ex + 0.5)
          local y1 = math.floor(ey + 0.5)
          if p.laserStyle == 'beholder' or p.laserStyle == 'observer' then
            local beamDx, beamDy = x1 - x0, y1 - y0
            local beamLen = math.sqrt(beamDx * beamDx + beamDy * beamDy)
            if beamLen > 0.01 then
              local nx, ny = -beamDy / beamLen, beamDx / beamLen
              local function drawTaperedBeam(width, r, g, b, a)
                local tipHalf = math.max(0.5, width * 0.16)
                local bodyHalf = width * 0.5
                local endHalf = math.max(0.5, bodyHalf * 0.72)
                local shoulderX, shoulderY = x0 + beamDx * 0.14, y0 + beamDy * 0.14
                local tailX, tailY = x0 + beamDx * 0.86, y0 + beamDy * 0.86
                love.graphics.setColor(r, g, b, a)
                love.graphics.polygon('fill',
                  x0 + nx * tipHalf, y0 + ny * tipHalf,
                  shoulderX + nx * bodyHalf, shoulderY + ny * bodyHalf,
                  tailX + nx * endHalf, tailY + ny * endHalf,
                  x1 + nx * tipHalf, y1 + ny * tipHalf,
                  x1 - nx * tipHalf, y1 - ny * tipHalf,
                  tailX - nx * endHalf, tailY - ny * endHalf,
                  shoulderX - nx * bodyHalf, shoulderY - ny * bodyHalf,
                  x0 - nx * tipHalf, y0 - ny * tipHalf)
              end

              local cr = (lc and lc[1]) or 0.815686
              local cg = (lc and lc[2]) or 0.062745
              local cb = (lc and lc[3]) or 0.0
              local isBeholderBeam = p.laserStyle == 'beholder'
              local outerExtra = isBeholderBeam and 4 or 2
              local outerAlpha = isBeholderBeam and 0.42 or 0.34
              drawTaperedBeam(h + outerExtra, cr * 0.42, cg * 0.35, cb * 0.35, outerAlpha)
              drawTaperedBeam(h, cr, cg, cb, 0.98)

              local oldWidth = love.graphics.getLineWidth()
              local oldStyle = love.graphics.getLineStyle()
              love.graphics.setLineStyle('rough')
              love.graphics.setLineWidth(math.max(1, math.floor(h * 0.32 + 0.5)))
              local core = p.laserCoreColor
              if core then
                love.graphics.setColor(core[1] or 1.0, core[2] or 0.96, core[3] or 0.42, core[4] or 0.95)
              else
                love.graphics.setColor(1.0, 0.38, 0.16, 0.95)
              end
              love.graphics.line(x0, y0, x1, y1)
              love.graphics.setLineWidth(oldWidth)
              love.graphics.setLineStyle(oldStyle)
            end
          else
            local dxLine = math.abs(x1 - x0)
            local dyLine = math.abs(y1 - y0)
            local stepX = (x0 < x1) and 1 or -1
            local stepY = (y0 < y1) and 1 or -1
            local err = dxLine - dyLine
            while true do
              love.graphics.rectangle('fill', x0, y0 - math.floor(h / 2), h, h)
              if x0 == x1 and y0 == y1 then break end
              local e2 = err * 2
              if e2 > -dyLine then
                err = err - dyLine
                x0 = x0 + stepX
              end
              if e2 < dxLine then
                err = err + dxLine
                y0 = y0 + stepY
              end
            end
          end

          love.graphics.setBlendMode(oldMode, oldAlpha)
          love.graphics.setColor(1, 1, 1, 1)
        elseif p.kind == 'stinger_needle' then
          local oldMode, oldAlpha = love.graphics.getBlendMode()
          local oldW = love.graphics.getLineWidth()
          love.graphics.setBlendMode('alpha')
          local rot = p.rot or 0
          local len = math.max(7, math.floor((p.scale or defaultArrowScale or 1) * 7 + 0.5))
          local thick = math.max(1, math.floor((p.scale or defaultArrowScale or 1) * 1.2 + 0.5))
          local cx = math.floor((p.x or 0) + 0.5)
          local cy = math.floor((p.y or 0) + 0.5)
          local dx = math.cos(rot)
          local dy = math.sin(rot)
          local nx = -dy
          local ny = dx
          local tipX = cx + dx * len * 0.55
          local tipY = cy + dy * len * 0.55
          local tailX = cx - dx * len * 0.45
          local tailY = cy - dy * len * 0.45
          love.graphics.setColor(0.22, 0.42, 0.16, p.alpha or 1)
          love.graphics.polygon('fill',
            tipX, tipY,
            tailX + nx * thick, tailY + ny * thick,
            tailX - nx * thick, tailY - ny * thick)
          love.graphics.setLineWidth(math.max(1, thick))
          love.graphics.setColor(0.86, 0.88, 0.83, p.alpha or 1)
          love.graphics.line(tailX, tailY, tipX - dx * 2, tipY - dy * 2)
          love.graphics.setLineWidth(oldW)
          love.graphics.setBlendMode(oldMode, oldAlpha)
          love.graphics.setColor(1, 1, 1, 1)
        else
          local arr = (p.asset and assets.projectiles[p.asset]) or assets.projectiles.HumanArrow
        local totalFrames = (p.animFrames) or (arr and arr.frames) or 1
        local frame = ((p.frame or 1) - 1) % totalFrames + 1
        local quad = arr and arr.quads and arr.quads[frame]
        if quad then
          local scale = p.scale or defaultArrowScale or 1
          local sx = scale
          local sy = scale
          if p.flipX == true then
            sx = -math.abs(sx)
          end
          -- Use tight bounds center as origin to eliminate transparent padding bias
          local b = arr and arr.bounds and arr.bounds[frame]
          local ox, oy
          if b then
            ox = b.x + b.w / 2
            oy = p.opaqueBottomAnchor and (b.y + b.h) or (b.y + b.h / 2)
          else
            local fw = (arr and arr.frameW) or 16
            local fh = (arr and arr.frameH) or 16
            ox = fw / 2
            oy = p.opaqueBottomAnchor and fh or (fh / 2)
          end

          -- Shadow Sorcerer Attack 2 Glow (Idle state only)
          if p.asset == 'ShadowSorcererAttack2' and p.state ~= 'dying' then
            -- #7310ad -> (115, 16, 173) -> (0.451, 0.063, 0.678)
            -- Use additive blend for glow
            local oldMode, oldAlpha = love.graphics.getBlendMode()
            love.graphics.setBlendMode('add')
            love.graphics.setColor(0.451, 0.063, 0.678, 0.8)
            -- Draw slightly larger (1.4x) behind to create a glow effect
            local gScale = 1.4
            if arr and arr.image then
              drawJudgementTinted(arr.image, quad, math.floor(p.x + 0.5), math.floor(p.y + 0.5), sx * gScale, sy * gScale,
                p.rot or 0, nil, battlefield, ox, oy)
            end
            love.graphics.setBlendMode(oldMode, oldAlpha)
          end

          -- Optional per-asset draw offset from config
          local dx = p.x
          local dy = p.y
          do
            local cfg = ui and ui.battle and ui.battle.warlordEffectOffset
            if cfg and p.asset == 'WarlordAttackEffect' then
              dx = dx + (cfg.x or 0)
              dy = dy + (cfg.y or 0)
            end
          end
          love.graphics.setColor(1, 1, 1, p.alpha or 1)
          if arr and arr.image then
            drawJudgementTinted(arr.image, quad, math.floor(dx + 0.5), math.floor(dy + 0.5), sx, sy, p.rot or 0, nil,
              battlefield, ox, oy)
          end
          love.graphics.setColor(1, 1, 1, 1)
        end
      end -- Closes else of ObserverLaser
      end
    end
  end

  -- Draw Precise Mark traveling VFX (moving target marker from archer to enemy)
  if (not shopMode) and battlefield and battlefield.vfx then
    local pix = math.max(1, math.floor(aSize / 32 + 0.5))
    local lenPx = 5
    local thickPx = 1
    local len = lenPx * pix
    local th = thickPx * pix
    for _, eff in ipairs(battlefield.vfx) do
      if eff.kind == 'precisemark_travel' then
        local u = math.max(0, math.min(1, (eff.t or 0) / math.max(eff.dur or 0.22, 0.0001)))
        local earlyU = 0.90
        -- When close to arrival, we'll draw the overlay inline with the enemy and hide the travel box here
        if u < earlyU then
          -- Interpolate center position
          local cx = (eff.sx or 0) + ((eff.tx or 0) - (eff.sx or 0)) * u
          local cy = (eff.sy or 0) + ((eff.ty or 0) - (eff.sy or 0)) * u
          -- Use target size for the marker box; clamp to pixel grid
          local w = math.max(th, math.floor((eff.tw or aSize) + 0.5))
          local h = math.max(th, math.floor((eff.th or aSize) + 0.5))
          local x = math.floor(cx - w / 2 + 0.5)
          local y = math.floor(cy - h / 2 + 0.5)
          local x2 = x + w - th
          local y2 = y + h - th
          -- Mark color: #a7473f
          love.graphics.setColor(0.65490196, 0.27843137, 0.24705882, 1)
          -- Top-left L
          love.graphics.rectangle('fill', x, y, len, th)
          love.graphics.rectangle('fill', x, y, th, len)
          -- Top-right L
          love.graphics.rectangle('fill', x + w - len, y, len, th)
          love.graphics.rectangle('fill', x2, y, th, len)
          -- Bottom-left L
          love.graphics.rectangle('fill', x, y2, len, th)
          love.graphics.rectangle('fill', x, y + h - len, th, len)
          -- Bottom-right L
          love.graphics.rectangle('fill', x + w - len, y2, len, th)
          love.graphics.rectangle('fill', x2, y + h - len, th, len)
          love.graphics.setColor(1, 1, 1, 1)
        end
      end
    end
  end

  -- (Moved) Precise Mark overlay now draws inline with each enemy to match z-order
end

local function _drawBindingCircleRing(eff)
  if not eff then return end
  local dur = math.max(0.001, eff.dur or 1.2)
  local u = math.max(0, math.min(1, (eff.t or 0) / dur))
  local alpha = 0.72 * (1 - math.max(0, (u - 0.70) / 0.30))
  local cx = math.floor((eff.x or 0) + 0.5)
  local cy = math.floor((eff.y or 0) + 0.5)
  local rx = math.max(8, eff.rx or 20)
  local ry = math.max(3, eff.ry or 7)
  local pulse = 1.0 + math.sin(u * math.pi * 4) * 0.06
  local oldBlend = love.graphics.getBlendMode()
  local oldW = love.graphics.getLineWidth()
  love.graphics.setBlendMode('add')
  love.graphics.setColor(0.50, 0.16, 1.00, alpha * 0.22)
  love.graphics.ellipse('fill', cx, cy, rx * pulse, ry * pulse, 32)
  love.graphics.setLineWidth(2)
  love.graphics.setColor(0.78, 0.45, 1.00, alpha)
  love.graphics.ellipse('line', cx, cy, rx * pulse, ry * pulse, 32)
  love.graphics.setLineWidth(1)
  love.graphics.setColor(0.96, 0.82, 1.00, alpha * 0.50)
  love.graphics.ellipse('line', cx, cy, math.max(1, rx * 0.72 * pulse), math.max(1, ry * 0.72 * pulse), 32)
  love.graphics.setLineWidth(oldW or 1)
  love.graphics.setBlendMode(oldBlend)
  love.graphics.setColor(1, 1, 1, 1)
end

local function _drawBindingCircleRingsBehindUnits(battlefield)
  if not (battlefield and battlefield.vfx and #battlefield.vfx > 0) then return end
  for _, eff in ipairs(battlefield.vfx) do
    if eff.kind == 'binding_circle_ring' then
      _drawBindingCircleRing(eff)
    end
  end
end
_G.__slotDrawBindingCircleRingsBehindUnits = _drawBindingCircleRingsBehindUnits

local function _drawBattlefieldVfxEffects(ui, area, battlefield, assets, aSize, eSize, shopMode)
  if shopMode then return end
  if not (battlefield and battlefield.vfx and #battlefield.vfx > 0) then return end
  for _, eff in ipairs(battlefield.vfx) do
    if eff.sprite and eff.sprite ~= 'WoodWardenAttack' and eff.sprite ~= 'EarthCrushProjectile' and eff.sprite ~= 'DownStrikeGround' and eff.sprite ~= 'ArcaneCore' and assets and assets.projectiles and assets.projectiles[eff.sprite] then
      local proj = assets.projectiles[eff.sprite]
      local frame = (eff.anim and eff.anim.frame) or 1
      local quad = proj.quads and proj.quads[frame]
      if quad then
        local x = math.floor(eff.x + 0.5)
        local y = math.floor(eff.y + 0.5)
        local ox = (proj.frameW or 32) / 2
        local oy = (proj.frameH or 32) / 2
        local scale = eff.scale or 2
        local scaleX = ((eff.flipX == true) or ((eff.facing or 1) < 0)) and -scale or scale
        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.draw(proj.image, quad, x, y, 0, scaleX, scale, ox, oy)
      end
    elseif eff.kind == 'darkharvest' then
      local col = (eff.tint or (ui and ui.battle and ui.battle.darkHarvestColor)) or { 0.317, 0.219, 0.345 }
      if eff.particles and #eff.particles > 0 then
        for _, p in ipairs(eff.particles) do
          local age = p.age or 0
          local life = p.life or 0.6
          if age <= life then
            local t = math.max(0, math.min(1, age / life))
            local a = 1.0 - t
            love.graphics.setBlendMode('add')
            love.graphics.setColor(col[1] or 0.7, col[2] or 0.4, col[3] or 1.0, 0.8 * a)
            local sz = math.max(2, (p.size or 1))
            love.graphics.rectangle('fill', math.floor((p.x or 0) - sz / 2 + 0.5), math.floor((p.y or 0) - sz / 2 + 0.5),
              sz, sz)
            love.graphics.setBlendMode('alpha')
          end
        end
        love.graphics.setColor(1, 1, 1, 1)
      end
    elseif eff.kind == 'relentless_burst' then
      local u = math.max(0, math.min(1, (eff.t or 0) / (eff.dur or 0.15)))
      local alpha = 1.0 - u
      local stacks = eff.stacks or 1
      local cx, cy = math.floor(eff.x + 0.5), math.floor(eff.y + 0.5)
      local unitAsset
      if eff.side == 'ally' then
        unitAsset = getUnitForSymbol(assets, eff.sym, eff.rank, eff.subclass)
      else
        if assets and assets.units and eff.skin then unitAsset = assets.units[eff.skin] end
      end
      if unitAsset then
        local b = unitAsset.bounds and unitAsset.bounds.idle and unitAsset.bounds.idle[1]
        if b then
          local isAlly = (eff.side == 'ally')
          local size = isAlly and aSize or eSize
          local scale = size / (unitAsset.frameW or 32)
          local offX = (b.x + b.w * 0.5 - unitAsset.frameW * 0.5) * scale
          local offY = (b.y + b.h * 0.5 - unitAsset.frameH * 0.5) * scale
          cx = cx + offX; cy = cy + offY
        end
      end
      local oldBlend = love.graphics.getBlendMode()
      love.graphics.setBlendMode('add')
      local numSlashes = 1 + math.floor(stacks / 3)
      love.graphics.setLineWidth(1)
      for i = 1, numSlashes do
        local ang = (i * 2.5 + eff.t * 15) % (math.pi * 2)
        local r1 = (6 + stacks * 0.5) * (0.5 + u * 0.5)
        local r2 = r1 + (4 + stacks * 0.3)
        local r_col = 1.0
        local g_col = (stacks >= 7) and 0.8 or 0.4
        local b_col = (stacks >= 7) and 0.4 or 0.1
        love.graphics.setColor(r_col, g_col, b_col, alpha * 0.9)
        love.graphics.line(cx + math.cos(ang) * r1, cy + math.sin(ang) * r1, cx + math.cos(ang) * r2,
          cy + math.sin(ang) * r2)
      end
      local numSparks = 3 + math.floor(stacks / 2)
      for i = 1, numSparks do
        local ang = (i / numSparks) * math.pi * 2 + (eff.t * 5)
        local dist = (8 + stacks * 1.2) * u * 3
        local sx_p = cx + math.cos(ang) * dist
        local sy_p = cy + math.sin(ang) * dist
        love.graphics.setColor(1.0, 0.8, 0.2, alpha)
        local sz = (i % 2 == 0) and 2 or 3
        love.graphics.rectangle('fill', math.floor(sx_p - sz / 2), math.floor(sy_p - sz / 2), sz, sz)
      end
      if stacks >= 5 then
        local sz = math.max(3, math.floor((6 + stacks * 0.6) * (1 - u) + 0.5))
        love.graphics.setColor(1.0, 0.4, 0.0, alpha * 0.45)
        love.graphics.rectangle('fill', math.floor(cx - sz / 2), math.floor(cy - sz / 2), sz, sz)
      end
      love.graphics.setBlendMode(oldBlend)
      love.graphics.setColor(1, 1, 1, 1)
    elseif eff.kind == 'arch_shaman_splash' then
      local dur = math.max(0.001, eff.dur or 0.46)
      local u = math.max(0, math.min(1, (eff.t or 0) / dur))
      local fade = 1 - (u * u * (3 - 2 * u))
      local hitPulse = math.max(0, 1 - (u / 0.18))
      local alpha = math.max(0, fade)
      if alpha > 0.02 and eff.x and eff.y then
        local cx = math.floor(eff.x + 0.5)
        local cy = math.floor(eff.y + 0.5)
        local oldBlend = love.graphics.getBlendMode()
        love.graphics.setBlendMode('add')

        local gold = { 0.976, 0.639, 0.106 } -- #f9a31b
        local amber = { 1.00, 0.50, 0.08 }
        local pale = { 1.00, 0.82, 0.36 }
        local oldW = love.graphics.getLineWidth()

        local coreSize = math.max(3, math.floor(9 - 4 * u + 0.5))
        love.graphics.setColor(pale[1], pale[2], pale[3], math.min(1, 0.45 + hitPulse * 0.75) * alpha)
        love.graphics.rectangle('fill', cx - math.floor(coreSize / 2), cy - math.floor(coreSize / 2), coreSize, coreSize)
        love.graphics.setColor(gold[1], gold[2], gold[3], alpha * 0.34)
        love.graphics.circle('fill', cx, cy, 9 + 3 * hitPulse)

        local ringU = math.min(1, u / 0.82)
        local ringR = math.max(6, math.floor(7 + 19 * (1 - (1 - ringU) * (1 - ringU)) + 0.5))
        love.graphics.setLineWidth(3)
        love.graphics.setColor(gold[1], gold[2], gold[3], alpha * 0.72)
        love.graphics.circle('line', cx, cy, ringR)
        love.graphics.setLineWidth(1)
        love.graphics.setColor(pale[1], pale[2], pale[3], alpha * 0.38)
        love.graphics.circle('line', cx, cy, math.max(4, ringR - 4))

        local secondU = math.max(0, math.min(1, (u - 0.16) / 0.68))
        if secondU > 0 then
          local secondAlpha = (1 - secondU) * alpha * 0.58
          local secondR = math.floor(9 + 15 * secondU + 0.5)
          love.graphics.setLineWidth(2)
          love.graphics.setColor(amber[1], amber[2], amber[3], secondAlpha)
          love.graphics.circle('line', cx, cy, secondR)
        end
        love.graphics.setLineWidth(oldW or 1)

        local motes = {
          { -12, -4, 1 }, { 10, -6, 2 }, { -7, 9, 2 }, { 12, 7, 1 },
          { 0, -13, 1 }, { -14, 2, 2 }, { 6, 13, 1 }, { -2, 12, 2 },
        }
        for i = 1, #motes do
          local m = motes[i]
          local drift = 0.40 + 0.44 * ringU
          local px = math.floor(cx + m[1] * drift + 0.5)
          local py = math.floor(cy + m[2] * drift + 0.5)
          local size = m[3] or 2
          local moteAlpha = alpha * (i % 2 == 0 and 0.62 or 0.80)
          love.graphics.setColor(gold[1], gold[2], gold[3], moteAlpha)
          love.graphics.rectangle('fill', px - math.floor(size / 2), py - math.floor(size / 2), size, size)
          if i % 3 == 0 then
            love.graphics.setColor(pale[1], pale[2], pale[3], moteAlpha * 0.55)
            love.graphics.rectangle('fill', px, py, 1, 1)
          end
        end

        love.graphics.setBlendMode(oldBlend)
        love.graphics.setColor(1, 1, 1, 1)
      end
    elseif eff.kind == 'binding_circle_ring' then
      -- Drawn earlier as ground VFX so enemy sprites render above it.
    elseif eff.kind == 'brace_impact' then
      local u = math.max(0, math.min(1, (eff.t or 0) / (eff.dur or 0.4)))
      local alpha = 1.0 - u
      local scale = (eff.scale or 1.1) * (1.0 + u * 0.5)
      local cx, cy = math.floor(eff.x + 0.5), math.floor(eff.y + 0.5)
      if eff.target and eff.target.alive then
        local tgt = eff.target
        local tUnit
        if tgt.side == 'ally' then
          tUnit = getUnitForSymbol(assets, tgt.sym, tgt.rank, tgt.subclass or tgt.subclassName or tgt.subclassKey)
        else
          if assets and assets.units and tgt.skin then tUnit = assets.units[tgt.skin] end
        end
        if tUnit then
          local b = tUnit.bounds and tUnit.bounds.idle and tUnit.bounds.idle[1]
          if b then
            local tSize = (tgt.side == 'ally') and aSize or eSize
            local tScale = tSize / (tUnit.frameW or 32)
            local offX = (b.x + b.w * 0.5 - tUnit.frameW * 0.5) * tScale
            local offY = (b.y + b.h * 0.5 - tUnit.frameH * 0.5) * tScale
            cx = cx + offX; cy = cy + offY
          end
        end
      end
      local oldBlend = love.graphics.getBlendMode()
      love.graphics.setBlendMode('add')
      love.graphics.setColor(1, 1, 1, alpha * 0.8)
      love.graphics.circle('fill', cx, cy, 8 * scale)
      love.graphics.setColor(0.8, 0.9, 1.0, alpha * 0.6)
      local oldW = love.graphics.getLineWidth()
      love.graphics.setLineWidth(2)
      love.graphics.circle('line', cx, cy, 12 * scale * (0.5 + u * 0.5))
      love.graphics.setLineWidth(oldW)
      for i = 0, 3 do
        local ang = (i / 4) * math.pi * 2 + (u * 0.5)
        local len = 16 * scale * (1 - u * 0.5)
        love.graphics.line(cx + math.cos(ang) * (len * 0.2), cy + math.sin(ang) * (len * 0.2), cx + math.cos(ang) * len,
          cy + math.sin(ang) * len)
      end
      love.graphics.setBlendMode(oldBlend)
      love.graphics.setColor(1, 1, 1, 1)
    elseif eff.kind == 'bash_impact' then
      local u = math.max(0, math.min(1, (eff.t or 0) / (eff.dur or 0.3)))
      local alpha = 1.0 - u
      local cx, cy = math.floor(eff.x + 0.5), math.floor(eff.y + 0.5)
      local unitAsset2
      if assets and assets.units and eff.skin then unitAsset2 = assets.units[eff.skin] end
      if unitAsset2 then
        local b = unitAsset2.bounds and unitAsset2.bounds.idle and unitAsset2.bounds.idle[1]
        if b then
          local isAlly = (eff.side == 'ally')
          local size = isAlly and aSize or eSize
          local scale2 = size / (unitAsset2.frameW or 32)
          cx = cx + (b.x + b.w * 0.5 - unitAsset2.frameW * 0.5) * scale2
          cy = cy + (b.y + b.h * 0.5 - unitAsset2.frameH * 0.5) * scale2
        end
      end
      local oldBlend = love.graphics.getBlendMode()
      love.graphics.setBlendMode('add')
      local sz = math.max(4, math.floor(12 * (1 - u) + 0.5))
      love.graphics.setColor(1, 1, 1, alpha * 0.8)
      love.graphics.rectangle('fill', math.floor(cx - sz / 2), math.floor(cy - sz / 2), sz, sz)
      for i = 1, 4 do
        local ang = (i / 4) * math.pi * 2 + (u * 2)
        local dist = 12 * u
        love.graphics.setColor(1.0, 0.8, 0.2, alpha)
        local ssz = 2
        love.graphics.rectangle('fill', math.floor(cx + math.cos(ang) * dist - ssz / 2),
          math.floor(cy + math.sin(ang) * dist - ssz / 2), ssz, ssz)
      end
      love.graphics.setBlendMode(oldBlend)
      love.graphics.setColor(1, 1, 1, 1)
    elseif eff.kind == 'iron_on' or eff.kind == 'iron_off' then
      local col = eff.col or { 0.78, 0.86, 1.00 }
      local u = math.max(0, math.min(1, (eff.t or 0) / math.max(0.001, eff.dur or 0.25)))
      local r0 = math.max(1, eff.r0 or 4); local r1 = math.max(r0, eff.r1 or (r0 + 12))
      local r, alpha
      if eff.kind == 'iron_on' then
        r = r0 + (r1 - r0) * u; alpha = 0.65 * (1 - u)
      else
        r = r1 - (r1 - r0) * u; alpha = 0.55 * (1 - u)
      end
      if (alpha or 0) > 0.02 and eff.cx and eff.cy then
        love.graphics.setBlendMode('add')
        love.graphics.setColor(col[1] or 0.78, col[2] or 0.86, col[3] or 1.00, alpha)
        local oldw = love.graphics.getLineWidth()
        love.graphics.setLineWidth(1)
        love.graphics.circle('line', math.floor(eff.cx + 0.5), math.floor(eff.cy + 0.5), r)
        love.graphics.setLineWidth(oldw or 1)
        love.graphics.setBlendMode('alpha')
        love.graphics.setColor(1, 1, 1, 1)
      end
    elseif eff.kind == 'roar_shockwave' then
      local u = math.max(0, math.min(1, (eff.t or 0) / math.max(0.001, eff.dur or 0.45)))
      local alpha = 0.8 * (1 - u * u)
      if (alpha or 0) > 0.02 and eff.x and eff.y then
        local cx = math.floor(eff.x + 0.5); local cy = math.floor(eff.y + 0.5)
        local rMax = eff.radius or 16
        love.graphics.setBlendMode('add')

        -- 단조롭고 덜 퍼지는 단일 충격파 링
        local u_ring = math.min(1, u * 1.5)
        if u_ring > 0 and u_ring < 1 then
          local r = u_ring * rMax
          local a = alpha * (1 - u_ring)

          -- 메인 링 (조금 더 굵게)
          love.graphics.setLineWidth(3.0)
          love.graphics.setColor(1.0, 0.9, 0.3, a)
          love.graphics.circle('line', cx, cy, r)

          -- 내부 채우기 (연하게)
          love.graphics.setColor(1.0, 0.8, 0.2, a * 0.12)
          love.graphics.circle('fill', cx, cy, r)
        end

        love.graphics.setLineWidth(1)
        love.graphics.setBlendMode('alpha')
        love.graphics.setColor(1, 1, 1, 1)
      end
    elseif eff.kind == 'healing_aura_pop' then
      local u = math.max(0, math.min(1, (eff.t or 0) / (eff.dur or 0.8)))
      if (eff.t or 0) >= 0 then
        local drift = eff.drift or 16
        local yOff = drift * u
        local alpha = 1.0 - (u * u)
        local scale = eff.scale or 2
        local pSize = math.max(1, math.floor(scale * 1.35))
        local drawX, drawY = tonumber(eff.x), tonumber(eff.y)
        if eff.target and eff.target.alive then
          local unit = eff.target
          local isAlly = (unit.side == 'ally')
          local size = isAlly and aSize or eSize
          local cx = math.floor(unit.x + 0.5)
          local spriteTop
          if isAlly then
            spriteTop = math.floor(unit.y) - math.floor(size / 2)
          else
            spriteTop = math.floor(unit.y + 0.5) - math.floor(size / 2)
          end
          local asset
          if isAlly then
            if assets and assets.units then
              if unit.sym == 'W' then
                local r = tonumber(unit.rank or 1) or 1; if r >= 3 and assets.units.MiniSwordMan03 then
                  asset = assets
                      .units.MiniSwordMan03
                elseif r >= 2 and assets.units.MiniSwordMan02 then
                  asset = assets.units
                      .MiniSwordMan02
                else
                  asset = assets.units.MiniSwordMan
                end
              elseif unit.sym == 'A' then
                local r = tonumber(unit.rank or 1) or 1; if r >= 3 and assets.units.MiniArcherMan03 then
                  asset = assets
                      .units.MiniArcherMan03
                elseif r >= 2 and assets.units.MiniArcherMan02 then
                  asset = assets.units
                      .MiniArcherMan02
                else
                  asset = assets.units.MiniArcherMan
                end
              elseif unit.sym == 'S' then
                local r = tonumber(unit.rank or 1) or 1; if r >= 3 and assets.units.MiniSpearMan03 then
                  asset = assets
                      .units.MiniSpearMan03
                elseif r >= 2 and assets.units.MiniSpearMan02 then
                  asset = assets.units
                      .MiniSpearMan02
                else
                  asset = assets.units.MiniSpearMan
                end
              elseif unit.sym == 'M' then
                local r = tonumber(unit.rank or 1) or 1; if r >= 3 and assets.units['현자 엘프'] then
                  asset = assets.units
                      ['현자 엘프']
                elseif r >= 2 and assets.units['주술사'] then
                  asset = assets.units['주술사']
                else
                  asset = assets
                      .units.MiniMage
                end
              elseif unit.sym == 'H' then
                local r = tonumber(unit.rank or 1) or 1; if r >= 3 and assets.units.MiniHorseMan03 then
                  asset = assets
                      .units.MiniHorseMan03
                elseif r >= 2 and assets.units.MiniHorseMan02 then
                  asset = assets.units
                      .MiniHorseMan02
                else
                  asset = assets.units.MiniHorseMan
                end
              elseif unit.sym == 'D' then
                local r = tonumber(unit.rank or 1) or 1; if r >= 3 and assets.units.WoodWarden then
                  asset = assets.units
                      .WoodWarden
                elseif r >= 2 and assets.units.MiniDuelist02 then
                  asset = assets.units.MiniDuelist02
                else
                  asset =
                      assets.units.MiniDuelist
                end
              end
              if unit.subclass and assets.units[unit.subclass] then asset = assets.units[unit.subclass] end
            end
          else
            if assets and assets.units and unit.skin then asset = assets.units[unit.skin] end
          end
          local headOff = asset and _getHeadOffsetScaled(asset, size) or 0
          local top = spriteTop + headOff
          local GAP_Y = (ui.battle and ui.battle.hpbarGap) or 5
          local BAR_H = 4
          drawX = cx
          drawY = top - (BAR_H + GAP_Y) + 8
          if isAlly and ((unit.rank or 1) >= 3 or unit.subclass == '검황' or unit.subclass == '암흑장군' or unit.subclass == 'WoodWarden') then
            drawY = drawY - BAR_H
          end
          local ox = tonumber(eff.offsetX); local oy = tonumber(eff.offsetY)
          if ox and drawX then drawX = drawX + ox end
          if oy and drawY then drawY = drawY + oy end
        end
        if drawX ~= nil and drawY ~= nil then
          _drawTinyPlus(drawX, drawY - yOff, pSize, eff.color, alpha)
        end
      end
    elseif eff.kind == 'volt_saw_charge' or eff.kind == 'overload_discharge_charge' then
      local dur = math.max(0.001, eff.dur or 0.60)
      local u = math.max(0, math.min(1, (eff.t or 0) / dur))
      local alpha = math.min(1, (1 - math.max(0, u - 0.72) / 0.28)) * 0.95
      local phase = (eff.phase or 0) + (eff.t or 0)
      local isOverload = eff.kind == 'overload_discharge_charge'
      local pix = 1
      local cx = eff.x or 0
      local cy = eff.y or 0
      local skyY = math.floor(((area and area.y) or 0) + 2)
      _drawDescendingPixelLightning(cx, skyY, cy, pix, u, alpha)
      local oldMode, oldAlpha = love.graphics.getBlendMode()
      love.graphics.setBlendMode('add', 'alphamultiply')
      local flicker = (math.floor(phase * 18) % 2 == 0) and 1.0 or 0.72
      local spread = {
        { 0, 0, 0 },
        { -2, 1, 0 },
        { 2, -1, 1 },
        { -4, -1, 0 },
        { 4, 1, 0 },
        { -1, -3, 1 },
        { 3, -3, 0 },
        { -5, 3, 1 },
        { 5, -2, 1 },
      }
      for si = 1, #spread do
        local s = spread[si]
        if s[3] == 1 then
          if isOverload then
            love.graphics.setColor(1.0, 0.96, 0.38, alpha * flicker * 0.42)
          else
            love.graphics.setColor(1, 1, 1, alpha * flicker)
          end
        else
          love.graphics.setColor(0.968627, 0.968627, 0.341176, alpha * flicker)
        end
        love.graphics.rectangle('fill', math.floor(cx + s[1] + 0.5), math.floor(cy + s[2] + 0.5), pix, pix)
      end
      love.graphics.setBlendMode(oldMode, oldAlpha)
      love.graphics.setColor(1, 1, 1, 1)
    elseif eff.kind == 'down_strike_slash' then
      local dur    = eff.dur or 0.55
      local u      = math.max(0, math.min(1, (eff.t or 0) / math.max(0.001, dur)))
      local cx     = math.floor((eff.x or 0) + (eff.vx or 110) * (eff.t or 0) + 0.5)
      local cy     = math.floor((eff.y or 0) + 0.5)
      local facing = eff.facing or 1
      local alpha  = math.max(0, (1 - u) ^ 1.4)
      if alpha > 0.02 then
        -- Pixel-art slash (asset-free): tapered blade with edge colors + tip sparks.
        -- 중심선은 원래 벡터 슬래시 각도(-pi*0.30)를 유지하고,
        -- 두께는 중심선의 법선(수직 방향)으로 채워서 "막대기" 느낌을 줄입니다.
        love.graphics.push()
        love.graphics.setBlendMode('add')

        local pix          = 1
        local baseLen      = 18
        local len          = math.max(6, math.floor(baseLen * (1 - u * 0.20) + 0.5))

        -- DownStrike: blade points slightly downward in screen space.
        local ang          = math.pi * 0.30 * facing
        local dirx, diry   = math.cos(ang), math.sin(ang)
        local perpx, perpy = -diry, dirx -- 법선(단위벡터)

        local colCore      = { 1.00, 0.95, 0.55 }
        local colEdgeL     = { 0.70, 0.60, 0.10 }
        local colEdgeR     = { 0.95, 0.85, 0.30 }

        for i = 0, len - 1 do
          local t = i / math.max(1, len - 1) -- 0: rear, 1: tip
          local frontFade = t ^ 0.55
          local rearFade = (1 - t) ^ 0.60
          local segA = alpha * (0.25 + 0.75 * rearFade) * (0.85 + 0.15 * (1 - frontFade))

          -- 뒤(시작)에서 살짝 두껍고, 끝(팁)에서 가늘게 (2->1 테이퍼)
          local w = math.max(1, math.floor(2 - t + 0.5))

          local sx = cx + dirx * i
          local sy = cy + diry * i
          local ix = math.floor(sx + 0.5)
          local iy = math.floor(sy + 0.5)

          for off = -w, w do
            local ox = math.floor(perpx * off + 0.5)
            local oy = math.floor(perpy * off + 0.5)
            local px = ix + ox
            local py = iy + oy

            local c
            if off == 0 then
              c = colCore
            elseif off < 0 then
              c = colEdgeL
            else
              c = colEdgeR
            end

            local oa = segA * (off == 0 and 1.00 or 0.72)
            -- 가장자리만 남기고 내부를 살짝 비워서 더 '칼날' 같게
            if (off ~= 0) and (w >= 2) and (math.abs(off) == w) and (t > 0.35) then
              oa = oa * 0.85
            end

            if oa > 0.02 then
              love.graphics.setColor(c[1], c[2], c[3], oa)
              love.graphics.rectangle('fill', px, py, pix, pix)
            end
          end

          -- 내부 하이라이트(1픽셀 스트라이프)
          if (i % 2 == 0) and (segA > 0.05) then
            local hlOff = 1
            if facing < 0 then hlOff = -1 end
            local ox = math.floor(perpx * hlOff + 0.5)
            local oy = math.floor(perpy * hlOff + 0.5)
            local px = ix + ox
            local py = iy + oy
            love.graphics.setColor(colEdgeR[1], colEdgeR[2], colEdgeR[3], segA * 0.45)
            love.graphics.rectangle('fill', px, py, pix, pix)
          end

          -- 뒤쪽 잔흔(짧은 파편) - "막대"의 단조로움을 끊기
          if (u < 0.75) and (i % 4 == 0) and (t < 0.65) then
            local sparkX = ix + math.floor(perpx * (-(w)) * 0.7 + 0.5)
            local sparkY = iy + math.floor(perpy * (-(w)) * 0.7 + 0.5)
            local a2 = alpha * (0.15 + 0.25 * rearFade)
            if a2 > 0.02 then
              love.graphics.setColor(colEdgeL[1], colEdgeL[2], colEdgeL[3], a2)
              love.graphics.rectangle('fill', sparkX, sparkY, pix, pix)
            end
          end
        end

        -- Tip cap & tiny impact sparks
        local tipI = len - 1
        local tx = cx + dirx * tipI
        local ty = cy + diry * tipI
        local tipX = math.floor(tx + 0.5)
        local tipY = math.floor(ty + 0.5)

        love.graphics.setColor(colCore[1], colCore[2], colCore[3], alpha * 0.92)
        love.graphics.rectangle('fill', tipX, tipY, pix * 2, pix * 2)

        if u < 0.70 then
          local sparkA = alpha * (1 - u) * 0.75
          if sparkA > 0.02 then
            -- sparks around tip, in deterministic stepped offsets
            local sparkOffs = {
              { 0, 0 }, { 1, -1 }, { -1, -2 }, { 2, -2 }, { -2, -1 },
              { 1, 0 }, { -1, -1 },
            }
            for si, sp in ipairs(sparkOffs) do
              local px = tipX + sp[1] * facing + math.floor(perpx * (si % 2) + 0.5)
              local py = tipY + sp[2] + math.floor(perpy * (si % 3) + 0.5)
              local a = sparkA * (0.9 - (si - 1) * 0.08)
              if a > 0.02 then
                local c = (si % 2 == 0) and colEdgeR or colCore
                love.graphics.setColor(c[1], c[2], c[3], a)
                love.graphics.rectangle('fill', px, py, pix, pix)
              end
            end
          end
        end

        love.graphics.setBlendMode('alpha')
        love.graphics.pop()
        love.graphics.setColor(1, 1, 1, 1)
      end
    elseif eff.kind == 'riposte_chop' then
      local col = eff.col or { 0.78, 0.86, 1.00 }
      local u = math.max(0, math.min(1, (eff.t or 0) / math.max(0.001, eff.dur or 0.14)))
      local alpha = 0.95 * (1 - u * u)
      if alpha > 0.02 and eff.x and eff.y then
        local cx = math.floor(eff.x + 0.5); local cy = math.floor(eff.y + 0.5)
        local ang = eff.ang or (-math.pi * 0.25); local len = eff.len or 18
        local baseW = eff.w or 3
        local w = math.max(1, math.floor(baseW * (1 - 0.6 * u) + 0.5))
        local halfW = math.max(1, math.floor(w / 2 + 0.5))
        love.graphics.push(); love.graphics.translate(cx, cy); love.graphics.rotate(ang)
        love.graphics.setBlendMode('add')
        love.graphics.setColor(col[1], col[2], col[3], alpha)
        local L2 = math.floor(len / 2 + 0.5)
        love.graphics.polygon('fill', -L2, 0, 0, -halfW, L2, 0, 0, halfW)
        love.graphics.setColor(col[1], col[2], col[3], alpha * 0.45)
        local glowW = halfW + 1
        love.graphics.polygon('fill', -L2, 0, 0, -glowW, L2, 0, 0, glowW)
        love.graphics.setBlendMode('alpha'); love.graphics.pop(); love.graphics.setColor(1, 1, 1, 1)
      end
    elseif eff.kind == 'earth_smash' then
      local u = math.max(0, math.min(1, (eff.t or 0) / math.max(0.001, eff.dur or 0.50)))
      local alpha = 1 - u
      if alpha > 0 and eff.x and eff.y then
        local cx = math.floor(eff.x + 0.5); local cy = math.floor(eff.y + 0.5)
        love.graphics.setBlendMode('add')
        for i = 1, 3 do
          local t_ring = math.max(0, math.min(1, u * 1.5 - (i - 1) * 0.25))
          if t_ring > 0 and t_ring < 1 then
            local radius = t_ring * 48; local rAlpha = (1 - t_ring) * alpha
            love.graphics.setColor(0.85, 0.70, 0.45, rAlpha * 0.75)
            love.graphics.setLineWidth(3 * (1 - t_ring) + 1); love.graphics.circle('line', cx, cy, radius)
            love.graphics.setColor(0.80, 0.65, 0.40, rAlpha * 0.25); love.graphics.circle('fill', cx, cy, radius)
          end
        end
        love.graphics.setLineWidth(1); love.graphics.setBlendMode('alpha'); love.graphics.setColor(1, 1, 1, 1)
      end
    elseif eff.kind == 'riposte_hit' then
      local col = eff.col or { 0.78, 0.86, 1.00 }
      local u = math.max(0, math.min(1, (eff.t or 0) / math.max(0.001, eff.dur or 0.20)))
      local r0 = math.max(1, eff.r0 or 3); local r1 = math.max(r0, eff.r1 or 10)
      local r = r0 + (r1 - r0) * u; local alpha = 0.85 * (1 - u)
      if alpha > 0.02 and eff.x and eff.y then
        love.graphics.setBlendMode('add')
        love.graphics.setColor(col[1], col[2], col[3], alpha)
        local oldw = love.graphics.getLineWidth(); love.graphics.setLineWidth(1)
        love.graphics.circle('line', math.floor(eff.x + 0.5), math.floor(eff.y + 0.5), r)
        love.graphics.setLineWidth(oldw or 1); love.graphics.setBlendMode('alpha'); love.graphics.setColor(1, 1, 1, 1)
      end
    elseif eff.kind == 'sanctified_flash' then
      local u = math.max(0, math.min(1, (eff.t or 0) / math.max(0.001, eff.dur or 0.40)))
      local alpha
      if u < 0.20 then
        alpha = u / 0.20
      elseif u < 0.80 then
        alpha = 1.0
      else
        alpha = (1.0 - u) / 0.20
      end
      alpha = math.max(0, math.min(1, alpha * 0.98))
      if alpha > 0.02 and eff.x and eff.y then
        local cx = math.floor(eff.x + 0.5); local cy = math.floor(eff.y + 0.5)
        local len = eff.len; local th = eff.th
        if not (len and th) then
          local S = math.max(16, math.floor((eff.s or aSize) + 0.5))
          len     = math.max(8, math.floor(S * 0.34 + 0.5))
          th      = math.max(3, math.floor(S * 0.14 + 0.5))
          if th > len then th = math.max(2, len - 1) end
        end
        love.graphics.setBlendMode('alpha'); love.graphics.setColor(1, 1, 1, alpha)
        love.graphics.rectangle('fill', cx - len, cy - math.floor(th / 2), len * 2 + 1, th)
        love.graphics.rectangle('fill', cx - math.floor(th / 2), cy - len, th, len * 2 + 1)
        love.graphics.setBlendMode('alpha'); love.graphics.setColor(1, 1, 1, 1)
      end
    end
  end
end

local function _drawBattlefieldBossHpOverlay(ui, area, battlefield, shopMode, BAR_H, FILL_INSET)
  -- Boss HP overlay: draw a long centered bar and name during boss waves (10, 20, 30, ...)
  -- 요구사항 추가: 보스 웨이브에서도 전투 시작 직후에는 "웨이브 N" 라벨이 먼저 나오고,
  -- 라벨이 사라진 뒤(hideAfterSec 경과 후)에 보스 체력바 표시.
  local bf = battlefield
  local isBossWave = bf and bf.wave and ((bf.wave.id or 0) % 10 == 0) and (bf.mode == 'battle')
  if (not shopMode) and isBossWave then
    local showBossBar = true
    do
      local st = ui._waveStartLabel
      -- Wave 라벨 숨김 시간과 동일한 설정 사용 (waveLabel.hideAfterSec)
      local hideAfter = (ui and ui.waveLabel and ui.waveLabel.hideAfterSec)
          or (ui and ui.waveCounter and ui.waveCounter.hideAfterSec)
          or 5.0
      local now = love.timer.getTime()
      if st and st.waveId == (bf.wave.id or 0) and st.startT then
        local elapsed = now - st.startT
        if elapsed < hideAfter then
          showBossBar = false -- 아직 웨이브 라벨 표시중 → 보스 체력바 지연
        end
      end
    end
    if showBossBar then
      -- Find boss enemies (marked in presets). Support multiple by summing HP; use first name.
      local totalHP, totalMax, bossName = 0, 0, nil
      if bf and bf.enemies then
        for _, e in ipairs(bf.enemies) do
          if e.alive and not e.dying and (e.isBoss == true) then
            totalHP = totalHP + (e.hp or 0)
            totalMax = totalMax + (e.maxhp or e.hp or 0)
            if not bossName then bossName = lang.getEnemyName(e.kind, e.displayName, _G.currentGameLang or 'ko') end
          end
        end
      end
      if totalMax > 0 then
        local frac = math.max(0, math.min(1, totalHP / totalMax))
        -- Config-driven geometry and styling
        local cfg = ui and ui.bossBar or {}
        local W = math.max(60, math.floor(area.w * 0.60 + 0.5))
        local H = math.max(BAR_H, 8)
        local cx = area.x + math.floor(area.w / 2 + 0.5)
        local cyBase = area.y + math.floor(area.h * 0.50 + 0.5)
        local cy = cyBase + (cfg.yOffsetPx or -120)
        local x = math.floor(cx - W / 2 + 0.5)
        local y = math.floor(cy - H / 2 + 0.5)
        -- Background (border removed per request to eliminate faint white halo)
        love.graphics.setColor(0.10, 0.10, 0.10, 0.70)
        love.graphics.rectangle('fill', x, y, W, H)
        -- Fill (fixed color from config, ignoring gradient)
        local fw = math.max(0, math.floor(W * frac + 0.5))
        local col = cfg.color or { 1, 0, 0, 1 }
        local r, g, b, a = col[1] or 1, col[2] or 0, col[3] or 0, col[4] or 1
        love.graphics.setColor(r, g, b, a)
        love.graphics.rectangle('fill', x + FILL_INSET, y + FILL_INSET, math.max(0, fw - FILL_INSET * 2),
          H - FILL_INSET * 2)
        love.graphics.setColor(1, 1, 1, 1)
        -- Boss name above bar (centered)
        do
          local name = bossName or 'Boss'
          local font = ui.fontTitle or love.graphics.getFont()
          if font then love.graphics.setFont(font) end
          local tw = font and font:getWidth(name) or 0
          local th = font and font:getHeight() or 0
          local nx = math.floor(cx - tw / 2 + 0.5)
          local gap = cfg.nameGapPx or 10
          local ny = y - math.floor(th + gap + 0.5) -- configurable gap above bar
          -- Thin outline for readability
          love.graphics.setColor(0, 0, 0, 0.70)
          love.graphics.print(name, nx - 1, ny)
          love.graphics.print(name, nx + 1, ny)
          love.graphics.print(name, nx, ny - 1)
          love.graphics.print(name, nx, ny + 1)
          love.graphics.setColor(0.95, 0.95, 0.95, 1)
          love.graphics.print(name, nx, ny)
          love.graphics.setColor(1, 1, 1, 1)
        end
      end
    end
  end
end

local function _drawBattlefieldDebugHUD(ui, area, battlefield, shopMode)
  if false then
  -- Debug HUD: show 3★ skill states when toggled (F2)
  if (not shopMode) and battlefield and battlefield.debugSkillHUD == true then
    local ox = area.x + 8
    local oy = area.y + 8
    love.graphics.setFont(ui.font)
    love.graphics.setColor(0.95, 0.95, 0.75, 1)
    love.graphics.print("[DEBUG] 3★ Skill States", ox, oy)
    local y = oy + ui.font:getHeight() + 2
    for _, a in ipairs(battlefield.allies or {}) do
      if a.alive and (a.rank or 1) >= 3 and a.skill then
        local name = (a.subclassName or a.subclass or a.sym or "?")
        local kind = a.skill.kind or "?"
        local line
        if kind == 'ShieldWall' or kind == 'CounterStance' then
          local cd = string.format("cd:%0.1f/%0.1f", (a.skill.cdT or 0), (a.skill.cd or 6.0))
          local act = a.skill.active and "ACTIVE" or "idle"
          local at = a.skill.active and string.format(" t:%0.1f/%0.1f", (a.skill.activeT or 0), (a.skill.dur or 2.0)) or
              ""
          local label = (kind == 'CounterStance') and 'CounterStance' or 'ShieldWall'
          line = string.format("%s | %s | %s%s", tostring(name), label, cd, at)
          if a.skill.active then line = line .. " | " .. act end
        elseif kind == 'DarkHarvest' then
          local cd = string.format("cd:%0.1f/%0.1f", (a.skill.cdT or 0), (a.skill.cd or 6.0))
          local rd = a.skill.ready and "READY" or "charging"
          line = string.format("%s | DarkHarvest | %s | %s", tostring(name), cd, rd)
        elseif kind == 'HolyWardAura' then
          local r = a.auraRadius or 120
          local dr = (a.auraDR or 0) * 100
          line = string.format("%s | HolyWardAura | radius:%d | DR:%d%%", tostring(name), r, math.floor(dr + 0.5))
        else
          line = string.format("%s | %s", tostring(name), tostring(kind))
        end
        love.graphics.print(line, ox, y)
        y = y + ui.font:getHeight() + 1
      end
    end
    love.graphics.setColor(1, 1, 1, 1)
  end
  end
end

function M.drawBattlefield(ui, area, battlefield, assets, showJudgementHud)
  local shopMode = (ui and ui._shopMode) or false
  local stoneMode = (ui and ui._stoneMode) or false
  -- Panel frame only (no inner fill); background image provides the scene
  -- M.drawPanel(ui, area.x, area.y, area.w, area.h, 10) -- Removed: battlefield renders directly on background

  if not battlefield then return end

  -- One-shot camera shake (vertical) for heavy hits (e.g., Blood Price)
  local camJY = 0
  do
    local s = battlefield.cameraShake
    if s and s.t and s.dur and s.ampY then
      local u = math.max(0, math.min(1, (s.t or 0) / math.max(0.001, s.dur or 0.12)))
      local amp = math.floor(((s.ampY or 2) * (1 - u)) + 0.5)
      if amp > 0 then
        local togg = (math.floor((s.t or 0) * 60) % 2 == 0) and -1 or 1
        camJY = amp * togg
      end
    end
  end
  if camJY ~= 0 then
    love.graphics.push()
    love.graphics.translate(0, camJY)
  end

  -- Draw background scaled to fill the battlefield panel (hidden in shop mode or stone mode)
  if not (shopMode or stoneMode) then
    drawBattlefieldBackground(ui, area, battlefield, assets)
  end
  -- (Removed prime_panelImpact VFX; ripple handled directly in main.lua panel draw)
  -- (Battlefield section/shop icons are drawn earlier from main.lua for z-order control)
  -- Full-screen heart overlay (in front of battlefield1 and mainbackground)
  do
    local heart = assets and assets.ui and assets.ui.battlefieldHeart
    local rope  = assets and assets.ui and assets.ui.battlefieldHeartRope
    if heart or rope then
      local ox = 0
      local oy = 0
      -- Horizontal jiggle only for heart, not for rope
      if ui and ui.slot and ui.slot.heartAnimX then
        ox = math.floor((ui.slot.heartAnimX or 0) + 0.5)
      end
      -- Idle vertical bobbing (integer snap)
      do
        local idle = ui and ui.heartIdle
        if idle and idle.ampPx and idle.freq then
          local t = love.timer and love.timer.getTime and love.timer.getTime() or 0
          oy = math.floor((idle.ampPx or 0) * math.sin(2 * math.pi * (idle.freq or 0.6) * t) + 0.5)
        end
      end
      -- Static overlay offsets from config
      local oCfg = ui and ui.heartOverlay or {}
      local oxx = math.floor((oCfg.xOffsetPx or 0) + 0.5)
      local oyy = math.floor((oCfg.yOffsetPx or 0) + 0.5)
      local drawXHeart = ox + oxx
      local drawY = oy + oyy
      -- Remove heart.png and heartrope.png from the game screen (do not draw)

      -- heartNumber drawing moved to AFTER maxunit.png so it appears on top
    end
  end

  -- Fireman full-screen background overlay (in front of battlefield1 and mainbackground)
  -- Hide in shop mode or stone mode.
  if not (shopMode or stoneMode) then
    do
      local img = assets and assets.ui and assets.ui.firemanBackground
      if img then
        love.graphics.setColor(1, 1, 1, 1)
        -- Image is authored at virtual size; apply synchronized horizontal shake if present
        local ox = 0
        if ui and ui.firemanShake and ui.firemanShake.jx then ox = ui.firemanShake.jx or 0 end

        -- Check if max units reached for pulsing zoom effect
        local isMax = false
        if battlefield and ui and ui.maxUnit then
          local count = (battlefield.getOwnedUnitCount and battlefield:getOwnedUnitCount()) or 0
          local maxv = 5 + (Upgrade.getMaxUnitBonus and Upgrade.getMaxUnitBonus() or 0)
          if count > maxv then
            isMax = true
          end
        end

        -- Disable pulse if core selection modal is active
        if ui and ui._coreSelect and ui._coreSelect.active then isMax = false end

        if isMax then
          -- Calculate visible bounds if not cached to center the pulse on the sprite content
          ui._firemanBounds = ui._firemanBounds or nil
          local idata = assets and assets.ui and assets.ui.firemanBackgroundData
          if (not ui._firemanBounds) then
            local cx, cy
            if idata then
              local iw, ih = idata:getWidth(), idata:getHeight()
              local minX, maxX, minY, maxY = iw, -1, ih, -1
              local alphaThreshold = 0.05
              -- Scan pixels to find visible region
              for y = 0, ih - 1 do
                for x = 0, iw - 1 do
                  local _, _, _, a = idata:getPixel(x, y)
                  if a > alphaThreshold then
                    if x < minX then minX = x end
                    if x > maxX then maxX = x end
                    if y < minY then minY = y end
                    if y > maxY then maxY = y end
                  end
                end
              end
              if maxX >= minX and maxY >= minY then
                cx = (minX + maxX) / 2
                cy = (minY + maxY) / 2
              end
            end
            -- Fallback to image center if no data or empty
            if not cx then
              local w, h = img:getDimensions()
              cx, cy = w * 0.5, h * 0.5
            end
            ui._firemanBounds = { cx = cx, cy = cy }
          end

          local t = love.timer.getTime()
          local scaleBase = 1.0
          local scaleAmp = 0.06 -- Increased from 0.025 to 0.06 for more visible pulse
          local scaleSpeed = 10.0
          local s = scaleBase + math.sin(t * scaleSpeed) * scaleAmp

          local cx = math.floor(ui._firemanBounds.cx)
          local cy = math.floor(ui._firemanBounds.cy)

          -- Draw scaled around the visible center
          love.graphics.draw(img, math.floor(ox + cx), math.floor(cy), 0, s, s, cx, cy)
        else
          love.graphics.draw(img, ox, 0)
        end
      end
    end
  end

  -- (removed old full-screen heart draw; heart icon will be drawn later with unit pixel scale)

  -- Battlefield title overlay image (full-screen, on top of battlefield background)
  do
    local img = assets and assets.ui and assets.ui.battlefieldTitle
    if img then
      love.graphics.setColor(1, 1, 1, 1)
      -- Image size equals virtual screen size; draw at origin without scaling
      love.graphics.draw(img, 0, 0)
    end
  end

  -- Wave counter overlay (full-screen GUI). Hidden in shop mode or stone mode.
  if not (shopMode or stoneMode) then
    do
      local img = assets and assets.ui and assets.ui.waveCounter
      if img then
        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.draw(img, 0, 0)
        -- Precise 배치: wavecounter.png 의 실제 불투명(알파 > threshold) 영역을 계산한 뒤 그 내부에 숫자들을 배치.
        -- 최초 1회 계산 후 캐시 (ui._waveCounterBounds)
        ui._waveCounterBounds = ui._waveCounterBounds or nil
        local idata = assets and assets.ui and assets.ui.waveCounterData -- (현재 assets.lua 에서 ImageData 로드 없음; 추후 추가 가능)
        if (not ui._waveCounterBounds) then
          local iw, ih = img:getWidth(), img:getHeight()
          local minX, maxX, minY, maxY = iw, -1, ih, -1
          local alphaThreshold = 0.05
          if idata then
            -- 모든 픽셀 스캔 (이미지 크기가 화면과 동일하므로 1회 비용 허용). 필요 시 step 샘플링 적용 가능.
            for y = 0, ih - 1 do
              for x = 0, iw - 1 do
                local _, _, _, a = idata:getPixel(x, y)
                if a and a > alphaThreshold then
                  if x < minX then minX = x end
                  if x > maxX then maxX = x end
                  if y < minY then minY = y end
                  if y > maxY then maxY = y end
                end
              end
            end
          end
          if maxX < minX or maxY < minY then
            -- 투명 픽셀만 있거나 ImageData 없음: 전체 이미지 사용
            minX, minY, maxX, maxY = 0, 0, iw - 1, ih - 1
          end
          ui._waveCounterBounds = { minX = minX, maxX = maxX, minY = minY, maxY = maxY, iw = iw, ih = ih }
        end
        local b = ui._waveCounterBounds
        if b then
          local bf = battlefield
          -- 표시 웨이브: 진행 중(active=true)이면 현재 id, 끝난 직후(active=false)이면 다음 id 미리 표시.
          -- 단, 게임 오버 상태라면 다음 웨이브로 넘어가지 않고 현재 웨이브에 머문다.
          local wid = bf and bf.wave and tonumber(bf.wave.id or 0) or 0
          local active = bf and bf.wave and bf.wave.active == true
          local curWave = (active and wid or (wid + 1))
          if bf and bf.gameOver then curWave = wid end
          if curWave < 1 then curWave = 1 end
          local diff = bf and tonumber(bf.difficulty or 1) or 1
          local displayMaxWaveMap = (ui and ui.waveCounter and ui.waveCounter.difficultyMaxWaves) or
              { [1] = 10, [2] = 20, [3] = 30 }
          local displayMaxWave = displayMaxWaveMap[diff] or 10
          if curWave > displayMaxWave then curWave = displayMaxWave end
          local font = (ui and ui.fontTitle) or (ui and ui.font) or love.graphics.getFont()
          if font then love.graphics.setFont(font) end
          local boundsW = (b.maxX - b.minX + 1)
          local boundsH = (b.maxY - b.minY + 1)
          local centerX = math.floor((b.minX + b.maxX) / 2 + 0.5)
          local centerY = math.floor((b.minY + b.maxY) / 2 + 0.5)
          -- 숫자 행: 전체 10칸 기준의 간격은 그대로 유지하고, 가운데를 기준으로 좌우 2개씩만 노출 (총 5칸).
          -- 왼쪽은 이전 웨이브, 오른쪽은 다음 웨이브. 1보다 작은 값은 공백으로 둔다.
          local cfgWC = (ui and ui.config and ui.config.waveCounter) or (ui and ui.waveCounter) or
              { spacing = 0, offsetX = 0, offsetY = 0, slideDuration = 0.30, scaleCurrent = 2, scaleOther = 1 }
          local maxSlots = 10
          local midSlot = math.floor(maxSlots / 2) + 1 -- 6
          local slotW = boundsW / maxSlots
          -- Visible window width (odd number). Default = 5 (current ±2)
          local visSlots = math.max(1, (cfgWC.visibleSlots or 5))
          if (visSlots % 2) == 0 then visSlots = visSlots + 1 end
          local halfRange          = math.floor(visSlots / 2)
          local rowY               = math.floor(centerY + boundsH * 0.18 + 0.5) + (cfgWC.offsetY or 0) -- 중앙 아래 약간
          local numberColorCurrent = (cfgWC.colorCurrent) or { 0.90, 0.92, 0.95, 1.0 }
          local numberColorOther   = (cfgWC.colorOther) or { 0.65, 0.67, 0.70, 0.85 }
          -- Slide animation when wave increments: row smoothly moves right->left by one slot
          ui._waveSlide            = ui._waveSlide or
              { cur = curWave, prev = curWave, active = false, startT = 0, dur = (cfgWC.slideDuration or 0.30) }
          local now                = love.timer.getTime()
          if curWave ~= ui._waveSlide.cur then
            if curWave == (ui._waveSlide.cur + 1) then
              -- advance by one: animate right->left
              ui._waveSlide.prev = ui._waveSlide.cur
              ui._waveSlide.cur = curWave
              ui._waveSlide.startT = now
              ui._waveSlide.active = true
              ui._waveSlide.dir = 'left'
              ui._waveSlide.dur = cfgWC.slideDuration or ui._waveSlide.dur
            else
              -- jump or reverse: snap without animation
              ui._waveSlide.prev = curWave
              ui._waveSlide.cur = curWave
              ui._waveSlide.active = false
              ui._waveSlide.dir = 'none'
            end
          end
          local baseWave = curWave
          local offsetX = 0
          if ui._waveSlide.active then
            local t = math.max(0, now - (ui._waveSlide.startT or now))
            local d = ui._waveSlide.dur or 0.30
            local p = math.max(0, math.min(1, t / d))
            -- easeOutCubic
            local ease = 1 - (1 - p) ^ 3
            if ui._waveSlide.dir == 'left' then
              offsetX = -slotW * ease
            else
              offsetX = 0
            end
            baseWave = ui._waveSlide.prev
            if p >= 1 then
              ui._waveSlide.active = false
              ui._waveSlide.prev = ui._waveSlide.cur
              baseWave = ui._waveSlide.cur
              offsetX = 0
            end
          end
          offsetX = offsetX + (cfgWC.offsetX or 0)
          local spriteFont = assets and assets.ui and assets.ui.m6x11
          -- Small helpers for smooth visual transitions
          local function lerp(a, b, t) return a + (b - a) * t end
          local function lerpColor(c1, c2, t)
            return {
              lerp(c1[1] or 1, c2[1] or 1, t),
              lerp(c1[2] or 1, c2[2] or 1, t),
              lerp(c1[3] or 1, c2[3] or 1, t),
              lerp(c1[4] or 1, c2[4] or 1, t),
            }
          end
          -- Helper to draw one wave label with appropriate outline and color
          local function drawWaveDigit(lbl, dx, dy, scale, isCenterNow, overrideColor)
            if not lbl then return end
            local outlineCenter = (cfgWC.outline) or (ui.waveCounter and ui.waveCounter.outline)
            local outlineOther  = (cfgWC.outlineOther) or outlineCenter
            local ocfg          = isCenterNow and outlineCenter or outlineOther
            if ocfg and ocfg.enabled ~= false then
              local oc = ocfg.color or { 0.227, 0.161, 0.223, 1 }
              local stepBase = ocfg.basePx or 1
              local step = stepBase * ((ocfg.scaleWith ~= false) and scale or 1)
              if spriteFont then
                love.graphics.setColor(oc)
                spriteFont:draw(lbl, dx - step, dy, { scale = scale, spacing = cfgWC.spacing or 0 })
                spriteFont:draw(lbl, dx + step, dy, { scale = scale, spacing = cfgWC.spacing or 0 })
                spriteFont:draw(lbl, dx, dy - step, { scale = scale, spacing = cfgWC.spacing or 0 })
                spriteFont:draw(lbl, dx, dy + step, { scale = scale, spacing = cfgWC.spacing or 0 })
              else
                love.graphics.setColor(oc)
                love.graphics.print(lbl, dx - step, dy, 0, scale, scale)
                love.graphics.print(lbl, dx + step, dy, 0, scale, scale)
                love.graphics.print(lbl, dx, dy - step, 0, scale, scale)
                love.graphics.print(lbl, dx, dy + step, 0, scale, scale)
              end
            end
            local useColor = overrideColor or (isCenterNow and numberColorCurrent or numberColorOther)
            love.graphics.setColor(useColor)
            if spriteFont then
              spriteFont:draw(lbl, dx, dy, { scale = scale, spacing = cfgWC.spacing or 0 })
            else
              love.graphics.print(lbl, dx, dy, 0, scale, scale)
            end
          end
          -- Helper to draw battle icon in place of digits (for 5,15,25,...) with same outline logic
          local function drawWaveIcon(img, dx, dy, scale, isCenterNow, overrideColor)
            if not img then return end
            local outlineCenter = (cfgWC.outline) or (ui.waveCounter and ui.waveCounter.outline)
            local outlineOther  = (cfgWC.outlineOther) or outlineCenter
            local ocfg          = isCenterNow and outlineCenter or outlineOther
            local iw, ih        = img:getWidth(), img:getHeight()
            if ocfg and ocfg.enabled ~= false then
              local oc = ocfg.color or { 0.227, 0.161, 0.223, 1 }
              local stepBase = ocfg.basePx or 1
              local step = stepBase * ((ocfg.scaleWith ~= false) and scale or 1)
              love.graphics.setColor(oc)
              love.graphics.draw(img, dx - step, dy - 0, 0, scale, scale)
              love.graphics.draw(img, dx + step, dy - 0, 0, scale, scale)
              love.graphics.draw(img, dx - 0, dy - step, 0, scale, scale)
              love.graphics.draw(img, dx - 0, dy + step, 0, scale, scale)
            end
            local useColor = overrideColor or (isCenterNow and numberColorCurrent or numberColorOther)
            love.graphics.setColor(useColor)
            love.graphics.draw(img, dx, dy, 0, scale, scale)
          end
          -- Decide which wave should be drawn last (on top) during slide to avoid pop/overlap
          local deferWaveId = nil
          local slideFrac = nil
          if ui._waveSlide and ui._waveSlide.active then
            local t2 = math.max(0, now - (ui._waveSlide.startT or now))
            local d2 = ui._waveSlide.dur or 0.30
            local p2 = math.max(0, math.min(1, t2 / d2))
            slideFrac = 1 - (1 - p2) ^ 3 -- easeOutCubic
            if ui._waveSlide.dir == 'left' then
              -- Early: previous wave on top; Late: new wave on top
              if slideFrac >= 0.5 then
                deferWaveId = ui._waveSlide.cur
              else
                deferWaveId = baseWave -- prev
              end
            else
              deferWaveId = baseWave
            end
          else
            deferWaveId = curWave
          end
          for i = (midSlot - halfRange), (midSlot + halfRange) do
            local waveAtSlot = baseWave + (i - midSlot)
            local label = (waveAtSlot >= 1 and waveAtSlot <= displayMaxWave) and tostring(waveAtSlot) or nil
            -- (Revised) Keep leftmost digit visible during slide so shrinking/movement feels continuous.
            -- We no longer hide it immediately; only digits outside range (negative waveAtSlot) are suppressed.
            local isPrevCenter = (waveAtSlot == (ui._waveSlide and ui._waveSlide.prev))
            local isCurCenter = (waveAtSlot == (ui._waveSlide and ui._waveSlide.cur))
            -- Determine which slot is visually centered right now (bright color/outline follows this)
            local isCenterNow = ((ui._waveSlide and ui._waveSlide.active) and (waveAtSlot == baseWave)) or
                (waveAtSlot == curWave)
            local scale
            local colorOverride = nil
            if ui._waveSlide and ui._waveSlide.active then
              -- Compute interpolation fraction for slide (0..1)
              local t = math.max(0, now - (ui._waveSlide.startT or now))
              local d = ui._waveSlide.dur or 0.30
              local p = math.max(0, math.min(1, t / d))
              local ease = 1 - (1 - p) ^ 3 -- easeOutCubic
              local frac = ease            -- movement fraction (0 at start, 1 at end)
              if isPrevCenter then
                -- Previous wave shrinks from current scaleCurrent -> scaleOther
                scale = (cfgWC.scaleCurrent or 2) - frac * ((cfgWC.scaleCurrent or 2) - (cfgWC.scaleOther or 1))
                -- Smoothly dim from current color to other color
                colorOverride = lerpColor(numberColorCurrent, numberColorOther, frac)
              elseif isCurCenter then
                -- Current wave grows from scaleOther -> scaleCurrent as it slides into center
                scale = (cfgWC.scaleOther or 1) + frac * ((cfgWC.scaleCurrent or 2) - (cfgWC.scaleOther or 1))
                -- Smoothly brighten from other color to current color
                colorOverride = lerpColor(numberColorOther, numberColorCurrent, frac)
              else
                scale = cfgWC.scaleOther or 1
              end
            else
              -- Post animation: current wave at center scaled scaleCurrent, others scaleOther
              scale = (waveAtSlot == curWave) and (cfgWC.scaleCurrent or 2) or (cfgWC.scaleOther or 1)
            end
            -- Determine whether to replace with special icons
            local battleIcon    = assets and assets.ui and assets.ui.waveBattleIcon -- 5,15,25,...
            local bossIcon      = assets and assets.ui and assets.ui.waveBossIcon   -- 10,20,30,...
            local useBattleIcon = false
            local useBossIcon   = false
            if waveAtSlot and waveAtSlot >= 1 and waveAtSlot <= displayMaxWave then
              if battleIcon and (waveAtSlot % 10) == 5 then useBattleIcon = true end
              if bossIcon and (waveAtSlot % 10) == 0 then useBossIcon = true end
            end
            local tw, th
            if useBossIcon and bossIcon then
              tw = bossIcon:getWidth() * scale
              th = bossIcon:getHeight() * scale
            elseif useBattleIcon and battleIcon then
              tw = battleIcon:getWidth() * scale
              th = battleIcon:getHeight() * scale
            elseif spriteFont and label then
              tw, th = spriteFont:measure(label, { scale = scale, spacing = cfgWC.spacing or 0 })
            else
              local fw = (label and font) and font:getWidth(label) or 0
              local fh = font and font:getHeight() or 0
              tw, th = fw * scale, fh * scale
            end
            local cx = math.floor(b.minX + (i - 0.5) * slotW + 0.5)
            -- Apply outward wave-to-wave gap (waveGapPx) uniformly based on distance from center
            do
              local gap = cfgWC.waveGapPx or 0
              if gap ~= 0 then
                local dist = i - midSlot
                cx = cx + dist * gap
              end
            end
            -- Add extra gap between center digit and its immediate neighbors so the 2x scale doesn't feel cramped
            do
              local gapPx = cfgWC.centerNeighborGapPx or 0
              if gapPx ~= 0 then
                local centerSlotStart = midSlot - halfRange
                local centerSlotEnd = midSlot + halfRange
                -- Identify center wave slot (i == midSlot) and neighbors (midSlot-1, midSlot+1)
                if i == midSlot - 1 then
                  cx = cx - gapPx / 2 -- shift left neighbor further left
                elseif i == midSlot + 1 then
                  cx = cx + gapPx / 2 -- shift right neighbor further right
                elseif i == midSlot then
                  -- Slight inward pull of center to keep overall row visually centered despite pushing neighbors outward
                  cx = cx -- keep center fixed for simplicity (could adjust if asymmetry occurs)
                end
              end
            end
            local dx = math.floor(cx - tw / 2 + 0.5)
            local dy = math.floor(rowY - th / 2 + 0.5)
            dx = dx + math.floor(offsetX + 0.5)
            if (useBattleIcon and battleIcon) or (useBossIcon and bossIcon) or label then
              if deferWaveId and (waveAtSlot == deferWaveId) then
                -- Defer drawing this one so it's on top of neighbors
                deferredCenter = deferredCenter or {}
                deferredCenter.useBattleIcon = useBattleIcon and (battleIcon ~= nil)
                deferredCenter.useBossIcon = useBossIcon and (bossIcon ~= nil)
                deferredCenter.label = label
                deferredCenter.dx = dx
                deferredCenter.dy = dy
                deferredCenter.scale = scale
                deferredCenter.color = colorOverride
                deferredCenter.isCenterNow = isCenterNow
              else
                if useBossIcon and bossIcon then
                  drawWaveIcon(bossIcon, dx, dy, scale, isCenterNow, colorOverride)
                elseif useBattleIcon and battleIcon then
                  drawWaveIcon(battleIcon, dx, dy, scale, isCenterNow, colorOverride)
                else
                  drawWaveDigit(label, dx, dy, scale, isCenterNow, colorOverride)
                end
              end
            end
          end
          -- Draw the center digit last for higher Z-order
          if deferredCenter and (deferredCenter.useBattleIcon or deferredCenter.useBossIcon or deferredCenter.label) then
            if deferredCenter.useBossIcon and assets and assets.ui and assets.ui.waveBossIcon then
              drawWaveIcon(assets.ui.waveBossIcon, deferredCenter.dx, deferredCenter.dy, deferredCenter.scale,
                deferredCenter.isCenterNow or true, deferredCenter.color)
            elseif deferredCenter.useBattleIcon and assets and assets.ui and assets.ui.waveBattleIcon then
              drawWaveIcon(assets.ui.waveBattleIcon, deferredCenter.dx, deferredCenter.dy, deferredCenter.scale,
                deferredCenter.isCenterNow or true, deferredCenter.color)
            else
              drawWaveDigit(deferredCenter.label, deferredCenter.dx, deferredCenter.dy, deferredCenter.scale,
                deferredCenter.isCenterNow or true, deferredCenter.color)
            end
          end
        end
      end
    end
  end

  -- Max unit overlay (full-screen). Draw the sprite as-authored and place the "N/10" text
  -- centered within the non-transparent bounds of the sprite.
  do
    local img = assets and assets.ui and assets.ui.maxUnit
    if img then
      love.graphics.setColor(1, 1, 1, 1)
      love.graphics.draw(img, 0, 0)
      -- Draw the max unit ICON above the base overlay (z-order higher than maxunit.png)
      do
        local icon = assets and assets.ui and assets.ui.maxUnitIcon
        if icon then
          -- Determine owned unit count (roster), independent of battle casualties
          local count = 0
          do
            local bf = battlefield
            if bf then
              count = (bf.getOwnedUnitCount and bf:getOwnedUnitCount()) or 0
            end
          end
          local cfg = (ui and ui.maxUnit) or { max = 10, overColor = { 1, 0, 0, 1 } }
          local maxv = 5 + (Upgrade.getMaxUnitBonus and Upgrade.getMaxUnitBonus() or 0)
          if maxv < 1 then maxv = 1 end
          if count < 0 then count = 0 end
          local over = (count > maxv)
          -- Icon position: allow fine-tuning via ui.maxUnit.iconOffsetX/Y
          local ix = math.floor((cfg.iconOffsetX or 0) + 0.5)
          local iy = math.floor((cfg.iconOffsetY or 0) + 0.5)
          -- Always draw the base icon normally so original shading/details remain visible
          love.graphics.setColor(1, 1, 1, 1)
          love.graphics.draw(icon, ix, iy)
          if over then
            -- Overlay a red filter that preserves shading (does not replace colors)
            local fcfg = (cfg and cfg.iconFilter) or {}
            local colSrc = (fcfg.color or cfg.overColor or { 1, 0, 0, 1 })
            local r = colSrc[1] or 1
            local g = colSrc[2] or 0
            local b = colSrc[3] or 0
            local a = (fcfg.alpha ~= nil) and fcfg.alpha or 0.45
            local blend = fcfg.blend or 'alpha' -- 'alpha' | 'add' | 'multiply'
            local prevMode, prevAlpha = love.graphics.getBlendMode()
            if blend ~= 'alpha' then
              love.graphics.setBlendMode(blend, 'alphamultiply')
            end
            local sh = getAlphaMaskTintShader()
            love.graphics.setShader(sh)
            sh:send('u_tint', { r, g, b })
            sh:send('u_alpha', a)
            love.graphics.setColor(1, 1, 1, 1)
            love.graphics.draw(icon, ix, iy)
            love.graphics.setShader()
            if blend ~= 'alpha' then
              love.graphics.setBlendMode(prevMode or 'alpha', prevAlpha or 'alphamultiply')
            end
          end
        end
      end
      -- Determine owned unit count (roster) for display, do not decrease on deaths
      local count = 0
      do
        local bf = battlefield
        if bf then
          count = (bf.getOwnedUnitCount and bf:getOwnedUnitCount()) or 0
        end
      end
      local cfg = (ui and ui.maxUnit) or
          { max = 10, color = { 1, 1, 1, 1 }, overColor = { 1, 0, 0, 1 }, scale = 1.0, x = 0, y = 0, align = 'left' }
      local maxv = 5 + (Upgrade.getMaxUnitBonus and Upgrade.getMaxUnitBonus() or 0)
      if maxv < 1 then maxv = 1 end
      if count < 0 then count = 0 end
      local over = (count > maxv)
      local text = tostring(count) .. "/" .. tostring(maxv)
      -- Choose font: prefer explicitly configured; else reuse core message font; else ui font
      local font = (cfg.font) or (ui and ui.coreMessage and ui.coreMessage.font) or (ui and ui.font) or
          love.graphics.getFont()
      love.graphics.setFont(font)
      -- Use fixed position from config (x, y) instead of calculating from sprite bounds
      local x = (cfg.x or 0)
      local y = (cfg.y or 0)
      local fw = font:getWidth(text)
      local fh = font:getHeight()
      local sx = cfg.scale or 1.0
      local sy = sx
      -- Alignment relative to the config position
      local align = cfg.align or 'left'
      local tx
      if align == 'left' then
        tx = x
      elseif align == 'center' then
        tx = x - math.floor((fw * sx) / 2 + 0.5)
      else -- 'right'
        tx = x - math.floor((fw * sx) + 0.5)
      end
      local ty = y
      local col = (over and (cfg.overColor or { 1, 0, 0, 1 })) or (cfg.color or { 1, 1, 1, 1 })
      love.graphics.setColor(col)
      love.graphics.print(text, math.floor(tx + 0.5), math.floor(ty + 0.5), 0, sx, sy)
      love.graphics.setColor(1, 1, 1, 1)

      -- Draw "현재 웨이브/최종 웨이브" text (waveText)
      local wCfg = cfg.waveText
      if wCfg and wCfg.enabled ~= false then
        local curW = (battlefield.wave and battlefield.wave.id) or 0
        -- If battle is active, show the current wave id. If not (spin mode), show the next wave to be played.
        if battlefield.wave and not battlefield.wave.active and not battlefield.gameOver then
          curW = curW + 1
        end

        -- Get max wave based on difficulty
        local diff = battlefield.difficulty or 1
        local maxWMap = wCfg.difficultyMaxWaves or { [1] = 10, [2] = 20, [3] = 30 }
        local finalW = maxWMap[diff] or 10
        if curW < 1 then curW = 1 end
        if curW > finalW then curW = finalW end

        -- 숫자만 표시 (N/N)
        local wText = string.format("%d/%d", curW, finalW)

        local wFont = (wCfg.font) or (ui and ui.coreMessage and ui.coreMessage.font) or (ui and ui.font) or
            love.graphics.getFont()
        love.graphics.setFont(wFont)

        local wx = wCfg.x or 0
        local wy = wCfg.y or 0
        local wsx = wCfg.scale or 1.0
        local wsy = wsx
        local wAlign = wCfg.align or 'left'
        local wtw = wFont:getWidth(wText)
        local wtx
        if wAlign == 'left' then
          wtx = wx
        elseif wAlign == 'center' then
          wtx = wx - math.floor((wtw * wsx) / 2 + 0.5)
        else -- 'right'
          wtx = wx - math.floor((wtw * wsx) + 0.5)
        end

        love.graphics.setColor(wCfg.color or { 1, 1, 1, 1 })
        love.graphics.print(wText, math.floor(wtx + 0.5), math.floor(wy + 0.5), 0, wsx, wsy)
        love.graphics.setColor(1, 1, 1, 1)
      end
    end
  end

  -- Draw separate gold (돈) near the maxunit overlay
  drawGoldDisplay(ui)

  -- Draw separate currency (정수) near the maxunit overlay using WS font
  drawJungsuDisplay(ui)

  -- Draw base HP number on top of maxunit overlay (z-order critical: must render after maxunit.png)
  do
    local cfg = ui and ui.heartNumber or {}
    local baseHP = battlefield and battlefield.baseHP
    if baseHP ~= nil then
      local s = tostring(math.max(0, math.floor(baseHP + 0.5)))
      -- Decouple heart number from heart overlay movement; use absolute config only
      local x = (cfg.x or 0) + (cfg.offsetX or 0)
      local y = (cfg.y or 0) + (cfg.offsetY or 0)
      local sliceX, sliceY, sliceW, sliceH

      if cfg.useFont then
        -- Render using a configured font (e.g., Galmuri9W.fnt) and tint color
        local font = (cfg.font) or (ui and ui.font) or love.graphics.getFont()
        if font then love.graphics.setFont(font) end
        local baseH = (font and font:getHeight()) or 1
        local targetH = cfg.targetH or baseH
        local scale = (baseH > 0) and (targetH / baseH) or 1
        if cfg.integerScale then
          scale = math.max(1, math.floor(scale + 0.5))
        end
        local tw = font and font:getWidth(s) or 0
        local tx
        local align = cfg.align or 'center'
        if align == 'left' then
          tx = x
        elseif align == 'right' then
          tx = x - (tw * scale)
        else -- center
          tx = x - math.floor((tw * scale) / 2 + 0.5)
        end
        ui._hpCountImpact = ui._hpCountImpact or {}
        CountImpact.track(ui._hpCountImpact, baseHP, ui)
        local punchX, punchY, jitterX = CountImpact.getPunch(ui._hpCountImpact)
        local drawScaleX, drawScaleY = scale * punchX, scale * punchY
        local drawX = tx + (tw * scale - tw * drawScaleX) * 0.5 + jitterX
        local drawY = y + (font:getHeight() * scale - font:getHeight() * drawScaleY) * 0.5
        sliceX, sliceY = drawX, drawY
        sliceW, sliceH = tw * drawScaleX, font:getHeight() * drawScaleY
        local col = cfg.color or { 1, 1, 1, 1 }
        love.graphics.setColor(col[1] or 1, col[2] or 1, col[3] or 1, col[4] or 1)
        love.graphics.print(s, math.floor(drawX + 0.5), math.floor(drawY + 0.5), 0, drawScaleX, drawScaleY)
        love.graphics.setColor(1, 1, 1, 1)
      else
        -- Render using sprite digits when available (original behavior)
        local fontSet = assets and assets.ui and assets.ui.hpDigitsHeartRed
        local darkSet = assets and assets.ui and assets.ui.hpDigitsDark
        -- Fallback mapping for dark set if no '0' available (uses '-' as zero per asset notes)
        local useDarkZeroDash = (not fontSet) and darkSet and true or false
        local fw, fh, img, quads
        if fontSet then
          fw, fh, img, quads = fontSet.frameW, fontSet.frameH, fontSet.image, fontSet.quads
        elseif darkSet then
          fw, fh, img, quads = darkSet.frameW, darkSet.frameH, darkSet.image, darkSet.quads
          if s == '0' then s = '-' end
        end
        if img and quads and fw and fh then
          local targetH = cfg.targetH or 8
          local scale = (fh > 0) and (targetH / fh) or 1
          if cfg.integerScale then
            scale = math.max(1, math.floor(scale + 0.5))
          end
          -- pre-measure for alignment
          local totalW = 0
          for i = 1, #s do totalW = totalW + fw * scale end
          local align = cfg.align or 'center'
          local drawX = x
          if align == 'center' then
            drawX = x - math.floor(totalW / 2 + 0.5)
          elseif align == 'right' then
            drawX = x - totalW
          end
          sliceX, sliceY = drawX, y
          sliceW, sliceH = totalW, fh * scale
          love.graphics.setColor(1, 1, 1, 1)
          for i = 1, #s do
            local ch = s:sub(i, i)
            local idx
            if ch == '-' then
              idx = 11
            elseif ch == '0' then
              idx = 10
            else
              idx = tonumber(ch)
            end
            local q = quads[idx]
            if q then
              love.graphics.draw(img, q, math.floor(drawX + 0.5), math.floor(y + 0.5), 0, scale, scale)
              drawX = drawX + fw * scale
            end
          end
        else
          -- Fallback to default font if sprite font missing
          local font = ui and ui.font
          if font then love.graphics.setFont(font) end
          love.graphics.setColor(1, 1, 1, 1)
          local tw = font and font:getWidth(s) or 0
          local th = font and font:getHeight() or 0
          local xx = x
          if (cfg.align or 'center') == 'center' then
            xx = x - math.floor((tw or 0) / 2 + 0.5)
          elseif (cfg.align or 'center') == 'right' then
            xx = x - (tw or 0)
          end
          sliceX, sliceY = xx, y
          sliceW, sliceH = tw or 0, th or 0
          love.graphics.print(s, math.floor(xx + 0.5), math.floor(y + 0.5))
        end
      end

      do
        local alpha, offset = CountImpact.getDamageSlice(ui._hpCountImpact)
        if alpha > 0 and sliceX and sliceY and sliceW and sliceH and sliceW > 0 and sliceH > 0 then
          local oldWidth = love.graphics.getLineWidth and love.graphics.getLineWidth() or 1
          local x0 = math.floor(sliceX - 3 + 0.5)
          local y0 = math.floor(sliceY + sliceH + 2 + 0.5)
          local x1 = math.floor(sliceX + sliceW + 3 + 0.5)
          local y1 = math.floor(sliceY - 2 + 0.5)
          local n = offset or 0
          love.graphics.setLineWidth(3)
          love.graphics.setColor(0.18, 0.02, 0.02, 0.75 * alpha)
          love.graphics.line(x0 + n, y0, x1 + n, y1)
          love.graphics.setLineWidth(1)
          love.graphics.setColor(1.0, 0.20, 0.16, alpha)
          love.graphics.line(x0 + n, y0, x1 + n, y1)
          love.graphics.setLineWidth(oldWidth)
          love.graphics.setColor(1, 1, 1, 1)
        end
      end

      -- Draw HP popups (마이너스 수치 표시)
      local popupFont = (cfg.popupFont) or (cfg.font) or (ui and ui.font) or love.graphics.getFont()
      local popupScale = cfg.popupScale or 1.0
      drawCurrencyPopups(ui._hpPopups, popupFont, popupScale, x, y, cfg.align or 'center', 4, function(isPos)
        if isPos then return 160 / 255, 230 / 255, 160 / 255 else return 1.0, 0.42, 0.37 end
      end, ui)
    end
  end

  -- Core scroll SHADOW overlay disabled
  -- do ... end

  -- Core scroll overlay disabled
  -- do ... end

  -- Core scroll MESSAGE overlay (full-screen) with timed slide and random text
  -- Also gates the Information overlays when the feature is present.
  local coreMsgVisible = false
  do
    if not (ui and ui._suddenDeathAlertBanner and ui._suddenDeathAlertBanner.active) then
      local img = assets and assets.ui and assets.ui.coreScrollMessage
      local bf = battlefield
      local cfg = ui and ui.coreMessage or nil
      if img and cfg then
        local utf8 = require('utf8')
        local function utf8_take(s, n)
          if not s then return '' end
          if not n or n <= 0 then return '' end
          local i = 1
          local bytes = #s
          local pos = 1
          while i <= n and pos <= bytes do
            local nextPos = utf8.offset(s, 2, pos)
            if not nextPos then
              pos = bytes + 1
              break
            end
            pos = nextPos
            i = i + 1
          end
          return s:sub(1, pos - 1)
        end
        -- Initialize state container
        ui._coreMsg = ui._coreMsg or {
          phase = 'idle', -- idle | enter | hold | leave
          startT = 0,
          shownWaveId = -1,
          text = nil,
          prevWaveActive = nil,
          y = 0,
          typeStartT = nil,
          typeLen = 0,
          typeCPS = 0,
          floatSalt = 0
        }
        local st = ui._coreMsg
        -- Detect battle end and trigger every N waves (3, 6, 9, ...) AFTER battle
        do
          -- Hard-disable message overlay during battle mode
          local inBattle = (bf and bf.mode == 'battle') or false
          if inBattle then
            st.phase = 'idle'
            st.y = 0
          end
          local curActive = (bf and bf.wave and bf.wave.active == true) or false
          local prevActive = (st.prevWaveActive == nil) and curActive or st.prevWaveActive
          st.prevWaveActive = curActive
          if prevActive and (not curActive) and bf and bf.wave then
            local curWave = tonumber(bf.wave.id or 0) or 0
            if curWave > 0 and (st.shownWaveId ~= curWave) then
              local n = math.max(1, tonumber(cfg.everyWave) or 3)

              -- Reset item shop offers and reroll cost every 2 waves.
              if (curWave % 2 == 0) then
                if ui and not inBattle then
                  local ok, Item = pcall(require, 'src.game.item')
                  if ok and Item and Item.offer then
                    local nextWave = curWave + 1
                    local offers = Item.offer(3, nextWave) or {}
                    ui._itemOffers = offers
                    ui._itemShopPurchased = {}
                    local discount = (Upgrade and Upgrade.getShopFirstRerollDiscount and Upgrade.getShopFirstRerollDiscount()) or 0
                    ui._itemRerollCost = math.max(0, 2 - math.max(0, math.floor(tonumber(discount) or 0)))
                    ui._freeRerollPending = false
                    -- Set cycle ID to the upcoming cycle (for nextWave)
                    ui._itemOfferCycleId = math.floor((nextWave - 1) / 2)
                    -- Trigger shop refresh animation
                    ui._shopRefreshAnim = { startT = love.timer.getTime(), duration = 4.0 }
                  end
                end
              end

              if (curWave % n) == 0 then
                if not inBattle then
                  st.phase = 'enter'
                  st.startT = love.timer.getTime()
                  do
                    local appearOff = (cfg.appearOffsetPx ~= nil) and cfg.appearOffsetPx or -12
                    local hiddenY = (cfg.hiddenY ~= nil) and cfg.hiddenY or (0 + appearOff)
                    st.y = hiddenY
                  end
                end
                -- Pick a random message
                local ok, Promotion = pcall(require, 'src.game.promotion')
                if ok and Promotion and type(Promotion.getRandomWaveMessage) == 'function' then
                  st.text = Promotion.getRandomWaveMessage(curWave)
                else
                  st.text = nil
                end
              end
              -- Mark wave as processed
              st.shownWaveId = curWave
            end
          end
        end

        -- Helper to pick random message
        local function pickRandomMessage(waveId)
          local ok, Promotion = pcall(require, 'src.game.promotion')
          if ok and Promotion and type(Promotion.getRandomWaveMessage) == 'function' then
            return Promotion.getRandomWaveMessage(waveId)
          end
          return nil
        end

        -- Sandbox manual toggle support
        local forceOn = (bf and bf.sandboxMode and bf.sandboxCoreMsgToggle == true) or false
        -- Do not allow force-on while in battle mode
        if (bf and bf.mode == 'battle') then forceOn = false end
        st._prevForceOn = (st._prevForceOn == nil) and forceOn or st._prevForceOn
        -- If forced ON and currently idle or leaving, (re)enter
        if forceOn and (st.phase == 'idle' or st.phase == 'leave') then
          st.phase = 'enter'
          st.startT = love.timer.getTime()
          -- Ensure we have a message when manually toggled on
          if not st.text or #tostring(st.text) == 0 then
            local wid = (bf and bf.wave and bf.wave.id) or 0
            st.text = pickRandomMessage(wid)
          end
        end
        -- If forced OFF and was previously forced ON and currently showing, begin leave
        if (not forceOn) and (st._prevForceOn == true) and (st.phase == 'hold' or st.phase == 'enter') then
          -- Begin quick leave animation instead of instant hide
          st.phase = 'leave'
          st.startT = love.timer.getTime()
        end
        st._prevForceOn = forceOn

        -- Animate slide based on phase and time (paused while selection modal is active)
        local paused = (ui and ui._coreSelect and ui._coreSelect.active) or false
        if st.phase ~= 'idle' and (not paused) then
          local now = love.timer.getTime()
          local t = now - (st.startT or now)
          local appearDur = (cfg.appearDur or 0.45)
          local hold = (cfg.hold or 10.0)
          local leaveDur = (cfg.leaveDur or 0.5)
          local appearOff = (cfg.appearOffsetPx ~= nil) and cfg.appearOffsetPx or -12
          local hiddenY = (cfg.hiddenY ~= nil) and cfg.hiddenY or (0 + appearOff)
          local targetY = 0
          local function clamp(u, a, b) if u < a then return a elseif u > b then return b else return u end end
          local function easeOutCubic(u)
            u = clamp(u, 0, 1); return 1 - (1 - u) * (1 - u) * (1 - u)
          end
          local function easeInCubic(u)
            u = clamp(u, 0, 1); return u * u * u
          end
          if st.phase == 'enter' then
            local u = (appearDur > 0) and clamp(t / appearDur, 0, 1) or 1
            local e = easeOutCubic(u)
            st.y = math.floor(hiddenY + (targetY - hiddenY) * e + 0.5)
            if t >= appearDur then
              st.phase = 'hold'
              st.startT = now
              st.y = targetY
              -- Initialize typing state on arrival
              st.typeStartT = now
              st.typeCPS = (cfg and cfg.typeCharsPerSec) or 14
              if not st.text or #tostring(st.text) == 0 then
                st.text = pickRandomMessage((bf and bf.wave and bf.wave.id) or 0)
              end
              st.typeLen = (st.text and utf8.len(st.text)) or (#st.text or 0)
              -- Initialize floating salt deterministically from text and wave id
              do
                local salt = 0
                local s = st.text or ''
                for i = 1, math.min(#s, 64) do
                  salt = (salt * 131 + string.byte(s, i)) % 1048573
                end
                local wid = (bf and bf.wave and bf.wave.id) or 0
                st.floatSalt = (salt * 0.001 + wid * 0.123)
              end
            end
          elseif st.phase == 'hold' then
            st.y = targetY
            if (not forceOn) and t >= hold then
              -- Start a short leave animation so it visibly moves up before disappearing
              st.phase = 'leave'
              st.startT = now
            end
          elseif st.phase == 'leave' then
            local u = (leaveDur > 0) and clamp(t / leaveDur, 0, 1) or 1
            -- Use ease-in so it departs increasingly fast; with short duration, feels snappy and natural
            local e = easeInCubic(u)
            -- reverse: slide back up a little towards hiddenY
            st.y = math.floor(targetY + (hiddenY - targetY) * e + 0.5)
            if t >= leaveDur then
              st.phase = 'idle'
              st.y = hiddenY
            end
          end
        end

        -- Draw if not idle (typing is frozen while selection modal is active)
        if st.phase ~= 'idle' then
          coreMsgVisible = true
          love.graphics.push('all')
          love.graphics.translate(0, st.y or 0)
          if not (cfg and cfg.showSprite == false) then
            love.graphics.setColor(1, 1, 1, 1)
            love.graphics.draw(img, 0, 0)
          end
          -- Optional text on top
          local txt = st.text
          if txt and #txt > 0 and not (cfg and cfg.showText == false) and not (cfg and cfg.showSprite == false) then
            local font = (cfg and cfg.font) or (ui.infoOverlay and ui.infoOverlay.text and ui.infoOverlay.text.titleFont) or
                ui.fontTitle
            local col = (cfg and cfg.color) or { 0.898, 0.886, 0.941, 1 }
            local scale = (cfg and cfg.scale) or 1.0
            local align = (cfg and (cfg.align or cfg.textAlign)) or 'left'
            local cx
            local cy
            if cfg and (cfg.x or cfg.y) then
              -- Absolute position if provided (screen coords)
              cx = math.floor((cfg.x or 0) + 0.5)
              cy = math.floor((cfg.y or 0) + 0.5)
            else
              -- Center of screen + offsets
              cx = math.floor(((ui.virtual.W or love.graphics.getWidth()) * 0.5) + (cfg.xOffsetPx or 0) + 0.5)
              cy = math.floor(((ui.virtual.H or love.graphics.getHeight()) * 0.5) + (cfg.yOffsetPx or 0) + 0.5)
            end
            if font then love.graphics.setFont(font) end
            love.graphics.setColor(col)
            -- Compute typed substring based on elapsed typing time (only during hold).
            -- During 'enter' phase, show nothing (typing starts after arrival).
            local shown = txt
            if st.phase == 'enter' then
              shown = ''
            elseif st.typeStartT and st.phase == 'hold' then
              local paused = (ui and ui._coreSelect and ui._coreSelect.active) or false
              local now2
              if paused and ui and ui._coreSelect and ui._coreSelect.typeElapsed then
                -- freeze typing at snapshot when modal opened
                now2 = (st.typeStartT or 0) + ui._coreSelect.typeElapsed
              else
                now2 = love.timer.getTime()
              end
              local elapsed = math.max(0, now2 - (st.typeStartT or now2))
              local cps = st.typeCPS
                  or (cfg and cfg.typeCharsPerSec)
                  or 14
              local total = st.typeLen or 0
              local n
              if cps and cps > 0 then
                n = math.min(total, math.floor(elapsed * cps + 0.0001))
              else
                -- Non-positive cps => show all immediately
                n = total
              end
              shown = utf8_take(txt, n)
            end
            local tw = font and font:getWidth(shown) or 0
            local th = font and font:getHeight() or 0
            love.graphics.translate(cx, cy)
            love.graphics.scale(scale, scale)
            local dx = (align == 'left') and 0 or -math.floor(tw / 2)
            local dy = -math.floor(th / 2)
            -- Per-character motion effect: prefer jitter (vibration); fallback to item float
            local function fract(x) return x - math.floor(x) end
            local xcur = dx
            local drawDefault = true
            local jitterCfg = (cfg and cfg.jitter) or nil
            local jitterAmp = jitterCfg and (jitterCfg.ampPx or 0) or 0
            local jitterEnabled = jitterCfg and (jitterCfg.enabled ~= false) and jitterAmp > 0
            if jitterEnabled and utf8.len(shown or '') and (utf8.len(shown) or 0) > 0 then
              local tnow = love.timer.getTime()
              local baseHz = jitterCfg.speedHz or 9.0
              local ampJit = jitterCfg.ampJitter or 0.4
              local freqJit = jitterCfg.freqJitter or 0.15
              local minAmp = jitterCfg.minAmpPx or 0
              local axis = jitterCfg.axis or 'y'
              local quantize = (jitterCfg.quantize ~= false)
              local step = math.max(1, math.floor((jitterCfg.pixelStep or 1) + 0.5))
              local salt = st.floatSalt or 0
              local function rand01(i)
                return fract(math.sin(i * 12.9898 + salt * 78.233) * 43758.5453)
              end
              local pos = 1
              local bytes = #shown
              local idx = 0
              while pos and pos <= bytes do
                local nextPos = utf8.offset(shown, 2, pos)
                local ch = shown:sub(pos, (nextPos and nextPos - 1) or bytes)
                idx = idx + 1
                local rA = rand01(idx)
                local rB = rand01(idx + 1000)
                local rC = rand01(idx + 2000)
                -- Apply slight variability per character
                local freq = baseHz * (1.0 + (rB - 0.5) * 2.0 * freqJit)
                local ampBase = jitterAmp * (1.0 - ampJit + ampJit * rC)
                -- Ensure both axes always have at least the same minimum amplitude so no letter is only vertical/horizontal
                local ampX = math.max(minAmp, ampBase)
                local ampY = math.max(minAmp, ampBase)
                local phase = rA * 2 * math.pi
                -- Vibration signals
                local ang = 2 * math.pi * freq * tnow + phase
                local xoff = 0
                local yoff = 0
                if axis == 'xy' then
                  -- Use two de-correlated sines for x/y
                  local xraw = math.sin(ang + 1.0472) * ampX -- +60deg phase
                  local yraw = math.sin(ang) * ampY
                  xoff, yoff = xraw, yraw
                elseif axis == 'x' then
                  local xraw = math.sin(ang) * ampX
                  xoff = xraw
                else -- 'y'
                  local yraw = math.sin(ang) * ampY
                  yoff = yraw
                end
                if quantize then
                  xoff = step * math.floor((xoff / step) + 0.5)
                  yoff = step * math.floor((yoff / step) + 0.5)
                end
                love.graphics.print(ch, xcur + xoff, dy + yoff)
                if font then xcur = xcur + font:getWidth(ch) end
                if not nextPos then break end
                pos = nextPos
              end
              drawDefault = false
            end
            if drawDefault then
              -- Item float fallback
              local floatCfg = (cfg and cfg.float) or nil
              local amp = floatCfg and (floatCfg.ampPx or 0) or 0
              local enableFloat = (floatCfg and (floatCfg.enabled ~= false) and amp > 0)
              if enableFloat and utf8.len(shown or '') and (utf8.len(shown) or 0) > 0 then
                local speed = floatCfg.speedHz or 1.0
                local tnow = love.timer.getTime()
                local salt = st.floatSalt or 0
                local function rand01(i)
                  return fract(math.sin(i * 12.9898 + salt * 78.233) * 43758.5453)
                end
                local pos = 1
                local bytes = #shown
                local idx = 0
                while pos and pos <= bytes do
                  local nextPos = utf8.offset(shown, 2, pos)
                  local ch = shown:sub(pos, (nextPos and nextPos - 1) or bytes)
                  idx = idx + 1
                  local rA = rand01(idx)
                  local rB = rand01(idx + 1000)
                  local rC = rand01(idx + 2000)
                  local freq = speed * (0.9 + 0.2 * rB)
                  local phase = (tnow * 2 * math.pi * freq) + (rA * 2 * math.pi)
                  local ampJ = amp * (0.6 + 0.4 * rC)
                  local yoff = math.sin(phase) * ampJ
                  love.graphics.print(ch, xcur, dy + yoff)
                  if font then xcur = xcur + font:getWidth(ch) end
                  if not nextPos then break end
                  pos = nextPos
                end
              else
                love.graphics.print(shown, dx, dy)
              end
            end
          end
          love.graphics.pop()

          -- Draw shop info background ON TOP of core message if in shop mode
          if shopMode and assets and assets.ui and assets.ui.shopInfoBackground then
            love.graphics.setColor(1, 1, 1, 1)
            love.graphics.draw(assets.ui.shopInfoBackground, 0, 0)
          end
        end
      end
    end
  end

  -- (Core selection modal draw moved to top-level function for topmost layering)

  -- (helpers moved to module scope)

  -- Information overlays (rope + sign). Always use hitorder sign.
  -- (Removed coreMsgVisible gating so this always draws, even while core message is visible)
  if false then -- Disabled per user request
    local useHitOrder = true

    -- Draw rope first
    do
      local imgRope = assets and assets.ui and assets.ui.informationRope
      if imgRope then
        love.graphics.setColor(1, 1, 1, 1)
        local oy = 0
        if ui and ui.infoOverlayState and ui.infoOverlayState.y then
          oy = math.floor((ui.infoOverlayState.y or 0) + 0.5)
        end
        local roff = (ui and ui.infoOverlay and ui.infoOverlay.ropeYOffsetPx) or 0
        love.graphics.draw(imgRope, 0, oy + roff)
      end
    end

    -- Then draw sign (hitorder) + targeting label
    do
      local imgSign = (assets and assets.ui and assets.ui.informationHitOrder) or
          (assets and assets.ui and assets.ui.information)
      local oy = 0
      if ui and ui.infoOverlayState and ui.infoOverlayState.y then
        oy = math.floor((ui.infoOverlayState.y or 0) + 0.5)
      end
      if imgSign then
        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.draw(imgSign, 0, oy)
      end
      -- Draw the 공격 < 옵션 > label on the hitorder sign (top)
      do
        -- Resolve roster unit for the info overlay; keep last unit while overlay animates
        local ru
        local hadCandidate = false
        if ui and ui.tooltip and ui.tooltip.candidate and ui.tooltip.candidate.kind == 'roster' then
          ru = ui.tooltip.candidate.ref
          hadCandidate = (ru ~= nil)
        end
        -- If candidate temporarily nil during animation, keep showing last unit's label
        if not ru and ui and ui._infoOverlayUnit then
          ru = ui._infoOverlayUnit
        end
        local opts = { '가까운', '먼', '약한', '강한' }
        -- Prefer per-unit cached display; never use global/shared fallback to avoid cross-unit bleed
        local cur = (ru and (ru._uiAttackTargetDisplay or ru.attackTarget)) or '가까운'
        local found = false
        for _, v in ipairs(opts) do
          if v == cur then
            found = true; break
          end
        end
        if not found then cur = '가까운' end
        -- Cache current overlay unit for next frame if we had a live candidate
        if hadCandidate and ru then
          ui._infoOverlayUnit = ru
        end
        -- Clear cache when overlay fully hidden
        do
          local hiddenY = (ui and ui.infoOverlay and ui.infoOverlay.hiddenY) or
              -((ui and ui.virtual and ui.virtual.H) or 128)
          local oyForClear = 0
          if ui and ui.infoOverlayState and ui.infoOverlayState.y then
            oyForClear = math.floor((ui.infoOverlayState.y or 0) + 0.5)
          end
          if oyForClear <= hiddenY + 0.5 then
            ui._infoOverlayUnit = nil
          end
        end
        -- Build label with fixed bracket gap based on the widest option
        local targetLang = _G.currentGameLang or 'ko'
        local prefix = lang.getText('attack_target_prefix', targetLang)
        local leftBracket = '<'
        local rightBracket = '>'
        local targetKeyByValue = {
          ['가까운'] = 'attack_target_nearest',
          ['먼'] = 'attack_target_farthest',
          ['약한'] = 'attack_target_weakest',
          ['강한'] = 'attack_target_strongest',
        }
        local option = lang.getText(targetKeyByValue[cur] or 'attack_target_nearest', targetLang)
        local cfgTL = (ui and ui.infoOverlay and ui.infoOverlay.targetLabel) or {}
        local xCenter = cfgTL.x or math.floor(ui.virtual.W * 0.5)
        local yBase
        if useHitOrder then
          -- For tier 1-2, use the configured top position
          yBase = (cfgTL.y or math.floor(ui.virtual.H * 0.17)) + oy
        else
          -- For tier >=3, place at the bottom of the information board and apply fine offset
          local imgH = (imgSign and imgSign.getHeight and imgSign:getHeight()) or ui.virtual.H
          local pad = cfgTL.bottomPadPx or 22
          local fine = cfgTL.tier3YOffsetPx or 0
          yBase = oy + imgH - pad + fine
        end
        local scale = cfgTL.scale or 1
        local color = cfgTL.color or { 0.949, 0.902, 0.788, 1 }
        local font = ui and (ui.infoOverlay and ui.infoOverlay.text and (ui.infoOverlay.text.titleFont or ui.fontTitle)) or
            ui.fontTitle or ui.font
        if font then love.graphics.setFont(font) end
        local function w(txt) return ((font and font:getWidth(txt)) or 0) * scale end
        -- Pre-measure maximum option width
        local maxOptW = 0
        for _, s in ipairs(opts) do
          local ww = w(s); if ww > maxOptW then maxOptW = ww end
        end
        local spaceW = w(' ')
        local prefixW = w(prefix)
        local lbW = w(leftBracket)
        local rbW = w(rightBracket)
        -- Fixed inner width between brackets: max option width + padding on both sides
        local innerPadL = spaceW
        local innerPadR = spaceW
        local bracketGapW = innerPadL + maxOptW + innerPadR
        -- Gap between prefix and left bracket (two spaces visual gap)
        local gap1 = w('  ')
        -- Total label width (scaled)
        local totalW = prefixW + gap1 + lbW + bracketGapW + rbW
        local leftX = xCenter - math.floor(totalW / 2 + 0.5)
        local xPrefix = leftX
        local xBracketL = xPrefix + prefixW + gap1
        local xBracketR = xBracketL + lbW + bracketGapW
        -- Center current option within fixed gap
        local optWcur = w(option)
        local xOption = xBracketL + lbW + innerPadL + math.floor((maxOptW - optWcur) / 2 + 0.5)
        love.graphics.setColor(color)
        love.graphics.print(prefix, math.floor(xPrefix + 0.5), math.floor(yBase + 0.5), 0, scale, scale)
        love.graphics.print(leftBracket, math.floor(xBracketL + 0.5), math.floor(yBase + 0.5), 0, scale, scale)
        love.graphics.print(option, math.floor(xOption + 0.5), math.floor(yBase + 0.5), 0, scale, scale)
        love.graphics.print(rightBracket, math.floor(xBracketR + 0.5), math.floor(yBase + 0.5), 0, scale, scale)
        love.graphics.setColor(1, 1, 1, 1)
      end
    end
  end

  -- Shop title overlay (rope + title), slides from top in shop mode
  do
    -- Keep drawing while sliding out until fully hidden (removed coreMsgVisible gating)
    local shouldDraw = false
    if ui and ui.shopOverlayState then
      local y = ui.shopOverlayState.y or 0
      local hiddenY = (ui and ui.shopOverlay and ui.shopOverlay.hiddenY)
          or (ui and ui.infoOverlay and ui.infoOverlay.hiddenY)
          or -((ui and ui.virtual and ui.virtual.H) or 0)
      shouldDraw = (ui._shopMode == true) or (y > hiddenY + 0.5)
    end
    if shouldDraw then
      local overlayX = math.floor(tonumber(ui and ui.shopOverlay and ui.shopOverlay.offsetX) or 0)
      -- Compute overlay Y with gentle bob (hanging sign sway)
      local oy = 0
      do
        if ui and ui.shopOverlayState and ui.shopOverlayState.y then
          oy = math.floor((ui.shopOverlayState.y or 0) + 0.5)
        end
        local bobCfg = (ui and ui.shopOverlay and ui.shopOverlay.bob) or {}
        if bobCfg.enabled ~= false then
          local amp = bobCfg.ampPx or 2
          local freq = bobCfg.freqHz or 0.18
          local t = love.timer.getTime()
          local raw = math.sin(2 * math.pi * freq * t) * amp
          if bobCfg.quantize ~= false then
            local step = math.max(1, bobCfg.pixelStep or 1)
            raw = math.floor(raw / step + 0.5) * step
          end
          oy = oy + raw
        end
      end
      -- Draw rope first
      do
        local imgRope = assets and assets.ui and assets.ui.shopRope
        if imgRope then
          love.graphics.setColor(1, 1, 1, 1)
          local roff = (ui and ui.infoOverlay and ui.infoOverlay.ropeYOffsetPx) or 0
          love.graphics.draw(imgRope, overlayX, oy + roff)
        end
      end
      -- Then draw title
      do
        local imgTitle = assets and assets.ui and assets.ui.shopTitle
        if imgTitle then
          love.graphics.setColor(1, 1, 1, 1)
          love.graphics.draw(imgTitle, overlayX, oy)
        end
        -- Draw the SHOP text above the title sprite, with configurable position and font
        do
          local cfg = (ui and ui.shopOverlay and ui.shopOverlay.text) or {}
          local font = (ui and ui.fontShopTitle) or (ui and ui.fontTitle) or (ui and ui.font)
          if font then love.graphics.setFont(font) end
          local scale = (ui and ui.fontShopTitleScale) or 1
          local txt = (cfg.value or 'SHOP')
          local baseX = math.floor((cfg.x or 0) + overlayX + 0.5)
          local baseY = math.floor((cfg.y or 0) + oy + 0.5)
          local col = cfg.color or { 1, 1, 1, 1 }
          love.graphics.setColor(col)
          -- Piano per-letter bounce (sequential). Falls back to simple print when disabled.
          local p = cfg.piano or {}
          local pianoOn = (p.enabled ~= false)
          if font and pianoOn and (txt and #txt > 0) then
            local delay  = p.perCharDelaySec or 0.08
            local dur    = p.bounceDurSec or 0.26
            local rest   = p.restDurSec or 0
            local amp    = p.ampPx or 8
            local quant  = (p.quantize ~= false)
            local step   = math.max(1, p.pixelStep or 1)
            local now    = love.timer.getTime()
            local nbytes = #txt
            local nchars = (utf8 and utf8.len and utf8.len(txt)) or nbytes
            local cycle  = math.max(0.001, ((nchars - 1) * delay) + dur + rest)
            local t0     = now % cycle
            local pos    = 1
            local i      = 0
            local xcur   = baseX
            while pos and pos <= nbytes do
              local nextPos
              if utf8 and utf8.offset then
                nextPos = utf8.offset(txt, 2, pos)
              else
                nextPos = pos + 1
              end
              local ch = txt:sub(pos, (nextPos and nextPos - 1) or nbytes)
              -- Compute bounce progress window for this character
              local start = i * delay
              local yoff = 0
              if t0 >= start and t0 <= start + dur then
                local u = (t0 - start) / dur    -- 0..1
                -- Ease-out cubic vertical arc (up then down); use sin for symmetric hump
                local s = math.sin(math.pi * u) -- 0..1..0
                local yfloat = -amp * s
                if quant then
                  yoff = -math.floor(math.abs(yfloat) / step + 0.5) * step
                else
                  yoff = yfloat
                end
              end
              love.graphics.print(ch, xcur, baseY + yoff, 0, scale, scale)
              if font then xcur = xcur + font:getWidth(ch) * (scale or 1) end
              if not nextPos then break end
              pos = nextPos
              i = i + 1
            end
          else
            love.graphics.print(txt, baseX, baseY, 0, scale, scale)
          end
          love.graphics.setColor(1, 1, 1, 1)
        end
      end
    end
  end

  -- Item info overlay when hovering a purchased item panel (battlefield mode only)
  local function drawItemInfoOverlay()
    local showOverlay = false
    local oyItem = 0
    -- Block overlay if core selection modal is active
    local blockOverlay = (ui and ui._coreSelect and ui._coreSelect.active) and true or false

    if ui and ui.itemInfoOverlayState and ui.itemInfoOverlayState.y then
      oyItem = math.floor((ui.itemInfoOverlayState.y or 0) + 0.5)
      local hiddenY = (ui and ui.itemInfoOverlay and ui.itemInfoOverlay.hiddenY) or
          -((ui and ui.virtual and ui.virtual.H) or 128)
      -- Draw when either currently hovering or overlay is still sliding out (above hidden)
      showOverlay = ((ui and ui._itemHoverDef) or (oyItem > hiddenY + 0.5)) and (not (ui and ui._shopMode))
    else
      showOverlay = (ui and ui._itemHoverDef) and (not (ui and ui._shopMode)) and true or false
    end

    if blockOverlay then showOverlay = false end

    if showOverlay then
      -- Draw rope first
      do
        local imgRope = assets and assets.ui and assets.ui.informationRope
        if imgRope then
          love.graphics.setColor(1, 1, 1, 1)
          local oy = oyItem
          local roff = (ui and ui.itemInfoOverlay and ui.itemInfoOverlay.ropeYOffsetPx) or 0
          love.graphics.draw(imgRope, 0, oy + roff)
        end
      end
      -- Then draw item information board
      do
        local imgBoard = assets and assets.ui and (assets.ui.itemInformation or assets.ui.information)
        if imgBoard then
          love.graphics.setColor(1, 1, 1, 1)
          local oy = oyItem
          love.graphics.draw(imgBoard, 0, oy)
        end
      end
      -- Text contents: name, effect (wrapped, shop-style), cooldown seconds (shop-style)
      do
        local def = ui and (ui._itemHoverDef or ui._itemHoverDefLast)
        if ui and ui._itemHoverDef then
          ui._itemHoverDefLast = ui._itemHoverDef
        end
        local txtCfg = (ui and ui.itemInfoOverlay and ui.itemInfoOverlay.text)
            or (ui and ui.infoOverlay and ui.infoOverlay.text) or {}
        local layout = (ui and ui.itemShop and ui.itemShop.itemLayout) or {}
        local _icgl = _G.currentGameLang or 'ko'
        local name = ''
        if def then
          local rawName = tostring(def.name or ''):gsub('%s*%([^)]*%)', '')
          local stoneKey = def.id and tostring(def.id):match('^stone_(.+)$')
          if stoneKey then
            name = lang.getStoneName(stoneKey, rawName, _icgl)
          else
            name = lang.getItemName(def.id, rawName, _icgl)
          end
        end
        local effect = ''
        if def then
          effect = lang.getItemEffect(def.id, def.level or 1, tostring(def.effect or ''), _icgl)
        end
        -- Anchor mapping: derive a faux slot anchor so that
        -- slotX + effectOffsetX == txtCfg.x and baseY + effectOffsetY == txtCfg.y
        local img = assets and assets.ui and assets.ui.itemSlot
        local iw = img and img:getWidth() or 40
        local scale = (ui and ui.itemShop and ui.itemShop.slots and ui.itemShop.slots.scale) or 1
        local effOffX = layout.effectOffsetX or (iw * scale + 8)
        local effOffY = layout.effectOffsetY or 18
        local exTarget = txtCfg.x or math.floor((ui.virtual.W or 640) * 0.28)
        local eyTarget = (txtCfg.y or math.floor((ui.virtual.H or 360) * 0.22)) + oyItem
        local slotX = exTarget - effOffX
        local baseY = eyTarget - effOffY
        local lineMul = (txtCfg.lineSpacingMul ~= nil) and txtCfg.lineSpacingMul or 1.45
        -- Name (shop offsets from slot anchor)
        do
          local nx = slotX + math.floor((layout.nameOffsetX or (iw * scale + 8)) + 0.5)
          local ny = baseY + math.floor((layout.nameOffsetY or 4) + 0.5)
          local prevFont = love.graphics.getFont()
          if layout.nameFont then
            love.graphics.setFont(layout.nameFont)
          elseif txtCfg.titleFont then
            love.graphics.setFont(txtCfg.titleFont)
          end
          local nscale = layout.nameScale or txtCfg.titleScale or 1
          love.graphics.setColor(unpack(layout.nameColor or txtCfg.titleColor or { 0.95, 0.95, 0.97, 1.0 }))
          love.graphics.print(name, nx, ny, 0, nscale, nscale)
          if (layout.nameFont or txtCfg.titleFont) and prevFont then love.graphics.setFont(prevFont) end
        end
        -- Effect (wrapped, with number highlighting), shop-style offsets/colors/gaps
        local ex = slotX + math.floor(effOffX + 0.5)
        local ey = baseY + math.floor(effOffY + 0.5)
        -- Render description 1px higher (itemInfoOverlay tweak) without affecting cooldown anchor
        local descYOffsetPx = -2
        local cy = ey + descYOffsetPx
        local cyForCooldownBase = ey -- preserve original baseline for cooldown positioning
        do
          local escale = layout.effectScale or txtCfg.bodyScale or 1
          local prevFont2 = love.graphics.getFont()
          if layout.effectFont then
            love.graphics.setFont(layout.effectFont)
          elseif txtCfg.bodyFont then
            love.graphics.setFont(txtCfg.bodyFont)
          end
          local font = love.graphics.getFont()
          local maxW = math.max(32, math.floor((layout.descMaxWidth or txtCfg.descWrapWidthPx or txtCfg.w or 120) + 0.5))
          local gap = (layout.descLineGapPx ~= nil) and layout.descLineGapPx or (txtCfg.lineGapPx or 2)
          local function wrapLine(text)
            return __slotWrapRichTextWithStatIcons(text, maxW, { font = font, scale = escale, assets = assets })
          end
          local lines = wrapLine(effect)
          local bodyColor = layout.effectColor or txtCfg.bodyColor or { 0.82, 0.84, 0.86, 1.0 }
          local numberColor = (txtCfg.numberColor or { 1.0, 0.839, 0.353, 1 })
          love.graphics.setColor(unpack(bodyColor))
          local function drawRichLine(text, x, y)
            __slotDrawRichTextWithStatIcons(text, x, y, {
              font = font,
              scale = escale,
              bodyColor = bodyColor,
              numberColor = numberColor,
              assets = assets,
            })
          end
          for _, ln in ipairs(lines) do
            drawRichLine(ln, ex, cy)
            cy = cy + math.floor((font:getHeight() * escale) + gap + 0.5)
          end
          -- After drawing description, derive cooldown anchor as if description started at original ey
          local cyForCooldown = cy - descYOffsetPx
          if (layout.effectFont or txtCfg.bodyFont) and prevFont2 then love.graphics.setFont(prevFont2) end
        end
        -- Cooldown text under description (full, no typewriter); match shop placement
        -- For stone items: show probability rows instead of cooldown
        local isStoneItem = def and def.id and type(def.id) == 'string' and def.id:sub(1, 6) == 'stone_'
        if isStoneItem then
          -- Draw stone probability rows (same style as quest card tooltip)
          local stoneKey = def.id:sub(7) -- strip 'stone_' prefix
          local Stone = require('src.game.stone')
          local stoneDef = Stone.get(stoneKey)
          local probs = stoneDef and stoneDef.effect and stoneDef.effect.type == 'unit_spawn_probability' and
              stoneDef.effect.probabilities or nil
          if probs then
            local ug = (Constants and Constants.unitGrades) or {}
            local order = ug.order or { 'normal', 'advanced', 'rare', 'legendary', 'prism' }
            local labels = ug.labels or {}
            local gradeColors = ug.colors or {}
            -- Use the same font as battlefield hover info overlay
            local probFont = layout.effectFont or txtCfg.bodyFont or love.graphics.getFont()
            local prevProbFont = love.graphics.getFont()
            if probFont then love.graphics.setFont(probFont) end
            local font = love.graphics.getFont()
            local rowScale = layout.effectScale or txtCfg.bodyScale or 1
            local scaleUI = ui.scale or 1
            local probGap = (ui and ui.slotBookIcon and ui.slotBookIcon.tooltipRowGapPx)
                or math.floor(4 * scaleUI + 0.5)
            local probStartY = cy - 12
            local labelGapPx = (ui and ui.slotBookIcon and ui.slotBookIcon.tooltipIconGapPx)
                or math.floor(12 * scaleUI + 0.5)
            -- Pre-calculate max label width for column alignment
            local lockW = math.max(7, math.floor((font and font:getHeight() or 8) * rowScale * 0.80 + 0.5))
            local lockH = math.max(8, math.floor((font and font:getHeight() or 8) * rowScale * 0.90 + 0.5))
            local maxLabelW = 0
            local probRows = {}
            for _, k in ipairs(order) do
              local p = tonumber(probs[k]) or 0
              local locked = p <= 0
              local pct = string.format('%.1f%%', p * 100)
              if p * 100 == math.floor(p * 100) then
                pct = string.format('%d%%', p * 100)
              end
              local label = lang.getGradeLabel(k, labels[k] or lang.getGradeLabel(k, k, 'en') or k,
                _G.currentGameLang or 'ko')
              local lw = font and math.floor(font:getWidth(label) * rowScale + 0.5) or 30
              if lw > maxLabelW then maxLabelW = lw end
              probRows[#probRows + 1] = { key = k, label = label, pct = pct, locked = locked }
            end
            local textH = font and font:getHeight() or 8
            local function drawProbabilityLockIcon(x, y)
              local w, h = lockW, lockH
              local bodyW = math.max(5, math.floor(w * 0.86 + 0.5))
              local bodyH = math.max(4, math.floor(h * 0.52 + 0.5))
              local bodyX = math.floor(x + (w - bodyW) * 0.5 + 0.5)
              local bodyY = math.floor(y + h - bodyH + 0.5)
              local shackleW = math.max(4, bodyW - 2)
              local shackleH = math.max(3, math.floor(h * 0.45 + 0.5))
              local shackleX = math.floor(x + (w - shackleW) * 0.5 + 0.5)
              local shackleY = math.floor(y + 1 + 0.5)
              love.graphics.setColor(0.48, 0.48, 0.48, 1)
              love.graphics.rectangle('line', shackleX, shackleY, shackleW, shackleH, 2, 2)
              love.graphics.rectangle('fill', bodyX, bodyY, bodyW, bodyH)
              love.graphics.setColor(0.28, 0.28, 0.28, 1)
              love.graphics.rectangle('fill', bodyX + math.floor(bodyW * 0.5), bodyY + 2, 1, math.max(1, bodyH - 3))
            end
            for _, row in ipairs(probRows) do
              -- Draw grade label with color
              local c = gradeColors[row.key] or { 1, 1, 1, 1 }
              if row.key == 'prism' then
                local t = love.timer.getTime() or 0
                local phase = (t * 0.5) % 1.0
                local twoPi = 2 * math.pi
                local pr = 0.7 + 0.3 * math.cos(twoPi * (phase + 0.00))
                local pg = 0.7 + 0.3 * math.cos(twoPi * (phase + 0.33))
                local pb = 0.7 + 0.3 * math.cos(twoPi * (phase + 0.66))
                love.graphics.setColor(pr, pg, pb, 1)
              else
                love.graphics.setColor(c[1] or 1, c[2] or 1, c[3] or 1, 1)
              end
              love.graphics.print(row.label, ex, probStartY, 0, rowScale, rowScale)
              local valueX = ex + maxLabelW + labelGapPx
              if row.locked then
                drawProbabilityLockIcon(valueX, probStartY + math.floor((textH * rowScale - lockH) * 0.5 + 0.5))
              else
                -- Draw probability value in green, aligned by maxLabelW
                love.graphics.setColor(0.6, 1.0, 0.6, 1)
                love.graphics.print(row.pct, valueX, probStartY, 0, rowScale, rowScale)
              end
              probStartY = probStartY + math.floor(textH * rowScale + probGap + 0.5)
            end
            if prevProbFont then love.graphics.setFont(prevProbFont) end
          end
        else
          do
            local cdCfg = (layout.cooldown) or {}
            local cdText = nil
            local cscale = cdCfg.scale or (txtCfg.bodyScale or 1)
            -- Explicitly set the body font (same as description) to ensure correct font in stone mode
            local prevFontCD = love.graphics.getFont()
            local cdFont = cdCfg.font or layout.effectFont or txtCfg.bodyFont
            if cdFont then love.graphics.setFont(cdFont) end
            local cx, cyText
            if cdCfg.fixedLines and type(cdCfg.fixedLines) == 'number' then
              -- Place as if description had exactly fixedLines
              local escale = layout.effectScale or txtCfg.bodyScale or 1
              local prevFontM = love.graphics.getFont()
              local usedFont = layout.effectFont or txtCfg.bodyFont
              if usedFont then love.graphics.setFont(usedFont) end
              local fontM = love.graphics.getFont()
              local gapM = (layout.descLineGapPx ~= nil) and layout.descLineGapPx or (txtCfg.lineGapPx or 2)
              cx = ex
              cyText = cyForCooldownBase +
                  math.floor(((fontM:getHeight() * escale) + gapM) * cdCfg.fixedLines + (cdCfg.gapPx or 2) + 0.5)
              if (layout.effectFont or txtCfg.bodyFont) and prevFontM then love.graphics.setFont(prevFontM) end
            elseif cdCfg.absolute then
              cx = slotX + math.floor((cdCfg.offsetX or (iw * scale + 8)) + 0.5)
              cyText = baseY + math.floor((cdCfg.offsetY or 18) + 0.5)
            else
              cx = ex
              cyText = cyForCooldown + math.floor((cdCfg.gapPx or 2) + 0.5)
            end
            if cdText and cdText ~= '' then
              love.graphics.setColor(unpack(cdCfg.color or (txtCfg.numberColor or { 1.0, 0.839, 0.353, 1 })))
              love.graphics.print(cdText, cx, cyText, 0, cscale, cscale)
            end
            if cdFont and prevFontCD then love.graphics.setFont(prevFontCD) end
          end
        end -- else (not stone)
        love.graphics.setColor(1, 1, 1, 1)
        -- Clear cached def when overlay fully hidden
        do
          local hiddenY = (ui and ui.itemInfoOverlay and ui.itemInfoOverlay.hiddenY) or
              -((ui and ui.virtual and ui.virtual.H) or 128)
          if oyItem <= hiddenY + 0.5 then
            ui._itemHoverDefLast = nil
          end
        end
      end
    end
  end

  if not stoneMode then
    drawItemInfoOverlay()
  end

  -- Item shop slots (3 sell + 1 delete + 1 reroll) drawn in shop mode under the title overlay
  do
    if ui and ui._shopMode and assets and assets.ui and assets.ui.itemSlot then
      local cfg = ui.itemShop and ui.itemShop.slots or {}
      local layout = ui.itemShop and ui.itemShop.itemLayout or {}
      local img = assets.ui.itemSlot
      local iw, ih = img:getWidth(), img:getHeight()
      local scale = cfg.scale or 1
      local baseX = math.floor((cfg.baseX or 40) + 0.5)
      local baseY = math.floor((cfg.baseY or 170) + 0.5)
      local spacing = math.floor((cfg.spacingPx or 15) + 0.5)
      local deleteGap = math.floor((cfg.deleteGapPx or 30) + 0.5)
      local rerollGap = math.floor((cfg.rerollGapPx or 40) + 0.5)
      local countSell = math.max(1, math.floor(cfg.countSell or 3))
      local countDelete = math.max(0, math.floor(cfg.countDelete or 1))
      local countReroll = math.max(0, math.floor(cfg.countReroll or 1))
      local hcfg = (cfg and cfg.hover) or { liftPx = 4, outlineRadiusPx = 2, outlineThreshold = 0.5 }
      -- Derive pixel-thickness if requested
      local function computeOutlineRadiusPx()
        if hcfg.useUnitPixelThickness then
          local px = nil
          if ui and ui.battle and ui.battle.allySize32 and ui.battle.allySize32 > 0 then
            px = math.max(1, math.floor((ui.battle.allySize32 or 32) / 32 + 0.5))
          elseif ui and ui.battle and ui.battle.unitScale then
            px = math.max(1, math.floor((ui.battle.unitScale or 1) + 0.5))
          end
          if px and px > 0 then return px end
        end
        return hcfg.outlineRadiusPx or 2
      end
      local outlinePx = computeOutlineRadiusPx()
      ui._itemShopHover = ui._itemShopHover or { sell = {}, delete = {}, reroll = {} }
      ui._tutorialShopOfferRects = {}
      -- If settings menu is open, hard-block all item shop hover visuals and interaction state.
      local settingsBlocked = (ui and ui.pauseOverlayState and (ui.pauseOverlayState.settingsMode or ui.pauseOverlayState.active)) and
          true or false
      -- Also block if core selection modal is active
      if ui and ui._coreSelect and ui._coreSelect.active then settingsBlocked = true end

      if settingsBlocked then
        -- Force-reset all hover interpolation values so outlines/effects never render.
        for _, group in pairs(ui._itemShopHover) do
          for _, st in pairs(group) do
            if st then
              st.u = 0
              st.hard = false
              st._typeStart = nil
              st._typeStartCD = nil
            end
          end
        end
        -- Clear any persisted purchased item hover definition & typewriter timers.
        ui._itemHoverDef = nil
        ui._itemHoverSlotIdx = nil
        ui._itemHoverSource = nil
        ui._itemShopTypeState = nil
        ui._itemShopCDState = nil
      end
      local mx = (ui and ui.tooltip and ui.tooltip.mouseX) or -9999
      local my = (ui and ui.tooltip and ui.tooltip.mouseY) or -9999
      -- Block hover if settings menu is open
      if ui and ui.pauseOverlayState and (ui.pauseOverlayState.settingsMode or ui.pauseOverlayState.active) then
        mx = -9999
        my = -9999
      end
      -- Draw sell slots
      local x = baseX
      love.graphics.setColor(1, 1, 1, 1)
      local offers = ui._itemOffers -- expected array of defs (already generated externally)
      local purchased = ui._itemShopPurchased or {}
      for i = 1, countSell do
        local def = offers and offers[i]
        local useImg = img
        if def and def.rarity then
          local r = def.rarity
          if r == 'U' and assets.ui.itemSlotUncommon then
            useImg = assets.ui.itemSlotUncommon
          elseif r == 'R' and assets.ui.itemSlotRare then
            useImg = assets.ui.itemSlotRare
          elseif r == 'L' and assets.ui.itemSlotLegend then
            useImg = assets.ui.itemSlotLegend
          end
        end
        local slotX = x
        -- Apply deny shake offset if active
        if ui._itemShopDenyShake and ui._itemShopDenyShake[i] then
          local s = ui._itemShopDenyShake[i]
          if s.t < s.dur then
            s.t = s.t + love.timer.getDelta()
            local decay = 1.0 - (s.t / s.dur)
            local off = math.sin(s.t * (s.freq or 15) * math.pi * 2) * (s.amp or 5) * decay
            slotX = slotX + off
          else
            ui._itemShopDenyShake[i] = nil
          end
        end
        -- Hover state & lift
        local st = ui._itemShopHover.sell[i] or { u = 0, hard = false }
        ui._itemShopHover.sell[i] = st
        local isPurchased = purchased[i] and true or false
        local curLift = -math.floor((hcfg.liftPx or 0) * ((isPurchased and 0) or (st.u or 0)) + 0.5)
        local testY = baseY + curLift
        local bw, bh = math.floor((useImg:getWidth() or iw) * scale + 0.5),
            math.floor((useImg:getHeight() or ih) * scale + 0.5)
        -- Stable hover with hysteresis: shrink enter rect, expand leave rect
        local hoveredNow = false
        if (not isPurchased) and mx ~= -9999 then
          local insetEnter = math.max(0, math.floor((hcfg.insetEnterPx or 3) + 0.5))
          local expandLeave = math.max(0, math.floor((hcfg.leaveExpandPx or 2) + 0.5))
          local ex0, ex1 = slotX + insetEnter, slotX + bw - insetEnter
          local ey0, ey1 = testY + insetEnter, testY + bh - insetEnter
          local lx0, lx1 = slotX - expandLeave, slotX + bw + expandLeave
          local ly0, ly1 = testY - expandLeave, testY + bh + expandLeave
          if st.hard then
            -- Stay hovered until cursor leaves the expanded box
            hoveredNow = (mx >= lx0 and mx < lx1 and my >= ly0 and my < ly1)
          else
            -- Only enter hover when clearly inside the shrunken box
            hoveredNow = (mx >= ex0 and mx < ex1 and my >= ey0 and my < ey1)
          end
        end
        st.hard = hoveredNow
        local targetU = hoveredNow and 1.0 or 0.0
        if isPurchased then
          st.u = 0
        else
          st.u = (st.u or 0) + (targetU - (st.u or 0)) * 0.25
        end
        local drawY = baseY - math.floor((hcfg.liftPx or 0) * (st.u or 0) + 0.5)
        ui._tutorialShopOfferRects[i] = { x = slotX, y = drawY, w = bw, h = bh }
        -- Draw base slot (greyed out if already purchased this cycle)
        if purchased[i] then
          if ui._deleteMode then
            love.graphics.setColor(0.3, 0.3, 0.3, 1.0)
          else
            love.graphics.setColor(0.6, 0.6, 0.6, 1.0)
          end
        elseif ui._deleteMode then
          love.graphics.setColor(0.5, 0.5, 0.5, 1.0)
        else
          love.graphics.setColor(1, 1, 1, 1)
        end
        love.graphics.draw(useImg, slotX, drawY, 0, scale, scale)
        -- Outline on hover (like corescrollbutton)
        if (st.u or 0) > 0.01 and (not purchased[i]) then
          local sh = getImageOutlineShader()
          love.graphics.setShader(sh)
          local uIw, uIh = useImg:getWidth(), useImg:getHeight()
          sh:send('texelStep', { 1.0 / (uIw * scale), 1.0 / (uIh * scale) })
          local baseOutline = hcfg.outlineColor or { 237 / 255, 230 / 255, 243 / 255, 1.0 }
          local outlineCol = baseOutline
          if ui._deleteMode then
            outlineCol = { baseOutline[1] * 0.5, baseOutline[2] * 0.5, baseOutline[3] * 0.5, baseOutline[4] or 1.0 }
          end
          sh:send('outlineColor', outlineCol)
          sh:send('threshold', (hcfg.outlineThreshold ~= nil) and hcfg.outlineThreshold or 0.5)
          sh:send('radiusPx', outlinePx)
          love.graphics.setColor(1, 1, 1, 1)
          love.graphics.draw(useImg, slotX, drawY, 0, scale, scale)
          love.graphics.setShader()
        end

        -- Draw item item contents if available
        if def then
          local dim = purchased[i]
          local existingItem = nil
          if ui._itemPurchased then
            for _, item in ipairs(ui._itemPurchased) do
              if item.id == def.id then
                existingItem = item
                break
              end
            end
          end
          -- Icon
          local iconImg = Item.getIcon(def)
          if iconImg then
            local iconScale = (def and def.iconScale) or layout.iconScale or 1
            local iconW = iconImg:getWidth() * iconScale
            local slotW = iw * scale
            local iox
            if layout.centerIcon then
              iox = slotX + math.floor((slotW - iconW) / 2 + (layout.iconOffsetX or 0) + 0.5)
            else
              iox = slotX + math.floor((layout.iconOffsetX or 4) + 0.5)
            end
            -- Lower icon slightly (was default offsetY or 4); add +3 px for visual balance
            local ioy = drawY + math.floor(((layout.iconOffsetY or 4) + 3) + 0.5)
            if dim and ui._deleteMode then
              love.graphics.setColor(0.25, 0.25, 0.25, 1.0)
            elseif dim or (ui._deleteMode) then
              love.graphics.setColor(0.55, 0.55, 0.55, 1.0)
            else
              love.graphics.setColor(1, 1, 1, 1)
            end
            love.graphics.draw(iconImg, iox, ioy, 0, iconScale, iconScale)

            -- Draw upgrade overlay if applicable
            if ui._itemPurchased and assets.ui.itemUpgradeIcon then
              local showUpgrade = false
              if existingItem then
                if dim then
                  -- If purchased, only show if it resulted in a level > 1 (meaning it was an upgrade)
                  if (existingItem.level or 1) > 1 then
                    showUpgrade = true
                  end
                else
                  -- If not purchased, show if we own it (it's an upgrade offer)
                  showUpgrade = true
                end
              end

              if showUpgrade then
                if dim and ui._deleteMode then
                  love.graphics.setColor(0.25, 0.25, 0.25, 1.0)
                elseif dim or (ui._deleteMode) then
                  love.graphics.setColor(0.55, 0.55, 0.55, 1.0)
                else
                  love.graphics.setColor(1, 1, 1, 1)
                end
                love.graphics.draw(assets.ui.itemUpgradeIcon, iox, ioy, 0, iconScale, iconScale)
              end
            end
          end
          -- Price (numeric only; remove currency word)
          local priceStr = nil
          local displayPrice = def and def.price
          if def and type(def.prices) == 'table' then
            local offerLevel
            if dim and existingItem then
              offerLevel = math.max(1, math.floor(tonumber(existingItem.level or 1) or 1))
            else
              offerLevel = ((existingItem and existingItem.level) or 0) + 1
            end
            displayPrice = def.prices[offerLevel] or def.prices[#def.prices] or def.price
          end
          if displayPrice then
            priceStr = tostring(displayPrice)
          end
          if priceStr then
            local py = drawY + math.floor((layout.priceOffsetY or 38) + 0.5)
            local prevFont = love.graphics.getFont()
            if layout.priceFont then love.graphics.setFont(layout.priceFont) end
            local fontObj = love.graphics.getFont()
            local basePriceColor = layout.priceColor or { 0.95, 0.92, 0.35, 1.0 }
            if dim and ui._deleteMode then
              local r, g, b, a = basePriceColor[1] or 1, basePriceColor[2] or 1, basePriceColor[3] or 1,
                  basePriceColor[4] or 1
              love.graphics.setColor(r * 0.3, g * 0.3, b * 0.3, a)
            elseif dim or (ui._deleteMode) then
              -- Slightly desaturate/dim price when purchased or in delete mode
              local r, g, b, a = basePriceColor[1] or 1, basePriceColor[2] or 1, basePriceColor[3] or 1,
                  basePriceColor[4] or 1
              love.graphics.setColor(r * 0.6, g * 0.6, b * 0.6, a)
            else
              love.graphics.setColor(unpack(basePriceColor))
            end
            local pscale = layout.priceScale or 1
            local slotW = iw * scale
            local priceW = fontObj:getWidth(priceStr) * pscale
            -- Center price, then apply optional horizontal offset from config (priceOffsetX)
            local centerX = (slotW - priceW) * 0.5
            local px = slotX + math.floor(centerX + (layout.priceOffsetX or 0) + 0.5)
            love.graphics.print(priceStr, px, py, 0, pscale, pscale)
            if layout.priceFont and prevFont then love.graphics.setFont(prevFont) end
          end
          -- Show name/effect only when this slot is hovered and not purchased; effect uses typewriter reveal
          if hoveredNow then
            ui._itemHoverSlotIdx = i
            ui._itemHoverSource = 'shop'
          end
          if hoveredNow and (not dim) then
            -- Name
            local _sncgl = _G.currentGameLang or 'ko'
            local name = ''
            do
              local rawName = def.name or ''
              if layout.stripEnglishParen then
                rawName = rawName:gsub('%s*%([^)]*%)', '')
              end
              local stoneKey = def.id and tostring(def.id):match('^stone_(.+)$')
              if stoneKey then
                name = lang.getStoneName(stoneKey, rawName, _sncgl)
              else
                name = lang.getItemName(def.id, rawName, _sncgl)
              end
            end
            -- Align all name/effect/cooldown text to the first slot's X (baseX) regardless of individual slotX
            local nx = baseX + math.floor((layout.nameOffsetX or (iw * scale + 8)) + 0.5)
            -- Keep name fixed to baseline even when slot floats
            local ny = baseY + math.floor((layout.nameOffsetY or 4) + 0.5)
            local prevFont = love.graphics.getFont()
            if layout.nameFont then love.graphics.setFont(layout.nameFont) end
            love.graphics.setColor(unpack(layout.nameColor or { 0.95, 0.95, 0.97, 1.0 }))
            local nscale = layout.nameScale or 1
            love.graphics.print(name, nx, ny, 0, nscale, nscale)
            if layout.nameFont and prevFont then love.graphics.setFont(prevFont) end

            -- Effect description (typewriter from left)
            local _scgl = _G.currentGameLang or 'ko'
            local effect = lang.getItemEffect(def.id, def.level or 1, def.effect or '', _scgl)

            -- UPGRADE LOGIC: Calculate dynamic description if applicable
            if ui._itemPurchased then
              local isPurchasedSlot = purchased[i]
              local inInventory = false
              for _, item in ipairs(ui._itemPurchased) do
                if item.id == def.id then
                  inInventory = true
                  local currentLevel = item.level or 1
                  local showLevel = currentLevel

                  if not isPurchasedSlot then
                    showLevel = showLevel + 1
                  end

                  local maxLv = def.maxLevel or 5
                  if showLevel > maxLv then showLevel = maxLv end

                  effect = lang.getItemEffect(def.id, showLevel,
                    def.getEffectDescription and def:getEffectDescription(showLevel) or effect, _scgl)
                  break
                end
              end

              if (not inInventory) and isPurchasedSlot then
                effect = lang.getItemEffect(def.id, 1, def.getEffectDescription and def:getEffectDescription(1) or effect,
                  _scgl)
              end
            end

            if effect ~= '' then
              -- Manage hover-start timestamp per slot for typewriter
              st._typeStart = st._typeStart or nil
              if not st._typeStart then st._typeStart = love.timer.getTime() end
              local nowT = love.timer.getTime()
              local cps = (ui and ui.itemShop and ui.itemShop.typeCharsPerSec)
                  or (ui and ui.coreMessage and ui.coreMessage.typeCharsPerSec)
                  or 14
              local elapsed = math.max(0, nowT - (st._typeStart or nowT))
              local maxChars = math.max(0, math.floor(elapsed * cps + 0.0001))
              -- Safe UTF-8 substring of effect up to maxChars
              local src = tostring(effect)
              local function utf8_take(s, n)
                local u8 = rawget(_G, 'utf8'); if not u8 then
                  local ok, m = pcall(require, 'utf8'); if ok then u8 = m end
                end
                if not u8 or not u8.offset then
                  return s:sub(1, n)
                end
                if n <= 0 then return '' end
                local last = u8.offset(s, n + 1)
                if last then return s:sub(1, last - 1) else return s end
              end
              local u8 = rawget(_G, 'utf8'); if not u8 then
                local ok, m = pcall(require, 'utf8'); if ok then u8 = m end
              end
              local function utf8_len(s) return (u8 and u8.len and u8.len(s)) or #s end
              local ex = baseX + math.floor((layout.effectOffsetX or (iw * scale + 8)) + 0.5)
              -- Keep effect fixed to baseline even when slot floats
              local ey = baseY + math.floor((layout.effectOffsetY or 18) + 0.5)
              local maxW = math.max(32, math.floor((layout.descMaxWidth or 120) + 0.5))
              local gap = (layout.descLineGapPx ~= nil) and layout.descLineGapPx or 2
              local escale = layout.effectScale or 1
              local prevFont2 = love.graphics.getFont()
              if layout.effectFont then love.graphics.setFont(layout.effectFont) end
              local font = love.graphics.getFont()
              local function wrapLine(text)
                return __slotWrapRichTextWithStatIcons(text, maxW, { font = font, scale = escale, assets = assets })
              end
              -- Wrap FULL text to ensure stable layout
              local fullLines = wrapLine(src)
              local bodyColor = layout.effectColor or { 0.82, 0.84, 0.86, 1.0 }
              -- Match numeric highlight color to the rank-3 info board skill description
              local infoCfg = (ui and ui.infoOverlay and ui.infoOverlay.text) or {}
              local numberColor = (infoCfg.numberColor or { 1.0, 0.839, 0.353, 1 })
              love.graphics.setColor(unpack(bodyColor))
              local cy = ey
              -- Draw line with numeric segments highlighted (same rule as info board)
              local function drawRichLine(text, x, y)
                __slotDrawRichTextWithStatIcons(text, x, y, {
                  font = font,
                  scale = escale,
                  bodyColor = bodyColor,
                  numberColor = numberColor,
                  assets = assets,
                })
              end
              -- Render lines progressively
              local currentChars = maxChars
              for _, ln in ipairs(fullLines) do
                if currentChars <= 0 then break end
                local len = utf8_len(ln)
                local vis = ln
                if currentChars < len then
                  vis = utf8_take(ln, currentChars)
                  drawRichLine(vis, ex, cy)
                  currentChars = 0
                else
                  drawRichLine(vis, ex, cy)
                  currentChars = currentChars - len - 1 -- consume line + implicit space/newline
                end
                cy = cy + math.floor((font:getHeight() * escale) + gap + 0.5)
              end
              st._typeStartCD = nil
              if layout.effectFont and prevFont2 then love.graphics.setFont(prevFont2) end
            end
          else
            -- Not hovered: ensure typewriter resets so it restarts next time
            st._typeStart = nil
            st._typeStartCD = nil
          end
          love.graphics.setColor(1, 1, 1, 1)
        end
        x = x + math.floor(iw * scale + spacing + 0.5)
      end
      -- Extra gap then delete slot(s)
      x = x + deleteGap - spacing
      for i = 1, countDelete do
        local st = ui._itemShopHover.delete[i] or { u = 0, hard = false }
        ui._itemShopHover.delete[i] = st
        local curLift = -math.floor((hcfg.liftPx or 0) * (st.u or 0) + 0.5)
        local testY = baseY + curLift
        local bw, bh = math.floor(iw * scale + 0.5), math.floor(ih * scale + 0.5)
        local hoveredNow = false
        if mx ~= -9999 then
          local insetEnter = math.max(0, math.floor((hcfg.insetEnterPx or 3) + 0.5))
          local expandLeave = math.max(0, math.floor((hcfg.leaveExpandPx or 2) + 0.5))
          local ex0, ex1 = x + insetEnter, x + bw - insetEnter
          local ey0, ey1 = testY + insetEnter, testY + bh - insetEnter
          local lx0, lx1 = x - expandLeave, x + bw + expandLeave
          local ly0, ly1 = testY - expandLeave, testY + bh + expandLeave
          if st.hard then
            hoveredNow = (mx >= lx0 and mx < lx1 and my >= ly0 and my < ly1)
          else
            hoveredNow = (mx >= ex0 and mx < ex1 and my >= ey0 and my < ey1)
          end
        end
        st.hard = hoveredNow
        local targetU = hoveredNow and 1.0 or 0.0
        st.u = (st.u or 0) + (targetU - (st.u or 0)) * 0.25
        local drawY = baseY - math.floor((hcfg.liftPx or 0) * (st.u or 0) + 0.5)

        -- Draw delete slot (tinted red if active, or just distinct)
        if ui._deleteMode then
          love.graphics.setColor(1.0, 1.0, 1.0, 1.0) -- Normal color when active
        else
          love.graphics.setColor(1.0, 1.0, 1.0, 1.0) -- Normal color normally
        end
        love.graphics.draw(img, x, drawY, 0, scale, scale)
        love.graphics.setColor(1, 1, 1, 1)

        -- Outline on hover
        if (st.u or 0) > 0.01 then
          local sh = getImageOutlineShader()
          love.graphics.setShader(sh)
          sh:send('texelStep', { 1.0 / (iw * scale), 1.0 / (ih * scale) })
          sh:send('outlineColor', { 193 / 255, 59 / 255, 59 / 255, 1.0 }) -- #c13b3b
          sh:send('threshold', (hcfg.outlineThreshold ~= nil) and hcfg.outlineThreshold or 0.5)
          sh:send('radiusPx', outlinePx)
          love.graphics.setColor(1, 1, 1, 1)
          love.graphics.draw(img, x, drawY, 0, scale, scale)
          love.graphics.setShader()
        end

        -- Delete icon inside slot
        if assets and assets.ui and assets.ui.itemDeleteIcon then
          local iconImg = assets.ui.itemDeleteIcon
          local iconScale = (layout.iconScale or 1)
          local iconW = iconImg:getWidth() * iconScale
          local slotW = iw * scale
          local iox
          if layout.centerIcon then
            iox = x + math.floor((slotW - iconW) / 2 + (layout.iconOffsetX or 0) + 0.5)
          else
            iox = x + math.floor((layout.iconOffsetX or 4) + 0.5)
          end
          local ioy = drawY + math.floor(((layout.iconOffsetY or 4) + 3) + 0.5)
          love.graphics.setColor(1, 1, 1, 1)
          love.graphics.draw(iconImg, iox, ioy, 0, iconScale, iconScale)
        end

        -- Price (always "0" for delete slot)
        do
          local py = drawY + math.floor((layout.priceOffsetY or 38) + 0.5)
          local prevFont = love.graphics.getFont()
          if layout.priceFont then love.graphics.setFont(layout.priceFont) end
          local fontObj = love.graphics.getFont()
          local basePriceColor = layout.priceColor or { 0.95, 0.92, 0.35, 1.0 }
          love.graphics.setColor(unpack(basePriceColor))
          local pscale = layout.priceScale or 1
          local slotW = iw * scale
          local priceW = fontObj:getWidth('0') * pscale
          local centerX = (slotW - priceW) * 0.5
          local px = x + math.floor(centerX + (layout.priceOffsetX or 0) + 0.5)
          love.graphics.print('0', px, py, 0, pscale, pscale)
          if layout.priceFont and prevFont then love.graphics.setFont(prevFont) end
        end

        -- Hover tooltip (title + description) for delete slot with typewriter effect
        if hoveredNow then
          local nx = baseX + math.floor((layout.nameOffsetX or (iw * scale + 8)) + 0.5)
          local ny = baseY + math.floor((layout.nameOffsetY or 4) + 0.5)
          local prevFont = love.graphics.getFont()
          if layout.nameFont then love.graphics.setFont(layout.nameFont) end
          love.graphics.setColor(unpack(layout.nameColor or { 0.95, 0.95, 0.97, 1.0 }))
          local nscale = layout.nameScale or 1
          love.graphics.print(lang.getText('delete_mode_name', _G.currentGameLang or 'ko'), nx, ny, 0, nscale, nscale)
          if layout.nameFont and prevFont then love.graphics.setFont(prevFont) end

          -- Description with typewriter effect
          local refundRate = (Upgrade.getItemRefundRate and Upgrade.getItemRefundRate()) or 0.5
          local descKey = (refundRate >= 0.8) and 'delete_mode_desc_upgraded' or 'delete_mode_desc'
          local desc = lang.getText(descKey, _G.currentGameLang or 'ko')
          -- Manage hover-start timestamp for typewriter
          st._typeStart = st._typeStart or nil
          if not st._typeStart then st._typeStart = love.timer.getTime() end
          local nowT = love.timer.getTime()
          local cps = (ui and ui.itemShop and ui.itemShop.typeCharsPerSec)
              or (ui and ui.coreMessage and ui.coreMessage.typeCharsPerSec)
              or 14
          local elapsed = math.max(0, nowT - (st._typeStart or nowT))
          local maxChars = math.max(0, math.floor(elapsed * cps + 0.0001))
          -- Safe UTF-8 substring
          local function utf8_take(s, n)
            local u8 = rawget(_G, 'utf8'); if not u8 then
              local ok, m = pcall(require, 'utf8'); if ok then u8 = m end
            end
            if not u8 or not u8.offset then return s:sub(1, n) end
            if n <= 0 then return '' end
            local last = u8.offset(s, n + 1)
            if last then return s:sub(1, last - 1) else return s end
          end
          local u8 = rawget(_G, 'utf8'); if not u8 then
            local ok, m = pcall(require, 'utf8'); if ok then u8 = m end
          end
          local function utf8_len(s) return (u8 and u8.len and u8.len(s)) or #s end
          local ex = baseX + math.floor((layout.effectOffsetX or (iw * scale + 8)) + 0.5)
          local ey = baseY + math.floor((layout.effectOffsetY or 18) + 0.5)
          local maxW = math.max(32, math.floor((layout.descMaxWidth or 120) + 0.5))
          local gap = (layout.descLineGapPx ~= nil) and layout.descLineGapPx or 2
          local escale = layout.effectScale or 1
          local prevFont2 = love.graphics.getFont()
          if layout.effectFont then love.graphics.setFont(layout.effectFont) end
          local font = love.graphics.getFont()
          local function textW(s)
            return _G.__slotMeasureUiTextWidth(font, s) * escale
          end
          local function wrapLine(text)
            text = tostring(text or '')
            if textW(text) <= maxW then return { text } end
            local out = {}
            local cur = ''
            local function pushLongWord(word)
              for ch in tostring(word or ''):gmatch('[%z\1-\127\194-\244][\128-\191]*') do
                local test = cur .. ch
                if cur == '' or textW(test) <= maxW then
                  cur = test
                else
                  table.insert(out, cur)
                  cur = ch
                end
              end
            end
            for w in text:gmatch('%S+') do
              local test = (cur == '' and w) or (cur .. ' ' .. w)
              if textW(test) <= maxW then
                cur = test
              else
                if cur ~= '' then table.insert(out, cur) end
                cur = ''
                if textW(w) <= maxW then
                  cur = w
                else
                  pushLongWord(w)
                end
              end
            end
            if cur ~= '' then table.insert(out, cur) end
            return out
          end
          -- Wrap FULL text to ensure stable layout
          local fullLines = wrapLine(desc)
          local bodyColor = layout.effectColor or { 0.82, 0.84, 0.86, 1.0 }
          local infoCfg = (ui and ui.infoOverlay and ui.infoOverlay.text) or {}
          local numberColor = (infoCfg.numberColor or { 1.0, 0.839, 0.353, 1 })
          local cy = ey
          local function drawRichLine(text, x2, y2)
            if text == '' then return end
            local function advance(s)
              return math.floor(textW(s) + 0.5)
            end
            local i2 = 1
            local n2 = #text
            while i2 <= n2 do
              local s, e = string.find(text, "[%+%-]?%d[%d,%.]*", i2)
              if not s then
                local seg = text:sub(i2)
                love.graphics.setColor(bodyColor)
                love.graphics.print(seg, x2, y2, 0, escale, escale)
                x2 = x2 + advance(seg)
                break
              end
              if s > i2 then
                local pre = text:sub(i2, s - 1)
                love.graphics.setColor(bodyColor)
                love.graphics.print(pre, x2, y2, 0, escale, escale)
                x2 = x2 + advance(pre)
              end
              local ext = e
              local nxt = text:sub(ext + 1, ext + 1)
              if nxt == '%' or nxt == 'x' or nxt == 'X' then ext = ext + 1 end
              local num = text:sub(s, ext)
              love.graphics.setColor(numberColor)
              love.graphics.print(num, x2, y2, 0, escale, escale)
              x2 = x2 + advance(num)
              i2 = ext + 1
            end
          end
          -- Render lines progressively with typewriter
          local currentChars = maxChars
          for _, ln in ipairs(fullLines) do
            if currentChars <= 0 then break end
            local len = utf8_len(ln)
            local vis = ln
            if currentChars < len then
              vis = utf8_take(ln, currentChars)
              drawRichLine(vis, ex, cy)
              currentChars = 0
            else
              drawRichLine(vis, ex, cy)
              currentChars = currentChars - len - 1
            end
            cy = cy + math.floor((font:getHeight() * escale) + gap + 0.5)
          end
          if layout.effectFont and prevFont2 then love.graphics.setFont(prevFont2) end
        else
          -- Not hovered: reset typewriter state
          st._typeStart = nil
        end

        x = x + math.floor(iw * scale + spacing + 0.5)
      end

      -- Extra gap then reroll slot(s)
      x = x + rerollGap - spacing -- adjust since we added one spacing after last sell
      for i = 1, countReroll do
        -- Reroll hover
        local st = ui._itemShopHover.reroll[i] or { u = 0, hard = false }
        ui._itemShopHover.reroll[i] = st
        local curLift = -math.floor((hcfg.liftPx or 0) * (st.u or 0) + 0.5)
        local testY = baseY + curLift
        local bw, bh = math.floor(iw * scale + 0.5), math.floor(ih * scale + 0.5)
        local hoveredNow = false
        if mx ~= -9999 then
          local insetEnter = math.max(0, math.floor((hcfg.insetEnterPx or 3) + 0.5))
          local expandLeave = math.max(0, math.floor((hcfg.leaveExpandPx or 2) + 0.5))
          local ex0, ex1 = x + insetEnter, x + bw - insetEnter
          local ey0, ey1 = testY + insetEnter, testY + bh - insetEnter
          local lx0, lx1 = x - expandLeave, x + bw + expandLeave
          local ly0, ly1 = testY - expandLeave, testY + bh + expandLeave
          if st.hard then
            hoveredNow = (mx >= lx0 and mx < lx1 and my >= ly0 and my < ly1)
          else
            hoveredNow = (mx >= ex0 and mx < ex1 and my >= ey0 and my < ey1)
          end
        end
        st.hard = hoveredNow
        local targetU = hoveredNow and 1.0 or 0.0
        st.u = (st.u or 0) + (targetU - (st.u or 0)) * 0.25
        local drawY = baseY - math.floor((hcfg.liftPx or 0) * (st.u or 0) + 0.5)
        -- Draw base reroll slot
        if ui._deleteMode then
          love.graphics.setColor(0.5, 0.5, 0.5, 1.0)
        else
          love.graphics.setColor(1, 1, 1, 1)
        end
        love.graphics.draw(img, x, drawY, 0, scale, scale)
        love.graphics.setColor(1, 1, 1, 1)
        -- Outline on hover
        if (st.u or 0) > 0.01 then
          local sh = getImageOutlineShader()
          love.graphics.setShader(sh)
          sh:send('texelStep', { 1.0 / (iw * scale), 1.0 / (ih * scale) })
          local baseOutline = hcfg.outlineColor or { 237 / 255, 230 / 255, 243 / 255, 1.0 }
          local outlineCol = baseOutline
          if ui._deleteMode then
            outlineCol = { baseOutline[1] * 0.5, baseOutline[2] * 0.5, baseOutline[3] * 0.5, baseOutline[4] or 1.0 }
          end
          sh:send('outlineColor', outlineCol)
          sh:send('threshold', (hcfg.outlineThreshold ~= nil) and hcfg.outlineThreshold or 0.5)
          sh:send('radiusPx', outlinePx)
          love.graphics.setColor(1, 1, 1, 1)
          love.graphics.draw(img, x, drawY, 0, scale, scale)
          love.graphics.setShader()
        end

        -- Reroll icon inside slot
        if assets and assets.ui and assets.ui.itemRerollIcon then
          local iconImg = assets.ui.itemRerollIcon
          local iconScale = (layout.iconScale or 1)
          local iconW = iconImg:getWidth() * iconScale
          local slotW = iw * scale
          local iox
          if layout.centerIcon then
            iox = x + math.floor((slotW - iconW) / 2 + (layout.iconOffsetX or 0) + 0.5)
          else
            iox = x + math.floor((layout.iconOffsetX or 4) + 0.5)
          end
          local ioy = drawY + math.floor(((layout.iconOffsetY or 4) + 3) + 0.5)
          if ui._deleteMode then
            love.graphics.setColor(0.55, 0.55, 0.55, 1.0)
          else
            love.graphics.setColor(1, 1, 1, 1)
          end
          love.graphics.draw(iconImg, iox, ioy, 0, iconScale, iconScale)
        end

        -- Price (current reroll cost)
        do
          local rerollDiscount = (Upgrade and Upgrade.getShopFirstRerollDiscount and Upgrade.getShopFirstRerollDiscount()) or 0
          local rerollBaseCost = math.max(0, 2 - math.max(0, math.floor(tonumber(rerollDiscount) or 0)))
          local rerollCost = (ui and ui._itemRerollCost) or rerollBaseCost
          local py = drawY + math.floor((layout.priceOffsetY or 38) + 0.5)
          local prevFont = love.graphics.getFont()
          if layout.priceFont then love.graphics.setFont(layout.priceFont) end
          local fontObj = love.graphics.getFont()
          local basePriceColor = layout.priceColor or { 0.95, 0.92, 0.35, 1.0 }
          if ui._deleteMode then
            love.graphics.setColor(basePriceColor[1] * 0.6, basePriceColor[2] * 0.6, basePriceColor[3] * 0.6,
              basePriceColor[4] or 1)
          else
            love.graphics.setColor(unpack(basePriceColor))
          end
          local pscale = layout.priceScale or 1
          local slotW = iw * scale
          local isFree = (ui and ui._freeRerollPending == true)
          local priceStr = isFree and "0" or tostring(rerollCost)

          -- Apply a special color for Free reroll if needed
          if isFree then
            love.graphics.setColor(0.2, 0.75, 0.3, 1.0) -- Darker green for Free
          end

          local priceW = fontObj:getWidth(priceStr) * pscale
          local centerX = (slotW - priceW) * 0.5
          local px = x + math.floor(centerX + (layout.priceOffsetX or 0) + 0.5)
          love.graphics.print(priceStr, px, py, 0, pscale, pscale)
          if layout.priceFont and prevFont then love.graphics.setFont(prevFont) end
        end

        -- Hover tooltip (title + description) for reroll slot with typewriter effect
        if hoveredNow then
          local nx = baseX + math.floor((layout.nameOffsetX or (iw * scale + 8)) + 0.5)
          local ny = baseY + math.floor((layout.nameOffsetY or 4) + 0.5)
          local prevFont = love.graphics.getFont()
          if layout.nameFont then love.graphics.setFont(layout.nameFont) end
          love.graphics.setColor(unpack(layout.nameColor or { 0.95, 0.95, 0.97, 1.0 }))
          local nscale = layout.nameScale or 1
          love.graphics.print(lang.getText('reroll_name', _G.currentGameLang or 'ko'), nx, ny, 0, nscale, nscale)
          if layout.nameFont and prevFont then love.graphics.setFont(prevFont) end

          -- Description with typewriter effect
          local desc = lang.getText('reroll_desc', _G.currentGameLang or 'ko')
          -- Manage hover-start timestamp for typewriter
          st._typeStart = st._typeStart or nil
          if not st._typeStart then st._typeStart = love.timer.getTime() end
          local nowT = love.timer.getTime()
          local cps = (ui and ui.itemShop and ui.itemShop.typeCharsPerSec)
              or (ui and ui.coreMessage and ui.coreMessage.typeCharsPerSec)
              or 14
          local elapsed = math.max(0, nowT - (st._typeStart or nowT))
          local maxChars = math.max(0, math.floor(elapsed * cps + 0.0001))
          -- Safe UTF-8 substring
          local function utf8_take(s, n)
            local u8 = rawget(_G, 'utf8'); if not u8 then
              local ok, m = pcall(require, 'utf8'); if ok then u8 = m end
            end
            if not u8 or not u8.offset then return s:sub(1, n) end
            if n <= 0 then return '' end
            local last = u8.offset(s, n + 1)
            if last then return s:sub(1, last - 1) else return s end
          end
          local u8 = rawget(_G, 'utf8'); if not u8 then
            local ok, m = pcall(require, 'utf8'); if ok then u8 = m end
          end
          local function utf8_len(s) return (u8 and u8.len and u8.len(s)) or #s end
          local ex = baseX + math.floor((layout.effectOffsetX or (iw * scale + 8)) + 0.5)
          local ey = baseY + math.floor((layout.effectOffsetY or 18) + 0.5)
          local maxW = math.max(32, math.floor((layout.descMaxWidth or 120) + 0.5))
          local gap = (layout.descLineGapPx ~= nil) and layout.descLineGapPx or 2
          local escale = layout.effectScale or 1
          local prevFont2 = love.graphics.getFont()
          if layout.effectFont then love.graphics.setFont(layout.effectFont) end
          local font = love.graphics.getFont()
          local function textW(s)
            return _G.__slotMeasureUiTextWidth(font, s) * escale
          end
          local function wrapLine(text)
            text = tostring(text or '')
            if textW(text) <= maxW then return { text } end
            local out = {}
            local cur = ''
            local function pushLongWord(word)
              for ch in tostring(word or ''):gmatch('[%z\1-\127\194-\244][\128-\191]*') do
                local test = cur .. ch
                if cur == '' or textW(test) <= maxW then
                  cur = test
                else
                  table.insert(out, cur)
                  cur = ch
                end
              end
            end
            for w in text:gmatch('%S+') do
              local test = (cur == '' and w) or (cur .. ' ' .. w)
              if textW(test) <= maxW then
                cur = test
              else
                if cur ~= '' then table.insert(out, cur) end
                cur = ''
                if textW(w) <= maxW then
                  cur = w
                else
                  pushLongWord(w)
                end
              end
            end
            if cur ~= '' then table.insert(out, cur) end
            return out
          end
          local fullLines = wrapLine(desc)
          local bodyColor = layout.effectColor or { 0.82, 0.84, 0.86, 1.0 }
          local cy = ey
          -- Render lines progressively with typewriter
          local currentChars = maxChars
          for _, ln in ipairs(fullLines) do
            if currentChars <= 0 then break end
            local len = utf8_len(ln)
            local vis = ln
            if currentChars < len then
              vis = utf8_take(ln, currentChars)
              love.graphics.setColor(unpack(bodyColor))
              love.graphics.print(vis, ex, cy, 0, escale, escale)
              currentChars = 0
            else
              love.graphics.setColor(unpack(bodyColor))
              love.graphics.print(vis, ex, cy, 0, escale, escale)
              currentChars = currentChars - len - 1
            end
            cy = cy + math.floor((font:getHeight() * escale) + gap + 0.5)
          end
          if layout.effectFont and prevFont2 then love.graphics.setFont(prevFont2) end
        else
          -- Not hovered: reset typewriter state
          st._typeStart = nil
        end

        x = x + math.floor(iw * scale + spacing + 0.5)
      end
      love.graphics.setColor(1, 1, 1, 1)
    end
  end

  -- In shop mode, show hovered purchased item info at the same position as shop items, with typewriter effect
  do
    if ui and ui._shopMode
        and (not (ui.pauseOverlayState and (ui.pauseOverlayState.settingsMode or ui.pauseOverlayState.active)))
        and ui._itemHoverDef and assets and assets.ui and assets.ui.itemSlot then
      local cfg = ui.itemShop and ui.itemShop.slots or {}
      local layout = ui.itemShop and ui.itemShop.itemLayout or {}
      local img = assets.ui.itemSlot
      local iw, ih = img:getWidth(), img:getHeight()
      local scale = cfg.scale or 1
      local baseX = math.floor((cfg.baseX or 40) + 0.5)
      local baseY = math.floor((cfg.baseY or 170) + 0.5)
      local slotX = baseX -- anchor to the first sell slot position
      -- Prefer per-item name without trailing English parens
      local def = ui._itemHoverDef
      local _picgl = _G.currentGameLang or 'ko'
      local name = ''
      do
        local rawName = def and (def.name or '') or ''
        if layout.stripEnglishParen and rawName ~= '' then
          rawName = rawName:gsub('%s*%([^)]*%)', '')
        end
        if def then
          local stoneKey = def.id and tostring(def.id):match('^stone_(.+)$')
          if stoneKey then
            name = lang.getStoneName(stoneKey, rawName, _picgl)
          else
            name = lang.getItemName(def.id, rawName, _picgl)
          end
        end
      end
      -- Draw name
      do
        local nx = slotX + math.floor((layout.nameOffsetX or (iw * scale + 8)) + 0.5)
        local ny = baseY + math.floor((layout.nameOffsetY or 4) + 0.5)
        local prevFont = love.graphics.getFont()
        if layout.nameFont then love.graphics.setFont(layout.nameFont) end
        love.graphics.setColor(unpack(layout.nameColor or { 0.95, 0.95, 0.97, 1.0 }))
        local nscale = layout.nameScale or 1
        love.graphics.print(name, nx, ny, 0, nscale, nscale)
        if layout.nameFont and prevFont then love.graphics.setFont(prevFont) end
      end
      -- Draw effect with typewriter reveal
      do
        local _pecgl = _G.currentGameLang or 'ko'
        local effect = def and lang.getItemEffect(def.id, def.level or 1, def.effect or '', _pecgl) or ''

        -- If this is an upgrade offer, show the NEXT level's description
        if ui._itemPurchased and ui._itemHoverSource == 'shop' then
          -- Determine if this specific offer slot is already purchased
          local isPurchasedSlot = false
          local hoverIdx = ui._itemHoverSlotIdx
          if hoverIdx and ui._itemShopPurchased and ui._itemShopPurchased[hoverIdx] then
            isPurchasedSlot = true
          end

          -- Check if this item is in the inventory
          local inInventory = false
          for _, item in ipairs(ui._itemPurchased) do
            if item.id == def.id then
              inInventory = true
              local currentLevel = item.level or 1
              local showLevel = currentLevel

              -- If not yet purchased in this shop cycle, the offer is for the NEXT level
              if not isPurchasedSlot then
                showLevel = showLevel + 1
              end

              -- Cap at max level
              local maxLv = def.maxLevel or 5
              if showLevel > maxLv then showLevel = maxLv end

              effect = lang.getItemEffect(def.id, showLevel,
                def.getEffectDescription and def:getEffectDescription(showLevel) or effect, _pecgl)
              break
            end
          end

          -- If NOT in inventory but IS purchased in this slot (first purchase just happened)
          if (not inInventory) and isPurchasedSlot then
            -- It should be Level 1
            effect = lang.getItemEffect(def.id, 1, def.getEffectDescription and def:getEffectDescription(1) or effect,
              _pecgl)
          end
        end

        local state = ui._itemShopTypeState or { key = nil, t0 = nil }
        local curKey = def and (def.key or name) or ''
        if state.key ~= curKey then
          state.key = curKey
          state.t0 = love.timer.getTime()
        end
        ui._itemShopTypeState = state
        local cps = (ui and ui.itemShop and ui.itemShop.typeCharsPerSec)
            or (ui and ui.coreMessage and ui.coreMessage.typeCharsPerSec) or 14
        local nowT = love.timer.getTime()
        local elapsed = math.max(0, nowT - (state.t0 or nowT))
        local maxChars = math.max(0, math.floor(elapsed * cps + 0.0001))
        local src = tostring(effect)
        local function utf8_take(s, n)
          local u8 = rawget(_G, 'utf8'); if not u8 then
            local ok, m = pcall(require, 'utf8'); if ok then u8 = m end
          end
          if not u8 or not u8.offset then return s:sub(1, n) end
          if n <= 0 then return '' end
          local last = u8.offset(s, n + 1)
          if last then return s:sub(1, last - 1) else return s end
        end
        local u8 = rawget(_G, 'utf8'); if not u8 then
          local ok, m = pcall(require, 'utf8'); if ok then u8 = m end
        end
        local function utf8_len(s) return (u8 and u8.len and u8.len(s)) or #s end
        local ex = slotX + math.floor((layout.effectOffsetX or (iw * scale + 8)) + 0.5)
        local ey = baseY + math.floor((layout.effectOffsetY or 18) + 0.5)
        local maxW = math.max(32, math.floor((layout.descMaxWidth or 120) + 0.5))
        local gap = (layout.descLineGapPx ~= nil) and layout.descLineGapPx or 2
        local escale = layout.effectScale or 1
        local prevFont2 = love.graphics.getFont()
        if layout.effectFont then love.graphics.setFont(layout.effectFont) end
        local font = love.graphics.getFont()
        -- Check if this is a stone item to skip effect text entirely
        local isStoneItem = def and def.id and type(def.id) == 'string' and def.id:sub(1, 6) == 'stone_'
        if isStoneItem then
          -- Stone items: show probability rows with typewriter effect (no effect text, no cooldown)
          local stoneKey = def.id:sub(7)
          local Stone = require('src.game.stone')
          local stoneDef = Stone.get(stoneKey)
          local probs = stoneDef and stoneDef.effect and stoneDef.effect.type == 'unit_spawn_probability' and
              stoneDef.effect.probabilities or nil
          if probs then
            local ug = (Constants and Constants.unitGrades) or {}
            local order = ug.order or { 'normal', 'advanced', 'rare', 'legendary', 'prism' }
            local labels = ug.labels or {}
            local gradeColors = ug.colors or {}
            local rowScale = escale
            local scaleUI = ui.scale or 1
            local probGap = (ui and ui.slotBookIcon and ui.slotBookIcon.tooltipRowGapPx)
                or math.floor(4 * scaleUI + 0.5)
            local labelGapPx = (ui and ui.slotBookIcon and ui.slotBookIcon.tooltipIconGapPx)
                or math.floor(12 * scaleUI + 0.5)
            -- Build probability row data
            local lockW = math.max(7, math.floor((font and font:getHeight() or 8) * rowScale * 0.80 + 0.5))
            local lockH = math.max(8, math.floor((font and font:getHeight() or 8) * rowScale * 0.90 + 0.5))
            local maxLabelW = 0
            local probRows = {}
            for _, k in ipairs(order) do
              local p = tonumber(probs[k]) or 0
              local locked = p <= 0
              local pct = string.format('%.1f%%', p * 100)
              if p * 100 == math.floor(p * 100) then pct = string.format('%d%%', p * 100) end
              local label = lang.getGradeLabel(k, labels[k] or lang.getGradeLabel(k, k, 'en') or k,
                _G.currentGameLang or 'ko')
              local lw = math.floor(font:getWidth(label) * rowScale + 0.5)
              if lw > maxLabelW then maxLabelW = lw end
              probRows[#probRows + 1] = { key = k, label = label, pct = pct, locked = locked }
            end
            -- Typewriter: use maxChars to progressively reveal rows character by character
            local textH = font:getHeight()
            local function drawProbabilityLockIcon(x, y)
              local w, h = lockW, lockH
              local bodyW = math.max(5, math.floor(w * 0.86 + 0.5))
              local bodyH = math.max(4, math.floor(h * 0.52 + 0.5))
              local bodyX = math.floor(x + (w - bodyW) * 0.5 + 0.5)
              local bodyY = math.floor(y + h - bodyH + 0.5)
              local shackleW = math.max(4, bodyW - 2)
              local shackleH = math.max(3, math.floor(h * 0.45 + 0.5))
              local shackleX = math.floor(x + (w - shackleW) * 0.5 + 0.5)
              local shackleY = math.floor(y + 1 + 0.5)
              love.graphics.setColor(0.48, 0.48, 0.48, 1)
              love.graphics.rectangle('line', shackleX, shackleY, shackleW, shackleH, 2, 2)
              love.graphics.rectangle('fill', bodyX, bodyY, bodyW, bodyH)
              love.graphics.setColor(0.28, 0.28, 0.28, 1)
              love.graphics.rectangle('fill', bodyX + math.floor(bodyW * 0.5), bodyY + 2, 1, math.max(1, bodyH - 3))
            end
            local probY = ey
            local charsLeft = maxChars
            for _, row in ipairs(probRows) do
              if charsLeft <= 0 then break end
              local labelLen = utf8_len(row.label)
              local pctLen = utf8_len(row.pct)
              -- Draw label (partially if needed)
              local showLabelChars = math.min(charsLeft, labelLen)
              local visLabel = utf8_take(row.label, showLabelChars)
              -- Grade color
              local c = gradeColors[row.key] or { 1, 1, 1, 1 }
              if row.key == 'prism' then
                local t = love.timer.getTime() or 0
                local phase = (t * 0.5) % 1.0
                local twoPi = 2 * math.pi
                local pr = 0.7 + 0.3 * math.cos(twoPi * (phase + 0.00))
                local pg = 0.7 + 0.3 * math.cos(twoPi * (phase + 0.33))
                local pb = 0.7 + 0.3 * math.cos(twoPi * (phase + 0.66))
                love.graphics.setColor(pr, pg, pb, 1)
              else
                love.graphics.setColor(c[1] or 1, c[2] or 1, c[3] or 1, 1)
              end
              love.graphics.print(visLabel, ex, probY, 0, rowScale, rowScale)
              charsLeft = charsLeft - labelLen
              -- Draw pct (after space between label and value)
              if charsLeft > 0 then
                charsLeft = charsLeft - 1 -- space
                if charsLeft > 0 then
                  if row.locked then
                    drawProbabilityLockIcon(ex + maxLabelW + labelGapPx,
                      probY + math.floor((textH * rowScale - lockH) * 0.5 + 0.5))
                  else
                    local showPctChars = math.min(charsLeft, pctLen)
                    local visPct = utf8_take(row.pct, showPctChars)
                    love.graphics.setColor(0.6, 1.0, 0.6, 1)
                    love.graphics.print(visPct, ex + maxLabelW + labelGapPx, probY, 0, rowScale, rowScale)
                  end
                  charsLeft = charsLeft - pctLen
                end
              end
              -- Consume newline between rows
              if charsLeft > 0 then charsLeft = charsLeft - 1 end
              probY = probY + math.floor(textH * rowScale + probGap + 0.5)
            end
          end
        else
          -- Non-stone: render effect text with typewriter + cooldown
          do
            local function wrapLine(text)
              return __slotWrapRichTextWithStatIcons(text, maxW, { font = font, scale = escale, assets = assets })
            end
            local fullLines = wrapLine(src)
            local bodyColor = layout.effectColor or { 0.82, 0.84, 0.86, 1.0 }
            local infoCfg = (ui and ui.infoOverlay and ui.infoOverlay.text) or {}
            local numberColor = (infoCfg.numberColor or { 1.0, 0.839, 0.353, 1 })
            love.graphics.setColor(unpack(bodyColor))
            local cy = ey
            local function drawRichLine(text, x, y)
              __slotDrawRichTextWithStatIcons(text, x, y, {
                font = font,
                scale = escale,
                bodyColor = bodyColor,
                numberColor = numberColor,
                assets = assets,
              })
            end
            -- Render lines progressively
            local currentChars = maxChars
            for _, ln in ipairs(fullLines) do
              if currentChars <= 0 then break end
              local len = utf8_len(ln)
              local vis = ln
              if currentChars < len then
                vis = utf8_take(ln, currentChars)
                drawRichLine(vis, ex, cy)
                currentChars = 0
              else
                drawRichLine(vis, ex, cy)
                currentChars = currentChars - len - 1
              end
              cy = cy + math.floor((font:getHeight() * escale) + gap + 0.5)
            end
            state.cdT0 = nil
          end
        end -- else (not stone)
        if layout.effectFont and prevFont2 then love.graphics.setFont(prevFont2) end
      end
      love.graphics.setColor(1, 1, 1, 1)
    else
      -- Reset typewriter when leaving shop mode or no item hover
      if ui then
        ui._itemShopTypeState = nil; ui._itemShopCDState = nil
      end
    end
  end

  -- Hit-test item shop slots (sell + reroll). Returns a table:
  -- { kind='sell', index=i } or { kind='reroll', index=i } or nil
  -- Includes hover lift so visual position matches clickable area.
  function M.hitTestItemShopSlots(ui, assets, vx, vy)
    if not (ui and ui._shopMode and assets and assets.ui and assets.ui.itemSlot) then return nil end
    if ui and ui.pauseOverlayState and (ui.pauseOverlayState.settingsMode or ui.pauseOverlayState.active) then return nil end
    local cfg = ui.itemShop and ui.itemShop.slots or {}
    local img = assets.ui.itemSlot
    local iw, ih = img:getWidth(), img:getHeight()
    local scale = cfg.scale or 1
    local baseX = math.floor((cfg.baseX or 40) + 0.5)
    local baseY = math.floor((cfg.baseY or 170) + 0.5)
    local spacing = math.floor((cfg.spacingPx or 15) + 0.5)
    local deleteGap = math.floor((cfg.deleteGapPx or 30) + 0.5)
    local rerollGap = math.floor((cfg.rerollGapPx or 40) + 0.5)
    local countSell = math.max(1, math.floor(cfg.countSell or 3))
    local countDelete = math.max(0, math.floor(cfg.countDelete or 1))
    local countReroll = math.max(0, math.floor(cfg.countReroll or 1))
    local hcfg = (cfg and cfg.hover) or { liftPx = 4 }
    local x = baseX
    local mx = math.floor(vx + 0.5)
    local my = math.floor(vy + 0.5)
    -- Sell slots
    for i = 1, countSell do
      -- Use rarity-specific slot size if available (same as draw)
      local useImg = img
      do
        local offers = ui._itemOffers
        local def = offers and offers[i]
        if def and def.rarity then
          local r = def.rarity
          if r == 'U' and assets.ui.itemSlotUncommon then
            useImg = assets.ui.itemSlotUncommon
          elseif r == 'R' and assets.ui.itemSlotRare then
            useImg = assets.ui.itemSlotRare
          elseif r == 'L' and assets.ui.itemSlotLegend then
            useImg = assets.ui.itemSlotLegend
          end
        end
      end
      local st = ui._itemShopHover and ui._itemShopHover.sell and ui._itemShopHover.sell[i]
      local u = (st and st.u) or 0
      local drawY = baseY - math.floor((hcfg.liftPx or 0) * u + 0.5)
      local bw = math.floor((useImg:getWidth() or iw) * scale + 0.5)
      local bh = math.floor((useImg:getHeight() or ih) * scale + 0.5)
      if mx >= x and mx < x + bw and my >= drawY and my < drawY + bh then
        if ui._deleteMode then return nil end
        return { kind = 'sell', index = i }
      end
      x = x + math.floor(iw * scale + spacing + 0.5)
    end
    -- Delete slot(s)
    x = x + deleteGap - spacing
    for i = 1, countDelete do
      local st = ui._itemShopHover and ui._itemShopHover.delete and ui._itemShopHover.delete[i]
      local u = (st and st.u) or 0
      local drawY = baseY - math.floor((hcfg.liftPx or 0) * u + 0.5)
      local bw = math.floor(iw * scale + 0.5)
      local bh = math.floor(ih * scale + 0.5)
      if mx >= x and mx < x + bw and my >= drawY and my < drawY + bh then
        return { kind = 'delete', index = i }
      end
      x = x + math.floor(iw * scale + spacing + 0.5)
    end
    -- Reroll slot(s)
    x = x + rerollGap - spacing
    for i = 1, countReroll do
      local st = ui._itemShopHover and ui._itemShopHover.reroll and ui._itemShopHover.reroll[i]
      local u = (st and st.u) or 0
      local drawY = baseY - math.floor((hcfg.liftPx or 0) * u + 0.5)
      local bw = math.floor(iw * scale + 0.5)
      local bh = math.floor(ih * scale + 0.5)
      if mx >= x and mx < x + bw and my >= drawY and my < drawY + bh then
        if ui._deleteMode then return nil end
        return { kind = 'reroll', index = i }
      end
      x = x + math.floor(iw * scale + spacing + 0.5)
    end
    return nil
  end

  -- Draw hovered unit's skill text on the board using class-selection strings
  local function drawInfoBoardText()
    -- Do not draw info-board text while the core message overlay is visible
    -- if coreMsgVisible then return end
    if not (ui and ui.tooltip and ui.tooltip.candidate) then return end
    -- Only show in non-battle mode, not during class selection, and for roster rank>=3
    local bf = battlefield
    if not (bf and bf.mode ~= 'battle' and (not bf.classSelect)) then return end
    local cand = ui.tooltip.candidate
    if cand.kind ~= 'roster' or (not cand.ref) then return end
    local ru = cand.ref
    local r = (ru.rank or ru.star or 1)
    -- For tier 1-2, we don't draw skill text on the board; keep text only for tier>=3
    if r < 3 then return end
    -- Resolve skillName/skillDesc from Promotion options (exact strings from class cards)
    local opts = Promotion.getPromotionOptions(ru) or {}
    local targetKey = ru.subclassKey or ru.subclass or nil
    local targetName = ru.subclassName or nil
    local skillName, skillDesc
    local currentLang = _G.currentGameLang or 'ko'
    do
      local primary = ru.primarySkillDef or (ru.skillDefs and ru.skillDefs[1])
      if primary and primary.name and (primary.description or primary.desc) then
        skillName = lang.getSkillName(primary.id, primary.name, currentLang)
        skillDesc = lang.getSkillDesc(primary.id, primary.description or primary.desc, currentLang)
      end
    end
    if not (skillName and skillDesc and skillName ~= '' and skillDesc ~= '') then
      for _, o in ipairs(opts) do
        local oid = o.id
        local oname = o.name
        local oasset = o.asset or o.id
        if (targetKey and (oid == targetKey or oasset == targetKey))
            or (targetName and (oname == targetName or oid == targetName)) then
          if currentLang == 'en' then
            local skillKey = o.skillId or o.skillKey or oid
            skillName = lang.getSkillName(skillKey, o.skillName, currentLang)
            skillDesc = lang.getSkillDesc(skillKey, o.skillDesc, currentLang)
          else
            skillName = o.skillName
            skillDesc = o.skillDesc
          end
          break
        end
      end
    end
    -- If subclass not matched, do not draw text (no skill chosen yet)
    if not (skillName and skillDesc) then return end

    -- Text layout from config
    -- Recompute overlay vertical offset 'oy' locally for text placement
    local oy = 0
    if ui and ui.infoOverlayState and ui.infoOverlayState.y then
      oy = math.floor((ui.infoOverlayState.y or 0) + 0.5)
    end
    local cfg = (ui.infoOverlay and ui.infoOverlay.text) or {}
    local xoff = math.floor(((cfg.xOffsetPx or 0)) + 0.5)
    local baseX = math.floor(((cfg.x or (ui.virtual.W * 0.28)) + xoff))
    local baseY = math.floor(cfg.y or (ui.virtual.H * 0.22)) + oy
    local maxW = math.floor(cfg.w or (ui.virtual.W * 0.54))
    -- Description-specific layout
    local descOffsetX = math.floor(((cfg.descOffsetX or 0)) + 0.5)
    local descWrapW = math.max(1, math.floor(((cfg.descWrapWidthPx or maxW)) + 0.5))
    local titleScale = (cfg.titleScale ~= nil) and cfg.titleScale or 1
    local bodyScale = (cfg.bodyScale ~= nil) and cfg.bodyScale or 1
    local lineGapPx = (cfg.lineGapPx ~= nil) and cfg.lineGapPx or 2
    local lineMul = (cfg.lineSpacingMul ~= nil) and cfg.lineSpacingMul or 1.45
    local titleColor = (cfg.titleColor or { 1, 1, 1, 1 })
    local bodyColor = (cfg.bodyColor or { 1, 1, 1, 1 })
    local titleOffsetY = cfg.titleOffsetY or 0
    local descOffsetY = cfg.descOffsetY or 6

    -- Helper: simple word-wrap respecting font scale; fallback to naive if utf8 not available
    local function wrapText(font, text, width, scale)
      scale = scale or 1
      local function visualWidth(s)
        s = tostring(s or '')
        local mixedMeasure = rawget(_G, 'measureChineseMixedTextWidth')
        if type(mixedMeasure) == 'function' then
          local okMixed, mixedW = pcall(mixedMeasure, s, font)
          if okMixed and type(mixedW) == 'number' then return mixedW * scale end
        end
        return font:getWidth(s) * scale
      end
      if visualWidth(text) <= width then return { text } end
      local lines = {}
      local current = ''
      for word in tostring(text):gmatch('%S+') do
        local test = (current == '' and word) or (current .. ' ' .. word)
        if visualWidth(test) <= width then
          current = test
        else
          if current ~= '' then table.insert(lines, current) end
          -- If single word longer than width, hard-break by characters
          if visualWidth(word) > width then
            local u8 = rawget(_G, 'utf8')
            if not u8 then
              local ok, mod = pcall(require, 'utf8')
              if ok then u8 = mod end
            end
            if u8 and u8.offset then
              local idx = 1
              local len = u8.len(word) or #word
              local function u8sub(s, n)
                local b = u8.offset(s, n + 1)
                if b then return s:sub(1, b - 1) else return s end
              end
              while idx <= len do
                local lo, hi = idx, len
                local best = nil
                while lo <= hi do
                  local mid = math.floor((lo + hi) / 2)
                  local sub = u8sub(word, mid)
                  if visualWidth(sub) <= width then
                    best = mid; lo = mid + 1
                  else
                    hi = mid - 1
                  end
                end
                if not best or best <= 0 then break end
                local part = u8sub(word, best)
                table.insert(lines, part)
                word = word:sub(#part + 1)
                len = (u8.len(word) or #word)
                idx = 1
              end
              current = word
            else
              -- byte-wise fallback
              local tmp = ''
              for i = 1, #word do
                local ch = word:sub(i, i)
                if visualWidth(tmp .. ch) <= width then
                  tmp = tmp .. ch
                else
                  table.insert(lines, tmp)
                  tmp = ch
                end
              end
              current = tmp
            end
          else
            current = word
          end
        end
      end
      if current ~= '' then table.insert(lines, current) end
      return lines
    end

    -- Draw title (skill name)
    local titleFont = (cfg.titleFont or cfg.font or ui.fontTitle or ui.font)
    love.graphics.setFont(titleFont)
    love.graphics.setColor(titleColor)
    love.graphics.print(tostring(skillName), baseX, baseY + titleOffsetY, 0, titleScale, titleScale)

    -- Draw description with wrapping (paragraph-aware, class-card-like spacing)
    local bodyFont = (cfg.bodyFont or cfg.font or ui.font)
    love.graphics.setFont(bodyFont)
    -- Preserve manual line breaks by splitting into paragraphs first
    local paragraphs = {}
    do
      local raw = tostring(skillDesc)
      local idx = 1
      for para in raw:gmatch("([^\n]*)\n?") do
        if para == '' and idx > #raw then break end
        table.insert(paragraphs, para)
        idx = idx + #para + 1
      end
      if #paragraphs == 0 then table.insert(paragraphs, raw) end
    end
    local lines = {}
    for i = 1, #paragraphs do
      local plines = wrapText(bodyFont, paragraphs[i], descWrapW, bodyScale)
      for _, ln in ipairs(plines) do table.insert(lines, ln) end
      if i < #paragraphs then table.insert(lines, '') end -- blank line between paragraphs
    end
    love.graphics.setColor(bodyColor)
    local y = baseY + titleOffsetY + math.floor((titleFont:getHeight() * titleScale) + descOffsetY)
    local baseLineH = bodyFont:getHeight() * bodyScale
    local extraGap = math.max(0, math.floor(baseLineH * (lineMul - 1) + 0.5) + lineGapPx)
    local numberColor = (cfg.numberColor or { 1.0, 0.839, 0.353, 1 })
    -- Helper: draw a line with numeric segments colored differently
    local function drawRichLine(text, x, y)
      if text == '' then return end
      local i = 1
      local n = #text
      while i <= n do
        local s, e = string.find(text, "[%+%-]?%d[%d,%.]*", i)
        if not s then
          local seg = text:sub(i)
          love.graphics.setColor(bodyColor)
          love.graphics.print(seg, x, y, 0, bodyScale, bodyScale)
          x = x + math.floor(bodyFont:getWidth(seg) * bodyScale + 0.5)
          break
        end
        if s > i then
          local pre = text:sub(i, s - 1)
          love.graphics.setColor(bodyColor)
          love.graphics.print(pre, x, y, 0, bodyScale, bodyScale)
          x = x + math.floor(bodyFont:getWidth(pre) * bodyScale + 0.5)
        end
        -- Extend numeric match to include a trailing % or x/X if present
        local ext = e
        local nxt = text:sub(ext + 1, ext + 1)
        if nxt == '%' or nxt == 'x' or nxt == 'X' then
          ext = ext + 1
        end
        local num = text:sub(s, ext)
        love.graphics.setColor(numberColor)
        love.graphics.print(num, x, y, 0, bodyScale, bodyScale)
        x = x + math.floor(bodyFont:getWidth(num) * bodyScale + 0.5)
        i = ext + 1
      end
    end
    for i = 1, #lines do
      local ln = lines[i]
      if ln == '' then
        -- paragraph break
      else
        drawRichLine(ln, baseX + descOffsetX, y)
      end
      y = y + math.floor(baseLineH + extraGap)
    end
    love.graphics.setColor(1, 1, 1, 1)
  end
  -- Suppress the right-side board skill text; skill details are shown only via tooltip.

  -- Removed on-screen "전장" label per request

  -- Title and base info drawn after background so they remain visible
  -- Removed top-left "battlefield" text per request
  love.graphics.setColor(ui.colors.text)
  love.graphics.setFont(ui.fontTitle)
  -- Define title metrics for elements that use them (we no longer draw the literal label)
  local titleScale = ui.fontTitleScale or 1
  local titleY = math.floor(area.y + 8 + 0.5)

  -- Content rect (leave minimal space for title) for units/UI
  local pad = math.floor(10 * ui.scale)
  local gx = area.x + pad
  local gy = area.y + pad + math.floor(22 * ui.scale)
  local gw = area.w - pad * 2
  local gh = area.h - pad * 2 - math.floor(22 * ui.scale)

  -- Ground band guides for unit placement logic
  local groundTopY = gy + math.floor(gh * 0.60)
  local groundBotY = gy + math.floor(gh * 0.92)

  local shadowCfg = (ui.battle and ui.battle.shadow) or {}

  -- Use extracted helper functions (defined above drawBattlefield) to reduce function size
  local function getShadowSize(unit) return _getShadowSize(unit, shadowCfg) end
  local function drawUnitShadow(unit, spriteScale, bottomX, bottomY, isDying, alphaMul)
    return _drawUnitShadow(unit, spriteScale, bottomX, bottomY, isDying, alphaMul, shadowCfg)
  end
  local function getHpBarHeadOffsetScaled(ent, unit, drawSize) return _getHpBarHeadOffsetScaled(ent, unit, drawSize) end
  local function drawBar(x, y, frac) return _drawBar(x, y, frac) end
  local function drawTinyPlus(cx, cy, pixelSize, color, alpha) return _drawTinyPlus(cx, cy, pixelSize, color, alpha) end
  local function drawSkillBar(x, y, frac, opts) return _drawSkillBar(x, y, frac, opts) end

  -- HP bar constants (aliased for compatibility)
  local BAR_H = _BAR_H
  local BAR_W = _BAR_W
  local FILL_INSET = _FILL_INSET
  local GAP_Y = (ui.battle and ui.battle.hpbarGap) or 5

  -- Draw different content based on mode
  local mode = battlefield.mode or 'spin'
  -- Removed old text-based base HP label from title area; now shown as digits next to heart icon

  -- Game Over screen moved to end of function to ensure it draws on top

  -- "심판/보스 까지 N 남음" — draw before sandbox controls so sandbox buttons stay on top (z-order).
  do
    local showJ = showJudgementHud
    if showJ == nil and battlefield then
      showJ = (battlefield.mode == 'spin' or battlefield.mode == 'prep' or battlefield.mode == 'battle')
    end
    M.drawJudgementWavesLeftHud(ui, battlefield, assets, showJ)
  end

  -- Sandbox control buttons (extracted to helper function)
  drawSandboxControls(ui, area, battlefield)

  -- Now clip dynamic battlefield content (units/projectiles/etc.) to the battlefield area
  do
    local scx = math.floor(area.x + 0.5)
    local scy = math.floor(area.y + 0.5)
    local scw = math.floor(area.w + 0.5)
    local sch = math.floor(area.h + 0.5)
    love.graphics.setScissor(scx, scy, scw, sch)
  end

  -- Bottom-right enemy spawn selector (visible in sandbox mode even during battle)
  do
    if battlefield and battlefield.sandboxMode == true then
      local btnW = math.floor(70 * ui.scale)
      local btnH = math.floor(22 * ui.scale)
      local btnGap = math.floor(6 * ui.scale)
      local padX = math.floor(10 * ui.scale)
      local padY = math.floor(6 * ui.scale)
      -- Align vertically with wave controls row; add tiny extra downward shift to avoid overlap
      local bottomY = area.y + area.h - btnH - padY + math.floor(2 * ui.scale)
      -- Compute wave controls X positions (must match battlefield click logic)
      local rightX = area.x + area.w - padX
      local wst = rightX - btnW         -- Start
      local wxp = wst - (btnW + btnGap) -- WV +
      local wxl = wxp - (btnW + btnGap) -- WV label
      local wxm = wxl - (btnW + btnGap) -- WV -
      -- Enemy selector sits to the left of WV- with a gap
      local totalW = btnW * 3 + btnGap * 2
      local leftX = wxm - btnGap - totalW
      local function drawAt(x, label, color)
        love.graphics.setColor(color[1], color[2], color[3], 0.90)
        love.graphics.rectangle('fill', x, bottomY, btnW, btnH, 4, 4)
        love.graphics.setColor(1, 1, 1, 0.90)
        love.graphics.setLineWidth(1)
        love.graphics.rectangle('line', x, bottomY, btnW, btnH, 4, 4)
        love.graphics.setColor(1, 1, 1, 1)
        local ltw = ui.font:getWidth(label)
        local lx = math.floor(x + (btnW - ltw) / 2 + 0.5)
        local ly = math.floor(bottomY + (btnH - ui.font:getHeight()) / 2 + 0.5)
        love.graphics.print(label, lx, ly)
      end
      local prevX = leftX
      local spawnX = leftX + btnW + btnGap
      local nextX = spawnX + btnW + btnGap
      -- Enemy name label above Spawn button (slightly above to avoid other buttons)
      local kinds = (battlefield.sandboxEnemyKinds or { 'Goblin' })
      local idx = battlefield.sandboxEnemyIndex or 1
      local cur = kinds[(idx - 1) % #kinds + 1]
      local name = lang.getEnemyName(cur, nil, _G.currentGameLang or 'ko')
      local label = string.format('Spawn: %s', name)
      do
        local font = ui.font
        love.graphics.setColor(1, 1, 1, 0.95)
        local tw = font:getWidth(label)
        local tx = math.floor(spawnX + (btnW - tw) / 2 + 0.5)
        local ty = math.floor(bottomY - font:getHeight() - math.floor(6 * ui.scale) + 0.5)
        love.graphics.print(label, tx, ty)
        love.graphics.setColor(1, 1, 1, 1)
      end
      drawAt(prevX, '◀', { 0.35, 0.35, 0.40 })
      drawAt(spawnX, 'Spawn', { 0.30, 0.55, 0.30 })
      drawAt(nextX, '▶', { 0.35, 0.35, 0.40 })
    end
  end

  -- Wave 시작시에만 잠깐 표시되는 "웨이브 N" 라벨.
  -- 요구사항: 웨이브 카운터(숫자/아이콘 줄)는 항상 보이고, 이 라벨만 웨이브 시작 후 N초(hideAfterSec) 뒤에 사라진다.
  do
    local bf = battlefield
    if bf and bf.mode == 'battle' and bf.wave and bf.wave.active == true then
      local waveId = tonumber(bf.wave.id or 0) or 0
      if waveId > 0 then
        -- 상태 초기화: 새 웨이브에 진입한 순간( waveId 변경 )에 시작 시간 기록
        local st = ui._waveStartLabel or {}
        if (st.waveId ~= waveId) then
          st.waveId = waveId
          st.startT = love.timer.getTime()
        end
        ui._waveStartLabel = st
        -- 우선순위: ui.waveLabel.hideAfterSec > ui.waveCounter.hideAfterSec(구버전 호환) > 기본값
        local hideAfter = (ui and ui.waveLabel and ui.waveLabel.hideAfterSec)
            or (ui and ui.waveCounter and ui.waveCounter.hideAfterSec)
            or 5.0
        local now = love.timer.getTime()
        local visible = (st.startT ~= nil) and ((now - st.startT) < hideAfter)
        if visible then
          local _cgl = _G.currentGameLang or 'ko'
          local label = string.format(lang.getText('wave_label_fmt', _cgl), waveId)
          -- 전용 웨이브 라벨 폰트 (WS 폰트)와 정수 배율 적용
          local wcfg = ui.waveLabel or {}
          local font = (wcfg.font) or (ui.fontTitle) or (ui.font) or love.graphics.getFont()
          if font then love.graphics.setFont(font) end
          local scale       = (wcfg.integerScale == false) and (wcfg.scale or 1) or math.floor((wcfg.scale or 1) + 0.5)
          -- Content rect reference (matches unit layout area)
          local pad         = math.floor(10 * ui.scale)
          local gx          = area.x + pad
          local gy          = area.y + pad + math.floor(22 * ui.scale)
          local gw          = area.w - pad * 2
          local gh          = area.h - pad * 2 - math.floor(22 * ui.scale)
          -- Position roughly in the upper-middle of the content area
          local labelW      = font and font:getWidth(label) or 0
          local measureMixed = rawget(_G, 'measureChineseMixedTextWidth')
          if type(measureMixed) == 'function' then
            local ok, mixedW = pcall(measureMixed, label, font)
            if ok and type(mixedW) == 'number' then
              labelW = mixedW
            end
          end
          local tw          = labelW * scale
          local th          = (font and font:getHeight() or 0) * scale
          local cx          = math.floor(gx + gw / 2 + 0.5)
          local cy          = math.floor(gy + gh * 0.18 + 0.5)
          local x           = math.floor(cx - tw / 2 + 0.5)
          local y           = math.floor(cy - th / 2 + 0.5)
          -- Configurable fine offsets
          -- Base offset for both text and background
          local baseOffsetX = math.floor((wcfg.offsetX or 0) + 0.5)
          local baseOffsetY = math.floor((wcfg.offsetY or 0) + 0.5)
          -- Independent offsets
          local textOffsetX = math.floor((wcfg.textOffsetX or 0) + 0.5)
          local textOffsetY = math.floor((wcfg.textOffsetY or 0) + 0.5)
          local bgOffsetX   = math.floor((wcfg.bgOffsetX or 0) + 0.5)
          local bgOffsetY   = math.floor((wcfg.bgOffsetY or 0) + 0.5)
          -- Apply to text
          local tx          = x + baseOffsetX + textOffsetX
          local ty          = y + baseOffsetY + textOffsetY
          -- Backing pill for readability (configurable padding & corner radius)
          local padX        = (wcfg.padX ~= nil) and wcfg.padX or math.floor(8 * ui.scale)
          local padY        = (wcfg.padY ~= nil) and wcfg.padY or math.floor(4 * ui.scale)
          local radius      = (wcfg.cornerRadiusPx) or (ui.tooltip and ui.tooltip.cornerRadiusPx) or 6
          love.graphics.setColor(0, 0, 0, 0.55)
          -- Apply to background separately
          local bx = x + baseOffsetX + bgOffsetX
          local by = y + baseOffsetY + bgOffsetY
          love.graphics.rectangle('fill', bx - padX, by - padY, tw + padX * 2, th + padY * 2, radius, radius)
          love.graphics.setColor(1, 1, 1, 0.95)
          love.graphics.print(label, tx, ty, 0, scale, scale)
          love.graphics.setColor(1, 1, 1, 1)
        end
      end
    end
  end

  if mode == 'spin' then
    -- Show roster units near the ground band with animated idle, depth-sorted by y
    local basePx = 32
    local pSize
    if ui.battle and ui.battle.allySize32 and ui.battle.allySize32 > 0 then
      pSize = math.max(basePx, math.floor(ui.battle.allySize32 / basePx) * basePx)
    else
      local targetP = math.floor(math.min(gw, gh) * 0.12 * (ui.battle and ui.battle.rosterScale or 1))
      local pMul = math.max(1, math.ceil(targetP / basePx))
      pSize = basePx * pMul
    end
    local drawList = {}
    -- Helpers for absorb candidate detection using tight frame bounds (not full 32x32)
    local function rectOverlap(ax, ay, aw, ah, bx, by, bw, bh)
      return not (ax + aw <= bx or bx + bw <= ax or ay + ah <= by or by + bh <= ay)
    end
    local function getUnitBySym(sym)
      if sym == 'W' then
        return assets and assets.units and assets.units.MiniSwordMan
      elseif sym == 'A' then
        return assets and assets.units and assets.units.MiniArcherMan
      elseif sym == 'S' then
        return assets and assets.units and assets.units.MiniSpearMan
      elseif sym == 'H' then
        return assets and assets.units and assets.units['기병']
      elseif type(sym) == 'string' and sym:find('ENEMY_') then
        return getUnitForSymbol(assets, sym)
      end
      return nil
    end
    local function getFrameRectPx(unit, animName, frame, sx, sy, scale, lift)
      if not unit or not unit.bounds then
        return sx, sy - (lift or 0), (unit and unit.frameW or pSize) * scale,
            (unit and unit.frameH or pSize) * scale
      end
      local b = unit.bounds[animName] and unit.bounds[animName][frame]
      if not b then return sx, sy - (lift or 0), unit.frameW * scale, unit.frameH * scale end
      local rx = sx + math.floor(b.x * scale + 0.5)
      local ry = (sy - (lift or 0)) + math.floor(b.y * scale + 0.5)
      local rw = math.max(1, math.floor(b.w * scale + 0.5))
      local rh = math.max(1, math.floor(b.h * scale + 0.5))
      return rx, ry, rw, rh
    end
    local function isOverAbsorbCandidate(ru, sym, sx, sy, scale, lift)
      -- Disable absorb hover logic when class selection modal is open, game over, or imprint selection modal is active
      if battlefield and battlefield.classSelect then return false end
      if battlefield and battlefield.gameOver then return false end
      if ui and ui._coreSelect and ui._coreSelect.active then return false end
      if battlefield and battlefield.imprintModal and battlefield.imprintModal.active then return false end
      if not (battlefield and battlefield.absorbMode) then return false end
      if not (ru and ru._held) then return false end
      if not (battlefield and battlefield.rosterUnits and battlefield.rosterSymbols) then return false end
      if ru and ru.isShadowMinion then return false end -- Shadow minion cannot be victim
      local unitA = getUnitBySym(sym)
      local animA = (ru.anim and ru.anim.name) or 'idle'
      local frameA = (ru.anim and ru.anim.frame) or 1
      -- Clamp frame to available frames if necessary
      if unitA and unitA.animations and unitA.animations[animA] then
        local maxF = unitA.animations[animA].frames or 1
        if frameA < 1 then frameA = 1 elseif frameA > maxF then frameA = maxF end
      end
      local ax, ay, aw, ah = getFrameRectPx(unitA, animA, frameA, sx, sy, scale, lift)
      for i, other in ipairs(battlefield.rosterUnits) do
        if other and other ~= ru and other.x and other.y and not other.isShadowMinion then
          local osym = battlefield.rosterSymbols[i]
          local unitB = getUnitBySym(osym)
          local oAnim = (other.anim and other.anim.name) or 'idle'
          local oFrame = (other.anim and other.anim.frame) or 1
          if unitB and unitB.animations and unitB.animations[oAnim] then
            local maxF = unitB.animations[oAnim].frames or 1
            if oFrame < 1 then oFrame = 1 elseif oFrame > maxF then oFrame = maxF end
          end
          local osx = math.floor(other.x - pSize / 2)
          local osy = math.floor(other.y - pSize / 2)
          local scaleb = pSize / (unitB and unitB.frameW or basePx)
          local bx, by, bw, bh = getFrameRectPx(unitB, oAnim, oFrame, osx, osy, scaleb, 0)
          if rectOverlap(ax, ay, aw, ah, bx, by, bw, bh) then
            -- Pixel-accurate confirm via battlefield helper
            if battlefield.areRosterSpritesTouching then
              if battlefield:areRosterSpritesTouching(ru, sym, other, osym) then return true end
            else
              return true
            end
          end
        end
      end
      return false
    end
    for i, sym in ipairs(battlefield.rosterSymbols or {}) do
      local ru = battlefield.rosterUnits and battlefield.rosterUnits[i]
      local cx, cy
      if ru then cx, cy = ru.x, ru.y end
      if not cx or not cy then
        local colX = gx + math.floor(gw * 0.12)
        local centerY = math.floor(groundTopY + (groundBotY - groundTopY) * 0.5)
        cx = colX; cy = centerY
      end
      table.insert(drawList, { y = cy or groundTopY, x = cx or gx, sym = sym, ru = ru, idx = i })
    end
    -- Sort so held (dragging) roster unit(s) always render last (on top), regardless of y
    table.sort(drawList, function(a, b)
      local ah = (a.ru and a.ru._held) and 1 or 0
      local bh = (b.ru and b.ru._held) and 1 or 0
      if ah ~= bh then return ah < bh end -- normal first, held last
      return (a.y or 0) < (b.y or 0)
    end)

    -- In shop mode or stone mode, hide all roster units (no shadows or sprites)
    if shopMode or stoneMode then
      drawList = {}
    end

    -- Roster shadow pre-pass: draw all roster unit shadows before any roster sprites
    local function drawRosterShadows()
      for _, it in ipairs(drawList) do
        local cx, cy, sym, ru = it.x, it.y, it.sym, it.ru
        -- Use stored prevX/prevY during promotion animation to prevent position shift
        if ru and ru.promoteVis and ru.promoteVis.prevX and ru.promoteVis.prevY then
          cx = ru.promoteVis.prevX
          cy = ru.promoteVis.prevY
        end
        local sx = math.floor(cx - pSize / 2)
        local sy = math.floor(cy - pSize / 2)
        -- Pulse scale (same as sprite pulse)
        local pulseMul = 1
        if ru and ru.absorbPulse then
          local u = clamp(math.max(0, math.min(1, (ru.absorbPulse.t or 0) / (ru.absorbPulse.dur or 0.5))), 0, 1)
          local amp = ru.absorbPulse.amp or 0.06
          local beats = ru.absorbPulse.beats or 1
          local wave = math.abs(math.sin(math.pi * beats * u))
          pulseMul = 1 + amp * wave
        end
        local liftShadowScaleMul = (ru and ru.lift and ru.lift.shadowScaleMul) or 1
        local liftShadowAlphaMul = (ru and ru.lift and ru.lift.shadowAlphaMul) or 1
        -- Resolve unit asset considering promotion preview/hold where applicable
        local unit
        if sym == 'W' then
          local holdOld = ru and ru.promoteVis and (ru.promoteVis.t or 0) < ((ru.promoteVis.hold or 0.45))
          if holdOld then
            if ru.promoteVis.prevSubclass and assets.units[ru.promoteVis.prevSubclass] then
              unit = assets.units[ru.promoteVis.prevSubclass]
            else
              unit = getUnitForSymbol(assets, sym, ru and (ru.promoteVis.prevRank or ru.rank))
            end
          else
            if ru and ru.subclass and assets.units[ru.subclass] then
              unit = assets.units[ru.subclass]
            else
              unit = getUnitForSymbol(assets, sym, ru and ru.rank)
            end
          end
        elseif sym == 'A' then
          local holdOld = ru and ru.promoteVis and (ru.promoteVis.t or 0) < ((ru.promoteVis.hold or 0.45))
          if holdOld then
            if ru.promoteVis.prevSubclassKey and assets.units[ru.promoteVis.prevSubclassKey] then
              unit = assets.units[ru.promoteVis.prevSubclassKey]
            elseif ru.promoteVis.prevSubclassName and assets.units[ru.promoteVis.prevSubclassName] then
              unit = assets.units[ru.promoteVis.prevSubclassName]
            elseif ru.promoteVis.prevSubclass and assets.units[ru.promoteVis.prevSubclass] then
              unit = assets.units[ru.promoteVis.prevSubclass]
            else
              unit = getUnitForSymbol(assets, 'A', ru and (ru.promoteVis.prevRank or ru.rank))
            end
          else
            if ru and ru.subclassKey and assets.units[ru.subclassKey] then
              unit = assets.units[ru.subclassKey]
            elseif ru and ru.subclassName and assets.units[ru.subclassName] then
              unit = assets.units[ru.subclassName]
            else
              unit = getUnitForSymbol(assets, 'A', ru and ru.rank)
            end
          end
        elseif sym == 'S' then
          local holdOld = ru and ru.promoteVis and (ru.promoteVis.t or 0) < ((ru.promoteVis.hold or 0.45))
          if holdOld then
            if ru.promoteVis.prevSubclassKey and assets.units[ru.promoteVis.prevSubclassKey] then
              unit = assets.units[ru.promoteVis.prevSubclassKey]
            elseif ru.promoteVis.prevSubclassName and assets.units[ru.promoteVis.prevSubclassName] then
              unit = assets.units[ru.promoteVis.prevSubclassName]
            elseif ru.promoteVis.prevSubclass and assets.units[ru.promoteVis.prevSubclass] then
              unit = assets.units[ru.promoteVis.prevSubclass]
            else
              unit = getUnitForSymbol(assets, 'S', ru and (ru.promoteVis.prevRank or ru.rank))
            end
          else
            if ru and ru.subclassKey and assets.units[ru.subclassKey] then
              unit = assets.units[ru.subclassKey]
            elseif ru and ru.subclassName and assets.units[ru.subclassName] then
              unit = assets.units[ru.subclassName]
            elseif ru and ru.subclass and assets.units[ru.subclass] then
              unit = assets.units[ru.subclass]
            else
              unit = getUnitForSymbol(assets, 'S', ru and ru.rank)
            end
          end
        elseif sym == 'M' then
          local holdOld = ru and ru.promoteVis and (ru.promoteVis.t or 0) < ((ru.promoteVis.hold or 0.45))
          if holdOld then
            -- Use previous subclass if existed during promotion hold
            if ru.promoteVis.prevSubclassKey and assets.units[ru.promoteVis.prevSubclassKey] then
              unit = assets.units[ru.promoteVis.prevSubclassKey]
            elseif ru.promoteVis.prevSubclassName and assets.units[ru.promoteVis.prevSubclassName] then
              unit = assets.units[ru.promoteVis.prevSubclassName]
            elseif ru.promoteVis.prevSubclass and assets.units[ru.promoteVis.prevSubclass] then
              unit = assets.units[ru.promoteVis.prevSubclass]
            else
              unit = getUnitForSymbol(assets, 'M', ru and (ru.promoteVis.prevRank or ru.rank))
            end
          else
            -- Prefer chosen subclass asset
            if ru and ru.subclassKey and assets.units[ru.subclassKey] then
              unit = assets.units[ru.subclassKey]
            elseif ru and ru.subclassName and assets.units[ru.subclassName] then
              unit = assets.units[ru.subclassName]
            elseif ru and ru.subclass and assets.units[ru.subclass] then
              unit = assets.units[ru.subclass]
            else
              unit = getUnitForSymbol(assets, 'M', ru and ru.rank)
            end
          end
        elseif sym == 'H' then
          if ru and ru.subclassKey and assets.units[ru.subclassKey] then
            unit = assets.units[ru.subclassKey]
          elseif ru and ru.subclassName and assets.units[ru.subclassName] then
            unit = assets.units[ru.subclassName]
          elseif ru and ru.subclass and assets.units[ru.subclass] then
            unit = assets.units[ru.subclass]
          else
            unit = getUnitForSymbol(assets, 'H', ru and ru.rank)
          end
        elseif sym == 'D' then
          local holdOld = ru and ru.promoteVis and (ru.promoteVis.t or 0) < ((ru.promoteVis.hold or 0.45))
          if holdOld then
            if ru.promoteVis.prevSubclass and assets.units[ru.promoteVis.prevSubclass] then
              unit = assets.units[ru.promoteVis.prevSubclass]
            else
              unit = getUnitForSymbol(assets, 'D', ru and (ru.promoteVis.prevRank or ru.rank), ru and ru.subclass,
                ru and ru.grade)
            end
          else
            if ru and ru.subclass and assets.units[ru.subclass] then
              unit = assets.units[ru.subclass]
            else
              unit = getUnitForSymbol(assets, 'D', ru and ru.rank, ru and ru.subclass, ru and ru.grade)
            end
          end
        else
          unit = getUnitForSymbol(assets, sym, ru and ru.rank, ru and ru.subclass, ru and ru.grade)
        end
        if unit and unit.frameW then
          local baseSx
          local drawX = sx
          if type(sym) == 'string' and sym:find('ENEMY_') then
            -- Use integer scale for crisp pixel art, ensuring non-standard sprites don't squash
            local ideal = pSize / (unit.frameW > 0 and unit.frameW or 32)
            local qScale = math.max(1, math.floor(ideal + 0.5))
            baseSx = qScale
            local drawW = unit.frameW * (baseSx * pulseMul)
            local slotW = unit.frameW * qScale
            local dxOff = -math.floor((drawW - slotW) / 2 + 0.5)
            local slotOffX = math.floor((pSize - slotW) / 2 + 0.5)
            drawX = sx + slotOffX + dxOff
          elseif (sym == 'D' or sym == 'M') and ((unit.frameW and unit.frameW >= 40) or (unit.frameH and unit.frameH >= 40)) then
            -- Duelist/Mage (roster): must match the *sprite* draw path for 40x40+ assets.
            -- Otherwise 40x40+ units can look squashed or shift between spin vs battle.
            local ideal = pSize / (unit.frameW > 0 and unit.frameW or 32)
            local qScale
            if (unit.frameW and unit.frameW >= 48) or (unit.frameH and unit.frameH >= 48) then
              qScale = math.max(1, math.ceil(ideal - 1e-6))
            else
              qScale = math.max(1, math.floor(ideal + 0.5))
            end
            baseSx = qScale
            local scalexTmp = (baseSx or 1) * pulseMul
            local drawW = unit.frameW * scalexTmp
            local slotW = unit.frameW * qScale
            local dOffX = -math.floor((drawW - slotW) / 2 + 0.5)
            local slotOffX = math.floor((pSize - slotW) / 2 + 0.5)
            drawX = sx + slotOffX + dOffX
          else
            baseSx = (getUniformUnitScale(pSize, unit))
            local dxOff = -math.floor((pSize * (pulseMul - 1)) / 2 + 0.5)
            local scalexTmp = (baseSx or 1) * pulseMul
            local drawW = unit.frameW * scalexTmp
            local widthOff = math.floor((pSize - drawW) / 2 + 0.5)
            drawX = sx + dxOff + widthOff
          end
          local scalex = (baseSx or 1) * pulseMul
          local centerX = drawX + (unit.frameW * scalex) * 0.5

          local yoff = (ui.battle and ui.battle.shadow and ui.battle.shadow.yOffsetPx) or 0
          local widthPx, heightPx = getShadowSize(unit)
          local alphaBase = (ui.battle and ui.battle.shadow and ui.battle.shadow.strength) or 0.9
          local alpha = clamp(alphaBase * liftShadowAlphaMul, 0, 1)
          local pixScale = math.abs(scalex) * liftShadowScaleMul
          local bottomY = (sy + pSize - 1) + 1 -- ally nudge +1
          local xoff = (sym == 'H' and ui.battle and ui.battle.shadow and ui.battle.shadow.cavalryOffsetXPx) or 0
          if ru and ru.facing == -1 then xoff = -xoff end
          if ru and (ru.subclass == '라이스' or ru.subclassName == '라이스' or ru.subclassKey == '라이스') then
            centerX = math.floor(sx + pSize * 0.5 + 0.5)
            local footOff = getStableBoundsFootOffsetY(unit, scalex)
            if footOff then
              bottomY = math.floor((sy + pSize) - footOff + 0.5) + ((unit.frameH or 32) * scalex)
            end
          end
          Shadow.draw(centerX + xoff, bottomY + yoff, widthPx, heightPx, pixScale, alpha, nil, unit.shadowPower)
        end
      end
    end

    drawRosterShadows()
    for _, it in ipairs(drawList) do
      local cx, cy, sym, ru = it.x, it.y, it.sym, it.ru
      -- Use stored prevX/prevY during promotion animation to prevent position shift
      if ru and ru.promoteVis and ru.promoteVis.prevX and ru.promoteVis.prevY then
        cx = ru.promoteVis.prevX
        cy = ru.promoteVis.prevY
      end
      local sx = math.floor(cx - pSize / 2)
      local sy = math.floor(cy - pSize / 2)
      local drawn = false
      local frame = 1
      local animName = 'idle'
      if ru and ru.anim then frame = ru.anim.frame or 1 end
      -- Heartbeat pulse scale (absorber only, double-beat)
      local pulseMul = 1
      if ru and ru.absorbPulse then
        local u = clamp(math.max(0, math.min(1, (ru.absorbPulse.t or 0) / (ru.absorbPulse.dur or 0.5))), 0, 1)
        local amp = ru.absorbPulse.amp or 0.06
        local beats = ru.absorbPulse.beats or 1
        -- Single subtle pulse: abs(sin(pi*beats*u)) gives one positive hump
        local wave = math.abs(math.sin(math.pi * beats * u))
        pulseMul = 1 + amp * wave
      end
      -- Compute micro-shake in-phase with absorb pulse (fallback to flash)
      -- Goal: pulse scale and vibration should hit together; keep shake tiny (configurable, default 1px on X only)
      local jx, jy = 0, 0
      do
        local didShake = false
        local cfgJ = (ui and ui.battle and ui.battle.absorbJitter) or {}
        local axis = cfgJ.axis or 'x'
        local ampPulse = math.max(0, math.floor((cfgJ.ampPx or 1) + 0.0))
        local peakTh = cfgJ.peakThreshold or 0.94
        -- Primary: drive shake off absorbPulse wave peak so timing matches the pulse
        if ru and ru.absorbPulse then
          local u = clamp(math.max(0, math.min(1, (ru.absorbPulse.t or 0) / (ru.absorbPulse.dur or 0.5))), 0, 1)
          local beats = ru.absorbPulse.beats or 1
          local wave = math.abs(math.sin(math.pi * beats * u)) -- same wave as pulseMul
          if wave > peakTh and ampPulse > 0 then
            -- Alternate sign at 60 Hz so it jitters 1-2 frames around the peak
            local toggle = (math.floor(((ru.absorbPulse.t or 0) * 60)) % 2)
            local sgn = (toggle == 0) and 1 or -1
            if axis == 'y' then
              jx, jy = 0, sgn * ampPulse
            elseif axis == 'xy' then
              -- keep very subtle on both axes
              jx, jy = sgn * ampPulse, 0
            else
              -- default X-only
              jx, jy = sgn * ampPulse, 0
            end
            didShake = true
          end
        end
        -- Fallback: item flash-based micro-shake (only if there is NO pulse at all)
        -- Tamed to the mid-phase only to avoid end-of-flash harshness
        if (not didShake) and ru and (not ru.absorbPulse) and ru.absorbFlash and (ru.absorbFlash.mode == 'promote') then
          local flashAmp = math.max(0, math.floor((cfgJ.flashAmpPx or 0) + 0.0))
          if flashAmp > 0 then
            local u = clamp((ru.absorbFlash.t or 0) / (ru.absorbFlash.dur or 0.5), 0, 1)
            local fw0, fw1 = 0.40, 0.60
            if cfgJ.flashWindow and cfgJ.flashWindow[1] and cfgJ.flashWindow[2] then
              fw0, fw1 = cfgJ.flashWindow[1], cfgJ.flashWindow[2]
            end
            -- Symmetric hump centered at 0.5 so jitter happens in the middle, not the end
            local tri = 1 - math.abs((u - 0.5) * 2)
            local triThr = cfgJ.flashTriThreshold or 0.90
            if u > fw0 and u < fw1 and tri > triThr then
              local toggle = (math.floor(((ru.absorbFlash.t or 0) * 60)) % 2)
              local sgn = (toggle == 0) and 1 or -1
              if axis == 'y' then
                jx, jy = 0, sgn * flashAmp
              elseif axis == 'xy' then
                jx, jy = sgn * flashAmp, 0
              else
                jx, jy = sgn * flashAmp, 0
              end
            end
          end
        end
      end
      -- Shadow: based on unit frame bounds for width; height is a small fraction
      local liftOff = (ru and ru.lift and ru.lift.offset) and math.floor(ru.lift.offset + 0.5) or 0
      local shadowScaleMul = (ru and ru.lift and ru.lift.shadowScaleMul) or 1
      local shadowAlphaMul = (ru and ru.lift and ru.lift.shadowAlphaMul) or 1
      if sym == 'W' and assets and assets.units and (assets.units.MiniSwordMan or assets.units.MiniSwordMan02 or assets.units.MiniSwordMan03) then
        local unit
        local holdOld = ru and ru.promoteVis and (ru.promoteVis.t or 0) < ((ru.promoteVis.hold or 0.45))
        if holdOld then
          if ru.promoteVis.prevSubclass and assets.units[ru.promoteVis.prevSubclass] then
            unit = assets.units[ru.promoteVis.prevSubclass]
          else
            unit = getUnitForSymbol(assets, sym, ru.promoteVis.prevRank or (ru and ru.rank))
          end
        else
          if ru and ru.subclass and assets.units[ru.subclass] then
            unit = assets.units[ru.subclass]
          else
            unit = getUnitForSymbol(assets, sym, ru and ru.rank)
          end
        end
        local animDef = unit.animations[animName] or unit.animations.idle
        frame = math.max(1, math.min(frame, animDef.frames))
        local quad = unit.quads[animName] and unit.quads[animName][frame]
        if quad then
          local baseSx, baseSy = getUniformUnitScale(pSize, unit)
          local scalex = baseSx * pulseMul
          local scaley = baseSy * pulseMul
          -- Keep center anchored while scaling
          local dxOff = -math.floor((pSize * (pulseMul - 1)) / 2 + 0.5)
          local dyOff = -math.floor((pSize * (pulseMul - 1)) / 2 + 0.5)
          -- PREVENT POSITION SHIFT: Force "not Magnus" visual logic during holdOld phase of promotion
          local isMagnusNow
          if holdOld then
            -- If holding old (pre-promo) unit, only consider it Magnus if the ASSET itself is Magnus
            isMagnusNow = (assets and assets.units and assets.units['마그누스'] and unit == assets.units['마그누스'])
          else
            isMagnusNow = isMagnusEntity(ru, unit, assets)
          end

          -- (shadow drawn in roster shadow pre-pass)
          -- Spawn VFX for roster units (under sprite)
          local drawW = unit.frameW * scalex
          local widthOff = math.floor((pSize - drawW) / 2 + 0.5)
          local isRiceNow = (not holdOld) and
              (ru and (ru.subclass == '라이스' or ru.subclassName == '라이스' or ru.subclassKey == '라이스'))
          local magnusOff = isMagnusNow and getStableBoundsCenterOffsetX(unit, scalex) or 0
          local drawX = sx + dxOff + jx + widthOff - magnusOff
          local drawY = sy + dyOff - liftOff + jy
          if isMagnusNow then
            local footY = sy + pSize
            local footOff = getStableBoundsFootOffsetY(unit, scaley)
            if footOff then
              drawY = math.floor(footY - footOff + 0.5) - liftOff + jy
            end
            local offX, offY = getMagnusSpriteOffset(ui, math.abs(scalex))
            drawX = drawX + offX
            drawY = drawY + offY
          elseif isRiceNow then
            local riceOff = getStableBoundsCenterOffsetX(unit, math.abs(scalex))
            drawX = sx + dxOff + jx + widthOff - riceOff
            local footY = sy + pSize
            local footOff = getStableBoundsFootOffsetY(unit, scaley)
            if footOff then
              drawY = math.floor(footY - footOff + 0.5) - liftOff + jy
            end
            local offX = select(1, getRiceSpriteOffset(math.abs(scalex)))
            drawX = drawX + offX
          end
          local sprCx = drawX + (unit.frameW * scalex) * 0.5
          local sprCy = drawY + (unit.frameH * scaley) * 0.5
          if ru then
            local spAlpha, spPhase, spU, spData = getSpawnVFXInfo(ru)
            drawSpawnVFXUnder(ru, pSize, spPhase, spU, spData, sprCx, sprCy)
            love.graphics.setColor(1, 1, 1, spAlpha)
          else
            love.graphics.setColor(1, 1, 1, 1)
          end
          drawGradeSilhouetteGlow(ui, ru, unit.image, quad, drawX, drawY, scalex, scaley)
          drawUnitWithGradeColor(ui, ru, unit.image, quad, drawX, drawY, scalex, scaley, 0, 0.55, ui.battlefield)
          drawGradeSpriteGlaze(ui, ru, unit.image, quad, drawX, drawY, scalex, scaley)
          drawLegendarySpriteEffects(ui, ru, unit.image, quad, drawX, drawY, scalex, scaley)
          -- Compute foil now based solely on unit flag to avoid index/meta desync
          local _foilNow = (ru and ru.jackpot5th) == true
          love.graphics.setColor(1, 1, 1, 1)
          -- Draw foil LAST for roster Warrior as well (unify behavior)
          if _foilNow and unit and unit.image and quad then
            local cfg = (ui and ui.battle and (ui.battle.jackpotFoil or ui.battle.jackpotRainbow)) or {}
            local alpha = (cfg.alpha ~= nil) and cfg.alpha or 0.32
            if alpha > 0 then
              local sh = getPrismFoilShader()
              love.graphics.setShader(sh)
              local ang = ((cfg.angleDeg or 20) * math.pi / 180)
              local dirx, diry = math.cos(ang), math.sin(ang)
              local cycleSec = (cfg.cycleSec or 4.0)
              sh:send('u_time', getPhasedSweepTime(love.timer.getTime(), ru, cycleSec))
              sh:send('u_alpha', alpha)
              sh:send('u_dir', { dirx, diry })
              sh:send('u_cycle', cycleSec)
              sh:send('u_scale', (cfg.scale or 2.5))
              local grain = cfg.grain or {}
              local film = cfg.film or {}
              sh:send('u_grainScale', (grain.scale or 3.0))
              sh:send('u_grainAmp', (grain.amp or 0.20))
              sh:send('u_filmFreq', (film.freq or 2.0))
              sh:send('u_filmAmp', (film.amp or 0.25))
              sh:send('u_specular', (cfg.specular or 0.35))
              sh:send('u_fresnelPow', (cfg.fresnelPow or 2.5))
              sh:send('u_colorGain', (cfg.colorGain or 1.0))
              sh:send('u_saturation', (cfg.saturation or 1.0))
              sh:send('u_mixBP', (cfg.mixBP or 0.55))
              do
                local qx, qy, qw, qh = quad:getViewport()
                local iw, ih = unit.image:getWidth(), unit.image:getHeight()
                local minU = (iw > 0) and (qx / iw) or 0
                local minV = (ih > 0) and (qy / ih) or 0
                local sizeU = (iw > 0) and (qw / iw) or 0
                local sizeV = (ih > 0) and (qh / ih) or 0
                sh:send('u_frameUV', { minU, minV, sizeU, sizeV })
              end
              love.graphics.setColor(1, 1, 1, 1)
              local oldBlend = love.graphics.getBlendMode()
              love.graphics.setBlendMode('add', 'alphamultiply')
              love.graphics.draw(unit.image, quad, drawX, drawY, 0, scalex, scaley)
              love.graphics.setBlendMode(oldBlend)
              love.graphics.setShader()
            end
          end
          -- Spawn VFX for roster units (over sprite)
          if ru then
            local spAlpha, spPhase, spU, spData = getSpawnVFXInfo(ru)
            drawSpawnVFXOver(ru, unit, quad, drawX, drawY, pSize, scalex, scaley, spPhase, spU, spData, sprCx, sprCy)
          end
          drawRelentlessEffect(ui, ru, unit, animName, frame, drawX, drawY, scalex, scaley)
          drawFortifyPulseOutline(ui, ru, unit, animName, frame, drawX, drawY, scalex, scaley)
          local didOutline = false
          --[[
          do
            local tt = ui and ui.tooltip
            local bf = battlefield
            local heldRef = tt and tt._heldRef
            local predTarget = tt and tt._predTarget
            local inAbsorb = bf and (bf.absorbMode == true)
            if inAbsorb and heldRef and predTarget then
              -- Note: predTarget is the absorber (receiver). heldRef is the victim (to be absorbed).
              if ru == predTarget then
                -- Absorber: use grade-based outline (rarity color). Falls back to soft white for normal.
                local oc = getHoverOutlineColorForEntity(ui, ru)
                ui.tooltip:drawOutlineSprite(unit, animName, frame, sx + dxOff, sy + dyOff - liftOff, scalex, scaley, oc, nil, ru)
                didOutline = true
              elseif ru == heldRef then
                -- Victim: purple outline
                ui.tooltip:drawOutlineSprite(unit, animName, frame, sx + dxOff, sy + dyOff - liftOff, scalex, scaley,
                  { 0.7, 0.4, 1.0, 1.0 }, nil, ru)
                didOutline = true
              end
            end
          end
          if (not didOutline) and ui.tooltip and ui.tooltip.isHighlighted and ui.tooltip:isHighlighted('roster', ru) then
            -- Fallback highlight outside absorb hover pairing
            local oc = getHoverOutlineColorForEntity(ui, ru)
            ui.tooltip:drawOutlineSprite(unit, animName, frame, sx + dxOff, sy + dyOff - liftOff, scalex, scaley, oc, nil, ru)
            didOutline = true
          end
          ]]
          -- Absorb light sweep (preferred) or fallback flash
          if ru and ru.absorbSweep then
            local u = clamp((ru.absorbSweep.t or 0) / (ru.absorbSweep.dur or 0.6), 0, 1)
            local sh = getSweepShader()
            love.graphics.setShader(sh)
            -- Compute sprite top/bottom in screen space
            local drawY = sy + dyOff - liftOff + jy
            local sprH = pSize * (scaley / (baseSy)) -- equals pSize * pulseMul
            sh:send('u_yTop', drawY)
            sh:send('u_yBot', drawY + sprH)
            sh:send('u_pos', u)
            -- Breathing: band/alpha swell near mid-progress
            local baseBand = ru.absorbSweep.band or 0.28
            local baseAlpha = ru.absorbSweep.alpha or 1.0
            local bAmp = ru.absorbSweep.breatheBandAmp or 0.22
            local aAmp = ru.absorbSweep.breatheAlphaAmp or 0.18
            local breathe = math.max(0, math.sin(math.pi * u))
            local band = baseBand * (1 + bAmp * (breathe * breathe))
            local alpha = baseAlpha * (1 + aAmp * breathe)
            sh:send('u_band', band)
            local col = ru.absorbSweep.color or { 1.0, 0.93, 0.55 }
            sh:send('u_color', { col[1] or 1, col[2] or 0.93, col[3] or 0.55 })
            sh:send('u_alpha', alpha)
            local oldBlend = love.graphics.getBlendMode()
            love.graphics.setBlendMode('add', 'alphamultiply')
            love.graphics.setColor(1, 1, 1, 1)
            love.graphics.draw(unit.image, quad, drawX, drawY, 0, scalex, scaley)
            love.graphics.setBlendMode(oldBlend)
            love.graphics.setShader()
          elseif ru and ru.absorbFlash then
            -- Promotion/item flash
            local u = clamp((ru.absorbFlash.t or 0) / (ru.absorbFlash.dur or 0.5), 0, 1)
            local intensity
            if ru.absorbFlash.mode == 'promote' then
              intensity = math.pow(u, 0.6)
            else
              local flashes = ru.absorbFlash.flashes or 1
              local phase = u * flashes
              local frac = phase - math.floor(phase)
              local tri = 1 - math.abs(frac - 0.5) * 2
              intensity = (1 - u) * tri
            end
            if intensity > 0.001 then
              local sh = getWhiteFlashShader()
              love.graphics.setShader(sh)
              sh:send('u_intensity', intensity)
              love.graphics.setColor(1, 1, 1, 1)
              love.graphics.draw(unit.image, quad, drawX, drawY, 0, scalex, scaley)
              love.graphics.setShader()
            end
          end
          -- Promotion climax overlay synced with aura timing (ramps up until aura ends)
          if ru and ru.promoteVis then
            local sh = getWhiteFlashShader()
            local u = clamp((ru.promoteVis.t or 0) / (ru.promoteVis.dur or 1.8), 0, 1)
            local maxA = (ui and ui.battle and ui.battle.promoteClimaxMaxAlpha) or 0.85
            local intensity = math.pow(u, 0.75) * maxA
            if intensity > 0.001 then
              love.graphics.setShader(sh)
              sh:send('u_intensity', intensity)
              love.graphics.setColor(1, 1, 1, 1)
              love.graphics.draw(unit.image, quad, drawX, drawY, 0, scalex, scaley)
              love.graphics.setShader()
            end
          end
          -- Draw promotion beam/aura on top of the unit (in front)
          if ru and ru.promoteVis then
            -- Use slot center for beam position (+ jitter) to ensure stability during promotion transform
            local cxp = math.floor(sx + pSize * 0.5 + jx + 0.5)
            local footY = (sy + pSize - 1) + 1
            -- Shadow params to match base cap shape
            local yoff = (ui.battle and ui.battle.shadow and ui.battle.shadow.yOffsetPx) or 0
            local wpx, hpx = getShadowSize(unit)
            local pixScale = math.abs(scalex) * shadowScaleMul
            drawPromoteBeam(cxp, footY, pSize, ru.promoteVis, (ru.rank or 1),
              { w = wpx, h = hpx, s = pixScale, yoff = yoff })
          end
          drawn = true
        end
      elseif sym == 'A' and assets and assets.units and (assets.units.MiniArcherMan or assets.units.MiniArcherMan02 or assets.units.MiniArcherMan03) then
        local unit
        local holdOld = ru and ru.promoteVis and (ru.promoteVis.t or 0) < ((ru.promoteVis.hold or 0.45))
        if holdOld then
          if ru.promoteVis.prevSubclassKey and assets.units[ru.promoteVis.prevSubclassKey] then
            unit = assets.units[ru.promoteVis.prevSubclassKey]
          elseif ru.promoteVis.prevSubclassName and assets.units[ru.promoteVis.prevSubclassName] then
            unit = assets.units[ru.promoteVis.prevSubclassName]
          elseif ru.promoteVis.prevSubclass and assets.units[ru.promoteVis.prevSubclass] then
            unit = assets.units[ru.promoteVis.prevSubclass]
          else
            unit = getUnitForSymbol(assets, 'A', ru.promoteVis.prevRank or (ru and ru.rank))
          end
        else
          if ru and ru.subclassKey and assets.units[ru.subclassKey] then
            unit = assets.units[ru.subclassKey]
          elseif ru and ru.subclassName and assets.units[ru.subclassName] then
            unit = assets.units[ru.subclassName]
          else
            unit = getUnitForSymbol(assets, 'A', ru and ru.rank)
          end
        end
        local animDef = unit.animations[animName] or unit.animations.idle
        frame = math.max(1, math.min(frame, animDef.frames))
        local quad = unit.quads[animName] and unit.quads[animName][frame]
        if quad then
          local baseSx, baseSy = getUniformUnitScale(pSize, unit)
          local scalex = baseSx * pulseMul
          local scaley = baseSy * pulseMul
          local dxOff = -math.floor((pSize * (pulseMul - 1)) / 2 + 0.5)
          local dyOff = -math.floor((pSize * (pulseMul - 1)) / 2 + 0.5)
          -- (shadow drawn in roster shadow pre-pass)
          -- Spawn VFX for roster archer (under sprite)
          local drawX = sx + dxOff + jx
          local drawY = sy + dyOff - liftOff + jy
          local sprCx = drawX + (unit.frameW * scalex) * 0.5
          local sprCy = drawY + (unit.frameH * scaley) * 0.5
          if ru then
            local spAlpha, spPhase, spU, spData = getSpawnVFXInfo(ru)
            drawSpawnVFXUnder(ru, pSize, spPhase, spU, spData, sprCx, sprCy)
            love.graphics.setColor(1, 1, 1, spAlpha)
          else
            love.graphics.setColor(1, 1, 1, 1)
          end
          drawGradeSilhouetteGlow(ui, ru, unit.image, quad, drawX, drawY, scalex, scaley)
          drawUnitWithGradeColor(ui, ru, unit.image, quad, drawX, drawY, scalex, scaley, 0, 0.55, ui.battlefield)
          drawGradeSpriteGlaze(ui, ru, unit.image, quad, drawX, drawY, scalex, scaley)
          drawLegendarySpriteEffects(ui, ru, unit.image, quad, drawX, drawY, scalex, scaley)
          -- Jackpot 5th-unit rainbow overlay: rely only on unit flag
          local isFoil = (ru and ru.jackpot5th) == true
          if isFoil and unit and unit.image and quad then
            local cfg = (ui and ui.battle and (ui.battle.jackpotFoil or ui.battle.jackpotRainbow)) or {}
            local alpha = (cfg.alpha ~= nil) and cfg.alpha or 0.32
            if alpha > 0 then
              local sh = getPrismFoilShader()
              love.graphics.setShader(sh)
              local ang = ((cfg.angleDeg or 20) * math.pi / 180)
              local dirx, diry = math.cos(ang), math.sin(ang)
              local cycleSec = (cfg.cycleSec or 4.0)
              sh:send('u_time', getPhasedSweepTime(love.timer.getTime(), ru, cycleSec))
              sh:send('u_alpha', alpha)
              sh:send('u_dir', { dirx, diry })
              sh:send('u_cycle', cycleSec)
              sh:send('u_scale', (cfg.scale or 2.5))
              local grain = cfg.grain or {}
              local film = cfg.film or {}
              sh:send('u_grainScale', (grain.scale or 3.0))
              sh:send('u_grainAmp', (grain.amp or 0.20))
              sh:send('u_filmFreq', (film.freq or 2.0))
              sh:send('u_filmAmp', (film.amp or 0.25))
              sh:send('u_specular', (cfg.specular or 0.35))
              sh:send('u_fresnelPow', (cfg.fresnelPow or 2.5))
              sh:send('u_colorGain', (cfg.colorGain or 1.0))
              sh:send('u_saturation', (cfg.saturation or 1.0))
              sh:send('u_mixBP', (cfg.mixBP or 0.55))
              do
                local qx, qy, qw, qh = quad:getViewport()
                local iw, ih = unit.image:getWidth(), unit.image:getHeight()
                local minU = (iw > 0) and (qx / iw) or 0
                local minV = (ih > 0) and (qy / ih) or 0
                local sizeU = (iw > 0) and (qw / iw) or 0
                local sizeV = (ih > 0) and (qh / ih) or 0
                sh:send('u_frameUV', { minU, minV, sizeU, sizeV })
              end
              love.graphics.setColor(1, 1, 1, 1)
              local oldBlend = love.graphics.getBlendMode()
              love.graphics.setBlendMode('add', 'alphamultiply')
              love.graphics.draw(unit.image, quad, drawX, drawY, 0, scalex, scaley)
              love.graphics.setBlendMode(oldBlend)
              love.graphics.setShader()
            end
          end
          love.graphics.setColor(1, 1, 1, 1)
          -- Spawn VFX for roster archer (over sprite)
          if ru then
            local spAlpha, spPhase, spU, spData = getSpawnVFXInfo(ru)
            drawSpawnVFXOver(ru, unit, quad, drawX, drawY, pSize, scalex, scaley, spPhase, spU, spData, sprCx, sprCy)
          end
          drawRelentlessEffect(ui, ru, unit, animName, frame, drawX, drawY, scalex, scaley)
          drawFortifyPulseOutline(ui, ru, unit, animName, frame, drawX, drawY, scalex, scaley)
          local didOutline = false
          --[[
          if ui.tooltip and ui.tooltip.isHighlighted and ui.tooltip:isHighlighted('roster', ru) then
            local oc = getHoverOutlineColorForEntity(ui, ru)
            if ru and ru._held then
              local over = isOverAbsorbCandidate(ru, sym, sx, sy, scalex, liftOff)
              if over then oc = { 0.7, 0.4, 1.0, 1.0 } end
            end
            ui.tooltip:drawOutlineSprite(unit, animName, frame, sx + dxOff, sy + dyOff - liftOff, scalex, scaley, oc, nil, ru)
            didOutline = true
          end
          if (ru and ru._held) and ui.tooltip and ui.tooltip.drawOutlineSprite then
            local over = isOverAbsorbCandidate(ru, sym, sx, sy, scalex, liftOff)
            if over and not didOutline then
              ui.tooltip:drawOutlineSprite(unit, animName, frame, sx + dxOff, sy + dyOff - liftOff, scalex, scaley,
                { 0.7, 0.4, 1.0, 1.0 }, nil, ru)
            end
          end
          ]]
          if ru and ru.absorbSweep then
            local u = clamp((ru.absorbSweep.t or 0) / (ru.absorbSweep.dur or 0.6), 0, 1)
            local sh = getSweepShader()
            love.graphics.setShader(sh)
            local sprH = pSize * (scaley / (baseSy))
            sh:send('u_yTop', drawY)
            sh:send('u_yBot', drawY + sprH)
            sh:send('u_pos', u)
            local baseBand = ru.absorbSweep.band or 0.28
            local baseAlpha = ru.absorbSweep.alpha or 1.0
            local bAmp = ru.absorbSweep.breatheBandAmp or 0.22
            local aAmp = ru.absorbSweep.breatheAlphaAmp or 0.18
            local breathe = math.max(0, math.sin(math.pi * u))
            local band = baseBand * (1 + bAmp * (breathe * breathe))
            local alpha = baseAlpha * (1 + aAmp * breathe)
            sh:send('u_band', band)
            local col = ru.absorbSweep.color or { 1.0, 0.93, 0.55 }
            sh:send('u_color', { col[1] or 1, col[2] or 0.93, col[3] or 0.55 })
            sh:send('u_alpha', alpha)
            local oldBlend = love.graphics.getBlendMode()
            love.graphics.setBlendMode('add', 'alphamultiply')
            love.graphics.setColor(1, 1, 1, 1)
            love.graphics.draw(unit.image, quad, drawX, drawY, 0, scalex, scaley)
            love.graphics.setBlendMode(oldBlend)
            love.graphics.setShader()
          elseif ru and ru.absorbFlash then
            local u = clamp((ru.absorbFlash.t or 0) / (ru.absorbFlash.dur or 0.5), 0, 1)
            local intensity
            if ru.absorbFlash.mode == 'promote' then
              intensity = math.pow(u, 0.6)
            else
              local flashes = ru.absorbFlash.flashes or 1
              local phase = u * flashes
              local frac = phase - math.floor(phase)
              local tri = 1 - math.abs(frac - 0.5) * 2
              intensity = (1 - u) * tri
            end
            if intensity > 0.001 then
              local sh = getWhiteFlashShader()
              love.graphics.setShader(sh)
              sh:send('u_intensity', intensity)
              love.graphics.setColor(1, 1, 1, 1)
              love.graphics.draw(unit.image, quad, drawX, drawY, 0, scalex, scaley)
              love.graphics.setShader()
            end
          end
          -- Promotion climax overlay synced with aura timing (ramps up until aura ends)
          if ru and ru.promoteVis then
            local sh = getWhiteFlashShader()
            local u = clamp((ru.promoteVis.t or 0) / (ru.promoteVis.dur or 1.8), 0, 1)
            local maxA = (ui and ui.battle and ui.battle.promoteClimaxMaxAlpha) or 0.85
            local intensity = math.pow(u, 0.75) * maxA
            if intensity > 0.001 then
              love.graphics.setShader(sh)
              sh:send('u_intensity', intensity)
              love.graphics.setColor(1, 1, 1, 1)
              love.graphics.draw(unit.image, quad, drawX, drawY, 0, scalex, scaley)
              love.graphics.setShader()
            end
          end
          -- Draw promotion beam/aura on top of the unit (in front)
          if ru and ru.promoteVis then
            local cxp = math.floor((drawX) + (unit.frameW * scalex) * 0.5 + 0.5)
            local footY = (sy + pSize - 1) + 1
            local yoff = (ui.battle and ui.battle.shadow and ui.battle.shadow.yOffsetPx) or 0
            local wpx, hpx = getShadowSize(unit)
            local pixScale = math.abs(scalex) * shadowScaleMul
            drawPromoteBeam(cxp, footY, pSize, ru.promoteVis, (ru.rank or 1),
              { w = wpx, h = hpx, s = pixScale, yoff = yoff })
          end
          drawn = true
        end
      elseif sym == 'S' and assets and assets.units and (assets.units.MiniSpearMan or assets.units.MiniSpearMan02 or assets.units.MiniSpearMan03) then
        local unit
        local holdOld = ru and ru.promoteVis and (ru.promoteVis.t or 0) < ((ru.promoteVis.hold or 0.45))
        if holdOld then
          if ru.promoteVis.prevSubclassKey and assets.units[ru.promoteVis.prevSubclassKey] then
            unit = assets.units[ru.promoteVis.prevSubclassKey]
          elseif ru.promoteVis.prevSubclassName and assets.units[ru.promoteVis.prevSubclassName] then
            unit = assets.units[ru.promoteVis.prevSubclassName]
          elseif ru.promoteVis.prevSubclass and assets.units[ru.promoteVis.prevSubclass] then
            unit = assets.units[ru.promoteVis.prevSubclass]
          else
            unit = getUnitForSymbol(assets, 'S', ru.promoteVis.prevRank or (ru and ru.rank))
          end
        else
          if ru and ru.subclassKey and assets.units[ru.subclassKey] then
            unit = assets.units[ru.subclassKey]
          elseif ru and ru.subclassName and assets.units[ru.subclassName] then
            unit = assets.units[ru.subclassName]
          elseif ru and ru.subclass and assets.units[ru.subclass] then
            unit = assets.units[ru.subclass]
          else
            unit = getUnitForSymbol(assets, 'S', ru and ru.rank)
          end
        end
        local animDef = unit.animations[animName] or unit.animations.idle
        frame = math.max(1, math.min(frame, animDef.frames))
        local quad = unit.quads[animName] and unit.quads[animName][frame]
        if quad then
          local baseSx, baseSy = getUniformUnitScale(pSize, unit)
          local scalex = baseSx * pulseMul
          local scaley = baseSy * pulseMul
          local dxOff = -math.floor((pSize * (pulseMul - 1)) / 2 + 0.5)
          local dyOff = -math.floor((pSize * (pulseMul - 1)) / 2 + 0.5)
          local drawW = unit.frameW * scalex
          local widthOff = math.floor((pSize - drawW) / 2 + 0.5)
          -- (shadow drawn in roster shadow pre-pass)
          -- Spawn VFX for roster spear (under sprite)
          local drawX = sx + dxOff + jx + widthOff
          local drawY = sy + dyOff - liftOff + jy
          local sprCx = drawX + (unit.frameW * scalex) * 0.5
          local sprCy = drawY + (unit.frameH * scaley) * 0.5
          if ru then
            local spAlpha, spPhase, spU, spData = getSpawnVFXInfo(ru)
            drawSpawnVFXUnder(ru, pSize, spPhase, spU, spData, sprCx, sprCy)
            love.graphics.setColor(1, 1, 1, spAlpha)
          else
            love.graphics.setColor(1, 1, 1, 1)
          end
          drawGradeSilhouetteGlow(ui, ru, unit.image, quad, drawX, drawY, scalex, scaley)
          drawUnitWithGradeColor(ui, ru, unit.image, quad, drawX, drawY, scalex, scaley, 0, 0.55, ui.battlefield)
          drawGradeSpriteGlaze(ui, ru, unit.image, quad, drawX, drawY, scalex, scaley)
          drawLegendarySpriteEffects(ui, ru, unit.image, quad, drawX, drawY, scalex, scaley)
          -- Compute prism flag now (unit flag only); draw foil at the very end
          local _foilNow = (ru and ru.jackpot5th) == true
          love.graphics.setColor(1, 1, 1, 1)
          -- Spawn VFX for roster spear (over sprite)
          if ru then
            local spAlpha, spPhase, spU, spData = getSpawnVFXInfo(ru)
            drawSpawnVFXOver(ru, unit, quad, drawX, drawY, pSize, scalex, scaley, spPhase, spU, spData, sprCx, sprCy)
          end
          drawRelentlessEffect(ui, ru, unit, animName, frame, drawX, drawY, scalex, scaley)
          drawFortifyPulseOutline(ui, ru, unit, animName, frame, drawX, drawY, scalex, scaley)
          local didOutline = false
          --[[
          if ui.tooltip and ui.tooltip.isHighlighted and ui.tooltip:isHighlighted('roster', ru) then
            local oc = getHoverOutlineColorForEntity(ui, ru)
            if ru and ru._held then
              local over = isOverAbsorbCandidate(ru, sym, sx, sy, scalex, liftOff)
              if over then oc = { 0.7, 0.4, 1.0, 1.0 } end
            end
            ui.tooltip:drawOutlineSprite(unit, animName, frame, sx + dxOff, sy + dyOff - liftOff, scalex, scaley, oc, nil, ru)
            didOutline = true
          end
          if (ru and ru._held) and ui.tooltip and ui.tooltip.drawOutlineSprite then
            local over = isOverAbsorbCandidate(ru, sym, sx, sy, scalex, liftOff)
            if over and not didOutline then
              ui.tooltip:drawOutlineSprite(unit, animName, frame, sx + dxOff, sy + dyOff - liftOff, scalex, scaley,
                { 0.7, 0.4, 1.0, 1.0 }, nil, ru)
            end
          end
          ]]
          if ru and ru.absorbSweep then
            local u = clamp((ru.absorbSweep.t or 0) / (ru.absorbSweep.dur or 0.6), 0, 1)
            local sh = getSweepShader()
            love.graphics.setShader(sh)
            local drawY = sy + dyOff - liftOff + jy
            local sprH = pSize * (scaley / (baseSy))
            sh:send('u_yTop', drawY)
            sh:send('u_yBot', drawY + sprH)
            sh:send('u_pos', u)
            local baseBand = ru.absorbSweep.band or 0.28
            local baseAlpha = ru.absorbSweep.alpha or 1.0
            local bAmp = ru.absorbSweep.breatheBandAmp or 0.22
            local aAmp = ru.absorbSweep.breatheAlphaAmp or 0.18
            local breathe = math.max(0, math.sin(math.pi * u))
            local band = baseBand * (1 + bAmp * (breathe * breathe))
            local alpha = baseAlpha * (1 + aAmp * breathe)
            sh:send('u_band', band)
            local col = ru.absorbSweep.color or { 1.0, 0.93, 0.55 }
            sh:send('u_color', { col[1] or 1, col[2] or 0.93, col[3] or 0.55 })
            sh:send('u_alpha', alpha)
            local oldBlend = love.graphics.getBlendMode()
            love.graphics.setBlendMode('add', 'alphamultiply')
            love.graphics.setColor(1, 1, 1, 1)
            love.graphics.draw(unit.image, quad, drawX, drawY, 0, scalex, scaley)
            love.graphics.setBlendMode(oldBlend)
            love.graphics.setShader()
          elseif ru and ru.absorbFlash then
            local u = clamp((ru.absorbFlash.t or 0) / (ru.absorbFlash.dur or 0.5), 0, 1)
            local intensity
            if ru.absorbFlash.mode == 'promote' then
              intensity = math.pow(u, 0.6)
            else
              local flashes = ru.absorbFlash.flashes or 1
              local phase = u * flashes
              local frac = phase - math.floor(phase)
              local tri = 1 - math.abs(frac - 0.5) * 2
              intensity = (1 - u) * tri
            end
            if intensity > 0.001 then
              local sh = getWhiteFlashShader()
              love.graphics.setShader(sh)
              sh:send('u_intensity', intensity)
              love.graphics.setColor(1, 1, 1, 1)
              love.graphics.draw(unit.image, quad, drawX, drawY, 0, scalex, scaley)
              love.graphics.setShader()
            end
          end
          -- Promotion climax overlay synced with aura timing (ramps up until aura ends)
          if ru and ru.promoteVis then
            local sh = getWhiteFlashShader()
            local u = clamp((ru.promoteVis.t or 0) / (ru.promoteVis.dur or 1.8), 0, 1)
            local maxA = (ui and ui.battle and ui.battle.promoteClimaxMaxAlpha) or 0.85
            local intensity = math.pow(u, 0.75) * maxA
            if intensity > 0.001 then
              love.graphics.setShader(sh)
              sh:send('u_intensity', intensity)
              love.graphics.setColor(1, 1, 1, 1)
              love.graphics.draw(unit.image, quad, drawX, drawY, 0, scalex, scaley)
              love.graphics.setShader()
            end
          end
          -- Draw promotion beam/aura on top of the unit (in front)
          if ru and ru.promoteVis then
            local cxp = math.floor(drawX + (unit.frameW * scalex) * 0.5 + 0.5)
            local footY = (sy + pSize - 1) + 1
            local yoff = (ui.battle and ui.battle.shadow and ui.battle.shadow.yOffsetPx) or 0
            local wpx, hpx = getShadowSize(unit)
            local pixScale = math.abs(scalex) * shadowScaleMul
            drawPromoteBeam(cxp, footY, pSize, ru.promoteVis, (ru.rank or 1),
              { w = wpx, h = hpx, s = pixScale, yoff = yoff })
          end
          -- Draw prism foil LAST so it's guaranteed visible in spin mode as well
          if _foilNow and unit and unit.image and quad then
            local cfg = (ui and ui.battle and (ui.battle.jackpotFoil or ui.battle.jackpotRainbow)) or {}
            local alpha = (cfg.alpha ~= nil) and cfg.alpha or 0.32
            if alpha > 0 then
              local sh = getPrismFoilShader()
              love.graphics.setShader(sh)
              local ang = ((cfg.angleDeg or 20) * math.pi / 180)
              local dirx, diry = math.cos(ang), math.sin(ang)
              local cycleSec = (cfg.cycleSec or 4.0)
              sh:send('u_time', getPhasedSweepTime(love.timer.getTime(), ru, cycleSec))
              sh:send('u_alpha', alpha)
              sh:send('u_dir', { dirx, diry })
              sh:send('u_cycle', cycleSec)
              sh:send('u_scale', (cfg.scale or 2.5))
              local grain = cfg.grain or {}
              local film = cfg.film or {}
              sh:send('u_grainScale', (grain.scale or 3.0))
              sh:send('u_grainAmp', (grain.amp or 0.20))
              sh:send('u_filmFreq', (film.freq or 2.0))
              sh:send('u_filmAmp', (film.amp or 0.25))
              sh:send('u_specular', (cfg.specular or 0.35))
              sh:send('u_fresnelPow', (cfg.fresnelPow or 2.5))
              sh:send('u_colorGain', (cfg.colorGain or 1.0))
              sh:send('u_saturation', (cfg.saturation or 1.0))
              sh:send('u_mixBP', (cfg.mixBP or 0.55))
              do
                local qx, qy, qw, qh = quad:getViewport()
                local iw, ih = unit.image:getWidth(), unit.image:getHeight()
                local minU = (iw > 0) and (qx / iw) or 0
                local minV = (ih > 0) and (qy / ih) or 0
                local sizeU = (iw > 0) and (qw / iw) or 0
                local sizeV = (ih > 0) and (qh / ih) or 0
                sh:send('u_frameUV', { minU, minV, sizeU, sizeV })
              end
              love.graphics.setColor(1, 1, 1, 1)
              local oldBlend = love.graphics.getBlendMode()
              love.graphics.setBlendMode('add', 'alphamultiply')
              love.graphics.draw(unit.image, quad, drawX, drawY, 0, scalex, scaley)
              love.graphics.setBlendMode(oldBlend)
              love.graphics.setShader()
            end
          end
          drawn = true
        end
      elseif sym == 'H' and assets and assets.units then
        local unit
        local holdOld = ru and ru.promoteVis and (ru.promoteVis.t or 0) < ((ru.promoteVis.hold or 0.45))
        if holdOld then
          if ru.promoteVis.prevSubclass and assets.units[ru.promoteVis.prevSubclass] then
            unit = assets.units[ru.promoteVis.prevSubclass]
          else
            unit = getUnitForSymbol(assets, 'H', ru.promoteVis.prevRank or (ru and ru.rank))
          end
        else
          if ru and ru.subclassKey and assets.units[ru.subclassKey] then
            unit = assets.units[ru.subclassKey]
          elseif ru and ru.subclassName and assets.units[ru.subclassName] then
            unit = assets.units[ru.subclassName]
          elseif ru and ru.subclass and assets.units[ru.subclass] then
            unit = assets.units[ru.subclass]
          else
            unit = getUnitForSymbol(assets, 'H', ru and ru.rank)
          end
        end
        unit = unit or assets.units['기병']
        -- Cavalry rank-aware variant
        local animDef = unit.animations[animName] or unit.animations.idle
        frame = math.max(1, math.min(frame, animDef.frames))
        local quad = unit.quads[animName] and unit.quads[animName][frame]
        if quad then
          local baseSx, baseSy = getUniformUnitScale(pSize, unit)
          local scalex = baseSx * pulseMul
          local scaley = baseSy * pulseMul
          -- Keep center anchored while scaling
          local dxOff = -math.floor((pSize * (pulseMul - 1)) / 2 + 0.5)
          local dyOff = -math.floor((pSize * (pulseMul - 1)) / 2 + 0.5)
          -- (shadow drawn in roster shadow pre-pass)
          -- Spawn VFX for roster Cavalry (under sprite)
          local drawX = sx + dxOff + jx
          local drawY = sy + dyOff - liftOff + jy
          local sprCx = drawX + (unit.frameW * scalex) * 0.5
          local sprCy = drawY + (unit.frameH * scaley) * 0.5
          if ru then
            local spAlpha, spPhase, spU, spData = getSpawnVFXInfo(ru)
            drawSpawnVFXUnder(ru, pSize, spPhase, spU, spData, sprCx, sprCy)
            love.graphics.setColor(1, 1, 1, spAlpha)
          else
            love.graphics.setColor(1, 1, 1, 1)
          end
          drawGradeSilhouetteGlow(ui, ru, unit.image, quad, drawX, drawY, scalex, scaley)
          drawUnitWithGradeColor(ui, ru, unit.image, quad, drawX, drawY, scalex, scaley, 0, 0.55, ui.battlefield)
          drawGradeSpriteGlaze(ui, ru, unit.image, quad, drawX, drawY, scalex, scaley)
          drawLegendarySpriteEffects(ui, ru, unit.image, quad, drawX, drawY, scalex, scaley)
          -- Prism foil overlay for Cavalry when flagged (jackpot 5th)
          local _foilNow = (ru and ru.jackpot5th) == true
          if _foilNow and unit and unit.image and quad then
            local cfg = (ui and ui.battle and (ui.battle.jackpotFoil or ui.battle.jackpotRainbow)) or {}
            local alpha = (cfg.alpha ~= nil) and cfg.alpha or 0.32
            if alpha > 0 then
              local sh = getPrismFoilShader()
              love.graphics.setShader(sh)
              local ang = ((cfg.angleDeg or 20) * math.pi / 180)
              local dirx, diry = math.cos(ang), math.sin(ang)
              local cycleSec = (cfg.cycleSec or 4.0)
              sh:send('u_time', getPhasedSweepTime(love.timer.getTime(), ru, cycleSec))
              sh:send('u_alpha', alpha)
              sh:send('u_dir', { dirx, diry })
              sh:send('u_cycle', cycleSec)
              sh:send('u_scale', (cfg.scale or 2.5))
              local grain = cfg.grain or {}
              local film = cfg.film or {}
              sh:send('u_grainScale', (grain.scale or 3.0))
              sh:send('u_grainAmp', (grain.amp or 0.20))
              sh:send('u_filmFreq', (film.freq or 2.0))
              sh:send('u_filmAmp', (film.amp or 0.25))
              sh:send('u_specular', (cfg.specular or 0.35))
              sh:send('u_fresnelPow', (cfg.fresnelPow or 2.5))
              sh:send('u_colorGain', (cfg.colorGain or 1.0))
              sh:send('u_saturation', (cfg.saturation or 1.0))
              sh:send('u_mixBP', (cfg.mixBP or 0.55))
              do
                local qx, qy, qw, qh = quad:getViewport()
                local iw, ih = unit.image:getWidth(), unit.image:getHeight()
                local minU = (iw > 0) and (qx / iw) or 0
                local minV = (ih > 0) and (qy / ih) or 0
                local sizeU = (iw > 0) and (qw / iw) or 0
                local sizeV = (ih > 0) and (qh / ih) or 0
                sh:send('u_frameUV', { minU, minV, sizeU, sizeV })
              end
              love.graphics.setColor(1, 1, 1, 1)
              local oldBlend = love.graphics.getBlendMode()
              love.graphics.setBlendMode('add', 'alphamultiply')
              love.graphics.draw(unit.image, quad, drawX, drawY, 0, scalex, scaley)
              love.graphics.setBlendMode(oldBlend)
              love.graphics.setShader()
            end
          end
          love.graphics.setColor(1, 1, 1, 1)
          -- Spawn VFX for roster Cavalry (over sprite)
          if ru then
            local spAlpha, spPhase, spU, spData = getSpawnVFXInfo(ru)
            drawSpawnVFXOver(ru, unit, quad, drawX, drawY, pSize, scalex, scaley, spPhase, spU, spData, sprCx, sprCy)
          end
          drawRelentlessEffect(ui, ru, unit, animName, frame, drawX, drawY, scalex, scaley)
          drawFortifyPulseOutline(ui, ru, unit, animName, frame, sx + dxOff, sy + dyOff - liftOff, scalex, scaley)
          -- Outline handling and absorb prediction outline
          --[[
          do
            local didOutline = false
            if ui.tooltip and ui.tooltip.isHighlighted and ui.tooltip:isHighlighted('roster', ru) then
              local oc = getHoverOutlineColorForEntity(ui, ru)
              if ru and ru._held then
                local over = isOverAbsorbCandidate(ru, sym, sx, sy, scalex, liftOff)
                if over then oc = { 0.7, 0.4, 1.0, 1.0 } end
              end
              ui.tooltip:drawOutlineSprite(unit, animName, frame, sx + dxOff, sy + dyOff - liftOff, scalex, scaley, oc, nil, ru)
              didOutline = true
            end
            if (ru and ru._held) and ui.tooltip and ui.tooltip.drawOutlineSprite then
              local over = isOverAbsorbCandidate(ru, sym, sx, sy, scalex, liftOff)
              if over and not didOutline then
                ui.tooltip:drawOutlineSprite(unit, animName, frame, sx + dxOff, sy + dyOff - liftOff, scalex, scaley,
                  { 0.7, 0.4, 1.0, 1.0 }, nil, ru)
              end
            end
          end
          ]]
          -- Absorb sweep/flash overlays
          if ru and ru.absorbSweep then
            local u = clamp((ru.absorbSweep.t or 0) / (ru.absorbSweep.dur or 0.6), 0, 1)
            local sh = getSweepShader()
            love.graphics.setShader(sh)
            local drawY2 = sy + dyOff - liftOff + jy
            local sprH = pSize * (scaley / (baseSy))
            sh:send('u_yTop', drawY2)
            sh:send('u_yBot', drawY2 + sprH)
            sh:send('u_pos', u)
            local baseBand = ru.absorbSweep.band or 0.28
            local baseAlpha = ru.absorbSweep.alpha or 1.0
            local bAmp = ru.absorbSweep.breatheBandAmp or 0.22
            local aAmp = ru.absorbSweep.breatheAlphaAmp or 0.18
            local breathe = math.max(0, math.sin(math.pi * u))
            local band = baseBand * (1 + bAmp * (breathe * breathe))
            local alpha = baseAlpha * (1 + aAmp * breathe)
            sh:send('u_band', band)
            local col = ru.absorbSweep.color or { 1.0, 0.93, 0.55 }
            sh:send('u_color', { col[1] or 1, col[2] or 0.93, col[3] or 0.55 })
            sh:send('u_alpha', alpha)
            local oldBlend = love.graphics.getBlendMode()
            love.graphics.setBlendMode('add', 'alphamultiply')
            love.graphics.setColor(1, 1, 1, 1)
            love.graphics.draw(unit.image, quad, sx + dxOff + jx, drawY2, 0, scalex, scaley)
            love.graphics.setBlendMode(oldBlend)
            love.graphics.setShader()
          elseif ru and ru.absorbFlash then
            local u = clamp((ru.absorbFlash.t or 0) / (ru.absorbFlash.dur or 0.5), 0, 1)
            local intensity
            if ru.absorbFlash.mode == 'promote' then
              intensity = math.pow(u, 0.6)
            else
              local flashes = ru.absorbFlash.flashes or 1
              local phase = u * flashes
              local frac = phase - math.floor(phase)
              local tri = 1 - math.abs(frac - 0.5) * 2
              intensity = (1 - u) * tri
            end
            if intensity > 0.001 then
              local sh = getWhiteFlashShader()
              love.graphics.setShader(sh)
              sh:send('u_intensity', intensity)
              love.graphics.setColor(1, 1, 1, 1)
              love.graphics.draw(unit.image, quad, sx + dxOff + jx, sy + dyOff - liftOff + jy, 0, scalex, scaley)
              love.graphics.setShader()
            end
          end
          -- Promotion climax/beam (if ever applied to cavalry)
          if ru and ru.promoteVis then
            local sh = getWhiteFlashShader()
            local u = clamp((ru.promoteVis.t or 0) / (ru.promoteVis.dur or 1.8), 0, 1)
            local maxA = (ui and ui.battle and ui.battle.promoteClimaxMaxAlpha) or 0.85
            local intensity = math.pow(u, 0.75) * maxA
            if intensity > 0.001 then
              love.graphics.setShader(sh)
              sh:send('u_intensity', intensity)
              love.graphics.setColor(1, 1, 1, 1)
              love.graphics.draw(unit.image, quad, sx + dxOff + jx, sy + dyOff - liftOff + jy, 0, scalex, scaley)
              love.graphics.setShader()
            end
            local cxp = math.floor((sx + dxOff + jx) + (unit.frameW * scalex) * 0.5 + 0.5)
            local footY = (sy + pSize - 1) + 1
            local yoff = (ui.battle and ui.battle.shadow and ui.battle.shadow.yOffsetPx) or 0
            local wpx, hpx = getShadowSize(unit)
            local pixScale = math.abs(scalex) * shadowScaleMul
            drawPromoteBeam(cxp, footY, pSize, ru.promoteVis, (ru.rank or 1),
              { w = wpx, h = hpx, s = pixScale, yoff = yoff })
          end
          drawn = true
        end
      elseif sym == 'M' and assets and assets.units and assets.units.MiniMage then
        local unit
        local holdOld = ru and ru.promoteVis and (ru.promoteVis.t or 0) < ((ru.promoteVis.hold or 0.45))
        if holdOld then
          if ru.promoteVis.prevSubclassKey and assets.units[ru.promoteVis.prevSubclassKey] then
            unit = assets.units[ru.promoteVis.prevSubclassKey]
          elseif ru.promoteVis.prevSubclassName and assets.units[ru.promoteVis.prevSubclassName] then
            unit = assets.units[ru.promoteVis.prevSubclassName]
          elseif ru.promoteVis.prevSubclass and assets.units[ru.promoteVis.prevSubclass] then
            unit = assets.units[ru.promoteVis.prevSubclass]
          else
            unit = getUnitForSymbol(assets, 'M', ru and (ru.promoteVis.prevRank or ru.rank))
          end
        else
          if ru and ru.subclassKey and assets.units[ru.subclassKey] then
            unit = assets.units[ru.subclassKey]
          elseif ru and ru.subclassName and assets.units[ru.subclassName] then
            unit = assets.units[ru.subclassName]
          elseif ru and ru.subclass and assets.units[ru.subclass] then
            unit = assets.units[ru.subclass]
          else
            unit = getUnitForSymbol(assets, 'M', ru and ru.rank)
          end
        end
        local animDef = unit.animations[animName] or unit.animations.idle
        frame = math.max(1, math.min(frame, animDef.frames))
        local quad = unit.quads[animName] and unit.quads[animName][frame]
        if quad then
          local scalex, scaley, drawX, drawY, dxOff, dyOff, baseSx, baseSy
          -- Special handling for 40x40+ mage sprites (e.g. Necro Lord) to keep pixel scaling crisp.
          if (unit.frameW and unit.frameW >= 40) or (unit.frameH and unit.frameH >= 40) then
            local ideal = pSize / (unit.frameW > 0 and unit.frameW or 32)
            local qScale
            if (unit.frameW and unit.frameW >= 48) or (unit.frameH and unit.frameH >= 48) then
              qScale = math.max(1, math.ceil(ideal - 1e-6))
            else
              qScale = math.max(1, math.floor(ideal + 0.5))
            end
            baseSx = qScale
            baseSy = qScale
            scalex = qScale * pulseMul
            scaley = qScale * pulseMul
            local drawW = unit.frameW * scalex
            local drawH = unit.frameH * scaley
            local slotW = unit.frameW * qScale
            local slotH = unit.frameH * qScale
            local dOffX = -math.floor((drawW - slotW) / 2 + 0.5)
            local dOffY = -math.floor((drawH - slotH) / 2 + 0.5)
            local slotOffX = math.floor((pSize - slotW) / 2 + 0.5)
            local slotOffY = (pSize - slotH)
            dxOff = slotOffX + dOffX
            dyOff = slotOffY + dOffY
            drawX = sx + dxOff + jx
            drawY = sy + dyOff - liftOff + jy
          else
            baseSx, baseSy = getUniformUnitScale(pSize, unit)
            scalex = baseSx * pulseMul
            scaley = baseSy * pulseMul
            -- Keep center anchored while scaling
            dxOff = -math.floor((pSize * (pulseMul - 1)) / 2 + 0.5)
            dyOff = -math.floor((pSize * (pulseMul - 1)) / 2 + 0.5)
            -- (shadow drawn in roster shadow pre-pass)
            -- Spawn VFX for roster Mage (under sprite)
            drawX = sx + dxOff + jx
            drawY = sy + dyOff - liftOff + jy
          end
          local sprCx = drawX + (unit.frameW * scalex) * 0.5
          local sprCy = drawY + (unit.frameH * scaley) * 0.5
          if ru then
            local spAlpha, spPhase, spU, spData = getSpawnVFXInfo(ru)
            drawSpawnVFXUnder(ru, pSize, spPhase, spU, spData, sprCx, sprCy)
            love.graphics.setColor(1, 1, 1, spAlpha)
          else
            love.graphics.setColor(1, 1, 1, 1)
          end
          drawGradeSilhouetteGlow(ui, ru, unit.image, quad, drawX, drawY, scalex, scaley)
          drawUnitWithGradeColor(ui, ru, unit.image, quad, drawX, drawY, scalex, scaley, 0, 0.55, ui.battlefield)
          drawGradeSpriteGlaze(ui, ru, unit.image, quad, drawX, drawY, scalex, scaley)
          drawLegendarySpriteEffects(ui, ru, unit.image, quad, drawX, drawY, scalex, scaley)
          -- Compute foil now (unit flag only); draw last
          local _foilNow = (ru and ru.jackpot5th) == true
          love.graphics.setColor(1, 1, 1, 1)
          -- Spawn VFX for roster Mage (over sprite)
          if ru then
            local spAlpha, spPhase, spU, spData = getSpawnVFXInfo(ru)
            drawSpawnVFXOver(ru, unit, quad, drawX, drawY, pSize, scalex, scaley, spPhase, spU, spData, sprCx, sprCy)
          end
          drawRelentlessEffect(ui, ru, unit, animName, frame, drawX, drawY, scalex, scaley)
          drawFortifyPulseOutline(ui, ru, unit, animName, frame, sx + dxOff, sy + dyOff - liftOff, scalex, scaley)
          -- Outline on hover/held
          --[[
          local didOutline = false
          if ui.tooltip and ui.tooltip.isHighlighted and ui.tooltip:isHighlighted('roster', ru) then
            local oc = getHoverOutlineColorForEntity(ui, ru)
            if ru and ru._held then
              local over = isOverAbsorbCandidate(ru, sym, sx, sy, scalex, liftOff)
              if over then oc = { 0.7, 0.4, 1.0, 1.0 } end
            end
            ui.tooltip:drawOutlineSprite(unit, animName, frame, sx + dxOff, sy + dyOff - liftOff, scalex, scaley, oc, nil, ru)
            didOutline = true
          end
          if (ru and ru._held) and ui.tooltip and ui.tooltip.drawOutlineSprite then
            local over = isOverAbsorbCandidate(ru, sym, sx, sy, scalex, liftOff)
            if over and not didOutline then
              ui.tooltip:drawOutlineSprite(unit, animName, frame, sx + dxOff, sy + dyOff - liftOff, scalex, scaley,
                { 0.7, 0.4, 1.0, 1.0 }, nil, ru)
            end
          end
          ]]
          -- Absorb sweep/flash (if used)
          if ru and ru.absorbSweep then
            local u = clamp((ru.absorbSweep.t or 0) / (ru.absorbSweep.dur or 0.6), 0, 1)
            local sh = getSweepShader()
            love.graphics.setShader(sh)
            local drawY = sy + dyOff - liftOff + jy
            local sprH = pSize * (scaley / (baseSy))
            sh:send('u_yTop', drawY)
            sh:send('u_yBot', drawY + sprH)
            sh:send('u_pos', u)
            local baseBand = ru.absorbSweep.band or 0.28
            local baseAlpha = ru.absorbSweep.alpha or 1.0
            local bAmp = ru.absorbSweep.breatheBandAmp or 0.22
            local aAmp = ru.absorbSweep.breatheAlphaAmp or 0.18
            local breathe = math.max(0, math.sin(math.pi * u))
            local band = baseBand * (1 + bAmp * (breathe * breathe))
            local alpha = baseAlpha * (1 + aAmp * breathe)
            sh:send('u_band', band)
            local col = ru.absorbSweep.color or { 1.0, 0.93, 0.55 }
            sh:send('u_color', { col[1] or 1, col[2] or 0.93, col[3] or 0.55 })
            sh:send('u_alpha', alpha)
            local oldBlend = love.graphics.getBlendMode()
            love.graphics.setBlendMode('add', 'alphamultiply')
            love.graphics.setColor(1, 1, 1, 1)
            love.graphics.draw(unit.image, quad, sx + dxOff + jx, drawY, 0, scalex, scaley)
            love.graphics.setBlendMode(oldBlend)
            love.graphics.setShader()
          elseif ru and ru.absorbFlash then
            local u = clamp((ru.absorbFlash.t or 0) / (ru.absorbFlash.dur or 0.5), 0, 1)
            local intensity
            if ru.absorbFlash.mode == 'promote' then
              intensity = math.pow(u, 0.6)
            else
              local flashes = ru.absorbFlash.flashes or 1
              local phase = u * flashes
              local frac = phase - math.floor(phase)
              local tri = 1 - math.abs(frac - 0.5) * 2
              intensity = (1 - u) * tri
            end
            if intensity > 0.001 then
              local sh = getWhiteFlashShader()
              love.graphics.setShader(sh)
              sh:send('u_intensity', intensity)
              love.graphics.setColor(1, 1, 1, 1)
              love.graphics.draw(unit.image, quad, sx + dxOff + jx, sy + dyOff - liftOff + jy, 0, scalex, scaley)
              love.graphics.setShader()
            end
          end
          -- Draw foil LAST for roster Mage
          if _foilNow and unit and unit.image and quad then
            local cfg = (ui and ui.battle and (ui.battle.jackpotFoil or ui.battle.jackpotRainbow)) or {}
            local alpha = (cfg.alpha ~= nil) and cfg.alpha or 0.32
            if alpha > 0 then
              local sh = getPrismFoilShader()
              love.graphics.setShader(sh)
              local ang = ((cfg.angleDeg or 20) * math.pi / 180)
              local dirx, diry = math.cos(ang), math.sin(ang)
              local cycleSec = (cfg.cycleSec or 4.0)
              sh:send('u_time', getPhasedSweepTime(love.timer.getTime(), ru, cycleSec))
              sh:send('u_alpha', alpha)
              sh:send('u_dir', { dirx, diry })
              sh:send('u_cycle', cycleSec)
              sh:send('u_scale', (cfg.scale or 2.5))
              local grain = cfg.grain or {}
              local film = cfg.film or {}
              sh:send('u_grainScale', (grain.scale or 3.0))
              sh:send('u_grainAmp', (grain.amp or 0.20))
              sh:send('u_filmFreq', (film.freq or 2.0))
              sh:send('u_filmAmp', (film.amp or 0.25))
              sh:send('u_specular', (cfg.specular or 0.35))
              sh:send('u_fresnelPow', (cfg.fresnelPow or 2.5))
              sh:send('u_colorGain', (cfg.colorGain or 1.0))
              sh:send('u_saturation', (cfg.saturation or 1.0))
              sh:send('u_mixBP', (cfg.mixBP or 0.55))
              do
                local qx, qy, qw, qh = quad:getViewport()
                local iw, ih = unit.image:getWidth(), unit.image:getHeight()
                local minU = (iw > 0) and (qx / iw) or 0
                local minV = (ih > 0) and (qy / ih) or 0
                local sizeU = (iw > 0) and (qw / iw) or 0
                local sizeV = (ih > 0) and (qh / ih) or 0
                sh:send('u_frameUV', { minU, minV, sizeU, sizeV })
              end
              love.graphics.setColor(1, 1, 1, 1)
              local oldBlend = love.graphics.getBlendMode()
              love.graphics.setBlendMode('add', 'alphamultiply')
              love.graphics.draw(unit.image, quad, drawX, drawY, 0, scalex, scaley)
              love.graphics.setBlendMode(oldBlend)
              love.graphics.setShader()
            end
          end
          -- Promotion climax overlay
          if ru and ru.promoteVis then
            local sh = getWhiteFlashShader()
            local u = clamp((ru.promoteVis.t or 0) / (ru.promoteVis.dur or 1.8), 0, 1)
            local maxA = (ui and ui.battle and ui.battle.promoteClimaxMaxAlpha) or 0.85
            local intensity = math.pow(u, 0.75) * maxA
            if intensity > 0.001 then
              love.graphics.setShader(sh)
              sh:send('u_intensity', intensity)
              love.graphics.setColor(1, 1, 1, 1)
              love.graphics.draw(unit.image, quad, sx + dxOff + jx, sy + dyOff - liftOff + jy, 0, scalex, scaley)
              love.graphics.setShader()
            end
          end
          -- Draw promotion beam/aura on top of the unit (in front)
          if ru and ru.promoteVis then
            local cxp = math.floor((sx + dxOff + jx) + (unit.frameW * scalex) * 0.5 + 0.5)
            local footY = (sy + pSize - 1) + 1
            local yoff = (ui.battle and ui.battle.shadow and ui.battle.shadow.yOffsetPx) or 0
            local wpx, hpx = getShadowSize(unit)
            local pixScale = math.abs(scalex) * shadowScaleMul
            drawPromoteBeam(cxp, footY, pSize, ru.promoteVis, (ru.rank or 1),
              { w = wpx, h = hpx, s = pixScale, yoff = yoff })
          end
          drawn = true
        end
      elseif sym == 'D' and assets and assets.units and assets.units['결투사'] then
        -- Duelist roster draw (pattern similar to Mage)
        local unit
        local holdOld = ru and ru.promoteVis and (ru.promoteVis.t or 0) < ((ru.promoteVis.hold or 0.45))
        if holdOld then
          if ru.promoteVis.prevSubclass and assets.units[ru.promoteVis.prevSubclass] then
            unit = assets.units[ru.promoteVis.prevSubclass]
          else
            unit = getUnitForSymbol(assets, 'D', ru and (ru.promoteVis.prevRank or ru.rank), ru and ru.subclass,
              ru and ru.grade)
          end
        else
          if ru and ru.subclass and assets.units[ru.subclass] then
            unit = assets.units[ru.subclass]
          else
            unit = getUnitForSymbol(assets, 'D', ru and ru.rank, ru and ru.subclass, ru and ru.grade)
          end
        end
        local animDef = unit.animations[animName] or unit.animations.idle
        frame = math.max(1, math.min(frame, animDef.frames))
        local quad = unit.quads[animName] and unit.quads[animName][frame]
        if quad then
          local scalex, scaley, drawX, drawY, dxOff, dyOff, baseSx, baseSy
          -- Special handling for 40x40 or larger units (e.g. Glory) similar to Howl Orc logic
          if (unit.frameW and unit.frameW >= 40) or (unit.frameH and unit.frameH >= 40) then
            local ideal = pSize / (unit.frameW > 0 and unit.frameW or 32)
            local qScale
            if (unit.frameW and unit.frameW >= 48) or (unit.frameH and unit.frameH >= 48) then
              qScale = math.max(1, math.ceil(ideal - 1e-6))
            else
              qScale = math.max(1, math.floor(ideal + 0.5))
            end
            baseSx = qScale
            baseSy = qScale
            scalex = qScale * pulseMul
            scaley = qScale * pulseMul
            local drawW = unit.frameW * scalex
            local drawH = unit.frameH * scaley
            local slotW = unit.frameW * qScale
            local slotH = unit.frameH * qScale
            local dOffX = -math.floor((drawW - slotW) / 2 + 0.5)
            local dOffY = -math.floor((drawH - slotH) / 2 + 0.5)
            local slotOffX = math.floor((pSize - slotW) / 2 + 0.5)
            local slotOffY = (pSize - slotH)
            dxOff = slotOffX + dOffX
            dyOff = slotOffY + dOffY
            drawX = sx + dxOff + jx
            drawY = sy + dyOff - liftOff + jy
          else
            baseSx, baseSy = getUniformUnitScale(pSize, unit)
            scalex = baseSx * pulseMul
            scaley = baseSy * pulseMul
            -- Keep center anchored while scaling
            dxOff = -math.floor((pSize * (pulseMul - 1)) / 2 + 0.5)
            dyOff = -math.floor((pSize * (pulseMul - 1)) / 2 + 0.5)
            drawX = sx + dxOff + jx
            drawY = sy + dyOff - liftOff + jy
          end
          -- (shadow drawn in roster shadow pre-pass)
          -- Spawn VFX for roster Duelist (under sprite)
          local sprCx = drawX + (unit.frameW * scalex) * 0.5
          local sprCy = drawY + (unit.frameH * scaley) * 0.5
          if ru then
            local spAlpha, spPhase, spU, spData = getSpawnVFXInfo(ru)
            drawSpawnVFXUnder(ru, pSize, spPhase, spU, spData, sprCx, sprCy)
            love.graphics.setColor(1, 1, 1, spAlpha)
          else
            love.graphics.setColor(1, 1, 1, 1)
          end
          drawGradeSilhouetteGlow(ui, ru, unit.image, quad, drawX, drawY, scalex, scaley)
          drawUnitWithGradeColor(ui, ru, unit.image, quad, drawX, drawY, scalex, scaley, 0, 0.55, ui.battlefield)
          drawGradeSpriteGlaze(ui, ru, unit.image, quad, drawX, drawY, scalex, scaley)
          drawLegendarySpriteEffects(ui, ru, unit.image, quad, drawX, drawY, scalex, scaley)
          -- Compute foil now (unit flag only); draw last
          local _foilNow = (ru and ru.jackpot5th) == true
          love.graphics.setColor(1, 1, 1, 1)
          -- Spawn VFX for roster Duelist (over sprite)
          if ru then
            local spAlpha, spPhase, spU, spData = getSpawnVFXInfo(ru)
            drawSpawnVFXOver(ru, unit, quad, drawX, drawY, pSize, scalex, scaley, spPhase, spU, spData, sprCx, sprCy)
          end
          drawRelentlessEffect(ui, ru, unit, animName, frame, drawX, drawY, scalex, scaley)
          drawFortifyPulseOutline(ui, ru, unit, animName, frame, sx + dxOff, sy + dyOff - liftOff, scalex, scaley)
          -- Outline on hover/held
          --[[
          local didOutline = false
          if ui.tooltip and ui.tooltip.isHighlighted and ui.tooltip:isHighlighted('roster', ru) then
            local oc = getHoverOutlineColorForEntity(ui, ru)
            if ru and ru._held then
              local over = isOverAbsorbCandidate(ru, sym, sx, sy, scalex, liftOff)
              if over then oc = { 0.7, 0.4, 1.0, 1.0 } end
            end
            ui.tooltip:drawOutlineSprite(unit, animName, frame, sx + dxOff, sy + dyOff - liftOff, scalex, scaley, oc, nil, ru)
            didOutline = true
          end
          if (ru and ru._held) and ui.tooltip and ui.tooltip.drawOutlineSprite then
            local over = isOverAbsorbCandidate(ru, sym, sx, sy, scalex, liftOff)
            if over and not didOutline then
              ui.tooltip:drawOutlineSprite(unit, animName, frame, sx + dxOff, sy + dyOff - liftOff, scalex, scaley,
                { 0.7, 0.4, 1.0, 1.0 }, nil, ru)
            end
          end
          ]]
          -- Absorb sweep/flash (if used)
          if ru and ru.absorbSweep then
            local u = clamp((ru.absorbSweep.t or 0) / (ru.absorbSweep.dur or 0.6), 0, 1)
            local sh = getSweepShader()
            love.graphics.setShader(sh)
            local drawY2 = sy + dyOff - liftOff + jy
            local sprH = pSize * (scaley / (baseSy))
            sh:send('u_yTop', drawY2)
            sh:send('u_yBot', drawY2 + sprH)
            sh:send('u_pos', u)
            local baseBand = ru.absorbSweep.band or 0.28
            local baseAlpha = ru.absorbSweep.alpha or 1.0
            local bAmp = ru.absorbSweep.breatheBandAmp or 0.22
            local aAmp = ru.absorbSweep.breatheAlphaAmp or 0.18
            local breathe = math.max(0, math.sin(math.pi * u))
            local band = baseBand * (1 + bAmp * (breathe * breathe))
            local alpha = baseAlpha * (1 + aAmp * breathe)
            sh:send('u_band', band)
            local col = ru.absorbSweep.color or { 1.0, 0.93, 0.55 }
            sh:send('u_color', { col[1] or 1, col[2] or 0.93, col[3] or 0.55 })
            sh:send('u_alpha', alpha)
            local oldBlend = love.graphics.getBlendMode()
            love.graphics.setBlendMode('add', 'alphamultiply')
            love.graphics.setColor(1, 1, 1, 1)
            love.graphics.draw(unit.image, quad, sx + dxOff + jx, drawY2, 0, scalex, scaley)
            love.graphics.setBlendMode(oldBlend)
            love.graphics.setShader()
          elseif ru and ru.absorbFlash then
            local u = clamp((ru.absorbFlash.t or 0) / (ru.absorbFlash.dur or 0.5), 0, 1)
            local intensity
            if ru.absorbFlash.mode == 'promote' then
              intensity = math.pow(u, 0.6)
            else
              local flashes = ru.absorbFlash.flashes or 1
              local phase = u * flashes
              local frac = phase - math.floor(phase)
              local tri = 1 - math.abs(frac - 0.5) * 2
              intensity = (1 - u) * tri
            end
            if intensity > 0.001 then
              local sh = getWhiteFlashShader()
              love.graphics.setShader(sh)
              sh:send('u_intensity', intensity)
              love.graphics.setColor(1, 1, 1, 1)
              love.graphics.draw(unit.image, quad, sx + dxOff + jx, sy + dyOff - liftOff + jy, 0, scalex, scaley)
              love.graphics.setShader()
            end
          end
          -- Draw foil LAST for roster Duelist
          if _foilNow and unit and unit.image and quad then
            local cfg = (ui and ui.battle and (ui.battle.jackpotFoil or ui.battle.jackpotRainbow)) or {}
            local alpha = (cfg.alpha ~= nil) and cfg.alpha or 0.32
            if alpha > 0 then
              local sh = getPrismFoilShader()
              love.graphics.setShader(sh)
              local ang = ((cfg.angleDeg or 20) * math.pi / 180)
              local dirx, diry = math.cos(ang), math.sin(ang)
              local cycleSec = (cfg.cycleSec or 4.0)
              sh:send('u_time', getPhasedSweepTime(love.timer.getTime(), ru, cycleSec))
              sh:send('u_alpha', alpha)
              sh:send('u_dir', { dirx, diry })
              sh:send('u_cycle', cycleSec)
              sh:send('u_scale', (cfg.scale or 2.5))
              local grain = cfg.grain or {}
              local film = cfg.film or {}
              sh:send('u_grainScale', (grain.scale or 3.0))
              sh:send('u_grainAmp', (grain.amp or 0.20))
              sh:send('u_filmFreq', (film.freq or 2.0))
              sh:send('u_filmAmp', (film.amp or 0.25))
              sh:send('u_specular', (cfg.specular or 0.35))
              sh:send('u_fresnelPow', (cfg.fresnelPow or 2.5))
              sh:send('u_colorGain', (cfg.colorGain or 1.0))
              sh:send('u_saturation', (cfg.saturation or 1.0))
              sh:send('u_mixBP', (cfg.mixBP or 0.55))
              do
                local qx, qy, qw, qh = quad:getViewport()
                local iw, ih = unit.image:getWidth(), unit.image:getHeight()
                local minU = (iw > 0) and (qx / iw) or 0
                local minV = (ih > 0) and (qy / ih) or 0
                local sizeU = (iw > 0) and (qw / iw) or 0
                local sizeV = (ih > 0) and (qh / ih) or 0
                sh:send('u_frameUV', { minU, minV, sizeU, sizeV })
              end
              love.graphics.setColor(1, 1, 1, 1)
              local oldBlend = love.graphics.getBlendMode()
              love.graphics.setBlendMode('add', 'alphamultiply')
              love.graphics.draw(unit.image, quad, drawX, drawY, 0, scalex, scaley)
              love.graphics.setBlendMode(oldBlend)
              love.graphics.setShader()
            end
          end
          -- Promotion beam/aura (if used in future)
          if ru and ru.promoteVis then
            local cxp = math.floor(drawX + (unit.frameW * scalex) * 0.5 + 0.5)
            local footY = (sy + pSize - 1) + 1
            local yoff = (ui.battle and ui.battle.shadow and ui.battle.shadow.yOffsetPx) or 0
            local wpx, hpx = getShadowSize(unit)
            local pixScale = math.abs(scalex) * shadowScaleMul
            drawPromoteBeam(cxp, footY, pSize, ru.promoteVis, (ru.rank or 1),
              { w = wpx, h = hpx, s = pixScale, yoff = yoff })
          end
          drawn = true
        end
      end
      if (not drawn) and type(sym) == 'string' and sym:find('ENEMY_') then
        local unit = getUnitForSymbol(assets, sym, ru and ru.rank, ru and ru.subclass, ru and ru.grade)
        if unit and unit.image then
          local animDef = unit.animations[animName] or unit.animations.idle
          frame = math.max(1, math.min(frame, animDef.frames))
          local quad = unit.quads[animName] and unit.quads[animName][frame]
          if quad then
            -- Use integer scale for crisp pixel art, ensuring non-standard sprites (e.g. 40x40 Howl Orc) don't squash to 32px
            local ideal = pSize / (unit.frameW > 0 and unit.frameW or 32)
            local qScale = math.max(1, math.floor(ideal + 0.5))
            local scalex = qScale * pulseMul
            local scaley = qScale * pulseMul

            -- Center the unit horizontally, anchor to bottom vertically within the pSize slot
            local drawW = unit.frameW * scalex
            local drawH = unit.frameH * scaley
            local slotW = unit.frameW * qScale
            local slotH = unit.frameH * qScale

            local dxOff = -math.floor((drawW - slotW) / 2 + 0.5)
            local dyOff = -math.floor((drawH - slotH) / 2 + 0.5)
            local slotOffX = math.floor((pSize - slotW) / 2 + 0.5)
            local slotOffY = (pSize - slotH) -- Anchor foot to bottom of slot (matches shadow)

            local drawX = sx + slotOffX + dxOff + jx
            local drawY = sy + slotOffY + dyOff - liftOff + jy
            local sprCx = drawX + drawW * 0.5
            local sprCy = drawY + drawH * 0.5
            if ru then
              local spAlpha, spPhase, spU, spData = getSpawnVFXInfo(ru)
              drawSpawnVFXUnder(ru, pSize, spPhase, spU, spData, sprCx, sprCy)
              love.graphics.setColor(1, 1, 1, spAlpha)
            else
              love.graphics.setColor(1, 1, 1, 1)
            end
            drawUnitWithGradeColor(ui, ru, unit.image, quad, drawX, drawY, scalex, scaley, 0, 0.55, ui.battlefield)
            if ru then
              local spAlpha, spPhase, spU, spData = getSpawnVFXInfo(ru)
              drawSpawnVFXOver(ru, unit, quad, drawX, drawY, pSize, scalex, scaley, spPhase, spU, spData, sprCx, sprCy)
            end
            drawn = true
          end
        end
      end
      if not drawn then
        M.drawSymbol(sym, sx, sy, pSize, assets)
      end
      -- Spin mode: on hover/selection of roster unit, show a small HP bar above head
      if ui.tooltip and ui.tooltip.isHighlighted and ru and ui.tooltip:isHighlighted('roster', ru) then
        -- Hover HP bar in spin mode: anchor to head offset and include current lift offset so it follows the unit
        local frac = 1.0 -- full hp in spin mode
        local unit
        if sym == 'W' and assets and assets.units then
          if ru and ru.subclass and assets.units[ru.subclass] then
            unit = assets.units[ru.subclass]
          elseif ru and ru.subclassName and assets.units[ru.subclassName] then
            unit = assets.units[ru.subclassName]
          else
            unit = getUnitForSymbol(assets, sym, ru and ru.rank)
          end
        elseif sym == 'A' and assets and assets.units then
          if ru and ru.subclassKey and assets.units[ru.subclassKey] then
            unit = assets.units[ru.subclassKey]
          elseif ru and ru.subclassName and assets.units[ru.subclassName] then
            unit = assets.units[ru.subclassName]
          else
            unit = getUnitForSymbol(assets, 'A', ru and ru.rank)
          end
        elseif sym == 'S' and assets and assets.units then
          if ru and ru.subclassKey and assets.units[ru.subclassKey] then
            unit = assets.units[ru.subclassKey]
          elseif ru and ru.subclassName and assets.units[ru.subclassName] then
            unit = assets.units[ru.subclassName]
          elseif ru and ru.subclass and assets.units[ru.subclass] then
            unit = assets.units[ru.subclass]
          else
            unit = getUnitForSymbol(assets, 'S', ru and ru.rank)
          end
        elseif sym == 'M' and assets and assets.units then
          if ru and ru.subclassKey and assets.units[ru.subclassKey] then
            unit = assets.units[ru.subclassKey]
          elseif ru and ru.subclassName and assets.units[ru.subclassName] then
            unit = assets.units[ru.subclassName]
          elseif ru and ru.subclass and assets.units[ru.subclass] then
            unit = assets.units[ru.subclass]
          else
            unit = getUnitForSymbol(assets, 'M', ru and ru.rank)
          end
        elseif sym == 'H' and assets and assets.units then
          if ru and ru.subclassKey and assets.units[ru.subclassKey] then
            unit = assets.units[ru.subclassKey]
          elseif ru and ru.subclassName and assets.units[ru.subclassName] then
            unit = assets.units[ru.subclassName]
          elseif ru and ru.subclass and assets.units[ru.subclass] then
            unit = assets.units[ru.subclass]
          else
            unit = getUnitForSymbol(assets, 'H', ru and ru.rank)
          end
        elseif sym == 'D' and assets and assets.units then
          if ru and ru.subclass and assets.units[ru.subclass] then
            unit = assets.units[ru.subclass]
          elseif ru and ru.subclassName and assets.units[ru.subclassName] then
            unit = assets.units[ru.subclassName]
          elseif ru and ru.subclassKey and assets.units[ru.subclassKey] then
            unit = assets.units[ru.subclassKey]
          else
            unit = getUnitForSymbol(assets, 'D', ru and ru.rank, ru and ru.subclass, ru and ru.grade)
          end
        elseif type(sym) == 'string' and sym:find('ENEMY_') then
          unit = getUnitForSymbol(assets, sym, ru and ru.rank)
        end
        -- Anchor HP bar to sprite head-top reference.
        -- For non-standard sprites in roster (e.g. ENEMY_ Howl Orc 40x40), the unit is foot-anchored
        -- within the pSize slot using integer scaling, so the sprite top is NOT always (cy - pSize/2).
        local spriteTop = math.floor(cy) - math.floor(pSize / 2)
        local headOff = unit and getHpBarHeadOffsetScaled(ru, unit, pSize) or 0
        if unit and ((type(sym) == 'string' and sym:find('ENEMY_')) or ((sym == 'D' or sym == 'M') and ((unit.frameW and unit.frameW >= 40) or (unit.frameH and unit.frameH >= 40)))) and unit.frameW and unit.frameH then
          local ideal = pSize / (unit.frameW > 0 and unit.frameW or 32)
          local qScale
          if (sym == 'D' or sym == 'M') and ((unit.frameW and unit.frameW >= 48) or (unit.frameH and unit.frameH >= 48)) then
            qScale = math.max(1, math.ceil(ideal - 1e-6))
          else
            qScale = math.max(1, math.floor(ideal + 0.5))
          end
          local slotH = (unit.frameH or 32) * qScale
          -- Match roster ENEMY_ draw: foot anchored to bottom of the pSize slot
          spriteTop = math.floor(sy + (pSize - slotH) + 0.5)
          headOff = getHpBarHeadOffsetScaled(ru, unit, slotH)
          if sym == 'D' then
            spriteTop = spriteTop - 4 -- Manual lift for Glory HP bar
          end
        end
        -- Apply Magnus offset if applicable
        if isMagnusEntity(ru, unit, assets) then
          local sx_m = getUniformUnitScale(pSize, unit)
          local _, offY = getMagnusSpriteOffset(ui, math.abs(sx_m))
          -- Additional lift for Magnus in roster as well
          local extraLift = 6
          spriteTop = spriteTop + offY - extraLift
        end
        if (ru.subclass == '크러셔' or ru.subclassName == '크러셔') then
          if headOff <= 1 then
            headOff = -2 * (pSize / 32)
          end
        end
        local top = spriteTop + headOff
        local barCx = cx
        if unit and unit.frameW and unit.frameH then
          local drawX = sx
          local scalex
          if type(sym) == 'string' and sym:find('ENEMY_') then
            local ideal = pSize / (unit.frameW > 0 and unit.frameW or 32)
            local qScale = math.max(1, math.floor(ideal + 0.5))
            scalex = qScale * pulseMul
            local drawW = unit.frameW * scalex
            local slotW = unit.frameW * qScale
            local dxOff = -math.floor((drawW - slotW) / 2 + 0.5)
            local slotOffX = math.floor((pSize - slotW) / 2 + 0.5)
            drawX = sx + slotOffX + dxOff
          else
            local baseSx = (getUniformUnitScale(pSize, unit))
            scalex = baseSx * pulseMul
            local dxOff = -math.floor((pSize * (pulseMul - 1)) / 2 + 0.5)
            local drawW = unit.frameW * scalex
            local widthOff = math.floor((pSize - drawW) / 2 + 0.5)
            drawX = sx + dxOff + widthOff
          end
          barCx = math.floor(drawX + (unit.frameW * scalex) * 0.5 + 0.5)
        end
        local bx = math.floor(barCx - BAR_W / 2 + 0.5)
        local by = top - (BAR_H + GAP_Y)
        if ru and (ru.subclass == '글룸' or ru.subclassName == '글룸' or ru.subclassKey == '글룸') then
          local extraGap = math.floor(4 * (pSize / 32) + 0.5)
          by = by - extraGap
        end
        -- If roster unit is lifted, raise bar by the same offset
        do
          local liftOff = (ru and ru.lift and ru.lift.offset) and math.floor(ru.lift.offset + 0.5) or 0
          if liftOff and liftOff ~= 0 then
            by = by - liftOff
          end
        end
        -- No extra lift for rank 3+ HP bars
        drawBar(bx, by, frac)
      end
    end

    -- Absorb/Death VFX
    if (not shopMode) and battlefield and battlefield.vfx and #battlefield.vfx > 0 then
      for _, eff in ipairs(battlefield.vfx) do
        if eff.kind == 'absorb' then
          local unit
          if eff.sym == 'W' then
            unit = assets and assets.units and getUnitForSymbol(assets, 'W', nil)
          elseif eff.sym == 'A' then
            unit = assets and assets.units and getUnitForSymbol(assets, 'A', nil)
          elseif eff.sym == 'S' then
            unit = assets and assets.units and getUnitForSymbol(assets, 'S', nil)
          elseif eff.sym == 'M' then
            unit = assets and assets.units and getUnitForSymbol(assets, 'M', nil)
          elseif eff.sym == 'H' then
            unit = assets and assets.units and getUnitForSymbol(assets, 'H', nil)
          elseif eff.sym == 'D' then
            unit = assets and assets.units and getUnitForSymbol(assets, 'D', nil)
          end
          -- Draw particles as chunky sprite-pixel squares (minimum 3px to be visible)
          if eff.particles and #eff.particles > 0 and unit and unit.frameW then
            for _, p in ipairs(eff.particles) do
              local age = p.age or 0
              local life = p.life or 0.6
              if age <= life then
                local t = math.max(0, math.min(1, age / life))
                -- Lerp color toward absorber tint
                local r = (p.r or 1) * (1 - t) + ((eff.tint and eff.tint[1]) or 1) * t
                local g = (p.g or 1) * (1 - t) + ((eff.tint and eff.tint[2]) or 1) * t
                local b = (p.b or 1) * (1 - t) + ((eff.tint and eff.tint[3]) or 1) * t
                local a = 1.0 - t * 0.8
                love.graphics.setColor(r, g, b, a)
                -- Particle size: sprite pixel scale with minimum 3px to be clearly visible
                local frameW = unit.frameW or 32
                local pixScale = pSize / frameW
                local szSp = p.size or 1                -- size in sprite pixels
                local sz = math.max(3, szSp * pixScale) -- minimum 3px so particles are clearly visible
                love.graphics.rectangle('fill', math.floor(p.x - sz / 2 + 0.5), math.floor(p.y - sz / 2 + 0.5), sz, sz)
              end
            end
            love.graphics.setColor(1, 1, 1, 1)
          end
        elseif eff.kind == 'death' then
          -- Handle fall phase (lerp Y from startY to targetY) then death anim
          local fallDur = eff.fallDur or 0
          local deathDur = eff.deathDur or 0
          local t = eff.t or 0
          local currentY = eff.y or 0
          if fallDur > 0 and t < fallDur then
            -- Fall phase: lerp Y position
            local u = clamp(t / fallDur, 0, 1)
            local startY = eff.startY or eff.y or 0
            local targetY = eff.targetY or eff.y or 0
            currentY = startY + (targetY - startY) * u
          elseif fallDur > 0 then
            -- Fall complete, use target Y
            currentY = eff.targetY or eff.y or 0
          end

          local unit
          if assets and assets.units then
            if eff.subclass and assets.units[eff.subclass] then
              unit = assets.units[eff.subclass]
            else
              unit = getUnitForSymbol(assets, eff.sym, eff.rank)
            end
          end
          if unit and unit.animations and unit.animations.death and unit.quads and unit.quads.death then
            local frames = unit.animations.death.frames or 1
            -- Death animation starts after fall
            local deathT = math.max(0, t - fallDur)
            local u = clamp(deathT / math.max(0.001, deathDur), 0, 1)
            local idx = math.max(1, math.min(frames, math.floor(u * frames + 0.5)))
            local quad = unit.quads.death[idx]
            if quad then
              -- Use height-based integer scale to avoid shrinking wide sprites (e.g. 66x32).
              local ideal = pSize / (unit.frameH > 0 and unit.frameH or 32)
              local qScale = math.max(1, math.floor(ideal + 0.5))
              local scalex = qScale
              local scaley = qScale

              -- Anchor to the bottom of the pSize slot (same as roster ally drawing)
              local drawW = unit.frameW * scalex
              local drawH = unit.frameH * scaley
              local slotW = unit.frameW * qScale
              local slotH = unit.frameH * qScale

              local dxOff = -math.floor((drawW - slotW) / 2 + 0.5)
              local dyOff = -math.floor((drawH - slotH) / 2 + 0.5)
              local slotOffX = math.floor((pSize - slotW) / 2 + 0.5)
              local slotOffY = (pSize - slotH)

              local cx = (eff.x or 0)
              local cy = currentY
              local sx0 = math.floor(cx - pSize / 2 + 0.5)
              local sy0 = math.floor(cy - pSize / 2 + 0.5)
              local dx = sx0 + slotOffX + dxOff
              local dy = sy0 + slotOffY + dyOff
              if isMagnusEntity(eff, unit, assets) then
                local magnusOff = getStableBoundsCenterOffsetX(unit, qScale)
                dx = dx - magnusOff
              end

              local img = (eff.customImage ~= nil) and eff.customImage or unit.image
              love.graphics.setColor(1, 1, 1, 1)
              drawUnitWithGradeColor(ui, eff, img, quad, dx, dy, scalex, scaley, 0, nil, battlefield)
            end
          end
        end
      end
    end
  else
    -- Battle mode: depth-sort allies and enemies together so lower (larger y) draws in front
    -- Use fixed sizes if provided, else quantize to 32px multiples
    local basePx = 32
    local aSize
    if ui.battle and ui.battle.allySize32 and ui.battle.allySize32 > 0 then
      aSize = math.max(basePx, math.floor(ui.battle.allySize32 / basePx) * basePx)
    else
      local targetA = math.floor(math.min(gw, gh) * 0.12 * (ui.battle and ui.battle.unitScale or 1))
      local aMul = math.max(1, math.ceil(targetA / basePx))
      aSize = basePx * aMul
    end
    -- Enemies use the same on-screen size as allies for consistent 32x32 sprite scaling
    local eSize = aSize

    local drawList = {}
    for _, a in ipairs(battlefield.allies or {}) do
      if a.alive then table.insert(drawList, { y = a.y, kind = 'ally', ref = a }) end
    end
    for _, e in ipairs(battlefield.enemies or {}) do
      if e.alive or e._shadowConsumed then table.insert(drawList, { y = e.y, kind = 'enemy', ref = e }) end
    end
    -- Add WoodWardenAttack and EarthCrushProjectile VFX to drawList for proper Z-sorting
    if battlefield and battlefield.vfx then
      for _, eff in ipairs(battlefield.vfx) do
        if eff.sprite == 'WoodWardenAttack' or eff.sprite == 'EarthCrushProjectile' then
          table.insert(drawList, { y = eff.y, kind = 'vfx', ref = eff })
        end
      end
    end
    -- Depth follows the battlefield Y coordinate. Ground VFX already store
    -- their ground anchor in y, so a lower effect must draw over units above it.
    for _, it in ipairs(drawList) do
      local depth = it.y or 0
      if it.kind == 'ally' then
        local a = it.ref
        depth = (a and a.y or 0)
      elseif it.kind == 'vfx' then
        local eff = it.ref
        depth = (eff.y or 0)
      else
        local e = it.ref
        depth = (e and e.y or 0)
      end
      it._depth = depth
    end
    table.sort(drawList, function(u, v)
      -- Total order: bottom-depth, then kind, then x, then stable fallback on ref address
      local ud, vd = u._depth or (u.y or 0), v._depth or (v.y or 0)
      if ud ~= vd then return ud < vd end
      if u.kind ~= v.kind then
        local priority = { ally = 1, enemy = 1, vfx = 2 }
        local up, vp = priority[u.kind] or 1, priority[v.kind] or 1
        if up ~= vp then return up < vp end
      end
      local ux = (u.ref and u.ref.x) or 0
      local vx = (v.ref and v.ref.x) or 0
      if ux ~= vx then return ux < vx end
      return tostring(u.ref) < tostring(v.ref)
    end)

    -- In shop mode or stone mode, hide all units by skipping draw list entirely
    if shopMode or stoneMode then
      drawList = {}
    end

    -- Global shadow pass: draw all shadows before any sprites so shadows are always behind
    local function drawAllShadows()
      for _, it in ipairs(drawList) do
        if it.kind == 'ally' then
          local a = it.ref
          if a and a.alive and assets and assets.units then
            local unit
            if a.sym == 'W' then
              if a.subclass and assets.units[a.subclass] then
                unit = assets.units[a.subclass]
              else
                unit = getUnitForSymbol(assets, 'W', a.rank)
              end
            elseif a.sym == 'A' then
              if a.subclassKey and assets.units[a.subclassKey] then
                unit = assets.units[a.subclassKey]
              elseif a.subclassName and assets.units[a.subclassName] then
                unit = assets.units[a.subclassName]
              elseif a.subclass and assets.units[a.subclass] then
                unit = assets.units[a.subclass]
              else
                unit = getUnitForSymbol(assets, 'A', a.rank)
              end
            elseif a.sym == 'S' then
              if a.subclassKey and assets.units[a.subclassKey] then
                unit = assets.units[a.subclassKey]
              elseif a.subclassName and assets.units[a.subclassName] then
                unit = assets.units[a.subclassName]
              elseif a.subclass and assets.units[a.subclass] then
                unit = assets.units[a.subclass]
              else
                unit = getUnitForSymbol(assets, 'S', a.rank)
              end
            elseif a.sym == 'M' then
              if a.subclassKey and assets.units[a.subclassKey] then
                unit = assets.units[a.subclassKey]
              elseif a.subclassName and assets.units[a.subclassName] then
                unit = assets.units[a.subclassName]
              elseif a.subclass and assets.units[a.subclass] then
                unit = assets.units[a.subclass]
              else
                unit = getUnitForSymbol(assets, 'M', a.rank)
              end
            elseif a.sym == 'H' then
              if a.subclassKey and assets.units[a.subclassKey] then
                unit = assets.units[a.subclassKey]
              elseif a.subclassName and assets.units[a.subclassName] then
                unit = assets.units[a.subclassName]
              elseif a.subclass and assets.units[a.subclass] then
                unit = assets.units[a.subclass]
              else
                unit = getUnitForSymbol(assets, 'H', a and a.rank)
              end
            elseif a.sym == 'D' then
              if a.subclassKey and assets.units[a.subclassKey] then
                unit = assets.units[a.subclassKey]
              elseif a.subclassName and assets.units[a.subclassName] then
                unit = assets.units[a.subclassName]
              elseif a.subclass and assets.units[a.subclass] then
                unit = assets.units[a.subclass]
              else
                unit = getUnitForSymbol(assets, 'D', a.rank, a.subclass or a.subclassName or a.subclassKey, a.grade)
              end
            else
              unit = getUnitForSymbol(assets, a.sym, a.rank)
            end
            if unit and unit.frameW then
              local ideal = aSize / unit.frameH
              local sx = math.max(1, math.floor(ideal + 0.5))
              -- IMPORTANT: keep shadow scale consistent with the actual sprite draw logic.
              -- Duelist battle sprites use special integer scaling for >=40px frames (48px uses ceil).
              -- If shadow uses a different rounding, it can "pop" in size/position right as battle starts.
              if (a.sym == 'D' or a.sym == 'M') and ((unit.frameW and unit.frameW >= 40) or (unit.frameH and unit.frameH >= 40)) then
                local idealD = aSize / ((unit.frameW and unit.frameW > 0) and unit.frameW or 32)
                if (unit.frameW and unit.frameW >= 48) or (unit.frameH and unit.frameH >= 48) then
                  sx = math.max(1, math.ceil(idealD - 1e-6))
                else
                  sx = math.max(1, math.floor(idealD + 0.5))
                end
              end
              -- Allies (battle): keep shadow anchored to the unit's feet.
              -- NOTE: For non-standard sprites (e.g. 40x40 Howl Orc used by Shadow Minions),
              -- the rendered sprite height (unit.frameH * sx) can exceed aSize due to integer scaling.
              -- The ally sprite itself is foot-anchored to the aSize slot, so the shadow must also
              -- anchor to that same foot position to avoid a visible Y-pop at battle start.
              local xoff = (a.sym == 'H' and ui.battle and ui.battle.shadow and ui.battle.shadow.cavalryOffsetXPx) or 0
              if a.facing == -1 then xoff = -xoff end
              local flareOff = 0
              local sx0 = math.floor((a.x or 0) - aSize / 2)
              local sy0 = math.floor((a.y or 0) - aSize / 2)
              local centerX = sx0 + aSize * 0.5
              local bottomY = sy0 + aSize
              local isRiceNow = (a.subclass == '라이스' or a.subclassName == '라이스' or a.subclassKey == '라이스')
              if isRiceNow then
                local ax = (a.promoteVis and a.promoteVis.prevX) or (a.x or 0)
                local ay = (a.promoteVis and a.promoteVis.prevY) or (a.y or 0)
                local absScale = math.abs(sx)
                local rx0 = math.floor(ax - aSize / 2)
                local ry0 = math.floor(ay - aSize / 2)
                centerX = math.floor(rx0 + aSize * 0.5 + 0.5)
                local footOff = getStableBoundsFootOffsetY(unit, absScale)
                if footOff then
                  bottomY = math.floor((ry0 + aSize) - footOff + 0.5) + ((unit.frameH or 32) * absScale)
                end
              end
              local es = a.enlargeScale or 1
              local consumeAlpha = 1.0
              if a._shadowConsumed then
                local u = (a._shadowConsumedT or 0) / 0.8
                consumeAlpha = math.max(0, 1.0 - u)
              end
              drawUnitShadow(unit, math.abs(sx) * es, centerX + xoff, bottomY, a.dying, consumeAlpha)
            end
          end
        else -- enemy
          local e = it.ref
          if e and (e.alive or e._shadowConsumed) and assets and assets.units and e.skin and assets.units[e.skin] then
            local unit = assets.units[e.skin]
            if unit and unit.frameW then
              local ideal = eSize / 32
              local pixScale = math.max(1, math.floor(ideal + 0.5))
              -- Enemies (battle): match non-battle baseline (no bounds), use exact drawn height
              local drawH = unit.frameH * pixScale
              local cy = math.floor(e.y + 0.5)
              local bottomY = math.floor(cy - drawH / 2) + drawH
              local es = e.enlargeScale or 1

              local consumeAlpha = 1.0
              if e._shadowConsumed then
                local u = (e._shadowConsumedT or 0) / 0.8
                consumeAlpha = math.max(0, 1.0 - u)
              end
              drawUnitShadow(unit, pixScale * es, e.x, bottomY, e.dying, consumeAlpha)
            end
          end
        end
      end
    end

    drawAllShadows()
    if _G.Render2 and _G.Render2.drawItemEffectsBehind then
      _G.Render2.drawItemEffectsBehind(ui, battlefield)
    end

    -- Healing Field ground rings (fixed-position, drawn under unit sprites, with fade in/out)
    do
      local oldBlend = love.graphics.getBlendMode()
      love.graphics.setBlendMode('add')
      local oldLineW = love.graphics.getLineWidth()
      for _, a in ipairs(battlefield.allies or {}) do
        if a.alive and a._healingRings then
          for _, ring in ipairs(a._healingRings) do
            local rt      = ring.t or 0
            local dur     = ring.dur or 2.0
            -- Fade in over 0.25s, fade out over 0.35s
            local fadeIn  = math.min(1.0, rt / 0.25)
            local fadeOut = math.min(1.0, (dur - rt) / 0.35)
            local opacity = math.min(fadeIn, fadeOut)
            if opacity > 0 then
              local rx = 20
              local ry = 6
              local cx = math.floor(ring.x + 0.5)
              local cy = math.floor(ring.y + aSize * 0.5 + 0.5)
              -- Slow pulse between 0.90 and 1.0
              local pulse = 0.90 + 0.10 * math.abs(math.sin(rt * 2.5))
              local prx = math.floor(rx * pulse + 0.5)
              local pry = math.floor(ry * pulse + 0.5)

              if ring.kind == 'HealingSanctuary' then
                local srx = prx * 1.5
                local sry = pry * 1.5

                -- Outer glow (Golden)
                love.graphics.setLineWidth(3)
                love.graphics.setColor(0.9, 0.8, 0.2, 0.50 * pulse * opacity)
                love.graphics.ellipse('line', cx, cy, srx, sry)

                -- Inner brighter ring
                love.graphics.setLineWidth(1.5)
                love.graphics.setColor(1.0, 0.95, 0.5, 0.80 * pulse * opacity)
                love.graphics.ellipse('line', cx, cy, math.floor(srx * 0.75 + 0.5), math.floor(sry * 0.75 + 0.5))

                -- Faster, complex rotating stars for sanctuary
                for i = 0, 7 do
                  local ang = (i / 8) * math.pi * 2 - rt * 3.0
                  local dotX = cx + math.cos(ang) * srx
                  local dotY = cy + math.sin(ang) * sry
                  local dotAlpha = 0.6 + 0.4 * math.sin(rt * 5.0 + i)
                  love.graphics.setColor(1.0, 1.0, 0.7, 0.90 * dotAlpha * pulse * opacity)
                  love.graphics.rectangle('fill', math.floor(dotX - 1.5), math.floor(dotY - 0.5), 3, 1)
                  love.graphics.rectangle('fill', math.floor(dotX - 0.5), math.floor(dotY - 1.5), 1, 3)
                end

                -- Subtle center core glow
                love.graphics.setColor(1.0, 0.9, 0.3, 0.30 * pulse * opacity)
                love.graphics.ellipse('fill', cx, cy, math.floor(srx * 0.4 + 0.5), math.floor(sry * 0.4 + 0.5))
              else
                -- Outer glow ring
                love.graphics.setLineWidth(2)
                love.graphics.setColor(0.2, 1.0, 0.45, 0.40 * pulse * opacity)
                love.graphics.ellipse('line', cx, cy, prx, pry)
                -- Inner bright ring
                love.graphics.setLineWidth(1)
                love.graphics.setColor(0.5, 1.0, 0.65, 0.70 * pulse * opacity)
                love.graphics.ellipse('line', cx, cy, math.floor(prx * 0.70 + 0.5), math.floor(pry * 0.70 + 0.5))
                -- Rotating dots on the outer ring edge
                for i = 0, 5 do
                  local ang = (i / 6) * math.pi * 2 + rt * 2.0
                  local dotX = cx + math.cos(ang) * prx
                  local dotY = cy + math.sin(ang) * pry
                  local dotAlpha = 0.5 + 0.5 * math.sin(rt * 4.0 + i)
                  love.graphics.setColor(0.4, 1.0, 0.6, 0.75 * dotAlpha * pulse * opacity)
                  love.graphics.rectangle('fill', math.floor(dotX - 1), math.floor(dotY - 1), 2, 2)
                end
              end
            end
          end
        end
      end
      love.graphics.setLineWidth(oldLineW)
      love.graphics.setBlendMode(oldBlend)
      love.graphics.setColor(1, 1, 1, 1)
    end

    -- Elf Sage Binding Circle: ground VFX, always below unit sprites.
    if __slotDrawBindingCircleRingsBehindUnits then
      __slotDrawBindingCircleRingsBehindUnits(battlefield)
    end

    -- Prime Strength battle effects (draw behind unit sprites; panel wave drawn later in UI section)
    do
      local effects = battlefield.effects
      if effects then
        -- Per-unit rising pixel bursts
        for _, e in ipairs(effects) do
          if e.kind == 'prime_unit' then
            local u = math.max(0, math.min(1, (e.t or 0) / math.max(0.001, e.dur or 0.70)))
            local rise = u * 22
            local fade = 1 - u
            local jitter = (e.seed or 0) * 3
            local baseX, baseY = e.x, (e.baseY or e.y)
            local drawY = baseY - rise
            local cols = 5
            local spacing = 6
            love.graphics.setBlendMode('add')
            for i = 0, cols - 1 do
              local cx = baseX + (i - (cols - 1) / 2) * spacing + math.sin((u + i) * 6 + jitter) * 1.2
              local cy = drawY + math.sin((u * 10) + i) * 1.5
              local sz = 4
              love.graphics.setColor(1.0, 0.32 + 0.20 * u, 0.22, 0.85 * fade)
              love.graphics.rectangle('fill', math.floor(cx - sz / 2 + 0.5), math.floor(cy - sz / 2 + 0.5), sz, sz)
            end
            -- Vertical streak (energy column)
            love.graphics.setColor(1.0, 0.30, 0.25, 0.30 * fade)
            love.graphics.rectangle('fill', math.floor(baseX - 2 + 0.5), math.floor(drawY - 28 + 0.5), 4, 28)
            love.graphics.setBlendMode('alpha')
          end
        end
      end
    end

    for _, it in ipairs(drawList) do
      if it.kind == 'ally' then
        local a = it.ref
        if _G.Render2 and _G.Render2.drawUnitWrapperPre then _G.Render2.drawUnitWrapperPre(a, aSize) end
        local drawn = false
        -- If ally is in death animation, force animName to 'death'
        local forceDeath = a.dying == true and a.anim and a.anim.name ~= 'death'
        if a.sym == 'W' and assets and assets.units and (assets.units.MiniSwordMan or assets.units.MiniSwordMan02 or assets.units.MiniSwordMan03) then
          local unit
          local holdOld = a.promoteVis and (a.promoteVis.t or 0) < ((a.promoteVis.hold or 0.45))
          if holdOld and a.promoteVis then
            if a.promoteVis.prevSubclassKey and assets.units[a.promoteVis.prevSubclassKey] then
              unit = assets.units[a.promoteVis.prevSubclassKey]
            elseif a.promoteVis.prevSubclassName and assets.units[a.promoteVis.prevSubclassName] then
              unit = assets.units[a.promoteVis.prevSubclassName]
            elseif a.promoteVis.prevSubclass and assets.units[a.promoteVis.prevSubclass] then
              unit = assets.units[a.promoteVis.prevSubclass]
            end
          elseif a.subclass and assets.units[a.subclass] then
            unit = assets.units[a.subclass]
          else
            unit = getUnitForSymbol(assets, 'W', a.rank)
          end
          local animName = (a.anim and a.anim.name) or 'idle'
          if forceDeath then animName = 'death' end
          local animDef = unit.animations[animName] or unit.animations.idle
          local frame = (a.anim and a.anim.frame) or 1
          frame = math.max(1, math.min(frame, animDef.frames))
          local quad = unit.quads[animName] and unit.quads[animName][frame]
          if quad then
            local sx, sy = getUniformUnitScale(aSize, unit)
            -- (shadow drawn in global shadow pass)
            local spAlpha, spPhase, spU, spData = getSpawnVFXInfo(a)
            local flareOff = 0
            local drawW = (unit.frameW * sx)
            local isMagnusNow = (not holdOld) and isMagnusEntity(a, unit, assets)
            local isRiceNow = (not holdOld) and
                (a.subclass == '라이스' or a.subclassName == '라이스' or a.subclassKey == '라이스')
            local magnusOff = isMagnusNow and getStableBoundsCenterOffsetX(unit, sx) or 0
            local ax = (a.promoteVis and a.promoteVis.prevX) or (a.x or 0)
            local ay = (a.promoteVis and a.promoteVis.prevY) or (a.y or 0)
            local dx = math.floor(ax - drawW * 0.5 + flareOff - magnusOff)
            local dy = math.floor(ay - aSize / 2)
            if isMagnusNow then
              local sx0 = math.floor(ax - aSize / 2)
              local sy0 = math.floor(ay - aSize / 2)
              local widthOff = math.floor((aSize - drawW) / 2 + 0.5)
              dx = sx0 + widthOff - magnusOff
              local footY = sy0 + aSize
              local footOff = getStableBoundsFootOffsetY(unit, sy)
              if footOff then
                dy = math.floor(footY - footOff + 0.5)
              else
                dy = sy0
              end
              local offX, offY = getMagnusSpriteOffset(ui, math.abs(sx))
              dx = dx + offX
              dy = dy + offY
            elseif isRiceNow then
              local sx0 = math.floor(ax - aSize / 2)
              local sy0 = math.floor(ay - aSize / 2)
              local widthOff = math.floor((aSize - drawW) / 2 + 0.5)
              local riceOff = getStableBoundsCenterOffsetX(unit, math.abs(sx))
              dx = sx0 + widthOff - riceOff
              local footY = sy0 + aSize
              local footOff = getStableBoundsFootOffsetY(unit, sy)
              if footOff then
                dy = math.floor(footY - footOff + 0.5)
              else
                dy = sy0
              end
              local offX = select(1, getRiceSpriteOffset(math.abs(sx)))
              dx = dx + offX
            end
            -- Per-entity hit shake (horizontal), 2px for ~110ms eased out
            if a.hitShake and a.hitShake.t and a.hitShake.dur then
              local u = math.max(0, math.min(1, (a.hitShake.t or 0) / (a.hitShake.dur or 0.11)))
              local amp = math.floor((((a.hitShake.amp or 2) * (1 - u)) + 0.5))
              if amp > 0 then
                local togg = (math.floor((a.hitShake.t or 0) * 60) % 2 == 0) and -1 or 1
                dx = dx + amp * togg
              end
            end
            local sprCx = dx + (unit.frameW * sx) * 0.5
            local sprCy = dy + (unit.frameH * sy) * 0.5
            drawSpawnVFXUnder(a, aSize, spPhase, spU, spData, sprCx, sprCy)
            love.graphics.setColor(1, 1, 1, spAlpha)
            drawGradeSilhouetteGlow(ui, a, unit.image, quad, dx, dy, sx, sy)
            -- Base sprite with conditional judgement tint
            drawUnitWithGradeColor(ui, a, unit.image, quad, dx, dy, sx, sy, 0, 0.55, battlefield)
            drawGradeSpriteGlaze(ui, a, unit.image, quad, dx, dy, sx, sy)
            drawLegendarySpriteEffects(ui, a, unit.image, quad, dx, dy, sx, sy)
            -- Jackpot rainbow overlay (subtle, masked)
            do
              local isFoil = (a and a.jackpot5th) == true
              if isFoil and unit and unit.image and quad then
                local cfg = (ui and ui.battle and (ui.battle.jackpotFoil or ui.battle.jackpotRainbow)) or {}
                local alpha = (cfg.alpha ~= nil) and cfg.alpha or 0.32
                if alpha > 0 then
                  local sh = getPrismFoilShader()
                  love.graphics.setShader(sh)
                  local ang = ((cfg.angleDeg or 20) * math.pi / 180)
                  local dirx, diry = math.cos(ang), math.sin(ang)
                  local cycleSec = (cfg.cycleSec or 4.0)
                  sh:send('u_time', getPhasedSweepTime(love.timer.getTime(), a, cycleSec))
                  sh:send('u_alpha', alpha)
                  sh:send('u_dir', { dirx, diry })
                  sh:send('u_cycle', cycleSec)
                  sh:send('u_scale', (cfg.scale or 2.5))
                  local grain = cfg.grain or {}
                  local film = cfg.film or {}
                  sh:send('u_grainScale', (grain.scale or 3.0))
                  sh:send('u_grainAmp', (grain.amp or 0.20))
                  sh:send('u_filmFreq', (film.freq or 2.0))
                  sh:send('u_filmAmp', (film.amp or 0.25))
                  sh:send('u_specular', (cfg.specular or 0.35))
                  sh:send('u_fresnelPow', (cfg.fresnelPow or 2.5))
                  sh:send('u_colorGain', (cfg.colorGain or 1.0))
                  sh:send('u_saturation', (cfg.saturation or 1.0))
                  sh:send('u_mixBP', (cfg.mixBP or 0.55))
                  -- Send local frame UVs so gradient flows across the sprite consistently (battle parity with spin)
                  do
                    local qx, qy, qw, qh = quad:getViewport()
                    local iw, ih = unit.image:getWidth(), unit.image:getHeight()
                    local minU = (iw > 0) and (qx / iw) or 0
                    local minV = (ih > 0) and (qy / ih) or 0
                    local sizeU = (iw > 0) and (qw / iw) or 0
                    local sizeV = (ih > 0) and (qh / ih) or 0
                    sh:send('u_frameUV', { minU, minV, sizeU, sizeV })
                  end
                  love.graphics.setColor(1, 1, 1, 1)
                  local oldBlend = love.graphics.getBlendMode()
                  love.graphics.setBlendMode('add', 'alphamultiply')
                  love.graphics.draw(unit.image, quad, dx, dy, 0, sx, sy)
                  love.graphics.setBlendMode(oldBlend)
                  love.graphics.setShader()
                end
              end
            end
            drawPrimeStrengthBeam(a, unit, quad, dx, dy, sx, sy, aSize, battlefield)
            drawForestFragmentBeam(a, unit, quad, dx, dy, sx, sy, aSize, battlefield)
            drawBrickShieldBeam(a, unit, quad, dx, dy, sx, sy, aSize, battlefield)
            drawSpawnVFXOver(a, unit, quad, dx, dy, aSize, sx, sy, spPhase, spU, spData, sprCx, sprCy)
            drawFortifyPulseOutline(ui, a, unit, animName, frame, dx, dy, sx, sy)
            drawBraceChargeEffect(ui, a, unit, animName, frame, dx, dy, sx, sy)
            drawRelentlessEffect(ui, a, unit, animName, frame, dx, dy, sx, sy)
            -- Dark Harvest self glow (purple tint overlay, very brief)
            if a.dhGlow and a.dhGlow.t and a.dhGlow.dur then
              local u = math.max(0, math.min(1, (a.dhGlow.t or 0) / (a.dhGlow.dur or 0.12)))
              local alpha = (1 - u) * 0.55
              if alpha > 0.01 then
                local col = (a.dhGlow.color or (ui and ui.battle and ui.battle.darkHarvestColor)) or { 0.70, 0.40, 1.00 }
                local sh = getAlphaMaskTintShader()
                love.graphics.setShader(sh)
                sh:send('u_tint', { col[1] or 0.7, col[2] or 0.4, col[3] or 1.0 })
                sh:send('u_alpha', alpha)
                love.graphics.setColor(1, 1, 1, spAlpha)
                -- Apply judgement tint beneath iron outline
                drawUnitWithGradeColor(ui, a, unit.image, quad, dx, dy, sx, sy, 0, 0.58, battlefield)
                love.graphics.setShader()
              end
            end
            -- Heal sprite effect; fallback to the old tiny plus only if shaders are unavailable.
            if a.healPlus and a.healPlus.t and a.healPlus.dur then
              if not _G.__slotDrawHealSpriteTint(a, unit, quad, dx, dy, sx, sy) then
                local u = math.max(0, math.min(1, (a.healPlus.t or 0) / (a.healPlus.dur or 0.14)))
                local alpha = math.pow(1 - u, 1.5)
                local cx = math.floor(a.x + 0.5)
                local cy = dy + math.floor(unit.frameH * sy * 0.38)
                local drift = (a.healPlus and a.healPlus.drift) or 3
                cy = cy - math.floor(drift * math.pow(u, 0.7) + 0.5) -- eased upward drift
                local unitPix = math.max(1, math.floor(math.abs(sx) + 0.5))
                if a.healPlus.scaleMul then unitPix = math.max(1, math.floor(unitPix * a.healPlus.scaleMul + 0.5)) end
                drawTinyPlus(cx, cy, unitPix, { 0.55, 0.95, 0.70 }, alpha)
              end
            end
            if a.hitFlash and a.hitFlash.t and a.hitFlash.dur then
              local u = math.max(0, math.min(1, a.hitFlash.t / a.hitFlash.dur))
              local intensity = (1 - u) * (ui.battle.hitFlashMaxAlpha or 0.6)
              if intensity > 0.001 then
                local sh = getWhiteFlashShader()
                love.graphics.setShader(sh)
                sh:send("u_intensity", intensity)
                love.graphics.draw(unit.image, quad, dx, dy, 0, sx, sy)
                love.graphics.setShader()
              end
            end

            -- Promotion climax overlay synced with aura timing (ramps up until aura ends)
            if a.promoteVis then
              local sh = getWhiteFlashShader()
              local u = clamp((a.promoteVis.t or 0) / (a.promoteVis.dur or 1.8), 0, 1)
              local maxA = (ui and ui.battle and ui.battle.promoteClimaxMaxAlpha) or 0.85
              local intensity = math.sin(u * math.pi) * maxA
              if intensity > 0.001 then
                love.graphics.setShader(sh)
                sh:send('u_intensity', intensity)
                love.graphics.setColor(1, 1, 1, 1)
                local adx, ady, asx, asy, aox, aoy = applyFacing(a, quad, dx, dy, sx, sy)
                love.graphics.draw(unit.image, quad, adx, ady, 0, asx, asy, aox, aoy)
                love.graphics.setShader()
              end
            end
            -- Draw promotion beam/aura on top of the unit (in front)
            if a.promoteVis then
              local yoff = (ui.battle and ui.battle.shadow and ui.battle.shadow.yOffsetPx) or 0
              local wpx, hpx = getShadowSize(unit)
              local pixScale = math.abs(sx)
              local cx = math.floor(dx + (unit.frameW * sx) * 0.5 + 0.5)
              local footY = math.floor(dy + (unit.frameH * sy) + 0.5)
              drawPromoteBeam(cx, footY, aSize, a.promoteVis, (a.rank or 1),
                { w = wpx, h = hpx, s = pixScale, yoff = yoff })
            end
            --[[
            if ui.tooltip and ui.tooltip.isHighlighted and ui.tooltip:isHighlighted('ally', a) then
              local oc = getHoverOutlineColorForEntity(ui, a)
              ui.tooltip:drawOutlineSprite(unit, animName, frame, dx, dy, sx, sy, oc, nil, a)
            end
            ]]
            drawn = true
          end
        elseif a.sym == 'A' and assets and assets.units and (assets.units.MiniArcherMan or assets.units.MiniArcherMan02 or assets.units.MiniArcherMan03) then
          local unit
          if a.subclassKey and assets.units[a.subclassKey] then
            unit = assets.units[a.subclassKey]
          elseif a.subclassName and assets.units[a.subclassName] then
            unit = assets.units[a.subclassName]
          else
            unit = getUnitForSymbol(assets, 'A', a.rank)
          end
          local animName = (a.anim and a.anim.name) or 'idle'
          if forceDeath then animName = 'death' end
          local animDef = unit.animations[animName] or unit.animations.idle
          local frame = (a.anim and a.anim.frame) or 1
          frame = math.max(1, math.min(frame, animDef.frames))
          local quad = unit.quads[animName] and unit.quads[animName][frame]
          if quad then
            local sx, sy = getUniformUnitScale(aSize, unit)
            -- (shadow drawn in global shadow pass)
            local spAlpha, spPhase, spU, spData = getSpawnVFXInfo(a)
            local flareOff = 0
            local dx = math.floor(a.x - aSize / 2 + flareOff)
            local dy = math.floor(a.y - aSize / 2)
            if a.hitShake and a.hitShake.t and a.hitShake.dur then
              local u = math.max(0, math.min(1, (a.hitShake.t or 0) / (a.hitShake.dur or 0.11)))
              local amp = math.floor((((a.hitShake.amp or 2) * (1 - u)) + 0.5))
              if amp > 0 then
                local togg = (math.floor((a.hitShake.t or 0) * 60) % 2 == 0) and -1 or 1
                dx = dx + amp * togg
              end
            end
            local sprCx = dx + (unit.frameW * sx) * 0.5
            local sprCy = dy + (unit.frameH * sy) * 0.5
            drawSpawnVFXUnder(a, aSize, spPhase, spU, spData, sprCx, sprCy)
            love.graphics.setColor(1, 1, 1, spAlpha)
            drawGradeSilhouetteGlow(ui, a, unit.image, quad, dx, dy, sx, sy)
            -- Standard archer draw (centralized judgement tint application)
            drawUnitWithGradeColor(ui, a, unit.image, quad, dx, dy, sx, sy, 0, 0.52, battlefield)
            drawGradeSpriteGlaze(ui, a, unit.image, quad, dx, dy, sx, sy)
            drawLegendarySpriteEffects(ui, a, unit.image, quad, dx, dy, sx, sy)
            do
              local isFoil = (a and a.jackpot5th) == true
              if isFoil and unit and unit.image and quad then
                local cfg = (ui and ui.battle and (ui.battle.jackpotFoil or ui.battle.jackpotRainbow)) or {}
                local alpha = (cfg.alpha ~= nil) and cfg.alpha or 0.32
                if alpha > 0 then
                  local sh = getPrismFoilShader()
                  love.graphics.setShader(sh)
                  local ang = ((cfg.angleDeg or 20) * math.pi / 180)
                  local dirx, diry = math.cos(ang), math.sin(ang)
                  local cycleSec = (cfg.cycleSec or 4.0)
                  sh:send('u_time', getPhasedSweepTime(love.timer.getTime(), a, cycleSec))
                  sh:send('u_alpha', alpha)
                  sh:send('u_dir', { dirx, diry })
                  sh:send('u_cycle', cycleSec)
                  sh:send('u_scale', (cfg.scale or 2.5))
                  local grain = cfg.grain or {}
                  local film = cfg.film or {}
                  sh:send('u_grainScale', (grain.scale or 3.0))
                  sh:send('u_grainAmp', (grain.amp or 0.20))
                  sh:send('u_filmFreq', (film.freq or 2.0))
                  sh:send('u_filmAmp', (film.amp or 0.25))
                  sh:send('u_specular', (cfg.specular or 0.35))
                  sh:send('u_fresnelPow', (cfg.fresnelPow or 2.5))
                  sh:send('u_colorGain', (cfg.colorGain or 1.0))
                  sh:send('u_saturation', (cfg.saturation or 1.0))
                  sh:send('u_mixBP', (cfg.mixBP or 0.55))
                  -- Send local frame UVs for consistent on-sprite gradient
                  do
                    local qx, qy, qw, qh = quad:getViewport()
                    local iw, ih = unit.image:getWidth(), unit.image:getHeight()
                    local minU = (iw > 0) and (qx / iw) or 0
                    local minV = (ih > 0) and (qy / ih) or 0
                    local sizeU = (iw > 0) and (qw / iw) or 0
                    local sizeV = (ih > 0) and (qh / ih) or 0
                    sh:send('u_frameUV', { minU, minV, sizeU, sizeV })
                  end
                  love.graphics.setColor(1, 1, 1, 1)
                  local oldBlend = love.graphics.getBlendMode()
                  love.graphics.setBlendMode('add', 'alphamultiply')
                  love.graphics.draw(unit.image, quad, dx, dy, 0, sx, sy)
                  love.graphics.setBlendMode(oldBlend)
                  love.graphics.setShader()
                end
              end
            end
            drawPrimeStrengthBeam(a, unit, quad, dx, dy, sx, sy, aSize, battlefield)
            drawForestFragmentBeam(a, unit, quad, dx, dy, sx, sy, aSize, battlefield)
            drawBrickShieldBeam(a, unit, quad, dx, dy, sx, sy, aSize, battlefield)
            drawSpawnVFXOver(a, unit, quad, dx, dy, aSize, sx, sy, spPhase, spU, spData, sprCx, sprCy)
            drawFortifyPulseOutline(ui, a, unit, animName, frame, dx, dy, sx, sy)
            drawBraceChargeEffect(ui, a, unit, animName, frame, dx, dy, sx, sy)
            drawRelentlessEffect(ui, a, unit, animName, frame, dx, dy, sx, sy)
            if a.dhGlow and a.dhGlow.t and a.dhGlow.dur then
              local u = math.max(0, math.min(1, (a.dhGlow.t or 0) / (a.dhGlow.dur or 0.12)))
              local alpha = (1 - u) * 0.55
              if alpha > 0.01 then
                local col = (a.dhGlow.color or (ui and ui.battle and ui.battle.darkHarvestColor)) or { 0.70, 0.40, 1.00 }
                local sh = getAlphaMaskTintShader()
                love.graphics.setShader(sh)
                sh:send('u_tint', { col[1] or 0.7, col[2] or 0.4, col[3] or 1.0 })
                sh:send('u_alpha', alpha)
                love.graphics.setColor(1, 1, 1, 1)
                love.graphics.draw(unit.image, quad, dx, dy, 0, sx, sy)
                love.graphics.setShader()
              end
            end
            if a.healPlus and a.healPlus.t and a.healPlus.dur then
              if not _G.__slotDrawHealSpriteTint(a, unit, quad, dx, dy, sx, sy) then
                local u = math.max(0, math.min(1, (a.healPlus.t or 0) / (a.healPlus.dur or 0.14)))
                local alpha = math.pow(1 - u, 1.5)
                local cx = math.floor(a.x + 0.5)
                local cy = dy + math.floor(unit.frameH * sy * 0.38)
                local drift = (a.healPlus and a.healPlus.drift) or 3
                cy = cy - math.floor(drift * math.pow(u, 0.7) + 0.5) -- eased upward drift
                local unitPix = math.max(1, math.floor(math.abs(sx) + 0.5))
                if a.healPlus.scaleMul then unitPix = math.max(1, math.floor(unitPix * a.healPlus.scaleMul + 0.5)) end
                drawTinyPlus(cx, cy, unitPix, { 0.55, 0.95, 0.70 }, alpha)
              end
            end
            if a.hitFlash and a.hitFlash.t and a.hitFlash.dur then
              local u = math.max(0, math.min(1, a.hitFlash.t / a.hitFlash.dur))
              local intensity = (1 - u) * (ui.battle.hitFlashMaxAlpha or 0.6)
              if intensity > 0.001 then
                local sh = getWhiteFlashShader()
                love.graphics.setShader(sh)
                sh:send("u_intensity", intensity)
                love.graphics.draw(unit.image, quad, dx, dy, 0, sx, sy)
                love.graphics.setShader()
              end
            end
            -- Promotion climax overlay synced with aura timing (ramps up until aura ends)
            if a.promoteVis then
              local sh = getWhiteFlashShader()
              local u = clamp((a.promoteVis.t or 0) / (a.promoteVis.dur or 1.8), 0, 1)
              local maxA = (ui and ui.battle and ui.battle.promoteClimaxMaxAlpha) or 0.85
              local intensity = math.sin(u * math.pi) * maxA
              if intensity > 0.001 then
                love.graphics.setShader(sh)
                sh:send('u_intensity', intensity)
                love.graphics.setColor(1, 1, 1, 1)
                local adx, ady, asx, asy, aox, aoy = applyFacing(a, quad, dx, dy, sx, sy)
                love.graphics.draw(unit.image, quad, adx, ady, 0, asx, asy, aox, aoy)
                love.graphics.setShader()
              end
            end
            -- Draw promotion beam/aura on top of the unit (in front)
            if a.promoteVis then
              local cx = math.floor(a.x + 0.5)
              local footY = (a.y - aSize / 2) + aSize - 1 + 1
              local yoff = (ui.battle and ui.battle.shadow and ui.battle.shadow.yOffsetPx) or 0
              local wpx, hpx = getShadowSize(unit)
              local pixScale = math.abs(sx)
              drawPromoteBeam(cx, footY, aSize, a.promoteVis, (a.rank or 1),
                { w = wpx, h = hpx, s = pixScale, yoff = yoff })
            end
            --[[
            if ui.tooltip and ui.tooltip.isHighlighted and ui.tooltip:isHighlighted('ally', a) then
              local oc = getHoverOutlineColorForEntity(ui, a)
              ui.tooltip:drawOutlineSprite(unit, animName, frame, dx, dy, sx, sy, oc, nil, a)
            end
            ]]
            drawn = true
          end
        elseif a.sym == 'M' and assets and assets.units and (assets.units.MiniMage or assets.units['암흑술사'] or assets.units['현자 엘프']) then
          local unit
          if a.subclassKey and assets.units[a.subclassKey] then
            unit = assets.units[a.subclassKey]
          elseif a.subclassName and assets.units[a.subclassName] then
            unit = assets.units[a.subclassName]
          elseif a.subclass and assets.units[a.subclass] then
            unit = assets.units[a.subclass]
          else
            unit = getUnitForSymbol(assets, 'M', a.rank)
          end
          local animName = (a.anim and a.anim.name) or 'idle'
          if forceDeath then animName = 'death' end
          local animDef = unit.animations[animName] or unit.animations.idle
          local frame = (a.anim and a.anim.frame) or 1
          frame = math.max(1, math.min(frame, animDef.frames))
          local quad = unit.quads[animName] and unit.quads[animName][frame]
          if quad then
            local sx, sy, dx, dy
            -- Special handling for 40x40+ mage sprites (e.g. Necro Lord) to keep pixel scaling crisp.
            if (unit.frameW and unit.frameW >= 40) or (unit.frameH and unit.frameH >= 40) then
              local ideal = aSize / (unit.frameW > 0 and unit.frameW or 32)
              local qScale
              if (unit.frameW and unit.frameW >= 48) or (unit.frameH and unit.frameH >= 48) then
                qScale = math.max(1, math.ceil(ideal - 1e-6))
              else
                qScale = math.max(1, math.floor(ideal + 0.5))
              end
              sx = qScale
              sy = qScale
              local drawW = unit.frameW * sx
              local drawH = unit.frameH * sy
              dx = math.floor(a.x - drawW / 2)
              dy = math.floor(a.y - aSize / 2) + aSize - drawH
            else
              sx, sy = getUniformUnitScale(aSize, unit)
              dx = math.floor(a.x - aSize / 2)
              dy = math.floor(a.y - aSize / 2)
            end
            -- (shadow drawn in global shadow pass)
            local spAlpha, spPhase, spU, spData = getSpawnVFXInfo(a)
            if a.hitShake and a.hitShake.t and a.hitShake.dur then
              local u = math.max(0, math.min(1, (a.hitShake.t or 0) / (a.hitShake.dur or 0.11)))
              local amp = math.floor((((a.hitShake.amp or 2) * (1 - u)) + 0.5))
              if amp > 0 then
                local togg = (math.floor((a.hitShake.t or 0) * 60) % 2 == 0) and -1 or 1
                dx = dx + amp * togg
              end
            end
            local sprCx = dx + (unit.frameW * sx) * 0.5
            local sprCy = dy + (unit.frameH * sy) * 0.5
            drawSpawnVFXUnder(a, aSize, spPhase, spU, spData, sprCx, sprCy)
            love.graphics.setColor(1, 1, 1, spAlpha)
            drawGradeSilhouetteGlow(ui, a, unit.image, quad, dx, dy, sx, sy)
            do
              drawUnitWithGradeColor(ui, a, unit.image, quad, dx, dy, sx, sy, 0, 0.52, battlefield)
            end
            drawGradeSpriteGlaze(ui, a, unit.image, quad, dx, dy, sx, sy)
            drawLegendarySpriteEffects(ui, a, unit.image, quad, dx, dy, sx, sy)
            -- Prism foil overlay for Mage (matching W/A/S pattern)
            do
              local isFoil = (a and a.jackpot5th) == true
              if isFoil and unit and unit.image and quad then
                local cfg = (ui and ui.battle and (ui.battle.jackpotFoil or ui.battle.jackpotRainbow)) or {}
                local alpha = (cfg.alpha ~= nil) and cfg.alpha or 0.32
                if alpha > 0 then
                  local sh = getPrismFoilShader()
                  love.graphics.setShader(sh)
                  local ang = ((cfg.angleDeg or 20) * math.pi / 180)
                  local dirx, diry = math.cos(ang), math.sin(ang)
                  local cycleSec = (cfg.cycleSec or 4.0)
                  sh:send('u_time', getPhasedSweepTime(love.timer.getTime(), a, cycleSec))
                  sh:send('u_alpha', alpha)
                  sh:send('u_dir', { dirx, diry })
                  sh:send('u_cycle', cycleSec)
                  sh:send('u_scale', (cfg.scale or 2.5))
                  local grain = cfg.grain or {}
                  local film = cfg.film or {}
                  sh:send('u_grainScale', (grain.scale or 3.0))
                  sh:send('u_grainAmp', (grain.amp or 0.20))
                  sh:send('u_filmFreq', (film.freq or 2.0))
                  sh:send('u_filmAmp', (film.amp or 0.25))
                  sh:send('u_specular', (cfg.specular or 0.35))
                  sh:send('u_fresnelPow', (cfg.fresnelPow or 2.5))
                  sh:send('u_colorGain', (cfg.colorGain or 1.0))
                  sh:send('u_saturation', (cfg.saturation or 1.0))
                  sh:send('u_mixBP', (cfg.mixBP or 0.55))
                  -- Send local frame UVs for consistent on-sprite gradient
                  do
                    local qx, qy, qw, qh = quad:getViewport()
                    local iw, ih = unit.image:getWidth(), unit.image:getHeight()
                    local minU = (iw > 0) and (qx / iw) or 0
                    local minV = (ih > 0) and (qy / ih) or 0
                    local sizeU = (iw > 0) and (qw / iw) or 0
                    local sizeV = (ih > 0) and (qh / ih) or 0
                    sh:send('u_frameUV', { minU, minV, sizeU, sizeV })
                  end
                  love.graphics.setColor(1, 1, 1, 1)
                  local oldBlend = love.graphics.getBlendMode()
                  love.graphics.setBlendMode('add', 'alphamultiply')
                  love.graphics.draw(unit.image, quad, dx, dy, 0, sx, sy)
                  love.graphics.setBlendMode(oldBlend)
                  love.graphics.setShader()
                end
              end
            end
            drawPrimeStrengthBeam(a, unit, quad, dx, dy, sx, sy, aSize, battlefield)
            drawForestFragmentBeam(a, unit, quad, dx, dy, sx, sy, aSize, battlefield)
            drawBrickShieldBeam(a, unit, quad, dx, dy, sx, sy, aSize, battlefield)
            drawSpawnVFXOver(a, unit, quad, dx, dy, aSize, sx, sy, spPhase, spU, spData, sprCx, sprCy)
            drawFortifyPulseOutline(ui, a, unit, animName, frame, dx, dy, sx, sy)
            drawBraceChargeEffect(ui, a, unit, animName, frame, dx, dy, sx, sy)
            drawRelentlessEffect(ui, a, unit, animName, frame, dx, dy, sx, sy)
            -- Class-specific overlays (reuse existing effects when present)
            if a.dhGlow and a.dhGlow.t and a.dhGlow.dur then
              local u = math.max(0, math.min(1, (a.dhGlow.t or 0) / (a.dhGlow.dur or 0.12)))
              local alpha = (1 - u) * 0.55
              if alpha > 0.01 then
                local col = (a.dhGlow.color or (ui and ui.battle and ui.battle.darkHarvestColor)) or { 0.70, 0.40, 1.00 }
                local sh = getAlphaMaskTintShader()
                love.graphics.setShader(sh)
                sh:send('u_tint', { col[1] or 0.7, col[2] or 0.4, col[3] or 1.0 })
                sh:send('u_alpha', alpha)
                love.graphics.setColor(1, 1, 1, 1)
                love.graphics.draw(unit.image, quad, dx, dy, 0, sx, sy)
                love.graphics.setShader()
              end
            end
            if a.healPlus and a.healPlus.t and a.healPlus.dur then
              if not _G.__slotDrawHealSpriteTint(a, unit, quad, dx, dy, sx, sy) then
                local u = math.max(0, math.min(1, (a.healPlus.t or 0) / (a.healPlus.dur or 0.14)))
                local alpha = math.pow(1 - u, 1.5)
                local cx = math.floor(a.x + 0.5)
                local cy = dy + math.floor(unit.frameH * sy * 0.38)
                local drift = (a.healPlus and a.healPlus.drift) or 3
                cy = cy - math.floor(drift * math.pow(u, 0.7) + 0.5) -- eased upward drift
                local unitPix = math.max(1, math.floor(math.abs(sx) + 0.5))
                if a.healPlus.scaleMul then unitPix = math.max(1, math.floor(unitPix * a.healPlus.scaleMul + 0.5)) end
                drawTinyPlus(cx, cy, unitPix, { 0.55, 0.95, 0.70 }, alpha)
              end
            end
            if a.hitFlash and a.hitFlash.t and a.hitFlash.dur then
              local u = math.max(0, math.min(1, a.hitFlash.t / a.hitFlash.dur))
              local intensity = (1 - u) * (ui.battle.hitFlashMaxAlpha or 0.6)
              if intensity > 0.001 then
                local sh = getWhiteFlashShader()
                love.graphics.setShader(sh)
                sh:send("u_intensity", intensity)
                love.graphics.draw(unit.image, quad, dx, dy, 0, sx, sy)
                love.graphics.setShader()
              end
            end
            if a.promoteVis then
              local sh = getWhiteFlashShader()
              local u = clamp((a.promoteVis.t or 0) / (a.promoteVis.dur or 1.8), 0, 1)
              local maxA = (ui and ui.battle and ui.battle.promoteClimaxMaxAlpha) or 0.85
              local intensity = math.sin(u * math.pi) * maxA
              if intensity > 0.001 then
                love.graphics.setShader(sh)
                sh:send('u_intensity', intensity)
                love.graphics.setColor(1, 1, 1, 1)
                local adx, ady, asx, asy, aox, aoy = applyFacing(a, quad, dx, dy, sx, sy)
                love.graphics.draw(unit.image, quad, adx, ady, 0, asx, asy, aox, aoy)
                love.graphics.setShader()
              end
            end
            if a.promoteVis then
              local cx = math.floor(a.x + 0.5)
              local footY = (a.y - aSize / 2) + aSize - 1 + 1
              local yoff = (ui.battle and ui.battle.shadow and ui.battle.shadow.yOffsetPx) or 0
              local wpx, hpx = getShadowSize(unit)
              local pixScale = math.abs(sx)
              drawPromoteBeam(cx, footY, aSize, a.promoteVis, (a.rank or 1),
                { w = wpx, h = hpx, s = pixScale, yoff = yoff })
            end
            --[[
            if ui.tooltip and ui.tooltip.isHighlighted and ui.tooltip:isHighlighted('ally', a) then
              local oc = getHoverOutlineColorForEntity(ui, a)
              ui.tooltip:drawOutlineSprite(unit, animName, frame, dx, dy, sx, sy, oc, nil, a)
            end
            ]]
            drawn = true
          end
        elseif a.sym == 'D' and assets and assets.units and assets.units['결투사'] then
          local unit
          if a.subclassKey and assets.units[a.subclassKey] then
            unit = assets.units[a.subclassKey]
          elseif a.subclassName and assets.units[a.subclassName] then
            unit = assets.units[a.subclassName]
          elseif a.subclass and assets.units[a.subclass] then
            unit = assets.units[a.subclass]
          else
            unit = getUnitForSymbol(assets, 'D', a.rank, a.subclass or a.subclassName or a.subclassKey, a.grade)
          end
          local animName = (a.anim and a.anim.name) or 'idle'
          if forceDeath then animName = 'death' end
          local animDef = unit.animations[animName] or unit.animations.idle
          local frame = (a.anim and a.anim.frame) or 1
          frame = math.max(1, math.min(frame, animDef.frames))
          local quad = unit.quads[animName] and unit.quads[animName][frame]
          if quad then
            local sx, sy, dx, dy
            -- Special handling for 40x40 units on battlefield
            if (unit.frameW and unit.frameW >= 40) or (unit.frameH and unit.frameH >= 40) then
              local ideal = aSize / (unit.frameW > 0 and unit.frameW or 32)
              local qScale
              if (unit.frameW and unit.frameW >= 48) or (unit.frameH and unit.frameH >= 48) then
                qScale = math.max(1, math.ceil(ideal - 1e-6))
              else
                qScale = math.max(1, math.floor(ideal + 0.5))
              end
              sx = qScale
              sy = qScale
              local drawW = unit.frameW * sx
              local drawH = unit.frameH * sy
              dx = math.floor(a.x - drawW / 2)
              dy = math.floor(a.y - aSize / 2) + aSize - drawH
            else
              sx, sy = getUniformUnitScale(aSize, unit)
              dx = math.floor(a.x - aSize / 2)
              dy = math.floor(a.y - aSize / 2)
            end
            -- (shadow drawn in global shadow pass)
            local spAlpha, spPhase, spU, spData = getSpawnVFXInfo(a)
            if a.hitShake and a.hitShake.t and a.hitShake.dur then
              local u = math.max(0, math.min(1, (a.hitShake.t or 0) / (a.hitShake.dur or 0.11)))
              local amp = math.floor((((a.hitShake.amp or 2) * (1 - u)) + 0.5))
              if amp > 0 then
                local togg = (math.floor((a.hitShake.t or 0) * 60) % 2 == 0) and -1 or 1
                dx = dx + amp * togg
              end
            end
            local sprCx = dx + (unit.frameW * sx) * 0.5
            local sprCy = dy + (unit.frameH * sy) * 0.5
            drawSpawnVFXUnder(a, aSize, spPhase, spU, spData, sprCx, sprCy)
            love.graphics.setColor(1, 1, 1, spAlpha)
            drawGradeSilhouetteGlow(ui, a, unit.image, quad, dx, dy, sx, sy)
            do
              drawUnitWithGradeColor(ui, a, unit.image, quad, dx, dy, sx, sy, 0, 0.52, battlefield)
            end
            drawGradeSpriteGlaze(ui, a, unit.image, quad, dx, dy, sx, sy)
            drawLegendarySpriteEffects(ui, a, unit.image, quad, dx, dy, sx, sy)
            -- Prism foil overlay
            do
              local isFoil = (a and a.jackpot5th) == true
              if isFoil and unit and unit.image and quad then
                local cfg = (ui and ui.battle and (ui.battle.jackpotFoil or ui.battle.jackpotRainbow)) or {}
                local alpha = (cfg.alpha ~= nil) and cfg.alpha or 0.32
                if alpha > 0 then
                  local sh = getPrismFoilShader()
                  love.graphics.setShader(sh)
                  local ang = ((cfg.angleDeg or 20) * math.pi / 180)
                  local dirx, diry = math.cos(ang), math.sin(ang)
                  local cycleSec = (cfg.cycleSec or 4.0)
                  sh:send('u_time', getPhasedSweepTime(love.timer.getTime(), a, cycleSec))
                  sh:send('u_alpha', alpha)
                  sh:send('u_dir', { dirx, diry })
                  sh:send('u_cycle', cycleSec)
                  sh:send('u_scale', (cfg.scale or 2.5))
                  local grain = cfg.grain or {}
                  local film = cfg.film or {}
                  sh:send('u_grainScale', (grain.scale or 3.0))
                  sh:send('u_grainAmp', (grain.amp or 0.20))
                  sh:send('u_filmFreq', (film.freq or 2.0))
                  sh:send('u_filmAmp', (film.amp or 0.25))
                  sh:send('u_specular', (cfg.specular or 0.35))
                  sh:send('u_fresnelPow', (cfg.fresnelPow or 2.5))
                  sh:send('u_colorGain', (cfg.colorGain or 1.0))
                  sh:send('u_saturation', (cfg.saturation or 1.0))
                  sh:send('u_mixBP', (cfg.mixBP or 0.55))
                  do
                    local qx, qy, qw, qh = quad:getViewport()
                    local iw, ih = unit.image:getWidth(), unit.image:getHeight()
                    local minU = (iw > 0) and (qx / iw) or 0
                    local minV = (ih > 0) and (qy / ih) or 0
                    local sizeU = (iw > 0) and (qw / iw) or 0
                    local sizeV = (ih > 0) and (qh / ih) or 0
                    sh:send('u_frameUV', { minU, minV, sizeU, sizeV })
                  end
                  love.graphics.setColor(1, 1, 1, 1)
                  local oldBlend = love.graphics.getBlendMode()
                  love.graphics.setBlendMode('add', 'alphamultiply')
                  love.graphics.draw(unit.image, quad, dx, dy, 0, sx, sy)
                  love.graphics.setBlendMode(oldBlend)
                  love.graphics.setShader()
                end
              end
            end
            drawPrimeStrengthBeam(a, unit, quad, dx, dy, sx, sy, aSize, battlefield)
            drawBrickShieldBeam(a, unit, quad, dx, dy, sx, sy, aSize, battlefield)
            drawSpawnVFXOver(a, unit, quad, dx, dy, aSize, sx, sy, spPhase, spU, spData, sprCx, sprCy)
            drawFortifyPulseOutline(ui, a, unit, animName, frame, dx, dy, sx, sy)
            drawBraceChargeEffect(ui, a, unit, animName, frame, dx, dy, sx, sy)
            drawRelentlessEffect(ui, a, unit, animName, frame, dx, dy, sx, sy)
            if a.healPlus and a.healPlus.t and a.healPlus.dur then
              if not _G.__slotDrawHealSpriteTint(a, unit, quad, dx, dy, sx, sy) then
                local u = math.max(0, math.min(1, (a.healPlus.t or 0) / (a.healPlus.dur or 0.14)))
                local alpha = math.pow(1 - u, 1.5)
                local cx = math.floor(a.x + 0.5)
                local cy = dy + math.floor(unit.frameH * sy * 0.38)
                local drift = (a.healPlus and a.healPlus.drift) or 3
                cy = cy - math.floor(drift * math.pow(u, 0.7) + 0.5) -- eased upward drift
                local unitPix = math.max(1, math.floor(math.abs(sx) + 0.5))
                if a.healPlus.scaleMul then unitPix = math.max(1, math.floor(unitPix * a.healPlus.scaleMul + 0.5)) end
                drawTinyPlus(cx, cy, unitPix, { 0.55, 0.95, 0.70 }, alpha)
              end
            end
            if a.hitFlash and a.hitFlash.t and a.hitFlash.dur then
              local u = math.max(0, math.min(1, a.hitFlash.t / a.hitFlash.dur))
              local intensity = (1 - u) * (ui.battle.hitFlashMaxAlpha or 0.6)
              if intensity > 0.001 then
                local sh = getWhiteFlashShader()
                love.graphics.setShader(sh)
                sh:send("u_intensity", intensity)
                love.graphics.draw(unit.image, quad, dx, dy, 0, sx, sy)
                love.graphics.setShader()
              end
            end
            if a.promoteVis then
              local sh = getWhiteFlashShader()
              local u = clamp((a.promoteVis.t or 0) / (a.promoteVis.dur or 1.8), 0, 1)
              local maxA = (ui and ui.battle and ui.battle.promoteClimaxMaxAlpha) or 0.85
              local intensity = math.sin(u * math.pi) * maxA
              if intensity > 0.001 then
                love.graphics.setShader(sh)
                sh:send('u_intensity', intensity)
                love.graphics.setColor(1, 1, 1, 1)
                local adx, ady, asx, asy, aox, aoy = applyFacing(a, quad, dx, dy, sx, sy)
                love.graphics.draw(unit.image, quad, adx, ady, 0, asx, asy, aox, aoy)
                love.graphics.setShader()
              end
            end
            if a.promoteVis then
              local cx = math.floor(a.x + 0.5)
              local footY = (a.y - aSize / 2) + aSize - 1 + 1
              local yoff = (ui.battle and ui.battle.shadow and ui.battle.shadow.yOffsetPx) or 0
              local wpx, hpx = getShadowSize(unit)
              local pixScale = math.abs(sx)
              drawPromoteBeam(cx, footY, aSize, a.promoteVis, (a.rank or 1),
                { w = wpx, h = hpx, s = pixScale, yoff = yoff })
            end
            --[[
            if ui.tooltip and ui.tooltip.isHighlighted and ui.tooltip:isHighlighted('ally', a) then
              local oc = getHoverOutlineColorForEntity(ui, a)
              ui.tooltip:drawOutlineSprite(unit, animName, frame, dx, dy, sx, sy, oc, nil, a)
            end
            ]]
            drawn = true
          end
        elseif a.sym == 'H' and assets and assets.units then
          local unit
          if a.subclassKey and assets.units[a.subclassKey] then
            unit = assets.units[a.subclassKey]
          elseif a.subclassName and assets.units[a.subclassName] then
            unit = assets.units[a.subclassName]
          elseif a.subclass and assets.units[a.subclass] then
            unit = assets.units[a.subclass]
          else
            unit = getUnitForSymbol(assets, 'H', a and a.rank)
          end
          unit = unit or assets.units['기병']
          local animName = (a.anim and a.anim.name) or 'idle'
          if forceDeath then animName = 'death' end
          local animDef = unit.animations[animName] or unit.animations.idle
          local frame = (a.anim and a.anim.frame) or 1
          frame = math.max(1, math.min(frame, animDef.frames))
          local quad = unit.quads[animName] and unit.quads[animName][frame]
          if quad then
            local sx, sy = getUniformUnitScale(aSize, unit)
            local spAlpha, spPhase, spU, spData = getSpawnVFXInfo(a)
            local dx = math.floor(a.x - aSize / 2)
            local dy = math.floor(a.y - aSize / 2)
            if a.hitShake and a.hitShake.t and a.hitShake.dur then
              local u = math.max(0, math.min(1, (a.hitShake.t or 0) / (a.hitShake.dur or 0.11)))
              local amp = math.floor((((a.hitShake.amp or 2) * (1 - u)) + 0.5))
              if amp > 0 then
                local togg = (math.floor((a.hitShake.t or 0) * 60) % 2 == 0) and -1 or 1
                dx = dx + amp * togg
              end
            end
            if a._assaultStrikeFlashActive
                and a.skill and (a.skill.kind == 'AssaultStrike' or a.skill.kind == 'FrenziedAssault') then
              local holdT = a._assaultStrikeHoldT or 0
              local beat = math.floor(holdT * 36)
              local jx = ((beat % 4 == 0) and -1) or ((beat % 4 == 2) and 1) or 0
              local jy = ((beat % 6 == 1) and -1) or ((beat % 6 == 4) and 1) or 0
              dx = dx + jx
              dy = dy + jy
            end
            local sprCx = dx + (unit.frameW * sx) * 0.5
            local sprCy = dy + (unit.frameH * sy) * 0.5
            drawSpawnVFXUnder(a, aSize, spPhase, spU, spData, sprCx, sprCy)
            love.graphics.setColor(1, 1, 1, spAlpha)
            drawGradeSilhouetteGlow(ui, a, unit.image, quad, dx, dy, sx, sy)
            -- Base sprite with conditional judgement tint (same pattern as other units)
            drawUnitWithGradeColor(ui, a, unit.image, quad, dx, dy, sx, sy, 0, 0.55, battlefield)
            drawGradeSpriteGlaze(ui, a, unit.image, quad, dx, dy, sx, sy)
            drawLegendarySpriteEffects(ui, a, unit.image, quad, dx, dy, sx, sy)
            do
              local assaultFlash = a._assaultStrikeFlashActive
                  or (a._pendingAssaultStrike and a.skill and
                    (a.skill.kind == 'AssaultStrike' or a.skill.kind == 'FrenziedAssault'))
              if assaultFlash and unit and unit.image and quad then
                local sh = _G.__slotGetCavalryAssaultWeaponShader and _G.__slotGetCavalryAssaultWeaponShader()
                if sh then
                  local holdT = a._assaultStrikeHoldT or 0
                  local pulse = 0.72 + 0.28 * math.sin((love.timer.getTime() or 0) * 13.0 + holdT * 4.0)
                  sh:send('u_alpha', math.max(0.48, pulse))
                  sh:send('u_color', { 1.0, 0.0, 0.0 })
                  if a.skill and a.skill.kind == 'FrenziedAssault' then
                    sh:send('u_palette0', { 122 / 255, 122 / 255, 122 / 255 }) -- #7a7a7a
                    sh:send('u_palette1', { 230 / 255, 182 / 255, 38 / 255 }) -- #e6b626
                    sh:send('u_palette2', { 82 / 255, 82 / 255, 82 / 255 }) -- #525252
                    sh:send('u_palette3', { 184 / 255, 141 / 255, 11 / 255 }) -- #b88d0b
                  else
                    sh:send('u_palette0', { 105 / 255, 103 / 255, 103 / 255 }) -- #696767
                    sh:send('u_palette1', { 139 / 255, 138 / 255, 138 / 255 }) -- #8b8a8a
                    sh:send('u_palette2', { 170 / 255, 168 / 255, 168 / 255 }) -- #aaa8a8
                    sh:send('u_palette3', { 128 / 255, 128 / 255, 128 / 255 }) -- #808080
                  end
                  love.graphics.setShader(sh)
                  local oldBlend = love.graphics.getBlendMode()
                  love.graphics.setBlendMode('alpha', 'alphamultiply')
                  love.graphics.setColor(1, 1, 1, 1)
                  local fdx, fdy, fsx, fsy, fox, foy = applyFacing(a, quad, dx, dy, sx, sy)
                  love.graphics.draw(unit.image, quad, fdx, fdy, 0, fsx, fsy, fox, foy)
                  love.graphics.setBlendMode(oldBlend)
                  love.graphics.setShader()
                end
              end
            end
            do
              local highElfBarrierFlash = a.skill and a.skill.kind == 'AssaultBarrier'
                  and (a.skill.state == 'active' or a._pendingAssaultGuard)
              if highElfBarrierFlash and unit and unit.image and quad then
                local sh = _G.__slotGetHighElfBarrierPaletteFlashShader
                    and _G.__slotGetHighElfBarrierPaletteFlashShader()
                if sh then
                  local t = love.timer.getTime() or 0
                  local holdT = a._assaultGuardHoldT or 0
                  local flicker = 0.5 + 0.5 * math.sin(t * 10.0 + holdT * 4.0)
                  local alpha = 0.24 + 0.66 * flicker
                  love.graphics.setShader(sh)
                  sh:send('u_target', { 43 / 255, 41 / 255, 40 / 255 })
                  sh:send('u_flash', { 1.0, 0.97, 0.78 })
                  sh:send('u_tolerance', 0.018)
                  sh:send('u_alpha', alpha)
                  love.graphics.setColor(1, 1, 1, 1)
                  local fdx, fdy, fsx, fsy, fox, foy = applyFacing(a, quad, dx, dy, sx, sy)
                  love.graphics.draw(unit.image, quad, fdx, fdy, 0, fsx, fsy, fox, foy)
                  love.graphics.setShader()
                end
              end
            end
            -- Elf Cavalry Wind Sprint active: apply dark outline pulse (#2b2928)
            do
              local windActive = a.skill and a.skill.kind == 'WindSprint' and a.skill.active == true
              if windActive and unit and unit.image and quad then
                local sh = getGoldOutlinePulseShader()
                love.graphics.setShader(sh)
                sh:send('u_lumaThresh', 0.25)
                sh:send('u_time', getShaderTime())
                sh:send('u_freq', 3.0)
                -- Base: #2b2928 (0.17, 0.16, 0.16)
                -- Peak: High contrast bright warm grey for strong pulse visibility
                sh:send('u_base', { 0.17, 0.16, 0.16 })
                sh:send('u_peak', { 0.80, 0.75, 0.75 })
                love.graphics.setColor(1, 1, 1, 1)
                love.graphics.draw(unit.image, quad, dx, dy, 0, sx, sy)
                love.graphics.setShader()
              end
            end
            do
              local isFoil = (a and a.jackpot5th) == true
              if isFoil and unit and unit.image and quad then
                local cfg = (ui and ui.battle and (ui.battle.jackpotFoil or ui.battle.jackpotRainbow)) or {}
                local alpha = (cfg.alpha ~= nil) and cfg.alpha or 0.32
                if alpha > 0 then
                  local sh = getPrismFoilShader()
                  love.graphics.setShader(sh)
                  local ang = ((cfg.angleDeg or 20) * math.pi / 180)
                  local dirx, diry = math.cos(ang), math.sin(ang)
                  local cycleSec = (cfg.cycleSec or 4.0)
                  sh:send('u_time', getPhasedSweepTime(love.timer.getTime(), a, cycleSec))
                  sh:send('u_alpha', alpha)
                  sh:send('u_dir', { dirx, diry })
                  sh:send('u_cycle', cycleSec)
                  sh:send('u_scale', (cfg.scale or 2.5))
                  local grain = cfg.grain or {}
                  local film = cfg.film or {}
                  sh:send('u_grainScale', (grain.scale or 3.0))
                  sh:send('u_grainAmp', (grain.amp or 0.20))
                  sh:send('u_filmFreq', (film.freq or 2.0))
                  sh:send('u_filmAmp', (film.amp or 0.25))
                  sh:send('u_specular', (cfg.specular or 0.35))
                  sh:send('u_fresnelPow', (cfg.fresnelPow or 2.5))
                  sh:send('u_colorGain', (cfg.colorGain or 1.0))
                  sh:send('u_saturation', (cfg.saturation or 1.0))
                  sh:send('u_mixBP', (cfg.mixBP or 0.55))
                  do
                    local qx, qy, qw, qh = quad:getViewport()
                    local iw, ih = unit.image:getWidth(), unit.image:getHeight()
                    local minU = (iw > 0) and (qx / iw) or 0
                    local minV = (ih > 0) and (qy / ih) or 0
                    local sizeU = (iw > 0) and (qw / iw) or 0
                    local sizeV = (ih > 0) and (qh / ih) or 0
                    sh:send('u_frameUV', { minU, minV, sizeU, sizeV })
                  end
                  love.graphics.setColor(1, 1, 1, 1)
                  local oldBlend = love.graphics.getBlendMode()
                  love.graphics.setBlendMode('add', 'alphamultiply')
                  love.graphics.draw(unit.image, quad, dx, dy, 0, sx, sy)
                  love.graphics.setBlendMode(oldBlend)
                  love.graphics.setShader()
                end
              end
            end
            drawPrimeStrengthBeam(a, unit, quad, dx, dy, sx, sy, aSize, battlefield)
            drawForestFragmentBeam(a, unit, quad, dx, dy, sx, sy, aSize, battlefield)
            drawBrickShieldBeam(a, unit, quad, dx, dy, sx, sy, aSize, battlefield)
            drawSpawnVFXOver(a, unit, quad, dx, dy, aSize, sx, sy, spPhase, spU, spData, sprCx, sprCy)
            drawFortifyPulseOutline(ui, a, unit, animName, frame, dx, dy, sx, sy)
            drawBraceChargeEffect(ui, a, unit, animName, frame, dx, dy, sx, sy)
            drawRelentlessEffect(ui, a, unit, animName, frame, dx, dy, sx, sy)
            if a.healPlus and a.healPlus.t and a.healPlus.dur then
              if not _G.__slotDrawHealSpriteTint(a, unit, quad, dx, dy, sx, sy) then
                local u = math.max(0, math.min(1, (a.healPlus.t or 0) / (a.healPlus.dur or 0.14)))
                local alpha = math.pow(1 - u, 1.5)
                local cx = math.floor(a.x + 0.5)
                local cy = dy + math.floor(unit.frameH * sy * 0.38)
                local drift = (a.healPlus and a.healPlus.drift) or 3
                cy = cy - math.floor(drift * math.pow(u, 0.7) + 0.5) -- eased upward drift
                local unitPix = math.max(1, math.floor(math.abs(sx) + 0.5))
                if a.healPlus.scaleMul then unitPix = math.max(1, math.floor(unitPix * a.healPlus.scaleMul + 0.5)) end
                drawTinyPlus(cx, cy, unitPix, { 0.55, 0.95, 0.70 }, alpha)
              end
            end
            if a.hitFlash and a.hitFlash.t and a.hitFlash.dur then
              local u = math.max(0, math.min(1, a.hitFlash.t / a.hitFlash.dur))
              local intensity = (1 - u) * (ui.battle.hitFlashMaxAlpha or 0.6)
              if intensity > 0.001 then
                local sh = getWhiteFlashShader()
                love.graphics.setShader(sh)
                sh:send("u_intensity", intensity)
                love.graphics.draw(unit.image, quad, dx, dy, 0, sx, sy)
                love.graphics.setShader()
              end
            end
            if a.promoteVis then
              local sh = getWhiteFlashShader()
              local u = clamp((a.promoteVis.t or 0) / (a.promoteVis.dur or 1.8), 0, 1)
              local maxA = (ui and ui.battle and ui.battle.promoteClimaxMaxAlpha) or 0.85
              local intensity = math.sin(u * math.pi) * maxA
              if intensity > 0.001 then
                love.graphics.setShader(sh)
                sh:send('u_intensity', intensity)
                love.graphics.setColor(1, 1, 1, 1)
                local adx, ady, asx, asy, aox, aoy = applyFacing(a, quad, dx, dy, sx, sy)
                love.graphics.draw(unit.image, quad, adx, ady, 0, asx, asy, aox, aoy)
                love.graphics.setShader()
              end
            end
            if a.promoteVis then
              local cx = math.floor(a.x + 0.5)
              local footY = (a.y - aSize / 2) + aSize - 1 + 1
              local yoff = (ui.battle and ui.battle.shadow and ui.battle.shadow.yOffsetPx) or 0
              local wpx, hpx = getShadowSize(unit)
              local pixScale = math.abs(sx)
              drawPromoteBeam(cx, footY, aSize, a.promoteVis, (a.rank or 1),
                { w = wpx, h = hpx, s = pixScale, yoff = yoff })
            end
            --[[
            if ui.tooltip and ui.tooltip.isHighlighted and ui.tooltip:isHighlighted('ally', a) then
              local oc = getHoverOutlineColorForEntity(ui, a)
              ui.tooltip:drawOutlineSprite(unit, animName, frame, dx, dy, sx, sy, oc, nil, a)
            end
            ]]
            drawn = true
          end
        elseif a.sym == 'S' and assets and assets.units and (assets.units.MiniSpearMan or assets.units.MiniSpearMan02 or assets.units.MiniSpearMan03) then
          local unit
          if a.subclassKey and assets.units[a.subclassKey] then
            unit = assets.units[a.subclassKey]
          elseif a.subclassName and assets.units[a.subclassName] then
            unit = assets.units[a.subclassName]
          elseif a.subclass and assets.units[a.subclass] then
            unit = assets.units[a.subclass]
          else
            unit = getUnitForSymbol(assets, 'S', a.rank)
          end
          local animName = (a.anim and a.anim.name) or 'idle'
          if forceDeath then animName = 'death' end
          local animDef = unit.animations[animName] or unit.animations.idle
          local frame = (a.anim and a.anim.frame) or 1
          frame = math.max(1, math.min(frame, animDef.frames))
          local quad = unit.quads[animName] and unit.quads[animName][frame]
          if quad then
            local sx, sy = getUniformUnitScale(aSize, unit)
            -- (shadow drawn in global shadow pass)
            local spAlpha, spPhase, spU, spData = getSpawnVFXInfo(a)
            local drawW = (unit.frameW * sx)
            local dx = math.floor(a.x - drawW * 0.5)
            local dy = math.floor(a.y - aSize / 2)
            if a.hitShake and a.hitShake.t and a.hitShake.dur then
              local u = math.max(0, math.min(1, (a.hitShake.t or 0) / (a.hitShake.dur or 0.11)))
              local amp = math.floor((((a.hitShake.amp or 2) * (1 - u)) + 0.5))
              if amp > 0 then
                local togg = (math.floor((a.hitShake.t or 0) * 60) % 2 == 0) and -1 or 1
                dx = dx + amp * togg
              end
            end
            local sprCx = dx + (unit.frameW * sx) * 0.5
            local sprCy = dy + (unit.frameH * sy) * 0.5
            drawSpawnVFXUnder(a, aSize, spPhase, spU, spData, sprCx, sprCy)
            love.graphics.setColor(1, 1, 1, spAlpha)
            drawGradeSilhouetteGlow(ui, a, unit.image, quad, dx, dy, sx, sy)
            do
              drawUnitWithGradeColor(ui, a, unit.image, quad, dx, dy, sx, sy, 0, 0.60, battlefield)
            end
            drawGradeSpriteGlaze(ui, a, unit.image, quad, dx, dy, sx, sy)
            drawLegendarySpriteEffects(ui, a, unit.image, quad, dx, dy, sx, sy)
            do
              local isFoil = (a and a.jackpot5th) == true
              if isFoil and unit and unit.image and quad then
                local cfg = (ui and ui.battle and (ui.battle.jackpotFoil or ui.battle.jackpotRainbow)) or {}
                local alpha = (cfg.alpha ~= nil) and cfg.alpha or 0.32
                if alpha > 0 then
                  local sh = getPrismFoilShader()
                  love.graphics.setShader(sh)
                  local ang = ((cfg.angleDeg or 20) * math.pi / 180)
                  local dirx, diry = math.cos(ang), math.sin(ang)
                  local cycleSec = (cfg.cycleSec or 4.0)
                  sh:send('u_time', getPhasedSweepTime(love.timer.getTime(), a, cycleSec))
                  sh:send('u_alpha', alpha)
                  sh:send('u_dir', { dirx, diry })
                  sh:send('u_cycle', cycleSec)
                  sh:send('u_scale', (cfg.scale or 2.5))
                  local grain = cfg.grain or {}
                  local film = cfg.film or {}
                  sh:send('u_grainScale', (grain.scale or 3.0))
                  sh:send('u_grainAmp', (grain.amp or 0.20))
                  sh:send('u_filmFreq', (film.freq or 2.0))
                  sh:send('u_filmAmp', (film.amp or 0.25))
                  sh:send('u_specular', (cfg.specular or 0.35))
                  sh:send('u_fresnelPow', (cfg.fresnelPow or 2.5))
                  sh:send('u_colorGain', (cfg.colorGain or 1.0))
                  sh:send('u_saturation', (cfg.saturation or 1.0))
                  sh:send('u_mixBP', (cfg.mixBP or 0.55))
                  -- Send local frame UVs for consistent on-sprite gradient
                  do
                    local qx, qy, qw, qh = quad:getViewport()
                    local iw, ih = unit.image:getWidth(), unit.image:getHeight()
                    local minU = (iw > 0) and (qx / iw) or 0
                    local minV = (ih > 0) and (qy / ih) or 0
                    local sizeU = (iw > 0) and (qw / iw) or 0
                    local sizeV = (ih > 0) and (qh / ih) or 0
                    sh:send('u_frameUV', { minU, minV, sizeU, sizeV })
                  end
                  love.graphics.setColor(1, 1, 1, 1)
                  local oldBlend = love.graphics.getBlendMode()
                  love.graphics.setBlendMode('add', 'alphamultiply')
                  love.graphics.draw(unit.image, quad, dx, dy, 0, sx, sy)
                  love.graphics.setBlendMode(oldBlend)
                  love.graphics.setShader()
                end
              end
            end
            drawPrimeStrengthBeam(a, unit, quad, dx, dy, sx, sy, aSize, battlefield)
            drawForestFragmentBeam(a, unit, quad, dx, dy, sx, sy, aSize, battlefield)
            drawBrickShieldBeam(a, unit, quad, dx, dy, sx, sy, aSize, battlefield)
            drawSpawnVFXOver(a, unit, quad, dx, dy, aSize, sx, sy, spPhase, spU, spData, sprCx, sprCy)
            drawFortifyPulseOutline(ui, a, unit, animName, frame, dx, dy, sx, sy)
            drawBraceChargeEffect(ui, a, unit, animName, frame, dx, dy, sx, sy)
            drawRelentlessEffect(ui, a, unit, animName, frame, dx, dy, sx, sy)
            -- Iron Formation active: apply cool steel outline pulse (similar to Archer gold, different colors)
            do
              local ironActive = a.skill and a.skill.kind == 'IronFormation' and a.skill.active == true
              if ironActive and unit and unit.image and quad then
                local sh = getGoldOutlinePulseShader()
                love.graphics.setShader(sh)
                -- Use luma-threshold variant as in Archer branch
                sh:send('u_lumaThresh', 0.25)
                sh:send('u_time', getShaderTime())
                sh:send('u_freq', 1.6)
                -- Steel tone (cool): base and peak colors
                sh:send('u_base', { 0.49, 0.54, 0.58 }) -- ~#7E8A92
                sh:send('u_peak', { 0.81, 0.90, 1.00 }) -- ~#CFE6FF
                love.graphics.setColor(1, 1, 1, 1)
                do
                  drawUnitWithGradeColor(ui, a, unit.image, quad, dx, dy, sx, sy, 0, 0.62, battlefield)
                end
                love.graphics.setShader()
              end
            end
            if a.dhGlow and a.dhGlow.t and a.dhGlow.dur then
              local u = math.max(0, math.min(1, (a.dhGlow.t or 0) / (a.dhGlow.dur or 0.12)))
              local alpha = (1 - u) * 0.55
              if alpha > 0.01 then
                local col = (a.dhGlow.color or (ui and ui.battle and ui.battle.darkHarvestColor)) or { 0.70, 0.40, 1.00 }
                local sh = getAlphaMaskTintShader()
                love.graphics.setShader(sh)
                sh:send('u_tint', { col[1] or 0.7, col[2] or 0.4, col[3] or 1.0 })
                sh:send('u_alpha', alpha)
                love.graphics.setColor(1, 1, 1, 1)
                do
                  drawUnitWithGradeColor(ui, a, unit.image, quad, dx, dy, sx, sy, 0, 0.60, battlefield)
                end
                love.graphics.setShader()
              end
            end
            if a.healPlus and a.healPlus.t and a.healPlus.dur then
              if not _G.__slotDrawHealSpriteTint(a, unit, quad, dx, dy, sx, sy) then
                local u = math.max(0, math.min(1, (a.healPlus.t or 0) / (a.healPlus.dur or 0.14)))
                local alpha = math.pow(1 - u, 1.5)
                local cx = math.floor(a.x + 0.5)
                local cy = dy + math.floor(unit.frameH * sy * 0.38)
                local drift = (a.healPlus and a.healPlus.drift) or 3
                cy = cy - math.floor(drift * math.pow(u, 0.7) + 0.5) -- eased upward drift
                local unitPix = math.max(1, math.floor(math.abs(sx) + 0.5))
                if a.healPlus.scaleMul then unitPix = math.max(1, math.floor(unitPix * a.healPlus.scaleMul + 0.5)) end
                drawTinyPlus(cx, cy, unitPix, { 0.55, 0.95, 0.70 }, alpha)
              end
            end
            if a.hitFlash and a.hitFlash.t and a.hitFlash.dur then
              local u = math.max(0, math.min(1, a.hitFlash.t / a.hitFlash.dur))
              local intensity = (1 - u) * (ui.battle.hitFlashMaxAlpha or 0.6)
              if intensity > 0.001 then
                local sh = getWhiteFlashShader()
                love.graphics.setShader(sh)
                sh:send("u_intensity", intensity)
                love.graphics.draw(unit.image, quad, dx, dy, 0, sx, sy)
                love.graphics.setShader()
              end
            end
            -- Promotion climax overlay synced with aura timing (ramps up until aura ends)
            if a.promoteVis then
              local sh = getWhiteFlashShader()
              local u = clamp((a.promoteVis.t or 0) / (a.promoteVis.dur or 1.8), 0, 1)
              local maxA = (ui and ui.battle and ui.battle.promoteClimaxMaxAlpha) or 0.85
              local intensity = math.sin(u * math.pi) * maxA
              if intensity > 0.001 then
                love.graphics.setShader(sh)
                sh:send('u_intensity', intensity)
                love.graphics.setColor(1, 1, 1, 1)
                local adx, ady, asx, asy, aox, aoy = applyFacing(a, quad, dx, dy, sx, sy)
                love.graphics.draw(unit.image, quad, adx, ady, 0, asx, asy, aox, aoy)
                love.graphics.setShader()
              end
            end
            -- Draw promotion beam/aura on top of the unit (in front)
            if a.promoteVis then
              local cx = math.floor(a.x + 0.5)
              local footY = (a.y - aSize / 2) + aSize - 1 + 1
              local yoff = (ui.battle and ui.battle.shadow and ui.battle.shadow.yOffsetPx) or 0
              local wpx, hpx = getShadowSize(unit)
              local pixScale = math.abs(sx)
              drawPromoteBeam(cx, footY, aSize, a.promoteVis, (a.rank or 1),
                { w = wpx, h = hpx, s = pixScale, yoff = yoff })
            end
            --[[
            if ui.tooltip and ui.tooltip.isHighlighted and ui.tooltip:isHighlighted('ally', a) then
              local oc = getHoverOutlineColorForEntity(ui, a)
              ui.tooltip:drawOutlineSprite(unit, animName, frame, dx, dy, sx, sy, oc, nil, a)
            end
            ]]
            -- Draw prism foil LAST so it's guaranteed visible regardless of later effect draws
            if _foilNow and unit and unit.image and quad then
              local cfg = (ui and ui.battle and (ui.battle.jackpotFoil or ui.battle.jackpotRainbow)) or {}
              local alpha = (cfg.alpha ~= nil) and cfg.alpha or 0.32
              if alpha > 0 then
                local sh = getPrismFoilShader()
                love.graphics.setShader(sh)
                local ang = ((cfg.angleDeg or 20) * math.pi / 180)
                local dirx, diry = math.cos(ang), math.sin(ang)
                local cycleSec = (cfg.cycleSec or 4.0)
                sh:send('u_time', getPhasedSweepTime(love.timer.getTime(), a, cycleSec))
                sh:send('u_alpha', alpha)
                sh:send('u_dir', { dirx, diry })
                sh:send('u_cycle', cycleSec)
                sh:send('u_scale', (cfg.scale or 2.5))
                local grain = cfg.grain or {}
                local film = cfg.film or {}
                sh:send('u_grainScale', (grain.scale or 3.0))
                sh:send('u_grainAmp', (grain.amp or 0.20))
                sh:send('u_filmFreq', (film.freq or 2.0))
                sh:send('u_filmAmp', (film.amp or 0.25))
                sh:send('u_specular', (cfg.specular or 0.35))
                sh:send('u_fresnelPow', (cfg.fresnelPow or 2.5))
                sh:send('u_colorGain', (cfg.colorGain or 1.0))
                sh:send('u_saturation', (cfg.saturation or 1.0))
                sh:send('u_mixBP', (cfg.mixBP or 0.55))
                -- Send local frame UVs for consistent on-sprite gradient
                do
                  local qx, qy, qw, qh = quad:getViewport()
                  local iw, ih = unit.image:getWidth(), unit.image:getHeight()
                  local minU = (iw > 0) and (qx / iw) or 0
                  local minV = (ih > 0) and (qy / ih) or 0
                  local sizeU = (iw > 0) and (qw / iw) or 0
                  local sizeV = (ih > 0) and (qh / ih) or 0
                  sh:send('u_frameUV', { minU, minV, sizeU, sizeV })
                end
                love.graphics.setColor(1, 1, 1, 1)
                local oldBlend = love.graphics.getBlendMode()
                love.graphics.setBlendMode('add', 'alphamultiply')
                love.graphics.draw(unit.image, quad, dx, dy, 0, sx, sy)
                love.graphics.setBlendMode(oldBlend)
                love.graphics.setShader()
              end
            end
            drawn = true
          end
        elseif assets and assets.units and getUnitForSymbol(assets, a.sym, a.rank) then
          local unit = getUnitForSymbol(assets, a.sym, a.rank)
          local animName = (a.anim and a.anim.name) or "idle"
          if forceDeath then animName = "death" end
          local animDef = unit.animations[animName] or unit.animations.idle
          local frame = (a.anim and a.anim.frame) or 1
          frame = math.max(1, math.min(frame, animDef.frames))
          local quad = unit.quads[animName] and unit.quads[animName][frame]
          if quad then
            -- Fallback/Generic drawing: use integer scale for crispness, ensuring non-standard sprites (e.g. 40x40 Howl Orc) don't squash
            local ideal = aSize / (unit.frameW > 0 and unit.frameW or 32)
            local qScale = math.max(1, math.floor(ideal + 0.5))
            local sx, sy = qScale, qScale
            local drawW = unit.frameW * sx
            local drawH = unit.frameH * sy

            -- Foot-anchored positioning
            local sy0 = math.floor(a.y - aSize / 2)
            local dx = math.floor(a.x - drawW / 2)
            local dy = sy0 + aSize - drawH

            local spAlpha, spPhase, spU, spData = getSpawnVFXInfo(a)
            local sprCx = dx + drawW * 0.5
            local sprCy = dy + drawH * 0.5
            drawSpawnVFXUnder(a, aSize, spPhase, spU, spData, sprCx, sprCy)

            if a.hitShake and a.hitShake.t and a.hitShake.dur then
              local u = math.max(0, math.min(1, (a.hitShake.t or 0) / (a.hitShake.dur or 0.11)))
              local amp = math.floor((((a.hitShake.amp or 2) * (1 - u)) + 0.5))
              if amp > 0 then
                local togg = (math.floor((a.hitShake.t or 0) * 60) % 2 == 0) and -1 or 1
                dx = dx + amp * togg
              end
            end

            love.graphics.setColor(1, 1, 1, spAlpha)
            local adx, ady, asx, asy, aox, aoy = applyFacing(a, quad, dx, dy, sx, sy)
            drawUnitWithGradeColor(ui, a, unit.image, quad, adx, ady, asx, asy, 0, 0.60, battlefield, aox, aoy)

            -- Effects
            drawBraceChargeEffect(ui, a, unit, animName, frame, dx, dy, sx, sy)

            -- Hit Flash Effect
            if a.hitFlash and a.hitFlash.t and a.hitFlash.dur then
              local u = math.max(0, math.min(1, a.hitFlash.t / a.hitFlash.dur))
              local intensity = (1 - u) * (ui.battle.hitFlashMaxAlpha or 0.6)
              if intensity > 0.001 then
                local sh = getWhiteFlashShader()
                love.graphics.setShader(sh)
                sh:send("u_intensity", intensity)
                love.graphics.draw(unit.image, quad, dx, dy, 0, sx, sy)
                love.graphics.setShader()
              end
            end

            drawSpawnVFXOver(a, unit, quad, dx, dy, aSize, sx, sy, spPhase, spU, spData, sprCx, sprCy)
            drawn = true
          end
        end
        if not drawn then
          local spAlpha, spPhase, spU, spData = getSpawnVFXInfo(a)
          drawSpawnVFXUnder(a, aSize, spPhase, spU, spData)
          local dx = math.floor(a.x - aSize / 2)
          local dy = math.floor(a.y - aSize / 2)
          love.graphics.setColor(1, 1, 1, spAlpha)
          M.drawSymbol(a.sym or 'W', dx, dy, aSize, assets)
          love.graphics.setColor(1, 1, 1, 1)
          drawSpawnVFXOver(a, nil, nil, dx, dy, aSize, 1, 1, spPhase, spU, spData)
        end
        if _G.Render2 and _G.Render2.unitCleanup then _G.Render2.unitCleanup(a) end
      elseif it.kind == 'vfx' then
        local eff = it.ref
        if eff.sprite and assets and assets.projectiles and assets.projectiles[eff.sprite] then
          local proj = assets.projectiles[eff.sprite]
          local frame = (eff.anim and eff.anim.frame) or 1
          local quad = proj.quads and proj.quads[frame]
          if quad then
            local x = math.floor(eff.x + 0.5)
            local y = math.floor(eff.y + 0.5)
            local ox = (proj.frameW or 32) / 2
            local oy
            if eff.opaqueBottomAnchor and proj.bounds then
              local b = proj.bounds[frame]
              oy = b and ((b.y or 0) + (b.h or (proj.frameH or 32))) or (proj.frameH or 32)
            elseif eff.sprite == 'EarthCrushProjectile' then
              oy = (proj.frameH or 32) / 2
            else
              oy = (proj.frameH or 32)
            end
            local scale = eff.scale or 2
            local scaleX = ((eff.flipX == true) or ((eff.facing or 1) < 0)) and -scale or scale
            love.graphics.setColor(1, 1, 1, 1)
            love.graphics.draw(proj.image, quad, x, y, 0, scaleX, scale, ox, oy)
          end
        end
      else
        local e = it.ref
        if _G.Render2 and _G.Render2.drawUnitWrapperPre then _G.Render2.drawUnitWrapperPre(e, eSize) end
        local drawn = false
        -- Draw enemy by skin if available (generic)
        if assets and assets.units and e and e.skin and e.anim and assets.units[e.skin] then
          local unit = assets.units[e.skin]
          local animName = e.anim.name or 'walk'
          if (e.dying or e._shadowConsumed) and animName ~= 'death' then animName = 'death' end
          local drawAnimName = animName
          if not unit.animations[drawAnimName] then
            drawAnimName = unit.animations.walk and 'walk' or 'idle'
          end
          local animDef = unit.animations[drawAnimName] or unit.animations.idle
          local frame = math.max(1, math.min(e.anim.frame or 1, animDef.frames or 1))
          if e._shadowConsumed then frame = animDef.frames or 1 end
          local quad = unit.quads[drawAnimName] and unit.quads[drawAnimName][frame]
          if quad then
            local ideal = (eSize / 32)
            local qScale = math.max(1, math.floor(ideal + 0.5))
            local scaleX = qScale
            local scaleY = qScale
            local drawSize = unit.frameW * qScale
            local facing = (e.facing or -1)
            local flipX = (facing < 0) and -1 or 1
            -- Round to nearest pixel instead of floor to reduce jitter, keep center-origin for flip
            local dx = math.floor(e.x + 0.5)
            local dy = math.floor(e.y + 0.5)
            -- Spawn VFX info (fade-in alpha and overlays)
            local spAlpha, spPhase, spU, spData = getSpawnVFXInfo(e)
            -- Per-entity hit shake (horizontal), 2px for ~110ms eased out
            if e.hitShake and e.hitShake.t and e.hitShake.dur then
              local u = math.max(0, math.min(1, (e.hitShake.t or 0) / (e.hitShake.dur or 0.11)))
              local amp = math.floor((((e.hitShake.amp or 2) * (1 - u)) + 0.5))
              if amp > 0 then
                local togg = (math.floor((e.hitShake.t or 0) * 60) % 2 == 0) and -1 or 1
                dx = dx + amp * togg
              end
            end
            if e._beholderGazePending and animName == 'attack2' and (frame == 3 or frame == 4) then
              local beat = math.floor(love.timer.getTime() * 24)
              dx = dx + (((beat % 4) == 0 and -1) or ((beat % 4) == 2 and 1) or 0)
              if beat % 8 == 3 then dy = dy - 1 end
            end
            -- We draw from center using draw with offset origin half-size
            local ox = unit.frameW / 2
            local oy = unit.frameH / 2
            -- (shadow drawn in global shadow pass)
            -- Draw spawn underlay (no-op currently, parity with allies)
            do
              local sprCx = dx
              local sprCy = dy
              drawSpawnVFXUnder(e, eSize, spPhase, spU, spData, sprCx, sprCy)
            end
            -- Phase 1 white flash effect (same as roster units)
            if spPhase == 1 and spData then
              local intensity = math.max(0, 1 - spU)
              if intensity > 0.001 then
                local sh = getWhiteFlashShader()
                love.graphics.setShader(sh)
                sh:send('u_intensity', intensity)
                if sh:hasUniform('u_time') then sh:send('u_time', getShaderTime()) end
                if sh:hasUniform('u_flickerSpeed') then sh:send('u_flickerSpeed', 0) end
                love.graphics.setColor(1, 1, 1, 1)
                love.graphics.draw(unit.image, quad, dx, dy, 0, scaleX * flipX, scaleY, ox, oy)
                love.graphics.setShader()
                love.graphics.setColor(1, 1, 1, 1)
              end
            end
            local consumeAlpha = 1.0
            if e._shadowConsumed then
              local u = (e._shadowConsumedT or 0) / 0.8
              consumeAlpha = math.max(0, 1.0 - u)
            end
            local dodgeAlpha = 1.0
            if e._deceiverDodgeFlash and e._deceiverDodgeFlash.t and e._deceiverDodgeFlash.dur then
              local du = math.max(0, math.min(1, (e._deceiverDodgeFlash.t or 0) / math.max(0.001, e._deceiverDodgeFlash.dur or 0.22)))
              dodgeAlpha = 0.22 + 0.78 * du
            end

            love.graphics.setColor(1, 1, 1, spAlpha * consumeAlpha * dodgeAlpha)

            -- Apply braceSquash effect (horizontal stretch + vertical squash for impact feel)
            local drawScaleX = scaleX * flipX
            local drawScaleY = scaleY
            if e.braceSquash and e.braceSquash.t and e.braceSquash.dur then
              local su = math.max(0, math.min(1, (e.braceSquash.t or 0) / (e.braceSquash.dur or 0.18)))
              -- Quick squash (wider + shorter) then bounce back
              local squashPhase = math.sin(su * math.pi)
              local squashAmount = (e.braceSquash.amt or 0.25) * squashPhase
              drawScaleX = drawScaleX * (1 + squashAmount)
              drawScaleY = drawScaleY * (1 - squashAmount)
            end
            if e.curseSquash and e.curseSquash.t and e.curseSquash.dur then
              local su = math.max(0, math.min(1, (e.curseSquash.t or 0) / (e.curseSquash.dur or 0.22)))
              local hit = math.sin(su * math.pi)
              local amt = (e.curseSquash.amt or 0.16) * hit
              drawScaleX = drawScaleX * (1 + amt)
              drawScaleY = drawScaleY * (1 - amt * 0.72)
            end
            do
              drawUnitWithGradeColor(ui, e, unit.image, quad, dx, dy, drawScaleX, drawScaleY, 0, 0.64, battlefield, ox,
                oy)
            end
            if e.skin == 'Orc Arch Shaman' and (e._archRageBlend or 0) > 0.001 then
              local sh = _G.__slotGetOrcArchRagePaletteShader and _G.__slotGetOrcArchRagePaletteShader()
              if sh then
                love.graphics.setShader(sh)
                sh:send('u_blend', math.max(0, math.min(1, e._archRageBlend or 0)))
                love.graphics.setColor(1, 1, 1, 1)
                love.graphics.draw(unit.image, quad, dx, dy, 0, drawScaleX, drawScaleY, ox, oy)
                love.graphics.setShader()
              end
            end
            if ui and ui.tooltip and ui.tooltip.isHighlighted and ui.tooltip.drawOutlineSprite
                and ui.tooltip:isHighlighted('enemy', e) then
              local outlineX = dx - (unit.frameW * math.abs(drawScaleX)) * 0.5
              local outlineY = dy - (unit.frameH * math.abs(drawScaleY)) * 0.5
              ui.tooltip:drawOutlineSprite(unit, animName, frame, outlineX, outlineY,
                math.abs(drawScaleX), math.abs(drawScaleY), nil, nil, e)
            end
            if e.curseAfterimage and e.curseAfterimage.t and e.curseAfterimage.dur then
              local au = math.max(0, math.min(1, (e.curseAfterimage.t or 0) / (e.curseAfterimage.dur or 0.38)))
              local afterAlpha = (1 - au) * (1 - au) * 0.34
              if afterAlpha > 0.01 then
                local oldMode, oldAlpha = love.graphics.getBlendMode()
                local sh = getAlphaMaskTintShader()
                love.graphics.setShader(sh)
                sh:send('u_tint', { 0.58, 0.08, 0.82 })
                love.graphics.setBlendMode('alpha')
                sh:send('u_alpha', afterAlpha)
                love.graphics.draw(unit.image, quad, dx - 3, dy + 1, 0, drawScaleX, drawScaleY, ox, oy)
                sh:send('u_alpha', afterAlpha * 0.55)
                love.graphics.draw(unit.image, quad, dx + 2, dy - 1, 0, drawScaleX, drawScaleY, ox, oy)
                love.graphics.setShader()
                love.graphics.setBlendMode(oldMode, oldAlpha)
                love.graphics.setColor(1, 1, 1, 1)
              end
            end
            if e.hitFlash and e.hitFlash.t and e.hitFlash.dur then
              local u = math.max(0, math.min(1, e.hitFlash.t / e.hitFlash.dur))
              local intensity = (1 - u) * (ui.battle.hitFlashMaxAlpha or 0.6)
              if intensity > 0.001 then
                local sh = getWhiteFlashShader()
                love.graphics.setShader(sh)
                sh:send("u_intensity", intensity)
                love.graphics.draw(unit.image, quad, dx, dy, 0, drawScaleX, drawScaleY, ox, oy)
                love.graphics.setShader()
              end
            end
            -- Enemy spawn VFX overlay (highlights/particles over sprite)
            do
              -- Pass dummy top-left (ignored when cxOverride/cyOverride are set) and exact center as overrides
              drawSpawnVFXOver(e, unit, quad, 0, 0, drawSize, scaleX * flipX, scaleY, spPhase, spU, spData, dx, dy)
            end
            drawBraceChargeEffect(ui, e, unit, animName, frame, dx, dy, scaleX * flipX, scaleY, ox, oy)
            drawRelentlessEffect(ui, e, unit, animName, frame, dx, dy, scaleX * flipX, scaleY, ox, oy)

            -- Dark Harvest purple flash overlay removed by request
            -- Dark Harvest horizontal sweep band removed by request (unwanted square behind enemies)
            -- Draw Precise Mark overlay at the same z as this enemy (immediately after the sprite)
            do
              local pix = math.max(1, math.floor(eSize / 32 + 0.5))
              local lenPx = 5
              local thickPx = 1
              local len = lenPx * pix
              local th = thickPx * pix
              local hasMark = false
              local cx, cy, s, alpha
              -- 1) If mark already applied, use stored center(offset) and fixed size
              if e.preciseMark then
                s = math.floor((e.preciseMark.fixedSize or eSize) + 0.5)
                local offsetX = e.preciseMark.offsetX or 0
                local offsetY = e.preciseMark.offsetY or 0
                cx = math.floor((e.x or 0) + offsetX + 0.5)
                cy = math.floor((e.y or 0) + offsetY + 0.5)
                alpha = 1.0
                hasMark = true
              else
                -- 2) If traveling mark is very close to arrival, pre-draw inline to ensure early z-order swap
                if battlefield and battlefield.vfx then
                  local earlyU = 0.90
                  for _, eff in ipairs(battlefield.vfx) do
                    if eff.kind == 'precisemark_travel' and eff.target == e then
                      local u = math.max(0, math.min(1, (eff.t or 0) / math.max(eff.dur or 0.22, 0.0001)))
                      if u >= earlyU then
                        cx = math.floor((eff.tx or (e.x or 0)) + 0.5)
                        cy = math.floor((eff.ty or (e.y or 0)) + 0.5)
                        s = math.max(th, math.floor((eff.tw or eSize) + 0.5))
                        -- fade in from earlyU..1
                        alpha = math.max(0.0, math.min(1.0, (u - earlyU) / (1 - earlyU)))
                        hasMark = true
                        break
                      end
                    end
                  end
                end
              end
              if hasMark and cx and cy and s then
                local x = cx - math.floor(s / 2 + 0.5)
                local y = cy - math.floor(s / 2 + 0.5)
                local w, h = s, s
                local x2 = x + w - th
                local y2 = y + h - th
                -- Mark color: #a7473f
                love.graphics.setColor(0.65490196, 0.27843137, 0.24705882, alpha or 1)
                -- Top-left L
                love.graphics.rectangle('fill', x, y, len, th)
                love.graphics.rectangle('fill', x, y, th, len)
                -- Top-right L
                love.graphics.rectangle('fill', x + w - len, y, len, th)
                love.graphics.rectangle('fill', x2, y, th, len)
                -- Bottom-left L
                love.graphics.rectangle('fill', x, y2, len, th)
                love.graphics.rectangle('fill', x, y + h - len, th, len)
                -- Bottom-right L
                love.graphics.rectangle('fill', x + w - len, y2, len, th)
                love.graphics.rectangle('fill', x2, y + h - len, th, len)
                love.graphics.setColor(1, 1, 1, 1)
              end
            end

            -- Curse of Rot overlay
            if e.curseOfRot and (e.curseOfRot.dur or 0) > 0 then
              -- #209830 -> (32, 152, 48)
              local r, g, b = 32 / 255, 152 / 255, 48 / 255
              local t = love.timer.getTime()

              -- "Rotting Swarm" Effect
              -- Chaotic particles swarming around the target (flies/spores)

              local oldMode, oldAlpha = love.graphics.getBlendMode()

              -- 1. Body Tint (Sickly Green)
              -- Use Alpha Mask Tint Shader to apply solid color to the sprite shape
              -- This ensures we tint the "exact sprite" (alpha shape) without brightening/glowing
              local sh = getAlphaMaskTintShader()
              love.graphics.setShader(sh)
              sh:send('u_tint', { r, g, b })
              sh:send('u_alpha', 0.35)            -- Solid tint opacity

              love.graphics.setBlendMode('alpha') -- Standard alpha blending for the overlay
              love.graphics.draw(unit.image, quad, dx, dy, 0, scaleX * flipX, scaleY, ox, oy)
              love.graphics.setShader()

              -- 2. Swarm Particles
              love.graphics.setBlendMode('alpha')
              local count = 6
              -- Reduced radius to orbit tighter to the visual sprite body (approx 35% of frame size)
              local radiusBase = eSize * 0.35

              for i = 1, count do
                -- Random-looking chaotic orbit
                local speed = 4.0 + (i % 3) * 1.5
                local offset = i * (math.pi * 2 / count)
                local wobble = math.sin(t * 10 + i * 2) * 0.2
                local rad = radiusBase * (0.9 + wobble)

                local px = math.cos(t * speed + offset) * rad
                local py = math.sin(t * speed * 0.8 + offset) * rad * 0.6 -- Flattened y for perspective

                -- Draw particle
                local pSize = 3
                -- Fade in/out slightly
                local alpha = 0.7 + 0.3 * math.sin(t * 15 + i)
                love.graphics.setColor(r, g, b, alpha)
                love.graphics.rectangle('fill', dx + px - pSize / 2, dy + py - pSize / 2, pSize, pSize)
              end

              love.graphics.setBlendMode(oldMode, oldAlpha)
              love.graphics.setColor(1, 1, 1, 1)
            end
            drawn = true
          end
        end
        if not drawn then
          local spAlpha, spPhase, spU, spData = getSpawnVFXInfo(e)
          local sx = math.floor(e.x - eSize / 2)
          local sy = math.floor(e.y - eSize / 2)
          drawSpawnVFXUnder(e, eSize, spPhase, spU, spData)
          love.graphics.setColor(0.9, 0.4, 0.4, spAlpha)
          love.graphics.rectangle('fill', sx, sy, eSize, eSize)
          love.graphics.setColor(1, 1, 1, 1)
          drawSpawnVFXOver(e, nil, nil, sx, sy, eSize, 1, 1, spPhase, spU, spData)
        end
        if _G.Render2 and _G.Render2.unitCleanup then _G.Render2.unitCleanup(e) end
        -- DownStrikeGround: draw on top of the specific hit enemy only
        if battlefield and battlefield.vfx and assets and assets.projectiles then
          local proj = assets.projectiles['DownStrikeGround']
          if proj then
            for _, eff in ipairs(battlefield.vfx) do
              if eff.sprite == 'ArcaneCore' and eff._targets then
                for _, tgt in ipairs(eff._targets) do
                  if tgt == e then
                    local proj = assets.projectiles['ArcaneCore']
                    if proj and eff.mc then
                      local quad = proj.quads and proj.quads[eff.mc.frame or 1]
                      if quad then
                        love.graphics.setColor(1, 1, 1, 1)

                        local offsetRise = 0
                        if eff.mc.state == 'spawn' then
                          local p_anim = math.max(0, math.min(1, (eff.mc.t or 0) / 0.60))
                          offsetRise = math.floor(16 * (1 - p_anim))
                        end
                        local drawX = math.floor(eff.x + 0.5)
                        local drawY = math.floor(eff.y + offsetRise + 0.5)
                        if eff.opaqueBottomAnchor and proj.bounds then
                          local b = proj.bounds[eff.mc.frame or 1]
                          if b then
                            drawY = math.floor((eff.y or 0) - ((b.y or 0) + (b.h or (proj.frameH or 32))) * (eff.scale or 2) + offsetRise + 0.5)
                          end
                        end

                        local sc = eff.scale or 2
                        local scx = ((eff.flipX == true) or ((eff.facing or 1) < 0)) and -sc or sc
                        love.graphics.draw(
                          proj.image, quad,
                          drawX, drawY,
                          0, scx, sc
                        )
                      end
                    end
                  end
                end
              end

              if eff.sprite == 'DownStrikeGround' and eff._targets then
                for _, tgt in ipairs(eff._targets) do
                  if tgt == e then
                    local frame = (eff.anim and eff.anim.frame) or 1
                    local quad = proj.quads and proj.quads[frame]
                    if quad then
                      love.graphics.setColor(1, 1, 1, 1)
                      local oy = (proj.frameH or 32) / 2
                      if eff.opaqueBottomAnchor and proj.bounds then
                        local b = proj.bounds[frame]
                        if b then oy = (b.y or 0) + (b.h or (proj.frameH or 32)) end
                      end
                      local sc = eff.scale or 2
                      local scx = ((eff.flipX == true) or ((eff.facing or 1) < 0)) and -sc or sc
                      love.graphics.draw(
                        proj.image, quad,
                        math.floor(eff.x + 0.5), math.floor(eff.y + 0.5),
                        0, scx, sc,
                        (proj.frameW or 32) / 2, oy
                      )
                    end
                    break
                  end
                end
              end

              if eff.sprite == 'EarthCrushProjectile' and eff._primaryTarget == e then
                local ecProj = assets.projectiles['EarthCrushProjectile']
                if ecProj then
                  local frame = (eff.anim and eff.anim.frame) or 1
                  local quad = ecProj.quads and ecProj.quads[frame]
                  if quad then
                    love.graphics.setColor(1, 1, 1, 1)
                    local sc = eff.scale or 2
                    local scx = ((eff.flipX == true) or ((eff.facing or 1) < 0)) and -sc or sc
                    love.graphics.draw(
                      ecProj.image, quad,
                      math.floor(eff.x + 0.5), math.floor(eff.y + 0.5),
                      0, scx, sc,
                      (ecProj.frameW or 48) / 2, (ecProj.frameH or 32) / 2
                    )
                  end
                end
              end
            end
          end
        end
      end
    end

    _drawBattlefieldVfxEffects(ui, area, battlefield, assets, aSize, eSize, shopMode)

    -- Overdrive imprint VFX (Cross-Chop Slice, Annihilation, etc.)
    -- Drawn after units but before HP bars so that HP bars remain on top of effects
    if _G.Render2 and _G.Render2.drawOverdriveState and ui and battlefield and area then
      _G.Render2.drawOverdriveState(ui, battlefield)
    end

    -- After sprites: draw HP bars according to triggers and style (hidden in shop mode or stone mode)
    if not (shopMode or stoneMode) then
      local function shouldShowBar(u, isAlly)
        if u.isUndyingSoul then return false end
        local hp, maxhp = (u.hp or 0), (u.maxhp or u.hp or 1)
        if maxhp <= 0 then return false end
        if isAlly and battlefield and battlefield.mode == 'battle' and u.alwaysShowBarInBattle == true then
          return true
        end

        -- If dying, only show if there are damage popups to display
        if u.dying then
          if u.damagePopups and #u.damagePopups > 0 then return true end
          return false
        end

        -- Always show if 30% or less
        if hp <= maxhp * 0.30 then return true end
        -- Show on-hit timer
        if (u.hpbarShowT or 0) > 0 then return true end
        -- Show if hovered/selected (unit only): ally hover handled via tooltip highlight
        if isAlly and ui.tooltip and ui.tooltip.isHighlighted and ui.tooltip:isHighlighted('ally', u) then
          return true
        end
        return false
      end

      -- Gather candidate bars with positions and depth
      local bars = {}
      local function pushBar(u, isAlly, hideHpBar)
        if not u or (not u.alive and not (u.dying and u.damagePopups and #u.damagePopups > 0)) then return end
        if u.isUndyingSoul then return end
        if not shouldShowBar(u, isAlly) then return end
        local hp, maxhp = (u.hp or 0), (u.maxhp or u.hp or 1)
        if maxhp <= 0 then return end
        local frac = math.max(0, math.min(1, hp / maxhp))
        -- Bars that must be shown according to original rules: HP<=30% or recently hit or dying with popups
        local mustShow = (hp <= maxhp * 0.30) or ((u.hpbarShowT or 0) > 0) or
            (u.dying and u.damagePopups and #u.damagePopups > 0)
            or (isAlly and battlefield and battlefield.mode == 'battle' and u.alwaysShowBarInBattle == true)
        -- Bar geometry (shared constants)
        local H = BAR_H
        local W = BAR_W
        -- Position using stable head offset per asset to avoid jitter.
        -- IMPORTANT: For non-standard sprites (e.g. 40x40 Howl Orc used by Shadow Minions),
        -- the actual rendered height may differ from `size` because we quantize scale to integers.
        -- So compute head-top based on the actual drawn sprite height and anchor.
        local size = isAlly and aSize or eSize
        local cx = math.floor(u.x + 0.5)
        local unit
        if isAlly then
          if assets and assets.units then
            if u.sym == 'W' then
              if u.subclass and assets.units[u.subclass] then
                unit = assets.units[u.subclass]
              else
                unit = getUnitForSymbol(assets, 'W', u.rank)
              end
            elseif u.sym == 'A' then
              if u.subclassKey and assets.units[u.subclassKey] then
                unit = assets.units[u.subclassKey]
              elseif u.subclassName and assets.units[u.subclassName] then
                unit = assets.units[u.subclassName]
              elseif u.subclass and assets.units[u.subclass] then
                unit = assets.units[u.subclass]
              else
                unit = getUnitForSymbol(assets, 'A', u.rank)
              end
            elseif u.sym == 'S' then
              if u.subclassKey and assets.units[u.subclassKey] then
                unit = assets.units[u.subclassKey]
              elseif u.subclassName and assets.units[u.subclassName] then
                unit = assets.units[u.subclassName]
              elseif u.subclass and assets.units[u.subclass] then
                unit = assets.units[u.subclass]
              else
                unit = getUnitForSymbol(assets, 'S', u.rank)
              end
            elseif u.sym == 'M' then
              if u.subclassKey and assets.units[u.subclassKey] then
                unit = assets.units[u.subclassKey]
              elseif u.subclassName and assets.units[u.subclassName] then
                unit = assets.units[u.subclassName]
              elseif u.subclass and assets.units[u.subclass] then
                unit = assets.units[u.subclass]
              else
                unit = getUnitForSymbol(assets, 'M', u.rank)
              end
            elseif u.sym == 'H' then
              if u.subclassKey and assets.units[u.subclassKey] then
                unit = assets.units[u.subclassKey]
              elseif u.subclassName and assets.units[u.subclassName] then
                unit = assets.units[u.subclassName]
              elseif u.subclass and assets.units[u.subclass] then
                unit = assets.units[u.subclass]
              else
                unit = getUnitForSymbol(assets, 'H', u.rank)
              end
            elseif u.sym == 'D' then
              if u.subclass and assets.units[u.subclass] then
                unit = assets.units[u.subclass]
              elseif u.subclassName and assets.units[u.subclassName] then
                unit = assets.units[u.subclassName]
              elseif u.subclassKey and assets.units[u.subclassKey] then
                unit = assets.units[u.subclassKey]
              else
                unit = getUnitForSymbol(assets, 'D', u.rank, u.subclass or u.subclassName or u.subclassKey, u.grade)
              end
            else
              -- Generic fallback for non-standard symbols (like Black Panther)
              unit = getUnitForSymbol(assets, u.sym, u.rank, u.subclass or u.subclassName or u.subclassKey, u.grade)
            end
          end
        else
          if assets and assets.units and u.skin then unit = assets.units[u.skin] end
        end
        if unit and unit.frameW and unit.frameH then
          local sx, sy = getUniformUnitScale(size, unit)
          local flareOff = (isAlly and ((u.subclass == '플레어') or (u.subclassName == '플레어'))) and -2 or 0
          local drawW = (unit.frameW * sx)
          -- For HP bar, we want to align to the visual center of the unit slot/logical position (u.x)
          -- rather than following the sprite shift (magnusOff).
          -- In Roster, the HP bar is centered on the slot (u.x) while the sprite might be just frame-centered.
          -- In Battle, the sprite is shifted by magnusOff to align body to u.x, which shifts the frame center away from u.x.
          -- By ignoring magnusOff here, we place the HP bar at u.x (Body/Head center), consistent with "Slot Center".
          local magnusOff = 0
          local drawX = (u.x or 0) - drawW * 0.5 + flareOff - magnusOff
          cx = math.floor(drawX + (unit.frameW * sx) * 0.5 + 0.5)
        end
        local top
        do
          local spriteTop = math.floor(u.y + 0.5) - math.floor(size / 2)
          local drawH = size
          local headOff = 0

          if unit and unit.frameW and unit.frameH then
            if isAlly then
              -- Allies: sprites are effectively foot-anchored in the generic path.
              -- For standard 32x32 units, this reduces to y - size/2.
              local scaleY
              if (u.sym == 'D' or u.sym == 'M') and ((unit.frameW and unit.frameW >= 40) or (unit.frameH and unit.frameH >= 40)) then
                local ideal = size / (unit.frameW > 0 and unit.frameW or 32)
                if (unit.frameW and unit.frameW >= 48) or (unit.frameH and unit.frameH >= 48) then
                  scaleY = math.max(1, math.ceil(ideal - 1e-6))
                else
                  scaleY = math.max(1, math.floor(ideal + 0.5))
                end
              elseif u.sym == 'W' or u.sym == 'A' or u.sym == 'S' or u.sym == 'M' or u.sym == 'H' or u.sym == 'D' then
                scaleY = size / (unit.frameH > 0 and unit.frameH or 32)
              else
                -- Generic/non-standard (ENEMY_*, summons, etc.): integer scale for crispness (matches draw code)
                local ideal = size / (unit.frameW > 0 and unit.frameW or 32)
                scaleY = math.max(1, math.floor(ideal + 0.5))
              end
              drawH = (unit.frameH or 32) * math.abs(scaleY)
              local footY = (u.y - size / 2) + size
              spriteTop = footY - drawH
            else
              -- Enemies: drawn from center with origin offsets (matches draw code)
              local ideal = size / (unit.frameW > 0 and unit.frameW or 32)
              local qScale = math.max(1, math.floor(ideal + 0.5))
              drawH = (unit.frameH or 32) * qScale
              local cy = math.floor(u.y + 0.5)
              spriteTop = cy - (drawH * 0.5)
            end

            headOff = getHpBarHeadOffsetScaled(u, unit, drawH)
          end

          if isMagnusEntity(u, unit, assets) then
            local sx_m = getUniformUnitScale(size, unit)
            local _, offY = getMagnusSpriteOffset(ui, math.abs(sx_m))
            -- Additional lift for Magnus to prevent overlapping head
            local extraLift = 6
            spriteTop = spriteTop + offY - extraLift
          end

          if (u.subclass == '크러셔' or u.subclassName == '크러셔' or u.subclass == '젠' or u.subclassName == '젠' or u.subclass == '라이스' or u.subclassName == '라이스') then
            -- Crusher/Zen/Rice manual head offset
            if headOff <= 1 then
              local sY = drawH / ((unit and unit.frameH and unit.frameH > 0) and unit.frameH or 32)
              headOff = -2 * sY
            end
          end

          top = spriteTop + headOff

          -- Manual lift for Glory (40x40) to prevent overlap and slight raise
          if u.sym == 'D' and ((unit.frameW and unit.frameW >= 40) or (unit.frameH and unit.frameH >= 40)) then
            top = top - 4
          end

          -- Adjust top for Enlarge (scale from feet, not from the nominal `size`)
          if u.enlargeScale and u.enlargeScale > 1.001 then
            local feetY = spriteTop + drawH
            local headDist = drawH - headOff
            top = feetY - (headDist * u.enlargeScale)
          end
        end

        local x = cx - math.floor(W / 2)
        local y = top - (H + GAP_Y) -- bar bottom is GAP_Y px above head top
        if u and (u.subclass == '글룸' or u.subclassName == '글룸' or u.subclassKey == '글룸') then
          local extraGap = math.floor(4 * (size / 32) + 0.5)
          y = y - extraGap
        end
        if isAlly and battlefield and battlefield.mode == 'battle' and (u.hpBarLiftBars or 0) > 0 then
          y = y - math.floor(H * (u.hpBarLiftBars or 0) + 0.5)
        end
        -- No extra lift for 3★ allies
        -- Cache HP bar top-Y on entity for external VFX use (e.g. BloodSurge hit effect)
        u._hpBarY = y
        u._hpBarX = cx
        -- Save for later culling/overlap
        table.insert(bars, {
          x = x,
          y = y,
          w = W,
          h = H,
          frac = frac,
          isAlly = isAlly,
          u = u,
          must = mustShow,
          hideHpBar = hideHpBar == true,
          depth = math.floor(u.y + 0.5),
        })
      end

      for _, a in ipairs(battlefield.allies or {}) do pushBar(a, true) end
      -- Boss wave에서는 보스 개별 머리 HP 바 숨김 (장시간 표시되는 중앙 긴 바만 사용)
      local isBossWave = battlefield and battlefield.wave and ((battlefield.wave.id or 0) % 10 == 0) and
          (battlefield.mode == 'battle')
      for _, e in ipairs(battlefield.enemies or {}) do
        if isBossWave and e.isBoss == true then
          -- The boss uses the central HP bar, but still needs this entry for
          -- damage popups positioned above its sprite.
          pushBar(e, false, true)
        else
          pushBar(e, false)
        end
      end

      -- Crowd handling: if too many (>=10) visible, restrict to those near screen center X
      local limit = 10
      if #bars >= limit then
        local centerX = area.x + math.floor(area.w / 2)
        local span = math.floor(area.w * 0.40) -- show within center ±40% span
        local left = centerX - span
        local right = centerX + span
        local filtered = {}
        for _, b in ipairs(bars) do
          local cx = b.x + math.floor(b.w / 2)
          if cx >= left and cx <= right then
            table.insert(filtered, b)
          else
            -- Keep must-show bars even if out of center span
            if b.must then table.insert(filtered, b) end
          end
        end
        bars = filtered
      end

      -- No overlap culling: always show all bars
      local accepted = bars

      -- Draw bars with specified style
      for _, b in ipairs(accepted) do
        -- Skill bar draws for rank 3 skills and lower-rank units explicitly marked by skill data.
        local canShowSkillBar = (b.isAlly and b.u and not b.u.dying and (((b.u.rank or 1) >= 3 or b.u.subclass == '검황')
          or (b.u.skill and b.u.skill.showBarInBattle == true)))
        local showSkill, passive, fill = false, false, 0
        if canShowSkillBar and battlefield and battlefield.mode == 'battle' then
          local u = b.u
          if u and u.skill and (u.skill.kind == 'ShieldWall' or u.skill.kind == 'CounterStance') then
            local cd = (u.skill.cd or 6.0)
            local cdT = (u.skill.cdT or 0.0)
            -- During shield animation (precast) and during active DR, keep the bar fully filled
            if (u.skill.state == 'precast') or u.skill.active then
              fill = 1
            else
              fill = math.max(0, math.min(1, cdT / math.max(cd, 0.0001)))
            end
            showSkill = true
          elseif u and u.skill and u.skill.kind == 'CleaveBurst' then
            -- Warlord (검황): active skill bar (blue)
            local cd = math.max(0.001, u.skill.cd or 4.0)
            local cdT = (u.skill.cdT or 0.0)
            fill = math.max(0, math.min(1, cdT / cd))
            showSkill = true
          elseif u and u.skill and u.skill.kind == 'DarkHarvest' then
            local cd = (u.skill.cd or 6.0)
            local cdT = (u.skill.cdT or 0.0)
            if u.skill.ready then fill = 1 else fill = math.max(0, math.min(1, cdT / cd)) end
            showSkill = true
          elseif u and u.skill and u.skill.kind == 'DarkBullet' then
            local cd = (u.skill.cd or 3.0)
            local cdT = (u.skill.cdT or 0.0)
            if u.skill.ready then fill = 1 else fill = math.max(0, math.min(1, cdT / cd)) end
            showSkill = true
          elseif u and u.skill and u.skill.kind == 'CurseOfRot' then
            local cd = (u.skill.cd or 4.0)
            local cdT = (u.skill.cdT or 0.0)
            -- Show full bar if cooldown is complete (ready to cast) or maybe just progress?
            -- The logic for others seems to be: fill = cdT / cd.
            fill = math.max(0, math.min(1, cdT / math.max(cd, 0.0001)))
            showSkill = true
          elseif u and u.skill and u.skill.kind == 'HolyWardAura' then
            passive = true; fill = 1; showSkill = true
          elseif u and u.skill and u.skill.kind == 'SacredMend' then
            -- Show a ticking bar that refills every interval to indicate heal pulses
            local iv = (u.skill.interval or 1.0)
            local t = (u.skill.t or 0.0)
            local cyc = (iv > 0) and (t % iv) or 0
            fill = math.max(0, math.min(1, cyc / math.max(iv, 0.0001)))
            passive = false -- treat as active/cooldown color (blue)
            showSkill = true
          elseif u and u.skill and u.skill.kind == 'IronFormation' then
            local cd = math.max(0.001, u.skill.cd or 2.0)
            local cdT = (u.skill.cdT or 0.0)
            if u.skill.active then
              fill = 1.0
            else
              fill = math.max(0, math.min(1, cdT / cd))
            end
            showSkill = true
          elseif u and u.skill and u.skill.kind == 'BlackRain' then
            -- Archer 3★ 암사수: active bar showing cooldown; full during casting
            local cd = (u.skill.cd or 2.0)
            local cdT = (u.skill.cdT or 0.0)
            if u.skill.state == 'casting' then
              fill = 1
            else
              fill = math.max(0, math.min(1, cdT / math.max(cd, 0.0001)))
            end
            showSkill = true
          elseif u and u.skill and u.skill.kind == 'PreciseMark' then
            -- Archer 3★ 명사수: active bar showing cooldown cycle (2s)
            local cd = (u.skill.cd or 2.0)
            local cdT = (u.skill.cdT or 0.0)
            fill = math.max(0, math.min(1, cdT / math.max(cd, 0.0001)))
            showSkill = true
          elseif u and u.skill and u.skill.kind == 'AbyssThrust' then
            -- Spear 3★ 침묵병: next-hit empower on 3s cycle; show ready/full when charged
            local cd = math.max(0.001, u.skill.cd or 3.0)
            local cdT = (u.skill.cdT or 0.0)
            if u.skill.ready then
              fill = 1
            else
              fill = math.max(0, math.min(1, cdT / cd))
            end
            showSkill = true
          elseif u and u.skill and u.skill.kind == 'DownStrike' then
            -- Spear Guard 2★ 창위병: active skill bar (filling cooldown, full while casting)
            local cd = math.max(0.001, u.skill.cd or 4.0)
            local cdT = (u.skill.cdT or 0.0)
            if u.skill.state == 'active' then
              fill = 1
            else
              fill = math.max(0, math.min(1, cdT / cd))
            end
            showSkill = true
          elseif u and u.skill and u.skill.kind == 'ImpactStrike' then
            -- Spear Guard 3★ 근위병: active skill bar (filling cooldown, full while casting)
            local cd = math.max(0.001, u.skill.cd or 4.0)
            local cdT = (u.skill.cdT or 0.0)
            if u.skill.state == 'active' then
              fill = 1
            else
              fill = math.max(0, math.min(1, cdT / cd))
            end
            showSkill = true
          elseif u and u.skill and u.skill.kind == 'BleedingStrike' then
            -- Raider 2★ 약탈자: active skill bar (filling cooldown, full while casting)
            local cd = math.max(0.001, u.skill.cd or 4.0)
            local cdT = (u.skill.cdT or 0.0)
            if u.skill.state == 'active' then
              fill = 1
            else
              fill = math.max(0, math.min(1, cdT / cd))
            end
            showSkill = true
          elseif u and u.skill and u.skill.kind == 'SavageSlash' then
            -- Outlaw 3★ 무법자: active skill bar (filling cooldown, full while casting)
            local cd = math.max(0.001, u.skill.cd or 4.0)
            local cdT = (u.skill.cdT or 0.0)
            if u.skill.state == 'active' then
              fill = 1
            else
              fill = math.max(0, math.min(1, cdT / cd))
            end
            showSkill = true
          elseif u and u.skill and (u.skill.kind == 'GroundSlam' or u.skill.kind == 'CrushingSlam') then
            -- Heavy Cavalry: active skill bar
            local cd = math.max(0.001, u.skill.cd or 4.0)
            local cdT = (u.skill.cdT or 0.0)
            if u.skill.state == 'active' then
              fill = 1
            else
              fill = math.max(0, math.min(1, cdT / cd))
            end
            showSkill = true
          elseif u and u.skill and u.skill.kind == 'SanctifiedStrike' then
            -- Spear 3★ 엘드가드: next-hit bonus strike on 3s cycle; show ready/full when charged
            local cd = math.max(0.001, u.skill.cd or 3.0)
            local cdT = (u.skill.cdT or 0.0)
            if u.skill.ready then
              fill = 1
            else
              fill = math.max(0, math.min(1, cdT / cd))
            end
            showSkill = true
          elseif u and u.skill and u.skill.kind == 'SpiritBlessing' then
            -- Mage 3★ 현자 엘프: periodic team buff (3s cooldown, 3s active); bar shows cooldown progress; full when buff active
            local cd = math.max(0.001, u.skill.cd or 3.0)
            local cdT = (u.skill.cdT or 0.0)
            if u.skill.state == 'active' then
              fill = 1
            else
              fill = math.max(0, math.min(1, cdT / cd))
            end
            showSkill = true
          elseif u and u.skill and u.skill.kind == 'IroncladBreakthrough' then
            -- Cavalry 3★ 중기병: active skill bar (blue)
            local cd = math.max(0.001, u.skill.cd or 4.0)
            local cdT = (u.skill.cdT or 0.0)
            if u.skill.ready then
              fill = 1
            else
              fill = math.max(0, math.min(1, cdT / cd))
            end
            showSkill = true
          elseif u and u.skill and u.skill.kind == 'HolyHornBash' then
            -- Cavalry 3★ 성기병: active skill bar (blue)
            local cd = math.max(0.001, u.skill.cd or 4.0)
            local cdT = (u.skill.cdT or 0.0)
            fill = math.max(0, math.min(1, cdT / cd))
            showSkill = true
          elseif u and u.skill and u.skill.kind == 'WindSprint' then
            -- Cavalry 3★ 엘프기병: active buff (3s active, 4s cd)
            local cd = math.max(0.001, u.skill.cd or 4.0)
            local cdT = (u.skill.cdT or 0.0)
            if u.skill.active then
              fill = 1
            else
              fill = math.max(0, math.min(1, cdT / cd))
            end
            showSkill = true
          elseif u and u.skill and u.skill.kind == 'DarkOrbCrash' then
            -- Darklord 3★ 암흑장군: active skill bar (blue)
            local cd = math.max(0.001, u.skill.cd or 4.0)
            local cdT = (u.skill.cdT or 0.0)
            if u.skill.state == 'active' then
              fill = 1
            else
              fill = math.max(0, math.min(1, cdT / cd))
            end
            showSkill = true
          elseif u and u.skill and u.skill.kind == 'RootStrike' then
            -- Duelist 3★ Wood Warden: active skill bar (blue)
            local cd = math.max(0.001, u.skill.cd or 4.0)
            local cdT = (u.skill.cdT or 0.0)
            fill = math.max(0, math.min(1, cdT / cd))
            showSkill = true
          elseif u and u.skill and u.skill.kind == 'BladeWave' then
            -- Pirate 2★: active skill bar (filling cooldown, full while casting)
            local cd = math.max(0.001, u.skill.cd or 4.0)
            local cdT = (u.skill.cdT or 0.0)
            if u.skill.state == 'active' then
              fill = 1
            else
              fill = math.max(0, math.min(1, cdT / cd))
            end
            showSkill = true
          elseif u and u.skill and u.skill.kind == 'PiercingThrust' then
            -- Veteran 2★ 베테랑: active skill bar (filling cooldown, full while casting)
            local cd = math.max(0.001, u.skill.cd or 4.0)
            local cdT = (u.skill.cdT or 0.0)
            if u.skill.state == 'active' then
              fill = 1
            else
              fill = math.max(0, math.min(1, cdT / cd))
            end
            showSkill = true
          elseif u and u.skill and u.skill.kind == 'StormBlade' then
            -- Pirate King 3★: active skill bar
            local cd = math.max(0.001, u.skill.cd or 4.0)
            local cdT = (u.skill.cdT or 0.0)
            if u.skill.state == 'active' then
              fill = 1
            else
              fill = math.max(0, math.min(1, cdT / cd))
            end
            showSkill = true
          elseif u and u.skill and u.skill.kind == 'TwinBolt' then
            -- Crossbowman 2★: active skill bar
            local cd = math.max(0.001, u.skill.cd or 4.0)
            local cdT = (u.skill.cdT or 0.0)
            if u.skill.state == 'active' then
              fill = 1
            else
              fill = math.max(0, math.min(1, cdT / cd))
            end
            showSkill = true
          elseif u and u.skill and u.skill.kind == 'TripleShot' then
            -- Longbowman 3★: active skill bar
            local cd = math.max(0.001, u.skill.cd or 4.0)
            local cdT = (u.skill.cdT or 0.0)
            if u.skill.state == 'active' then
              fill = 1
            else
              fill = math.max(0, math.min(1, cdT / cd))
            end
            showSkill = true
          elseif u and u.skill and u.skill.kind == 'PrecisionShot' then
            -- Patroller 2★: active skill bar
            local cd = math.max(0.001, u.skill.cd or 4.0)
            local cdT = (u.skill.cdT or 0.0)
            if u.skill.state == 'active' then
              fill = 1
            else
              fill = math.max(0, math.min(1, cdT / cd))
            end
            showSkill = true
          elseif u and u.skill and u.skill.kind == 'Headshot' then
            -- Marksman 2★: active skill bar
            local cd = math.max(0.001, u.skill.cd or 4.0)
            local cdT = (u.skill.cdT or 0.0)
            if u._headshotReady then
              fill = 1
            else
              fill = math.max(0, math.min(1, cdT / cd))
            end
            showSkill = true
          else
            -- Generic fallback for any other active skill bar
            if u and u.skill then
              local cd = math.max(0.001, u.skill.cd or 4.0)
              local cdT = (u.skill.cdT or 0.0)
              if u.skill.state == 'active' or u.skill.state == 'precast' or u.skill.state == 'casting' or u.skill.ready then
                fill = 1
              else
                fill = math.max(0, math.min(1, cdT / cd))
              end
              showSkill = true
            end
          end
        end

        -- HP bar already lifted upstream in pushBar for 3★ allies
        local baseY = b.y
        -- Boss wave에서는 보스 개별 HP 바 자체를 생성하지 않았으므로 그대로 일반 유닛만 렌더
        if not b.u.dying and not b.hideHpBar then
          drawBar(b.x, baseY, b.frac)
        end

        -- Draw damage popups
        if b.u and b.u.damagePopups and #b.u.damagePopups > 0 then
          local popupFont = (ui and ui.combatNumberFont) or
              (ui and ui.fontInfo and ui.fontInfo.path == require('src.data.font_resolver').resolve('src/data/font/Galmuri9W.fnt') and ui.font) or
              love.graphics.getFont()
          local fh = popupFont:getHeight()
          local popupCount = #b.u.damagePopups
          for i = #b.u.damagePopups, 1, -1 do
            local p = b.u.damagePopups[i]
            local u = math.min(1, p.t / p.dur)
            local slideDist = 12
            local riseEnd = 0.34
            local riseU = math.min(1, u / riseEnd)
            local easedRise = 1 - ((1 - riseU) * (1 - riseU) * (1 - riseU))
            local settleStart = 0.48
            local settleU = math.max(0, math.min(1, (u - settleStart) / (1 - settleStart)))
            local settleEase = settleU * settleU * (3 - 2 * settleU)
            local offsetY = slideDist * easedRise - 2 * settleEase
            local startDrop = 5 * (1 - easedRise)

            local alpha = 1
            local appear = 0.12
            local disappear = 0.38
            if u < appear then
              local au = u / appear
              alpha = au * au
            elseif u > disappear then
              local fu = (u - disappear) / (1 - disappear)
              alpha = (1 - fu) * (1 - fu)
            end

            -- Newest popup (largest index) = slot 0 (bottom), older = higher slots
            local slotIndex = popupCount - i
            local py = baseY - 4 + startDrop - slotIndex * (fh * 0.8) - offsetY
            local isSkillBig = p.skillBig == true
            local ps = isSkillBig and (tostring(math.abs(p.amt)) .. "!") or tostring(math.abs(p.amt))
            love.graphics.setFont(popupFont)
            local ptw = popupFont:getWidth(ps)
            local growEnd = 0.24
            local growU = math.min(1, u / growEnd)
            local growEase = growU * growU * (3 - 2 * growU)
            local textScale = 0.36 + 0.64 * growEase
            -- b.x is the left edge of the HP bar, b.w is the width.
            -- To center the text on the HP bar, we use b.x + b.w/2
            local px = (b.x + b.w / 2) - math.floor((ptw * textScale) / 2 + 0.5)
            local dx = math.floor(px + 0.5)
            local dy = math.floor(py + ((fh * (1 - textScale)) * 0.5) + 0.5)
            if isSkillBig then
              local phase = math.floor((p.t or 0) * 22) % 6
              local shake = (phase == 1 and -1) or (phase == 4 and 1) or 0
              dx = dx + shake
            end
            -- Color based on popup kind/side: green for healing, white for enemies, orange for allies
            local fillColor
            if p.kind == 'heal' then
              fillColor = { 0.30, 1.00, 0.48 }
            elseif p.kind == 'enemySkill' then
              fillColor = { 1.00, 0.26, 0.14 }
            elseif isSkillBig then
              fillColor = { 1.00, 0.86, 0.25 }
            elseif b.u.side == 'enemy' then
              -- Off-white base so the impact flash (-> pure white) is actually visible.
              -- A pure {1,1,1} base made the white flash a no-op.
              fillColor = { 0.86, 0.86, 0.86 }
            else
              fillColor = { 1, 0.6, 0.2 }
            end

            -- Short white impact flash on damage and healing numbers.
            -- Hold the full-white core briefly before fading, like punchy indie hit numbers.
            -- The flash is reinforced with an additive white overdraw so the numeral visibly
            -- punches to pure white on hit (works even for bright base colors).
            local flashDur = isSkillBig and 0.19 or 0.15
            local flashU = math.max(0, math.min(1, (tonumber(p.t) or 0) / flashDur))
            local flashStrength
            local holdU = isSkillBig and 0.38 or 0.33
            if flashU < holdU then
              flashStrength = 1
            else
              local fu = (flashU - holdU) / math.max(0.001, 1 - holdU)
              flashStrength = 1 - (fu * fu)
            end
            flashStrength = math.max(0, math.min(1, flashStrength))

            local flashedColor = {
              fillColor[1] + (1 - fillColor[1]) * flashStrength,
              fillColor[2] + (1 - fillColor[2]) * flashStrength,
              fillColor[3] + (1 - fillColor[3]) * flashStrength,
            }
            local flashAlpha = flashStrength * (isSkillBig and 1.0 or 0.92)
            local popupAlpha = math.max(alpha, flashAlpha)
            _G.__slotDrawPixelTextUnifiedFade(ps, popupFont, dx, dy, textScale, flashedColor, popupAlpha,
              flashStrength, isSkillBig)
            if flashStrength > 0 then
              -- Additive white overdraw: makes the numeral bloom to pure white on impact.
              local coreFlashAlpha = flashStrength * (isSkillBig and 1.0 or 0.90)
              local _ob, _oa = love.graphics.getBlendMode()
              love.graphics.setBlendMode('add', 'alphamultiply')
              _G.__slotPrintPixelTextTinted(ps, popupFont, dx, dy, textScale, { 1, 1, 1, coreFlashAlpha })
              love.graphics.setBlendMode(_ob, _oa)
              love.graphics.setColor(1, 1, 1, 1)
            end
          end
          love.graphics.setColor(1, 1, 1, 1) -- Reset color
        end

        local suppressStatusIcons = b.u and b.u.skill and b.u.skill.kind == 'ShieldWall'
            and (b.u.skill.state == 'precast' or b.u.skill.state == 'active')

        -- Draw status icons (blind) if active: static position above HP bar, 2x integer scale
        local statusIcons = {}
        if (not suppressStatusIcons) and b.u and (b.u.blindT or 0) > 0 then table.insert(statusIcons, 'blind') end
        if (not suppressStatusIcons) and b.u and (b.u.blockT or 0) > 0 then table.insert(statusIcons, 'block') end

        -- [ADDED] Timeless death marker
        local isStillTimeStopped = battlefield and (battlefield.timeStopT or 0) > 0
        if (not suppressStatusIcons) and isStillTimeStopped and b.u and (b.u.hp or 0) - (b.u._storedDamage or 0) <= 0 then
          table.insert(statusIcons, 'timeless_death')
        end

        for idx, sId in ipairs(statusIcons) do
          local iconImg = nil
          if sId == 'timeless_death' then
            iconImg = assets and assets.ui and assets.ui.timelessDeathIcon
          elseif Imprint and Imprint.getShortIconImage then
            iconImg = Imprint:getShortIconImage(sId)
          end
          -- Fallback for blind icon specifically if cache/Imprint fails
          if not iconImg and sId == 'blind' then
            if not _blindXIcon then
              local path = 'src/sprites/icons/imprinticons/shortsicons/blindx.png'
              local ok, img = pcall(love.graphics.newImage, path)
              if ok and img then
                img:setFilter('nearest', 'nearest')
                _blindXIcon = img
              end
            end
            iconImg = _blindXIcon
          end

          if iconImg then
            local iw, ih = iconImg:getDimensions()
            local scale = 2

            -- Horizontal: center of the HP bar, offset if multiple icons
            local totalW = #statusIcons * (iw * scale + 2) - 2
            local startX = b.x + BAR_W * 0.5 - totalW * 0.5
            local cx = math.floor(startX + (idx - 0.5) * (iw * scale + 2) + 0.5)

            -- Vertical: above the HP bar
            local cy = math.floor(baseY - 2 - (ih * scale * 0.5) + 0.5)

            local finalAlpha = (sId == 'timeless_death') and 1.0 or 0.5
            love.graphics.setColor(1, 1, 1, finalAlpha) -- status icons are 50%, timeless_death is 100%
            love.graphics.draw(iconImg,
              cx, cy,
              0,
              scale, scale,
              math.floor(iw * 0.5), math.floor(ih * 0.5)
            )
            love.graphics.setColor(1, 1, 1, 1)
          end
        end


        if showSkill then
          local gap = 0
          local sx = b.x
          local sy = baseY + BAR_H + gap
          drawSkillBar(sx, sy, fill, { passive = passive })
        end
      end
    end -- not shopMode (HP bars)

    -- No foreground overlays: background stays behind all units and HP bars
    _drawBattlefieldProjectilesAndVfx(ui, area, battlefield, assets, aSize, shopMode)

    _drawBattlefieldBossHpOverlay(ui, area, battlefield, shopMode, BAR_H, FILL_INSET)

    _drawBattlefieldDebugHUD(ui, area, battlefield, shopMode)
  end

  -- Clear scissor after battlefield content
  love.graphics.setScissor()

  -- Fireman sprite overlay: draw above battlefield content but below modal overlays (e.g., class selection)
  drawFiremanOverlay(ui, area, battlefield, shopMode, stoneMode)
  if _G.__slotDrawBattleFastForwardButton then
    _G.__slotDrawBattleFastForwardButton(area)
  end
  if _G.Render2 and _G.Render2.drawDpsButton and not (battlefield and battlefield.gameOver) then
    _G.Render2.drawDpsButton(ui, area, assets, shopMode, stoneMode, battlefield)
  end

  -- Heart icon and base HP text removed per request

  -- Battle-ready icon near the right side (enemy incoming side), draw on top of units
  -- Kept in helper to avoid Lua's per-function bytecode limits.
  drawBattleReadyIcon(ui, area, battlefield, assets, shopMode)

  -- Roster unit spawn: full virtual canvas rarity rim light (smooth fade via firstSpawnSheetFx timer)
  do
    if _G.Render2 and _G.Render2.drawRosterSpawnScreenEdgeGlow then
      love.graphics.push('all')
      love.graphics.origin()
      _G.Render2.drawRosterSpawnScreenEdgeGlow(battlefield, ui)
      love.graphics.pop()
    end
  end

  -- Clear scissor before drawing global overlays (Game Over, Class Selection)
  love.graphics.setScissor()

  -- Game Over screen is now drawn in main.lua (love.draw) to ensure high-res text rendering
  -- drawGameOverScreen(ui, area, battlefield, assets)

  -- Global overlays (modal): Class Selection (Card layout)
  if not (ui and ui._classSelectHighResOverlay) then
    M.drawClassSelectionModal(ui, area, battlefield, assets, area.x, area.y, area.w, area.h, drawUnitShadow)
  end

  -- Stone Quest Modal
  if stoneMode then
    M.drawStoneQuestModal(ui, area, battlefield, assets, area.x, area.y, area.w, area.h)
    drawItemInfoOverlay()
  end

  -- Update & draw background visual effects (Rainbow) at the very front of the battlefield
  -- bgEffects.t is advanced here because bf:update() only runs in battle mode,
  -- but prism spawns happen in spin mode.
  if battlefield and battlefield.bgEffects then
    local now = love.timer.getTime()
    local efDt = 0
    if battlefield._bgEffLastT then
      efDt = now - battlefield._bgEffLastT
      if efDt > 0.1 then efDt = 0.1 end -- clamp to avoid jumps
    end
    battlefield._bgEffLastT = now
    -- Advance timers
    for i = #battlefield.bgEffects, 1, -1 do
      local e = battlefield.bgEffects[i]
      e.t = (e.t or 0) + efDt
      if e.dur and e.dur > 0 and e.t >= e.dur then
        table.remove(battlefield.bgEffects, i)
      end
    end
  end

  if camJY ~= 0 then
    love.graphics.pop()
  end
end

-- Screen-space hit-test for the battle-ready icon (uses same placement logic as draw)
-- Returns true if (mx,my) is over a non-transparent pixel of the icon when visible
function M.hitTestReadyIcon(ui, area, battlefield, assets, mx, my)
  if not (battlefield and assets) then return false end
  if ui and ui._tutorialBlockNonSlot and not ui._tutorialAllowReadyIcon then return false end
  -- No interaction in shop mode or stone mode
  if ui and (ui._shopMode or ui._stoneMode) then return false end
  if ui and ui._stoneActivated and ui._stoneActivated.active then return false end
  -- No hover when pause menu is active
  if ui and ui.pauseOverlayState and (ui.pauseOverlayState.active or ui.pauseOverlayState.settingsMode) then return false end
  -- No hover when class selection modal is open or game over
  if battlefield and battlefield.classSelect then return false end
  if battlefield and battlefield.gameOver then return false end
  if ui and ui._coreSelect and ui._coreSelect.active then return false end
  if battlefield.mode == 'battle' then return false end
  local timer = battlefield.waveTimer
  if not (timer and timer.dur and timer.dur > 0) then return false end

  -- Compute unit pixel scale (same as draw)
  local basePx = 32
  local pad = math.floor(10 * ui.scale)
  local gw = area.w - pad * 2
  local gh = area.h - pad * 2 - math.floor(22 * ui.scale)
  local aSize
  if ui.battle and ui.battle.allySize32 and ui.battle.allySize32 > 0 then
    aSize = math.max(basePx, math.floor(ui.battle.allySize32 / basePx) * basePx)
  else
    local targetA = math.floor(math.min(gw, gh) * 0.12 * (ui.battle and ui.battle.unitScale or 1))
    local aMul = math.max(1, math.ceil(targetA / basePx))
    aSize = basePx * aMul
  end
  local ref = assets and assets.units and
      (assets.units.MiniSwordMan or assets.units.MiniArcherMan or assets.units.MiniSpearMan)
  local frameW = (ref and ref.frameW) or basePx
  local pixelScale = aSize / math.max(1, frameW)

  -- Choose icon image based on timer state (open when complete or fading)
  local timerComplete = (timer.t or 0) >= (timer.dur or 0)
  local icon
  if timerComplete or timer.state == 'fading' then
    icon = assets and assets.ui and (assets.ui.battleReadyOpen or assets.ui.battleReadyClosed)
  else
    icon = assets and assets.ui and (assets.ui.battleReadyClosed or assets.ui.battleReadyOpen)
  end
  if not icon then return false end
  local iw, ih = icon:getWidth(), icon:getHeight()
  -- Placement (same as draw; anchor bottom-right by default)
  local cfg = (ui.battle and ui.battle.readyIcon) or {}
  local padX = math.floor(((cfg.padX ~= nil) and cfg.padX or 8) * ui.scale)
  local padY = math.floor(((cfg.padY ~= nil) and cfg.padY or 12) * ui.scale)
  local anchor = cfg.anchor or 'bottom-right'
  local sw = math.floor(iw * pixelScale + 0.5)
  local sh = math.floor(ih * pixelScale + 0.5)
  local px, py
  if anchor == 'bottom-right' then
    px = math.floor(area.x + area.w - sw - padX + 0.5)
    py = math.floor(area.y + area.h - sh - padY + 0.5)
  else
    px = math.floor(area.x + area.w - sw - padX + 0.5)
    py = math.floor(area.y + math.max(0, math.floor(area.h * 0.12)) + 0.5)
  end

  -- Jitter (same as draw) – keeps hit rect in sync with visual
  local prog = math.max(0, math.min(1, (timer.t or 0) / (timer.dur or 1)))
  local isFading = (timer.state == 'fading')
  local function smoothstep(a, b, x)
    local t = math.max(0, math.min(1, (x - a) / (b - a)))
    return t * t * (3 - 2 * t)
  end
  local u = smoothstep(0.70, 1.00, prog)
  local ampMax = 1
  local ampPx = (u > 0.02 and not isFading) and ampMax or 0
  local tnow = love.timer.getTime()
  local f1 = 0.9 + 1.1 * u
  local f2 = 1.2 + 0.8 * u
  local f3 = 1.0 + 1.0 * u
  local f4 = 1.4 + 0.6 * u
  local s1 = math.sin(2 * math.pi * f1 * tnow)
  local s2 = math.sin(2 * math.pi * f2 * tnow)
  local c1 = math.cos(2 * math.pi * f3 * tnow)
  local c2 = math.sin(2 * math.pi * f4 * tnow)
  local blendX = 0.42 * (s1 + 0.5 * s2)
  local blendY = 0.42 * (c1 + 0.5 * c2)
  local jx = math.floor(ampPx * blendX + 0.5)
  local jy = math.floor(ampPx * blendY + 0.5)

  local baseCX = px + math.floor(sw / 2 + 0.5)
  local baseCY = py + math.floor(sh / 2 + 0.5)
  local icx = baseCX + jx
  local icy = baseCY + jy

  -- Determine visual alpha of the icon/ring (appear/fade), and ring geometry (same as draw)
  -- Use existing prog/isFading computed above for jitter; recompute visibility alphas
  local fadeAlpha = 1.0
  if isFading then
    local fd = timer.fadeDur or 0.6
    local ft = math.max(0, math.min(fd, timer.fadeT or 0))
    fadeAlpha = math.max(0, math.min(1, 1 - ft / fd))
  end
  local appearAlpha = 1.0
  if not isFading then
    local ad = timer.appearDur or 0.35
    local at = math.max(0, math.min(ad, timer.appearT or 0))
    appearAlpha = math.max(0, math.min(1, at / ad))
  end
  local visAlpha = isFading and fadeAlpha or appearAlpha
  if visAlpha <= 0.05 then
    -- Not visible enough to consider hover
    return false
  end

  -- Ring params
  local cx = baseCX - math.floor(2.5 * pixelScale + 0.5) + jx
  local cy = baseCY + jy
  local r = math.floor((math.max(sw, sh) * 0.24 + 1) + 0.5)
  local lw = math.max(2, math.floor(2.0 * pixelScale + 0.2))
  local startAng = -math.pi / 2
  local fadeFill = (timer and timer.manualStart) and prog or 1
  local fill = isFading and fadeFill or prog
  local endAng = startAng + (2 * math.pi * fill)

  -- Treat the entire ring band (full 360° annulus) as hover area, regardless of fill
  do
    local dx = mx - cx
    local dy = my - cy
    local dist = math.sqrt(dx * dx + dy * dy)
    local ringInner = math.max(0, r - lw * 0.5)
    local ringOuter = r + lw * 0.5
    if dist >= ringInner and dist <= ringOuter then
      return true
    end
  end

  -- Alpha hit-test using icon imagedata if available
  local idata
  if assets and assets.ui then
    if timerComplete or timer.state == 'fading' then
      idata = assets.ui.battleReadyOpenData or assets.ui.battleReadyClosedData
    else
      idata = assets.ui.battleReadyClosedData or assets.ui.battleReadyOpenData
    end
  end
  if idata and ui and ui.tooltip and ui.tooltip.hitTestImageAlpha then
    return ui.tooltip:hitTestImageAlpha(idata, icx, icy, pixelScale, pixelScale, iw / 2, ih / 2, mx, my, 0.05)
  else
    -- Fallback: rectangle hit test
    local left = icx - math.floor(sw / 2)
    local top  = icy - math.floor(sh / 2)
    return (mx >= left and mx < (left + sw) and my >= top and my < (top + sh))
  end
end

function M.drawStoneQuestModal(ui, area, battlefield, assets, gx, gy, gw, gh)
  assets.ui = assets.ui or {}

  -- Lazy load stone quest difficulty badges
  if not assets.ui.stoneQuestGradeIcons then
    assets.ui.stoneQuestGradeIcons = {}
    local gradePaths = {
      ['하'] = 'src/sprites/icons/stoneicon/00Cgrade.png',
      ['중'] = 'src/sprites/icons/stoneicon/00Bgrade.png',
      ['상'] = 'src/sprites/icons/stoneicon/00Agrade.png',
    }
    for diff, path in pairs(gradePaths) do
      local ok, gimg = pcall(love.graphics.newImage, path)
      if ok and gimg then
        gimg:setFilter('nearest', 'nearest')
        assets.ui.stoneQuestGradeIcons[diff] = gimg
      else
        assets.ui.stoneQuestGradeIcons[diff] = false
      end
    end
  end

  -- Lazy load stone quest information icon (REMOVED as requested)
  if assets.ui.stoneQuestInfoIcon == nil then
    assets.ui.stoneQuestInfoIcon = false
  end

  -- Lazy load card background
  if not assets.ui.stoneQuest then
    local p = 'src/sprites/background/mainbackground/stonequest.png'
    local ok, img = pcall(love.graphics.newImage, p)
    if ok and img then
      img:setFilter('nearest', 'nearest')
      assets.ui.stoneQuest = img
    end
  end

  if not assets.ui.stoneQuestLocked then
    local p = 'src/sprites/background/mainbackground/stonequestlocked.png'
    local ok, img = pcall(love.graphics.newImage, p)
    if ok and img then
      img:setFilter('nearest', 'nearest')
      assets.ui.stoneQuestLocked = img
    end
  end

  if not assets.ui.stoneLockIcon then
    local p = 'src/sprites/icons/stoneicon/000lock.png'
    local ok, img = pcall(love.graphics.newImage, p)
    if ok and img then
      img:setFilter('nearest', 'nearest')
      assets.ui.stoneLockIcon = img
    end
  end

  -- Lazy load modal background
  if not assets.ui.stoneQuestBackground then
    local p = 'src/sprites/background/mainbackground/stonequestbackground.png'
    local ok, img = pcall(love.graphics.newImage, p)
    if ok and img then
      img:setFilter('nearest', 'nearest')
      assets.ui.stoneQuestBackground = img
    end
  end

  local img = assets.ui.stoneQuest
  if not img then return end

  local function roundPx(v)
    return math.floor((v or 0) + 0.5)
  end

  -- Background overlay removed: using shop-mode background from main.lua
  -- to avoid extra overlapping layers as requested.

  -- Initialize stone quests if not exist
  if ui and not ui._stoneQuests then
    ui._stoneQuests = {}
    -- Initialize hover progs too
    ui._stoneQuestHoverProgs = { 0, 0, 0 }
    -- Build state from battlefield for quest appearanceCondition checks
    local questState = {}
    if battlefield then
      questState.wave = battlefield.wave and battlefield.wave.id or 1
      questState.essence = battlefield.essence or 0
    end
    questState.activeQuests = ui._stoneQuests
    local allStones = Stone.getAll()
    for _, s in ipairs(allStones) do
      ui._stoneQuests[s.key] = Stone.getRandomQuestNumber(s.key, questState)
    end
  end

  local mx, my = (ui and ui.tooltip and ui.tooltip.mouseX) or -999, (ui and ui.tooltip and ui.tooltip.mouseY) or -999
  local dt = love.timer.getDelta()
  local stoneInfoTooltip = nil

  -- Initialize owned stones tracker
  ui._ownedStones = ui._ownedStones or { 0, 0, 0 }
  ui._stoneQuestCardHitAreas = ui._stoneQuestCardHitAreas or {}

  -- Reuse exact layout logic from Class Selection Modal
  local rw, rh = gw, gh
  -- Load config
  local cfg = ui.imprintPanel and ui.imprintPanel.promotionBar and ui.imprintPanel.promotionBar.stoneQuestCards
  local cardW = math.floor(math.min((cfg and cfg.cardW) or 180, rw * 0.28))
  local cardH = math.floor(math.min((cfg and cfg.cardH) or 320, rh * 0.80))
  local gapMul = (cfg and cfg.gapMul) or (ui and ui.classCard and ui.classCard.gapMul) or 0.20
  local gap = math.floor(cardW * gapMul)

  local allStones = Stone.getAll()
  local nCards = 3 -- Standard 3 slots
  local totalW = cardW * nCards + gap * (nCards - 1)
  local startX = gx + math.floor((rw - totalW) / 2)
  local yBase = gy + math.floor((rh - cardH) / 2)

  local pad = math.floor(12 * (ui.scale or 1))

  love.graphics.setColor(1, 1, 1, 1)
  for i = 1, nCards do
    local x = roundPx(startX + (i - 1) * (cardW + gap))
    local y = roundPx(yBase)

    local cardCfg = cfg and cfg[i]
    local stoneDef = allStones[i]

    -- Check completion state for hover behavior
    local isComplete = false
    local stoneMaxSlots = 1
    local stoneOwnedCount = (ui._ownedStones and ui._ownedStones[i]) or 0
    local isSlotFull = stoneOwnedCount >= stoneMaxSlots
    if stoneDef then
      local qNum = ui._stoneQuests[stoneDef.key]
      local qDef = Stone.getQuestDef(stoneDef.key, qNum)
      local curProgress = (qDef and qDef.current) or 0
      local maxProgress = (qDef and qDef.target) or 1
      isComplete = curProgress >= maxProgress
    end

    -- Hover logic (enabled only when quest is complete/receivable and slot not full)
    local hovered = false
    if isComplete and not isSlotFull then
      if mx >= x and mx < x + cardW and my >= y and my < y + cardH then
        hovered = true
      end
    end

    -- Store hit area for click handling
    ui._stoneQuestCardHitAreas[i] = {
      x = x,
      y = y,
      w = cardW,
      h = cardH,
      canClaim = isComplete and not isSlotFull,
      stoneDef = stoneDef,
    }

    -- Smooth hover lift animation
    ui._stoneQuestHoverProgs = ui._stoneQuestHoverProgs or { 0, 0, 0 }
    local hProg = ui._stoneQuestHoverProgs[i] or 0
    local target = hovered and 1 or 0
    hProg = hProg + (target - hProg) * math.min(dt * 12, 1)
    ui._stoneQuestHoverProgs[i] = hProg

    local liftPx = (cfg and cfg.hover and cfg.hover.liftPx) or 6
    local curLift = math.floor(liftPx * hProg + 0.5)
    y = y - curLift

    -- 0. Natural light glow (Behind card): Bright center, smooth radial fade
    -- Implemented to ensure top and bottom are visible on tall cards (180x320)
    if isComplete and not isSlotFull then
      local gh = getRoGlowShader()
      local wp = getWhitePixel()
      if gh and wp then
        local oldShader = love.graphics.getShader()
        local oldMode, oldAlphaMode = love.graphics.getBlendMode()

        love.graphics.setShader(gh)
        love.graphics.setBlendMode('add', 'alphamultiply')

        -- Use stone-specific color if available, else a warm default
        local gCol = (stoneDef and stoneDef.glowColor) or { 0.95, 0.88, 0.75 }
        -- Pulse effect for a more "living" natural light
        local pulse = 0.85 + 0.15 * math.sin(love.timer.getTime() * 3.5)
        local baseAlphaMult = 0.45
        gh:send('glowColor', { gCol[1], gCol[2], gCol[3], baseAlphaMult * pulse * (0.6 + 0.4 * hProg) })

        -- Elliptical scaling to account for the card's tall aspect ratio (ensure top/bottom visibility)
        -- Height scale increased further to ensure the glow is clearly visible at the top and bottom
        local bloomW = cardW * 2.4
        local bloomH = cardH * 2.0
        local cx = x + math.floor(cardW * 0.5)
        local cy = y + math.floor(cardH * 0.5)
        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.draw(wp, cx, cy, 0, bloomW, bloomH, 0.5, 0.5)

        love.graphics.setShader(oldShader)
        love.graphics.setBlendMode(oldMode, oldAlphaMode)
      end
    end

    -- 1. Draw card background
    local drawImg = img
    if isSlotFull and assets.ui.stoneQuestLocked then
      drawImg = assets.ui.stoneQuestLocked
    end
    local iw, ih = drawImg:getDimensions()
    local scale = 2
    local drawW, drawH = iw * scale, ih * scale
    local dx = x + math.floor((cardW - drawW) / 2 + 0.5)
    local dy = y + math.floor((cardH - drawH) / 2 + 0.5)

    -- Hover outline (exactly same as class selection cards: binary on/off)
    if hovered then
      local sh = getImageOutlineShader()
      if sh then
        love.graphics.setShader(sh)
        sh:send('texelStep', { 1.0 / (iw * scale), 1.0 / (ih * scale) })
        sh:send('outlineColor', { 0.93, 0.90, 0.95, 1.0 })
        sh:send('threshold', 0.01)
        sh:send('radiusPx', 2.0)
        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.draw(drawImg, dx, dy, 0, scale, scale)
        love.graphics.setShader()
      end
    end

    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.draw(drawImg, dx, dy, 0, scale, scale)

    -- 2. Draw Stone Info (if exists for this slot and not full)
    if stoneDef and not isSlotFull then
      -- 3.5. Calculate Progress early for hover/status
      local qNum = ui._stoneQuests[stoneDef.key]
      local qDef = Stone.getQuestDef(stoneDef.key, qNum)

      -- Draw difficulty badge (하=C, 중=B, 상=A)
      do
        local diff = (qDef and qDef.difficulty) or (stoneDef.questRequirements and stoneDef.questRequirements.difficulty)
        local gimg = assets.ui.stoneQuestGradeIcons and assets.ui.stoneQuestGradeIcons[diff]
        if gimg then
          local giw, gih = gimg:getDimensions()
          local gcfgShared = (cfg and cfg.grade) or {}
          local gcfgCard = (cardCfg and cardCfg.grade) or {}
          local gscale = (gcfgCard.scale or gcfgShared.scale or 2)
          local gxOff = (gcfgCard.x ~= nil) and gcfgCard.x or (gcfgShared.x or -10)
          local gyOff = (gcfgCard.y ~= nil) and gcfgCard.y or (gcfgShared.y or 12)
          local gxBadge = x + cardW - giw * gscale + math.floor((gxOff or 0) * (ui.scale or 1) + 0.5)
          local gyBadge = y + math.floor((gyOff or 0) * (ui.scale or 1) + 0.5)
          love.graphics.setColor(1, 1, 1, 1)
          love.graphics.draw(gimg, gxBadge, gyBadge, 0, gscale, gscale)
        end
      end

      -- Information icon (000information.png) REMOVED as requested.
      -- Tooltip logic moved to stone icon hover below.

      local curProgress = (qDef and qDef.current) or 0
      local maxProgress = (qDef and qDef.target) or 1
      local progress = math.max(0, math.min(1, curProgress / math.max(1, maxProgress)))
      -- (isComplete is already calculated above the background drawing)

      -- Load stone icon lazily if needed
      assets.ui.stoneIcons = assets.ui.stoneIcons or {}
      local sIcon = assets.ui.stoneIcons[stoneDef.key]
      if sIcon == nil then
        local ok, sImg = pcall(love.graphics.newImage, stoneDef.icon)
        if ok and sImg then
          sImg:setFilter('nearest', 'nearest')
          assets.ui.stoneIcons[stoneDef.key] = sImg
          sIcon = sImg
        else
          assets.ui.stoneIcons[stoneDef.key] = false
        end
      end

      -- Position icon similarly to unit sprites (top half of card)
      local iconBoxH = math.floor(cardH * 0.45)
      local iconBoxW = math.floor(cardW * 0.80)
      local ix = x + math.floor((cardW - iconBoxW) / 2)

      -- Moved down slightly as requested (added +24 to current offset logic)
      local baseIconOffY = (ui.classCard and ui.classCard.iconOffsetY or -8)
      local iconOffX = (cardCfg and cardCfg.icon and cardCfg.icon.x or 0) * (ui.scale or 1)
      local iconOffY = (cardCfg and cardCfg.icon and cardCfg.icon.y or 24) * (ui.scale or 1)
      local iy = y + pad + baseIconOffY + iconOffY

      if sIcon then
        local siw, sih = sIcon:getDimensions()
        -- User requested a fixed 2x scale for stone icons
        local sScale = 2

        local sdx = ix + math.floor((iconBoxW - siw * sScale) / 2 + 0.5) + iconOffX
        local sdy = iy + math.floor((iconBoxH - sih * sScale) / 2 + 0.5)

        -- Pixelated shadow using the game's shadow module
        -- individual pixels match sprite pixels (2x)
        -- Adjusted for a rounder, more organic shadow shape like unit shadows
        -- Using a lower 'power' (1.6) and slightly different proportions
        -- to prevent the "long square" look at high magnification.
        -- Use the same shadow parameters as Magnus for a consistent look
        -- but slightly reduced width (16 instead of 18) as requested.
        -- height ratio ~0.4 -> 6.4 -> 6px height
        local sw = 16
        local sh = 6

        -- Push shadow down slightly so it's not tucked too far under the icon
        local yOffset = 2 * sScale
        Shadow.draw(sdx + (siw * sScale) / 2, sdy + sih * sScale + yOffset, sw, sh, sScale, 1.0, nil, 2.0)

        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.draw(sIcon, sdx, sdy, 0, sScale, sScale)

        -- Tooltip Trigger: Hovering over the Stone Icon
        local sW = siw * sScale
        local sH = sih * sScale
        if mx >= sdx and mx < sdx + sW and my >= sdy and my < sdy + sH then
          local probs = stoneDef and stoneDef.effect and stoneDef.effect.type == 'unit_spawn_probability' and
              stoneDef.effect.probabilities or nil
          if probs then
            stoneInfoTooltip = {
              anchorX = sdx + math.floor(sW * 0.5 + 0.5),
              anchorY = sdy + math.floor(sH + 4), -- Slightly below the icon
              probs = probs,
              stoneName = lang.getStoneName(stoneDef.key, stoneDef.name, _G.currentGameLang or 'ko'),
            }
          end
        end
      end

      -- 3. Draw Name (Modified: Strip English part)
      local _sncgl = _G.currentGameLang or 'ko'
      local name
      if _sncgl == 'en' and stoneDef.key then
        name = lang.getStoneName(stoneDef.key, nil, 'en')
      end
      if not name then
        local rawName = stoneDef.name
        name = rawName:match("^(.-)%s*%(") or rawName
      end
      local nameFont = ui.font or love.graphics.getFont()
      if nameFont and nameFont.setFilter then
        nameFont:setFilter('nearest', 'nearest')
        love.graphics.setFont(nameFont)
      end
      local nameW = nameFont:getWidth(name)

      local nameOffX = (cardCfg and cardCfg.name and cardCfg.name.x or 0) * (ui.scale or 1)
      local nameOffY = (cardCfg and cardCfg.name and cardCfg.name.y or 0) * (ui.scale or 1)

      local nameX = x + math.floor((cardW - nameW) / 2) + nameOffX
      local nameY = iy + iconBoxH + pad + (ui.classCard and ui.classCard.nameOffsetY or -8) + nameOffY

      love.graphics.setColor(0.23, 0.20, 0.16, 1) -- Same dark brown as class cards
      love.graphics.print(name, nameX, nameY)

      -- 3.5. Draw Progress Bar (under Name) with quest progress
      local barW = math.floor((cfg and cfg.barW or (cardW * 0.55)) * (ui.scale or 1))
      local barH = math.floor((cfg and cfg.barH or 4) * (ui.scale or 1))

      local barOffX = (cardCfg and cardCfg.bar and cardCfg.bar.x or 0) * (ui.scale or 1)
      local barOffY = (cardCfg and cardCfg.bar and cardCfg.bar.y or 0) * (ui.scale or 1)
      local progTextOffX = (cardCfg and cardCfg.progText and cardCfg.progText.x or 0) * (ui.scale or 1)
      local progTextOffY = (cardCfg and cardCfg.progText and cardCfg.progText.y or 4) * (ui.scale or 1)

      -- Progress text "N/N" drawn above the bar
      local progText = string.format("%d/%d", curProgress, maxProgress)
      local ptScale = (cfg and cfg.progTextScale or 1.0)
      local ptW = nameFont:getWidth(progText)
      local ptH = nameFont:getHeight()
      local progTextY = nameY + nameFont:getHeight() + progTextOffY

      local barX = x + math.floor((cardW - barW) / 2) + barOffX
      local barY = progTextY + math.floor(ptH * ptScale + 0.5) + 3 + barOffY

      -- Progress text color matches completion state
      if isComplete then
        local clr = (cfg and cfg.completeColor) or { 0.15, 0.55, 0.25, 1 }
        love.graphics.setColor(clr)
      else
        local clr = (cfg and cfg.incompleteColor) or { 0.82, 0.52, 0.10, 1 }
        love.graphics.setColor(clr)
      end
      love.graphics.print(progText, math.floor(barX + progTextOffX), math.floor(progTextY), 0, ptScale, ptScale)

      -- Sandbox mode: draw +/- buttons next to progress text
      if battlefield and battlefield.sandboxMode then
        local btnSize = math.floor(10 * (ui.scale or 1))
        local btnGap = math.floor(3 * (ui.scale or 1))
        local progTextDrawX = math.floor(barX + progTextOffX)
        local progTextDrawW = math.floor(ptW * ptScale + 0.5)
        local plusX = progTextDrawX + progTextDrawW + btnGap
        local plusY = math.floor(progTextY)
        local minusX = plusX + btnSize + btnGap
        -- Plus button
        love.graphics.setColor(0.2, 0.75, 0.2, 1)
        love.graphics.rectangle('fill', plusX, plusY, btnSize, btnSize)
        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.print('+', plusX + math.floor(btnSize * 0.25), plusY - 1, 0, ptScale, ptScale)
        -- Minus button
        love.graphics.setColor(0.75, 0.2, 0.2, 1)
        love.graphics.rectangle('fill', minusX, plusY, btnSize, btnSize)
        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.print('-', minusX + math.floor(btnSize * 0.3), plusY - 1, 0, ptScale, ptScale)
        -- Store hit areas for click handling
        ui._stoneQuestSandboxBtns = ui._stoneQuestSandboxBtns or {}
        ui._stoneQuestSandboxBtns[i] = {
          plus = { x = plusX, y = plusY, w = btnSize, h = btnSize },
          minus = { x = minusX, y = plusY, w = btnSize, h = btnSize },
        }
      end

      -- Background (uses barBgColor from config for better contrast)
      local barBgClr = (cfg and cfg.barBgColor) or { 0.38, 0.35, 0.26, 0.60 }
      love.graphics.setColor(barBgClr)
      love.graphics.rectangle('fill', barX, barY, barW, barH)

      -- Progress Fill (uses completeColor if 100%, else incompleteColor)
      if progress > 0 then
        local fillW = math.max(1, math.floor(barW * progress))
        local fillClr
        if progress >= 0.999 then
          fillClr = (cfg and cfg.completeColor) or { 0.15, 0.55, 0.25, 1 }
        else
          fillClr = (cfg and cfg.incompleteColor) or { 0.62, 0.58, 0.44, 1 }
        end
        love.graphics.setColor(fillClr)

        -- Center the fill within the bar background if it's smaller than barW
        -- But normally progress bar fills from left, so we keep x=barX.
        -- If "중간 정렬" refers to the bar itself being centered in the card, that is already handled by barX.
        -- If it refers to the fill growing from center, that's unusual but possible.
        -- Assuming the user meant the bar system itself should be centered (which it is),
        -- or perhaps the text relative to the bar.
        love.graphics.rectangle('fill', barX, barY, fillW, barH)
      end

      -- 4. Draw Quest Info
      if qDef then
        local _qcgl = _G.currentGameLang or 'ko'
        local qText = lang.getQuestName(qDef.id, qDef.name or '', _qcgl)
        -- Wrap text for description
        local descW = math.floor((cfg and cfg.descW or 140) * (ui.scale or 1))
        local wrappedWidth, wrappedLines = nameFont:getWrap(qText, descW)

        local descOffX = (cardCfg and cardCfg.desc and cardCfg.desc.x or 0) * (ui.scale or 1)
        local descOffY = (cardCfg and cardCfg.desc and cardCfg.desc.y or 10) * (ui.scale or 1)
        local lineSpacing = math.floor(((cfg and cfg.lineSpacing) or 2) * (ui.scale or 1))

        -- Move description down to account for the bar
        local qY = barY + barH + descOffY

        love.graphics.setColor(0.325, 0.275, 0.216, 1) -- #534637
        for lineIdx, lineText in ipairs(wrappedLines) do
          -- Left-aligned to the start of the bar
          local ly = qY + (lineIdx - 1) * (nameFont:getHeight() + lineSpacing)
          love.graphics.print(lineText, barX + descOffX, ly)
        end

        -- 5. Draw Status Text (미완료 / 수령)
        local statusOffX = (cardCfg and cardCfg.status and cardCfg.status.x or 0) * (ui.scale or 1)
        local statusOffY = (cardCfg and cardCfg.status and cardCfg.status.y or 40) * (ui.scale or 1)

        local _scgl2 = _G.currentGameLang or 'ko'
        local statusText = isComplete
            and lang.getText('quest_status_complete', _scgl2)
            or lang.getText('quest_status_incomplete', _scgl2)
        local stW = nameFont:getWidth(statusText)
        local stX = x + math.floor((cardW - stW) / 2) + statusOffX
        -- Fix the Y position so it doesn't depend on the number of description lines
        local stY = qY + nameFont:getHeight() + statusOffY

        -- Completed state gets the config's completeColor, incomplete gets incompleteColor
        if isComplete then
          local clr = (cfg and cfg.completeColor) or { 0.15, 0.55, 0.25, 1 }
          love.graphics.setColor(clr)
        else
          local clr = (cfg and cfg.incompleteColor) or { 0.62, 0.58, 0.44, 1 }
          love.graphics.setColor(clr)
        end
        love.graphics.print(statusText, stX, stY)
      end
    end

    -- 6. Draw Slot Count Text (e.g. "0/1") below card (only if card has content)
    if stoneDef then
      do
        -- Lazy-load imprint panel font (Galmuri9WS.fnt)
        if not assets.ui._stoneSlotFont then
          local baseFontPath = 'src/data/font/Galmuri9WS.fnt'
          local resolvedFontPath = require('src.data.font_resolver').resolve(baseFontPath)
          local okf, sf = pcall(love.graphics.newFont, resolvedFontPath)
          if okf and sf then
            sf:setFilter('nearest', 'nearest')
            if (_G.currentGameLang or 'ko') == 'zh' and _G.registerChineseShadowFont then
              _G.registerChineseShadowFont(sf)
            end
            if (_G.currentGameLang or 'ko') == 'zh' and _G.registerChineseLatinFallbackFont and love.filesystem.getInfo(baseFontPath) then
              local fallbackPath = _G.resolveChineseLatinFallbackPath and _G.resolveChineseLatinFallbackPath(baseFontPath) or baseFontPath
              local okFallback, fallback = pcall(love.graphics.newFont, fallbackPath)
              if okFallback and fallback then
                fallback:setFilter('nearest', 'nearest')
                _G.registerChineseLatinFallbackFont(sf, fallback)
              end
            end
            assets.ui._stoneSlotFont = sf
          else
            assets.ui._stoneSlotFont = false
          end
        end
        local slotFont = assets.ui._stoneSlotFont
        if slotFont then
          local stCfgShared = (cfg and cfg.slotText) or {}
          local stCfgCard = (cardCfg and cardCfg.slotText) or {}
          local stScale = stCfgCard.scale or stCfgShared.scale or 1
          local stCurSlots = (ui._ownedStones and ui._ownedStones[i]) or 0
          local stMaxSlots = 1
          local stColor = stCfgCard.color or stCfgShared.color or { 1, 1, 1, 1 }
          local stLetterSpacing = (stCfgCard.letterSpacing or stCfgShared.letterSpacing or 2) * (ui.scale or 1)
          local stOffX = (stCfgCard.x ~= nil and stCfgCard.x or (stCfgShared.x or 0)) * (ui.scale or 1)
          local stOffY = (stCfgCard.y ~= nil and stCfgCard.y or (stCfgShared.y or 6)) * (ui.scale or 1)
          local slotStr = string.format('%d/%d', stCurSlots, stMaxSlots)
          local prevFont = love.graphics.getFont()
          love.graphics.setFont(slotFont)
          -- Calculate total width with letter spacing
          local totalW = 0
          for ci = 1, #slotStr do
            local ch = slotStr:sub(ci, ci)
            totalW = totalW + slotFont:getWidth(ch) * stScale
            if ci < #slotStr then totalW = totalW + stLetterSpacing end
          end
          local stXPos = x + math.floor((cardW - totalW) / 2 + 0.5) + stOffX
          local stYPos = y + curLift + cardH + stOffY -- restore lift so it's relative to original card bottom
          love.graphics.setColor(stColor)
          -- Draw each character with spacing
          local cx = stXPos
          for ci = 1, #slotStr do
            local ch = slotStr:sub(ci, ci)
            love.graphics.print(ch, cx, stYPos, 0, stScale, stScale)
            cx = cx + slotFont:getWidth(ch) * stScale + stLetterSpacing
          end
          if prevFont then love.graphics.setFont(prevFont) end
        end
      end

      if isSlotFull and assets.ui.stoneLockIcon then
        local lockImg = assets.ui.stoneLockIcon
        local lw, lh = lockImg:getDimensions()
        local lScale = 2
        local ldx = x + math.floor((cardW - lw * lScale) / 2 + 0.5)
        local ldy = y + math.floor((cardH - lh * lScale) / 2 + 0.5)
        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.draw(lockImg, ldx, ldy, 0, lScale, lScale)

        -- Draw "잠김" exact where "미완료" was
        local nameFont = ui.font or love.graphics.getFont()
        if nameFont and nameFont.setFilter then
          nameFont:setFilter('nearest', 'nearest')
        end
        local iconBoxH = math.floor(cardH * 0.45)
        local baseIconOffY = (ui.classCard and ui.classCard.iconOffsetY or -8)
        local iconOffY = (cardCfg and cardCfg.icon and cardCfg.icon.y or 24) * (ui.scale or 1)
        local iy = y + pad + baseIconOffY + iconOffY
        local nameOffY = (cardCfg and cardCfg.name and cardCfg.name.y or 0) * (ui.scale or 1)
        local nameY = iy + iconBoxH + pad + (ui.classCard and ui.classCard.nameOffsetY or -8) + nameOffY
        local progTextOffY = (cardCfg and cardCfg.progText and cardCfg.progText.y or 4) * (ui.scale or 1)
        local progTextY = nameY + nameFont:getHeight() + progTextOffY
        local ptScale = (cfg and cfg.progTextScale or 1.0)
        local barOffY = (cardCfg and cardCfg.bar and cardCfg.bar.y or 0) * (ui.scale or 1)
        local barY = progTextY + math.floor(nameFont:getHeight() * ptScale + 0.5) + 3 + barOffY
        local barH = math.floor((cfg and cfg.barH or 4) * (ui.scale or 1))
        local descOffY = (cardCfg and cardCfg.desc and cardCfg.desc.y or 10) * (ui.scale or 1)
        local qY = barY + barH + descOffY
        local statusOffX = (cardCfg and cardCfg.status and cardCfg.status.x or 0) * (ui.scale or 1)
        local statusOffY = (cardCfg and cardCfg.status and cardCfg.status.y or 40) * (ui.scale or 1)
        local stY = qY + nameFont:getHeight() + statusOffY

        local statusText = lang.getText('quest_status_locked', _G.currentGameLang or 'ko')
        local prevFont = love.graphics.getFont()
        love.graphics.setFont(nameFont)
        local stW = nameFont:getWidth(statusText)
        local stX = x + math.floor((cardW - stW) / 2) + statusOffX

        local clr = (cfg and cfg.incompleteColor) or { 0.62, 0.58, 0.44, 1 }
        love.graphics.setColor(clr)
        love.graphics.print(statusText, stX, stY)
        if prevFont then love.graphics.setFont(prevFont) end
      end
    end -- if stoneDef (slot text)
  end

  -- Information icon hover tooltip (slot-book-like probability panel)
  do
    local tip = stoneInfoTooltip
    if tip and ui and ui.tooltip then
      local font = (ui.tooltip and ui.tooltip.font) or ui.font
      if font then love.graphics.setFont(font) end

      local scale = ui.scale or 1
      local pad = (ui and ui.tooltip and ui.tooltip.padPx) or math.floor(6 * scale + 0.5)
      local rowGap = (ui and ui.slotBookIcon and ui.slotBookIcon.tooltipRowGapPx)
          or math.floor(4 * scale + 0.5)
      local textH = (font and font:getHeight() or 8)

      local ug = (Constants and Constants.unitGrades) or {}
      local order = ug.order or { 'normal', 'advanced', 'rare', 'legendary', 'prism' }
      local labels = ug.labels or {}
      local colors = ug.colors or {}

      local labelGap = (ui and ui.slotBookIcon and ui.slotBookIcon.tooltipIconGapPx)
          or math.floor(12 * scale + 0.5)

      local lockW = math.max(7, math.floor(textH * 0.80 + 0.5))
      local lockH = math.max(8, math.floor(textH * 0.90 + 0.5))
      local function measureProbabilityText(text)
        local mixedMeasure = rawget(_G, 'measureChineseMixedTextWidth')
        if type(mixedMeasure) == 'function' then
          local ok, w = pcall(mixedMeasure, text, font)
          if ok and type(w) == 'number' then return w end
        end
        return font and font:getWidth(text) or 0
      end
      local maxLabelW, maxPctW = 0, 0
      local rows = {}
      for _, k in ipairs(order) do
        local p = tonumber(tip.probs and tip.probs[k]) or 0
        local locked = p <= 0
        local pct = string.format('%.1f%%', p * 100)
        if p * 100 == math.floor(p * 100) then
          pct = string.format('%d%%', p * 100)
        end
        local label = lang.getGradeLabel(k, labels[k] or lang.getGradeLabel(k, k, 'en') or k,
          _G.currentGameLang or 'ko')
        local lw = measureProbabilityText(label)
        local pw = locked and lockW or measureProbabilityText(pct)
        if lw > maxLabelW then maxLabelW = lw end
        if pw > maxPctW then maxPctW = pw end
        rows[#rows + 1] = { key = k, label = label, pct = pct, locked = locked }
      end

      local contentW = maxLabelW + labelGap + maxPctW
      local extraLeft = (ui and ui.slotBookIcon and ui.slotBookIcon.tooltipPadLeftPx) or math.floor(2 * scale + 0.5)
      local extraRight = (ui and ui.slotBookIcon and ui.slotBookIcon.tooltipPadRightPx) or math.floor(2 * scale + 0.5)
      local extraTop = (ui and ui.slotBookIcon and ui.slotBookIcon.tooltipPadTopPx) or math.floor(2 * scale + 0.5)
      local extraBot = (ui and ui.slotBookIcon and ui.slotBookIcon.tooltipPadBottomPx) or math.floor(3 * scale + 0.5)
      local boxW = pad * 2 + extraLeft + extraRight + contentW
      local boxH = pad * 2 + extraTop + extraBot + (#rows * textH) + ((#rows - 1) * rowGap)

      local gap = (ui and ui.slotBookIcon and ui.slotBookIcon.tooltipGapPx)
          or math.floor(6 * scale + 0.5)
      local px = tip.anchorX - math.floor(boxW * 0.5 + 0.5)
      local py = tip.anchorY + gap
      local offX = (ui and ui.slotBookIcon and ui.slotBookIcon.tooltipOffsetX) or 0
      local offY = (ui and ui.slotBookIcon and ui.slotBookIcon.tooltipOffsetY) or 0
      px = px + offX
      py = py + offY + 2
      if px + boxW > (ui.virtual.W - 2) then px = (ui.virtual.W - 2) - boxW end
      if px < 2 then px = 2 end
      if py + boxH > (ui.virtual.H - 2) then py = (ui.virtual.H - 2) - boxH end
      if py < 2 then py = 2 end

      if ui.tooltip.drawPixelRoundedRect then
        ui.tooltip:drawPixelRoundedRect(math.floor(px + 0.5), math.floor(py + 0.5), boxW, boxH, { 0, 0, 0, 0.85 }, nil)
      else
        love.graphics.setColor(0, 0, 0, 0.85)
        love.graphics.rectangle('fill', math.floor(px + 0.5), math.floor(py + 0.5), boxW, boxH, 6, 6)
      end

      local tx = math.floor(px + pad + extraLeft + 0.5)
      local ty = math.floor(py + pad + extraTop + 0.5)

      local function drawProbabilityLockIcon(x, y)
        local w, h = lockW, lockH
        local bodyW = math.max(5, math.floor(w * 0.86 + 0.5))
        local bodyH = math.max(4, math.floor(h * 0.52 + 0.5))
        local bodyX = math.floor(x + (w - bodyW) * 0.5 + 0.5)
        local bodyY = math.floor(y + h - bodyH + 0.5)
        local shackleW = math.max(4, bodyW - 2)
        local shackleH = math.max(3, math.floor(h * 0.45 + 0.5))
        local shackleX = math.floor(x + (w - shackleW) * 0.5 + 0.5)
        local shackleY = math.floor(y + 1 + 0.5)

        love.graphics.setColor(0.48, 0.48, 0.48, 1)
        love.graphics.rectangle('line', shackleX, shackleY, shackleW, shackleH, 2, 2)
        love.graphics.rectangle('fill', bodyX, bodyY, bodyW, bodyH)
        love.graphics.setColor(0.28, 0.28, 0.28, 1)
        love.graphics.rectangle('fill', bodyX + math.floor(bodyW * 0.5), bodyY + 2, 1, math.max(1, bodyH - 3))
      end

      for _, row in ipairs(rows) do
        local c = colors[row.key] or { 1, 1, 1, 1 }
        if row.key == 'prism' then
          local t = love.timer.getAtTime and love.timer.getAtTime() or (love.timer.getTime() or 0)
          local phase = (t * 0.5) % 1.0
          local twoPi = 2 * math.pi
          local pr = 0.7 + 0.3 * math.cos(twoPi * (phase + 0.00))
          local pg = 0.7 + 0.3 * math.cos(twoPi * (phase + 0.33))
          local pb = 0.7 + 0.3 * math.cos(twoPi * (phase + 0.66))
          love.graphics.setColor(pr, pg, pb, 1)
        else
          love.graphics.setColor(c[1] or 1, c[2] or 1, c[3] or 1, 1)
        end
        local ly = ty - 1
        love.graphics.print(row.label, tx, ly)
        local valueX = tx + maxLabelW + labelGap
        if row.locked then
          drawProbabilityLockIcon(valueX, ly + math.floor((textH - lockH) * 0.5 + 0.5))
        else
          love.graphics.setColor(0.6, 1.0, 0.6, 1) -- stat-up green for probability numbers
          love.graphics.print(row.pct, valueX, ly)
        end
        ty = ty + textH + rowGap
      end
    end
  end
end

function M.drawClassSelectionModal(ui, area, battlefield, assets, gx, gy, gw, gh, drawUnitShadow)
  if battlefield and battlefield.classSelect then
    local function roundPx(v)
      return math.floor((v or 0) + 0.5)
    end
    local function getClassCardSkillIcon(assets, choice)
      local path = choice and choice.skillIcon
      if not (assets and path and path ~= '') then return nil end
      assets.ui = assets.ui or {}
      assets.ui.classCardSkillIcons = assets.ui.classCardSkillIcons or {}
      local cache = assets.ui.classCardSkillIcons
      if cache[path] ~= nil then return cache[path] or nil end
      local ok, img = pcall(love.graphics.newImage, path)
      if ok and img then
        img:setFilter('nearest', 'nearest')
        cache[path] = img
        return img
      end
      cache[path] = false
      return nil
    end
    local function resolveClassCardSkill(choice)
      if not choice then return nil, nil end
      local skills = SkillData and SkillData.getSkillsForUnit and SkillData.getSkillsForUnit({
        subclass = choice.id,
        subclassKey = choice.asset or choice.id,
        subclassName = choice.name,
        id = choice.id,
        name = choice.name,
      })

      if skills and skills[1] and skills[1].name and (skills[1].description or skills[1].desc) then
        local currentLang = _G.currentGameLang or 'ko'
        return lang.getSkillName(skills[1].id, skills[1].name, currentLang),
          lang.getSkillDesc(skills[1].id, skills[1].description or skills[1].desc, currentLang),
          skills[1].cooldown
      end

      local skillName = choice.skillName
      local skillDesc = choice.skillDesc
      if skillName and skillName ~= '' and skillName ~= '승급 특성' and skillDesc and skillDesc ~= '' then
        local currentLang = _G.currentGameLang or 'ko'
        if currentLang == 'en' then
          local skillKey = choice.skillId or choice.skillKey or choice.id
          local nameEn = lang.getSkillName(skillKey, skillName, currentLang)
          local descEn = lang.getSkillDesc(skillKey, skillDesc, currentLang)
          if nameEn and nameEn ~= '' and descEn and descEn ~= '' then
            return nameEn, descEn, nil
          end
          return nil, nil, nil
        end
        return skillName, skillDesc, nil
      end

      return nil, nil, nil
    end
    local function getRandomOptionIcon(assets, opt)
      local path = RandomOption and RandomOption.getIconPath and RandomOption.getIconPath(opt) or (opt and opt.icon)
      if not (assets and path) then return nil end
      assets.ui = assets.ui or {}
      assets.ui.randomOptionIcons = assets.ui.randomOptionIcons or {}
      local cache = assets.ui.randomOptionIcons
      if cache[path] ~= nil then return cache[path] or nil end
      local ok, img = pcall(love.graphics.newImage, path)
      if ok and img then
        img:setFilter('nearest', 'nearest')
        cache[path] = img
        return img
      end
      cache[path] = false
      return nil
    end
    local function getRandomOptionIconData(assets, opt)
      local path = RandomOption and RandomOption.getIconPath and RandomOption.getIconPath(opt) or (opt and opt.icon)
      if not (assets and path) then return nil end
      assets.ui = assets.ui or {}
      assets.ui.randomOptionIconData = assets.ui.randomOptionIconData or {}
      local cache = assets.ui.randomOptionIconData
      if cache[path] ~= nil then return cache[path] or nil end
      local ok, data = pcall(love.image.newImageData, path)
      if ok and data then
        cache[path] = data
        return data
      end
      cache[path] = false
      return nil
    end
    assets.ui = assets.ui or {}
    if not assets.ui.classCardLocked then
      local ok, img = pcall(love.graphics.newImage, 'src/sprites/background/button/classcardlocked.png')
      if ok and img then
        img:setFilter('nearest', 'nearest')
        assets.ui.classCardLocked = img
      end
    end
    if not assets.ui.stoneLockIcon then
      local ok, img = pcall(love.graphics.newImage, 'src/sprites/icons/stoneicon/000lock.png')
      if ok and img then
        img:setFilter('nearest', 'nearest')
        assets.ui.stoneLockIcon = img
      end
    end
    local resolving = battlefield.classSelect and battlefield.classSelect.resolving
    local resolveT = resolving and resolving.t or 0
    -- Dim the screen, but leave a top-left cutout region undimmed (per UX request)
    do
      local maskCfg = (ui and ui.classCard and ui.classCard.overlayMask) or {}
      local wf = maskCfg.holeFracW or 0.14 -- fraction of screen width for the cutout
      local hf = maskCfg.holeFracH or 0.18 -- fraction of screen height for the cutout
      local pad = maskCfg.padPx or 0       -- extra pixels to expand the cutout
      wf = math.max(0, math.min(1, wf)); hf = math.max(0, math.min(1, hf))
      local holeW = math.floor(area.w * wf + 0.5) + pad
      local holeH = math.floor(area.h * hf + 0.5) + pad
      holeW = math.max(0, math.min(area.w, holeW))
      holeH = math.max(0, math.min(area.h, holeH))
      love.graphics.setColor(0, 0, 0, 0.65)
      -- Top-right strip (to the right of the cutout)
      local r1x = area.x + holeW
      local r1y = area.y
      local r1w = area.w - holeW
      local r1h = holeH
      if r1w > 0 and r1h > 0 then
        love.graphics.rectangle('fill', r1x, r1y, r1w, r1h)
      end
      -- Bottom strip (full width below the cutout)
      local r2x = area.x
      local r2y = area.y + holeH
      local r2w = area.w
      local r2h = area.h - holeH
      if r2w > 0 and r2h > 0 then
        love.graphics.rectangle('fill', r2x, r2y, r2w, r2h)
      end
    end
    -- Cards: horizontally centered in right area (support variable count)
    local opts = battlefield.classSelect.options or {}
    local classCardFont = (ui and ui.classCard and ui.classCard.font)
        or (ui and ui.fontClassCard)
        or (ui and ui.font)
        or love.graphics.getFont()
    local function setClassCardFont()
      if classCardFont then love.graphics.setFont(classCardFont) end
      return classCardFont
    end
    local rw, rh = gw, gh
    local pad = math.floor(12 * ui.scale)
    local cardW = math.floor(math.min(180, rw * 0.28))
    -- Increase card height further to ensure sprite + longer descriptions fit comfortably
    local cardH = math.floor(math.min(320, rh * 0.80))
    local gapMul = (ui and ui.classCard and ui.classCard.gapMul) or 0.20
    local gap = math.floor(cardW * gapMul)
    local nCards = math.max(1, math.min(3, #opts))
    local totalW = cardW * nCards + gap * math.max(0, nCards - 1)
    local startX = gx + math.floor((rw - totalW) / 2)
    local yBase = gy + math.floor((rh - cardH) / 2)
    -- Appear animation: cards rise from below in sequence (left -> middle -> right)
    local appear = (ui and ui.classCard and ui.classCard.appear) or { offsetPx = 24, dur = 0.25, delay = 0.08 }
    local t = (battlefield.classSelect and battlefield.classSelect.t) or 0
    local function clamp(u, a, b) if u < a then return a elseif u > b then return b else return u end end
    local function easeOutCubic(u)
      u = clamp(u, 0, 1); local v = 1 - (1 - u) * (1 - u) * (1 - u); return v
    end
    -- Title above cards (prefer image classtitle.png if available)
    do
      local img = assets and assets.ui and assets.ui.classTitle
      local ts = ui.fontTitleScale or 1
      if img then
        love.graphics.setColor(1, 1, 1, 1)
        local iw, ih = img:getWidth(), img:getHeight()
        -- Center above the card group horizontally within the right pane
        local dx = gx + math.floor((rw - iw) / 2 + 0.5)
        -- Place slightly above card top baseline
        local dy = yBase - ih - math.floor(12 * ts + 0.5)
        love.graphics.draw(img, dx, dy)
      else
        love.graphics.setColor(ui.colors.text)
        love.graphics.setFont(ui.fontTitle)
        local title = lang.getText('class_select_title', _G.currentGameLang or 'ko')
        love.graphics.print(title, math.floor(startX + 0.5), yBase - math.floor(28 * ts))
        love.graphics.setFont(ui.font)
      end
    end
    -- Prepare a late-drawn hover preview so it always appears above cards
    local hoverPreview = nil
    local allowTooltip = false
    local function computeChoiceStats(ru, choice)
      if not (choice and ru and ru.stats) then return nil end
      local usedGenericRank = false
      local baseStats = (battlefield and battlefield.classSelect and battlefield.classSelect.baseStats) or
          ru.classSelectBaseStats or ru.stats
      local hp0 = baseStats and baseStats.hp or 0
      local atk0 = baseStats and baseStats.atk or 0
      local aspd0 = math.max(0.05, (baseStats and baseStats.aspd) or 0)
      local dist0 = (baseStats and (baseStats.distance or baseStats.dist))
        or (ru.stats and (ru.stats.distance or ru.stats.dist))
        or 0
      local distBase = math.max(0, math.floor((tonumber(dist0) or 0) + 0.5))
      local targetRank = (battlefield and battlefield.classSelect and battlefield.classSelect.targetRank) or nil
      -- Map subclass multipliers (used for preview only)
      local fHP, fATK, fASPD, pwrMult = 1.0, 1.0, 1.0, 1.0
      local cname = tostring(choice.name or choice.id or '')
      -- REPLACED START
      do
        local pFHP, pFATK, pFASPD, pPwrMult, pUG = PromotionStats.getPromotionMultipliers({
          id = choice.id,
          name = cname,
          asset = choice.asset,
          sym = ru.sym,
          rank = targetRank,
          choiceIndex = choice.index
        })
        if pFHP then fHP = pFHP end
        if pFATK then fATK = pFATK end
        if pFASPD then fASPD = pFASPD end
        if pPwrMult then pwrMult = pPwrMult end
        if pUG then usedGenericRank = pUG end
      end

      -- Apply fixed per-stat multipliers first
      local hpBase = math.max(1, math.floor(hp0 * fHP + 0.5))
      local atkBase = math.max(0, math.floor(atk0 * fATK + 0.5))
      local aspdBase = math.max(0.05, aspd0 * fASPD)

      -- 서브클래스 고정 스탯 오버라이드 (프리뷰 카드용, 흡수 레벨 배수 포함)
      -- Track whether override happened so we can mirror the battlefield finalize order:
      -- runtime applies 승급 폭발 FIRST, then overwrites with sb stats (discarding the explosion).
      local subclassOverrideApplied = false
      do
        local sb = PromotionStats.getSubclassBaseStats({ id = choice.id, name = cname })
        if sb then
          local lvEff             = math.max(0, math.floor(tonumber(ru.absorbLV or 1) or 1) - 1)
          local evo2              = (Const and Const.evolution) or {}
          local absM              = (evo2.getAbsorbLvMultipliers and evo2.getAbsorbLvMultipliers(lvEff)) or
              { hp = 1.0, atk = 1.0, aspd = 1.0 }
          hpBase                  = math.max(1, math.floor((sb.hp or hpBase) * (absM.hp or 1.0) + 0.5))
          atkBase                 = math.max(0, (sb.atk or atkBase) * (absM.atk or 1.0))
          aspdBase                = math.max(0.05, (sb.aspd or aspdBase) * (absM.aspd or 1.0))
          if sb.distance ~= nil then
            distBase = math.max(0, math.floor((tonumber(sb.distance) or distBase) + 0.5))
          end
          subclassOverrideApplied = true
        end
      end

      -- Preview random option effects (existing options already baked into baseStats).
      -- Apply only the delta from adding this card's random option: newMul / prevMul.
      -- Per request: do NOT preview DIST changes on the card (distBase already includes subclass range).
      do
        local tempOpts = {}
        if ru.randomOptions then
          for _, o in ipairs(ru.randomOptions) do table.insert(tempOpts, o) end
        elseif ru.randomOption then
          table.insert(tempOpts, ru.randomOption)
        end
        if choice.randomOption then
          table.insert(tempOpts, choice.randomOption)
        end

        if battlefield and battlefield.computeRandomOptionAtkMul and battlefield.computeRandomOptionHpMul and battlefield.computeRandomOptionAspdMul then
          local jungsuCount = (ui and ui.jungsuBalance) or 0
          -- IMPORTANT: Card preview should match the unit's "final/base" stats shown in tooltips
          -- even outside of battle. So we preview random options in non-battle mode here.
          -- This avoids conditionals like first-hit/last-enemy/low-hp/bloodrage/etc inflating the card.
          local _bf = battlefield
          local _enemyCount = 0
          if _bf and _bf.enemies then
            for _, _e in ipairs(_bf.enemies) do
              if _e.alive and not _e.dying then _enemyCount = _enemyCount + 1 end
            end
          end
          local _deadAllyCount = (_bf and _bf._allyDeathsWave) or 0
          local _isJudgementWave = _bf and _bf.isJudgementWave or false
          local _isBossWave = _bf and _bf.isBossWave or false
          local atkCtx = {
            isBattleMode = false,
            enemyCount = 0,
            currentHp = hpBase,
            maxHp = hpBase,
            deadAllyCount = 0,
            isJudgementWave = false,
            isBossWave = false,
          }
          -- Recompute "prev" multipliers using the SAME context as "new" to avoid spikes
          -- when cached ru._randomOption*Mul is stale (e.g., jungsu count changes).
          local prevOnly = {}
          if ru.randomOptions then
            for _, o in ipairs(ru.randomOptions) do table.insert(prevOnly, o) end
          elseif ru.randomOption then
            table.insert(prevOnly, ru.randomOption)
          end
          local tmpPrev = { randomOptions = prevOnly, sym = ru.sym, firstHitUsed = ru.firstHitUsed }
          local prevAtkMul = tonumber(battlefield.computeRandomOptionAtkMul(tmpPrev, atkCtx)) or 1.0
          local prevHpMul = tonumber(battlefield.computeRandomOptionHpMul(tmpPrev)) or 1.0
          local prevAspdMul = tonumber(battlefield.computeRandomOptionAspdMul(tmpPrev, jungsuCount)) or 1.0
          if prevAtkMul <= 0 then prevAtkMul = 1.0 end
          if prevHpMul <= 0 then prevHpMul = 1.0 end
          if prevAspdMul <= 0 then prevAspdMul = 1.0 end

          local tmp = { randomOptions = tempOpts, sym = ru.sym, firstHitUsed = ru.firstHitUsed }
          local newAtkMul = tonumber(battlefield.computeRandomOptionAtkMul(tmp, atkCtx)) or 1.0
          local newHpMul = tonumber(battlefield.computeRandomOptionHpMul(tmp)) or 1.0
          local newAspdMul = tonumber(battlefield.computeRandomOptionAspdMul(tmp, jungsuCount)) or 1.0
          if newAtkMul <= 0 then newAtkMul = 1.0 end
          if newHpMul <= 0 then newHpMul = 1.0 end
          if newAspdMul <= 0 then newAspdMul = 1.0 end

          -- Match applyRandomOptionsToRosterStats behavior (divide prev, then multiply new)
          atkBase = math.max(0, (atkBase / prevAtkMul) * newAtkMul)
          hpBase = math.max(1, math.floor(((hpBase / prevHpMul) * newHpMul) + 0.5))
          aspdBase = math.max(0.05, (aspdBase / prevAspdMul) * newAspdMul)
        end
      end

      -- Rank 4 class selection (기사 -> 크루세이더/플레어): use generic rank-up scaling
      if not usedGenericRank and targetRank and targetRank >= 4 and (choice.id == '크루세이더' or choice.id == '플레어' or choice.id == '팔라딘' or choice.id == '레버넌트' or choice.id == '드루이드' or choice.id == '엔트' or choice.id == '빅터' or choice.id == '엔트로드' or choice.id == '프랑켄슈타인' or choice.id == '스카우트' or choice.id == '암검사' or choice.id == '마검사' or choice.id == '베일' or choice.id == '마그누스' or cname == '크루세이더' or cname == '플레어' or cname == '팔라딘' or cname == '레버넌트' or cname == '드루이드' or cname == '엔트' or cname == '빅터' or cname == '엔트로드' or cname == '프랑켄슈타인' or cname == '스카우트' or cname == '암검사' or cname == '마검사' or cname == '베일' or cname == '마그누스') then
        local evo = (Const and Const.evolution) or {}
        local grade = ru.grade or 'normal'
        local multipliers = (evo.rankMultipliers and evo.rankMultipliers[grade]) or {}
        local prevRank = (battlefield and battlefield.classSelect and battlefield.classSelect.prevRank) or
            (targetRank - 1)
        local targetTotalMult = tonumber(multipliers[targetRank] or 1.0) or 1.0
        local prevTotalMult = tonumber(multipliers[prevRank] or 1.0) or 1.0
        if prevTotalMult <= 0 then prevTotalMult = 1.0 end

        local function getPWR(hp, atk, aspd)
          local p = (Power and Power.power) and Power.power(hp or 0, atk or 0, aspd or 0) or 0
          return (type(p) == 'table') and (p[1] or 0) or (p or 0)
        end

        local curLv = math.max(0, math.floor(tonumber(ru.absorbLV or 0) or 0))
        local absM = evo.getAbsorbLvMultipliers(curLv)
        local p0 = getPWR(hp0 / absM.hp, atk0 / absM.atk, aspd0 / absM.aspd)
        local targetP = (p0 / prevTotalMult) * targetTotalMult

        local hp, atk, aspd = hp0, atk0, aspd0
        local ag = (evo.aspdGrowth) or {}
        local k = tonumber(ag.internalScale or 1.0) or 1.0
        if k <= 0 then k = 1.0 end

        local function getPromotionWeights(gradeKey)
          return 0.40, 0.50, 0.10
        end
        local wHP, wATK, wASPD = getPromotionWeights(grade)

        local function applyTowardTargetOnce()
          local curP = getPWR(hp, atk, aspd)
          local rem = targetP - curP
          if rem <= 0.01 then return true end

          local shareHP = rem * (wHP or (1 / 3))
          local dHP = (Power.solveDeltaHP and Power.solveDeltaHP(hp, atk, aspd, shareHP)) or 0
          hp = math.max(1, math.floor(hp + math.max(0, math.floor(dHP + 0.5)) + 0.5))

          curP = getPWR(hp, atk, aspd)
          rem = targetP - curP
          if rem <= 0.01 then return true end

          local denom = (wATK or (1 / 3)) + (wASPD or (1 / 3))
          if denom <= 1e-9 then denom = 1 end
          local shareATK = rem * ((wATK or (1 / 3)) / denom)
          local dATK = (Power.solveDeltaATK and Power.solveDeltaATK(hp, atk, aspd, shareATK)) or 0
          atk = math.max(0, math.floor(atk + math.max(0, math.floor(dATK + 0.5)) + 0.5))

          curP = getPWR(hp, atk, aspd)
          rem = targetP - curP
          if rem <= 0.01 then return true end

          local dASPD = (Power.solveDeltaASPD and Power.solveDeltaASPD(hp, atk, aspd, rem)) or 0
          aspd = math.max(0.05, aspd + math.max(0, dASPD * k))
          return (getPWR(hp, atk, aspd) + 0.01) >= targetP
        end

        for _ = 1, 4 do
          if applyTowardTargetOnce() then break end
        end

        local guard = 0
        while guard < 40 do
          local curP = getPWR(hp, atk, aspd)
          if (curP + 0.01) >= targetP then break end
          local pHP = getPWR(hp + 1, atk, aspd)
          local pATK = getPWR(hp, atk + 1, aspd)
          local pASPD = getPWR(hp, atk, aspd + 0.01)
          if pATK >= pHP and pATK >= pASPD then
            atk = atk + 1
          elseif pHP >= pASPD then
            hp = hp + 1
          else
            aspd = aspd + 0.01
          end
          guard = guard + 1
        end

        hpBase, atkBase, aspdBase = hp, atk, aspd
        usedGenericRank = true
      end
      -- Amplified explosion with subclass PWR multiplier (mirror battlefield handler)
      local baseP = (Power.powerSimple and Power.powerSimple(hp0, atk0, aspd0)) or 0
      local evo = (Const and Const.evolution) or {}
      local cbonus = (evo.classBonus and evo.classBonus[ru.sym or 'W']) or 0
      local afterBonus = math.floor(baseP * (1 + cbonus))
      local stack = 0 -- Stack system removed
      local maxStackUsage = math.floor(baseP * 1.2 + 0.5)
      local usedStack = 0
      local finalP = afterBonus + usedStack
      local deltaP = math.max(0, finalP - baseP)
      local dHP, dATK, dASPD = 0, 0, 0
      if deltaP > 0 and (not usedGenericRank or usedGenericRank == "rank4_fixed") and (not subclassOverrideApplied) then
        local scaled = deltaP * (pwrMult or 1.0)
        local share = scaled / 3
        -- Match gameplay: compute explosion deltas on current (pre-subclass) stats
        dHP = (Power.solveDeltaHP and Power.solveDeltaHP(hp0, atk0, aspd0, share)) or 0
        dATK = (Power.solveDeltaATK and Power.solveDeltaATK(hp0, atk0, aspd0, share)) or 0
        dASPD = (Power.solveDeltaASPD and Power.solveDeltaASPD(hp0, atk0, aspd0, share)) or 0
        -- Apply ASPD damping to explosion contribution
        do
          local evo = (Const and Const.evolution) or {}
          local ag = (evo and evo.aspdGrowth) or {}
          local hpGainMul = (fHP and fHP > 1.0) and 1 or 0
          local atkGainMul = (fATK and fATK > 1.0) and 1 or 0
          local aspdGainMul = (fASPD and fASPD > 1.0) and 1 or 0
          dHP = dHP * hpGainMul
          dATK = dATK * atkGainMul
          dASPD = dASPD * (ag.internalScale or 1.0) * aspdGainMul
        end
        hpBase = math.max(1, math.floor(hpBase + math.max(0, math.floor(dHP + 0.5)) + 0.5))
        atkBase = math.max(0, math.floor(atkBase + math.max(0, math.floor(dATK + 0.5)) + 0.5))
        aspdBase = math.max(0.05, aspdBase + math.max(0, dASPD))
      end
      -- Compute display values and PWRs
      local curPWR = (Power.power and Power.power(hp0, atk0, aspd0)) or 0
      if type(curPWR) == 'table' then curPWR = curPWR[1] or 0 end
      local nxtPWR = (Power.power and Power.power(hpBase, atkBase, aspdBase)) or 0
      if type(nxtPWR) == 'table' then nxtPWR = nxtPWR[1] or 0 end
      local aspdScale = 1
      do
        local uic = (Const and Const.ui and Const.ui.aspd) or nil
        aspdScale = (uic and uic.displayScale) or 1
        if aspdScale <= 0 then aspdScale = 1 end
      end
      local curASPDd = math.floor((aspd0 * aspdScale) + 0.5)
      local nxtASPDd = math.floor((aspdBase * aspdScale) + 0.5)
      return {
        cname = cname,
        hp0 = hp0,
        atk0 = atk0,
        aspd0 = aspd0,
        dist0 = dist0,
        hp = hpBase,
        atk = atkBase,
        aspd = aspdBase,
        dist = distBase,
        curASPDd = curASPDd,
        nxtASPDd = nxtASPDd,
        curPWR = curPWR,
        nxtPWR = nxtPWR,
      }
    end
    local chosenIndex = resolving and resolving.chosenIndex or nil
    local resolveDur = resolving and resolving.dur or 0.25
    local outDur = resolving and resolving.outDur or resolveDur
    local outTotal = resolving and resolving.outTotal or outDur
    local moveDur = resolving and resolving.moveDur or resolveDur
    local impactDur = resolving and (resolving.impactDur or 0.45) or 0
    local statDur = resolving and resolving.statDur or 1.0
    local uResolve = clamp(resolveT / math.max(0.001, outDur), 0, 1)
    local uMove = clamp((resolveT - outTotal) / math.max(0.001, moveDur), 0, 1)
    local uStat = clamp((resolveT - (outTotal + moveDur + impactDur)) / math.max(0.001, statDur), 0, 1)

    -- Background Sunlight effect during resolving
    if resolving then
      local render2 = require("src.ui.render2")
      local sx, sy = gx + rw / 2, gy + rh / 2
      -- Fade in over move, peak during stat phase
      local fadeIn = clamp((resolveT - outTotal) / math.max(0.001, moveDur), 0, 1)
      local peak = 0.65 + 0.35 * uStat
      local sunAlpha = fadeIn * peak
      if sunAlpha > 0.01 then
        render2.drawClassSelectSunlight(sx, sy, 3.0, sunAlpha, resolveT)
      end
    end
    if battlefield.classSelect then
      battlefield.classSelect._hoveredSkill = nil
      battlefield.classSelect._skillHoverProgs = battlefield.classSelect._skillHoverProgs or {}
      battlefield.classSelect._skillResolveProgs = battlefield.classSelect._skillResolveProgs or {}
      battlefield.classSelect._skillFrameHoveredCardIndex = nil
      battlefield.classSelect._tutorialCardRects = {}
      battlefield.classSelect._tutorialSkillRects = {}
      -- Reset random option hover every frame so the tooltip disappears immediately when not hovering.
      battlefield.classSelect._prevHoveredRandomOption = battlefield.classSelect._hoveredRandomOption
      battlefield.classSelect._hoveredRandomOption = nil
    end

    for i = nCards, 1, -1 do
      local x = startX + (i - 1) * (cardW + gap)
      local choice = opts[i]
      local isEmptyChoice = choice and choice.empty
      local isLockedChoice = choice and choice.locked
      local useLockedVisual = isLockedChoice and not isEmptyChoice
      -- Per-card appear offset
      local delay = (i - 1) * (appear.delay or 0)
      local u = clamp((t - delay) / (appear.dur or 0.25), 0, 1)
      local e = easeOutCubic(u)
      local yOff = math.floor(((appear.offsetPx or 24) * (1 - e)) + 0.5)
      local y = yBase + yOff
      if battlefield.classSelect and i <= 2 then
        battlefield.classSelect._tutorialCardRects[i] = { x = x, y = y, w = cardW, h = cardH }
      end
      local alpha = e
      local punchScale = 1.0
      local flashAlpha = 0
      local sX, sY = 0, 0
      if resolving then
        if i == chosenIndex then
          local impactTime = outTotal + moveDur
          local impactDur = resolving.impactDur or 0.45
          local resolveCfg = (ui and ui.classCard and ui.classCard.resolve) or {}
          local preScaleAdd = resolveCfg.preScaleAdd or 0.15
          local slamMinScale = resolveCfg.slamMinScale or 0.80
          local slamMaxScale = resolveCfg.slamMaxScale or 1.15
          local settleScale = resolveCfg.settleScale or 0.95

          if resolveT < impactTime then
            -- Anticipation: trembling, slow grow, and mask blinking
            local u = resolveT / impactTime
            punchScale = 1.0 + u * preScaleAdd -- grow before slam
            local trem = 2.0 * (ui.scale or 1) * u
            sX = (love.math.random() * 2 - 1) * trem
            sY = (love.math.random() * 2 - 1) * trem

            -- Fast flicker/blink to mask pixel artifacts during scale
            -- Cycles alpha and adds subtle flash to create a "charging" look
            local flicker = math.sin(resolveT * 50) -- High frequency
            if flicker > 0.2 then
              flashAlpha = 0.40 * u
            else
              alpha = alpha * 0.8
            end
          elseif resolveT < impactTime + impactDur then
            -- Slam impact: Specific bounce sequence (Shrink -> Grow -> Shrink -> Norm)
            local u = (resolveT - impactTime) / impactDur
            -- Flash: lower intensity, faster punch to avoid pixel blowout
            flashAlpha = math.max(0, 1.0 - u * 4.2)

            if u < 0.15 then
              -- 1. Tight slam shrink (0.0 - 0.15)
              local t = u / 0.15
              punchScale = slamMaxScale - t * (slamMaxScale - slamMinScale)
            elseif u < 0.45 then
              -- 2. Bounce back up (0.15 - 0.45)
              local t = (u - 0.15) / 0.30
              punchScale = slamMinScale + t * (slamMaxScale - slamMinScale)
            elseif u < 0.75 then
              -- 3. Slight settle shrink (0.45 - 0.75)
              local t = (u - 0.45) / 0.30
              punchScale = slamMaxScale - t * (slamMaxScale - settleScale)
            else
              -- 4. Return to 1.0 (0.75 - 1.0)
              local t = (u - 0.75) / 0.25
              punchScale = settleScale + t * (1.0 - settleScale)
            end

            -- Violent impact shake (intense peak, fast decay)
            local shakeU = math.min(1, u * 1.5)
            local amp = math.max(0, 1 - shakeU) * 20 * (ui.scale or 1)
            sX = (love.math.random() * 2 - 1) * amp
            sY = (love.math.random() * 2 - 1) * amp
          end

          if resolveT >= outTotal then
            local ee = easeOutCubic(uMove)
            local offX = resolveCfg.targetOffsetX or 0
            local offY = resolveCfg.targetOffsetY or 0
            local centerX = gx + math.floor((rw - cardW) / 2)
            local targetX = centerX + math.floor(offX + 0.5)
            local targetY = yBase + math.floor(offY + 0.5)
            x = math.floor(x + (targetX - x) * ee + 0.5)
            y = math.floor(y + (targetY - y) * ee + 0.5)
          end
          alpha = 1
        else
          local revDelay = (nCards - i) * (appear.delay or 0)
          local uu = clamp((resolveT - revDelay) / math.max(0.001, outDur), 0, 1)
          alpha = (1 - uu)
          y = y + math.floor((appear.offsetPx or 24) * uu + 0.5)
        end
      end
      if (not resolving) and battlefield.classSelect and battlefield.classSelect.lockedShake then
        local shake = battlefield.classSelect.lockedShake
        if shake.index == i then
          local su = clamp((shake.t or 0) / math.max(0.001, shake.dur or 0.28), 0, 1)
          local samp = (shake.amp or 8) * (1 - su)
          local cycles = shake.cycles or 3
          x = x + math.floor(math.sin(su * math.pi * 2 * cycles) * samp + 0.5)
        end
      end
      x = x + sX
      y = y + sY

      -- Smooth hover lift: use animated progress from battlefield state
      local liftPx = (ui and ui.classCard and ui.classCard.hover and ui.classCard.hover.liftPx) or 6
      local pHover = (battlefield.classSelect and battlefield.classSelect.hoverProg and battlefield.classSelect.hoverProg[i]) or
          0
      y = y - math.floor(liftPx * pHover + 0.5)

      -- Press feedback (shrink briefly like main menu buttons)
      local pressScale = 1.0
      do
        local press = battlefield.classSelect and battlefield.classSelect.press or nil
        if press and press.index == i then
          local dur = press.dur or 0.12
          local u = 1.0
          if dur > 0 then
            u = math.max(0, math.min(1, (press.t or 0) / dur))
          end
          local s0 = press.scale or ((ui and ui.classCard and ui.classCard.press and ui.classCard.press.scale) or 0.94)
          pressScale = s0 + (1 - s0) * u
        end
      end

      -- Pixel-snap the final card position so nearest-filtered UI stays crisp
      x = roundPx(x)
      y = roundPx(y)

      -- Apply punch scale to tutto via push/pop
      love.graphics.push()
      local totalScale = punchScale * pressScale
      if totalScale ~= 1.0 then
        local cx = roundPx(x + cardW / 2)
        local cy = roundPx(y + cardH / 2)
        love.graphics.translate(cx, cy)
        love.graphics.scale(totalScale, totalScale)
        love.graphics.translate(-cx, -cy)
      end

      -- Compute hover after applying lifted y so outline and tooltip match
      local mx, my = (ui and ui.tooltip and ui.tooltip.mouseX) or 0, (ui and ui.tooltip and ui.tooltip.mouseY) or 0
      local hovered = (not resolving) and (battlefield.classSelect and battlefield.classSelect.hoveredIndex == i)

      -- Draw skill frame BEFORE card content so it sits behind the owning card,
      -- but after previous cards so it sits in front of them.
      do
        local frameCfg = (ui and ui.classCard and ui.classCard.skillFrame) or {}
        local frameImg = assets and assets.ui and assets.ui.classCardSkillFrame
        local baseRu = battlefield and battlefield.classSelect and battlefield.classSelect.ru
        if baseRu and baseRu.grade == 'advanced'
            and assets and assets.ui and assets.ui.classCardSkillFrameAdvanced then
          frameImg = assets.ui.classCardSkillFrameAdvanced
        end
        if frameImg and frameCfg.enabled ~= false then
          local skillName, skillDesc, skillCooldown = resolveClassCardSkill(opts[i])
          local sfScale = frameCfg.scale or 1
          local fw, fh = frameImg:getDimensions()
          local drawW = fw * sfScale
          local drawH = fh * sfScale
          local fxBase = x + cardW - drawW - math.floor((frameCfg.rightInsetPx or 18) + 0.5)
              + math.floor((frameCfg.offsetX or 0) + 0.5)
          local fy = y + math.floor((frameCfg.topOffsetPx or 146) + 0.5)
              + math.floor((frameCfg.offsetY or 0) + 0.5)
          local skillIconImg = getClassCardSkillIcon(assets, opts[i])
          local inset = math.floor((frameCfg.iconInsetPx or 4) + 0.5)
          local iconX, iconY, iconScale, iconDrawW, iconDrawH = nil, nil, 1, nil, nil
          local mxL, myL = mx, my
          if totalScale ~= 1.0 then
            local pivotX = roundPx(x + cardW / 2)
            local pivotY = roundPx(y + cardH / 2)
            local invCardScale = 1.0 / totalScale
            mxL = pivotX + (mx - pivotX) * invCardScale
            myL = pivotY + (my - pivotY) * invCardScale
          end

          local baseHit = false
          if skillIconImg then
            local iw, ih = skillIconImg:getDimensions()
            local iconBoxW = math.max(1, drawW - inset * 2)
            local iconBoxH = math.max(1, drawH - inset * 2)
            iconScale = 1
            iconDrawW = iw * iconScale
            iconDrawH = ih * iconScale
            iconX = fxBase + inset + math.floor((iconBoxW - iconDrawW) / 2 + 0.5)
                + math.floor((frameCfg.iconOffsetX or 0) + 0.5)
            iconY = fy + inset + math.floor((iconBoxH - iconDrawH) / 2 + 0.5)
                + math.floor((frameCfg.iconOffsetY or 0) + 0.5)
            baseHit = skillName and skillDesc
                and mxL >= iconX and mxL <= iconX + iconDrawW
                and myL >= iconY and myL <= iconY + iconDrawH
          end

          local hoverProg = 0
          if battlefield.classSelect then
            if battlefield.classSelect._skillHoverProgs[i] == nil then
              battlefield.classSelect._skillHoverProgs[i] = 0
            end
            local target = baseHit and 1 or 0
            local curr = battlefield.classSelect._skillHoverProgs[i] or 0
            local dt = love.timer.getDelta()
            local rate = (target > curr) and ((frameCfg.hoverLerpIn or 28)) or ((frameCfg.hoverLerpOut or 20))
            battlefield.classSelect._skillHoverProgs[i] = curr + (target - curr) * math.min(dt * rate, 1)
            hoverProg = battlefield.classSelect._skillHoverProgs[i] or 0
          end

          local hoverShiftX = math.floor(((frameCfg.hoverShiftLeftPx or 4) * hoverProg) + 0.5)

          -- Resolve slide: when this card is chosen, slide frame/icon/shadow left until hidden
          local resolveSlideX = 0
          if battlefield.classSelect then
            if battlefield.classSelect._skillResolveProgs[i] == nil then
              battlefield.classSelect._skillResolveProgs[i] = 0
            end
            local isChosen = not (not resolving) -- Trigger for all cards when resolving
            local resolveTarget = isChosen and 1 or 0
            local resolveRate = isChosen and 5 or 10
            local rCurr = battlefield.classSelect._skillResolveProgs[i]
            local rDt = love.timer.getDelta()
            battlefield.classSelect._skillResolveProgs[i] = rCurr +
                (resolveTarget - rCurr) * math.min(rDt * resolveRate, 1)
            local rProg = battlefield.classSelect._skillResolveProgs[i]
            -- Slide by enough to push the protruding part fully behind the card
            local protrusion = math.max(0, (fxBase + drawW) - (x + cardW))
            resolveSlideX = math.floor((protrusion + drawW * 0.15) * rProg + 0.5)
          end

          local fx = fxBase - hoverShiftX - resolveSlideX
          local fxShadow = fxBase - resolveSlideX
          -- Block the owning card's hover when mouse is over the skill frame
          if mxL >= fx and mxL <= fx + drawW and myL >= fy and myL <= fy + drawH
              and battlefield.classSelect then
            battlefield.classSelect._skillFrameHoveredCardIndex = i
          end
          if skillIconImg and iconDrawW and iconDrawH then
            local iconBoxW = math.max(1, drawW - inset * 2)
            local iconBoxH = math.max(1, drawH - inset * 2)
            iconX = fx + inset + math.floor((iconBoxW - iconDrawW) / 2 + 0.5)
                + math.floor((frameCfg.iconOffsetX or 0) + 0.5)
            iconY = fy + inset + math.floor((iconBoxH - iconDrawH) / 2 + 0.5)
                + math.floor((frameCfg.iconOffsetY or 0) + 0.5)
            if battlefield.classSelect and i <= 2 then
              battlefield.classSelect._tutorialSkillRects[i] = {
                x = iconX,
                y = iconY,
                w = iconDrawW,
                h = iconDrawH,
              }
            end
          end

          do
            local hitX = iconX or fx
            local hitY = iconY or fy
            local hitW = iconDrawW or drawW
            local hitH = iconDrawH or drawH
            if skillName and skillDesc
                and mxL >= hitX and mxL <= hitX + hitW
                and myL >= hitY and myL <= hitY + hitH
                and battlefield.classSelect then
              local ax, ay, aw, ah = hitX, hitY, hitW, hitH
              if totalScale ~= 1.0 then
                local pivotX = roundPx(x + cardW / 2)
                local pivotY = roundPx(y + cardH / 2)
                ax = pivotX + (hitX - pivotX) * totalScale
                ay = pivotY + (hitY - pivotY) * totalScale
                aw = hitW * totalScale
                ah = hitH * totalScale
              end
              battlefield.classSelect._hoveredSkill = {
                skill = { name = skillName, desc = skillDesc, cooldown = skillCooldown },
                anchor = { x = roundPx(ax), y = roundPx(ay), w = roundPx(aw), h = roundPx(ah) },
                cardIndex = i,
              }
            end
          end

          -- Draw immediately BEFORE this card's content.
          -- Since the loop runs N→1, earlier iterations (higher i) are drawn first.
          -- The owning card's content is drawn RIGHT AFTER this, covering SF on card area.
          -- Lower-i cards are drawn AFTER, so they appear IN FRONT of this SF.
          if not isLockedChoice then
            if skillIconImg and iconX and iconY then
              love.graphics.setColor(1, 1, 1, alpha)
              love.graphics.draw(skillIconImg, iconX, iconY, 0, iconScale, iconScale)
            end
            love.graphics.setColor(1, 1, 1, alpha)
            love.graphics.draw(frameImg, fx, fy, 0, sfScale, sfScale)
            local shadowImg = assets and assets.ui and assets.ui.classCardSkillFrameShadow
            if shadowImg then
              love.graphics.setColor(1, 1, 1, alpha)
              love.graphics.draw(shadowImg, fxShadow, fy, 0, sfScale, sfScale)
            end
          end
          love.graphics.setColor(1, 1, 1, 1)
        end
      end

      -- Card background: draw classcard.png scaled x2, centered in card rect
      do
        local img = useLockedVisual and assets.ui.classCardLocked or (assets and assets.ui and assets.ui.classCard)
        if (not img) and assets and assets.ui and (not useLockedVisual) then
          local ok, loaded = pcall(love.graphics.newImage, 'src/sprites/background/button/classcard.png')
          if ok and loaded then
            loaded:setFilter('nearest', 'nearest')
            assets.ui.classCard = loaded
            img = loaded
          end
        end
        if img then
          local iw, ih = img:getWidth(), img:getHeight()
          local scale = 2
          local drawW, drawH = iw * scale, ih * scale
          local dx = x + math.floor((cardW - drawW) / 2 + 0.5)
          local dy = y + math.floor((cardH - drawH) / 2 + 0.5)
          -- Hover outline using the same color as unit hover
          if hovered then
            local sh = getImageOutlineShader()
            love.graphics.setShader(sh)
            -- texelStep must reflect on-screen pixel size after scaling
            local effScale = scale * (totalScale or 1.0)
            sh:send('texelStep', { 1.0 / (iw * effScale), 1.0 / (ih * effScale) })
            -- Match unit hover outline color (soft white)
            sh:send('outlineColor', { 0.93, 0.90, 0.95, alpha })
            sh:send('threshold', 0.01)
            sh:send('radiusPx', 2.0)
            love.graphics.setColor(1, 1, 1, alpha)
            love.graphics.draw(img, dx, dy, 0, scale, scale)
            love.graphics.setShader()
          end
          love.graphics.setColor(1, 1, 1, alpha)
          love.graphics.draw(img, dx, dy, 0, scale, scale)

          if useLockedVisual and assets.ui.stoneLockIcon then
            local lockImg = assets.ui.stoneLockIcon
            local lw, lh = lockImg:getDimensions()
            local lScale = 2
            local ldx = x + math.floor((cardW - lw * lScale) / 2 + 0.5)
            local ldy = y + math.floor((cardH - lh * lScale) / 2 + 0.5)
            love.graphics.setColor(1, 1, 1, alpha)
            love.graphics.draw(lockImg, ldx, ldy, 0, lScale, lScale)
          end

          -- Flash overlay
          if flashAlpha > 0 then
            love.graphics.setBlendMode('add')
            love.graphics.setColor(1, 1, 1, flashAlpha * alpha)
            love.graphics.draw(img, dx, dy, 0, scale, scale)
            love.graphics.setBlendMode('alpha')
          end

          love.graphics.setColor(1, 1, 1, 1)
        else
          -- Fallback panel if sprite missing
          love.graphics.setColor(0.97, 0.97, 0.97, alpha)
          love.graphics.rectangle('fill', x, y, cardW, cardH, 10, 10)
          love.graphics.setColor(0.2, 0.2, 0.2, alpha)
          love.graphics.setLineWidth(1)
          love.graphics.setLineStyle('rough')
          love.graphics.rectangle('line', x, y, cardW, cardH, 10, 10)

          if flashAlpha > 0 then
            love.graphics.setBlendMode('add')
            love.graphics.setColor(1, 1, 1, flashAlpha * alpha)
            love.graphics.rectangle('fill', x, y, cardW, cardH, 10, 10)
            love.graphics.setBlendMode('alpha')
          end

          love.graphics.setColor(1, 1, 1, 1)
        end
      end
      -- Icon: draw subclass unit idle sprite in the box area
      local ih = math.floor(cardH * 0.50)
      local iw = math.floor(cardW * 0.80)
      local ix = x + math.floor((cardW - iw) / 2)
      do
        -- Per-card nudge: left (1), middle (2), right (3)
        local nudge = 0
        if i == 1 then
          nudge = (ui and ui.classCard and ui.classCard.leftCardNudgeX) or 0
        elseif i == 2 then
          nudge = (ui and ui.classCard and ui.classCard.middleCardNudgeX) or 0
        else
          nudge = (ui and ui.classCard and ui.classCard.rightCardNudgeX) or 0
        end
        ix = ix + math.floor(nudge)
      end
      local iy = y + pad
      do
        local dy = (ui and ui.classCard and ui.classCard.iconOffsetY) or -8
        iy = iy + math.floor(dy)
      end
      -- Remove old inner white GUI panel; draw sprite directly over classcard background
      if not isLockedChoice and not isEmptyChoice then
        local choice = opts[i]
        local unit
        if battlefield.assets and battlefield.assets.units and choice then
          -- Prefer explicit asset key when provided (e.g., Archer variants)
          if choice.asset and battlefield.assets.units[choice.asset] then
            unit = battlefield.assets.units[choice.asset]
          elseif choice.name and battlefield.assets.units[choice.name] then
            unit = battlefield.assets.units[choice.name]
          elseif choice.id and battlefield.assets.units[choice.id] then
            unit = battlefield.assets.units[choice.id]
          end
        end
        if unit and unit.image and unit.quads and unit.quads.idle then
          local anim = unit.animations and unit.animations.idle or { frames = 1, speed = 0.15 }
          local frames = anim.frames or 1
          local speed = anim.speed or 0.15
          local tnow = love.timer.getTime()
          local frame = 1
          if frames and frames > 1 and speed and speed > 0 then
            frame = 1 + (math.floor(tnow / speed) % frames)
          end
          local quad = unit.quads.idle[frame] or unit.quads.idle[1]
          if quad then
            local srcW, srcH = unit.frameW or 32, unit.frameH or 32
            -- Detect Magnus to apply battlefield-consistent rendering (size/offset)
            local isMagnus = isMagnusEntity(nil, unit, assets)
            -- Apply similar logic for Zen/Rice/Chaos (48px wide) to ensure consistent scale with 32px units
            local isZen = (cname == '젠' or choice.id == '젠' or choice.asset == '젠')
            local isRice = (cname == '라이스' or choice.id == '라이스' or choice.asset == '라이스')
            local isChaos = (cname == '카오스' or choice.id == '카오스' or choice.asset == '카오스')
            local effW = (isMagnus or isZen or isRice or isChaos) and 32 or srcW

            local scaleExact = math.min(iw / effW, ih / srcH)
            local sInt = math.floor(scaleExact)
            local s = (sInt >= 1) and sInt or scaleExact
            local drawW = srcW * s
            local drawH = srcH * s
            local dx = ix + math.floor((iw - drawW) / 2 + 0.5)
            local dy = iy + math.floor((ih - drawH) / 2 + 0.5)

            if isMagnus then
              local magnusOff = getStableBoundsCenterOffsetX(unit, s)
              dx = dx - magnusOff

              local footOff = getStableBoundsFootOffsetY(unit, s)
              if footOff then
                -- Align feet to the bottom of where a standard 32px unit would typically end
                local stdH = 32 * s
                local stdBottom = iy + math.floor((ih - stdH) / 2 + 0.5) + stdH
                dy = math.floor(stdBottom - footOff + 0.5)
              end

              local offX, offY = getMagnusSpriteOffset(ui, s)
              dx = dx + offX
              dy = dy + offY
            elseif isZen or isRice then
              -- Zen/Rice: Center based on stable bounds (similar to Magnus) to handle 48px frame centering
              local wideOff = getStableBoundsCenterOffsetX(unit, s)
              dx = dx - wideOff

              -- Optional: align feet if needed, though for these wide units we mostly trust the default vertical alignment
              -- matching the 32px height standard unless specifically offset.
              local footOff = getStableBoundsFootOffsetY(unit, s)
              if footOff then
                local stdH = 32 * s
                local stdBottom = iy + math.floor((ih - stdH) / 2 + 0.5) + stdH
                dy = math.floor(stdBottom - footOff + 0.5)
              end
              if isRice then
                local offX = select(1, getRiceSpriteOffset(s))
                dx = dx + offX
              end
            elseif isChaos then
              -- Chaos: align feet to standard 32px baseline so sprite doesn't overlap name text
              local footOff = getStableBoundsFootOffsetY(unit, s)
              if footOff then
                local stdH = 32 * s
                local stdBottom = iy + math.floor((ih - stdH) / 2 + 0.5) + stdH
                dy = math.floor(stdBottom - footOff + 0.5)
              end
            end

            -- Draw ground shadow under sprite using the exact battlefield helper for fidelity
            do
              -- For Magnus/Zen/Rice, shadow stays geometrically centered in the box (ignoring offset)
              local bottomX = (isMagnus or isZen or isRice) and (ix + math.floor(iw / 2 + 0.5)) or
                  (dx + math.floor(drawW / 2 + 0.5))
              local bottomY = dy + drawH
              -- For Rice: use battlefield-equivalent scale for shadow instead of card display scale
              local shadowS = s
              if isRice then
                local frameH = unit.frameH or 32
                local battleSize = ((ui.battle and ui.battle.allySize32 and ui.battle.allySize32 > 0) and ui.battle.allySize32) or
                    64
                shadowS = math.max(1, math.floor(battleSize / frameH))
                local footScreenY = nil
                local footOffCard = getStableBoundsFootOffsetY(unit, s)
                if footOffCard then
                  footScreenY = dy + footOffCard
                end
                local footOffShadow = getStableBoundsFootOffsetY(unit, shadowS)
                if footScreenY and footOffShadow then
                  bottomY = math.floor(footScreenY + ((frameH * shadowS) - footOffShadow) + 0.5)
                end
              end
              if isRice then
                local shadowCfgCard = (ui and ui.battle and ui.battle.shadow) or {}
                local widthPx, heightPx = _getShadowSize(unit, shadowCfgCard)
                local yoff = shadowCfgCard.yOffsetPx or 0
                local strength = (shadowCfgCard.strength or 0.9) * alpha
                local power = unit.shadowPower or (shadowCfgCard.powerDefault or 2.0)
                Shadow.draw(bottomX, bottomY + yoff, widthPx, heightPx, shadowS, strength, nil, power)
              elseif drawUnitShadow then
                drawUnitShadow(unit, shadowS, bottomX, bottomY, false, alpha)
              end
            end
            local baseRu = battlefield and battlefield.classSelect and battlefield.classSelect.ru or nil
            local drawRu = {
              grade = (baseRu and baseRu.grade) or 'normal',
              sym = (baseRu and baseRu.sym) or (choice and choice.sym) or 'W',
              jackpot5th = (baseRu and baseRu.jackpot5th) or (choice and choice.jackpot5th)
            }
            if _G.Render2 and _G.Render2.drawClassCardUnitEffects then
              _G.Render2.drawClassCardUnitEffects(ui, drawRu, unit.image, quad, dx, dy, s, s, alpha)
            else
              love.graphics.setColor(1, 1, 1, alpha)
              love.graphics.draw(unit.image, quad, dx, dy, 0, s, s)
              love.graphics.setColor(1, 1, 1, 1)
            end

            -- Unit flash overlay (applies regardless of draw method)
            if flashAlpha > 0 then
              love.graphics.setBlendMode('add')
              love.graphics.setColor(1, 1, 1, flashAlpha * alpha)
              love.graphics.draw(unit.image, quad, dx, dy, 0, s, s)
              love.graphics.setBlendMode('alpha')
              love.graphics.setColor(1, 1, 1, 1)
            end
          end
        end
      end

      -- (skill frame is now drawn before card content above)

      local textY = iy + ih + pad + math.floor((ui and ui.classCard and ui.classCard.nameOffsetY) or -8)
      if not isLockedChoice and not isEmptyChoice then
        -- Name centered (use font width for UTF-8 safety)
        local _cLang = _G.currentGameLang or 'ko'
        local name = lang.translateUnitName(tostring(opts[i].name or ''), _cLang)
        if name == '' then name = (_cLang == 'en' and ('Option ' .. i) or ('옵션 ' .. i)) end
        love.graphics.setColor(0.231372549, 0.1960784314, 0.1568627451, alpha)
        local nameFont = setClassCardFont()
        local nameW = (nameFont and nameFont.getWidth) and nameFont:getWidth(name) or (#name * 6)
        local textX = x + math.floor(cardW / 2 - (nameW or 0) / 2)
        do
          local nudge = 0
          if i == 1 then
            nudge = (ui and ui.classCard and ui.classCard.leftCardNudgeX) or 0
          elseif i == 2 then
            nudge = (ui and ui.classCard and ui.classCard.middleCardNudgeX) or 0
          else
            nudge = (ui and ui.classCard and ui.classCard.rightCardNudgeX) or 0
          end
          textX = textX + math.floor(nudge)
        end
        love.graphics.print(name, textX, textY)

        if flashAlpha > 0 then
          love.graphics.setBlendMode('add')
          love.graphics.setColor(1, 1, 1, flashAlpha * alpha)
          love.graphics.print(name, textX, textY)
          love.graphics.setBlendMode('alpha')
        end
      end
      if not isLockedChoice and not isEmptyChoice then
        local choice = opts[i]
        local roList = nil
        if choice and choice.randomOption then
          roList = { choice.randomOption }
        elseif choice and type(choice.randomOptions) == 'table' then
          roList = choice.randomOptions
        end

        -- Reset hover state for this frame (once per first iteration = highest index in reverse loop)
        if battlefield.classSelect and i == nCards then
          battlefield.classSelect._prevHoveredRandomOption = battlefield.classSelect._hoveredRandomOption
          battlefield.classSelect._hoveredRandomOption = nil
        end

        if roList then
          if battlefield.classSelect then
            battlefield.classSelect._roHoverProgs = battlefield.classSelect._roHoverProgs or {}
            battlefield.classSelect._roHoverProgs[i] = battlefield.classSelect._roHoverProgs[i] or {}
          end

          local baseSize = (ui and ui.classCard and ui.classCard.randomOptionIconSizePx) or 28
          local size = math.floor(baseSize * ((ui and ui.scale) or 1) + 0.5)
          local offX = (ui and ui.classCard and ui.classCard.randomOptionIconOffsetX) or 0
          local offY = (ui and ui.classCard and ui.classCard.randomOptionIconOffsetY) or 0
          local gap = math.floor(2 * ((ui and ui.scale) or 1)) -- Gap also scaled
          local count = #roList
          local maxDraw = 5

          -- Hit test setup
          local mx, my = nil, nil
          if ui and ui.tooltip and ui.tooltip.mouseX and ui.tooltip.mouseY then
            mx, my = ui.tooltip.mouseX, ui.tooltip.mouseY
          else
            mx, my = love.mouse.getPosition()
            if ui and ui.scale and ui.scale > 0 then
              mx, my = mx / ui.scale, my / ui.scale
            end
          end

          -- Card transform compensation:
          -- The whole card is drawn under a push/pop scale around the card center.
          -- Convert mouse into the card's unscaled local space for hit-tests, and
          -- convert anchors back into screen space for the tooltip.
          local pivotX = roundPx(x + cardW / 2)
          local pivotY = roundPx(y + cardH / 2)
          local cardScale = totalScale or 1.0
          if cardScale == 0 then cardScale = 1.0 end
          local invCardScale = 1.0 / cardScale

          for j = 1, math.min(count, maxDraw) do
            local ro = roList[j]
            local iconImg = (ro and getRandomOptionIcon) and getRandomOptionIcon(assets, ro) or nil
            if iconImg then
              -- Align from right to left
              local totalW = math.min(count, maxDraw) * size + math.max(0, math.min(count, maxDraw) - 1) * gap
              local groupRightX = x + cardW - pad + math.floor(offX + 0.5)
              local groupX = groupRightX - totalW
            local bx = groupX + (j - 1) * (size + gap)
            local by = y + pad + math.floor(offY + 0.5)

              local iw, ih = iconImg:getWidth(), iconImg:getHeight()
              local baseScale = size / math.max(1, math.max(iw, ih))
              local cx = bx + size * 0.5
              local cy = by + size * 0.5
              local ox, oy = iw * 0.5, ih * 0.5

              -- Hit-test before drawing so hover scale reacts immediately on
              -- class cards, matching imprint-panel random option icons.
              local hitForAnim = false
              do
                local mxL, myL = mx, my
                if cardScale ~= 1.0 then
                  mxL = pivotX + (mx - pivotX) * invCardScale
                  myL = pivotY + (my - pivotY) * invCardScale
                end

                local baseDx = cx - ox * baseScale
                local baseDy = cy - oy * baseScale
                if mxL >= baseDx and mxL <= baseDx + (iw * baseScale)
                    and myL >= baseDy and myL <= baseDy + (ih * baseScale) then
                  local roData = (ro and getRandomOptionIconData) and getRandomOptionIconData(assets, ro) or nil
                  if roData then
                    local relX = math.floor((mxL - baseDx) / baseScale)
                    local relY = math.floor((myL - baseDy) / baseScale)
                    if relX >= 0 and relX < iw and relY >= 0 and relY < ih then
                      local _, _, _, a = roData:getPixel(relX, relY)
                      if a > 0.05 then hitForAnim = true end
                    end
                  else
                    hitForAnim = true
                  end
                end
              end

              -- Animation Logic
              local animScaleMult = 1.0
              if battlefield.classSelect then
                battlefield.classSelect._roHoverProgs[i][j] = battlefield.classSelect._roHoverProgs[i][j] or 0

                local prev = battlefield.classSelect._prevHoveredRandomOption
                local isTarget = (prev and prev.cardIndex == i and prev.index == j)
                local target = (hitForAnim or isTarget) and 1 or 0

                local curr = battlefield.classSelect._roHoverProgs[i][j]
                local dt = love.timer.getDelta()
                local speed = 12

                battlefield.classSelect._roHoverProgs[i][j] = curr + (target - curr) * math.min(dt * speed, 1)
                animScaleMult = 1 + 0.15 * battlefield.classSelect._roHoverProgs[i][j]
              end

              local scale = baseScale * animScaleMult

              -- Center point drawing

              -- Reconstruct top-left for hit test
              local dx = cx - ox * scale
              local dy = cy - oy * scale

              -- Bloom Effect for Legendary (Smooth glow background)
              if ro and ro.rarity then
                local grade = tostring(ro.rarity):lower()
                if grade == 'legend' or grade == 'legendary' then
                  local bh = getRoGlowShader()
                  local wp = getWhitePixel()
                  if bh and wp then
                    local oldShader = love.graphics.getShader()
                    local oldBlend, oldAlphaMode = love.graphics.getBlendMode()

                    love.graphics.setShader(bh)
                    love.graphics.setBlendMode('add', 'alphamultiply')

                    -- Legendary Glow Color (Bright Gold/Orange)
                    local gCol = { 0.99, 0.82, 0.18 }
                    bh:send('glowColor', { gCol[1], gCol[2], gCol[3], 0.55 * (alpha or 1.0) })

                    -- Draw behind the icon, scaled up (matched with imprint panel)
                    local bloomSize = size * 2.40 * (animScaleMult or 1.0)
                    love.graphics.draw(wp, cx, cy, 0, bloomSize, bloomSize, 0.5, 0.5)

                    love.graphics.setShader(oldShader)
                    love.graphics.setBlendMode(oldBlend, oldAlphaMode)
                  end
                end
              end

              -- 1. Draw Outline (Shader)
              local sh = getRandomOptionOutlineShader()
              if sh then
                sh:send('texelStep', { 1 / iw, 1 / ih })

                local roCfg = (ui and ui.imprintPanel and ui.imprintPanel.randomOption)
                local oCol = (roCfg and roCfg.outlineColor) or { 0.55, 0.48, 0.43, 1 }
                sh:send('outlineColor', { oCol[1], oCol[2], oCol[3], (oCol[4] or 1) * alpha })

                sh:send('threshold', 0.05)
                sh:send('radiusPx', 1.15)

                love.graphics.setShader(sh)
                love.graphics.draw(iconImg, cx, cy, 0, scale, scale, ox, oy)
                love.graphics.setShader()
              end

              -- 2. Draw Icon
              love.graphics.setColor(1, 1, 1, alpha)
              love.graphics.draw(iconImg, cx, cy, 0, scale, scale, ox, oy)

              -- 3. Grade VFX (Diagonal Sweep for Rare/Legendary/Prism)
              if ro and ro.rarity then
                local grade = tostring(ro.rarity):lower()
                if grade == 'legend' or grade == 'l' then grade = 'legendary' end
                if grade == 'rare' or grade == 'legendary' or grade == 'advanced' then
                  -- Reuse the unit sprite effect logic (now quad-flexible and rarity-aware)
                  drawLegendarySpriteEffects(ui, ro, iconImg, nil, cx, cy, scale, scale, 0, ox, oy)
                elseif grade == 'prism' then
                  -- Prismatic foil logic for icons (simplified from unit logic)
                  local sh = getPrismFoilShader()
                  if sh then
                    local cfg = (ui and ui.battle and (ui.battle.jackpotFoil or ui.battle.jackpotRainbow)) or {}
                    local pAlpha = (cfg.alpha ~= nil) and cfg.alpha or 0.32

                    local oldShader = love.graphics.getShader()
                    local oldBlend, oldAlphaMode = love.graphics.getBlendMode()

                    love.graphics.setShader(sh)
                    local ang = ((cfg.angleDeg or 20) * math.pi / 180)
                    local dirx, diry = math.cos(ang), math.sin(ang)
                    local cycleSec = (cfg.cycleSec or 4.0)
                    sh:send('u_time', getPhasedSweepTime(love.timer.getTime(), ro, cycleSec))
                    sh:send('u_alpha', pAlpha * alpha)
                    sh:send('u_dir', { dirx, diry })
                    sh:send('u_cycle', cycleSec)
                    sh:send('u_scale', (cfg.scale or 2.5))

                    -- Standard foil uniforms
                    local grain = cfg.grain or {}
                    local film = cfg.film or {}
                    sh:send('u_grainScale', (grain.scale or 3.0))
                    sh:send('u_grainAmp', (grain.amp or 0.20))
                    sh:send('u_filmFreq', (film.freq or 2.0))
                    sh:send('u_filmAmp', (film.amp or 0.25))
                    sh:send('u_specular', (cfg.specular or 0.35))
                    sh:send('u_fresnelPow', (cfg.fresnelPow or 2.5))
                    sh:send('u_colorGain', (cfg.colorGain or 1.0))
                    sh:send('u_saturation', (cfg.saturation or 1.0))
                    sh:send('u_mixBP', (cfg.mixBP or 0.55))
                    sh:send('u_frameUV', { 0, 0, 1, 1 }) -- Full image UVs for icons

                    love.graphics.setColor(1, 1, 1, alpha)
                    if oldAlphaMode ~= nil then
                      love.graphics.setBlendMode('add', 'alphamultiply')
                    else
                      love.graphics.setBlendMode('add')
                    end
                    love.graphics.draw(iconImg, cx, cy, 0, scale, scale, ox, oy)

                    love.graphics.setColor(1, 1, 1, 1)
                    love.graphics.setShader(oldShader)
                    if oldAlphaMode ~= nil then
                      love.graphics.setBlendMode(oldBlend, oldAlphaMode)
                    else
                      love.graphics.setBlendMode(oldBlend)
                    end
                  end
                end
              end
              love.graphics.setColor(1, 1, 1, 1)

              -- 3. Hit Test for Tooltip
              if hitForAnim then
                if battlefield.classSelect then
                  -- Specific icon bounds for better tooltip centering
                  local ax, ay, aw, ah = bx, by, size, size
                  if cardScale ~= 1.0 then
                    ax = pivotX + (bx - pivotX) * cardScale
                    ay = pivotY + (by - pivotY) * cardScale
                    aw = size * cardScale
                    ah = size * cardScale
                  end
                  battlefield.classSelect._hoveredRandomOption = {
                    option = ro,
                    anchor = { x = roundPx(ax), y = roundPx(ay), w = roundPx(aw), h = roundPx(ah) }, -- Anchor for tooltip
                    index = j,
                    cardIndex = i,
                    sym = baseRu and baseRu.sym or 'W'
                  }
                end
              end
            end
          end
        end
      end
      local descSidePad = math.floor(((ui and ui.classCard and ui.classCard.descSidePadPx) or 0) + 0.5)
      local descOffsetX = math.floor(((ui and ui.classCard and ui.classCard.descTextOffsetX) or 0) + 0.5)
      local function getClassTypeLabel(opt)
        local id = opt and opt.id or ''
        local nm = opt and opt.name or ''
        if id == 'MiniSwordMan02' or nm == '병사' then
          return '균형형'
        elseif id == '해적' or nm == '해적' then
          return '공격형'
        elseif id == 'MiniSwordMan03' or nm == '기사' then
          return '방어형'
        elseif id == '성기사' or nm == '성기사' then
          return '방어형'
        elseif id == '염투사' or nm == '염투사' then
          return '공격형'
        elseif id == '오딘' or nm == '오딘' then
          return '철벽형'
        elseif id == '엘프기사' or nm == '엘프기사' then
          return '방어형'
        elseif id == '엘프병사' or nm == '엘프병사' then
          return '균형형'
        elseif id == '해골 투사' or nm == '해골 투사' or id == '해골기사' or nm == '해골기사' then
          return '공격형'
        elseif id == '크루세이더' or nm == '크루세이더' then
          return '방어형'
        elseif id == '스펙터' or nm == '스펙터' then
          return '공속형'
        elseif id == '플레어' or nm == '플레어' then
          return '범위형'
        elseif id == '팔라딘' or nm == '팔라딘' then
          return '철벽형'
        elseif id == '레버넌트' or nm == '레버넌트' then
          return '균형형'
        elseif id == '드루이드' or nm == '드루이드' then
          return '지원형'
        elseif id == '엔트' or nm == '엔트' or id == '엔트로드' or nm == '엔트로드' then
          return '방어형'
        elseif id == '빅터' or nm == '빅터' or id == '프랑켄슈타인' or nm == '프랑켄슈타인' then
          return '범위형'
        elseif id == '바그' or nm == '바그' then
          return '균형형'
        elseif id == '스카우트' or nm == '스카우트' then
          return '암살형'
        elseif id == '암검사' or nm == '암검사' then
          return '치명형'
        elseif id == '마검사' or nm == '마검사' then
          return '균형형'
        elseif id == '게이즈' or nm == '게이즈' then
          return '증폭형'
        elseif id == '베일' or nm == '베일' then
          return '확산형'
        elseif id == '라이스' or nm == '라이스' then
          return '전면형'
        elseif id == '마그누스' or nm == '마그누스' then
          return '범위형'
        elseif id == '크러셔' or nm == '크러셔' then
          return '방어형'
        elseif id == '사수 병사' or nm == '사수 병사' then
          return '균형형'
        elseif id == 'MiniArcherMan02' or nm == '석궁수' then
          return '공격형'
        elseif id == '엘프 궁수' or nm == '엘프 궁수' or id == '엘프궁수' or nm == '엘프궁수' then
          return '공속형'
        elseif id == '하이 엘프' or nm == '하이 엘프' then
          return '공속형'
        elseif id == '데드아이' or nm == '데드아이' then
          return '치명형'
        elseif id == '레인저' or nm == '레인저' then
          return '치명형'
        elseif id == '로빈 후드' or nm == '로빈 후드' then
          return '공속형'
        elseif id == '순찰자' or nm == '순찰자' then
          return '공속형'
        elseif id == 'MiniArcherMan03' or nm == '장궁병' then
          return '공격형'
        elseif id == '명사수' or nm == '명사수' then
          return '치명형'
        elseif id == '해골 사수' or nm == '해골 사수' then
          return '공격형'
        elseif id == '엘프 사수' or nm == '엘프 사수' then
          return '공속형'
        elseif id == '그린 섀도우' or nm == '그린 섀도우' then
          return '균형형'
        elseif id == '바이올' or nm == '바이올' then
          return '파쇄형'
        elseif id == '바이올렛 둠' or nm == '바이올렛 둠' then
          return '공격형'
        elseif id == 'MiniSpearMan02' or nm == '창위병' then
          return '방어형'
        elseif id == '약탈자' or nm == '약탈자' then
          return '공격형'
        elseif id == '바이킹' or nm == '바이킹' then
          return '공격형'
        elseif id == '바바리안' or nm == '바바리안' then
          return '공격형'
        elseif id == '하이 엘프 보병' or nm == '하이 엘프 보병' then
          return '방어형'
        elseif id == '엘프 보병' or nm == '엘프 보병' then
          return '방어형'
        elseif id == '엘프창병' or nm == '엘프창병' then
          return '방어형'
        elseif id == 'MiniSpearMan03' or nm == '근위병' then
          return '철벽형'
        elseif id == '허스칼' or nm == '허스칼' then
          return '공속형'
        elseif id == '무법자' or nm == '무법자' then
          return '공격형'
        elseif id == '엘프 근위병' or nm == '엘프 근위병' then
          return '균형형'
        elseif id == '해골 근위병' or nm == '해골 근위병' then
          return '파쇄형' -- Breaker type
        elseif id == '주술사' or nm == '주술사' then
          return '공격형'
        elseif id == '엘프 주술사' or nm == '엘프 주술사' then
          return '파쇄형'
        elseif id == '엘프법사' or nm == '엘프법사' then
          return '공속형'
        elseif id == '야생법사' or nm == '야생법사' then
          return '소환형'
        elseif id == '엘프 현자' or nm == '엘프 현자' then
          return '공속형'
        elseif id == '원시법사' or nm == '원시법사' then
          return '소환형'
        elseif id == '해골 마도사' or nm == '해골 마도사' then
          return '공격형'
        elseif id == '대주술사' or nm == '대주술사' then
          return '공격형'
        elseif id == '치유술사' or nm == '치유술사' then
          return '회복형'
        elseif id == '대사제' or nm == '대사제' then
          return '회복형'
        elseif id == '루나 현자' or nm == '루나 현자' then
          return '공속형'
        elseif id == '안틀러' or nm == '안틀러' then
          return '공격형'
        elseif id == '리치' or nm == '리치' then
          return '소환형'
        elseif id == '네크로 로드' or nm == '네크로 로드' then
          return '소환형'
        elseif id == '성황' or nm == '성황' then
          return '균형형'
        elseif id == '데스 나이트' or nm == '데스 나이트' then
          return '파쇄형'
        elseif id == '데스 로드' or nm == '데스 로드' then
          return '균형형'
        elseif id == '검성제' or nm == '검성제' then
          return '공속형'
        elseif id == '검황' or nm == '검황' then
          return '균형형'
        elseif id == '장군' or nm == '장군' then
          return '방어형'
        elseif id == '망령' or nm == '망령' then
          return '공격형'
        elseif id == '돌격병' or nm == '돌격병' then
          return '균형형'
        elseif id == '도끼 기병' or nm == '도끼 기병' then
          return '공격형'
        elseif id == '무법 기병' or nm == '무법 기병' then
          return '공격형'
        elseif id == '엘프 기병' or nm == '엘프 기병' then
          return '균형형'
        elseif id == '하이 엘프 기병' or nm == '하이 엘프 기병' then
          return '균형형'
        elseif id == '야만 기병' or nm == '야만 기병' then
          return '공격형'
        elseif id == '광폭 기병' or nm == '광폭 기병' then
          return '공격형'
        elseif id == 'MiniHorseMan03' or nm == '중기병' then
          return '방어형'
        elseif id == '워베어' or nm == '워베어' then
          return '균형형'
        elseif id == '엘프 중기병' or nm == '엘프 중기병' then
          return '공속형'
        elseif id == '해골 중기병' or nm == '해골 중기병' then
          return '공격형'
        elseif id == '황제' or nm == '황제' then
          return '공격형'
        elseif id == '베테랑' or nm == '베테랑' then
          return '공격형'
        elseif id == '해적왕' or nm == '해적왕' then
          return '공격형'
        elseif id == '크러셔' or nm == '크러셔' then
          return '방어형'
        elseif id == '젠' or nm == '젠' then
          return '방어형'
        elseif id == '소울 리퍼' or nm == '소울 리퍼' then
          return '파쇄형'
        elseif id == '나이트메어' or nm == '나이트메어' then
          return '균형형'
        elseif id == '글로리' or nm == '글로리' then
          return '파쇄형'
        elseif id == '루시엘' or nm == '루시엘' then
          return '균형형'
        elseif id == '글룸' or nm == '글룸' then
          return '방어형'
        elseif id == '카오스' or nm == '카오스' then
          return '철벽형'
        elseif id == '우르간' or nm == '우르간' or id == 'Urgan' or nm == 'Urgan' then
          return '철벽형'
        elseif id == '그리즐' or nm == '그리즐' then
          return '철벽형'
        elseif nm == '철벽형' or nm == '돌격형' or nm == '기습형' then
          return nm
        end
        return nil
      end
      do
        local typeLabel = (not isLockedChoice and not isEmptyChoice) and getClassTypeLabel(opts[i]) or nil
        if typeLabel then
          typeLabel = lang.translateClassType(typeLabel, _G.currentGameLang or 'ko')
          local typeOffsetX = math.floor(((ui and ui.classCard and ui.classCard.titleOffsetX) or 0) + 0.5)
          local typeOffsetY = math.floor(((ui and ui.classCard and ui.classCard.titleOffsetY) or 0) + 0.5)
          setClassCardFont()
          love.graphics.setColor(0.4235294118, 0.2980392157, 0.168627451, alpha)
          love.graphics.print(typeLabel, x + pad + descSidePad + descOffsetX + typeOffsetX, textY + 16 + typeOffsetY)
          love.graphics.setColor(1, 1, 1, 1)
        end
      end
      -- Stats summary (current + delta)
      if not isLockedChoice and not isEmptyChoice then
        local ru = battlefield.classSelect and battlefield.classSelect.ru or nil
        local choice = opts[i]
        local cname = tostring(choice and (choice.name or choice.id) or "")
        local hpArrows, atkArrows, aspdArrows = 0, 0, 0
        local distArrows = nil
        if choice and (choice.id == "MiniSwordMan02" or cname == "병사") then
          hpArrows, atkArrows, aspdArrows = 2, 1, 1
        elseif choice and (choice.id == '해적' or cname == '해적') then
          hpArrows, atkArrows, aspdArrows = 1, 2, 2
        elseif choice and (choice.id == '엘프병사' or cname == "엘프병사") then
          hpArrows, atkArrows, aspdArrows = 2, 2, 1
        elseif choice and (choice.id == '사수 병사' or cname == "사수 병사") then
          hpArrows, atkArrows, aspdArrows = 2, 1, 1
        elseif choice and (cname == "석궁수") then
          hpArrows, atkArrows, aspdArrows = 3, 3, -2
        elseif choice and (cname == "엘프궁수") then
          hpArrows, atkArrows, aspdArrows = 1, 1, 2
        elseif choice and (cname == "로빈 후드") then
          hpArrows, atkArrows, aspdArrows = 1, 2, 3
        elseif choice and (cname == "그린 섀도우") then
          hpArrows, atkArrows, aspdArrows = 4, 4, 0
        elseif choice and (cname == "바이올") then
          hpArrows, atkArrows, aspdArrows = 1, 5, -2
        elseif choice and (cname == "바이올렛 둠") then
          hpArrows, atkArrows, aspdArrows = 3, 5, 0
        elseif choice and (cname == "장궁병") then
          hpArrows, atkArrows, aspdArrows = 4, 2, 1
        elseif choice and (cname == "순찰자") then
          hpArrows, atkArrows, aspdArrows = 2, 2, 3
        elseif choice and (cname == "명사수") then
          hpArrows, atkArrows, aspdArrows = 3, 3, -1
        elseif choice and (cname == "엘프 사수") then
          hpArrows, atkArrows, aspdArrows = 1, 1, 3
        elseif choice and (cname == "해골 사수") then
          hpArrows, atkArrows, aspdArrows = 1, 3, -1
        elseif choice and (cname == "창위병") then
          hpArrows, atkArrows, aspdArrows = 3, 1, 1
        elseif choice and (cname == "약탈자") then
          hpArrows, atkArrows, aspdArrows = 2, 2, 3
        elseif choice and (cname == "바이킹") then
          -- 바이킹 (공격형): HP ▲, ATK ▲▲▲, ASPD -, DIST -
          hpArrows, atkArrows, aspdArrows = 1, 3, 0
          distArrows = 0
        elseif choice and (cname == "바바리안") then
          -- 바바리안 (공격형): HP ▲▲, ATK ▲▲▲▲, ASPD -, DIST -
          hpArrows, atkArrows, aspdArrows = 2, 4, 0
          distArrows = 0
        elseif choice and (cname == "하이 엘프 보병") then
          -- 하이 엘프 보병 (방어형): HP ▲▲▲▲, ATK ▲, ASPD ▲, DIST -
          hpArrows, atkArrows, aspdArrows = 4, 1, 1
          distArrows = 0
        elseif choice and (cname == "엘프 보병") then
          hpArrows, atkArrows, aspdArrows = 3, 1, 1
        elseif choice and (cname == "엘프창병") then
          hpArrows, atkArrows, aspdArrows = 2, 1, 0
        elseif choice and (cname == "근위병") then
          hpArrows, atkArrows, aspdArrows = 5, 2, -1
        elseif choice and (cname == "무법자") then
          hpArrows, atkArrows, aspdArrows = 3, 4, 0
        elseif choice and (cname == "허스칼") then
          hpArrows, atkArrows, aspdArrows = 1, 1, 2
        elseif choice and (cname == "엘프 근위병") then
          hpArrows, atkArrows, aspdArrows = 2, 2, 1
        elseif choice and (cname == "해골 근위병") then
          hpArrows, atkArrows, aspdArrows = 1, 4, -1
        elseif choice and (cname == "주술사") then
          hpArrows, atkArrows, aspdArrows = 2, 3, 1
        elseif choice and (cname == "엘프 주술사") then
          hpArrows, atkArrows, aspdArrows = -1, 3, -1
        elseif choice and (cname == "엘프법사") then
          -- vs 마도사: HP ▲ ATK ▲ ASPD ▲▲ DIST -
          hpArrows, atkArrows, aspdArrows = 1, 1, 2
          distArrows = 0
        elseif choice and (cname == "야생법사") then
          -- vs 마도사: HP ▲▲ ATK ▲▲ ASPD ▼ DIST ▼▼▼
          hpArrows, atkArrows, aspdArrows = 2, 2, -1
          distArrows = -3
        elseif choice and (cname == "엘프 현자") then
          -- vs 엘프법사: HP ▲▲ ATK ▲ ASPD ▲▲ DIST -
          hpArrows, atkArrows, aspdArrows = 2, 1, 2
          distArrows = 0
        elseif choice and (cname == "원시법사") then
          -- vs 야생법사: HP ▲▲ ATK ▲▲▲ ASPD ▼ DIST -
          hpArrows, atkArrows, aspdArrows = 2, 3, -1
          distArrows = 0
        elseif choice and (cname == "해골 마도사") then
          hpArrows, atkArrows, aspdArrows = 1, 3, -1
        elseif choice and (cname == "리치") then
          hpArrows, atkArrows, aspdArrows = 2, 1, -2
        elseif choice and (cname == "대주술사") then
          hpArrows, atkArrows, aspdArrows = 3, 4, 0
        elseif choice and (cname == "치유술사") then
          hpArrows, atkArrows, aspdArrows = 2, 1, 2
        elseif choice and (cname == "대사제") then
          hpArrows, atkArrows, aspdArrows = 3, 4, 0
        elseif choice and (cname == "루나 현자") then
          hpArrows, atkArrows, aspdArrows = 1, 2, 3
        elseif choice and (cname == "안틀러") then
          hpArrows, atkArrows, aspdArrows = 3, 5, -1
        elseif choice and (cname == "안틀러") then
          hpArrows, atkArrows, aspdArrows = 3, 5, -1
        elseif choice and (cname == "네크로 로드") then
          hpArrows, atkArrows, aspdArrows = 2, 2, -1
        elseif choice and (cname == "황제") then
          hpArrows, atkArrows, aspdArrows = 2, 4, 1
        elseif choice and (cname == "베테랑") then
          hpArrows, atkArrows, aspdArrows = 3, 3, 0
        elseif choice and (cname == "해적왕") then
          hpArrows, atkArrows, aspdArrows = 2, 4, 1
        elseif choice and (cname == "검황") then
          hpArrows, atkArrows, aspdArrows = 4, 3, 2
        elseif choice and (cname == "장군") then
          hpArrows, atkArrows, aspdArrows = 5, 3, 0
        elseif choice and (cname == "망령") then
          hpArrows, atkArrows, aspdArrows = -1, 3, 1
        elseif choice and (cname == "돌격병") then
          -- 돌격병 (균형형): HP ▲▲, ATK ▲▲, ASPD ▲
          hpArrows, atkArrows, aspdArrows = 2, 2, 1
        elseif choice and (cname == "도끼 기병") then
          -- 도끼 기병 (공격형): HP ▲, ATK ▲▲▲, ASPD ▲, DIST -
          hpArrows, atkArrows, aspdArrows = 1, 3, 1
          distArrows = 0
        elseif choice and (cname == "무법 기병") then
          -- 무법 기병 (공격형): HP ▲▲, ATK ▲▲▲, ASPD -, DIST -
          hpArrows, atkArrows, aspdArrows = 2, 3, 0
          distArrows = 0
        elseif choice and (cname == "엘프 기병") then
          hpArrows, atkArrows, aspdArrows = 2, 1, 2
        elseif choice and (cname == "야만 기병") then
          hpArrows, atkArrows, aspdArrows = 1, 3, 0
        elseif choice and (cname == "하이 엘프 기병") then
          hpArrows, atkArrows, aspdArrows = 3, 1, 1
        elseif choice and (cname == "광폭 기병") then
          hpArrows, atkArrows, aspdArrows = 2, 3, 1
        elseif choice and (cname == "중기병") then
          -- 중기병 (방어형): HP ▲▲▲▲, ATK ▲, ASPD ▼
          hpArrows, atkArrows, aspdArrows = 4, 1, -1
        elseif choice and (cname == "워베어") then
          hpArrows, atkArrows, aspdArrows = 2, 2, -1
        elseif choice and (cname == "엘프 중기병") then
          hpArrows, atkArrows, aspdArrows = 1, 1, 3
        elseif choice and (cname == "해골 중기병") then
          hpArrows, atkArrows, aspdArrows = 1, 3, -1
        elseif choice and (cname == "기사") then
          hpArrows, atkArrows, aspdArrows = 4, 2, -1
        elseif choice and (cname == "성기사") then
          hpArrows, atkArrows, aspdArrows = 4, 1, 0
        elseif choice and (cname == "염투사") then
          hpArrows, atkArrows, aspdArrows = 1, 3, 1
        elseif choice and (cname == "오딘") then
          hpArrows, atkArrows, aspdArrows = 4, 2, -1
        elseif choice and (cname == "엘프기사") then
          hpArrows, atkArrows, aspdArrows = 4, 2, -1
        elseif choice and (cname == "해골 투사" or cname == "해골기사") then
          hpArrows, atkArrows, aspdArrows = 1, 3, -1
        elseif choice and (cname == "크루세이더") then
          hpArrows, atkArrows, aspdArrows = 4, 2, -2
        elseif choice and (cname == "스펙터") then
          hpArrows, atkArrows, aspdArrows = 3, 4, 3
        elseif choice and (cname == "플레어") then
          hpArrows, atkArrows, aspdArrows = 2, 4, 0
        elseif choice and (cname == "팔라딘") then
          hpArrows, atkArrows, aspdArrows = 5, 2, -1
        elseif choice and (cname == "레버넌트") then
          hpArrows, atkArrows, aspdArrows = 4, 3, -2
        elseif choice and (choice.id == '엔트' or cname == "엔트") then
          hpArrows, atkArrows, aspdArrows = 3, 2, -2
          distArrows = 0
        elseif choice and (choice.id == '빅터' or cname == "빅터") then
          hpArrows, atkArrows, aspdArrows = 1, 1, -1
          distArrows = 0
        elseif choice and (choice.id == '엔트로드' or cname == "엔트로드") then
          hpArrows, atkArrows, aspdArrows = 3, 2, 0
          distArrows = 0
        elseif choice and (choice.id == '프랑켄슈타인' or cname == "프랑켄슈타인") then
          hpArrows, atkArrows, aspdArrows = 2, 3, 0
          distArrows = 0
        elseif choice and (choice.id == '드루이드' or cname == "드루이드") then
          hpArrows, atkArrows, aspdArrows = 2, 1, 1
        elseif choice and (choice.id == '바그' or cname == "바그") then
          hpArrows, atkArrows, aspdArrows = 3, 4, -2
        elseif choice and (cname == "스카우트") then
          hpArrows, atkArrows, aspdArrows = 1, 5, 2
        elseif choice and (cname == "암검사") then
          hpArrows, atkArrows, aspdArrows = 2, 5, 1
        elseif choice and (cname == "마검사") then
          hpArrows, atkArrows, aspdArrows = 3, 3, 0
        elseif choice and (cname == "게이즈") then
          hpArrows, atkArrows, aspdArrows = 3, 5, 1
        elseif choice and (cname == "베일") then
          hpArrows, atkArrows, aspdArrows = 2, 5, -1
        elseif choice and (cname == "라이스") then
          hpArrows, atkArrows, aspdArrows = 5, 5, -4
        elseif choice and (cname == "마그누스") then
          hpArrows, atkArrows, aspdArrows = 5, 4, -2
        elseif choice and (cname == "카오스") then
          -- 카오스 (철벽형): HP +60% (▲x5), ATK +10% (▲x3), ASPD 0% (-)
          hpArrows, atkArrows, aspdArrows = 5, 3, 0
        elseif choice and (cname == "우르간" or cname == "Urgan") then
          -- 우르간 (철벽형): HP +60% (▲x5), ATK +20% (▲x3), ASPD -10% (▼x1)
          hpArrows, atkArrows, aspdArrows = 5, 3, -1
        elseif choice and (cname == "크러셔") then
          hpArrows, atkArrows, aspdArrows = 5, 2, -1
        elseif choice and (cname == "엘프 궁수" or cname == "엘프궁수") then
          hpArrows, atkArrows, aspdArrows = 1, 1, 3
        elseif choice and (cname == "하이 엘프") then
          hpArrows, atkArrows, aspdArrows = 2, 2, 2
        elseif choice and (cname == "데드아이") then
          hpArrows, atkArrows, aspdArrows = 2, 4, 1
        elseif choice and (cname == "레인저") then
          hpArrows, atkArrows, aspdArrows = 1, 3, -3
        elseif choice and (cname == "젠") then
          -- 젠 (방어형): HP+60% (▲5), ATK+35% (▲3), ASPD-25% (▼1)
          hpArrows, atkArrows, aspdArrows = 5, 3, -1
        elseif choice and (cname == "소울 리퍼") then
          -- 소울 리퍼 (파쇄형): HP+20% (▲1), ATK+70% (▲5), ASPD-30% (▼2)
          hpArrows, atkArrows, aspdArrows = 1, 5, -2
        elseif choice and (cname == "나이트메어") then
          -- 나이트메어 (균형형): HP+35% (▲4), ATK+30% (▲4), ASPD+5% (▲1)
          hpArrows, atkArrows, aspdArrows = 4, 4, 1
        elseif choice and (cname == "글로리") then
          -- 글로리 (파쇄형): HP+10% (▲1), ATK+70% (▲5), ASPD-20% (▼1)
          hpArrows, atkArrows, aspdArrows = 1, 5, -1
        elseif choice and (cname == "루시엘") then
          -- 루시엘 (균형형): HP+40% (▲4), ATK+40% (▲4), ASPD-10% (▼1)
          hpArrows, atkArrows, aspdArrows = 4, 4, -1
        elseif choice and (cname == "글룸") then
          -- 글룸 (방어형): HP+70% (▲5), ATK+20% (▲2), ASPD-20% (▼1)
          hpArrows, atkArrows, aspdArrows = 5, 2, -1
        elseif choice and (cname == "성황") then
          hpArrows, atkArrows, aspdArrows = 2, 2, -1
        elseif choice and (cname == "검성제") then
          hpArrows, atkArrows, aspdArrows = 1, 1, 3
        elseif choice and (cname == "데스 나이트") then
          -- 데스 나이트 (파쇄형): HP+20% (▲1), ATK+70% (▲5), ASPD-20% (▼1)
          hpArrows, atkArrows, aspdArrows = 1, 5, -1
        elseif choice and (cname == "데스 로드") then
          -- 데스 로드 (균형형): HP+40% (▲4), ATK+50% (▲5), ASPD-20% (▼2)
          hpArrows, atkArrows, aspdArrows = 4, 5, -2
        elseif choice and (cname == "그리즐" or cname == "철벽형") then
          -- 그리즐 (철벽형): HP +80% (▲x5), ATK +10% (▲x1), ASPD -20% (▼x1)
          hpArrows, atkArrows, aspdArrows = 5, 1, -1
        elseif choice and (cname == "돌격형") then
          -- 그리즐 (돌격형): HP +25% (▲x2), ATK +35% (▲x3), ASPD +10% (▲x1)
          hpArrows, atkArrows, aspdArrows = 2, 3, 1
        elseif choice and (cname == "기습형") then
          -- 그리즐 (기습형): HP +5% (▲x1), ATK +45% (▲x4), ASPD +20% (▲x2)
          hpArrows, atkArrows, aspdArrows = 1, 4, 2
        end
        local stats = computeChoiceStats(ru, choice)
        if stats then
          local distArrowOverride = distArrows
          if distArrowOverride == nil then
            local distDelta = math.floor((stats.dist or 0) + 0.5) - math.floor((stats.dist0 or 0) + 0.5)
            if distDelta > 0 then
              distArrowOverride = 1
            elseif distDelta < 0 then
              distArrowOverride = -1
            else
              distArrowOverride = 0
            end
          end
          local font = setClassCardFont() or love.graphics.getFont()
          local statOffsetX = math.floor(((ui and ui.classCard and ui.classCard.statOffsetX) or 0) + 0.5)
          local statOffsetY = math.floor(((ui and ui.classCard and ui.classCard.statOffsetY) or 0) + 0.5)
          local baseLineH = _G.__slotMeasureUiTextHeight(font)
          if baseLineH <= 0 then baseLineH = font:getHeight() end
          local spacingMul = (ui and ui.classCard and ui.classCard.descLineSpacing) or 1.25
          if spacingMul < 1.0 then spacingMul = 1.0 end
          local lineStep = math.max(baseLineH, math.floor(baseLineH * spacingMul + 0.5))
          local descOffsetY = math.floor(((ui and ui.classCard and ui.classCard.descOffsetY) or 0) + 0.5)
          local yStart = textY + 20 + descOffsetY + statOffsetY
          local labelCol = (ui and ui.classCard and ui.classCard.statLabelColor) or { 0.33, 0.28, 0.22, 1 }
          local valueCol = (ui and ui.classCard and ui.classCard.statValueColor) or { 0.10, 0.10, 0.10, 1 }
          local deltaCol = (ui and ui.classCard and ui.classCard.statDeltaColor) or { 0.18, 0.55, 0.28, 1 }
          local deltaNegCol = (ui and ui.classCard and ui.classCard.statDeltaNegColor) or { 0.56, 0.23, 0.23, 1 }
          local deltaZeroCol = (ui and ui.classCard and ui.classCard.statDeltaZeroColor) or { 0.45, 0.45, 0.45, 1 }
          local appliedCol = (ui and ui.classCard and ui.classCard.statAppliedColor) or deltaCol
          local function fmtInt(n)
            n = math.floor((n or 0) + 0.5)
            local s = tostring(n)
            local k
            while true do
              s, k = s:gsub("^(%-?%d+)(%d%d%d)", '%1,%2')
              if k == 0 then break end
            end
            return s
          end
          local isSandbox = (battlefield and battlefield.sandboxMode == true)
          local CLASS_CARD_STAT_ICON = { HP = 'hp', ATK = 'atk', ASPD = 'aspd', DIST = 'dist', PWR = 'pwr' }
          local function drawStatLine(label, cur, nxt, sx, sy, interp, valueOverride, deltaAlphaMul, deltaOverride, popT,
                                      arrowOverride, hideDelta)
            local base = math.floor((cur or 0) + 0.5)
            local target = math.floor((nxt or 0) + 0.5)
            local c0 = base
            if interp then
              c0 = math.floor(base + (target - base) * interp + 0.5)
            end
            local fullDelta = target - base
            local d = target - c0
            if interp then
              d = math.floor((target - base) * (1 - interp) + 0.5)
            end
            local sign = (d > 0) and "+" or ""
            local labelText = label .. ":"
            local valueText = fmtInt(c0)
            local deltaText
            if d == 0 then
              deltaText = " -"
            else
              deltaText = string.format(" (%s%d)", sign, d)
            end
            local x1
            do
              local up = label and string.upper(tostring(label))
              local iconKey = CLASS_CARD_STAT_ICON[up]
              local ccIcons = assets and assets.tooltipStatIconsClassCard
              local icon = iconKey and ccIcons and ccIcons[iconKey]
                  or (iconKey and assets.tooltipStatIcons and assets.tooltipStatIcons[iconKey])
              if icon then
                local lnScale = 1
                local layoutFont = (type(rawget(_G, 'getChineseLatinFallbackFont')) == 'function' and _G.getChineseLatinFallbackFont(font)) or font
                local textH = layoutFont:getHeight()
                local iconH = icon:getHeight() * lnScale
                local iconY = math.floor(sy + (textH - iconH) * 0.5 + 0.5) + 1
                love.graphics.setColor(1, 1, 1, alpha)
                love.graphics.draw(icon, sx, iconY, 0, lnScale, lnScale)
                x1 = sx + math.floor(icon:getWidth() * lnScale + 4 + 0.5)
              else
                love.graphics.setColor(labelCol[1], labelCol[2], labelCol[3], (labelCol[4] or 1) * alpha)
                love.graphics.print(labelText, sx, sy)
                x1 = sx + _G.__slotMeasureUiTextWidth(font, labelText .. " ")
              end
            end
            local vc = valueOverride or valueCol
            if (valueOverride == appliedCol) and (fullDelta < 0) then
              vc = deltaNegCol
            end
            if fullDelta == 0 then
              vc = valueCol
            end
            love.graphics.setColor(vc[1], vc[2], vc[3], (vc[4] or 1) * alpha)
            local pop = popT or 0
            local jitter = math.floor(0.8 * (1 - pop) + 0.5)
            local jy = (jitter > 0) and (love.math.random(-jitter, jitter)) or 0
            local yAdj = math.floor(sy + jy + 0.5)
            love.graphics.print(valueText, x1, yAdj)
            local x2 = x1 + _G.__slotMeasureUiTextWidth(font, valueText)
            local da = (deltaAlphaMul == nil) and 1 or deltaAlphaMul
            local dc = deltaOverride or deltaCol
            if arrowOverride and arrowOverride < 0 then
              dc = deltaNegCol
            elseif fullDelta < 0 then
              dc = deltaNegCol
            elseif fullDelta == 0 then
              dc = deltaZeroCol
            end
            love.graphics.setColor(dc[1], dc[2], dc[3], (dc[4] or 1) * alpha * da)
            if arrowOverride and arrowOverride ~= 0 then
              local ps = math.max(1, math.floor(ui.scale or 1)) -- base pixel size
              local arrowW = 7 * ps
              local arrowH = 4 * ps
              local spacing = 2 * ps
              local ax = x2 + _G.__slotMeasureUiTextWidth(font, " ")
              local ay = sy + math.floor((baseLineH - arrowH) / 2 + 0.5) + ps

              for j = 1, math.abs(arrowOverride) do
                local curX = ax + (j - 1) * (arrowW + spacing)
                if arrowOverride > 0 then
                  -- Triangle UP (4 rows, 7px wide base)
                  love.graphics.rectangle("fill", curX + 3 * ps, ay, ps, ps)
                  love.graphics.rectangle("fill", curX + 2 * ps, ay + 1 * ps, 3 * ps, ps)
                  love.graphics.rectangle("fill", curX + 1 * ps, ay + 2 * ps, 5 * ps, ps)
                  love.graphics.rectangle("fill", curX, ay + 3 * ps, 7 * ps, ps)
                else
                  -- Triangle DOWN (4 rows, 7px wide base)
                  love.graphics.rectangle("fill", curX, ay, 7 * ps, ps)
                  love.graphics.rectangle("fill", curX + 1 * ps, ay + 1 * ps, 5 * ps, ps)
                  love.graphics.rectangle("fill", curX + 2 * ps, ay + 2 * ps, 3 * ps, ps)
                  love.graphics.rectangle("fill", curX + 3 * ps, ay + 3 * ps, ps, ps)
                end
              end
              if isSandbox and not hideDelta then
                local axTotal = ax + math.abs(arrowOverride) * (arrowW + spacing)
                love.graphics.print(deltaText, axTotal, sy)
              end
            elseif arrowOverride == 0 then
              local ps = math.max(1, math.floor(ui.scale or 1))
              local dashW = 7 * ps
              local dashH = ps
              local ax = x2 + _G.__slotMeasureUiTextWidth(font, " ")
              local ay = sy + math.floor((baseLineH - dashH) / 2 + 0.5) + 1
              local dc0 = deltaZeroCol
              love.graphics.setColor(dc0[1], dc0[2], dc0[3], (dc0[4] or 1) * alpha * da)
              love.graphics.rectangle("fill", ax, ay, dashW, dashH)
              if isSandbox and not hideDelta then
                love.graphics.print(deltaText, ax + dashW + (2 * ps), sy)
              end
            elseif not hideDelta then
              love.graphics.print(deltaText, x2, sy)
            end
          end
          local sx = x + pad + descSidePad + descOffsetX + statOffsetX
          local yy = yStart
          local statStartTime = outTotal + moveDur + impactDur
          local interp = (resolving and i == chosenIndex and resolveT >= statStartTime) and uStat or nil
          local applied = (resolving and i == chosenIndex and resolving.applied) and true or false
          local readyT = (resolving and resolving.readyCloseT) or 0
          local deltaFade = applied and (1 - clamp(readyT / 1.0, 0, 1)) or 1
          local vcol = applied and appliedCol or valueCol
          local dcol = applied and appliedCol or deltaCol
          local isStatting = (resolving and i == chosenIndex and resolveT >= statStartTime and interp)
          local function getPopT(key, cur, nxt)
            if not isStatting then return 1 end
            local base = math.floor((cur or 0) + 0.5)
            local target = math.floor((nxt or 0) + 0.5)
            local c0 = math.floor(base + (target - base) * interp + 0.5)
            local prev = resolving._statPrev or {}
            local pop = resolving._statPop or {}
            if prev[key] ~= c0 then
              pop[key] = 0
              prev[key] = c0
            else
              pop[key] = math.min(1, (pop[key] or 0) + 0.18)
            end
            resolving._statPrev = prev
            resolving._statPop = pop
            return pop[key] or 1
          end
          drawStatLine("HP", stats.hp0, stats.hp, sx, yy, interp, vcol, deltaFade, dcol,
            getPopT("hp", stats.hp0, stats.hp), hpArrows)
          yy = yy + lineStep
          drawStatLine("ATK", stats.atk0, stats.atk, sx, yy, interp, vcol, deltaFade, dcol,
            getPopT("atk", stats.atk0, stats.atk), atkArrows)
          yy = yy + lineStep
          drawStatLine("ASPD", stats.curASPDd, stats.nxtASPDd, sx, yy, interp, vcol, deltaFade, dcol,
            getPopT("aspd", stats.curASPDd, stats.nxtASPDd), aspdArrows)
          yy = yy + lineStep
          -- DIST fixed row (same slot where PWR used to be); PWR below only in sandbox
          drawStatLine("DIST", stats.dist0, stats.dist, sx, yy, interp, vcol, deltaFade, dcol,
            getPopT("dist", stats.dist0, stats.dist), distArrowOverride)
          yy = yy + lineStep
          if isSandbox then
            drawStatLine("PWR", stats.curPWR, stats.nxtPWR, sx, yy, interp, vcol, deltaFade, dcol,
              getPopT("pwr", stats.curPWR, stats.nxtPWR), nil, true)
          end
          love.graphics.setColor(1, 1, 1, 1)
        end
      end

      -- Hover detection for this card; collect preview, draw after loop
      if allowTooltip and not isLockedChoice and not isEmptyChoice then
        local hovered = (not resolving) and (battlefield.classSelect and battlefield.classSelect.hoveredIndex == i)
        if hovered then
          local choice = opts[i]
          local ru = battlefield.classSelect.ru
          if choice and ru and ru.stats then
            local stats = computeChoiceStats(ru, choice)
            if stats then
              -- Prepare data to draw after all cards
              -- Anchor tooltip to the exact mouse position; drawCustom applies a symmetric gap
              local anchorY = my
              if choice and (choice.name == '안틀러' or choice.id == '안틀러') then
                anchorY = my - 14
              end

              local items = {
                { label = 'HP',   cur = stats.hp0,      nxt = stats.hp },
                { label = 'ATK',  cur = stats.atk0,     nxt = stats.atk },
                { label = 'ASPD', cur = stats.curASPDd, nxt = stats.nxtASPDd },
                { label = 'DIST', cur = stats.dist0,    nxt = stats.dist },
              }
              if battlefield and battlefield.sandboxMode == true then
                table.insert(items, { label = 'PWR', cur = stats.curPWR, nxt = stats.nxtPWR })
              end

              hoverPreview = {
                title = stats.cname,
                iconSym = ru.sym,
                items = items,
                anchorX = mx,
                anchorY = anchorY,
              }
            end
          end
        end
      end
      love.graphics.pop() -- End punch scale pop
    end
    -- Defer hover preview tooltip drawing to main.lua AFTER classtitle.png overlay.
    -- This ensures the tooltip renders above the full-screen classtitle image.
    if ui then
      ui.classSelectHoverPreview = hoverPreview -- may be nil; main.lua will handle drawing order
    end
  end
end

M.drawLegendarySpriteEffects = drawLegendarySpriteEffects
M.getShaderTime = getShaderTime
M.getPhasedSweepTime = getPhasedSweepTime
M.getPrismFoilShader = getPrismFoilShader

_G.Render = M

return M
