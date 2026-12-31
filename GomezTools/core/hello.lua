-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Блок при входе: одно сообщение после авторизации вместо россыпи при запуске. Пока ты не вошёл на
-- сервер, проект сам в чат ничего не пишет. После входа ждём, пока у всех блоков станет ясно, как дела,
-- и показываем всё разом: ник, что работает, как открыть меню. После перезахода так же.
--
-- Блок проекта отвечает функцией status() (рядом с title и tick):
--   nil, если сказать нечего, или { name = 'OBS', text = 'подключён', state = 'on' }
--   state: on работает, off выключено, bad не вышло, slow ещё не готово, look работает, но надо взглянуть
--   wait = true: ответ ещё может поменяться, подожди меня
-- Сообщение о запуске, которое в блок не влезает, говори через G.hello.later: оно придёт сразу после него.
local G = ...
local U, theme, account = G.util, G.theme, G.account
local config = theme.config

local hello = { pending = true, told = {} } -- told: что уже сказано про каждый блок, имя папки -> state

local SETTLE, LIMIT = 3, 15 -- сек после спавна: раньше не показываем, чтобы не утонуть в приветствии сервера, и дольше никого не ждём
local WIDE = 80             -- знаков в строке с состояниями, дальше следующая
local ORDER = { 'hud', 'obs', 'afk', 'gov', 'nicks', 'guard' } -- в таком порядке стоят в блоке, новые после них
local TITLES = { hud = 'HUD', nicks = 'Плашки ников', afk = 'Анти-АФК', obs = 'OBS', gov = 'Гос. волна', call = 'Тебя зовут', dialogs = 'Диалоги', tune = 'Автонастройка' }
local FAILED = { nicks = 'не работают' } -- у остальных «не работает»
local DOTS = { on = 0x5FD68A, off = 0x8FA3AD, bad = 0xFF7D75, slow = 0xE9BF62, look = 0xE9BF62 }
local TONES = { bad = 'red', slow = 'yellow', look = 'yellow' }

------------------------------------------------------------------ как дела у блоков

-- Ошибка в самом ответе блок не останавливает: он работает, просто сказать о нём нечего.
local function ask(block)
    if not block.running or not block.status then return end
    local ok, item = pcall(block.status)
    if ok then return item end
    U.log(('[%s] status: %s'):format(block.id, tostring(item)))
end

