local M = {}
local Assets = require('src.data.assets')
local const = require('src.data.constants')
local lang = require('src.data.language')
local FontResolver = require('src.data.font_resolver')

local function clamp(x, a, b)
    if x < a then return a end
    if x > b then return b end
    return x
end

local function smoothStep01(t)
    t = clamp(t, 0, 1)
    return t * t * (3 - 2 * t)
end

local _itemEffects = {}
local _itemEffectsBehind = {}
local _blindXIcon = nil
local _buttonHoverOutlineShader = nil
local _dpsSlotPaletteShader = nil
local _dpsSlotPaletteShaderFailed = false
local _dpsSlotPrismShader = nil
local _dpsSlotPrismShaderFailed = false
local _dpsSlotListCanvas = nil
local _dpsSlotOuterOutlineMasks = {}
local _dpsDamageFont = nil
local _dpsDamageFontKey = nil
local _dpsTitleFont = nil
local _dpsTitleFontKey = nil
local _dpsPortraitCache = {}

local function getUiLanguage(ui)
    return _G.currentGameLang or (ui and ui.menuSettings and ui.menuSettings.language) or 'ko'
end

local function loadDpsFont(path, size, shadowStyle, basePath, langCode)
    if type(path) ~= 'string' or path == '' then return nil end
    local okInfo, info = pcall(love.filesystem.getInfo, path)
    if not (okInfo and info) then return nil end

    local ok, font
    local lower = path:lower()
    if lower:match('%.ttf$') or lower:match('%.otf$') then
        ok, font = pcall(love.graphics.newFont, path, size or 10, 'normal')
    else
        ok, font = pcall(love.graphics.newFont, path)
    end
    if ok and font then
        font:setFilter('nearest', 'nearest')
        if (_G.currentGameLang or 'ko') == 'zh' and _G.registerChineseShadowFont then
            _G.registerChineseShadowFont(font, shadowStyle)
        end
        if _G.maybeRegisterSLineTtfTextEffect then
            _G.maybeRegisterSLineTtfTextEffect(font, basePath, path, langCode)
        end
        if (_G.currentGameLang or 'ko') == 'zh' and _G.registerChineseLatinFallbackFont and basePath then
            local okFallback, fallback
            local fallbackPath = _G.resolveChineseLatinFallbackPath and _G.resolveChineseLatinFallbackPath(basePath) or basePath
            if love.filesystem.getInfo(fallbackPath) then
                local lowerBase = tostring(fallbackPath):lower()
                if lowerBase:match('%.ttf$') or lowerBase:match('%.otf$') then
                    okFallback, fallback = pcall(love.graphics.newFont, fallbackPath, size or 10, 'normal')
                else
                    okFallback, fallback = pcall(love.graphics.newFont, fallbackPath)
                end
            end
            if okFallback and fallback then
                fallback:setFilter('nearest', 'nearest')
                _G.registerChineseLatinFallbackFont(font, fallback)
            end
        end
        return font
    end
    return nil
end

local function resolveDpsFont(basePath, ui)
    local langCode = getUiLanguage(ui)
    local resolved = FontResolver.resolve(basePath, langCode)
    if type(resolved) ~= 'string' or resolved == '' then
        resolved = basePath
    end
    return resolved, langCode
end

local function getDpsDamageFont(ui)
    local path, langCode = resolveDpsFont('src/data/font/Galmuri9WSLine.fnt', ui)
    local key = tostring(langCode) .. '|' .. tostring(path)
    if _dpsDamageFont and _dpsDamageFontKey == key then
        return _dpsDamageFont
    end
    _dpsDamageFont = loadDpsFont(path, 10, nil, 'src/data/font/Galmuri9WSLine.fnt', langCode)
    _dpsDamageFontKey = key
    if _dpsDamageFont then return _dpsDamageFont end
    return (ui and ui.font) or love.graphics.getFont()
end

local function getDpsTitleFont(ui)
    if (_G.currentGameLang or 'ko') == 'zh' then
        local ok, Imprint = pcall(require, 'src.ui.imprint')
        if ok and Imprint and Imprint.getNameFont then
            local nameFont = Imprint.getNameFont()
            if nameFont then return nameFont end
        end
    end
    local path, langCode = resolveDpsFont('src/data/font/Galmuri9WS.fnt', ui)
    local key = tostring(langCode) .. '|' .. tostring(path)
    if _dpsTitleFont and _dpsTitleFontKey == key then
        return _dpsTitleFont
    end
    _dpsTitleFont = loadDpsFont(path, 10, nil, 'src/data/font/Galmuri9WS.fnt', langCode)
    _dpsTitleFontKey = key
    if _dpsTitleFont then return _dpsTitleFont end
    return (ui and ui.font) or love.graphics.getFont()
end

function M.reloadLanguageFonts()
    _dpsDamageFont = nil
    _dpsDamageFontKey = nil
    _dpsTitleFont = nil
    _dpsTitleFontKey = nil
end

local function getDpsEmptyTextStyle(ui)
    local itemTxt = ui and ui.itemInfoOverlay and ui.itemInfoOverlay.text
    local infoTxt = ui and ui.infoOverlay and ui.infoOverlay.text
    local layout = ui and ui.itemShop and ui.itemShop.itemLayout
    local font = (layout and layout.effectFont)
        or (itemTxt and (itemTxt.bodyFont or itemTxt.font))
        or (infoTxt and (infoTxt.bodyFont or infoTxt.font))
        or (ui and ui.font)
        or love.graphics.getFont()
    local scale = (layout and layout.effectScale)
        or (itemTxt and itemTxt.bodyScale)
        or (infoTxt and infoTxt.bodyScale)
        or 1
    local color = (layout and layout.effectColor)
        or (itemTxt and itemTxt.bodyColor)
        or (infoTxt and infoTxt.bodyColor)
        or {0.82, 0.84, 0.86, 1.0}
    return font, tonumber(scale or 1) or 1, color
end

local function getDpsUnitAssetKey(assets, unitAsset)
    if not (assets and assets.units and unitAsset) then return nil end
    for key, asset in pairs(assets.units) do
        if asset == unitAsset then
            return key
        end
    end
    return nil
end

local function getDpsPortraitImage(assets, battlefield, row)
    if not (assets and battlefield and row) then return nil end
    local unit = row.battleUnit or row.unit
    if not unit then return nil end
    local unitAsset = nil
    if battlefield.getUnitAssetForAlly then
        unitAsset = battlefield:getUnitAssetForAlly(unit)
    end
    local assetKey = getDpsUnitAssetKey(assets, unitAsset)
    if not assetKey then return nil end
    if _dpsPortraitCache[assetKey] ~= nil then
        return _dpsPortraitCache[assetKey] or nil
    end

    local meta = assets.unitsMeta and assets.unitsMeta[assetKey]
    local used = meta and meta.used
    if type(used) ~= 'string' or used == '' then
        return nil
    end

    local portraitPath = used:gsub('%.png$', '_port.png')
    if portraitPath == used then
        return nil
    end
    local okInfo, info = pcall(love.filesystem.getInfo, portraitPath)
    if not (okInfo and info) then
        return nil
    end
    local okImg, img = pcall(love.graphics.newImage, portraitPath)
    if okImg and img then
        img:setFilter('nearest', 'nearest')
        _dpsPortraitCache[assetKey] = img
        return img
    end
    return nil
end

local function getButtonHoverOutlineShader()
    if _buttonHoverOutlineShader then return _buttonHoverOutlineShader end
    local code = [[
        extern vec2 texelStep;
        extern vec4 outlineColor;
        extern float threshold;
        extern float radiusPx;

        vec4 effect(vec4 color, Image tex, vec2 tc, vec2 sc) {
            float a0 = Texel(tex, tc).a;
            if (a0 > threshold) {
                return vec4(0.0);
            }
            float found = 0.0;
            for (float r = 1.0; r <= 6.0; r += 1.0) {
                if (r > radiusPx) { break; }
                vec2 s = texelStep * r;
                float a1 = Texel(tex, tc + vec2( s.x, 0.0)).a;
                float a2 = Texel(tex, tc + vec2(-s.x, 0.0)).a;
                float a3 = Texel(tex, tc + vec2(0.0,  s.y)).a;
                float a4 = Texel(tex, tc + vec2(0.0, -s.y)).a;
                float a5 = Texel(tex, tc + vec2( s.x,  s.y)).a;
                float a6 = Texel(tex, tc + vec2(-s.x, -s.y)).a;
                float a7 = Texel(tex, tc + vec2( s.x, -s.y)).a;
                float a8 = Texel(tex, tc + vec2(-s.x,  s.y)).a;
                float neighbor = max(max(max(a1, a2), max(a3, a4)), max(max(a5, a6), max(a7, a8)));
                if (neighbor > threshold) {
                    found = 1.0;
                    break;
                }
            }
            if (found <= 0.0) {
                return vec4(0.0);
            }
            return outlineColor;
        }
    ]]
    _buttonHoverOutlineShader = love.graphics.newShader(code)
    return _buttonHoverOutlineShader
end

local function getDpsSlotOuterOutlineMask(radiusPx)
    local radius = math.max(1, math.min(6, math.floor((tonumber(radiusPx) or 1) + 0.5)))
    if _dpsSlotOuterOutlineMasks[radius] then return _dpsSlotOuterOutlineMasks[radius] end
    local okData, data = pcall(love.image.newImageData, 'src/sprites/background/mainbackground/dpsslot.png')
    if not (okData and data) then return nil end
    local w, h = data:getDimensions()
    local alpha = {}
    local exterior = {}
    local qx, qy = {}, {}
    local head, tail = 1, 0
    local function key(x, y) return y * w + x + 1 end
    local function isOpaque(x, y)
        if x < 0 or y < 0 or x >= w or y >= h then return false end
        return alpha[key(x, y)] == true
    end

    for y = 0, h - 1 do
        for x = 0, w - 1 do
            local _, _, _, a = data:getPixel(x, y)
            alpha[key(x, y)] = (a or 0) > 0.01
        end
    end

    local function pushExterior(x, y)
        if x < 0 or y < 0 or x >= w or y >= h then return end
        local k = key(x, y)
        if exterior[k] or alpha[k] then return end
        exterior[k] = true
        tail = tail + 1
        qx[tail], qy[tail] = x, y
    end

    for x = 0, w - 1 do
        pushExterior(x, 0)
        pushExterior(x, h - 1)
    end
    for y = 0, h - 1 do
        pushExterior(0, y)
        pushExterior(w - 1, y)
    end
    while head <= tail do
        local x, y = qx[head], qy[head]
        head = head + 1
        pushExterior(x + 1, y)
        pushExterior(x - 1, y)
        pushExterior(x, y + 1)
        pushExterior(x, y - 1)
    end

    local mask = love.image.newImageData(w, h)
    for y = 0, h - 1 do
        for x = 0, w - 1 do
            local draw = false
            if exterior[key(x, y)] then
                for dy = -radius, radius do
                    for dx = -radius, radius do
                        if dx * dx + dy * dy <= radius * radius and isOpaque(x + dx, y + dy) then
                            draw = true
                            break
                        end
                    end
                    if draw then break end
                end
            end
            mask:setPixel(x, y, 1, 1, 1, draw and 1 or 0)
        end
    end
    local img = love.graphics.newImage(mask)
    img:setFilter('nearest', 'nearest')
    _dpsSlotOuterOutlineMasks[radius] = img
    return img
end

local function getDpsSlotPaletteShader()
    if _dpsSlotPaletteShader then return _dpsSlotPaletteShader end
    if _dpsSlotPaletteShaderFailed then return nil end
    local code = [[
        extern vec3 sourceA;
        extern vec3 targetA;
        extern vec3 sourceB;
        extern vec3 targetB;
        extern vec3 sourceC;
        extern vec3 targetC;
        extern float threshold;

        vec4 effect(vec4 color, Image tex, vec2 texture_coords, vec2 screen_coords) {
            vec4 texel = Texel(tex, texture_coords);
            if (texel.a > 0.001) {
                if (distance(texel.rgb, sourceA) <= threshold) {
                    texel.rgb = targetA;
                } else if (distance(texel.rgb, sourceB) <= threshold) {
                    texel.rgb = targetB;
                } else if (distance(texel.rgb, sourceC) <= threshold) {
                    texel.rgb = targetC;
                }
            }
            return texel * color;
        }
    ]]
    local ok, shader = pcall(love.graphics.newShader, code)
    if ok and shader then
        _dpsSlotPaletteShader = shader
        return _dpsSlotPaletteShader
    end
    _dpsSlotPaletteShaderFailed = true
    return nil
end

local function getDpsSlotPrismShader()
    if _dpsSlotPrismShader then return _dpsSlotPrismShader end
    if _dpsSlotPrismShaderFailed then return nil end
    local code = [[
      extern number u_time;
      extern vec3   u_uiBase;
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
        vec4 base = Texel(tex, tc);
        if (base.a <= 0.001) return vec4(0.0);

        vec2 dir = normalize(u_dir);
        vec2 ortho = vec2(-dir.y, dir.x);

        float u = dot(tc, dir) * u_scale + (u_time / max(u_cycle, 0.001));
        float v = dot(tc, ortho) * u_scale;

        float grainLine = abs(sin(dot(tc, ortho) * u_grainScale));
        float grainNoise = hash(tc * 97.0);
        float grain = mix(grainLine, grainNoise, 0.25);

        float film = u_filmAmp * (0.5 + 0.5 * sin(6.28318 * (u * u_filmFreq + grainNoise * 0.15)));
        float x = u + film;

        vec3 colBP = palette(x, vec3(0.75, 0.70, 0.78), vec3(0.25, 0.20, 0.28), vec3(1.00, 1.00, 1.00), vec3(0.10, 0.43, 0.78));
        vec3 colWide = palette(u, vec3(0.72), vec3(0.12), vec3(1.0), vec3(0.00, 0.33, 0.66));
        vec3 foil = mix(colWide, colBP, clamp(u_mixBP, 0.0, 1.0));

        float band = 0.5 + 0.5 * sin(6.28318 * (u * 0.05 + v * 0.03));
        float fres = pow(0.5 + 0.5 * sin(6.28318 * v * 0.10), max(1.0, u_fresnelPow));
        float spec = u_specular * band * (0.2 + 0.8 * fres) * 0.15;

        float grainMul = 1.0 + u_grainAmp * (grain * 0.15 - 0.03);
        vec3 outRGB = foil * grainMul + spec;

        outRGB = mix(u_uiBase, outRGB, 0.82);

        float Y = dot(outRGB, vec3(0.2126, 0.7152, 0.0722));
        outRGB = mix(vec3(Y), outRGB, max(0.0, u_saturation));

        float luma = dot(base.rgb, vec3(0.299, 0.587, 0.114));
        outRGB *= (luma * u_colorGain * 1.5);

        return vec4(outRGB, base.a) * color;
      }
    ]]
    local ok, shader = pcall(love.graphics.newShader, code)
    if ok and shader then
        _dpsSlotPrismShader = shader
        return _dpsSlotPrismShader
    end
    _dpsSlotPrismShaderFailed = true
    return nil
end

local function readRgb3(v, fallback)
    if type(v) ~= 'table' then return fallback end
    return {
        tonumber(v[1] or fallback[1]) or fallback[1],
        tonumber(v[2] or fallback[2]) or fallback[2],
        tonumber(v[3] or fallback[3]) or fallback[3],
    }
end

local function normalizeDpsGradeKey(grade)
    local k = tostring(grade or ''):lower()
    if k == '' then return 'normal' end
    if k == 'common' then return 'normal' end
    if k == 'legend' or k == 'l' then return 'legendary' end
    if k == 'r' then return 'rare' end
    if k == 'p' then return 'prism' end

    local unitGrades = const and const.unitGrades or {}
    local colors = unitGrades.colors or {}
    if colors[k] then return k end

    local labels = unitGrades.labels or {}
    for gradeKey, label in pairs(labels) do
        if k == tostring(label or ''):lower() then
            return normalizeDpsGradeKey(gradeKey)
        end
    end
    return 'normal'
end

local function getDpsRowGrade(row)
    if not row then return 'normal' end
    if row.specialJackpot5th == true
        or (row.unit and (row.unit.jackpot5th == true or row.unit.specialJackpot5th == true))
        or (row.battleUnit and (row.battleUnit.jackpot5th == true or row.battleUnit.specialJackpot5th == true)) then
        return 'prism'
    end
    return normalizeDpsGradeKey(row.grade
        or row.rarity
        or (row.unit and (row.unit.grade or row.unit.rarity))
        or (row.battleUnit and (row.battleUnit.grade or row.battleUnit.rarity)))
end

local function getDpsImprintGradeColor(grade, rootCfg, gradeCfg)
    local colorCfg = (gradeCfg and (gradeCfg.color or gradeCfg.borderColor))
        or (rootCfg and rootCfg.colors and rootCfg.colors[grade])
    local fallback = nil
    if grade == 'advanced' then
        fallback = { 0.6, 0.85, 0.65 }
    elseif grade == 'rare' then
        fallback = { 0.6, 0.75, 1.0 }
    elseif grade == 'legendary' then
        fallback = { 0.99, 0.80, 0.22 }
    elseif grade == 'prism' then
        fallback = { 0.8, 0.4, 1.0 }
    else
        local colors = const and const.unitGrades and const.unitGrades.colors or {}
        fallback = readRgb3(colors[grade], { 1, 1, 1 })
    end
    return readRgb3(colorCfg, fallback)
end

local function applyDpsSlotPrismShader(rootCfg, gradeCfg)
    local sh = getDpsSlotPrismShader()
    if not sh then return nil end
    local foil = (type(gradeCfg and gradeCfg.foil) == 'table' and gradeCfg.foil)
        or (type(rootCfg and rootCfg.prismFoil) == 'table' and rootCfg.prismFoil)
        or {}
    local function send(name, value)
        if sh.hasUniform and not sh:hasUniform(name) then return end
        pcall(function() sh:send(name, value) end)
    end
    local now = love.timer and love.timer.getTime and love.timer.getTime() or 0
    send('u_time', now % 10000)
    send('u_uiBase', readRgb3(foil.uiBase, { 62 / 255, 53 / 255, 70 / 255 }))
    send('u_dir', foil.dir or { 1.0, 0.4 })
    send('u_cycle', tonumber(foil.cycle or foil.cycleSec or 4.0) or 4.0)
    send('u_scale', tonumber(foil.scale or 2.0) or 2.0)
    send('u_grainScale', tonumber(foil.grainScale or 3.0) or 3.0)
    send('u_grainAmp', tonumber(foil.grainAmp or 0.2) or 0.2)
    send('u_filmFreq', tonumber(foil.filmFreq or 2.0) or 2.0)
    send('u_filmAmp', tonumber(foil.filmAmp or 0.25) or 0.25)
    send('u_specular', tonumber(foil.specular or 0.5) or 0.5)
    send('u_fresnelPow', tonumber(foil.fresnelPow or 2.5) or 2.5)
    send('u_colorGain', tonumber(foil.colorGain or 1.8) or 1.8)
    send('u_saturation', tonumber(foil.saturation or 1.5) or 1.5)
    send('u_mixBP', tonumber(foil.mixBP or 0.32) or 0.32)
    love.graphics.setShader(sh)
    return sh
end

local function applyDpsSlotPaletteShader(ui, grade)
    grade = normalizeDpsGradeKey(grade)
    local slotCfg = ui and ui.dpsWindow and ui.dpsWindow.slotList or {}
    local root = slotCfg.gradePalette
    if root == false then return nil end
    if type(root) ~= 'table' then root = {} end
    if root == false or root.enabled == false then return nil end
    local pal = (type(root[grade]) == 'table') and root[grade] or {}
    if pal.enabled == false then return nil end
    if grade == 'normal' and pal.enabled ~= true then return nil end
    if grade == 'prism' and pal.foil ~= false and root.prismFoil ~= false then
        return applyDpsSlotPrismShader(root, pal)
    end

    local sh = getDpsSlotPaletteShader()
    if not sh then return nil end
    local swaps = pal.swaps or {}
    local a = swaps[1] or {}
    local b = swaps[2] or {}
    local c = swaps[3] or {}
    local sources = pal.source or root.source or {}
    local sourceA = readRgb3(a.from or sources[1], { 98 / 255, 85 / 255, 101 / 255 })
    local sourceB = readRgb3(b.from or sources[2], { 46 / 255, 34 / 255, 47 / 255 })
    local sourceC = readRgb3(c.from or sources[3], { 62 / 255, 53 / 255, 70 / 255 })

    local gradeColor = getDpsImprintGradeColor(grade, root, pal)
    local targetA = readRgb3(a.to, gradeColor)
    local shadowMul = tonumber(pal.shadowMul or root.shadowMul or root.darkMul or 0.48) or 0.48
    local targetB = readRgb3(b.to or pal.shadowColor, {
        clamp((gradeColor[1] or 1) * shadowMul, 0, 1),
        clamp((gradeColor[2] or 1) * shadowMul, 0, 1),
        clamp((gradeColor[3] or 1) * shadowMul, 0, 1),
    })
    local midMul = tonumber(pal.midMul or root.midMul or 0.64) or 0.64
    local targetC = readRgb3(c.to or pal.midColor, {
        clamp((gradeColor[1] or 1) * midMul, 0, 1),
        clamp((gradeColor[2] or 1) * midMul, 0, 1),
        clamp((gradeColor[3] or 1) * midMul, 0, 1),
    })
    sh:send('sourceA', sourceA)
    sh:send('targetA', targetA)
    sh:send('sourceB', sourceB)
    sh:send('targetB', targetB)
    sh:send('sourceC', sourceC)
    sh:send('targetC', targetC)
    sh:send('threshold', tonumber(pal.threshold or root.threshold or 0.012) or 0.012)
    love.graphics.setShader(sh)
    return sh
end

local _earthquakeT = 0
local _earthquakeDur = 0
local _earthquakeFloatDur = 0
local _earthquakeAmp = 0

local _majestyLevel = 0
local _majestyT = 0
local _firebackImg = nil
local _firebackQuads = {}

local function hasImprintId(ru, id)
    if not ru then return false end
    -- Check common fields where imprints lists might be stored
    local imps = ru.imprints or ru.imps or (ru.unit and (ru.unit.imprints or ru.unit.imps))
    if not imps then return false end

    for _, imp in pairs(imps) do
        if imp and imp.id == id then
            return true
        end
    end
    return false
end

local _poisonShader
local function getPoisonShader()
    if _poisonShader then return _poisonShader end
    local code = [[
        extern vec3 u_tint;
        vec4 effect(vec4 color, Image tex, vec2 tc, vec2 sc) {
            vec4 texel = Texel(tex, tc);
            // We want to multiply the background by the tint where the sprite is.
            // Areas with alpha 0 should return white (1,1,1) so the multiplication is neutral.
            vec3 res = mix(vec3(1.0, 1.0, 1.0), u_tint, texel.a);
            return vec4(res, 1.0);
        }
    ]]
    _poisonShader = love.graphics.newShader(code)
    return _poisonShader
end

-- Roster first-spawn screen rim (full viewport): rarity tint at edges, fades with firstSpawnSheetFx timer.
local function rosterSpawnFxPalette(grade)
    local g = grade
    if g == 'advanced' then
        -- 고급: 사스프라이트 실루엣 그린 { 0.32, 0.68, 0.42 }과 완벽 동기화된 고품격 에메랄드 그린
        return {
            hi = { 0.32, 0.68, 0.42 },
            lo = { 0.14, 0.31, 0.19 },
            glow = { 0.43, 0.92, 0.57 },
        }
    elseif g == 'rare' or g == 'r' then
        -- 희귀: 스프라이트 실루엣 블루 { 0.24, 0.48, 0.76 }와 완벽 동기화된 고품격 사파이어 블루
        return {
            hi = { 0.24, 0.48, 0.76 },
            lo = { 0.11, 0.22, 0.34 },
            glow = { 0.31, 0.62, 0.99 },
        }
    elseif g == 'legendary' or g == 'legend' or g == 'l' then
        -- 전설: 스프라이트 실루엣 골드 { 0.79, 0.60, 0.12 }와 완벽 동기화된 고품격 황금색
        return {
            hi = { 0.79, 0.60, 0.12 },
            lo = { 0.36, 0.27, 0.05 },
            glow = { 0.99, 0.75, 0.15 },
        }
    elseif g == 'normal' or not g or g == '' then
        return {
            hi = { 0x8b / 255, 0x8b / 255, 0x8b / 255 },
            lo = { 0x7d / 255, 0x7d / 255, 0x7d / 255 },
            glow = { 0xb8 / 255, 0xb8 / 255, 0xb8 / 255 },
        }
    elseif g == 'prism' then
        return {
            hi = { 0xd0 / 255, 0xa8 / 255, 1.0 },
            lo = { 0x72 / 255, 0x38 / 255, 0xc4 / 255 },
            glow = { 1.0, 0.96, 1.0 },
        }
    end
    -- 기본 폴백 (기타 등등)
    return {
        hi = { 0xaa / 255, 0x61 / 255, 0xc6 / 255 },
        lo = { 0x97 / 255, 0x3b / 255, 0xba / 255 },
        glow = { 0xe8 / 255, 0xd0 / 255, 0xfc / 255 },
    }
end

local _spawnImgGlowShader
local function getSpawnPaperStyleImageGlowShader()
    if _spawnImgGlowShader then return _spawnImgGlowShader end
    -- Same outward glow as DrawFX.getImageGlowShader (main.lua absorb border).
    local code = [[
        extern vec2 texelStep;
        extern vec4 glowColor;
        extern float prismMode;
        extern float u_time;
        extern float threshold;
        extern float maxRadius;
        extern float falloff;
        extern float baseAlpha;
        extern float pulse;
        vec3 rainbow(float x){
            return 0.62 + 0.38 * cos(6.28318 * (x + vec3(0.00, 0.33, 0.67)));
        }
        vec4 effect(vec4 color, Image tex, vec2 tc, vec2 sc){
            float a0 = Texel(tex, tc).a;
            if (a0 > threshold){
                return vec4(0.0);
            }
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
            float u = (found - 1.0) / maxRadius;
            float fade = pow(1.0 - clamp(u, 0.0, 1.0), falloff);
            float a = glowColor.a * baseAlpha * fade * pulse;
            vec3 rgb = glowColor.rgb;
            if (prismMode > 0.5){
                float edgeBand = min(min(tc.x, 1.0 - tc.x), min(tc.y, 1.0 - tc.y));
                float phase = tc.x * 0.90 + tc.y * 0.65 - edgeBand * 4.0 + u_time * 0.16;
                rgb = rainbow(phase);
                rgb = mix(rgb, vec3(1.0), 0.08);
            }
            return vec4(rgb, a);
        }
    ]]
    _spawnImgGlowShader = love.graphics.newShader(code)
    return _spawnImgGlowShader
end

local _spawnGlowMaskImg
local _spawnGlowMaskW, _spawnGlowMaskH = 0, 0
local _spawnGlowMaskCacheGen = 0
-- Bump when mask pixel layout changes so same W×H does not reuse stale GPU image.
local SPAWN_EDGE_MASK_LAYOUT = 2

-- Rim mask sized to logical game resolution (ui.virtual), same as offscreen `canvas`.
-- Do not use love.graphics.getDimensions() alone: on some paths it can disagree with
-- the virtual canvas size and shift the edge glow (e.g. inset from real game bounds).
local function getSpawnEdgeGlowMaskImage(w, h)
    if not w or not h or w <= 0 or h <= 0 then
        w, h = love.graphics.getDimensions()
    end
    w = math.floor(w + 0.5)
    h = math.floor(h + 0.5)
    if _spawnGlowMaskImg and _spawnGlowMaskW == w and _spawnGlowMaskH == h and _spawnGlowMaskCacheGen == SPAWN_EDGE_MASK_LAYOUT then
        return _spawnGlowMaskImg
    end
    _spawnGlowMaskW, _spawnGlowMaskH = w, h
    _spawnGlowMaskCacheGen = SPAWN_EDGE_MASK_LAYOUT
    if _spawnGlowMaskImg then
        _spawnGlowMaskImg:release()
        _spawnGlowMaskImg = nil
    end
    local id = love.image.newImageData(w, h)
    -- ImageGlow hides output on opaque texels; an opaque outer row pushed rim brightness inward.
    -- Use a transparent outer shell (ed==0) and opaque one pixel inside (ed==1) so additive
    -- glow fills the true screen edge pixels. Tiny drawables fall back to opaque outer rim.
    local minSide = math.min(w, h)
    if minSide < 3 then
        for y = 0, h - 1 do
            for x = 0, w - 1 do
                local ed = math.min(x, w - 1 - x, y, h - 1 - y)
                if ed == 0 then
                    id:setPixel(x, y, 1, 1, 1, 1)
                else
                    id:setPixel(x, y, 0, 0, 0, 0)
                end
            end
        end
    else
        for y = 0, h - 1 do
            for x = 0, w - 1 do
                local ed = math.min(x, w - 1 - x, y, h - 1 - y)
                if ed == 1 then
                    id:setPixel(x, y, 1, 1, 1, 1)
                else
                    id:setPixel(x, y, 0, 0, 0, 0)
                end
            end
        end
    end
    _spawnGlowMaskImg = love.graphics.newImage(id)
    _spawnGlowMaskImg:setFilter('nearest', 'nearest')
    return _spawnGlowMaskImg
end

local _grayscaleShader
local function getGrayscaleShader()
    if _grayscaleShader then return _grayscaleShader end
    local code = [[
        extern float u_strength;
        extern bool u_ts_active;
        extern vec2 u_ts_center;
        extern float u_ts_radius;
        extern float u_ts_softness;
        vec4 effect(vec4 color, Image tex, vec2 tc, vec2 sc) {
            vec4 texel = Texel(tex, tc);
            // standard luminance weights
            float gray = dot(texel.rgb, vec3(0.299, 0.587, 0.114));
            float mask = 1.0;
            if (u_ts_active) {
                float dist = distance(sc, u_ts_center);
                float edge = smoothstep(u_ts_radius, u_ts_radius + u_ts_softness, dist);
                mask = 1.0 - edge;
            }
            vec3 res = mix(texel.rgb, vec3(gray), u_strength * mask);
            return vec4(res * color.rgb, texel.a * color.a);
        }
    ]]
    _grayscaleShader = love.graphics.newShader(code)
    return _grayscaleShader
end

local _slowDebuffShader
local function getSlowDebuffShader()
    if _slowDebuffShader then return _slowDebuffShader end
    local code = [[
        extern number u_time;
        extern number u_slowStrength;
        extern vec3 u_slowColor;
        extern vec3 u_slowEdgeColor;
        vec4 effect(vec4 color, Image tex, vec2 tc, vec2 sc) {
            vec4 texel = Texel(tex, tc);
            if (texel.a < 0.01) return vec4(0.0);

            vec3 slowColor = u_slowColor;

            // Pulse the background intensity for breathing effect
            float pulse = 0.5 + 0.5 * sin(u_time * 2.5);

            // A slow-moving horizontal heavy gravity wave scrolling down the unit (friction)
            float wave = sin(tc.y * 12.0 + u_time * 2.2);
            wave = smoothstep(-0.4, 0.4, wave); // high-contrast sluggish bands

            // Mix rich bronze fatigue tint into the unit's color (45% mix for good visibility)
            vec3 tinted = mix(texel.rgb, slowColor, 0.45 * u_slowStrength * (0.65 + 0.35 * pulse));

            // Heavy dark sluggish bands (darkening/shadowing effect)
            tinted = mix(tinted, tinted * 0.30, u_slowStrength * 0.60 * wave);

            // Add a subtle glowing friction highlight along the scrolling edge (perfect middle ground!)
            float edge = sin(tc.y * 12.0 + u_time * 2.2 - 0.22);
            edge = smoothstep(0.85, 1.0, edge); // thin elegant glow line
            tinted += u_slowEdgeColor * edge * 0.35 * u_slowStrength;

            return vec4(tinted, texel.a) * color;
        }
    ]]
    _slowDebuffShader = love.graphics.newShader(code)
    return _slowDebuffShader
end

local _bindingDebuffShader
local function getBindingDebuffShader()
    if _bindingDebuffShader then return _bindingDebuffShader end
    local code = [[
        extern number u_time;
        vec4 effect(vec4 color, Image tex, vec2 tc, vec2 sc) {
            vec4 texel = Texel(tex, tc);
            if (texel.a < 0.01) return vec4(0.0);

            vec3 bindCore = vec3(0.78, 0.34, 1.00);
            vec3 bindViolet = vec3(0.48, 0.16, 0.92);
            vec3 bindLight = vec3(0.96, 0.70, 1.00);
            float pulse = 0.72 + 0.28 * sin(u_time * 6.0);

            float band1 = 1.0 - smoothstep(0.028, 0.070, abs(sin((tc.y + tc.x * 0.22) * 18.0 - u_time * 3.0)));
            float band2 = 1.0 - smoothstep(0.030, 0.074, abs(sin((tc.y - tc.x * 0.24) * 15.0 + u_time * 2.4)));
            float cross = max(band1, band2 * 0.75);

            float lock = smoothstep(0.50, 0.92, cross);
            vec3 tint = mix(texel.rgb, bindViolet, 0.30 * pulse);
            tint = mix(tint, bindCore, lock * 0.82);

            float edgeLine = smoothstep(0.70, 1.0, cross);
            tint += bindCore * edgeLine * 0.62 * pulse;
            tint += bindLight * edgeLine * 0.30;

            return vec4(tint, texel.a) * color;
        }
    ]]
    _bindingDebuffShader = love.graphics.newShader(code)
    return _bindingDebuffShader
end

