local Tooltip = {}
local Power = require('src.game.power')
local Const = require('src.data.constants')
local Imprint = require('src.ui.imprint')
local lang = require('src.data.language')

local function normalizeRarityKey(k)
  if not k then return 'normal' end
  k = k:lower()
  if k == 'rare' or k == 'r' then return 'rare' end
  if k == 'advanced' or k == 'a' then return 'advanced' end
  if k == 'legendary' or k == 'legend' or k == 'l' then return 'legendary' end
  if k == 'prism' or k == 'p' then return 'prism' end
  return 'normal'
end

local function getImprintDefFromUnit(unit)
  if not unit then return nil end
  if unit.sym ~= 'W' and unit.sym ~= 'S' and unit.sym ~= 'A' and unit.sym ~= 'M' and unit.sym ~= 'H' and unit.sym ~= 'D' and not (type(unit.sym) == 'string' and unit.sym:find('ENEMY_')) then return nil end
  local ok, const = pcall(require, 'src.data.constants')
  if not ok or not const then return nil end
  local defs = const.imprint and const.imprint.definitions
  if not defs then return nil end
  
  local grade = normalizeRarityKey(unit.grade)
  local def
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
    if grade == 'legendary' then
      def = defs.revival
    elseif grade == 'prism' then
      def = defs.ruin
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
  elseif type(unit.sym) == 'string' and unit.sym:find('ENEMY_') then
    def = defs.overlord
  end
  
  if not def then return nil end
  
  local rarity = unit.grade or 'normal'
  if unit.jackpot5th == true then rarity = 'prism' end
  
  local inst = {
    id = def.id,
    name = def.name,
    desc = def.desc,
    shortDesc = def.shortDesc,
    icon = def.icon,
    rarity = rarity,
    level = 1,
    maxLevel = def.maxLevel or 5
  }

  -- Pull level-specific data if missing from top level
  if def.levels and def.levels[1] then
    local lv1 = def.levels[1]
    if not inst.desc then inst.desc = lv1.desc end
    if not inst.shortDesc then inst.shortDesc = lv1.shortDesc end
  end

  return inst
end

local function unitHasImprint(unit, imprintDef)
  if not (unit and imprintDef and unit.imprints) then return false end
  for _, imp in pairs(unit.imprints) do
    if imp and imp.id == imprintDef.id then return true end
  end
  return false
end

-- Forward declarations for helpers used before their definitions
local rankToTier

-- Promotion label tint for tooltip "승급" line.
-- Returns either an RGBA table or the sentinel string 'prism' for rainbow.
local function getPromotionLabelColor(rank)
  local r = tonumber(rank or 1) or 1
  if r == 2 then return {0.6, 1.0, 0.6, 1} end   -- green
  if r == 3 then return {0.6, 0.75, 1.0, 1} end  -- blue
  if r == 4 then return {1.0, 0.75, 0.30, 1} end -- orange
  if r >= 5 then return 'prism' end
  return nil
end

-- Shader for icons: preserve texture alpha, but use the incoming draw color for RGB.
-- This keeps the crisp silhouette behavior while allowing grade-based tinting.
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

