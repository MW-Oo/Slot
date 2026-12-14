local M = {}
local constants = require('src.data.constants')
local questMod = require('src.game.quest')

local symbols = { 'W', 'A', 'S', 'M', 'H', 'D' }
local JOKER = 'Joker'
-- Force-win probability accessor (read dynamically from constants each spin)
local function getForceWinProb()
  return (constants and constants.slot and constants.slot.forceWinProb) or 0.0
end

local function randBaseSymbol()
  -- Weighted random using constants.slot.symbolWeights; supports W/A/S/M
  local weights = (constants and constants.slot and constants.slot.symbolWeights) or {}
  local choices = {}
  local sum = 0
  -- Preserve symbol order for stability
  for _, key in ipairs(symbols) do
    local w = tonumber(weights[key] or 0) or 0
    if w > 0 then
      table.insert(choices, { key = key, w = w })
      sum = sum + w
    end
  end
  if sum <= 1e-12 or #choices == 0 then
    -- fallback: equal among known symbols
    return symbols[love.math.random(#symbols)]
  end
  local r = love.math.random() * sum
  for i=1,#choices do
    local it = choices[i]
    if r < it.w then return it.key end
    r = r - it.w
  end
  return choices[#choices].key
end

local function randSymbol(jokerChance)
  jokerChance = math.max(0, math.min(0.05, tonumber(jokerChance or 0) or 0))
  if jokerChance > 0 and love.math.random() < jokerChance then
    return JOKER
  end
  return randBaseSymbol()
end

local function resolveLineSymbol(a, b, c)
  if not a or not b or not c then return nil end
  if a == 'Blank' or b == 'Blank' or c == 'Blank' then return nil end
  local base = nil
  local jokerCount = 0
  for _, sym in ipairs({ a, b, c }) do
    if sym == JOKER or sym == 'J' then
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

local function buildPattern(len)
  local t = {}
  for i=1,len do t[i] = randSymbol() end
  return t
end

function M.new(ui)
  local state = {
    grid = nil,
    ui = ui,
    spin = { active=false, t=0, started=false },
    reels = {}, -- per column
    stopTimes = {0.6, 0.9, 1.2}, -- left to right
    result = { checked=false, won=false, winningLines=nil, symbol=nil, awarded=false, highlightActive=false, ht=0, hd=0.35, fxStarted=false },
    onWin = nil, -- callback(result) -> optional spawn logic
    onSpinEnd = nil, -- callback(result) -> notify end of spin
    onNudgeComplete = nil, -- callback(result, hasNewWin) -> notify nudge resolution
    reelStopSfx = nil, -- sound played when each reel stops
    -- One-shot flag to force a winning line on the next spin (used by onboarding guarantee)
    forceWinOnce = false,
    -- Sandbox: one-shot override to force exactly N winning lines (0..5) on the next spin
    -- When set to a number, buildResultGrid() will attempt to construct a 3x3 outcome
    -- that yields exactly that many winning lines under evaluateWin(). Resets after use.
    sandboxNextWinLines = nil,
    -- Sandbox: optional symbol to use for the forced winning lines when sandboxNextWinLines is set
    -- When nil, a random symbol will be used. When set to 'W','A','S','M','H','D', all selected lines
    -- will use that symbol for the next overridden grid (persistent until changed).
    sandboxNextWinSymbol = nil,
  }

  -- Build (but do not apply) a final grid for this spin; apply only after reels stop
  function state:buildResultGrid()
    local jokerChance = (self._coreSpinMods and tonumber(self._coreSpinMods.jokerChance or 0)) or 0
    jokerChance = math.max(0, math.min(0.05, jokerChance))
    local function newEmptyGrid()
      local g = {}
      for r=1,self.ui.slot.rows do
        g[r] = {}
      end
      return g
    end

    -- Helper: evaluate number of wins for a grid (rows/cols fixed at 3)
    local function countWins(g)
      local lines = {
        { {1,1}, {1,2}, {1,3} },
        { {2,1}, {2,2}, {2,3} },
        { {3,1}, {3,2}, {3,3} },
        { {1,1}, {2,2}, {3,3} },
        { {1,3}, {2,2}, {3,1} },
        { {1,1}, {2,1}, {3,1} },
        { {1,2}, {2,2}, {3,2} },
        { {1,3}, {2,3}, {3,3} },
      }
      local n = 0
      for _, L in ipairs(lines) do
        local a = g[L[1][1]][L[1][2]]
        local b = g[L[2][1]][L[2][2]]
        local c = g[L[3][1]][L[3][2]]
        if resolveLineSymbol(a, b, c) then n = n + 1 end
      end
      return n
    end

    -- Attempt to build a grid with exactly K winning lines (K in 0..5)
    local function buildGridWithExactWins(K)
      K = math.max(0, math.min(5, math.floor(tonumber(K or 0) or 0)))
      local lines = {
        { {1,1}, {1,2}, {1,3} },
        { {2,1}, {2,2}, {2,3} },
        { {3,1}, {3,2}, {3,3} },
        { {1,1}, {2,2}, {3,3} },
        { {1,3}, {2,2}, {3,1} },
        { {1,1}, {2,1}, {3,1} },
        { {1,2}, {2,2}, {3,2} },
        { {1,3}, {2,3}, {3,3} },
      }
      -- When K==0, just ensure no wins by fixing any accidental 3-in-a-row
      if K == 0 then
        local g = newEmptyGrid()
        -- random fill
        for r=1,3 do for c=1,3 do g[r][c] = randSymbol(jokerChance) end end
        -- break accidental wins with limited attempts
        for _=1,10 do
          local n = countWins(g)
          if n == 0 then break end
          -- find first winning line and flip one cell
          for _, L in ipairs(lines) do
            local a = g[L[1][1]][L[1][2]]
            local b = g[L[2][1]][L[2][2]]
            local c = g[L[3][1]][L[3][2]]
            if resolveLineSymbol(a, b, c) then
              local pick = love.math.random(1,3)
              local cell = L[pick]
              -- change symbol to a different one
              local s = a
              local newS = s
              local tries = 0
              while newS == s and tries < 5 do newS = randSymbol(jokerChance); tries = tries + 1 end
              g[cell[1]][cell[2]] = newS
              break
            end
          end
        end
        return g
      end

      -- For K>0, choose K lines with constraint: each non-selected line must have at least one cell NOT covered by the selected union
      local idx = {1,2,3,4,5}
      local function shuffled(t)
        local a = {}
        for i=1,#t do a[i] = t[i] end
        for i=#a,2,-1 do
          local j = love.math.random(1,i)
          a[i], a[j] = a[j], a[i]
        end
        return a
      end
      local chosen
      for _=1,40 do
        -- pick first K from a shuffled list
        local sh = shuffled(idx)
        local pick = {}
        for i=1,K do pick[sh[i]] = true end
        -- build coverage set
        local covered = {}
        for r=1,3 do covered[r] = {} end
        for i=1,5 do
          if pick[i] then
            for _, rc in ipairs(lines[i]) do covered[rc[1]][rc[2]] = true end
          end
        end
        -- verify constraint
        local ok = true
        for i=1,5 do
          if not pick[i] then
            local full = true
            for _, rc in ipairs(lines[i]) do
              if not covered[rc[1]][rc[2]] then full = false; break end
            end
            if full then ok = false; break end
          end
        end
        if ok then chosen = pick; break end
      end
      if not chosen then
        -- fallback: pick arbitrary first K
        chosen = {}
        for i=1,K do chosen[i] = true end
      end

      local g = newEmptyGrid()
  -- pick a common symbol for selected lines (sandbox-selected symbol when provided)
      local S = self.sandboxNextWinSymbol or randBaseSymbol()
      -- helper: random symbol not equal to X
      local function randNot(x)
        local s = randSymbol(jokerChance)
        local guard = 0
        while s == x and guard < 10 do s = randSymbol(jokerChance); guard = guard + 1 end
        return s
      end
      -- prefill with symbols != S to avoid accidental S-lines
      for r=1,3 do for c=1,3 do g[r][c] = randNot(S) end end
      -- enforce selected lines with symbol S
      for i=1,5 do if chosen[i] then for _, rc in ipairs(lines[i]) do g[rc[1]][rc[2]] = S end end end
      -- cleanup: for each non-selected line, if it's a win, break it by changing a non-covered cell
      for i=1,5 do
        if not chosen[i] then
          local L = lines[i]
          local a, b, c = g[L[1][1]][L[1][2]], g[L[2][1]][L[2][2]], g[L[3][1]][L[3][2]]
          if resolveLineSymbol(a, b, c) then
            -- find a cell not part of any selected line coverage (ideally), else any cell in L that isn't center-overlap-only
            local changed = false
            for j=1,3 do
              local rr, cc = L[j][1], L[j][2]
              -- cell is modifiable if NOT in any selected line cell
              local covered = false
              for k=1,5 do
                if chosen[k] then
                  for _, rc2 in ipairs(lines[k]) do
                    if rc2[1] == rr and rc2[2] == cc then covered = true; break end
                  end
                end
                if covered then break end
              end
              if not covered then
                local cur = g[rr][cc]
                local newS = cur
                local tries = 0
                while newS == cur or newS == S do newS = randSymbol(jokerChance); tries = tries + 1; if tries > 10 then break end end
                g[rr][cc] = newS
                changed = true
                break
              end
            end
            -- if all cells were covered (rare/impossible for selected sets we accept), try flipping the first cell to non-S
            if not changed then
              local rr, cc = L[1][1], L[1][2]
              local cur = g[rr][cc]
              local newS = cur
              local tries = 0
              while newS == cur or newS == S do newS = randSymbol(jokerChance); tries = tries + 1; if tries > 10 then break end end
              g[rr][cc] = newS
            end
          end
        end
      end
      -- Final safety: in case unavoidable overlaps created extra wins, do a couple of repair passes
      for _=1,5 do
        local n = countWins(g)
        if n == K then break end
        if n > K then
          -- break an extra winning line by flipping a non-selected cell on it
          for i2=1,5 do
            local L = lines[i2]
            local a, b, c = g[L[1][1]][L[1][2]], g[L[2][1]][L[2][2]], g[L[3][1]][L[3][2]]
            if resolveLineSymbol(a, b, c) then
              -- flip one cell that is not part of any selected coverage if possible
              local flipped = false
              for j=1,3 do
                local rr, cc = L[j][1], L[j][2]
                local isCovered = false
                for k=1,5 do
                  if chosen[k] then
                    for _, rc2 in ipairs(lines[k]) do
                      if rc2[1] == rr and rc2[2] == cc then isCovered = true; break end
                    end
                  end
                  if isCovered then break end
                end
                if not isCovered then
                  local cur = g[rr][cc]
                  local newS = cur
                  local tries = 0
                  while newS == cur or newS == S do newS = randSymbol(jokerChance); tries = tries + 1; if tries > 10 then break end end
                  g[rr][cc] = newS
                  flipped = true
                  break
                end
              end
              if flipped then break end
            end
          end
        elseif n < K then
          -- try to add a winning line by enforcing one of the selected lines again (already enforced) -> fallback: convert an unselected line to S
          for i2=1,5 do
            local L = lines[i2]
            local a, b, c = g[L[1][1]][L[1][2]], g[L[2][1]][L[2][2]], g[L[3][1]][L[3][2]]
            if not resolveLineSymbol(a, b, c) then
              -- if this line is selected, force S; else skip to avoid exceeding K
              if chosen[i2] then
                for j=1,3 do local rr, cc = L[j][1], L[j][2]; g[rr][cc] = S end
                break
              end
            end
          end
        end
      end
      return g
    end

    -- If sandbox override present, build grid accordingly and clear override (one-shot)
    if type(self.sandboxNextWinLines) == 'number' then
      local g = buildGridWithExactWins(self.sandboxNextWinLines)
      self.sandboxNextWinLines = nil
      -- Reset onboarding force flag as this overrides it
      self.forceWinOnce = false
      return g
    end

    -- Default behavior: random grid with optional must-win tweak
    local g = newEmptyGrid()
    for r=1,self.ui.slot.rows do
      for c=1,self.ui.slot.cols do
        g[r][c] = randSymbol(jokerChance)
      end
    end
    -- Adjusted force-win logic:
    -- Only upgrade a losing grid (0 natural wins) to have exactly one winning line.
    -- This makes the overall win rate baseline + (lossRate * forceWinProb) instead of unconditional.
    local mustWin = (self.forceWinOnce == true)
    local naturalWins = countWins(g)
    if naturalWins == 0 and (mustWin or (love.math.random() < getForceWinProb())) then
      local lines = {
        { {1,1}, {1,2}, {1,3} },
        { {2,1}, {2,2}, {2,3} },
        { {3,1}, {3,2}, {3,3} },
        { {1,1}, {2,2}, {3,3} },
        { {1,3}, {2,2}, {3,1} },
      }
      local li = love.math.random(#lines)
      local sym = randBaseSymbol()
      for _, rc in ipairs(lines[li]) do
        local rr, cc = rc[1], rc[2]
        g[rr][cc] = sym
      end
    end
    -- Reset one-shot flag after using
    self.forceWinOnce = false
    return g
  end

  -- Backwards-compatible: initialize the visible grid immediately (used on load)
  function state:initGrid()
    self.grid = self:buildResultGrid()
    -- No pending grid at init
    self.pendingGrid = nil
  end

  function state:startSpin()
    if self.spin.active then return end
    self.spin.active = true
    self.spin.started = true
    self.spin.t = 0
    
    local wt = self.ui and self.ui.battlefield and self.ui.battlefield.waveTimer
    if not wt and _G.waveTimer then wt = _G.waveTimer end
    if wt and (wt.state == 'fading' or (wt.state == 'countdown' and (wt.dur - wt.t) <= 2.0)) then
      self._spinInitiatedNearBattleStart = true
    else
      self._spinInitiatedNearBattleStart = false
    end

  self.result = { checked=false, won=false, winningLines=nil, symbol=nil, awarded=false, highlightActive=false, ht=0, hd=0.35, fxStarted=false }
  -- Store current grid symbols before generating new result
  local prevGrid = self.grid
  -- finalize grid in advance (result) but do NOT apply to visible grid yet
  local finalGrid = self:buildResultGrid()
  local jokerChance = (self._coreSpinMods and tonumber(self._coreSpinMods.jokerChance or 0)) or 0
  jokerChance = math.max(0, math.min(0.05, jokerChance))
  local forceJokerCell = self._coreSpinMods and self._coreSpinMods.forceJokerCell or nil
  local forceJokerRow = forceJokerCell and math.max(1, math.min(3, math.floor(tonumber(forceJokerCell.row or 0) or 0))) or nil
  local forceJokerCol = forceJokerCell and math.max(1, math.min(3, math.floor(tonumber(forceJokerCell.col or 0) or 0))) or nil
  local forceCells = self._coreSpinMods and self._coreSpinMods.forceCells or nil
  local forceCellByCol = nil
  if type(forceCells) == 'table' then
    forceCellByCol = {}
    for _, cell in ipairs(forceCells) do
      local row = math.max(1, math.min(3, math.floor(tonumber(cell and cell.row or 0) or 0)))
      local col = math.max(1, math.min(3, math.floor(tonumber(cell and cell.col or 0) or 0)))
      local sym = cell and cell.symbol
      if sym then
        forceCellByCol[col] = forceCellByCol[col] or {}
        forceCellByCol[col][row] = sym
      end
    end
  end
  local lockedReels = self._coreSpinMods and self._coreSpinMods.lockedReels or nil
  local cols = self.ui.slot.cols
  if forceJokerRow and forceJokerCol and lockedReels and lockedReels[forceJokerCol] then
    local available = {}
    for c = 1, cols do
      if not lockedReels[c] then
        table.insert(available, c)
      end
    end
    if #available > 0 then
      forceJokerCol = available[love.math.random(1, #available)]
    else
      forceJokerRow, forceJokerCol = nil, nil
    end
  end
  self.pendingGrid = finalGrid
  -- setup reels
  self.reels = {}
  self.reelStrips = self.reelStrips or {}
  self.reelStripPos = self.reelStripPos or {}
  self.reelStripLen = self.reelStripLen or 64
    for c=1,cols do
      -- Ensure a persistent strip of symbols for this reel
      local strip = self.reelStrips[c]
      if not strip then
        strip = {}
        for i=1,self.reelStripLen do
          strip[i] = randSymbol(jokerChance)
        end
        self.reelStrips[c] = strip
        self.reelStripPos[c] = 1
      end
      local stripLen = #strip
      if stripLen <= 0 then
        stripLen = self.reelStripLen
        for i=1,stripLen do
          strip[i] = randSymbol(jokerChance)
        end
        self.reelStrips[c] = strip
      end
      local function wrap(idx)
        return ((idx - 1) % stripLen) + 1
      end
      -- Current top index of the reel (matches what player sees before spin)
      local startIdx = self.reelStripPos[c] or 1
      if prevGrid then
        for row=1,3 do
          local idx = wrap(startIdx + (row-1))
          local sym = prevGrid[row] and prevGrid[row][c]
          if sym then
            strip[idx] = sym
          end
        end
      end
      if lockedReels and lockedReels[c] and prevGrid then
        local lockedSymbols = {
          (prevGrid[1] and prevGrid[1][c]) or finalGrid[1][c],
          (prevGrid[2] and prevGrid[2][c]) or finalGrid[2][c],
          (prevGrid[3] and prevGrid[3][c]) or finalGrid[3][c],
        }
        for row=1,3 do
          finalGrid[row][c] = lockedSymbols[row]
          strip[wrap(startIdx + (row-1))] = lockedSymbols[row]
        end
        self.reels[c] = {
          spinning = false,
          state = 'stopped',
          t = 0,
          pos = 0,
          speed = 0,
          decelAcc = 0,
          vmax = 0,
          accelTime = 0,
          decelTime = 0,
          settleTime = 0,
          strip = strip,
          stripLen = stripLen,
          stripStart = startIdx,
          stopIndex = startIdx,
          targetShift = 0,
          sequence = nil,
          sequenceLen = 0,
          stopAt = 0,
          finalSymbols = lockedSymbols,
          targetFinalSymbols = lockedSymbols,
          hit = { active = false, t = 0, dur = 0.50, amp = 0.20, offset = 0, squashX = 1.0, squashY = 1.0 },
        }
      else
      -- Build a reasonable-length forward sequence for smooth scrolling
      -- Note: We will decide the exact stop target at deceleration start, so keep sequence generic.
      if forceJokerRow and forceJokerCol == c then
        finalGrid[forceJokerRow][c] = JOKER
      end
      if forceCellByCol and forceCellByCol[c] then
        for row, sym in pairs(forceCellByCol[c]) do
          finalGrid[row][c] = sym
        end
      end
      local minSeq = 32
      local maxSeq = 64
      local sequenceLen = love.math.random(minSeq, maxSeq)
      local sequence = {}
      -- Build sequence in normal forward order for downward scroll
      for i=1,sequenceLen do
        sequence[i] = strip[wrap(startIdx + (i-1))]
      end
      -- Preload one symbol above the visible window so the reel can scroll in smoothly
      sequence[0] = strip[wrap(startIdx - 1)]

  self.reels[c] = {
        spinning = true,
        state = 'accelerate',
        t = 0,
        pos = 0,                   -- Start at top of the strip
    speed = 0,                 -- Current reel speed (symbols per second)
    decelAcc = 0,              -- Deceleration rate when slowing down
  vmax = 18,                 -- Slightly faster overall spin speed
        accelTime = 0.15,
        decelTime = 0.25,
        settleTime = 0.20,
        strip = strip,
        stripLen = stripLen,
        stripStart = startIdx,
        stopIndex = nil,            -- will be decided at deceleration start
        targetShift = nil,          -- decided at deceleration start for timely stop
        sequence = sequence,
        sequenceLen = sequenceLen,
        stopAt = (self.stopTimes and self.stopTimes[c]) or (0.6 + 0.3*(c-1)),
        finalSymbols = nil,         -- will be set when stopIndex is decided
        targetFinalSymbols = { finalGrid[1][c], finalGrid[2][c], finalGrid[3][c] },  -- desired outcome
  hit = { active = false, t = 0, dur = 0.50, amp = 0.20, offset = 0, squashX = 1.0, squashY = 1.0 },  -- Initialize hit effect data (much slower, soft)
      }
      end
    end
  end

  local function setupReelSpin(self, c, targetFinalSymbols, timing)
    local jokerChance = (self._coreSpinMods and tonumber(self._coreSpinMods.jokerChance or 0)) or 0
    jokerChance = math.max(0, math.min(0.05, jokerChance))
    local strip = self.reelStrips[c]
    if not strip then
      strip = {}
      for i=1,self.reelStripLen do
        strip[i] = randSymbol(jokerChance)
      end
      self.reelStrips[c] = strip
      self.reelStripPos[c] = 1
    end
    local stripLen = #strip
    if stripLen <= 0 then
      stripLen = self.reelStripLen
      for i=1,stripLen do strip[i] = randSymbol(jokerChance) end
      self.reelStrips[c] = strip
    end
    local function wrap(idx) return ((idx - 1) % stripLen) + 1 end
    local startIdx = self.reelStripPos[c] or 1
    if self.grid then
      for row=1,3 do
        local sym = self.grid[row] and self.grid[row][c]
        if sym then strip[wrap(startIdx + (row - 1))] = sym end
      end
    end
    local minSeq = 18
    local maxSeq = 32
    local sequenceLen = love.math.random(minSeq, maxSeq)
    local sequence = {}
    for i=1,sequenceLen do sequence[i] = strip[wrap(startIdx + (i - 1))] end
    sequence[0] = strip[wrap(startIdx - 1)]
    self.reels[c] = {
      spinning = true,
      state = 'accelerate',
      t = 0,
      pos = 0,
      speed = 0,
      decelAcc = 0,
      vmax = (timing and timing.vmax) or 18,
      accelTime = (timing and timing.accelTime) or 0.10,
      decelTime = (timing and timing.decelTime) or 0.22,
      settleTime = (timing and timing.settleTime) or 0.18,
      strip = strip,
      stripLen = stripLen,
      stripStart = startIdx,
      stopIndex = nil,
      targetShift = nil,
      sequence = sequence,
      sequenceLen = sequenceLen,
      stopAt = (timing and timing.stopAt) or 0.34,
      finalSymbols = nil,
      targetFinalSymbols = targetFinalSymbols,
      hit = { active = false, t = 0, dur = 0.50, amp = 0.20, offset = 0, squashX = 1.0, squashY = 1.0 },
    }
  end

  function state:startSingleReelRespin(col, targetFinalSymbols, opts)
    col = tonumber(col)
    if not col or col < 1 or col > (self.ui and self.ui.slot and self.ui.slot.cols or 0) then return false end
    if not targetFinalSymbols then return false end
    self._singleReelRespin = {
      col = col,
      targetFinalSymbols = targetFinalSymbols,
      delay = math.max(0, tonumber((opts and opts.delay) or 0) or 0),
      timing = opts and opts.timing or nil,
      started = false,
    }
    self._skipPostEvaluateHookOnce = true
    self.spin.active = true
    self.spin.started = true
    self.spin.t = 0
    self.result.checked = false
    self.result.won = false
    self.result.winningLines = nil
    self.result.symbol = nil
    self.result.awarded = false
    self.result.highlightActive = false
    self.result.fxStarted = false
    self.result.winSeq = nil
    self.result.visibleWinningLines = nil
    self.result._twistedBellRerolled = true
    return true
  end

  function state:startMultiReelRespin(reels, opts)
    if type(reels) ~= 'table' or #reels <= 0 then return false end
    local cols = self.ui and self.ui.slot and self.ui.slot.cols or 0
    local pendingReels = {}
    for _, spec in ipairs(reels) do
      local col = tonumber(spec and spec.col)
      local target = spec and spec.targetFinalSymbols
      if col and col >= 1 and col <= cols and target then
        table.insert(pendingReels, {
          col = col,
          targetFinalSymbols = target,
          timing = spec.timing or (opts and opts.timing) or nil,
        })
      end
    end
    if #pendingReels <= 0 then return false end
    self._singleReelRespin = {
      reels = pendingReels,
      delay = math.max(0, tonumber((opts and opts.delay) or 0) or 0),
      timing = opts and opts.timing or nil,
      started = false,
    }
    self._skipPostEvaluateHookOnce = true
    self.spin.active = true
    self.spin.started = true
    self.spin.t = 0
    self.result.checked = false
    self.result.won = false
    self.result.winningLines = nil
    self.result.symbol = nil
    self.result.awarded = false
    self.result.highlightActive = false
    self.result.fxStarted = false
    self.result.winSeq = nil
    self.result.visibleWinningLines = nil
    self.result._twistedBellRerolled = opts and opts.twistedBellReroll == true
    return true
  end

  -- Evaluate 5-line win: 3 rows + 2 diagonals; single adjudication per spin
  local slotLines = {
    { {1,1}, {1,2}, {1,3} },
    { {2,1}, {2,2}, {2,3} },
    { {3,1}, {3,2}, {3,3} },
    { {1,1}, {2,2}, {3,3} },
    { {1,3}, {2,2}, {3,1} },
    { {1,1}, {2,1}, {3,1} },
    { {1,2}, {2,2}, {3,2} },
    { {1,3}, {2,3}, {3,3} },
  }

  local function lineUsesColumn(lineIdx, col)
    local line = slotLines[lineIdx]
    if not line then return false end
    for _, cell in ipairs(line) do
      if cell[2] == col then return true end
    end
    return false
  end

  local function computeWinners(g)
    -- Lines order:
    -- 1..3: rows, 4..5: diagonals, 6..8: columns
    local winners = {}
    local symbolsByLine = {}
    local winSymbol = nil
    for i, line in ipairs(slotLines) do
      local a = g[line[1][1]][line[1][2]]
      local b = g[line[2][1]][line[2][2]]
      local c = g[line[3][1]][line[3][2]]
      local sym = resolveLineSymbol(a, b, c)
      if sym then
        table.insert(winners, i)
        symbolsByLine[i] = sym
        winSymbol = winSymbol or sym
      end
    end
    return winners, winSymbol, symbolsByLine
  end

  function state:evaluateWin()
    local g = self.grid
    local winners, winSymbol = computeWinners(g)
    self.result.checked = true
    self.result.won = #winners > 0
    self.result.winningLines = winners
    self.result.symbol = winSymbol
    -- Store for nudge filtering
    self.previousWinningLines = winners
    return self.result
  end

  -- Nudge: rotate a specific column DOWN by 1 step.
  -- Returns: ok:boolean, result|reason
  function state:nudgeColumn(col)
    col = tonumber(col)
    if not col or col < 1 or col > (self.ui and self.ui.slot and self.ui.slot.cols or 0) then
      return false, 'bad_col'
    end
    if self.spin and self.spin.active then
      return false, 'spinning'
    end
    if not self.grid then
      return false, 'no_grid'
    end

    if not self.reels or not self.reels[col] then
      return false, 'no_reel'
    end
    if self.reels[col].nudge and self.reels[col].nudge.active then
      return false, 'nudge_active'
    end

    if questMod and questMod.onNudgeUsed then
      questMod.onNudgeUsed()
    end

    -- Snapshot before-state for animation.
    local oldSymbols = { self.grid[1][col], self.grid[2][col], self.grid[3][col] }

    local cfg = (self.ui and self.ui.nudgeButtons) or {}
    local dur = tonumber(cfg.reelAnimDurSec or 0.18) or 0.18
    if dur <= 0 then dur = 0.01 end

    -- Pre-calculate the new symbol that will slide in from the top
    local newSymbol = randSymbol()

    self.reels[col].nudge = {
      active = true,
      t = 0,
      dur = dur,
      oldSymbols = oldSymbols,
      newSymbol = newSymbol,
    }
    return true, 'started'
  end

  -- easing helpers
  local function easeOutQuad(x) return 1 - (1 - x) * (1 - x) end
  local function easeOutCubic(x) x = 1 - x; return 1 - x*x*x end
  local function easeOutQuart(x) x = 1 - x; return 1 - x*x*x*x end
  local function easeInOutQuad(x)
    if x < 0.5 then return 2 * x * x
    else return 1 - (-2 * x + 2) * (-2 * x + 2) / 2 end
  end

  function state:update(dt)
    -- Post-spin highlight FX tick (runs even when spin inactive)
    if self.result and self.result.highlightActive then
      self.result.ht = (self.result.ht or 0) + dt
      if self.result.ht >= (self.result.hd or 0.35) then
        self.result.highlightActive = false
      end
    end

    -- Handle post-stop impact bounce for reels (even when spin inactive)
    for c=1,self.ui.slot.cols do
      local r = self.reels[c]
      if r and r.hit and r.hit.active then
        r.hit.t = (r.hit.t or 0) + dt
        local dur = r.hit.dur or 0.35
        if r.hit.t >= dur then
          r.hit.active = false
          r.hit.offset = 0
          r.hit.squashX = 1.0
          r.hit.squashY = 1.0
        else
          local u = math.max(0, math.min(1, r.hit.t / dur))
          local amp = r.hit.amp or 0.35
          
          -- Combined bounce and squash effect
          if u < 0.3 then
            -- Phase 1: Drop down + vertical squash (impact)
            local t = u / 0.3
            local ease = t * t  -- ease-in
            r.hit.offset = amp * ease
            -- Vertical squash increases as we drop
            local squash = 0.20 * ease
            r.hit.squashX = 1.0 + squash * 0.5
            r.hit.squashY = 1.0 - squash
          elseif u < 0.65 then
            -- Phase 2: Bounce back + horizontal squash (rebound)
            local t = (u - 0.3) / 0.35
            local ease = 1 - (1 - t) * (1 - t) * (1 - t)  -- ease-out cubic
            local overshoot = math.sin(t * math.pi) * 0.15
            r.hit.offset = amp * (1 - ease) - overshoot * amp
            -- Horizontal squash as we bounce back
            local squash = 0.23 * (1 - t)
            r.hit.squashX = 1.0 - squash
            r.hit.squashY = 1.0 + squash * 0.4
          else
            -- Phase 3: Settle to normal
            local t = (u - 0.65) / 0.35
            local ease = 1 - (1 - t) * (1 - t) * (1 - t) * (1 - t)  -- ease-out quart
            r.hit.offset = r.hit.offset * (1 - ease)
            r.hit.squashX = 1.0 + (r.hit.squashX - 1.0) * (1 - ease)
            r.hit.squashY = 1.0 + (r.hit.squashY - 1.0) * (1 - ease)
          end
        end
      end
    end

    -- Handle nudge animation (slide down by one cell, then apply column rotation and win check)
    for c=1,self.ui.slot.cols do
      local r = self.reels[c]
      local n = r and r.nudge
      if n and n.active then
        n.t = (n.t or 0) + dt
        local dur = n.dur or 0.18
        if (n.t or 0) >= dur then
          -- Apply the actual rotation to the grid now.
          local old = n.oldSymbols
          local newSym = n.newSymbol or randSymbol()
          if self.grid and old and #old >= 3 then
            -- Shift down: Row 1->2, Row 2->3. Row 3 is discarded.
            -- Row 1 gets the pre-calculated new symbol.
            self.grid[3][c] = old[2]
            self.grid[2][c] = old[1]
            self.grid[1][c] = newSym
            r.finalSymbols = { self.grid[1][c], self.grid[2][c], self.grid[3][c] }
          end

          -- Evaluate winners after nudge.
          local afterWinners, winSymbol = computeWinners(self.grid)

          -- Nudge pays every winning line that uses the moved column after the
          -- nudge resolves. Even if the same line id was already winning before,
          -- it counts here because the nudge formed that line again.
          local newWinners = {}
          for _, lineIdx in ipairs(afterWinners) do
            if lineUsesColumn(lineIdx, c) then
              table.insert(newWinners, lineIdx)
            end
          end

          self.result.checked = true
          self.result.won = #newWinners > 0
          self.result.winningLines = newWinners
          self.result.allWinningLinesAfterNudge = afterWinners
          self.result.newWinningLines = newWinners
          self.result.symbol = winSymbol
          self.result.awarded = false
          self.result.fxStarted = false
          self.result.highlightActive = false
          self.result.ht = 0
          self.result.winSeq = nil
          self.result.visibleWinningLines = nil

          -- Update previous winners for next nudge
          self.previousWinningLines = afterWinners

          r.nudge = nil

          if #newWinners > 0 and type(self.onWin) == 'function' then
            pcall(self.onWin, self.result)
            self.result.awarded = true
          end
          if type(self.onNudgeComplete) == 'function' then
            pcall(self.onNudgeComplete, self.result, #newWinners > 0)
          end
        end
      end
    end

    if not self.spin.active then return end
    if self._singleReelRespin and not self._singleReelRespin.started then
      local pending = self._singleReelRespin
      pending.delay = math.max(0, (pending.delay or 0) - (dt or 0))
      if pending.delay > 0 then return end
      pending.started = true
      if pending.reels then
        for _, spec in ipairs(pending.reels) do
          setupReelSpin(self, spec.col, spec.targetFinalSymbols, spec.timing or pending.timing)
        end
      else
        setupReelSpin(self, pending.col, pending.targetFinalSymbols, pending.timing)
      end
      self.spin.t = 0
    end
    self.spin.t = self.spin.t + dt
    local allStopped = true
    for c=1,self.ui.slot.cols do
      local r = self.reels[c]
      if r and r.spinning then
        if r.state == 'accelerate' then
          r.t = r.t + dt
          local u = math.min(1, r.t / r.accelTime)
          r.speed = r.vmax * easeOutQuad(u)
          r.pos = r.pos + r.speed * dt
          if u >= 1 then
            r.state = 'cruise'
            r.t = 0
            r.speed = r.vmax
          end
          allStopped = false
        elseif r.state == 'cruise' then
          r.speed = r.vmax
          r.pos = r.pos + r.speed * dt
          if self.spin.t >= r.stopAt then
            -- Begin deceleration - lengthen remaining distance so the final slow-down feels stronger
            -- Keep remaining to a small integer number of symbols for a natural feel
            -- More decel feel: increase remaining distance (per column stagger still applies)
            local remainMin = 4 + (c-1)          -- later reels travel a tad further
            local remainMax = 6 + (c-1)
            local remaining = love.math.random(remainMin, remainMax)
            -- Snap target to an integer symbol boundary ahead of current position
            local baseInt = math.floor(r.pos)
            r.targetShift = baseInt + remaining
            -- Compute stopIndex corresponding to the final top symbol after stop
            if r.strip and r.stripLen and r.stripStart then
              local function wrap(idx)
                return ((idx - 1) % r.stripLen) + 1
              end
              -- Important: renderer's fallback for k<1 samples strip at (stripStart + (k-1)),
              -- and for the top row near stop where k=1-offset, that becomes stripStart - offset.
              -- So the visible top symbol at stop aligns with strip[wrap(stripStart - targetShift)].
              local stopIndex = wrap(r.stripStart - r.targetShift)
              r.stopIndex = stopIndex
              -- Use the desired outcome symbols (targetFinalSymbols) and inject them at stop position
              local fs = r.targetFinalSymbols
              if fs then
                r.strip[stopIndex] = fs[1]
                r.strip[wrap(stopIndex + 1)] = fs[2]
                r.strip[wrap(stopIndex + 2)] = fs[3]
                -- NOW set finalSymbols to exactly what we just wrote into the strip
                r.finalSymbols = { fs[1], fs[2], fs[3] }
              end
              -- Update reelStripPos NOW so it points to the final stop position
              self.reelStripPos[c] = stopIndex
              -- Rebuild sequence so that sequence[targetShift+1, +2, +3] = finalSymbols[1,2,3]
              -- This ensures the last spinning frame shows the same symbols as the first non-spinning frame
              local required = math.max(r.sequenceLen or 0, r.targetShift + 3)
              local seq = {}
              for i = 1, required do
                seq[i] = r.strip[wrap(stopIndex + (i - 1) - r.targetShift)]
              end
              seq[0] = r.strip[wrap(stopIndex - r.targetShift - 1)]
              r.sequence = seq
              r.sequenceLen = required
            end
            -- Now enter deceleration towards r.targetShift
            r.state = 'decelerate'
            r.t = 0
            r.startPos = r.pos
            r.speed = r.vmax
            local dist = math.max(0, (r.targetShift or r.pos) - r.pos)
            if dist <= 0 then
              r.state = 'settle'
              r.t = 0
              r.startPos = r.pos
              r.speed = 0
            else
              -- constant deceleration to rest exactly at target
              r.decelAcc = (r.speed * r.speed) / (2 * dist)
              if not (r.decelAcc and r.decelAcc > 0) then
                r.decelAcc = r.vmax / math.max(0.001, r.decelTime)
              end
            end
          end
          allStopped = false
        elseif r.state == 'decelerate' then
          local acc = r.decelAcc or (r.vmax / math.max(0.001, r.decelTime))
          local move = r.speed * dt - 0.5 * acc * dt * dt
          if move < 0 then move = 0 end
          r.pos = r.pos + move
          r.speed = r.speed - acc * dt
          local targetShift = r.targetShift or r.pos

          -- Subtle early trigger: start hit/bounce a little before the reel fully enters 'settle'
          do
            local remaining = (r.targetShift or r.pos) - r.pos
            if remaining <= 0.15 then -- a tiny fraction of a symbol earlier
              if not r.hit then r.hit = {} end
              if not r.hit.active then
                r.hit.active = true
                r.hit.t = 0
                r.hit.dur = r.hit.dur or 0.50
                r.hit.amp = r.hit.amp or 0.20
                r.hit.offset = 0
                r.hit.squashX = 1.0
                r.hit.squashY = 1.0
              end
            end
          end
          if r.speed <= 0 or r.pos >= targetShift then
            if r.pos > targetShift then r.pos = targetShift end
            r.speed = 0
            r.state = 'settle'
            r.t = 0
            r.startPos = r.pos
            if not r._stopSfxPlayed then
              local paused = self.ui and self.ui.pauseOverlayState and self.ui.pauseOverlayState.active
              local sfx = (not paused) and self.reelStopSfx or nil
              if sfx then
                local baseVol = 1.0
                if self.ui and self.ui.menuSettings and self.ui.menuSettings.sfxVolume then
                  baseVol = self.ui.menuSettings.sfxVolume
                end
                if sfx.setVolume then sfx:setVolume(baseVol * 1.0) end
                if sfx.setPitch then sfx:setPitch(1.35) end
                if sfx.isPlaying and sfx:isPlaying() then sfx:stop() end
                if sfx.play then sfx:play() end
              end
              r._stopSfxPlayed = true
            end
            -- Trigger impact bounce effect on settle only if not already started during deceleration
            if not r.hit then r.hit = {} end
            if not r.hit.active then
              r.hit.active = true
              r.hit.t = 0
              r.hit.dur = 0.50  -- Much longer for slower bounce
              r.hit.amp = 0.20  -- Reduced amplitude for smoother transition
              r.hit.offset = 0
              r.hit.squashX = 1.0
              r.hit.squashY = 1.0
            end
          end
          allStopped = false
        elseif r.state == 'settle' then
          r.t = r.t + dt
          local u = math.min(1, r.t / r.settleTime)
          local p = easeOutCubic(u)
          local targetShift = r.targetShift or r.startPos
          r.pos = r.startPos + (targetShift - r.startPos) * p
          
          if u >= 1 then
            r.pos = targetShift
            r.state = 'stopped'
            r.spinning = false
            if not r._stopSfxPlayed then
              local paused = self.ui and self.ui.pauseOverlayState and self.ui.pauseOverlayState.active
              local sfx = (not paused) and self.reelStopSfx or nil
              if sfx then
                local baseVol = 1.0
                if self.ui and self.ui.menuSettings and self.ui.menuSettings.sfxVolume then
                  baseVol = self.ui.menuSettings.sfxVolume
                end
                if sfx.setVolume then sfx:setVolume(baseVol * 1.0) end
                if sfx.setPitch then sfx:setPitch(1.35) end
                if sfx.isPlaying and sfx:isPlaying() then sfx:stop() end
                if sfx.play then sfx:play() end
              end
              r._stopSfxPlayed = true
            end
            -- Update finalSymbols from the exact symbols that were visible in the last spinning frame
            -- When offset is large, renderer reads from strip directly for negative k values
            if r.strip and r.stripLen and r.stripStart then
              local function wrap(idx) return ((idx - 1) % r.stripLen) + 1 end
              local offset = targetShift
              -- Calculate which k values are visible when yRow = (k-1)+offset is 0,1,2
              -- yRow=0: k = 1-offset, yRow=1: k = 2-offset, yRow=2: k = 3-offset
              local k1 = 1 - offset
              local k2 = 2 - offset
              local k3 = 3 - offset
              -- symAt(k) logic: if k < 1, read strip[wrap(stripStart + (k-1))]
              r.finalSymbols = {
                r.strip[wrap(r.stripStart + (k1 - 1))],
                r.strip[wrap(r.stripStart + (k2 - 1))],
                r.strip[wrap(r.stripStart + (k3 - 1))],
              }
            end
            -- stripStart and reelStripPos were already set when entering deceleration; do not touch them here
          end
          allStopped = false
        end
      end
    end
    if allStopped then
      self.spin.active = false
      -- Build the visible final grid using the exact final symbols shown by each reel at stop
      do
        local rows, cols = self.ui.slot.rows, self.ui.slot.cols
        local g = {}
        for r=1, rows do g[r] = {} end
        for c=1, cols do
          local reel = self.reels[c]
          if reel and reel.finalSymbols then
            g[1][c] = reel.finalSymbols[1]
            g[2][c] = reel.finalSymbols[2]
            g[3][c] = reel.finalSymbols[3]
          elseif reel and reel.strip and reel.stripLen and self.reelStripPos and self.reelStripPos[c] then
            local stripLen = reel.stripLen
            local function wrap(idx) return ((idx - 1) % stripLen) + 1 end
            local top = self.reelStripPos[c]
            g[1][c] = reel.strip[wrap(top)]
            g[2][c] = reel.strip[wrap(top + 1)]
            g[3][c] = reel.strip[wrap(top + 2)]
          else
            -- Fallback to pendingGrid if something is missing
            if self.pendingGrid then
              g[1][c] = self.pendingGrid[1] and self.pendingGrid[1][c]
              g[2][c] = self.pendingGrid[2] and self.pendingGrid[2][c]
              g[3][c] = self.pendingGrid[3] and self.pendingGrid[3][c]
            end
          end
        end
        self.grid = g
        self.pendingGrid = nil
      end
      -- Freeze reel motion; keep per-reel finalSymbols so render matches exactly what player saw
      for c=1,self.ui.slot.cols do
        local r = self.reels[c]
        if r then
          r.sequence = nil
          r.sequenceLen = nil
          r.pos = 0
          r.speed = 0
        end
      end
      if not self.result.checked then
        self:evaluateWin()
        if self._skipPostEvaluateHookOnce then
          self._skipPostEvaluateHookOnce = nil
          self._singleReelRespin = nil
        elseif type(self.onPostEvaluate) == 'function' then
          local okPost, handled = pcall(self.onPostEvaluate, self.result)
          if okPost and handled then return end
        end
        -- Single adjudication: if needed, trigger side effects here once
        if self.result.won and not self.result.awarded then
          -- Trigger onWin callback exactly once per spin
          if type(self.onWin) == 'function' then
            pcall(self.onWin, self.result)
          end
          self.result.awarded = true
        end
      end
      -- Start highlight FX once when win determined
      if self.result.won and not self.result.fxStarted then
        self.result.highlightActive = true
        self.result.ht = 0
        self.result.hd = self.result.hd or 0.35
        self.result.fxStarted = true
      end
      -- Notify spin end regardless of win/lose
      if type(self.onSpinEnd) == 'function' then
        pcall(self.onSpinEnd, self.result)
      end
    end
  end

  return state
end

return M
