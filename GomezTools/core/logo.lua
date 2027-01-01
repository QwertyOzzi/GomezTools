-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Лого GomezTools: слово одной линией, где вместо первой буквы бот (буква G с глазами), и сам бот отдельно.
-- Рисуется линиями, поэтому чёткое при любом размере меню. В чате того же бота рисует core\gomez_plate.c,
-- на странице HUD cef\online.js: меняешь рисунок здесь, поправь и там.
local G = ...
local U, ui, theme = G.util, G.ui, G.theme
local raw = require 'mimgui'
local Vec2 = raw.ImVec2
local floor, max, min, abs = math.floor, math.max, math.min, math.abs

local logo = { W = 1231, H = 168 } -- размер слова
local LINE, LEFT, TOP = 18, 9, -41 -- толщина линии, поля слева и сверху
local INK, SECOND = 0xF2F5F8, 0xA3B8C4 -- Gomez и tools

------------------------------------------------------------------------ линии

-- Линия рисуется через точки buffer[0..count-1], концы круглые.
local buffer = raw.new.ImVec2[128]()
local function stroke(count, wide, ink, closed)
    if count < 2 then return end
    local list = ui.list()
    list:AddPolyline(buffer, count, ink, closed == true, wide)
    if closed then return end
    for _, i in ipairs { 0, count - 1 } do list:AddCircleFilled(Vec2(buffer[i].x, buffer[i].y), wide / 2, ink, 12) end
end

local function point(i, x, y) buffer[i].x, buffer[i].y = x, y end

-- Глаз: стоячая капсула, а закрытый это лежачая чёрточка. open от 0 до 1.
local function eye(x, y, wide, tall, open, ink)
    local a, b = wide * (0.75 - 0.25 * open), wide * 0.25 + (tall * 0.5 - wide * 0.25) * open
    local less, more = min(a, b), max(abs(a - b), 0.05)
    if b > a then point(0, x, y - more) point(1, x, y + more) else point(0, x - more, y) point(1, x + more, y) end
    stroke(2, less * 2, ink)
end

-- Насколько открыты глаза. age: сколько секунд знак на экране. Просыпается и дальше изредка моргает.
function logo.awake(age)
    if age < 0 then return 0 end
    local open, at = min(age / 0.16, 1), age % 5.6
    for i = 0, floor(age / 5.6) % 3 == 1 and 1 or 0 do -- каждый третий раз дважды
        local from = at - 2.2 - i * 0.3
        if from >= 0 and from < 0.2 then open = abs(from / 0.1 - 1) end
    end
    return open * (2 - open)
end

------------------------------------------------------------------------- слово

-- Линии по центру. Числа парами это точки, { x, y, радиус, от, до } дуга в градусах,
-- { x1, y1, x2, y2, x3, y3 } кривая. loop: замкнутая.
local GOMEZ = {
    { 118, 50, 56, 50, { 56, 106, 56, -90, -180 }, 0, 144, { 56, 144, 56, 180, 90 }, 94, 200, { 94, 144, 56, 90, 0 }, 150, 138 },
    { 150, 138, 92, 138 },
    { { 242, 150, 50, -90, 270 }, loop = true },
    { 336, 200, 336, 131, { 367, 131, 31, 180, 360 }, 398, 200 },
    { 398, 131, { 429, 131, 31, 180, 360 }, 460, 200 },
    { 507, 150, 604, 150 },
    { { 554, 150, 50, 0, -270 }, 718, 200 },
    { 638, 100, 716, 100 },
    { 716, 100, 640, 200 },
}
local TOOLS = {
    { 792, 50, 792, 200 },
    { 762, 100, 886, 100 },
    { { 886, 150, 50, -90, 270 }, loop = true },
    { { 986, 150, 50, -90, 270 }, loop = true },
    { 1080, 50, 1080, 172, { 1108, 172, 28, 180, 90 }, 1174, 200, { 1198, 200, 1213, 191, 1213, 175 },
        { 1213, 158, 1196, 153, 1176.5, 150 }, { 1157, 147, 1142, 142, 1142, 125 }, { 1142, 109, 1156, 100, 1178, 100 }, { 1191, 100, 1201, 105, 1208, 115 } },
}
local EYES = { 50, 95 }
local NAIL = 766

