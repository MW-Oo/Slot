local constants = require('src.data.constants')
local uiModule = require('src.ui.config')
local lang = require('src.data.language')
local FontResolver = require('src.data.font_resolver')
local M = {}

-- Store reference to initialized UI config (set by setUI)
local uiConfig = nil
local uiAssets = nil
local menuFont = nil
local originiteFont = nil
local CHINESE_FONT_PATH = 'src/data/font/Chinese/arkpixel10.ttf'
local CHINESE_MENU_FONT_SIZE = 10
local CHINESE_TTF_HINTING = 'normal'

function M.setUI(ui)
    uiConfig = ui
end

function M.setAssets(assets)
    uiAssets = assets
end

function M.reloadFonts()
    if not (love and love.graphics and love.graphics.newFont) then return end
    local function loadMenuFont(path)
        if type(path) ~= 'string' or path == '' or not love.filesystem.getInfo(path) then
            return false, 'missing font'
        end
        local lower = tostring(path):lower()
        if lower:match('%.ttf$') or lower:match('%.otf$') then
            return pcall(love.graphics.newFont, path, CHINESE_MENU_FONT_SIZE, CHINESE_TTF_HINTING)
        end
        return pcall(love.graphics.newFont, path)
    end

    local function loadExactFont(path)
        if type(path) ~= 'string' or path == '' or not love.filesystem.getInfo(path) then
            return nil
        end
        local ok, font = loadMenuFont(path)
        if ok and font then
            font:setFilter('nearest', 'nearest')
            return font
        end
        return nil
    end

    local menuFontPath = ((_G.currentGameLang or 'ko') == 'zh') and CHINESE_FONT_PATH
        or FontResolver.resolve('src/data/font/Galmuri9WS.fnt')
    local okFont, mFont = loadMenuFont(menuFontPath)
    if okFont and mFont then
        mFont:setFilter('nearest', 'nearest')
        if (_G.currentGameLang or 'ko') == 'zh' and _G.registerChineseShadowFont then
            _G.registerChineseShadowFont(mFont)
        end
        if (_G.currentGameLang or 'ko') == 'zh' and _G.registerChineseLatinFallbackFont then
            local fallbackPath = _G.resolveChineseLatinFallbackPath and _G.resolveChineseLatinFallbackPath('src/data/font/Galmuri9WS.fnt') or 'src/data/font/Galmuri9WS.fnt'
            _G.registerChineseLatinFallbackFont(mFont, loadExactFont(fallbackPath))
        end
        menuFont = mFont
    end

    local originiteFontPath = ((_G.currentGameLang or 'ko') == 'zh') and CHINESE_FONT_PATH
        or FontResolver.resolve('src/data/font/Galmuri9WSLine.fnt')
    local okOFont, oFont = loadMenuFont(originiteFontPath)
    if okOFont and oFont then
        oFont:setFilter('nearest', 'nearest')
        if (_G.currentGameLang or 'ko') == 'zh' and _G.registerChineseShadowFont then
            _G.registerChineseShadowFont(oFont)
        end
        if _G.maybeRegisterSLineTtfTextEffect then
            _G.maybeRegisterSLineTtfTextEffect(oFont, 'src/data/font/Galmuri9WSLine.fnt', originiteFontPath, _G.currentGameLang or 'ko')
        end
        if (_G.currentGameLang or 'ko') == 'zh' and _G.registerChineseLatinFallbackFont then
            local fallbackPath = _G.resolveChineseLatinFallbackPath and _G.resolveChineseLatinFallbackPath('src/data/font/Galmuri9WSLine.fnt') or 'src/data/font/Galmuri9WSLine.fnt'
            _G.registerChineseLatinFallbackFont(oFont, loadExactFont(fallbackPath))
        end
        originiteFont = oFont
    end
end

local layers = {}
local logoImg = nil
local collectionIcon = nil
local collectionIconOpen = nil
local achievementIcon = nil
local achievementIconOpen = nil
local lockIcon = nil
local upgradeIcon = nil
local originiteIcon = nil
local originiteAmount = 0
local displayOriginite = 0 -- For rolling animation
local menuButtonImg = nil
local menuPlayButtonImg = nil -- Play row only (replaces menubutton + label text)
local menuOptionButtonImg = nil -- Settings row only (optionbutton.png)
local menuQuitButtonImg = nil -- Exit row only (quitbutton.png)
local menuButtonBackgroundImg = nil
local menuHoverSound = nil
local menuClickSound = nil
local stageUnlockSound = nil

local function playStageWindowDropSfx()
    local s = uiAssets and uiAssets.audio and uiAssets.audio.woodDrop
    if not s then return end
    local baseVol = (uiConfig and uiConfig.menuSettings and uiConfig.menuSettings.sfxVolume) or 1.0
    local baseGain = (uiAssets and uiAssets.audioBaseGain and uiAssets.audioBaseGain.woodDrop) or 1.0
    if s.setVolume then s:setVolume(baseVol * baseGain) end
    if s.isPlaying and s:isPlaying() then s:stop() end
    s:play()
end

local function playStageWindowUpSfx()
    local s = uiAssets and uiAssets.audio and uiAssets.audio.woodDropUp
    if not s then return end
    local baseVol = (uiConfig and uiConfig.menuSettings and uiConfig.menuSettings.sfxVolume) or 1.0
    local baseGain = (uiAssets and uiAssets.audioBaseGain and uiAssets.audioBaseGain.woodDropUp) or 1.0
    if s.setVolume then s:setVolume(baseVol * baseGain) end
    if s.isPlaying and s:isPlaying() then s:stop() end
    s:play()
end

-- Stage select overlay images (shown when Play is clicked)
local stageWindowImg = nil
local stageWindowRopeImg = nil
local titleBgImg = nil
local stage1TitleImg = nil
local stage2TitleImg = nil
local stageTitleImg = nil
local backButtonImg = nil
local stageCard1Img = nil
local stageCardHideImg = nil
local stageCard1Data = nil
local stageCardHideData = nil
local stageCardStage1Img = nil
local stageCardStage1Data = nil
local stageCardStage2Img = nil
local stageCardStage2Data = nil
local stageCardStage3Img = nil
local stageCardStage3Data = nil

-- Difficulty sprites
local difficultyEasyImg = nil
local difficultyNormalImg = nil
local difficultyHardImg = nil
local difficultyEasyData = nil
local difficultyNormalData = nil
local difficultyHardData = nil
local clearBronzeMedalImg = nil
local clearSilverMedalImg = nil
local clearGoldMedalImg = nil

-- Main menu BG: cloud shadow + vignette (right ∪ top halves; bottom-left quadrant forced clear)
local menuBgShadowShader = nil
local menuBgShadowShaderCode = [[
    extern number time;

    float hash(vec2 p) {
        return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
    }

    float noise(vec2 p) {
        vec2 i = floor(p);
        vec2 f = fract(p);
        f = f * f * (3.0 - 2.0 * f);
        return mix(mix(hash(i + vec2(0.0,0.0)), hash(i + vec2(1.0,0.0)), f.x),
                   mix(hash(i + vec2(0.0,1.0)), hash(i + vec2(1.0,1.0)), f.x), f.y);
    }

    float fbm(vec2 p) {
        float v = 0.0;
        float a = 0.5;
        for (int i = 0; i < 3; i++) {
            v += a * noise(p);
            p *= 2.0;
            a *= 0.5;
        }
        return v;
    }

    vec4 effect(vec4 color, Image texture, vec2 texture_coords, vec2 screen_coords) {
        vec4 texColor = Texel(texture, texture_coords);
        vec2 uv = screen_coords / love_ScreenSize.xy;

        // Right ∪ top halves (soft), then strip bottom-left quadrant so midline feather can't darken BL.
        float rightW = smoothstep(0.44, 0.56, uv.x);
        float topW = 1.0 - smoothstep(0.44, 0.56, uv.y);
        float unionMask = 1.0 - (1.0 - rightW) * (1.0 - topW);
        float bottomLeftOcc = (1.0 - smoothstep(0.46, 0.53, uv.x)) * smoothstep(0.47, 0.53, uv.y);
        float regionBlend = unionMask * (1.0 - bottomLeftOcc);

        vec2 cloudUV = screen_coords / 600.0;
        cloudUV.x += time * 0.03;
        cloudUV.y += time * 0.01;

        float n = fbm(cloudUV);
        float shadow = smoothstep(0.4, 0.7, n);

        vec3 shadowTint = vec3(0.9, 0.9, 1.0);
        vec3 sunTint = vec3(1.05, 1.02, 0.98);

        vec3 finalRGB = texColor.rgb;
        float shadowAmt = shadow * regionBlend;
        finalRGB = mix(finalRGB * sunTint, finalRGB * shadowTint * 0.7, shadowAmt);

        vec2 vigUV = uv - vec2(0.5, 0.5);
        float vig = 1.0 - smoothstep(0.5, 1.5, length(vigUV) * 1.2);
        finalRGB *= mix(1.0, vig, regionBlend);

        return vec4(finalRGB, texColor.a) * color;
    }
]]

local solidWhiteShader = nil
local solidWhiteShaderCode = [[
    extern number mixFactor;
    vec4 effect(vec4 color, Image tex, vec2 tc, vec2 sc) {
        vec4 texcolor = Texel(tex, tc);
        vec3 finalRGB = mix(texcolor.rgb, vec3(1.0, 1.0, 1.0), mixFactor);
        return vec4(finalRGB, texcolor.a) * color;
    }
]]

-- Mystic Shrouded shader for locked stages (film/mist effect)
local stageLockedShader = nil
local stageLockedShaderCode = [[
    extern number time;
    extern vec4 tintColor;

    float colorDist(vec3 c1, vec3 c2) {
        return length(c1 - c2);
    }

    vec4 effect(vec4 color, Image texture, vec2 texture_coords, vec2 screen_coords) {
        // 1. Get original pixel to enforce strict alpha mask boundary
        vec4 originalColor = Texel(texture, texture_coords);
        if (originalColor.a < 0.01) {
            return vec4(0.0);
        }

        // 2. Sample texture at native resolution for perfectly sharp, crisp pixel art
        vec4 texColor = Texel(texture, texture_coords);
        vec3 rgb = texColor.rgb;
        vec3 finalRGB = rgb;

        // 3. Pixel-perfect original color groups from stage2.png & stage3.png
        // Group 1: Sky & Pale Highlights (Stage 3 and Stage 2 cave background wall)
        vec3 sky1 = vec3(178.0/255.0, 165.0/255.0, 146.0/255.0); // B2A592
        vec3 sky2 = vec3(207.0/255.0, 192.0/255.0, 171.0/255.0); // CFC0AB
        vec3 sky3 = vec3(228.0/255.0, 204.0/255.0, 183.0/255.0); // E4CCB7
        vec3 sky4 = vec3(194.0/255.0, 174.0/255.0, 152.0/255.0); // C2AE98
        vec3 sky5 = vec3(55.0/255.0, 46.0/255.0, 63.0/255.0);    // 372E3F (Stage 2 dominant back wall)
        vec3 sky6 = vec3(30.0/255.0, 28.0/255.0, 46.0/255.0);    // 1E1C2E (Stage 2 dark back wall)

        // Group 2: Midtone Clay & Ground
        vec3 mid1 = vec3(203.0/255.0, 158.0/255.0, 114.0/255.0); // CB9E72
        vec3 mid2 = vec3(175.0/255.0, 133.0/255.0, 102.0/255.0); // AF8566
        vec3 mid3 = vec3(179.0/255.0, 116.0/255.0, 92.0/255.0);  // B3745C
        vec3 mid4 = vec3(161.0/255.0, 134.0/255.0, 116.0/255.0); // A18674

        // Group 3: Dark Shadows & Deep Rocks
        vec3 dark1 = vec3(108.0/255.0, 72.0/255.0, 69.0/255.0);  // 6C4845
        vec3 dark2 = vec3(134.0/255.0, 122.0/255.0, 112.0/255.0); // 867A70
        vec3 dark3 = vec3(137.0/255.0, 101.0/255.0, 86.0/255.0);  // 896556

        // 4. Mapped Target Colors (Ultra-Flat Achromatic Silhouette Swap)
        // Snaps all ground, rocks, shadows, and extra colors to a single flat charcoal black (#141414).
        // Only the sky is a slightly lighter stone gray (#212121), creating a beautiful flat silhouette relief.
        // This completely obliterates all internal visual shapes, making the stage totally unrecognizable!
        vec3 targetSky = vec3(0.13, 0.13, 0.13);   // #212121 (Slightly lighter dark-gray sky)
        vec3 targetMid = vec3(0.08, 0.08, 0.08);   // #141414 (Flat dark charcoal ground)
        vec3 targetDark = vec3(0.08, 0.08, 0.08);  // #141414 (Flat dark charcoal shadows)

        float thres = 0.09; // Matching threshold

        // Apply dynamic color swapping
        if (colorDist(rgb, sky1) < thres || colorDist(rgb, sky2) < thres || colorDist(rgb, sky3) < thres || colorDist(rgb, sky4) < thres || colorDist(rgb, sky5) < thres || colorDist(rgb, sky6) < thres) {
            finalRGB = targetSky;
        } else if (colorDist(rgb, mid1) < thres || colorDist(rgb, mid2) < thres || colorDist(rgb, mid3) < thres || colorDist(rgb, mid4) < thres) {
            finalRGB = targetMid;
        } else if (colorDist(rgb, dark1) < thres || colorDist(rgb, dark2) < thres || colorDist(rgb, dark3) < thres) {
            finalRGB = targetDark;
        } else {
            // Fallback blend for extra colors - snapped flat to the dark ground color to eliminate all detail
            finalRGB = targetMid;
        }

        // 5. Force 100% pure achromatic gray (eliminate any possible color leak/tint)
        float gray = (finalRGB.r + finalRGB.g + finalRGB.b) / 3.0;
        finalRGB = vec3(gray);

        // Prevent compiler optimization of uniforms and guarantee strict boundaries using pure achromatic additions
        float dummy = (tintColor.r + tintColor.g + tintColor.b) * 0.000001 + time * 0.0000001;
        finalRGB += vec3(dummy);

        return vec4(finalRGB, originalColor.a * color.a);
    }
]]

-- Ambient dust: one rect = one battlefield texel (×MENU_DUST_TEXEL_MUL). Glow = bigger footprint, same cell size.
local dust = {}
local MAX_DUST = 30
-- Draw menu motes chunkier than raw battlefield texels (virtual px multiplier).
local MENU_DUST_TEXEL_MUL = 2

function M.getOriginiteAmount()
    return originiteAmount
end

function M.setOriginiteAmount(amount)
    originiteAmount = amount or 0
    displayOriginite = originiteAmount -- Instant update to avoid rolling animation on load
end

function M.addOriginite(amount)
    originiteAmount = math.max(0, originiteAmount + (amount or 0))
    -- If adding (not spending), maybe instant update or animate? Let's animate.
end

local menuButtonData = nil
local menuPlayButtonData = nil
local menuOptionButtonData = nil
local menuQuitButtonData = nil
local loaded = false
local buttonCanvas = nil

-- Main menu stack: hit uses btn.rect only (0), or expand each side by MENU_MAIN_BTN_HIT_PAD virtual px
local MENU_MAIN_BTN_HIT_PAD = 0

local function menuMainButtonHit(btn, mx, my)
    if not btn.rect then return false end
    local p = MENU_MAIN_BTN_HIT_PAD
    local x = btn.rect.x - p
    local y = btn.rect.y - p
    local w = btn.rect.w + p * 2
    local h = btn.rect.h + p * 2
    return mx >= x and mx <= x + w and my >= y and my <= y + h
end

-- Among expanded hit boxes containing (mx,my), pick closest to rect center so only one menu row hovers.
local function menuMainButtonPickHoverIndex(buttons, mx, my)
    local bestI, bestDsq = nil, math.huge
    for i, btn in ipairs(buttons) do
        if menuMainButtonHit(btn, mx, my) then
            local r = btn.rect
            local cx = r.x + r.w * 0.5
            local cy = r.y + r.h * 0.5
            local dx, dy = mx - cx, my - cy
            local dsq = dx * dx + dy * dy
            if dsq < bestDsq then
                bestDsq = dsq
                bestI = i
            end
        end
    end
    return bestI
end

-- Bottom-corner menu widgets (upgrade / collection / achievement): icon + label, shared hover scale.
local function computeMainMenuCornerLayout(cfg, iconImg, labelText, labelFont, iconScreenCx, iconScreenCy)
    local iconBaseScale = tonumber(cfg.iconScale) or tonumber(cfg.drawMul) or 1.5
    local labelGap = tonumber(cfg.labelGapPx) or 6
    local labelScale = tonumber(cfg.labelScale) or 1.1
    local uIw, uIh = iconImg:getDimensions()
    local rawTextW = labelFont:getWidth(labelText)
    local idleTextW = rawTextW * labelScale
    local idleTextH = labelFont:getHeight() * labelScale
    local idleIconW = uIw * iconBaseScale
    local idleIconH = uIh * iconBaseScale
    return {
        iconScreenCx = iconScreenCx,
        iconScreenCy = iconScreenCy,
        hitBlockW = math.max(idleIconW, idleTextW),
        hitBlockH = idleIconH + labelGap + idleTextH,
        idleIconW = idleIconW,
        idleIconH = idleIconH,
        iconBaseScale = iconBaseScale,
        labelGap = labelGap,
        labelScale = labelScale,
        labelOffsetX = tonumber(cfg.labelOffsetX) or 0,
        localLabelY = idleIconH / 2 + labelGap,
        rawTextW = rawTextW,
        texHalfW = uIw / 2,
        texHalfH = uIh / 2,
    }
end

-- Place icon center to the right of a sibling corner entry (icon-width spacing only).
local function cornerIconCxRightOf(refLayout, refIdleIconW, gapPx, iconImg, cfg)
    local scale = tonumber(cfg.iconScale) or tonumber(cfg.drawMul) or 1.5
    local iw = iconImg:getDimensions()
    local idleIconW = iw * scale
    local gap = tonumber(gapPx) or 24
    return math.floor(refLayout.iconScreenCx + refIdleIconW / 2 + gap + idleIconW / 2
        + (tonumber(cfg.offsetX) or 0)), idleIconW
end

local function drawMainMenuCornerEntry(layout, iconImg, labelText, labelFont, menuA, animScale, shakeOffsetX, dimmed)
    local shakeX = shakeOffsetX or 0
    local colA = dimmed and (menuA * 0.55) or menuA
    love.graphics.push()
    love.graphics.translate(layout.iconScreenCx + shakeX, layout.iconScreenCy)
    love.graphics.scale(animScale, animScale)
    love.graphics.setColor(1, 1, 1, colA)
    local iw, ih = iconImg:getDimensions()
    love.graphics.draw(iconImg, 0, 0, 0, layout.iconBaseScale, layout.iconBaseScale,
        math.floor(iw / 2), math.floor(ih / 2))
    love.graphics.print(labelText, layout.labelOffsetX, layout.localLabelY, 0, layout.labelScale, layout.labelScale,
        layout.rawTextW * 0.5, 0)
    love.graphics.pop()

    local hitW = layout.hitBlockW * animScale
    local hitH = layout.hitBlockH * animScale
    return {
        x = layout.iconScreenCx - hitW / 2,
        y = math.floor(layout.iconScreenCy - (layout.idleIconH / 2) * animScale),
        w = hitW,
        h = hitH,
    }
end

local function updateMainMenuCornerHover(state, rect, dt, vx, vy, inputCooldown, onHoverEnter)
    state = state or { scale = 1.0 }
    if not rect then return state end
    local hovering = (inputCooldown == 0) and
        vx >= rect.x and vx <= rect.x + rect.w and vy >= rect.y and vy <= rect.y + rect.h
    if hovering and onHoverEnter then
        onHoverEnter()
    end
    local target = 1.0
    if state.pressed and inputCooldown == 0 then
        target = 1.05 / 1.15
        state.scale = state.scale + (target - state.scale) * math.min(1, dt * 20)
    elseif hovering then
        target = 1.3 / 1.15
        state.scale = state.scale + (target - state.scale) * math.min(1, dt * 12)
    else
        state.scale = state.scale + (target - state.scale) * math.min(1, dt * 10)
    end
    if inputCooldown > 0 then
        state.pressed = false
    end
    return state
end

-- Stage select overlay state (slides down from top like pause overlay)
M.stageSelect = {
    active = false,
    phase = 'idle', -- idle | enter | leave
    selectedStage = nil,
    y = 0,
    targetY = 0,
    v = 0,
    snapEps = 0.5,
    pressedIndex = nil,
    stageRects = nil,
    hoveredIndex = nil,
    hoverProg = nil,
    pressedProg = nil,
    clickFeedbacks = nil,
    shakeFeedbacks = nil,
    hoverGraceT = 0,
    maxStages = 5,
    back = { scale = 0.9, pressed = false, rect = nil, alpha = 0.0, alphaVel = 0.0 },

    -- Difficulty Select State
    diffActive = false,
    diffY = 0,
    diffTargetY = 0,
    diffV = 0,
    diffHoveredIdx = nil,
    diffPressedIdx = nil,
    diffHoverProg = nil,
    diffPressedProg = nil,
    diffClickFeedbacks = nil,
    clearedDifficulties = nil,
}

-- Main menu fade alpha (applies to logo/buttons/icons)
M._menuFadeAlpha = 1.0
M._menuLogoOffsetY = 0
M._menuButtonsOffsetY = 0

-- Transition flow: menu floats/fades out, short gap, then stage window slides in.
M._stageSelectFlow = {
    active = false,
    phase = 'idle', -- idle | hide | gap | show
    t = 0,
    hideDur = 0.30,
    showDur = 0.22,
    gapDur = 0.02,
    floatLogoPx = 18,
    floatButtonsPx = 18,
}

local function clamp(x, a, b)   
    if x < a then return a end
    if x > b then return b end
    return x
end

-- Virtual pixels covering one sprite texel on the battlefield (32×32 sheet baseline).
local function getBattleTexelVirtualPx()
    local baseFrame = 32
    local u = uiConfig
    if u and u.battle and u.battle.allySize32 and u.battle.allySize32 > 0 then
        local allySize = math.max(baseFrame, math.floor(u.battle.allySize32 / baseFrame) * baseFrame)
        return math.max(1, math.floor(allySize / baseFrame))
    end
    return 2 -- default ui.battle.allySize32 == 64
end

local function lerp(a, b, t)
    return a + (b - a) * clamp(t, 0, 1)
end

local function easeOutCubic(t)
    t = clamp(t, 0, 1)
    return 1 - (1 - t) ^ 3
end

local function easeInOutCubic(t)
    t = clamp(t, 0, 1)
    if t < 0.5 then
        return 4 * t * t * t
    else
        return 1 - ((-2 * t + 2) ^ 3) / 2
    end
end

-- Difficulty screen stage1/stage2 title slide (light bounce on in; smooth out)
local diffTitleAnim = {
    t = 0,
    totalDur = 0.72,
    outDur = 0.48,
    overshoot = 5,
    direction = 'in', -- 'in' = down, 'out' = up
    state = 'done',
    startY = -80,
    targetY = 25,
    y = -80,
}

local function stepDropAnim(anim, dt)
    if not anim or anim.state ~= 'anim' then
        return anim and (anim.y or anim.targetY or 0) or 0, 1
    end
    anim.t = (anim.t or 0) + (dt or 0)
    local u = math.min(1, anim.t / math.max(0.001, anim.totalDur or 0.9))
    local travel = (anim.targetY or 0) - (anim.startY or 0) + (anim.overshoot or 0)
    if u < 0.7 then
        local u1 = u / 0.7
        local e1 = 1 - math.pow(1 - u1, 2)
        anim.y = (anim.startY or 0) + travel * e1
    else
        local u2 = (u - 0.7) / 0.3
        local e2 = u2 * u2 * (3 - 2 * u2)
        local overshootY = (anim.startY or 0) + travel
        anim.y = overshootY - (anim.overshoot or 0) * e2
    end
    if u >= 1 then
        anim.state = 'idle'
        anim.y = anim.targetY or 0
    end
    local alpha = clamp(u * 1.35, 0, 1)
    return anim.y, alpha
end

local function applyDiffTitleCfg(cfg)
    cfg = cfg or {}
    diffTitleAnim.startY = tonumber(cfg.startY) or -80
    diffTitleAnim.targetY = tonumber(cfg.targetY) or 25
    diffTitleAnim.totalDur = tonumber(cfg.totalDur) or 0.72
    diffTitleAnim.outDur = tonumber(cfg.outDur) or 0.48
    diffTitleAnim.overshoot = tonumber(cfg.overshoot) or 5
end

local function diffTitleActiveDur(anim)
    if not anim then return 0.72 end
    if anim.direction == 'out' then
        return math.max(0.001, anim.outDur or anim.totalDur or 0.48)
    end
    return math.max(0.001, anim.totalDur or 0.72)
end

local function diffTitleYIn(anim, u)
    local startY = anim.startY or 0
    local targetY = anim.targetY or 0
    local overshoot = anim.overshoot or 0
    local travel = (targetY - startY) + overshoot
    if u < 0.7 then
        local u1 = u / 0.7
        local e1 = 1 - math.pow(1 - u1, 2)
        return startY + travel * e1
    end
    local u2 = (u - 0.7) / 0.3
    local e2 = u2 * u2 * (3 - 2 * u2)
    local overshootY = startY + travel
    return overshootY - overshoot * e2
end

local function diffTitleMotionAt(anim, u)
    u = math.min(1, math.max(0, u or 0))
    if anim.direction == 'out' then
        local fromY = anim.targetY or 0
        local toY = anim.startY or 0
        local eased = u * u * (3 - 2 * u)
        return fromY + (toY - fromY) * eased, 1 - eased
    end
    return diffTitleYIn(anim, u), clamp(u * 1.35, 0, 1)
end

local function beginDiffTitleShowAnim(cfg)
    applyDiffTitleCfg(cfg)
    diffTitleAnim.direction = 'in'
    diffTitleAnim.t = 0
    diffTitleAnim.state = 'anim'
    diffTitleAnim.y = diffTitleAnim.startY
end

