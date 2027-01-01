-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Реклама Аризоны при входе: вместо окна на весь экран плашка в чате, а нажатие на неё открывает это же окно.
-- Реклама каждый день новая, поэтому ни к одной не привязываемся: название, срок, призы, цвет и кнопку берём из самого
-- окна. Это страница RewardBanner, сервер присылает её подряд тремя пакетами 220/17: показать страницу
-- (event.setActiveView), что на ней написано, какие призы. На кнопку и «Закрыть» страница отвечает серверу пакетом
-- 220/18, а он в ответ убирает её: event.setActiveView [null]. Мы придерживаем пакеты, сами отвечаем «закрыть» и
-- помним их, чтобы по клику показать окно ещё раз. Те же пакеты приносят и настоящие награды: их не трогаем, см. isAdvert.
-- На сервере окно уже закрыто, и его кнопка там ничего не сделает. Поэтому на плашке её нет, а в окне она просто «Закрыть».
-- Рисует плашку core\gomez_plate.c, что на ней написано, решает plates.advert.
local G = ...
local U, win, account, plates, theme = G.util, G.win, G.account, G.plates, G.theme
local config = theme.config

local A = { shown = {} } -- shown: рекламы, чьи плашки сейчас в чате, новые в начале

local PAGE   = 'RewardBanner'
local CURSOR = 'cef.toggleServerCursor' -- этим сервер показывает курсор вместе с окном
local LOGIN  = 90   -- сек после спавна: позже это окно открывает сам игрок, и прятать его нельзя
local HOLD   = 1    -- сек ждём, что на странице: не дождались, значит, показываем её как есть
local SETTLE = 0.3  -- сек тишины после последнего пакета рекламы, и можно писать в чат
local ANSWER = 1.5  -- сек ждём ответа сервера
local TRIES  = 3    -- столько раз просим закрыть, потом отдаём окно странице
local MANY   = 3    -- столько реклам помним
local TITLE  = 34   -- знаков на плашке

