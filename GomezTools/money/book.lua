-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Журнал денег на диске. У каждого аккаунта своя папка data\money\Ник@Сервер, две игры сразу друг другу не мешают:
--   book.json     сколько денег сейчас и итоги по дням
--   2026-12.txt   операции месяца, по строке на каждую. Операцию поправили: её строка дописывается в конец
--                 ещё раз с тем же номером, верна последняя
--
-- Операция: { id, t, sum, kind, title, detail, near, cash, n } и отметки skip (не считать), acc (мимо наличных,
-- сразу на счёт), own (перевод себе), slept (игра спала свёрнутой), named (вид выбрали руками).
--   t когда, sum сколько со знаком, near строка чата рядом, cash сколько стало на руках, n сколько слито в одну
--
-- День в book.json: { k = { shop = { пришло, ушло, операций }, ... }, old = итог дня до журнала, odd = похоже, что это
-- был банк, такой итог не считаем }. @ в конце имени: деньги прошли мимо рук, сразу на счёт, например 'payday@'.
local G = ...
local U, win = G.util, G.win
local fs, json = U.fs, U.json
local floor = math.floor

local FOLDER = G.store.folder .. '\\money'
local SAVE, WRITE = 15, 2 -- сек: как часто писать book.json и дописывать операции
local DAY = 86400

-- books: по имени 'Ник@Сервер'. version растёт при каждой перемене, по ней меню знает, что пора пересчитать.
local M = { books = {}, version = 0 }

fs.folder(FOLDER)

function M.key(nick, server) return nick .. '@' .. server end
function M.day(time) return os.date('%Y-%m-%d', time or os.time()) end

--------------------------------------------------------------------------- счёт

local V = 3 -- как узнаём операции и складываем итоги дня. Поменялось: старые записи и итоги пересчитываем по журналу

-- В какую корзину дня идёт операция. Что из них считать, решает настройка, поэтому банк, переводы себе и деньги,
-- которые пришли мимо рук, лежат отдельно.
local function bucket(op)
    local name = op.skip and (op.kind == 'bank' and 'bankskip' or 'skip') or op.own and 'own' or op.kind
    return op.acc and name .. '@' or name
end
M.bucket = bucket

local function dayOf(book, key)
    local day = book.days[key]
    if not day then
        day = { k = {} }
        book.days[key] = day
    end
    return day
end

-- side: 1 прибавить операцию к итогам дня, -1 убрать
local function count(book, op, side)
    local k = dayOf(book, M.day(op.t)).k
    local name = bucket(op)
    local one = k[name] or { 0, 0, 0 }
    k[name] = one
    if op.sum > 0 then one[1] = one[1] + side * op.sum else one[2] = one[2] - side * op.sum end
    one[3] = one[3] + side * (op.n or 1)
    if one[3] <= 0 then k[name] = nil end
end

--------------------------------------------------------------------------- диск

local FLAGS = { s = 'skip', a = 'acc', o = 'own', z = 'slept', m = 'named' }
local function flat(text) return (tostring(text or ''):gsub('%c+', ' ')) end

local function encode(op)
    local flags = ''
    for _, letter in ipairs { 's', 'a', 'o', 'z', 'm' } do if op[FLAGS[letter]] then flags = flags .. letter end end
    return ('%d\t%d\t%.0f\t%s\t%s\t%d\t%s\t%s\t%s\t%s'):format(op.id, op.t, op.sum, op.kind, flags, op.n or 1,
        op.cash and ('%.0f'):format(op.cash) or '', flat(op.title), flat(op.detail), flat(op.near))
end

local LINE = '^(%d+)\t(%d+)\t(%-?%d+)\t(%w+)\t(%l*)\t(%d+)\t(%d*)\t([^\t]*)\t([^\t]*)\t([^\t\r]*)'
local function decode(line)
    local id, t, sum, kind, flags, n, cash, title, detail, near = line:match(LINE)
    if not id then return end
    local op = { id = tonumber(id), t = tonumber(t), sum = tonumber(sum), kind = kind, n = tonumber(n), cash = tonumber(cash),
        title = title, detail = detail, near = near ~= '' and near or nil }
    for letter in flags:gmatch('.') do if FLAGS[letter] then op[FLAGS[letter]] = true end end
    return op
end

local function monthPath(book, month) return book.folder .. '\\' .. month .. '.txt' end