local function beginDiffTitleHideAnim(cfg)
    applyDiffTitleCfg(cfg)
    diffTitleAnim.direction = 'out'
    diffTitleAnim.t = 0
    diffTitleAnim.state = 'anim'
    diffTitleAnim.y = diffTitleAnim.targetY
end

local function stepDiffTitleAnim(anim, dt)
    if not anim then return 0, 0 end
    if anim.state == 'done' then
        return anim.y or anim.startY or 0, 0
    end
    if anim.state == 'idle' then
        return anim.y or anim.targetY or 0, 1
    end
    if anim.state ~= 'anim' then
        return anim.y or 0, 0
    end
    anim.t = (anim.t or 0) + (dt or 0)
    local u = math.min(1, anim.t / diffTitleActiveDur(anim))
    local y, alpha = diffTitleMotionAt(anim, u)
    anim.y = y
    if u >= 1 then
        if anim.direction == 'out' then
            anim.state = 'done'
            anim.y = anim.startY or 0
            alpha = 0
        else
            anim.state = 'idle'
            anim.y = anim.targetY or 0
            alpha = 1
        end
    end
    return anim.y, alpha
end

local function diffTitleDrawAlpha(anim)
    if not anim then return 0 end
    if anim.state == 'idle' then return 1 end
    if anim.state == 'done' then return 0 end
    if anim.state ~= 'anim' then return 0 end
    local u = math.min(1, (anim.t or 0) / diffTitleActiveDur(anim))
    local _, alpha = diffTitleMotionAt(anim, u)
    return alpha
end

local function shouldAnimateDiffTitle(st)
    if not st or not st.active then return false end
    if st.selectedStage ~= 1 and st.selectedStage ~= 2 then return false end
    return st.diffActive or diffTitleAnim.state == 'anim'
end

local function alphaHitImageData(imgData, mx, my, drawX, drawY, scale, radiusPx, alphaThreshold)
    if not imgData then return false end
    scale = tonumber(scale or 1) or 1
    if scale <= 0 then return false end
    radiusPx = math.max(0, math.floor(tonumber(radiusPx or 0) or 0))
    alphaThreshold = tonumber(alphaThreshold or 0.05) or 0.05

    local lx = (mx - drawX) / scale
    local ly = (my - drawY) / scale
    local cx = math.floor(lx)
    local cy = math.floor(ly)
    local w = imgData:getWidth()
    local h = imgData:getHeight()

    -- Forgiving hit-test: if the cursor is near the edge, count it as hover
    for dy = -radiusPx, radiusPx do
        local py = cy + dy
        if py >= 0 and py < h then
            for dx = -radiusPx, radiusPx do
                local px = cx + dx
                if px >= 0 and px < w then
                    local _, _, _, a = imgData:getPixel(px, py)
                    if (a or 0) > alphaThreshold then
                        return true
                    end
                end
            end
        end
    end
    return false
end

-- Outline shader around opaque sprite pixels (used for stage card hover highlight)
local _stageCardOutlineShader = nil
local function getStageCardOutlineShader()
        if _stageCardOutlineShader then return _stageCardOutlineShader end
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
        _stageCardOutlineShader = love.graphics.newShader(code)
        return _stageCardOutlineShader
end

local function getStageSelectCardLayout(ui, st, oy)
        if not (ui and ui.virtual and st and stageWindowImg and stageCard1Img) then return nil end
        local cfgCards = (ui and ui.stageSelectOverlay and ui.stageSelectOverlay.stageCards) or nil
        if cfgCards and cfgCards.enabled == false then return nil end

        local winW = stageWindowImg:getWidth()
        local winH = stageWindowImg:getHeight()
        local Hh = (ui and ui.virtual and ui.virtual.H) or 720
        local alpha = clamp(((st.y or 0) + Hh) / math.max(1, Hh), 0, 1)
        if alpha <= 0.001 then return nil end

        local s = (ui and ui.scale) or 1
        local gap = math.floor(((cfgCards and cfgCards.gapPx) or 18) * s + 0.5)
        local offX = math.floor(((cfgCards and cfgCards.offsetX) or 0) * s + 0.5)
        local offY = math.floor(((cfgCards and cfgCards.offsetY) or 0) * s + 0.5)

        local cardW = stageCard1Img:getWidth()
        local cardH = stageCard1Img:getHeight()
        local cols = 3

        local padX = math.floor(math.min(64 * s, winW * 0.12) + 0.5)
        local padTop = math.floor(math.min(220 * s, winH * 0.40) + 0.5)
        local padBot = math.floor(math.min(70 * s, winH * 0.14) + 0.5)

        local contentX = padX
        local contentY = oy + padTop
        local contentW = math.max(1, winW - padX * 2)
        local contentH = math.max(1, winH - padTop - padBot)

        local scale = 1.0
        local totalW = cols * cardW * scale + (cols - 1) * gap
        local x0 = math.floor(contentX + (contentW - totalW) * 0.5 + offX + 0.5)
        local y0 = math.floor(contentY + (contentH - cardH * scale) * 0.5 + offY + 0.5)

        return { alpha = alpha, x0 = x0, y0 = y0, cardW = cardW, cardH = cardH, cols = cols, gap = gap, scale = scale }
end

local function getDifficultyLayout(ui, oy)
    if not (ui and ui.virtual and stageWindowImg and difficultyEasyImg) then return nil end
    local s = (ui and ui.scale) or 1
    local winW = stageWindowImg:getWidth()
    local winH = stageWindowImg:getHeight()
    local Hh = (ui and ui.virtual and ui.virtual.H) or 720
    
    local cardW = difficultyEasyImg:getWidth()
    local cardH = difficultyEasyImg:getHeight()
    local cols = 3
    
    -- Load config
    local cfgDiff = (ui and ui.stageSelectOverlay and ui.stageSelectOverlay.difficultySelect) or {}
    local gap = math.floor((cfgDiff.gapPx or 18) * s + 0.5)
    local offX = math.floor((cfgDiff.offsetX or 0) * s + 0.5)
    local offY = math.floor((cfgDiff.offsetY or 0) * s + 0.5)

    -- Centered layout within the window
    local padX = math.floor(math.min(64 * s, winW * 0.12) + 0.5)
    local padTop = math.floor(math.min(220 * s, winH * 0.40) + 0.5)
    local padBot = math.floor(math.min(70 * s, winH * 0.14) + 0.5)

    local contentX = padX
    local contentY = oy + padTop
    local contentW = math.max(1, winW - padX * 2)
    local contentH = math.max(1, winH - padTop - padBot)

    local scale = tonumber(cfgDiff.scale or 1.0)
    local totalW = cols * cardW * scale + (cols - 1) * gap
    local x0 = math.floor(contentX + (contentW - totalW) * 0.5 + offX + 0.5)
    local y0 = math.floor(contentY + (contentH - cardH * scale) * 0.5 + offY + 0.5)

    return { x0 = x0, y0 = y0, cardW = cardW, cardH = cardH, cols = cols, gap = gap, scale = scale }
end

    local function hitStageCardIndex(ui, st, mx, my, useDrawY)
        if not (ui and st and st.active) then return nil end
        local oy = math.floor((st.y or 0) + 0.5)
        local layout = getStageSelectCardLayout(ui, st, oy)
        if not layout then return nil end

        for i = 1, (layout.cols or 3) do
            local x = layout.x0 + (i - 1) * (layout.cardW * layout.scale + layout.gap)
            local y = layout.y0

            local stage1X, stage1Y = nil, nil
            if i == 1 and stageCardStage1Img then
                local bw, bh = stageCardStage1Img:getWidth(), stageCardStage1Img:getHeight()
                stage1X = math.floor(x + (layout.cardW * layout.scale - bw * layout.scale) * 0.5 + 0.5)
                stage1Y = math.floor(y + (layout.cardH * layout.scale - bh * layout.scale) * 0.5 + 0.5)
            end

            local stage2X, stage2Y = nil, nil
            if i == 2 and stageCardStage2Img then
                local bw, bh = stageCardStage2Img:getWidth(), stageCardStage2Img:getHeight()
                stage2X = math.floor(x + (layout.cardW * layout.scale - bw * layout.scale) * 0.5 + 0.5)
                stage2Y = math.floor(y + (layout.cardH * layout.scale - bh * layout.scale) * 0.5 + 0.5)
            end

            local stage3X, stage3Y = nil, nil
            if i == 3 and stageCardStage3Img then
                local bw, bh = stageCardStage3Img:getWidth(), stageCardStage3Img:getHeight()
                stage3X = math.floor(x + (layout.cardW * layout.scale - bw * layout.scale) * 0.5 + 0.5)
                stage3Y = math.floor(y + (layout.cardH * layout.scale - bh * layout.scale) * 0.5 + 0.5)
            end

            local data = (i == 1) and stageCard1Data or stageCardHideData
            if data then
                if alphaHitImageData(data, mx, my, x, y, layout.scale, 3, 0.05) then
                    return i
                end
                -- Allow hover/click on stage1 art to count as hovering/selecting the card.
                if i == 1 and stageCardStage1Data and stage1X and stage1Y then
                    if alphaHitImageData(stageCardStage1Data, mx, my, stage1X, stage1Y, layout.scale, 3, 0.05) then
                        return 1
                    end
                end
                -- Allow hover/click on stage2 art to count as hovering/selecting the card.
                if i == 2 and stageCardStage2Data and stage2X and stage2Y then
                    if alphaHitImageData(stageCardStage2Data, mx, my, stage2X, stage2Y, layout.scale, 3, 0.05) then
                        return 2
                    end
                end
                -- Allow hover/click on stage3 art to count as hovering/selecting the card.
                if i == 3 and stageCardStage3Data and stage3X and stage3Y then
                    if alphaHitImageData(stageCardStage3Data, mx, my, stage3X, stage3Y, layout.scale, 3, 0.05) then
                        return 3
                    end
                end
            else
                local w = layout.cardW * layout.scale
                local h = layout.cardH * layout.scale
                if mx >= x and mx <= x + w and my >= y and my <= y + h then
                    return i
                end
            end
        end
        return nil
    end

local function openStageSelect(ui)
    if not ui or not ui.virtual then return end
    local st = M.stageSelect
    st.active = true
    st.phase = 'enter'
    st.selectedStage = nil
    st.stageRects = nil
    st.pressedIndex = nil
    st.hoveredIndex = nil
    st.hoverProg = nil
    st.pressedProg = nil
    st.clickFeedbacks = nil
    st.shakeFeedbacks = nil
    st.hoverGraceT = 0
    st.diffActive = false
    st.diffY = ui.virtual.H
    st.diffTargetY = ui.virtual.H
    st.diffV = 0
    st.diffAppearT = 0
    st.diffAppearProg = {0, 0, 0}
    if st.back then
        st.back.pressed = false
        st.back.scale = 0.9
        st.back.rect = nil
    end
    local H = ui.virtual.H
    st.y = -H
    st.targetY = 0
    st.v = 0
    st._dropSfxT = 0.20
    st._dropSfxPlayed = false
end

local function closeStageSelect(ui)
    if not ui or not ui.virtual then return end
    local st = M.stageSelect
    if not (st and st.active) then return end

    -- If difficulty select is active, first go back to stage select list
    if st.diffActive then
        if st.selectedStage == 1 or st.selectedStage == 2 then
            beginDiffTitleHideAnim((ui.stageSelectOverlay and ui.stageSelectOverlay.difficultyTitle) or nil)
        end
        st.diffActive = false
        st.diffTargetY = ui.virtual.H
        -- Delay stage window return until buttons are gone
        st.diffClosing = true
        if menuClickSound then
            if menuClickSound:isPlaying() then menuClickSound:stop() end
            menuClickSound:play()
        end
        return
    end

    local H = ui.virtual.H
    st.phase = 'leave'
    st.targetY = -H
    playStageWindowUpSfx()
    st.pressedIndex = nil
    st.stageRects = nil
    st.hoveredIndex = nil
    st.hoverProg = nil
    st.hoverGraceT = 0
    if st.back then
        st.back.pressed = false
    end
end

local function beginStageSelectFlow(ui)
    local f = M._stageSelectFlow
    if not f then return end
    if M.stageSelect and M.stageSelect.active then return end
    f.active = true
    f.phase = 'hide'
    f.t = 0
    -- Lock menu clicks while animating out
    M.inputCooldown = math.max(M.inputCooldown or 0, 0.25)
    -- Ensure start from fully visible
    M._menuFadeAlpha = 1.0
    M._menuLogoOffsetY = 0
    M._menuButtonsOffsetY = 0
end

function M.closeStageSelect(ui)
    closeStageSelect(ui or uiConfig)
end

function M.isStageSelectOpen()
    return (M.stageSelect and M.stageSelect.active) == true
end

-- Force-reset menu UI state (used when coming back from in-game to main menu)
function M.resetMenuState(ui)
    ui = ui or uiConfig

    -- Cancel any pending delayed actions
    pendingAction = nil
    pendingTimer = 0

    -- Reset stage select overlay immediately (no leave animation)
    if M.stageSelect then
        local st = M.stageSelect
        st.active = false
        st.phase = 'idle'
        st.v = 0
        st.pressedIndex = nil
        st.stageRects = nil
        if ui and ui.virtual and ui.virtual.H then
            st.y = -ui.virtual.H
            st.targetY = -ui.virtual.H
        else
            st.y = 0
            st.targetY = 0
        end
        if st.back then
            st.back.pressed = false
            st.back.scale = 0.9
            st.back.rect = nil
            st.back.alpha = 0.0
            st.back._drawScale = nil
        end
    end

    -- Reset transition flow and restore menu visuals
    if M._stageSelectFlow then
        M._stageSelectFlow.active = false
        M._stageSelectFlow.phase = 'idle'
        M._stageSelectFlow.t = 0
    end
    M._menuFadeAlpha = 1.0
    M._menuLogoOffsetY = 0
    M._menuButtonsOffsetY = 0
    M.inputCooldown = 0
end

-- Logo drop animation state (smooth overshoot)
local logoAnim = {
    t = 0,               -- elapsed time
    totalDur = 0.9,      -- total animation duration (faster)
    overshoot = 8,       -- how far past target to go (less overshoot)
    state = 'anim',      -- 'anim', 'idle'
    startY = -100,       -- start position (above screen)
    targetY = 0,         -- final Y position
    y = -100             -- current Y position
}



-- Reset logo animation (call when entering main menu)
function M.resetLogoAnim()
    logoAnim.t = 0
    logoAnim.state = 'anim'
    logoAnim.y = logoAnim.startY
end

-- Exit confirmation modal state
M.exitConfirm = {
    active = false,
    y = 720,         -- current Y position (starts off-screen)
    targetY = 0,     -- target Y position
    v = 0,           -- velocity for spring animation
    rectYes = nil,
    rectNo = nil,
    ulYesProg = 0,
    ulNoProg = 0,
    leaving = false,
    action = 'exit',
    prompt = nil
}

function M.openConfirm(ui, action, prompt)
    local rc = (ui and ui.restartConfirm) or {}
    local H = (ui and ui.virtual and ui.virtual.H) or 720
    local ih = 160
    local cy = rc.centerY or math.floor(H * (rc.centerFracY or 0.5) + 0.5)
    local boardOffY = rc.boardOffsetY or 0
    local targetY = math.floor(cy - ih * 0.5 + boardOffY + 0.5)

    M.exitConfirm.active = true
    M.exitConfirm.leaving = false
    M.exitConfirm.y = H + 10
    M.exitConfirm.v = 0
    M.exitConfirm.targetY = targetY
    M.exitConfirm.rectYes = nil
    M.exitConfirm.rectNo = nil
    M.exitConfirm.ulYesProg = 0
    M.exitConfirm.ulNoProg = 0
    M.exitConfirm.action = action or 'exit'
    M.exitConfirm.prompt = prompt
end

M.buttons = {
    { id = 'play', textKey = 'menu_play' },
    { id = 'settings', textKey = 'menu_settings' },
    { id = 'exit', textKey = 'menu_exit' }
}

