-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- День в Телеграм: итог, когда день кончился, и карточка «Сегодня», которая обновляется, пока ты в игре.
-- Карточка это картинка: рисует её photo.lua, а что на ней написано, решает card.view. «Сегодня» меняется на месте:
-- в том же сообщении новая картинка, второго сообщения нет. Не нарисовалась или не взяли: тот же день таблицей.
local G, M = ...
local U, account = G.util, G.account
local cfg, book, stats, words = M.cfg, M.book, M.stats, M.names
local floor, max = math.floor, math.max

local card = { said = nil }
local photo = G.load('money/photo')

-- До 1.18.3 карточка была виджетом, а их Телеграм с 13.11.2026 от ботов не берёт: на каждом дне осталась отметка «не взяли».
if not cfg.drawn then cfg.cards, cfg.drawn = {}, true end

local EVERY = 300    -- сек между обновлениями «Сегодня»
local IDLE = 900     -- сек: то же, если денег не прибавилось и не убыло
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

local WEEK = { 'Вс', 'Пн', 'Вт', 'Ср', 'Чт', 'Пт', 'Сб' }

local function signed(value) return (value > 0 and '+' or '') .. M.short(value) end

-- Что нарисовать. live: день ещё идёт. here: ты сейчас в игре.
function card.view(one, day, live, here)
    local r, week = stats.period(one, 'day', day), stats.period(one, 'week', day)
    local view = { who = who(one), net = sum(one, floor(r.net + 0.5)), here = live and here, notes = {}, hours = r.bins, week = {}, weekNet = signed(week.net),
        when = not live and stats.dayShort(day) or (here and 'в игре, ' or 'был в ') .. os.date('%H:%M'),
        tiles = { { 'Пришло', M.short(r.income), mark = 'come' }, { 'Ушло', M.short(r.spent), mark = 'gone' } }, kinds = { most = 1 }, foot = {},
        sign = ('%.0f %.0f %s'):format(r.income, r.spent, tostring(here)) }
    if r.hourly then view.tiles[3] = { 'В час', M.short(r.hourly) } end

    local best = r.best and r.best.income - r.best.spent or 0
    if best > 0 then view.best = ('лучший %s, %s'):format(r.best.label, signed(best)) end
    for i, b in ipairs(week.bins) do view.week[i] = { income = b.income, spent = b.spent, name = WEEK[os.date('*t', stats.timeOf(b.key)).wday] } end

    if r.played >= 60 then view.notes[1] = (live and 'сегодня играл ' or 'играл ') .. M.hoursText(r.played) end
    if r.aside ~= 0 then view.notes[1] = (view.notes[1] and view.notes[1] .. ', ' or '') .. ('на счёт в банке %s'):format(signed(r.aside)) end
    if r.earned ~= r.net then view.notes[#view.notes + 1] = ('заработал %s, без своих денег из банка'):format(signed(r.earned)) end

    local rest = 0
    local function kind(name, value)
        view.kinds[#view.kinds + 1] = { name, value, M.short(value) }
        view.kinds.most = max(view.kinds.most, value)
    end
    for i, from in ipairs(r.from) do
        if i <= 3 or #r.from == 4 then kind(words.kind(from[1]).name, from[2]) else rest = rest + from[2] end
    end
    if rest > 0 then kind('Остальное', rest) end

    local all, inside = book.wealth(one)
    if live and cfg.goal > 0 and not one.vc then
        view.foot = { 'Цель на день ' .. M.short(cfg.goal * 1e6), ('сделал %d%%'):format(max(0, floor(r.earned / (cfg.goal * 1e4)))) }
    elseif all > 0 then
        view.foot = inside > 0 and { 'На руках ' .. M.short(all - inside), 'В банке ' .. M.short(inside) } or { 'Сейчас есть ' .. M.short(all) }
    end
    return view
end

-- Тот же день без карточки: таблицей и, если и её не взяли, обычным текстом.
local function asTable(one, day, live)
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
    return ('<h4>%s, %s</h4><p><b>%s</b><br>%s</p><table bordered striped>%s</table>%s%s'):format(live and 'Сегодня' or 'Итог дня', stats.dayShort(day), sum(one, r.net), bot.html(who(one)), table.concat(rows),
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

local function caption(one, day) return ('Итог дня, %s: %s'):format(stats.dayShort(day), sum(one, stats.period(one, 'day', day).net)) end

-- Отправить день одного аккаунта. done(ушло, почему карточку не взяли)
local function give(one, day, done)
    local bot = telegram()
    local function simple(why) bot.rich(asTable(one, day), plain(one, day), function(ok, reason) done(ok, not ok and reason or why) end) end
    if cfg.look == 'text' then return simple() end
    photo.shoot(card.view(one, day), function(bytes, why)
        if not bytes then return simple(why) end
        bot.photo(bytes, caption(one, day), false, function(id, reason, gone)
            if id then done(true) elseif gone then done(false, reason) else simple(reason) end
        end)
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

local function final(one, day, id)
    photo.shoot(card.view(one, day), function(bytes) if bytes then telegram().repaint(id, bytes, caption(one, day), function() end) end end)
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
                    elseif book.books[key] then final(book.books[key], day, id) end
                end
                ended[key] = 'no'
            end
            cfg.cards[day] = day == today and ended or nil
            G.store.save()
            return
        end
    end
end

local LIVE = 'Сегодня, обновляю сам'

local function change(one, day, id, here)
    local view, last = card.view(one, day, true, here), changed[id]
    changed[id] = { at = os.clock(), drawn = last and last.drawn or -IDLE, sign = last and last.sign }
    if changed[id].sign == view.sign and os.clock() - changed[id].drawn < IDLE then return end -- на картинке поменялось бы только время
    changed[id].drawn, changed[id].sign = os.clock(), view.sign
    photo.shoot(view, function(bytes)
        if not bytes then return end
        telegram().repaint(id, bytes, LIVE, function(ok, reason)
            if ok then return end
            local low = tostring(reason):lower()
            if low:find('not found', 1, true) or low:find("can't be edited", 1, true) or low:find('message_id_invalid', 1, true) then mark(day, one.key, 'no') end
        end)
    end)
end

local function live(now)
    if now < nextLive or asking and now - asking < STUCK then return end
    nextLive, asking = now + 10, nil
    if not M.canReport() then return end
    local day = book.day()
    old(day)
    local one = M.current()
    if not cfg.live or cfg.look == 'text' or not one or not account.online or not account.spawned then return end
    if cfg.report and cfg.reported >= day then return end
    local id = cfg.cards[day] and cfg.cards[day][one.key]
    if id == 'no' then return end
    if id then
        if not changed[id] or now - changed[id].at >= EVERY then change(one, day, id, true) end
        return
    end
    if stats.period(one, 'day', day).played < SOON then return end
    asking = now
    local view = card.view(one, day, true, true)
    local function sent(number, reason, gone)
        asking = nil
        if number then
            changed[number] = { at = os.clock(), drawn = os.clock(), sign = view.sign }
            mark(day, one.key, number)
        elseif not gone and tostring(reason):find('^Телеграм:') then mark(day, one.key, 'no')
        else nextLive = os.clock() + LATER end
    end
    -- таблица вместо картинки сама станет картинкой, как только та получится: Телеграм разрешает такую замену
    local function simple() telegram().page(asTable(one, day, true), true, sent) end
    photo.shoot(view, function(bytes)
        if not bytes then return simple() end
        telegram().photo(bytes, LIVE, true, function(number, reason, gone)
            if number or gone or not tostring(reason):find('^Телеграм:') then return sent(number, reason, gone) end
            simple()
        end)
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
