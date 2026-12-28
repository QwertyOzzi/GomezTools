-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Вкладка «Заработок»: сводка, журнал, аккаунты и настройки. Числа готовит stats.lua, операции лежат в book.lua.
local G, M = ...
local U, ui, theme = G.util, G.ui, G.theme
local raw = require 'mimgui'
local im, Vec2 = ui.im, raw.ImVec2
local floor, ceil, max, min, abs = math.floor, math.ceil, math.max, math.min, math.abs

local cfg, book, stats, names = M.cfg, M.book, M.stats, M.names
local GREEN, RED = 'ok', 'err'

-- key: чей заработок смотрим, nil: того, кто в игре. day: какой день, nil: сегодня.
local view = { period = 'day' }

local function chosen()
    local one = view.key and book.books[view.key] or M.current()
    if one then return one end
    for _, item in pairs(book.books) do -- в игре никого: тот, кто играл последним
        if not one or (item.last and item.last.at or 0) > (one.last and one.last.at or 0) then one = item end
    end
    return one
end

local function money(value, vc) return U.dots(value) .. (vc and ' VC$' or '$') end
local function signed(value, vc) return value == 0 and (vc and '0 VC$' or '0$') or M.sum(value, vc) end
local function server(one) return one.server:sub(1, 1) == '?' and 'сервер не определился' or one.server end

local function dot(x, y, r, color, alpha) ui.list():AddCircleFilled(Vec2(x, y), r, ui.c(color, ui.dim(alpha)), 20) end
local function right(x, y, text, color, font) ui.text(x - ui.measure(text, font), y, text, color, font) end
local function over(x, y, w, h) -- мышь в этом месте страницы
    -- кнопку уже держат: окно всё равно под мышью, иначе она пропала бы, не дождавшись отпускания
    if not raw.IsWindowHovered(raw.HoveredFlags.AllowWhenBlockedByActiveItem) then return false end
    local mouse = raw.GetIO().MousePos
    return mouse.x >= x and mouse.x < x + w and mouse.y >= y and mouse.y < y + h
end
-- Кнопка прямо в тексте.
local function linkAt(id, x, y, text)
    local tw, th = ui.measure(text, 'small')
    local pressed, hovered = ui.zone(id, x - 2 * ui.S, y - 2 * ui.S, tw + 4 * ui.S, th + 4 * ui.S)
    ui.text(x, y, text, theme.mix('text2', 'accent', ui.hot(id, hovered)), 'small')
    ui.line(x, y + th, x + tw, y + th, theme.mix('line', 'accent', ui.hot(id, hovered)))
    return pressed
end

local function nobody()
    ui.gap(16)
    ui.card(M.ready and 'Заработок появится, когда войдёшь на сервер.' or 'Читаю журнал…', 'text3')
end

local function hoursText(seconds) return M.hoursText(seconds) end

-------------------------------------------------------------------------- сводка

local PERIODS = { { 'login', 'С входа' }, { 'day', 'Сегодня' }, { 'week', 'Неделя' }, { 'month', 'Месяц' }, { 'year', 'Год' } }
local BEST = { login = 'Лучший час', day = 'Лучший час', week = 'Лучший день', month = 'Лучший день', year = 'Лучший месяц' }

local function periodName(result)
    if view.period == 'login' then
        return result.since and ('С входа в %s'):format(os.date(book.day(result.since) == book.day() and '%H:%M' or '%d.%m %H:%M', result.since)) or 'Сегодня'
    elseif view.period == 'day' then
        return view.day and stats.dayName(view.day) or 'Сегодня, ' .. stats.dayShort(book.day())
    end
    return ({ week = 'Последние 7 дней', month = 'Последние 30 дней', year = 'Последние 12 месяцев' })[view.period]
end

