-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Блок «Тебя зовут»: замечает, что твоё имя написали в чат, рацию или смс, даже с ошибкой.
--   /gomez call Текст      проверить, отзовётся ли на такое сообщение
-- Кто говорит, разбирает core\lines.lua, похоже ли слово на имя, решает call\names.lua.
local G = ...
local U, account = G.util, G.account

local cfg = G.store.section('call', {
    words = '',                       -- на что ещё отзываться, кроме ника
    skip = '',                        -- на что не отзываться
    level = 1,                        -- 0 точно, 1 с опечатками, 2 всё похожее
    say = true, radio = true, sms = true, other = true, -- где слушать
    show = true, volume = 60, calm = true,              -- окно, звук и не шуметь посреди разговора
    blink = true, telegram = true, lost = true,         -- пока игра свёрнута
    always = false,                                     -- в Телеграм и тогда, когда игра открыта
})

local call = { cfg = cfg, log = {}, shown = nil }

local names = G.load('call/names')
local sound = G.load('call/sound')
local telegram = G.load('call/telegram', call)
call.telegram, call.sound = telegram, sound

local SHOW = 8        -- сек на экране
local SAME = 12       -- тот же человек с тем же текстом второй раз не считается
local TALK = 15       -- писал сам туда же столько секунд назад: значит, разговор уже идёт
local KEEP = 12       -- строк в списке последних
local PER_MINUTE = 6  -- больше сообщений в Телеграм не шлём
local RETRY, TRIES = 60, 20 -- про обрыв: пропал интернет, значит, и Телеграм не ответит, поэтому пробуем ещё

--------------------------------------------------------------------- набор имён

local set, setKey
function call.names()
    local key = table.concat({ account.nick or '', account.id or '', cfg.words, cfg.skip, cfg.level }, '\1')
    if key ~= setKey then
        setKey = key
        set = names.build { nick = account.nick, id = account.id, words = cfg.words, skip = cfg.skip, level = cfg.level }
    end
    return set
end

-- Проверка из меню и команды: { as, exact } или nil.
function call.try(text)
    local hit = call.names():find(text)
    return hit and { as = hit.as, word = hit.word, exact = hit.exact }
end

-- «Не меня»: больше на это слово не отзываться.
function call.exclude(item)
    local word = U.lower(item.word):gsub('[,;]', ' ') -- запятая в списке разделяет слова
    cfg.skip = cfg.skip == '' and word or cfg.skip .. ', ' .. word
    item.excluded = true
    G.store.save()
end

---------------------------------------------------------------------- свёрнуто ли

local function away() return not isGameWindowForeground() end

-- Работает ли свёрнутая игра. Без анти-АФК она спит вместе со скриптами, и писать в Телеграм некому.
-- alive: сами видели, что свёрнутая она работает, значит, не спать ей помогает что-то другое.
local alive, since = false, nil
function call.awake()
    local afk = G.byId.afk
    return alive or afk ~= nil and afk.running == true and afk.awake()
end

