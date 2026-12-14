local M = {}
M._cancelTriggered = false
M._convertTriggered = false
M._upgradeTriggered = false
M._upgradeSlot = nil
M._confirmTriggered = false
M._confirmSlot = nil
M._confirmAction = nil
M._changeTriggered = false
M._changeSlot = nil
local Const = require('src.data.constants')
local Layout = require('src.ui.layout')
local Assets = require('src.data.assets')
local RandomOption = require('src.data.randomoption')
local lang = require('src.data.language')
local FontResolver = require('src.data.font_resolver')
local SkillData = require('src.data.skill')
local CHINESE_FONT_PATH = 'src/data/font/Chinese/arkpixel10.ttf'
local CHINESE_FONT_SIZE = 10
local CHINESE_TTF_HINTING = 'normal'

local function isChineseLanguage()
  return (_G.currentGameLang or 'ko') == 'zh'
end

local function currentLanguage()
  return _G.currentGameLang or 'ko'
end

local function layoutFontFor(font)
  local getter = rawget(_G, 'getChineseLatinFallbackFont')
  if type(getter) == 'function' then
    local fallback = getter(font)
    if fallback then return fallback end
  end
  return font
end

local function measureTextWidth(font, text)
  if not font then return 0 end
  local mixedMeasure = rawget(_G, 'measureChineseMixedTextWidth')
  if type(mixedMeasure) == 'function' then
    local ok, w = pcall(mixedMeasure, tostring(text or ''), font)
    if ok and type(w) == 'number' then return w end
  end
  return font:getWidth(tostring(text or ''))
end

local function layoutFontHeight(font, fallbackHeight)
  local layoutFont = layoutFontFor(font)
  return (layoutFont and layoutFont:getHeight()) or (font and font:getHeight()) or fallbackHeight or 12
end

local function loadUiFont(path, size)
  if isChineseLanguage() then
    path = CHINESE_FONT_PATH
    size = size or CHINESE_FONT_SIZE
  end
  if type(path) ~= 'string' or path == '' or not love.filesystem.getInfo(path) then
    return nil
  end
  local ok, f
  if path:lower():match('%.ttf$') or path:lower():match('%.otf$') then
    ok, f = pcall(love.graphics.newFont, path, size or CHINESE_FONT_SIZE, CHINESE_TTF_HINTING)
  else
    ok, f = pcall(love.graphics.newFont, path)
  end
  if ok and f then
    f:setFilter('nearest', 'nearest')
    if isChineseLanguage() and _G.registerChineseShadowFont then
      _G.registerChineseShadowFont(f)
    end
    return f
  end
  return nil
end

local function loadExactUiFont(path, size)
  if type(path) ~= 'string' or path == '' or not love.filesystem.getInfo(path) then
    return nil
  end
  local ok, f
  local lower = tostring(path):lower()
  if lower:match('%.ttf$') or lower:match('%.otf$') then
    ok, f = pcall(love.graphics.newFont, path, size or CHINESE_FONT_SIZE, CHINESE_TTF_HINTING)
  else
    ok, f = pcall(love.graphics.newFont, path)
  end
  if ok and f then
    f:setFilter('nearest', 'nearest')
    return f
  end
  return nil
end

local function registerSLineTtfEffect(font, basePath, resolvedPath, langCode)
  if _G.maybeRegisterSLineTtfTextEffect then
    _G.maybeRegisterSLineTtfTextEffect(font, basePath, resolvedPath, langCode)
  end
  if isChineseLanguage() and _G.registerChineseLatinFallbackFont then
    local fallbackPath = _G.resolveChineseLatinFallbackPath and _G.resolveChineseLatinFallbackPath(basePath) or basePath
    _G.registerChineseLatinFallbackFont(font, loadExactUiFont(fallbackPath, CHINESE_FONT_SIZE))
  end
  return font
end

local function resolveUiFont(basePath)
  local langCode = currentLanguage()
  local path = isChineseLanguage() and CHINESE_FONT_PATH or FontResolver.resolve(basePath, langCode)
  if type(path) ~= 'string' or path == '' then
    path = basePath
  end
  return path, langCode
end

-- Outline Shader for Random Option Icons (Copied from render.lua to match style)
local _imgOutlineShader
local function getImageOutlineShader()
  if _imgOutlineShader then return _imgOutlineShader end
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
  _imgOutlineShader = love.graphics.newShader(code)
  return _imgOutlineShader
end

-- New Bloom/Glow Shader for Legendary Random Options
local _roGlowShader
local function getRoGlowShader()
  if _roGlowShader then return _roGlowShader end
  local code = [[
    extern vec4 glowColor;
    vec4 effect(vec4 color, Image texture, vec2 texture_coords, vec2 screen_coords) {
        vec2 uv = texture_coords - 0.5;
        vec2 d = abs(uv) - 0.22; // Slightly larger core
        float dist = length(max(d, 0.0)) + min(max(d.x, d.y), 0.0);
        // Sharper transition for "less blurry" look
        float alpha = 1.0 - smoothstep(0.0, 0.12, dist);
        alpha = pow(alpha, 1.2);
        return glowColor * alpha;
    }
  ]]
  _roGlowShader = love.graphics.newShader(code)
  return _roGlowShader
end

local _whitePixel
local function getWhitePixel()
  if _whitePixel then return _whitePixel end
  local imgData = love.image.newImageData(1, 1)
  imgData:setPixel(0, 0, 1, 1, 1, 1)
  _whitePixel = love.graphics.newImage(imgData)
  return _whitePixel
end

-- Spring animation state
local _spring = {
  x = nil,
  v = 0,
  lastTime = nil,
  lastUnit = nil,
  slotScales = { 1, 1, 1, 1, 1 },
  impactScales = { 0, 0, 0, 0, 0 }, -- Impact pop scale
  floatOffsets = { 0, 0, 0, 0, 0 }, -- Floating Y offset
  holdTimer = 0,
  blinkTimer = 0,
  blinkSlot = nil,
  blinkUnit = nil,
  -- Battlefield Preview State
  previewImprint = nil,
  lastPreviewImprint = nil, -- Keep reference for fade-out animation
  previewY = -100,
  previewAlpha = 0,
  previewTargetY = 0,
  previewScale = 1.0,
  cancelBtnScale = 1.0,
  convertBtnScale = 1.0,
  upgradeBtnScale = 1.0,
  confirmBtnScale = 1.0,
  changeBtnScale = 1.0,
  actionBtnScales = { 1, 1, 1, 1, 1 },
  cancelBtnPressed = false,
  convertBtnPressed = false,
  upgradeBtnPressed = false,
  confirmBtnPressed = false,
  changeBtnPressed = false,
  cancelBtnTimer = 0,
  convertBtnTimer = 0,
  upgradeBtnTimer = 0,
  confirmBtnTimer = 0,
  changeBtnTimer = 0,
  convertHovering = false,
  replaceHovering = false,
  replaceHoveringNext = false
}

local _specialFont = nil
local _specialFontKey = nil
local function getSpecialFont()
  local path, langCode = resolveUiFont('src/data/font/Galmuri9WS.fnt')
  local key = tostring(langCode) .. '|' .. tostring(path)
  if not _specialFont or _specialFontKey ~= key then
    local loaded = loadUiFont(path, isChineseLanguage() and CHINESE_FONT_SIZE or nil)
    if loaded then
      registerSLineTtfEffect(loaded, 'src/data/font/Galmuri9WS.fnt', path, langCode)
      _specialFont = loaded
      _specialFontKey = key
    elseif _specialFontKey ~= key then
      _specialFont = nil
      _specialFontKey = nil
    end
  end
  return _specialFont
end

local _advancedSlotShader = nil
local function getAdvancedSlotShader()
  if not _advancedSlotShader then
    local code = [[
      extern vec3 u_old1; extern vec3 u_new1;
      extern vec3 u_old2; extern vec3 u_new2;
      extern vec3 u_old3; extern vec3 u_new3;

      vec4 effect(vec4 color, Image texture, vec2 texture_coords, vec2 screen_coords) {
          vec4 texColor = Texel(texture, texture_coords);
          vec3 rgb = texColor.rgb;
          float tol = 0.05; // Increased tolerance for robust color matching
          if (distance(rgb, u_old1) < tol) {
              rgb = u_new1;
          } else if (distance(rgb, u_old2) < tol) {
              rgb = u_new2;
          } else if (distance(rgb, u_old3) < tol) {
              rgb = u_new3;
          }
          return vec4(rgb, texColor.a) * color;
      }
    ]]
    local ok, sh = pcall(love.graphics.newShader, code)
    if ok then
      _advancedSlotShader = sh
      -- #625565 > #6a8c72 (Slightly brighter, cleaner Sage)
      sh:send('u_old1', {98/255, 85/255, 101/255})
      sh:send('u_new1', {106/255, 140/255, 114/255})
      -- #2e222f > #2d3d31 (Clearer dark green)
      sh:send('u_old2', {46/255, 34/255, 47/255})
      sh:send('u_new2', {45/255, 61/255, 49/255})
      -- #3e3546 > #425c49 (Balanced Forest Green)
      sh:send('u_old3', {62/255, 53/255, 70/255})
      sh:send('u_new3', {66/255, 92/255, 73/255})
    end
  end
  return _advancedSlotShader
end

local _rareSlotShader = nil
local function getRareSlotShader()
  if not _rareSlotShader then
    local code = [[
      extern vec3 u_old1; extern vec3 u_new1;
      extern vec3 u_old2; extern vec3 u_new2;
      extern vec3 u_old3; extern vec3 u_new3;

      vec4 effect(vec4 color, Image texture, vec2 texture_coords, vec2 screen_coords) {
          vec4 texColor = Texel(texture, texture_coords);
          vec3 rgb = texColor.rgb;
          float tol = 0.05; // Increased tolerance for robust color matching
          if (distance(rgb, u_old1) < tol) {
              rgb = u_new1;
          } else if (distance(rgb, u_old2) < tol) {
              rgb = u_new2;
          } else if (distance(rgb, u_old3) < tol) {
              rgb = u_new3;
          }
          return vec4(rgb, texColor.a) * color;
      }
    ]]
    local ok, sh = pcall(love.graphics.newShader, code)
    if ok then
      _rareSlotShader = sh
      -- Based on #3e3546 base, shifting towards deep cohesive blue/steel
      -- Main panel color: #3e3546 (62, 53, 70)
      
      -- Old Highlight: #625565 -> New Steel Blue: #5c7492
      sh:send('u_old1', {98/255, 85/255, 101/255})
      sh:send('u_new1', {92/255, 116/255, 146/255})
      -- Old Dark: #2e222f -> New Deep Navy: #232d3d
      sh:send('u_old2', {46/255, 34/255, 47/255})
      sh:send('u_new2', {35/255, 45/255, 61/255})
      -- Old Mid: #3e3546 -> New Balanced Blue: #354b6b
      sh:send('u_old3', {62/255, 53/255, 70/255})
      sh:send('u_new3', {53/255, 75/255, 107/255})
    end
  end
  return _rareSlotShader
end

local _legendarySlotShader = nil
local function getLegendarySlotShader()
  if not _legendarySlotShader then
    local code = [[
      extern vec3 u_old1; extern vec3 u_new1;
      extern vec3 u_old2; extern vec3 u_new2;
      extern vec3 u_old3; extern vec3 u_new3;

      vec4 effect(vec4 color, Image texture, vec2 texture_coords, vec2 screen_coords) {
          vec4 texColor = Texel(texture, texture_coords);
          vec3 rgb = texColor.rgb;
          float tol = 0.05;
          if (distance(rgb, u_old1) < tol) {
              rgb = u_new1;
          } else if (distance(rgb, u_old2) < tol) {
              rgb = u_new2;
          } else if (distance(rgb, u_old3) < tol) {
              rgb = u_new3;
          }
          return vec4(rgb, texColor.a) * color;
      }
    ]]
    local ok, sh = pcall(love.graphics.newShader, code)
    if ok then
      _legendarySlotShader = sh
      -- Old Highlight: #625565 -> Muted Antique Gold
      sh:send('u_old1', {98/255, 85/255, 101/255})
      sh:send('u_new1', {160/255, 135/255, 90/255})
      -- Old Dark: #2e222f -> Deep Bronze
      sh:send('u_old2', {46/255, 34/255, 47/255})
      sh:send('u_new2', {55/255, 42/255, 30/255})
      -- Old Mid: #3e3546 -> Burnished Gold
      sh:send('u_old3', {62/255, 53/255, 70/255})
      sh:send('u_new3', {110/255, 85/255, 50/255})
    end
  end
  return _legendarySlotShader
end

local _prismSlotShader = nil
local function getPrismSlotShader()
  if not _prismSlotShader then
    -- Exact implementation of getPrismFoilShader, but tailored for Slot Background mask
    local code = [[
      extern number u_time;
      extern vec3   u_uiBase;   // #3e3546
      extern vec2   u_dir;      
      extern number u_cycle;    
      extern number u_scale;    
      extern number u_grainScale;
      extern number u_grainAmp;
      extern number u_filmFreq;
      extern number u_filmAmp;
      extern number u_specular;
      extern number u_fresnelPow;
      extern number u_colorGain;
      extern number u_saturation;
      extern number u_mixBP;

      vec3 palette(float x, vec3 a, vec3 b, vec3 c, vec3 d){
        return a + b * cos(6.28318 * (c * x + d));
      }
      float hash(vec2 p){
        return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
      }
      vec4 effect(vec4 color, Image tex, vec2 tc, vec2 sc){
        vec4 base = Texel(tex, tc); // The slot background image
        if (base.a <= 0.001) return vec4(0.0);
        
        vec2 dir = normalize(u_dir);
        vec2 ortho = vec2(-dir.y, dir.x); 
        
        float u = dot(tc, dir) * u_scale + (u_time / max(u_cycle, 0.001));
        float v = dot(tc, ortho) * u_scale;
        
        // Use grain uniforms as requested to match the tooltip filter perfectly
        float grainLine = abs(sin(dot(tc, ortho) * u_grainScale));
        float grainNoise = hash(tc * 97.0);
        float grain = mix(grainLine, grainNoise, 0.25);
        
        float film = u_filmAmp * (0.5 + 0.5 * sin(6.28318 * (u * u_filmFreq + grainNoise * 0.15)));
        float x = u + film;
        
        // Rainbow palettes matching the tooltip specifically (Substantially increased brightness)
        vec3 colBP = palette(x, vec3(0.75, 0.70, 0.78), vec3(0.25, 0.20, 0.28), vec3(1.00, 1.00, 1.00), vec3(0.10, 0.43, 0.78));
        vec3 colWide = palette(u, vec3(0.72), vec3(0.12), vec3(1.0), vec3(0.00, 0.33, 0.66));
        vec3 foil = mix(colWide, colBP, clamp(u_mixBP, 0.0, 1.0));
        
        float band = 0.5 + 0.5 * sin(6.28318 * (u * 0.05 + v * 0.03));
        float fres = pow(0.5 + 0.5 * sin(6.28318 * v * 0.10), max(1.0, u_fresnelPow));
        float spec = u_specular * band * (0.2 + 0.8 * fres) * 0.15;
        
        // Apply grain multiplier like in tooltip foil
        float grainMul = 1.0 + u_grainAmp * (grain * 0.15 - 0.03);
        vec3 outRGB = foil * grainMul + spec;
        
        // Harmonize with UI Base (#3e3546) - Reduced UI base weight to let rainbow shine through much more
        outRGB = mix(u_uiBase, outRGB, 0.82);
        
        // Saturation & Gain
        float Y = dot(outRGB, vec3(0.2126, 0.7152, 0.0722));
        outRGB = mix(vec3(Y), outRGB, max(0.0, u_saturation));
        
        // Apply to base slot lighting with massive gain multiplier to prevent "darkening" the slot
        float luma = dot(base.rgb, vec3(0.299, 0.587, 0.114));
        outRGB *= (luma * u_colorGain * 1.5);
        
        return vec4(outRGB, base.a) * color;
      }
    ]]
    local ok, sh = pcall(love.graphics.newShader, code)
    if ok then
      _prismSlotShader = sh
    end
  end
  return _prismSlotShader
end

local _convertBtnShader = nil
local function getConvertBtnShader()
  if not _convertBtnShader then
    local code = [[
      extern vec3 u_old1; extern vec3 u_new1;
      extern vec3 u_old2; extern vec3 u_new2;

      vec4 effect(vec4 color, Image texture, vec2 texture_coords, vec2 screen_coords) {
          vec4 texColor = Texel(texture, texture_coords);
          vec3 rgb = texColor.rgb;
          float tol = 0.05;
          if (distance(rgb, u_old1) < tol) {
              rgb = u_new1;
          } else if (distance(rgb, u_old2) < tol) {
              rgb = u_new2;
          }
          return vec4(rgb, texColor.a) * color;
      }
    ]]
    local ok, sh = pcall(love.graphics.newShader, code)
    if ok then
      _convertBtnShader = sh
      -- #8a5a6a > #6e8a6f
      sh:send('u_old1', {138/255, 90/255, 106/255})
      sh:send('u_new1', {110/255, 138/255, 111/255})
      -- #4f343d > #3e5a3f
      sh:send('u_old2', {79/255, 52/255, 61/255})
      sh:send('u_new2', {62/255, 90/255, 63/255})
    end
  end
  return _convertBtnShader
end

local function clamp01(x)
  if x < 0 then return 0 end
  if x > 1 then return 1 end
  return x
end

local function getRomanNumeral(level)
  local numerals = { "I", "II", "III", "IV", "V" }
  return numerals[tonumber(level) or 1] or tostring(level)
end

-- Snap to pixel grid to avoid sub-pixel jitter between panel/background and contents.
local function px(v)
  return math.floor((v or 0) + 0.5)
end

