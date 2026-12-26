-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Страница «Машины» во вкладке «HUD»: что записано о каждой машине, см. cars.lua. Имя можно поменять, предел выучить заново.
local G, hud = ...
local U, ui, theme = G.util, G.ui, G.theme
local raw = require 'mimgui'
local Vec2 = raw.ImVec2
local cars = hud.cars

local ROW, EDIT = 52, 46
local edit -- какую переименовываем: { one, title }

local function over(x, y, w, h) -- мышь в этом месте страницы
    if not raw.IsWindowHovered() then return false end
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

local function when(at)
    local day = os.date('%d.%m.%Y', at)
    return day == os.date('%d.%m.%Y') and 'сегодня' or day == os.date('%d.%m.%Y', os.time() - 86400) and 'вчера' or os.date('%d.%m', at)
end

-- Предел словами: число, откуда оно, цвет.
local function speed(one)
    if one.sure then return one.top .. ' км/ч', 'предел', 'text' end
    if one.top and one.top >= one.seen then return one.top .. ' км/ч', 'как у такой же, проверю', 'text2' end
    if one.seen > 0 then return one.seen .. ' км/ч', 'пока быстрее не ехал', 'warn' end
    return '…', 'ещё не знаю', 'text3'
end

local BUTTONS = { { 'name', 'Имя' }, { 'again', 'Учить заново' }, { 'forget', 'Забыть' } }

local function drawRow(one, x, y, w, now)
    local S = ui.S
    local h = ROW * S
    local hot = over(x - 6 * S, y, w + 12 * S, h) and not ui.popup
    if hot or edit and edit.one == one then ui.box(x - 6 * S, y, w + 12 * S, h, 'surface', 1) end
    ui.line(x, y, x + w, y, 'line')
    if now then ui.box(x - 6 * S, y + 8 * S, 2 * S, h - 16 * S, 'accent', 1, 0) end

    local number, note, color = speed(one)
    local hp = one.hp > 0 and U.dots(one.hp) .. ' HP' or '—'
    right(x + w, y + 7 * S, hp, one.hp > 0 and 'text' or 'text3', 'mono')
    right(x + w, y + 28 * S, 'самое большое', 'text3', 'small')
    right(x + w - 130 * S, y + 7 * S, number, color, 'mono')
    right(x + w - 130 * S, y + 28 * S, note, 'text3', 'small')

    local edge = x + w - 330 * S
    if hot then
        for i = #BUTTONS, 1, -1 do edge = edge - ui.measure(BUTTONS[i][2], 'small') - 26 * S end
        local at = edge + 26 * S
        for _, button in ipairs(BUTTONS) do
            if chip(('##car%s%d%s'):format(button[1], one.model, one.plate or ''), at, y + 15 * S, button[2]) then
                if button[1] == 'name' then edit = not (edit and edit.one == one) and { one = one, title = cars.title(one) } or nil
                elseif button[1] == 'again' then cars.again(one)
                else
                    cars.forget(one)
                    if edit and edit.one == one then edit = nil end
                end
            end
            at = at + ui.measure(button[2], 'small') + 26 * S
        end
    end
    ui.list():PushClipRect(Vec2(x, y), Vec2(edge, y + h), true)
    ui.text(x + 6 * S, y + 6 * S, cars.title(one), 'text')
    ui.text(x + 6 * S, y + 27 * S, (now and 'сейчас' or when(one.used)) .. ' · ID ' .. one.model .. (one.plate and ' · ' .. one.plate or ''), 'text2', 'small')
    ui.list():PopClipRect()
end

local function drawEdit(x, y, w)
    local S = ui.S
    ui.box(x - 6 * S, y, w + 12 * S, (EDIT - 4) * S, 'surface', 1)
    local text, entered = ui.inputAt('##carname', x + 6 * S, y + 4 * S, 300 * S, edit.title, { max = 24, hint = 'Как назвать, например Инферно', enter = true })
    if text then edit.title = text end
    if ui.buttonAt('##cardone', x + 318 * S, y + 4 * S, 88 * S, 'Готово', 'main') or entered then
        cars.rename(edit.one, edit.title)
        edit = nil
    elseif ui.buttonAt('##carclose', x + 414 * S, y + 4 * S, 88 * S, 'Отмена') then
        edit = nil
    end
end

return function()
    ui.gap(16)
    ui.note('У каждой машины свой предел. Разгонись до упора и подержи газ пару секунд: запомню, и цвета с анимацией подстроятся под неё.', 'text2')
    local list = cars.all()
    if #list == 0 then
        ui.gap(8)
        return ui.note('Пока пусто. Проедь на любой машине несколько секунд, и она появится здесь.', 'text3')
    end
    ui.section(('Записано: %d %s'):format(#list, U.plural(#list, 'машина', 'машины', 'машин')))
    local S, current = ui.S, cars.now and cars.now.one
    local x, y, w = ui.place()
    local at = y
    for _, one in ipairs(list) do
        if raw.IsRectVisibleVec2(Vec2(x, at), Vec2(x + w, at + ROW * S)) then drawRow(one, x, at, w, one == current) end
        at = at + ROW * S
        if edit and edit.one == one then
            drawEdit(x, at, w)
            at = at + EDIT * S
        end
    end
    ui.finish(x, y, w, at - y + 8 * S)
end
