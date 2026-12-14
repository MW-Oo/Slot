local M = {}
local mainMenu = require('src.ui.mainmenu') -- Required for currency check
local constants = require('src.data.constants')
local lang = require('src.data.language')
local FontResolver = require('src.data.font_resolver')
local uiConfig = require('src.ui.config')
local CountImpact = require('src.ui.count_impact')
local upgradeNodeIcons = {}
local upgradeNodeIconPaths = {
    slotodds = 'src/sprites/icons/menu/upgrade/01slotodds.png',
    slotadvanced = 'src/sprites/icons/menu/upgrade/04advancedresearch1.png',
    slotadvanced2 = 'src/sprites/icons/menu/upgrade/19advancedresearch2.png',
    slotadvanced3 = 'src/sprites/icons/menu/upgrade/20advancedresearch3.png',
    slotrare = 'src/sprites/icons/menu/upgrade/21rareresearch1.png',
    corereroll = 'src/sprites/icons/menu/upgrade/22corereroll.png',
    firstcorespin = 'src/sprites/icons/menu/upgrade/29firstcorespin.png',
    firstcoreuncommon = 'src/sprites/icons/menu/upgrade/30corechoice.png',
    shopreroll = 'src/sprites/icons/menu/upgrade/23shopreroll.png',
    iteminventory = 'src/sprites/icons/menu/upgrade/24iteminventory.png',
    itemrefund = 'src/sprites/icons/menu/upgrade/25refundbook.png',
    iteminventory2 = 'src/sprites/icons/menu/upgrade/26iteminventory2.png',
    itemresearch = 'src/sprites/icons/menu/upgrade/27debuffitemresearch.png',
    shoppin = 'src/sprites/icons/menu/upgrade/28shoppin.png',
    maxunit = 'src/sprites/icons/menu/upgrade/03maxunit.png',
    maxunit2 = 'src/sprites/icons/menu/upgrade/10maxunit2.png',
    maxunit3 = 'src/sprites/icons/menu/upgrade/11maxunit3.png',
    maxhp = 'src/sprites/icons/menu/upgrade/02heart.png',
    maxhp2 = 'src/sprites/icons/menu/upgrade/18heartII.png',
    noviceshield = 'src/sprites/icons/menu/upgrade/12noviceshield.png',
    startgold = 'src/sprites/icons/menu/upgrade/13startgold.png',
    comebackspin = 'src/sprites/icons/menu/upgrade/14emergencygrant.png',
    gateheal = 'src/sprites/icons/menu/upgrade/15regenhp.png',
    comebackgold = 'src/sprites/icons/menu/upgrade/16comebackgold.png',
    startgold2 = 'src/sprites/icons/menu/upgrade/17startgold2.png',
    slotnudge = 'src/sprites/icons/menu/upgrade/05nudge.png',
    preptime = 'src/sprites/icons/menu/upgrade/06prephourglass.png',
    interest = 'src/sprites/icons/menu/upgrade/07InterestBonus.png',
    preptime2 = 'src/sprites/icons/menu/upgrade/08prephourglass2.png',
    preptimerdisabled = 'src/sprites/icons/menu/upgrade/09prephourglass3.png'
}
local solidColorShader = nil
local glowShader = nil -- New Glow Shader
local whitePixel = nil -- Dummy texture for shader
local originiteIcon = nil
local goldIcon = nil
local originiteFont = nil
local originiteFontKey = nil
local tooltipFont = nil
local tooltipFontKey = nil
local titleBg = nil
local menuFont = nil
local menuFontKey = nil
local mouseRightIcon = nil
local mouseLeftIcon = nil
local backButtonImg = nil
local backButtonState = { scale = 0.9, pressed = false, rect = nil }
local uiHoverSound = nil
local uiClickSound = nil
local CHINESE_FONT_PATH = 'src/data/font/Chinese/arkpixel10.ttf'
local CHINESE_FONT_SIZE = 10
local CHINESE_TTF_HINTING = 'normal'

local pendingAction = nil
local pendingTimer = 0
local originiteCountImpact = {}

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

local function loadUpgradeFont(path, size)
    if isChineseLanguage() then
        path = CHINESE_FONT_PATH
        size = size or CHINESE_FONT_SIZE
    end
    if type(path) ~= 'string' or path == '' or not love.filesystem.getInfo(path) then
        return nil
    end
    local ok, font
    if path:lower():match('%.ttf$') or path:lower():match('%.otf$') then
        ok, font = pcall(love.graphics.newFont, path, size or CHINESE_FONT_SIZE, CHINESE_TTF_HINTING)
    else
        ok, font = pcall(love.graphics.newFont, path)
    end
    if ok and font then
        font:setFilter('nearest', 'nearest')
        if isChineseLanguage() and _G.registerChineseShadowFont then
            _G.registerChineseShadowFont(font)
        end
        return font
    end
    return nil
end

local function loadExactUpgradeFont(path, size)
    if type(path) ~= 'string' or path == '' or not love.filesystem.getInfo(path) then
        return nil
    end
    local ok, font
    local lower = tostring(path):lower()
    if lower:match('%.ttf$') or lower:match('%.otf$') then
        ok, font = pcall(love.graphics.newFont, path, size or CHINESE_FONT_SIZE, CHINESE_TTF_HINTING)
    else
        ok, font = pcall(love.graphics.newFont, path)
    end
    if ok and font then
        font:setFilter('nearest', 'nearest')
        return font
    end
    return nil
end

local function resolveUpgradeFont(basePath)
    local langCode = currentLanguage()
    local path = isChineseLanguage() and CHINESE_FONT_PATH or FontResolver.resolve(basePath, langCode)
    if type(path) ~= 'string' or path == '' then
        path = basePath
    end
    return path, langCode
end

local function refreshCachedFont(currentFont, currentKey, basePath)
    local path, langCode = resolveUpgradeFont(basePath)
    local key = tostring(langCode) .. '|' .. tostring(path)
    if currentFont and currentKey == key then
        return currentFont, currentKey
    end
    local loaded = loadUpgradeFont(path, isChineseLanguage() and CHINESE_FONT_SIZE or nil)
    if loaded then
        if _G.maybeRegisterSLineTtfTextEffect then
            _G.maybeRegisterSLineTtfTextEffect(loaded, basePath, path, langCode)
        end
        if isChineseLanguage() and _G.registerChineseLatinFallbackFont then
            local fallbackPath = _G.resolveChineseLatinFallbackPath and _G.resolveChineseLatinFallbackPath(basePath) or basePath
            _G.registerChineseLatinFallbackFont(loaded, loadExactUpgradeFont(fallbackPath, CHINESE_FONT_SIZE))
        end
        return loaded, key
    end
    if currentKey ~= key then
        return nil, nil
    end
    return currentFont, currentKey
end

function M.getOriginiteFont()
    originiteFont, originiteFontKey = refreshCachedFont(originiteFont, originiteFontKey, 'src/data/font/Galmuri9WSLine.fnt')
    return originiteFont
end

function M.reloadLanguageFonts()
    originiteFont = nil
    originiteFontKey = nil
    tooltipFont = nil
    tooltipFontKey = nil
    menuFont = nil
    menuFontKey = nil
end

-- Background Shader
local bgShader = nil
local bgShaderCode = [[
    extern number time;
    extern number scale;

    // Random function
    float random(vec2 st) {
        return fract(sin(dot(st.xy, vec2(12.9898,78.233))) * 43758.5453123);
    }

    // Value Noise
    float noise(vec2 st) {
        vec2 i = floor(st);
        vec2 f = fract(st);
        float a = random(i);
        float b = random(i + vec2(1.0, 0.0));
        float c = random(i + vec2(0.0, 1.0));
        float d = random(i + vec2(1.0, 1.0));
        vec2 u = f * f * (3.0 - 2.0 * f);
        return mix(a, b, u.x) + (c - a)* u.y * (1.0 - u.x) + (d - b) * u.x * u.y;
    }

    // Fractal Brownian Motion (Cloudy look)
    float fbm(vec2 st) {
        float value = 0.0;
        float amplitude = 0.5;
        for (int i = 0; i < 4; i++) {
            value += amplitude * noise(st);
            st *= 2.0;
            amplitude *= 0.5;
        }
        return value;
    }

    vec4 effect(vec4 color, Image texture, vec2 texture_coords, vec2 screen_coords) {
        // 1. Pixelate
        float pixelSize = 3.0 * scale;
        vec2 p = floor(screen_coords / pixelSize);

        // 2. Moving Coordinates (Slow drift)
        vec2 uv = p / 200.0;
        uv.x += time * 0.02;
        uv.y += time * 0.01;

        // 3. Generate Cloud Pattern
        float n = fbm(uv);

        // 4. Secondary Detail Layer (Warps the first one)
        float n2 = fbm(uv + vec2(n * 2.0, n * 0.5) - time * 0.05);

        // Combine
        float finalNoise = mix(n, n2, 0.6);

        // 5. Color Palette (Harmonizing with #2e222f, #3e3546)
        // We create a deep, mysterious void that isn't just a pattern

        vec3 colDeep = vec3(0.10, 0.08, 0.14); // Darker than #2e222f (Abyss)
        vec3 colBase = vec3(0.18, 0.13, 0.18); // #2e222f (UI Dark)
        vec3 colMid  = vec3(0.24, 0.21, 0.28); // #3e3546 (UI Light)
        vec3 colHigh = vec3(0.35, 0.25, 0.35); // Faint Highlight

        vec3 col = colDeep;

        // Smooth mixing based on noise height
        col = mix(col, colBase, smoothstep(0.2, 0.5, finalNoise));
        col = mix(col, colMid,  smoothstep(0.5, 0.7, finalNoise));
        col = mix(col, colHigh, smoothstep(0.7, 1.0, finalNoise));

        // 6. Vignette (Darken edges to focus on center UI)
        vec2 vUV = screen_coords / love_ScreenSize.xy;
        float vignette = 1.0 - smoothstep(0.5, 1.5, length(vUV - 0.5) * 1.5);
        col *= vignette;

        return vec4(col, 1.0);
    }
]]

-- Camera State
local camX, camY = 0, 0
local isDragging = false
local dragStartX, dragStartY = 0, 0
local lastCamX, lastCamY = 0, 0
local WORLD_SIZE = 680

-- Sandbox State
local isSandbox = false
local sandboxButtons = {}

-- Animation State
local iconStates = {}

local function getIconState(id)
    if not iconStates[id] then
        iconStates[id] = {
            scaleX = 1.0,
            scaleY = 1.0,
            pressed = false,
            pressTimer = 0,
            shakeT = 0,
            shakeDur = 0,
            shakeAmp = 0,
            pulseT = 0, -- For upgrade available effect
            shineT = love.math.random() * -2.0, -- Random start delay for shine
            flashT = 0, -- For impact flash
            isPopping = false, -- For impact animation
            popTimer = 0,
            -- Unlock Animation
            unlockLineProgress = 0,
            revealed = false,
            isAppearing = false,
            appearTimer = 0,
            isDisappearing = false,
            disappearTimer = 0,
            -- Energy Particles
            energyParticles = {}
        }
    end
    return iconStates[id]
end

local function startDisappear(state)
    if not state then return end
    state.isDisappearing = true
    state.disappearTimer = 0
    state.isAppearing = false
end

-- Initialize default states
local soState = getIconState('slotodds')
soState.revealed = true -- First icon is always revealed
local mhState = getIconState('maxhp')
mhState.revealed = false
getIconState('maxhp2')
getIconState('noviceshield')
getIconState('startgold')
getIconState('comebackspin')
getIconState('gateheal')
getIconState('comebackgold')
getIconState('startgold2')
getIconState('maxunit')
getIconState('maxunit2')
getIconState('maxunit3')
getIconState('slotnudge')
getIconState('slotadvanced')
getIconState('slotadvanced2')
getIconState('slotadvanced3')
getIconState('slotrare')
getIconState('corereroll')
getIconState('firstcorespin')
getIconState('firstcoreuncommon')
getIconState('shopreroll')
getIconState('iteminventory')
getIconState('itemrefund')
getIconState('iteminventory2')
getIconState('itemresearch')
getIconState('shoppin')
getIconState('preptime')
getIconState('interest')
getIconState('preptime2')
getIconState('preptimerdisabled')

-- Interaction State
local hoveredIcon = nil
local lastHoveredIcon = nil

local function ensureUiSounds()
    if love.filesystem and love.filesystem.getInfo and love.filesystem.getInfo('web.flag', 'file') then
        return
    end
    if not uiHoverSound then
        local src = loadedAssets and loadedAssets.audio and loadedAssets.audio.buttonHover
        if not src then
            local path = 'src/audio/ui/buttonhover1.wav'
            local ok, s = pcall(love.audio.newSource, path, 'static')
            if not ok then
                path = 'audio/ui/buttonhover1.wav'
                ok, s = pcall(love.audio.newSource, path, 'static')
            end
            if ok and s then src = s end
        end
        if src then
            local baseVol = (ui and ui.menuSettings and ui.menuSettings.sfxVolume) or 1.0
            if src.setVolume then src:setVolume(baseVol * 1.6) end
            uiHoverSound = src
        end
    end
    if not uiClickSound then
        local src = loadedAssets and loadedAssets.audio and loadedAssets.audio.buttonClick
        if not src then
            local path = 'src/audio/ui/buttonclick1.wav'
            local ok, s = pcall(love.audio.newSource, path, 'static')
            if not ok then
                path = 'audio/ui/buttonclick1.wav'
                ok, s = pcall(love.audio.newSource, path, 'static')
            end
            if ok and s then src = s end
        end
        if src then
            local baseVol = (ui and ui.menuSettings and ui.menuSettings.sfxVolume) or 1.0
            if src.setVolume then src:setVolume(baseVol * 1.6) end
            uiClickSound = src
        end
    end
end
local tooltipSide = nil
local iconRects = {} -- Store rects for all icons: {id = {x,y,w,h}}

-- Background Particles (Stars)
local particles = {}
local MAX_PARTICLES = 100
local PARTICLE_AREA = 2000
for i=1, MAX_PARTICLES do
    table.insert(particles, {
        x = love.math.random(-PARTICLE_AREA/2, PARTICLE_AREA/2),
        y = love.math.random(-PARTICLE_AREA/2, PARTICLE_AREA/2),
        size = love.math.random(1, 2), -- Small stars
        speedX = love.math.random(-5, 5), -- Very slow drift
        speedY = love.math.random(-5, 5),
        alpha = love.math.random() * 0.5 + 0.2,
        t = love.math.random() * 100,
        blinkSpeed = love.math.random() * 2 + 1
    })
end

-- Shooting Stars
local shootingStars = {}
local SHOOTING_STAR_TIMER = 0
local NEXT_SHOOTING_STAR = 2.0

function M.resetCamera()
    camX = 0
    camY = 0
    isDragging = false

    -- Reset all icon states
    for id, state in pairs(iconStates) do
        state.scaleX = 1.0
        state.scaleY = 1.0
        state.pressed = false
        state.shakeT = 0
    end

    hoveredIcon = nil

    -- Reset back button
    if backButtonState then
        backButtonState.pressed = false
        backButtonState.scale = 0.9
    end

    -- Reset particles slightly to feel fresh
    for _, p in ipairs(particles) do
        p.x = love.math.random(-PARTICLE_AREA/2, PARTICLE_AREA/2)
        p.y = love.math.random(-PARTICLE_AREA/2, PARTICLE_AREA/2)
    end
end

-- Helpers for Tooltip Style
local function hexToRGBA(hex)
    hex = hex:gsub('#','')
    -- Permanent-upgrade state palette: preserve the original hues while reducing
    -- saturation and contrast against the game's dark purple/brown UI.
    if hex == '6FAACC' then
        hex = '73A1B8' -- completed: softened blue
    elseif hex == '5FAF6F' then
        hex = '69A873' -- available: softened green
    elseif hex == 'A84F5A' then
        hex = 'A65B67' -- unavailable: softened red
    end
    local r = tonumber(hex:sub(1,2),16)/255
    local g = tonumber(hex:sub(3,4),16)/255
    local b = tonumber(hex:sub(5,6),16)/255
    return r,g,b,1
end

local function floori(v) return math.floor(v or 0) end

local COLORS = {
    boxFill = {0,0,0,0.80},
    boxBorder = nil,
    label = (function() local r,g,b=hexToRGBA('#999999'); return {r,g,b,1} end)(),
    value = {1,1,1,1},
    gaugeBg = (function() local r,g,b=hexToRGBA('#2A2A2A'); return {r,g,b,1} end)(),
    gaugeFill = (function() local r,g,b=hexToRGBA('#4FC3F7'); return {r,g,b,1} end)(),
    hint = (function() local r,g,b=hexToRGBA('#EDE6F3'); return {r,g,b,1} end)(), -- SOFT_WHITE
    separator = {1, 1, 1, 0.2},
}

local RADIUS = 3

local function getUnitPixelSize()
    return 1
end

local function drawPixelRoundedBox(x, y, w, h, fillCol, borderCol)
    local unitPx = getUnitPixelSize()
    local k = math.max(1, math.floor(((RADIUS or 3) / unitPx) + 0.5))
    local maxK = math.min(math.floor(w / (2*unitPx)), math.floor(h / (2*unitPx)))
    if maxK < 1 then maxK = 1 end
    if k > maxK then k = maxK end
    local r = k * unitPx

    -- Fill color
    if fillCol then love.graphics.setColor(fillCol[1], fillCol[2], fillCol[3], (fillCol[4] or 1)) end

    -- Center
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
            love.graphics.rectangle('fill', floori(x + inset), floori(y + i * unitPx), floori(rowW), floori(unitPx))
            love.graphics.rectangle('fill', floori(x + inset), floori(y + h - (i + 1) * unitPx), floori(rowW), floori(unitPx))
        end
    end

    -- Border
    if borderCol then
        love.graphics.setColor(borderCol[1], borderCol[2], borderCol[3], (borderCol[4] or 1))
        local t = unitPx
        for i = 0, (k - 1) do
            local inset = r - (i + 1) * unitPx
            if inset < 0 then inset = 0 end

            if i == 0 then
                -- Top/Bottom outermost edges (full width)
                local rowW = w - 2 * inset
                if rowW > 0 then
                    love.graphics.rectangle('fill', floori(x + inset), floori(y + i * unitPx), floori(rowW), floori(t))
                    love.graphics.rectangle('fill', floori(x + inset), floori(y + h - (i + 1) * unitPx), floori(rowW), floori(t))
                end
            else
                -- Corner steps (only ends)
                -- Top Left
                love.graphics.rectangle('fill', floori(x + inset), floori(y + i * unitPx), floori(t), floori(t))
                -- Top Right
                love.graphics.rectangle('fill', floori(x + w - inset - t), floori(y + i * unitPx), floori(t), floori(t))

                -- Bottom Left
                love.graphics.rectangle('fill', floori(x + inset), floori(y + h - (i + 1) * unitPx), floori(t), floori(t))
                -- Bottom Right
                love.graphics.rectangle('fill', floori(x + w - inset - t), floori(y + h - (i + 1) * unitPx), floori(t), floori(t))
            end
        end
        local midH = h - 2 * r
        if midH > 0 then
            love.graphics.rectangle('fill', floori(x), floori(y + r), floori(t), floori(midH))
            love.graphics.rectangle('fill', floori(x + w - t), floori(y + r), floori(t), floori(midH))
        end
    end
end

-- State
local iconRect = nil
-- hoveredIcon moved to top

-- Data
local upgrades = {
    maxhp = {
        nodeId = "A01",
        nameKey = "upgrade_maxhp_name",
        descKey = "upgrade_maxhp_desc",
        stat = "5 -> 6",
        cost = 1
    },
    maxhp2 = {
        nodeId = "A11",
        nameKey = "upgrade_maxhp2_name",
        descKey = "upgrade_maxhp2_desc",
        statKey = "upgrade_maxhp2_stat",
        stat = "6 -> 7",
        cost = 22
    },
    noviceshield = {
        nodeId = "A03",
        nameKey = "upgrade_noviceshield_name",
        descKey = "upgrade_noviceshield_desc",
        statKey = "upgrade_noviceshield_stat",
        stat = "First life loss 0 -> 1",
        cost = 4
    },
    startgold = {
        nodeId = "A02",
        nameKey = "upgrade_startgold_name",
        descKey = "upgrade_startgold_desc",
        statKey = "upgrade_startgold_stat",
        stat = "Starting {gold.png} 450 -> 500",
        cost = 2
    },
    comebackspin = {
        nodeId = "A06",
        nameKey = "upgrade_comebackspin_name",
        descKey = "upgrade_comebackspin_desc",
        statKey = "upgrade_comebackspin_stat",
        stat = "First spin guaranteed win",
        cost = 20
    },
    gateheal = {
        nodeId = "A09",
        nameKey = "upgrade_gateheal_name",
        descKey = "upgrade_gateheal_desc",
        statKey = "upgrade_gateheal_stat",
        stat = "Life recovery",
        cost = 48
    },
    comebackgold = {
        nodeId = "A05",
        nameKey = "upgrade_comebackgold_name",
        descKey = "upgrade_comebackgold_desc",
        statKey = "upgrade_comebackgold_stat",
        stat = "After defeat {gold.png} 0 -> 100",
        cost = 9
    },
    startgold2 = {
        nodeId = "A04",
        nameKey = "upgrade_startgold2_name",
        descKey = "upgrade_startgold2_desc",
        statKey = "upgrade_startgold2_stat",
        stat = "Starting {gold.png} 500 -> 550",
        cost = 7
    },
    slotnudge = {
        nodeId = "B02",
        nameKey = "upgrade_slotnudge_name",
        descKey = "upgrade_slotnudge_desc",
        statKey = "upgrade_slotnudge_stat",
        stat = "Nudge spin cost reduction",
        cost = 3
    },
    preptime = {
        nodeId = "B03",
        nameKey = "upgrade_preptime_name",
        descKey = "upgrade_preptime_desc",
        statKey = "upgrade_preptime_stat",
        stat = "60s -> 70s",
        cost = 3
    },
    interest = {
        nodeId = "B05",
        nameKey = "upgrade_interest_name",
        descKey = "upgrade_interest_desc",
        statKey = "upgrade_interest_stat",
        stat = "Interest 0 -> 50",
        cost = 8
    },
    preptime2 = {
        nodeId = "B07",
        nameKey = "upgrade_preptime2_name",
        descKey = "upgrade_preptime2_desc",
        statKey = "upgrade_preptime2_stat",
        stat = "70s -> 80s",
        cost = 24
    },
    preptimerdisabled = {
        nodeId = "B10",
        nameKey = "upgrade_preptimerdisabled_name",
        descKey = "upgrade_preptimerdisabled_desc",
        statKey = "upgrade_preptimerdisabled_stat",
        stat = "80s -> {infinity}",
        cost = 420
    },
    slotodds = {
        nodeId = "S01",
        nameKey = "upgrade_slotodds_name",
        descKey = "upgrade_slotodds_desc",
        statKey = "upgrade_slotodds_stat",
        stat = "Locked -> Unsealed",
        cost = 1
    },
    slotadvanced = {
        nodeId = "R01",
        nameKey = "upgrade_slotadvanced_name",
        descKey = "upgrade_slotadvanced_desc",
        statKey = "upgrade_slotadvanced_stat",
        stat = "怨좉툒 0% -> 5%",
        cost = 4
    },
    slotadvanced2 = {
        nodeId = "R02",
        nameKey = "upgrade_slotadvanced2_name",
        descKey = "upgrade_slotadvanced2_desc",
        statKey = "upgrade_slotadvanced2_stat",
        stat = "Advanced 5% -> 10%",
        cost = 12
    },
    slotadvanced3 = {
        nodeId = "R03",
        nameKey = "upgrade_slotadvanced3_name",
        descKey = "upgrade_slotadvanced3_desc",
        statKey = "upgrade_slotadvanced3_stat",
        stat = "Advanced 10% -> 15%",
        cost = 28
    },
    slotrare = {
        nodeId = "R04",
        nameKey = "upgrade_slotrare_name",
        descKey = "upgrade_slotrare_desc",
        statKey = "upgrade_slotrare_stat",
        stat = "Rare 0% -> 2%",
        cost = 70
    },
    corereroll = {
        nodeId = "K01",
        nameKey = "upgrade_corereroll_name",
        descKey = "upgrade_corereroll_desc",
        statKey = "upgrade_corereroll_stat",
        stat = "Free reroll 0 -> 1",
        cost = 10
    },
    firstcorespin = {
        nodeId = "K02",
        nameKey = "upgrade_firstcorespin_name",
        descKey = "upgrade_firstcorespin_desc",
        statKey = "upgrade_firstcorespin_stat",
        stat = "First core required spins 0 -> -1",
        cost = 30
    },
    firstcoreuncommon = {
        nodeId = "K03",
        nameKey = "upgrade_firstcoreuncommon_name",
        descKey = "upgrade_firstcoreuncommon_desc",
        statKey = "upgrade_firstcoreuncommon_stat",
        stat = "Uncommon core appears",
        cost = 60
    },
    shopreroll = {
        nodeId = "M01",
        nameKey = "upgrade_shopreroll_name",
        descKey = "upgrade_shopreroll_desc",
        statKey = "upgrade_shopreroll_stat",
        stat = "Shop reroll discount 0 -> 1",
        cost = 6
    },
    iteminventory = {
        nodeId = "M03",
        nameKey = "upgrade_iteminventory_name",
        descKey = "upgrade_iteminventory_desc",
        statKey = "upgrade_iteminventory_stat",
        stat = "Item slots 6 -> 7",
        cost = 45
    },
    itemrefund = {
        nodeId = "M04",
        nameKey = "upgrade_itemrefund_name",
        descKey = "upgrade_itemrefund_desc",
        statKey = "upgrade_itemrefund_stat",
        stat = "Refund rate 50% -> 80%",
        cost = 35
    },
    iteminventory2 = {
        nodeId = "M12",
        nameKey = "upgrade_iteminventory2_name",
        descKey = "upgrade_iteminventory2_desc",
        statKey = "upgrade_iteminventory2_stat",
        stat = "Item slots 7 -> 8",
        cost = 160
    },
    itemresearch = {
        nodeId = "M05",
        nameKey = "upgrade_itemresearch_name",
        descKey = "upgrade_itemresearch_desc",
        statKey = "upgrade_itemresearch_stat",
        stat = "2 specialist items added",
        cost = 24
    },
    shoppin = {
        nodeId = "M02",
        nameKey = "upgrade_shoppin_name",
        descKey = "upgrade_shoppin_desc",
        statKey = "upgrade_shoppin_stat",
        stat = "Pin product",
        cost = 30
    },
    maxunit = {
        nodeId = "B01",
        nameKey = "upgrade_maxunit_name",
        descKey = "upgrade_maxunit_desc",
        stat = "5 -> 6",
        cost = 6
    },
    maxunit2 = {
        nodeId = "B06",
        nameKey = "upgrade_maxunit2_name",
        descKey = "upgrade_maxunit2_desc",
        statKey = "upgrade_maxunit2_stat",
        stat = "6 -> 7",
        cost = 70
    },
    maxunit3 = {
        nodeId = "B09",
        nameKey = "upgrade_maxunit3_name",
        descKey = "upgrade_maxunit3_desc",
        statKey = "upgrade_maxunit3_stat",
        stat = "7 -> 8",
        cost = 180
    }
}

local function isStage1EasyCleared()
    local stageSelect = mainMenu and mainMenu.stageSelect
    local cleared = stageSelect and stageSelect.clearedDifficulties
    return cleared and cleared[1] and cleared[1][1] == true
end

local function isStage3NormalCleared()
    local stageSelect = mainMenu and mainMenu.stageSelect
    local cleared = stageSelect and stageSelect.clearedDifficulties
    return cleared and cleared[3] and cleared[3][2] == true