local function trimToWidth(font, text, maxW)
  if not font or not text then return text end
  if maxW <= 0 then return '' end
  if measureTextWidth(font, text) <= maxW then return text end
  local t = text
  while #t > 0 and measureTextWidth(font, t .. '…') > maxW do
    t = string.sub(t, 1, #t - 1)
  end
  if #t == 0 then return '' end
  return t .. '…'
end

local function drawWrappedText(font, text, x, y, w, lineH, maxLines)
  if not font then
    love.graphics.printf(text or '', x, y, w, 'left')
    return
  end
  local s = tostring(text or '')
  if s == '' or w <= 0 then return end
  local _, lines = font:getWrap(s, w)
  if not lines or #lines == 0 then return end
  local n = #lines
  if maxLines and maxLines > 0 then
    n = math.min(n, maxLines)
  end
  for i = 1, n do
    local ln = lines[i]
    if i == n and maxLines and #lines > n then
      ln = trimToWidth(font, ln, w)
    end
    love.graphics.print(ln, x, y + (i - 1) * lineH)
  end
end

local function maxLineCountForHeight(h, lineH)
  if not h or not lineH or lineH <= 0 then return 1 end
  return math.max(1, math.floor(h / lineH))
end

local function wrappedLineCount(font, text, w)
  if not text then return 1 end
  if not font or not font.getWrap then return 1 end
  if not w or w <= 0 then return 1 end
  local _, lines = font:getWrap(tostring(text), w)
  if not lines or #lines == 0 then return 1 end
  return #lines
end

local function getUnitDisplayName(unit)
  if not unit then return lang.getText('unit.name.유닛', _G.currentGameLang or 'ko') end
  -- Match tooltip naming priority:
  -- displayName = subclassName or name or classNameBy(sym, rank)
  local symForName = unit.sym or (unit.role == 'archer' and 'A') or (unit.role == 'spear' and 'S') or 'W'
  local rank = unit.rank or unit.star or 1
  local cgl = _G.currentGameLang or 'ko'
  local baseName = nil
  if type(_G.classNameBy) == 'function' then
    local ok, v = pcall(_G.classNameBy, symForName, rank)
    if ok then baseName = v end
  end
  if unit.subclassName then return lang.translateUnitName(tostring(unit.subclassName), cgl) end
  if unit.name then return lang.translateUnitName(tostring(unit.name), cgl) end
  if baseName then return lang.translateUnitName(tostring(baseName), cgl) end
  if unit.subclass then return lang.translateUnitName(tostring(unit.subclass), cgl) end
  return tostring(symForName)
end

local function getUnitRoleIcon(unit)
  if not unit then return '⚔' end
  -- Match tooltip icon mapping (see tooltip.lua infoFromSymbol / infoFromAlly)
  local sym = unit.sym
  if unit.role == 'archer' or sym == 'A' then return '🏹' end
  if unit.role == 'spear' or sym == 'S' then return '🔱' end
  if sym == 'M' then return '✨' end
  if sym == 'H' then return '🐎' end
  if sym == 'D' then return '🗡' end
  return '⚔'
end

local function getUnitTitleText(unit)
  local name = getUnitDisplayName(unit)
  local icon = getUnitRoleIcon(unit)
  -- User requested the tooltip icon shown BEFORE the unit name.
  return tostring(icon) .. ' ' .. tostring(name)
end

local function normalizeRarityKey(key)
  if not key then return 'normal' end
  local k = tostring(key):lower()
  if k == 'normal' or k == 'common' then return 'normal' end
  if k == 'advanced' then return 'advanced' end
  if k == 'rare' or k == 'r' then return 'rare' end
  if k == 'legendary' or k == 'legend' or k == 'l' then return 'legendary' end
  if k == 'prism' or k == 'p' then return 'prism' end
  return 'normal'
end

local function getImprintFromUnit(unit)
  if not unit then return nil end
  -- Hardcoded logic matching battlefield.lua (signature imprint by symbol)
  local defs = Const.imprint and Const.imprint.definitions
  if not defs then return nil end
  local def = nil
  local grade = normalizeRarityKey(unit.grade)
  
  if unit.sym == 'W' then
    if grade == 'prism' then
      def = defs.majesty
    elseif grade == 'legendary' then
      def = defs.earthquake
    elseif grade == 'rare' then
      def = defs.self_destruct
    elseif grade == 'advanced' then
      def = defs.bash
    else
      def = defs.brace
    end
  elseif unit.sym == 'S' then
    if grade == 'prism' then
      def = defs.undying_soul
    elseif grade == 'legendary' then
      def = defs.panther_fury
    elseif grade == 'rare' then
      def = defs.fear
    elseif grade == 'advanced' then
      def = defs.knockback
    else
      def = defs.pierce
    end
  elseif unit.sym == 'A' then
    if grade == 'prism' then
      def = defs.timeless
    elseif grade == 'legendary' then
      def = defs.annihilation
    elseif grade == 'rare' then
      def = defs.chain
    elseif grade == 'advanced' then
      def = defs.blind
    else
      def = defs.volley
    end
  elseif unit.sym == 'M' then
    if grade == 'prism' then
      def = defs.colossus_descent
    elseif grade == 'legendary' then
      def = defs.meteor
    elseif grade == 'rare' then
      def = defs.chill
    elseif grade == 'advanced' then
      def = defs.poison
    else
      def = defs.transfer
    end
  elseif unit.sym == 'H' then
    if grade == 'prism' then
      def = defs.ruin
    elseif grade == 'legendary' then
      def = defs.revival
    elseif grade == 'rare' then
      def = defs.enlarge
    elseif grade == 'advanced' then
      def = defs.block
    else
      def = defs.overdrive
    end
  elseif unit.sym == 'D' then
    if grade == 'prism' then
      def = defs.overlord
    elseif grade == 'legendary' then
      def = defs.shadow_clone
    elseif grade == 'rare' then
      def = defs.execute
    elseif grade == 'advanced' then
      def = defs.lifesteal
    else
      def = defs.relentless
    end
  else def = nil end
  if not def then return nil end

  local rarity = grade
  if unit.jackpot5th == true then rarity = 'prism' end
  local inst = {}
  for k, v in pairs(def) do inst[k] = v end
  inst.rarity = rarity
  return inst
end

local function hydrateImprint(imp)
  if not imp or not imp.id then return imp end
  -- If it already has the main descriptive fields, skip lookup
  if imp.name and imp.desc and imp.shortDesc and imp.icon then return imp end
  
  local defs = Const.imprint and Const.imprint.definitions
  local def = defs and defs[imp.id]
  if not def then return imp end
  
  imp.name = imp.name or def.name
  imp.icon = imp.icon or def.icon
  imp.maxLevel = imp.maxLevel or def.maxLevel or 5
  
  local lv = tonumber(imp.level) or 1
  local lvDef = def.levels and def.levels[lv]
  
  if not imp.desc then
    imp.desc = (lvDef and lvDef.desc) or def.desc
  end
  if not imp.shortDesc then
    imp.shortDesc = (lvDef and lvDef.shortDesc) or def.shortDesc
  end
  
  -- Fallback to level 1 if current level def is missing
  if not imp.desc and def.levels and def.levels[1] then
    imp.desc = def.levels[1].desc
  end
  if not imp.shortDesc and def.levels and def.levels[1] then
    imp.shortDesc = def.levels[1].shortDesc
  end
  
  return imp
end

local function cloneTable(t)
  if not t then return nil end
  local o = {}
  for k, v in pairs(t) do o[k] = v end
  return o
end

local function getBackgroundImage(self)
  if not self._bgImage then
    local path = 'src/sprites/background/mainbackground/Imprintbackground.png'
    local ok, img = pcall(love.graphics.newImage, path)
    if ok and img then
      img:setFilter('nearest', 'nearest')
      self._bgImage = img
      -- Cache the non-transparent bounds. The source is a full-screen canvas,
      -- while the visible imprint panel occupies only its left-side pixels.
      local okData, data = pcall(love.image.newImageData, path)
      if okData and data then
        local iw, ih = data:getDimensions()
        local minX, minY, maxX, maxY = iw, ih, -1, -1
        for py = 0, ih - 1 do
          for px = 0, iw - 1 do
            local _, _, _, a = data:getPixel(px, py)
            if a > 0 then
              if px < minX then minX = px end
              if py < minY then minY = py end
              if px > maxX then maxX = px end
              if py > maxY then maxY = py end
            end
          end
        end
        if maxX >= minX and maxY >= minY then
          self._bgVisibleBounds = { x = minX, y = minY, w = maxX - minX + 1, h = maxY - minY + 1 }
        end
      end
    end
  end
  return self._bgImage
end

local function getIconImage(self, icon)
  if not icon then return nil end
  if type(icon) == 'userdata' then return icon end
  if type(icon) ~= 'string' then return nil end
  if not self._iconCache then self._iconCache = {} end
  if not self._iconCache[icon] then
    local ok, img = pcall(love.graphics.newImage, icon)
    if ok and img then
      -- Match main menu / upgrade scene style: crisp, non-blurry rendering.
      -- (Those UI sprites are authored to look good with nearest sampling.)
      img:setFilter('nearest', 'nearest')
      self._iconCache[icon] = img
    end
  end
  return self._iconCache[icon]
end

local function getIconImageData(self, icon)
  if not icon then return nil end
  if type(icon) ~= 'string' then return nil end
  if not self._iconDataCache then self._iconDataCache = {} end
  if not self._iconDataCache[icon] then
    local ok, data = pcall(love.image.newImageData, icon)
    if ok and data then
      self._iconDataCache[icon] = data
    end
  end
  return self._iconDataCache[icon]
end

local function getIconAlphaBounds(self, path)
  if not path or type(path) ~= 'string' then return nil end
  if not self._iconBounds then self._iconBounds = {} end
  if self._iconBounds[path] ~= nil then
    return self._iconBounds[path] or nil
  end
  if not (love and love.image and love.image.newImageData) then
    self._iconBounds[path] = false
    return nil
  end
  local ok, data = pcall(love.image.newImageData, path)
  if not ok or not data then
    self._iconBounds[path] = false
    return nil
  end
  local iw, ih = data:getDimensions()
  local minX, minY = iw, ih
  local maxX, maxY = -1, -1
  for y = 0, ih - 1 do
    for x = 0, iw - 1 do
      local _, _, _, a = data:getPixel(x, y)
      -- Ignore invisible or very faint pixels to prevent "empty space" gaps inside the border
      if a and a > 0.05 then
        if x < minX then minX = x end
        if y < minY then minY = y end
        if x > maxX then maxX = x end
        if y > maxY then maxY = y end
      end
    end
  end
  if maxX >= minX and maxY >= minY then
    self._iconBounds[path] = { minX = minX, minY = minY, maxX = maxX, maxY = maxY }
  else
    self._iconBounds[path] = false
  end
  return self._iconBounds[path] or nil
end

function M.getShortIconImage(self, id)
  if not id then return nil end
  if not self._shortIconCache then self._shortIconCache = {} end
  if self._shortIconCache[id] then return self._shortIconCache[id] end
  
  local path = nil
  if id == 'fortify' then
    path = 'src/sprites/icons/imprinticons/shortsicons/shield.png'
  elseif id == 'pierce' then
    path = 'src/sprites/icons/imprinticons/shortsicons/multihit.png'
  elseif id == 'volley' then
    path = 'src/sprites/icons/imprinticons/shortsicons/swordplus.png'
  elseif id == 'brace' then
    path = 'src/sprites/icons/imprinticons/shortsicons/swordupgrade.png'
  elseif id == 'relentless' then
    path = 'src/sprites/icons/imprinticons/shortsicons/mad.png'
  elseif id == 'transfer' then
    path = 'src/sprites/icons/imprinticons/shortsicons/diffusion.png'
  elseif id == 'overdrive' then
    path = 'src/sprites/icons/imprinticons/shortsicons/hit.png'
  elseif id == 'bash' then
    path = 'src/sprites/icons/imprinticons/shortsicons/dizzy.png'
  elseif id == 'knockback' then
    path = 'src/sprites/icons/imprinticons/shortsicons/fist.png'
  elseif id == 'blind' then
    path = 'src/sprites/icons/imprinticons/shortsicons/blindx.png'
  elseif id == 'poison' then
    path = 'src/sprites/icons/imprinticons/shortsicons/poison.png'
  elseif id == 'block' then
    path = 'src/sprites/icons/imprinticons/shortsicons/blockshield.png'
  elseif id == 'lifesteal' then
    path = 'src/sprites/icons/imprinticons/shortsicons/teeth.png'
  elseif id == 'self_destruct' then
    path = 'src/sprites/icons/imprinticons/shortsicons/explosion.png'
  elseif id == 'earthquake' then
    path = 'src/sprites/icons/imprinticons/shortsicons/earthquake.png'
  elseif id == 'fear' then
    path = 'src/sprites/icons/imprinticons/shortsicons/fireskeleton.png'
  elseif id == 'chain' then
    path = 'src/sprites/icons/imprinticons/shortsicons/multihit.png'
  elseif id == 'chill' then
    path = 'src/sprites/icons/imprinticons/shortsicons/ice.png'
  elseif id == 'enlarge' then
    path = 'src/sprites/icons/imprinticons/shortsicons/enlarge.png'
  elseif id == 'execute' then
    path = 'src/sprites/icons/imprinticons/shortsicons/execute.png'
  elseif id == 'annihilation' then
    path = 'src/sprites/icons/imprinticons/shortsicons/fire.png'
  elseif id == 'meteor' then
    path = 'src/sprites/icons/imprinticons/shortsicons/meteor.png'
  elseif id == 'shadow_clone' then
    path = 'src/sprites/icons/imprinticons/shortsicons/shadowclone.png'
  elseif id == 'panther_fury' then
    path = 'src/sprites/icons/imprinticons/shortsicons/pantherscratch.png'
  elseif id == 'revival' then
    path = 'src/sprites/icons/imprinticons/shortsicons/cross.png'
  elseif id == 'majesty' then
    path = 'src/sprites/icons/imprinticons/shortsicons/angry.png'
  elseif id == 'ruin' then
    path = 'src/sprites/icons/imprinticons/shortsicons/eye.png'
  elseif id == 'colossus_descent' then
    path = 'src/sprites/icons/imprinticons/shortsicons/golem.png'
  elseif id == 'overlord' then
    path = 'src/sprites/icons/imprinticons/shortsicons/fear.png'
  elseif id == 'undying_soul' then
    path = 'src/sprites/icons/imprinticons/shortsicons/holy.png'
  elseif id == 'timeless' then
    path = 'src/sprites/icons/imprinticons/shortsicons/hourglass.png'
  elseif id == 'amplify' then
    path = 'src/sprites/icons/imprinticons/shortsicons/skillsizeupgrade.png'
  end
  
  if path then
    local ok, img = pcall(love.graphics.newImage, path)
    if ok and img then
      img:setFilter('nearest', 'nearest')
      self._shortIconCache[id] = img
      return img
    end
  end
  return nil
end

local function drawIcon(self, icon, x, y, size, alpha)
  love.graphics.setColor(0, 0, 0, 0.5 * (alpha or 1))
  love.graphics.rectangle('fill', x, y, size, size)

  local img = getIconImage(self, icon)
  if not img then return end
  love.graphics.setColor(1, 1, 1, 1 * (alpha or 1))
  local iw, ih = img:getDimensions()
  if iw <= 0 or ih <= 0 then return end
  -- Preserve aspect ratio and avoid blurry resampling:
  -- use integer scaling when upscaling; allow fractional only when downscaling.
  local fit = math.min(size / iw, size / ih)
  local s
  if fit >= 1 then
    s = math.max(1, math.floor(fit))
  else
    s = fit
  end
  local dw = iw * s
  local dh = ih * s
  local dx = math.floor((x + (size - dw) * 0.5) + 0.5)
  local dy = math.floor((y + (size - dh) * 0.5) + 0.5)
  love.graphics.draw(img, dx, dy, 0, s, s)
end

-- Shader for icons: preserve texture alpha, but use the incoming draw color for RGB.
local ICON_WHITE_SHADER = nil
local function getIconWhiteShader()
  if ICON_WHITE_SHADER then return ICON_WHITE_SHADER end
  local ok, sh = pcall(love.graphics.newShader, [[
    vec4 effect(vec4 color, Image texture, vec2 texture_coords, vec2 screen_coords){
      vec4 t = Texel(texture, texture_coords);
      return vec4(color.rgb, t.a * color.a);
    }
  ]])
  if ok then ICON_WHITE_SHADER = sh end
  return ICON_WHITE_SHADER
end

-- Prismatic foil (iridescent) shader for tooltip icons
local _prismFoilShader
local function getPrismFoilShader()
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
    extern vec4   u_frameUV;  // {minU, minV, sizeU, sizeV}; for full images use {0,0,1,1}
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
      // Apply saturation boost and color gain (icon-sized legibility)
      float Y = dot(outRGB, vec3(0.2126, 0.7152, 0.0722));
      outRGB = mix(vec3(Y), outRGB, max(0.0, u_saturation));
      outRGB *= max(0.0, u_colorGain);
      return vec4(outRGB, alpha);
    }
  ]]
  _prismFoilShader = love.graphics.newShader(code)
  return _prismFoilShader
end

-- Prism foil shader variant for TEXT masks
local _prismFoilTextShader
local function getPrismFoilTextShader()
  if _prismFoilTextShader then return _prismFoilTextShader end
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
    extern vec4   u_frameUV;  // {minU, minV, sizeU, sizeV}; for full images use {0,0,1,1}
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
      // IMPORTANT: treat input as an ALPHA MASK (text canvas). Only alpha matters.
      float maskA = Texel(tex, tc).a;
      if (maskA <= 0.001) return vec4(0.0);
      float alpha = clamp(u_alpha, 0.0, 1.0) * maskA;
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
      // Premultiply to guarantee no color outside the mask.
      return vec4(outRGB * alpha, alpha);
    }
  ]]
  _prismFoilTextShader = love.graphics.newShader(code)
  return _prismFoilTextShader
end

local _nameFont = nil
local _nameFontKey = nil
local function getNameFont()
  local path, langCode = resolveUiFont('src/data/font/Galmuri9WS.fnt')
  local key = tostring(langCode) .. '|' .. tostring(path)
  if not _nameFont or _nameFontKey ~= key then
    local loaded = loadUiFont(path, isChineseLanguage() and CHINESE_FONT_SIZE or nil)
    if loaded then
      registerSLineTtfEffect(loaded, 'src/data/font/Galmuri9WS.fnt', path, langCode)
      _nameFont = loaded
      _nameFontKey = key
    elseif _nameFontKey ~= key then
      _nameFont = nil
      _nameFontKey = nil
    end
  end
  return _nameFont
end

M.getNameFont = getNameFont

function M.reloadLanguageFonts()
  _specialFont = nil
  _specialFontKey = nil
  _nameFont = nil
  _nameFontKey = nil
end

local function getUnitGradeColor(unit)
  if not unit then return {1,1,1,1} end
  local grade = unit.grade or 'normal'
  if grade == 'advanced' then return {0.6, 0.85, 0.65, 1} end
  if grade == 'rare' then return {0.6, 0.75, 1.0, 1} end
  if grade == 'legendary' then return {0.99, 0.80, 0.22, 1} end
  return {1,1,1,1}
end

-- Last-frame hit regions for interactive UI (replacement controls)
M._hit = M._hit or { active = false }

-- Hit regions for the paused imprint selection modal
M._modalHit = M._modalHit or { active = false }

-- Hit region for the HUD 'new imprint' tab (optional cancel button)
M._hudHit = M._hudHit or { active = false }

-- Draw a compact "new imprint" tab near the battlefield HUD/top area.
-- Used for hover preview (before drop) and for the paused selection modal.
function M.drawHudTab(ui, imprintDef, opts)
  if not (ui and imprintDef) then return end
  opts = opts or {}
  local s = ui.scale or 1
  local font = ui.font
  if font then love.graphics.setFont(font) end

  local L = Layout.compute(ui)
  local W = (ui.virtual and ui.virtual.W) or (L and L.screen and L.screen.W) or 1280
  local H = (ui.virtual and ui.virtual.H) or (L and L.screen and L.screen.H) or 720

  local tabW = math.floor(200 * s + 0.5)
  local baseTabH = math.floor(56 * s + 0.5)
  local gap = math.floor(4 * s + 0.5)

  -- Content metrics (used to auto-size height so description is never clipped)
  local padX = math.floor(6 * s + 0.5)
  local padTop = math.floor(4 * s + 0.5)
  local padBot = math.floor(4 * s + 0.5)
  local iconSize = math.floor(22 * s + 0.5)
  if iconSize < 12 then iconSize = 12 end
  local fontH = layoutFontHeight(font, math.floor(12 * s + 0.5))
  local nameLineH = math.max(1, fontH)
  local nameDescGap = math.max(1, math.floor(7 * s + 0.5))
  local descLineH = math.max(1, fontH + math.max(1, math.floor(5 * s + 0.5)))
  local tw = tabW - (padX * 3) - iconSize
  if tw < 10 then tw = 10 end
  local descLines = wrappedLineCount(font, imprintDef.desc or '', tw)
  local neededH = padTop + nameLineH + nameDescGap + (descLines * descLineH) + padBot
  -- Ensure the icon always fits comfortably even if desc is empty
  local minIconH = math.floor((iconSize + padTop + padBot) + 0.5)
  local tabH = math.max(baseTabH, neededH, minIconH)

  local x, y
  if L and L.right then
    x = math.floor((L.right.x + (L.right.w - tabW) * 0.5) + 0.5)
    y = math.floor((L.right.y - tabH - gap) + 0.5)
  else
    x = math.floor((W - tabW) / 2 + 0.5)
    y = math.floor(2 * s + 0.5)
  end

  local margin = ui.margin or 0
  if x < margin then x = margin end
  if x + tabW > W - margin then x = (W - margin) - tabW end
  if y < margin then y = margin end
  if y + tabH > H - margin then y = (H - margin) - tabH end

  love.graphics.setColor(0.10, 0.10, 0.10, 0.92)
  love.graphics.rectangle('fill', x, y, tabW, tabH)
  love.graphics.setColor(0.45, 0.45, 0.45, 1)
  love.graphics.rectangle('line', x + 0.5, y + 0.5, tabW - 1, tabH - 1)

  local ix = x + padX
  local iy = y + math.floor((tabH - iconSize) / 2 + 0.5)
  drawIcon(M, imprintDef.icon, ix, iy, iconSize, 1)

  local tx = ix + iconSize + padX
  local tw2 = (x + tabW) - tx - padX
  if tw2 < 10 then tw2 = 10 end
  local ty = y + padTop

  love.graphics.setColor(0.65, 1.0, 0.65, 1)
  love.graphics.print(lang.getImprintName(imprintDef.id, imprintDef.name or 'New Imprint', _G.currentGameLang or 'ko'), tx, ty)
  love.graphics.setColor(0.9, 0.9, 0.9, 1)
  local descY = ty + nameLineH + nameDescGap
  drawWrappedText(font, lang.getImprintDesc(imprintDef.id, imprintDef.level, imprintDef.desc or '', _G.currentGameLang or 'ko'), tx, descY, tw2, descLineH, nil)
  love.graphics.setColor(1, 1, 1, 1)

  -- Optional cancel button (used during paused absorb modal)
  if opts.showCancel then
    local btnH = math.floor(26 * s + 0.5)
    local btnGap = math.floor(6 * s + 0.5)
    local bx = x
    local by = y + tabH + btnGap
    local bw = tabW
    local label = opts.cancelLabel or lang.getText('imprint_absorb_cancel', _G.currentGameLang or 'ko')

    if by + btnH <= H - margin then
      love.graphics.setColor(0.12, 0.12, 0.12, 0.94)
      love.graphics.rectangle('fill', bx, by, bw, btnH)
      love.graphics.setColor(0.55, 0.55, 0.55, 1)
      love.graphics.rectangle('line', bx + 0.5, by + 0.5, bw - 1, btnH - 1)

      local lw = measureTextWidth(font, label)
      local lh = layoutFontHeight(font, math.floor(12 * s + 0.5))
      local tx2 = bx + math.floor((bw - lw) * 0.5 + 0.5)
      local ty2 = by + math.floor((btnH - lh) * 0.5 + 0.5)
      love.graphics.setColor(0.95, 0.95, 0.95, 1)
      love.graphics.print(label, tx2, ty2)
      love.graphics.setColor(1, 1, 1, 1)

      M._hudHit = {
        active = true,
        cancelBtn = { x = bx, y = by, w = bw, h = btnH, kind = 'cancel' }
      }
    else
      M._hudHit = { active = false }
    end
  else
    M._hudHit = { active = false }
  end
end

function M.hudHitTest(mx, my)
  local h = M._hudHit
  if not (h and h.active) then return nil end
  local r = h.cancelBtn
  if r and mx >= r.x and mx <= (r.x + r.w) and my >= r.y and my <= (r.y + r.h) then
    return { kind = 'cancel' }
  end
  return nil
