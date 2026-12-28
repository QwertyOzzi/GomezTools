-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- ============================================================================
-- ArizonaHUD 3.0 — модуль учёта онлайна (перенос OnlineUA 1.2 от Zagomez)
-- Совместимость: Lua 5.1 / LuaJIT, MoonLoader x86, исходник в CP1251.
--
-- Что изменилось по сравнению с onl.lua:
--   * нет mimgui: интерфейс — раздел «Онлайн» в /hudmenu и баннер (cef/online.js);
--   * нет своих onSendPacket / evalcef: всё идёт через мост ArzBridge и evalanon HUD;
--   * обработчики пакетов и событий только кладут задачи в очередь, а отправка в чат,
--     в CEF и на сервер выполняется в собственном потоке модуля (защита от
--     реентерабельного вызова raknetEmul*, из-за которого раньше падала игра);
--   * данные лежат там же (moonloader\onlineUA), история из onl.lua сохраняется.
-- ============================================================================

local ffi = require('ffi')

local ArzOnline = {}
ArzOnline.__index = ArzOnline

local PUSH_HEARTBEAT_SEC = 30   -- плановая пересылка данных в CEF (между ними JS считает сам)
local PUSH_MIN_GAP_SEC   = 0.25 -- не чаще 4 раз в секунду
local SAVE_INTERVAL_SEC  = 60
local MAX_ACTIONS        = 16

-- ---------------------------------------------------------------------------
-- FFI: каждая декларация отдельно, потому что часть уже объявлена в !ArizonaHUD.lua
-- ---------------------------------------------------------------------------
local function cdef(s) pcall(ffi.cdef, s) end
cdef('typedef struct { unsigned int cbSize; unsigned long dwTime; } ARZON_LASTINPUTINFO;')
cdef('void* __stdcall GetForegroundWindow(void);')
cdef('unsigned long __stdcall GetWindowThreadProcessId(void* hWnd, unsigned long* lpdwProcessId);')
cdef('unsigned long __stdcall GetCurrentProcessId(void);')
cdef('int __stdcall GetLastInputInfo(ARZON_LASTINPUTINFO* plii);')
cdef('unsigned long __stdcall GetTickCount(void);')

local afkProbe = nil
do
    local ok = pcall(function()
        local lii = ffi.new('ARZON_LASTINPUTINFO')
        lii.cbSize = ffi.sizeof(lii)
        afkProbe = {
            pid = ffi.C.GetCurrentProcessId(),
            pidBuf = ffi.new('unsigned long[1]'),
            lii = lii
        }
    end)
    if not ok then afkProbe = nil end
end

-- AFK: окно игры не в фокусе ИЛИ нет ввода idleMin минут
local function isAfk(idleMin)
    if not afkProbe then return false end
    local ok, afk = pcall(function()
        local fg = ffi.C.GetForegroundWindow()
        if fg == nil then return true end
        ffi.C.GetWindowThreadProcessId(fg, afkProbe.pidBuf)
        if afkProbe.pidBuf[0] ~= afkProbe.pid then return true end
        if (idleMin or 0) > 0 and ffi.C.GetLastInputInfo(afkProbe.lii) ~= 0 then
            local idleMs = (ffi.C.GetTickCount() - afkProbe.lii.dwTime) % 4294967296
            if idleMs >= idleMin * 60000 then return true end
        end
        return false
    end)
    return ok and afk == true
end

-- ---------------------------------------------------------------------------
-- Утилиты
-- ---------------------------------------------------------------------------
local function ensureDir(p)
    if not doesDirectoryExist(p) then createDirectory(p) end
end

local function readJson(path)
    for _, p in ipairs({ path, path .. '.bak' }) do
        local f = io.open(p, 'r')
        if f then
            local s = f:read('*a'); f:close()
            local ok, t = pcall(decodeJson, s)
            if ok and type(t) == 'table' then return t end
        end
    end
    return nil
end

-- tmp -> старый файл в .bak -> rename (как в onl.lua)
local function writeJson(path, tbl)
    local ok, s = pcall(encodeJson, tbl)
    if not ok or type(s) ~= 'string' or #s == 0 then return false end
    local tmp = path .. '.tmp'
    local f = io.open(tmp, 'w')
    if not f then return false end
    local wok = f:write(s)
    f:close()
    if not wok then os.remove(tmp); return false end
    os.remove(path .. '.bak')
    os.rename(path, path .. '.bak')
    if not os.rename(tmp, path) then
        os.rename(path .. '.bak', path)
        os.remove(tmp)
        return false
    end
    return true
end

-- День сервера считается по МСК (UTC+3)
local function mskDate(t) return os.date('!%Y-%m-%d', (t or os.time()) + 3 * 3600) end
local function dayLabel(date) return date:sub(9, 10) .. '.' .. date:sub(6, 7) end

local function fmt(sec)
    sec = math.floor(sec or 0)
    return string.format('%d:%02d:%02d', math.floor(sec / 3600), math.floor(sec % 3600 / 60), sec % 60)
end

-- CP1251 -> UTF-8 (только кириллица; остальное заменяется на '?')
local function cp1251ToUtf8(s)
    if type(s) ~= 'string' then return '' end
    return (s:gsub('[\128-\255]', function(c)
        local b = c:byte()
        local cp
        if b >= 0xC0 then cp = 0x410 + (b - 0xC0)
        elseif b == 0xA8 then cp = 0x401
        elseif b == 0xB8 then cp = 0x451
        else return '?' end
        return string.char(0xC0 + math.floor(cp / 64), 0x80 + cp % 64)
    end))
end

-- UTF-8 -> CP1251 (для вывода в чат текста, пришедшего из CEF)
local function utf8ToCp1251(s)
    if type(s) ~= 'string' then return '' end
    -- Один проход: любая не-ASCII последовательность заменяется целиком
    return (s:gsub('[\128-\255][\128-\191]*', function(c)
        local b1 = c:byte(1)
        if #c == 2 and b1 >= 0xC0 and b1 < 0xE0 then
            local cp = (b1 - 0xC0) * 64 + (c:byte(2) - 0x80)
            if cp >= 0x410 and cp <= 0x44F then return string.char(0xC0 + cp - 0x410) end
            if cp == 0x401 then return '\168' end
            if cp == 0x451 then return '\184' end
        end
        return '?'
    end))
