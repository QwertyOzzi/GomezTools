-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- День картинкой для Телеграма. Что на ней, решает card.view, здесь только места, размеры и цвета.
-- Рисуется по шагу за кадр, чтобы игра не дёрнулась: сначала складываем список шагов, заодно узнаём высоту, потом рисуем.
local G = ...
local U = G.util
local max, min, floor = math.max, math.min, math.floor

local photo = {}

-- Высота должна быть близка к ширине: высокую картинку Телеграм в чате ужимает, и буквы становятся мелкими.
local WIDE, SIDE = 400, 18       -- ширина и поля в своих единицах
local SCALE = 2.4                -- пикселей в единице: 960 в ширину, больше Телеграму незачем, а игре тяжело по памяти
local ROOM = WIDE - SIDE * 2
local WEEK, GAP = 118, 22        -- неделя справа от графика по часам, между ними просвет
local WAIT = 15                  -- сек: сколько ждать, пока дорисуется прошлая картинка

-- Цвета Телеграма в тёмной теме. Столбики чуть темнее цвета проекта: на этом фоне так видно и дальтоникам.
local BACK, TILE, LINE = 0x17212B, 0x212D3A, 0x2A3846
local TEXT, DIM = 0xF2F5F8, 0x93A4B4
local COME, GONE, EYES, HERE = 0x12A9B8, 0xE2596A, 0x22DCEC, 0x4FD08A

-- Бот из лого, поле 168 на 168, тот же рисунок, что в core\logo.lua
local HEAD = {
    { 'arc', 65, 65, 65, 180, 90 }, { 'line', 65, 0, 127, 0 }, { 'arc', 127, 9, 9, 270, 180 }, { 'line', 127, 18, 65, 18 },
    { 'arc', 65, 65, 47, 270, -90 }, { 'line', 18, 65, 18, 103 }, { 'arc', 65, 103, 47, 180, -90 }, { 'line', 65, 150, 103, 150 },
    { 'arc', 103, 103, 47, 90, -86 }, { 'line', 149.9, 106, 101, 106 }, { 'arc', 101, 97, 9, 90, 180 }, { 'line', 101, 88, 159, 88 },
    { 'arc', 159, 97, 9, 270, 90 }, { 'line', 168, 97, 168, 103 }, { 'arc', 103, 103, 65, 0, 90 }, { 'line', 103, 168, 65, 168 },
    { 'arc', 65, 103, 65, 90, 90 }, { 'line', 0, 103, 0, 65 },
}

-- Столбики вверх и вниз от одной черты и в одном масштабе: доход и траты можно сравнивать на глаз.
local function chart(add, left, y, width, tall, bins, thick)
    local up, down = 0, 0
    for _, b in ipairs(bins) do up, down = max(up, b.income), max(down, b.spent) end
    local all = max(up + down, 1)
    local zero = y + (up + down > 0 and floor(tall * up / all + 0.5) or tall)
    if up > 0 then zero = max(zero, y + 6) end
    if down > 0 then zero = min(zero, y + tall - 6) end
    local step = width / #bins
    add(function(pic)
        for i, b in ipairs(bins) do
            local x = left + step * (i - 0.5) - thick / 2
            local r = min(thick / 2, 3)
            if b.income > 0 then
                local h = max(2, tall * b.income / all)
                h = min(h, zero - 1 - y)
                pic.box(x, zero - 1 - h, thick, h, COME, h > r and { r, r, 0, 0 } or 0)
            end
            if b.spent > 0 then
                local h = min(max(2, tall * b.spent / all), y + tall - zero - 1)
                pic.box(x, zero + 1, thick, h, GONE, h > r and { 0, 0, r, r } or 0)
            end
        end
        pic.box(left, zero - 0.5, width, 1, LINE)
    end)
end