end

function M.triggerCancel()
  _spring.cancelBtnPressed = true
  _spring.cancelBtnTimer = 0.15 -- Duration of the pressed animation
  M._cancelTriggered = false
end

function M.triggerConvert()
  _spring.convertBtnPressed = true
  _spring.convertBtnTimer = 0.15
  M._convertTriggered = false
end

function M.triggerUpgrade(slot)
  _spring.upgradeBtnPressed = true
  _spring.upgradeBtnTimer = 0.15
  M._upgradeSlot = slot
  M._upgradeTriggered = false
end

function M.triggerConfirm(slot, action)
  _spring.confirmBtnPressed = true
  _spring.confirmBtnTimer = 0.15
  M._confirmSlot = slot
  M._confirmAction = action
  M._confirmTriggered = false
end

function M.triggerChange(slot)
  _spring.changeBtnPressed = true
  _spring.changeBtnTimer = 0.15
  M._changeSlot = slot
  M._changeTriggered = false
end

local function pointInRect(px0, py0, r)
  return r and px0 >= r.x and px0 <= (r.x + r.w) and py0 >= r.y and py0 <= (r.y + r.h)
end

function M.hitTest(mx, my)
  local h = M._hit
  if not (h and h.active) then return nil end
  if h.slots then
    for _, r in ipairs(h.slots) do
      if pointInRect(mx, my, r) then
        return { kind = 'slot', slot = r.slot }
      end
    end
  end
  if pointInRect(mx, my, h.replaceBtn) then return { kind = 'mode', mode = 'replace' } end
  if pointInRect(mx, my, h.keepBtn) then return { kind = 'mode', mode = 'keep' } end
  return nil
end

function M.modalHitTest(mx, my)
  local h = M._modalHit
  if not (h and h.active) then return nil end

  if h.buttons then
    for _, r in ipairs(h.buttons) do
      if pointInRect(mx, my, r) then
        return { kind = r.kind, slot = r.slot }
      end
    end
  end

  if h.arrows then
    for _, r in ipairs(h.arrows) do
      if pointInRect(mx, my, r) then
        return { kind = 'arrow', slot = r.slot }
      end
    end
  end
  return nil
end

function M.absorbLvHitTest(mx, my)
  local r = M._absorbLvRect
  if not r then return false end
  if mx >= r.x and mx <= (r.x + r.w) and my >= r.y and my <= (r.y + r.h) then
    return true
  end
  return false
end

function M.getAbsorbLvStats(unit)
  -- Level 1 is baseline (0% bonus). Use effective level = max(0, level-1).
  local rawLv = math.max(1, math.floor(tonumber(unit and unit.absorbLV or 1) or 1))
  local lv = math.max(0, rawLv - 1)
  return {
    atk = 1.0 * lv,
    aspd = 0.5 * lv,
    hp = 1.5 * lv
  }
end

function M.getAbsorbLvHoverText(unit)
  local s = M.getAbsorbLvStats(unit)
  return string.format(lang.getText('imprint_absorb_stat_fmt', _G.currentGameLang or 'ko'), s.atk, s.aspd, s.hp)
end

function M.drawModal(ui, modal)
  if not (ui and modal and modal.active and modal.absorber and modal.pending) then
    M._modalHit = { active = false }
    return
  end

  local s = ui.scale or 1
  local font = ui.font
  if font then love.graphics.setFont(font) end
  local L = Layout.compute(ui)
  local W = (ui.virtual and ui.virtual.W) or (L and L.screen and L.screen.W) or 1280
  local H = (ui.virtual and ui.virtual.H) or (L and L.screen and L.screen.H) or 720

  local modalW = math.floor(520 * s + 0.5)
  local modalH = math.floor(190 * s + 0.5)
  local x = math.floor((W - modalW) / 2 + 0.5)
  local yTop = (L and L.right and L.right.y) or math.floor(40 * s + 0.5)
  local y = math.floor(math.max((ui.margin or 0) + 6 * s, yTop - math.floor(26 * s + 0.5)) + 0.5)
  if y + modalH > H - (ui.margin or 0) then
    y = math.max((ui.margin or 0), H - (ui.margin or 0) - modalH)
  end

  -- Panel background
  local bg = getBackgroundImage(M)
  if bg then
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.draw(bg, 0, 0)
  else
    love.graphics.setColor(0.08, 0.08, 0.08, 0.96)
    love.graphics.rectangle('fill', x, y, modalW, modalH)
    love.graphics.setColor(0.55, 0.55, 0.55, 1)
    love.graphics.rectangle('line', x + 0.5, y + 0.5, modalW - 1, modalH - 1)
  end

  local pad = math.floor(10 * s + 0.5)
  local innerX = x + pad
  local innerY = y + pad
  local innerW = modalW - pad * 2
  local innerH = modalH - pad * 2

  local leftW = math.floor(innerW * 0.62 + 0.5)
  local rightW = innerW - leftW - math.floor(10 * s + 0.5)
  local leftX = innerX
  local rightX = leftX + leftW + math.floor(10 * s + 0.5)

  -- Left: absorber imprint slots + arrows
  local maxSlots = math.max(1, math.min(5, math.floor(tonumber(modal.maxSlots or 1) or 1)))
  local imprints = modal.absorber.imprints or {}
  local rowGap = math.floor(4 * s + 0.5)
  local rowH = math.floor((innerH - rowGap * (maxSlots - 1)) / maxSlots)
  if rowH < math.floor(24 * s + 0.5) then rowH = math.floor(24 * s + 0.5) end

  local fontH = layoutFontHeight(font, math.floor(12 * s + 0.5))
  local nameLineH = math.max(1, fontH)
  local nameDescGap = math.max(1, math.floor(7 * s + 0.5))
  local descLineH = math.max(1, fontH + math.max(1, math.floor(5 * s + 0.5)))
  local iconSize = math.floor(20 * s + 0.5)
  if iconSize < 12 then iconSize = 12 end
  local arrowW = math.floor(18 * s + 0.5)
  if arrowW < 14 then arrowW = 14 end
  local arrowH = math.floor(18 * s + 0.5)
  if arrowH < 14 then arrowH = 14 end

  M._modalHit = { active = true, arrows = {} }

  for i = 1, maxSlots do
    local ry = innerY + (i - 1) * (rowH + rowGap)
    love.graphics.setColor(0.14, 0.14, 0.14, 1)
    love.graphics.rectangle('fill', leftX, ry, leftW, rowH)
    love.graphics.setColor(0.25, 0.25, 0.25, 1)
    love.graphics.rectangle('line', leftX + 0.5, ry + 0.5, leftW - 1, rowH - 1)

    local imp = imprints[i]
    local ix = leftX + math.floor(4 * s + 0.5)
    local iy = ry + math.floor(4 * s + 0.5)
    drawIcon(M, imp and imp.icon, ix, iy, math.min(iconSize, rowH - math.floor(8 * s + 0.5)), 1)

    local tx = ix + iconSize + math.floor(6 * s + 0.5)
    local awPad = math.floor(6 * s + 0.5)
    local ax = leftX + leftW - awPad - arrowW
    local ay = ry + math.floor((rowH - arrowH) / 2 + 0.5)
    table.insert(M._modalHit.arrows, { x = ax, y = ay, w = arrowW, h = arrowH, slot = i })

    -- Arrow button
    love.graphics.setColor(0.10, 0.10, 0.10, 1)
    love.graphics.rectangle('fill', ax, ay, arrowW, arrowH)
    love.graphics.setColor(0.55, 0.55, 0.55, 1)
    love.graphics.rectangle('line', ax + 0.5, ay + 0.5, arrowW - 1, arrowH - 1)
    love.graphics.setColor(0.90, 0.90, 0.90, 1)
    love.graphics.printf('>', ax, ay + math.floor((arrowH - fontH) / 2 + 0.5), arrowW, 'center')

    local tw = (ax - math.floor(6 * s + 0.5)) - tx
    if tw < 10 then tw = 10 end
    local ty = ry + math.floor(3 * s + 0.5)
    if imp then
      love.graphics.setColor(1, 0.9, 0.5, 1)
      local displayName = lang.getImprintName(imp.id, imp.name or 'Unknown', _G.currentGameLang or 'ko') .. ' ' .. getRomanNumeral(imp.level or 1)
      love.graphics.print(displayName, tx, ty)
      love.graphics.setColor(0.9, 0.9, 0.9, 1)
      local descY = ty + nameLineH + nameDescGap
      local availH = (ry + rowH) - descY - math.floor(3 * s + 0.5)
      local maxLines = maxLineCountForHeight(availH, descLineH)
      drawWrappedText(font, lang.getImprintDesc(imp.id, imp.level, imp.desc or '', _G.currentGameLang or 'ko'), tx, descY, tw, descLineH, maxLines)
    else
      love.graphics.setColor(0.6, 0.6, 0.6, 1)
      love.graphics.print('Empty', tx, ty)
    end
  end

  -- Right: new imprint tab
  do
    love.graphics.setColor(0.14, 0.14, 0.14, 1)
    love.graphics.rectangle('fill', rightX, innerY, rightW, innerH)
    love.graphics.setColor(0.25, 0.25, 0.25, 1)
    love.graphics.rectangle('line', rightX + 0.5, innerY + 0.5, rightW - 1, innerH - 1)

    local imp = modal.pending
    local ix = rightX + math.floor(6 * s + 0.5)
    local iy = innerY + math.floor(6 * s + 0.5)
    local isz = math.floor(28 * s + 0.5)
    if isz < 14 then isz = 14 end
    drawIcon(M, imp and imp.icon, ix, iy, isz, 1)

    local tx = ix + isz + math.floor(8 * s + 0.5)
    local tw = (rightX + rightW) - tx - math.floor(6 * s + 0.5)
    if tw < 10 then tw = 10 end
    local ty = innerY + math.floor(6 * s + 0.5)

    love.graphics.setColor(0.65, 1.0, 0.65, 1)
    local displayName = lang.getImprintName(imp.id, imp.name or 'New Imprint', _G.currentGameLang or 'ko') .. ' ' .. getRomanNumeral(imp.level or 1)
    love.graphics.print(displayName, tx, ty)
    love.graphics.setColor(0.9, 0.9, 0.9, 1)
    local descY = ty + nameLineH + nameDescGap
    local availH = (innerY + innerH) - descY - math.floor(6 * s + 0.5)
    local maxLines = maxLineCountForHeight(availH, descLineH)
    drawWrappedText(font, lang.getImprintDesc(imp.id, imp.level, imp.desc or '', _G.currentGameLang or 'ko'), tx, descY, tw, descLineH, maxLines)
  end
end

function M.notifyAbsorb(unit, newSlotIndex)
  if not unit then return end
  _spring.lastUnit = unit
  _spring.holdTimer = 1.3 -- Faster release (was 2.5)
  if newSlotIndex then
    _spring.blinkUnit = unit
    _spring.blinkSlot = newSlotIndex
    _spring.blinkTimer = 1.0 -- Faster blink (was 2.0)
    _spring.impactScales[newSlotIndex] = 1.0 -- Trigger glow/shine
    _spring.floatOffsets[newSlotIndex] = -8 -- Start 8px above (pop up)
  end
end

function M.isHoldActive()
  return (_spring.holdTimer or 0) > 0
end

function M.cancelHold()
  _spring.holdTimer = 0
  _spring.blinkTimer = 0
  _spring.blinkSlot = nil
  _spring.blinkUnit = nil
  for i = 1, 5 do
    _spring.impactScales[i] = 0
    _spring.floatOffsets[i] = 0
  end
end

function M.showBattlefieldPreview(imprint)
  if imprint then
    hydrateImprint(imprint)
  end
  _spring.previewImprint = imprint
end

function M.hideBattlefieldPreview()
  _spring.previewImprint = nil
end

