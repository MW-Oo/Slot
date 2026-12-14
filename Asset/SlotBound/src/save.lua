local M = {}

-- Save in platform "Documents" folder so deleting the file resets everything.
-- Windows: use Known Folder API (no CMD/PowerShell windows).
-- macOS / Linux: use $HOME/Documents with io.open + os.execute mkdir.

local SAVE_FOLDER_NAME = 'SlotBound'
local SAVE_FILENAME = 'save.dat'

local function isWindows()
    return (jit and jit.os == 'Windows') or (love.system and love.system.getOS and love.system.getOS() == 'Windows')
end

local function isMac()
    return (jit and jit.os == 'OSX') or (love.system and love.system.getOS and love.system.getOS() == 'OS X')
end

local function isWeb()
    local osName = love.system and love.system.getOS and love.system.getOS() or nil
    return osName == 'Web' or (jit and jit.os == 'Emscripten')
end

-- Windows path join (backslash)
local function joinPath(a, b)
    if not a or a == '' then return b end
    if not b or b == '' then return a end
    if a:sub(-1) == '\\' then return a .. b end
    return a .. '\\' .. b
end

-- Unix path join (forward slash)
local function joinPathUnix(a, b)
    if not a or a == '' then return b end
    if not b or b == '' then return a end
    if a:sub(-1) == '/' then return a .. b end
    return a .. '/' .. b
end