local _overloadShockShader
local function getOverloadShockShader()
    if _overloadShockShader then return _overloadShockShader end
    local code = [[
        extern number u_time;
        vec4 effect(vec4 color, Image tex, vec2 tc, vec2 sc) {
            vec4 texel = Texel(tex, tc);
            if (texel.a < 0.05) {
                discard;
            }

            float blink = step(0.46, fract(u_time * 14.0));
            float pulse = 0.26 + blink * 0.54;
            return vec4(1.0, 1.0, 1.0, texel.a * pulse) * color;
        }
    ]]
    _overloadShockShader = love.graphics.newShader(code)
    return _overloadShockShader
end

local _silhouetteShader
local function getSilhouetteShader()
    if _silhouetteShader then return _silhouetteShader end
    local code = [[
        extern vec4 u_color;
        extern float u_grayscale;
        extern bool u_ts_active;
        extern vec2 u_ts_center;
        extern float u_ts_radius;
        extern float u_ts_softness;
        vec4 effect(vec4 color, Image tex, vec2 tc, vec2 sc) {
            vec4 texel = Texel(tex, tc);
            vec3 res = u_color.rgb;
            float mask = 1.0;
            if (u_ts_active) {
                float dist = distance(sc, u_ts_center);
                float edge = smoothstep(u_ts_radius, u_ts_radius + u_ts_softness, dist);
                mask = 1.0 - edge;
            }
            float grayAmt = u_grayscale * mask;
            if (grayAmt > 0.001) {
                float gray = dot(res, vec3(0.299, 0.587, 0.114));
                res = mix(res, vec3(gray), grayAmt);
            }
            return vec4(res, texel.a * u_color.a);
        }
    ]]
    _silhouetteShader = love.graphics.newShader(code)
    return _silhouetteShader
end

local _blueFireShader
local function getBlueFireShader()
    if _blueFireShader then return _blueFireShader end
    local code = [[
        extern float u_grayscale;
        extern bool u_ts_active;
        extern vec2 u_ts_center;
        extern float u_ts_radius;
        extern float u_ts_softness;
        vec4 effect(vec4 color, Image tex, vec2 tc, vec2 sc) {
            vec4 texel = Texel(tex, tc);
            // Shift red-heavy palette to a natural blue-cyan fire palette
            float luma = (texel.r + texel.g + texel.b) / 3.0;
            vec3 blueFire = vec3(texel.g * 0.4, texel.g * 0.8 + texel.r * 0.2, texel.r * 1.0 + texel.b);
            vec3 res = blueFire * color.rgb;
            float mask = 1.0;
            if (u_ts_active) {
                float dist = distance(sc, u_ts_center);
                float edge = smoothstep(u_ts_radius, u_ts_radius + u_ts_softness, dist);
                mask = 1.0 - edge;
            }
            float grayAmt = u_grayscale * mask;
            if (grayAmt > 0.001) {
                float gray = dot(res, vec3(0.299, 0.587, 0.114));
                res = mix(res, vec3(gray), grayAmt);
            }
            return vec4(res, texel.a * color.a);
        }
    ]]
    _blueFireShader = love.graphics.newShader(code)
    return _blueFireShader
end

local _shadowFireShader
local function getShadowFireShader()
    if _shadowFireShader then return _shadowFireShader end
    local code = [[
        extern float u_grayscale;
        extern bool u_ts_active;
        extern vec2 u_ts_center;
        extern float u_ts_radius;
        extern float u_ts_softness;
        vec4 effect(vec4 color, Image tex, vec2 tc, vec2 sc) {
            vec4 texel = Texel(tex, tc);
            // Updated color tint: #896696 (Muted Lavender/Purple)
            vec3 tint = vec3(137.0/255.0, 102.0/255.0, 150.0/255.0);
            vec3 res = tint * (texel.r + texel.g + texel.b) * 0.5 * color.rgb;
            float mask = 1.0;
            if (u_ts_active) {
                float dist = distance(sc, u_ts_center);
                float edge = smoothstep(u_ts_radius, u_ts_radius + u_ts_softness, dist);
                mask = 1.0 - edge;
            }
            float grayAmt = u_grayscale * mask;
            if (grayAmt > 0.001) {
                float gray = dot(res, vec3(0.299, 0.587, 0.114));
                res = mix(res, vec3(gray), grayAmt);
            }
            return vec4(res, texel.a * color.a);
        }
    ]]
    _shadowFireShader = love.graphics.newShader(code)
    return _shadowFireShader
end

-----------------------------------------------------------------------

-- Unit grade-based color swapping (e.g. MiniSwordMan clothes/shadow)
local _unitColorSwapShader
local function getUnitColorSwapShader()
    if _unitColorSwapShader then return _unitColorSwapShader end
    local code = [[
        extern vec3 u_srcClothesH;
        extern vec3 u_srcClothes;
        extern vec3 u_srcShadow;
        extern vec3 u_dstClothesH;
        extern vec3 u_dstClothes;
        extern vec3 u_dstShadow;
        extern bool u_swapClothesH;

        extern vec3 u_srcCloakH;
        extern vec3 u_srcCloakC;
        extern vec3 u_dstCloakH;
        extern vec3 u_dstCloakC;
        extern bool u_swapCloak;

        extern vec3 u_srcSkinH;
        extern vec3 u_srcSkinC;
        extern vec3 u_dstSkinH;
        extern vec3 u_dstSkinC;
        extern bool u_swapSkin;

        extern vec3 u_srcIronH;
        extern vec3 u_srcIronC;
        extern vec3 u_srcIronS;
        extern vec3 u_dstIronH;
        extern vec3 u_dstIronC;
        extern vec3 u_dstIronS;
        extern bool u_swapIron;

        extern float u_tolerance;

        // Judgement Tint Uniforms
        extern bool u_judgementActive;
        extern float u_strength;
        extern float u_weight;
        extern float u_targetHue;
        extern float u_hueBlend;
        extern float u_satGain;
        extern float u_highlightPreserve;
        extern float u_greenGuard;
        extern float u_redBias;
        extern vec3 u_fogColor;
        extern float u_fogAmt;
        extern float u_desat;

        // Poison Tint
        extern float u_poisonStrength;

        // Chill Tint
        extern float u_chillStrength;

        // Time Stop Grayscale
        extern float u_grayscale;
        extern bool u_ts_active;
        extern vec2 u_ts_center;
        extern float u_ts_radius;
        extern float u_ts_softness;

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

        vec4 effect(vec4 color, Image tex, vec2 tc, vec2 sc) {
            vec4 texel = Texel(tex, tc);
            if (texel.a < 0.01) return vec4(0.0);

            vec3 rgb = texel.rgb;
            vec3 finalRGB = rgb;

            // 1. Apply Color Swap
            if (u_swapClothesH && distance(rgb, u_srcClothesH) < u_tolerance) {
                finalRGB = u_dstClothesH;
            } else if (distance(rgb, u_srcClothes) < u_tolerance) {
                finalRGB = u_dstClothes;
            } else if (distance(rgb, u_srcShadow) < u_tolerance) {
                finalRGB = u_dstShadow;
            } else if (u_swapCloak && distance(rgb, u_srcCloakH) < u_tolerance) {
                finalRGB = u_dstCloakH;
            } else if (u_swapCloak && distance(rgb, u_srcCloakC) < u_tolerance) {
                finalRGB = u_dstCloakC;
            } else if (u_swapSkin && distance(rgb, u_srcSkinH) < u_tolerance) {
                finalRGB = u_dstSkinH;
            } else if (u_swapSkin && distance(rgb, u_srcSkinC) < u_tolerance) {
                finalRGB = u_dstSkinC;
            } else if (u_swapIron && distance(rgb, u_srcIronH) < u_tolerance) {
                finalRGB = u_dstIronH;
            } else if (u_swapIron && distance(rgb, u_srcIronC) < u_tolerance) {
                finalRGB = u_dstIronC;
            } else if (u_swapIron && distance(rgb, u_srcIronS) < u_tolerance) {
                finalRGB = u_dstIronS;
            }

            // 2. Apply Judgement Tint if active
            if (u_judgementActive) {
                float strength = u_strength * u_weight;
                if (strength > 0.0001) {
                    vec3 hsv = rgb2hsv(finalRGB);
                    float greenness = clamp(finalRGB.g - max(finalRGB.r, finalRGB.b), 0.0, 1.0);
                    float guard = mix(1.0, 1.0 - u_greenGuard, greenness);
                    float hueDiff = u_targetHue - hsv.x;
                    if (hueDiff > 0.5) hueDiff -= 1.0; else if (hueDiff < -0.5) hueDiff += 1.0;
                    hsv.x += hueDiff * u_hueBlend * strength * guard;
                    if (hsv.x < 0.0) hsv.x += 1.0; else if (hsv.x > 1.0) hsv.x -= 1.0;
                    float diff = u_targetHue - hsv.x;
                    if (diff > 0.5) diff -= 1.0; else if (diff < -0.5) diff += 1.0;
                    float ad = abs(diff);
                    float k = smoothstep(0.12, 0.38, ad);
                    float desatAmt = u_desat * strength * k;
                    hsv.y = clamp(hsv.y + u_satGain * strength - desatAmt, 0.0, 1.0);
                    float preserve = smoothstep(0.0, 1.0, hsv.z);
                    float lift = 0.03 * strength * (1.0 - preserve * u_highlightPreserve);
                    hsv.z = clamp(mix(hsv.z, 0.6, lift), 0.0, 1.0);
                    finalRGB = hsv2rgb(hsv);
                    float lumaOut = dot(finalRGB, vec3(0.299, 0.587, 0.114));
                    float redLift = u_redBias * strength * smoothstep(0.15, 0.85, 1.0 - lumaOut);
                    finalRGB.r = clamp(finalRGB.r + redLift, 0.0, 1.0);
                    finalRGB = mix(finalRGB, u_fogColor, u_fogAmt * strength);
                    finalRGB = mix(finalRGB, finalRGB, 0.06 * strength); // detailMix
                }
            }

            // 3. Apply Poison Tint (Sickly Muddy Green)
            if (u_poisonStrength > 0.001) {
                vec3 sicklyGreen = vec3(0.22, 0.42, 0.08);
                vec3 multiplied = finalRGB * sicklyGreen * 1.5;
                finalRGB = mix(finalRGB, multiplied, u_poisonStrength * 0.85);
                finalRGB.g += u_poisonStrength * 0.06 * (1.0 - u_poisonStrength * 0.5);
            }

            // 4. Apply Chill Tint (Blue Filter)
            if (u_chillStrength > 0.001) {
                vec3 chillColor = vec3(0.1, 0.35, 1.0);
                vec3 tinted = finalRGB * chillColor * 2.1;
                finalRGB = mix(finalRGB, tinted, u_chillStrength * 0.7);
            }

            // 5. Apply Time Stop Grayscale
            float tsMask = 1.0;
            if (u_ts_active) {
                float dist = distance(sc, u_ts_center);
                float edge = smoothstep(u_ts_radius, u_ts_radius + u_ts_softness, dist);
                tsMask = 1.0 - edge;
            }
            float grayAmt = u_grayscale * tsMask;
            if (grayAmt > 0.001) {
                float gray = dot(finalRGB, vec3(0.299, 0.587, 0.114));
                finalRGB = mix(finalRGB, vec3(gray), grayAmt);
            }

            return vec4(finalRGB, texel.a) * color;
        }
    ]]
    _unitColorSwapShader = love.graphics.newShader(code)
    return _unitColorSwapShader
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

local _prismFoilShader
local function getPrismFoilShader()
    if _prismFoilShader then return _prismFoilShader end
    local code = [[
    extern number u_time;
    extern number u_alpha;
    extern vec2   u_dir;
    extern number u_cycle;
    extern number u_scale;
    extern number u_grainScale;
    extern number u_grainAmp;
    extern number u_filmFreq;
    extern number u_filmAmp;
    extern number u_specular;
    extern number u_fresnelPow;
    extern vec4   u_frameUV;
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
      vec4 base = Texel(tex, tc) * color;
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
      vec3 colWide = palette(u,
        vec3(0.52), vec3(0.12), vec3(1.0), vec3(0.00, 0.33, 0.66)
      );
      vec3 foil = mix(colWide, colBP, clamp(u_mixBP, 0.0, 1.0));

      float band = 0.5 + 0.5 * sin(6.28318 * (u * 0.05 + v * 0.03));
      float fres = pow(0.5 + 0.5 * sin(6.28318 * v * 0.10), max(1.0, u_fresnelPow));
      float spec = u_specular * band * (0.2 + 0.8 * fres) * 0.15;

      float grainMul = 1.0 + u_grainAmp * (grain * 0.15 - 0.03);
      vec3 outRGB = foil * grainMul + spec;

      float diag = tcL.x + tcL.y;
      float sweepPos = fract(u_time / max(u_cycle, 0.001)) * 2.0;
      float d = abs(diag - sweepPos);
      d = min(d, abs(diag - (sweepPos + 2.0)));
      d = min(d, abs(diag - (sweepPos - 2.0)));
      float width = 0.22;
      float sweep = 1.0 - smoothstep(0.0, width, d);
      sweep = sweep * sweep;
      float hue = diag * 0.35 + (u_time / max(u_cycle, 0.001)) * 0.9;
      vec3 sweepCol = 0.5 + 0.5 * vec3(
        cos(6.28318 * (hue + 0.00)),
        cos(6.28318 * (hue + 0.33)),
        cos(6.28318 * (hue + 0.66))
      );
      sweepCol = mix(sweepCol, vec3(1.0), 0.78);
      sweepCol = clamp(sweepCol * 1.45, 0.0, 1.0);
      float sweepGain = 1.35;
      float w = clamp((0.45 - alpha) / 0.30, 0.0, 1.0);
      float sweepAlphaBoost = mix(1.0, 1.0 / max(alpha, 0.030), w);
      outRGB += sweepCol * sweep * sweepGain * sweepAlphaBoost * 1.60;
      float Y = dot(outRGB, vec3(0.2126, 0.7152, 0.0722));
      outRGB = mix(vec3(Y), outRGB, max(0.0, u_saturation));
      outRGB *= max(0.0, u_colorGain);
      return vec4(outRGB, alpha);
    }
  ]]
    _prismFoilShader = love.graphics.newShader(code)
    return _prismFoilShader
end

-- Legendary diagonal highlight sweep ONLY (no rainbow foil base).
-- Uses the same sweep math as the prism foil shader's diagonal gloss band,
-- but outputs only the highlight with a legendary-tinted color.
local _legendarySweepShader
local function getLegendarySweepShader()
    if _legendarySweepShader then return _legendarySweepShader end
    local code = [[
    extern number u_time;
    extern number u_alpha;
    extern number u_cycle;
    extern vec4   u_frameUV; // {minU,minV,sizeU,sizeV}
    extern vec3   u_tint;    // legendary highlight color
    extern number u_width;   // band thickness (in frame-local UV)
    extern number u_gain;    // overall strength

    vec4 effect(vec4 color, Image tex, vec2 tc, vec2 sc){
      vec4 base = Texel(tex, tc) * color;
      if (base.a <= 0.001) return vec4(0.0);
      float a = clamp(u_alpha, 0.0, 1.0) * base.a;
      if (a <= 0.0) return vec4(0.0);

      // Local sprite-space UV (0..1 inside the current frame)
      vec2 tcL = tc;
      if (u_frameUV.z > 0.0 && u_frameUV.w > 0.0){
        tcL = (tc - u_frameUV.xy) / u_frameUV.zw;
        tcL = clamp(tcL, 0.0, 1.0);
      }

      float diag = tcL.x + tcL.y; // 0..2
      float sweepPos = fract(u_time / max(u_cycle, 0.001)) * 2.0;
      float d = abs(diag - sweepPos);
      d = min(d, abs(diag - (sweepPos + 2.0)));
      d = min(d, abs(diag - (sweepPos - 2.0)));
      float width = max(0.001, u_width);
      float sweep = 1.0 - smoothstep(0.0, width, d);
      sweep = sweep * sweep;

      // Match prism sweep behavior under ('add','alphamultiply'):
      // - RGB carries the highlight; alpha stays as the overlay alpha.
      // - Let alphamultiply handle premultiplication.
      float gain = max(0.0, u_gain);
      vec3 outRGB = u_tint * (sweep * gain);
      return vec4(outRGB, a);
    }
  ]]
    _legendarySweepShader = love.graphics.newShader(code)
    return _legendarySweepShader
end

-- Legendary warm foil overlay (orange/yellow) on top of the sprite.
-- Intentionally mirrors prism foil brightness controls and motion timing,
-- but keeps the colorway in a warm metallic range.
local _legendaryFoilShader
local function getLegendaryFoilShader()
    if _legendaryFoilShader then return _legendaryFoilShader end
    local code = [[
    extern number u_time;
    extern number u_alpha;
    extern vec2   u_dir;
    extern number u_cycle;
    extern number u_scale;
    extern number u_grainScale;
    extern number u_grainAmp;
    extern number u_filmFreq;
    extern number u_filmAmp;
    extern number u_specular;
    extern number u_fresnelPow;
    extern vec4   u_frameUV;
    extern number u_colorGain;
    extern number u_saturation;
    extern number u_mixBP;
    extern number u_pulseAmp;
    extern number u_pulseHz;
    extern number u_pulseSharpness;
    extern number u_pulseMin;

    vec3 palette(float x, vec3 a, vec3 b, vec3 c, vec3 d){
      return a + b * cos(6.28318 * (c * x + d));
    }

    float hash(vec2 p){
      return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
    }

    vec4 effect(vec4 color, Image tex, vec2 tc, vec2 sc){
      vec4 base = Texel(tex, tc) * color;
      if (base.a <= 0.001) return vec4(0.0);
      float alpha = clamp(u_alpha, 0.0, 1.0) * base.a;
      if (alpha <= 0.0) return vec4(0.0);

      // Pulse multiplier for the base foil only.
      // IMPORTANT: do NOT pulse the output alpha under ('add','alphamultiply'),
      // because that would also scale the diagonal sweep (user requested sweep stays stable).
      float pulseMul = 1.0;
      float hz = max(0.0, u_pulseHz);
      float amp = clamp(u_pulseAmp, 0.0, 1.0);
      if (hz > 0.0 && amp > 0.0) {
        float s = 0.5 + 0.5 * sin(6.28318 * (u_time * hz));
        float sharp = max(0.5, u_pulseSharpness);
        float shaped = pow(s, sharp);
        float minMul = clamp(u_pulseMin, 0.0, 1.0);
        pulseMul = mix(minMul, 1.0 + amp, shaped);
      }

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

      // Warm metallic foil palettes (gold -> amber). u_mixBP biases towards the brighter/yellower set.
      float tWarm = 0.5 + 0.5 * sin(6.28318 * ((u_time / max(u_cycle, 0.001)) * 0.55 + v * 0.22));
      float warmBias = clamp(u_mixBP + (tWarm - 0.5) * 0.48, 0.0, 1.0);
      float xWarm = x + (tWarm - 0.5) * 0.35;
      float uWarm = u + (tWarm - 0.5) * 0.22;
      vec3 colAmber = palette(xWarm,
        vec3(0.72, 0.46, 0.16),
        vec3(0.20, 0.16, 0.10),
        vec3(1.00, 1.00, 1.00),
        vec3(0.05, 0.08, 0.12)
      );
      vec3 colGold = palette(uWarm,
        vec3(0.80, 0.62, 0.22),
        vec3(0.18, 0.12, 0.06),
        vec3(1.00, 1.00, 1.00),
        vec3(0.00, 0.04, 0.08)
      );
      vec3 foil = mix(colAmber, colGold, warmBias);

      float band = 0.5 + 0.5 * sin(6.28318 * (u * 0.05 + v * 0.03));
      float fres = pow(0.5 + 0.5 * sin(6.28318 * v * 0.10), max(1.0, u_fresnelPow));
      float spec = u_specular * band * (0.2 + 0.8 * fres) * 0.10;

      float grainMul = 1.0 + u_grainAmp * (grain * 0.15 - 0.03);
      vec3 baseRGB = (foil * grainMul + spec) * pulseMul;

      // Diagonal highlight sweep, warm-only.
      float diag = tcL.x + tcL.y;
      float sweepPos = fract(u_time / max(u_cycle, 0.001)) * 2.0;
      float d = abs(diag - sweepPos);
      d = min(d, abs(diag - (sweepPos + 2.0)));
      d = min(d, abs(diag - (sweepPos - 2.0)));
      float width = 0.22;
      float sweep = 1.0 - smoothstep(0.0, width, d);
      sweep = sweep * sweep;
      float hue = diag * 0.35 + (u_time / max(u_cycle, 0.001)) * 0.9;
      float k = 0.5 + 0.5 * cos(6.28318 * hue);
      float k2 = clamp(k * 0.75 + tWarm * 0.25, 0.0, 1.0);
      vec3 sweepCol = mix(vec3(1.0, 0.82, 0.34), vec3(1.0, 0.98, 0.68), k2);
      // Brighter sweep coloration (keep warm tone but significantly more readable)
      float whiteLift = 0.78 + 0.18 * tWarm;
      sweepCol = mix(sweepCol, vec3(1.0), clamp(whiteLift, 0.0, 0.98));
      sweepCol = clamp(sweepCol * 1.45, 0.0, 1.0);
      float sweepGain = 1.35;
      // Under ('add','alphamultiply') the source RGB is multiplied by alpha.
      // Compensate so the sweep stays visible even when overlay alpha is low.
      // Make the sweep less transparent: compensate more aggressively only when alpha is low.
      float w = clamp((0.45 - alpha) / 0.30, 0.0, 1.0);
      float sweepAlphaBoost = mix(1.0, 1.0 / max(alpha, 0.030), w);
      vec3 sweepRGB = sweepCol * sweep * sweepGain * sweepAlphaBoost * 1.60;

      // Apply color controls/dimming to the base foil, but keep the sweep independent
      // so it doesn't get washed out by finalMul/pulse tuning.
      float Y = dot(baseRGB, vec3(0.2126, 0.7152, 0.0722));
      baseRGB = mix(vec3(Y), baseRGB, max(0.0, u_saturation));
      baseRGB *= max(0.0, u_colorGain);
      baseRGB *= 0.82;

      // Desaturate sweep as well if u_saturation is 0 (Time Stop case)
      float sY = dot(sweepRGB, vec3(0.2126, 0.7152, 0.0722));
      sweepRGB = mix(vec3(sY), sweepRGB, max(0.0, u_saturation));

      vec3 outRGB = baseRGB + sweepRGB;
      return vec4(outRGB, alpha);
    }
  ]]
    _legendaryFoilShader = love.graphics.newShader(code)
    return _legendaryFoilShader
end

-- Grade-tinted foil overlay (advanced/rare): same motion/pulse feel as legendary,
-- but with a per-grade colorway.
local _tintedFoilShader
local function getTintedFoilShader()
    if _tintedFoilShader then return _tintedFoilShader end
    local code = [[
    extern number u_time;
    extern number u_alpha;
    extern vec2   u_dir;
    extern number u_cycle;
    extern number u_scale;
    extern number u_grainScale;
    extern number u_grainAmp;
    extern number u_filmFreq;
    extern number u_filmAmp;
    extern number u_specular;
    extern number u_fresnelPow;
    extern vec4   u_frameUV;
    extern number u_colorGain;
    extern number u_saturation;
    extern number u_pulseAmp;
    extern number u_pulseHz;
    extern number u_pulseSharpness;
    extern number u_pulseMin;
    extern number u_sweepEnable;
    extern vec3   u_tintLo;
    extern vec3   u_tintHi;
    extern vec3   u_sweepLo;
    extern vec3   u_sweepHi;

    float hash(vec2 p){
      return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
    }

    vec4 effect(vec4 color, Image tex, vec2 tc, vec2 sc){
      vec4 base = Texel(tex, tc) * color;
      if (base.a <= 0.001) return vec4(0.0);
      float alpha = clamp(u_alpha, 0.0, 1.0) * base.a;
      if (alpha <= 0.0) return vec4(0.0);

      // Pulse multiplier for the base foil only (sweep must stay stable).
      float pulseMul = 1.0;
      float hz = max(0.0, u_pulseHz);
      float amp = clamp(u_pulseAmp, 0.0, 1.0);
      if (hz > 0.0 && amp > 0.0) {
        float s = 0.5 + 0.5 * sin(6.28318 * (u_time * hz));
        float sharp = max(0.5, u_pulseSharpness);
        float shaped = pow(s, sharp);
        float minMul = clamp(u_pulseMin, 0.0, 1.0);
        pulseMul = mix(minMul, 1.0 + amp, shaped);
      }

      vec2 dir = normalize(u_dir);
      vec2 ortho = vec2(-dir.y, dir.x);

      // Frame-local UV (stable in spritesheets)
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

      // Subtle per-grade hue drift between two tints.
      float t = 0.5 + 0.5 * sin(6.28318 * (x * 0.08 + v * 0.03));
      vec3 foil = mix(u_tintLo, u_tintHi, t);

      float band = 0.5 + 0.5 * sin(6.28318 * (u * 0.05 + v * 0.03));
      float fres = pow(0.5 + 0.5 * sin(6.28318 * v * 0.10), max(1.0, u_fresnelPow));
      float spec = u_specular * band * (0.2 + 0.8 * fres) * 0.10;

      float grainMul = 1.0 + u_grainAmp * (grain * 0.15 - 0.03);
      vec3 baseRGB = (foil * grainMul + spec) * pulseMul;

      // Diagonal highlight sweep (match legendary visibility)
      float tSweep = 0.5 + 0.5 * sin(6.28318 * ((u_time / max(u_cycle, 0.001)) * 0.55 + v * 0.22));
      float diag = tcL.x + tcL.y;
      float sweepPos = fract(u_time / max(u_cycle, 0.001)) * 2.0;
      float d = abs(diag - sweepPos);
      d = min(d, abs(diag - (sweepPos + 2.0)));
      d = min(d, abs(diag - (sweepPos - 2.0)));
      float width = 0.22;
      float sweep = 1.0 - smoothstep(0.0, width, d);
      sweep = sweep * sweep;

      float hue = diag * 0.35 + (u_time / max(u_cycle, 0.001)) * 0.9;
      float k = 0.5 + 0.5 * cos(6.28318 * hue);
      float k2 = clamp(k * 0.75 + tSweep * 0.25, 0.0, 1.0);
      vec3 sweepCol = mix(u_sweepLo, u_sweepHi, k2);
      float whiteLift = 0.78 + 0.18 * tSweep;
      sweepCol = mix(sweepCol, vec3(1.0), clamp(whiteLift, 0.0, 0.98));
      sweepCol = clamp(sweepCol * 1.45, 0.0, 1.0);

      float sweepGain = 1.35;
      float w = clamp((0.45 - alpha) / 0.30, 0.0, 1.0);
      float sweepAlphaBoost = mix(1.0, 1.0 / max(alpha, 0.030), w);
      vec3 sweepRGB = sweepCol * sweep * sweepGain * sweepAlphaBoost * 1.60;
      sweepRGB *= clamp(u_sweepEnable, 0.0, 1.0);

      // Apply color controls to base only; keep sweep independent.
      float Y = dot(baseRGB, vec3(0.2126, 0.7152, 0.0722));
      baseRGB = mix(vec3(Y), baseRGB, max(0.0, u_saturation));
      baseRGB *= max(0.0, u_colorGain);
      baseRGB *= 0.82;

      // Desaturate sweep as well if u_saturation is 0 (Time Stop case)
      float sY = dot(sweepRGB, vec3(0.2126, 0.7152, 0.0722));
      sweepRGB = mix(vec3(sY), sweepRGB, max(0.0, u_saturation));

      vec3 outRGB = baseRGB + sweepRGB;
      return vec4(outRGB, alpha);
    }
  ]]
    _tintedFoilShader = love.graphics.newShader(code)
    return _tintedFoilShader
end

-- Prismatic silhouette glow for prism units (outside the sprite alpha).
local _prismGlowShader
local function getPrismGlowShader()
    if _prismGlowShader then return _prismGlowShader end
    local code = [[
    extern vec2  texelStep;    // 1 screen pixel in texture coords
    extern float threshold;    // alpha threshold for silhouette
    extern float radiusPx;     // blur radius
    extern vec4  u_frameUV;    // minU, minV, sizeU, sizeV
    extern float u_time;       // seconds
    extern float u_alpha;      // overall glow strength
    extern vec2  u_dir;        // drift direction
    extern float u_cycle;      // seconds per cycle
    extern float u_scale;      // spatial scale
    extern float u_colorGain;  // overall color gain
    extern float u_saturation; // saturation multiplier
    extern float u_mixBP;      // bias towards blue-purple palette

    vec3 palette(float x, vec3 a, vec3 b, vec3 c, vec3 d){
      return a + b * cos(6.28318 * (c * x + d));
    }

    float sampleA(Image tex, vec2 tc) {
      vec2 uvMin = u_frameUV.xy;
      vec2 uvMax = u_frameUV.xy + u_frameUV.zw;
      vec2 pad = texelStep * 0.5;
      vec2 c = clamp(tc, uvMin + pad, uvMax - pad);
      return Texel(tex, c).a;
    }

    vec4 effect(vec4 color, Image tex, vec2 tc, vec2 sc) {
      float a0 = sampleA(tex, tc);
      if (a0 > threshold) return vec4(0.0); // draw only outside silhouette

      float total = 0.0;
      float totalWeight = 0.0;

      // Use 3 rings with 12 directions each, staggered angles for smoother coverage
      float rings = 3.0;
      float directions = 12.0;
      float stepRad = 6.28318 / directions;

      for (float r = 1.0; r <= rings; r += 1.0) {
        float dist = r / rings;
        float w = 1.0 - (dist * 0.5);
        float angleOffset = r * 0.5;

        for (float i = 0.0; i < 6.28318; i += stepRad) {
          float angle = i + angleOffset;
          vec2 dir = vec2(cos(angle), sin(angle));
          total += sampleA(tex, tc + dir * texelStep * radiusPx * dist) * w;
          totalWeight += w;
        }
      }

      float alpha = total / totalWeight;
      // Increase contrast by steepening the smoothstep curve
      // smoothstep(0.1, 0.8, ...) cuts off low values and saturates high values earlier
      alpha = smoothstep(0.1, 0.8, alpha * 3.0);

      // Local UV (0..1 in the current frame) for stable prismatic color.
      vec2 tcL = tc;
      if (u_frameUV.z > 0.0 && u_frameUV.w > 0.0){
        tcL = (tc - u_frameUV.xy) / u_frameUV.zw;
        tcL = clamp(tcL, 0.0, 1.0);
      }

      vec2 dir = normalize(u_dir);
      if (length(dir) < 0.001) dir = vec2(0.94, 0.34);
      vec2 ortho = vec2(-dir.y, dir.x);

      float u = dot(tcL, dir) * u_scale + (u_time / max(u_cycle, 0.001));
      float v = dot(tcL, ortho) * u_scale;

      vec3 colBP = palette(u,
        vec3(0.55, 0.50, 0.58),
        vec3(0.25, 0.20, 0.28),
        vec3(1.00, 1.00, 1.00),
        vec3(0.10, 0.43, 0.78)
      );
      vec3 colWide = palette(u,
        vec3(0.52), vec3(0.12), vec3(1.0), vec3(0.00, 0.33, 0.66)
      );
      vec3 outRGB = mix(colWide, colBP, clamp(u_mixBP, 0.0, 1.0));

      float Y = dot(outRGB, vec3(0.2126, 0.7152, 0.0722));
      outRGB = mix(vec3(Y), outRGB, max(0.0, u_saturation));
      outRGB *= max(0.0, u_colorGain);

      float pulse = 0.92 + 0.08 * sin(u_time * 2.2);
      float aOut = clamp(u_alpha, 0.0, 1.0) * alpha * pulse;
      return vec4(outRGB, aOut);
    }
  ]]
    _prismGlowShader = love.graphics.newShader(code)
    return _prismGlowShader
end

-- True outer-glow around the exact sprite silhouette.
-- Important: clamp neighbor sampling to the quad UV rect to avoid sampling adjacent frames.
local _gradeGlowShader
local function getGradeGlowShader()
    if _gradeGlowShader then return _gradeGlowShader end
    local code = [[
    extern vec2 texelStep;    // 1 screen pixel in texture coords
    extern vec4 glowColor;    // RGB + intensity alpha
    extern float threshold;   // alpha threshold for silhouette
    extern float radiusPx;    // Blur radius
    extern vec4 u_frameUV;    // minU, minV, sizeU, sizeV
    extern float u_time;      // For pulsing

    float sampleA(Image tex, vec2 tc) {
      vec2 uvMin = u_frameUV.xy;
      vec2 uvMax = u_frameUV.xy + u_frameUV.zw;
      vec2 pad = texelStep * 0.5;
      vec2 c = clamp(tc, uvMin + pad, uvMax - pad);
      return Texel(tex, c).a;
    }

    vec4 effect(vec4 color, Image tex, vec2 tc, vec2 sc) {
      float a0 = sampleA(tex, tc);
      // Only draw glow OUTSIDE the sprite.
      if (a0 > threshold) return vec4(0.0);

      float total = 0.0;
      float totalWeight = 0.0;

      // Use 3 rings with 12 directions each, staggered angles for smoother coverage
      // This reduces the "starburst" or "pixelated" look of the glow
      float rings = 3.0;
      float directions = 12.0;
      float stepRad = 6.28318 / directions;

      for (float r = 1.0; r <= rings; r += 1.0) {
        float dist = r / rings;
        // Weight falls off with distance
        float w = 1.0 - (dist * 0.5);

        // Rotate each ring slightly to interleave samples
        float angleOffset = r * 0.5;

        for (float i = 0.0; i < 6.28318; i += stepRad) {
          float angle = i + angleOffset;
          vec2 dir = vec2(cos(angle), sin(angle));
          total += sampleA(tex, tc + dir * texelStep * radiusPx * dist) * w;
          totalWeight += w;
        }
      }

      // Normalize
      float alpha = total / totalWeight;

      // Soften the curve to make it look like a glow rather than a hard outline
      // smoothstep(min, max, x) -> smooth transition
      // Increased multiplier and adjusted range for higher contrast
      alpha = smoothstep(0.1, 0.9, alpha * 3.0);

      // Subtle pulse
      float pulse = 0.9 + 0.1 * sin(u_time * 3.0);

      return vec4(glowColor.rgb, glowColor.a * alpha * pulse);
    }
  ]]
    _gradeGlowShader = love.graphics.newShader(code)
    return _gradeGlowShader