local function plan(view)
    local steps, y = {}, SIDE
    local function add(fn) steps[#steps + 1] = fn end

    -- кто и когда
    local top = y
    add(function(pic)
        pic.shape(SIDE, top, 20 / 168, HEAD, TEXT)
        pic.box(SIDE + 50 * 20 / 168, top + 41 * 20 / 168, 18 * 20 / 168, 36 * 20 / 168, EYES, 9 * 20 / 168)
        pic.box(SIDE + 95 * 20 / 168, top + 41 * 20 / 168, 18 * 20 / 168, 36 * 20 / 168, EYES, 9 * 20 / 168)
        local width = pic.measure(view.when, 12.5)
        pic.text(SIDE, top + 1.5, ROOM, view.when, 12.5, DIM, 'plain', 'right')
        if view.here then
            width = width + 14
            pic.box(SIDE + ROOM - width, top + 6, 8, 8, HERE, 4)
        end
        pic.text(SIDE + 28, top - 0.5, ROOM - 28 - width - 10, view.who, 15, TEXT, 'bold')
    end)
    y = y + 28

    -- сколько вышло за день
    local head = y
    add(function(pic)
        local points = 33
        while points > 20 and pic.measure(view.net, points, 'bold') > ROOM do points = points - 1 end
        pic.text(SIDE, head + (33 - points), ROOM, view.net, points, TEXT, 'bold')
    end)
    y = y + 46
    for _, text in ipairs(view.notes) do
        local at = y
        add(function(pic) pic.text(SIDE, at, ROOM, text, 12.5, DIM) end)
        y = y + 17
    end

    -- пришло, ушло, в час: точка у подписи заодно говорит, что значит цвет столбика
    y = y + 10
    local tiles, gap = y, 8
    add(function(pic)
        local width = (ROOM - gap * (#view.tiles - 1)) / #view.tiles
        for i, tile in ipairs(view.tiles) do
            local x = SIDE + (width + gap) * (i - 1)
            pic.box(x, tiles, width, 49, TILE, 9)
            local shift = 0
            if tile.mark then
                pic.box(x + 10, tiles + 12, 7, 7, tile.mark == 'come' and COME or GONE, 2)
                shift = 12
            end
            pic.text(x + 10 + shift, tiles + 6.5, width - 16 - shift, tile[1], 12, DIM)
            pic.text(x + 10, tiles + 22, width - 14, tile[2], 16, TEXT, 'bold')
        end
    end)
    y = y + 49

    -- слева день по часам, справа неделя
    y = y + 14
    local title, hours = y, ROOM - WEEK - GAP
    local right = SIDE + hours + GAP
    add(function(pic)
        pic.text(SIDE, title, hours, 'По часам', 12.5, TEXT, 'bold')
        if view.best then pic.text(SIDE, title, hours, view.best, 12, DIM, 'plain', 'right') end
        pic.text(right, title, WEEK, 'Неделя', 12.5, TEXT, 'bold')
        pic.text(right, title, WEEK, view.weekNet, 12, DIM, 'plain', 'right')
    end)
    y = y + 24
    chart(add, SIDE, y, hours, 84, view.hours, 6.5)
    chart(add, right, y, WEEK, 84, view.week, 10)
    y = y + 87
    local under = y
    add(function(pic)
        for i, text in ipairs { '0:00', '6:00', '12:00', '18:00', '24:00' } do
            local at = SIDE + hours * (i - 1) / 4
            if i == 1 then pic.text(at, under, 60, text, 11, DIM)
            elseif i == 5 then pic.text(at - 60, under, 60, text, 11, DIM, 'plain', 'right')
            else pic.text(at - 30, under, 60, text, 11, DIM, 'plain', 'center') end
        end
        for i, b in ipairs(view.week) do
            pic.text(right + WEEK / 7 * (i - 1) - 5, under, WEEK / 7 + 10, b.name, 11, i == 7 and TEXT or DIM, i == 7 and 'bold' or 'plain', 'center')
        end
    end)
    y = y + 16

    -- откуда деньги
    if #view.kinds > 0 then
        y = y + 12
        local first = y
        add(function(pic)
            for i, kind in ipairs(view.kinds) do
                local at = first + (i - 1) * 22
                pic.text(SIDE, at, 126, kind[1], 13, TEXT)
                pic.text(SIDE, at, ROOM, kind[3], 13, TEXT, 'bold', 'right')
                local x, width = SIDE + 134, ROOM - 134 - 72
                pic.box(x, at + 6.5, width, 6, LINE, 3)
                pic.box(x, at + 6.5, max(6, width * min(1, kind[2] / view.kinds.most)), 6, COME, 3)
            end
        end)
        y = y + #view.kinds * 22 - 3
    end

    if #view.foot > 0 then
        y = y + 10
        local foot = y
        add(function(pic)
            pic.box(SIDE, foot, ROOM, 1, LINE)
            pic.text(SIDE, foot + 10, ROOM, view.foot[1], 12.5, DIM)
            if view.foot[2] then pic.text(SIDE, foot + 10, ROOM, view.foot[2], 12.5, DIM, 'plain', 'right') end
        end)
        y = y + 27
    end
    return steps, y + SIDE - 5
end

local library, busy -- busy: когда начали рисовать прошлую

-- done(байты) или done(nil, почему). Ровно один раз и всегда позже, на одном из следующих кадров.
function photo.shoot(view, done)
    G.events.thread('money', function()
        local till = os.clock() + WAIT
        repeat wait(0) until not busy or os.clock() > till
        busy = os.clock()
        local mine = busy
        local pic
        local ok, result = pcall(function()
            library = library or G.load('core/picture')
            local steps, tall = plan(view)
            pic = library.new(WIDE, tall, SCALE, BACK)
            for _, step in ipairs(steps) do
                wait(0)
                step(pic)
            end
            wait(0)
            return pic.png()
        end)
        if pic then pic.free() end
        if busy == mine then busy = nil end
        if not ok then U.log('карточка: ' .. tostring(result)) end
        G.events.soft('money', 'картинка дня', done, ok and result or nil, not ok and 'Не нарисовалась, причина в moonloader.log' or nil)
    end)
end

return photo
