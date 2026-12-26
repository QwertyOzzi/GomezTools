-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Итоги для меню: доход и расход за период, по часам или дням, за что и сколько в час.
-- Считаем по операциям и по итогам дней из book.lua. Готовый ответ держим, пока в журнале ничего не поменялось.
local G, M = ...
local book = M.book
local cfg = M.cfg
local floor, max = math.floor, math.max

local stats = {}
local DAY = 86400
local MONTHS = { 'янв', 'фев', 'мар', 'апр', 'май', 'июн', 'июл', 'авг', 'сен', 'окт', 'ноя', 'дек' }
local FULL = { 'январь', 'февраль', 'март', 'апрель', 'май', 'июнь', 'июль', 'август', 'сентябрь', 'октябрь', 'ноябрь', 'декабрь' }

local function timeOf(day) -- полдень: переход на летнее время не сдвинет дату
    return os.time { year = tonumber(day:sub(1, 4)), month = tonumber(day:sub(6, 7)), day = tonumber(day:sub(9, 10)), hour = 12 }
end
stats.timeOf = timeOf
function stats.shift(day, count) return os.date('%Y-%m-%d', timeOf(day) + count * DAY) end

-- Корзина дня: вид и прошли ли деньги мимо рук, сразу на счёт. 'payday@' -> 'payday', true
local split = setmetatable({}, { __index = function(known, name)
    local id = name:match('^(%w+)@$')
    known[name] = { id or name, id ~= nil }
    return known[name]
end })

-- Два счёта. all: каждая перемена денег на руках, банк тоже. Деньги, которые пришли на счёт, в нём появятся, когда их
-- снимешь, иначе одно и то же посчиталось бы дважды. earn: сколько заработал и потратил, куда бы деньги ни пришли, а свои,
-- переложенные из кармана в карман, не в счёт.
local COUNTS = {
    all = function(id, aside) return not aside and id ~= 'skip' and id ~= 'bankskip' end,
    earn = function(id)
        return id ~= 'skip' and id ~= 'bankskip' and id ~= 'away' and id ~= 'bank' and not (id == 'own' and cfg.own)
    end,
}
local function counts(name, way)
    local part = split[name]
    return (COUNTS[way or cfg.count] or COUNTS.all)(part[1], part[2])
end
function stats.countedOp(op, way) return counts(book.bucket(op), way) end
-- На счёт, мимо рук: в общий итог не идёт, но показать надо.
local function aside(name)
    local part = split[name]
    return part[2] and part[1] ~= 'skip' and part[1] ~= 'bankskip' and not counts(name)
end
function stats.asideOp(op) return aside(book.bucket(op)) end

-- Доход, расход и число операций дня. way: каким счётом, если не тем, что в настройках.
local function dayTotal(day, way)
    local income, spent, n = 0, 0, 0
    if not day then return 0, 0, 0 end
    for name, one in pairs(day.k) do
        if counts(name, way) then income, spent, n = income + one[1], spent + one[2], n + one[3] end
    end
    local old = day.odd and 0 or day.old or 0
    if old > 0 then income = income + old else spent = spent - old end
    return income, spent, n
end
stats.dayTotal = dayTotal

-- net: итог, earned: заработок без своих переложенных денег, aside: пришло на счёт минус ушло со счёта.
local function newResult()
    return { income = 0, spent = 0, net = 0, count = 0, earned = 0, aside = 0, kinds = {}, account = {}, bins = {}, played = 0, timed = 0 }
end

local function kindOf(list, id)
    local one = list[id]
    if not one then
        one = { id = id, income = 0, spent = 0, count = 0 }
        list[id] = one
    end
    return one
end

-- Корзина целиком или одна операция: в итог, в заработок или в то, что пришло на счёт.
local function put(result, name, income, spent, n)
    local id = split[name][1]
    if counts(name, 'earn') then result.earned = result.earned + income - spent end
    local list = counts(name) and result.kinds or aside(name) and result.account
    if not list then return end
    if list == result.account then result.aside = result.aside + income - spent end
    local kind = kindOf(list, id == 'own' and 'transfer' or id)
    kind.income, kind.spent, kind.count = kind.income + income, kind.spent + spent, kind.count + n
end

local function putDay(result, day)
    if not day then return end
    for name, one in pairs(day.k) do put(result, name, one[1], one[2], one[3]) end
    local old = day.odd and 0 or day.old or 0
    if old ~= 0 then
        result.earned = result.earned + old
        local kind = kindOf(result.kinds, 'old')
        if old > 0 then kind.income = kind.income + old else kind.spent = kind.spent - old end
    end