-- Prismatic foil (iridescent) shader for tooltip icons (matches renderer's foil)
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

-- Prism foil shader variant for TEXT masks: outputs premultiplied RGB to avoid any leakage
-- from transparent pixels and guarantees the effect is clipped to glyph alpha.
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

local function floori(v) return math.floor(v or 0) end

local function getRomanNumeral(level)
  local numerals = { "I", "II", "III", "IV", "V" }
  return numerals[tonumber(level) or 1] or tostring(level)
end

local function measureWidth(font, text, scale)
  if not font then return 0 end
  return font:getWidth(text or '') * (scale or 1)
end

local function measureHeight(font, scale)
  if not font then return 0 end
  return font:getHeight() * (scale or 1)
end

-- Cached text-alpha canvas for prism title overlay.
-- Stores only the text alpha mask; shader ignores RGB.
local function getTitleMaskCanvas(self, font, text, scale)
  if not (self and font and love and love.graphics and love.graphics.newCanvas) then return nil end
  text = tostring(text or '')
  if text == '' then return nil end
  scale = scale or 1
  local w = math.max(1, math.floor((font:getWidth(text) * scale) + 0.5))
  local h = math.max(1, math.floor((font:getHeight() * scale) + 0.5))

  local cache = self._titleMaskCache
  if not cache then
    cache = {}
    self._titleMaskCache = cache
  end
  local canvas = self._titleMaskCanvas
  local needsRedraw = (not canvas)
    or (cache.w ~= w) or (cache.h ~= h)
    or (cache.text ~= text)
    or (cache.scale ~= scale)
    or (cache.font ~= font)

  if needsRedraw then
    if (not canvas) or (cache.w ~= w) or (cache.h ~= h) then
      canvas = love.graphics.newCanvas(w, h)
      self._titleMaskCanvas = canvas
    end
    cache.w, cache.h, cache.text, cache.scale, cache.font = w, h, text, scale, font

    -- Use push('all')/pop() so the previous canvas (including its stencil-buffer
    -- attachment, e.g. {masterCanvas, stencil=true}) is properly restored.
    -- The old getCanvas()/setCanvas(prevCanvas) pattern lost the stencil attachment,
    -- which silently broke subsequent stencil operations (stone grey-out overlay, etc.)
    love.graphics.push('all')
    love.graphics.setCanvas(canvas)
    love.graphics.clear(0, 0, 0, 0)
    love.graphics.setFont(font)
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.print(text, 0, 0, 0, scale, scale)
    love.graphics.pop()
  end

  return canvas
end

local function hexToRGBA(hex)
  hex = hex:gsub('#','')
  local r = tonumber(hex:sub(1,2),16)/255
  local g = tonumber(hex:sub(3,4),16)/255
  local b = tonumber(hex:sub(5,6),16)/255
  return r,g,b,1
end

-- Soft off-white tuned to match bg #2e222f (slightly warm/purple-tinted)
local SOFT_WHITE = (function() local r,g,b=hexToRGBA('#EDE6F3'); return {r,g,b,1} end)()

-- Grade-based starting stat multipliers (must match battlefield.lua)
local GRADE_MULT = {
  normal    = { hp = 1.00, atk = 1.00, aspd = 1.00 },
  advanced  = { hp = 1.50, atk = 1.50, aspd = 1.08 },
  rare      = { hp = 2.00, atk = 2.00, aspd = 1.15 },
  legendary = { hp = 3.00, atk = 3.00, aspd = 1.30 },
  prism     = { hp = 4.00, atk = 4.00, aspd = 1.30 },
}

local function clamp01(x)
  if x < 0 then return 0 end
  if x > 1 then return 1 end
  return x
end

local function mix3(a, b, t)
  t = clamp01(t or 0)
  return {
    clamp01((a[1] or 1) * (1 - t) + (b[1] or 1) * t),
    clamp01((a[2] or 1) * (1 - t) + (b[2] or 1) * t),
    clamp01((a[3] or 1) * (1 - t) + (b[3] or 1) * t),
    (a[4] ~= nil and a[4] or 1),
  }
end

local alphaBoundsCache = setmetatable({}, { __mode = 'k' })

local function getImageDataFromImage(image)
  if not (image and image.getData) then return nil end
  local ok, data = pcall(image.getData, image)
  if ok then return data end
  return nil
end

local function getAlphaBoundsFromImageData(imageData, qx, qy, qw, qh)
  if not imageData then return nil end
  qx, qy = math.floor(qx or 0), math.floor(qy or 0)
  qw, qh = math.floor(qw or 0), math.floor(qh or 0)
  if qw <= 0 or qh <= 0 then return nil end

  local byImage = alphaBoundsCache[imageData]
  if not byImage then
    byImage = {}
    alphaBoundsCache[imageData] = byImage
  end
  local key = table.concat({ qx, qy, qw, qh }, ':')
  if byImage[key] ~= nil then return byImage[key] end

  local iw, ih = imageData:getDimensions()
  local minx, miny = qw, qh
  local maxx, maxy = -1, -1
  for yy = 0, qh - 1 do
    for xx = 0, qw - 1 do
      local px, py = qx + xx, qy + yy
      if px >= 0 and py >= 0 and px < iw and py < ih then
        local _, _, _, a = imageData:getPixel(px, py)
        if a and a > 0.05 then
          if xx < minx then minx = xx end
          if yy < miny then miny = yy end
          if xx > maxx then maxx = xx end
          if yy > maxy then maxy = yy end
        end
      end
    end
  end

  local bounds = nil
  if maxx >= minx and maxy >= miny then
    bounds = { x = minx, y = miny, w = maxx - minx + 1, h = maxy - miny + 1 }
  end
  byImage[key] = bounds or false
  return bounds
end

local function isSelectedUnit(self, unitOrInfo)
  if not (self and self.locked and unitOrInfo) then return false end
  local u = unitOrInfo
  if u and u.ref then u = u.ref end
  -- Use lockedTarget as the primary reference for selection highlights.
  -- This ensures the originally selected unit continues to pulse even if 
  -- the tooltip 'target' changes (e.g., during absorb prediction).
  local tgt = self.lockedTarget or self.target
  if tgt and tgt.ref then tgt = tgt.ref end
  return (tgt ~= nil) and (u ~= nil) and (tgt == u)
end

local function getUnitHoverOutlineColor(self, unitOrInfo)
  if not unitOrInfo then return SOFT_WHITE end

  local grade = unitOrInfo.grade
  local isPrism = (unitOrInfo.jackpot5th == true) or (grade == 'prism')
  if isPrism then
    -- Prism hover outline is rendered as a multi-color gradient in the shader.
    return { 1, 1, 1, 1, prism = true }
  end

  if grade == 'advanced' then
    -- Bright green
    local c = { 0.45, 1.00, 0.55, selected and pulse or 1 }
    if selected then c = mix3(c, {1,1,1, c[4]}, 0.25) end
    return c
  elseif grade == 'rare' then
    -- Bright blue
    local c = { 0.35, 0.75, 1.00, selected and pulse or 1 }
    if selected then c = mix3(c, {1,1,1, c[4]}, 0.25) end
    return c
  elseif grade == 'legendary' then
    -- Bright orange-yellow (Match Legendary silhouette glow)
    local c = { 0.99, 0.80, 0.22, selected and pulse or 1 }
    if selected then c = mix3(c, {1,1,1, c[4]}, 0.20) end
    return c
  end

  if selected then
    local c = { SOFT_WHITE[1] or 1, SOFT_WHITE[2] or 1, SOFT_WHITE[3] or 1, pulse }
    return c
  end
  return SOFT_WHITE
end

local COLORS = {
  boxFill = {0,0,0,0.80},        -- slightly more opaque for better contrast
  boxBorder = (function() local r,g,b=hexToRGBA('#333333'); return {r,g,b,1} end)(),
  label = (function() local r,g,b=hexToRGBA('#999999'); return {r,g,b,1} end)(),  -- lighter gray for labels
  value = {1,1,1,1}, -- values in white
  gaugeBg = (function() local r,g,b=hexToRGBA('#2A2A2A'); return {r,g,b,1} end)(),
  gaugeFill = (function() local r,g,b=hexToRGBA('#4FC3F7'); return {r,g,b,1} end)(),
  hint = SOFT_WHITE, -- softened white outline for hover
}

local RADIUS = 3  -- slightly smaller corner radius for sharper indie look
local PADDING = 8
local LINE_SPACING = 4
local HOVER_RADIUS = 24
local SHOW_DELAY = 0.120
local HIDE_DELAY = 0.250
local FADE_TIME = 0.150
local CROSS_FADE = 0.080 -- smooth crossfade when switching targets
local HINT_PULSE = 0.150

local function buildPseudoFor(sym)
  -- Minimal role-based placeholder; can be replaced by real data later
  local currentLang = _G.currentGameLang or 'ko'
  if sym == 'W' then
    return {
      name = lang.getText('pseudo_skill_crush_name', currentLang),
      trigger = lang.getText('pseudo_skill_on_approach', currentLang),
      effect = lang.getText('pseudo_skill_crush_effect', currentLang),
      dur = 0.0, cd = 3.0
    }
  elseif sym == 'A' then
    return {
      name = lang.getText('pseudo_skill_snipe_name', currentLang),
      trigger = lang.getText('pseudo_skill_ranged_shot', currentLang),
      effect = lang.getText('pseudo_skill_snipe_effect', currentLang),
      dur = 0.0, cd = 2.5
    }
  elseif sym == 'S' then
    return {
      name = lang.getText('pseudo_skill_charge_name', currentLang),
      trigger = lang.getText('pseudo_skill_on_approach', currentLang),
      effect = lang.getText('pseudo_skill_charge_effect', currentLang),
      dur = 0.0, cd = 0.8
    }
  else
    return {
      name = lang.getText('pseudo_skill_basic_name', currentLang),
      trigger = '-',
      effect = '-',
      dur = 0.0, cd = 0.0
    }
  end
end

local function getDefaultRankOneClassName(sym, rank, grade)
  local g = normalizeRarityKey(grade)
  local r = tonumber(rank or 1) or 1
  if sym == 'W' and r == 1 and g == 'prism' then return '크루세이더' end
  if sym == 'W' and r == 1 and g == 'legendary' then return '해골 투사' end
  if sym == 'W' and r == 1 and g == 'rare' then return '투사' end
  if sym == 'W' and r == 1 and g == 'advanced' then return '철퇴병' end
  if sym == 'H' and r == 1 and g == 'advanced' then return '철기병' end
  return classNameBy(sym, rank, grade)
end

local function infoFromAlly(a)
  if not a then return nil end
  local icon = '⚔'
  if a.role == 'archer' then icon = '🏹' elseif a.role == 'spear' then icon = '🔱' end
  local symForName = a.sym or (a.role == 'archer' and 'A') or (a.role == 'spear' and 'S') or 'W'
  local className = getDefaultRankOneClassName(symForName, a.rank or a.star or 1, a.grade)
  if a.isShadowMinion then
    className = lang.getEnemyName(a.kind, a.displayName, _G.currentGameLang or 'ko')
  elseif a.subclassName then
    className = a.subclassName
  end
  -- Prefer chosen subclass display name when available
  local currentLangForName = _G.currentGameLang or 'ko'
  local displayName = (a.subclassName and not a.isShadowMinion and lang.translateUnitName(tostring(a.subclassName), currentLangForName))
      or (a.isShadowMinion and lang.translateUnitName(lang.normalizeUnitName(className), currentLangForName))
      or (a.name and lang.translateUnitName(tostring(a.name), currentLangForName))
      or lang.translateUnitName(lang.normalizeUnitName(className), currentLangForName)
  -- Use raw ASPD (attacks/sec) for all calculations; prefer period over tick-quantized value to avoid rounding skew
  local aspd
  if a.atkPeriod and a.atkPeriod > 0 then
    aspd = (1.0 / a.atkPeriod)
  elseif a.atkTicks and a.atkTicks > 0 then
    aspd = (60 / a.atkTicks)
  else
    aspd = 0
  end
  -- Apply temporary ASPD buff if active
  if a._aspdBuff and a._aspdBuff > 0 then
    aspd = aspd * (1 + a._aspdBuff)
  end
  -- Apply Relentless imprint ASPD bonus if active
  if a._relentlessASPD and a._relentlessASPD > 0 then
    aspd = aspd * (1 + a._relentlessASPD)
  end
  local observerSlowActive = a.observerSlow and (a.observerSlow.dur or 0) > 0
  if observerSlowActive then
    local slowFrac = math.max(0, math.min(0.95, a.observerSlow.slowFrac or 0.20))
    aspd = aspd * math.max(0.05, 1 - slowFrac)
  end
  local pseudo = buildPseudoFor(a.sym or 'W')
  local info = {
    name = (a.isShadowMinion) and displayName or (displayName .. '(' .. icon .. ')'),
    class = displayName,
    sym = symForName,
    star = a.star or 1,
    rank = a.rank or a.star or 1,
    hp = a.hp or a.maxhp or 0,
    hpMax = a.maxhp or a.hp or 0,
    atk = a.dmg or 0,
    aspd = aspd,
    isShadowMinion = a.isShadowMinion,
    aspdBuffActive = ((a._aspdBuff and a._aspdBuff > 0) or (a._relentlessASPD and a._relentlessASPD > 0)) and true or false,
    aspdDebuffActive = observerSlowActive and true or false,
    distance = a.distance or a.range or 0,
    pseudoSkills = { pseudo },
    absorbLV = a.absorbLV or 1,
  }
  info.shadowBaseStats = a.shadowBaseStats
  info.grade = a.grade
  -- Carry jackpot/prism flag for tooltip visuals
  info.jackpot5th = (a.jackpot5th == true)
  -- Do not include runtime skill descriptions in battle tooltips.
  -- Per request: suppress the '스킬' line entirely during battle.
  -- Compute combat power (prefer entity's cached value if available)
  do
    local power = a.power
    if observerSlowActive or not power then
      local pwr = Power.power(info.hpMax or info.hp or 0, info.atk or 0, info.aspd or 0)
      power = pwr and pwr or 0
    end
    info.power = power
  end
  return info
end

local function infoFromEnemy(e)
  if not e then return nil end
  local aspd
  if e.atkPeriod and e.atkPeriod > 0 then
    aspd = (1.0 / e.atkPeriod)
  elseif e.atkTicks and e.atkTicks > 0 then
    aspd = (60 / e.atkTicks)
  else
    aspd = 0
  end
  if e.guardThrustSlow and (e.guardThrustSlow.dur or 0) > 0 then
    local slowFrac = math.max(0, math.min(0.95, e.guardThrustSlow.slowFrac or 0.15))
    aspd = aspd * (1 - slowFrac)
  end
  local presets = rawget(_G, 'enemyPresets') or {}
  local preset = e.kind and presets[e.kind] or nil
  local displayName = lang.getEnemyName(e.kind, e.displayName or (preset and preset.nameKo) or e.kind, _G.currentGameLang or 'ko')
  local info = {
    name = displayName,
    class = displayName,
    sym = 'ENEMY_' .. (e.kind or 'Goblin'),
    hp = e.hp or e.maxhp or 0,
    hpMax = e.maxhp or e.hp or 0,
    atk = e.dmg or 0,
    aspd = aspd,
    distance = e.distance or 40,
    rank = e.rank or 1,
    grade = e.grade or 'normal',
    isShadowMinion = e.isShadowMinion,
  }
  -- Compute combat power
  local pwr = Power.power(info.hpMax or info.hp or 0, info.atk or 0, aspd)
  info.power = (type(pwr) == 'table') and (pwr[1] or 0) or (pwr or 0)
  return info
end

local TRAINING_ITEM_BY_SYM = {
  W = { id = '31', key = 'WarriorTraining', hp = { 0.06, 0.12, 0.18 } },
  A = { id = '32', key = 'ArcherTraining', aspd = { 0.05, 0.10, 0.15 } },
  S = { id = '33', key = 'SpearmanTraining', atk = { 0.06, 0.12, 0.18 } },
  M = { id = '34', key = 'MageTraining', atk = { 0.05, 0.10, 0.15 }, aspd = { 0.04, 0.08, 0.12 } },
  H = { id = '35', key = 'CavalryTraining', hp = { 0.04, 0.08, 0.12 }, atk = { 0.04, 0.08, 0.12 } },
  D = { id = '36', key = 'DuelistTraining', atk = { 0.06, 0.12, 0.18 } },
}

local function applyTrainingItemPreview(info, bf, ui)
  if not info then return end
  local cfg = TRAINING_ITEM_BY_SYM[info.sym]
  local tooltipUi = ui or (bf and bf.ui) or rawget(_G, 'ui')
  local purchased = tooltipUi and tooltipUi._itemPurchased
  if not (cfg and type(purchased) == 'table') then return end

  local owned
  for _, item in ipairs(purchased) do
    if item and (item.key == cfg.key or tostring(item.id or '') == cfg.id) then
      owned = item
      break
    end
  end
  if not owned then return end

  local level = math.max(1, math.min(3, math.floor(tonumber(owned.level or 1) or 1)))
  local hpPct = cfg.hp and cfg.hp[level] or 0
  local atkPct = cfg.atk and cfg.atk[level] or 0
  local aspdPct = cfg.aspd and cfg.aspd[level] or 0

  if hpPct > 0 then
    local baseHp = math.max(1, tonumber(info.hpMax or info.hp or 1) or 1)
    local addedHp = math.max(1, math.floor(baseHp * hpPct + 0.5))
    info.hpMax = baseHp + addedHp
    info.hp = info.hpMax
    info.trainingHpBuffActive = true
  end
  if atkPct > 0 then
    info.atk = math.max(0, (tonumber(info.atk) or 0) * (1 + atkPct))
    info.trainingAtkBuffActive = true
  end
  if aspdPct > 0 then
    info.aspd = math.max(0.05, (tonumber(info.aspd) or 0.05) * (1 + aspdPct))
    info.trainingAspdBuffActive = true
  end
end

-- Build info from a roster unit (spin mode) using battle-equivalent stat preview.
-- This makes the tooltip consistent with battle tooltips by applying random-option multipliers
-- with isBattleMode=true, while not mutating ru.stats.
local function infoFromRoster(ru, bf, ui)
  if not ru then return nil end
  local icon = (ru.sym == 'A' and '🏹') or (ru.sym == 'S' and '🔱') or (ru.sym == 'M' and '✨') or (ru.sym == 'H' and '🐎') or (ru.sym == 'D' and '🗡') or '⚔'
  local className = getDefaultRankOneClassName(ru.sym, ru.rank or ru.star or 1, ru.grade)
  if ru.isShadowMinion then
    className = lang.getEnemyName(ru.kind, ru.displayName, _G.currentGameLang or 'ko')
  elseif ru.subclassName then
    className = ru.subclassName
  end
  -- Prefer chosen subclass display name when available
  local currentLangForName = _G.currentGameLang or 'ko'
  local displayName = (ru.subclassName and not ru.isShadowMinion and lang.translateUnitName(tostring(ru.subclassName), currentLangForName))
      or lang.translateUnitName(lang.normalizeUnitName(className), currentLangForName)
  local hp, atk, aspd, dist = 0, 0, 0, 0
  if ru.stats then
    hp = ru.stats.hp or 0
    atk = ru.stats.atk or 0
    aspd = ru.stats.aspd or 0
    dist = ru.stats.distance or 0
  else
    -- fallback to symbol baseline
    local symInfo = infoFromSymbol(ru.sym)
    hp = symInfo.hp or 0; atk = symInfo.atk or 0; aspd = symInfo.aspd or 0; dist = symInfo.distance or 0
  end
  local info = {
    name = ru.isShadowMinion and displayName or (displayName .. '(' .. icon .. ')'),
    class = displayName,
    sym = ru.sym,
    star = ru.star or 1,
    rank = ru.rank or ru.star or 1,
    isShadowMinion = ru.isShadowMinion,
    hp = hp, hpMax = hp,
    atk = atk, aspd = aspd, distance = dist,
    absorbLV = ru.absorbLV or 1,
  }
  info.shadowBaseStats = ru.shadowBaseStats
  info.grade = ru.grade
  -- Carry jackpot/prism flag for tooltip visuals
  info.jackpot5th = (ru.jackpot5th == true)
  -- Battle-equivalent preview: reverse non-battle multipliers, then apply battle-mode multipliers.
  do
    local hasHelpers = bf and bf.computeRandomOptionAtkMul and bf.computeRandomOptionHpMul and bf.computeRandomOptionAspdMul and
        bf.computeRandomOptionRangeMul
    if hasHelpers and ru and ru.stats then
      local jungsuCount = ((bf.ui and bf.ui.jungsuBalance) or 0)

      -- IMPORTANT: don't trust cached ru._randomOption*Mul here; it can be stale when context changes
      -- (e.g. option 10 depends on current jungsu). Recompute prev multipliers in non-battle context.
      local ctxNonBattle = {
        isBattleMode = false,
        enemyCount = 0,
        currentHp = 1,
        maxHp = 1,
        deadAllyCount = 0,
        isJudgementWave = false,
        isBossWave = false,
      }
      local tmpPrev = { randomOptions = ru.randomOptions, sym = ru.sym, firstHitUsed = ru.firstHitUsed }
      local prevAtkMul = tonumber(bf.computeRandomOptionAtkMul(tmpPrev, ctxNonBattle)) or 1.0
      local prevHpMul = tonumber(bf.computeRandomOptionHpMul(tmpPrev)) or 1.0
      local prevAspdMul = tonumber(bf.computeRandomOptionAspdMul(tmpPrev, jungsuCount)) or 1.0
      local prevRangeMul = tonumber(bf.computeRandomOptionRangeMul(tmpPrev, ru.sym)) or 1.0
      if prevAtkMul <= 0 then prevAtkMul = 1.0 end
      if prevHpMul <= 0 then prevHpMul = 1.0 end
      if prevAspdMul <= 0 then prevAspdMul = 1.0 end
      if prevRangeMul <= 0 then prevRangeMul = 1.0 end

      local baseAtk = (tonumber(ru.stats.atk) or 0) / prevAtkMul
      local baseHp = (tonumber(ru.stats.hp) or 0) / prevHpMul
      local baseAspd = (tonumber(ru.stats.aspd) or 0.05) / prevAspdMul
      local baseDist = (tonumber(ru.stats.distance) or 0) / prevRangeMul

      local ctx = {
        isBattleMode = true,
        enemyCount = 1, -- assume at least 1 enemy exists when battle starts
        currentHp = baseHp,
        maxHp = baseHp,
        deadAllyCount = 0,
        isJudgementWave = false,
        isBossWave = false,
      }
      local tmp = { randomOptions = ru.randomOptions, sym = ru.sym, firstHitUsed = ru.firstHitUsed }
      local atkMul = tonumber(bf.computeRandomOptionAtkMul(tmp, ctx)) or 1.0
      local hpMul = tonumber(bf.computeRandomOptionHpMul(tmp)) or 1.0
      local aspdMul = tonumber(bf.computeRandomOptionAspdMul(tmp, jungsuCount)) or 1.0
      local rangeMul = tonumber(bf.computeRandomOptionRangeMul(tmp, ru.sym)) or 1.0
      if atkMul <= 0 then atkMul = 1.0 end
      if hpMul <= 0 then hpMul = 1.0 end
      if aspdMul <= 0 then aspdMul = 1.0 end
      if rangeMul <= 0 then rangeMul = 1.0 end

      info.atk = math.max(0, baseAtk * atkMul)
      info.hpMax = math.max(0, math.floor(baseHp * hpMul + 0.5))
      info.hp = info.hpMax
      info.aspd = math.max(0, baseAspd * aspdMul)
      info.distance = math.max(0, baseDist * rangeMul)
    end
  end

  applyTrainingItemPreview(info, bf, ui)
  local pwr = Power.power(info.hpMax or info.hp or 0, info.atk or 0, info.aspd or aspd)
  info.power = (type(pwr)=='table') and (pwr[1] or 0) or (pwr or 0)
  return info
end

local function infoFromSymbol(sym)
  local icon = '⚔'
  -- 리뉴얼 밸런스 (2025-10-24)
  -- 전사: HP 70, ATK 9, ASPD 1.5 (1/0.667), DIST 50
  -- 창병: HP 65, ATK 12, ASPD 1.25 (1/0.8), DIST 55
  -- 궁수: HP 40, ATK 10, ASPD 1.3 (1/0.769), DIST 180
  -- 마법사: HP 55, ATK 17, ASPD ≈1.135 (1/0.881..), DIST 190 (PWR≈115)
  local atk, hp, aspd, distance = 9, 70, 1.5, 50
  if sym == 'A' then icon = '🏹'; atk=8; hp=40; aspd=1.3; distance=150
  elseif sym == 'S' then icon = '🔱'; atk=12; hp=65; aspd=1.25; distance=55
  elseif sym == 'M' then icon = '✨'; atk=17; hp=55; aspd=1.135; distance=140
  elseif sym == 'H' then icon = '🐎'; atk=17; hp=90; aspd=1.135; distance=55
  elseif sym == 'D' then icon = '🗡'; atk=23; hp=120; aspd=1.2; distance=60 
  elseif type(sym) == 'string' and sym:find('ENEMY_') then
    icon = '🌘'
    -- Fallback generic enemy stats if we don't have better ones
    atk=10; hp=50; aspd=1.0; distance=40
  end
  local className = classNameBy(sym, 1)
  -- roster preview may not have subclass yet
  local pseudo = buildPseudoFor(sym)
  local info = {
    name = className .. '(' .. icon .. ')',
    class = className,
    sym = sym,
    star = 1,
    rank = 1,
  hp = hp, hpMax = hp,
  atk = atk, aspd = aspd, distance = distance,
    pseudoSkills = { pseudo },
    absorbLV = 1,
  }
  info.jackpot5th = false
  -- Compute combat power for baseline symbol preview
  do
    local pwr = Power.power(info.hpMax or info.hp or 0, info.atk or 0, aspd)
    info.power = pwr or 0
  end
  return info
end

local function ellipsizeToWidth(font, text, maxW, scale)
  scale = scale or 1
  if measureWidth(font, text, scale) <= maxW then return text end
  local ell = '...'
  local ellW = measureWidth(font, ell, scale)
  -- Try to obtain utf8 library (global or module)
  local u8 = rawget(_G, 'utf8')
  if not u8 then
    local ok, mod = pcall(require, 'utf8')
    if ok then u8 = mod end
  end
  if not u8 or not u8.len or not u8.offset then
    -- Fallback: conservative byte-wise trim to avoid crash (may cut mid-char but avoids utf8 indexing)
    local lo, hi = 0, #text
    while lo < hi do
      local mid = math.floor((lo + hi + 1)/2)
      local sub = text:sub(1, mid)
      if measureWidth(font, sub, scale) + ellW <= maxW then lo = mid else hi = mid - 1 end
    end
    return text:sub(1, lo) .. ell
  end
  local total = u8.len(text)
  if not total then
    return text -- invalid UTF-8; leave unchanged to avoid crash
  end
  local function u8sub(s, cpCount)
    if cpCount <= 0 then return '' end
    local byteIdx = u8.offset(s, cpCount + 1)
    if byteIdx then return s:sub(1, byteIdx - 1) else return s end
  end
  -- Binary search on codepoint count for best fit
  local lo, hi = 0, total
  while lo < hi do
    local mid = math.floor((lo + hi + 1) / 2)
    local sub = u8sub(text, mid)
    if measureWidth(font, sub, scale) + ellW <= maxW then lo = mid else hi = mid - 1 end
  end
  return u8sub(text, lo) .. ell
end

-- Item buff helper: returns current ATK multiplier from active item effects
local function getItemAtkMul(ctx, unitInfo)
  -- ctx can be either a battlefield object directly or a ui object with .battlefield
  local bf = ctx
  if ctx and ctx.battlefield then
    bf = ctx.battlefield
  end
  if not bf then return 1.0 end
  local mul = 1.0

  -- Check Prime Strength (all units)
  local globalBuffs = bf.itemBuffs and bf.itemBuffs.global
  if globalBuffs then
    local ps = globalBuffs.primeStrength
    if ps and ps.active then
      local now = love.timer.getTime()
      if (now - (ps.t0 or 0)) < (ps.dur or 0) then
        mul = mul * (ps.atkMul or 1.0)
      end
    end

    -- Check Forest Fragment (ranged units only: archer or mage role)
    local ff = globalBuffs.forestFragment
    if ff and ff.active and unitInfo then
      local now = love.timer.getTime()
      if (now - (ff.t0 or 0)) < (ff.dur or 0) then
        local role = unitInfo.role
        local dist = unitInfo.distance or 0
        local isRanged = (role == 'archer') or (role == 'mage') or (dist >= 100)
        if isRanged then
          mul = mul * (ff.atkMul or 1.15)
        end
      end
    end
  end

  local alive = 0
  for _, ally in ipairs(bf.allies or {}) do
    if ally and ally.alive and not ally.dying and (tonumber(ally.hp) or 0) > 0 then
      alive = alive + 1
    end
  end

  local purchased = (bf.ui and bf.ui._itemPurchased)
    or bf._itemPurchased
    or (ctx and ctx._itemPurchased)
  if type(purchased) == 'table' then
    for _, item in ipairs(purchased) do
      if item and item.key == 'BattleCryItem'
          and alive >= (tonumber(item.requiredAllies) or 5) then
        local values = item.atkBonus
        local level = math.max(1, math.floor(tonumber(item.level or 1) or 1))
        local bonus = type(values) == 'table'
          and tonumber(values[math.min(level, #values)] or values[#values])
          or 0
        mul = mul * (1 + (bonus or 0))
      elseif item and item.key == 'SolitaryOath'
          and alive <= (tonumber(item.maxAllies) or 3) then
        local values = item.atkBonus
        local level = math.max(1, math.floor(tonumber(item.level or 1) or 1))
        local bonus = type(values) == 'table'
          and tonumber(values[math.min(level, #values)] or values[#values])
          or 0
        mul = mul * (1 + (bonus or 0))
      end
    end
  end

  return mul
end

-- Item buff helper: returns true if Brick Shield HP buff is active
local function isItemHpBuffActive(ctx)
  -- ctx can be either a battlefield object directly or a ui object with .battlefield
  local bf = ctx
  if ctx and ctx.battlefield then
    bf = ctx.battlefield
  end
  if not (bf and bf.itemBuffs and bf.itemBuffs.global) then return false end
  local bs = bf.itemBuffs.global.brickShield
  if bs and bs.active then
    local now = love.timer.getTime()
    if (now - (bs.t0 or 0)) < (bs.dur or 0) then
      return true
    end
  end
  return false
end

local STAT_LABEL_ICON = {
  HP = 'hp', ATK = 'atk', ASPD = 'aspd', DIST = 'dist', PWR = 'pwr',
}

local STAT_ICON_TOOLTIP_TEXT_KEY = {
  hp = 'stat_tooltip_hp',
  atk = 'stat_tooltip_atk',
  aspd = 'stat_tooltip_aspd',
  dist = 'stat_tooltip_dist',
  pwr = 'stat_tooltip_pwr',
}

local function resolveStatLabelIcon(label)
  if not label then return nil end
  if STAT_LABEL_ICON[label] then return STAT_LABEL_ICON[label] end
  local up = string.upper(tostring(label))
  return STAT_LABEL_ICON[up]
end

local function getTooltipStatIcon(assets, key)
  if not (assets and key) then return nil end
  return assets.tooltipStatIcons and assets.tooltipStatIcons[key] or nil
end

local function statLabelAdvanceForLine(assets, ln, font, lnScale)
  local key = ln.labelIcon or resolveStatLabelIcon(ln.label)
  local icon = getTooltipStatIcon(assets, key)
  if icon then
    return math.floor(icon:getWidth() * (lnScale or 1) + 4 + 0.5)
  end
  if ln.label then
    return measureWidth(font, ln.label .. ': ', lnScale)
  end
  return 0
end

local function drawTooltipStatLabel(t, assets, ln, x, y, lnScale, font, baseAlpha, mul, iconTint)
  local key = ln.labelIcon or resolveStatLabelIcon(ln.label)
  local icon = getTooltipStatIcon(assets, key)
  if icon then
    local textH = measureHeight(font, lnScale)
    local iconH = icon:getHeight() * lnScale
    -- Match text baseline slightly better (icons felt a hair high)
    local iconY = math.floor(y + (textH - iconH) * 0.5 + 0.5) + 1
    if type(iconTint) == 'table' and iconTint[1] ~= nil then
      love.graphics.setColor(iconTint[1], iconTint[2], iconTint[3],
        (iconTint[4] or 1) * (baseAlpha or 1) * (mul or 1))
    else
      love.graphics.setColor(1, 1, 1, (baseAlpha or 1) * (mul or 1))
    end
    love.graphics.draw(icon, x, iconY, 0, lnScale, lnScale)
    local mx, my = t and t.mouseX, t and t.mouseY
    local iconW, iconHScaled = icon:getWidth() * lnScale, icon:getHeight() * lnScale
    if STAT_ICON_TOOLTIP_TEXT_KEY[key] and mx and my
      and ((baseAlpha or 1) * (mul or 1)) > 0.05
      and mx >= x and mx <= x + iconW
      and my >= iconY and my <= iconY + iconHScaled then
      t._statIconHover = { key = key, x = x, y = iconY, w = iconW, h = iconHScaled }
    end
    return x + icon:getWidth() * lnScale + 4
  end
  if ln.label then
    local lcol = ln.labelColor or COLORS.label
    if lcol == 'prism' then
      local cfg = (t.ui and t.ui.tooltipCfg and t.ui.tooltipCfg.iconFoil)
                or (t.ui and t.ui.tooltip and t.ui.tooltip.iconFoil)
                or (t.ui and t.ui.battle and (t.ui.battle.jackpotFoil or t.ui.battle.jackpotRainbow))
                or {}
      local cycleSec = (cfg.cycleSec or 4.0)
      local phase = (love.timer.getTime() / cycleSec) * 2 * math.pi
      local pr = 0.60 + 0.40 * math.sin(phase + 0.0)
      local pg = 0.45 + 0.30 * math.sin(phase + 2.1)
      local pb = 0.80 + 0.20 * math.sin(phase + 4.2)
      love.graphics.setColor(pr, pg, pb, (baseAlpha or 1) * (mul or 1))
    else
      love.graphics.setColor(lcol[1], lcol[2], lcol[3], (lcol[4] or 1) * (baseAlpha or 1) * (mul or 1))
    end
    love.graphics.print(ln.label .. ': ', x, y, 0, lnScale, lnScale)
    return x + measureWidth(font, ln.label .. ': ', lnScale)
  end
  return x
end

local function getAbsorbLvGain(victim)
  local baseGain = 1
  if not victim then return baseGain end
  local bonus = 0
  local imprints = victim.imprints
  if type(imprints) == 'table' then
    for _, imp in pairs(imprints) do
      if imp then
        local r = imp.rarity or 'normal'
        local rb = 1
        if r == 'advanced' then rb = 2
        elseif r == 'rare' then rb = 3
        elseif r == 'legendary' or r == 'legend' then rb = 4
        elseif r == 'prism' then rb = 5
        end
        local ilv = math.max(1, tonumber(imp.level) or 1)
        bonus = bonus + rb + (ilv - 1)
      end
    end
  end
  local lvBonus = math.floor((tonumber(victim.absorbLV or 0) or 0) / 10)
  return baseGain + bonus + lvBonus
end

local function buildLayout(ui, info, maxWidth, assets, ruRef, heldRef, predSrcSym, bf)
  local font = ui.font
  -- Force tooltip to use minimal scale regardless of ui.fontScale
  local titleScale = 1  -- Title at 1x (10px)
  local statScale = 1  -- Stats at 1x
  local lineSpacing = 5  -- More comfortable spacing between lines
  local titleSpacing = 4  -- After title; thinSep follows so keep tight
  local titleLeftNudge = 0 -- Keep left padding equal to top padding for symmetry
  -- Icon advance width (layout space reserved). Use small icon width if available, else real width, else fallback.
  local iconAdvance = 0
  do
    local sym = info and info.sym
    local iconImg
    if assets and assets.iconsSmall and sym and assets.iconsSmall[sym] then
      iconImg = assets.iconsSmall[sym]
    elseif assets and assets.icons and sym and assets.icons[sym] then
      iconImg = assets.icons[sym]
    end
    if iconImg then
      iconAdvance = iconImg:getWidth() + 2 -- image width at 1x + small gap
    else
      iconAdvance = 12 -- conservative default
    end
  end
  local lines = {}
  -- PWR row on unit hover tooltip: sandbox debug only
  local sandboxHoverShowPWR = (bf and bf.sandboxMode == true)
  -- Color for improved stats (match prediction next/delta green)
  local upCol = {0.6, 1.0, 0.6, 1}
  -- Title line: default or prediction
  if info and info.prediction then
    table.insert(lines, { label=nil, value=lang.getText('absorb_prediction', _G.currentGameLang or 'ko'), isTitle=true, scale=titleScale, icon=nil, predNote=true })
  else
    -- Title color: based on unit grade (separate from rank)
    local grade = (info and info.grade) or (ruRef and ruRef.grade)
    local rcol = {1,1,1,1}
    if grade == 'advanced' then rcol = {0.6, 1.0, 0.6, 1}
    elseif grade == 'rare' then rcol = {0.6, 0.75, 1.0, 1}
    elseif grade == 'legendary' then rcol = {0.99, 0.80, 0.22, 1}
    end
    local titleLine = {
      label=nil,
      value=tostring(info.class or ''),
      isTitle=true,
      scale=titleScale,
      icon=info.sym,
      titleColor=rcol,
      iconColor=rcol,
    }
    -- Mark icon for foil overlay when unit is prism/jackpot
    -- Prefer explicit info flag; also fall back to roster ref if provided (covers symbol-only fallback cases)
    do
      local foil = (info and info.jackpot5th) or (ruRef and ruRef.jackpot5th)
      if foil then titleLine.iconFoil = true end
    end
    table.insert(lines, titleLine)
  end
  -- Thin rule under title (same style as class skill tooltip name/desc separator)
  table.insert(lines, { kind = 'thinSep', padBefore = 1, padAfter = 1 })
  if info and info.prediction and info.pred then
    -- Prediction body with fixed order: HP, ATK, ASPD, DIST, (+ PWR sandbox only), 등급, (각성까지)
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
    local function fmtPct(frac)
      -- Display integer percent (0..100), no rounding to steps of 5
      local raw = ((frac or 0) * 100)
      local v = math.max(0, math.min(100, math.floor(raw + 0.5)))
      return tostring(v) .. '%'
    end
    local function fmtNum(n, prec)
      if not prec or prec <= 0 then
        return fmtInt(n)
      end
      local p = math.max(0, math.floor(prec + 0.5))
      local m = 10 ^ p
      local v = math.floor(((n or 0) * m) + 0.5) / m
      -- ensure fixed decimals
      return string.format('%.' .. tostring(p) .. 'f', v)
    end
    local function makeDeltaLine(label, cur, nxt, opts)
      opts = opts or {}
      local delta = (nxt or 0) - (cur or 0)
      local arrow = (delta>0 and '▲') or (delta<0 and '▼') or '—'
      local vcol = (delta>0 and {0.6,1.0,0.6,1}) or (delta<0 and {1.0,0.55,0.55,1}) or {0.7,0.7,0.7,1}
      local curStr = (opts.isPercent and fmtPct(cur)) or fmtNum(cur, opts.precision)
      local nxtStr = (opts.isPercent and fmtPct(nxt)) or fmtNum(nxt, opts.precision)
      local dstr
      if opts.isPercent then
        -- Integer percent delta
        local rCur = math.max(0, math.min(100, math.floor(((cur or 0) * 100) + 0.5)))
        local rNxt = math.max(0, math.min(100, math.floor(((nxt or 0) * 100) + 0.5)))
        local dltp = rNxt - rCur
        dstr = string.format('(%s%d%%) %s', (dltp>0 and '+') or (dltp<0 and '-') or '', math.abs(dltp), arrow)
      else
        local dAbs = (opts.precision and opts.precision > 0) and fmtNum(math.abs(delta), opts.precision) or fmtInt(math.abs(delta))
        dstr = string.format('(%s%s) %s', (delta>0 and '+') or (delta<0 and '-') or '', dAbs, arrow)
      end
      return {
        labelIcon = resolveStatLabelIcon(label),
        value=string.format('%s → %s  %s', curStr, nxtStr, dstr),
        scale=statScale,
        valueColor=vcol,
        parts={ cur=curStr, nxt=nxtStr, delta=dstr, nxtColor=vcol, deltaColor=vcol, curColor=opts.curColor }
      }
    end

    local pred = info.pred or {}

    -- Evolution helper: per-class max rank
    local function getMaxRankForSym(sym, grade)
      local m = (Const and Const.maxRankByGrade) or { normal = 3, advanced = 3, rare = 3, legendary = 3, prism = 3 }
      return m[grade or 'normal'] or 1
    end
    local function isMaxTier(sym, rank, grade)
      local r = tonumber(rank or 1) or 1
      return r >= getMaxRankForSym(sym or 'W', grade)
    end
    -- Current base values (apply active item buffs to current stats)
    local curHP = (info.hpMax or info.hp or 0)
    local atkMul = getItemAtkMul(bf or ui)
    local curATK = (info.atk or 0) * atkMul
    local curASPD = (info.aspd or 0)
    local curDIST = (info.distance or 0)
    -- Recompute current PWR from buffed stats for consistency
    local curPWR = (Power and Power.power) and (function()
      local p = Power.power(curHP, curATK, curASPD)
      if type(p)=='table' then return p[1] or 0 else return p end
    end)() or 0
  -- Predicted values from absorb only (fallback to current)
  local nxtHP_abs = (pred.hp and pred.hp.nxt) or curHP
  local nxtATK_abs = (pred.atk and pred.atk.nxt) or curATK
  local nxtASPD_abs = (pred.aspd and pred.aspd.nxt) or curASPD
    -- Display scaling for ASPD (visual only)
    local aspdScale = 1
    do
      local uic = (Const and Const.ui and Const.ui.aspd) or nil
      aspdScale = (uic and uic.displayScale) or 1
      if aspdScale <= 0 then aspdScale = 1 end
    end
    local curASPD_disp = math.floor((curASPD * aspdScale) + 0.5)
    -- Baseline (rank-1 symbol stats) for "already upgraded" green tint in prediction view
    local baseInfo = (info and info.sym) and infoFromSymbol(info.sym) or nil
    local m = GRADE_MULT[info.grade or 'normal'] or GRADE_MULT.normal
    local baseHP_i = baseInfo and math.floor(((baseInfo.hpMax or baseInfo.hp or 0) * m.hp) + 0.5) or 0
    local baseATK_i = baseInfo and math.floor(((baseInfo.atk or 0) * m.atk) + 0.5) or 0
    local baseASPD_disp = baseInfo and math.floor(((baseInfo.aspd or 0) * m.aspd * aspdScale) + 0.5) or 0
    local baseDIST_i = baseInfo and math.floor(baseInfo.distance or 0) or 0
    local curHP_i = math.floor((curHP or 0) + 0.5)
    local curATK_i = math.floor((curATK or 0) + 0.5)
    local curDIST_i = math.floor((curDIST or 0) + 0.5)
    local curUpHP = (curHP_i > baseHP_i)
    local curUpATK = (curATK_i > baseATK_i)
    local curUpASPD = (curASPD_disp > baseASPD_disp)
    local curUpDIST = (curDIST_i > baseDIST_i)
    local curUpASPD = (curASPD_disp > baseASPD_disp)
  -- Determine if this absorb triggers a promotion (any rank -> next rank)
    local willPromote = false
    local promoteFromRank = (info.rank or 1)
    local promoteToRank = promoteFromRank + 1
    local lvGain = getAbsorbLvGain(heldRef)
    do
      local thresholds = (Const and Const.rankThresholds and Const.rankThresholds[info.grade or 'normal']) or {}
      local thr = thresholds[promoteFromRank] or 999
      local lvNow = info.absorbLV or 0
      willPromote = (not isMaxTier(info.sym, promoteFromRank, info.grade)) and ((lvNow + lvGain) >= thr)
    end

    -- Apply explosion (stack + class PWR bonus) if this absorb triggers a promotion; include 1->2 multipliers when applicable
    local nxtHP, nxtATK, nxtASPD = nxtHP_abs, nxtATK_abs, nxtASPD_abs
    local dHP_abs, dATK_abs, dASPD_abs = (nxtHP_abs - curHP), (nxtATK_abs - curATK), (nxtASPD_abs - curASPD)
    local dHP_prom, dATK_prom, dASPD_prom = 0, 0, 0
    do
      local function getPromotionWeightsByGrade(g)
        return 0.40, 0.50, 0.10
      end

      local function getPWR(hp, atk, aspd)
        local p = (Power and Power.power) and Power.power(hp or 0, atk or 0, aspd or 0) or 0
        return (type(p) == 'table') and (p[1] or 0) or (p or 0)
      end

      local wHP, wATK, wASPD = getPromotionWeightsByGrade(info and info.grade)
      -- Determine if this absorb crosses the current promotion threshold
      local rNow = (info.rank or 1)
      local lvNow = info.absorbLV or 0
      local thresholds = (Const and Const.rankThresholds and Const.rankThresholds[info.grade or 'normal']) or {}
      local thr = thresholds[rNow] or 999
      local crosses = (not isMaxTier(info.sym, rNow, info.grade)) and ((lvNow + lvGain) >= thr)
      local is2to3ClassSelect = false
      if crosses and rNow == 2 then
        -- If subclass not chosen yet, selection modal will open; keep minimal tooltip later
        local hasSubclass = (ruRef and (ruRef.subclassName or ruRef.subclass)) and true or false
        if not hasSubclass then
          is2to3ClassSelect = true
        end
      end
      -- If target is already at class max-tier, use MAX-tier immediate growth instead of promotion path
      if isMaxTier(info.sym, rNow, info.grade) then
        -- Unified MAX-tier: normal target ΔPWR with bonus multiplier
        local evoCfg = (Const and Const.evolution) or {}
        local bd = (evoCfg and evoCfg.baseDeltaPWR) or {}
        local bonusMult = (evoCfg and evoCfg.maxTierBonus) or 1.25
        -- Determine absorb type from source symbol (passed down) when available
        local absorbType = predSrcSym or ((pred and pred.atk and 'S') or (pred and pred.hp and 'W') or (pred and pred.aspd and 'A') or nil)
        -- Current stats
        local curHP2, curATK2, curASPD2 = curHP, curATK, curASPD
        -- Victim stats + rank
        local vRank2 = (pred and pred.vTier) or 1
        local vHP2, vATK2, vASPD2 = 0,0,0
        if heldRef and heldRef.stats then
          vHP2 = heldRef.stats.hp or 0
          vATK2 = heldRef.stats.atk or 0
          vASPD2 = heldRef.stats.aspd or 0
        else
          local srcInfo2 = infoFromSymbol(absorbType or 'W')
          vHP2 = srcInfo2.hp or 0; vATK2 = srcInfo2.atk or 0; vASPD2 = srcInfo2.aspd or 0
        end
        local victimP2 = getPWR(vHP2, vATK2, vASPD2)
        local absorberP2 = math.max(1, getPWR(curHP2, curATK2, curASPD2))
        local rankMult2 = (vRank2 >= 5 and 2.2) or (vRank2 >= 4 and 1.8) or (vRank2 >= 3 and 1.5) or (vRank2 >= 2 and 1.2) or 1.0
        local effRatio2 = victimP2 / math.max(1, absorberP2)
        local effFloor2 = math.max(0.2, effRatio2)
        local softCap2 = math.pow(effFloor2, 0.6)
        local baseDP2 = ((bd.base or 58) + absorberP2 * (bd.scaleByAbsorber or 0))
        local targetDP2 = baseDP2 * rankMult2 * softCap2 * (bonusMult or 1.0)
        -- Apply per-type upgrades with ASPD damping for Archer/Mage
        if absorbType == 'W' then
          local d = (Power.solveDeltaHP and Power.solveDeltaHP(curHP2, curATK2, curASPD2, targetDP2)) or 0
          nxtHP_abs = math.max(1, curHP2 + math.floor(d + 0.5))
          dHP_abs = nxtHP_abs - curHP
          if not (pred and pred.hp) then pred.hp = { cur = curHP, nxt = nxtHP_abs } end
        elseif absorbType == 'S' then
          local d = (Power.solveDeltaATK and Power.solveDeltaATK(curHP2, curATK2, curASPD2, targetDP2)) or 0
          nxtATK_abs = math.max(0, curATK2 + math.floor(d + 0.5))
          dATK_abs = nxtATK_abs - curATK
          if not (pred and pred.atk) then pred.atk = { cur = curATK, nxt = nxtATK_abs } end
        elseif absorbType == 'A' then
          local d = (Power.solveDeltaASPD and Power.solveDeltaASPD(curHP2, curATK2, curASPD2, targetDP2)) or 0
          do
            local ag = (evoCfg and evoCfg.aspdGrowth) or {}
            d = d * (ag.internalScale or 1.0)
          end
          nxtASPD_abs = math.max(0.05, curASPD2 + d)
          dASPD_abs = nxtASPD_abs - curASPD
          if not (pred and pred.aspd) then pred.aspd = { cur = curASPD, nxt = nxtASPD_abs } end
        elseif absorbType == 'M' then
          local half2 = targetDP2 * 0.5
          local dATKx = (Power.solveDeltaATK and Power.solveDeltaATK(curHP2, curATK2, curASPD2, half2)) or 0
          local dASPDx = (Power.solveDeltaASPD and Power.solveDeltaASPD(curHP2, curATK2, curASPD2, half2)) or 0
          do
            local ag = (evoCfg and evoCfg.aspdGrowth) or {}
            dASPDx = dASPDx * (ag.internalScale or 1.0)
          end
          nxtATK_abs = math.max(0, curATK2 + math.floor(dATKx + 0.5))
          nxtASPD_abs = math.max(0.05, curASPD2 + dASPDx)
          dATK_abs = nxtATK_abs - curATK
          dASPD_abs = nxtASPD_abs - curASPD
          if not (pred and pred.atk) then pred.atk = { cur = curATK, nxt = nxtATK_abs } end
          if not (pred and pred.aspd) then pred.aspd = { cur = curASPD, nxt = nxtASPD_abs } end
        elseif absorbType == 'H' then
          -- Cavalry: split target ΔPWR into half HP and half ATK
          local half2 = targetDP2 * 0.5
          local dHPx = (Power.solveDeltaHP and Power.solveDeltaHP(curHP2, curATK2, curASPD2, half2)) or 0
          local dATKx = (Power.solveDeltaATK and Power.solveDeltaATK(curHP2, curATK2, curASPD2, half2)) or 0
          nxtHP_abs = math.max(1, curHP2 + math.floor(dHPx + 0.5))
          nxtATK_abs = math.max(0, curATK2 + math.floor(dATKx + 0.5))
          dHP_abs = nxtHP_abs - curHP
          dATK_abs = nxtATK_abs - curATK
          if not (pred and pred.hp) then pred.hp = { cur = curHP, nxt = nxtHP_abs } end
          if not (pred and pred.atk) then pred.atk = { cur = curATK, nxt = nxtATK_abs } end
        elseif absorbType == 'D' then
          -- Duelist: split target ΔPWR into 1/3 HP, 1/3 ATK, 1/3 ASPD
          local third2 = targetDP2 / 3
          local dHPx = (Power.solveDeltaHP and Power.solveDeltaHP(curHP2, curATK2, curASPD2, third2)) or 0
          local dATKx = (Power.solveDeltaATK and Power.solveDeltaATK(curHP2, curATK2, curASPD2, third2)) or 0
          local dASPDx = (Power.solveDeltaASPD and Power.solveDeltaASPD(curHP2, curATK2, curASPD2, third2)) or 0
          do
            local ag = (evoCfg and evoCfg.aspdGrowth) or {}
            dASPDx = dASPDx * (ag.internalScale or 1.0)
          end
          nxtHP_abs = math.max(1, curHP2 + math.floor(dHPx + 0.5))
          nxtATK_abs = math.max(0, curATK2 + math.floor(dATKx + 0.5))
          nxtASPD_abs = math.max(0.05, curASPD2 + dASPDx)
          dHP_abs = nxtHP_abs - curHP
          dATK_abs = nxtATK_abs - curATK
          dASPD_abs = nxtASPD_abs - curASPD
          if not (pred and pred.hp) then pred.hp = { cur = curHP, nxt = nxtHP_abs } end
          if not (pred and pred.atk) then pred.atk = { cur = curATK, nxt = nxtATK_abs } end
          if not (pred and pred.aspd) then pred.aspd = { cur = curASPD, nxt = nxtASPD_abs } end
        end
        nxtHP, nxtATK, nxtASPD = nxtHP_abs, nxtATK_abs, nxtASPD_abs
        -- For MAX-tier, do not change gauge prediction
        if pred and pred.gauge then
          pred.gauge.nxt = pred.gauge.cur
        end
        crosses = false
      end
      if crosses then
        -- Promotion target: (Rank 1 Level 0 Power) * nxtTotal
        local evo = (Const and Const.evolution) or {}
        local rm = (evo and evo.rankMultipliers and evo.rankMultipliers[info.grade or 'normal']) or {}
        local curTotal = tonumber(rm[rNow] or 1.0) or 1.0
        local nxtTotal = tonumber(rm[rNow + 1] or curTotal) or curTotal
        
        -- Calculate power at Level 0 (Rank 1) to use as the base for multipliers.
        -- nxtHP_abs etc already include the absorb level bonus.
        local absM = evo.getAbsorbLvMultipliers(nxtLv)
        local p0 = getPWR(nxtHP_abs / absM.hp, nxtATK_abs / absM.atk, nxtASPD_abs / absM.aspd)
        local targetP = (p0 / curTotal) * nxtTotal

        -- Sequential solve (matches battlefield.lua): HP -> ATK -> ASPD
        local curP = getPWR(nxtHP_abs, nxtATK_abs, nxtASPD_abs)
        local rem = targetP - curP
        if rem > 0.01 then
          -- 1) HP
          local shareHP = rem * wHP
          local dHPx = (Power.solveDeltaHP and Power.solveDeltaHP(nxtHP_abs, nxtATK_abs, nxtASPD_abs, shareHP)) or 0
          local stepHP = math.max(0, math.floor(dHPx + 0.5))
          nxtHP = math.max(1, nxtHP_abs + stepHP)

          curP = getPWR(nxtHP, nxtATK_abs, nxtASPD_abs)
          rem = targetP - curP

          -- 2) ATK
          if rem > 0.01 then
            local denom = wATK + wASPD
            if denom <= 1e-9 then denom = 1 end
            local shareATK = rem * (wATK / denom)
            local dATKx = (Power.solveDeltaATK and Power.solveDeltaATK(nxtHP, nxtATK_abs, nxtASPD_abs, shareATK)) or 0
            local stepATK = math.max(0, math.floor(dATKx + 0.5))
            nxtATK = math.max(0, nxtATK_abs + stepATK)

            curP = getPWR(nxtHP, nxtATK, nxtASPD_abs)
            rem = targetP - curP
          else
            nxtATK = nxtATK_abs
          end

          -- 3) ASPD
          if rem > 0.01 then
            local dASPDx = (Power.solveDeltaASPD and Power.solveDeltaASPD(nxtHP, nxtATK, nxtASPD_abs, rem)) or 0
            do
              local evoCfg = (Const and Const.evolution) or {}
              local ag = (evoCfg and evoCfg.aspdGrowth) or {}
              dASPDx = dASPDx * (ag.internalScale or 1.0)
            end
            nxtASPD = math.max(0.05, nxtASPD_abs + math.max(0, dASPDx))
          else
            nxtASPD = nxtASPD_abs
          end
        else
          nxtHP, nxtATK, nxtASPD = nxtHP_abs, nxtATK_abs, nxtASPD_abs
        end

        dHP_prom = nxtHP - nxtHP_abs
        dATK_prom = nxtATK - nxtATK_abs
        dASPD_prom = nxtASPD - nxtASPD_abs

        -- Existing older explosion/subclass logic is bypassed by treating it as applied.
        local deltaP = 0
        -- Special handling for 2 -> 3: apply subclass-specific multipliers consistent with gameplay
        local appliedSubclassMult = false
        if (rNow == 2) then
          -- Determine subclass (if already chosen on this roster unit)
          local subName = ruRef and (ruRef.subclassName or ruRef.subclass) or nil
          local subKey  = ruRef and ruRef.subclassKey or nil
          local fHP, fATK, fASPD, pwrMult = 1.0, 1.0, 1.0, 1.0
          if subName then
            local pFHP, pFATK, pFASPD, pPwrMult, pUG = PromotionStats.getPromotionMultipliers({
              id = subName,
              name = subName,
              asset = subKey,
              sym = ruRef.sym,
              rank = rNow + 1,
              choiceIndex = nil
            })
            if pFHP then fHP = pFHP end
            if pFATK then fATK = pFATK end
            if pFASPD then fASPD = pFASPD end
            if pPwrMult then pwrMult = pPwrMult end
            -- usedGenericRank (pUG) ignored in tooltip
          end
          -- If subclass is known (not default 1.0 multipliers), apply it now
          if subName and (fHP ~= 1.0 or fATK ~= 1.0 or fASPD ~= 1.0 or pwrMult ~= 1.0) then
            -- Fixed per-stat multipliers first
            local hpBase = math.max(1, math.floor(nxtHP_abs * fHP + 0.5))
            local atkBase = math.max(0, math.floor(nxtATK_abs * fATK + 0.5))
            local aspdBase = math.max(0.05, nxtASPD_abs * fASPD)
            -- Amplified explosion with subclass PWR multiplier
            if deltaP > 0 then
              local scaled = (deltaP * (pwrMult or 1.0))
              local rem = scaled
              -- 1) HP
              local shareHP = rem * wHP
              local dHPx = (Power.solveDeltaHP and Power.solveDeltaHP(nxtHP_abs, nxtATK_abs, nxtASPD_abs, shareHP)) or 0
              local stepHP = math.max(0, math.floor(dHPx + 0.5))
              nxtHP = hpBase + stepHP
              
              local curP = getPWR(nxtHP, nxtATK_abs, nxtASPD_abs)
              rem = scaled - (curP - baseP)
              
              -- 2) ATK
              if rem > 0.01 then
                local denom = wATK + wASPD
                if denom <= 1e-9 then denom = 1 end
                local shareATK = rem * (wATK / denom)
                local dATKx = (Power.solveDeltaATK and Power.solveDeltaATK(nxtHP, nxtATK_abs, nxtASPD_abs, shareATK)) or 0
                local stepATK = math.max(0, math.floor(dATKx + 0.5))
                nxtATK = atkBase + stepATK
                
                curP = getPWR(nxtHP, nxtATK, nxtASPD_abs)
                rem = scaled - (curP - baseP)
              else
                nxtATK = atkBase
              end
              
              -- 3) ASPD
              if rem > 0.01 then
                local dASPDx = (Power.solveDeltaASPD and Power.solveDeltaASPD(nxtHP, nxtATK, nxtASPD_abs, rem)) or 0
                do
                  local evoCfg = (Const and Const.evolution) or {}
                  local ag = (evoCfg and evoCfg.aspdGrowth) or {}
                  dASPDx = dASPDx * (ag.internalScale or 1.0)
                end
                nxtASPD = aspdBase + dASPDx
              else
                nxtASPD = aspdBase
              end
              
              dHP_prom = nxtHP - nxtHP_abs
              dATK_prom = nxtATK - nxtATK_abs
              dASPD_prom = nxtASPD - nxtASPD_abs
            else
              nxtHP, nxtATK, nxtASPD = hpBase, atkBase, aspdBase
            end
            appliedSubclassMult = true
          else
            -- Crossing 2->3 without chosen subclass: do not apply explosion yet (selection modal opens)
            appliedSubclassMult = true
            nxtHP, nxtATK, nxtASPD = nxtHP_abs, nxtATK_abs, nxtASPD_abs
          end
        end
      else
        -- No promotion: keep only absorb deltas
        willPromote = false
      end
    end

  local nxtASPD_disp_abs = math.floor((nxtASPD_abs * aspdScale) + 0.5)
    local nxtASPD_disp = math.floor((nxtASPD * aspdScale) + 0.5)
    -- Apply item buff to predicted ATK for display symmetry
    nxtATK = nxtATK * atkMul
    -- Predicted PWR from final predicted stats (includes promotion if any)
    local nxtPWR = (Power and Power.power) and (function()
      local p = Power.power(nxtHP, nxtATK, nxtASPD)
      if type(p)=='table' then return p[1] or 0 else return p end
    end)() or curPWR

    -- Helper: breakdown delta line (등급, 승급)
    local function makeDeltaLineBreakdown(label, cur, nxt, dAbs, dProm, opts)
      opts = opts or {}
      local arrow = (nxt>cur and '▲') or (nxt<cur and '▼') or '—'
      local vcol = (nxt>cur and {0.6,1.0,0.6,1}) or (nxt<cur and {1.0,0.55,0.55,1}) or {0.7,0.7,0.7,1}
      local function fmtVal(x)
        if opts.precision and opts.precision>0 then return fmtNum(x, opts.precision) else return fmtInt(x) end
      end
      local curStr = fmtVal(cur)
      local nxtStr = fmtVal(nxt)
      local dAbsStr = fmtVal(math.abs(dAbs))
      local dPromStr = fmtVal(math.abs(dProm))
      local breakdown = ''
      if math.abs(dProm) > 0 then
        -- Build components and omit zero-absorb case per request
        local parts = {}
        if math.abs(dAbs) > 0 then table.insert(parts, string.format(lang.getText('absorb_grade_delta_fmt', _G.currentGameLang or 'ko'), dAbsStr)) end
        if math.abs(dProm) > 0 then table.insert(parts, string.format(lang.getText('absorb_promotion_delta_fmt', _G.currentGameLang or 'ko'), dPromStr)) end
        breakdown = string.format('(%s)', table.concat(parts, ', '))
      else
        local dTotal = nxt - cur
        local dStr = fmtVal(math.abs(dTotal))
        breakdown = string.format('(%s%s) %s', (dTotal>0 and '+') or (dTotal<0 and '-') or '', dStr, arrow)
      end
      return {
        labelIcon = resolveStatLabelIcon(label),
        value=string.format('%s → %s  %s', curStr, nxtStr, breakdown),
        scale=statScale,
        valueColor=vcol,
        parts={ cur=curStr, nxt=nxtStr, delta=breakdown, nxtColor=vcol, deltaColor=vcol, curColor=opts.curColor },
      }
    end

    -- Minimal 2->3 indicator: when crossing 2->3 without a chosen subclass, show only "클래스 승급"
    if (function()
      -- Recompute quick condition inline safely
      local rNow2 = (info.rank or 1)
      if rNow2 ~= 2 then return false end
      local thresholds2 = (Const and Const.rankThresholds and Const.rankThresholds[info.grade or 'normal']) or {}
      local thr2 = thresholds2[rNow2] or 999
      local lvNow2 = info.absorbLV or 0
      local crosses2 = ((lvNow2 + 1) >= thr2)
      local hasSubclass2 = (ruRef and (ruRef.subclassName or ruRef.subclass)) and true or false
      return (crosses2 and (not hasSubclass2))
    end)() then
      -- Insert a single blue line
      table.insert(lines, { label = nil, value = lang.getText('class_promotion', _G.currentGameLang or 'ko'), isTitle = true, scale = statScale, icon = nil, titleColor = {0.6, 0.75, 1.0, 1} })
    else
      local hpLn, atkLn, aspdLn, distLn
      if pred.hp or willPromote or math.abs(dHP_abs) > 0 or math.abs(dHP_prom) > 0 then
        hpLn = makeDeltaLineBreakdown('HP', curHP, nxtHP, dHP_abs, dHP_prom, { curColor = (curUpHP and upCol) or nil })
      else
        local hpBuffActive = isItemHpBuffActive(bf or ui)
        local hpColor = (hpBuffActive or curUpHP) and upCol or nil
        hpLn = { labelIcon = 'hp', value = tostring(fmtInt(curHP)), scale = statScale, valueColor = hpColor }
      end
      if pred.atk or willPromote or math.abs(dATK_abs) > 0 or math.abs(dATK_prom) > 0 then
        atkLn = makeDeltaLineBreakdown('ATK', curATK, nxtATK, dATK_abs, dATK_prom, { curColor = (curUpATK and upCol) or nil })
      else
        local atkColor = ((atkMul and atkMul > 1.0) or curUpATK) and upCol or nil
        atkLn = { labelIcon = 'atk', value = tostring(fmtInt(curATK)), scale = statScale, valueColor = atkColor }
      end
      if pred.aspd or willPromote or (nxtASPD_disp ~= curASPD_disp) then
        local dAbsDisp = nxtASPD_disp_abs - curASPD_disp
        local dPromDisp = nxtASPD_disp - nxtASPD_disp_abs
        aspdLn = makeDeltaLineBreakdown('ASPD', curASPD_disp, nxtASPD_disp, dAbsDisp, dPromDisp,
          { curColor = (curUpASPD and upCol) or nil })
      else
        local aspdColor = (curUpASPD and upCol) or nil
        aspdLn = { labelIcon = 'aspd', value = tostring(fmtInt(curASPD_disp)), scale = statScale, valueColor = aspdColor }
      end
      local distColor = (curUpDIST and upCol) or nil
      distLn = { labelIcon = 'dist', value = tostring(fmtInt(curDIST)), scale = statScale, valueColor = distColor }
      table.insert(lines, hpLn)
      table.insert(lines, atkLn)
      table.insert(lines, aspdLn)
      table.insert(lines, distLn)
      if sandboxHoverShowPWR then
        if nxtPWR ~= curPWR then
          table.insert(lines, makeDeltaLine('PWR', curPWR, nxtPWR))
        else
          table.insert(lines, { labelIcon = 'pwr', value = tostring(fmtInt(curPWR)), scale = statScale })
        end
      end
    end
    -- 6) 승급 게이지 (예측에서는 '각성까지' 라인은 표시하지 않음)
  else
    -- Default body
    -- Compare to baseline (symbol) to color improved stats in green
    local base
    if info and info.sym then base = infoFromSymbol(info.sym) end
    local m = GRADE_MULT[info.grade or 'normal'] or GRADE_MULT.normal
  local hpNow = math.floor(((info.hp or 0)) + 0.5)
  local hpMax = math.floor(((info.hpMax or info.hp or 0)) + 0.5)
  -- Apply item buff to ATK for spin-mode/roster tooltips as well
  local atkMul2 = getItemAtkMul(bf or ui, info)
  local atkNowF = (info.atk or 0) * atkMul2
  local atkNow = math.floor(atkNowF + 0.5)
  local baseHP = base and math.floor(((base.hp or base.hpMax or 0) * m.hp) + 0.5) or 0
  local baseATK = base and math.floor(((base.atk or 0) * m.atk) + 0.5) or 0
  local hpBuffActive = isItemHpBuffActive(bf or ui)
  local hpCol = (hpBuffActive) and upCol or (((hpNow > baseHP)) and upCol or COLORS.value)
  -- Force ATK green while item buff is active
  local atkCol = (atkMul2 and atkMul2 > 1.0) and upCol or (((atkNow > baseATK)) and upCol or COLORS.value)
  
  -- Shadow minions: compare against their base stats if available
  if info.isShadowMinion then
     if info.shadowBaseStats then
       local baseShadowHP = math.floor((info.shadowBaseStats.hp or 0) + 0.5)
       local baseShadowATK = math.floor((info.shadowBaseStats.atk or 0) + 0.5)
       hpCol = (hpNow > baseShadowHP) and upCol or COLORS.value
       atkCol = (atkNow > baseShadowATK) and upCol or COLORS.value
     else
       hpCol = COLORS.value
       atkCol = COLORS.value
     end
  end
    
    local hpStr = tostring(hpNow)
    if bf and bf.mode == 'battle' and hpMax > 0 then
      hpStr = string.format("%d/%d", hpNow, hpMax)
    end
    local hpLn = { labelIcon = 'hp', value = hpStr, scale = statScale, valueColor = hpCol }
    local atkLn = { labelIcon = 'atk', value = tostring(atkNow), scale = statScale, valueColor = atkCol }
    local aspdLn
    do
      local uic = (Const and Const.ui and Const.ui.aspd) or nil
      local aspdScale = (uic and uic.displayScale) or 10
      if aspdScale <= 0 then aspdScale = 10 end
      local aspdNow = (info.aspd or 0)
      local aspdBase = base and (base.aspd or 0) or 0
      local aspdDispNow = math.floor(aspdNow * aspdScale + 0.5)
      local aspdDispBase = math.floor(aspdBase * m.aspd * aspdScale + 0.5)
      local downCol = { 1.0, 0.35, 0.25, 1 }
      local aspdCol = ((aspdDispNow > aspdDispBase)) and upCol or COLORS.value
      if info.aspdBuffActive then aspdCol = upCol end
      if info.isShadowMinion then
        if info.shadowBaseStats then
          local baseShadowASPD = info.shadowBaseStats.aspd or 0
          local baseShadowDisp = math.floor(baseShadowASPD * aspdScale + 0.5)
          aspdCol = (aspdDispNow > baseShadowDisp) and upCol or COLORS.value
        else
          aspdCol = COLORS.value
        end
      end
      if info.aspdDebuffActive then aspdCol = downCol end
      aspdLn = { labelIcon = 'aspd', value = tostring(aspdDispNow), scale = statScale, valueColor = aspdCol }
    end
    
    local distNow = math.floor(info.distance or 0)
    local distBase = base and math.floor(base.distance or 0) or 0
    local distCol = (distNow > distBase) and upCol or COLORS.value
    local distLn = { labelIcon = 'dist', value = tostring(distNow), scale = statScale, valueColor = distCol }

    table.insert(lines, hpLn)
    table.insert(lines, atkLn)
    table.insert(lines, aspdLn)
    table.insert(lines, distLn)
    if sandboxHoverShowPWR then
      local pwrVal = (Power and Power.power) and (function()
        local p = Power.power(info.hpMax or info.hp or 0, atkNowF, info.aspd or 0)
        if type(p)=='table' then return p[1] or 0 else return p end
      end)() or (info.power or 0)
      local pwrStr = tostring(math.floor((pwrVal or 0) + 0.5))
      table.insert(lines, { labelIcon = 'pwr', value = pwrStr, scale = statScale })
    end
    -- Skill line (if any concise description provided by runtime)
    if info.skillDesc and (info.skillDesc ~= '') then
      table.insert(lines, {label=lang.getText('skill_label', _G.currentGameLang or 'ko'), value=tostring(info.skillDesc), scale=statScale})
    end
  end

  -- Compute width/height with mixed scales
  local w = 0
  -- Slightly increase and unify padding for all sides; keep integer pixels for crispness
  local scaledPad = math.max(0, math.floor(PADDING * 0.75 + 0.5) - 1)
  local h = scaledPad
  for i, ln in ipairs(lines) do
    local lw = 0
    local lnScale = ln.scale or statScale
    if ln.kind == 'thinSep' then
      lw = 0
    else
    -- Add icon advance for title line
    if ln.icon then
      lw = lw + iconAdvance
    end
    if ln.label or ln.labelIcon then lw = lw + statLabelAdvanceForLine(assets, ln, font, lnScale) end
    if ln.parts then
      lw = lw + measureWidth(font, ln.parts.cur or '', lnScale)
      lw = lw + measureWidth(font, ' → ', lnScale)
      lw = lw + measureWidth(font, ln.parts.nxt or '', lnScale)
      lw = lw + measureWidth(font, '  ', lnScale)
      lw = lw + measureWidth(font, ln.parts.delta or '', lnScale)
    else
      lw = lw + measureWidth(font, ln.value or '', lnScale)
    end
    end
    if lw > w then w = lw end
    -- Use titleSpacing after title line, regular lineSpacing for others
    local spacing = (ln.isTitle and titleSpacing) or lineSpacing
    if ln.kind == 'thinSep' then
      local pb = ln.padBefore or 1
      local pa = ln.padAfter or 2
      local tail = (ln.sepTailSpacing ~= nil) and ln.sepTailSpacing or 1
      h = h + pb + 1 + pa + tail
    else
      h = h + measureHeight(font, lnScale) + spacing
    end
  end
  -- Stars under the absorb gauge (always 5 slots)
  if not (info and info.isShadowMinion) then
    local starsScale = 1
    local starsGapY = 3
    local starPx = 7
    h = h + starsGapY + (starPx * starsScale)
  end
  -- Match top padding for symmetry
  h = h + scaledPad
  -- Slightly increase bottom padding to balance perceived top whitespace
  local bottomExtra = 1
  h = h + bottomExtra
  -- Add minimum width
  local minW = 40
  if minW > w then w = minW end
  -- Outer width is inner + padding both sides
  w = w + scaledPad * 2
  return {
    lines = lines,
    width = floori(w),
    height = floori(h),
    starsScale = starsScale,
    starsGapY = starsGapY,
    starPx = starPx,
  bottomExtra = bottomExtra,
    lineSpacing = lineSpacing,
    scaledPad = scaledPad,
    titleScale = titleScale,
    statScale = statScale,
    iconAdvance = iconAdvance,
    titleLeftNudge = titleLeftNudge,
    titleSpacing = titleSpacing,
  }
end

-- Map rank (1..5) to 3 rarity tiers: 1=일반, 2-3=고급, 4-5=희귀
function rankToTier(rank)
  local r = tonumber(rank or 1) or 1
  -- Names change at ranks: 1=Tier1, 2=Tier2, 3+=Tier3
  if r >= 3 then return 3
  elseif r >= 2 then return 2
  else return 1 end
end

-- Return localized class name per symbol/role and rank tier
-- W: 전사→병사→기사, A: 궁수→석궁수→명궁, S: 창병→창위병→근위병
_G.classNameBy = function(symOrRole, rank, gradeOpt)
  local sym = symOrRole
  if sym == 'archer' or sym == 'MiniArcherMan' then sym = 'A' 
  elseif sym == 'spear' or sym == 'MiniSpearMan' then sym = 'S' 
  elseif sym == 'warrior' or sym == 'MiniSwordMan' then sym = 'W'
  elseif sym == 'mage' or sym == 'MiniMage' then sym = 'M'
  elseif sym == 'cavalry' or sym == 'MiniHorseMan' then sym = 'H'
  elseif sym == 'duelist' or sym == 'MiniPrinceMan' then sym = 'D'
  end
  
  if type(sym) == 'string' and sym:find('ENEMY_') then
    local kind = sym:sub(7)
    local koName = '그림자 ' .. kind
    return lang.translateUnitName(koName, _G.currentGameLang or 'ko')
  end
  
  -- Support Mage ('M') explicitly; default others to 'W'
  if sym ~= 'A' and sym ~= 'S' and sym ~= 'M' and sym ~= 'H' and sym ~= 'D' then sym = 'W' end
  local tier = rankToTier(rank)
  local g = normalizeRarityKey(gradeOpt)
  local koName
  if sym == 'A' then
    if tier == 1 then koName = '궁수' elseif tier == 2 then koName = '석궁수' else koName = '명궁' end
  elseif sym == 'S' then
    if tier == 1 then koName = '창병' elseif tier == 2 then koName = '창위병' else koName = '근위병' end
  elseif sym == 'D' then
    local r = tonumber(rank or 1) or 1
    if r >= 3 then koName = '현자 엘프' elseif r >= 2 then koName = '황제'
    elseif tier == 1 and g == 'advanced' then koName = '드루이드'
    else koName = '결투사' end
  elseif sym == 'H' then
    local r = tonumber(rank or 1) or 1
    if r >= 3 then koName = '중기병'
    elseif r >= 2 then koName = '돌격병'
    elseif tier == 1 and g == 'advanced' then koName = '철기병'
    else koName = '기병' end
  elseif sym == 'M' then
    local r = tonumber(rank or 1) or 1
    if r >= 3 then koName = '대마법사' elseif r >= 2 then koName = '주술사'
    elseif tier == 1 and g == 'advanced' then koName = '마도사'
    else koName = '마법사' end
  else -- 'W'
    if tier == 1 and g == 'legendary' then koName = '해골 투사'
    elseif tier == 1 and g == 'rare' then koName = '투사'
    elseif tier == 1 and g == 'advanced' then koName = '철퇴병'
    elseif tier == 1 then koName = '전사'
    elseif tier == 2 then koName = '병사'
    else koName = '기사' end
  end
  return lang.translateUnitName(koName, _G.currentGameLang or 'ko')
end

function Tooltip.new(ui)
  local t = {
    ui = ui,
    state = 'IDLE', -- IDLE, HOVERING, VISIBLE, PENDING_HIDE
    locked = false,
    hoverT = 0,
    hideT = 0,
    fade = 0, -- 0..1
    target = nil, -- {ref=entity or rosterUnit, kind='ally'|'roster', sym='W'|..., x,y}
    lastTargetRef = nil,
    lastSelectedRef = nil,
    candidate = nil,
    mouseX = 0, mouseY = 0,
    cache = nil, -- {info, layout}
    time = 0,
    _outlineDrawnThisFrame = false,
  pinSide = nil, -- {right=bool, above=bool} pinned when tooltip becomes visible
    -- Crossfade state
    crossT = 0,
    crossPrevLayout = nil,
    crossPrevInfo = nil,
  }

  function t:mousepressed(x, y, button)
    local ui = self.ui or _G.ui
    if ui and ui.pauseOverlayState and ui.pauseOverlayState.active then
      return false
    end
    local battlefield = self.battlefield
    if not battlefield then return false end

    -- Right-click: select (lock) the currently hovered unit.
    -- Uses existing locked/target mechanics.
    if button == 2 then
      -- If a modal is active, consume clicks (no selection changes under modal).
      if battlefield.imprintModal and battlefield.imprintModal.active then
        return true
      end

      local cand = self.candidate

      -- Absorb Mode Preview: show the imprint that would be received when right-clicking a unit.
      if battlefield.absorbMode then
        if cand and cand.ref then
          local imp = getImprintDefFromUnit(cand.ref)
          if imp then
            Imprint.showBattlefieldPreview(imp)
          else
            Imprint.hideBattlefieldPreview()
          end
        else
          Imprint.hideBattlefieldPreview()
        end
      end

      -- Highlight / preview logic if needed, but do NOT toggle off when clicking the same unit.
      if self.locked and self.target and cand and (cand.ref == self.target.ref) then
        -- Return true to consume the click without deselecting.
        return true
      end

      if cand and cand.ref then
        self.locked = true
        self.target = cand
        self.lockedTarget = cand -- Backup of the selected unit target info
        self.state = 'VISIBLE'
        self.fade = 1
        self.pinSide = nil
        return true
      end

      -- Right-click empty space clears selection.
      if self.locked then
        self:toggleLock()
        self.lockedTarget = nil
        if battlefield.absorbMode then 
          Imprint.hideBattlefieldPreview() 
        end
        return true
      end

      return false
    end

    if button ~= 1 then return false end

    -- If the absorb-complete hold pulse is active, dismiss the imprint panel immediately.
    -- We NO LONGER return true here, so the click can fall through to other UI or unit dragging.
    if Imprint and Imprint.isHoldActive and Imprint.isHoldActive()
      and not (battlefield.imprintModal and battlefield.imprintModal.active) then
      if Imprint.cancelHold then Imprint.cancelHold() end
    end

    -- Left-click elsewhere clears selection.
    -- Keep selection when clicking the selected unit itself or its imprint panel.
    if self.locked and self.target and not (battlefield.imprintModal and battlefield.imprintModal.active) then
      local cand = self.candidate
      local clickedSelected = cand and cand.ref and self.target.ref and (cand.ref == self.target.ref)
      local clickedPanel = false
      if (not clickedSelected) and Imprint then
        if Imprint.hitTest and Imprint.hitTest(x, y) then
          clickedPanel = true
        elseif Imprint.absorbLvHitTest and Imprint.absorbLvHitTest(x, y) then
          clickedPanel = true
        end
      end

      if (not clickedSelected) and (not clickedPanel) then
        self:toggleLock()
        -- Do not consume: allow the click to fall through.
      end
    end

    -- Imprint selection modal: click arrow to choose slot and apply.
    if battlefield.imprintModal and battlefield.imprintModal.active then
      -- Modal active: consume all clicks (block underlying UI), 
      -- UNLESS the pause menu is open on top.
      if ui and ui.pauseOverlayState and ui.pauseOverlayState.active then
        return false
      end

      -- Cancel button on the HUD imprint tab
      if Imprint and Imprint.hudHitTest then
        local h2 = Imprint.hudHitTest(x, y)
        if h2 and h2.kind == 'cancel' then
          local tutorial = rawget(_G, 'Tutorial')
          if tutorial and tutorial.requiresAbsorbConfirmOnly and tutorial.requiresAbsorbConfirmOnly() then
            return true
          end
          if Imprint.triggerCancel then
            Imprint.triggerCancel()
          else
            -- Fallback if triggerCancel is missing
            battlefield._imprintModalResolve = nil
            battlefield.imprintModal = nil
          end
          return true
        end
      end

      if Imprint and Imprint.modalHitTest then
        local hit = Imprint.modalHitTest(x, y)
        if hit then
          local tutorial = rawget(_G, 'Tutorial')
          if tutorial and tutorial.requiresAbsorbConfirmOnly and tutorial.requiresAbsorbConfirmOnly()
              and hit.kind ~= 'confirm' and hit.kind ~= 'insert' then
            return true
          end
          local m = battlefield.imprintModal
          local absorber = m and m.absorber

          local victim = m and m.victim
          local maxSlots = tonumber(m and m.maxSlots) or 1

          if hit.kind == 'confirm' then
            battlefield._imprintModalResolve = { absorber = absorber, victim = victim, action = 'confirm' }
            battlefield.imprintModal = nil
            if victim and battlefield.dropRoster then battlefield:dropRoster(victim) end
            return true
          elseif hit.kind == 'upgrade' then
            if Imprint and Imprint.triggerUpgrade then
              Imprint.triggerUpgrade(hit.slot)
            else
              -- Fallback
              local slot = tonumber(hit.slot) or 1
              battlefield._imprintModalResolve = { absorber = absorber, victim = victim, action = 'confirm', slot = slot }
              battlefield.imprintModal = nil
              if victim and battlefield.dropRoster then battlefield:dropRoster(victim) end
            end
            return true
          elseif hit.kind == 'convert' then
            if Imprint and Imprint.triggerConvert then
              Imprint.triggerConvert()
            else
              battlefield._imprintModalResolve = { absorber = absorber, victim = victim, action = 'convert' }
              battlefield.imprintModal = nil
              if victim and battlefield.dropRoster then battlefield:dropRoster(victim) end
            end
            return true
          elseif hit.kind == 'replace' or hit.kind == 'insert' then
            if Imprint and Imprint.triggerConfirm and hit.kind == 'insert' then
              Imprint.triggerConfirm(hit.slot, hit.kind)
            elseif Imprint and Imprint.triggerChange and hit.kind == 'replace' then
              Imprint.triggerChange(hit.slot)
            else
              -- Fallback
              local slot = tonumber(hit.slot) or 1
              if slot < 1 then slot = 1 end
              if slot > maxSlots then slot = maxSlots end
              battlefield._imprintModalResolve = { absorber = absorber, victim = victim, action = hit.kind, slot = slot }
              battlefield.imprintModal = nil
              if victim and battlefield.dropRoster then battlefield:dropRoster(victim) end
            end
            return true
          end
        end
      end
      return true
    end

    return false
  end
  -- Validate that the current target still exists for the current mode
  local function isTargetValid(bf, target)
    if not (bf and target) then return false end
    if bf.gameOver and target.kind == 'ally' and target.ref then
      return target.ref.alive ~= false
    end
    if bf.mode == 'battle' then
      if target.kind == 'enemy' and target.ref and bf.sandboxMode == true then
        for _, e in ipairs(bf.enemies or {}) do
          if e == target.ref and e.alive and not e.dying then return true end
        end
        return false
      end
      if not (target.kind == 'ally' and target.ref) then return false end
      for _, a in ipairs(bf.allies or {}) do
        if a == target.ref and a.alive then return true end
      end
      return false
    else
      -- spin mode: require roster ref to still be present
      if not (target.kind == 'roster' and target.ref) then return false end
      for _, ru in ipairs(bf.rosterUnits or {}) do
        if ru == target.ref then return true end
      end
      return false
    end
  end

  function t:toggleLock()
    self.locked = not self.locked
    if self.locked and self.candidate then
      -- Promote current candidate into target immediately when locking
      if self.target == nil then self.target = self.candidate end
      self.lockedTarget = self.target
      self.state = 'VISIBLE'
      self.fade = 1
      self.pinSide = nil -- will pin on next draw
    elseif not self.locked then
      self.lockedTarget = nil
      -- On unlock, reset to IDLE
      self.state = 'IDLE'
      self.fade = 0
      self.target = nil
      self.pinSide = nil
    end
  end

  -- Determine nearest candidate once per frame
  local function pickCandidate(bf, mx, my, currentTarget)
    local function isMagnusRef(ref, unit, assets)
      if ref and (ref.subclass == '마그누스' or ref.subclassName == '마그누스' or ref.subclassKey == '마그누스') then
        return true
      end
      if assets and assets.units and assets.units['마그누스'] and unit == assets.units['마그누스'] then
        return true
      end
      return false
    end
    local function isChaosRef(ref, unit, assets)
      if ref and (ref.subclass == '카오스' or ref.subclassName == '카오스' or ref.subclassKey == '카오스') then
        return true
      end
      if assets and assets.units and assets.units['카오스'] and unit == assets.units['카오스'] then
        return true
      end
      return false
    end
    local function isCrusherRefLocal(ref, unit, assets)
      if ref and (ref.subclass == '크러셔' or ref.subclassName == '크러셔' or ref.subclassKey == '크러셔') then
        return true
      end
      if assets and assets.units and assets.units['크러셔'] and unit == assets.units['크러셔'] then
        return true
      end
      return false
    end
    local function getBoundsCenterOffsetX(unit, animName, frame, scale)
      if not (unit and unit.bounds) then return 0 end
      local b = unit.bounds[animName] and unit.bounds[animName][frame]
      if not b then b = unit.bounds.idle and unit.bounds.idle[1] end
      if not b then return 0 end
      local fw = unit.frameW or 0
      return (b.x + b.w * 0.5 - fw * 0.5) * (scale or 1)
    end
    -- Render.lua helpers for Magnus hit detection
    local function getStableBoundsCenterOffsetX(unit, scale)
      if not (unit and unit.bounds and unit.bounds.idle and unit.bounds.idle[1]) then return 0 end
      local b = unit.bounds.idle[1]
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
      local cfg = t.ui and t.ui.battle and t.ui.battle.magnusSpriteOffset
      local ox = (cfg and cfg.x) or -3
      local oy = (cfg and cfg.y) or -1
      local s = scale or 1
      return math.floor(ox * s + 0.5), math.floor(oy * s + 0.5)
    end

    local best, bd2, bestY
    local function consider(ref, kind, sym, x, y)
      if ref and ref.isUndyingSoul then return end
      
      -- Apply hit shake offset to center for distance check to match visual position
      local cx, cy = x, y
      if ref and ref.hitShake and ref.hitShake.t and ref.hitShake.dur then
        local u_shake = math.max(0, math.min(1, (ref.hitShake.t or 0) / (ref.hitShake.dur or 0.11)))
        local amp = math.floor((((ref.hitShake.amp or 2) * (1 - u_shake)) + 0.5))
        if amp > 0 then
          local togg = (math.floor((ref.hitShake.t or 0) * 60) % 2 == 0) and -1 or 1
          cx = cx + amp * togg
        end
      end

      local dx, dy = (mx - cx), (my - cy)
      local d2 = dx*dx + dy*dy
      local radius = HOVER_RADIUS
      
      -- Expand pre-filter radius for large units to ensure head/weapons are hoverable
      if isMagnusRef(ref, nil, bf.assets) or isChaosRef(ref, nil, bf.assets) or isCrusherRefLocal(ref, nil, bf.assets) then
        radius = radius * 2.5
      elseif ref and (ref.sym == 'M' or ref.sym == 'D') then
        radius = radius * 2.0
      end

      -- Sticky radius: if already hovering this unit, make it harder to lose
      if currentTarget and currentTarget.ref == ref then
        radius = radius * 1.8
      end
      local enemyColliderHit = false
      if kind == 'enemy' and bf.sandboxMode == true and ref and ref.colX and ref.colY and ref.colW and ref.colH then
        local pad = 0
        enemyColliderHit = mx >= (ref.colX - pad) and mx <= (ref.colX + ref.colW + pad)
          and my >= (ref.colY - pad) and my <= (ref.colY + ref.colH + pad)
      end
      if enemyColliderHit or d2 <= (radius*radius) then
        -- Pixel-perfect alpha hit test against current frame if possible
        local assets = bf.assets
        local unit, animName, frame, frameW, frameH
        if bf.mode == 'battle' and kind == 'ally' and ref then
          if ref.sym == 'W' then
            if assets and assets.units then
              -- Prefer subclass asset if selected
              if ref.subclassKey and assets.units[ref.subclassKey] then
                unit = assets.units[ref.subclassKey]
              elseif ref.subclassName and assets.units[ref.subclassName] then
                unit = assets.units[ref.subclassName]
              else
                local r = (ref.rank or ref.star or 1)
                if r >= 3 and assets.units.MiniSwordMan03 then
                  unit = assets.units.MiniSwordMan03
                elseif r >= 2 and assets.units.MiniSwordMan02 then
                  unit = assets.units.MiniSwordMan02
                else
                  unit = assets.units.MiniSwordMan
                end
              end
            end
          elseif ref.sym == 'A' then
            if assets and assets.units then
              if ref.subclassKey and assets.units[ref.subclassKey] then
                unit = assets.units[ref.subclassKey]
              elseif ref.subclassName and assets.units[ref.subclassName] then
                unit = assets.units[ref.subclassName]
              else
                local r = (ref.rank or ref.star or 1)
                if r >= 3 and assets.units.MiniArcherMan03 then
                  unit = assets.units.MiniArcherMan03
                elseif r >= 2 and assets.units.MiniArcherMan02 then
                  unit = assets.units.MiniArcherMan02
                else
                  unit = assets.units.MiniArcherMan
                end
              end
            end
          elseif ref.sym == 'S' then
            if assets and assets.units then
              if ref.subclassKey and assets.units[ref.subclassKey] then
                unit = assets.units[ref.subclassKey]
              elseif ref.subclassName and assets.units[ref.subclassName] then
                unit = assets.units[ref.subclassName]
              elseif ref.subclass and assets.units[ref.subclass] then
                unit = assets.units[ref.subclass]
              else
                local r = (ref.rank or ref.star or 1)
                if r >= 3 and assets.units.MiniSpearMan03 then
                  unit = assets.units.MiniSpearMan03
                elseif r >= 2 and assets.units.MiniSpearMan02 then
                  unit = assets.units.MiniSpearMan02
                else
                  unit = assets.units.MiniSpearMan
                end
              end
            end
          elseif ref.sym == 'M' then
            if assets and assets.units then
              -- Prefer subclass asset if selected
              if ref.subclassKey and assets.units[ref.subclassKey] then
                unit = assets.units[ref.subclassKey]
              elseif ref.subclassName and assets.units[ref.subclassName] then
                unit = assets.units[ref.subclassName]
              elseif ref.subclass and assets.units[ref.subclass] then
                unit = assets.units[ref.subclass]
              else
                local r = (ref.rank or ref.star or 1)
                local gr = ref and normalizeRarityKey(ref.grade) or 'normal'
                -- Rank priority: 3+ 현자 엘프, 2 주술사, 1★ 고급 마도사, else MiniMage
                if r >= 3 and assets.units['현자 엘프'] then
                  unit = assets.units['현자 엘프']
                elseif r >= 2 and assets.units['주술사'] then
                  unit = assets.units['주술사']
                elseif r <= 1 and gr == 'advanced' and assets.units['마도사'] then
                  unit = assets.units['마도사']
                else
                  unit = assets.units.MiniMage
                end
              end
            end
          elseif ref.sym == 'H' then
            if assets and assets.units then
              if ref.subclassKey and assets.units[ref.subclassKey] then
                unit = assets.units[ref.subclassKey]
              elseif ref.subclassName and assets.units[ref.subclassName] then
                unit = assets.units[ref.subclassName]
              elseif ref.subclass and assets.units[ref.subclass] then
                unit = assets.units[ref.subclass]
              else
                local r = (ref.rank or ref.star or 1)
                local gr = normalizeRarityKey(ref.grade)
                if r <= 1 and gr == 'advanced' and assets.units['철기병'] then
                  unit = assets.units['철기병']
                elseif r >= 3 and assets.units.MiniHorseMan03 then
                  unit = assets.units.MiniHorseMan03
                elseif r >= 2 and assets.units['돌격병'] then
                  unit = assets.units['돌격병']
                else
                  unit = assets.units['기병']
                end
              end
            end
          elseif ref.sym == 'D' then
            if assets and assets.units then
              if ref.subclassKey and assets.units[ref.subclassKey] then
                unit = assets.units[ref.subclassKey]
              elseif ref.subclassName and assets.units[ref.subclassName] then
                unit = assets.units[ref.subclassName]
              elseif ref.subclass and assets.units[ref.subclass] then
                unit = assets.units[ref.subclass]
              else
                local r = (ref.rank or ref.star or 1)
                local gr = normalizeRarityKey(ref.grade)
                if r <= 1 and gr == 'advanced' and assets.units['드루이드'] then
                  unit = assets.units['드루이드']
                elseif r >= 3 and assets.units['현자 엘프'] then
                  unit = assets.units['현자 엘프']
                elseif r >= 2 and assets.units['황제'] then
                  unit = assets.units['황제']
                else
                  unit = assets.units['결투사']
                end
              end
            end
          elseif type(ref.sym) == 'string' and ref.sym:find('ENEMY_') then
            local kind = ref.sym:sub(7)
            if assets and assets.units then
              if assets.units[kind] then 
                unit = assets.units[kind]
              elseif ref.skin and assets.units[ref.skin] then 
                unit = assets.units[ref.skin]
              elseif assets.units['Mini' .. kind] then
                unit = assets.units['Mini' .. kind]
              end
            end
          end
          animName = (ref.anim and ref.anim.name) or 'idle'
          frame = (ref.anim and ref.anim.frame) or 1
        else
          if sym == 'W' then
            if assets and assets.units then
              -- Prefer subclass asset if selected on roster unit
              if ref and ref.subclassKey and assets.units[ref.subclassKey] then
                unit = assets.units[ref.subclassKey]
              elseif ref and ref.subclassName and assets.units[ref.subclassName] then
                unit = assets.units[ref.subclassName]
              else
                local r = (ref and (ref.rank or ref.star)) or 1
                if r >= 3 and assets.units.MiniSwordMan03 then
                  unit = assets.units.MiniSwordMan03
                elseif r >= 2 and assets.units.MiniSwordMan02 then
                  unit = assets.units.MiniSwordMan02
                else
                  unit = assets.units.MiniSwordMan
                end
              end
            end
          elseif sym == 'A' then
            if assets and assets.units then
              if ref and ref.subclassKey and assets.units[ref.subclassKey] then
                unit = assets.units[ref.subclassKey]
              elseif ref and ref.subclassName and assets.units[ref.subclassName] then
                unit = assets.units[ref.subclassName]
              else
                local r = (ref and (ref.rank or ref.star)) or 1
                if r >= 3 and assets.units.MiniArcherMan03 then
                  unit = assets.units.MiniArcherMan03
                elseif r >= 2 and assets.units.MiniArcherMan02 then
                  unit = assets.units.MiniArcherMan02
                else
                  unit = assets.units.MiniArcherMan
                end
              end
            end
          elseif sym == 'S' then
            if assets and assets.units then
              if ref and ref.subclassKey and assets.units[ref.subclassKey] then
                unit = assets.units[ref.subclassKey]
              elseif ref and ref.subclassName and assets.units[ref.subclassName] then
                unit = assets.units[ref.subclassName]
              elseif ref and ref.subclass and assets.units[ref.subclass] then
                unit = assets.units[ref.subclass]
              else
                local r = (ref and (ref.rank or ref.star)) or 1
                if r >= 3 and assets.units.MiniSpearMan03 then
                  unit = assets.units.MiniSpearMan03
                elseif r >= 2 and assets.units.MiniSpearMan02 then
                  unit = assets.units.MiniSpearMan02
                else
                  unit = assets.units.MiniSpearMan
                end
              end
            end
          elseif sym == 'M' then
            if assets and assets.units then
              if ref and ref.subclassKey and assets.units[ref.subclassKey] then
                unit = assets.units[ref.subclassKey]
              elseif ref and ref.subclassName and assets.units[ref.subclassName] then
                unit = assets.units[ref.subclassName]
              elseif ref and ref.subclass and assets.units[ref.subclass] then
                unit = assets.units[ref.subclass]
              else
                local r = (ref and (ref.rank or ref.star)) or 1
                local gr = ref and normalizeRarityKey(ref.grade) or 'normal'
                if r >= 3 and assets.units['현자 엘프'] then
                  unit = assets.units['현자 엘프']
                elseif r >= 2 and assets.units['주술사'] then
                  unit = assets.units['주술사']
                elseif r <= 1 and gr == 'advanced' and assets.units['마도사'] then
                  unit = assets.units['마도사']
                else
                  unit = assets.units.MiniMage
                end
              end
            end
          elseif sym == 'H' then
            if assets and assets.units then
              if ref and ref.subclassKey and assets.units[ref.subclassKey] then
                unit = assets.units[ref.subclassKey]
              elseif ref and ref.subclassName and assets.units[ref.subclassName] then
                unit = assets.units[ref.subclassName]
              elseif ref and ref.subclass and assets.units[ref.subclass] then
                unit = assets.units[ref.subclass]
              else
                local r = (ref and (ref.rank or ref.star)) or 1
                local gr = ref and normalizeRarityKey(ref.grade) or 'normal'
                if r <= 1 and gr == 'advanced' and assets.units['철기병'] then
                  unit = assets.units['철기병']
                elseif r >= 3 and assets.units.MiniHorseMan03 then
                  unit = assets.units.MiniHorseMan03
                elseif r >= 2 and assets.units['돌격병'] then
                  unit = assets.units['돌격병']
                else
                  unit = assets.units['기병']
                end
              end
            end
          elseif sym == 'D' then
            if assets and assets.units then
              if ref and ref.subclassKey and assets.units[ref.subclassKey] then
                unit = assets.units[ref.subclassKey]
              elseif ref and ref.subclassName and assets.units[ref.subclassName] then
                unit = assets.units[ref.subclassName]
              elseif ref and ref.subclass and assets.units[ref.subclass] then
                unit = assets.units[ref.subclass]
              else
                local r = (ref and (ref.rank or ref.star)) or 1
                local gr = normalizeRarityKey(ref and ref.grade)
                if r <= 1 and gr == 'advanced' and assets.units['드루이드'] then
                  unit = assets.units['드루이드']
                elseif r >= 3 and assets.units['현자 엘프'] then
                  unit = assets.units['현자 엘프']
                elseif r >= 2 and assets.units['황제'] then
                  unit = assets.units['황제']
                else
                  unit = assets.units['결투사']
                end
              end
            end
          elseif type(sym) == 'string' and sym:find('ENEMY_') then
            local kind = sym:sub(7)
            if assets and assets.units then
              if assets.units[kind] then 
                unit = assets.units[kind]
              elseif ref and ref.skin and assets.units[ref.skin] then 
                unit = assets.units[ref.skin]
              elseif assets.units['Mini' .. kind] then
                unit = assets.units['Mini' .. kind]
              end
            end
          end
          animName = (ref and ref.anim and ref.anim.name) or 'idle'
          frame = (ref and ref.anim and ref.anim.frame) or 1
        end
  -- Default to no hit; only set true if alpha-test passes. This avoids 32x32 box hits when assets/quads are missing.
  local hit = false
        if unit and unit.imageData and unit.quads and unit.quads[animName] and unit.quads[animName][frame] then
          -- Compute screen rect and convert mouse to texture space
          frameW, frameH = unit.frameW, unit.frameH
          local area = bf.area
          local pad = math.floor(12 * t.ui.scale)
          local gx = area.x + pad
          local gy = area.y + pad + math.floor(28 * t.ui.scale)
          local gw = area.w - pad*2
          local gh = area.h - pad*2 - math.floor(28 * t.ui.scale)
          local basePx = 32
          local size
          if bf.mode == 'battle' then
            if t.ui.battle and t.ui.battle.allySize32 and t.ui.battle.allySize32 > 0 then
              size = math.max(basePx, math.floor(t.ui.battle.allySize32 / basePx) * basePx)
            else
              local targetA = math.floor(math.min(gw, gh) * 0.12 * (t.ui.battle and t.ui.battle.unitScale or 1))
              local aMul = math.max(1, math.ceil(targetA / basePx))
              size = basePx * aMul
            end
          else
            if t.ui.battle and t.ui.battle.allySize32 and t.ui.battle.allySize32 > 0 then
              size = math.max(basePx, math.floor(t.ui.battle.allySize32 / basePx) * basePx)
            else
              local targetP = math.floor(math.min(gw, gh) * 0.12 * (t.ui.battle and t.ui.battle.rosterScale or 1))
              local pMul = math.max(1, math.ceil(targetP / basePx))
              size = basePx * pMul
            end
          end
          local scale = size / math.max(1, frameH or 32)
          local sx, sy
          if (frameW and frameW >= 40) or (frameH and frameH >= 40) then
            -- Match render.lua's getUniformUnitScale logic (always based on height)
            scale = size / math.max(1, frameH or 32)
            local drawW = frameW * scale
            local drawH = frameH * scale
            
            if isMagnusRef(ref, unit, assets) then
              local aSize = size
              local sx0 = math.floor(x - aSize / 2)
              local sy0 = math.floor(y - aSize / 2)
              local widthOff = math.floor((aSize - drawW) / 2 + 0.5)
              local magnusOff = getStableBoundsCenterOffsetX(unit, scale)
              
              sx = sx0 + widthOff - magnusOff
              
              local footY = sy0 + aSize
              local footOff = getStableBoundsFootOffsetY(unit, scale)
              if footOff then
                sy = math.floor(footY - footOff + 0.5)
              else
                sy = sy0
              end
              local offX, offY = getMagnusSpriteOffset(t.ui, math.abs(scale))
              sx = sx + offX
              sy = sy + offY
            elseif isCrusherRefLocal(ref, unit, assets) then
              if bf.mode == 'battle' and kind == 'ally' then
                -- Match battle spear render (centered on aSize slot)
                sx = math.floor(x - drawW * 0.5)
                sy = math.floor(y - size / 2)
              else
                -- Match roster spear render (slot-centered with width offset)
                local pSize = size
                local sx0 = math.floor(x - pSize / 2)
                local sy0 = math.floor(y - pSize / 2)
                local widthOff = math.floor((pSize - drawW) / 2 + 0.5)
                sx = sx0 + widthOff
                sy = sy0
              end
            elseif isChaosRef(ref, unit, assets) then
              -- Match duelist render quantized scale for 48x48 Chaos
              local ideal = size / math.max(1, frameW or 32)
              local qScale
              if (frameW and frameW >= 48) or (frameH and frameH >= 48) then
                qScale = math.max(1, math.ceil(ideal - 1e-6))
              else
                qScale = math.max(1, math.floor(ideal + 0.5))
              end
              scale = qScale
              drawW = frameW * scale
              drawH = frameH * scale
              if bf.mode == 'battle' and kind == 'ally' then
                -- Match battle duelist render for 48x48 Chaos (foot-anchored)
                sx = math.floor(x - drawW / 2)
                sy = math.floor(y - size / 2) + size - drawH
              else
                -- Match roster duelist render for large sprites (slot-anchored)
                local pSize = size
                local sx0 = math.floor(x - pSize / 2)
                local sy0 = math.floor(y - pSize / 2)
                local slotOffX = math.floor((pSize - drawW) / 2 + 0.5)
                local slotOffY = (pSize - drawH)
                sx = sx0 + slotOffX
                sy = sy0 + slotOffY
              end
            else
              sx = math.floor(x - drawW / 2 + 0.5)
              sy = math.floor((y + size / 2) - drawH + 0.5)
            end
          else
            local drawW = (frameW or 32) * scale
            local magnusOff = isMagnusRef(ref, unit, assets) and getBoundsCenterOffsetX(unit, animName, frame, scale) or 0
            sx = floori(x - drawW / 2 - magnusOff)
            sy = floori(y - size/2)
          end
          -- Apply hit shake offset to match render.lua
          if ref and ref.hitShake and ref.hitShake.t and ref.hitShake.dur then
            local u_shake = math.max(0, math.min(1, (ref.hitShake.t or 0) / (ref.hitShake.dur or 0.11)))
            local amp = math.floor((((ref.hitShake.amp or 2) * (1 - u_shake)) + 0.5))
            if amp > 0 then
              local togg = (math.floor((ref.hitShake.t or 0) * 60) % 2 == 0) and -1 or 1
              sx = sx + amp * togg
            end
          end
          -- Rounding to match render.lua's math.floor(e.x + 0.5) logic for enemies
          if kind == 'enemy' then
            scale = math.max(1, math.floor((size / 32) + 0.5))
            local drawW = (frameW or 32) * scale
            local drawH = (frameH or 32) * scale
            sx = math.floor(x + 0.5) - math.floor(drawW / 2)
            sy = math.floor(y + 0.5) - math.floor(drawH / 2)
            -- Re-apply hit shake for enemies if needed (render.lua uses dx = math.floor(e.x + 0.5) then adds shake)
            if ref and ref.hitShake and ref.hitShake.t and ref.hitShake.dur then
              local u_shake = math.max(0, math.min(1, (ref.hitShake.t or 0) / (ref.hitShake.dur or 0.11)))
              local amp = math.floor((((ref.hitShake.amp or 2) * (1 - u_shake)) + 0.5))
              if amp > 0 then
                local togg = (math.floor((ref.hitShake.t or 0) * 60) % 2 == 0) and -1 or 1
                sx = math.floor(x + 0.5) + amp * togg - math.floor(drawW / 2)
              end
            end
          end
          local scalex = scale
          local scaley = scale
          
          -- Handle horizontal flip if needed (battlefield units only)
          local checkU = (mx - sx) / scalex
          if kind == 'ally' and ref and ref.facing == -1 then
              checkU = frameW - 1 - checkU
          elseif kind == 'enemy' and ref and (ref.facing or -1) < 0 then
              checkU = frameW - 1 - checkU
          end
          
          local u = checkU
          local v = (my - sy) / scaley
          
          if u < 0 or v < 0 or u >= frameW or v >= frameH then
            hit = false
          else
            -- Map to source image pixel (respect quad offset)
            local iw, ih = unit.image:getDimensions()
            local qx, qy, qw, qh = unit.quads[animName][frame]:getViewport()
            local px = math.floor(qx + u)
            local py = math.floor(qy + v)
            if px < 0 or py < 0 or px >= iw or py >= ih then
              hit = false
            else
              -- Use unit.imageData for exact alpha-aware hit detection
              local _, _, _, a = unit.imageData:getPixel(px, py)
              -- Threshold 0.01 to distinguish visible from invisible/semi-transparent pixels
              hit = (a or 0) > 0.01
            end
          end
          if (not hit) and kind == 'enemy' and bf.sandboxMode == true and ref and ref.colX and ref.colY and ref.colW and ref.colH then
            local hasPixelHitTest = unit and unit.imageData and unit.quads and unit.quads[animName] and unit.quads[animName][frame]
            if not hasPixelHitTest then
              local pad = 0
              hit = mx >= (ref.colX - pad) and mx <= (ref.colX + ref.colW + pad)
                and my >= (ref.colY - pad) and my <= (ref.colY + ref.colH + pad)
            end
          end
          if (not hit) and enemyColliderHit then
            local hasPixelHitTest = unit and unit.imageData and unit.quads and unit.quads[animName] and unit.quads[animName][frame]
            if not hasPixelHitTest then hit = true end
          end
        end
        if hit then
          if (not bd2) or (d2 < bd2) or (d2 == bd2 and y > (bestY or -1e9)) or (d2 == bd2 and y == bestY and ref == t.lastSelectedRef) then
            best = {ref=ref, kind=kind, sym=sym, x=x, y=y}
            bd2 = d2
            bestY = y
          end
        end
      end
    end
    -- If dragging (spin mode) and a roster unit is held, restrict hover to the held unit only
    if bf.mode ~= 'battle' then
      local heldRef, heldSym
      if bf.rosterUnits and bf.rosterSymbols then
        for i, ru in ipairs(bf.rosterUnits) do
          if ru and ru._held then
            heldRef = ru
            heldSym = bf.rosterSymbols[i]
            break
          end
        end
      end
      if heldRef and heldRef.x and heldRef.y then
        consider(heldRef, 'roster', heldSym or 'W', heldRef.x, heldRef.y)
        return best
      end
    end

    if bf.mode == 'battle' then
      -- Consider allies and enemies
      for _, a in ipairs(bf.allies or {}) do if a.alive then consider(a, 'ally', a.sym, a.x, a.y) end end
      -- Regular enemy tooltips are hidden in normal play; sandbox mode exposes them for testing.
      if bf.sandboxMode == true then
        for _, e in ipairs(bf.enemies or {}) do
          if e.alive and not e.dying then consider(e, 'enemy', e.sym or ('ENEMY_' .. tostring(e.kind or 'Goblin')), e.x, e.y) end
        end
      end
    else
      -- Spin mode: roster units
      for i, sym in ipairs(bf.rosterSymbols or {}) do
        local ru = bf.rosterUnits and bf.rosterUnits[i]
        if ru then consider(ru, 'roster', sym, ru.x, ru.y) end
      end
      if bf.sandboxMode == true then
        for _, e in ipairs(bf.enemies or {}) do
          if e.alive and not e.dying then consider(e, 'enemy', e.sym or ('ENEMY_' .. tostring(e.kind or 'Goblin')), e.x, e.y) end
        end
      end
    end
    return best
  end

  local function sameRef(a,b)
    return a and b and (a.ref == b.ref)
  end

  local function rebuildCache(self)
    if not self.target then self.cache = nil; return end
    local info
    if self.target.kind == 'ally' then
      info = infoFromAlly(self.target.ref)
    elseif self.target.kind == 'enemy' then
      info = infoFromEnemy(self.target.ref)
    else
      -- roster: prefer upgraded stats if available
      if self.target.ref and self.target.ref.stats then
        info = infoFromRoster(self.target.ref, bf, self.ui)
      else
        info = infoFromSymbol(self.target.sym)
      end
    end
    -- If prediction context active, compute predicted lines for target based on source symbol
    if self._predActive and self._predSrcSym and info then
      -- Suppress prediction when the target is the held unit (A): show plain A info while moving off B
      local isHeldTarget = (self._heldRef and self.target and self.target.ref == self._heldRef)
      if not isHeldTarget then
  local srcSym = self._predSrcSym
      -- Build prediction consistent with battlefield absorb math
      -- 1) Gather source (victim) and target (absorber) stats
      local pred = {}
      local curHP = info.hpMax or info.hp or 0
      local curATK = info.atk or 0
      local curASPD = info.aspd or 0
      local vHP, vATK, vASPD, vRank = 0, 0, 0, 1
      if self._heldRef and self._heldRef.stats then
        vHP = self._heldRef.stats.hp or 0
        vATK = self._heldRef.stats.atk or 0
        vASPD = self._heldRef.stats.aspd or 0
        vRank = self._heldRef.rank or self._heldRef.star or 1
      else
        local srcInfo = infoFromSymbol(srcSym)
        vHP = srcInfo.hp or 0
        vATK = srcInfo.atk or 0
        vASPD = srcInfo.aspd or 0
        vRank = 1
      end
  -- 2) Compute ratio and target ΔPWR (mirror battlefield.lua)
    -- Stat prediction removed as per request
    -- Gauge prediction using new credit formula: gain = victimTierCredits; threshold = {4,6,9,13}
      do
        -- Check if already at max rank
        local function getMaxRank(sym, grade)
          if grade == 'advanced' then return 2 end
          if grade == 'rare' then return 3 end
          if grade == 'legendary' then return 4 end
          if grade == 'prism' then return 5 end
          local evo = (Const and Const.evolution) or {}
          local m = evo.maxRankBySym or {}
          return m[sym] or m.default or 5
        end
        local isMax = (info.rank or 1) >= getMaxRank(info.sym, info.grade) or (info.grade == 'normal')

        -- Source (victim) tier (credits)
        local vTier = 1
        if self._heldRef and self._heldRef.stats then
          vTier = self._heldRef.rank or self._heldRef.star or 1
        else
          vTier = 1
        end
        vTier = 1
        -- Thresholds are levels required per rank
        local thresholds = (Const and Const.rankThresholds and Const.rankThresholds[info.grade or 'normal']) or {}
        local r = (info.rank or 1) 
        if r < 1 then r = 1 elseif r > 5 then r = 5 end
        local thr = thresholds[r] or 999
        local curLV = info.absorbLV or 0
        local curProg = (curLV) / math.max(1e-9, thr)

        local lvGain = getAbsorbLvGain(self._heldRef)
        -- Only show prediction tooltip when the next absorb would actually promote.
        local willPromote = (not isMax) and ((curLV + lvGain) >= thr)
        if willPromote then
          local nxtProg = (curLV + lvGain) / math.max(1e-9, thr)
          local gainDisp = math.floor(((lvGain / thr) * 100) + 0.5)
          pred.gauge = { cur = curProg, nxt = nxtProg, gainDisp = gainDisp }
          pred.vTier = vTier
        else
          pred = nil
        end
      end
      if pred then
        info.prediction = true
        info.pred = pred
      else
        info.prediction = nil
        info.pred = nil
      end
      end
    end
    -- Keep values current: hp, gauge can change
    if not self.cache or not self.cache.info then
      self.cache = { info = info }
    else
      self.cache.info = info
    end
    -- Pass roster unit ref (if any) so layout can fetch stackPWR without touching self
    local ruRefForStack = nil
    if self._predActive and self._predTarget then
      ruRefForStack = self._predTarget
    elseif self.target and self.target.kind == 'roster' then
      ruRefForStack = self.target.ref
    end
  self.cache.layout = buildLayout(self.ui, info, 120, self.battlefield and self.battlefield.assets, ruRefForStack, self._heldRef, self._predSrcSym, self.battlefield)  -- Slightly smaller max width
  end

  function t:update(dt, mx, my, battlefield)
    self.time = self.time + dt
    self.mouseX, self.mouseY = floori(mx), floori(my)
    self.battlefield = battlefield

    -- Pre-calculate held unit (Victim) for absorb mode logic throughout the update update loop.
    local heldRef, heldSym
    if battlefield and battlefield.rosterUnits and battlefield.rosterSymbols then
      for i, ru in ipairs(battlefield.rosterUnits) do
        if ru and ru._held then 
          heldRef = ru
          heldSym = battlefield.rosterSymbols[i]
          break 
        end
      end
    end
    self._heldRef = heldRef
    self._heldSym = heldSym

    -- Handle delayed cancel from Imprint preview button
    if battlefield and battlefield.imprintModal and battlefield.imprintModal.active then
      if Imprint and Imprint._cancelTriggered then
        Imprint._cancelTriggered = false
        battlefield._imprintModalResolve = nil
        battlefield.imprintModal = nil
      end
      if Imprint and Imprint._convertTriggered then
        local m = battlefield.imprintModal
        local absorber = m and m.absorber
        local victim = m and m.victim

        Imprint._convertTriggered = false

        battlefield._imprintModalResolve = { absorber = absorber, victim = victim, action = 'convert' }
        battlefield.imprintModal = nil
        if victim and battlefield.dropRoster then battlefield:dropRoster(victim) end
      end
      if Imprint and Imprint._upgradeTriggered then
        local slot = Imprint._upgradeSlot or 1
        local m = battlefield.imprintModal
        local absorber = m and m.absorber
        local victim = m and m.victim
        
        Imprint._upgradeTriggered = false
        Imprint._upgradeSlot = nil
        
        battlefield._imprintModalResolve = { absorber = absorber, victim = victim, action = 'confirm', slot = slot }
        battlefield.imprintModal = nil
        if victim and battlefield.dropRoster then battlefield:dropRoster(victim) end
      end
      if Imprint and Imprint._confirmTriggered then
        local slot = Imprint._confirmSlot or 1
        local action = Imprint._confirmAction or 'insert'
        local m = battlefield.imprintModal
        local absorber = m and m.absorber
        local victim = m and m.victim
        
        Imprint._confirmTriggered = false
        Imprint._confirmSlot = nil
        Imprint._confirmAction = nil
        
        battlefield._imprintModalResolve = { absorber = absorber, victim = victim, action = action, slot = slot }
        battlefield.imprintModal = nil
        if victim and battlefield.dropRoster then battlefield:dropRoster(victim) end
      end
      if Imprint and Imprint._changeTriggered then
        local slot = Imprint._changeSlot or 1
        local m = battlefield.imprintModal
        local absorber = m and m.absorber
        local victim = m and m.victim
        
        Imprint._changeTriggered = false
        Imprint._changeSlot = nil
        
        battlefield._imprintModalResolve = { absorber = absorber, victim = victim, action = 'replace', slot = slot }
        battlefield.imprintModal = nil
        if victim and battlefield.dropRoster then battlefield:dropRoster(victim) end
      end
    end

    -- Clear any stale selection when mode changes (e.g., battle -> spin)
    do
      local curMode = battlefield and battlefield.mode or nil
      if self._lastMode ~= curMode then
        local oldMode = self._lastMode
        self._lastMode = curMode

        local migrated = false
        if self.locked and self.target and self.target.ref then
          if oldMode ~= 'battle' and curMode == 'battle' then
            -- Spin -> Battle: migrate roster ref to ally ref
            if self.target.kind == 'roster' then
              local ar = self.target.ref.allyRef
              -- Fallback: try finding ally by rosterIndex if link not yet established
              if not ar and battlefield.allies then
                local myIdx
                if battlefield.rosterUnits then
                  for i, ru in ipairs(battlefield.rosterUnits) do
                    if ru == self.target.ref then myIdx = i; break end
                  end
                end
                if myIdx then
                  for _, a in ipairs(battlefield.allies) do
                    if a.rosterIndex == myIdx then ar = a; break end
                  end
                end
              end

              if ar then
                self.target = { kind = 'ally', ref = ar, sym = self.target.sym, x = ar.x, y = ar.y }
                self.lockedTarget = self.target -- Update backup too!
                migrated = true
              end
            end
          elseif oldMode == 'battle' and curMode ~= 'battle' then
            -- Battle -> Spin: Clear selection when battle ends.
            -- Migrating allies back to roster is often jarring because battle positions
            -- are scattered; clearing is cleaner for the transition back to the lobby.
            migrated = false
          end
        end

        if not migrated then
          self.locked = false
          self.target = nil
          self.lockedTarget = nil -- Ensure backup is also cleared
          self.state = 'IDLE'
          self.fade = 0
        end

        self.candidate = nil
        self._predActive = false
        self._predTarget = nil
        self._predTargetSym = nil
        self._heldRef = nil
        self._heldSym = nil
        self.crossPrevLayout = nil
        self.crossPrevInfo = nil
        self.crossT = 0
      end
    end
    -- advance crossfade timer if active
    if self.crossT and self.crossPrevLayout then
      self.crossT = self.crossT + dt
      if self.crossT >= CROSS_FADE then
        self.crossPrevLayout = nil
        self.crossPrevInfo = nil
        self.crossT = 0
      end
    end
    -- Block background hover when modal is open (e.g., imprint modal), Game Over, or Victory pending
    -- Also block if pause menu is open.
    if battlefield and (battlefield.gameOver or (battlefield.victoryPending and battlefield.victoryPending.active) or (battlefield.imprintModal and battlefield.imprintModal.active)) or (ui and ui.pauseOverlayState and ui.pauseOverlayState.active) then
      -- GameOver: allow stat tooltip when hovering best unit sprite on defeat screen
      if battlefield and battlefield.gameOver and ui and ui._gameOverBestUnitRect then
        local bur = ui._gameOverBestUnitRect
        local mx2, my2 = self.mouseX, self.mouseY
        if bur.unit and mx2 >= bur.x and mx2 <= bur.x + bur.w and my2 >= bur.y and my2 <= bur.y + bur.h then
          -- Pixel-perfect alpha test: skip fully-transparent pixels
          local _pixelHit = true
          if bur.imageData and bur.quad and bur.sx and bur.sy then
            local lx = math.floor((mx2 - bur.x) / bur.sx)
            local ly = math.floor((my2 - bur.y) / bur.sy)
            local qx, qy, qw, qh = bur.quad:getViewport()
            local px, py = qx + lx, qy + ly
            if px >= 0 and py >= 0 and px < qx + qw and py < qy + qh then
              local ok, r, g, b, a = pcall(function() return bur.imageData:getPixel(px, py) end)
              if ok then _pixelHit = (a or 0) > 0.05 end
            else
              _pixelHit = false
            end
          end
          if not _pixelHit then
            self.locked = false
            self.state = 'IDLE'
            self.fade = 0
            self.target = nil
            self.candidate = nil
          else
            local u = bur.unit
            local newTarget = { kind = 'roster', ref = u, sym = u.sym, x = bur.x + bur.w * 0.5, y = bur.y + bur.h * 0.5 }
            if not self.target or self.target.ref ~= u then
              self.target = newTarget
              self.pinSide = nil
              rebuildCache(self)
            end
            self.state = 'VISIBLE'
            self.fade = 1
            return
          end
        end
      end
      -- Immediately hide and clear tooltip state when a modal is open
      self.locked = false
      self.state = 'IDLE'
      self.fade = 0
      self.hoverT = 0
      self.hideT = 0
      self.pinSide = nil
      self.target = nil
      self.candidate = nil
      self._predActive = false
      self._predSrcSym = nil
      self._predTarget = nil
      self._predTargetSym = nil
      self._heldRef = nil
      self._heldSym = nil
      self.crossPrevLayout = nil
      self.crossPrevInfo = nil
      self.crossT = 0
    elseif self.locked then
      -- If the locked unit (ally or enemy) dies, unlock.
      if self.target and (self.target.kind == 'ally' or self.target.kind == 'enemy') and self.target.ref then
        local r = self.target.ref
        if (r.alive == false) or (r.dying == true) then
          self.locked = false
          self.target = nil
          if self.state ~= 'IDLE' then
            self.state = 'PENDING_HIDE'
            self.hideT = 0
          end
        end
      end

      -- If locked, keep updating info snapshot; selection frozen.
      -- Still track current hover candidate so clicks can clear/switch selection.
      if self.locked and self.target then 
        rebuildCache(self) 
        -- Sync target position with the live unit's position so selection borders follow movement (Fix for ghost selection bug)
        if self.target.ref and self.target.ref.x and self.target.ref.y then
          self.target.x = self.target.ref.x
          self.target.y = self.target.ref.y
        end
      end
      if battlefield and battlefield.classSelect and not battlefield.classSelect.resolving then
        self.candidate = nil
        self.hoverT = 0
        self._predActive = false
        self._predSrcSym = nil
        self._predTarget = nil
        self._predTargetSym = nil
      else
        self.candidate = pickCandidate(battlefield, self.mouseX, self.mouseY, self.target)
      end
    else
      -- Block any battlefield/roster hover while shop mode is active.
      -- Block any battlefield/roster hover while shop mode is active.
      -- IMPORTANT: hide immediately (no pending-hide delay) so hover outline/tooltip
      -- doesn't carry over visually into the shop screen.
      if battlefield and battlefield.classSelect and not battlefield.classSelect.resolving then
        self.locked = false
        self.state = 'IDLE'
        self.fade = 0
        self.hoverT = 0
        self.hideT = 0
        self.pinSide = nil
        self.target = nil
        self.candidate = nil
        self._predActive = false
        self._predSrcSym = nil
        self._predTarget = nil
        self._predTargetSym = nil
        self._heldRef = nil
        self._heldSym = nil
        self.crossPrevLayout = nil
        self.crossPrevInfo = nil
        self.crossT = 0
      elseif self.ui and (self.ui._shopMode or self.ui._stoneMode) then
        self.locked = false
        self.state = 'IDLE'
        self.fade = 0
        self.hoverT = 0
        self.hideT = 0
        self.pinSide = nil
        self.target = nil
        self.candidate = nil
        self._predActive = false
        self._predSrcSym = nil
        self._predTarget = nil
        self._predTargetSym = nil
        self._heldRef = nil
        self._heldSym = nil
        self.crossPrevLayout = nil
        self.crossPrevInfo = nil
        self.crossT = 0
      else
        self.candidate = pickCandidate(battlefield, self.mouseX, self.mouseY, self.target)
      end
    end

    if (not self.locked) and self.ui and self.ui._dpsHoverTarget then
      local dpsTarget = self.ui._dpsHoverTarget
      if dpsTarget and dpsTarget.ref then
        self.candidate = {
          kind = dpsTarget.kind or 'roster',
          ref = dpsTarget.ref,
          sym = dpsTarget.sym or dpsTarget.ref.sym,
          x = dpsTarget.ref.x or dpsTarget.x or self.mouseX,
          y = dpsTarget.ref.y or dpsTarget.y or self.mouseY,
        }
      end
    end

    -- Absorb prediction state (spin mode only): detect held A and overlapped B
    if battlefield and battlefield.mode ~= 'battle' then
      -- In placement mode, disable absorb prediction completely
      if battlefield.absorbMode == false then
        self._predActive = false
        self._predSrcSym = nil
        self._predTarget = nil
        self._predTargetSym = nil
        -- Proceed with normal hover candidate only
      else
        local overlapRef, overlapSym
        -- If a new drag starts while confirm badge is showing, cancel confirm immediately
        if self._heldRef and self._showConfirm then
          self._showConfirm = false
          self._confirmT = 0
          -- Reset state to allow instant hover/prediction for the new drag
          self.state = 'IDLE'
          self.target = nil
          self.fade = 0
        end

        if self._heldRef and not self._heldRef.isShadowMinion then
          -- Collect all pixel-accurate overlaps then prioritize by Y (prefer those below the held unit)
          local candidates = {}
          if battlefield.areRosterSpritesTouching then
            for i, ru in ipairs(battlefield.rosterUnits) do
              if ru and ru ~= self._heldRef and not ru.isShadowMinion then
                local symB = battlefield.rosterSymbols[i]
                if battlefield:areRosterSpritesTouching(self._heldRef, self._heldSym, ru, symB) then
                  local dy = (ru.y or 0) - (self._heldRef.y or 0)
                  local dx = (ru.x or 0) - (self._heldRef.x or 0)
                  table.insert(candidates, { ref = ru, sym = symB, dy = dy, dx = dx, i = i })
                end
              end
            end
          end
          if #candidates > 0 then
            table.sort(candidates, function(a, b)
              local abelow = (a.dy >= 0) and 1 or 0
              local bbelow = (b.dy >= 0) and 1 or 0
              if abelow ~= bbelow then return abelow > bbelow end -- below first
              local ady, bdy = math.abs(a.dy), math.abs(b.dy)
              if ady ~= bdy then return ady < bdy end -- closer vertically next
              local adx, bdx = math.abs(a.dx), math.abs(b.dx)
              if adx ~= bdx then return adx < bdx end -- then closer horizontally
              return a.i < b.i
            end)
            overlapRef = candidates[1].ref
            overlapSym = candidates[1].sym
          end
        end

        do
          local tutorial = rawget(_G, 'Tutorial')
          local tutorialRestrictsAbsorb = tutorial and tutorial.isAllowedAbsorbPair
              and ((tutorial.isAbsorbDragStep and tutorial.isAbsorbDragStep())
                or (tutorial.isFreeAbsorbStep and tutorial.isFreeAbsorbStep()))
          if tutorialRestrictsAbsorb and overlapRef and self._heldRef
              and not tutorial.isAllowedAbsorbPair(self._heldRef, overlapRef) then
            overlapRef = nil
            overlapSym = nil
          end
        end

        local heldRef = self._heldRef
        local heldSym = self._heldSym
        -- Manage timers for prediction transition
        self._predOver = self._predOver or 0
        self._predOut = self._predOut or 0
        self._predActive = self._predActive or false

        if overlapRef and heldRef then
          -- staying over B
          if not self._predTarget or self._predTarget ~= overlapRef then
            self._predOver = 0
          end
          self._predTarget = overlapRef
          self._predTargetSym = overlapSym
          self._predOver = self._predOver + dt
          self._predOut = 0
          if (not self._predActive) and self._predOver >= 0.20 then
            -- activate prediction tooltip targeted at B
            self._predActive = true
            self._predSrcSym = heldSym
            self.crossPrevLayout = self.cache and self.cache.layout or nil
            self.crossPrevInfo = self.cache and self.cache.info or nil
            self.crossT = 0
            self.target = { ref = overlapRef, kind = 'roster', sym = overlapSym, x = overlapRef.x, y = overlapRef.y }
            rebuildCache(self)
          end
        else
          -- not over B
          if self._predActive then
            -- Retarget back to held A or locked unit with a single controlled crossfade
            local revertTarget = (self._heldRef and { ref = self._heldRef, kind = 'roster', sym = self._heldSym, x = self._heldRef.x, y = self._heldRef.y }) or (self.locked and self.lockedTarget)

            if revertTarget and self.target and self.target.ref ~= revertTarget.ref then
              -- Keep prediction source so we can immediately predict on another B
              -- Begin crossfade from current (B prediction) to A info
              self.crossPrevLayout = self.cache and self.cache.layout or nil
              self.crossPrevInfo = self.cache and self.cache.info or nil
              self.crossT = 0
              -- Keep pinSide as-is to avoid positional jump during fade
              self.target = revertTarget
              rebuildCache(self)
            end
            self._predOut = self._predOut + dt
            if self._predOut >= 0.10 then
              -- revert to A or locked unit
              self._predActive = false
              self._predSrcSym = nil
              
              local finalTarget = (self._heldRef and { ref = self._heldRef, kind = 'roster', sym = self._heldSym, x = self._heldRef.x, y = self._heldRef.y }) or (self.locked and self.lockedTarget)
              -- If we're already showing target, don't trigger another crossfade.
              if finalTarget and (not self.target or self.target.ref ~= finalTarget.ref) then
                -- Also avoid crossfade to keep transition stable
                self.crossPrevLayout = nil
                self.crossPrevInfo = nil
                self.crossT = 0
                self.target = finalTarget
                rebuildCache(self)
              end
            end
          end
          self._predOver = 0
          self._predTarget = nil
          self._predTargetSym = nil
        end
        -- While prediction is active, lock hover candidate to the predicted target (B)
        if self._predActive and self._predTarget then
          self.candidate = { ref = self._predTarget, kind = 'roster', sym = self._predTargetSym, x = self._predTarget.x, y = self._predTarget.y }
        end
        -- When released, just clear prediction state; actual absorb is applied by battlefield on drop
        if self._predActive and (not (self._heldRef and self._heldRef._held)) then
          self._predActive = false
          self._predSrcSym = nil
          if self.locked and self.lockedTarget then
            self.target = self.lockedTarget
            self.state = 'VISIBLE'
            self.fade = 1
            rebuildCache(self)
          else
            self.state = 'IDLE'; self.target = nil; self.fade = 0
          end
        end
      end
    else
      -- reset prediction context in battle mode
      self._predActive = false
      self._showConfirm = false
      self._predSrcSym = nil
      self._predTarget = nil
      self._predTargetSym = nil
    end

    if self.candidate then self.lastSelectedRef = self.candidate.ref end

    -- Unit hover SFX (play once on entering a new unit hover)
    do
      local cand = self.candidate
      local prevRef = self._lastHoverRef
      local prevKind = self._lastHoverKind
      local isHoldingUnit = (self._heldRef and self._heldRef._held) or (self._heldRef ~= nil)
      if (not isHoldingUnit) and cand and cand.ref and (cand.ref ~= prevRef or cand.kind ~= prevKind) then
        local s = battlefield and battlefield.assets and battlefield.assets.audio and battlefield.assets.audio.unitHover
        if s then
          local baseVol = (self.ui and self.ui.menuSettings and self.ui.menuSettings.sfxVolume) or 1.0
          local baseGain = (battlefield.assets and battlefield.assets.audioBaseGain and battlefield.assets.audioBaseGain.unitHover) or 1.0
          if s.setVolume then s:setVolume(baseVol * baseGain) end
          if s.isPlaying and s:isPlaying() then s:stop() end
          s:play()
        end
      end
      if cand and cand.ref then
        self._lastHoverRef = cand.ref
        self._lastHoverKind = cand.kind
      else
        self._lastHoverRef = nil
        self._lastHoverKind = nil
      end
    end

    -- Mode Safety: If target exists but is from the wrong mode, kill it.
    -- This prevents "ghost" tooltips when transitioning or when migration fails.
    if self.target and self.target.ref then
      local isBattle = (battlefield and battlefield.mode == 'battle')
      local isGameOverAlly = battlefield and battlefield.gameOver and self.target.kind == 'ally'
      local sandboxEnemyHover = (battlefield and battlefield.sandboxMode == true and self.target.kind == 'enemy')
      if (isBattle and self.target.kind == 'roster') or (not isBattle and (not isGameOverAlly) and (self.target.kind == 'ally' or (self.target.kind == 'enemy' and not sandboxEnemyHover))) then
        self.locked = false
        self.target = nil
        self.lockedTarget = nil
        self.state = 'IDLE'
        self.fade = 0
      end
    end

    -- HOVER STATE MACHINE: Only run if NOT locked.
    -- If locked, we stay in VISIBLE state and ignore hover deltas for the state machine.
    if self.locked then
      -- Locked mode: ensure visibility and target persistence
      if self.state == 'IDLE' then
        self.state = 'VISIBLE'
        self.fade = 1
      end
      if self.fade < 1 then 
        self.fade = math.min(1, self.fade + dt/FADE_TIME) 
      end

      -- If not in absorb prediction, keep target pinned to the locked unit
      if not self._predActive then
        if self.lockedTarget and (not self.target or self.target.ref ~= self.lockedTarget.ref) then
          self.target = self.lockedTarget
          self.pinSide = nil
          rebuildCache(self)
        end
        if self.target and self.target.ref then
          self.target.x = self.target.ref.x
          self.target.y = self.target.ref.y
        end
      end
      rebuildCache(self)
    else
      -- Normal hover-based state machine
      if self.state == 'IDLE' then
        self.state = 'HOVERING'
        self.hoverT = 0
      elseif self.state == 'HOVERING' then
        if not self.candidate then
          self.state = 'IDLE'
          self.hoverT = 0
        else
          if (not self.target) or (not sameRef(self.candidate, self.target)) then
            -- Track hover on this candidate
            self.hoverT = self.hoverT + dt
            if self.hoverT >= SHOW_DELAY then
              self.target = self.candidate
              self.state = 'VISIBLE'
              -- start fade-in
              self.fade = 0
              self.pinSide = nil -- re-pin orientation on show
              rebuildCache(self)
            end
          end
        end
      elseif self.state == 'VISIBLE' then
        -- Fade toward 1
        if self.fade < 1 then
          self.fade = math.min(1, self.fade + dt/FADE_TIME)
        end
        -- If candidate lost -> pending hide, if changed -> hot-swap without hiding
        if not self.candidate then
          self.state = 'PENDING_HIDE'
          self.hideT = 0
        elseif not sameRef(self.candidate, self.target) then
          -- Hot-swap: immediately retarget without fade-out or delay
          -- Begin crossfade from current to next
          self.crossPrevLayout = self.cache and self.cache.layout or nil
          self.crossPrevInfo = self.cache and self.cache.info or nil
          self.crossT = 0
          self.target = self.candidate
          self.pinSide = nil  -- re-pin orientation on new anchor
          rebuildCache(self)
          -- keep state VISIBLE and keep current fade
        else
          rebuildCache(self)
        end
      elseif self.state == 'PENDING_HIDE' then
        self.hideT = self.hideT + dt
        -- if regained same target, go back visible
        if self.candidate and sameRef(self.candidate, self.target) then
          self.state = 'VISIBLE'
          self.fade = 1 -- keep fully visible
        elseif self.candidate and (not sameRef(self.candidate, self.target)) then
          -- Retarget with crossfade
          self.crossPrevLayout = self.cache and self.cache.layout or nil
          self.crossPrevInfo = self.cache and self.cache.info or nil
          self.crossT = 0
          self.target = self.candidate
          self.state = 'VISIBLE'
          self.pinSide = nil
          rebuildCache(self)
        elseif self.hideT >= HIDE_DELAY then
          -- Only after delay, start fading out
          if self.fade > 0 then
            self.fade = math.max(0, self.fade - dt/FADE_TIME)
            if self.fade <= 0 then
              self.state = 'IDLE'
              self.target = nil
              self.pinSide = nil
            end
          else
            self.state = 'IDLE'
            self.target = nil
            self.pinSide = nil
          end
        else
          -- While pending, keep fade at 1 to avoid flickering during brief losses
          self.fade = 1
        end
      end
    end
  end

  function t:beginFrame()
    self._outlineDrawnThisFrame = false
    self._selectedOutlineDrawnThisFrame = false
    self._statIconHover = nil
  end

  function t:isHighlighted(kind, ref)
    local bf = self.battlefield
    if bf and (bf.imprintModal and bf.imprintModal.active) then return false end
    if self.ui and self.ui.pauseOverlayState and self.ui.pauseOverlayState.active then return false end

    local isTarget = self.target and self.target.kind == kind and self.target.ref == ref
    local isCandidate = self.candidate and self.candidate.kind == kind and self.candidate.ref == ref
    
    -- Also highlight the held unit and the absorb target unit (Fix for absorb hover rendering bug)
    local isHeld = (kind == 'roster') and (self._heldRef == ref)
    local isPred = (kind == 'roster') and (self._predTarget == ref)

    return isTarget or isCandidate or isHeld or isPred
  end

  local function selectionPulseAlpha(self)
    local t0 = (love.timer and love.timer.getTime and love.timer.getTime()) or 0
    local w = 0.5 + 0.5 * math.sin(t0 * 8.0)
    w = w * w
    return 0.68 + 0.32 * w
  end

  local function selectionPulseColorBoost(self)
    local t0 = (love.timer and love.timer.getTime and love.timer.getTime()) or 0
    local w = 0.5 + 0.5 * math.sin(t0 * 8.0)
    return w * w
  end

  local function drawHint(bf, target)
    if not target then return end
    -- Compute approximate sprite size as in renderer
    local area = bf.area
    if not area then return end
    local pad = math.floor(12 * t.ui.scale)
    local gx = area.x + pad
    local gy = area.y + pad + math.floor(28 * t.ui.scale)
    local gw = area.w - pad*2
    local gh = area.h - pad*2 - math.floor(28 * t.ui.scale)
    local basePx = 32
    local size
    if bf.mode == 'battle' then
      if t.ui.battle and t.ui.battle.allySize32 and t.ui.battle.allySize32 > 0 then
        size = math.max(basePx, math.floor(t.ui.battle.allySize32 / basePx) * basePx)
      else
        local targetA = math.floor(math.min(gw, gh) * 0.12 * (t.ui.battle and t.ui.battle.unitScale or 1))
        local aMul = math.max(1, math.ceil(targetA / basePx))
        size = basePx * aMul
      end
    else
      if t.ui.battle and t.ui.battle.allySize32 and t.ui.battle.allySize32 > 0 then
        size = math.max(basePx, math.floor(t.ui.battle.allySize32 / basePx) * basePx)
      else
        local targetP = math.floor(math.min(gw, gh) * 0.12 * (t.ui.battle and t.ui.battle.rosterScale or 1))
        local pMul = math.max(1, math.ceil(targetP / basePx))
        size = basePx * pMul
      end
    end
    -- Try to draw a per-pixel outline around the actual sprite quad using a shader
    local assets = bf.assets
    local unit
    local animName = 'idle'
    local frame = 1
    if (bf.mode == 'battle' or bf.gameOver) and target.kind == 'ally' and target.ref then
      if target.ref.sym == 'W' then
        if assets and assets.units then
          -- Prefer subclass asset if selected
          if target.ref.subclassKey and assets.units[target.ref.subclassKey] then
            unit = assets.units[target.ref.subclassKey]
          elseif target.ref.subclassName and assets.units[target.ref.subclassName] then
            unit = assets.units[target.ref.subclassName]
          else
            local r = (target.ref.rank or target.ref.star or 1)
            if r >= 3 and assets.units.MiniSwordMan03 then
              unit = assets.units.MiniSwordMan03
            elseif r >= 2 and assets.units.MiniSwordMan02 then
              unit = assets.units.MiniSwordMan02
            else
              unit = assets.units.MiniSwordMan
            end
          end
        end
      elseif target.ref.sym == 'A' then
        if assets and assets.units then
          local r = (target.ref.rank or target.ref.star or 1)
          if r >= 3 and assets.units.MiniArcherMan03 then
            unit = assets.units.MiniArcherMan03
          elseif r >= 2 and assets.units.MiniArcherMan02 then
            unit = assets.units.MiniArcherMan02
          else
            unit = assets.units.MiniArcherMan
          end
        end
      elseif target.ref.sym == 'S' then
        if assets and assets.units then
          local r = (target.ref.rank or target.ref.star or 1)
          if r >= 3 and assets.units.MiniSpearMan03 then
            unit = assets.units.MiniSpearMan03
          elseif r >= 2 and assets.units.MiniSpearMan02 then
            unit = assets.units.MiniSpearMan02
          else
            unit = assets.units.MiniSpearMan
          end
        end
      elseif target.ref.sym == 'H' then
        if assets and assets.units then
          if target.ref.subclassKey and assets.units[target.ref.subclassKey] then
            unit = assets.units[target.ref.subclassKey]
          elseif target.ref.subclassName and assets.units[target.ref.subclassName] then
            unit = assets.units[target.ref.subclassName]
          elseif target.ref.subclass and assets.units[target.ref.subclass] then
            unit = assets.units[target.ref.subclass]
          else
            local r = (target.ref.rank or target.ref.star or 1)
            local gr = normalizeRarityKey(target.ref.grade)
            if r <= 1 and gr == 'advanced' and assets.units['철기병'] then
              unit = assets.units['철기병']
            elseif r >= 3 and assets.units.MiniHorseMan03 then
              unit = assets.units.MiniHorseMan03
            elseif r >= 2 and assets.units['돌격병'] then
              unit = assets.units['돌격병']
            else
              unit = assets.units['기병']
            end
          end
        end
      end
      if target.ref.anim then
        animName = target.ref.anim.name or 'idle'
        frame = target.ref.anim.frame or 1
      end
    elseif bf.mode == 'battle' and target.kind == 'enemy' and target.ref then
      local ref = target.ref
      if assets and assets.units then
        local kind = tostring(ref.kind or '')
        unit = (ref.skin and assets.units[ref.skin])
          or (kind ~= '' and assets.units[kind])
          or (kind ~= '' and assets.units['Mini' .. kind])
          or nil
      end
      if ref.anim then
        animName = ref.anim.name or 'idle'
        frame = ref.anim.frame or 1
      end
    else
      -- spin mode roster
      local sym = target.sym
      if sym == 'W' then
        if assets and assets.units then
          -- Prefer subclass asset if selected on roster unit
          if target.ref and target.ref.subclassKey and assets.units[target.ref.subclassKey] then
            unit = assets.units[target.ref.subclassKey]
          elseif target.ref and target.ref.subclassName and assets.units[target.ref.subclassName] then
            unit = assets.units[target.ref.subclassName]
          else
            local r = (target.ref and (target.ref.rank or target.ref.star)) or 1
            if r >= 3 and assets.units.MiniSwordMan03 then
              unit = assets.units.MiniSwordMan03
            elseif r >= 2 and assets.units.MiniSwordMan02 then
              unit = assets.units.MiniSwordMan02
            else
              unit = assets.units.MiniSwordMan
            end
          end
        end
      elseif sym == 'A' then
        if assets and assets.units then
          local r = (target.ref and (target.ref.rank or target.ref.star)) or 1
          if r >= 3 and assets.units.MiniArcherMan03 then
            unit = assets.units.MiniArcherMan03
          elseif r >= 2 and assets.units.MiniArcherMan02 then
            unit = assets.units.MiniArcherMan02
          else
            unit = assets.units.MiniArcherMan
          end
        end
      elseif sym == 'S' then
        if assets and assets.units then
          local r = (target.ref and (target.ref.rank or target.ref.star)) or 1
          if r >= 3 and assets.units.MiniSpearMan03 then
            unit = assets.units.MiniSpearMan03
          elseif r >= 2 and assets.units.MiniSpearMan02 then
            unit = assets.units.MiniSpearMan02
          else
            unit = assets.units.MiniSpearMan
          end
        end
      elseif sym == 'H' then
        if assets and assets.units then
          if target.ref and target.ref.subclassKey and assets.units[target.ref.subclassKey] then
            unit = assets.units[target.ref.subclassKey]
          elseif target.ref and target.ref.subclassName and assets.units[target.ref.subclassName] then
            unit = assets.units[target.ref.subclassName]
          elseif target.ref and target.ref.subclass and assets.units[target.ref.subclass] then
            unit = assets.units[target.ref.subclass]
          else
            local r = (target.ref and (target.ref.rank or target.ref.star)) or 1
            local gr = target.ref and normalizeRarityKey(target.ref.grade) or 'normal'
            if r <= 1 and gr == 'advanced' and assets.units['철기병'] then
              unit = assets.units['철기병']
            elseif r >= 3 and assets.units.MiniHorseMan03 then
              unit = assets.units.MiniHorseMan03
            elseif r >= 2 and assets.units['돌격병'] then
              unit = assets.units['돌격병']
            else
              unit = assets.units['기병']
            end
          end
        end
      elseif sym == 'M' then
        if assets and assets.units then
          local r = (target.ref and (target.ref.rank or target.ref.star)) or 1
          local gr = target.ref and normalizeRarityKey(target.ref.grade) or 'normal'
          if r >= 3 then
            unit = assets.units.MiniMage03 or assets.units['현자 엘프'] or assets.units.MiniMage
          elseif r >= 2 then
            unit = assets.units.MiniMage02 or assets.units['암흑술사'] or assets.units.MiniMage
          elseif r <= 1 and gr == 'advanced' and assets.units['마도사'] then
            unit = assets.units['마도사']
          else
            unit = assets.units.MiniMage or assets.units['마법사']
          end
        end
      elseif sym == 'D' then
        if assets and assets.units then
          local r = (target.ref and (target.ref.rank or target.ref.star)) or 1
          local gr = target.ref and normalizeRarityKey(target.ref.grade) or 'normal'
          if r >= 3 then
            unit = assets.units.MiniPrinceMan03 or assets.units['검황'] or assets.units.MiniPrinceMan
          elseif r >= 2 then
            unit = assets.units.MiniPrinceMan02 or assets.units['황제'] or assets.units.MiniPrinceMan
          elseif r <= 1 and gr == 'advanced' and assets.units['드루이드'] then
            unit = assets.units['드루이드']
          else
            unit = assets.units.MiniPrinceMan or assets.units['결투사']
          end
        end
      end
      if target.ref and target.ref.anim then
        animName = target.ref.anim.name or 'idle'
        frame = target.ref.anim.frame or 1
      end
    end
    local drewOutline = false
    if unit and unit.image and unit.quads and unit.quads[animName] then
      local animDef = unit.animations and unit.animations[animName] or unit.animations and unit.animations.idle or {frames=1}
      frame = math.max(1, math.min(frame, animDef.frames or frame))
      local quad = unit.quads[animName][frame]
      if quad and target and target.x and target.y then
        -- Standardize highlight drawing to use drawing method for consistency (Fix for selection square bug)
        local hx = floori(target.x - size / 2)
        local hy = floori(target.y - size / 2)
        local scalex = size / unit.frameW
        local scaley = size / unit.frameH
        t:drawOutlineSprite(unit, animName, frame, hx, hy, scalex, scaley, nil, nil, target.ref)
        drewOutline = true
      end
    end
    if not drewOutline then
      -- Fallback: white 1px rectangle around the computed draw rect
      love.graphics.setColor(COLORS.hint)
      love.graphics.setLineWidth(1)
      love.graphics.setLineStyle('rough')
      local sx = floori(target.x - size/2)
      local sy = floori(target.y - size/2)
      love.graphics.rectangle('line', sx, sy, size, size)
      love.graphics.setColor(1,1,1,1)
    end
  end

  -- Internal: get or create a unified outline shader (used for sprites and plain images)
  local function getOutlineShader(self)
    if self._outlineShader then return self._outlineShader end
    self._outlineShader = love.graphics.newShader([[ 
      extern vec2 texelSize;
      extern vec4 outlineColor;
      extern float threshold;
      extern number u_usePrism; 
      extern number u_time;     
      // UV rect for atlas clamping: x, y, width, height (0..1)
      extern vec4 u_frameUV;     
      // Radial mask (optional)
      extern number u_useRadMask; 
      extern vec2 u_center;       
      extern float u_innerRadius; 
      // Outer-only gating (optional)
      extern number u_useOuterOnly; 
      extern float u_step;          
      // Ring exclusion mask in SCREEN space
      extern number u_useRingMask;  
      extern vec2   u_ringCenter;   
      extern float  u_ringInner;    
      extern float  u_ringOuter;    
      extern number u_selectedSweep;
      extern vec2 u_sweepCenter;

      vec4 safeTexel(Image tex, vec2 tc) {
        // Use a small epsilon to avoid floating point precision issues at bounds
        float eps = 0.00001;
        vec4 color = Texel(tex, clamp(tc, u_frameUV.xy, u_frameUV.xy + u_frameUV.zw));
        vec2 mask = step(u_frameUV.xy - eps, tc) * step(tc, u_frameUV.xy + u_frameUV.zw + eps);
        return color * (mask.x * mask.y);
      }

      vec4 effect(vec4 color, Image tex, vec2 tc, vec2 sc){
        float a0 = safeTexel(tex, tc).a;
        if (a0 <= threshold) {
          float a1 = safeTexel(tex, tc + vec2(texelSize.x, 0.0)).a;
          float a2 = safeTexel(tex, tc + vec2(-texelSize.x, 0.0)).a;
          float a3 = safeTexel(tex, tc + vec2(0.0, texelSize.y)).a;
          float a4 = safeTexel(tex, tc + vec2(0.0, -texelSize.y)).a;
          float a5 = safeTexel(tex, tc + vec2(texelSize.x, texelSize.y)).a;
          float a6 = safeTexel(tex, tc + vec2(-texelSize.x, texelSize.y)).a;
          float a7 = safeTexel(tex, tc + vec2(texelSize.x, -texelSize.y)).a;
          float a8 = safeTexel(tex, tc + vec2(-texelSize.x, -texelSize.y)).a;
          float neighbor = max(max(max(a1,a2),max(a3,a4)), max(max(a5,a6),max(a7,a8)));
          if (neighbor > threshold) {
            if (u_useRadMask > 0.5) {
              float r = length(tc - u_center);
              if (r < u_innerRadius) return vec4(0.0);
            }
            if (u_useOuterOnly > 0.5) {
              vec2 dir = tc - u_center;
              float len = length(dir);
              if (len > 0.0001) {
                vec2 stepv = dir * (u_step / len);
                float aOut = safeTexel(tex, tc + stepv).a;
                if (aOut > threshold) return vec4(0.0);
              }
            }
            if (u_useRingMask > 0.5) {
              float d = length(sc - u_ringCenter);
              if (d >= u_ringInner && d <= u_ringOuter) return vec4(0.0);
            }
            if (u_usePrism > 0.5) {
              float p = (sc.x * 0.06 + sc.y * 0.04) + u_time * 1.5;
              float pr = 0.70 + 0.30 * sin(p + 0.0);
              float pg = 0.65 + 0.35 * sin(p + 2.1);
              float pb = 0.75 + 0.25 * sin(p + 4.2);
              vec3 rgb = clamp(vec3(pr, pg, pb), 0.0, 1.0);
              if (u_selectedSweep > 0.5) {
                vec2 d = tc - u_sweepCenter;
                float angle = atan(d.y, d.x) / 6.2831853 + 0.5;
                float sweepPos = fract(angle - u_time * 0.55);
                float sweep = 1.0 - smoothstep(0.0, 0.16, abs(sweepPos - 0.5));
                rgb = mix(rgb, vec3(1.0, 0.95, 0.72), sweep * 0.75);
              }
              return vec4(rgb, outlineColor.a);
            }
            if (u_selectedSweep > 0.5) {
              vec2 d = tc - u_sweepCenter;
              float angle = atan(d.y, d.x) / 6.2831853 + 0.5;
              float sweepPos = fract(angle - u_time * 0.55);
              float sweep = 1.0 - smoothstep(0.0, 0.16, abs(sweepPos - 0.5));
              vec3 rgb = mix(outlineColor.rgb, vec3(1.0, 0.92, 0.58), sweep * 0.85);
              float alpha = min(1.0, outlineColor.a + sweep * 0.25);
              return vec4(rgb, alpha);
            }
            return outlineColor;
          }
        }
        return vec4(0.0,0.0,0.0,0.0);
      }
    ]])
    return self._outlineShader
  end

  -- Internal: get or create an inner-outline shader (draws a 1px stroke INSIDE the opaque silhouette)
  local function getInnerOutlineShader(self)
    if self._innerOutlineShader then return self._innerOutlineShader end
    self._innerOutlineShader = love.graphics.newShader([[ 
      extern vec2 texelSize;
      extern vec4 outlineColor;
      extern float threshold;
      // Optional radial mask to suppress inner-hole edges
      extern number u_useRadMask; // 0 or 1
      extern vec2 u_center;       // texture coords 0..1
      extern float u_innerRadius; // texture coord units
      vec4 effect(vec4 color, Image tex, vec2 tc, vec2 sc){
        float a0 = Texel(tex, tc).a;
        if (a0 > threshold) {
          float a1 = Texel(tex, tc + vec2(texelSize.x, 0.0)).a;
          float a2 = Texel(tex, tc + vec2(-texelSize.x, 0.0)).a;
          float a3 = Texel(tex, tc + vec2(0.0, texelSize.y)).a;
          float a4 = Texel(tex, tc + vec2(0.0, -texelSize.y)).a;
          float a5 = Texel(tex, tc + vec2(texelSize.x, texelSize.y)).a;
          float a6 = Texel(tex, tc + vec2(-texelSize.x, texelSize.y)).a;
          float a7 = Texel(tex, tc + vec2(texelSize.x, -texelSize.y)).a;
          float a8 = Texel(tex, tc + vec2(-texelSize.x, -texelSize.y)).a;
          float neighborMin = min(min(min(a1,a2),min(a3,a4)), min(min(a5,a6),min(a7,a8)));
          if (neighborMin <= threshold) {
            if (u_useRadMask > 0.5) {
              float r = length(tc - u_center);
              if (r < u_innerRadius) return vec4(0.0);
            }
            return outlineColor;
          }
        }
        return vec4(0.0,0.0,0.0,0.0);
      }
    ]])
    return self._innerOutlineShader
  end

  -- Draw outline directly when renderer draws the sprite to ensure perfect sync
  function t:drawOutlineSprite(unit, animName, frame, sx, sy, scalex, scaley, colorOverride, thicknessMul, ref)
    if not unit or not unit.image or not unit.quads or not unit.quads[animName] then return end

    -- Block outlines when modal is active or paused
    local bf = self.battlefield
    if bf and (bf.imprintModal and bf.imprintModal.active) then return end
    if self.ui and self.ui.pauseOverlayState and self.ui.pauseOverlayState.active then return end

    local quad = unit.quads[animName][frame]
    if not quad then return end

    -- Handle flip if ref.facing is provided (Fix for "hover border flip" bug)
    local drawX, drawY, drawSX, drawSY = sx, sy, scalex, scaley
    if ref and ref.facing == -1 then
      local _, _, qw, qh = quad:getViewport()
      drawSX = -scalex
      drawX = sx + qw * math.abs(scalex)
    end

    self._outlineShader = getOutlineShader(self)
    local iw, ih = unit.image:getWidth(), unit.image:getHeight()
    local mul = (thicknessMul ~= nil) and thicknessMul or 1
    local selected = isSelectedUnit(self, ref or unit)
    local oc = colorOverride or getUnitHoverOutlineColor(self, ref or unit)

    -- Selection pulse: keep grade color and pulse visibility via alpha + thickness.
    local selBlink = 0
    if selected and oc then
      local prismFlag = oc.prism
      local aMul = selectionPulseAlpha(self)
      local colorBoost = selectionPulseColorBoost(self)
      -- Re-calculate selBlink for the additive pass
      local t0 = (love.timer and love.timer.getTime and love.timer.getTime()) or 0
      selBlink = 0.5 + 0.5 * math.sin(t0 * 7.0)
      selBlink = selBlink * selBlink

      local warmPulse = 0.22 + 0.26 * colorBoost
      local baseR, baseG, baseB = oc[1] or 1, oc[2] or 1, oc[3] or 1
      oc = {
        math.min(1, baseR * (1 - warmPulse) + 1.00 * warmPulse),
        math.min(1, baseG * (1 - warmPulse) + 0.84 * warmPulse),
        math.min(1, baseB * (1 - warmPulse) + 0.42 * warmPulse),
        math.min(1, (oc[4] or 1) * aMul) 
      }
      oc.prism = prismFlag
    end
    -- Defaults for optional gates when drawing sprites
    self._outlineShader:send('threshold', 0.01)
    self._outlineShader:send('u_useRadMask', 0)
    self._outlineShader:send('u_innerRadius', 0.0)
    
    -- Quad and UV bounds
    local qx, qy, qw, qh = quad:getViewport()
    self._outlineShader:send('u_frameUV', {qx/iw, qy/ih, qw/iw, qh/ih})

    -- UV Center
    local cx = (qx + (qw/2)) / math.max(1, iw)
    local cy = (qy + (qh/2)) / math.max(1, ih)
    self._outlineShader:send('u_center', {cx, cy})
    local sweepCx, sweepCy = cx, cy
    local tightBounds = unit.bounds and unit.bounds[animName] and unit.bounds[animName][frame]
    if not tightBounds then
      tightBounds = getAlphaBoundsFromImageData(unit.imageData, qx, qy, qw, qh)
    end
    if tightBounds and tightBounds.w and tightBounds.h and tightBounds.w > 0 and tightBounds.h > 0 then
      sweepCx = (qx + (tightBounds.x or 0) + tightBounds.w * 0.5) / math.max(1, iw)
      sweepCy = (qy + (tightBounds.y or 0) + tightBounds.h * 0.5) / math.max(1, ih)
    end
    self._outlineShader:send('u_sweepCenter', {sweepCx, sweepCy})

    self._outlineShader:send('u_useOuterOnly', 0)
    self._outlineShader:send('u_step', math.max(1/iw, 1/ih) * 1.5)
    self._outlineShader:send('u_useRingMask', 0)
    self._outlineShader:send('u_ringCenter', {0.0, 0.0})
    self._outlineShader:send('u_ringInner', 0.0)
    self._outlineShader:send('u_ringOuter', 0.0)
    self._outlineShader:send('u_selectedSweep', 0)
    self._outlineShader:send('u_usePrism', (oc and oc.prism) and 1 or 0)
    self._outlineShader:send('u_time', love.timer.getTime() % 10000)

    -- Main outline pass (thickness is controlled ONLY by mul)
    self._outlineShader:send('texelSize', {(mul)/iw, (mul)/ih})
    love.graphics.setShader(self._outlineShader)
    love.graphics.setColor(1,1,1,1)

    -- If selected, draw a black background first for high contrast
    if selected then
      self._outlineShader:send('u_selectedSweep', 0)
      self._outlineShader:send('outlineColor', {0, 0, 0, 0.8})
      self._outlineShader:send('u_usePrism', 0)
      love.graphics.draw(unit.image, quad, floori(drawX), floori(drawY), 0, drawSX, drawSY)
    end

    -- Draw once normally
    self._outlineShader:send('u_selectedSweep', selected and 1 or 0)
    self._outlineShader:send('outlineColor', {oc[1] or 1, oc[2] or 1, oc[3] or 1, oc[4] or 1})
    self._outlineShader:send('u_usePrism', (oc and oc.prism) and 1 or 0)
    self._outlineShader:send('u_time', love.timer.getTime() % 10000)
    love.graphics.draw(unit.image, quad, floori(drawX), floori(drawY), 0, drawSX, drawSY)

    -- If selected, draw a subtle additive sweep on the outline without blinking the sprite.
    if selected and oc then
      local oldBlend, oldAlphaMode = love.graphics.getBlendMode()
      love.graphics.setBlendMode("add")
      self._outlineShader:send('u_selectedSweep', 1)
      self._outlineShader:send('outlineColor', {oc[1] or 1, oc[2] or 1, oc[3] or 1, (oc[4] or 1) * 0.24})
      love.graphics.draw(unit.image, quad, floori(drawX), floori(drawY), 0, drawSX, drawSY)

      local whiteShader = getIconWhiteShader()
      if whiteShader then
        love.graphics.setShader(whiteShader)
        love.graphics.setColor(1, 1, 1, 0.4 * selBlink)
        love.graphics.draw(unit.image, quad, floori(drawX), floori(drawY), 0, drawSX, drawSY)
      end
      
      love.graphics.setBlendMode(oldBlend, oldAlphaMode)
    end
    love.graphics.setShader()
    self._outlineDrawnThisFrame = true
    if selected then
      self._selectedOutlineDrawnThisFrame = true
    end
  end

  -- Draw an INNER outline stroke (inside the sprite) for effects like Fortify.
  function t:drawInnerOutlineSprite(unit, animName, frame, sx, sy, scalex, scaley, colorOverride, thicknessMul, innerRadius)
    if not unit or not unit.image or not unit.quads or not unit.quads[animName] then return end
    local quad = unit.quads[animName][frame]
    if not quad then return end
    self._innerOutlineShader = getInnerOutlineShader(self)
    local iw, ih = unit.image:getWidth(), unit.image:getHeight()
    local mul = (thicknessMul ~= nil) and thicknessMul or 1
    self._innerOutlineShader:send('texelSize', {(mul)/iw, (mul)/ih})
    local oc = colorOverride or {0,0,0,1}
    self._innerOutlineShader:send('outlineColor', {oc[1] or 0, oc[2] or 0, oc[3] or 0, oc[4] or 1})
    self._innerOutlineShader:send('threshold', 0.01)
    if innerRadius and innerRadius > 0 then
      self._innerOutlineShader:send('u_useRadMask', 1)
      self._innerOutlineShader:send('u_center', {0.5, 0.5})
      self._innerOutlineShader:send('u_innerRadius', innerRadius)
    else
      self._innerOutlineShader:send('u_useRadMask', 0)
      self._innerOutlineShader:send('u_center', {0.5, 0.5})
      self._innerOutlineShader:send('u_innerRadius', 0.0)
    end
    love.graphics.setShader(self._innerOutlineShader)
    love.graphics.setColor(1,1,1,1)
    love.graphics.draw(unit.image, quad, floori(sx), floori(sy), 0, scalex, scaley)
    love.graphics.setShader()
    self._outlineDrawnThisFrame = true
  end

  -- Draw outline around a plain image (non-sprite/quad), using the same shader and style as units
  -- outerOnly: when true, only the outer silhouette is outlined (suppresses inner holes)
  -- ring mask (optional): pass ringCx, ringCy (screen px), ringInner, ringOuter to exclude outline inside timer ring band
  function t:drawOutlineImage(image, x, y, scalex, scaley, ox, oy, colorOverride, outerOnly, ringCx, ringCy, ringInner, ringOuter, thicknessMul, quad, ref, sourceUnit)
    if not image then return end
    
    local selected = isSelectedUnit(self, ref)
    local oc = colorOverride or SOFT_WHITE

    -- Selection pulse: keep grade color and pulse visibility via alpha + thickness.
    local selBlink = 0
    if selected and oc then
      local prismFlag = oc.prism
      local aMul = selectionPulseAlpha(self)
      local colorBoost = selectionPulseColorBoost(self)
      -- Re-calculate selBlink for the additive pass
      local t0 = (love.timer and love.timer.getTime and love.timer.getTime()) or 0
      selBlink = 0.5 + 0.5 * math.sin(t0 * 7.0)
      selBlink = selBlink * selBlink

      local warmPulse = 0.22 + 0.26 * colorBoost
      local baseR, baseG, baseB = oc[1] or 1, oc[2] or 1, oc[3] or 1
      oc = {
        math.min(1, baseR * (1 - warmPulse) + 1.00 * warmPulse),
        math.min(1, baseG * (1 - warmPulse) + 0.84 * warmPulse),
        math.min(1, baseB * (1 - warmPulse) + 0.42 * warmPulse),
        math.min(1, (oc[4] or 1) * aMul) 
      }
      oc.prism = prismFlag
    end

    self._outlineShader = getOutlineShader(self)
    local iw, ih = image:getWidth(), image:getHeight()
    local mul = (thicknessMul ~= nil) and thicknessMul or 1
    self._outlineShader:send('texelSize', {(mul)/iw, (mul)/ih})
    self._outlineShader:send('u_usePrism', (oc and oc.prism) and 1 or 0)
    self._outlineShader:send('u_time', love.timer.getTime() % 10000)
    self._outlineShader:send('threshold', 0.01)
    
    -- Setup optional gates
    local useOuter = (outerOnly and 1) or 0
    self._outlineShader:send('u_useOuterOnly', useOuter)
    
    -- UV Rect for atlas clamping
    if quad then
      local qx, qy, qw, qh = quad:getViewport()
      self._outlineShader:send('u_frameUV', {qx/iw, qy/ih, qw/iw, qh/ih})
    else
      self._outlineShader:send('u_frameUV', {0, 0, 1, 1})
    end

    -- center in texture coords based on origin.
    -- If using a quad, we must account for the quad's top-left in the texture.
    local cx = (ox or 0) / math.max(1, iw)
    local cy = (oy or 0) / math.max(1, ih)
    if quad then
      local qx, qy = quad:getViewport()
      cx = (qx + (ox or 0)) / math.max(1, iw)
      cy = (qy + (oy or 0)) / math.max(1, ih)
    end
    self._outlineShader:send('u_center', {cx, cy})
    do
      local sweepCx, sweepCy = 0.5, 0.5
      if quad then
        local qx, qy, qw, qh = quad:getViewport()
        local tightBounds = nil
        if sourceUnit and sourceUnit.bounds and sourceUnit.quads then
          for animName, quads in pairs(sourceUnit.quads) do
            for fIdx, q in ipairs(quads) do
              if q == quad then
                tightBounds = sourceUnit.bounds[animName] and sourceUnit.bounds[animName][fIdx]
                break
              end
            end
            if tightBounds then break end
          end
        end
        if not tightBounds then
          local imageData = (sourceUnit and sourceUnit.imageData) or getImageDataFromImage(image)
          tightBounds = getAlphaBoundsFromImageData(imageData, qx, qy, qw, qh)
        end
        if tightBounds and tightBounds.w and tightBounds.h and tightBounds.w > 0 and tightBounds.h > 0 then
          sweepCx = (qx + (tightBounds.x or 0) + tightBounds.w * 0.5) / math.max(1, iw)
          sweepCy = (qy + (tightBounds.y or 0) + tightBounds.h * 0.5) / math.max(1, ih)
        else
          sweepCx = (qx + qw * 0.5) / math.max(1, iw)
          sweepCy = (qy + qh * 0.5) / math.max(1, ih)
        end
      else
        local imageData = getImageDataFromImage(image)
        local tightBounds = getAlphaBoundsFromImageData(imageData, 0, 0, iw, ih)
        if tightBounds and tightBounds.w and tightBounds.h and tightBounds.w > 0 and tightBounds.h > 0 then
          sweepCx = ((tightBounds.x or 0) + tightBounds.w * 0.5) / math.max(1, iw)
          sweepCy = ((tightBounds.y or 0) + tightBounds.h * 0.5) / math.max(1, ih)
        end
      end
      self._outlineShader:send('u_sweepCenter', {sweepCx, sweepCy})
    end
    self._outlineShader:send('u_step', math.max(1/iw, 1/ih) * 1.5)
    self._outlineShader:send('u_selectedSweep', 0)
    
    -- No radial mask by default for plain images
    self._outlineShader:send('u_useRadMask', 0)
    self._outlineShader:send('u_innerRadius', 0.0)
    
    -- Ring exclusion (screen space)
    if ringCx and ringCy and ringInner and ringOuter then
      self._outlineShader:send('u_useRingMask', 1)
      self._outlineShader:send('u_ringCenter', {ringCx, ringCy})
      self._outlineShader:send('u_ringInner', ringInner)
      self._outlineShader:send('u_ringOuter', ringOuter)
    else
      self._outlineShader:send('u_useRingMask', 0)
    end
    
    love.graphics.setShader(self._outlineShader)
    love.graphics.setColor(1,1,1,1)
    
    -- Pass 1 (Optional): Black background for high contrast if selected
    if selected then
      self._outlineShader:send('u_selectedSweep', 0)
      self._outlineShader:send('outlineColor', {0, 0, 0, 0.8})
      self._outlineShader:send('u_usePrism', 0)
      if quad then
        love.graphics.draw(image, quad, floori(x), floori(y), 0, scalex or 1, scaley or 1, ox or 0, oy or 0)
      else
        love.graphics.draw(image, floori(x), floori(y), 0, scalex or 1, scaley or 1, ox or 0, oy or 0)
      end
    end

    -- Pass 2: Main outline pass
    self._outlineShader:send('u_selectedSweep', selected and 1 or 0)
    self._outlineShader:send('outlineColor', {oc[1] or 1, oc[2] or 1, oc[3] or 1, oc[4] or 1})
    self._outlineShader:send('u_usePrism', (oc and oc.prism) and 1 or 0)
    self._outlineShader:send('u_time', love.timer.getTime() % 10000)
    if quad then
      love.graphics.draw(image, quad, floori(x), floori(y), 0, scalex or 1, scaley or 1, ox or 0, oy or 0)
    else
      love.graphics.draw(image, floori(x), floori(y), 0, scalex or 1, scaley or 1, ox or 0, oy or 0)
    end

    -- Pass 3 (Optional): subtle additive sweep for selected units
    if selected then
      local oldBlend, oldAlphaMode = love.graphics.getBlendMode()
      love.graphics.setBlendMode("add")
      self._outlineShader:send('u_selectedSweep', 1)
      self._outlineShader:send('outlineColor', {oc[1] or 1, oc[2] or 1, oc[3] or 1, (oc[4] or 1) * 0.24})
      if quad then
        love.graphics.draw(image, quad, floori(x), floori(y), 0, scalex or 1, scaley or 1, ox or 0, oy or 0)
      else
        love.graphics.draw(image, floori(x), floori(y), 0, scalex or 1, scaley or 1, ox or 0, oy or 0)
      end

      local whiteShader = getIconWhiteShader()
      if whiteShader then
        love.graphics.setShader(whiteShader)
        love.graphics.setColor(1, 1, 1, 0.4 * selBlink)
        if quad then
          love.graphics.draw(image, quad, floori(x), floori(y), 0, scalex or 1, scaley or 1, ox or 0, oy or 0)
        else
          love.graphics.draw(image, floori(x), floori(y), 0, scalex or 1, scaley or 1, ox or 0, oy or 0)
        end
      end
      love.graphics.setBlendMode(oldBlend, oldAlphaMode)
    end
    
    love.graphics.setShader()
    self._outlineDrawnThisFrame = true
    if selected then
      self._selectedOutlineDrawnThisFrame = true
    end
  end

  -- Pixel-perfect alpha hit-test for a plain image drawn with origin and scale
  -- idata: love.image.ImageData for the image (required)
  -- x,y: screen-space draw position passed to love.graphics.draw (the position where origin ox,oy is placed)
  -- scalex,scaley: scales used in draw
  -- ox,oy: origin in source pixels (passed to draw)
  -- mx,my: mouse position in screen-space
  -- threshold: alpha threshold (0..1) to consider as opaque
  function t:hitTestImageAlpha(idata, x, y, scalex, scaley, ox, oy, mx, my, threshold)
    if not idata then return false end
    scalex = scalex or 1; scaley = scaley or 1
    ox = ox or 0; oy = oy or 0
    local px0 = x - (ox * scalex)
    local py0 = y - (oy * scaley)
    local u = (mx - px0) / math.max(1e-9, scalex)
    local v = (my - py0) / math.max(1e-9, scaley)
    local iw, ih = idata:getDimensions()
    if u < 0 or v < 0 or u >= iw or v >= ih then return false end
    local ix = math.floor(u)
    local iy = math.floor(v)
    if ix < 0 or iy < 0 or ix >= iw or iy >= ih then return false end
    local _, _, _, a = idata:getPixel(ix, iy)
    local thr = (threshold ~= nil) and threshold or 0.05
    return (a or 0) > thr
  end

  -- Compute unit pixel size based on current unit draw scale (virtual pixels per source pixel)
  local function getUnitPixelSize(self)
    local ui = self.ui
    local bf = self.battlefield
    local area = bf and bf.area
    if not (ui and area and bf and bf.assets and bf.assets.units) then return 1 end
    local basePx = 32
    local pad = math.floor(10 * ui.scale)
    local gw = area.w - pad*2
    local gh = area.h - pad*2 - math.floor(22 * ui.scale)
    local aSize
    if ui.battle and ui.battle.allySize32 and ui.battle.allySize32 > 0 then
      aSize = math.max(basePx, math.floor(ui.battle.allySize32 / basePx) * basePx)
    else
      local targetA = math.floor(math.min(gw, gh) * 0.12 * ((ui.battle and ui.battle.unitScale) or 1))
      local aMul = math.max(1, math.ceil(targetA / basePx))
      aSize = basePx * aMul
    end
    local ref = bf.assets.units.MiniSwordMan or bf.assets.units.MiniArcherMan or bf.assets.units.MiniSpearMan
    local frameW = (ref and ref.frameW) or basePx
    local pixelScale = aSize / math.max(1, frameW)
    pixelScale = math.max(1, math.floor(pixelScale + 0.5))
    return pixelScale
  end

  -- Draw a pixel-rounded rectangle using unit pixel size for crisp corners
  local function drawPixelRoundedBox(self, x, y, w, h, fillCol, borderCol)
    local unitPx = getUnitPixelSize(self)
    local k = math.max(1, math.floor(((RADIUS or 3) / unitPx) + 0.5))
    local maxK = math.min(math.floor(w / (2*unitPx)), math.floor(h / (2*unitPx)))
    if maxK < 1 then maxK = 1 end
    if k > maxK then k = maxK end
    local r = k * unitPx
    -- Fill color
    if fillCol then love.graphics.setColor(fillCol[1], fillCol[2], fillCol[3], (fillCol[4] or 1)) end
    -- Center (exclude top/bottom corner bands to avoid double-draw dark strips)
    if h - 2*r > 0 then
      love.graphics.rectangle('fill', floori(x + r), floori(y + r), floori(w - 2*r), floori(h - 2*r))
    end
    -- Sides
    if h - 2*r > 0 then
      love.graphics.rectangle('fill', floori(x), floori(y + r), floori(r), floori(h - 2*r))
      love.graphics.rectangle('fill', floori(x + w - r), floori(y + r), floori(r), floori(h - 2*r))
    end
    -- Top and bottom stepped bands
    for i = 0, (k - 1) do
      local inset = r - (i + 1) * unitPx
      if inset < 0 then inset = 0 end
      local rowW = w - 2 * inset
      if rowW > 0 then
        -- Top row
        love.graphics.rectangle('fill', floori(x + inset), floori(y + i * unitPx), floori(rowW), floori(unitPx))
        -- Bottom row
        love.graphics.rectangle('fill', floori(x + inset), floori(y + h - (i + 1) * unitPx), floori(rowW), floori(unitPx))
      end
    end
    -- Border (unitPx thickness)
    if borderCol then
      love.graphics.setColor(borderCol[1], borderCol[2], borderCol[3], (borderCol[4] or 1))
      local t = unitPx
      -- Horizontal stepped borders (top/bottom)
      for i = 0, (k - 1) do
        local inset = r - (i + 1) * unitPx
        if inset < 0 then inset = 0 end
        local rowW = w - 2 * inset
        if rowW > 0 then
          love.graphics.rectangle('fill', floori(x + inset), floori(y + i * unitPx), floori(rowW), floori(t))
          love.graphics.rectangle('fill', floori(x + inset), floori(y + h - (i + 1) * unitPx), floori(rowW), floori(t))
        end
      end
      -- Vertical borders (left/right), between rounded bands
      local midH = h - 2 * r
      if midH > 0 then
        love.graphics.rectangle('fill', floori(x), floori(y + r), floori(t), floori(midH))
        love.graphics.rectangle('fill', floori(x + w - t), floori(y + r), floori(t), floori(midH))
      end
    end
  end

  local function drawStatIconHoverTooltip(self)
    local hover = self and self._statIconHover
    local textKey = hover and STAT_ICON_TOOLTIP_TEXT_KEY[hover.key]
    local ui = self and self.ui
    local font = ui and ui.font
    if not (textKey and ui and ui.virtual and font) then return end

    local text = lang.getText(textKey, _G.currentGameLang or 'ko')
    local pad, gap = 4, 4
    local boxW = math.floor(font:getWidth(text) + pad * 2 + 0.5)
    local boxH = math.floor(font:getHeight() + pad * 2 + 0.5)
    local x = math.floor(hover.x + hover.w + gap + 0.5)
    if x + boxW > ui.virtual.W then
      x = math.floor(hover.x - boxW - gap + 0.5)
    end
    local y = math.floor(hover.y + (hover.h - boxH) * 0.5 + 0.5)
    x = math.max(0, math.min(x, ui.virtual.W - boxW))
    y = math.max(0, math.min(y, ui.virtual.H - boxH))

    drawPixelRoundedBox(self, x, y, boxW, boxH, { 0, 0, 0, 0.95 }, nil)
    love.graphics.setFont(font)
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.print(text, x + pad, y + pad - 1)
  end

  local function isMagnusRef(ref)
    return ref and (ref.subclass == '마그누스' or ref.subclassName == '마그누스' or ref.subclassKey == '마그누스')
  end

  local function isCrusherRef(ref)
    return ref and (ref.subclass == '크러셔' or ref.subclassName == '크러셔' or ref.subclassKey == '크러셔')
  end

  local function drawBox(self, anchorX, anchorY)
    if not self.target or not self.cache or not self.cache.layout then return end
    local L = self.cache.layout
    local w, h = L.width, L.height
  -- Anchor near the unit with pinned side to avoid jitter
  local W, H = self.ui.virtual.W, self.ui.virtual.H
  local ax = anchorX or self.mouseX
  local ay = anchorY or self.mouseY
  local margin = 10
  -- Determine pin on first draw of visible tooltip
  if not self.pinSide then
    local preferRight = (ax + w + margin <= W)
    local preferAbove = (ay - h - margin >= 0)
    self.pinSide = { right = preferRight, above = preferAbove }
  end
  local right = self.pinSide.right
  local above = self.pinSide.above
  -- Recompute anchored position every frame using pinned side
  local x = right and (ax + margin) or (ax - margin - w)
  local y = above and (ay - margin - h) or (ay + margin)
  -- Clamp to screen to avoid off-screen while preserving side
  if x < 0 then x = 0 end
  if x + w > W then x = W - w end
  if y < 0 then y = 0 end
  if y + h > H then y = H - h end
    x, y = floori(x), floori(y)
  -- Apply unified fade alpha to all elements
  local baseAlpha = self.locked and 1 or self.fade
  local k = 1
  if self.crossPrevLayout then
    k = math.min(1, (self.crossT or 0) / CROSS_FADE)
  end
  local function drawOne(layout, info, mul)
    if not layout then return end
    local lw, lh = layout.width, layout.height
  local fc = { COLORS.boxFill[1], COLORS.boxFill[2], COLORS.boxFill[3], (COLORS.boxFill[4] or 0.75) * baseAlpha * mul }
  -- No border: draw solid fill only for a cleaner look
  drawPixelRoundedBox(self, x, y, lw, lh, fc, nil)

    -- Text and lines
    local font = self.ui.font
    love.graphics.setFont(font)
    local scaledPad = layout.scaledPad or (PADDING * 0.5)
    local lineSpacing = layout.lineSpacing or 3
    local titleSpacing = layout.titleSpacing or 8
    local titleLeftNudge = layout.titleLeftNudge or 0
  local iconAdvance = layout.iconAdvance or 12
    local cy = floori(y + scaledPad)
  local assets = self.battlefield and self.battlefield.assets
    
    for _, ln in ipairs(layout.lines) do
    local lnScale = ln.scale or (layout.statScale or 1)
    local drawY = cy
    -- Nudge the title line (icon + text) slightly left while preserving icon-text gap
  local currentX = floori(x + scaledPad - ((ln.isTitle and titleLeftNudge) or 0))

      if ln.kind == 'thinSep' then
        local pb = ln.padBefore or 1
        local pa = ln.padAfter or 2
        local tail = (ln.sepTailSpacing ~= nil) and ln.sepTailSpacing or 2
        cy = cy + pb
        love.graphics.setColor(0.35, 0.35, 0.35, 0.8 * baseAlpha * mul)
        love.graphics.rectangle('fill', x + scaledPad, cy, lw - scaledPad * 2, 1)
        love.graphics.setColor(1, 1, 1, 1)
        cy = cy + 1 + pa + tail
        cy = floori(cy)
      else
      
      -- Draw icon if present (title line)
      if ln.icon and assets then
        local icon = (assets.iconsSmall and assets.iconsSmall[ln.icon]) or (assets.icons and assets.icons[ln.icon])
        if icon then
          -- Align icon to integer pixel grid for exact top/bottom symmetry
          local iconY = floori(drawY)
          -- Check if this should have prism foil effect
          local applyFoil =
            ln.iconFoil
            or (info and info.jackpot5th)
          
          if applyFoil then
            -- For prism units: draw base white silhouette, then prism overlay on top
            local sh = getIconWhiteShader()
            if sh then love.graphics.setShader(sh) end
            local ic = ln.iconColor or {1,1,1,1}
            love.graphics.setColor(ic[1] or 1, ic[2] or 1, ic[3] or 1, (ic[4] or 1) * baseAlpha * mul)
            love.graphics.draw(icon, currentX, iconY)
            if sh then love.graphics.setShader() end
            
            -- Add prism foil overlay on top
            -- Prefer runtime-safe tooltip config alias; fall back to item path if present
            local cfg = (self.ui and self.ui.tooltipCfg and self.ui.tooltipCfg.iconFoil)
                      or (self.ui and self.ui.tooltip and self.ui.tooltip.iconFoil)
                      or (self.ui and self.ui.battle and (self.ui.battle.jackpotFoil or self.ui.battle.jackpotRainbow))
                      or {}
            local alpha = (cfg.alpha ~= nil) and cfg.alpha or 0.32
            if alpha > 0 then
              local shf = getPrismFoilShader()
              love.graphics.setShader(shf)
              local ang = ((cfg.angleDeg or 20) * math.pi / 180)
              local dirx, diry = math.cos(ang), math.sin(ang)
              shf:send('u_time', love.timer.getTime() % 10000)
              -- Multiply by tooltip fade so overlay fades with the tooltip box
              shf:send('u_alpha', alpha * (baseAlpha * mul))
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
              -- Stronger color for small icons
              shf:send('u_colorGain', (cfg.colorGain or 1.85))
              shf:send('u_saturation', (cfg.saturation or 1.50))
              shf:send('u_mixBP', (cfg.mixBP or 0.32))
              love.graphics.setColor(1,1,1,1)
              -- Use normal alpha blending so foil colors replace part of the white base
              -- (additive on top of white would saturate to white and look invisible)
              local oldBlend = love.graphics.getBlendMode()
              love.graphics.setBlendMode('alpha', 'alphamultiply')
              love.graphics.draw(icon, currentX, iconY)
              love.graphics.setBlendMode(oldBlend)
              love.graphics.setShader()
            end
          else
            -- Normal icon: white shader only
            local sh = getIconWhiteShader()
            if sh then love.graphics.setShader(sh) end
            local ic = ln.iconColor or {1,1,1,1}
            love.graphics.setColor(ic[1] or 1, ic[2] or 1, ic[3] or 1, (ic[4] or 1) * baseAlpha * mul)
            love.graphics.draw(icon, currentX, iconY)
            if sh then love.graphics.setShader() end
          end
          currentX = currentX + iconAdvance  -- Move right past icon
        end
      end
      
      if ln.label or ln.labelIcon then
        local lx = drawTooltipStatLabel(self, assets, ln, currentX, drawY, lnScale, font, baseAlpha, mul)
        if ln.parts then
          -- draw cur (white), then arrow, nxt (colored), then delta (colored)
          local curStr = ln.parts.cur or ''
          local nxtStr = ln.parts.nxt or ''
          local deltaStr = ln.parts.delta or ''
          local nxtCol = ln.parts.nxtColor or COLORS.value
          local dCol = ln.parts.deltaColor or nxtCol
          local curCol = ln.parts.curColor or COLORS.value
          -- cur
          love.graphics.setColor(curCol[1], curCol[2], curCol[3], (curCol[4] or 1) * baseAlpha * mul)
          love.graphics.print(curStr, floori(lx), drawY, 0, lnScale, lnScale)
          local cx = lx + measureWidth(font, curStr, lnScale)
          -- arrow separator " → "
          local sep = ' → '
          love.graphics.print(sep, floori(cx), drawY, 0, lnScale, lnScale)
          cx = cx + measureWidth(font, sep, lnScale)
          -- next colored
          love.graphics.setColor(nxtCol[1], nxtCol[2], nxtCol[3], (nxtCol[4] or 1) * baseAlpha * mul)
          love.graphics.print(nxtStr, floori(cx), drawY, 0, lnScale, lnScale)
          cx = cx + measureWidth(font, nxtStr, lnScale)
          -- spacing + delta colored
          local sp = '  '
          love.graphics.setColor(COLORS.value[1], COLORS.value[2], COLORS.value[3], (COLORS.value[4] or 1) * baseAlpha * mul)
          love.graphics.print(sp, floori(cx), drawY, 0, lnScale, lnScale)
          cx = cx + measureWidth(font, sp, lnScale)
          love.graphics.setColor(dCol[1], dCol[2], dCol[3], (dCol[4] or 1) * baseAlpha * mul)
          love.graphics.print(deltaStr, floori(cx), drawY, 0, lnScale, lnScale)
        else
          local vcol = ln.valueColor or COLORS.value
          love.graphics.setColor(vcol[1], vcol[2], vcol[3], (vcol[4] or 1) * baseAlpha * mul)
          love.graphics.print(ln.value, floori(lx), drawY, 0, lnScale, lnScale)
        end
      else
        -- Prism/Jackpot: check if we should apply foil
        local applyFoilText =
          (ln and ln.isTitle and (
            ln.iconFoil
            or (info and info.jackpot5th)
          ))

        if applyFoilText and ln.value and ln.value ~= '' then
          -- Draw text with prism color directly (no stencil, no canvas)
          local cfg = (self.ui and self.ui.tooltipCfg and self.ui.tooltipCfg.iconFoil)
                    or (self.ui and self.ui.tooltip and self.ui.tooltip.iconFoil)
                    or (self.ui and self.ui.battle and (self.ui.battle.jackpotFoil or self.ui.battle.jackpotRainbow))
                    or {}
          local cycleSec = (cfg.cycleSec or 4.0)
          local t = love.timer.getTime()
          local phase = (t / cycleSec) * 2 * math.pi
          
          -- Animated prism color (blue-purple-pink like the icon effect)
          local pr = 0.60 + 0.40 * math.sin(phase + 0.0)
          local pg = 0.45 + 0.30 * math.sin(phase + 2.1)
          local pb = 0.80 + 0.20 * math.sin(phase + 4.2)
          
          love.graphics.setColor(pr, pg, pb, baseAlpha * mul)
          love.graphics.print(ln.value, currentX, drawY, 0, lnScale, lnScale)
        else
          -- Normal text drawing
          local titleColor = (ln.isTitle and ln.titleColor) or (ln.isTitle and COLORS.value or COLORS.label)
          love.graphics.setColor(titleColor[1], titleColor[2], titleColor[3], (titleColor[4] or 1) * baseAlpha * mul)
          love.graphics.print(ln.value, currentX, drawY, 0, lnScale, lnScale)
        end
        if ln.predNote then
          -- small purple hexagon to denote prediction
          local textW = measureWidth(font, ln.value, lnScale)
          local hx = currentX + textW + 6
          local hy = drawY + math.floor((measureHeight(font, lnScale)) / 2)
          local r = 3
          local pts = {}
          for i=0,5 do
            local ang = math.rad(60 * i)
            table.insert(pts, hx + r * math.cos(ang))
            table.insert(pts, hy + r * math.sin(ang))
          end
          love.graphics.setColor(0.7, 0.4, 1.0, baseAlpha * mul)
          love.graphics.polygon('fill', pts)
          love.graphics.setColor(1,1,1,1)
        end
      end
      -- Use titleSpacing after title line, regular lineSpacing for others
      local spacing = (ln.isTitle and titleSpacing) or lineSpacing
      cy = cy + measureHeight(font, lnScale) + spacing
      cy = floori(cy)
      end
    end

    -- Stars: slots based on grade, filled = current rank (pixel-crisp)
    if not (info and info.isShadowMinion) then
      local maxStars = 3
      if info and info.grade == 'normal' then maxStars = 3
      elseif info and info.grade == 'advanced' then maxStars = 3
      elseif info and info.grade == 'rare' then maxStars = 3
      elseif info and info.grade == 'legendary' then maxStars = 3
      elseif info and info.grade == 'prism' then maxStars = 3
      elseif info then
        local evo = (Const and Const.evolution) or {}
        local m = evo.maxRankByGrade or {}
        maxStars = m[info.grade or 'normal'] or 3
      end

      local rNow = tonumber((info and info.rank) or 1) or 1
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

      local starPx = layout.starPx or 7
      local scale = math.max(1, math.floor((layout.starsScale or 1) + 0.5))
      local gap = 2 * scale
      local starW = starPx * scale
      local totalW = maxStars * starW + (maxStars - 1) * gap
      local sx0 = math.floor(x + (lw - totalW) / 2 + 0.5)
      local sy0 = math.floor(cy + (layout.starsGapY or 3) + 0.5)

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

      local a = baseAlpha * mul
      for i = 1, maxStars do
        local x = sx0 + (i - 1) * (starW + gap)
        drawPixelStar(x, sy0, (i <= rNow), a)
      end
      love.graphics.setColor(1,1,1,1)
    end

    love.graphics.setColor(1,1,1,1)
  end

  if self.crossPrevLayout then
    -- previous fades out
    drawOne(self.crossPrevLayout, self.crossPrevInfo, (1 - k))
    -- current fades in
    drawOne(L, self.cache and self.cache.info, k)
  else
    drawOne(L, self.cache and self.cache.info, 1)
  end