local function loadLayers()
    if loaded then return end

    -- Load Logo
    local okLogo, lImg = pcall(love.graphics.newImage, 'src/sprites/mainmenu/logo.png')
    if okLogo then
        lImg:setFilter('nearest', 'nearest')
        logoImg = lImg
    end

    do
        local upPaths = {
            'src/sprites/icons/menu/upgrade.png',
            'sprites/icons/menu/upgrade.png',
        }
        local okUpg, uImg = false, nil
        for _, p in ipairs(upPaths) do
            okUpg, uImg = pcall(love.graphics.newImage, p)
            if okUpg and uImg then break end
        end
        if okUpg and uImg then
            uImg:setFilter('nearest', 'nearest')
            upgradeIcon = uImg
        end
    end

    do
        local colPaths = {
            'src/sprites/icons/menu/collection.png',
            'sprites/icons/menu/collection.png',
        }
        local okCol, cImg = false, nil
        for _, p in ipairs(colPaths) do
            okCol, cImg = pcall(love.graphics.newImage, p)
            if okCol and cImg then break end
        end
        if okCol and cImg then
            cImg:setFilter('nearest', 'nearest')
            collectionIcon = cImg
        end
        local openPaths = {
            'src/sprites/icons/menu/collectionopen.png',
            'sprites/icons/menu/collectionopen.png',
        }
        local okOpen, oImg = false, nil
        for _, p in ipairs(openPaths) do
            if love.filesystem.getInfo(p, 'file') then
                okOpen, oImg = pcall(love.graphics.newImage, p)
                if okOpen and oImg then break end
            end
        end
        if okOpen and oImg then
            oImg:setFilter('nearest', 'nearest')
            collectionIconOpen = oImg
        end
    end

    do
        local achPaths = {
            'src/sprites/icons/menu/achievement.png',
            'sprites/icons/menu/achievement.png',
        }
        local okAch, aImg = false, nil
        for _, p in ipairs(achPaths) do
            okAch, aImg = pcall(love.graphics.newImage, p)
            if okAch and aImg then break end
        end
        if okAch and aImg then
            aImg:setFilter('nearest', 'nearest')
            achievementIcon = aImg
        end
        local openPaths = {
            'src/sprites/icons/menu/achievementopen.png',
            'sprites/icons/menu/achievementopen.png',
        }
        local okOpen, oImg = false, nil
        for _, p in ipairs(openPaths) do
            if love.filesystem.getInfo(p, 'file') then
                okOpen, oImg = pcall(love.graphics.newImage, p)
                if okOpen and oImg then break end
            end
        end
        if okOpen and oImg then
            oImg:setFilter('nearest', 'nearest')
            achievementIconOpen = oImg
        end
    end

    -- Load Originite Icon
    local okOri, oImg = pcall(love.graphics.newImage, 'src/sprites/icons/menu/originite.png')
    if okOri then
        oImg:setFilter('nearest', 'nearest')
        originiteIcon = oImg
    end

    -- Load Menu Button Image
    local okBtn, bImg = pcall(love.graphics.newImage, 'src/sprites/mainmenu/menubutton.png')
    if okBtn then
        bImg:setFilter('nearest', 'nearest')
        menuButtonImg = bImg
    end
    -- Load Menu Button ImageData for alpha-precise hit testing
    local okBtnData, bData = pcall(love.image.newImageData, 'src/sprites/mainmenu/menubutton.png')
    if okBtnData then
        menuButtonData = bData
    end

    do
        local pbPaths = {
            'src/sprites/mainmenu/playbutton.png',
            'sprites/mainmenu/playbutton.png',
        }
        local okPb, pbImg = false, nil
        for _, p in ipairs(pbPaths) do
            okPb, pbImg = pcall(love.graphics.newImage, p)
            if okPb and pbImg then break end
        end
        if okPb and pbImg then
            pbImg:setFilter('nearest', 'nearest')
            menuPlayButtonImg = pbImg
        end
        local okPd, pd = false, nil
        for _, p in ipairs(pbPaths) do
            okPd, pd = pcall(love.image.newImageData, p)
            if okPd and pd then break end
        end
        if okPd and pd then
            menuPlayButtonData = pd
        end
    end

    do
        local optPaths = {
            'src/sprites/mainmenu/optionbutton.png',
            'sprites/mainmenu/optionbutton.png',
        }
        local okOpt, optImg = false, nil
        for _, p in ipairs(optPaths) do
            okOpt, optImg = pcall(love.graphics.newImage, p)
            if okOpt and optImg then break end
        end
        if okOpt and optImg then
            optImg:setFilter('nearest', 'nearest')
            menuOptionButtonImg = optImg
        end
        local okOd, od = false, nil
        for _, p in ipairs(optPaths) do
            okOd, od = pcall(love.image.newImageData, p)
            if okOd and od then break end
        end
        if okOd and od then
            menuOptionButtonData = od
        end
    end

    do
        local quitPaths = {
            'src/sprites/mainmenu/quitbutton.png',
            'sprites/mainmenu/quitbutton.png',
        }
        local okQ, qImg = false, nil
        for _, p in ipairs(quitPaths) do
            okQ, qImg = pcall(love.graphics.newImage, p)
            if okQ and qImg then break end
        end
        if okQ and qImg then
            qImg:setFilter('nearest', 'nearest')
            menuQuitButtonImg = qImg
        end
        local okQd, qd = false, nil
        for _, p in ipairs(quitPaths) do
            okQd, qd = pcall(love.image.newImageData, p)
            if okQd and qd then break end
        end
        if okQd and qd then
            menuQuitButtonData = qd
        end
    end

    -- Load menu button stack plate (drawn behind the three menu buttons)
    do
        local paths = {
            'src/sprites/mainmenu/menubuttonbackground.png',
            'sprites/mainmenu/menubuttonbackground.png',
        }
        local ok, img = false, nil
        for _, p in ipairs(paths) do
            ok, img = pcall(love.graphics.newImage, p)
            if ok then break end
        end
        if ok and img then
            img:setFilter('nearest', 'nearest')
            menuButtonBackgroundImg = img
        end
    end

    -- Load Menu Hover Sound
    do
        if not menuHoverSound then
            local src = uiAssets and uiAssets.audio and uiAssets.audio.buttonHover
            if (not src) and not (love.filesystem and love.filesystem.getInfo and love.filesystem.getInfo('web.flag', 'file')) then
                local path = 'src/audio/ui/buttonhover1.wav'
                local ok, s = pcall(love.audio.newSource, path, 'static')
                if not ok then
                    path = 'audio/ui/buttonhover1.wav'
                    ok, s = pcall(love.audio.newSource, path, 'static')
                end
                if ok and s then src = s end
            end
            if src then
                local baseVol = (uiConfig and uiConfig.menuSettings and uiConfig.menuSettings.sfxVolume) or 1.0
                if src.setVolume then src:setVolume(baseVol * 1.6) end
                menuHoverSound = src
            end
        end
    end

    -- Load Menu Click Sound
    do
        if not menuClickSound then
            local src = uiAssets and uiAssets.audio and uiAssets.audio.buttonClick
            if (not src) and not (love.filesystem and love.filesystem.getInfo and love.filesystem.getInfo('web.flag', 'file')) then
                local path = 'src/audio/ui/buttonclick1.wav'
                local ok, s = pcall(love.audio.newSource, path, 'static')
                if not ok then
                    path = 'audio/ui/buttonclick1.wav'
                    ok, s = pcall(love.audio.newSource, path, 'static')
                end
                if ok and s then src = s end
            end
            if src then
                local baseVol = (uiConfig and uiConfig.menuSettings and uiConfig.menuSettings.sfxVolume) or 1.0
                if src.setVolume then src:setVolume(baseVol * 1.6) end
                menuClickSound = src
            end
        end
    end

    -- Load Stage Unlock Sound
    do
        if not stageUnlockSound then
            if not (love.filesystem and love.filesystem.getInfo and love.filesystem.getInfo('web.flag', 'file')) then
                local path = 'src/audio/ui/risingheavyhit.wav'
                local ok, s = pcall(love.audio.newSource, path, 'static')
                if not ok then
                    path = 'audio/ui/risingheavyhit.wav'
                    ok, s = pcall(love.audio.newSource, path, 'static')
                end
                if ok and s then
                    local baseVol = (uiConfig and uiConfig.menuSettings and uiConfig.menuSettings.sfxVolume) or 1.0
                    if s.setVolume then s:setVolume(baseVol * 1.8) end
                    stageUnlockSound = s
                end
            end
        end
    end

    -- Load Stage Select Window sprites
    do
        local okWin, wImg = pcall(love.graphics.newImage, 'src/sprites/mainmenu/stagewindow.png')
        if okWin then
            wImg:setFilter('nearest', 'nearest')
            stageWindowImg = wImg
        end
        local okRope, rImg = pcall(love.graphics.newImage, 'src/sprites/mainmenu/stagewindowrope.png')
        if okRope then
            rImg:setFilter('nearest', 'nearest')
            stageWindowRopeImg = rImg
        end
    end

    -- Load Title Background for difficulty select
    do
        local ok, img = pcall(love.graphics.newImage, 'src/sprites/mainmenu/titlebackground.png')
        if ok then
            img:setFilter('nearest', 'nearest')
            titleBgImg = img
        end
        local okS1, s1id = pcall(love.graphics.newImage, 'src/sprites/mainmenu/stage1title.png')
        if okS1 then
            s1id:setFilter('nearest', 'nearest')
            stage1TitleImg = s1id
        end
        local okS2t, s2t = pcall(love.graphics.newImage, 'src/sprites/mainmenu/stage2title.png')
        if okS2t then
            s2t:setFilter('nearest', 'nearest')
            stage2TitleImg = s2t
        end
        local stageTitlePaths = {
            'src/sprites/mainmenu/stagetitle.png',
            'sprites/mainmenu/stagetitle.png',
        }
        for _, p in ipairs(stageTitlePaths) do
            local okSt, stImg = pcall(love.graphics.newImage, p)
            if okSt and stImg then
                stImg:setFilter('nearest', 'nearest')
                stageTitleImg = stImg
                break
            end
        end
    end

    -- Load Back Button (reuse the same sprite as upgrade scene)
    do
        local okBack, bImg = pcall(love.graphics.newImage, 'src/sprites/mainmenu/backbutton.png')
        if okBack then
            bImg:setFilter('nearest', 'nearest')
            backButtonImg = bImg
        end
    end

    -- Load clear badge medal
    do
        local function loadMedal(path)
            local okMedal, medal = pcall(love.graphics.newImage, path)
            if okMedal and medal then
                medal:setFilter('nearest', 'nearest')
                return medal
            end
            return nil
        end
        clearBronzeMedalImg = loadMedal('src/sprites/icons/menu/bronzemedal.png')
        clearSilverMedalImg = loadMedal('src/sprites/icons/menu/silvermedal.png')
        clearGoldMedalImg = loadMedal('src/sprites/icons/menu/goldmedal.png')
    end

    -- Load Stage card sprite (used on stage select window)
    do
        -- Use unified stage card art for all stage cards.
        local okCard, c = pcall(love.graphics.newImage, 'src/sprites/mainmenu/stagecard.png')
        if okCard then
            c:setFilter('nearest', 'nearest')
            stageCard1Img = c
            stageCardHideImg = c
        end

        -- Special art for the leftmost (Open Forest) card, drawn behind stagecard.png.
        local okStage1, s1 = pcall(love.graphics.newImage, 'src/sprites/mainmenu/stage1.png')
        if okStage1 then
            s1:setFilter('nearest', 'nearest')
            stageCardStage1Img = s1
        end

        -- Special art for the second card, drawn behind stagecard.png.
        local okStage2, s2 = pcall(love.graphics.newImage, 'src/sprites/mainmenu/stage2.png')
        if okStage2 then
            s2:setFilter('nearest', 'nearest')
            stageCardStage2Img = s2
        end

        -- Special art for the third card, drawn behind stagecard.png.
        local okStage3, s3 = pcall(love.graphics.newImage, 'src/sprites/mainmenu/stage3.png')
        if okStage3 then
            s3:setFilter('nearest', 'nearest')
            stageCardStage3Img = s3
        end

        -- ImageData for pixel-perfect hover/click hit testing
        do
            local okD, d = pcall(love.image.newImageData, 'src/sprites/mainmenu/stagecard.png')
            if okD then
                stageCard1Data = d
                stageCardHideData = d
            end
            local okS1D, s1d = pcall(love.image.newImageData, 'src/sprites/mainmenu/stage1.png')
            if okS1D then
                stageCardStage1Data = s1d
            end
            local okS2D, s2d = pcall(love.image.newImageData, 'src/sprites/mainmenu/stage2.png')
            if okS2D then
                stageCardStage2Data = s2d
            end
            local okS3D, s3d = pcall(love.image.newImageData, 'src/sprites/mainmenu/stage3.png')
            if okS3D then
                stageCardStage3Data = s3d
            end
        end
    end

    -- Load Difficulty Buttons
    do
        local okE, e = pcall(love.graphics.newImage, 'src/sprites/mainmenu/stagecard_easy.png')
        if okE then e:setFilter('nearest', 'nearest'); difficultyEasyImg = e end
        local okN, n = pcall(love.graphics.newImage, 'src/sprites/mainmenu/stagecard_normal.png')
        if okN then n:setFilter('nearest', 'nearest'); difficultyNormalImg = n end
        local okH, h = pcall(love.graphics.newImage, 'src/sprites/mainmenu/stagecard_hard.png')
        if okH then h:setFilter('nearest', 'nearest'); difficultyHardImg = h end
        local okLock, lImg = pcall(love.graphics.newImage, 'src/sprites/icons/stoneicon/000lock.png')
        if okLock then lImg:setFilter('nearest', 'nearest'); difficultyLockImg = lImg end
        local okLockAnim, lockAnim = pcall(love.graphics.newImage, 'src/sprites/icons/stoneicon/000lockanimation.png')
        if okLockAnim then
            lockAnim:setFilter('nearest', 'nearest')
            difficultyLockAnimImg = lockAnim
            difficultyLockAnimQuads = {}
            local aw, ah = lockAnim:getDimensions()
            for frame = 1, 4 do
                difficultyLockAnimQuads[frame] = love.graphics.newQuad((frame - 1) * 16, 0, 16, 16, aw, ah)
            end
        end

        local okED, ed = pcall(love.image.newImageData, 'src/sprites/mainmenu/stagecard_easy.png')
        if okED then difficultyEasyData = ed end
        local okND, nd = pcall(love.image.newImageData, 'src/sprites/mainmenu/stagecard_normal.png')
        if okND then difficultyNormalData = nd end
        local okHD, hd = pcall(love.image.newImageData, 'src/sprites/mainmenu/stagecard_hard.png')
        if okHD then difficultyHardData = hd end
    end

    M.reloadFonts()

    -- Scrolling parallax tiles behind units/goblins (519×286, match composite). Order: mainlayers1 → mainlayers2 → sheets.
    do
        local mb0 = uiConfig and uiConfig.mainMenuBackground or {}
        local spd1 = tonumber(mb0.mainlayers1ScrollSpeed)
        if spd1 == nil then spd1 = 18 end
        local spd2 = tonumber(mb0.mainlayers2ScrollSpeed)
        if spd2 == nil then spd2 = spd1 end

        local insertAt = 1

        local mlPaths1 = {
            'src/sprites/mainmenu/mainbackground/mainlayers1.png',
            'sprites/mainmenu/mainbackground/mainlayers1.png',
        }
        local okMl, mlImg = false, nil
        for _, p in ipairs(mlPaths1) do
            okMl, mlImg = pcall(love.graphics.newImage, p)
            if okMl and mlImg then break end
        end
        if okMl and mlImg then
            mlImg:setFilter('nearest', 'nearest')
            table.insert(layers, insertAt, {
                img = mlImg,
                speed = spd1,
                x = 0,
                scrollMatchComposite = true,
                compositeW = 519,
                compositeH = 286,
            })
            insertAt = insertAt + 1
        end

        local mlPaths2 = {
            'src/sprites/mainmenu/mainbackground/mainlayers2.png',
            'sprites/mainmenu/mainbackground/mainlayers2.png',
        }
        local okMl2, ml2Img = false, nil
        for _, p in ipairs(mlPaths2) do
            okMl2, ml2Img = pcall(love.graphics.newImage, p)
            if okMl2 and ml2Img then break end
        end
        if okMl2 and ml2Img then
            ml2Img:setFilter('nearest', 'nearest')
            table.insert(layers, insertAt, {
                img = ml2Img,
                speed = spd2,
                x = 0,
                scrollMatchComposite = true,
                compositeW = 519,
                compositeH = 286,
            })
        end
    end

    do
        -- Split background: units-sheet (left 353×286) + goblins-sheet (right 166×286) = 519×286 per frame (matches legacy main-sheet frame).
        local UNITS_FW, GOBLINS_FW = 353, 166
        local COMPOSITE_W = UNITS_FW + GOBLINS_FW
        local COMPOSITE_H = 286
        local SHEET_FRAMES = 9
        local mb = uiConfig and uiConfig.mainMenuBackground or {}
        local UNITS_FD = tonumber(mb.unitsFrameDur) or 0.26
        local GOBLINS_FD = tonumber(mb.goblinsFrameDur) or 0.15

        local function loadSheet(paths)
            local ok, img = false, nil
            for _, p in ipairs(paths) do
                ok, img = pcall(love.graphics.newImage, p)
                if ok and img then break end
            end
            return ok and img or nil
        end

        local function pushSheetLayer(img, opts)
            img:setFilter('nearest', 'nearest')
            local siw, sih = img:getDimensions()
            local fw, fh = opts.frameW, opts.frameH
            local quads = {}
            for fi = 1, SHEET_FRAMES do
                quads[fi] = love.graphics.newQuad((fi - 1) * fw, 0, fw, fh, siw, sih)
            end
            table.insert(layers, {
                img = img,
                speed = 0,
                x = 0,
                fullscreenCover = false,
                sheetAnim = true,
                splitComposite = true,
                compositeW = COMPOSITE_W,
                compositeH = COMPOSITE_H,
                offsetXInComposite = opts.offsetXInComposite,
                quads = quads,
                frameW = fw,
                frameH = fh,
                frameCount = SHEET_FRAMES,
                frameDur = opts.frameDur,
                frameIndex = 1,
                animT = 0,
            })
        end

        local unitsImg = loadSheet({
            'src/sprites/mainmenu/mainbackground/units-sheet.png',
            'sprites/mainmenu/mainbackground/units-sheet.png',
        })
        local goblinsImg = loadSheet({
            'src/sprites/mainmenu/mainbackground/goblins-sheet.png',
            'sprites/mainmenu/mainbackground/goblins-sheet.png',
        })

        if unitsImg and goblinsImg then
            pushSheetLayer(unitsImg, {
                frameW = UNITS_FW,
                frameH = COMPOSITE_H,
                offsetXInComposite = 0,
                frameDur = UNITS_FD,
            })
            pushSheetLayer(goblinsImg, {
                frameW = GOBLINS_FW,
                frameH = COMPOSITE_H,
                offsetXInComposite = UNITS_FW,
                frameDur = GOBLINS_FD,
            })
        else
            -- Legacy single-sheet fallback (9 × 519×286)
            local MAIN_BG_FRAME_W = 519
            local MAIN_BG_FRAME_H = 286
            local MAIN_BG_FRAME_DUR = 0.17
            local paths = {
                'src/sprites/mainmenu/mainbackground/main-sheet.png',
                'sprites/mainmenu/mainbackground/main-sheet.png',
            }
            local ok, img = false, nil
            for _, p in ipairs(paths) do
                ok, img = pcall(love.graphics.newImage, p)
                if ok then break end
            end
            if ok and img then
                img:setFilter('nearest', 'nearest')
                local siw, sih = img:getDimensions()
                local quads = {}
                for fi = 1, SHEET_FRAMES do
                    quads[fi] = love.graphics.newQuad(
                        (fi - 1) * MAIN_BG_FRAME_W,
                        0,
                        MAIN_BG_FRAME_W,
                        MAIN_BG_FRAME_H,
                        siw,
                        sih
                    )
                end
                table.insert(layers, {
                    img = img,
                    speed = 0,
                    x = 0,
                    fullscreenCover = true,
                    sheetAnim = true,
                    quads = quads,
                    frameW = MAIN_BG_FRAME_W,
                    frameH = MAIN_BG_FRAME_H,
                    frameCount = SHEET_FRAMES,
                    frameDur = MAIN_BG_FRAME_DUR,
                    frameIndex = 1,
                    animT = 0,
                })
            else
                print('Failed to load main menu background (units+goblins or main-sheet fallback)')
            end
        end
    end
    
    -- Initialize Dust (footprint = one 32px-sheet texel at battlefield scale; see drawMainMenuDustOverlay)
    for _ = 1, MAX_DUST do
        local glow = love.math.random() < 0.42
        table.insert(dust, {
            x = love.math.random(0, 1280),
            y = love.math.random(0, 720),
            glow = glow,
            phase = love.math.random() * math.pi * 2,
            speedX = (glow and love.math.random(-35, 35) or love.math.random(-50, 50)) / 10,
            speedY = (glow and love.math.random(-15, 15) or love.math.random(-20, 20)) / 10,
            alpha = love.math.random() * 0.45 + (glow and 0.35 or 0.22),
            t = love.math.random() * 100,
        })
    end

    local okShader, sh = pcall(love.graphics.newShader, menuBgShadowShaderCode)
    if okShader then
        menuBgShadowShader = sh
    end

    local okLShader, lsh = pcall(love.graphics.newShader, stageLockedShaderCode)
    if okLShader then
        stageLockedShader = lsh
    end

    local okWShader, wsh = pcall(love.graphics.newShader, solidWhiteShaderCode)
    if okWShader then
        solidWhiteShader = wsh
    end

    loaded = true
end

local pendingAction = nil
local pendingTimer = 0
local PENDING_DELAY = 0.15

-- Floating Text State
local floatingTexts = {}

function M.spendOriginite(amount)
    if amount <= 0 then return false end
    if originiteAmount < amount then return false end
    
    originiteAmount = originiteAmount - amount
    
    table.insert(floatingTexts, {
        text = "-" .. tostring(amount),
        color = {1, 0.2, 0.2, 1}, -- Red
        t = 0,
        enterDur = 0.12,
        holdDur = 0.65,
        exitDur = 0.35,
        dur = 0.12 + 0.65 + 0.35,
        alpha = 0,
        xOffset = 0,
        yOffset = 0
    })
    
    return true
end

-- Simple cooldown to prevent rapid re-clicks on main menu
local BUTTON_COOLDOWN = 0.3
M.inputCooldown = 0

-- Corner icon locks: keep true until you explicitly unlock elsewhere.
-- When locked, hover still works; click plays a quick shake instead of opening.
if M.collectionLocked == nil then
    M.collectionLocked = true
end
if M.achievementLocked == nil then
    M.achievementLocked = true
end

function M.updateCurrency(dt)
    -- Animate display currency
    if displayOriginite ~= originiteAmount then
        local diff = originiteAmount - displayOriginite
        if math.abs(diff) < 0.5 then
            displayOriginite = originiteAmount
        else
            displayOriginite = displayOriginite + diff * math.min(1, dt * 5)
        end
    end

    -- Update floating texts
    for i = #floatingTexts, 1, -1 do
        local ft = floatingTexts[i]
        ft.t = ft.t + dt

        local enterDur = math.max(0.001, ft.enterDur or 0.12)
        local holdDur = math.max(0.0, ft.holdDur or 0.65)
        local exitDur = math.max(0.001, ft.exitDur or 0.35)
        local totalDur = enterDur + holdDur + exitDur
        ft.dur = totalDur

        -- Slide/hold/fade animation (similar to jungsu popup)
        local xIn = 0
        local xOut = 0
        -- yOffset is added below the currency number.
        -- Larger yOffset means lower on screen.
        -- Enter: come from below (larger -> smaller), Exit: go back down (smaller -> larger).
        local yIn = 18
        local yHold = 10
        local yOut = 20

        if ft.t < enterDur then
            local p = easeOutCubic(ft.t / enterDur)
            ft.alpha = p
            ft.xOffset = 0
            ft.yOffset = lerp(yIn, yHold, p)
        elseif ft.t < (enterDur + holdDur) then
            ft.alpha = 1
            ft.xOffset = 0
            ft.yOffset = yHold
        else
            local p = clamp((ft.t - enterDur - holdDur) / exitDur, 0, 1)
            local pe = easeOutCubic(p)
            ft.alpha = 1 - p
            ft.xOffset = 0
            ft.yOffset = lerp(yHold, yOut, pe)
        end

        if ft.t >= totalDur then
            table.remove(floatingTexts, i)
        end
    end
end