end

local function bin(label, full, key) return { label = label, full = full, key = key, income = 0, spent = 0, count = 0 } end

local function played(one, day) return G.playtime.played(one.nick, one.server, day) end

-------------------------------------------------------------------------- периоды

-- По часам, 24 столбика. first: час первого из них. at(op): в какой столбик идёт операция, nil: ни в какой.
local function hours(result, one, first, months, at)
    for i = 0, 23 do
        local hour = (first + i) % 24
        result.bins[i + 1] = bin(('%d:00'):format(hour), ('%d:00 – %d:00'):format(hour, (hour + 1) % 24))
        result.bins[i + 1].hour = hour
    end
    for month in pairs(months) do
        for _, op in ipairs(book.month(one, month).list) do
            local index = at(op)
            if index then
                local item, income, spent = result.bins[index], max(op.sum, 0), max(-op.sum, 0)
                if item and stats.countedOp(op) then item.income, item.spent, item.count = item.income + income, item.spent + spent, item.count + (op.n or 1) end
                if result.fromOps then put(result, book.bucket(op), income, spent, op.n or 1) end
            end
        end
    end
end

local build = {}

function build.day(result, one, day)
    hours(result, one, 0, { [day:sub(1, 7)] = true }, function(op) return book.day(op.t) == day and os.date('*t', op.t).hour + 1 or nil end)
    putDay(result, one.days[day])
    result.played = played(one, day)
    result.now = day == book.day() and os.date('*t').hour + 1 or nil
end

-- С входа в игру. Другой аккаунт или вышел: тогда последний заход целиком.
function build.login(result, one)
    local login, now = one.login and one.login.at, os.time()
    if not login then return build.day(result, one, book.day()) end
    local till = one == M.current() and now or max(login, one.last and one.last.at or login)
    local start = login - login % 3600
    local late = max(0, floor((till - start) / 3600) - 23) -- на графике сутки, дольше не поместится: сдвигаем
    result.fromOps = true
    hours(result, one, os.date('*t', start + late * 3600).hour, { [book.day(login):sub(1, 7)] = true, [book.day(till):sub(1, 7)] = true },
        function(op) return op.kind ~= 'away' and op.t >= login and op.t <= till and floor((op.t - start) / 3600) + 1 - late or nil end) -- «Без тулса» было до входа
    result.since, result.played = login, max(0, till - login)
    result.now = floor((till - start) / 3600) + 1 - late
end

local function days(result, one, last, count, every)
    local first = stats.shift(last, 1 - count)
    for i = 0, count - 1 do
        local day = stats.shift(first, i)
        local d, m = tonumber(day:sub(9, 10)), tonumber(day:sub(6, 7))
        local item = bin(every == 1 and ('%d.%02d'):format(d, m) or (count - 1 - i) % every == 0 and ('%d.%02d'):format(d, m) or '',
            stats.dayName(day), day)
        item.income, item.spent, item.count = dayTotal(one.days[day])
        result.bins[i + 1] = item
        putDay(result, one.days[day])
        local time = played(one, day)
        if time > 0 then
            local income, spent = dayTotal(one.days[day], 'earn')
            result.played, result.timed = result.played + time, result.timed + income - spent
        end
    end
    result.now = last == book.day() and count or nil
end

function build.week(result, one, last) days(result, one, last, 7, 1) end
function build.month(result, one, last) days(result, one, last, 30, 5) end

function build.year(result, one, last)
    local year, month = tonumber(last:sub(1, 4)), tonumber(last:sub(6, 7))
    local byMonth = {}
    for i = 1, 12 do
        local m = month - 12 + i
        local y = m < 1 and year - 1 or year
        if m < 1 then m = m + 12 end
        local key = ('%04d-%02d'):format(y, m)
        result.bins[i] = bin(MONTHS[m], ('%s %d'):format(FULL[m], y))
        byMonth[key] = result.bins[i]
    end
    for day, item in pairs(one.days) do
        local target = byMonth[day:sub(1, 7)]
        if target then
            local income, spent, n = dayTotal(item)
            target.income, target.spent, target.count = target.income + income, target.spent + spent, target.count + n
            putDay(result, item)
            local time = played(one, day)
            if time > 0 then
                income, spent = dayTotal(item, 'earn')
                result.played, result.timed = result.played + time, result.timed + income - spent
            end
        end
    end
    result.now = 12