function M.drawBattlefieldPreview(ui, dt, modalActive, mx, my)
  _spring.convertHovering = false

  local L = Layout.compute(ui)
  local bf = L and L.right
  if not bf then return end
  
  local s = ui.scale or 1
  -- Final position: Top-center of the battlefield area
  local targetY = bf.y + math.floor(10 * s + 0.5)
  local startY = bf.y - math.floor(80 * s + 0.5) -- Further up for better return effect
  
  if _spring.previewImprint then
    -- Initialize position if starting from scratch
    if _spring.previewAlpha <= 0 or not _spring.lastPreviewImprint then
      _spring.previewY = startY
      _spring.lastPreviewImprint = _spring.previewImprint
    elseif _spring.lastPreviewImprint.id ~= _spring.previewImprint.id then
      -- If imprint changed while visible, update reference
      _spring.lastPreviewImprint = _spring.previewImprint
    end
    
    _spring.previewY = _spring.previewY + (targetY - _spring.previewY) * math.min(1, dt * 12)
    _spring.previewAlpha = math.min(1, _spring.previewAlpha + dt * 8)
  else
    -- Return to start position when hidden
    _spring.previewY = _spring.previewY + (startY - _spring.previewY) * math.min(1, dt * 10)
    _spring.previewAlpha = math.max(0, _spring.previewAlpha - dt * 10)
  end
  
  -- Only stop drawing when alpha is 0 AND it has moved back towards startY
  if _spring.previewAlpha <= 0 and not _spring.previewImprint then 
    _spring.lastPreviewImprint = nil
    _spring.previewScale = 1.0
    return 
  end
  
  local imp = _spring.lastPreviewImprint
  if not imp then return end

  local slotBgImg = M._slotBgImage
  local sw = slotBgImg and slotBgImg:getWidth() or 160
  local sh = slotBgImg and slotBgImg:getHeight() or 40
  
  local slotListW = sw
  if ui.imprintPanel and ui.imprintPanel.slotW then
    slotListW = math.floor(ui.imprintPanel.slotW * s + 0.5)
  end

  local slotListX = bf.x + (bf.w - slotListW) / 2
  
  -- Configurable global preview offset
  local previewOffX = 0
  local previewOffY = 0
  if ui.imprintPanel and ui.imprintPanel.preview then
    previewOffX = tonumber(ui.imprintPanel.preview.offsetX or 0) * s
    previewOffY = tonumber(ui.imprintPanel.preview.offsetY or 0) * s
  end
  
  slotListX = slotListX + previewOffX

  -- Floor the vertical position to ensure all elements (background, slot, text) 
  -- move in perfect synchronization on the pixel grid during animation.
  local py = math.floor(_spring.previewY + previewOffY + 0.5)
  
  -- Reset hovered slot before detection (only if not already set by main panel)
  M._hoveredSlot = M._hoveredSlot or nil

  -- Configurable offset for slot background (matching M.draw)
  local bgOffX = 0
  local bgOffY = 0
  if ui.imprintPanel and ui.imprintPanel.slotBg then
    bgOffX = tonumber(ui.imprintPanel.slotBg.offsetX or 0)
    bgOffY = tonumber(ui.imprintPanel.slotBg.offsetY or 0)
  end

  -- Hover detection for preview slot
  local hovering = false
  if _spring.previewImprint and _spring.previewAlpha > 0.5 then
    local rx = slotListX + bgOffX
    local ry = py + bgOffY
    if mx >= rx and mx <= rx + sw and my >= ry and my <= ry + sh then
      hovering = true
    end
  end

  -- Update scale
  local targetScale = hovering and 1.15 or 1.0
  _spring.previewScale = _spring.previewScale + (targetScale - _spring.previewScale) * math.min(1, dt * 12)
  local scale = _spring.previewScale

  if hovering then
    -- Set M._hoveredSlot for tooltip
    local tooltipScale = targetScale
    local cx = slotListX + bgOffX + sw / 2
    local cy = py + bgOffY + sh / 2
    
    -- Use same logic as main panel for tooltip anchor
    local slotTrimmedOffsetX = M._slotTrimmedOffsetX or 0
    local slotTrimmedW = M._slotTrimmedW or sw

    local rx = slotListX + bgOffX + slotTrimmedOffsetX
    local ry = py + bgOffY
    local sx = cx + (rx - cx) * tooltipScale
    local sy = cy + (ry - cy) * tooltipScale

    M._hoveredSlot = {
      index = -1, -- Special index for preview
      imprint = imp,
      x = sx,
      y = sy,
      w = slotTrimmedW * tooltipScale,
      h = sh * tooltipScale,
      scale = scale,
      tooltipScale = tooltipScale,
    }
  end

  -- Apply scale around center
  local cx = slotListX + bgOffX + sw / 2
  local cy = py + bgOffY + sh / 2

  -- 0. Draw gain background (behind everything, NOT scaled by hover)
  if M._gainBgImage then
    local gimg = M._gainBgImage
    local gw, gh = gimg:getDimensions()
    
    -- Configurable gain background offset (raw pixels)
    local gOffX = 0
    local gOffY = -10
    if ui.imprintPanel and ui.imprintPanel.preview and ui.imprintPanel.preview.gainBg then
      gOffX = tonumber(ui.imprintPanel.preview.gainBg.offsetX or 0)
      gOffY = tonumber(ui.imprintPanel.preview.gainBg.offsetY or -10)
    end

    -- Floor the base coordinates to prevent sub-pixel jitter between image and text
    local gx = math.floor(cx - gw / 2 + gOffX + 0.5)
    local gy = math.floor(cy - gh / 2 + gOffY + 0.5)
    
    love.graphics.setColor(1, 1, 1, _spring.previewAlpha)
    love.graphics.draw(gimg, gx, gy)

    -- Add "획득 각인" text on top of the background sprite
    local labelCfg = ui.imprintPanel and ui.imprintPanel.preview and ui.imprintPanel.preview.gainLabel
    local label = (labelCfg and labelCfg.text) or lang.getText('imprint_gained_label', _G.currentGameLang or 'ko')
    local font = getSpecialFont() or ui.font
    if font then
      local oldF = love.graphics.getFont()
      love.graphics.setFont(font)
      local tw = measureTextWidth(font, label)
      
      local lOffX = -42
      local lOffY = 5
      if labelCfg then
        lOffX = tonumber(labelCfg.offsetX or -42)
        lOffY = tonumber(labelCfg.offsetY or 5)
      end

      -- Use the same floored logic for text to ensure 100% synchronization
      local tx = math.floor(cx - tw / 2 + lOffX + 0.5)
      local ty = gy + math.floor(lOffY + 0.5)
      
      love.graphics.setColor(1, 0.95, 0.8, _spring.previewAlpha) -- Warm white/cream color
      love.graphics.print(label, tx, ty)
      love.graphics.setFont(oldF)
    end
  end

  love.graphics.push()
  love.graphics.translate(cx, cy)
  love.graphics.scale(scale, scale)
  love.graphics.translate(-cx, -cy)

  -- 1. Draw icon first (behind) - Matching M.draw order
  if imp.icon then
    local iconImg = getIconImage(M, imp.icon)
    if iconImg then
      local iw, ih = iconImg:getDimensions()
      local iOffX = 4
      local iOffY = 0
      if ui.imprintPanel and ui.imprintPanel.iconOffset then
         iOffX = tonumber(ui.imprintPanel.iconOffset.x) or 4
         iOffY = tonumber(ui.imprintPanel.iconOffset.y) or 0
      end
      love.graphics.setColor(1, 1, 1, _spring.previewAlpha)
      love.graphics.draw(iconImg, slotListX + math.floor(iOffX * s + 0.5), py + math.floor((sh - ih) / 2) + math.floor(iOffY * s + 0.5))
    end
  end
  
  -- 2. Draw slot background (on top of icon)
  if slotBgImg then
    -- Robust rarity check: case-insensitive and handles 'R' as rare
    local r = imp and tostring(imp.rarity or ''):lower()
    local isAdvanced = (r == 'advanced')
    local isRare = (r == 'rare' or r == 'r')
    local isLegendary = (r == 'legendary' or r == 'legend' or r == 'l')
    local isPrism = (r == 'prism' or r == 'p')
    
    local sh_adv = isAdvanced and getAdvancedSlotShader()
    local sh_rare = isRare and getRareSlotShader()
    local sh_legend = isLegendary and getLegendarySlotShader()
    local sh_prism = isPrism and getPrismSlotShader()
    local activeShader = sh_adv or sh_rare or sh_legend or sh_prism

    if activeShader then 
      if isPrism and activeShader:hasUniform('u_time') then
        local st = activeShader
        local function safeSend(name, value)
            if st:hasUniform(name) then st:send(name, value) end
        end
        safeSend('u_time', love.timer.getTime() % 10000)
        safeSend('u_uiBase', {62/255, 53/255, 70/255})
        safeSend('u_dir', {1.0, 0.4})
        safeSend('u_cycle', 4.0)
        safeSend('u_scale', 2.0)
        safeSend('u_grainScale', 3.0)
        safeSend('u_grainAmp', 0.2)
        safeSend('u_filmFreq', 2.0)
        safeSend('u_filmAmp', 0.25)
        safeSend('u_specular', 0.5)
        safeSend('u_fresnelPow', 2.5)
        safeSend('u_colorGain', 1.8)
        safeSend('u_saturation', 1.5)
        safeSend('u_mixBP', 0.32)
      end
      love.graphics.setShader(activeShader) 
    end
    love.graphics.setColor(1, 1, 1, _spring.previewAlpha)
    love.graphics.draw(slotBgImg, slotListX + bgOffX, py + bgOffY, 0, 1, 1)
    if activeShader then love.graphics.setShader() end
  end
  
  -- 3. Draw Name & Desc (Matching M.draw logic exactly)
  local spFont = getSpecialFont()
  local oldFont = love.graphics.getFont()
  if spFont then love.graphics.setFont(spFont) end
  
  local fontH = layoutFontHeight(spFont or (ui and ui.font), 12)
  
  -- Calculate Icon Width for relative positioning
  local iconW = 32
  if imp.icon then
     local img = getIconImage(M, imp.icon)
     if img then iconW = img:getWidth() end
  end
  
  -- Configurable Offsets
  local nameOffX = 8
  local nameOffY = 3
  local descOffX = 8
  local descGapY = 4
  
  if ui.imprintPanel then
    if ui.imprintPanel.imprintName then
       nameOffX = tonumber(ui.imprintPanel.imprintName.offsetX) or 8
       nameOffY = tonumber(ui.imprintPanel.imprintName.offsetY) or 3
    end
    if ui.imprintPanel.imprintDesc then
       descOffX = tonumber(ui.imprintPanel.imprintDesc.offsetX) or 8
       descGapY = tonumber(ui.imprintPanel.imprintDesc.gapY) or 4
    end
  end
  
  -- Name Position
  local nameX = slotListX + iconW + math.floor(nameOffX * s + 0.5)
  local nameY = py + math.floor(nameOffY * s + 0.5)
  
  love.graphics.setColor(1, 0.9, 0.5, _spring.previewAlpha) -- Gold-ish for name
  local displayName = lang.getImprintName(imp.id, imp.name or 'Unknown Imprint', _G.currentGameLang or 'ko') .. ' ' .. getRomanNumeral(imp.level or 1)
  love.graphics.print(displayName, nameX, nameY)
  
  -- Desc Position
  local descX = slotListX + iconW + math.floor(descOffX * s + 0.5)
  local descY = nameY + fontH + math.floor(descGapY * s + 0.5)
  local descW = (slotListX + slotListW) - descX - math.floor(4 * s + 0.5)
  if descW < 10 then descW = 10 end
  
  local descLineH = math.max(1, fontH + math.max(1, math.floor(5 * s + 0.5)))
  local availH = (py + sh) - descY - math.floor(3 * s + 0.5)
  local maxLines = math.max(2, maxLineCountForHeight(availH, descLineH))
  
  love.graphics.setColor(0.9, 0.9, 0.9, _spring.previewAlpha)
  
  -- Draw short icon if available
  local shortIcon = M.getShortIconImage(M, imp.id)
  local textX = descX
  if shortIcon then
    local siw, sih = shortIcon:getDimensions()
    local six = descX
    local siy = descY + math.floor((descLineH - sih) / 2)
    love.graphics.setColor(1, 1, 1, _spring.previewAlpha)
    love.graphics.draw(shortIcon, six, siy)
    textX = textX + siw + math.floor(2 * s + 0.5)
  end
  
  love.graphics.setColor(0.9, 0.9, 0.9, _spring.previewAlpha)
  drawWrappedText(spFont or ui.font, lang.getImprintShortDesc(imp.id, imp.shortDesc or '', _G.currentGameLang or 'ko'), textX, descY, descW - (textX - descX), descLineH, maxLines)
  
  if spFont then love.graphics.setFont(oldFont) end
  
  love.graphics.pop()

  -- Draw Cancel Button if modal is active
  if modalActive and _spring.previewAlpha > 0.5 then
    local btnImg = M._cancelBtnImage
    local bw, bh = slotListW, math.floor(26 * s + 0.5)
    if btnImg then
      bw, bh = btnImg:getDimensions()
    end

    local btnGap = math.floor(6 * s + 0.5)
    local convertInfo = (modalActive and M._previewConvertInfo) or nil
    local showConvert = (convertInfo and convertInfo.label) ~= nil
    local cancelExtraDown = 0
    if showConvert and ui.imprintPanel and ui.imprintPanel.preview and ui.imprintPanel.preview.cancelBtnWhenConvert then
      cancelExtraDown = tonumber(ui.imprintPanel.preview.cancelBtnWhenConvert.extraDown or 0) * s
    elseif showConvert then
      cancelExtraDown = math.floor(8 * s + 0.5)
    end
    
    -- Configurable cancel button offset
    local cbOffX = 0
    local cbOffY = 0
    if ui.imprintPanel and ui.imprintPanel.preview and ui.imprintPanel.preview.cancelBtn then
      cbOffX = tonumber(ui.imprintPanel.preview.cancelBtn.offsetX or 0) * s
      cbOffY = tonumber(ui.imprintPanel.preview.cancelBtn.offsetY or 0) * s
    end

    local bx = slotListX + (slotListW - bw) / 2 + cbOffX
    local baseBy = py + sh + btnGap + cbOffY
    local by = baseBy + cancelExtraDown

    -- Convert button (above cancel) when available
    local convR = nil
    local convertHovering = false
    if showConvert then
      local convOffX = 0
      local convOffY = 0
      if ui.imprintPanel and ui.imprintPanel.preview and ui.imprintPanel.preview.convertBtn then
        convOffX = tonumber(ui.imprintPanel.preview.convertBtn.offsetX or 0) * s
        convOffY = tonumber(ui.imprintPanel.preview.convertBtn.offsetY or 0) * s
      end

      local cbx = bx + convOffX
      local cby = baseBy - (bh + btnGap) + convOffY
      convR = { x = cbx, y = cby, w = bw, h = bh, kind = 'convert' }

      if mx >= cbx and mx <= cbx + bw and my >= cby and my <= cby + bh then
        convertHovering = true
        _spring.convertHovering = true
      end

      local targetConvScale = 1.0
      if _spring.convertBtnPressed then
        targetConvScale = 0.9
      elseif convertHovering then
        targetConvScale = 1.08
      end
      _spring.convertBtnScale = _spring.convertBtnScale + (targetConvScale - _spring.convertBtnScale) * math.min(1, dt * 15)
      local cScale = _spring.convertBtnScale

      love.graphics.push()
      local ccx = cbx + bw / 2
      local ccy = cby + bh / 2
      love.graphics.translate(ccx, ccy)
      love.graphics.scale(cScale, cScale)
      love.graphics.translate(-ccx, -ccy)

      love.graphics.setColor(1, 1, 1, _spring.previewAlpha)
      local csh = getConvertBtnShader()
      local oldSh = love.graphics.getShader()
      if csh then love.graphics.setShader(csh) end
      if btnImg then
        love.graphics.draw(btnImg, cbx, cby)
      else
        -- Fallback if image fails to load
        love.graphics.setColor(0.12, 0.12, 0.12, 0.94 * _spring.previewAlpha)
        love.graphics.rectangle('fill', cbx, cby, bw, bh)
        love.graphics.setColor(0.55, 0.55, 0.55, _spring.previewAlpha)
        love.graphics.rectangle('line', cbx + 0.5, cby + 0.5, bw - 1, bh - 1)
      end
      if csh then love.graphics.setShader(oldSh) end

      -- Draw "흡수 LV로 전환 +N" label
      local cvText = tostring(convertInfo.label)
      local cvFont = getSpecialFont() or ui.font
      local cvOffX = 0
      local cvOffY = 0
      if ui.imprintPanel and ui.imprintPanel.preview and ui.imprintPanel.preview.convertLabel then
        cvOffX = tonumber(ui.imprintPanel.preview.convertLabel.offsetX or 0) * s
        cvOffY = tonumber(ui.imprintPanel.preview.convertLabel.offsetY or 0) * s
      end
      if cvFont then
        local oldF = love.graphics.getFont()
        love.graphics.setFont(cvFont)
        local tw = cvFont:getWidth(cvText)
        local th = cvFont:getHeight()
        local tx = math.floor(cbx + bw / 2 - tw / 2 + cvOffX + 0.5)
        local ty = math.floor(cby + (bh - th) / 2 + cvOffY + 0.5)
        love.graphics.setColor(1, 0.95, 0.8, _spring.previewAlpha)
        love.graphics.print(cvText, tx, ty)
        love.graphics.setFont(oldF)
      end

      love.graphics.pop()
    else
      _spring.convertBtnScale = 1.0
      _spring.convertBtnPressed = false
      _spring.convertBtnTimer = 0
    end

    -- Hover detection for cancel button
    local btnHovering = false
    if mx >= bx and mx <= bx + bw and my >= by and my <= by + bh then
      btnHovering = true
    end

    -- Update button scale
    local targetBtnScale = 1.0
    if _spring.cancelBtnPressed then
      targetBtnScale = 0.9 -- Pressed state
    elseif btnHovering then
      targetBtnScale = 1.08 -- Hover state
    end
    
    _spring.cancelBtnScale = _spring.cancelBtnScale + (targetBtnScale - _spring.cancelBtnScale) * math.min(1, dt * 15)
    local bScale = _spring.cancelBtnScale

    love.graphics.push()
    local bcx = bx + bw / 2
    local bcy = by + bh / 2
    love.graphics.translate(bcx, bcy)
    love.graphics.scale(bScale, bScale)
    love.graphics.translate(-bcx, -bcy)

    love.graphics.setColor(1, 1, 1, _spring.previewAlpha)
    if btnImg then
      love.graphics.draw(btnImg, bx, by)
    else
      -- Fallback if image fails to load
      love.graphics.setColor(0.12, 0.12, 0.12, 0.94 * _spring.previewAlpha)
      love.graphics.rectangle('fill', bx, by, bw, bh)
      love.graphics.setColor(0.55, 0.55, 0.55, _spring.previewAlpha)
      love.graphics.rectangle('line', bx + 0.5, by + 0.5, bw - 1, bh - 1)
      
      local label = lang.getText('imprint_absorb_cancel', _G.currentGameLang or 'ko')
      local font = ui.font
      local lw = measureTextWidth(font, label)
      local lh = layoutFontHeight(font, math.floor(12 * s + 0.5))
      local tx2 = bx + math.floor((bw - lw) * 0.5 + 0.5)
      local ty2 = by + math.floor((bh - lh) * 0.5 + 0.5)
      love.graphics.setColor(0.95, 0.95, 0.95, _spring.previewAlpha)
      local oldF = love.graphics.getFont()
      if font then love.graphics.setFont(font) end
      love.graphics.print(label, tx2, ty2)
      love.graphics.setFont(oldF)
    end

    -- Draw "흡수 취소" label (Z-order: on top of button, inside scale block)
    local clCfg = ui.imprintPanel and ui.imprintPanel.preview and ui.imprintPanel.preview.cancelLabel
    local clText = (clCfg and clCfg.text) or lang.getText('imprint_absorb_cancel', _G.currentGameLang or 'ko')
    local clFont = getSpecialFont() or ui.font
    if clFont then
      local oldF = love.graphics.getFont()
      love.graphics.setFont(clFont)
      local tw = clFont:getWidth(clText)
      
      local clOffX = 0
      local clOffY = -12
      if clCfg then
        clOffX = tonumber(clCfg.offsetX or 0) * s
        clOffY = tonumber(clCfg.offsetY or -12) * s
      end

      local tx = math.floor(bx + bw / 2 - tw / 2 + clOffX + 0.5)
      local ty = math.floor(by + clOffY + 0.5)
      
      love.graphics.setColor(1, 0.95, 0.8, _spring.previewAlpha)
      love.graphics.print(clText, tx, ty)
      love.graphics.setFont(oldF)
    end
    love.graphics.pop()

    love.graphics.setColor(1, 1, 1, 1)

    M._hudHit = {
      active = true,
      cancelBtn = { x = bx, y = by, w = bw, h = bh, kind = 'cancel' }
    }

    if convR then
      M._modalHit = M._modalHit or { active = true, buttons = {}, arrows = {} }
      M._modalHit.active = true
      M._modalHit.buttons = M._modalHit.buttons or {}
      table.insert(M._modalHit.buttons, convR)
    end
    
    -- Handle convert click timer
    if _spring.convertBtnTimer > 0 then
      _spring.convertBtnTimer = _spring.convertBtnTimer - dt
      if _spring.convertBtnTimer <= 0 then
        _spring.convertBtnPressed = false
        M._convertTriggered = true
      end
    end

    -- Handle click timer
    if _spring.cancelBtnTimer > 0 then
      _spring.cancelBtnTimer = _spring.cancelBtnTimer - dt
      if _spring.cancelBtnTimer <= 0 then
        _spring.cancelBtnPressed = false
        -- Signal completion to tooltip.lua via a flag
        M._cancelTriggered = true
      end
    end
  else
    M._hudHit = { active = false }
    _spring.cancelBtnScale = 1.0
    _spring.cancelBtnPressed = false
    _spring.cancelBtnTimer = 0
    _spring.convertBtnScale = 1.0
    _spring.convertBtnPressed = false
    _spring.convertBtnTimer = 0
    -- Do NOT reset M._cancelTriggered here if it was just set, 
    -- as tooltip.lua needs one frame to see it.
    -- But we should reset it if the modal is completely gone.
    if not modalActive then
      M._cancelTriggered = false
      M._convertTriggered = false
    end
  end
end