function M.update(dt, vx, vy)
    M.updateCurrency(dt)

    -- Update menu sound volumes based on settings
    do
        local baseVol = (uiConfig and uiConfig.menuSettings and uiConfig.menuSettings.sfxVolume) or 1.0
        -- Use 1.6 gain as originally set in the loading logic
        if menuHoverSound and menuHoverSound.setVolume then
            menuHoverSound:setVolume(baseVol * 1.6)
        end
        if menuClickSound and menuClickSound.setVolume then
            menuClickSound:setVolume(baseVol * 1.6)
        end
        if stageUnlockSound and stageUnlockSound.setVolume then
            stageUnlockSound:setVolume(baseVol * 1.8)
        end
    end

    -- Stage select overlay animation + menu fade/float flow
    do
        local st = M.stageSelect

        -- 1) Transition flow for menu fade/float
        do
            local f = M._stageSelectFlow
            local uiScale = (uiConfig and uiConfig.scale) or 1
            local logoFloat = (f and f.floatLogoPx or 18) * uiScale
            local btnFloat = (f and f.floatButtonsPx or 18) * uiScale

            if f and f.active and f.phase == 'hide' then
                f.t = (f.t or 0) + dt
                local p = easeOutCubic((f.t or 0) / math.max(0.001, f.hideDur or 0.30))
                M._menuFadeAlpha = 1 - p
                M._menuLogoOffsetY = -logoFloat * p
                M._menuButtonsOffsetY = btnFloat * p
                if (f.t or 0) >= (f.hideDur or 0.30) then
                    -- Fully hidden, small gap before stage window enters
                    M._menuFadeAlpha = 0
                    M._menuLogoOffsetY = -logoFloat
                    M._menuButtonsOffsetY = btnFloat
                    f.phase = 'gap'
                    f.t = 0
                end
            elseif f and f.active and f.phase == 'gap' then
                f.t = (f.t or 0) + dt
                -- Keep hidden during the gap
                M._menuFadeAlpha = 0
                M._menuLogoOffsetY = -logoFloat
                M._menuButtonsOffsetY = btnFloat
                if (f.t or 0) >= (f.gapDur or 0.10) then
                    openStageSelect(uiConfig)
                    f.phase = 'idle'
                    f.active = false
                    f.t = 0
                end
            elseif f and f.active and f.phase == 'show' then
                f.t = (f.t or 0) + dt
                local p = easeInOutCubic((f.t or 0) / math.max(0.001, f.showDur or 0.22))
                M._menuFadeAlpha = p
                M._menuLogoOffsetY = -logoFloat * (1 - p)
                M._menuButtonsOffsetY = btnFloat * (1 - p)
                if (f.t or 0) >= (f.showDur or 0.22) then
                    M._menuFadeAlpha = 1
                    M._menuLogoOffsetY = 0
                    M._menuButtonsOffsetY = 0
                    f.phase = 'idle'
                    f.active = false
                    f.t = 0
                end
            else
                -- Default menu visuals based on whether stage select is open.
                -- Important: keep menu hidden for the ENTIRE time the stage select overlay is active
                -- (including during the 'leave' phase) to avoid a one-frame pop.
                if st and st.active then
                    M._menuFadeAlpha = 0
                    M._menuLogoOffsetY = -logoFloat
                    M._menuButtonsOffsetY = btnFloat
                elseif not (f and f.active) then
                    M._menuFadeAlpha = 1
                    M._menuLogoOffsetY = 0
                    M._menuButtonsOffsetY = 0
                end
            end
        end

            -- 2) Stage window spring slide
            if st and st.active then
                -- Spring slide like pause overlay
                local cfg = (uiConfig and uiConfig.pauseOverlay and uiConfig.pauseOverlay.spring) or { k = 90, damping = 14, maxVel = 2000 }
                local k = tonumber(cfg.k or 90) or 90
                local damping = tonumber(cfg.damping or 14) or 14
                local maxVel = tonumber(cfg.maxVel or 2000) or 2000

                -- Closing should feel snappier than opening (reduce perceived "gap" before menu returns)
                if st.phase == 'leave' then
                    k = k * 1.35
                    damping = damping * 1.0
                    maxVel = maxVel * 1.5
                end
                local dy = (st.targetY or 0) - (st.y or 0)
                st.v = (st.v or 0) + dy * k * dt
                -- Damping (approx critically damped)
                local dmul = math.exp(-damping * dt)
                st.v = st.v * dmul
                st.v = clamp(st.v, -maxVel, maxVel)
                st.y = (st.y or 0) + st.v * dt

                local snapEps = st.snapEps or 0.5
                local velEps = 10
                if st.phase == 'leave' then
                    snapEps = math.max(snapEps, 2.0)
                    velEps = 35
                end

                if math.abs(dy) <= snapEps and math.abs(st.v) <= velEps then
                    st.y = st.targetY or 0
                    st.v = 0
                    if st.phase == 'leave' then
                        st.active = false
                        st.phase = 'idle'
                        st.stageRects = nil
                        -- When window is fully gone, bring menu back naturally
                        do
                            local f = M._stageSelectFlow
                            if f then
                                f.active = true
                                f.phase = 'show'
                                f.t = 0
                            end
                        end
                    else
                        st.phase = 'idle'
                    end
                end

                -- Difficulty selector spring slide
                if st.diffActive or (st.diffY and st.diffY < (uiConfig.virtual.H or 720)) then
                    local H = (uiConfig and uiConfig.virtual and uiConfig.virtual.H) or 720
                    -- For "pop-in" effect, we can keep diffY at 0 when active
                    -- If closing (buttons animating out), keep window visible (0) until finished
                    local d_target = (st.diffActive or st.diffClosing) and 0 or H
                    local k_diff = 110
                    local damp_diff = 16
                    local dy_diff = d_target - (st.diffY or H)
                    st.diffV = (st.diffV or 0) + dy_diff * k_diff * dt
                    st.diffV = st.diffV * math.exp(-damp_diff * dt)
                    st.diffY = (st.diffY or H) + st.diffV * dt
                    if math.abs(dy_diff) < 0.5 and math.abs(st.diffV) < 10 then
                        st.diffY = d_target
                        st.diffV = 0
                    end
                end

                -- Per-button appear animation for difficulty (Staggered Pop-in with impact)
                st.diffAppearProg = st.diffAppearProg or {0, 0, 0}
                st.diffTimers = st.diffTimers or {0, 0, 0}

                -- Determine if the stage window has moved up enough to start popping buttons
                local H = (uiConfig and uiConfig.virtual and uiConfig.virtual.H) or 720
                local stageCleared = (st.y or 0) <= -H * 0.8 -- Start when stage window is 80% gone
                
                for i = 1, 3 do
                    local delay = (i - 1) * 0.22 -- More distinct sequence
                    
                    if st.diffActive and stageCleared then
                        -- Moderated speed for a smoother "jelly" rise
                        st.diffTimers[i] = math.min(1.5, st.diffTimers[i] + dt * 1.6) 
                    elseif not st.diffActive then
                        -- Sequential close: 3 (Right) -> 2 (Normal) -> 1 (Left)
                        local proceed = false
                        if i == 3 then
                            proceed = true
                        elseif i == 2 then
                            -- Start closing when 3 is significantly halfway gone
                            if st.diffAppearProg and st.diffAppearProg[3] <= 0.8 then proceed = true end
                        elseif i == 1 then
                            if st.diffAppearProg and st.diffAppearProg[2] <= 0.8 then proceed = true end
                        end
                        
                        if proceed then
                            st.diffTimers[i] = math.max(0, st.diffTimers[i] - dt * 3.5)
                        end
                    end

                    -- Normalize 't' relative to delay: 0.8s duration for the full spring settle
                    local t = clamp((st.diffTimers[i] - delay) / 0.8, 0, 1.5)
                    st.diffAppearProg[i] = t
                end

                -- When closing difficulty, wait for buttons to retract before bringing stage window down
                if st.diffClosing then
                    if st.diffAppearProg and st.diffAppearProg[1] <= 0.01 then
                        st.targetY = 0
                        st.diffClosing = false
                    end
                end

            if st._dropSfxT ~= nil and not st._dropSfxPlayed then
                st._dropSfxT = st._dropSfxT - dt
                if st._dropSfxT <= 0 then
                    playStageWindowDropSfx()
                    st._dropSfxPlayed = true
                end
            end

            -- Stage overlay visibility fraction for back button fade
            do
                local H = (uiConfig and uiConfig.virtual and uiConfig.virtual.H) or 720
                -- Calculate combined visibility from both stage select and difficulty select
                local stageVis = clamp(((st.y or 0) + H) / math.max(1, H), 0, 1)
                local diffVis = clamp((H - (st.diffY or H)) / math.max(1, H), 0, 1)
                local totalVis = math.max(stageVis, diffVis)
                
                local targetA = (st.phase == 'leave') and 0 or totalVis
                -- Smooth alpha (critically damped-ish)
                if st.back then
                    st.back.alpha = lerp(st.back.alpha or 0, targetA, dt * 10)
                end
            end

            -- Back button hover animation while stage select is open
            if backButtonImg and st.back then
                local mx, my = vx or -9999, vy or -9999
                local iw, ih = backButtonImg:getDimensions()
                local baseCx, baseCy = 60, 60
                local baseScale = 0.9
                -- Also ease scale in/out with alpha so it doesn't pop
                local a = clamp(st.back.alpha or 0, 0, 1)
                local scale = (st.back.scale or baseScale)
                local w, h = iw * scale, ih * scale
                st.back.rect = { x = baseCx - w/2, y = baseCy - h/2, w = w, h = h }
                local r = st.back.rect
                local hovering = (mx >= r.x and mx <= r.x + r.w and my >= r.y and my <= r.y + r.h)
                if a > 0.05 and hovering and not st.back._hovered then
                    if menuHoverSound then
                        if menuHoverSound:isPlaying() then menuHoverSound:stop() end
                        menuHoverSound:play()
                    end
                end
                st.back._hovered = hovering
                local target = baseScale
                if st.back.pressed then
                    target = 0.85
                    st.back.scale = st.back.scale + (target - st.back.scale) * math.min(1, dt * 20)
                elseif hovering then
                    target = 1.0
                    st.back.scale = st.back.scale + (target - st.back.scale) * math.min(1, dt * 12)
                else
                    st.back.scale = st.back.scale + (target - st.back.scale) * math.min(1, dt * 10)
                end
                -- Blend toward a smaller scale when alpha is low (appear/disappear)
                local appearScale = lerp(0.82, 1.0, a)
                st.back._drawScale = (st.back.scale or baseScale) * appearScale
            end

            -- Stage card hover + smooth hover progress
            do
                local mx, my = vx or -9999, vy or -9999
                local oy = math.floor((st.y or 0) + 0.5)
                local layout = getStageSelectCardLayout(uiConfig, st, oy)

                local prevHovered = st.hoveredIndex
                local candidate = nil
                if layout then
                    -- Build rects for hit testing.
                    st.stageRects = {}
                    for i = 1, (layout.cols or 3) do
                        local x = layout.x0 + (i - 1) * (layout.cardW * layout.scale + layout.gap)
                        local y = layout.y0
                        local w = layout.cardW * layout.scale
                        local h = layout.cardH * layout.scale
                        local r = { x = x, yBase = y, y = y, w = w, h = h, s = layout.scale }
                        if i == 1 and stageCardStage1Img then
                            local bw, bh = stageCardStage1Img:getWidth(), stageCardStage1Img:getHeight()
                            local bx = math.floor(x + (layout.cardW * layout.scale - bw * layout.scale) * 0.5 + 0.5)
                            local by = math.floor(y + (layout.cardH * layout.scale - bh * layout.scale) * 0.5 + 0.5)
                            r.stage1X = bx
                            r.stage1YBase = by
                            r.stage1Y = by
                        end
                        if i == 2 and stageCardStage2Img then
                            local bw, bh = stageCardStage2Img:getWidth(), stageCardStage2Img:getHeight()
                            local bx = math.floor(x + (layout.cardW * layout.scale - bw * layout.scale) * 0.5 + 0.5)
                            local by = math.floor(y + (layout.cardH * layout.scale - bh * layout.scale) * 0.5 + 0.5)
                            r.stage2X = bx
                            r.stage2YBase = by
                            r.stage2Y = by
                        end
                        if i == 3 and stageCardStage3Img then
                            local bw, bh = stageCardStage3Img:getWidth(), stageCardStage3Img:getHeight()
                            local bx = math.floor(x + (layout.cardW * layout.scale - bw * layout.scale) * 0.5 + 0.5)
                            local by = math.floor(y + (layout.cardH * layout.scale - bh * layout.scale) * 0.5 + 0.5)
                            r.stage3X = bx
                            r.stage3YBase = by
                            r.stage3Y = by
                        end
                        st.stageRects[i] = r

                        -- Pixel-perfect hit: must be over non-transparent sprite pixel
                        local data = (i == 1) and stageCard1Data or stageCardHideData
                        if data then
                            -- Keep hover range tight to the visible card silhouette.
                            local radius = (prevHovered == i) and 2 or 1
                            if alphaHitImageData(data, mx, my, x, y, layout.scale, radius, 0.05) then
                                candidate = i
                            elseif i == 1 and stageCardStage1Data and r.stage1X and r.stage1YBase then
                                -- stage1.png hover should count as hovering the leftmost stage card.
                                if alphaHitImageData(stageCardStage1Data, mx, my, r.stage1X, r.stage1YBase, layout.scale, radius, 0.05) then
                                    candidate = 1
                                end
                            elseif i == 2 and stageCardStage2Data and r.stage2X and r.stage2YBase then
                                -- stage2.png hover should count as hovering the second stage card.
                                if alphaHitImageData(stageCardStage2Data, mx, my, r.stage2X, r.stage2YBase, layout.scale, radius, 0.05) then
                                    candidate = 2
                                end
                            elseif i == 3 and stageCardStage3Data and r.stage3X and r.stage3YBase then
                                -- stage3.png hover should count as hovering the third stage card.
                                if alphaHitImageData(stageCardStage3Data, mx, my, r.stage3X, r.stage3YBase, layout.scale, radius, 0.05) then
                                    candidate = 3
                                end
                            end
                        else
                            -- Fallback to rect if ImageData missing
                            if mx >= x and mx <= x + w and my >= y and my <= y + h then
                                candidate = i
                            end
                        end
                    end
                else
                    st.stageRects = nil
                end

                -- Grace period to avoid flicker at ambiguous edges
                local graceDur = 0.10
                if candidate == nil and prevHovered ~= nil then
                    st.hoverGraceT = (st.hoverGraceT or 0) + dt
                    if (st.hoverGraceT or 0) <= graceDur then
                        candidate = prevHovered
                    end
                else
                    st.hoverGraceT = 0
                end

                st.hoveredIndex = candidate
                if candidate and candidate ~= prevHovered then
                    if menuHoverSound then
                        if menuHoverSound:isPlaying() then menuHoverSound:stop() end
                        menuHoverSound:play()
                    end
                end

                st.hoverProg = st.hoverProg or {}
                st.pressedProg = st.pressedProg or {}
                st.clickFeedbacks = st.clickFeedbacks or {}

                local cols = (layout and layout.cols) or 3
                for i = 1, cols do
                    local hTarget = (st.hoveredIndex == i) and 1 or 0
                    st.hoverProg[i] = lerp(st.hoverProg[i] or 0, hTarget, dt * 14)

                    -- Click feedback timer
                    if st.clickFeedbacks[i] and st.clickFeedbacks[i] > 0 then
                        st.clickFeedbacks[i] = st.clickFeedbacks[i] - dt
                        if st.clickFeedbacks[i] < 0 then st.clickFeedbacks[i] = 0 end
                    end

                    -- Shake feedback timer
                    st.shakeFeedbacks = st.shakeFeedbacks or {}
                    if st.shakeFeedbacks[i] and st.shakeFeedbacks[i] > 0 then
                        st.shakeFeedbacks[i] = st.shakeFeedbacks[i] - dt
                        if st.shakeFeedbacks[i] < 0 then st.shakeFeedbacks[i] = 0 end
                    end

                    -- Pressed target is 1 if mouse is held OR if click feedback is active
                    local isClicking = (st.clickFeedbacks[i] and st.clickFeedbacks[i] > 0)
                    local pTarget = (st.pressedIndex == i or isClicking) and 1 or 0
                    
                    -- Use a slightly faster lerp (25) to ensure it reaches full depth quickly even on short clicks
                    st.pressedProg[i] = lerp(st.pressedProg[i] or 0, pTarget, dt * 25)
                end

                st.unlockedStages = st.unlockedStages or { [1] = true, [2] = false, [3] = false }
                if not st.prevUnlockedStages then
                    st.prevUnlockedStages = {}
                    for k, v in pairs(st.unlockedStages) do
                        st.prevUnlockedStages[k] = v
                    end
                end
                st.unlockAnims = st.unlockAnims or {}
                st.newStages = st.newStages or {}

                for i = 1, 3 do
                    local currentlyUnlocked = (st.unlockedStages[i] == true)
                    local previouslyUnlocked = (st.prevUnlockedStages[i] == true)

                    if currentlyUnlocked and not previouslyUnlocked then
                        -- Trigger juicy unlock animation!
                        st.unlockAnims[i] = {
                            t = 0,
                            duration = 1.6,
                            active = true,
                        }
                        st.newStages[i] = true -- Show "NEW" badge
                        -- Sound is disabled per user request
                    elseif not currentlyUnlocked and previouslyUnlocked then
                        st.unlockAnims[i] = nil
                        st.newStages[i] = nil
                    end

                    st.prevUnlockedStages[i] = currentlyUnlocked
                end

                -- Update unlock animations
                for i = 1, 3 do
                    local anim = st.unlockAnims[i]
                    if anim and anim.active then
                        anim.t = anim.t + dt
                        if anim.t >= anim.duration then
                            anim.active = false
                            anim.t = anim.duration
                        end
                    end
                end
            end

            -- 4) Difficulty hover & click progress
            if st.diffY and st.diffY < (uiConfig.virtual.H or 720) then
                local mx, my = vx or -9999, vy or -9999
                -- Force dy to 0 so hitboxes are centered even while diffY is transitioning
                local dy = 0 
                local diffLayout = getDifficultyLayout(uiConfig, dy)
                local candidateDiff = nil
                
                if diffLayout then
                    st.diffRects = {}
                    for i = 1, 3 do
                        local x = diffLayout.x0 + (i-1)*(diffLayout.cardW*diffLayout.scale + diffLayout.gap)
                        local y = diffLayout.y0
                        st.diffRects[i] = { x = x, y = y, w = diffLayout.cardW * diffLayout.scale, h = diffLayout.cardH * diffLayout.scale, s = diffLayout.scale }

                        local imgData = (i==1) and difficultyEasyData or (i==2 and difficultyNormalData) or difficultyHardData
                        if imgData then
                            if alphaHitImageData(imgData, mx, my, x, y, diffLayout.scale, 1, 0.05) then
                                candidateDiff = i
                            end
                        end
                    end
                else
                    st.diffRects = nil
                end
                
                st.diffHoverIdx = candidateDiff
                
                st.diffHoverProg = st.diffHoverProg or {0,0,0}
                st.diffPressedProg = st.diffPressedProg or {0,0,0}
                st.diffClickFeedbacks = st.diffClickFeedbacks or {0,0,0}
                
                for i = 1, 3 do
                    local ht = (st.diffHoverIdx == i) and 1 or 0
                    st.diffHoverProg[i] = lerp(st.diffHoverProg[i] or 0, ht, dt * 14)
                    
                    if st.diffClickFeedbacks[i] and st.diffClickFeedbacks[i] > 0 then
                        st.diffClickFeedbacks[i] = st.diffClickFeedbacks[i] - dt
                    end

                    -- diffShakeFeedbacks update
                    st.diffShakeFeedbacks = st.diffShakeFeedbacks or {}
                    if st.diffShakeFeedbacks[i] and st.diffShakeFeedbacks[i] > 0 then
                        st.diffShakeFeedbacks[i] = st.diffShakeFeedbacks[i] - dt
                        if st.diffShakeFeedbacks[i] < 0 then st.diffShakeFeedbacks[i] = 0 end
                    end
                    
                    local pt = (st.diffPressedIdx == i or (st.diffClickFeedbacks[i] and st.diffClickFeedbacks[i] > 0)) and 1 or 0
                    st.diffPressedProg[i] = lerp(st.diffPressedProg[i] or 0, pt, dt * 25)
                end
            end
        end
    end

    -- Tick input cooldown
    if M.inputCooldown and M.inputCooldown > 0 then
        M.inputCooldown = M.inputCooldown - dt
        if M.inputCooldown < 0 then M.inputCooldown = 0 end
    end

    -- Tick corner locked shake animations
    if M.collectionShake then
        M.collectionShake.t = (M.collectionShake.t or 0) + dt
        local dur = M.collectionShake.dur or 0
        if dur > 0 and (M.collectionShake.t or 0) >= dur then
            M.collectionShake = nil
        end
    end
    if M.achievementShake then
        M.achievementShake.t = (M.achievementShake.t or 0) + dt
        local dur = M.achievementShake.dur or 0
        if dur > 0 and (M.achievementShake.t or 0) >= dur then
            M.achievementShake = nil
        end
    end

    -- Handle pending action
    if pendingAction then
        pendingTimer = pendingTimer - dt
        if pendingTimer <= 0 then
            local act = pendingAction
            pendingAction = nil
            
            if act == 'open_exit_modal' then
                M.openConfirm(uiConfig, 'exit', lang.getText('menu_exit_confirm', (uiConfig and uiConfig.menuSettings and uiConfig.menuSettings.language) or 'ko'))
                return nil
            else
                -- Special case: Play opens stage select overlay (no immediate transition)
                if act == 'play' then
                    -- Do not allow during exit confirm
                    if not (M.exitConfirm and M.exitConfirm.active) then
                        beginStageSelectFlow(uiConfig)
                    end
                    return nil
                end
                return act
            end
        end
    end

    if not loaded then loadLayers() end
    for _, layer in ipairs(layers) do
        if layer.sheetAnim then
            layer.animT = (layer.animT or 0) + dt
            local fd = layer.frameDur or 0.17
            while layer.animT >= fd do
                layer.animT = layer.animT - fd
                local fc = layer.frameCount or 1
                layer.frameIndex = ((layer.frameIndex or 1) % fc) + 1
            end
        end
        -- Move from Right to Left (negative speed)
        layer.x = (layer.x - layer.speed * dt) % layer.img:getWidth()
    end
    
    -- Update Dust
    for _, p in ipairs(dust) do
        p.x = p.x + p.speedX * dt
        p.y = p.y + p.speedY * dt
        p.t = p.t + dt
        
        -- Wrap
        if p.x < 0 then p.x = 1280 end
        if p.x > 1280 then p.x = 0 end
        if p.y < 0 then p.y = 720 end
        if p.y > 720 then p.y = 0 end
    end
    
    -- Update logo drop animation (smooth overshoot then settle)
    stepDropAnim(logoAnim, dt)

    -- Difficulty title slide (stage1title / stage2title)
    do
        local st = M.stageSelect
        if shouldAnimateDiffTitle(st) then
            local dc = (uiConfig and uiConfig.stageSelectOverlay and uiConfig.stageSelectOverlay.difficultyTitle) or {}
            applyDiffTitleCfg(dc)
            stepDiffTitleAnim(diffTitleAnim, dt)
        end
    end
    
    -- Update exit confirmation modal animation (spring)
    -- Match in-game restart modal exactly: same spring constants, same hover logic
    local ec = M.exitConfirm
    if ec.active then
        local rc = (uiConfig and uiConfig.restartConfirm) or {}
        local spring = rc.spring or {}
        local k = spring.k or 90
        local d = spring.damping or 12
        local maxV = spring.maxVel or 2000
        
        local target = ec.targetY
        if ec.leaving then
             target = (uiConfig and uiConfig.virtual and uiConfig.virtual.H) or 720
        end

        local a = (target - ec.y) * k - d * ec.v
        ec.v = ec.v + a * dt
        if ec.v > maxV then ec.v = maxV elseif ec.v < -maxV then ec.v = -maxV end
        ec.y = ec.y + ec.v * dt
        
        -- If leaving and moved off-screen, deactivate immediately
        if ec.leaving then
             local H = (uiConfig and uiConfig.virtual and uiConfig.virtual.H) or 720
             if ec.y >= (H - 1) then
                 ec.active = false
                 ec.leaving = false
             end
        elseif math.abs(ec.v) < 0.02 and math.abs(target - ec.y) < 0.5 then
             ec.y = target
             ec.v = 0
        end
        
        -- Hover underline animation (calculate mouse position directly like in-game modal)
        local hu = rc.hoverUnderline
        if hu and hu.enabled ~= false and (not ec.leaving) then
            ec.ulYesProg = ec.ulYesProg or 0
            ec.ulNoProg = ec.ulNoProg or 0
            
            -- Use passed vx/vy if available
            local mvx, mvy = vx or 0, vy or 0
            
            local function over(r)
                return r and mvx >= r.x and mvx <= r.x + r.w and mvy >= r.y and mvy <= r.y + r.h
            end
            
            local hoverYes = over(ec.rectYes)
            local hoverNo = over(ec.rectNo)
            
            local drawDur = math.max(hu.drawDurSec or 0.15, 0.001)
            local retractDur = math.max(hu.retractDurSec or 0.10, 0.001)
            local growRate = dt / drawDur
            local shrinkRate = dt / retractDur
            
            if hoverYes then
                ec.ulYesProg = ec.ulYesProg + growRate
            else
                ec.ulYesProg = ec.ulYesProg - shrinkRate
            end
            
            if hoverNo then
                ec.ulNoProg = ec.ulNoProg + growRate
            else
                ec.ulNoProg = ec.ulNoProg - shrinkRate
            end
            
            -- Clamp to [0, 1]
            if ec.ulYesProg < 0 then ec.ulYesProg = 0 elseif ec.ulYesProg > 1 then ec.ulYesProg = 1 end
            if ec.ulNoProg < 0 then ec.ulNoProg = 0 elseif ec.ulNoProg > 1 then ec.ulNoProg = 1 end
        end
    end

    -- Button hover animation (generous rect hit; disabled while stage select is open)
    local menuVisible = (tonumber(M._menuFadeAlpha or 1.0) or 1.0) > 0.05
    local menuHoverEnabled = menuVisible and (not (M.stageSelect and M.stageSelect.active)) and not (M.exitConfirm and M.exitConfirm.active)
    if menuHoverEnabled and M.buttons and (menuButtonImg or menuPlayButtonImg or menuOptionButtonImg or menuQuitButtonImg) then
        local mx, my = vx or -9999, vy or -9999

        local canHover = (M.inputCooldown == 0)
        local hoverIdx = canHover and menuMainButtonPickHoverIndex(M.buttons, mx, my) or nil

        local hoveredId = nil
        for i, btn in ipairs(M.buttons) do
            btn.scale = btn.scale or 1.0
            local hovering = hoverIdx == i
            
            local target = 1.0
            if btn.pressed and M.inputCooldown == 0 then
                -- Shrink when pressed (same ratio as old 1.05 vs 1.15 base)
                target = 1.05 / 1.15
                -- Faster response for press
                btn.scale = btn.scale + (target - btn.scale) * math.min(1, dt * 20)
            elseif hovering then
                -- Grow while hovering (same ratio as old 1.3 vs 1.15 base → ~1.13 at 1×)
                target = 1.3 / 1.15
                btn.scale = btn.scale + (target - btn.scale) * math.min(1, dt * 12)
            else
                -- Return smoothly to 1× when not hovering
                target = 1.0
                btn.scale = btn.scale + (target - btn.scale) * math.min(1, dt * 10)
            end
            if M.inputCooldown > 0 then
                btn.pressed = false
            end

            if hovering then
                hoveredId = btn.id or i
            end
        end

        if hoveredId ~= (M._lastMenuHoverId) then
            if hoveredId and menuHoverSound then
                if menuHoverSound:isPlaying() then menuHoverSound:stop() end
                menuHoverSound:play()
            end
            M._lastMenuHoverId = hoveredId
        end
    else
        M._lastMenuHoverId = nil
    end
    
    local function cornerHoverSound()
        if menuHoverSound then
            if menuHoverSound:isPlaying() then menuHoverSound:stop() end
            menuHoverSound:play()
        end
    end

    M.upgradeState = M.upgradeState or { scale = 1.0 }
    M.collectionState = M.collectionState or { scale = 1.0 }
    M.achievementState = M.achievementState or { scale = 1.0 }
    if menuHoverEnabled then
        local mx, my = vx or -9999, vy or -9999
        local upgradeHovering = M.upgradeRect and mx >= M.upgradeRect.x and mx <= M.upgradeRect.x + M.upgradeRect.w
            and my >= M.upgradeRect.y and my <= M.upgradeRect.y + M.upgradeRect.h
        local collectionHovering = M.collectionRect and mx >= M.collectionRect.x and mx <= M.collectionRect.x + M.collectionRect.w
            and my >= M.collectionRect.y and my <= M.collectionRect.y + M.collectionRect.h
        local achievementHovering = M.achievementRect and mx >= M.achievementRect.x and mx <= M.achievementRect.x + M.achievementRect.w
            and my >= M.achievementRect.y and my <= M.achievementRect.y + M.achievementRect.h

        if upgradeHovering and not M._upgradeHovering then cornerHoverSound() end
        if collectionHovering and not M._collectionHovering then cornerHoverSound() end
        if achievementHovering and not M._achievementHovering then cornerHoverSound() end
        M._upgradeHovering = upgradeHovering
        M._collectionHovering = collectionHovering
        M._achievementHovering = achievementHovering

        M.upgradeState = updateMainMenuCornerHover(M.upgradeState, M.upgradeRect, dt, mx, my, M.inputCooldown)
        M.collectionState = updateMainMenuCornerHover(M.collectionState, M.collectionRect, dt, mx, my, M.inputCooldown)
        M.achievementState = updateMainMenuCornerHover(M.achievementState, M.achievementRect, dt, mx, my, M.inputCooldown)
    else
        M._upgradeHovering = nil
        M._collectionHovering = nil
        M._achievementHovering = nil
    end

    M._collectionHintAlpha = M._collectionHintAlpha or 0
    local colHintTarget = (menuHoverEnabled and M.collectionLocked and M._collectionHovering) and 1 or 0
    M._collectionHintAlpha = M._collectionHintAlpha + (colHintTarget - M._collectionHintAlpha) * math.min(1, dt * 14)
    M._achievementHintAlpha = M._achievementHintAlpha or 0
    local achHintTarget = (menuHoverEnabled and M.achievementLocked and M._achievementHovering) and 1 or 0
    M._achievementHintAlpha = M._achievementHintAlpha + (achHintTarget - M._achievementHintAlpha) * math.min(1, dt * 14)
end

local function drawCornerLockedHint(ui, W, H, menuA, currentLang, rect, cfg, hintAlpha, hintKey)
    local alpha = (hintAlpha or 0) * menuA
    if alpha < 0.02 or not rect then return end

    local ccfg = cfg or {}
    local hint = lang.getText(hintKey, currentLang)
    if not hint or hint == hintKey then
        hint = lang.getText('menu_full_version_locked_hint', currentLang)
    end

    local font = originiteFont or menuFont or love.graphics.getFont()
    love.graphics.setFont(font)
    local textScale = tonumber(ccfg.lockedHintScale) or 0.95
    local pad = tonumber(ccfg.lockedHintPadPx) or 6
    local textNudgeY = tonumber(ccfg.lockedHintTextOffsetY) or -2
    local tw = font:getWidth(hint) * textScale
    local lineH = font:getHeight() * textScale
    local boxW = math.ceil(tw + pad * 2)
    local boxH = math.ceil(lineH + pad * 2)
    local gap = tonumber(ccfg.lockedHintGapPx) or 8

    local r = rect
    local boxX = math.floor(r.x + r.w / 2 - boxW / 2)
    local boxY = math.floor(r.y - gap - boxH)
    if boxX < 6 then boxX = 6 end
    if boxX + boxW > W - 6 then boxX = W - 6 - boxW end
    if boxY < 6 then boxY = 6 end

    local fillA = 0.92 * alpha
    local textCol = { 0.95, 0.9, 0.78, alpha }
    local fillCol = { 0.06, 0.05, 0.08, fillA }

    local tip = ui and ui.tooltip
    if tip and tip.drawPixelRoundedRect then
        tip:drawPixelRoundedRect(boxX, boxY, boxW, boxH, fillCol, fillCol)
    else
        love.graphics.setColor(fillCol)
        love.graphics.rectangle('fill', boxX, boxY, boxW, boxH)
    end

    love.graphics.setColor(textCol)
    local textX = math.floor(boxX + (boxW - tw) * 0.5 + 0.5)
    local textY = math.floor(boxY + pad + textNudgeY + 0.5)
    love.graphics.print(hint, textX, textY, 0, textScale, textScale)
    love.graphics.setColor(1, 1, 1, 1)
end

local function drawStageLockedHint(ui, rect, alpha, stageKey)
    if not (ui and rect and alpha and alpha > 0.02) then return end
    local currentLang = (ui.menuSettings and ui.menuSettings.language) or 'ko'
    local hint
    if stageKey == 3 then
        hint = lang.getText('menu_full_version_locked_hint', currentLang)
        if hint == 'menu_full_version_locked_hint' then
            hint = lang.getText('menu_full_version_locked_hint', currentLang)
        end
    elseif stageKey == 2 then
        hint = lang.getText('menu_stage_2_locked_hint', currentLang)
        if hint == 'menu_stage_2_locked_hint' then
            hint = (currentLang == 'en')
                and 'Clear Open Forest on Normal to unlock this stage.'
                or (currentLang == 'ja')
                    and '開けた森のノーマルをクリアすると解放されます。'
                    or '열린 숲 보통 난이도를 클리어하면 해금됩니다.'
        end
    else
        hint = (currentLang == 'en')
            and 'Clear the previous stage to unlock this.'
            or '이전 스테이지를 클리어하면 해금됩니다.'
    end

    if currentLang ~= 'ko' then
        local hintKey = (stageKey == 3) and 'menu_full_version_locked_hint'
            or ((stageKey == 2) and 'menu_stage_2_locked_hint' or 'menu_difficulty_locked_hint')
        hint = lang.getText(hintKey, currentLang)
        if hint == hintKey then
            hint = (stageKey == 2)
                and 'Clear Open Forest on Normal to unlock this stage.'
                or 'Clear the previous stage to unlock this.'
        end
    end

    local oldFont = love.graphics.getFont()
    local font = menuFont or oldFont
    love.graphics.setFont(font)
    local W = (ui.virtual and ui.virtual.W) or 1280
    local textScale = 0.9
    local pad = 7
    local tw = font:getWidth(hint) * textScale
    local th = font:getHeight() * textScale
    local boxW = math.ceil(tw + pad * 2)
    local boxH = math.ceil(th + pad * 2)
    local boxX = math.floor(rect.x + rect.w * 0.5 - boxW * 0.5 + 0.5)
    local boxY = math.floor(rect.y + rect.h + 10 + 0.5)
    if boxX < 8 then boxX = 8 end
    if boxX + boxW > W - 8 then boxX = W - 8 - boxW end
    local H = (ui.virtual and ui.virtual.H) or 720
    if boxY + boxH > H - 8 then boxY = math.floor(rect.y - boxH - 10 + 0.5) end
    if boxY < 8 then boxY = 8 end

    local a = math.min(1, alpha)
    local fillCol = { 0.06, 0.05, 0.08, 0.92 * a }
    local textCol = { 0.95, 0.90, 0.78, a }
    local tip = ui.tooltip
    if tip and tip.drawPixelRoundedRect then
        tip:drawPixelRoundedRect(boxX, boxY, boxW, boxH, fillCol, fillCol)
    else
        love.graphics.setColor(fillCol)
        love.graphics.rectangle('fill', boxX, boxY, boxW, boxH)
    end
    love.graphics.setColor(textCol)
    love.graphics.print(hint, math.floor(boxX + pad + 0.5), math.floor(boxY + pad - 1 + 0.5), 0, textScale, textScale)
    love.graphics.setFont(oldFont)
    love.graphics.setColor(1, 1, 1, 1)
end

local function syncStageUnlocksFromClears()
    local st = M.stageSelect
    if not st then return end
    if st.unlockedStages == nil then
        st.unlockedStages = { [1] = true, [2] = false, [3] = false }
    end
    local cleared = st.clearedDifficulties or {}
    st.unlockedStages[1] = true
    st.unlockedStages[2] = cleared[1] and cleared[1][2] == true
    st.unlockedStages[3] = false
end

local function isStageUnlocked(stageKey)
    local st = M.stageSelect
    if not st then return true end
    syncStageUnlocksFromClears()
    if stageKey == 1 then return true end
    if stageKey == 3 then return false end
    return st.unlockedStages[stageKey] == true
end

local function isDifficultyUnlocked(stageKey, diffKey)
    local st = M.stageSelect
    if not st then return true end
    if stageKey == 2 and diffKey >= 2 then return false end
    if diffKey == 1 then return true end
    if st.unlockedDifficulties == nil then
        st.unlockedDifficulties = {
            [1] = { [1] = true, [2] = false, [3] = false },
            [2] = { [1] = true, [2] = false, [3] = false },
            [3] = { [1] = true, [2] = false, [3] = false },
        }
    end
    local sKey = stageKey or 1
    if not st.unlockedDifficulties[sKey] then
        st.unlockedDifficulties[sKey] = { [1] = true, [2] = false, [3] = false }
    end
    local cleared = st.clearedDifficulties
    local c = (cleared and cleared[sKey]) or {}
    st.unlockedDifficulties[sKey][1] = true
    st.unlockedDifficulties[sKey][2] = c[1] == true
    st.unlockedDifficulties[sKey][3] = c[1] == true and c[2] == true
    return st.unlockedDifficulties[sKey][diffKey] == true
end

