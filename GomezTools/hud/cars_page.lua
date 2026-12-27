-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Страница «Машины» во вкладке «HUD»: на чём едешь сейчас, книжка (cars.lua) и общая база с GitHub (carbase.lua).
local G, hud = ...
local U, ui, theme = G.util, G.ui, G.theme
local raw = require 'mimgui'
local Vec2 = raw.ImVec2
local cars, base = hud.cars, hud.carbase
local floor, max, min = math.floor, math.max, math.min

local ROW, EDIT, PORTION = 46, 46, 8
local edit -- какую переименовываем: { one, title }
local filter, limit = { text = '', what = 'mine' }, PORTION

local function over(x, y, w, h) -- мышь в этом месте страницы
    -- кнопку уже держат: окно всё равно под мышью, иначе она пропала бы, не дождавшись отпускания
    if not raw.IsWindowHovered(raw.HoveredFlags.AllowWhenBlockedByActiveItem) then return false end
    local mouse = raw.GetIO().MousePos
    return mouse.x >= x and mouse.x < x + w and mouse.y >= y and mouse.y < y + h
end

local function right(x, y, text, color, font) ui.text(x - ui.measure(text, font), y, text, color, font) end

local function chip(id, x, y, text)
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

local function tag(x, y, text, color)
    local S = ui.S
    local tw, th = ui.measure(text, 'small')
    ui.box(x, y, tw + 12 * S, th + 2 * S, color, 0.16, 3)
    ui.text(x + 6 * S, y + S, text, color, 'small')
end

local function when(at)
    local day = os.date('%d.%m.%Y', at)
    return day == os.date('%d.%m.%Y') and 'сегодня' or day == os.date('%d.%m.%Y', os.time() - 86400) and 'вчера' or os.date('%d.%m', at)
end

