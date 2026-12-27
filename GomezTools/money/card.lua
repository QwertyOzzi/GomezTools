-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- День в Телеграм: итог, когда день кончился, и карточка «Сегодня», которая обновляется, пока ты в игре.
-- Карточка это страница card.txt, она одна на всех, а числа едут отдельно (chat_data, не больше килобайта). Поэтому
-- «Сегодня» меняется на месте: шлём только новые числа, нового сообщения нет.
local G, M = ...
local U, account = G.util, G.account
local cfg, book, stats, words = M.cfg, M.book, M.stats, M.names
local floor, max = math.floor, math.max

local card = { said = nil }

local MOST = 1024    -- байт на числа, больше Телеграм не берёт
local EVERY = 300    -- сек между обновлениями «Сегодня»
local LATER = 300    -- сек до новой попытки, если не ушло
local SOON = 120     -- сек игры за день: на минуту зашёл, карточка не нужна
local STUCK = 180    -- сек: ответа уже не будет

local function telegram() return G.byId.call and G.byId.call.telegram end
function M.canReport() local bot = telegram() return bot ~= nil and bot.ready() end

local function tail(one) return one.vc and ' VC$' or '$' end
local function sum(one, value) return (M.sum(value):gsub('%$$', '')) .. tail(one) end
local function server(one) return one.server:sub(1, 1) ~= '?' and one.server or nil end
local function who(one) return server(one) and one.nick .. ', ' .. one.server or one.nick end

-------------------------------------------------------------------------- числа

