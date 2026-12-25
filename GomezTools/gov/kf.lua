-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Забивы из беседы КФ в ВК. Только чтение, в беседу ничего не пишется.
-- Источник: файл kf.json от расширения Chrome или прямой запрос к ВК из игры.
local G, gov = ...
local U = G.util
local cfg, clock = gov.cfg, gov.clock

local kf = {
    bookings = {}, chats = nil, busy = false, lastTry = 0, lastOk = 0,
    status = 'Ещё не читал', ok = false, told = false,
}

local secrets = G.store.secrets
secrets.vk = type(secrets.vk) == 'table' and secrets.vk or { token = '', expires = 0 }
kf.secret = secrets.vk

local function errorText(code, message)
    if code == 'net' then
        return 'Нет связи с ВК. Если VPN работает только в браузере, игра до ВК не достучится.'
    elseif code == 'notoken' then
        return 'Сначала вставь токен.'
    elseif code == 5 then
        return 'Токен недействителен или истёк, получи новый.'
    elseif code == 7 or code == 15 or code == 27 or code == 917 then
        return 'У токена нет доступа к сообщениям или беседе, попробуй другое приложение на vkhost.'
    elseif code == 6 or code == 9 then
        return 'ВК: слишком частые запросы, попробую позже.'
    end
    return ('Ошибка ВК %s: %s'):format(tostring(code), tostring(message or ''))
end

------------------------------------------------------------- разбор сообщений

-- ЧЧ:ММ из забива -> ближайшее такое время после отправки сообщения
local function resolve(h, m, sent)
    local here = sent + clock.shift()
    local at = (here - here % 86400) + h * 3600 + m * 60 - clock.shift()
    if at < sent - 300 then at = at + 86400 end
    return at
end

