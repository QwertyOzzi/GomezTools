-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Кто сейчас в игре: ник, id, сервер, UID. Определяется один раз за заход и отдаётся всем
-- блокам, поэтому /id сервер видит один раз, сколько бы блоков ни спрашивали UID.
local G = ...
local U = G.util

local account = { online = false, session = 0 }
local listeners = { join = {}, leave = {}, spawn = {}, uid = {} }

local ASK_DELAY, ASK_RETRY, ASK_TRIES = 4, 6, 3 -- пауза после спавна, между попытками, попыток

function account.on(id, event, fn) table.insert(listeners[event], { id = id, fn = fn }) end

local function tell(event, ...)
    for _, item in ipairs(listeners[event]) do
        if G.events.alive(item.id) then G.events.guard(item.id, 'account ' .. event, item.fn, ...) end
    end
end

local function me()
    local ok, id = sampGetPlayerIdByCharHandle(PLAYER_PED)
    if ok then return id, sampGetPlayerNickname(id) end
end

-- 'Arizona RP | Gilbert | ...' -> 'Gilbert'. Пусто, пока настоящего названия нет: сразу после входа
-- там 'SA-MP', а во время перезапуска сервера 'Arizona RP | Server ...'.
local function shortName(full)
    local name = U.trim(full:match('^[^|]*|%s*([^|]-)%s*|') or full:match('^[^|]*|%s*([^|]-)%s*$') or full)
    return (name == 'SA-MP' or name:find('^Server')) and '' or name
end
local function serverName()
    local full = U.utf(sampGetCurrentServerName() or '')
    return shortName(full), full
end

-- Как этот сервер назывался в прошлые заходы: по адресу его помнит HUD.
function account.knownServer()
    local full = account.address and (G.store.section('hud').hosts or {})[account.address]
    local name = full and shortName(full) or ''
    return name ~= '' and name or nil
end

-- Тот ли это сервер, на котором запомнили item { server, address }. Название Аризона иногда
-- меняет, а адрес бывает запасной, поэтому хватает совпадения чего-то одного.
function account.sameServer(item)
    local named = item.server ~= nil and item.server ~= ''
    if not named and not item.address then return true end -- подходит любой сервер
    return named and item.server == account.server or (item.address ~= nil and item.address == account.address)
end

-- UID нужен не всем. Блок просит его сам, запрос уйдёт после спавна.
function account.needUid() account.wantUid = true end

local function ask(now)
    if account.uid or account.gaveUp or not account.spawned then return end
    account.askAt = account.askAt or now + ASK_DELAY
    if now < account.askAt then return end
    if account.tries >= ASK_TRIES then
        account.gaveUp = true
        tell('uid', nil)
        return
    end
    account.tries = account.tries + 1
    account.askAt = now + ASK_RETRY
    local session = account.session
    G.chat.send('/id ' .. account.id, {
        owner = 'account',
        ready = function() return account.online and account.session == session and not account.uid end,
        sent = function() account.sentAt = os.clock() end,
    })
end

-- Чем оборвалось: 'kick' или 'lost'. При кике клиент только пишет «Сервер закрыл соединение», а состояние игры
-- оставляет прежним, «в игре», пока ты не начнёшь подключаться заново. Поэтому об обрыве узнаём по самому пакету.
local cut
G.events.samp(nil, 'onConnectionClosed', function() cut = 'kick' end)
G.events.samp(nil, 'onConnectionLost', function() cut = 'lost' end)
G.events.samp(nil, 'onConnectionRequestAccepted', function() if not account.online then cut = nil end end)

local nextCheck = 0
G.events.tick(function(now)
    if now < nextCheck then return end
    nextCheck = now + 0.2

    local playing = sampGetGamestate() == 3
    if cut or not playing then
        if account.online then
            account.online, account.spawned = false, false
            tell('leave', cut) -- без причины: связь закончил не сервер, например ты сам переподключился
        end
        if not playing then cut = nil end
        return
    end

    if not account.online then
        local id, nick = me()
        if not id or not nick or nick == '' then return end
        account.online, account.session = true, account.session + 1
        account.id, account.nick = id, nick
        account.uid, account.spawned, account.tries = nil, false, 0
        account.askAt, account.sentAt, account.gaveUp = nil, nil, nil
        account.server, account.serverFull = serverName()
        local ip, port = sampGetCurrentServerAddress()
        account.address = ('%s:%s'):format(tostring(ip), tostring(port))
        account.joinedAt = os.time()
        tell('join')
    end

    -- имя сервера иногда приходит позже входа, ник может смениться прямо в игре
    local id, nick = me()
    if id then account.id = id end
    if nick and nick ~= '' and nick ~= account.nick then
        account.nick = nick
        tell('join')
    end
    if account.server == '' then account.server, account.serverFull = serverName() end

    if not account.spawned and sampIsLocalPlayerSpawned() then
        account.spawned = true
        tell('spawn')
    end
    if account.wantUid then ask(now) end
end)

-- Ответ на /id: [12] Nick_Name | ... | UID: 1234567 | ...
G.events.samp(nil, 'onServerMessage', function(_, text)
    if not account.online or account.uid then return end
    if not text:find('UID', 1, true) then return end
    local line = U.noColors(text)
    local uid, id = tonumber(line:match('UID:%s*(%d+)')), tonumber(line:match('%[(%d+)%]'))
    if not uid or not id or id ~= account.id then return end
    account.uid = uid
    tell('uid', uid)
    -- ответ на запрос самого скрипта в чат не выводим
    if account.sentAt and os.clock() - account.sentAt < 3 then return false end
end)

return account