end

local function getFrameUV(image, quad)
    if not (image and quad) then return { 0, 0, 0, 0 } end
    local iw, ih = image:getWidth(), image:getHeight()
    local qx, qy, qw, qh = quad:getViewport()
    local minU = (iw > 0) and (qx / iw) or 0
    local minV = (ih > 0) and (qy / ih) or 0
    local sizeU = (iw > 0) and (qw / iw) or 0
    local sizeV = (ih > 0) and (qh / ih) or 0
    return { minU, minV, sizeU, sizeV }
end

local _whitePixel
local function getWhitePixel()
    if _whitePixel then return _whitePixel end
    if love and love.image and love.image.newImageData then
        local id = love.image.newImageData(1, 1)
        id:setPixel(0, 0, 1, 1, 1, 1)
        _whitePixel = love.graphics.newImage(id)
        _whitePixel:setFilter('nearest', 'nearest')
    end
    return _whitePixel
end

-- God Ray Shader for class select sunlight
local _godRayShader
local function getGodRayShader()
    if _godRayShader then return _godRayShader end
    local code = [[
      extern number time;
      extern vec4 rayColor;
      extern number density; // Number of rays
      extern number speed;   // Rotation speed
    extern number pixelSize; // Pixelation factor
    extern number pixelBlend; // 0 = blocky, 1 = smooth

      vec4 effect(vec4 color, Image tex, vec2 tc, vec2 sc) {
          // Subtle pixelation blended with smooth UV
          vec2 p_tc = floor(tc * pixelSize) / pixelSize;
          vec2 uvc = mix(p_tc, tc, pixelBlend);

          // Adjust UV to squash vertically and enlarge effect
          vec2 uv = (uvc - 0.5) * 1.8;
          uv.y *= 1.6; // Mild vertical squash

          // Convert to polar
          float angle = atan(uv.y, uv.x);
          float dist = length(uv);

          // Rotation
          float rotAngle = angle + time * speed;

          // Soft, thicker rays
          float rayValue = 0.5 + 0.5 * sin(rotAngle * density);
          float ray = smoothstep(0.20, 0.85, rayValue);

          // Radial fade for natural falloff (no hard boundary)
          float fade = exp(-dist * dist * 1.8);

          // ADDITIVE BLENDING SIMULATION: Boost the output color significantly
          // This ensures it glows and stays bright even against dark backgrounds
          vec4 finalColor = rayColor * ray * fade * 1.4;
          finalColor.a = rayColor.a * ray * fade;

          return finalColor;
      }
    ]]
    _godRayShader = love.graphics.newShader(code)
    return _godRayShader
end

function M.drawClassSelectSunlight(x, y, scale, alpha, time)
    local sh = getGodRayShader()
    if not sh or alpha <= 0 then return end
    local wp = getWhitePixel()
    if not wp then return end

    local oldBlend, oldAlpha = love.graphics.getBlendMode()
    love.graphics.setBlendMode("add", "alphamultiply")
    love.graphics.setShader(sh)

    -- Sized for modal background
    local baseSize = 130 * scale
    sh:send("time", time or love.timer.getTime())
    sh:send("rayColor", { 1, 0.9, 0.4, alpha }) -- Golden sunlight
    sh:send("density", 7.0)
    sh:send("speed", 0.30)
    sh:send("pixelSize", 512.0)
    sh:send("pixelBlend", 0.6)

    -- The shader uses UV 0-1, so draw a textured quad centered at x,y
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.draw(wp, x, y, 0, baseSize, baseSize, 0.5, 0.5)

    love.graphics.setShader()
    love.graphics.setBlendMode(oldBlend, oldAlpha)
end

function M.drawClassCardUnitEffects(ui, ru, image, quad, x, y, sx, sy, alpha)
    if not (image and quad) then return end
    local grade = (ru and ru.grade) or 'normal'
    if grade == 'legend' or grade == 'l' then grade = 'legendary' end
    local isPrism = (ru and ru.jackpot5th == true) or (grade == 'prism')
    local now = love.timer.getTime()
    local sym = ru and ru.sym
    local cardAlpha = alpha or 1
    if cardAlpha <= 0.01 then return end

    -- Silhouette glow by grade
    do
        local iw, ih = image:getWidth(), image:getHeight()
        local texelStepX = 1.0 / (math.max(1, iw) * math.max(0.001, math.abs(sx)))
        local texelStepY = 1.0 / (math.max(1, ih) * math.max(0.001, math.abs(sy)))
        local frameUV = getFrameUV(image, quad)
        if isPrism then
            local sh = getPrismGlowShader()
            if sh then
                local cfg = (ui and ui.battle and (ui.battle.jackpotFoil or ui.battle.jackpotRainbow)) or {}
                local ang = ((cfg.angleDeg or 20) * math.pi / 180)
                local dirx, diry = math.cos(ang), math.sin(ang)
                local cycleSec = (cfg.cycleSec or 4.0)
                love.graphics.setShader(sh)
                sh:send('texelStep', { texelStepX, texelStepY })
                sh:send('threshold', 0.01)
                sh:send('radiusPx', 3.0)
                sh:send('u_frameUV', frameUV)
                sh:send('u_time', now)
                sh:send('u_alpha', 0.92 * cardAlpha)
                sh:send('u_dir', { dirx, diry })
                sh:send('u_cycle', cycleSec)
                sh:send('u_scale', (cfg.scale or 2.5))
                sh:send('u_colorGain', 1.25)
                sh:send('u_saturation', 1.60)
                sh:send('u_mixBP', (cfg.mixBP or 0.55) * 0.30)
                love.graphics.setColor(1, 1, 1, 1)
                love.graphics.draw(image, quad, x, y, 0, sx, sy)
                love.graphics.setShader()
            end
        else
            local col, baseGlowAlpha
            if grade == 'advanced' then
                col, baseGlowAlpha = { 0.32, 0.68, 0.42 }, 0.85
            elseif grade == 'rare' then
                col, baseGlowAlpha = { 0.24, 0.48, 0.76 }, 0.85
            elseif grade == 'legendary' then
                col, baseGlowAlpha = { 0.79, 0.60, 0.12 }, 0.85
            end
            if col then
                local sh = getGradeGlowShader()
                if sh then
                    love.graphics.setShader(sh)
                    sh:send('texelStep', { texelStepX, texelStepY })
                    sh:send('glowColor', { col[1], col[2], col[3], (baseGlowAlpha or 0.85) * cardAlpha })
                    sh:send('threshold', 0.01)
                    sh:send('radiusPx', 3.0)
                    sh:send('u_frameUV', frameUV)
                    sh:send('u_time', now)
                    love.graphics.setColor(1, 1, 1, 1)
                    love.graphics.draw(image, quad, x, y, 0, sx, sy)
                    love.graphics.setShader()
                end
            end
        end
    end

    -- Base sprite: keep original sprite colors on promotion cards.
    do
        love.graphics.setColor(1, 1, 1, cardAlpha)
        love.graphics.draw(image, quad, x, y, 0, sx, sy)
        love.graphics.setColor(1, 1, 1, 1)
    end

    -- Grade foil/filter overlay
    do
        local cfg = (ui and ui.battle and (ui.battle.legendaryFoil or ui.battle.jackpotFoil or ui.battle.jackpotRainbow)) or
            {}
        local sh
        if isPrism then
            sh = getPrismFoilShader()
        elseif grade == 'legendary' then
            sh = getLegendaryFoilShader()
        elseif grade == 'advanced' or grade == 'rare' then
            sh = getTintedFoilShader()
        end
        if sh then
            local frameUV = getFrameUV(image, quad)
            local ang = ((cfg.angleDeg or 20) * math.pi / 180)
            local dirx, diry = math.cos(ang), math.sin(ang)
            local cycleSec = (cfg.cycleSec or 4.0)
            local oldBlend, oldAlphaMode = love.graphics.getBlendMode()
            love.graphics.setShader(sh)
            sh:send('u_time', now)
            sh:send('u_alpha', ((cfg.alpha ~= nil) and cfg.alpha or 0.20) * cardAlpha)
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
            sh:send('u_frameUV', frameUV)
            if sh:hasUniform('u_mixBP') then
                sh:send('u_mixBP', (cfg.mixBP or 0.55))
            end
            if grade == 'advanced' or grade == 'rare' then
                local lo, hi, sweepLo, sweepHi
                if grade == 'advanced' then
                    lo, hi = { 0.32, 0.68, 0.42 }, { 0.65, 0.92, 0.70 }
                    sweepLo, sweepHi = { 0.55, 0.90, 0.70 }, { 0.85, 1.00, 0.90 }
                else
                    lo, hi = { 0.24, 0.48, 0.76 }, { 0.55, 0.78, 1.00 }
                    sweepLo, sweepHi = { 0.45, 0.70, 0.95 }, { 0.80, 0.95, 1.00 }
                end
                sh:send('u_tintLo', lo)
                sh:send('u_tintHi', hi)
                sh:send('u_sweepLo', sweepLo)
                sh:send('u_sweepHi', sweepHi)
                sh:send('u_pulseAmp', 0.0)
                sh:send('u_pulseHz', 0.0)
                sh:send('u_pulseSharpness', 2.0)
                sh:send('u_pulseMin', 0.65)
                sh:send('u_sweepEnable', 1.0)
            end
            love.graphics.setColor(1, 1, 1, cardAlpha)
            if oldAlphaMode ~= nil then
                love.graphics.setBlendMode('add', 'alphamultiply')
            else
                love.graphics.setBlendMode('add')
            end
            love.graphics.draw(image, quad, x, y, 0, sx, sy)
            love.graphics.setShader()
            if oldAlphaMode ~= nil then
                love.graphics.setBlendMode(oldBlend, oldAlphaMode)
            else
                love.graphics.setBlendMode(oldBlend)
            end
            love.graphics.setColor(1, 1, 1, 1)
        end
    end
end

-- Expose shader getters for render.lua to use
M.getUnitColorSwapShader = getUnitColorSwapShader
M.getPrismFoilShader = getPrismFoilShader
M.getSilhouetteShader = getSilhouetteShader
M.getLegendarySweepShader = getLegendarySweepShader
M.getLegendaryFoilShader = getLegendaryFoilShader
M.getTintedFoilShader = getTintedFoilShader
M.getPrismGlowShader = getPrismGlowShader
M.getGradeGlowShader = getGradeGlowShader

function M.addOverdriveEffect(x, y)
    if not x or not y then return end
    table.insert(_itemEffects, { type = 'slice', x = x, y = y, t = 0, dur = 0.3 })
end

function M.addSoulExtractEffect(x, y)
    if not x or not y then return end
    table.insert(_itemEffects, { type = 'soul_extract', x = x, y = y, t = 0, dur = 0.4 })
end

function M.addKnockbackEffect(x, y)
    if not x or not y then return end
    table.insert(_itemEffects, { type = 'knockback', x = x, y = y, t = 0, dur = 0.35 })
end

function M.addBashEffect(x, y)
    if not x or not y then return end
    table.insert(_itemEffects, { type = 'bash', x = x, y = y, t = 0, dur = 0.3 })
end

function M.addPoisonTickEffect(x, y)
    if not x or not y then return end
    table.insert(_itemEffects, { type = 'poison_tick', x = x, y = y, t = 0, dur = 0.35 })
end

function M.addBleedSlashEffect(x, y)
    if not x or not y then return end
    table.insert(_itemEffects, { type = 'bleed_slash', x = x, y = y, t = 0, dur = 0.3 })
end

function M.addBleedTickEffect(x, y)
    if not x or not y then return end
    table.insert(_itemEffects, { type = 'bleed_tick', x = x, y = y, t = 0, dur = 0.4 })
end

function M.addRuinTickEffect(x, y)
    if not x or not y then return end
    table.insert(_itemEffects, { type = 'ruin_tick', x = x, y = y, t = 0, dur = 0.50 })
end

function M.addBloodSurgeHitEffect(enemy)
    if not enemy then return end
    -- x: HP bar center, y: HP bar top (so VFX appears above the bar)
    -- _hpBarY/_hpBarX are cached by render.lua each frame; fall back to unit position if not yet set
    local x = enemy._hpBarX or enemy.x or 0
    local y = enemy._hpBarY and (enemy._hpBarY - 6) or ((enemy.y or 0) - 20)
    table.insert(_itemEffects, { type = 'blood_surge_hit', x = x, y = y, t = 0, dur = 0.28 })
end

function M.addBloodPriceTickEffect(unit)
    if not unit then return end
    local x = unit._hpBarX or unit.x or 0
    local y = unit._hpBarY and (unit._hpBarY - 6) or ((unit.y or 0) - 20)
    table.insert(_itemEffects, { type = 'blood_price_tick', x = x, y = y, t = 0, dur = 0.26 })
end

function M.addBloodMistBurst(x, y, scale)
    if x == nil or y == nil then return end
    table.insert(_itemEffects, { type = 'blood_mist', x = x, y = y, t = 0, dur = 0.22, s = scale or 1.0 })
end

function M.addBloodAxeTrail(x, y, dir)
    if x == nil or y == nil then return end
    table.insert(_itemEffects, { type = 'blood_axe_trail', x = x, y = y, t = 0, dur = 0.28, dir = dir or 1 })
end

function M.addBloodPriceHitX(x, y, scale)
    if x == nil or y == nil then return end
    table.insert(_itemEffects, { type = 'blood_price_hit_x', x = x, y = y, t = 0, dur = 0.22, s = scale or 1.0 })
end

function M.addSlamHitEffect(x, y)
    if not x or not y then return end
    table.insert(_itemEffectsBehind, { type = 'slam_hit', x = x, y = y, t = 0, dur = 0.50 })
end

function M.addShockwaveEffect(x, y)
    if not x or not y then return end
    table.insert(_itemEffectsBehind, { type = 'shockwave_hit', x = x, y = y, t = 0, dur = 0.50 })
end

function M.addArcaneCoreEffect(x, y, dur)
    local e = {
        type = 'arcane_core',
        x = x,
        y = y,
        t = 0,
        dur = dur or 2.0,
        alive = true
    }
    table.insert(_itemEffectsBehind, e)
    return e
end

function M.addArcaneOrbEffect(x1, y1, x2, y2, target)
    local e = { type = 'arcane_orb', x1 = x1, y1 = y1, x2 = x2, y2 = y2, target = target, t = 0, dur = 0.80 }
    table.insert(_itemEffects, e)
    return e
end

function M.addArcaneExplodeEffect(x, y)
    table.insert(_itemEffects, { type = 'arcane_explode', x = x, y = y, t = 0, dur = 0.35 })
end

function M.addCrushingSlamHitEffect(x, y)
    if not x or not y then return end
    table.insert(_itemEffectsBehind, { type = 'crushing_slam_hit', x = x, y = y, t = 0, dur = 0.50 })
end

function M.addCrushingShockwaveEffect(x, y)
    if not x or not y then return end
    table.insert(_itemEffectsBehind, { type = 'crushing_shockwave_hit', x = x, y = y, t = 0, dur = 0.50 })
end

function M.addEarthquakeEffect(dur, floatDur)
    local c = const.vfx.earthquake
    _earthquakeDur = dur or c.duration
    _earthquakeFloatDur = floatDur or c.floatDuration or 1.2
    _earthquakeT = _earthquakeDur
    _earthquakeAmp = c.magnitude
end

function M.preDrawBattlefield(area, battlefield)
    if not battlefield then return end
    _currentBattlefield = battlefield
    _currentBattleArea = area
    local timeStopActive = (battlefield.timeStopT and battlefield.timeStopT > 0)
    local waveActive = timeStopActive or (_timeStopPhase and _timeStopPhase ~= 'idle')

    if waveActive then
        local sh = getGrayscaleShader()
        if sh then
            love.graphics.setShader(sh)
            sh:send('u_strength', 1.0)
            M.applyTimeStopWaveUniforms(sh, area, battlefield)
        end
    end

    if _earthquakeT > 0 then
        -- Shake occurs only during the initial impact (fist 0.8s of the 3.5s total)
        local shakeDur = 0.8
        local elapsed = _earthquakeDur - _earthquakeT
        local shakeProgress = math.max(0, 1 - (elapsed / shakeDur))
        local amp = _earthquakeAmp * shakeProgress

        love.graphics.push()
        if amp > 0 then
            -- Use noise for smoother, slower vibration instead of random jitter
            local time = love.timer.getTime() * 10 -- Frequency
            local dx = (love.math.noise(time, 10) * 2 - 1) * amp
            local dy = (love.math.noise(time, 20) * 2 - 1) * amp
            love.graphics.translate(dx, dy)
        end
    end
end

function M.drawEarthquakeAnimation(area)
    if _earthquakeT > 0 then
        local anim = Assets.backgrounds.earthquake
        if not anim then return end

        -- Animation progress (0.0 at start, 1.0 at end)
        local progress = 1 - (_earthquakeT / _earthquakeDur)

        -- Animation Timing Configuration (based on total duration)
        local animTime = 0.35 -- Duration for frames 1-7 in seconds
        local animFrac = animTime / _earthquakeDur

        -- Timing segments:
        -- [0, animFrac]: Forward (1 -> 7)
        -- [animFrac, 1 - animFrac]: Hold 7
        -- [1 - animFrac, 1]: Reverse (7 -> 1)

        local frameIdx = 7
        if progress < animFrac then
            -- Forward (1 to 7) at fixed speed
            frameIdx = math.floor(progress / animFrac * 6) + 1
        elseif progress > (1 - animFrac) then
            -- Reverse (7 to 1) at same fixed speed
            local revProgress = (1.0 - progress) / animFrac
            frameIdx = math.floor(revProgress * 6) + 1
        else
            -- Hold 7 (Long stay)
            frameIdx = 7
        end

        frameIdx = math.min(7, math.max(1, frameIdx))

        local img = anim[frameIdx]
        if img then
            local sx = area.w / img:getWidth()
            local sy = area.h / img:getHeight()

            love.graphics.setColor(1, 1, 1, 1)
            love.graphics.draw(img, area.x, area.y, 0, sx, sy)
        end
    end
end

function M.postDrawBattlefield()
    _currentBattlefield = nil
    _currentBattleArea = nil
    love.graphics.setShader()
    if _earthquakeT > 0 then
        love.graphics.pop()
    end
end

function M.addExplosionEffect(x, y, radius)
    if not x or not y then return end

    local dur = 0.64
    -- Try to fetch duration from asset metadata
    if Assets and Assets.projectiles and Assets.projectiles.ExplosionEffect then
        local p = Assets.projectiles.ExplosionEffect
        if p.frames and p.speed then
            dur = p.frames * p.speed
        end
    end

    table.insert(_itemEffects, {
        type = 'explosion',
        x = x,
        y = y,
        t = 0,
        dur = dur,
        radius = radius or 80
    })
end

function M.addAnnihilationEffect(x, y)
    if not x or not y then return end

    local dur = 0.6
    if Assets and Assets.projectiles and Assets.projectiles.FireCone then
        local p = Assets.projectiles.FireCone
        if p.frames and p.speed then
            dur = p.frames * p.speed
        end
    end

    table.insert(_itemEffects, {
        type = 'fire_cone',
        x = x,
        y = y,
        t = 0,
        dur = dur
    })
end

function M.addMeteorEffect(x, y)
    if not x or not y then return end

    local d1 = 1.3 -- Even slower fall dur (was 1.0)
    if Assets and Assets.projectiles and Assets.projectiles.MeteorFall then
        local p = Assets.projectiles.MeteorFall
        -- Animation plays across d1
    end
    local d2 = 0.5 -- default ground dur
    if Assets and Assets.projectiles and Assets.projectiles.MeteorGround then
        local p = Assets.projectiles.MeteorGround
        d2 = p.frames * p.speed
    end

    table.insert(_itemEffects, {
        type = 'meteor',
        x = x,
        y = y,
        t = 0,
        fallDur = d1,
        groundDur = d2,
        dur = d1 + d2
    })
end

function M.addLifestealEffect(tx, ty, sx, sy)
    if not tx or not ty or not sx or not sy then return end

    -- Generate randomized data for each of the 5 particles
    local pData = {}
    local rnd = (love and love.math and love.math.random) or math.random
    for i = 1, 5 do
        table.insert(pData, {
            startOffset = (i - 1) * 0.08 + (rnd() * 0.1), -- Randomized staggered start
            speedMult = 0.7 + (rnd() * 0.5),              -- Randomized flight speed
            jitterAmp = 4 + (rnd() * 6),                  -- Randomized arc height
            jitterFreq = 6 + (rnd() * 8),                 -- Randomized wiggle frequency
            noiseX = (rnd() - 0.5) * 6,                   -- Start/End position noise
            noiseY = (rnd() - 0.5) * 6
        })
    end

    table.insert(_itemEffects, {
        type = 'lifesteal',
        x1 = tx,
        y1 = ty,
        x2 = sx,
        y2 = sy,
        t = 0,
        dur = 0.65,
        pData = pData
    })
end

function M.addShadowSuckEffect(tx, ty, sx, sy)
    if not tx or not ty or not sx or not sy then return end
    local pData = {}
    local rnd = (love and love.math and love.math.random) or math.random

    -- REDESIGN 14: "Minimalist Spirit Streams" (AAA Standard)
    -- Focused on clean flow and color harmony. Not overly flashy, but polished.
    -- Colors are tied to the Shadow Lord's 'fireback.png'.
    local numStreams = 7 -- Slightly increased from 4 to 7 for better density
    for i = 1, numStreams do
        table.insert(pData, {
            delay = (i - 1) * 0.1,        -- Slightly tighter delay
            spreadX = (rnd() - 0.5) * 16, -- Slightly wider source spread
            spreadY = (rnd() - 0.5) * 16,
            curve = (rnd() - 0.5) * 45,
            speedOffset = 0.8 + rnd() * 0.4,
            seed = rnd() * 1000
        })
    end

    table.insert(_itemEffects, {
        type = 'shadow_suck',
        x1 = tx,
        y1 = ty,
        x2 = sx,
        y2 = sy,
        t = 0,
        dur = 0.85, -- Slightly longer to accommodate more streams
        pData = pData,
        _shadowConsumed = false
    })
end

function M.addBlindEffect(x, y)
    if not x or not y then return end
    -- Rising animation removed per user request (switched to static status icon above HP bar)
end

function M.addChainEffect(x1, y1, x2, y2)
    if not (x1 and y1 and x2 and y2) then return end
    table.insert(_itemEffects, {
        type = 'chain',
        x1 = x1,
        y1 = y1,
        x2 = x2,
        y2 = y2,
        t = 0,
        dur = 0.48
    })
end

function M.addExecuteEffect(x, y)
    if not x or not y then return end
    local Imprint = require('src.ui.imprint')
    local icon = Imprint:getShortIconImage('execute')
    table.insert(_itemEffects, {
        type = 'execute',
        x = x,
        y = y,
        t = 0,
        dur = 1.2,
        icon = icon
    })
end

local _timeStopT = 0
local _timeStopDur = 0
local _currentBattlefield = nil
-- Time Stop wave (radial grayscale) state
local _timeStopPhase = 'idle' -- 'idle' | 'in' | 'hold' | 'out'
local _timeStopPhaseT = 0
local _timeStopIntroDur = 1.0
local _timeStopOutroDur = 1.0
local _timeStopSoftness = 18
local _timeStopCenter = nil
local _currentBattleArea = nil

local function computeTimeStopWaveParams(area, battlefield)
    local timeStopActive = (battlefield and (battlefield.timeStopT or 0) > 0)
    local waveActive = timeStopActive or (_timeStopPhase and _timeStopPhase ~= 'idle')
    if not waveActive then return nil end

    local cx, cy
    if _timeStopCenter then
        cx, cy = _timeStopCenter[1], _timeStopCenter[2]
    elseif battlefield and battlefield.timeStopSource then
        cx, cy = battlefield.timeStopSource.x or 0, battlefield.timeStopSource.y or 0
    elseif area then
        cx, cy = area.x + area.w * 0.5, area.y + area.h * 0.5
    else
        local w, h = love.graphics.getDimensions()
        cx, cy = w * 0.5, h * 0.5
    end

    local maxR
    if area then
        local ax1, ay1 = area.x, area.y
        local ax2, ay2 = area.x + area.w, area.y + area.h
        local dx = math.max(math.abs(cx - ax1), math.abs(cx - ax2))
        local dy = math.max(math.abs(cy - ay1), math.abs(cy - ay2))
        maxR = math.sqrt(dx * dx + dy * dy)
    else
        local w, h = love.graphics.getDimensions()
        local dx = math.max(cx, w - cx)
        local dy = math.max(cy, h - cy)
        maxR = math.sqrt(dx * dx + dy * dy)
    end

    local radius = maxR
    if _timeStopPhase == 'in' then
        local u = (_timeStopIntroDur > 0) and (_timeStopPhaseT / _timeStopIntroDur) or 1
        radius = maxR * smoothStep01(u)
    elseif _timeStopPhase == 'out' then
        local u = (_timeStopOutroDur > 0) and (_timeStopPhaseT / _timeStopOutroDur) or 1
        radius = maxR * (1 - smoothStep01(u))
    else
        radius = maxR
    end

    if radius < 0 then radius = 0 end
    local scale = 1
    if battlefield and battlefield.ui and battlefield.ui.scale then
        scale = battlefield.ui.scale
    end

    return {
        active = true,
        cx = cx,
        cy = cy,
        radius = radius,
        softness = _timeStopSoftness * scale
    }
end

function M.applyTimeStopWaveUniforms(shader, area, battlefield)
    if not shader then return end
    local wave = computeTimeStopWaveParams(area or _currentBattleArea, battlefield or _currentBattlefield)
    if shader:hasUniform('u_ts_active') then
        shader:send('u_ts_active', wave and true or false)
    end
    if not wave then return end
    if shader:hasUniform('u_ts_center') then
        shader:send('u_ts_center', { wave.cx, wave.cy })
    end
    if shader:hasUniform('u_ts_radius') then
        shader:send('u_ts_radius', wave.radius)
    end
    if shader:hasUniform('u_ts_softness') then
        shader:send('u_ts_softness', wave.softness)
    end
end

function M.isTimeStopAnimBlocking()
    return _timeStopPhase == 'in' or _timeStopPhase == 'out'
end

local function getGrayscaleAmt(ru)
    local bf = _currentBattlefield
    if bf and (bf.timeStopT or 0) > 0 then
        if not (ru and hasImprintId(ru, 'timeless')) then
            return 1.0
        end
    end
    return 0
end

function M.addTimeStopEffect(dur, cx, cy)
    _timeStopT = dur
    _timeStopDur = dur
    _timeStopPhase = 'in'
    _timeStopPhaseT = 0
    if cx and cy then
        _timeStopCenter = { cx, cy }
    else
        _timeStopCenter = nil
    end
end

function M.updateBattle(dt, battlefield)
    if not (battlefield and battlefield.allies) then return end
    dt = dt or 0

    local timeStopActive = (battlefield.timeStopT and battlefield.timeStopT > 0)

    _majestyT = _majestyT + dt
    local maxMLv = 0
    for _, a in ipairs(battlefield.allies) do
        if a and a.alive and not a.dying and a.imprints then
            for _, imp in pairs(a.imprints) do
                if imp.id == 'majesty' then
                    maxMLv = math.max(maxMLv, imp.level or 1)
                end
            end
        end
    end
    _majestyLevel = maxMLv

    if _earthquakeT > 0 then
        _earthquakeT = math.max(0, _earthquakeT - dt)
    end

    if _timeStopT > 0 then
        _timeStopT = math.max(0, _timeStopT - dt)
    end

    if _timeStopPhase ~= 'idle' then
        if _timeStopPhase == 'in' then
            _timeStopPhaseT = _timeStopPhaseT + dt
            if _timeStopPhaseT >= (_timeStopIntroDur or 0) then
                _timeStopPhase = 'hold'
                _timeStopPhaseT = 0
            end
        elseif _timeStopPhase == 'hold' then
            if not timeStopActive and (battlefield and (battlefield.timeStopT or 0) <= 0) then
                _timeStopPhase = 'out'
                _timeStopPhaseT = 0
            end
        elseif _timeStopPhase == 'out' then
            _timeStopPhaseT = _timeStopPhaseT + dt
            if _timeStopPhaseT >= (_timeStopOutroDur or 0) then
                _timeStopPhase = 'idle'
                _timeStopPhaseT = 0
                _timeStopCenter = nil
            end
        end
    elseif timeStopActive then
        _timeStopPhase = 'hold'
        _timeStopPhaseT = 0
    end

    -- Update item effects (slices)
    for i = #_itemEffects, 1, -1 do
        local e = _itemEffects[i]
        local curDt = dt
        e.t = e.t + curDt
        if e.t >= e.dur then table.remove(_itemEffects, i) end
    end

    -- Update item effects behind (ground hits)
    for i = #_itemEffectsBehind, 1, -1 do
        local e = _itemEffectsBehind[i]
        e.t = e.t + dt
        if e.t >= e.dur then table.remove(_itemEffectsBehind, i) end
    end

    -- Allies
    for _, a in ipairs(battlefield.allies) do
        if a and a.alive and not a.dying then
            if a._impactSquash then
                a._impactSquash.t = (a._impactSquash.t or 0) + dt
                if (a._impactSquash.t or 0) >= (a._impactSquash.dur or 0.20) then
                    a._impactSquash = nil
                end
            end
            if a._overdriveActive then
                a._overdriveAuraT = (a._overdriveAuraT or 0) + dt
            else
                a._overdriveAuraT = nil
            end

            -- Facing: do NOT override battlefield combat-facing.
            -- Render2 should only provide a safe fallback when facing is missing.
            if (a.fearT or 0) > 0 then
                a.facing = -1
            else
                local isAttacking = a.anim and
                    (a.anim.name == 'attack' or a.anim.name == 'attack2' or a.anim.name == 'attack3')
                if isAttacking then
                    if a._attackFacing then
                        a.facing = a._attackFacing
                    end
                else
                    if a.facing == nil then
                        local target = a.target
                        if target and target.x and a.x and target.alive and not target.dying then
                            a.facing = (target.x < a.x) and -1 or 1
                        else
                            a.facing = 1
                        end
                    end
                end
            end
        elseif a and a.alive and a.dying then
            -- While dying/reviving, maintain overdrive timers but don't recalculate facing
            if a._overdriveActive then
                a._overdriveAuraT = (a._overdriveAuraT or 0) + dt
            end
        end
    end

    -- Enemies
    if battlefield.enemies then
        for _, e in ipairs(battlefield.enemies) do
            if e and e.alive and not e.dying then
                if e._impactSquash then
                    e._impactSquash.t = (e._impactSquash.t or 0) + dt
                    if (e._impactSquash.t or 0) >= (e._impactSquash.dur or 0.20) then
                        e._impactSquash = nil
                    end
                end
                -- Facing: do NOT override battlefield combat-facing.
                -- Only apply a fallback when facing is missing and not attacking.
                if (e.fearT or 0) > 0 then
                    e.facing = 1
                else
                    local isAttacking = e.anim and
                        (e.anim.name == 'attack' or e.anim.name == 'attack2' or e.anim.name == 'attack3')
                    if (not isAttacking) and e.facing == nil then
                        local target = e.target
                        if target and target.x and e.x and target.alive and not target.dying then
                            e.facing = (target.x > e.x) and 1 or -1
                        else
                            e.facing = -1
                        end
                    end
                end
            end
        end
    end
end

-- Helper to safely pop
function M.unitCleanup(ru)
    if ru and ru._render2Pushed then
        -- Ensure we pop exactly as many times as we pushed (which is 1 per unit scope)
        love.graphics.pop()
        ru._render2Pushed = false
    end
    -- Restore grayscale shader if time is stopped and we just finished drawing a color (timeless) unit
    local bf = _currentBattlefield
    local isTimeStopped = bf and (bf.timeStopT or 0) > 0
    if isTimeStopped and hasImprintId(ru, 'timeless') then
        local sh = getGrayscaleShader()
        if sh then
            love.graphics.setShader(sh)
            sh:send('u_strength', 1.0)
            M.applyTimeStopWaveUniforms(sh)
        end
    end
    if ru then ru._useManualCleanup = false end
end