local function syncDifficultyUnlocksForStage(stageKey)
    local st = M.stageSelect
    if not st then return end
    local sKey = math.max(1, math.floor(tonumber(stageKey or 1) or 1))
    st.unlockedDifficulties = st.unlockedDifficulties or {
        [1] = { [1] = true, [2] = false, [3] = false },
        [2] = { [1] = true, [2] = false, [3] = false },
        [3] = { [1] = true, [2] = false, [3] = false },
    }
    local c = (st.clearedDifficulties and st.clearedDifficulties[sKey]) or {}
    st.unlockedDifficulties[sKey] = st.unlockedDifficulties[sKey] or {}
    st.unlockedDifficulties[sKey][1] = true
    st.unlockedDifficulties[sKey][2] = sKey ~= 2 and c[1] == true
    st.unlockedDifficulties[sKey][3] = sKey ~= 2 and c[1] == true and c[2] == true
end

local function unlockNextDifficulty(stageKey, diffKey)
    local st = M.stageSelect
    if not st then return end
    local sKey = math.max(1, math.floor(tonumber(stageKey or 1) or 1))
    local dKey = math.max(1, math.floor(tonumber(diffKey or 1) or 1))
    if dKey >= 3 or sKey == 2 then return end
    st.unlockedDifficulties = st.unlockedDifficulties or {
        [1] = { [1] = true, [2] = false, [3] = false },
        [2] = { [1] = true, [2] = false, [3] = false },
        [3] = { [1] = true, [2] = false, [3] = false },
    }
    st.unlockedDifficulties[sKey] = st.unlockedDifficulties[sKey] or { [1] = true, [2] = false, [3] = false }
    st.unlockedDifficulties[sKey][dKey + 1] = true
end

local function ensureClearedDifficulties()
    local st = M.stageSelect
    if not st then return nil end
    st.clearedDifficulties = st.clearedDifficulties or {}
    for s = 1, 3 do
        st.clearedDifficulties[s] = st.clearedDifficulties[s] or {}
    end
    return st.clearedDifficulties
end

function M.markDifficultyCleared(stageKey, diffKey)
    local cleared = ensureClearedDifficulties()
    if not cleared then return false end
    local sKey = math.max(1, math.floor(tonumber(stageKey or 1) or 1))
    local dKey = math.max(1, math.floor(tonumber(diffKey or 1) or 1))
    cleared[sKey] = cleared[sKey] or {}
    unlockNextDifficulty(sKey, dKey)
    if cleared[sKey][dKey] == true then return false end
    cleared[sKey][dKey] = true
    local st = M.stageSelect
    if st then
        st.pendingClearMedalReveals = st.pendingClearMedalReveals or {}
        st.pendingClearMedalReveals[sKey] = st.pendingClearMedalReveals[sKey] or {}
        st.pendingClearMedalReveals[sKey][dKey] = true
        if dKey < 3 and sKey ~= 2 then
            st.pendingDifficultyUnlockAnims = st.pendingDifficultyUnlockAnims or {}
            st.pendingDifficultyUnlockAnims[sKey] = st.pendingDifficultyUnlockAnims[sKey] or {}
            st.pendingDifficultyUnlockAnims[sKey][dKey + 1] = true
        end
        syncStageUnlocksFromClears()
    end
    return true
end

function M.toggleDifficultyCleared(stageKey, diffKey)
    local cleared = ensureClearedDifficulties()
    if not cleared then return false end
    local sKey = math.max(1, math.floor(tonumber(stageKey or 1) or 1))
    local dKey = math.max(1, math.floor(tonumber(diffKey or 1) or 1))
    cleared[sKey] = cleared[sKey] or {}
    cleared[sKey][dKey] = not (cleared[sKey][dKey] == true)
    syncDifficultyUnlocksForStage(sKey)
    if cleared[sKey][dKey] == true and M.stageSelect then
        M.stageSelect.pendingClearMedalReveals = M.stageSelect.pendingClearMedalReveals or {}
        M.stageSelect.pendingClearMedalReveals[sKey] = M.stageSelect.pendingClearMedalReveals[sKey] or {}
        M.stageSelect.pendingClearMedalReveals[sKey][dKey] = true
        if dKey < 3 and sKey ~= 2 then
            M.stageSelect.pendingDifficultyUnlockAnims = M.stageSelect.pendingDifficultyUnlockAnims or {}
            M.stageSelect.pendingDifficultyUnlockAnims[sKey] = M.stageSelect.pendingDifficultyUnlockAnims[sKey] or {}
            M.stageSelect.pendingDifficultyUnlockAnims[sKey][dKey + 1] = true
        end
    end
    syncStageUnlocksFromClears()
    return cleared[sKey][dKey] == true
end

function M.isDifficultyCleared(stageKey, diffKey)
    local cleared = ensureClearedDifficulties()
    local sKey = math.max(1, math.floor(tonumber(stageKey or 1) or 1))
    local dKey = math.max(1, math.floor(tonumber(diffKey or 1) or 1))
    return cleared and cleared[sKey] and cleared[sKey][dKey] == true
end

function M.isStageCleared(stageKey)
    local cleared = ensureClearedDifficulties()
    local sKey = math.max(1, math.floor(tonumber(stageKey or 1) or 1))
    if not (cleared and cleared[sKey]) then return false end
    for d = 1, 3 do
        if cleared[sKey][d] == true then return true end
    end
    return false
end

local function isStageDifficultyCleared(stageKey, diffKey)
    return M.isDifficultyCleared and M.isDifficultyCleared(stageKey, diffKey)
end

local function getClearMedalImage(diffKey)
    if diffKey == 2 then return clearSilverMedalImg or clearBronzeMedalImg end
    if diffKey == 3 then return clearGoldMedalImg or clearBronzeMedalImg end
    return clearBronzeMedalImg
end

local function getClearMedalRevealAnim(stageKey, diffKey)
    local st = M.stageSelect
    if not st then return nil end
    st.clearMedalRevealAnims = st.clearMedalRevealAnims or {}
    st.pendingClearMedalReveals = st.pendingClearMedalReveals or {}
    st.clearMedalRevealAnims[stageKey] = st.clearMedalRevealAnims[stageKey] or {}

    if st.pendingClearMedalReveals[stageKey] and st.pendingClearMedalReveals[stageKey][diffKey] then
        st.pendingClearMedalReveals[stageKey][diffKey] = nil
        st.clearMedalRevealAnims[stageKey][diffKey] = {
            t0 = ((love.timer and love.timer.getTime and love.timer.getTime()) or 0) + 0.28,
            dur = 1.22,
        }
    end

    local anim = st.clearMedalRevealAnims[stageKey] and st.clearMedalRevealAnims[stageKey][diffKey]
    if not anim then return nil end
    local now = (love.timer and love.timer.getTime and love.timer.getTime()) or 0
    local t = now - (anim.t0 or now)
    local dur = anim.dur or 0.82
    if t < 0 then
        anim.t = 0
        anim.p = 0
        return anim
    end
    if t >= dur then
        st.clearMedalRevealAnims[stageKey][diffKey] = nil
        return nil
    end
    anim.t = t
    anim.p = math.max(0, math.min(1, t / math.max(0.001, dur)))
    return anim
end

local function isClearMedalRevealPending(stageKey, diffKey)
    local st = M.stageSelect
    return st and st.pendingClearMedalReveals
        and st.pendingClearMedalReveals[stageKey]
        and st.pendingClearMedalReveals[stageKey][diffKey] == true
end

local function hasDifficultyUnlockAnimPending(stageKey, diffKey)
    local st = M.stageSelect
    return st and st.pendingDifficultyUnlockAnims
        and st.pendingDifficultyUnlockAnims[stageKey]
        and st.pendingDifficultyUnlockAnims[stageKey][diffKey] == true
end

local function getDifficultyUnlockAnim(stageKey, diffKey)
    local st = M.stageSelect
    if not st then return nil end
    st.difficultyUnlockAnims = st.difficultyUnlockAnims or {}
    st.pendingDifficultyUnlockAnims = st.pendingDifficultyUnlockAnims or {}
    st.difficultyUnlockAnims[stageKey] = st.difficultyUnlockAnims[stageKey] or {}

    if st.pendingDifficultyUnlockAnims[stageKey] and st.pendingDifficultyUnlockAnims[stageKey][diffKey] then
        st.pendingDifficultyUnlockAnims[stageKey][diffKey] = nil
        st.difficultyUnlockAnims[stageKey][diffKey] = {
            t0 = ((love.timer and love.timer.getTime and love.timer.getTime()) or 0) + 0.10,
            dur = 0.92,
        }
    end

    local anim = st.difficultyUnlockAnims[stageKey] and st.difficultyUnlockAnims[stageKey][diffKey]
    if not anim then return nil end
    local now = (love.timer and love.timer.getTime and love.timer.getTime()) or 0
    local t = now - (anim.t0 or now)
    local dur = anim.dur or 0.68
    if t < 0 then
        anim.t = 0
        anim.p = 0
        return anim
    end
    if t >= dur then
        st.difficultyUnlockAnims[stageKey][diffKey] = nil
        return nil
    end
    anim.t = t
    anim.p = math.max(0, math.min(1, t / math.max(0.001, dur)))
    return anim
end

local _difficultyUnlockRayMesh = nil

local function getDifficultyUnlockRayMesh()
    if not _difficultyUnlockRayMesh then
        -- A non-linear double-gradient ray (strip): starts at alpha 0 (y=6), peaks at alpha 0.7 (y=14), fades to alpha 0.2 (y=25) and alpha 0 (y=36).
        -- The rapid initial drop followed by a gradual decay simulates an exponential/quadratic drop, looking naturally blurry.
        -- Starts closer to the center (y=6) and is shorter (total length 30, tip at y=36) to fit tightly.
        local verts = {
            -- Left Base, Right Base (y=6, w=4, alpha 0)
            { -2, 6, 0, 0, 1, 1, 1, 0 },
            {  2, 6, 0, 0, 1, 1, 1, 0 },
            -- Left Peak, Right Peak (y=14, w=8.2, alpha 0.7)
            { -4.1, 14, 0, 0, 1, 1, 1, 0.7 },
            {  4.1, 14, 0, 0, 1, 1, 1, 0.7 },
            -- Left Mid-Outer, Right Mid-Outer (y=25, w=14.2, alpha 0.2)
            { -7.1, 25, 0, 0, 1, 1, 1, 0.2 },
            {  7.1, 25, 0, 0, 1, 1, 1, 0.2 },
            -- Left Tip, Right Tip (y=36, w=20, alpha 0)
            { -10, 36, 0, 0, 1, 1, 1, 0 },
            {  10, 36, 0, 0, 1, 1, 1, 0 },
        }
        _difficultyUnlockRayMesh = love.graphics.newMesh(verts, 'strip', 'static')
    end
    return _difficultyUnlockRayMesh
end

local function drawDifficultyUnlockLockAnim(cx, cy, sx, sy, alpha, anim)
    if not (difficultyLockAnimImg and difficultyLockAnimQuads and anim) then return end
    local p = anim.p or 0
    local frame = math.max(1, math.min(4, math.floor(p * 4) + 1))
    local q = difficultyLockAnimQuads[frame]
    if not q then return end
    local floatP = 1 - ((1 - p) * (1 - p))
    local y = cy - math.floor(12 * floatP + 0.5)
    local fade = (p > 0.64) and math.max(0, 1 - (p - 0.64) / 0.36) or 1
    -- Flash holds bright for p < 0.15, then fades out gradually reaching 0 at p = 0.65
    local flash = (p < 0.15) and 1 or math.max(0, 1 - (p - 0.15) / 0.50)
    local a = (alpha or 1) * fade

    -- Glow (sunburst rays) decays slower, fading out at p = 0.95 with a quadratic hold curve
    local glowP = math.min(1, p / 0.95)
    local glowA = (alpha or 1) * math.max(0, 1 - glowP * glowP) * 1.25
    if glowA > 0.01 then
        local baseScale = (math.abs(sx) + math.abs(sy)) * 0.5
        local rayMesh = getDifficultyUnlockRayMesh()
        if rayMesh then
            -- Setup blend mode for additive glow
            local oldBlend, oldAlpha = love.graphics.getBlendMode()
            love.graphics.setBlendMode('add', 'alphamultiply')

            -- Draw 7 pure white chunky rays rotating clockwise
            love.graphics.setColor(1.0, 1.0, 1.0, glowA * 0.75)
            local numRays = 7
            local rot = glowP * 1.2
            for i = 1, numRays do
                local angle = rot + (i - 1) * (2 * math.pi / numRays)
                love.graphics.draw(rayMesh, cx, y, angle, baseScale, baseScale)
            end

            -- Restore blend mode
            love.graphics.setBlendMode(oldBlend, oldAlpha)
        end
    end

    love.graphics.setColor(1, 1, 1, a)
    local impact = math.sin(math.min(1, p / 0.26) * math.pi)
    local aftershock = math.sin(p * math.pi * 10) * math.max(0, 1 - p * 1.8)
    local lockScale = 2.2 * (1 + 0.18 * impact + 0.035 * aftershock)
    local impactY = math.floor(2 * impact + 0.5)
    love.graphics.draw(difficultyLockAnimImg, q, cx, y + impactY, 0, sx * lockScale, sy * lockScale, 8, 8)

    if solidWhiteShader and flash > 0.01 then
        solidWhiteShader:send("mixFactor", 1)
        love.graphics.setShader(solidWhiteShader)
        love.graphics.setBlendMode('add', 'alphamultiply')
        love.graphics.setColor(1, 1, 1, (alpha or 1) * flash)
        love.graphics.draw(difficultyLockAnimImg, q, cx, y + impactY, 0, sx * lockScale, sy * lockScale, 8, 8)
        love.graphics.setBlendMode('alpha')
        love.graphics.setShader()
    end
end

local function drawClearMedal(diffKey, cx, cy, alpha, opts)
    local medalImg = getClearMedalImage(diffKey)
    if not medalImg then return end
    local iw, ih = medalImg:getDimensions()
    opts = opts or {}
    local scale = 1.8 * (opts.scaleMul or 1)
    local a = (alpha or 1) * (opts.alphaMul or 1)

    if opts.whiteMix and opts.whiteMix > 0 and solidWhiteShader then
        solidWhiteShader:send("mixFactor", math.max(0, math.min(1, opts.whiteMix)))
        love.graphics.setShader(solidWhiteShader)
    end
    love.graphics.setColor(1, 1, 1, a)
    love.graphics.draw(medalImg, cx, cy, 0, scale, scale, iw * 0.5, ih * 0.5)
    if opts.whiteMix and opts.whiteMix > 0 and solidWhiteShader then
        love.graphics.setShader()
    end

    if opts.flashAlpha and opts.flashAlpha > 0 and solidWhiteShader then
        local oldBlend, oldAlpha = love.graphics.getBlendMode()
        love.graphics.setBlendMode('add', 'alphamultiply')
        solidWhiteShader:send("mixFactor", 1)
        love.graphics.setShader(solidWhiteShader)
        love.graphics.setColor(1, 1, 1, opts.flashAlpha * (alpha or 1))
        love.graphics.draw(medalImg, cx, cy, 0, scale, scale, iw * 0.5, ih * 0.5)
        love.graphics.setShader()
        love.graphics.setBlendMode(oldBlend, oldAlpha)
    end
end

local function drawClearMedalAttached(diffKey, parentX, parentY, parentRot, parentScaleX, parentScaleY, localX, localY, alpha, opts)
    if not getClearMedalImage(diffKey) then return end
    opts = opts or {}
    love.graphics.push()
    love.graphics.translate(parentX, parentY)
    love.graphics.rotate(parentRot or 0)
    love.graphics.scale(parentScaleX or 1, parentScaleY or parentScaleX or 1)
    drawClearMedal(diffKey, localX + (opts.offsetX or 0), localY + (opts.offsetY or 0), alpha, opts)
    love.graphics.pop()
end

function M.toggleDebugUnlockPanel()
    if M.stageSelect and M.stageSelect.active then
        M.stageSelect.showDebugUnlockPanel = not M.stageSelect.showDebugUnlockPanel
    end
end

