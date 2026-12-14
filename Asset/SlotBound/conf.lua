-- Force DPI-awareness BEFORE window creation so Windows scaling (125%, 150% …)
-- does not shrink the game canvas – the game always gets real physical pixels.
do
  local okFfi, ffi = pcall(require, 'ffi')
  if okFfi and ffi then
    -- Try the modern Per-Monitor V2 awareness first (Windows 10 1703+).
    local ok1 = pcall(function()
      ffi.cdef [[ int SetProcessDpiAwarenessContext(void* value); ]]
    end)
    if ok1 then
      local okU, u32 = pcall(ffi.load, 'user32')
      if okU and u32 then
        -- DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2 = (void*)-4
        pcall(u32.SetProcessDpiAwarenessContext, ffi.cast('void*', -4))
      end
    end
    -- Fallback: classic SetProcessDPIAware (Vista+). Harmless if the above succeeded.
    local ok2 = pcall(function()
      ffi.cdef [[ int SetProcessDPIAware(void); ]]
    end)
    if ok2 then
      local okU, u32 = pcall(ffi.load, 'user32')
      if okU and u32 then pcall(u32.SetProcessDPIAware) end
    end
  end
end

function love.conf(t)
  local function isWeb()
    if love and love.filesystem and love.filesystem.getInfo and love.filesystem.getInfo('web.flag', 'file') then
      return true
    end
    local osName = love and love.system and love.system.getOS and love.system.getOS() or nil
    return osName == 'Web' or (jit and jit.os == 'Emscripten')
  end
  local webBuild = isWeb()

  -- Load saved settings early (before window creation) to avoid visible fullscreen toggling.
  local displayMode = nil
  do
    -- Primary: use our save module (handles real "문서" path)
    local ok, save = pcall(require, 'src.save')
    local saved = (ok and save and save.load) and save.load() or nil
    displayMode = saved and saved.settings and saved.settings.displayMode or nil

    -- Fallback: try reading the file directly without any dependencies.
    -- This makes startup more reliable (prevents occasional windowed->fullscreen toggle).
    if displayMode == nil then
      local function tryRead(path)
        local f = io.open(path, 'rb')
        if not f then return nil end
        local c = f:read('*all')
        f:close()
        return c
      end
      local function tryLoad(content)
        if not content or content == '' then return nil end
        local chunk = loadstring(content)
        if not chunk then return nil end
        local ok2, data = pcall(chunk)
        if ok2 and type(data) == 'table' then
          return data
        end
        return nil
      end

      local oneDrive = os.getenv('OneDrive')
      local oneDriveConsumer = os.getenv('OneDriveConsumer')
      local oneDriveCommercial = os.getenv('OneDriveCommercial')
      local userProfile = os.getenv('USERPROFILE')
      local roots = { oneDrive, oneDriveConsumer, oneDriveCommercial, userProfile }
      for _, root in ipairs(roots) do
        if root and root ~= '' then
          local p1 = root .. '\\Documents\\SlotBound\\save.dat'
          local p2 = root .. '\\문서\\SlotBound\\save.dat'
          local c = tryRead(p1) or tryRead(p2)
          local d = tryLoad(c)
          if d and d.settings and d.settings.displayMode then
            displayMode = d.settings.displayMode
            break
          end
        end
      end
    end
  end
  if displayMode ~= 'windowed' and displayMode ~= 'fullscreen' and displayMode ~= 'borderless' then
    displayMode = 'borderless'
  end
  if webBuild then
    displayMode = 'windowed'
  end

  local function tryGetDesktopArea()
    local okFfi, ffi = pcall(require, 'ffi')
    if not okFfi or not ffi then return nil end
    local okCdef = pcall(function()
      ffi.cdef [[
        int GetSystemMetrics(int nIndex);
      ]]
    end)
    if not okCdef then return nil end
    local okLoad, user32 = pcall(ffi.load, 'user32')
    if not okLoad or not user32 then return nil end
    local w = tonumber(user32.GetSystemMetrics(0))
    local h = tonumber(user32.GetSystemMetrics(1))
    if w and h and w > 0 and h > 0 then return 0, 0, w, h end
    return nil
  end

  t.window.title = "SlotBound"
  t.window.icon = "icon.png"
  local borderlessX, borderlessY, borderlessW, borderlessH = nil, nil, nil, nil
  if displayMode == 'borderless' then
    borderlessX, borderlessY, borderlessW, borderlessH = tryGetDesktopArea()
    if borderlessW and borderlessH then
      borderlessX = (borderlessX or 0) - 1
      borderlessY = (borderlessY or 0) - 1
      borderlessW = borderlessW + 2
      borderlessH = borderlessH + 2
    end
  end
  t.window.width = borderlessW or 1280
  t.window.height = borderlessH or 720
  if displayMode == 'borderless' then
    t.window.x = borderlessX or 0
    t.window.y = borderlessY or 0
  end
  -- Enable HiDPI/Retina on macOS so LÖVE reports the physical pixel resolution.
  -- At ~3000×1900 physical pixels the fractional scale is ~4.7x, making any
  -- pixel-size irregularity physically smaller than the eye can resolve (~0.12mm).
  t.window.highdpi = true
  -- Tell LÖVE not to apply Windows DPI scaling (11.4+); ignored on other platforms.
  t.window.usedpiscale = false
  t.window.msaa = 0
  t.window.vsync = 1
  t.window.resizable = webBuild
  -- Start hidden to avoid visible mode/scale transitions during heavy load.
  -- We'll show the window once initialization finishes in love.load.
  t.window.visible = webBuild

  t.window.fullscreen = (displayMode == 'fullscreen')
  t.window.borderless = (displayMode == 'borderless') and not webBuild
  -- Use consistent fullscreen type to avoid mode-change flicker.
  t.window.fullscreentype = 'desktop'
  -- Keep a stable save identity for LÖVE internal paths; align with game name.
  t.identity = "slotbound"
end