-- Строка для карточки. live: день ещё идёт. here: ты сейчас в игре.
function card.data(one, day, live, here)
    local r, week = stats.period(one, 'day', day), stats.period(one, 'week', day)
    local top = 0
    for _, bins in ipairs { r.bins, week.bins } do for _, b in ipairs(bins) do top = max(top, b.income, b.spent) end end
    local q = top >= 1e7 and 1000 or 1 -- миллионы шлём в тысячах, так короче
    local function short(value) return floor(value / q + 0.5) end

    local data = { t = who(one), n = floor(r.net + 0.5), x = one.vc and 1 or nil, q = q, h = {}, w = {}, k = {}, p = {}, e = {},
        c = { floor(r.income + 0.5), floor(r.spent + 0.5), r.hourly and floor(r.hourly + 0.5) or nil },
        d = live and os.date('%H:%M') or stats.dayShort(day), v = live and 1 or nil, u = live and (here and os.time() or 0) or nil,
        y = os.date('*t', stats.timeOf(stats.shift(day, -6))).wday - 1 }
    for _, b in ipairs(r.bins) do
        if b.income > 0 or b.spent > 0 then data.h[#data.h + 1] = { b.hour, short(b.income), short(b.spent) } end
    end
    for i, b in ipairs(week.bins) do data.w[i] = { short(b.income), short(b.spent) } end

    if r.played >= 60 then data.p[1] = (live and 'сегодня играл ' or 'играл ') .. M.hoursText(r.played) end
    if r.earned ~= r.net then data.p[#data.p + 1] = ('заработал %s, без своих денег из банка'):format((r.earned > 0 and '+' or '') .. M.short(r.earned)) end
    if r.aside ~= 0 then data.p[#data.p + 1] = ('на счёт в банке %s'):format((r.aside > 0 and '+' or '') .. M.short(r.aside)) end

    local rest = 0
    for i, from in ipairs(r.from) do
        if i <= 3 or #r.from == 4 then data.k[i] = { words.kind(from[1]).name, floor(from[2] + 0.5) } else rest = rest + from[2] end
    end
    if rest > 0 then data.k[4] = { 'Остальное', floor(rest + 0.5) } end

    local all, inside = book.wealth(one)
    if live and cfg.goal > 0 and not one.vc then
        data.e = { 'Цель на день ' .. M.short(cfg.goal * 1e6), ('сделал %d%%'):format(max(0, floor(r.earned / (cfg.goal * 1e4)))) }
    elseif all > 0 then
        data.e = inside > 0 and { 'На руках ' .. M.short(all - inside), 'В банке ' .. M.short(inside) } or { 'Сейчас есть ' .. M.short(all) }
    end

    -- не влезло: сначала без подписей внизу, потом без видов заработка
    local text = U.json.encode(data)
    while #text > MOST do
        if #data.e > 0 then data.e = {} elseif #data.k > 0 then table.remove(data.k) elseif #data.p > 0 then table.remove(data.p) else break end
        text = U.json.encode(data)
    end
    return text
end

local page
local function html()
    if not page then
        local text = U.fs.read(G.root .. '\\money\\card.txt')
        local at = text and text:find('<!DOCTYPE', 1, true)
        page = at and text:sub(at):gsub('\r', '')
    end
    return page
end

-- Тот же день без карточки: таблицей и, если и её не взяли, обычным текстом.
local function asTable(one, day)
    local bot, r = telegram(), stats.period(one, 'day', day)
    local rows = {}
    local function row(name, value) rows[#rows + 1] = ('<tr><td>%s</td><td align="right"><b>%s</b></td></tr>'):format(name, value) end
    row('Пришло', U.dots(r.income) .. tail(one))
    row('Ушло', U.dots(r.spent) .. tail(one))
    if r.earned ~= r.net then row('Заработал', sum(one, r.earned)) end
    if r.aside ~= 0 then row('На счёт в банке', sum(one, r.aside)) end
    if r.played >= 60 then row('Играл', M.hoursText(r.played)) end
    if r.hourly then row('В час', M.short(r.hourly)) end
    local from = {}
    for _, item in ipairs(r.from) do from[#from + 1] = ('<tr><td>%s</td><td align="right">%s</td></tr>'):format(bot.html(words.kind(item[1]).name), U.dots(item[2]) .. tail(one)) end
    local all, inside = book.wealth(one)
    return ('<h4>Итог дня, %s</h4><p><b>%s</b><br>%s</p><table bordered striped>%s</table>%s%s'):format(stats.dayShort(day), sum(one, r.net), bot.html(who(one)), table.concat(rows),
        #from > 0 and '<details><summary>Откуда деньги</summary><table striped>' .. table.concat(from) .. '</table></details>' or '',
        all > 0 and ('<footer>Сейчас есть %s%s</footer>'):format(M.short(all), inside > 0 and ', из них в банке ' .. M.short(inside) or '') or '')
end

local function plain(one, day)
    local bot, r = telegram(), stats.period(one, 'day', day)
    local text = { ('<b>Итог дня, %s</b>\n\n<b>%s</b>  %s'):format(stats.dayShort(day), sum(one, r.net), bot.html(who(one))) }
    text[2] = ('пришло %s, ушло %s'):format(U.dots(r.income) .. tail(one), U.dots(r.spent) .. tail(one))
    if r.aside ~= 0 then text[#text + 1] = ('на счёт в банке %s'):format(sum(one, r.aside)) end
    if r.earned ~= r.net then text[#text + 1] = ('заработал %s, без своих денег из банка'):format(sum(one, r.earned)) end
    if r.hourly then text[#text + 1] = ('играл %s, в час %s'):format(M.hoursText(r.played), M.short(r.hourly)) end
    if r.from[1] then text[#text + 1] = ('больше всего: %s, %s'):format(bot.html(words.kind(r.from[1][1]).name), M.short(r.from[1][2])) end
    local all, inside = book.wealth(one)
    if all > 0 then text[#text + 1] = ('сейчас есть %s%s'):format(M.short(all), inside > 0 and ', из них в банке ' .. M.short(inside) or '') end
    return table.concat(text, '\n')
end

-- Отправить день одного аккаунта. done(ушло, почему карточку не взяли)
local function give(one, day, done)
    local bot = telegram()
    local function simple(why) bot.rich(asTable(one, day), plain(one, day), function(ok, reason) done(ok, not ok and reason or why) end) end
    if cfg.look == 'text' or not html() then return simple() end
    local r = stats.period(one, 'day', day)
    bot.card(html(), card.data(one, day), ('Итог дня, %s: %s'):format(stats.dayShort(day), sum(one, r.net)), false, function(id, reason, gone)
        if id then done(true) elseif gone then done(false, reason) else simple(reason) end
    end)
end

---------------------------------------------------------------------- итог дня

local function accounts(day)
    local list = {}
    for _, one in pairs(book.books) do
        if one.days[day] then
            local r = stats.period(one, 'day', day)
            if r.count > 0 or r.net ~= 0 then list[#list + 1] = one end
        end
    end
    table.sort(list, function(a, b) return a.key < b.key end)
    return list
end

local nextReport, sending = 0, nil -- sending: когда начали отправлять
local given = {} -- что из этого дня уже ушло, если аккаунтов несколько и на одном всё оборвалось
local function report(now)
    if now < nextReport or sending and now - sending < STUCK then return end
    nextReport, sending = now + 20, nil
    if not cfg.report or not M.canReport() then return end
    local clock = os.date('*t')
    local day = clock.hour == 23 and clock.min >= 55 and book.day() or stats.shift(book.day(), -1)
    if cfg.reported == '' then cfg.reported = stats.shift(book.day(), -1) G.store.save() end -- только включили: за вчера уже не шлём
    if cfg.reported >= day then return end
    local list = accounts(day)
    local function step(i)
        while list[i] and given[day .. list[i].key] do i = i + 1 end
        local one = list[i]
        if not one then
            cfg.reported, sending, given = day, nil, {}
            G.store.save()
            return
        end
        sending = os.clock()
        give(one, day, function(ok)
            if not ok then sending, nextReport = nil, os.clock() + LATER return end
            given[day .. one.key] = true
            step(i + 1)
        end)
    end
    step(1)
end

-- Кнопка «Прислать»: сегодняшний день прямо сейчас, посмотреть, как он выглядит.
function card.now(one)
    if card.busy and os.clock() - card.busy < 60 then return end
    card.busy, card.said = os.clock(), 'Отправляю…'
    give(one, book.day(), function(ok, why)
        card.busy = nil
        card.said = not ok and 'Не ушло. ' .. tostring(why) or why and 'Карточку не взяли, ушёл текст. ' .. tostring(why) or 'Ушло, смотри в Телеграме'
    end)
end

-------------------------------------------------------------------- «Сегодня»

-- cfg.cards[день][аккаунт]: номер сообщения. 'no': его удалили или не взяли, сегодня больше не шлём.
local nextLive, changed, asking = 0, {}, nil

local function mark(day, key, id)
    cfg.cards[day] = cfg.cards[day] or {}
    cfg.cards[day][key] = id
    G.store.save()
end

-- Прошлый день: пришёл итог, и карточка не нужна. Итог выключен: пусть она сама им станет.
local function old(today)
    for day, list in pairs(cfg.cards) do
        local told = cfg.reported >= day
        if day < today and (told or not cfg.report) or day == today and told and cfg.report then
            local ended = {}
            for key, id in pairs(list) do
                if type(id) == 'number' then
                    if told and cfg.report then telegram().remove(id)
                    elseif book.books[key] then telegram().change(id, card.data(book.books[key], day), function() end) end
                end
                ended[key] = 'no'
            end
            cfg.cards[day] = day == today and ended or nil
            G.store.save()
            return
        end
    end
end

local function change(one, day, id, here)
    changed[id] = os.clock()
    telegram().change(id, card.data(one, day, true, here), function(ok, reason)
        if ok then return end
        local low = tostring(reason):lower()
        if low:find('not found', 1, true) or low:find("can't be edited", 1, true) or low:find('message_id_invalid', 1, true) then mark(day, one.key, 'no') end
    end)
end

local function live(now)
    if now < nextLive or asking and now - asking < STUCK then return end
    nextLive, asking = now + 10, nil
    if not M.canReport() then return end
    local day = book.day()
    old(day)
    local one = M.current()
    if not cfg.live or cfg.look == 'text' or not one or not account.online or not account.spawned or not html() then return end
    if cfg.report and cfg.reported >= day then return end
    local id = cfg.cards[day] and cfg.cards[day][one.key]
    if id == 'no' then return end
    if id then
        if now - (changed[id] or -EVERY) >= EVERY then change(one, day, id, true) end
        return
    end
    if stats.period(one, 'day', day).played < SOON then return end
    asking = now
    telegram().card(html(), card.data(one, day, true, true), 'Сегодня, обновляю сам', true, function(number, reason, gone)
        asking = nil
        if number then
            changed[number] = os.clock()
            mark(day, one.key, number)
        elseif not gone and tostring(reason):find('^Телеграм:') then mark(day, one.key, 'no')
        else nextLive = os.clock() + LATER end
    end)
end

-- Вышел из игры: сразу видно, что тебя там уже нет.
function card.left(one)
    local day = book.day()
    local id = one and cfg.live and M.canReport() and cfg.cards[day] and cfg.cards[day][one.key]
    if type(id) == 'number' then change(one, day, id, false) end
end

function card.tick(now)
    report(now)
    live(now)
end

return card
