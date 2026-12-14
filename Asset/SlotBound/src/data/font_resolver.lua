local M = {}

local function currentLang()
  return _G.currentGameLang or 'ko'
end

local function exists(path)
  if type(path) ~= 'string' or path == '' then return false end
  return love and love.filesystem and love.filesystem.getInfo and love.filesystem.getInfo(path) ~= nil
end

function M.resolve(path, langCode)
  if type(path) ~= 'string' or path == '' then return path end
  if path:find('/coinfont/', 1, true) or path:find('\\coinfont\\', 1, true) then
    return path
  end

  langCode = langCode or currentLang()

  local normalized = path:gsub('\\', '/')
  local dir, name = normalized:match('^(.-)([^/]+)$')
  if not name then return path end
  local stem, ext = name:match('^(.*)(%.[^%.]+)$')
  if not stem or ext:lower() ~= '.fnt' then return path end

  if (langCode == 'ko' or langCode == 'en') and stem:lower():find('sline', 1, true) then
    local ttfPath = dir .. stem .. '.ttf'
    if exists(ttfPath) then return ttfPath end
    local otfPath = dir .. stem .. '.otf'
    if exists(otfPath) then return otfPath end
  end

  if langCode ~= 'ja' and langCode ~= 'zh' then return path end

  if langCode == 'ja' then
    local jpPath = 'src/data/font/Japanese/' .. stem .. '_J' .. ext
    if exists(jpPath) then return jpPath end
  elseif langCode == 'zh' then
    local arkipixelPath = 'src/data/font/Chinese/arkpixel10.ttf'
    if exists(arkpixelPath) then return arkipixelPath end
    local zhPath = 'src/data/font/Chinese/' .. stem .. '_Zh' .. ext
    if exists(zhPath) then return zhPath end
  end
  return path
end

function M.pagePath(fontPath)
  return M.resolve(fontPath)
end

return M