local sentAt = {}
local function toTelegram(item, html, text)
    if not cfg.telegram or not telegram.ready() then return end
    local now = os.clock()
    while sentAt[1] and now - sentAt[1] > 60 do table.remove(sentAt, 1) end
    if #sentAt >= PER_MINUTE then return end
    sentAt[#sentAt + 1] = now
    item.sent, item.failed, item.sending = 'отправляю в Телеграм…', nil, true
    telegram.rich(html, text, function(ok) item.sending, item.sent, item.failed = nil, ok and 'ушло в Телеграм' or 'Телеграм не ответил', not ok end)
end

local function signature()
    local server = account.server ~= '' and account.server or nil
    return ('<i>%s%s</i>'):format(telegram.html(account.nick or ''), server and ', ' .. telegram.html(server) or '')
end

------------------------------------------------------------------------- оклик

local talkedAt = {} -- когда сам писал: say, radio
local recent = {}   -- кто что написал: повтор не считаем

local function remember(item)
    table.insert(call.log, 1, item)
    call.log[KEEP + 1] = nil
end

-- more: сколько ещё раз звали, кроме этого
local function show(item, more)
    if not cfg.show then return end
    local now = os.clock()
    call.shown = { item = item, from = now, till = now + SHOW, more = more }
end

local missed      -- звали, пока игра свёрнута: окно покажем, когда вернёшься
local late = {}   -- звали, пока игра спала: если она проснулась сама, а тебя всё ещё нет, напишем

-- Что писали люди до этого: самой строки с окликом тут нет, она уже в цитате.
local function before(count, skip)
    local list, all = {}, G.lines.recent(40)
    for i = #all, 1, -1 do
        local said = G.lines.speaker(all[i].text)
        if said and not (skip and said.nick == skip.nick and said.text == skip.text) then
            table.insert(list, 1, ('<p><b>%s:</b> %s</p>'):format(telegram.html(said.nick), telegram.html(said.text)))
            if #list >= count then break end
        end
    end
    return table.concat(list)
end
local function fold(title, inside) return inside ~= '' and ('<details><summary>%s</summary>%s</details>'):format(title, inside) or '' end

-- Текст с подсвеченным именем: from и to это байты слова, на которое отозвались.
local function marked(item)
    local text, from, to = item.text, item.from, item.to
    if not from or not to or from < 1 or to < from then return telegram.html(text) end
    return ('%s<mark>%s</mark>%s'):format(telegram.html(text:sub(1, from - 1)), telegram.html(text:sub(from, to)), telegram.html(text:sub(to + 1)))
end

local function write(item)
    local head, tail = ('<b>Тебя зовут, %s</b>\n<b>%s</b>: '):format(item.where, telegram.html(item.nick)), '\n' .. signature()
    local server = account.server ~= '' and ', ' .. telegram.html(account.server) or ''
    toTelegram(item, ('<h4>Тебя зовут, %s</h4><blockquote><b>%s</b><br>%s<cite>%s, %s%s</cite></blockquote>%s'):format(item.where, telegram.html(item.nick), marked(item),
        item.time, telegram.html(account.nick or ''), server, fold('Что было до этого', item.before or '')), head .. telegram.fit(telegram.html(item.text), head .. tail) .. tail)
end

local function alarm(item)
    remember(item)
    local gone = away()
    item.slept = G.lines.slept() or nil
    -- ты сам только что говорил там же: покажем, но без звука. Тег это уже не разговор, на него отзываемся всегда
    item.quiet = not gone and not item.tag and not item.slept and cfg.calm and os.clock() - (talkedAt[item.kind] or -100) < TALK or nil
    if item.slept then
        if gone then late[#late + 1] = { item = item, at = os.clock() + 2 } end
    elseif gone or cfg.always and not item.quiet then
        write(item)
    end
    if not item.quiet then sound(cfg.volume) end
    if gone then
        missed = { item = item, count = (missed and missed.count or 0) + 1 }
        if cfg.blink then G.win.flash() end
    else
        show(item, call.shown and os.clock() < call.shown.till and call.shown.more + 1 or 0)
    end
end

local function heard(_, _, item)
    if not account.online or not account.nick or not item then return end
    local now = os.clock()
    if item.nick == account.nick:gsub('^%[%d+%]', '') then talkedAt[item.kind] = now return end
    if item.old or not cfg[item.kind] then return end

    local hit = call.names():find(item.text)
    if not hit and not item.direct then return end

    local key = item.nick .. '\1' .. item.text
    if recent[key] and now - recent[key] < SAME then return end
    for known, at in pairs(recent) do if now - at > SAME then recent[known] = nil end end
    recent[key] = now

    item.time, item.at = os.date('%H:%M'), os.time()
    if hit then
        item.from, item.to, item.word, item.as, item.exact = hit.from, hit.to, hit.word, hit.as, hit.exact
        item.tag = item.text:sub(hit.from - 1, hit.from - 1) == '@' or nil
    end
    if cfg.telegram and (away() or cfg.always) then item.before = before(4, item) end -- сейчас, а не когда соберёмся писать
    alarm(item)
end
G.lines.on('call', heard)

G.events.samp('call', 'onSendChat', function() talkedAt.say = os.clock() end)
G.events.samp('call', 'onSendCommand', function(text)
    local word = U.lower(U.utf(text)):match('^/(%S+)')
    if word == 'r' or word == 'rb' or word == 'f' or word == 'fb' or word == 'd' or word == 'db' then talkedAt.radio = os.clock() end
    if word == 's' or word == 'c' or word == 'w' or word == 'b' or word == 'm' then talkedAt.say = os.clock() end
end)

------------------------------------------------------------- выкинуло с сервера

local TITLE = { kick = 'Выкинуло с сервера', lost = 'Пропала связь с сервером' }

-- За что: сервер пишет это в чат прямо перед тем, как закрыть соединение. Пишет не всегда.
local WHY = { 'вы были кикнуты', 'отключены от сервера', 'вы бездействовали', 'завершаем сессию', 'сессия завершена', 'забанен', 'заблокирован',
    'уже авторизирован', 'сменили свой никнейм', '^ошибка %d+$' }
local function reason()
    local nick, list = U.lower(account.nick or ''), G.lines.recent(15)
    for i = #list, 1, -1 do
        local text = U.lower(list[i].text)
        if os.time() - list[i].at > 10 then return end
        if nick ~= '' and text:find('кикнул', 1, true) and text:find(nick, 1, true) then return list[i].text end
        if not G.lines.speaker(list[i].text) then
            for _, word in ipairs(WHY) do if text:find(word) then return list[i].text end end
        end
    end
end

local unsent -- последний обрыв, пока о нём не сказали: { item, at, left }

local function writeLost(item)
    if item.html then return toTelegram(item, item.html, item.plain) end -- не дошло с первого раза
    local head, tail = ('<b>%s</b>\n'):format(item.nick), '\n' .. signature()
    local rows = { { 'Кем играл', telegram.html(account.nick or '') } }
    if account.server ~= '' then rows[2] = { 'Сервер', telegram.html(account.server) } end
    rows[#rows + 1] = { 'Во сколько', item.time }
    local money = G.byId.money
    if money and money.running and money.visit then for _, row in ipairs(money.visit(account.nick, account.server)) do rows[#rows + 1] = row end end
    for i, row in ipairs(rows) do rows[i] = ('<tr><td>%s</td><td align="right"><b>%s</b></td></tr>'):format(row[1], row[2]) end
    local html = {}
    for _, line in ipairs(G.lines.recent(5)) do html[#html + 1] = '<p>' .. telegram.html(line.text) .. '</p>' end
    item.html = ('<h4>%s</h4>%s<table bordered striped>%s</table>%s'):format(item.nick, item.why and '<blockquote>' .. telegram.html(item.why) .. '</blockquote>' or '',
        table.concat(rows), fold('Последнее в чате', table.concat(html)))
    item.plain = head .. telegram.fit(telegram.html(item.text), head .. tail) .. tail
    toTelegram(item, item.html, item.plain)
end

-- how: 'kick', 'lost' или nil, если связь закончил не сервер. Тогда при открытой игре молчим: это ты сам.
local function lost(how)
    local gone = away()
    if not cfg.lost or G.events.left() or not gone and not how then return end
    local last = G.lines.recent(1)[1]
    local item = { nick = TITLE[how] or TITLE.lost, where = '', why = reason(), time = os.date('%H:%M'), at = os.time(), kind = 'lost' }
    item.text = item.why or 'Последнее в чате: ' .. (last and last.text or '—')
    remember(item)
    if gone and cfg.blink then G.win.flash() end
    if gone or cfg.always and not G.lines.slept() then
        sound(cfg.volume)
        writeLost(item)
        unsent = { item = item, at = os.clock() + RETRY, left = TRIES }
    end
    return item
end

account.on('call', 'leave', function(how)
    call.shown, missed = nil, nil
    lost(how)
end)

-- Не дошло: пробуем ещё, пока не ответят.
local function insist(now)
    if not unsent or now < unsent.at or unsent.item.sending then return end
    if not unsent.item.failed or unsent.left <= 0 then unsent = nil return end
    unsent.at, unsent.left = now + RETRY, unsent.left - 1
    writeLost(unsent.item)
end

local page = G.load('call/page', call)

return {
    title    = 'Тебя зовут',
    about    = 'Скажет, когда твоё имя написали в чат, рацию или СМС, даже с ошибкой',
    draw     = page.draw,
    telegram = telegram, -- через него же шлёт итог дня блок «Заработок»
    write    = write,    -- сами сообщения, чтобы их можно было послать на пробу
    lost     = lost,
    usage    = 'любой текст: проверить, отзовётся ли на него',
    anyWord  = function(text)
        local hit = call.try(text)
        G.chat.say(hit and ('На «%s» отзовусь: %s %s'):format(hit.word, hit.exact and 'это' or 'похоже на', hit.as) or 'На такое не отзовусь.',
            'Тебя зовут', hit and 'ok' or nil)
    end,
    start    = function() if cfg.telegram then telegram.start() end end,
    tick     = function(now)
        telegram.tick(now)
        insist(now)
        if not away() then since, late = nil, {} else since = since or now end
        if since and now - since > 5 and not G.lines.slept() then alive = true end
        while late[1] and now >= late[1].at do write(table.remove(late, 1).item) end
        if missed and not away() then
            show(missed.item, missed.count - 1)
            missed = nil
        end
    end,
    interval = 0.2,
    stop     = function() call.shown, missed, late, unsent = nil, nil, {}, nil G.win.sound(nil) end,
}
