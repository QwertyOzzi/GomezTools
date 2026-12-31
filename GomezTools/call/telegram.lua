-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Телеграм: свой бот пишет тебе, когда игра свёрнута. Токен лежит в data\secrets.json, зашифрован.
local G, call = ...
local U = G.util

local secrets = G.store.secrets
secrets.telegram = type(secrets.telegram) == 'table' and secrets.telegram or {}
local secret = secrets.telegram
-- hello: 'yes', когда бот уже поздоровался с тобой
for _, key in ipairs { 'token', 'chat', 'name', 'hello' } do secret[key] = tostring(secret[key] or '') end

-- state: none токена нет, asking спрашиваем, wait ждём первое сообщение боту, ok работает, bad не вышло
local telegram = { secret = secret, state = 'none', text = '' }

local WAIT, EVERY = 180, 3 -- сколько ждём первое сообщение боту и как часто смотрим
local MAX = 1700           -- длиннее адрес Windows не примет

local function set(state, text) telegram.state, telegram.text = state, text end

local count = 0
local function request(method, query, done)
    count = count + 1
    local url = ('https://api.telegram.org/bot%s/%s?%s&_=%d%d'):format(secret.token, method, query, os.time(), count)
    G.web.get('call', url, function(body)
        local data = body and U.json.decode(body)
        if type(data) ~= 'table' then return done(nil, 'Телеграм не ответил. Проверь токен и интернет') end
        if data.ok ~= true then return done(nil, 'Телеграм: ' .. tostring(data.description or data.error_code)) end
        done(data.result)
    end)
end

function telegram.ready() return secret.token ~= '' and secret.chat ~= '' end

local function good() set('ok', secret.name ~= '' and 'бот @' .. secret.name .. ' пишет тебе' or 'чат найден') end
if telegram.ready() then good() end

------------------------------------------------------------------ подключение

local waitTill, nextLook, busy = 0, 0, false

-- Первое сообщение от бота: по нему видно, что всё подключилось. done(ok, почему)
local function greet(title, done)
    local asleep = G.account.online and not call.awake()
    local sleeping = 'Сейчас анти-АФК выключен: свёрнутая игра спит, и я молчу.'
    telegram.rich(('<h4>GomezTools %s</h4><p>Сюда придёт:</p><ul><li>если тебя зовут, а игра свёрнута</li><li>если выкинуло с сервера</li><li>итог дня по деньгам</li></ul>%s'):format(title,
        asleep and '<blockquote>' .. sleeping .. '</blockquote>' or ''), ('<b>GomezTools %s</b>\nСюда придёт, если тебя зовут, а игра свёрнута.%s'):format(title,
        asleep and '\n' .. sleeping or ''), function(ok, reason)
        if ok then
            secret.hello = 'yes'
            G.store.save('secrets')
        end
        if done then done(ok, reason) end
    end)
end

local function look()
    if busy then return end
    busy = true
    request('getUpdates', 'limit=100', function(list, reason)
        busy = false
        if telegram.state ~= 'wait' then return end
        if not list then return set('bad', reason) end
        local chat
        for _, item in ipairs(list) do
            local message = type(item) == 'table' and (item.message or item.my_chat_member)
            local from = type(message) == 'table' and message.chat
            if type(from) == 'table' and from.type == 'private' then chat = from.id end -- последний по счёту и есть ты
        end
        if not chat then return end
        secret.chat = ('%.0f'):format(chat)
        G.store.save('secrets')
        good()
        greet('подключён')
    end)
end

-- Кнопка «Проверить»: узнать бота, потом найти чат, где ему написали.
function telegram.check()
    secret.token = U.trim(secret.token)
    if not secret.token:find('^%d+:[%w_%-]+$') then
        return set('bad', secret.token == '' and 'Сначала вставь токен' or 'Это не похоже на токен: он вида 123456789:AbC…')
    end
    set('asking', 'спрашиваю Телеграм…')
    request('getMe', '', function(me, reason)
        if not me then return set('bad', reason) end
        secret.name = tostring(me.username or '')
        G.store.save('secrets')
        set('wait', ('жду: напиши боту @%s любое слово'):format(secret.name))
        waitTill, nextLook = os.clock() + WAIT, 0
        if secret.chat ~= '' then
            -- чат уже известен, пробуем сразу
            greet('на связи', function(ok, why)
                if ok then good() elseif telegram.state == 'wait' then
                    secret.chat = ''
                    if not why:find('chat not found', 1, true) and not why:find('blocked', 1, true) then set('bad', why) end
                end
            end)
        end
    end)
end

-- Поменяли токен: прежний чат от другого бота не подойдёт.
function telegram.setToken(text)
    text = U.trim(text)
    if text == secret.token then return end
    secret.token, secret.chat, secret.name, secret.hello = text, '', '', ''
    set(text == '' and 'none' or 'bad', text == '' and '' or 'Нажми «Проверить»')
    G.store.save('secrets')
end

