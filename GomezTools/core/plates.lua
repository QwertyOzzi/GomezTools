-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Сообщения проекта в чате: каждое целиком лежит на плашке в стиле GomezTools. Впереди имя блока, а у
-- сообщений самого проекта и у блока при входе бот из лого. Рисует плашку код из core\native.lua прямо
-- в чате Аризоны, а здесь решается, что на ней написано и какими цветами.
-- Если чата Аризоны нет или он обновился, сообщения идут обычным цветным текстом, см. core\chat.lua.
local G = ...
local U, theme, native, win = G.util, G.theme, G.native, G.win
local ffi = require 'ffi'
local floor = math.floor

local MARK  = '[GomezTools]' -- по этой подписи чат узнаёт наши строки, на плашке её нет
local WIDE  = 104            -- знаков на одной плашке, длинное продолжается следующей строкой
local STAMP = 0x8B949E       -- время слева от плашки
local FAINT = 0x555D66       -- оно же у второй и следующих строк блока: видно, что сообщение одно
local PIECES, RECORDS, CARDS, LINES = 16, 256, 8, 8
local LINE, NICK, DOT, RING, BOT = 1, 2, 4, 8, 16 -- особые части: перед этой черта, это ник со своей плашкой, перед этой точка, вместо этой бот
local PILL, BUTTON, FLAT = 32, 64, 128           -- у рекламы: слово на цветной подложке, кнопка, буквы без тени
local AFTER = 8              -- отступ после бота

local DIM = 0xA9C3CF         -- имя блока
local TINT = { red = 0xFFA8A0, green = 0x86E3A2, yellow = 0xF0CF87 } -- слова вроде «включён»

-- Вид события: номер для машинного кода, три цвета, которые медленно переливаются, и цвет глаз бота.
local KINDS = {
    info = { id = 0 }, -- от цвета проекта, считается в repaint
    ok   = { id = 1, 0x145243, 0x173A3C, 0x1C3450, eye = TINT.green },
    warn = { id = 2, 0x54431B, 0x3A3222, 0x4B3A2C, eye = TINT.yellow },
    err  = { id = 3, 0x5C2A30, 0x3B2430, 0x4B2744, eye = TINT.red },
}

local plates = {}
local config = theme.config

------------------------------------------------------------------------- цвета

local function cooler(rgb) -- соседний цвет на круге, в сторону синего: из голубого синий, из красного сиреневый
    local r, g, b = theme.parts(rgb)
    local high, low = math.max(r, g, b), math.min(r, g, b)
    local d, h = high - low, 0
    if d == 0 then return rgb end
    if high == r then h = (g - b) / d % 6 elseif high == g then h = (b - r) / d + 2 else h = (r - g) / d + 4 end
    h = (h + (h >= 1 and h < 4 and 0.9 or -0.9)) % 6
    local x = low + d * (1 - math.abs(h % 2 - 1))
    local set = ({ { high, x, low }, { x, high, low }, { low, high, x }, { low, x, high }, { x, low, high }, { high, low, x } })[floor(h) + 1]
    return floor(set[1]) * 65536 + floor(set[2]) * 256 + floor(set[3])
end

local painted
local function repaint()
    if painted == theme.accent then return end
    painted = theme.accent
    KINDS.info[1] = theme.mix(0x10161C, painted, 0.27)
    KINDS.info[2] = theme.mix(0x182230, painted, 0.10)
    KINDS.info[3] = theme.mix(0x30323C, cooler(painted), 0.16)
    KINDS.info.eye = theme.eye()
    for _, kind in pairs(KINDS) do
        for i = 1, 3 do native.plates.ramp[kind.id][i - 1] = kind[i] end
        native.plates.eye[kind.id] = kind.eye
    end
end

-- На какой цвет похож код из текста: red, green, yellow, gray, white или nil.
local function look(rgb)
    local r, g, b = theme.parts(rgb)
    if math.max(r, g, b) - math.min(r, g, b) < 30 then return r > 200 and 'white' or 'gray' end
    if r >= 200 and g <= 130 and b <= 130 then return 'red' end
    if g >= 150 and g > r + 40 and g > b + 40 then return 'green' end
    if r >= 200 and g >= 150 and b <= 150 then return 'yellow' end
end