-- Что происходило с рекламой, для отчёта автору: она каждый день другая, на стенде всего не увидишь.
A.log = {}
local function note(text)
    U.log('реклама: ' .. text)
    A.log[#A.log + 1] = os.date('%H:%M:%S ') .. text
    if #A.log > 30 then table.remove(A.log, 1) end
end

------------------------------------------------------------------ пакеты страницы

local function valid(text) -- это UTF-8, а не кодировка игры
    text = text:gsub('[%z\1-\127]+', ''):gsub('[\194-\223][\128-\191]', ''):gsub('[\224-\239][\128-\191][\128-\191]', ''):gsub('[\240-\244][\128-\191][\128-\191][\128-\191]', '')
    return text == ''
end

-- Начало кода 'window.executeEvent(' + кавычка + имя события + данные в ` ` или без них.
local function parse(code)
    local event, rest = code:match("executeEvent%s*%(%s*['\"`]([%w%.%-]+)['\"`]%s*,?%s*(.*)$")
    if not event then return end
    rest = rest:gsub('%s*%)%s*;?%s*$', '')
    local quote = rest:match('^[`\'"]')
    if quote then rest = rest:sub(2, -2) end
    if not valid(rest) then rest = U.utf(rest) end
    local args = U.json.decode(rest)
    if args == nil and quote then args = U.json.decode((rest:gsub('\\(.)', '%1'))) end
    return event, args
end
A.parse = parse -- этим же читает события dialogs\ring.lua

local WANTED = { 'setActiveView', 'rewardBanner.', CURSOR }
local function wanted(text)
    for _, word in ipairs(WANTED) do if text:find(word, 1, true) then return true end end
    return false
end

-- Ответ: код страницы, если он про это окно. Указатель возвращаем на место: пакет читают и другие.
local function read(bs)
    local text
    raknetBitStreamResetReadPointer(bs)
    if raknetBitStreamGetNumberOfUnreadBits(bs) >= 80 then
        raknetBitStreamReadInt8(bs)
        if raknetBitStreamReadInt8(bs) == 17 then
            raknetBitStreamReadInt32(bs)
            local length, packed = raknetBitStreamReadInt16(bs), raknetBitStreamReadInt8(bs)
            local left = math.floor(raknetBitStreamGetNumberOfUnreadBits(bs) / 8)
            if length > 30 and packed == 0 and left >= length then
                raknetBitStreamResetReadPointer(bs)
                raknetBitStreamIgnoreBits(bs, 72)
                if wanted(raknetBitStreamReadString(bs, math.min(length, 60))) then
                    raknetBitStreamResetReadPointer(bs)
                    raknetBitStreamIgnoreBits(bs, 72)
                    text = raknetBitStreamReadString(bs, length)
                end
            elseif length > 30 and packed > 0 and left >= length + packed then
                text = raknetBitStreamDecodeString(bs, length + packed)
                if not text or not wanted(text:sub(1, 60)) then text = nil end
            end
        end
    end
    raknetBitStreamResetReadPointer(bs)
    return text
end

local own = false -- этот пакет отправили мы сами
local function toPage(code)
    local bs = raknetNewBitStream()
    raknetBitStreamWriteInt8(bs, 17)
    raknetBitStreamWriteInt32(bs, 0)
    raknetBitStreamWriteInt16(bs, #code)
    raknetBitStreamWriteInt8(bs, 0)
    raknetBitStreamWriteString(bs, code)
    own = true
    local ok, reason = pcall(raknetEmulPacketReceiveBitStream, 220, bs)
    own = false
    raknetDeleteBitStream(bs)
    if not ok then error(reason, 0) end
end

-- Ответ серверу от имени страницы, как cef.SendMessage. После текста страница дописывает ещё несколько байт:
-- повторяем те, что она прислала последними.
local tail = { 0, 0, 0, 0 }
local function toServer(text)
    local bs = raknetNewBitStream()
    raknetBitStreamWriteInt8(bs, 220)
    raknetBitStreamWriteInt8(bs, 18)
    raknetBitStreamWriteInt16(bs, #text)
    raknetBitStreamWriteString(bs, text)
    for _, byte in ipairs(tail) do raknetBitStreamWriteInt8(bs, byte) end
    raknetSendBitStream(bs)
    raknetDeleteBitStream(bs)
end

---------------------------------------------------------------------- что в рекламе

local function clean(text, limit)
    if type(text) ~= 'string' and type(text) ~= 'number' then return end
    text = tostring(text):gsub('<[^<>]*>', ' '):gsub('{%w+}', ''):gsub('&nbsp;', ' '):gsub('&%a+;', '')
        :gsub('[\240-\244][\128-\191]+', ''):gsub('\226[\152-\158][\128-\191]', ''):gsub('\239\184\143', '') -- смайликов в чате игры нет
        :gsub('[%c%s]+', ' '):gsub('^ +', ''):gsub(' +$', '')
    if not text:find('[%w\208\209]') then return end
    return U.cut(U.utf(U.cp(text)), limit)
end

-- В этом же окне приходят и настоящие награды, их забирают кнопкой. Спрячешь такое, и награда пропадёт.
local TAKE = { 'забрать', 'забери', 'получить', 'получи', 'принять', 'обменять', 'активировать', 'выбрать' }
local function isAdvert(data)
    if type(data) ~= 'table' or not clean(data.title, TITLE) then return false end
    if data.variant == 'promo' or clean(data.endDateText, 40) then return true end
    local button = U.lower(clean(data.buttonName, 60) or '')
    for _, word in ipairs(TAKE) do if button:find(word, 1, true) then return false end end
    return true
end

-- Приз это подпись и значение, а делят их как придётся: { 'Транспорт', 'Zeekr 9X' } -> 'Zeekr 9X',
-- { 'AZ-Coins', '3490' } -> '3490 AZ-Coins', { 'X3 PayDay', 'на неделю' } -> 'X3 PayDay на неделю'
local SMALL = '^[a-z]' -- со строчной буквы: латиница и кириллица
local function small(text) return text:find(SMALL) or text:find('^\208[\176-\191]') or text:find('^\209[\128-\159]') end
local function prize(item)
    if type(item) ~= 'table' then return end
    local title, value = clean(item.title, 30), clean(item.value, 30)
    if value and title and not value:find('[%a\208\209]') then return value .. ' ' .. title end
    if value and title and small(value) then return U.cut(title .. ' ' .. value, 34) end
    return value or title
end

local function describe(data, rewards)
    local room = select(1, getScreenResolution()) >= 1600 and 84 or 60
    local items, size, more = {}, 0, 0
    for _, item in ipairs(rewards) do
        local name = prize(item)
        if name and more == 0 and size + U.len(name) <= room then
            items[#items + 1] = name
            size = size + U.len(name) + 3
        elseif name then more = more + 1 end
    end
    if more > 0 and #items > 0 then items[#items + 1] = 'ещё ' .. more end
    local time = clean(data.endDateText, 26)
    if time then
        time = U.lower(time)
        if time:find('^%d') then time = 'ещё ' .. time end
    end
    -- у части реклам название в две строки: 'ЗИМНЯЯ' над 'ЛИХОРАДКА'
    local above = data.titleHeaders
    if type(above) == 'table' then
        local parts = {}
        for _, part in ipairs(above) do parts[#parts + 1] = clean(type(part) == 'table' and part.title or part, TITLE) end
        above = table.concat(parts, ' ')
    end
    local title = U.cut(((clean(above, TITLE) or '') .. ' ' .. clean(data.title, TITLE)):gsub('^ ', ''), TITLE)
    local color = type(data.color) == 'string' and data.color:match('^#?(%x%x%x%x%x%x)')
    return { title = title, time = time, items = items, color = color and tonumber(color, 16) }
end

---------------------------------------------------------------------- поймать окно

-- Пакеты придерживаем, пока не станет ясно, что это: { codes, rewards, at, data, view }. codes: они сами по
-- порядку, на случай, если их придётся вернуть странице. view: страницу попросили показать.
local caught
local closing    -- попросили сервер закрыть окно: { item, at, tries }
local play       -- окно открыли кликом по плашке: { item }
local queue = {} -- отдать странице в следующем кадре: прямо из пакета слать другой нельзя

local since -- когда вошёл в мир
local function atLogin() return account.online and (not since or os.clock() - since < LOGIN) end
function A.active() return config.adverts and plates.ready() end

local function show(codes) for _, code in ipairs(codes) do queue[#queue + 1] = code end end
local function release()
    if not caught then return end
    show(caught.codes)
    caught = nil
end
local function cursorCode(on) return ("window.executeEvent('%s', '[%s, %s]');"):format(CURSOR, tostring(on), tostring(on)) end

-- Убрать окно, открытое кликом. keep: сервер уже открыл на его месте другое.
local function finish(keep)
    if not play then return end
    play = nil
    if not keep then show { "window.executeEvent('event.setActiveView', '[null]');", cursorCode(false) } end
end

local function onView(name)
    if name == PAGE then return end
    if name then note('страница ' .. tostring(name)) end
    if closing and not name then
        note('сервер закрыл окно')
        closing = nil
    end
    if play then finish(name ~= nil) end
    -- сервер передумал и открывает другое
    if caught and caught.view then caught.view = not caught.data end
    if caught and not caught.data then caught = nil end
end

G.events.on(nil, 'onReceivePacket', function(id, bs)
    if id ~= 220 or own or not config.adverts or not (closing or play or caught or #queue > 0 or atLogin()) then return end
    local code = read(bs)
    if not code then return end
    local event, args = parse(code)
    args = type(args) == 'table' and args or {}
    if event == CURSOR then -- окна не будет, значит, и курсор не нужен
        if not (caught or closing) or not code:find('true', 1, true) then return end
        if caught then table.insert(caught.codes, code) end
        return false
    end
    local view = event == 'event.setActiveView'
    if view and args[1] ~= PAGE then return onView(args[1]) end
    if #queue > 0 then queue[#queue + 1] = code return false end -- не обгоняем то, что ещё не отдали
    local data = event == 'event.rewardBanner.initializeData'
    local rewards = event == 'event.rewardBanner.initializeRewards'
    if not view and not data and not rewards or not A.active() or not atLogin() then return end
    if data and not isAdvert(args[1]) then -- настоящая награда
        note('награда, не трогаю: ' .. tostring(type(args[1]) == 'table' and clean(args[1].buttonName, 40)))
        if not caught then return end
        release()
        queue[#queue + 1] = code
        return false
    end
    if rewards and not caught then return end
    caught = caught or { codes = {}, rewards = {} }
    caught.at = os.clock()
    table.insert(caught.codes, code)
    if view then caught.view = true end
    if data then caught.data = args[1] end
    if rewards then
        for _, item in ipairs(type(args[1]) == 'table' and args[1] or {}) do table.insert(caught.rewards, item) end
    end
    return false
end)

-- Что страница отвечает серверу. Окно, открытое кликом, на сервере уже закрыто: про него он знать не должен.
G.events.on(nil, 'onSendPacket', function(id, bs)
    if id ~= 220 or own or not config.adverts then return end
    local text
    raknetBitStreamResetReadPointer(bs)
    if raknetBitStreamGetNumberOfUnreadBits(bs) >= 40 then
        raknetBitStreamReadInt8(bs)
        if raknetBitStreamReadInt8(bs) == 18 then
            local length = raknetBitStreamReadInt16(bs)
            local left = math.floor(raknetBitStreamGetNumberOfUnreadBits(bs) / 8) - length
            if length > 0 and left >= 0 and left <= 16 then
                if play and length < 80 then text = raknetBitStreamReadString(bs, length) else raknetBitStreamIgnoreBits(bs, length * 8) end
                tail = {}
                for i = 1, left do tail[i] = raknetBitStreamReadInt8(bs) end
            end
        end
    end
    raknetBitStreamResetReadPointer(bs)
    if not play or not text then return end
    if text == 'rewardBanner.getReward' or text == 'rewardBanner.close' then
        finish()
        return false
    elseif text == 'onActiveViewChanged|' .. PAGE then
        return false
    end
end)

---------------------------------------------------------------------- плашка и клик

local function put(item)
    for _, old in ipairs(A.shown) do -- сервер прислал ту же рекламу ещё раз: плашка уже есть
        if not item.sample and not old.sample and old.ad.title == item.ad.title and old.ad.time == item.ad.time then return plates.ready() end
    end
    item.records = plates.advert(item.ad, config.advertStyle)
    if not item.records then return false end
    table.insert(A.shown, 1, item)
    A.shown[MANY + 1] = nil
    return true
end

-- Показать само окно, каким его прислал сервер, только с кнопкой «Закрыть».
function A.open(item)
    item = item or A.shown[1]
    if not item or item.sample or play then return end
    if sampIsChatInputActive() then sampSetChatInputEnabled(false) end
    note('открыл из чата: ' .. item.ad.title)
    play = { item = item }
    show { cursorCode(true) }
    for _, code in ipairs(item.codes) do
        -- отсчёт перед кнопкой придуман для входа, здесь ждать нечего
        if not code:find(CURSOR, 1, true) then
            code = code:gsub('("time"%s*:%s*)%d+', '%10', 1)
            show { (code:gsub('("buttonName"%s*:%s*)"[^"\\]*"', '%1"' .. (valid(code) and 'Закрыть' or U.cp('Закрыть')) .. '"', 1)) }
        end
    end
end

-- Образец для меню.
function A.sample()
    return put { sample = true, ad = describe({ title = 'WINTER CROWN', endDateText = '18 дней 7 часов' },
        { { title = 'Транспорт', value = 'Zeekr 9X' }, { title = 'AZ-Coins', value = '3490' }, { title = 'Предмет', value = 'Талисман удачи' } }) }
end

local mouse = { x = -1, y = -1 }
local function under()
    if #A.shown == 0 or not win.cursorShown() then return end
    for _, item in ipairs(A.shown) do if plates.under(item.records, mouse.x, mouse.y) then return item end end
end

local esc = false -- Esc закрыл наше окно: его отпускание игре тоже не нужно
local function onKey(message, key)
    if key ~= 27 then return end
    if message == 0x101 and esc then
        esc = false
        consumeWindowMessage(true, false)
    elseif message == 0x100 and play then
        esc = true
        consumeWindowMessage(true, true)
        G.events.guard(nil, 'реклама', finish)
    end
end
addEventHandler('onWindowMessage', function(message, wparam, lparam)
    if message == 0x100 or message == 0x101 then return onKey(message, wparam) end
    if message ~= 0x200 and message ~= 0x201 or #A.shown == 0 then return end
    local x, y = lparam % 65536, math.floor(lparam / 65536) % 65536
    mouse.x, mouse.y = x >= 32768 and x - 65536 or x, y >= 32768 and y - 65536 or y
    if message == 0x200 or G.menu.open or play then return end
    local item = under()
    if not item then return end
    consumeWindowMessage(true, true)
    G.events.guard(nil, 'реклама', A.open, item)
end)

account.on(nil, 'leave', function()
    if play then finish() end
    since, caught, closing = nil, nil, nil
    A.shown = {}
end)

-- Просим сервер закрыть окно, как это делает сама страница. Не ответил: у окна бывает отсчёт перед кнопкой, просим
-- после него. Не вышло и так: пусть лучше будет окно, чем игра, которая его ждёт.
local function askClose(now)
    local item = closing.item
    local wait = closing.tries == 1 and math.max(ANSWER, (tonumber(item.data.time) or 0) + 0.5) or ANSWER
    if now - closing.at < math.min(wait, 12) then return end
    if closing.tries >= TRIES then
        note('сервер не закрыл окно, вернул его на экран')
        closing = nil
        return show(item.codes)
    end
    closing.at, closing.tries = now, closing.tries + 1
    toServer('rewardBanner.close')
end

G.events.tick(function(now)
    if account.spawned then since = since or now end
    if #queue > 0 then
        local list = queue
        queue = {}
        for _, code in ipairs(list) do toPage(code) end
    end
    if closing then askClose(now) end
    local age = caught and now - caught.at or 0
    if caught and not (caught.view and caught.data) then
        if age > HOLD then release() end -- пришло не всё: пусть страница решает сама
    elseif caught and age > SETTLE then
        if not closing then -- серверу отвечаем сразу, а плашка подождёт сообщение при входе
            closing = { item = caught, at = now, tries = 1 }
            note('реклама: ' .. (clean(caught.data.title, TITLE) or '?') .. ', кнопка ' .. (clean(caught.data.buttonName, 40) or 'без надписи'))
            toServer('rewardBanner.close')
        end
        A.waiting = caught
        caught = nil
    end
    local item = A.waiting
    if item and (not G.hello.pending or now - item.at > 20) then
        A.waiting = nil
        item.ad = describe(item.data, item.rewards)
        if not put(item) then G.chat.say(('Реклама Аризоны: %s.'):format(item.ad.title)) end
    end
    local over = under()
    if over ~= A.over then
        if A.over then plates.hot(A.over.records, false) end
        if over then plates.hot(over.records, true) end
        A.over = over
    end
end)

return A