local function drawStageSelectOverlay(ui)
    local st = M.stageSelect
    if not (st and st.active) then return end
    if not ui or not ui.virtual then return end
    -- Defensive: reset stencil test and shader in case they leaked from a prior
    -- draw stage (e.g. upgrade transition circle stencil). Prevents stagewindow.png
    -- and buttons from being clipped by a leftover stencil mask.
    love.graphics.setStencilTest()
    love.graphics.setShader()
    local W, H = ui.virtual.W, ui.virtual.H
    local stageIdx = st.selectedStage

    -- Dim background (same strength as main-menu settings overlay: drawMenuSettingsOverlay uses 0.65)
    local overlayAlpha = clamp((1.0 - (M._menuFadeAlpha or 0)), 0, 1)
    if overlayAlpha > 0 then
        love.graphics.setColor(0, 0, 0, 0.65 * overlayAlpha)
        love.graphics.rectangle('fill', 0, 0, W, H)
    end

    local oy = math.floor((st.y or 0) + 0.5)

    -- Back button (same position as upgrade scene) with smooth appear/disappear
    if backButtonImg and st.back then
        local alpha = clamp(st.back.alpha or 0, 0, 1)
        if alpha > 0.001 then
            local scale = st.back._drawScale or (st.back.scale or 0.9)
        local iw, ih = backButtonImg:getDimensions()
        local cx, cy = 60, 60
        local w, h = iw * scale, ih * scale
        st.back.rect = { x = cx - w/2, y = cy - h/2, w = w, h = h }
            love.graphics.setColor(1, 1, 1, alpha)
            love.graphics.draw(backButtonImg, cx, cy, 0, scale, scale, iw/2, ih/2)
        end
    end

    if stageWindowImg then
        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.draw(stageWindowImg, 0, oy)
    end

    -- Stage cards
    do
        if stageCard1Img and stageCardHideImg and stageWindowImg then
            local cfgCards = (ui and ui.stageSelectOverlay and ui.stageSelectOverlay.stageCards) or nil
            if cfgCards == nil or cfgCards.enabled ~= false then
            local winW = stageWindowImg:getWidth()
            local winH = stageWindowImg:getHeight()

            -- Fade in/out with overlay visibility (same as title)
            local Hh = (ui and ui.virtual and ui.virtual.H) or 720
            local alpha = clamp(((st.y or 0) + Hh) / math.max(1, Hh), 0, 1)
            if alpha > 0.001 then
                local s = (ui and ui.scale) or 1
                local gap = math.floor(((cfgCards and cfgCards.gapPx) or 18) * s + 0.5)
                local offX = math.floor(((cfgCards and cfgCards.offsetX) or 0) * s + 0.5)
                local offY = math.floor(((cfgCards and cfgCards.offsetY) or 0) * s + 0.5)

                local cardW = stageCard1Img:getWidth()
                local cardH = stageCard1Img:getHeight()
                local cols = 3

                -- Keep cards comfortably inside the stage window
                local padX = math.floor(math.min(64 * s, winW * 0.12) + 0.5)
                local padTop = math.floor(math.min(220 * s, winH * 0.40) + 0.5)
                local padBot = math.floor(math.min(70 * s, winH * 0.14) + 0.5)

                local contentX = padX
                local contentY = oy + padTop
                local contentW = math.max(1, winW - padX * 2)
                local contentH = math.max(1, winH - padTop - padBot)

                -- Always render at 1x scale (no auto-fit / no limiting)
                local scale = 1.0
                local totalW = cols * cardW * scale + (cols - 1) * gap
                local x0 = math.floor(contentX + (contentW - totalW) * 0.5 + offX + 0.5)
                local y0 = math.floor(contentY + (contentH - cardH * scale) * 0.5 + offY + 0.5)

                love.graphics.setColor(1, 1, 1, alpha)
                for c = 0, (cols - 1) do
                    local idx = c + 1
                    local x = x0 + c * (cardW * scale + gap)
                    local img = (c == 0) and stageCard1Img or stageCardHideImg

                    -- Hover scaling (smooth scale increase) + Pressed scaling (shrink)
                    local pHover = (st and st.hoverProg and st.hoverProg[idx]) or 0
                    local pPressed = (st and st.pressedProg and st.pressedProg[idx]) or 0
                    -- Grow up to 8%, but shrink by 10% when pressed
                    local hoverScaleMult = (1.0 + 0.08 * pHover) * (1.0 - 0.10 * pPressed)
                    local drawScale = scale * hoverScaleMult

                    -- Shake Feedback offset calculation (perfectly matches collection/achievement button shake)
                    local shakeOffset = 0
                    if st and st.shakeFeedbacks and st.shakeFeedbacks[idx] and st.shakeFeedbacks[idx] > 0 then
                        local tVal = 0.28 - st.shakeFeedbacks[idx]
                        local dur = 0.28
                        local amp = 2.5
                        local freq = 58
                        local p = math.min(1, tVal / dur)
                        shakeOffset = math.sin(tVal * freq) * amp * (1 - p)
                    end

                    -- AAA Indie Game Juice: Unlock Animation Scales and Shakes (Heavy Stamp Slam)
                    local unlockAnim = (st and st.unlockAnims and st.unlockAnims[idx])
                    local unlockScaleX = 1.0
                    local unlockScaleY = 1.0
                    local unlockRotation = 0
                    local unlockShakeX = 0
                    local unlockShakeY = 0
                    local groundShiftY = 0
                    local bounceY = 0
                    local tImpact = 0.45 -- 0.35s rise + 0.10s drop
                    
                    if unlockAnim and unlockAnim.active then
                        local t = unlockAnim.t
                        local durRise = 0.35 -- Slower, more dramatic rise (previously 0.18s)
                        local durSlam = 0.10 -- Sudden, fast fall drop
                        local maxScaleAdd = 0.22 -- Moderate maximum zoom (1.22x)

                        if t < durRise then
                            -- 1. Anticipation / Rise: swelling up smoothly
                            local p = t / durRise
                            local sAdd = maxScaleAdd * math.sin(p * math.pi * 0.5)
                            unlockScaleX = 1.0 + sAdd
                            unlockScaleY = 1.0 + sAdd
                        elseif t < tImpact then
                            -- 2. Drop / Heavy Slam: dropping down at high speed
                            local p = (t - durRise) / durSlam
                            local sAdd = maxScaleAdd * (1.0 - p * p)
                            unlockScaleX = 1.0 + sAdd
                            unlockScaleY = 1.0 + sAdd
                        else
                            -- 3. Squash & Rebound Settle: heavy slam vibration, squash & vertical bounce
                            local vT = t - tImpact
                            local vDur = 0.38
                            local pSettle = vT / vDur
                            if pSettle < 1.0 then
                                -- Squash and stretch: X stretches, Y compresses
                                local squash = 0.16 * math.exp(-6.5 * vT) * math.sin(vT * math.pi * 2.2)
                                unlockScaleX = 1.0 + squash
                                unlockScaleY = 1.0 - squash
                                
                                -- Ground shift to keep bottom of card grounded during squash
                                groundShiftY = (cardH * drawScale * (1.0 - unlockScaleY)) * 0.5
                                
                                -- Natural physics-based vertical rebound
                                bounceY = -12 * math.exp(-6.0 * vT) * math.sin(vT * math.pi * 2.2)
                                if bounceY > 0 then bounceY = 0 end
                            end
                            
                            -- Vibration / Shaking starting exactly at impact (lasting ~0.35s)
                            local vShakeDur = 0.35
                            if vT < vShakeDur then
                                local intensity = (1.0 - (vT / vShakeDur)) ^ 2.0
                                local speed = 65
                                unlockRotation = math.sin(vT * speed) * 0.08 * intensity
                                unlockShakeX = math.cos(vT * speed * 1.2) * 14 * intensity
                                unlockShakeY = math.abs(math.sin(vT * speed * 0.8)) * 8 * intensity
                            end
                        end
                    end

                    local finalScaleX = drawScale * unlockScaleX
                    local finalScaleY = drawScale * unlockScaleY
                    local finalRotation = unlockRotation
                    local cx = x + (cardW * scale) * 0.5 + shakeOffset + unlockShakeX
                    local cy = y0 + (cardH * scale) * 0.5 + unlockShakeY + groundShiftY + bounceY

                    -- Draw with solid white silhouette shader during Rise, Fall, and Fade-Out phases
                    local drawAsWhite = false
                    local whiteMixFactor = 0.0
                    if unlockAnim and unlockAnim.active then
                        local t = unlockAnim.t
                        local durRise = 0.35
                        local durSlam = 0.10
                        local tImpactVal = durRise + durSlam
                        local durFadeOut = 0.48 -- Smoothly fades out to 0 over 0.48s after impact

                        if t < tImpactVal then
                            drawAsWhite = true
                            -- Smoothly fade in to 1.0 (pure white) over the first 0.25s of the rise
                            whiteMixFactor = math.min(1.0, t / 0.25)
                        elseif t < tImpactVal + durFadeOut then
                            drawAsWhite = true
                            -- Smoothly fade out from 1.0 to 0.0 over durFadeOut
                            local vT = t - tImpactVal
                            local p = vT / durFadeOut
                            whiteMixFactor = 1.0 - p
                        end
                    end

                    -- Leftmost card: stage1 art should be behind stagecard.png
                    if c == 0 and stageCardStage1Img then
                        local bw, bh = stageCardStage1Img:getWidth(), stageCardStage1Img:getHeight()
                        local shaderApplied = false
                        if drawAsWhite and solidWhiteShader then
                            solidWhiteShader:send("mixFactor", whiteMixFactor)
                            love.graphics.setShader(solidWhiteShader)
                            shaderApplied = true
                        end
                        love.graphics.setColor(1, 1, 1, alpha)
                        love.graphics.draw(stageCardStage1Img, cx, cy, finalRotation, finalScaleX, finalScaleY, bw * 0.5, bh * 0.5)
                        if shaderApplied then
                            love.graphics.setShader()
                        end
                    end

                    -- Second card: stage2 art should be behind stagecard.png
                    if c == 1 and stageCardStage2Img then
                        local bw, bh = stageCardStage2Img:getWidth(), stageCardStage2Img:getHeight()
                        
                        -- Apply Mystic Shrouded shader to Stage 2, or solid white if unlocking
                        local shaderApplied = false
                        if drawAsWhite and solidWhiteShader then
                            solidWhiteShader:send("mixFactor", whiteMixFactor)
                            love.graphics.setShader(solidWhiteShader)
                            shaderApplied = true
                        elseif not isStageUnlocked(2) and not (unlockAnim and unlockAnim.active) and stageLockedShader then
                            love.graphics.setShader(stageLockedShader)
                            stageLockedShader:send('time', love.timer.getTime() % 10000)
                            stageLockedShader:send('tintColor', { 0.38, 0.22, 0.55, 1.0 })
                            shaderApplied = true
                        end
                        
                        love.graphics.setColor(1, 1, 1, alpha)
                        love.graphics.draw(stageCardStage2Img, cx, cy, finalRotation, finalScaleX, finalScaleY, bw * 0.5, bh * 0.5)
                        
                        if shaderApplied then
                            love.graphics.setShader()
                        end
                    end

                    -- Third card: stage3 art should be behind stagecard.png
                    if c == 2 and stageCardStage3Img then
                        local bw, bh = stageCardStage3Img:getWidth(), stageCardStage3Img:getHeight()
                        
                        -- Apply Mystic Shrouded shader to Stage 3, or solid white if unlocking
                        local shaderApplied = false
                        if drawAsWhite and solidWhiteShader then
                            solidWhiteShader:send("mixFactor", whiteMixFactor)
                            love.graphics.setShader(solidWhiteShader)
                            shaderApplied = true
                        elseif not isStageUnlocked(3) and not (unlockAnim and unlockAnim.active) and stageLockedShader then
                            love.graphics.setShader(stageLockedShader)
                            stageLockedShader:send('time', love.timer.getTime() % 10000)
                            stageLockedShader:send('tintColor', { 0.38, 0.22, 0.55, 1.0 }) -- Deep purple/indigo tint
                            shaderApplied = true
                        end
                        
                        love.graphics.setColor(1, 1, 1, alpha)
                        love.graphics.draw(stageCardStage3Img, cx, cy, finalRotation, finalScaleX, finalScaleY, bw * 0.5, bh * 0.5)
                        
                        if shaderApplied then
                            love.graphics.setShader()
                        end
                    end

                    -- The card frame is drawn normally, unaffected by the solid white shader and on top of the flash
                    love.graphics.setColor(1, 1, 1, alpha)
                    love.graphics.draw(img, cx, cy, finalRotation, finalScaleX, finalScaleY, cardW * 0.5, cardH * 0.5)

                    if M.isStageCleared and M.isStageCleared(idx) then
                        local medalStartX = -cardW * 0.5 + 21
                        local medalY = -cardH * 0.5 + 24
                        local medalGap = 25
                        for diffKey = 1, 3 do
                            if isStageDifficultyCleared(idx, diffKey) then
                                local revealReady = alpha >= 0.98 and (st.phase ~= 'leave') and not (st.diffActive == true)
                                local pendingReveal = isClearMedalRevealPending(idx, diffKey)
                                local anim = nil
                                if (not pendingReveal) or revealReady then
                                    anim = getClearMedalRevealAnim(idx, diffKey)
                                end
                                if pendingReveal and not revealReady then
                                    -- Keep it hidden until the stage card is actually visible to the player.
                                else
                                    local opts = nil
                                    if anim then
                                    local p = anim.p or 0
                                    local dropP = 1 - (1 - math.min(1, p / 0.62)) ^ 3
                                    local impactP = math.max(0, math.min(1, (p - 0.55) / 0.22))
                                    local settleP = math.max(0, math.min(1, (p - 0.66) / 0.34))
                                    local bounce = -7 * math.exp(-6 * settleP) * math.sin(settleP * math.pi * 3.2)
                                    local squash = 0.13 * math.exp(-5 * impactP) * math.sin(impactP * math.pi)
                                    local flash = math.max(0, 1 - math.abs(p - 0.58) / 0.18)
                                    local introFlash = math.max(0, 1 - p / 0.38)
                                    opts = {
                                        offsetY = -12 * (1 - dropP) + bounce,
                                        scaleMul = 1.0 + 0.26 * math.sin(math.min(1, p / 0.62) * math.pi) - squash,
                                        alphaMul = math.min(1, p * 5),
                                        whiteMix = math.max(flash * 0.96, introFlash * 0.50),
                                        flashAlpha = flash * 0.78,
                                    }
                                    end
                                    drawClearMedalAttached(
                                        diffKey,
                                        cx,
                                        cy,
                                        finalRotation,
                                        finalScaleX,
                                        finalScaleY,
                                        medalStartX + (diffKey - 1) * medalGap,
                                        medalY,
                                        alpha,
                                        opts
                                    )
                                end
                            end
                        end
                    end

                    -- Stage card title
                    if menuFont then
                        local oldFont = love.graphics.getFont()
                        love.graphics.setFont(menuFont)

                        local stageKey = c + 1
                        local cfgT = nil
                        if stageKey == 1 then
                            cfgT = (ui and ui.stageSelectOverlay and ui.stageSelectOverlay.stage1Title) or nil
                        elseif stageKey == 2 then
                            cfgT = (ui and ui.stageSelectOverlay and ui.stageSelectOverlay.stage2Title) or nil
                        elseif stageKey == 3 then
                            cfgT = (ui and ui.stageSelectOverlay and ui.stageSelectOverlay.stage3Title) or nil
                        end

                        if not (cfgT and cfgT.enabled == false) then
                            local titleKey = (cfgT and cfgT.text) or (stageKey == 1 and 'menu_stage_1_title' or 'menu_stage_name_' .. tostring(stageKey))
                            local currentLang = (ui and ui.menuSettings and ui.menuSettings.language) or 'ko'
                            local title = (not isStageUnlocked(stageKey)) and "???" or lang.getText(titleKey, currentLang)
                            local textScale = tonumber((cfgT and cfgT.scale) or 1.15) or 1.15
                            local textScaleFinalX = textScale * hoverScaleMult * unlockScaleX
                            local textScaleFinalY = textScale * hoverScaleMult * unlockScaleY

                            local sUI = (ui and ui.scale) or 1
                            local offX = (tonumber((cfgT and cfgT.offsetX) or 0) or 0) * sUI
                            local offY = (tonumber((cfgT and cfgT.offsetY) or 0) or 0) * sUI
                            local baseYPx = tonumber((cfgT and cfgT.yPx) or 194) or 194

                            local tw = menuFont:getWidth(title)
                            -- Position relative to card center, scaled by hoverScaleMult * unlockScaleY
                            local relY = (baseYPx * scale + offY) - (cardH * scale * 0.5)
                            
                            -- Calculate position with rotation relative to card center (cx, cy)
                            local rx = offX * hoverScaleMult * unlockScaleX
                            local ry = relY * hoverScaleMult * unlockScaleY
                            
                            -- Apply 2D rotation matrix:
                            local rotatedX = rx * math.cos(finalRotation) - ry * math.sin(finalRotation)
                            local rotatedY = rx * math.sin(finalRotation) + ry * math.cos(finalRotation)
                            
                            local tx = cx + rotatedX
                            local ty = cy + rotatedY

                            love.graphics.setColor(1, 1, 1, alpha)
                            -- Print text with rotation matching card!
                            love.graphics.print(title, math.floor(tx + 0.5), math.floor(ty + 0.5), finalRotation, textScaleFinalX, textScaleFinalY, math.floor(tw * 0.5 + 0.5), 0)
                        end

                        love.graphics.setFont(oldFont)
                        love.graphics.setColor(1, 1, 1, alpha)
                    end
                end
                
                love.graphics.setColor(1, 1, 1, 1)
                if st and (st.hoveredIndex == 2 or st.hoveredIndex == 3) then
                    local hoveredStage = st.hoveredIndex
                    if not isStageUnlocked(hoveredStage) and st.stageRects and st.stageRects[hoveredStage] then
                        local hintAlpha = ((st.hoverProg and st.hoverProg[hoveredStage]) or 1) * alpha
                        drawStageLockedHint(ui, st.stageRects[hoveredStage], hintAlpha, hoveredStage)
                    end
                end
            end
            end
        end
    end


    -- Stage select title sprite (stagetitle.png) — replaces '스테이지' text
    do
        local cfg = (ui and ui.stageSelectOverlay and ui.stageSelectOverlay.title) or nil
        if stageTitleImg and cfg and cfg.enabled ~= false then
            local Hh = (ui and ui.virtual and ui.virtual.H) or 720
            local vis = clamp(((st.y or 0) + Hh) / math.max(1, Hh), 0, 1)
            local alpha = vis
            local scale = tonumber(cfg.spriteScale or cfg.scale or 1.0) or 1.0
            local baseH = (stageWindowImg and stageWindowImg.getHeight and stageWindowImg:getHeight()) or H
            local yBase = math.floor((cfg.yFrac or 0.18) * baseH + 0.5)
            local xCenter = math.floor(W * 0.5 + (cfg.offsetX or 0) + 0.5)
            local y = math.floor(oy + yBase + (cfg.offsetY or 0) + 0.5)
            local iw, ih = stageTitleImg:getDimensions()
            love.graphics.setColor(1, 1, 1, alpha)
            love.graphics.draw(stageTitleImg, xCenter, y, 0, scale, scale, iw * 0.5, 0)
            love.graphics.setColor(1, 1, 1, 1)
        end
    end

    -- Draw rope above the window (higher z-order)
    if stageWindowRopeImg then
        local roff = 0
        if ui and ui.pauseOverlay and ui.pauseOverlay.ropeYOffsetPx ~= nil then
            roff = ui.pauseOverlay.ropeYOffsetPx
        elseif uiConfig and uiConfig.pauseOverlay and uiConfig.pauseOverlay.ropeYOffsetPx ~= nil then
            roff = uiConfig.pauseOverlay.ropeYOffsetPx
        end
        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.draw(stageWindowRopeImg, 0, oy + math.floor(roff + 0.5))
    end
    love.graphics.setColor(1, 1, 1, 1)

    -- Difficulty Select Overlay Content
    if st.diffY < H then
        -- Multi-layered dimming removed (grey out removed per user request)
        local dVis = clamp((H - st.diffY) / H, 0, 1)

        -- Draw Title Background (Upgrade Scene style)
        local currentLang = (ui and ui.menuSettings and ui.menuSettings.language) or 'ko'
        local drawImg = titleBgImg
        local skipText = false
        if stageIdx == 1 and stage1TitleImg then
            drawImg = stage1TitleImg
            skipText = true
        elseif stageIdx == 2 and stage2TitleImg then
            drawImg = stage2TitleImg
            skipText = true
        end

        if drawImg then
             local iw, ih = drawImg:getDimensions()
             local scale = 1.0
             local W = (ui.virtual and ui.virtual.H and ui.virtual.W) or (stageWindowImg and stageWindowImg:getWidth() + 100) or 1280 -- Fallback W if virtual not avail? 
             -- Better use the passed ui for virtual dims
             if ui and ui.virtual and ui.virtual.W then W = ui.virtual.W end
             
             local x = math.floor((W - iw * scale) / 2)
             local dc = (ui and ui.stageSelectOverlay and ui.stageSelectOverlay.difficultyTitle) or {}
             local baseY = tonumber(dc.targetY) or 25
             local showDiffTitleSprite = skipText and (
                 st.diffActive
                 or diffTitleAnim.state == 'anim'
                 or diffTitleAnim.state == 'idle'
             )
             local y = baseY
             local alpha = dVis
             if showDiffTitleSprite then
                 y = math.floor((diffTitleAnim.y or baseY) + 0.5)
                 alpha = diffTitleDrawAlpha(diffTitleAnim) * dVis
             end
             if showDiffTitleSprite or not skipText then
                 love.graphics.setColor(1, 1, 1, alpha)
                 love.graphics.draw(drawImg, x, y, 0, scale, scale)
             end

             if not skipText then
                 local diffCfg = (ui and ui.stageSelectOverlay) or {}
                 local stageNames = diffCfg.stageNames or {}
                 local curIdx = stageIdx or 1
                 local titleText = lang.getText('menu_stage_name_' .. tostring(curIdx), currentLang)
                 if titleText == 'menu_stage_name_' .. tostring(curIdx) then
                     titleText = stageNames[curIdx] or ("STAGE " .. tostring(curIdx))
                 end
                 
                 local tFont = menuFont or love.graphics.getFont()
                 local oldFont = love.graphics.getFont()
                 love.graphics.setFont(tFont)
                 
                 local textScale = 1.15
                 local tw = tFont:getWidth(titleText) * textScale
                 local th = tFont:getHeight() -- Get height of font unscaled
                 
                 -- Center on background
                 -- height of background is ih * scale
                 local tx = x + (iw * scale - tw) / 2
                 local ty = y + (ih * scale - th * textScale) / 2 -- Center vertically considering text scale
                 
                 love.graphics.print(titleText, math.floor(tx), math.floor(ty), 0, textScale, textScale)
                 love.graphics.setFont(oldFont)
             end
        end

        -- Force dy to 0 when appearing so cards don't slide up from bottom
        local dy = 0 
        local diffLayout = getDifficultyLayout(ui, dy)
        if diffLayout then
            local cardW = diffLayout.cardW
            local cardH = diffLayout.cardH
            local s = diffLayout.scale
            local gap = diffLayout.gap
            local lockedHintRect = nil

            for i = 1, 3 do
                local dx = diffLayout.x0 + (i - 1) * (cardW * s + gap)
                local dy_card = diffLayout.y0
                local img = (i == 1 and difficultyEasyImg) or (i == 2 and difficultyNormalImg) or (i == 3 and difficultyHardImg)
                if img then
                    local t = (st.diffAppearProg and st.diffAppearProg[i]) or 0
                    local ph = (st.diffHoverProg and st.diffHoverProg[i]) or 0
                    local pp = (st.diffPressedProg and st.diffPressedProg[i]) or 0
                    
                    -- AAA Indie Style "Juicy" Spring Physics
                    -- 1. Overshoot curve with stronger elastic bounce
                    local pPop = 0
                    if t > 0 then
                        -- Elastic out: pops big and wobbles into place
                        pPop = 1.0 - math.exp(-6.5 * t) * math.cos(2.5 * math.pi * t)
                    end

                    -- 2. Pronounced Squash & Stretch
                    -- When t is small (rising), stretch vertically (sy > sx)
                    -- When it bounces, wobble between horizontal/vertical
                    local amp = math.exp(-4.0 * t) * 0.4 -- Fade the wobble quickly
                    local freq = 15.0
                    local wobble = 1.0 + amp * math.sin(t * freq)
                    
                    local baseS = (1.0 + 0.08 * ph) * (1.0 - 0.10 * pp)
                    local sx = s * pPop * baseS * (2.0 - wobble) -- Invert for horizontal
                    local sy = s * pPop * baseS * wobble         -- Primary squash axis
                    
                    -- diffShakeFeedbacks offset
                    local shakeOffset = 0
                    if st and st.diffShakeFeedbacks and st.diffShakeFeedbacks[i] and st.diffShakeFeedbacks[i] > 0 then
                        local tVal = 0.28 - st.diffShakeFeedbacks[i]
                        local dur = 0.28
                        local amp = 2.5
                        local freq = 58
                        local p = math.min(1, tVal / dur)
                        shakeOffset = math.sin(tVal * freq) * amp * (1 - p)
                    end
                    
                    local dcx = dx + (cardW * s) * 0.5 + shakeOffset
                    local dcy = dy_card + (cardH * s) * 0.5
                    
                    -- Snappy visibility
                    -- Use a faster alpha fade than the scale so it doesn't linger while invisible
                    local popAlpha = clamp(t * 8.0, 0, 1)
                    if not st.diffActive then
                        -- When closing, keep full opacity while shrinking to avoid "fade out" feel
                        popAlpha = clamp(t * 100.0, 0, 1)
                    end
                    
                    local stageKey = st.selectedStage or 1
                    local isLocked = not isDifficultyUnlocked(stageKey, i)
                    local unlockPending = (not isLocked) and hasDifficultyUnlockAnimPending(stageKey, i)
                    local allDifficultyCardsShown = st.diffActive == true
                        and ((st.diffAppearProg and st.diffAppearProg[1]) or 0) >= 1.0
                        and ((st.diffAppearProg and st.diffAppearProg[2]) or 0) >= 1.0
                        and ((st.diffAppearProg and st.diffAppearProg[3]) or 0) >= 1.0
                    local diffUnlockAnim = ((not isLocked) and allDifficultyCardsShown)
                        and getDifficultyUnlockAnim(stageKey, i)
                        or nil
                    local unlockP = diffUnlockAnim and (diffUnlockAnim.p or 0) or 0
                    local visualLocked = isLocked or unlockPending or (diffUnlockAnim ~= nil)
                    if isLocked and st.diffHoverIdx == i and dVis * popAlpha > 0.05 then
                        lockedHintRect = {
                            x = dcx - (cardW * math.abs(sx)) * 0.5,
                            y = dcy - (cardH * math.abs(sy)) * 0.5,
                            w = cardW * math.abs(sx),
                            h = cardH * math.abs(sy),
                            alpha = dVis * popAlpha,
                            fullVersion = stageKey == 2 and i >= 2,
                        }
                    end
                    
                    if visualLocked then
                        local brighten = diffUnlockAnim and math.max(0, math.min(1, unlockP)) or 0
                        local shade = 0.4 + 0.6 * brighten
                        love.graphics.setColor(shade, shade, shade, dVis * popAlpha)
                    else
                        love.graphics.setColor(1, 1, 1, dVis * popAlpha)
                    end
                    
                    love.graphics.draw(img, dcx, dcy, 0, sx, sy, cardW * 0.5, cardH * 0.5)

                    if (not isLocked) and M.isDifficultyCleared and M.isDifficultyCleared(st.selectedStage or 1, i) then
                        drawClearMedalAttached(
                            i,
                            dcx,
                            dcy,
                            0,
                            sx,
                            sy,
                            cardW * 0.5 - 15,
                            -cardH * 0.5 + 24,
                            dVis * popAlpha
                        )
                    end
                    
                    -- Overlay Lock Icon if locked (drawn at a very prominent 2.2x size: sx * 2.2, shifted slightly downwards)
                    if (isLocked or (unlockPending and not diffUnlockAnim)) and difficultyLockImg then
                        local lw, lh = difficultyLockImg:getDimensions()
                        -- Make the overlay lock icon draw fully bright so it contrasts nicely against the greyed out card
                        love.graphics.setColor(1, 1, 1, dVis * popAlpha)
                        love.graphics.draw(difficultyLockImg, dcx, dcy + 3 * sy, 0, sx * 2.2, sy * 2.2, lw * 0.5, lh * 0.5)
                    elseif diffUnlockAnim then
                        drawDifficultyUnlockLockAnim(dcx, dcy + 3 * sy, sx, sy, dVis * popAlpha, diffUnlockAnim)
                    end
                end
            end

            if lockedHintRect then
                local currentLang2 = (ui and ui.menuSettings and ui.menuSettings.language) or 'ko'
                local hintKey = lockedHintRect.fullVersion and 'menu_full_version_locked_hint' or 'menu_difficulty_locked_hint'
                local hint = lang.getText(hintKey, currentLang2)
                if hint == hintKey then
                    if lockedHintRect.fullVersion then
                        hint = lang.getText('menu_full_version_locked_hint', currentLang2)
                    else
                        hint = lang.getText('menu_difficulty_locked_hint', currentLang2)
                    end
                end
                local font = menuFont or love.graphics.getFont()
                local oldFont = love.graphics.getFont()
                love.graphics.setFont(font)
                local textScale = 0.9
                local padX, padY = 8, 5
                local tw = font:getWidth(hint) * textScale
                local th = font:getHeight() * textScale
                local boxW = math.ceil(tw + padX * 2)
                local boxH = math.ceil(th + padY * 2)
                local boxX = math.floor(lockedHintRect.x + lockedHintRect.w * 0.5 - boxW * 0.5 + 0.5)
                local boxY = math.floor(lockedHintRect.y - boxH - 8 + 0.5)
                if boxX < 8 then boxX = 8 end
                if boxX + boxW > W - 8 then boxX = W - 8 - boxW end
                if boxY < 8 then boxY = math.floor(lockedHintRect.y + lockedHintRect.h + 8 + 0.5) end
                local a = math.min(1, lockedHintRect.alpha or 1)
                local tip = ui and ui.tooltip
                local fill = { 0.06, 0.05, 0.08, 0.92 * a }
                if tip and tip.drawPixelRoundedRect then
                    tip:drawPixelRoundedRect(boxX, boxY, boxW, boxH, fill, fill)
                else
                    love.graphics.setColor(fill)
                    love.graphics.rectangle('fill', boxX, boxY, boxW, boxH)
                end
                love.graphics.setColor(0.95, 0.90, 0.78, a)
                love.graphics.print(hint, math.floor(boxX + padX + 0.5), math.floor(boxY + padY - 1 + 0.5), 0, textScale, textScale)
                love.graphics.setFont(oldFont)
                love.graphics.setColor(1, 1, 1, 1)
            end
        end
    end

    -- Stage select debug unlock panel (Stage or Difficulty depending on st.diffActive)
    if st.showDebugUnlockPanel then
        -- Draw a clean semi-transparent background bar at the top
        local barW = st.diffActive and 660 or 760
        local barH = st.diffActive and 92 or 138
        local barX = (W - barW) * 0.5
        local barY = 20
        
        -- Dark background panel
        love.graphics.setColor(0, 0, 0, 0.75)
        love.graphics.rectangle('fill', barX, barY, barW, barH, 6, 6)
        
        love.graphics.setLineWidth(1.5)
        love.graphics.setColor(0.4, 0.4, 0.4, 0.8)
        love.graphics.rectangle('line', barX, barY, barW, barH, 6, 6)
        
        local btnW = 200
        local btnH = 34
        local btnGap = 40
        local btnY = barY + (barH - btnH) * 0.5
        local btn1X = barX + (barW - (btnW * 2 + btnGap)) * 0.5
        local btn2X = btn1X + btnW + btnGap
        
        -- Convert real mouse coords to virtual resolution
        local mx, my = love.mouse.getPosition()
        local vx, vy = mx, my
        if _G.toVirtual then
            vx, vy = _G.toVirtual(mx, my)
        end
        
        if st.diffActive then
            -- Draw difficulty unlock panel for selected stage
            local sKey = st.selectedStage or 1
            local nUnlocked = isDifficultyUnlocked(sKey, 2)
            local hover1 = (vx >= btn1X and vx <= btn1X + btnW and vy >= btnY and vy <= btnY + btnH)
            
            if hover1 then
                love.graphics.setColor(0.3, 0.35, 0.4, 0.9)
            else
                love.graphics.setColor(0.15, 0.15, 0.15, 0.8)
            end
            love.graphics.rectangle('fill', btn1X, btnY, btnW, btnH, 4, 4)
            love.graphics.setColor(nUnlocked and {0.2, 0.8, 0.2, 0.9} or {0.8, 0.2, 0.2, 0.9})
            love.graphics.rectangle('line', btn1X, btnY, btnW, btnH, 4, 4)
            
            local oldFont = love.graphics.getFont()
            if menuFont then love.graphics.setFont(menuFont) end
            love.graphics.setColor(1, 1, 1, 1)
            local nText = "Normal: " .. (nUnlocked and "UNLOCKED" or "LOCKED")
            local tw1 = love.graphics.getFont():getWidth(nText)
            local th1 = love.graphics.getFont():getHeight()
            love.graphics.print(nText, math.floor(btn1X + (btnW - tw1)*0.5 + 0.5), math.floor(btnY + (btnH - th1)*0.5 + 0.5))
            
            -- Hard button
            local hUnlocked = isDifficultyUnlocked(sKey, 3)
            local hover2 = (vx >= btn2X and vx <= btn2X + btnW and vy >= btnY and vy <= btnY + btnH)
            
            if hover2 then
                love.graphics.setColor(0.3, 0.35, 0.4, 0.9)
            else
                love.graphics.setColor(0.15, 0.15, 0.15, 0.8)
            end
            love.graphics.rectangle('fill', btn2X, btnY, btnW, btnH, 4, 4)
            love.graphics.setColor(hUnlocked and {0.2, 0.8, 0.2, 0.9} or {0.8, 0.2, 0.2, 0.9})
            love.graphics.rectangle('line', btn2X, btnY, btnW, btnH, 4, 4)
            
            love.graphics.setColor(1, 1, 1, 1)
            local hText = "Hard: " .. (hUnlocked and "UNLOCKED" or "LOCKED")
            local tw2 = love.graphics.getFont():getWidth(hText)
            local th2 = love.graphics.getFont():getHeight()
            love.graphics.print(hText, math.floor(btn2X + (btnW - tw2)*0.5 + 0.5), math.floor(btnY + (btnH - th2)*0.5 + 0.5))

            st.debugMedalButtons = {}
            do
                local medalBtnW = 180
                local medalBtnH = 28
                local medalGap = 18
                local medalY = barY + 56
                local totalW = medalBtnW * 3 + medalGap * 2
                local medalX0 = math.floor(barX + (barW - totalW) * 0.5 + 0.5)
                local labels = { 'Easy Medal', 'Normal Medal', 'Hard Medal' }
                for i = 1, 3 do
                    local bx = medalX0 + (i - 1) * (medalBtnW + medalGap)
                    local on = M.isDifficultyCleared and M.isDifficultyCleared(sKey, i)
                    local hover = (vx >= bx and vx <= bx + medalBtnW and vy >= medalY and vy <= medalY + medalBtnH)
                    love.graphics.setColor(hover and {0.30, 0.35, 0.40, 0.92} or {0.15, 0.15, 0.15, 0.84})
                    love.graphics.rectangle('fill', bx, medalY, medalBtnW, medalBtnH, 4, 4)
                    love.graphics.setColor(on and {0.75, 0.62, 0.28, 0.95} or {0.45, 0.38, 0.48, 0.95})
                    love.graphics.rectangle('line', bx, medalY, medalBtnW, medalBtnH, 4, 4)
                    love.graphics.setColor(1, 1, 1, 1)
                    local text = labels[i] .. ': ' .. (on and 'ON' or 'OFF')
                    local tw = love.graphics.getFont():getWidth(text)
                    local th = love.graphics.getFont():getHeight()
                    love.graphics.print(text, math.floor(bx + (medalBtnW - tw) * 0.5 + 0.5), math.floor(medalY + (medalBtnH - th) * 0.5 + 0.5))
                    st.debugMedalButtons[i] = { x = bx, y = medalY, w = medalBtnW, h = medalBtnH, diffKey = i, hovered = hover }
                end
            end
            
            if oldFont then love.graphics.setFont(oldFont) end
        else
            st.debugMedalButtons = nil
            -- Stage 2 button
            local s2Unlocked = isStageUnlocked(2)
            local hover1 = (vx >= btn1X and vx <= btn1X + btnW and vy >= btnY and vy <= btnY + btnH)
            
            if hover1 then
                love.graphics.setColor(0.3, 0.35, 0.4, 0.9)
            else
                love.graphics.setColor(0.15, 0.15, 0.15, 0.8)
            end
            love.graphics.rectangle('fill', btn1X, btnY, btnW, btnH, 4, 4)
            love.graphics.setColor(s2Unlocked and {0.2, 0.8, 0.2, 0.9} or {0.8, 0.2, 0.2, 0.9})
            love.graphics.rectangle('line', btn1X, btnY, btnW, btnH, 4, 4)
            
            local oldFont = love.graphics.getFont()
            if menuFont then love.graphics.setFont(menuFont) end
            love.graphics.setColor(1, 1, 1, 1)
            local s2Text = "Stage 2: " .. (s2Unlocked and "UNLOCKED" or "LOCKED")
            local tw1 = love.graphics.getFont():getWidth(s2Text)
            local th1 = love.graphics.getFont():getHeight()
            love.graphics.print(s2Text, math.floor(btn1X + (btnW - tw1)*0.5 + 0.5), math.floor(btnY + (btnH - th1)*0.5 + 0.5))
            
            -- Stage 3 button
            local s3Unlocked = isStageUnlocked(3)
            local hover2 = (vx >= btn2X and vx <= btn2X + btnW and vy >= btnY and vy <= btnY + btnH)
            
            if hover2 then
                love.graphics.setColor(0.3, 0.35, 0.4, 0.9)
            else
                love.graphics.setColor(0.15, 0.15, 0.15, 0.8)
            end
            love.graphics.rectangle('fill', btn2X, btnY, btnW, btnH, 4, 4)
            love.graphics.setColor(s3Unlocked and {0.2, 0.8, 0.2, 0.9} or {0.8, 0.2, 0.2, 0.9})
            love.graphics.rectangle('line', btn2X, btnY, btnW, btnH, 4, 4)
            
            love.graphics.setColor(1, 1, 1, 1)
            local s3Text = "Stage 3: " .. (s3Unlocked and "UNLOCKED" or "LOCKED")
            local tw2 = love.graphics.getFont():getWidth(s3Text)
            local th2 = love.graphics.getFont():getHeight()
            love.graphics.print(s3Text, math.floor(btn2X + (btnW - tw2)*0.5 + 0.5), math.floor(btnY + (btnH - th2)*0.5 + 0.5))

            st.debugMedalButtons = {}
            do
                local medalBtnW = 72
                local medalBtnH = 24
                local medalGapX = 8
                local rowGapY = 6
                local labelW = 64
                local diffLabels = { 'E', 'N', 'H' }
                local startY = barY + 56
                local startX = math.floor(barX + (barW - (labelW + medalBtnW * 3 + medalGapX * 2)) * 0.5 + 0.5)
                for stageKey = 1, 3 do
                    local rowY = startY + (stageKey - 1) * (medalBtnH + rowGapY)
                    local label = 'Stage ' .. tostring(stageKey)
                    love.graphics.setColor(1, 1, 1, 1)
                    love.graphics.print(label, startX, math.floor(rowY + 3 + 0.5))
                    for diffKey = 1, 3 do
                        local bx = startX + labelW + (diffKey - 1) * (medalBtnW + medalGapX)
                        local on = M.isDifficultyCleared and M.isDifficultyCleared(stageKey, diffKey)
                        local hover = (vx >= bx and vx <= bx + medalBtnW and vy >= rowY and vy <= rowY + medalBtnH)
                        love.graphics.setColor(hover and {0.30, 0.35, 0.40, 0.92} or {0.15, 0.15, 0.15, 0.84})
                        love.graphics.rectangle('fill', bx, rowY, medalBtnW, medalBtnH, 4, 4)
                        love.graphics.setColor(on and {0.75, 0.62, 0.28, 0.95} or {0.45, 0.38, 0.48, 0.95})
                        love.graphics.rectangle('line', bx, rowY, medalBtnW, medalBtnH, 4, 4)
                        love.graphics.setColor(1, 1, 1, 1)
                        local text = diffLabels[diffKey] .. ':' .. (on and 'ON' or 'OFF')
                        local tw = love.graphics.getFont():getWidth(text)
                        local th = love.graphics.getFont():getHeight()
                        love.graphics.print(text, math.floor(bx + (medalBtnW - tw) * 0.5 + 0.5), math.floor(rowY + (medalBtnH - th) * 0.5 + 0.5))
                        st.debugMedalButtons[#st.debugMedalButtons + 1] = {
                            x = bx,
                            y = rowY,
                            w = medalBtnW,
                            h = medalBtnH,
                            stageKey = stageKey,
                            diffKey = diffKey,
                            hovered = hover,
                        }
                    end
                end
            end
            
            if oldFont then love.graphics.setFont(oldFont) end
        end
        
        st.debugButtons = st.debugButtons or {}
        st.debugButtons[1] = { x = btn1X, y = btnY, w = btnW, h = btnH, stageKey = 2, hovered = hover1 }
        st.debugButtons[2] = { x = btn2X, y = btnY, w = btnW, h = btnH, stageKey = 3, hovered = hover2 }
    end
