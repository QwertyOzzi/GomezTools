-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- ============================================================================
-- Двигатель Arizona HUD внутри GomezTools. Запускает его hud\init.lua: он читает этот файл
-- (UTF-8), переводит строки в кодировку игры и подставляет папки проекта вместо moonloader.
-- Места, которые изменены при переносе, помечены [GomezTools].
-- ============================================================================
-- Arizona HUD — Moonloader Injection Script (Studio 3.0 Live Server & X2/X4 Fix)
-- ============================================================================
local sampev = require('lib.samp.events')
local encoding = require('encoding')
local ffi = require('ffi')
encoding.default = 'CP1251'
local u8 = encoding.UTF8

ffi.cdef[[
    const char* GetCommandLineA(void);

    typedef unsigned long DWORD;
    typedef int BOOL;
    typedef const wchar_t* LPCWSTR;
    typedef void* LPVOID;
    typedef void* HANDLE;

    typedef union _LARGE_INTEGER {
        struct {
            DWORD LowPart;
            long HighPart;
        };
        long long QuadPart;
    } LARGE_INTEGER;

    DWORD __stdcall GetLastError(void);
    void __stdcall SetLastError(DWORD dwErrCode);
    DWORD __stdcall GetACP(void);
    DWORD __stdcall GetTickCount(void);

    int __stdcall MultiByteToWideChar(
        unsigned int CodePage,
        DWORD dwFlags,
        const char* lpMultiByteStr,
        int cbMultiByte,
        wchar_t* lpWideCharStr,
        int cchWideChar
    );

    int __stdcall WideCharToMultiByte(
        unsigned int CodePage,
        DWORD dwFlags,
        LPCWSTR lpWideCharStr,
        int cchWideChar,
        char* lpMultiByteStr,
        int cbMultiByte,
        const char* lpDefaultChar,
        BOOL* lpUsedDefaultChar
    );

    HANDLE __stdcall CreateFileW(
        LPCWSTR lpFileName,
        DWORD dwDesiredAccess,
        DWORD dwShareMode,
        LPVOID lpSecurityAttributes,
        DWORD dwCreationDisposition,
        DWORD dwFlagsAndAttributes,
        HANDLE hTemplateFile
    );

    BOOL __stdcall WriteFile(
        HANDLE hFile,
        const void* lpBuffer,
        DWORD nNumberOfBytesToWrite,
        DWORD* lpNumberOfBytesWritten,
        LPVOID lpOverlapped
    );

    BOOL __stdcall ReadFile(
        HANDLE hFile,
        LPVOID lpBuffer,
        DWORD nNumberOfBytesToRead,
        DWORD* lpNumberOfBytesRead,
        LPVOID lpOverlapped
    );

    BOOL __stdcall GetFileSizeEx(HANDLE hFile, LARGE_INTEGER* lpFileSize);
    BOOL __stdcall FlushFileBuffers(HANDLE hFile);
    BOOL __stdcall CloseHandle(HANDLE hObject);

    BOOL __stdcall ReplaceFileW(
        LPCWSTR lpReplacedFileName,
        LPCWSTR lpReplacementFileName,
        LPCWSTR lpBackupFileName,
        DWORD dwReplaceFlags,
        LPVOID lpExclude,
        LPVOID lpReserved
    );

    BOOL __stdcall MoveFileExW(
        LPCWSTR lpExistingFileName,
        LPCWSTR lpNewFileName,
        DWORD dwFlags
    );

    BOOL __stdcall DeleteFileW(LPCWSTR lpFileName);
    DWORD __stdcall GetFileAttributesW(LPCWSTR lpFileName);
    BOOL __stdcall SetFileAttributesW(LPCWSTR lpFileName, DWORD dwFileAttributes);
    BOOL __stdcall CreateDirectoryW(LPCWSTR lpPathName, LPVOID lpSecurityAttributes);
    DWORD __stdcall GetCurrentProcessId(void);
]]

local monotonicMsProviderForTest = nil
local function getMonotonicMs()
    if type(monotonicMsProviderForTest) == "function" then
        return tonumber(monotonicMsProviderForTest()) or 0
    end
    if ffi and ffi.C and ffi.C.GetTickCount then
        local ok, val = pcall(function() return tonumber(ffi.C.GetTickCount()) end)
        if ok and val then return val end
    end
    return math.floor(os.time() * 1000)
end

-- ============================================================================
-- ArizonaHUD 3.0 — Centralized Logger & Diagnostics (Phase 1.4)
-- ============================================================================
local Logger = {
    LEVEL = {
        ERROR = 1,
        WARN = 2,
        INFO = 3,
        DEBUG = 4
    },
    LEVEL_NAMES = {
        [1] = "ERROR",
        [2] = "WARN",
        [3] = "INFO",
        [4] = "DEBUG"
    },
    currentLevel = 3, -- Default is INFO (ERROR, WARN, INFO logged; DEBUG muted)
    rateLimitTimestamps = {},
    errorCounts = {}
}
_G.HudLogger = Logger

function Logger.setDebugEnabled(enabled)
    Logger.currentLevel = enabled and Logger.LEVEL.DEBUG or Logger.LEVEL.INFO
end

function Logger.isDebugEnabled()
    return Logger.currentLevel >= Logger.LEVEL.DEBUG
end

function Logger.log(level, category, message)
    local lvlNum = type(level) == "number" and level or (Logger.LEVEL[level] or Logger.LEVEL.INFO)
    if lvlNum > Logger.currentLevel then
        return
    end
    local lvlName = Logger.LEVEL_NAMES[lvlNum] or "INFO"
    local cat = category or "GENERAL"
    local msg = tostring(message or "")

    pcall(function()
        print(string.format("[ArizonaHUD] [%s] [%s] %s", cat, lvlName, msg))
    end)
end

function Logger.error(category, message)
    Logger.log(Logger.LEVEL.ERROR, category, message)
end

function Logger.warn(category, message)
    Logger.log(Logger.LEVEL.WARN, category, message)
end

function Logger.info(category, message)
    Logger.log(Logger.LEVEL.INFO, category, message)
end

function Logger.debug(category, message)
    Logger.log(Logger.LEVEL.DEBUG, category, message)
end

function Logger.debugRateLimited(category, key, intervalSeconds, message)
    if not Logger.isDebugEnabled() then return end
    local now = os.time()
    local last = Logger.rateLimitTimestamps[key] or 0
    if (now - last) >= intervalSeconds then
        Logger.rateLimitTimestamps[key] = now
        Logger.debug(category, message)
    end
end

Logger.errorWindows = {}
function Logger.errorCapped(category, key, maxCount, message, windowSec)
    windowSec = windowSec or 60
    local now = os.clock()
    local win = Logger.errorWindows[key]
    if not win or (now - win.windowStart >= windowSec) then
        if win and win.suppressedCount > 0 then
            Logger.warn(category, string.format("Error window reset for '%s' (%d suppressed in previous %ds window)", key, win.suppressedCount, windowSec))
        end
        win = { count = 1, windowStart = now, suppressedCount = 0 }
        Logger.errorWindows[key] = win
        Logger.errorCounts[key] = 1
        Logger.error(category, message)
        return
    end

    win.count = win.count + 1
    Logger.errorCounts[key] = win.count
    if win.count <= maxCount then
        Logger.error(category, message)
        if win.count == maxCount then
            Logger.warn(category, string.format("Error threshold reached (%d) for '%s'. Further logs suppressed for %ds window.", maxCount, key, windowSec))
        end
    else
        win.suppressedCount = win.suppressedCount + 1
    end
end

local SafeStorage = {}
_G.SafeStorage = SafeStorage

-- Win32 Constants
local INVALID_HANDLE_VALUE = ffi.cast("HANDLE", -1)
local GENERIC_READ = 0x80000000
local GENERIC_WRITE = 0x40000000
local FILE_SHARE_READ = 1
local FILE_SHARE_WRITE = 2
local CREATE_NEW = 1
local OPEN_EXISTING = 3
local FILE_ATTRIBUTE_NORMAL = 0x80
local INVALID_FILE_ATTRIBUTES = 0xFFFFFFFF

local MOVEFILE_REPLACE_EXISTING = 0x1
local MOVEFILE_WRITE_THROUGH = 0x8

local CP_UTF8 = 65001
local MB_ERR_INVALID_CHARS = 0x00000008

local ERROR_FILE_NOT_FOUND = 2
local ERROR_PATH_NOT_FOUND = 3
local ERROR_ACCESS_DENIED = 5
local ERROR_SHARING_VIOLATION = 32
local ERROR_LOCK_VIOLATION = 33
local ERROR_FILE_EXISTS = 80
local ERROR_DISK_FULL = 112
local ERROR_UNABLE_TO_REMOVE_REPLACED = 1175
local ERROR_UNABLE_TO_MOVE_REPLACEMENT = 1176
local ERROR_UNABLE_TO_MOVE_REPLACEMENT_2 = 1177

-- Максимальный безопасный размер JSON (4 МБ) для защиты от OOM в процессе x86
local MAX_SAFE_JSON_SIZE = 4 * 1024 * 1024

-- Статусы файлов
SafeStorage.FILE_STATUS = {
    EXISTS = "EXISTS",
    NOT_FOUND = "NOT_FOUND",
    ACCESS_DENIED = "ACCESS_DENIED",
    SHARING_VIOLATION = "SHARING_VIOLATION",
    IO_ERROR = "IO_ERROR"
}

local contexts = {}
local currentPid = ffi.C.GetCurrentProcessId()
local seqCounter = 0
local lastWarningTimestamps = {}

-- ----------------------------------------------------------------------------
-- 2. Encoding and Path Utilities (MoonLoader ANSI / UTF-8 safe)
-- ----------------------------------------------------------------------------

function SafeStorage.pathToWide(str)
    if not str or #str == 0 then return nil end

    local sysAcp = ffi.C.GetACP()

    -- Проверка на чистый ASCII
    local isAscii = true
    for i = 1, #str do
        if str:byte(i) >= 128 then
            isAscii = false
            break
        end
    end

    if isAscii then
        local len = ffi.C.MultiByteToWideChar(sysAcp, 0, str, #str, nil, 0)
        if len <= 0 then return nil end
        local buf = ffi.new("wchar_t[?]", len + 1)
        ffi.C.MultiByteToWideChar(sysAcp, 0, str, #str, buf, len)
        buf[len] = 0
        return buf
    end

    -- Для не-ASCII строк: сначала проверяем строгий UTF-8 с флагом MB_ERR_INVALID_CHARS
    local len = ffi.C.MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, str, #str, nil, 0)
    if len > 0 then
        local buf = ffi.new("wchar_t[?]", len + 1)
        ffi.C.MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, str, #str, buf, len)
        buf[len] = 0
        return buf
    end

    -- Если строка не является валидным UTF-8, используем системную ANSI кодовую страницу (CP1251)
    len = ffi.C.MultiByteToWideChar(sysAcp, 0, str, #str, nil, 0)
    if len > 0 then
        local buf = ffi.new("wchar_t[?]", len + 1)
        ffi.C.MultiByteToWideChar(sysAcp, 0, str, #str, buf, len)
        buf[len] = 0
        return buf
    end

    return nil
end

-- Точное определение статуса файла с чтением GetLastError
function SafeStorage.getFileStatus(path)
    local w = SafeStorage.pathToWide(path)
    if not w then return SafeStorage.FILE_STATUS.IO_ERROR, 0 end

    local attr = ffi.C.GetFileAttributesW(w)
    if attr ~= INVALID_FILE_ATTRIBUTES then
        return SafeStorage.FILE_STATUS.EXISTS, 0
    end

    local err = ffi.C.GetLastError()
    if err == ERROR_FILE_NOT_FOUND or err == ERROR_PATH_NOT_FOUND then
        return SafeStorage.FILE_STATUS.NOT_FOUND, err
    elseif err == ERROR_ACCESS_DENIED then
        return SafeStorage.FILE_STATUS.ACCESS_DENIED, err
    elseif err == ERROR_SHARING_VIOLATION or err == ERROR_LOCK_VIOLATION then
        return SafeStorage.FILE_STATUS.SHARING_VIOLATION, err
    else
        return SafeStorage.FILE_STATUS.IO_ERROR, err
    end
end

function SafeStorage.fileExists(path)
    local st, _ = SafeStorage.getFileStatus(path)
    return st == SafeStorage.FILE_STATUS.EXISTS
end

-- Защищённое чтение файла с GetFileSizeEx и контролем пределов размера
function SafeStorage.readFile(path)
    local w = SafeStorage.pathToWide(path)
    if not w then return nil, 0, "INVALID_PATH" end

    local h = ffi.C.CreateFileW(w, GENERIC_READ, FILE_SHARE_READ + FILE_SHARE_WRITE, nil, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, nil)
    if h == INVALID_HANDLE_VALUE then
        local err = ffi.C.GetLastError()
        return nil, err, "OPEN_FAILED"
    end

    local li = ffi.new("LARGE_INTEGER")
    local okSz = ffi.C.GetFileSizeEx(h, li)
    local szErr = 0
    if okSz == 0 then szErr = ffi.C.GetLastError() end

    if okSz == 0 then
        ffi.C.CloseHandle(h)
        return nil, szErr, "GET_SIZE_FAILED"
    end

    local sz = tonumber(li.QuadPart)
    if sz < 0 or sz > MAX_SAFE_JSON_SIZE then
        ffi.C.CloseHandle(h)
        return nil, 0, "FILE_TOO_LARGE"
    end

    if sz == 0 then
        ffi.C.CloseHandle(h)
        return "", 0, "EMPTY_FILE"
    end

    local okAlloc, buf = pcall(ffi.new, "char[?]", sz)
    if not okAlloc or not buf then
        ffi.C.CloseHandle(h)
        return nil, 0, "ALLOC_FAILED"
    end

    local rd = ffi.new("DWORD[1]")
    local okR = ffi.C.ReadFile(h, buf, sz, rd, nil)
    local readErr = 0
    if okR == 0 then readErr = ffi.C.GetLastError() end

    local okC = ffi.C.CloseHandle(h)
    local closeErr = 0
    if okC == 0 then closeErr = ffi.C.GetLastError() end

    if okR == 0 then
        return nil, readErr, "READ_FAILED"
    end

    if rd[0] ~= sz then
        return nil, 0, "PARTIAL_READ"
    end

    if okC == 0 then
        return nil, closeErr, "CLOSE_FAILED"
    end

    return ffi.string(buf, rd[0]), sz, "OK"
end

function SafeStorage.deleteFile(path)
    local w = SafeStorage.pathToWide(path)
    if not w then return false, 0 end
    local ok = ffi.C.DeleteFileW(w)
    local err = 0
    if ok == 0 then err = ffi.C.GetLastError() end
    return ok ~= 0, err
end

-- ----------------------------------------------------------------------------
-- 3. Context Management & Safe Startup State Tracking
-- ----------------------------------------------------------------------------

function SafeStorage.getContext(name)
    if not contexts[name] then
        contexts[name] = {
            name = name,
            state = "UNINITIALIZED",
            loaded = false,
            write_lock = true,
            needs_reload = false,
            pending_save = false,
            save_error_count = 0,
            last_save_attempt = 0,
            last_error = 0,
            consecutive_errors = 0
        }
    end
    return contexts[name]
end

function SafeStorage.isLoaded(name)
    local ctx = SafeStorage.getContext(name)
    return ctx.loaded == true
end

function SafeStorage.setLoaded(name, val)
    local ctx = SafeStorage.getContext(name)
    ctx.loaded = (val == true)
    if ctx.loaded then
        ctx.write_lock = false
        ctx.needs_reload = false
        ctx.consecutive_errors = 0
    end
end

function SafeStorage.needsReload(name)
    local ctx = SafeStorage.getContext(name)
    return ctx.needs_reload == true
end

function SafeStorage.setNeedsReload(name, val)
    local ctx = SafeStorage.getContext(name)
    ctx.needs_reload = (val == true)
    if ctx.needs_reload then
        ctx.write_lock = true
        ctx.loaded = false
    end
end

function SafeStorage.setWriteLock(name, val)
    local ctx = SafeStorage.getContext(name)
    ctx.write_lock = (val == true)
end

function SafeStorage.isWriteLocked(name)
    local ctx = SafeStorage.getContext(name)
    return ctx.write_lock == true or not ctx.loaded
end

function SafeStorage.isPendingSave(name)
    local ctx = SafeStorage.getContext(name)
    return ctx.pending_save == true
end

function SafeStorage.setPendingSave(name, val)
    local ctx = SafeStorage.getContext(name)
    ctx.pending_save = (val == true)
    if not ctx.pending_save then
        ctx.save_error_count = 0
    end
end

function SafeStorage.isTransientSaveError(err)
    if not err then return false end
    local s = tostring(err)
    if s:find("ACCESS_DENIED") or s:find("INVALID") or s:find("RECOVERY_FAILED") or s:find("IO_ERROR") then
        return false
    end
    if s:find("TRANSIENT") or s:find("BUSY") or s:find("LOCKED") or s:find("RELOAD") then
        return true
    end
    return false
end

function SafeStorage.setContextState(name, newState, errCode)
    local ctx = SafeStorage.getContext(name)
    ctx.state = newState
    if errCode then ctx.last_error = errCode end

    if newState == "RECOVERY_FAILED" or newState == "IO_ERROR" then
        ctx.write_lock = true
        ctx.loaded = false
        ctx.needs_reload = false
        ctx.pending_save = false
    elseif newState == "TRANSIENT_IO_BUSY" then
        ctx.write_lock = true
        ctx.loaded = false
        ctx.needs_reload = true
    elseif newState == "HEALTHY" or newState == "RECOVERED" then
        -- Дисковое состояние: файл здоров/восстановлен на диске.
        -- Разделение состояния диска и состояния памяти:
        -- write_lock снимается ТОЛЬКО если данные УЖЕ успешно загружены в память (ctx.loaded == true)
        -- и не требуется перезагрузка (not ctx.needs_reload).
        -- needs_reload НЕ сбрасывается здесь! Только успешное применение JSON сбрасывает needs_reload.
        if ctx.loaded and not ctx.needs_reload then
            ctx.write_lock = false
        else
            ctx.write_lock = true
        end
        ctx.consecutive_errors = 0
    elseif newState == "FIRST_INSTALL" then
        ctx.write_lock = false
        ctx.needs_reload = false
        ctx.loaded = true
        ctx.consecutive_errors = 0
    end
end

local function logRateLimited(key, message)
    local now = os.time()
    local last = lastWarningTimestamps[key] or 0
    if (now - last) >= 15 then
        lastWarningTimestamps[key] = now
        Logger.warn("STORAGE", message)
    end
end

-- ----------------------------------------------------------------------------
-- 4. Temporary File Creation (CREATE_NEW & Immediate GetLastError)
-- ----------------------------------------------------------------------------

function SafeStorage.createUniqueTemp(basePath, payload)
    if not payload then return nil, "NIL_PAYLOAD" end

    for attempt = 1, 50 do
        seqCounter = seqCounter + 1
        local tmpPath = string.format("%s.tmp.%d_%d_%d", basePath, currentPid, os.time(), seqCounter)
        local wTmp = SafeStorage.pathToWide(tmpPath)
        if wTmp then
            local h = ffi.C.CreateFileW(
                wTmp,
                GENERIC_READ + GENERIC_WRITE,
                0,
                nil,
                CREATE_NEW,
                FILE_ATTRIBUTE_NORMAL,
                nil
            )
            local createErr = 0
            if h == INVALID_HANDLE_VALUE then createErr = ffi.C.GetLastError() end

            if h ~= INVALID_HANDLE_VALUE then
                local written = ffi.new("DWORD[1]")
                local okW = ffi.C.WriteFile(h, payload, #payload, written, nil)
                local writeErr = 0
                if okW == 0 then writeErr = ffi.C.GetLastError() end

                local okF = ffi.C.FlushFileBuffers(h)
                local flushErr = 0
                if okF == 0 then flushErr = ffi.C.GetLastError() end

                local okC = ffi.C.CloseHandle(h)
                local closeErr = 0
                if okC == 0 then closeErr = ffi.C.GetLastError() end

                if okW == 0 or written[0] ~= #payload then
                    SafeStorage.deleteFile(tmpPath)
                    return nil, "WRITE_FAILED_" .. writeErr
                end

                if okF == 0 then
                    SafeStorage.deleteFile(tmpPath)
                    return nil, "FLUSH_FAILED_" .. flushErr
                end

                if okC == 0 then
                    SafeStorage.deleteFile(tmpPath)
                    return nil, "CLOSE_FAILED_" .. closeErr
                end

                return tmpPath
            else
                if createErr ~= ERROR_FILE_EXISTS then
                    return nil, "CREATE_FAILED_" .. createErr
                end
            end
        end
    end

    return nil, "TMP_RETRIES_EXHAUSTED"
end

-- ----------------------------------------------------------------------------
-- 5. Non-Destructive Disaster Recovery (Обязательное требование 2.A)
-- ----------------------------------------------------------------------------

function SafeStorage.safeRestore(contextName, mainPath, bakPath, bak1Path, validatorFn)
    local mainSt, _ = SafeStorage.getFileStatus(mainPath)
    if mainSt == SafeStorage.FILE_STATUS.SHARING_VIOLATION then
        SafeStorage.setContextState(contextName, "TRANSIENT_IO_BUSY", ERROR_SHARING_VIOLATION)
        return false, "MAIN_BUSY"
    elseif mainSt == SafeStorage.FILE_STATUS.ACCESS_DENIED then
        SafeStorage.setContextState(contextName, "IO_ERROR", ERROR_ACCESS_DENIED)
        return false, "ACCESS_DENIED"
    end

    -- Проверка: если main уже валиден, восстановление поверх него строго ЗАПРЕЩЕНО!
    if mainSt == SafeStorage.FILE_STATUS.EXISTS then
        local mainC, mainSz, mainRSt = SafeStorage.readFile(mainPath)
        if mainRSt == "OK" and mainSz > 0 and validatorFn(mainC) then
            SafeStorage.setContextState(contextName, "HEALTHY", 0)
            -- НЕ вызываем SafeStorage.setLoaded(contextName, true)!
            -- Дисковый файл исправен, но вызывающий код обязан сам применить данные в память HUD.
            return true, mainPath
        elseif mainRSt == "OPEN_FAILED" and (mainSz == ERROR_SHARING_VIOLATION or mainSz == ERROR_LOCK_VIOLATION) then
            SafeStorage.setContextState(contextName, "TRANSIENT_IO_BUSY", mainSz)
            return false, "MAIN_BUSY"
        elseif mainRSt == "OPEN_FAILED" and mainSz == ERROR_ACCESS_DENIED then
            SafeStorage.setContextState(contextName, "IO_ERROR", ERROR_ACCESS_DENIED)
            return false, "ACCESS_DENIED"
        elseif mainRSt ~= "OK" and mainRSt ~= "EMPTY_FILE" then
            SafeStorage.setContextState(contextName, "IO_ERROR", mainSz)
            return false, "MAIN_READ_IO_ERROR"
        end
    end

    local chosenBak = nil
    local chosenContent = nil
    local hadBusyBak = false
    local hadAccessDeniedBak = false

    local function checkBakCandidate(bPath)
        if not bPath then return end
        local st, err = SafeStorage.getFileStatus(bPath)
        if st == SafeStorage.FILE_STATUS.SHARING_VIOLATION then
            hadBusyBak = true
            return
        elseif st == SafeStorage.FILE_STATUS.ACCESS_DENIED then
            hadAccessDeniedBak = true
            return
        elseif st ~= SafeStorage.FILE_STATUS.EXISTS then
            return
        end

        local c, sz, rSt = SafeStorage.readFile(bPath)
        if rSt == "OK" and sz > 0 and validatorFn(c) then
            chosenBak = bPath
            chosenContent = c
        elseif rSt == "OPEN_FAILED" and (sz == ERROR_SHARING_VIOLATION or sz == ERROR_LOCK_VIOLATION) then
            hadBusyBak = true
        elseif rSt == "OPEN_FAILED" and sz == ERROR_ACCESS_DENIED then
            hadAccessDeniedBak = true
        end
    end

    checkBakCandidate(bakPath)
    if not chosenBak and bak1Path then
        checkBakCandidate(bak1Path)
    end

    if not chosenBak or not chosenContent then
        if hadBusyBak then
            SafeStorage.setContextState(contextName, "TRANSIENT_IO_BUSY", ERROR_SHARING_VIOLATION)
            logRateLimited(contextName, "[Arizona HUD] [SafeStorage] Резервная копия временно заблокирована (код 32). Восстановление отложено.")
            return false, "BACKUP_BUSY"
        elseif hadAccessDeniedBak then
            SafeStorage.setContextState(contextName, "IO_ERROR", ERROR_ACCESS_DENIED)
            return false, "ACCESS_DENIED"
        else
            SafeStorage.setContextState(contextName, "RECOVERY_FAILED", 0)
            return false, "NO_VALID_BACKUP"
        end
    end

    -- Если main существует и повреждён, перемещаем в уникальный диагностический файл (НЕ перезаписывая старые)
    if mainSt == SafeStorage.FILE_STATUS.EXISTS then
        local mainC, mainSz, mainRSt = SafeStorage.readFile(mainPath)
        if mainRSt == "OK" and (mainSz == 0 or not validatorFn(mainC)) then
            seqCounter = seqCounter + 1
            local diagPath = string.format("%s.corrupted.%d_%d_%d", mainPath, currentPid, os.time(), seqCounter)
            local wDiag = SafeStorage.pathToWide(diagPath)
            local wMain = SafeStorage.pathToWide(mainPath)
            if wDiag and wMain then
                local okMv = ffi.C.MoveFileExW(wMain, wDiag, MOVEFILE_WRITE_THROUGH)
                if okMv == 0 then
                    local mvErr = ffi.C.GetLastError()
                    logRateLimited(contextName, "[Arizona HUD] [SafeStorage] Не удалось переместить повреждённый main (код " .. mvErr .. ")")
                end
            end
        end
    end

    local tmpRestore, tmpErr = SafeStorage.createUniqueTemp(mainPath, chosenContent)
    if not tmpRestore then
        SafeStorage.setContextState(contextName, "RECOVERY_FAILED", 0)
        return false, "RESTORE_TMP_FAILED"
    end

    local checkContent, _, checkRSt = SafeStorage.readFile(tmpRestore)
    if checkRSt ~= "OK" or checkContent ~= chosenContent or not validatorFn(checkContent) then
        SafeStorage.deleteFile(tmpRestore)
        SafeStorage.setContextState(contextName, "RECOVERY_FAILED", 0)
        return false, "RESTORE_VERIFY_FAILED"
    end

    local wTmp = SafeStorage.pathToWide(tmpRestore)
    local wMain = SafeStorage.pathToWide(mainPath)
    local okM = ffi.C.MoveFileExW(wTmp, wMain, MOVEFILE_REPLACE_EXISTING + MOVEFILE_WRITE_THROUGH)
    local moveErr = 0
    if okM == 0 then moveErr = ffi.C.GetLastError() end

    if okM == 0 then
        SafeStorage.deleteFile(tmpRestore)
        SafeStorage.setContextState(contextName, "RECOVERY_FAILED", moveErr)
        return false, "RESTORE_MOVE_FAILED_" .. moveErr
    end

    local finalC, _, finalRSt = SafeStorage.readFile(mainPath)
    if finalRSt ~= "OK" or finalC ~= chosenContent or not validatorFn(finalC) then
        SafeStorage.setContextState(contextName, "RECOVERY_FAILED", 0)
        return false, "FINAL_MAIN_VERIFY_FAILED"
    end

    -- Гарантия: исходный бэкап остался нетронутым на диске
    local verifyBakSt, _ = SafeStorage.getFileStatus(chosenBak)
    if verifyBakSt ~= SafeStorage.FILE_STATUS.EXISTS then
        SafeStorage.setContextState(contextName, "RECOVERY_FAILED", 0)
        return false, "BACKUP_MISSING_AFTER_RESTORE"
    end

    SafeStorage.setContextState(contextName, "RECOVERED", 0)
    Logger.warn("STORAGE", string.format("Storage restored from backup: %s (source: %s)", contextName, tostring(chosenBak)))
    return true, chosenBak
end

-- ----------------------------------------------------------------------------
-- 6. Two-Generation Atomic Save with Strict Backup Status & Recovery Safety
-- ----------------------------------------------------------------------------

function SafeStorage.safeSave(contextName, mainPath, bakPath, bak1Path, payload, validatorFn)
    local ctx = SafeStorage.getContext(contextName)

    -- Если запись заблокирована (IO_ERROR, RECOVERY_FAILED, TRANSIENT_IO_BUSY)
    if ctx.write_lock and ctx.state ~= "UNINITIALIZED" then
        if ctx.needs_reload then
            return false, "NEEDS_RELOAD_BEFORE_SAVE"
        end
        return false, "WRITE_LOCKED_STATE_" .. tostring(ctx.state)
    end

    if not payload or #payload == 0 or not validatorFn(payload) then
        SafeStorage.setContextState(contextName, "IO_ERROR", 0)
        return false, "INVALID_PAYLOAD"
    end

    local wMain = SafeStorage.pathToWide(mainPath)
    local wBak = SafeStorage.pathToWide(bakPath)
    local wBak1 = bak1Path and SafeStorage.pathToWide(bak1Path)

    -- Анализ статуса основного файла
    local mainSt, mainErr = SafeStorage.getFileStatus(mainPath)

    -- Защита от перезаписи: если main существует на диске, но данные не загружены в память
    if mainSt == SafeStorage.FILE_STATUS.EXISTS and (not ctx.loaded or ctx.needs_reload) then
        if ctx.needs_reload then
            return false, "NEEDS_RELOAD_BEFORE_SAVE"
        end
        return false, "WRITE_LOCKED_STATE_" .. tostring(ctx.state)
    end

    if mainSt == SafeStorage.FILE_STATUS.NOT_FOUND then
        local bakSt, _ = SafeStorage.getFileStatus(bakPath)
        local bak1St = bak1Path and SafeStorage.getFileStatus(bak1Path) or SafeStorage.FILE_STATUS.NOT_FOUND

        if bakSt == SafeStorage.FILE_STATUS.EXISTS or bak1St == SafeStorage.FILE_STATUS.EXISTS then
            -- Main подтверждённо отсутствует, но бэкапы есть -> восстанавливаемся
            local recOk, recErr = SafeStorage.safeRestore(contextName, mainPath, bakPath, bak1Path, validatorFn)
            if not recOk then
                return false, "RESTORE_FAILED_BEFORE_SAVE"
            end
        elseif bakSt == SafeStorage.FILE_STATUS.NOT_FOUND and bak1St == SafeStorage.FILE_STATUS.NOT_FOUND then
            -- Истинный первый запуск: бэкапов нет, main нет
            local tmpPath, tmpErr = SafeStorage.createUniqueTemp(mainPath, payload)
            if not tmpPath then
                SafeStorage.setContextState(contextName, "IO_ERROR", 0)
                return false, "TMP_FAILED"
            end
            local wTmp = SafeStorage.pathToWide(tmpPath)
            local okM = ffi.C.MoveFileExW(wTmp, wMain, MOVEFILE_WRITE_THROUGH)
            local moveErr = 0
            if okM == 0 then moveErr = ffi.C.GetLastError() end

            if okM == 0 then
                SafeStorage.deleteFile(tmpPath)
                SafeStorage.setContextState(contextName, "IO_ERROR", moveErr)
                return false, "INITIAL_MOVE_FAILED_" .. moveErr
            end
            SafeStorage.setContextState(contextName, "HEALTHY", 0)
            SafeStorage.setLoaded(contextName, true)
            SafeStorage.setPendingSave(contextName, false)
            return true
        else
            -- Бэкапы не NOT_FOUND (например, ACCESS_DENIED) -> не создаем поверх!
            SafeStorage.setContextState(contextName, "IO_ERROR", 0)
            return false, "BACKUP_STATUS_UNCERTAIN"
        end
    elseif mainSt == SafeStorage.FILE_STATUS.ACCESS_DENIED then
        SafeStorage.setContextState(contextName, "IO_ERROR", ERROR_ACCESS_DENIED)
        logRateLimited(contextName, "[Arizona HUD] [SafeStorage] Ошибка доступа к файлу (код 5). Сохранение отклонено.")
        return false, "MAIN_ACCESS_DENIED"
    elseif mainSt == SafeStorage.FILE_STATUS.SHARING_VIOLATION then
        logRateLimited(contextName, "[Arizona HUD] [SafeStorage] Файл занят другим процессом (код 32). Сохранение отложено.")
        return false, "TRANSIENT_FILE_LOCKED"
    elseif mainSt == SafeStorage.FILE_STATUS.IO_ERROR then
        SafeStorage.setContextState(contextName, "IO_ERROR", mainErr)
        return false, "MAIN_IO_ERROR"
    end

    -- Main существует на диске (mainSt == EXISTS): проверяем содержимое
    local existingMain, szOrErr, readStatus = SafeStorage.readFile(mainPath)
    if readStatus ~= "OK" then
        if szOrErr == ERROR_SHARING_VIOLATION or szOrErr == ERROR_LOCK_VIOLATION then
            logRateLimited(contextName, "[Arizona HUD] [SafeStorage] Файл временно занят (код " .. szOrErr .. "). Сохранение отложено.")
            return false, "TRANSIENT_FILE_LOCKED"
        elseif szOrErr == ERROR_ACCESS_DENIED then
            SafeStorage.setContextState(contextName, "IO_ERROR", ERROR_ACCESS_DENIED)
            return false, "MAIN_ACCESS_DENIED"
        else
            -- I/O сбой чтения (не доказанное повреждение JSON, а аппаратный/файловый отказ!)
            -- ЗАПРЕЩЕНО заменять main более старым бэкапом!
            logRateLimited(contextName, "[Arizona HUD] [SafeStorage] Ошибка ввода-вывода при чтении (код " .. tostring(szOrErr) .. "). Восстановление отложено.")
            return false, "MAIN_READ_IO_ERROR"
        end
    else
        -- Файл прочитан: только если validatorFn вернул false, файл подтверждённо повреждён
        local isMainValid = (szOrErr > 0 and validatorFn(existingMain))
        if not isMainValid then
            local recOk, recErr = SafeStorage.safeRestore(contextName, mainPath, bakPath, bak1Path, validatorFn)
            if not recOk then
                return false, "RESTORE_CORRUPTED_FAILED"
            end
        end
    end

    -- Создание уникального временного файла
    local tmpPath, tmpErr = SafeStorage.createUniqueTemp(mainPath, payload)
    if not tmpPath then
        ctx.consecutive_errors = ctx.consecutive_errors + 1
        if ctx.consecutive_errors >= 5 then
            SafeStorage.setContextState(contextName, "IO_ERROR", 0)
            logRateLimited(contextName, "[Arizona HUD] [SafeStorage] Критическая ошибка: не удалось создать временный файл. Запись остановлена.")
        else
            logRateLimited(contextName, "[Arizona HUD] [SafeStorage] Ошибка создания временного файла. Сохранение отложено.")
        end
        return false, "TMP_FAILED"
    end
    local wTmp = SafeStorage.pathToWide(tmpPath)

    -- Шаг A: Ротация существующего .bak в .bak.1 с проверкой getFileStatus
    if bak1Path then
        local bakSt, bakErr = SafeStorage.getFileStatus(bakPath)
        if bakSt == SafeStorage.FILE_STATUS.EXISTS then
            local bakContent, bakSz, bakRSt = SafeStorage.readFile(bakPath)
            if bakRSt == "OK" and bakSz > 0 and validatorFn(bakContent) then
                local bak1St, bak1Err = SafeStorage.getFileStatus(bak1Path)
                if bak1St == SafeStorage.FILE_STATUS.SHARING_VIOLATION then
                    SafeStorage.deleteFile(tmpPath)
                    logRateLimited(contextName, "[Arizona HUD] [SafeStorage] Резервная копия второго поколения занята (код 32). Сохранение отложено.")
                    return false, "TRANSIENT_ROTATION_BUSY"
                elseif bak1St == SafeStorage.FILE_STATUS.ACCESS_DENIED then
                    SafeStorage.deleteFile(tmpPath)
                    SafeStorage.setContextState(contextName, "IO_ERROR", ERROR_ACCESS_DENIED)
                    return false, "ROTATION_ACCESS_DENIED"
                end

                local okRot = ffi.C.MoveFileExW(wBak, wBak1, MOVEFILE_REPLACE_EXISTING + MOVEFILE_WRITE_THROUGH)
                local rotErr = 0
                if okRot == 0 then rotErr = ffi.C.GetLastError() end

                if okRot == 0 then
                    SafeStorage.deleteFile(tmpPath)
                    if rotErr == ERROR_SHARING_VIOLATION or rotErr == ERROR_LOCK_VIOLATION then
                        logRateLimited(contextName, "[Arizona HUD] [SafeStorage] Резервная копия занята сторонним процессом (код " .. rotErr .. "). Сохранение отложено.")
                        return false, "TRANSIENT_ROTATION_BUSY"
                    else
                        SafeStorage.setContextState(contextName, "IO_ERROR", rotErr)
                        return false, "ROTATION_FAILED_" .. rotErr
                    end
                end
            end
        elseif bakSt == SafeStorage.FILE_STATUS.SHARING_VIOLATION then
            SafeStorage.deleteFile(tmpPath)
            logRateLimited(contextName, "[Arizona HUD] [SafeStorage] Резервная копия занята (код 32). Сохранение отложено.")
            return false, "TRANSIENT_ROTATION_BUSY"
        elseif bakSt == SafeStorage.FILE_STATUS.ACCESS_DENIED then
            SafeStorage.deleteFile(tmpPath)
            SafeStorage.setContextState(contextName, "IO_ERROR", ERROR_ACCESS_DENIED)
            return false, "ROTATION_ACCESS_DENIED"
        elseif bakSt == SafeStorage.FILE_STATUS.IO_ERROR then
            SafeStorage.deleteFile(tmpPath)
            SafeStorage.setContextState(contextName, "IO_ERROR", bakErr)
            return false, "ROTATION_IO_ERROR"
        end
        -- Если bakSt == NOT_FOUND: ротация не требуется, продолжаем
    end

    -- Шаг B: Замена основного файла через ReplaceFileW
    local okRep = ffi.C.ReplaceFileW(wMain, wTmp, wBak, 0, nil, nil)
    local repErr = 0
    if okRep == 0 then repErr = ffi.C.GetLastError() end

    if okRep == 0 then
        -- Анализ состояния файлов после ReplaceFileW (не удаляем tmpPath вслепую)
        local mainPostSt, _ = SafeStorage.getFileStatus(mainPath)
        local bakPostSt, _ = SafeStorage.getFileStatus(bakPath)

        if repErr == ERROR_SHARING_VIOLATION or repErr == ERROR_LOCK_VIOLATION then
            SafeStorage.deleteFile(tmpPath)
            logRateLimited(contextName, "[Arizona HUD] [SafeStorage] Файл занят другим процессом (код " .. repErr .. "). Сохранение отложено, данные в памяти сохранены.")
            return false, "TRANSIENT_FILE_LOCKED"
        end

        if repErr == ERROR_UNABLE_TO_REMOVE_REPLACED then -- 1175
            SafeStorage.deleteFile(tmpPath)
            return false, "REPLACE_FAILED_1175"
        elseif repErr == ERROR_UNABLE_TO_MOVE_REPLACEMENT or repErr == ERROR_UNABLE_TO_MOVE_REPLACEMENT_2 then -- 1176 / 1177
            -- Проверяем фактическое состояние main: не заменяем валидный main!
            local checkMainValid = false
            if mainPostSt == SafeStorage.FILE_STATUS.EXISTS then
                local curC, curSz, curRSt = SafeStorage.readFile(mainPath)
                if curRSt == "OK" and curSz > 0 and validatorFn(curC) then
                    checkMainValid = true
                end
            end

            if not checkMainValid and bakPostSt == SafeStorage.FILE_STATUS.EXISTS then
                SafeStorage.safeRestore(contextName, mainPath, bakPath, bak1Path, validatorFn)
            end
            SafeStorage.setContextState(contextName, "IO_ERROR", repErr)
            return false, "REPLACE_FAILED_" .. repErr
        else
            SafeStorage.deleteFile(tmpPath)
            ctx.consecutive_errors = ctx.consecutive_errors + 1
            if ctx.consecutive_errors >= 3 or repErr == ERROR_ACCESS_DENIED or repErr == ERROR_DISK_FULL then
                SafeStorage.setContextState(contextName, "IO_ERROR", repErr)
                logRateLimited(contextName, "[Arizona HUD] [SafeStorage] Фатальная ошибка сохранения (код " .. repErr .. "). Автосохранение остановлено.")
            end
            return false, "REPLACE_FAILED_" .. repErr
        end
    end

    -- Шаг C: Контрольная верификация
    local savedMain, _, sRSt = SafeStorage.readFile(mainPath)
    if sRSt ~= "OK" or savedMain ~= payload then
        SafeStorage.setContextState(contextName, "IO_ERROR", 0)
        return false, "POST_VERIFY_FAILED"
    end

    SafeStorage.setContextState(contextName, "HEALTHY", 0)
    SafeStorage.setLoaded(contextName, true)
    SafeStorage.setPendingSave(contextName, false)
    Logger.debug("STORAGE", string.format("Storage save completed: %s", contextName))
    return true
end

-- ----------------------------------------------------------------------------
-- 7. Startup Assessment with Strict Error Segregation
-- ----------------------------------------------------------------------------

function SafeStorage.assessStateOnStartup(contextName, mainPath, bakPath, bak1Path, validatorFn)
    local mainSt, mainErr = SafeStorage.getFileStatus(mainPath)
    local bakSt, bakErr = bakPath and SafeStorage.getFileStatus(bakPath) or SafeStorage.FILE_STATUS.NOT_FOUND, 0
    local bak1St, bak1Err = bak1Path and SafeStorage.getFileStatus(bak1Path) or SafeStorage.FILE_STATUS.NOT_FOUND, 0

    -- Если ошибка доступа — категорически не сбрасываем конфигурацию!
    if mainSt == SafeStorage.FILE_STATUS.ACCESS_DENIED or bakSt == SafeStorage.FILE_STATUS.ACCESS_DENIED or bak1St == SafeStorage.FILE_STATUS.ACCESS_DENIED then
        SafeStorage.setContextState(contextName, "IO_ERROR", ERROR_ACCESS_DENIED)
        logRateLimited(contextName, "[Arizona HUD] [SafeStorage] Ошибка доступа к файлам конфигурации (код 5). Запись заблокирована для защиты данных.")
        return "IO_ERROR"
    end

    if mainSt == SafeStorage.FILE_STATUS.IO_ERROR or bakSt == SafeStorage.FILE_STATUS.IO_ERROR or bak1St == SafeStorage.FILE_STATUS.IO_ERROR then
        SafeStorage.setContextState(contextName, "IO_ERROR", mainErr or 0)
        return "IO_ERROR"
    end

    -- Если main временно заблокирован
    if mainSt == SafeStorage.FILE_STATUS.SHARING_VIOLATION then
        SafeStorage.setContextState(contextName, "TRANSIENT_IO_BUSY", ERROR_SHARING_VIOLATION)
        logRateLimited(contextName, "[Arizona HUD] [SafeStorage] Файл конфигурации временно заблокирован при запуске (код 32). Требуется повторная загрузка.")
        return "TRANSIENT_IO_BUSY"
    end

    -- Истинный FIRST_INSTALL: только если ВСЕ файлы подтверждённо NOT_FOUND
    if mainSt == SafeStorage.FILE_STATUS.NOT_FOUND and bakSt == SafeStorage.FILE_STATUS.NOT_FOUND and bak1St == SafeStorage.FILE_STATUS.NOT_FOUND then
        SafeStorage.setContextState(contextName, "FIRST_INSTALL", 0)
        return "FIRST_INSTALL"
    end

    -- Main подтверждённо отсутствует, но есть бэкапы: авария, восстанавливаем
    if mainSt == SafeStorage.FILE_STATUS.NOT_FOUND then
        if bakSt == SafeStorage.FILE_STATUS.EXISTS or bak1St == SafeStorage.FILE_STATUS.EXISTS or bakSt == SafeStorage.FILE_STATUS.SHARING_VIOLATION or bak1St == SafeStorage.FILE_STATUS.SHARING_VIOLATION then
            local okRec, recSrc = SafeStorage.safeRestore(contextName, mainPath, bakPath, bak1Path, validatorFn)
            if okRec then
                SafeStorage.setContextState(contextName, "RECOVERED", 0)
                local recC, _, recRSt = SafeStorage.readFile(mainPath)
                return "RECOVERED", recC
            elseif recSrc == "BACKUP_BUSY" then
                SafeStorage.setContextState(contextName, "TRANSIENT_IO_BUSY", ERROR_SHARING_VIOLATION)
                return "TRANSIENT_IO_BUSY"
            else
                SafeStorage.setContextState(contextName, "RECOVERY_FAILED", 0)
                return "RECOVERY_FAILED"
            end
        end
    end

    -- Main существует: проверяем здоровье
    if mainSt == SafeStorage.FILE_STATUS.EXISTS then
        local c, sz, rSt = SafeStorage.readFile(mainPath)
        if rSt == "OK" and sz > 0 and validatorFn(c) then
            SafeStorage.setContextState(contextName, "HEALTHY", 0)
            return "HEALTHY", c
        end

        if rSt == "OPEN_FAILED" and (sz == ERROR_SHARING_VIOLATION or sz == ERROR_LOCK_VIOLATION) then
            SafeStorage.setContextState(contextName, "TRANSIENT_IO_BUSY", sz)
            logRateLimited(contextName, "[Arizona HUD] [SafeStorage] Файл конфигурации временно заблокирован при открытии. Восстановление отложено.")
            return "TRANSIENT_IO_BUSY"
        end

        if rSt == "OPEN_FAILED" and sz == ERROR_ACCESS_DENIED then
            SafeStorage.setContextState(contextName, "IO_ERROR", ERROR_ACCESS_DENIED)
            return "IO_ERROR"
        end

        -- Ошибка чтения, НЕ доказавшая повреждение JSON (GET_SIZE_FAILED, READ_FAILED, etc.):
        -- НЕ вызываем safeRestore, чтобы не затереть файл!
        if rSt ~= "OK" and rSt ~= "EMPTY_FILE" then
            SafeStorage.setContextState(contextName, "IO_ERROR", sz)
            logRateLimited(contextName, "[Arizona HUD] [SafeStorage] Ошибка чтения файла (статус " .. tostring(rSt) .. "). Восстановление отложено во избежание потери данных.")
            return "IO_ERROR"
        end

        -- ТОЛЬКО ЕСЛИ файл успешно прочитан (rSt == "OK" или "EMPTY_FILE"), но JSON повреждён:
        local okRec, recSrc = SafeStorage.safeRestore(contextName, mainPath, bakPath, bak1Path, validatorFn)
        if okRec then
            SafeStorage.setContextState(contextName, "RECOVERED", 0)
            local recC, _, recRSt = SafeStorage.readFile(mainPath)
            return "RECOVERED", recC
        elseif recSrc == "BACKUP_BUSY" then
            SafeStorage.setContextState(contextName, "TRANSIENT_IO_BUSY", ERROR_SHARING_VIOLATION)
            return "TRANSIENT_IO_BUSY"
        else
            SafeStorage.setContextState(contextName, "RECOVERY_FAILED", 0)
            return "RECOVERY_FAILED"
        end
    end

    SafeStorage.setContextState(contextName, "IO_ERROR", 0)
    return "IO_ERROR"
end

-- ----------------------------------------------------------------------------
-- 8. Built-in Format Validators
-- ----------------------------------------------------------------------------

function SafeStorage.isFiniteNumber(n)
    return type(n) == "number" and n == n and n ~= math.huge and n ~= -math.huge
end

local MIN_MONEY_LIMIT = -1000000000000000 -- -1e15 (-1 quadrillion)
local MAX_MONEY_LIMIT =  1000000000000000 -- +1e15 (+1 quadrillion)
SafeStorage.MIN_MONEY_LIMIT = MIN_MONEY_LIMIT
SafeStorage.MAX_MONEY_LIMIT = MAX_MONEY_LIMIT

function SafeStorage.validateDailyMoney(str, decodeJsonFn)
    if not str or #str == 0 then return false end
    if not decodeJsonFn then return false end
    local ok, data = pcall(decodeJsonFn, str)
    if not ok or type(data) ~= "table" then return false end

    -- Отклоняем неизвестные версии JSON
    if data.version ~= nil and data.version ~= 1 and data.version ~= 2 and data.version ~= "1" and data.version ~= "2" then
        return false
    end

    -- Формат v2
    if data.version == 2 or data.version == "2" or (type(data.profiles) == "table" and data.version ~= nil) then
        if type(data.profiles) ~= "table" then return false end
        for pKey, pData in pairs(data.profiles) do
            if type(pKey) ~= "string" or #pKey == 0 then return false end
            if type(pData) ~= "table" then return false end
            local tot = pData.total
            if not SafeStorage.isFiniteNumber(tot) or tot < MIN_MONEY_LIMIT or tot > MAX_MONEY_LIMIT then return false end
            if pData.date ~= nil and type(pData.date) ~= "string" then return false end
            if pData.history ~= nil then
                if type(pData.history) ~= "table" then return false end
                for dKey, dVal in pairs(pData.history) do
                    if not SafeStorage.isFiniteNumber(dVal) or dVal < MIN_MONEY_LIMIT or dVal > MAX_MONEY_LIMIT then return false end
                end
            end
        end
        return true
    end

    -- Формат legacy v1: в реальном ArizonaHUD v1 всегда есть date или history
    if data.date ~= nil or data.history ~= nil then
        if data.date ~= nil and type(data.date) ~= "string" then return false end
        if data.total ~= nil then
            if not SafeStorage.isFiniteNumber(data.total) or data.total < MIN_MONEY_LIMIT or data.total > MAX_MONEY_LIMIT then return false end
        end
        if data.history ~= nil then
            if type(data.history) ~= "table" then return false end
            for dKey, dVal in pairs(data.history) do
                if not SafeStorage.isFiniteNumber(dVal) or dVal < MIN_MONEY_LIMIT or dVal > MAX_MONEY_LIMIT then return false end
            end
        end
        return true
    end

    return false
end

function SafeStorage.validateWidgetConfig(str, decodeJsonFn)
    if not str or #str == 0 then return false end
    if not decodeJsonFn then return false end
    local ok, data = pcall(decodeJsonFn, str)
    if not ok or type(data) ~= "table" then return false end

    if type(data.enabled) ~= "boolean" then return false end
    if data.theme ~= nil then
        if type(data.theme) ~= "string" then return false end
        local validThemes = { amethyst=true, blood=true, ice=true, gold=true, toxic=true, neon=true }
        if not validThemes[data.theme] then return false end
    end
    if data.frameStyle ~= nil then
        if type(data.frameStyle) ~= "string" then return false end
        local validStyles = { solid=true, cyber=true, bracket=true, minimal=true, none=true, alt=true, winter=true, tactical=true }
        if not validStyles[data.frameStyle] then return false end
    end
    if data.frameAnim ~= nil and type(data.frameAnim) ~= "boolean" then return false end
    if data.glow ~= nil then
        if not SafeStorage.isFiniteNumber(data.glow) or data.glow < 0 or data.glow > 100 then return false end
    end
    if data.damage ~= nil and (type(data.damage) ~= "table" or type(data.damage.enabled) ~= "boolean") then return false end
    if data.payday ~= nil and (type(data.payday) ~= "table" or type(data.payday.enabled) ~= "boolean") then return false end
    if data.time ~= nil and (type(data.time) ~= "table" or type(data.time.enabled) ~= "boolean") then return false end
    if data.radar ~= nil then
        if type(data.radar) ~= "table" or type(data.radar.enabled) ~= "boolean" then return false end
        if data.radar.frameStyle ~= nil then
            local validStyles = { solid=true, cyber=true, bracket=true, minimal=true, none=true, follow=true, alt=true, winter=true, tactical=true }
            if not validStyles[data.radar.frameStyle] then return false end
        end
        if data.radar.offsetX ~= nil then
            if not SafeStorage.isFiniteNumber(data.radar.offsetX) or data.radar.offsetX < -500 or data.radar.offsetX > 500 then return false end
        end
        if data.radar.offsetY ~= nil then
            if not SafeStorage.isFiniteNumber(data.radar.offsetY) or data.radar.offsetY < -500 or data.radar.offsetY > 500 then return false end
        end
        if data.radar.scale ~= nil then
            if not SafeStorage.isFiniteNumber(data.radar.scale) or data.radar.scale < 40 or data.radar.scale > 200 then return false end
        end
    end
    return true
end

-- Extra backup and reconciliation state
local widgetConfigBak1Path = getWorkingDirectory() .. "\\cef\\widget_config.json.bak.1"
local dailyBakPath         = getWorkingDirectory() .. "\\cef\\daily_money.json.bak"
local dailyBak1Path        = getWorkingDirectory() .. "\\cef\\daily_money.json.bak.1"
local pendingDeltas        = {} -- pendingDeltas[pKey][date] = delta
local widgetModifiedFields = {} -- tracks modified fields during lock
local devToolsInstance = nil
local widgetPersistedState = nil
local notifyCefMenuConfigUpdated = nil
local authoritativeRevision = 0
local pendingExternalConfigNotifyOrigin = nil

local function attachDevToolsInstance(dt)
    devToolsInstance = dt
    if dt then
        if dt.persistedRevision and dt.persistedRevision < authoritativeRevision then
            dt.persistedRevision = authoritativeRevision
        elseif dt.persistedRevision and dt.persistedRevision > authoritativeRevision then
            authoritativeRevision = dt.persistedRevision
        end

        local origWithStorageTransaction = dt.withStorageTransaction
        if origWithStorageTransaction and not dt._arzhudWrapped then
            dt._arzhudWrapped = true
            dt.withStorageTransaction = function(self, callback, fields, isSave)
                local wasDepth = self.storageDepth
                local ok, err = origWithStorageTransaction(self, callback, fields, isSave)
                if not wasDepth and ok and isSave then
                    if self.persistedRevision and self.persistedRevision > authoritativeRevision then
                        authoritativeRevision = self.persistedRevision
                    end
                    local orig = pendingExternalConfigNotifyOrigin or "devtools"
                    pendingExternalConfigNotifyOrigin = nil
                    if orig ~= "cef_menu" and notifyCefMenuConfigUpdated then
                        notifyCefMenuConfigUpdated(orig)
                    end
                elseif not wasDepth and not ok then
                    pendingExternalConfigNotifyOrigin = nil
                end
                return ok, err
            end
        end
    end
end

local function notifyWidgetFieldModified(field, val)
    if devToolsInstance and devToolsInstance.notifyExternalChange then
        devToolsInstance:notifyExternalChange(field, val)
    end
end
local function markWidgetModified(field)
    if field then
        widgetModifiedFields[field] = true
    end
end
local function getWidgetModifiedFields()
    return widgetModifiedFields
end

local function validateWidgetConfig(str)
    return SafeStorage.validateWidgetConfig(str, decodeJson)
end

local function validateDailyMoney(str)
    return SafeStorage.validateDailyMoney(str, decodeJson)
end

local dangerZones = {
    { -75.382102966309, -395.57412719727, 17.48748588562,  -299.20812988281 },
    { 2494.7976074219,  2619.8283691406,  2749.1276855469, 2857.3400878906 },
    { 96.34831237793,   1798.3999023438,  275.08535766602, 1941.4819335938 },
    { 2720.6770019531,  -2581.1293945313, 2859.6684570313, -2325.9519042969 },
    { -1577.1243896484, 253.79521179199,  -1207.056640625, 513.81915283203 },
    { 2118.3879394531,  -1746.1513671875, 2179.1879882813, -1667.2708740234 }, -- [GomezTools] y были перепутаны
}

local events = {
    ["event.player.updateMoney"] = true,
    ["event.arizonahud.serverInfo"] = true,
    ["event.arizonahud.playerSatiety"] = true,
    ["event.arizonahud.playerWanted"] = true,
    ["event.arizonahud.playerPower"] = true,
    ["event.hudViceCity.serverInfo"] = true,
    ["event.hudViceCity.updateServerInfo"] = true,
    ["event.hudViceCity.updateSatiety"] = true,
    ["event.hudViceCity.updateWantedLevel"] = true,
    ["event.hudViceCity.updateWanted"] = true, -- [GomezTools] hud.js ждёт это имя
    ["event.arizonahud.playerPotionInfo"] = true,
    ["event.hudViceCity.updatePotionInfo"] = true,
    ["event.arizonahud.vehicleLiters"] = true,
    ["event.arizonahud.vehicleMileage"] = true,
    ["event.arizonahud.vehicleDoor"] = true,
    ["event.arizonahud.vehiclePower"] = true,
    ["event.arizonahud.vehiclePowerIsActive"] = true,
}

-- Полный список серверов Arizona RP для точного распознавания из hostname и командной строки
local knownServers = {
    { pattern = "phoenix",     title = "Phoenix" },
    { pattern = "tucson",      title = "Tucson" },
    { pattern = "scottdale",   title = "Scottdale" },
    { pattern = "chandler",    title = "Chandler" },
    { pattern = "brainburg",   title = "BrainBurg" },
    { pattern = "saint%s*%-?rose", title = "SaintRose" },
    { pattern = "mesa",        title = "Mesa" },
    { pattern = "red%s*%-?rock",   title = "Red-Rock" },
    { pattern = "yuma",        title = "Yuma" },
    { pattern = "surprise",    title = "Surprise" },
    { pattern = "prescott",    title = "Prescott" },
    { pattern = "glendale",    title = "Glendale" },
    { pattern = "kingman",     title = "Kingman" },
    { pattern = "winslow",     title = "Winslow" },
    { pattern = "payson",      title = "Payson" },
    { pattern = "gilbert",     title = "Gilbert" },
    { pattern = "show%s*%-?low",   title = "Show-Low" },
    { pattern = "casa%s*%-?grande", title = "Casa-Grande" },
    { pattern = "page",        title = "Page" },
    { pattern = "sun%s*%-?city",   title = "Sun-City" },
    { pattern = "queen%s*%-?creek", title = "Queen-Creek" },
    { pattern = "sedona",      title = "Sedona" },
    { pattern = "holiday",     title = "Holiday" },
    { pattern = "wednesday",   title = "Wednesday" },
    { pattern = "yava",        title = "Yava" },
    { pattern = "faraway",     title = "Faraway" },
    { pattern = "bumble%s*%-?bee", title = "BumbleBee" },
    { pattern = "christmas",   title = "Christmas" },
    { pattern = "mirage",      title = "Mirage" },
    { pattern = "love",        title = "Love" },
    { pattern = "drake",       title = "Drake" },
    { pattern = "space",       title = "Space" },
    { pattern = "home",        title = "Home" },
    { pattern = "vice%s*%-?city",  title = "Vice City" },
}

local hudInjected = false
local isInjecting = false

-- Stability A.1: CEF Injection & Recovery State Machine
local INJ_STATE = {
    NOT_READY = "NOT_READY",
    INSTALLING = "INSTALLING",
    WAITING_FOR_READY = "WAITING_FOR_READY",
    READY = "READY",
    RECOVERY_PENDING = "RECOVERY_PENDING",
    FAILED = "FAILED",
    DISCONNECTED = "DISCONNECTED"
}

local INJECT_READY_TIMEOUT_MS = 5000
local INJECT_MAX_AUTO_RETRIES = 3
local INJECT_BACKOFF_SCHEDULE_MS = { 1000, 3000, 8000 }
local INJECT_CHURN_WINDOW_MS = 120000
local INJECT_MAX_AUTO_RELOADS_IN_WINDOW = 3
local APP_VERSION_COOLDOWN_MS = 10000
local APP_VERSION_DEDUP_MS = 30000
local CEF_PROBE_COOLDOWN_MS = 2500
local CEF_PROBE_TIMEOUT_MS = 2500
local CEF_PROBE_OVERLOAD_EXTENSION_MS = 1500
local CEF_WATCHDOG_INTERVAL_MS = 10000
local COMPONENT_READY_TIMEOUT_MS = 5000
local REQUIRED_HUD_COMPONENTS = { "widgets", "radar" } -- [GomezTools] меню теперь общее, /gomez
local TARGET_SVELTE_VERSION_EVENT = "onSvelteAppVersion"
local MAX_SVELTE_PACKET_INSPECT_LEN = 4096

local hudInj = {
    state = INJ_STATE.NOT_READY,
    installStage = "NOT_READY",
    generation = 0,
    installId = 0,
    activeSessionId = nil,
    activeReason = "none",
    isManual = false,
    lastReadyGen = 0,
    lastReadyInstallId = 0,
    lastReadySessionId = nil,
    lastReadyAtMs = nil,
    readyWaitDeadlineMs = nil,
    componentWaitDeadlineMs = nil,
    nextWatchdogAtMs = nil,
    autoRetryCount = 0,
    autoRetriesExhausted = false,
    autoCircuitOpen = false,
    recoveryDeadlineMs = nil,
    recoveryReason = nil,
    recoverySource = nil,
    autoReloadTimestamps = {},
    lastAppVersionMs = nil,
    lastAppVersionKey = nil,
    lastProbeSentMs = nil,
    probeSeq = 0,
    activeProbe = nil,
    lastProbeConfirmedAtMs = nil,
    lastProbeSource = nil,
    lastPktDiagMs = {},
    lastDupDiagMs = {},
    handledFailureInstallId = nil,
    handledComponentFailureKeys = {},
    lastFailureReason = nil,
    lastCancelReason = nil,
    lastSkipReason = nil,
    lastTransferSizeKb = 0,
    componentsTransferFinished = false,
    componentFailures = {},
    hasComponentDegradation = false,
    readyAnnouncementSentForInstall = nil,
    degradedAnnouncementSentForInstall = nil,
    sawGamestateDrop = false,
    scriptTerminated = false,
    totalStarts = 0,
    totalReady = 0,
    totalFailures = 0,
    totalDuplicateFailures = 0,
    totalProbesSent = 0,
    totalProbesConfirmed = 0,
    totalProbesTimedOut = 0,
    totalWatchdogProbes = 0,
    totalSkipped = 0,
    totalCancelled = 0
}

local setHudInjectedState
local logInjectEvent
local parseSvelteAppVersionPacket
local handleOutgoingCefPacketString
local probeCefContextAlive
local cancelPendingInjection
local transitionToDisconnected
local handleInjectionFailure
local handleCefContextLost
local scheduleAutoRecovery
local requestHudInjection
local tickHudInjectionLifecycle
local recordComponentFailure
local emitInstallCompletionOutcome
local makeMonotonicDeadline
local computeIsFullSuccess

-- Кэш данных сервера и событий CEF (сохраняется даже если пакет пришел до инжекта hud.js)
local serverCache = {
    title = nil,
    online = nil,
    id = nil,
    multiplier = 1, -- По умолчанию X2
    fromPacket = false
}
local cachedEventsRaw = {}

-- ============================================================================
-- СУТОЧНЫЙ СЧЕТЧИК ДЕНЕГ (сохранение в moonloader\cef\daily_money.json)
-- ============================================================================
local dailyFilePath = getWorkingDirectory() .. "\\cef\\daily_money.json"
local hudStyleFilePath = getWorkingDirectory() .. "\\cef\\hud_style.txt"
local speedoCompactFilePath = getWorkingDirectory() .. "\\cef\\speedo_compact.txt"
local speedoCompactState = false
local hudViewMode = 0 -- 0 normal, 1 dimmed, 2 hidden (current session only)
local snowLevel = 3
local snowSettingPath = getWorkingDirectory() .. "\\cef\\snow_level.txt"
local staminaHidden = false
local staminaSettingPath = getWorkingDirectory() .. "\\cef\\stamina_hidden.txt"
local numberFormatFilePath = getWorkingDirectory() .. "\\cef\\number_format.txt"
local numberFormat = 1

local widgetConfigFilePath = getWorkingDirectory() .. "\\cef\\widget_config.json"
local widgetConfigTmpPath  = getWorkingDirectory() .. "\\cef\\widget_config.json.tmp"
local widgetConfigBakPath  = getWorkingDirectory() .. "\\cef\\widget_config.json.bak"
local widgetConfig = {
    enabled = false,
    theme = "amethyst",
    frameStyle = "tactical",
    frameAnim = true, -- [2026-12-14] SVG frame animations on/off
    glow = 60,
    damage = { enabled = true },
    payday = { enabled = true },
    time = { enabled = true },
    radar = {
        enabled = false,
        frameStyle = "follow", -- [2026-12-14] "follow" = как у рамок окон (по умолчанию)
        offsetX = 0,
        offsetY = 0,
        scale = 100
    }
}
local isRadarCalibrating = false

local function cloneWidgetConfig(cfg)
    if type(cfg) ~= "table" then return {} end
    local copy = {}
    for k, v in pairs(cfg) do
        if type(v) == "table" then
            copy[k] = {}
            for subK, subV in pairs(v) do copy[k][subK] = subV end
        else
            copy[k] = v
        end
    end
    return copy
end

-- [2026-12-14] frame ids: old -> new (bracket/minimal/solid -> tactical, cyber -> alt); nil if unknown
function arzNormalizeFrameStyle(v, allowFollow)
    if type(v) ~= "string" then return nil end
    if allowFollow and v == "follow" then return "follow" end
    local map = { bracket = "tactical", minimal = "tactical", solid = "tactical", cyber = "alt", none = "none",
        alt = "alt", winter = "winter", tactical = "tactical" }
    return map[v]
end

local function applyWidgetConfigData(data)
    if type(data) ~= "table" then return end
    if type(data.enabled) == "boolean" then
        widgetConfig.enabled = data.enabled
    else
        widgetConfig.enabled = false
    end

    if type(data.theme) == "string" and (data.theme == "amethyst" or data.theme == "blood" or data.theme == "ice" or data.theme == "gold" or data.theme == "toxic" or data.theme == "neon") then
        widgetConfig.theme = data.theme
    else
        widgetConfig.theme = "amethyst"
    end

    widgetConfig.frameStyle = arzNormalizeFrameStyle(data.frameStyle, false) or "tactical"

    if type(data.frameAnim) == "boolean" then
        widgetConfig.frameAnim = data.frameAnim
    else
        widgetConfig.frameAnim = true
    end

    if type(data.glow) == "number" and data.glow >= 0 and data.glow <= 100 then
        widgetConfig.glow = math.floor(data.glow)
    else
        widgetConfig.glow = 60
    end

    if type(data.damage) == "table" and type(data.damage.enabled) == "boolean" then
        widgetConfig.damage.enabled = data.damage.enabled
    else
        widgetConfig.damage.enabled = true
    end

    if type(data.payday) == "table" and type(data.payday.enabled) == "boolean" then
        widgetConfig.payday.enabled = data.payday.enabled
    else
        widgetConfig.payday.enabled = true
    end

    if type(data.time) == "table" and type(data.time.enabled) == "boolean" then
        widgetConfig.time.enabled = data.time.enabled
    else
        widgetConfig.time.enabled = true
    end

    if type(data.radar) == "table" then
        if type(data.radar.enabled) == "boolean" then
            widgetConfig.radar.enabled = data.radar.enabled
        else
            widgetConfig.radar.enabled = false
        end

        local radarFrame = arzNormalizeFrameStyle(data.radar.frameStyle, true)
        if radarFrame then
            widgetConfig.radar.frameStyle = radarFrame
        else
            widgetConfig.radar.frameStyle = "follow" -- нет ключа (старый конфиг) или неизвестное значение
        end

        if type(data.radar.offsetX) == "number" then
            widgetConfig.radar.offsetX = math.max(-300, math.min(300, math.floor(data.radar.offsetX)))
        else
            widgetConfig.radar.offsetX = 0
        end

        if type(data.radar.offsetY) == "number" then
            widgetConfig.radar.offsetY = math.max(-300, math.min(300, math.floor(data.radar.offsetY)))
        else
            widgetConfig.radar.offsetY = 0
        end

        if type(data.radar.scale) == "number" then
            widgetConfig.radar.scale = math.max(40, math.min(200, math.floor(data.radar.scale)))
        else
            widgetConfig.radar.scale = 100
        end
    else
        widgetConfig.radar.enabled = false
        widgetConfig.radar.frameStyle = "follow"
        widgetConfig.radar.offsetX = 0
        widgetConfig.radar.offsetY = 0
        widgetConfig.radar.scale = 100
    end
end

local function reloadAndReconcileWidgetConfigCore()
    if not SafeStorage.needsReload("widget_config") then
        return SafeStorage.isLoaded("widget_config")
    end

    local st, err = SafeStorage.getFileStatus(widgetConfigFilePath)
    if st == SafeStorage.FILE_STATUS.SHARING_VIOLATION then
        SafeStorage.setNeedsReload("widget_config", true)
        return false, "STILL_BUSY"
    elseif st == SafeStorage.FILE_STATUS.ACCESS_DENIED then
        SafeStorage.setContextState("widget_config", "IO_ERROR", 5)
        SafeStorage.setNeedsReload("widget_config", true)
        return false, "ACCESS_DENIED"
    elseif st ~= SafeStorage.FILE_STATUS.EXISTS then
        SafeStorage.setNeedsReload("widget_config", true)
        return false, "FILE_NOT_FOUND"
    end

    local content, sz, rSt = SafeStorage.readFile(widgetConfigFilePath)
    if rSt == "OPEN_FAILED" and (sz == 32 or sz == 33) then
        SafeStorage.setNeedsReload("widget_config", true)
        return false, "STILL_BUSY"
    elseif rSt == "OPEN_FAILED" and sz == 5 then
        SafeStorage.setContextState("widget_config", "IO_ERROR", 5)
        SafeStorage.setNeedsReload("widget_config", true)
        return false, "ACCESS_DENIED"
    end

    if rSt ~= "OK" or not content or not validateWidgetConfig(content) then
        local recOk, recSrc = SafeStorage.safeRestore("widget_config", widgetConfigFilePath, widgetConfigBakPath, widgetConfigBak1Path, validateWidgetConfig)
        if recOk then
            content, sz, rSt = SafeStorage.readFile(widgetConfigFilePath)
        elseif recSrc == "BACKUP_BUSY" or recSrc == "MAIN_BUSY" then
            SafeStorage.setNeedsReload("widget_config", true)
            return false, "STILL_BUSY"
        else
            SafeStorage.setNeedsReload("widget_config", true)
            return false, "INVALID_DISK_DATA"
        end
    end
    if rSt ~= "OK" or not content or not validateWidgetConfig(content) then
        SafeStorage.setNeedsReload("widget_config", true)
        return false, "INVALID_DISK_DATA"
    end

    local ok, data = pcall(decodeJson, content)
    if not ok or type(data) ~= "table" then
        SafeStorage.setNeedsReload("widget_config", true)
        return false, "DECODE_FAILED"
    end

    -- Клонируем widgetConfig перед обновлением из дисковых данных
    local mem = cloneWidgetConfig(widgetConfig)
    applyWidgetConfigData(data)
    widgetPersistedState = cloneWidgetConfig(widgetConfig)
    if devToolsInstance then devToolsInstance:notifyPersistedConfig(widgetPersistedState, false) end

    if widgetModifiedFields.all then
        widgetConfig.enabled = mem.enabled
        widgetConfig.theme = mem.theme
        widgetConfig.frameStyle = mem.frameStyle
        if mem.frameAnim ~= nil then widgetConfig.frameAnim = mem.frameAnim end
        widgetConfig.glow = mem.glow
        if mem.damage then widgetConfig.damage.enabled = mem.damage.enabled end
        if mem.payday then widgetConfig.payday.enabled = mem.payday.enabled end
        if mem.time then widgetConfig.time.enabled = mem.time.enabled end
        if mem.radar then
            widgetConfig.radar.enabled = mem.radar.enabled
            widgetConfig.radar.frameStyle = mem.radar.frameStyle
            widgetConfig.radar.offsetX = mem.radar.offsetX
            widgetConfig.radar.offsetY = mem.radar.offsetY
            widgetConfig.radar.scale = mem.radar.scale
        end
    else
        if widgetModifiedFields.enabled ~= nil then widgetConfig.enabled = mem.enabled end
        if widgetModifiedFields.theme and mem.theme then widgetConfig.theme = mem.theme end
        if widgetModifiedFields.frameStyle and mem.frameStyle then widgetConfig.frameStyle = mem.frameStyle end
        if widgetModifiedFields.glow and mem.glow then widgetConfig.glow = mem.glow end
        if widgetModifiedFields.frameAnim and mem.frameAnim ~= nil then widgetConfig.frameAnim = mem.frameAnim end
        if widgetModifiedFields.damage and mem.damage and widgetConfig.damage then
            widgetConfig.damage.enabled = mem.damage.enabled
        end
        if widgetModifiedFields.payday and mem.payday and widgetConfig.payday then
            widgetConfig.payday.enabled = mem.payday.enabled
        end
        if widgetModifiedFields.time and mem.time and widgetConfig.time then
            widgetConfig.time.enabled = mem.time.enabled
        end
        if widgetConfig.radar and mem.radar then
            if widgetModifiedFields.radar_enabled ~= nil then widgetConfig.radar.enabled = mem.radar.enabled end
            if widgetModifiedFields.radar_frameStyle and mem.radar.frameStyle then widgetConfig.radar.frameStyle = mem.radar.frameStyle end
            if widgetModifiedFields.radar_scale and mem.radar.scale then widgetConfig.radar.scale = mem.radar.scale end
            if widgetModifiedFields.radar_offsetX and mem.radar.offsetX then widgetConfig.radar.offsetX = mem.radar.offsetX end
            if widgetModifiedFields.radar_offsetY and mem.radar.offsetY then widgetConfig.radar.offsetY = mem.radar.offsetY end
        end
    end

    widgetModifiedFields = {}

    SafeStorage.setLoaded("widget_config", true)
    SafeStorage.setNeedsReload("widget_config", false)
    SafeStorage.setContextState("widget_config", "HEALTHY", 0)

    if hudInjected and widgetConfig and widgetConfig.enabled then
        syncWidgetConfigToCef() -- [GomezTools] здесь вызывались четыре функции, которых нет в файле
    end
    return true
end

-- DevTools strips only its own preview while existing reconciliation runs.
function reloadAndReconcileWidgetConfig()
    local ok, err
    if devToolsInstance then
        ok, err = devToolsInstance:withStorageTransaction(reloadAndReconcileWidgetConfigCore, nil, false)
    else
        ok, err = reloadAndReconcileWidgetConfigCore()
    end
    if ok and notifyCefMenuConfigUpdated then
        notifyCefMenuConfigUpdated("reload")
    end
    return ok, err
end

function getWidgetConfig()
    return widgetConfig
end

function loadWidgetConfig()
    local state, validContent = SafeStorage.assessStateOnStartup("widget_config", widgetConfigFilePath, widgetConfigBakPath, widgetConfigBak1Path, validateWidgetConfig)
    if state == "HEALTHY" or state == "RECOVERED" then
        local content = validContent
        if not content or #content == 0 then
            local c, sz, rSt = SafeStorage.readFile(widgetConfigFilePath)
            if rSt == "OK" and c and #c > 0 then
                content = c
            else
                SafeStorage.setNeedsReload("widget_config", true)
                return
            end
        end
        local ok, data = pcall(decodeJson, content)
        if ok and type(data) == "table" then
            applyWidgetConfigData(data)
            widgetPersistedState = cloneWidgetConfig(widgetConfig)
            SafeStorage.setLoaded("widget_config", true)
            widgetModifiedFields = {}
            return
        else
            SafeStorage.setNeedsReload("widget_config", true)
            return
        end
    elseif state == "FIRST_INSTALL" then
        SafeStorage.setLoaded("widget_config", true)
        widgetModifiedFields = {}
        return
    elseif state == "TRANSIENT_IO_BUSY" then
        SafeStorage.setNeedsReload("widget_config", true)
        return
    else
        SafeStorage.setWriteLock("widget_config", true)
        return
    end
end

local function saveWidgetConfigCore()
    if SafeStorage.needsReload("widget_config") then
        local reloaded, err = reloadAndReconcileWidgetConfig()
        if not reloaded then
            SafeStorage.setPendingSave("widget_config", true)
            return false, "RELOAD_DEFERRED_" .. tostring(err)
        end
    end

    if not SafeStorage.isLoaded("widget_config") then
        return false, "NOT_LOADED"
    end

    local ok, jsonStr = pcall(encodeJson, widgetConfig)
    if not ok or not jsonStr or #jsonStr == 0 then
        print("[Arizona HUD] [Widgets] Ошибка сериализации widget_config.json")
        SafeStorage.setPendingSave("widget_config", false)
        return false, "SERIALIZE_FAILED"
    end

    local saveOk, err = SafeStorage.safeSave("widget_config", widgetConfigFilePath, widgetConfigBakPath, widgetConfigBak1Path, jsonStr, validateWidgetConfig)
    if not saveOk then
        if SafeStorage.isTransientSaveError(err) then
            SafeStorage.setPendingSave("widget_config", true)
            Logger.warn("STORAGE", "Widget config save deferred/throttled: " .. tostring(err))
        else
            SafeStorage.setPendingSave("widget_config", false)
            Logger.error("STORAGE", "Widget config write error: " .. tostring(err))
        end
        return false, tostring(err)
    end
    widgetPersistedState = cloneWidgetConfig(widgetConfig)
    widgetModifiedFields = {}
    SafeStorage.setPendingSave("widget_config", false)
    Logger.debug("STORAGE", "Widget config save completed successfully")
    return true
end

-- All external/periodic saves exclude uncommitted DevTools preview.
function saveWidgetConfig(origin)
    local ok, err
    if devToolsInstance then
        if not devToolsInstance.storageDepth then
            pendingExternalConfigNotifyOrigin = origin or "server"
            ok, err = devToolsInstance:withStorageTransaction(saveWidgetConfigCore, nil, true)
            if pendingExternalConfigNotifyOrigin and ok and origin ~= "cef_menu" and notifyCefMenuConfigUpdated then
                local fireOrigin = pendingExternalConfigNotifyOrigin
                pendingExternalConfigNotifyOrigin = nil
                notifyCefMenuConfigUpdated(fireOrigin)
            end
            pendingExternalConfigNotifyOrigin = nil
        else
            pendingExternalConfigNotifyOrigin = origin or "devtools"
            ok, err = saveWidgetConfigCore()
        end
    else
        ok, err = saveWidgetConfigCore()
        if ok then
            authoritativeRevision = authoritativeRevision + 1
            if origin ~= "cef_menu" and notifyCefMenuConfigUpdated then
                notifyCefMenuConfigUpdated(origin or "server")
            end
        end
    end
    return ok, err
end

-- ============================================================================
-- ArizonaHUD 3.0 — Bridge Instance & Component Readiness State (FIX 4 & FIX 6)
-- ============================================================================
local arzBridge = nil
local widgetsReady = false
local radarReady = false
local menuReady = false
local widgetsTimedOut = false
local radarTimedOut = false
local menuTimedOut = false
local sessionReadyTime = 0
local injectionStartTime = 0
local initialRadarConfigAcked = false

-- Input & Cursor Lifecycle Management (FIX 1)
local isCefMenuOpen = false
local cefMenuHadCursorBefore = false

-- ============================================================================
-- ArizonaHUD 3.0 — CEF HUD Settings Menu Gateway & Transactional Storage (Phase 2.3)
-- ============================================================================
local cefMenuPersistedRevision = 0
local MAX_PROCESSED_REQUESTS = 50
local processedRequestCache = {}
local processedRequestOrder = {}
local currentMenuSessionId = nil

local function getGeneralSettingsConfig()
    local cfg = widgetPersistedState or widgetConfig
    local r = (cfg and cfg.radar) or (widgetConfig and widgetConfig.radar) or {}
    local widgetsGloballyEnabled = (cfg and cfg.enabled == true)
    local radarIndividuallyEnabled = (r.enabled == true)
    return {
        theme = cfg.theme or "amethyst",
        frameStyle = cfg.frameStyle or "tactical",
        frameAnim = (cfg.frameAnim ~= false),
        glow = cfg.glow or 60,
        numberFormat = numberFormat,
        widgetsEnabled = widgetsGloballyEnabled,
        effectiveRadarEnabled = (widgetsGloballyEnabled and radarIndividuallyEnabled),
        radarEnabled = radarIndividuallyEnabled,
        radarFrameStyle = r.frameStyle or "follow",
        radarScale = r.scale or 100,
        radarOffsetX = r.offsetX or 0,
        radarOffsetY = r.offsetY or 0,
        radar = {
            enabled = radarIndividuallyEnabled,
            effectiveEnabled = (widgetsGloballyEnabled and radarIndividuallyEnabled),
            frameStyle = r.frameStyle or "follow",
            scale = r.scale or 100,
            offsetX = r.offsetX or 0,
            offsetY = r.offsetY or 0
        },
        isRadarCalibrating = (isRadarCalibrating == true)
    }
end

local function getPersistedRevision()
    if devToolsInstance and devToolsInstance.persistedRevision then
        if devToolsInstance.persistedRevision > authoritativeRevision then
            authoritativeRevision = devToolsInstance.persistedRevision
        end
    end
    return authoritativeRevision
end

local hudMenuOwnsCursor = false
local menuOpenPending = false
local menuOpenTimeoutMs = nil
local currentMenuRequestId = nil
local menuGeneration = 1
local menuOpenSeq = 0
local emergencyRecoveryState = {
    expected = false,
    requestId = nil,
    generation = nil,
    validUntilMs = 0,
    hadCursorBefore = false
}

local function isMonotonicTimeoutReached(timeoutMs, currentMs)
    if not timeoutMs then return false end
    currentMs = currentMs or getMonotonicMs()
    local diff = (currentMs - timeoutMs) % 4294967296
    return diff < 2147483648
end

local function openCefMenuUi()
    if isCefMenuOpen then return end
    isCefMenuOpen = true
    local isChat = (type(sampIsChatInputActive) == "function" and sampIsChatInputActive()) or false
    local isCursor = (type(sampIsCursorActive) == "function" and sampIsCursorActive()) or false
    cefMenuHadCursorBefore = isCursor and not isChat
    hudMenuOwnsCursor = true
    if not currentMenuRequestId then
        currentMenuRequestId = string.format("req_open_g%d_%d_%d", menuGeneration, getMonotonicMs(), menuOpenSeq)
    end

    if type(showCursor) == "function" then
        showCursor(true, true)
    end
    if type(sampSetCursorMode) == "function" then
        sampSetCursorMode(2)
    end
    evalanon([[
        try {
            const fn = window.__origExecuteEvent || window.executeEvent;
            if (typeof fn === 'function') {
                fn.call(window, 'cef.toggleServerCursor', '[true, true]');
            }
        } catch(e) {}
        try {
            if (window.cef && typeof window.cef.ToggleCursor === 'function') {
                window.cef.ToggleCursor(0, true, true);
            }
        } catch(e) {}
        if (window.focus) window.focus();
    ]])
end

local function closeCefMenuUi(reason, force, preserveOverride)
    -- FIX 1: Non-timeout closure permanently disarms emergency recovery
    if reason ~= "open_timeout" then
        emergencyRecoveryState.expected = false
        emergencyRecoveryState.requestId = nil
        emergencyRecoveryState.generation = nil
        emergencyRecoveryState.validUntilMs = 0
        emergencyRecoveryState.hadCursorBefore = false
    end

    -- FIX 1: Strict idempotence — if menu is not open, not pending, and does not own cursor, DO NOTHING!
    if not isCefMenuOpen and not menuOpenPending and not hudMenuOwnsCursor then
        return
    end

    local wasOpen = isCefMenuOpen
    local wasPending = menuOpenPending
    local ownedCursor = hudMenuOwnsCursor
    local preserve = (preserveOverride ~= nil) and preserveOverride or cefMenuHadCursorBefore
    local sentReqId = currentMenuRequestId
    local sentGen = menuGeneration

    isCefMenuOpen = false
    menuOpenPending = false
    menuOpenTimeoutMs = nil
    currentMenuRequestId = nil
    cefMenuHadCursorBefore = false
    hudMenuOwnsCursor = false

    -- FIX 1: ONLY disable cursor if ArizonaHUD actually activated/owned it AND did not inherit a foreign cursor!
    if ownedCursor and not preserve then
        evalanon([[
            try {
                const fn = window.__origExecuteEvent || window.executeEvent;
                if (typeof fn === 'function') {
                    fn.call(window, 'cef.toggleServerCursor', '[false, false]');
                }
            } catch(e) {}
            try {
                if (window.cef && typeof window.cef.ToggleCursor === 'function') {
                    window.cef.ToggleCursor(0, false, false);
                }
            } catch(e) {}
            if (window.blur) window.blur();
        ]])

        if type(showCursor) == "function" then
            showCursor(false, false)
        end
        if type(sampSetCursorMode) == "function" then
            sampSetCursorMode(0)
        end
    end

    -- Send close command to CEF if menu was open or pending
    if (wasOpen or wasPending or force) and reason ~= "cef_close" and arzBridge and (arzBridge.state == "CONNECTED" or arzBridge.state == "DEGRADED_UNILATERAL") then
        arzBridge:sendCommand("closeSettingsMenu", {
            reason = reason or "lua_close",
            preserveCursor = preserve,
            requestId = sentReqId,
            generation = sentGen
        })
    end
end

local function resetMenuSession(newSession)
    currentMenuSessionId = newSession and tostring(newSession) or nil
    processedRequestCache = {}
    processedRequestOrder = {}
    menuReady = false
    menuGeneration = menuGeneration + 1
    currentMenuRequestId = nil
    if isCefMenuOpen or menuOpenPending then
        closeCefMenuUi("session_reset", true)
    end
end

notifyCefMenuConfigUpdated = function(origin) end -- [GomezTools] на странице меню нет, сообщать некому

local function handleConfigSyncRequest(data, validatedSession)
    if type(data) ~= "table" then return false, "INVALID_PAYLOAD" end
    local session = validatedSession or (arzBridge and tostring(arzBridge.sessionId))
    if not session or not arzBridge or session ~= tostring(arzBridge.sessionId) then
        return false, "INVALID_SESSION"
    end

    local reqId = data.checkRequestId
    local status = "NOT_FOUND"
    local cachedResult = nil
    local opRevision = nil
    if reqId and type(reqId) == "string" and processedRequestCache[reqId] then
        status = "COMMITTED"
        cachedResult = processedRequestCache[reqId]
        opRevision = cachedResult.revision
    end
    return true, {
        status = status,
        checkRequestId = reqId,
        opRevision = opRevision,
        currentConfig = getGeneralSettingsConfig(),
        revision = getPersistedRevision(),
        cachedResult = cachedResult
    }
end

local function prepareNumberFormatTemp(num)
    local n = tonumber(num)
    if n ~= 1 and n ~= 2 then
        return false, nil, "INVALID_NUMBER_FORMAT_VALUE"
    end

    local dir = numberFormatFilePath:match("^(.*)[/\\\\]")
    local tmpPath
    if dir and #dir > 0 then
        tmpPath = string.format("%s/number_format.tmp.%d_%d", dir, os.time(), math.random(1000, 9999))
    else
        tmpPath = string.format("%s.tmp.%d_%d", numberFormatFilePath, os.time(), math.random(1000, 9999))
    end

    local f, openErr = io.open(tmpPath, "w")
    if not f then
        return false, nil, openErr or "ACCESS_DENIED"
    end

    -- 1. write with exception and return value check
    local wrOk, wrRes, wrErr = pcall(function() return f:write(tostring(n)) end)
    if (not wrOk) or (wrRes == false or wrRes == nil) then
        local errStr = (not wrOk) and tostring(wrRes) or tostring(wrErr or "WRITE_FAILED")
        pcall(function() f:close() end)
        pcall(os.remove, tmpPath)
        return false, nil, errStr
    end

    -- 2. flush with exception and return value check (P1-A fix)
    if f.flush then
        local flOk, flRes, flErr = pcall(function() return f:flush() end)
        if (not flOk) or (flRes == false or flRes == nil) then
            local errStr = (not flOk) and tostring(flRes) or tostring(flErr or "FLUSH_FAILED")
            pcall(function() f:close() end)
            pcall(os.remove, tmpPath)
            return false, nil, errStr
        end
    end

    -- 3. close with exception and return value check
    local clOk, clRes, clErr = pcall(function() return f:close() end)
    if (not clOk) or (clRes == false or clRes == nil) then
        local errStr = (not clOk) and tostring(clRes) or tostring(clErr or "CLOSE_FAILED")
        pcall(os.remove, tmpPath)
        return false, nil, errStr
    end

    return true, tmpPath, nil
end

local function commitNumberFormatTemp(tmpPath)
    if not tmpPath then return false, "NIL_TMP_PATH" end
    if _G.__simulatedCommitFailure then
        pcall(os.remove, tmpPath)
        return false, _G.__simulatedCommitFailure
    end

    -- Check if target file currently exists on disk
    local targetExists = false
    local fTarget = io.open(numberFormatFilePath, "r")
    if fTarget then
        targetExists = true
        fTarget:close()
    end

    local replaceOk = false
    local replaceErr = nil

    if _G.__simulatedMoveFileExFailure then
        replaceErr = _G.__simulatedMoveFileExFailure
        replaceOk = false
    elseif ffi and ffi.C and ffi.C.MoveFileExW and SafeStorage and SafeStorage.pathToWide then
        local wTmp = SafeStorage.pathToWide(tmpPath)
        local wTarget = SafeStorage.pathToWide(numberFormatFilePath)
        if wTmp and wTarget then
            local flags = MOVEFILE_WRITE_THROUGH
            if targetExists then
                flags = flags + MOVEFILE_REPLACE_EXISTING
            end
            local res = ffi.C.MoveFileExW(wTmp, wTarget, flags)
            if res ~= 0 then
                replaceOk = true
            else
                replaceErr = "MOVE_FILE_EX_FAILED_" .. tostring(ffi.C.GetLastError())
            end
        else
            replaceErr = "WIDE_PATH_CONVERSION_FAILED"
        end
    elseif not targetExists then
        -- Target does NOT exist (initial installation): atomic creation via os.rename is safe
        local renOk, renErr = os.rename(tmpPath, numberFormatFilePath)
        if renOk then
            replaceOk = true
        else
            replaceErr = renErr or "RENAME_FAILED"
        end
    else
        -- Target exists, but Win32 atomic replacement is unavailable:
        -- P1-B fix: Strictly refuse destructive remove+rename!
        replaceErr = "ATOMIC_REPLACE_UNAVAILABLE"
    end

    if not replaceOk then
        pcall(os.remove, tmpPath)
        return false, replaceErr or "REPLACE_FAILED"
    end

    return true, nil
end

function saveNumberFormat(num)
    local n = tonumber(num)
    if n ~= 1 and n ~= 2 then
        return false, "INVALID_NUMBER_FORMAT_VALUE"
    end
    local ok, tmpPath, err = prepareNumberFormatTemp(n)
    if not ok then
        return false, err
    end
    local cOk, cErr = commitNumberFormatTemp(tmpPath)
    if not cOk then
        return false, cErr
    end
    return true, nil
end

function loadNumberFormat()
    local f = io.open(numberFormatFilePath, "r")
    if f then
        local content = f:read("*a")
        f:close()
        if content then
            local num = tonumber(content:match("(%d+)"))
            if num == 1 or num == 2 then
                numberFormat = num
                if widgetConfig then widgetConfig.numberFormat = num end
                if widgetPersistedState then widgetPersistedState.numberFormat = num end
                return
            end
        end
    end
    numberFormat = 1
    if widgetConfig then widgetConfig.numberFormat = 1 end
    if widgetPersistedState then widgetPersistedState.numberFormat = 1 end
end

function setNumberFormatCmd(num)
    local n = tonumber(num) or 1
    if n ~= 1 and n ~= 2 then n = 1 end

    local ok, err = saveNumberFormat(n)
    if not ok then
        Logger.error("STORAGE", "Failed to save number format: " .. tostring(err))
        msg("{FF0000}Ошибка сохранения формата чисел! Изменения не применены.")
        return false, err
    end

    numberFormat = n
    if widgetConfig then widgetConfig.numberFormat = n end
    if widgetPersistedState then widgetPersistedState.numberFormat = n end
    if hudInjected then
        if arzBridge then
            arzBridge:sendCommand("setNumberFormat", n)
        else
            evalanon(("if (window.setNumberFormat) window.setNumberFormat(%d);"):format(n))
        end
    end
    authoritativeRevision = authoritativeRevision + 1
    if devToolsInstance then
        devToolsInstance.persistedRevision = authoritativeRevision
    end
    if notifyCefMenuConfigUpdated then
        notifyCefMenuConfigUpdated("chat_command")
    end
    if n == 1 then
        msg("Формат чисел переключен: {00FF00}стандартный{FFFFFF} (700кк, 100к).")
    else
        msg("Формат чисел переключен: {00FF00}полный с точками{FFFFFF} (700.000.000кк, 100.000к).")
    end
    return true
end

local function saveExternalWidgetConfig(data, validatedSession)
    -- 1. Strict Payload Table Validation
    if type(data) ~= "table" then
        return false, "INVALID_PAYLOAD"
    end

    -- 2. Strict requestId validation
    local reqId = data.requestId
    if reqId == nil or type(reqId) ~= "string" or reqId == "" then
        return false, "INVALID_REQUEST_ID"
    end

    -- 3. Strict baseRevision validation (FIX 4: finite non-negative integer, future rejected)
    local baseRev = data.baseRevision
    if baseRev == nil then
        return false, "MISSING_BASELINE_METADATA"
    end
    if type(baseRev) ~= "number" or baseRev ~= baseRev or baseRev == (1/0) or baseRev == (-1/0) or math.floor(baseRev) ~= baseRev or baseRev < 0 then
        return false, "INVALID_BASE_REVISION"
    end
    local currentServerRev = getPersistedRevision()
    if baseRev > currentServerRev then
        return false, "FUTURE_BASE_REVISION"
    end

    -- 4. Strict baseValues table validation (FIX 4)
    local baseValues = data.baseValues
    if baseValues == nil then
        return false, "MISSING_BASELINE_METADATA"
    end
    if type(baseValues) ~= "table" then
        return false, "INVALID_BASE_VALUES"
    end

    -- 5. Session validation (bound to verified active session)
    local session = validatedSession or (arzBridge and tostring(arzBridge.sessionId))
    if not session or not arzBridge or session ~= tostring(arzBridge.sessionId) then
        return false, "INVALID_SESSION"
    end

    -- 6. Idempotent request deduplication (FIFO cache bounded at 50)
    if processedRequestCache[reqId] then
        local prev = processedRequestCache[reqId]
        return true, nil, prev.revision
    end

    -- 7. Changes table validation & baseline presence check for changed fields (FIX 4)
    local changes = data.changes
    if type(changes) ~= "table" then
        return false, "INVALID_CHANGES_TABLE"
    end

    local ALLOWED_FIELDS = {
        theme = true,
        frameStyle = true,
        frameAnim = true,
        glow = true,
        numberFormat = true,
        radarEnabled = true,
        radarFrameStyle = true,
        radarScale = true,
        radarOffsetX = true,
        radarOffsetY = true
    }
    local hasAnyValidField = false
    for k, v in pairs(changes) do
        if not ALLOWED_FIELDS[k] then
            return false, "UNAUTHORIZED_FIELD_" .. tostring(k)
        end
        if baseValues[k] == nil then
            return false, "MISSING_BASE_VALUE_" .. tostring(k)
        end
        hasAnyValidField = true
    end
    if not hasAnyValidField then
        return false, "EMPTY_CHANGES"
    end

    -- 8. Field Value Domain Validation (FIX 2: bracket, solid, minimal, cyber, none)
    if changes.theme ~= nil then
        if type(changes.theme) ~= "string" then return false, "INVALID_THEME_TYPE" end
        local VALID_THEMES = { amethyst = true, ice = true, gold = true, blood = true, toxic = true, neon = true }
        if not VALID_THEMES[changes.theme] then return false, "UNKNOWN_THEME_VALUE" end
    end

    if changes.frameStyle ~= nil then
        if type(changes.frameStyle) ~= "string" then return false, "INVALID_FRAME_STYLE_TYPE" end
        local VALID_STYLES = { bracket = true, solid = true, minimal = true, cyber = true, none = true, alt = true, winter = true, tactical = true }
        if not VALID_STYLES[changes.frameStyle] then return false, "UNKNOWN_FRAME_STYLE_VALUE" end
        changes.frameStyle = arzNormalizeFrameStyle(changes.frameStyle, false)
    end

    if changes.frameAnim ~= nil and type(changes.frameAnim) ~= "boolean" then
        return false, "INVALID_FRAME_ANIM_TYPE"
    end

    if changes.glow ~= nil then
        if type(changes.glow) ~= "number" or changes.glow ~= changes.glow then return false, "INVALID_GLOW_VALUE" end
        if changes.glow < 0 or changes.glow > 100 or math.floor(changes.glow) ~= changes.glow or changes.glow == (1/0) or changes.glow == (-1/0) then
            return false, "INVALID_GLOW_RANGE"
        end
    end

    if changes.numberFormat ~= nil then
        if type(changes.numberFormat) ~= "number" or changes.numberFormat ~= changes.numberFormat then
            return false, "INVALID_NUMBER_FORMAT_TYPE"
        end
        if changes.numberFormat ~= 1 and changes.numberFormat ~= 2 then
            return false, "INVALID_NUMBER_FORMAT_VALUE"
        end
    end

    if changes.radarEnabled ~= nil then
        if type(changes.radarEnabled) ~= "boolean" then
            return false, "INVALID_RADAR_ENABLED_TYPE"
        end
    end

    if changes.radarFrameStyle ~= nil then
        if type(changes.radarFrameStyle) ~= "string" then
            return false, "INVALID_RADAR_FRAME_STYLE_TYPE"
        end
        local VALID_RADAR_STYLES = { bracket = true, solid = true, minimal = true, cyber = true, none = true, follow = true, alt = true, winter = true, tactical = true }
        if not VALID_RADAR_STYLES[changes.radarFrameStyle] then
            return false, "UNKNOWN_RADAR_FRAME_STYLE_VALUE"
        end
        changes.radarFrameStyle = arzNormalizeFrameStyle(changes.radarFrameStyle, true)
    end

    if changes.radarScale ~= nil then
        if type(changes.radarScale) ~= "number" or changes.radarScale ~= changes.radarScale or changes.radarScale == (1/0) or changes.radarScale == (-1/0) or math.floor(changes.radarScale) ~= changes.radarScale then
            return false, "INVALID_RADAR_SCALE_TYPE"
        end
        if changes.radarScale < 40 or changes.radarScale > 200 then
            return false, "INVALID_RADAR_SCALE_RANGE"
        end
    end

    if changes.radarOffsetX ~= nil then
        if type(changes.radarOffsetX) ~= "number" or changes.radarOffsetX ~= changes.radarOffsetX or changes.radarOffsetX == (1/0) or changes.radarOffsetX == (-1/0) or math.floor(changes.radarOffsetX) ~= changes.radarOffsetX then
            return false, "INVALID_RADAR_OFFSET_X_TYPE"
        end
        if changes.radarOffsetX < -500 or changes.radarOffsetX > 500 then
            return false, "INVALID_RADAR_OFFSET_X_RANGE"
        end
    end

    if changes.radarOffsetY ~= nil then
        if type(changes.radarOffsetY) ~= "number" or changes.radarOffsetY ~= changes.radarOffsetY or changes.radarOffsetY == (1/0) or changes.radarOffsetY == (-1/0) or math.floor(changes.radarOffsetY) ~= changes.radarOffsetY then
            return false, "INVALID_RADAR_OFFSET_Y_TYPE"
        end
        if changes.radarOffsetY < -500 or changes.radarOffsetY > 500 then
            return false, "INVALID_RADAR_OFFSET_Y_RANGE"
        end
    end

    -- 9. Conflict Detection with Field-Scoped Overrides (FIX 3)
    local overrides = data.overrides
    if overrides ~= nil then
        if type(overrides) ~= "table" then
            return false, "INVALID_OVERRIDES"
        end
        for ovrK, ovrV in pairs(overrides) do
            if type(ovrV) ~= "table" then
                return false, "INVALID_OVERRIDE_ENTRY_" .. tostring(ovrK)
            end
        end
    else
        overrides = {}
    end

    if baseRev < currentServerRev then
        local detectedConflicts = {}
        local hasUnresolvedConflict = false

        for k, clientVal in pairs(changes) do
            local curVal
            if k == "numberFormat" then
                curVal = numberFormat
            elseif k == "radarEnabled" then
                curVal = (widgetConfig.radar and widgetConfig.radar.enabled == true)
            elseif k == "radarFrameStyle" then
                curVal = (widgetConfig.radar and widgetConfig.radar.frameStyle) or "follow"
            elseif k == "radarScale" then
                curVal = (widgetConfig.radar and widgetConfig.radar.scale) or 100
            elseif k == "radarOffsetX" then
                curVal = (widgetConfig.radar and widgetConfig.radar.offsetX) or 0
            elseif k == "radarOffsetY" then
                curVal = (widgetConfig.radar and widgetConfig.radar.offsetY) or 0
            else
                curVal = widgetConfig[k]
            end
            local baseVal = baseValues[k]
            if curVal ~= baseVal and curVal ~= clientVal then
                local ovr = overrides[k]
                local overrideValid = false
                if ovr and type(ovr) == "table" then
                    if ovr.value == clientVal and ovr.againstValue == curVal and ovr.againstRevision == currentServerRev then
                        overrideValid = true
                    end
                end

                if not overrideValid then
                    detectedConflicts[k] = {
                        server = curVal,
                        client = clientVal,
                        base = baseVal,
                        serverRevision = currentServerRev
                    }
                    hasUnresolvedConflict = true
                end
            end
        end

        if hasUnresolvedConflict then
            return false, "CONFLICT_DETECTED", currentServerRev, detectedConflicts
        end
    end

    -- 9. In-Place Atomic Transaction Application
    local rollbackValues = {}
    local priorMarks = {}
    local hasWidgetChanges = false
    local hasNumberFormatChange = (changes.numberFormat ~= nil)

    local function applyRollbackState()
        for k, oldV in pairs(rollbackValues) do
            if k == "radarEnabled" then
                if widgetConfig.radar then widgetConfig.radar.enabled = oldV end
                widgetModifiedFields.radar_enabled = priorMarks.radar_enabled
            elseif k == "radarFrameStyle" then
                if widgetConfig.radar then widgetConfig.radar.frameStyle = oldV end
                widgetModifiedFields.radar_frameStyle = priorMarks.radar_frameStyle
            elseif k == "radarScale" then
                if widgetConfig.radar then widgetConfig.radar.scale = oldV end
                widgetModifiedFields.radar_scale = priorMarks.radar_scale
            elseif k == "radarOffsetX" then
                if widgetConfig.radar then widgetConfig.radar.offsetX = oldV end
                widgetModifiedFields.radar_offsetX = priorMarks.radar_offsetX
            elseif k == "radarOffsetY" then
                if widgetConfig.radar then widgetConfig.radar.offsetY = oldV end
                widgetModifiedFields.radar_offsetY = priorMarks.radar_offsetY
            else
                widgetConfig[k] = oldV
                widgetModifiedFields[k] = priorMarks[k]
            end
        end
    end

    if type(widgetConfig.radar) ~= "table" then
        widgetConfig.radar = {
            enabled = false,
            frameStyle = "follow",
            scale = 100,
            offsetX = 0,
            offsetY = 0
        }
    end

    for k, v in pairs(changes) do
        if k ~= "numberFormat" then
            hasWidgetChanges = true
            if k == "radarEnabled" then
                rollbackValues.radarEnabled = widgetConfig.radar.enabled
                priorMarks.radar_enabled = widgetModifiedFields.radar_enabled
                widgetConfig.radar.enabled = (v == true)
                widgetModifiedFields.radar_enabled = true
            elseif k == "radarFrameStyle" then
                rollbackValues.radarFrameStyle = widgetConfig.radar.frameStyle
                priorMarks.radar_frameStyle = widgetModifiedFields.radar_frameStyle
                widgetConfig.radar.frameStyle = v
                widgetModifiedFields.radar_frameStyle = true
            elseif k == "radarScale" then
                rollbackValues.radarScale = widgetConfig.radar.scale
                priorMarks.radar_scale = widgetModifiedFields.radar_scale
                widgetConfig.radar.scale = math.floor(v)
                widgetModifiedFields.radar_scale = true
            elseif k == "radarOffsetX" then
                rollbackValues.radarOffsetX = widgetConfig.radar.offsetX
                priorMarks.radar_offsetX = widgetModifiedFields.radar_offsetX
                widgetConfig.radar.offsetX = math.floor(v)
                widgetModifiedFields.radar_offsetX = true
            elseif k == "radarOffsetY" then
                rollbackValues.radarOffsetY = widgetConfig.radar.offsetY
                priorMarks.radar_offsetY = widgetModifiedFields.radar_offsetY
                widgetConfig.radar.offsetY = math.floor(v)
                widgetModifiedFields.radar_offsetY = true
            else
                rollbackValues[k] = widgetConfig[k]
                priorMarks[k] = widgetModifiedFields[k]
                widgetConfig[k] = v
                widgetModifiedFields[k] = true
            end
        end
    end

    -- Phase 1: If numberFormat is changing, prepare temp file first
    local tmpPath = nil
    if hasNumberFormatChange then
        local prepOk, tPath, prepErr = prepareNumberFormatTemp(changes.numberFormat)
        if not prepOk then
            applyRollbackState()
            return false, prepErr or "STORAGE_WRITE_FAILED"
        end
        tmpPath = tPath
    end

    -- Phase 2: If widgetConfig has changes, commit widget_config.json via SafeStorage
    if hasWidgetChanges then
        local saveOk, saveErr = saveWidgetConfig("cef_menu")
        if not saveOk then
            if tmpPath then
                pcall(os.remove, tmpPath)
            end
            applyRollbackState()
            return false, saveErr or "STORAGE_WRITE_FAILED"
        end
    end

    -- Phase 3: If numberFormat has changes, commit prepared temp file
    if hasNumberFormatChange then
        local commitOk, commitErr = commitNumberFormatTemp(tmpPath)
        if not commitOk then
            if hasWidgetChanges then
                -- Rollback in-memory widgetConfig to rollbackValues
                applyRollbackState()

                -- P1-C fix: Check result of compensating saveWidgetConfig
                local compOk, compErr = saveWidgetConfig("cef_menu")
                if compOk then
                    -- Full compensation succeeded: both disk files are in clean baseline state
                    if devToolsInstance then
                        devToolsInstance.persistedRevision = currentServerRev
                    end
                    authoritativeRevision = currentServerRev
                    return false, commitErr or "NUMBER_FORMAT_COMMIT_FAILED"
                else
                    -- DOUBLE FAULT: widget_config.json could NOT be reverted on disk!
                    -- Restore in-memory widgetConfig from widgetPersistedState to reflect disk reality:
                    if widgetPersistedState then
                        for k, v in pairs(widgetPersistedState) do
                            widgetConfig[k] = v
                        end
                    end
                    local diskRev = getPersistedRevision()
                    _G.lastPartialCommit = {
                        requestId = reqId,
                        timestamp = os.time(),
                        serverRevision = diskRev,
                        widgetConfigSaved = true,
                        numberFormatSaved = false,
                        compError = compErr,
                        commitError = commitErr
                    }
                    Logger.error("STORAGE", "CRITICAL: Partial commit occurred! Failed to rollback widget_config: " .. tostring(compErr))
                    if notifyCefMenuConfigUpdated then
                        notifyCefMenuConfigUpdated("partial_commit_recovery")
                    end
                    return false, "PARTIAL_COMMIT_RECOVERY_REQUIRED: " .. tostring(compErr)
                end
            end
            return false, commitErr or "NUMBER_FORMAT_COMMIT_FAILED"
        end

        numberFormat = changes.numberFormat
        if widgetConfig then widgetConfig.numberFormat = numberFormat end
        if widgetPersistedState then widgetPersistedState.numberFormat = numberFormat end
        if arzBridge then
            arzBridge:sendCommand("setNumberFormat", numberFormat)
        else
            evalanon(("if (window.setNumberFormat) window.setNumberFormat(%d);"):format(numberFormat))
        end

        if not hasWidgetChanges then
            authoritativeRevision = authoritativeRevision + 1
            if devToolsInstance then
                devToolsInstance.persistedRevision = authoritativeRevision
            end
        end
    end

    local finalRev = getPersistedRevision()

    -- 10. Record in Bounded Request Cache
    if #processedRequestOrder >= MAX_PROCESSED_REQUESTS then
        local oldestReq = table.remove(processedRequestOrder, 1)
        if oldestReq then processedRequestCache[oldestReq] = nil end
    end
    table.insert(processedRequestOrder, reqId)
    processedRequestCache[reqId] = {
        revision = finalRev,
        timestamp = os.time(),
        committedChanges = changes
    }

    if hasWidgetChanges and syncWidgetConfigToCef then
        syncWidgetConfigToCef()
    end

    return true, nil, finalRev
end

function syncWidgetConfigToCef()
    if not hudInjected then return end
    if arzBridge then
        local isDegraded = (arzBridge.state == "DEGRADED_UNILATERAL")
        if widgetsReady or isDegraded then
            arzBridge:sendCommand("setWidgetConfig", widgetConfig)
        end
        if radarReady or isDegraded then
            local radarPayload = {
                enabled = (widgetConfig.enabled and widgetConfig.radar.enabled),
                theme = widgetConfig.theme,
                frameStyle = widgetConfig.radar.frameStyle or widgetConfig.frameStyle,
                glow = widgetConfig.glow,
                frameAnim = (widgetConfig.frameAnim ~= false),
                offsetX = widgetConfig.radar.offsetX or 0,
                offsetY = widgetConfig.radar.offsetY or 0,
                scale = widgetConfig.radar.scale or 100,
                calibrating = isRadarCalibrating
            }
            arzBridge:sendCommand("setRadarConfig", radarPayload)
        end
    else
        local ok, jsonStr = pcall(encodeJson, widgetConfig)
        if ok and jsonStr and #jsonStr > 0 then
            evalanon(([=[
                if (window.setWidgetConfig) {
                    window.setWidgetConfig(%s);
                } else {
                    window.__pendingWidgetConfig = %s;
                }
            ]=]):format(jsonStr, jsonStr))
        end

        local radarPayload = {
            enabled = (widgetConfig.enabled and widgetConfig.radar.enabled),
            theme = widgetConfig.theme,
            frameStyle = widgetConfig.radar.frameStyle or widgetConfig.frameStyle,
            glow = widgetConfig.glow,
            frameAnim = (widgetConfig.frameAnim ~= false),
            offsetX = widgetConfig.radar.offsetX or 0,
            offsetY = widgetConfig.radar.offsetY or 0,
            scale = widgetConfig.radar.scale or 100,
            calibrating = isRadarCalibrating
        }
        local okR, radarJson = pcall(encodeJson, radarPayload)
        if okR and radarJson and #radarJson > 0 then
            evalanon(([=[
                if (window.setRadarConfig) {
                    window.setRadarConfig(%s);
                } else {
                    window.__pendingRadarConfig = %s;
                }
            ]=]):format(radarJson, radarJson))
        end
    end
end

local function injectOptionalComponentFile(fileName, displayTag, compKey, opts)
    if opts and opts.isAborted and opts.isAborted() then
        return false, "CANCELLED"
    end
    local path = HUD_FILES .. "\\cef\\" .. fileName -- [GomezTools]
    local f, openErr = io.open(path, "r")
    if not f then
        Logger.warn("CEF", string.format("Component unavailable: %s not found (%s)", fileName, tostring(openErr)))
        if displayTag then
            print(string.format("[Arizona HUD] [%s] Предупреждение: файл %s не найден (%s).", displayTag, fileName, tostring(openErr)))
        end
        if recordComponentFailure and not opts.skipRecordFailure then
            recordComponentFailure(compKey or fileName, "file_missing", tostring(openErr))
        end
        return false, "FILE_MISSING"
    end

    local code = f:read("*a")
    f:close()
    if not code or #code == 0 then
        Logger.warn("CEF", string.format("Component unavailable: %s is empty", fileName))
        if displayTag then
            print(string.format("[Arizona HUD] [%s] Ошибка: файл %s пуст.", displayTag, fileName))
        end
        if recordComponentFailure and not opts.skipRecordFailure then
            recordComponentFailure(compKey or fileName, "file_empty", "empty file")
        end
        return false, "FILE_EMPTY"
    end

    local txOk, txErr = true, nil
    local sendOk, sendRes, sendReason = pcall(function()
        return sendLongJS(code, fileName, opts)
    end)
    if not sendOk then
        txOk = false
        txErr = tostring(sendRes)
    elseif sendRes == false then
        if sendReason == "CANCELLED" then
            return false, "CANCELLED"
        end
        txOk = false
        txErr = tostring(sendReason or "transfer_failed")
    end

    if not txOk then
        Logger.error("CEF", string.format("Сбой отправки %s в CEF: %s", fileName, tostring(txErr)))
        if displayTag then
            print(string.format("[Arizona HUD] [%s] Сбой отправки %s в CEF: %s", displayTag, fileName, tostring(txErr)))
        end
        if recordComponentFailure and not opts.skipRecordFailure then
            recordComponentFailure(compKey or fileName, "js_transfer_failed", tostring(txErr):sub(1, 80))
        end
        return false, "JS_TRANSFER_FAILED"
    end

    return true, "OK"
end

function injectCustomWidgets(opts)
    return injectOptionalComponentFile("widgets.js", "Widgets", "widgets", opts or {})
end

function injectCustomRadar(opts)
    return injectOptionalComponentFile("radar.js", "Radar", "radar", opts or {})
end

function injectCustomMenu(opts)
    return injectOptionalComponentFile("menu.js", nil, "menu", opts or {})
end

local function loadSnowLevel()
    local file = io.open(snowSettingPath, "r")
    if not file then return end
    local level = tonumber(file:read("*l"))
    file:close()
    if level and level >= 0 and level <= 10 and level == math.floor(level) then
        snowLevel = level
    end
end

local function setSnowLevelCmd(level)
    local file = io.open(snowSettingPath, "w")
    if not file then
        msg("Не удалось сохранить уровень снега.")
        return
    end
    local written = file:write(tostring(level))
    local closed = file:close()
    if not written or not closed then
        msg("Не удалось сохранить уровень снега.")
        return
    end
    snowLevel = level
    if hudInjected then
        if arzBridge then
            arzBridge:sendCommand("setHudSnowLevel", level)
        else
            evalanon(("if (window.setHudSnowLevel) window.setHudSnowLevel(%d);"):format(level))
        end
    end
    msg(level == 0 and "Снег выключен." or ("Снег в зимнем пресете: %d/10."):format(level))
end

local function loadStaminaSetting()
    local file = io.open(staminaSettingPath, "r")
    if file then
        staminaHidden = file:read("*l") == "1"
        file:close()
    end
end

-- [PERF 2026-12-18] Эко-режим HUD: без бесконечных декоративных анимаций, чтобы CEF
-- не перерисовывал и не копировал кадр в игру каждый кадр, пока на экране ничего не меняется.
ArzHudEco = { enabled = true, path = getWorkingDirectory() .. "\\cef\\eco_mode.txt", identTick = 0 }
function ArzHudEco.load()
    local file = io.open(ArzHudEco.path, "r")
    if file then
        ArzHudEco.enabled = file:read("*l") ~= "0"
        file:close()
    end
end
function ArzHudEco.js()
    return ("if (window.setHudEco) window.setHudEco(%d);"):format(ArzHudEco.enabled and 1 or 0)
end
-- quiet = true: переключили из /hudmenu, без сообщения в чат
function ArzHudEco.set(on, quiet)
    ArzHudEco.enabled = on and true or false
    local file = io.open(ArzHudEco.path, "w")
    if file then
        file:write(ArzHudEco.enabled and "1" or "0")
        file:close()
    end
    if hudInjected then evalanon(ArzHudEco.js()) end
    if quiet then return end
    msg(ArzHudEco.enabled and "Эко-режим HUD включён: декоративные анимации отключены, браузер разгружен."
        or "Эко-режим HUD выключен: все анимации включены.")
end
function ArzHudEco.toggle()
    ArzHudEco.set(not ArzHudEco.enabled)
end

-- [PERF 2026-12-21] Лайт-режим для всего интерфейса Аризоны: анимации и переходы
-- заканчиваются мгновенно, backdrop-filter (размытие фона) отключён. Файлы Аризоны не трогаем.
ArzHudLite = { enabled = true, path = getWorkingDirectory() .. "\\cef\\lite_mode.txt" }
function ArzHudLite.load()
    local file = io.open(ArzHudLite.path, "r")
    if file then
        ArzHudLite.enabled = file:read("*l") ~= "0"
        file:close()
    end
end
function ArzHudLite.js()
    return ("if (window.setArzLite) window.setArzLite(%d);"):format(ArzHudLite.enabled and 1 or 0)
end
function ArzHudLite.set(on, quiet)
    ArzHudLite.enabled = on and true or false
    local file = io.open(ArzHudLite.path, "w")
    if file then
        file:write(ArzHudLite.enabled and "1" or "0")
        file:close()
    end
    if hudInjected then evalanon(ArzHudLite.js()) end
    if quiet then return end
    msg(ArzHudLite.enabled and "Лайт-режим включён: анимации и размытие в интерфейсе Аризоны отключены."
        or "Лайт-режим выключен: интерфейс Аризоны как в оригинале.")
end
function ArzHudLite.toggle()
    ArzHudLite.set(not ArzHudLite.enabled)
end

local function toggleStaminaCmd()
    local hide = not staminaHidden
    local file = io.open(staminaSettingPath, "w")
    if not file then
        msg("Не удалось сохранить настройку полоски выносливости.")
        return
    end
    local written = file:write(hide and "1" or "0")
    local closed = file:close()
    if not written or not closed then
        msg("Не удалось сохранить настройку полоски выносливости.")
        return
    end
    staminaHidden = hide
    if hudInjected then
        if arzBridge then
            arzBridge:sendCommand("setStaminaHidden", hide and 1 or 0)
        else
            evalanon(("if (window.setStaminaHidden) window.setStaminaHidden(%d);"):format(hide and 1 or 0))
        end
    end
    msg(hide and "Полоска выносливости скрыта." or "Полоска выносливости включена.")
end

function loadSpeedoCompact()
    local f = io.open(speedoCompactFilePath, "r")
    if f then
        local content = f:read("*a")
        f:close()
        if content then
            local num = tonumber(content:match("(%d+)"))
            if num == 1 then
                speedoCompactState = true
                return
            end
        end
    end
    speedoCompactState = false
end

function saveSpeedoCompact(state)
    speedoCompactState = state
    local f = io.open(speedoCompactFilePath, "w")
    if f then
        f:write(state and "1" or "0")
        f:close()
    end
end

function toggleSpeedoCompactCmd()
    local newState = not speedoCompactState
    saveSpeedoCompact(newState)
    if hudInjected then
        if arzBridge then
            arzBridge:sendCommand("setSpeedoCompact", newState)
        else
            evalanon(("if (window.setSpeedoCompact) window.setSpeedoCompact(%s);"):format(newState and "true" or "false"))
        end
    end
    if newState then
        msg("Компактный режим спидометра {00FF00}включен{FFFFFF}.")
    else
        msg("Компактный режим спидометра {FF3333}выключен{FFFFFF} (стандартный размер).")
    end
end

local currentHudStyle = 1

function loadHudStyle()
    loadSpeedoCompact()
    local f = io.open(hudStyleFilePath, "r")
    if f then
        local content = f:read("*a")
        f:close()
        if content then
            local num = tonumber(content:match("(%d+)"))
            if num == 1 or num == 2 or num == 3 then
                currentHudStyle = num
                return
            end
        end
    end
    currentHudStyle = 1
end

function saveHudStyle(num)
    currentHudStyle = num
    local f = io.open(hudStyleFilePath, "w")
    if f then
        f:write(tostring(num))
        f:close()
    end
end

function setHudStyleCmd(num)
    local n = tonumber(num) or 1
    if n ~= 1 and n ~= 2 and n ~= 3 then n = 1 end
    saveHudStyle(n)
    if hudInjected then
        if arzBridge then
            arzBridge:sendCommand("setHudStyle", n)
        else
            evalanon(("if (window.setHudStyle) window.setHudStyle(%d);"):format(n))
        end
    end
    if n == 1 then
        msg("Включен стандартный дизайн HUD (Стиль 1).")
    elseif n == 3 then
        msg("Включен зимний дизайн HUD (Стиль 3).")
    else
        msg("Включен темный альтернативный дизайн HUD (Стиль 2).")
    end
end

local profilesData = {}
local activeProfileKey = nil
local lastServerAddress = nil
local isViceCityHudActive = false
local cachedCmdNick = nil
local cachedCmdHost = nil

local dailyState = {
    date = os.date("%Y-%m-%d"),
    total = 0,
    history = {}
}
local sessionBaseMoney = nil

-- [GomezTools] Что написать в строке под деньгами. Считает блок «Заработок» (hud\init.lua, env.hudDaily), а пока он
-- выключен или ещё не знает аккаунт, остаётся прежний счётчик.
function dailyShown() return (hudDaily and hudDaily()) or (dailyState and dailyState.total) or 0 end
local profileBaseMoney = {}

function getCommandLineParams()
    if cachedCmdNick and cachedCmdHost then
        return cachedCmdNick, cachedCmdHost
    end
    local ok, cmdPtr = pcall(ffi.C.GetCommandLineA)
    if ok and cmdPtr ~= nil then
        local cmdStr = ffi.string(cmdPtr)
        cachedCmdNick = cmdStr:match("%-n%s+([%w_%-]+)")
        cachedCmdHost = cmdStr:match("%-h%s+([%w%-%.]+)")
    end
    return cachedCmdNick, cachedCmdHost
end

-- [GomezTools] На Vice City к нику дописан номер родного сервера: [16]Nick_Name, а до входа
-- в аккаунт вместо ника стоят цифры или адрес сервера. Из-за этого заработок одного
-- персонажа расходился по нескольким профилям. nil: это ещё не ник.
function cleanPlayerNick(nick)
    if type(nick) ~= "string" then return nil end
    nick = nick:gsub("^%[%d+%]", ""):gsub("%[%d+%]$", "")
    if not nick:find("%a") then return nil end
    return nick
end

-- Ник точно как на сервере, вместе с номером, или nil.
function serverPlayerNick()
    if sampGetGamestate() ~= 3 or not doesCharExist(PLAYER_PED) then return nil end
    local res, myId = sampGetPlayerIdByCharHandle(PLAYER_PED)
    local nick = res and myId and myId ~= -1 and sampGetPlayerNickname(myId) or nil
    if type(nick) == "string" and nick ~= "" then return nick end
end

-- Название сервера по ключу профиля. В самих профилях подпись часто оставалась от прошлого сервера.
function profileServerTitle(key, fallback)
    for _, srv in ipairs(knownServers) do
        local tag = sanitizeKey(srv.title) .. "_"
        if type(key) == "string" and key:sub(1, #tag) == tag then return srv.title end
    end
    return fallback or "Arizona"
end

function getPlayerNickRaw()
    if sampGetGamestate() == 3 and doesCharExist(PLAYER_PED) then
        local res, myId = sampGetPlayerIdByCharHandle(PLAYER_PED)
        if res and myId and myId ~= -1 then
            local nick = cleanPlayerNick(sampGetPlayerNickname(myId))
            if nick then return nick end
        end
    end
    local cmdNick, _ = getCommandLineParams()
    if cmdNick and #cmdNick > 0 then
        return cmdNick
    end
    return "player"
end

function getServerTagRaw()
    if isViceCityHudActive then
        return "vice_city"
    end
    -- [GomezTools] номер перед ником бывает только на Vice City. Раньше деньги, пришедшие до её
    -- интерфейса, записывались на родной сервер.
    local shown = serverPlayerNick()
    if shown and shown:match("^%[%d+%]") then return "vice_city" end
    if serverCache.title and #serverCache.title > 0 then
        local lower = serverCache.title:lower()
        if lower:find("vice") then
            return "vice_city"
        end
        return serverCache.title
    end
    local sName = sampGetCurrentServerName()
    if type(sName) == "string" and #sName > 0 then
        local matched = matchServerTitleFromString(sName)
        if matched then return matched end
    end
    local _, cmdHost = getCommandLineParams()
    if cmdHost and #cmdHost > 0 then
        local matched = matchServerTitleFromString(cmdHost)
        if matched then return matched end
    end
    local ip, port = sampGetCurrentServerAddress()
    if ip and port and #ip > 0 then
        return ip .. "_" .. tostring(port)
    end
    return "arizona"
end

function sanitizeKey(s)
    if not s or type(s) ~= "string" then return "unknown" end
    local clean = s:lower():gsub("%s+", "_"):gsub("[^%w_]", ""):gsub("^_+", ""):gsub("_+$", "")
    if #clean == 0 then return "unknown" end
    return clean
end

function getProfileKey()
    local srv = sanitizeKey(getServerTagRaw())
    local nick = sanitizeKey(getPlayerNickRaw())
    return srv .. "_" .. nick
end

function msg(...)
    hudSay(table.concat({ ... }, ', ')) -- [GomezTools] общий вид сообщений, см. hud\init.lua
end

-- Определение названия сервера по строке (hostname или аргументы запуска лаунчера)
function matchServerTitleFromString(str)
    if type(str) ~= "string" or #str == 0 then return nil end
    local lower = str:lower()
    for _, srv in ipairs(knownServers) do
        if lower:find(srv.pattern) then
            return srv.title
        end
    end
    local afterPipe = str:match("%|%s*([%a][%a%-%s]+)")
    if afterPipe then
        local trimmed = afterPipe:match("^%s*(.-)%s*$")
        if trimmed and #trimmed > 1 and trimmed:lower() ~= "arizona" and trimmed:lower() ~= "server" then -- [GomezTools]
            return trimmed
        end
    end
    return nil
end

-- Определение сервера из аргументов запуска (-h gilbert.arizona-rp.com)
function detectServerFromCmdLine()
    local _, host = getCommandLineParams()
    if host then
        local matched = matchServerTitleFromString(host)
        if matched then return matched end
    end
    return nil
end

-- Определение множителя (X2 / X3 / X4) из названия сервера или объекта serverInfo
function extractMultiplierFromTable(t)
    if type(t) ~= "table" then return nil end
    local candidates = { "multiplier", "x", "X", "bonus", "payday", "rate", "donate" }
    for _, key in ipairs(candidates) do
        local v = t[key]
        if v ~= nil then
            local num = tonumber(v)
            if not num and type(v) == "string" then
                num = tonumber(v:match("(%d+)"))
            end
            if num then
                if num >= 2 and num <= 4 and num == math.floor(num) then
                    return num
                elseif num == 0 or num == 1 then
                    return 1
                end
            end
        end
    end
    return nil
end

-- [GomezTools] Есть ли в названии одно из известных имён серверов (спрашивает hud\init.lua).
function isKnownServerName(name)
    name = type(name) == "string" and name:lower() or ""
    for _, srv in ipairs(knownServers) do
        if name:find(srv.pattern) then return true end
    end
    return false
end

function refreshServerInfoFromSamp()
    if not serverCache.title then
        serverCache.title = detectServerFromCmdLine()
    end

    local hostname = sampGetCurrentServerName()
    if type(hostname) == "string" and #hostname > 0 then
        if not serverCache.fromPacket or not serverCache.title then
            local matched = matchServerTitleFromString(hostname)
            if matched then
                serverCache.title = matched
            end
        end
        -- Проверяем, не указан ли множитель X4 / X3 прямо в названии сервера
        local hostMult = hostname:match("[xX\213\245](%d)")
        if hostMult then
            local m = tonumber(hostMult)
            if m and m >= 2 and m <= 4 and not serverCache.fromPacket then
                serverCache.multiplier = m
            end
        end
    end

    if sampGetGamestate() == 3 and doesCharExist(PLAYER_PED) then
        local res, myId = sampGetPlayerIdByCharHandle(PLAYER_PED)
        if res and myId and myId ~= -1 then
            serverCache.id = myId
        end

        local okCount, count = pcall(function()
            -- Count the full connected roster, including ourselves exactly once.
            -- Player-count helpers differ on whether they include the local player.
            local maxId = math.max(sampGetMaxPlayerId(false), serverCache.id or 0)
            local total = 0
            for id = 0, maxId do
                if id == serverCache.id or sampIsPlayerConnected(id) then total = total + 1 end
            end
            return total
        end)
        if okCount and type(count) == 'number' and count >= 0 then
            serverCache.online = math.floor(count)
        end
    end
end

local function sanitizeHistory(hist)
    local clean = {}
    if type(hist) ~= "table" then return clean end
    for k, v in pairs(hist) do
        local num = tonumber(v)
        if num and SafeStorage.isFiniteNumber(num) and num >= MIN_MONEY_LIMIT and num <= MAX_MONEY_LIMIT then
            clean[tostring(k)] = num
        else
            clean[tostring(k)] = 0
        end
    end
    return clean
end

local function isProvisionalServerTag(tag)
    if not tag or type(tag) ~= "string" or #tag == 0 then return false end
    if tag == "arizona" or tag == "unknown" or tag == "server" or tag:find("samp", 1, true) then
        return true
    end
    if tag:match("^[%d_]+$") then
        return true
    end
    return false
end

function switchProfile(newKey, force)
    if not newKey or #newKey == 0 then return end
    if not force and newKey == activeProfileKey then return end

    local isRefinement = false
    local curNick = sanitizeKey(getPlayerNickRaw())
    local oldKey = activeProfileKey

    if oldKey and oldKey ~= newKey then
        local curIp, curPort = sampGetCurrentServerAddress()
        local curAddr = (curIp and curPort and #curIp > 0) and (curIp .. ":" .. tostring(curPort)) or nil
        if (lastServerAddress == nil or curAddr == lastServerAddress) and #curNick > 0 then
            if oldKey:sub(-#curNick) == curNick and newKey:sub(-#curNick) == curNick then
                local oldSrv = oldKey:sub(1, -(#curNick + 2))
                local newSrv = newKey:sub(1, -(#curNick + 2))
                if isProvisionalServerTag(oldSrv) and not isProvisionalServerTag(newSrv) then
                    isRefinement = true
                end
            end
        end
    end

    if oldKey and oldKey ~= newKey and profilesData[oldKey] and dailyState then
        if dailyState == profilesData[oldKey] then
            profilesData[oldKey].total = dailyState.total or 0
            profilesData[oldKey].date = dailyState.date
            profilesData[oldKey].history = dailyState.history
        end
        if sessionBaseMoney ~= nil and sessionBaseMoney >= 0 then
            profileBaseMoney[oldKey] = sessionBaseMoney
        end
        saveDailyMoney()
    end

    if isRefinement then
        if sessionBaseMoney ~= nil and sessionBaseMoney >= 0 and profileBaseMoney[newKey] == nil then
            profileBaseMoney[newKey] = sessionBaseMoney
        end
        if profilesData[oldKey] then
            local mergeSuccess = false
            local ok, err = pcall(function()
                local oldProf = profilesData[oldKey]
                if type(oldProf) ~= "table" then return end

                local today = os.date("%Y-%m-%d")
                local oldDate = oldProf.date or today
                local oldHist = (type(oldProf.history) == "table") and oldProf.history or {}

                if oldDate ~= today and oldProf.total and oldProf.total ~= 0 then
                    local curYest = tonumber(oldHist[oldDate]) or 0
                    if curYest == 0 then
                        oldHist[oldDate] = oldProf.total
                    end
                end

                profilesData[newKey] = profilesData[newKey] or {
                    server = serverCache.title or "Arizona",
                    nick = getPlayerNickRaw(),
                    date = today,
                    total = 0,
                    history = {}
                }
                local newProf = profilesData[newKey]
                newProf.history = (type(newProf.history) == "table") and newProf.history or {}

                -- 1. Merge all historical dates (excluding today to prevent double counting)
                for hDate, hVal in pairs(oldHist) do
                    if hDate ~= today then
                        local num = tonumber(hVal)
                        if num and SafeStorage.isFiniteNumber(num) then
                            local existing = tonumber(newProf.history[hDate]) or 0
                            local mergedVal = existing + num
                            if SafeStorage.isFiniteNumber(mergedVal) and mergedVal >= MIN_MONEY_LIMIT and mergedVal <= MAX_MONEY_LIMIT then
                                newProf.history[hDate] = mergedVal
                            else
                                newProf.history[hDate] = existing
                            end
                        end
                    end
                end

                -- 2. Transfer today's provisional earnings strictly once to today's total
                local todayProvDelta = 0
                if oldDate == today then
                    todayProvDelta = tonumber(oldProf.total) or 0
                else
                    todayProvDelta = tonumber(oldHist[today]) or 0
                end

                if todayProvDelta ~= 0 then
                    local curTot = tonumber(newProf.total) or 0
                    local newTot = curTot + todayProvDelta
                    if SafeStorage.isFiniteNumber(newTot) and newTot >= MIN_MONEY_LIMIT and newTot <= MAX_MONEY_LIMIT then
                        newProf.total = newTot
                    end
                end

                newProf.date = today
                newProf.history[today] = newProf.total

                -- 3. Transfer pending deltas
                if pendingDeltas[oldKey] then
                    pendingDeltas[newKey] = pendingDeltas[newKey] or {}
                    for dDate, dVal in pairs(pendingDeltas[oldKey]) do
                        pendingDeltas[newKey][dDate] = (pendingDeltas[newKey][dDate] or 0) + dVal
                    end
                    pendingDeltas[oldKey] = nil
                end

                mergeSuccess = true
            end)

            -- If safe merge succeeded, remove provisional profile to avoid JSON clutter.
            -- If merge failed or encountered errors, preserve oldKey profile in JSON!
            if ok and mergeSuccess then
                profilesData[oldKey] = nil
            end
        end
    end

    sessionBaseMoney = profileBaseMoney[newKey] or nil
    activeProfileKey = newKey
    local today = os.date("%Y-%m-%d")

    if isRefinement then
        saveDailyMoney()
    end

    if not profilesData[newKey] then
        profilesData[newKey] = {
            server = serverCache.title or "Arizona",
            nick = getPlayerNickRaw(),
            date = today,
            total = 0,
            history = {}
        }
    end

    local prof = profilesData[newKey]
    prof.date = prof.date or today
    prof.history = prof.history or {}
    prof.total = tonumber(prof.total) or 0

    if prof.date ~= today then
        prof.history[prof.date] = prof.total
        prof.date = today
        prof.total = tonumber(prof.history[today]) or 0
    end
    prof.history[today] = prof.total

    dailyState = prof
    Logger.info("MONEY", string.format("Profile switched (refinement: %s)", tostring(isRefinement)))

    if hudInjected then
        if arzBridge then
            arzBridge:sendStreaming("event.customhud.dailyMoney", dailyShown())
        else
            evalanon(("if (window.executeCustomEvent) window.executeCustomEvent('event.customhud.dailyMoney', %.0f);"):format(dailyShown()))
        end
    end
end

local function parseDailyProfiles(data, today)
    if type(data.profiles) == "table" then
        for pKey, pData in pairs(data.profiles) do
            if type(pData) == "table" then
                local h = sanitizeHistory(pData.history)
                local d = pData.date or today
                local tot = tonumber(pData.total) or 0
                if not SafeStorage.isFiniteNumber(tot) or tot < MIN_MONEY_LIMIT or tot > MAX_MONEY_LIMIT then tot = 0 end
                if d ~= today then
                    h[d] = tot
                    d = today
                    tot = tonumber(h[today]) or 0
                end
                profilesData[pKey] = {
                    server = pData.server or "Server",
                    nick = pData.nick or "Player",
                    date = d,
                    total = tot,
                    history = h
                }
            end
        end
    elseif data.date ~= nil or data.history ~= nil or data.total ~= nil then
        local initKey = getProfileKey()
        local h = sanitizeHistory(data.history)
        local d = data.date or today
        local tot = tonumber(data.total) or 0
        if not SafeStorage.isFiniteNumber(tot) or tot < MIN_MONEY_LIMIT or tot > MAX_MONEY_LIMIT then tot = 0 end
        if d ~= today then
            h[d] = tot
            d = today
            tot = tonumber(h[today]) or 0
        end
        profilesData[initKey] = {
            server = serverCache.title or "Gilbert",
            nick = getPlayerNickRaw(),
            date = d,
            total = tot,
            history = h
        }
    end
end

function reloadAndReconcileDailyMoney()
    if not SafeStorage.needsReload("daily_money") then
        return SafeStorage.isLoaded("daily_money")
    end

    local st, err = SafeStorage.getFileStatus(dailyFilePath)
    if st == SafeStorage.FILE_STATUS.SHARING_VIOLATION then
        SafeStorage.setNeedsReload("daily_money", true)
        return false, "STILL_BUSY"
    elseif st == SafeStorage.FILE_STATUS.ACCESS_DENIED then
        SafeStorage.setContextState("daily_money", "IO_ERROR", 5)
        SafeStorage.setNeedsReload("daily_money", true)
        return false, "ACCESS_DENIED"
    elseif st ~= SafeStorage.FILE_STATUS.EXISTS then
        SafeStorage.setNeedsReload("daily_money", true)
        return false, "FILE_NOT_FOUND"
    end

    local content, sz, rSt = SafeStorage.readFile(dailyFilePath)
    if rSt == "OPEN_FAILED" and (sz == 32 or sz == 33) then
        SafeStorage.setNeedsReload("daily_money", true)
        return false, "STILL_BUSY"
    elseif rSt == "OPEN_FAILED" and sz == 5 then
        SafeStorage.setContextState("daily_money", "IO_ERROR", 5)
        SafeStorage.setNeedsReload("daily_money", true)
        return false, "ACCESS_DENIED"
    end

    if rSt ~= "OK" or not content or not validateDailyMoney(content) then
        local recOk, recSrc = SafeStorage.safeRestore("daily_money", dailyFilePath, dailyBakPath, dailyBak1Path, validateDailyMoney)
        if recOk then
            content, sz, rSt = SafeStorage.readFile(dailyFilePath)
        elseif recSrc == "BACKUP_BUSY" or recSrc == "MAIN_BUSY" then
            SafeStorage.setNeedsReload("daily_money", true)
            return false, "STILL_BUSY"
        else
            SafeStorage.setNeedsReload("daily_money", true)
            return false, "INVALID_DISK_DATA"
        end
    end
    if rSt ~= "OK" or not content or not validateDailyMoney(content) then
        SafeStorage.setNeedsReload("daily_money", true)
        return false, "INVALID_DISK_DATA"
    end

    local ok, data = pcall(decodeJson, content)
    if not ok or type(data) ~= "table" then
        SafeStorage.setNeedsReload("daily_money", true)
        return false, "DECODE_FAILED"
    end

    local today = os.date("%Y-%m-%d")
    local curKey = activeProfileKey or getProfileKey()

    -- 1. Загружаем все существующие профили с диска
    profilesData = {}
    parseDailyProfiles(data, today)

    -- 2. Применяем накопленные изменения по каждому профилю и дате
    for pKey, dateMap in pairs(pendingDeltas) do
        if not profilesData[pKey] then
            profilesData[pKey] = {
                server = serverCache.title or "Server",
                nick = getPlayerNickRaw() or "Player",
                date = today,
                total = 0,
                history = {}
            }
        end

        local prof = profilesData[pKey]
        prof.history = prof.history or {}

        for d, delta in pairs(dateMap) do
            if delta ~= 0 then
                if prof.date == d then
                    prof.total = (prof.total or 0) + delta
                    prof.history[d] = prof.total
                else
                    prof.history[d] = (prof.history[d] or 0) + delta
                    if d == today then
                        prof.total = prof.history[d]
                        prof.date = today
                    end
                end
            end
        end
    end

    -- Очищаем отложенные дельты только после успешного переноса
    pendingDeltas = {}

    if curKey and profilesData[curKey] then
        dailyState = profilesData[curKey]
    end

    SafeStorage.setLoaded("daily_money", true)
    SafeStorage.setNeedsReload("daily_money", false)
    SafeStorage.setContextState("daily_money", "HEALTHY", 0)

    if hudInjected and dailyState then
        evalanon(("if (window.executeCustomEvent) window.executeCustomEvent('event.customhud.dailyMoney', %.0f);"):format(dailyShown()))
    end

    return true
end

function getProfilesData()
    return profilesData
end

function getDailyState()
    return dailyState
end

function loadDailyMoney()
    local today = os.date("%Y-%m-%d")
    local state, validContent = SafeStorage.assessStateOnStartup("daily_money", dailyFilePath, dailyBakPath, dailyBak1Path, validateDailyMoney)

    if state == "HEALTHY" or state == "RECOVERED" then
        local content = validContent
        if not content or #content == 0 then
            local c, sz, rSt = SafeStorage.readFile(dailyFilePath)
            if rSt == "OK" and c and #c > 0 then
                content = c
            else
                SafeStorage.setNeedsReload("daily_money", true)
                local currentKey = getProfileKey()
                switchProfile(currentKey, true)
                return
            end
        end
        local ok, data = pcall(decodeJson, content)
        if ok and type(data) == "table" then
            profilesData = {}
            parseDailyProfiles(data, today)
            tidyMoneyProfiles() -- [GomezTools]
            SafeStorage.setLoaded("daily_money", true)
        else
            SafeStorage.setNeedsReload("daily_money", true)
        end
    elseif state == "FIRST_INSTALL" then
        profilesData = {}
        SafeStorage.setLoaded("daily_money", true)
    elseif state == "TRANSIENT_IO_BUSY" then
        profilesData = profilesData or {}
        SafeStorage.setNeedsReload("daily_money", true)
    else
        profilesData = profilesData or {}
        SafeStorage.setWriteLock("daily_money", true)
    end

    local currentKey = getProfileKey()
    switchProfile(currentKey, true)
end

local function getCurrentTimestamp()
    local ok, t = pcall(os.time, os.date("*t"))
    if ok and type(t) == "number" then return t end
    local ok2, t2 = pcall(os.time)
    if ok2 and type(t2) == "number" then return t2 end
    return 0
end

-- [FIX 2026-12-07 / FPS] Отложенное (debounce) сохранение суточного дохода.
-- Раньше saveDailyMoney() вызывался на КАЖДОЕ изменение денег прямо из onReceivePacket,
-- то есть в игровом потоке: encodeJson всех профилей + чтение/валидация старого файла +
-- запись temp-файла с FlushFileBuffers + ReplaceFileW/MoveFileExW(WRITE_THROUGH) для бэкапов.
-- Это синхронный доступ к диску и микрофризы при каждой покупке/зарплате.
-- Теперь processMoneyUpdate() только помечает данные "грязными", а запись на диск делает
-- periodicTick() не чаще раза в DailySave.INTERVAL_SEC секунд.
-- Немедленно (как и раньше) сохраняется: смена дня, смена профиля (switchProfile),
-- /resetmoney и выгрузка скрипта (onScriptTerminate) — там данные не теряются.
-- Цена: при краше игры могут потеряться изменения максимум за последние N секунд.
-- Состояние собрано в одну таблицу: у главного чанка Lua лимит 200 локальных переменных.
local DailySave = {
    INTERVAL_SEC = 15, -- не чаще раза в N секунд
    dirty = false,     -- есть несохранённые изменения суточного дохода
    lastSaveAt = 0     -- os.time() последней успешной записи
}

function saveDailyMoney()
    if SafeStorage.needsReload("daily_money") then
        local reloaded, err = reloadAndReconcileDailyMoney()
        if not reloaded then
            SafeStorage.setPendingSave("daily_money", true)
            return false, "RELOAD_DEFERRED_" .. tostring(err)
        end
    end

    if not SafeStorage.isLoaded("daily_money") then
        return false, "NOT_LOADED"
    end

    if not activeProfileKey then return false, "NO_ACTIVE_KEY" end
    profilesData = profilesData or {}

    local today = os.date("%Y-%m-%d")
    if not profilesData[activeProfileKey] then
        profilesData[activeProfileKey] = {
            server = serverCache.title or "Server",
            nick = getPlayerNickRaw(),
            date = today,
            total = (dailyState and dailyState.total) or 0,
            history = {}
        }
    end

    local prof = profilesData[activeProfileKey]
    prof.server = profileServerTitle(activeProfileKey, serverCache.title or prof.server) -- [GomezTools]
    prof.nick = getPlayerNickRaw() or prof.nick or "Player"
    prof.date = prof.date or today
    if dailyState and dailyState == prof then
        prof.total = dailyState.total or prof.total or 0
    else
        prof.total = prof.total or 0
    end
    prof.history = prof.history or {}
    if prof.date then
        prof.history[prof.date] = prof.total
    end

    for _, p in pairs(profilesData) do
        if type(p) == "table" and type(p.history) == "table" then
            local keys = {}
            for d, _ in pairs(p.history) do
                if type(d) == "string" and d:match("^%d%d%d%d%-%d%d%-%d%d$") then
                    table.insert(keys, d)
                end
            end
            table.sort(keys)
            while #keys > 35 do
                local oldest = table.remove(keys, 1)
                p.history[oldest] = nil
            end
        end
    end

    local payload = encodeJson({
        version = 2,
        active_profile = activeProfileKey,
        profiles = profilesData
    })

    local saveOk, err = SafeStorage.safeSave("daily_money", dailyFilePath, dailyBakPath, dailyBak1Path, payload, validateDailyMoney)
    if not saveOk then
        if SafeStorage.isTransientSaveError(err) then
            SafeStorage.setPendingSave("daily_money", true)
            Logger.warn("STORAGE", "Daily money save deferred/throttled: " .. tostring(err))
        else
            SafeStorage.setPendingSave("daily_money", false)
            Logger.error("STORAGE", "Daily money write error: " .. tostring(err))
        end
        return false, tostring(err)
    end
    SafeStorage.setPendingSave("daily_money", false)
    -- [FIX 2026-12-07 / FPS] Любое успешное сохранение (в т.ч. из switchProfile/terminate)
    -- снимает флаг "грязных" данных, чтобы periodicTick не писал файл повторно.
    DailySave.dirty = false
    DailySave.lastSaveAt = os.time()
    -- [FIX 2026-12-07 / FPS] Все накопленные дельты теперь лежат на диске
    -- (сохраняется весь profilesData из памяти), повторно применять их при reload нельзя.
    pendingDeltas = {}
    Logger.debug("STORAGE", "Daily money save completed successfully")
    return true
end

-- [GomezTools] Собирает заработок, который раньше записался мимо. gilbert_16nick_name это
-- [16]Nick_Name, то есть Vice City: вливаем в vice_city_nick_name. Профили с цифрами вместо
-- ника тоже отдаём хозяину, а пустые убираем.
function tidyMoneyProfiles()
    local today = os.date("%Y-%m-%d")
    local keys, moved = {}, 0
    for key in pairs(profilesData) do keys[#keys + 1] = key end
    for _, key in ipairs(keys) do
        local prof = profilesData[key]
        local srv, nick = key:match("^(.-)_%d+(%a[%w_]*)$")
        if srv then
            srv = "vice_city"
        else
            srv = key:match("^(.-)_%d+$")
            local owner = cleanPlayerNick(prof.nick)
            nick = owner and sanitizeKey(owner) or nil
            if srv and tostring(prof.nick):match("^%[%d+%]") then srv = "vice_city" end
        end
        local filled = (tonumber(prof.total) or 0) ~= 0
        for _, v in pairs(prof.history) do filled = filled or v ~= 0 end
        -- пока сервер не назвал себя, вместо имени были "server" и "arizona"
        if not srv and not filled and isProvisionalServerTag(key:match("^(%a+)_")) then srv = "?" end
        if srv and srv ~= "" and (nick or not filled) then
            if filled then
                local target = srv .. "_" .. nick
                local dst = profilesData[target]
                if not dst then
                    dst = { nick = cleanPlayerNick(prof.nick) or prof.nick, date = today, total = 0, history = {} }
                    profilesData[target] = dst
                end
                for d, v in pairs(prof.history) do
                    if d ~= today then dst.history[d] = (tonumber(dst.history[d]) or 0) + (tonumber(v) or 0) end
                end
                dst.total = (tonumber(dst.total) or 0) + (tonumber(prof.total) or 0)
                dst.history[today] = dst.total
            end
            profilesData[key] = nil
            moved = moved + 1
        end
    end
    for key, prof in pairs(profilesData) do
        prof.server = profileServerTitle(key, prof.server)
        prof.nick = cleanPlayerNick(prof.nick) or prof.nick
    end
    if moved > 0 then
        DailySave.dirty = true
        Logger.info("MONEY", "Money profiles tidied: " .. moved)
    end
end

-- [GomezTools] Смена суток. Сумма "на руках" остаётся прежней: раньше она сбрасывалась,
-- и первое изменение денег после полуночи пропадало из счётчика.
function rollDailyDate()
    local today = os.date("%Y-%m-%d")
    if not dailyState or dailyState.date == today then return false end
    Logger.info("MONEY", "Date rollover detected in daily stats")
    dailyState.history = dailyState.history or {}
    if dailyState.date then dailyState.history[dailyState.date] = dailyState.total or 0 end
    dailyState.date = today
    dailyState.total = tonumber(dailyState.history[today]) or 0
    DailySave.dirty = true
    if hudInjected then
        if arzBridge then
            arzBridge:sendStreaming("event.customhud.dailyMoney", dailyShown())
        else
            evalanon(("if (window.executeCustomEvent) window.executeCustomEvent('event.customhud.dailyMoney', %.0f);"):format(dailyShown()))
        end
    end
    return true
end

local isEmulatingCef = false
-- [CORO-TRACE] temporary diagnostics for "cannot resume non-suspended coroutine". Remove after investigation.
ArzHudCoroTrace = { enabled = false, active = false, count = 0, limit = 300 }
-- [THREAD-REF] strong refs to running lua_thread handles, so a GC cycle cannot collect a live thread
ArzHudThreadRefs = ArzHudThreadRefs or {}
function ArzHudCoroTrace.log(where)
    local t = ArzHudCoroTrace
    if not t.enabled then return end
    t.count = t.count + 1
    if t.count > t.limit then return end
    local co = coroutine.running()
    local st = co and coroutine.status(co) or "main"
    print(string.format("[ArizonaHUD] [CORO] #%d %s | co=%s status=%s emul=%s clock=%.3f",
        t.count, tostring(where), tostring(co), st, tostring(isEmulatingCef), os.clock()))
end
-- [GomezTools] Внутри обработчиков пакетов, сообщений сервера и окна слать пакеты в CEF нельзя:
-- вложенный вызов портит состояние LuaJIT и роняет игру (см. [FIX 2026-12-07] ниже, у ESC).
-- Там код страницы копится в очереди, а уходит из обычного потока в ближайшем кадре и в том же порядке.
-- depth ведёт hud\init.lua: больше нуля, пока выполняется такой обработчик.
ArzHudCefQueue = { depth = 0, list = {} }
function ArzHudCefQueue.flush()
    local q = ArzHudCefQueue
    if q.depth > 0 or #q.list == 0 then return end
    local list = q.list
    q.list = {}
    for _, item in ipairs(list) do q.send(item[1], item[2]) end
end
function evalcef(code, encoded)
    encoded = encoded or 0
    assert(type(code) == 'string' and #code <= 32767, 'CEF payload too large')
    local q = ArzHudCefQueue
    if q.depth > 0 then
        q.list[#q.list + 1] = { code, encoded }
        return
    end
    q.flush()
    q.send(code, encoded)
end
function ArzHudCefQueue.send(code, encoded)
    local bs = raknetNewBitStream()
    local ok, err = pcall(function()
        raknetBitStreamWriteInt8(bs, 17)
        raknetBitStreamWriteInt32(bs, 0)
        raknetBitStreamWriteInt16(bs, #code)
        raknetBitStreamWriteInt8(bs, encoded)
        raknetBitStreamWriteString(bs, code)
        isEmulatingCef = true
        if ArzHudCoroTrace.active then ArzHudCoroTrace.log("evalcef:before emul len=" .. #code) end
        raknetEmulPacketReceiveBitStream(220, bs)
        if ArzHudCoroTrace.active then ArzHudCoroTrace.log("evalcef:after emul") end
    end)
    isEmulatingCef = false
    if not ok and ArzHudCoroTrace.active then ArzHudCoroTrace.log("evalcef:pcall err=" .. tostring(err)) end
    raknetDeleteBitStream(bs)
    if not ok then error(err, 0) end
end

function evalanon(code)
    evalcef(("(() => {%s})()"):format(code))
end

-- Отправка события в CEF без двойного оборачивания массива [[...]]
function executeEventRaw(event, rawJsonStr)
    if not rawJsonStr or #rawJsonStr == 0 then return end
    evalcef(([[if (window.executeCustomEvent) window.executeCustomEvent('%s', %s);]]):format(event, rawJsonStr))
end

-- ============================================================================
-- ArizonaHUD 3.0 — Reliable Lua <-> CEF Bridge Callbacks & Initialization
-- ============================================================================
local function applyWidgetConfig()
    if not hudInjected or not arzBridge then return end
    arzBridge:sendCommand("setWidgetConfig", widgetConfig)
    Logger.info("CEF", "Initial widget config applied")
end

local function applyRadarConfig()
    if not hudInjected or not arzBridge then return end
    local radarPayload = {
        enabled = (widgetConfig.enabled and widgetConfig.radar.enabled),
        theme = widgetConfig.theme,
        frameStyle = widgetConfig.radar.frameStyle or widgetConfig.frameStyle,
        glow = widgetConfig.glow,
        frameAnim = (widgetConfig.frameAnim ~= false),
        offsetX = widgetConfig.radar.offsetX or 0,
        offsetY = widgetConfig.radar.offsetY or 0,
        scale = widgetConfig.radar.scale or 100,
        calibrating = isRadarCalibrating
    }
    arzBridge:sendCommand("setRadarConfig", radarPayload, function(ack)
        local status = type(ack) == "table" and ack.status or nil
        if not initialRadarConfigAcked and (status == "OK" or status == "DUPLICATE_OK") and injectionStartTime and injectionStartTime > 0 then
            initialRadarConfigAcked = true
            Logger.info("PERF", string.format("Radar configuration ACK OK (elapsed since injection_start: %dms)", getMonotonicMs() - injectionStartTime))
        end
    end)
    Logger.info("CEF", "Initial radar config applied")
end

-- [ONLINE 2026-12-14] Учёт онлайна (lib/ArzOnline.lua, перенос onl.lua). Создаётся в main().
local arzOnline = nil

local function setupBridgeCallbacks(b)
    if not b then return end

    b.onSessionReady = function()
        if arzOnline then arzOnline:markPush() end -- [ONLINE] переслать данные в новую сессию CEF
        if hudInj.scriptTerminated or not hudInjected or hudInj.state == INJ_STATE.DISCONNECTED then return end
        local isConfirmedReady = (b.state == "CONNECTED" and b.reverseChannelActive == true)
        if isConfirmedReady then
            if hudInj.activeSessionId and tostring(b.sessionId) ~= tostring(hudInj.activeSessionId) then
                Logger.warn("CEF", string.format("[HUD][INJECT] Ignored stale Bridge READY (session=%s, expected=%s, gen=%d)",
                    tostring(b.sessionId), tostring(hudInj.activeSessionId), hudInj.generation))
                return
            end
            if hudInj.state == INJ_STATE.WAITING_FOR_READY then
                local nowReady = getMonotonicMs()
                hudInj.state = INJ_STATE.READY
                hudInj.readyWaitDeadlineMs = nil
                hudInj.lastReadyGen = hudInj.generation
                hudInj.lastReadyInstallId = hudInj.installId
                hudInj.lastReadySessionId = b.sessionId
                hudInj.lastReadyAtMs = nowReady
                hudInj.autoRetryCount = 0
                hudInj.autoRetriesExhausted = false
                hudInj.lastFailureReason = nil
                hudInj.totalReady = hudInj.totalReady + 1
                hudInj.nextWatchdogAtMs = makeMonotonicDeadline(nowReady, CEF_WATCHDOG_INTERVAL_MS)
                widgetsTimedOut = false
                radarTimedOut = false
                menuTimedOut = false
                if computeIsFullSuccess and computeIsFullSuccess() then
                    hudInj.installStage = "READY"
                    hudInj.componentWaitDeadlineMs = nil
                elseif hudInj.hasComponentDegradation then
                    hudInj.installStage = "READY_DEGRADED"
                    if not hudInj.componentWaitDeadlineMs then
                        hudInj.componentWaitDeadlineMs = makeMonotonicDeadline(nowReady, COMPONENT_READY_TIMEOUT_MS)
                    end
                else
                    hudInj.installStage = "WAITING_COMPONENTS"
                    hudInj.componentWaitDeadlineMs = makeMonotonicDeadline(nowReady, COMPONENT_READY_TIMEOUT_MS)
                end
                if logInjectEvent then
                    local isFullNow = (computeIsFullSuccess and computeIsFullSuccess()) and true or false
                    logInjectEvent("CORE_READY", hudInj.activeReason, {
                        generation = hudInj.generation,
                        installId = hudInj.installId,
                        ready = isFullNow,
                        detail = hudInj.installStage
                    })
                end
                if hudInj.componentsTransferFinished and emitInstallCompletionOutcome then
                    emitInstallCompletionOutcome()
                end
            elseif hudInj.state ~= INJ_STATE.READY then
                Logger.warn("CEF", string.format("[HUD][INJECT] Ignored Bridge READY in state=%s (session=%s, gen=%d)",
                    tostring(hudInj.state), tostring(b.sessionId), hudInj.generation))
                return
            end
        elseif hudInj.state == INJ_STATE.FAILED then
            return
        end

        sessionReadyTime = os.clock()
        if injectionStartTime and injectionStartTime > 0 then
            Logger.info("PERF", string.format("Bridge READY received (elapsed since injection_start: %dms)", getMonotonicMs() - injectionStartTime))
        end

        b:sendCommand("setHudViewMode", hudViewMode)
        b:sendCommand("setHudSnowLevel", snowLevel)
        b:sendCommand("setStaminaHidden", staminaHidden and 1 or 0)
        b:sendCommand("setHudStyle", currentHudStyle)
        b:sendCommand("setSpeedoCompact", speedoCompactState)
        b:sendCommand("setNumberFormat", numberFormat)

        local isDegraded = (b.state == "DEGRADED_UNILATERAL")
        if widgetsReady or isDegraded then
            applyWidgetConfig()
        end
        if radarReady or isDegraded then
            applyRadarConfig()
        end
        if not isDegraded then
            if not widgetsReady and not radarReady then
                Logger.info("CEF", "Waiting for component readiness")
            elseif not widgetsReady or not radarReady then
                Logger.info("CEF", string.format("Waiting for component readiness (widgets=%s, radar=%s)", tostring(widgetsReady), tostring(radarReady)))
            end
        end

        if sampGetGamestate() == 3 and doesCharExist(PLAYER_PED) then
            local res, myId = sampGetPlayerIdByCharHandle(PLAYER_PED)
            local finalId = (res and myId and myId ~= -1) and myId or (serverCache.id or 0)
            b:sendCommand("setHudIdentity", { id = finalId, online = serverCache.online or 0 })
        end

        sendCurrentServerInfoToCef()

        if dailyState then
            b:sendStreaming("event.customhud.dailyMoney", dailyShown())
        end
        if lastMoneyRestore then pcall(lastMoneyRestore) end -- [GomezTools] скрипт перезапустился посреди игры
        local curMoney = (sessionBaseMoney ~= nil and sessionBaseMoney >= 0) and sessionBaseMoney or (tonumber(cachedEventsRaw["event.player.updateMoney"]) or 0)
        b:sendStreaming("event.player.updateMoney", curMoney)
    end

    b.onSessionReset = function(newSession)
        resetMenuSession(newSession)
    end

    b.onCustomEvent = function(eventName, data, envelopeSession)
        local activeSession = b and tostring(b.sessionId)
        if not activeSession or (envelopeSession and tostring(envelopeSession) ~= activeSession) then
            Logger.warn("CEF", string.format("Ignoring custom event %s with invalid/stale session: %s (active: %s)", tostring(eventName), tostring(envelopeSession), tostring(activeSession)))
            return
        end

        if eventName == "save_general_settings" then
            local gen = (type(data) == "table" and data.generation) or nil
            local reqId = (type(data) == "table" and data.requestId) or nil
            local hasValidGen = (gen ~= nil and type(gen) == "number" and gen == menuGeneration)
            local isIdempotentReplay = (reqId ~= nil and type(reqId) == "string" and processedRequestCache[reqId] ~= nil)

            -- FIX 2 (v2.8.1): Missing or incorrect generation MUST NOT alter configuration!
            -- Permissible ONLY for truly previously initiated, identified operations (idempotent replays in processedRequestCache).
            if not isIdempotentReplay and not hasValidGen then
                Logger.warn("CEF", string.format("save_general_settings rejected due to missing/mismatched generation (%s, current: %s)", tostring(gen), tostring(menuGeneration)))
                b:sendCommand("saveSettingsResult", {
                    requestId = reqId,
                    success = false,
                    error = "INVALID_GENERATION",
                    revision = getPersistedRevision(),
                    currentConfig = getGeneralSettingsConfig()
                })
                return
            end

            -- Valid generation matching active menu generation confirms menu
            if hasValidGen then
                if menuOpenPending then
                    isCefMenuOpen = true
                    menuOpenPending = false
                    menuOpenTimeoutMs = nil
                    Logger.info("CEF", "save_general_settings confirmed menu is open, cleared watchdog")
                end
            end

            local ok, err, rev = saveExternalWidgetConfig(data, activeSession)
            if ok then
                b:sendCommand("saveSettingsResult", {
                    requestId = data.requestId,
                    success = true,
                    revision = rev,
                    currentConfig = getGeneralSettingsConfig()
                })
            else
                b:sendCommand("saveSettingsResult", {
                    requestId = data.requestId,
                    success = false,
                    error = tostring(err),
                    revision = getPersistedRevision(),
                    currentConfig = getGeneralSettingsConfig()
                })
            end
        elseif eventName == "online_action" then
            -- [ONLINE] Только очередь: выполнение в потоке модуля (здесь мы внутри onSendPacket)
            if arzOnline then arzOnline:handleAction(data) end
        elseif eventName == "online_sync_result" then
            if arzOnline then arzOnline:handleSyncResult(data) end
        elseif eventName == "set_cef_mode" and type(data) == "table" and (data.key == "stats" or data.key == "online" or data.key == "place" or data.key == "cosmo" or data.key == "alive") then
            catchFromPage(data) -- [GomezTools] показатели браузера (cef\stats.js), данные учёта (cef\online.js), место (cef\place.js), спидометр (cef\cosmo.js), ошибки страницы (cef\alive.js)
        elseif eventName == "set_cef_mode" then
            -- [2026-12-21] Вкладка «CEF-Браузер» в /hudmenu. Мы внутри onSendPacket,
            -- поэтому только запоминаем; применение в processDeferredWindowActions().
            local key = (type(data) == "table") and data.key or nil
            local value = (type(data) == "table") and data.value or nil
            if not queueCefModeFromMenu(key, value) then
                Logger.warn("CEF", "Ignored set_cef_mode: " .. tostring(key) .. "=" .. tostring(value))
            end
        elseif eventName == "set_hud_style" then
            -- [FIX 2026-12-14] Карточки «Стиль HUD» в /hudmenu
            local n = (type(data) == "table") and tonumber(data.style) or nil
            if n == 1 or n == 2 or n == 3 then
                queueHudStyleFromMenu(n)
            else
                Logger.warn("CEF", "Ignored set_hud_style with invalid style: " .. tostring(n))
            end
        elseif eventName == "request_config_sync" then
            local ok, res = handleConfigSyncRequest(data, activeSession)
            b:sendCommand("configSyncResult", res)
        elseif eventName == "menu_opened" then
            -- FIX 4: Strict correlation with requestId, generation, and expected open state
            local reqId = (type(data) == "table" and data.requestId) or nil
            local gen = (type(data) == "table" and data.generation) or nil

            if not reqId or not gen or type(reqId) ~= "string" or type(gen) ~= "number" then
                Logger.warn("CEF", "Ignored menu_opened with missing/invalid metadata")
                return
            end

            if gen ~= menuGeneration then
                Logger.warn("CEF", string.format("Ignored menu_opened from mismatched generation: %s (current: %s)", tostring(gen), tostring(menuGeneration)))
                return
            end

            if reqId ~= currentMenuRequestId then
                Logger.warn("CEF", string.format("Ignored menu_opened with mismatched requestId: %s (expected: %s)", tostring(reqId), tostring(currentMenuRequestId)))
                return
            end

            if not menuOpenPending then
                Logger.warn("CEF", "Ignored late/redundant menu_opened: menu is not pending open")
                return
            end

            menuOpenPending = false
            menuOpenTimeoutMs = nil
            Logger.info("CEF", string.format("Settings Menu open confirmed by CEF (req: %s, gen: %s)", tostring(reqId), tostring(gen)))
        elseif eventName == "menu_open_failed" then
            -- FIX 4: Strict correlation with requestId, generation, and expected open state
            local reqId = (type(data) == "table" and data.requestId) or nil
            local gen = (type(data) == "table" and data.generation) or nil

            if not reqId or not gen or type(reqId) ~= "string" or type(gen) ~= "number" then
                Logger.warn("CEF", "Ignored menu_open_failed with missing/invalid metadata")
                return
            end

            if gen ~= menuGeneration then
                Logger.warn("CEF", string.format("Ignored menu_open_failed from mismatched generation: %s (current: %s)", tostring(gen), tostring(menuGeneration)))
                return
            end

            if reqId ~= currentMenuRequestId then
                Logger.warn("CEF", string.format("Ignored menu_open_failed with mismatched requestId: %s (expected: %s)", tostring(reqId), tostring(currentMenuRequestId)))
                return
            end

            if not menuOpenPending then
                Logger.warn("CEF", "Ignored late/redundant menu_open_failed: menu is not pending open")
                return
            end

            menuOpenPending = false
            menuOpenTimeoutMs = nil
            currentMenuRequestId = nil
            Logger.warn("CEF", "Settings Menu open failed: " .. tostring(data and data.reason))
            closeCefMenuUi("open_rejected", true)
            msg("{FF6666}Меню настроек не смогло открыться. Управление возвращено.")
        elseif eventName == "menu_close_rejected" then
            -- FIX 1: Strict correlation of menu_close_rejected
            local reqId = (type(data) == "table" and data.requestId) or nil
            local gen = (type(data) == "table" and data.generation) or nil

            if not reqId or not gen or type(reqId) ~= "string" or type(gen) ~= "number" then
                Logger.warn("CEF", "Ignored menu_close_rejected with missing/invalid metadata")
                return
            end

            if gen ~= menuGeneration then
                Logger.warn("CEF", string.format("Ignored menu_close_rejected from mismatched generation: %s (current: %s)", tostring(gen), tostring(menuGeneration)))
                return
            end

            -- Case 1: Emergency recovery during open_timeout watchdog
            if emergencyRecoveryState.expected and reqId == emergencyRecoveryState.requestId and gen == emergencyRecoveryState.generation then
                if not isMonotonicTimeoutReached(emergencyRecoveryState.validUntilMs) then
                    Logger.info("CEF", "Settings Menu emergency recovery: CEF save is in progress, reinstating menu and cursor")
                    local savedHadCursor = emergencyRecoveryState.hadCursorBefore or false
                    emergencyRecoveryState.expected = false
                    emergencyRecoveryState.requestId = nil
                    emergencyRecoveryState.generation = nil
                    emergencyRecoveryState.validUntilMs = 0
                    emergencyRecoveryState.hadCursorBefore = false
                    isCefMenuOpen = true
                    menuOpenPending = false
                    menuOpenTimeoutMs = nil
                    currentMenuRequestId = reqId
                    cefMenuHadCursorBefore = savedHadCursor
                    hudMenuOwnsCursor = true
                    if type(showCursor) == "function" then
                        showCursor(true, true)
                    end
                    if type(sampSetCursorMode) == "function" then
                        sampSetCursorMode(2)
                    end
                    evalanon([[
                        try {
                            const fn = window.__origExecuteEvent || window.executeEvent;
                            if (typeof fn === 'function') {
                                fn.call(window, 'cef.toggleServerCursor', '[true, true]');
                            }
                        } catch(e) {}
                        try {
                            if (window.cef && typeof window.cef.ToggleCursor === 'function') {
                                window.cef.ToggleCursor(0, true, true);
                            }
                        } catch(e) {}
                    ]])
                    msg("{FFCC00}Сохранение настроек в процессе. Меню остаётся активным.")
                    return
                else
                    emergencyRecoveryState.expected = false
                    emergencyRecoveryState.requestId = nil
                    emergencyRecoveryState.generation = nil
                    emergencyRecoveryState.validUntilMs = 0
                    emergencyRecoveryState.hadCursorBefore = false
                    Logger.warn("CEF", "Ignored expired emergency recovery for menu_close_rejected")
                    return
                end
            end

            -- Case 2: Close rejected while menu is already actively OPEN (e.g. user pressed ESC in game while saving)
            if isCefMenuOpen and reqId == currentMenuRequestId then
                Logger.info("CEF", "Settings Menu close deferred: saving in progress")
                hudMenuOwnsCursor = true
                if type(showCursor) == "function" then
                    showCursor(true, true)
                end
                if type(sampSetCursorMode) == "function" then
                    sampSetCursorMode(2)
                end
                msg("{FFCC00}Сохранение настроек в процессе. Меню остаётся активным.")
                return
            end

            -- Case 3: Menu is closed and recovery not expected -> strictly reject!
            Logger.warn("CEF", string.format("Ignored menu_close_rejected: menu is closed and recovery not expected (req: %s, gen: %s)", tostring(reqId), tostring(gen)))
        elseif eventName == "menu_closed" then
            -- FIX 2: Strict correlation of menu_closed
            local reqId = (type(data) == "table" and data.requestId) or nil
            local gen = (type(data) == "table" and data.generation) or nil

            if not reqId or not gen or type(reqId) ~= "string" or type(gen) ~= "number" then
                Logger.warn("CEF", "Ignored menu_closed with missing/invalid metadata")
                return
            end

            if gen ~= menuGeneration then
                Logger.warn("CEF", string.format("Ignored menu_closed from mismatched generation: %s (current: %s)", tostring(gen), tostring(menuGeneration)))
                return
            end

            if reqId ~= currentMenuRequestId then
                Logger.warn("CEF", string.format("Ignored menu_closed with mismatched requestId: %s (expected: %s)", tostring(reqId), tostring(currentMenuRequestId)))
                return
            end

            if not isCefMenuOpen and not menuOpenPending then
                Logger.warn("CEF", "Ignored menu_closed: menu is already closed")
                return
            end

            local cefPreserve = (type(data) == "table" and data.preserveCursor ~= nil) and data.preserveCursor or nil
            closeCefMenuUi("cef_close", false, cefPreserve)
            Logger.debug("CEF", "Settings Menu closed: " .. tostring(data and data.reason))
        elseif eventName == "component_ready" or eventName == "widgets_ready" or eventName == "radar_ready" then
            if hudInj.scriptTerminated
                or hudInj.state == INJ_STATE.DISCONNECTED
                or hudInj.state == INJ_STATE.INSTALLING
                or hudInj.state == INJ_STATE.RECOVERY_PENDING
                or hudInj.state == INJ_STATE.FAILED then
                Logger.warn("CEF", string.format("[HUD][INJECT] Ignored component_ready in state=%s (session=%s, gen=%d)",
                    tostring(hudInj.state), tostring(envelopeSession), hudInj.generation))
                return
            end
            if hudInj.activeSessionId ~= nil then
                if tostring(envelopeSession or "") ~= tostring(hudInj.activeSessionId) then
                    Logger.warn("CEF", string.format("[HUD][INJECT] Ignored stale component_ready (session=%s, expected=%s)",
                        tostring(envelopeSession), tostring(hudInj.activeSessionId)))
                    return
                end
                local dSess = (type(data) == "table" and data.sessionId ~= nil) and tostring(data.sessionId) or nil
                if dSess and dSess ~= tostring(hudInj.activeSessionId) then
                    Logger.warn("CEF", string.format("[HUD][INJECT] Ignored stale component_ready (data.sessionId=%s, expected=%s)",
                        dSess, tostring(hudInj.activeSessionId)))
                    return
                end
            elseif hudInj.generation > 0 then
                Logger.warn("CEF", string.format("[HUD][INJECT] Ignored stale component_ready without activeSessionId (gen=%d)", hudInj.generation))
                return
            end
            local dGen = (type(data) == "table" and data.generation ~= nil) and tonumber(data.generation) or nil
            local dInst = (type(data) == "table" and data.installId ~= nil) and tonumber(data.installId) or nil
            if dGen ~= nil and dGen ~= hudInj.generation then
                Logger.warn("CEF", string.format("[HUD][INJECT] Ignored stale component_ready (gen=%s, current=%d)", tostring(dGen), hudInj.generation))
                return
            end
            if dInst ~= nil and dInst ~= hudInj.installId then
                Logger.warn("CEF", string.format("[HUD][INJECT] Ignored stale component_ready (installId=%s, current=%d)", tostring(dInst), hudInj.installId))
                return
            end

            local comp = eventName == "widgets_ready" and "widgets" or (eventName == "radar_ready" and "radar" or ((type(data) == "table" and data.component) or tostring(data or "")))
            if comp ~= "widgets" and comp ~= "radar" and comp ~= "menu" then
                return
            end
            local failRec = hudInj.componentFailures[comp] or hudInj.componentFailures[comp .. ".js"]
            if failRec and failRec.code ~= "component_ready_timeout" then
                Logger.warn("CEF", string.format("[HUD][INJECT] Ignored component_ready for failed component=%s (code=%s)", comp, tostring(failRec.code)))
                return
            end

            local resolvedTimeout = (hudInj.componentFailures[comp] ~= nil and hudInj.componentFailures[comp].code == "component_ready_timeout")
            if resolvedTimeout then
                hudInj.componentFailures[comp] = nil
                hudInj.hasComponentDegradation = (next(hudInj.componentFailures) ~= nil)
                Logger.info("CEF", string.format("[HUD][INJECT] Late component_ready resolved timeout for component=%s (gen=%d, installId=%d)",
                    comp, hudInj.generation, hudInj.installId))
            end

            if comp == "widgets" then
                widgetsTimedOut = false
                if not widgetsReady then
                    widgetsReady = true
                    Logger.info("CEF", "Widgets component READY")
                    if injectionStartTime and injectionStartTime > 0 then
                        Logger.info("PERF", string.format("Widgets component READY (elapsed since injection_start: %dms)", getMonotonicMs() - injectionStartTime))
                    end
                    if hudInjected and b and b.state == "CONNECTED" then
                        applyWidgetConfig()
                    end
                end
            elseif comp == "radar" then
                radarTimedOut = false
                if not radarReady then
                    radarReady = true
                    Logger.info("CEF", "Radar component READY")
                    if injectionStartTime and injectionStartTime > 0 then
                        Logger.info("PERF", string.format("Radar component READY (elapsed since injection_start: %dms)", getMonotonicMs() - injectionStartTime))
                    end
                    if hudInjected and b and b.state == "CONNECTED" then
                        applyRadarConfig()
                    end
                end
            elseif comp == "menu" then
                menuTimedOut = false
                if not menuReady then
                    menuReady = true
                    Logger.info("CEF", "Settings Menu component READY")
                end
            end

            if hudInj.state == INJ_STATE.READY and hudInj.componentsTransferFinished and emitInstallCompletionOutcome then
                emitInstallCompletionOutcome()
                if resolvedTimeout and hudInj.readyAnnouncementSentForInstall == hudInj.installId then
                    if computeIsFullSuccess and computeIsFullSuccess() then
                        hudInj.installStage = "READY"
                    elseif hudInj.hasComponentDegradation then
                        hudInj.installStage = "READY_DEGRADED"
                    end
                end
            end
        elseif eventName == "hud_alive" then
            if hudInj.scriptTerminated or hudInj.state ~= INJ_STATE.READY then
                return
            end
            local gen = (type(data) == "table" and tonumber(data.gen)) or nil
            local instId = (type(data) == "table" and tonumber(data.installId)) or nil
            local sess = (type(data) == "table" and data.sessionId ~= nil and tostring(data.sessionId)) or nil
            local probeId = (type(data) == "table" and data.probeId ~= nil and tostring(data.probeId)) or nil

            if gen ~= hudInj.generation or instId ~= hudInj.installId
                or not hudInj.activeSessionId or sess ~= tostring(hudInj.activeSessionId)
                or (envelopeSession and tostring(envelopeSession) ~= tostring(hudInj.activeSessionId)) then
                Logger.debug("CEF", string.format("[HUD][INJECT] Ignored stale hud_alive (gen=%s, inst=%s, current=%d/%d)",
                    tostring(gen), tostring(instId), hudInj.generation, hudInj.installId))
                return
            end
            local ap = hudInj.activeProbe
            if not ap or not probeId or probeId ~= ap.probeId
                or ap.generation ~= hudInj.generation
                or ap.installId ~= hudInj.installId
                or tostring(ap.sessionId) ~= tostring(hudInj.activeSessionId) then
                Logger.warn("CEF", string.format("[HUD][INJECT] Ignored hud_alive with invalid/mismatched probeId=%s (expected=%s)",
                    tostring(probeId), tostring(ap and ap.probeId)))
                return
            end
            local nowAlive = getMonotonicMs()
            hudInj.activeProbe = nil
            hudInj.lastProbeConfirmedAtMs = nowAlive
            hudInj.totalProbesConfirmed = hudInj.totalProbesConfirmed + 1
            hudInj.nextWatchdogAtMs = makeMonotonicDeadline(nowAlive, CEF_WATCHDOG_INTERVAL_MS)
            Logger.debugRateLimited("CEF", "hud_alive_ok", 5, string.format(
                "[HUD][INJECT] CEF context liveness confirmed (probeId=%s, gen=%d, installId=%d)",
                tostring(probeId), hudInj.generation, hudInj.installId))
        elseif eventName == "hud_context_lost" then
            local gen = (type(data) == "table" and tonumber(data.gen)) or nil
            local instId = (type(data) == "table" and tonumber(data.installId)) or nil
            local sess = (type(data) == "table" and data.sessionId ~= nil and tostring(data.sessionId)) or nil
            local probeId = (type(data) == "table" and data.probeId ~= nil and tostring(data.probeId)) or nil

            if gen ~= nil and gen ~= hudInj.generation then
                Logger.warn("CEF", string.format("[HUD][INJECT] Ignored stale hud_context_lost (gen=%s, current=%s)", tostring(gen), tostring(hudInj.generation)))
                return
            end
            if instId ~= nil and instId ~= hudInj.installId then
                Logger.warn("CEF", string.format("[HUD][INJECT] Ignored stale hud_context_lost (installId=%s, current=%s)", tostring(instId), tostring(hudInj.installId)))
                return
            end
            if sess ~= nil and hudInj.activeSessionId and sess ~= tostring(hudInj.activeSessionId) then
                return
            end
            if probeId ~= nil then
                local ap = hudInj.activeProbe
                if not ap or probeId ~= ap.probeId then
                    Logger.warn("CEF", string.format("[HUD][INJECT] Ignored stale hud_context_lost (probeId=%s, expected=%s)",
                        tostring(probeId), tostring(ap and ap.probeId)))
                    return
                end
            end
            if hudInj.scriptTerminated or hudInj.state == INJ_STATE.DISCONNECTED then
                return
            end
            if hudInj.state == INJ_STATE.INSTALLING or hudInj.state == INJ_STATE.WAITING_FOR_READY or hudInj.state == INJ_STATE.RECOVERY_PENDING then
                return
            end
            hudInj.activeProbe = nil
            if handleCefContextLost then
                handleCefContextLost("cef_reset")
            end
        elseif eventName == "hud_eval_failed" then
            local tag = (type(data) == "table" and tostring(data.tag or "")) or ""
            local gen = (type(data) == "table" and tonumber(data.generation)) or nil
            local instId = (type(data) == "table" and tonumber(data.installId)) or nil
            local errText = (type(data) == "table" and tostring(data.error or "eval_error")) or "eval_error"
            if gen == nil or gen ~= hudInj.generation then
                Logger.warn("CEF", string.format("[HUD][INJECT] Ignored stale hud_eval_failed (tag=%s, gen=%s, current=%s)", tag, tostring(gen), tostring(hudInj.generation)))
                return
            end
            if instId == nil or instId ~= hudInj.installId then
                Logger.warn("CEF", string.format("[HUD][INJECT] Ignored stale hud_eval_failed (tag=%s, installId=%s, current=%s)", tag, tostring(instId), tostring(hudInj.installId)))
                return
            end
            if hudInj.activeSessionId and envelopeSession and tostring(envelopeSession) ~= tostring(hudInj.activeSessionId) then
                return
            end
            if tag == "" or tag == "hud.js" then
                if (hudInj.state ~= INJ_STATE.INSTALLING and hudInj.state ~= INJ_STATE.WAITING_FOR_READY)
                    or hudInj.handledFailureInstallId == hudInj.installId then
                    hudInj.totalDuplicateFailures = hudInj.totalDuplicateFailures + 1
                    local nowDup = getMonotonicMs()
                    local dupKey = "core:" .. tostring(instId)
                    if not hudInj.lastDupDiagMs[dupKey] or isMonotonicTimeoutReached(makeMonotonicDeadline(hudInj.lastDupDiagMs[dupKey], 5000), nowDup) then
                        hudInj.lastDupDiagMs[dupKey] = nowDup
                        Logger.warn("CEF", string.format("[HUD][INJECT] Ignored duplicate hud_eval_failed (tag=hud.js, gen=%d, installId=%d, state=%s)",
                            hudInj.generation, hudInj.installId, tostring(hudInj.state)))
                    end
                    return
                end
                if handleInjectionFailure then
                    handleInjectionFailure("js_eval_failed", errText:sub(1, 80), gen, instId, envelopeSession)
                end
            else
                if recordComponentFailure then
                    recordComponentFailure(tag, "js_eval_failed", errText:sub(1, 80), instId)
                end
            end
        end
    end
end

local okBridge, ArzBridgeMod = pcall(require, "ArzBridge")
if not okBridge or type(ArzBridgeMod) ~= "table" then
    local bPaths = {
        getWorkingDirectory() .. "\\lib\\ArzBridge.lua",
        getWorkingDirectory() .. "\\ArzBridge.lua",
        getWorkingDirectory() .. "\\cef\\ArzBridge.lua"
    }
    for _, p in ipairs(bPaths) do
        local f = io.open(p, "r")
        if f then
            f:close()
            local chunk = loadfile(p)
            if chunk then ArzBridgeMod = chunk() break end
        end
    end
end

if ArzBridgeMod and type(ArzBridgeMod.new) == "function" then
    arzBridge = ArzBridgeMod.new({
        encodeJson = encodeJson,
        decodeJson = decodeJson,
        getTimeMs = getMonotonicMs,
        downTransport = function(code)
            if hudInjected then
                evalanon(code)
                if code and code:find("event.player.updateMoney", 1, true) then
                    Logger.debugRateLimited("MONEY", "money_disp_dispatched", 1, "Money display update dispatched.")
                end
            end
        end,
        logger = function(category, level, msg)
            if level and msg then
                Logger.log(level, category, msg)
            else
                Logger.info("BRIDGE", tostring(category))
            end
        end
    })
    setupBridgeCallbacks(arzBridge)
    Logger.info("INIT", "ArzBridge instance created successfully")
end

function sendCurrentServerInfoToCef()
    if not hudInjected then return end
    refreshServerInfoFromSamp()
    local m = (serverCache.multiplier and serverCache.multiplier >= 2 and serverCache.multiplier <= 4) and serverCache.multiplier or 1
    local payload = encodeJson({{
        title = serverCache.title or "Gilbert",
        online = serverCache.online or 0,
        multiplier = m
    }})
    executeEventRaw("event.arizonahud.serverInfo", payload)
end

function formatDotNumber(val)
    local s = string.format("%.0f", math.abs(tonumber(val) or 0))
    local left, num, right = string.match(s, '^([^%d]*%d)(%d*)(.-)$')
    if not left then return s end
    return left .. (num:reverse():gsub('(%d%d%d)', '%1.'):reverse()) .. right
end

function formatSpaceNumber(val)
    local s = string.format("%.0f", math.abs(tonumber(val) or 0))
    local left, num, right = string.match(s, '^([^%d]*%d)(%d*)(.-)$')
    if not left then return s end
    return left .. (num:reverse():gsub('(%d%d%d)', '%1 '):reverse()) .. right
end

function formatMoneyShort(val)
    val = math.floor(tonumber(val) or 0)
    if val == 0 then return "{AAAAAA}0${FFFFFF}" end
    local sign = val > 0 and "+" or "-"
    local color = val > 0 and "{00FF00}" or "{FF3333}"
    local absVal = math.abs(val)
    local numStr = ""

    if numberFormat == 2 then
        -- Режим 2: Полные числа с точками (без ошибочных суффиксов кк)
        numStr = formatDotNumber(absVal) .. "$"
    else
        -- Режим 1: Стандартный сокращенный (700кк, 100к, 1.5ккк, 1.5кккк)
        if absVal >= 1000000000000 then
            local n = absVal / 1000000000000
            numStr = string.format("%.2f", n):gsub("%.00$", ""):gsub("(%d%.%d)0$", "%1") .. "кккк$"
        elseif absVal >= 1000000000 then
            local n = absVal / 1000000000
            numStr = string.format("%.2f", n):gsub("%.00$", ""):gsub("(%d%.%d)0$", "%1") .. "ккк$"
        elseif absVal >= 1000000 then
            local n = absVal / 1000000
            numStr = string.format("%.2f", n):gsub("%.00$", ""):gsub("(%d%.%d)0$", "%1") .. "кк$"
        elseif absVal >= 1000 then
            local n = absVal / 1000
            numStr = string.format("%.2f", n):gsub("%.00$", ""):gsub("(%d%.%d)0$", "%1") .. "к$"
        else
            numStr = tostring(absVal) .. "$"
        end
    end
    return color .. sign .. numStr .. "{FFFFFF}"
end

function showEarningsStatsCmd()
    local curKey = getProfileKey()
    if curKey ~= activeProfileKey then
        switchProfile(curKey)
    end

    local prof = profilesData[activeProfileKey] or dailyState or {}
    local profName = string.format("%s (%s)", profileServerTitle(activeProfileKey, serverCache.title), prof.nick or getPlayerNickRaw() or "Player")

    local noon = os.date("*t", getCurrentTimestamp())
    noon.hour, noon.min, noon.sec, noon.isdst = 12, 0, 0, nil -- [GomezTools] перевод часов не съест день
    local todayTime = os.time(noon)
    local days = {}
    local totalWeek = 0

    for i = 6, 0, -1 do
        local t = todayTime - i * 86400
        local dKey = os.date("%Y-%m-%d", t)
        local dLabel = os.date("%d.%m", t)
        local amount = 0
        if dKey == prof.date then
            amount = prof.total or 0
        elseif prof.history and prof.history[dKey] then
            amount = tonumber(prof.history[dKey]) or 0
        end
        totalWeek = totalWeek + amount
        table.insert(days, {
            key = dKey,
            label = dLabel,
            isToday = (i == 0),
            amount = amount
        })
    end

    msg(string.format("{FFD700}Статистика заработка: {00E5FF}%s", profName))

    local line1 = string.format("%s: %s | %s: %s | %s: %s",
        days[1].label, formatMoneyShort(days[1].amount),
        days[2].label, formatMoneyShort(days[2].amount),
        days[3].label, formatMoneyShort(days[3].amount))

    local line2 = string.format("%s: %s | %s: %s | %s: %s",
        days[4].label, formatMoneyShort(days[4].amount),
        days[5].label, formatMoneyShort(days[5].amount),
        days[6].label, formatMoneyShort(days[6].amount))

    local line3 = string.format("{FFD700}%s (Сегодня):{FFFFFF} %s | {00e5ff}Всего за неделю:{FFFFFF} %s",
        days[7].label, formatMoneyShort(days[7].amount), formatMoneyShort(totalWeek))

    hudSay(line1, true)
    hudSay(line2, true)
    hudSay(line3, true)

    local todayTotal = tonumber(prof.total) or 0
    local sign = todayTotal > 0 and "+" or (todayTotal < 0 and "-" or "")
    local sep = (numberFormat == 2) and "." or " "
    local formattedExact = sign .. (sep == "." and formatDotNumber(todayTotal) or formatSpaceNumber(todayTotal)) .. " $"
    msg(string.format("Сегодня точный оборот: {00FF00}%s{FFFFFF} (без округления)", formattedExact))
end

function processMoneyUpdate(newMoney)
    local num = tonumber(newMoney)
    if not num or num < 0 then return end

    local curKey = getProfileKey()
    if curKey ~= activeProfileKey then
        switchProfile(curKey)
    end

    rollDailyDate() -- [GomezTools]

    -- [GomezTools] Сменился ник или сервер: это другие деньги, считаем заново от первой суммы
    local shown = serverPlayerNick()
    if shown then
        local ip, port = sampGetCurrentServerAddress()
        local owner = shown .. "@" .. tostring(ip) .. ":" .. tostring(port)
        if DailySave.owner and DailySave.owner ~= owner then sessionBaseMoney = nil end
        DailySave.owner = owner
    end

    if sessionBaseMoney == nil then
        if num ~= nil and num >= 0 then
            sessionBaseMoney = num
            if activeProfileKey then profileBaseMoney[activeProfileKey] = num end
            Logger.info("MONEY", "Session money base initialized")
        end
    else
        local diff = num - sessionBaseMoney
        if diff ~= 0 then
            local dir = diff > 0 and "EARN" or "SPEND"
            local signStr = diff > 0 and "+" or ""
            Logger.debugRateLimited("MONEY", "balance_change", 1, string.format("Balance change detected (dir: %s, delta: %s%.0f)", dir, signStr, diff))
            local pKey = getProfileKey()
            local d = os.date("%Y-%m-%d")

            -- Все события заработка фиксируются за конкретным profileKey и датой до операции reload
            -- [FIX 2026-12-07 / FPS] Раньше дельта записывалась в pendingDeltas только когда файл
            -- не загружен/требует reload, потому что всё остальное сразу сохранялось на диск.
            -- С отложенным сохранением в памяти могут быть несохранённые изменения, и если в этот
            -- момент случится reload (файл занят антивирусом/другим клиентом), они бы затёрлись
            -- данными с диска. Поэтому теперь дельта копится ВСЕГДА, а очищается только после
            -- успешной записи на диск (в saveDailyMoney) или при применении в reload.
            pendingDeltas[pKey] = pendingDeltas[pKey] or {}
            pendingDeltas[pKey][d] = (pendingDeltas[pKey][d] or 0) + diff

            dailyState.total = (dailyState.total or 0) + diff

            if SafeStorage.needsReload("daily_money") then
                reloadAndReconcileDailyMoney()
            end

            sessionBaseMoney = num
            if activeProfileKey then profileBaseMoney[activeProfileKey] = num end
            -- [FIX 2026-12-07 / FPS] Было: saveDailyMoney() прямо здесь, в обработчике пакета
            -- (синхронная запись на диск на каждое изменение денег). Теперь только помечаем,
            -- а запись делает periodicTick() раз в DailySave.INTERVAL_SEC секунд.
            DailySave.dirty = true
        end
    end

    if hudInjected then
        if arzBridge then
            arzBridge:sendStreaming("event.customhud.dailyMoney", dailyShown())
            arzBridge:sendStreaming("event.player.updateMoney", num)
            Logger.debugRateLimited("MONEY", "money_disp_queued", 1, "Money display update queued.")
        else
            evalanon(("if (window.executeCustomEvent) window.executeCustomEvent('event.customhud.dailyMoney', %.0f);"):format(dailyShown()))
            evalanon(("if (window.executeCustomEvent) window.executeCustomEvent('event.player.updateMoney', %.0f);"):format(num))
            Logger.debugRateLimited("MONEY", "money_disp_dispatched", 1, "Money display update dispatched.")
        end
    end
end

function resetDailyMoneyCmd()
    local curKey = getProfileKey()
    if curKey ~= activeProfileKey then
        switchProfile(curKey)
    end

    dailyState.date = os.date("%Y-%m-%d")
    dailyState.total = 0
    dailyState.history = dailyState.history or {}
    dailyState.history[dailyState.date] = 0

    local cur = tonumber(cachedEventsRaw["event.player.updateMoney"]) or sessionBaseMoney
    if cur ~= nil and cur >= 0 then
        sessionBaseMoney = cur
        if activeProfileKey then profileBaseMoney[activeProfileKey] = cur end
    end
    saveDailyMoney()
    if hudInjected then
        if arzBridge then
            arzBridge:sendStreaming("event.customhud.dailyMoney", dailyShown())
        else
            evalanon(("if (window.executeCustomEvent) window.executeCustomEvent('event.customhud.dailyMoney', %.0f);"):format(dailyShown()))
        end
    end
    local profName = string.format("%s (%s)", profileServerTitle(activeProfileKey, serverCache.title), dailyState.nick or getPlayerNickRaw() or "Player")
    msg(string.format("Суточный счетчик дохода обнулен для {00E5FF}%s{FFFFFF} (total: 0$).", profName))
end

function isPlayerInArea(area)
    if not doesCharExist(PLAYER_PED) or isCharDead(PLAYER_PED) then
        return false
    end
    local ok, x, y, z = pcall(getCharCoordinates, PLAYER_PED)
    if not ok or not x or not y then
        return false
    end
    return x >= area[1] and x <= area[3] and y >= area[2] and y <= area[4]
end

-- [DIAG]/[AA] 2026-12-07 — флаг отладки сглаживания HUD (одна таблица: лимит 200 local в главном чанке).
-- В HUD всегда режим C (zoom 0.67 + уменьшение иконки оружия и лого в canvas).
-- DEBUG = false: /hudaa и /hudprobe не регистрируются.
-- DEBUG = true:  /hudaa переключает A -> B -> C, /hudprobe — тестовая мишень + параметры CEF.
-- GC_EACH_CHUNK (только при DEBUG): полная сборка мусора после каждого чанка в sendLongJS.
-- Тест на "лишнее освобождение": если какой-то нативный буфер освобождается дважды или
-- используется после освобождения, крэш должен воспроизводиться сразу, на каждой отправке.
-- Объявлено здесь, выше sendLongJS, чтобы таблица была видна как upvalue (не глобал).
local DIAG = {
    DEBUG = false,         -- [GomezTools] была включена тестовая сборка: рывки при загрузке HUD
    GC_EACH_CHUNK = true,
    -- [DIAG-TEARDOWN] перед передачей hud.js остановить старый HUD в CEF (dispose, DOM, глушение ARZHUD|-сообщений)
    TEARDOWN = false,
    -- [DIAG-TERM] onScriptTerminate без эмуляции пакета (без closeCefMenuUi), только флаги и диск
    TERM_SAFE = false,
    -- Переключатели gc/teardown/term хранятся в файле, чтобы /huddiag переживал reload_all
    -- без правки .lua. Нет файла = значения выше.
    FLAG_FILE = getWorkingDirectory() .. "\\cef\\arzhud_diag.txt",
    REENTRY_LOG_MAX = 20,  -- [DIAG-REENTRY] сколько строк о повторном входе писать за жизнь экземпляра
    reentryLogged = 0,
    reentryTotal = 0,
    echoRecv = 0           -- наш собственный эмулированный пакет 220/17, вернувшийся в onReceivePacket (ожидаемо)
}

function DIAG.loadFlags()
    local fh = io.open(DIAG.FLAG_FILE, "r")
    if not fh then return end
    for line in fh:lines() do
        local k, v = line:match("^%s*(%w+)%s*=%s*(%d)")
        if k == "gc" then DIAG.GC_EACH_CHUNK = (v == "1")
        elseif k == "teardown" then DIAG.TEARDOWN = (v == "1")
        elseif k == "term" then DIAG.TERM_SAFE = (v == "1") end
    end
    fh:close()
end

function DIAG.saveFlags()
    local fh = io.open(DIAG.FLAG_FILE, "w")
    if not fh then return false end
    fh:write(string.format("gc=%d\nteardown=%d\nterm=%d\n",
        DIAG.GC_EACH_CHUNK and 1 or 0, DIAG.TEARDOWN and 1 or 0, DIAG.TERM_SAFE and 1 or 0))
    fh:close()
    return true
end

function DIAG.status()
    return string.format("gc=%s teardown=%s term=%s reentry=%d (logged %d) echo=%d",
        tostring(DIAG.GC_EACH_CHUNK), tostring(DIAG.TEARDOWN), tostring(DIAG.TERM_SAFE),
        DIAG.reentryTotal, DIAG.reentryLogged, DIAG.echoRecv)
end

-- [DIAG-REENTRY] Вызов onSendPacket/onReceivePacket, пришедший, пока поток внедрения находится внутри
-- raknetEmulPacketReceiveBitStream (isEmulatingCef == true). Только чтение, смещение чтения восстанавливается.
function DIAG.noteReentry(dir, id, bs)
    local ptype, strlen, head = -1, -1, ""
    if bs then
        local okRead = pcall(function()
            local off = raknetBitStreamGetReadOffset(bs)
            raknetBitStreamResetReadPointer(bs)
            if raknetBitStreamGetNumberOfUnreadBits(bs) >= 16 then
                raknetBitStreamReadInt8(bs)
                ptype = raknetBitStreamReadInt8(bs)
                if dir == "send" and ptype == 18 and raknetBitStreamGetNumberOfUnreadBits(bs) >= 16 then
                    strlen = raknetBitStreamReadInt16(bs)
                    local n = math.min(strlen, 40, math.floor(raknetBitStreamGetNumberOfUnreadBits(bs) / 8))
                    if n > 0 then head = raknetBitStreamReadString(bs, n) end
                end
            end
            raknetBitStreamSetReadOffset(bs, off)
        end)
        if not okRead then ptype = -2 end
    end
    if dir == "recv" and id == 220 and ptype == 17 then
        DIAG.echoRecv = DIAG.echoRecv + 1  -- свой эмулированный чанк: ожидаемо, не логируем
        return
    end
    DIAG.reentryTotal = DIAG.reentryTotal + 1
    if DIAG.reentryLogged < DIAG.REENTRY_LOG_MAX then
        DIAG.reentryLogged = DIAG.reentryLogged + 1
        Logger.warn("DIAG", string.format("REENTRY #%d t=%dms dir=%s id=%d type=%d len=%d head=%q",
            DIAG.reentryTotal, getMonotonicMs(), dir, tonumber(id) or -1, ptype, strlen, head))
    end
end

-- [DIAG-TEARDOWN] JS: остановить старый экземпляр HUD до прихода нового hud.js.
-- __arizonaHudDispose — штатный dispose из начала hud.js: снимает его setInterval/setTimeout/rAF
-- (только свои, через обёртки), виджеты, радар, хуки cef/executeEvent. Чужие таймеры Arizona не трогаются.
-- Затем удаляются DOM-узлы HUD, а cef.SendMessage оборачивается так, что сообщения с префиксом
-- ARZHUD|/ARZDIAG| (только наш протокол) отбрасываются, пока не придёт последний чанк.
DIAG.TEARDOWN_JS = [[
try { if (window.__arizonaHudDispose) window.__arizonaHudDispose(); } catch (e) {}
window.__arizonaHudDispose = undefined;
['my-custom-hud', 'my-custom-speedo', 'hud-editor-overlay', 'arz-hud-probe'].forEach(function (id) {
    var n = document.getElementById(id); if (n) n.remove();
});
if (window.cef && typeof window.cef.SendMessage === 'function' && !window.__arzMuteOrig) {
    var orig = window.cef.SendMessage;
    window.__arzMuteOrig = orig;
    window.__arzMuteDropped = 0;
    window.cef.SendMessage = function (m) {
        if (typeof m === 'string' && (m.indexOf('ARZHUD|') === 0 || m.indexOf('ARZDIAG|') === 0)) {
            window.__arzMuteDropped++;
            return;
        }
        return orig.apply(window.cef, arguments);
    };
}
]]
-- Снимается в начале последнего чанка hud.js, до запуска нового HUD (он снимает снимок window.cef).
DIAG.UNMUTE_JS = "if(window.__arzMuteOrig){if(window.cef&&window.cef.SendMessage!==window.__arzMuteOrig)window.cef.SendMessage=window.__arzMuteOrig;window.__arzMuteOrig=null;}"

DIAG.loadFlags()

local CHUNK_TARGET_SIZE = 10240
local MAX_FINAL_PAYLOAD = 12288
local sendLongJsSeq = 0

local function makeTrailingEvalBlock(tag, generation, installId, expectedChunks, transferId)
    local tagLit = string.format("%q", tostring(tag or "JS")):gsub("\n", "\\n"):gsub("\r", "\\r")
    local expN = tonumber(expectedChunks) or 0
    local tidLit = string.format("%q", tostring(transferId or "")):gsub("\n", "\\n"):gsub("\r", "\\r")
    return string.format([[
(function () {
    try {
        if (%s === 'hud.js') { window.__arzHudLastEvalError = null; }
        if (%d > 0 && (window.__hud_bad || window.__hud_tid !== %s || window.__hud_seq !== %d || typeof window.__hud_buf !== 'string')) {
            throw new Error('chunk_missing_or_rejected:got=' + String(window.__hud_seq) + '/exp=%d');
        }
        (0, eval)(window.__hud_buf);
    } catch (e) {
        var errMsg = '';
        try { errMsg = String((e && e.message) ? e.message : e).slice(0, 120); } catch (_) { errMsg = 'eval_error'; }
        window.__arzHudLastEvalError = {
            tag: %s,
            generation: %d,
            installId: %d,
            error: errMsg
        };
        console.error('chunk eval failed:', e);
        try {
            if (window.__arzBridge && window.__arzBridge.currentSession && window.__arzBridge.sendUplink) {
                window.__arzBridge.sendUplink({
                    session: window.__arzBridge.currentSession,
                    type: 'EVENT',
                    name: 'hud_eval_failed',
                    data: window.__arzHudLastEvalError
                });
            }
        } catch (_) {}
    } finally {
        delete window.__hud_buf;
        delete window.__hud_seq;
        delete window.__hud_bad;
        delete window.__hud_tid;
    }
})();
]], tagLit, expN, tidLit, expN, expN, tagLit, tonumber(generation) or 0, tonumber(installId) or 0)
end

local trailing_eval_block = makeTrailingEvalBlock("JS", 0, 0, 0, "")

function sendLongJS(code, tag, opts)
    tag = tag or "JS"
    opts = opts or {}
    local isAbortedFn = opts.isAborted
    local evalGen = opts.generation or hudInj.generation or 0
    local evalInst = opts.installId or hudInj.installId or 0
    sendLongJsSeq = sendLongJsSeq + 1
    local transferId = string.format("%s:%d:%d:%d", tostring(tag), tonumber(evalGen) or 0, tonumber(evalInst) or 0, sendLongJsSeq)
    local tidLit = string.format("%q", transferId):gsub("\n", "\\n"):gsub("\r", "\\r")

    local total = #code
    local offset = 1
    local isFirst = true
    local chunkCount = 0
    local maxFinalSize = 0
    local totalSerTimeMs = 0
    local tSendStart = getMonotonicMs()

    while offset <= total do
        if isAbortedFn and isAbortedFn() then
            return false, "CANCELLED"
        end

        local nextChunkIdx = chunkCount + 1
        local step = CHUNK_TARGET_SIZE
        local chunk, js, finalCmd, isLast

        local tSer0 = getMonotonicMs()
        while true do
            local rawLast = math.min(offset + step - 1, total)
            local last = rawLast
            while last > offset and last < total do
                local nextByte = code:byte(last + 1)
                if nextByte < 128 or nextByte >= 192 then break end
                last = last - 1
            end

            local candidateChunk = code:sub(offset, last)
            local candidateIsLast = (last >= total)

            local candidateJs
            if isFirst then
                candidateJs = "window.__hud_buf=" .. encodeJson(candidateChunk) .. ";window.__hud_seq=1;window.__hud_bad=false;window.__hud_tid=" .. tidLit .. ";"
            else
                candidateJs = "if(window.__hud_tid===" .. tidLit .. "&&window.__hud_seq===" .. (nextChunkIdx - 1) .. "){window.__hud_buf+=" .. encodeJson(candidateChunk) .. ";window.__hud_seq=" .. nextChunkIdx .. ";}else{window.__hud_bad=true;}"
            end
            if candidateIsLast then
                candidateJs = candidateJs .. makeTrailingEvalBlock(tag, evalGen, evalInst, nextChunkIdx, transferId)
                if opts.unmuteOnLast then
                    candidateJs = DIAG.UNMUTE_JS .. candidateJs -- [DIAG-TEARDOWN]
                end
            end

            local candidateFinal = "(() => {" .. candidateJs .. "})()"

            if #candidateFinal <= MAX_FINAL_PAYLOAD or step <= 1024 then
                chunk = candidateChunk
                js = candidateJs
                finalCmd = candidateFinal
                isLast = candidateIsLast
                offset = last + 1
                break
            else
                step = math.floor(step * 0.75)
            end
        end
        totalSerTimeMs = totalSerTimeMs + (getMonotonicMs() - tSer0)

        chunkCount = chunkCount + 1
        local finalLen = #finalCmd
        if finalLen > maxFinalSize then maxFinalSize = finalLen end

        if ArzHudCoroTrace.active then ArzHudCoroTrace.log(string.format("sendLongJS(%s): chunk %d before evalcef (%d bytes, last=%s)", tostring(tag), chunkCount, finalLen, tostring(isLast))) end
        evalcef(finalCmd)
        if ArzHudCoroTrace.active then ArzHudCoroTrace.log(string.format("sendLongJS(%s): chunk %d after evalcef", tostring(tag), chunkCount)) end
        if DIAG.DEBUG and DIAG.GC_EACH_CHUNK then
            -- [DIAG-GCTEST] полная сборка сразу после возврата из raknetEmulPacketReceiveBitStream
            local kbBefore = collectgarbage("count")
            collectgarbage("collect")
            Logger.info("DIAG", string.format("GC after chunk %d/%s (%s): %.0f -> %.0f KB",
                chunkCount, isLast and "last" or "?", tostring(tag), kbBefore, collectgarbage("count")))
        end
        isFirst = false

        if not isLast then
            if ArzHudCoroTrace.active then ArzHudCoroTrace.log("sendLongJS: before wait(20)") end
            wait(20)
            if ArzHudCoroTrace.active then ArzHudCoroTrace.log("sendLongJS: after wait(20)") end
            if isAbortedFn and isAbortedFn() then
                return false, "CANCELLED"
            end
        end
    end

    local totalSendMs = getMonotonicMs() - tSendStart
    if maxFinalSize > MAX_FINAL_PAYLOAD then
        Logger.warn("CEF", string.format("[HUD][INJECT] sendLongJS (%s) chunk exceeded packet limit (%d > %d)",
            tostring(tag), maxFinalSize, MAX_FINAL_PAYLOAD))
    end
    Logger.info("PERF", string.format("sendLongJS (%s) completed: chunks=%d, maxPacket=%d bytes, serTime=%dms, totalSend=%dms",
        tag, chunkCount, maxFinalSize, totalSerTimeMs, totalSendMs))
    if DIAG.DEBUG then
        Logger.info("DIAG", "after " .. tostring(tag) .. ": " .. DIAG.status())
    end
    return true, "OK"
end

local currentSpeedoDriver = false

setHudInjectedState = function(v)
    hudInjected = (v == true)
end

logInjectEvent = function(phase, reason, extra)
    extra = extra or {}
    local gen = extra.generation or hudInj.generation or 0
    local instId = extra.installId or hudInj.installId or 0
    local st = extra.state or hudInj.state or "UNKNOWN"
    local rdy
    if extra.ready ~= nil then rdy = extra.ready else rdy = (hudInj.state == INJ_STATE.READY) end
    local att = extra.attempts or hudInj.autoRetryCount or 0
    local rsn = tostring(reason or hudInj.activeReason or "unknown")
    local detailKey = (phase == "SKIPPED" and "skipReason")
        or (phase == "CANCELLED" and "cancelReason")
        or (phase == "FAILED" and "failReason")
        or "detail"
    local detailVal = extra.detail and string.format(", %s=%s", detailKey, tostring(extra.detail)) or ""
    local msgLine = string.format(
        "[HUD][INJECT] %s reason=%s, generation=%d, installId=%d, state=%s, ready=%s, attempts=%d%s",
        tostring(phase), rsn, tonumber(gen) or 0, tonumber(instId) or 0, tostring(st), tostring(rdy), tonumber(att) or 0, detailVal
    )
    if phase == "FAILED" then
        Logger.error("CEF", msgLine)
    elseif phase == "CANCELLED" then
        Logger.warn("CEF", msgLine)
    else
        Logger.info("CEF", msgLine)
    end
end

makeMonotonicDeadline = function(nowMs, delayMs)
    return (nowMs + delayMs) % 4294967296
end

local function pruneAutoReloadTimestamps(nowMs)
    local kept = {}
    for _, ts in ipairs(hudInj.autoReloadTimestamps) do
        local age = (nowMs - ts) % 4294967296
        if age < INJECT_CHURN_WINDOW_MS then
            table.insert(kept, ts)
        end
    end
    hudInj.autoReloadTimestamps = kept
    return #kept
end

local function isComponentReadyFlag(comp)
    if comp == "widgets" then return widgetsReady == true end
    if comp == "radar" then return radarReady == true end
    if comp == "menu" then return menuReady == true end
    return false
end

local function hasComponentFailureFor(comp)
    if hudInj.componentFailures[comp] ~= nil then return true end
    if hudInj.componentFailures[comp .. ".js"] ~= nil then return true end
    return false
end

local function areAllRequiredComponentsReady()
    for _, comp in ipairs(REQUIRED_HUD_COMPONENTS) do
        if not isComponentReadyFlag(comp) then
            return false
        end
    end
    return true
end

local function areAllRequiredComponentsSettled()
    for _, comp in ipairs(REQUIRED_HUD_COMPONENTS) do
        if not isComponentReadyFlag(comp) and not hasComponentFailureFor(comp) then
            return false
        end
    end
    return true
end

computeIsFullSuccess = function()
    return hudInj.state == INJ_STATE.READY
        and hudInj.componentsTransferFinished == true
        and not hudInj.hasComponentDegradation
        and next(hudInj.componentFailures) == nil
        and areAllRequiredComponentsReady()
end

local function formatComponentFailuresList()
    local names = {}
    for k, _ in pairs(hudInj.componentFailures) do
        table.insert(names, tostring(k))
    end
    table.sort(names)
    return table.concat(names, ", ")
end

emitInstallCompletionOutcome = function()
    if hudInj.scriptTerminated or hudInj.state ~= INJ_STATE.READY then
        return false, "NOT_READY"
    end
    if not hudInj.componentsTransferFinished then
        return false, "TRANSFERS_PENDING"
    end

    local allReady = areAllRequiredComponentsReady()
    if not hudInj.hasComponentDegradation and not allReady then
        hudInj.installStage = "WAITING_COMPONENTS"
        return false, "COMPONENTS_PENDING"
    end
    if hudInj.hasComponentDegradation and not areAllRequiredComponentsSettled() and hudInj.componentWaitDeadlineMs ~= nil then
        hudInj.installStage = "READY_DEGRADED"
        return false, "COMPONENTS_SETTLING"
    end

    if hudInj.readyAnnouncementSentForInstall == hudInj.installId then
        if computeIsFullSuccess() then
            hudInj.installStage = "READY"
        elseif hudInj.hasComponentDegradation then
            hudInj.installStage = "READY_DEGRADED"
        end
        return false, "ALREADY_ANNOUNCED"
    end

    hudInj.componentWaitDeadlineMs = nil
    hudInj.readyAnnouncementSentForInstall = hudInj.installId
    if hudInj.hasComponentDegradation or not allReady then
        if not hudInj.hasComponentDegradation and not allReady then
            for _, comp in ipairs(REQUIRED_HUD_COMPONENTS) do
                if not isComponentReadyFlag(comp) and not hasComponentFailureFor(comp) then
                    recordComponentFailure(comp, "component_not_ready", comp .. "_not_confirmed_ready")
                end
            end
        end
        local failedList = formatComponentFailuresList()
        hudInj.installStage = "READY_DEGRADED"
        hudInj.degradedAnnouncementSentForInstall = hudInj.installId
        Logger.warn("CEF", string.format("[HUD][INJECT] READY_DEGRADED: core HUD ready, failed components=[%s] (gen=%d, installId=%d)",
            failedList, hudInj.generation, hudInj.installId))
        hudStarted(hudInj.activeReason, failedList) -- [GomezTools]
        return true, "READY_DEGRADED"
    else
        hudInj.installStage = "READY"
        if logInjectEvent then
            logInjectEvent("READY", hudInj.activeReason, {
                generation = hudInj.generation,
                installId = hudInj.installId,
                ready = true
            })
        end
        hudStarted(hudInj.activeReason) -- [GomezTools] что об этом сказать, решает hud\init.lua
        return true, "READY"
    end
end

recordComponentFailure = function(compName, failCode, detail, targetInstallId)
    if hudInj.scriptTerminated or hudInj.state == INJ_STATE.DISCONNECTED then return false end
    local instId = targetInstallId or hudInj.installId
    if instId ~= hudInj.installId then return false end
    local cname = tostring(compName or "component")
    local fcode = tostring(failCode or "error")
    local dedupKey = tostring(instId) .. ":" .. cname
    local prev = hudInj.componentFailures[cname]
    local isTimeoutUpgrade = (prev and prev.code == "component_ready_timeout" and fcode ~= "component_ready_timeout")
    if hudInj.handledComponentFailureKeys[dedupKey] and not isTimeoutUpgrade then
        return false
    end
    hudInj.handledComponentFailureKeys[dedupKey] = true
    hudInj.componentFailures[cname] = {
        code = fcode,
        detail = tostring(detail or ""),
        atMs = getMonotonicMs()
    }
    hudInj.hasComponentDegradation = true
    if cname == "widgets" or cname == "widgets.js" then widgetsReady = false end
    if cname == "radar" or cname == "radar.js" then radarReady = false end
    if cname == "menu" or cname == "menu.js" then menuReady = false end
    if hudInj.state == INJ_STATE.READY then
        hudInj.installStage = "READY_DEGRADED"
    end
    Logger.warn("CEF", string.format(
        "[HUD][INJECT] COMPONENT_FAILED component=%s, code=%s, generation=%d, installId=%d, state=%s, detail=%s",
        cname, fcode, hudInj.generation, hudInj.installId, tostring(hudInj.state), tostring(detail or "")
    ))
    if hudInj.state == INJ_STATE.READY and hudInj.componentsTransferFinished then
        if hudInj.readyAnnouncementSentForInstall ~= hudInj.installId then
            if areAllRequiredComponentsSettled() then
                emitInstallCompletionOutcome()
            end
        elseif fcode ~= "component_ready_timeout" and hudInj.degradedAnnouncementSentForInstall ~= hudInj.installId then
            hudInj.degradedAnnouncementSentForInstall = hudInj.installId
            hudInj.componentWaitDeadlineMs = nil
            Logger.warn("CEF", string.format(
                "[HUD][INJECT] Late component error transitioned HUD -> READY_DEGRADED (component=%s, code=%s, gen=%d, installId=%d)",
                cname, fcode, hudInj.generation, hudInj.installId
            ))
            msg(string.format("{FFD700}[ArizonaHUD]{FFFFFF} Ошибка компонента HUD: {FF6666}%s{FFFFFF} (%s).", cname, fcode))
        end
    end
    return true
end

cancelPendingInjection = function(cancelReason)
    local wasActive = (
        hudInj.state == INJ_STATE.INSTALLING or
        hudInj.state == INJ_STATE.WAITING_FOR_READY or
        hudInj.state == INJ_STATE.RECOVERY_PENDING or
        isInjecting
    )
    local prevGen = hudInj.generation
    local prevInstId = hudInj.installId
    local prevState = hudInj.state

    hudInj.generation = hudInj.generation + 1
    hudInj.installId = hudInj.installId + 1
    hudInj.activeSessionId = nil
    hudInj.readyWaitDeadlineMs = nil
    hudInj.componentWaitDeadlineMs = nil
    hudInj.nextWatchdogAtMs = nil
    hudInj.recoveryDeadlineMs = nil
    hudInj.recoveryReason = nil
    hudInj.recoverySource = nil
    hudInj.lastProbeSentMs = nil
    hudInj.activeProbe = nil
    hudInj.installStage = "CANCELLED"
    isInjecting = false
    setHudInjectedState(false)

    if wasActive then
        hudInj.lastCancelReason = tostring(cancelReason or "cancelled")
        hudInj.totalCancelled = hudInj.totalCancelled + 1
        logInjectEvent("CANCELLED", hudInj.activeReason, {
            generation = prevGen,
            installId = prevInstId,
            state = prevState,
            ready = false,
            detail = hudInj.lastCancelReason
        })
    end
end

transitionToDisconnected = function(reason)
    hudViewMode = 0
    cancelPendingInjection(reason or "disconnect")
    hudInj.state = INJ_STATE.DISCONNECTED
    hudInj.installStage = "DISCONNECTED"
    hudInj.autoRetryCount = 0
    hudInj.autoRetriesExhausted = false
    hudInj.autoCircuitOpen = false
    hudInj.autoReloadTimestamps = {}
    hudInj.lastAppVersionMs = nil
    hudInj.lastAppVersionKey = nil
    hudInj.lastFailureReason = nil
    hudInj.activeProbe = nil
    hudInj.componentWaitDeadlineMs = nil
    hudInj.nextWatchdogAtMs = nil
    hudInj.degradedAnnouncementSentForInstall = nil
    widgetsReady = false
    radarReady = false
    menuReady = false
    widgetsTimedOut = false
    radarTimedOut = false
    menuTimedOut = false
    if arzBridge then
        arzBridge.state = "DISCONNECTED"
        arzBridge.reverseChannelActive = false
        arzBridge.outbox = {}
        arzBridge.outboxCount = 0
    end
end

scheduleAutoRecovery = function(reason, source)
    if hudInj.scriptTerminated or hudInj.state == INJ_STATE.DISCONNECTED then
        return false, "DISCONNECTED"
    end
    if type(sampGetGamestate) == "function" and sampGetGamestate() ~= 3 then
        return false, "NOT_INGAME"
    end
    if hudInj.state == INJ_STATE.INSTALLING or hudInj.state == INJ_STATE.WAITING_FOR_READY or isInjecting then
        return false, "BUSY"
    end
    if hudInj.state == INJ_STATE.RECOVERY_PENDING then
        return false, "ALREADY_RECOVERY_PENDING"
    end
    if hudInj.autoCircuitOpen then
        hudInj.state = INJ_STATE.FAILED
        hudInj.installStage = "FAILED"
        setHudInjectedState(false)
        hudInj.lastSkipReason = "auto_churn_limit"
        hudInj.totalSkipped = hudInj.totalSkipped + 1
        logInjectEvent("SKIPPED", reason, { detail = "auto_churn_limit" })
        return false, "AUTO_CHURN_LIMIT"
    end
    if hudInj.autoRetryCount >= INJECT_MAX_AUTO_RETRIES then
        hudInj.autoRetriesExhausted = true
        hudInj.state = INJ_STATE.FAILED
        hudInj.installStage = "FAILED"
        setHudInjectedState(false)
        hudInj.lastFailureReason = "auto_retries_exhausted"
        logInjectEvent("FAILED", reason, { detail = "auto_retries_exhausted" })
        return false, "MAX_RETRIES_EXCEEDED"
    end

    local now = getMonotonicMs()
    local isEpisodeChurn = (reason == "cef_reset" or reason == "app_version" or reason == "cef_probe_timeout" or reason == "cef_watchdog_timeout")
    if isEpisodeChurn then
        if pruneAutoReloadTimestamps(now) >= INJECT_MAX_AUTO_RELOADS_IN_WINDOW then
            hudInj.autoCircuitOpen = true
            hudInj.state = INJ_STATE.FAILED
            hudInj.installStage = "FAILED"
            setHudInjectedState(false)
            hudInj.lastSkipReason = "auto_churn_limit"
            hudInj.totalSkipped = hudInj.totalSkipped + 1
            logInjectEvent("SKIPPED", reason, { detail = "auto_churn_limit" })
            return false, "AUTO_CHURN_LIMIT"
        end
        table.insert(hudInj.autoReloadTimestamps, now)
    end

    local nextAttempt = hudInj.autoRetryCount + 1
    hudInj.autoRetryCount = nextAttempt
    local delayMs = INJECT_BACKOFF_SCHEDULE_MS[nextAttempt] or INJECT_BACKOFF_SCHEDULE_MS[#INJECT_BACKOFF_SCHEDULE_MS]
    hudInj.state = INJ_STATE.RECOVERY_PENDING
    hudInj.recoveryReason = tostring(reason or "recovery")
    hudInj.recoverySource = tostring(source or "auto")
    hudInj.recoveryDeadlineMs = makeMonotonicDeadline(now, delayMs)
    logInjectEvent("REQUEST", hudInj.recoveryReason, {
        detail = string.format("recovery_backoff_%dms", delayMs)
    })
    return true, "RECOVERY_SCHEDULED"
end

handleInjectionFailure = function(failReason, detail, expectedGen, expectedInstallId, expectedSessionId)
    if hudInj.scriptTerminated or hudInj.state == INJ_STATE.DISCONNECTED then
        return false, "DISCONNECTED"
    end
    if hudInj.state ~= INJ_STATE.INSTALLING and hudInj.state ~= INJ_STATE.WAITING_FOR_READY then
        hudInj.totalDuplicateFailures = hudInj.totalDuplicateFailures + 1
        return false, "INVALID_STATE_OR_DUPLICATE"
    end
    if expectedGen ~= nil and expectedGen ~= hudInj.generation then
        return false, "STALE_GENERATION"
    end
    if expectedInstallId ~= nil and expectedInstallId ~= hudInj.installId then
        return false, "STALE_INSTALL_ID"
    end
    if expectedSessionId ~= nil and hudInj.activeSessionId and tostring(expectedSessionId) ~= tostring(hudInj.activeSessionId) then
        return false, "STALE_SESSION"
    end
    if hudInj.handledFailureInstallId == hudInj.installId then
        hudInj.totalDuplicateFailures = hudInj.totalDuplicateFailures + 1
        return false, "DUPLICATE_FAILURE"
    end

    hudInj.handledFailureInstallId = hudInj.installId
    isInjecting = false
    setHudInjectedState(false)
    hudInj.readyWaitDeadlineMs = nil
    hudInj.activeProbe = nil
    hudInj.state = INJ_STATE.FAILED
    hudInj.installStage = "FAILED"
    hudInj.lastFailureReason = tostring(failReason or "unknown")
    hudInj.totalFailures = hudInj.totalFailures + 1
    logInjectEvent("FAILED", hudInj.activeReason, { detail = hudInj.lastFailureReason })
    scheduleAutoRecovery("recovery_" .. tostring(hudInj.lastFailureReason), "auto_failure_recovery")
    return true, "FAILED_RECORDED"
end

handleCefContextLost = function(reason)
    if hudInj.scriptTerminated or hudInj.state == INJ_STATE.DISCONNECTED then
        return false, "DISCONNECTED"
    end
    if hudInj.state == INJ_STATE.INSTALLING or hudInj.state == INJ_STATE.WAITING_FOR_READY or hudInj.state == INJ_STATE.RECOVERY_PENDING or isInjecting then
        return false, "BUSY"
    end
    hudInj.activeProbe = nil
    hudInj.nextWatchdogAtMs = nil
    hudInj.componentWaitDeadlineMs = nil
    setHudInjectedState(false)
    widgetsReady = false
    radarReady = false
    menuReady = false
    widgetsTimedOut = false
    radarTimedOut = false
    menuTimedOut = false
    if isCefMenuOpen or menuOpenPending then
        closeCefMenuUi("cef_reset", true)
    end
    hudInj.generation = hudInj.generation + 1
    hudInj.activeSessionId = nil
    hudInj.readyWaitDeadlineMs = nil
    hudInj.installStage = "RECOVERY_PENDING"
    return scheduleAutoRecovery(reason or "cef_reset", "cef_context_lost")
end

probeCefContextAlive = function(triggerSource)
    if hudInj.scriptTerminated or hudInj.state ~= INJ_STATE.READY then return false, "NOT_READY" end
    if not arzBridge or not hudInj.activeSessionId then return false, "NO_SESSION" end
    if hudInj.activeProbe then
        return false, "PROBE_PENDING"
    end
    local now = getMonotonicMs()
    if hudInj.lastProbeSentMs and not isMonotonicTimeoutReached(makeMonotonicDeadline(hudInj.lastProbeSentMs, CEF_PROBE_COOLDOWN_MS), now) then
        return false, "PROBE_COOLDOWN"
    end

    local src = tostring(triggerSource or "unknown")
    hudInj.probeSeq = hudInj.probeSeq + 1
    local genNum = tonumber(hudInj.generation) or 0
    local instIdNum = tonumber(hudInj.installId) or 0
    local sessStr = tostring(hudInj.activeSessionId)
    local probeId = string.format("probe_g%di%d_%d", genNum, instIdNum, hudInj.probeSeq)
    local ackStats = (type(arzBridge.getStats) == "function") and arzBridge:getStats() or (arzBridge.stats or {})
    hudInj.lastProbeSentMs = now
    hudInj.lastProbeSource = src
    hudInj.nextWatchdogAtMs = makeMonotonicDeadline(now, CEF_WATCHDOG_INTERVAL_MS)
    hudInj.totalProbesSent = hudInj.totalProbesSent + 1
    if src == "watchdog" then
        hudInj.totalWatchdogProbes = hudInj.totalWatchdogProbes + 1
    end
    hudInj.activeProbe = {
        probeId = probeId,
        source = src,
        generation = genNum,
        installId = instIdNum,
        sessionId = sessStr,
        sentAtMs = now,
        deadlineMs = makeMonotonicDeadline(now, CEF_PROBE_TIMEOUT_MS),
        initialLastAckTime = ackStats.lastAckTime or 0,
        extendedForBridgeTraffic = false,
        timedOutHandled = false
    }

    local sessLit = string.format("%q", sessStr):gsub("\n", "\\n"):gsub("\r", "\\r")
    local probeIdLit = string.format("%q", probeId):gsub("\n", "\\n"):gsub("\r", "\\r")
    local probeJs = string.format(
        "if (window.__arzBridge && String(window.__arzBridge.currentSession) === %s && document.getElementById('my-custom-hud')) { " ..
        "window.__arzBridge.sendUplink({ session: %s, type: 'EVENT', name: 'hud_alive', data: { gen: %d, installId: %d, sessionId: %s, probeId: %s } }); " ..
        "} else if (typeof cef !== 'undefined' && typeof cef.SendMessage === 'function') { " ..
        "try { cef.SendMessage('ARZHUD|' + JSON.stringify({ session: %s, type: 'EVENT', name: 'hud_context_lost', data: { gen: %d, installId: %d, sessionId: %s, probeId: %s } }), 0); } catch(e) {} }",
        sessLit, sessLit, genNum, instIdNum, sessLit, probeIdLit,
        sessLit, genNum, instIdNum, sessLit, probeIdLit
    )
    pcall(evalanon, probeJs)
    return true, probeId
end

local function sanitizeVersionToken(raw)
    if type(raw) ~= "string" then return nil end
    local trimmed = raw:gsub("^%s+", ""):gsub("%s+$", "")
    if #trimmed == 0 then return nil end
    trimmed = trimmed:gsub("^['\"]", ""):gsub("['\"]$", "")
    if #trimmed == 0 or #trimmed > 48 then return nil end
    if trimmed:match("^[%w%._%-]+$") then
        return trimmed
    end
    return nil
end

parseSvelteAppVersionPacket = function(str)
    if type(str) ~= "string" or #str == 0 or #str > MAX_SVELTE_PACKET_INSPECT_LEN then
        return { matched = false, containsRef = false, format = "invalid_input", rejectReason = "invalid_or_oversized" }
    end

    local refPos = str:find(TARGET_SVELTE_VERSION_EVENT, 1, true)
    if not refPos then
        return { matched = false, containsRef = false, format = "none" }
    end

    local trimmed = str:gsub("^%z+", ""):gsub("%z+$", ""):gsub("^%s+", ""):gsub("%s+$", "")
    if #trimmed == 0 then
        return { matched = false, containsRef = true, format = "empty_trimmed", rejectReason = "empty" }
    end

    if trimmed == TARGET_SVELTE_VERSION_EVENT then
        return {
            matched = true,
            containsRef = true,
            format = "exact",
            version = nil,
            dedupKey = "exact"
        }
    end

    local firstChar = trimmed:sub(1, 1)
    if firstChar == "[" or firstChar == "{" then
        local okJson, decoded = pcall(decodeJson, trimmed)
        if okJson and type(decoded) == "table" then
            if firstChar == "[" then
                if decoded[1] == TARGET_SVELTE_VERSION_EVENT then
                    local vRaw = decoded[2]
                    local ver = nil
                    if type(vRaw) == "table" then
                        ver = sanitizeVersionToken(tostring(vRaw.version or vRaw.appVersion or vRaw.v or ""))
                    elseif vRaw ~= nil then
                        ver = sanitizeVersionToken(tostring(vRaw))
                    end
                    return {
                        matched = true,
                        containsRef = true,
                        format = "json_array",
                        version = ver,
                        dedupKey = "json_array:" .. tostring(ver or "none")
                    }
                end
                return {
                    matched = false,
                    containsRef = true,
                    format = "json_array_other",
                    rejectReason = "non_target_json_array_event"
                }
            else
                local evField = decoded.event or decoded.name or decoded.type or decoded.cmd
                if evField == TARGET_SVELTE_VERSION_EVENT then
                    local ver = sanitizeVersionToken(tostring(decoded.version or decoded.appVersion or decoded.v or ""))
                    return {
                        matched = true,
                        containsRef = true,
                        format = "json_object",
                        version = ver,
                        dedupKey = "json_object:" .. tostring(ver or "none")
                    }
                end
                return {
                    matched = false,
                    containsRef = true,
                    format = "json_object_other",
                    rejectReason = "non_target_json_object_event"
                }
            end
        end
        return {
            matched = false,
            containsRef = true,
            format = "malformed_json",
            rejectReason = "json_decode_failed"
        }
    end

    local targetLen = #TARGET_SVELTE_VERSION_EVENT
    if trimmed:sub(1, targetLen) == TARGET_SVELTE_VERSION_EVENT then
        local delim = trimmed:sub(targetLen + 1, targetLen + 1)
        if delim == "|" or delim == ":" or delim == "=" or delim == " " or delim == "\t" or delim == "(" or delim == ";" then
            local rest = trimmed:sub(targetLen + 2)
            if delim == "(" and rest:sub(-1) == ")" then
                rest = rest:sub(1, -2)
            end
            local restTrim = rest:gsub("^%s+", ""):gsub("%s+$", "")
            local restFirst = restTrim:sub(1, 1)
            local ver = sanitizeVersionToken(restTrim)
            if restFirst == "{" or restFirst == "[" then
                local okSub, subTbl = pcall(decodeJson, restTrim)
                if not okSub or type(subTbl) ~= "table" then
                    return {
                        matched = false,
                        containsRef = true,
                        format = "delimited_malformed_json",
                        rejectReason = "truncated_delimited_json"
                    }
                end
                ver = sanitizeVersionToken(tostring(subTbl.version or subTbl.appVersion or subTbl.v or ""))
            end
            return {
                matched = true,
                containsRef = true,
                format = "delimited_" .. delim,
                version = ver,
                dedupKey = "delim:" .. tostring(ver or "none")
            }
        end
        return {
            matched = false,
            containsRef = true,
            format = "prefix_identifier_mismatch",
            rejectReason = "no_valid_boundary_after_name"
        }
    end

    return {
        matched = false,
        containsRef = true,
        format = "embedded_substring",
        rejectReason = "not_top_level_event_name"
    }
end

handleOutgoingCefPacketString = function(str)
    local okParse, parsed = pcall(parseSvelteAppVersionPacket, str)
    if not okParse or type(parsed) ~= "table" then
        return false
    end
    if not parsed.matched then
        if parsed.containsRef then
            local now = getMonotonicMs()
            local diagKey = tostring(parsed.rejectReason or "unknown")
            local lastDiag = hudInj.lastPktDiagMs[diagKey]
            if not lastDiag or isMonotonicTimeoutReached(makeMonotonicDeadline(lastDiag, 15000), now) then
                hudInj.lastPktDiagMs[diagKey] = now
                Logger.warn("PKT", string.format(
                    "[HUD][PKT] Ignored non-target packet mentioning app version (format=%s, reject=%s, len=%d)",
                    tostring(parsed.format), diagKey, type(str) == "string" and #str or 0
                ))
            end
        end
        return false
    end

    if hudInj.scriptTerminated then
        hudInj.lastSkipReason = "script_terminated"
        hudInj.totalSkipped = hudInj.totalSkipped + 1
        return false
    end

    if hudInj.state == INJ_STATE.DISCONNECTED or (type(sampGetGamestate) == "function" and sampGetGamestate() ~= 3) then
        hudInj.lastSkipReason = (hudInj.state == INJ_STATE.DISCONNECTED) and "disconnected" or "not_ingame"
        hudInj.totalSkipped = hudInj.totalSkipped + 1
        logInjectEvent("SKIPPED", "app_version", { detail = hudInj.lastSkipReason })
        return false
    end

    if hudInj.state == INJ_STATE.INSTALLING or hudInj.state == INJ_STATE.WAITING_FOR_READY or hudInj.state == INJ_STATE.RECOVERY_PENDING or isInjecting then
        hudInj.lastSkipReason = "already_" .. tostring(hudInj.state):lower()
        hudInj.totalSkipped = hudInj.totalSkipped + 1
        logInjectEvent("SKIPPED", "app_version", { detail = hudInj.lastSkipReason })
        return false
    end

    local now = getMonotonicMs()
    if hudInj.state == INJ_STATE.READY then
        if hudInj.activeProbe then
            hudInj.lastSkipReason = "already_ready_probe_pending"
            hudInj.totalSkipped = hudInj.totalSkipped + 1
            logInjectEvent("SKIPPED", "app_version", { detail = hudInj.lastSkipReason })
            return false
        end
        local inCooldown = (hudInj.lastAppVersionMs ~= nil and not isMonotonicTimeoutReached(makeMonotonicDeadline(hudInj.lastAppVersionMs, APP_VERSION_COOLDOWN_MS), now))
        local sameDedup = (hudInj.lastAppVersionKey == parsed.dedupKey and hudInj.lastAppVersionMs ~= nil and not isMonotonicTimeoutReached(makeMonotonicDeadline(hudInj.lastAppVersionMs, APP_VERSION_DEDUP_MS), now))
        hudInj.lastSkipReason = (inCooldown or sameDedup) and "already_ready_dedup" or "already_ready"
        hudInj.totalSkipped = hudInj.totalSkipped + 1
        if not inCooldown and not sameDedup then
            hudInj.lastAppVersionMs = now
            hudInj.lastAppVersionKey = parsed.dedupKey
            probeCefContextAlive("app_version")
        end
        logInjectEvent("SKIPPED", "app_version", { detail = hudInj.lastSkipReason })
        return false
    end

    if hudInj.state == INJ_STATE.NOT_READY then
        hudInj.lastAppVersionMs = now
        hudInj.lastAppVersionKey = parsed.dedupKey
        return requestHudInjection("app_version", { force = false })
    end

    if hudInj.state == INJ_STATE.FAILED then
        if hudInj.autoRetriesExhausted or hudInj.autoCircuitOpen then
            hudInj.lastSkipReason = hudInj.autoCircuitOpen and "auto_churn_limit" or "auto_retries_exhausted"
            hudInj.totalSkipped = hudInj.totalSkipped + 1
            logInjectEvent("SKIPPED", "app_version", { detail = hudInj.lastSkipReason })
            return false
        end
        if hudInj.lastAppVersionMs ~= nil and not isMonotonicTimeoutReached(makeMonotonicDeadline(hudInj.lastAppVersionMs, APP_VERSION_COOLDOWN_MS), now) then
            hudInj.lastSkipReason = "failed_cooldown"
            hudInj.totalSkipped = hudInj.totalSkipped + 1
            logInjectEvent("SKIPPED", "app_version", { detail = "failed_cooldown" })
            return false
        end
        hudInj.lastAppVersionMs = now
        hudInj.lastAppVersionKey = parsed.dedupKey
        return scheduleAutoRecovery("app_version", "packet_220_18")
    end

    return false
end

requestHudInjection = function(reason, opts)
    opts = opts or {}
    local force = (opts.force == true)
    local isManual = (reason == "manual_rehud" or reason == "manual_hud" or reason == "devtools_rehud" or opts.manual == true)
    local rsnStr = tostring(reason or (force and "manual_rehud" or "startup"))

    if hudInj.scriptTerminated then
        hudInj.lastSkipReason = "script_terminated"
        hudInj.totalSkipped = hudInj.totalSkipped + 1
        logInjectEvent("SKIPPED", rsnStr, { detail = "script_terminated" })
        return false, "SCRIPT_TERMINATED"
    end

    if isInjecting or hudInj.state == INJ_STATE.INSTALLING then
        hudInj.lastSkipReason = "busy_installing"
        hudInj.totalSkipped = hudInj.totalSkipped + 1
        logInjectEvent("SKIPPED", rsnStr, { detail = "busy_installing" })
        return false, "BUSY"
    end

    if not isManual and hudInj.state == INJ_STATE.DISCONNECTED then
        hudInj.lastSkipReason = "disconnected"
        hudInj.totalSkipped = hudInj.totalSkipped + 1
        logInjectEvent("SKIPPED", rsnStr, { detail = "disconnected" })
        return false, "DISCONNECTED"
    end

    if not isManual and type(sampGetGamestate) == "function" and sampGetGamestate() ~= 3 then
        hudInj.lastSkipReason = "not_ingame"
        hudInj.totalSkipped = hudInj.totalSkipped + 1
        logInjectEvent("SKIPPED", rsnStr, { detail = "not_ingame" })
        return false, "NOT_INGAME"
    end

    if isManual then
        hudInj.autoRetriesExhausted = false
        hudInj.autoCircuitOpen = false
        hudInj.autoRetryCount = 0
        hudInj.autoReloadTimestamps = {}
        hudInj.lastAppVersionMs = nil
        hudInj.lastAppVersionKey = nil
        if hudInj.state == INJ_STATE.WAITING_FOR_READY or hudInj.state == INJ_STATE.RECOVERY_PENDING then
            cancelPendingInjection("superseded_by_" .. rsnStr)
        end
    else
        if hudInj.state == INJ_STATE.WAITING_FOR_READY then
            hudInj.lastSkipReason = "waiting_for_ready"
            hudInj.totalSkipped = hudInj.totalSkipped + 1
            logInjectEvent("SKIPPED", rsnStr, { detail = "waiting_for_ready" })
            return false, "WAITING_FOR_READY"
        end
        if hudInj.state == INJ_STATE.RECOVERY_PENDING and not opts.fromRecoveryScheduler then
            hudInj.lastSkipReason = "recovery_pending"
            hudInj.totalSkipped = hudInj.totalSkipped + 1
            logInjectEvent("SKIPPED", rsnStr, { detail = "recovery_pending" })
            return false, "RECOVERY_PENDING"
        end
        if hudInj.state == INJ_STATE.READY and not force then
            hudInj.lastSkipReason = "already_ready"
            hudInj.totalSkipped = hudInj.totalSkipped + 1
            logInjectEvent("SKIPPED", rsnStr, { detail = "already_ready" })
            return false, "ALREADY_READY"
        end
        if hudInj.autoCircuitOpen then
            hudInj.lastSkipReason = "auto_churn_limit"
            hudInj.totalSkipped = hudInj.totalSkipped + 1
            logInjectEvent("SKIPPED", rsnStr, { detail = "auto_churn_limit" })
            return false, "AUTO_CHURN_LIMIT"
        end
        if hudInj.autoRetriesExhausted and not opts.fromRecoveryScheduler then
            hudInj.lastSkipReason = "auto_retries_exhausted"
            hudInj.totalSkipped = hudInj.totalSkipped + 1
            logInjectEvent("SKIPPED", rsnStr, { detail = "auto_retries_exhausted" })
            return false, "MAX_RETRIES_EXCEEDED"
        end
        if not opts.fromRecoveryScheduler and rsnStr ~= "startup" and rsnStr ~= "reconnect" then
            local nowTs = getMonotonicMs()
            if pruneAutoReloadTimestamps(nowTs) >= INJECT_MAX_AUTO_RELOADS_IN_WINDOW then
                hudInj.autoCircuitOpen = true
                hudInj.state = INJ_STATE.FAILED
                hudInj.lastSkipReason = "auto_churn_limit"
                hudInj.totalSkipped = hudInj.totalSkipped + 1
                logInjectEvent("SKIPPED", rsnStr, { detail = "auto_churn_limit" })
                return false, "AUTO_CHURN_LIMIT"
            end
            table.insert(hudInj.autoReloadTimestamps, nowTs)
        end
    end

    if hudInjected and force then
        Logger.info("INIT", string.format("HUD reload requested (%s). Resetting session...", rsnStr))
    end

    hudInj.generation = hudInj.generation + 1
    hudInj.installId = hudInj.installId + 1
    local myGen = hudInj.generation
    local myInstallId = hudInj.installId
    local targetSessionId = string.format("%d_g%di%d", getMonotonicMs(), myGen, myInstallId)

    hudInj.state = INJ_STATE.INSTALLING
    hudInj.installStage = "INSTALLING"
    hudInj.activeSessionId = targetSessionId
    hudInj.activeReason = rsnStr
    hudInj.isManual = isManual
    hudInj.readyWaitDeadlineMs = nil
    hudInj.componentWaitDeadlineMs = nil
    hudInj.nextWatchdogAtMs = nil
    hudInj.recoveryDeadlineMs = nil
    hudInj.recoveryReason = nil
    hudInj.recoverySource = nil
    hudInj.activeProbe = nil
    hudInj.handledFailureInstallId = nil
    hudInj.handledComponentFailureKeys = {}
    hudInj.lastFailureReason = nil
    hudInj.lastTransferSizeKb = 0
    hudInj.componentsTransferFinished = false
    hudInj.componentFailures = {}
    hudInj.hasComponentDegradation = false
    hudInj.readyAnnouncementSentForInstall = nil
    hudInj.degradedAnnouncementSentForInstall = nil
    hudInj.totalStarts = hudInj.totalStarts + 1

    Logger.info("CEF", string.format("Initiating CEF injection (reason=%s, force=%s, gen=%d, installId=%d)", rsnStr, tostring(force), myGen, myInstallId))
    injectionStartTime = getMonotonicMs()
    Logger.info("PERF", string.format("CEF injection_start (force=%s)", tostring(force)))
    isRadarCalibrating = false
    setHudInjectedState(false)
    isInjecting = true
    if isCefMenuOpen or menuOpenPending then
        closeCefMenuUi(rsnStr, true)
    end
    widgetsReady = false
    radarReady = false
    menuReady = false
    widgetsTimedOut = false
    radarTimedOut = false
    menuTimedOut = false
    sessionReadyTime = 0
    initialRadarConfigAcked = false
    logInjectEvent("START", rsnStr, { generation = myGen, installId = myInstallId, ready = false })

    local function isPreSessionAborted()
        return hudInj.scriptTerminated
            or myInstallId ~= hudInj.installId
            or myGen ~= hudInj.generation
            or hudInj.state == INJ_STATE.DISCONNECTED
            or hudInj.state ~= INJ_STATE.INSTALLING
    end

    local function isPostTransferAborted()
        return hudInj.scriptTerminated
            or myInstallId ~= hudInj.installId
            or myGen ~= hudInj.generation
            or hudInj.state == INJ_STATE.DISCONNECTED
            or hudInj.state == INJ_STATE.FAILED
            or hudInj.state == INJ_STATE.RECOVERY_PENDING
    end

    local injThread -- [THREAD-REF]
    injThread = lua_thread.create(function()
        local threadResult = "UNKNOWN"
        local threadErrMsg = nil
        ArzHudCoroTrace.active = true
        ArzHudCoroTrace.log(string.format("inject thread start gen=%s inst=%s", tostring(myGen), tostring(myInstallId)))
        local ok, err = xpcall(function()
            ArzHudCoroTrace.log("inject: inside xpcall, before wait(500)")
            wait(500)
            ArzHudCoroTrace.log("inject: after wait(500)")
            if isPreSessionAborted() then
                threadResult = "CANCELLED"
                return
            end
            local path = HUD_FILES .. "\\cef\\hud.js" -- [GomezTools]
            local tRead0 = getMonotonicMs()
            local file = io.open(path, 'r')
            if not file then
                msg("Ошибка: Файл " .. path .. " не найден!")
                threadResult = "FAIL_MISSING"
                return
            end
            local code = file:read('*a')
            file:close()
            local readTimeMs = getMonotonicMs() - tRead0
            Logger.info("PERF", string.format("Read hud.js completed: %d bytes in %dms", #code, readTimeMs))
            if not code or #code == 0 then
                msg("Ошибка: Файл hud.js пуст!")
                threadResult = "FAIL_EMPTY"
                return
            end
            code = pageBefore() .. code -- [GomezTools] гладкие рамки (cef\vector.js) и размер HUD

            -- [DIAG-TEARDOWN] остановить старый HUD в CEF и дать ему 300 мс, затем чанки
            local diagTeardown = DIAG.DEBUG and DIAG.TEARDOWN
            if diagTeardown then
                Logger.info("DIAG", "teardown: sending, then wait(300)")
                evalanon(DIAG.TEARDOWN_JS)
                wait(300)
                if isPreSessionAborted() then
                    threadResult = "CANCELLED"
                    return
                end
            end
            ArzHudCoroTrace.log("inject: before sendLongJS(hud.js)")
            local sentOk, sentReason = sendLongJS(code, "hud.js", {
                generation = myGen,
                installId = myInstallId,
                isAborted = isPreSessionAborted,
                unmuteOnLast = diagTeardown
            })
            if diagTeardown then
                -- отчёт о заглушённых сообщениях старого HUD (через setTimeout — уже вне эмуляции пакета)
                evalanon("setTimeout(function(){if(typeof cef!=='undefined'&&cef.SendMessage)cef.SendMessage('ARZDIAG|teardown dropped='+(window.__arzMuteDropped||0),0);},0);")
            end
            ArzHudCoroTrace.log("inject: after sendLongJS(hud.js) ok=" .. tostring(sentOk) .. " reason=" .. tostring(sentReason))
            if not sentOk or isPreSessionAborted() then
                threadResult = "CANCELLED"
                return
            end

            setHudInjectedState(true)
            hudInj.state = INJ_STATE.WAITING_FOR_READY
            hudInj.installStage = "JS_TRANSFER_COMPLETED"
            hudInj.lastTransferSizeKb = math.floor(#code / 1024)
            hudInj.readyWaitDeadlineMs = makeMonotonicDeadline(getMonotonicMs(), INJECT_READY_TIMEOUT_MS)
            Logger.info("CEF", "[HUD][INJECT] JS_TRANSFER_COMPLETED (hud.js transmitted; awaiting READY confirmation)")
            Logger.info("PERF", string.format("CEF js_transfer_completed (Lua transmission done, elapsed since start: %dms)", getMonotonicMs() - injectionStartTime))
            logInjectEvent("JS_TRANSFER_COMPLETED", rsnStr, { generation = myGen, installId = myInstallId, ready = false })

            if arzBridge then
                arzBridge:beginSession(targetSessionId)
                resetMenuSession(arzBridge.sessionId)
            end

            if isPostTransferAborted() then
                threadResult = "CANCELLED"
                return
            end

            wait(100)
            if isPostTransferAborted() then
                threadResult = "CANCELLED"
                return
            end

            -- 0. Ensure custom HUD is visible (native HUD is suppressed cleanly via CSS)
            evalcef("if (window.executeCustomEvent) window.executeCustomEvent('event.customhud.showHud', true);")

            evalanon(("if (window.executeCustomEvent) window.executeCustomEvent('event.customhud.speedoVisible', %s);"):format(currentSpeedoDriver and "true" or "false"))

            -- 1. Отправляем актуальные данные о сервере и множителе
            sendCurrentServerInfoToCef()

            -- 2. Повторно воспроизводим все пакеты, которые пришли от сервера до загрузки hud.js
            for evName, rawData in pairs(cachedEventsRaw) do
                if isPostTransferAborted() then
                    threadResult = "CANCELLED"
                    return
                end
                executeEventRaw(evName, rawData)
            end

            if isPostTransferAborted() then
                threadResult = "CANCELLED"
                return
            end

            -- 3. Синхронизируем параметры игрока, если он уже в игре
            if sampGetGamestate() == 3 and doesCharExist(PLAYER_PED) then
                local res, myId = sampGetPlayerIdByCharHandle(PLAYER_PED)
                local finalId = (res and myId and myId ~= -1) and myId or (serverCache.id or 0)
                local myHp = math.floor(getCharHealth(PLAYER_PED) or 100)
                local myArmour = math.floor(getCharArmour(PLAYER_PED) or 0)
                local rawCachedMoney = cachedEventsRaw["event.player.updateMoney"]
                local cachedMoney = tonumber(rawCachedMoney)
                local curMoney = (sessionBaseMoney ~= nil and sessionBaseMoney >= 0) and sessionBaseMoney or (cachedMoney or 0)
                if sessionBaseMoney == nil and rawCachedMoney ~= nil and cachedMoney ~= nil and cachedMoney >= 0 then
                    sessionBaseMoney = cachedMoney
                    if activeProfileKey then profileBaseMoney[activeProfileKey] = cachedMoney end
                end
                local myWeapon = getCurrentCharWeapon(PLAYER_PED) or 0
                local myClip = getAmmoInCharWeapon(PLAYER_PED, myWeapon) or 0

                evalanon(([=[
                    if (window.setHudViewMode) window.setHudViewMode(%d);
                    if (window.setHudSnowLevel) window.setHudSnowLevel(%d);
                    if (window.setStaminaHidden) window.setStaminaHidden(%d);
                    if (window.setHudStyle) window.setHudStyle(%d);
                    if (window.setSpeedoCompact) window.setSpeedoCompact(%s);
                    if (window.setNumberFormat) window.setNumberFormat(%d);
                    if (window.cef) {
                        if (window.cef.onLocalPedId) window.cef.onLocalPedId(%d);
                        if (window.cef.onPedHitpoints) window.cef.onPedHitpoints(0, %d);
                        if (window.cef.onPedArmor) window.cef.onPedArmor(0, %d);
                        if (window.cef.onPedWeaponId) window.cef.onPedWeaponId(0, %d);
                        if (window.cef.onPedWeaponAmmoClip) window.cef.onPedWeaponAmmoClip(0, %d);
                    }
                    if (window.executeCustomEvent) {
                        window.executeCustomEvent('event.player.updateMoney', %s);
                        window.executeCustomEvent('event.customhud.dailyMoney', %.0f);
                    }
                ]=]):format(hudViewMode, snowLevel, staminaHidden and 1 or 0, tonumber(currentHudStyle) or 1, speedoCompactState and 'true' or 'false', tonumber(numberFormat) or 1, tonumber(finalId) or 0, tonumber(myHp) or 100, tonumber(myArmour) or 0, tonumber(myWeapon) or 0, tonumber(myClip) or 0, string.format("%.0f", curMoney or 0), dailyShown()))
            else
                local curMoney = (sessionBaseMoney ~= nil and sessionBaseMoney >= 0) and sessionBaseMoney or (tonumber(cachedEventsRaw["event.player.updateMoney"]) or 0)
                evalanon(([=[
                    if (window.setHudViewMode) window.setHudViewMode(%d);
                    if (window.setHudSnowLevel) window.setHudSnowLevel(%d);
                    if (window.setStaminaHidden) window.setStaminaHidden(%d);
                    if (window.setHudStyle) window.setHudStyle(%d);
                    if (window.setSpeedoCompact) window.setSpeedoCompact(%s);
                    if (window.setNumberFormat) window.setNumberFormat(%d);
                    if (window.executeCustomEvent) {
                        window.executeCustomEvent('event.player.updateMoney', %s);
                        window.executeCustomEvent('event.customhud.dailyMoney', %.0f);
                    }
                ]=]):format(hudViewMode, snowLevel, staminaHidden and 1 or 0, tonumber(currentHudStyle) or 1, speedoCompactState and 'true' or 'false', tonumber(numberFormat) or 1, string.format("%.0f", curMoney or 0), dailyShown()))
            end
            evalanon(ArzHudEco.js()) -- [PERF 2026-12-18]
            evalanon(ArzHudLite.js()) -- [PERF 2026-12-21]

            local compOpts = {
                generation = myGen,
                installId = myInstallId,
                isAborted = isPostTransferAborted
            }
            -- [GomezTools] сторож страницы: чтобы окна Аризоны не зависали на экране. Необязательный, поэтому молча
            if not isPostTransferAborted() then
                injectOptionalComponentFile("alive.js", nil, "alive", { generation = myGen, installId = myInstallId, isAborted = isPostTransferAborted, skipRecordFailure = true })
            end
            injectCustomWidgets(compOpts)
            injectCustomRadar(compOpts)
            -- [GomezTools] menu.js больше не загружаем. Если меню осталось от прошлой версии, убираем его
            evalanon("try { if (window.__arizonaMenuDispose) window.__arizonaMenuDispose(); } catch (e) {}")
            -- [ONLINE] Баннер онлайна. Необязательный компонент: его отсутствие не ломает
            -- готовность HUD (skipRecordFailure) и не участвует в component_ready.
            if not isPostTransferAborted() then
                injectOptionalComponentFile("online.js", nil, "online", {
                    generation = myGen,
                    installId = myInstallId,
                    isAborted = isPostTransferAborted,
                    skipRecordFailure = true
                })
                if arzOnline then arzOnline:markPush() end
            end
            if not isPostTransferAborted() then
                hudInj.componentsTransferFinished = true
                if hudInj.state == INJ_STATE.READY then
                    if not computeIsFullSuccess() then
                        hudInj.componentWaitDeadlineMs = makeMonotonicDeadline(getMonotonicMs(), COMPONENT_READY_TIMEOUT_MS)
                    end
                    emitInstallCompletionOutcome()
                end
            end
            threadResult = "OK"
        end, debug.traceback)
        ArzHudCoroTrace.log("inject: xpcall returned ok=" .. tostring(ok) .. " result=" .. tostring(threadResult) .. " err=" .. tostring(err))
        ArzHudCoroTrace.active = false

        if myInstallId == hudInj.installId and myGen == hudInj.generation then
            isInjecting = false
        end

        if not ok then
            threadErrMsg = tostring(err)
            Logger.error("CEF", "CEF injection failed: " .. threadErrMsg)
            if myInstallId == hudInj.installId and myGen == hudInj.generation then
                handleInjectionFailure("js_transfer_failed", threadErrMsg:sub(1, 80), myGen, myInstallId, targetSessionId)
            end
        elseif threadResult == "FAIL_MISSING" then
            if myInstallId == hudInj.installId and myGen == hudInj.generation then
                handleInjectionFailure("hud_file_missing", "hud.js missing", myGen, myInstallId, targetSessionId)
            end
        elseif threadResult == "FAIL_EMPTY" then
            if myInstallId == hudInj.installId and myGen == hudInj.generation then
                handleInjectionFailure("hud_file_empty", "hud.js empty", myGen, myInstallId, targetSessionId)
            end
        end
        if injThread then ArzHudThreadRefs[injThread] = nil end -- [THREAD-REF]
    end)
    ArzHudThreadRefs[injThread] = true -- [THREAD-REF]

    return true, "STARTED"
end

function injectCustomHud(force, reason, opts)
    opts = opts or {}
    if opts.force == nil then
        opts.force = (force == true)
    end
    local resolvedReason = reason
    if not resolvedReason then
        resolvedReason = (force == true) and "manual_rehud" or "startup"
    end
    return requestHudInjection(resolvedReason, opts)
end

tickHudInjectionLifecycle = function()
    if hudInj.scriptTerminated then return end
    local now = getMonotonicMs()
    local curGamestate = (type(sampGetGamestate) == "function") and sampGetGamestate() or 3

    if curGamestate ~= 3 then
        hudInj.sawGamestateDrop = true
        if hudInj.state ~= INJ_STATE.DISCONNECTED then
            transitionToDisconnected("gamestate_" .. tostring(curGamestate))
        end
        return
    end

    if hudInj.state == INJ_STATE.DISCONNECTED then
        if hudInj.sawGamestateDrop and (not doesCharExist or doesCharExist(PLAYER_PED)) then
            hudInj.sawGamestateDrop = false
            hudInj.state = INJ_STATE.NOT_READY
            requestHudInjection("reconnect", { force = false })
        end
        return
    end

    if hudInj.state == INJ_STATE.READY then
        if hudInj.componentsTransferFinished and not computeIsFullSuccess() and hudInj.readyAnnouncementSentForInstall ~= hudInj.installId then
            if hudInj.componentWaitDeadlineMs == nil and not areAllRequiredComponentsSettled() then
                hudInj.componentWaitDeadlineMs = makeMonotonicDeadline(now, COMPONENT_READY_TIMEOUT_MS)
            end
            if hudInj.componentWaitDeadlineMs ~= nil and isMonotonicTimeoutReached(hudInj.componentWaitDeadlineMs, now) then
                hudInj.componentWaitDeadlineMs = nil
                for _, comp in ipairs(REQUIRED_HUD_COMPONENTS) do
                    if not isComponentReadyFlag(comp) and not hasComponentFailureFor(comp) then
                        if comp == "widgets" then widgetsTimedOut = true end
                        if comp == "radar" then radarTimedOut = true end
                        if comp == "menu" then menuTimedOut = true end
                        Logger.warn("CEF", string.format("Component unavailable or readiness timeout: %s not ready after %dms", comp, COMPONENT_READY_TIMEOUT_MS))
                        recordComponentFailure(comp, "component_ready_timeout", comp .. "_not_ready_" .. tostring(COMPONENT_READY_TIMEOUT_MS) .. "ms")
                    end
                end
                emitInstallCompletionOutcome()
            elseif areAllRequiredComponentsSettled() then
                emitInstallCompletionOutcome()
            end
        end

        if hudInj.activeProbe then
            local ap = hudInj.activeProbe
            if ap.generation ~= hudInj.generation or ap.installId ~= hudInj.installId or tostring(ap.sessionId) ~= tostring(hudInj.activeSessionId) then
                hudInj.activeProbe = nil
            elseif isMonotonicTimeoutReached(ap.deadlineMs, now) then
                local stats = arzBridge and ((type(arzBridge.getStats) == "function") and arzBridge:getStats() or arzBridge.stats) or nil
                local ackTs = stats and (stats.lastAckTime or 0) or 0
                local hasRecentAck = (ackTs ~= 0 and ackTs ~= ap.initialLastAckTime and isMonotonicTimeoutReached(ap.sentAtMs, ackTs))
                if hasRecentAck and not ap.extendedForBridgeTraffic then
                    ap.extendedForBridgeTraffic = true
                    ap.deadlineMs = makeMonotonicDeadline(now, CEF_PROBE_OVERLOAD_EXTENSION_MS)
                    Logger.debug("CEF", string.format("[HUD][INJECT] Extended CEF probe deadline due to recent bridge ACK activity (probeId=%s)", tostring(ap.probeId)))
                elseif not ap.timedOutHandled then
                    ap.timedOutHandled = true
                    local expiredProbeId = ap.probeId
                    local expiredSource = ap.source or "unknown"
                    hudInj.activeProbe = nil
                    hudInj.totalProbesTimedOut = hudInj.totalProbesTimedOut + 1
                    Logger.warn("CEF", string.format(
                        "[HUD][INJECT] CEF silent probe timeout (source=%s, probeId=%s, gen=%d, installId=%d, timeoutMs=%d)",
                        tostring(expiredSource), tostring(expiredProbeId), hudInj.generation, hudInj.installId, CEF_PROBE_TIMEOUT_MS
                    ))
                    handleCefContextLost(expiredSource == "watchdog" and "cef_watchdog_timeout" or "cef_probe_timeout")
                    return
                end
            end
        elseif hudInj.nextWatchdogAtMs ~= nil and isMonotonicTimeoutReached(hudInj.nextWatchdogAtMs, now) then
            local pOk, pRes = probeCefContextAlive("watchdog")
            if not pOk and pRes == "PROBE_COOLDOWN" then
                hudInj.nextWatchdogAtMs = makeMonotonicDeadline(now, CEF_PROBE_COOLDOWN_MS)
            elseif not pOk and pRes ~= "PROBE_PENDING" then
                hudInj.nextWatchdogAtMs = makeMonotonicDeadline(now, CEF_WATCHDOG_INTERVAL_MS)
            end
        end
    end

    if hudInj.state == INJ_STATE.WAITING_FOR_READY and hudInj.readyWaitDeadlineMs ~= nil then
        if isMonotonicTimeoutReached(hudInj.readyWaitDeadlineMs, now) then
            handleInjectionFailure("ready_timeout", "no_ready_within_" .. tostring(INJECT_READY_TIMEOUT_MS) .. "ms", hudInj.generation, hudInj.installId, hudInj.activeSessionId)
            return
        end
    end

    if hudInj.state == INJ_STATE.RECOVERY_PENDING and hudInj.recoveryDeadlineMs ~= nil then
        if isMonotonicTimeoutReached(hudInj.recoveryDeadlineMs, now) then
            local recReason = hudInj.recoveryReason or "recovery"
            hudInj.recoveryDeadlineMs = nil
            hudInj.recoveryReason = nil
            hudInj.recoverySource = nil
            requestHudInjection(recReason, { force = true, fromRecoveryScheduler = true })
        end
    end
end

local function updateSpeedoDriver(isDriver)
    if currentSpeedoDriver ~= isDriver then
        currentSpeedoDriver = isDriver
        if hudInjected then
            evalanon(("if (window.executeCustomEvent) window.executeCustomEvent('event.customhud.speedoVisible', %s);"):format(isDriver and "true" or "false"))
        end
    end
end

-- [GomezTools] Вместо меню на странице открывается вкладка общего меню (hud\init.lua).
function cmdHudMenu(arg)
    openCommonMenu((type(arg) == "string" and arg:lower():find("online", 1, true)) and "online" or "hud")
    return true
end

function cmdDevToolsToggle(arg)
    if isCefMenuOpen then
        msg("{FF3333}Ошибка:{FFFFFF} Закройте меню настроек HUD (/gomez hudmenu) перед открытием DevTools.")
        return
    end
    if devToolsInstance then
        devToolsInstance:toggle(arg)
    end
end

function cmdHudWidgets(arg)
    arg = tostring(arg or ""):gsub("^%s+", ""):gsub("%s+$", "")
    local cmd, val = arg:match("^(%S+)%s*(.*)$")
    cmd = cmd and cmd:lower() or ""
    val = val and val:lower() or ""

    if cmd == "on" or cmd == "1" then
        widgetConfig.enabled = true
        widgetModifiedFields.enabled = true
        notifyWidgetFieldModified("enabled", true)
        saveWidgetConfig()
        syncWidgetConfigToCef()
        msg("{00FF00}Кастомизация виджетов включена.{FFFFFF} Тема: {00E5FF}" .. widgetConfig.theme .. "{FFFFFF}, рамка: {00E5FF}" .. widgetConfig.frameStyle .. "{FFFFFF}.")
    elseif cmd == "off" or cmd == "0" then
        widgetConfig.enabled = false
        widgetModifiedFields.enabled = true
        notifyWidgetFieldModified("enabled", false)
        isRadarCalibrating = false
        saveWidgetConfig()
        syncWidgetConfigToCef()
        msg("{FF3333}Кастомизация виджетов выключена{FFFFFF} (стандартное оформление).")
    elseif cmd == "theme" then
        if val == "amethyst" or val == "blood" or val == "ice" or val == "gold" or val == "toxic" or val == "neon" then
            widgetConfig.theme = val
            widgetModifiedFields.theme = true
            notifyWidgetFieldModified("theme", val)
            saveWidgetConfig()
            syncWidgetConfigToCef()
            msg("Тема виджетов изменена на: {00E5FF}" .. val .. "{FFFFFF}.")
        else
            msg("Доступные темы: {00E5FF}amethyst, blood, ice, gold, toxic, neon{FFFFFF}.")
        end
    elseif cmd == "frame" then
        if arzNormalizeFrameStyle(val, false) then
            val = arzNormalizeFrameStyle(val, false)
            widgetConfig.frameStyle = val
            widgetModifiedFields.frameStyle = true
            notifyWidgetFieldModified("frameStyle", val)
            saveWidgetConfig()
            syncWidgetConfigToCef()
            msg("Стиль рамок изменен на: {00E5FF}" .. val .. "{FFFFFF}.")
        else
            msg("Доступные стили рамок: {00E5FF}alt, winter, tactical, none{FFFFFF}.")
        end
    elseif cmd == "damage" then
        widgetConfig.damage.enabled = not widgetConfig.damage.enabled
        widgetModifiedFields.damage = true
        notifyWidgetFieldModified("damage.enabled", widgetConfig.damage.enabled)
        saveWidgetConfig()
        syncWidgetConfigToCef()
        msg("Оформление урона (Damage Informer): " .. (widgetConfig.damage.enabled and "{00FF00}включено" or "{FF3333}выключено") .. "{FFFFFF}.")
    elseif cmd == "payday" then
        widgetConfig.payday.enabled = not widgetConfig.payday.enabled
        widgetModifiedFields.payday = true
        notifyWidgetFieldModified("payday.enabled", widgetConfig.payday.enabled)
        saveWidgetConfig()
        syncWidgetConfigToCef()
        msg("Оформление PayDay: " .. (widgetConfig.payday.enabled and "{00FF00}включено" or "{FF3333}выключено") .. "{FFFFFF}.")
    elseif cmd == "time" then
        widgetConfig.time.enabled = not widgetConfig.time.enabled
        widgetModifiedFields.time = true
        notifyWidgetFieldModified("time.enabled", widgetConfig.time.enabled)
        saveWidgetConfig()
        syncWidgetConfigToCef()
        msg("Оформление времени (/time): " .. (widgetConfig.time.enabled and "{00FF00}включено" or "{FF3333}выключено") .. "{FFFFFF}.")
    elseif cmd == "radar" then
        local subcmd, subval = val:match("^(%S+)%s*(.*)$")
        subcmd = subcmd and subcmd:lower() or ""
        subval = subval and subval:lower() or ""
        subval = subval:gsub("^%s+", ""):gsub("%s+$", "")

        if subcmd == "on" or subcmd == "1" then
            widgetConfig.radar.enabled = true
            widgetModifiedFields.radar_enabled = true
            notifyWidgetFieldModified("radar.enabled", true)
            saveWidgetConfig()
            syncWidgetConfigToCef()
            msg("{00FF00}Оформление радара включено.{FFFFFF} Сдвиг: {00E5FF}" .. widgetConfig.radar.offsetX .. ", " .. widgetConfig.radar.offsetY .. "{FFFFFF}, масштаб: {00E5FF}" .. widgetConfig.radar.scale .. "%{FFFFFF}, рамка: {00E5FF}" .. widgetConfig.radar.frameStyle .. "{FFFFFF}.")
        elseif subcmd == "off" or subcmd == "0" then
            widgetConfig.radar.enabled = false
            widgetModifiedFields.radar_enabled = true
            notifyWidgetFieldModified("radar.enabled", false)
            isRadarCalibrating = false
            saveWidgetConfig()
            syncWidgetConfigToCef()
            msg("{FF3333}Оформление радара выключено{FFFFFF}.")
        elseif subcmd == "cal" then
            if subval == "on" or subval == "1" then
                isRadarCalibrating = true
                syncWidgetConfigToCef()
                msg("{00E5FF}[Калибровка радара ВКЛЮЧЕНА]{FFFFFF} Временный режим настройки. Показывается калибровочная рамка.")
                msg("Настройте сдвиг: {00E5FF}/gomez hudwidgets radar move X Y{FFFFFF} | Масштаб: {00E5FF}/gomez hudwidgets radar scale <40-200>{FFFFFF}.")
            elseif subval == "off" or subval == "0" then
                isRadarCalibrating = false
                syncWidgetConfigToCef()
                msg("{00E5FF}[Калибровка радара ВЫКЛЮЧЕНА]{FFFFFF}.")
            else
                msg("Использование: {00E5FF}/gomez hudwidgets radar cal on{FFFFFF} или {00E5FF}/gomez hudwidgets radar cal off{FFFFFF}.")
            end
        elseif subcmd == "frame" then
            if arzNormalizeFrameStyle(subval, true) then
                subval = arzNormalizeFrameStyle(subval, true)
                widgetConfig.radar.frameStyle = subval
                widgetModifiedFields.radar_frameStyle = true
                notifyWidgetFieldModified("radar.frameStyle", subval)
                saveWidgetConfig()
                syncWidgetConfigToCef()
                msg("Стиль рамки радара изменен на: {00E5FF}" .. subval .. "{FFFFFF}.")
            else
                msg("{FF3333}Ошибка:{FFFFFF} недопустимый стиль рамки радара. Доступные: {00E5FF}alt, winter, tactical, none{FFFFFF}.")
            end
        elseif subcmd == "move" then
            local dx, dy = subval:match("^(%-?%d+)%s+(%-?%d+)$")
            if dx and dy then
                dx = tonumber(dx) or 0
                dy = tonumber(dy) or 0
                widgetConfig.radar.offsetX = math.max(-300, math.min(300, widgetConfig.radar.offsetX + dx))
                widgetConfig.radar.offsetY = math.max(-300, math.min(300, widgetConfig.radar.offsetY + dy))
                widgetModifiedFields.radar_offsetX = true
                widgetModifiedFields.radar_offsetY = true
                notifyWidgetFieldModified("radar.offsetX", widgetConfig.radar.offsetX)
                notifyWidgetFieldModified("radar.offsetY", widgetConfig.radar.offsetY)
                saveWidgetConfig()
                syncWidgetConfigToCef()
                msg("Смещение рамки радара: X={00E5FF}" .. widgetConfig.radar.offsetX .. "{FFFFFF}, Y={00E5FF}" .. widgetConfig.radar.offsetY .. "{FFFFFF}.")
            else
                msg("Использование: {00E5FF}/gomez hudwidgets radar move <X> <Y>{FFFFFF} (например: {00E5FF}/gomez hudwidgets radar move 5 -10{FFFFFF}).")
            end
        elseif subcmd == "scale" then
            local s = subval:match("^%d+$") and tonumber(subval) or nil
            if s and s >= 40 and s <= 200 then
                widgetConfig.radar.scale = s
                widgetModifiedFields.radar_scale = true
                notifyWidgetFieldModified("radar.scale", s)
                saveWidgetConfig()
                syncWidgetConfigToCef()
                msg("Масштаб рамки радара установлен: {00E5FF}" .. s .. "%{FFFFFF}.")
            else
                msg("{FF3333}Ошибка:{FFFFFF} масштаб должен быть целым числом от 40 до 200 (например: {00E5FF}/gomez hudwidgets radar scale 105{FFFFFF}).")
            end
        elseif subcmd == "reset" then
            widgetConfig.radar.enabled = false
            widgetConfig.radar.frameStyle = "follow"
            widgetConfig.radar.offsetX = 0
            widgetConfig.radar.offsetY = 0
            widgetConfig.radar.scale = 100
            widgetModifiedFields.radar_enabled = true
            widgetModifiedFields.radar_frameStyle = true
            widgetModifiedFields.radar_offsetX = true
            widgetModifiedFields.radar_offsetY = true
            widgetModifiedFields.radar_scale = true
            for _, field in ipairs({"enabled", "frameStyle", "offsetX", "offsetY", "scale"}) do
                notifyWidgetFieldModified("radar." .. field, widgetConfig.radar[field])
            end
            isRadarCalibrating = false
            saveWidgetConfig()
            syncWidgetConfigToCef()
            msg("Настройки радара {FFD700}сброшены к исходным{FFFFFF} (кастомизация выключена, сдвиг 0, 0, масштаб 100%, рамка bracket).")
        else
            local rStatus = widgetConfig.radar.enabled and "{00FF00}ВКЛЮЧЕНО" or "{FF3333}ВЫКЛЮЧЕНО"
            local calStatus = isRadarCalibrating and " | Калибровка: {00FF00}АКТИВНА" or ""
            msg("Радар: " .. rStatus .. "{FFFFFF}" .. calStatus .. "{FFFFFF} | Рамка: {00E5FF}" .. widgetConfig.radar.frameStyle .. "{FFFFFF}")
            msg("Смещение: X={00E5FF}" .. widgetConfig.radar.offsetX .. "{FFFFFF}, Y={00E5FF}" .. widgetConfig.radar.offsetY .. "{FFFFFF} | Масштаб: {00E5FF}" .. widgetConfig.radar.scale .. "%{FFFFFF}")
            msg("Команды радара: {00E5FF}/gomez hudwidgets radar on/off{FFFFFF} | {00E5FF}/gomez hudwidgets radar frame <style>{FFFFFF}")
            msg("Калибровка: {00E5FF}/gomez hudwidgets radar cal on/off{FFFFFF} | {00E5FF}/gomez hudwidgets radar move X Y{FFFFFF} | {00E5FF}/gomez hudwidgets radar scale <40-200>{FFFFFF}")
            msg("Сброс: {00E5FF}/gomez hudwidgets radar reset{FFFFFF}")
        end
    elseif cmd == "reset" then
        widgetConfig.enabled = false
        widgetConfig.theme = "amethyst"
        widgetConfig.frameStyle = "tactical"
        widgetConfig.frameAnim = true
        widgetConfig.glow = 60
        widgetConfig.damage.enabled = true
        widgetConfig.payday.enabled = true
        widgetConfig.time.enabled = true
        widgetConfig.radar.enabled = false
        widgetConfig.radar.frameStyle = "follow"
        widgetConfig.radar.offsetX = 0
        widgetConfig.radar.offsetY = 0
        widgetConfig.radar.scale = 100
        widgetModifiedFields.all = true
        for _, field in ipairs({"enabled", "theme", "frameStyle", "frameAnim", "glow"}) do
            notifyWidgetFieldModified(field, widgetConfig[field])
        end
        for _, field in ipairs({"damage", "payday", "time"}) do
            notifyWidgetFieldModified(field .. ".enabled", widgetConfig[field].enabled)
        end
        for _, field in ipairs({"enabled", "frameStyle", "offsetX", "offsetY", "scale"}) do
            notifyWidgetFieldModified("radar." .. field, widgetConfig.radar[field])
        end
        isRadarCalibrating = false
        saveWidgetConfig()
        syncWidgetConfigToCef()
        msg("Настройки виджетов {FFD700}сброшены к исходным{FFFFFF} (кастомизация выключена).")
    else
        local status = widgetConfig.enabled and "{00FF00}ВКЛЮЧЕНА{FFFFFF}" or "{FF3333}ВЫКЛЮЧЕНА{FFFFFF}"
        msg("Статус кастомизации виджетов: " .. status)
        msg("Текущая тема: {00E5FF}" .. widgetConfig.theme .. "{FFFFFF} | Рамка: {00E5FF}" .. widgetConfig.frameStyle .. "{FFFFFF}")
        msg("Виджеты: Урон [" .. (widgetConfig.damage.enabled and "{00FF00}+" or "{FF3333}-") .. "{FFFFFF}] | PayDay [" .. (widgetConfig.payday.enabled and "{00FF00}+" or "{FF3333}-") .. "{FFFFFF}] | Время [" .. (widgetConfig.time.enabled and "{00FF00}+" or "{FF3333}-") .. "{FFFFFF}] | Радар [" .. (widgetConfig.radar.enabled and "{00FF00}+" or "{FF3333}-") .. "{FFFFFF}]")
        msg("Команды: {00E5FF}/gomez hudwidgets on/off{FFFFFF} | {00E5FF}/gomez hudwidgets theme <name>{FFFFFF} | {00E5FF}/gomez hudwidgets frame <name>{FFFFFF} | {00E5FF}/gomez hudwidgets radar{FFFFFF} | {00E5FF}/gomez hudwidgets reset{FFFFFF}")
    end
end

local lastRetrySaveDaily = 0
local lastRetrySaveWidget = 0

function periodicTick(forceNow)
    local now = os.time()
    local didWork = false

    if arzBridge then
        arzBridge:tick()
    end
    if tickHudInjectionLifecycle then
        tickHudInjectionLifecycle()
    end

    -- Component readiness timeouts are handled monotonically inside tickHudInjectionLifecycle().

    -- [GomezTools] счётчик обнуляется в полночь сам, а не при первом изменении денег
    if SafeStorage.isLoaded("daily_money") then rollDailyDate() end

    -- 1. Сначала обрабатываем перезагрузку с диска (если требуется)
    if SafeStorage.needsReload("daily_money") then
        local ok = reloadAndReconcileDailyMoney()
        if ok then didWork = true end
    end
    if SafeStorage.needsReload("widget_config") then
        local ok = reloadAndReconcileWidgetConfig()
        if ok then didWork = true end
    end

    -- [FIX 2026-12-07 / FPS] Отложенная запись суточного дохода (см. DailySave.INTERVAL_SEC).
    -- periodicTick вызывается из main() раз в секунду, поэтому файл пишется не чаще раза в 15 сек,
    -- а не на каждый пакет с деньгами. Если запись не удалась, сработает обычный retry через
    -- pending_save ниже; флаг dirty остаётся, и попытка повторится на следующем интервале.
    if DailySave.dirty and (forceNow or (now - DailySave.lastSaveAt) >= DailySave.INTERVAL_SEC) then
        DailySave.lastSaveAt = now
        local ok = saveDailyMoney()
        if ok then didWork = true end
    end

    -- 2. Периодический retry для отложенных записей (pending_save)
    -- Требования аудита:
    -- - интервал 5 секунд (или принудительно forceNow)
    -- - только при успешной загрузке в память (isLoaded == true)
    -- - не обходить write_lock и needs_reload
    -- - сериализация актуального состояния из памяти без повторного начисления денег
    if SafeStorage.isPendingSave("daily_money") then
        if forceNow or (now - lastRetrySaveDaily) >= 5 then
            lastRetrySaveDaily = now
            if SafeStorage.isLoaded("daily_money") and not SafeStorage.needsReload("daily_money") and not SafeStorage.isWriteLocked("daily_money") then
                Logger.warn("STORAGE", "Retrying deferred save for daily_money")
                local ok = saveDailyMoney()
                if ok then didWork = true end
            end
        end
    end

    if SafeStorage.isPendingSave("widget_config") then
        if forceNow or (now - lastRetrySaveWidget) >= 5 then
            lastRetrySaveWidget = now
            if SafeStorage.isLoaded("widget_config") and not SafeStorage.needsReload("widget_config") and not SafeStorage.isWriteLocked("widget_config") then
                Logger.warn("STORAGE", "Retrying deferred save for widget_config")
                local ok = saveWidgetConfig()
                if ok then didWork = true end
            end
        end
    end

    return didWork
end

function checkServerAddressTick()
    local curGamestate = sampGetGamestate()
    if curGamestate ~= 3 then
        sessionBaseMoney = nil
        profileBaseMoney = {}
    end

    if curGamestate == 3 and hudInjected and not isInjecting and (hudInj.state == INJ_STATE.READY or hudInj.state == INJ_STATE.WAITING_FOR_READY) then
        local curIp, curPort = sampGetCurrentServerAddress()
        local curAddr = (curIp and curPort and #curIp > 0) and (curIp .. ":" .. tostring(curPort)) or nil
        if curAddr and curAddr ~= lastServerAddress then
            if lastServerAddress ~= nil then
                Logger.info("INIT", "Server connection change detected. Resetting session...")
                sessionBaseMoney = nil
                profileBaseMoney = {}
                local newKey = getProfileKey()
                if newKey ~= activeProfileKey then
                    switchProfile(newKey)
                end
                if arzBridge then
                    local nextGen = hudInj.generation + 1
                    hudInj.generation = nextGen
                    local nextSess = string.format("%d_g%di%d", getMonotonicMs(), nextGen, hudInj.installId)
                    hudInj.activeSessionId = nextSess
                    hudInj.activeProbe = nil
                    hudInj.handledFailureInstallId = nil
                    hudInj.state = INJ_STATE.WAITING_FOR_READY
                    hudInj.installStage = "WAITING_FOR_READY"
                    hudInj.readyWaitDeadlineMs = makeMonotonicDeadline(getMonotonicMs(), INJECT_READY_TIMEOUT_MS)
                    arzBridge:beginSession(nextSess)
                end
            end
            lastServerAddress = curAddr
        end

        local curKey = getProfileKey()
        if curKey ~= activeProfileKey then
            switchProfile(curKey)
        end
    end
end

function getProfileBaseMoney()
    return profileBaseMoney
end

function getSessionBaseMoney()
    return sessionBaseMoney
end

function getLastServerAddress()
    return lastServerAddress
end

function setLastServerAddressForTest(addr)
    lastServerAddress = addr
end

function setHudInjectedForTest(state)
    hudInjected = state
    if not state and hudInj.state == INJ_STATE.READY then
        hudInj.state = INJ_STATE.NOT_READY
    end
end

function setServerCacheTitleForTest(title)
    serverCache.title = title
    serverCache.fromPacket = (title ~= nil)
end

-- ============================================================================
-- ArizonaHUD 3.0 — Bridge Status Summary & /huddebug Command Handler (Phase 2.1)
-- ============================================================================
function setArzBridgeForTest(b)
    arzBridge = b
    _G.arzBridge = b
    if b then
        setupBridgeCallbacks(b)
    end
end
_G.setArzBridgeForTest = setArzBridgeForTest

_G.isWidgetsReady = function() return widgetsReady end
_G.isRadarReady = function() return radarReady end
_G.setWidgetsReady = function(v) widgetsReady = v end
_G.setRadarReady = function(v) radarReady = v end
_G.getMonotonicMs = getMonotonicMs

function getBridgeStatusSummary()
    local hudVer = "3.0 (Phase 2.1)"
    local cefInjStr = hudInjected and "INJECTED" or "NOT_INJECTED"

    if not arzBridge then
        return {
            version = hudVer,
            bridgeState = "NOT_INITIALIZED",
            reverseChannel = "NOT_AVAILABLE",
            sessionId = "NONE",
            outboxCount = 0,
            pendingAck = 0,
            retries = 0,
            errors = 0,
            lastReadyStr = "NOT_CONFIRMED",
            lastAckStr = "NOT_CONFIRMED",
            cefInjection = cefInjStr,
            injectionState = hudInj.state,
            installStage = hudInj.installStage,
            isFullSuccess = computeIsFullSuccess(),
            componentErrors = formatComponentFailuresList(),
            cefGeneration = hudInj.generation,
            installId = hudInj.installId,
            autoRetries = hudInj.autoRetryCount,
            autoRetriesExhausted = hudInj.autoRetriesExhausted,
            widgetsReady = widgetsReady and true or false,
            radarReady = radarReady and true or false,
            menuReady = menuReady and true or false
        }
    end

    local stats = (type(arzBridge.getStats) == "function") and arzBridge:getStats() or (arzBridge.stats or {})
    local now = arzBridge.getTimeMs and arzBridge:getTimeMs() or math.floor(os.time() * 1000)

    -- Bridge state: if READY was never confirmed, report NOT_CONFIRMED
    local rawState = arzBridge.state or "UNKNOWN"
    local confirmedState = rawState
    if rawState == "CONNECTED" then
        if not arzBridge.reverseChannelActive or (stats.lastReadyTime or 0) == 0 then
            confirmedState = "NOT_CONFIRMED"
        end
    elseif rawState == "INITIALIZING" then
        confirmedState = "INITIALIZING"
    elseif rawState == "DEGRADED_UNILATERAL" then
        confirmedState = "DEGRADED_UNILATERAL"
    end

    -- Reverse channel status
    local revStr = "NOT_CONFIRMED"
    if arzBridge.reverseChannelActive and (stats.lastReadyTime or 0) > 0 then
        revStr = "ACTIVE (220/18 confirmed)"
    elseif rawState == "DEGRADED_UNILATERAL" then
        revStr = "UNAVAILABLE (Degraded)"
    end

    -- Abbreviated session ID
    local sId = tostring(arzBridge.sessionId or "NONE")
    local shortSession = sId
    if #sId > 16 then
        shortSession = sId:sub(1, 6) .. "..." .. sId:sub(-6)
    end

    -- Format time since last READY
    local lastReadyStr = "NOT_CONFIRMED"
    if stats.lastReadyTime and stats.lastReadyTime > 0 then
        local diffSec = math.max(0, math.floor((now - stats.lastReadyTime) / 1000))
        lastReadyStr = string.format("%ds ago", diffSec)
    end

    -- Format time since last ACK
    local lastAckStr = "NOT_CONFIRMED"
    if stats.lastAckTime and stats.lastAckTime > 0 then
        local diffSec = math.max(0, math.floor((now - stats.lastAckTime) / 1000))
        lastAckStr = string.format("%ds ago", diffSec)
    end

    return {
        version = hudVer,
        bridgeState = confirmedState,
        reverseChannel = revStr,
        sessionId = shortSession,
        outboxCount = arzBridge.outboxCount or 0,
        pendingAck = arzBridge.outboxCount or 0,
        retries = stats.retries or 0,
        errors = stats.ackError or 0,
        lastReadyStr = lastReadyStr,
        lastAckStr = lastAckStr,
        cefInjection = cefInjStr,
        injectionState = hudInj.state,
        installStage = hudInj.installStage,
        isFullSuccess = computeIsFullSuccess(),
        componentErrors = formatComponentFailuresList(),
        cefGeneration = hudInj.generation,
        installId = hudInj.installId,
        autoRetries = hudInj.autoRetryCount,
        autoRetriesExhausted = hudInj.autoRetriesExhausted,
        widgetsReady = widgetsReady and true or false,
        radarReady = radarReady and true or false,
        menuReady = menuReady and true or false
    }
end

function cmdHudDebug(arg)
    arg = tostring(arg or ""):gsub("^%s+", ""):gsub("%s+$", ""):lower()
    if arg == "on" then
        Logger.setDebugEnabled(true)
        msg("{FFFFFF}Диагностика {00FF00}ВКЛЮЧЕНА {FFFFFF}(уровень: DEBUG).")
        Logger.info("INIT", "Debug logging enabled via /gomez huddebug on")
    elseif arg == "off" then
        Logger.setDebugEnabled(false)
        msg("{FFFFFF}Диагностика {FF6666}ВЫКЛЮЧЕНА {FFFFFF}(уровень: INFO).")
        Logger.info("INIT", "Debug logging disabled via /gomez huddebug off")
    elseif arg == "status" then
        local s = getBridgeStatusSummary()
        msg(string.format("{FFD700}[ArizonaHUD %s]{FFFFFF} CEF: {00E5FF}%s{FFFFFF} | Debug: {00E5FF}%s",
            s.version, s.cefInjection, Logger.isDebugEnabled() and "{00FF00}ON" or "{AAAAAA}OFF"))
        msg(string.format("  Мост: {00E5FF}%s{FFFFFF} | Канал: {00E5FF}%s{FFFFFF} | Сессия: {00E5FF}%s",
            s.bridgeState, s.reverseChannel, s.sessionId))
        msg(string.format("  Компоненты: Widgets=%s{FFFFFF} | Radar=%s", -- [GomezTools] меню на странице больше нет
            s.widgetsReady and "{00FF00}READY" or "{FF6666}WAIT",
            s.radarReady and "{00FF00}READY" or "{FF6666}WAIT"))
        msg(string.format("  Очередь: {00E5FF}%d{FFFFFF} | Ожидают ACK: {00E5FF}%d{FFFFFF} | Повторы: {00E5FF}%d{FFFFFF} | Ошибки: {00E5FF}%d",
            s.outboxCount, s.pendingAck, s.retries, s.errors))
        msg(string.format("  Посл. READY: {00E5FF}%s{FFFFFF} | Посл. ACK: {00E5FF}%s",
            s.lastReadyStr, s.lastAckStr))

        Logger.info("BRIDGE", string.format("Status check: state=%s, revChannel=%s, session=%s, widgetsReady=%s, radarReady=%s, outbox=%d, pendingAck=%d, retries=%d, errors=%d, lastReady=%s, lastAck=%s, cef=%s, debug=%s",
            s.bridgeState, s.reverseChannel, s.sessionId, tostring(s.widgetsReady), tostring(s.radarReady), s.outboxCount, s.pendingAck, s.retries, s.errors, s.lastReadyStr, s.lastAckStr, s.cefInjection, tostring(Logger.isDebugEnabled())))
    else
        msg("{FFFFFF}Использование: {00E5FF}/gomez huddebug on {FFFFFF}| {00E5FF}/gomez huddebug off {FFFFFF}| {00E5FF}/gomez huddebug status")
    end
end

-- [FIX 2026-12-07] Деньги "на руках" показывали 0 после перезагрузки скрипта.
-- Причина: сервер Arizona присылает event.player.updateMoney только при входе и при ИЗМЕНЕНИИ денег.
-- Сумма жила только в памяти скрипта (sessionBaseMoney / cachedEventsRaw), и после перезагрузки
-- скрипта посреди игры (AutoReboot при изменении файла, reload_all, ручной reload) она терялась,
-- а при внедрении HUD в CEF отправлялся явный 0 — до первой покупки/зарплаты.
-- Решение: при выгрузке скрипта (onScriptTerminate) запоминаем последнюю известную сумму в маленький
-- файл, а при старте восстанавливаем её, ТОЛЬКО если это тот же сервер и ник и прошло не больше
-- LastMoney.MAX_AGE_SEC секунд (т.е. это была быстрая перезагрузка, а не новый запуск игры).
-- Файл пишется один раз при выгрузке, а не на каждое изменение денег, так что на FPS не влияет.
-- Как только сервер пришлёт настоящее значение, оно как обычно заменит восстановленное.
-- Всё собрано в одну таблицу LastMoney: у главного чанка Lua лимит 200 локальных переменных,
-- а файл уже почти у этого предела (отдельные local для каждой функции его превышали).

local LastMoney = {
    FILE = getWorkingDirectory() .. "\\cef\\last_money.txt",
    MAX_AGE_SEC = 300
}

function LastMoney.getIdentity()
    local ip, port = sampGetCurrentServerAddress()
    if not ip or #ip == 0 or not port then return nil end
    local nick = getPlayerNickRaw()
    if not nick or nick == "player" then return nil end
    return ip .. ":" .. tostring(port) .. "|" .. nick
end

function LastMoney.save()
    local money = sessionBaseMoney
    if money == nil then money = tonumber(cachedEventsRaw["event.player.updateMoney"]) end
    if not money or money < 0 then return end
    local okId, identity = pcall(LastMoney.getIdentity)
    if not okId or not identity then return end
    local f = io.open(LastMoney.FILE, "w")
    if not f then return end
    f:write(string.format("%s|%.0f|%d", identity, money, os.time()))
    f:close()
end

-- [GomezTools] Файла нет, например скрипт упал, а не выгрузился: сумму помнит блок «Заработок».
function LastMoney.fromBook()
    local money = hudCash and hudCash()
    if not money then return end
    cachedEventsRaw["event.player.updateMoney"] = string.format("%.0f", money)
    sessionBaseMoney = money
    if activeProfileKey then profileBaseMoney[activeProfileKey] = money end
end

function LastMoney.restore()
    -- [GomezTools] 07.12 восстановление отключали: с ним падал поток внедрения. Теперь сумму берём не до внедрения,
    -- а когда страница уже ответила, что готова, и поток внедрения свою работу закончил.
    if sessionBaseMoney ~= nil or cachedEventsRaw["event.player.updateMoney"] ~= nil then return end
    local f = io.open(LastMoney.FILE, "r")
    if not f then return LastMoney.fromBook() end
    local line = f:read("*l")
    f:close()
    os.remove(LastMoney.FILE) -- одноразово: устаревшее значение не должно всплыть позже
    if not line then return end
    local addr, nick, moneyStr, tsStr = line:match("^([^|]+)|([^|]+)|(%d+)|(%d+)$")
    local money, ts = tonumber(moneyStr), tonumber(tsStr)
    if not addr or not money or not ts then return end
    if os.time() - ts > LastMoney.MAX_AGE_SEC or os.time() < ts then return end
    local okId, identity = pcall(LastMoney.getIdentity)
    if not okId or identity ~= (addr .. "|" .. nick) then return end
    -- Не перетираем значение, если сервер уже успел прислать настоящее.
    if sessionBaseMoney ~= nil or cachedEventsRaw["event.player.updateMoney"] ~= nil then return end
    cachedEventsRaw["event.player.updateMoney"] = string.format("%.0f", money)
    sessionBaseMoney = money
    if activeProfileKey then profileBaseMoney[activeProfileKey] = money end
    Logger.info("MONEY", "On-hand money restored after script reload")
end
lastMoneyRestore = LastMoney.restore

function main()
    while not isSampAvailable() do wait(0) end
    loadDailyMoney()
    loadSnowLevel()
    loadStaminaSetting()
    ArzHudEco.load()
    ArzHudLite.load()
    loadHudStyle()
    loadNumberFormat()
    loadWidgetConfig()
    serverCache.title = detectServerFromCmdLine()
    -- [GomezTools] Деньги "на руках" после быстрой перезагрузки скрипта вернёт lastMoneyRestore, когда страница ответит.
    Logger.info("INIT", "Engine started inside GomezTools") -- [GomezTools] приветствие одно на весь проект

    sampRegisterChatCommand("hud", function() injectCustomHud(true, "manual_hud") end)
    sampRegisterChatCommand("rehud", function() injectCustomHud(true, "manual_rehud") end)
    sampRegisterChatCommand("hud1", function() setHudStyleCmd(1) end)
    sampRegisterChatCommand("hud2", function() setHudStyleCmd(2) end)
    sampRegisterChatCommand("hud3", function() setHudStyleCmd(3) end)
    sampRegisterChatCommand("huds", showEarningsStatsCmd)
    sampRegisterChatCommand("hudfx", function()
        evalanon("if (window.toggleHudFeedback) window.toggleHudFeedback();")
    end)
    sampRegisterChatCommand("huds1", function() setNumberFormatCmd(1) end)
    sampRegisterChatCommand("huds2", function() setNumberFormatCmd(2) end)
    for level = 0, 10 do
        local selected = level
        sampRegisterChatCommand("hudsnow" .. selected, function() setSnowLevelCmd(selected) end)
    end
    sampRegisterChatCommand("hudstamina", toggleStaminaCmd)
    sampRegisterChatCommand("hudeco", ArzHudEco.toggle)
    sampRegisterChatCommand("hudlite", ArzHudLite.toggle)
    -- [DIAG 2026-12-21] Снимок слоёв страницы в cef/!CEFHOST.txt через 5 с (успеть открыть окно Аризоны)
    sampRegisterChatCommand("huddump", function()
        if not hudInjected then msg("HUD ещё не внедрён.") return end
        msg("Снимок через 5 секунд: открой окно Аризоны, которое перекрывается рамками.")
        evalanon("setTimeout(function(){ if (window.__arzDumpLayers) window.__arzDumpLayers(); }, 5000);")
    end)
    sampRegisterChatCommand("shud", toggleSpeedoCompactCmd)
    sampRegisterChatCommand("resetmoney", resetDailyMoneyCmd)
    sampRegisterChatCommand("hudwidgets", cmdHudWidgets)
    sampRegisterChatCommand("hudmenu", cmdHudMenu)

    -- [ONLINE 2026-12-14] Учёт онлайна (бывший onl.lua). Загрузка как у ArzBridge.
    do
        local okOn, OnlineMod = pcall(require, "ArzOnline")
        if not okOn or type(OnlineMod) ~= "table" then
            OnlineMod = nil
            local p = getWorkingDirectory() .. "\\lib\\ArzOnline.lua"
            local f = io.open(p, "r")
            if f then
                f:close()
                local chunk = loadfile(p)
                if chunk then
                    local okChunk, mod = pcall(chunk)
                    if okChunk and type(mod) == "table" then OnlineMod = mod end
                end
            end
        end
        if OnlineMod and type(OnlineMod.new) == "function" then
            arzOnline = OnlineMod.new({
                chat = function(text) msg((tostring(text):gsub("/onl", "/gomez online"))) end, -- [GomezTools]
                send = function(code)
                    code = catchOnline(code) -- [GomezTools] те же данные видит вкладка «Онлайн», а баннер узнаёт свой вид
                    if not hudInjected then return false end
                    evalanon(code)
                    return true
                end,
                getTheme = function()
                    return (widgetConfig and widgetConfig.theme) or "amethyst"
                end,
                log = function(level, text) Logger.log(level, "ONLINE", text) end
            })
            arzOnline:start()
            sampRegisterChatCommand("onl", function(arg)
                local res = arzOnline:command(arg)
                if res == "menu" then
                    if not cmdHudMenu("online") then
                        -- меню недоступно (HUD не загружен) — краткая сводка в чат
                        arzOnline:printSummary()
                    end
                end
            end)
            Logger.info("INIT", "Online tracker module started")
        else
            Logger.warn("INIT", "Online tracker unavailable: lib\\ArzOnline.lua not found or invalid")
        end
    end
    sampRegisterChatCommand("huddebug", cmdHudDebug)

    -- [DIAG 2026-12-07] Диагностика "лесенки" (см. блок initRenderDiagnostics в cef/hud.js).
    -- /hudprobe — тестовая мишень на 15 сек + параметры рендера CEF; только при DIAG.DEBUG = true.
    -- /hudaa    — режимы сглаживания A -> B -> C; только при DIAG.DEBUG = true (иначе всегда C).
    -- Ответ из CEF приходит пакетом с префиксом ARZDIAG| и перехватывается в sendHudPacket.
    if DIAG.DEBUG then sampRegisterChatCommand("hudprobe", function()
        if not hudInjected then
            msg("{FF6666}HUD ещё не загружен в CEF.")
            return
        end
        evalanon("if (window.__arzHudProbe) { window.__arzHudProbe(); } else if (typeof cef !== 'undefined' && cef.SendMessage) { cef.SendMessage('ARZDIAG|probe unavailable, run /rehud', 0); }")
        msg("Проба запущена: мишень и данные в левом верхнем углу на 15 сек. Полный результат — в moonloader.log.")
    end) end
    -- [DIAG] /huddiag [gc|teardown|term] [on|off] — переключатели теста, сохраняются в cef\arzhud_diag.txt
    if DIAG.DEBUG then sampRegisterChatCommand("huddiag", function(arg)
        local key, val = (arg or ""):lower():match("^%s*(%a+)%s*(%a*)")
        local map = { gc = "GC_EACH_CHUNK", teardown = "TEARDOWN", term = "TERM_SAFE" }
        if key and map[key] and (val == "on" or val == "off") then
            DIAG[map[key]] = (val == "on")
            local saved = DIAG.saveFlags()
            msg("DIAG: " .. key .. " = " .. val .. (saved and "" or " {FF6666}(файл не записан)"))
        elseif key and key ~= "" and key ~= "status" then
            msg("Использование: /gomez huddiag [gc|teardown|term] [on|off] или /gomez huddiag status")
        end
        msg("DIAG: " .. DIAG.status())
        print("[ArizonaHUD] [DIAG] " .. DIAG.status())
    end) end
    if DIAG.DEBUG then sampRegisterChatCommand("hudaa", function()
        if not hudInjected then
            msg("{FF6666}HUD ещё не загружен в CEF.")
            return
        end
        evalanon("if (window.__arzHudToggleAA) { window.__arzHudToggleAA(" .. tostring(DIAG.DEBUG) .. "); } else if (typeof cef !== 'undefined' && cef.SendMessage) { cef.SendMessage('ARZDIAG|aa unavailable, run /rehud', 0); }")
    end) end

    -- ========================================================================
    -- ArizonaHUD 3.0 -- Temporary Developer Panel (DevTools) Integration
    -- ========================================================================
    local ENABLE_DEVTOOLS = true
    local devTools = nil
    local function requestDevtoolsRehud()
        if isInjecting or hudInj.state == INJ_STATE.INSTALLING then
            return false, "BUSY"
        end
        local started, code = injectCustomHud(true, "devtools_rehud")
        if started or isInjecting then
            return true, "STARTED"
        end
        return false, code or "INJECT_FAILED"
    end
    if ENABLE_DEVTOOLS then
        local hasMimgui = pcall(require, "mimgui")
        if not hasMimgui then
            Logger.warn("INIT", "DevTools unavailable: mimgui is not installed in moonloader/lib")
        else
            local okDev, DevToolsMod = pcall(require, "ArzHudDevTools")
            if not okDev or type(DevToolsMod) ~= "table" then
                local dtPaths = {
                    getWorkingDirectory() .. "\\lib\\ArzHudDevTools.lua",
                    getWorkingDirectory() .. "\\ArzHudDevTools.lua",
                    getWorkingDirectory() .. "\\cef\\ArzHudDevTools.lua"
                }
                for _, p in ipairs(dtPaths) do
                    local f = io.open(p, "r")
                    if f then
                        f:close()
                        local chunk = loadfile(p)
                        if chunk then DevToolsMod = chunk() break end
                    end
                end
            end
            if type(DevToolsMod) == "table" and type(DevToolsMod.init) == "function" then
                devTools = DevToolsMod.init({
                    widgetConfig = widgetConfig,
                    getPersistedConfig = function() return widgetPersistedState end,
                    saveWidgetConfig = saveWidgetConfig,
                    syncWidgetConfigToCef = syncWidgetConfigToCef,
                    getBridgeStatusSummary = function()
                        local s = getBridgeStatusSummary()
                        if s then
                            s.radarAcked = (initialRadarConfigAcked == true)
                            s.isInjecting = (isInjecting == true)
                        end
                        return s
                    end,
                    injectCustomHud = injectCustomHud,
                    requestDevtoolsRehud = requestDevtoolsRehud,
                    getRadarAcked = function() return (initialRadarConfigAcked == true) end,
                    Logger = Logger,
                    SafeStorage = SafeStorage,
                    getMonotonicMs = getMonotonicMs,
                    getRadarCalibrating = function() return isRadarCalibrating end,
                    setRadarCalibrating = function(v) isRadarCalibrating = v end,
                    markWidgetModified = markWidgetModified,
                    getWidgetModifiedFields = getWidgetModifiedFields,
                    notifyExternalChange = notifyWidgetFieldModified
                })
                attachDevToolsInstance(devTools)
                _G.ArzHudDevToolsInstance = devTools
                sampRegisterChatCommand("huddev", cmdDevToolsToggle)
                sampRegisterChatCommand("ahdev", cmdDevToolsToggle)
                Logger.info("INIT", "ArizonaHUD DevTools module loaded and words registered (/gomez huddev, /gomez ahdev)")
            end
        end
    end
    Logger.info("INIT", "ArizonaHUD 3.0 initialized (version: 3.0.0-p1.4)")

    -- [FIX 2026-12-07] Отдельный поток для действий, отложенных из onWindowMessage
    -- (F7 и ESC). wait(0) = каждый кадр, чтобы реакция на клавишу была мгновенной.
    -- Здесь, в отличие от обработчика сообщений окна, можно безопасно слать пакеты в CEF.
    ArzHudThreadRefs.deferredWindow = lua_thread.create(function() -- [THREAD-REF]
        while true do
            wait(0)
            local okDef, errDef = pcall(processDeferredWindowActions)
            if not okDef then
                Logger.error("INPUT", "Deferred window action failed: " .. tostring(errDef))
            end
        end
    end)

    ArzHudThreadRefs.lifecycleTick = lua_thread.create(function() -- [THREAD-REF]
        while true do
            wait(50)
            if arzBridge then
                arzBridge:tick()
            end
            if tickHudInjectionLifecycle then
                tickHudInjectionLifecycle()
            end
            if devTools then
                if devTools.isOpen and sampGetGamestate and sampGetGamestate() ~= 3 then
                    devTools:close()
                end
            end
            if menuOpenPending and menuOpenTimeoutMs and isMonotonicTimeoutReached(menuOpenTimeoutMs) then
                local timedOutReqId = currentMenuRequestId
                local timedOutGen = menuGeneration
                local timedOutHadCursor = cefMenuHadCursorBefore
                menuOpenPending = false
                menuOpenTimeoutMs = nil
                emergencyRecoveryState.expected = true
                emergencyRecoveryState.requestId = timedOutReqId
                emergencyRecoveryState.generation = timedOutGen
                emergencyRecoveryState.validUntilMs = (getMonotonicMs() + 3000) % 4294967296
                emergencyRecoveryState.hadCursorBefore = timedOutHadCursor
                Logger.warn("CEF", "Settings Menu open watchdog timed out! Reverting cursor...")
                closeCefMenuUi("open_timeout", true)
                msg("{FF6666}CEF не ответил на команду открытия меню. Управление восстановлено.")
            end

            if isCefMenuOpen then
                if not escConsumedOnKeyDown and type(wasKeyPressed) == "function" and wasKeyPressed(27) then
                    -- Fallback if onWindowMessage was not triggered
                    if arzBridge and (arzBridge.state == "CONNECTED" or arzBridge.state == "DEGRADED_UNILATERAL") then
                        arzBridge:sendCommand("closeSettingsMenu", { reason = "esc_pressed" })
                    else
                        closeCefMenuUi("esc_pressed", true)
                    end
                end
                if type(sampGetGamestate) == "function" and sampGetGamestate() ~= 3 then
                    closeCefMenuUi("disconnect", true)
                end
            end
        end
    end)

    ArzHudThreadRefs.startupInject = lua_thread.create(function() -- [THREAD-REF]
        wait(1500)
        if not hudInj.scriptTerminated
            and sampGetGamestate() == 3
            and doesCharExist(PLAYER_PED)
            and hudInj.state == INJ_STATE.NOT_READY
            and not hudInjected
            and not isInjecting
        then
            injectCustomHud(false, "startup")
        end
    end)

    local lastDanger = nil
    local lastSyncedTitle = nil
    local lastSyncedMult = -1
    local lastSyncedOnline = -1

    while true do
        wait(1000)
        periodicTick(false)
        checkServerAddressTick()

        local curGamestate = sampGetGamestate()
        if curGamestate == 3 and hudInjected and not isInjecting and (hudInj.state == INJ_STATE.READY or hudInj.state == INJ_STATE.WAITING_FOR_READY) then
            local charOk = doesCharExist(PLAYER_PED) and not isCharDead(PLAYER_PED)
            if currentSpeedoDriver then
                local inCar = false
                if charOk then
                    local ok, res = pcall(isCharInAnyCar, PLAYER_PED)
                    inCar = ok and res
                end
                if not inCar then
                    updateSpeedoDriver(false)
                end
            end

            refreshServerInfoFromSamp()
            if doesCharExist(PLAYER_PED) then
                local ok, res, myId = pcall(sampGetPlayerIdByCharHandle, PLAYER_PED)
                if ok and res and type(myId) == 'number' and myId >= 0 and myId < 65535 then
                    serverCache.id = myId
                    -- Reassert authoritative identity even when values did not change.
                    -- CEF reloads and unrelated native callbacks must not leave stale data.
                    -- [PERF 2026-12-18] on change immediately, otherwise every 10 s (was every 1 s).
                    ArzHudEco.identTick = ArzHudEco.identTick + 1
                    if myId ~= ArzHudEco.lastId or serverCache.online ~= ArzHudEco.lastOnline or ArzHudEco.identTick >= 10 then
                        ArzHudEco.identTick = 0
                        ArzHudEco.lastId = myId
                        ArzHudEco.lastOnline = serverCache.online
                        evalanon(("if (window.setHudIdentity) window.setHudIdentity(%d, %d);"):format(myId, serverCache.online or 0))
                    end
                end
            end

            if serverCache.title ~= lastSyncedTitle or serverCache.multiplier ~= lastSyncedMult or serverCache.online ~= lastSyncedOnline then
                lastSyncedTitle = serverCache.title
                lastSyncedMult = serverCache.multiplier
                lastSyncedOnline = serverCache.online
                sendCurrentServerInfoToCef()
            end

            local curInterior = 0
            local okInt, intVal = pcall(getActiveInterior)
            if okInt and type(intVal) == "number" then
                curInterior = intVal
            end

            if curInterior == 0 and charOk then
                local inDanger = false
                for k, v in ipairs(dangerZones) do
                    if isPlayerInArea(v) then
                        inDanger = true
                        break
                    end
                end
                if inDanger ~= lastDanger then
                    lastDanger = inDanger
                    evalanon(("if (window.cef && window.cef.onIsPlayerDangerZone) window.cef.onIsPlayerDangerZone(%s);"):format(tostring(inDanger)))
                end
            else
                if lastDanger ~= false then
                    lastDanger = false
                    evalanon("if (window.cef && window.cef.onIsPlayerDangerZone) window.cef.onIsPlayerDangerZone(false);")
                end
            end
        end
    end
end

function onScriptTerminate(script, quitGame)
    if script == thisScript() then
        if arzOnline then pcall(arzOnline.shutdown, arzOnline) end -- [ONLINE] дописать время на диск
        hudInj.scriptTerminated = true
        cancelPendingInjection("script_terminate")
        hudInj.state = INJ_STATE.DISCONNECTED
        saveDailyMoney()
        -- [FIX 2026-12-07] Запоминаем деньги "на руках" для восстановления после перезагрузки скрипта
        -- (см. LastMoney.restore). При обычном выходе из игры файл просто устареет и не применится.
        pcall(LastMoney.save)
        if DIAG.DEBUG and DIAG.TERM_SAFE then
            -- [DIAG-TERM] без closeCefMenuUi: он эмулирует пакет в CEF прямо во время выгрузки скрипта
            print("[ArizonaHUD] [DIAG] terminate: TERM_SAFE, closeCefMenuUi skipped (menuOpen=" .. tostring(isCefMenuOpen or menuOpenPending) .. ")")
        elseif isCefMenuOpen or menuOpenPending then
            closeCefMenuUi("script_terminate", true)
        end
    end
end

function sampev.onConnectionClosed()
    sessionBaseMoney = nil
    profileBaseMoney = {}
    serverCache.title = nil
    serverCache.fromPacket = false
    closeCefMenuUi("disconnect", true)
    transitionToDisconnected("connection_closed")
end

function sampev.onConnectionLost()
    sessionBaseMoney = nil
    profileBaseMoney = {}
    serverCache.title = nil
    serverCache.fromPacket = false
    closeCefMenuUi("disconnect", true)
    transitionToDisconnected("connection_lost")
end

function sampev.onSendVehicleSync(data)
    updateSpeedoDriver(true)
end

function sampev.onSendPassengerSync(data)
    updateSpeedoDriver(false)
end

function sampev.onSendPlayerSync(data)
    updateSpeedoDriver(false)
end

function sampev.onSendExitVehicle(vehicleId)
    updateSpeedoDriver(false)
end

-- Отслеживание серверных уведомлений об активации / окончании X4 PayDay
-- [ONLINE] Исходящие команды: /time запускает сверку онлайна (только флаг, без отправки)
function sampev.onSendCommand(cmd)
    if arzOnline then
        local ok, err = pcall(arzOnline.onSendCommand, arzOnline, cmd)
        if not ok then Logger.errorCapped("ONLINE", "send_cmd", 3, "onSendCommand error: " .. tostring(err)) end
    end
end

function sampev.onServerMessage(color, text)
    -- [ONLINE] Ответ фонового /id (UID аккаунта); false = скрыть строку из чата
    if arzOnline then
        local ok, res = pcall(arzOnline.onServerMessage, arzOnline, color, text)
        if ok and res == false then return false end
    end
    if type(text) == "string" then
        -- [GomezTools] русские буквы тоже в нижний регистр: "АКЦИЯ X4" не узнавалась
        local lower = (text:lower():gsub("[\192-\223]", function(c) return string.char(c:byte() + 32) end))
        if lower:find("x4 payday") or lower:find("\2454 payday") or lower:find("\224\234\246\232\255 x4") or lower:find("\224\234\246\232\255 \2454") or lower:find("\242\224\235\238\237 \237\224 x4") or lower:find("\242\224\235\238\237 \237\224 \2454") then
            if lower:find("\232\241\242\229\234") then -- "истек"
                serverCache.multiplier = 1
            else
                serverCache.multiplier = 4
            end
            sendCurrentServerInfoToCef()
        elseif lower:find("x3 payday") or lower:find("\2453 payday") then
            serverCache.multiplier = 3
            sendCurrentServerInfoToCef()
        end
    end
end

local function receiveHudPacket(id, bs)
    if isEmulatingCef then return end
    if id == 220 and bs then
        raknetBitStreamResetReadPointer(bs)
        if raknetBitStreamGetNumberOfUnreadBits(bs) < 16 then
            raknetBitStreamResetReadPointer(bs)
            return
        end
        raknetBitStreamReadInt8(bs)
        local ptype = raknetBitStreamReadInt8(bs)
        if ptype == 17 then
            if raknetBitStreamGetNumberOfUnreadBits(bs) < 56 then
                raknetBitStreamResetReadPointer(bs)
                return
            end
            raknetBitStreamReadInt32(bs)
            local length = raknetBitStreamReadInt16(bs)
            local encoded = raknetBitStreamReadInt8(bs)
            local unreadBits = raknetBitStreamGetNumberOfUnreadBits(bs)
            local unreadBytes = math.floor(unreadBits / 8)
            local needBytes = (encoded ~= 0) and (length + encoded) or length
            -- [GomezTools] Сжатый текст занимает меньше байтов, чем needBytes, и сумма от 10 миллиардов терялась, см. money\init.lua.
            -- Остальные короткие сжатые события пропускаем, как и раньше.
            local whole = unreadBytes >= needBytes
            if length > 0 and length < 4096 and (whole or encoded ~= 0 and length < 220) then
                local text = (encoded ~= 0) and raknetBitStreamDecodeString(bs, needBytes) or
                    raknetBitStreamReadString(bs, length)
                if not whole and text and not text:find("event.player.updateMoney", 1, true) then text = nil end
                if text and text:find("window.executeEvent('event.", 1, true) then
                    local event, data = text:match("^window.executeEvent%('(.-)',%s*(.-)%s*%);?$")
                    if not event then
                        event, data = text:match("^window.executeEvent%('(.-)',%s*(%b[])%s*%);?$")
                    end
                    if not event then
                        event, data = text:match("^window.executeEvent%('(.-)', .(.+).%);?$")
                    end
                    if event and data then
                        if event:lower():find("greenzone", 1, true) or event:lower():find("safezone", 1, true) then
                            print('[Arizona HUD] Zone event: ' .. event .. ' ' .. data:sub(1, 200))
                        end
                        if event == "event.player.updateMoney" then
                            Logger.debugRateLimited("MONEY", "money_packet_rx", 1, "Money packet received.")
                            local num = tonumber(data)
                            if not num and type(data) == "string" then
                                num = tonumber(data:match("(%d+)"))
                            end
                            if num and num >= 0 then
                                Logger.debugRateLimited("MONEY", "money_val_accepted", 1, "Money value accepted.")
                                cachedEventsRaw["event.player.updateMoney"] = string.format("%.0f", num)
                                local okP, errP = pcall(processMoneyUpdate, num)
                                if not okP then
                                    Logger.error("MONEY", "Error processing money update: " .. tostring(errP))
                                end
                            end
                        elseif events[event] then
                            -- Сохраняем сырой JSON события в кэш
                            cachedEventsRaw[event] = data

                            -- Если это информация о сервере — разбираем поля в serverCache
                            if event == "event.arizonahud.serverInfo" or event == "event.hudViceCity.serverInfo" or event == "event.hudViceCity.updateServerInfo" then
                                local ok, decoded = pcall(decodeJson, data)
                                if ok and type(decoded) == "table" then
                                    local info = (type(decoded[1]) == "table") and decoded[1] or decoded
                                    if type(info) == "table" then
                                        serverCache.fromPacket = true
                                        local rawTitle = info.title or info.serverName or info.name
                                        if type(rawTitle) == "string" and #rawTitle > 0 then
                                            serverCache.title = matchServerTitleFromString(rawTitle) or rawTitle
                                        end
                                        if tonumber(info.online) then
                                            serverCache.online = tonumber(info.online)
                                        end
                                        if tonumber(info.id) then
                                            serverCache.serverNum = tonumber(info.id)
                                        end
                                        local mult = extractMultiplierFromTable(info)
                                        if mult then
                                            serverCache.multiplier = mult
                                        end
                                        local newKey = getProfileKey()
                                        if newKey ~= activeProfileKey then
                                            switchProfile(newKey)
                                        end
                                    end
                                end
                            end

                            -- Handled natively in CEF via window.executeEvent hook in hud.js
                        elseif event == "event.hudSA.updateSanAndreasHudVisible" then
                            local ok, json = pcall(decodeJson, data)
                            if ok and type(json) == "table" then
                                if json[1] == true then
                                    isViceCityHudActive = false
                                    local newKey = getProfileKey()
                                    if newKey ~= activeProfileKey then
                                        switchProfile(newKey)
                                    end
                                end
                                executeEventRaw("event.customhud.showHud", encodeJson({ json[1] }))
                            end
                        elseif event == "event.hudViceCity.updateViceCityHudVisible" then
                            local ok, json = pcall(decodeJson, data)
                            if ok and type(json) == "table" then
                                isViceCityHudActive = (json[1] == true)
                                local newKey = getProfileKey()
                                if newKey ~= activeProfileKey then
                                    switchProfile(newKey)
                                end
                                executeEventRaw("event.customhud.showViceCityHud", encodeJson({ json[1] }))
                            end
                        end
                    end
                end
            end
        end
        raknetBitStreamResetReadPointer(bs)
    end
end

local function sendHudPacket(id, bs, priority, reliability, orderingChannel)
    if id == 220 and bs then
        raknetBitStreamResetReadPointer(bs)
        if raknetBitStreamGetNumberOfUnreadBits(bs) < 16 then
            raknetBitStreamResetReadPointer(bs)
            return
        end
        local p220 = raknetBitStreamReadInt8(bs)
        local packettype = raknetBitStreamReadInt8(bs)
        if packettype == 18 then
            if raknetBitStreamGetNumberOfUnreadBits(bs) < 16 then
                raknetBitStreamResetReadPointer(bs)
                return
            end
            local strlen = raknetBitStreamReadInt16(bs)
            local unreadBits = raknetBitStreamGetNumberOfUnreadBits(bs)
            if strlen > 0 and strlen <= MAX_SVELTE_PACKET_INSPECT_LEN and math.floor(unreadBits / 8) >= strlen then
                local okRead, str = pcall(raknetBitStreamReadString, bs, strlen)
                if okRead and type(str) == "string" then
                    -- [DIAG 2026-12-07] Ответы /hudprobe и /hudaa из CEF. Пишем в лог и чат и
                    -- блокируем пакет (return false), чтобы он не ушёл на сервер.
                    if str:sub(1, 8) == "ARZDIAG|" then
                        local body = str:sub(9)
                        print("[ArizonaHUD] [DIAG] " .. body)
                        if body == "aa=A" then
                            msg("Режим сглаживания: {00E5FF}A{FFFFFF} — исходный (transform: scale(0.67) + will-change).")
                        elseif body == "aa=B" then
                            msg("Режим сглаживания: {00E5FF}B{FFFFFF} — zoom: 0.67 без will-change.")
                        elseif body == "aa=C" then
                            -- [AA] режим C: B + уменьшение иконки оружия и лого в canvas ступенями x0.5
                            msg("Режим сглаживания: {00E5FF}C{FFFFFF} — zoom 0.67 + уменьшение иконки и лого в canvas (по умолчанию).")
                        else
                            -- В чат SA-MP влезает ~144 символа в строку, поэтому выводим кусками.
                            for i = 1, math.min(#body, 600), 110 do
                                msg("{AAAAAA}" .. body:sub(i, i + 109))
                            end
                        end
                        raknetBitStreamResetReadPointer(bs)
                        return false
                    end
                    if str:sub(1, 7) == "ARZHUD|" then
                        if arzBridge then
                            arzBridge:handleInboundMessage(str)
                        end
                        raknetBitStreamResetReadPointer(bs)
                        return false
                    end
                    handleOutgoingCefPacketString(str)
                end
            end
        end
        raknetBitStreamResetReadPointer(bs)
    end
end
-- Packet observers must not alter the read cursor used by other scripts.
local lastPacketError = 0
-- ============================================================================
-- ArizonaHUD 3.0 v2.8.4 — ESC Interception & Native Pause Menu Prevention
-- ============================================================================
local escConsumedOnKeyDown = false

-- [FIX 2026-12-07] Краш в lua51.dll (0xC0000005) после нескольких нажатий F7.
-- Раньше onWindowMessage прямо из обработчика сообщений окна вызывал
-- arzBridge:sendCommand() / evalanon() / closeCefMenuUi(). Это ведёт в evalcef()
-- -> raknetEmulPacketReceiveBitStream(), то есть внутри события окна синхронно
-- эмулировался входящий пакет и повторно (реентерабельно) запускались
-- onReceivePacket всех скриптов MoonLoader и CEF-обработчик SA-MP.
-- Такой вложенный вызов портит состояние LuaJIT и роняет игру в сборщике мусора.
-- Теперь onWindowMessage только меняет локальное состояние и ставит флаги,
-- а отправка в CEF выполняется в обычном потоке скрипта (processDeferredWindowActions,
-- запускается из main() через lua_thread с wait(0)).
-- Флаги собраны в одну таблицу: у главного чанка Lua лимит 200 локальных переменных.
local DeferredInput = {
    viewModeSync = false, -- нужно отправить текущий hudViewMode в CEF
    escClose = false,     -- нужно закрыть меню настроек по ESC
    hudStyle = nil,       -- [FIX 2026-12-14] стиль HUD, выбранный в /hudmenu (1, 2 или 3)
    cefMode = nil         -- [2026-12-21] { lite = bool, eco = bool, snow = 0..10 } из вкладки «CEF-Браузер»
}

-- [FIX 2026-12-14] Вызывается из обработчика события set_hud_style (внутри onSendPacket),
-- поэтому только запоминает стиль. Применение — в processDeferredWindowActions().
-- [2026-12-21] Вкладка «CEF-Браузер»: тоже вызывается внутри onSendPacket, только запоминает.
function queueCefModeFromMenu(key, value)
    if key == "lite" or key == "eco" then
        DeferredInput.cefMode = DeferredInput.cefMode or {}
        DeferredInput.cefMode[key] = (value == true)
        return true
    elseif key == "snow" then
        local n = tonumber(value)
        if n and n >= 0 and n <= 10 and n == math.floor(n) then
            DeferredInput.cefMode = DeferredInput.cefMode or {}
            DeferredInput.cefMode.snow = n
            return true
        end
    end
    return false
end

function queueHudStyleFromMenu(n)
    n = tonumber(n)
    if n == 1 or n == 2 or n == 3 then
        DeferredInput.hudStyle = n
    end
end

-- [FIX 2026-12-07] Выполняет действия, отложенные из onWindowMessage.
-- Вызывается только из lua_thread, где безопасно работать с RakNet/CEF.
function processDeferredWindowActions()
    ArzHudCefQueue.flush() -- [GomezTools]
    if DeferredInput.viewModeSync then
        DeferredInput.viewModeSync = false
        -- Несколько быстрых нажатий F7 сливаются в одну отправку последнего режима.
        if hudInjected then
            if arzBridge then
                arzBridge:sendCommand("setHudViewMode", hudViewMode)
            else
                evalanon(("if (window.setHudViewMode) window.setHudViewMode(%d);"):format(hudViewMode))
            end
        end
    end
    if DeferredInput.escClose then
        DeferredInput.escClose = false
        if isCefMenuOpen then
            if arzBridge and (arzBridge.state == "CONNECTED" or arzBridge.state == "DEGRADED_UNILATERAL") then
                arzBridge:sendCommand("closeSettingsMenu", { reason = "esc_pressed" })
            else
                closeCefMenuUi("esc_pressed", true)
            end
        end
    end
    if DeferredInput.hudStyle then
        local n = DeferredInput.hudStyle
        DeferredInput.hudStyle = nil
        -- Сохраняет hud_style.txt и отправляет setHudStyle в CEF (как /hud1-/hud3)
        setHudStyleCmd(n)
    end
    if DeferredInput.cefMode then
        local m = DeferredInput.cefMode
        DeferredInput.cefMode = nil
        if m.lite ~= nil then ArzHudLite.set(m.lite, true) end
        if m.eco ~= nil then ArzHudEco.set(m.eco, true) end
        if m.snow ~= nil and m.snow ~= snowLevel then setSnowLevelCmd(m.snow) end
    end
end

-- [GomezTools] Вид HUD: обычный, приглушённый, скрытый. Клавиша (F7) назначается в общем меню.
function cycleHudViewMode()
    if isSampAvailable() and sampGetGamestate() == 3 and not isPauseMenuActive()
        and not isCefMenuOpen and not sampIsChatInputActive() and not sampIsDialogActive() then
        hudViewMode = (hudViewMode + 1) % 3
        DeferredInput.viewModeSync = true -- отправку делает processDeferredWindowActions()
    end
end

function onWindowMessage(msg, wparam, lparam)
    if wparam == 27 then -- VK_ESCAPE
        if isCefMenuOpen then
            if msg == 0x0100 or msg == 0x0104 then -- WM_KEYDOWN or WM_SYSKEYDOWN
                escConsumedOnKeyDown = true
                if type(consumeWindowMessage) == "function" then
                    consumeWindowMessage(true, false)
                end
                -- [FIX 2026-12-07] consumeWindowMessage оставлен здесь: он должен сработать
                -- синхронно, чтобы игра не открыла своё меню паузы. А закрытие CEF-меню
                -- (sendCommand / closeCefMenuUi -> эмуляция пакета) перенесено
                -- в processDeferredWindowActions() по той же причине, что и F7.
                DeferredInput.escClose = true
                return
            end
        end
        if escConsumedOnKeyDown and (msg == 0x0101 or msg == 0x0105) then -- WM_KEYUP or WM_SYSKEYUP
            escConsumedOnKeyDown = false
            if type(consumeWindowMessage) == "function" then
                consumeWindowMessage(true, false)
            end
            return
        end
    end
end

local function observePacket(handler, id, bs)
    if id ~= 220 or isEmulatingCef then return end
    local offset = raknetBitStreamGetReadOffset(bs)
    local ok, res = pcall(handler, id, bs)
    raknetBitStreamSetReadOffset(bs, offset)
    if not ok then
        if os.time() - lastPacketError >= 10 then
            lastPacketError = os.time()
            Logger.errorCapped("BRIDGE", "packet_observe_err", 3, "Packet observe error: " .. tostring(res))
        end
    elseif res == false then
        return false
    end
end
function onReceivePacket(id, bs)
    if isEmulatingCef then ArzHudCoroTrace.log("REENTRY onReceivePacket id=" .. tostring(id)) end
    if isEmulatingCef and DIAG.DEBUG then DIAG.noteReentry("recv", id, bs) end -- [DIAG-REENTRY]
    return observePacket(receiveHudPacket, id, bs)
end
function onSendPacket(id, bs)
    if isEmulatingCef then ArzHudCoroTrace.log("REENTRY onSendPacket id=" .. tostring(id)) end
    if isEmulatingCef and DIAG.DEBUG then DIAG.noteReentry("send", id, bs) end -- [DIAG-REENTRY]
    return observePacket(sendHudPacket, id, bs)
end

-- onScriptTerminate consolidated in primary handler

-- Export internal references for test harness integration
_G.receiveHudPacket = receiveHudPacket
_G.sanitizeHistory = sanitizeHistory
_G.parseDailyProfiles = parseDailyProfiles
_G.cachedEventsRaw = cachedEventsRaw
_G.Logger = Logger
_G.cmdHudDebug = cmdHudDebug
_G.onScriptTerminate = onScriptTerminate

_G.saveExternalWidgetConfig = saveExternalWidgetConfig
_G.handleConfigSyncRequest = handleConfigSyncRequest
_G.notifyCefMenuConfigUpdated = notifyCefMenuConfigUpdated
_G.openCefMenuUi = openCefMenuUi
_G.closeCefMenuUi = closeCefMenuUi
_G.onWindowMessage = onWindowMessage
_G.getEscConsumedOnKeyDown = function() return escConsumedOnKeyDown end
_G.setEscConsumedOnKeyDownForTest = function(v) escConsumedOnKeyDown = v end
_G.cmdHudMenu = cmdHudMenu
_G.isCefMenuOpen = function() return isCefMenuOpen end
_G.isMenuReady = function() return menuReady end
_G.isMonotonicTimeoutReached = isMonotonicTimeoutReached
_G.isMenuOpenPending = function() return menuOpenPending end
_G.getMenuOpenTimeoutMs = function() return menuOpenTimeoutMs end
_G.getCurrentMenuRequestId = function() return currentMenuRequestId end
_G.hasCefMenuHadCursorBefore = function() return cefMenuHadCursorBefore end
_G.setCefMenuHadCursorBeforeForTest = function(v) cefMenuHadCursorBefore = v end
_G.hudMenuOwnsCursor = function() return hudMenuOwnsCursor end
_G.getMenuGeneration = function() return menuGeneration end
_G.setMenuGenerationForTest = function(g) menuGeneration = g end
_G.getEmergencyRecoveryState = function() return emergencyRecoveryState end
_G.setEmergencyRecoveryStateForTest = function(st) emergencyRecoveryState = st end
_G.setCurrentMenuRequestIdForTest = function(id) currentMenuRequestId = id end
_G.setMenuOpenPendingForTest = function(p) menuOpenPending = p end
_G.setMenuReady = function(v) menuReady = v end
_G.getPersistedRevision = getPersistedRevision
_G.resetMenuSession = resetMenuSession
_G.saveWidgetConfig = saveWidgetConfig
_G.widgetConfig = widgetConfig
_G.widgetModifiedFields = widgetModifiedFields
_G.getGeneralSettingsConfig = getGeneralSettingsConfig
_G.cmdDevToolsToggle = cmdDevToolsToggle
_G.setDevToolsInstance = function(dt) attachDevToolsInstance(dt) end
_G.getDevToolsInstance = function() return devToolsInstance end
_G.getBridgeStatusSummary = getBridgeStatusSummary
_G.setArzBridgeForTest = setArzBridgeForTest
_G.MIN_MONEY_LIMIT = MIN_MONEY_LIMIT
_G.formatDotNumber = formatDotNumber
_G.formatSpaceNumber = formatSpaceNumber
_G.MAX_MONEY_LIMIT = MAX_MONEY_LIMIT
_G.setServerCacheTitleForTest = setServerCacheTitleForTest
_G.serverCache = serverCache
_G.arzBridge = arzBridge
_G.sendHudPacket = sendHudPacket
_G.syncWidgetConfigToCef = syncWidgetConfigToCef
_G.widgetConfig = widgetConfig
_G.saveWidgetConfig = saveWidgetConfig
_G.markWidgetModified = markWidgetModified
_G.getWidgetModifiedFields = getWidgetModifiedFields
_G.notifyWidgetFieldModified = notifyWidgetFieldModified
_G.isRadarCalibrating = function() return isRadarCalibrating end
_G.setRadarCalibrating = function(v) isRadarCalibrating = v end
_G.getNumberFormat = function() return numberFormat end
_G.getAuthoritativeRevision = getPersistedRevision
_G.saveNumberFormat = saveNumberFormat
_G.setNumberFormatCmd = setNumberFormatCmd
_G.prepareNumberFormatTemp = prepareNumberFormatTemp
_G.commitNumberFormatTemp = commitNumberFormatTemp
_G.reconcileStartupConsistency = function()
    loadNumberFormat()
    if widgetConfig and widgetPersistedState then
        widgetConfig.numberFormat = numberFormat
        widgetPersistedState.numberFormat = numberFormat
    end
    return true
end
_G.getNumberFormatFilePath = function() return numberFormatFilePath end
_G.setNumberFormatFilePathForTest = function(p) numberFormatFilePath = p end
_G.getProcessedRequestCache = function() return processedRequestCache end
_G.setNumberFormatForTest = function(v)
    numberFormat = v
    if widgetConfig then widgetConfig.numberFormat = v end
    if widgetPersistedState then widgetPersistedState.numberFormat = v end
end
_G.injectCustomHud = injectCustomHud
_G.requestHudInjection = requestHudInjection
_G.parseSvelteAppVersionPacket = parseSvelteAppVersionPacket
_G.tickHudInjectionLifecycle = tickHudInjectionLifecycle
_G.periodicTick = periodicTick
_G.checkServerAddressTick = checkServerAddressTick
_G.sampevForTest = sampev
_G.setMonotonicMsProviderForTest = function(fn) monotonicMsProviderForTest = fn end
_G.INJ_STATE = INJ_STATE
_G.probeCefContextAliveForTest = function(src) return probeCefContextAlive(src) end
_G.handleInjectionFailureForTest = function(...) return handleInjectionFailure(...) end
_G.emitInstallCompletionOutcomeForTest = function() return emitInstallCompletionOutcome() end
_G.getHudInjectionStatus = function()
    return {
        state = hudInj.state,
        installStage = hudInj.installStage,
        isFullSuccess = computeIsFullSuccess(),
        hasComponentDegradation = hudInj.hasComponentDegradation,
        componentErrors = formatComponentFailuresList(),
        widgetsReady = widgetsReady and true or false,
        radarReady = radarReady and true or false,
        menuReady = menuReady and true or false,
        componentsTransferFinished = hudInj.componentsTransferFinished,
        generation = hudInj.generation,
        installId = hudInj.installId,
        activeSessionId = hudInj.activeSessionId,
        activeReason = hudInj.activeReason,
        isManual = hudInj.isManual,
        hudInjected = hudInjected,
        isInjecting = isInjecting,
        autoRetryCount = hudInj.autoRetryCount,
        autoRetriesExhausted = hudInj.autoRetriesExhausted,
        autoCircuitOpen = hudInj.autoCircuitOpen,
        autoReloadCountInWindow = #hudInj.autoReloadTimestamps,
        activeProbeId = hudInj.activeProbe and hudInj.activeProbe.probeId or nil,
        activeProbeSource = hudInj.activeProbe and hudInj.activeProbe.source or nil,
        activeProbeDeadlineMs = hudInj.activeProbe and hudInj.activeProbe.deadlineMs or nil,
        nextWatchdogAtMs = hudInj.nextWatchdogAtMs,
        componentWaitDeadlineMs = hudInj.componentWaitDeadlineMs,
        lastProbeSource = hudInj.lastProbeSource,
        handledFailureInstallId = hudInj.handledFailureInstallId,
        lastReadyGen = hudInj.lastReadyGen,
        lastReadyInstallId = hudInj.lastReadyInstallId,
        lastReadySessionId = hudInj.lastReadySessionId,
        lastFailureReason = hudInj.lastFailureReason,
        lastCancelReason = hudInj.lastCancelReason,
        lastSkipReason = hudInj.lastSkipReason,
        readyWaitDeadlineMs = hudInj.readyWaitDeadlineMs,
        recoveryDeadlineMs = hudInj.recoveryDeadlineMs,
        recoveryReason = hudInj.recoveryReason,
        scriptTerminated = hudInj.scriptTerminated,
        sawGamestateDrop = hudInj.sawGamestateDrop,
        totalStarts = hudInj.totalStarts,
        totalReady = hudInj.totalReady,
        totalFailures = hudInj.totalFailures,
        totalDuplicateFailures = hudInj.totalDuplicateFailures,
        totalProbesSent = hudInj.totalProbesSent,
        totalWatchdogProbes = hudInj.totalWatchdogProbes,
        totalProbesConfirmed = hudInj.totalProbesConfirmed,
        totalProbesTimedOut = hudInj.totalProbesTimedOut,
        totalSkipped = hudInj.totalSkipped,
        totalCancelled = hudInj.totalCancelled
    }
end
_G.resetHudInjectionStateForTest = function()
    hudInj.state = INJ_STATE.NOT_READY
    hudInj.installStage = "NOT_READY"
    hudInj.generation = 0
    hudInj.installId = 0
    hudInj.activeSessionId = nil
    hudInj.activeReason = "none"
    hudInj.isManual = false
    hudInj.lastReadyGen = 0
    hudInj.lastReadyInstallId = 0
    hudInj.lastReadySessionId = nil
    hudInj.lastReadyAtMs = nil
    hudInj.readyWaitDeadlineMs = nil
    hudInj.componentWaitDeadlineMs = nil
    hudInj.nextWatchdogAtMs = nil
    hudInj.autoRetryCount = 0
    hudInj.autoRetriesExhausted = false
    hudInj.autoCircuitOpen = false
    hudInj.recoveryDeadlineMs = nil
    hudInj.recoveryReason = nil
    hudInj.recoverySource = nil
    hudInj.autoReloadTimestamps = {}
    hudInj.lastAppVersionMs = nil
    hudInj.lastAppVersionKey = nil
    hudInj.lastProbeSentMs = nil
    hudInj.probeSeq = 0
    hudInj.activeProbe = nil
    hudInj.lastProbeConfirmedAtMs = nil
    hudInj.lastProbeSource = nil
    hudInj.lastPktDiagMs = {}
    hudInj.lastDupDiagMs = {}
    hudInj.handledFailureInstallId = nil
    hudInj.handledComponentFailureKeys = {}
    hudInj.lastFailureReason = nil
    hudInj.lastCancelReason = nil
    hudInj.lastSkipReason = nil
    hudInj.lastTransferSizeKb = 0
    hudInj.componentsTransferFinished = false
    hudInj.componentFailures = {}
    hudInj.hasComponentDegradation = false
    hudInj.readyAnnouncementSentForInstall = nil
    hudInj.degradedAnnouncementSentForInstall = nil
    hudInj.sawGamestateDrop = false
    hudInj.scriptTerminated = false
    hudInj.totalStarts = 0
    hudInj.totalReady = 0
    hudInj.totalFailures = 0
    hudInj.totalDuplicateFailures = 0
    hudInj.totalProbesSent = 0
    hudInj.totalWatchdogProbes = 0
    hudInj.totalProbesConfirmed = 0
    hudInj.totalProbesTimedOut = 0
    hudInj.totalSkipped = 0
    hudInj.totalCancelled = 0
    hudInjected = false
    isInjecting = false
    widgetsReady = false
    radarReady = false
    menuReady = false
    widgetsTimedOut = false
    radarTimedOut = false
    menuTimedOut = false
    sessionReadyTime = 0
    initialRadarConfigAcked = false
end

-- ============================================================================
-- [GomezTools] Что видят вкладки «HUD» и «Онлайн» общего меню (hud\page.lua, hud\online.lua)
-- ============================================================================
function HudApiState()
    return {
        injected = hudInjected and true or false,
        installing = isInjecting and true or false,
        state = hudInj.state,
        stage = hudInj.installStage,
        lost = next(hudInj.componentFailures) and formatComponentFailuresList() or nil, -- части, которые не запустились
        config = widgetConfig,
        calibrating = isRadarCalibrating,
        eco = ArzHudEco.enabled,
        lite = ArzHudLite.enabled,
        style = currentHudStyle,
        snow = snowLevel,
        staminaHidden = staminaHidden,
        speedoCompact = speedoCompactState,
        numbers = numberFormat,
        online = arzOnline ~= nil,
        devtools = devToolsInstance ~= nil,
    }
end

HudApi = {
    setSnow = setSnowLevelCmd,
    toggleStamina = toggleStaminaCmd,
    -- поля настроек окон: { theme = "ice", ["radar.scale"] = 90 }. Диск и страница по одному разу на всё
    setWidgets = function(fields)
        for field, value in pairs(fields) do
            local group, name = field:match("^(%w+)%.(%w+)$")
            if group then widgetConfig[group][name] = value else widgetConfig[field] = value end
            widgetModifiedFields[(group == "radar") and ("radar_" .. name) or group or field] = true
            notifyWidgetFieldModified(field, value)
        end
        saveWidgetConfig()
        syncWidgetConfigToCef()
    end,
    -- рамка радара с другими числами, пока держат ползунок: сразу странице, без записи на диск
    previewRadar = function(scale, x, y)
        if not hudInjected then return end
        local radar = widgetConfig.radar
        evalanon(("if (window.setRadarConfig) window.setRadarConfig(%s);"):format(encodeJson({
            enabled = widgetConfig.enabled and radar.enabled, theme = widgetConfig.theme,
            frameStyle = radar.frameStyle or widgetConfig.frameStyle, glow = widgetConfig.glow,
            frameAnim = widgetConfig.frameAnim ~= false,
            offsetX = x, offsetY = y, scale = scale, calibrating = isRadarCalibrating,
        })))
    end,
    -- рамка для подгонки радара, видна до закрытия вкладки
    setCalibrating = function(on)
        if isRadarCalibrating == on then return end
        isRadarCalibrating = on
        syncWidgetConfigToCef()
    end,
    -- действие учёта онлайна: { action = "set", key = "idleMin", value = 5 }
    online = function(data) if arzOnline then arzOnline:handleAction(data) end end,
    js = function(code) if hudInjected then evalanon(code) end end,
    view = function() return hudViewMode end, -- вид по F7: 0 обычный, 1 приглушённый, 2 скрытый
    -- строка под деньгами поменялась. label: код с подписью
    daily = function(label)
        if not hudInjected then return end
        evalanon(("%sif (window.executeCustomEvent) window.executeCustomEvent('event.customhud.dailyMoney', %.0f);"):format(label, dailyShown()))
    end,
    ready = function() return hudInjected and hudInj.state == "READY" end,
    status = getBridgeStatusSummary,
    debug = function(on)
        if on ~= nil then Logger.setDebugEnabled(on) end
        return Logger.isDebugEnabled()
    end,
    -- выключение блока: снять HUD со страницы, интерфейс Аризоны вернётся сам
    remove = function()
        evalcef([[(function () {
            ['__gtCosmoDispose', '__arizonaMenuDispose', '__arzStatsDispose', '__arzOnlineDispose', '__arizonaWidgetsDispose', '__arizonaRadarDispose', '__arizonaHudDispose'].forEach(function (n) {
                try { if (typeof window[n] === 'function') window[n](); } catch (e) {}
                window[n] = undefined;
            });
            if (window.__arzBottomLayerObserver) { try { window.__arzBottomLayerObserver.disconnect(); } catch (e) {} }
            ['my-custom-hud', 'my-custom-speedo', 'hud-editor-overlay', 'arz-hud-probe', 'arz-lite-style', 'arz-bottom-layers-style',
             'arizona-custom-widgets-css', 'arizona-radar-frame', 'arizona-vehicle-notice', 'arizona-hud-settings-menu',
             'arizona-hud-settings-menu-css'].forEach(function (id) { var n = document.getElementById(id); if (n) n.remove(); });
        })();]])
    end,
}
