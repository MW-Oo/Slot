local M = {}

local function tryLoad(paths)
  for _, path in ipairs(paths) do
    if love.filesystem.getInfo(path, 'file') then
      local ok, img = pcall(love.graphics.newImage, path)
      if ok and img then
        img:setFilter('nearest', 'nearest')
        return img, path
      end
    end
  end
  return nil, paths[1]
end

-- Create a smaller pixel-art icon with nearest downscale to a target height
local function makeIconSmall(img, targetH)
  if not img or not targetH then return nil end
  local iw, ih = img:getWidth(), img:getHeight()
  if ih == 0 or iw == 0 then return nil end
  if ih <= targetH then
    -- Already small; keep original image at 1x
    return nil
  end
  local scale = targetH / ih
  local tw = math.max(1, math.floor(iw * scale + 0.5))
  local canvas = love.graphics.newCanvas(tw, targetH)
  canvas:setFilter('nearest', 'nearest')
  love.graphics.push('all')
  love.graphics.setCanvas(canvas)
  love.graphics.clear(0, 0, 0, 0)
  love.graphics.origin()
  love.graphics.setBlendMode('alpha', 'premultiplied')
  love.graphics.setDefaultFilter('nearest', 'nearest')
  love.graphics.setColor(1, 1, 1, 1)
  love.graphics.draw(img, 0, 0, 0, scale, scale)
  love.graphics.pop()
  return canvas
end

local function buildCandidates(basename)
  local folders = {
    'src/sprites/icons', 'src/sprites/icon', 'src/sprites',
    'sprites/icons', 'sprites/icon', 'sprites',
    'src/assets/icons', 'src/assets/icon', 'src/assets',
    'assets/icons', 'assets/icon', 'assets',
    'src/icons', 'icons', 'icon'
  }
  local exts = { '.png', '.PNG' }
  local names = { basename }
  local out = {}
  for _, f in ipairs(folders) do
    for _, n in ipairs(names) do
      for _, e in ipairs(exts) do
        table.insert(out, string.format('%s/%s%s', f, n, e))
      end
    end
  end
  return out
end

