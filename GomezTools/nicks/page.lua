-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Вкладка «Плашки»: слева список ников и общая форма, справа стиль выбранного ника.
local G, M = ...
local U, ui, theme = G.util, G.ui, G.theme
local native = M.native
local ffi = require 'ffi'
local raw = require 'mimgui'
local Vec2 = raw.ImVec2

local samples = ffi.new('nh_nick[?]', #M.presets) -- превью готовых стилей
for i, preset in ipairs(M.presets) do native.putStyle(samples[i - 1], preset.style, M.EFFECTS, M.LETTERS) end

local selected, typed, problem = 1, '', nil

local function update()
    G.blur.clear() -- плашки в чате видно за меню
    M.apply()
    M.save()
end

---------------------------------------------------------- та же плашка, что в чате

local function plate(sample, x0, y0, x1, y1, round)
    native.colors(sample)
    local list = ui.list()
    list:PrimReserve(native.indices, native.vertices)
    native.fill(sample, list._VtxWritePtr, list._IdxWritePtr, list._VtxCurrentIdx, raw.GetFontTexUvWhitePixel(),
        x0, y0, x1, y1, round, 1)
    list._VtxWritePtr = list._VtxWritePtr + native.vertices
    list._IdxWritePtr = list._IdxWritePtr + native.indices
    list._VtxCurrentIdx = list._VtxCurrentIdx + native.vertices
end

local function letters(font, x, y, text, style)
    local kind = M.LETTERS[style.letters].id
    x, y = math.floor(x), math.floor(y)
    if kind == 'outline' then
        for i = -1, 1 do
            for j = -1, 1 do
                if i ~= 0 or j ~= 0 then ui.text(x + i, y + j, text, 'black', font) end
            end
        end
    end
    ui.text(x, y, text, kind == 'black' and 'black' or 'white', font)
end

------------------------------------------------------------------ левая колонка

local function add()
    local name, reason = M.readNick(U.utf(typed))
    problem = reason
    if not name then return end
    -- каждому новому другу следующий стиль из готовых, чтобы не путать
    table.insert(M.nicks, { name = name, on = true, style = M.presetStyle(#M.nicks + 1) })
    typed, selected = '', #M.nicks
    update()
end

local function drawNick(i, nick)
    local S = ui.S
    local x, y, w = ui.place()
    local h = 34 * S
    local pressed, hovered = ui.zone('##nick' .. i, x, y, w - 44 * S, h)
    if pressed then selected = i end
    local over = ui.zone('##on' .. i, x + w - 44 * S, y, 44 * S, h)
    if over then
        nick.on = not nick.on
        update()
    end
    if raw.IsRectVisibleVec2(Vec2(x, y), Vec2(x + w, y + h)) then
        local hot = ui.hot('##nick' .. i, hovered)
        if i == selected or hot > 0 then ui.box(x, y, w, h, i == selected and 'raised' or 'surface', i == selected and 1 or hot) end
        if i == selected then ui.list():AddRectFilled(Vec2(x, y + 4 * S), Vec2(x + 2 * S, y + h - 4 * S), ui.c('accent')) end

        -- отступы и сдвиги как в чате: по этой строке видно форму плашки
        local shape = M.shape
        local tw, th = ui.measure(nick.name)
        local side = (shape.pad + 1) * S
        local px, py = x + 10 * S, math.floor(y + (h - th) / 2)
        ui.list():PushClipRect(Vec2(x, y), Vec2(x + w - 46 * S, y + h), true)
        if nick.on then
            plate(native.shared.nick[i - 1], px, py - 1, px + tw + side * 2, py + th + 1, shape.round * S)
            letters('normal', px + side + shape.x * S, py + shape.y * S, nick.name, nick.style)
        else
            ui.text(px + side, py, nick.name, 'text3')
        end
        ui.list():PopClipRect()

        local sw, sh = 26 * S, 14 * S
        local sx, sy = x + w - sw - 8 * S, y + (h - sh) / 2
        ui.box(sx, sy, sw, sh, nick.on and 'accent' or 'line', nil, 3)
        local knob = 10 * S
        ui.box(nick.on and sx + sw - knob - 2 * S or sx + 2 * S, sy + 2 * S, knob, knob, nick.on and 'onaccent' or 'text2', nil, 2)
    end
    ui.finish(x, y, w, h + 2 * S)
end

local function drawShape()
    local shape, LIMIT = M.shape, M.LIMIT
    local new = { round = shape.round, pad = shape.pad, x = shape.x, y = shape.y }
    local function row(name, title, low, high, text)
        local S = ui.S
        local x, y, w = ui.place()
        ui.text(x, y, title, 'text2', 'small')
        local tw = ui.measure(text, 'small')
        ui.text(x + w - tw, y, text, 'text', 'small')
        new[name] = ui.sliderAt('##shape' .. name, x, y + 16 * S, w, new[name], low, high, 1)
        ui.finish(x, y, w, 40 * S)
    end
    local function shift(value, less, more)
        return value == 0 and 'по центру' or (value < 0 and less or more) .. ' на ' .. math.abs(value)
    end

    local x, y, w = ui.place()
    ui.text(x, y, 'Форма, общая для всех', 'text2', 'caption')
    local default = true
    for name, value in pairs(M.SHAPE) do default = default and shape[name] == value end
    if not default then
        local tw, th = ui.measure('Сброс', 'small')
        local pressed, hovered = ui.zone('##resetshape', x + w - tw, y, tw, th)
        ui.text(x + w - tw, y, 'Сброс', hovered and 'text' or 'accent', 'small')
        if pressed then new = U.copy(M.SHAPE) end
    end
    ui.finish(x, y, w, 24 * ui.S)

    row('round', 'Скругление', 0, LIMIT.round, new.round == 0 and 'нет' or new.round .. ' px')
    row('pad', 'Отступы по бокам', 0, LIMIT.pad, new.pad == 0 and 'нет' or new.pad .. ' px')
    row('x', 'Ник по ширине', -shape.pad, shape.pad, shape.pad == 0 and 'нужен отступ' or shift(shape.x, 'левее', 'правее'))
    row('y', 'Ник по высоте', -LIMIT.y, LIMIT.y, shift(shape.y, 'выше', 'ниже'))

    for name, value in pairs(new) do
        if value ~= shape[name] then
            M.setShape(new.round, new.pad, new.x, new.y)
            update()
            break
        end
    end
end

local function drawList(w)
    local S = ui.S
    local x, y = ui.place()
    local text, entered = ui.inputAt('##addnick', x, y, w - 36 * S, typed, { hint = 'Ник или ID', max = 40, enter = true })
    if text then typed, problem = text, nil end
    if ui.iconAt('##addbutton', x + w - 28 * S, y, 'plus') or entered then add() end
    ui.finish(x, y, w, 36 * S)

    local note, color = 'Меняется сразу, в том числе в старых строках чата', 'text2'
    if problem then
        note, color = problem, 'err'
    elseif M.problem then
        note, color = 'Плашки не встали: ' .. M.problem .. '. Ники красятся просто цветом.', 'warn'
    elseif not native.patched then
        note, color = 'Жду чат Аризоны. На другом чате ники красятся просто цветом.', 'text2'
    end
    local _, noteH = ui.measure(note, 'small', w)
    local bottom = noteH + 16 * S + 190 * S
    local top = select(2, ui.place())
    local height = raw.GetWindowPos().y + raw.GetWindowHeight() - top - bottom
    ui.PAD = 0
    ui.scroll('##nicklist', 0, function()
        ui.width = ui.width - 10 * S
        for i, nick in ipairs(M.nicks) do drawNick(i, nick) end
        if #M.nicks == 0 then ui.note('Список пуст') end
    end, math.max(height, 60 * S))
    ui.PAD = 16
    ui.gap(8)
    ui.note(note, color)
    ui.gap(4)
    drawShape()
end

----------------------------------------------------------------- правая колонка

local function drawPresets(nick, w)
    local S = ui.S
    local x, y = ui.place()
    local gap, h = 8 * S, 28 * S
    local step = math.floor((w - gap * 3) / 4)
    local function key(style) return (M.styleText(style):gsub('%d+', '', 1)) end -- скорость не сравниваем
    local current = key(nick.style)
    for i, preset in ipairs(M.presets) do
        local col, line = (i - 1) % 4, math.floor((i - 1) / 4)
        local px, py = x + col * (step + gap), y + line * (h + gap)
        local pressed, hovered = ui.zone('##preset' .. i, px, py, step, h)
        if pressed then
            nick.style = M.presetStyle(i)
            update()
        end
        local chosen = key(preset.style) == current
        plate(samples[i - 1], px, py, px + step, py + h, 4 * S)
        local tw, th = ui.measure(preset.name, 'small')
        letters('small', px + (step - tw) / 2, py + (h - th) / 2, preset.name, preset.style)
        local hot = ui.hot('##preset' .. i, hovered)
        if chosen or hot > 0 then ui.frame(px - 3, py - 3, step + 6, h + 6, chosen and 'text' or 'text3', chosen and 1 or hot, 5, 1.5) end
    end
    ui.finish(x, y, w, math.ceil(#M.presets / 4) * (h + gap) + 4 * S)
end

local function drawColors(nick)
    local S = ui.S
    local colors = nick.style.colors
    local hint = M.EFFECTS[nick.style.effect].hint
    local size = 28 * S
    local extra = (#colors < M.MAX_COLORS and 1 or 0) + (#colors > 1 and 1 or 0)
    local width = (#colors + extra) * (size + 6 * S) - 6 * S
    ui.row('Цвета', hint, width, size, function(x, y)
        for i, hex in ipairs(colors) do
            local px = x + (i - 1) * (size + 6 * S)
            local picked = ui.colorAt('##color' .. i, px, y, size, hex)
            if picked then
                colors[i] = picked
                update()
            end
        end
        local at = x + #colors * (size + 6 * S)
        if #colors < M.MAX_COLORS then
            if ui.iconAt('##addcolor', at, y, 'plus') then
                table.insert(colors, 'FFFFFF')
                update()
            end
            at = at + size + 6 * S
        end
        if #colors > 1 and ui.iconAt('##dropcolor', at, y, 'minus') then
            table.remove(colors)
            update()
        end
    end)
end

local function named(list)
    local items = {}
    for i, item in ipairs(list) do items[i] = { i, item.name } end
    return items
end

local function drawStyle(w)
    local S = ui.S
    local nick = M.nicks[selected]
    if not nick then
        ui.note('Добавь ник слева: можно вписать ID игрока в сети.')
        return
    end
    local x, y = ui.place()
    local h, shape = 52 * S, M.shape
    plate(native.shared.nick[selected - 1], x, y, x + w, y + h, math.min(shape.round * 2.4 * S, h / 2))
    local tw, th = ui.measure(nick.name, 'big')
    letters('big', x + (w - tw) / 2 + shape.x * 1.6 * S, y + (h - th) / 2 + shape.y * 1.6 * S, nick.name, nick.style)
    ui.finish(x, y, w, h + 16 * S)

    drawPresets(nick, w)
    ui.gap(4)

    local style, before = nick.style, M.styleText(nick.style)
    ui.choice('Эффект', nil, named(M.EFFECTS), style, 'effect')
    drawColors(nick)
    ui.slide('Скорость', nil, style, 'speed', 0, 300, 5, function(v) return v == 0 and 'стоит' or v .. '%' end, 200)
    ui.choice('Буквы', nil, named(M.LETTERS), style, 'letters')
    if ui.action('Убрать из списка', 'Старые плашки в чате погаснут сразу', 'Убрать', 'danger') then
        table.remove(M.nicks, selected)
        selected = U.clamp(selected, 1, math.max(1, #M.nicks))
        update()
    elseif M.styleText(nick.style) ~= before then
        update()
    end
end

return function()
    if not native.shared then
        ui.note('Не хватило памяти для плашек, перезапусти игру.', 'err')
        return
    end
    selected = U.clamp(selected, 1, math.max(1, #M.nicks))
    local S = ui.S
    local x, y, w = ui.place()
    local left, gap, pad = 250 * S, 20 * S, 16 * S
    raw.SetCursorScreenPos(Vec2(x + pad, y + pad))
    ui.columns(gap, {
        { left, drawList },
        { w - pad * 2 - gap - left, drawStyle },
    })
end