local function tone(rgb)
    if not rgb then return 0xFFFFFF end
    if rgb == theme.accent or rgb == 0x00E5FF then return theme.mix(theme.accent, 'white', 0.5) end
    local name = look(rgb)
    return name == 'white' and 0xFFFFFF or name == 'gray' and DIM or TINT[name] or theme.mix(rgb, 'white', 0.35)
end

-- Блоки говорят вид события сами. Двигатель HUD о плашках не знает, за него решают слова и цвет.
local BAD, GOOD = { 'ошибк', 'не удалось', 'не найден', 'не смогл', 'недоступ' }, { 'успешно', 'сохран' }
function plates.guess(text)
    local plain = U.lower(U.noColors(text))
    for _, word in ipairs(BAD) do if plain:find(word, 1, true) then return 'err' end end
    local on, off = plain:find('включ', 1, true) or math.huge, math.huge
    for _, word in ipairs { 'выключ', 'отключ', 'отменен' } do off = math.min(off, plain:find(word, 1, true) or math.huge) end
    for hex in text:gmatch('{(%x%x%x%x%x%x)}') do
        local rgb = tonumber(hex, 16)
        local name = look(rgb)
        if name == 'red' then return off < math.huge and 'warn' or 'err' end
        if name == 'green' then return 'ok' end
        if rgb == theme.warn or rgb == 0xFFCC00 then return 'warn' end
    end
    if off < on then return 'warn' elseif on < off then return 'ok' end
    for _, word in ipairs(GOOD) do if plain:find(word, 1, true) then return 'ok' end end
    return 'info'
end

------------------------------------------------------------------ текст по частям

local CHAR = '[%z\1-\127\194-\244][\128-\191]*'
local function length(text) return select(2, text:gsub(CHAR, '')) end

