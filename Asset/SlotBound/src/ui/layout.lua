local M = {}

function M.compute(ui)
  local W, H = ui.virtual.W, ui.virtual.H
  local margin = ui.margin
  local topPad = math.floor(8 * ui.scale)
  local bottomPad = math.floor(8 * ui.scale)

  -- Make the slot (left) panel narrower and a bit shorter
  local leftW = math.floor(W * 0.35)
  -- Nudge the slot panel further left than the global margin (increase amount)
  local leftNudge = math.floor(14 * ui.scale)
  local leftX, leftY = math.max(0, margin - leftNudge), margin + topPad + math.floor(10 * ui.scale)
  local leftH = H - (margin + topPad + bottomPad) - math.floor(20 * ui.scale)
  -- Battlefield (right) panel takes more vertical space
  -- Shift the battlefield area left and up to align with mainbackground frame (increased)
  local rightOffsetX = -math.floor(24 * ui.scale)
  local rightOffsetY = -math.floor(30 * ui.scale)
  local rightX = leftX + leftW + margin + rightOffsetX
  -- Lower the battlefield panel more on screen
  local rightY = margin + math.floor(56 * ui.scale) + rightOffsetY
  local rightW = 380
  local rightH = 260

  local s = ui.slot
  -- Treat grid rect as content area; gutters are visually implied by reel dividers
  local gridW = s.cols * s.cellSize + (s.cols-1) * math.floor(s.gutter*0.25)
  local gridH = s.rows * s.cellSize + (s.rows-1) * math.floor(s.gutter*0.25)
  -- Smaller panel min sizes so the GUI frame behind the slot also shrinks
  local minPanelW = math.floor(220 * ui.scale)
  local minPanelH = math.floor(200 * ui.scale)
  local panelW = math.max(gridW + s.panelPad*2, minPanelW)
  local panelH = math.max(gridH + s.panelPad*2 + math.floor(36 * ui.scale), minPanelH)

  local slotPanelX = leftX + math.floor((leftW - panelW) * 0.5)
  local slotPanelY = leftY + math.floor((leftH - panelH) * 0.5)

  local gridX = slotPanelX + s.panelPad + math.floor((panelW - s.panelPad*2 - gridW)/2) + (s.bgOffsetX or 0) + (s.bgAnimX or 0)
  local gridY = slotPanelY + s.panelPad + math.floor(40 * ui.scale * s.scale) + (s.bgOffsetY or 0) + (s.bgAnimY or 0)

  local bw = math.floor(96 * ui.scale)
  local bh = math.floor(28 * ui.scale)
  local bx = slotPanelX + math.floor((panelW - bw) / 2)
  local by = slotPanelY + panelH - bh - math.floor(12 * ui.scale)

  return {
    screen = {W=W, H=H},
    left = {x=leftX, y=leftY, w=leftW, h=leftH},
    right = {x=rightX, y=rightY, w=rightW, h=rightH},
    slotPanel = {x=slotPanelX, y=slotPanelY, w=panelW, h=panelH},
    grid = {x=gridX, y=gridY, w=gridW, h=gridH},
    spinBtn = {x=bx, y=by, w=bw, h=bh},
    nudgeBtns = (function()
      local btns = {}
      -- Nudge buttons must be pixel-crisp: force integer scale for this sprite.
      local iscale = math.max(1, math.floor((ui.scale or 1) + 0.5))
      local cfg = (ui and ui.nudgeButtons) or {}
      local ox = (tonumber(cfg.offsetX or 0) or 0) * iscale
      local oy = (tonumber(cfg.offsetY or 0) or 0) * iscale
      local gap = (tonumber(cfg.gapAboveSpin or 3) or 3) * iscale
      local bw = 39 * iscale
      local bh = 28 * iscale
      local colW = gridW / s.cols
      for i = 1, s.cols do
        local cx = gridX + (i - 0.5) * colW
        local bx = math.floor(cx - bw / 2 + ox)
        -- Place above the spin button; allow config to fine-tune.
        local btnY = math.floor(((by - bh) - gap) + oy)
        table.insert(btns, { x = bx, y = btnY, w = bw, h = bh })
      end
      return btns
    end)(),
    -- Start Battle button at top-center of screen, above panels
    startBtn = (function()
      local w = math.floor(130 * ui.scale)
      local h = math.floor(28 * ui.scale)
      local x = math.floor((W - w) / 2)
      local y = margin + math.floor(8 * ui.scale)
      return { x=x, y=y, w=w, h=h }
    end)()
  }
end

return M
