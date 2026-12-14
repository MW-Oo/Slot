local M = {}

local cache = {}

local function clamp01(v)
  if v < 0 then return 0 end
  if v > 1 then return 1 end
  return v
end

local function buildShadowImage(w, h, power)
  local id = love.image.newImageData(w, h)
  local cx = (w - 1) * 0.5
  local cy = (h - 1) * 0.62 -- slight bottom bias
  local rx = math.max(1, (w - 2) * 0.5)
  local ry = math.max(1, (h - 2) * 0.5)
  local p = power or 2.0 -- Default to ellipse-like shape to avoid square shadows
  
  for y = 0, h - 1 do
    for x = 0, w - 1 do
      local nx = (x - cx) / rx
      local ny = (y - cy) / ry
      -- Exponent > 2.0 flattens the top/bottom slightly so ends aren't pointy
      local d = math.pow(math.abs(nx), p) + math.pow(math.abs(ny), p)
      local alpha = 0
      if y < h - 1 and d <= 1.0 then
        alpha = 0.36
      end
      id:setPixel(x, y, 0, 0, 0, alpha)
    end
  end
  local img = love.graphics.newImage(id)

  img:setFilter('nearest', 'nearest')
  return img
end

local function normalizedKey(w, h, power)
  return tostring(w) .. "x" .. tostring(h) .. "p" .. tostring(power or 2.0)
end

function M.get(widthPixels, heightPixels, power)
  widthPixels = math.max(1, math.floor(widthPixels or 1))
  heightPixels = math.max(1, math.floor(heightPixels or 1))
  local key = normalizedKey(widthPixels, heightPixels, power)
  local img = cache[key]
  if not img then
    img = buildShadowImage(widthPixels, heightPixels, power)
    cache[key] = img
  end
  return img, widthPixels, heightPixels
end

-- Draw anchored bottom-center at (cx, yBottom) using sprite pixel scale.
function M.draw(cx, yBottom, widthPixels, heightPixels, pixelScale, strength, color, power)
  if not pixelScale or pixelScale <= 0 then return end
  local img, w, h = M.get(widthPixels, heightPixels, power)
  if not img then return end
  strength = clamp01(strength or 1)
  -- Ensure shadows render correctly even if caller left blend mode as 'add'.
  -- (Black shadows are invisible under additive blending.)
  local oldBlend, oldAlpha = love.graphics.getBlendMode()
  love.graphics.setBlendMode('alpha')
  local r, g, b = 1, 1, 1
  if color and type(color) == 'table' then
    r = color[1] or 1
    g = color[2] or 1
    b = color[3] or 1
  end
  love.graphics.setColor(r, g, b, strength)
  love.graphics.draw(
    img,
    math.floor(cx + 0.5),
    math.floor(yBottom + 0.5),
    0,
    pixelScale,
    pixelScale,
    w / 2,
    h
  )
  love.graphics.setColor(1, 1, 1, 1)
  if oldBlend then
    love.graphics.setBlendMode(oldBlend, oldAlpha)
  end
end

return M