-- Операции месяца, старые первыми.
function M.month(book, month)
    local known = book.months[month]
    if known then return known end
    known = { list = {}, last = 0 }
    book.months[month] = known
    local byId, extra = {}, 0
    for line in (fs.read(monthPath(book, month)) or ''):gmatch('[^\n]+') do
        local op = decode(line)
        if op then
            local before = byId[op.id]
            if before then
                for name in pairs(before) do before[name] = nil end
                for name, value in pairs(op) do before[name] = value end
                extra = extra + 1
            else
                byId[op.id] = op
                known.list[#known.list + 1] = op
                if op.id > known.last then known.last = op.id end
            end
        end
    end
    if extra > 200 and extra > #known.list / 2 then -- исправлений накопилось много: переписываем начисто
        local text = {}
        for i, op in ipairs(known.list) do text[i] = encode(op) end
        fs.write(monthPath(book, month), table.concat(text, '\n') .. '\n')
    end
    return known
end

-- Какие месяцы есть, новые первыми.
function M.monthList(book)
    local list, seen = {}, {}
    for month in pairs(book.months) do if #book.months[month].list > 0 then seen[month] = true list[#list + 1] = month end end
    local scan = win.scan(win.ansiToUtf8(book.folder))
    for entry in scan or function() end do
        local month = not entry.folder and entry.name:match('^(%d%d%d%d%-%d%d)%.txt$')
        if month and not seen[month] then seen[month] = true list[#list + 1] = month end
    end
    table.sort(list, function(a, b) return a > b end)
    return list
end

local function later(book, op) -- дописать операцию на диск при ближайшей записи
    local month = M.day(op.t):sub(1, 7)
    book.tail[month] = book.tail[month] or {}
    book.tail[month][op.id] = op
    book.dirty = true
    M.version = M.version + 1
end

local function write(book)
    for month, ops in pairs(book.tail) do
        local ids, text = {}, {}
        for id in pairs(ops) do ids[#ids + 1] = id end
        table.sort(ids)
        for i, id in ipairs(ids) do text[i] = encode(ops[id]) end
        fs.folder(book.folder)
        local path = monthPath(book, month)
        if not book.even[month] then -- свет моргнул посреди записи: недописанную строку закрываем, чтобы новая не приклеилась
            local old = io.open(path, 'rb')
            if old then
                if old:seek('end', -1) and old:read(1) ~= '\n' then table.insert(text, 1, '') end
                old:close()
            end
            book.even[month] = true
        end
        local file = io.open(path, 'ab')
        local ok = file and file:write(table.concat(text, '\n') .. '\n')
        ok = file and file:close() and ok
        if ok then
            book.tail[month] = nil
            M.failed = nil
        elseif not M.failed then -- файл держит антивирус: попробуем через пару секунд, строки не теряются
            M.failed = true
            U.log('заработок: не записался журнал ' .. book.key)
        end
    end
end

local function save(book)
    fs.folder(book.folder)
    local copy = { v = V, nick = book.nick, server = book.server, vc = book.vc or nil, saved = os.time(), days = book.days }
    for _, name in ipairs { 'cash', 'bank', 'deposit', 'personal', 'seen', 'last', 'login', 'known', 'late' } do copy[name] = book[name] end
    if fs.write(book.folder .. '\\book.json', json.encode(copy)) then
        book.dirty = nil
        book.saved = copy.saved
    end
end

local nextWrite, nextSave = 0, 0
function M.flush(now)
    if now and now < nextWrite then return end
    nextWrite = (now or 0) + WRITE
    local all = not now or now >= nextSave
    if all then nextSave = (now or 0) + SAVE end
    for _, book in pairs(M.books) do
        if next(book.tail) then write(book) end
        if all and book.dirty then save(book) end
    end
end

------------------------------------------------------------------------ аккаунты

local function folderOf(key) return FOLDER .. '\\' .. key:gsub('[^%w_%-@ ]', '_') end

-- Файл мог побиться, поэтому берём из него только то, что на месте и нужного вида.
local function fill(book, data)
    book.nick, book.server, book.vc = data.nick, data.server, data.vc == true or nil
    book.stale, book.known = data.v ~= V or nil, data.known == true or nil
    for _, name in ipairs { 'cash', 'bank', 'deposit', 'personal', 'seen', 'saved', 'late' } do book[name] = tonumber(data[name]) end
    for _, name in ipairs { 'last', 'login' } do
        local mark = data[name]
        book[name] = type(mark) == 'table' and tonumber(mark.at) and mark or nil
    end
    book.days = {}
    for key, day in pairs(type(data.days) == 'table' and data.days or {}) do
        if type(key) == 'string' and key:find('^%d%d%d%d%-%d%d%-%d%d$') and type(day) == 'table' then
            local k = {}
            for name, one in pairs(type(day.k) == 'table' and day.k or {}) do
                if type(name) == 'string' and type(one) == 'table' then k[name] = { tonumber(one[1]) or 0, tonumber(one[2]) or 0, tonumber(one[3]) or 0 } end
            end
            book.days[key] = { k = k, old = tonumber(day.old), odd = day.odd == true or nil }
        end
    end
    return book
end

local function read(folder)
    local text = fs.read(folder .. '\\book.json')
    local data = text and json.decode(text)
    if type(data) == 'table' and type(data.nick) == 'string' and type(data.server) == 'string' then return data end
end

local function blank(key, folder) return { key = key, folder = folder, months = {}, tail = {}, even = {}, days = {} } end

-- Итог дня заново по операциям: после вылета book.json мог отстать от журнала.
function M.recount(book, day)
    local item = dayOf(book, day)
    item.k = {}
    for _, op in ipairs(M.month(book, day:sub(1, 7)).list) do if M.day(op.t) == day then count(book, op, 1) end end
    if not next(item.k) and not item.old then book.days[day] = nil end
end

-- Журнал прошлой версии: чиним старые записи (M.fix возвращает true, если поправил) и складываем итоги дней заново.
-- keep: записать на диск. Журнал соседнего окна только читаем.
local function renew(book, keep)
    if not book.stale then return end
    book.stale = nil
    local seen = {}
    for _, month in ipairs(M.monthList(book)) do
        for _, op in ipairs(M.month(book, month).list) do
            local key = M.day(op.t)
            if not seen[key] then seen[key] = true dayOf(book, key).k = {} end
            if M.fix and M.fix(op) and keep then later(book, op) end
            count(book, op, 1)
        end
    end
    book.dirty = keep or book.dirty
end

-- Все аккаунты с диска. skip: кого не перечитывать, его ведём сами.
function M.load(skip)
    local scan = win.scan(win.ansiToUtf8(FOLDER))
    for entry in scan or function() end do
        if entry.folder and entry.name:find('@', 1, true) then
            local folder = FOLDER .. '\\' .. win.utf8ToAnsi(entry.name)
            local data = read(folder)
            local key = data and M.key(data.nick, data.server)
            if key and key ~= skip then
                local book = M.books[key]
                if not book then
                    M.books[key] = fill(blank(key, folder), data)
                    renew(M.books[key], true)
                    M.version = M.version + 1
                elseif not next(book.tail) and not book.dirty and data.saved ~= book.saved then -- его ведёт соседнее окно
                    fill(book, data)
                    book.months = {}
                    renew(book)
                    M.version = M.version + 1
                end
            end
        end
    end
end

function M.open(nick, server)
    local key = M.key(nick, server)
    local book = M.books[key]
    if not book then
        book = blank(key, folderOf(key))
        local data = read(book.folder)
        if data then fill(book, data) end
        M.books[key] = book
    end
    book.nick, book.server = nick, server
    book.vc = server:lower() == 'vice city' or nil
    renew(book, true)
    local now = os.time()
    for _, time in ipairs { now - DAY, now } do M.recount(book, M.day(time)) end
    local list = M.month(book, M.day(now):sub(1, 7)).list
    local last = list[#list]
    if last and last.cash and last.t >= (book.saved or 0) then book.cash = last.cash end
    M.version = M.version + 1
    return book
end

---------------------------------------------------------------------- операции

function M.add(book, op)
    local month = M.month(book, M.day(op.t):sub(1, 7))
    month.last = month.last + 1
    op.id = month.last
    month.list[#month.list + 1] = op
    count(book, op, 1)
    later(book, op)
    return op
end

-- Поправить операцию: fields { kind = 'faction', skip = true }. Чтобы убрать отметку, пишем false.
function M.change(book, op, fields)
    count(book, op, -1)
    for name, value in pairs(fields) do op[name] = value or nil end
    count(book, op, 1)
    later(book, op)
end

-- Операция, к которой можно приписать новую, чтобы не плодить строк: ищем среди последних.
function M.recent(book, since, fn)
    local list = M.month(book, M.day():sub(1, 7)).list
    for i = #list, math.max(1, #list - 40), -1 do
        if list[i].t < since then return end
        if fn(list[i]) then return list[i] end
    end
end

-- Итоги до журнала, которые во много раз больше обычных: прежний счётчик считал заработком и снятое со счёта.
function M.markOdd(book)
    local sizes = {}
    for _, day in pairs(book.days) do if (day.old or 0) ~= 0 then sizes[#sizes + 1] = math.abs(day.old) end end
    if #sizes < 5 then return end
    table.sort(sizes)
    local usual = sizes[math.ceil(#sizes / 2)]
    for _, day in pairs(book.days) do if math.abs(day.old or 0) > 10 * usual then day.odd = true end end
end

-- Сменили настройку или остаток: пересчитать меню и записать.
function M.touch(book)
    M.version = M.version + 1
    if book then book.dirty = true end
end

-- Журнал старше limit дней больше не нужен. Итоги дней остаются.
function M.trim(limit)
    if not limit then return end
    local border = M.day(os.time() - limit * DAY):sub(1, 7)
    for _, book in pairs(M.books) do
        for _, month in ipairs(M.monthList(book)) do
            if month < border then
                os.remove(monthPath(book, month))
                book.months[month] = nil
            end
        end
    end
end

-- Сколько всего денег у аккаунта: на руках, в банке, на депозите и на личных счетах.
function M.wealth(book)
    local inside = (book.bank or 0) + (book.deposit or 0) + (book.personal or 0)
    return (book.cash or 0) + inside, inside
end

return M