function M.draw(ui, unit, opts)
  if not ui then return end

  local mx = (opts and opts.mx) or -9999
  local my = (opts and opts.my) or -9999

  -- Capture previous frame hover state for RO animation
  local lastRoIdx = M._hoveredRandomOption and M._hoveredRandomOption.anchor and M._hoveredRandomOption.anchor.index

  -- Reset interactive states at start of draw
  M._hoveredSlot = nil
  M._hoveredAbsorbIcon = nil
  M._previewConvertInfo = nil
  M._hoveredRandomOption = nil
  M._hoveredSkill = nil
  _spring.replaceHovering = (_spring.replaceHoveringNext == true)
  _spring.replaceHoveringNext = false

  -- Time step
  local now = (love.timer and love.timer.getTime and love.timer.getTime()) or 0
  local dt
  if _spring.lastTime then
    dt = now - _spring.lastTime
  else
    dt = 0
  end
  _spring.lastTime = now
  if dt < 0 then dt = 0 end
  if dt > 0.1 then dt = 0.1 end

  -- Update timers
  if _spring.holdTimer > 0 then
    _spring.holdTimer = _spring.holdTimer - dt
  end
  if _spring.blinkTimer > 0 then
    _spring.blinkTimer = _spring.blinkTimer - dt
    if _spring.blinkTimer <= 0 then
      _spring.blinkUnit = nil
      _spring.blinkSlot = nil
    end
  end

  -- Update upgrade button timer
  if _spring.upgradeBtnTimer > 0 then
    _spring.upgradeBtnTimer = _spring.upgradeBtnTimer - dt
    if _spring.upgradeBtnTimer <= 0 then
      _spring.upgradeBtnPressed = false
      M._upgradeTriggered = true
    end
  else
    -- Reset trigger if modal is closed or timer not running
    local modalActive = opts and opts.modal and opts.modal.active
    if not modalActive then
      M._upgradeTriggered = false
      M._upgradeSlot = nil
      _spring.upgradeBtnPressed = false
      _spring.upgradeBtnTimer = 0
    end
  end

  -- Update confirm button timer
  if _spring.confirmBtnTimer > 0 then
    _spring.confirmBtnTimer = _spring.confirmBtnTimer - dt
    if _spring.confirmBtnTimer <= 0 then
      _spring.confirmBtnPressed = false
      M._confirmTriggered = true
    end
  else
    -- Reset trigger if modal is closed or timer not running
    local modalActive = opts and opts.modal and opts.modal.active
    if not modalActive then
      M._confirmTriggered = false
      M._confirmSlot = nil
      M._confirmAction = nil
      _spring.confirmBtnPressed = false
      _spring.confirmBtnTimer = 0
      for i = 1, 5 do _spring.actionBtnScales[i] = 0.8 end
    end
  end

  -- Update change button timer
  if _spring.changeBtnTimer > 0 then
    _spring.changeBtnTimer = _spring.changeBtnTimer - dt
    if _spring.changeBtnTimer <= 0 then
      _spring.changeBtnPressed = false
      M._changeTriggered = true
    end
  else
    -- Reset trigger if modal is closed or timer not running
    local modalActive = opts and opts.modal and opts.modal.active
    if not modalActive then
      M._changeTriggered = false
      M._changeSlot = nil
      _spring.changeBtnPressed = false
      _spring.changeBtnTimer = 0
    end
  end

  -- Update impact scales and float offsets
  for i = 1, 5 do
    if _spring.impactScales[i] > 0 then
      _spring.impactScales[i] = _spring.impactScales[i] - dt * 3 -- Slower fade for glow
      if _spring.impactScales[i] < 0 then _spring.impactScales[i] = 0 end
    end
    if _spring.floatOffsets[i] ~= 0 then
      -- Smooth spring-like return to 0
      _spring.floatOffsets[i] = _spring.floatOffsets[i] * math.exp(-dt * 10)
      if math.abs(_spring.floatOffsets[i]) < 0.1 then _spring.floatOffsets[i] = 0 end
    end
  end

  -- Determine active state
  local active = (unit ~= nil)
  
  -- Modal compare/selection UX: keep the imprint panel visible and add per-slot buttons.
  local modal = (opts and opts.modal) or nil
  local modalActive = (modal and modal.active and modal.absorber)
  
  -- If progress is provided, use it to determine active state (legacy support),
  -- but allow explicit opts.active to override it.
  if opts and opts.progress ~= nil then
    local p = clamp01(tonumber(opts.progress) or 0)
    active = (p > 0)
  end
  
  if opts and opts.active ~= nil then
    active = (opts.active == true)
  end

  -- Hold active state if timer is running
  if _spring.holdTimer > 0 then
    active = true
  end

  -- Cache unit while visible
  if active and unit then
    _spring.lastUnit = unit
  end
  -- Use passed unit if active, otherwise fallback to cached unit.
  local drawUnit = unit or _spring.lastUnit

  -- NOTE: main.lua computes layout each frame but does not store it on ui.
  -- So we compute a fresh layout here.
  local layout = Layout.compute(ui)
  if not layout then return end

  local srcPanel = layout.slotPanel
  if not srcPanel then return end

  -- Match slot panel size, final position near the slot machine panel.
  -- UPDATE: Use layout.left for vertical bounds to maximize space, but keep width matching slot panel.
  local bg = getBackgroundImage(M)
  local panelW = srcPanel.w
  -- Use the full available height of the left area
  local panelH = (layout.left and layout.left.h) or srcPanel.h
  local finalX = srcPanel.x
  -- Align to the top of the left area
  local finalY = (layout.left and layout.left.y) or srcPanel.y

  if bg then
    panelW = bg:getWidth()
    panelH = bg:getHeight()
    finalX = 0
    finalY = 0
  end
  
  local hiddenX = -panelW - math.floor(8 * (ui.scale or 1) + 0.5)

  -- Initialize spring position if needed
  if _spring.x == nil then
    _spring.x = hiddenX
  end

  -- Spring physics (same parameters as main.lua infoOverlay)
  local target = active and finalX or hiddenX
  local k = 85 -- Adjusted for softer bounce (was 90, then 60)
  local d = 15 -- Adjusted for softer bounce (was 12, then 16)
  local maxV = 2000
  
  local y = _spring.x
  local v = _spring.v
  local a = (target - y) * k - d * v
  v = v + a * dt
  if maxV and maxV > 0 then
    if v > maxV then v = maxV elseif v < -maxV then v = -maxV end
  end
  y = y + v * dt
  
  -- Snap to target
  local eps = 0.5
  if math.abs(v) < 0.02 and math.abs(target - y) < eps then
    y = target
    v = 0
  end
  _spring.x = y
  _spring.v = v

  -- If fully hidden and inactive, stop drawing
  if not active and math.abs(y - hiddenX) < 1 then
    M._panelRect = nil
    _spring.lastUnit = nil
    _spring.holdTimer = 0
    _spring.blinkTimer = 0
    _spring.blinkSlot = nil
    
    return
  end
  if not drawUnit then
    M._panelRect = nil
    return
  end

  local s = ui.scale or 1
  
  -- Use the calculated panelH which should be layout.left.h (max available height)
  local h = panelH
  local w = panelW
  -- IMPORTANT: snap animated position to integer pixels so icons/text don't "float" relative to the panel.
  local x = px(_spring.x)
  local drawY = px(finalY)
  -- Publish the actual animated panel bounds for tutorial focus masking.
  local visible = M._bgVisibleBounds
  if visible then
    M._panelRect = {
      x = x + visible.x,
      y = drawY + visible.y,
      w = visible.w,
      h = visible.h,
    }
  else
    M._panelRect = { x = x, y = drawY, w = w, h = h }
  end

  -- Reset modal hit regions by default; will be set when modalActive.
  M._modalHit = M._modalHit or { active = false }
  M._modalHit.active = false
  -- Always initialize arrays so button inserts cannot crash.
  M._modalHit.buttons = {}
  M._modalHit.arrows = {}
  
  -- Draw Panel Background (Overlay)
  local alphaMul = 1

  -- Draw skill frame / icon / shadow BEFORE panel background so it sits behind the panel
  do
    local sfCfg = ui.imprintPanel and ui.imprintPanel.skillFrame
    if sfCfg and sfCfg.enabled ~= false then
      local assets = Assets
      local frameImg = assets and assets.ui and assets.ui.classCardSkillFrame
      if drawUnit.grade == 'advanced' and assets and assets.ui and assets.ui.classCardSkillFrameAdvanced then
        frameImg = assets.ui.classCardSkillFrameAdvanced
      end
      local shadowImg = assets and assets.ui and assets.ui.classCardSkillFrameShadow
      if frameImg then
        local skills = SkillData.getSkillsForUnit(drawUnit)
        local skillDef = skills and skills[1]
        local skillIconImg = nil
        if skillDef and skillDef.icon and skillDef.icon ~= '' then
          if not M._imprintSkillIconCache then M._imprintSkillIconCache = {} end
          local path = skillDef.icon
          if M._imprintSkillIconCache[path] == nil then
            local ok, img = pcall(love.graphics.newImage, path)
            if ok and img then
              img:setFilter('nearest', 'nearest')
              M._imprintSkillIconCache[path] = img
            else
              M._imprintSkillIconCache[path] = false
            end
          end
          skillIconImg = M._imprintSkillIconCache[path] or nil
        end
        if skillDef then
          local sfScale = sfCfg.scale or 1
          local fw, fh = frameImg:getDimensions()
          local drawW = fw * sfScale
          local drawH = fh * sfScale
          local fxBase = x + w - drawW - math.floor((sfCfg.rightInsetPx or -16) + 0.5)
            + math.floor((sfCfg.offsetX or 0) + 0.5)
          local fy = drawY + math.floor((sfCfg.topOffsetPx or 80) + 0.5)
            + math.floor((sfCfg.offsetY or 0) + 0.5)
          local inset = math.floor((sfCfg.iconInsetPx or 4) + 0.5)

          -- Hover detection (use raw frame rect for broad hit)
          local sfHovered = mx >= fxBase and mx <= fxBase + drawW
            and my >= fy and my <= fy + drawH

          -- Lerp hover progress
          if M._skillHoverProg == nil then M._skillHoverProg = 0 end
          local hoverTarget = sfHovered and 1 or 0
          local hoverRate = (hoverTarget > M._skillHoverProg)
            and (sfCfg.hoverLerpIn or 28) or (sfCfg.hoverLerpOut or 20)
          M._skillHoverProg = M._skillHoverProg
            + (hoverTarget - M._skillHoverProg) * math.min(dt * hoverRate, 1)
          local hoverShiftX = math.floor(((sfCfg.hoverShiftLeftPx or 4) * M._skillHoverProg) + 0.5)

          -- fx moves left on hover; shadow stays fixed at fxBase
          local fx = fxBase - hoverShiftX

          -- Set tooltip data when hovering
          if sfHovered then
            M._hoveredSkill = {
              skill = {
                id = skillDef.id,
                name = skillDef.name,
                desc = skillDef.description,
                cooldown = skillDef.cooldown,
              },
              anchor = { x = fxBase, y = fy, w = drawW, h = drawH, source = 'imprintSkill' },
            }
          end

          if skillIconImg then
            local iw, ih = skillIconImg:getDimensions()
            local iconBoxW = math.max(1, drawW - inset * 2)
            local iconBoxH = math.max(1, drawH - inset * 2)
            local iconScale = 1
            local iconDrawW = iw * iconScale
            local iconDrawH = ih * iconScale
            local iconX = fx + inset + math.floor((iconBoxW - iconDrawW) / 2 + 0.5)
              + math.floor((sfCfg.iconOffsetX or 0) + 0.5)
            local iconY = fy + inset + math.floor((iconBoxH - iconDrawH) / 2 + 0.5)
              + math.floor((sfCfg.iconOffsetY or 0) + 0.5)
            love.graphics.setColor(1, 1, 1, 1)
            love.graphics.draw(skillIconImg, iconX, iconY, 0, iconScale, iconScale)
          end
          love.graphics.setColor(1, 1, 1, 1)
          love.graphics.draw(frameImg, fx, fy, 0, sfScale, sfScale)
          if shadowImg then
            love.graphics.setColor(1, 1, 1, 1)
            love.graphics.draw(shadowImg, fxBase, fy, 0, sfScale, sfScale)
          end
          love.graphics.setColor(1, 1, 1, 1)
        end
      end
    end
  end

  local bg = getBackgroundImage(M)
  if bg then
    love.graphics.setColor(1, 1, 1, alphaMul)
    love.graphics.draw(bg, x, drawY)
  else
    love.graphics.setColor(0.1, 0.1, 0.1, 0.95 * alphaMul)
    love.graphics.rectangle('fill', x, drawY, w, h)
    
    -- Draw Border
    love.graphics.setColor(0.5, 0.5, 0.5, 1 * alphaMul)
    love.graphics.rectangle('line', x, drawY, w, h)
  end
  
  -- Draw Title (unit name)
  local nameFont = getNameFont()
  if nameFont then 
    nameFont:setFilter('nearest', 'nearest')
    love.graphics.setFont(nameFont) 
  end
  
  local titleScale = 1.5
  local cfgText = ui.imprintPanel and ui.imprintPanel.text or nil
  local cfgName = cfgText and cfgText.name or nil
  local nameOffX = tonumber(cfgName and cfgName.x) or 10
  local nameOffY = tonumber(cfgName and cfgName.y) or 8
  local titleX = x + px(nameOffX * s)
  local titleY = drawY + px(nameOffY * s)
  
  -- Draw Icon (from Assets)
  local sym = drawUnit.sym
  if not sym then
     if drawUnit.role == 'archer' then sym = 'A'
     elseif drawUnit.role == 'spear' then sym = 'S'
     else sym = 'W' end
  end
  local iconImg = Assets.iconsSmall and Assets.iconsSmall[sym]
  if not iconImg then
     iconImg = Assets.icons and Assets.icons[sym]
  end
  
  local isPrism = (drawUnit.jackpot5th == true)
  
  if iconImg then
    iconImg:setFilter('nearest', 'nearest')
    -- Draw Shadow
    local sh = getIconWhiteShader()
    if sh then love.graphics.setShader(sh) end
    love.graphics.setColor(0, 0, 0, 0.5 * alphaMul)
    love.graphics.draw(iconImg, titleX + 1, titleY + 1, 0, titleScale, titleScale)
    if sh then love.graphics.setShader() end

    if isPrism then
      -- Prism: White silhouette + Foil overlay
      local sh = getIconWhiteShader()
      if sh then love.graphics.setShader(sh) end
      love.graphics.setColor(1, 1, 1, 1 * alphaMul)
      love.graphics.draw(iconImg, titleX, titleY, 0, titleScale, titleScale)
      if sh then love.graphics.setShader() end
      
      -- Foil overlay
      local shf = getPrismFoilShader()
      if shf then
        local cfg = (ui and ui.tooltipCfg and ui.tooltipCfg.iconFoil)
                  or (ui and ui.tooltip and ui.tooltip.iconFoil)
                  or (ui and ui.battle and (ui.battle.jackpotFoil or ui.battle.jackpotRainbow))
                  or {}
        
        love.graphics.setShader(shf)
        local ang = ((cfg.angleDeg or 20) * math.pi / 180)
        local dirx, diry = math.cos(ang), math.sin(ang)
        
        shf:send('u_time', love.timer.getTime() % 10000)
        local alpha = (cfg.alpha ~= nil) and cfg.alpha or 0.32
        shf:send('u_alpha', alpha * alphaMul)
        shf:send('u_dir', {dirx, diry})
        shf:send('u_cycle', (cfg.cycleSec or 4.0))
        shf:send('u_scale', (cfg.scale or 2.5))
        
        local grain = cfg.grain or {}
        local film = cfg.film or {}
        shf:send('u_grainScale', (grain.scale or 3.0))
        shf:send('u_grainAmp',   (grain.amp or 0.20))
        shf:send('u_filmFreq',   (film.freq or 2.0))
        shf:send('u_filmAmp',    (film.amp or 0.25))
        shf:send('u_specular',   (cfg.specular or 0.35))
        shf:send('u_fresnelPow', (cfg.fresnelPow or 2.5))
        shf:send('u_frameUV', {0.0, 0.0, 1.0, 1.0})
        shf:send('u_colorGain', (cfg.colorGain or 1.85))
        shf:send('u_saturation', (cfg.saturation or 1.50))
        shf:send('u_mixBP', (cfg.mixBP or 0.32))
        
        love.graphics.setColor(1,1,1,1)
        local oldBlend = love.graphics.getBlendMode()
        love.graphics.setBlendMode('alpha', 'alphamultiply')
        love.graphics.draw(iconImg, titleX, titleY, 0, titleScale, titleScale)
        love.graphics.setBlendMode(oldBlend)
        love.graphics.setShader()
      end
    else
      -- Normal: Colored silhouette
      local sh = getIconWhiteShader()
      if sh then love.graphics.setShader(sh) end
      local c = getUnitGradeColor(drawUnit)
      love.graphics.setColor(c[1], c[2], c[3], (c[4] or 1) * alphaMul)
      love.graphics.draw(iconImg, titleX, titleY, 0, titleScale, titleScale)
      if sh then love.graphics.setShader() end
    end
    titleX = titleX + iconImg:getWidth() * titleScale + 2
  end
  
  -- Draw Name
  if isPrism then
    local cfg = (ui and ui.tooltipCfg and ui.tooltipCfg.iconFoil)
              or (ui and ui.tooltip and ui.tooltip.iconFoil)
              or (ui and ui.battle and (ui.battle.jackpotFoil or ui.battle.jackpotRainbow))
              or {}
    local t = love.timer.getTime()
    local cycleSec = (cfg.cycleSec or 4.0)
    local phase = (t / cycleSec) * 2 * math.pi
    local pr = 0.60 + 0.40 * math.sin(phase + 0.0)
    local pg = 0.45 + 0.30 * math.sin(phase + 2.1)
    local pb = 0.80 + 0.20 * math.sin(phase + 4.2)
    love.graphics.setColor(pr, pg, pb, 1 * alphaMul)
  else
    local c = getUnitGradeColor(drawUnit)
    love.graphics.setColor(c[1], c[2], c[3], (c[4] or 1) * alphaMul)
  end
  love.graphics.print(getUnitDisplayName(drawUnit), titleX, titleY, 0, titleScale, titleScale)

  -- Restore font
  if ui.font then love.graphics.setFont(ui.font) end

  -- Absorb LV header (always visible)
  do
    local lvFont = getNameFont() or ui.font or love.graphics.getFont()
    local lvScale = 1.5
    local nameH = (lvFont and lvFont:getHeight()) or 12
    
    local lv = math.max(1, math.floor(tonumber(drawUnit and drawUnit.absorbLV or 1) or 1))
    local label = 'LV. ' .. tostring(lv)
    local previewGain = 0
    local showPreviewGain = true
    if modalActive and modal and modal.preview then
      local baseGain = math.max(0, math.floor(tonumber(modal.preview.totalAbsorbLvGain or 0) or 0))
      local bonus = math.max(0, math.floor(tonumber(modal.preview.convertBonus or 0) or 0))
      previewGain = baseGain

      -- If conversion is available, the convert button already shows the gain.
      -- User requested showing this gain when hovering the convert button.
      if modal.preview.convertAvailable then
        if _spring.convertHovering then
          previewGain = baseGain + bonus
        elseif _spring.replaceHovering then
          previewGain = baseGain
        else
          showPreviewGain = false
        end
      end
    end

    local gainText = ""
    if showPreviewGain and previewGain > 0 then
      gainText = ' +' .. tostring(previewGain)
    end

    local cfgAbs = cfgText and cfgText.absorbLv or nil
    local absOffX = tonumber(cfgAbs and cfgAbs.x)
    if not absOffX then absOffX = nameOffX end
    local ax = x + px(absOffX * s)
    local ay
    local absY = tonumber(cfgAbs and cfgAbs.y)
    if absY then
      ay = drawY + px(absY * s)
    else
      local dy = tonumber(cfgAbs and cfgAbs.dyFromName)
      if not dy then dy = 2 end
      ay = titleY + nameH + px(dy * s)
    end
    
    if lvFont then love.graphics.setFont(lvFont) end
    love.graphics.setColor(0.9, 0.9, 0.9, 1 * alphaMul)
    
    -- Render text to a canvas first to ensure pixel-perfect scaling (like main menu buttons)
    local rawW = lvFont:getWidth(label)
    local rawH = lvFont:getHeight()
    local canvasW = math.ceil(rawW * lvScale)
    local canvasH = math.ceil(rawH * lvScale)
    
    -- Use a temporary canvas if available, or draw directly with nearest filter
    -- Since creating a canvas every frame is expensive, we'll use direct drawing with filter set to nearest
    -- which is how main menu buttons often handle scaling if not pre-rendered.
    -- However, to match "main menu buttons" crispness exactly, we ensure the font filter is nearest.
    lvFont:setFilter('nearest', 'nearest')
    
    -- Draw with integer coordinates for the scaled output
    love.graphics.print(label, math.floor(ax), math.floor(ay), 0, lvScale, lvScale)

    local tw = rawW * lvScale
    local th = rawH * lvScale
    
    -- Draw 'i' square icon (Pixel Art Style)
    local iconGap = 8
    local iconSize = math.floor(th * 0.9) -- slightly smaller than text height
    -- Ensure even size for better centering
    if iconSize % 2 ~= 0 then iconSize = iconSize + 1 end
    if iconSize < 14 then iconSize = 14 end
    
    -- Configurable offset for the icon
    local cfgIcon = cfgText and cfgText.infoIcon or nil
    local iconOffX = tonumber(cfgIcon and cfgIcon.dx) or 0
    local iconOffY = tonumber(cfgIcon and cfgIcon.dy) or 0
    
    local ix = math.floor(ax + tw + iconGap + iconOffX)
    local iy = math.floor(ay + (th - iconSize) / 2 + iconOffY)
    
    -- Pixel-art hover detection for the icon
    local isHovered = false
    local padLeft = 8
    local padRight = 0
    local padV = 2
    local hx, hy = ix - padLeft, iy - padV
    local hw, hh = iconSize + padLeft + padRight, iconSize + padV * 2
    if mx >= hx and mx <= hx + hw and my >= hy and my <= hy + hh then
      isHovered = true
    end

    -- Pixel-art box: fill with dark gray, 1px light gray border
    if isHovered then
      love.graphics.setColor(0.35, 0.35, 0.4, 0.95 * alphaMul)
    else
      love.graphics.setColor(0.2, 0.2, 0.2, 0.9 * alphaMul)
    end
    love.graphics.rectangle('fill', ix, iy, iconSize, iconSize)
    
    if isHovered then
      love.graphics.setColor(0.85, 0.85, 0.95, 1 * alphaMul)
    else
      love.graphics.setColor(0.6, 0.6, 0.6, 1 * alphaMul)
    end
    love.graphics.setLineWidth(1)
    -- Draw 1px border manually to ensure crispness
    love.graphics.rectangle('line', ix + 0.5, iy + 0.5, iconSize - 1, iconSize - 1)
    
    -- Draw 'i' using pixel rectangles instead of font for perfect pixel look
    -- 'i' shape: dot (2x2) + gap (1px) + body (2x(H-5))
    local dotSize = 2
    local gap = 2
    local bodyW = 2
    local bodyH = iconSize - 4 - dotSize - gap
    if bodyH < 2 then bodyH = 2 end
    
    -- Center horizontally
    local centerX = ix + math.floor(iconSize / 2) - math.floor(bodyW / 2)
    -- Center vertically: calculate total height of 'i' shape
    local totalIHeight = dotSize + gap + bodyH
    local startY_i = iy + math.floor((iconSize - totalIHeight) / 2)
    
    if isHovered then
      love.graphics.setColor(1.0, 1.0, 1.0, 1 * alphaMul)
    else
      love.graphics.setColor(0.9, 0.9, 0.9, 1 * alphaMul)
    end
    -- Dot
    love.graphics.rectangle('fill', centerX, startY_i, dotSize, dotSize)
    -- Body
    love.graphics.rectangle('fill', centerX, startY_i + dotSize + gap, bodyW, bodyH)

    -- Promotion Progress Bar (below Absorption Level)
    do
      local cfgBar = ui.imprintPanel and ui.imprintPanel.promotionBar
      local cfgP = ui.imprintPanel
      
      -- X offset (in base px), default 0 to align with slot list X
      local barOffX = 0
      if cfgBar and cfgBar.offsetX then
        barOffX = px((cfgBar.offsetX or 0) * s)
      end
      local barOffY = (cfgBar and cfgBar.offsetY)
      barOffY = tonumber(barOffY)
      if barOffY == nil then barOffY = 6 end
      barOffY = barOffY * s
      local barHeightCfg = 3 -- Thin bar height

      -- Calculate slot geometry early for the bar width/position
      local padX_bar = px(10 * s)
      local innerW_bar = px(w - padX_bar * 2)
      local slotListW_bar = innerW_bar
      local slotListX_bar = px(x + padX_bar)
      
      local cfgP = ui.imprintPanel
      if cfgP then
        local cfgW = tonumber(cfgP.slotW)
        if cfgW and cfgW > 0 then
          local desired = px(cfgW * s)
          desired = math.max(60, math.min(innerW_bar, desired))
          slotListW_bar = desired
          slotListX_bar = px(px(x + padX_bar) + (innerW_bar - slotListW_bar) * 0.5)
        end
        local cfgX = tonumber(cfgP.slotX)
        if cfgX then
          slotListX_bar = px(x + cfgX * s)
        end
      end
      
      if cfgBar and cfgBar.width then
        slotListW_bar = px(cfgBar.width * s)
      end

      local curRank = drawUnit.rank or 1
      local grade = (drawUnit.jackpot5th == true) and 'prism' or (drawUnit.grade or 'normal')
      local absorbLV = math.max(0, math.floor(tonumber(drawUnit and drawUnit.absorbLV or 0) or 0))
      
      local thresholds = Const.evolution.rankThresholds[grade]
      local nextThreshold = thresholds and thresholds[curRank + 1]
      local prevThreshold = 0
      if thresholds and thresholds[curRank] then
        prevThreshold = thresholds[curRank]
      end

      -- Prediction Logic
      local previewValue = 0
      if modalActive and modal and modal.preview then
        local baseGain = math.max(0, math.floor(tonumber(modal.preview.totalAbsorbLvGain or 0) or 0))
        local bonus = math.max(0, math.floor(tonumber(modal.preview.convertBonus or 0) or 0))
        
        if modal.preview.convertAvailable then
          if _spring.convertHovering then
            previewValue = baseGain + bonus
          elseif _spring.replaceHovering then
            previewValue = baseGain
          end
        else
          previewValue = baseGain
        end
      end

      local barW = slotListW_bar
      local barH = math.floor(barHeightCfg * s + 0.5)
      local barX_base = slotListX_bar + barOffX
      local barY = px(ay + th + barOffY)
      
      -- Align X with slots, remove barShift logic
      local barShift = 0
      local barX = barX_base
      local barW_draw = barW

      local fillC = cfgBar and cfgBar.fillColor or {0.2, 0.8, 0.4, 0.95}
      local predC = (cfgBar and cfgBar.previewColor) or fillC
      local bgC = cfgBar and cfgBar.bgColor or {0.05, 0.05, 0.05, 0.85}
      local brdC = cfgBar and cfgBar.borderColor or {0.6, 0.6, 0.6, 0.8}
      local accC = cfgBar and cfgBar.accentColor or {1, 1, 1, 0.15}
      
      -- Background Fill
      love.graphics.setColor(bgC[1], bgC[2], bgC[3], bgC[4] * alphaMul)
      love.graphics.rectangle('fill', barX, barY, barW_draw, barH)
      
      if nextThreshold then
        local range = nextThreshold - prevThreshold
        local curProgressVal = absorbLV - prevThreshold
        
        -- User request: if Rank 1 (prevThreshold == 0), don't count the first 1 as a block.
        if prevThreshold == 0 then
          range = math.max(1, nextThreshold - 1)
          curProgressVal = math.max(0, absorbLV - 1)
        end

        local progress = 0
        if range > 0 then
          progress = math.max(0, math.min(1, curProgressVal / range))
        end
        
        local innerH = barH
        local innerW = barW

        -- Fill
        if progress > 0 then
          local fw = innerW * progress
          if fw > 0 then
            love.graphics.setColor(fillC[1], fillC[2], fillC[3], fillC[4] * alphaMul)
            love.graphics.rectangle('fill', barX, barY, fw, innerH)

            -- Subtle bloom/glow
            local bloom = (cfgBar and cfgBar.bloom) or nil
            if bloom == nil or bloom.enabled ~= false then
              local bColor = (bloom and bloom.color) or predC or fillC
              local bAlpha = (bloom and bloom.alpha) or 0.16
              local bAmp = (bloom and bloom.pulseAmp) or 0.0
              local bHz = (bloom and bloom.pulseHz) or 0.0
              local bExpand = (bloom and bloom.expand) or 6
              local bLayers = math.max(1, math.floor((bloom and bloom.layers) or 12))
              local bSoft = (bloom and bloom.softness) or 2.4
              local wave = 1.0
              if bAmp > 0 and bHz > 0 then
                wave = 0.5 + 0.5 * math.sin(love.timer.getTime() * (math.pi * 2) * bHz)
              end
              local a = (bAlpha + bAmp * wave) * alphaMul
              local r = bColor[1] or 1
              local g = bColor[2] or 1
              local b = bColor[3] or 1
              local ca = bColor[4] or 1
              local prevMode, prevAlpha = love.graphics.getBlendMode()
              love.graphics.setBlendMode("add", "alphamultiply")
              local scale = s or 1
              local expandPx = bExpand * scale
              for i = 1, bLayers do
                local t = (i - 0.5) / bLayers
                local pad = expandPx * (t ^ 1.05)
                local falloff = math.exp(-t * bSoft)
                local la = a * falloff * 0.7
                love.graphics.setColor(r, g, b, ca * la)
                local rx = math.max(2, (innerH * 0.6) + pad)
                local ry = rx
                love.graphics.rectangle('fill', barX - pad, barY - pad, fw + pad * 2, innerH + pad * 2, rx, ry)
              end
              love.graphics.setBlendMode(prevMode or "alpha", prevAlpha or "alphamultiply")
            end
          end
        end

        -- Prediction Bar
        if previewValue > 0 then
          local pMin = (cfgBar and cfgBar.previewAlphaMin)
          local pMax = (cfgBar and cfgBar.previewAlphaMax)
          local pHz = (cfgBar and cfgBar.previewPulseHz)
          local pWhite = (cfgBar and cfgBar.previewWhiteMixMax)
          if pMin == nil then pMin = 0.0 end
          if pMax == nil then pMax = 0.95 end
          if pHz == nil then pHz = 1.6 end
          if pWhite == nil then pWhite = 1.0 end
          local wave = 0.5 + 0.5 * math.sin(love.timer.getTime() * (math.pi * 2) * pHz)
          local predAlpha = pMin + (pMax - pMin) * wave
          local predStartVal = math.max(0, curProgressVal)
          local predEndVal = math.max(0, curProgressVal + previewValue)
          
          local pxStart = math.floor(barX + (predStartVal / range) * innerW)
          local pxEnd = math.floor(barX + math.min(1, predEndVal / range) * innerW)
          local pw = pxEnd - pxStart
          
          if pw > 0 then
            local mix = math.max(0, math.min(1, pWhite * wave))
            local r = predC[1] + (1 - predC[1]) * mix
            local g = predC[2] + (1 - predC[2]) * mix
            local b = predC[3] + (1 - predC[3]) * mix
            love.graphics.setColor(r, g, b, predC[4] * predAlpha * alphaMul)
            love.graphics.rectangle('fill', pxStart, barY, pw, innerH)
            -- Thin outline to separate prediction from current fill
            love.graphics.setColor(1, 1, 1, 0.35 * predAlpha * alphaMul)
            love.graphics.rectangle('line', pxStart + 0.5, barY + 0.5, pw - 1, innerH - 1)
          end
        end
        
        -- Subtle Grid
          if range < 30 then
            local gC = (cfgBar and cfgBar.gridColor) or {0, 0, 0, 0.15}
            love.graphics.setColor(gC[1], gC[2], gC[3], gC[4] * alphaMul)
           for step=1, range-1 do
              local gx = math.floor(barX + (innerW / range) * step)
              love.graphics.rectangle('fill', gx, barY, 1, innerH)
           end
        end

        -- Text "absorbLV / nextThreshold"
        local pText = tostring(absorbLV) .. " / " .. tostring(nextThreshold)
        local pFont = getNameFont()
        if pFont then
          local oldF = love.graphics.getFont()
          love.graphics.setFont(pFont)
          local tScale = (cfgBar and cfgBar.textScale or 1.3)
          local tOffX = (cfgBar and cfgBar.textOffsetX or 0) * s
          local tOffY = (cfgBar and cfgBar.textOffsetY or 0) * s
          local tColor = (cfgBar and cfgBar.textColor or {1,1,1,1})
          
          local tw_p = pFont:getWidth(pText) * tScale
          local th_p = pFont:getHeight() * tScale
          local tx = math.floor(barX + tOffX)
          -- Move text slightly above the thin bar
          local ty = math.floor(barY + (barH - th_p) / 2 + tOffY - 4 * s)

          -- Fill
          love.graphics.setColor(tColor[1], tColor[2], tColor[3], tColor[4] * alphaMul)
          love.graphics.print(pText, tx, ty, 0, tScale, tScale)
          love.graphics.setFont(oldF)
        end
      else
        -- MAX
        -- Greyed-out bar when maxed
        love.graphics.setColor(0.35, 0.35, 0.35, 0.7 * alphaMul)
        love.graphics.rectangle('fill', barX, barY, barW_draw, barH)
        local pText = "MAX"
        local pFont = getNameFont()
        if pFont then
          local oldF = love.graphics.getFont()
          love.graphics.setFont(pFont)
          local tScale = (cfgBar and cfgBar.textScale or 1.3)
          local tOffX = (cfgBar and cfgBar.textOffsetX or 0) * s
          local tOffY = (cfgBar and cfgBar.textOffsetY or 0) * s
          local tColor = {0.9, 0.7, 0.2, 1}

          local tw_p = pFont:getWidth(pText) * tScale
          local th_p = pFont:getHeight() * tScale
          local tx = math.floor(barX + tOffX)
          local ty = math.floor(barY + (barH - th_p) / 2 + tOffY - 4 * s)

          -- Fill
          love.graphics.setColor(tColor[1], tColor[2], tColor[3], (tColor[4] or 1) * alphaMul)
          love.graphics.print(pText, tx, ty, 0, tScale, tScale)
          love.graphics.setFont(oldF)
        end
      end

      -- Stars under promotion bar (right-aligned), independent from tooltip
      do
        local unit = drawUnit
        if unit and not unit.isShadowMinion then
          local maxStars = 3
          if unit.grade == 'normal' then maxStars = 3
          elseif unit.grade == 'advanced' then maxStars = 3
          elseif unit.grade == 'rare' then maxStars = 3
          elseif unit.grade == 'legendary' then maxStars = 3
          elseif unit.grade == 'prism' then maxStars = 3
          else
            local evo = (Const and Const.evolution) or {}
            local m = evo.maxRankByGrade or {}
            maxStars = m[unit.grade or 'normal'] or 3
          end

          local rNow = tonumber(unit.rank or unit.star or 1) or 1
          if rNow < 1 then rNow = 1 elseif rNow > maxStars then rNow = maxStars end

          -- 7x7 pixel star mask (5-point star)
          local STAR = {
            {0,0,0,1,0,0,0},
            {0,0,1,1,1,0,0},
            {1,1,1,1,1,1,1},
            {0,1,1,1,1,1,0},
            {0,0,1,1,1,0,0},
            {0,1,1,0,1,1,0},
            {0,1,0,0,0,1,0},
          }

          local starPx = 7
          local scale = math.max(1, math.floor(1 * s + 0.5))
          local gap = 2 * scale
          local starW = starPx * scale
          local totalW = maxStars * starW + (maxStars - 1) * gap
          local starOffX = (cfgBar and cfgBar.starOffsetX or 0) * s
          local starOffY = (cfgBar and cfgBar.starOffsetY or 0) * s
          local sx0 = math.floor(barX + barW_draw - totalW + starOffX)
          local sy0 = math.floor(barY + barH + 3 * s + starOffY)

          local function drawPixelStar(x0, y0, filled, a)
            local aa = filled and a or (a * 0.22)
            love.graphics.setColor(1, 1, 1, aa)
            for yy = 1, 7 do
              local row = STAR[yy]
              for xx = 1, 7 do
                if row[xx] == 1 then
                  local px = x0 + (xx - 1) * scale
                  local py = y0 + (yy - 1) * scale
                  love.graphics.rectangle('fill', px, py, scale, scale)
                end
              end
            end
          end

          local a = alphaMul
          for i = 1, maxStars do
            local x = sx0 + (i - 1) * (starW + gap)
            drawPixelStar(x, sy0, (i <= rNow), a)
          end
          love.graphics.setColor(1,1,1,1)
        end
      end
      
      -- Simple Border
      love.graphics.setColor(brdC[1], brdC[2], brdC[3], brdC[4] * 0.5 * alphaMul)
      love.graphics.setLineWidth(1)
      love.graphics.rectangle('line', barX + 0.5, barY + 0.5, barW_draw - 1, barH - 1)
    end

    -- Draw gain text to the right of the icon
    if gainText ~= "" then
      local gx = ix + iconSize + 6
      local gy = ay
      love.graphics.setColor(0.9, 0.9, 0.9, 1 * alphaMul)
      love.graphics.print(gainText, math.floor(gx), math.floor(gy), 0, lvScale, lvScale)
    end
    
    -- Update hit rect to ONLY include the icon
    -- Expand hit area to the left to cover the gap, but keep right side tight.
    M._absorbLvRect = { 
      x = hx, 
      y = hy, 
      w = hw, 
      h = hh 
    }
    M._absorbLvAnchor = { x = ix, y = iy, w = iconSize, h = iconSize }
    
    if isHovered then
      M._hoveredAbsorbIcon = { stats = M.getAbsorbLvStats(drawUnit), anchor = M._absorbLvAnchor }
    end
    
    if ui.font then love.graphics.setFont(ui.font) end
  end

  -- Absorb modal: show preview summary and confirm/convert buttons
  if modalActive and modal and modal.preview then
    local pv = modal.preview
    local fontH = layoutFontHeight(font, 12)
    local sumX = titleX
    local sumY = titleY + fontH * 2 + px(6 * s)

    -- Summary text
    do
      local gain = math.max(0, math.floor(tonumber(pv.totalAbsorbLvGain or 0) or 0))
      local line1 = '흡수 결과: 흡수 LV +' .. tostring(gain)
      if pv.convertAvailable and pv.convertBonus then
        local b = math.max(0, math.floor(tonumber(pv.convertBonus) or 0))
        line1 = line1 .. ' (전환 +' .. tostring(b) .. ')'
      end
      -- love.graphics.setColor(0.85, 0.85, 0.85, 1 * alphaMul)
      -- love.graphics.print(line1, sumX, sumY)
    end

    do
      local incoming = pv.incomingImprint
      local act = pv.action or { kind = 'none' }
      local label = '각인: 변화 없음'
      if incoming then
        local rarityKey = incoming.rarity
        local rarityLbl = (Const and Const.unitGrades and Const.unitGrades.labels and Const.unitGrades.labels[rarityKey]) or rarityKey or ''
        if rarityLbl ~= '' then rarityLbl = '(' .. tostring(rarityLbl) .. ')' end
        local nameWithLv = tostring(incoming.name or incoming.id or '각인') .. " " .. getRomanNumeral(incoming.level or 1)
        if act.kind == 'insert' then
          label = '각인 획득: ' .. nameWithLv .. rarityLbl
        elseif act.kind == 'replace' then
          label = '각인 교체: ' .. nameWithLv .. rarityLbl .. ' (슬롯 선택)'
        elseif act.kind == 'upgradeLevel' then
          local curLv = tonumber(act.curLevel) or 1
          local toLv = tonumber(act.toLevel) or (curLv + 1)
          if toLv < 1 then toLv = 1 end
          local step = ' (Lv.' .. tostring(curLv) .. '→Lv.' .. tostring(toLv) .. ')'
          label = '각인 업그레이드: ' .. nameWithLv .. step
        elseif act.kind == 'max' then
          label = '각인 최대: ' .. nameWithLv .. rarityLbl
        else
          label = '각인 유지: ' .. nameWithLv .. rarityLbl
        end
      end
      -- love.graphics.setColor(0.75, 0.75, 0.75, 1 * alphaMul)
      -- love.graphics.print(label, sumX, sumY + fontH + px(2 * s))
    end

    -- Confirm/Convert buttons
    -- - If we can insert into empty slot(s): per-slot '확인' buttons are drawn in the slot list below.
    -- - If replacement choice is required (slots full): show only '흡수 LV로 전환' (no confirm) as an alternative.
    -- - If upgrade is possible: show the specific upgrade button next to the slot (drawn below).
    -- - Otherwise (max/keep): show '확인' (and optional convert) next to the Absorb LV line.
    if (not pv.needsChoice) or (pv.needsChoice and pv.convertAvailable) then
      if pv.convertAvailable then
        local b = math.max(0, math.floor(tonumber(pv.convertBonus or 0) or 0))
        local baseGain = math.max(0, math.floor(tonumber(pv.totalAbsorbLvGain or 0) or 0))
        local total = baseGain + b
        local label = lang.getText('imprint_convert_prefix', _G.currentGameLang or 'ko') .. tostring(total)
        M._previewConvertInfo = { label = label }
      end
    end
  end

  
  -- Determine max slots (prefer entity field, otherwise derive from grade)
  local grade = drawUnit.grade or 'normal'
  if drawUnit.jackpot5th == true then grade = 'prism' end
  local maxSlots = drawUnit.maxImprintSlots
  if not maxSlots then
    maxSlots = (Const and Const.imprint and Const.imprint.slots and Const.imprint.slots[grade]) or 1
  end
  maxSlots = math.max(1, math.min(5, math.floor(tonumber(maxSlots) or 1)))
  local imprints = drawUnit.imprints or {}

  -- Prepare display list with prediction
  local displayImprints = {}
  for si = 1, maxSlots do
    displayImprints[si] = imprints[si]
    if displayImprints[si] then
      hydrateImprint(displayImprints[si])
    end
  end

  local predictedIndex = nil
  if opts and opts.predictionSource then
    local predImp = getImprintFromUnit(opts.predictionSource)
    if predImp then
      local hasIt = false
      for si = 1, maxSlots do
        local v = displayImprints[si]
        if v and v.id == predImp.id then hasIt = true; break end
      end

      -- Optional: support future replacement previews via opts.predictionSlot.
      local forceSlot = opts.predictionSlot
      if type(forceSlot) ~= 'number' then forceSlot = tonumber(forceSlot) end
      if not hasIt then
        local slot = nil
        if forceSlot and forceSlot >= 1 and forceSlot <= maxSlots then
          slot = forceSlot
        else
          for si = 1, maxSlots do
            if displayImprints[si] == nil then slot = si; break end
          end
        end
        if slot then
          local entry = cloneTable(predImp)
          entry._isPrediction = true
          displayImprints[slot] = entry
          predictedIndex = slot
        end
      end
    end
  end

  local padX = px(10 * s)
  -- Slightly tighter vertical padding to reduce description clipping (notably on prism units).
  -- Increased from 34 to 52 to accommodate the new promotion progress bar.
  local padYTop = px(52 * s)
  local padYBot = px(8 * s)
  local gapY = px(3 * s)
  local innerX = px(x + padX)
  local innerY = px(drawY + padYTop)
  local innerW = px(w - padX * 2)
  local innerH = px(h - padYTop - padYBot)
  if innerW <= 1 or innerH <= 1 then return end

  -- Allow configuring the slot list geometry
  local slotListX = innerX
  local slotListW = innerW
  local slotListY = innerY
  local slotListH = innerH

  do
    local cfg = ui.imprintPanel
    if cfg then
      -- Width
      local cfgW = tonumber(cfg.slotW)
      if cfgW and cfgW > 0 then
        local desired = px(cfgW * s)
        desired = math.max(60, math.min(innerW, desired))
        slotListW = desired
        -- Default center
        slotListX = px(innerX + (innerW - slotListW) * 0.5)
      end
      
      -- X Position (override centering)
      local cfgX = tonumber(cfg.slotX)
      if cfgX then
        slotListX = px(x + cfgX * s)
      end

      -- Y Position
      local cfgY = tonumber(cfg.slotY)
      if cfgY then
        slotListY = px(drawY + cfgY * s)
      end

      -- Height
      local cfgH = tonumber(cfg.slotH)
      if cfgH and cfgH > 0 then
        slotListH = px(cfgH * s)
      end
    end
  end

  -- Slot sizing policy:
  -- Use uniform height for all slots (locked and unlocked) based on sprite or fixed size.
  -- The user requested uniform size for locked and active slots.
  local totalRows = 5
  local unlockedRows = math.max(1, math.min(totalRows, maxSlots or 1))
  
  -- Load slot background sprite
  if not M._slotBgImage then
    local path = 'src/sprites/background/mainbackground/Imprintslot.png'
    local ok, img = pcall(love.graphics.newImage, path)
    if ok and img then
      img:setFilter('nearest', 'nearest')
      M._slotBgImage = img
      
      -- Calculate trimmed width (excluding alpha)
      local okData, data = pcall(love.image.newImageData, path)
      if okData and data then
        local iw, ih = data:getDimensions()
        local minX, maxX = iw, 0
        for iy = 0, ih - 1 do
          for ix = 0, iw - 1 do
            local _, _, _, a = data:getPixel(ix, iy)
            if a > 0 then
              if ix < minX then minX = ix end
              if ix > maxX then maxX = ix end
            end
          end
        end
        if maxX >= minX then
          M._slotTrimmedW = maxX - minX + 1
          M._slotTrimmedOffsetX = minX
        else
          M._slotTrimmedW = iw
          M._slotTrimmedOffsetX = 0
        end
      end
    end
  end

  -- Load gain background sprite
  if not M._gainBgImage then
    local path = 'src/sprites/background/mainbackground/Imprintgainbackground.png'
    local ok, img = pcall(love.graphics.newImage, path)
    if ok and img then
      img:setFilter('nearest', 'nearest')
      M._gainBgImage = img
    end
  end

  -- Load cancel button sprite
  if not M._cancelBtnImage then
    local path = 'src/sprites/background/button/cancelbutton.png'
    local ok, img = pcall(love.graphics.newImage, path)
    if ok and img then
      img:setFilter('nearest', 'nearest')
      M._cancelBtnImage = img
    end
  end

  -- Load upgrade button sprite
  if not M._upgradeBtnImage then
    local path = 'src/sprites/background/button/imprintupgrade.png'
    local ok, img = pcall(love.graphics.newImage, path)
    if ok and img then
      img:setFilter('nearest', 'nearest')
      M._upgradeBtnImage = img
    end
  end

  -- Load confirm button sprite
  if not M._confirmBtnImage then
    local path = 'src/sprites/background/button/imprintconfirm.png'
    local ok, img = pcall(love.graphics.newImage, path)
    if ok and img then
      img:setFilter('nearest', 'nearest')
      M._confirmBtnImage = img
    end
  end

  -- Load change button sprite
  if not M._changeBtnImage then
    local path = 'src/sprites/background/button/imprintchange.png'
    local ok, img = pcall(love.graphics.newImage, path)
    if ok and img then
      img:setFilter('nearest', 'nearest')
      M._changeBtnImage = img
    end
  end

  -- Load locked icon sprite
  if not M._lockedIconImage then
    local path = 'src/sprites/icons/imprinticons/00locked.png'
    local ok, img = pcall(love.graphics.newImage, path)
    if ok and img then
      img:setFilter('nearest', 'nearest')
      M._lockedIconImage = img
    end
  end
  
  local slotBgImg = M._slotBgImage
  local slotTrimmedW = M._slotTrimmedW or (slotBgImg and slotBgImg:getWidth()) or slotListW
  local slotTrimmedOffsetX = M._slotTrimmedOffsetX or 0
  local slotHeight = 40 -- fallback
  if slotBgImg then
    slotHeight = slotBgImg:getHeight()
  end
  
  -- Apply scale
  -- User requested 1x sprite draw.
  -- Assuming the sprite is already sized correctly for the display (pre-scaled).
  -- So we use the raw image height.
  if not slotBgImg then
    slotHeight = math.floor(slotHeight * s + 0.5)
  end
  
  -- Override gapY as requested (configurable)
  gapY = 3
  if ui.imprintPanel and ui.imprintPanel.slotGap then
    gapY = tonumber(ui.imprintPanel.slotGap) or 3
  end

  local startY = slotListY

  -- Reset hit regions each frame
  M._hit = { active = false }

  local modalPreview = (modalActive and modal and modal.preview) or nil
  local modalActKind = (modalPreview and modalPreview.action and modalPreview.action.kind) or nil

  -- Update upgrade button scale (return to 0.8 if not explicitly set in loop)
  if not (modalActive and modalActKind == 'upgradeLevel') then
    _spring.upgradeBtnScale = _spring.upgradeBtnScale + (0.8 - _spring.upgradeBtnScale) * math.min(1, dt * 15)
  end

  if modalActive then
    M._modalHit.active = true
    M._modalHit.buttons = M._modalHit.buttons or {}
    M._modalHit.arrows = M._modalHit.arrows or {}
  end
  
  -- Configurable offset for slot background
  local bgOffX = 0
  local bgOffY = 0
  if ui.imprintPanel and ui.imprintPanel.slotBg then
    bgOffX = tonumber(ui.imprintPanel.slotBg.offsetX or 0)
    bgOffY = tonumber(ui.imprintPanel.slotBg.offsetY or 0)
  end

  -- Configurable offset for upgrade button
  local upOffX = -9
  local upOffY = 14
  if ui.imprintPanel and ui.imprintPanel.upgradeBtn then
    upOffX = tonumber(ui.imprintPanel.upgradeBtn.offsetX or 0)
    upOffY = tonumber(ui.imprintPanel.upgradeBtn.offsetY or 0)
  end

  for i = 1, 5 do
    local slotY = startY
    startY = startY + slotHeight + gapY
    
    local imprint = (i <= maxSlots) and displayImprints[i] or nil
    local isLocked = (i > maxSlots)
    local isEmpty = (imprint == nil)
    
    -- Hover detection: only if not locked and not empty
    local hovering = false
    local sw = slotBgImg and slotBgImg:getWidth() or slotListW
    local sh = slotHeight
    if not isLocked and not isEmpty then
      local rx = slotListX + bgOffX
      local ry = slotY + bgOffY
      if mx >= rx and mx <= rx + sw and my >= ry and my <= ry + sh then
        hovering = true
      end
    end
    
    -- Update scale
    _spring.slotScales[i] = _spring.slotScales[i] or 1.0
    local targetScale = hovering and 1.15 or 1.0
    _spring.slotScales[i] = _spring.slotScales[i] + (targetScale - _spring.slotScales[i]) * math.min(1, dt * 12)
    
    -- Apply impact pop to scale (subtle)
    local impact = (drawUnit == _spring.blinkUnit) and (_spring.impactScales[i] or 0) or 0
    local scale = _spring.slotScales[i] + impact * 0.1
    local floatY = (drawUnit == _spring.blinkUnit) and (_spring.floatOffsets[i] or 0) or 0
    
    -- Prepare tooltip coordinate calculation
    local function setHoveredSlot(idx, imp, pPreview)
      local ttScale = 1.15 -- Lock to max scale for stability
      local tsw = slotBgImg and slotBgImg:getWidth() or slotListW
      local tsh = slotHeight
      local tcx = slotListX + bgOffX + tsw / 2
      local tcy = slotY + bgOffY + tsh / 2 + floatY
      local trx = slotListX + bgOffX + slotTrimmedOffsetX
      local try = slotY + bgOffY + floatY
      local tsx = tcx + (trx - tcx) * ttScale
      local tsy = tcy + (try - tcy) * ttScale

      -- When hovering the upgrade button (preview), use the unscaled X and Width.
      -- When hovering the slot itself, use the expanded (scaled) X and Width.
      local finalX = pPreview and trx or tsx
      local finalW = pPreview and slotTrimmedW or (slotTrimmedW * ttScale)

      M._hoveredSlot = {
        index = idx,
        imprint = imp,
        x = finalX,
        y = tsy,
        w = finalW,
        h = tsh * ttScale,
        scale = scale,
        tooltipScale = ttScale,
        previewUpgrade = pPreview or false
      }
    end

    if hovering then
      setHoveredSlot(i, imprint, false)
    end

    love.graphics.push()
    -- Apply float offset to the entire coordinate system for this slot (including upgrade button)
    love.graphics.translate(0, floatY)

    -- Draw Action Buttons (Upgrade / Confirm / Replace)
    -- Z-order: behind slot content
    local actionBtnImg = nil
    local actionKind = nil
    
    if modalActive and not isLocked then
      if modalActKind == 'upgradeLevel' then
        if i == (modalPreview.action and modalPreview.action.slot) then
          actionBtnImg = M._upgradeBtnImage
          actionKind = 'upgrade'
        end
      elseif modalActKind == 'insert' and imprint == nil then
        actionBtnImg = M._confirmBtnImage
        actionKind = 'insert'
      elseif (modalPreview and modalPreview.needsChoice) and imprint then
        actionBtnImg = M._changeBtnImage
        actionKind = 'replace'
      end
    end

    if actionBtnImg and actionKind then
      local uw, uh = actionBtnImg:getDimensions()
      -- Position: same Y as slot, X to the right of the slot background
      local ux = slotListX + bgOffX + sw + math.floor(4 * s + 0.5) + math.floor(upOffX * s + 0.5)
      local uy = slotY + math.floor((slotHeight - uh) / 2 + 0.5) + math.floor(upOffY * s + 0.5)
      
      -- Hover detection
      local btnHover = false
      if mx >= ux and mx <= ux + uw and my >= uy and my <= uy + uh then
        btnHover = true
      end
      
      local targetBtnScale = 0.8
      local isPressed = false
      if actionKind == 'upgrade' then
        isPressed = _spring.upgradeBtnPressed and M._upgradeSlot == i
      elseif actionKind == 'replace' then
        isPressed = _spring.changeBtnPressed and M._changeSlot == i
      else
        isPressed = _spring.confirmBtnPressed and M._confirmSlot == i
      end

      if isPressed then
        targetBtnScale = 0.7 -- Pressed state
      elseif btnHover then
        targetBtnScale = 0.95 -- Hover state
        if actionKind == 'upgrade' and imprint then
          setHoveredSlot(i, imprint, true)
        elseif actionKind == 'replace' and imprint then
          _spring.replaceHoveringNext = true
          setHoveredSlot(i, imprint, false)
        end
      end

      _spring.actionBtnScales[i] = _spring.actionBtnScales[i] or 0.8
      _spring.actionBtnScales[i] = _spring.actionBtnScales[i] + (targetBtnScale - _spring.actionBtnScales[i]) * math.min(1, dt * 15)
      local currentScale = _spring.actionBtnScales[i]
      
      love.graphics.push()
      love.graphics.translate(ux + uw/2, uy + uh/2)
      love.graphics.scale(currentScale, currentScale)
      love.graphics.translate(-(ux + uw/2), -(uy + uh/2))
      
      love.graphics.setColor(1, 1, 1, 1 * alphaMul)
      love.graphics.draw(actionBtnImg, ux, uy)
      love.graphics.pop()

      -- Register hit region
      -- Use scaled dimensions for hit detection to match visual size
      local hitW = uw * currentScale
      local hitH = uh * currentScale
      local hitX = ux + (uw - hitW) / 2
      local hitY = uy + (uh - hitH) / 2
      local btnR = { x = hitX, y = hitY, w = hitW, h = hitH, kind = actionKind, slot = i }
      table.insert(M._modalHit.buttons, btnR)
    end

    love.graphics.push()
    local cx = slotListX + bgOffX + sw / 2
    local cy = slotY + bgOffY + sh / 2
    -- Scale around the center of the slot
    love.graphics.translate(cx, cy)
    
    local finalScale = scale
    love.graphics.scale(finalScale, finalScale)
    love.graphics.translate(-cx, -cy)

    -- Draw Content First (Behind Background) if requested
    -- The user requested: "각 유닛들 각인의 아이콘이 원본 크기로 그리고 해당 각인 슬롯 스프라이트보다 zorder를 뒤로 그리게 해줘"
    -- So we draw the icon first.
    
    if i <= maxSlots then
      -- Normal (single-column) slot rendering
      -- Draw icon at original size (1x) behind the slot background
      if imprint and imprint.icon and not imprint._isPrediction then
        local iconImg = getIconImage(M, imprint.icon)
        if iconImg then
          local iw, ih = iconImg:getDimensions()
          -- Center vertically in the slot, align left with some padding
          -- Use config offset if available
          local iOffX = 4
          local iOffY = 0
          if ui.imprintPanel and ui.imprintPanel.iconOffset then
             iOffX = tonumber(ui.imprintPanel.iconOffset.x) or 4
             iOffY = tonumber(ui.imprintPanel.iconOffset.y) or 0
          end
          
          local iconX = slotListX + math.floor(iOffX * s + 0.5)
          local iconY = slotY + math.floor((slotHeight - ih) / 2) + math.floor(iOffY * s + 0.5)
          
          love.graphics.setColor(1, 1, 1, 1 * alphaMul)
          love.graphics.draw(iconImg, iconX, iconY)
        end
      end
    else
      -- Locked slot: Draw locked icon
      local lockImg = M._lockedIconImage
      if lockImg then
        local iw, ih = lockImg:getDimensions()
        local iOffX = 4
        local iOffY = 0
        if ui.imprintPanel and ui.imprintPanel.iconOffset then
           iOffX = tonumber(ui.imprintPanel.iconOffset.x) or 4
           iOffY = tonumber(ui.imprintPanel.iconOffset.y) or 0
        end
        
        local iconX = slotListX + math.floor(iOffX * s + 0.5)
        local iconY = slotY + math.floor((slotHeight - ih) / 2) + math.floor(iOffY * s + 0.5)
        
        -- Grey out effect (dimmed to match locked slot background)
        love.graphics.setColor(0.5, 0.5, 0.5, 1 * alphaMul)
        love.graphics.draw(lockImg, iconX, iconY)
      end
    end

    -- Draw Slot Background (On Top of Icon)
    if slotBgImg then
      -- Robust rarity check: case-insensitive and handles 'R' as rare
      local r = imprint and tostring(imprint.rarity or ''):lower()
      local isAdvanced = (r == 'advanced')
      local isRare = (r == 'rare' or r == 'r')
      local isLegendary = (r == 'legendary' or r == 'legend' or r == 'l')
      local isPrism = (r == 'prism' or r == 'p')
      
      local sh_adv = isAdvanced and getAdvancedSlotShader()
      local sh_rare = isRare and getRareSlotShader()
      local sh_legend = isLegendary and getLegendarySlotShader()
      local sh_prism = isPrism and getPrismSlotShader()
      local activeShader = sh_adv or sh_rare or sh_legend or sh_prism

      if i <= maxSlots then
        love.graphics.setColor(1, 1, 1, 1 * alphaMul)
      else
        -- Locked slots: Greyout effect (dimmed)
        love.graphics.setColor(0.5, 0.5, 0.5, 1 * alphaMul)
      end
      
      if activeShader then 
        if isPrism and activeShader:hasUniform('u_time') then
          local st = activeShader
          local function safeSend(name, value)
              if st:hasUniform(name) then st:send(name, value) end
          end
          safeSend('u_time', love.timer.getTime() % 10000)
          safeSend('u_uiBase', {62/255, 53/255, 70/255})
          safeSend('u_dir', {1.0, 0.4})
          safeSend('u_cycle', 4.0)
          safeSend('u_scale', 2.0)
          safeSend('u_grainScale', 3.0)
          safeSend('u_grainAmp', 0.2)
          safeSend('u_filmFreq', 2.0)
          safeSend('u_filmAmp', 0.25)
          safeSend('u_specular', 0.5)
          safeSend('u_fresnelPow', 2.5)
          safeSend('u_colorGain', 1.8)
          safeSend('u_saturation', 1.5)
          safeSend('u_mixBP', 0.32)
        end
        love.graphics.setShader(activeShader) 
      end
      -- Draw sprite at configured offset, scale 1.0
      love.graphics.draw(slotBgImg, slotListX + bgOffX, slotY + bgOffY, 0, 1, 1)
      if activeShader then love.graphics.setShader() end

      -- Blink effect for upgrade preview (Additive Pulse)
      if M._hoveredSlot and M._hoveredSlot.index == i and M._hoveredSlot.previewUpgrade then
        love.graphics.setBlendMode('add')
        local blinkAlpha = (0.5 + 0.5 * math.sin(love.timer.getTime() * 15)) * 0.4
        love.graphics.setColor(1, 1, 1, blinkAlpha * alphaMul)
        if activeShader then love.graphics.setShader(activeShader) end
        love.graphics.draw(slotBgImg, slotListX + bgOffX, slotY + bgOffY, 0, 1, 1)
        if activeShader then love.graphics.setShader() end
        love.graphics.setBlendMode('alpha')
      end

      -- AAA Glow/Shine Effect
      if impact > 0 then
        love.graphics.setBlendMode('add')
        -- Outer soft glow
        love.graphics.setColor(1, 0.9, 0.5, impact * 0.4 * alphaMul)
        for off = 1, 3 do
          local s_off = 1 + off * 0.02 * impact
          if activeShader then love.graphics.setShader(activeShader) end
          love.graphics.draw(slotBgImg, slotListX + bgOffX + sw/2, slotY + bgOffY + sh/2, 0, s_off, s_off, sw/2, sh/2)
          if activeShader then love.graphics.setShader() end
        end
        -- Inner sharp flash
        love.graphics.setColor(1, 1, 1, impact * 0.8 * alphaMul)
        if activeShader then love.graphics.setShader(activeShader) end
        love.graphics.draw(slotBgImg, slotListX + bgOffX, slotY + bgOffY, 0, 1, 1)
        if activeShader then love.graphics.setShader() end
        love.graphics.setBlendMode('alpha')
      end

      -- Blink effect for new imprint (Additive Pulse)
      if _spring.blinkSlot == i and drawUnit == _spring.blinkUnit then
        local isVisible = math.abs(_spring.x - hiddenX) > 2
        if isVisible then
          local pulseSpeed = 8
          local pulseIntensity = 0.3
          if _spring.blinkTimer > 0 then
            pulseSpeed = 15
            pulseIntensity = 0.5
          end
          
          love.graphics.setBlendMode('add')
          local blinkAlpha = (0.5 + 0.5 * math.sin(now * pulseSpeed)) * pulseIntensity
          love.graphics.setColor(1, 0.9, 0.6, blinkAlpha * alphaMul)
          if activeShader then love.graphics.setShader(activeShader) end
          love.graphics.draw(slotBgImg, slotListX + bgOffX, slotY + bgOffY, 0, 1, 1)
          if activeShader then love.graphics.setShader() end
          love.graphics.setBlendMode('alpha')
        end
      end
    else
      -- Fallback if image fails to load
      local r = imprint and tostring(imprint.rarity or ''):lower()
      local isAdvanced = (r == 'advanced')
      local isRare = (r == 'rare' or r == 'r')
      local isLegendary = (r == 'legendary' or r == 'legend' or r == 'l')
      local isPrism = (r == 'prism' or r == 'p')
      
      if i <= maxSlots then
        if isPrism then
          love.graphics.setColor(90/255, 40/255, 120/255, 1 * alphaMul)
        elseif isLegendary then
          love.graphics.setColor(110/255, 85/255, 50/255, 1 * alphaMul)
        elseif isRare then
          love.graphics.setColor(53/255, 75/255, 107/255, 1 * alphaMul)
        elseif isAdvanced then
          love.graphics.setColor(40/255, 77/255, 48/255, 1 * alphaMul)
        else
          love.graphics.setColor(0.2, 0.2, 0.2, 1 * alphaMul)
        end
      else
        love.graphics.setColor(0.1, 0.1, 0.1, 0.5 * alphaMul)
      end
      love.graphics.rectangle('fill', slotListX, slotY, slotListW, slotHeight)
      
      -- AAA Glow/Shine Effect for Fallback
      if impact > 0 then
        love.graphics.setBlendMode('add')
        love.graphics.setColor(1, 0.9, 0.5, impact * 0.6 * alphaMul)
        love.graphics.rectangle('fill', slotListX - 2, slotY - 2, slotListW + 4, slotHeight + 4)
        love.graphics.setBlendMode('alpha')
      end

      -- Blink effect for fallback (Additive Pulse)
      if _spring.blinkSlot == i and drawUnit == _spring.blinkUnit then
        local isVisible = math.abs(_spring.x - hiddenX) > 2
        if isVisible then
          local pulseSpeed = 8
          local pulseIntensity = 0.3
          if _spring.blinkTimer > 0 then
            pulseSpeed = 15
            pulseIntensity = 0.5
          end

          love.graphics.setBlendMode('add')
          local blinkAlpha = (0.5 + 0.5 * math.sin(now * pulseSpeed)) * pulseIntensity
          love.graphics.setColor(1, 0.9, 0.6, blinkAlpha * alphaMul)
          love.graphics.rectangle('fill', slotListX, slotY, slotListW, slotHeight)
          love.graphics.setBlendMode('alpha')
        end
      end

      if isAdvanced then
        love.graphics.setColor(74/255, 142/255, 89/255, 1 * alphaMul)
      else
        love.graphics.setColor(0.3, 0.3, 0.3, 1 * alphaMul)
      end
      local oldLw = love.graphics.getLineWidth()
      love.graphics.setLineWidth(1)
      love.graphics.rectangle('line', slotListX + 0.5, slotY + 0.5, slotListW - 1, slotHeight - 1)
      love.graphics.setLineWidth(oldLw)
    end
    
    if i <= maxSlots then
      -- Compare rendering when this slot is the predicted change.
      if imprint and imprint._isPrediction then
        local before = imprints[i]
        local after = imprint

        local t = love.timer.getTime()
        local blink = 0.6 + 0.4 * math.abs(math.sin(t * 6))

        local slotPadX = math.floor(4 * s + 0.5)
        local midGap = math.floor(4 * s + 0.5)
        local fontH = layoutFontHeight(font, math.floor(12 * s + 0.5))
        local nameLineH = math.max(1, math.floor(fontH + 2 * s + 0.5))
        -- Slightly tighter desc leading to reduce clipping on long descriptions (notably prism units)
        local descLineH = math.max(1, fontH + math.max(1, math.floor(5 * s + 0.5)))

        local colW = math.floor((slotListW - slotPadX * 2 - midGap) / 2)
        if colW < 10 then colW = 10 end
        local leftX = slotListX + slotPadX
        local rightX = leftX + colW + midGap

        local iconSize = math.floor(18 * s + 0.5)
        local maxIcon = math.floor(slotHeight - math.floor(8 * s + 0.5))
        if iconSize > maxIcon then iconSize = maxIcon end
        if iconSize < 10 then iconSize = 10 end

        local iconY = slotY + math.floor(4 * s + 0.5)
        local textY = iconY
        local descY = textY + nameLineH
        local descW = colW - (iconSize + math.floor(4 * s + 0.5))
        if descW < 10 then descW = 10 end

        -- If the panel is too narrow for two columns, switch to a stacked before/after layout.
        local minDescW = math.floor(90 * s + 0.5)
        local useStacked = (descW < minDescW)

        if useStacked then
          local rowGap = math.floor(6 * s + 0.5)
          local rowPadY = math.floor(6 * s + 0.5)
          local rowH = math.floor((slotHeight - rowPadY * 2 - rowGap) / 2)
          if rowH < math.floor(14 * s + 0.5) then rowH = math.floor(14 * s + 0.5) end
          local row1Y = slotY + rowPadY
          local row2Y = row1Y + rowH + rowGap
          local iconSizeRow = math.min(iconSize, rowH)
          local iconY1 = row1Y
          local iconY2 = row2Y

          -- Divider (horizontal)
          do
            local oldLw = love.graphics.getLineWidth()
            love.graphics.setLineWidth(1)
            love.graphics.setColor(0.25, 0.25, 0.25, 1 * alphaMul)
            local yy = row1Y + rowH + math.floor(rowGap / 2)
            love.graphics.line(slotListX + 2, yy + 0.5, slotListX + slotListW - 2, yy + 0.5)
            love.graphics.setLineWidth(oldLw)
          end

          local textX = slotListX + slotPadX + iconSizeRow + math.floor(4 * s + 0.5)
          local textW = slotListX + slotListW - slotPadX - textX
          if textW < 10 then textW = 10 end
          local maxLines = maxLineCountForHeight((rowH - nameLineH), descLineH)

          -- BEFORE (top)
          drawIcon(M, before and before.icon, slotListX + slotPadX, iconY1, iconSizeRow, 1 * alphaMul)
          local _cgl = _G.currentGameLang or 'ko'
          love.graphics.setColor(0.6, 0.6, 0.6, 1 * alphaMul)
          love.graphics.print(before and lang.getImprintName(before.id, before.name, _cgl) or 'Empty', textX, row1Y)
          love.graphics.setColor(0.85, 0.85, 0.85, 1 * alphaMul)
          
          local bShortIcon = before and M.getShortIconImage(M, before.id)
          local bTextX = textX
          if bShortIcon then
            local siw, sih = bShortIcon:getDimensions()
            love.graphics.setColor(1, 1, 1, 1 * alphaMul)
            love.graphics.draw(bShortIcon, bTextX, row1Y + nameLineH + math.floor((descLineH - sih) / 2))
            bTextX = bTextX + siw + math.floor(2 * s + 0.5)
          end
          love.graphics.setColor(0.85, 0.85, 0.85, 1 * alphaMul)
          drawWrappedText(font, before and lang.getImprintShortDesc(before.id, before.shortDesc, _cgl) or '', bTextX, row1Y + nameLineH, textW - (bTextX - textX), descLineH, maxLines)

          -- AFTER (bottom)
          drawIcon(M, after and after.icon, slotListX + slotPadX, iconY2, iconSizeRow, 1 * alphaMul)
          love.graphics.setColor(0.4, 1.0, 0.4, blink * alphaMul)
          love.graphics.print(after and lang.getImprintName(after.id, after.name, _cgl) or 'Empty', textX, row2Y)
          love.graphics.setColor(0.9, 0.9, 0.9, 1 * alphaMul)
          
          local aShortIcon = after and M.getShortIconImage(M, after.id)
          local aTextX = textX
          if aShortIcon then
            local siw, sih = aShortIcon:getDimensions()
            love.graphics.setColor(1, 1, 1, 1 * alphaMul)
            love.graphics.draw(aShortIcon, aTextX, row2Y + nameLineH + math.floor((descLineH - sih) / 2))
            aTextX = aTextX + siw + math.floor(2 * s + 0.5)
          end
          love.graphics.setColor(0.9, 0.9, 0.9, 1 * alphaMul)
          drawWrappedText(font, after and lang.getImprintShortDesc(after.id, after.shortDesc, _cgl) or '', aTextX, row2Y + nameLineH, textW - (aTextX - textX), descLineH, maxLines)
        else
          -- Center divider (thin)
          do
            local oldLw = love.graphics.getLineWidth()
            love.graphics.setLineWidth(1)
            love.graphics.setColor(0.25, 0.25, 0.25, 1 * alphaMul)
            local cx = slotListX + math.floor(slotListW / 2)
            love.graphics.line(cx + 0.5, slotY + 2, cx + 0.5, slotY + slotHeight - 2)
            love.graphics.setLineWidth(oldLw)
          end

          -- BEFORE (left)
          drawIcon(M, before and before.icon, leftX, iconY, iconSize, 1 * alphaMul)
          local beforeTextX = leftX + iconSize + math.floor(6 * s + 0.5)
          local _cgl2 = _G.currentGameLang or 'ko'
          local beforeName = before and lang.getImprintName(before.id, before.name, _cgl2) or 'Empty'
          local beforeDesc = before and lang.getImprintShortDesc(before.id, before.shortDesc, _cgl2) or ''
          love.graphics.setColor(0.6, 0.6, 0.6, 1 * alphaMul)
          love.graphics.print(beforeName, beforeTextX, textY)
          love.graphics.setColor(0.85, 0.85, 0.85, 1 * alphaMul)
          local availH = (slotY + slotHeight) - descY - math.floor(4 * s + 0.5)
          local maxLines = maxLineCountForHeight(availH, descLineH)
          
          local bShortIcon = before and M.getShortIconImage(M, before.id)
          local bTextX = beforeTextX
          if bShortIcon then
            local siw, sih = bShortIcon:getDimensions()
            love.graphics.setColor(1, 1, 1, 1 * alphaMul)
            love.graphics.draw(bShortIcon, bTextX, descY + math.floor((descLineH - sih) / 2))
            bTextX = bTextX + siw + math.floor(2 * s + 0.5)
          end
          love.graphics.setColor(0.85, 0.85, 0.85, 1 * alphaMul)
          drawWrappedText(font, beforeDesc, bTextX, descY, descW - (bTextX - beforeTextX), descLineH, maxLines)

          -- AFTER (right)
          drawIcon(M, after and after.icon, rightX, iconY, iconSize, 1 * alphaMul)
          local afterTextX = rightX + iconSize + math.floor(6 * s + 0.5)
          local afterName = after and lang.getImprintName(after.id, after.name, _cgl2) or 'Empty'
          local afterDesc = after and lang.getImprintShortDesc(after.id, after.shortDesc, _cgl2) or ''
          love.graphics.setColor(0.4, 1.0, 0.4, blink * alphaMul)
          love.graphics.print(afterName, afterTextX, textY)
          love.graphics.setColor(0.9, 0.9, 0.9, 1 * alphaMul)
          
          local aShortIcon = after and M.getShortIconImage(M, after.id)
          local aTextX = afterTextX
          if aShortIcon then
            local siw, sih = aShortIcon:getDimensions()
            love.graphics.setColor(1, 1, 1, 1 * alphaMul)
            love.graphics.draw(aShortIcon, aTextX, descY + math.floor((descLineH - sih) / 2))
            aTextX = aTextX + siw + math.floor(2 * s + 0.5)
          end
          love.graphics.setColor(0.9, 0.9, 0.9, 1 * alphaMul)
          drawWrappedText(font, afterDesc, aTextX, descY, descW - (aTextX - afterTextX), descLineH, maxLines)
        end

        -- Replacement buttons (slot selectors + actions)
        if opts and opts.replaceUI then
          local selectedSlot = tonumber(opts.replaceSlot) or tonumber(opts.predictionSlot) or i
          local selectedMode = (opts.replaceMode == 'keep') and 'keep' or 'replace'

          local btnH = math.floor(14 * s + 0.5)
          local pad = math.floor(4 * s + 0.5)
          local btnY = slotY + slotHeight - btnH - pad
          local btnX = slotListX + pad
          local btnWAvail = slotListW - pad * 2
          if btnWAvail > 20 and btnY >= slotY + pad then
            local slotBtnW = math.floor(16 * s + 0.5)
            if slotBtnW < 12 then slotBtnW = 12 end
            local slotGap = math.floor(3 * s + 0.5)
            local actionGap = math.floor(6 * s + 0.5)
            local actionW = math.floor(50 * s + 0.5)
            if actionW < 38 then actionW = 38 end
            -- Ensure actions fit; shrink if panel narrow
            local needW = (slotBtnW * maxSlots) + (slotGap * (maxSlots - 1)) + actionGap + (actionW * 2) + slotGap
            if needW > btnWAvail then
              actionW = math.max(34, math.floor((btnWAvail - (slotBtnW * maxSlots) - (slotGap * (maxSlots - 1)) - actionGap - slotGap) / 2))
            end

            M._hit = { active = true, slots = {} }

            -- Slot buttons 1..maxSlots
            local cx = btnX
            for si = 1, maxSlots do
              local r = { x = cx, y = btnY, w = slotBtnW, h = btnH, slot = si }
              table.insert(M._hit.slots, r)
              local isSel = (si == selectedSlot)
              love.graphics.setColor(0.15, 0.15, 0.15, 0.85 * alphaMul)
              love.graphics.rectangle('fill', r.x, r.y, r.w, r.h)
              love.graphics.setColor(isSel and 0.9 or 0.4, isSel and 0.9 or 0.4, isSel and 0.9 or 0.4, 1 * alphaMul)
              love.graphics.rectangle('line', r.x + 0.5, r.y + 0.5, r.w - 1, r.h - 1)
              love.graphics.setColor(0.9, 0.9, 0.9, 1 * alphaMul)
              love.graphics.printf(tostring(si), r.x, r.y + math.floor((btnH - fontH) / 2 + 0.5), r.w, 'center')
              cx = cx + slotBtnW + slotGap
            end

            cx = cx + actionGap

            -- Action buttons
            local rep = { x = cx, y = btnY, w = actionW, h = btnH }
            cx = cx + actionW + slotGap
            local keep = { x = cx, y = btnY, w = actionW, h = btnH }
            M._hit.replaceBtn = rep
            M._hit.keepBtn = keep

            local function drawAction(r, label, active)
              love.graphics.setColor(0.15, 0.15, 0.15, 0.85 * alphaMul)
              love.graphics.rectangle('fill', r.x, r.y, r.w, r.h)
              love.graphics.setColor(active and 0.9 or 0.4, active and 0.9 or 0.4, active and 0.9 or 0.4, 1 * alphaMul)
              love.graphics.rectangle('line', r.x + 0.5, r.y + 0.5, r.w - 1, r.h - 1)
              love.graphics.setColor(0.9, 0.9, 0.9, 1 * alphaMul)
              love.graphics.printf(label, r.x + 2, r.y + math.floor((btnH - fontH) / 2 + 0.5), r.w - 4, 'center')
            end

            drawAction(rep, lang.getText('imprint_mode_replace', _G.currentGameLang or 'ko'), selectedMode == 'replace')
            drawAction(keep, lang.getText('imprint_mode_keep', _G.currentGameLang or 'ko'), selectedMode == 'keep')
          end
        end
      else
        -- Normal (single-column) slot rendering
        -- Keep icon small so text area gets more vertical space for descriptions
        local iconSize = math.floor(18 * s + 0.5)
        if iconSize > math.floor(slotHeight - 6 * s) then
          iconSize = math.max(10, math.floor(slotHeight - 6 * s))
        end

        -- Icon is already drawn behind the background.
        -- We just need to calculate text position.
        
        if imprint then
          -- Use special font for name/desc
          local spFont = getSpecialFont()
          local oldFont = love.graphics.getFont()
          local baseFont = spFont or (ui and ui.font) or oldFont
          if spFont then love.graphics.setFont(spFont) end
          
          local fontH = layoutFontHeight(baseFont, 12)
          
          -- Calculate Icon Width for relative positioning
          local iconW = 32
          if imprint.icon then
             local img = getIconImage(M, imprint.icon)
             if img then iconW = img:getWidth() end
          end
          
          -- Configurable Offsets
          local nameOffX = 8
          local nameOffY = 3
          local descOffX = 8
          local descGapY = 4
          
          if ui.imprintPanel then
            if ui.imprintPanel.imprintName then
               nameOffX = tonumber(ui.imprintPanel.imprintName.offsetX) or 8
               nameOffY = tonumber(ui.imprintPanel.imprintName.offsetY) or 3
            end
            if ui.imprintPanel.imprintDesc then
               descOffX = tonumber(ui.imprintPanel.imprintDesc.offsetX) or 8
               descGapY = tonumber(ui.imprintPanel.imprintDesc.gapY) or 4
            end
          end
          
          -- Name Position
          local nameX = slotListX + iconW + math.floor(nameOffX * s + 0.5)
          local nameY = slotY + math.floor(nameOffY * s + 0.5)
          
          local levelAlpha = 1.0
          local displayLevel = imprint.level or 1
          if M._hoveredSlot and M._hoveredSlot.index == i and M._hoveredSlot.previewUpgrade then
            -- Blink alpha for LEVEL only
            levelAlpha = 0.4 + 0.6 * (0.5 + 0.5 * math.sin(love.timer.getTime() * 15))
            displayLevel = displayLevel + 1
          end

          local nameStr = lang.getImprintName(imprint.id, imprint.name or 'Unknown Imprint', _G.currentGameLang or 'ko')
          local levelStr = " " .. getRomanNumeral(displayLevel)

          -- Draw Name (Static)
          love.graphics.setColor(1, 0.9, 0.5, 1 * alphaMul)
          love.graphics.print(nameStr, nameX, nameY)

          -- Draw Level (Blinking)
          love.graphics.setColor(1, 0.9, 0.5, levelAlpha * alphaMul)
          love.graphics.print(levelStr, nameX + measureTextWidth(baseFont, nameStr), nameY)
          
          -- Desc Position
          local descX = slotListX + iconW + math.floor(descOffX * s + 0.5)
          local descY = nameY + fontH + math.floor(descGapY * s + 0.5)
          local descW = (slotListX + slotListW) - descX - math.floor(4 * s + 0.5)
          if descW < 10 then descW = 10 end
          
          local descLineH = math.max(1, fontH + math.max(1, math.floor(5 * s + 0.5)))
          local availH = (slotY + slotHeight) - descY - math.floor(3 * s + 0.5)
          local maxLines = math.max(2, maxLineCountForHeight(availH, descLineH))
          
          love.graphics.setColor(0.9, 0.9, 0.9, 1 * alphaMul)
          
          -- Draw short icon if available
          local shortIcon = M.getShortIconImage(M, imprint.id)
          local textX = descX
          if shortIcon then
            local siw, sih = shortIcon:getDimensions()
            local six = descX
            local siy = descY + math.floor((descLineH - sih) / 2)
            love.graphics.setColor(1, 1, 1, 1 * alphaMul)
            love.graphics.draw(shortIcon, six, siy)
            textX = textX + siw + math.floor(2 * s + 0.5)
          end
          
          love.graphics.setColor(0.9, 0.9, 0.9, 1 * alphaMul)
          drawWrappedText(baseFont, lang.getImprintShortDesc(imprint.id, imprint.shortDesc or '', _G.currentGameLang or 'ko'), textX, descY, descW - (textX - descX), descLineH, maxLines)
          
          if spFont then love.graphics.setFont(oldFont) end
        else
          -- Empty Slot
          local spFont = getSpecialFont()
          local oldFont = love.graphics.getFont()
          if spFont then love.graphics.setFont(spFont) end
          
          -- Brighter color for visibility
          love.graphics.setColor(0.9, 0.9, 0.9, 1 * alphaMul)
          
          local emptyTxt = lang.getText('imprint_empty_slot', _G.currentGameLang or 'ko')
          local eOffX = 40
          local eOffY = -7
          if ui.imprintPanel and ui.imprintPanel.emptyText then
             eOffX = tonumber(ui.imprintPanel.emptyText.offsetX) or 40
             eOffY = tonumber(ui.imprintPanel.emptyText.offsetY) or -7
          end
          love.graphics.print(emptyTxt, slotListX + math.floor(eOffX * s + 0.5), slotY + math.floor(slotHeight/2 + eOffY*s))
          
          if spFont then love.graphics.setFont(oldFont) end
        end
      end
    else
      -- Locked Slot
      local spFont = getSpecialFont()
      local oldFont = love.graphics.getFont()
      if spFont then love.graphics.setFont(spFont) end

      -- Brighter color for visibility
      love.graphics.setColor(0.7, 0.7, 0.7, 1 * alphaMul)
      
      local lockTxt = lang.getText('imprint_locked', _G.currentGameLang or 'ko')
      local lOffX = 42
      local lOffY = -7
      if ui.imprintPanel and ui.imprintPanel.lockedText then
         lOffX = tonumber(ui.imprintPanel.lockedText.offsetX) or 42
         lOffY = tonumber(ui.imprintPanel.lockedText.offsetY) or -7
      end
      love.graphics.print(lockTxt, slotListX + math.floor(lOffX * s + 0.5), slotY + math.floor(slotHeight/2 + lOffY*s))
      
      if spFont then love.graphics.setFont(oldFont) end
    end

    love.graphics.pop() -- End of scale transform

    love.graphics.pop() -- End of float offset transform
  end

  -- Random option icons (imprint panel red box area)
  do
    local roList = drawUnit.randomOptions
      or (drawUnit.meta and drawUnit.meta.randomOptions)
      or (drawUnit.rosterSpawnMeta and drawUnit.rosterSpawnMeta.randomOptions)
    if not roList then
      local ro = drawUnit.randomOption
        or (drawUnit.meta and drawUnit.meta.randomOption)
        or (drawUnit.rosterSpawnMeta and drawUnit.rosterSpawnMeta.randomOption)
      if ro then roList = { ro } end
    end

    local cfg = ui.imprintPanel and ui.imprintPanel.randomOption or nil
    local rx = x + px(((cfg and cfg.x) or 168) * s)
    local ry = drawY + px(((cfg and cfg.y) or 24) * s)
    local size = px(((cfg and cfg.size) or 22) * s)
    local gap = px(((cfg and cfg.gap) or 4) * s)
    local maxSlots = math.max(1, math.floor(tonumber((cfg and cfg.maxSlots) or 5) or 5))

    for i = 1, maxSlots do
      local ro = roList and roList[i]
      if ro then
        local roPath = RandomOption and RandomOption.getIconPath and RandomOption.getIconPath(ro)
        if roPath then
          local roImg = getIconImage(M, roPath)
          if roImg then
            -- Animation Logic
            M._roHoverProgs = M._roHoverProgs or {}
            M._roHoverProgs[i] = M._roHoverProgs[i] or 0
            
            local target = (tonumber(lastRoIdx or 0) == i) and 1 or 0
            local curr = M._roHoverProgs[i]
            local speed = 12
            M._roHoverProgs[i] = curr + (target - curr) * math.min((dt or 0.016) * speed, 1)
            
            local animScaleMult = 1 + 0.15 * M._roHoverProgs[i] -- 15% increase, smoother

            local iw, ih = roImg:getDimensions()
            local baseScale = size / math.max(1, math.max(iw, ih))
            local scale = baseScale * animScaleMult

            local slotX = rx + (i - 1) * (size + gap)
            -- Draw from center to avoid translation jitter during scaling
            local cx = math.floor(slotX + size * 0.5)
            local cy = math.floor(ry + size * 0.5)
            local ox, oy = iw * 0.5, ih * 0.5

            -- Reconstruct top-left for hit test
            local dx = cx - ox * scale
            local dy = cy - oy * scale
            local dw = iw * scale
            local dh = ih * scale

            -- Bloom Effect for Legendary (Smooth glow background)
            local normalizedGrade = normalizeRarityKey(ro.rarity)
            if normalizedGrade == 'legendary' then
               local sh = getRoGlowShader()
               local wp = getWhitePixel()
               if sh and wp then
                  local oldShader = love.graphics.getShader()
                  local oldBlend, oldAlphaMode = love.graphics.getBlendMode()
                  
                  love.graphics.setShader(sh)
                  love.graphics.setBlendMode('add', 'alphamultiply')
                  
                  -- Legendary Glow Color (Bright Gold/Orange)
                  local gCol = { 0.99, 0.82, 0.18 }
                  sh:send('glowColor', { gCol[1], gCol[2], gCol[3], 0.55 * alphaMul })
                  
                  -- Draw behind the icon, scaled up (reduced from 2.0x)
                  local bloomSize = size * 1.70 * animScaleMult
                  love.graphics.draw(wp, cx, cy, 0, bloomSize, bloomSize, 0.5, 0.5)
                  
                  love.graphics.setShader(oldShader)
                  love.graphics.setBlendMode(oldBlend, oldAlphaMode)
               end
            end

            -- Draw Outline (using shader to match unit hover style)
            local sh = getImageOutlineShader()
            if sh then
              -- Pass uniforms
              sh:send('texelStep', { 1 / iw, 1 / ih }) -- 1 texel step
              
              local roCfg = (ui and ui.imprintPanel and ui.imprintPanel.randomOption)
              local oCol = (roCfg and roCfg.outlineColor) or { 0.55, 0.48, 0.43, 1 }
              sh:send('outlineColor', { oCol[1], oCol[2], oCol[3], (oCol[4] or 1) * alphaMul })
              
              sh:send('threshold', 0.05)
              sh:send('radiusPx', 1.15) -- 1.15px outline (Sub-pixel cut)
              
              love.graphics.setShader(sh)
              love.graphics.draw(roImg, cx, cy, 0, scale, scale, ox, oy)
              love.graphics.setShader()
            end

            -- Draw Sprite normally on top
            love.graphics.setColor(1, 1, 1, 1 * alphaMul)
            love.graphics.draw(roImg, cx, cy, 0, scale, scale, ox, oy)

            -- Draw Grade Effects (Sweep for Rare/Legendary/Prism)
            if ro and ro.rarity and _G.Render and _G.Render.drawLegendarySpriteEffects then
              local grade = normalizedGrade -- Use normalized value for consistency
              if grade == 'rare' or grade == 'legendary' or grade == 'advanced' then
                -- Reuse the unit sprite effect logic
                _G.Render.drawLegendarySpriteEffects(ui, ro, roImg, nil, cx, cy, scale, scale, 0, ox, oy)
              elseif grade == 'prism' and _G.Render.getPrismFoilShader then
                local sh = _G.Render.getPrismFoilShader()
                if sh then
                   local cfg = (ui and ui.battle and (ui.battle.jackpotFoil or ui.battle.jackpotRainbow)) or {}
                   local pAlpha = (cfg.alpha ~= nil) and cfg.alpha or 0.32
                   
                   local oldShader = love.graphics.getShader()
                   local oldBlend, oldAlphaMode = love.graphics.getBlendMode()
                   
                   love.graphics.setShader(sh)
                   local ang = ((cfg.angleDeg or 20) * math.pi / 180)
                   local dirx, diry = math.cos(ang), math.sin(ang)
                   local cycleSec = (cfg.cycleSec or 4.0)
                   sh:send('u_time', _G.Render.getPhasedSweepTime(love.timer.getTime(), ro, cycleSec))
                   sh:send('u_alpha', pAlpha * (alphaMul or 1.0))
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
                   sh:send('u_frameUV', { 0, 0, 1, 1 })
                   
                   love.graphics.setColor(1, 1, 1, alphaMul or 1.0)
                   if oldAlphaMode ~= nil then
                     love.graphics.setBlendMode('add', 'alphamultiply')
                   else
                     love.graphics.setBlendMode('add')
                   end
                   love.graphics.draw(roImg, cx, cy, 0, scale, scale, ox, oy)
                   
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

            if not M._hoveredRandomOption then
              local isHit = false
              -- Pixel-perfect hover check
              if mx >= dx and mx <= dx + dw and my >= dy and my <= dy + dh then
                local roData = getIconImageData(M, roPath)
                if roData then
                   local iw, ih = roData:getDimensions()
                   local relX = math.floor((mx - dx) / scale)
                   local relY = math.floor((my - dy) / scale)
                   if relX >= 0 and relX < iw and relY >= 0 and relY < ih then
                      local _, _, _, a = roData:getPixel(relX, relY)
                      if a > 0.1 then isHit = true end
                   end
                else
                   isHit = true
                end
              end

              if isHit then
                M._hoveredRandomOption = {
                  option = ro,
                  anchor = { x = slotX, y = ry, w = size, h = size, index = i, source = 'imprint' },
                  sym = drawUnit and drawUnit.sym or 'W'
                }
              end
            end
          end
        end
      end
    end
  end

  -- Next Promotion Level (Removed as per request, replaced by progress bar below Absorb LV)
  local curRank = drawUnit.rank or 1

  local grade = (drawUnit.jackpot5th == true) and 'prism' or (drawUnit.grade or 'normal')
  
  local thresholds = Const.evolution.rankThresholds[grade]
  local nextRank = curRank + 1
  local nextThreshold = thresholds and thresholds[nextRank]
  
  if false then -- label then
    local lvFont = getNameFont()
    local lvScale = 1.5
    if lvFont then 
      lvFont:setFilter('nearest', 'nearest')
      love.graphics.setFont(lvFont) 
    end
    
    love.graphics.setColor(0.9, 0.9, 0.9, 1 * alphaMul)
    
    -- Position: below the last slot
    -- startY was updated at the end of the loop to be below the last slot.
    local ax = slotListX + 8
    local ay = startY + px(4 * s) + 16 -- small gap
    
    love.graphics.print(label, math.floor(ax), math.floor(ay), 0, lvScale, lvScale)
  end

  -- Cleanup when fully hidden
  if not active and math.abs(_spring.x - hiddenX) < 1 and math.abs(_spring.v) < 1 then
    _spring.lastUnit = nil
    _spring.holdTimer = 0
    _spring.blinkTimer = 0
    _spring.blinkSlot = nil
    for i = 1, 5 do
      _spring.impactScales[i] = 0
      _spring.floatOffsets[i] = 0
    end
  end
end

function M.getHoveredSlot()
  return M._hoveredSlot
end

return M