end

local function isPurchaseRequirementMet(id)
    if id == 'slotadvanced' then
        return isStage1EasyCleared()
    end
    if id == 'slotrare' then
        return isStage3NormalCleared()
    end
    if id == 'itemresearch' then
        return false
    end
    if id == 'shoppin' then
        return false
    end
    return true
end

local function meetsPurchaseRequirement(id)
    if id == 'noviceshield' then
        return upgrades.maxhp and upgrades.maxhp.maxed == true
    end
    if id == 'startgold' then
        return upgrades.maxhp and upgrades.maxhp.maxed == true
    end
    if id == 'comebackspin' then
        return upgrades.noviceshield and upgrades.noviceshield.maxed == true
    end
    if id == 'gateheal' then
        return upgrades.comebackspin and upgrades.comebackspin.maxed == true
    end
    if id == 'comebackgold' then
        return upgrades.startgold and upgrades.startgold.maxed == true
    end
    if id == 'startgold2' then
        return upgrades.startgold and upgrades.startgold.maxed == true
    end
    if id == 'maxhp2' then
        return upgrades.comebackgold and upgrades.comebackgold.maxed == true
    end
    if id == 'slotnudge' then
        return upgrades.maxunit and upgrades.maxunit.maxed == true
    end
    if id == 'preptime' then
        return upgrades.maxunit and upgrades.maxunit.maxed == true
    end
    if id == 'maxunit2' then
        return upgrades.maxunit and upgrades.maxunit.maxed == true
    end
    if id == 'maxunit3' then
        return upgrades.maxunit2 and upgrades.maxunit2.maxed == true
    end
    if id == 'interest' then
        return upgrades.preptime and upgrades.preptime.maxed == true
    end
    if id == 'preptime2' then
        return upgrades.preptime and upgrades.preptime.maxed == true
    end
    if id == 'preptimerdisabled' then
        return upgrades.preptime2 and upgrades.preptime2.maxed == true
    end
    if id == 'slotadvanced' then
        return (upgrades.slotadvanced and upgrades.slotadvanced.maxed == true) or isPurchaseRequirementMet(id)
    end
    if id == 'slotadvanced2' then
        return upgrades.slotadvanced and upgrades.slotadvanced.maxed == true
    end
    if id == 'slotadvanced3' then
        return upgrades.slotadvanced2 and upgrades.slotadvanced2.maxed == true
    end
    if id == 'slotrare' then
        return upgrades.slotadvanced3 and upgrades.slotadvanced3.maxed == true and isPurchaseRequirementMet(id)
    end
    if id == 'corereroll' then
        return upgrades.slotadvanced and upgrades.slotadvanced.maxed == true
    end
    if id == 'firstcorespin' then
        return upgrades.corereroll and upgrades.corereroll.maxed == true
    end
    if id == 'firstcoreuncommon' then
        return upgrades.firstcorespin and upgrades.firstcorespin.maxed == true
    end
    if id == 'shopreroll' then
        return upgrades.slotadvanced and upgrades.slotadvanced.maxed == true
    end
    if id == 'iteminventory' then
        return upgrades.shopreroll and upgrades.shopreroll.maxed == true
    end
    if id == 'itemrefund' then
        return upgrades.iteminventory and upgrades.iteminventory.maxed == true
    end
    if id == 'iteminventory2' then
        return upgrades.iteminventory and upgrades.iteminventory.maxed == true
    end
    if id == 'itemresearch' then
        return upgrades.shopreroll and upgrades.shopreroll.maxed == true and isPurchaseRequirementMet(id)
    end
    if id == 'shoppin' then
        return upgrades.shopreroll and upgrades.shopreroll.maxed == true and isPurchaseRequirementMet(id)
    end
    return true
end

local function hasPurchaseRequirement(id)
    return id == 'slotadvanced' or id == 'slotrare' or id == 'itemresearch' or id == 'shoppin'
end

local function getPurchaseRequirementText(id, currentLang)
    if id == 'slotrare' or id == 'itemresearch' or id == 'shoppin' then
        return lang.getText('full_version_hint', currentLang)
    end
    if id == 'slotadvanced' then
        return lang.getText('clear_open_forest_easy_hint', currentLang)
    end
    return nil
end

local function getPurchaseRequirementSegments(id, currentLang)
    if id == 'slotrare' or id == 'itemresearch' or id == 'shoppin' then
        return nil
    end
    if id == 'slotadvanced' then
        return {
            { text = lang.getText('menu_stage_name_1', currentLang), kind = 'stage' },
            { text = lang.getText('difficulty_easy', currentLang), kind = 'difficulty' },
            { text = lang.getText('clear_label', currentLang), kind = 'clear' }
        }
    end
    return nil
end

local function getRequirementSegmentColors(isMaxed, requirementMet)
    if isMaxed then
        return {
            stage = {hexToRGBA('#9EDFFF')},
            difficulty = {hexToRGBA('#6FAACC')},
            clear = {hexToRGBA('#C7F1FF')}
        }
    elseif requirementMet then
        return {
            stage = {hexToRGBA('#8DFFB2')},
            difficulty = {hexToRGBA('#D7FF7A')},
            clear = {hexToRGBA('#5FAF6F')}
        }
    end
    return {
        stage = {hexToRGBA('#FF9A9A')},
        difficulty = {hexToRGBA('#FFB05F')},
        clear = {hexToRGBA('#A84F5A')}
    }
end

-- Apply current spin-luck upgrade effect to gameplay constants.
function M.applyUpgradeEffects()
    if constants and constants.slot then
        constants.slot.winSuppressProb = 0.0
        constants.slot.forceWinProb = 0.0
    end
    if constants and constants.unitGrades and constants.unitGrades.probabilities then
        local probs = constants.unitGrades.probabilities
        if upgrades.slotrare and upgrades.slotrare.maxed then
            probs.normal = 0.83
            probs.advanced = 0.15
            probs.rare = 0.02
        elseif upgrades.slotadvanced3 and upgrades.slotadvanced3.maxed then
            probs.normal = 0.85
            probs.advanced = 0.15
            probs.rare = 0.00
        elseif upgrades.slotadvanced2 and upgrades.slotadvanced2.maxed then
            probs.normal = 0.90
            probs.advanced = 0.10
            probs.rare = 0.00
        elseif upgrades.slotadvanced and upgrades.slotadvanced.maxed then
            probs.normal = 0.95
            probs.advanced = 0.05
            probs.rare = 0.00
        else
            probs.normal = 1.00
            probs.advanced = 0.00
            probs.rare = 0.00
        end
    end
end

-- Initial application
M.applyUpgradeEffects()

function M.getUpgradeState()
    local state = {}
    for k, v in pairs(upgrades) do
        if v.maxed then
            state[k] = true
        end
    end
    return state
end

function M.setUpgradeState(state)
    if not state then return end
    for k, v in pairs(upgrades) do
        if state[k] then
            v.maxed = true
        else
            v.maxed = false
        end
    end

    -- Update icon states to skip animations for already unlocked upgrades
    if upgrades.slotodds.maxed then
        local muState = getIconState('maxunit')
        muState.revealed = true
        muState.unlockLineProgress = 1
        muState.isAppearing = false
        muState.scaleX = 1.0
        muState.scaleY = 1.0

        local mhState = getIconState('maxhp')
        mhState.revealed = true
        mhState.unlockLineProgress = 1
        mhState.isAppearing = false
        mhState.scaleX = 1.0
        mhState.scaleY = 1.0

        local nsState = getIconState('noviceshield')
        local mhPurchased = upgrades.maxhp and upgrades.maxhp.maxed == true
        nsState.revealed = mhPurchased
        nsState.unlockLineProgress = mhPurchased and 1 or 0
        nsState.isAppearing = false
        nsState.scaleX = mhPurchased and 1.0 or 0
        nsState.scaleY = mhPurchased and 1.0 or 0

        local sgState = getIconState('startgold')
        sgState.revealed = mhPurchased
        sgState.unlockLineProgress = mhPurchased and 1 or 0
        sgState.isAppearing = false
        sgState.scaleX = mhPurchased and 1.0 or 0
        sgState.scaleY = mhPurchased and 1.0 or 0

        local cbState = getIconState('comebackspin')
        local nsPurchased = upgrades.noviceshield and upgrades.noviceshield.maxed == true
        cbState.revealed = nsPurchased
        cbState.unlockLineProgress = nsPurchased and 1 or 0
        cbState.isAppearing = false
        cbState.scaleX = nsPurchased and 1.0 or 0
        cbState.scaleY = nsPurchased and 1.0 or 0

        local ghState = getIconState('gateheal')
        local cbPurchased = upgrades.comebackspin and upgrades.comebackspin.maxed == true
        ghState.revealed = cbPurchased
        ghState.unlockLineProgress = cbPurchased and 1 or 0
        ghState.isAppearing = false
        ghState.scaleX = cbPurchased and 1.0 or 0
        ghState.scaleY = cbPurchased and 1.0 or 0

        local cgState = getIconState('comebackgold')
        local sgPurchased = upgrades.startgold and upgrades.startgold.maxed == true
        cgState.revealed = sgPurchased
        cgState.unlockLineProgress = sgPurchased and 1 or 0
        cgState.isAppearing = false
        cgState.scaleX = sgPurchased and 1.0 or 0
        cgState.scaleY = sgPurchased and 1.0 or 0

        local mh2State = getIconState('maxhp2')
        local cgPurchased = upgrades.comebackgold and upgrades.comebackgold.maxed == true
        mh2State.revealed = cgPurchased
        mh2State.unlockLineProgress = cgPurchased and 1 or 0
        mh2State.isAppearing = false
        mh2State.scaleX = cgPurchased and 1.0 or 0
        mh2State.scaleY = cgPurchased and 1.0 or 0

        local sg2State = getIconState('startgold2')
        sg2State.revealed = sgPurchased
        sg2State.unlockLineProgress = sgPurchased and 1 or 0
        sg2State.isAppearing = false
        sg2State.scaleX = sgPurchased and 1.0 or 0
        sg2State.scaleY = sgPurchased and 1.0 or 0

        local snState = getIconState('slotnudge')
        local muPurchased = upgrades.maxunit and upgrades.maxunit.maxed == true
        snState.revealed = muPurchased
        snState.unlockLineProgress = muPurchased and 1 or 0
        snState.isAppearing = false
        snState.scaleX = muPurchased and 1.0 or 0
        snState.scaleY = muPurchased and 1.0 or 0

        local ptState = getIconState('preptime')
        ptState.revealed = muPurchased
        ptState.unlockLineProgress = muPurchased and 1 or 0
        ptState.isAppearing = false
        ptState.scaleX = muPurchased and 1.0 or 0
        ptState.scaleY = muPurchased and 1.0 or 0

        local mu2State = getIconState('maxunit2')
        mu2State.revealed = muPurchased
        mu2State.unlockLineProgress = muPurchased and 1 or 0
        mu2State.isAppearing = false
        mu2State.scaleX = muPurchased and 1.0 or 0
        mu2State.scaleY = muPurchased and 1.0 or 0

        local mu3State = getIconState('maxunit3')
        local mu2Purchased = upgrades.maxunit2 and upgrades.maxunit2.maxed == true
        mu3State.revealed = mu2Purchased
        mu3State.unlockLineProgress = mu2Purchased and 1 or 0
        mu3State.isAppearing = false
        mu3State.scaleX = mu2Purchased and 1.0 or 0
        mu3State.scaleY = mu2Purchased and 1.0 or 0

        local inState = getIconState('interest')
        local ptPurchased = upgrades.preptime and upgrades.preptime.maxed == true
        inState.revealed = ptPurchased
        inState.unlockLineProgress = ptPurchased and 1 or 0
        inState.isAppearing = false
        inState.scaleX = ptPurchased and 1.0 or 0
        inState.scaleY = ptPurchased and 1.0 or 0

        local pt2State = getIconState('preptime2')
        pt2State.revealed = ptPurchased
        pt2State.unlockLineProgress = ptPurchased and 1 or 0
        pt2State.isAppearing = false
        pt2State.scaleX = ptPurchased and 1.0 or 0
        pt2State.scaleY = ptPurchased and 1.0 or 0

        local ptdState = getIconState('preptimerdisabled')
        local pt2Purchased = upgrades.preptime2 and upgrades.preptime2.maxed == true
        ptdState.revealed = pt2Purchased
        ptdState.unlockLineProgress = pt2Purchased and 1 or 0
        ptdState.isAppearing = false
        ptdState.scaleX = pt2Purchased and 1.0 or 0
        ptdState.scaleY = pt2Purchased and 1.0 or 0

        local saState = getIconState('slotadvanced')
        saState.revealed = true
        saState.unlockLineProgress = 1
        saState.isAppearing = false
        saState.scaleX = 1.0
        saState.scaleY = 1.0

        local sa2State = getIconState('slotadvanced2')
        local saPurchased = upgrades.slotadvanced and upgrades.slotadvanced.maxed == true
        sa2State.revealed = saPurchased
        sa2State.unlockLineProgress = saPurchased and 1 or 0
        sa2State.isAppearing = false
        sa2State.scaleX = saPurchased and 1.0 or 0
        sa2State.scaleY = saPurchased and 1.0 or 0

        local crState = getIconState('corereroll')
        crState.revealed = saPurchased
        crState.unlockLineProgress = saPurchased and 1 or 0
        crState.isAppearing = false
        crState.scaleX = saPurchased and 1.0 or 0
        crState.scaleY = saPurchased and 1.0 or 0

        local fcsState = getIconState('firstcorespin')
        local crPurchased = upgrades.corereroll and upgrades.corereroll.maxed == true
        fcsState.revealed = crPurchased
        fcsState.unlockLineProgress = crPurchased and 1 or 0
        fcsState.isAppearing = false
        fcsState.scaleX = crPurchased and 1.0 or 0
        fcsState.scaleY = crPurchased and 1.0 or 0

        local fcuState = getIconState('firstcoreuncommon')
        local fcsPurchased = upgrades.firstcorespin and upgrades.firstcorespin.maxed == true
        fcuState.revealed = fcsPurchased
        fcuState.unlockLineProgress = fcsPurchased and 1 or 0
        fcuState.isAppearing = false
        fcuState.scaleX = fcsPurchased and 1.0 or 0
        fcuState.scaleY = fcsPurchased and 1.0 or 0

        local shrState = getIconState('shopreroll')
        shrState.revealed = saPurchased
        shrState.unlockLineProgress = saPurchased and 1 or 0
        shrState.isAppearing = false
        shrState.scaleX = saPurchased and 1.0 or 0
        shrState.scaleY = saPurchased and 1.0 or 0

        local iiState = getIconState('iteminventory')
        local shrPurchased = upgrades.shopreroll and upgrades.shopreroll.maxed == true
        iiState.revealed = shrPurchased
        iiState.unlockLineProgress = shrPurchased and 1 or 0
        iiState.isAppearing = false
        iiState.scaleX = shrPurchased and 1.0 or 0
        iiState.scaleY = shrPurchased and 1.0 or 0

        local irState = getIconState('itemrefund')
        local iiPurchased = upgrades.iteminventory and upgrades.iteminventory.maxed == true
        irState.revealed = iiPurchased
        irState.unlockLineProgress = iiPurchased and 1 or 0
        irState.isAppearing = false
        irState.scaleX = iiPurchased and 1.0 or 0
        irState.scaleY = iiPurchased and 1.0 or 0

        local ii2State = getIconState('iteminventory2')
        ii2State.revealed = iiPurchased
        ii2State.unlockLineProgress = iiPurchased and 1 or 0
        ii2State.isAppearing = false
        ii2State.scaleX = iiPurchased and 1.0 or 0
        ii2State.scaleY = iiPurchased and 1.0 or 0

        local iresState = getIconState('itemresearch')
        iresState.revealed = shrPurchased
        iresState.unlockLineProgress = shrPurchased and 1 or 0
        iresState.isAppearing = false
        iresState.scaleX = shrPurchased and 1.0 or 0
        iresState.scaleY = shrPurchased and 1.0 or 0

        local spState = getIconState('shoppin')
        spState.revealed = shrPurchased
        spState.unlockLineProgress = shrPurchased and 1 or 0
        spState.isAppearing = false
        spState.scaleX = shrPurchased and 1.0 or 0
        spState.scaleY = shrPurchased and 1.0 or 0

        local sa3State = getIconState('slotadvanced3')
        local sa2Purchased = upgrades.slotadvanced2 and upgrades.slotadvanced2.maxed == true
        sa3State.revealed = sa2Purchased
        sa3State.unlockLineProgress = sa2Purchased and 1 or 0
        sa3State.isAppearing = false
        sa3State.scaleX = sa2Purchased and 1.0 or 0
        sa3State.scaleY = sa2Purchased and 1.0 or 0

        local srState = getIconState('slotrare')
        local sa3Purchased = upgrades.slotadvanced3 and upgrades.slotadvanced3.maxed == true
        srState.revealed = sa3Purchased
        srState.unlockLineProgress = sa3Purchased and 1 or 0
        srState.isAppearing = false
        srState.scaleX = sa3Purchased and 1.0 or 0
        srState.scaleY = sa3Purchased and 1.0 or 0
    else
        local muState = getIconState('maxunit')
        muState.revealed = false
        muState.unlockLineProgress = 0
        muState.isAppearing = false
        muState.isDisappearing = false
        muState.scaleX = 0
        muState.scaleY = 0

        local mhState = getIconState('maxhp')
        mhState.revealed = false
        mhState.unlockLineProgress = 0
        mhState.isAppearing = false
        mhState.isDisappearing = false
        mhState.scaleX = 0
        mhState.scaleY = 0

        local nsState = getIconState('noviceshield')
        nsState.revealed = false
        nsState.unlockLineProgress = 0
        nsState.isAppearing = false
        nsState.isDisappearing = false
        nsState.scaleX = 0
        nsState.scaleY = 0

        local sgState = getIconState('startgold')
        sgState.revealed = false
        sgState.unlockLineProgress = 0
        sgState.isAppearing = false
        sgState.isDisappearing = false
        sgState.scaleX = 0
        sgState.scaleY = 0

        local cbState = getIconState('comebackspin')
        cbState.revealed = false
        cbState.unlockLineProgress = 0
        cbState.isAppearing = false
        cbState.isDisappearing = false
        cbState.scaleX = 0
        cbState.scaleY = 0

        local ghState = getIconState('gateheal')
        ghState.revealed = false
        ghState.unlockLineProgress = 0
        ghState.isAppearing = false
        ghState.isDisappearing = false
        ghState.scaleX = 0
        ghState.scaleY = 0

        local cgState = getIconState('comebackgold')
        cgState.revealed = false
        cgState.unlockLineProgress = 0
        cgState.isAppearing = false
        cgState.isDisappearing = false
        cgState.scaleX = 0
        cgState.scaleY = 0

        local mh2State = getIconState('maxhp2')
        mh2State.revealed = false
        mh2State.unlockLineProgress = 0
        mh2State.isAppearing = false
        mh2State.isDisappearing = false
        mh2State.scaleX = 0
        mh2State.scaleY = 0

        local sg2State = getIconState('startgold2')
        sg2State.revealed = false
        sg2State.unlockLineProgress = 0
        sg2State.isAppearing = false
        sg2State.isDisappearing = false
        sg2State.scaleX = 0
        sg2State.scaleY = 0

        local snState = getIconState('slotnudge')
        snState.revealed = false
        snState.unlockLineProgress = 0
        snState.isAppearing = false
        snState.isDisappearing = false
        snState.scaleX = 0
        snState.scaleY = 0

        local ptState = getIconState('preptime')
        ptState.revealed = false
        ptState.unlockLineProgress = 0
        ptState.isAppearing = false
        ptState.isDisappearing = false
        ptState.scaleX = 0
        ptState.scaleY = 0

        local mu2State = getIconState('maxunit2')
        mu2State.revealed = false
        mu2State.unlockLineProgress = 0
        mu2State.isAppearing = false
        mu2State.isDisappearing = false
        mu2State.scaleX = 0
        mu2State.scaleY = 0

        local mu3State = getIconState('maxunit3')
        mu3State.revealed = false
        mu3State.unlockLineProgress = 0
        mu3State.isAppearing = false
        mu3State.isDisappearing = false
        mu3State.scaleX = 0
        mu3State.scaleY = 0

        local inState = getIconState('interest')
        inState.revealed = false
        inState.unlockLineProgress = 0
        inState.isAppearing = false
        inState.isDisappearing = false
        inState.scaleX = 0
        inState.scaleY = 0

        local pt2State = getIconState('preptime2')
        pt2State.revealed = false
        pt2State.unlockLineProgress = 0
        pt2State.isAppearing = false
        pt2State.isDisappearing = false
        pt2State.scaleX = 0
        pt2State.scaleY = 0

        local ptdState = getIconState('preptimerdisabled')
        ptdState.revealed = false
        ptdState.unlockLineProgress = 0
        ptdState.isAppearing = false
        ptdState.isDisappearing = false
        ptdState.scaleX = 0
        ptdState.scaleY = 0

        local saState = getIconState('slotadvanced')
        saState.revealed = false
        saState.unlockLineProgress = 0
        saState.isAppearing = false
        saState.isDisappearing = false
        saState.scaleX = 0
        saState.scaleY = 0

        local sa2State = getIconState('slotadvanced2')
        sa2State.revealed = false
        sa2State.unlockLineProgress = 0
        sa2State.isAppearing = false
        sa2State.isDisappearing = false
        sa2State.scaleX = 0
        sa2State.scaleY = 0

        local crState = getIconState('corereroll')
        crState.revealed = false
        crState.unlockLineProgress = 0
        crState.isAppearing = false
        crState.isDisappearing = false
        crState.scaleX = 0
        crState.scaleY = 0

        local fcsState = getIconState('firstcorespin')
        fcsState.revealed = false
        fcsState.unlockLineProgress = 0
        fcsState.isAppearing = false
        fcsState.isDisappearing = false
        fcsState.scaleX = 0
        fcsState.scaleY = 0

        local fcuState = getIconState('firstcoreuncommon')
        fcuState.revealed = false
        fcuState.unlockLineProgress = 0
        fcuState.isAppearing = false
        fcuState.isDisappearing = false
        fcuState.scaleX = 0
        fcuState.scaleY = 0

        local shrState = getIconState('shopreroll')
        shrState.revealed = false
        shrState.unlockLineProgress = 0
        shrState.isAppearing = false
        shrState.isDisappearing = false
        shrState.scaleX = 0
        shrState.scaleY = 0

        local iiState = getIconState('iteminventory')
        iiState.revealed = false
        iiState.unlockLineProgress = 0
        iiState.isAppearing = false
        iiState.isDisappearing = false
        iiState.scaleX = 0
        iiState.scaleY = 0

        local irState = getIconState('itemrefund')
        irState.revealed = false
        irState.unlockLineProgress = 0
        irState.isAppearing = false
        irState.isDisappearing = false
        irState.scaleX = 0
        irState.scaleY = 0

        local ii2State = getIconState('iteminventory2')
        ii2State.revealed = false
        ii2State.unlockLineProgress = 0
        ii2State.isAppearing = false
        ii2State.isDisappearing = false
        ii2State.scaleX = 0
        ii2State.scaleY = 0

        local iresState = getIconState('itemresearch')
        iresState.revealed = false
        iresState.unlockLineProgress = 0
        iresState.isAppearing = false
        iresState.isDisappearing = false
        iresState.scaleX = 0
        iresState.scaleY = 0

        local spState = getIconState('shoppin')
        spState.revealed = false
        spState.unlockLineProgress = 0
        spState.isAppearing = false
        spState.isDisappearing = false
        spState.scaleX = 0
        spState.scaleY = 0

        local sa3State = getIconState('slotadvanced3')
        sa3State.revealed = false
        sa3State.unlockLineProgress = 0
        sa3State.isAppearing = false
        sa3State.isDisappearing = false
        sa3State.scaleX = 0
        sa3State.scaleY = 0

        local srState = getIconState('slotrare')
        srState.revealed = false
        srState.unlockLineProgress = 0
        srState.isAppearing = false
        srState.isDisappearing = false
        srState.scaleX = 0
        srState.scaleY = 0
    end

    M.applyUpgradeEffects()
end

