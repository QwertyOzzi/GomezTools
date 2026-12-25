-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Точное время на сервере: от спавна до выхода, по часам, а не по кадрам.
--
-- Учёт онлайна (hud\lib\ArzOnline.lua) живёт в потоке, а потоки MoonLoader стоят, пока открыто меню паузы
-- или игра свёрнута. Это время он теряет, как и то, что не успел записать до вылета. Здесь часы не
-- останавливаются: вернулся в игру, и пропущенное прибавилось, а раз ты в это время не играл, то как AFK.
--
-- Числа учёта мы не меняем, а добавляем к ним то, чего в них не хватает (lost). Поэтому история, цель и
-- аккаунты остаются за ним, а меню, баннер и строка в HUD показывают точное время.
--
-- У каждого аккаунта свой файл data\playtime\Ник@Сервер.json: две игры сразу друг другу не мешают.
--   days["2026-12-24"] = { pc, idle, base, lost, add, seen }, всё в секундах
--     pc    сколько намерили мы, idle: из них пауза и свёрнутая игра
--     base  сколько учёт насчитал в этот день до нас, lost: сколько он с тех пор потерял
--     add   добавлено руками в меню, seen: последнее сравнение, { их время, наше без паузы }
--   old   то же lost и add за дни, которые старше KEEP
--   last  { at, boot }: когда мы точно были в игре и какой это запуск игры
local G = ...
local U, win, account = G.util, G.win, G.account
local fs, json = U.fs, U.json
local floor, max, min, abs = math.floor, math.max, math.min, math.abs

local FOLDER = G.store.folder .. '\\playtime'
local FROZEN = 5     -- сек: между кадрами прошло больше, значит, игра была свёрнута
local SURE   = 15    -- сек: столько после этого ждём, не оборвалась ли связь, и только потом прибавляем
local SLEPT  = 1800  -- сек: провал длиннее похож на уснувший компьютер, тогда ждём втрое дольше
local SAVE   = 15    -- сек между записями на диск: больше этого вылет не отнимет
local NEAR   = 3     -- сек: на столько числа могут расходиться просто из-за округления
local GUESS  = 75    -- сек: столько после данных учёта меню и баннер досчитывают сами
local KEEP   = 62    -- дней храним по отдельности
local AGAIN  = 60    -- сек: так часто перечитываем чужие файлы, вдруг второй аккаунт открыт в соседнем окне
local LAG    = 120   -- сек: столько после полуночи учёт может писать ещё вчерашнюю дату
local DAY    = 86400

local M = {}
local people = {} -- 'Nick_Name@Gilbert' -> { nick, server, days, old, last }

fs.folder(FOLDER)

--------------------------------------------------------------------------- дни

-- День меняем тогда же, когда его меняет учёт. Сначала считаем, что это полночь на часах компьютера. Если
-- дата у учёта другая, сдвигаем границу на час, см. learn. shift: сдвиг в часах, по Москве зимой это 1.
local memory = G.store.section('playtime', { shift = 0 })

local function keyAt(time) return os.date('%Y-%m-%d', time + memory.shift * 3600) end
local function untilNext(time) -- сколько секунд до следующего дня
    local clock = os.date('*t', time + memory.shift * 3600)
    return max(1, DAY - clock.hour * 3600 - clock.min * 60 - clock.sec)
end
local function label(key) return key:sub(9, 10) .. '.' .. key:sub(6, 7) end -- 24.12, так дни подписывает учёт

-- День по подписи учёта. Рядом с полуночью он может отстать от нас на сутки или обогнать.
local function keyOf(text)
    local now = os.time()
    for _, shift in ipairs { 0, -DAY, DAY } do
        local key = keyAt(now + shift)
        if label(key) == text then return key end
    end
end

------------------------------------------------------------------------ аккаунты

local function plain(nick) return (tostring(nick or ''):gsub('^%[%d+%]', '')) end -- на Vice City перед ником номер сервера

-- Имени сервера в первые секунды нет, а учёт в это время пишет «Server».
local function known(server) return type(server) == 'string' and server ~= '' and not server:find('^Server') end

local function path(who) return ('%s\\%s.json'):format(FOLDER, (who:gsub('[^%w_%-@ ]', '_'))) end

local function read(file)
    local text = fs.read(file)
    local person = text and json.decode(text)
    if type(person) ~= 'table' or type(person.days) ~= 'table' or type(person.nick) ~= 'string' then return end
    return person
end

