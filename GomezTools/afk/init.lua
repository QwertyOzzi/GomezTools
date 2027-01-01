-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Блок «Анти-АФК»: сам включается и выключается в зависимости от аккаунта.
-- Идея и команды: ArzAntiAFK 1.0 от zukan, blast.hk/threads/260183 (код написан заново).
--   /gomez afk on | off   включить или выключить вручную (до перезахода на сервер)
--   /gomez afk auto       вернуть выбор по аккаунту
--   /gomez afk status     какой аккаунт определён и что сейчас включено
local G = ...
local U, ui = G.util, G.ui
local ffi = require 'ffi'
local memory = require 'memory'

-- Настройки при первом запуске. Аккаунты добавляют в меню: { nick, uid, server, address, on },
-- uid = 0 значит, что скрипт сам узнает UID при первом входе и запомнит его.
local DEFAULTS = {
    accounts = {},
    others = false, -- что делать на аккаунтах, которых нет в списке
    report = true,  -- показывать в блоке при входе, что включено
}

------------------------------------------------------------ чем переключаем

-- Лаунчер Arizona: в его vorbisFile.dll есть готовый переключатель.
ffi.cdef [[
    void setAntiAfk(bool enabled);
    bool isAntiAfk(void);
]]

local function arizonaEngine()
    local loaded, dll = pcall(ffi.load, 'vorbisFile.dll')
    if not loaded then return end

    local function has(name)
        return (pcall(function() return dll[name] end))
    end
    if not has('setAntiAfk') then return end

    local canRead = has('isAntiAfk')
    local last
    local engine = { title = 'переключатель лаунчера Arizona' }

    function engine.set(on)
        dll.setAntiAfk(on)
        last = on
    end

    function engine.get()
        if canRead then return dll.isAntiAfk() end
        return last
    end

    return engine
end

-- Обычный SA-MP: патчим в памяти GTA SA 1.0 US проверки "окно неактивно".
-- Байты сначала сверяются: если exe другой, скрипт ничего не трогает.
local PAUSE_PATCHES = {
    { addr = 0x747FB6, orig = '00',           new = '01' },
    { addr = 0x74805A, orig = '00',           new = '01' },
    { addr = 0x53EA88, orig = '0F847B010000', new = '909090909090' },
}
-- Вызов SetCursorPos, который тянет курсор в центр экрана
local CURSOR_PATCH = { addr = 0x74542B, orig = '5051FF1500838500', new = '9090909090909090' }