local function makeInlineTokens(text, font, textScale, inlineIconScale)
    local tokens = {}
    local i = 1
    text = tostring(text or "")
    while i <= #text do
        local goldS, goldE = text:find("{gold%.png}", i)
        local infinityS, infinityE = text:find("{infinity}", i, true)
        local s, e, tokenType
        if goldS and (not infinityS or goldS < infinityS) then
            s, e, tokenType = goldS, goldE, 'gold'
        elseif infinityS then
            s, e, tokenType = infinityS, infinityE, 'infinity'
        end
        if not s then
            local tail = text:sub(i)
            if #tail > 0 then table.insert(tokens, { type = 'text', text = tail }) end
            break
        end
        if s > i then table.insert(tokens, { type = 'text', text = text:sub(i, s - 1) }) end
        local nextI = e + 1
        if tokenType == 'infinity' then
            table.insert(tokens, { type = 'infinity', fallback = 'INF' })
            i = nextI
        else
            local rest = text:sub(nextI)
            local spaces, word = rest:match("^(%s*)(%S+)")
            if word then
                local num, suffix = word:match("^(%d+)(.*)$")
                local consumedSuffixLength = 0
                if num and (not suffix or suffix == '') then
                    local afterWord = rest:sub(#spaces + #word + 1)
                    local suffixSpaces, spacedSuffix = afterWord:match("^(%s+)(%S+)")
                    if spacedSuffix == 's' or spacedSuffix == 'sec' or spacedSuffix == 'seconds' then
                        suffix = spacedSuffix
                        consumedSuffixLength = #suffixSpaces + #spacedSuffix
                    end
                end
                table.insert(tokens, { type = 'iconword', icon = goldIcon, word = word, number = num, suffix = suffix, fallback = 'G' .. word })
                i = nextI + #spaces + #word + consumedSuffixLength
            else
                table.insert(tokens, { type = 'icon', icon = goldIcon, fallback = 'G' })
                i = nextI
            end
        end
    end
    return tokens
end

local function containsInlineToken(text)
    text = tostring(text or '')
    return text:find("{gold%.png}") ~= nil or text:find("{infinity}", 1, true) ~= nil
end

local function measureTextWidth(text, font, textScale)
    text = tostring(text or '')
    textScale = textScale or 1
    local mixedMeasure = rawget(_G, 'measureChineseMixedTextWidth')
    if type(mixedMeasure) == 'function' then
        local ok, w = pcall(mixedMeasure, text, font)
        if ok and type(w) == 'number' then return w * textScale end
    end
    return font:getWidth(text) * textScale
end

local function measureInlineTokens(tokens, font, textScale, inlineIconScale)
    local w = 0
    local layoutFont = layoutFontFor(font)
    local h = layoutFont:getHeight() * textScale
    for _, token in ipairs(tokens or {}) do
        if token.type == 'icon' and token.icon then
            local iw, ih = token.icon:getDimensions()
            w = w + iw * inlineIconScale
            h = math.max(h, ih * inlineIconScale)
        elseif token.type == 'iconword' and token.icon then
            local iw, ih = token.icon:getDimensions()
            local iconGap = math.max(3, math.floor(4 * textScale))
            w = w + iw * inlineIconScale + iconGap
            if token.number then
                local suffixText = (token.suffix and token.suffix ~= '') and (' ' .. token.suffix) or ''
                w = w + measureTextWidth(token.number, font, textScale) + measureTextWidth(suffixText, font, textScale)
            else
                w = w + measureTextWidth(token.word or '', font, textScale)
            end
            h = math.max(h, ih * inlineIconScale)
        elseif token.type == 'infinity' then
            local px = getUnitPixelSize()
            w = w + 16 * px
            h = math.max(h, 7 * px)
        else
            w = w + measureTextWidth(token.text or token.fallback or '', font, textScale)
        end
    end
    return w, h
end


local function drawPixelInfinity(x, y, color)
    local px = getUnitPixelSize()
    local pixels = {
        {2, 0}, {3, 0}, {4, 0}, {10, 0}, {11, 0}, {12, 0},
        {1, 1}, {5, 1}, {9, 1}, {13, 1},
        {0, 2}, {6, 2}, {8, 2}, {14, 2},
        {0, 3}, {7, 3}, {14, 3},
        {0, 4}, {6, 4}, {8, 4}, {14, 4},
        {1, 5}, {5, 5}, {9, 5}, {13, 5},
        {2, 6}, {3, 6}, {4, 6}, {10, 6}, {11, 6}, {12, 6}
    }
    local bx, by = math.floor(x), math.floor(y)
    local function drawPixels(dy)
        for _, p in ipairs(pixels) do
            love.graphics.rectangle('fill', bx + p[1] * px, by + p[2] * px + dy, px, px)
        end
    end
    love.graphics.setColor(0, 0, 0, 0.45)
    drawPixels(px)
    love.graphics.setColor(color or {1, 1, 1, 1})
    drawPixels(0)
end

local function drawInlineTokens(tokens, x, y, font, textScale, inlineIconScale, color, iconTint, numberColor)
    local cx = x
    local layoutFont = layoutFontFor(font)
    local textH = layoutFont:getHeight() * textScale
    local function drawTextToken(text)
        text = tostring(text or '')
        if not numberColor then
            love.graphics.setColor(color or {1, 1, 1, 1})
            love.graphics.print(text, math.floor(cx), math.floor(y), 0, textScale, textScale)
            cx = cx + measureTextWidth(text, font, textScale)
            return
        end

        local from = 1
        while from <= #text do
            local numberStart, numberEnd = text:find("%d+", from)
            if not numberStart then
                local tail = text:sub(from)
                love.graphics.setColor(color or {1, 1, 1, 1})
                love.graphics.print(tail, math.floor(cx), math.floor(y), 0, textScale, textScale)
                cx = cx + measureTextWidth(tail, font, textScale)
                break
            end
            if numberStart > from then
                local prefix = text:sub(from, numberStart - 1)
                love.graphics.setColor(color or {1, 1, 1, 1})
                love.graphics.print(prefix, math.floor(cx), math.floor(y), 0, textScale, textScale)
                cx = cx + measureTextWidth(prefix, font, textScale)
            end
            local number = text:sub(numberStart, numberEnd)
            love.graphics.setColor(numberColor)
            love.graphics.print(number, math.floor(cx), math.floor(y), 0, textScale, textScale)
            cx = cx + measureTextWidth(number, font, textScale)
            from = numberEnd + 1
        end
    end
    for _, token in ipairs(tokens or {}) do
        if token.type == 'icon' and token.icon then
            local iw, ih = token.icon:getDimensions()
            love.graphics.setColor(iconTint or {1, 1, 1, 1})
            local iy = y + math.floor((textH - ih * inlineIconScale) / 2) + 2
            love.graphics.draw(token.icon, math.floor(cx), math.floor(iy), 0, inlineIconScale, inlineIconScale)
            cx = cx + iw * inlineIconScale
        elseif token.type == 'iconword' and token.icon then
            local iw, ih = token.icon:getDimensions()
            local iconGap = math.max(3, math.floor(4 * textScale))
            love.graphics.setColor(iconTint or {1, 1, 1, 1})
            local iy = y + math.floor((textH - ih * inlineIconScale) / 2) + 2
            love.graphics.draw(token.icon, math.floor(cx), math.floor(iy), 0, inlineIconScale, inlineIconScale)
            cx = cx + iw * inlineIconScale + iconGap
            if token.number then
                love.graphics.setColor(numberColor or color or {1, 1, 1, 1})
                love.graphics.print(token.number, math.floor(cx), math.floor(y), 0, textScale, textScale)
                cx = cx + measureTextWidth(token.number, font, textScale)
                if token.suffix and token.suffix ~= '' then
                    local suffixText = ' ' .. token.suffix
                    love.graphics.setColor(color or {1, 1, 1, 1})
                    love.graphics.print(suffixText, math.floor(cx), math.floor(y), 0, textScale, textScale)
                    cx = cx + measureTextWidth(suffixText, font, textScale)
                end
            else
                love.graphics.setColor(color or {1, 1, 1, 1})
                local txt = token.word or ''
                love.graphics.print(txt, math.floor(cx), math.floor(y), 0, textScale, textScale)
                cx = cx + measureTextWidth(txt, font, textScale)
            end
        elseif token.type == 'infinity' then
            local px = getUnitPixelSize()
            local iy = y + math.floor((textH - 7 * px) / 2) + px * 2
            drawPixelInfinity(cx, iy, color or {1, 1, 1, 1})
            cx = cx + 16 * px
        else
            local txt = token.text or token.fallback or ''
            drawTextToken(txt)
        end
    end
end

local function wrapInlineText(text, font, wrapWidth, textScale, inlineIconScale)
    local raw = makeInlineTokens(text, font, textScale, inlineIconScale)
    local pieces = {}
    for _, token in ipairs(raw) do
        if token.type == 'text' then
            -- Keep the separator before each word so inline icons/particles do not
            -- swallow the visible space that follows them.
            for part in tostring(token.text):gmatch("%s*%S+") do
                table.insert(pieces, { type = 'text', text = part })
            end
        else
            table.insert(pieces, token)
        end
    end

    local lines, line, lineW = {}, {}, 0
    local function pushLine()
        table.insert(lines, line)
        line, lineW = {}, 0
    end
    local function splitTextPieces(text)
        local out = {}
        local current = ''
        for ch in tostring(text or ''):gmatch("[%z\1-\127\194-\244][\128-\191]*") do
            if current == '' and ch:match('%s') then
                current = ch
            elseif current ~= '' and current:match('^%s+$') then
                current = current .. ch
            else
                if current ~= '' then out[#out + 1] = current end
                current = ch
            end
        end
        if current ~= '' then out[#out + 1] = current end
        return out
    end
    for _, token in ipairs(pieces) do
        local tokenW = measureInlineTokens({token}, font, textScale, inlineIconScale)
        if token.type == 'text' and tokenW > wrapWidth then
            for _, part in ipairs(splitTextPieces(token.text)) do
                local partToken = { type = 'text', text = part }
                local partW = measureInlineTokens({partToken}, font, textScale, inlineIconScale)
                if lineW > 0 and lineW + partW > wrapWidth then
                    pushLine()
                    partToken.text = tostring(partToken.text):gsub("^%s+", "")
                    partW = measureInlineTokens({partToken}, font, textScale, inlineIconScale)
                end
                if partToken.text ~= '' then
                    table.insert(line, partToken)
                    lineW = lineW + partW
                end
            end
        else
            if lineW > 0 and lineW + tokenW > wrapWidth then
                pushLine()
                if token.type == 'text' then
                    token = { type = 'text', text = tostring(token.text):gsub("^%s+", "") }
                    tokenW = measureInlineTokens({token}, font, textScale, inlineIconScale)
                end
            end
            table.insert(line, token)
            lineW = lineW + tokenW
        end
    end
    if #line > 0 then table.insert(lines, line) end
    if #lines == 0 then table.insert(lines, {}) end
    return lines
end

function M.draw(ui, originiteAmount, skipCurrency)
    local W, H = ui.virtual.W, ui.virtual.H

    -- Reset tooltip side if hover target changed
    if hoveredIcon ~= lastHoveredIcon then
        tooltipSide = nil
        lastHoveredIcon = hoveredIcon
    end

    -- Initialize Shader if needed
    if not bgShader then
        local ok, shader = pcall(love.graphics.newShader, bgShaderCode)
        if ok then
            bgShader = shader
        else
            print("Shader Error: " .. tostring(shader))
        end
    end

    -- Draw Background with Shader
    if bgShader then
        bgShader:send('time', love.timer.getTime() % 10000)
        -- Calculate scale based on screen height vs virtual height (720)
        local scale = love.graphics.getHeight() / 720.0
        bgShader:send('scale', scale)

        love.graphics.setShader(bgShader)
        love.graphics.rectangle('fill', 0, 0, W, H)
        love.graphics.setShader()
    else
        -- Fallback
        love.graphics.setColor(0.1, 0.08, 0.15, 1)
        love.graphics.rectangle('fill', 0, 0, W, H)
    end

    -- Draw Shooting Stars (Behind everything)
    love.graphics.setColor(1, 1, 1, 1)
    for _, s in ipairs(shootingStars) do
        local tailX = s.x - math.cos(s.angle) * s.len
        local tailY = s.y - math.sin(s.angle) * s.len

        -- Fade out tail
        love.graphics.setLineWidth(s.thickness)
        love.graphics.setColor(1, 1, 1, s.life)
        love.graphics.line(s.x, s.y, tailX, tailY)
    end
    love.graphics.setLineWidth(1)

    -- Draw Particles (Stars)
    local dt = love.timer.getDelta()
    for _, p in ipairs(particles) do
        p.x = p.x + p.speedX * dt
        p.y = p.y + p.speedY * dt
        p.t = p.t + dt

        -- Wrap around large area
        local area = PARTICLE_AREA
        if p.x < -area/2 then p.x = p.x + area end
        if p.x > area/2 then p.x = p.x - area end
        if p.y < -area/2 then p.y = p.y + area end
        if p.y > area/2 then p.y = p.y - area end

        -- Parallax for particles (0.2 factor)
        local drawX = W/2 + p.x + camX * 0.2
        local drawY = H/2 + p.y + camY * 0.2

        -- Only draw if on screen
        if drawX > -10 and drawX < W + 10 and drawY > -10 and drawY < H + 10 then
            -- Twinkle effect
            local twinkle = math.sin(p.t * p.blinkSpeed) * 0.3 + 0.7
            love.graphics.setColor(1, 1, 1, p.alpha * twinkle)

            love.graphics.rectangle('fill', math.floor(drawX), math.floor(drawY), p.size, p.size)
        end
    end

    love.graphics.push()
    love.graphics.translate(math.floor(camX), math.floor(camY))

    -- World Bounds
    local boxSize = WORLD_SIZE
    local bx = (W - boxSize) / 2
    local by = (H - boxSize) / 2

    -- Load assets if needed
    for id, path in pairs(upgradeNodeIconPaths) do
        if not upgradeNodeIcons[id] then
            local ok, img = pcall(love.graphics.newImage, path)
            if ok then
                img:setFilter('nearest', 'nearest')
                upgradeNodeIcons[id] = img
            end
        end
    end

    if not originiteIcon then
        local path = 'src/sprites/icons/menu/originite.png'
        local ok, img = pcall(love.graphics.newImage, path)
        if ok then
            img:setFilter('nearest', 'nearest')
            originiteIcon = img
        end
    end

    if not goldIcon then
        local path = 'src/sprites/icons/tooltip/gold.png'
        local ok, img = pcall(love.graphics.newImage, path)
        if ok then
            img:setFilter('nearest', 'nearest')
            goldIcon = img
        end
    end

    M.getOriginiteFont()

    tooltipFont, tooltipFontKey = refreshCachedFont(tooltipFont, tooltipFontKey, 'src/data/font/Galmuri9WS.fnt')

    if not titleBg then
        local path = 'src/sprites/mainmenu/upgradetitle.png'
        local ok, img = pcall(love.graphics.newImage, path)
        if ok then
            img:setFilter('nearest', 'nearest')
            titleBg = img
        end
    end

    menuFont, menuFontKey = refreshCachedFont(menuFont, menuFontKey, 'src/data/font/Galmuri9WS.fnt')

    if not mouseRightIcon then
        local path = 'src/sprites/icons/menu/mouseright.png'
        local ok, img = pcall(love.graphics.newImage, path)
        if ok then
            img:setFilter('nearest', 'nearest')
            mouseRightIcon = img
        end
    end

    if not mouseLeftIcon then
        local path = 'src/sprites/icons/menu/mouseleft.png'
        local ok, img = pcall(love.graphics.newImage, path)
        if ok then
            img:setFilter('nearest', 'nearest')
            mouseLeftIcon = img
        end
    end

    if not backButtonImg then
        local path = 'src/sprites/mainmenu/backbutton.png'
        local ok, img = pcall(love.graphics.newImage, path)
        if ok then
            img:setFilter('nearest', 'nearest')
            backButtonImg = img
        end
    end

    -- Initialize shader if needed
    if not solidColorShader then
        solidColorShader = love.graphics.newShader[[
            vec4 effect(vec4 color, Image texture, vec2 texture_coords, vec2 screen_coords) {
                vec4 texcolor = Texel(texture, texture_coords);
                if (texcolor.a == 0.0) discard;
                return color;
            }
        ]]
    end

    -- Initialize Glow Shader
    if not glowShader then
        glowShader = love.graphics.newShader[[
            extern vec4 glowColor;

            vec4 effect(vec4 color, Image texture, vec2 texture_coords, vec2 screen_coords) {
                vec2 uv = texture_coords - 0.5;

                // Improved Rounded Box SDF to eliminate "X" artifact
                // Box half-size 0.25, Corner radius is handled by the distance field nature
                vec2 d = abs(uv) - 0.2;
                float dist = length(max(d, 0.0)) + min(max(d.x, d.y), 0.0);

                // Smooth falloff from the edge of the box
                // 0.0 is the edge of the box, 0.3 is the fade out distance
                float alpha = 1.0 - smoothstep(0.0, 0.3, dist);

                // Sharper falloff to reduce "large area" feel
                alpha = pow(alpha, 2.0);

                return glowColor * alpha;
            }
        ]]
    end

    if not whitePixel then
        whitePixel = love.graphics.newImage(love.image.newImageData(1, 1))
    end

    -- Reset hitboxes
    iconRects = {}

    local cx, cy = W/2, H/2

    -- Define positions
    local pos = {
        maxhp = {x = cx - 60, y = cy + 60},
        noviceshield = {x = cx - 60, y = cy + 140},
        startgold = {x = cx - 120, y = cy + 120},
        comebackspin = {x = cx - 60, y = cy + 220},
        gateheal = {x = cx - 60, y = cy + 300},
        comebackgold = {x = cx - 120, y = cy + 200},
        maxhp2 = {x = cx - 180, y = cy + 260},
        startgold2 = {x = cx - 180, y = cy + 180},
        slotodds = {x = cx, y = cy},
        maxunit = {x = cx + 60, y = cy + 60},
        maxunit2 = {x = cx + 120, y = cy + 120},
        maxunit3 = {x = cx + 180, y = cy + 180},
        slotnudge = {x = cx + 140, y = cy + 60},
        preptime = {x = cx + 60, y = cy + 140},
        interest = {x = cx, y = cy + 200},
        preptime2 = {x = cx + 120, y = cy + 200},
        preptimerdisabled = {x = cx + 180, y = cy + 260},
        slotadvanced = {x = cx, y = cy - 80},
        slotadvanced2 = {x = cx, y = cy - 160},
        slotadvanced3 = {x = cx, y = cy - 240},
        slotrare = {x = cx - 80, y = cy - 240},
        corereroll = {x = cx - 80, y = cy - 80},
        firstcorespin = {x = cx - 160, y = cy - 80},
        firstcoreuncommon = {x = cx - 240, y = cy - 80},
        shopreroll = {x = cx + 80, y = cy - 80},
        iteminventory = {x = cx + 140, y = cy - 140},
        itemrefund = {x = cx + 220, y = cy - 140},
        iteminventory2 = {x = cx + 200, y = cy - 200},
        itemresearch = {x = cx + 80, y = cy - 160},
        shoppin = {x = cx + 220, y = cy - 80}
    }

    -- Check unlock status
    local slotoddsData = upgrades.slotodds
    local slotoddsPurchased = (slotoddsData.maxed == true)
    local maxHpPurchased = (upgrades.maxhp and upgrades.maxhp.maxed == true)
    local noviceShieldState = getIconState('noviceshield')
    local startGoldState = getIconState('startgold')
    local comebackSpinState = getIconState('comebackspin')
    local noviceShieldPurchased = (upgrades.noviceshield and upgrades.noviceshield.maxed == true)
    local gateHealState = getIconState('gateheal')
    local comebackSpinPurchased = (upgrades.comebackspin and upgrades.comebackspin.maxed == true)
    local comebackGoldState = getIconState('comebackgold')
    local startGoldPurchased = (upgrades.startgold and upgrades.startgold.maxed == true)
    local maxHp2State = getIconState('maxhp2')
    local comebackGoldPurchased = (upgrades.comebackgold and upgrades.comebackgold.maxed == true)
    local startGold2State = getIconState('startgold2')
    local maxUnitPurchased = (upgrades.maxunit and upgrades.maxunit.maxed == true)
    local maxUnit2State = getIconState('maxunit2')
    local maxUnit3State = getIconState('maxunit3')
    local maxUnit2Purchased = (upgrades.maxunit2 and upgrades.maxunit2.maxed == true)
    local prepTimePurchased = (upgrades.preptime and upgrades.preptime.maxed == true)
    local prepTimeState = getIconState('preptime')
    local interestState = getIconState('interest')
    local prepTime2State = getIconState('preptime2')
    local prepTimerDisabledState = getIconState('preptimerdisabled')
    local prepTime2Purchased = (upgrades.preptime2 and upgrades.preptime2.maxed == true)
    local slotAdvanced2State = getIconState('slotadvanced2')
    local slotAdvancedPurchased = (upgrades.slotadvanced and upgrades.slotadvanced.maxed == true)
    local coreRerollState = getIconState('corereroll')
    local firstCoreSpinState = getIconState('firstcorespin')
    local coreRerollPurchased = (upgrades.corereroll and upgrades.corereroll.maxed == true)
    local firstCoreUncommonState = getIconState('firstcoreuncommon')
    local firstCoreSpinPurchased = (upgrades.firstcorespin and upgrades.firstcorespin.maxed == true)
    local shopRerollState = getIconState('shopreroll')
    local itemInventoryState = getIconState('iteminventory')
    local shopRerollPurchased = (upgrades.shopreroll and upgrades.shopreroll.maxed == true)
    local itemRefundState = getIconState('itemrefund')
    local itemInventoryPurchased = (upgrades.iteminventory and upgrades.iteminventory.maxed == true)
    local itemInventory2State = getIconState('iteminventory2')
    local itemResearchState = getIconState('itemresearch')
    local shopPinState = getIconState('shoppin')
    local slotAdvanced3State = getIconState('slotadvanced3')
    local slotAdvanced2Purchased = (upgrades.slotadvanced2 and upgrades.slotadvanced2.maxed == true)
    local slotRareState = getIconState('slotrare')
    local slotAdvanced3Purchased = (upgrades.slotadvanced3 and upgrades.slotadvanced3.maxed == true)

    -- Draw Connecting Line
    do
        local mhState = getIconState('maxhp')
        local showMaxHp = (slotoddsPurchased and (mhState.revealed or (mhState.unlockLineProgress or 0) > 0)) or mhState.isDisappearing
        if showMaxHp then
            -- Line between max HP and spin luck
            local lineColor = {1, 1, 1, 1}
            local mhData = upgrades.maxhp
            local mhMaxed = mhData and mhData.maxed or false
            local mhCanAfford = mhData and (originiteAmount >= mhData.cost)
            if mhMaxed then
                lineColor = {hexToRGBA('#6FAACC')}
            elseif mhCanAfford then
                lineColor = {hexToRGBA('#5FAF6F')}
            else
                lineColor = {hexToRGBA('#A84F5A')}
            end

            -- Line grows from spin luck (slotodds) down-left to extra life
            local startX, startY = pos.slotodds.x, pos.slotodds.y
            local endX, endY = pos.maxhp.x, pos.maxhp.y

            local progress = mhState.unlockLineProgress or 0
            local curX = startX + (endX - startX) * progress
            local curY = startY + (endY - startY) * progress

            -- Bloom/Glow line
            do
                local prevMode, prevAlpha = love.graphics.getBlendMode()
                love.graphics.setBlendMode("add", "alphamultiply")
                local bAlpha = 0.18
                local bAmp = 0.0
                local bHz = 0.0
                local bExpand = 6
                local bLayers = 10
                local bSoft = 2.3
                local wave = 1.0
                local a = (bAlpha + bAmp * wave)
                for i = 1, bLayers do
                    local t = (i - 0.5) / bLayers
                    local pad = bExpand * (t ^ 1.05)
                    local falloff = math.exp(-t * bSoft)
                    local la = a * falloff * 0.7
                    love.graphics.setColor(lineColor[1], lineColor[2], lineColor[3], la)
                    love.graphics.setLineWidth(2 + pad * 1.2)
                    love.graphics.line(startX, startY, curX, curY)
                end
                love.graphics.setBlendMode(prevMode or "alpha", prevAlpha or "alphamultiply")
            end

            -- Simple Static Line
            love.graphics.setColor(lineColor[1], lineColor[2], lineColor[3], 1.0)
            love.graphics.setLineWidth(2)
            love.graphics.line(startX, startY, curX, curY)
            love.graphics.setLineWidth(1)
        end
    end

    if (maxHpPurchased or noviceShieldState.isDisappearing) and noviceShieldState.unlockLineProgress > 0 then
        local lineColor = {1, 1, 1, 1}
        local nsData = upgrades.noviceshield
        local nsMaxed = nsData and nsData.maxed or false
        local nsCanAfford = nsData and maxHpPurchased and (originiteAmount >= nsData.cost)

        if nsMaxed then
            lineColor = {hexToRGBA('#6FAACC')}
        elseif nsCanAfford then
            lineColor = {hexToRGBA('#5FAF6F')}
        else
            lineColor = {hexToRGBA('#A84F5A')}
        end

        local startX, startY = pos.maxhp.x, pos.maxhp.y
        local endX, endY = pos.noviceshield.x, pos.noviceshield.y
        local progress = noviceShieldState.unlockLineProgress
        local curX = startX + (endX - startX) * progress
        local curY = startY + (endY - startY) * progress

        do
            local prevMode, prevAlpha = love.graphics.getBlendMode()
            love.graphics.setBlendMode("add", "alphamultiply")
            local bAlpha = 0.18
            local bExpand = 6
            local bLayers = 10
            local bSoft = 2.3
            for i = 1, bLayers do
                local t = (i - 0.5) / bLayers
                local pad = bExpand * (t ^ 1.05)
                local falloff = math.exp(-t * bSoft)
                local la = bAlpha * falloff * 0.7
                love.graphics.setColor(lineColor[1], lineColor[2], lineColor[3], la)
                love.graphics.setLineWidth(2 + pad * 1.2)
                love.graphics.line(startX, startY, curX, curY)
            end
            love.graphics.setBlendMode(prevMode or "alpha", prevAlpha or "alphamultiply")
        end

        love.graphics.setColor(lineColor[1], lineColor[2], lineColor[3], 1.0)
        love.graphics.setLineWidth(2)
        love.graphics.line(startX, startY, curX, curY)
        love.graphics.setLineWidth(1)
    end

    if (maxHpPurchased or startGoldState.isDisappearing) and startGoldState.unlockLineProgress > 0 then
        local lineColor = {1, 1, 1, 1}
        local sgData = upgrades.startgold
        local sgMaxed = sgData and sgData.maxed or false
        local sgCanAfford = sgData and maxHpPurchased and (originiteAmount >= sgData.cost)

        if sgMaxed then
            lineColor = {hexToRGBA('#6FAACC')}
        elseif sgCanAfford then
            lineColor = {hexToRGBA('#5FAF6F')}
        else
            lineColor = {hexToRGBA('#A84F5A')}
        end

        local startX, startY = pos.maxhp.x, pos.maxhp.y
        local endX, endY = pos.startgold.x, pos.startgold.y
        local progress = startGoldState.unlockLineProgress
        local curX = startX + (endX - startX) * progress
        local curY = startY + (endY - startY) * progress

        do
            local prevMode, prevAlpha = love.graphics.getBlendMode()
            love.graphics.setBlendMode("add", "alphamultiply")
            local bAlpha = 0.18
            local bExpand = 6
            local bLayers = 10
            local bSoft = 2.3
            for i = 1, bLayers do
                local t = (i - 0.5) / bLayers
                local pad = bExpand * (t ^ 1.05)
                local falloff = math.exp(-t * bSoft)
                local la = bAlpha * falloff * 0.7
                love.graphics.setColor(lineColor[1], lineColor[2], lineColor[3], la)
                love.graphics.setLineWidth(2 + pad * 1.2)
                love.graphics.line(startX, startY, curX, curY)
            end
            love.graphics.setBlendMode(prevMode or "alpha", prevAlpha or "alphamultiply")
        end

        love.graphics.setColor(lineColor[1], lineColor[2], lineColor[3], 1.0)
        love.graphics.setLineWidth(2)
        love.graphics.line(startX, startY, curX, curY)
        love.graphics.setLineWidth(1)
    end

    if (noviceShieldPurchased or comebackSpinState.isDisappearing) and comebackSpinState.unlockLineProgress > 0 then
        local lineColor = {1, 1, 1, 1}
        local cbData = upgrades.comebackspin
        local cbMaxed = cbData and cbData.maxed or false
        local cbCanAfford = cbData and noviceShieldPurchased and (originiteAmount >= cbData.cost)

        if cbMaxed then
            lineColor = {hexToRGBA('#6FAACC')}
        elseif cbCanAfford then
            lineColor = {hexToRGBA('#5FAF6F')}
        else
            lineColor = {hexToRGBA('#A84F5A')}
        end

        local startX, startY = pos.noviceshield.x, pos.noviceshield.y
        local endX, endY = pos.comebackspin.x, pos.comebackspin.y
        local progress = comebackSpinState.unlockLineProgress
        local curX = startX + (endX - startX) * progress
        local curY = startY + (endY - startY) * progress

        do
            local prevMode, prevAlpha = love.graphics.getBlendMode()
            love.graphics.setBlendMode("add", "alphamultiply")
            local bAlpha = 0.18
            local bExpand = 6
            local bLayers = 10
            local bSoft = 2.3
            for i = 1, bLayers do
                local t = (i - 0.5) / bLayers
                local pad = bExpand * (t ^ 1.05)
                local falloff = math.exp(-t * bSoft)
                local la = bAlpha * falloff * 0.7
                love.graphics.setColor(lineColor[1], lineColor[2], lineColor[3], la)
                love.graphics.setLineWidth(2 + pad * 1.2)
                love.graphics.line(startX, startY, curX, curY)
            end
            love.graphics.setBlendMode(prevMode or "alpha", prevAlpha or "alphamultiply")
        end

        love.graphics.setColor(lineColor[1], lineColor[2], lineColor[3], 1.0)
        love.graphics.setLineWidth(2)
        love.graphics.line(startX, startY, curX, curY)
        love.graphics.setLineWidth(1)
    end

    if (comebackSpinPurchased or gateHealState.isDisappearing) and gateHealState.unlockLineProgress > 0 then
        local lineColor = {1, 1, 1, 1}
        local ghData = upgrades.gateheal
        local ghMaxed = ghData and ghData.maxed or false
        local ghCanAfford = ghData and comebackSpinPurchased and (originiteAmount >= ghData.cost)

        if ghMaxed then
            lineColor = {hexToRGBA('#6FAACC')}
        elseif ghCanAfford then
            lineColor = {hexToRGBA('#5FAF6F')}
        else
            lineColor = {hexToRGBA('#A84F5A')}
        end

        local startX, startY = pos.comebackspin.x, pos.comebackspin.y
        local endX, endY = pos.gateheal.x, pos.gateheal.y
        local progress = gateHealState.unlockLineProgress
        local curX = startX + (endX - startX) * progress
        local curY = startY + (endY - startY) * progress

        do
            local prevMode, prevAlpha = love.graphics.getBlendMode()
            love.graphics.setBlendMode("add", "alphamultiply")
            local bAlpha = 0.18
            local bExpand = 6
            local bLayers = 10
            local bSoft = 2.3
            for i = 1, bLayers do
                local t = (i - 0.5) / bLayers
                local pad = bExpand * (t ^ 1.05)
                local falloff = math.exp(-t * bSoft)
                local la = bAlpha * falloff * 0.7
                love.graphics.setColor(lineColor[1], lineColor[2], lineColor[3], la)
                love.graphics.setLineWidth(2 + pad * 1.2)
                love.graphics.line(startX, startY, curX, curY)
            end
            love.graphics.setBlendMode(prevMode or "alpha", prevAlpha or "alphamultiply")
        end

        love.graphics.setColor(lineColor[1], lineColor[2], lineColor[3], 1.0)
        love.graphics.setLineWidth(2)
        love.graphics.line(startX, startY, curX, curY)
        love.graphics.setLineWidth(1)
    end

    if (startGoldPurchased or comebackGoldState.isDisappearing) and comebackGoldState.unlockLineProgress > 0 then
        local lineColor = {1, 1, 1, 1}
        local cgData = upgrades.comebackgold
        local cgMaxed = cgData and cgData.maxed or false
        local cgCanAfford = cgData and startGoldPurchased and (originiteAmount >= cgData.cost)

        if cgMaxed then
            lineColor = {hexToRGBA('#6FAACC')}
        elseif cgCanAfford then
            lineColor = {hexToRGBA('#5FAF6F')}
        else
            lineColor = {hexToRGBA('#A84F5A')}
        end

        local startX, startY = pos.startgold.x, pos.startgold.y
        local endX, endY = pos.comebackgold.x, pos.comebackgold.y
        local progress = comebackGoldState.unlockLineProgress
        local curX = startX + (endX - startX) * progress
        local curY = startY + (endY - startY) * progress

        do
            local prevMode, prevAlpha = love.graphics.getBlendMode()
            love.graphics.setBlendMode("add", "alphamultiply")
            local bAlpha = 0.18
            local bExpand = 6
            local bLayers = 10
            local bSoft = 2.3
            for i = 1, bLayers do
                local t = (i - 0.5) / bLayers
                local pad = bExpand * (t ^ 1.05)
                local falloff = math.exp(-t * bSoft)
                local la = bAlpha * falloff * 0.7
                love.graphics.setColor(lineColor[1], lineColor[2], lineColor[3], la)
                love.graphics.setLineWidth(2 + pad * 1.2)
                love.graphics.line(startX, startY, curX, curY)
            end
            love.graphics.setBlendMode(prevMode or "alpha", prevAlpha or "alphamultiply")
        end

        love.graphics.setColor(lineColor[1], lineColor[2], lineColor[3], 1.0)
        love.graphics.setLineWidth(2)
        love.graphics.line(startX, startY, curX, curY)
        love.graphics.setLineWidth(1)
    end

    if (comebackGoldPurchased or maxHp2State.isDisappearing) and maxHp2State.unlockLineProgress > 0 then
        local lineColor = {1, 1, 1, 1}
        local mh2Data = upgrades.maxhp2
        local mh2Maxed = mh2Data and mh2Data.maxed or false
        local mh2CanAfford = mh2Data and comebackGoldPurchased and (originiteAmount >= mh2Data.cost)

        if mh2Maxed then
            lineColor = {hexToRGBA('#6FAACC')}
        elseif mh2CanAfford then
            lineColor = {hexToRGBA('#5FAF6F')}
        else
            lineColor = {hexToRGBA('#A84F5A')}
        end

        local startX, startY = pos.comebackgold.x, pos.comebackgold.y
        local endX, endY = pos.maxhp2.x, pos.maxhp2.y
        local progress = maxHp2State.unlockLineProgress
        local curX = startX + (endX - startX) * progress
        local curY = startY + (endY - startY) * progress

        do
            local prevMode, prevAlpha = love.graphics.getBlendMode()
            love.graphics.setBlendMode("add", "alphamultiply")
            local bAlpha = 0.18
            local bExpand = 6
            local bLayers = 10
            local bSoft = 2.3
            for i = 1, bLayers do
                local t = (i - 0.5) / bLayers
                local pad = bExpand * (t ^ 1.05)
                local falloff = math.exp(-t * bSoft)
                local la = bAlpha * falloff * 0.7
                love.graphics.setColor(lineColor[1], lineColor[2], lineColor[3], la)
                love.graphics.setLineWidth(2 + pad * 1.2)
                love.graphics.line(startX, startY, curX, curY)
            end
            love.graphics.setBlendMode(prevMode or "alpha", prevAlpha or "alphamultiply")
        end

        love.graphics.setColor(lineColor[1], lineColor[2], lineColor[3], 1.0)
        love.graphics.setLineWidth(2)
        love.graphics.line(startX, startY, curX, curY)
        love.graphics.setLineWidth(1)
    end

    if (startGoldPurchased or startGold2State.isDisappearing) and startGold2State.unlockLineProgress > 0 then
        local lineColor = {1, 1, 1, 1}
        local sg2Data = upgrades.startgold2
        local sg2Maxed = sg2Data and sg2Data.maxed or false
        local sg2CanAfford = sg2Data and startGoldPurchased and (originiteAmount >= sg2Data.cost)

        if sg2Maxed then
            lineColor = {hexToRGBA('#6FAACC')}
        elseif sg2CanAfford then
            lineColor = {hexToRGBA('#5FAF6F')}
        else
            lineColor = {hexToRGBA('#A84F5A')}
        end

        local startX, startY = pos.startgold.x, pos.startgold.y
        local endX, endY = pos.startgold2.x, pos.startgold2.y
        local progress = startGold2State.unlockLineProgress
        local curX = startX + (endX - startX) * progress
        local curY = startY + (endY - startY) * progress

        do
            local prevMode, prevAlpha = love.graphics.getBlendMode()
            love.graphics.setBlendMode("add", "alphamultiply")
            local bAlpha = 0.18
            local bExpand = 6
            local bLayers = 10
            local bSoft = 2.3
            for i = 1, bLayers do
                local t = (i - 0.5) / bLayers
                local pad = bExpand * (t ^ 1.05)
                local falloff = math.exp(-t * bSoft)
                local la = bAlpha * falloff * 0.7
                love.graphics.setColor(lineColor[1], lineColor[2], lineColor[3], la)
                love.graphics.setLineWidth(2 + pad * 1.2)
                love.graphics.line(startX, startY, curX, curY)
            end
            love.graphics.setBlendMode(prevMode or "alpha", prevAlpha or "alphamultiply")
        end

        love.graphics.setColor(lineColor[1], lineColor[2], lineColor[3], 1.0)
        love.graphics.setLineWidth(2)
        love.graphics.line(startX, startY, curX, curY)
        love.graphics.setLineWidth(1)
    end

    local maxUnitState = getIconState('maxunit')
    if (slotoddsPurchased or maxUnitState.isDisappearing) and maxUnitState.unlockLineProgress > 0 then
        -- Determine Line Color
        local lineColor = {1, 1, 1, 1}
        local muData = upgrades.maxunit
        local muMaxed = muData.maxed or false
        local muCanAfford = originiteAmount >= muData.cost

        if muMaxed then
            -- Both maxed (since slotoddsPurchased is true)
            lineColor = {hexToRGBA('#6FAACC')}
        elseif muCanAfford then
            -- Maxunit is affordable
            lineColor = {hexToRGBA('#5FAF6F')}
        else
            -- Maxunit is not affordable
            lineColor = {hexToRGBA('#A84F5A')}
        end

        local startX, startY = pos.slotodds.x, pos.slotodds.y
        local endX, endY = pos.maxunit.x, pos.maxunit.y

        local progress = maxUnitState.unlockLineProgress
        local curX = startX + (endX - startX) * progress
        local curY = startY + (endY - startY) * progress

        -- Bloom/Glow line (similar to in-game promotion bar)
        do
            local prevMode, prevAlpha = love.graphics.getBlendMode()
            love.graphics.setBlendMode("add", "alphamultiply")
            local bAlpha = 0.18
            local bAmp = 0.0
            local bHz = 0.0
            local bExpand = 6
            local bLayers = 10
            local bSoft = 2.3
            local wave = 1.0
            local a = (bAlpha + bAmp * wave)
            for i = 1, bLayers do
                local t = (i - 0.5) / bLayers
                local pad = bExpand * (t ^ 1.05)
                local falloff = math.exp(-t * bSoft)
                local la = a * falloff * 0.7
                love.graphics.setColor(lineColor[1], lineColor[2], lineColor[3], la)
                love.graphics.setLineWidth(2 + pad * 1.2)
                love.graphics.line(startX, startY, curX, curY)
            end
            love.graphics.setBlendMode(prevMode or "alpha", prevAlpha or "alphamultiply")
        end

        -- Simple Static Line (Clear visibility)
        love.graphics.setColor(lineColor[1], lineColor[2], lineColor[3], 1.0) -- Full alpha
        love.graphics.setLineWidth(2)
        love.graphics.line(startX, startY, curX, curY)
        love.graphics.setLineWidth(1)
    end

    if (maxUnitPurchased or maxUnit2State.isDisappearing) and maxUnit2State.unlockLineProgress > 0 then
        local lineColor = {1, 1, 1, 1}
        local mu2Data = upgrades.maxunit2
        local mu2Maxed = mu2Data and mu2Data.maxed or false
        local mu2CanAfford = mu2Data and maxUnitPurchased and (originiteAmount >= mu2Data.cost)

        if mu2Maxed then
            lineColor = {hexToRGBA('#6FAACC')}
        elseif mu2CanAfford then
            lineColor = {hexToRGBA('#5FAF6F')}
        else
            lineColor = {hexToRGBA('#A84F5A')}
        end

        local startX, startY = pos.maxunit.x, pos.maxunit.y
        local endX, endY = pos.maxunit2.x, pos.maxunit2.y
        local progress = maxUnit2State.unlockLineProgress
        local curX = startX + (endX - startX) * progress
        local curY = startY + (endY - startY) * progress

        do
            local prevMode, prevAlpha = love.graphics.getBlendMode()
            love.graphics.setBlendMode("add", "alphamultiply")
            local bAlpha = 0.18
            local bExpand = 6
            local bLayers = 10
            local bSoft = 2.3
            for i = 1, bLayers do
                local t = (i - 0.5) / bLayers
                local pad = bExpand * (t ^ 1.05)
                local falloff = math.exp(-t * bSoft)
                local la = bAlpha * falloff * 0.7
                love.graphics.setColor(lineColor[1], lineColor[2], lineColor[3], la)
                love.graphics.setLineWidth(2 + pad * 1.2)
                love.graphics.line(startX, startY, curX, curY)
            end
            love.graphics.setBlendMode(prevMode or "alpha", prevAlpha or "alphamultiply")
        end

        love.graphics.setColor(lineColor[1], lineColor[2], lineColor[3], 1.0)
        love.graphics.setLineWidth(2)
        love.graphics.line(startX, startY, curX, curY)
        love.graphics.setLineWidth(1)
    end

    if (maxUnit2Purchased or maxUnit3State.isDisappearing) and maxUnit3State.unlockLineProgress > 0 then
        local lineColor = {1, 1, 1, 1}
        local mu3Data = upgrades.maxunit3
        local mu3Maxed = mu3Data and mu3Data.maxed or false
        local mu3CanAfford = mu3Data and maxUnit2Purchased and (originiteAmount >= mu3Data.cost)

        if mu3Maxed then
            lineColor = {hexToRGBA('#6FAACC')}
        elseif mu3CanAfford then
            lineColor = {hexToRGBA('#5FAF6F')}
        else
            lineColor = {hexToRGBA('#A84F5A')}
        end

        local startX, startY = pos.maxunit2.x, pos.maxunit2.y
        local endX, endY = pos.maxunit3.x, pos.maxunit3.y
        local progress = maxUnit3State.unlockLineProgress
        local curX = startX + (endX - startX) * progress
        local curY = startY + (endY - startY) * progress

        do
            local prevMode, prevAlpha = love.graphics.getBlendMode()
            love.graphics.setBlendMode("add", "alphamultiply")
            local bAlpha = 0.18
            local bExpand = 6
            local bLayers = 10
            local bSoft = 2.3
            for i = 1, bLayers do
                local t = (i - 0.5) / bLayers
                local pad = bExpand * (t ^ 1.05)
                local falloff = math.exp(-t * bSoft)
                local la = bAlpha * falloff * 0.7
                love.graphics.setColor(lineColor[1], lineColor[2], lineColor[3], la)
                love.graphics.setLineWidth(2 + pad * 1.2)
                love.graphics.line(startX, startY, curX, curY)
            end
            love.graphics.setBlendMode(prevMode or "alpha", prevAlpha or "alphamultiply")
        end

        love.graphics.setColor(lineColor[1], lineColor[2], lineColor[3], 1.0)
        love.graphics.setLineWidth(2)
        love.graphics.line(startX, startY, curX, curY)
        love.graphics.setLineWidth(1)
    end

    local slotNudgeState = getIconState('slotnudge')
    if (maxUnitPurchased or slotNudgeState.isDisappearing) and slotNudgeState.unlockLineProgress > 0 then
        local lineColor = {1, 1, 1, 1}
        local snData = upgrades.slotnudge
        local snMaxed = snData and snData.maxed or false
        local snCanAfford = snData and maxUnitPurchased and (originiteAmount >= snData.cost)

        if snMaxed then
            lineColor = {hexToRGBA('#6FAACC')}
        elseif snCanAfford then
            lineColor = {hexToRGBA('#5FAF6F')}
        else
            lineColor = {hexToRGBA('#A84F5A')}
        end

        local startX, startY = pos.maxunit.x, pos.maxunit.y
        local endX, endY = pos.slotnudge.x, pos.slotnudge.y

        local progress = slotNudgeState.unlockLineProgress
        local curX = startX + (endX - startX) * progress
        local curY = startY + (endY - startY) * progress

        -- Bloom/Glow line (similar to in-game promotion bar)
        do
            local prevMode, prevAlpha = love.graphics.getBlendMode()
            love.graphics.setBlendMode("add", "alphamultiply")
            local bAlpha = 0.18
            local bAmp = 0.0
            local bHz = 0.0
            local bExpand = 6
            local bLayers = 10
            local bSoft = 2.3
            local wave = 1.0
            local a = (bAlpha + bAmp * wave)
            for i = 1, bLayers do
                local t = (i - 0.5) / bLayers
                local pad = bExpand * (t ^ 1.05)
                local falloff = math.exp(-t * bSoft)
                local la = a * falloff * 0.7
                love.graphics.setColor(lineColor[1], lineColor[2], lineColor[3], la)
                love.graphics.setLineWidth(2 + pad * 1.2)
                love.graphics.line(startX, startY, curX, curY)
            end
            love.graphics.setBlendMode(prevMode or "alpha", prevAlpha or "alphamultiply")
        end

        -- Simple Static Line (Clear visibility)
        love.graphics.setColor(lineColor[1], lineColor[2], lineColor[3], 1.0)
        love.graphics.setLineWidth(2)
        love.graphics.line(startX, startY, curX, curY)
        love.graphics.setLineWidth(1)
    end

    if (maxUnitPurchased or prepTimeState.isDisappearing) and prepTimeState.unlockLineProgress > 0 then
        local lineColor = {1, 1, 1, 1}
        local ptData = upgrades.preptime
        local ptMaxed = ptData and ptData.maxed or false
        local ptCanAfford = ptData and maxUnitPurchased and (originiteAmount >= ptData.cost)

        if ptMaxed then
            lineColor = {hexToRGBA('#6FAACC')}
        elseif ptCanAfford then
            lineColor = {hexToRGBA('#5FAF6F')}
        else
            lineColor = {hexToRGBA('#A84F5A')}
        end

        local startX, startY = pos.maxunit.x, pos.maxunit.y
        local endX, endY = pos.preptime.x, pos.preptime.y

        local progress = prepTimeState.unlockLineProgress
        local curX = startX + (endX - startX) * progress
        local curY = startY + (endY - startY) * progress

        do
            local prevMode, prevAlpha = love.graphics.getBlendMode()
            love.graphics.setBlendMode("add", "alphamultiply")
            local bAlpha = 0.18
            local bExpand = 6
            local bLayers = 10
            local bSoft = 2.3
            for i = 1, bLayers do
                local t = (i - 0.5) / bLayers
                local pad = bExpand * (t ^ 1.05)
                local falloff = math.exp(-t * bSoft)
                local la = bAlpha * falloff * 0.7
                love.graphics.setColor(lineColor[1], lineColor[2], lineColor[3], la)
                love.graphics.setLineWidth(2 + pad * 1.2)
                love.graphics.line(startX, startY, curX, curY)
            end
            love.graphics.setBlendMode(prevMode or "alpha", prevAlpha or "alphamultiply")
        end

        love.graphics.setColor(lineColor[1], lineColor[2], lineColor[3], 1.0)
        love.graphics.setLineWidth(2)
        love.graphics.line(startX, startY, curX, curY)
        love.graphics.setLineWidth(1)
    end

    if (prepTimePurchased or interestState.isDisappearing) and interestState.unlockLineProgress > 0 then
        local lineColor = {1, 1, 1, 1}
        local inData = upgrades.interest
        local inMaxed = inData and inData.maxed or false
        local inCanAfford = inData and prepTimePurchased and (originiteAmount >= inData.cost)

        if inMaxed then
            lineColor = {hexToRGBA('#6FAACC')}
        elseif inCanAfford then
            lineColor = {hexToRGBA('#5FAF6F')}
        else
            lineColor = {hexToRGBA('#A84F5A')}
        end

        local startX, startY = pos.preptime.x, pos.preptime.y
        local endX, endY = pos.interest.x, pos.interest.y

        local progress = interestState.unlockLineProgress
        local curX = startX + (endX - startX) * progress
        local curY = startY + (endY - startY) * progress

        do
            local prevMode, prevAlpha = love.graphics.getBlendMode()
            love.graphics.setBlendMode("add", "alphamultiply")
            local bAlpha = 0.18
            local bExpand = 6
            local bLayers = 10
            local bSoft = 2.3
            for i = 1, bLayers do
                local t = (i - 0.5) / bLayers
                local pad = bExpand * (t ^ 1.05)
                local falloff = math.exp(-t * bSoft)
                local la = bAlpha * falloff * 0.7
                love.graphics.setColor(lineColor[1], lineColor[2], lineColor[3], la)
                love.graphics.setLineWidth(2 + pad * 1.2)
                love.graphics.line(startX, startY, curX, curY)
            end
            love.graphics.setBlendMode(prevMode or "alpha", prevAlpha or "alphamultiply")
        end

        love.graphics.setColor(lineColor[1], lineColor[2], lineColor[3], 1.0)
        love.graphics.setLineWidth(2)
        love.graphics.line(startX, startY, curX, curY)
        love.graphics.setLineWidth(1)
    end

    if (prepTimePurchased or prepTime2State.isDisappearing) and prepTime2State.unlockLineProgress > 0 then
        local lineColor = {1, 1, 1, 1}
        local pt2Data = upgrades.preptime2
        local pt2Maxed = pt2Data and pt2Data.maxed or false
        local pt2CanAfford = pt2Data and prepTimePurchased and (originiteAmount >= pt2Data.cost)

        if pt2Maxed then
            lineColor = {hexToRGBA('#6FAACC')}
        elseif pt2CanAfford then
            lineColor = {hexToRGBA('#5FAF6F')}
        else
            lineColor = {hexToRGBA('#A84F5A')}
        end

        local startX, startY = pos.preptime.x, pos.preptime.y
        local endX, endY = pos.preptime2.x, pos.preptime2.y
        local progress = prepTime2State.unlockLineProgress
        local curX = startX + (endX - startX) * progress
        local curY = startY + (endY - startY) * progress

        do
            local prevMode, prevAlpha = love.graphics.getBlendMode()
            love.graphics.setBlendMode("add", "alphamultiply")
            local bAlpha = 0.18
            local bExpand = 6
            local bLayers = 10
            local bSoft = 2.3
            for i = 1, bLayers do
                local t = (i - 0.5) / bLayers
                local pad = bExpand * (t ^ 1.05)
                local falloff = math.exp(-t * bSoft)
                local la = bAlpha * falloff * 0.7
                love.graphics.setColor(lineColor[1], lineColor[2], lineColor[3], la)
                love.graphics.setLineWidth(2 + pad * 1.2)
                love.graphics.line(startX, startY, curX, curY)
            end
            love.graphics.setBlendMode(prevMode or "alpha", prevAlpha or "alphamultiply")
        end

        love.graphics.setColor(lineColor[1], lineColor[2], lineColor[3], 1.0)
        love.graphics.setLineWidth(2)
        love.graphics.line(startX, startY, curX, curY)
        love.graphics.setLineWidth(1)
    end

    if (prepTime2Purchased or prepTimerDisabledState.isDisappearing) and prepTimerDisabledState.unlockLineProgress > 0 then
        local lineColor = {1, 1, 1, 1}
        local ptdData = upgrades.preptimerdisabled
        local ptdMaxed = ptdData and ptdData.maxed or false
        local ptdCanAfford = ptdData and prepTime2Purchased and (originiteAmount >= ptdData.cost)

        if ptdMaxed then
            lineColor = {hexToRGBA('#6FAACC')}
        elseif ptdCanAfford then
            lineColor = {hexToRGBA('#5FAF6F')}
        else
            lineColor = {hexToRGBA('#A84F5A')}
        end

        local startX, startY = pos.preptime2.x, pos.preptime2.y
        local endX, endY = pos.preptimerdisabled.x, pos.preptimerdisabled.y
        local progress = prepTimerDisabledState.unlockLineProgress
        local curX = startX + (endX - startX) * progress
        local curY = startY + (endY - startY) * progress

        do
            local prevMode, prevAlpha = love.graphics.getBlendMode()
            love.graphics.setBlendMode("add", "alphamultiply")
            local bAlpha = 0.18
            local bExpand = 6
            local bLayers = 10
            local bSoft = 2.3
            for i = 1, bLayers do
                local t = (i - 0.5) / bLayers
                local pad = bExpand * (t ^ 1.05)
                local falloff = math.exp(-t * bSoft)
                local la = bAlpha * falloff * 0.7
                love.graphics.setColor(lineColor[1], lineColor[2], lineColor[3], la)
                love.graphics.setLineWidth(2 + pad * 1.2)
                love.graphics.line(startX, startY, curX, curY)
            end
            love.graphics.setBlendMode(prevMode or "alpha", prevAlpha or "alphamultiply")
        end

        love.graphics.setColor(lineColor[1], lineColor[2], lineColor[3], 1.0)
        love.graphics.setLineWidth(2)
        love.graphics.line(startX, startY, curX, curY)
        love.graphics.setLineWidth(1)
    end

    local slotAdvancedState = getIconState('slotadvanced')
    local slotAdvancedUnlocked = slotoddsPurchased
    if (slotAdvancedUnlocked or slotAdvancedState.isDisappearing) and slotAdvancedState.unlockLineProgress > 0 then
        local lineColor = {1, 1, 1, 1}
        local saData = upgrades.slotadvanced
        local saMaxed = saData and saData.maxed or false
        local saCanAfford = saData and meetsPurchaseRequirement('slotadvanced') and (originiteAmount >= saData.cost)

        if saMaxed then
            lineColor = {hexToRGBA('#6FAACC')}
        elseif saCanAfford then
            lineColor = {hexToRGBA('#5FAF6F')}
        else
            lineColor = {hexToRGBA('#A84F5A')}
        end

        local startX, startY = pos.slotodds.x, pos.slotodds.y
        local endX, endY = pos.slotadvanced.x, pos.slotadvanced.y

        local progress = slotAdvancedState.unlockLineProgress
        local curX = startX + (endX - startX) * progress
        local curY = startY + (endY - startY) * progress

        do
            local prevMode, prevAlpha = love.graphics.getBlendMode()
            love.graphics.setBlendMode("add", "alphamultiply")
            local bAlpha = 0.18
            local bExpand = 6
            local bLayers = 10
            local bSoft = 2.3
            for i = 1, bLayers do
                local t = (i - 0.5) / bLayers
                local pad = bExpand * (t ^ 1.05)
                local falloff = math.exp(-t * bSoft)
                local la = bAlpha * falloff * 0.7
                love.graphics.setColor(lineColor[1], lineColor[2], lineColor[3], la)
                love.graphics.setLineWidth(2 + pad * 1.2)
                love.graphics.line(startX, startY, curX, curY)
            end
            love.graphics.setBlendMode(prevMode or "alpha", prevAlpha or "alphamultiply")
        end

        love.graphics.setColor(lineColor[1], lineColor[2], lineColor[3], 1.0)
        love.graphics.setLineWidth(2)
        love.graphics.line(startX, startY, curX, curY)
        love.graphics.setLineWidth(1)
    end

    if (slotAdvancedPurchased or coreRerollState.isDisappearing) and coreRerollState.unlockLineProgress > 0 then
        local lineColor = {1, 1, 1, 1}
        local crData = upgrades.corereroll
        local crMaxed = crData and crData.maxed or false
        local crCanAfford = crData and slotAdvancedPurchased and (originiteAmount >= crData.cost)

        if crMaxed then
            lineColor = {hexToRGBA('#6FAACC')}
        elseif crCanAfford then
            lineColor = {hexToRGBA('#5FAF6F')}
        else
            lineColor = {hexToRGBA('#A84F5A')}
        end

        local startX, startY = pos.slotadvanced.x, pos.slotadvanced.y
        local endX, endY = pos.corereroll.x, pos.corereroll.y
        local progress = coreRerollState.unlockLineProgress
        local curX = startX + (endX - startX) * progress
        local curY = startY + (endY - startY) * progress

        do
            local prevMode, prevAlpha = love.graphics.getBlendMode()
            love.graphics.setBlendMode("add", "alphamultiply")
            local bAlpha = 0.18
            local bExpand = 6
            local bLayers = 10
            local bSoft = 2.3
            for i = 1, bLayers do
                local t = (i - 0.5) / bLayers
                local pad = bExpand * (t ^ 1.05)
                local falloff = math.exp(-t * bSoft)
                local la = bAlpha * falloff * 0.7
                love.graphics.setColor(lineColor[1], lineColor[2], lineColor[3], la)
                love.graphics.setLineWidth(2 + pad * 1.2)
                love.graphics.line(startX, startY, curX, curY)
            end
            love.graphics.setBlendMode(prevMode or "alpha", prevAlpha or "alphamultiply")
        end

        love.graphics.setColor(lineColor[1], lineColor[2], lineColor[3], 1.0)
        love.graphics.setLineWidth(2)
        love.graphics.line(startX, startY, curX, curY)
        love.graphics.setLineWidth(1)
    end

    if (coreRerollPurchased or firstCoreSpinState.isDisappearing) and firstCoreSpinState.unlockLineProgress > 0 then
        local lineColor = {1, 1, 1, 1}
        local fcsData = upgrades.firstcorespin
        local fcsMaxed = fcsData and fcsData.maxed or false
        local fcsCanAfford = fcsData and coreRerollPurchased and (originiteAmount >= fcsData.cost)

        if fcsMaxed then
            lineColor = {hexToRGBA('#6FAACC')}
        elseif fcsCanAfford then
            lineColor = {hexToRGBA('#5FAF6F')}
        else
            lineColor = {hexToRGBA('#A84F5A')}
        end

        local startX, startY = pos.corereroll.x, pos.corereroll.y
        local endX, endY = pos.firstcorespin.x, pos.firstcorespin.y
        local progress = firstCoreSpinState.unlockLineProgress
        local curX = startX + (endX - startX) * progress
        local curY = startY + (endY - startY) * progress

        do
            local prevMode, prevAlpha = love.graphics.getBlendMode()
            love.graphics.setBlendMode("add", "alphamultiply")
            local bAlpha = 0.18
            local bExpand = 6
            local bLayers = 10
            local bSoft = 2.3
            for i = 1, bLayers do
                local t = (i - 0.5) / bLayers
                local pad = bExpand * (t ^ 1.05)
                local falloff = math.exp(-t * bSoft)
                local la = bAlpha * falloff * 0.7
                love.graphics.setColor(lineColor[1], lineColor[2], lineColor[3], la)
                love.graphics.setLineWidth(2 + pad * 1.2)
                love.graphics.line(startX, startY, curX, curY)
            end
            love.graphics.setBlendMode(prevMode or "alpha", prevAlpha or "alphamultiply")
        end

        love.graphics.setColor(lineColor[1], lineColor[2], lineColor[3], 1.0)
        love.graphics.setLineWidth(2)
        love.graphics.line(startX, startY, curX, curY)
        love.graphics.setLineWidth(1)
    end

    if (firstCoreSpinPurchased or firstCoreUncommonState.isDisappearing) and firstCoreUncommonState.unlockLineProgress > 0 then
        local lineColor = {1, 1, 1, 1}
        local fcuData = upgrades.firstcoreuncommon
        local fcuMaxed = fcuData and fcuData.maxed or false
        local fcuCanAfford = fcuData and firstCoreSpinPurchased and (originiteAmount >= fcuData.cost)

        if fcuMaxed then
            lineColor = {hexToRGBA('#6FAACC')}
        elseif fcuCanAfford then
            lineColor = {hexToRGBA('#5FAF6F')}
        else
            lineColor = {hexToRGBA('#A84F5A')}
        end

        local startX, startY = pos.firstcorespin.x, pos.firstcorespin.y
        local endX, endY = pos.firstcoreuncommon.x, pos.firstcoreuncommon.y
        local progress = firstCoreUncommonState.unlockLineProgress
        local curX = startX + (endX - startX) * progress
        local curY = startY + (endY - startY) * progress

        do
            local prevMode, prevAlpha = love.graphics.getBlendMode()
            love.graphics.setBlendMode("add", "alphamultiply")
            local bAlpha = 0.18
            local bExpand = 6
            local bLayers = 10
            local bSoft = 2.3
            for i = 1, bLayers do
                local t = (i - 0.5) / bLayers
                local pad = bExpand * (t ^ 1.05)
                local falloff = math.exp(-t * bSoft)
                local la = bAlpha * falloff * 0.7
                love.graphics.setColor(lineColor[1], lineColor[2], lineColor[3], la)
                love.graphics.setLineWidth(2 + pad * 1.2)
                love.graphics.line(startX, startY, curX, curY)
            end
            love.graphics.setBlendMode(prevMode or "alpha", prevAlpha or "alphamultiply")
        end

        love.graphics.setColor(lineColor[1], lineColor[2], lineColor[3], 1.0)
        love.graphics.setLineWidth(2)
        love.graphics.line(startX, startY, curX, curY)
        love.graphics.setLineWidth(1)
    end

    if (slotAdvancedPurchased or shopRerollState.isDisappearing) and shopRerollState.unlockLineProgress > 0 then
        local lineColor = {1, 1, 1, 1}
        local srData = upgrades.shopreroll
        local srMaxed = srData and srData.maxed or false
        local srCanAfford = srData and slotAdvancedPurchased and (originiteAmount >= srData.cost)

        if srMaxed then
            lineColor = {hexToRGBA('#6FAACC')}
        elseif srCanAfford then
            lineColor = {hexToRGBA('#5FAF6F')}
        else
            lineColor = {hexToRGBA('#A84F5A')}
        end

        local startX, startY = pos.slotadvanced.x, pos.slotadvanced.y
        local endX, endY = pos.shopreroll.x, pos.shopreroll.y
        local progress = shopRerollState.unlockLineProgress
        local curX = startX + (endX - startX) * progress
        local curY = startY + (endY - startY) * progress

        do
            local prevMode, prevAlpha = love.graphics.getBlendMode()
            love.graphics.setBlendMode("add", "alphamultiply")
            local bAlpha = 0.18
            local bExpand = 6
            local bLayers = 10
            local bSoft = 2.3
            for i = 1, bLayers do
                local t = (i - 0.5) / bLayers
                local pad = bExpand * (t ^ 1.05)
                local falloff = math.exp(-t * bSoft)
                local la = bAlpha * falloff * 0.7
                love.graphics.setColor(lineColor[1], lineColor[2], lineColor[3], la)
                love.graphics.setLineWidth(2 + pad * 1.2)
                love.graphics.line(startX, startY, curX, curY)
            end
            love.graphics.setBlendMode(prevMode or "alpha", prevAlpha or "alphamultiply")
        end

        love.graphics.setColor(lineColor[1], lineColor[2], lineColor[3], 1.0)
        love.graphics.setLineWidth(2)
        love.graphics.line(startX, startY, curX, curY)
        love.graphics.setLineWidth(1)
    end

    if (shopRerollPurchased or shopPinState.isDisappearing) and shopPinState.unlockLineProgress > 0 then
        local lineColor = {1, 1, 1, 1}
        local spData = upgrades.shoppin
        local spMaxed = spData and spData.maxed or false
        local spCanAfford = spData and shopRerollPurchased and meetsPurchaseRequirement('shoppin')
            and (originiteAmount >= spData.cost)

        if spMaxed then
            lineColor = {hexToRGBA('#6FAACC')}
        elseif spCanAfford then
            lineColor = {hexToRGBA('#5FAF6F')}
        else
            lineColor = {hexToRGBA('#A84F5A')}
        end

        local startX, startY = pos.shopreroll.x, pos.shopreroll.y
        local endX, endY = pos.shoppin.x, pos.shoppin.y
        local progress = shopPinState.unlockLineProgress
        local curX = startX + (endX - startX) * progress
        local curY = startY + (endY - startY) * progress

        do
            local prevMode, prevAlpha = love.graphics.getBlendMode()
            love.graphics.setBlendMode("add", "alphamultiply")
            local bAlpha = 0.18
            local bExpand = 6
            local bLayers = 10
            local bSoft = 2.3
            for i = 1, bLayers do
                local t = (i - 0.5) / bLayers
                local pad = bExpand * (t ^ 1.05)
                local falloff = math.exp(-t * bSoft)
                local la = bAlpha * falloff * 0.7
                love.graphics.setColor(lineColor[1], lineColor[2], lineColor[3], la)
                love.graphics.setLineWidth(2 + pad * 1.2)
                love.graphics.line(startX, startY, curX, curY)
            end
            love.graphics.setBlendMode(prevMode or "alpha", prevAlpha or "alphamultiply")
        end

        love.graphics.setColor(lineColor[1], lineColor[2], lineColor[3], 1.0)
        love.graphics.setLineWidth(2)
        love.graphics.line(startX, startY, curX, curY)
        love.graphics.setLineWidth(1)
    end

    if (shopRerollPurchased or itemResearchState.isDisappearing) and itemResearchState.unlockLineProgress > 0 then
        local lineColor = {1, 1, 1, 1}
        local iresData = upgrades.itemresearch
        local iresMaxed = iresData and iresData.maxed or false
        local iresCanAfford = iresData and shopRerollPurchased and meetsPurchaseRequirement('itemresearch')
            and (originiteAmount >= iresData.cost)

        if iresMaxed then
            lineColor = {hexToRGBA('#6FAACC')}
        elseif iresCanAfford then
            lineColor = {hexToRGBA('#5FAF6F')}
        else
            lineColor = {hexToRGBA('#A84F5A')}
        end

        local startX, startY = pos.shopreroll.x, pos.shopreroll.y
        local endX, endY = pos.itemresearch.x, pos.itemresearch.y
        local progress = itemResearchState.unlockLineProgress
        local curX = startX + (endX - startX) * progress
        local curY = startY + (endY - startY) * progress

        do
            local prevMode, prevAlpha = love.graphics.getBlendMode()
            love.graphics.setBlendMode("add", "alphamultiply")
            local bAlpha = 0.18
            local bExpand = 6
            local bLayers = 10
            local bSoft = 2.3
            for i = 1, bLayers do
                local t = (i - 0.5) / bLayers
                local pad = bExpand * (t ^ 1.05)
                local falloff = math.exp(-t * bSoft)
                local la = bAlpha * falloff * 0.7
                love.graphics.setColor(lineColor[1], lineColor[2], lineColor[3], la)
                love.graphics.setLineWidth(2 + pad * 1.2)
                love.graphics.line(startX, startY, curX, curY)
            end
            love.graphics.setBlendMode(prevMode or "alpha", prevAlpha or "alphamultiply")
        end

        love.graphics.setColor(lineColor[1], lineColor[2], lineColor[3], 1.0)
        love.graphics.setLineWidth(2)
        love.graphics.line(startX, startY, curX, curY)
        love.graphics.setLineWidth(1)
    end

    if (shopRerollPurchased or itemInventoryState.isDisappearing) and itemInventoryState.unlockLineProgress > 0 then
        local lineColor = {1, 1, 1, 1}
        local iiData = upgrades.iteminventory
        local iiMaxed = iiData and iiData.maxed or false
        local iiCanAfford = iiData and shopRerollPurchased and (originiteAmount >= iiData.cost)

        if iiMaxed then
            lineColor = {hexToRGBA('#6FAACC')}
        elseif iiCanAfford then
            lineColor = {hexToRGBA('#5FAF6F')}
        else
            lineColor = {hexToRGBA('#A84F5A')}
        end

        local startX, startY = pos.shopreroll.x, pos.shopreroll.y
        local endX, endY = pos.iteminventory.x, pos.iteminventory.y
        local progress = itemInventoryState.unlockLineProgress
        local curX = startX + (endX - startX) * progress
        local curY = startY + (endY - startY) * progress

        do
            local prevMode, prevAlpha = love.graphics.getBlendMode()
            love.graphics.setBlendMode("add", "alphamultiply")
            local bAlpha = 0.18
            local bExpand = 6
            local bLayers = 10
            local bSoft = 2.3
            for i = 1, bLayers do
                local t = (i - 0.5) / bLayers
                local pad = bExpand * (t ^ 1.05)
                local falloff = math.exp(-t * bSoft)
                local la = bAlpha * falloff * 0.7
                love.graphics.setColor(lineColor[1], lineColor[2], lineColor[3], la)
                love.graphics.setLineWidth(2 + pad * 1.2)
                love.graphics.line(startX, startY, curX, curY)
            end
            love.graphics.setBlendMode(prevMode or "alpha", prevAlpha or "alphamultiply")
        end

        love.graphics.setColor(lineColor[1], lineColor[2], lineColor[3], 1.0)
        love.graphics.setLineWidth(2)
        love.graphics.line(startX, startY, curX, curY)
        love.graphics.setLineWidth(1)
    end

    if (itemInventoryPurchased or itemRefundState.isDisappearing) and itemRefundState.unlockLineProgress > 0 then
        local lineColor = {1, 1, 1, 1}
        local irData = upgrades.itemrefund
        local irMaxed = irData and irData.maxed or false
        local irCanAfford = irData and itemInventoryPurchased and (originiteAmount >= irData.cost)

        if irMaxed then
            lineColor = {hexToRGBA('#6FAACC')}
        elseif irCanAfford then
            lineColor = {hexToRGBA('#5FAF6F')}
        else
            lineColor = {hexToRGBA('#A84F5A')}
        end

        local startX, startY = pos.iteminventory.x, pos.iteminventory.y
        local endX, endY = pos.itemrefund.x, pos.itemrefund.y
        local progress = itemRefundState.unlockLineProgress
        local curX = startX + (endX - startX) * progress
        local curY = startY + (endY - startY) * progress

        do
            local prevMode, prevAlpha = love.graphics.getBlendMode()
            love.graphics.setBlendMode("add", "alphamultiply")
            local bAlpha = 0.18
            local bExpand = 6
            local bLayers = 10
            local bSoft = 2.3
            for i = 1, bLayers do
                local t = (i - 0.5) / bLayers
                local pad = bExpand * (t ^ 1.05)
                local falloff = math.exp(-t * bSoft)
                local la = bAlpha * falloff * 0.7
                love.graphics.setColor(lineColor[1], lineColor[2], lineColor[3], la)
                love.graphics.setLineWidth(2 + pad * 1.2)
                love.graphics.line(startX, startY, curX, curY)
            end
            love.graphics.setBlendMode(prevMode or "alpha", prevAlpha or "alphamultiply")
        end

        love.graphics.setColor(lineColor[1], lineColor[2], lineColor[3], 1.0)
        love.graphics.setLineWidth(2)
        love.graphics.line(startX, startY, curX, curY)
        love.graphics.setLineWidth(1)
    end

    if (itemInventoryPurchased or itemInventory2State.isDisappearing) and itemInventory2State.unlockLineProgress > 0 then
        local lineColor = {1, 1, 1, 1}
        local ii2Data = upgrades.iteminventory2
        local ii2Maxed = ii2Data and ii2Data.maxed or false
        local ii2CanAfford = ii2Data and itemInventoryPurchased and (originiteAmount >= ii2Data.cost)

        if ii2Maxed then
            lineColor = {hexToRGBA('#6FAACC')}
        elseif ii2CanAfford then
            lineColor = {hexToRGBA('#5FAF6F')}
        else
            lineColor = {hexToRGBA('#A84F5A')}
        end

        local startX, startY = pos.iteminventory.x, pos.iteminventory.y
        local endX, endY = pos.iteminventory2.x, pos.iteminventory2.y
        local progress = itemInventory2State.unlockLineProgress
        local curX = startX + (endX - startX) * progress
        local curY = startY + (endY - startY) * progress

        do
            local prevMode, prevAlpha = love.graphics.getBlendMode()
            love.graphics.setBlendMode("add", "alphamultiply")
            local bAlpha = 0.18
            local bExpand = 6
            local bLayers = 10
            local bSoft = 2.3
            for i = 1, bLayers do
                local t = (i - 0.5) / bLayers
                local pad = bExpand * (t ^ 1.05)
                local falloff = math.exp(-t * bSoft)
                local la = bAlpha * falloff * 0.7
                love.graphics.setColor(lineColor[1], lineColor[2], lineColor[3], la)
                love.graphics.setLineWidth(2 + pad * 1.2)
                love.graphics.line(startX, startY, curX, curY)
            end
            love.graphics.setBlendMode(prevMode or "alpha", prevAlpha or "alphamultiply")
        end

        love.graphics.setColor(lineColor[1], lineColor[2], lineColor[3], 1.0)
        love.graphics.setLineWidth(2)
        love.graphics.line(startX, startY, curX, curY)
        love.graphics.setLineWidth(1)
    end

    if (slotAdvancedPurchased or slotAdvanced2State.isDisappearing) and slotAdvanced2State.unlockLineProgress > 0 then
        local lineColor = {1, 1, 1, 1}
        local sa2Data = upgrades.slotadvanced2
        local sa2Maxed = sa2Data and sa2Data.maxed or false
        local sa2CanAfford = sa2Data and slotAdvancedPurchased and (originiteAmount >= sa2Data.cost)

        if sa2Maxed then
            lineColor = {hexToRGBA('#6FAACC')}
        elseif sa2CanAfford then
            lineColor = {hexToRGBA('#5FAF6F')}
        else
            lineColor = {hexToRGBA('#A84F5A')}
        end

        local startX, startY = pos.slotadvanced.x, pos.slotadvanced.y
        local endX, endY = pos.slotadvanced2.x, pos.slotadvanced2.y
        local progress = slotAdvanced2State.unlockLineProgress
        local curX = startX + (endX - startX) * progress
        local curY = startY + (endY - startY) * progress

        do
            local prevMode, prevAlpha = love.graphics.getBlendMode()
            love.graphics.setBlendMode("add", "alphamultiply")
            local bAlpha = 0.18
            local bExpand = 6
            local bLayers = 10
            local bSoft = 2.3
            for i = 1, bLayers do
                local t = (i - 0.5) / bLayers
                local pad = bExpand * (t ^ 1.05)
                local falloff = math.exp(-t * bSoft)
                local la = bAlpha * falloff * 0.7
                love.graphics.setColor(lineColor[1], lineColor[2], lineColor[3], la)
                love.graphics.setLineWidth(2 + pad * 1.2)
                love.graphics.line(startX, startY, curX, curY)
            end
            love.graphics.setBlendMode(prevMode or "alpha", prevAlpha or "alphamultiply")
        end

        love.graphics.setColor(lineColor[1], lineColor[2], lineColor[3], 1.0)
        love.graphics.setLineWidth(2)
        love.graphics.line(startX, startY, curX, curY)
        love.graphics.setLineWidth(1)
    end

    if (slotAdvanced2Purchased or slotAdvanced3State.isDisappearing) and slotAdvanced3State.unlockLineProgress > 0 then
        local lineColor = {1, 1, 1, 1}
        local sa3Data = upgrades.slotadvanced3
        local sa3Maxed = sa3Data and sa3Data.maxed or false
        local sa3CanAfford = sa3Data and slotAdvanced2Purchased and (originiteAmount >= sa3Data.cost)

        if sa3Maxed then
            lineColor = {hexToRGBA('#6FAACC')}
        elseif sa3CanAfford then
            lineColor = {hexToRGBA('#5FAF6F')}
        else
            lineColor = {hexToRGBA('#A84F5A')}
        end

        local startX, startY = pos.slotadvanced2.x, pos.slotadvanced2.y
        local endX, endY = pos.slotadvanced3.x, pos.slotadvanced3.y
        local progress = slotAdvanced3State.unlockLineProgress
        local curX = startX + (endX - startX) * progress
        local curY = startY + (endY - startY) * progress

        do
            local prevMode, prevAlpha = love.graphics.getBlendMode()
            love.graphics.setBlendMode("add", "alphamultiply")
            local bAlpha = 0.18
            local bExpand = 6
            local bLayers = 10
            local bSoft = 2.3
            for i = 1, bLayers do
                local t = (i - 0.5) / bLayers
                local pad = bExpand * (t ^ 1.05)
                local falloff = math.exp(-t * bSoft)
                local la = bAlpha * falloff * 0.7
                love.graphics.setColor(lineColor[1], lineColor[2], lineColor[3], la)
                love.graphics.setLineWidth(2 + pad * 1.2)
                love.graphics.line(startX, startY, curX, curY)
            end
            love.graphics.setBlendMode(prevMode or "alpha", prevAlpha or "alphamultiply")
        end

        love.graphics.setColor(lineColor[1], lineColor[2], lineColor[3], 1.0)
        love.graphics.setLineWidth(2)
        love.graphics.line(startX, startY, curX, curY)
        love.graphics.setLineWidth(1)
    end

    if (slotAdvanced3Purchased or slotRareState.isDisappearing) and slotRareState.unlockLineProgress > 0 then
        local lineColor = {1, 1, 1, 1}
        local srData = upgrades.slotrare
        local srMaxed = srData and srData.maxed or false
        local srCanAfford = srData and slotAdvanced3Purchased and meetsPurchaseRequirement('slotrare') and (originiteAmount >= srData.cost)

        if srMaxed then
            lineColor = {hexToRGBA('#6FAACC')}
        elseif srCanAfford then
            lineColor = {hexToRGBA('#5FAF6F')}
        else
            lineColor = {hexToRGBA('#A84F5A')}
        end

        local startX, startY = pos.slotadvanced3.x, pos.slotadvanced3.y
        local endX, endY = pos.slotrare.x, pos.slotrare.y
        local progress = slotRareState.unlockLineProgress
        local curX = startX + (endX - startX) * progress
        local curY = startY + (endY - startY) * progress

        do
            local prevMode, prevAlpha = love.graphics.getBlendMode()
            love.graphics.setBlendMode("add", "alphamultiply")
            local bAlpha = 0.18
            local bExpand = 6
            local bLayers = 10
            local bSoft = 2.3
            for i = 1, bLayers do
                local t = (i - 0.5) / bLayers
                local pad = bExpand * (t ^ 1.05)
                local falloff = math.exp(-t * bSoft)
                local la = bAlpha * falloff * 0.7
                love.graphics.setColor(lineColor[1], lineColor[2], lineColor[3], la)
                love.graphics.setLineWidth(2 + pad * 1.2)
                love.graphics.line(startX, startY, curX, curY)
            end
            love.graphics.setBlendMode(prevMode or "alpha", prevAlpha or "alphamultiply")
        end

        love.graphics.setColor(lineColor[1], lineColor[2], lineColor[3], 1.0)
        love.graphics.setLineWidth(2)
        love.graphics.line(startX, startY, curX, curY)
        love.graphics.setLineWidth(1)
    end

    -- Helper to draw icon
    local function drawIcon(id, icon, x, y)
        local state = getIconState(id)
        local data = upgrades[id]
        local isMaxed = data.maxed or false
        local canAfford = meetsPurchaseRequirement(id) and originiteAmount >= data.cost

        -- Determine color
        local stateColor = {1, 1, 1, 1}
        if isMaxed then stateColor = {hexToRGBA('#6FAACC')}
        elseif canAfford then stateColor = {hexToRGBA('#5FAF6F')}
        else stateColor = {hexToRGBA('#A84F5A')} end

        local iw, ih = icon:getDimensions()
        local sx = state.scaleX or 1
        local sy = state.scaleY or 1

        -- Apply shake
        local dx = x
        if state.shakeT > 0 then dx = dx + state.shakeX end

        -- Hitbox
        local hitScale = math.max(sx, sy)
        local hx = dx - (iw * hitScale) / 2
        local hy = y - (ih * hitScale) / 2
        iconRects[id] = {x = hx, y = hy, w = iw*hitScale, h = ih*hitScale}

        -- AAA Effect: Natural Mood Light (Back)
        if canAfford or isMaxed then
            if glowShader and whitePixel then
                love.graphics.setShader(glowShader)

                -- Stronger, faster pulse
                local pulse = 0.8 + 0.2 * math.sin(love.timer.getTime() * 3.0)
                glowShader:send('glowColor', {stateColor[1], stateColor[2], stateColor[3], pulse})

                -- Draw a quad behind the icon
                -- Reduced size to 2.0x (was 3.0x) to fix "too large" feeling
                local size = math.max(iw, ih) * 2.0 * sx

                -- Draw centered
                love.graphics.draw(whitePixel, dx, y, 0, size, size, 0.5, 0.5)

                love.graphics.setShader()
            end
        end

        -- AAA Effect: Active Energy Field (Back - Available Only)
        if canAfford and not isMaxed then
            local t = love.timer.getTime()

            -- Natural Breathing (Heartbeat Scale)
            -- Instead of moving or particles, the icon itself breathes to show it's alive/ready
            local breathe = 1.0 + 0.04 * math.sin(t * 3.5) -- 4% scale variation
            sx = sx * breathe
            sy = sy * breathe

            -- Subtle White Tint Pulse (Energy surging)
            -- Very faint overlay to suggest power
            local tintAlpha = 0.05 + 0.05 * math.sin(t * 3.5) -- Matches breathing
            if solidColorShader then
                love.graphics.setShader(solidColorShader)
                love.graphics.setColor(1, 1, 1, tintAlpha)
                love.graphics.draw(icon, dx, y, 0, sx, sy, iw/2, ih/2)
                love.graphics.setShader()
            end
        end

        -- AAA Effect: Sparkles for Affordable State (Front)
        if canAfford and not isMaxed then
             if love.math.random() < 0.05 then
                 table.insert(state.energyParticles, {
                     type = 'sparkle',
                     x = (love.math.random() - 0.5) * iw * sx * 1.2,
                     y = (love.math.random() - 0.5) * ih * sy * 1.2,
                     life = 0.6,
                     size = love.math.random(1, 3) -- Smaller, cleaner sparkles
                 })
             end

             -- Draw Sparkles
             local dt = love.timer.getDelta()
             for i = #state.energyParticles, 1, -1 do
                 local p = state.energyParticles[i]
                 if p.type == 'sparkle' then
                     p.life = p.life - dt
                     if p.life <= 0 then
                         table.remove(state.energyParticles, i)
                     else
                         local alpha = math.sin((p.life / 0.6) * math.pi)
                         love.graphics.setColor(1, 1, 1, alpha)
                         -- Draw Cross Shape (Pixel Perfect)
                         local s = math.floor(p.size)
                         if s < 2 then
                             -- Single pixel
                             love.graphics.rectangle('fill', math.floor(dx + p.x), math.floor(y + p.y), 1, 1)
                         else
                             -- Cross
                             local px, py = math.floor(dx + p.x), math.floor(y + p.y)
                             local half = math.floor(s/2)
                             love.graphics.rectangle('fill', px - half, py, s, 1)
                             love.graphics.rectangle('fill', px, py - half, 1, s)
                         end
                     end
                 end
             end
        end

        -- Draw Outline (Reverted to Thicker)
        if solidColorShader then
            love.graphics.setShader(solidColorShader)
            local outlineColor = {stateColor[1], stateColor[2], stateColor[3], stateColor[4]}
            if canAfford and not isMaxed then
                local pulse = 0.5 + 0.5 * math.sin(state.pulseT * 2)
                for i=1,3 do outlineColor[i] = outlineColor[i] + (1 - outlineColor[i]) * pulse * 0.5 end
            end
            love.graphics.setColor(outlineColor)
            local step, limit = 0.5, 1.5 -- Reverted to thicker border
            for ox = -limit, limit, step do
                for oy = -limit, limit, step do
                    if not (ox == 0 and oy == 0) then
                        love.graphics.draw(icon, dx + ox*sx, y + oy*sy, 0, sx, sy, iw/2, ih/2)
                    end
                end
            end
            love.graphics.setShader()
        end

        -- Draw Icon
        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.draw(icon, dx, y, 0, sx, sy, iw/2, ih/2)

        if isSandbox and data.nodeId then
            local idFont = tooltipFont or love.graphics.getFont()
            local prevFont = love.graphics.getFont()
            love.graphics.setFont(idFont)
            local label = tostring(data.nodeId)
            local labelScale = 0.75
            local labelW = idFont:getWidth(label) * labelScale
            local labelX = math.floor(dx - labelW / 2)
            local labelY = math.floor(y - (ih * sy) / 2 - 12)
            love.graphics.setColor(0, 0, 0, 0.85)
            love.graphics.print(label, labelX + 1, labelY + 1, 0, labelScale, labelScale)
            love.graphics.setColor(1, 0.92, 0.35, 1)
            love.graphics.print(label, labelX, labelY, 0, labelScale, labelScale)
            love.graphics.setFont(prevFont)
        end

        -- Flash
        if state.flashT > 0 and solidColorShader then
            love.graphics.setShader(solidColorShader)
            love.graphics.setColor(1, 1, 1, state.flashT / 0.2)
            love.graphics.draw(icon, dx, y, 0, sx, sy, iw/2, ih/2)
            love.graphics.setShader()
        end

        -- Shine (Glass Effect) - Enabled for Maxed too
        if canAfford or isMaxed then
            local shineDur = 0.6
            if state.shineT < shineDur then
                local progress = state.shineT / shineDur
                love.graphics.stencil(function()
                    love.graphics.draw(icon, dx, y, 0, sx, sy, iw/2, ih/2)
                end, 'replace', 1)
                love.graphics.setStencilTest('greater', 0)

                love.graphics.setColor(1, 1, 1, 0.6 * (1 - math.abs(progress - 0.5) * 2))
                local bandW = 20 * sx

                -- Calculate actual visual bounds for shine
                local visualLeft = dx - (iw * sx) / 2
                local visualWidth = iw * sx

                local startX = visualLeft - bandW
                local endX = visualLeft + visualWidth + bandW
                local shineX = startX + (endX - startX) * progress

                love.graphics.push()
                love.graphics.translate(shineX, y)
                love.graphics.rotate(-0.5)
                local shineH = ih * sy * 4
                love.graphics.rectangle('fill', -bandW/2, -shineH/2, bandW, shineH)
                love.graphics.pop()
                love.graphics.setStencilTest()
            end
        end

        -- Selection Indicator
        if hoveredIcon == id then
            local gap = 2 * sx
            local len = 6 * sx -- Removed math.floor for smooth length animation
            local th = 2

            -- Use visual bounds for indicator, not hitbox
            local vW = iw * sx
            local vH = ih * sy

            -- Calculate symmetric bounds around the center (dx, y) to ensure perfect centering
            local halfW = vW / 2 + gap
            local halfH = vH / 2 + gap

            -- Removed math.floor/ceil to prevent "laggy" jitter during scaling animation
            local left = dx - halfW
            local top = y - halfH
            local right = dx + halfW
            local bottom = y + halfH

            love.graphics.setColor(0, 0, 0, 1)
            local b_th = th + 2
            local b_len = len + 2
            local BL, BT = left - 1, top - 1
            local BR, BB = right + 1, bottom + 1

            love.graphics.rectangle('fill', BL + 1, BT, b_len - 1, b_th)
            love.graphics.rectangle('fill', BL, BT + 1, b_th, b_len - 1)
            love.graphics.rectangle('fill', BR - b_len, BT, b_len - 1, b_th)
            love.graphics.rectangle('fill', BR - b_th, BT + 1, b_th, b_len - 1)
            love.graphics.rectangle('fill', BL + 1, BB - b_th, b_len - 1, b_th)
            love.graphics.rectangle('fill', BL, BB - b_len, b_th, b_len - 1)
            love.graphics.rectangle('fill', BR - b_len, BB - b_th, b_len - 1, b_th)
            love.graphics.rectangle('fill', BR - b_th, BB - b_len, b_th, b_len - 1)

            love.graphics.setColor(1, 1, 1, 1)
            local IL, IT = left, top
            local IR, IB = right, bottom

            love.graphics.rectangle('fill', IL + 1, IT, len - 1, th)
            love.graphics.rectangle('fill', IL, IT + 1, th, len - 1)
            love.graphics.rectangle('fill', IR - len, IT, len - 1, th)
            love.graphics.rectangle('fill', IR - th, IT + 1, th, len - 1)
            love.graphics.rectangle('fill', IL + 1, IB - th, len - 1, th)
            love.graphics.rectangle('fill', IL, IB - len, th, len - 1)
            love.graphics.rectangle('fill', IR - len, IB - th, len - 1, th)
            love.graphics.rectangle('fill', IR - th, IB - len, th, len - 1)
        end
    end

    -- Draw Icons
    local mhState = getIconState('maxhp')
    if upgradeNodeIcons.maxhp and ((slotoddsPurchased and mhState.revealed) or mhState.isDisappearing) then
        drawIcon('maxhp', upgradeNodeIcons.maxhp, pos.maxhp.x, pos.maxhp.y)
    end

    if upgradeNodeIcons.noviceshield and ((maxHpPurchased and noviceShieldState.revealed) or noviceShieldState.isDisappearing) then
        drawIcon('noviceshield', upgradeNodeIcons.noviceshield, pos.noviceshield.x, pos.noviceshield.y)
    end

    if upgradeNodeIcons.startgold and ((maxHpPurchased and startGoldState.revealed) or startGoldState.isDisappearing) then
        drawIcon('startgold', upgradeNodeIcons.startgold, pos.startgold.x, pos.startgold.y)
    end

    if upgradeNodeIcons.comebackspin and ((noviceShieldPurchased and comebackSpinState.revealed) or comebackSpinState.isDisappearing) then
        drawIcon('comebackspin', upgradeNodeIcons.comebackspin, pos.comebackspin.x, pos.comebackspin.y)
    end

    if upgradeNodeIcons.gateheal and ((comebackSpinPurchased and gateHealState.revealed) or gateHealState.isDisappearing) then
        drawIcon('gateheal', upgradeNodeIcons.gateheal, pos.gateheal.x, pos.gateheal.y)
    end

    if upgradeNodeIcons.comebackgold and ((startGoldPurchased and comebackGoldState.revealed) or comebackGoldState.isDisappearing) then
        drawIcon('comebackgold', upgradeNodeIcons.comebackgold, pos.comebackgold.x, pos.comebackgold.y)
    end

    if upgradeNodeIcons.maxhp2 and ((comebackGoldPurchased and maxHp2State.revealed) or maxHp2State.isDisappearing) then
        drawIcon('maxhp2', upgradeNodeIcons.maxhp2, pos.maxhp2.x, pos.maxhp2.y)
    end

    if upgradeNodeIcons.startgold2 and ((startGoldPurchased and startGold2State.revealed) or startGold2State.isDisappearing) then
        drawIcon('startgold2', upgradeNodeIcons.startgold2, pos.startgold2.x, pos.startgold2.y)
    end

    if upgradeNodeIcons.slotodds then
        drawIcon('slotodds', upgradeNodeIcons.slotodds, pos.slotodds.x, pos.slotodds.y)
    end

    if upgradeNodeIcons.slotnudge and ((maxUnitPurchased and slotNudgeState.revealed) or slotNudgeState.isDisappearing) then
        drawIcon('slotnudge', upgradeNodeIcons.slotnudge, pos.slotnudge.x, pos.slotnudge.y)
    end

    if upgradeNodeIcons.preptime and ((maxUnitPurchased and prepTimeState.revealed) or prepTimeState.isDisappearing) then
        drawIcon('preptime', upgradeNodeIcons.preptime, pos.preptime.x, pos.preptime.y)
    end

    if upgradeNodeIcons.interest and ((prepTimePurchased and interestState.revealed) or interestState.isDisappearing) then
        drawIcon('interest', upgradeNodeIcons.interest, pos.interest.x, pos.interest.y)
    end

    if upgradeNodeIcons.preptime2 and ((prepTimePurchased and prepTime2State.revealed) or prepTime2State.isDisappearing) then
        drawIcon('preptime2', upgradeNodeIcons.preptime2, pos.preptime2.x, pos.preptime2.y)
    end

    if upgradeNodeIcons.preptimerdisabled and ((prepTime2Purchased and prepTimerDisabledState.revealed) or prepTimerDisabledState.isDisappearing) then
        drawIcon('preptimerdisabled', upgradeNodeIcons.preptimerdisabled, pos.preptimerdisabled.x, pos.preptimerdisabled.y)
    end

    if upgradeNodeIcons.slotadvanced and ((slotAdvancedUnlocked and slotAdvancedState.revealed) or slotAdvancedState.isDisappearing) then
        drawIcon('slotadvanced', upgradeNodeIcons.slotadvanced, pos.slotadvanced.x, pos.slotadvanced.y)
    end

    if upgradeNodeIcons.corereroll and ((slotAdvancedPurchased and coreRerollState.revealed) or coreRerollState.isDisappearing) then
        drawIcon('corereroll', upgradeNodeIcons.corereroll, pos.corereroll.x, pos.corereroll.y)
    end

    if upgradeNodeIcons.firstcorespin and ((coreRerollPurchased and firstCoreSpinState.revealed) or firstCoreSpinState.isDisappearing) then
        drawIcon('firstcorespin', upgradeNodeIcons.firstcorespin, pos.firstcorespin.x, pos.firstcorespin.y)
    end

    if upgradeNodeIcons.firstcoreuncommon and ((firstCoreSpinPurchased and firstCoreUncommonState.revealed) or firstCoreUncommonState.isDisappearing) then
        drawIcon('firstcoreuncommon', upgradeNodeIcons.firstcoreuncommon, pos.firstcoreuncommon.x, pos.firstcoreuncommon.y)
    end

    if upgradeNodeIcons.shopreroll and ((slotAdvancedPurchased and shopRerollState.revealed) or shopRerollState.isDisappearing) then
        drawIcon('shopreroll', upgradeNodeIcons.shopreroll, pos.shopreroll.x, pos.shopreroll.y)
    end

    if upgradeNodeIcons.iteminventory and ((shopRerollPurchased and itemInventoryState.revealed) or itemInventoryState.isDisappearing) then
        drawIcon('iteminventory', upgradeNodeIcons.iteminventory, pos.iteminventory.x, pos.iteminventory.y)
    end

    if upgradeNodeIcons.itemrefund and ((itemInventoryPurchased and itemRefundState.revealed) or itemRefundState.isDisappearing) then
        drawIcon('itemrefund', upgradeNodeIcons.itemrefund, pos.itemrefund.x, pos.itemrefund.y)
    end

    if upgradeNodeIcons.iteminventory2 and ((itemInventoryPurchased and itemInventory2State.revealed) or itemInventory2State.isDisappearing) then
        drawIcon('iteminventory2', upgradeNodeIcons.iteminventory2, pos.iteminventory2.x, pos.iteminventory2.y)
    end

    if upgradeNodeIcons.itemresearch and ((shopRerollPurchased and itemResearchState.revealed) or itemResearchState.isDisappearing) then
        drawIcon('itemresearch', upgradeNodeIcons.itemresearch, pos.itemresearch.x, pos.itemresearch.y)
    end

    if upgradeNodeIcons.shoppin and ((shopRerollPurchased and shopPinState.revealed) or shopPinState.isDisappearing) then
        drawIcon('shoppin', upgradeNodeIcons.shoppin, pos.shoppin.x, pos.shoppin.y)
    end

    if upgradeNodeIcons.slotadvanced2 and ((slotAdvancedPurchased and slotAdvanced2State.revealed) or slotAdvanced2State.isDisappearing) then
        drawIcon('slotadvanced2', upgradeNodeIcons.slotadvanced2, pos.slotadvanced2.x, pos.slotadvanced2.y)
    end

    if upgradeNodeIcons.slotadvanced3 and ((slotAdvanced2Purchased and slotAdvanced3State.revealed) or slotAdvanced3State.isDisappearing) then
        drawIcon('slotadvanced3', upgradeNodeIcons.slotadvanced3, pos.slotadvanced3.x, pos.slotadvanced3.y)
    end

    if upgradeNodeIcons.slotrare and ((slotAdvanced3Purchased and slotRareState.revealed) or slotRareState.isDisappearing) then
        drawIcon('slotrare', upgradeNodeIcons.slotrare, pos.slotrare.x, pos.slotrare.y)
    end

    if upgradeNodeIcons.maxunit and ((slotoddsPurchased and maxUnitState.revealed) or maxUnitState.isDisappearing) then
        drawIcon('maxunit', upgradeNodeIcons.maxunit, pos.maxunit.x, pos.maxunit.y)
    end

    if upgradeNodeIcons.maxunit2 and ((maxUnitPurchased and maxUnit2State.revealed) or maxUnit2State.isDisappearing) then
        drawIcon('maxunit2', upgradeNodeIcons.maxunit2, pos.maxunit2.x, pos.maxunit2.y)
    end

    if upgradeNodeIcons.maxunit3 and ((maxUnit2Purchased and maxUnit3State.revealed) or maxUnit3State.isDisappearing) then
        drawIcon('maxunit3', upgradeNodeIcons.maxunit3, pos.maxunit3.x, pos.maxunit3.y)
    end

    love.graphics.pop()

    -- Draw Vignette (Simple radial gradient simulation)
    -- Draw 4 corners with gradients or just a large radial image if we had one.
    -- Since we don't, we can draw a few large overlapping circles with low alpha black to darken edges.
    -- Or just use a simple loop of rectangles for the edges.
    love.graphics.setColor(0, 0, 0, 0.4)
    -- Top/Bottom strips
    local vSize = 100
    -- Gradient strips using lines
    for i=0, vSize do
        local alpha = 0.6 * (1 - i/vSize)
        love.graphics.setColor(0, 0, 0, alpha)
        -- Top
        love.graphics.rectangle('fill', 0, i, W, 1)
        -- Bottom
        love.graphics.rectangle('fill', 0, H - 1 - i, W, 1)
        -- Left
        love.graphics.rectangle('fill', i, 0, 1, H)
        -- Right
        love.graphics.rectangle('fill', W - 1 - i, 0, 1, H)
    end

    -- Draw Originite Currency (Top Right)
    if originiteIcon then
        local iw, ih = originiteIcon:getDimensions()
        local scale = 1.5
        local padding = 20
        local textGap = 10

        local amountText = tostring(originiteAmount or 0)
        local cFont = originiteFont or love.graphics.getFont()
        love.graphics.setFont(cFont)
        local cLayoutFont = layoutFontFor(cFont)

        -- Text scale: slightly smaller than button text (which is ~1.265)
        local textScale = 1.1

        local tw = measureTextWidth(amountText, cFont, textScale)
        local th = cLayoutFont:getHeight() * textScale
        CountImpact.track(originiteCountImpact, originiteAmount, ui)
        local punchX, punchY, jitterX = CountImpact.getPunch(originiteCountImpact)
        local numberScaleX, numberScaleY = textScale * punchX, textScale * punchY

        -- Position: Top Right
        local totalW = iw * scale + textGap + tw
        local startX = W - padding - totalW
        local startY = padding

        if not skipCurrency then
            love.graphics.setColor(1, 1, 1, 1)
            love.graphics.draw(originiteIcon, math.floor(startX), math.floor(startY), 0, scale, scale)

            -- Center text vertically relative to icon
            local ty = startY + (ih * scale - th) / 2
            local textX = startX + iw * scale + textGap
            local punchedW = measureTextWidth(amountText, cFont, numberScaleX)
            local punchedH = cLayoutFont:getHeight() * numberScaleY
            textX = textX + (tw - punchedW) * 0.5 + jitterX
            ty = ty + (th - punchedH) * 0.5
            -- Use math.floor for position to prevent blur, same rendering style as buttons
            love.graphics.print(amountText, math.floor(textX), math.floor(ty), 0, numberScaleX, numberScaleY)
        end

        -- Sandbox Buttons
        if isSandbox then
            local btnSize = 20
            local btnGap = 5
            local btnY = startY + (ih * scale - btnSize) / 2
            local btnX = startX - btnSize - btnGap

            -- Plus Button
            love.graphics.setColor(0.2, 0.8, 0.2, 1)
            love.graphics.rectangle('fill', btnX, btnY, btnSize, btnSize)
            love.graphics.setColor(1, 1, 1, 1)
            love.graphics.print("+", btnX + 5, btnY + 2)
            sandboxButtons.plus = {x = btnX, y = btnY, w = btnSize, h = btnSize}

            -- Minus Button
            btnX = btnX - btnSize - btnGap
            love.graphics.setColor(0.8, 0.2, 0.2, 1)
            love.graphics.rectangle('fill', btnX, btnY, btnSize, btnSize)
            love.graphics.setColor(1, 1, 1, 1)
            love.graphics.print("-", btnX + 7, btnY + 2)
            sandboxButtons.minus = {x = btnX, y = btnY, w = btnSize, h = btnSize}
        else
            sandboxButtons = {}
        end
    end

    -- Draw Tooltip if hovered
    if hoveredIcon and upgrades[hoveredIcon] then
        local data = upgrades[hoveredIcon]
        local isMaxed = data.maxed or false
        local hasEnoughOriginite = originiteAmount >= data.cost
        local canAfford = meetsPurchaseRequirement(hoveredIcon) and hasEnoughOriginite

        local stateColor = {1, 1, 1, 1}
        if isMaxed then
            stateColor = {hexToRGBA('#6FAACC')}
        elseif canAfford then
            stateColor = {hexToRGBA('#5FAF6F')}
        else
            stateColor = {hexToRGBA('#A84F5A')}
        end

        local costColor = stateColor
        if not isMaxed then
            costColor = hasEnoughOriginite and {hexToRGBA('#5FAF6F')} or {hexToRGBA('#A84F5A')}
        end

        local tFont = tooltipFont or font or (ui and ui.font) or love.graphics.getFont()
        if not tFont then return end
        local layoutFont = layoutFontFor(tFont)
        local oldLineHeight = tFont:getLineHeight()
        tFont:setLineHeight(1.0) -- Use standard line height for layout calculations
        love.graphics.setFont(tFont)

        local padding = 6 -- Reduced padding
        local sepPad = 3 -- Reduced separator padding
        local sepH = 1
        local scale = 1
        local inlineIconScale = 1.05

        -- Prepare Text Data
        local currentLang = (ui and ui.menuSettings and ui.menuSettings.language) or 'ko'
        local nameText = lang.getText(data.nameKey, currentLang)
        local descText = lang.getText(data.descKey, currentLang)

        local statText = data.statKey and lang.getText(data.statKey, currentLang) or data.stat
        if isMaxed then
            -- If maxed, show the upgraded value (after '->')
            if hoveredIcon == 'slotadvanced' then
                statText = lang.getGradeLabel('advanced', 'Advanced', currentLang) .. " 5%"
            elseif hoveredIcon == 'slotadvanced2' then
                statText = lang.getGradeLabel('advanced', 'Advanced', currentLang) .. " 10%"
            elseif hoveredIcon == 'slotadvanced3' then
                statText = lang.getGradeLabel('advanced', 'Advanced', currentLang) .. " 15%"
            elseif hoveredIcon == 'slotrare' then
                statText = lang.getGradeLabel('rare', 'Rare', currentLang) .. " 2%"
            else
                local hasGoldIcon = tostring(statText):find("{gold%.png}") ~= nil
                local upgraded = statText:match("%->%s*(.+)$")
                if upgraded then
                    statText = hasGoldIcon and ("{gold.png} " .. upgraded) or upgraded
                end
            end
        end

        local costValText = tostring(data.cost)
        if isMaxed then
            costValText = lang.getText('upgrade_maxed', currentLang)
        end

        -- Calculate dimensions
        local MAX_TOOLTIP_WIDTH = 150 -- Maximum width for tooltip

        local nameW = measureTextWidth(nameText, tFont, scale)

        -- Handle Description Wrapping
        tFont:setLineHeight(1.4) -- Use 1.4 for description readability
        local descW_single = measureTextWidth(descText, tFont, scale)
        local descW = math.min(descW_single, MAX_TOOLTIP_WIDTH)

        local wrapLimit = math.max(MAX_TOOLTIP_WIDTH, nameW) -- Ensure at least name width
        local widthForWrap = (wrapLimit - 5) / scale -- Reduce width slightly to prevent edge-case wrapping issues
        local descInlineLines = wrapInlineText(descText, tFont, widthForWrap, scale, inlineIconScale)
        local descLineCount = #descInlineLines
        local descH = descLineCount * layoutFont:getHeight() * tFont:getLineHeight() * scale
        tFont:setLineHeight(1.0) -- Reset to 1.0

        local statW = measureTextWidth(statText, tFont, scale)
        if containsInlineToken(statText) then
            local preMeasure, postMeasure = statText:match("^(.*%->%s*)(.*)$")
            if preMeasure and postMeasure then
                local preTokens = makeInlineTokens(preMeasure, tFont, scale, inlineIconScale)
                local preW = measureInlineTokens(preTokens, tFont, scale, inlineIconScale)
                local postTokens = makeInlineTokens(postMeasure, tFont, scale, inlineIconScale)
                statW = preW + measureInlineTokens(postTokens, tFont, scale, inlineIconScale)
            else
                local statTokens = makeInlineTokens(statText, tFont, scale, inlineIconScale)
                statW = measureInlineTokens(statTokens, tFont, scale, inlineIconScale)
            end
        end
        local statDrawW = statW
        if currentLang == 'ja' then
            statW = statW + math.floor(18 * scale + 0.5)
        end

        local iconScale = 1
        local iconW, iconH = 0, 0
        if originiteIcon and not isMaxed then
            iconW, iconH = originiteIcon:getDimensions()
        end
        local iconGap = 4
        local costW = 0
        if isMaxed then
            costW = measureTextWidth(costValText, tFont, scale)
        else
            costW = iconW * iconScale + iconGap + measureTextWidth(costValText, tFont, scale)
        end

        local requirementText = nil
        local requirementSegments = nil
        local requirementMet = true
        local requirementW = 0
        local requirementContentW = 0
        local requirementSidePad = currentLang == 'zh' and 32 or 0
        local requirementBoxSize = 9 * scale
        local requirementGap = 4 * scale
        local requirementShowCheckbox = hoveredIcon ~= 'slotrare' and hoveredIcon ~= 'itemresearch' and hoveredIcon ~= 'shoppin'
        if hasPurchaseRequirement(hoveredIcon) then
            requirementText = getPurchaseRequirementText(hoveredIcon, currentLang)
            requirementSegments = getPurchaseRequirementSegments(hoveredIcon, currentLang)
            requirementMet = isPurchaseRequirementMet(hoveredIcon)
            if requirementText then
                local textW = 0
                if requirementSegments then
                    local spaceW = measureTextWidth(' ', tFont, scale)
                    for i, segment in ipairs(requirementSegments) do
                        textW = textW + measureTextWidth(segment.text, tFont, scale)
                        if i < #requirementSegments then
                            textW = textW + spaceW
                        end
                    end
                else
                    textW = measureTextWidth(requirementText, tFont, scale)
                end
                requirementContentW = textW
                if requirementShowCheckbox then
                    requirementContentW = requirementContentW + requirementBoxSize + requirementGap
                end
                requirementW = requirementContentW + requirementSidePad * 2
            end
        end

        local maxW = math.max(nameW, descW, statW, costW, requirementW)
        local screenMaxTooltipW = math.max(MAX_TOOLTIP_WIDTH, (W or 640) - 20 - padding * 2)
        if maxW > screenMaxTooltipW then maxW = screenMaxTooltipW end

        local h = layoutFont:getHeight() * scale
        local titleExtraPad = 3 -- Extra padding for title
        local requirementTopGap = 2
        local requirementBgH = h + 4
        local requirementBottomPad = 0
        local requirementH = requirementText and (requirementTopGap + requirementBgH + requirementBottomPad) or 0
        local totalH = h * 3 + descH + (sepPad * 2 + sepH) * 3 + padding * 2 + titleExtraPad + requirementH
        local totalW = maxW + padding * 2

        -- Position tooltip near icon (Right or Left)
        -- Adjust for camera
        local iconRect = iconRects[hoveredIcon]
        local iconScreenX = iconRect.x + camX
        local iconScreenY = iconRect.y + camY

        -- Determine side based on screen position (only once per hover session)
        if not tooltipSide then
            local iconCenterX = iconScreenX + iconRect.w / 2
            if iconCenterX > W / 2 then
                tooltipSide = 'left'
            else
                tooltipSide = 'right'
            end
        end

        local tx, ty
        if tooltipSide == 'left' then
            tx = iconScreenX - totalW - 10
        else
            tx = iconScreenX + iconRect.w + 10
        end

        -- Center vertically relative to icon
        ty = iconScreenY + (iconRect.h - totalH) / 2

        -- Clamp vertical position
        if ty < 10 then ty = 10 end
        if ty + totalH > H - 10 then ty = H - 10 - totalH end
        if tx < 10 then tx = 10 end
        if tx + totalW > W - 10 then tx = W - 10 - totalW end
        if tx < 10 then tx = 10 end

        -- Floor coordinates to prevent flickering
        tx = math.floor(tx)
        ty = math.floor(ty)

        -- Draw Pixel Rounded Box (Opaque background to hide world lines)
        drawPixelRoundedBox(tx, ty, totalW, totalH, {0.05, 0.05, 0.05, 1}, stateColor)

        -- Configurable offsets
        local cfg = ui and ui.upgrade and ui.upgrade.tooltip or {}
        local offName = cfg.nameOffsetY or 0
        local offDesc = cfg.descOffsetY or 0
        local offStat = cfg.statOffsetY or 0
        local offCost = cfg.costOffsetY or 0
        local offCostText = cfg.costTextOffsetY or 0

        -- Draw Text
        local tyText = ty + padding
        local barX = tx + padding
        local barW = maxW

        -- Name (Yellow)
        love.graphics.setColor(1, 0.8, 0.2, 1)
        love.graphics.print(nameText, tx + padding, math.floor(tyText + offName), 0, scale, scale)
        tyText = tyText + h + sepPad + titleExtraPad

        -- Bar 1
        love.graphics.setColor(COLORS.separator)
        love.graphics.rectangle('fill', barX, math.floor(tyText), barW, sepH)
        tyText = tyText + sepH + sepPad

        -- Desc (White) - Use printf for wrapping
        love.graphics.setColor(0.9, 0.9, 0.9, 1)
        tFont:setLineHeight(1.4)
        if descInlineLines then
            local lineH = layoutFont:getHeight() * tFont:getLineHeight() * scale
            for i, line in ipairs(descInlineLines) do
                drawInlineTokens(line, tx + padding, math.floor(tyText + offDesc + (i - 1) * lineH), tFont, scale, inlineIconScale, {0.9, 0.9, 0.9, 1}, {1, 1, 1, 1}, {0.45, 0.82, 1.0, 1})
            end
        else
            love.graphics.printf(descText, tx + padding, math.floor(tyText + offDesc), widthForWrap, 'left', 0, scale, scale)
        end
        tFont:setLineHeight(1.0)
        tyText = tyText + descH + sepPad

        -- Bar 2
        love.graphics.setColor(COLORS.separator)
        love.graphics.rectangle('fill', barX, math.floor(tyText), barW, sepH)
        tyText = tyText + sepH + sepPad

        -- Stat
        local statX = tx + padding + (maxW - statDrawW) / 2
        if statX < tx + padding then
            statX = tx + padding
        end
        local pre, post = statText:match("^(.*%->%s*)(.*)$")

        if pre and post then
            -- Draw "Current -> " in White
            local preW = measureTextWidth(pre, tFont, scale)
            if containsInlineToken(pre) then
                local preTokens = makeInlineTokens(pre, tFont, scale, inlineIconScale)
                preW = measureInlineTokens(preTokens, tFont, scale, inlineIconScale)
                drawInlineTokens(preTokens, math.floor(statX), math.floor(tyText + offStat) - 2, tFont, scale, inlineIconScale, {1, 1, 1, 1}, {1, 1, 1, 1})
            else
                love.graphics.setColor(1, 1, 1, 1)
                love.graphics.print(pre, math.floor(statX), math.floor(tyText + offStat) - 2, 0, scale, scale)
            end
            -- Draw "Next" in Green
            if containsInlineToken(post) then
                local postTokens = makeInlineTokens(post, tFont, scale, inlineIconScale)
                drawInlineTokens(postTokens, math.floor(statX + preW), math.floor(tyText + offStat) - 2, tFont, scale, inlineIconScale, {0.2, 1, 0.2, 1}, {1, 1, 1, 1})
            else
                love.graphics.setColor(0.2, 1, 0.2, 1)
                love.graphics.print(post, math.floor(statX + preW), math.floor(tyText + offStat) - 2, 0, scale, scale)
            end
        else
            -- Draw full text in Green (for single value/maxed)
            if containsInlineToken(statText) then
                local statTokens = makeInlineTokens(statText, tFont, scale, inlineIconScale)
                drawInlineTokens(statTokens, math.floor(statX), math.floor(tyText + offStat) - 2, tFont, scale, inlineIconScale, {0.2, 1, 0.2, 1}, {1, 1, 1, 1})
            else
                love.graphics.setColor(0.2, 1, 0.2, 1)
                love.graphics.print(statText, math.floor(statX), math.floor(tyText + offStat) - 2, 0, scale, scale)
            end
        end
        tyText = tyText + h + sepPad

        -- Bar 3
        love.graphics.setColor(COLORS.separator)
        love.graphics.rectangle('fill', barX, math.floor(tyText), barW, sepH)
        tyText = tyText + sepH + sepPad

        -- Cost (Dynamic Color)
        -- Center horizontally
        local contentW = costW
        local startX = tx + padding + (maxW - contentW) / 2

        -- Draw Background Shape
        -- Darken the costColor for background (0.25 intensity)
        local bgCol = {costColor[1] * 0.25, costColor[2] * 0.25, costColor[3] * 0.25, 1}

        local bgH = h + 4
        local bgY = tyText - 1 + offCost -- Moved down slightly + offset

        -- Match tooltip bar width
        local bgL = barX
        local bgW = barW

        -- Use the same pixel rounded box style
        drawPixelRoundedBox(math.floor(bgL), math.floor(bgY), math.floor(bgW), math.floor(bgH), bgCol, nil)

        -- Center text vertically relative to icon (or just text height if no icon)
        local textH = layoutFont:getHeight() * scale
        local costContentY = bgY + math.floor((bgH - textH) / 2) - 1
        local iconY = bgY + math.floor((bgH - iconH * iconScale) / 2) - 1

        if isMaxed then
             love.graphics.setColor(costColor)
             love.graphics.print(costValText, math.floor(startX), math.floor(costContentY + offCostText), 0, scale, scale)
        else
            love.graphics.setColor(1, 1, 1, 1)
            if originiteIcon then
                love.graphics.draw(originiteIcon, math.floor(startX), math.floor(iconY), 0, iconScale, iconScale)
            end

            love.graphics.setColor(costColor)
            love.graphics.print(costValText, math.floor(startX + iconW * iconScale + iconGap), math.floor(costContentY + offCostText), 0, scale, scale)
        end

        if requirementText then
            tyText = tyText + bgH + requirementTopGap
            local reqColor = isMaxed and {hexToRGBA('#6FAACC')} or (requirementMet and {hexToRGBA('#5FAF6F')} or {hexToRGBA('#A84F5A')})
            local reqSegmentColors = getRequirementSegmentColors(isMaxed, requirementMet)
            local reqX = tx + padding + (maxW - requirementContentW) / 2
            local reqBgCol = {reqColor[1] * 0.25, reqColor[2] * 0.25, reqColor[3] * 0.25, 1}
            local reqBgY = tyText - 1
            local boxY = reqBgY + math.floor((requirementBgH - requirementBoxSize) / 2)
            local reqTextY = reqBgY + math.floor((requirementBgH - textH) / 2) - 2

            drawPixelRoundedBox(math.floor(barX), math.floor(reqBgY), math.floor(barW), math.floor(requirementBgH), reqBgCol, nil)

            if requirementShowCheckbox then
                local px = getUnitPixelSize()
                local bx = math.floor(reqX)
                local by = math.floor(boxY)
                local bs = math.floor(requirementBoxSize)
                local function drawRequirementCheck(dx, dy)
                    love.graphics.rectangle('fill', bx + dx, by + dy, bs, px)
                    love.graphics.rectangle('fill', bx + dx, by + dy + bs - px, bs, px)
                    love.graphics.rectangle('fill', bx + dx, by + dy, px, bs)
                    love.graphics.rectangle('fill', bx + dx + bs - px, by + dy, px, bs)
                    if requirementMet then
                        local checkPixels = {
                            {2, 5}, {3, 6}, {4, 5},
                            {5, 4}, {6, 3}, {7, 2}
                        }
                        for _, p in ipairs(checkPixels) do
                            love.graphics.rectangle('fill', bx + dx + p[1] * px, by + dy + p[2] * px, px, px)
                        end
                    end
                end

                love.graphics.setColor(0, 0, 0, 0.45)
                drawRequirementCheck(0, px)
                love.graphics.setColor(reqColor[1], reqColor[2], reqColor[3], 1)
                drawRequirementCheck(0, 0)
            end

            local textX = reqX
            if requirementShowCheckbox then
                textX = textX + requirementBoxSize + requirementGap
            end
            if requirementSegments then
                local spaceW = measureTextWidth(' ', tFont, scale)
                for i, segment in ipairs(requirementSegments) do
                    local col = reqSegmentColors[segment.kind] or reqColor
                    love.graphics.setColor(col[1], col[2], col[3], 1)
                    love.graphics.print(segment.text, math.floor(textX), math.floor(reqTextY), 0, scale, scale)
                    textX = textX + measureTextWidth(segment.text, tFont, scale)
                    if i < #requirementSegments then
                        textX = textX + spaceW
                    end
                end
            else
                love.graphics.setColor(reqColor[1], reqColor[2], reqColor[3], 1)
                love.graphics.print(requirementText, math.floor(textX), math.floor(reqTextY), 0, scale, scale)
            end
        end

        tFont:setLineHeight(oldLineHeight) -- Restore line height
    end

    -- Content (Title)
    love.graphics.setColor(1, 1, 1, 1)

    -- Draw Back Button (Top Left)
    if backButtonImg then
        local scale = backButtonState.scale
        local iw, ih = backButtonImg:getDimensions()
        -- Position: Top Left with padding
        local cx, cy = 60, 60 -- Center position

        -- Update rect for hit testing based on current scale
        local w, h = iw * scale, ih * scale
        backButtonState.rect = { x = cx - w/2, y = cy - h/2, w = w, h = h }

        love.graphics.draw(backButtonImg, cx, cy, 0, scale, scale, iw/2, ih/2)
    end

    if titleBg then
        local iw, ih = titleBg:getDimensions()
        local scale = 1.15
        local x = math.floor((W - iw * scale) / 2)
        local y = 25 -- Moved down from 0

        love.graphics.draw(titleBg, x, y, 0, scale, scale)
    else
        local font = ui.fontTitle or love.graphics.getFont()
        love.graphics.setFont(font)

        local currentLang = (ui and ui.menuSettings and ui.menuSettings.language) or 'ko'
        local title = lang.getText('upgrade_title', currentLang)
        local scale = 2
        local tw = font:getWidth(title) * scale
        local th = font:getHeight() * scale

        love.graphics.print(title, (W - tw) / 2, 50, 0, scale, scale)
    end

    -- Draw Mouse Instruction (Bottom Right)
    if mouseRightIcon and mouseLeftIcon then
        local mFont = menuFont or ui.fontTitle or love.graphics.getFont()
        love.graphics.setFont(mFont)
        love.graphics.setColor(1, 1, 1, 1)

        local scale = 1.0
        local iconScale = 1.2
        local gap = 10
        local padding = 20
        local lineGap = 10 -- Gap between two lines

        local currentLang = (ui and ui.menuSettings and ui.menuSettings.language) or 'ko'

        -- Line 1: Select / Move (Right Click) - Bottom
        local text1 = lang.getText('upgrade_action_select_move', currentLang)
        local tw1 = mFont:getWidth(text1) * scale
        local th1 = mFont:getHeight() * scale
        local iw1, ih1 = mouseRightIcon:getDimensions()
        local iconH1 = ih1 * iconScale
        local rowH1 = math.max(th1, iconH1)

        local totalW1 = tw1 + gap + iw1 * iconScale
        local startX1 = W - padding - totalW1
        local startY1 = H - padding - rowH1

        local textY1 = startY1 + (iconH1 - th1) / 2
        love.graphics.print(text1, math.floor(startX1), math.floor(textY1), 0, scale, scale)
        love.graphics.draw(mouseRightIcon, math.floor(startX1 + tw1 + gap), math.floor(startY1), 0, iconScale, iconScale)

        -- Line 2: Upgrade (Left Click) - Above Line 1
        local text2 = lang.getText('upgrade_action_upgrade', currentLang)
        local tw2 = mFont:getWidth(text2) * scale
        local th2 = mFont:getHeight() * scale
        local iw2, ih2 = mouseLeftIcon:getDimensions()
        local iconH2 = ih2 * iconScale
        local rowH2 = math.max(th2, iconH2)

        local totalW2 = tw2 + gap + iw2 * iconScale
        local startX2 = W - padding - totalW2
        local startY2 = startY1 - lineGap - rowH2

        local textY2 = startY2 + (iconH2 - th2) / 2
        love.graphics.print(text2, math.floor(startX2), math.floor(textY2), 0, scale, scale)
        love.graphics.draw(mouseLeftIcon, math.floor(startX2 + tw2 + gap), math.floor(startY2), 0, iconScale, iconScale)
    end
end

function M.update(dt, vx, vy)
    ensureUiSounds()
    -- Update sound volumes based on settings
    do
        local baseVol = (ui and ui.menuSettings and ui.menuSettings.sfxVolume) or 1.0
        if uiHoverSound and uiHoverSound.setVolume then
            uiHoverSound:setVolume(baseVol * 1.6)
        end
        if uiClickSound and uiClickSound.setVolume then
            uiClickSound:setVolume(baseVol * 1.6)
        end
    end
    -- Update Shooting Stars
    SHOOTING_STAR_TIMER = SHOOTING_STAR_TIMER + dt
    if SHOOTING_STAR_TIMER > NEXT_SHOOTING_STAR then
        SHOOTING_STAR_TIMER = 0
        NEXT_SHOOTING_STAR = love.math.random(2, 6)

        -- Spawn shooting star
        local startX = love.math.random(-200, 1480)
        local startY = love.math.random(-200, 500)
        table.insert(shootingStars, {
            x = startX,
            y = startY,
            len = love.math.random(50, 150),
            speed = love.math.random(600, 1000),
            angle = math.pi / 4, -- Diagonal down-right
            life = 1.0,
            thickness = love.math.random(1, 2)
        })
    end

    for i = #shootingStars, 1, -1 do
        local s = shootingStars[i]
        s.x = s.x + math.cos(s.angle) * s.speed * dt
        s.y = s.y + math.sin(s.angle) * s.speed * dt
        s.life = s.life - dt * 1.5
        if s.life <= 0 then
            table.remove(shootingStars, i)
        end
    end

    if pendingAction then
        pendingTimer = pendingTimer - dt
        if pendingTimer <= 0 then
            local act = pendingAction
            pendingAction = nil
            return act
        end
    end

    -- Back Button Animation
    if backButtonState and backButtonState.rect then
        local mx, my = vx or -9999, vy or -9999
        local r = backButtonState.rect
        local hovering = mx >= r.x and mx <= r.x + r.w and my >= r.y and my <= r.y + r.h
        if hovering and not backButtonState._hovered then
            if uiHoverSound then
                if uiHoverSound:isPlaying() then uiHoverSound:stop() end
                uiHoverSound:play()
            end
        end
        backButtonState._hovered = hovering

        local baseScale = 0.9
        local target = baseScale

        if backButtonState.pressed then
            target = baseScale * 0.9
            backButtonState.scale = backButtonState.scale + (target - backButtonState.scale) * math.min(1, dt * 20)
        elseif hovering then
            target = baseScale * 1.15
            backButtonState.scale = backButtonState.scale + (target - backButtonState.scale) * math.min(1, dt * 12)
        else
            target = baseScale
            backButtonState.scale = backButtonState.scale + (target - backButtonState.scale) * math.min(1, dt * 10)
        end
    end

    hoveredIcon = nil
    local isHovering = false

    -- Check hover for all icons
    -- Block hover if core selection modal is active
    local blockHover = false
    if ui and ui._coreSelect and ui._coreSelect.active then blockHover = true end

    if vx and vy and not blockHover then
        local wx = vx - camX
        local wy = vy - camY

        for id, rect in pairs(iconRects) do
            if wx >= rect.x and wx <= rect.x + rect.w and
               wy >= rect.y and wy <= rect.y + rect.h then
                hoveredIcon = id
                isHovering = true
                break
            end
        end
    end

    -- Update all icon states
    for id, state in pairs(iconStates) do
        -- Shake Animation
        state.shakeX = 0
        if state.shakeT > 0 then
            state.shakeT = state.shakeT - dt
            if state.shakeT < 0 then state.shakeT = 0 end

            local progress = 1 - (state.shakeT / state.shakeDur)
            local decay = 1 - progress
            state.shakeX = math.sin(progress * math.pi * 8) * state.shakeAmp * decay
        end

        -- Pulse & Shine
        state.pulseT = (state.pulseT or 0) + dt * 4
        state.shineT = (state.shineT or 0) + dt
        if state.shineT > 3 then
            state.shineT = love.math.random() * -1.0 -- Random reset to keep them desynced
        end

        -- Flash
        if state.flashT > 0 then
            state.flashT = state.flashT - dt
            if state.flashT < 0 then state.flashT = 0 end
        end

        local skipRest = false

        -- Disappear Animation (Reverse of appear)
        if state.isDisappearing then
            state.disappearTimer = state.disappearTimer + dt
            local t = state.disappearTimer
            if t < 0.1 then
                local p = t / 0.1
                state.scaleX = 1.0 - p * 0.1
                state.scaleY = 1.0 - p * 0.1
                state.unlockLineProgress = math.max(0, 1 - (t / 0.4))
                skipRest = true
            elseif t < 0.2 then
                local p = (t - 0.1) / 0.1
                state.scaleX = 0.9 + p * 0.4
                state.scaleY = 0.9 + p * 0.4
                state.unlockLineProgress = math.max(0, 1 - (t / 0.4))
                skipRest = true
            elseif t < 0.4 then
                local p = (t - 0.2) / 0.2
                state.scaleX = 1.3 * (1 - p)
                state.scaleY = 1.3 * (1 - p)
                state.unlockLineProgress = math.max(0, 1 - (t / 0.4))
                skipRest = true
            else
                state.isDisappearing = false
                state.revealed = false
                state.unlockLineProgress = 0
                state.scaleX = 0
                state.scaleY = 0
                skipRest = true
            end
        end

        if not skipRest then
            -- Unlock Animation (Line Growth & Appearance)
            if id == 'maxunit' or id == 'maxunit2' or id == 'maxunit3' or id == 'maxhp' or id == 'maxhp2' or id == 'noviceshield' or id == 'startgold' or id == 'startgold2' or id == 'comebackspin' or id == 'gateheal' or id == 'comebackgold' or id == 'slotnudge' or id == 'slotadvanced' or id == 'slotadvanced2' or id == 'slotadvanced3' or id == 'slotrare' or id == 'corereroll' or id == 'firstcorespin' or id == 'firstcoreuncommon' or id == 'shopreroll' or id == 'iteminventory' or id == 'itemrefund' or id == 'iteminventory2' or id == 'itemresearch' or id == 'shoppin' or id == 'preptime' or id == 'interest' or id == 'preptime2' or id == 'preptimerdisabled' then
            local canUnlock = upgrades.slotodds.maxed
            if id == 'slotnudge' then
                canUnlock = upgrades.maxunit and upgrades.maxunit.maxed == true
            elseif id == 'maxunit2' then
                canUnlock = upgrades.maxunit and upgrades.maxunit.maxed == true
            elseif id == 'maxunit3' then
                canUnlock = upgrades.maxunit2 and upgrades.maxunit2.maxed == true
            elseif id == 'noviceshield' then
                canUnlock = upgrades.maxhp and upgrades.maxhp.maxed == true
            elseif id == 'startgold' then
                canUnlock = upgrades.maxhp and upgrades.maxhp.maxed == true
            elseif id == 'comebackspin' then
                canUnlock = upgrades.noviceshield and upgrades.noviceshield.maxed == true
            elseif id == 'gateheal' then
                canUnlock = upgrades.comebackspin and upgrades.comebackspin.maxed == true
            elseif id == 'comebackgold' then
                canUnlock = upgrades.startgold and upgrades.startgold.maxed == true
            elseif id == 'maxhp2' then
                canUnlock = upgrades.comebackgold and upgrades.comebackgold.maxed == true
            elseif id == 'startgold2' then
                canUnlock = upgrades.startgold and upgrades.startgold.maxed == true
            elseif id == 'preptime' then
                canUnlock = upgrades.maxunit and upgrades.maxunit.maxed == true
            elseif id == 'interest' then
                canUnlock = upgrades.preptime and upgrades.preptime.maxed == true
            elseif id == 'preptime2' then
                canUnlock = upgrades.preptime and upgrades.preptime.maxed == true
            elseif id == 'preptimerdisabled' then
                canUnlock = upgrades.preptime2 and upgrades.preptime2.maxed == true
            elseif id == 'slotadvanced2' then
                canUnlock = upgrades.slotadvanced and upgrades.slotadvanced.maxed == true
            elseif id == 'corereroll' then
                canUnlock = upgrades.slotadvanced and upgrades.slotadvanced.maxed == true
            elseif id == 'firstcorespin' then
                canUnlock = upgrades.corereroll and upgrades.corereroll.maxed == true
            elseif id == 'firstcoreuncommon' then
                canUnlock = upgrades.firstcorespin and upgrades.firstcorespin.maxed == true
            elseif id == 'shopreroll' then
                canUnlock = upgrades.slotadvanced and upgrades.slotadvanced.maxed == true
            elseif id == 'iteminventory' then
                canUnlock = upgrades.shopreroll and upgrades.shopreroll.maxed == true
            elseif id == 'itemrefund' then
                canUnlock = upgrades.iteminventory and upgrades.iteminventory.maxed == true
            elseif id == 'iteminventory2' then
                canUnlock = upgrades.iteminventory and upgrades.iteminventory.maxed == true
            elseif id == 'itemresearch' then
                canUnlock = upgrades.shopreroll and upgrades.shopreroll.maxed == true
            elseif id == 'shoppin' then
                canUnlock = upgrades.shopreroll and upgrades.shopreroll.maxed == true
            elseif id == 'slotadvanced3' then
                canUnlock = upgrades.slotadvanced2 and upgrades.slotadvanced2.maxed == true
            elseif id == 'slotrare' then
                canUnlock = upgrades.slotadvanced3 and upgrades.slotadvanced3.maxed == true
            end
            if canUnlock then
                -- Sync maxhp timing with maxunit
                if id == 'maxhp' then
                    local muState = getIconState('maxunit')
                    if muState and muState.unlockLineProgress then
                        state.unlockLineProgress = muState.unlockLineProgress
                    end
                end
                -- Animate line
                if state.unlockLineProgress < 1 then
                    state.unlockLineProgress = state.unlockLineProgress + dt * 4 -- 0.25s duration
                    if state.unlockLineProgress >= 1 then
                        state.unlockLineProgress = 1
                        if not state.revealed then
                            state.revealed = true
                            state.isAppearing = true
                            state.appearTimer = 0
                            state.scaleX = 0
                            state.scaleY = 0
                        end
                    end
                elseif not state.revealed then
                    -- If already maxed but not revealed (e.g. re-entry), reveal immediately
                    state.unlockLineProgress = 1
                    state.revealed = true
                    -- No animation on re-entry
                end
            end

            -- Animate appearance (Elastic Pop)
            if state.isAppearing then
                state.appearTimer = state.appearTimer + dt
                local t = state.appearTimer
                if t < 0.2 then
                    local p = t / 0.2
                    targetX = p * 1.3
                    targetY = p * 1.3
                    state.scaleX = targetX
                    state.scaleY = targetY
                    -- Override normal logic
                    skipRest = true
                elseif t < 0.3 then
                    local p = (t - 0.2) / 0.1
                    targetX = 1.3 - p * 0.4
                    targetY = 1.3 - p * 0.4
                    state.scaleX = targetX
                    state.scaleY = targetY
                    skipRest = true
                elseif t < 0.4 then
                    local p = (t - 0.3) / 0.1
                    targetX = 0.9 + p * 0.1
                    targetY = 0.9 + p * 0.1
                    state.scaleX = targetX
                    state.scaleY = targetY
                    skipRest = true
                else
                    state.isAppearing = false
                    state.scaleX = 1.0
                    state.scaleY = 1.0
                end
            end
        end

            if not skipRest then
                -- Animation Logic (Squash & Stretch)
                local baseScale = 1.0
                local targetX, targetY = baseScale, baseScale

                if state.isPopping then
                    state.popTimer = state.popTimer + dt

                    if state.popTimer < 0.08 then
                        targetX = 1.15; targetY = 0.85
                        state.scaleX = state.scaleX + (targetX - state.scaleX) * math.min(1, dt * 30)
                        state.scaleY = state.scaleY + (targetY - state.scaleY) * math.min(1, dt * 30)
                    elseif state.popTimer < 0.22 then
                        targetX = 0.9; targetY = 1.1
                        state.scaleX = state.scaleX + (targetX - state.scaleX) * math.min(1, dt * 18)
                        state.scaleY = state.scaleY + (targetY - state.scaleY) * math.min(1, dt * 18)
                    elseif state.popTimer < 0.35 then
                        targetX = 1.05; targetY = 0.95
                        state.scaleX = state.scaleX + (targetX - state.scaleX) * math.min(1, dt * 15)
                        state.scaleY = state.scaleY + (targetY - state.scaleY) * math.min(1, dt * 15)
                    elseif state.popTimer < 0.48 then
                        targetX = 0.98; targetY = 1.02
                        state.scaleX = state.scaleX + (targetX - state.scaleX) * math.min(1, dt * 12)
                        state.scaleY = state.scaleY + (targetY - state.scaleY) * math.min(1, dt * 12)
                    else
                        targetX = 1.0; targetY = 1.0
                        state.scaleX = state.scaleX + (targetX - state.scaleX) * math.min(1, dt * 8)
                        state.scaleY = state.scaleY + (targetY - state.scaleY) * math.min(1, dt * 8)

                        if math.abs(state.scaleY - 1.0) < 0.005 and state.popTimer > 0.6 then
                            state.isPopping = false
                        end
                    end

                elseif state.pressed then
                    targetX = baseScale * 0.9
                    targetY = baseScale * 0.9
                    state.scaleX = state.scaleX + (targetX - state.scaleX) * math.min(1, dt * 20)
                    state.scaleY = state.scaleY + (targetY - state.scaleY) * math.min(1, dt * 20)

                    state.pressTimer = (state.pressTimer or 0) + dt
                    if state.pressTimer > 0.1 then
                        state.pressed = false
                        state.pressTimer = 0
                    end
                elseif hoveredIcon == id and state.revealed ~= false then -- Only hover if revealed
                    targetX = baseScale * 1.15
                    targetY = baseScale * 1.15
                    state.scaleX = state.scaleX + (targetX - state.scaleX) * math.min(1, dt * 12)
                    state.scaleY = state.scaleY + (targetY - state.scaleY) * math.min(1, dt * 12)
                else
                    targetX = baseScale
                    targetY = baseScale
                    state.scaleX = state.scaleX + (targetX - state.scaleX) * math.min(1, dt * 10)
                    state.scaleY = state.scaleY + (targetY - state.scaleY) * math.min(1, dt * 10)
                end
            end
        end
    end
end

function M.mousepressed(x, y, button)
    ensureUiSounds()
    if isSandbox and button == 2 and hoveredIcon and upgrades[hoveredIcon] and upgrades[hoveredIcon].maxed then
        local id = hoveredIcon
        local hadMaxHp = (upgrades.maxhp and upgrades.maxhp.maxed) and true or false
        upgrades[id].maxed = false

        if id == 'slotodds' then
            -- Cancel dependent upgrades and play reverse disappear
            if upgrades.maxunit then upgrades.maxunit.maxed = false end
            if upgrades.maxunit2 then upgrades.maxunit2.maxed = false end
            if upgrades.maxunit3 then upgrades.maxunit3.maxed = false end
            if upgrades.maxhp then upgrades.maxhp.maxed = false end
            if upgrades.maxhp2 then upgrades.maxhp2.maxed = false end
            if upgrades.noviceshield then upgrades.noviceshield.maxed = false end
            if upgrades.comebackspin then upgrades.comebackspin.maxed = false end
            if upgrades.gateheal then upgrades.gateheal.maxed = false end
            if upgrades.startgold then upgrades.startgold.maxed = false end
            if upgrades.startgold2 then upgrades.startgold2.maxed = false end
            if upgrades.comebackgold then upgrades.comebackgold.maxed = false end
            if upgrades.slotnudge then upgrades.slotnudge.maxed = false end
            if upgrades.preptime then upgrades.preptime.maxed = false end
            if upgrades.interest then upgrades.interest.maxed = false end
            if upgrades.preptime2 then upgrades.preptime2.maxed = false end
            if upgrades.preptimerdisabled then upgrades.preptimerdisabled.maxed = false end
            if upgrades.slotadvanced then upgrades.slotadvanced.maxed = false end
            if upgrades.slotadvanced2 then upgrades.slotadvanced2.maxed = false end
            if upgrades.slotadvanced3 then upgrades.slotadvanced3.maxed = false end
            if upgrades.slotrare then upgrades.slotrare.maxed = false end
            if upgrades.corereroll then upgrades.corereroll.maxed = false end
            if upgrades.firstcorespin then upgrades.firstcorespin.maxed = false end
            if upgrades.firstcoreuncommon then upgrades.firstcoreuncommon.maxed = false end
            if upgrades.shopreroll then upgrades.shopreroll.maxed = false end
            if upgrades.iteminventory then upgrades.iteminventory.maxed = false end
            if upgrades.itemrefund then upgrades.itemrefund.maxed = false end
            if upgrades.iteminventory2 then upgrades.iteminventory2.maxed = false end
            if upgrades.itemresearch then upgrades.itemresearch.maxed = false end
            if upgrades.shoppin then upgrades.shoppin.maxed = false end
            startDisappear(getIconState('maxunit'))
            startDisappear(getIconState('maxunit2'))
            startDisappear(getIconState('maxunit3'))
            startDisappear(getIconState('maxhp'))
            startDisappear(getIconState('maxhp2'))
            startDisappear(getIconState('noviceshield'))
            startDisappear(getIconState('comebackspin'))
            startDisappear(getIconState('gateheal'))
            startDisappear(getIconState('startgold'))
            startDisappear(getIconState('startgold2'))
            startDisappear(getIconState('comebackgold'))
            startDisappear(getIconState('slotnudge'))
            startDisappear(getIconState('preptime'))
            startDisappear(getIconState('interest'))
            startDisappear(getIconState('preptime2'))
            startDisappear(getIconState('preptimerdisabled'))
            startDisappear(getIconState('slotadvanced'))
            startDisappear(getIconState('slotadvanced2'))
            startDisappear(getIconState('slotadvanced3'))
            startDisappear(getIconState('slotrare'))
            startDisappear(getIconState('corereroll'))
            startDisappear(getIconState('firstcorespin'))
            startDisappear(getIconState('firstcoreuncommon'))
            startDisappear(getIconState('shopreroll'))
            startDisappear(getIconState('iteminventory'))
            startDisappear(getIconState('itemrefund'))
            startDisappear(getIconState('iteminventory2'))
            startDisappear(getIconState('itemresearch'))
            startDisappear(getIconState('shoppin'))
        elseif id == 'slotadvanced' then
            if upgrades.slotadvanced2 then upgrades.slotadvanced2.maxed = false end
            if upgrades.slotadvanced3 then upgrades.slotadvanced3.maxed = false end
            if upgrades.slotrare then upgrades.slotrare.maxed = false end
            if upgrades.corereroll then upgrades.corereroll.maxed = false end
            if upgrades.firstcorespin then upgrades.firstcorespin.maxed = false end
            if upgrades.firstcoreuncommon then upgrades.firstcoreuncommon.maxed = false end
            if upgrades.shopreroll then upgrades.shopreroll.maxed = false end
            if upgrades.iteminventory then upgrades.iteminventory.maxed = false end
            if upgrades.itemrefund then upgrades.itemrefund.maxed = false end
            if upgrades.iteminventory2 then upgrades.iteminventory2.maxed = false end
            if upgrades.itemresearch then upgrades.itemresearch.maxed = false end
            if upgrades.shoppin then upgrades.shoppin.maxed = false end
            startDisappear(getIconState('slotadvanced2'))
            startDisappear(getIconState('slotadvanced3'))
            startDisappear(getIconState('slotrare'))
            startDisappear(getIconState('corereroll'))
            startDisappear(getIconState('firstcorespin'))
            startDisappear(getIconState('firstcoreuncommon'))
            startDisappear(getIconState('shopreroll'))
            startDisappear(getIconState('iteminventory'))
            startDisappear(getIconState('itemrefund'))
            startDisappear(getIconState('iteminventory2'))
            startDisappear(getIconState('itemresearch'))
            startDisappear(getIconState('shoppin'))
        elseif id == 'corereroll' then
            if upgrades.firstcorespin then upgrades.firstcorespin.maxed = false end
            if upgrades.firstcoreuncommon then upgrades.firstcoreuncommon.maxed = false end
            startDisappear(getIconState('firstcorespin'))
            startDisappear(getIconState('firstcoreuncommon'))
        elseif id == 'firstcorespin' then
            if upgrades.firstcoreuncommon then upgrades.firstcoreuncommon.maxed = false end
            startDisappear(getIconState('firstcoreuncommon'))
        elseif id == 'shopreroll' then
            if upgrades.iteminventory then upgrades.iteminventory.maxed = false end
            if upgrades.itemrefund then upgrades.itemrefund.maxed = false end
            if upgrades.iteminventory2 then upgrades.iteminventory2.maxed = false end
            if upgrades.itemresearch then upgrades.itemresearch.maxed = false end
            if upgrades.shoppin then upgrades.shoppin.maxed = false end
            startDisappear(getIconState('iteminventory'))
            startDisappear(getIconState('itemrefund'))
            startDisappear(getIconState('iteminventory2'))
            startDisappear(getIconState('itemresearch'))
            startDisappear(getIconState('shoppin'))
        elseif id == 'iteminventory' then
            if upgrades.itemrefund then upgrades.itemrefund.maxed = false end
            if upgrades.iteminventory2 then upgrades.iteminventory2.maxed = false end
            startDisappear(getIconState('itemrefund'))
            startDisappear(getIconState('iteminventory2'))
        elseif id == 'slotadvanced2' then
            if upgrades.slotadvanced3 then upgrades.slotadvanced3.maxed = false end
            if upgrades.slotrare then upgrades.slotrare.maxed = false end
            startDisappear(getIconState('slotadvanced3'))
            startDisappear(getIconState('slotrare'))
        elseif id == 'slotadvanced3' then
            if upgrades.slotrare then upgrades.slotrare.maxed = false end
            startDisappear(getIconState('slotrare'))
        elseif id == 'maxhp' then
            if upgrades.noviceshield then upgrades.noviceshield.maxed = false end
            if upgrades.comebackspin then upgrades.comebackspin.maxed = false end
            if upgrades.gateheal then upgrades.gateheal.maxed = false end
            if upgrades.startgold then upgrades.startgold.maxed = false end
            if upgrades.startgold2 then upgrades.startgold2.maxed = false end
            if upgrades.comebackgold then upgrades.comebackgold.maxed = false end
            if upgrades.maxhp2 then upgrades.maxhp2.maxed = false end
            startDisappear(getIconState('noviceshield'))
            startDisappear(getIconState('comebackspin'))
            startDisappear(getIconState('gateheal'))
            startDisappear(getIconState('startgold'))
            startDisappear(getIconState('startgold2'))
            startDisappear(getIconState('comebackgold'))
            startDisappear(getIconState('maxhp2'))
        elseif id == 'noviceshield' then
            if upgrades.comebackspin then upgrades.comebackspin.maxed = false end
            if upgrades.gateheal then upgrades.gateheal.maxed = false end
            startDisappear(getIconState('comebackspin'))
            startDisappear(getIconState('gateheal'))
        elseif id == 'comebackspin' then
            if upgrades.gateheal then upgrades.gateheal.maxed = false end
            startDisappear(getIconState('gateheal'))
        elseif id == 'startgold' then
            if upgrades.comebackgold then upgrades.comebackgold.maxed = false end
            if upgrades.startgold2 then upgrades.startgold2.maxed = false end
            if upgrades.maxhp2 then upgrades.maxhp2.maxed = false end
            startDisappear(getIconState('comebackgold'))
            startDisappear(getIconState('startgold2'))
            startDisappear(getIconState('maxhp2'))
        elseif id == 'comebackgold' then
            if upgrades.maxhp2 then upgrades.maxhp2.maxed = false end
            startDisappear(getIconState('maxhp2'))
        elseif id == 'maxunit' then
            if upgrades.maxunit2 then upgrades.maxunit2.maxed = false end
            if upgrades.maxunit3 then upgrades.maxunit3.maxed = false end
            if upgrades.slotnudge then upgrades.slotnudge.maxed = false end
            if upgrades.preptime then upgrades.preptime.maxed = false end
            if upgrades.interest then upgrades.interest.maxed = false end
            if upgrades.preptime2 then upgrades.preptime2.maxed = false end
            if upgrades.preptimerdisabled then upgrades.preptimerdisabled.maxed = false end
            startDisappear(getIconState('slotnudge'))
            startDisappear(getIconState('maxunit2'))
            startDisappear(getIconState('maxunit3'))
            startDisappear(getIconState('preptime'))
            startDisappear(getIconState('interest'))
            startDisappear(getIconState('preptime2'))
            startDisappear(getIconState('preptimerdisabled'))
        elseif id == 'maxunit2' then
            if upgrades.maxunit3 then upgrades.maxunit3.maxed = false end
            startDisappear(getIconState('maxunit3'))
        elseif id == 'preptime' then
            if upgrades.interest then upgrades.interest.maxed = false end
            if upgrades.preptime2 then upgrades.preptime2.maxed = false end
            if upgrades.preptimerdisabled then upgrades.preptimerdisabled.maxed = false end
            startDisappear(getIconState('interest'))
            startDisappear(getIconState('preptime2'))
            startDisappear(getIconState('preptimerdisabled'))
        elseif id == 'preptime2' then
            if upgrades.preptimerdisabled then upgrades.preptimerdisabled.maxed = false end
            startDisappear(getIconState('preptimerdisabled'))
        end

        M.applyUpgradeEffects()
        if id == 'maxhp' or (id == 'slotodds' and hadMaxHp) then
            return {action = 'downgrade_maxhp'}
        end
        return
    end
    if button == 1 then
        -- Check Back Button
        if backButtonState and backButtonState.rect then
            local r = backButtonState.rect
            if x >= r.x and x <= r.x + r.w and y >= r.y and y <= r.y + r.h then
                if uiClickSound then
                    if uiClickSound:isPlaying() then uiClickSound:stop() end
                    uiClickSound:play()
                end
                backButtonState.pressed = true
                pendingAction = 'back'
                pendingTimer = 0.15
                return nil
            end
        end

        -- Check click on icon
        if hoveredIcon and upgrades[hoveredIcon] then
            local id = hoveredIcon
            local data = upgrades[id]
            local state = getIconState(id)

            -- Prevent clicking if not revealed (for maxunit)
            if state.revealed == false then return end

            local originiteAmount = mainMenu.getOriginiteAmount and mainMenu.getOriginiteAmount() or 0
            local canAfford = meetsPurchaseRequirement(id) and originiteAmount >= data.cost
            local isMaxed = data.maxed or false

            if not canAfford and not isMaxed then
                -- Shake effect
                state.shakeT = 0.3
                state.shakeDur = 0.4
                state.shakeAmp = 2
            elseif not isMaxed then
                -- Try to purchase
                if mainMenu.spendOriginite(data.cost) then
                    -- IMPACT!
                    -- 1. Instant Deep Squish (The "Press")
                    -- Wide and Short (Squash) - Reduced intensity
                    state.scaleX = 1.2
                    state.scaleY = 0.8

                    -- 2. Trigger a "Pop" animation that overrides normal hover scaling for a moment
                    state.popTimer = 0.0 -- Reset timer
                    state.isPopping = true

                    -- Flash
                    state.flashT = 0.2 -- 200ms white flash

                    -- Mark as maxed
                    data.maxed = true
                    M.applyUpgradeEffects()
                    -- Apply upgrade effects immediately
                    if id == 'slotodds' then
                        local saState = getIconState('slotadvanced')
                        saState.revealed = false
                        saState.unlockLineProgress = 0
                        saState.isAppearing = false
                        saState.appearTimer = 0
                        saState.scaleX = 0
                        saState.scaleY = 0
                        local sa2State = getIconState('slotadvanced2')
                        sa2State.revealed = false
                        sa2State.unlockLineProgress = 0
                        sa2State.isAppearing = false
                        sa2State.appearTimer = 0
                        sa2State.scaleX = 0
                        sa2State.scaleY = 0
                        local crState = getIconState('corereroll')
                        crState.revealed = false
                        crState.unlockLineProgress = 0
                        crState.isAppearing = false
                        crState.appearTimer = 0
                        crState.scaleX = 0
                        crState.scaleY = 0
                        local fcsState = getIconState('firstcorespin')
                        fcsState.revealed = false
                        fcsState.unlockLineProgress = 0
                        fcsState.isAppearing = false
                        fcsState.appearTimer = 0
                        fcsState.scaleX = 0
                        fcsState.scaleY = 0
                        local fcuState = getIconState('firstcoreuncommon')
                        fcuState.revealed = false
                        fcuState.unlockLineProgress = 0
                        fcuState.isAppearing = false
                        fcuState.appearTimer = 0
                        fcuState.scaleX = 0
                        fcuState.scaleY = 0
                        local shrState = getIconState('shopreroll')
                        shrState.revealed = false
                        shrState.unlockLineProgress = 0
                        shrState.isAppearing = false
                        shrState.appearTimer = 0
                        shrState.scaleX = 0
                        shrState.scaleY = 0
                        local iiState = getIconState('iteminventory')
                        iiState.revealed = false
                        iiState.unlockLineProgress = 0
                        iiState.isAppearing = false
                        iiState.appearTimer = 0
                        iiState.scaleX = 0
                        iiState.scaleY = 0
                        local irState = getIconState('itemrefund')
                        irState.revealed = false
                        irState.unlockLineProgress = 0
                        irState.isAppearing = false
                        irState.appearTimer = 0
                        irState.scaleX = 0
                        irState.scaleY = 0
                        local ii2State = getIconState('iteminventory2')
                        ii2State.revealed = false
                        ii2State.unlockLineProgress = 0
                        ii2State.isAppearing = false
                        ii2State.appearTimer = 0
                        ii2State.scaleX = 0
                        ii2State.scaleY = 0
                        local iresState = getIconState('itemresearch')
                        iresState.revealed = false
                        iresState.unlockLineProgress = 0
                        iresState.isAppearing = false
                        iresState.appearTimer = 0
                        iresState.scaleX = 0
                        iresState.scaleY = 0
                        local spState = getIconState('shoppin')
                        spState.revealed = false
                        spState.unlockLineProgress = 0
                        spState.isAppearing = false
                        spState.appearTimer = 0
                        spState.scaleX = 0
                        spState.scaleY = 0
                        local sa3State = getIconState('slotadvanced3')
                        sa3State.revealed = false
                        sa3State.unlockLineProgress = 0
                        sa3State.isAppearing = false
                        sa3State.appearTimer = 0
                        sa3State.scaleX = 0
                        sa3State.scaleY = 0
                        local srState = getIconState('slotrare')
                        srState.revealed = false
                        srState.unlockLineProgress = 0
                        srState.isAppearing = false
                        srState.appearTimer = 0
                        srState.scaleX = 0
                        srState.scaleY = 0
                        local ptState = getIconState('preptime')
                        ptState.revealed = false
                        ptState.unlockLineProgress = 0
                        ptState.isAppearing = false
                        ptState.appearTimer = 0
                        ptState.scaleX = 0
                        ptState.scaleY = 0
                        local inState = getIconState('interest')
                        inState.revealed = false
                        inState.unlockLineProgress = 0
                        inState.isAppearing = false
                        inState.appearTimer = 0
                        inState.scaleX = 0
                        inState.scaleY = 0
                        local pt2State = getIconState('preptime2')
                        pt2State.revealed = false
                        pt2State.unlockLineProgress = 0
                        pt2State.isAppearing = false
                        pt2State.appearTimer = 0
                        pt2State.scaleX = 0
                        pt2State.scaleY = 0
                        local ptdState = getIconState('preptimerdisabled')
                        ptdState.revealed = false
                        ptdState.unlockLineProgress = 0
                        ptdState.isAppearing = false
                        ptdState.appearTimer = 0
                        ptdState.scaleX = 0
                        ptdState.scaleY = 0
                        local mh2State = getIconState('maxhp2')
                        mh2State.revealed = false
                        mh2State.unlockLineProgress = 0
                        mh2State.isAppearing = false
                        mh2State.appearTimer = 0
                        mh2State.scaleX = 0
                        mh2State.scaleY = 0
                    elseif id == 'slotadvanced' then
                        local sa2State = getIconState('slotadvanced2')
                        sa2State.revealed = false
                        sa2State.unlockLineProgress = 0
                        sa2State.isAppearing = false
                        sa2State.appearTimer = 0
                        sa2State.scaleX = 0
                        sa2State.scaleY = 0
                        local crState = getIconState('corereroll')
                        crState.revealed = false
                        crState.unlockLineProgress = 0
                        crState.isAppearing = false
                        crState.appearTimer = 0
                        crState.scaleX = 0
                        crState.scaleY = 0
                        local fcsState = getIconState('firstcorespin')
                        fcsState.revealed = false
                        fcsState.unlockLineProgress = 0
                        fcsState.isAppearing = false
                        fcsState.appearTimer = 0
                        fcsState.scaleX = 0
                        fcsState.scaleY = 0
                        local fcuState = getIconState('firstcoreuncommon')
                        fcuState.revealed = false
                        fcuState.unlockLineProgress = 0
                        fcuState.isAppearing = false
                        fcuState.appearTimer = 0
                        fcuState.scaleX = 0
                        fcuState.scaleY = 0
                        local shrState = getIconState('shopreroll')
                        shrState.revealed = false
                        shrState.unlockLineProgress = 0
                        shrState.isAppearing = false
                        shrState.appearTimer = 0
                        shrState.scaleX = 0
                        shrState.scaleY = 0
                        local iiState = getIconState('iteminventory')
                        iiState.revealed = false
                        iiState.unlockLineProgress = 0
                        iiState.isAppearing = false
                        iiState.appearTimer = 0
                        iiState.scaleX = 0
                        iiState.scaleY = 0
                        local irState = getIconState('itemrefund')
                        irState.revealed = false
                        irState.unlockLineProgress = 0
                        irState.isAppearing = false
                        irState.appearTimer = 0
                        irState.scaleX = 0
                        irState.scaleY = 0
                        local ii2State = getIconState('iteminventory2')
                        ii2State.revealed = false
                        ii2State.unlockLineProgress = 0
                        ii2State.isAppearing = false
                        ii2State.appearTimer = 0
                        ii2State.scaleX = 0
                        ii2State.scaleY = 0
                        local iresState = getIconState('itemresearch')
                        iresState.revealed = false
                        iresState.unlockLineProgress = 0
                        iresState.isAppearing = false
                        iresState.appearTimer = 0
                        iresState.scaleX = 0
                        iresState.scaleY = 0
                        local spState = getIconState('shoppin')
                        spState.revealed = false
                        spState.unlockLineProgress = 0
                        spState.isAppearing = false
                        spState.appearTimer = 0
                        spState.scaleX = 0
                        spState.scaleY = 0
                        local sa3State = getIconState('slotadvanced3')
                        sa3State.revealed = false
                        sa3State.unlockLineProgress = 0
                        sa3State.isAppearing = false
                        sa3State.appearTimer = 0
                        sa3State.scaleX = 0
                        sa3State.scaleY = 0
                        local srState = getIconState('slotrare')
                        srState.revealed = false
                        srState.unlockLineProgress = 0
                        srState.isAppearing = false
                        srState.appearTimer = 0
                        srState.scaleX = 0
                        srState.scaleY = 0
                    elseif id == 'iteminventory' then
                        local irState = getIconState('itemrefund')
                        irState.revealed = false
                        irState.unlockLineProgress = 0
                        irState.isAppearing = false
                        irState.appearTimer = 0
                        irState.scaleX = 0
                        irState.scaleY = 0
                        local ii2State = getIconState('iteminventory2')
                        ii2State.revealed = false
                        ii2State.unlockLineProgress = 0
                        ii2State.isAppearing = false
                        ii2State.appearTimer = 0
                        ii2State.scaleX = 0
                        ii2State.scaleY = 0
                    elseif id == 'slotadvanced2' then
                        local sa3State = getIconState('slotadvanced3')
                        sa3State.revealed = false
                        sa3State.unlockLineProgress = 0
                        sa3State.isAppearing = false
                        sa3State.appearTimer = 0
                        sa3State.scaleX = 0
                        sa3State.scaleY = 0
                        local srState = getIconState('slotrare')
                        srState.revealed = false
                        srState.unlockLineProgress = 0
                        srState.isAppearing = false
                        srState.appearTimer = 0
                        srState.scaleX = 0
                        srState.scaleY = 0
                    elseif id == 'slotadvanced3' then
                        local srState = getIconState('slotrare')
                        srState.revealed = false
                        srState.unlockLineProgress = 0
                        srState.isAppearing = false
                        srState.appearTimer = 0
                        srState.scaleX = 0
                        srState.scaleY = 0
                    elseif id == 'maxhp' then
                        local nsState = getIconState('noviceshield')
                        nsState.revealed = false
                        nsState.unlockLineProgress = 0
                        nsState.isAppearing = false
                        nsState.appearTimer = 0
                        nsState.scaleX = 0
                        nsState.scaleY = 0
                        local sgState = getIconState('startgold')
                        sgState.revealed = false
                        sgState.unlockLineProgress = 0
                        sgState.isAppearing = false
                        sgState.appearTimer = 0
                        sgState.scaleX = 0
                        sgState.scaleY = 0
                    elseif id == 'noviceshield' then
                        local cbState = getIconState('comebackspin')
                        cbState.revealed = false
                        cbState.unlockLineProgress = 0
                        cbState.isAppearing = false
                        cbState.appearTimer = 0
                        cbState.scaleX = 0
                        cbState.scaleY = 0
                    elseif id == 'startgold' then
                        local cgState = getIconState('comebackgold')
                        cgState.revealed = false
                        cgState.unlockLineProgress = 0
                        cgState.isAppearing = false
                        cgState.appearTimer = 0
                        cgState.scaleX = 0
                        cgState.scaleY = 0
                        local sg2State = getIconState('startgold2')
                        sg2State.revealed = false
                        sg2State.unlockLineProgress = 0
                        sg2State.isAppearing = false
                        sg2State.appearTimer = 0
                        sg2State.scaleX = 0
                        sg2State.scaleY = 0
                        local mh2State = getIconState('maxhp2')
                        mh2State.revealed = false
                        mh2State.unlockLineProgress = 0
                        mh2State.isAppearing = false
                        mh2State.appearTimer = 0
                        mh2State.scaleX = 0
                        mh2State.scaleY = 0
                    elseif id == 'comebackgold' then
                        local mh2State = getIconState('maxhp2')
                        mh2State.revealed = false
                        mh2State.unlockLineProgress = 0
                        mh2State.isAppearing = false
                        mh2State.appearTimer = 0
                        mh2State.scaleX = 0
                        mh2State.scaleY = 0
                    elseif id == 'comebackspin' then
                        local ghState = getIconState('gateheal')
                        ghState.revealed = false
                        ghState.unlockLineProgress = 0
                        ghState.isAppearing = false
                        ghState.appearTimer = 0
                        ghState.scaleX = 0
                        ghState.scaleY = 0
                    elseif id == 'maxunit' then
                        local mu2State = getIconState('maxunit2')
                        mu2State.revealed = false
                        mu2State.unlockLineProgress = 0
                        mu2State.isAppearing = false
                        mu2State.appearTimer = 0
                        mu2State.scaleX = 0
                        mu2State.scaleY = 0
                        local mu3State = getIconState('maxunit3')
                        mu3State.revealed = false
                        mu3State.unlockLineProgress = 0
                        mu3State.isAppearing = false
                        mu3State.appearTimer = 0
                        mu3State.scaleX = 0
                        mu3State.scaleY = 0
                        local snState = getIconState('slotnudge')
                        snState.revealed = false
                        snState.unlockLineProgress = 0
                        snState.isAppearing = false
                        snState.appearTimer = 0
                        snState.scaleX = 0
                        snState.scaleY = 0
                        local ptState = getIconState('preptime')
                        ptState.revealed = false
                        ptState.unlockLineProgress = 0
                        ptState.isAppearing = false
                        ptState.appearTimer = 0
                        ptState.scaleX = 0
                        ptState.scaleY = 0
                        local ptdState = getIconState('preptimerdisabled')
                        ptdState.revealed = false
                        ptdState.unlockLineProgress = 0
                        ptdState.isAppearing = false
                        ptdState.appearTimer = 0
                        ptdState.scaleX = 0
                        ptdState.scaleY = 0
                    elseif id == 'maxunit2' then
                        local mu3State = getIconState('maxunit3')
                        mu3State.revealed = false
                        mu3State.unlockLineProgress = 0
                        mu3State.isAppearing = false
                        mu3State.appearTimer = 0
                        mu3State.scaleX = 0
                        mu3State.scaleY = 0
                    elseif id == 'preptime' then
                        local inState = getIconState('interest')
                        inState.revealed = false
                        inState.unlockLineProgress = 0
                        inState.isAppearing = false
                        inState.appearTimer = 0
                        inState.scaleX = 0
                        inState.scaleY = 0
                        local pt2State = getIconState('preptime2')
                        pt2State.revealed = false
                        pt2State.unlockLineProgress = 0
                        pt2State.isAppearing = false
                        pt2State.appearTimer = 0
                        pt2State.scaleX = 0
                        pt2State.scaleY = 0
                        local ptdState = getIconState('preptimerdisabled')
                        ptdState.revealed = false
                        ptdState.unlockLineProgress = 0
                        ptdState.isAppearing = false
                        ptdState.appearTimer = 0
                        ptdState.scaleX = 0
                        ptdState.scaleY = 0
                    elseif id == 'preptime2' then
                        local ptdState = getIconState('preptimerdisabled')
                        ptdState.revealed = false
                        ptdState.unlockLineProgress = 0
                        ptdState.isAppearing = false
                        ptdState.appearTimer = 0
                        ptdState.scaleX = 0
                        ptdState.scaleY = 0
                    end
                    -- Return action if needed
                    return {action = 'upgrade_' .. id}
                end
            end
        end
    end

    if button == 1 and isSandbox then
        if sandboxButtons.plus then
            local b = sandboxButtons.plus
            if x >= b.x and x <= b.x + b.w and y >= b.y and y <= b.y + b.h then
                return {action = 'add_originite', amount = 10}
            end
        end
        if sandboxButtons.minus then
            local b = sandboxButtons.minus
            if x >= b.x and x <= b.x + b.w and y >= b.y and y <= b.y + b.h then
                return {action = 'add_originite', amount = -10}
            end
        end
    end

    if button == 2 then -- Right click
        isDragging = true
        dragStartX = x
        dragStartY = y
        lastCamX = camX
        lastCamY = camY
    end
end

function M.keypressed(key)
    if key == 'f2' then
        isSandbox = not isSandbox
        return
    end
    if key == 'escape' then
        return 'back'
    end
    return nil
end

function M.mousereleased(x, y, button)
    if button == 1 then
        if backButtonState then backButtonState.pressed = false end
    end
    if button == 2 then
        isDragging = false
    end
end

function M.mousemoved(x, y, dx, dy)
    if isDragging then
        local targetX = lastCamX + (x - dragStartX)
        local targetY = lastCamY + (y - dragStartY)

        -- Clamp to World Bounds
        local limitY = 190 -- Increased to allow seeing more void vertically (matching side margins)
        local limitX = 50 -- Restrict horizontal movement more (since screen is wide)

        if targetX > limitX then targetX = limitX end
        if targetX < -limitX then targetX = -limitX end
        if targetY > limitY then targetY = limitY end
        if targetY < -limitY then targetY = -limitY end

        camX = targetX
        camY = targetY
    end
end

function M.getBattleSpeedMultiplier()
    return 1.0
end

function M.getSpinLuckForceWinProb()
    return 0.0
end

function M.getSpinLuckSuppressDelta()
    return 0.0
end

function M.getMaxUnitBonus()
    if upgrades.maxunit3 and upgrades.maxunit3.maxed then
        return 3
    end
    if upgrades.maxunit2 and upgrades.maxunit2.maxed then
        return 2
    end
    if upgrades.maxunit.maxed then
        return 1
    end
    return 0
end

function M.getBaseHPBonus()
    if upgrades.maxhp2 and upgrades.maxhp2.maxed then
        return 2
    end
    if upgrades.maxhp and upgrades.maxhp.maxed then
        return 1
    end
    return 0
end

function M.getEarlyBaseShieldEnabled()
    return (upgrades.noviceshield and upgrades.noviceshield.maxed) == true
end

function M.getStartGoldBonus()
    if upgrades.startgold2 and upgrades.startgold2.maxed then
        return 100
    end
    return (upgrades.startgold and upgrades.startgold.maxed) and 50 or 0
end

function M.getComebackGuaranteedSpinEnabled()
    return (upgrades.comebackspin and upgrades.comebackspin.maxed) == true
end

function M.getGateRecoveryEnabled()
    return (upgrades.gateheal and upgrades.gateheal.maxed) == true
end

function M.getComebackGoldBonus()
    return (upgrades.comebackgold and upgrades.comebackgold.maxed) and 100 or 0
end

function M.getNudgeEnabled()
    return true
end

function M.getNudgeMissDiscountEnabled()
    return (upgrades.slotnudge and upgrades.slotnudge.maxed) == true
end

function M.getPrepTimeBonusSec()
    if upgrades.preptime2 and upgrades.preptime2.maxed then
        return 20
    end
    return (upgrades.preptime and upgrades.preptime.maxed) and 10 or 0
end

function M.isPrepTimerDisabled()
    return (upgrades.preptimerdisabled and upgrades.preptimerdisabled.maxed) == true
end

function M.getMaxInterestBonus()
    return (upgrades.interest and upgrades.interest.maxed) and 50 or 0
end

function M.getCoreFreeRerollBonus()
    return (upgrades.corereroll and upgrades.corereroll.maxed) and 1 or 0
end

function M.getFirstCoreSpinReqDelta()
    return (upgrades.firstcorespin and upgrades.firstcorespin.maxed) and -1 or 0
end

function M.getFirstCoreUncommonGuarantee()
    return (upgrades.firstcoreuncommon and upgrades.firstcoreuncommon.maxed) and 1 or 0
end

function M.getShopFirstRerollDiscount()
    return (upgrades.shopreroll and upgrades.shopreroll.maxed) and 1 or 0
end

function M.getItemInventoryAdd()
    if upgrades.iteminventory2 and upgrades.iteminventory2.maxed then
        return 2
    end
    return (upgrades.iteminventory and upgrades.iteminventory.maxed) and 1 or 0
end

function M.getItemRefundRate()
    return (upgrades.itemrefund and upgrades.itemrefund.maxed) and 0.8 or 0.5
end

function M.getItemResearchTier()
    return (upgrades.itemresearch and upgrades.itemresearch.maxed) and 1 or 0
end

function M.getShopPinCount()
    return (upgrades.shoppin and upgrades.shoppin.maxed) and 1 or 0
end

return M