-- Simplified wrapper for top-level unit scaling (Scaling from feet/ground position)
function M.drawUnitWrapperPre(ru, visualSize)
    if not ru then return end

    -- Timeless Time Stop: Units that have 'timeless' imprint should stay in color.
    -- We temporarily disable the grayscale shader if it's active.
    local bf = _currentBattlefield
    local isTimeStopped = bf and (bf.timeStopT or 0) > 0
    if isTimeStopped and hasImprintId(ru, 'timeless') then
        love.graphics.setShader()
    end

    -- Hide dying/revived units in render.lua to prevent artifacts (broken hitflashes, etc)
    -- We draw them manually in Render2 to ensure correct shader order and facing.
    if ru.dying or ru.revivedAlready then
        love.graphics.setColor(1, 1, 1, 0)
    end

    local es = ru.enlargeScale or 1.0

    -- Earthquake float: rise and fall parabola (based on short floatDuration)
    local eqY = 0
    if _earthquakeT > 0 then
        local elapsed = _earthquakeDur - _earthquakeT
        if elapsed < _earthquakeFloatDur then
            local progress = elapsed / _earthquakeFloatDur
            eqY = -24 * (4 * progress * (1 - progress))
        end
    end

    local roarHopY = 0
    local roarHopScaleX = 1
    local roarHopScaleY = 1
    local impactOffsetX = 0
    local impactScaleX = 1
    local impactScaleY = 1
    local roarHop = ru._emperorsRoarFollowup
    if roarHop and ru.anim and ru.anim.name == 'attack' then
        local frame = ru.anim.frame or 1
        local peakY = roarHop.peakY or 6
        if not roarHop.released then
            local squashX = roarHop.squashX or 0.04
            local squashY = roarHop.squashY or 0.08
            if frame < 5 then
                local squashDur = math.max(0.001, roarHop.squashDur or 0.06)
                local p = 0
                if frame == 4 then
                    p = smoothStep01((ru.anim.t or 0) / squashDur)
                end
                roarHopScaleX = 1 + squashX * p
                roarHopScaleY = 1 - squashY * p
            else
                local riseDur = math.max(0.001, roarHop.riseDur or 0.08)
                local riseP = smoothStep01((roarHop.holdT or 0) / riseDur)
                roarHopY = -peakY * riseP
                roarHopScaleX = 1 + squashX * (1 - riseP)
                roarHopScaleY = 1 - squashY * (1 - riseP)
            end
        else
            local fallDur = math.max(0.001, roarHop.fallDur or 0.12)
            local p = smoothStep01((roarHop.releaseT or 0) / fallDur)
            roarHopY = -peakY * (1 - p)
        end
    end

    local impact = ru._impactSquash
    if impact then
        local dur = math.max(0.001, impact.dur or 0.20)
        local p = clamp((impact.t or 0) / dur, 0, 1)
        local squashX = impact.squashX or 0.16
        local squashY = impact.squashY or 0.24
        local recoilX = impact.recoilX or 0
        local dir = impact.dir or 1
        if p < 0.35 then
            local q = smoothStep01(p / 0.35)
            impactScaleX = 1 + squashX * q
            impactScaleY = 1 - squashY * q
            impactOffsetX = dir * recoilX * q
        else
            local q = smoothStep01((p - 0.35) / 0.65)
            impactScaleX = (1 + squashX) + ((1 - squashX * 0.35) - (1 + squashX)) * q
            impactScaleY = (1 - squashY) + ((1 + squashY * 0.18) - (1 - squashY)) * q
            impactOffsetX = dir * recoilX * (1 - q)
        end
    end

    if ru._render2Pushed then return end

    if (es > 1.001) or (eqY ~= 0) or (roarHopY ~= 0) or (math.abs(roarHopScaleX - 1) > 0.001) or (math.abs(roarHopScaleY - 1) > 0.001) or (math.abs(impactScaleX - 1) > 0.001) or (math.abs(impactScaleY - 1) > 0.001) or (math.abs(impactOffsetX) > 0.001) then
        love.graphics.push()
        -- Scale from feet position
        -- If ru.x, ru.y is center, then feet is y + visualSize/2
        local ax = math.floor(ru.x or 0)
        local ay = math.floor((ru.y or 0) + (visualSize or 32) * 0.5)

        love.graphics.translate(ax + impactOffsetX, ay + eqY + roarHopY)
        local totalScaleX = es * roarHopScaleX * impactScaleX
        local totalScaleY = es * roarHopScaleY * impactScaleY
        if math.abs(totalScaleX - 1) > 0.001 or math.abs(totalScaleY - 1) > 0.001 then
            love.graphics.scale(totalScaleX, totalScaleY)
        end
        love.graphics.translate(-ax, -ay)
        ru._render2Pushed = true
        ru._useManualCleanup = true
    end
end

-- This function draws effects that should be BEHIND the unit
local function getUnitAsset(ru, image)
    if not ru then return nil end
    local assets = Assets

    -- 1. Try explicit skin first (Most direct and handles player units best)
    local skin = ru.skin or (ru.unit and ru.unit.skin)
    if skin and assets.units and assets.units[skin] then
        return assets.units[skin]
    end

    -- 2. Try reverse lookup via image (Fallback for summons or logic-driven enemies)
    if image and assets.units then
        -- Full scan of assets table to match the image object
        for _, unit in pairs(assets.units) do
            if unit.image == image then
                return unit
            end
        end
    end

    -- 3. Standard symbol-based resolution (matches render.lua structure)
    if ru.symbol and assets.units then
        local sym = ru.symbol
        local r = tonumber(ru.rank or 1) or 1
        local subclass = ru.subclassKey or ru.subclassName or ru.subclass

        if sym == 'W' then
            if r >= 3 then
                return assets.units.MiniSwordMan03 or assets.units.MiniSwordMan
            elseif r >= 2 then
                return assets.units.MiniSwordMan02 or assets.units.MiniSwordMan
            else
                return assets.units.MiniSwordMan
            end
        elseif sym == 'A' then
            if r >= 3 then
                return assets.units.MiniArcherMan03 or assets.units.MiniArcherMan
            elseif r >= 2 then
                return assets.units.MiniArcherMan02 or assets.units.MiniArcherMan
            else
                return assets.units.MiniArcherMan
            end
        elseif sym == 'S' then
            if r >= 3 then
                if subclass == '우드워든' or subclass == 'WoodWarden' then
                    return assets.units['우드워든'] or assets.units.MiniSpearMan03 or assets.units.MiniSpearMan
                end
                return assets.units.MiniSpearMan03 or assets.units.MiniSpearMan
            elseif r >= 2 then
                return assets.units.MiniSpearMan02 or assets.units.MiniSpearMan
            else
                return assets.units.MiniSpearMan
            end
        elseif sym == 'M' then
            if r >= 3 then
                if subclass == '본메이지' or subclass == 'BoneMage' then
                    return assets.units['본메이지'] or assets.units['현자 엘프'] or assets.units.MiniMage
                elseif subclass == '엘프 현자' then
                    return assets.units['엘프 현자'] or assets.units['현자 엘프'] or assets.units.MiniMage
                elseif subclass == '원시법사' then
                    return assets.units['원시법사'] or assets.units['현자 엘프'] or assets.units.MiniMage
                end
                return assets.units['현자 엘프'] or assets.units.MiniMage
            elseif r >= 2 then
                if (subclass == '엘프법사') and assets.units['엘프법사'] then
                    return assets.units['엘프법사']
                end
                if (subclass == '야생법사') and assets.units['야생법사'] then
                    return assets.units['야생법사']
                end
                return assets.units['주술사'] or assets.units.MiniMage
            else
                if (subclass == '마도사') and assets.units['마도사'] then
                    return assets.units['마도사']
                end
                local gr = ru.grade and tostring(ru.grade):lower() or 'normal'
                if gr == 'l' or gr == 'legend' then gr = 'legendary' end
                if gr == 'advanced' and assets.units['마도사'] then
                    return assets.units['마도사']
                end
                return assets.units.MiniMage
            end
        elseif sym == 'H' then
            local r = tonumber(ru.rank or 1) or 1
            local gr = ru.grade and tostring(ru.grade):lower() or 'normal'
            if gr == 'l' or gr == 'legend' then gr = 'legendary' end
            if r <= 1 and gr == 'advanced' and assets.units['철기병'] then
                return assets.units['철기병']
            end
            if r >= 3 then
                if subclass == '엘프기병' then
                    return assets.units['MiniHorseMan03_hp03'] or assets.units.MiniHorseMan03
                elseif subclass == '성기병' then
                    return assets.units['MiniHorseMan03_hp02'] or assets.units.MiniHorseMan03
                end
                return assets.units.MiniHorseMan03 or assets.units['기병']
            elseif r >= 2 then
                return assets.units['돌격병'] or assets.units['기병']
            else
                return assets.units['기병']
            end
        elseif sym == 'D' then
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
            if subclass == '검황' then
                return assets.units['검황']
            elseif subclass == '암흑장군' then
                return assets.units['암흑장군']
            end
            local gr = ru.grade and tostring(ru.grade):lower() or 'normal'
            if gr == 'l' or gr == 'legend' then gr = 'legendary' end
            if r <= 1 and gr == 'advanced' and assets.units['드루이드'] then
                return assets.units['드루이드']
            end
            -- Fallbacks for Duelist or specific rank sprites
            if r >= 3 then
                return assets.units.MiniDuelist03 or assets.units.MiniDuelist
            elseif r >= 2 then
                return assets.units.MiniDuelist02 or assets.units.MiniDuelist
            else
                return assets.units.MiniDuelist
            end
        end
    end
    return nil
end

-- Helper to find tight bounding center and top for a specific frame
local function getAssetFrameMetrics(asset, quad)
    if not asset or not asset.quads or not asset.bounds then return nil, nil, nil end
    for animName, quads in pairs(asset.quads) do
        for fIdx, q in ipairs(quads) do
            if q == quad then
                local b = asset.bounds[animName] and asset.bounds[animName][fIdx]
                if b then
                    return b.x + b.w * 0.5, b.y + b.h * 0.5, b.y
                end
            end
        end
    end
    return nil, nil, nil
end

local function getAssetFrameBounds(asset, quad)
    if not asset or not asset.quads or not asset.bounds then return nil, nil, nil end
    for animName, quads in pairs(asset.quads) do
        for fIdx, q in ipairs(quads) do
            if q == quad then
                local b = asset.bounds[animName] and asset.bounds[animName][fIdx]
                if b then
                    return b, animName, fIdx
                end
            end
        end
    end
    return nil, nil, nil
end

local exactColorPointCache = {}

local function getExactFrameColorPoint(asset, quad, targetR, targetG, targetB)
    if not (asset and asset.imageData and quad) then return nil, nil end

    local _, animName, frameIdx = getAssetFrameBounds(asset, quad)
    if not animName or not frameIdx then return nil, nil end

    local assetCache = exactColorPointCache[asset]
    if not assetCache then
        assetCache = {}
        exactColorPointCache[asset] = assetCache
    end
    local key = tostring(animName) .. ':' .. tostring(frameIdx) .. ':' .. targetR .. ':' .. targetG .. ':' .. targetB
    local cached = assetCache[key]
    if cached ~= nil then
        if cached == false then return nil, nil end
        return cached.x, cached.y
    end

    local qx, qy, qw, qh = quad:getViewport()
    local bestX, bestY
    for py = 0, math.max(0, math.floor(qh) - 1) do
        for px = 0, math.max(0, math.floor(qw) - 1) do
            local r, g, b, a = asset.imageData:getPixel(qx + px, qy + py)
            if a and a > 0 then
                local rr = math.floor((r or 0) * 255 + 0.5)
                local gg = math.floor((g or 0) * 255 + 0.5)
                local bb = math.floor((b or 0) * 255 + 0.5)
                if rr == targetR and gg == targetG and bb == targetB then
                    if not bestX or px > bestX then
                        bestX, bestY = px, py
                    end
                end
            end
        end
    end

    if not bestX then
        assetCache[key] = false
        return nil, nil
    end

    assetCache[key] = { x = bestX + 0.5, y = bestY + 0.5 }
    return assetCache[key].x, assetCache[key].y
end

local function drawPrecisionShotChargeSpark(ru, image, quad, dx, dy, sx, sy, ox, oy)
    if not (ru and ru._pendingPrecisionShot and ru.anim and ru.anim.name == 'attack') then return end

    local frame = ru.anim.frame or 1
    if frame < 5 or frame > 8 then return end

    local info = ru._pendingPrecisionShot
    local countdown = tonumber(info and info.countdown)
    if not countdown then return end

    local totalProgress = smoothStep01((0.54 - clamp(countdown, 0.0, 0.54)) / 0.54)
    local stageProgress = totalProgress
    if frame == 5 then
        stageProgress = stageProgress * 0.45
    elseif frame == 6 then
        stageProgress = 0.25 + stageProgress * 0.55
    elseif frame == 7 then
        stageProgress = 0.55 + stageProgress * 0.35
    else
        stageProgress = 1.0
    end
    stageProgress = clamp(stageProgress, 0, 1)

    local absSx = math.abs(sx or 1)
    local absSy = math.abs(sy or 1)
    local scale = math.max(0.8, (absSx + absSy) * 0.5)

    local asset = getUnitAsset(ru, image)
    local localX, localY = getExactFrameColorPoint(asset, quad, 0x25, 0x23, 0x22)
    if not (localX and localY) then return end

    local tipX = dx + (localX - (ox or 0)) * (sx or 1)
    local tipY = dy + (localY - (oy or 0)) * (sy or 1)
    local cx = tipX
    local cy = tipY

    local coreRadius = scale * (0.40 + stageProgress * 0.72)
    local mainRay = scale * (1.8 + stageProgress * 3.8)
    local shortRay = mainRay * 0.42
    local haloRadius = mainRay * (0.52 + stageProgress * 0.10)
    local glowAlpha = 0.10 + stageProgress * 0.16
    local mainAlpha = 0.34 + stageProgress * 0.38
    local diagAlpha = 0.22 + stageProgress * 0.28
    local coreAlpha = 0.78 + stageProgress * 0.18

    -- 6-direction ray vectors (60° apart: 0°, 60°, 120° and their opposites)
    local s60 = math.sqrt(3) * 0.5 -- sin(60°) = cos(30°) ≈ 0.866
    local c60 = 0.5                -- cos(60°)

    love.graphics.setBlendMode('add')

    love.graphics.setColor(1.00, 0.88, 0.60, glowAlpha)
    love.graphics.circle('fill', cx, cy, haloRadius)

    love.graphics.setLineStyle('smooth')

    -- Outer long rays: 6 directions, thick
    love.graphics.setLineWidth(math.max(1, scale * 0.85))
    love.graphics.setColor(1.00, 0.97, 0.82, mainAlpha * 0.42)
    local mr = mainRay
    love.graphics.line(cx - mr, cy, cx + mr, cy)                                   -- 0° ↔ 180°
    love.graphics.line(cx - mr * c60, cy - mr * s60, cx + mr * c60, cy + mr * s60) -- 60° ↔ 240°
    love.graphics.line(cx + mr * c60, cy - mr * s60, cx - mr * c60, cy + mr * s60) -- 120° ↔ 300°

    -- Inner short rays: same 6 directions, thin
    love.graphics.setLineWidth(math.max(1, scale * 0.28))
    love.graphics.setColor(1.00, 0.99, 0.92, mainAlpha)
    local sr = shortRay
    love.graphics.line(cx - sr, cy, cx + sr, cy)
    love.graphics.line(cx - sr * c60, cy - sr * s60, cx + sr * c60, cy + sr * s60)
    love.graphics.line(cx + sr * c60, cy - sr * s60, cx - sr * c60, cy + sr * s60)

    love.graphics.setColor(1.00, 0.99, 0.92, coreAlpha)
    love.graphics.circle('fill', cx, cy, math.max(1, coreRadius))

    love.graphics.setColor(1.00, 1.00, 0.98, 0.70 + stageProgress * 0.16)
    love.graphics.circle('fill', cx, cy, math.max(1, coreRadius * 0.45))

    love.graphics.setLineStyle('rough')
    love.graphics.setLineWidth(1)
    love.graphics.setBlendMode('alpha')
    love.graphics.setColor(1, 1, 1, 1)
end

local function drawHeadshotAimSpark(ru, image, quad, dx, dy, sx, sy, ox, oy)
    if not (ru and ru._pendingHeadshot and ru.anim and ru.anim.name == 'attack') then return end

    local frame = ru.anim.frame or 1
    if frame < 1 or frame > 3 then return end

    local info = ru._pendingHeadshot
    local countdown = tonumber(info and info.countdown)
    if not countdown then return end

    local totalProgress = smoothStep01((0.40 - clamp(countdown, 0.0, 0.40)) / 0.40)
    local stageProgress = totalProgress
    if frame == 1 then
        stageProgress = stageProgress * 0.50
    elseif frame == 2 then
        stageProgress = 0.30 + stageProgress * 0.55
    else
        stageProgress = 1.0
    end
    stageProgress = clamp(stageProgress, 0, 1)

    local absSx = math.abs(sx or 1)
    local absSy = math.abs(sy or 1)
    local scale = math.max(0.8, (absSx + absSy) * 0.5)

    local asset = getUnitAsset(ru, image)
    local localX, localY = getExactFrameColorPoint(asset, quad, 0x25, 0x23, 0x22)
    if not (localX and localY) then return end

    local tipX       = dx + (localX - (ox or 0)) * (sx or 1)
    local tipY       = dy + (localY - (oy or 0)) * (sy or 1)
    local cx         = tipX
    local cy         = tipY

    -- Dimensions — significantly larger and more layered than PrecisionShot
    local coreRadius = scale * (0.55 + stageProgress * 1.10)
    local mainRay    = scale * (2.8 + stageProgress * 6.0)
    local midRay     = mainRay * 0.62
    local shortRay   = mainRay * 0.36
    local outerHalo  = mainRay * (0.58 + stageProgress * 0.16)
    local innerHalo  = coreRadius * (2.2 + stageProgress * 1.4)
    local ringRadius = mainRay * (0.30 + stageProgress * 0.38)

    local glowAlpha  = 0.14 + stageProgress * 0.22
    local outerAlpha = 0.28 + stageProgress * 0.44
    local midAlpha   = 0.46 + stageProgress * 0.38
    local innerAlpha = 0.62 + stageProgress * 0.30
    local coreAlpha  = 0.80 + stageProgress * 0.18
    local ringAlpha  = 0.18 + stageProgress * 0.30

    -- 6-direction ray vectors (60° apart)
    local s60        = math.sqrt(3) * 0.5
    local c60        = 0.5

    love.graphics.setBlendMode('add')

    -- Layer 1: large outer atmosphere glow (deep blue)
    love.graphics.setColor(0.20, 0.55, 1.00, glowAlpha * 0.70)
    love.graphics.circle('fill', cx, cy, outerHalo)

    -- Layer 2: mid energy halo (cyan-white)
    love.graphics.setColor(0.55, 0.90, 1.00, glowAlpha)
    love.graphics.circle('fill', cx, cy, innerHalo)

    -- Layer 3: expanding energy ring (outline, sharp edge)
    love.graphics.setLineStyle('smooth')
    love.graphics.setLineWidth(math.max(1, scale * 0.55))
    love.graphics.setColor(0.70, 0.96, 1.00, ringAlpha)
    love.graphics.circle('line', cx, cy, ringRadius)

    -- Layer 4: thick outer rays — 6 directions (electric blue)
    love.graphics.setLineWidth(math.max(1, scale * 1.10))
    love.graphics.setColor(0.50, 0.82, 1.00, outerAlpha * 0.40)
    local mr = mainRay
    love.graphics.line(cx - mr, cy, cx + mr, cy)
    love.graphics.line(cx - mr * c60, cy - mr * s60, cx + mr * c60, cy + mr * s60)
    love.graphics.line(cx + mr * c60, cy - mr * s60, cx - mr * c60, cy + mr * s60)

    -- Layer 5: mid rays — same 6 directions (white-blue)
    love.graphics.setLineWidth(math.max(1, scale * 0.55))
    love.graphics.setColor(0.75, 0.94, 1.00, midAlpha * 0.55)
    local mi = midRay
    love.graphics.line(cx - mi, cy, cx + mi, cy)
    love.graphics.line(cx - mi * c60, cy - mi * s60, cx + mi * c60, cy + mi * s60)
    love.graphics.line(cx + mi * c60, cy - mi * s60, cx - mi * c60, cy + mi * s60)

    -- Layer 6: sharp inner rays — same 6 directions (near-white, brightest)
    love.graphics.setLineWidth(math.max(1, scale * 0.30))
    love.graphics.setColor(0.88, 0.98, 1.00, innerAlpha)
    local sr = shortRay
    love.graphics.line(cx - sr, cy, cx + sr, cy)
    love.graphics.line(cx - sr * c60, cy - sr * s60, cx + sr * c60, cy + sr * s60)
    love.graphics.line(cx + sr * c60, cy - sr * s60, cx - sr * c60, cy + sr * s60)

    -- Layer 7: core glow disc (bright white-cyan)
    love.graphics.setColor(0.88, 1.00, 1.00, coreAlpha)
    love.graphics.circle('fill', cx, cy, math.max(1, coreRadius))

    -- Layer 8: hot inner dot (pure white — energy focus point)
    love.graphics.setColor(1.00, 1.00, 1.00, 0.88 + stageProgress * 0.10)
    love.graphics.circle('fill', cx, cy, math.max(1, coreRadius * 0.42))

    -- Layer 9: tiny piercing core (blue-white, innermost)
    love.graphics.setColor(0.80, 0.95, 1.00, 1.00)
    love.graphics.circle('fill', cx, cy, math.max(1, coreRadius * 0.18))

    love.graphics.setLineStyle('rough')
    love.graphics.setLineWidth(1)
    love.graphics.setBlendMode('alpha')
    love.graphics.setColor(1, 1, 1, 1)
end

local function drawBloodSurgeSilhouetteBurst(ru, image, quad, dx, dy, rot, sx, sy, ox, oy)
    local info = ru and ru._pendingBloodSurge
    if not info and ru and ru.skill and ru.skill.kind == 'FrenziedAssault' and (ru._aspdBuffT or 0) > 0 then
        local dur = math.max(0.01, tonumber(ru._aspdBuffDur) or tonumber(ru.skill.dur) or 2.0)
        info = {
            totalT = dur - math.max(0, tonumber(ru._aspdBuffT) or 0),
            dur = dur,
        }
    end
    if not (info and image and quad) then return end

    local totalDur = math.max(0.01, tonumber(info.dur) or 2.0)
    local totalT = clamp(tonumber(info.totalT) or 0, 0, totalDur)
    local burstCount = 3
    local burstSpan = totalDur / burstCount
    local burstIndex = math.floor(totalT / burstSpan)
    if burstIndex >= burstCount then
        burstIndex = burstCount - 1
    end

    local burstLocalT = totalT - (burstIndex * burstSpan)
    local burstWindow = math.min(burstSpan * 0.88, 0.54)
    if burstLocalT < 0 or burstLocalT > burstWindow then return end

    local pulse = clamp(burstLocalT / burstWindow, 0, 1)
    local rise = smoothStep01(pulse)
    local fade = 1.0 - smoothStep01(pulse)
    local absSx = math.abs(sx or 1)
    local absSy = math.abs(sy or 1)
    local spriteScale = math.max(1.0, (absSx + absSy) * 0.5)
    local spreadY = spriteScale * (2.2 + 5.4 * rise)
    local growth = 1.00 + 0.05 * rise
    local _, _, qw, qh = quad:getViewport()
    local anchorX = dx + (qw * 0.5 - (ox or 0)) * (sx or 1)
    local anchorY = dy + (qh - (oy or 0)) * (sy or 1)
    local sh = getSilhouetteShader()
    if not sh then return end

    local oldBlend, oldAlphaMode = love.graphics.getBlendMode()
    love.graphics.setShader(sh)
    if sh:hasUniform('u_grayscale') then
        sh:send('u_grayscale', getGrayscaleAmt(ru))
    end
    M.applyTimeStopWaveUniforms(sh)
    love.graphics.setColor(1, 1, 1, 1)

    local driftX = math.sin((love.timer.getTime() * 7) + burstIndex * 0.9) * spriteScale * 0.35
    local mainX = anchorX + driftX
    local mainY = anchorY - spreadY
    local trailX = anchorX + driftX * 0.45
    local trailY = anchorY - spreadY * 0.58

    sh:send('u_color', { 0.30, 0.01, 0.02, (0.18 + 0.05 * (burstCount - burstIndex - 1)) * fade })
    love.graphics.setBlendMode('alpha')
    love.graphics.draw(image, quad, trailX, trailY, rot or 0, (sx or 1) * growth * 0.98, (sy or 1) * growth * 0.98,
        qw * 0.5, qh)

    sh:send('u_color', { 0.88, 0.05, 0.06, (0.22 + 0.05 * fade) * fade })
    if oldAlphaMode ~= nil then
        love.graphics.setBlendMode('add', 'alphamultiply')
    else
        love.graphics.setBlendMode('add')
    end
    love.graphics.draw(image, quad, mainX, mainY, rot or 0, (sx or 1) * growth, (sy or 1) * growth, qw * 0.5, qh)

    love.graphics.setShader()
    if oldAlphaMode ~= nil then
        love.graphics.setBlendMode(oldBlend, oldAlphaMode)
    else
        love.graphics.setBlendMode(oldBlend)
    end
    love.graphics.setColor(1, 1, 1, 1)
end

function M.drawUnitOverdrivePre(ru, image, quad, dx, dy, rot, sx, sy, ox, oy)
    if not ru or (ru.dying and not ru.reviving) then return end

    local _, _, qw, qh = quad:getViewport()

    -- Enlarge Scaling: Persistent transform pushed for the duration of Pre/Post cycle
    local es = ru.enlargeScale or 1.0
    if not ru._render2Pushed and es > 1.001 then
        love.graphics.push()
        -- Pivot from the bottom-center of the unit (feet)
        local ax = dx + (qw * 0.5 - (ox or 0)) * sx
        local ay = dy + (qh - (oy or 0)) * sy

        love.graphics.translate(ax, ay)
        love.graphics.scale(es, es)
        love.graphics.translate(-ax, -ay)

        ru._render2Pushed = true
    end

    -- Prevent nested logic running multiple times per frame
    local frame = _G.frameCount or 0
    if ru._lastOverdrivePreFrame == frame then return end
    ru._lastOverdrivePreFrame = frame

    -- Calculate center based on 'idle' animation frame 1 (Requested by user)
    local cx, cy = qw / 2, qh / 2
    local asset = getUnitAsset(ru, image)
    if asset and asset.bounds and asset.bounds.idle and asset.bounds.idle[1] then
        local b = asset.bounds.idle[1]
        cx = b.x + b.w * 0.5
        cy = b.y + b.h * 0.5
    else
        -- Fallback to current static frame center if idle bounds are unavailable
        local bcx, bcy = getAssetFrameMetrics(asset, quad)
        if bcx then cx, cy = bcx, bcy end
    end

    -- Majesty / Overlord Aura: Radiating sprite animation (Source: fireback.png)
    local isMajesty = hasImprintId(ru, 'majesty')
    -- Overlord Aura (Shadow Lord): Only the Lord itself should display this aura
    local isOverlord = hasImprintId(ru, 'overlord') and not ru.isShadowMinion

    if isMajesty or isOverlord then
        if not _firebackImg then
            _firebackImg = love.graphics.newImage('src/sprites/projectile/fireback.png')
            if _firebackImg then
                _firebackImg:setFilter('nearest', 'nearest')
                local iw, ih = _firebackImg:getDimensions()
                for i = 0, 7 do
                    _firebackQuads[i + 1] = love.graphics.newQuad(i * 24, 0, 24, 40, iw, ih)
                end
            end
        end

        if _firebackImg then
            if isMajesty then
                -- Majesty: Original speed (10 fps) and starting phase
                local frameIdx = (math.floor(_majestyT * 10) % 8) + 1
                local q = _firebackQuads[frameIdx]

                love.graphics.push()
                love.graphics.translate(dx, dy)
                love.graphics.rotate(rot or 0)
                love.graphics.scale(sx or 1, sy or 1)
                love.graphics.translate(-(ox or 0), -(oy or 0))

                -- Draw behind the unit
                local sh = getBlueFireShader()
                love.graphics.setShader(sh)
                if sh:hasUniform('u_grayscale') then
                    sh:send('u_grayscale', getGrayscaleAmt(ru))
                end
                M.applyTimeStopWaveUniforms(sh)
                love.graphics.setBlendMode('add')
                love.graphics.setColor(0.8, 0.9, 1.0, 0.45) -- Bluish-white tint
                -- Center and offset 10px up from unit center
                love.graphics.draw(_firebackImg, q, cx, cy - 10, 0, 1, 1, 12, 20)

                love.graphics.setShader()
                love.graphics.setBlendMode('alpha')
                love.graphics.setColor(1, 1, 1, 1)
                love.graphics.pop()
            end

            -- Overlord Aura (Shadow Lord): Black/Purple fire
            if isOverlord then
                -- Overlord: Slightly faster (13 fps) and half-cycle phase offset to differentiate
                local overT = _majestyT + 0.5
                local frameIdx = (math.floor(overT * 13) % 8) + 1
                local q = _firebackQuads[frameIdx]

                love.graphics.push()
                love.graphics.translate(dx, dy)
                love.graphics.rotate(rot or 0)
                love.graphics.scale(sx or 1, sy or 1)
                love.graphics.translate(-(ox or 0), -(oy or 0))

                local sh = getShadowFireShader()
                love.graphics.setShader(sh)
                if sh:hasUniform('u_grayscale') then
                    sh:send('u_grayscale', getGrayscaleAmt(ru))
                end
                M.applyTimeStopWaveUniforms(sh)
                love.graphics.setBlendMode('alpha') -- Alpha for the shadow/black parts to work naturally

                -- Draw slightly larger or different offset if needed, but keeping it consistent with majesty for now
                -- Decrease transparency (increase alpha) as requested
                love.graphics.setColor(1.0, 1.0, 1.0, 0.85)
                love.graphics.draw(_firebackImg, q, cx, cy - 10, 0, 1.1, 1.1, 12, 20)

                love.graphics.setShader()
                love.graphics.setColor(1, 1, 1, 1) -- Reset color for the unit draw
                love.graphics.pop()
            end
        end
    end

    -- Deceiver Form 2 attack boost effect: High-frequency vibrating combat aura (drawn behind the unit)
    local isDeceiverForm2 = ru.skin == 'DeceiverForm2'
        or ru.deceiverForm == 2
        or ru.form == 2
        or ru._deceiverChanged == true

    if isDeceiverForm2 and image and quad then
        local t = love.timer.getTime()
        local oldMode, oldAlpha = love.graphics.getBlendMode()
        local cr, cg, cb, ca = love.graphics.getColor()

        -- Update position/quad history for motion trail on the unit table
        ru._trailHistory = ru._trailHistory or {}
        local hist = ru._trailHistory
        local currentFrame = _G.frameCount or 0
        if not hist.lastFrame or hist.lastFrame ~= currentFrame then
            table.insert(hist, 1, {
                x = dx,
                y = dy,
                sx = sx,
                sy = sy,
                quad = quad
            })
            hist.lastFrame = currentFrame
            if #hist > 12 then
                table.remove(hist)
            end
        end

        -- Draw trailing red silhouettes behind the unit
        love.graphics.setBlendMode('add', 'alphamultiply')
        local sh = getSilhouetteShader()
        if sh then
            love.graphics.setShader(sh)
            if sh:hasUniform('u_grayscale') then sh:send('u_grayscale', 0) end
            if sh:hasUniform('u_ts_active') then sh:send('u_ts_active', false) end

            -- 1. Draw older ghost (index 8)
            local g2 = hist[8]
            if g2 and g2.quad then
                sh:send('u_color', { 0.85, 0.05, 0.15, 0.12 })
                love.graphics.draw(image, g2.quad, g2.x, g2.y, rot or 0, g2.sx, g2.sy, ox, oy)
            end

            -- 2. Draw newer ghost (index 4)
            local g1 = hist[4]
            if g1 and g1.quad then
                sh:send('u_color', { 0.85, 0.05, 0.15, 0.24 })
                love.graphics.draw(image, g1.quad, g1.x, g1.y, rot or 0, g1.sx, g1.sy, ox, oy)
            end

            love.graphics.setShader()
        end

        love.graphics.setBlendMode(oldMode, oldAlpha)
        love.graphics.setColor(cr, cg, cb, ca)
    end

    -- Item fear and other effects below...
    -- (Previous code for Fear Effect used cdx, cdy calculated outside)
    local cdx = dx + (cx - (ox or 0)) * sx
    local cdy = dy + (cy - (oy or 0)) * sy

    if ru._bloodSurgeActive or (ru.skill and ru.skill.kind == 'FrenziedAssault' and (ru._aspdBuffT or 0) > 0) then
        drawBloodSurgeSilhouetteBurst(ru, image, quad, dx, dy, rot, sx, sy, ox, oy)
    end

    if ru.guardianChallengeBurst then
        local burst = ru.guardianChallengeBurst
        local u = clamp((burst.t or 0) / math.max(0.01, burst.dur or 0.40), 0, 1)
        local fade = 1.0 - u
        local sh = getSilhouetteShader()
        if sh then
            local oldBlend, oldAlphaMode = love.graphics.getBlendMode()
            love.graphics.setShader(sh)
            if sh:hasUniform('u_grayscale') then
                sh:send('u_grayscale', getGrayscaleAmt(ru))
            end
            M.applyTimeStopWaveUniforms(sh)
            if oldAlphaMode ~= nil then
                love.graphics.setBlendMode('add', 'alphamultiply')
            else
                love.graphics.setBlendMode('add')
            end
            for i = 1, 3 do
                local layerU = clamp(u + (i - 1) * 0.08, 0, 1)
                local pulseScale = 1.0 + layerU * (0.18 + i * 0.07)
                local alpha = fade * (0.62 - i * 0.10)
                sh:send('u_color', { 0.72, 1.00, 0.68, alpha })
                love.graphics.draw(image, quad, cdx, cdy, rot or 0, sx * pulseScale, sy * pulseScale, cx, cy)
            end
            love.graphics.setShader()
            if oldAlphaMode ~= nil then
                love.graphics.setBlendMode(oldBlend, oldAlphaMode)
            else
                love.graphics.setBlendMode(oldBlend)
            end
            love.graphics.setColor(1, 1, 1, 1)
        end
    end

    -- Fear Effect: Jittering Purple Aura (Behind the unit)
    if ru.fearT and ru.fearT > 0 then
        local t = love.timer.getTime()
        local sh = getSilhouetteShader()
        if sh then
            love.graphics.setShader(sh)
            if sh:hasUniform('u_grayscale') then
                sh:send('u_grayscale', getGrayscaleAmt(ru))
            end
            M.applyTimeStopWaveUniforms(sh)
            love.graphics.setBlendMode('add')

            -- Draw 3 layers of jittering shadows for a "vibrating fear" aura
            for i = 1, 3 do
                local flicker = (math.sin(t * (20 + i * 5) + i) * 0.5 + 0.5)
                local alpha = (0.15 + 0.2 * flicker)

                -- Jitter offset (randomized slightly per layer)
                local jx = math.sin(t * 40 + i) * 1.5
                local jy = math.cos(t * 45 + i) * 1.5

                sh:send('u_color', { 0.3 + i * 0.1, 0.0, 0.6, alpha })
                -- Slightly scale up each layer for an "expanding" aura feel
                local pulseScale = 1.02 + i * 0.03
                love.graphics.draw(image, quad, cdx + jx, cdy + jy, rot or 0, sx * pulseScale, sy * pulseScale, cx, cy)
            end

            love.graphics.setShader()
            love.graphics.setBlendMode('alpha')
        end
    end