end

-- ---------------------------------------------------------------------------
-- JSON для CEF: только ASCII (не-ASCII -> \uXXXX), массивы помечаются явно
-- ---------------------------------------------------------------------------
local ARRAY_MT = {}
local function arr(t) return setmetatable(t or {}, ARRAY_MT) end

local function jsStr(s)
    s = tostring(s or '')
    if #s > 96 then s = s:sub(1, 96) end
    local out, i, n = {}, 1, #s
    while i <= n do
        local b = s:byte(i)
        local cp, len = b, 1
        if b >= 0xC2 and b < 0xE0 and i + 1 <= n then
            cp, len = (b - 0xC0) * 64 + (s:byte(i + 1) - 0x80), 2
        elseif b >= 0xE0 and b < 0xF0 and i + 2 <= n then
            cp, len = (b - 0xE0) * 4096 + (s:byte(i + 1) - 0x80) * 64 + (s:byte(i + 2) - 0x80), 3
        elseif b >= 0x80 then
            cp, len = 0x3F, 1
        end
        if cp < 0 or cp > 0xFFFF then cp = 0x3F end -- битая последовательность
        if cp == 34 then out[#out + 1] = '\\"'
        elseif cp == 92 then out[#out + 1] = '\\\\'
        elseif cp < 32 or cp >= 127 or cp == 39 or cp == 60 or cp == 62 then
            out[#out + 1] = string.format('\\u%04x', cp)
        else
            out[#out + 1] = string.char(cp)
        end
        i = i + len
    end
    return '"' .. table.concat(out) .. '"'
end

local function toJs(v)
    local t = type(v)
    if t == 'boolean' then return v and 'true' or 'false' end
    if t == 'number' then
        if v ~= v or v == math.huge or v == -math.huge then return '0' end
        if v == math.floor(v) and math.abs(v) < 1e15 then return string.format('%.0f', v) end
        return string.format('%.4f', v)
    end
    if t == 'string' then return jsStr(v) end
    if t == 'table' then
        local parts = {}
        if getmetatable(v) == ARRAY_MT then
            for i = 1, #v do parts[i] = toJs(v[i]) end
            return '[' .. table.concat(parts, ',') .. ']'
        end
        for k, val in pairs(v) do
            parts[#parts + 1] = jsStr(k) .. ':' .. toJs(val)
        end
        return '{' .. table.concat(parts, ',') .. '}'
    end
    return 'null'
end


-- ---------------------------------------------------------------------------
-- Настройки
-- ---------------------------------------------------------------------------
local DEFAULT_SETTINGS = {
    phoneSync     = false, -- синхронизация с /time: временно отключена (см. LOCKED_SETTINGS)
    chatNotify    = true,  -- сообщения в чат
    hideIdReply   = true,  -- скрывать ответ фонового /id
    idleMin       = 5,     -- AFK при бездействии N минут (0 = выкл)
    srvCountsAfk  = false, -- относится к синхронизации с /time: временно отключено
    bannerEnabled = true,  -- баннер онлайна на экране
    goalMin       = 180,   -- дневная цель в минутах (0 = без цели)
    bannerX       = -1,    -- позиция баннера в долях экрана (-1 = по умолчанию)
    bannerY       = -1,
}

-- Синхронизация с /time выключена: эти ключи не читаются из settings.json и не меняются из меню
local LOCKED_SETTINGS = { phoneSync = true, srvCountsAfk = true }

-- 'bool' | {min, max} (целое) | 'pos' (-1 или 0..1)
local SETTING_RULES = {
    chatNotify = 'bool', hideIdReply = 'bool', bannerEnabled = 'bool',
    idleMin = { 0, 30 }, goalMin = { 0, 720 },
    bannerX = 'pos', bannerY = 'pos',
}

local function normalizeSetting(key, value)
    if LOCKED_SETTINGS[key] then return nil end
    local rule = SETTING_RULES[key]
    if rule == nil then return nil end
    if rule == 'bool' then
        if type(value) == 'boolean' then return value end
        return nil
    end
    local n = tonumber(value)
    if not n or n ~= n then return nil end
    if rule == 'pos' then
        if n < 0 then return -1 end
        if n > 1 then n = 1 end
        return math.floor(n * 10000 + 0.5) / 10000
    end
    n = math.floor(n + 0.5)
    if n < rule[1] then n = rule[1] end
    if n > rule[2] then n = rule[2] end
    return n
end

local SESSION_SAVE_SEC  = 10   -- временный файл сессии (на случай вылета игры)
local UNSPAWN_CLOSE_SEC = 120  -- персонаж не заспавнен столько секунд подряд = вышел из аккаунта
local UID_FIRST_DELAY   = 10   -- секунд после авторизации до первого /id
local UID_RETRY_DELAYS  = { 30, 60, 120 } -- повторы проверки UID (последний повторяется)
local MAX_LIST          = 30   -- аккаунтов в списке

-- Файлы *.json в папке (lfs, иначе API MoonLoader)
local function listJsonFiles(dir)
    local out = {}
    local okL, lfs = pcall(require, 'lfs')
    if okL and type(lfs) == 'table' and type(lfs.dir) == 'function' then
        local ok = pcall(function()
            for name in lfs.dir(dir) do
                if type(name) == 'string' and name:match('%.json$') then out[#out + 1] = name end
            end
        end)
        if ok then table.sort(out); return out end
        out = {}
    end
    if type(findFirstFile) == 'function' then
        pcall(function()
            local h, name = findFirstFile(dir .. '\\*.json')
            while h and name do
                if name:match('%.json$') then out[#out + 1] = name end
                name = findNextFile(h)
            end
            if h then findClose(h) end
        end)
    end
    table.sort(out)
    return out
end


local function addDay(days, date, pc, afk)
    local d = days[date]
    if type(d) ~= 'table' then d = { pc = 0, afk = 0 }; days[date] = d end
    d.pc = (tonumber(d.pc) or 0) + pc
    d.afk = (tonumber(d.afk) or 0) + afk
end

local function sumDays(days)
    local n = 0
    for _, v in pairs(days or {}) do n = n + (tonumber(v.pc) or 0) end
    return n
end

local function freshSession()
    return {
        active = false, sid = nil,
        ip = nil, port = nil, nick = nil, myId = nil, key = nil, serverName = '',
        guessUid = nil,        -- UID из uid_cache на момент входа (может быть неверным)
        uid = nil,             -- UID, подтверждённый через /id
        confirmed = false, checkFails = 0, rtoken = 0,
        start = nil, lastTick = nil,
        days = {},             -- время этой сессии по дням: days[date] = {pc=, afk=}
        hold = {}, unspawned = 0, -- секунды без спавна (смерть): засчитываются, если персонаж вернулся
        dirty = false, lastFileSave = 0,
        uidWait = nil, foundUid = nil,
    }
end

-- ---------------------------------------------------------------------------
-- Экземпляр
-- ---------------------------------------------------------------------------
-- opts.chat(text)     — вывод в чат (CP1251)
-- opts.send(jsCode)   — выполнить JS в CEF; вернуть false, если HUD не загружен
-- opts.getTheme()     — текущая тема HUD (amethyst, blood, ...)
-- opts.log(level,msg) — лог
function ArzOnline.new(opts)
    opts = opts or {}
    local self = setmetatable({}, ArzOnline)
    self.chatFn = opts.chat or function() end
    self.sendFn = opts.send or function() return false end
    self.getTheme = opts.getTheme or function() return 'amethyst' end
    self.logFn = opts.log or function() end

    local root = getWorkingDirectory() .. '\\onlineUA'
    self.root = root
    self.accDir = root .. '\\accounts'
    self.settingsPath = root .. '\\settings.json'
    self.cachePath = root .. '\\uid_cache.json'
    self.sessionPath = root .. '\\session.json'
    self.pendDir = root .. '\\unconfirmed'   -- сессии, UID которых так и не проверен

    self.settings = {}
    for k, v in pairs(DEFAULT_SETTINGS) do self.settings[k] = v end
    self.goalOff = {}          -- ключ аккаунта (сервер|UID) -> true: норма не учитывается
    self.uidCache = {}
    self.accts = {}            -- путь файла -> данные аккаунта (только чтение, кроме commit)
    self.pend = {}             -- путь файла -> неподтверждённая сессия
    self.listCache = nil
    self.S = freshSession()
    self.sidSeq = 0

    self.passive = false       -- запущен старый onl.lua: не считаем время дважды
    self.started = false
    self.actions = {}
    self.lastSecond = 0
    self.lastAfk = false
    self.lastDate = nil
    self.lastTheme = nil
    self.needPush = true
    self.lastPush = 0
    self.lastPushClock = nil
    self.lastErrorAt = 0
    return self
end

function ArzOnline:chat(text)
    pcall(self.chatFn, '{66CCFF}[Онлайн]{FFFFFF} ' .. text)
end

function ArzOnline:log(level, text)
    pcall(self.logFn, level, text)
end

function ArzOnline:markPush()
    self.needPush = true
end

-- ---------------------------------------------------------------------------
-- Хранилище
-- ---------------------------------------------------------------------------
function ArzOnline:loadSettings()
    local t = readJson(self.settingsPath)
    if t then
        for k, v in pairs(t) do
            local norm = normalizeSetting(k, v)
            if norm ~= nil then self.settings[k] = norm end
        end
        if type(t.goalOff) == 'table' then
            for k, v in pairs(t.goalOff) do
                if type(k) == 'string' and v == true then self.goalOff[k] = true end
            end
        end
    end
    self.uidCache = readJson(self.cachePath) or {}
end

function ArzOnline:saveSettings()
    local out = {}
    for k, v in pairs(self.settings) do out[k] = v end
    out.goalOff = self.goalOff
    writeJson(self.settingsPath, out)
end

function ArzOnline:saveCache() writeJson(self.cachePath, self.uidCache) end

-- ---------------------------------------------------------------------------
-- Один сервер = один ключ, как бы ни подключались (по IP или по имени).
-- 1) название сервера «Arizona ... | Gilbert» -> arz_gilbert
-- 2) адрес вида gilbert.arizona-rp.com    -> arz_gilbert
-- 3) известные IP (видны в данных)         -> arz_gilbert / arz_vicecity
-- 4) иначе ip:порт
-- ---------------------------------------------------------------------------
local KNOWN_ARIZONA_IPS = {
    ['80.66.82.191'] = { 'gilbert', 'Gilbert' },
    ['80.66.82.147'] = { 'vicecity', 'Vice City' },
}

local function slug(s) return (tostring(s or ''):lower():gsub('[^%w]', '')) end

local function serverKeyOf(ip, port, nameUtf8)
    local name = tostring(nameUtf8 or '')
    if name:lower():find('arizona', 1, true) then
        local seg = name:match('^[^|]*|%s*([^|]+)')
        if seg then
            seg = seg:gsub('%b[]', ''):gsub('%b()', ''):gsub('^%s+', ''):gsub('%s+$', '')
            if slug(seg) ~= '' then return 'arz_' .. slug(seg), seg end
        end
    end
    local host = tostring(ip or ''):lower()
    local sub = host:match('^([%w%-]+)%.arizona%-rp%.com$')
    if sub and slug(sub) ~= '' then
        return 'arz_' .. slug(sub), sub:sub(1, 1):upper() .. sub:sub(2)
    end
    local known = KNOWN_ARIZONA_IPS[host]
    if known then return 'arz_' .. known[1], known[2] end
    local key = string.format('%s:%d', host, tonumber(port) or 0)
    return key, (name ~= '' and name or key)
end

-- Ник без префиксов вида [16] и без пробелов: только для показа и для uid_cache
local function cleanNick(nick)
    local n = tostring(nick or '')
    local prev
    repeat
        prev = n
        n = n:gsub('^%s+', ''):gsub('^%b[]', '')
    until n == prev
    return (n:gsub('%s', ''))
end

-- Ключ сервера записи (новые файлы хранят его в server, у старых выводим из адреса)
local function recServerKey(r)
    if type(r.server) == 'string' and r.server ~= '' then return r.server end
    return (serverKeyOf(r.ip, r.port, r.serverName))
end

function ArzOnline:accPath(srvKey, uid)
    return string.format('%s\\%s_%s.json', self.accDir, (tostring(srvKey):gsub('[^%w_%.%-]', '_')), (tostring(uid):gsub('[^%w_%.%-]', '_')))
end

local function accKey(srvKey, uid)
    return tostring(srvKey or '') .. '|' .. tostring(uid)
end

local function normalizeAcc(acc)
    acc.nicks = type(acc.nicks) == 'table' and acc.nicks or {}
    acc.days = type(acc.days) == 'table' and acc.days or {}
    acc.total = type(acc.total) == 'table' and acc.total or { pc = 0, afk = 0 }
    acc.total.pc = tonumber(acc.total.pc) or 0
    acc.total.afk = tonumber(acc.total.afk) or 0
    acc.sessions = type(acc.sessions) == 'table' and acc.sessions or {}
    return acc
end

-- Все аккаунты из папки accounts (только чтение)
function ArzOnline:loadAccounts()
    self.accts = {}
    for _, name in ipairs(listJsonFiles(self.accDir)) do
        local path = self.accDir .. '\\' .. name
        local acc = readJson(path)
        if type(acc) == 'table' and acc.uid ~= nil then
            self.accts[path] = normalizeAcc(acc)
        end
    end
    self.pend = {}
    for _, name in ipairs(listJsonFiles(self.pendDir)) do
        local path = self.pendDir .. '\\' .. name
        local rec = readJson(path)
        if type(rec) == 'table' and type(rec.days) == 'table' and rec.nick then self.pend[path] = rec end
    end
    self.listCache = nil
end

-- Неподтверждённые сессии этого ника на этом сервере -> подтверждённый аккаунт
function ArzOnline:settlePending(srvKey, nick, uid)
    local moved = 0
    for path, rec in pairs(self.pend) do
        if recServerKey(rec) == srvKey and rec.nick == nick then
            rec.uid, rec.confirmed = uid, true
            if self:commitSession(rec) then
                os.remove(path); os.remove(path .. '.bak')
                self.pend[path] = nil
                moved = moved + sumDays(rec.days)
            end
        end
    end
    return moved
end

-- ---------------------------------------------------------------------------
-- Сессия
-- ---------------------------------------------------------------------------
-- Снимок текущей сессии: в него же пишется временный файл session.json
function ArzOnline:sessionRecord()
    local S = self.S
    return {
        v = 2, sid = S.sid,
        ip = S.ip, port = S.port, nick = S.nick, serverName = S.serverName,
        server = S.srvKey,
        uid = S.uid, guessUid = S.guessUid, confirmed = S.confirmed == true,
        start = S.start, last = S.lastTick,
        days = S.days,
    }
end

function ArzOnline:saveSessionFile()
    local S = self.S
    if not S.active then return end
    S.lastFileSave = os.time()
    if writeJson(self.sessionPath, self:sessionRecord()) then S.dirty = false end
end

function ArzOnline:removeSessionFile()
    os.remove(self.sessionPath)
    os.remove(self.sessionPath .. '.bak')
    os.remove(self.sessionPath .. '.tmp')
end

-- Записать сессию в файл её аккаунта. Повторная запись той же сессии (sid) пропускается.
function ArzOnline:commitSession(rec)
    if type(rec) ~= 'table' or type(rec.days) ~= 'table' then return true end
    local total = sumDays(rec.days)
    if total <= 0 then return true end
    if not (rec.confirmed and rec.uid) then
        -- UID не проверен: в чужой аккаунт не пишем, держим отдельно до проверки
        local path = self.pendDir .. '\\' .. tostring(rec.sid or os.time()):gsub('[^%w_%[%]%.%-]', '_') .. '.json'
        if not writeJson(path, rec) then
            self:log('ERROR', 'Online: cannot write ' .. path)
            return false
        end
        self.pend[path] = rec
        self.listCache = nil
        return true
    end
    local uid = rec.uid
    local srvKey, srvLabel = recServerKey(rec), nil
    if not rec.server then srvKey, srvLabel = serverKeyOf(rec.ip, rec.port, rec.serverName) end
    local path = self:accPath(srvKey, uid)
    local acc = readJson(path)
    if type(acc) ~= 'table' then
        acc = { version = 2, uid = uid, server = srvKey, serverName = rec.serverName or srvLabel or '' }
    end
    acc.server = acc.server or srvKey
    acc.ip, acc.port = rec.ip, rec.port -- последний адрес подключения (справочно)
    normalizeAcc(acc)
    for _, s in ipairs(acc.sessions) do
        if rec.sid and s.sid == rec.sid then
            self.accts[path] = acc
            return true
        end
    end
    local afkSum = 0
    for date, v in pairs(rec.days) do
        local pc, afk = tonumber(v.pc) or 0, tonumber(v.afk) or 0
        addDay(acc.days, date, pc, afk)
        afkSum = afkSum + afk
    end
    acc.total.pc = acc.total.pc + total
    acc.total.afk = acc.total.afk + afkSum
    if rec.nick then acc.nicks[rec.nick] = true; acc.lastNick = rec.nick end
    if (acc.serverName or '') == '' and rec.serverName then acc.serverName = rec.serverName end
    if rec.start then acc.lastLogin = rec.start end
    if rec.last then acc.lastSeen = rec.last end
    acc.confirmed = true
    table.insert(acc.sessions, { s = rec.start, e = rec.last, d = total, sid = rec.sid })
    while #acc.sessions > 50 do table.remove(acc.sessions, 1) end
    if not writeJson(path, acc) then
        self:log('ERROR', 'Online: cannot write ' .. path)
        return false
    end
    self.accts[path] = acc
    self.listCache = nil
    return true
end

function ArzOnline:beginSession(t, ip, port, id, nick)
    self.sidSeq = self.sidSeq + 1
    local S = freshSession()
    S.active = true
    S.sid = string.format('%d_%d_%s', t, self.sidSeq, tostring(nick))
    S.ip, S.port, S.myId = ip, port, id
    S.rawNick, S.nick = nick, cleanNick(nick)
    local okName, name = pcall(sampGetCurrentServerName)
    local full = (okName and type(name) == 'string') and cp1251ToUtf8(name) or ''
    S.srvKey, S.serverName = serverKeyOf(ip, port, full)
    S.key = S.srvKey .. '|' .. S.nick
    S.guessUid = self.uidCache[S.key]
    S.start, S.lastTick = t, t
    self.S = S
    self.lastAfk = false
    self.listCache = nil
    self.needPush = true
    self:saveSessionFile()
    self:log('INFO', string.format('Online: session start %s (guess UID %s)', S.key, tostring(S.guessUid)))
    self:startUidResolver()
end

function ArzOnline:closeSession(reason)
    local S = self.S
    if not S.active then return end
    S.uidWait = nil
    local rec = self:sessionRecord()
    local ok = self:commitSession(rec)
    if ok then
        self:removeSessionFile()
    else
        -- оставляем session.json: при следующем запуске сессия будет дописана
        self:log('ERROR', 'Online: session commit failed, kept session.json')
    end
    self:log('INFO', string.format('Online: session end (%s) %s, %d s', tostring(reason), tostring(S.key), sumDays(S.days)))
    self.S = freshSession()
    self.lastAfk = false
    self.listCache = nil
    self.needPush = true
end

-- После вылета игры: дописать незакрытую сессию из session.json
function ArzOnline:recoverSession()
    local rec = readJson(self.sessionPath)
    if type(rec) == 'table' and rec.sid then
        local total = sumDays(rec.days)
        if self:commitSession(rec) then
            self:log('INFO', string.format('Online: recovered session %s, %d s', tostring(rec.sid), total))
            self:removeSessionFile()
            self.recovered = total
        end
    else
        self:removeSessionFile()
    end
end

-- Одна секунда игры (с учётом полуночи по МСК)
function ArzOnline:addSecond(days, t, afk)
    addDay(days, mskDate(t), 1, afk and 1 or 0)
end

-- ---------------------------------------------------------------------------
-- Старый onl.lua
-- ---------------------------------------------------------------------------
function ArzOnline:checkLegacy()
    if self.passive then return true end
    local ok, found = pcall(function() return script.find('OnlineUA') end)
    if ok and found then
        self.passive = true
        self.needPush = true
        self:chat('{FFCC00}Запущен старый onl.lua (OnlineUA). Учёт онлайна в HUD выключен, чтобы время не считалось дважды. Уберите onl.lua из moonloader и перезапустите игру.')
        self:log('WARN', 'Legacy OnlineUA script detected, HUD online tracker is passive')
        return true
    end
    return false
end

-- ---------------------------------------------------------------------------
-- Проверка UID через фоновый /id (повторяется, пока не получится)
-- ---------------------------------------------------------------------------
function ArzOnline:startUidResolver()
    local S0 = self.S
    S0.rtoken = (S0.rtoken or 0) + 1
    local sid, token = S0.sid, S0.rtoken
    local function alive()
        return self.S.sid == sid and self.S.rtoken == token and not self.S.confirmed
    end
    lua_thread.create(function()
        wait(UID_FIRST_DELAY * 1000)
        local fails = 0
        while alive() do
            while sampIsChatInputActive() or sampIsDialogActive() do
                wait(500)
                if not alive() then return end
            end
            local S = self.S
            S.foundUid = nil
            S.uidWait = { id = S.myId, nick = S.nick, deadline = os.clock() + 8 }
            sampSendChat('/id ' .. tostring(S.myId))
            while alive() and S.uidWait and os.clock() < S.uidWait.deadline do wait(200) end
            if not alive() then return end
            S.uidWait = nil
            if S.foundUid then
                self:confirmUid(S.foundUid)
                return
            end
            fails = fails + 1
            S.checkFails = fails
            self.needPush = true
            wait(UID_RETRY_DELAYS[math.min(fails, #UID_RETRY_DELAYS)] * 1000)
        end
    end)
end

function ArzOnline:confirmUid(uid)
    local S = self.S
    if not S.active then return end
    uid = tostring(uid)
    local guess = S.guessUid
    S.uid = uid
    S.confirmed = true
    S.checkFails = 0
    if self.uidCache[S.key] ~= uid then
        self.uidCache[S.key] = uid
        self:saveCache()
    end
    self:saveSessionFile()
    local moved = self:settlePending(S.srvKey, S.nick, uid)
    if moved > 0 then self:log('INFO', string.format('Online: %d s of unconfirmed sessions moved to UID %s', moved, uid)) end
    self.listCache = nil
    self.needPush = true
    if guess and guess ~= uid then
        self:log('WARN', string.format('Online: UID guess %s was wrong, real %s (%s)', guess, uid, tostring(S.key)))
        self:chat('Аккаунт уточнён: UID {00FF00}' .. uid .. '{FFFFFF}, время сессии записано на него.')
    elseif self.settings.chatNotify then
        self:chat('Аккаунт подтверждён, UID {00FF00}' .. uid)
    end
end

-- Вызывается из sampev.onServerMessage HUD. false = скрыть сообщение.
function ArzOnline:onServerMessage(color, text)
    local w = self.S.uidWait
    if not w or type(text) ~= 'string' then return nil end
    local clean = text:gsub('{%x%x%x%x%x%x}', '')
    local uid = clean:match('UID:%s*(%d+)')
    if not uid then return nil end
    local mine = false
    for id in clean:gmatch('%[(%d+)%]') do
        if tonumber(id) == w.id then mine = true end
    end
    -- ответ без [id] или с префиксом вида [16]: узнаём по нику целиком (без префикса)
    if not mine and w.nick and w.nick ~= '' then
        for word in clean:gmatch('[%w_%[%]%.]+') do
            if w.nick and cleanNick(word) == w.nick then mine = true end
        end
    end
    if mine then
        self.S.foundUid = uid
        self.S.uidWait = nil
        if self.settings.hideIdReply then return false end
    end
    return nil
end

-- Синхронизация с /time отключена: хуки оставлены, чтобы HUD мог их вызывать
function ArzOnline:onSendCommand(cmd) return nil end
function ArzOnline:handleSyncResult(data) return nil end

-- ---------------------------------------------------------------------------
-- Действия из меню (online_action). Только очередь — выполняются в потоке.
-- ---------------------------------------------------------------------------
function ArzOnline:queueAction(a)
    if type(a) ~= 'table' or type(a.action) ~= 'string' then return end
    if #self.actions >= MAX_ACTIONS then table.remove(self.actions, 1) end
    self.actions[#self.actions + 1] = a
end

function ArzOnline:handleAction(data)
    if type(data) ~= 'table' then return end
    local action = data.action
    if action == 'hello' then
        self.needPush = true
    elseif action == 'set' or action == 'banner_pos' or action == 'reset_banner' or action == 'goal' then
        self:queueAction({ action = action, key = data.key, value = data.value, x = data.x, y = data.y, on = data.on })
    end
end

function ArzOnline:setSetting(key, value, silent)
    local norm = normalizeSetting(key, value)
    if norm == nil then return false end
    if self.settings[key] == norm then return true end
    self.settings[key] = norm
    if not silent then self:saveSettings() end
    self.needPush = true
    return true
end

function ArzOnline:setGoalEnabled(key, on)
    if type(key) ~= 'string' or #key == 0 or #key > 200 then return false end
    local off = (on == false) or nil
    if self.goalOff[key] == off then return true end
    self.goalOff[key] = off
    self:saveSettings()
    self.listCache = nil
    self.needPush = true
    return true
end

function ArzOnline:processAction(a)
    local act = a.action
    if act == 'set' then
        if type(a.key) == 'string' then self:setSetting(a.key, a.value) end
    elseif act == 'goal' then
        self:setGoalEnabled(a.key, a.on)
    elseif act == 'banner_pos' then
        local okX = self:setSetting('bannerX', a.x, true)
        local okY = self:setSetting('bannerY', a.y, true)
        if okX or okY then self:saveSettings() end
    elseif act == 'reset_banner' then
        self:setSetting('bannerX', -1, true)
        self:setSetting('bannerY', -1, true)
        self:saveSettings()
        self.needPush = true
    end
end

-- ---------------------------------------------------------------------------
-- Данные для CEF
-- ---------------------------------------------------------------------------
local function lastLoginOf(acc)
    if tonumber(acc.lastLogin) then return tonumber(acc.lastLogin) end
    local best = 0
    for _, s in ipairs(acc.sessions or {}) do
        local v = tonumber(s.s) or 0
        if v > best then best = v end
    end
    if best > 0 then return best end
    local lastDate = nil
    for date, v in pairs(acc.days or {}) do
        if type(date) == 'string' and (tonumber(v.pc) or 0) > 0 and (not lastDate or date > lastDate) then lastDate = date end
    end
    if lastDate then
        local y, m, d = lastDate:match('^(%d+)-(%d+)-(%d+)$')
        if y then return os.time({ year = tonumber(y), month = tonumber(m), day = tonumber(d), hour = 9 }) end
    end
    return 0
end

-- Статистика аккаунта: данные файла + (для текущего) несохранённая сессия
function ArzOnline:accStats(acc, extra, t)
    local today = mskDate(t)
    local function day(date)
        local pc, afk = 0, 0
        local d = acc and acc.days and acc.days[date]
        if type(d) == 'table' then pc, afk = tonumber(d.pc) or 0, tonumber(d.afk) or 0 end
        local e = extra and extra[date]
        if e then pc, afk = pc + (e.pc or 0), afk + (e.afk or 0) end
        return pc, afk
    end
    local week, weekPc = arr(), 0
    for i = 6, 0, -1 do
        local date = mskDate(t - i * 86400)
        local pc = day(date)
        weekPc = weekPc + pc
        week[#week + 1] = { d = dayLabel(date), pc = pc, today = (i == 0) }
    end
    local month, monthPc = today:sub(1, 7), 0
    local seen = {}
    for date in pairs((acc and acc.days) or {}) do
        if type(date) == 'string' and date:sub(1, 7) == month then seen[date] = true end
    end
    for date in pairs(extra or {}) do
        if date:sub(1, 7) == month then seen[date] = true end
    end
    for date in pairs(seen) do monthPc = monthPc + day(date) end
    local tpc, tafk = day(today)
    local totalPc = ((acc and acc.total and tonumber(acc.total.pc)) or 0) + sumDays(extra)
    return {
        today = { date = dayLabel(today), pc = tpc, afk = tafk },
        week = week, weekPc = weekPc, monthPc = monthPc, totalPc = totalPc,
    }
end

function ArzOnline:currentTarget()
    local S = self.S
    if not S.active then return nil end
    local uid = (S.confirmed and S.uid) or S.guessUid
    if not uid then return nil end
    local path = self:accPath(S.srvKey, uid)
    return uid, path, self.accts[path]
end

local function serverLabel(acc, fallbackIp, fallbackPort)
    if acc and type(acc.serverName) == 'string' and acc.serverName ~= '' then
        if not acc.server then return (select(2, serverKeyOf(acc.ip, acc.port, acc.serverName))) end
        return acc.serverName
    end
    local ip = (acc and acc.ip) or fallbackIp or ''
    local port = (acc and acc.port) or fallbackPort
    return port and (tostring(ip) .. ':' .. tostring(port)) or tostring(ip)
end

local function lastLabel(ts, t)
    if not ts or ts <= 0 then return '', false end
    local date = mskDate(ts)
    return dayLabel(date), date == mskDate(t)
end

function ArzOnline:entryFor(acc, path, t)
    local uid = tostring(acc.uid)
    local key = accKey(recServerKey(acc), uid)
    local st = self:accStats(acc, nil, t)
    local last = lastLoginOf(acc)
    local lbl, isToday = lastLabel(last, t)
    st.key = key
    st.nick = tostring(acc.lastNick or '?')
    st.server = serverLabel(acc)
    st.uid = uid:match('^nick_') and '' or uid
    st.unconfirmed = uid:match('^nick_') ~= nil
    st.current = false
    st.goalOn = not self.goalOff[key]
    st.last, st.lastToday, st.lastTs = lbl, isToday, last
    return st
end

-- Список аккаунтов: текущий первым, остальные по дате последнего входа
function ArzOnline:accountList(t, current)
    local today = mskDate(t)
    local curPath = current and current.path
    if not self.listCache or self.listCache.date ~= today or self.listCache.curPath ~= curPath then
        -- неподтверждённые сессии: одна строка на ник+сервер
        local groups, S = {}, self.S
        for _, rec in pairs(self.pend) do
            local gk = accKey(recServerKey(rec), 'nick_' .. tostring(rec.nick))
            local g = groups[gk]
            if not g then
                g = { srvKey = recServerKey(rec), ip = rec.ip, port = rec.port, nick = rec.nick, serverName = rec.serverName, days = {}, last = 0 }
                groups[gk] = g
            end
            for date, v in pairs(rec.days) do addDay(g.days, date, tonumber(v.pc) or 0, tonumber(v.afk) or 0) end
            g.last = math.max(g.last, tonumber(rec.start) or 0)
        end
        local others = {}
        for path, acc in pairs(self.accts) do
            if path ~= curPath then
                local e = self:entryFor(acc, path, t)
                if groups[e.key] then -- старый файл nick_ того же ника: показать вместе
                    local g = groups[e.key]
                    groups[e.key] = nil
                    local st = self:accStats(acc, g.days, t)
                    for k, v in pairs(st) do e[k] = v end
                end
                others[#others + 1] = e
            end
        end
        for gk, g in pairs(groups) do
            -- текущая неподтверждённая сессия того же ника уже показана первой строкой
            local isCur = S.active and not S.confirmed and S.srvKey == g.srvKey and S.nick == g.nick
            if not isCur then
                local e = self:accStats(nil, g.days, t)
                local lbl, isToday = lastLabel(g.last, t)
                e.key, e.nick, e.uid, e.unconfirmed, e.current = gk, tostring(g.nick), '', true, false
                e.server = (g.serverName and g.serverName ~= '' and g.serverName) or serverLabel(nil, g.ip, g.port)
                e.goalOn = not self.goalOff[gk]
                e.last, e.lastToday, e.lastTs = lbl, isToday, g.last
                others[#others + 1] = e
            end
        end
        table.sort(others, function(a, b)
            if a.lastTs ~= b.lastTs then return a.lastTs > b.lastTs end
            return a.key < b.key
        end)
        self.listCache = { date = today, curPath = curPath, others = others }
    end
    local list = arr()
    if current then list[1] = current.entry end
    for _, e in ipairs(self.listCache.others) do
        if #list >= MAX_LIST then break end
        list[#list + 1] = e
    end
    return list
end

function ArzOnline:buildSnapshot()
    local t = os.time()
    local S = self.S
    local current = nil
    if S.active then
        local uid, path, acc = self:currentTarget()
        local extra = S.days
        if not S.confirmed then -- плюс прошлые неподтверждённые сессии этого ника
            extra = {}
            for date, v in pairs(S.days) do addDay(extra, date, v.pc, v.afk) end
            for _, rec in pairs(self.pend) do
                if recServerKey(rec) == S.srvKey and rec.nick == S.nick then
                    for date, v in pairs(rec.days) do addDay(extra, date, tonumber(v.pc) or 0, tonumber(v.afk) or 0) end
                end
            end
        end
        local st = self:accStats(acc, extra, t)
        local key = accKey(S.srvKey, uid or ('nick_' .. tostring(S.nick)))
        local lbl, isToday = lastLabel(S.start, t)
        st.key = key
        st.nick = tostring(S.nick or '')
        st.server = (S.serverName ~= '' and S.serverName) or serverLabel(acc, S.ip, S.port)
        st.uid = S.confirmed and S.uid or ''
        st.unconfirmed = not S.confirmed
        st.current = true
        st.goalOn = not self.goalOff[key]
        st.last, st.lastToday, st.lastTs = lbl, isToday, S.start
        current = { path = path, entry = st }
    end
    local cur = current and current.entry
    local empty = self:accStats(nil, nil, t)
    local base = cur or empty
    local st = self.settings
    return {
        v = 2,
        online = S.active,
        counting = S.active and not self.passive and S.unspawned == 0,
        passive = self.passive,
        afk = self.lastAfk == true,
        nick = S.nick or '',
        server = cur and cur.server or '',
        uid = cur and cur.uid or '',
        confirmed = S.confirmed == true,
        checking = S.active and not S.confirmed,
        checkFails = S.checkFails or 0,
        accKey = cur and cur.key or '',
        goalOn = (cur == nil) or cur.goalOn,
        today = base.today,
        week = base.week,
        weekPc = base.weekPc, monthPc = base.monthPc, totalPc = base.totalPc,
        accounts = self:accountList(t, current),
        syncLocked = true,
        theme = tostring(self.getTheme() or 'amethyst'),
        settings = {
            phoneSync = false, srvCountsAfk = false,
            chatNotify = st.chatNotify, hideIdReply = st.hideIdReply,
            idleMin = st.idleMin, bannerEnabled = st.bannerEnabled,
            goalMin = st.goalMin, bannerX = st.bannerX, bannerY = st.bannerY,
        },
    }
end

function ArzOnline:pushNow()
    local clk = os.clock()
    if self.lastPushClock and (clk - self.lastPushClock) < PUSH_MIN_GAP_SEC then return end
    self.lastPushClock = clk
    self.needPush = false
    local ok, js = pcall(function() return toJs(self:buildSnapshot()) end)
    if not ok then
        self:log('ERROR', 'Online snapshot build failed: ' .. tostring(js))
        self.lastPush = os.time()
        return
    end
    if self.sendFn('if(window.__arzOnline){window.__arzOnline.update(' .. js .. ');}') then
        self.lastPush = os.time()
    else
        -- HUD ещё не в CEF: повтор примерно через 5 секунд
        self.lastPush = os.time() - PUSH_HEARTBEAT_SEC + 5
    end
end

-- ---------------------------------------------------------------------------
-- Основной цикл
-- ---------------------------------------------------------------------------
-- Авторизация = подключены к серверу (gamestate 3) и локальный персонаж заспавнен.
-- Конец сессии: отключение/реконнект (gamestate ~= 3), смена адреса сервера,
-- смена ника или ID игрока, 2 минуты без спавна, выгрузка скрипта.
function ArzOnline:secondTick(t)
    if sampGetGamestate() ~= 3 then
        if self.S.active then self:closeSession('disconnect') end
    else
        local spawned = sampIsLocalPlayerSpawned()
        local okId, id = sampGetPlayerIdByCharHandle(PLAYER_PED)
        local nick = okId and sampGetPlayerNickname(id) or nil
        if self.S.active then
            local ip, port = sampGetCurrentServerAddress()
            if ip ~= self.S.ip or port ~= self.S.port then
                self:closeSession('server')
            elseif okId and (id ~= self.S.myId or nick ~= self.S.rawNick) then
                self:closeSession('account')
            end
        end
        local S = self.S
        if S.active then
            local dt = t - S.lastTick
            S.lastTick = t
            if dt > 0 and dt <= 5 then
                local afk = isAfk(self.settings.idleMin)
                if spawned then
                    -- вернулся после смерти: секунды без спавна засчитываются
                    if S.unspawned > 0 then
                        for date, v in pairs(S.hold) do addDay(S.days, date, v.pc, v.afk) end
                        S.hold, S.unspawned = {}, 0
                        self.needPush = true
                    end
                    for i = dt - 1, 0, -1 do self:addSecond(S.days, t - i, afk) end
                else
                    if S.unspawned == 0 then self.needPush = true end
                    for i = dt - 1, 0, -1 do self:addSecond(S.hold, t - i, afk) end
                    S.unspawned = S.unspawned + dt
                end
                S.dirty = true
                if afk ~= self.lastAfk then
                    self.lastAfk = afk
                    self.needPush = true
                end
            end
            if S.unspawned >= UNSPAWN_CLOSE_SEC then
                S.hold = {} -- экран входа/выбора: эти секунды не игра
                self:closeSession('unspawned')
            elseif S.dirty and t - S.lastFileSave >= SESSION_SAVE_SEC then
                self:saveSessionFile()
            end
        elseif spawned and okId and nick and not self:checkLegacy() then
            local ip, port = sampGetCurrentServerAddress()
            self:beginSession(t, ip, port, id, nick)
        end
    end

    local today = mskDate(t)
    if today ~= self.lastDate then
        self.lastDate = today
        self.needPush = true
    end
    local theme = self.getTheme()
    if theme ~= self.lastTheme then
        self.lastTheme = theme
        self.needPush = true
    end
    if t - self.lastPush >= PUSH_HEARTBEAT_SEC then self.needPush = true end
end

function ArzOnline:update()
    while #self.actions > 0 do
        local a = table.remove(self.actions, 1)
        self:processAction(a)
    end
    local t = os.time()
    if t ~= self.lastSecond then
        self.lastSecond = t
        self:secondTick(t)
    end
    if self.needPush then self:pushNow() end
end

function ArzOnline:start()
    if self.started then return end
    self.started = true
    ensureDir(self.root)
    ensureDir(self.accDir)
    ensureDir(self.pendDir)
    self:loadSettings()
    self:recoverSession()
    self:loadAccounts()
    lua_thread.create(function()
        while true do
            wait(100)
            local ok, err = pcall(self.update, self)
            if not ok and os.time() - self.lastErrorAt >= 10 then
                self.lastErrorAt = os.time()
                self:log('ERROR', 'Online tracker error: ' .. tostring(err))
            end
        end
    end)
end

-- Выгрузка скрипта (закрытие игры, перезагрузка скриптов): сессия закрывается
function ArzOnline:shutdown()
    self:closeSession('shutdown')
end

-- ---------------------------------------------------------------------------
-- Команда /onl. Возвращает 'menu', если HUD должен открыть меню на вкладке.
-- ---------------------------------------------------------------------------
function ArzOnline:printSummary()
    local snap = self:buildSnapshot()
    local d = snap.today
    self:chat(string.format('Сегодня: {00E5FF}%s{FFFFFF} (активно %s, AFK %s)%s',
        fmt(d.pc), fmt(d.pc - d.afk), fmt(d.afk), (snap.online and not snap.confirmed) and ' {FFCC00}аккаунт не подтверждён' or ''))
    self:chat(string.format('Неделя: %s | Месяц: %s | Всего: %s',
        fmt(snap.weekPc), fmt(snap.monthPc), fmt(snap.totalPc)))
end

function ArzOnline:command(arg)
    arg = tostring(arg or ''):lower():gsub('^%s+', ''):gsub('%s+$', '')
    if self.passive and arg ~= '' then
        self:chat('{FFCC00}Учёт выключен: запущен старый onl.lua.')
        return nil
    end
    if arg == 'sync' then
        self:chat('{FFCC00}Синхронизация с /time временно отключена.')
    elseif arg == 'uid' then
        local S = self.S
        if S.active then
            self.uidCache[S.key] = nil
            self:saveCache()
            S.uid, S.guessUid, S.confirmed = nil, nil, false
            self.listCache = nil
            self.needPush = true
            self:startUidResolver()
            self:chat('UID будет определён заново.')
        else
            self:chat('{FF6666}Вы не на сервере.')
        end
    elseif arg == 'banner' then
        self:setSetting('bannerEnabled', not self.settings.bannerEnabled)
        self:chat('Баннер онлайна ' .. (self.settings.bannerEnabled and '{00FF00}включён' or '{FF6666}выключен'))
    elseif arg == 'stats' then
        self:printSummary()
    elseif arg == '' then
        return 'menu'
    else
        self:chat('Команды: /onl — меню, /onl stats, /onl banner, /onl uid')
    end
    return nil
end

ArzOnline._test = { serverKeyOf = serverKeyOf, cleanNick = cleanNick, toJs = toJs, cp1251ToUtf8 = cp1251ToUtf8, utf8ToCp1251 = utf8ToCp1251, normalizeSetting = normalizeSetting, mskDate = mskDate }

return ArzOnline