local function person(nick, server)
    local who = nick .. '@' .. server
    if not people[who] then people[who] = read(path(who)) or { nick = nick, server = server, days = {}, old = 0 } end
    return people[who], who
end

-- keep: кого не трогать, его сейчас считаем сами.
local function load(keep)
    local nextEntry = win.scan(win.ansiToUtf8(FOLDER))
    if not nextEntry then return end
    for entry in nextEntry do
        if not entry.folder and entry.name:find('%.json$') then
            local item = read(FOLDER .. '\\' .. win.utf8ToAnsi(entry.name))
            local who = item and item.nick .. '@' .. item.server
            if who and who ~= keep then people[who] = item end
        end
    end
end
load()

local function find(nick, server)
    nick = plain(nick)
    for _, item in pairs(people) do
        if item.nick == nick and U.lower(item.server) == U.lower(server or '') then return item end
    end
end

local function dayOf(item, key)
    local day = item.days[key]
    if not day then
        day = { pc = 0, idle = 0, lost = 0 }
        item.days[key] = day
    end
    return day
end

local function extra(day) return (day.lost or 0) + (day.add or 0) end

-- Старые дни складываем в одно число: нужны они только для «Всё время».
local function tidy(item)
    local border = keyAt(os.time() - KEEP * DAY)
    for key, day in pairs(item.days) do
        if key < border then
            item.old = (item.old or 0) + extra(day)
            item.days[key] = nil
        end
    end
end

local function boot() return floor(os.time() - os.clock() + 0.5) end -- когда запустили игру: у каждого запуска своё

local function save(who, playing)
    local item = people[who]
    if not item then return end
    tidy(item)
    item.last = playing and { at = os.time(), boot = boot() } or nil
    local copy = { nick = item.nick, server = item.server, old = floor(item.old or 0), last = item.last, days = {} }
    for key, day in pairs(item.days) do
        local out = {}
        for name, value in pairs(day) do out[name] = type(value) == 'number' and floor(value * 10 + 0.5) / 10 or value end
        copy.days[key] = out
    end
    if not fs.write(path(who), json.encode(copy)) and not M.failed then
        M.failed = true
        U.log('playtime: не удалось записать ' .. win.ansiToUtf8(path(who)))
    end
end

-------------------------------------------------------------------------- счёт

-- since: что намерили с тех пор, как дата у нас и у учёта совпадала, wrong: с какого времени она разная
local session -- { who, item, clock, asleep = { { from, seconds }, ..., sure }, fresh, before, since = { pc, idle }, wrong }

-- Прибавить отрезок времени. Через полночь он делится между двумя днями.
local function add(item, from, seconds, idle)
    if session then
        session.since.pc = session.since.pc + seconds
        if idle then session.since.idle = session.since.idle + seconds end
    end
    while seconds > 0 do
        local part = min(seconds, untilNext(from))
        local day = dayOf(item, keyAt(from))
        day.pc = day.pc + part
        if idle then day.idle = day.idle + part end
        from, seconds = from + part, seconds - part
    end
end

local function identity()
    local server = known(account.server) and account.server or account.knownServer() or ''
    return plain(account.nick), server ~= '' and server or '?' .. tostring(account.address)
end

local nextSave = 0
local first = true -- первый взгляд после загрузки скрипта

local function open(now)
    local nick, server = identity()
    local item, who = person(nick, server)
    -- before: сколько прошло от подключения до спавна
    session = { who = who, item = item, clock = now, fresh = true, since = { pc = 0, idle = 0 },
        before = max(0, os.time() - (account.joinedAt or os.time())) }
    -- скрипт перезагрузили посреди игры: пока его не было, ты был на сервере
    local last = item.last
    if first and last and abs((last.boot or 0) - boot()) <= 3 then
        local gap = os.time() - (last.at or 0)
        if gap > 0 and gap < 1800 then add(item, last.at, gap, false) end
    end
    nextSave = now + SAVE
end

-- left: вышел с сервера. Тогда неизвестно, сколько из свёрнутого времени он ещё держал соединение,
-- и его не считаем.
local function close(left)
    local s = session
    session = nil
    if not s then return end
    for _, span in ipairs(not left and s.asleep or {}) do add(s.item, span[1], span[2], true) end
    save(s.who, not left)
end

-- Имя сервера узнали позже: переносим то, что успели намерить под его адресом.
local function rename(nick, server)
    local old, item, who = session, person(nick, server)
    for key, day in pairs(old.item.days) do
        local mine = dayOf(item, key)
        for _, name in ipairs { 'pc', 'idle', 'add' } do mine[name] = (mine[name] or 0) + (day[name] or 0) end
    end
    people[old.who] = nil
    os.remove(path(old.who))
    session.item, session.who = item, who