local function collect()
    local list, wait = {}, false
    local function add(id, item)
        item.id = id
        list[#list + 1] = item
        wait = wait or item.wait == true
    end
    for _, block in ipairs(G.blocks) do
        local item = ask(block)
        if item then add(block.id, item) end
        if block.broken then
            block.told = os.clock() -- отдельной строкой об этом уже не пишем
            add(block.id, { name = block.title, broken = true })
        end
    end
    local ok, watch = pcall(G.guard.status)
    if ok and watch then add('guard', watch) end
    for _, item in ipairs(G.problems) do add(item.id, { name = TITLES[item.id] or item.id, broken = true }) end

    local place = {}
    for i, id in ipairs(ORDER) do place[id] = i end
    for i, item in ipairs(list) do
        if item.broken then item.text, item.state = FAILED[item.id] or 'не работает', 'bad' end
        item.place = (place[item.id] or #ORDER + 1) * 100 + i
    end
    table.sort(list, function(a, b) return a.place < b.place end)
    return list, wait
end

------------------------------------------------------------------------ сам блок

-- Как открыть меню: команда и клавиша, что из них есть.
local function menuParts(broken)
    local key = G.hotkeys.get('menu').key ~= 0 and G.hotkeys.text('menu') or nil
    local parts = { { text = 'Меню: ', tone = 'dim' } }
    if not G.command.taken then parts[2] = { text = '/' .. G.command.NAME, tone = 'accent' } end
    if key and parts[2] then parts[3] = { text = ' или ', tone = 'dim' } end
    if key then parts[#parts + 1] = { text = key, tone = 'accent' } end
    if broken then parts[#parts + 1] = { text = ', текст ошибки в «Настройках тулса», «О проекте»', tone = 'dim' } end
    return parts
end

local function card(list, bad, broken)
    local rows = { { { text = account.nick or 'Не в игре', nick = true, line = true } } }
    if account.uid then table.insert(rows[1], { text = ' UID ' .. account.uid, tone = 'dim' }) end
    if bad then table.insert(rows[1], { text = 'Не всё запустилось', tone = 'yellow', line = true, join = ', ' }) end
    local length = math.huge
    for _, item in ipairs(list) do
        local size = U.len(item.name .. item.text) + 5
        if length + size > WIDE then rows[#rows + 1], length = {}, 0 end
        local row = rows[#rows]
        local part = { text = item.name, gap = #row > 0 and 13 or 0, join = ', ' }
        part[item.state == 'off' and 'ring' or 'dot'] = DOTS[item.state]
        row[#row + 1] = part
        row[#row + 1] = { text = ' ' .. item.text, tone = TONES[item.state] or 'dim' }
        length = length + size
    end
    rows[#rows + 1] = menuParts(broken)
    return rows
end

-- То же одной строкой обычного текста: для чата, который плашек не рисует.
local function plain(list, broken)
    local text = {}
    for i, item in ipairs(list) do
        text[i] = item.name .. ' ' .. (item.state == 'bad' and '{FF6B6B}' .. item.text .. '{FFFFFF}' or item.text)
    end
    local menu = ''
    for _, part in ipairs(menuParts(broken)) do
        menu = menu .. (part.tone == 'accent' and theme.tag 'accent' .. part.text .. '{FFFFFF}' or part.text)
    end
    return (#text > 0 and table.concat(text, ', ') .. '. ' or '') .. menu .. '.'
end

local again -- блок ушёл плашкой, но чат мог её не узнать: тогда повторим обычным текстом

function hello.show()
    local list = collect()
    local bad, broken = false, false
    for _, item in ipairs(list) do
        bad = bad or item.state == 'bad' or item.state == 'slow'
        broken = broken or item.broken == true
    end
    if G.plates.card(card(list, bad, broken), bad and 'warn' or 'info') then
        again = { text = plain(list, broken), till = os.clock() + 20 }
    else
        G.chat.say(plain(list, broken), nil, bad and 'warn' or 'info')
    end
end

----------------------------------------------------------------------- когда его пора

local queue = {}

-- Сообщение о запуске: пока блок при входе не показан, придержим.
function hello.later(text, source, kind)
    if not hello.pending then return G.chat.say(text, source, kind) end
    for _, item in ipairs(queue) do if item[1] == text and item[2] == source then return end end
    if #queue < 12 then queue[#queue + 1] = { text, source, kind } end
end

-- Про кого сказали «ещё загружается»: если у него так и не вышло, скажем об этом. Когда выйдет, блок
-- напишет сам.
local slow
local function watch(now)
    if not slow or now < slow.at then return end
    slow.at = now + 1
    for id in pairs(slow.list) do
        local item = ask(G.byId[id])
        if not item or item.state ~= 'slow' then
            slow.list[id] = nil
            if item then hello.told[id] = item.state end
            if item and item.state == 'bad' then G.chat.warn(item.text .. '.', item.name) end
        end
    end
    if not next(slow.list) or now > slow.till then slow = nil end
end

local since -- когда вошёл
account.on(nil, 'leave', function() hello.pending, hello.told, since, slow = true, {}, nil, nil end)

local nextCheck = 0
G.events.tick(function(now)
    if again then
        if G.plates.reason then G.chat.say(again.text) end
        if G.plates.reason or now > again.till then again = nil end
    end
    watch(now)
    if not hello.pending or now < nextCheck then return end
    nextCheck = now + 0.2
    if not account.spawned then since = nil return end
    since = since or now
    if now - since < SETTLE then return end
    local list, wait = collect()
    if wait and now - since < LIMIT then return end

    hello.pending, hello.told = false, {}
    local bad, late = false, {}
    for _, item in ipairs(list) do
        hello.told[item.id] = item.state
        bad = bad or item.state == 'bad'
        if item.state == 'slow' then late[item.id] = true end
    end
    if next(late) then slow = { list = late, at = now + 1, till = now + 60 } end
    if config.greeting or bad then hello.show() end
    local held = queue
    queue = {}
    for _, item in ipairs(held) do G.chat.say(item[1], item[2], item[3]) end
end)

return hello