local function points(line)
    local list, i = { loop = line.loop, length = 0, from = math.huge }, 1
    local function add(x, y)
        local last = list[#list]
        local step = last and math.sqrt((x - last[1]) ^ 2 + (y - last[2]) ^ 2) or 1
        if step < 0.01 then return end -- дуга начинается там, где кончилась прямая
        if last then list.length = list.length + step end
        list[#list + 1] = { x, y, list.length }
        list.from = min(list.from, x)
    end
    while line[i] do
        local part = line[i]
        if type(part) == 'number' then
            add(part, line[i + 1])
            i = i + 2
        elseif #part == 5 then
            local x, y, r, from, to = unpack(part)
            local steps = math.ceil(abs(to - from) / 9)
            for n = 0, steps do
                local a = math.rad(from + (to - from) * n / steps)
                add(x + r * math.cos(a), y + r * math.sin(a))
            end
            i = i + 1
        else
            local x0, y0 = list[#list][1], list[#list][2]
            for n = 1, 8 do
                local t = n / 8
                local a, b, c, d = (1 - t) ^ 3, 3 * (1 - t) ^ 2 * t, 3 * (1 - t) * t * t, t ^ 3
                add(a * x0 + b * part[1] + c * part[3] + d * part[5], a * y0 + b * part[2] + c * part[4] + d * part[6])
            end
            i = i + 1
        end
    end
    return list
end
for _, set in ipairs { GOMEZ, TOOLS } do for i, line in ipairs(set) do set[i] = points(line) end end

local LEVELS = { 50, 100, 150, 200 } -- верх, верх строчных, середина, низ: эти линии ставим точно в пиксели
local DRAW, SPREAD = 0.55, 0.6       -- сек на всё слово и какая доля их уходит на то, чтобы волна дошла до конца

-- Слово высотой h пикселей, вернёт ширину. age: сколько секунд оно на экране. Сначала рисуется линией
-- слева направо, потом бот открывает глаза и изредка моргает. Без age стоит спокойно.
-- Файлы тулса кто-то менял (core\prank.lua): бот смотрит исподлобья, а tools висит на одном гвозде.
function logo.word(x, y, h, age)
    local hurt = G.prank and G.prank.on
    local k = h / logo.H
    local wide = max(1.4, LINE * k)
    if wide > 1.7 then wide = floor(wide + 0.5) end
    local half = wide % 2 == 1 and 0.5 or 0
    local level = {}
    for i, value in ipairs(LEVELS) do level[i] = floor(y + (value + TOP) * k - half + 0.5) + half end
    local function put(i, px, py)
        local n = py < 100 and 1 or py < 150 and 2 or 3
        point(i, x + (px + LEFT) * k, level[n] + (py - LEVELS[n]) / 50 * (level[n + 1] - level[n]))
    end
    local function hang(count) -- повернуть точки вокруг гвоздя, он у левого края перекладины буквы t
        local a = 0.17 + 0.035 * math.sin(os.clock() * 2.1)
        local nx, ny, c, s = x + (NAIL + LEFT) * k, level[2], math.cos(a), math.sin(a)
        for i = 0, count - 1 do
            local dx, dy = buffer[i].x - nx, buffer[i].y - ny
            point(i, nx + dx * c - dy * s, ny + dx * s + dy * c)
        end
    end
    local at = age and age / DRAW or 1
    local function draw(set, ink)
        for _, line in ipairs(set) do
            local part = U.clamp((at - line.from / logo.W * SPREAD) / (1 - SPREAD), 0, 1)
            local rest, count = line.length * part * (2 - part), 0
            for i, p in ipairs(line) do
                if p[3] <= rest then
                    put(count, p[1], p[2])
                else
                    local last = line[i - 1]
                    local t = (rest - last[3]) / (p[3] - last[3])
                    put(count, last[1] + (p[1] - last[1]) * t, last[2] + (p[2] - last[2]) * t)
                end
                count = count + 1
                if p[3] > rest then break end
            end
            if hurt and set == TOOLS then hang(count) end
            if part >= 1 and line.loop then stroke(count - 1, wide, ink, true) elseif part > 0 then stroke(count, wide, ink) end
        end
    end
    draw(GOMEZ, ui.c(INK))
    draw(TOOLS, ui.c(SECOND))
    local open = age and logo.awake(age - DRAW) or 1
    if at >= 1 then
        local ink = ui.c(hurt and 'err' or theme.eye())
        if hurt then open = open * 0.5 end
        for _, ex in ipairs(EYES) do eye(x + (ex + LEFT) * k, level[2], wide, max(36 * k, wide * 1.5), open, ink) end
    end
    return logo.W * k
end

--------------------------------------------------------------------------- бот

local QUARTER = {}
for i = 0, 8 do QUARTER[i] = math.cos(math.rad(i * 11.25)) end

-- Бот в квадрате size на size, прямые линии точно в пикселях. o: ink и eye цвета, open насколько открыты
-- глаза, bad глаза крестиками, angry нахмурился, bold линия толще (мельче 21 пикселя она такая всегда).
function logo.bot(x, y, size, o)
    o = o or {}
    x, y, size = floor(x + 0.5), floor(y + 0.5), floor(size + 0.5)
    local small = size < 21
    local bold = o.bold or small
    local wide = max(floor(size * (bold and 0.15 or 0.107) + 0.5), 1)
    local half, inner = wide / 2, size - wide
    local round = inner * 0.3733
    local far = inner - round
    local function whole(part) return floor(inner * part + 0.5) end
    local x0, y0, count = x + half, y + half, 0
    local function add(px, py) point(count, x0 + px, y0 + py) count = count + 1 end
    local step, ink, look = small and 2 or 1, ui.c(o.ink or INK), ui.c(o.eye or theme.eye())
    add(inner * 0.7867, 0)
    for i = 0, 8, step do add(round - round * QUARTER[8 - i], round - round * QUARTER[i]) end
    for i = 0, 8, step do add(round - round * QUARTER[i], far + round * QUARTER[8 - i]) end
    for i = 0, 8, step do add(far + round * QUARTER[8 - i], far + round * QUARTER[i]) end
    local arm = whole(bold and 0.636 or 0.576)
    if arm < far - 0.5 then add(inner, arm) end
    stroke(count, wide, ink)
    count = 0
    add(inner, arm)
    add(inner * 0.6133, arm)
    stroke(2, wide, ink)

    local tall = max(whole(bold and 0.273 or 0.242), wide)
    local middle = y + whole(0.273) + tall / 2
    for _, at in ipairs { bold and 0.364 or 0.333, bold and 0.727 or 0.636 } do
        local ex = x0 + whole(at)
        if o.bad then
            local r = tall * 0.3
            for _, side in ipairs { -1, 1 } do
                point(0, ex - r, middle - r * side)
                point(1, ex + r, middle + r * side)
                stroke(2, wide * 0.6, look)
            end
        else
            eye(ex, middle, wide, tall, o.open or 1, look)
            if o.angry then -- брови сходятся к середине
                local side = at < 0.5 and -1 or 1
                point(0, ex + side * tall * 0.5, middle - tall * 0.78)
                point(1, ex - side * tall * 0.4, middle - tall * 0.36)
                stroke(2, wide * 0.7, ink)
            end
        end
    end
end

-- Значок: бот на скруглённой плашке с переливом, как иконка программы.
local BACK = { 0x11505C, 0x193748, 0x2B2D5C }
function logo.tile(x, y, size, open)
    local list = ui.list()
    local from = list.VtxBuffer.Size
    list:AddRectFilled(Vec2(x, y), Vec2(x + size, y + size), ui.c 'white', size * 0.23, 15)
    for i = from, list.VtxBuffer.Size - 1 do -- перекрашиваем углы: слева сверху первый цвет, справа снизу последний
        local v = list.VtxBuffer.Data[i]
        local at = U.clamp((v.pos.x - x + v.pos.y - y) / size, 0, 2)
        local n = at < 1 and 1 or 2
        v.col = theme.u32(theme.mix(BACK[n], BACK[n + 1], at - n + 1), floor(v.col / 16777216) / 255 / max(theme.alpha, 0.01))
    end
    local side = floor(size * 0.72 + 0.5)
    logo.bot(x + (size - side) / 2, y + (size - side) / 2, side, { open = open })
end

-- Бот посреди пустой страницы: спит, просыпается (awake) или ему плохо (bad, глаза крестиками).
local SIDE = 72
function logo.rest(bad, awake)
    local S = ui.S
    local x, y, w = ui.place()
    local side = floor(SIDE * S)
    local left = floor(x + (w - side) / 2)
    local open = ui.anim('logo rest', awake and 1 or 0, 12)
    logo.bot(left, y, side, { ink = theme.mix('text3', 'text', 0.7 * open), eye = bad and 'err' or theme.mix('text3', theme.eye(), open), open = open, bad = bad })
    if not bad and open < 1 then
        for i = 0, 2 do -- три буквы z по очереди всплывают и тают
            local at = (os.clock() / 4.2 + i / 3) % 1
            local size = (5 + 6 * at) * S
            local zx, zy = left + side + (2 + 22 * at) * S, y + (14 - 40 * at) * S
            local ink = ui.c(theme.mix('bg', 'text3', math.sin(at * math.pi) * (1 - open)))
            for _, line in ipairs { { 0, 0, 1, 0 }, { 1, 0, 0, 1 }, { 0, 1, 1, 1 } } do
                for n = 0, 1 do point(n, zx + size * line[n * 2 + 1], zy + size * line[n * 2 + 2]) end
                stroke(2, 1.5 * S, ink)
            end
        end
    end
    ui.finish(x, y, w, SIDE * S)
end

return logo