-- Все забивы сообщения: бывает и несколько строк сразу. Формат: 15:35 || ЛСМЦ || Собеседование
local function parseText(text)
    local list = {}
    for _, line in ipairs(U.lines(text)) do
        local h, m, org, reason = line:match('(%d%d?)%s*[:%.]%s*(%d%d)%s*|+%s*([^|]-)%s*|+%s*(.*)$')
        h, m = tonumber(h), tonumber(m)
        if h and m and h < 24 and m < 60 and org ~= '' then
            list[#list + 1] = { h = h, m = m, org = org, reason = U.trim(reason) }
        end
    end
    return list
end

local function isCancel(text)
    text = U.lower(text or '')
    return text:find('отмен', 1, true) or text:find('свободн', 1, true)
end

local function tagOf(text) return (U.upper(tostring(text or '')):gsub('[%s%[%]]', '')) end

function kf.parse(items)
    local list, byId = {}, {}
    for _, item in ipairs(items) do
        for _, one in ipairs(parseText(item.text)) do
            local booking = {
                at = resolve(one.h, one.m, tonumber(item.date) or os.time()), org = one.org, reason = one.reason,
                mine = tagOf(one.org) == tagOf(cfg.tag),
            }
            list[#list + 1] = booking
            local id = item.conversation_message_id
            if id then
                byId[id] = byId[id] or {}
                table.insert(byId[id], booking)
            end
        end
    end
    -- ответ «отменяется» или «волна свободна» на забив
    for _, item in ipairs(items) do
        local reply = item.reply_message
        if type(reply) == 'table' and isCancel(item.text) then
            for _, booking in ipairs(byId[reply.conversation_message_id] or {}) do booking.canceled = true end
        end
    end
    local now, near = os.time(), {}
    for _, booking in ipairs(list) do
        if booking.at >= now - 3600 and booking.at <= now + 3 * 3600 then near[#near + 1] = booking end
    end
    table.sort(near, function(a, b) return a.at < b.at end)
    return near
end

-------------------------------------------------------------------- источники

local function fail(text, loud)
    kf.ok, kf.status = false, text
    if loud then G.chat.warn(text, 'Гос. волна') elseif not kf.told then G.hello.later(text, 'Гос. волна', 'err') end
    kf.told = true
end

local function done(items, status)
    kf.ok, kf.told, kf.lastOk = true, false, os.time()
    kf.bookings = kf.parse(items)
    kf.status = ('%s, забивов рядом: %d'):format(status, #kf.bookings)
end

-- Путь к kf.json. В меню он в UTF-8, файлы игра открывает в системной кодировке.
function kf.file()
    if cfg.bridgePath ~= '' then return G.win.utf8ToAnsi(cfg.bridgePath) end
    return (os.getenv('USERPROFILE') or 'C:\\Users\\Public') .. '\\Downloads\\GovScheduler\\kf.json'
end

local function readBridge(loud)
    local body = U.fs.read(kf.file())
    if not body then
        kf.ok, kf.status = false, 'Файл от расширения не найден. Chrome открыт и расширение настроено?'
        if loud then G.chat.warn(kf.status, 'Гос. волна') end
        return
    end
    local data = U.json.decode(body)
    if type(data) ~= 'table' then
        kf.ok, kf.status = false, 'Файл от расширения не дочитался, жду следующего обновления.'
        return
    end
    if type(data.title) == 'string' and data.title ~= '' then cfg.vkTitle = data.title end
    local updated = tonumber(data.updated) or 0
    local age = os.time() - updated
    if data.error then
        fail('Расширение: ' .. errorText(tonumber(data.code) or data.code, data.error), loud)
    elseif age > 180 then
        fail(('Расширение не обновляло данные %d мин. Chrome открыт?'):format(math.floor(age / 60)), loud)
    else
        done(data.items or {}, 'Из браузера, данные от ' .. clock.full(updated))
    end
end

local count = 0
local function request(method, params, callback)
    local token = kf.secret.token
    if token == '' then return callback(nil, 'notoken') end
    local query = {}
    for k, v in pairs(params) do query[#query + 1] = k .. '=' .. tostring(v) end
    count = count + 1
    local url = ('https://api.vk.com/method/%s?%s&access_token=%s&v=5.199&rnd=%d%d')
        :format(method, table.concat(query, '&'), token, os.time(), count)
    G.web.get('gov', url, function(body)
        if not body then return callback(nil, 'net') end
        local data = U.json.decode(body)
        if type(data) ~= 'table' then return callback(nil, 'bad', 'ответ не читается') end
        if data.error then return callback(nil, data.error.error_code, data.error.error_msg) end
        callback(data.response)
    end)
end

function kf.ready()
    if not cfg.vkEnabled then return false end
    return cfg.vkSource == 'browser' or (kf.secret.token ~= '' and cfg.vkPeer ~= 0)
end

-- Данным можно верить: получены недавно и без ошибок.
function kf.fresh()
    return kf.ready() and kf.ok and os.time() - kf.lastOk < math.max(300, cfg.vkInterval * 3)
end

function kf.sync(loud)
    if kf.busy then return end
    kf.lastTry = os.time()
    if cfg.vkEnabled and cfg.vkSource == 'browser' then return readBridge(loud) end
    if not kf.ready() then
        if loud then kf.status = 'Сначала включи чтение КФ, вставь токен и выбери беседу.' end
        return
    end
    kf.busy = true
    request('messages.getHistory', { peer_id = cfg.vkPeer, count = 100 }, function(answer, code, message)
        kf.busy = false
        if not answer then return fail(errorText(code, message), loud) end
        done(answer.items or {}, 'Обновлено в ' .. clock.full(os.time()))
    end)
end

function kf.findChats()
    kf.status = 'Загружаю список бесед…'
    request('messages.getConversations', { count = 100, filter = 'all' }, function(answer, code, message)
        if not answer then kf.ok, kf.status = false, errorText(code, message) return end
        local list = {}
        for _, item in ipairs(answer.items or {}) do
            local talk = item.conversation
            if talk and talk.peer and talk.peer.type == 'chat' then
                list[#list + 1] = { talk.peer.id, talk.chat_settings and talk.chat_settings.title or ('Беседа ' .. talk.peer.id) }
            end
        end
        kf.chats = list
        kf.status = ('Найдено бесед: %d. Выбери беседу КФ.'):format(#list)
    end)
end

function kf.tick()
    if not kf.ready() or not (gov.session or G.menu.open) then return end
    if os.time() - kf.lastTry >= (cfg.vkSource == 'browser' and 15 or cfg.vkInterval) then kf.sync(false) end
end

----------------------------------------------------------------------- вопросы

-- Неотменённый забив на минуту t. mine: свой или чужой.
function kf.at(t, mine)
    if not kf.fresh() then return end
    for _, booking in ipairs(kf.bookings) do
        if not booking.canceled and booking.mine == mine and math.floor(booking.at / 60) == math.floor(t / 60) then
            return booking
        end
    end
end

local function isInterview(booking)
    local reason = U.lower(booking.reason or '')
    return reason:find('обес', 1, true) or reason:find('грп', 1, true)
end

-- Проверка перед планированием: ошибка, с которой нельзя, и список предупреждений.
function kf.check(t)
    local warnings = {}
    if not kf.fresh() then return nil, warnings end
    local other = kf.at(t, false)
    if other then return ('Слот %s уже занят: %s (%s)'):format(clock.short(t), other.org, other.reason), warnings end
    if not kf.at(t, true) then
        warnings[1] = 'В КФ нет твоего забива на ' .. clock.short(t) .. ', не забудь забить.'
    end
    for _, booking in ipairs(kf.bookings) do
        if not booking.canceled and not booking.mine and isInterview(booking) and math.abs(booking.at - t) < 2400 then
            warnings[#warnings + 1] = ('Меньше 40 мин до собеседования %s в %s (п.3).'):format(booking.org, clock.short(booking.at))
            break
        end
    end
    return nil, warnings
end

return kf
