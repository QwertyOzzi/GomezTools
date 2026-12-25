-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Телеграм: свой бот пишет тебе, когда игра свёрнута. Токен лежит в data\secrets.json.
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
    telegram.send(('<b>GomezTools %s</b>\nСюда придёт, если тебя зовут, а игра свёрнута.%s'):format(title,
        asleep and '\nСейчас анти-АФК выключен: свёрнутая игра спит, и я молчу.' or ''), function(ok, reason)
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
