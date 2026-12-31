-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Снег, лепестки и листья вокруг открытого диалога. Рисует игра, а не её браузер: тот считает картинку процессором,
-- и падающий снег стоил бы кадров. Окно закрыто: не считается ничего.
-- Поверх самого окна не летит, текст читать не мешает. На верхний край окна ложится.
local G, M = ...
local ffi = require 'ffi'
local raw = require 'mimgui'
local U, theme, window = G.util, G.theme, G.window
local Vec2 = raw.ImVec2
local sin, cos, floor, abs, min, max, sqrt, random, pi = math.sin, math.cos, math.floor, math.abs, math.min, math.max, math.sqrt, math.random, math.pi

local season = {}

local MOST = 560      -- частиц, больше не бывает
local FADE_IN, FADE_OUT = 0.45, 0.35
local LYING = 26      -- лепестков и листьев на верхнем крае
local COLUMN = 4      -- ширина столбика снега на окне

season.KINDS = { { 'auto', 'По сезону' }, { 'snow', 'Снег' }, { 'sakura', 'Сакура' }, { 'leaves', 'Листья' }, { 'autumn', 'Листопад' }, { 'off', 'Нет' } }
season.POWER = { { 'light', 'Лёгкий' }, { 'medium', 'Средний' }, { 'strong', 'Сильный' } }
season.PLACE = { { 'window', 'Вокруг окна' }, { 'screen', 'Весь экран' } }

-- size: от и до в пикселях на экране 1080, fall: скорость, sway: насколько качает, spin: вертится, flip: переворачивается.
-- cells: клетки атласа, чем чаще названа, тем чаще встретится.
local KIND = {
    snow   = { size = { 7, 25 }, fall = { 42, 120 }, sway = 16, wind = 10, spin = 0.5, flip = 0, cells = { 0, 0, 0, 1, 2, 3 }, inks = { 0xFFFFFF, 0xEAF4FF, 0xDCEBFA }, many = 1 },
    sakura = { size = { 15, 34 }, fall = { 34, 78 }, sway = 34, wind = 26, spin = 1.1, flip = 2.2, cells = { 4, 5 }, inks = { 0xFFC4DA, 0xFFABCB, 0xFFDCE9, 0xFF96BE }, many = 0.62 },
    leaves = { size = { 18, 40 }, fall = { 40, 92 }, sway = 42, wind = 22, spin = 1.3, flip = 2.0, cells = { 6, 7 }, inks = { 0x7CC84E, 0x5FAE3C, 0xA2DC68, 0x93C93F }, many = 0.48 },
    autumn = { size = { 18, 40 }, fall = { 42, 96 }, sway = 44, wind = 26, spin = 1.4, flip = 2.0, cells = { 6, 7 }, inks = { 0xE8A23A, 0xD9702E, 0xC8472B, 0xF0C24B }, many = 0.48 },
}
-- many: на весь экран 1080 и вокруг окна, fall и wind: во сколько раз быстрее
local POWER = { light = { 110, 60, 1, 1 }, medium = { 260, 130, 1.15, 1.7 }, strong = { 560, 270, 1.6, 4.5 } }

function season.current(cfg)
    if cfg.effect ~= 'auto' then return cfg.effect end
    local month = tonumber(os.date('%m'))
    return (month == 12 or month <= 2) and 'snow' or month <= 5 and 'sakura' or month <= 8 and 'leaves' or 'autumn'
end

------------------------------------------------------------------------------ картинка

local texture, tried
local function load()
    if texture or tried and os.clock() - tried < 5 then return texture end
    tried = os.clock()
    local ok, made = pcall(raw.CreateTextureFromFile, U.cp(G.root .. '\\dialogs\\season.bin'))
    texture = ok and made or nil
    if not texture and not season.lost then season.lost = true U.log('диалоги: не открылся рисунок dialogs\\season.bin, снега и листьев не будет') end
    return texture
end

------------------------------------------------------------------------------ частицы

pcall(ffi.cdef, 'typedef struct { float x, y, size, fall, way, pace, turn, spin, flip, tilt, near, seen; int cell, ink; } gt_season;')
local bits = ffi.new('gt_season[?]', MOST)
local alive, kind, area, power = 0, nil, nil, nil
local rect, side                  -- окно и панель сбоку от него
local lying, snow, columns = {}, nil, 0
local glow, clock, last = 0, 0, nil -- насколько видно, часы ветра, прошлый кадр