-- '/gomez obs rec' -> команда цветом проекта, даже если её никто не покрасил
local function commands(list)
    local result = {}
    for _, part in ipairs(list) do
        local at = 1
        while not part.color do
            local from, to = part.text:find('/gomez[%w%s/<>%-]*', at)
            if not from then break end
            to = to - #part.text:sub(from, to):match('%s*$')
            result[#result + 1] = { text = part.text:sub(at, from - 1) }
            result[#result + 1] = { text = part.text:sub(from, to), color = theme.accent }
            at = to + 1
        end
        result[#result + 1] = { text = part.text:sub(at), color = part.color }
    end
    for i = #result, 1, -1 do if result[i].text == '' then table.remove(result, i) end end
    return result
end

-- 'Меню: {00E5FF}/gomez{FFFFFF}.' -> { { text, color }, ... }
local function split(text)
    local list, color, at = {}, nil, 1
    while true do
        local from, to, hex = text:find('{(%x%x%x%x%x%x)}', at)
        local part = text:sub(at, (from or 0) - 1)
        if part ~= '' then list[#list + 1] = { text = part, color = color } end
        if not from then break end
        color, at = tonumber(hex, 16), to + 1
    end
    -- цвет на всё сообщение плашке не нужен: вид события и так виден по фону
    local same, painted = true, nil
    for _, part in ipairs(list) do
        if part.text:find('%S') then
            if painted == nil then painted = part.color or false end
            same = same and painted == (part.color or false)
        end
    end
    for _, part in ipairs(list) do
        if same or part.color and look(part.color) == 'white' then part.color = nil end
    end
    return commands(list)
end

-- Где перенести длинную строку: лучше после точки, иначе после слова.
local function breakAt(plain, limit)
    local count, word, stop, hard = 0, nil, nil, nil
    for at, char in plain:gmatch('()(' .. CHAR .. ')') do
        count = count + 1
        if count > limit then return stop or word or hard end
        hard = at - 1
        if char == ' ' then
            word = at
            if count > limit * 0.4 and plain:sub(at - 1, at - 1):find('[%.!|]') then stop = at end
        end
    end
end

-- Список частей -> строки не длиннее limit знаков, у первой свой предел: на ней подпись.
local function wrap(list, limit, first)
    local lines = {}
    while #list > 0 do
        list[1].text = list[1].text:gsub('^%s+', '')
        local plain = ''
        for _, part in ipairs(list) do plain = plain .. part.text end
        local at = breakAt(plain, #lines == 0 and first or limit)
        if not at then lines[#lines + 1] = list; break end
        local head, tail = {}, {}
        for _, part in ipairs(list) do
            if at >= #part.text then
                head[#head + 1] = part
            elseif at <= 0 then
                tail[#tail + 1] = part
            else
                head[#head + 1] = { text = part.text:sub(1, at), color = part.color }
                tail[#tail + 1] = { text = part.text:sub(at + 1), color = part.color }
            end
            at = at - #part.text
        end
        lines[#lines + 1], list = head, tail
    end
    for _, line in ipairs(lines) do line[#line].text = line[#line].text:gsub('%s+$', '') end
    return lines
end

-- Ники из вкладки «Плашки»: внутри сообщения они остаются своими плашками.
local function names()
    local list, shared = {}, native.shared
    for i = 0, shared.count - 1 do
        if shared.nick[i].on ~= 0 then list[#list + 1] = ffi.string(shared.nick[i].name) end
    end
    table.sort(list, function(a, b) return #a > #b end)
    return list
end

local function findNick(text, list, from)
    local best, last
    for _, name in ipairs(list) do
        local a, b = text:find(name, from, true)
        while a do
            local before, after = a > 1 and text:sub(a - 1, a - 1) or '', text:sub(b + 1, b + 1)
            if not before:find('[%w_]') and not after:find('[%w_]') then break end
            a, b = text:find(name, b + 1, true)
        end
        if a and (not best or a < best) then best, last = a, b end
    end
    return best, last
end

------------------------------------------------------------- разметка для чата

local index, turnOf = {}, 0
local kept = {} -- разметка последнего блока: её новыми сообщениями не затираем

-- Забыть давний блок: строки, которые от него ещё остались в чате, станут обычными плашками.
local function forget(card)
    for i = 0, RECORDS - 1 do
        if native.plates.record[i].card == card then native.plates.record[i].card = 0 end
    end
end

-- Чат держит строки в UTF-8 или в кодировке игры, мы этого не знаем и описываем обе.
-- card, line: номер блока и строка в нём, у обычного сообщения их нет.
local function describe(text, kind, list, offset, card, line)
    local hash = native.hash(text)
    local key = hash .. ' ' .. #text
    local i = index[key]
    if not i then
        while kept[turnOf] do turnOf = (turnOf + 1) % RECORDS end
        i = turnOf
        turnOf = (turnOf + 1) % RECORDS
        for old, at in pairs(index) do if at == i then index[old] = nil end end
        index[key] = i
    end
    if card then kept[i] = true end
    local record = native.plates.record[i]
    if record.card > 0 then forget(record.card) end -- без одной строки блок уже не соберётся
    record.size = 0 -- пока пишем, строка не узнаётся
    record.kind, record.count, record.hits, record.shown = KINDS[kind].id, #list, 0, 0
    record.card, record.line, record.hot, record.drawn = card or 0, line or 0, 0, 0
    record.tick = math.max(win.ticks(), 1)
    for n, part in ipairs(list) do
        local piece = record.piece[n - 1]
        piece.from, piece.to = offset(part.from), offset(part.to)
        piece.before, piece.color, piece.kind = part.before, part.color, part.kind
    end
    record.hash, record.size, native.plates.index[i] = hash, #text, hash
    return record
end

local checked, waiting = false, nil

-- Плашки рисует машинный код внутри чата, и если он с ним не поладит, упадёт вся игра. Поэтому
-- первые секунды с новой версией чата или проекта это проба: она отмечена в настройках на диске.
-- Отметка осталась, значит, игра на пробе оборвалась. Но так же выглядит и быстрый выход: игра часто
-- закрывается сразу, не дав скриптам договорить. Поэтому выключаем плашки со второго обрыва подряд.
local TRIAL = 15 -- сек
local ENOUGH = 6 -- сек с первой нарисованной плашки: не упала сразу, не упадёт и потом
local STRIKES = 2
local trialFrom, drawnFrom

local function tried() return config.platesOk == G.version .. ' ' .. native.chatVersion() end

-- lines: чат правим только затем, чтобы слышать строки, плашек в нём нет
local function beginTrial(lines)
    if trialFrom or not lines and tried() or G.events.left() then return end
    trialFrom, drawnFrom = os.clock(), nil
    config.platesTrial = true
    G.store.save()
    G.store.flush()
end

local function endTrial()
    config.platesTrial = nil
    G.store.save()
end
function plates.trial() beginTrial(true) end

-- Строка для чата и список её частей. sign: что на месте подписи, BOT или 0 (буквы). Без него ничего.
local function compose(sign)
    local row = { raw = MARK, list = {} }
    function row.add(text, color, before, flags)
        local list = row.list
        row.raw = row.raw .. text
        if #list == PIECES then list[#list].to = #row.raw; return end -- больше частей не поместится
        list[#list + 1] = { from = #row.raw - #text, to = #row.raw, color = color, before = before or 0, kind = flags or 0 }
    end
    function row.skip(text) row.raw = row.raw .. text end -- есть в строке, но не на плашке
    if sign then row.list[1] = { from = 1, to = #MARK - 1, color = 0xFFFFFF, before = 0, kind = sign } end
    return row
end

local pushed -- разметка последней отправленной строки, в двух кодировках
local function push(row, kind, card, line)
    if not card and kept[index[native.hash(row.raw) .. ' ' .. #row.raw]] then
        row.skip ' #0' -- точно такая же строка стоит в блоке при входе: его разметку не трогаем
    end
    local raw = row.raw
    local short = U.cp(raw)
    local a = describe(raw, kind, row.list, function(at) return at end, card, line)
    -- без кириллицы обе записи одинаковые, и вторая разметка стёрла бы первую вместе с её блоком
    local b = short == raw and a or describe(short, kind, row.list, function(at) return #U.cp(raw:sub(1, at)) end, card, line)
    if not checked then waiting = waiting or { a, b, calls = native.plates.calls, at = os.clock() } end
    beginTrial()
    pushed = { a, b }
    sampAddChatMessage(short, (line or 0) > 0 and FAINT or STAMP)
end

local function send(line, signed, source, kind, nicks)
    local named = signed and source
    local row = compose(signed and not named and BOT)
    local add = row.add
    local gap, flags = signed and AFTER, 0 -- что перед первой частью текста: отступ от бота или черта после имени блока
    if named then
        row.skip ' '
        add(source, DIM)
        row.skip ':'
        gap, flags = 14, LINE
    end
    row.skip ' '
    for _, part in ipairs(line) do
        local at, color = 1, tone(part.color)
        while at <= #part.text do
            local from, to = findNick(part.text, nicks, at)
            local plain = part.text:sub(at, (from or 0) - 1)
            if plain ~= '' then
                add(plain, color, gap, flags)
                gap, flags = nil, 0
            end
            if not from then break end
            add(part.text:sub(from, to), 0xFFFFFF, gap, flags + NICK)
            gap, flags, at = nil, 0, to + 1
        end
    end
    push(row, kind)
end

-- Показать сообщение плашкой. source: имя блока, more: продолжение прошлого, без подписи.
-- Вернёт false, если плашек сейчас нет: тогда чат скажет то же обычным текстом.
function plates.say(text, source, kind, more)
    if not plates.ready() then return false end
    repaint()
    text = U.utf(U.cp(text)):gsub('%s+', ' ') -- ровно то, что увидит чат
    kind = kind == 'on' and 'ok' or kind == 'off' and 'warn' or kind
    kind = KINDS[kind] and kind or more and plates.last or plates.guess(text)
    plates.last = kind
    local nicks = names()
    local first = more and WIDE or WIDE - (source and length(source) + 2 or 3) -- у первой ещё имя блока или бот
    for i, line in ipairs(wrap(split(text), WIDE, first)) do
        send(line, not more and i == 1, source, kind, nicks)
    end
    return true
end

-- Блок: одна плашка на несколько строк чата. rows: строки, каждая это список частей
-- { text, tone = 'dim' | 'accent' | 'red' | 'yellow', line = черта перед, nick = своя плашка, dot = 0x5FD68A
-- или ring = 0x8FA3AD точка перед, gap = отступ, join = что стоит перед частью в обычном тексте }.
-- Первая строка идёт с подписью, а слева на всю высоту блока сидит бот. В чате блок на строку выше, чем
-- в нём текста: это воздух сверху и снизу. На лишней строке версия, видно её только в файле чата или если
-- блок развалился. Вернёт false, если плашек сейчас нет.
local LOOK = { dim = DIM, red = TINT.red, yellow = TINT.yellow, green = TINT.green }
local cards = 0
function plates.card(rows, kind)
    if not plates.ready() then return false end
    repaint()
    cards = cards + 1
    local at = (cards - 1) % CARDS
    local card = native.plates.card[at]
    ffi.fill(card, ffi.sizeof 'gt_card')
    forget(at + 1)
    card.lines = math.min(#rows + 1, LINES)
    kept = {}
    local nicks = names()
    for i = 1, card.lines do
        local parts = i < card.lines and rows[i] or { { text = 'Версия ' .. G.version, tone = 'dim' } }
        local row = compose(i == 1 and 0)
        row.skip ' '
        for n, part in ipairs(parts) do
            local flags, before = 0, part.gap or 0
            if part.line then flags, before = LINE, 14 end
            if part.nick and findNick(part.text, nicks, 1) then flags = flags + NICK end
            if part.dot then flags = flags + DOT + part.dot * 256 end
            if part.ring then flags = flags + RING + part.ring * 256 end
            if n > 1 and part.join then row.skip(part.join) end
            row.add(part.text, part.tone == 'accent' and tone(theme.accent) or LOOK[part.tone] or 0xFFFFFF, before, flags)
        end
        -- у прошлого блока могла быть такая же строка, а разметка у них разная: различаем их номером
        if cards > 1 then row.skip(' #' .. cards) end
        push(row, kind, at + 1, i - 1)
    end
    return true
end

------------------------------------------------------------------------ реклама

-- Реклама Аризоны вместо окна (core\advert.lua). У неё свой вид, чтобы не путать её с сообщениями GomezTools.
-- ad: { title, time, items = { ... }, button, color }, всё это берётся из самого окна. style: 'window', 'ticket'
-- или 'strip'. Вернёт список разметок: по ним видно, где плашка сейчас стоит и что на неё навели мышь.
local WINDOW, TICKET, STRIP = 1, 2, 3
local STYLE = { window = WINDOW, ticket = TICKET, strip = STRIP }
local RED = 0xE3123F

-- Цвета окна идут от главного цвета рекламы: у зимней она ледяная, у другой обновы будет своя.
local function skinOf(look, color)
    if look == TICKET then return { 0xFFD873, 0xFBB540, 0xF0862B, 0x7A4206 } end
    local r, g, b = theme.parts(color or 0xA9F0FF)
    local high, low = math.max(r, g, b, 1), math.min(r, g, b)
    if (high - low) / high < 0.4 then return { 0x1D5FA8, 0x123A73, 0x0B1230, 0x8FDFFF }, theme.mix(color or 0xA9F0FF, 'white', 0.1) end
    local function shade(part) return floor(r * part / high) * 65536 + floor(g * part / high) * 256 + floor(b * part / high) end
    return { shade(165), shade(92), theme.mix(0x0B1024, shade(60), 0.35), shade(255) }, theme.mix(shade(255), 'white', 0.62)
end

function plates.advert(ad, style)
    if not plates.ready() then return end
    repaint()
    local look = STYLE[style] or WINDOW
    local skin, bright = skinOf(look, ad.color)
    local rows, records = {}, {}
    local function part(text, color, before, flags, under) return { text = text, color = color, before = before or 0, flags = (flags or 0) + (under or 0) * 256 } end
    if look == STRIP then
        rows[1] = { part('РЕКЛАМА', 0xFFFFFF, 0, PILL + FLAT, RED), part(ad.title, bright, 20) }
        if ad.time then table.insert(rows[1], part(ad.time, 0xC9DBEA, 10)) end
        table.insert(rows[1], part(ad.short or 'Открыть', 0x11151F, 24, BUTTON + FLAT, 0xFFFFFF))
    else
        local flat = look == TICKET and FLAT or 0
        local ink, soft, dot = bright, 0xC9DBEA, theme.mix(skin[2], 'white', 0.35)
        if look == TICKET then ink, soft, dot = 0x2A1602, 0x4A2A05, 0x8A5410 end
        rows[1] = { part(ad.title, ink, 0, flat) }
        if ad.time then
            table.insert(rows[1], look == TICKET and part(ad.time, 0xA3200F, 10, FLAT) or part(ad.time, 0xFFFFFF, 17, PILL + FLAT, RED))
        end
        table.insert(rows[1], part(ad.button or 'Открыть', look == TICKET and 0x2A1602 or 0x11151F, 14, BUTTON + FLAT, 0xFFFFFF))
        if ad.items and #ad.items > 0 then
            rows[2] = {}
            for i, item in ipairs(ad.items) do rows[2][i] = part(item, soft, i > 1 and 5 or 0, flat + (i > 1 and DOT or 0), i > 1 and dot or 0) end
        end
    end
    local card, at
    if look ~= STRIP then
        cards = cards + 1
        at = (cards - 1) % CARDS
        card = native.plates.card[at]
        ffi.fill(card, ffi.sizeof 'gt_card')
        forget(at + 1)
        card.lines = #rows + 1
        kept = {}
        rows[#rows + 1] = { part('Реклама Аризоны', 0xFFFFFF) } -- лишняя строка, см. plates.card
    end
    for i, parts in ipairs(rows) do
        local row = compose()
        row.skip ' '
        for n, one in ipairs(parts) do
            if n > 1 then row.skip(', ') end
            row.add(one.text, one.color, one.before, one.flags)
        end
        row.skip(' #' .. (card and cards or turnOf)) -- ту же рекламу могли показать и раньше
        push(row, 'info', card and at + 1, i - 1)
        for _, record in ipairs(pushed) do
            record.kind = look * 16
            for c = 1, 4 do record.skin[c - 1] = skin[c] end
            records[#records + 1] = { record = record, hash = record.hash, size = record.size }
        end
    end
    return records
end

-- Стоит ли плашка под этой точкой экрана. records: ответ plates.advert. Чат рисует её каждый кадр, поэтому
-- смотрим только на строки, которые он нарисовал только что.
function plates.under(records, x, y)
    local now = win.ticks()
    for _, one in ipairs(records) do
        local record = one.record
        if record.hash == one.hash and record.size == one.size and record.drawn > 0 and (now - record.drawn) % 4294967296 < 200
            and x >= record.box[0] and x < record.box[2] and y >= record.box[1] and y < record.box[3] then return true end
    end
    return false
end
function plates.hot(records, on)
    for _, one in ipairs(records) do
        if one.record.hash == one.hash and one.record.size == one.size then one.record.hot = on and 1 or 0 end
    end
end

------------------------------------------------------------------ работают ли они

function plates.ready() return config.plates and native.patched and plates.reason == nil end

-- Почему сообщения идут обычным текстом, для меню.
function plates.why()
    if not config.plates then
        if config.platesFell then return 'Плашки в чате я выключил сам: игра два раза подряд оборвалась сразу после них. Включить снова: «Общее», «Плашками»' end
        return 'Плашки в чате выключены. Включить: «Общее», «Плашками»'
    end
    if plates.reason then return plates.reason end
    if not native.patched then return 'Жду чат Аризоны. Пока сообщения идут обычным текстом' end
end

local function trouble(reason)
    plates.reason = 'Чат Аризоны обновился, поэтому сообщения идут обычным текстом'
    U.log('плашки сообщений: ' .. reason)
end

-- Первое сообщение проверяем: узнал ли его чат. Если после него он разобрал уже несколько
-- чужих строк, а нашу нет, значит, устроен он теперь иначе, и плашки выключаем.
local function check(now)
    local first = waiting
    if not first or checked then return end
    if first[1].hits + first[2].hits > 0 then
        checked, waiting = true, nil
    elseif native.plates.calls - first.calls >= 6 and now - first.at > 3 then
        waiting = nil
        trouble(('чат не узнал сообщение, похожих строк пришло %d, последняя: %s')
            :format(native.plates.missed, ffi.string(native.plates.miss, math.min(native.plates.miss_size, 255))))
    end
end

local held, tries, nextTry = false, 0, 0
local function hold()
    if not native.chatModule() then return end -- чат ещё загружается
    local reason
    held, reason = native.hold('plates')
    if held then
        native.plates.motion = 1
    else
        tries = tries + 1 -- старый скрипт плашек мог ещё не вернуть чат на место
        if tries >= 6 then trouble(reason) end
    end
end

local function tick(now)
    if config.plates and not held and not plates.reason and now >= nextTry then
        nextTry = now + 0.5
        hold()
    end
    if held then
        repaint()
        native.plates.on = plates.ready() and 1 or 0
        check(now)
    end
    if config.platesTrial and trialFrom then
        local drawn = held and native.plates.next_seen > 0
        if drawn then drawnFrom = drawnFrom or now end
        if drawn and now - drawnFrom > ENOUGH or now - trialFrom > TRIAL then
            if drawn then config.platesOk = G.version .. ' ' .. native.chatVersion() end
            config.platesStrikes = nil
            endTrial()
            trialFrom = nil
        end
    end
    if config.plates and config.platesFell then -- включил снова сам
        config.platesFell = nil
        G.store.save()
    end
end
G.events.tick(tick)

-- До первого сообщения: иначе приветствие ещё ушло бы обычным текстом.
function plates.start()
    local fell, back
    if config.platesTrial then
        local strikes = (tonumber(config.platesStrikes) or 0) + 1
        config.platesStrikes = strikes
        U.log(('плашки сообщений: прошлый запуск оборвался на пробе, раз подряд: %d'):format(strikes))
        if strikes >= STRIKES then
            fell = config.plates
            config.plates, config.platesFell, config.platesStrikes = false, G.version .. (fell and '' or ' off'), nil
        end
        endTrial()
    elseif config.platesFell and not config.plates and not tostring(config.platesFell):find('^' .. G.version:gsub('%.', '%%.')) then
        -- Выключились сами в прошлой версии: в новой пробуем ещё раз. « off»: их и до обрыва не было. До 1.16 отметка
        -- была просто true, и чаще всего её оставлял обычный выход из игры, поэтому тогда тоже включаем.
        back = not tostring(config.platesFell):find(' off$')
        config.platesFell = nil
        if back then config.plates = true end
        U.log('плашки сообщений: выключились сами в прошлой версии, пробую снова' .. (back and '' or ' только слышать чат'))
        G.store.save()
    end
    tick(os.clock())
    if fell then
        G.hello.later('игра два раза подряд оборвалась на новых плашках в чате, поэтому я их выключил. Включить снова: /gomez, вкладка «Общее».', nil, 'warn')
    elseif back then
        G.hello.later('плашки в чате снова включены. Я выключил их сам, когда игра закрылась сразу после входа. Не нужны, выключи в «Общем».')
    end
end

-- Обычный выход из игры или перезапуск скрипта: это не обрыв.
function plates.stop()
    if not config.platesTrial then return end
    endTrial()
    trialFrom = nil
end
G.events.atLeave(plates.stop)

------------------------------------------------------------------ образец в меню

-- Та же плашка, что в чате, но в меню. h: высота. Вернёт ширину.
function plates.sample(x, y, h, kind, source, text)
    if not native.load() then return 0 end
    native.plates.motion = 1
    repaint()
    local ui, raw = G.ui, require 'mimgui'
    local S, list = ui.S, ui.list()
    local at, pieces = x + 9 * S, { { source, DIM }, { text, 0xFFFFFF } }
    for _, piece in ipairs(pieces) do
        piece.x = at
        at = at + ui.measure(piece[1], 'semi') + 14 * S
    end
    local w = at - 14 * S + 9 * S - x
    local now = win.ticks()
    list:PrimReserve(native.plateIndices, native.plateVertices)
    native.plate(list._VtxWritePtr, list._IdxWritePtr, list._VtxCurrentIdx, raw.GetFontTexUvWhitePixel(), x, y, x + w, y + h, h / 18,
        KINDS[kind].id, now, 300 + now % 7000, 1, 0, 0)
    list._VtxWritePtr = list._VtxWritePtr + native.plateVertices
    list._IdxWritePtr = list._IdxWritePtr + native.plateIndices
    list._VtxCurrentIdx = list._VtxCurrentIdx + native.plateVertices
    for i, piece in ipairs(pieces) do
        local _, th = ui.measure(piece[1], 'semi')
        local ty = floor(y + (h - th) / 2)
        if i > 1 then ui.line(floor(piece.x - 7 * S), y + h / 2 - 5 * S, floor(piece.x - 7 * S), y + h / 2 + 5 * S, 'white', 0.24) end
        ui.text(piece.x, ty + 1, piece[1], 'black', 'semi', 0.6)
        ui.text(piece.x, ty, piece[1], piece[2], 'semi')
    end
    return w
end

return plates