-- Блок запустился: досмотреть прошлое подключение или поздороваться, если тогда не вышло.
function telegram.start()
    if secret.token == '' then return end
    if not telegram.ready() then telegram.check() elseif secret.hello == '' then greet('подключён') end
end

function telegram.tick(now)
    if telegram.state ~= 'wait' or secret.chat ~= '' or now < nextLook then return end
    if now > waitTill then return set('bad', 'Боту так никто и не написал. Напиши ему и нажми «Проверить»') end
    nextLook = now + EVERY
    look()
end

--------------------------------------------------------------------- отправка

function telegram.html(text) return (text:gsub('[&<>]', { ['&'] = '&amp;', ['<'] = '&lt;', ['>'] = '&gt;' })) end

-- Большой запрос. done(ответ) или done(nil, почему, gone). gone: Телеграм мог его и выполнить, только не ответил.
local function push(method, kind, text, done, seconds)
    if not G.web.post then return done(nil, 'нечем отправить', false) end
    G.web.post('call', ('https://api.telegram.org/bot%s/%s'):format(secret.token, method), kind, text, function(body, gone)
        local data = body and U.json.decode(body)
        if type(data) ~= 'table' then return done(nil, 'Телеграм не ответил. Проверь интернет', gone) end
        if data.ok ~= true then
            local why = tostring(data.description or data.error_code)
            U.log(('телеграм, %s: %s'):format(method, why))
            return done(nil, 'Телеграм: ' .. why, false)
        end
        done(data.result)
    end, seconds)
end

local function post(method, params, done)
    params.chat_id = secret.chat
    push(method, 'application/json; charset=utf-8', U.json.encode(params), done)
end

-- То же с картинкой: поля по одному и файл photo последним.
local function upload(method, fields, bytes, done)
    fields.chat_id = secret.chat
    local edge = ('GomezTools%d%d'):format(os.time(), math.random(100000, 999999))
    local parts = {}
    for name, value in pairs(fields) do parts[#parts + 1] = ('--%s\r\nContent-Disposition: form-data; name="%s"\r\n\r\n%s\r\n'):format(edge, name, tostring(value)) end
    parts[#parts + 1] = ('--%s\r\nContent-Disposition: form-data; name="photo"; filename="day.png"\r\nContent-Type: image/png\r\n\r\n'):format(edge)
    parts[#parts + 1] = bytes
    parts[#parts + 1] = ('\r\n--%s--\r\n'):format(edge)
    push(method, 'multipart/form-data; boundary=' .. edge, table.concat(parts), done, 60)
end

-- Сообщение с заголовком, цитатой и таблицей. Телеграм такого не принял или нечем отправить: уйдёт plain, как раньше.
function telegram.rich(html, plain, done)
    if not telegram.ready() then return end
    post('sendRichMessage', { rich_message = { html = html, skip_entity_detection = true } }, function(result, reason, gone)
        if not result and not gone then return telegram.send(plain, done) end
        if done then done(result ~= nil, reason) end
    end)
end

local function number(done)
    return function(result, reason, gone)
        local id = type(result) == 'table' and tonumber(result.message_id)
        done(id or nil, reason or 'Телеграм ответил непонятно', gone)
    end
end

-- Картинка, bytes: файл PNG. quiet: без звука. done(номер сообщения) или done(nil, почему, gone)
function telegram.photo(bytes, caption, quiet, done)
    if not telegram.ready() then return end
    upload('sendPhoto', { caption = caption, disable_notification = quiet and 'true' or 'false' }, bytes, number(done))
end
-- Другая картинка в том же сообщении. Прежнюю подпись Телеграм стирает, поэтому её говорим заново.
function telegram.repaint(id, bytes, caption, done)
    if not telegram.ready() then return end
    upload('editMessageMedia', { message_id = id, media = U.json.encode { type = 'photo', media = 'attach://photo', caption = caption } }, bytes, done)
end
-- Сообщение с разметкой, у которого потом нужен номер. Не приняли: вместо него ничего не шлём.
function telegram.page(html, quiet, done)
    if not telegram.ready() then return end
    post('sendRichMessage', { rich_message = { html = html, skip_entity_detection = true }, disable_notification = quiet or nil }, number(done))
end
function telegram.remove(id) if telegram.ready() then post('deleteMessage', { message_id = id }, function() end) end end

-- text: с разметкой <b> и <i>. done(true) или done(false, почему)
function telegram.send(text, done)
    if not telegram.ready() then return end
    request('sendMessage', ('chat_id=%s&parse_mode=HTML&disable_web_page_preview=true&text=%s'):format(secret.chat, G.web.escape(text)),
        function(result, reason)
            if not result then U.log('телеграм: ' .. tostring(reason):gsub('%d+:[%w_%-]+', '…')) end
            if done then done(result ~= nil, reason) end
        end)
end

-- Обрезать текст так, чтобы вместе с остальным сообщением он влез в адрес.
function telegram.fit(text, other)
    local room = MAX - #G.web.escape(other or '')
    while #G.web.escape(text) > room and #text > 3 do text = U.cut(text, math.floor(U.len(text) * 0.85)) end
    return text
end

return telegram