end

G.events.tick(function(now)
    if not (account.online and account.spawned) then
        if session then close(true) end
        if account.online or sampGetGamestate() ~= 3 then first = false end
        return
    end
    if session then
        local nick, server = identity()
        if session.item.nick ~= nick or session.item.server ~= server then
            if session.item.nick == nick and session.item.server:sub(1, 1) == '?' then rename(nick, server) else close(true) end
        end
    end
    if not session then open(now) end
    first = false

    local s, gap = session, now - session.clock
    if gap < 0.25 then return end
    s.clock = now
    if gap > FROZEN then
        s.asleep = s.asleep or {}
        table.insert(s.asleep, { os.time() - gap, gap })
        s.asleep.sure = max(s.asleep.sure or 0, now + (gap > SLEPT and 3 * SURE or SURE))
    else
        add(s.item, os.time() - gap, gap, isPauseMenuActive() and true or false)
    end
    if s.asleep and now >= s.asleep.sure then
        for _, span in ipairs(s.asleep) do add(s.item, span[1], span[2], true) end
        s.asleep = nil
    end
    if now >= nextSave then
        nextSave = now + SAVE
        save(s.who, true)
    end
end)

function M.stop()
    local s = session
    if not s then return end
    local gap = os.clock() - s.clock
    if gap > 0 and gap <= 300 then add(s.item, os.time() - gap, gap, gap > FROZEN) end
    close(false)
end

------------------------------------------------------------- сравнение с учётом

local function number(value) return max(0, tonumber(value) or 0) end

-- Сколько учёт потерял за день, если у него насчитано theirs. Ответ true, если добавка изменилась.
local function settle(day, theirs)
    local lost = floor(max(0, day.base + day.pc - theirs))
    if abs(lost - (day.lost or 0)) < NEAR then return false end
    day.lost = lost
    return true
end

-- Дата у учёта, text, не наша. Сразу после полуночи это бывает: он просто ещё не прислал новую. А если так
-- и осталось, день у него меняется в другой час. Сдвигаем границу и переносим в его день то, что намерили
-- с тех пор, как даты разошлись. Ответ true, если теперь они совпали.
local function learn(s, text)
    local now = os.time()
    s.wrong = s.wrong or now
    if now - s.wrong < LAG then return false end
    local step = text == label(keyAt(now - DAY)) and -1 or text == label(keyAt(now + DAY)) and 1
    if not step then return false end
    s.wrong = nil
    local mine, theirs = keyAt(now), keyOf(text)
    memory.shift = (memory.shift + step + 12) % 24 - 12
    G.store.save()
    local from, to = dayOf(s.item, mine), dayOf(s.item, theirs)
    local pc = min(s.since.pc, from.pc)
    if keyAt(now) == theirs then pc = min(pc, DAY - untilNext(now)) end -- не больше, чем прошло от начала его дня
    local idle = min(s.since.idle, from.idle, pc)
    from.pc, from.idle, to.pc, to.idle = from.pc - pc, from.idle - idle, to.pc + pc, to.idle + idle
    if from.pc < 1 and not from.base and not from.add then s.item.days[mine] = nil end
    s.since = { pc = 0, idle = 0 }
    return text == label(keyAt(now))
end