end

-- Main menu BG dust: rects only; edge length matches battlefield unit texel (allySize32 / 32 in virtual px).
local function drawMainMenuDustOverlay(w, h)
    local vscale = h / 720.0
    local virtualW = 1280 * vscale
    local texVPx = getBattleTexelVirtualPx() * MENU_DUST_TEXEL_MUL
    local basePhys = math.max(1, math.floor(texVPx * vscale + 0.5))
    local oldBlend, oldAlphaMode = love.graphics.getBlendMode()

    for _, p in ipairs(dust) do
        local vx = math.floor(p.x)
        local vy = math.floor(p.y)
        local pY = math.floor(vy * vscale + 0.5)

        local startX = (vx * vscale) % virtualW
        local drawX = startX - virtualW

        while drawX < w do
            local dx = math.floor(drawX + 0.5)
            if p.glow then
                local pulse = 0.52 + 0.48 * math.sin(p.t * 2.6 + (p.phase or 0))
                local baseA = clamp((p.alpha or 0.5) * pulse, 0.08, 1)
                love.graphics.setBlendMode('add', 'alphamultiply')
                -- 3×3 cluster: same basePhys per cell (no supersized rects), larger overall blob than a lone +.
                for oy = -1, 1 do
                    for ox = -1, 1 do
                        local man = math.abs(ox) + math.abs(oy)
                        local px = dx + ox * basePhys
                        local py = pY + oy * basePhys
                        if man == 0 then
                            love.graphics.setColor(1.0, 0.95, 0.82, baseA * 0.50)
                        elseif man == 1 then
                            love.graphics.setColor(1.0, 0.78, 0.42, baseA * 0.27)
                        else
                            love.graphics.setColor(1.0, 0.72, 0.38, baseA * 0.13)
                        end
                        love.graphics.rectangle('fill', px, py, basePhys, basePhys)
                    end
                end
                love.graphics.setBlendMode(oldBlend, oldAlphaMode)
            else
                local a = p.alpha + math.sin(p.t * 2.0) * 0.1
                love.graphics.setColor(1.0, 0.95, 0.8, clamp(a, 0.06, 1))
                love.graphics.rectangle('fill', dx, pY, basePhys, basePhys)
            end
            drawX = drawX + virtualW
        end
    end

    love.graphics.setBlendMode(oldBlend, oldAlphaMode)
end

function M.drawBackground(w, h)
    if not loaded then loadLayers() end
    
    -- Use the game's default background color as base
    local bg = constants.colors.bg
    love.graphics.setColor(bg[1], bg[2], bg[3], 1)
    love.graphics.rectangle('fill', 0, 0, w, h)
    
    love.graphics.setColor(1, 1, 1, 1)

    if menuBgShadowShader then
        menuBgShadowShader:send('time', love.timer.getTime() % 10000)
        love.graphics.setShader(menuBgShadowShader)
    end

    for _, layer in ipairs(layers) do
        local img = layer.img
        local iw, ih = img:getDimensions()
        if iw > 0 and ih > 0 then
            if layer.sheetAnim and layer.quads then
                local qw = layer.frameW or math.floor(iw / (layer.frameCount or 1))
                local qh = layer.frameH or ih
                local fc = layer.frameCount or 1
                local qi = clamp(layer.frameIndex or 1, 1, fc)
                local quad = layer.quads[qi]
                if quad then
                    if layer.splitComposite and layer.compositeW and layer.compositeH then
                        local cw = layer.compositeW
                        local ch = layer.compositeH
                        local scale = math.max(w / cw, h / ch)
                        local swTotal = cw * scale
                        local shTotal = ch * scale
                        local dx = math.floor((w - swTotal) * 0.5 + 0.5)
                        local dy = math.floor((h - shTotal) * 0.5 + 0.5)
                        local ox = math.floor((layer.offsetXInComposite or 0) * scale + 0.5)
                        love.graphics.draw(img, quad, dx + ox, dy, 0, scale, scale)
                    else
                        local scale = math.max(w / qw, h / qh)
                        local sw = qw * scale
                        local sh = qh * scale
                        local dx = math.floor((w - sw) * 0.5 + 0.5)
                        local dy = math.floor((h - sh) * 0.5 + 0.5)
                        love.graphics.draw(img, quad, dx, dy, 0, scale, scale)
                    end
                end
            elseif layer.scrollMatchComposite then
                local cw = layer.compositeW or 519
                local ch = layer.compositeH or 286
                local scale = math.max(w / cw, h / ch)
                local shTotal = ch * scale
                local dy = math.floor((h - shTotal) * 0.5 + 0.5)
                -- Integer tile step + 1px horizontal overlap removes FP seam lines between repeats.
                local texW = iw
                local tilePx = math.max(1, math.floor(texW * scale + 0.5))
                local phase = ((layer.x or 0) % texW + texW) % texW
                local scrollPx = phase * scale
                local shift = math.floor(scrollPx + 0.5) % tilePx
                local overlap = 1
                local step = math.max(1, tilePx - overlap)
                local x = math.floor(-tilePx + shift)
                local xLimit = math.ceil(w + tilePx + step)
                while x < xLimit do
                    love.graphics.draw(img, x, dy, 0, scale, scale)
                    x = x + step
                end
            elseif layer.fullscreenCover then
                local scale = math.max(w / iw, h / ih)
                local sw = iw * scale
                local sh = ih * scale
                local dx = math.floor((w - sw) * 0.5 + 0.5)
                local dy = math.floor((h - sh) * 0.5 + 0.5)
                love.graphics.draw(img, dx, dy, 0, scale, scale)
            else
                local scale = h / ih
                local scaledW = iw * scale
                local offsetX = (layer.x * scale) % scaledW
                local x = -scaledW + offsetX
                while x < w do
                    love.graphics.draw(img, x, 0, 0, scale, scale)
                    x = x + scaledW
                end
            end
        end
    end

    love.graphics.setShader()

    drawMainMenuDustOverlay(w, h)
end

function M.drawCurrency(ui)
    local W, H = ui.virtual.W, ui.virtual.H
    local font = ui.fontTitle or love.graphics.getFont()
    
    -- Draw Originite Currency (Top Right)
    if originiteIcon then
        local iw, ih = originiteIcon:getDimensions()
        local scale = 1.5
        local padding = 20
        local textGap = 10
        
        local amountText = tostring(math.floor(displayOriginite))
        local cFont = originiteFont or menuFont or font
        love.graphics.setFont(cFont)
        
        -- Text scale: slightly smaller than button text (which is ~1.265)
        local textScale = 1.1
        
        local tw = cFont:getWidth(amountText) * textScale
        local th = cFont:getHeight() * textScale
        
        -- Position: Top Right
        local totalW = iw * scale + textGap + tw
        local startX = W - padding - totalW
        local startY = padding
        
        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.draw(originiteIcon, math.floor(startX), math.floor(startY), 0, scale, scale)
        
        -- Center text vertically relative to icon
        local ty = startY + (ih * scale - th) / 2
        -- Use math.floor for position to prevent blur, same rendering style as buttons
        love.graphics.print(amountText, math.floor(startX + iw * scale + textGap), math.floor(ty), 0, textScale, textScale)
        
        -- Draw Floating Texts
        for _, ft in ipairs(floatingTexts) do
            local alpha = clamp(tonumber(ft.alpha or (1 - (ft.t / (ft.dur or 1)))) or 1, 0, 1)
            love.graphics.setColor(ft.color[1], ft.color[2], ft.color[3], alpha)
            
            -- Calculate width of floating text
            local ftW = cFont:getWidth(ft.text) * textScale
            
            -- Position: Right-aligned with the number
            -- Right Edge of Number = startX + iw * scale + textGap + tw
            local numberRightX = startX + iw * scale + textGap + tw
            local ftX = numberRightX - ftW + (ft.xOffset or 0)
            
            -- Y Position: Below the number + offset
            local ftY = ty + th + ft.yOffset
            
            love.graphics.print(ft.text, math.floor(ftX), math.floor(ftY), 0, textScale, textScale)
        end
    end
end

local function drawPlaytestVersion(ui, W, H, alpha)
    local text = 'Demo v0.1.9'
    local font = originiteFont or menuFont or (ui and ui.font) or love.graphics.getFont()
    if not font then return end
    love.graphics.setFont(font)
    love.graphics.setColor(0xAF / 255, 0xA8 / 255, 0x9A / 255, alpha or 1)
    local scale = 1.0
    local x = 8
    local y = H - font:getHeight() * scale - 8
    love.graphics.print(text, math.floor(x + 0.5), math.floor(y + 0.5), 0, scale, scale)
end

function M.drawUI(ui)
    local W, H = ui.virtual.W, ui.virtual.H
    local font = ui.fontTitle or love.graphics.getFont()
    local menuA = clamp(tonumber(M._menuFadeAlpha or 1.0) or 1.0, 0, 1)
    local logoOffY = math.floor((M._menuLogoOffsetY or 0) + 0.5)
    local btnOffY = math.floor((M._menuButtonsOffsetY or 0) + 0.5)

    local lc = (ui and ui.mainMenuLogo) or {}
    logoAnim.targetY = tonumber(lc.targetY) or 0

    -- Draw Logo or Title
    if logoImg then
        love.graphics.setColor(1, 1, 1, menuA)
        local iw, ih = logoImg:getDimensions()
        local logoScale = tonumber(lc.scale) or 1.7
        local ox = math.floor((lc.offsetX or 0) + 0.5)
        local oy = math.floor((lc.offsetY or 0) + 0.5)
        local x = math.floor((W - iw * logoScale) / 2 + ox)
        local y = math.floor(logoAnim.y + logoOffY + oy)
        love.graphics.draw(logoImg, x, y, 0, logoScale, logoScale)
    else
        -- Draw title
        local title = "Slot Tactics"
        love.graphics.setFont(font)
        local titleScale = 2
        local titleW = font:getWidth(title) * titleScale
        local titleH = font:getHeight() * titleScale
        
        love.graphics.setColor(1, 0.8, 0.2, menuA) -- Gold color
        love.graphics.print(title, (W - titleW) / 2, H * 0.15, 0, titleScale, titleScale)
    end
    
    -- Draw buttons (+ optional plate behind them)
    local menuStackDown = math.floor(H * 0.012 + 10 + 0.5) -- nudge buttons + menubuttonbackground down slightly
    local startY = H * 0.35 + menuStackDown
    local gap = 37 -- button row spacing (tighter than previous 42)
    -- Extra downward shift for the plate only (virtual px + fraction of H); smaller = plate higher
    local menuButtonBgOffsetY = math.floor(H * 0.028 - 10)

    local btnFont = menuFont or font
    love.graphics.setFont(btnFont)
    local currentLang = (ui and ui.menuSettings and ui.menuSettings.language) or 'ko'

    local layoutBW, layoutBH
    if menuButtonImg then
        layoutBW = menuButtonImg:getWidth()
        layoutBH = menuButtonImg:getHeight()
    else
        local text0 = lang.getText(M.buttons[1].textKey, currentLang)
        layoutBW = btnFont:getWidth(text0) + 40
        layoutBH = btnFont:getHeight() + 20
    end

    if menuButtonBackgroundImg then
        love.graphics.setColor(1, 1, 1, menuA)
        local bgIw, bgIh = menuButtonBackgroundImg:getDimensions()
        if bgIw > 0 and bgIh > 0 then
            local cy1 = math.floor(startY + 0 * gap + layoutBH / 2 + btnOffY)
            local cy3 = math.floor(startY + 2 * gap + layoutBH / 2 + btnOffY)
            local midY = math.floor((cy1 + cy3) / 2 + menuButtonBgOffsetY + 0.5)
            love.graphics.draw(menuButtonBackgroundImg, math.floor(W / 2), midY, 0, 1, 1,
                math.floor(bgIw / 2), math.floor(bgIh / 2))
        end
    end

    love.graphics.setColor(1, 1, 1, menuA)

    for i, btn in ipairs(M.buttons) do
        local text = lang.getText(btn.textKey, currentLang)
        local textW = btnFont:getWidth(text)
        local textH = btnFont:getHeight()

        local scale = btn.scale or 1.0
        local usePlaySprite = (btn.id == 'play' and menuPlayButtonImg)
        local useOptionSprite = (btn.id == 'settings' and menuOptionButtonImg)
        local useQuitSprite = (btn.id == 'exit' and menuQuitButtonImg)
        local primarySpriteMul = (usePlaySprite or useOptionSprite or useQuitSprite) and 2 or 1
        local drawBw, drawBh

        if usePlaySprite then
            drawBw = menuPlayButtonImg:getWidth()
            drawBh = menuPlayButtonImg:getHeight()
        elseif useOptionSprite then
            drawBw = menuOptionButtonImg:getWidth()
            drawBh = menuOptionButtonImg:getHeight()
        elseif useQuitSprite then
            drawBw = menuQuitButtonImg:getWidth()
            drawBh = menuQuitButtonImg:getHeight()
        elseif menuButtonImg then
            drawBw = menuButtonImg:getWidth()
            drawBh = menuButtonImg:getHeight()
        else
            drawBw = textW + 40
            drawBh = textH + 20
        end

        local cx = math.floor(W / 2)
        local cy = math.floor(startY + (i - 1) * gap + layoutBH / 2 + btnOffY)

        local btnW = drawBw * scale * primarySpriteMul
        local btnH = drawBh * scale * primarySpriteMul

        btn.rect = { x = cx - btnW / 2, y = cy - btnH / 2, w = btnW, h = btnH }

        love.graphics.setColor(1, 1, 1, menuA)
        if usePlaySprite then
            love.graphics.draw(menuPlayButtonImg, cx, cy, 0, scale * primarySpriteMul, scale * primarySpriteMul, math.floor(drawBw / 2), math.floor(drawBh / 2))
        elseif useOptionSprite then
            love.graphics.draw(menuOptionButtonImg, cx, cy, 0, scale * primarySpriteMul, scale * primarySpriteMul, math.floor(drawBw / 2), math.floor(drawBh / 2))
        elseif useQuitSprite then
            love.graphics.draw(menuQuitButtonImg, cx, cy, 0, scale * primarySpriteMul, scale * primarySpriteMul, math.floor(drawBw / 2), math.floor(drawBh / 2))
        elseif menuButtonImg then
            love.graphics.draw(menuButtonImg, cx, cy, 0, scale, scale, math.floor(drawBw / 2), math.floor(drawBh / 2))
            local textScale = scale * 1.1
            love.graphics.print(text, cx, math.floor(cy - 2), 0, textScale, textScale, math.floor(textW / 2), math.floor(textH / 2))
        else
            local textScale = scale * 1.1
            love.graphics.print(text, cx, math.floor(cy - 2), 0, textScale, textScale, math.floor(textW / 2), math.floor(textH / 2))
        end
    end
    -- Reset color after buttons
    love.graphics.setColor(1, 1, 1, menuA)

    -- Upgrade + collection + achievement entries (bottom right)
    local labelFont = originiteFont or menuFont or btnFont
    love.graphics.setFont(labelFont)
    M.upgradeRect = nil
    M.collectionRect = nil
    M.achievementRect = nil

    local upgradeLayout = nil
    local collectionLayout = nil
    if upgradeIcon then
        local ucfg = (ui and ui.mainMenuUpgradeButton) or {}
        local paddingR = tonumber(ucfg.paddingRight)
        if paddingR == nil then paddingR = 40 end
        local paddingB = tonumber(ucfg.paddingBottom)
        if paddingB == nil then paddingB = paddingR end
        local ox = math.floor((tonumber(ucfg.offsetX) or 0) + 0.5)
        local oy = math.floor((tonumber(ucfg.offsetY) or 0) + 0.5)
        local upgradeLabel = string.upper(lang.getText('upgrade_title', currentLang) or '')
        local uScale = tonumber(ucfg.iconScale) or tonumber(ucfg.drawMul) or 1.5
        local uIw, uIh = upgradeIcon:getDimensions()
        local idleIconW = uIw * uScale
        local iconScreenCx = math.floor(W - paddingR - idleIconW / 2 + ox)
        local iconScreenCy = math.floor(H - paddingB - uIh * uScale / 2 + btnOffY + oy)
        upgradeLayout = computeMainMenuCornerLayout(ucfg, upgradeIcon, upgradeLabel, labelFont, iconScreenCx, iconScreenCy)
        M.upgradeState = M.upgradeState or { scale = 1.0 }
        M.upgradeRect = drawMainMenuCornerEntry(upgradeLayout, upgradeIcon, upgradeLabel, labelFont, menuA,
            M.upgradeState.scale or 1.0, 0, false)
    end

    if collectionIcon then
        local ccfg = (ui and ui.mainMenuCollectionButton) or {}
        local collectionLabel = string.upper(lang.getText('menu_collection', currentLang) or '')
        local colIconScreenCx, colIconScreenCy
        if upgradeLayout then
            local gap = tonumber(ccfg.gapFromUpgradePx) or 24
            local cScale = tonumber(ccfg.iconScale) or tonumber(ccfg.drawMul) or 1.5
            local cIw = collectionIcon:getDimensions()
            local colIdleIconW = cIw * cScale
            -- Anchor icon center from icon widths only (not label/hit block), same as upgrade.
            colIconScreenCx = math.floor(upgradeLayout.iconScreenCx - upgradeLayout.idleIconW / 2 - gap
                - colIdleIconW / 2 + (tonumber(ccfg.offsetX) or 0))
            colIconScreenCy = math.floor(upgradeLayout.iconScreenCy + (tonumber(ccfg.offsetY) or 0))
        else
            local paddingR = tonumber(ccfg.paddingRight) or 40
            local paddingB = tonumber(ccfg.paddingBottom) or paddingR
            local cScale = tonumber(ccfg.iconScale) or 1.5
            local cIw, cIh = collectionIcon:getDimensions()
            colIconScreenCx = math.floor(W - paddingR - cIw * cScale / 2 + (tonumber(ccfg.offsetX) or 0))
            colIconScreenCy = math.floor(H - paddingB - cIh * cScale / 2 + btnOffY + (tonumber(ccfg.offsetY) or 0))
        end
        collectionLayout = computeMainMenuCornerLayout(ccfg, collectionIcon, collectionLabel, labelFont,
            colIconScreenCx, colIconScreenCy)
        M.collectionState = M.collectionState or { scale = 1.0 }

        local shakeX = 0
        if M.collectionShake then
            local dur = math.max(0.001, M.collectionShake.dur or 0.28)
            local t = M.collectionShake.t or 0
            local amp = M.collectionShake.amp or 2.5
            local freq = M.collectionShake.freq or 58
            local p = math.min(1, t / dur)
            shakeX = math.sin(t * freq) * amp * (1 - p)
        end

        local colDrawIcon = collectionIcon
        if collectionIconOpen and (M._collectionHovering or (M.collectionState and M.collectionState.pressed)) then
            colDrawIcon = collectionIconOpen
        end

        M.collectionRect = drawMainMenuCornerEntry(collectionLayout, colDrawIcon, collectionLabel, labelFont, menuA,
            M.collectionState.scale or 1.0, shakeX, M.collectionLocked == true)
    end

    if achievementIcon and collectionLayout then
        local acfg = (ui and ui.mainMenuAchievementButton) or {}
        local achievementLabel = string.upper(lang.getText('menu_achievement', currentLang) or '')
        local gap = tonumber(acfg.gapFromCollectionPx) or 24
        local achIconScreenCx = cornerIconCxRightOf(collectionLayout, collectionLayout.idleIconW, gap,
            achievementIcon, acfg)
        local achIconScreenCy = math.floor(collectionLayout.iconScreenCy + (tonumber(acfg.offsetY) or 0))
        local achievementLayout = computeMainMenuCornerLayout(acfg, achievementIcon, achievementLabel, labelFont,
            achIconScreenCx, achIconScreenCy)
        M.achievementState = M.achievementState or { scale = 1.0 }

        local achShakeX = 0
        if M.achievementShake then
            local dur = math.max(0.001, M.achievementShake.dur or 0.28)
            local t = M.achievementShake.t or 0
            local amp = M.achievementShake.amp or 2.5
            local freq = M.achievementShake.freq or 58
            local p = math.min(1, t / dur)
            achShakeX = math.sin(t * freq) * amp * (1 - p)
        end

        local achDrawIcon = achievementIcon
        if achievementIconOpen and (M._achievementHovering or (M.achievementState and M.achievementState.pressed)) then
            achDrawIcon = achievementIconOpen
        end

        M.achievementRect = drawMainMenuCornerEntry(achievementLayout, achDrawIcon, achievementLabel, labelFont, menuA,
            M.achievementState.scale or 1.0, achShakeX, M.achievementLocked == true)
    end

    if M.collectionLocked then
        drawCornerLockedHint(ui, W, H, menuA, currentLang, M.collectionRect,
            ui and ui.mainMenuCollectionButton, M._collectionHintAlpha, 'menu_collection_locked_hint')
    end
    if M.achievementLocked then
        drawCornerLockedHint(ui, W, H, menuA, currentLang, M.achievementRect,
            ui and ui.mainMenuAchievementButton, M._achievementHintAlpha, 'menu_achievement_locked_hint')
    end

    drawPlaytestVersion(ui, W, H, menuA)

    -- Stage selection overlay (drawn on top)
    drawStageSelectOverlay(ui)