end

-- This function draws effects that should be OVER the unit
function M.drawUnitOverdrivePost(ru, image, quad, dx, dy, rot, sx, sy, ox, oy)
    if not ru then return end
    local absSx = math.abs(sx or 1)
    local absSy = math.abs(sy or 1)

    -- Deceiver Form 2 attack boost effect: soft pulsing crimson body glow (drawn on top of the unit)
    local isDeceiverForm2 = ru.skin == 'DeceiverForm2'
        or ru.deceiverForm == 2
        or ru.form == 2
        or ru._deceiverChanged == true

    if isDeceiverForm2 and image and quad then
        local t = love.timer.getTime()
        local oldMode, oldAlpha = love.graphics.getBlendMode()
        local cr, cg, cb, ca = love.graphics.getColor()

        -- Set blend mode to additive for a glowing look
        love.graphics.setBlendMode('add', 'alphamultiply')
        
        -- Use the silhouette shader to draw a soft red/crimson overlay on the unit itself
        local sh = getSilhouetteShader()
        if sh then
            love.graphics.setShader(sh)
            
            -- Soft pulse alpha
            local pulse = 0.14 + 0.06 * math.sin(t * 4.0)
            
            sh:send('u_color', { 0.9, 0.1, 0.2, pulse })
            if sh:hasUniform('u_grayscale') then sh:send('u_grayscale', 0) end
            if sh:hasUniform('u_ts_active') then sh:send('u_ts_active', false) end
            
            love.graphics.draw(image, quad, dx, dy, rot or 0, sx, sy, ox, oy)
            love.graphics.setShader()
        end

        love.graphics.setBlendMode(oldMode, oldAlpha)
        love.graphics.setColor(cr, cg, cb, ca)
    end

    local isSlowed = (ru.guardThrustSlow and (ru.guardThrustSlow.dur or 0) > 0)
                  or (ru.observerSlow and (ru.observerSlow.dur or 0) > 0)
                  or (ru.gazerAtkDown and (ru.gazerAtkDown.dur or 0) > 0)

    if isSlowed and image and quad then
        local t = love.timer.getTime()
        local oldMode, oldAlpha = love.graphics.getBlendMode()
        local cr, cg, cb, ca = love.graphics.getColor()

        love.graphics.setBlendMode('alpha', 'alphamultiply')
        local sh = getSlowDebuffShader()
        love.graphics.setShader(sh)
        sh:send('u_time', t)
        sh:send('u_slowStrength', 1.0)
        if ru.gazerAtkDown and (ru.gazerAtkDown.dur or 0) > 0 then
            sh:send('u_slowColor', { 0.95, 0.62, 0.05 })
            sh:send('u_slowEdgeColor', { 1.00, 0.92, 0.32 })
        else
            sh:send('u_slowColor', { 0.78, 0.40, 0.10 })
            sh:send('u_slowEdgeColor', { 0.95, 0.50, 0.10 })
        end

        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.draw(image, quad, dx, dy, rot or 0, sx, sy, ox, oy)

        love.graphics.setShader()
        love.graphics.setBlendMode(oldMode, oldAlpha)
        love.graphics.setColor(cr, cg, cb, ca)
    end

    if ru and (ru.bindingT or 0) > 0 and image and quad then
        local t = love.timer.getTime()
        local oldMode, oldAlpha = love.graphics.getBlendMode()
        local cr, cg, cb, ca = love.graphics.getColor()

        love.graphics.setBlendMode('alpha', 'alphamultiply')
        local sh = getBindingDebuffShader()
        love.graphics.setShader(sh)
        sh:send('u_time', t)

        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.draw(image, quad, dx, dy, rot or 0, sx, sy, ox, oy)

        love.graphics.setShader()
        love.graphics.setBlendMode(oldMode, oldAlpha)
        love.graphics.setColor(cr, cg, cb, ca)
    end

    if ru and (ru.overloadShockT or 0) > 0 and image and quad then
        local t = love.timer.getTime()
        local oldMode, oldAlpha = love.graphics.getBlendMode()
        local cr, cg, cb, ca = love.graphics.getColor()
        local sh = getOverloadShockShader()

        love.graphics.setShader(sh)
        sh:send('u_time', t + ((ru.x or 0) * 0.013) + ((ru.y or 0) * 0.017))
        love.graphics.setBlendMode('add', 'alphamultiply')
        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.draw(image, quad, dx, dy, rot or 0, sx, sy, ox, oy)
        love.graphics.setShader()
        love.graphics.setBlendMode(oldMode, oldAlpha)
        love.graphics.setColor(cr, cg, cb, ca)
    end

    -- When dying (but not reviving), Render.lua normally draws the unit.
    -- We only handle manual drawing if the unit is effectively hidden in Render.lua (reviving/revived).
    -- However, we MUST handle outlines and certain effects even for dying units.
    local isRevivState = (ru.dying and ru.reviving) or ru.revivedAlready

    -- Prevent duplicate drawing in layered rendering systems
    local frame = _G.frameCount or 0
    if ru._lastOverdrivePostFrame == frame then
        -- Cleanup if we decided to skip duplication
        if not ru._useManualCleanup and ru._render2Pushed then
            love.graphics.pop()
            ru._render2Pushed = false
        end
        return
    end
    ru._lastOverdrivePostFrame = frame

    -- Manual draw for reviving units (mirrored from render.lua with grade color swap)
    if isRevivState then
        local r, g, b, a = love.graphics.getColor()
        love.graphics.setColor(1, 1, 1, 1)

        -- Apply Grade Color Swap for dying/reviving units (Fix for Resurrection Imprint color mismatch)
        local grade = ru.grade or 'normal'
        local colors = GRADE_UNIT_COLORS[grade]
        local sym = ru.sym or ru.symbol
        local isSwappable = (sym == 'W' or sym == 'S' or sym == 'A' or sym == 'H' or sym == 'M' or sym == 'D')

        local useShader = false
        if isSwappable and colors then
            local sh = getUnitColorSwapShader()
            love.graphics.setShader(sh)
            useShader = true

            -- Set up color swap uniforms (mirrored from render.lua)
            if sym == 'D' then
                sh:send('u_swapClothesH', true)
                sh:send('u_srcClothesH', { 0.596, 0.847, 0.973 })
                sh:send('u_dstClothesH', colors.clothesH or colors.clothes)
                if colors.cloakH then
                    sh:send('u_swapCloak', true)
                    sh:send('u_srcCloakH', { 0.816, 0.063, 0.000 })
                    sh:send('u_srcCloakC', { 0.565, 0.063, 0.000 })
                    sh:send('u_dstCloakH', colors.cloakH)
                    sh:send('u_dstCloakC', colors.cloak)
                else
                    sh:send('u_swapCloak', false)
                end
            else
                sh:send('u_swapClothesH', false)
                sh:send('u_swapCloak', false)
            end

            sh:send('u_srcClothes', { 0.376, 0.596, 0.910 })
            sh:send('u_srcShadow', { 0.251, 0.345, 0.753 })
            sh:send('u_dstClothes', colors.clothes)
            sh:send('u_dstShadow', colors.shadow)

            if colors.ironHighlight then
                sh:send('u_swapIron', true)
                sh:send('u_srcIronH', { 0.710, 0.839, 0.871 })
                sh:send('u_srcIronC', { 0.549, 0.678, 0.776 })
                sh:send('u_srcIronS', { 0.353, 0.482, 0.580 })
                sh:send('u_dstIronH', colors.ironHighlight)
                sh:send('u_dstIronC', colors.ironColor)
                sh:send('u_dstIronS', colors.ironShadow)
            else
                sh:send('u_swapIron', false)
            end
            sh:send('u_tolerance', 0.01)
            sh:send('u_judgementActive', false)
            if sh:hasUniform('u_poisonStrength') then sh:send('u_poisonStrength', 0) end
            if sh:hasUniform('u_chillStrength') then sh:send('u_chillStrength', 0) end
        end

        love.graphics.draw(image, quad, dx, dy, rot or 0, sx, sy, ox, oy)
        if useShader then love.graphics.setShader() end

        -- Manual Hit Flash: Render.lua's hitflash is broken (ignores facing/rotation).
        if ru.hitFlash and ru.hitFlash.t and (ru.hitFlash.t < (ru.hitFlash.dur or 0.16)) then
            local u = math.max(0, math.min(1, ru.hitFlash.t / (ru.hitFlash.dur or 0.16)))
            local flashAlpha = (1 - u) *
                (const and const.ui and const.ui.battle and const.ui.battle.hitFlashMaxAlpha or 0.6)
            local sh = getSilhouetteShader()
            if sh then
                love.graphics.setShader(sh)
                sh:send('u_color', { 1, 1, 1, flashAlpha })
                love.graphics.draw(image, quad, dx, dy, rot or 0, sx, sy, ox, oy)
                love.graphics.setShader()
            end
        end
        love.graphics.setColor(r, g, b, a)
    end

    -- 0. Hover Outline: Check if highlighted and draw flipped outline (Fix for Flip Outline bug)
    -- We draw it here because sx/sy/dx/dy are already processed for facing by render.lua's applyFacing.
    local ui = _G.ui
    local isHighlighted = false
    if ui and ui.tooltip and ui.tooltip.isHighlighted then
        if ui.tooltip:isHighlighted(ru.isEnemy and 'enemy' or 'ally', ru) then
            isHighlighted = true
        elseif ui.tooltip:isHighlighted('roster', ru) then
            isHighlighted = true
        end
    end

    if isHighlighted then
        local grade = ru.grade or 'normal'
        local oc = { 1, 1, 1, 1 }

        -- Special: Absorb hover colors (Purple)
        -- The unit being held (Victim) ONLY turns purple when it's actively overlapping another unit (Absorber) for absorption.
        -- Otherwise, it keeps its natural grade color.
        local isVictimBeingAbsorbed = false
        if ui.tooltip and ui.tooltip._heldRef == ru and ui.tooltip._predTarget then
            isVictimBeingAbsorbed = true
        end

        if isVictimBeingAbsorbed then
            oc = { 0.7, 0.4, 1.0, 1.0 }
        elseif ru.jackpot5th == true then
            oc = { prism = true }
        elseif grade == 'advanced' then
            oc = { 0.5, 1.0, 0.6, 1 }
        elseif grade == 'rare' then
            oc = { 0.5, 0.8, 1.0, 1 }
        elseif grade == 'legendary' then
            oc = { 1.0, 0.9, 0.4, 1 }
        end

        if ui.tooltip.drawOutlineImage then
            -- Disable outerOnly (false) to ensure a solid outline and match previous reliable behavior.
            -- We pass 'ru' at the end to allow drawOutlineImage to detect if this is the selected unit and apply the pulse effect.
            ui.tooltip:drawOutlineImage(image, dx, dy, sx, sy, ox, oy, oc, false, nil, nil, nil, nil, nil, quad, ru, getUnitAsset(ru, image))
        end
    end

    -- Revival Flash Effect: Glittering shimmer
    if ru.reviving then
        -- Skip the shimmer if the unit is currently in a damage flash (to avoid messy silhouette overlaps)
        local isHitFlashing = ru.hitFlash and (ru.hitFlash.t < (ru.hitFlash.dur or 0.16))

        if not isHitFlashing then
            local t = love.timer.getTime()
            -- High frequency flicker for glittering feel
            local flicker = (math.sin(t * 22) * 0.5 + 0.5)

            -- Slightly more intense when actually rising
            local intensity = (ru.anim and ru.anim.reverse) and 0.6 or 0.4
            local flashAlpha = 0.2 + intensity * flicker

            love.graphics.setBlendMode('add')
            -- Golden-white shimmer
            local shimmer = 0.85 + 0.15 * love.math.noise(t * 15)
            love.graphics.setColor(shimmer, shimmer, shimmer * 0.8, flashAlpha)
            love.graphics.draw(image, quad, dx, dy, rot or 0, sx, sy, ox, oy)
            love.graphics.setBlendMode('alpha')
        end
    end

    -- 1. Overdrive Active State: Unit Flicker
    if ru._overdriveActive then
        local t = ru._overdriveAuraT or 0
        local flicker = (math.sin(t * 18) * 0.5 + 0.5)
        local flashAlpha = 0.28 + 0.42 * flicker

        love.graphics.setBlendMode('add')
        love.graphics.setColor(1, 0.32, 0, flashAlpha)
        love.graphics.draw(image, quad, dx, dy, rot or 0, sx, sy, ox or 0, oy or 0)
        love.graphics.setBlendMode('alpha')
    end

    -- Enlarge Active Visual: Subtle Golden Pulse
    if (ru.enlargeScale or 0) > 1.001 then
        local t = love.timer.getTime()
        -- Slower, grander pulse for "giant" feel
        local flicker = (math.sin(t * 5) * 0.5 + 0.5)
        local flashAlpha = 0.05 + 0.15 * flicker

        love.graphics.setBlendMode('add')
        -- Gold/Yellow tint (#FFD700)
        love.graphics.setColor(1.0, 0.84, 0.0, flashAlpha)
        love.graphics.draw(image, quad, dx, dy, rot or 0, sx, sy, ox or 0, oy or 0)
        love.graphics.setBlendMode('alpha')
    end

    drawPrecisionShotChargeSpark(ru, image, quad, dx, dy, sx, sy, ox, oy)
    drawHeadshotAimSpark(ru, image, quad, dx, dy, sx, sy, ox, oy)

    -- 2. Majesty Debuff Effect: 2 Descending Red Arrows above head
    if ru.side == 'enemy' and _majestyLevel > 0 then
        local _, _, qw, qh = quad:getViewport()

        -- Use precise metrics for centering atop the head (Anchored to IDLE frame 1 for stability)
        local cx, cy, ty = qw / 2, qh / 2, 0
        local asset = getUnitAsset(ru, image)
        local targetQuad = (asset and asset.quads and asset.quads.idle and asset.quads.idle[1]) or quad
        local bcx, bcy, bty = getAssetFrameMetrics(asset, targetQuad)
        if bcx then
            cx, cy, ty = bcx, bcy, bty
        end

        local vcx = dx + (cx - (ox or 0)) * sx
        -- Top of the head in screen coords
        local vty = dy + (ty - (oy or 0)) * sy

        -- Use game-time (_majestyT) for smooth frame-locked animation
        love.graphics.setLineStyle('smooth')

        for i = 1, 2 do
            -- Slightly faster speed
            local speed = 0.85
            local offset = (i - 1) * 0.5
            -- Use ru.id for a stable per-unit random seed
            local seed = (ru.id or 0) * 0.1
            local p = math.fmod(_majestyT * speed + offset + seed, 1.0)

            local alpha = math.sin(p * math.pi) * 0.8
            -- Space them evenly (centered around vcx)
            local cx = vcx + (i - 1.5) * 10
            -- Smooth descending range (Shifted 4px lower to be closer to the head)
            local yBase = vty - 14 + p * 15

            -- Lighter, softer red for the debuff arrow icons
            love.graphics.setColor(1.0, 0.35, 0.35, alpha)

            -- Clean Vector Arrow (Restored to previous preferred size)
            local sw, sh = 1.2, 3.5 -- Restored size
            local hw, hh = 5.0, 3.0 -- Restored size

            -- Stem
            love.graphics.rectangle('fill', cx - sw / 2, yBase - sh - hh, sw, sh)
            -- Head (Downward Triangle)
            love.graphics.polygon('fill',
                cx - hw / 2, yBase - hh,
                cx + hw / 2, yBase - hh,
                cx, yBase
            )
        end
        love.graphics.setColor(1, 1, 1, 1) -- RESTORE COLOR to white
        love.graphics.setLineStyle('rough')
        love.graphics.setBlendMode('alpha')
    end

    -- 3. Poison status: Dull dark green tint and bubbles
    if ru.poison and ru.poison.dur and ru.poison.dur > 0 then
        local t = love.timer.getTime()
        local absSx = math.abs(sx or 1)
        local absSy = math.abs(sy or 1)
        -- Dull dark green flicker
        local flicker = (math.sin(t * 8) * 0.5 + 0.5)
        local greenAlpha = 0.2 + 0.3 * flicker

        -- A: Apply Multiply Tint (SICKNESS)
        -- We use a shader to multiply the screen content ONLY where the sprite alpha exists.
        -- This avoids the "black box" / square issue by using a neutral multiplier (1,1,1) for transparent areas.
        local sh = getPoisonShader()
        love.graphics.setShader(sh)

        local stackFactor = math.min(1.0, (ru.poisonStacks or 1) / 3)
        -- Intense dark green values (Aggressive target reduction of Red/Blue)
        local tr = 1.0 - 0.95 * stackFactor
        local tg = 1.0 - 0.25 * stackFactor
        local tb = 1.0 - 0.95 * stackFactor
        sh:send('u_tint', { tr, tg, tb })

        love.graphics.setBlendMode('multiply', 'premultiplied')
        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.draw(image, quad, dx, dy, rot or 0, sx, sy, ox or 0, oy or 0)
        love.graphics.setShader()

        -- B: Apply Additive Glow (FLICKER)
        love.graphics.setBlendMode('add')
        -- Stronger toxic green glow
        love.graphics.setColor(0.02, 0.25 * stackFactor, 0.02, greenAlpha)
        love.graphics.draw(image, quad, dx, dy, rot or 0, sx, sy, ox or 0, oy or 0)

        -- Exact sprite center (excluding alpha)
        local cx = dx
        local cy = dy
        -- Fallback to quad center if visual offset isn't available
        if not ru._visCenterXOff then
            local _, _, qw, qh = quad:getViewport()
            cx = dx + (qw * 0.5 - ox) * sx
            cy = dy + (qh * 0.5 - oy) * sy
        else
            cx = dx + ru._visCenterXOff
            cy = dy + ru._visCenterYOff
        end

        -- Rising pixelated "bubbles" (circular feeling)
        local numBubbles = 4
        -- Get visual width for bounding the horizontal spread
        local visW = ru._visWidth or (absSx * 20)
        local spread = (visW * 0.45) -- Keep within 45% of visual width from center

        for i = 1, numBubbles do
            local bt = (t * 0.55 + i * 0.25) % 1.0
            -- Constrain horizontal movement to unit width
            local bx = cx + (math.sin(i * 15 + t * 2.5) * spread)
            local by = cy - (bt * 22) * absSy
            -- Reduced size as requested
            local size = math.max(1.5, math.floor(3 * (1 - bt) * absSx + 0.5))

            love.graphics.setColor(0.1, 0.8, 0.1, 0.7 * (1 - bt))
            love.graphics.circle('fill', bx, by, size * 0.5)

            -- Small bright core for each bubble
            love.graphics.setColor(0.4, 1.0, 0.4, 0.5 * (1 - bt))
            love.graphics.circle('fill', bx, by, size * 0.2)
        end
        love.graphics.setBlendMode('alpha')
    end

    -- 4. Poison Hit Flash: Entire sprite flickers green on damage
    if ru.poisonHitFlash then
        local p = clamp(ru.poisonHitFlash.t / ru.poisonHitFlash.dur, 0, 1)
        local alpha = 0.8 * (1 - p) -- Fade out
        local sh = getSilhouetteShader()
        if sh then
            love.graphics.setShader(sh)
            sh:send('u_color', { 0.1, 1.0, 0.1, alpha }) -- Pure toxic green
            love.graphics.setBlendMode('add')
            love.graphics.setColor(1, 1, 1, 1)
            love.graphics.draw(image, quad, dx, dy, rot or 0, sx, sy, ox or 0, oy or 0)
            love.graphics.setShader()
            love.graphics.setBlendMode('alpha')
        end
    end

    -- Bleed Tick Flash: Entire sprite flickers crimson on tick damage
    if ru.bleedHitFlash then
        local p = clamp(ru.bleedHitFlash.t / ru.bleedHitFlash.dur, 0, 1)
        local alpha = 0.8 * (1 - p) -- Fade out sharply
        local sh = getSilhouetteShader()
        if sh then
            love.graphics.setShader(sh)
            sh:send('u_color', { 0.95, 0.02, 0.1, alpha }) -- Deep crimson red
            love.graphics.setBlendMode('add')
            love.graphics.setColor(1, 1, 1, 1)
            love.graphics.draw(image, quad, dx, dy, rot or 0, sx, sy, ox or 0, oy or 0)
            love.graphics.setShader()
            love.graphics.setBlendMode('alpha')
        end
    end

    -- 5. Self Destruct Priming Flash
    if ru.selfDestructing and ru.selfDestructT and ru.selfDestructDur then
        local p = clamp(ru.selfDestructT / ru.selfDestructDur, 0, 1)
        -- Brighten up significantly toward the end
        local alpha = p * 0.95

        local sh = getSilhouetteShader()
        if sh then
            love.graphics.setShader(sh)
            -- Bright white/yellowish flash
            sh:send('u_color', { 1.0, 1.0, 0.8, alpha })
            love.graphics.setBlendMode('add')
            love.graphics.setColor(1, 1, 1, 1)
            love.graphics.draw(image, quad, dx, dy, rot or 0, sx, sy, ox or 0, oy or 0)
            love.graphics.setShader()
            love.graphics.setBlendMode('alpha')
        end
    end

    -- Stun Effect (Earthquake style: Darken + Spinning Stars)
    if ru and (ru.stunT or 0) > 0 then
        local r, g, b, a = love.graphics.getColor()
        local oxEff, oyEff = ox or 0, oy or 0

        -- Darken the sprite with a tinted overlay (matches Earthquake style)
        love.graphics.setColor(0.55, 0.55, 0.7, 0.6 * a)
        love.graphics.draw(image, quad, dx, dy, rot or 0, sx, sy, oxEff, oyEff)

        -- Spinning Stars above the unit's head (Impact style)
        local t = love.timer.getTime() * 5.0
        local _, _, qw, qh = quad:getViewport()
        local frameH = qh or 32
        local scaleY = math.abs(sy or 1)

        -- If dy is center, then sprite top is dy - (oy * scaleY)
        -- In render.lua standard, ox=frameW/2, oy=frameH/2
        local headY = dy - (oyEff * sy) - 6

        -- Align stun stars with HP bar center (Unit logical center)
        -- HP bar uses u.x (ignoring sprite shifts), so we should do the same to prevent "jagged" effect.
        local flareOff = (ru and ((ru.subclass == '플레어') or (ru.subclassName == '플레어'))) and -2 or 0
        local headX
        if ru and ru.x then
            headX = math.floor(ru.x + flareOff + 0.5)
        else
            headX = dx - (oxEff * sx) + (qw * 0.5 * sx)
        end

        love.graphics.setColor(1, 0.9, 0.2, a)
        local rx, ry = 14, 5
        for i = 0, 2 do
            local angle = t + (i * (math.pi * 2 / 3))
            local kx = headX + math.cos(angle) * rx
            local ky = headY + math.sin(angle) * ry
            love.graphics.polygon('fill', kx, ky - 3, kx + 2, ky, kx, ky + 3, kx - 2, ky)
        end

        love.graphics.setColor(r, g, b, a)
    end

    -- Amplify Shield VFX: Side-profile shield drawn in front of warrior/knight while invulnerable
    if ru.sym == 'W' and ru.invuln and not ru.dying and hasImprintId(ru, 'amplify') then
        local isKnight = (ru.subclassName == '기사' or ru.subclass == 'MiniSwordMan03' or ru.subclassKey == 'MiniSwordMan03')

        -- Track stamp start time (reset when shield re-activates)
        if not ru._amplifyShieldStampStart then
            ru._amplifyShieldStampStart = love.timer.getTime()
        end

        local _, _, qw, qh = quad:getViewport()
        local t = love.timer.getTime()
        local elapsed = t - ru._amplifyShieldStampStart

        -- Stamp scale: punches in large (1.7x), quickly snaps to 1.0 and stays
        local stampAnimDur = 0.35
        local stampScale = 1.0
        if elapsed < stampAnimDur then
            local p = elapsed / stampAnimDur
            stampScale = 1.0 + math.exp(-p * 8) * 0.70
        end

        -- Impact flash: sharp white burst at the moment of appearance
        local impactAlpha = 0.0
        if elapsed < 0.55 then
            impactAlpha = (1.0 - elapsed / 0.55) * 0.65
        end

        local pulse     = 0.55 + 0.20 * math.sin(t * 6)
        local sprW      = qw * absSx
        local sprH      = qh * absSy
        local facingDir = (sx >= 0) and 1 or -1
        -- Sprite visual center in screen space
        local cx        = dx + (qw * 0.5 - (ox or 0)) * sx
        local cy        = dy + (qh * 0.42 - (oy or 0)) * sy
        -- Shield center: slightly in front of warrior, shifted left (reduced offset)
        local shx       = cx + facingDir * sprW * 0.12
        local shy       = cy + sprH * 0.42
        -- Amplify imprint level → shield size scale (level 1=1.0 ~ level 5=1.4)
        local ampLevel  = 1
        do
            local imps = ru.imprints or ru.imps or (ru.unit and (ru.unit.imprints or ru.unit.imps))
            if imps then
                for _, imp in pairs(imps) do
                    if imp and imp.id == 'amplify' then
                        ampLevel = tonumber(imp.level) or 1
                        break
                    end
                end
            end
        end
        local levelSizeMult = 1.0 + (ampLevel - 1) * 0.10 -- +10% per level

        -- Side-profile shield: narrow width, tall, diagonal bottom (edge-on perspective)
        local sw            = sprW * 0.05 * stampScale * levelSizeMult -- thin half-width (side view)
        local sht           = sprH * 0.24 * stampScale * levelSizeMult -- half-height
        -- Warrior shield polygon (simple diagonal-bottom quad)
        local pts           = {
            shx - sw, shy - sht,
            shx + sw, shy - sht,
            shx + sw, shy + sht * 0.65,
            shx - sw, shy + sht * 0.50,
        }

        love.graphics.setBlendMode('alpha')
        if isKnight then
            -- Knight: same side-profile thin shape as warrior, but symmetric pointed bottom + steel-silver color
            local kPts = {
                shx - sw, shy - sht,         -- top-left
                shx + sw, shy - sht,         -- top-right
                shx + sw, shy + sht * 0.60,  -- right shoulder
                shx, shy + sht * 0.82,       -- bottom center (less sharp)
                shx - sw, shy + sht * 0.60,  -- left shoulder
            }
            local baseAlpha = 0.75 + pulse * 0.25
            -- Warm steel: slight red tint
            love.graphics.setColor(1.0, 0.78, 0.78, baseAlpha)
            love.graphics.polygon('fill', kPts)
            -- Impact burst
            if impactAlpha > 0 then
                love.graphics.setColor(1.0, 0.88, 0.88, impactAlpha)
                love.graphics.polygon('fill', kPts)
            end
        else
            -- Warrior shield: plain white
            love.graphics.setColor(1, 1, 1, 0.70 + pulse * 0.30)
            love.graphics.polygon('fill', pts)
            if impactAlpha > 0 then
                love.graphics.setColor(1, 1, 1, impactAlpha)
                love.graphics.polygon('fill', pts)
            end
        end
        love.graphics.setColor(1, 1, 1, 1)
    else
        -- Clear stamp timer so it replays next time shield activates
        ru._amplifyShieldStampStart = nil
    end

    -- Constant blind icon removed per user request
    if not ru._useManualCleanup and ru._render2Pushed then
        love.graphics.pop()
        ru._render2Pushed = false
    end
end

-- Same pipeline as absorb-mode purple glow (main.lua): inner tint + DrawFX-style ImageGlow on alpha boundary.
-- Full virtual game canvas (caller uses push + origin so this sits at 0,0 .. getDimensions).
function M.drawRosterSpawnScreenEdgeGlow(battlefield, ui)
    if not (battlefield and battlefield.rosterUnits) then return end
    local ruPick = nil
    local bestEnv = -1
    for _, ru in ipairs(battlefield.rosterUnits) do
        if ru and ru.firstSpawnSheetFx then
            local fx = ru.firstSpawnSheetFx
            local fd = fx.frameDur or (0.70 / 8)
            local nf = math.max(1, fx.frames or 8)
            local totalDur = math.max(1e-4, fd * nf)
            local prog = clamp((fx.t or 0) / totalDur, 0, 1)
            local env = math.sin(math.pi * prog)
            if env > bestEnv then
                bestEnv = env
                ruPick = ru
            end
        end
    end
    if not ruPick or bestEnv < 0.03 then return end

    local cfg = (ui and ui.battle and ui.battle.absorb) or (ui and ui.absorb) or {}
    local isPrism = (ruPick.grade == 'prism')
    local pal = rosterSpawnFxPalette(ruPick.grade)
    local rr = pal.hi[1] * 0.32 + pal.glow[1] * 0.68
    local gg = pal.hi[2] * 0.32 + pal.glow[2] * 0.68
    local bb = pal.hi[3] * 0.32 + pal.glow[3] * 0.68
    if isPrism then
        rr, gg, bb = 0.74, 0.48, 1.0
    end

    local vw = ui and ui.virtual and ui.virtual.W
    local vh = ui and ui.virtual and ui.virtual.H
    if not vw or not vh then
        vw, vh = love.graphics.getDimensions()
    end
    vw = math.floor(vw + 0.5)
    vh = math.floor(vh + 0.5)

    local img = getSpawnEdgeGlowMaskImage(vw, vh)
    if not img then return end
    local iw, ih = img:getWidth(), img:getHeight()
    if iw <= 0 or ih <= 0 then return end

    -- Bleed in virtual px so scaled rim reaches framebuffer edges after integer upscale.
    local bleed = 2
    local bx, by = -bleed, -bleed
    local sx = (vw + bleed * 2) / vw
    local sy = (vh + bleed * 2) / vh

    -- Large maxRadius so additive glow reaches further inward from the screen edges (virtual px).
    local maxR = (cfg.glowMaxRadiusPx or 15) + 16
    local falloff = math.max(1.5, (cfg.glowFalloff or 1.0) * 1.55)
    local baseAlpha = (cfg.glowAlpha or 0.90) * bestEnv * 1.12
    local thresh = cfg.outlineAlphaThreshold or 0.01
    local tintA = (cfg.innerTintAlpha or 0.25) * bestEnv * 1.10

    local bm, am = love.graphics.getBlendMode()

    -- Pass 1: subtle inner tint (matches absorb multiply pass)
    love.graphics.setBlendMode('alpha', 'alphamultiply')
    love.graphics.setShader()
    love.graphics.setColor(rr, gg, bb, tintA)
    love.graphics.draw(img, bx, by, 0, sx, sy)
    love.graphics.setColor(1, 1, 1, 1)

    -- Pass 2: outward glow (additive), same uniforms as absorb
    local sh = getSpawnPaperStyleImageGlowShader()
    if sh then
        love.graphics.setBlendMode('add', 'alphamultiply')
        love.graphics.setShader(sh)
        sh:send('texelStep', { 1.0 / iw, 1.0 / ih })
        sh:send('glowColor', { rr, gg, bb, 1.0 })
        sh:send('prismMode', isPrism and 1.0 or 0.0)
        sh:send('u_time', ((love.timer and love.timer.getTime and love.timer.getTime()) or 0) % 10000)
        sh:send('threshold', thresh)
        sh:send('maxRadius', maxR)
        sh:send('falloff', falloff)
        sh:send('baseAlpha', baseAlpha)
        local t = (love.timer and love.timer.getTime and love.timer.getTime()) or 0
        local freq = cfg.glowPulseHz or 1.2
        local s = (math.sin(2 * math.pi * freq * t) * 0.5 + 0.5)
        local pulse = 0.6 + 0.4 * s
        sh:send('pulse', pulse)
        love.graphics.draw(img, bx, by, 0, sx, sy)
        love.graphics.setShader()
    end

    if am ~= nil then
        love.graphics.setBlendMode(bm, am)
    else
        love.graphics.setBlendMode(bm)
    end
end

-- Draw the Overdrive Slice effect on enemies (Single diagonal slash)
function M.drawOverdriveState(ui, battlefield, allySize)
    if not (battlefield and battlefield.allies) then return end

    for _, e in ipairs(_itemEffects) do
        if e.type == 'slice' then
            local p = clamp(e.t / e.dur, 0, 1)
            local alpha = 0.9 * (1 - p * p)
            local len = 24 + p * 12 -- Slightly larger (was 16+p*8)
            local w = 7 * (1 - p)   -- Even thicker (was 4)

            love.graphics.push()
            love.graphics.translate(e.x, e.y)

            love.graphics.setBlendMode('add')

            -- Helper to draw one slash
            local function drawSlash(angle)
                love.graphics.push()
                love.graphics.rotate(angle)

                -- AAA Fireback Purple Palette (Sharp & Minimalist)
                -- 1. Outer Glow (Soft Deep Violet)
                love.graphics.setColor(0.50, 0.05, 0.80, alpha * 0.4)
                love.graphics.polygon('fill', -len / 2, 0, 0, -w / 1.2, len / 2, 0, 0, w / 1.2)

                -- 2. Main Body (Vibrant "Fireback" Purple)
                love.graphics.setColor(0.70, 0.15, 0.95, alpha)
                love.graphics.polygon('fill', -len / 2.2, 0, 0, -w / 2.5, len / 2.2, 0, 0, w / 2.5)

                -- 3. Sharp Core (Pure White highlight for "AAA" impact feel)
                love.graphics.setColor(1.0, 1.0, 1.0, alpha * 0.9)
                love.graphics.rectangle('fill', math.floor(-len / 2 + 0.5), -0.5, math.floor(len + 0.5), 1)

                love.graphics.pop()
            end

            -- Single sharp slash (Removing the 'X' cross per user request)
            drawSlash(-math.pi * 0.25)

            love.graphics.setBlendMode('alpha')
            love.graphics.pop()
        elseif e.type == 'soul_extract' then
            local p = clamp(e.t / e.dur, 0, 1)
            -- High intensity "Zap" curve
            local alpha = (1 - p * p)
            local scale = (p < 0.2) and (p / 0.2) or (1.0 - (p - 0.2) / 0.8) ^ 2
            local halfW = math.floor(20 * scale + 0.5)
            local halfH = math.floor(4 * scale + 0.5)

            love.graphics.push()
            love.graphics.translate(e.x, e.y)
            love.graphics.setBlendMode('add')

            -- AAA Soul Extract: Sharp Horizontal Pierce + Core Flash
            -- 1. Outer Glow (Deep Purple)
            love.graphics.setColor(0.5, 0.05, 0.8, alpha * 0.4)
            love.graphics.polygon('fill', -halfW * 1.2, 0, 0, -halfH * 1.5, halfW * 1.2, 0, 0, halfH * 1.5)

            -- 2. Main Piercing Light (Vibrant Purple)
            love.graphics.setColor(0.75, 0.25, 1.0, alpha)
            -- Very thin, sharp horizontal diamond
            love.graphics.polygon('fill', -halfW, 0, 0, -halfH, halfW, 0, 0, halfH)
            -- Very thin, sharp vertical spike (smaller)
            love.graphics.polygon('fill', -halfH, 0, 0, -halfW * 0.6, halfH, 0, 0, halfW * 0.6)

            -- 3. Sharp White Center (Pixel cross)
            love.graphics.setColor(1.0, 1.0, 1.0, alpha * 0.9)
            local coreS = math.floor(3 * scale + 0.5)
            love.graphics.rectangle('fill', -coreS, 0, coreS * 2, 1)
            love.graphics.rectangle('fill', 0, -coreS, 1, coreS * 2)

            love.graphics.setBlendMode('alpha')
            love.graphics.pop()
        elseif e.type == 'knockback' then
            local p = clamp(e.t / e.dur, 0, 1)
            local alpha = 0.9 * (1 - p)
            local s = math.floor(1 + p * 10 + 0.5)
            local cx, cy = math.floor(e.x + 0.5), math.floor(e.y + 0.5)

            love.graphics.setBlendMode('add')
            -- Pixelated cross impact (Blueish)
            love.graphics.setColor(0.5, 0.7, 1.0, alpha)
            love.graphics.rectangle('fill', cx - s, cy, s * 2, 1)
            love.graphics.rectangle('fill', cx, cy - s, 1, s * 2)

            -- Inner white core
            local s2 = math.floor(s * 0.4 + 0.5)
            love.graphics.setColor(1, 1, 1, alpha)
            love.graphics.rectangle('fill', cx - s2, cy, s2 * 2, 1)
            love.graphics.rectangle('fill', cx, cy - s2, 1, s2 * 2)
            love.graphics.setBlendMode('alpha')
        elseif e.type == 'bash' then
            local p = clamp(e.t / e.dur, 0, 1)
            local alpha = 1.0 * (1 - p)
            local s = math.floor(1 + p * 8 + 0.5)
            local cx, cy = math.floor(e.x + 0.5), math.floor(e.y + 0.5)

            love.graphics.setBlendMode('add')
            -- Golden pixelated star/cross
            love.graphics.setColor(1, 0.9, 0.3, alpha)
            love.graphics.rectangle('fill', cx - s, cy, s * 2, 1)
            love.graphics.rectangle('fill', cx, cy - s, 1, s * 2)
            love.graphics.rectangle('fill', cx - s + 2, cy - s + 2, 1, 1)
            love.graphics.rectangle('fill', cx + s - 2, cy - s + 2, 1, 1)
            love.graphics.rectangle('fill', cx - s + 2, cy + s - 2, 1, 1)
            love.graphics.rectangle('fill', cx + s - 2, cy + s - 2, 1, 1)

            love.graphics.setColor(1, 1, 1, alpha)
            love.graphics.rectangle('fill', cx - 1, cy - 1, 2, 2)
            love.graphics.setBlendMode('alpha')
        elseif e.type == 'bleed_slash' then
            local p = clamp(e.t / e.dur, 0, 1)
            local alpha = 0.9 * (1 - p * p)
            local len = 24 + p * 12
            local w = 7 * (1 - p)

            love.graphics.push()
            love.graphics.translate(e.x, e.y)
            love.graphics.setBlendMode('add')

            local function drawSlash(angle)
                love.graphics.push()
                love.graphics.rotate(angle)

                -- Outer glow (Crimson)
                love.graphics.setColor(1.0, 0.05, 0.15, alpha * 0.4)
                love.graphics.polygon('fill', -len / 2, 0, 0, -w / 1.2, len / 2, 0, 0, w / 1.2)

                -- Main Body (Vibrant Crimson)
                love.graphics.setColor(1.0, 0.15, 0.25, alpha)
                love.graphics.polygon('fill', -len / 2.2, 0, 0, -w / 2.5, len / 2.2, 0, 0, w / 2.5)

                -- Sharp Core (White highlight)
                love.graphics.setColor(1.0, 1.0, 1.0, alpha * 0.9)
                love.graphics.rectangle('fill', math.floor(-len / 2 + 0.5), -0.5, math.floor(len + 0.5), 1)

                love.graphics.pop()
            end

            drawSlash(math.pi * 0.25)
            drawSlash(-math.pi * 0.25)

            love.graphics.setBlendMode('alpha')
            love.graphics.pop()
        elseif e.type == 'bleed_tick' then
            local p = clamp(e.t / e.dur, 0, 1)
            local alpha = 1.0 * (1 - p)
            local s = math.floor(2 + p * 5 + 0.5)
            local cx, cy = math.floor(e.x + 0.5), math.floor(e.y + p * 3 + 0.5)

            love.graphics.setBlendMode('add')
            love.graphics.setColor(1.0, 0.05, 0.1, alpha * 0.9)
            love.graphics.rectangle('fill', cx - s, cy, s * 2, 1)
            love.graphics.rectangle('fill', cx, cy - s, 1, s * 2)

            love.graphics.setColor(1.0, 0.6, 0.6, alpha)
            love.graphics.rectangle('fill', cx - 1, cy - 1, 2, 2)
            love.graphics.setBlendMode('alpha')
        elseif e.type == 'poison_tick' then
            local p = clamp(e.t / e.dur, 0, 1)
            local alpha = 1.0 * (1 - p)
            -- Balanced size: not too small to miss, not too large to be distracting
            local s = math.floor(3 + p * 6 + 0.5)
            local cx, cy = math.floor(e.x + 0.5), math.floor(e.y + 0.5)

            love.graphics.setBlendMode('add')
            -- Sharp toxic green "tick" burst (Balanced thickness)
            love.graphics.setColor(0.0, 1.0, 0.0, alpha * 0.9)
            -- Horizontal/Vertical spike lines (1px thickness for sharpness)
            love.graphics.rectangle('fill', cx - s, cy, s * 2, 1)
            love.graphics.rectangle('fill', cx, cy - s, 1, s * 2)

            -- Bright core
            love.graphics.setColor(0.9, 1.0, 0.9, alpha)
            love.graphics.rectangle('fill', cx - 1, cy - 1, 2, 2)
            love.graphics.setBlendMode('alpha')
        elseif e.type == 'blood_surge_hit' then
            -- Rapid crimson X-slash impact for BloodSurge hits
            local p      = clamp(e.t / e.dur, 0, 1)
            local alpha  = 0.95 * (1 - p * p)
            local len    = 10 + p * 8
            local w      = 5 * (1 - p)
            local cx, cy = math.floor(e.x + 0.5), math.floor(e.y + 0.5)

            love.graphics.push()
            love.graphics.translate(cx, cy)
            love.graphics.setBlendMode('add')

            -- Outer glow: blood red
            love.graphics.setColor(1.0, 0.05, 0.1, alpha * 0.5)
            love.graphics.polygon('fill', -len / 2, 0, 0, -w / 1.5, len / 2, 0, 0, w / 1.5)

            -- X cross (two diagonal slashes)
            for _, ang in ipairs({ math.pi * 0.22, -math.pi * 0.22 }) do
                love.graphics.push()
                love.graphics.rotate(ang)
                love.graphics.setColor(1.0, 0.12, 0.18, alpha)
                love.graphics.polygon('fill', -len / 2.2, 0, 0, -w / 2.8, len / 2.2, 0, 0, w / 2.8)
                -- Sharp white core line
                love.graphics.setColor(1.0, 0.85, 0.85, alpha * 0.85)
                love.graphics.rectangle('fill', math.floor(-len / 2 + 0.5), -0.5, math.floor(len + 0.5), 1)
                love.graphics.pop()
            end

            -- Bright core spark
            love.graphics.setColor(1.0, 1.0, 1.0, alpha * 0.9)
            love.graphics.rectangle('fill', cx - 1 - cx, cy - 1 - cy, 2, 2)

            love.graphics.setBlendMode('alpha')
            love.graphics.pop()
        elseif e.type == 'blood_price_tick' then
            -- Self-cost "tick" for Blood Price: darker, heavier pulse with a small ring
            local p = clamp(e.t / e.dur, 0, 1)
            local alpha = 0.95 * (1 - p)
            local s = math.floor(4 + p * 7 + 0.5)
            local cx, cy = math.floor(e.x + 0.5), math.floor(e.y + 0.5)

            love.graphics.setBlendMode('add')
            -- Outer dark-crimson burst
            love.graphics.setColor(0.65, 0.02, 0.06, alpha * 0.85)
            love.graphics.rectangle('fill', cx - s, cy, s * 2, 1)
            love.graphics.rectangle('fill', cx, cy - s, 1, s * 2)
            -- Diagonal accents (subtle "X")
            love.graphics.setColor(1.0, 0.10, 0.14, alpha * 0.55)
            love.graphics.rectangle('fill', cx - s + 1, cy - s + 1, 1, 1)
            love.graphics.rectangle('fill', cx + s - 1, cy - s + 1, 1, 1)
            love.graphics.rectangle('fill', cx - s + 1, cy + s - 1, 1, 1)
            love.graphics.rectangle('fill', cx + s - 1, cy + s - 1, 1, 1)

            -- Faint ring (blood pact aura)
            local r = 4 + p * 6
            love.graphics.setColor(0.90, 0.08, 0.10, alpha * 0.35)
            love.graphics.circle('line', cx, cy, r)

            -- Bright core
            love.graphics.setColor(1.0, 0.85, 0.85, alpha * 0.9)
            love.graphics.rectangle('fill', cx - 1, cy - 1, 2, 2)
            love.graphics.setBlendMode('alpha')
        elseif e.type == 'blood_mist' then
            -- Step 1: strong, short "팍!" blood mist burst around caster sprite
            local p = clamp(e.t / e.dur, 0, 1)
            local alpha = (1.0 - p) ^ 1.6
            local s = (e.s or 1.0)
            local cx, cy = math.floor(e.x + 0.5), math.floor(e.y + 0.5)

            love.graphics.setBlendMode('add')
            -- main puff (dark)
            love.graphics.setColor(0.45, 0.01, 0.03, alpha * 0.85)
            local r1 = (10 + 18 * p) * s
            love.graphics.circle('fill', cx, cy, r1)
            -- bright core splash
            love.graphics.setColor(1.0, 0.10, 0.14, alpha * 0.55)
            local r2 = (6 + 10 * p) * s
            love.graphics.circle('fill', cx, cy, r2)
            -- spatter rays
            love.graphics.setColor(1.0, 0.18, 0.20, alpha * 0.55)
            local ray = (14 + 22 * p) * s
            love.graphics.rectangle('fill', cx - ray, cy, ray * 2, 1)
            love.graphics.rectangle('fill', cx, cy - ray, 1, ray * 2)
            love.graphics.setBlendMode('alpha')
        elseif e.type == 'blood_axe_trail' then
            -- Step 2: thick dark-red diagonal trail (messy swing)
            local p = clamp(e.t / e.dur, 0, 1)
            local alpha = 0.95 * (1 - p * p)
            local cx, cy = e.x, e.y
            local dir = (e.dir or 1) >= 0 and 1 or -1

            love.graphics.push()
            love.graphics.translate(cx, cy)
            love.graphics.setBlendMode('add')
            -- long slash, heavy body
            local len = 64 + p * 18
            local w = (18 * (1 - p)) + 6
            local ang = dir * (-math.pi * 0.33) -- down-right for facing right; mirrored for left

            love.graphics.rotate(ang)
            -- outer dark smear
            love.graphics.setColor(0.20, 0.00, 0.02, alpha * 0.55)
            love.graphics.polygon('fill', -len / 2, 0, 0, -w, len / 2, 0, 0, w)
            -- inner crimson body
            love.graphics.setColor(0.65, 0.02, 0.06, alpha * 0.70)
            love.graphics.polygon('fill', -len / 2.2, 0, 0, -w / 1.8, len / 2.2, 0, 0, w / 1.8)
            -- hot edge highlight
            love.graphics.setColor(1.0, 0.12, 0.16, alpha * 0.40)
            love.graphics.rectangle('fill', math.floor(-len / 2 + 0.5), -1, math.floor(len + 0.5), 2)
            love.graphics.setBlendMode('alpha')
            love.graphics.pop()
        elseif e.type == 'blood_price_hit_x' then
            -- Step 3: strong hit X on struck enemies
            local p = clamp(e.t / e.dur, 0, 1)
            local alpha = 0.98 * (1 - p * p)
            local s = (e.s or 1.0)
            local cx, cy = math.floor(e.x + 0.5), math.floor(e.y + 0.5)

            love.graphics.push()
            love.graphics.translate(cx, cy)
            love.graphics.setBlendMode('add')
            local len = (30 + p * 10) * s
            local w = (10 * (1 - p)) * s + 2
            for _, ang in ipairs({ math.pi * 0.25, -math.pi * 0.25 }) do
                love.graphics.push()
                love.graphics.rotate(ang)
                love.graphics.setColor(0.25, 0.00, 0.02, alpha * 0.45)
                love.graphics.polygon('fill', -len / 2, 0, 0, -w, len / 2, 0, 0, w)
                love.graphics.setColor(1.0, 0.06, 0.10, alpha * 0.75)
                love.graphics.polygon('fill', -len / 2.2, 0, 0, -w / 1.8, len / 2.2, 0, 0, w / 1.8)
                love.graphics.setColor(1.0, 0.85, 0.85, alpha * 0.65)
                love.graphics.rectangle('fill', math.floor(-len / 2 + 0.5), -1, math.floor(len + 0.5), 2)
                love.graphics.pop()
            end
            love.graphics.setColor(1.0, 1.0, 1.0, alpha * 0.85)
            love.graphics.rectangle('fill', -2, -2, 4, 4)
            love.graphics.setBlendMode('alpha')
            love.graphics.pop()
        elseif e.type == 'ruin_tick' then
            local p = clamp(e.t / e.dur, 0, 1)
            local alpha = 1.0 * (1 - p)
            -- Slightly larger than poison for "Annihilation" weight
            local s = math.floor(4 + p * 8 + 0.5)
            local cx, cy = math.floor(e.x + 0.5), math.floor(e.y + 0.5)

            love.graphics.setBlendMode('add')
            -- Deep purple / reddish annihilation burst
            love.graphics.setColor(0.7, 0.1, 1.0, alpha * 0.9)
            -- Diagonal "X" burst for unique look
            for i = -1, 1, 2 do
                for j = -1, 1, 2 do
                    love.graphics.rectangle('fill', cx + (s * 0.3) * i - 1, cy + (s * 0.3) * j - 1, 2, 2)
                end
            end
            -- Horizontal/Vertical spike lines
            love.graphics.rectangle('fill', cx - s, cy, s * 2, 1)
            love.graphics.rectangle('fill', cx, cy - s, 1, s * 2)

            -- Bright magenta core
            love.graphics.setColor(1.0, 0.4, 0.8, alpha)
            love.graphics.rectangle('fill', cx - 1, cy - 1, 2, 2)
            love.graphics.setBlendMode('alpha')
        elseif e.type == 'explosion' then
            if Assets and Assets.projectiles and Assets.projectiles.ExplosionEffect then
                local sprite = Assets.projectiles.ExplosionEffect
                -- Frame selection: 1 to 8
                local frameIndex = math.floor((e.t / e.dur) * sprite.frames) + 1
                if frameIndex < 1 then frameIndex = 1 end
                if frameIndex > sprite.frames then frameIndex = sprite.frames end

                love.graphics.setColor(1, 1, 1, 1)
                -- Draw centered at 2x scale
                love.graphics.draw(
                    sprite.image,
                    sprite.quads[frameIndex],
                    math.floor(e.x),
                    math.floor(e.y),
                    0,
                    2, 2,
                    sprite.frameW / 2, sprite.frameH / 2
                )
            end
            love.graphics.setBlendMode('alpha')
        elseif e.type == 'fire_cone' then
            if Assets and Assets.projectiles and Assets.projectiles.FireCone then
                local sprite = Assets.projectiles.FireCone
                local frameIndex = math.floor((e.t / e.dur) * sprite.frames) + 1
                if frameIndex < 1 then frameIndex = 1 end
                if frameIndex > sprite.frames then frameIndex = sprite.frames end

                love.graphics.setColor(1, 1, 1, 1)
                love.graphics.draw(
                    sprite.image,
                    sprite.quads[frameIndex],
                    math.floor(e.x),
                    math.floor(e.y + 1),
                    0,
                    2, 2,
                    sprite.frameW / 2, sprite.frameH / 2
                )
            end
        elseif e.type == 'meteor' then
            if e.t < e.fallDur then
                if Assets and Assets.projectiles and Assets.projectiles.MeteorFall then
                    local sprite = Assets.projectiles.MeteorFall
                    local p = e.t / e.fallDur
                    local frameIndex = math.floor(p * sprite.frames) + 1
                    frameIndex = math.max(1, math.min(sprite.frames, frameIndex))

                    -- Vertical fall: x is constant, y starts high
                    local startY = -450
                    local yOffset = 15 -- Move final position down slightly
                    local curX = e.x
                    local curY = (e.y + yOffset) + startY * (1 - p)

                    love.graphics.setColor(1, 1, 1, 1)
                    love.graphics.draw(
                        sprite.image,
                        sprite.quads[frameIndex],
                        math.floor(curX),
                        math.floor(curY),
                        0, -- No rotation for pure vertical
                        1.2, 1.2,
                        sprite.frameW / 2, sprite.frameH / 2
                    )
                end
            else
                if Assets and Assets.projectiles and Assets.projectiles.MeteorGround then
                    local sprite = Assets.projectiles.MeteorGround
                    local p = (e.t - e.fallDur) / e.groundDur
                    local frameIndex = math.floor(p * sprite.frames) + 1
                    frameIndex = math.max(1, math.min(sprite.frames, frameIndex))

                    local yOffset = 15
                    love.graphics.setColor(1, 1, 1, 1)
                    love.graphics.draw(
                        sprite.image,
                        sprite.quads[frameIndex],
                        math.floor(e.x),
                        math.floor(e.y + yOffset),
                        0,
                        1.2, 1.2,
                        sprite.frameW / 2, sprite.frameH / 2
                    )
                end
            end
        elseif e.type == 'chain' then
            local p = clamp(e.t / e.dur, 0, 1)
            local alpha = (1 - p)
            local cx1, cy1 = math.floor(e.x1 + 0.5), math.floor(e.y1 + 0.5)
            local cx2, cy2 = math.floor(e.x2 + 0.5), math.floor(e.y2 + 0.5)
            local oldMode, oldAlpha = love.graphics.getBlendMode()
            local oldLineWidth = love.graphics.getLineWidth()
            local cr, cg, cb, ca = love.graphics.getColor()

            love.graphics.setBlendMode('add')

            -- "Travelling Bolt" logic: The line zaps from source to target quickly
            -- Grow phase: 0.0 -> 0.35 (reaches target)
            -- Travel phase: 0.15 -> 0.5 (tail catches up)
            -- Impact phase: 0.35 -> 1.0 (burst and fade)

            local headP = clamp(p / 0.35, 0, 1)
            local tailP = clamp((p - 0.15) / 0.35, 0, 1)

            local hx = cx1 + (cx2 - cx1) * headP
            local hy = cy1 + (cy2 - cy1) * headP
            local tx = cx1 + (cx2 - cx1) * tailP
            local ty = cy1 + (cy2 - cy1) * tailP

            -- High-frequency jitter for electrical energy
            local t = love.timer.getTime()
            local seed = e.x1 + e.y1 + (math.floor(p * 15))
            local jx = (math.sin(t * 70 + seed) * 1.5)
            local jy = (math.cos(t * 75 + seed) * 1.5)

            -- 1. Outer Golden-Yellow Glow (Electrical Zap)
            love.graphics.setColor(1, 0.85, 0.1, alpha * 0.7)
            love.graphics.setLineWidth(4) -- Increased from 3 (requested slight size increase)
            love.graphics.line(tx, ty, hx + jx, hy + jy)

            -- 2. Inner White Core
            love.graphics.setColor(1, 1, 1, alpha)
            love.graphics.setLineWidth(1.8) -- Increased from 1.5
            love.graphics.line(tx, ty, hx + jx, hy + jy)

            -- 3. Lead Particle (The "Pinball")
            if headP > 0 and headP < 1 then
                local ps = 4.5 -- Increased from 4
                love.graphics.setColor(1, 1, 1, alpha)
                love.graphics.rectangle('fill', hx - 1.7 + jx, hy - 1.7 + jy, ps, ps)
                -- Add a small trailing spark
                love.graphics.setColor(1, 0.8, 0, alpha * 0.5)
                love.graphics.rectangle('fill', hx - 0.7 + jx * 0.5, hy - 0.7 + jy * 0.5, 3, 3)
            end

            -- 4. Impact Burst (Pinball hitting a bumper)
            if headP >= 1 then
                local impDur = 0.5 -- 0.35 to 0.85 approx
                local impP = clamp((p - 0.35) / impDur, 0, 1)
                if impP < 1 then
                    local ease = 1 - (1 - impP) * (1 - impP)
                    local is = math.floor((1 - ease) * 12 + 0.5) -- Increased from 10
                    love.graphics.setColor(1, 1, 1, (1 - ease) * alpha)
                    -- Square impact burst
                    if is > 0 then
                        love.graphics.rectangle('fill', cx2 - is / 2, cy2 - is / 2, is, is)
                    end
                    -- Sharp Diagonal sparks
                    local sp = math.floor((1 - ease) * 8 + 0.5) -- Increased from 6
                    if sp > 0 then
                        love.graphics.line(cx2 - sp, cy2 - sp, cx2 + sp, cy2 + sp)
                        love.graphics.line(cx2 + sp, cy2 - sp, cx2 - sp, cy2 + sp)
                    end
                end
            end
            if oldAlpha ~= nil then
                love.graphics.setBlendMode(oldMode, oldAlpha)
            else
                love.graphics.setBlendMode(oldMode)
            end
            love.graphics.setLineWidth(oldLineWidth or 1)
            love.graphics.setColor(cr, cg, cb, ca)
        elseif e.type == 'execute' then
            if e.icon then
                love.graphics.setColor(1, 1, 1, 1)
                local t = e.t
                local dur = e.dur

                -- Animation: Pop in -> Float slightly -> Fade
                -- Scales: 2x base as requested
                local baseScale = 2.0
                local scale = baseScale
                local alpha = 0.5 -- Match StatusIcon transparency (50%)
                local floatY = 0

                -- Animation:
                -- 0.0 - 0.2: Pop up (overshoot)
                -- 0.2 - 1.0: Stable / Slow float
                -- 1.0 - 1.2: Fade out

                if t < 0.15 then
                    local p = t / 0.15
                    scale = baseScale * (0.5 + p * 0.7) -- 1.0x -> 2.4x
                elseif t < 0.25 then
                    local p = (t - 0.15) / 0.1
                    scale = baseScale * (1.2 - p * 0.2) -- 2.4x -> 2.0x
                else
                    scale = baseScale
                end

                -- Match Render.lua status icon positioning style:
                -- Status icons are drawn at 50% opacity normally.
                -- Use 50% opacity to "look like blind when blinded".

                -- Float up
                floatY = -15 * (t / dur)

                -- Fade out at end
                if t > (dur - 0.3) then
                    alpha = 0.5 * (1 - ((t - (dur - 0.3)) / 0.3))
                end

                love.graphics.setColor(1, 1, 1, alpha)
                local iw, ih = e.icon:getDimensions()

                -- Position: Centered above anchor.
                -- Render.lua draws at (b.x + BAR_W/2, baseY - 2 - ih*scale/2)
                -- We assume e.x, e.y are the "anchor" (feet/head).
                -- We want it roughly where the HP bar was.
                -- Shifted left by 14px per user request
                love.graphics.draw(e.icon, math.floor(e.x - 6), math.floor(e.y + floatY - 25), 0, scale, scale,
                    math.floor(iw / 2), math.floor(ih / 2))
                love.graphics.setColor(1, 1, 1, 1)
            end
        elseif e.type == 'lifesteal' then
            local p = clamp(e.t / e.dur, 0, 1)
            local alpha = 1.0 * (1 - p * p)

            love.graphics.setBlendMode('add')
            local pData = e.pData or {}
            for i = 1, 5 do
                local data = pData[i]
                if data then
                    -- Individual particle progress
                    local t_p = clamp((e.t - data.startOffset) / (e.dur * 0.7 * data.speedMult), 0, 1)

                    if t_p > 0 and t_p < 1 then
                        local p_alpha = alpha * (1 - t_p * 0.15)

                        -- Randomized path: quadratic bezier-like curve using u
                        local u = t_p * t_p * (3 - 2 * t_p)

                        -- Base linear path with start/end noise
                        local curX = (e.x1 + data.noiseX) + (e.x2 - e.x1) * u
                        local curY = (e.y1 + data.noiseY) + (e.y2 - e.y1) * u

                        -- Add unique arc/jitter per particle
                        local arc = math.sin(t_p * math.pi) * data.jitterAmp
                        local wiggle = math.cos(t_p * data.jitterFreq) * (data.jitterAmp * 0.3)
                        local offsetTotal = arc + wiggle

                        -- Outer red glow (thicker)
                        love.graphics.setColor(1.0, 0.0, 0.0, p_alpha * 0.95)
                        love.graphics.rectangle('fill', math.floor(curX - 1.5), math.floor(curY - 1.5 + offsetTotal), 4,
                            4)

                        -- Internal bright core
                        love.graphics.setColor(1.0, 0.5, 0.5, p_alpha)
                        love.graphics.rectangle('fill', math.floor(curX - 0.5), math.floor(curY - 0.5 + offsetTotal), 2,
                            2)
                    end
                end
            end
            love.graphics.setBlendMode('alpha')
        elseif e.type == 'arcane_core' then
            -- DEBUG LOG
            if not _G._arcaneCoreLogged then
                print("[ARCANE_CORE] Rendering at", e.x, e.y, "State:", e.state)
                _G._arcaneCoreLogged = True
            end

            if e.state == nil then
                e.state = 'spawn'; e.stateT = 0
            end
            e.stateT = e.stateT + love.timer.getDelta()

            local frame = 1
            if e.state == 'spawn' then
                local count = math.floor(e.stateT / 0.08)
                if count >= 5 then
                    e.state = 'idle'
                    e.stateT = 0
                else
                    frame = 1 + count
                end
            elseif e.state == 'idle' then
                local count = math.floor(e.stateT / 0.12) % 5
                frame = 11 + count
                e.canDamage = true
                if e.stateT >= (e.dur or 2.0) then
                    e.state = 'explode'
                    e.stateT = 0
                    e.canDamage = false
                end
            elseif e.state == 'explode' then
                local count = math.floor(e.stateT / 0.08)
                if count >= 5 then
                    e.alive = false
                else
                    frame = 6 + count
                end
            end

            love.graphics.setBlendMode('alpha')
            local anim = Assets and Assets.projectiles and Assets.projectiles.ArcaneCore
            if anim then
                local q = anim.quads[frame]
                if q then
                    love.graphics.draw(anim.image, q, math.floor(e.x), math.floor(e.y), 0, 2, 2, 8, 8)
                end
            end
        elseif e.type == 'shadow_suck' then
            local p = clamp(e.t / e.dur, 0, 1)
            love.graphics.setBlendMode('alpha')

            -- AAA Minimalist Palette: Consistent with 'fireback.png'
            local cDark      = { 0.25, 0.08, 0.40 } -- Deep Shadow (Violet-Magenta)
            local cMain      = { 0.70, 0.25, 0.90 } -- Core Magic (Electric Purple)
            local cHighlight = { 0.95, 0.80, 1.00 } -- Spirit Light (Pale Lavender)

            local pData      = e.pData or {}
            for i = 1, #pData do
                local data = pData[i]
                local t_local = (e.t - (data.delay or 0)) / (e.dur * 0.7 * (data.speedOffset or 1))

                if t_local > 0 and t_local < 1.1 then
                    -- Smooth Curve Math
                    local u = clamp(t_local, 0, 1)
                    local ease = u * u * (3 - 2 * u) -- Smoothstep for organic flow

                    local dx, dy = (e.x2 - e.x1), (e.y2 - e.y1)
                    local dist = math.sqrt(dx * dx + dy * dy + 1)
                    local nx, ny = -dy / dist, dx / dist

                    -- Draw the stream as a series of connected "Echoes"
                    local trailLength = 5
                    for k = 0, trailLength do
                        local step_p = clamp(u - k * 0.04, 0, 1)
                        local step_ease = step_p * step_p * (3 - 2 * step_p)

                        -- Slight sway/sine curve based on seed
                        local curveDir = math.sin(step_p * math.pi + (data.seed or 0)) * (data.curve or 30)

                        local x = e.x1 + dx * step_ease + nx * curveDir + (data.spreadX or 0)
                        local y = e.y1 + dy * step_ease + ny * curveDir + (data.spreadY or 0)

                        local cx, cy = math.floor(x + 0.5), math.floor(y + 0.5)
                        local alpha = clamp(1 - (k / trailLength), 0, 1) * clamp(1.1 - t_local, 0, 1)

                        -- Solid, clean pixel blocks
                        if k == 0 then
                            -- The "Head" (Pixel-Rounded Square)
                            love.graphics.setColor(cDark[1], cDark[2], cDark[3], alpha * 0.5)
                            -- Base 5x5 Minus corners
                            love.graphics.rectangle('fill', cx - 1, cy - 2, 3, 5)
                            love.graphics.rectangle('fill', cx - 2, cy - 1, 5, 3)

                            love.graphics.setColor(cMain[1], cMain[2], cMain[3], alpha)
                            -- Inner 3x3 Minus corners
                            love.graphics.rectangle('fill', cx, cy - 1, 1, 3)
                            love.graphics.rectangle('fill', cx - 1, cy, 3, 1)

                            love.graphics.setColor(cHighlight[1], cHighlight[2], cHighlight[3], alpha * 0.9)
                            love.graphics.rectangle('fill', cx, cy, 1, 1)
                        else
                            -- The "Tail"
                            love.graphics.setColor(cMain[1], cMain[2], cMain[3], alpha * 0.6)
                            love.graphics.rectangle('fill', cx, cy, 1, 1)
                        end
                    end
                end
            end

            -- Simple, Clean Impact Impact
            local impP = clamp((p - 0.7) / 0.3, 0, 1)
            if impP > 0 and impP < 1 then
                local alpha = 1 - impP
                local size = math.floor(8 * impP + 0.5)
                love.graphics.setColor(cMain[1], cMain[2], cMain[3], alpha * 0.5)
                love.graphics.rectangle('line', math.floor(e.x2 - size), math.floor(e.y2 - size), size * 2, size * 2)
                love.graphics.setColor(cHighlight[1], cHighlight[2], cHighlight[3], alpha)
                love.graphics.rectangle('fill', math.floor(e.x2 - 1), math.floor(e.y2 - 1), 3, 3)
            end

            love.graphics.setBlendMode('alpha')
        elseif e.type == 'arcane_orb' then
            local p = clamp(e.t / e.dur, 0, 1)
            local curX = e.x1 + (e.x2 - e.x1) * p
            local curY = e.y1 + (e.y2 - e.y1) * p

            love.graphics.setBlendMode('alpha')
            local anim = Assets and Assets.projectiles and Assets.projectiles.ArcaneOrb
            if anim then
                local frame = 1
                if e.t <= 0.15 then
                    frame = math.min(5, math.floor(e.t / 0.03) + 1)
                else
                    local count = math.floor((e.t - 0.15) / 0.08) % 3
                    frame = 3 + count
                end

                local dx = e.x2 - e.x1
                local dy = e.y2 - e.y1
                local ang = math.atan2(dy, dx)     -- static angles for linear projection

                local q = anim.quads[frame]
                if q then
                    -- Add pi/2 offset if sprite template face upward normally to match travel vector
                    local draw_ang = ang + math.pi / 2
                    love.graphics.draw(anim.image, q, math.floor(curX), math.floor(curY), draw_ang, 2, 2, 8, 8)
                end
            end
        elseif e.type == 'arcane_explode' then
            local p = clamp(e.t / e.dur, 0, 1)
            love.graphics.setBlendMode('alpha')

            local anim = Assets and Assets.projectiles and Assets.projectiles.ArcaneOrb
            if anim then
                local expP = math.min(2, math.floor(p * 2 + 1))
                local frame = 5 + expP     -- 6 or 7

                local q = anim.quads[frame]
                if q then
                    love.graphics.draw(anim.image, q, math.floor(e.x - 16), math.floor(e.y - 16), 0, 2, 2)
                end
            end
        end
    end
function M.drawItemEffectsBehind(ui, battlefield)
        if not (battlefield and battlefield.allies) then return end

        for _, e in ipairs(_itemEffectsBehind) do
            if e.type == 'slam_hit' then
                local p = clamp(e.t / e.dur, 0, 1)
                local alpha = (1 - p * p)
                love.graphics.setBlendMode('add')

                local r = p * 35

                love.graphics.setColor(0.95, 0.85, 0.65, alpha * 1.0)
                love.graphics.setLineWidth(2 + (1 - p) * 1.8)
                love.graphics.ellipse('line', math.floor(e.x), math.floor(e.y), r, r * 0.4)

                love.graphics.setBlendMode('alpha')
                love.graphics.setColor(1, 1, 1, 1)
            elseif e.type == 'shockwave_hit' then
                local p = clamp(e.t / e.dur, 0, 1)
                local alpha = (1 - p * p)
                love.graphics.setBlendMode('add')

                local r = p * 35

                love.graphics.setColor(0.95, 0.85, 0.65, alpha * 1.0)
                love.graphics.setLineWidth(2 + (1 - p) * 1.8)
                love.graphics.ellipse('line', math.floor(e.x), math.floor(e.y), r, r * 0.4)

                love.graphics.setBlendMode('alpha')
                love.graphics.setColor(1, 1, 1, 1)
            elseif e.type == 'crushing_slam_hit' or e.type == 'crushing_shockwave_hit' then
                local p = clamp(e.t / e.dur, 0, 1)
                local alpha = (1 - p * p)
                love.graphics.setBlendMode('add')

                local r = p * 35

                -- Premium Dual Outer Glow + Core format
                love.graphics.setColor(1.0, 0.90, 0.50, alpha * 0.6) -- Champagne Gold Glow
                love.graphics.setLineWidth(5 + (1 - p) * 3)
                love.graphics.ellipse('line', math.floor(e.x), math.floor(e.y), r, r * 0.4)

                love.graphics.setColor(1.0, 1.0, 1.0, alpha * 1.0) -- Pure White Core
                love.graphics.setLineWidth(2 + (1 - p) * 2)
                love.graphics.ellipse('line', math.floor(e.x), math.floor(e.y), r, r * 0.4)

                love.graphics.setBlendMode('alpha')
                love.graphics.setColor(1, 1, 1, 1)
            end
        end
    end

    love.graphics.setColor(1, 1, 1, 1)
end

local function ensureDpsWindowState(ui)
    if not ui then return nil end
    ui._dpsWindow = ui._dpsWindow or { open = false, progress = 0, pressUntil = 0, pressKind = nil }
    return ui._dpsWindow
end

local function getDpsButtonImage(ui, assets)
    local uiAssets = assets and assets.ui
    if not uiAssets then return nil end
    local st = ensureDpsWindowState(ui)
    local now = love.timer and love.timer.getTime and love.timer.getTime() or 0
    if st and (st.pressUntil or 0) > now then
        if st.pressKind == 'close' then
            return uiAssets.dpsButtonClosePressed or uiAssets.dpsButtonClose or uiAssets.dpsButton
        end
        return uiAssets.dpsButtonPressed or uiAssets.dpsButton
    end
    local openLike = st and ((st.open == true) or ((st.progress or 0) > 0.5))
    if openLike then
        return uiAssets.dpsButtonClose or uiAssets.dpsButton
    end
    return uiAssets.dpsButton
end

local function getDpsUnitSlotCount(battlefield)
    local rows = (battlefield and battlefield._lastBattleDpsRows)
        or (battlefield and battlefield.ui and battlefield.ui._lastBattleDpsRows)
    if type(rows) == 'table' then return #rows end
    if battlefield then
        local last = tonumber(battlefield._lastBattleUnitCount)
        if last ~= nil then return math.max(0, math.floor(last)) end
    end
    local uiLast = battlefield and battlefield.ui and tonumber(battlefield.ui._lastBattleUnitCount)
    if uiLast ~= nil then return math.max(0, math.floor(uiLast)) end
    return 0
end

local function getDpsRows(battlefield)
    local rows = (battlefield and battlefield._lastBattleDpsRows)
        or (battlefield and battlefield.ui and battlefield.ui._lastBattleDpsRows)
    if type(rows) == 'table' then return rows end
    return nil
end

local function clampDpsScroll(ui, battlefield, assets)
    local st = ensureDpsWindowState(ui)
    if not st then return 0, 0, 0 end
    local slotImg = assets and assets.ui and assets.ui.dpsSlot
    local cfg = (ui and ui.dpsWindow and ui.dpsWindow.slotList) or {}
    local count = getDpsUnitSlotCount(battlefield)
    if not slotImg or count <= 0 then
        st.scroll = 0
        st.scrollTarget = 0
        return 0, 0, count
    end
    local scale = math.max(1, math.floor(tonumber(cfg.scale or 2) or 2))
    local slotH = slotImg:getHeight() * scale
    local gap = tonumber(cfg.gap or 4) or 4
    local viewH = math.max(1, tonumber(cfg.viewH or 156) or 156)
    local contentH = count * slotH + math.max(0, count - 1) * gap
    local maxScroll = math.max(0, contentH - viewH)
    st.scrollTarget = clamp(tonumber(st.scrollTarget or 0) or 0, 0, maxScroll)
    st.scroll = clamp(tonumber(st.scroll or 0) or 0, 0, maxScroll)
    return maxScroll, contentH, count
end

local function drawDpsEmptyMessage(ui, panelRect)
    if not (ui and panelRect) then return end
    local winCfg = ui.dpsWindow or {}
    local cfg = winCfg.emptyText
    if cfg == false then return end
    cfg = cfg or {}

    local currentLang = _G.currentGameLang or 'ko'
    local key = cfg.textKey or cfg.langKey
    local text = key and lang.getText(key, currentLang) or nil
    local fallback = cfg.text or lang.getText('dps_window_empty', currentLang)
    if currentLang == 'en' and fallback == '전투 기록 없음' then fallback = 'No Records' end
    text = tostring((text and text ~= key) and text or fallback)
    if text == '' then return end

    local font, styleScale, styleColor = getDpsEmptyTextStyle(ui)
    local oldFont = love.graphics.getFont()
    local oldR, oldG, oldB, oldA = love.graphics.getColor()
    if font then love.graphics.setFont(font) end

    local scale = tonumber(cfg.scale or styleScale or 1) or 1
    local color = cfg.color or styleColor or {0.82, 0.84, 0.86, 1.0}
    local slotCfg = winCfg.slotList or {}
    local localX
    if cfg.x ~= nil then
        localX = tonumber(cfg.x) or 0
    else
        localX = (tonumber(slotCfg.x or 485) or 485) + (tonumber(slotCfg.wheelW or 150) or 150) * 0.5
    end
    local localY
    if cfg.y ~= nil then
        localY = tonumber(cfg.y) or 0
    else
        localY = (tonumber(slotCfg.y or 48) or 48) + (tonumber(slotCfg.viewH or 156) or 156) * 0.5
    end

    local drawFont = love.graphics.getFont()
    local tw = drawFont and drawFont:getWidth(text) or 0
    local th = drawFont and drawFont:getHeight() or 10
    local x = math.floor(panelRect.x + localX - (tw * scale) * 0.5 + 0.5)
    local y = math.floor(panelRect.y + localY - (th * scale) * 0.5 + 0.5)
    love.graphics.setColor(color[1] or 1, color[2] or 1, color[3] or 1, color[4] or 1)
    love.graphics.print(text, x, y, 0, scale, scale)

    if oldFont then love.graphics.setFont(oldFont) end
    love.graphics.setColor(oldR, oldG, oldB, oldA)
end

local function drawDpsScrollbarTrack(ui, panelRect, cfg, st, maxScroll, contentH)
    if not (ui and panelRect and cfg) then return end
    st = st or {}
    local viewH = math.max(1, tonumber(cfg.viewH or 156) or 156)
    maxScroll = math.max(0, tonumber(maxScroll or 0) or 0)
    contentH = math.max(viewH, tonumber(contentH or viewH) or viewH)

    local barX = math.floor(panelRect.x + (tonumber(cfg.scrollbarX or 622) or 622) + 0.5)
    local barY = math.floor(panelRect.y + (tonumber(cfg.scrollbarY or cfg.y or 52) or 52) + 0.5)
    local barW = math.max(1, math.floor(tonumber(cfg.scrollbarW or 2) or 2))
    local barH = math.max(8, math.floor(tonumber(cfg.scrollbarH or viewH) or viewH))
    love.graphics.setColor(cfg.scrollbarTrackColor or {0x2F / 255, 0x29 / 255, 0x38 / 255, 0.9})
    love.graphics.rectangle('fill', barX, barY, barW, barH)
    if maxScroll > 0 then
        local thumbH = math.max(8, math.floor(barH * math.min(1, viewH / math.max(viewH, contentH)) + 0.5))
        local thumbY = barY + math.floor((barH - thumbH) * ((st.scroll or 0) / maxScroll) + 0.5)
        love.graphics.setColor(cfg.scrollbarColor or {0x73 / 255, 0x68 / 255, 0x7F / 255, 0.95})
        love.graphics.rectangle('fill', barX, thumbY, barW, thumbH)
    end
    love.graphics.setColor(1, 1, 1, 1)
end

local function dpsPointInRect(px, py, r)
    return r and px >= r.x and px <= r.x + r.w and py >= r.y and py <= r.y + r.h
end

local function drawDpsHoverTip(ui, tip)
    if not (ui and tip and tip.text) then return end
    local font = (ui.tooltip and ui.tooltip.font) or ui.font
    if not font then return end
    local mx = tonumber(tip.mx or 0) or 0
    local my = tonumber(tip.my or 0) or 0
    local text = tostring(tip.text or '')
    if text == '' then return end
    local pad, gap = 4, 4
    local oldFont = love.graphics.getFont()
    local oldR, oldG, oldB, oldA = love.graphics.getColor()
    love.graphics.setFont(font)
    local w = math.floor(font:getWidth(text) + pad * 2 + 0.5)
    local h = math.floor(font:getHeight() + pad * 2 + 0.5)
    local x = math.floor(mx + gap + 0.5)
    local y = math.floor(my - h - gap + 0.5)
    local vw = ui.virtual and ui.virtual.W or 640
    local vh = ui.virtual and ui.virtual.H or 360
    if x + w > vw then x = math.floor(mx - w - gap + 0.5) end
    if y < 0 then y = math.floor(my + gap + 0.5) end
    x = clamp(x, 0, math.max(0, vw - w))
    y = clamp(y, 0, math.max(0, vh - h))
    if ui.tooltip and ui.tooltip.drawPixelRoundedRect then
        ui.tooltip:drawPixelRoundedRect(x, y, w, h, { 0, 0, 0, 0.95 }, nil)
    else
        love.graphics.setColor(0, 0, 0, 0.95)
        love.graphics.rectangle('fill', x, y, w, h)
    end
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.print(text, x + pad, y + pad - 1)
    if oldFont then love.graphics.setFont(oldFont) end
    love.graphics.setColor(oldR, oldG, oldB, oldA)
end

local function drawDpsSlotList(ui, panelRect, assets, battlefield)
    if not (ui and panelRect and assets and assets.ui) then return end
    local slotImg = assets.ui.dpsSlot
    local st = ensureDpsWindowState(ui)
    if not st then return end
    local cfg = (ui.dpsWindow and ui.dpsWindow.slotList) or {}
    local rows = getDpsRows(battlefield)
    local count = rows and #rows or getDpsUnitSlotCount(battlefield)
    if count <= 0 then
        st.scroll = 0
        st.scrollTarget = 0
        drawDpsScrollbarTrack(ui, panelRect, cfg, st, 0, math.max(1, tonumber(cfg.viewH or 156) or 156))
        ui._dpsEmptyOverlayVisible = true
        local emptyCfg = ui.dpsWindow and ui.dpsWindow.emptyText
        if not (emptyCfg and emptyCfg.highRes == false) then
            ui._dpsEmptyOverlayPanelRect = panelRect
        else
            drawDpsEmptyMessage(ui, panelRect)
        end
        return
    end
    ui._dpsEmptyOverlayVisible = false
    ui._dpsEmptyOverlayPanelRect = nil
    if not slotImg then return end

    local scale = math.max(1, math.floor(tonumber(cfg.scale or 2) or 2))
    local iw, ih = slotImg:getWidth(), slotImg:getHeight()
    local gap = tonumber(cfg.gap or 4) or 4
    local viewH = math.max(1, tonumber(cfg.viewH or 156) or 156)
    local maxScroll, contentH = clampDpsScroll(ui, battlefield, assets)
    local dt = love.timer and love.timer.getDelta and love.timer.getDelta() or 0
    local follow = math.min(1, dt * 14)
    st.scroll = (st.scroll or 0) + ((st.scrollTarget or 0) - (st.scroll or 0)) * follow
    st.scroll = clamp(st.scroll or 0, 0, maxScroll)

    local x = math.floor(panelRect.x + (tonumber(cfg.x or 476) or 476) + 0.5)
    local y = math.floor(panelRect.y + (tonumber(cfg.y or 52) or 52) + 0.5)

    local barX = tonumber(cfg.damageBarX or 40) or 40
    local barW = math.max(1, tonumber(cfg.damageBarW or 92) or 92)
    local barH = math.max(2, tonumber(cfg.damageBarH or 5) or 5)
    local barOffsetY = tonumber(cfg.damageBarOffsetY or 15) or 15
    local shadowBottomPx = math.max(0, math.floor(tonumber(cfg.damageBarShadowBottomPx or 1) or 1))
    local shadowLeftPx = math.max(0, math.floor(tonumber(cfg.damageBarShadowLeftPx or 2) or 2))
    local textOffsetX = tonumber(cfg.damageTextOffsetX or 0) or 0
    local textOffsetY = tonumber(cfg.damageTextOffsetY or 2) or 2
    local portraitX = tonumber(cfg.portraitX or 3) or 3
    local portraitY = tonumber(cfg.portraitY or 3) or 3
    local portraitScale = math.max(1, math.floor(tonumber(cfg.portraitScale or 1) or 1))
    local hoveredIndex = tonumber(ui._dpsHoverRowIndex or 0) or 0
    local listW = math.max(1, math.floor(math.max(iw * scale, barX + barW + 28) + 0.5))
    local canvasW = listW
    local canvasH = math.max(1, math.ceil(viewH))
    if (not _dpsSlotListCanvas)
        or _dpsSlotListCanvas:getWidth() < canvasW
        or _dpsSlotListCanvas:getHeight() < canvasH then
        _dpsSlotListCanvas = love.graphics.newCanvas(canvasW, canvasH)
        _dpsSlotListCanvas:setFilter('nearest', 'nearest')
    end

    local oldCanvas = love.graphics.getCanvas()
    local oldShader = love.graphics.getShader()
    local oldBlend, oldAlpha = love.graphics.getBlendMode()
    local oldFont = love.graphics.getFont()
    local oldR, oldG, oldB, oldA = love.graphics.getColor()
    local oldTransform = love.graphics.getTransform and love.graphics.getTransform() or nil
    local damageFont = getDpsDamageFont(ui)
    love.graphics.setCanvas(_dpsSlotListCanvas)
    love.graphics.origin()
    love.graphics.setShader()
    love.graphics.setBlendMode('alpha', 'alphamultiply')
    love.graphics.clear(0, 0, 0, 0)
    love.graphics.setColor(1, 1, 1, 1)
    if damageFont then
        love.graphics.setFont(damageFont)
    end
    local maxDamage = 0
    if rows then
        for _, row in ipairs(rows) do
            maxDamage = math.max(maxDamage, tonumber(row and row.damage or 0) or 0)
        end
    end
    for i = 1, count do
        local sy = math.floor((i - 1) * (ih * scale + gap) - (st.scroll or 0) + 0.5)
        if sy + ih * scale >= 0 and sy <= viewH then
            local row = rows and rows[i]
            if row and i == hoveredIndex then
                local radius = cfg.hoverOutlineRadiusPx or (ui and ui.dpsButton and ui.dpsButton.outlineRadiusPx) or 1
                local outlineMask = getDpsSlotOuterOutlineMask(radius) or slotImg
                local hoverColor = cfg.hoverOutlineColor
                    or (ui and ui.dpsButton and ui.dpsButton.outlineColor)
                    or { 237 / 255, 230 / 255, 243 / 255, 1.0 }
                love.graphics.setShader()
                love.graphics.setColor(
                    hoverColor[1] or 1,
                    hoverColor[2] or 1,
                    hoverColor[3] or 1,
                    hoverColor[4] or 1
                )
                love.graphics.draw(outlineMask, 0, sy, 0, scale, scale)
                love.graphics.setColor(1, 1, 1, 1)
            end
            if rows and rows[i] then
                local portrait = getDpsPortraitImage(assets, battlefield, rows[i])
                if portrait then
                    love.graphics.setColor(1, 1, 1, 1)
                    love.graphics.draw(portrait, portraitX, sy + portraitY, 0, portraitScale, portraitScale)
                end
            end
            local grade = getDpsRowGrade(row)
            if row and applyDpsSlotPaletteShader(ui, grade) then
                love.graphics.draw(slotImg, 0, sy, 0, scale, scale)
                love.graphics.setShader()
            else
                love.graphics.draw(slotImg, 0, sy, 0, scale, scale)
            end
            if rows and rows[i] then
                local dmg = math.max(0, math.floor((tonumber(rows[i].damage or 0) or 0) + 0.5))
                local skillDmg = math.max(0, math.floor((tonumber(rows[i].skillDamage or 0) or 0) + 0.5))
                skillDmg = math.min(skillDmg, dmg)
                local frac = (maxDamage > 0) and clamp(dmg / maxDamage, 0, 1) or 0
                local skillFrac = (maxDamage > 0) and clamp(skillDmg / maxDamage, 0, 1) or 0
                local by = sy + barOffsetY
                local fillW = math.floor(barW * frac + 0.5)
                local skillW = math.min(fillW, math.floor(barW * skillFrac + 0.5))
                local bgH = math.max(barH, barH + shadowBottomPx)
                love.graphics.setColor(0.14, 0.11, 0.16, 0.72)
                love.graphics.rectangle('fill', barX, by, barW, bgH)
                if fillW > 0 then
                    love.graphics.setColor(0x6c / 255, 0x26 / 255, 0x0f / 255, 1)
                    if shadowBottomPx > 0 then
                        love.graphics.rectangle('fill', barX, by + barH, fillW, shadowBottomPx)
                    end
                    local leftW = math.min(shadowLeftPx, fillW)
                    if leftW > 0 then
                        love.graphics.rectangle('fill', barX, by, leftW, barH)
                    end
                    love.graphics.setColor(0xc9 / 255, 0x5a / 255, 0x36 / 255, 1)
                    love.graphics.rectangle('fill', barX + leftW, by, math.max(0, fillW - leftW), barH)
                    if skillW > 0 then
                        local skillColor = cfg.skillDamageColor or { 0x4A / 255, 0x8F / 255, 0xE7 / 255, 1 }
                        local sr = skillColor[1] or 0x4A / 255
                        local sg = skillColor[2] or 0x8F / 255
                        local sb = skillColor[3] or 0xE7 / 255
                        local sa = skillColor[4] or 1
                        local skillX = barX + math.max(0, fillW - skillW)
                        love.graphics.setColor(sr * 0.48, sg * 0.48, sb * 0.48, sa)
                        if shadowBottomPx > 0 then
                            love.graphics.rectangle('fill', skillX, by + barH, skillW, shadowBottomPx)
                        end
                        love.graphics.setColor(sr, sg, sb, sa)
                        love.graphics.rectangle('fill', skillX, by, skillW, barH)
                    end
                end
                local dmgText = tostring(dmg)
                local font = love.graphics.getFont()
                local tw = font and font:getWidth(dmgText) or 0
                local tx = math.floor(barX + (barW - tw) * 0.5 + textOffsetX + 0.5)
                local ty = math.floor(sy + textOffsetY + 0.5)
                love.graphics.setColor(0.88, 0.82, 0.73, 0.95)
                love.graphics.print(dmgText, tx, ty)
                love.graphics.setColor(1, 1, 1, 1)
            end
        end
    end
    love.graphics.setCanvas(oldCanvas)
    if oldTransform and love.graphics.replaceTransform then
        love.graphics.replaceTransform(oldTransform)
    end
    love.graphics.setShader(oldShader)
    love.graphics.setBlendMode(oldBlend, oldAlpha)
    if oldFont then
        love.graphics.setFont(oldFont)
    end
    love.graphics.setColor(oldR, oldG, oldB, oldA)

    local quad = love.graphics.newQuad(0, 0, canvasW, canvasH, _dpsSlotListCanvas:getWidth(), _dpsSlotListCanvas:getHeight())
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.draw(_dpsSlotListCanvas, quad, x, y)

    drawDpsScrollbarTrack(ui, panelRect, cfg, st, maxScroll, contentH)
end

local function drawDpsWindowTitle(ui, panelRect)
    if not (ui and panelRect) then return end
    local cfg = ui.dpsWindow and ui.dpsWindow.title or nil
    if cfg == false then return end
    cfg = cfg or {}
    local currentLang = _G.currentGameLang or 'ko'
    local key = cfg.textKey or cfg.langKey
    local text = key and lang.getText(key, currentLang) or nil
    local fallback = cfg.text or lang.getText('dps_window_title', currentLang)
    if currentLang == 'en' and fallback == '지난 전투 피해량' then fallback = 'Last Damage' end
    text = tostring((text and text ~= key) and text or fallback)
    if text == '' then return end

    local font = getDpsTitleFont(ui)
    local oldFont = love.graphics.getFont()
    local oldR, oldG, oldB, oldA = love.graphics.getColor()
    if font then love.graphics.setFont(font) end

    local scale = tonumber(cfg.scale or 1.5) or 1.5
    local x = math.floor(panelRect.x + (tonumber(cfg.x or 510) or 510) + 0.5)
    local y = math.floor(panelRect.y + (tonumber(cfg.y or 26) or 26) + 0.5)
    local color = cfg.color or {1.0, 0.9, 0.5, 1.0}
    love.graphics.setColor(color[1] or 1, color[2] or 1, color[3] or 1, color[4] or 1)
    love.graphics.print(text, x, y, 0, scale, scale)

    if oldFont then love.graphics.setFont(oldFont) end
    love.graphics.setColor(oldR, oldG, oldB, oldA)
end

local function isDpsSandboxTuningVisible(ui, battlefield)
    if not (ui and battlefield and battlefield.sandboxMode == true) then return false end
    local st = ensureDpsWindowState(ui)
    return st and st.open == true and (st.progress or 0) >= 0.98
end

local function getDpsScrollEditor(ui)
    if not ui then return nil end
    ui._dpsScrollEditor = ui._dpsScrollEditor or {
        active = false,
        drag = nil,
        savedUntil = 0,
    }
    return ui._dpsScrollEditor
end

local function getDpsTuningRects(ui, panelRect)
    if not (ui and panelRect) then return nil end
    local cfg = (ui.dpsWindow and ui.dpsWindow.slotList) or {}
    local x = math.floor(panelRect.x + (tonumber(cfg.x or 476) or 476) + 0.5)
    local y = math.floor(panelRect.y + (tonumber(cfg.y or 52) or 52) + 0.5)
    local w = math.max(24, math.floor(tonumber(cfg.wheelW or 150) or 150))
    local h = math.max(24, math.floor(tonumber(cfg.viewH or 156) or 156))
    local btnW, btnH = 64, 16
    local btnX = math.floor(x + math.max(0, (w - btnW) * 0.5) + 0.5)
    local btnY = math.floor(y + h + 10 + 0.5)
    return {
        box = { x = x, y = y, w = w, h = h },
        adjust = { x = btnX, y = btnY, w = btnW, h = btnH },
        save = { x = btnX, y = btnY + 20, w = btnW, h = btnH },
    }
end

local function pointInRect(mx, my, r)
    return r and mx and my and mx >= r.x and mx <= r.x + r.w and my >= r.y and my <= r.y + r.h
end

local function drawDpsTinyButton(r, text, active)
    if not r then return end
    if active then
        love.graphics.setColor(0.24, 0.34, 0.26, 0.92)
    else
        love.graphics.setColor(0.18, 0.15, 0.20, 0.88)
    end
    love.graphics.rectangle('fill', r.x, r.y, r.w, r.h)
    love.graphics.setColor(0.72, 0.66, 0.74, 0.95)
    love.graphics.rectangle('line', r.x + 0.5, r.y + 0.5, r.w - 1, r.h - 1)
    love.graphics.setColor(0.88, 0.84, 0.76, 1)
    local font = love.graphics.getFont()
    local tw = font and font:getWidth(text) or 0
    local th = font and font:getHeight() or 10
    love.graphics.print(text, math.floor(r.x + (r.w - tw) * 0.5), math.floor(r.y + (r.h - th) * 0.5 - 1))
    love.graphics.setColor(1, 1, 1, 1)
end

local function saveDpsScrollTuning(ui)
    if not (ui and ui.dpsWindow and ui.dpsWindow.slotList) then return false end
    local fs = love and love.filesystem
    if not (fs and fs.write) then return false end
    local cfg = ui.dpsWindow.slotList
    local function n(v) return tonumber(v or 0) or 0 end
    local body = string.format(
        "return {\n  slotList = {\n    x = %.3f,\n    y = %.3f,\n    viewH = %.3f,\n    wheelW = %.3f,\n    scrollbarX = %.3f,\n    scrollbarY = %.3f,\n    scrollbarH = %.3f,\n  },\n}\n",
        n(cfg.x), n(cfg.y), n(cfg.viewH), n(cfg.wheelW),
        n(cfg.scrollbarX), n(cfg.scrollbarY), n(cfg.scrollbarH)
    )
    return fs.write('dps_scroll_tuning.lua', body) == true
end

local function applyDpsEditorBox(ui, panelRect, box)
    if not (ui and ui.dpsWindow and ui.dpsWindow.slotList and panelRect and box) then return end
    local cfg = ui.dpsWindow.slotList
    cfg.x = math.floor((box.x - panelRect.x) + 0.5)
    cfg.y = math.floor((box.y - panelRect.y) + 0.5)
    cfg.wheelW = math.max(24, math.floor(box.w + 0.5))
    cfg.viewH = math.max(24, math.floor(box.h + 0.5))
    cfg.scrollbarX = math.floor((box.x - panelRect.x) + cfg.wheelW - 4 + 0.5)
    cfg.scrollbarY = cfg.y
    cfg.scrollbarH = cfg.viewH
    local st = ensureDpsWindowState(ui)
    if st then
        st.scroll = 0
        st.scrollTarget = 0
    end
end

local function drawDpsSandboxTuning(ui, panelRect, battlefield)
    if not isDpsSandboxTuningVisible(ui, battlefield) then return end
    local ed = getDpsScrollEditor(ui)
    local rects = getDpsTuningRects(ui, panelRect)
    if not rects then return end

    local isEn = (_G.currentGameLang or 'ko') == 'en'
    drawDpsTinyButton(rects.adjust, ed and ed.active and (isEn and 'Editing' or '조절중')
        or (isEn and 'Adjust' or '조절하기'), ed and ed.active)

    if ed and ed.active then
        local b = rects.box
        love.graphics.setColor(0.95, 0.90, 0.55, 0.18)
        love.graphics.rectangle('fill', b.x, b.y, b.w, b.h)
        love.graphics.setColor(0.98, 0.92, 0.58, 0.95)
        love.graphics.setLineWidth(1)
        love.graphics.rectangle('line', b.x + 0.5, b.y + 0.5, b.w - 1, b.h - 1)
        love.graphics.setColor(0.98, 0.92, 0.58, 1)
        local hs = 5
        love.graphics.rectangle('fill', b.x + b.w - hs, b.y + b.h - hs, hs, hs)
        love.graphics.rectangle('fill', b.x + b.w - hs, b.y + math.floor(b.h * 0.5) - 2, hs, hs)
        love.graphics.rectangle('fill', b.x + math.floor(b.w * 0.5) - 2, b.y + b.h - hs, hs, hs)
        drawDpsTinyButton(rects.save, isEn and 'Save' or '저장', false)
        local now = love.timer and love.timer.getTime and love.timer.getTime() or 0
        if (ed.savedUntil or 0) > now then
            love.graphics.setColor(0.78, 0.95, 0.72, 1)
            love.graphics.print(isEn and 'Saved' or '저장됨', rects.save.x + rects.save.w + 6, rects.save.y + 1)
        end
        love.graphics.setColor(1, 1, 1, 1)
    end
end

local function updateDpsWindowProgress(ui)
    local st = ensureDpsWindowState(ui)
    if not st then return 0 end
    local cfg = (ui and ui.dpsWindow) or {}
    local dt = love.timer and love.timer.getDelta and love.timer.getDelta() or 0
    local dur = math.max(0.001, tonumber(cfg.slideDur or 0.32) or 0.32)
    local target = st.open and 1 or 0
    if st.progress == nil then st.progress = target end
    local step = dt / dur
    if st.progress < target then
        st.progress = math.min(target, st.progress + step)
    elseif st.progress > target then
        st.progress = math.max(target, st.progress - step)
    end
    local p = clamp(st.progress or 0, 0, 1)
    if (cfg.ease or 'outCubic') == 'linear' then return p end
    return 1 - (1 - p) * (1 - p) * (1 - p)
end

local function computeDpsPanelRect(ui, assets, panelEase)
    local panelImg = assets and assets.ui and assets.ui.dpsWindow
    if not (panelImg and ui and ui.virtual) then return nil end
    local cfgWin = (ui and ui.dpsWindow) or {}
    local iw, ih = panelImg:getWidth(), panelImg:getHeight()
    local sx = (ui.virtual.W or 640) / math.max(1, iw)
    local sy = (ui.virtual.H or 360) / math.max(1, ih)
    local openX = tonumber(cfgWin.offsetX or 0) or 0
    local openY = tonumber(cfgWin.offsetY or 0) or 0

    local btnImg = assets and assets.ui and assets.ui.dpsButton
    local btnCfg = (ui and ui.dpsButton) or {}
    local btnScale = 1
    local btnW = 0
    if btnImg then
        btnScale = math.max(1, math.floor(tonumber(btnCfg.scaleStep or btnCfg.scale or 1) or 1))
        btnW = btnImg:getWidth() * btnScale
    end
    local panelLeftX = tonumber(btnCfg.panelLeftX or cfgWin.panelLeftX or 464) or 464
    local attachX = tonumber(btnCfg.panelAttachX)
    if attachX == nil then
        attachX = panelLeftX - btnW
    end
    local closedButtonX = (ui.virtual.W or 640) - btnW + tonumber(btnCfg.offsetX or 0)
    local hiddenX = closedButtonX - attachX - tonumber(btnCfg.offsetX or 0)
    local e = clamp(panelEase or 0, 0, 1)
    local x = math.floor(hiddenX * (1 - e) + openX * e + 0.5)
    local y = math.floor(openY + 0.5)
    return { x = x, y = y, w = iw * sx, h = ih * sy, sx = sx, sy = sy, img = panelImg, iw = iw, ih = ih }
end

local function computeDpsButtonRect(ui, area, assets, panelEase)
    local img = assets and assets.ui and assets.ui.dpsButton
    if not (img and ui and ui.virtual and area) then return nil end

    local cfg = (ui and ui.dpsButton) or {}
    local scale = math.max(1, math.floor(tonumber(cfg.scaleStep or cfg.scale or 1) or 1))
    local iw, ih = img:getWidth(), img:getHeight()
    local x
    if cfg.attachToWindow ~= false then
        local panelRect = computeDpsPanelRect(ui, assets, panelEase)
        local panelLeftX = tonumber(cfg.panelLeftX or ((ui.dpsWindow or {}).panelLeftX) or 464) or 464
        local attachX = tonumber(cfg.panelAttachX)
        if attachX == nil then
            attachX = panelLeftX - iw * scale
        end
        x = math.floor((panelRect and panelRect.x or 0) + attachX + tonumber(cfg.offsetX or 0) + 0.5)
    else
        local baseX
        if cfg.x ~= nil then
            baseX = tonumber(cfg.x) or 0
        elseif cfg.alignRight ~= false then
            baseX = (ui.virtual.W or 640) - iw * scale
        else
            baseX = area.x + area.w - iw * scale
        end
        x = math.floor(baseX + tonumber(cfg.offsetX or 0) + 0.5)
    end

    local y
    local firemanObj = _G.fireman
    if cfg.followFiremanY ~= false and firemanObj and firemanObj.image then
        local fh = firemanObj.frameH or 20
        local fcfg = (ui and ui.fireman) or {}
        local fscale = math.max(1, math.floor(fcfg.scaleStep or 2))
        y = area.y + area.h + (fcfg.offsetY or -16) - fh * fscale
    else
        y = area.y + area.h - ih * scale
    end
    y = math.floor(y + tonumber(cfg.offsetY or 0) + 0.5)
    return { x = x, y = y, w = iw * scale, h = ih * scale, scale = scale, img = img, iw = iw, ih = ih }
end

local function isDpsInputDisabled(ui, battlefield)
    local tutorial = rawget(_G, 'Tutorial')
    if tutorial then
        if tutorial.isRunning and tutorial.isRunning() then return true end
        if tutorial.isPending and tutorial.isPending() then return true end
        if tutorial.isActive and tutorial.isActive() then return true end
    elseif ui and ui._tutorialRunning then
        return true
    end
    local bf = battlefield or rawget(_G, 'battlefield')
    if bf and bf.gameOver == true then return false end
    return bf and bf.mode == 'battle' or false
end

function M.hitTestDpsButton(ui, area, assets, mx, my, battlefield)
    if not (ui and area and assets and mx and my) then return false end
    if battlefield and battlefield.gameOver == true then return false end
    if isDpsInputDisabled(ui, battlefield) then return false end
    if ui._shopMode or ui._stoneMode then return false end
    if ui.pauseOverlayState and ui.pauseOverlayState.active then return false end
    local st = ensureDpsWindowState(ui)
    local p = st and clamp(st.progress or 0, 0, 1) or 0
    local e = 1 - (1 - p) * (1 - p) * (1 - p)
    local r = computeDpsButtonRect(ui, area, assets, e)
    if not r then return false end
    return mx >= r.x and mx <= r.x + r.w and my >= r.y and my <= r.y + r.h
end

function M.toggleDpsWindow(ui, battlefield)
    if isDpsInputDisabled(ui, battlefield) then return false end
    local st = ensureDpsWindowState(ui)
    if not st then return false end
    if battlefield and battlefield.gameOver == true then
        st.open = true
        st.pressUntil = 0
        st.pressKind = nil
        return true
    end
    local cfg = (ui and ui.dpsButton) or {}
    local now = love.timer and love.timer.getTime and love.timer.getTime() or 0
    st.pressKind = st.open and 'close' or 'open'
    st.pressUntil = now + math.max(0, tonumber(cfg.pressDur or 0.12) or 0.12)
    st.open = not st.open
    return true
end

function M.closeDpsWindow(ui, immediate)
    local st = ensureDpsWindowState(ui)
    if not st then return false end
    st.open = false
    if immediate then
        st.progress = 0
        st.scroll = 0
        st.scrollTarget = 0
        st.pressUntil = 0
        st.pressKind = nil
    end
    return true
end

function M.resetDpsWindow(ui, battlefield)
    if ui then
        M.closeDpsWindow(ui, true)
        ui._lastBattleUnitCount = nil
        ui._lastBattleDpsRows = nil
        ui._currentBattleUnitCount = nil
        ui._dpsHoverUnit = nil
        ui._dpsHoverRow = nil
        ui._dpsHoverRowIndex = nil
        ui._dpsHoverTarget = nil
        ui._dpsDamageHoverTip = nil
        ui._dpsTitleOverlayPanelRect = nil
        ui._dpsEmptyOverlayPanelRect = nil
        ui._dpsEmptyOverlayVisible = false
    end
    if battlefield then
        battlefield._lastBattleUnitCount = nil
        battlefield._lastBattleDpsRows = nil
        battlefield._currentBattleUnitCount = nil
    end
    return true
end

function M.handleDpsWheel(ui, area, assets, battlefield, mx, my, dy)
    if not (ui and area and assets and mx and my and dy and dy ~= 0) then return false end
    if isDpsInputDisabled(ui, battlefield) then return false end
    if ui._shopMode or ui._stoneMode then return false end
    if ui.pauseOverlayState and ui.pauseOverlayState.active then return false end
    local st = ensureDpsWindowState(ui)
    if not (st and ((st.open == true) or ((st.progress or 0) > 0.01))) then return false end
    local p = clamp(st.progress or 0, 0, 1)
    local e = 1 - (1 - p) * (1 - p) * (1 - p)
    local panelRect = computeDpsPanelRect(ui, assets, e)
    if not panelRect then return false end
    local cfg = (ui.dpsWindow and ui.dpsWindow.slotList) or {}
    local x = panelRect.x + (tonumber(cfg.x or 476) or 476)
    local y = panelRect.y + (tonumber(cfg.y or 52) or 52)
    local slotImg = assets and assets.ui and assets.ui.dpsSlot
    local scale = math.max(1, math.floor(tonumber(cfg.scale or 2) or 2))
    local w = math.max(slotImg and (slotImg:getWidth() * scale) or 32, tonumber(cfg.wheelW or 150) or 150)
    local h = math.max(1, tonumber(cfg.viewH or 156) or 156)
    local maxScroll = clampDpsScroll(ui, battlefield, assets)
    if maxScroll <= 0 then return false end
    if mx < x or mx > x + w or my < y or my > y + h then return false end
    local speed = tonumber(cfg.scrollSpeed or 18) or 18
    st.scrollTarget = clamp((st.scrollTarget or st.scroll or 0) - dy * speed, 0, maxScroll)
    return true
end

local function getDpsHoveredRow(ui, area, assets, battlefield, mx, my)
    if not (ui and area and assets and mx and my) then return nil end
    if isDpsInputDisabled(ui, battlefield) then return nil end
    if ui._shopMode or ui._stoneMode then return nil end
    if ui.pauseOverlayState and ui.pauseOverlayState.active then return nil end
    local rows = getDpsRows(battlefield)
    if not (rows and #rows > 0) then return nil end
    local st = ensureDpsWindowState(ui)
    if not (st and ((st.open == true) or ((st.progress or 0) > 0.01))) then return nil end
    local p = clamp(st.progress or 0, 0, 1)
    local e = 1 - (1 - p) * (1 - p) * (1 - p)
    local panelRect = computeDpsPanelRect(ui, assets, e)
    if not panelRect then return nil end

    local cfg = (ui.dpsWindow and ui.dpsWindow.slotList) or {}
    local slotImg = assets and assets.ui and assets.ui.dpsSlot
    local scale = math.max(1, math.floor(tonumber(cfg.scale or 2) or 2))
    local iw = slotImg and slotImg:getWidth() or 17
    local ih = slotImg and slotImg:getHeight() or 18
    local x = panelRect.x + (tonumber(cfg.x or 476) or 476)
    local y = panelRect.y + (tonumber(cfg.y or 52) or 52)
    local w = math.max(slotImg and (slotImg:getWidth() * scale) or 32, tonumber(cfg.wheelW or 150) or 150)
    local viewH = math.max(1, tonumber(cfg.viewH or 156) or 156)
    if mx < x or mx > x + w or my < y or my > y + viewH then return nil end

    local gap = tonumber(cfg.gap or 4) or 4
    local rowH = ih * scale + gap
    local localY = (my - y) + (st.scroll or 0)
    local idx = math.floor(localY / math.max(1, rowH)) + 1
    local rowTop = (idx - 1) * rowH
    if idx < 1 or idx > #rows then return nil end
    if localY < rowTop or localY > rowTop + ih * scale then return nil end
    local row = rows[idx]
    local screenRowY = y + rowTop - (st.scroll or 0)
    local slotRect = { x = x, y = screenRowY, w = iw * scale, h = ih * scale }
    local hitUnit = dpsPointInRect(mx, my, slotRect)
    if row then
        local portrait = getDpsPortraitImage(assets, battlefield, row)
        if portrait then
            local portraitX = tonumber(cfg.portraitX or 3) or 3
            local portraitY = tonumber(cfg.portraitY or 3) or 3
            local portraitScale = math.max(1, math.floor(tonumber(cfg.portraitScale or 1) or 1))
            local pr = {
                x = x + portraitX,
                y = screenRowY + portraitY,
                w = portrait:getWidth() * portraitScale,
                h = portrait:getHeight() * portraitScale,
            }
            hitUnit = hitUnit or dpsPointInRect(mx, my, pr)
        end
    end
    if hitUnit then return row, idx end
    return nil
end

local function getDpsDamageHoverTip(ui, area, assets, battlefield, mx, my)
    if not (ui and area and assets and mx and my) then return nil end
    if isDpsInputDisabled(ui, battlefield) then return nil end
    if ui._shopMode or ui._stoneMode then return nil end
    if ui.pauseOverlayState and ui.pauseOverlayState.active then return nil end
    local rows = getDpsRows(battlefield)
    if not (rows and #rows > 0) then return nil end
    local st = ensureDpsWindowState(ui)
    if not (st and ((st.open == true) or ((st.progress or 0) > 0.01))) then return nil end
    local p = clamp(st.progress or 0, 0, 1)
    local e = 1 - (1 - p) * (1 - p) * (1 - p)
    local panelRect = computeDpsPanelRect(ui, assets, e)
    if not panelRect then return nil end
    local cfg = (ui.dpsWindow and ui.dpsWindow.slotList) or {}
    local slotImg = assets and assets.ui and assets.ui.dpsSlot
    local scale = math.max(1, math.floor(tonumber(cfg.scale or 2) or 2))
    local ih = slotImg and slotImg:getHeight() or 18
    local x = panelRect.x + (tonumber(cfg.x or 476) or 476)
    local y = panelRect.y + (tonumber(cfg.y or 52) or 52)
    local viewH = math.max(1, tonumber(cfg.viewH or 156) or 156)
    if mx < x or my < y or my > y + viewH then return nil end
    local gap = tonumber(cfg.gap or 4) or 4
    local rowH = ih * scale + gap
    local localY = (my - y) + (st.scroll or 0)
    local idx = math.floor(localY / math.max(1, rowH)) + 1
    local rowTop = (idx - 1) * rowH
    local row = rows[idx]
    if not row then return nil end
    if localY < rowTop or localY > rowTop + ih * scale then return nil end

    local maxDamage = 0
    for _, r in ipairs(rows) do
        maxDamage = math.max(maxDamage, tonumber(r and r.damage or 0) or 0)
    end
    if maxDamage <= 0 then return nil end
    local dmg = math.max(0, math.floor((tonumber(row.damage or 0) or 0) + 0.5))
    local skillDmg = math.min(dmg, math.max(0, math.floor((tonumber(row.skillDamage or 0) or 0) + 0.5)))
    local barX = tonumber(cfg.damageBarX or 40) or 40
    local barW = math.max(1, tonumber(cfg.damageBarW or 92) or 92)
    local barH = math.max(2, tonumber(cfg.damageBarH or 5) or 5)
    local barOffsetY = tonumber(cfg.damageBarOffsetY or 15) or 15
    local shadowBottomPx = math.max(0, math.floor(tonumber(cfg.damageBarShadowBottomPx or 1) or 1))
    local screenRowY = y + rowTop - (st.scroll or 0)
    local by = screenRowY + barOffsetY
    local fillW = math.floor(barW * clamp(dmg / maxDamage, 0, 1) + 0.5)
    local skillW = math.min(fillW, math.floor(barW * clamp(skillDmg / maxDamage, 0, 1) + 0.5))
    local baseW = math.max(0, fillW - skillW)
    local baseRect = { x = x + barX, y = by, w = baseW, h = barH + shadowBottomPx }
    local skillRect = { x = x + barX + math.max(0, fillW - skillW), y = by, w = skillW, h = barH + shadowBottomPx }
    local currentLang = _G.currentGameLang or 'ko'
    local skillText = lang.getText('dps_skill_damage', currentLang)
    local baseText = lang.getText('dps_basic_damage', currentLang)
    if skillW > 0 and dpsPointInRect(mx, my, skillRect) then
        return { text = skillText, mx = mx, my = my }
    end
    if baseW > 0 and dpsPointInRect(mx, my, baseRect) then
        return { text = baseText, mx = mx, my = my }
    end
    return nil
end

function M.updateDpsHoverUnit(ui, area, assets, battlefield, mx, my)
    if not ui then return nil end
    local row, idx = getDpsHoveredRow(ui, area, assets, battlefield, mx, my)
    ui._dpsHoverUnit = row and row.unit or nil
    ui._dpsHoverRow = row or nil
    ui._dpsHoverRowIndex = idx
    ui._dpsDamageHoverTip = getDpsDamageHoverTip(ui, area, assets, battlefield, mx, my)
    if row then
        local battleRef = row.battleUnit
        local rosterRef = row.unit
        local useBattleRef = battleRef and battleRef.alive ~= false
            and (battlefield and battlefield.mode == 'battle' or battlefield and battlefield.gameOver == true)
        local ref = useBattleRef and battleRef or rosterRef or battleRef
        ui._dpsHoverTarget = ref and {
            kind = (ref == battleRef) and 'ally' or (row.kind or 'roster'),
            ref = ref,
            sym = row.sym or ref.sym,
            x = ref.x or mx,
            y = ref.y or my,
        } or nil
    else
        ui._dpsHoverTarget = nil
    end
    return ui._dpsHoverUnit
end

function M.hitTestDpsSlotList(ui, area, assets, battlefield, mx, my)
    return getDpsHoveredRow(ui, area, assets, battlefield, mx, my) ~= nil
end

function M.handleDpsSandboxTuningMousePressed(ui, area, assets, battlefield, mx, my, button)
    if button ~= 1 then return false end
    if not isDpsSandboxTuningVisible(ui, battlefield) then return false end
    local st = ensureDpsWindowState(ui)
    local e = 1 - (1 - clamp(st.progress or 0, 0, 1)) * (1 - clamp(st.progress or 0, 0, 1)) * (1 - clamp(st.progress or 0, 0, 1))
    local panelRect = computeDpsPanelRect(ui, assets, e)
    local rects = getDpsTuningRects(ui, panelRect)
    local ed = getDpsScrollEditor(ui)
    if not (panelRect and rects and ed) then return false end

    if pointInRect(mx, my, rects.adjust) then
        ed.active = not ed.active
        ed.drag = nil
        return true
    end
    if not ed.active then return false end
    if pointInRect(mx, my, rects.save) then
        if saveDpsScrollTuning(ui) then
            local now = love.timer and love.timer.getTime and love.timer.getTime() or 0
            ed.savedUntil = now + 1.25
        end
        return true
    end

    local b = rects.box
    if pointInRect(mx, my, b) then
        local mode = 'move'
        if mx >= b.x + b.w - 8 and my >= b.y + b.h - 8 then
            mode = 'resizeBoth'
        elseif mx >= b.x + b.w - 8 then
            mode = 'resizeW'
        elseif my >= b.y + b.h - 8 then
            mode = 'resizeH'
        end
        ed.drag = {
            mode = mode,
            startX = mx,
            startY = my,
            boxX = b.x,
            boxY = b.y,
            boxW = b.w,
            boxH = b.h,
        }
        return true
    end
    return false
end

function M.handleDpsSandboxTuningMouseMoved(ui, area, assets, battlefield, mx, my)
    if not isDpsSandboxTuningVisible(ui, battlefield) then return false end
    local ed = getDpsScrollEditor(ui)
    if not (ed and ed.active and ed.drag) then return false end
    local st = ensureDpsWindowState(ui)
    local p = clamp(st.progress or 0, 0, 1)
    local e = 1 - (1 - p) * (1 - p) * (1 - p)
    local panelRect = computeDpsPanelRect(ui, assets, e)
    if not panelRect then return false end

    local d = ed.drag
    local dx = mx - (d.startX or mx)
    local dy = my - (d.startY or my)
    local box = { x = d.boxX, y = d.boxY, w = d.boxW, h = d.boxH }
    if d.mode == 'move' then
        box.x = d.boxX + dx
        box.y = d.boxY + dy
    elseif d.mode == 'resizeW' then
        box.w = d.boxW + dx
    elseif d.mode == 'resizeH' then
        box.h = d.boxH + dy
    elseif d.mode == 'resizeBoth' then
        box.w = d.boxW + dx
        box.h = d.boxH + dy
    end

    box.x = clamp(box.x, panelRect.x, panelRect.x + panelRect.w - 24)
    box.y = clamp(box.y, panelRect.y, panelRect.y + panelRect.h - 24)
    box.w = clamp(box.w, 24, panelRect.x + panelRect.w - box.x)
    box.h = clamp(box.h, 24, panelRect.y + panelRect.h - box.y)
    applyDpsEditorBox(ui, panelRect, box)
    return true
end

function M.handleDpsSandboxTuningMouseReleased(ui)
    local ed = getDpsScrollEditor(ui)
    if ed and ed.drag then
        ed.drag = nil
        return true
    end
    return false
end

function M.drawDpsButton(ui, area, assets, shopMode, stoneMode, battlefield)
    if ui then
        ui._dpsTitleOverlayPanelRect = nil
        ui._dpsEmptyOverlayPanelRect = nil
        ui._dpsEmptyOverlayVisible = false
    end
    if shopMode or stoneMode then return end
    local st = ensureDpsWindowState(ui)
    if st and battlefield and battlefield.gameOver == true then
        st.open = true
    end
    local panelEase = updateDpsWindowProgress(ui)
    local rect = computeDpsButtonRect(ui, area, assets, panelEase)
    if not rect then return end
    local img = getDpsButtonImage(ui, assets) or rect.img
    local x, y, scale, iw, ih = rect.x, rect.y, rect.scale, rect.iw, rect.ih
    local cfg = (ui and ui.dpsButton) or {}

    local hovered = false
    if cfg.hover ~= false and not isDpsInputDisabled(ui, battlefield)
        and not (battlefield and battlefield.gameOver == true)
        and not (ui and ui.pauseOverlayState and ui.pauseOverlayState.active) then
        local mx = ui and ui.tooltip and ui.tooltip.mouseX
        local my = ui and ui.tooltip and ui.tooltip.mouseY
        if mx and my then
            hovered = mx >= x and mx <= x + iw * scale and my >= y and my <= y + ih * scale
        end
    end

    -- Draw only the hover outline behind dpswindow.png, so the panel masks the
    -- part of the outline that overlaps the window body.
    if hovered then
        local sh = getButtonHoverOutlineShader()
        if sh then
            love.graphics.setShader(sh)
            sh:send('texelStep', { 1 / math.max(1, iw), 1 / math.max(1, ih) })
            sh:send('outlineColor', cfg.outlineColor or { 237 / 255, 230 / 255, 243 / 255, 1.0 })
            sh:send('threshold', cfg.outlineThreshold or 0.5)
            sh:send('radiusPx', cfg.outlineRadiusPx or 2.0)
            love.graphics.setColor(1, 1, 1, 1)
            love.graphics.draw(img, x, y, 0, scale, scale)
            love.graphics.setShader()
        end
    end

    local panelRect = computeDpsPanelRect(ui, assets, panelEase)
    if panelRect and ui and ui.virtual and area then
        local cfgWin = (ui and ui.dpsWindow) or {}
        local titleCfg = cfgWin and cfgWin.title
        local titleHighRes = not (titleCfg and titleCfg.highRes == false)
        if titleHighRes then
            ui._dpsTitleOverlayPanelRect = panelRect
        else
            ui._dpsTitleOverlayPanelRect = nil
        end
        love.graphics.setColor(1, 1, 1, cfgWin.alpha or 1)
        love.graphics.draw(panelRect.img, panelRect.x, panelRect.y, 0, panelRect.sx, panelRect.sy)
        love.graphics.setColor(1, 1, 1, 1)
        if not titleHighRes then
            drawDpsWindowTitle(ui, panelRect)
        end
        drawDpsSlotList(ui, panelRect, assets, battlefield)
        drawDpsSandboxTuning(ui, panelRect, battlefield)
        drawDpsHoverTip(ui, ui._dpsDamageHoverTip)
    end

    local shadow = assets and assets.ui and assets.ui.dpsShadow
    if shadow then
        local sw, sh = shadow:getWidth(), shadow:getHeight()
        local sx = math.floor(x + (iw * scale - sw * scale) * 0.5 + tonumber(cfg.shadowOffsetX or 0) + 0.5)
        local sy = math.floor(y + (ih * scale - sh * scale) * 0.5 + tonumber(cfg.shadowOffsetY or 0) + 0.5)
        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.draw(shadow, sx, sy, 0, scale, scale)
    end

    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.draw(img, x, y, 0, scale, scale)
    love.graphics.setColor(1, 1, 1, 1)
end

local function hsvToRgb(h, s, v)
    local r, g, b
    local i = math.floor(h * 6)
    local f = h * 6 - i
    local p = v * (1 - s)
    local q = v * (1 - f * s)
    local t = v * (1 - (1 - f) * s)
    i = i % 6
    if i == 0 then r, g, b = v, t, p
    elseif i == 1 then r, g, b = q, v, p
    elseif i == 2 then r, g, b = p, v, t
    elseif i == 3 then r, g, b = p, q, v
    elseif i == 4 then r, g, b = t, p, v
    elseif i == 5 then r, g, b = v, p, q
    end
    return r, g, b
end

local _slotWinEffects = {}

function M.triggerSlotWinEffects(ui, gridRect, lineId, winGrade)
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
    local line = lines[lineId]
    if not line or not gridRect then return end
    
    local ix, iy, iw, ih = gridRect.x, gridRect.y, gridRect.w, gridRect.h
    local cols, rows = 3, 3
    local colW = iw / cols
    local rowH = ih / rows
    local groundY = iy + ih + 40
    
    local numConfetti = 6
    local numSparkles = 1
    local numCoins = 0
    local flashAlpha = 0
    local flashCol = { 1, 1, 1 }
    local textVal = nil
    local textCol = { 1, 0.9, 0.3 }
    local textRainbow = false
    
    if winGrade == 'advanced' then
        numConfetti = 12
        numSparkles = 3
        flashAlpha = 0.08
        flashCol = { 0.5, 1.0, 0.5 }
        textCol = { 0.5, 1.0, 0.5 }
    elseif winGrade == 'rare' then
        numConfetti = 20
        numSparkles = 5
        flashAlpha = 0.18
        flashCol = { 0.3, 0.6, 1.0 }
        textCol = { 0.3, 0.7, 1.0 }
    elseif winGrade == 'legendary' then
        numConfetti = 35
        numSparkles = 8
        numCoins = 0
        flashAlpha = 0.35
        flashCol = { 1.0, 0.75, 0.15 }
        textCol = { 1.0, 0.75, 0.1 }
    elseif winGrade == 'prism' then
        numConfetti = 75
        numSparkles = 15
        numCoins = 0
        flashAlpha = 0.6
        flashCol = { 1.0, 0.95, 1.0 }
        textRainbow = true
    end
    
    local cellPositions = {}
    for _, rc in ipairs(line) do
        local r, c = rc[1], rc[2]
        local colX = ix + (c - 1) * colW
        local cx = math.floor(colX + colW / 2 + 0.5)
        local cy = math.floor(iy + (r - 0.5) * rowH + 0.5)
        table.insert(cellPositions, { x = cx, y = cy })
    end
    
    for _, pos in ipairs(cellPositions) do
        for k = 1, numSparkles do
            local angle = math.random() * math.pi * 2
            local dist = math.random(5, 25)
            table.insert(_slotWinEffects, {
                type = 'sparkle',
                x = pos.x + math.cos(angle) * dist,
                y = pos.y + math.sin(angle) * dist,
                size = math.random(10, 20),
                angle = math.random() * math.pi * 2,
                vangle = (math.random() > 0.5 and 1 or -1) * (2 + math.random() * 4),
                r = textCol[1], g = textCol[2], b = textCol[3],
                t = 0,
                dur = 0.4 + math.random() * 0.3
            })
        end
        
        for k = 1, numConfetti do
            local angle = math.random() * math.pi * 2
            local minVel, maxVel = 60, 150
            if winGrade == 'advanced' then
                minVel, maxVel = 80, 200
            elseif winGrade == 'rare' then
                minVel, maxVel = 100, 260
            elseif winGrade == 'legendary' then
                minVel, maxVel = 120, 340
            elseif winGrade == 'prism' then
                minVel, maxVel = 150, 480
            end
            local vel = math.random(minVel, maxVel)
            local r, g, b = textCol[1], textCol[2], textCol[3]
            if winGrade == 'prism' then
                r, g, b = hsvToRgb(math.random(), 0.9, 1.0)
            elseif math.random() < 0.38 then
                -- Mix in a bit of rainbow colors for all non-prism grades!
                r, g, b = hsvToRgb(math.random(), 0.78, 1.0)
            elseif winGrade == 'normal' then
                local grey = 0.55 + math.random() * 0.15
                r, g, b = grey, grey, grey
            else
                local offset = (math.random() * 2 - 1) * 0.15
                r = clamp(r + offset, 0, 1)
                g = clamp(g + offset, 0, 1)
                b = clamp(b + offset, 0, 1)
            end
            table.insert(_slotWinEffects, {
                type = 'confetti',
                x = pos.x,
                y = pos.y,
                vx = math.cos(angle) * vel,
                vy = math.sin(angle) * vel - 150,
                size = math.random(6, 12),
                angle = math.random() * math.pi * 2,
                vangle = (math.random() * 2 - 1) * (10 + math.random() * 15),
                r = r, g = g, b = b,
                t = 0,
                dur = 1.0 + math.random() * 0.8
            })
        end
    end
    
    if numCoins > 0 then
        local spawnX = ix + iw / 2
        local spawnY = iy + ih - 15
        for k = 1, numCoins do
            table.insert(_slotWinEffects, {
                type = 'coin',
                x = spawnX + (math.random() * 60 - 30),
                y = spawnY,
                vx = (math.random() * 320 - 160),
                vy = -(350 + math.random() * 350),
                angle = math.random() * math.pi * 2,
                vangle = (math.random() * 2 - 1) * (8 + math.random() * 12),
                groundY = groundY,
                t = 0,
                dur = 1.8 + math.random() * 0.6,
                volume = (winGrade == 'prism') and 0.5 or 0.35
            })
        end
    end
    
    if flashAlpha > 0 then
        table.insert(_slotWinEffects, {
            type = 'screenFlash',
            r = flashCol[1], g = flashCol[2], b = flashCol[3],
            maxAlpha = flashAlpha,
            t = 0,
            dur = 0.35
        })
    end
    
    if textVal then
        local midX = ix + iw / 2
        local midY = iy + ih / 2
        if #cellPositions == 3 then
            midX = cellPositions[2].x
            midY = cellPositions[2].y
        end
        table.insert(_slotWinEffects, {
            type = 'floatText',
            text = textVal,
            x = midX,
            y = midY - 20,
            vy = -90,
            r = textCol[1], g = textCol[2], b = textCol[3],
            rainbow = textRainbow,
            t = 0,
            dur = 1.1
        })
    end
    
    -- Play custom procedural sound layer in the background
    local audio = Assets and Assets.audio
    if audio then
        local customSfx = nil
        if winGrade == 'normal' or winGrade == 'advanced' then
            customSfx = audio.custom_win
        elseif winGrade == 'rare' then
            customSfx = audio.custom_winrare
        elseif winGrade == 'legendary' then
            customSfx = audio.custom_winlegend
        elseif winGrade == 'prism' then
            customSfx = audio.custom_winprism
        end
        if customSfx then
            if winGrade == 'advanced' and customSfx.setPitch then
                customSfx:setPitch(1.15)
            elseif customSfx.setPitch then
                customSfx:setPitch(1.0)
            end
            if customSfx:isPlaying() then customSfx:stop() end
            customSfx:play()
        end
    end
end

function M.updateSlotWinEffects(dt)
    dt = dt or 0
    for i = #_slotWinEffects, 1, -1 do
        local e = _slotWinEffects[i]
        e.t = e.t + dt
        if e.t >= e.dur then
            table.remove(_slotWinEffects, i)
        else
            if e.type == 'confetti' then
                e.x = e.x + e.vx * dt
                e.y = e.y + e.vy * dt
                e.vy = e.vy + 750 * dt
                e.vx = e.vx * math.pow(0.96, dt * 60)
                e.angle = e.angle + e.vangle * dt
            elseif e.type == 'coin' then
                e.x = e.x + e.vx * dt
                e.y = e.y + e.vy * dt
                e.vy = e.vy + 1100 * dt
                e.angle = e.angle + e.vangle * dt
                if e.y >= e.groundY and e.vy > 0 then
                    e.y = e.groundY
                    e.vy = -e.vy * 0.45
                    e.vx = e.vx * 0.65
                    e.vangle = e.vangle * 0.5
                    
                    if math.abs(e.vy) > 35 then
                        local sfx = Assets and Assets.audio and Assets.audio.coinClink
                        if sfx then
                            sfx:setPitch(0.85 + math.random() * 0.3)
                            sfx:setVolume(e.volume or 0.3)
                            if sfx:isPlaying() then sfx:stop() end
                            sfx:play()
                        end
                    end
                end
            elseif e.type == 'sparkle' then
                e.angle = e.angle + e.vangle * dt
            elseif e.type == 'floatText' then
                e.y = e.y + e.vy * dt
                e.vy = e.vy * math.pow(0.90, dt * 60)
            end
        end
    end
end

function M.drawSlotWinEffects(ui, gridRect)
    if not gridRect then return end
    
    local numActive = #_slotWinEffects
    if numActive == 0 then return end
    
    love.graphics.push("all")
    
    local winW, winH = love.graphics.getDimensions()
    for _, e in ipairs(_slotWinEffects) do
        if e.type == 'screenFlash' then
            local alpha = math.max(0, 1 - e.t / e.dur) * e.maxAlpha
            love.graphics.setColor(e.r, e.g, e.b, alpha)
            love.graphics.rectangle('fill', 0, 0, winW, winH)
        end
    end
    
    for _, e in ipairs(_slotWinEffects) do
        if e.type == 'sparkle' then
            local progress = e.t / e.dur
            local scale = math.sin(progress * math.pi)
            local size = e.size * scale
            
            love.graphics.setColor(e.r, e.g, e.b, 0.9 * (1 - progress))
            love.graphics.push()
            love.graphics.translate(e.x, e.y)
            love.graphics.rotate(e.angle)
            
            love.graphics.setLineWidth(2.5)
            love.graphics.line(-size, 0, size, 0)
            love.graphics.line(0, -size, 0, size)
            love.graphics.rectangle('fill', -size * 0.25, -size * 0.25, size * 0.5, size * 0.5)
            love.graphics.pop()
        end
    end
    
    for _, e in ipairs(_slotWinEffects) do
        if e.type == 'confetti' then
            local alpha = math.max(0, 1 - e.t / e.dur)
            love.graphics.setColor(e.r, e.g, e.b, alpha)
            love.graphics.push()
            love.graphics.translate(e.x, e.y)
            love.graphics.rotate(e.angle)
            love.graphics.rectangle('fill', -e.size / 2, -e.size / 4, e.size, e.size / 2)
            love.graphics.pop()
        end
    end
    
    for _, e in ipairs(_slotWinEffects) do
        if e.type == 'coin' then
            local alpha = math.max(0, 1 - e.t / e.dur)
            love.graphics.push()
            love.graphics.translate(e.x, e.y)
            love.graphics.rotate(e.angle)
            
            love.graphics.setColor(1.0, 0.85, 0.15, alpha)
            love.graphics.circle('fill', 0, 0, 7)
            
            love.graphics.setColor(0.85, 0.65, 0.0, alpha)
            love.graphics.setLineWidth(1.5)
            love.graphics.circle('line', 0, 0, 7)
            
            love.graphics.setColor(0.2, 0.2, 0.2, alpha * 0.8)
            love.graphics.rectangle('fill', -2, -2, 4, 4)
            
            love.graphics.pop()
        end
    end
    
    local font = getDpsTitleFont(ui) or love.graphics.getFont()
    love.graphics.setFont(font)
    for _, e in ipairs(_slotWinEffects) do
        if e.type == 'floatText' then
            local progress = e.t / e.dur
            local scale = 1.0
            local alpha = 1.0
            if progress < 0.15 then
                scale = (progress / 0.15) * 1.5
            elseif progress < 0.8 then
                scale = 1.5 - (progress - 0.15) * 0.77 * 0.5
            else
                scale = 1.11
                alpha = math.max(0, 1 - (progress - 0.8) / 0.2)
            end
            
            local tw = font:getWidth(e.text)
            local th = font:getHeight()
            
            love.graphics.push()
            love.graphics.translate(e.x, e.y)
            love.graphics.scale(scale, scale)
            
            love.graphics.setColor(0.0, 0.0, 0.0, alpha * 0.8)
            love.graphics.print(e.text, -tw / 2 + 1.5, -th / 2 + 1.5)
            
            if e.rainbow then
                local r, g, b = hsvToRgb((love.timer.getTime() * 1.5 + e.x * 0.005) % 1.0, 0.9, 1.0)
                love.graphics.setColor(r, g, b, alpha)
            else
                love.graphics.setColor(e.r, e.g, e.b, alpha)
            end
            
            love.graphics.print(e.text, -tw / 2, -th / 2)
            love.graphics.pop()
        end
    end
    
    love.graphics.pop()
end

function M.drawDpsTitleOverlay(ui)
    if not ui then return end
    local panelRect = ui._dpsTitleOverlayPanelRect or ui._dpsEmptyOverlayPanelRect
    if not panelRect then return end
    local titleCfg = ui.dpsWindow and ui.dpsWindow.title
    if ui._dpsTitleOverlayPanelRect and not (titleCfg == false or (titleCfg and titleCfg.highRes == false)) then
        drawDpsWindowTitle(ui, ui._dpsTitleOverlayPanelRect)
    end
    if ui._dpsEmptyOverlayVisible and ui._dpsEmptyOverlayPanelRect then
        drawDpsEmptyMessage(ui, ui._dpsEmptyOverlayPanelRect)
    end
end

return M