-- Вторая строка под названием. У безымянной номер модели уже стоит вместо него.
local function about(name, model, plate, last)
    local list = {}
    if name ~= 'ID ' .. model then list[1] = 'ID ' .. model end
    if plate then list[#list + 1] = plate end
    if last then list[#list + 1] = last end
    return table.concat(list, ' · ')
end

-- Предел словами: число, откуда оно, цвет.
local function speed(one)
    if one.sure then return tostring(one.top), 'предел', 'text' end
    if one.top and one.top >= one.seen then return tostring(one.top), one.changed and 'хендлинг обновился, проверю' or one.top == base.top(one.model) and 'из базы, проверю' or 'как у такой же, проверю', 'text2' end
    if one.seen > 0 then return tostring(one.seen), 'пока быстрее не ехал', 'warn' end
    return '-', 'ещё не знаю', 'text3'
end

local function common(model)
    local one, stock = base.about(model), base.stock(model)
    if not stock and not one.best then return 'нет', 'text3' end
    return ('%s / %s'):format(stock or '-', one.best or '-'), 'text2'
end

local news, newsId = {}, nil -- чем можно поделиться: { по порядку }, а по номеру модели сама строка
local function fresh()
    local id = floor(os.clock()) .. '/' .. (base.version or 0)
    if id ~= newsId then
        news, newsId = base.fresh(cars.all()), id
        for i = #news, 1, -1 do news['m' .. news[i].model] = news[i] end
    end
    return news
end

local function mark(model, x, y, long)
    local row = fresh()['m' .. model]
    if not row then return end
    if row.new then tag(x, y, long and 'новая для базы' or 'новая', 'accent')
    elseif row.faster then tag(x, y, long and 'быстрее, чем в базе' or 'быстрее базы', 'ok')
    elseif row.stock then tag(x, y, long and 'медленнее, чем в базе' or 'медленнее базы', 'text2')
    else tag(x, y, long and 'HP больше, чем в базе' or 'больше HP', 'text2') end
end

--------------------------------------------------------------------------- сейчас

local HINT = 'У каждой машины свой предел. Разгонись до упора и подержи газ пару секунд: запомню, и цвета с анимацией подстроятся под неё.'

local function drawNow()
    ui.gap(16)
    local now = cars.now
    if not now then return ui.card(HINT, 'accent') end
    local S, one = ui.S, now.one or { model = now.model, seen = 0, hp = 0 }
    local x, y, w = ui.place()
    local h = 128 * S
    ui.box(x, y, w, h, 'surface')
    ui.list():AddRectFilled(Vec2(x, y), Vec2(x + 2 * S, y + h), ui.c('accent'))
    local left, edge = x + 18 * S, x + w - 18 * S

    -- справа HP и предел
    local top, note = speed(one)
    local at = edge
    for _, item in ipairs { { 'HP', one.hp > 0 and (U.dots(one.hp):gsub('%.', ' ')) or '-', '' }, { (one.sure or top == '-') and 'Твоя максималка' or U.upper(note:sub(1, 2)) .. note:sub(3), top, top ~= '-' and ' км/ч' or '' } } do
        local unit = ui.measure(item[3], 'small')
        right(at, y + 14 * S, item[1], 'text2', 'small')
        right(at, y + 41 * S, item[3], 'text2', 'small')
        right(at - unit, y + 30 * S, item[2], 'text', 'big')
        at = at - max(ui.measure(item[2], 'big') + unit, ui.measure(item[1], 'small')) - 34 * S
    end

    local title = cars.title(one)
    ui.list():PushClipRect(Vec2(left, y), Vec2(at, y + h), true)
    ui.text(left, y + 12 * S, title, 'text', 'big')
    mark(now.model, left + ui.measure(title, 'big') + 12 * S, y + 21 * S, true)
    ui.text(left, y + 44 * S, about(title, now.model, one.plate, 'ты за рулём'), 'text2', 'small')
    ui.list():PopClipRect()

    -- шкала: её конец там же, где у спидометра
    local track, ty, v = edge - left, y + 80 * S, now.speed or 0
    ui.box(left, ty, track, 6 * S, 'raised', 1, 3)
    ui.box(left, ty, max(6 * S, track * min(1, v / now.top)), 6 * S, 'accent', 1, 3)
    local said = ('сейчас %d'):format(floor(v + 0.5))
    ui.text(left, ty + 14 * S, said, 'text', 'small')
    local last = now.known and ('%d: спидометр на пределе'):format(now.top) or 'предел ещё не знаю, разгонись до упора'
    right(edge, ty + 14 * S, last, 'text2', 'small')
    local stock = base.stock(now.model)
    if stock and stock < now.top then
        local px, text = left + track * stock / now.top, 'сток ' .. stock
        local tw = ui.measure(text, 'small')
        ui.line(px, ty - 4 * S, px, ty + 10 * S, 'text2')
        local tx = max(left + ui.measure(said, 'small') + 14 * S, px - tw / 2)
        if tx + tw + 14 * S < edge - ui.measure(last, 'small') then ui.text(tx, ty + 14 * S, text, 'text2', 'small') end
    end
    ui.finish(x, y, w, h)
end

------------------------------------------------------------------------- список

local WHAT = { { 'mine', 'Мои' }, { 'all', 'Вся база' } }

local rows, rowsId = {}, nil
local function pick()
    local mine = filter.what == 'mine'
    local id = table.concat({ filter.what, filter.text, base.version or 0, floor(os.clock() * 2) }, '\1')
    if id == rowsId then return rows end
    rows, rowsId = {}, id
    local text = U.lower(U.trim(filter.text))
    local function fits(name, model, plate)
        return text == '' or U.lower(name):find(text, 1, true) or tostring(model):find(text, 1, true) or plate and U.lower(plate):find(text, 1, true)
    end
    if mine then
        for _, one in ipairs(cars.all()) do if fits(cars.title(one), one.model, one.plate) then rows[#rows + 1] = { one = one, model = one.model, name = cars.title(one) } end end
        return rows
    end
    local own = {}
    for _, one in ipairs(cars.all()) do own[one.model] = own[one.model] or one end
    local function put(model)
        local name = base.about(model).name or hud.handling.about(model).file or 'ID ' .. model
        if fits(name, model) then rows[#rows + 1] = { model = model, name = name, own = own[model], top = base.top(model) or base.stock(model) or 0 } end
    end
    for model in pairs(base.list) do put(model) end
    for model in pairs(hud.handling.models) do if not base.list[model] then put(model) end end
    table.sort(rows, function(a, b) -- самые быстрые сверху, потом те, чьей скорости ещё не знаем
        if a.top ~= b.top then return a.top > b.top end
        if a.name ~= b.name then return a.name < b.name end
        return a.model < b.model
    end)
    return rows
end

local BUTTONS = { { 'name', 'Имя' }, { 'again', 'Учить заново' }, { 'forget', 'Забыть' } }

local function press(button, one)
    if button == 'name' then
        edit = not (edit and edit.one == one) and { one = one, title = cars.title(one) } or nil
    elseif button == 'again' then
        cars.again(one)
    else
        cars.forget(one)
        if edit and edit.one == one then edit = nil end
    end
    rowsId, newsId = nil, nil
end

local function drawRow(row, x, y, w, now)
    local S, one = ui.S, row.one
    local h = ROW * S
    local hot = one and over(x - 6 * S, y, w + 12 * S, h) and not ui.popup
    if hot or edit and edit.one == one and one then ui.box(x - 6 * S, y, w + 12 * S, h, 'surface', 1) end
    ui.line(x, y, x + w, y, 'line')
    if now then ui.box(x - 6 * S, y + 8 * S, 2 * S, h - 16 * S, 'accent', 1, 0) end

    local mine = one or row.own
    if mine then
        local number, note, color = speed(mine)
        right(x + w - 270 * S, y + 5 * S, number, color, 'mono')
        right(x + w - 270 * S, y + 25 * S, note, 'text3', 'small')
    else
        right(x + w - 270 * S, y + 14 * S, 'не ездил', 'text3', 'small')
    end
    if hot then -- кнопки под мышью вместо двух последних колонок
        local at = x + w
        for i = #BUTTONS, 1, -1 do
            at = at - ui.measure(BUTTONS[i][2], 'small') - 20 * S
            if chip(('##car%s%d%s'):format(BUTTONS[i][1], one.model, one.plate or ''), at, y + 12 * S, BUTTONS[i][2]) then press(BUTTONS[i][1], one) end
            at = at - 6 * S
        end
    else
        local text, color = common(row.model)
        right(x + w - 110 * S, y + 14 * S, text, color, 'mono')
        local hp = mine and mine.hp > 0 and mine.hp or not one and base.about(row.model).hp
        right(x + w, y + 14 * S, hp and tostring(hp) or '-', hp and 'text2' or 'text3', 'mono')
    end

    ui.list():PushClipRect(Vec2(x, y), Vec2(x + w - 420 * S, y + h), true)
    ui.text(x, y + 6 * S, row.name, 'text')
    if one then mark(row.model, x + ui.measure(row.name) + 10 * S, y + 7 * S) end
    ui.text(x, y + 25 * S, about(row.name, row.model, one and one.plate, one and (now and 'сейчас' or when(one.used))), 'text2', 'small')
    ui.list():PopClipRect()
end

local function drawEdit(x, y, w)
    local S = ui.S
    ui.box(x - 6 * S, y, w + 12 * S, (EDIT - 4) * S, 'surface', 1)
    local text, entered = ui.inputAt('##carname', x, y + 4 * S, 300 * S, edit.title, { max = 24, hint = 'Как назвать, например Инферно', enter = true })
    if text then edit.title = text end
    if ui.buttonAt('##cardone', x + 312 * S, y + 4 * S, 88 * S, 'Готово', 'main') or entered then
        cars.rename(edit.one, edit.title)
        edit, rowsId = nil, nil
    elseif ui.buttonAt('##carclose', x + 408 * S, y + 4 * S, 88 * S, 'Отмена') then
        edit = nil
    end
end

local function drawList()
    local S = ui.S
    ui.gap(14)
    local x, y, w = ui.place()
    local text = ui.inputAt('##carfind', x, y, 260 * S, filter.text, { max = 40, hint = 'Название или ID' })
    if text then filter.text, limit = text, PORTION end
    local picked = ui.choiceAt('##carwhat', x + 272 * S, y, WHAT, filter.what)
    if picked then filter.what, limit, edit = picked, PORTION, nil end
    ui.finish(x, y, w, 34 * S)

    local list = pick()
    if #list == 0 then
        ui.gap(6)
        return ui.note(filter.text ~= '' and 'Ничего не нашлось.' or 'Пока пусто. Проедь на любой машине несколько секунд, и она появится здесь.', 'text3')
    end
    x, y, w = ui.place()
    ui.text(x, y + 6 * S, 'Машина', 'text3', 'small')
    right(x + w - 270 * S, y + 6 * S, 'Твоя, км/ч', 'text3', 'small')
    right(x + w - 110 * S, y + 6 * S, 'Сток / тюнинг', 'text3', 'small')
    right(x + w, y + 6 * S, 'HP', 'text3', 'small')
    local at, current = y + 26 * S, cars.now and cars.now.one
    for i = 1, min(#list, limit) do
        local row = list[i]
        if raw.IsRectVisibleVec2(Vec2(x, at), Vec2(x + w, at + ROW * S)) then drawRow(row, x, at, w, row.one ~= nil and row.one == current) end
        at = at + ROW * S
        if edit and edit.one == row.one then
            drawEdit(x, at, w)
            at = at + EDIT * S
        end
    end
    if #list > limit then
        if ui.buttonAt('##carmore', x, at + 8 * S, nil, ('Показать ещё, всего %d'):format(#list)) then limit = limit + 40 end
        at = at + 44 * S
    end
    ui.finish(x, y, w, at - y)
end

------------------------------------------------------------------------- GitHub

local shared -- что ответили на «Открыть GitHub»: { text, at }

local function drawGitHub()
    ui.section('Откуда числа')
    local count = ('машин: %d'):format(base.count)
    local state = base.trouble or base.asking and 'Спрашиваю…'
        or base.cfg.github and base.at > 0 and ('Обновил %s в %s, %s'):format(when(base.at), os.date('%H:%M', base.at), count) or 'Сейчас та, что пришла с тулсом, ' .. count
    if ui.bool('Брать базу с GitHub', 'Раз в день, только названия и числа. ' .. state, base.cfg, 'github') then base.switched() end

    local file = hud.handling
    if file.count > 0 then
        ui.value('Хендлинг игры', ('Отсюда сток каждой машины. Читаю заново при каждом запуске%s'):format(file.at and ', файл от ' .. os.date('%d.%m.%Y', file.at) or ''), 'машин: ' .. file.count, 'text2')
    else
        ui.value('Хендлинг игры', 'Нужны handling.cfg и vehicles.ide в папке игры arizona. Без них сток беру из базы', 'не нашёл', 'warn')
    end

    local rest = 0
    for _, row in ipairs(fresh()) do if not row.told then rest = rest + 1 end end
    local hint = rest > 0 and ('Новых для базы: %d. Откроется GitHub в браузере, весь текст увидишь до отправки. Сам тулс ничего не шлёт'):format(rest)
        or #news > 0 and 'Уже поделился. В базу машины попадут, когда автор их проверит' or 'Пока нечем: измерь предел у машины, которой нет в базе или которая едет быстрее'
    if shared and os.clock() - shared.at < 12 then return ui.value('Поделиться машинами', shared.text, shared.ok and 'открыт' or 'не вышло', shared.ok and 'ok' or 'warn') end
    ui.disabled(rest == 0, function()
        if ui.action('Поделиться машинами', hint, 'Открыть GitHub') then
            local sent = base.share(news)
            shared = { at = os.clock(), ok = sent > 0, text = sent > 0 and ('Открыл в браузере, машин: %d. Проверь текст и нажми зелёную кнопку'):format(sent) or 'Браузер не открылся. Попробуй ещё раз' }
            newsId = nil
        end
    end)
end

return function()
    base.opened()
    drawNow()
    drawList()
    drawGitHub()
end