local function readHex(patch)
    local out = {}
    for i = 0, #patch.orig / 2 - 1 do
        out[#out + 1] = ('%02X'):format(memory.getuint8(patch.addr + i, true))
    end
    return table.concat(out)
end

local function isPatched(patch) return readHex(patch) == patch.new end

local function isKnown(patch)
    local bytes = readHex(patch)
    return bytes == patch.orig or bytes == patch.new
end

local function applyPatch(patch, on)
    local addr = patch.addr
    for byte in (on and patch.new or patch.orig):gmatch('%x%x') do
        memory.setuint8(addr, tonumber(byte, 16), true)
        addr = addr + 1
    end
end

local function gtaEngine()
    for _, patch in ipairs(PAUSE_PATCHES) do
        if not isKnown(patch) then return end
    end

    local engine = { title = 'обычный SA-MP, правки в памяти игры' }

    function engine.set(on)
        for _, patch in ipairs(PAUSE_PATCHES) do applyPatch(patch, on) end
    end

    function engine.get()
        for _, patch in ipairs(PAUSE_PATCHES) do
            if not isPatched(patch) then return false end
        end
        return true
    end

    -- Курсор отпускаем, только пока окно неактивно: в игре он должен держаться в окне
    if isKnown(CURSOR_PATCH) then
        function engine.freeCursor(on)
            if isPatched(CURSOR_PATCH) ~= on then applyPatch(CURSOR_PATCH, on) end
        end
    end

    return engine
end

--------------------------------------------------------------------- аккаунт

-- Прежний ArzAntiAFK запоминал только ник и UID, а где включать, было в тексте скрипта: переносим выключенными.
G.legacy.import('afk', 'анти-АФК', function()
    local old = G.legacy.ini('config\\ArzAntiAFK.ini')
    if not old then return end
    local result = U.copy(DEFAULTS)
    for nick, uid in pairs(old.uid or {}) do
        result.accounts[#result.accounts + 1] = { nick = tostring(nick), uid = tonumber(uid) or 0, server = '', on = false }
    end
    return result
end)

local cfg = G.store.section('afk')
for key, value in pairs(DEFAULTS) do if cfg[key] == nil then cfg[key] = U.copy(value) end end

local engine    -- чем переключаем, false если этот клиент не поддерживается
local initial   -- что было включено до запуска скрипта
local manual    -- выбор руками до перезахода: true, false или nil
local rule      -- строка списка для текущего аккаунта
local known     -- текущий ник уже определён
local wanted    -- нужное состояние; nil, пока аккаунт неизвестен

local account = G.account
local function say(text, kind) G.chat.say(text, 'Анти-АФК', kind) end

-- Включить можно всегда, а выключать на свёрнутой игре нельзя: она встанет на паузу, и после возврата в неё картинка
-- так и останется стоять до перезапуска. Поэтому ждём, пока игра снова на экране.
local function switch(on)
    if on or G.win.front() then engine.set(on) end
end

-- Один и тот же ник на другом сервере другой аккаунт, поэтому сервер тоже сверяем.
local here = account.sameServer

local function byNick(nick)
    for _, item in ipairs(cfg.accounts) do if item.nick == nick and here(item) then return item end end
end

local function byUid(uid)
    for _, item in ipairs(cfg.accounts) do if item.uid == uid and here(item) then return item end end
end

local function decide()
    if manual ~= nil then
        wanted = manual
    elseif known then
        if rule then wanted = rule.on else wanted = cfg.others end
    end
end

local function report()
    if not known then return say('аккаунт ещё не определён', 'info') end
    local text = ('%s (UID %s): %s'):format(account.nick, account.uid or 'неизвестен',
        wanted and '{5BBE7A}включён{FFFFFF}' or '{FF6B6B}выключен{FFFFFF}')
    if manual ~= nil then
        text = text .. ', вручную до перезахода'
    elseif not rule then
        text = text .. ', аккаунта нет в списке'
    end
    say(text, wanted and 'on' or 'off')
end

-- Сразу после подключения решаем по нику, чтобы не ждать спавна.
account.on('afk', 'join', function()
    known = true
    rule = byNick(account.nick)
    if not rule and account.uid then rule = byUid(account.uid) end
    decide()
end)

-- UID главнее ника: сменился ник, правило останется; чужой UID под тем же ником не сработает.
account.on('afk', 'uid', function(uid)
    if uid then
        local mine, named = byUid(uid), byNick(account.nick)
        if not mine and named and (named.uid or 0) == 0 then mine = named end
        local server = account.server ~= '' and account.server or mine and mine.server -- имя может прийти позже
        if mine and (mine.uid ~= uid or mine.nick ~= account.nick or mine.server ~= server) then
            mine.uid, mine.nick, mine.server, mine.address = uid, account.nick, server, account.address
            G.store.save()
        end
        rule = mine
    end
    decide()
    -- при входе об этом говорит общий блок; если UID пришёл позже него и что-то поменял, скажем сами
    local told = G.hello.told.afk
    if cfg.report and not G.hello.pending and told and told ~= (wanted and 'on' or 'off') then report() end
end)

-- Перезаход: режим не трогаем, пока не узнаем новый ник.
account.on('afk', 'leave', function() known, rule, manual = false, nil, nil end)

local function choose(mode)
    return function()
        if not engine then return say('этот клиент не поддерживается, скрипт ничего не менял', 'err') end
        manual = mode
        decide()
        report()
    end
end

------------------------------------------------------------------------ меню

local typed, problem = '', nil

local function addAccount(nick)
    if not nick:find('^[%w_%.%[%]%(%)%$=]+$') or #nick < 3 or #nick > 24 then
        problem = 'В нике только латиница, цифры и _, от 3 до 24 символов'
        return
    end
    for _, item in ipairs(cfg.accounts) do
        if item.nick == nick and (item.server or '') == '' then problem = 'Этот аккаунт уже в списке' return end
    end
    problem, typed = nil, ''
    local mine = nick == account.nick and account.online
    local item = { nick = nick, uid = mine and account.uid or 0, on = true,
        server = mine and account.server or '', address = mine and account.address or nil }
    table.insert(cfg.accounts, item)
    if mine then rule = item; decide() end
    if not mine or not account.uid then account.needUid() end
    G.store.save()
end

local function draw()
    local S = ui.S
    ui.gap(16)
    if engine == false then
        ui.card('Этот клиент не поддерживается: нет ни переключателя лаунчера, ни знакомого gta_sa.exe. Скрипт ничего не менял.', 'err')
        return
    end
    ui.row('Анти-АФК сейчас ' .. (wanted and 'включён' or 'выключен'), engine and 'Способ: ' .. engine.title or 'Определяю клиент',
        260 * S, 28 * S, function(x, y, w)
        local mode = manual == nil and 'auto' or manual and 'on' or 'off'
        local picked = ui.choiceAt('##afkmode', x, y, { { 'auto', 'По аккаунту' }, { 'on', 'Вкл' }, { 'off', 'Выкл' } }, mode, w)
        if picked then
            if picked == 'auto' then manual = nil else manual = picked == 'on' end
            decide()
        end
    end)
    ui.note('Ручной выбор действует до перезахода на сервер.')

    ui.section('Аккаунты')
    local drop
    if #cfg.accounts == 0 then ui.note('Пока пусто. Добавь ник, и на нём анти-АФК будет включаться сам.') end
    for i, item in ipairs(cfg.accounts) do
        local place = item.server ~= '' and item.server or 'любой сервер'
        local hint = (item.uid or 0) ~= 0 and ('UID %d, %s'):format(item.uid, place) or 'UID узнаю при входе'
        if item == rule then hint = hint .. ' · сейчас в игре' end
        ui.row(item.nick, hint, 76 * S, 28 * S, function(x, y)
            if ui.switchAt('##account' .. i, x, y + 5 * S, item.on) then
                item.on = not item.on
                decide()
                G.store.save()
            end
            if ui.iconAt('##drop' .. i, x + 48 * S, y, 'close', 'ghost') then drop = i end
            ui.tip('Убрать из списка')
        end)
    end
    if drop then
        if cfg.accounts[drop] == rule then rule = nil end
        table.remove(cfg.accounts, drop)
        decide()
        G.store.save()
    end

    ui.row('Добавить аккаунт', problem or 'Ник как в игре, UID подтянется сам', 268 * S, 28 * S, function(x, y, w)
        local text, entered = ui.inputAt('##addaccount', x, y, w - 100 * S, typed, { hint = account.nick or 'Nick_Name', max = 24, enter = true })
        if text then typed, problem = text, nil end
        if ui.buttonAt('##addaccountbutton', x + w - 92 * S, y, 92 * S, 'Добавить') or entered then
            addAccount(typed ~= '' and U.trim(typed) or account.nick or '')
        end
    end, problem and 'err' or nil)

    ui.section('Остальное')
    if ui.bool('Включать на аккаунтах не из списка', nil, cfg, 'others') then decide() end
    ui.bool('Показывать при входе', 'В блоке после авторизации: включён анти-АФК на этом аккаунте или нет', cfg, 'report')
end

------------------------------------------------------------------------- блок

-- Строка в блоке при входе. Ждём UID: он главнее ника и может поменять решение.
local function status()
    if engine == false then return { name = 'Анти-АФК', text = 'не работает с этим клиентом', state = 'bad' } end
    if not cfg.report then return end
    local text = wanted and 'включён' or 'выключен'
    if known and manual == nil and not rule then text = text .. ', ника нет в списке' end
    return { name = 'Анти-АФК', text = text, state = wanted and 'on' or 'off', wait = not known or not (account.uid or account.gaveUp) }
end

return {
    title    = 'Анти-АФК',
    about    = 'Включается сам на нужных аккаунтах',
    interval = 0.2,
    pages    = { { id = 'main', title = 'Анти-АФК', draw = draw } },
    words    = { on = choose(true), off = choose(false), auto = choose(nil), status = function() report() end },
    usage    = 'on, off, auto, status',
    status   = status,
    -- работает ли игра свёрнутой прямо сейчас: спрашиваем саму игру, а не настройку
    awake    = function() return engine ~= nil and engine ~= false and engine.get() == true end,

    start = function()
        engine = arizonaEngine() or gtaEngine() or false
        if not engine then
            if not G.hello.pending then say('этот клиент не поддерживается, скрипт ничего не менял', 'err') end
            return
        end
        initial = engine.get()
        if cfg.kept then initial, cfg.kept = false, nil G.store.save() end -- прошлый запуск оставил включённым
        account.needUid()
        if account.online then
            known = true
            rule = account.uid and byUid(account.uid) or byNick(account.nick)
            decide()
        end
    end,

    tick = function()
        if not engine then return end
        -- держим нужное состояние, даже если его сбросили извне
        if wanted ~= nil and engine.get() ~= wanted then switch(wanted) end
        if engine.freeCursor then engine.freeCursor(wanted == true and not G.win.front()) end
    end,

    -- при остановке возвращаем всё как было
    stop = function(quit)
        if quit or not engine then return end
        if engine.get() and not initial and not G.win.front() then -- тулс перезагружают на свёрнутой игре
            cfg.kept = true
            G.store.save()
        else
            if engine.freeCursor then engine.freeCursor(false) end
            if initial ~= nil then switch(initial) end
        end
        wanted, manual = nil, nil
    end,
}