function M.load()
  local restoreNewImageData
  do
    local osName = love and love.system and love.system.getOS and love.system.getOS() or nil
    local web = osName == 'Web'
        or osName == 'HTML5'
        or (jit and jit.os == 'Emscripten')
        or (love and love.filesystem and love.filesystem.getInfo and love.filesystem.getInfo('web.flag', 'file') ~= nil)
    if web and love and love.image and love.image.newImageData then
      local originalNewImageData = love.image.newImageData
      love.image.newImageData = function(first, ...)
        if type(first) == 'string' then return nil end
        return originalNewImageData(first, ...)
      end
      restoreNewImageData = function()
        love.image.newImageData = originalNewImageData
      end
    end
  end
  M.icons = {}
  M.iconsSmall = {}
  M.starIcon = tryLoad({'src/sprites/icons/battlefieldicons/star.png'})
  M.meta = { icons = {}, anyMissing = false }
  local base = { W = 'warrior', A = 'archer', S = 'spear', M = 'mage', H = 'horse', D = 'duelist', Joker = 'joker' }

  -- Tooltip-specific icons (pre-made small versions)
  local tooltipIcons = {
    W = 'warrior_tooltip',
    A = 'archer_tooltip',
    S = 'spear_tooltip',
    M = 'mage_tooltip',
    H = 'horse_tooltip',
    D = 'duelist_tooltip'
  }

  for key, name in pairs(base) do
    local candidates = buildCandidates(name)
    local img, used = tryLoad(candidates)
    M.icons[key] = img or nil
    if key == 'Joker' then M.icons.J = img or nil end
    M.meta.icons[key] = { found = img ~= nil, tried = candidates, used = used }
    if not img then
      M.meta.anyMissing = true
      print(string.format('[assets] Missing icon for %s (tried like %s)', key, used))
    else
      print(string.format('[assets] Loaded icon for %s from %s', key, used))

      -- Check if there's a pre-made tooltip icon
      local tooltipName = tooltipIcons[key]
      if tooltipName then
        local tooltipCandidates = buildCandidates(tooltipName)
        local tooltipImg, tooltipUsed = tryLoad(tooltipCandidates)
        if tooltipImg then
          M.iconsSmall[key] = tooltipImg
          print(string.format('[assets] iconsSmall %s loaded custom tooltip icon %dx%d from %s',
            key, tooltipImg:getWidth(), tooltipImg:getHeight(), tooltipUsed))
        else
          -- Fallback to auto-generated small icon
          local small = makeIconSmall(img, 8)
          if small then
            M.iconsSmall[key] = small
            print(string.format('[assets] iconsSmall %s size = %dx%d', key, small:getWidth(), small:getHeight()))
          else
            print(string.format('[assets] iconsSmall %s uses original size %dx%d (<= target height)', key, img:getWidth(),
              img:getHeight()))
          end
        end
      else
        -- Build 8px-high small icon for tooltip title (slightly smaller)
        local small = makeIconSmall(img, 8)
        if small then
          M.iconsSmall[key] = small
          print(string.format('[assets] iconsSmall %s size = %dx%d', key, small:getWidth(), small:getHeight()))
        else
          print(string.format('[assets] iconsSmall %s uses original size %dx%d (<= target height)', key, img:getWidth(),
            img:getHeight()))
        end
      end
    end
  end

  -- Tooltip stat row icons (HP/ATK/ASPD/SPD/DIST/PWR/resources)
  M.tooltipStatIcons = {}
  M.meta.tooltipStatIcons = {}
  local statIconFiles = { hp = 'hp', atk = 'atk', aspd = 'aspd', spd = 'spd', dist = 'dist', pwr = 'pwr', essence = 'essence', gold = 'gold', middle = 'slot/middle', joker_tooltip = 'joker_tooltip' }
  for key, fname in pairs(statIconFiles) do
    local candidates = {
      'src/sprites/icons/tooltip/' .. fname .. '.png',
      'sprites/icons/tooltip/' .. fname .. '.png',
    }
    if key == 'joker_tooltip' then
      table.insert(candidates, 'src/sprites/icons/joker_tooltip.png')
      table.insert(candidates, 'sprites/icons/joker_tooltip.png')
    end
    local img, used = tryLoad(candidates)
    M.tooltipStatIcons[key] = img
    M.meta.tooltipStatIcons[key] = { found = img ~= nil, used = used }
    if img then
      print(string.format('[assets] tooltipStatIcons %s loaded from %s (%dx%d)', key, used, img:getWidth(), img:getHeight()))
    else
      M.meta.anyMissing = true
      print(string.format('[assets] Missing tooltip stat icon %s (tried like %s)', key, used))
    end
  end

  -- Class promotion cards: use dedicated stat sprites when available.
  do
    local function u255(u)
      return u / 255
    end
    local COL_TARGET = { u255(0x77), u255(0x55), u255(0x33) } -- #775533 class-card stat icons
    local COL_D76262 = { u255(0xD7), u255(0x62), u255(0x62) }
    local COL_62D7D7 = { u255(0x62), u255(0xD7), u255(0xD7) }
    local COL_WHITE = { 1, 1, 1 }
    local eps = 3.5 / 255
    local function nearRgb(r, g, b, cref)
      return math.abs(r - cref[1]) <= eps and math.abs(g - cref[2]) <= eps and math.abs(b - cref[3]) <= eps
    end
    local function applyClassCardPalette(idata, key)
      idata:mapPixel(function(_, _, r, g, b, a)
        if key == 'hp' then
          if nearRgb(r, g, b, COL_D76262) then
            return COL_TARGET[1], COL_TARGET[2], COL_TARGET[3], a
          end
        elseif key == 'atk' then
          if nearRgb(r, g, b, COL_WHITE) then
            return COL_TARGET[1], COL_TARGET[2], COL_TARGET[3], a
          end
        elseif key == 'aspd' then
          if nearRgb(r, g, b, COL_62D7D7) then
            return COL_TARGET[1], COL_TARGET[2], COL_TARGET[3], a
          end
        elseif key == 'dist' then
          if nearRgb(r, g, b, COL_WHITE) then
            return 0, 0, 0, 0
          end
          if nearRgb(r, g, b, COL_D76262) then
            return COL_TARGET[1], COL_TARGET[2], COL_TARGET[3], a
          end
        end
        return r, g, b, a
      end)
    end

    M.tooltipStatIconsClassCard = {}
    M.meta.tooltipStatIconsClassCard = {}
    local classIconFiles = { hp = 'hp_class', atk = 'atk_class', aspd = 'aspd_class', dist = 'dist_class' }
    for key, _ in pairs(statIconFiles) do
      local baseImg = M.tooltipStatIcons[key]
      local classFile = classIconFiles[key]
      if classFile then
        local candidates = {
          'src/sprites/icons/tooltip/' .. classFile .. '.png',
          'sprites/icons/tooltip/' .. classFile .. '.png',
        }
        local img, used = tryLoad(candidates)
        if img then
          local classImg = img
          local okId, idata = pcall(love.image.newImageData, used)
          if okId and idata then
            applyClassCardPalette(idata, key)
            local okIm, recolored = pcall(love.graphics.newImage, idata)
            if okIm and recolored then
              recolored:setFilter('nearest', 'nearest')
              classImg = recolored
            end
          end
          M.tooltipStatIconsClassCard[key] = classImg
          M.meta.tooltipStatIconsClassCard[key] = { ok = true, used = used }
          print(string.format('[assets] tooltipStatIconsClassCard %s loaded from %s (%dx%d)', key, used,
            classImg:getWidth(), classImg:getHeight()))
        else
          M.tooltipStatIconsClassCard[key] = baseImg
          M.meta.tooltipStatIconsClassCard[key] = { ok = false, fallback = true, used = used }
          print(string.format('[assets] Missing class-card stat icon %s (tried like %s)', key, used))
        end
      elseif baseImg then
        M.tooltipStatIconsClassCard[key] = baseImg
        M.meta.tooltipStatIconsClassCard[key] = { ok = true, shared = true }
      end
    end
  end

  -- Units (animated sprites)
  M.units = {}
  M.unitsMeta = {}

  -- Pre-load Fear icon specifically for Imprint data if needed
  -- (Though constants.lua usually points to path directly, 
  -- some systems might want it pre-registered)
  tryLoad({'src/sprites/icons/imprinticons/03Fear.png'})

  local function loadUnitSprite(name, candidates, frameW, frameH, animations)
    local img, used = tryLoad(candidates)
    if not img then
      M.unitsMeta[name] = { found = false, tried = candidates, used = used }
      print(string.format('[assets] Missing unit sprite %s (tried like %s)', name, used))
      return
    end
    -- Also keep ImageData for per-pixel hit testing
    local ok, idata = pcall(love.image.newImageData, used)
    if not ok then idata = nil end
    local iw, ih = img:getWidth(), img:getHeight()
    local cols = math.max(1, math.floor(iw / frameW))
    local rows = math.max(1, math.floor(ih / frameH))
    local quads = {}
    local bounds = {}
    -- helper to compute tight bounds of non-transparent pixels within a frame rect
    local function computeFrameBounds(qx, qy)
      if not idata then return { x = 0, y = 0, w = frameW, h = frameH } end
      -- Guard against out-of-bounds frame rect
      if qx < 0 or qy < 0 or (qx + frameW) > iw or (qy + frameH) > ih then
        return { x = 0, y = 0, w = frameW, h = frameH }
      end
      local minx, miny = frameW, frameH
      local maxx, maxy = -1, -1
      for y = 0, frameH - 1 do
        for x = 0, frameW - 1 do
          local px = qx + x
          local py = qy + y
          -- Additional bounds safety (should be redundant due to rect guard)
          if not (px < 0 or py < 0 or px >= iw or py >= ih) then
            local _, _, _, a = idata:getPixel(px, py)
            if a and a > 0.05 then
              if x < minx then minx = x end
              if y < miny then miny = y end
              if x > maxx then maxx = x end
              if y > maxy then maxy = y end
            end
          end
        end
      end
      if maxx < minx or maxy < miny then
        -- fully transparent, fallback to full frame
        return { x = 0, y = 0, w = frameW, h = frameH }
      end
      return { x = minx, y = miny, w = (maxx - minx + 1), h = (maxy - miny + 1) }
    end
    for animName, def in pairs(animations) do
      local row = (def.row or 1) - 1
      -- Validate row against image rows
      if row < 0 or row >= rows then
        print(string.format('[assets] Warning: %s.%s row=%d out of range (max rows=%d). Skipping.', name, animName,
          (def.row or 1), rows))
      else
        local frames = def.frames or 1
        -- Clamp frames to available columns to avoid overflow
        local maxFrames = math.max(1, math.min(frames, cols))
        quads[animName] = {}
        bounds[animName] = {}
        for i = 0, maxFrames - 1 do
          local qx = (i % cols) * frameW
          local qy = row * frameH
          table.insert(quads[animName], love.graphics.newQuad(qx, qy, frameW, frameH, iw, ih))
          bounds[animName][i + 1] = computeFrameBounds(qx, qy)
        end
      end
    end
    M.units[name] = {
      image = img,
      imageData = idata,
      frameW = frameW,
      frameH = frameH,
      quads = quads,
      animations =
          animations,
      bounds = bounds
    }
    M.unitsMeta[name] = {
      found = true,
      used = used,
      iw = iw,
      ih = ih,
      frameW = frameW,
      frameH = frameH,
      hasImageData =
          idata ~= nil,
      hasBounds = true
    }
    print(string.format('[assets] Loaded unit sprite %s from %s (%dx%d)', name, used, iw, ih))
  end

  -- MiniSwordMan (Warrior)
  local miniSwordManAnimations = {
    idle   = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk   = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump   = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack = { row = 4, frames = 6, speed = 0.08, loop = false },
    hit    = { row = 5, frames = 3, speed = 0.12, loop = false },
    death  = { row = 6, frames = 4, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    'MiniSwordMan',
    {
      'src/sprites/units/SwordMan/01Normal/01NormalSwordMan.png',
      'sprites/units/SwordMan/01Normal/01NormalSwordMan.png',
      -- Fallbacks (item names)
      'src/sprites/units/MiniSwordMan.png',
      'sprites/units/MiniSwordMan.png',
    },
    32, 32,
    miniSwordManAnimations
  )

  -- 기병 (Horse Cavalry) - HorseMan normal rank 1
  -- HorseMan/01Normal/01MiniHorseMan.png rows:
  -- 1 idle(8), 2 walk(6), 3 walk2(6), 4 jump(3), 5 attack(7), 6 hit(2), 7 death(6)
  local miniHorseMan01Animations = {
    idle   = { row = 1, frames = 8, speed = 0.15, loop = true },
    walk   = { row = 2, frames = 6, speed = 0.10, loop = true },
    walk2  = { row = 3, frames = 6, speed = 0.10, loop = true },
    jump   = { row = 4, frames = 3, speed = 0.12, loop = false },
    attack = { row = 5, frames = 7, speed = 0.08, loop = false },
    hit    = { row = 6, frames = 2, speed = 0.10, loop = false },
    death  = { row = 7, frames = 6, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '기병',
    {
      'src/sprites/units/HorseMan/01Normal/01MiniHorseMan.png',
      'sprites/units/HorseMan/01Normal/01MiniHorseMan.png',
    },
    32, 32,
    miniHorseMan01Animations
  )

  -- 돌격병 (Horse Cavalry Rank 2+) - HorseMan normal rank 2
  -- HorseMan/01Normal/02MiniHorseMan_01.png assumed same row layout as 01:
  -- 1 idle(8), 2 walk(6), 3 walk2(6), 4 jump(3), 5 attack(7), 6 hit(2), 7 death(6)
  local miniHorseMan02Animations = {
    idle   = { row = 1, frames = 8, speed = 0.15, loop = true },
    walk   = { row = 2, frames = 6, speed = 0.10, loop = true },
    walk2  = { row = 3, frames = 6, speed = 0.10, loop = true },
    jump   = { row = 4, frames = 3, speed = 0.12, loop = false },
    attack = { row = 5, frames = 7, speed = 0.08, loop = false },
    hit    = { row = 6, frames = 2, speed = 0.10, loop = false },
    death  = { row = 7, frames = 6, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '돌격병',
    {
      'src/sprites/units/HorseMan/01Normal/02MiniHorseMan_01.png',
      'sprites/units/HorseMan/01Normal/02MiniHorseMan_01.png',
    },
    32, 32,
    miniHorseMan02Animations
  )

  -- 도끼 기병 (Axe Cavalry) - HorseMan normal rank 2 variant
  -- HorseMan/01Normal/02MiniHorseMan_02.png rows:
  -- 1 idle(4), 2 walk(6), 3 jump(3), 4 attack(7), 5 hit(2), 6 death(5)
  local axeCavalryAnimations = {
    idle   = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk   = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump   = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack = { row = 4, frames = 7, speed = 0.08, loop = false },
    hit    = { row = 5, frames = 2, speed = 0.10, loop = false },
    death  = { row = 6, frames = 5, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '도끼 기병',
    {
      'src/sprites/units/HorseMan/01Normal/02MiniHorseMan_02.png',
      'sprites/units/HorseMan/01Normal/02MiniHorseMan_02.png',
    },
    32, 32,
    axeCavalryAnimations
  )

  -- 중기병 (Iron Cavalry) - HorseMan normal rank 3
  -- HorseMan/01Normal/03MiniHorseMan_01_01.png rows:
  -- 1 idle(4), 2 walk(6), 3 jump(3), 4 attack(7), 5 hit(2), 6 death(6)
  local miniHorseMan03Animations = {
    idle   = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk   = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump   = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack = { row = 4, frames = 7, speed = 0.08, loop = false },
    hit    = { row = 5, frames = 2, speed = 0.12, loop = false },
    death  = { row = 6, frames = 6, speed = 0.15, loop = false },
  }
  -- Primary key: English-style asset name used by promotion options
  loadUnitSprite(
    'MiniHorseMan03',
    {
      'src/sprites/units/HorseMan/01Normal/03MiniHorseMan_01_01.png',
      'sprites/units/HorseMan/01Normal/03MiniHorseMan_01_01.png',
    },
    32, 32,
    miniHorseMan03Animations
  )
  -- Alias: Korean display name used in UI cards
  loadUnitSprite(
    '중기병',
    {
      'src/sprites/units/HorseMan/01Normal/03MiniHorseMan_01_01.png',
      'sprites/units/HorseMan/01Normal/03MiniHorseMan_01_01.png',
    },
    32, 32,
    miniHorseMan03Animations
  )

  -- 철기병 (Advance HorseMan)
  -- HorseMan/02Advance/01AdvanceHorseMan.png (32x32 cells), rows:
  -- 1 idle(4), 2 walk(6), 3 jump(3), 4 attack(7), 5 hit(2), 6 death(6)
  local advanceHorseMan01Animations = {
    idle   = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk   = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump   = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack = { row = 4, frames = 7, speed = 0.08, loop = false },
    hit    = { row = 5, frames = 2, speed = 0.12, loop = false },
    death  = { row = 6, frames = 6, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '철기병',
    {
      'src/sprites/units/HorseMan/02Advance/01AdvanceHorseMan.png',
      'sprites/units/HorseMan/02Advance/01AdvanceHorseMan.png',
    },
    32, 32,
    advanceHorseMan01Animations
  )

  -- 엘프 기병 — HorseMan/02Advance/02AdvanceHorseMan_01.png (32×32), same row layout as 철기병
  loadUnitSprite(
    '엘프 기병',
    {
      'src/sprites/units/HorseMan/02Advance/02AdvanceHorseMan_01.png',
      'sprites/units/HorseMan/02Advance/02AdvanceHorseMan_01.png',
    },
    32, 32,
    advanceHorseMan01Animations
  )

  -- 야만 기병 — HorseMan/02Advance/02AdvanceHorseMan_02.png (32×32), rows:
  -- 1 idle(4), 2 walk(6), 3 attack(7), 4 death(5) — row별 프레임 수 독립
  local advanceHorseMan02Animations = {
    idle   = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk   = { row = 2, frames = 6, speed = 0.10, loop = true },
    attack = { row = 3, frames = 7, speed = 0.08, loop = false },
    death  = { row = 4, frames = 5, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '야만 기병',
    {
      'src/sprites/units/HorseMan/02Advance/02AdvanceHorseMan_02.png',
      'sprites/units/HorseMan/02Advance/02AdvanceHorseMan_02.png',
    },
    32, 32,
    advanceHorseMan02Animations
  )

  -- 광폭 기병 — HorseMan/02Advance/03AdvanceHorseMan_02_01.png (32×32), rows:
  -- 1 idle(4), 2 walk(6), 3 attack(7), 4 death(5) — 야만 기병과 동일 행·프레임 구성
  loadUnitSprite(
    '광폭 기병',
    {
      'src/sprites/units/HorseMan/02Advance/03AdvanceHorseMan_02_01.png',
      'sprites/units/HorseMan/02Advance/03AdvanceHorseMan_02_01.png',
    },
    32, 32,
    advanceHorseMan02Animations
  )

  -- 하이 엘프 기병 — HorseMan/02Advance/03AdvanceHorseMan_01_01.png (32×32)
  -- 1 idle(4), 2 walk(6), 3 fly(4), 4 jump(3), 5 attack(7), 6 hit(2), 7 death(6)
  local highElfCavalryAnimations = {
    idle   = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk   = { row = 2, frames = 6, speed = 0.10, loop = true },
    fly    = { row = 3, frames = 4, speed = 0.14, loop = true },
    jump   = { row = 4, frames = 3, speed = 0.12, loop = false },
    attack = { row = 5, frames = 7, speed = 0.08, loop = false },
    hit    = { row = 6, frames = 2, speed = 0.12, loop = false },
    death  = { row = 7, frames = 6, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '하이 엘프 기병',
    {
      'src/sprites/units/HorseMan/02Advance/03AdvanceHorseMan_01_01.png',
      'sprites/units/HorseMan/02Advance/03AdvanceHorseMan_01_01.png',
    },
    32, 32,
    highElfCavalryAnimations
  )

  -- 성기병 (Holy Cavalier) - MiniHorseMan Rank 3 HP02
  -- 03MiniHorseMan_hp02.png rows:
  -- 1 idle(4), 2 walk(6), 3 jump(3), 4 attack(5), 5 attack2(6), 6 hit(2), 7 death(4)
  local holyCavalierAnimations = {
    idle    = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk    = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump    = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack  = { row = 4, frames = 5, speed = 0.08, loop = false },
    attack2 = { row = 5, frames = 6, speed = 0.08, loop = false },
    hit     = { row = 6, frames = 2, speed = 0.12, loop = false },
    death   = { row = 7, frames = 4, speed = 0.15, loop = false },
  }
  -- Primary key: asset-style id used by promotion choices
  loadUnitSprite(
    'MiniHorseMan03_hp02',
    {
      'src/sprites/units/MiniHorseMan/03MiniHorseMan_hp02.png',
      'sprites/units/MiniHorseMan/03MiniHorseMan_hp02.png',
    },
    32, 32,
    holyCavalierAnimations
  )
  -- Korean display name
  loadUnitSprite(
    '성기병',
    {
      'src/sprites/units/MiniHorseMan/03MiniHorseMan_hp02.png',
      'sprites/units/MiniHorseMan/03MiniHorseMan_hp02.png',
    },
    32, 32,
    holyCavalierAnimations
  )
  -- Alias including English name for lookups
  loadUnitSprite(
    '성기병 (Holy Cavalier)',
    {
      'src/sprites/units/MiniHorseMan/03MiniHorseMan_hp02.png',
      'sprites/units/MiniHorseMan/03MiniHorseMan_hp02.png',
    },
    32, 32,
    holyCavalierAnimations
  )

  -- 그리즐 (Grizzle) - MiniHorseMan Rank 4 variant
  -- 04MiniHorseMan_01_02_01.png rows:
  -- 1 idle(4), 2 walk(6), 3 jump(3), 4 attack(5), 5 attack2(6), 6 hit(2), 7 death(4)
  local grizzleAnimations = {
    idle    = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk    = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump    = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack  = { row = 4, frames = 5, speed = 0.08, loop = false },
    attack2 = { row = 5, frames = 6, speed = 0.08, loop = false },
    hit     = { row = 6, frames = 2, speed = 0.12, loop = false },
    death   = { row = 7, frames = 4, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '그리즐',
    {
      'src/sprites/units/MiniHorseMan/04MiniHorseMan_01_02_01.png',
      'sprites/units/MiniHorseMan/04MiniHorseMan_01_02_01.png',
    },
    32, 32,
    grizzleAnimations
  )

  -- 데스 나이트 (Death Knight) - MiniHorseMan Rank 4
  -- 04MiniHorseMan_02_02_01.png rows per spec:
  -- 1 idle(4), 2 walk(6), 3 jump(3), 4 attack(9), 5 attack2(9), 6 attack3(9), 7 attack4(10), 8 hit(2), 9 death(9)
  local deathKnightAnimations = {
    idle    = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk    = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump    = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack  = { row = 4, frames = 9, speed = 0.08, loop = false },
    attack2 = { row = 5, frames = 9, speed = 0.08, loop = false },
    attack3 = { row = 6, frames = 9, speed = 0.08, loop = false },
    attack4 = { row = 7, frames = 10, speed = 0.08, loop = false },
    hit     = { row = 8, frames = 2, speed = 0.12, loop = false },
    death   = { row = 9, frames = 9, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '데스 나이트',
    {
      'src/sprites/units/MiniHorseMan/04MiniHorseMan_02_02_01.png',
      'sprites/units/MiniHorseMan/04MiniHorseMan_02_02_01.png',
    },
    32, 32,
    deathKnightAnimations
  )
  loadUnitSprite(
    'Death Knight',
    {
      'src/sprites/units/MiniHorseMan/04MiniHorseMan_02_02_01.png',
      'sprites/units/MiniHorseMan/04MiniHorseMan_02_02_01.png',
    },
    32, 32,
    deathKnightAnimations
  )

  -- 우르간 (Urgan) - MiniHorseMan Rank 5 variant
  -- 05MiniHorseMan_01_02_01_01.png rows:
  -- 1 idle(4), 2 walk(6), 3 jump(3), 4 attack(5), 5 attack2(6), 6 hit(2), 7 death(4)
  local urganAnimations = {
    idle    = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk    = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump    = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack  = { row = 4, frames = 5, speed = 0.08, loop = false },
    attack2 = { row = 5, frames = 6, speed = 0.08, loop = false },
    hit     = { row = 6, frames = 2, speed = 0.12, loop = false },
    death   = { row = 7, frames = 4, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '우르간',
    {
      'src/sprites/units/MiniHorseMan/05MiniHorseMan_01_02_01_01.png',
      'sprites/units/MiniHorseMan/05MiniHorseMan_01_02_01_01.png',
    },
    32, 32,
    urganAnimations
  )
  loadUnitSprite(
    'Urgan',
    {
      'src/sprites/units/MiniHorseMan/05MiniHorseMan_01_02_01_01.png',
      'sprites/units/MiniHorseMan/05MiniHorseMan_01_02_01_01.png',
    },
    32, 32,
    urganAnimations
  )

  -- 데스 로드 (Death Lord) - MiniHorseMan Rank 5
  -- 05MiniHorseMan_02_02_01_01.png: 1 idle(4), 2 walk(4), 3 attack(9), 4 death(9)
  local deathLordAnimations = {
    idle    = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk    = { row = 2, frames = 4, speed = 0.10, loop = true },
    attack  = { row = 3, frames = 9, speed = 0.08, loop = false },
    death   = { row = 4, frames = 9, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '데스 로드',
    {
      'src/sprites/units/MiniHorseMan/05MiniHorseMan_02_02_01_01.png',
      'src/sprites/units/MiniHorseMan/05MiniHorseMan_02_02_01_01.png',
    },
    32, 32,
    deathLordAnimations
  )
  loadUnitSprite(
    'Death Lord',
    {
      'src/sprites/units/MiniHorseMan/05MiniHorseMan_02_02_01_01.png',
      'src/sprites/units/MiniHorseMan/05MiniHorseMan_02_02_01_01.png',
    },
    32, 32,
    deathLordAnimations
  )

  -- MiniSwordMan02 (Warrior - Soldier rank variant)
  -- Rows per spec: 1 idle(4), 2 walk(6), 3 jump(3), 4 attack(6), 5 shield(6), 6 hit(3), 7 death(4)
  local miniSwordMan02Animations = {
    idle   = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk   = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump   = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack = { row = 4, frames = 6, speed = 0.08, loop = false },
    shield = { row = 5, frames = 6, speed = 0.08, loop = false },
    hit    = { row = 6, frames = 3, speed = 0.12, loop = false },
    death  = { row = 7, frames = 4, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    'MiniSwordMan02',
    {
      'src/sprites/units/SwordMan/01Normal/02NormalSwordMan_01.png',
      'sprites/units/SwordMan/01Normal/02NormalSwordMan_01.png',
    },
    32, 32,
    miniSwordMan02Animations
  )

  -- MiniSwordMan03 (Warrior - Knight rank variant)
  -- Rows per provided spec for 03NormalSwordMan_01_01.png:
  -- 1 idle(4), 2 walk(6), 3 jump(3), 4 attack(5), 5 shield(6), 6 hit(2), 7 death(4)
  local miniSwordMan03Animations = {
    idle   = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk   = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump   = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack = { row = 4, frames = 5, speed = 0.08, loop = false },
    shield = { row = 5, frames = 6, speed = 0.08, loop = false },
    hit    = { row = 6, frames = 2, speed = 0.12, loop = false },
    death  = { row = 7, frames = 4, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    'MiniSwordMan03',
    {
      'src/sprites/units/SwordMan/01Normal/03NormalSwordMan_01_01.png',
      'sprites/units/SwordMan/01Normal/03NormalSwordMan_01_01.png',
    },
    32, 32,
    miniSwordMan03Animations
  )

  -- 해적 (Pirate)
  -- Sprite sheet: 02NormalSwordMan_02.png
  -- Rows/frames:
  -- 1 idle(4), 2 walk(6), 3 jump(3), 4 attack(5), 5 hit(2), 6 death(4)
  local pirateAnimations = {
    idle   = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk   = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump   = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack = { row = 4, frames = 5, speed = 0.08, loop = false },
    hit    = { row = 5, frames = 2, speed = 0.12, loop = false },
    death  = { row = 6, frames = 4, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '해적',
    {
      'src/sprites/units/SwordMan/01Normal/02NormalSwordMan_02.png',
      'sprites/units/SwordMan/01Normal/02NormalSwordMan_02.png',
    },
    32, 32,
    pirateAnimations
  )

  -- 기사 (Knight)
  -- Sprite sheet: 03NormalSwordMan_01_01.png
  -- Rows/frames:
  -- 1 idle(4), 2 walk(6), 3 jump(3), 4 attack(5), 5 shield(6), 6 hit(2), 7 death(4)
  local knightAnimations = {
    idle   = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk   = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump   = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack = { row = 4, frames = 5, speed = 0.08, loop = false },
    shield = { row = 5, frames = 6, speed = 0.08, loop = false },
    hit    = { row = 6, frames = 2, speed = 0.12, loop = false },
    death  = { row = 7, frames = 4, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '기사',
    {
      'src/sprites/units/SwordMan/01Normal/03NormalSwordMan_01_01.png',
      'sprites/units/SwordMan/01Normal/03NormalSwordMan_01_01.png',
    },
    32, 32,
    knightAnimations
  )

  -- 크루세이더 (Crusader)
  -- Sprite sheet: 01PrismSwordMan.png
  -- Rows/frames:
  -- 1 idle(4), 2 walk(6), 3 jump(3), 4 attack(5), 5 hit(2), 6 death(4)
  local crusaderAnimations = {
    idle   = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk   = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump   = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack = { row = 4, frames = 5, speed = 0.08, loop = false },
    hit    = { row = 5, frames = 2, speed = 0.12, loop = false },
    death  = { row = 6, frames = 4, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '크루세이더',
    {
      'src/sprites/units/SwordMan/05Prism/01PrismSwordMan.png',
      'sprites/units/SwordMan/05Prism/01PrismSwordMan.png',
    },
    32, 32,
    crusaderAnimations
  )

  -- 스펙터 (Specter)
  -- Sprite sheet: 02PrismSwordMan_01.png
  -- Rows/frames:
  -- 1 idle(4), 2 walk(6), 3 jump(5), 4 attack(7), 5 attack2(8), 6 attack3(6), 7 attack4(10), 8 hit(2), 9 death(9)
  local specterAnimations = {
    idle    = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk    = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump    = { row = 3, frames = 5, speed = 0.12, loop = false },
    attack  = { row = 4, frames = 7, speed = 0.08, loop = false },
    attack2 = { row = 5, frames = 8, speed = 0.08, loop = false },
    attack3 = { row = 6, frames = 6, speed = 0.08, loop = false },
    attack4 = { row = 7, frames = 10, speed = 0.08, loop = false },
    hit     = { row = 8, frames = 2, speed = 0.12, loop = false },
    death   = { row = 9, frames = 9, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '스펙터',
    {
      'src/sprites/units/SwordMan/05Prism/02PrismSwordMan_01.png',
      'sprites/units/SwordMan/05Prism/02PrismSwordMan_01.png',
    },
    32, 32,
    specterAnimations
  )

  -- 플레어 (Flare)
  -- Sprite sheet: 03RareSwordMan_02_01.png
  -- Rows/frames:
  -- 1 idle(4), 2 walk(6), 3 jump(3), 4 attack(8), 5 attack2(11), 6 attack3(10), 7 hit(2), 8 death(6)
  local flareAnimations = {
    idle    = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk    = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump    = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack  = { row = 4, frames = 8, speed = 0.08, loop = false },
    attack2 = { row = 5, frames = 11, speed = 0.08, loop = false },
    attack3 = { row = 6, frames = 10, speed = 0.08, loop = false },
    hit     = { row = 7, frames = 2, speed = 0.12, loop = false },
    death   = { row = 8, frames = 6, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '플레어',
    {
      'src/sprites/units/SwordMan/03Rare/03RareSwordMan_02_01.png',
      'sprites/units/SwordMan/03Rare/03RareSwordMan_02_01.png',
    },
    40, 32,
    flareAnimations
  )

  -- 베일 (Veil)
  -- Sprite sheet: 03PrismSwordMan_01_01.png
  -- Rows/frames:
  -- 1 idle(5), 2 walk(5), 3 attack(8), 4 attack2(10), 5 attack3(10), 6 hit(2), 7 death(6)
  local veilAnimations = {
    idle    = { row = 1, frames = 5, speed = 0.15, loop = true },
    walk    = { row = 2, frames = 5, speed = 0.10, loop = true },
    attack  = { row = 3, frames = 8, speed = 0.08, loop = false },
    attack2 = { row = 4, frames = 10, speed = 0.08, loop = false },
    attack3 = { row = 5, frames = 10, speed = 0.08, loop = false },
    hit     = { row = 6, frames = 2, speed = 0.12, loop = false },
    death   = { row = 7, frames = 6, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '베일',
    {
      'src/sprites/units/SwordMan/05Prism/03PrismSwordMan_01_01.png',
      'sprites/units/SwordMan/05Prism/03PrismSwordMan_01_01.png',
    },
    32, 32,
    veilAnimations
  )

  -- 라이스 (Rice)
  -- Sprite sheet: 03PrismSwordMan_02_01.png
  -- Rows/frames:
  -- 1 idle(4), 2 walk(6), 3 jump(3), 4 attack(8), 5 attack3(11), 6 hit(2), 7 death(6)
  local riceAnimations = {
    idle    = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk    = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump    = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack  = { row = 4, frames = 8, speed = 0.08, loop = false },
    attack3 = { row = 5, frames = 11, speed = 0.08, loop = false },
    hit     = { row = 6, frames = 2, speed = 0.12, loop = false },
    death   = { row = 7, frames = 6, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '라이스',
    {
      'src/sprites/units/SwordMan/05Prism/03PrismSwordMan_02_01.png',
      'sprites/units/SwordMan/05Prism/03PrismSwordMan_02_01.png',
    },
    48, 32,
    riceAnimations
  )
  if M.units['라이스'] then
    M.units['라이스'].shadowScale = 0.95
  end

  -- 마그누스 (Magnus)
  -- Sprite sheet: 05MiniSwordMan_02_02_01_01.png
  -- Rows/frames:
  -- 1 idle(6), 2 walk(6), 3 jump(3), 4 attack(10), 5 attack3(9), 6 hit(2), 7 death(7)
  local magnusAnimations = {
    idle    = { row = 1, frames = 6, speed = 0.15, loop = true },
    walk    = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump    = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack  = { row = 4, frames = 10, speed = 0.08, loop = false },
    attack3 = { row = 5, frames = 9, speed = 0.08, loop = false },
    hit     = { row = 6, frames = 2, speed = 0.12, loop = false },
    death   = { row = 7, frames = 7, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '마그누스',
    {
      'src/sprites/units/MiniSwordMan/05MiniSwordMan_02_02_01_01.png',
      'sprites/units/MiniSwordMan/05MiniSwordMan_02_02_01_01.png',
    },
    66, 32,
    magnusAnimations
  )
  if M.units['마그누스'] then
    M.units['마그누스'].shadowBaseWidth = 18
    M.units['마그누스'].shadowPower = 2.0
  end

  -- 암기사 (Knight - HP02 variant)
  -- Sprite sheet: 03MiniSwordMan_hp02.png
  -- Rows/frames:
  -- 1 idle(4), 2 walk(6), 3 jump(3), 4 attack(6), 5 attack2(8), 6 hit(3), 7 death(7)
  local miniSwordMan03hp02Animations = {
    idle    = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk    = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump    = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack  = { row = 4, frames = 6, speed = 0.08, loop = false },
    attack2 = { row = 5, frames = 8, speed = 0.08, loop = false },
    hit     = { row = 6, frames = 3, speed = 0.12, loop = false },
    death   = { row = 7, frames = 7, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '암기사',
    {
      'src/sprites/units/MiniSwordMan/03MiniSwordMan_hp02.png',
      'sprites/units/MiniSwordMan/03MiniSwordMan_hp02.png',
    },
    32, 32,
    miniSwordMan03hp02Animations
  )

  -- 성기사 (Knight)
  -- Sprite sheet: 02RareSwordMan_01.png
  -- Rows: 1 idle(4), 2 walk(6), 3 jump(3), 4 attack(6), 5 shield(6), 6 hit(2), 7 death(6)
  local miniSwordMan03hp03Animations = {
    idle   = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk   = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump   = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack = { row = 4, frames = 6, speed = 0.08, loop = false },
    shield = { row = 5, frames = 6, speed = 0.08, loop = false },
    hit    = { row = 6, frames = 2, speed = 0.12, loop = false },
    death  = { row = 7, frames = 6, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '성기사',
    {
      'src/sprites/units/SwordMan/03Rare/02RareSwordMan_01.png',
      'sprites/units/SwordMan/03Rare/02RareSwordMan_01.png',
    },
    32, 32,
    miniSwordMan03hp03Animations
  )

  -- 팔라딘 (Paladin)
  -- Sprite sheet: 04MiniSwordMan_01_02_01.png
  -- Rows/frames:
  -- 1 idle(4), 2 walk(6), 3 jump(3), 4 attack(5), 5 attack2(5), 6 hit(2), 7 death(7)
  local paladinAnimations = {
    idle    = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk    = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump    = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack  = { row = 4, frames = 5, speed = 0.08, loop = false },
    attack2 = { row = 5, frames = 5, speed = 0.08, loop = false },
    hit     = { row = 6, frames = 2, speed = 0.12, loop = false },
    death   = { row = 7, frames = 7, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '팔라딘',
    {
      'src/sprites/units/MiniSwordMan/04MiniSwordMan_01_02_01.png',
      'sprites/units/MiniSwordMan/04MiniSwordMan_01_02_01.png',
    },
    32, 32,
    paladinAnimations
  )

  -- 레버넌트 (Revenant)
  -- Sprite sheet: 04MiniSwordMan_01_02_02.png
  -- Rows/frames:
  -- 1 idle(4), 2 walk(6), 3 jump(3), 4 attack(5), 5 attack2(8), 6 hit(2), 7 death(5)
  local revenantAnimations = {
    idle    = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk    = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump    = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack  = { row = 4, frames = 5, speed = 0.08, loop = false },
    attack2 = { row = 5, frames = 8, speed = 0.08, loop = false },
    hit     = { row = 6, frames = 2, speed = 0.12, loop = false },
    death   = { row = 7, frames = 5, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '레버넌트',
    {
      'src/sprites/units/MiniSwordMan/04MiniSwordMan_01_02_02.png',
      'sprites/units/MiniSwordMan/04MiniSwordMan_01_02_02.png',
    },
    32, 32,
    revenantAnimations
  )

  -- 드루이드 (Druid)
  -- PrinceMan/02Advance/01AdvancePrinceMan.png (32×32), rows:
  -- 1 idle(4), 2 walk(6), 3 jump(3), 4 attack(5), 5 attack2(11), 6 hit(2), 7 death(5)
  local druidAdvancePrinceManAnimations = {
    idle    = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk    = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump    = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack  = { row = 4, frames = 5, speed = 0.08, loop = false },
    attack2 = { row = 5, frames = 11, speed = 0.08, loop = false },
    hit     = { row = 6, frames = 2, speed = 0.12, loop = false },
    death   = { row = 7, frames = 5, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '드루이드',
    {
      'src/sprites/units/PrinceMan/02Advance/01AdvancePrinceMan.png',
      'sprites/units/PrinceMan/02Advance/01AdvancePrinceMan.png',
    },
    32, 32,
    druidAdvancePrinceManAnimations
  )

  -- 엔트 (Ent) — PrinceMan/02Advance/02AdvancePrinceMan_01.png (32×32)
  -- Rows: 1 idle(4), 2 walk(6), 3 jump(3), 4 attack(6), 5 hit(2), 6 death(4)
  local entAdvancePrinceMan01Animations = {
    idle   = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk   = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump   = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack = { row = 4, frames = 6, speed = 0.08, loop = false },
    hit    = { row = 5, frames = 2, speed = 0.12, loop = false },
    death  = { row = 6, frames = 4, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '엔트',
    {
      'src/sprites/units/PrinceMan/02Advance/02AdvancePrinceMan_01.png',
      'sprites/units/PrinceMan/02Advance/02AdvancePrinceMan_01.png',
    },
    32, 32,
    entAdvancePrinceMan01Animations
  )

  -- 빅터 (Victor) — PrinceMan/02Advance/02AdvancePrinceMan_02.png (32×32)
  -- Rows: 1 idle(4), 2 walk(6), 3 jump(3), 4 attack(4), 5 attack2(5), 6 hit(3), 7 death(4)
  local victorAdvancePrinceMan02Animations = {
    idle    = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk    = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump    = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack  = { row = 4, frames = 4, speed = 0.08, loop = false },
    attack2 = { row = 5, frames = 5, speed = 0.08, loop = false },
    hit     = { row = 6, frames = 3, speed = 0.12, loop = false },
    death   = { row = 7, frames = 4, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '빅터',
    {
      'src/sprites/units/PrinceMan/02Advance/02AdvancePrinceMan_02.png',
      'sprites/units/PrinceMan/02Advance/02AdvancePrinceMan_02.png',
    },
    32, 32,
    victorAdvancePrinceMan02Animations
  )

  -- 엔트로드 (Ent Lord) — PrinceMan/02Advance/03AdvancePrinceMan_01_01.png (32×32)
  -- Rows: 1 idle(4), 2 walk(6), 3 jump(3), 4 attack(6), 5 attack2(8), 6 hit(2), 7 death(4)
  local entLordAdvancePrinceMan030101Animations = {
    idle    = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk    = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump    = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack  = { row = 4, frames = 6, speed = 0.08, loop = false },
    attack2 = { row = 5, frames = 8, speed = 0.08, loop = false },
    hit     = { row = 6, frames = 2, speed = 0.12, loop = false },
    death   = { row = 7, frames = 4, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '엔트로드',
    {
      'src/sprites/units/PrinceMan/02Advance/03AdvancePrinceMan_01_01.png',
      'sprites/units/PrinceMan/02Advance/03AdvancePrinceMan_01_01.png',
    },
    32, 32,
    entLordAdvancePrinceMan030101Animations
  )

  -- 프랑켄슈타인 (Frankenstein) — PrinceMan/02Advance/03AdvancePrinceMan_02_01.png (32×32)
  -- Rows: 1 idle(4), 2 walk(6), 3 jump(3), 4 attack(8), 5 attack2(11), 6 hit(2), 7 death(5)
  local frankensteinAdvancePrinceMan030201Animations = {
    idle    = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk    = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump    = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack  = { row = 4, frames = 8, speed = 0.08, loop = false },
    attack2 = { row = 5, frames = 11, speed = 0.08, loop = false },
    hit     = { row = 6, frames = 2, speed = 0.12, loop = false },
    death   = { row = 7, frames = 5, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '프랑켄슈타인',
    {
      'src/sprites/units/PrinceMan/02Advance/03AdvancePrinceMan_02_01.png',
      'sprites/units/PrinceMan/02Advance/03AdvancePrinceMan_02_01.png',
    },
    32, 32,
    frankensteinAdvancePrinceMan030201Animations
  )

  -- 바그 (Bagg)
  -- Sprite sheet: 03AdvanceSwordMan_02_01.png
  -- Rows/frames:
  -- 1 idle(4), 2 walk(6), 3 jump(3), 4 attack(6), 5 attack2(6), 6 hit(2), 7 death(5)
  local baggAnimations = {
    idle    = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk    = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump    = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack  = { row = 4, frames = 6, speed = 0.08, loop = false },
    attack2 = { row = 5, frames = 6, speed = 0.08, loop = false },
    hit     = { row = 6, frames = 2, speed = 0.12, loop = false },
    death   = { row = 7, frames = 5, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '바그',
    {
      'src/sprites/units/SwordMan/02Advance/03AdvanceSwordMan_02_01.png',
      'sprites/units/SwordMan/02Advance/03AdvanceSwordMan_02_01.png',
    },
    32, 32,
    baggAnimations
  )

  -- 스카우트 (Scout)
  -- Sprite sheet: 02PrismSwordMan_02.png
  -- Rows/frames:
  -- 1 idle(4), 2 walk(6), 3 jump(3), 4 attack(6), 5 hit(2), 6 death(6)
  local scoutAnimations = {
    idle    = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk    = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump    = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack  = { row = 4, frames = 6, speed = 0.08, loop = false },
    hit     = { row = 5, frames = 2, speed = 0.12, loop = false },
    death   = { row = 6, frames = 6, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '스카우트',
    {
      'src/sprites/units/SwordMan/05Prism/02PrismSwordMan_02.png',
      'sprites/units/SwordMan/05Prism/02PrismSwordMan_02.png',
    },
    32, 32,
    scoutAnimations
  )

  -- 암검사
  -- Sprite sheet: 04MiniSwordMan_02_02_01.png
  -- Rows/frames:
  -- 1 idle(4), 2 walk(6), 3 jump(3), 4 attack(6), 5 hit(2), 6 death(7)
  local darkSwordsmanAnimations = {
    idle    = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk    = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump    = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack  = { row = 4, frames = 6, speed = 0.08, loop = false },
    hit     = { row = 5, frames = 2, speed = 0.12, loop = false },
    death   = { row = 6, frames = 7, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '암검사',
    {
      'src/sprites/units/MiniSwordMan/04MiniSwordMan_02_02_01.png',
      'sprites/units/MiniSwordMan/04MiniSwordMan_02_02_01.png',
    },
    32, 32,
    darkSwordsmanAnimations
  )

  -- 마검사
  -- Sprite sheet: 02LegendSwordMan_01.png
  -- Rows/frames:
  -- 1 idle(4), 2 walk(6), 3 jump(3), 4 attack(6), 5 attack2(8), 6 hit(2), 7 death(7)
  local magicSwordsmanAnimations = {
    idle    = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk    = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump    = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack  = { row = 4, frames = 6, speed = 0.08, loop = false },
    attack2 = { row = 5, frames = 8, speed = 0.08, loop = false },
    hit     = { row = 6, frames = 2, speed = 0.12, loop = false },
    death   = { row = 7, frames = 7, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '마검사',
    {
      'src/sprites/units/SwordMan/04Legend/02LegendSwordMan_01.png',
      'sprites/units/SwordMan/04Legend/02LegendSwordMan_01.png',
    },
    32, 32,
    magicSwordsmanAnimations
  )

    -- 게이즈
    -- Sprite sheet: 03LegendSwordMan_01_01.png
    -- Rows/frames:
    -- 1 idle(4), 2 walk(6), 3 jump(3), 4 attack(5), 5 attack3(8), 6 hit(2), 7 death(5)
    local gazeAnimations = {
      idle    = { row = 1, frames = 4, speed = 0.15, loop = true },
      walk    = { row = 2, frames = 6, speed = 0.10, loop = true },
      jump    = { row = 3, frames = 3, speed = 0.12, loop = false },
      attack  = { row = 4, frames = 5, speed = 0.08, loop = false },
      attack3 = { row = 5, frames = 8, speed = 0.08, loop = false },
      hit     = { row = 6, frames = 2, speed = 0.12, loop = false },
      death   = { row = 7, frames = 5, speed = 0.15, loop = false },
    }
    loadUnitSprite(
      '게이즈',
      {
        'src/sprites/units/SwordMan/04Legend/03LegendSwordMan_01_01.png',
        'sprites/units/SwordMan/04Legend/03LegendSwordMan_01_01.png',
      },
      32, 32,
      gazeAnimations
    )

  -- 엘프기사
  -- Sprite sheet: 03AdvanceSwordMan_01_01.png
  -- Rows/frames:
  -- 1 idle(4), 2 walk(6), 3 jump(4), 4 attack(7), 5 attack2(7), 6 attack3(12), 7 hit(3), 8 death(9)
  local elfKnightAnimations = {
    idle    = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk    = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump    = { row = 3, frames = 4, speed = 0.12, loop = false },
    attack  = { row = 4, frames = 7, speed = 0.08, loop = false },
    attack2 = { row = 5, frames = 7, speed = 0.08, loop = false },
    attack3 = { row = 6, frames = 12, speed = 0.10, loop = false },
    hit     = { row = 7, frames = 3, speed = 0.12, loop = false },
    death   = { row = 8, frames = 9, speed = 0.12, loop = false },
  }
  loadUnitSprite(
    '엘프기사',
    {
      'src/sprites/units/SwordMan/02Advance/03AdvanceSwordMan_01_01.png',
      'sprites/units/SwordMan/02Advance/03AdvanceSwordMan_01_01.png',
    },
    32, 32,
    elfKnightAnimations
  )

  -- 해골 투사
  -- Sprite sheet: 01LegendSwordMan.png
  -- Rows/frames:
  -- 1 idle(4), 2 walk(6), 3 jump(3), 4 attack(6), 5 shield(6), 6 hit(3), 7 death(6)
  local skullKnightAnimations = {
    idle   = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk   = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump   = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack = { row = 4, frames = 6, speed = 0.08, loop = false },
    shield = { row = 5, frames = 6, speed = 0.08, loop = false },
    hit    = { row = 6, frames = 3, speed = 0.12, loop = false },
    death  = { row = 7, frames = 6, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '해골 투사',
    {
      'src/sprites/units/SwordMan/04Legend/01LegendSwordMan.png',
      'sprites/units/SwordMan/04Legend/01LegendSwordMan.png',
    },
    32, 32,
    skullKnightAnimations
  )

  -- 공허기사 (Knight - ATK01 variant)
  -- Sprite sheet: 03MiniSwordMan_atk01.png
  -- Rows: 1 idle(4), 2 walk(6), 3 jump(3), 4 attack(5), 5 hit(2), 6 death(4)
  local miniSwordMan03atk01Animations = {
    idle   = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk   = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump   = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack = { row = 4, frames = 5, speed = 0.08, loop = false },
    hit    = { row = 5, frames = 2, speed = 0.12, loop = false },
    death  = { row = 6, frames = 4, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '공허기사',
    {
      'src/sprites/units/MiniSwordMan/03MiniSwordMan_atk01.png',
      'sprites/units/MiniSwordMan/03MiniSwordMan_atk01.png',
    },
    32, 32,
    miniSwordMan03atk01Animations
  )

  -- 화염기사 (Knight - ATK02 variant)
  -- Sprite sheet: 03MiniSwordMan_atk02.png
  -- Rows: 1 idle(8), 2 walk(6), 3 jump(4), 4 attack(8), 5 shield(5), 6 shield2(8), 7 attack2(15), 8 hit(3), 9 death(6)
  local miniSwordMan03atk02Animations = {
    idle    = { row = 1, frames = 8, speed = 0.15, loop = true },
    walk    = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump    = { row = 3, frames = 4, speed = 0.12, loop = false },
    attack  = { row = 4, frames = 8, speed = 0.08, loop = false },
    shield  = { row = 5, frames = 5, speed = 0.08, loop = false },
    shield2 = { row = 6, frames = 8, speed = 0.08, loop = false },
    attack2 = { row = 7, frames = 15, speed = 0.08, loop = false },
    hit     = { row = 8, frames = 3, speed = 0.12, loop = false },
    death   = { row = 9, frames = 6, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '화염기사',
    {
      'src/sprites/units/MiniSwordMan/03MiniSwordMan_atk02.png',
      'sprites/units/MiniSwordMan/03MiniSwordMan_atk02.png',
    },
    32, 32,
    miniSwordMan03atk02Animations
  )

  -- 사신기사 (Knight - ATK03 variant)
  -- Sprite sheet: 03MiniSwordMan_atk03.png
  -- Rows: 1 idle(4), 2 walk(6), 3 jump(3), 4 attack(5), 5 attack2(8), 6 hit(2), 7 death(4)
  local miniSwordMan03atk03Animations = {
    idle    = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk    = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump    = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack  = { row = 4, frames = 5, speed = 0.08, loop = false },
    attack2 = { row = 5, frames = 8, speed = 0.08, loop = false },
    hit     = { row = 6, frames = 2, speed = 0.12, loop = false },
    death   = { row = 7, frames = 4, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '사신기사',
    {
      'src/sprites/units/MiniSwordMan/03MiniSwordMan_atk03.png',
      'sprites/units/MiniSwordMan/03MiniSwordMan_atk03.png',
    },
    32, 32,
    miniSwordMan03atk03Animations
  )

  -- 엘프병사 (02AdvanceSwordMan_01.png)
  -- Rows: 1 idle(4), 2 walk(6), 3 jump(3), 4 attack(6), 5 attack2(5), 6 hit(2), 7 death(8)
  local miniSwordMan02elfAnimations = {
    idle    = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk    = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump    = { row = 3, frames = 3, speed = 0.12, loop = false },  
    attack  = { row = 4, frames = 6, speed = 0.08, loop = false },
    attack2 = { row = 5, frames = 5, speed = 0.08, loop = false },
    hit     = { row = 6, frames = 2, speed = 0.12, loop = false },
    death   = { row = 7, frames = 8, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '엘프병사',
    {
      'src/sprites/units/SwordMan/02Advance/02AdvanceSwordMan_01.png',
      'sprites/units/SwordMan/02Advance/02AdvanceSwordMan_01.png',
    },
    32, 32,
    miniSwordMan02elfAnimations
  )

  -- 사수 병사 (02AdvanceSwordMan_02.png)
  -- Rows: 1 idle(4), 2 walk(6), 3 jump(3), 4 attack(6), 5 attack2(6), 6 hit(2), 7 death(6)
  local marksmanSoldierAnimations = {
    idle    = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk    = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump    = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack  = { row = 4, frames = 6, speed = 0.08, loop = false },
    attack2 = { row = 5, frames = 6, speed = 0.08, loop = false },
    hit     = { row = 6, frames = 2, speed = 0.12, loop = false },
    death   = { row = 7, frames = 6, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '사수 병사',
    {
      'src/sprites/units/SwordMan/02Advance/02AdvanceSwordMan_02.png',
      'sprites/units/SwordMan/02Advance/02AdvanceSwordMan_02.png',
    },
    32, 32,
    marksmanSoldierAnimations
  )

  -- 해골 투사 (ASPD02 variant)
  -- Sprite sheet: 03MiniSwordMan_aspd02.png
  -- Rows: 1 idle(4), 2 walk(6), 3 jump(3), 4 attack(6), 5 shield(6), 6 hit(3), 7 death(6)
  local miniSwordMan03aspd02Animations = {
    idle   = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk   = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump   = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack = { row = 4, frames = 6, speed = 0.08, loop = false },
    shield = { row = 5, frames = 6, speed = 0.08, loop = false },
    hit    = { row = 6, frames = 3, speed = 0.12, loop = false },
    death  = { row = 7, frames = 6, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '해골 투사_aspd02',
    {
      'src/sprites/units/MiniSwordMan/03MiniSwordMan_aspd02.png',
      'sprites/units/MiniSwordMan/03MiniSwordMan_aspd02.png',
    },
    32, 32,
    miniSwordMan03aspd02Animations
  )

  -- 야수기사 (Knight - ASPD03 variant)
  -- Sprite sheet: 03MiniSwordMan_aspd03.png
  -- Rows: 1 idle(4), 2 walk(6), 3 jump(3), 4 attack(6), 5 attack2(6), 6 hit(2), 7 death(5)
  local miniSwordMan03aspd03Animations = {
    idle    = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk    = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump    = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack  = { row = 4, frames = 6, speed = 0.08, loop = false },
    attack2 = { row = 5, frames = 6, speed = 0.08, loop = false },
    hit     = { row = 6, frames = 2, speed = 0.12, loop = false },
    death   = { row = 7, frames = 5, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '야수기사',
    {
      'src/sprites/units/MiniSwordMan/03MiniSwordMan_aspd03.png',
      'sprites/units/MiniSwordMan/03MiniSwordMan_aspd03.png',
    },
    32, 32,
    miniSwordMan03aspd03Animations
  )

  -- 투사 (Rare SwordMan)
  -- Sprite sheet: 01RareSwordMan.png
  -- Rows/frames:
  -- 1 idle(4), 2 walk(6), 3 jump(3), 4 attack(5), 5 hit(2), 6 death(4)
  local rareSwordMan01Animations = {
    idle   = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk   = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump   = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack = { row = 4, frames = 5, speed = 0.08, loop = false },
    hit    = { row = 5, frames = 2, speed = 0.12, loop = false },
    death  = { row = 6, frames = 4, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '투사',
    {
      'src/sprites/units/SwordMan/03Rare/01RareSwordMan.png',
      'sprites/units/SwordMan/03Rare/01RareSwordMan.png',
    },
    32, 32,
    rareSwordMan01Animations
  )

  -- 오딘 (Rare SwordMan)
  -- Sprite sheet: 03RareSwordMan_01_01.png
  -- Rows/frames:
  -- 1 idle(4), 2 walk(6), 3 jump(3), 4 attack(5), 5 attack2(5), 6 hit(2), 7 death(7)
  local rareSwordMan030101Animations = {
    idle    = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk    = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump    = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack  = { row = 4, frames = 5, speed = 0.08, loop = false },
    attack2 = { row = 5, frames = 5, speed = 0.08, loop = false },
    hit     = { row = 6, frames = 2, speed = 0.12, loop = false },
    death   = { row = 7, frames = 7, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '오딘',
    {
      'src/sprites/units/SwordMan/03Rare/03RareSwordMan_01_01.png',
      'sprites/units/SwordMan/03Rare/03RareSwordMan_01_01.png',
    },
    32, 32,
    rareSwordMan030101Animations
  )

  -- 염투사 (Rare SwordMan)
  -- Sprite sheet: 02RareSwordMan_02.png
  -- Rows/frames:
  -- 1 idle(8), 2 walk(6), 3 jump(4), 4 attack(8), 5 shield(5), 6 shield2(8), 7 attack2(15), 8 hit(3), 9 death(6)
  local rareSwordMan0202Animations = {
    idle    = { row = 1, frames = 8, speed = 0.15, loop = true },
    walk    = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump    = { row = 3, frames = 4, speed = 0.12, loop = false },
    attack  = { row = 4, frames = 8, speed = 0.08, loop = false },
    shield  = { row = 5, frames = 5, speed = 0.08, loop = false },
    shield2 = { row = 6, frames = 8, speed = 0.08, loop = false },
    attack2 = { row = 7, frames = 15, speed = 0.08, loop = false },
    hit     = { row = 8, frames = 3, speed = 0.12, loop = false },
    death   = { row = 9, frames = 6, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '염투사',
    {
      'src/sprites/units/SwordMan/03Rare/02RareSwordMan_02.png',
      'sprites/units/SwordMan/03Rare/02RareSwordMan_02.png',
    },
    32, 32,
    rareSwordMan0202Animations
  )

  -- MiniArcherMan (Archer)
  local miniArcherManAnimations = {
    idle    = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk    = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump    = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack  = { row = 4, frames = 11, speed = 0.08, loop = false },
    attack2 = { row = 5, frames = 6, speed = 0.08, loop = false },
    hit     = { row = 6, frames = 3, speed = 0.15, loop = false },
    death   = { row = 7, frames = 4, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    'MiniArcherMan',
    {
      'src/sprites/units/ArcherMan/01Normal/01NormalArcherMan.png',
      'sprites/units/ArcherMan/01Normal/01NormalArcherMan.png',
      -- Fallbacks (item names)
      'src/sprites/units/MiniArcherMan.png',
      'sprites/units/MiniArcherMan.png',
    },
    32, 32,
    miniArcherManAnimations
  )

  -- MiniArcherMan02 (Archer - Shooter rank variant)
  -- Rows per spec: 1 idle(4), 2 walk(6), 3 jump(3), 4 attack(10), 5 attack2(4), 6 hit(3), 7 death(4)
  local miniArcherMan02Animations = {
    idle    = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk    = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump    = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack  = { row = 4, frames = 10, speed = 0.08, loop = false },
    attack2 = { row = 5, frames = 4, speed = 0.08, loop = false },
    hit     = { row = 6, frames = 3, speed = 0.12, loop = false },
    death   = { row = 7, frames = 4, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    'MiniArcherMan02',
    {
      'src/sprites/units/ArcherMan/01Normal/02NormalArcherMan_01.png',
      'sprites/units/ArcherMan/01Normal/02NormalArcherMan_01.png',
    },
    32, 32,
    miniArcherMan02Animations
  )

  -- 엘프궁수 (Archer - 02MiniArcherMan_02.png)
  -- Rows: 1 idle(4), 2 walk(6), 3 jump(3), 4 attack(10), 5 attack2(10), 6 hit(2), 7 death(5)
  local elfArcherManAnimations = {
    idle    = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk    = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump    = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack  = { row = 4, frames = 10, speed = 0.08, loop = false },
    attack2 = { row = 5, frames = 10, speed = 0.08, loop = false },
    hit     = { row = 6, frames = 2, speed = 0.12, loop = false },
    death   = { row = 7, frames = 5, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '엘프궁수',
    {
      'src/sprites/units/MiniArcherMan/02MiniArcherMan_02.png',
      'sprites/units/MiniArcherMan/02MiniArcherMan_02.png',
    },
    32, 32,
    elfArcherManAnimations
  )

  -- MiniArcherMan03 (Archer - 03MiniArcherMan_01_01.png variant)
  -- Rows per spec: 1 idle(4), 2 walk(6), 3 jump(3), 4 attack(11), 5 attack2(8), 6 hit(2), 7 death(4)
  local miniArcherMan03Animations = {
    idle    = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk    = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump    = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack  = { row = 4, frames = 11, speed = 0.08, loop = false },
    attack2 = { row = 5, frames = 8, speed = 0.08, loop = false },
    hit     = { row = 6, frames = 2, speed = 0.12, loop = false },
    death   = { row = 7, frames = 4, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    'MiniArcherMan03',
    {
      'src/sprites/units/ArcherMan/01Normal/03NormalArcherMan_01_01.png',
      'sprites/units/ArcherMan/01Normal/03NormalArcherMan_01_01.png',
    },
    32, 32,
    miniArcherMan03Animations
  )

  -- 순찰자 (Archer - 03MiniArcherMan_01_02.png)
  -- Rows: 1 idle(4), 2 walk(6), 3 jump(3), 4 attack(10), 5 attack2(10), 6 hit(2), 7 death(4)
  local skilledArcherManAnimations = {
    idle    = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk    = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump    = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack  = { row = 4, frames = 10, speed = 0.08, loop = false },
    attack2 = { row = 5, frames = 10, speed = 0.08, loop = false },
    hit     = { row = 6, frames = 2, speed = 0.12, loop = false },
    death   = { row = 7, frames = 4, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '순찰자',
    {
      'src/sprites/units/ArcherMan/01Normal/02NormalArcherMan_02.png',
      'sprites/units/ArcherMan/01Normal/02NormalArcherMan_02.png',
    },
    32, 32,
    skilledArcherManAnimations
  )

  -- 정찰병 (Advance ArcherMan)
  -- Sprite sheet: ArcherMan/02Advance/01AdvanceArcherMan.png
  -- Rows/frames:
  -- 1 idle(4), 2 walk(6), 3 jump(3), 4 attack(11), 5 attack2(8), 6 hit(2), 7 death(4)
  local advanceArcherManAnimations = {
    idle    = { row = 1, frames = 4,  speed = 0.15, loop = true  },
    walk    = { row = 2, frames = 6,  speed = 0.10, loop = true  },
    jump    = { row = 3, frames = 3,  speed = 0.12, loop = false },
    attack  = { row = 4, frames = 11, speed = 0.08, loop = false },
    attack2 = { row = 5, frames = 8,  speed = 0.08, loop = false },
    hit     = { row = 6, frames = 2,  speed = 0.12, loop = false },
    death   = { row = 7, frames = 4,  speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '정찰병',
    {
      'src/sprites/units/ArcherMan/02Advance/01AdvanceArcherMan.png',
      'sprites/units/ArcherMan/02Advance/01AdvanceArcherMan.png',
    },
    32, 32,
    advanceArcherManAnimations
  )

  -- 엘프 궁수 (Elf Archer)
  -- Sprite sheet: ArcherMan/02Advance/02AdvanceArcherMan_01.png
  -- Rows/frames:
  -- 1 idle(4), 2 walk(6), 3 jump(3), 4 attack(10), 5 attack2(10), 6 hit(2), 7 death(5)
  local elfArcherAnimations = {
    idle    = { row = 1, frames = 4,  speed = 0.15, loop = true  },
    walk    = { row = 2, frames = 6,  speed = 0.10, loop = true  },
    jump    = { row = 3, frames = 3,  speed = 0.12, loop = false },
    attack  = { row = 4, frames = 10, speed = 0.08, loop = false },
    attack2 = { row = 5, frames = 10, speed = 0.08, loop = false },
    hit     = { row = 6, frames = 2,  speed = 0.12, loop = false },
    death   = { row = 7, frames = 5,  speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '엘프 궁수',
    {
      'src/sprites/units/ArcherMan/02Advance/02AdvanceArcherMan_01.png',
      'sprites/units/ArcherMan/02Advance/02AdvanceArcherMan_01.png',
    },
    32, 32,
    elfArcherAnimations
  )

  -- 레인저 (Ranger)
  -- Sprite sheet: ArcherMan/02Advance/02AdvanceArcherMan_02.png
  -- 1 idle(4), 2 walk(6), 3 jump(3), 4 attack(7), 5 reload(5), 6 hit(2), 7 death(4)
  local rangerAnimations = {
    idle    = { row = 1, frames = 4,  speed = 0.15, loop = true  },
    walk    = { row = 2, frames = 6,  speed = 0.10, loop = true  },
    jump    = { row = 3, frames = 3,  speed = 0.12, loop = false },
    attack  = { row = 4, frames = 7,  speed = 0.08, loop = false },
    reload  = { row = 5, frames = 5,  speed = 0.10, loop = false },
    hit     = { row = 6, frames = 2,  speed = 0.12, loop = false },
    death   = { row = 7, frames = 4,  speed = 0.15, loop = false }
  }
  loadUnitSprite(
    '레인저',
    {
      'src/sprites/units/ArcherMan/02Advance/02AdvanceArcherMan_02.png',
      'sprites/units/ArcherMan/02Advance/02AdvanceArcherMan_02.png',
    },
    32, 32,
    rangerAnimations
  )

  -- 하이 엘프 (High Elf)
  -- Sprite sheet: ArcherMan/02Advance/03AdvanceArcherMan_01_01.png
  -- 1 idle(4), 2 walk(6), 3 jump(3), 4 attack(13), 5 attack2(9), 6 hit(2), 7 death(5)
  local highElfAnimations = {
    idle    = { row = 1, frames = 4,  speed = 0.15, loop = true  },
    walk    = { row = 2, frames = 6,  speed = 0.10, loop = true  },
    jump    = { row = 3, frames = 3,  speed = 0.12, loop = false },
    attack  = { row = 4, frames = 13, speed = 0.08, loop = false },
    attack2 = { row = 5, frames = 9,  speed = 0.08, loop = false },
    hit     = { row = 6, frames = 2,  speed = 0.12, loop = false },
    death   = { row = 7, frames = 5,  speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '하이 엘프',
    {
      'src/sprites/units/ArcherMan/02Advance/03AdvanceArcherMan_01_01.png',
      'sprites/units/ArcherMan/02Advance/03AdvanceArcherMan_01_01.png',
    },
    32, 32,
    highElfAnimations
  )

  -- 데드아이 (Deadeye)
  -- Sprite sheet: ArcherMan/02Advance/03AdvanceArcherMan_02_01.png
  -- 1 idle(4), 2 walk(6), 3 jump(3), 4 attack(7), 5 attack2(6), 6 hit(2), 7 death(4)
  local deadeyeAnimations = {
    idle    = { row = 1, frames = 4,  speed = 0.15, loop = true  },
    walk    = { row = 2, frames = 6,  speed = 0.10, loop = true  },
    jump    = { row = 3, frames = 3,  speed = 0.12, loop = false },
    attack  = { row = 4, frames = 7,  speed = 0.08, loop = false },
    attack2 = { row = 5, frames = 6,  speed = 0.08, loop = false },
    hit     = { row = 6, frames = 2,  speed = 0.12, loop = false },
    death   = { row = 7, frames = 4,  speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '데드아이',
    {
      'src/sprites/units/ArcherMan/02Advance/03AdvanceArcherMan_02_01.png',
      'sprites/units/ArcherMan/02Advance/03AdvanceArcherMan_02_01.png',
    },
    32, 32,
    deadeyeAnimations
  )

  -- 로빈 후드 (Robin Hood)
  -- Sprite sheet: 04MiniArcherMan_01_02_01.png
  -- Rows/frames:
  -- 1 idle(4), 2 walk(6), 3 jump(3), 4 attack(11), 5 attack2(8), 6 attack3(9), 7 hit(2), 8 death(4)
  local robinHoodAnimations = {
    idle    = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk    = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump    = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack  = { row = 4, frames = 11, speed = 0.08, loop = false },
    attack2 = { row = 5, frames = 8, speed = 0.08, loop = false },
    attack3 = { row = 6, frames = 9, speed = 0.08, loop = false },
    hit     = { row = 7, frames = 2, speed = 0.12, loop = false },
    death   = { row = 8, frames = 4, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '로빈 후드',
    {
      'src/sprites/units/MiniArcherMan/04MiniArcherMan_01_02_01.png',
      'sprites/units/MiniArcherMan/04MiniArcherMan_01_02_01.png',
    },
    32, 32,
    robinHoodAnimations
  )

  -- 그린 섀도우 (Green Shadow)
  -- Sprite sheet: 05MiniArcherMan_01_02_01_01.png
  -- Rows/frames:
  -- 1 idle(4), 2 walk(6), 3 jump(3), 4 attack(11), 5 attack2(8), 6 attack3(9), 7 hit(2), 8 death(4)
  local greenShadowAnimations = {
    idle    = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk    = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump    = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack  = { row = 4, frames = 11, speed = 0.08, loop = false },
    attack2 = { row = 5, frames = 8, speed = 0.08, loop = false },
    attack3 = { row = 6, frames = 9, speed = 0.08, loop = false },
    hit     = { row = 7, frames = 2, speed = 0.12, loop = false },
    death   = { row = 8, frames = 4, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '그린 섀도우',
    {
      'src/sprites/units/MiniArcherMan/05MiniArcherMan_01_02_01_01.png',
      'sprites/units/MiniArcherMan/05MiniArcherMan_01_02_01_01.png',
    },
    32, 32,
    greenShadowAnimations
  )

  -- 바이올 (Violet)
  -- Sprite sheet: 04MiniArcherMan_02_02_02.png
  -- Rows/frames:
  -- 1 idle(4), 2 walk(6), 3 jump(3), 4 attack(12), 5 attack2(10), 6 attack3(14), 7 hit(2), 8 death(7)
  local violetAnimations = {
    idle    = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk    = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump    = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack  = { row = 4, frames = 12, speed = 0.08, loop = false },
    attack2 = { row = 5, frames = 10, speed = 0.08, loop = false },
    attack3 = { row = 6, frames = 14, speed = 0.08, loop = false },
    hit     = { row = 7, frames = 2, speed = 0.12, loop = false },
    death   = { row = 8, frames = 7, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '바이올',
    {
      'src/sprites/units/MiniArcherMan/04MiniArcherMan_02_02_02.png',
      'sprites/units/MiniArcherMan/04MiniArcherMan_02_02_02.png',
    },
    32, 32,
    violetAnimations
  )

  -- 바이올렛 둠 (Violet Doom)
  -- Sprite sheet: 05MiniArcherMan_02_02_02_01.png
  -- Rows/frames:
  -- 1 idle(4), 2 walk(6), 3 jump(3), 4 attack(12), 5 attack2(10), 6 attack3(14), 7 hit(2), 8 death(7)
  local violetDoomAnimations = {
    idle    = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk    = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump    = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack  = { row = 4, frames = 12, speed = 0.08, loop = false },
    attack2 = { row = 5, frames = 10, speed = 0.08, loop = false },
    attack3 = { row = 6, frames = 14, speed = 0.08, loop = false },
    hit     = { row = 7, frames = 2, speed = 0.12, loop = false },
    death   = { row = 8, frames = 7, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '바이올렛 둠',
    {
      'src/sprites/units/MiniArcherMan/05MiniArcherMan_02_02_02_01.png',
      'sprites/units/MiniArcherMan/05MiniArcherMan_02_02_02_01.png',
    },
    32, 32,
    violetDoomAnimations
  )

  -- 엘프 사수 (Archer - 03MiniArcherMan_02_01.png)
  -- Rows: 1 idle(4), 2 walk(6), 3 jump(3), 4 attack(13), 5 attack2(9), 6 hit(2), 7 death(5)
  local elfSharpshooterAnimations = {
    idle    = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk    = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump    = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack  = { row = 4, frames = 13, speed = 0.08, loop = false },
    attack2 = { row = 5, frames = 9, speed = 0.08, loop = false },
    hit     = { row = 6, frames = 2, speed = 0.12, loop = false },
    death   = { row = 7, frames = 5, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '엘프 사수',
    {
      'src/sprites/units/MiniArcherMan/03MiniArcherMan_02_01.png',
      'sprites/units/MiniArcherMan/03MiniArcherMan_02_01.png',
    },
    32, 32,
    elfSharpshooterAnimations
  )

  -- 해골 사수 (Archer - 03MiniArcherMan_02_02.png)
  -- Rows: 1 idle(4), 2 walk(6), 3 jump(3), 4 attack(10), 5 attack2(5), 6 hit(3), 7 death(6)
  local skullSharpshooterAnimations = {
    idle    = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk    = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump    = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack  = { row = 4, frames = 10, speed = 0.08, loop = false },
    attack2 = { row = 5, frames = 5, speed = 0.08, loop = false },
    hit     = { row = 6, frames = 3, speed = 0.12, loop = false },
    death   = { row = 7, frames = 6, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '해골 사수',
    {
      'src/sprites/units/MiniArcherMan/03MiniArcherMan_02_02.png',
      'sprites/units/MiniArcherMan/03MiniArcherMan_02_02.png',
    },
    32, 32,
    skullSharpshooterAnimations
  )

  -- 암사수 (Archer - HP02 variant)
  -- Sprite sheet: 03MiniArcherMan_hp02.png
  -- Rows: 1 idle(4), 2 walk(6), 3 jump(3), 4 attack(12), 5 attack2(10), 6 attack3(14), 7 hit(3), 8 death(7)
  local miniArcherMan03hp02Animations = {
    idle    = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk    = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump    = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack  = { row = 4, frames = 12, speed = 0.08, loop = false },
    attack2 = { row = 5, frames = 10, speed = 0.08, loop = false },
    attack3 = { row = 6, frames = 14, speed = 0.08, loop = false },
    hit     = { row = 7, frames = 3, speed = 0.12, loop = false },
    death   = { row = 8, frames = 7, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '암사수',
    {
      'src/sprites/units/MiniArcherMan/03MiniArcherMan_hp02.png',
      'sprites/units/MiniArcherMan/03MiniArcherMan_hp02.png',
    },
    32, 32,
    miniArcherMan03hp02Animations
  )

  -- 명사수 (Archer - 03NormalArcherMan_02_01.png)
  -- Sprite sheet: 03NormalArcherMan_02_01.png
  -- Rows: 1 idle(4), 2 walk(6), 3 jump(3), 4 attack(9), 5 attack2(6), 6 hit(2), 7 death(4)
  local miniArcherMan03hp03Animations = {
    idle    = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk    = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump    = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack  = { row = 4, frames = 9, speed = 0.08, loop = false },
    attack2 = { row = 5, frames = 6, speed = 0.08, loop = false },
    hit     = { row = 6, frames = 2, speed = 0.12, loop = false },
    death   = { row = 7, frames = 4, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '명사수',
    {
      'src/sprites/units/ArcherMan/01Normal/03NormalArcherMan_02_01.png',
      'sprites/units/ArcherMan/01Normal/03NormalArcherMan_02_01.png',
    },
    32, 32,
    miniArcherMan03hp03Animations
  )

  -- MiniSpearMan (Spear) — per spec rows: 1 idle(4), 2 walk(6), 3 jump(3), 4 attack(7), 5 hit(3), 6 death(5)
  local miniSpearManAnimations = {
    idle   = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk   = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump   = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack = { row = 4, frames = 7, speed = 0.08, loop = false },
    hit    = { row = 5, frames = 3, speed = 0.12, loop = false },
    death  = { row = 6, frames = 5, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    'MiniSpearMan',
    {
      'src/sprites/units/SpearMan/01Normal/01NormalSpearMan.png',
      'sprites/units/SpearMan/01Normal/01NormalSpearMan.png',
    },
    32, 32,
    miniSpearManAnimations
  )

  -- MiniSpearMan02 (Spear - Cavalry rank variant)
  -- Rows per spec: 1 idle(4), 2 walk(6), 3 jump(3), 4 attack(6), 5 hit(3), 6 death(5)
  local miniSpearMan02Animations = {
    idle   = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk   = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump   = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack = { row = 4, frames = 6, speed = 0.08, loop = false },
    hit    = { row = 5, frames = 3, speed = 0.12, loop = false },
    death  = { row = 6, frames = 5, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    'MiniSpearMan02',
    {
      'src/sprites/units/SpearMan/01Normal/02NormalSpearMan_01.png',
      'sprites/units/SpearMan/01Normal/02NormalSpearMan_01.png',
    },
    32, 32,
    miniSpearMan02Animations
  )

  -- 보병 (Infantry)
  -- Sprite sheet: SpearMan/02Advance/01AdvanceSpearMan.png
  -- 1 idle(4), 2 walk(6), 3 jump(3), 4 attack(7), 5 hit(2), 6 death(5)
  local infantryAnimations = {
    idle   = { row = 1, frames = 4, speed = 0.15, loop = true  },
    walk   = { row = 2, frames = 6, speed = 0.10, loop = true  },
    jump   = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack = { row = 4, frames = 7, speed = 0.08, loop = false },
    hit    = { row = 5, frames = 2, speed = 0.12, loop = false },
    death  = { row = 6, frames = 5, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '보병',
    {
      'src/sprites/units/SpearMan/02Advance/01AdvanceSpearMan.png',
      'sprites/units/SpearMan/02Advance/01AdvanceSpearMan.png',
    },
    32, 32,
    infantryAnimations
  )

  -- 엘프 보병 (Elf Infantry)
  -- Sprite sheet: SpearMan/02Advance/02AdvanceSpearMan_01.png
  -- 1 idle(4), 2 walk(6), 3 jump(3), 4 attack(8), 5 attack2(6), 6 hit(2), 7 death(5)
  local elfInfantryAnimations = {
    idle    = { row = 1, frames = 4, speed = 0.15, loop = true  },
    walk    = { row = 2, frames = 6, speed = 0.10, loop = true  },
    jump    = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack  = { row = 4, frames = 8, speed = 0.08, loop = false },
    attack2 = { row = 5, frames = 6, speed = 0.08, loop = false },
    hit     = { row = 6, frames = 2, speed = 0.12, loop = false },
    death   = { row = 7, frames = 5, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '엘프 보병',
    {
      'src/sprites/units/SpearMan/02Advance/02AdvanceSpearMan_01.png',
      'sprites/units/SpearMan/02Advance/02AdvanceSpearMan_01.png',
    },
    32, 32,
    elfInfantryAnimations
  )

  -- 바이킹 (Spear - 02AdvanceSpearMan_02.png)
  -- Rows:
  -- 1 idle(4), 2 walk(6), 3 jump(3), 4 attack(7), 5 attack2(6), 6 attack3(5), 7 hit(2), 8 death(7)
  local vikingAnimations = {
    idle    = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk    = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump    = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack  = { row = 4, frames = 7, speed = 0.08, loop = false },
    attack2 = { row = 5, frames = 6, speed = 0.08, loop = false },
    attack3 = { row = 6, frames = 5, speed = 0.08, loop = false },
    hit     = { row = 7, frames = 2, speed = 0.12, loop = false },
    death   = { row = 8, frames = 7, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '바이킹',
    {
      'src/sprites/units/SpearMan/02Advance/02AdvanceSpearMan_02.png',
      'sprites/units/SpearMan/02Advance/02AdvanceSpearMan_02.png',
    },
    32, 32,
    vikingAnimations
  )

  -- 하이 엘프 보병 (Spear - 03AdvanceSpearMan_01_01.png)
  -- Rows: 1 idle(4), 2 walk(6), 3 jump(3), 4 attack(8), 5 shield(6), 6 hit(2), 7 death(5)
  local highElfInfantryAnimations = {
    idle   = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk   = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump   = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack = { row = 4, frames = 8, speed = 0.08, loop = false },
    shield = { row = 5, frames = 6, speed = 0.10, loop = false },
    hit    = { row = 6, frames = 2, speed = 0.12, loop = false },
    death  = { row = 7, frames = 5, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '하이 엘프 보병',
    {
      'src/sprites/units/SpearMan/02Advance/03AdvanceSpearMan_01_01.png',
      'sprites/units/SpearMan/02Advance/03AdvanceSpearMan_01_01.png',
    },
    32, 32,
    highElfInfantryAnimations
  )

  -- 바바리안 (Spear - 03AdvanceSpearMan_02_01.png)
  -- Rows: 1 idle(4), 2 walk(6), 3 jump(3), 4 attack(6), 5 attack2(6), 6 attack3(4), 7 hit(2), 8 death(6)
  local barbarianAnimations = {
    idle    = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk    = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump    = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack  = { row = 4, frames = 6, speed = 0.08, loop = false },
    attack2 = { row = 5, frames = 6, speed = 0.08, loop = false },
    attack3 = { row = 6, frames = 4, speed = 0.08, loop = false },
    hit     = { row = 7, frames = 2, speed = 0.12, loop = false },
    death   = { row = 8, frames = 6, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '바바리안',
    {
      'src/sprites/units/SpearMan/02Advance/03AdvanceSpearMan_02_01.png',
      'sprites/units/SpearMan/02Advance/03AdvanceSpearMan_02_01.png',
    },
    32, 32,
    barbarianAnimations
  )

  -- 엘프창병 (Spear - 02MiniSpearMan_02.png)
  -- Rows: 1 idle(4), 2 walk(6), 3 jump(3), 4 attack(7), 5 hit(2), 6 death(5)
  local elfSpearManAnimations = {
    idle   = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk   = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump   = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack = { row = 4, frames = 7, speed = 0.08, loop = false },
    hit    = { row = 5, frames = 2, speed = 0.12, loop = false },
    death  = { row = 6, frames = 5, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '엘프창병',
    {
      'src/sprites/units/MiniSpearMan/02MiniSpearMan_02.png',
      'sprites/units/MiniSpearMan/02MiniSpearMan_02.png',
    },
    32, 32,
    elfSpearManAnimations
  )

  -- 약탈자 (Spear - 02NormalSpearMan_02.png)
  -- Rows: 1 idle(4), 2 walk(6), 3 jump(3), 4 attack(7), 5 hit(2), 6 death(7)
  local raiderAnimations = {
    idle   = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk   = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump   = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack = { row = 4, frames = 7, speed = 0.08, loop = false },
    hit    = { row = 5, frames = 2, speed = 0.12, loop = false },
    death  = { row = 6, frames = 7, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '약탈자',
    {
      'src/sprites/units/SpearMan/01Normal/02NormalSpearMan_02.png',
      'sprites/units/SpearMan/01Normal/02NormalSpearMan_02.png',
    },
    32, 32,
    raiderAnimations
  )

  -- 무법자 (Spear - 03NormalSpearMan_02_01.png)
  -- Rows: 1 idle(4), 2 walk(6), 3 jump(3), 4 attack(6), 5 attack2(6), 6 attack3(4), 7 hit(2), 8 death(6)
  local outlawAnimations = {
    idle    = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk    = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump    = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack  = { row = 4, frames = 6, speed = 0.08, loop = false },
    attack2 = { row = 5, frames = 6, speed = 0.08, loop = false },
    attack3 = { row = 6, frames = 4, speed = 0.08, loop = false },
    hit     = { row = 7, frames = 2, speed = 0.12, loop = false },
    death   = { row = 8, frames = 6, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '무법자',
    {
      'src/sprites/units/SpearMan/01Normal/03NormalSpearMan_02_01.png',
      'sprites/units/SpearMan/01Normal/03NormalSpearMan_02_01.png',
    },
    32, 32,
    outlawAnimations
  )

  -- MiniSpearMan03 (Spear - Royal Guard rank variant, 03MiniSpearMan_01_01 sprite)
  -- Rows per spec: 1 idle(4), 2 walk(6), 3 jump(3), 4 attack(6), 5 hit(3), 6 death(5)
  local miniSpearMan03Animations = {
    idle   = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk   = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump   = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack = { row = 4, frames = 6, speed = 0.08, loop = false },
    hit    = { row = 5, frames = 3, speed = 0.12, loop = false },
    death  = { row = 6, frames = 5, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    'MiniSpearMan03',
    {
      'src/sprites/units/SpearMan/01Normal/03NormalSpearMan_01_01.png',
      'sprites/units/SpearMan/01Normal/03NormalSpearMan_01_01.png',
    },
    32, 32,
    miniSpearMan03Animations
  )

  -- Alias for display-name based lookup: '근위병' (maps to the same 03MiniSpearMan_01_01 sprite/animations)
  loadUnitSprite(
    '근위병',
    {
      'src/sprites/units/SpearMan/01Normal/03NormalSpearMan_01_01.png',
      'sprites/units/SpearMan/01Normal/03NormalSpearMan_01_01.png',
    },
    32, 32,
    miniSpearMan03Animations
  )

  -- 침묵병 (Spear - HP02 variant)
  -- Sprite sheet: 03MiniSpearMan_hp02.png
  -- Rows: 1 idle(4), 2 walk(6), 3 jump(3), 4 attack(6), 5 shield(6), 6 hit(2), 7 death(7)
  local miniSpearMan03hp02Animations = {
    idle   = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk   = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump   = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack = { row = 4, frames = 6, speed = 0.08, loop = false },
    shield = { row = 5, frames = 6, speed = 0.08, loop = false },
    hit    = { row = 6, frames = 2, speed = 0.12, loop = false },
    death  = { row = 7, frames = 7, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '침묵병',
    {
      'src/sprites/units/MiniSpearMan/03MiniSpearMan_hp02.png',
      'sprites/units/MiniSpearMan/03MiniSpearMan_hp02.png',
    },
    32, 32,
    miniSpearMan03hp02Animations
  )

  -- 엘드가드 (Spear - HP03 variant)
  -- Sprite sheet: 03MiniSpearMan_hp03.png
  -- Rows: 1 idle(4), 2 walk(6), 3 jump(3), 4 attack(8), 5 shield(6), 6 hit(2), 7 death(5)
  local miniSpearMan03hp03Animations = {
    idle   = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk   = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump   = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack = { row = 4, frames = 8, speed = 0.08, loop = false },
    shield = { row = 5, frames = 6, speed = 0.08, loop = false },
    hit    = { row = 6, frames = 2, speed = 0.12, loop = false },
    death  = { row = 7, frames = 5, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '엘드가드',
    {
      'src/sprites/units/MiniSpearMan/03MiniSpearMan_hp03.png',
      'sprites/units/MiniSpearMan/03MiniSpearMan_hp03.png',
    },
    32, 32,
    miniSpearMan03hp03Animations
  )

  -- 허스칼 (Spear - 03MiniSpearMan_01_02.png)
  -- Rows: 1 idle(4), 2 walk(6), 3 jump(3), 4 attack2(7), 5 attack(6), 6 attack3(5), 7 hit(2), 8 death(7)
  local huskarlAnimations = {
    idle    = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk    = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump    = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack2 = { row = 4, frames = 7, speed = 0.08, loop = false },
    attack  = { row = 5, frames = 6, speed = 0.08, loop = false },
    attack3 = { row = 6, frames = 5, speed = 0.08, loop = false },
    hit     = { row = 7, frames = 2, speed = 0.12, loop = false },
    death   = { row = 8, frames = 7, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '허스칼',
    {
      'src/sprites/units/MiniSpearMan/03MiniSpearMan_01_02.png',
      'sprites/units/MiniSpearMan/03MiniSpearMan_01_02.png',
    },
    32, 32,
    huskarlAnimations
  )

  -- 엘프 근위병 (Spear - 03MiniSpearMan_02_01.png)
  -- Rows: 1 idle(4), 2 walk(6), 3 jump(3), 4 attack(8), 5 shield(6), 6 hit(2), 7 death(5)
  local elfRoyalGuardAnimations = {
    idle   = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk   = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump   = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack = { row = 4, frames = 8, speed = 0.08, loop = false },
    shield = { row = 5, frames = 6, speed = 0.08, loop = false },
    hit    = { row = 6, frames = 2, speed = 0.12, loop = false },
    death  = { row = 7, frames = 5, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '엘프 근위병',
    {
      'src/sprites/units/MiniSpearMan/03MiniSpearMan_02_01.png',
      'sprites/units/MiniSpearMan/03MiniSpearMan_02_01.png',
    },
    32, 32,
    elfRoyalGuardAnimations
  )

  -- 해골 근위병 (Spear - 03MiniSpearMan_02_02.png)
  -- Rows: 1 idle(4), 2 walk(6), 3 jump(3), 4 attack(6), 5 shield(6), 6 hit(3), 7 death(6)
  local skullRoyalGuardAnimations = {
    idle   = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk   = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump   = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack = { row = 4, frames = 6, speed = 0.08, loop = false },
    shield = { row = 5, frames = 6, speed = 0.08, loop = false },
    hit    = { row = 6, frames = 3, speed = 0.12, loop = false },
    death  = { row = 7, frames = 6, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '해골 근위병',
    {
      'src/sprites/units/MiniSpearMan/03MiniSpearMan_02_02.png',
      'sprites/units/MiniSpearMan/03MiniSpearMan_02_02.png',
    },
    32, 32,
    skullRoyalGuardAnimations
  )

  -- 크러셔 (Spear - 04MiniSpearMan_02_01_02.png)
  -- Rows: 1 idle(4), 2 walk(6), 3 jump(3), 4 attack(9), 5 attack2(14), 6 hit(2), 7 death(7)
  -- NOTE: Non-uniform frame counts; each row independently sliced.
  local crusherAnimations = {
    idle    = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk    = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump    = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack  = { row = 4, frames = 9, speed = 0.08, loop = false },
    attack2 = { row = 5, frames = 14, speed = 0.08, loop = false },
    hit     = { row = 6, frames = 2, speed = 0.12, loop = false },
    death   = { row = 7, frames = 7, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '크러셔',
    {
      'src/sprites/units/MiniSpearMan/04MiniSpearMan_02_01_02.png',
      'sprites/units/MiniSpearMan/04MiniSpearMan_02_01_02.png',
    },
    40, 32,
    crusherAnimations
  )

  -- 젠 (Spear - 05MiniSpearMan_02_01_02_01.png)
  -- Rows: 1 idle(4), 2 walk(6), 3 jump(3), 4 attack(8), 5 attack2(17), 6 hit(2), 7 death(7)
  -- NOTE: Non-uniform frame counts; each row independently sliced.
  local zenAnimations = {
    idle    = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk    = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump    = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack  = { row = 4, frames = 8, speed = 0.08, loop = false },
    attack2 = { row = 5, frames = 17, speed = 0.08, loop = false },
    hit     = { row = 6, frames = 2, speed = 0.12, loop = false },
    death   = { row = 7, frames = 7, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '젠',
    {
      'src/sprites/units/MiniSpearMan/05MiniSpearMan_02_01_02_01.png',
      'sprites/units/MiniSpearMan/05MiniSpearMan_02_01_02_01.png',
    },
    48, 32,
    zenAnimations
  )

  -- 소울 리퍼 (Soul Reaper - 04MiniSpearMan_02_02_01.png)
  -- Rows: 1 idle(4), 2 walk(6), 3 attack(8), 4 hit(2), 5 death(6)
  local soulReaperAnimations = {
    idle   = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk   = { row = 2, frames = 6, speed = 0.10, loop = true },
    attack = { row = 3, frames = 8, speed = 0.10, loop = false },
    hit    = { row = 4, frames = 2, speed = 0.12, loop = false },
    death  = { row = 5, frames = 6, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '소울 리퍼',
    {
      'src/sprites/units/MiniSpearMan/04MiniSpearMan_02_02_01.png',
      'sprites/units/MiniSpearMan/04MiniSpearMan_02_02_01.png',
    },
    32, 32,
    soulReaperAnimations
  )

  -- 나이트메어 (Nightmare - 05MiniSpearMan_02_02_01_01.png)
  -- Rows: 1 idle(4), 2 walk(6), 3 jump(3), 4 attack(5), 5 attack2(8), 6 hit(2), 7 death(4)
  local nightmareAnimations = {
    idle    = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk    = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump    = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack  = { row = 4, frames = 5, speed = 0.08, loop = false },
    attack2 = { row = 5, frames = 8, speed = 0.08, loop = false },
    hit     = { row = 6, frames = 2, speed = 0.12, loop = false },
    death   = { row = 7, frames = 4, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '나이트메어',
    {
      'src/sprites/units/MiniSpearMan/05MiniSpearMan_02_02_01_01.png',
      'sprites/units/MiniSpearMan/05MiniSpearMan_02_02_01_01.png',
    },
    32, 32,
    nightmareAnimations
  )

  -- 결투사 (Duelist) - PrinceMan normal rank 1
  -- Sprite sheet: PrinceMan/01Normal/01MiniPrinceMan.png (frame 32x32)
  -- Rows per spec: 1 idle(4), 2 walk(6), 3 jump(5), 4 attack(6), 5 hit(3), 6 death(6)
  local miniPrinceMan01Animations = {
    idle   = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk   = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump   = { row = 3, frames = 5, speed = 0.12, loop = false },
    attack = { row = 4, frames = 6, speed = 0.08, loop = false },
    hit    = { row = 5, frames = 3, speed = 0.12, loop = false },
    death  = { row = 6, frames = 6, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '결투사',
    {
      'src/sprites/units/PrinceMan/01Normal/01MiniPrinceMan.png',
      'sprites/units/PrinceMan/01Normal/01MiniPrinceMan.png',
    },
    32, 32,
    miniPrinceMan01Animations
  )

  -- 황제 (Duelist rank 2 variant)
  -- Sprite sheet: PrinceMan/01Normal/02MiniPrinceMan_01.png (frame 32x32)
  -- Rows per spec (provided):
  -- 1 idle(4), 2 drink(5), 3 walk(6), 4 jump(5), 5 attack(10), 6 hit(3), 7 death(6)
  -- NOTE: Non-uniform frame counts; each row independently sliced.
  local emperorPrinceManAnimations = {
    idle   = { row = 1, frames = 4, speed = 0.15, loop = true },
    drink  = { row = 2, frames = 5, speed = 0.12, loop = false },
    walk   = { row = 3, frames = 6, speed = 0.10, loop = true },
    jump   = { row = 4, frames = 5, speed = 0.12, loop = false },
    attack = { row = 5, frames = 10, speed = 0.08, loop = false },
    hit    = { row = 6, frames = 3, speed = 0.12, loop = false },
    death  = { row = 7, frames = 6, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '황제',
    {
      'src/sprites/units/PrinceMan/01Normal/02MiniPrinceMan_01.png',
      'sprites/units/PrinceMan/01Normal/02MiniPrinceMan_01.png',
    },
    32, 32,
    emperorPrinceManAnimations
  )

  -- 베테랑 (Veteran) - Duelist rank 2 variant
  -- Sprite sheet: PrinceMan/01Normal/02MiniPrinceMan_02.png (frame 32x32)
  -- Rows per spec:
  -- 1 idle(4), 2 walk(6), 3 jump(3), 4 attack(7), 5 attack2(8), 6 hit(2), 7 death(5)
  -- NOTE: Non-uniform frame counts; each row independently sliced.
  local veteranPrinceManAnimations = {
    idle    = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk    = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump    = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack  = { row = 4, frames = 7, speed = 0.08, loop = false },
    attack2 = { row = 5, frames = 8, speed = 0.08, loop = false },
    hit     = { row = 6, frames = 2, speed = 0.12, loop = false },
    death   = { row = 7, frames = 5, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '베테랑',
    {
      'src/sprites/units/PrinceMan/01Normal/02MiniPrinceMan_02.png',
      'sprites/units/PrinceMan/01Normal/02MiniPrinceMan_02.png',
    },
    32, 32,
    veteranPrinceManAnimations
  )

  -- 해적왕 (Pirate King) - Summon variant
  -- Sprite sheet: 03NormalSwordMan_02_01.png (frame 32x32)
  -- Rows per spec:
  -- 1 idle(4), 2 walk(6), 3 jump(3), 4 attack(5), 5 shield(6), 6 hit(2), 7 death(4)
  local pirateKingAnimations = {
    idle    = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk    = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump    = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack  = { row = 4, frames = 5, speed = 0.08, loop = false },
    shield  = { row = 5, frames = 6, speed = 0.08, loop = false },
    hit     = { row = 6, frames = 2, speed = 0.12, loop = false },
    death   = { row = 7, frames = 4, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '해적왕',
    {
      'src/sprites/units/SwordMan/01Normal/03NormalSwordMan_02_01.png',
      'sprites/units/SwordMan/01Normal/03NormalSwordMan_02_01.png',
    },
    32, 32,
    pirateKingAnimations
  )

  -- 철퇴병 (Mace Soldier)
  -- Sprite sheet: 01AdvanceSwordMan.png (frame 32x32)
  -- Rows: 1 idle(4), 2 walk(6), 3 jump(3), 4 attack(7), 5 attack2(10), 6 hit(2), 7 death(5)
  local maceManAnimations = {
    idle    = { row = 1, frames = 4,  speed = 0.15, loop = true  },
    walk    = { row = 2, frames = 6,  speed = 0.10, loop = true  },
    jump    = { row = 3, frames = 3,  speed = 0.12, loop = false },
    attack  = { row = 4, frames = 7,  speed = 0.08, loop = false },
    attack2 = { row = 5, frames = 10, speed = 0.08, loop = false },
    hit     = { row = 6, frames = 2,  speed = 0.12, loop = false },
    death   = { row = 7, frames = 5,  speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '철퇴병',
    {
      'src/sprites/units/SwordMan/02Advance/01AdvanceSwordMan.png',
      'sprites/units/SwordMan/02Advance/01AdvanceSwordMan.png',
    },
    32, 32,
    maceManAnimations
  )

  -- 검황 (Warlord) - Duelist Rank 3 variant
  -- Sprite sheet: PrinceMan/01Normal/03MiniPrinceMan_01_01.png
  -- Rows: 1 idle(4), 2 walk(6), 3 jump(3), 4 attack(10), 5 attack2(4), 6 hit(2), 7 death(7)
  local warlordAnimations = {
    idle    = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk    = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump    = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack  = { row = 4, frames = 10, speed = 0.08, loop = false },
    attack2 = { row = 5, frames = 4, speed = 0.18, loop = false },
    hit     = { row = 6, frames = 2, speed = 0.12, loop = false },
    death   = { row = 7, frames = 7, speed = 0.15, loop = false },
  }
  -- Primary key
  loadUnitSprite(
    '검황',
    {
      'src/sprites/units/PrinceMan/01Normal/03MiniPrinceMan_01_01.png',
      'sprites/units/PrinceMan/01Normal/03MiniPrinceMan_01_01.png',
    },
    32, 32,
    warlordAnimations
  )
  -- Alias with English
  loadUnitSprite(
    '검황 (Warlord)',
    {
      'src/sprites/units/PrinceMan/01Normal/03MiniPrinceMan_01_01.png',
      'sprites/units/PrinceMan/01Normal/03MiniPrinceMan_01_01.png',
    },
    32, 32,
    warlordAnimations
  )

  -- 장군 (General) - Duelist rank 3 variant
  -- Sprite sheet: PrinceMan/01Normal/03MiniPrinceMan_02_01.png (frame 32x32)
  -- Rows per spec:
  -- 1 idle(4), 2 walk(6), 3 jump(3), 4 attack(8), 5 attack2(10), 6 attack3(8), 7 hit(2), 8 death(6)
  -- NOTE: Non-uniform frame counts; each row independently sliced.
  local generalPrinceManAnimations = {
    idle    = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk    = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump    = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack  = { row = 4, frames = 8, speed = 0.08, loop = false },
    attack2 = { row = 5, frames = 10, speed = 0.08, loop = false },
    attack3 = { row = 6, frames = 8, speed = 0.08, loop = false },
    hit     = { row = 7, frames = 2, speed = 0.12, loop = false },
    death   = { row = 8, frames = 6, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '장군',
    {
      'src/sprites/units/PrinceMan/01Normal/03MiniPrinceMan_02_01.png',
      'sprites/units/PrinceMan/01Normal/03MiniPrinceMan_02_01.png',
    },
    32, 32,
    generalPrinceManAnimations
  )

  -- 성황 (Prince Man variant)
  -- Sprite sheet: 03MiniPrinceMan_01_01.png (frame 32x32)
  -- Rows per spec:
  -- 1 idle(4), 2 shout(7), 3 walk(6), 4 jump(3), 5 attack(7), 6 attack2(8),
  -- 7 attack3(10), 8 attack4(11), 9 attack5(9), 10 hit(2), 11 death(7)
  -- NOTE: Non-uniform frame counts; each row independently sliced.
  local holyEmperorAnimations = {
    idle    = { row = 1, frames = 4, speed = 0.15, loop = true },
    shout   = { row = 2, frames = 7, speed = 0.10, loop = false },
    walk    = { row = 3, frames = 6, speed = 0.10, loop = true },
    jump    = { row = 4, frames = 3, speed = 0.12, loop = false },
    attack  = { row = 5, frames = 7, speed = 0.08, loop = false },
    attack2 = { row = 6, frames = 8, speed = 0.08, loop = false },
    attack3 = { row = 7, frames = 10, speed = 0.08, loop = false },
    attack4 = { row = 8, frames = 11, speed = 0.08, loop = false },
    attack5 = { row = 9, frames = 9, speed = 0.08, loop = false },
    hit     = { row = 10, frames = 2, speed = 0.12, loop = false },
    death   = { row = 11, frames = 7, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '성황',
    {
      'src/sprites/units/MiniPrinceMan/03MiniPrinceMan_01_01.png',
      'sprites/units/MiniPrinceMan/03MiniPrinceMan_01_01.png',
    },
    32, 32,
    holyEmperorAnimations
  )

  -- 검성제 (Prince Man variant)
  -- Sprite sheet: 03MiniPrinceMan_01_02.png (frame 32x32)
  -- Rows per spec:
  -- 1 idle(4), 2 walk(6), 3 jump(3), 4 attack(6), 5 attack2(7), 6 attack3(13),
  -- 7 attack4(8), 8 hit(2), 9 death(6)
  -- NOTE: Non-uniform frame counts; each row independently sliced.
  local swordEmperorAnimations = {
    idle    = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk    = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump    = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack  = { row = 4, frames = 6, speed = 0.08, loop = false },
    attack2 = { row = 5, frames = 7, speed = 0.08, loop = false },
    attack3 = { row = 6, frames = 13, speed = 0.08, loop = false },
    attack4 = { row = 7, frames = 8, speed = 0.08, loop = false },
    hit     = { row = 8, frames = 2, speed = 0.12, loop = false },
    death   = { row = 9, frames = 6, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '검성제',
    {
      'src/sprites/units/MiniPrinceMan/03MiniPrinceMan_01_02.png',
      'sprites/units/MiniPrinceMan/03MiniPrinceMan_01_02.png',
    },
    32, 32,
    swordEmperorAnimations
  )

  -- 망령 (Prince Man variant)
  -- Sprite sheet: 03MiniPrinceMan_02_02.png (frame 32x32)
  -- Rows per spec:
  -- 1 idle(4), 2 walk(4), 3 attack(7), 4 attack2(6), 5 hit(3), 6 death(6)
  -- NOTE: Non-uniform frame counts; each row independently sliced.
  local wraithAnimations = {
    idle    = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk    = { row = 2, frames = 4, speed = 0.10, loop = true },
    attack  = { row = 3, frames = 7, speed = 0.08, loop = false },
    attack2 = { row = 4, frames = 6, speed = 0.08, loop = false },
    hit     = { row = 5, frames = 3, speed = 0.12, loop = false },
    death   = { row = 6, frames = 6, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '망령',
    {
      'src/sprites/units/MiniPrinceMan/03MiniPrinceMan_02_02.png',
      'sprites/units/MiniPrinceMan/03MiniPrinceMan_02_02.png',
    },
    32, 32,
    wraithAnimations
  )

  -- 글로리 (04MiniPrinceMan_01_01_02.png)
  -- Rows: 1 idle(5), 2 walk(5), 3 attack(5), 4 hit(2), 5 death(5)
  -- Frame size: 40x40
  local gloryAnimations = {
    idle   = { row = 1, frames = 5, speed = 0.15, loop = true },
    walk   = { row = 2, frames = 5, speed = 0.10, loop = true },
    attack = { row = 3, frames = 5, speed = 0.10, loop = false },
    hit    = { row = 4, frames = 2, speed = 0.12, loop = false },
    death  = { row = 5, frames = 5, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '글로리',
    {
      'src/sprites/units/MiniPrinceMan/04MiniPrinceMan_01_01_02.png',
      'sprites/units/MiniPrinceMan/04MiniPrinceMan_01_01_02.png',
    },
    40, 40,
    gloryAnimations
  )

  -- 루시엘 (05MiniPrinceMan_01_01_02_01.png)
  -- Rows: 1 idle(6), 2 walk(6), 3 attack(6), 4 attack2(9), 5 hit(2), 6 death(5)
  -- Frame size: 40x40
  local lucielAnimations = {
    idle    = { row = 1, frames = 6, speed = 0.15, loop = true },
    walk    = { row = 2, frames = 6, speed = 0.10, loop = true },
    attack  = { row = 3, frames = 6, speed = 0.10, loop = false },
    attack2 = { row = 4, frames = 9, speed = 0.08, loop = false },
    hit     = { row = 5, frames = 2, speed = 0.12, loop = false },
    death   = { row = 6, frames = 5, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '루시엘',
    {
      'src/sprites/units/MiniPrinceMan/05MiniPrinceMan_01_01_02_01.png',
      'sprites/units/MiniPrinceMan/05MiniPrinceMan_01_01_02_01.png',
    },
    40, 40,
    lucielAnimations
  )

  -- 글룸 (04MiniPrinceMan_02_02_01.png)
  -- Rows: 1 idle(6), 2 walk(6), 3 attack(8), 4 hit(2), 5 death(7)
  -- Frame size: 32x32
  local gloomAnimations = {
    idle   = { row = 1, frames = 6, speed = 0.15, loop = true },
    walk   = { row = 2, frames = 6, speed = 0.10, loop = true },
    attack = { row = 3, frames = 8, speed = 0.08, loop = false },
    hit    = { row = 4, frames = 2, speed = 0.12, loop = false },
    death  = { row = 5, frames = 7, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '글룸',
    {
      'src/sprites/units/MiniPrinceMan/04MiniPrinceMan_02_02_01.png',
      'sprites/units/MiniPrinceMan/04MiniPrinceMan_02_02_01.png',
    },
    32, 32,
    gloomAnimations
  )

  -- 카오스 (05MiniPrinceMan_02_02_01_01.png)
  -- Rows: 1 idle(8), 2 walk(8), 3 jump(3), 4 attack(9), 5 attack2(12), 6 hit(2), 7 death(7)
  -- Frame size: 48x48
  local chaosAnimations = {
    idle    = { row = 1, frames = 8, speed = 0.15, loop = true },
    walk    = { row = 2, frames = 8, speed = 0.10, loop = true },
    jump    = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack  = { row = 4, frames = 9, speed = 0.08, loop = false },
    attack2 = { row = 5, frames = 12, speed = 0.08, loop = false },
    hit     = { row = 6, frames = 2, speed = 0.12, loop = false },
    death   = { row = 7, frames = 7, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '카오스',
    {
      'src/sprites/units/MiniPrinceMan/05MiniPrinceMan_02_02_01_01.png',
      'sprites/units/MiniPrinceMan/05MiniPrinceMan_02_02_01_01.png',
    },
    48, 48,
    chaosAnimations
  )
  if M.units['카오스'] then
    M.units['카오스'].shadowScale = 1.0
    M.units['카오스'].shadowBaseWidth = 26
    M.units['카오스'].shadowPower = 2.0 -- Ellipse-like to avoid squareness
  end

  -- 암흑장군 (Darklord) - Duelist Rank 3 HP02 variant
  -- Sprite sheet: 03MiniPrinceMan_hp02.png
  -- Rows: 1 idle(4), 2 walk(6), 3 jump(3), 4 attack(5), 5 attack2(8), 6 hit(2), 7 death(5)
  local darklordAnimations = {
    idle    = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk    = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump    = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack  = { row = 4, frames = 5, speed = 0.08, loop = false },
    attack2 = { row = 5, frames = 8, speed = 0.08, loop = false },
    hit     = { row = 6, frames = 2, speed = 0.12, loop = false },
    death   = { row = 7, frames = 5, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '암흑장군',
    {
      'src/sprites/units/MiniPrinceMan/03MiniPrinceMan_hp02.png',
      'sprites/units/MiniPrinceMan/03MiniPrinceMan_hp02.png',
    },
    32, 32,
    darklordAnimations
  )
  loadUnitSprite(
    '암흑장군 (Darklord)',
    {
      'src/sprites/units/MiniPrinceMan/03MiniPrinceMan_hp02.png',
      'sprites/units/MiniPrinceMan/03MiniPrinceMan_hp02.png',
    },
    32, 32,
    darklordAnimations
  )

  -- 우드워든 (Wood Warden) - Duelist Rank 3 HP03 variant
  -- Sprite sheet: 03MiniPrinceMan_hp03.png
  -- Rows: 1 idle(4), 2 walk(6), 3 jump(3), 4 attack(6), 5 attack2(8), 6 hit(2), 7 death(4)
  local woodWardenAnimations = {
    idle    = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk    = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump    = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack  = { row = 4, frames = 6, speed = 0.08, loop = false },
    attack2 = { row = 5, frames = 8, speed = 0.08, loop = false },
    hit     = { row = 6, frames = 2, speed = 0.12, loop = false },
    death   = { row = 7, frames = 4, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '우드워든',
    {
      'src/sprites/units/MiniPrinceMan/03MiniPrinceMan_hp03.png',
      'sprites/units/MiniPrinceMan/03MiniPrinceMan_hp03.png',
    },
    32, 32,
    woodWardenAnimations
  )
  loadUnitSprite(
    '우드워든 (Wood Warden)',
    {
      'src/sprites/units/MiniPrinceMan/03MiniPrinceMan_hp03.png',
      'sprites/units/MiniPrinceMan/03MiniPrinceMan_hp03.png',
    },
    32, 32,
    woodWardenAnimations
  )

  -- MiniMage (Mage normal rank 1)
  -- Rows per spec: 1 idle(4), 2 walk(6), 3 jump(3), 4 attack(11), 5 attack2(9), 6 attack3(9), 7 hit(2), 8 death(9)
  local miniMageAnimations = {
    idle    = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk    = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump    = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack  = { row = 4, frames = 11, speed = 0.08, loop = false },
    attack2 = { row = 5, frames = 9, speed = 0.08, loop = false },
    attack3 = { row = 6, frames = 9, speed = 0.08, loop = false },
    hit     = { row = 7, frames = 2, speed = 0.12, loop = false },
    death   = { row = 8, frames = 9, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    'MiniMage',
    {
      'src/sprites/units/Mage/01Normal/01NormalMage.png',
      'sprites/units/Mage/01Normal/01NormalMage.png',
    },
    32, 32,
    miniMageAnimations
  )

  -- 안틀러 (Antler) — Mage variant
  -- Sprite sheet: 05MiniMage_02_01_02_01.png (frame 32x32, 7 rows)
  -- Rows per spec:
  -- 1 idle(4), 2 walk(6), 3 jump(3), 4 attack(8), 5 attack2(10), 6 hit(2), 7 death(6)
  local antlerAnimations = {
    idle    = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk    = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump    = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack  = { row = 4, frames = 8, speed = 0.08, loop = false },
    attack2 = { row = 5, frames = 10, speed = 0.08, loop = false },
    hit     = { row = 6, frames = 2, speed = 0.12, loop = false },
    death   = { row = 7, frames = 6, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '안틀러',
    {
      'src/sprites/units/MiniMage/05MiniMage_02_01_02_01.png',
      'sprites/units/MiniMage/05MiniMage_02_01_02_01.png',
    },
    32, 32,
    antlerAnimations
  )

  -- 주술사 (Mage normal rank 2)
  -- Sprite sheet: 02NormalMage_01.png
  -- Rows per spec (frame 32x32, 9 rows total):
  -- 1 idle(4), 2 walk(6), 3 jump(3), 4 attack(11), 5 attack2(9), 6 attack3(9), 7 attack4(10), 8 hit(2), 9 death(9)
  local witchAnimations = {
    idle    = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk    = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump    = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack  = { row = 4, frames = 11, speed = 0.08, loop = false },
    attack2 = { row = 5, frames = 9, speed = 0.08, loop = false },
    attack3 = { row = 6, frames = 9, speed = 0.08, loop = false },
    attack4 = { row = 7, frames = 10, speed = 0.08, loop = false },
    hit     = { row = 8, frames = 2, speed = 0.12, loop = false },
    death   = { row = 9, frames = 9, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '주술사',
    {
      'src/sprites/units/Mage/01Normal/02NormalMage_01.png',
      'sprites/units/Mage/01Normal/02NormalMage_01.png',
    },
    32, 32,
    witchAnimations
  )

  -- 마도사 (Advance Mage) — Mage/02Advance/01AdvanceMage.png (32×32), rows:
  -- 1 idle(4), 2 walk(6), 3 jump(3), 4 attack(9), 5 attack2(6), 6 hit(2), 7 death(4)
  local advanceMage01Animations = {
    idle    = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk    = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump    = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack  = { row = 4, frames = 9, speed = 0.08, loop = false },
    attack2 = { row = 5, frames = 6, speed = 0.08, loop = false },
    hit     = { row = 6, frames = 2, speed = 0.12, loop = false },
    death   = { row = 7, frames = 4, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '마도사',
    {
      'src/sprites/units/Mage/02Advance/01AdvanceMage.png',
      'sprites/units/Mage/02Advance/01AdvanceMage.png',
    },
    32, 32,
    advanceMage01Animations
  )

  -- 엘프법사 (Elf Mage) — Mage/02Advance/02AdvanceMage_01.png (32×32), rows:
  -- 1 idle(4), 2 walk(6), 3 jump(3), 4 attack(11), 5 attack2(8), 6 attack3(5), 7 hit(2), 8 death(8)
  local advanceMage02Animations = {
    idle    = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk    = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump    = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack  = { row = 4, frames = 11, speed = 0.08, loop = false },
    attack2 = { row = 5, frames = 8, speed = 0.08, loop = false },
    attack3 = { row = 6, frames = 5, speed = 0.08, loop = false },
    hit     = { row = 7, frames = 2, speed = 0.12, loop = false },
    death   = { row = 8, frames = 8, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '엘프법사',
    {
      'src/sprites/units/Mage/02Advance/02AdvanceMage_01.png',
      'sprites/units/Mage/02Advance/02AdvanceMage_01.png',
    },
    32, 32,
    advanceMage02Animations
  )

  -- 야생법사 (Wild Mage) — Mage/02Advance/02AdvanceMage_02.png (32×32)
  -- Rows: 1 idle(4), 2 walk(6), 3 jump(3), 4 attack2(5), 5 attack(12), 6 hit(2), 7 death(5)
  local wildMage02Animations = {
    idle    = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk    = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump    = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack2 = { row = 4, frames = 5, speed = 0.08, loop = false },
    attack  = { row = 5, frames = 12, speed = 0.08, loop = false },
    hit     = { row = 6, frames = 2, speed = 0.12, loop = false },
    death   = { row = 7, frames = 5, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '야생법사',
    {
      'src/sprites/units/Mage/02Advance/02AdvanceMage_02.png',
      'sprites/units/Mage/02Advance/02AdvanceMage_02.png',
    },
    32, 32,
    wildMage02Animations
  )

  -- 원시법사 (Primitive Mage) — Mage/02Advance/03AdvanceMage_02_01.png (32×32)
  -- Rows: 1 idle(4), 2 walk(6), 3 jump(3), 4 attack2(5), 5 attack(12), 6 hit(2), 7 death(5)
  local primitiveMage02Animations = {
    idle    = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk    = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump    = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack2 = { row = 4, frames = 5, speed = 0.08, loop = false },
    attack  = { row = 5, frames = 12, speed = 0.08, loop = false },
    hit     = { row = 6, frames = 2, speed = 0.12, loop = false },
    death   = { row = 7, frames = 5, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '원시법사',
    {
      'src/sprites/units/Mage/02Advance/03AdvanceMage_02_01.png',
      'sprites/units/Mage/02Advance/03AdvanceMage_02_01.png',
    },
    32, 32,
    primitiveMage02Animations
  )

  -- 대주술사 (Arch Mage) — Mage normal rank 3
  -- Sprite sheet: 03NormalMage_01_01.png (frame 32x32)
  -- Rows per spec:
  -- 1 idle(4), 2 walk(6), 3 jump(3), 4 attack(11), 5 attack2(11), 6 hit(2), 7 death(5)
  local archMageAnimations = {
    idle    = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk    = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump    = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack  = { row = 4, frames = 11, speed = 0.08, loop = false },
    attack2 = { row = 5, frames = 11, speed = 0.08, loop = false },
    hit     = { row = 6, frames = 2, speed = 0.12, loop = false },
    death   = { row = 7, frames = 5, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '대주술사',
    {
      'src/sprites/units/Mage/01Normal/03NormalMage_01_01.png',
      'sprites/units/Mage/01Normal/03NormalMage_01_01.png',
    },
    32, 32,
    archMageAnimations
  )

  -- 치유술사 (Healer) — Mage normal rank 2 variant
  -- Sprite sheet: 02NormalMage_02.png (frame 32x32)
  -- Rows per spec:
  -- 1 idle(4), 2 walk(6), 3 jump(3), 4 attack(5), 5 attack2(10), 6 hit(2), 7 death(5)
  local healerAnimations = {
    idle    = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk    = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump    = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack  = { row = 4, frames = 5, speed = 0.08, loop = false },
    attack2 = { row = 5, frames = 10, speed = 0.068, loop = false },
    hit     = { row = 6, frames = 2, speed = 0.12, loop = false },
    death   = { row = 7, frames = 5, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '치유술사',
    {
      'src/sprites/units/Mage/01Normal/02NormalMage_02.png',
      'sprites/units/Mage/01Normal/02NormalMage_02.png',
    },
    32, 32,
    healerAnimations
  )

  -- 대사제 (Priest) — Mage normal rank 3 variant
  -- Sprite sheet: 03NormalMage_02_01.png (frame 32x32)
  -- Rows per spec:
  -- 1 idle(4), 2 walk(7), 3 wand(6), 4 jump(4), 5 throw(7), 6 attack(11), 7 attack2(10), 8 hit(2), 9 death(7)
  local priestAnimations = {
    idle    = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk    = { row = 2, frames = 7, speed = 0.10, loop = true },
    wand    = { row = 3, frames = 6, speed = 0.08, loop = false },
    jump    = { row = 4, frames = 4, speed = 0.12, loop = false },
    throw   = { row = 5, frames = 7, speed = 0.08, loop = false },
    attack  = { row = 6, frames = 11, speed = 0.08, loop = false },
    attack2 = { row = 7, frames = 10, speed = 0.08, loop = false },
    hit     = { row = 8, frames = 2, speed = 0.12, loop = false },
    death   = { row = 9, frames = 7, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '대사제',
    {
      'src/sprites/units/Mage/01Normal/03NormalMage_02_01.png',
      'sprites/units/Mage/01Normal/03NormalMage_02_01.png',
    },
    32, 32,
    priestAnimations
  )

  -- 엘프 현자 (Elf Sage) — Mage/02Advance/03AdvanceMage_01_01.png (32×32)
  -- Rows: 1 idle(4), 2 walk(6), 3 jump(3), 4 attack(11), 5 attack2(9), 6 attack3(8), 7 hit(2), 8 death(5)
  local elfSage02Animations = {
    idle    = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk    = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump    = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack  = { row = 4, frames = 11, speed = 0.08, loop = false },
    attack2 = { row = 5, frames = 9, speed = 0.08, loop = false },
    attack3 = { row = 6, frames = 8, speed = 0.08, loop = false },
    hit     = { row = 7, frames = 2, speed = 0.12, loop = false },
    death   = { row = 8, frames = 5, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '엘프 현자',
    {
      'src/sprites/units/Mage/02Advance/03AdvanceMage_01_01.png',
      'sprites/units/Mage/02Advance/03AdvanceMage_01_01.png',
    },
    32, 32,
    elfSage02Animations
  )

  -- 루나 현자 (Luna Sage) — Mage variant
  -- Sprite sheet: 04MiniMage_02_01_02.png (frame 32x32)
  -- Rows per spec:
  -- 1 idle(4), 2 walk(6), 3 jump(3), 4 attack(9), 5 attack2(9), 6 hit(2), 7 death(6)
  local lunaSageAnimations = {
    idle    = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk    = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump    = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack  = { row = 4, frames = 9, speed = 0.08, loop = false },
    attack2 = { row = 5, frames = 9, speed = 0.08, loop = false },
    hit     = { row = 6, frames = 2, speed = 0.12, loop = false },
    death   = { row = 7, frames = 6, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '루나 현자',
    {
      'src/sprites/units/MiniMage/04MiniMage_02_01_02.png',
      'sprites/units/MiniMage/04MiniMage_02_01_02.png',
    },
    32, 32,
    lunaSageAnimations
  )

  -- 해골 마도사 (Skeleton Sorcerer) — Mage variant
  -- Sprite sheet: 03MiniMage_02_02.png (frame 32x32)
  -- Rows per spec:
  -- 1 idle(4), 2 walk(6), 3 jump(3), 4 attack(7), 5 attack2(7), 6 hit(3), 7 death(8)
  local skeletonMageAnimations = {
    idle    = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk    = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump    = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack  = { row = 4, frames = 7, speed = 0.08, loop = false },
    attack2 = { row = 5, frames = 7, speed = 0.08, loop = false },
    hit     = { row = 6, frames = 3, speed = 0.12, loop = false },
    death   = { row = 7, frames = 8, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '해골 마도사',
    {
      'src/sprites/units/MiniMage/03MiniMage_02_02.png',
      'sprites/units/MiniMage/03MiniMage_02_02.png',
    },
    32, 32,
    skeletonMageAnimations
  )

  -- 리치 (Lich) — Mage variant
  -- Sprite sheet: 04MiniMage_02_02_01.png (frame 32x32)
  -- Rows per spec:
  -- 1 idle(4), 2 walk(6), 3 attack(7), 4 attack2(8), 5 attack3(6), 6 hit(3), 7 death(7)
  local lichAnimations = {
    idle    = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk    = { row = 2, frames = 6, speed = 0.10, loop = true },
    attack  = { row = 3, frames = 7, speed = 0.08, loop = false },
    attack2 = { row = 4, frames = 8, speed = 0.08, loop = false },
    attack3 = { row = 5, frames = 6, speed = 0.08, loop = false },
    hit     = { row = 6, frames = 3, speed = 0.12, loop = false },
    death   = { row = 7, frames = 7, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '리치',
    {
      'src/sprites/units/MiniMage/04MiniMage_02_02_01.png',
      'sprites/units/MiniMage/04MiniMage_02_02_01.png',
    },
    32, 32,
    lichAnimations
  )

  -- 네크로 로드 (Necro Lord) — Mage variant
  -- Sprite sheet: 05MiniMage_02_02_01_01.png (frame 40x40, 8 rows)
  -- Rows per spec:
  -- 1 idle(5), 2 walk(6), 3 attack2(16), 4 attack(15), 5 attack3(11), 6 attack4(13), 7 hit(3), 8 death(13)
  local necroLordAnimations = {
    idle    = { row = 1, frames = 5, speed = 0.15, loop = true },
    walk    = { row = 2, frames = 6, speed = 0.10, loop = true },
    attack2 = { row = 3, frames = 16, speed = 0.08, loop = false },
    attack  = { row = 4, frames = 15, speed = 0.08, loop = false },
    attack3 = { row = 5, frames = 11, speed = 0.08, loop = false },
    attack4 = { row = 6, frames = 13, speed = 0.08, loop = false },
    hit     = { row = 7, frames = 3, speed = 0.12, loop = false },
    death   = { row = 8, frames = 13, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '네크로 로드',
    {
      'src/sprites/units/MiniMage/05MiniMage_02_02_01_01.png',
      'sprites/units/MiniMage/05MiniMage_02_02_01_01.png',
    },
    40, 40,
    necroLordAnimations
  )

  -- 엘프 주술사 (Elf Mage) — Mage variant
  -- Sprite sheet: 02MiniMage_02.png (frame 32x32)
  -- Rows per spec:
  -- 1 idle(4), 2 walk(6), 3 jump(3), 4 attack(11), 5 attack2(8), 6 attack3(5), 7 hit(2), 8 death(8)
  local elfMageAnimations = {
    idle    = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk    = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump    = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack  = { row = 4, frames = 11, speed = 0.08, loop = false },
    attack2 = { row = 5, frames = 8, speed = 0.08, loop = false },
    attack3 = { row = 6, frames = 5, speed = 0.08, loop = false },
    hit     = { row = 7, frames = 2, speed = 0.12, loop = false },
    death   = { row = 8, frames = 8, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '엘프 주술사',
    {
      'src/sprites/units/MiniMage/02MiniMage_02.png',
      'sprites/units/MiniMage/02MiniMage_02.png',
    },
    32, 32,
    elfMageAnimations
  )

  -- 현자 엘프 (Elf Sage) — Mage Rank 3 sheet used for Duelist Rank 3 as requested
  -- Sprite sheet: 03MiniMage_hp01.png (frame 32x32)
  -- Rows per spec:
  -- 1 idle(4), 2 walk(6), 3 jump(3), 4 attack(11), 5 attack2(8), 6 attack3(5), 7 hit(2), 8 death(8)
  local elfSageAnimations = {
    idle    = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk    = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump    = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack  = { row = 4, frames = 11, speed = 0.08, loop = false },
    attack2 = { row = 5, frames = 8, speed = 0.08, loop = false },
    attack3 = { row = 6, frames = 5, speed = 0.08, loop = false },
    hit     = { row = 7, frames = 2, speed = 0.12, loop = false },
    death   = { row = 8, frames = 8, speed = 0.15, loop = false },
  }
  -- Primary key: Korean name
  loadUnitSprite(
    '현자 엘프',
    {
      'src/sprites/units/MiniMage/03MiniMage_hp01.png',
      'sprites/units/MiniMage/03MiniMage_hp01.png',
    },
    32, 32,
    elfSageAnimations
  )
  -- Alias key including English for display/lookups
  loadUnitSprite(
    '현자 엘프 (Elf Sage)',
    {
      'src/sprites/units/MiniMage/03MiniMage_hp01.png',
      'sprites/units/MiniMage/03MiniMage_hp01.png',
    },
    32, 32,
    elfSageAnimations
  )

  -- 암흑술사 (Shadow Sorcerer) — Mage Rank 3 HP02 variant
  -- Sprite sheet: 03MiniMage_hp02.png (frame 32x32)
  -- Rows per spec:
  -- 1 idle(4), 2 walk(6), 3 jump(3), 4 attack(7), 5 attack2(10), 6 hit(2), 7 death(7)
  local shadowSorcererAnimations = {
    idle    = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk    = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump    = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack  = { row = 4, frames = 7, speed = 0.08, loop = false },
    attack2 = { row = 5, frames = 10, speed = 0.08, loop = false },
    hit     = { row = 6, frames = 2, speed = 0.12, loop = false },
    death   = { row = 7, frames = 7, speed = 0.15, loop = false },
  }
  -- Primary key
  loadUnitSprite(
    '암흑술사',
    {
      'src/sprites/units/MiniMage/03MiniMage_hp02.png',
      'sprites/units/MiniMage/03MiniMage_hp02.png',
    },
    32, 32,
    shadowSorcererAnimations
  )
  -- Alias with English
  loadUnitSprite(
    '암흑술사 (Shadow Sorcerer)',
    {
      'src/sprites/units/MiniMage/03MiniMage_hp02.png',
      'sprites/units/MiniMage/03MiniMage_hp02.png',
    },
    32, 32,
    shadowSorcererAnimations
  )

  -- 본메이지 (Bone Mage) — Mage Rank 3 HP03 variant
  -- Sprite sheet: 03MiniMage_hp03.png (frame 32x32)
  -- Rows mapping:
  -- 1 idle(4), 2 walk(6), 3 jump(3), 4 attack(5), 5 attack2(7), 6 hit(2), 7 death(8)
  local boneMageAnimations = {
    idle    = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk    = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump    = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack  = { row = 4, frames = 5, speed = 0.08, loop = false },
    attack2 = { row = 5, frames = 7, speed = 0.08, loop = false },
    hit     = { row = 6, frames = 2, speed = 0.12, loop = false },
    death   = { row = 7, frames = 8, speed = 0.15, loop = false },
  }
  -- Primary key
  loadUnitSprite(
    '본메이지',
    {
      'src/sprites/units/MiniMage/03MiniMage_hp03.png',
      'sprites/units/MiniMage/03MiniMage_hp03.png',
    },
    32, 32,
    boneMageAnimations
  )
  -- Alias with English
  loadUnitSprite(
    '본메이지 (Bone Mage)',
    {
      'src/sprites/units/MiniMage/03MiniMage_hp03.png',
      'sprites/units/MiniMage/03MiniMage_hp03.png',
    },
    32, 32,
    boneMageAnimations
  )

  -- Enemy: 눈알벌레 (Eye Crawler) — src/sprites/enemy/Eyes/01EyeCrawler.png (32x32)
  -- Rows mapping per spec:
  -- 1: idle (4), 2: walk (6), 3: jump (3), 4: attack (5), 5: hit (2), 6: death (3)
  local eyeCrawlerAnimations = {
    idle   = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk   = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump   = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack = { row = 4, frames = 5, speed = 0.10, loop = false },
    hit    = { row = 5, frames = 2, speed = 0.12, loop = false },
    death  = { row = 6, frames = 3, speed = 0.15, loop = false },
  }
  local eyeCrawlerPaths = {
    'src/sprites/enemy/Eyes/01EyeCrawler.png',
    'sprites/enemy/Eyes/01EyeCrawler.png',
    'src/sprites/enemy/Eyes/01Eye Crawler.png',
    'sprites/enemy/Eyes/01Eye Crawler.png',
  }
  loadUnitSprite('눈알벌레 (Eye Crawler)', eyeCrawlerPaths, 32, 32, eyeCrawlerAnimations)
  loadUnitSprite('눈알벌레', eyeCrawlerPaths, 32, 32, eyeCrawlerAnimations)
  loadUnitSprite('Eye Crawler', eyeCrawlerPaths, 32, 32, eyeCrawlerAnimations)

  -- Enemy: 눈알박쥐 (Eye Bat) — src/sprites/enemy/Eyes/02EyeBat.png (32x32)
  -- Rows mapping per spec:
  -- 1: idle (4), 2: hit (3), 3: death (4)
  local eyeBatAnimations = {
    idle  = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk  = { row = 1, frames = 4, speed = 0.15, loop = true }, -- same row as idle
    hit   = { row = 2, frames = 3, speed = 0.12, loop = false },
    death = { row = 3, frames = 4, speed = 0.15, loop = false },
  }
  local eyeBatPaths = {
    'src/sprites/enemy/Eyes/02EyeBat.png',
    'sprites/enemy/Eyes/02EyeBat.png',
    'src/sprites/enemy/Eyes/02Eye Bat.png',
    'sprites/enemy/Eyes/02Eye Bat.png',
  }
  loadUnitSprite('눈알박쥐 (Eye Bat)', eyeBatPaths, 32, 32, eyeBatAnimations)
  loadUnitSprite('눈알박쥐', eyeBatPaths, 32, 32, eyeBatAnimations)
  loadUnitSprite('Eye Bat', eyeBatPaths, 32, 32, eyeBatAnimations)

  -- Enemy: 감시자 (Observer) — src/sprites/enemy/Eyes/03Observer.png (32x32)
  -- Rows mapping per spec:
  -- 1: idle (4), 2: walk (4), 3: jump (8), 4: attack (5), 5: hit (2), 6: death (4)
  local observerAnimations = {
    idle   = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk   = { row = 2, frames = 4, speed = 0.10, loop = true },
    jump   = { row = 3, frames = 8, speed = 0.12, loop = false },
    attack = { row = 4, frames = 5, speed = 0.10, loop = false },
    hit    = { row = 5, frames = 2, speed = 0.12, loop = false },
    death  = { row = 6, frames = 4, speed = 0.15, loop = false },
  }
  local observerPaths = {
    'src/sprites/enemy/Eyes/03Observer.png',
    'sprites/enemy/Eyes/03Observer.png',
    'src/sprites/enemy/Eyes/03 Observer.png',
    'sprites/enemy/Eyes/03 Observer.png',
  }
  loadUnitSprite('감시자 (Observer)', observerPaths, 32, 32, observerAnimations)
  loadUnitSprite('감시자', observerPaths, 32, 32, observerAnimations)
  loadUnitSprite('Observer', observerPaths, 32, 32, observerAnimations)

  -- Enemy: 응시자 (Gazer) — src/sprites/enemy/Eyes/04Gazer.png (32x32)
  -- Rows mapping per spec:
  -- 1: idle (4), 2: walk (4), 3: attack3 (8), 4: attack (5), 5: hit (2), 6: death (5)
  local gazerAnimations = {
    idle    = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk    = { row = 2, frames = 4, speed = 0.10, loop = true },
    attack3 = { row = 3, frames = 8, speed = 0.08, loop = false },
    attack  = { row = 4, frames = 5, speed = 0.10, loop = false },
    hit     = { row = 5, frames = 2, speed = 0.12, loop = false },
    death   = { row = 6, frames = 5, speed = 0.15, loop = false },
  }
  local gazerPaths = {
    'src/sprites/enemy/Eyes/04Gazer.png',
    'sprites/enemy/Eyes/04Gazer.png',
    'src/sprites/enemy/Eyes/04 Gazer.png',
    'sprites/enemy/Eyes/04 Gazer.png',
  }
  loadUnitSprite('응시자 (Gazer)', gazerPaths, 32, 32, gazerAnimations)
  loadUnitSprite('응시자', gazerPaths, 32, 32, gazerAnimations)
  loadUnitSprite('Gazer', gazerPaths, 32, 32, gazerAnimations)

  -- Enemy: 독침박쥐 (Stinger Bat) — src/sprites/enemy/Eyes/05StingerBat.png (32x32)
  -- Rows mapping per spec:
  -- 1: idle (4), 2: attack (7), 3: hit (3), 4: death (4)
  local stingerBatAnimations = {
    idle   = { row = 1, frames = 4, speed = 0.15, loop = true },
    attack = { row = 2, frames = 7, speed = 0.08, loop = false },
    hit    = { row = 3, frames = 3, speed = 0.12, loop = false },
    death  = { row = 4, frames = 4, speed = 0.15, loop = false },
  }
  local stingerBatPaths = {
    'src/sprites/enemy/Eyes/05StingerBat.png',
    'sprites/enemy/Eyes/05StingerBat.png',
    'src/sprites/enemy/Eyes/05 Stinger Bat.png',
    'sprites/enemy/Eyes/05 Stinger Bat.png',
  }
  loadUnitSprite('독침박쥐 (Stinger Bat)', stingerBatPaths, 32, 32, stingerBatAnimations)
  loadUnitSprite('독침박쥐', stingerBatPaths, 32, 32, stingerBatAnimations)
  loadUnitSprite('Stinger Bat', stingerBatPaths, 32, 32, stingerBatAnimations)

  -- Enemy: 기만자 (Deceiver) form 1 — src/sprites/enemy/Eyes/06Deceiver.png (32x32)
  -- Rows mapping per spec:
  -- 1: idle (4), 2: walk (4), 3: attack (8), 4: hit (2), 5: death (4), 6: change (3)
  local deceiverAnimations = {
    idle   = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk   = { row = 2, frames = 4, speed = 0.10, loop = true },
    attack = { row = 3, frames = 8, speed = 0.08, loop = false },
    hit    = { row = 4, frames = 2, speed = 0.12, loop = false },
    death  = { row = 5, frames = 4, speed = 0.15, loop = false },
    change = { row = 6, frames = 3, speed = 0.12, loop = false },
  }
  local deceiverPaths = {
    'src/sprites/enemy/Eyes/06Deceiver.png',
    'sprites/enemy/Eyes/06Deceiver.png',
    'src/sprites/enemy/Eyes/06 Deceiver.png',
    'sprites/enemy/Eyes/06 Deceiver.png',
  }
  loadUnitSprite('기만자 (Deceiver)', deceiverPaths, 32, 32, deceiverAnimations)
  loadUnitSprite('기만자', deceiverPaths, 32, 32, deceiverAnimations)
  loadUnitSprite('Deceiver', deceiverPaths, 32, 32, deceiverAnimations)

  -- Enemy: 기만자 (Deceiver) form 2 — src/sprites/enemy/Eyes/06Deceiver02.png (32x32)
  -- Rows mapping per spec:
  -- 1: idle (4), 2: walk (4), 3: attack (6), 4: attack2 (9), 5: hit (2), 6: death (4), 7: change (6)
  local deceiverForm2Animations = {
    idle    = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk    = { row = 2, frames = 4, speed = 0.10, loop = true },
    attack  = { row = 3, frames = 6, speed = 0.08, loop = false },
    attack2 = { row = 4, frames = 9, speed = 0.08, loop = false },
    hit     = { row = 5, frames = 2, speed = 0.12, loop = false },
    death   = { row = 6, frames = 4, speed = 0.15, loop = false },
    change  = { row = 7, frames = 6, speed = 0.12, loop = false },
  }
  local deceiverForm2Paths = {
    'src/sprites/enemy/Eyes/06Deceiver02.png',
    'sprites/enemy/Eyes/06Deceiver02.png',
    'src/sprites/enemy/Eyes/06 Deceiver02.png',
    'sprites/enemy/Eyes/06 Deceiver02.png',
  }
  loadUnitSprite('DeceiverForm2', deceiverForm2Paths, 32, 32, deceiverForm2Animations)
  loadUnitSprite('기만자 폼2', deceiverForm2Paths, 32, 32, deceiverForm2Animations)
  loadUnitSprite('기만자 (Deceiver) 폼2', deceiverForm2Paths, 32, 32, deceiverForm2Animations)
  loadUnitSprite('Deceiver Form2', deceiverForm2Paths, 32, 32, deceiverForm2Animations)

  -- Enemy: 동굴괴수 (Cave Brute) — src/sprites/enemy/Eyes/08CaveBrute.png (32x32)
  -- Rows mapping per spec:
  -- 1: idle (4), 2: walk (6), 3: jump (3), 4: attack (6), 5: hit (2), 6: death (10)
  local caveBruteAnimations = {
    idle   = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk   = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump   = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack = { row = 4, frames = 6, speed = 0.08, loop = false },
    hit    = { row = 5, frames = 2, speed = 0.12, loop = false },
    death  = { row = 6, frames = 10, speed = 0.10, loop = false },
  }
  local caveBrutePaths = {
    'src/sprites/enemy/Eyes/08CaveBrute.png',
    'sprites/enemy/Eyes/08CaveBrute.png',
    'src/sprites/enemy/Eyes/08 CaveBrute.png',
    'sprites/enemy/Eyes/08 CaveBrute.png',
    'src/sprites/enemy/Eyes/08 Cave Brute.png',
    'sprites/enemy/Eyes/08 Cave Brute.png',
  }
  loadUnitSprite('동굴괴수 (Cave Brute)', caveBrutePaths, 32, 32, caveBruteAnimations)
  loadUnitSprite('동굴괴수', caveBrutePaths, 32, 32, caveBruteAnimations)
  loadUnitSprite('Cave Brute', caveBrutePaths, 32, 32, caveBruteAnimations)

  -- Enemy Boss: 백안왕 (Beholder) — src/sprites/enemy/Eyes/boss/01Beholder.png (48x48)
  -- Rows mapping per spec:
  -- 1: idle (6), 2: bite (5), 3: attack (5), 4: attack2 (5), 5: hit (2), 6: hit2 (6), 7: face (1)
  local beholderAnimations = {
    idle   = { row = 1, frames = 6, speed = 0.12, loop = true },
    walk   = { row = 1, frames = 6, speed = 0.15, loop = true },
    bite   = { row = 2, frames = 5, speed = 0.08, loop = false },
    attack = { row = 3, frames = 5, speed = 0.08, loop = false },
    attack2 = { row = 4, frames = 5, speed = 0.08, loop = false },
    hit    = { row = 5, frames = 2, speed = 0.12, loop = false },
    death   = { row = 6, frames = 6, speed = 0.10, loop = false },
    face   = { row = 7, frames = 1, speed = 0.15, loop = true },
  }
  local beholderPaths = {
    'src/sprites/enemy/Eyes/boss/01Beholder.png',
    'sprites/enemy/Eyes/boss/01Beholder.png',
  }
  loadUnitSprite('백안왕 (Beholder)', beholderPaths, 48, 48, beholderAnimations)
  loadUnitSprite('백안왕', beholderPaths, 48, 48, beholderAnimations)
  loadUnitSprite('Beholder', beholderPaths, 48, 48, beholderAnimations)

  -- Enemy: MiniGoblin (per-row animations; frame 32x32)
  -- Rows mapping per spec:
  -- 1: idle (4), 2: walk (6), 3: jump (3), 4: attack (6), 5: hit (2), 6: death (4)
  local miniGoblinAnimations = {
    idle   = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk   = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump   = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack = { row = 4, frames = 4, speed = 0.08, loop = false },
    hit    = { row = 5, frames = 2, speed = 0.12, loop = false },
    death  = { row = 6, frames = 4, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    'MiniGoblin',
    {
      'sprites/enemy/Orcs/MiniGoblin.png',
      'src/sprites/enemy/Orcs/MiniGoblin.png',
    },
    32, 32,
    miniGoblinAnimations
  )

  -- Enemy: MiniGoblinThief (per-row animations; frame 32x32)
  -- Rows mapping per spec:
  -- 1: idle (4), 2: walk (6), 3: jump (3), 4: attack (4), 5: attack2 (4), 6: hit (2), 7: death (4)
  local miniGoblinThiefAnimations = {
    idle    = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk    = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump    = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack  = { row = 4, frames = 4, speed = 0.10, loop = false },
    attack2 = { row = 5, frames = 4, speed = 0.10, loop = false },
    hit     = { row = 6, frames = 2, speed = 0.12, loop = false },
    death   = { row = 7, frames = 4, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    'MiniGoblinThief',
    {
      'sprites/enemy/Orcs/MiniGoblinThief.png',
      'src/sprites/enemy/Orcs/MiniGoblinThief.png',
    },
    32, 32,
    miniGoblinThiefAnimations
  )

  -- Enemy: MiniOrc (per-row animations; frame 32x32)
  -- Rows mapping per spec:
  -- 1: idle (4), 2: walk (6), 3: jump (3), 4: attack (5), 6: hit (2), 7: death (6)
  local miniOrcAnimations = {
    idle   = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk   = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump   = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack = { row = 4, frames = 5, speed = 0.10, loop = false },
    hit    = { row = 5, frames = 2, speed = 0.12, loop = false },
    death  = { row = 6, frames = 6, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    'MiniOrc',
    {
      'sprites/enemy/Orcs/MiniOrc.png',
      'src/sprites/enemy/Orcs/MiniOrc.png',
    },
    32, 32,
    miniOrcAnimations
  )

  -- Enemy: Charge Orc (돌격 오크)
  -- Source sheet: MiniOrcWarrior.png under enemy/Orcs/
  -- Frame size: 32x32. Rows mapping per spec:
  -- 1 idle(4), 2 walk(6), 3 jump(3), 4 attack(5), 5 shield(5), 6 hit(2), 7 death(6)
  local chargeOrcAnimations = {
    idle   = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk   = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump   = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack = { row = 4, frames = 5, speed = 0.10, loop = false },
    shield = { row = 5, frames = 5, speed = 0.10, loop = false },
    hit    = { row = 6, frames = 2, speed = 0.12, loop = false },
    death  = { row = 7, frames = 6, speed = 0.15, loop = false },
  }
  -- English key
  loadUnitSprite(
    'Charge Orc',
    {
      'src/sprites/enemy/Orcs/MiniOrcWarrior.png',
      'sprites/enemy/Orcs/MiniOrcWarrior.png',
    },
    32, 32,
    chargeOrcAnimations
  )
  -- Korean alias key
  loadUnitSprite(
    '돌격 오크',
    {
      'src/sprites/enemy/Orcs/MiniOrcWarrior.png',
      'sprites/enemy/Orcs/MiniOrcWarrior.png',
    },
    32, 32,
    chargeOrcAnimations
  )

  -- Enemy: Orc Axe Raider (오크 습격자)
  -- Original sheet filename: MiniOrcAxeThrower.png (32x32 frames)
  -- ASSUMED row mapping (subject to adjustment once exact frame counts are confirmed):
  -- 1: idle(4), 2: walk(6), 3: jump(3), 4: attack(6), 5: attack2(6), 6: hit(2), 7: death(6)
  -- Loader will clamp frames if counts differ and warn for any out-of-range rows.
  local orcAxeRaiderAnimations = {
    idle    = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk    = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump    = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack  = { row = 4, frames = 6, speed = 0.10, loop = false },
    attack2 = { row = 5, frames = 6, speed = 0.10, loop = false },
    hit     = { row = 6, frames = 2, speed = 0.12, loop = false },
    death   = { row = 7, frames = 6, speed = 0.15, loop = false },
  }
  -- Primary key: English name 'Orc Axe Raider'
  loadUnitSprite(
    'Orc Axe Raider',
    {
      'sprites/enemy/Orcs/MiniOrcAxeThrower.png',
      'src/sprites/enemy/Orcs/MiniOrcAxeThrower.png',
    },
    32, 32,
    orcAxeRaiderAnimations
  )
  -- Korean alias for display / lookup: '오크 습격자'
  loadUnitSprite(
    '오크 습격자',
    {
      'sprites/enemy/Orcs/MiniOrcAxeThrower.png',
      'src/sprites/enemy/Orcs/MiniOrcAxeThrower.png',
    },
    32, 32,
    orcAxeRaiderAnimations
  )

  -- Enemy: Orc Veteran (정예 오크)
  -- Source sheet: MiniOrcVeteran.png under enemy/Orcs/
  -- Frame size: 32x32. Rows mapping per spec:
  -- 1: idle(4), 2: walk(6), 3: jump(3), 4: attack(5), 5: hit(2), 6: death(4)
  local orcVeteranAnimations = {
    idle   = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk   = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump   = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack = { row = 4, frames = 5, speed = 0.10, loop = false },
    hit    = { row = 5, frames = 2, speed = 0.12, loop = false },
    death  = { row = 6, frames = 4, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    'Orc Veteran',
    {
      'sprites/enemy/Orcs/MiniOrcVeteran.png',
      'src/sprites/enemy/Orcs/MiniOrcVeteran.png',
    },
    32, 32,
    orcVeteranAnimations
  )
  loadUnitSprite(
    '정예 오크',
    {
      'sprites/enemy/Orcs/MiniOrcVeteran.png',
      'src/sprites/enemy/Orcs/MiniOrcVeteran.png',
    },
    32, 32,
    orcVeteranAnimations
  )
  loadUnitSprite(
    '(정예 오크) Orc Veteran',
    {
      'sprites/enemy/Orcs/MiniOrcVeteran.png',
      'src/sprites/enemy/Orcs/MiniOrcVeteran.png',
    },
    32, 32,
    orcVeteranAnimations
  )

  -- Enemy Boss: Grimwolf Orc (그림울프 오크)
  -- Source sheet: MiniOrcShaman.png located under enemy/Orcs/boss/
  -- Frame size: 32x32, mixed per-row frame counts (non-uniform).
  -- Provided spec (rows listed in order):
  -- 1 idle(4), 2 walk(6), 3 jump(3), 4 attack(7), 5 attack2(7), 6 attack3(6), 7 hit(2), 8 death(6)
  -- NOTE: User-supplied Y offsets had gaps; we treat rows as contiguous 1..11; each animation below references its row with its specific frame count.
  local grimwolfOrcAnimations = {
    idle    = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk    = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump    = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack  = { row = 4, frames = 7, speed = 0.08, loop = false },
    attack2 = { row = 5, frames = 7, speed = 0.08, loop = false },
    attack3 = { row = 6, frames = 6, speed = 0.08, loop = false },
    hit     = { row = 7, frames = 2, speed = 0.12, loop = false },
    death   = { row = 8, frames = 6, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    'Grimwolf Orc',
    {
      'src/sprites/enemy/Orcs/boss/MiniOrcShaman.png',
      'sprites/enemy/Orcs/boss/MiniOrcShaman.png',
    },
    32, 32,
    grimwolfOrcAnimations
  )
  -- Optional Korean alias for lookups using localized name
  loadUnitSprite(
    '그림울프 오크',
    {
      'src/sprites/enemy/Orcs/boss/MiniOrcShaman.png',
      'sprites/enemy/Orcs/boss/MiniOrcShaman.png',
    },
    32, 32,
    grimwolfOrcAnimations
  )

  -- Enemy Boss: Wolf (늑대)
  -- Source sheet: Wolf.png located under enemy/Orcs/boss/
  -- Frame size: 32x32, mixed per-row frame counts (non-uniform).
  -- Row mapping per spec:
  -- 1 idle(4), 2 walk(6), 3 jump(4), 4 attack(5), 5 attack2(5), 6 attack3(7), 7 hit(2), 8 death(4)
  local wolfAnimations = {
    idle    = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk    = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump    = { row = 3, frames = 4, speed = 0.12, loop = false },
    attack  = { row = 4, frames = 5, speed = 0.08, loop = false },
    attack2 = { row = 5, frames = 5, speed = 0.08, loop = false },
    attack3 = { row = 6, frames = 7, speed = 0.08, loop = false },
    hit     = { row = 7, frames = 2, speed = 0.12, loop = false },
    death   = { row = 8, frames = 4, speed = 0.15, loop = false },
  }
  -- Primary key used in code: 'Wolf'
  loadUnitSprite(
    'Wolf',
    {
      'src/sprites/enemy/Orcs/boss/Wolf.png',
      'sprites/enemy/Orcs/boss/Wolf.png',
    },
    32, 32,
    wolfAnimations
  )
  -- Korean display/lookup alias
  loadUnitSprite(
    '늑대',
    {
      'src/sprites/enemy/Orcs/boss/Wolf.png',
      'sprites/enemy/Orcs/boss/Wolf.png',
    },
    32, 32,
    wolfAnimations
  )

  -- Enemy: Warg Orc (워그 오크)
  -- Source sheet: MiniWargRider.png located under enemy/Orcs/
  -- Frame size: 32x32. Rows per spec:
  -- 1 idle(4), 2 walk(6), 3 jump(4), 4 attack(6), 5 hit(2), 6 death(5)
  local wargOrcAnimations = {
    idle   = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk   = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump   = { row = 3, frames = 4, speed = 0.12, loop = false },
    attack = { row = 4, frames = 6, speed = 0.08, loop = false },
    hit    = { row = 5, frames = 2, speed = 0.12, loop = false },
    death  = { row = 6, frames = 5, speed = 0.15, loop = false },
  }
  -- English key
  loadUnitSprite(
    'Warg Orc',
    {
      'src/sprites/enemy/Orcs/MiniWargRider.png',
      'sprites/enemy/Orcs/MiniWargRider.png',
      'src/sprites/enemy/Orcs/MiniWargRider.PNG',
      'sprites/enemy/Orcs/MiniWargRider.PNG',
    },
    32, 32,
    wargOrcAnimations
  )
  -- Korean alias key
  loadUnitSprite(
    '워그 오크',
    {
      'src/sprites/enemy/Orcs/MiniWargRider.png',
      'sprites/enemy/Orcs/MiniWargRider.png',
      'src/sprites/enemy/Orcs/MiniWargRider.PNG',
      'sprites/enemy/Orcs/MiniWargRider.PNG',
    },
    32, 32,
    wargOrcAnimations
  )

  -- Enemy: Orc Berserker (오크 광전사)
  -- Source sheet: MiniOrcBerserker.png under enemy/Orcs/
  -- Frame size: 32x32. Rows mapping per spec:
  -- 1 idle(4), 2 walk(6), 3 jump(4), 4 attack(6), 5 attack2(6), 6 attack3(6), 7 attack4(4), 8 hit(2), 9 death(4)
  local orcBerserkerAnimations = {
    idle    = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk    = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump    = { row = 3, frames = 4, speed = 0.12, loop = false },
    attack  = { row = 4, frames = 6, speed = 0.08, loop = false },
    attack2 = { row = 5, frames = 6, speed = 0.08, loop = false },
    attack3 = { row = 6, frames = 6, speed = 0.08, loop = false },
    attack4 = { row = 7, frames = 4, speed = 0.08, loop = false },
    hit     = { row = 8, frames = 2, speed = 0.12, loop = false },
    death   = { row = 9, frames = 4, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    'Orc Berserker',
    {
      'src/sprites/enemy/Orcs/MiniOrcBerserker.png',
      'sprites/enemy/Orcs/MiniOrcBerserker.png',
    },
    32, 32,
    orcBerserkerAnimations
  )
  loadUnitSprite(
    '오크 광전사',
    {
      'src/sprites/enemy/Orcs/MiniOrcBerserker.png',
      'sprites/enemy/Orcs/MiniOrcBerserker.png',
    },
    32, 32,
    orcBerserkerAnimations
  )

  -- Enemy Boss: Howl Orc (하울 오크)
  -- Source sheet: MiniOrcWerewolf.png located under enemy/Orcs/boss/
  -- Frame size: 40x40. 11 distinct rows (non-uniform frame counts):
  -- 1 idle(4), 2 shout(4), 3 walk(6), 4 jump(3), 5 attack(6), 6 attack2(6), 7 attack3(9), 8 attack4(12), 9 bite(4), 10 hit(2), 11 death(5)
  -- Row indices are treated as contiguous 1..11; each animation below references its row with its specific frame count.
  local howlOrcAnimations = {
    idle    = { row = 1, frames = 4, speed = 0.15, loop = true },
    shout   = { row = 2, frames = 4, speed = 0.10, loop = false },
    walk    = { row = 3, frames = 6, speed = 0.10, loop = true },
    jump    = { row = 4, frames = 3, speed = 0.12, loop = false },
    attack  = { row = 5, frames = 6, speed = 0.08, loop = false },
    attack2 = { row = 6, frames = 6, speed = 0.08, loop = false },
    attack3 = { row = 7, frames = 9, speed = 0.07, loop = false },
    attack4 = { row = 8, frames = 12, speed = 0.06, loop = false },
    bite    = { row = 9, frames = 4, speed = 0.08, loop = false },
    hit     = { row = 10, frames = 2, speed = 0.12, loop = false },
    death   = { row = 11, frames = 5, speed = 0.15, loop = false },
  }
  -- English key
  loadUnitSprite(
    'Howl Orc',
    {
      'src/sprites/enemy/Orcs/boss/MiniOrcWerewolf.png',
      'sprites/enemy/Orcs/boss/MiniOrcWerewolf.png',
      'src/sprites/enemy/Orcs/boss/MiniOrcWerewolf.PNG',
      'sprites/enemy/Orcs/boss/MiniOrcWerewolf.PNG',
    },
    40, 40,
    howlOrcAnimations
  )
  -- Korean alias key (하울 오크 (Howl Orc))
  loadUnitSprite(
    '하울 오크',
    {
      'src/sprites/enemy/Orcs/boss/MiniOrcWerewolf.png',
      'sprites/enemy/Orcs/boss/MiniOrcWerewolf.png',
      'src/sprites/enemy/Orcs/boss/MiniOrcWerewolf.PNG',
      'sprites/enemy/Orcs/boss/MiniOrcWerewolf.PNG',
    },
    40, 40,
    howlOrcAnimations
  )

  -- Enemy Boss: Orc Arch Shaman (오크 대주술사)
  -- Source sheet: MiniOrcPriest.png located under enemy/Orcs/boss/
  -- Frame size: 32x32. Rows/frames:
  -- 1 idle(4), 2 walk(6), 3 jump(3), 4 attack(9), 5 attack4(6),
  -- 6 attack2(9), 7 shout(3), 8 attack3(8), 9 attack5(8), 10 hit(2), 11 death(7)
  local orcArchShamanAnimations = {
    idle    = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk    = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump    = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack  = { row = 4, frames = 9, speed = 0.08, loop = false },
    attack4 = { row = 5, frames = 6, speed = 0.08, loop = false },
    attack2 = { row = 6, frames = 9, speed = 0.08, loop = false },
    shout   = { row = 7, frames = 3, speed = 0.10, loop = false },
    attack3 = { row = 8, frames = 8, speed = 0.08, loop = false },
    attack5 = { row = 9, frames = 8, speed = 0.08, loop = false },
    hit     = { row = 10, frames = 2, speed = 0.12, loop = false },
    death   = { row = 11, frames = 7, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    'Orc Arch Shaman',
    {
      'src/sprites/enemy/Orcs/boss/MiniOrcPriest.png',
      'sprites/enemy/Orcs/boss/MiniOrcPriest.png',
    },
    32, 32,
    orcArchShamanAnimations
  )
  loadUnitSprite(
    '오크 대주술사',
    {
      'src/sprites/enemy/Orcs/boss/MiniOrcPriest.png',
      'sprites/enemy/Orcs/boss/MiniOrcPriest.png',
    },
    32, 32,
    orcArchShamanAnimations
  )
  loadUnitSprite(
    '오크 대주술사 (Orc Arch Shaman)',
    {
      'src/sprites/enemy/Orcs/boss/MiniOrcPriest.png',
      'sprites/enemy/Orcs/boss/MiniOrcPriest.png',
    },
    32, 32,
    orcArchShamanAnimations
  )

  -- Enemy: Orc War Chief (오크 족장)
  -- Source sheet: MiniOrcWarChief.png located under enemy/Orcs/
  -- Frame size: 32x32. 8 rows total:
  -- 1 idle(4), 2 walk(6), 3 jump(3), 4 attack(5), 5 attack2(5), 6 attack3(5), 7 hit(2), 8 death(6)
  local orcWarChiefAnimations = {
    idle    = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk    = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump    = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack  = { row = 4, frames = 5, speed = 0.08, loop = false },
    attack2 = { row = 5, frames = 5, speed = 0.08, loop = false },
    attack3 = { row = 6, frames = 5, speed = 0.08, loop = false },
    hit     = { row = 7, frames = 2, speed = 0.12, loop = false },
    death   = { row = 8, frames = 6, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    'Orc_War_Chief',
    {
      'src/sprites/enemy/Orcs/MiniOrcWarChief.png',
      'sprites/enemy/Orcs/MiniOrcWarChief.png',
      'src/sprites/enemy/Orcs/MiniOrcWarChief.PNG',
      'sprites/enemy/Orcs/MiniOrcWarChief.PNG',
    },
    32, 32,
    orcWarChiefAnimations
  )
  loadUnitSprite(
    '오크 족장',
    {
      'src/sprites/enemy/Orcs/MiniOrcWarChief.png',
      'sprites/enemy/Orcs/MiniOrcWarChief.png',
      'src/sprites/enemy/Orcs/MiniOrcWarChief.PNG',
      'sprites/enemy/Orcs/MiniOrcWarChief.PNG',
    },
    32, 32,
    orcWarChiefAnimations
  )
  loadUnitSprite(
    'Orc War Chief',
    {
      'src/sprites/enemy/Orcs/MiniOrcWarChief.png',
      'sprites/enemy/Orcs/MiniOrcWarChief.png',
      'src/sprites/enemy/Orcs/MiniOrcWarChief.PNG',
      'sprites/enemy/Orcs/MiniOrcWarChief.PNG',
    },
    32, 32,
    orcWarChiefAnimations
  )

  -- Enemy: Goblin Rider (고블린 라이더)
  -- Source sheet: MiniWolfRider.png located under enemy/Orcs/
  -- Frame size: 32x32. Contiguous 6-row layout:
  --   1: idle (4 frames)
  --   2: walk (6 frames)
  --   3: jump (4 frames)
  --   4: attack (6 frames)
  --   5: hit (2 frames)
  --   6: death (4 frames)
  local goblinRiderAnimations = {
    idle   = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk   = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump   = { row = 3, frames = 4, speed = 0.12, loop = false },
    attack = { row = 4, frames = 6, speed = 0.08, loop = false },
    hit    = { row = 5, frames = 2, speed = 0.12, loop = false },
    death  = { row = 6, frames = 4, speed = 0.15, loop = false },
  }
  -- English key
  loadUnitSprite(
    'Goblin Rider',
    {
      'src/sprites/enemy/Orcs/MiniWolfRider.png',
      'sprites/enemy/Orcs/MiniWolfRider.png',
      'src/sprites/enemy/Orcs/MiniWolfRider.PNG',
      'sprites/enemy/Orcs/MiniWolfRider.PNG',
    },
    32, 32,
    goblinRiderAnimations
  )
  -- Korean alias key (띄어쓰기 적용)
  loadUnitSprite(
    '고블린 라이더',
    {
      'src/sprites/enemy/Orcs/MiniWolfRider.png',
      'sprites/enemy/Orcs/MiniWolfRider.png',
      'src/sprites/enemy/Orcs/MiniWolfRider.PNG',
      'sprites/enemy/Orcs/MiniWolfRider.PNG',
    },
    32, 32,
    goblinRiderAnimations
  )
  -- Item compact-row fallback alias (if older code expects simple row indexing)
  -- Provides an alternate key with contiguous row assumptions to minimize renderer placeholder risk.
  local goblinRiderCompactAnimations = {
    idle   = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk   = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump   = { row = 3, frames = 4, speed = 0.12, loop = false },
    attack = { row = 4, frames = 6, speed = 0.08, loop = false },
    hit    = { row = 5, frames = 2, speed = 0.12, loop = false },
    death  = { row = 6, frames = 4, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    'MiniWolfRider',
    {
      'src/sprites/enemy/Orcs/MiniWolfRider.png',
      'sprites/enemy/Orcs/MiniWolfRider.png',
      'src/sprites/enemy/Orcs/MiniWolfRider.PNG',
      'sprites/enemy/Orcs/MiniWolfRider.PNG',
    },
    32, 32,
    goblinRiderCompactAnimations
  )

  -- Battlefield backgrounds
  M.backgrounds = M.backgrounds or {}
  local function loadBackgroundFolder(key, folder)
    local layers = {}
    local tried = {}
    for i = 0, 4 do
      local rel = string.format('%s/%d.png', folder, i)
      local candidates = {
        rel,
        rel:gsub('^src/', ''),
        ('src/' .. rel),
      }
      local img, used = tryLoad(candidates)
      if img then
        img:setFilter('nearest', 'nearest')
        layers[i] = { image = img, used = used }
      else
        table.insert(tried, candidates[1])
      end
    end
    M.backgrounds[key] = { layers = layers }
  end
  loadBackgroundFolder('battlefield1', 'src/sprites/background/battlefield1')
  loadBackgroundFolder('battlefield2', 'src/sprites/background/battlefield2')
  
  -- Load EarthQuake Animation frames
  M.backgrounds.earthquake = {}
  for i = 1, 7 do
    local path = string.format('src/sprites/background/battlefield1/earthquake%d.png', i)
    local img, used = tryLoad({path, path:gsub('^src/', '')})
    if img then
      img:setFilter('nearest', 'nearest')
      M.backgrounds.earthquake[i] = img
    end
  end

  -- Extra fractional layer (moon) 2.5.png not handled by integer loop; load explicitly
  do
    local folder = 'src/sprites/background/battlefield1'
    local rel = folder .. '/2.5.png'
    local candidates = {
      rel,
      rel:gsub('^src/', ''),
      ('src/' .. rel),
    }
    local img, used = tryLoad(candidates)
    if img then
      img:setFilter('nearest', 'nearest')
      if M.backgrounds['battlefield1'] then
        M.backgrounds['battlefield1'].moon = { image = img, used = used }
      end
    end
  end

  -- UI images / overlays
  M.ui = M.ui or {}
  do
    local candidates = {
      'src/sprites/icons/imprinticons/shortsicons/close.png',
      'sprites/icons/imprinticons/shortsicons/close.png',
    }
    local img, used = tryLoad(candidates)
    if img then
      M.ui.timelessDeathIcon = img
      print(string.format("[assets] Loaded UI image timelessDeathIcon from %s", used))
    end
  end
  do
    local candidates = {
      'src/sprites/icons/relics icon/item icons/00 upgrade.png',
    }
    local img, used = tryLoad(candidates)
    if img then
      img:setFilter('nearest', 'nearest')
      M.ui.itemUpgradeIcon = img
      print(string.format('[assets] Loaded UI image itemUpgradeIcon from %s', used))
    end
  end
  do
    local candidates = {
      'src/sprites/background/mainbackground/battlefieldtitle.png',
      'sprites/background/mainbackground/battlefieldtitle.png',
    }
    local img, used = tryLoad(candidates)
    if img then
      img:setFilter('nearest', 'nearest')
      M.ui.battlefieldTitle = img
      print(string.format('[assets] Loaded UI image battlefieldTitle from %s (%dx%d)', used, img:getWidth(),
        img:getHeight()))
    else
      print('[assets] battlefieldTitle image not found (optional)')
    end
  end
  do
    -- Scroll intro animation spritesheet (23x28 per frame, horizontal strip)
    local candidates = {
      'src/sprites/background/mainbackground/scroll.png',
      'sprites/background/mainbackground/scroll.png',
    }
    local img, used = tryLoad(candidates)
    if img then
      img:setFilter('nearest', 'nearest')
      local fw, fh = 23, 28
      local totalW, totalH = img:getWidth(), img:getHeight()
      local frameCount = math.max(1, math.floor(totalW / fw))
      local quads = {}
      for i = 0, frameCount - 1 do
        quads[i + 1] = love.graphics.newQuad(i * fw, 0, fw, fh, totalW, totalH)
      end
      M.ui.scrollIntroAnim = { image = img, frameW = fw, frameH = fh, frameCount = frameCount, quads = quads }
      print(string.format('[assets] Loaded scroll intro anim from %s (%d frames, %dx%d each)', used, frameCount, fw, fh))
    else
      print('[assets] scroll intro anim image not found (optional)')
    end
  end
  do
    -- Core scroll SHADOW overlay (full-screen), authored at game screen size
    local candidates = {
      'src/sprites/background/mainbackground/corescrollshadow.png',
      'sprites/background/mainbackground/corescrollshadow.png',
    }
    local img, used = tryLoad(candidates)
    if img then
      img:setFilter('nearest', 'nearest')
      M.ui.coreScrollShadow = img
      print(string.format('[assets] Loaded UI image coreScrollShadow from %s (%dx%d)', used, img:getWidth(),
        img:getHeight()))
    else
      print('[assets] coreScrollShadow image not found (optional)')
    end
  end
  do
    -- Core scroll overlay (full-screen), authored at game screen size
    local candidates = {
      'src/sprites/background/mainbackground/corescroll.png',
      'sprites/background/mainbackground/corescroll.png',
    }
    local img, used = tryLoad(candidates)
    if img then
      img:setFilter('nearest', 'nearest')
      M.ui.coreScroll = img
      -- Also load ImageData for precise alpha hit-testing on hover
      local ok, idata = pcall(love.image.newImageData, used)
      if ok and idata then M.ui.coreScrollData = idata end
      print(string.format('[assets] Loaded UI image coreScroll from %s (%dx%d)', used, img:getWidth(), img:getHeight()))
    else
      print('[assets] coreScroll image not found (optional)')
    end
  end
  do
    -- Core scroll MESSAGE overlay (full-screen), authored at game screen size
    local candidates = {
      'src/sprites/background/mainbackground/corescrollmessage.png',
      'sprites/background/mainbackground/corescrollmessage.png',
    }
    local img, used = tryLoad(candidates)
    if img then
      img:setFilter('nearest', 'nearest')
      M.ui.coreScrollMessage = img
      print(string.format('[assets] Loaded UI image coreScrollMessage from %s (%dx%d)', used, img:getWidth(),
        img:getHeight()))
    else
      print('[assets] coreScrollMessage image not found (optional)')
    end
  end
  do
    -- Information rope overlay (full-screen), authored at game screen size
    local candidates = {
      'src/sprites/background/mainbackground/informationrope.png',
      'sprites/background/mainbackground/informationrope.png',
    }
    local img, used = tryLoad(candidates)
    if img then
      img:setFilter('nearest', 'nearest')
      M.ui.informationRope = img
      print(string.format('[assets] Loaded UI image informationRope from %s (%dx%d)', used, img:getWidth(),
        img:getHeight()))
    else
      print('[assets] informationRope image not found (optional)')
    end
  end
  do
    -- Information HIT ORDER overlay (tier 1-2), authored at game screen size
    local candidates = {
      'src/sprites/background/mainbackground/informationhitorder.png',
      'sprites/background/mainbackground/informationhitorder.png',
    }
    local img, used = tryLoad(candidates)
    if img then
      img:setFilter('nearest', 'nearest')
      M.ui.informationHitOrder = img
      print(string.format('[assets] Loaded UI image informationHitOrder from %s (%dx%d)', used, img:getWidth(),
        img:getHeight()))
    else
      print('[assets] informationHitOrder image not found (optional)')
    end
  end
  do
    -- Originite Icon
    local candidates = {
      'src/sprites/icons/menu/originite.png',
      'sprites/icons/menu/originite.png',
    }
    local img, used = tryLoad(candidates)
    if img then
      img:setFilter('nearest', 'nearest')
      M.ui.originiteIcon = img
      print(string.format('[assets] Loaded UI image originiteIcon from %s (%dx%d)', used, img:getWidth(),
        img:getHeight()))
    else
      print('[assets] originiteIcon image not found (optional)')
    end
  end
  do
    local candidates = {
      'src/sprites/background/button/fastforward.png',
      'sprites/background/button/fastforward.png',
    }
    local img, used = tryLoad(candidates)
    if img then
      img:setFilter('nearest', 'nearest')
      M.ui.fastForwardButton = img
      local ok, idata = pcall(love.image.newImageData, used)
      if ok and idata then M.ui.fastForwardButtonData = idata end
      print(string.format('[assets] Loaded UI image fastForwardButton from %s (%dx%d)', used, img:getWidth(),
        img:getHeight()))
    else
      print('[assets] fastForwardButton image not found (optional)')
    end
  end
  do
    local candidates = {
      'src/sprites/background/button/fastforward2.png',
      'sprites/background/button/fastforward2.png',
    }
    local img, used = tryLoad(candidates)
    if img then
      img:setFilter('nearest', 'nearest')
      M.ui.fastForwardButtonActive = img
      print(string.format('[assets] Loaded UI image fastForwardButtonActive from %s (%dx%d)', used, img:getWidth(),
        img:getHeight()))
    else
      print('[assets] fastForwardButtonActive image not found (optional)')
    end
  end
  do
    local candidates = {
      'src/sprites/background/button/fastforwardpressed.png',
      'sprites/background/button/fastforwardpressed.png',
    }
    local img, used = tryLoad(candidates)
    if img then
      img:setFilter('nearest', 'nearest')
      M.ui.fastForwardButtonPressed = img
      print(string.format('[assets] Loaded UI image fastForwardButtonPressed from %s (%dx%d)', used, img:getWidth(),
        img:getHeight()))
    else
      print('[assets] fastForwardButtonPressed image not found (optional)')
    end
  end
  do
    local candidates = {
      'src/sprites/background/button/fastforward2pressed.png',
      'sprites/background/button/fastforward2pressed.png',
    }
    local img, used = tryLoad(candidates)
    if img then
      img:setFilter('nearest', 'nearest')
      M.ui.fastForwardButtonActivePressed = img
      print(string.format('[assets] Loaded UI image fastForwardButtonActivePressed from %s (%dx%d)', used,
        img:getWidth(), img:getHeight()))
    else
      print('[assets] fastForwardButtonActivePressed image not found (optional)')
    end
  end
  do
    -- Information sign overlay (full-screen), authored at game screen size
    local candidates = {
      'src/sprites/background/mainbackground/information.png',
      'sprites/background/mainbackground/information.png',
    }
    local img, used = tryLoad(candidates)
    if img then
      img:setFilter('nearest', 'nearest')
      M.ui.information = img
      print(string.format('[assets] Loaded UI image information from %s (%dx%d)', used, img:getWidth(), img:getHeight()))
    else
      print('[assets] information image not found (optional)')
    end
    -- Item information sign overlay (full-screen), authored at game screen size
    do
      local candidates = {
        'src/sprites/background/mainbackground/iteminformation.png',
        'sprites/background/mainbackground/iteminformation.png',
      }
      local img2, used2 = tryLoad(candidates)
      if img2 then
        img2:setFilter('nearest', 'nearest')
        M.ui.itemInformation = img2
        print(string.format('[assets] Loaded UI image itemInformation from %s (%dx%d)', used2, img2:getWidth(),
          img2:getHeight()))
      else
        print('[assets] itemInformation image not found (optional)')
      end
    end
    -- Shop rope overlay (full-screen), authored at game screen size
    do
      local candidates = {
        'src/sprites/background/mainbackground/shoprope.png',
        'sprites/background/mainbackground/shoprope.png',
      }
      local img, used = tryLoad(candidates)
      if img then
        img:setFilter('nearest', 'nearest')
        M.ui.shopRope = img
        print(string.format('[assets] Loaded UI image shopRope from %s (%dx%d)', used, img:getWidth(), img:getHeight()))
      else
        print('[assets] shopRope image not found (optional)')
      end
    end
    -- Shop title overlay (full-screen), authored at game screen size
    do
      local candidates = {
        'src/sprites/background/mainbackground/shoptitle.png',
        'sprites/background/mainbackground/shoptitle.png',
      }
      local img, used = tryLoad(candidates)
      if img then
        img:setFilter('nearest', 'nearest')
        M.ui.shopTitle = img
        print(string.format('[assets] Loaded UI image shopTitle from %s (%dx%d)', used, img:getWidth(), img:getHeight()))
      else
        print('[assets] shopTitle image not found (optional)')
      end
    end
    do
      -- Class selection title image (displayed during class selection modal)
      local candidates = {
        'src/sprites/background/mainbackground/classtitle.png',
        'sprites/background/mainbackground/classtitle.png',
      }
      local img, used = tryLoad(candidates)
      if img then
        img:setFilter('nearest', 'nearest')
        M.ui.classTitle = img
        -- Also keep ImageData to compute tight alpha bounds for text placement
        local okID, idata = pcall(love.image.newImageData, used)
        if okID and idata then
          M.ui.classTitleData = idata
          -- Compute bounding box of non-transparent pixels (alpha > 0.05)
          local iw, ih = idata:getDimensions()
          local minx, miny = iw, ih
          local maxx, maxy = -1, -1
          for y = 0, ih - 1 do
            for x = 0, iw - 1 do
              local _, _, _, a = idata:getPixel(x, y)
              if a and a > 0.05 then
                if x < minx then minx = x end
                if y < miny then miny = y end
                if x > maxx then maxx = x end
                if y > maxy then maxy = y end
              end
            end
          end
          if maxx >= minx and maxy >= miny then
            M.ui.classTitleBounds = {
              x = minx,
              y = miny,
              w = (maxx - minx + 1),
              h = (maxy - miny + 1),
              iw = iw,
              ih = ih,
              used = used
            }
          end
        end
        print(string.format('[assets] Loaded UI image classTitle from %s (%dx%d)', used, img:getWidth(), img:getHeight()))
      else
        print('[assets] classTitle image not found (optional)')
      end
    end
    do
      -- Class card skill frame image
      local candidates = {
        'src/sprites/background/mainbackground/skillframe.png',
        'sprites/background/mainbackground/skillframe.png',
      }
      local img, used = tryLoad(candidates)
      if img then
        img:setFilter('nearest', 'nearest')
        M.ui.classCardSkillFrame = img
        local okData, idata = pcall(love.image.newImageData, used)
        if okData and idata then
          local function nearRgb(r, g, b, rr, gg, bb)
            local eps = 0.5 / 255
            return math.abs(r - rr / 255) <= eps
              and math.abs(g - gg / 255) <= eps
              and math.abs(b - bb / 255) <= eps
          end
          idata:mapPixel(function(_, _, r, g, b, a)
            if nearRgb(r, g, b, 0x36, 0x17, 0x0C) then
              return 0x1F / 255, 0x24 / 255, 0x0A / 255, a
            end
            if nearRgb(r, g, b, 0x50, 0x50, 0x50) then
              return 0x5D / 255, 0x8E / 255, 0x2E / 255, a
            end
            return r, g, b, a
          end)
          local okAdvanced, advancedImg = pcall(love.graphics.newImage, idata)
          if okAdvanced and advancedImg then
            advancedImg:setFilter('nearest', 'nearest')
            M.ui.classCardSkillFrameAdvanced = advancedImg
          end
        end
        print(string.format('[assets] Loaded UI image classCardSkillFrame from %s (%dx%d)', used, img:getWidth(), img:getHeight()))
      else
        print('[assets] classCardSkillFrame image not found (optional)')
      end
    end
    do
      -- Class card skill frame shadow image
      local candidates = {
        'src/sprites/background/mainbackground/skillframeshadow.png',
        'sprites/background/mainbackground/skillframeshadow.png',
      }
      local img, used = tryLoad(candidates)
      if img then
        img:setFilter('nearest', 'nearest')
        M.ui.classCardSkillFrameShadow = img
        print(string.format('[assets] Loaded UI image classCardSkillFrameShadow from %s (%dx%d)', used, img:getWidth(), img:getHeight()))
      else
        print('[assets] classCardSkillFrameShadow image not found (optional)')
      end
    end
    do
      local candidates = {
        'src/sprites/background/mainbackground/expbar.png',
        'sprites/background/mainbackground/expbar.png',
      }
      local img, used = tryLoad(candidates)
      if img then
        img:setFilter('nearest', 'nearest')
        M.ui.expBar = img
        print(string.format('[assets] Loaded UI image expBar from %s (%dx%d)', used, img:getWidth(), img:getHeight()))
      else
        print('[assets] expBar image not found (optional)')
      end
    end
    -- Victory sprite
    do
      local candidates = {
        'src/sprites/background/mainbackground/victory.png',
        'sprites/background/mainbackground/victory.png',
      }
      local img, used = tryLoad(candidates)
      if img then
        img:setFilter('nearest', 'nearest')
        M.ui.victory = img
        print(string.format('[assets] Loaded UI image victory from %s (%dx%d)', used, img:getWidth(), img:getHeight()))
      else
        print('[assets] victory image not found')
      end
    end
    -- Defeat sprite
    do
      local candidates = {
        'src/sprites/background/mainbackground/defeat.png',
        'sprites/background/mainbackground/defeat.png',
      }
      local img, used = tryLoad(candidates)
      if img then
        img:setFilter('nearest', 'nearest')
        M.ui.defeat = img
        print(string.format('[assets] Loaded UI image defeat from %s (%dx%d)', used, img:getWidth(), img:getHeight()))
      else
        print('[assets] defeat image not found')
      end
    end
    -- Pause option window (menu) overlay assets
    do
      -- Message window for confirmations (e.g., restart prompt)
      do
        local candidatesMsg = {
          'src/sprites/background/menu/messagewindow.png',
          'sprites/background/menu/messagewindow.png',
        }
        local imgMsg, usedMsg = tryLoad(candidatesMsg)
        if imgMsg then
          imgMsg:setFilter('nearest', 'nearest')
          M.ui.messageWindow = imgMsg
          -- Optional: ImageData if we need alpha tests later
          local okMD, idataMD = pcall(love.image.newImageData, usedMsg)
          if okMD and idataMD then M.ui.messageWindowData = idataMD end
          print(string.format('[assets] Loaded UI image messageWindow from %s (%dx%d)', usedMsg, imgMsg:getWidth(),
            imgMsg:getHeight()))
        else
          print('[assets] messageWindow image not found (optional)')
        end
      end
      -- Rope image for option window (drawn first)
      local candidatesRope = {
        'src/sprites/background/menu/optionwindowrope.png',
        'sprites/background/menu/optionwindowrope.png',
      }
      local imgR, usedR = tryLoad(candidatesRope)
      if imgR then
        imgR:setFilter('nearest', 'nearest')
        M.ui.optionWindowRope = imgR
        print(string.format('[assets] Loaded UI image optionWindowRope from %s (%dx%d)', usedR, imgR:getWidth(),
          imgR:getHeight()))
      else
        print('[assets] optionWindowRope image not found (optional)')
      end
      -- Main option window board
      local candidatesWin = {
        'src/sprites/background/menu/optionwindow.png',
        'sprites/background/menu/optionwindow.png',
      }
      local imgW, usedW = tryLoad(candidatesWin)
      if imgW then
        imgW:setFilter('nearest', 'nearest')
        M.ui.optionWindow = imgW
        print(string.format('[assets] Loaded UI image optionWindow from %s (%dx%d)', usedW, imgW:getWidth(),
          imgW:getHeight()))
      else
        print('[assets] optionWindow image not found (optional)')
      end
      -- Optional: pause background sprite drawn above optionWindow
      do
        local candidatesPB = {
          'src/sprites/background/menu/pausebackground.png',
          'sprites/background/menu/pausebackground.png',
        }
        local imgPB, usedPB = tryLoad(candidatesPB)
        if imgPB then
          imgPB:setFilter('nearest', 'nearest')
          M.ui.pauseBackground = imgPB
          print(string.format('[assets] Loaded UI image pauseBackground from %s (%dx%d)', usedPB, imgPB:getWidth(),
            imgPB:getHeight()))
        else
          print('[assets] pauseBackground image not found (optional)')
        end
      end
      -- Optional pause background that sits above optionWindow
      do
        local candidatesPauseBg = {
          'src/sprites/background/menu/pausebackground.png',
          'sprites/background/menu/pausebackground.png',
        }
        local imgPB, usedPB = tryLoad(candidatesPauseBg)
        if imgPB then
          imgPB:setFilter('nearest', 'nearest')
          M.ui.pauseBackground = imgPB
          print(string.format('[assets] Loaded UI image pauseBackground from %s (%dx%d)', usedPB, imgPB:getWidth(),
            imgPB:getHeight()))
        else
          print('[assets] pauseBackground image not found (optional)')
        end
      end
      -- Optional playtime background drawn above optionWindow
      do
        local candidatesPTB = {
          'src/sprites/background/menu/playtimebackground.png',
          'sprites/background/menu/playtimebackground.png',
        }
        local imgPTB, usedPTB = tryLoad(candidatesPTB)
        if imgPTB then
          imgPTB:setFilter('nearest', 'nearest')
          M.ui.playtimeBackground = imgPTB
          print(string.format('[assets] Loaded UI image playtimeBackground from %s (%dx%d)', usedPTB, imgPTB:getWidth(),
            imgPTB:getHeight()))
        else
          print('[assets] playtimeBackground image not found (optional)')
        end
      end
      -- Optional settings-mode paper background drawn above optionWindow
      do
        local candidatesOPB = {
          'src/sprites/background/menu/optionpaperbackground.png',
          'sprites/background/menu/optionpaperbackground.png',
        }
        local imgOPB, usedOPB = tryLoad(candidatesOPB)
        if imgOPB then
          imgOPB:setFilter('nearest', 'nearest')
          M.ui.optionPaperBackground = imgOPB
          print(string.format('[assets] Loaded UI image optionPaperBackground from %s (%dx%d)', usedOPB,
            imgOPB:getWidth(), imgOPB:getHeight()))
        else
          print('[assets] optionPaperBackground image not found (optional)')
        end
      end
      -- Optional credits background drawn above optionWindow
      do
        local candidatesCRB = {
          'src/sprites/background/menu/credits.png',
          'sprites/background/menu/credits.png',
        }
        local imgCRB, usedCRB = tryLoad(candidatesCRB)
        if imgCRB then
          imgCRB:setFilter('nearest', 'nearest')
          M.ui.creditsBackground = imgCRB
          print(string.format('[assets] Loaded UI image creditsBackground from %s (%dx%d)', usedCRB, imgCRB:getWidth(),
            imgCRB:getHeight()))
        else
          print('[assets] creditsBackground image not found (optional)')
        end
      end
      -- Game Over screen background
      do
        local candidates = {
          'src/sprites/background/menu/gamendscreen.png',
          'sprites/background/menu/gamendscreen.png',
        }
        local img, used = tryLoad(candidates)
        if img then
          img:setFilter('nearest', 'nearest')
          M.ui.gameOverScreen = img
          print(string.format('[assets] Loaded UI image gameOverScreen from %s (%dx%d)', used, img:getWidth(), img:getHeight()))
        else
          print('[assets] gameOverScreen image not found (optional)')
        end
      end
      -- Defeat result screen background
      do
        local candidates = {
          'src/sprites/background/menu/gamendscreendefeat.png',
          'sprites/background/menu/gamendscreendefeat.png',
        }
        local img, used = tryLoad(candidates)
        if img then
          img:setFilter('nearest', 'nearest')
          M.ui.gameOverDefeatScreen = img
          print(string.format('[assets] Loaded UI image gameOverDefeatScreen from %s (%dx%d)', used, img:getWidth(),
            img:getHeight()))
        else
          print('[assets] gameOverDefeatScreen image not found (optional)')
        end
      end
      -- Optional top bar overlay for option window
      do
        local candidatesTop = {
          'src/sprites/background/menu/optionwindow_topbar.png',
          'sprites/background/menu/optionwindow_topbar.png',
        }
        local imgT, usedT = tryLoad(candidatesTop)
        if imgT then
          imgT:setFilter('nearest', 'nearest')
          M.ui.optionWindowTopbar = imgT
          print(string.format('[assets] Loaded UI image optionWindowTopbar from %s (%dx%d)', usedT, imgT:getWidth(),
            imgT:getHeight()))
        else
          print('[assets] optionWindowTopbar image not found (optional)')
        end
      end
      -- Optional logo for option window topbar
      do
        local candidatesLogo = {
          'src/sprites/mainmenu/logo.png',
          'sprites/mainmenu/logo.png',
        }
        local imgL, usedL = tryLoad(candidatesLogo)
        if imgL then
          imgL:setFilter('nearest', 'nearest')
          M.ui.mainLogo = imgL
          print(string.format('[assets] Loaded UI image mainLogo from %s (%dx%d)', usedL, imgL:getWidth(),
            imgL:getHeight()))
        else
          print('[assets] mainLogo image not found (optional)')
        end
      end
      -- Optional small ropes for per-item decoration on option window
      do
        local candidatesBtnRope = {
          'src/sprites/background/menu/optionbuttonrope.png',
          'sprites/background/menu/optionbuttonrope.png',
        }
        local imgBR, usedBR = tryLoad(candidatesBtnRope)
        if imgBR then
          imgBR:setFilter('nearest', 'nearest')
          M.ui.optionButtonRope = imgBR
          print(string.format('[assets] Loaded UI image optionButtonRope from %s (%dx%d)', usedBR, imgBR:getWidth(),
            imgBR:getHeight()))
        else
          print('[assets] optionButtonRope image not found (optional)')
        end
      end
      -- Optional dark play button to place under a specific rope (min-x)
      do
        local candidatesPBD = {
          'src/sprites/background/menu/playbutton_dark.png',
          'sprites/background/menu/playbutton_dark.png',
        }
        local imgPBD, usedPBD = tryLoad(candidatesPBD)
        if imgPBD then
          imgPBD:setFilter('nearest', 'nearest')
          M.ui.playButtonDark = imgPBD
          -- Also keep ImageData for precise alpha hover hit-test
          local okD, idataD = pcall(love.image.newImageData, usedPBD)
          if okD and idataD then M.ui.playButtonDarkData = idataD end
          print(string.format('[assets] Loaded UI image playButtonDark from %s (%dx%d)', usedPBD, imgPBD:getWidth(),
            imgPBD:getHeight()))
        else
          print('[assets] playButtonDark image not found (optional)')
        end
      end
      -- Optional dark replay button to place under second-leftmost rope
      do
        local candidatesRBD = {
          'src/sprites/background/menu/replaybutton_dark.png',
          'sprites/background/menu/replaybutton_dark.png',
        }
        local imgRBD, usedRBD = tryLoad(candidatesRBD)
        if imgRBD then
          imgRBD:setFilter('nearest', 'nearest')
          M.ui.replayButtonDark = imgRBD
          -- Also keep ImageData for precise alpha hover hit-test
          local okRD, idataRD = pcall(love.image.newImageData, usedRBD)
          if okRD and idataRD then M.ui.replayButtonDarkData = idataRD end
          print(string.format('[assets] Loaded UI image replayButtonDark from %s (%dx%d)', usedRBD, imgRBD:getWidth(),
            imgRBD:getHeight()))
        else
          print('[assets] replayButtonDark image not found (optional)')
        end
      end
      -- Optional dark wiki button to place under third-leftmost rope
      do
        local candidatesWBD = {
          'src/sprites/background/menu/wikibutton_dark.png',
          'sprites/background/menu/wikibutton_dark.png',
        }
        local imgWBD, usedWBD = tryLoad(candidatesWBD)
        if imgWBD then
          imgWBD:setFilter('nearest', 'nearest')
          M.ui.wikiButtonDark = imgWBD
          -- Also keep ImageData for precise alpha hover hit-test
          local okWD, idataWD = pcall(love.image.newImageData, usedWBD)
          if okWD and idataWD then M.ui.wikiButtonDarkData = idataWD end
          print(string.format('[assets] Loaded UI image wikiButtonDark from %s (%dx%d)', usedWBD, imgWBD:getWidth(),
            imgWBD:getHeight()))
        else
          print('[assets] wikiButtonDark image not found (optional)')
        end
      end
      -- Optional dark option button to place under fourth-leftmost rope
      do
        local candidatesOBD = {
          'src/sprites/background/menu/optionbutton_dark.png',
          'sprites/background/menu/optionbutton_dark.png',
        }
        local imgOBD, usedOBD = tryLoad(candidatesOBD)
        if imgOBD then
          imgOBD:setFilter('nearest', 'nearest')
          M.ui.optionButtonDark = imgOBD
          -- Also keep ImageData for precise alpha hover hit-test
          local okOD, idataOD = pcall(love.image.newImageData, usedOBD)
          if okOD and idataOD then M.ui.optionButtonDarkData = idataOD end
          print(string.format('[assets] Loaded UI image optionButtonDark from %s (%dx%d)', usedOBD, imgOBD:getWidth(),
            imgOBD:getHeight()))
        else
          print('[assets] optionButtonDark image not found (optional)')
        end
      end
      -- Optional dark to-main-menu button to place under fifth-leftmost rope
      do
        local candidatesTMBD = {
          'src/sprites/background/menu/tomainmenubutton_dark.png',
          'sprites/background/menu/tomainmenubutton_dark.png',
        }
        local imgTMBD, usedTMBD = tryLoad(candidatesTMBD)
        if imgTMBD then
          imgTMBD:setFilter('nearest', 'nearest')
          M.ui.toMainMenuButtonDark = imgTMBD
          -- Also keep ImageData for precise alpha hover hit-test
          local okMD, idataMD = pcall(love.image.newImageData, usedTMBD)
          if okMD and idataMD then M.ui.toMainMenuButtonDarkData = idataMD end
          print(string.format('[assets] Loaded UI image toMainMenuButtonDark from %s (%dx%d)', usedTMBD,
            imgTMBD:getWidth(), imgTMBD:getHeight()))
        else
          print('[assets] toMainMenuButtonDark image not found (optional)')
        end
      end
      -- Buttons to render on top of option window (optional)
      local function loadMenuButton(field, filename)
        local paths = {
          'src/sprites/background/menu/' .. filename,
          'sprites/background/menu/' .. filename,
        }
        local img, used = tryLoad(paths)
        if img then
          img:setFilter('nearest', 'nearest')
          M.ui[field] = img
          print(string.format('[assets] Loaded UI image %s from %s (%dx%d)', field, used, img:getWidth(), img:getHeight()))
          -- Also keep ImageData for precise alpha hover hit-test
          local ok, idata = pcall(love.image.newImageData, used)
          if ok and idata then M.ui[field .. 'Data'] = idata end
        else
          print(string.format('[assets] %s image not found (optional)', field))
        end
      end
      loadMenuButton('optionButton', 'optionbutton.png')
      loadMenuButton('pauseBackButton', 'pausebackbutton.png')
      loadMenuButton('pauseBackButtonDark', 'pausebackbutton_dark.png')
      loadMenuButton('playButton', 'playbutton.png')
      loadMenuButton('replayButton', 'replaybutton.png')
      loadMenuButton('toMainMenuButton', 'tomainmenubutton.png')
      loadMenuButton('wikiButton', 'wikibutton.png')
      loadMenuButton('gameOverNextButton', 'gamendscreennext.png')
      loadMenuButton('gameOverAgainButton', 'gamendscreenagain.png')
      loadMenuButton('gameOverUpgradeButton', 'gamendscreenupgrade.png')

      -- Nudge button (2 frames, 39x28 each)
      do
        local paths = {
          'src/sprites/background/button/nudgebutton.png',
          'sprites/background/button/nudgebutton.png',
        }
        local img, used = tryLoad(paths)
        if img then
          img:setFilter('nearest', 'nearest')
          M.ui.nudgeButton = img
          M.ui.nudgeButtonQuads = {
            love.graphics.newQuad(0, 0, 39, 28, img:getDimensions()),
            love.graphics.newQuad(39, 0, 39, 28, img:getDimensions())
          }
          -- ImageData for pixel-perfect alpha hit test (frame 1)
          local okD, idataD = pcall(love.image.newImageData, used)
          if okD and idataD then M.ui.nudgeButtonData = idataD end
          print(string.format('[assets] Loaded UI image nudgeButton from %s (%dx%d)', used, img:getWidth(), img:getHeight()))
        else
          print('[assets] nudgeButton image not found')
        end
      end
    end
    -- Wave counter overlay (full-screen), authored at game screen size
    do
      local paths = {
        'src/sprites/background/mainbackground/wavecounter.png',
        'sprites/background/mainbackground/wavecounter.png'
      }
      local found, used
      for _, p in ipairs(paths) do
        local info = love.filesystem.getInfo(p)
        if info then
          found = p; break
        end
      end
      if found then
        local img = love.graphics.newImage(found)
        img:setFilter('nearest', 'nearest')
        M.ui.waveCounter = img
        -- Load ImageData for precise alpha-based placement (bounds detection)
        local ok, idata = pcall(love.image.newImageData, found)
        if ok and idata then M.ui.waveCounterData = idata end
        print(string.format('[assets] Loaded UI image waveCounter from %s (%dx%d)', found, img:getWidth(),
          img:getHeight()))
      else
        print('[assets] waveCounter image not found (optional)')
      end
    end
    -- Max unit overlay (full-screen), authored at game screen size
    do
      local paths = {
        'src/sprites/background/mainbackground/maxunit.png',
        'sprites/background/mainbackground/maxunit.png'
      }
      local found
      for _, p in ipairs(paths) do
        local info = love.filesystem.getInfo(p)
        if info then
          found = p; break
        end
      end
      if found then
        local img = love.graphics.newImage(found)
        img:setFilter('nearest', 'nearest')
        M.ui.maxUnit = img
        -- ImageData for alpha bounds so we can place text precisely within the visible region
        local ok, idata = pcall(love.image.newImageData, found)
        if ok and idata then M.ui.maxUnitData = idata end
        print(string.format('[assets] Loaded UI image maxUnit from %s (%dx%d)', found, img:getWidth(), img:getHeight()))
      else
        print('[assets] maxUnit image not found (optional)')
      end
    end
    -- Max unit icon overlay (drawn above maxunit.png)
    do
      local paths = {
        'src/sprites/background/mainbackground/maxuniticon.png',
        'sprites/background/mainbackground/maxuniticon.png'
      }
      local found
      for _, p in ipairs(paths) do
        local info = love.filesystem.getInfo(p)
        if info then
          found = p; break
        end
      end
      if found then
        local img = love.graphics.newImage(found)
        img:setFilter('nearest', 'nearest')
        M.ui.maxUnitIcon = img
        -- Optional: ImageData for per-pixel operations if needed later
        local ok, idata = pcall(love.image.newImageData, found)
        if ok and idata then M.ui.maxUnitIconData = idata end
        print(string.format('[assets] Loaded UI image maxUnitIcon from %s (%dx%d)', found, img:getWidth(),
          img:getHeight()))
      else
        print('[assets] maxUnitIcon image not found (optional)')
      end
    end
  end
  do
    -- Wave milestone battle icon used in wave counter for 5,15,25,...
    local candidates = {
      'src/sprites/icons/battlefieldicons/battle.png',
      'sprites/icons/battlefieldicons/battle.png',
      -- Fallback (legacy)
      'src/sprites/icons/battlefieldicons/battle_small.png',
      'sprites/icons/battlefieldicons/battle_small.png',
    }
    local img, used = tryLoad(candidates)
    if img then
      img:setFilter('nearest', 'nearest')
      M.ui.waveBattleIcon = img
      print(string.format('[assets] Loaded UI image waveBattleIcon from %s (%dx%d)', used, img:getWidth(),
        img:getHeight()))
    else
      print('[assets] waveBattleIcon image not found (optional)')
    end
  end
  do
    -- Small battle icon kept for "심판 까지 N 남음" title prefix (do not affect wave counter icons)
    local candidates = {
      'src/sprites/icons/battlefieldicons/battle_small.png',
      'sprites/icons/battlefieldicons/battle_small.png',
    }
    local img, used = tryLoad(candidates)
    if img then
      img:setFilter('nearest', 'nearest')
      M.ui.waveBattleIconSmall = img
      print(string.format('[assets] Loaded UI image waveBattleIconSmall from %s (%dx%d)', used, img:getWidth(),
        img:getHeight()))
    else
      print('[assets] waveBattleIconSmall image not found (optional)')
    end
  end
  do
    -- Boss wave icon used in wave counter for 10,20,30,...
    local candidates = {
      'src/sprites/icons/battlefieldicons/boss.png',
      'sprites/icons/battlefieldicons/boss.png',
      -- Fallback (legacy)
      'src/sprites/icons/battlefieldicons/boss_small.png',
      'sprites/icons/battlefieldicons/boss_small.png',
    }
    local img, used = tryLoad(candidates)
    if img then
      img:setFilter('nearest', 'nearest')
      M.ui.waveBossIcon = img
      print(string.format('[assets] Loaded UI image waveBossIcon from %s (%dx%d)', used, img:getWidth(), img:getHeight()))
    else
      print('[assets] waveBossIcon image not found (optional)')
    end
  end
  do
    -- Small boss icon kept for "보스 까지 N 남음" title prefix (do not affect wave counter icons)
    local candidates = {
      'src/sprites/icons/battlefieldicons/boss_small.png',
      'sprites/icons/battlefieldicons/boss_small.png',
    }
    local img, used = tryLoad(candidates)
    if img then
      img:setFilter('nearest', 'nearest')
      M.ui.waveBossIconSmall = img
      print(string.format('[assets] Loaded UI image waveBossIconSmall from %s (%dx%d)', used, img:getWidth(),
        img:getHeight()))
    else
      print('[assets] waveBossIconSmall image not found (optional)')
    end
  end
  do
    -- Sudden death alert banner background (judgement/boss warning)
    local candidates = {
      'src/sprites/background/mainbackground/judgementalert.png',
      'sprites/background/mainbackground/judgementalert.png',
    }
    local img, used = tryLoad(candidates)
    if img then
      img:setFilter('nearest', 'nearest')
      M.ui.judgementAlert = img
      print(string.format('[assets] Loaded UI image judgementAlert from %s (%dx%d)', used, img:getWidth(), img:getHeight()))
    else
      print('[assets] judgementAlert image not found (optional)')
    end
  end
  do
    -- Sudden death alert icon for danger tier
    local candidates = {
      'src/sprites/icons/battlefieldicons/alerticon.png',
      'sprites/icons/battlefieldicons/alerticon.png',
    }
    local img, used = tryLoad(candidates)
    if img then
      img:setFilter('nearest', 'nearest')
      M.ui.alertIcon = img
      print(string.format('[assets] Loaded UI image alertIcon from %s (%dx%d)', used, img:getWidth(), img:getHeight()))
    else
      print('[assets] alertIcon image not found (optional)')
    end
  end
  do
    -- Battlefield heart overlay (full-screen), authored at game screen size
    local candidates = {
      'src/sprites/background/mainbackground/heart.png',
      'sprites/background/mainbackground/heart.png',
    }
    local img, used = tryLoad(candidates)
    if img then
      -- Use nearest to avoid blur/ghosting on pixel art overlays
      img:setFilter('nearest', 'nearest')
      M.ui.battlefieldHeart = img
      print(string.format('[assets] Loaded UI image battlefieldHeart from %s (%dx%d)', used, img:getWidth(),
        img:getHeight()))
    else
      print('[assets] battlefieldHeart image not found (optional)')
    end
  end
  do
    -- Battlefield heart rope overlay (full-screen), authored at game screen size
    local candidates = {
      'src/sprites/background/mainbackground/heartrope.png',
      'sprites/background/mainbackground/heartrope.png',
    }
    local img, used = tryLoad(candidates)
    if img then
      -- Use nearest to avoid blur/ghosting on pixel art overlays
      img:setFilter('nearest', 'nearest')
      M.ui.battlefieldHeartRope = img
      print(string.format('[assets] Loaded UI image battlefieldHeartRope from %s (%dx%d)', used, img:getWidth(),
        img:getHeight()))
    else
      print('[assets] battlefieldHeartRope image not found (optional)')
    end
  end
  do
    -- Battle-ready icons (skull, filenames end with 01/02): battleclock01.png, battleclock02.png
    local openCandidates = buildCandidates('battlereadyicon/battleclock01')
    local openImg, openUsed = tryLoad(openCandidates)
    if openImg then
      openImg:setFilter('nearest', 'nearest')
      M.ui.battleReadyOpen = openImg
      -- Also load ImageData for alpha hit-testing
      local ok, idata = pcall(love.image.newImageData, openUsed)
      if ok and idata then M.ui.battleReadyOpenData = idata end
      print(string.format('[assets] Loaded UI image battleReadyOpen from %s (%dx%d)', openUsed, openImg:getWidth(),
        openImg:getHeight()))
    else
      print('[assets] battleReadyOpen icon not found (optional)')
    end
    local closedCandidates = buildCandidates('battlereadyicon/battleclock02')
    local closedImg, closedUsed = tryLoad(closedCandidates)
    if closedImg then
      closedImg:setFilter('nearest', 'nearest')
      M.ui.battleReadyClosed = closedImg
      -- Also load ImageData for alpha hit-testing
      local ok, idata = pcall(love.image.newImageData, closedUsed)
      if ok and idata then M.ui.battleReadyClosedData = idata end
      print(string.format('[assets] Loaded UI image battleReadyClosed from %s (%dx%d)', closedUsed, closedImg:getWidth(),
        closedImg:getHeight()))
    else
      print('[assets] battleReadyClosed icon not found (optional)')
    end
  end
  do
    -- Slot background image (drawn as-is, unscaled)
    local candidates = {
      'src/sprites/background/mainbackground/slotbackground.png',
      'sprites/background/mainbackground/slotbackground.png',
    }
    local img, used = tryLoad(candidates)
    if img then
      img:setFilter('nearest', 'nearest')
      M.ui.slotBackground = img
      print(string.format('[assets] Loaded UI image slotBackground from %s (%dx%d)', used, img:getWidth(),
        img:getHeight()))
    else
      print('[assets] slotBackground image not found (optional)')
    end
  end
  do
    -- Slot special icon: book shadow (optional)
    local candidates = {
      'src/sprites/icons/sloticons/bookshadow.png',
      'sprites/icons/sloticons/bookshadow.png',
    }
    local img, used = tryLoad(candidates)
    if img then
      img:setFilter('nearest', 'nearest')
      M.ui.slotBookShadow = img
      print(string.format('[assets] Loaded UI image slotBookShadow from %s (%dx%d)', used, img:getWidth(),
        img:getHeight()))
    else
      print('[assets] slotBookShadow image not found (optional)')
    end
  end
  do
    -- Slot special icon: book (optional)
    local candidates = {
      'src/sprites/icons/sloticons/book.png',
      'sprites/icons/sloticons/book.png',
    }
    local img, used = tryLoad(candidates)
    if img then
      img:setFilter('nearest', 'nearest')
      M.ui.slotBook = img
      -- Also load ImageData for pixel-perfect hover hit-test
      local ok, idata = pcall(love.image.newImageData, used)
      if ok and idata then M.ui.slotBookData = idata end
      print(string.format('[assets] Loaded UI image slotBook from %s (%dx%d)', used, img:getWidth(), img:getHeight()))
    else
      print('[assets] slotBook image not found (optional)')
    end
  end
  do
    -- Slot probability tooltip lock icon (optional)
    local candidates = {
      'src/sprites/icons/sloticons/slotlock.png',
      'sprites/icons/sloticons/slotlock.png',
    }
    local img, used = tryLoad(candidates)
    if img then
      img:setFilter('nearest', 'nearest')
      M.ui.slotLock = img
      print(string.format('[assets] Loaded UI image slotLock from %s (%dx%d)', used, img:getWidth(), img:getHeight()))
    else
      print('[assets] slotLock image not found (optional)')
    end
  end
  do
    -- Core selection screen scroll sprite (6 frames laid out horizontally, 94px wide each)
    local candidates = {
      'src/sprites/background/button/scrollscreenani.png',
      'sprites/background/button/scrollscreenani.png',
      'src/sprites/background/button/scrollscreen.png',
      'sprites/background/button/scrollscreen.png',
    }
    local img, used = tryLoad(candidates)
    if img then
      img:setFilter('nearest', 'nearest')
      local iw, ih = img:getWidth(), img:getHeight()
      local isAnimSheet = tostring(used or ''):lower():find('scrollscreenani', 1, true) ~= nil
      local frames = isAnimSheet and 6 or 4
      local frameW = isAnimSheet and 94 or math.max(1, math.floor(iw / math.max(1, frames)))
      local frameH = isAnimSheet and math.min(134, ih) or ih
      local quads = {}
      for i = 0, frames - 1 do
        local qx = i * frameW
        table.insert(quads, love.graphics.newQuad(qx, 0, frameW, frameH, iw, ih))
      end
      -- ImageData for precise per-pixel hit testing on hover
      local ok, idata = pcall(love.image.newImageData, used)
      if not ok then idata = nil end
      M.ui.scrollScreen = {
        image = img,
        imageData = idata,
        quads = quads,
        frameW = frameW,
        frameH = frameH,
        frames = frames,
        iw =
            iw,
        ih = ih,
        orient = oriented
      }
      print(string.format('[assets] Loaded UI scrollscreen from %s (%dx%d, frames=%d)', used, iw, ih, frames,
        oriented))
    else
      print('[assets] scrollscreen image not found (optional)')
    end
  end
  do
    -- Core selection buttons (Back/Reroll) base sprite
    local candidates = {
      'src/sprites/background/button/corescrollbutton.png',
      'sprites/background/button/corescrollbutton.png',
    }
    local img, used = tryLoad(candidates)
    if img then
      img:setFilter('nearest', 'nearest')
      M.ui.coreScrollButton = img
      local ok, idata = pcall(love.image.newImageData, used)
      if ok and idata then M.ui.coreScrollButtonData = idata end
      print(string.format('[assets] Loaded UI image coreScrollButton from %s (%dx%d)', used, img:getWidth(),
        img:getHeight()))
    else
      print('[assets] coreScrollButton image not found (optional)')
    end
  end
  do
    -- Item shop slot background (single sprite used repeatedly)
    local candidates = {
      'src/sprites/background/button/itemslot.png',
      'sprites/background/button/itemslot.png',
    }
    local img, used = tryLoad(candidates)
    if img then
      img:setFilter('nearest', 'nearest')
      M.ui.itemSlot = img
      print(string.format('[assets] Loaded UI image itemSlot from %s (%dx%d)', used, img:getWidth(), img:getHeight()))
    else
      print('[assets] itemSlot image not found (optional)')
    end
  end
  do
    -- Item shop slot uncommon variant
    local candidates = {
      'src/sprites/background/button/itemslot_uncommon.png',
      'sprites/background/button/itemslot_uncommon.png',
    }
    local img, used = tryLoad(candidates)
    if img then
      img:setFilter('nearest', 'nearest')
      M.ui.itemSlotUncommon = img
      print(string.format('[assets] Loaded UI image itemSlotUncommon from %s (%dx%d)', used, img:getWidth(),
        img:getHeight()))
    else
      print('[assets] itemSlotUncommon image not found (optional)')
    end
  end
  do
    -- Item shop slot rare variant
    local candidates = {
      'src/sprites/background/button/itemslot_rare.png',
      'sprites/background/button/itemslot_rare.png',
    }
    local img, used = tryLoad(candidates)
    if img then
      img:setFilter('nearest', 'nearest')
      M.ui.itemSlotRare = img
      print(string.format('[assets] Loaded UI image itemSlotRare from %s (%dx%d)', used, img:getWidth(),
        img:getHeight()))
    else
      print('[assets] itemSlotRare image not found (optional)')
    end
  end
  do
    -- Item shop slot legend variant
    local candidates = {
      'src/sprites/background/button/itemslot_legend.png',
      'sprites/background/button/itemslot_legend.png',
    }
    local img, used = tryLoad(candidates)
    if img then
      img:setFilter('nearest', 'nearest')
      M.ui.itemSlotLegend = img
      print(string.format('[assets] Loaded UI image itemSlotLegend from %s (%dx%d)', used, img:getWidth(),
        img:getHeight()))
    else
      print('[assets] itemSlotLegend image not found (optional)')
    end
  end
  do
    -- Item shop delete icon (icon drawn inside delete slot)
    local candidates = {
      'src/sprites/icons/relics icon/item icons/00 delete.png'
    }
    local img, used = tryLoad(candidates)
    if img then
      img:setFilter('nearest', 'nearest')
      M.ui.itemDeleteIcon = img
      print(string.format('[assets] Loaded UI image itemDeleteIcon from %s (%dx%d)', used, img:getWidth(),
        img:getHeight()))
    else
      print('[assets] itemDeleteIcon image not found (optional)')
    end
  end
  do
    -- Item shop reroll icon (icon drawn inside reroll slot)
    local candidates = {
      'src/sprites/icons/relics icon/item icons/00 reroll.png'
    }
    local img, used = tryLoad(candidates)
    if img then
      img:setFilter('nearest', 'nearest')
      M.ui.itemRerollIcon = img
      print(string.format('[assets] Loaded UI image itemRerollIcon from %s (%dx%d)', used, img:getWidth(),
        img:getHeight()))
    else
      print('[assets] itemRerollIcon image not found (optional)')
    end
  end
  do
    -- Battlefield section icon (dark variant)
    local candidates = {
      'src/sprites/background/button/battlefieldsection_dark.png',
      'sprites/background/button/battlefieldsection_dark.png',
    }
    local img, used = tryLoad(candidates)
    if img then
      img:setFilter('nearest', 'nearest')
      M.ui.battlefieldSectionDark = img
      print(string.format('[assets] Loaded UI image battlefieldSectionDark from %s (%dx%d)', used, img:getWidth(),
        img:getHeight()))
    else
      print('[assets] battlefieldSectionDark image not found (optional)')
    end
  end
  do
    -- Battlefield section icon (normal variant)
    local candidates = {
      'src/sprites/background/button/battlefieldsection.png',
      'sprites/background/button/battlefieldsection.png',
    }
    local img, used = tryLoad(candidates)
    if img then
      img:setFilter('nearest', 'nearest')
      M.ui.battlefieldSection = img
      print(string.format('[assets] Loaded UI image battlefieldSection from %s (%dx%d)', used, img:getWidth(),
        img:getHeight()))
    else
      print('[assets] battlefieldSection image not found (optional)')
    end
  end
  do
    -- Shop section icon (dark variant)
    local candidates = {
      'src/sprites/background/button/shopsection_dark.png',
      'sprites/background/button/shopsection_dark.png',
    }
    local img, used = tryLoad(candidates)
    if img then
      img:setFilter('nearest', 'nearest')
      M.ui.shopSectionDark = img
      print(string.format('[assets] Loaded UI image shopSectionDark from %s (%dx%d)', used, img:getWidth(),
        img:getHeight()))
    else
      print('[assets] shopSectionDark image not found (optional)')
    end
  end
  do
    -- Shop section icon (normal/bright variant)
    local candidates = {
      'src/sprites/background/button/shopsection.png',
      'sprites/background/button/shopsection.png',
    }
    local img, used = tryLoad(candidates)
    if img then
      img:setFilter('nearest', 'nearest')
      M.ui.shopSection = img
      print(string.format('[assets] Loaded UI image shopSection from %s (%dx%d)', used, img:getWidth(), img:getHeight()))
    else
      print('[assets] shopSection image not found (optional)')
    end
  end
  do
    -- Stone section icon (dark variant)
    local candidates = {
      'src/sprites/background/button/stonesection_dark.png',
      'sprites/background/button/stonesection_dark.png',
    }
    local img, used = tryLoad(candidates)
    if img then
      img:setFilter('nearest', 'nearest')
      M.ui.stoneSectionDark = img
      print(string.format('[assets] Loaded UI image stoneSectionDark from %s (%dx%d)', used, img:getWidth(),
        img:getHeight()))
    else
      print('[assets] stoneSectionDark image not found (optional)')
    end
  end
  do
    -- Stone section icon (normal/bright variant)
    local candidates = {
      'src/sprites/background/button/stonesection.png',
      'sprites/background/button/stonesection.png',
    }
    local img, used = tryLoad(candidates)
    if img then
      img:setFilter('nearest', 'nearest')
      M.ui.stoneSection = img
      print(string.format('[assets] Loaded UI image stoneSection from %s (%dx%d)', used, img:getWidth(), img:getHeight()))
    else
      print('[assets] stoneSection image not found (optional)')
    end
  end
  do
    -- DPS button (battlefield side)
    local candidates = {
      'src/sprites/background/button/dpsbutton.png',
      'sprites/background/button/dpsbutton.png',
    }
    local img, used = tryLoad(candidates)
    if img then
      img:setFilter('nearest', 'nearest')
      M.ui.dpsButton = img
      print(string.format('[assets] Loaded UI image dpsButton from %s (%dx%d)', used, img:getWidth(), img:getHeight()))
    else
      print('[assets] dpsButton image not found (optional)')
    end
  end
  do
    -- DPS button pressed/opening frame
    local candidates = {
      'src/sprites/background/button/dpsbutton_pressed.png',
      'sprites/background/button/dpsbutton_pressed.png',
    }
    local img, used = tryLoad(candidates)
    if img then
      img:setFilter('nearest', 'nearest')
      M.ui.dpsButtonPressed = img
      print(string.format('[assets] Loaded UI image dpsButtonPressed from %s (%dx%d)', used, img:getWidth(), img:getHeight()))
    else
      print('[assets] dpsButtonPressed image not found (optional)')
    end
  end
  do
    -- DPS button close frame
    local candidates = {
      'src/sprites/background/button/dpsbuttonclose.png',
      'sprites/background/button/dpsbuttonclose.png',
    }
    local img, used = tryLoad(candidates)
    if img then
      img:setFilter('nearest', 'nearest')
      M.ui.dpsButtonClose = img
      print(string.format('[assets] Loaded UI image dpsButtonClose from %s (%dx%d)', used, img:getWidth(), img:getHeight()))
    else
      print('[assets] dpsButtonClose image not found (optional)')
    end
  end
  do
    -- DPS button close pressed frame
    local candidates = {
      'src/sprites/background/button/dpsbuttonclose_pressed.png',
      'sprites/background/button/dpsbuttonclose_pressed.png',
    }
    local img, used = tryLoad(candidates)
    if img then
      img:setFilter('nearest', 'nearest')
      M.ui.dpsButtonClosePressed = img
      print(string.format('[assets] Loaded UI image dpsButtonClosePressed from %s (%dx%d)', used, img:getWidth(), img:getHeight()))
    else
      print('[assets] dpsButtonClosePressed image not found (optional)')
    end
  end
  do
    -- DPS button shadow
    local candidates = {
      'src/sprites/background/button/dpsshadow.png',
      'sprites/background/button/dpsshadow.png',
    }
    local img, used = tryLoad(candidates)
    if img then
      img:setFilter('nearest', 'nearest')
      M.ui.dpsShadow = img
      print(string.format('[assets] Loaded UI image dpsShadow from %s (%dx%d)', used, img:getWidth(), img:getHeight()))
    else
      print('[assets] dpsShadow image not found (optional)')
    end
  end
  do
    -- DPS window panel
    local candidates = {
      'src/sprites/background/mainbackground/dpswindow.png',
      'sprites/background/mainbackground/dpswindow.png',
    }
    local img, used = tryLoad(candidates)
    if img then
      img:setFilter('nearest', 'nearest')
      M.ui.dpsWindow = img
      print(string.format('[assets] Loaded UI image dpsWindow from %s (%dx%d)', used, img:getWidth(), img:getHeight()))
    else
      print('[assets] dpsWindow image not found (optional)')
    end
  end
  do
    -- DPS unit slot marker
    local candidates = {
      'src/sprites/background/mainbackground/dpsslot.png',
      'sprites/background/mainbackground/dpsslot.png',
    }
    local img, used = tryLoad(candidates)
    if img then
      img:setFilter('nearest', 'nearest')
      M.ui.dpsSlot = img
      print(string.format('[assets] Loaded UI image dpsSlot from %s (%dx%d)', used, img:getWidth(), img:getHeight()))
    else
      print('[assets] dpsSlot image not found (optional)')
    end
  end
  do
    -- Shop background info background (drawn above core message in shop mode)
    local candidates = {
      'src/sprites/background/mainbackground/shopbackgroundinfobackground.png',
      'sprites/background/mainbackground/shopbackgroundinfobackground.png',
    }
    local img, used = tryLoad(candidates)
    if img then
      img:setFilter('nearest', 'nearest')
      M.ui.shopInfoBackground = img
      print(string.format('[assets] Loaded UI image shopInfoBackground from %s (%dx%d)', used, img:getWidth(), img:getHeight()))
    else
      print('[assets] shopInfoBackground image not found (optional)')
    end
  end
  do
    -- Stone quest sprite (drawn 3 times in stone mode)
    local candidates = {
      'src/sprites/background/mainbackground/stonequest.png',
      'sprites/background/mainbackground/stonequest.png',
    }
    local img, used = tryLoad(candidates)
    if img then
      img:setFilter('nearest', 'nearest')
      M.ui.stoneQuest = img
      print(string.format('[assets] Loaded UI image stoneQuest from %s (%dx%d)', used, img:getWidth(), img:getHeight()))
    else
      print('[assets] stoneQuest image not found (optional)')
    end
  end
  do
    -- Stone quest background (full-screen modal overlay if needed)
    local candidates = {
      'src/sprites/background/mainbackground/stonequestbackground.png',
      'sprites/background/mainbackground/stonequestbackground.png',
    }
    local img, used = tryLoad(candidates)
    if img then
      img:setFilter('nearest', 'nearest')
      M.ui.stoneQuestBackground = img
      print(string.format('[assets] Loaded UI image stoneQuestBackground from %s (%dx%d)', used, img:getWidth(), img:getHeight()))
    else
      print('[assets] stoneQuestBackground image not found (optional)')
    end
  end
  do
    -- Spinstick sprite: 7 frames (30x124). Prefer horizontal layout if available; fallback to vertical.
    local candidates = {
      'src/sprites/background/button/spinstick.png',
      'sprites/background/button/spinstick.png',
    }
    local img, used = tryLoad(candidates)
    if img then
      img:setFilter('nearest', 'nearest')
      local iw, ih = img:getWidth(), img:getHeight()
      local frames = 7
      local frameW = math.max(1, math.floor(iw / math.max(1, frames)))
      local frameH = ih
      local quads = {}
      for i = 0, frames - 1 do
        local qx = i * frameW
        table.insert(quads, love.graphics.newQuad(qx, 0, frameW, frameH, iw, ih))
      end
      -- ImageData for precise per-pixel hit testing on hover
      local ok, idata = pcall(love.image.newImageData, used)
      if not ok then idata = nil end
      M.ui.spinstick = {
        image = img,
        imageData = idata,
        quads = quads,
        frameW = frameW,
        frameH = frameH,
        frames = frames,
        iw =
            iw,
        ih = ih,
        orient = oriented
      }
      print(string.format('[assets] Loaded UI spinstick from %s (%dx%d, frames=%d, orient=%s)', used, iw, ih, frames,
        tostring(oriented)))
    else
      print('[assets] spinstick image not found (optional)')
    end
  end
  do
    -- Coin sprite font: now supports optional letters F,R,E appended => "1234567890FRE"
    -- If the image width divides cleanly into 13 columns we assume extended set; else fallback to digits only.
    local candidates = {
      'src/data/font/coinfont/coinfont.png',
      'data/font/coinfont/coinfont.png',
    }
    local img, used = tryLoad(candidates)
    if img then
      img:setFilter('nearest', 'nearest')
      local iw, ih = img:getWidth(), img:getHeight()
      local order
      local colsExtended = 13
      if iw % colsExtended == 0 then
        order = '1234567890FRE'
      else
        order = '1234567890'
      end
      local cols = #order
      local frameW = math.floor(iw / cols)
      if frameW <= 0 then frameW = iw end
      local quads = {}
      for i = 0, cols - 1 do
        local qx = i * frameW
        quads[i + 1] = love.graphics.newQuad(qx, 0, frameW, ih, iw, ih)
      end
      M.ui.coinDigits = { image = img, quads = quads, frameW = frameW, frameH = ih, order = order }
      print(string.format('[assets] Loaded coin sprite font (%s) from %s (%dx%d, frameW=%d)', order, used, iw, ih, frameW))
    else
      print('[assets] coin digit sprite font not found (optional)')
    end
  end
  do
    -- Coin delta GREEN sprite font with plus sign at the end: "1234567890+"
    local candidates = {
      'src/data/font/coinfont/coinfontgreen.png',
      'data/font/coinfont/coinfontgreen.png',
    }
    local img, used = tryLoad(candidates)
    if img then
      img:setFilter('nearest', 'nearest')
      local iw, ih = img:getWidth(), img:getHeight()
      local cols = 11 -- digits + plus sign
      local frameW = math.floor(iw / cols)
      if frameW <= 0 then frameW = iw end
      local quads = {}
      for i = 0, cols - 1 do
        local qx = i * frameW
        quads[i + 1] = love.graphics.newQuad(qx, 0, frameW, ih, iw, ih)
      end
      M.ui.coinDigitsGreen = { image = img, quads = quads, frameW = frameW, frameH = ih, order = '1234567890+' }
      print(string.format('[assets] Loaded coin green sprite font from %s (%dx%d, frameW=%d)', used, iw, ih, frameW))
    else
      print('[assets] coin green sprite font not found (optional)')
    end
  end
  do
    -- Coin delta RED sprite font with minus sign at the end: "1234567890-"
    local candidates = {
      'src/data/font/coinfont/coinfontred.png',
      'data/font/coinfont/coinfontred.png',
    }
    local img, used = tryLoad(candidates)
    if img then
      img:setFilter('nearest', 'nearest')
      local iw, ih = img:getWidth(), img:getHeight()
      local cols = 11 -- digits + minus sign
      local frameW = math.floor(iw / cols)
      if frameW <= 0 then frameW = iw end
      local quads = {}
      for i = 0, cols - 1 do
        local qx = i * frameW
        quads[i + 1] = love.graphics.newQuad(qx, 0, frameW, ih, iw, ih)
      end
      M.ui.coinDigitsRed = { image = img, quads = quads, frameW = frameW, frameH = ih, order = '1234567890-' }
      print(string.format('[assets] Loaded coin red sprite font from %s (%dx%d, frameW=%d)', used, iw, ih, frameW))
    else
      print('[assets] coin red sprite font not found (optional)')
    end
  end
  do
    -- Pink number font for remaining spins: layout is "123456789-" (use '-' as zero)
    local candidates = {
      'src/data/font/coinfont/numberpink.png',
      'data/font/coinfont/numberpink.png',
    }
    local img, used = tryLoad(candidates)
    if img then
      img:setFilter('nearest', 'nearest')
      local iw, ih = img:getWidth(), img:getHeight()
      local cols = 10 -- 1..9 and '-' (used for zero)
      local frameW = math.floor(iw / cols)
      if frameW <= 0 then frameW = iw end
      local quads = {}
      for i = 0, cols - 1 do
        local qx = i * frameW
        quads[i + 1] = love.graphics.newQuad(qx, 0, frameW, ih, iw, ih)
      end
      M.ui.spinDigitsPink = { image = img, quads = quads, frameW = frameW, frameH = ih, order = '123456789-' }
      print(string.format('[assets] Loaded pink number font from %s (%dx%d, frameW=%d)', used, iw, ih, frameW))
    else
      print('[assets] pink number font not found (optional)')
    end
  end
  do
    -- Heart red number font for base HP on heart overlay: layout "1234567890-"
    local candidates = {
      'src/data/font/coinfont/numberheartred.png',
      'data/font/coinfont/numberheartred.png',
    }
    local img, used = tryLoad(candidates)
    if img then
      img:setFilter('nearest', 'nearest')
      local iw, ih = img:getWidth(), img:getHeight()
      local cols = 11 -- 1..9, 0, '-'
      local frameW = math.floor(iw / cols)
      if frameW <= 0 then frameW = iw end
      local quads = {}
      for i = 0, cols - 1 do
        local qx = i * frameW
        quads[i + 1] = love.graphics.newQuad(qx, 0, frameW, ih, iw, ih)
      end
      M.ui.hpDigitsHeartRed = { image = img, quads = quads, frameW = frameW, frameH = ih, order = '1234567890-' }
      print(string.format('[assets] Loaded heart red number font from %s (%dx%d, frameW=%d)', used, iw, ih, frameW))
    else
      print('[assets] heart red number font (numberheartred.png) not found (optional)')
    end
  end
  do
    -- Dark number font for base HP display next to heart: layout "123456789-" (use '-' for zero)
    local candidates = {
      'src/data/font/coinfont/numberdark.png',
      'data/font/coinfont/numberdark.png',
    }
    local img, used = tryLoad(candidates)
    if img then
      img:setFilter('nearest', 'nearest')
      local iw, ih = img:getWidth(), img:getHeight()
      local cols = 10 -- 1..9 and '-'
      local frameW = math.floor(iw / cols)
      if frameW <= 0 then frameW = iw end
      local quads = {}
      for i = 0, cols - 1 do
        local qx = i * frameW
        quads[i + 1] = love.graphics.newQuad(qx, 0, frameW, ih, iw, ih)
      end
      M.ui.hpDigitsDark = { image = img, quads = quads, frameW = frameW, frameH = ih, order = '123456789-' }
      print(string.format('[assets] Loaded dark number font from %s (%dx%d, frameW=%d)', used, iw, ih, frameW))
    else
      print('[assets] dark number font (numberdark.png) not found (optional)')
    end
  end
  do
    -- m6x11 bitmap sprite font for wave counter and generic pixel text
    -- Character order (laid out left-to-right in the PNG):
    -- 0123456789abcdefghijklmnopqrstuvwxyz!?&/:;.
    local candidates = {
      'src/data/font/m16font/m6x11.png',
      'data/font/m16font/m6x11.png',
      'src/data/font/m16font/m6x11.PNG',
      'data/font/m16font/m6x11.PNG',
    }
    local img, used = tryLoad(candidates)
    if img then
      img:setFilter('nearest', 'nearest')
      local iw, ih = img:getWidth(), img:getHeight()
      local order = '0123456789abcdefghijklmnopqrstuvwxyz!?&/:;.'
      local charW, charH = 6, 11
      local expectedW = #order * charW
      if ih < charH or iw < expectedW then
        print(string.format(
          '[assets] Warning: m6x11.png size %dx%d smaller than expected %dx%d (w=%d for %d chars). Will attempt partial load.',
          iw, ih, expectedW, charH, expectedW, #order))
      end
      local quads = {}
      local charMap = {}
      for i = 1, #order do
        local ch = order:sub(i, i)
        local qx = (i - 1) * charW
        quads[i] = love.graphics.newQuad(qx, 0, charW, charH, iw, ih)
        charMap[ch] = quads[i]
      end
      M.ui.m6x11 = {
        image = img,
        quads = quads,
        map = charMap,
        order = order,
        charW = charW,
        charH = charH,
        spacing = 0,
        draw = function(self, text, x, y, opts)
          if not self.image or not text then return 0 end
          local scale = (opts and opts.scale) or 1
          local spacing = (opts and opts.spacing) or self.spacing or 0
          local imgRef = self.image
          local advance = (self.charW + spacing) * scale
          local dx = x
          for i = 1, #text do
            local ch = text:sub(i, i)
            local q = self.map[ch]
            if q then
              love.graphics.draw(imgRef, q, dx, y, 0, scale, scale)
            end
            dx = dx + advance
          end
          return dx - x -- total width drawn
        end,
        measure = function(self, text, opts)
          if not text then return 0, self.charH end
          local scale = (opts and opts.scale) or 1
          local spacing = (opts and opts.spacing) or self.spacing or 0
          local w = #text * (self.charW + spacing) - spacing
          return w * scale, self.charH * scale
        end
      }
      print(string.format('[assets] Loaded m6x11 sprite font from %s (sheet=%dx%d, chars=%d, char=%dx%d)', used, iw, ih,
        #order, charW, charH))
    else
      print('[assets] m6x11 sprite font not found (optional)')
    end
  end
  do
    -- Heart BMFont for base HP next to heart icon
    local candidates = {
      'src/data/font/heartfont/Galmuri9heart_K.fnt',
      'data/font/heartfont/Galmuri9heart_K.fnt',
    }
    local font
    for _, p in ipairs(candidates) do
      local info = love.filesystem.getInfo(p)
      if info then
        local ok, f = pcall(love.graphics.newFont, p)
        if ok and f then
          f:setFilter('nearest', 'nearest')
          font = f
          M.ui.hpFont = font
          print(string.format('[assets] Loaded HP BMFont from %s (height=%d)', p, f:getHeight()))
          break
        end
      end
    end
    if not font then
      print('[assets] HP BMFont (heartfont) not found (optional, will use sprite digits if available)')
    end
  end

  -- Projectiles
  M.projectiles = {}
  M.projectilesMeta = {}
  local function loadProjectileSprite(name, candidates, frames, speed, opts)
    frames = frames or 1
    speed = speed or 0.10
    local img, used = tryLoad(candidates)
    if not img then
      M.projectilesMeta[name] = { found = false, tried = candidates, used = used }
      print(string.format('[assets] Missing projectile sprite %s (tried like %s)', name, used))
      return
    end
    local iw, ih = img:getWidth(), img:getHeight()
    local frameW = math.floor(iw / math.max(1, frames))
    local frameH = ih
    local quads = {}
    local bounds = {}
    -- Try to compute tight bounds using ImageData if possible (use actual used path)
    local ok, idata = pcall(love.image.newImageData, used)
    if not ok then idata = nil end
    local function computeFrameBounds(qx, qy)
      if not idata then return { x = 0, y = 0, w = frameW, h = frameH } end
      local minx, miny = frameW, frameH
      local maxx, maxy = -1, -1
      for y = 0, frameH - 1 do
        for x = 0, frameW - 1 do
          local px = qx + x
          local py = qy + y
          local _, _, _, a = idata:getPixel(px, py)
          if a and a > 0.05 then
            if x < minx then minx = x end
            if y < miny then miny = y end
            if x > maxx then maxx = x end
            if y > maxy then maxy = y end
          end
        end
      end
      if maxx < minx or maxy < miny then
        -- fully transparent, fallback to full frame
        return { x = 0, y = 0, w = frameW, h = frameH }
      end
      return { x = minx, y = miny, w = (maxx - minx + 1), h = (maxy - miny + 1) }
    end
    for i = 0, frames - 1 do
      local qx = i * frameW
      local qy = 0
      table.insert(quads, love.graphics.newQuad(qx, qy, frameW, frameH, iw, ih))
      bounds[i + 1] = computeFrameBounds(qx, qy)
    end
    M.projectiles[name] = {
      image = img,
      imageData = idata,
      frameW = frameW,
      frameH = frameH,
      frames = frames,
      speed = speed,
      quads = quads,
      bounds = bounds,
      travelSpeed = (opts and opts.travelSpeed) or nil,
      dmgMul = (opts and opts.dmgMul) or 1.0,
    }
    M.projectilesMeta[name] = { found = true, used = used, iw = iw, ih = ih, frameW = frameW, frameH = frameH }
    print(string.format('[assets] Loaded projectile %s from %s (%dx%d, frames=%d)', name, used, iw, ih, frames))
  end

  -- Human arrow (2-frame)
  loadProjectileSprite(
    'HumanArrow',
    {
      'src/sprites/projectile/humanarrow.png',
      'sprites/projectile/humanarrow.png',
    },
    2,
    0.10,
    { travelSpeed = 240, dmgMul = 1.0 }
  )
  -- Elf arrow (2-frame, same as HumanArrow)
  loadProjectileSprite(
    'ElfArrow',
    {
      'src/sprites/projectile/elfarrow.png',
      'sprites/projectile/elfarrow.png',
    },
    2,
    0.10,
    { travelSpeed = 240, dmgMul = 1.0 }
  )
  -- Abyss arrow (4-frame, 32x32)
  loadProjectileSprite(
    'AbyssArrow',
    {
      'src/sprites/projectile/abyssarrow.png',
      'sprites/projectile/abyssarrow.png',
    },
    4,
    0.08,
    { travelSpeed = 240, dmgMul = 1.15 }
  )
  -- Elf purple arrow (4-frame, 32x32) same as AbyssArrow
  loadProjectileSprite(
    'ElfPurpleArrow',
    {
      'src/sprites/projectile/elfpurplearrow.png',
      'sprites/projectile/elfpurplearrow.png',
    },
    4,
    0.08,
    { travelSpeed = 230, dmgMul = 1.0 }
  )
  -- High Elf Cavalry Assault Barrier projectile (4-frame, 32x32)
  loadProjectileSprite(
    'AssaultBarrierAttack',
    {
      'src/sprites/projectile/AssaultBarrierattack.png',
      'sprites/projectile/AssaultBarrierattack.png',
    },
    4,
    0.14,
    { travelSpeed = 260, dmgMul = 1.0 }
  )
  -- Roster first-spawn VFX (8 frames horizontal strip, 256x32 = 32x32 per frame)
  loadProjectileSprite(
    'SpawnEffect',
    {
      'src/sprites/projectile/spawneffect.png',
      'sprites/projectile/spawneffect.png',
    },
    8,
    0.70 / 8,
    {}
  )
  -- Abyss arrow 2 (6-frame, 32x32) used by Black Rain skill: frames 1-2 hover, 3 fall, 4-6 impact
  loadProjectileSprite(
    'AbyssArrow2',
    {
      'src/sprites/projectile/abyssarrow2.png',
      'sprites/projectile/abyssarrow2.png',
    },
    6,
    0.08,
    { travelSpeed = 0, dmgMul = 1.0 }
  )

  -- Wood Warden Root Strike (11-frame, 32x32)
  loadProjectileSprite(
    'WoodWardenAttack',
    {
      'src/sprites/projectile/woodwardenattack.png',
      'sprites/projectile/woodwardenattack.png',
    },
    11,
    0.08,
    { travelSpeed = 0, dmgMul = 1.4 }
  )
  -- Human magic (2-frame, 16x16) used by Mage basic attacks
  loadProjectileSprite(
    'HumanMagic',
    {
      'src/sprites/projectile/humanmagic.png',
      'sprites/projectile/humanmagic.png',
    },
    2,
    0.10,
    { travelSpeed = 240, dmgMul = 1.0 }
  )
  -- Elf magic (2-frame, 16x16) used by Mage rank3+ (현자 엘프)
  loadProjectileSprite(
    'ElfMagic',
    {
      'src/sprites/projectile/elfmagic.png',
      'sprites/projectile/elfmagic.png',
    },
    2,
    0.10,
    { travelSpeed = 230, dmgMul = 1.0 }
  )
  -- Binding Bolt skill projectile (4-frame, 32x32)
  loadProjectileSprite(
    'BindingBoltAttack',
    {
      'src/sprites/projectile/BindingBoltAttack.png',
      'sprites/projectile/BindingBoltAttack.png',
    },
    4,
    0.14,
    { travelSpeed = 150, dmgMul = 1.0 }
  )
  -- 루나 현자 발사체 (lunaspell.png, 32x32, 2 rows: spell 4f + ball 3f)
  do
    local name = '루나 현자 발사체'
    local candidates = {
      'src/sprites/projectile/lunaspell.png',
      'sprites/projectile/lunaspell.png',
    }
    local img, used = tryLoad(candidates)
    if img then
      img:setFilter('nearest', 'nearest')
      local iw, ih = img:getWidth(), img:getHeight()
      local frameW, frameH = 32, 32
      local quads = {}
      local bounds = {}

      local ok, idata = pcall(love.image.newImageData, used)
      if not ok then idata = nil end
      local function computeFrameBounds(qx, qy)
        if not idata then return { x = 0, y = 0, w = frameW, h = frameH } end
        local minx, miny = frameW, frameH
        local maxx, maxy = -1, -1
        for y = 0, frameH - 1 do
          for x = 0, frameW - 1 do
            local px = qx + x
            local py = qy + y
            local _, _, _, a = idata:getPixel(px, py)
            if a and a > 0.05 then
              if x < minx then minx = x end
              if y < miny then miny = y end
              if x > maxx then maxx = x end
              if y > maxy then maxy = y end
            end
          end
        end
        if maxx < minx or maxy < miny then
          return { x = 0, y = 0, w = frameW, h = frameH }
        end
        return { x = minx, y = miny, w = (maxx - minx + 1), h = (maxy - miny + 1) }
      end

      -- Row 1: spell (4 frames)
      for i = 0, 3 do
        local qx, qy = i * frameW, 0
        table.insert(quads, love.graphics.newQuad(qx, qy, frameW, frameH, iw, ih))
        table.insert(bounds, computeFrameBounds(qx, qy))
      end
      -- Row 2: ball (3 frames)
      for i = 0, 2 do
        local qx, qy = i * frameW, 32
        table.insert(quads, love.graphics.newQuad(qx, qy, frameW, frameH, iw, ih))
        table.insert(bounds, computeFrameBounds(qx, qy))
      end

      M.projectiles[name] = {
        image = img,
        imageData = idata,
        frameW = frameW,
        frameH = frameH,
        frames = 7,
        speed = 0.10,
        quads = quads,
        bounds = bounds,
        travelSpeed = 240,
        dmgMul = 1.0,
      }
      M.projectilesMeta[name] = { found = true, used = used, iw = iw, ih = ih, frameW = frameW, frameH = frameH }
      print(string.format('[assets] Loaded projectile %s from %s (%dx%d, frames=7)', name, used, iw, ih))
    else
      M.projectilesMeta[name] = { found = false, tried = candidates, used = used }
      print(string.format('[assets] Missing projectile sprite %s (tried like %s)', name, used))
    end
  end
  -- 안틀러 발사체 (antlerspell.png, 32x32, 2 rows: spell 5f + ball 3f)
  do
    local name = '안틀러 발사체'
    local candidates = {
      'src/sprites/projectile/antlerspell.png',
      'sprites/projectile/antlerspell.png',
    }
    local img, used = tryLoad(candidates)
    if img then
      img:setFilter('nearest', 'nearest')
      local iw, ih = img:getWidth(), img:getHeight()
      local frameW, frameH = 32, 32
      local quads = {}
      local bounds = {}

      local ok, idata = pcall(love.image.newImageData, used)
      if not ok then idata = nil end
      local function computeFrameBounds(qx, qy)
        if not idata then return { x = 0, y = 0, w = frameW, h = frameH } end
        local minx, miny = frameW, frameH
        local maxx, maxy = -1, -1
        for y = 0, frameH - 1 do
          for x = 0, frameW - 1 do
            local px = qx + x
            local py = qy + y
            local _, _, _, a = idata:getPixel(px, py)
            if a and a > 0.05 then
              if x < minx then minx = x end
              if y < miny then miny = y end
              if x > maxx then maxx = x end
              if y > maxy then maxy = y end
            end
          end
        end
        if maxx < minx or maxy < miny then
          return { x = 0, y = 0, w = frameW, h = frameH }
        end
        return { x = minx, y = miny, w = (maxx - minx + 1), h = (maxy - miny + 1) }
      end

      -- Row 1: spell (5 frames)
      for i = 0, 4 do
        local qx, qy = i * frameW, 0
        table.insert(quads, love.graphics.newQuad(qx, qy, frameW, frameH, iw, ih))
        table.insert(bounds, computeFrameBounds(qx, qy))
      end
      -- Row 2: ball (3 frames)
      for i = 0, 2 do
        local qx, qy = i * frameW, 32
        table.insert(quads, love.graphics.newQuad(qx, qy, frameW, frameH, iw, ih))
        table.insert(bounds, computeFrameBounds(qx, qy))
      end

      M.projectiles[name] = {
        image = img,
        imageData = idata,
        frameW = frameW,
        frameH = frameH,
        frames = 8,
        speed = 0.10,
        quads = quads,
        bounds = bounds,
        travelSpeed = 240,
        dmgMul = 1.0,
      }
      M.projectilesMeta[name] = { found = true, used = used, iw = iw, ih = ih, frameW = frameW, frameH = frameH }
      print(string.format('[assets] Loaded projectile %s from %s (%dx%d, frames=8)', name, used, iw, ih))
    else
      M.projectilesMeta[name] = { found = false, tried = candidates, used = used }
      print(string.format('[assets] Missing projectile sprite %s (tried like %s)', name, used))
    end
  end
  -- Bone green spell (2-frame, 16x16) used by 해골 마도사
  loadProjectileSprite(
    'BoneGreenSpell',
    {
      'src/sprites/projectile/bonegreenspell.png',
      'sprites/projectile/bonegreenspell.png',
    },
    2,
    0.10,
    { travelSpeed = 230, dmgMul = 1.10 }
  )
  -- Bone magic (4-frame, 16x16) used by 본메이지 기본 공격
  loadProjectileSprite(
    'BoneMagic',
    {
      'src/sprites/projectile/bonespell.png',
      'sprites/projectile/bonespell.png',
    },
    4,
    0.10,
    { travelSpeed = 230, dmgMul = 1.05 }
  )
  loadProjectileSprite(
    'PierceProjectile',
    {
      'src/sprites/projectile/pierceprojectile.png',
      'sprites/projectile/pierceprojectile.png',
    },
    2,
    0.10,
    { travelSpeed = 155, dmgMul = 1.0 }
  )
  -- Orc Axe Raider throwing axe (MiniThrowingAxe.png): 4 frames, 16x16, travels leftwards (enemy facing)
  loadProjectileSprite(
    'ThrowingAxe',
    {
      'src/sprites/enemy/Orcs/MiniThrowingAxe.png',
      'sprites/enemy/Orcs/MiniThrowingAxe.png',
    },
    4,
    0.08,
    { travelSpeed = 240, dmgMul = 1.0 }
  )
  loadProjectileSprite(
    'VikingAxe',
    {
      'src/sprites/projectile/VikingAxe.png',
      'sprites/projectile/VikingAxe.png',
    },
    4,
    0.08,
    { travelSpeed = 160, dmgMul = 1.0 }
  )
  loadProjectileSprite(
    'OrcAxe',
    {
      'src/sprites/enemy/Orcs/MiniThrowingAxe_S.png',
      'sprites/enemy/Orcs/MiniThrowingAxe_S.png',
    },
    4,
    0.08,
    { travelSpeed = 240, dmgMul = 1.0 }
  )
  -- Orc Arch Shaman basic projectile (5 frames, 16x16)
  loadProjectileSprite(
    'OrcArchShamanAttack',
    {
      'src/sprites/projectile/OrcArchShamanattack.png',
      'sprites/projectile/OrcArchShamanattack.png',
    },
    5,
    0.08,
    { travelSpeed = 210, dmgMul = 1.0 }
  )
  -- Orc Arch Shaman Rune Lightning skill (5 frames, 16x48)
  loadProjectileSprite(
    'OrcArchShamanSkill',
    {
      'src/sprites/projectile/OrcArchShamanSkill.png',
      'sprites/projectile/OrcArchShamanSkill.png',
    },
    5,
    0.14,
    { travelSpeed = 0, dmgMul = 1.0 }
  )
  -- Annihilation Fire Cone (10-frame, 32x32)
  loadProjectileSprite(
    'FireCone',
    {
      'src/sprites/projectile/FireCone.png',
    },
    10,
    0.06,
    { travelSpeed = 0 }
  )
  -- Meteor Fall (6-frame, 192x192)
  loadProjectileSprite(
    'MeteorFall',
    {
      'src/sprites/projectile/meteorfall.png',
    },
    6,
    0.08,
    { travelSpeed = 0 }
  )
  -- Meteor Ground (5-frame, 192x192)
  loadProjectileSprite(
    'MeteorGround',
    {
      'src/sprites/projectile/meteorground.png',
    },
    5,
    0.10,
    { travelSpeed = 0 }
  )
  -- Shadow Sorcerer Attack (Multi-row: 3 idle + 2 gone)
  do
    local name = 'ShadowSorcererAttack'
    local candidates = {
      'src/sprites/projectile/shadowsorcererattack.png',
      'sprites/projectile/shadowsorcererattack.png',
    }
    local img, used = tryLoad(candidates)
    if img then
      img:setFilter('nearest', 'nearest')
      local iw, ih = img:getWidth(), img:getHeight()
      local frameW, frameH = 32, 32
      local quads = {}
      local bounds = {}
      
      -- Helper to compute bounds (copied from loadProjectileSprite logic)
      local ok, idata = pcall(love.image.newImageData, used)
      if not ok then idata = nil end
      local function computeFrameBounds(qx, qy)
        if not idata then return { x = 0, y = 0, w = frameW, h = frameH } end
        local minx, miny = frameW, frameH
        local maxx, maxy = -1, -1
        for y = 0, frameH - 1 do
          for x = 0, frameW - 1 do
            local px = qx + x
            local py = qy + y
            local _, _, _, a = idata:getPixel(px, py)
            if a and a > 0.05 then
              if x < minx then minx = x end
              if y < miny then miny = y end
              if x > maxx then maxx = x end
              if y > maxy then maxy = y end
            end
          end
        end
        if maxx < minx or maxy < miny then
          -- fully transparent, fallback to full frame
          return { x = 0, y = 0, w = frameW, h = frameH }
        end
        return { x = minx, y = miny, w = (maxx - minx + 1), h = (maxy - miny + 1) }
      end

      -- Row 1: Idle (3 frames)
      for i = 0, 2 do
        local qx, qy = i * frameW, 0
        table.insert(quads, love.graphics.newQuad(qx, qy, frameW, frameH, iw, ih))
        table.insert(bounds, computeFrameBounds(qx, qy))
      end
      -- Row 2: Gone (2 frames)
      for i = 0, 1 do
        local qx, qy = i * frameW, 32
        table.insert(quads, love.graphics.newQuad(qx, qy, frameW, frameH, iw, ih))
        table.insert(bounds, computeFrameBounds(qx, qy))
      end

      M.projectiles[name] = {
        image = img,
        imageData = idata,
        frameW = frameW,
        frameH = frameH,
        frames = 5, -- Total frames
        speed = 0.10,
        quads = quads,
        bounds = bounds,
        travelSpeed = 240, -- Adjust as needed
        dmgMul = 1.0,
      }
      print(string.format('[assets] Loaded projectile %s from %s (%dx%d, frames=5)', name, used, iw, ih))
    else
      print('[assets] Missing projectile sprite ' .. name)
    end
  end
  do
    local name = 'ArcaneCore'
    local candidates = {
      'src/sprites/projectile/ArcaneCore.png',
      'src/sprites/projectile/ArcaneCore.png',
    }
    local img, used = tryLoad(candidates)
    if img then
      img:setFilter('nearest', 'nearest')
      local iw, ih = img:getWidth(), img:getHeight()
      local quads = {}
      for row = 0, 2 do
        for i = 0, 4 do
          table.insert(quads, love.graphics.newQuad(i * 16, row * 16, 16, 16, iw, ih))
        end
      end
      if M.projectiles then
        M.projectiles[name] = {
           image = img, frames = 15, quads = quads, frameW = 16, frameH = 16
        }
        print('[assets] Loaded ArcaneCore projectile successfully from tryLoad')
      end
    end
  end

  do
    local name = 'ArcaneOrb'
    local candidates = {
      'src/sprites/projectile/ArcaneOrb.png',
      'src/sprites/projectile/ArcaneOrb.png',
    }
    local img, used = tryLoad(candidates)
    if img then
      img:setFilter('nearest', 'nearest')
      local iw, ih = img:getWidth(), img:getHeight()
      local frameW, frameH = 16, 16
      local quads = {}
      local bounds = {}

      local ok, idata = pcall(love.image.newImageData, used)
      if not ok then idata = nil end
      local function computeFrameBounds(qx, qy)
        if not idata then return { x = 0, y = 0, w = frameW, h = frameH } end
        local minx, miny = frameW, frameH
        local maxx, maxy = -1, -1
        for y = 0, frameH - 1 do
          for x = 0, frameW - 1 do
            local px = qx + x
            local py = qy + y
            if px < iw and py < ih then
              local _, _, _, a = idata:getPixel(px, py)
              if a and a > 0.05 then
                if x < minx then minx = x end
                if y < miny then miny = y end
                if x > maxx then maxx = x end
                if y > maxy then maxy = y end
              end
            end
          end
        end
        if maxx < minx or maxy < miny then return { x = 0, y = 0, w = frameW, h = frameH } end
        return { x = minx, y = miny, w = (maxx - minx + 1), h = (maxy - miny + 1) }
      end

      -- Row 1: Idle (5 frames)
      for i = 0, 4 do
        local qx, qy = i * frameW, 0
        table.insert(quads, love.graphics.newQuad(qx, qy, frameW, frameH, iw, ih))
        table.insert(bounds, computeFrameBounds(qx, qy))
      end
      -- Row 2: Explode (2 frames)
      for i = 0, 1 do
        local qx, qy = i * frameW, 16
        table.insert(quads, love.graphics.newQuad(qx, qy, frameW, frameH, iw, ih))
        table.insert(bounds, computeFrameBounds(qx, qy))
      end

      M.projectiles[name] = {
        image = img,
        imageData = idata,
        frameW = frameW,
        frameH = frameH,
        frames = 7,
        speed = 0.08,
        quads = quads,
        bounds = bounds,
        travelSpeed = 240,
        dmgMul = 1.0,
      }
      print(string.format('[assets] Loaded projectile %s from %s (%dx%d, frames=7)', name, used, iw, ih))
    else
      M.projectilesMeta[name] = { found = false, tried = candidates, used = used }
      print(string.format('[assets] Missing projectile sprite %s', name))
    end
  end
  -- Shadow Sorcerer Attack 2 (Skill: Dark Bullet)
  do
    local name = 'ShadowSorcererAttack2'
    local candidates = {
      'src/sprites/projectile/shadowsorcererattack2.png',
      'sprites/projectile/shadowsorcererattack2.png',
    }
    local img, used = tryLoad(candidates)
    if img then
      img:setFilter('nearest', 'nearest')
      local iw, ih = img:getWidth(), img:getHeight()
      local frameW, frameH = 32, 32
      local quads = {}
      local bounds = {}
      
      local ok, idata = pcall(love.image.newImageData, used)
      if not ok then idata = nil end
      local function computeFrameBounds(qx, qy)
        if not idata then return { x = 0, y = 0, w = frameW, h = frameH } end
        local minx, miny = frameW, frameH
        local maxx, maxy = -1, -1
        for y = 0, frameH - 1 do
          for x = 0, frameW - 1 do
            local px = qx + x
            local py = qy + y
            local _, _, _, a = idata:getPixel(px, py)
            if a and a > 0.05 then
              if x < minx then minx = x end
              if y < miny then miny = y end
              if x > maxx then maxx = x end
              if y > maxy then maxy = y end
            end
          end
        end
        if maxx < minx or maxy < miny then
          -- fully transparent, fallback to full frame
          return { x = 0, y = 0, w = frameW, h = frameH }
        end
        return { x = minx, y = miny, w = (maxx - minx + 1), h = (maxy - miny + 1) }
      end

      -- Row 1: Idle (3 frames)
      for i = 0, 2 do
        local qx, qy = i * frameW, 0
        table.insert(quads, love.graphics.newQuad(qx, qy, frameW, frameH, iw, ih))
        table.insert(bounds, computeFrameBounds(qx, qy))
      end
      -- Row 2: Gone (2 frames)
      for i = 0, 1 do
        local qx, qy = i * frameW, 32
        table.insert(quads, love.graphics.newQuad(qx, qy, frameW, frameH, iw, ih))
        table.insert(bounds, computeFrameBounds(qx, qy))
      end

      M.projectiles[name] = {
        image = img,
        imageData = idata,
        frameW = frameW,
        frameH = frameH,
        frames = 5,
        speed = 0.10,
        quads = quads,
        bounds = bounds,
        travelSpeed = 240,
        dmgMul = 1.0,
      }
      print(string.format('[assets] Loaded projectile %s from %s (%dx%d, frames=5)', name, used, iw, ih))
    else
      print('[assets] Missing projectile sprite ' .. name)
    end
  end

  -- Warlord Attack Effect (Skill Visual)
  loadProjectileSprite(
    'WarlordAttackEffect',
    {
      'src/sprites/projectile/warlordattack.png',
      'sprites/projectile/warlordattack.png',
    },
    4,
    0.08,
    { travelSpeed = 0, dmgMul = 0 }
  )

  -- Elf Knight Guardblade projectile (32x32, spawn 4f on row 1 + idle 4f on row 2)
  do
    local name = 'ElfKnightSword'
    local candidates = {
      'src/sprites/projectile/elfknightsword.png',
      'sprites/projectile/elfknightsword.png',
    }
    local img, used = tryLoad(candidates)
    if img then
      img:setFilter('nearest', 'nearest')
      local iw, ih = img:getWidth(), img:getHeight()
      local frameW, frameH = 32, 32
      local quads = {}
      local bounds = {}

      local ok, idata = pcall(love.image.newImageData, used)
      if not ok then idata = nil end
      local function computeFrameBounds(qx, qy)
        if not idata then return { x = 0, y = 0, w = frameW, h = frameH } end
        local minx, miny = frameW, frameH
        local maxx, maxy = -1, -1
        for y = 0, frameH - 1 do
          for x = 0, frameW - 1 do
            local _, _, _, a = idata:getPixel(qx + x, qy + y)
            if a and a > 0.05 then
              if x < minx then minx = x end
              if y < miny then miny = y end
              if x > maxx then maxx = x end
              if y > maxy then maxy = y end
            end
          end
        end
        if maxx < minx or maxy < miny then
          return { x = 0, y = 0, w = frameW, h = frameH }
        end
        return { x = minx, y = miny, w = maxx - minx + 1, h = maxy - miny + 1 }
      end

      for row = 0, 1 do
        for col = 0, 3 do
          local qx, qy = col * frameW, row * frameH
          table.insert(quads, love.graphics.newQuad(qx, qy, frameW, frameH, iw, ih))
          table.insert(bounds, computeFrameBounds(qx, qy))
        end
      end

      M.projectiles[name] = {
        image = img,
        imageData = idata,
        frameW = frameW,
        frameH = frameH,
        frames = 8,
        speed = 0.12,
        quads = quads,
        bounds = bounds,
        travelSpeed = 80,
        dmgMul = 1.0,
      }
      M.projectilesMeta[name] = { found = true, used = used, iw = iw, ih = ih, frameW = frameW, frameH = frameH }
      print(string.format('[assets] Loaded projectile %s from %s (%dx%d, frames=8)', name, used, iw, ih))
    else
      M.projectilesMeta[name] = { found = false, tried = candidates, used = used }
      print(string.format('[assets] Missing projectile sprite %s (tried like %s)', name, used))
    end
  end

  -- Darklord Skill Projectile (travels toward target; damage only on frame 2 handled in battlefield)
  loadProjectileSprite(
    'DarklordSpell',
    {
      'src/sprites/projectile/darklordspell.png',
      'sprites/projectile/darklordspell.png',
    },
    4, -- frames
    0.08, -- speed per frame (total ~0.32s)
    { travelSpeed = 240, dmgMul = 1.0 }
  )

  -- Dark Orb Crash (Darklord new skill) - Reusing DarklordSpell sprite
  loadProjectileSprite(
    'DarkOrbCrash',
    {
      'src/sprites/projectile/darklordspell.png',
      'sprites/projectile/darklordspell.png',
    },
    4, -- frames
    0.08, -- speed per frame
    { travelSpeed = 240, dmgMul = 1.0 }
  )

  -- Pirate King Storm Blade projectile (80x20 sprite, 4 frames at 20x20 each)
  -- Frame 1 shown while traveling; full 4-frame animation plays once on hit
  loadProjectileSprite(
    'StormBlade',
    {
      'src/sprites/projectile/stormblade.png',
      'sprites/projectile/stormblade.png',
    },
    4,    -- 4 frames
    0.12, -- seconds per frame (impact animation)
    { travelSpeed = 110, dmgMul = 1.30 }
  )

  -- Pirate Blade Wave projectile (64x16 sprite, 4 frames at 16x16 each)
  -- Frame 1 shown while traveling; full 4-frame animation plays once on hit
  loadProjectileSprite(
    'BladeWave',
    {
      'src/sprites/projectile/bladewave.png',
      'sprites/projectile/bladewave.png',
    },
    4,    -- 4 frames
    0.14, -- seconds per frame (slow impact animation)
    { travelSpeed = 200, dmgMul = 1.00 }
  )

  -- Frankenstein basic-attack blade wave (same sheet layout as BladeWave)
  loadProjectileSprite(
    'BladeWaveFrankenstein',
    {
      'src/sprites/projectile/bladewavefrankenstein.png',
      'sprites/projectile/bladewavefrankenstein.png',
    },
    4,    -- 4 frames
    0.14, -- seconds per frame (slow impact animation)
    { travelSpeed = 200, dmgMul = 1.00 }
  )

  -- Veteran (베테랑) Piercing Thrust projectile (64x16 sprite, 4 frames at 16x16 each)
  -- Frame 1 frozen while traveling; frames 2-4 play on hit then die
  loadProjectileSprite(
    'PiercingThrustProjectile',
    {
      'src/sprites/projectile/PiercingThrustProjectile.png',
      'sprites/projectile/PiercingThrustProjectile.png',
    },
    4,    -- 4 frames
    0.08, -- seconds per frame
    { travelSpeed = 150, dmgMul = 1.20 }
  )

  -- Spear Guard (창위병) DownStrike ground effect (32x32, 3 frames, ping-pong anim)
  loadProjectileSprite(
    'DownStrikeGround',
    {
      'src/sprites/projectile/DownStrikeprojectile.png',
      'sprites/projectile/DownStrikeprojectile.png',
    },
    3,    -- 3 frames
    0.10, -- seconds per frame
    { travelSpeed = 0, dmgMul = 1.0 }
  )

  -- General (장군) EarthCrush ground effect (48x32 per frame, 6 frames, one-shot anim)
  loadProjectileSprite(
    'EarthCrushProjectile',
    {
      'src/sprites/projectile/EarthCrushProjectile.png',
      'sprites/projectile/EarthCrushProjectile.png',
    },
    6,    -- 6 frames
    0.08, -- seconds per frame
    { travelSpeed = 0, dmgMul = 1.60 }
  )

  -- Longbowman (장궁병) arrow (humanarrow3.png, same spec as humanarrow)
  loadProjectileSprite(
    'HumanArrow3',
    {
      'src/sprites/projectile/humanarrow3.png',
      'sprites/projectile/humanarrow3.png',
    },
    2,    -- 2 frames
    0.10, -- seconds per frame
    { travelSpeed = 240, dmgMul = 1.0 }
  )

  -- Elf Archer (엘프 궁수) arrow
  loadProjectileSprite(
    'ElfArrow',
    {
      'src/sprites/projectile/elfarrow.png',
      'sprites/projectile/elfarrow.png',
    },
    2,    -- 2 frames (assume 2 frames like other arrows, or whatever it is)
    0.10, -- seconds per frame
    { travelSpeed = 240, dmgMul = 1.0 }
  )

  -- Elf Archer Shackle Arrow skill projectile (same layout as ElfArrow)
  loadProjectileSprite(
    'ElfArrowShackle',
    {
      'src/sprites/projectile/elfarrowShackle.png',
      'sprites/projectile/elfarrowShackle.png',
    },
    2,
    0.10,
    { travelSpeed = 240, dmgMul = 1.0 }
  )

  -- Ranger (레인저) bullet
  loadProjectileSprite(
    'RangerBullet',
    {
      'src/sprites/projectile/bullet.png',
      'sprites/projectile/bullet.png',
    },
    2,    -- same as elfarrow.png
    0.10,
    { travelSpeed = 300, dmgMul = 1.0 }
  )

  -- Crossbowman Multishot projectile (humanarrowmultishot.png, same spec as humanarrow)
  loadProjectileSprite(
    'TwinBolt',
    {
      'src/sprites/projectile/humanarrowmultishot.png',
      'sprites/projectile/humanarrowmultishot.png',
    },
    2,    -- 2 frames
    0.10, -- seconds per frame
    { travelSpeed = 240, dmgMul = 0.80 }
  )

  -- Longbowman TripleShot projectile (humanarrowtripleshot3.png)
  loadProjectileSprite(
    'TripleShot',
    {
      'src/sprites/projectile/humanarrowtripleshot3.png',
      'sprites/projectile/humanarrowtripleshot3.png',
    },
    2,    -- 2 frames
    0.10, -- seconds per frame
    { travelSpeed = 240, dmgMul = 1.00 }
  )

  -- Patroller Precision Shot projectile
  loadProjectileSprite(
    'PrecisionShot',
    {
      'src/sprites/projectile/humanarrowprecisionshot.png',
      'sprites/projectile/humanarrowprecisionshot.png',
    },
    2,    -- 2 frames
    0.10, -- seconds per frame
    { travelSpeed = 260, dmgMul = 1.80 }
  )

  -- Marksman Headshot projectile
  loadProjectileSprite(
    'Headshot',
    {
      'src/sprites/projectile/humanarrowheadshot.png',
      'sprites/projectile/humanarrowheadshot.png',
    },
    2,    -- 2 frames
    0.10, -- seconds per frame
    { travelSpeed = 280, dmgMul = 2.00 }
  )

  -- 대사제 (Grand Priest) basic attack projectile (healerprojectile.png, 5 frames, 16x16)
  -- Frame 1: launch, Frame 2: flight (looped), Frames 3-5: hit impact (played once then despawn)
  loadProjectileSprite(
    'HealerProjectile',
    {
      'src/sprites/projectile/healerprojectile.png',
      'sprites/projectile/healerprojectile.png',
    },
    5,    -- 5 frames
    0.10, -- seconds per frame
    { travelSpeed = 120, dmgMul = 1.0 }
  )

  -- 엘프기병 (Elf Cavalry) - MiniHorseMan Rank 3 HP03
  -- 03MiniHorseMan_hp03.png rows:
  -- 1 idle(4), 2 walk(6), 3 fly(4), 4 jump(3), 5 attack(7), 6 hit(2), 7 death(6)
  local elfCavalryAnimations = {
    idle    = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk    = { row = 2, frames = 6, speed = 0.10, loop = true },
    -- fly row 3 skipped
    jump    = { row = 4, frames = 3, speed = 0.12, loop = false },
    attack  = { row = 5, frames = 7, speed = 0.08, loop = false },
    hit     = { row = 6, frames = 2, speed = 0.12, loop = false },
    death   = { row = 7, frames = 6, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    'MiniHorseMan03_hp03',
    {
      'src/sprites/units/MiniHorseMan/03MiniHorseMan_hp03.png',
      'sprites/units/MiniHorseMan/03MiniHorseMan_hp03.png',
    },
    32, 32,
    elfCavalryAnimations
  )
  -- Korean display name
  loadUnitSprite(
    '엘프기병',
    {
      'src/sprites/units/MiniHorseMan/03MiniHorseMan_hp03.png',
      'sprites/units/MiniHorseMan/03MiniHorseMan_hp03.png',
    },
    32, 32,
    elfCavalryAnimations
  )
  -- Alias including English name
  loadUnitSprite(
    '엘프기병 (Elf Cavalry)',
    {
      'src/sprites/units/MiniHorseMan/03MiniHorseMan_hp03.png',
      'sprites/units/MiniHorseMan/03MiniHorseMan_hp03.png',
    },
    32, 32,
    elfCavalryAnimations
  )

  -- 엘프 중기병 (Elf Heavy Cavalry)
  -- Sprite sheet: 03MiniHorseMan_02_01.png
  -- 1 idle(4), 2 walk(6), 3 fly(4), 4 jump(3), 5 attack(7), 6 hit(2), 7 death(6)
  local elfHeavyCavalryAnimations = {
    idle   = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk   = { row = 2, frames = 6, speed = 0.10, loop = true },
    fly    = { row = 3, frames = 4, speed = 0.12, loop = true },
    jump   = { row = 4, frames = 3, speed = 0.12, loop = false },
    attack = { row = 5, frames = 7, speed = 0.08, loop = false },
    hit    = { row = 6, frames = 2, speed = 0.12, loop = false },
    death  = { row = 7, frames = 6, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '엘프 중기병',
    {
      'src/sprites/units/MiniHorseMan/03MiniHorseMan_02_01.png',
      'sprites/units/MiniHorseMan/03MiniHorseMan_02_01.png',
    },
    32, 32,
    elfHeavyCavalryAnimations
  )

  -- 무법 기병 (Outlaw Cavalry)
  -- Sprite sheet: 03MiniHorseMan_02_01.png
  -- Rows: 1 idle(4), 2 walk(6), 3 jump(3), 4 attack(7), 5 hit(2), 6 death(5)
  local outlawCavalryAnimations = {
    idle   = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk   = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump   = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack = { row = 4, frames = 7, speed = 0.08, loop = false },
    hit    = { row = 5, frames = 2, speed = 0.12, loop = false },
    death  = { row = 6, frames = 5, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '무법 기병',
    {
      'src/sprites/units/HorseMan/01Normal/03MiniHorseMan_02_01.png',
      'sprites/units/HorseMan/01Normal/03MiniHorseMan_02_01.png',
    },
    32, 32,
    outlawCavalryAnimations
  )

  -- 해골 중기병 (Skull Heavy Cavalry)
  -- Sprite sheet: 03MiniHorseMan_02_02.png
  -- 1 idle(4), 2 walk(6), 3 jump(3), 4 attack(9), 5 hit(2), 6 death(9)
  local skullHeavyCavalryAnimations = {
    idle   = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk   = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump   = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack = { row = 4, frames = 9, speed = 0.08, loop = false },
    hit    = { row = 5, frames = 2, speed = 0.12, loop = false },
    death  = { row = 6, frames = 9, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '해골 중기병',
    {
      'src/sprites/units/MiniHorseMan/03MiniHorseMan_02_02.png',
      'sprites/units/MiniHorseMan/03MiniHorseMan_02_02.png',
    },
    32, 32,
    skullHeavyCavalryAnimations
  )

  -- 워베어 (Warbear)
  -- Sprite sheet: 03MiniHorseMan_01_02.png
  -- 1 idle(4), 2 walk(6), 3 jump(3), 4 attack(5), 5 attack2(6), 6 hit(2), 7 death(4)
  local warbearAnimations = {
    idle    = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk    = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump    = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack  = { row = 4, frames = 5, speed = 0.08, loop = false },
    attack2 = { row = 5, frames = 6, speed = 0.08, loop = false },
    hit     = { row = 6, frames = 2, speed = 0.12, loop = false },
    death   = { row = 7, frames = 4, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    '워베어',
    {
      'src/sprites/units/MiniHorseMan/03MiniHorseMan_01_02.png',
      'sprites/units/MiniHorseMan/03MiniHorseMan_01_02.png',
    },
    32, 32,
    warbearAnimations
  )

  -- 흑표범 (Black Panther) - MiniPanther
  -- 1 idle(4), 2 walk(6), 3 jump(3), 4 attack(7), 5 attack2(7), 6 hit(2), 7 death(4)
  local blackPantherAnimations = {
    idle    = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk    = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump    = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack  = { row = 4, frames = 7, speed = 0.08, loop = false },
    attack2 = { row = 5, frames = 7, speed = 0.08, loop = false },
    hit     = { row = 6, frames = 2, speed = 0.15, loop = false },
    death   = { row = 7, frames = 4, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    'MiniPanther',
    {
      'src/sprites/units/Summons/MiniPanther.png',
      'sprites/units/Summons/MiniPanther.png',
    },
    40, 32,
    blackPantherAnimations
  )
  loadUnitSprite(
    '흑표범 (Black Panther)',
    {
      'src/sprites/units/Summons/MiniPanther.png',
      'sprites/units/Summons/MiniPanther.png',
    },
    40, 32,
    blackPantherAnimations
  )

  -- Boar summon
  -- 1 idle(4), 2 walk(4), 3 jump(3), 4 attack(5), 5 hit(2), 6 death(4)
  local boarAnimations = {
    idle   = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk   = { row = 2, frames = 4, speed = 0.10, loop = true },
    jump   = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack = { row = 4, frames = 5, speed = 0.08, loop = false },
    hit    = { row = 5, frames = 2, speed = 0.12, loop = false },
    death  = { row = 6, frames = 4, speed = 0.15, loop = false },
  }
  local boarPaths = {
    'src/sprites/units/Summons/Boar.png',
    'sprites/units/Summons/Boar.png',
  }
  loadUnitSprite('Boar', boarPaths, 32, 32, boarAnimations)
  loadUnitSprite('멧돼지 (Boar.png)', boarPaths, 32, 32, boarAnimations)

  -- Bear summon
  -- 1 idle(4), 2 walk(6), 3 jump(3), 4 attack2(6), 5 attack(5), 6 attack3(10), 7 hit(2), 8 death(4)
  local bearAnimations = {
    idle    = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk    = { row = 2, frames = 6, speed = 0.10, loop = true },
    jump    = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack2 = { row = 4, frames = 6, speed = 0.08, loop = false },
    attack  = { row = 5, frames = 5, speed = 0.08, loop = false },
    attack3 = { row = 6, frames = 10, speed = 0.06, loop = false },
    hit     = { row = 7, frames = 2, speed = 0.12, loop = false },
    death   = { row = 8, frames = 4, speed = 0.15, loop = false },
  }
  local bearPaths = {
    'src/sprites/units/Summons/Bear.png',
    'sprites/units/Summons/Bear.png',
  }
  loadUnitSprite('Bear', bearPaths, 32, 32, bearAnimations)
  loadUnitSprite('곰 (Bear)', bearPaths, 32, 32, bearAnimations)

  -- MiniColossus (Colossus)
  local colossusAnimations = {
    idle    = { row = 1, frames = 4, speed = 0.15, loop = true },
    walk    = { row = 2, frames = 8, speed = 0.10, loop = true },
    jump    = { row = 3, frames = 3, speed = 0.12, loop = false },
    attack  = { row = 4, frames = 10, speed = 0.06, loop = false },
    attack2 = { row = 5, frames = 17, speed = 0.06, loop = false },
    hit     = { row = 6, frames = 2, speed = 0.15, loop = false },
    death   = { row = 7, frames = 5, speed = 0.15, loop = false },
  }
  loadUnitSprite(
    'MiniColossus',
    {
      'src/sprites/units/Summons/MiniColossus.png',
      'sprites/units/Summons/MiniColossus.png',
    },
    40, 32,
    colossusAnimations
  )
  loadUnitSprite(
    '거신 (Colossus)',
    {
      'src/sprites/units/Summons/MiniColossus.png',
      'sprites/units/Summons/MiniColossus.png',
    },
    40, 32,
    colossusAnimations
  )

  -- Explosion Sprite (13 frames, 80x48)
  loadProjectileSprite(
    'ExplosionEffect',
    {
      'src/sprites/projectile/explosioneffect2.png',
      'sprites/projectile/explosioneffect2.png'
    },
    13,
    0.045, 
    {}
  )

  -- Audio
  M.audio = {}
  M.audioBaseGain = {}
  if love and love.filesystem and love.filesystem.getInfo and love.filesystem.getInfo('web.flag', 'file') then
    print('[assets] Web build: skipping audio preload')
    if restoreNewImageData then restoreNewImageData() end
    return M
  end
  -- Per-SFX normalization (linear gain). Adjust to keep SFX consistent.
  -- NOTE: Values can exceed 1.0 for amplification.
  local sfxGain = {
    _default = 1.3,
    paperHover = 3.9,
    buttonHover = 2.5,
    buttonClick = 2.5,
    woodDrop = 1.3,
    woodDropUp = 1.3,
    battleStart = 0.6,
    leverSound = 1.1,
    rolling = 0.9,
    reelStop = 1.3,
    win = 1.2,
    winrare = 1.2,
    winlegend = 1.1,
    winprism = 1.1,
    unitEntering = 0.8,
    unitHover = 1.6,
    unitLift = 2.6,
    holyRay = 0.4,
    statUp = 1.3,
    slashAttackSword1 = 1.3,
    hitMetalFlesh = 0.7,
    slashAttackArcher1 = 1.3,
    battleVictory = 0.4,
    battleDefeat = 0.3,
    stoneSlotMod = 1.5,
    unitClassUp = 0.55,
    unitAbsorption = 0.7,
  }
  -- Data-level amplification (pre-gain) for very quiet files.
  -- This changes the actual waveform, not just the Source volume.
  local sfxDataGain = {
    _default = 1.0,
    stoneSlotMod = 1.5,
    paperHover = 3.0,
    buttonHover = 3.0,
    buttonClick = 3.0,
    woodDrop = 1.0,
    woodDropUp = 1.0,
    battleStart = 1.0,
    leverSound = 1.5,
    rolling = 1.65,
    reelStop = 1.45,
    win = 0.85,
    winrare = 0.8,
    winlegend = 0.7,
    winprism = 0.7,
    unitEntering = 1.1,
    unitHover = 1.5,
    unitLift = 3.6,
    holyRay = 1.0,
    statUp = 1.0,
    slashAttackSword1 = 1.0,
    hitMetalFlesh = 1.0,
    slashAttackArcher1 = 1.0,
  }
  local function applySampleGain(data, gain)
    if not (data and gain) or gain == 1.0 then return data end
    local samples = data:getSampleCount()
    local channels = data:getChannelCount()
    for i = 0, samples - 1 do
      for c = 1, channels do
        local v = data:getSample(i, c)
        v = math.max(-1, math.min(1, v * gain))
        data:setSample(i, c, v)
      end
    end
    return data
  end
  local function trimSoundData(data, maxSec)
    if not (data and maxSec) then return data end
    local rate = data:getSampleRate()
    local channels = data:getChannelCount()
    local bits = data:getBitDepth()
    local maxSamples = math.max(1, math.floor(rate * maxSec))
    local total = data:getSampleCount()
    if maxSamples >= total then return data end
    local out = love.sound.newSoundData(maxSamples, rate, bits, channels)
    for i = 0, maxSamples - 1 do
      for c = 1, channels do
        out:setSample(i, c, data:getSample(i, c))
      end
    end
    return out
  end
  local function loadStaticSource(path, dataGain)
    if love.sound and love.sound.newSoundData then
      local ok, data = pcall(love.sound.newSoundData, path)
      if ok and data then
        applySampleGain(data, dataGain)
        local ok2, src = pcall(love.audio.newSource, data, 'static')
        if ok2 and src then return src end
      end
    end
    local ok3, src = pcall(love.audio.newSource, path, 'static')
    if ok3 and src then return src end
    return nil
  end
  local function loadStaticSourceTrimmed(path, dataGain, maxSec)
    if love.sound and love.sound.newSoundData then
      local ok, data = pcall(love.sound.newSoundData, path)
      if ok and data then
        data = trimSoundData(data, maxSec)
        applySampleGain(data, dataGain)
        local ok2, src = pcall(love.audio.newSource, data, 'static')
        if ok2 and src then return src end
      end
    end
    local ok3, src = pcall(love.audio.newSource, path, 'static')
    if ok3 and src then return src end
    return nil
  end
  local function applySfxGain(key, src)
    if not (src and src.setVolume) then return end
    local gain = sfxGain[key]
    if gain == nil then gain = sfxGain._default or 1.0 end
    M.audioBaseGain[key] = gain
    src:setVolume(gain)
  end
  local function loadSfx(key, path, fallback)
    local dg = sfxDataGain[key]
    if dg == nil then dg = sfxDataGain._default or 1.0 end
    local src = loadStaticSource(path, dg)
    if (not src) and fallback then
      src = loadStaticSource(fallback, dg)
      if src then path = fallback end
    end
    if src then
      M.audio[key] = src
      applySfxGain(key, src)
      print('[assets] Loaded audio ' .. key .. ' from ' .. path)
    else
      print('[assets] Failed to load audio ' .. key)
    end
  end
  local function loadSfxTrimmed(key, path, fallback, maxSec)
    local dg = sfxDataGain[key]
    if dg == nil then dg = sfxDataGain._default or 1.0 end
    local src = loadStaticSourceTrimmed(path, dg, maxSec)
    if (not src) and fallback then
      src = loadStaticSourceTrimmed(fallback, dg, maxSec)
      if src then path = fallback end
    end
    if src then
      M.audio[key] = src
      applySfxGain(key, src)
      print('[assets] Loaded audio ' .. key .. ' from ' .. path)
    else
      print('[assets] Failed to load audio ' .. key)
    end
  end
  loadSfx('paperHover', 'src/audio/ui/paperhover.wav', 'audio/ui/paperhover.wav')

  loadSfx('buttonHover', 'src/audio/ui/buttonhover1.wav', 'audio/ui/buttonhover1.wav')

  loadSfx('buttonClick', 'src/audio/ui/buttonclick1.wav', 'audio/ui/buttonclick1.wav')

  loadSfx('woodDrop', 'src/audio/ui/wooddrop.wav', 'audio/ui/wooddrop.wav')

  loadSfxTrimmed('woodDropUp', 'src/audio/ui/wooddrop.wav', 'audio/ui/wooddrop.wav', 0.30)

  loadSfx('risingHeavyHit', 'src/audio/ui/risingheavyhit.wav', 'audio/ui/risingheavyhit.wav')

  loadSfx('battleStart', 'src/audio/ui/battlestart.mp3', 'audio/ui/battlestart.mp3')

  loadSfx('leverSound', 'src/audio/slotmachine/leversound.wav', 'audio/slotmachine/leversound.wav')

  loadSfx('rolling', 'src/audio/slotmachine/rolling.wav', 'audio/slotmachine/rolling.wav')

  loadSfx('reelStop', 'src/audio/slotmachine/reelstop.wav', 'audio/slotmachine/reelstop.wav')

  loadSfx('win', 'src/audio/slotmachine/win.wav', 'audio/slotmachine/win.wav')

  loadSfx('winrare', 'src/audio/slotmachine/winrare.wav', 'audio/slotmachine/winrare.wav')

  loadSfx('winlegend', 'src/audio/slotmachine/winlegend.wav', 'audio/slotmachine/winlegend.wav')

  loadSfx('winprism', 'src/audio/slotmachine/winprism.wav', 'audio/slotmachine/winprism.wav')

  loadSfx('unitEntering', 'src/audio/battlefield/footstep/unitentering.wav', 'audio/battlefield/footstep/unitentering.wav')

  loadSfx('rainbow', 'src/audio/battlefield/footstep/rainbow.wav', 'audio/battlefield/footstep/rainbow.wav')

  loadSfx('unitHover', 'src/audio/battlefield/units/unithover.wav', 'audio/battlefield/units/unithover.wav')

  loadSfx('unitLift', 'src/audio/battlefield/footstep/drop.ogg', 'audio/battlefield/footstep/drop.ogg')

  loadSfx('holyRay', 'src/audio/battlefield/units/holy.wav', 'audio/battlefield/units/holy.wav')

  loadSfx('unitAbsorption', 'src/audio/battlefield/units/unitabsorbption.wav', 'audio/battlefield/units/unitabsorbption.wav')

  loadSfx('unitClassUp', 'src/audio/battlefield/units/unitclassup.wav', 'audio/battlefield/units/unitclassup.wav')

  loadSfx('statUp', 'src/audio/battlefield/units/stateup.wav', 'audio/battlefield/units/stateup.wav')

  loadSfx('slashAttackSword1', 'src/audio/battlefield/attacks/slashattack/Slash_Attack_Sword_1.wav',
    'audio/battlefield/attacks/slashattack/Slash_Attack_Sword_1.wav')

  loadSfx('hitMetalFlesh', 'src/audio/battlefield/attacks/hit/Hit_Metal_on_leather.wav',
    'audio/battlefield/attacks/hit/Hit_Metal_on_leather.wav')

  loadSfx('slashAttackArcher1', 'src/audio/battlefield/attacks/slashattack/Slash_Attack_Archer_1.wav',
    'audio/battlefield/attacks/slashattack/Slash_Attack_Archer_1.wav')

  loadSfx('battleVictory', 'src/audio/battlefield/footstep/victory.wav', 'audio/battlefield/footstep/victory.wav')

  loadSfx('battleDefeat', 'src/audio/battlefield/footstep/defeat.wav', 'audio/battlefield/footstep/defeat.wav')

  loadSfx('stoneSlotMod', 'src/audio/slotmachine/stoneslotmod.wav', 'audio/slotmachine/stoneslotmod.wav')

  -- Load custom procedural win sounds
  local okProc, procAudio = pcall(require, 'src.audio.procedural_audio')
  if okProc and procAudio and procAudio.loadProceduralAudio then
    procAudio.loadProceduralAudio(M.audio)
  end

  if restoreNewImageData then restoreNewImageData() end
  return M
end

return M