end

  local function drawAbsorbTooltip(self, stats, anchor)
    if not stats then return end
    local font = self.ui.font
    if font then love.graphics.setFont(font) end
    
    local function fmt(v)
      if v == math.floor(v) then
        return string.format("+%d%%", v)
      else
        return string.format("+%.1f%%", v)
      end
    end

    -- Order: HP, ATK, ASPD
    local lines = {
      { labelIcon = 'hp', value = fmt(stats.hp) },
      { labelIcon = 'atk', value = fmt(stats.atk) },
      { labelIcon = 'aspd', value = fmt(stats.aspd) },
    }

    local assets = self.battlefield and self.battlefield.assets
    local pad = 6
    local lineSpacing = 4
    local layoutFont = (type(rawget(_G, 'getChineseLatinFallbackFont')) == 'function' and _G.getChineseLatinFallbackFont(font)) or font
    local fh = (layoutFont and layoutFont:getHeight()) or (font and font:getHeight()) or 12
    local statScale = 1
    
    -- Calculate alignment
    local maxLabelW = 0
    local maxValueW = 0
    local gap = 8

    for _, l in ipairs(lines) do
      local lw = statLabelAdvanceForLine(assets, l, font, statScale)
      local vw = (font and font:getWidth(l.value)) or 0
      if lw > maxLabelW then maxLabelW = lw end
      if vw > maxValueW then maxValueW = vw end
    end

    local contentW = maxLabelW + gap + maxValueW
    local contentH = (#lines * fh) + ((#lines - 1) * lineSpacing)
    
    local boxW = contentW + pad * 2
    local boxH = contentH + pad * 2

    -- Position above the anchor
    local margin = 6
    local x = anchor.x
    local y = anchor.y - boxH - margin

    -- Ensure tooltip stays on screen
    local W, H = self.ui.virtual.W, self.ui.virtual.H
    if x + boxW > W then x = W - boxW end
    if x < 0 then x = 0 end
    
    -- If top overflow, flip to bottom
    if y < 0 then
      y = anchor.y + anchor.h + margin
    end
    -- If bottom overflow (after flip), clamp to bottom
    if y + boxH > H then y = H - boxH end
    
    x, y = math.floor(x), math.floor(y)

    -- Draw Box
    local fc = { COLORS.boxFill[1], COLORS.boxFill[2], COLORS.boxFill[3], 0.95 }
    drawPixelRoundedBox(self, x, y, boxW, boxH, fc, nil)

    -- Draw Text
    -- Shift text up by 1px to visually balance top/bottom padding
    local ty = y + pad - 1
    for _, l in ipairs(lines) do
      local lx = drawTooltipStatLabel(self, assets, l, x + pad, ty, statScale, font, 1, 1)
      love.graphics.setColor(0.6, 1.0, 0.6, 1)
      love.graphics.print(l.value, lx, ty)
      ty = ty + fh + lineSpacing
    end
    love.graphics.setColor(1, 1, 1, 1)
  end

  local function drawImprintSlotTooltip(self, imprint, anchor)
    if not imprint then return end
    local font = self.ui.font
    local assets = self.battlefield and self.battlefield.assets
    if font then love.graphics.setFont(font) end

    local function nowSec()
      if love and love.timer and love.timer.getTime then
        return love.timer.getTime()
      end
      return os.clock()
    end

    local function clamp01(x)
      if x < 0 then return 0 end
      if x > 1 then return 1 end
      return x
    end

    local function easeOutCubic(t)
      t = clamp01(t)
      local inv = 1 - t
      return 1 - inv * inv * inv
    end

    -- Smooth appearance animation.
    -- Restart when (a) hovering a different slot/imprint, OR
    -- (b) tooltip reappears after not being drawn for a short moment (unhover -> hover).
    local key = tostring(anchor and anchor.index or '') .. '|' .. tostring(imprint.id or imprint.name or '')
    local tNow = nowSec()
    self._imprintSlotTipAnim = self._imprintSlotTipAnim or {}
    local lastDraw = self._imprintSlotTipAnim.lastDraw
    local wasHidden = (not lastDraw) or ((tNow - lastDraw) > 0.08)
    if self._imprintSlotTipAnim.key ~= key or wasHidden then
      self._imprintSlotTipAnim.key = key
      self._imprintSlotTipAnim.t0 = tNow
    end
    self._imprintSlotTipAnim.lastDraw = tNow
    local dur = 0.14
    local p = (tNow - (self._imprintSlotTipAnim.t0 or tNow)) / dur
    local aIn = easeOutCubic(p)
    
    local desc = imprint.desc or ""
    local level = imprint.level or 1
    local name = imprint.name or ""
    
    if anchor.previewUpgrade then
      local nxtLv = level + 1
      local def = (Const and Const.imprint and Const.imprint.definitions) and Const.imprint.definitions[imprint.id]
      if def and def.levels and def.levels[nxtLv] then
        desc = def.levels[nxtLv].desc or def.desc or desc
        level = nxtLv
      end
    end

    desc = lang.getImprintDesc(imprint.id, level, desc, _G.currentGameLang or 'ko')

    local pad = 5
    local padTop = pad
    local padBottom = pad + 1
    local layoutFont = (type(rawget(_G, 'getChineseLatinFallbackFont')) == 'function' and _G.getChineseLatinFallbackFont(font)) or font
    local fh = (layoutFont and layoutFont:getHeight()) or (font and font:getHeight()) or 12
    local lineSpacing = 5
    
    local tipId = tostring(imprint.id or '')
    local isRandomOptionTip = (tipId:sub(1, 13) == 'randomOption_')
    local isClassSkillTip = (tipId:sub(1, 11) == 'classSkill_')

    -- Width is fixed to the anchor's width (trimmed sprite width)
    -- Subtract 2px to ensure it fits perfectly within the visual bounds of the slot
    local boxW = math.floor(anchor.w) - 2
    local limitW = boxW

    local function sanitizeUtf8(str)
      str = tostring(str or '')
      if str == '' then return '' end

      local out = {}
      local i, n = 1, #str
      while i <= n do
        local b1 = str:byte(i)
        if not b1 then break end

        if b1 < 0x80 then
          out[#out + 1] = string.char(b1)
          i = i + 1
        elseif b1 >= 0xC2 and b1 <= 0xDF then
          local b2 = str:byte(i + 1)
          if b2 and b2 >= 0x80 and b2 <= 0xBF then
            out[#out + 1] = str:sub(i, i + 1)
            i = i + 2
          else
            out[#out + 1] = '?'
            i = i + 1
          end
        elseif b1 >= 0xE0 and b1 <= 0xEF then
          local b2 = str:byte(i + 1)
          local b3 = str:byte(i + 2)
          local ok = b2 and b3 and (b2 >= 0x80 and b2 <= 0xBF) and (b3 >= 0x80 and b3 <= 0xBF)
          if ok then
            -- Avoid overlongs and surrogate range.
            if b1 == 0xE0 and b2 < 0xA0 then ok = false end
            if b1 == 0xED and b2 > 0x9F then ok = false end
          end
          if ok then
            out[#out + 1] = str:sub(i, i + 2)
            i = i + 3
          else
            out[#out + 1] = '?'
            i = i + 1
          end
        elseif b1 >= 0xF0 and b1 <= 0xF4 then
          local b2 = str:byte(i + 1)
          local b3 = str:byte(i + 2)
          local b4 = str:byte(i + 3)
          local ok = b2 and b3 and b4
            and (b2 >= 0x80 and b2 <= 0xBF)
            and (b3 >= 0x80 and b3 <= 0xBF)
            and (b4 >= 0x80 and b4 <= 0xBF)
          if ok then
            -- Avoid overlongs and > U+10FFFF.
            if b1 == 0xF0 and b2 < 0x90 then ok = false end
            if b1 == 0xF4 and b2 > 0x8F then ok = false end
          end
          if ok then
            out[#out + 1] = str:sub(i, i + 3)
            i = i + 4
          else
            out[#out + 1] = '?'
            i = i + 1
          end
        else
          out[#out + 1] = '?'
          i = i + 1
        end
      end

      return table.concat(out)
    end

    local function safeWidth(f, s)
      local mixedMeasure = rawget(_G, 'measureChineseMixedTextWidth')
      if type(mixedMeasure) == 'function' then
        local okMixed, mixedW = pcall(mixedMeasure, s, f)
        if okMixed and type(mixedW) == 'number' then return mixedW end
      end
      local ok, w = pcall(f.getWidth, f, s)
      if ok and type(w) == 'number' then return w end
      -- As a fallback, re-sanitize and retry once.
      local ss = sanitizeUtf8(s)
      local ok2, w2 = pcall(f.getWidth, f, ss)
      if ok2 and type(w2) == 'number' then return w2 end
      return 0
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

    local function mixedChunkKey(ch)
      if type(ch) ~= 'string' or ch == '' then return nil end
      if #ch ~= 1 or ch:byte() > 127 then return 'nonAscii' end
      if ch:match('%s') then return 'space' end
      if ch:match('%a') then return 'letter' end
      if ch:match('%d') or ch == '+' or ch == '-' or ch == '%' then return 'number' end
      return 'punct'
    end

    local function mixedBoundaryGap(prevKey, nextKey, prevChar)
      if (_G.currentGameLang or 'ko') ~= 'zh' then return 0 end
      if not prevKey or not nextKey or nextKey == 'space' then return 0 end
      local prevAscii = prevKey ~= 'nonAscii'
      local nextAscii = nextKey ~= 'nonAscii'
      if prevAscii ~= nextAscii then return 2 end
      if prevChar == '%' then return 2 end
      return 0
    end

    local INLINE_STAT_ICON_TRIM = {
      hp = { l = 1, r = 1 },
      atk = { l = 1, r = 1 },
      aspd = { l = 2, r = 1 },
      dist = { l = 1, r = 1 },
      spd = { l = 1, r = 0 },
      essence = { l = 2, r = 2 },
      gold = { l = 1, r = 1 },
    }

    local function inlineStatIcon(token)
      local key = tostring(token or ''):match('^%{([%w_]+)%.png%}$')
      if not key then return nil end
      return getTooltipStatIcon(assets, key), key
    end

    local function inlineStatIconAdvance(icon, key)
      if not icon then return 0 end
      local trim = INLINE_STAT_ICON_TRIM[key] or { l = 0, r = 0 }
      return math.max(1, icon:getWidth() - (trim.l or 0) - (trim.r or 0)) + 1
    end

    local function displayWidth(f, s)
      local text = tostring(s or '')
      local width = 0
      local lastPos = 1
      for startPos, token, endPos in text:gmatch('()(%{[%w_]+%.png%})()') do
        if startPos > lastPos then
          width = width + safeWidth(f, text:sub(lastPos, startPos - 1))
        end
        local icon, key = inlineStatIcon(token)
        width = width + (icon and inlineStatIconAdvance(icon, key) or safeWidth(f, token))
        lastPos = endPos
      end
      if lastPos <= #text then
        width = width + safeWidth(f, text:sub(lastPos))
      end
      return width
    end

    local function wrapCharsToWidth(f, para, maxW, pushLine)
      local line = ''
      local u8 = rawget(_G, 'utf8')
      if not (type(u8) == 'table' and u8.codes and u8.char) then
        local ok, m = pcall(require, 'utf8')
        if ok and type(m) == 'table' then u8 = m end
      end
      local hasUtf8 = (type(u8) == 'table' and u8.codes and u8.char)
      if hasUtf8 then
        for _, code in u8.codes(para) do
          local ch = u8.char(code)
          if line == '' and ch:match('%s') then
            -- skip leading whitespace on a new line
          else
            local cand = line .. ch
            if displayWidth(f, cand) <= maxW then
              line = cand
            else
              if line ~= '' then
                pushLine(line)
                line = ch:match('%s') and '' or ch
              else
                pushLine(ch)
                line = ''
              end
            end
          end
        end
      else
        for i = 1, #para do
          local ch = para:sub(i, i)
          local cand = line .. ch
          if displayWidth(f, cand) <= maxW then
            line = cand
          else
            if line ~= '' then
              pushLine(line)
              line = ch
            else
              pushLine(ch)
              line = ''
            end
          end
        end
      end
      if line ~= '' then pushLine(line) end
    end

    local function wrapUtf8ToWidth(f, text, maxW)
      local out = {}
      if not f or maxW <= 0 then
        table.insert(out, tostring(text or ''))
        return out
      end

      local s = sanitizeUtf8(text)
      if s == '' then
        table.insert(out, '')
        return out
      end

      -- Respect explicit newlines first.
      local paragraphs = {}
      for p in (s .. '\n'):gmatch('(.-)\n') do
        table.insert(paragraphs, p)
      end
      if #paragraphs == 0 then paragraphs = { s } end

      local function pushLine(line)
        -- Trim trailing spaces so width is tight.
        line = (line or ''):gsub('%s+$', '')
        table.insert(out, line)
      end

      for pi = 1, #paragraphs do
        local para = sanitizeUtf8(paragraphs[pi] or '')
        if para == '' then
          pushLine('')
        elseif displayWidth(f, para) <= maxW then
          pushLine(para)
        else
          -- Prefer word/space wrapping when possible (more natural).
          if para:find('%s') then
            local line = ''
            local words = {}
            for word in para:gmatch('%S+') do
              table.insert(words, word)
            end

            local function isInlineIconWord(word)
              return tostring(word or ''):match('^%{[%w_]+%.png%}$') ~= nil
            end

            local function isStatValueWord(word)
              local w = tostring(word or '')
              return w:match('^[%+%-]?%d') ~= nil or w:match('^%d+%+$') ~= nil
            end

            local function shouldGlueLabelValue(a, b, c)
              if not (a and b and c and isStatValueWord(c)) then return false end
              local phrase = tostring(a) .. ' ' .. tostring(b)
              return phrase == '받는 피해'
                  or phrase == 'Damage Taken'
                  or phrase == 'First attack'
                  or phrase == 'Last enemy'
                  or phrase == 'per fallen'
                  or phrase == 'wave end'
            end

            local i = 1
            while i <= #words do
              local word = words[i]
              local nextWord = words[i + 1]
              local thirdWord = words[i + 2]
              if shouldGlueLabelValue(word, nextWord, thirdWord) then
                word = word .. ' ' .. nextWord .. ' ' .. thirdWord
                i = i + 2
              elseif nextWord and ((isInlineIconWord(word) and isStatValueWord(nextWord)) or
                    (isStatValueWord(word) and isInlineIconWord(nextWord))) then
                word = word .. ' ' .. nextWord
                i = i + 1
              end

              if line == '' then
                if displayWidth(f, word) <= maxW then
                  line = word
                else
                  wrapCharsToWidth(f, word, maxW, pushLine)
                  line = ''
                end
              else
                local cand = line .. ' ' .. word
                if displayWidth(f, cand) <= maxW then
                  line = cand
                else
                  pushLine(line)
                  if displayWidth(f, word) <= maxW then
                    line = word
                  else
                    wrapCharsToWidth(f, word, maxW, pushLine)
                    line = ''
                  end
                end
              end
              i = i + 1
            end
            if line ~= '' then pushLine(line) end
          else
            -- No spaces: character-based wrap (Korean/CJK/no-spaces).
            wrapCharsToWidth(f, para, maxW, pushLine)
          end
        end
      end

      -- Remove trailing empty lines to avoid extra bottom padding.
      for i = 1, #out - 1 do
        local line = out[i] or ''
        local nextLine = out[i + 1] or ''
        local icon = line:match('(%{[%w_]+%.png%})%s*$')
        if icon and nextLine:match('^[%+%-]?%d') then
          out[i] = line:gsub('%s*%{[%w_]+%.png%}%s*$', '')
          out[i + 1] = icon .. ' ' .. nextLine:gsub('^%s+', '')
        end
      end

      -- Remove trailing empty lines to avoid extra bottom padding.
      while #out > 1 and out[#out] == '' do
        table.remove(out)
      end

      if #out == 0 then table.insert(out, '') end
      return out
    end

    desc = sanitizeUtf8(desc)

    -- Random option tooltip: make width dynamic (shrink-to-fit up to a max width)
    -- so short text doesn't leave excessive whitespace.
    if isRandomOptionTip or isClassSkillTip then
      local maxW
      if isClassSkillTip then
        maxW = tonumber((self.ui and self.ui.classCard and self.ui.classCard.classSkillTooltipWidth)) or 160
      else
        maxW = tonumber((self.ui and self.ui.classCard and self.ui.classCard.randomOptionTooltipWidth)) or 120
      end
      maxW = math.max(40, math.floor(maxW))

      -- Measure the longest explicit line (before wrapping) to pick a tighter width.
      local maxLineW = 0
      for p in (desc .. '\n'):gmatch('(.-)\n') do
        local w = displayWidth(font, p)
        if w > maxLineW then maxLineW = w end
      end

      -- Desired width includes padding and a tiny safety margin.
      local desired = math.ceil(maxLineW + pad * 2 + 2)
      if desired < 40 then desired = 40 end
      if desired > maxW then desired = maxW end

      boxW = desired
      limitW = boxW
    end

    local lines = wrapUtf8ToWidth(font, desc, limitW - pad * 2)
    
    local contentH = (#lines * fh) + (math.max(0, #lines - 1) * lineSpacing)
    local cdV = imprint.cooldown and tonumber(imprint.cooldown)
    local cdExtraH = cdV and (2 * lineSpacing + 1 + fh) or 0
    local hasNameSep = (isClassSkillTip or isRandomOptionTip) and #lines >= 2
    local nameSepExtraH = hasNameSep and (lineSpacing + 1) or 0
    local boxH = math.ceil(contentH + padTop + padBottom + 2 + cdExtraH + nameSepExtraH)
    
    local margin = 4
    local liftY = 8
    -- Fine-tuned alignment: +2px for expanded slots, +1px for unscaled upgrade previews.
    local x = anchor.x + (anchor.previewUpgrade and 1 or 2)
    local y = anchor.y + anchor.h + margin

    local roConfigY = 0

    if isRandomOptionTip or isClassSkillTip then
      x = anchor.x + (anchor.w / 2) - (boxW / 2)
      if isRandomOptionTip and anchor and anchor.source == 'imprint' then
        roConfigY = tonumber(self.ui and self.ui.imprintPanel and self.ui.imprintPanel.randomOption
          and self.ui.imprintPanel.randomOption.tooltipOffsetY) or 0
      elseif isRandomOptionTip then
        roConfigY = tonumber(self.ui and self.ui.classCard and self.ui.classCard.randomOptionTooltipOffsetY) or 0
      elseif anchor and anchor.source == 'imprintSkill' then
        roConfigY = tonumber(self.ui and self.ui.imprintPanel and self.ui.imprintPanel.skillFrame
          and self.ui.imprintPanel.skillFrame.tooltipOffsetY) or 0
      else
        roConfigY = tonumber(self.ui and self.ui.classCard and self.ui.classCard.classSkillTooltipOffsetY) or 0
      end
    end
    
    -- Ensure on screen
    local W, H = self.ui.virtual.W, self.ui.virtual.H
    if x + boxW > W then x = W - boxW end
    if x < 0 then x = 0 end
    if y + boxH > H then
      -- If no space below, show above
      y = anchor.y - boxH - margin
    end
    -- Lift the final tooltip placement slightly upward.
    y = y - liftY

    -- Apply random-option-specific tuning AFTER flip/lift so it always takes effect.
    if (isRandomOptionTip or isClassSkillTip) and roConfigY ~= 0 then
      y = y + roConfigY
    end

    -- Clamp again after applying offsets.
    if y + boxH > H then y = H - boxH end
    if y < 0 then y = 0 end
    
    x, y = math.floor(x), math.floor(y)

    -- Apply a subtle pop-in: fade + tiny upward drift.
    local appearDriftY = math.floor(6 * (1 - aIn) + 0.5)
    y = y + appearDriftY
    
    -- Draw Box
    local fc = { COLORS.boxFill[1], COLORS.boxFill[2], COLORS.boxFill[3], 0.95 * aIn }
    drawPixelRoundedBox(self, x, y, boxW, boxH, fc, fc)
    
    -- Draw Desc with highlighted numbers and %
    local numColor = { 0.6, 1.0, 0.6, 1 * aIn } -- Greenish for numbers
    local textColor = { 0.9, 0.9, 0.9, 1 * aIn }

    local function safePrint(str, px, py)
      local s = tostring(str or '')
      local ok = pcall(love.graphics.print, s, px, py)
      if ok then return true end
      s = sanitizeUtf8(s)
      return pcall(love.graphics.print, s, px, py)
    end
    
    local isRandomOptionTip = (tostring(imprint.id or ''):sub(1, 13) == 'randomOption_')
    for i, line in ipairs(lines) do
      local lx = x + pad
      local sepShift = (hasNameSep and i >= 2) and nameSepExtraH or 0
      local ly = y + padTop + (i-1)*(fh + lineSpacing) + sepShift

      local baseTextColor = textColor
      if (isRandomOptionTip or isClassSkillTip) and i == 1 then
        -- Match imprint slot name color used in imprint panel
        baseTextColor = { 1, 0.9, 0.5, 1 * aIn }
      end
      
      local function drawTextWithNumbers(text)
        local lastDrawKey = nil
        local lastDrawChar = nil
        local function printChunk(chunk, color)
          chunk = tostring(chunk or '')
          if chunk == '' then return end
          lx = lx + mixedBoundaryGap(lastDrawKey, mixedChunkKey(firstUtf8Char(chunk)), lastDrawChar)
          love.graphics.setColor(color)
          safePrint(chunk, lx, ly)
          lx = lx + safeWidth(font, chunk)
          lastDrawChar = lastUtf8Char(chunk) or lastDrawChar
          lastDrawKey = mixedChunkKey(lastDrawChar) or lastDrawKey
        end
        local lastPos = 1
        for startPos, endPos in text:gmatch("()[%d%.%%]+()") do
          if startPos > lastPos then
            local part = text:sub(lastPos, startPos - 1)
            printChunk(part, baseTextColor)
          end
          local numPart = text:sub(startPos, endPos - 1)
          printChunk(numPart, numColor)
          lastPos = endPos
        end
        if lastPos <= #text then
          local part = text:sub(lastPos)
          printChunk(part, baseTextColor)
        end
      end

      local lastPos = 1
      for startPos, token, endPos in line:gmatch('()(%{[%w_]+%.png%})()') do
        if startPos > lastPos then
          drawTextWithNumbers(line:sub(lastPos, startPos - 1))
        end
        local icon, key = inlineStatIcon(token)
        if icon then
          local trim = INLINE_STAT_ICON_TRIM[key] or { l = 0, r = 0 }
          local iconY = math.floor(ly + (fh - icon:getHeight()) * 0.5 + 0.5) + 1
          love.graphics.setColor(1, 1, 1, aIn)
          love.graphics.draw(icon, lx - (trim.l or 0), iconY)
          lx = lx + inlineStatIconAdvance(icon, key)
        else
          drawTextWithNumbers(token)
        end
        lastPos = endPos
      end
      if lastPos <= #line then
        drawTextWithNumbers(line:sub(lastPos))
      end
    end
    love.graphics.setColor(1, 1, 1, 1)

    -- Draw name/desc separator for class skill tooltips
    if hasNameSep then
      local nameSepY = y + padTop + fh + lineSpacing + 1
      love.graphics.setColor(0.35, 0.35, 0.35, 0.8 * aIn)
      love.graphics.rectangle('fill', x + pad, nameSepY, boxW - pad * 2, 1)
    end

    -- Draw cooldown section with separator and distinct color
    local localizedCooldownDrawn = false
    if cdV then
      local sepY = y + padTop + contentH + nameSepExtraH + lineSpacing + 1
      local cdY = sepY + lineSpacing
      love.graphics.setColor(0.35, 0.35, 0.35, 0.8 * aIn)
      love.graphics.rectangle('fill', x + pad, sepY, boxW - pad * 2, 1)

      local currentLang = _G.currentGameLang or 'ko'
      local cdText = lang.getText('cooldown_fmt', currentLang)
      if type(cdText) ~= 'string' or cdText == '' or cdText == 'cooldown_fmt' then
        cdText = '쿨타임 %d초'
      end
      local cdNum = tostring(cdV)
      local cdPrefix, cdSuffix = cdText:match('^(.-)%%d(.*)$')
      if not cdPrefix then
        cdPrefix, cdSuffix = '', cdText
      end

      local lx2 = x + pad
      love.graphics.setColor(0.55, 0.55, 0.55, 1 * aIn)
      safePrint(cdPrefix, lx2, cdY)
      lx2 = lx2 + safeWidth(font, cdPrefix)
      love.graphics.setColor(0.35, 0.85, 1.0, 1 * aIn)
      safePrint(cdNum, lx2, cdY)
      lx2 = lx2 + safeWidth(font, cdNum)
      love.graphics.setColor(0.55, 0.55, 0.55, 1 * aIn)
      safePrint(cdSuffix, lx2, cdY)
      love.graphics.setColor(1, 1, 1, 1)
      localizedCooldownDrawn = true
    end
    if cdV and not localizedCooldownDrawn then
      local sepY = y + padTop + contentH + nameSepExtraH + lineSpacing + 1
      local cdY = sepY + lineSpacing
      -- Thin separator line
      love.graphics.setColor(0.35, 0.35, 0.35, 0.8 * aIn)
      love.graphics.rectangle('fill', x + pad, sepY, boxW - pad * 2, 1)
      local isEn = (_G.currentGameLang or 'ko') == 'en'
      local lx2 = x + pad
      local cdLbl  = isEn and 'Cooldown ' or '쿨타임 '
      local cdNum  = tostring(cdV)
      local cdUnit = isEn and 's' or '초'
      love.graphics.setColor(0.55, 0.55, 0.55, 1 * aIn)   -- muted gray label
      safePrint(cdLbl, lx2, cdY)
      lx2 = lx2 + safeWidth(font, cdLbl)
      love.graphics.setColor(0.35, 0.85, 1.0, 1 * aIn)  -- bright sky blue number
      safePrint(cdNum, lx2, cdY)
      lx2 = lx2 + safeWidth(font, cdNum)
      love.graphics.setColor(0.55, 0.55, 0.55, 1 * aIn)
      safePrint(cdUnit, lx2, cdY)
      love.graphics.setColor(1, 1, 1, 1)
    end
  end

  local function drawRandomOptionTooltip(self, opt, anchor, sym)
    if not opt or not anchor then return end
    local _rcgl = _G.currentGameLang or 'ko'
    local desc = lang.getRandomOptionEffect(opt.id, opt.effect or opt.desc or '', _rcgl)

    -- Class-specific filtering for Option 17 (Terrain Adaptation)
    if opt.id == "17" and sym then
      local valStr = (opt.variant and opt.variant.value) or "+15%"
      if sym == 'A' or sym == 'M' then
        desc = lang.getText('range_label', _rcgl) .. ' ' .. valStr
      elseif sym == 'W' or sym == 'S' or sym == 'H' or sym == 'D' then
        desc = lang.getText('move_speed_label', _rcgl) .. ' ' .. valStr
      end
    end

    if opt.variant then
      local function applyVariant(s, val)
        if not val then return s end
        local v = tostring(val)
        if not v:find("%%") and s:find("%%") then
          v = v .. "%"
        end
        if s == '' then return v end
        -- Updated regex to support floating point numbers (e.g., 0.4~0.8%)
        -- Now also supports optional percent sign
        local replaced = s:gsub("([%+%-]?%d*%.?%d+)%s*~%s*%d*%.?%d+%%?", function() return v end, 1)
        if replaced == s then
          replaced = s:gsub("%d*%.?%d+%s*~%s*%d*%.?%d+%%?", function() return v end, 1)
        end
        return replaced
      end

      desc = applyVariant(desc, opt.variant.value)
      if opt.variant.dmgTaken then
        desc = applyVariant(desc, opt.variant.dmgTaken)
      end
    end
    local title = lang.getImprintName(opt.id, opt.name or 'Random Option', _rcgl)
    if desc == '' then
      desc = title
    else
      desc = title .. "\n" .. desc
    end
    local fake = {
      id = 'randomOption_' .. tostring(opt.id or opt.name or ''),
      name = title,
      desc = desc,
      level = 1,
    }
    local a = {
      x = anchor.x,
      y = anchor.y,
      w = anchor.w,
      h = anchor.h,
      index = anchor.index,
      source = anchor.source,
      previewUpgrade = false,
    }
    drawImprintSlotTooltip(self, fake, a)
  end

  local function drawClassSkillTooltip(self, skill, anchor)
    if not skill or not anchor then return end
    local currentLang = _G.currentGameLang or 'ko'
    local title = tostring(lang.getSkillName(skill.id, skill.name, currentLang) or '')
    local desc = tostring(lang.getSkillDesc(skill.id, skill.desc, currentLang) or '')
    if title == '' and desc == '' then return end
    if title == '' then
      title = lang.getText('skill_label', currentLang)
    end

    local cooldown = skill.cooldown and tonumber(skill.cooldown)

    local fake = {
      id = 'classSkill_' .. title,
      name = title,
      desc = (desc == '') and title or (title .. '\n' .. desc),
      level = 1,
      cooldown = cooldown,
    }
    local a = {
      x = anchor.x,
      y = anchor.y,
      w = anchor.w,
      h = anchor.h,
      index = anchor.index,
      source = anchor.source or 'classSkill',
      previewUpgrade = false,
    }
    drawImprintSlotTooltip(self, fake, a)
  end

  function t:draw(battlefield)
    local dmx, dmy = self.mouseX, self.mouseY
    local ui = self.ui or (battlefield and battlefield.ui) or _G.ui
    if ui and ui.pauseOverlayState and ui.pauseOverlayState.active then
      dmx, dmy = -9999, -9999
    end

    -- Combat Result (Game Over) screen: show best unit's imprint panel
    if battlefield and battlefield.gameOver then
      local ui = self.ui or (battlefield and battlefield.ui) or _G.ui
      if ui then
        local bestUnit = nil
        local maxPWR = -1
        -- Power module is already required at the top of the file as 'Power'
        for _, u in ipairs(battlefield.rosterUnits or {}) do
          local stats = u.stats or {}
          local hp = stats.hp or 0
          local atk = stats.atk or 0
          local aspd = stats.aspd or 0
          local pwr = (Power and Power.powerSimple) and Power.powerSimple(hp, atk, aspd) or (hp * atk * aspd)
          if pwr > maxPWR then
            maxPWR = pwr
            bestUnit = u
          end
        end

        if bestUnit and Imprint and Imprint.draw then
          -- Open the existing imprint panel on the left
          Imprint.draw(ui, bestUnit, { active = true, mx = dmx, my = dmy })
          
          -- Handle tooltips for imprint slots while in game over screen
          local hoveredSlot = Imprint.getHoveredSlot and Imprint.getHoveredSlot()
          if hoveredSlot and hoveredSlot.imprint then
            drawImprintSlotTooltip(self, hoveredSlot.imprint, hoveredSlot)
          elseif Imprint and Imprint._hoveredRandomOption then
            local h = Imprint._hoveredRandomOption
            drawRandomOptionTooltip(self, h.option, h.anchor, h.sym)
          elseif Imprint and Imprint._hoveredSkill then
            local h = Imprint._hoveredSkill
            drawClassSkillTooltip(self, h.skill, h.anchor)
          end

          -- Hover bonus info for Absorb LV label (i button)
          if Imprint and Imprint._hoveredAbsorbIcon then
            local h = Imprint._hoveredAbsorbIcon
            drawAbsorbTooltip(self, h.stats, h.anchor)
          end
        end
      end
      -- Draw stat tooltip when hovering best unit sprite
      if self.target and self.cache and self.cache.layout and self.state == 'VISIBLE' and self.fade > 0 then
        drawBox(self)
      end
      drawStatIconHoverTooltip(self)
      return
    end

    -- Imprint selection modal: greyout + keep the imprint panel visible + show a separate new-imprint tab above.
    if battlefield and battlefield.imprintModal and battlefield.imprintModal.active then
      local ui = self.ui or (battlefield and battlefield.ui) or _G.ui
      if ui and ui.virtual then
        local W, H = ui.virtual.W, ui.virtual.H
        -- Allow pause menu to dim further if it's open
        local overlayActive = ui.pauseOverlayState and ui.pauseOverlayState.active
        love.graphics.setColor(0, 0, 0, overlayActive and 0.45 or 0.65)
        love.graphics.rectangle('fill', 0, 0, W, H)

        local m = battlefield.imprintModal

        -- Always show a battlefield preview tab for the victim's imprint during the paused absorb modal.
        -- Uses m.pending (resolved action) or falls back to the victim's base imprint.
        do
          local impDef = m and (m.pending or (m.victim and getImprintDefFromUnit(m.victim)))
          if impDef and Imprint and Imprint.showBattlefieldPreview then
            Imprint.showBattlefieldPreview(impDef)
          end
        end

        local absorber = m and m.absorber
        if absorber and Imprint and Imprint.draw then
          Imprint.draw(ui, absorber, { active = true, modal = m, mx = dmx, my = dmy })
        end

        -- Hover bonus info for Absorb LV label
        if Imprint and Imprint._hoveredAbsorbIcon then
          local h = Imprint._hoveredAbsorbIcon
          drawAbsorbTooltip(self, h.stats, h.anchor)
        end

        -- Draw Battlefield Preview on top of everything in modal
        if Imprint and Imprint.drawBattlefieldPreview then
          -- Use a small minimum dt to ensure UI animations (fade/slide) always advance even if the game loop pauses.
          local dt = math.max(0.001, love.timer.getDelta())
          Imprint.drawBattlefieldPreview(ui, dt, true, dmx, dmy)
        end

        -- Imprint slot hover tooltip (on top of everything)
        local hoveredSlot = Imprint.getHoveredSlot and Imprint.getHoveredSlot()
        if hoveredSlot and hoveredSlot.imprint then
          drawImprintSlotTooltip(self, hoveredSlot.imprint, hoveredSlot)
        elseif Imprint and Imprint._hoveredRandomOption then
          local h = Imprint._hoveredRandomOption
          drawRandomOptionTooltip(self, h.option, h.anchor, h.sym)
        end
      end
      drawStatIconHoverTooltip(self)
      return
    end
    -- Outline is drawn inside renderer pass for perfect sync; keep fallback only if nothing drew.
    -- Additionally, always ensure the locked(selection) target has an outline.
    if not self._outlineDrawnThisFrame then
      local hintTarget = self.locked and self.target or (self.candidate or self.target)
      if isTargetValid(battlefield, hintTarget) then
        drawHint(battlefield, hintTarget)
        if self.locked and self.target and hintTarget and hintTarget.ref and (hintTarget.ref == self.target.ref) then
          self._selectedOutlineDrawnThisFrame = true
        end
      end
    end

    if self.locked and self.target and (not self._selectedOutlineDrawnThisFrame) then
      if isTargetValid(battlefield, self.target) then
        drawHint(battlefield, self.target)
        self._selectedOutlineDrawnThisFrame = true
      end
    end

    -- Draw Imprint Panel (slide-in/out) synced to tooltip fade timing
    do
      local ui = self.ui or (battlefield and battlefield.ui)
      if ui then
        local isBattle = battlefield and battlefield.mode == 'battle'
        local active
        
        if isBattle then
          -- In battle, prioritize stability to prevent flickering (units move).
          -- Use tooltip state which buffers flickering via PENDING_HIDE.
          active = ((self.locked and self.target) ~= nil) or (self.state == 'VISIBLE' or self.state == 'PENDING_HIDE')
        else
          -- In roster/placement, prioritize instant sync with info overlay (units static).
          active = ((self.locked and self.target) ~= nil) or (self.candidate ~= nil)
        end

        local target = (self.locked and self.target) or self.candidate or self.target
        local unit = (target and isTargetValid(battlefield, target)) and (target.ref or target) or nil
        if (not unit) and battlefield and battlefield.classSelect and battlefield.classSelect.ru then
          unit = battlefield.classSelect.ru
          active = true
        end
        
        if unit then
          local drawActive = active
          if unit.isShadowMinion then drawActive = false end
          -- Suppress imprint panel while the slot machine is spinning.
          local _slot = _G.slot
          if _slot and _slot.spin and _slot.spin.active then drawActive = false end
          Imprint.draw(ui, unit, { active = drawActive, mx = dmx, my = dmy })

          -- Battlefield Preview (Absorb Mode Selection or Holding)
          local previewUnit = nil
          if battlefield and battlefield.absorbMode then
            if self._heldRef then
              -- While dragging, the held unit is always the potential victim.
              previewUnit = self._heldRef
            elseif self.locked and self.target then
              -- When a unit is selected (locked) in absorb mode, it's treated as the victim source.
              previewUnit = self.target.ref or self.target
            end
          end

          if previewUnit and (not previewUnit.isShadowMinion) then
            local imp = getImprintDefFromUnit(previewUnit)
            if imp then
              Imprint.showBattlefieldPreview(imp)
            else
              Imprint.hideBattlefieldPreview()
            end
          else
            -- Only hide if not in modal (modal has its own HUD tab)
            if not (battlefield and battlefield.imprintModal and battlefield.imprintModal.active) then
              Imprint.hideBattlefieldPreview()
            end
          end

          -- Hover bonus info for Absorb LV label (i button)
          if Imprint and Imprint._hoveredAbsorbIcon then
            local h = Imprint._hoveredAbsorbIcon
            drawAbsorbTooltip(self, h.stats, h.anchor)
          end
        else
          Imprint.draw(ui, nil, { active = false, mx = dmx, my = dmy })
          
          -- Even if no unit is hovered, show battlefield preview if holding a unit in absorb mode
          local previewUnit = nil
          if battlefield and battlefield.absorbMode and self._heldRef then
            previewUnit = self._heldRef
          end

          if previewUnit and (not previewUnit.isShadowMinion) then
            local imp = getImprintDefFromUnit(previewUnit)
            if imp then
              Imprint.showBattlefieldPreview(imp)
            else
              Imprint.hideBattlefieldPreview()
            end
          else
            if not (battlefield and battlefield.imprintModal and battlefield.imprintModal.active) then
              Imprint.hideBattlefieldPreview()
            end
          end
        end

        -- Imprint slot hover tooltip (Global check for both panel and battlefield preview)
        -- (Moved to end of function for Z-order)
      end
    end

    -- Draw unit tooltip
    if (self.locked and self.target) or (self.state == 'VISIBLE' or self.state == 'PENDING_HIDE') then
      local tgt = self.locked and self.target or (self.candidate or self.target)
      local ax, ay
      if tgt then
        if tgt.ref and tgt.ref.x and tgt.ref.y then
          ax, ay = floori(tgt.ref.x), floori(tgt.ref.y)
        elseif tgt.x and tgt.y then
          ax, ay = floori(tgt.x), floori(tgt.y)
        end
      end
      if tgt and isMagnusRef(tgt.ref) then
        local cfg = (self.ui and self.ui.tooltipCfg and self.ui.tooltipCfg.magnusOffsetY)
          or (self.ui and self.ui.battle and self.ui.battle.magnusTooltipOffsetY)
        local offY = (cfg ~= nil) and cfg or -10
        ay = (ay or 0) + math.floor(offY + 0.5)
      end
      if tgt and tgt.ref and (
          tgt.ref.subclass == '우르간' or tgt.ref.subclassName == '우르간' or tgt.ref.subclassKey == '우르간'
          or tgt.ref.subclass == 'Urgan' or tgt.ref.subclassName == 'Urgan' or tgt.ref.subclassKey == 'Urgan'
        ) then
        local cfg = (self.ui and self.ui.tooltipCfg and self.ui.tooltipCfg.urganOffsetY)
          or (self.ui and self.ui.battle and self.ui.battle.urganTooltipOffsetY)
        local offY = (cfg ~= nil) and cfg or -14
        ay = (ay or 0) + math.floor(offY + 0.5)
      end
      if tgt and (isCrusherRef(tgt.ref) or (tgt.ref and (tgt.ref.subclass == '젠' or tgt.ref.subclassName == '젠' or tgt.ref.subclassKey == '젠'))) then
         ay = (ay or 0) - 6
      end
      if tgt and tgt.ref and (tgt.ref.subclass == '안틀러' or tgt.ref.subclassName == '안틀러' or tgt.ref.subclassKey == '안틀러') then
        ay = (ay or 0) - 10
      end
      if tgt and tgt.ref and (tgt.ref.subclass == '네크로 로드' or tgt.ref.subclassName == '네크로 로드' or tgt.ref.subclassKey == '네크로 로드') then
        ay = (ay or 0) - 6
      end
      if tgt and tgt.ref and (tgt.ref.subclass == '데스 로드' or tgt.ref.subclassName == '데스 로드' or tgt.ref.subclassKey == '데스 로드' or tgt.ref.subclass == 'Death Lord' or tgt.ref.subclassKey == 'Death Lord') then
        ay = (ay or 0) - 14
      end
      -- Manual lift for Glory/Duelist units (taller 40x40 sprites)
      if tgt and tgt.ref and tgt.ref.sym == 'D' then
         ay = (ay or 0) - 16
      end
      drawBox(self, ax, ay)
    end

    -- Draw Battlefield Preview on top of unit tooltip
    local ui = self.ui or (battlefield and battlefield.ui)
    if ui and Imprint and Imprint.drawBattlefieldPreview then
      local dt = love.timer.getDelta()
      local modalActive = battlefield and battlefield.imprintModal and battlefield.imprintModal.active
      Imprint.drawBattlefieldPreview(ui, dt, modalActive, dmx, dmy)
    end

    -- Draw Imprint slot hover tooltip on top of everything
    if Imprint and Imprint.getHoveredSlot then
      local hoveredSlot = Imprint.getHoveredSlot()
      if hoveredSlot and hoveredSlot.imprint then
        drawImprintSlotTooltip(self, hoveredSlot.imprint, hoveredSlot)
      elseif Imprint and Imprint._hoveredRandomOption then
        local h = Imprint._hoveredRandomOption
        drawRandomOptionTooltip(self, h.option, h.anchor, h.sym)
      elseif Imprint and Imprint._hoveredSkill then
        local h = Imprint._hoveredSkill
        drawClassSkillTooltip(self, h.skill, h.anchor)
      elseif (battlefield and battlefield.classSelect and battlefield.classSelect._hoveredSkill) then
        local h = battlefield.classSelect._hoveredSkill
        drawClassSkillTooltip(self, h.skill, h.anchor)
      elseif (battlefield and battlefield.classSelect and battlefield.classSelect._hoveredRandomOption) then
        local h = battlefield.classSelect._hoveredRandomOption
        drawRandomOptionTooltip(self, h.option, h.anchor, h.sym)
      end
    elseif (battlefield and battlefield.classSelect and battlefield.classSelect._hoveredSkill) then
      local h = battlefield.classSelect._hoveredSkill
      drawClassSkillTooltip(self, h.skill, h.anchor)
    elseif (battlefield and battlefield.classSelect and battlefield.classSelect._hoveredRandomOption) then
      local h = battlefield.classSelect._hoveredRandomOption
      drawRandomOptionTooltip(self, h.option, h.anchor, h.sym)
    end
    drawStatIconHoverTooltip(self)
  end

  function t:drawClassSelectRandomOptionOverlay(battlefield)
    if not (battlefield and battlefield.classSelect and battlefield.classSelect._hoveredRandomOption) then return end
    local h = battlefield.classSelect._hoveredRandomOption
    drawRandomOptionTooltip(self, h.option, h.anchor, h.sym)
  end


  -- Public helper: draw a tooltip-style pixel-rounded rectangle using the same
  -- radius logic as unit tooltips. Fill color is required; borderCol optional.
  -- Exposes the internal pixel-rounded box so other UI (e.g., slot book tooltip)
  -- can exactly match unit tooltip corner rounding and pixel thickness.
  function t:drawPixelRoundedRect(x, y, w, h, fillCol, borderCol)
    return drawPixelRoundedBox(self, x, y, w, h, fillCol, borderCol)
  end

  -- Draw a tooltip-styled custom panel at a given anchor with simple delta lines.
  -- title: string shown as title; iconSym: 'W'|'A'|'S' or nil for small icon; items: array of {label, cur, nxt, precision?}
  -- anchorX, anchorY: screen-space anchor point; opts.assets optional override for icons
  function t:drawCustom(title, iconSym, items, anchorX, anchorY, opts)
    if not self.ui then return end
    local assets = (opts and opts.assets) or (self.battlefield and self.battlefield.assets)
    local statIconTint = opts and opts.statIconTint
    local font = self.ui.font
    local titleScale = 1
    local statScale = 1
    local lineSpacing = 5
    local titleSpacing = 8
    local scaledPad = math.floor(PADDING * 0.75 + 0.5)
    local iconAdvance = 0
    do
      local iconImg
      if assets and assets.iconsSmall and iconSym and assets.iconsSmall[iconSym] then
        iconImg = assets.iconsSmall[iconSym]
      elseif assets and assets.icons and iconSym and assets.icons[iconSym] then
        iconImg = assets.icons[iconSym]
      end
      if iconImg then iconAdvance = iconImg:getWidth() + 2 else iconAdvance = 12 end
    end
    -- Prepare measured lines
    local lines = {}
    table.insert(lines, { isTitle=true, value=tostring(title or ''), icon=iconSym, scale=titleScale, titleColor=COLORS.value })
    local function fmtNum(n, prec)
      if not prec or prec <= 0 then return tostring(math.floor((n or 0) + 0.5)) end
      local p = math.max(0, math.floor(prec + 0.5))
      local m = 10 ^ p
      local v = math.floor(((n or 0) * m) + 0.5) / m
      return string.format('%.' .. tostring(p) .. 'f', v)
    end
    for _, it in ipairs(items or {}) do
      local cur = fmtNum(it.cur, it.precision)
      local nxt = fmtNum(it.nxt, it.precision)
      local delta = (it.nxt or 0) - (it.cur or 0)
      local arrow = (delta>0 and '▲') or (delta<0 and '▼') or '—'
      local dAbs = fmtNum(math.abs(delta), it.precision)
      local dstr = (delta == 0) and ' -'
        or string.format('(%s%s) %s', (delta>0 and '+') or (delta<0 and '-') or '', dAbs, arrow)
      local vcol = (delta>0 and {0.6,1.0,0.6,1}) or (delta<0 and {1.0,0.55,0.55,1}) or {0.7,0.7,0.7,1}
      table.insert(lines, {
        labelIcon = resolveStatLabelIcon(it.label),
        label = it.label,
        parts = { cur = cur, nxt = nxt, delta = dstr, nxtColor = vcol, deltaColor = vcol },
        scale = statScale,
      })
    end
    -- Measure width and height
    local w = 0
    local h = scaledPad
    for _, ln in ipairs(lines) do
      local lnScale = ln.scale or statScale
      local lw = 0
      if ln.isTitle and ln.icon then lw = lw + iconAdvance end
      if ln.label or ln.labelIcon then lw = lw + statLabelAdvanceForLine(assets, ln, font, lnScale) end
      if ln.parts then
        lw = lw + measureWidth(font, ln.parts.cur or '', lnScale)
        lw = lw + measureWidth(font, ' → ', lnScale)
        lw = lw + measureWidth(font, ln.parts.nxt or '', lnScale)
        lw = lw + measureWidth(font, '  ', lnScale)
        lw = lw + measureWidth(font, ln.parts.delta or '', lnScale)
      else
        lw = lw + measureWidth(font, ln.value or '', lnScale)
      end
      if lw > w then w = lw end
      h = h + measureHeight(font, lnScale) + ((ln.isTitle and titleSpacing) or lineSpacing)
    end
    h = h + math.floor(2 + 0.5) + scaledPad
    w = w + scaledPad * 2
  -- Anchor and clamp
  local W, H = self.ui.virtual.W, self.ui.virtual.H
  local ax = anchorX or self.mouseX
  local ay = anchorY or self.mouseY
  -- Symmetric gap measured from the cursor sprite's outer bounds (not from the hotspot point)
  local cfgGap = (self.ui and self.ui.classCard and self.ui.classCard.tooltip and self.ui.classCard.tooltip.gap) or nil
  local gap = (opts and opts.gap) or cfgGap or 10
  -- Cursor sprite metrics: default to 16x16 with top-left hotspot unless specified
  local curW = (self.ui and self.ui.cursor and self.ui.cursor.spriteW) or 16
  local curH = (self.ui and self.ui.cursor and self.ui.cursor.spriteH) or 16
  local hsx = (self.ui and self.ui.cursor and self.ui.cursor.hotspotX)
  local hsy = (self.ui and self.ui.cursor and self.ui.cursor.hotspotY)
  if hsx == nil then
    -- If autoCenter requested, center hotspot; else default top-left
    local ac = (self.ui and self.ui.cursor and self.ui.cursor.autoCenter) == true
    hsx = ac and math.floor(curW/2) or 0
  end
  if hsy == nil then
    local ac = (self.ui and self.ui.cursor and self.ui.cursor.autoCenter) == true
    hsy = ac and math.floor(curH/2) or 0
  end
  -- Cursor sprite bounds in screen space based on where the hotspot is drawn
  local curLeft   = ax - hsx
  local curTop    = ay - hsy
  local curRight  = curLeft + curW
  local curBottom = curTop  + curH
  -- Choose orientation that fits screen using sprite bounds
  local preferRight = (curRight + gap + w <= W)
  local preferAbove = (curTop   - gap - h >= 0)
  -- Place with equal gap from the sprite bounds (no directional bias to keep 4 sides equal)
  local x = preferRight and (curRight + gap) or (curLeft - gap - w)
  local y = preferAbove and (curTop - gap - h) or (curBottom + gap)
  if x < 0 then x = 0 end
  if x + w > W then x = W - w end
  if y < 0 then y = 0 end
  if y + h > H then y = H - h end
    x, y = floori(x), floori(y)
    -- Draw box with pixel-rounded corners
    do
      local fc = { COLORS.boxFill[1], COLORS.boxFill[2], COLORS.boxFill[3], COLORS.boxFill[4] or 0.80 }
      -- No border on custom tooltip panels either
      drawPixelRoundedBox(self, x, y, w, h, fc, nil)
    end
    -- Draw lines
    love.graphics.setFont(font)
    local cy = floori(y + scaledPad)
    local currentX
    for _, ln in ipairs(lines) do
      local lnScale = ln.scale or statScale
      currentX = floori(x + scaledPad)
      if ln.isTitle then
        -- icon
        if ln.icon and assets then
          local icon = (assets.iconsSmall and assets.iconsSmall[ln.icon]) or (assets.icons and assets.icons[ln.icon])
          if icon then
            -- Check if this should have prism foil overlay
            local applyFoil = ((self and self.target and self.target.ref and self.target.ref.jackpot5th)
                            or (self and self.candidate and self.candidate.ref and self.candidate.ref.jackpot5th)) or false
            
            if applyFoil then
              -- For prism units: white base + prism overlay
              local sh = getIconWhiteShader()
              if sh then love.graphics.setShader(sh) end
              love.graphics.setColor(1,1,1,1)
              love.graphics.draw(icon, currentX, cy)
              if sh then love.graphics.setShader() end
              
              -- Add prism overlay with additive blend to match battlefield
              -- Prefer runtime-safe tooltip config alias; fall back to item path if present
              local cfg = (self.ui and self.ui.tooltipCfg and self.ui.tooltipCfg.iconFoil)
                        or (self.ui and self.ui.tooltip and self.ui.tooltip.iconFoil)
                        or (self.ui and self.ui.battle and (self.ui.battle.jackpotFoil or self.ui.battle.jackpotRainbow))
                        or {}
              local alpha = (cfg.alpha ~= nil) and cfg.alpha or 0.32
              if alpha > 0 then
                local shf = getPrismFoilShader()
                love.graphics.setShader(shf)
                local ang = ((cfg.angleDeg or 20) * math.pi / 180)
                local dirx, diry = math.cos(ang), math.sin(ang)
                shf:send('u_time', love.timer.getTime() % 10000)
                -- No tooltip box fade here; custom panel has no fade notion
                shf:send('u_alpha', alpha)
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
                -- Alpha blend on white base to make prism visible on tiny icons
                love.graphics.setBlendMode('alpha', 'alphamultiply')
                love.graphics.draw(icon, currentX, cy)
                love.graphics.setBlendMode(oldBlend)
                love.graphics.setShader()
              end
            else
              -- Normal icon: white shader only
              local sh = getIconWhiteShader()
              if sh then love.graphics.setShader(sh) end
              love.graphics.setColor(1,1,1,1)
              love.graphics.draw(icon, currentX, cy)
              if sh then love.graphics.setShader() end
            end
            currentX = currentX + iconAdvance
          end
        end
        local titleColor = ln.titleColor or COLORS.value
        love.graphics.setColor(titleColor[1], titleColor[2], titleColor[3], titleColor[4] or 1)
        love.graphics.print(ln.value or '', currentX, cy, 0, lnScale, lnScale)
      else
        local lx = drawTooltipStatLabel(self, assets, ln, currentX, cy, lnScale, font, 1, 1, statIconTint)
        if ln.parts then
          local curStr = ln.parts.cur or ''
          local nxtStr = ln.parts.nxt or ''
          local deltaStr = ln.parts.delta or ''
          local nxtCol = ln.parts.nxtColor or COLORS.value
          local dCol = ln.parts.deltaColor or nxtCol
          love.graphics.setColor(COLORS.value[1], COLORS.value[2], COLORS.value[3], COLORS.value[4] or 1)
          love.graphics.print(curStr, floori(lx), cy, 0, lnScale, lnScale)
          local cx = lx + measureWidth(font, curStr, lnScale)
          local sep = ' → '
          love.graphics.print(sep, floori(cx), cy, 0, lnScale, lnScale)
          cx = cx + measureWidth(font, sep, lnScale)
          love.graphics.setColor(nxtCol[1], nxtCol[2], nxtCol[3], nxtCol[4] or 1)
          love.graphics.print(nxtStr, floori(cx), cy, 0, lnScale, lnScale)
          cx = cx + measureWidth(font, nxtStr, lnScale)
          local sp = '  '
          love.graphics.setColor(COLORS.value[1], COLORS.value[2], COLORS.value[3], COLORS.value[4] or 1)
          love.graphics.print(sp, floori(cx), cy, 0, lnScale, lnScale)
          cx = cx + measureWidth(font, sp, lnScale)
          love.graphics.setColor(dCol[1], dCol[2], dCol[3], dCol[4] or 1)
          love.graphics.print(deltaStr, floori(cx), cy, 0, lnScale, lnScale)
        end
      end
      local spacing = (ln.isTitle and titleSpacing) or lineSpacing
      cy = floori(cy + measureHeight(font, lnScale) + spacing)
    end
    love.graphics.setColor(1,1,1,1)
  end

  return t
end

return Tooltip