local function drawTop(one, result)
    local S = ui.S
    local x, y, w = ui.place()
    local title = ('%s · %s, %s'):format(periodName(result), one.nick, server(one))
    ui.text(x, y, title, 'text2', 'small')
    if view.day or view.key and one ~= M.current() and M.current() then
        if linkAt('##back', x + ui.measure(title, 'small') + 12 * S, y, 'вернуться') then view.day, view.key = nil, nil end
    end
    ui.text(x, y + 17 * S, signed(result.net, one.vc), 'text', 'big')
    local at = x
    local parts = { { 'пришло ', 'text2' }, { signed(result.income, one.vc), result.income > 0 and GREEN or 'text2' },
        { '     ушло ', 'text2' }, { signed(-result.spent, one.vc), result.spent > 0 and RED or 'text2' } }
    if result.aside ~= 0 then -- мимо рук: в итоге появится, когда снимешь
        parts[#parts + 1] = { result.aside > 0 and '     на счёт ' or '     со счёта ', 'text2' }
        parts[#parts + 1] = { signed(result.aside, one.vc), 'text' }
    end
    for _, part in ipairs(parts) do
        ui.text(at, y + 52 * S, part[1], part[2], 'small')
        at = at + ui.measure(part[1], 'small')
    end

    -- справа: цель дня и заработок в час
    local wide, daily = 220 * S, view.period == 'day' or view.period == 'login'
    local hourly = result.hourly and M.short(result.hourly) .. (one.vc and ' VC$' or '') .. ' в час'
    if result.earned ~= result.net then -- в итоге есть и свои деньги из банка, поэтому заработок пишем отдельно
        hourly = ('%s %s%s'):format(result.earned < 0 and 'в минусе на' or 'заработал', M.short(abs(result.earned)), hourly and ', ' .. hourly or '')
    end
    local time = result.played >= 60 and 'играно ' .. hoursText(result.played) or nil
    if daily and view.period == 'day' and cfg.goal > 0 and not one.vc then
        local part = max(0, result.earned / (cfg.goal * 1e6))
        right(x + w, y, 'Цель на день ' .. M.short(cfg.goal * 1e6), 'text2', 'small')
        ui.text(x + w - wide, y, ('%d%%'):format(floor(part * 100)), part >= 1 and GREEN or 'text', 'small')
        ui.box(x + w - wide, y + 20 * S, wide, 4 * S, 'line', 1, 2)
        if part > 0 then ui.box(x + w - wide, y + 20 * S, max(4 * S, wide * min(1, part) * ui.arrive(0.5)), 4 * S, part >= 1 and GREEN or 'accent', 1, 2) end
        if hourly then right(x + w, y + 33 * S, hourly, 'text', 'semi') end
        if time then right(x + w, y + 52 * S, time, 'text2', 'small') end
    else
        right(x + w, y, ('%d %s'):format(result.count, U.plural(result.count, 'операция', 'операции', 'операций')), 'text2', 'small')
        if hourly then right(x + w, y + 20 * S, hourly, 'text', 'semi') end
        if time then right(x + w, y + 40 * S, time, 'text2', 'small') end
    end
    ui.finish(x, y, w, 74 * S)
end

local function niceStep(value) -- 1, 2, 5, 10, 20, 50...
    local power = 10 ^ floor(math.log10(max(value, 1)))
    for _, k in ipairs { 1, 2, 5, 10 } do if value <= k * power then return k * power end end
end
local function mark(value)
    local a = abs(value)
    local text = a >= 1e9 and ('%g ккк'):format(a / 1e9) or a >= 1e6 and ('%g кк'):format(a / 1e6) or a >= 1e3 and ('%g к'):format(a / 1e3) or ('%g'):format(a)
    return (value < 0 and '-' or '') .. text:gsub('%.', ',')
end

-- Столбики: пришло вверх, ушло вниз, масштаб один.
local function drawChart(one, result)
    local S = ui.S
    local x, y, w = ui.place()
    local left, all, bins = 54 * S, 128 * S, result.bins
    local high, low = 0, 0
    for _, item in ipairs(bins) do high, low = max(high, item.income), max(low, item.spent) end
    local empty = high + low == 0
    if empty then high = 1 end
    local up = all * high / (high + low)
    if low > 0 then up = min(up, all - 6 * S) end
    if high > 0 and not empty then up = max(up, 6 * S) end
    local unit = min(high > 0 and up / high or math.huge, low > 0 and (all - up) / low or math.huge)
    local top, zero = y + 8 * S, floor(y + 8 * S + up)
    local column = (w - left) / #bins
    local bar = floor(min(column * 0.62, 46 * S))
    if not empty then
        local step = niceStep((high + low) / 4)
        for i = -floor(low / step), floor(high / step) do
            local gy = floor(zero - i * step * unit) + 0.5
            if i ~= 0 then
                ui.line(x + left, gy, x + w, gy, 'line', 0.6)
                right(x + left - 10 * S, gy - 8 * S, mark(i * step), 'text3', 'small')
            end
        end
    end
    ui.line(x + left, zero, x + w, zero, 'text3', 0.8)

    local pressed, hovered = ui.zone('##chart', x + left, top - 6 * S, w - left, all + 30 * S)
    local index = hovered and U.clamp(floor((raw.GetIO().MousePos.x - x - left) / column) + 1, 1, #bins) or nil
    local grown = ui.arrive(0.45)
    for i, item in ipairs(bins) do
        local bx = floor(x + left + column * (i - 1) + (column - bar) / 2)
        local lit = i == result.now or i == index
        if i == index then ui.box(floor(x + left + column * (i - 1)), top - 4 * S, floor(column), all + 8 * S, 'white', 0.05, 3) end
        if item.income > 0 then
            local h = max(2 * S, item.income * unit * grown)
            ui.list():AddRectFilled(Vec2(bx, floor(zero - h)), Vec2(bx + bar, zero), ui.c(GREEN, lit and 1 or 0.7), 2 * S, 3)
        end
        if item.spent > 0 then
            local h = max(2 * S, item.spent * unit * grown)
            ui.list():AddRectFilled(Vec2(bx, zero + 1), Vec2(bx + bar, floor(zero + 1 + h)), ui.c(RED, lit and 1 or 0.8), 2 * S, 12)
        end
        local label = item.label
        if #bins == 24 and i ~= result.now and ((i - 1) % 3 ~= 0 or result.now and abs(i - result.now) < 2) then label = '' end
        if label ~= '' then
            local tw = ui.measure(label, 'small')
            ui.text(U.clamp(bx + bar / 2 - tw / 2, x + left - 14 * S, x + w - tw), top + all + 4 * S, label, i == result.now and 'text' or 'text3', 'small')
        end
    end
    if empty then
        local text = 'За это время ничего не записано'
        ui.text(x + left + (w - left - ui.measure(text, 'small')) / 2, y + 60 * S, text, 'text3', 'small')
    end

    local item = index and bins[index]
    if item and (item.count > 0 or item.income + item.spent > 0) then
        local tw, th = 196 * S, 80 * S
        local tx = x + left + column * (index - 1) - tw - 8 * S
        if tx < x then tx = x + left + column * index + 8 * S end
        local ty = top - 2 * S
        ui.box(tx, ty, tw, th, 'raised', 1)
        ui.frame(tx, ty, tw, th, 'text3', 0.6)
        ui.text(tx + 12 * S, ty + 7 * S, item.full, 'text', 'small')
        for i, line in ipairs { { 'пришло', signed(item.income, one.vc), item.income > 0 and GREEN or 'text2' }, { 'ушло', signed(-item.spent, one.vc), item.spent > 0 and RED or 'text2' },
            { 'операций', item.count > 0 and tostring(item.count) or 'до журнала', item.count > 0 and 'text' or 'text2' } } do
            ui.text(tx + 12 * S, ty + (9 + 16 * i) * S, line[1], 'text2', 'small')
            right(tx + tw - 12 * S, ty + (9 + 16 * i) * S, line[2], line[3], 'small')
        end
    end
    if pressed and item and item.key then view.period, view.day = 'day', item.key ~= book.day() and item.key or nil end
    ui.finish(x, y, w, 8 * S + all + 26 * S)
end

local filter = { text = '', kind = 'all', way = 'all' } -- что показывать в журнале
local MOST = 6

-- list: из чего сложился итог, aside: то же про деньги, которые прошли мимо рук, сразу на счёт или со счёта.
local function drawKinds(title, list, color, way, vc, aside)
    return function(w)
        local S = ui.S
        local x, y = ui.place()
        ui.text(x, y, title, 'text2', 'caption')
        ui.finish(x, y, w, 23 * S)
        local all, rest = 0, { 'rest', 0 }
        for i, item in ipairs(list) do
            all = all + item[2]
            if i >= MOST and #list > MOST then rest[2] = rest[2] + item[2] end
        end
        if #list + #aside == 0 then ui.note('Пока ничего', 'text3') end
        local function open(kind)
            filter.text, filter.kind, filter.way = '', names.byId[kind] and kind or 'all', way
            G.menu.page.money = 'journal'
        end
        for i = 1, min(#list, MOST) do
            local item = i == MOST and #list > MOST and rest or list[i]
            local kind = names.byId[item[1]] or { name = ('Остальное, %d %s'):format(#list - MOST + 1, U.plural(#list - MOST + 1, 'вид', 'вида', 'видов')), color = 0x6F747E }
            x, y = ui.place()
            local id = '##kind' .. way .. i
            local pressed, hovered = ui.zone(id, x - 6 * S, y - 3 * S, w + 12 * S, 31 * S)
            local hot = ui.hot(id, hovered)
            if hot > 0 then ui.box(x - 6 * S, y - 3 * S, w + 12 * S, 31 * S, 'surface', hot) end
            dot(x + 4 * S, y + 10 * S, 4 * S, kind.color)
            ui.text(x + 18 * S, y + 1 * S, kind.name, 'text')
            right(x + w, y + 2 * S, money(item[2], vc), 'text', 'mono')
            local sum, part = money(item[2], vc), item[2] / all * 100
            right(x + w - max(132 * S, ui.measure(sum, 'mono') + 14 * S), y + 3 * S, part < 1 and '<1%' or ('%d%%'):format(U.round(part)), 'text3', 'small')
            ui.box(x + 18 * S, y + 21 * S, w - 18 * S, 3 * S, 'line', 1, 2)
            ui.box(x + 18 * S, y + 21 * S, max(3 * S, (w - 18 * S) * item[2] / max(list[1][2], rest[2]) * ui.arrive(0.45)), 3 * S, color, 0.9, 2)
            ui.finish(x, y, w, 32 * S)
            if pressed then open(item[1]) end
        end
        for i = 1, min(#aside, MOST) do
            x, y = ui.place()
            local id, kind = '##aside' .. way .. i, names.kind(aside[i][1])
            local pressed, hovered = ui.zone(id, x - 6 * S, y - 3 * S, w + 12 * S, 25 * S)
            local hot = ui.hot(id, hovered)
            if hot > 0 then ui.box(x - 6 * S, y - 3 * S, w + 12 * S, 25 * S, 'surface', hot) end
            ui.list():AddCircle(Vec2(x + 4 * S, y + 10 * S), 3.5 * S, ui.c(kind.color, ui.dim(1)), 20, 1.4 * S)
            ui.text(x + 18 * S, y + 1 * S, kind.name, 'text')
            ui.text(x + 18 * S + ui.measure(kind.name) + 8 * S, y + 3 * S, way == 'in' and 'сразу на счёт' or 'со счёта', 'text3', 'small')
            right(x + w, y + 2 * S, money(aside[i][2], vc), 'text2', 'mono')
            ui.finish(x, y, w, 26 * S)
            if pressed then open(aside[i][1]) end
        end
    end
end

local function fact(title, value, hint)
    return function(w)
        local S = ui.S
        local x, y = ui.place()
        ui.box(x, y, w, 70 * S, 'surface', 1)
        ui.list():PushClipRect(Vec2(x, y), Vec2(x + w - 6 * S, y + 70 * S), true)
        ui.text(x + 12 * S, y + 7 * S, title, 'text2', 'small')
        ui.text(x + 12 * S, y + 25 * S, value, 'text', 'semi')
        ui.text(x + 12 * S, y + 46 * S, hint, 'text3', 'small')
        ui.list():PopClipRect()
        ui.finish(x, y, w, 70 * S)
    end
end

local function drawFacts(one, result)
    local S = ui.S
    local _, _, w = ui.place()
    local gap = 12 * S
    local cell = (w - 3 * gap) / 4
    local all, inside = book.wealth(one)
    local best, tail = result.best, one.vc and ' VC$' or ''
    local pace, count = stats.pace(one)
    local record, sum = stats.record(one)
    local bestText, bestHint = '–', 'ещё не было'
    if best then
        local net = best.income - best.spent
        bestText = ('%s, %s%s'):format(best.label ~= '' and best.label or stats.dayShort(best.key), net > 0 and '+' or '', M.short(net))
        bestHint = best.count > 0 and ('%d %s'):format(best.count, U.plural(best.count, 'операция', 'операции', 'операций')) or 'до журнала'
    end
    ui.columns(gap, {
        { cell, fact('Всего денег', M.short(all) .. tail, inside > 0 and 'из них в банке ' .. M.short(inside) or one.bank and 'в банке пусто' or 'банк узнаю с PayDay') },
        { cell, fact(BEST[view.period], bestText, bestHint) },
        { cell, fact('Заработок за день', M.short(pace) .. tail, count > 1 and ('в среднем за %d %s'):format(count, U.plural(count, 'день', 'дня', 'дней')) or 'пока за один день') },
        { cell, fact('Рекорд заработка', sum and money(sum, one.vc) or '–', record and stats.dayName(record) or 'ещё не было') },
    })
end

local function drawSummary()
    local one = chosen()
    if not one then return nobody() end
    local S = ui.S
    local result = stats.period(one, view.period, view.period == 'day' and view.day or nil)
    ui.gap(14)
    drawTop(one, result)
    ui.gap(10)
    local x, y, w = ui.place()
    local picked = ui.choiceAt('##period', x, y, PERIODS, view.day and '' or view.period)
    if picked then view.period, view.day = picked, nil end
    local came, went = ui.measure('пришло', 'small'), ui.measure('ушло', 'small')
    right(x + w, y + 6 * S, 'ушло', 'text2', 'small')
    dot(x + w - went - 10 * S, y + 14 * S, 4 * S, RED)
    right(x + w - went - 28 * S, y + 6 * S, 'пришло', 'text2', 'small')
    dot(x + w - went - came - 38 * S, y + 14 * S, 4 * S, GREEN)
    ui.finish(x, y, w, 36 * S)
    drawChart(one, result)
    ui.gap(8)
    local gap = 32 * S
    ui.columns(gap, { { (w - gap) / 2, drawKinds('Откуда деньги', result.from, GREEN, 'in', one.vc, result.fromAside) },
        { (w - gap) / 2, drawKinds('Куда ушли', result.into, RED, 'out', one.vc, result.intoAside) } })
    ui.gap(6)
    drawFacts(one, result)
end

-------------------------------------------------------------------------- журнал

local WAYS = { { 'all', 'Всё' }, { 'in', 'Пришло' }, { 'out', 'Ушло' } }
local PORTION = 200
local limit = PORTION
local edit      -- { op, kind, title }: операция, которой сейчас меняют вид
local exported  -- { path или why, at }: чем кончилась выгрузка

local function fitsFilter(op, text, digits)
    if filter.way ~= 'all' and (op.sum > 0) ~= (filter.way == 'in') then return false end
    if filter.kind ~= 'all' and op.kind ~= filter.kind then return false end
    if text == '' then return true end
    if digits and ('%.0f'):format(abs(op.sum)):find(digits, 1, true) then return true end
    return U.lower(('%s %s %s %s'):format(op.title, op.detail, op.near or '', names.kind(op.kind).name)):find(text, 1, true) ~= nil
end

-- Все операции по фильтру, новые первыми. most: сколько хватит.
local function pick(one, most)
    local text = U.lower(U.trim(filter.text))
    local digits = text:find('^[%d%.,%s%$]+$') and text:gsub('%D', '') or nil
    if digits == '' then digits = nil end
    local list = {}
    for _, month in ipairs(book.monthList(one)) do
        local ops = book.month(one, month).list
        for i = #ops, 1, -1 do
            if fitsFilter(ops[i], text, digits) then
                if #list >= most then return list, true end
                list[#list + 1] = ops[i]
            end
        end
    end
    return list, false
end

-- Строки журнала: заголовки дней и операции под ними. Готовые держим, пока ничего не поменялось.
local rows, rowsId = {}, nil
local function build(one)
    local id = table.concat({ one.key, book.version, filter.text, filter.kind, filter.way, limit, cfg.count, tostring(cfg.own) }, '\1')
    if id == rowsId then return rows end
    rowsId = id
    local list, more = pick(one, limit)
    local plain = filter.text == '' and filter.kind == 'all' and filter.way == 'all'
    rows = { more = more, count = #list }
    local head
    local seen = {}
    for _, op in ipairs(list) do
        local day = book.day(op.t)
        if not head or head.day ~= day then
            head = { day = day, count = 0, sum = 0, aside = 0 }
            seen[day] = true
            rows[#rows + 1] = head
        end
        head.count = head.count + (op.n or 1)
        if stats.countedOp(op) then head.sum = head.sum + op.sum elseif stats.asideOp(op) then head.aside = head.aside + op.sum end
        rows[#rows + 1] = { op = op }
    end
    if plain and not more then -- дни до журнала: от них остался только итог
        local old = {}
        for day, item in pairs(one.days) do if not seen[day] and (item.old or 0) ~= 0 then old[#old + 1] = day end end
        table.sort(old, function(a, b) return a > b end)
        for _, day in ipairs(old) do rows[#rows + 1] = { day = day, old = true, odd = one.days[day].odd, sum = one.days[day].old } end
    end
    if plain then
        for _, row in ipairs(rows) do
            if row.day and not row.old and one.days[row.day] then
                local income, spent = stats.dayTotal(one.days[row.day])
                row.sum = income - spent
            end
        end
    end
    return rows
end

local HEAD, ROW, EDIT = 40, 42, 84

local function dayTitle(day)
    local today = book.day()
    if day == today then return 'Сегодня, ' .. stats.dayShort(day) end
    if day == stats.shift(today, -1) then return 'Вчера, ' .. stats.dayShort(day) end
    local text = stats.dayName(day)
    return U.upper(text:sub(1, 2)) .. text:sub(3)
end

-- Кнопка поменьше, в строке операции.
local function chipAt(id, x, y, text)
    local S = ui.S
    local tw, th = ui.measure(text, 'small')
    local w, h = tw + 20 * S, 22 * S
    local pressed, hovered = ui.zone(id, x, y, w, h)
    local hot = ui.hot(id, hovered)
    ui.box(x, y, w, h, theme.mix('raised', 'line', hot))
    ui.frame(x, y, w, h, theme.mix('line', 'text3', hot))
    ui.text(x + (w - tw) / 2, y + (h - th) / 2, text, 'text', 'small')
    return pressed
end

local function drawHead(row, one, x, y, w)
    local S = ui.S
    local title = dayTitle(row.day)
    ui.text(x, y + 14 * S, title, 'text', 'semi')
    local note = row.old and (row.odd and 'до журнала, похоже на банк, не считается' or 'до журнала, только итог')
        or ('%d %s'):format(row.count, U.plural(row.count, 'операция', 'операции', 'операций'))
    if (row.aside or 0) ~= 0 then note = ('%s, %s %s'):format(note, row.aside > 0 and 'и на счёт' or 'и со счёта', signed(row.aside, one.vc)) end
    local at = x + ui.measure(title, 'semi') + 10 * S
    ui.text(at, y + 16 * S, note, 'text3', 'small')
    if row.old and (row.odd or over(x, y, w, HEAD * S) and not ui.popup) then
        if chipAt('##old' .. row.day, at + ui.measure(note, 'small') + 12 * S, y + 12 * S, row.odd and 'Считать' or 'Не считать') then M.countOld(one, row.day, row.odd) end
    end
    right(x + w, y + 14 * S, signed(row.sum, one.vc), row.odd and 'text3' or row.sum < 0 and RED or 'text', 'mono')
end

local function drawOp(row, one, x, y, w)
    local S, op = ui.S, row.op
    local h = ROW * S
    local kind, aside = names.kind(op.kind), stats.asideOp(op)
    local counted = aside or stats.countedOp(op)
    local hot = over(x - 6 * S, y, w + 12 * S, h) and not ui.popup
    if hot or edit and edit.op == op then ui.box(x - 6 * S, y, w + 12 * S, h, 'surface', 1) end
    ui.line(x, y, x + w, y, 'line')
    ui.text(x, y + 13 * S, os.date('%H:%M', op.t), 'text3', 'mono')
    dot(x + 60 * S, y + h / 2, 4 * S, kind.color, counted and 1 or 0.5)

    local unknown = op.kind == 'other' and not op.named
    local detail = op.detail ~= '' and op.detail or op.near and op.near ~= '' and (unknown and 'рядом в чате: «' .. op.near .. '»' or op.near) or unknown and 'в чате об этом ничего не было' or ''
    if not unknown and detail ~= kind.name and op.title ~= kind.name then detail = kind.name .. (detail ~= '' and ' · ' .. detail or '') end
    if op.slept then detail = detail .. (detail ~= '' and ' · ' or '') .. 'пока игра спала' end
    if op.kind == 'payday' and aside then detail = detail .. ' · в итог попадёт, когда снимешь' end
    if not counted then detail = detail .. (detail ~= '' and ' · ' or '') .. 'не считается' end

    local sum = signed(op.sum, one.vc)
    local under = op.acc and (op.sum > 0 and 'сразу на счёт' or 'со счёта') or op.cash and 'на руках ' .. money(op.cash, one.vc) or ''
    local edge = x + w - max(ui.measure(sum, 'mono'), ui.measure(under, 'small'), 170 * S) - 16 * S

    local buttons = {} -- появляются под мышью, чтобы журнал был спокойным
    if hot and not aside then buttons[1] = { 'skip', counted and 'Не считать' or 'Считать' } end
    if hot and not kind.own then buttons[#buttons + 1] = { 'name', unknown and 'Назвать' or 'Другой вид' } end
    for i = #buttons, 1, -1 do edge = edge - ui.measure(buttons[i][2], 'small') - 26 * S end
    local at = edge
    for _, button in ipairs(buttons) do
        if chipAt('##' .. button[1] .. op.id .. op.t, at, y + 10 * S, button[2]) then
            if button[1] == 'skip' then
                M.setCounted(one, op, not counted)
            else
                edit = edit and edit.op == op and nil or { op = op, kind = unknown and 'faction' or op.kind, title = unknown and '' or op.title }
            end
        end
        at = at + ui.measure(button[2], 'small') + 26 * S
    end

    ui.list():PushClipRect(Vec2(x, y), Vec2(edge - 8 * S, y + h), true)
    ui.text(x + 76 * S, y + 4 * S, op.title .. ((op.n or 1) > 1 and (' ×%d'):format(op.n) or ''), counted and 'text' or 'text2')
    ui.text(x + 76 * S, y + 23 * S, detail, 'text2', 'small')
    ui.list():PopClipRect()
    right(x + w, y + 5 * S, sum, not counted and 'text3' or op.sum > 0 and GREEN or RED, 'mono')
    right(x + w, y + 24 * S, under, 'text3', 'small')
end

local CHOICE = {}
for _, kind in ipairs(names.KINDS) do if not kind[4] then CHOICE[#CHOICE + 1] = { kind[1], kind[2] } end end

local function drawEdit(one, x, y, w)
    local S, op = ui.S, edit.op
    ui.box(x - 6 * S, y, w + 12 * S, EDIT * S - 6 * S, 'surface', 1)
    local picked = ui.selectAt('##editkind', x + 76 * S, y + 6 * S, 180 * S, CHOICE, edit.kind)
    if picked then edit.kind = picked end
    local text, entered = ui.inputAt('##editname', x + 266 * S, y + 6 * S, 250 * S, edit.title, { max = 40, hint = 'Как назвать, например Премия', enter = true })
    if text then edit.title = text end
    local done = ui.buttonAt('##editdone', x + 526 * S, y + 6 * S, 88 * S, 'Готово', 'main') or entered
    if ui.buttonAt('##editclose', x + 622 * S, y + 6 * S, 88 * S, 'Отмена') then edit = nil return end
    ui.text(x + 76 * S, y + 44 * S, op.near and op.near ~= '' and ('Запомню строку «%s», дальше узнаю сам'):format(U.cut(op.near, 74)) or 'Поменяю только у этой операции', 'text2', 'small')
    if done then
        M.rename(one, op, edit.kind, edit.title, true)
        edit = nil
    end
end

local function drawExported()
    if not exported or os.clock() - exported.at > 15 then return end
    if exported.path then
        if ui.card('Таблица в «Загрузках»: ' .. exported.path:match('[^\\]+$'), 'ok', 'Показать файл') then G.win.showInFolder(exported.path) end
    else
        ui.card('Не сохранилось: ' .. tostring(exported.why), 'err')
    end
end

local function drawJournal()
    local one = chosen()
    if not one then return nobody() end
    local S = ui.S
    ui.gap(16)
    local x, y, w = ui.place()
    local at = x + w - 540 * S -- справа от поиска всё стоит на своих местах, а тянется он сам
    local text = ui.inputAt('##find', x, y, w - 552 * S, filter.text, { max = 60, hint = 'Ник, предмет или сумма' })
    if text then filter.text, limit = text, PORTION end
    local kinds = { { 'all', 'Все виды' } }
    for _, kind in ipairs(names.KINDS) do if kind[1] ~= 'old' then kinds[#kinds + 1] = { kind[1], kind[2] } end end
    local picked = ui.selectAt('##kind', at, y, 170 * S, kinds, filter.kind)
    if picked then filter.kind, limit = picked, PORTION end
    local turned = ui.choiceAt('##way', at + 182 * S, y, WAYS, filter.way)
    if turned then filter.way, limit = turned, PORTION end
    if ui.buttonAt('##csv', x + w - 112 * S, y, 112 * S, 'В Excel') then
        local path, why = M.export(one, (pick(one, math.huge)), os.date('%d.%m.%Y %H-%M'))
        exported = { path = path or nil, why = why, at = os.clock() }
    end
    ui.finish(x, y, w, 32 * S)
    drawExported()

    local list = build(one)
    if #list == 0 then
        ui.gap(16)
        ui.note(filter.text ~= '' and 'Ничего не нашлось.' or 'Здесь появится каждая операция: сколько, за что и от кого.', 'text3')
        return
    end
    x, y, w = ui.place()
    local at = y
    for _, row in ipairs(list) do
        local h = (row.op and ROW or HEAD) * S
        if raw.IsRectVisibleVec2(Vec2(x, at), Vec2(x + w, at + h)) then
            if row.op then drawOp(row, one, x, at, w) else drawHead(row, one, x, at, w) end
        end
        at = at + h
        if edit and row.op == edit.op then
            drawEdit(one, x, at, w)
            at = at + EDIT * S
        end
    end
    if list.more and ui.buttonAt('##more', x, at + 8 * S, nil, 'Показать ещё') then limit = limit + 300 end
    ui.finish(x, y, w, at - y + (list.more and 44 * S or 8 * S))
end

------------------------------------------------------------------------- аккаунты

local loadedAt = 0

-- Как росли деньги: линия по дням.
local function drawGrowth(list)
    local S = ui.S
    local count = 30
    local points = stats.growth(list, count)
    local high, from = 1, count
    for i = 1, count do
        if points[i] then high, from = max(high, points[i]), min(from, i) end
    end
    local step = niceStep(high / 4)
    high = ceil(high / step) * step
    local x, y, w = ui.place()
    ui.text(x, y, 'Как росли деньги, 30 дней', 'text2', 'caption')
    local left, h = 54 * S, 150 * S
    local zero = floor(y + 32 * S + h)
    for i = 0, floor(high / step + 0.5) do
        local gy = floor(zero - i * step / high * h) + 0.5
        ui.line(x + left, gy, x + w, gy, i == 0 and 'text3' or 'line', i == 0 and 0.8 or 0.6)
        right(x + left - 10 * S, gy - 8 * S, i == 0 and '0' or mark(i * step), 'text3', 'small')
    end
    local grown = ui.arrive(0.45)
    local function place(i) return x + left + 6 * S + (w - left - 12 * S) * (i - 1) / (count - 1), zero - max(0, points[i] or 0) / high * h * grown end
    for i = from + 1, count do
        local x1, y1 = place(i - 1)
        local x2, y2 = place(i)
        ui.list():AddQuadFilled(Vec2(x1, y1), Vec2(x2, y2), Vec2(x2, zero), Vec2(x1, zero), ui.c('accent', 0.08))
    end
    for i = from + 1, count do
        local x1, y1 = place(i - 1)
        local x2, y2 = place(i)
        ui.line(x1, y1, x2, y2, 'accent', 1, 2 * S)
    end
    if from > 8 then
        ui.text(x + left + 6 * S, zero - 22 * S, 'раньше точных данных нет', 'text3', 'small')
    end
    local today = book.day()
    for i = 1, count, 5 do
        if i < count - 2 then
            local label = os.date('%d.%m', stats.timeOf(stats.shift(today, i - count)))
            ui.text((place(i)) - ui.measure(label, 'small') / 2, zero + 8 * S, label, 'text3', 'small')
        end
    end
    right(x + w, zero + 8 * S, 'сегодня', 'text', 'small')
    local _, hovered = ui.zone('##growth', x + left, zero - h, w - left, h)
    local index = hovered and U.clamp(floor((raw.GetIO().MousePos.x - x - left - 6 * S) / ((w - left - 12 * S) / (count - 1)) + 0.5) + 1, from, count) or count
    local px, py = place(index)
    if hovered then
        ui.line(px, zero - h, px, zero, 'text3', 0.5)
        local label = ('%s: %s'):format(stats.dayShort(stats.shift(today, index - count)), money(floor(points[index])))
        local tw = ui.measure(label, 'small')
        local tx = U.clamp(px - tw / 2, x + left, x + w - tw - 8 * S)
        ui.box(tx - 8 * S, zero - h - 4 * S, tw + 16 * S, 24 * S, 'raised', 1)
        ui.text(tx, zero - h, label, 'text', 'small')
    end
    dot(px, py, 4 * S, 'accent')
    ui.finish(x, y, w, 32 * S + h + 28 * S)
end

local function drawAccounts()
    local S, now = ui.S, os.clock()
    if now - loadedAt > 10 then -- второй аккаунт может играть в соседнем окне
        loadedAt = now
        book.load(M.current() and M.current().key)
    end
    local list, usual, total, vice = {}, {}, 0, 0
    for _, one in pairs(book.books) do
        list[#list + 1] = one
        local all = book.wealth(one)
        if one.vc then vice = vice + all else total, usual[#usual + 1] = total + all, one end
    end
    if #list == 0 then return nobody() end
    local current = M.current()
    table.sort(list, function(a, b)
        if (a == current) ~= (b == current) then return a == current end
        if (a.vc or false) ~= (b.vc or false) then return not a.vc end
        local x, y = book.wealth(a), book.wealth(b)
        if x ~= y then return x > y end
        return a.key < b.key
    end)

    ui.gap(16)
    local x, y, w = ui.place()
    ui.text(x, y, 'Всего на всех аккаунтах, вместе с банком', 'text2', 'small')
    ui.text(x, y + 17 * S, money(total), 'text', 'big')
    if vice > 0 then ui.text(x, y + 52 * S, ('и %s в Вайс-Сити'):format(money(vice, true)), 'text3', 'small') end
    ui.finish(x, y, w, (vice > 0 and 84 or 64) * S)

    local columns = { 0, 150 * S, 300 * S, 450 * S }
    x, y, w = ui.place()
    for i, title in ipairs { 'За месяц', 'За неделю', 'Сегодня', 'Есть сейчас' } do right(x + w - columns[i], y, title, 'text3', 'small') end
    ui.finish(x, y, w, 22 * S)
    for i, one in ipairs(list) do
        x, y, w = ui.place()
        local h, id = 44 * S, '##account' .. i
        local pressed, hovered = ui.zone(id, x - 6 * S, y, w + 12 * S, h)
        local hot = ui.hot(id, hovered)
        if hot > 0 then ui.box(x - 6 * S, y, w + 12 * S, h, 'surface', hot) end
        ui.line(x, y, x + w, y, 'line')
        if one == current then dot(x + 3 * S, y + 22 * S, 3 * S, 'accent') end
        ui.text(x + 14 * S, y + 4 * S, one.nick, 'text')
        ui.text(x + 14 * S, y + 23 * S, server(one) .. (one == current and ', сейчас в игре' or ''), 'text2', 'small')
        local function cell(at, value, color) right(x + w - columns[at], y + 13 * S, value, color, 'mono') end
        for at, period in ipairs { 'month', 'week', 'day' } do
            local net = stats.period(one, period).net
            cell(at, net == 0 and '–' or M.sum(net, one.vc), net == 0 and 'text3' or net < 0 and RED or 'text')
        end
        local all = book.wealth(one)
        cell(4, (one.cash or one.bank) and money(all, one.vc) or '–', 'text2')
        ui.finish(x, y, w, h)
        if pressed then
            view.key, view.day = one ~= current and one.key or nil, nil
            G.menu.page.money = 'summary'
        end
    end
    ui.gap(12)
    ui.note('Щёлкни по аккаунту, и сводка с журналом покажут его.' .. (vice > 0 and ' Доллары Вайс-Сити считаются отдельно.' or ''), 'text3')
    ui.gap(18)
    if #usual > 0 then drawGrowth(usual) end
end

------------------------------------------------------------------------- настройки

local KEEP = { { 'quarter', '3 месяца' }, { 'year', 'Год' }, { 'ever', 'Всегда' } }
local HUD = { { 'net', 'Итог' }, { 'earn', 'Заработок' }, { 'in', 'Доход' }, { 'hour', 'В час' } }
local COUNT = { { 'all', 'Всё' }, { 'earn', 'Только заработок' } }
local LOOK = { { 'card', 'Карточка' }, { 'text', 'Текст' } }
local sureAt -- когда нажали «Обнулить» в первый раз

local function saveHint()
    if cfg.save <= 0 then return 'Сколько хочешь скопить: покажет, когда это будет' end
    local one = chosen()
    if not one or one.vc then return 'Покажет, когда накопишь' end
    local have, target, pace = book.wealth(one), cfg.save * 1e6, stats.pace(one)
    local text = 'Есть ' .. M.short(have)
    if have >= target then return text .. ', уже накопил' end
    if pace <= 0 then return text .. ', осталось ' .. M.short(target - have) end
    local days = ceil((target - have) / pace)
    if days > 3650 then return text .. '. В таком темпе это больше десяти лет' end
    return ('%s. В таком темпе ещё %d %s, до %s'):format(text, days, U.plural(days, 'день', 'дня', 'дней'), stats.dayShort(stats.shift(book.day(), days)))
end

local function drawSettings()
    ui.section('Что считать')
    local changed = ui.choice('Что идёт в итог', cfg.count == 'earn' and 'Банк и депозит не в счёт, PayDay сразу' or 'Каждая перемена на руках, банк тоже', COUNT, cfg, 'count')
    changed = ui.bool('Переводы себе не заработок', 'Между своими аккаунтами', cfg, 'own') or changed
    ui.stepper('Мелочь одной строкой', 'Суммы меньше этой журнал складывает вместе', cfg, 'small', 0, 1000000, cfg.small >= 10000 and 10000 or 1000,
        function(v) return v == 0 and 'Нет' or U.dots(v) .. '$' end)
    changed = ui.choice('В HUD под деньгами', 'Что показывает строка под суммой', HUD, cfg, 'hud') or changed
    if changed then M.changed() end

    ui.section('Цели')
    ui.stepper('Цель на день', 'Полоска в сводке', cfg, 'goal', 0, 100000, cfg.goal < 100 and 10 or cfg.goal < 1000 and 50 or cfg.goal < 5000 and 100 or 1000,
        function(v) return v == 0 and 'Без цели' or M.short(v * 1e6) end)
    ui.stepper('Накопить', saveHint(), cfg, 'save', 0, 1000000, cfg.save < 1000 and 100 or cfg.save < 20000 and 500 or 5000,
        function(v) return v == 0 and 'Нет' or M.short(v * 1e6) end)

    ui.section('Телеграм')
    ui.bool('Итог дня', M.canReport() and 'В 23:55, а если игра спит или закрыта, то когда вернёшься' or 'Сначала подключи бота в разделе «Тебя зовут»', cfg, 'report')
    ui.choice('Вид', cfg.look == 'text' and 'Заголовок и таблица. Подойдёт и старому Телеграму' or 'График по часам и за неделю прямо в сообщении. Телеграм нужен свежий', LOOK, cfg, 'look')
    if cfg.look ~= 'text' then ui.bool('Карточка «Сегодня»', 'Одна на день, приходит без звука и сама обновляется, пока ты в игре. Придёт итог, она удалится', cfg, 'live') end
    if M.canReport() and chosen() and ui.action('Посмотреть сейчас', M.card.said or 'Пришлёт сегодняшний день, как он есть', 'Прислать') then M.card.now(chosen()) end

    ui.section('Хранение')
    if ui.choice('Хранить журнал', 'Лежит у тебя в data\\money, наружу ничего не уходит', KEEP, cfg, 'keep') then M.trim() end
    if ui.action('Папка с журналом', 'Операции по месяцам, открываются Блокнотом', 'Открыть') then G.win.open(G.win.ansiToUtf8(G.store.folder) .. '\\money') end
    local sure = sureAt and os.clock() - sureAt < 4
    if ui.action('Обнулить сегодняшний счётчик', sure and 'Нажми ещё раз, чтобы обнулить' or 'Операции останутся в журнале, но считаться не будут', sure and 'Точно обнулить' or 'Обнулить', 'danger') then
        if sure then sureAt = nil M.reset() else sureAt = os.clock() end
    end

    if next(cfg.taught) then
        ui.section('Чему научил кнопкой «Назвать»')
        local list, drop = {}, nil
        for shape, item in pairs(cfg.taught) do list[#list + 1] = { shape, item } end
        table.sort(list, function(a, b) return a[1] < b[1] end)
        for i, item in ipairs(list) do
            local text, way = item[1]:match('^(.*)|([%+%-])$')
            ui.row(('%s · %s'):format(item[2].title, names.kind(item[2].kind).name), ('%s, строка «%s»'):format(way == '+' and 'пришло' or 'ушло', text or item[1]), 28 * ui.S, 28 * ui.S, function(x, y)
                if ui.iconAt('##taught' .. i, x, y, 'close', 'ghost') then drop = item[1] end
                ui.tip('Забыть')
            end)
        end
        if drop then
            cfg.taught[drop] = nil
            G.store.save()
        end
    end
end

return {
    { id = 'summary',  title = 'Сводка', about = 'Сколько пришло и ушло за день, неделю и месяц',    draw = drawSummary },
    { id = 'journal',  title = 'Журнал', about = 'Каждая перемена денег и за что она',    draw = drawJournal },
    { id = 'accounts', title = 'Аккаунты', about = 'Деньги на всех твоих аккаунтах',  draw = drawAccounts },
    { id = 'settings', title = 'Настройки', about = 'Что считать и что хранить', draw = drawSettings },
}