-- UTF-8 -> UTF-16 (WCHAR*) for Windows wide APIs.
local function utf8ToWide(ffi, s)
    s = tostring(s or '')
    local w = {}
    local i = 1
    local n = #s
    while i <= n do
        local c = s:byte(i)
        local cp
        if c < 0x80 then
            cp = c
            i = i + 1
        elseif c < 0xE0 then
            local c2 = s:byte(i + 1)
            if not c2 then break end
            cp = ((c % 0x20) * 0x40) + (c2 % 0x40)
            i = i + 2
        elseif c < 0xF0 then
            local c2 = s:byte(i + 1)
            local c3 = s:byte(i + 2)
            if not (c2 and c3) then break end
            cp = ((c % 0x10) * 0x1000) + ((c2 % 0x40) * 0x40) + (c3 % 0x40)
            i = i + 3
        else
            local c2 = s:byte(i + 1)
            local c3 = s:byte(i + 2)
            local c4 = s:byte(i + 3)
            if not (c2 and c3 and c4) then break end
            cp = ((c % 0x08) * 0x40000) + ((c2 % 0x40) * 0x1000) + ((c3 % 0x40) * 0x40) + (c4 % 0x40)
            i = i + 4
        end

        if cp <= 0xFFFF then
            w[#w + 1] = cp
        else
            cp = cp - 0x10000
            local hi = 0xD800 + math.floor(cp / 0x400)
            local lo = 0xDC00 + (cp % 0x400)
            w[#w + 1] = hi
            w[#w + 1] = lo
        end
    end

    local arr = ffi.new('WCHAR[?]', #w + 1)
    for j = 1, #w do
        arr[j - 1] = w[j]
    end
    arr[#w] = 0
    return arr
end

-- Windows: resolve the real "Documents" path (Explorer sidebar "문서"), including OneDrive redirection.
local function resolveDocumentsDirWindows()
    if M._documentsDir ~= nil then return M._documentsDir end

    local docs = nil
    if isWindows() then
        local okFfi, ffi = pcall(require, 'ffi')
        if okFfi and ffi then
            pcall(function()
                ffi.cdef [[
                    typedef unsigned long DWORD;
                    typedef unsigned short WCHAR;
                    typedef const WCHAR* LPCWSTR;
                    typedef void* HANDLE;
                    typedef void* HWND;
                    typedef struct _GUID {
                        unsigned long  Data1;
                        unsigned short Data2;
                        unsigned short Data3;
                        unsigned char  Data4[8];
                    } GUID;
                    long SHGetKnownFolderPath(const GUID* rfid, DWORD dwFlags, HANDLE hToken, WCHAR** ppszPath);
                    void CoTaskMemFree(void* pv);
                    int SHCreateDirectoryExW(HWND hwnd, LPCWSTR pszPath, void* psa);

                    typedef struct _iobuf FILE;
                    FILE* _wfopen(LPCWSTR filename, LPCWSTR mode);
                    size_t fwrite(const void* ptr, size_t size, size_t nmemb, FILE* stream);
                    size_t fread(void* ptr, size_t size, size_t nmemb, FILE* stream);
                    int fseek(FILE* stream, long offset, int origin);
                    long ftell(FILE* stream);
                    int fclose(FILE* stream);
                ]]
            end)

            local shell32 = ffi.load('shell32')
            local ole32 = ffi.load('ole32')
            local msvcrt = ffi.load('msvcrt')

            local FOLDERID_Documents = ffi.new('GUID', {
                Data1 = 0xFDD39AD0,
                Data2 = 0x238F,
                Data3 = 0x46AF,
                Data4 = { 0xAD, 0xB4, 0x6C, 0x85, 0x48, 0x03, 0x69, 0xC7 }
            })

            local function encodeUtf8(cp)
                if cp <= 0x7F then
                    return string.char(cp)
                elseif cp <= 0x7FF then
                    return string.char(0xC0 + math.floor(cp / 0x40), 0x80 + (cp % 0x40))
                elseif cp <= 0xFFFF then
                    return string.char(
                        0xE0 + math.floor(cp / 0x1000),
                        0x80 + (math.floor(cp / 0x40) % 0x40),
                        0x80 + (cp % 0x40)
                    )
                else
                    return string.char(
                        0xF0 + math.floor(cp / 0x40000),
                        0x80 + (math.floor(cp / 0x1000) % 0x40),
                        0x80 + (math.floor(cp / 0x40) % 0x40),
                        0x80 + (cp % 0x40)
                    )
                end
            end

            local function wcharPtrToUtf8(p)
                if p == nil then return nil end
                local out = {}
                local i = 0
                while p[i] ~= 0 do
                    local u = tonumber(p[i])
                    local cp = u
                    -- Surrogate pair handling
                    if u >= 0xD800 and u <= 0xDBFF then
                        local u2 = tonumber(p[i + 1])
                        if u2 and u2 >= 0xDC00 and u2 <= 0xDFFF then
                            local hi = u - 0xD800
                            local lo = u2 - 0xDC00
                            cp = 0x10000 + (hi * 0x400) + lo
                            i = i + 1
                        end
                    end
                    out[#out + 1] = encodeUtf8(cp)
                    i = i + 1
                end
                return table.concat(out)
            end

            local function ensureDirWin(path)
                if not path or path == '' then return false end
                local wpath = utf8ToWide(ffi, path)
                -- Creates intermediate directories; returns 0 on failure, or non-zero/success codes.
                local rc = shell32.SHCreateDirectoryExW(nil, wpath, nil)
                -- rc == 0 is success; rc == 183 means already exists.
                return (rc == 0) or (rc == 183)
            end

            local function wideReadFile(path)
                local wpath = utf8ToWide(ffi, path)
                local mode = utf8ToWide(ffi, 'rb')
                local fp = msvcrt._wfopen(wpath, mode)
                if fp == nil then return nil end
                -- Determine size
                msvcrt.fseek(fp, 0, 2) -- SEEK_END
                local size = tonumber(msvcrt.ftell(fp)) or 0
                msvcrt.fseek(fp, 0, 0) -- SEEK_SET
                if size <= 0 then
                    msvcrt.fclose(fp)
                    return ''
                end
                local buf = ffi.new('uint8_t[?]', size)
                local readN = tonumber(msvcrt.fread(buf, 1, size, fp)) or 0
                msvcrt.fclose(fp)
                if readN <= 0 then return nil end
                return ffi.string(buf, readN)
            end

            local function wideWriteFile(path, content)
                local wpath = utf8ToWide(ffi, path)
                local mode = utf8ToWide(ffi, 'wb')
                local fp = msvcrt._wfopen(wpath, mode)
                if fp == nil then return false end
                content = tostring(content or '')
                local n = #content
                if n > 0 then
                    local wrote = tonumber(msvcrt.fwrite(content, 1, n, fp)) or 0
                    msvcrt.fclose(fp)
                    return wrote == n
                end
                msvcrt.fclose(fp)
                return true
            end

            -- Resolve Documents
            local pp = ffi.new('WCHAR*[1]')
            local hr = shell32.SHGetKnownFolderPath(FOLDERID_Documents, 0, nil, pp)
            if hr == 0 and pp[0] ~= nil then
                docs = wcharPtrToUtf8(pp[0])
                ole32.CoTaskMemFree(pp[0])
                if docs and docs ~= '' then
                    M._ensureDir = function(path) return ensureDirWin(path) end
                    M._readFile = function(path) return wideReadFile(path) end
                    M._writeFile = function(path, content) return wideWriteFile(path, content) end
                end
            end
        end
    end

    M._documentsDir = docs
    return docs
end

local function uniquePush(list, value, seen)
    if not value or value == '' then return end
    if seen[value] then return end
    seen[value] = true
    table.insert(list, value)
end

-- macOS / Linux: ensure a directory exists (uses mkdir -p, safe on Unix).
local function ensureDirUnix(path)
    if not path or path == '' then return false end
    -- Escape single quotes in path for shell safety.
    local escaped = path:gsub("'", "'\\''")
    local rc = os.execute("mkdir -p '" .. escaped .. "'")
    return rc == 0 or rc == true
end

local function getCandidateDocumentsDirs()
    local dirs = {}
    local seen = {}

    -- ── macOS / Linux ──────────────────────────────────────────────────────
    if not isWindows() then
        local home = os.getenv('HOME') or ''
        if home ~= '' then
            -- Primary: ~/Documents/SlotBound  (shown in Finder sidebar)
            local docDir = joinPathUnix(home, 'Documents')
            uniquePush(dirs, docDir, seen)
        end

        -- Register Unix helpers so tryReadFile / tryWriteFile use io.open,
        -- and ensureDir creates directories via mkdir -p.
        if not M._ensureDir then
            M._ensureDir = ensureDirUnix
            -- io.open already used as fallback in tryReadFile / tryWriteFile,
            -- so no need to override _readFile / _writeFile here.
        end

        return dirs
    end

    -- ── Windows ────────────────────────────────────────────────────────────
    local known = resolveDocumentsDirWindows()
    if known and known ~= '' then
        uniquePush(dirs, known, seen)
        return dirs
    end

    local roots = {}
    uniquePush(roots, os.getenv('OneDrive'), {})
    uniquePush(roots, os.getenv('OneDriveConsumer'), {})
    uniquePush(roots, os.getenv('OneDriveCommercial'), {})
    uniquePush(roots, os.getenv('USERPROFILE'), {})

    for _, root in ipairs(roots) do
        uniquePush(dirs, root .. '\\Documents', seen)
        uniquePush(dirs, root .. '\\문서', seen)
    end
    return dirs
end

local function tryReadFile(path)
    if M._readFile then
        return M._readFile(path)
    end
    local f = io.open(path, 'r')
    if not f then return nil end
    local content = f:read('*all')
    f:close()
    return content
end

local function tryWriteFile(path, content)
    if M._writeFile then
        return M._writeFile(path, content)
    end
    local f = io.open(path, 'w')
    if not f then return false end
    f:write(content)
    f:close()
    return true
end

local function platformJoin(a, b)
    if isWindows() then
        return joinPath(a, b)
    else
        return joinPathUnix(a, b)
    end
end

function M.save(data)
    local content = "return " .. M.serialize(data)

    if isWeb() and love.filesystem then
        local savePath = SAVE_FOLDER_NAME .. '/' .. SAVE_FILENAME
        if love.filesystem.createDirectory then
            pcall(love.filesystem.createDirectory, SAVE_FOLDER_NAME)
        end
        if love.filesystem.write and love.filesystem.write(savePath, content) then
            M._lastSavePath = savePath
            return true
        end
        M._lastSavePath = nil
        return false
    end

    for _, docDir in ipairs(getCandidateDocumentsDirs()) do
        local saveDir = platformJoin(docDir, SAVE_FOLDER_NAME)
        if M._ensureDir then
            M._ensureDir(saveDir)
        end
        local path = platformJoin(saveDir, SAVE_FILENAME)
        if tryWriteFile(path, content) then
            M._lastSavePath = path
            return true
        end
    end

    -- If we cannot write to Documents, do NOT silently fall back elsewhere.
    -- This avoids "hidden" saves and ensures delete = reset.
    M._lastSavePath = nil
    return false
end

function M.load()
    if isWeb() and love.filesystem then
        local savePath = SAVE_FOLDER_NAME .. '/' .. SAVE_FILENAME
        if love.filesystem.getInfo and not love.filesystem.getInfo(savePath) then
            M._lastSavePath = savePath
            return nil
        end
        if love.filesystem.read then
            local content = love.filesystem.read(savePath)
            if content then
                local chunk = loadstring(content)
                if chunk then
                    local ok, data = pcall(chunk)
                    if ok then
                        M._lastSavePath = savePath
                        return data
                    end
                end
            end
        end
        M._lastSavePath = savePath
        return nil
    end

    for _, docDir in ipairs(getCandidateDocumentsDirs()) do
        local path = platformJoin(platformJoin(docDir, SAVE_FOLDER_NAME), SAVE_FILENAME)
        local content = tryReadFile(path)
        if content then
            local chunk = loadstring(content)
            if chunk then
                local ok, data = pcall(chunk)
                if ok then
                    M._lastSavePath = path
                    return data
                end
            end
        end
    end
    return nil
end

function M.serialize(val)
    if type(val) == "number" or type(val) == "boolean" then
        return tostring(val)
    elseif type(val) == "string" then
        return string.format("%q", val)
    elseif type(val) == "table" then
        local str = "{"
        for k, v in pairs(val) do
            str = str .. "[" .. M.serialize(k) .. "]=" .. M.serialize(v) .. ","
        end
        str = str .. "}"
        return str
    end
    return "nil"
end

return M