local function reach() return max(rect.h * 0.55, 210 * season.S) end

local function bounds()
    if area == 'screen' then
        local size = raw.GetIO().DisplaySize
        return -30, -30, size.x + 30, size.y + 30
    end
    local m = reach()
    return rect.x - m, rect.y - m, rect.x + rect.w + m, rect.y + rect.h + m
end

local function born(p, anywhere)
    local K, S = KIND[kind], season.S
    local x1, y1, x2, y2 = bounds()
    local near = random() ^ 1.5 -- далёких больше, чем близких
    p.near = near
    p.cell = K.cells[random(#K.cells)]
    if kind == 'snow' and near < 0.35 and p.cell > 1 then p.cell = 0 end -- узор на мелкой не виден
    p.size = (K.size[1] + (K.size[2] - K.size[1]) * near) * S * (p.cell > 1 and kind == 'snow' and 1.25 or 1)
    p.fall = (K.fall[1] + (K.fall[2] - K.fall[1]) * near) * S * (0.85 + random() * 0.3)
    p.way, p.pace = random() * 6.28, 0.5 + random() * 0.8
    p.turn, p.spin = random() * 6.28, (random() - 0.5) * 2 * K.spin
    p.flip, p.tilt = random() * 6.28, K.flip * (0.6 + random() * 0.8)
    p.ink = random(#K.inks) - 1
    p.seen = anywhere and 0 or 1
    p.x = x1 + random() * (x2 - x1)
    p.y = anywhere and y1 + random() * (y2 - y1) or y1 - random() * 40 * S
end

local function fill(many)
    while alive > many do alive = alive - 1 end
    while alive < many do born(bits[alive], true) alive = alive + 1 end
end

----------------------------------------------------------------------- на краю окна

local function clearTop() lying, snow, columns = {}, nil, 0 end

local function pile(x, size) -- снежинка легла в это место края
    if not snow or snow.wide ~= floor(rect.w) then
        columns = min(floor(rect.w / (COLUMN * season.S)), 400)
        snow = { wide = floor(rect.w) }
        for i = 0, columns do snow[i] = 0 end
    end
    local at, half = (x - rect.x) / rect.w * columns, 4
    for i = max(0, floor(at - half)), min(columns, floor(at + half)) do
        local d = (i - at) / half
        local edge = min(1, min(i, columns - i) / 5) -- у скруглённых углов сходит на нет
        local top = (M.cfg.power == 'strong' and 11 or M.cfg.power == 'medium' and 8 or 5.5) * season.S * edge
        if d > -1 and d < 1 then snow[i] = min(top, snow[i] + size * 0.11 * (1 - d * d)) end
    end
end

local function lay(p) -- лепесток лёг на край и полежит
    if #lying >= LYING then return end
    lying[#lying + 1] = { at = (p.x - rect.x) / rect.w, size = p.size, cell = p.cell, ink = p.ink, turn = (random() < 0.5 and 1 or -1) * (1.25 + random() * 0.35), flat = 0.42 + random() * 0.25,
        age = 0, till = 5 + random() * 8 }
end

------------------------------------------------------------------------------- кадр

local vertex, index, quad -- куда пишем вершины этого прохода

local function open(list, count)
    list:PrimReserve(count * 6, count * 4)
    vertex, index, quad = list._VtxWritePtr, list._IdxWritePtr, list._VtxCurrentIdx
end
local function close(list, count)
    list._VtxWritePtr, list._IdxWritePtr, list._VtxCurrentIdx = vertex, index, quad
end

-- Одна картинка: середина, сторона, поворот и насколько она повёрнута к нам ребром.
local function put(x, y, size, turn, flat, cell, color)
    local h = size / 2
    local ax, ay = cos(turn) * h * flat, sin(turn) * h * flat
    local bx, by = -sin(turn) * h, cos(turn) * h
    local u, v = (cell % 4) / 4, floor(cell / 4) / 2
    local a = vertex
    a[0].pos.x, a[0].pos.y, a[0].uv.x, a[0].uv.y, a[0].col = x - ax - bx, y - ay - by, u, v, color
    a[1].pos.x, a[1].pos.y, a[1].uv.x, a[1].uv.y, a[1].col = x + ax - bx, y + ay - by, u + 0.25, v, color
    a[2].pos.x, a[2].pos.y, a[2].uv.x, a[2].uv.y, a[2].col = x + ax + bx, y + ay + by, u + 0.25, v + 0.5, color
    a[3].pos.x, a[3].pos.y, a[3].uv.x, a[3].uv.y, a[3].col = x - ax + bx, y - ay + by, u, v + 0.5, color
    local i = index
    i[0], i[1], i[2], i[3], i[4], i[5] = quad, quad + 1, quad + 2, quad, quad + 2, quad + 3
    vertex, index, quad = a + 4, i + 6, quad + 4
end

-- Цвет: дальние бледнее, повёрнутые ребром темнее.
local function paint(rgb, shade, alpha)
    return floor(alpha * 255) * 16777216 + floor(rgb % 256 * shade) * 65536 + floor(floor(rgb / 256) % 256 * shade) * 256 + floor(floor(rgb / 65536) * shade)
end

local whole, cut = ffi.new('int[?]', MOST), ffi.new('int[?]', MOST) -- кто летит мимо окна, а кого его край режет

local function move(dt)
    local K, P = KIND[kind], POWER[power]
    local x1, y1, x2, y2 = bounds()
    local gust = (0.65 + 0.35 * sin(clock * 0.37) + 0.25 * sin(clock * 0.83 + 1)) * K.wind * P[4] * season.S
    local top, left, right = rect.y, rect.x + 12 * season.S, rect.x + rect.w - 12 * season.S
    local rest = M.cfg.settle
    for i = 0, alive - 1 do
        local p = bits[i]
        p.seen = min(1, p.seen + dt * 1.6)
        p.x = p.x + (sin(clock * p.pace * 1.7 + p.way) * K.sway * season.S * (0.4 + 0.6 * p.near) + gust * (0.35 + 0.65 * p.near)) * dt
        local y = p.y + p.fall * P[3] * (K.flip > 0 and 0.75 + 0.25 * abs(sin(p.flip)) or 1) * dt
        p.turn, p.flip = p.turn + p.spin * dt, p.flip + p.tilt * dt
        if rest and p.y < top and y >= top and p.x > left and p.x < right then
            if kind == 'snow' then pile(p.x, p.size) born(p) y = p.y
            elseif random() < 0.4 then lay(p) born(p) y = p.y end
        end
        p.y = y
        if y > y2 or p.x < x1 - 40 or p.x > x2 + 40 then
            local away = p.x > x2 + 40 or p.x < x1 - 40
            born(p, away)
            if away then p.x = gust > 0 and x1 - random() * 30 or x2 + random() * 30 p.seen = 1 end -- ветром сдуло: прилетит с той стороны
        end
    end
end

local function eachBand(list, fn) -- всё вокруг окна и панели, кусками
    local size = raw.GetIO().DisplaySize
    local x, y, r, b = rect.x, rect.y, rect.x + rect.w, rect.y + rect.h
    local function band(x1, y1, x2, y2)
        if x2 <= x1 or y2 <= y1 then return end
        list:PushClipRect(Vec2(x1, y1), Vec2(x2, y2), false)
        fn()
        list:PopClipRect()
    end
    band(0, 0, size.x, y)
    band(0, b, size.x, size.y)
    band(r, y, size.x, b)
    if side then
        band(0, y, side.x, b)
        band(side.x, y, x, side.y)
        band(side.x, side.y + side.h, x, b)
    else band(0, y, x, b) end
end

local function flying(list, shown)
    local K = KIND[kind]
    local x, y, r, b = side and side.x or rect.x, rect.y, rect.x + rect.w, rect.y + rect.h
    local soft = area ~= 'screen' and reach()
    local free, torn = 0, 0
    for i = 0, alive - 1 do
        local p = bits[i]
        local h = p.size * 0.72
        if p.x + h < x or p.x - h > r or p.y + h < y or p.y - h > b then whole[free] = i free = free + 1
        elseif not (p.x - h > x and p.x + h < r and p.y - h > y and p.y + h < b) or side and p.x - h < rect.x then cut[torn] = i torn = torn + 1 end
    end
    local function draw(p)
        local alpha = (0.55 + 0.45 * p.near) * p.seen * shown
        if soft then -- вокруг окна: к краю своей области тает
            local dx = max(rect.x - p.x, 0, p.x - rect.x - rect.w)
            local dy = max(rect.y - p.y, 0, p.y - rect.y - rect.h)
            alpha = alpha * U.clamp(1.25 - sqrt(dx * dx + dy * dy) / soft * 1.25, 0, 1)
        end
        local face = K.flip > 0 and cos(p.flip) or 1
        local flat = K.flip > 0 and 0.22 + 0.78 * abs(face) or 1
        put(p.x, p.y, p.size, p.turn, flat, p.cell, paint(K.inks[p.ink + 1], K.flip > 0 and 0.8 + 0.2 * abs(face) or 1, alpha))
    end
    if free > 0 then
        open(list, free)
        for i = 0, free - 1 do draw(bits[whole[i]]) end
        close(list)
    end
    if torn > 0 then
        eachBand(list, function()
            open(list, torn)
            for i = 0, torn - 1 do draw(bits[cut[i]]) end
            close(list)
        end)
    end
end

local function resting(list, shown, dt)
    if #lying == 0 then return end
    local K = KIND[kind]
    for i = #lying, 1, -1 do
        local one = lying[i]
        one.age = one.age + dt
        if one.age > one.till + 1 then table.remove(lying, i) end
    end
    if #lying == 0 then return end
    open(list, #lying)
    for _, one in ipairs(lying) do
        local alpha = min(1, one.age * 5) * U.clamp(one.till + 1 - one.age, 0, 1)
        put(rect.x + one.at * rect.w, rect.y - one.size * one.flat * 0.2, one.size, one.turn, one.flat, one.cell, paint(K.inks[one.ink + 1], 0.94, alpha * shown))
    end
    close(list)
end

local function cap(list, shown) -- шапка снега
    if not snow then return end
    local gap, y = rect.w / columns, rect.y + 1
    local light, shade = paint(0xFFFFFF, 1, 0.96 * shown), paint(0xC3D3E6, 1, 0.9 * shown)
    for pass = 1, 2 do -- сперва тень пониже, потом сам снег
        local lift, color = pass == 1 and 0 or 1.6 * season.S, pass == 1 and shade or light
        for i = 0, columns - 1 do
            local a, b = snow[i], snow[i + 1]
            if a + b > 0.8 then
                local x = rect.x + i * gap
                list:AddQuadFilled(Vec2(x, y - a), Vec2(x + gap + 0.6, y - b), Vec2(x + gap + 0.6, y + (pass == 1 and 1.5 or 0) * season.S - min(lift, b)), Vec2(x, y + (pass == 1 and 1.5 or 0) * season.S - min(lift, a)), color)
            end
        end
    end
end

-- Нужен ли кадр: окно открыто или ещё догорает.
function season.when()
    local want = season.current(M.cfg)
    if want == 'off' or not (window.at or glow > 0) then
        if glow == 0 then last = nil end
        return false
    end
    return true
end

function season.frame()
    local now = os.clock()
    local dt = last and U.clamp(now - last, 0, 0.05) or 0
    last = now
    local at, want = window.at, season.current(M.cfg)
    season.S = raw.GetIO().DisplaySize.y / 1080
    if at then
        if rect and (abs(at.w - rect.w) > 1) then clearTop() end -- другое окно: снег с прежнего края не переносим
        rect, side = at, at.side
    end
    if not rect then return end
    if kind ~= want or area ~= M.cfg.place or power ~= M.cfg.power or glow == 0 and at then
        kind, area, power, alive = want, M.cfg.place, M.cfg.power, 0
        clearTop()
    end
    glow = at and min(1, glow + dt / FADE_IN) or max(0, glow - dt / FADE_OUT)
    if at and glow == 0 then glow = 0.01 end
    if glow == 0 then alive = 0 clearTop() return end
    clock = clock + dt
    local size = raw.GetIO().DisplaySize
    local count = POWER[power][area == 'screen' and 1 or 2] * KIND[kind].many
    if area == 'screen' then count = count * U.clamp(size.x / size.y / (16 / 9), 0.7, 2.2) else count = count * U.clamp((rect.w + rect.h) / (850 * season.S), 0.7, 2) end
    fill(min(MOST, floor(count)))
    move(dt)
    local picture = load()
    if not picture then return end
    local list = raw.GetBackgroundDrawList()
    if kind == 'snow' and M.cfg.settle then cap(list, glow) end
    list:PushTextureID(picture)
    flying(list, glow)
    resting(list, glow, dt)
    list:PopTextureID()
end

function season.stop() rect, side, glow, alive, last = nil, nil, 0, 0, nil clearTop() end

return season