-- Чего не хватает учёту. d: его данные, age: сколько секунд назад они пришли.
-- Ответ true, если добавка изменилась и её пора показать.
function M.compare(d, age)
    local s = session
    if not s or not d or d.passive or not d.online or type(d.today) ~= 'table' then return end
    if os.clock() - s.clock > 1 then return end -- игру только что развернули: этот провал мы сами ещё не видели
    if plain(d.nick) ~= s.item.nick then return end
    if known(d.server) and s.item.server:sub(1, 1) ~= '?' and U.lower(d.server) ~= U.lower(s.item.server) then return end
    if d.today.date == label(keyAt(os.time())) then
        s.wrong, s.since = nil, { pc = 0, idle = 0 }
    elseif age >= 2 or not learn(s, d.today.date) then
        return
    end
    local key = keyAt(os.time())
    local day = dayOf(s.item, key)
    local waiting = 0 -- свёрнутая игра, о которой мы ещё не решили
    for _, span in ipairs(s.asleep or {}) do waiting = waiting + span[2] end

    if age < 2 and waiting == 0 then
        local theirs = number(d.raw and d.raw.pc or d.today.pc)
        if not day.base then
            day.base = max(0, theirs - day.pc)
        elseif s.fresh and day.seen then
            -- он считает от входа в аккаунт, а мы от спавна: эти секунды берём у него
            day.pc = day.pc + U.clamp((theirs - day.seen[1]) - (day.pc - day.idle - day.seen[2]), 0, s.before)
        end
        if theirs > day.base + day.pc + NEAR then day.base = theirs - day.pc end
        s.fresh = false
        day.seen = { theirs, day.pc - day.idle }
    end
    local changed = day.base and settle(day, number(d.raw and d.raw.pc or d.today.pc) + (d.counting and U.clamp(age, 0, GUESS) or 0))

    -- вчерашний день: игру могли свернуть до полуночи, а вернуться после
    for i, item in ipairs(d.week or {}) do
        local past = keyOf(item.d)
        local mine = past and past ~= key and s.item.days[past]
        if mine and mine.base and settle(mine, number(d.raw and d.raw.week[i] or item.pc)) then changed = true end
    end
    return changed
end

-- Добавка к одному аккаунту: сегодня, по дням недели и к суммам.
local function plus(item, today)
    local sum = { today = 0, afk = 0, days = {}, month = 0, all = item.old or 0 }
    local month = keyAt(os.time()):sub(1, 7)
    for key, day in pairs(item.days) do
        local more = extra(day)
        if more > 0 then
            sum.all = sum.all + more
            if key:sub(1, 7) == month then sum.month = sum.month + more end
            if key > keyAt(os.time() - 8 * DAY) then sum.days[label(key)] = more end
        end
    end
    local key = keyOf(today)
    local day = key and item.days[key]
    if day then sum.today, sum.afk = extra(day), min(day.lost or 0, day.idle or 0) end
    return sum
end

local function fix(item)
    if type(item.today) ~= 'table' then return end
    local raw = item.raw
    if not raw then -- числа учёта, какими они пришли
        raw = { pc = number(item.today.pc), afk = number(item.today.afk), week = {}, weekPc = number(item.weekPc),
            monthPc = number(item.monthPc), totalPc = number(item.totalPc) }
        for i, day in ipairs(item.week or {}) do raw.week[i] = number(day.pc) end
        item.raw = raw
    end
    local mine = find(item.nick, item.server)
    if not mine then return end
    local more = plus(mine, item.today.date)
    item.today.pc = raw.pc + more.today
    item.today.afk = min(item.today.pc, raw.afk + more.afk)
    local week = 0
    for i, day in ipairs(item.week or {}) do
        local value = more.days[day.d] or 0
        day.pc = raw.week[i] + value
        week = week + value
    end
    item.weekPc, item.monthPc, item.totalPc = raw.weekPc + week, raw.monthPc + more.month, raw.totalPc + more.all
end

-- Поправить данные учёта на месте: и текущий аккаунт, и список. Можно звать сколько угодно раз.
local nextLoad = 0
function M.apply(d)
    if os.clock() >= nextLoad then
        nextLoad = os.clock() + AGAIN
        load(session and session.who)
    end
    fix(d)
    for _, item in ipairs(d.accounts or {}) do fix(item) end
end

-- То же для страницы: у баннера свои данные, ему отдаём только добавку к текущему аккаунту.
function M.page(d)
    local mine = d and find(d.nick, d.server)
    if not mine then return end
    local more = plus(mine, type(d.today) == 'table' and d.today.date)
    local week = 0
    for _, day in ipairs(d.week or {}) do week = week + (more.days[day.d] or 0) end
    if more.today + week == 0 then return end
    return { pc = more.today, afk = more.afk, week = week, days = more.days }
end

------------------------------------------------------------------------ для меню

-- Сколько аккаунт играл в этот день, в секундах. key: '2026-12-24'.
function M.played(nick, server, key)
    local item = find(nick, server)
    local day = item and item.days[key]
    return day and floor((day.base or 0) + (day.pc or 0) + (day.add or 0)) or 0
end

-- Сколько сегодня вернули и сколько добавлено руками.
function M.today()
    local day = session and session.item.days[keyAt(os.time())]
    return day and floor(day.lost or 0) or 0, day and day.add or 0, day ~= nil
end

function M.setAdd(seconds)
    if not session then return end
    dayOf(session.item, keyAt(os.time())).add = max(0, seconds)
    save(session.who, true)
end

return M