end

-- messagewindow.png: window sprite + optional diagonal shadow (ui.restartConfirm.shadow)
function M.drawMessageWindow(img, x, y, ui, alpha)
    if not img then return end
    local a = alpha or 1
    x = math.floor(x + 0.5)
    y = math.floor(y + 0.5)
    local rc = (ui and ui.restartConfirm) or {}
    local sh = rc.shadow or {}
    if sh.enabled ~= false then
        local sx = math.floor((sh.offsetX or 5) + 0.5)
        local sy = math.floor((sh.offsetY or 5) + 0.5)
        local c = sh.color or { 0, 0, 0, 0.55 }
        love.graphics.setColor(c[1] or 0, c[2] or 0, c[3] or 0, (c[4] or 0.55) * a)
        love.graphics.draw(img, x + sx, y + sy)
    end
    love.graphics.setColor(1, 1, 1, a)
    love.graphics.draw(img, x, y)
end

-- Draw exit confirmation modal (call after drawUI, needs loadedAssets)
function M.drawExitConfirm(ui, loadedAssets)
    if not M.exitConfirm.active then return end
    
    local img = loadedAssets and loadedAssets.ui and loadedAssets.ui.messageWindow
    if not img then return end
    
    local ec = M.exitConfirm
    local rc = (ui and ui.restartConfirm) or {}
    
    local W, H = ui.virtual.W, ui.virtual.H
    local iw, ih = img:getWidth(), img:getHeight()
    
    -- Dim the background (canvas) - Disabled
    -- love.graphics.setColor(0, 0, 0, 0.5)
    -- love.graphics.rectangle('fill', 0, 0, W, H)
    
    -- Calculate targetY based on config (centering)
    local cy = rc.centerY or math.floor(H * (rc.centerFracY or 0.5) + 0.5)
    local boardOffY = rc.boardOffsetY or 0
    ec.targetY = math.floor(cy - ih * 0.5 + boardOffY + 0.5)
    
    local cx = rc.centerX or math.floor(W * (rc.centerFracX or 0.5) + 0.5)
    local boardOffX = rc.boardOffsetX or 0
    local x = math.floor(cx - iw * 0.5 + boardOffX + 0.5)
    local y = math.floor(ec.y + 0.5)
    
    M.drawMessageWindow(img, x, y, ui, 1)

    -- Prompt text
    local font = (rc.font) or (ui.coreMessage and ui.coreMessage.font) or ui.font or love.graphics.getFont()
    love.graphics.setFont(font)
    local currentLang = (ui and ui.menuSettings and ui.menuSettings.language) or 'ko'
    local prompt = ec.prompt or lang.getText('menu_exit_confirm', currentLang)
    local tw = font:getWidth(prompt)
    local th = font:getHeight()
    local pc = rc.prompt or {}
    local tx = math.floor((W - tw) * 0.5 + (pc.offsetX or 0) + 0.5)
    local ty = y + math.max(pc.topPadMinPx or 16, math.floor(ih * (pc.yFrac or 0.24))) + (pc.offsetY or 0)
    local pcol = pc.color or {0.898, 0.886, 0.941, 1.0}
    love.graphics.setColor(pcol)
    love.graphics.print(prompt, tx, ty)
    
    -- Yes/No labels
    local labelYes = lang.getText('menu_yes', currentLang)
    local labelNo = lang.getText('menu_no', currentLang)
    local yesW = font:getWidth(labelYes)
    local noW = font:getWidth(labelNo)
    local lh = th
    local padX = (rc.hitPad and rc.hitPad.x) or 12
    local padY = (rc.hitPad and rc.hitPad.y) or 6
    local yesC = rc.yes or {}
    local noC = rc.no or {}
    local baseY = y + ih - lh - math.max(rc.bottomPadMinPx or 10, math.floor(ih * (yesC.yFracFromBottom or 0.10)))
    local leftPad = math.max(rc.sidePadMinPx or 10, math.floor(iw * (yesC.xFrac or 0.06)))
    local rightPad = math.max(rc.sidePadMinPx or 10, math.floor(iw * (noC.xFrac or 0.06)))
    local yesX = x + leftPad + (yesC.offsetX or 0)
    local noX = x + iw - rightPad - noW + (noC.offsetX or 0)
    local yesY = baseY + (yesC.offsetY or 0)
    local noY = baseY + (noC.offsetY or 0)
    local ycol = yesC.color or {0.949, 0.902, 0.788, 1.0}
    local ncol = noC.color or {0.949, 0.902, 0.788, 1.0}
    
    love.graphics.setColor(ycol)
    love.graphics.print(labelYes, yesX, yesY)
    love.graphics.setColor(ncol)
    love.graphics.print(labelNo, noX, noY)
    
    -- Cache click rects
    ec.rectYes = { x = yesX - padX, y = yesY - padY, w = yesW + padX * 2, h = lh + padY * 2 }
    ec.rectNo = { x = noX - padX, y = noY - padY, w = noW + padX * 2, h = lh + padY * 2 }
    
    -- Animated hover underline
    local hu = rc.hoverUnderline
    if hu and hu.enabled ~= false and (not ec.leaving) then
        local unitScale = (ui and ui.battle and ui.battle.unitScale) or 1
        local thickness = math.max(1, math.floor((hu.thicknessSourcePx or 1) * unitScale + 0.5))
        local gap = hu.gapPx or 2
        local padExtra = hu.padX or 0
        love.graphics.setColor((hu.color) or {242/255,166/255,94/255,1})
        
        if ec.ulYesProg and ec.ulYesProg > 0 then
            local ux = yesX - padX - padExtra
            local fullW = yesW + padX * 2 + padExtra * 2
            local uw = math.max(1, math.floor(fullW * ec.ulYesProg + 0.5))
            local uy = yesY + lh + gap
            love.graphics.rectangle('fill', math.floor(ux + 0.5), math.floor(uy + 0.5), uw, thickness)
        end
        
        if ec.ulNoProg and ec.ulNoProg > 0 then
            local ux = noX - padX - padExtra
            local fullW = noW + padX * 2 + padExtra * 2
            local uw = math.max(1, math.floor(fullW * ec.ulNoProg + 0.5))
            local uy = yesY + lh + gap
            love.graphics.rectangle('fill', math.floor(ux + 0.5), math.floor(uy + 0.5), uw, thickness)
        end
    end
    
    -- Reset color to white to avoid tinting subsequent draws (like the canvas itself)
    love.graphics.setColor(1, 1, 1, 1)
end

function M.mousepressed(vx, vy, button)
    if button == 1 then
        -- Stage select overlay interaction takes priority
        if M.stageSelect and M.stageSelect.active then
            local st = M.stageSelect

            -- F2 debug buttons press (Stage or Difficulty depending on st.diffActive)
            if st.showDebugUnlockPanel then
                local barW, barH = 500, 50
                local barX = (uiConfig.virtual.W - barW) * 0.5
                local barY = 20
                local btnW = 200
                local btnH = 34
                local btnGap = 40
                local btnY = barY + (barH - btnH) * 0.5
                local btn1X = barX + (barW - (btnW * 2 + btnGap)) * 0.5
                local btn2X = btn1X + btnW + btnGap

                if st.debugMedalButtons then
                    for _, r in ipairs(st.debugMedalButtons) do
                        if vx >= r.x and vx <= r.x + r.w and vy >= r.y and vy <= r.y + r.h then
                            if M.toggleDifficultyCleared then
                                M.toggleDifficultyCleared(r.stageKey or st.selectedStage or 1, r.diffKey or 1)
                            end
                            if menuClickSound then
                                if menuClickSound:isPlaying() then menuClickSound:stop() end
                                menuClickSound:play()
                            end
                            return nil
                        end
                    end
                end
                
                if st.diffActive then
                    -- Difficulty debug clicks
                    if vx >= btn1X and vx <= btn1X + btnW and vy >= btnY and vy <= btnY + btnH then
                        st.unlockedDifficulties = st.unlockedDifficulties or {
                            [1] = { [1] = true, [2] = false, [3] = false },
                            [2] = { [1] = true, [2] = false, [3] = false },
                            [3] = { [1] = true, [2] = false, [3] = false },
                        }
                        local sKey = st.selectedStage or 1
                        st.unlockedDifficulties[sKey] = st.unlockedDifficulties[sKey] or { [1] = true, [2] = false, [3] = false }
                        st.unlockedDifficulties[sKey][2] = not st.unlockedDifficulties[sKey][2]
                        if menuClickSound then
                            if menuClickSound:isPlaying() then menuClickSound:stop() end
                            menuClickSound:play()
                        end
                        return nil
                    end
                    
                    if vx >= btn2X and vx <= btn2X + btnW and vy >= btnY and vy <= btnY + btnH then
                        st.unlockedDifficulties = st.unlockedDifficulties or {
                            [1] = { [1] = true, [2] = false, [3] = false },
                            [2] = { [1] = true, [2] = false, [3] = false },
                            [3] = { [1] = true, [2] = false, [3] = false },
                        }
                        local sKey = st.selectedStage or 1
                        st.unlockedDifficulties[sKey] = st.unlockedDifficulties[sKey] or { [1] = true, [2] = false, [3] = false }
                        st.unlockedDifficulties[sKey][3] = not st.unlockedDifficulties[sKey][3]
                        if menuClickSound then
                            if menuClickSound:isPlaying() then menuClickSound:stop() end
                            menuClickSound:play()
                        end
                        return nil
                    end
                else
                    -- Stage debug clicks
                    if vx >= btn1X and vx <= btn1X + btnW and vy >= btnY and vy <= btnY + btnH then
                        st.unlockedStages = st.unlockedStages or { [1] = true, [2] = false, [3] = false }
                        st.unlockedStages[2] = not st.unlockedStages[2]
                        if menuClickSound then
                            if menuClickSound:isPlaying() then menuClickSound:stop() end
                            menuClickSound:play()
                        end
                        return nil
                    end
                    
                    if vx >= btn2X and vx <= btn2X + btnW and vy >= btnY and vy <= btnY + btnH then
                        st.unlockedStages = st.unlockedStages or { [1] = true, [2] = false, [3] = false }
                        st.unlockedStages[3] = not st.unlockedStages[3]
                        if menuClickSound then
                            if menuClickSound:isPlaying() then menuClickSound:stop() end
                            menuClickSound:play()
                        end
                        return nil
                    end
                end
            end

            -- Difficulty Selection Clicks
            if st.diffActive then
                if st.diffRects then
                    for i, r in ipairs(st.diffRects) do
                        local data = (i == 1 and difficultyEasyData) or (i == 2 and difficultyNormalData) or (i == 3 and difficultyHardData)
                        if data then
                            if alphaHitImageData(data, vx, vy, r.x, r.y, r.s or 1.0, 3, 0.05) then
                                st.diffPressedIdx = i
                                return nil
                            end
                        else
                            if vx >= r.x and vx <= r.x + r.w and vy >= r.y and vy <= r.y + r.h then
                                st.diffPressedIdx = i
                                return nil
                            end
                        end
                    end
                end
                -- If clicking outside but diff is active, maybe allow back button or block others?
                -- For now, let's allow the back button to work below.
            end

            st.pressedIndex = nil

            -- Back button press
            if st.back and st.back.rect then
                local r = st.back.rect
                if vx >= r.x and vx <= r.x + r.w and vy >= r.y and vy <= r.y + r.h then
                    st.back.pressed = true
                    return nil
                end
            end

            -- Stage card press (pixel-perfect)
            if st.stageRects then
                for i, r in ipairs(st.stageRects) do
                    local data = (i == 1) and stageCard1Data or stageCardHideData
                    if data then
                        local hit = alphaHitImageData(data, vx, vy, r.x, r.y, r.s or 1.0, 3, 0.05)
                        if (not hit) and i == 1 and stageCardStage1Data and r.stage1X and r.stage1Y then
                            hit = alphaHitImageData(stageCardStage1Data, vx, vy, r.stage1X, r.stage1Y, r.s or 1.0, 3, 0.05)
                        end
                        if (not hit) and i == 2 and stageCardStage2Data and r.stage2X and r.stage2Y then
                            hit = alphaHitImageData(stageCardStage2Data, vx, vy, r.stage2X, r.stage2Y, r.s or 1.0, 3, 0.05)
                        end
                        if (not hit) and i == 3 and stageCardStage3Data and r.stage3X and r.stage3Y then
                            hit = alphaHitImageData(stageCardStage3Data, vx, vy, r.stage3X, r.stage3Y, r.s or 1.0, 3, 0.05)
                        end
                        if hit then
                            st.pressedIndex = i
                            return nil
                        end
                    else
                        if vx >= r.x and vx <= r.x + r.w and vy >= r.y and vy <= r.y + r.h then
                            st.pressedIndex = i
                            return nil
                        end
                    end
                end
            end
            return nil
        end
        -- Check exit confirmation first if active
        if M.exitConfirm.active then
            local ec = M.exitConfirm
            if ec.rectYes and vx >= ec.rectYes.x and vx <= ec.rectYes.x + ec.rectYes.w and
               vy >= ec.rectYes.y and vy <= ec.rectYes.y + ec.rectYes.h then
                local action = ec.action or 'exit'
                ec.active = false
                ec.leaving = false
                return action
            elseif ec.rectNo and vx >= ec.rectNo.x and vx <= ec.rectNo.x + ec.rectNo.w and
                   vy >= ec.rectNo.y and vy <= ec.rectNo.y + ec.rectNo.h then
                -- No: close modal (animate out)
                ec.leaving = true
                return nil
            end
            -- Click outside buttons does nothing (modal stays open)
            return nil
        end
        -- Gate interactions during cooldown
        if M.inputCooldown and M.inputCooldown > 0 then
            return nil
        end
        
        if M.collectionRect then
            local r = M.collectionRect
            if vx >= r.x and vx <= r.x + r.w and vy >= r.y and vy <= r.y + r.h then
                M.collectionState = M.collectionState or {}
                M.collectionState.pressed = true
                return nil
            end
        end

        if M.achievementRect then
            local r = M.achievementRect
            if vx >= r.x and vx <= r.x + r.w and vy >= r.y and vy <= r.y + r.h then
                M.achievementState = M.achievementState or {}
                M.achievementState.pressed = true
                return nil
            end
        end

        if M.upgradeRect then
            local r = M.upgradeRect
            if vx >= r.x and vx <= r.x + r.w and vy >= r.y and vy <= r.y + r.h then
                M.upgradeState = M.upgradeState or {}
                M.upgradeState.pressed = true
                return nil
            end
        end

        local pi = menuMainButtonPickHoverIndex(M.buttons, vx, vy)
        if pi then
            local btn = M.buttons[pi]
            if btn.rect then
                btn.pressed = true
                return nil
            end
        end
    end
    return nil
end

function M.mousereleased(vx, vy, button)
    if button == 1 then
        -- Stage select overlay interaction
        if M.stageSelect and M.stageSelect.active then
            local st = M.stageSelect
            local H = (uiConfig and uiConfig.virtual and uiConfig.virtual.H) or 720

            -- Difficulty Selection Releases
            if st.diffActive and st.diffPressedIdx then
                local idx = st.diffPressedIdx
                local r = st.diffRects and st.diffRects[idx]
                st.diffPressedIdx = nil
                local hit = false
                if r then
                    local data = (idx == 1 and difficultyEasyData) or (idx == 2 and difficultyNormalData) or (idx == 3 and difficultyHardData)
                    if data then
                        hit = alphaHitImageData(data, vx, vy, r.x, r.y, r.s or 1.0, 3, 0.05)
                    else
                        hit = vx >= r.x and vx <= r.x + r.w and vy >= r.y and vy <= r.y + r.h
                    end
                end

                if hit then
                    if isDifficultyUnlocked(st.selectedStage, idx) then
                        -- Any difficulty (Easy/Normal/Hard) starts the game
                        if menuClickSound then
                            if menuClickSound:isPlaying() then menuClickSound:stop() end
                            menuClickSound:play()
                        end
                        
                        -- Reset everything and enter game
                        local stage = st.selectedStage or 1
                        local diffIdx = 1
                        if idx == 1 then diffIdx = 1 -- stagecard_easy.png
                        elseif idx == 2 then diffIdx = 2 -- stagecard_normal.png
                        elseif idx == 3 then diffIdx = 3 -- stagecard_hard.png
                        end

                        -- Clear the NEW! badge when the stage is played
                        if st.newStages then
                            st.newStages[stage] = nil
                        end

                        return { type = 'play', stage = stage, difficulty = diffIdx }
                    else
                        -- Play locked vibration and lock click sound
                        st.diffShakeFeedbacks = st.diffShakeFeedbacks or {}
                        st.diffShakeFeedbacks[idx] = 0.28
                        if menuHoverSound then
                            if menuHoverSound:isPlaying() then menuHoverSound:stop() end
                            menuHoverSound:play()
                        end
                    end
                end
            end

            -- Back button release
            if st.back and st.back.pressed then
                st.back.pressed = false
                if st.back.rect then
                    local r = st.back.rect
                    if vx >= r.x and vx <= r.x + r.w and vy >= r.y and vy <= r.y + r.h then
                        if menuClickSound then
                            if menuClickSound:isPlaying() then menuClickSound:stop() end
                            menuClickSound:play()
                        end
                        if st.diffActive then
                            -- Go back to stage select from difficulty select
                            if st.selectedStage == 1 or st.selectedStage == 2 then
                                beginDiffTitleHideAnim((uiConfig and uiConfig.stageSelectOverlay and uiConfig.stageSelectOverlay.difficultyTitle) or nil)
                            end
                            st.diffActive = false
                            st.diffTargetY = H
                            st.diffClosing = true
                        else
                            closeStageSelect(uiConfig)
                        end
                        return nil
                    end
                end
            end

            -- Stage card release
            if st.pressedIndex and st.stageRects and st.stageRects[st.pressedIndex] then
                local i = st.pressedIndex
                local r = st.stageRects[i]
                st.pressedIndex = nil
                local data = (i == 1) and stageCard1Data or stageCardHideData
                local hit = false
                if data then
                    hit = alphaHitImageData(data, vx, vy, r.x, r.y, r.s or 1.0, 3, 0.05)
                    if (not hit) and i == 1 and stageCardStage1Data and r.stage1X and r.stage1Y then
                        hit = alphaHitImageData(stageCardStage1Data, vx, vy, r.stage1X, r.stage1Y, r.s or 1.0, 3, 0.05)
                    end
                    if (not hit) and i == 2 and stageCardStage2Data and r.stage2X and r.stage2Y then
                        hit = alphaHitImageData(stageCardStage2Data, vx, vy, r.stage2X, r.stage2Y, r.s or 1.0, 3, 0.05)
                    end
                    if (not hit) and i == 3 and stageCardStage3Data and r.stage3X and r.stage3Y then
                        hit = alphaHitImageData(stageCardStage3Data, vx, vy, r.stage3X, r.stage3Y, r.s or 1.0, 3, 0.05)
                    end
                else
                    hit = (vx >= r.x and vx <= r.x + r.w and vy >= r.y and vy <= r.y + r.h)
                end
                if hit then
                    if isStageUnlocked(i) then
                        -- Trigger a sustained press animation for consistency
                        st.clickFeedbacks = st.clickFeedbacks or {}
                        st.clickFeedbacks[i] = 0.15 -- 0.15s of mandatory "pressed" state

                        -- Enter Difficulty Selection
                        if menuClickSound then
                            if menuClickSound:isPlaying() then menuClickSound:stop() end
                            menuClickSound:play()
                        end
                        
                        st.selectedStage = i
                        st.targetY = -H -- Slide stage window UP
                        st.diffActive = true
                        st.diffTargetY = 0 -- Slide difficulty window IN
                        st.diffClosing = false
                        st.diffTimers = {0, 0, 0}
                        st.diffAppearProg = {0, 0, 0}
                        beginDiffTitleShowAnim((uiConfig and uiConfig.stageSelectOverlay and uiConfig.stageSelectOverlay.difficultyTitle) or nil)
                    else
                        -- Trigger a high-frequency locked shake vibration
                        st.shakeFeedbacks = st.shakeFeedbacks or {}
                        st.shakeFeedbacks[i] = 0.28 -- 0.28s vibration duration to match collection/achievement button shake
                        
                        -- Play locked click sound
                        if menuHoverSound then
                            if menuHoverSound:isPlaying() then menuHoverSound:stop() end
                            menuHoverSound:play()
                        end
                    end
                end
            end

            -- If the cursor is ambiguously near the sprite edge, still allow implemented stage entry
            -- as long as we're releasing on the hovered card.
            if (not st.diffActive) and st.stageRects and (st.hoveredIndex == 1 or st.hoveredIndex == 2 or st.hoveredIndex == 3) then
                local i = st.hoveredIndex
                local r = st.stageRects[i]
                local hit = false
                local data = (i == 1) and stageCard1Data or stageCardHideData
                if data then
                    hit = alphaHitImageData(data, vx, vy, r.x, r.y, r.s or 1.0, 3, 0.05)
                end
                if (not hit) and i == 1 and stageCardStage1Data and r.stage1X and r.stage1Y then
                    hit = alphaHitImageData(stageCardStage1Data, vx, vy, r.stage1X, r.stage1Y, r.s or 1.0, 3, 0.05)
                end
                if (not hit) and i == 2 and stageCardStage2Data and r.stage2X and r.stage2Y then
                    hit = alphaHitImageData(stageCardStage2Data, vx, vy, r.stage2X, r.stage2Y, r.s or 1.0, 3, 0.05)
                end
                if (not hit) and i == 3 and stageCardStage3Data and r.stage3X and r.stage3Y then
                    hit = alphaHitImageData(stageCardStage3Data, vx, vy, r.stage3X, r.stage3Y, r.s or 1.0, 3, 0.05)
                end
                if hit then
                    if isStageUnlocked(i) then
                        if menuClickSound then
                            if menuClickSound:isPlaying() then menuClickSound:stop() end
                            menuClickSound:play()
                        end
                        st.selectedStage = i
                        st.targetY = -H
                        st.diffActive = true
                        st.diffTargetY = 0
                        st.diffClosing = false
                        st.diffTimers = {0, 0, 0}
                        st.diffAppearProg = {0, 0, 0}
                        beginDiffTitleShowAnim((uiConfig and uiConfig.stageSelectOverlay and uiConfig.stageSelectOverlay.difficultyTitle) or nil)
                    else
                        st.shakeFeedbacks = st.shakeFeedbacks or {}
                        st.shakeFeedbacks[i] = 0.28
                        if menuHoverSound then
                            if menuHoverSound:isPlaying() then menuHoverSound:stop() end
                            menuHoverSound:play()
                        end
                    end
                end
            end

            st.pressedIndex = nil
            return nil
        end
        -- Gate interactions during cooldown (modal is handled above in mousepressed)
        if (not M.exitConfirm.active) and M.inputCooldown and M.inputCooldown > 0 then
            -- Clear any press states if they somehow exist
            if M.upgradeState then M.upgradeState.pressed = false end
            if M.collectionState then M.collectionState.pressed = false end
            if M.achievementState then M.achievementState.pressed = false end
            for _, btn in ipairs(M.buttons) do btn.pressed = false end
            return nil
        end

        if M.collectionState and M.collectionState.pressed then
            M.collectionState.pressed = false
            if M.collectionRect then
                local r = M.collectionRect
                if vx >= r.x and vx <= r.x + r.w and vy >= r.y and vy <= r.y + r.h then
                    if menuClickSound then
                        if menuClickSound:isPlaying() then menuClickSound:stop() end
                        menuClickSound:play()
                    end
                    if M.collectionLocked then
                        M.collectionShake = { t = 0, dur = 0.28, amp = 2.5, freq = 58 }
                    else
                        pendingAction = 'collection'
                        pendingTimer = PENDING_DELAY
                        M.inputCooldown = BUTTON_COOLDOWN
                    end
                    return nil
                end
            end
        end

        if M.achievementState and M.achievementState.pressed then
            M.achievementState.pressed = false
            if M.achievementRect then
                local r = M.achievementRect
                if vx >= r.x and vx <= r.x + r.w and vy >= r.y and vy <= r.y + r.h then
                    if menuClickSound then
                        if menuClickSound:isPlaying() then menuClickSound:stop() end
                        menuClickSound:play()
                    end
                    if M.achievementLocked then
                        M.achievementShake = { t = 0, dur = 0.28, amp = 2.5, freq = 58 }
                    else
                        pendingAction = 'achievement'
                        pendingTimer = PENDING_DELAY
                        M.inputCooldown = BUTTON_COOLDOWN
                    end
                    return nil
                end
            end
        end

        -- Check upgrade icon
        if M.upgradeState and M.upgradeState.pressed then
            M.upgradeState.pressed = false
            if M.upgradeRect then
                local r = M.upgradeRect
                if vx >= r.x and vx <= r.x + r.w and vy >= r.y and vy <= r.y + r.h then
                    if menuClickSound then
                        if menuClickSound:isPlaying() then menuClickSound:stop() end
                        menuClickSound:play()
                    end
                    pendingAction = 'upgrade'
                    pendingTimer = PENDING_DELAY
                    M.inputCooldown = BUTTON_COOLDOWN
                    return nil
                end
            end
        end

        for idx, btn in ipairs(M.buttons) do
            if btn.pressed then
                btn.pressed = false
                if btn.rect then
                    local closest = menuMainButtonPickHoverIndex(M.buttons, vx, vy)
                    if closest == idx then
                        if menuClickSound then
                            if menuClickSound:isPlaying() then menuClickSound:stop() end
                            menuClickSound:play()
                        end
                        if btn.id == 'exit' then
                            pendingAction = 'open_exit_modal'
                        else
                            pendingAction = btn.id
                        end
                        pendingTimer = PENDING_DELAY
                        M.inputCooldown = BUTTON_COOLDOWN
                        return nil
                    end
                end
            end
        end
    end
    return nil
end

return M