end

---------------------------------------------------------------------- всё вместе

local WEEKDAYS = { 'воскресенье', 'понедельник', 'вторник', 'среда', 'четверг', 'пятница', 'суббота' }
local GENITIVE = { 'января', 'февраля', 'марта', 'апреля', 'мая', 'июня', 'июля', 'августа', 'сентября', 'октября', 'ноября', 'декабря' }
function stats.dayName(day) -- пятница, 25 декабря
    local time = os.date('*t', timeOf(day))
    return ('%s, %d %s'):format(WEEKDAYS[time.wday], time.day, GENITIVE[time.month])
end
function stats.dayShort(day) -- 25 декабря
    return ('%d %s'):format(tonumber(day:sub(9, 10)), GENITIVE[tonumber(day:sub(6, 7))])
end

local cache, cacheVersion = {}, nil
function stats.period(one, period, day)
    -- текущий час, минута игры и «в час» меняются и без новых операций
    local stamp = ('%d %d'):format(book.version, floor(os.time() / 20))
    if cacheVersion ~= stamp then cache, cacheVersion = {}, stamp end
    local id = one.key .. period .. (day or '')
    local result = cache[id]
    if result then return result end
    result = newResult()
    build[period](result, one, day or book.day())
    local list = {}
    for _, kind in pairs(result.kinds) do
        result.income, result.spent, result.count = result.income + kind.income, result.spent + kind.spent, result.count + kind.count
        list[#list + 1] = kind
    end
    result.net = result.income - result.spent
    -- из чего сложилось, крупное первым. fromAside и intoAside: то же про деньги, которые прошли мимо рук
    local function sorted(kinds, side)
        local sums = {}
        for _, kind in pairs(kinds) do if kind[side] > 0 then sums[#sums + 1] = { kind.id, kind[side], kind.count } end end
        table.sort(sums, function(a, b) if a[2] ~= b[2] then return a[2] > b[2] end return a[1] < b[1] end)
        return sums
    end
    result.from, result.into = sorted(list, 'income'), sorted(list, 'spent')
    result.fromAside, result.intoAside = sorted(result.account, 'income'), sorted(result.account, 'spent')
    for _, kind in pairs(result.account) do result.count = result.count + kind.count end
    if period == 'day' or period == 'login' then result.timed = result.earned end
    if result.played >= 300 then result.hourly = result.timed / result.played * 3600 end
    for i, item in ipairs(result.bins) do
        if item.count > 0 or item.income + item.spent > 0 then
            if not result.best or item.income - item.spent > result.best.income - result.best.spent then result.best = item end
        end
        item.index = i
    end
    cache[id] = result
    return result
end

-- Рекорд дня за всё время: день и сколько заработал.
function stats.record(one)
    local best, sum
    for day, item in pairs(one.days) do
        local income, spent = dayTotal(item, 'earn')
        if not sum or income - spent > sum then best, sum = day, income - spent end
    end
    return best, sum
end

-- Сколько зарабатываешь в среднем за день, по последней неделе. Если данных меньше недели, делим на столько дней, сколько есть.
function stats.pace(one)
    local today, total, first = book.day(), 0, nil
    for i = 6, 0, -1 do
        local item = one.days[stats.shift(today, -i)]
        if item then
            first = first or i
            local income, spent = dayTotal(item, 'earn')
            total = total + income - spent
        end
    end
    return first and total / (first + 1) or 0, first and first + 1 or 0
end

-- Как росли деньги всех аккаунтов: count точек, по одной на день. Идём от сегодняшней суммы назад и вычитаем то,
-- что пришло за день, поэтому видно и дни, когда журнала ещё не было. Дошли до нуля: раньше точно не знаем, точек нет.
function stats.growth(list, count)
    local today, value = book.day(), 0
    for _, one in ipairs(list) do value = value + (book.wealth(one)) end
    local points = {}
    for i = count, 1, -1 do
        if value <= 0 and i < count then break end
        points[i] = value
        local day = stats.shift(today, i - count)
        for _, one in ipairs(list) do
            local item = one.days[day]
            if item then
                for name, sums in pairs(item.k) do
                    if name ~= 'bank' and name ~= 'bankskip' then value = value - sums[1] + sums[2] end
                end
                value = value - (item.odd and 0 or item.old or 0)
            end
        end
    end
    return points
end

return stats
