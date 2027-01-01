-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Виды таймера действия: комета, круг под ногами, полоса. Что и когда показывать, решает ring.lua.
-- Картинок нет, всё из треугольников с мягким краем, рисует видеокарта. Сами виды ничего не помнят: где
-- какая искра, считается из времени, поэтому один и тот же код рисует и в игре, и сразу все образцы в меню.
local G = ...
local ffi = require 'ffi'
local bit = require 'bit'
local raw = require 'mimgui'
local U, ui, theme = G.util, G.ui, G.theme
local sin, cos, floor, abs, min, max, sqrt, pi = math.sin, math.cos, math.floor, math.abs, math.min, math.max, math.sqrt, math.pi
local TOP = -pi / 2 -- отсюда начинает кольцо

local look = {}

look.list = {
    { id = 'comet',   name = 'Комета',     about = 'Огонёк бежит по кругу и сыплет искрами', ink = 0xFFA238 },
    { id = 'ground',  name = 'Под ногами', about = 'Круг света на земле вокруг персонажа', ink = 0x58CCFF },
    { id = 'line',    name = 'Полоса',     about = 'Тонкая полоска, почти не закрывает экран', ink = 0xF2C46B },
}
look.byId = {}
for _, one in ipairs(look.list) do look.byId[one.id] = one end

------------------------------------------------------------------------ треугольники

local MOST_V, MOST_I = 9000, 30000
local V, I = ffi.new('ImDrawVert[?]', MOST_V), ffi.new('unsigned short[?]', MOST_I)
local nv, ni, ux, uy, shown = 0, 0, 0, 0, 1

local function tint(rgb, alpha)
    alpha = min(max(alpha, 0), 1) * shown
    return floor(alpha * 255 + 0.5) * 16777216 + bit.lshift(bit.band(rgb, 255), 16) + bit.band(rgb, 0xFF00) + bit.rshift(rgb, 16)
end
local function put(x, y, color)
    if nv >= MOST_V then return nv - 1 end
    local p = V[nv]
    p.pos.x, p.pos.y, p.uv.x, p.uv.y, p.col = x, y, ux, uy, color
    nv = nv + 1
    return nv - 1
end
local function tri(a, b, c)
    if ni + 3 > MOST_I then return end
    I[ni], I[ni + 1], I[ni + 2] = a, b, c
    ni = ni + 3
end
-- Два соседних ряда по wide точек: между ними полоса.
local function weave(before, now, wide)
    for i = 0, wide - 2 do
        tri(before + i, before + i + 1, now + i + 1)
        tri(before + i, now + i + 1, now + i)
    end
end

local function start(alpha)
    local uv = raw.GetFontTexUvWhitePixel()
    nv, ni, ux, uy, shown = 0, 0, uv.x, uv.y, alpha * theme.alpha
end
local function flush(list)
    if ni > 0 then
        list:PrimReserve(ni, nv)
        local first, id = list._VtxCurrentIdx, list._IdxWritePtr
        ffi.copy(list._VtxWritePtr, V, nv * ffi.sizeof('ImDrawVert'))
        for i = 0, ni - 1 do id[i] = first + I[i] end
        list._VtxWritePtr, list._IdxWritePtr, list._VtxCurrentIdx = list._VtxWritePtr + nv, id + ni, first + nv
    end
    nv, ni = 0, 0
end

------------------------------------------------------------------------------ фигуры

-- Дуга толщиной 2 * half. paint(k) отдаёт цвет, прозрачность и долю толщины, k идёт от начала дуги к концу.
-- soft: на сколько пикселей растворяется край.
local function arc(x, y, r, half, from, to, paint, soft)
    soft = soft or 1
    local steps = max(2, math.ceil(abs(to - from) * max((r + half) / 5, 2)))
    local before
    for i = 0, steps do
        local k = i / steps
        local a = from + (to - from) * k
        local rgb, alpha, wide = paint(k)
        local h = half * (wide or 1)
        local c, s, on, off = cos(a), sin(a), tint(rgb, alpha), tint(rgb, 0)
        local inner = max(r - h, 0)
        local now = put(x + c * max(inner - soft, 0), y + s * max(inner - soft, 0), off)
        put(x + c * inner, y + s * inner, on)
        put(x + c * (r + h), y + s * (r + h), on)
        put(x + c * (r + h + soft), y + s * (r + h + soft), off)
        if before then weave(before, now, 4) end
        before = now
    end
end
local function plain(rgb, alpha) return function() return rgb, alpha end end
local function circle(x, y, r, half, rgb, alpha, soft) arc(x, y, r, half, 0, 2 * pi, plain(rgb, alpha), soft) end

-- Круг из колец: { доля радиуса, доля прозрачности }, от середины к краю.
local GLOW  = { { 0.25, 0.72 }, { 0.5, 0.3 }, { 0.75, 0.08 }, { 1, 0 } }
local SHADE = { { 0.55, 0.94 }, { 0.78, 0.62 }, { 0.9, 0.25 }, { 1, 0 } } -- тёмная подложка: цифры читаются и на снегу
local function round(x, y, r, rgb, alpha, rings)
    local steps = max(10, min(56, floor(r * 1.1)))
    local middle, before = put(x, y, tint(rgb, alpha)), nil
    for n, ring in ipairs(rings) do
        local color, now = tint(rgb, alpha * ring[2]), nv
        for i = 0, steps do
            local a = i / steps * 2 * pi
            put(x + cos(a) * r * ring[1], y + sin(a) * r * ring[1], color)
        end
        if n == 1 then for i = 0, steps - 1 do tri(middle, now + i, now + i + 1) end
        else weave(before, now, steps + 1) end
        before = now
    end
end
local function glow(x, y, r, rgb, alpha) round(x, y, r, rgb, alpha, GLOW) end
local DOT = { { 1, 1 }, { 1, 0 } }
local function dot(x, y, r, rgb, alpha)
    DOT[1][1], DOT[2][1] = max(r - 0.5, 0) / (r + 0.5), 1
    round(x, y, r + 0.5, rgb, alpha, DOT)
end

-- Ломаная по точкам { x, y }. paint как у дуги.
local function path(points, half, paint, soft)
    soft = soft or 1
    local before
    for i, p in ipairs(points) do
        local a, b = points[max(i - 1, 1)], points[min(i + 1, #points)]
        local dx, dy = b[1] - a[1], b[2] - a[2]
        local long = sqrt(dx * dx + dy * dy)
        if long > 0 then
            local rgb, alpha, wide = paint((i - 1) / (#points - 1))
            local h, nx, ny = half * (wide or 1), -dy / long, dx / long
            local on, off = tint(rgb, alpha), tint(rgb, 0)
            local now = put(p[1] - nx * (h + soft), p[2] - ny * (h + soft), off)
            put(p[1] - nx * h, p[2] - ny * h, on)
            put(p[1] + nx * h, p[2] + ny * h, on)
            put(p[1] + nx * (h + soft), p[2] + ny * (h + soft), off)
            if before then weave(before, now, 4) end
            before = now
        end
    end
end

local function chance(n, salt) -- одна и та же случайность для одной и той же искры
    local value = sin(n * 12.9898 + salt * 78.233) * 43758.5453
    return value - floor(value)
end

-------------------------------------------------------------------------------- слова

-- s.write(x, y, текст, 'big' | 'small', цвет, прозрачность) пишет по середине x и отдаёт высоту строки.
-- Сделано: вместо цифры галочка.
local function tick(s, x, y, size)
    local grow = ui.ease(U.clamp((s.done - 0.05) / 0.45, 0, 1))
    local p = { { x - size * 0.5, y + size * 0.02 }, { x - size * 0.12, y + size * 0.38 }, { x + size * 0.55, y - size * 0.38 } }
    local function line(a, b, part)
        if part <= 0 then return end
        path({ a, { a[1] + (b[1] - a[1]) * part, a[2] + (b[2] - a[2]) * part } }, size * 0.075, plain(0xFFFFFF, 1))
        dot(a[1], a[2], size * 0.075, 0xFFFFFF, 1)
    end
    line(p[1], p[2], min(grow / 0.35, 1))
    line(p[2], p[3], U.clamp((grow - 0.35) / 0.65, 0, 1))
end

local function center(s) -- цифра и подпись в середине круга
    if s.done then tick(s, s.x, s.y, 30 * s.k) end
    flush(s.list)
    if s.done then return end
    local named = s.name and s.name ~= ''
    local high = s.write(s.x, nil, s.number, 'big')
    local small = named and s.write(s.x, nil, s.name, 'small') or 0
    local at = s.y - (high + small * 0.82) / 2
    s.write(s.x, at, s.number, 'big', 0xFFFFFF, 1)
    if named then s.write(s.x, at + high - small * 0.18, s.name, 'small', 0xFFFFFF, 0.82) end
end

local function burst(s, rgb) -- дело сделано: круг расходится
    if not s.done then return end
    local d = ui.ease(s.done)
    circle(s.x, s.y, s.R * (1 + 0.45 * d), 3 * s.k * (1 - d), rgb, 0.9 * (1 - d), 2)
    glow(s.x, s.y, s.R * (1.2 + 0.5 * d), rgb, 0.5 * (1 - s.done))
end

--------------------------------------------------------------------------------- виды

local draw = {}

-- Кольцо самой Аризоны, для образца в меню.
function draw.off(s)
    round(s.x, s.y, s.R * 1.5, 0x000000, 0.45, SHADE)
    circle(s.x, s.y, s.R, 0.5 * s.k, 0xFFFFFF, 0.45, 0.6)
    arc(s.x, s.y, s.R - 2 * s.k, 2.2 * s.k, TOP, TOP + s.part * 2 * pi, plain(0xFFFFFF, 1))
    center(s)
end

function draw.comet(s)
    local x, y, R, k, ink = s.x, s.y, s.R, s.k, s.ink
    local hot, deep = theme.mix(ink, 0xFFFFFF, 0.75), theme.mix(ink, 0xFF2A00, s.own and 0.55 or 0)
    local turn = s.part * 2 * pi
    round(x, y, R * 1.5, 0x05070B, 0.66, SHADE)
    circle(x, y, R, 0.9 * k, 0xFFFFFF, 0.16)
    if turn > 0.01 then
        arc(x, y, R, 2 * k, TOP, TOP + turn, function(t) return ink, 0.1 + 0.34 * t * t end, 9 * k)
        arc(x, y, R, 2.9 * k, TOP, TOP + turn, function(t)
            if s.done then t = t + (1 - t) * min(1, s.done * 3) end -- круг замкнулся: весь ровно горит
            return t < 0.7 and theme.mix(deep, ink, t / 0.7) or theme.mix(ink, hot, (t - 0.7) / 0.3), 0.35 + 0.65 * t, 0.35 + 0.65 * t
        end)
    end
    burst(s, ink)
    if not s.done then
        if s.lively then
            local RATE = 34
            local last = floor(s.time * RATE)
            for n = last - 30, last do
                local age, life = s.time - n / RATE, 0.4 + 0.5 * chance(n, 1)
                local part = s.part - age / s.total
                if age < life and part > 0 then
                    local a, left = TOP + part * 2 * pi, 1 - age / life
                    local away = R + (chance(n, 2) < 0.3 and -1 or 1) * (6 + 46 * chance(n, 3)) * k * age * (1.5 - age)
                    local back = (8 + 50 * chance(n, 4)) * k * age
                    dot(x + cos(a) * away + sin(a) * back, y + sin(a) * away - cos(a) * back + 26 * k * age * age, (0.7 + 1.5 * chance(n, 5)) * k * left, theme.mix(deep, hot, left), left)
                end
            end
        end
        local hx, hy = x + cos(TOP + turn) * R, y + sin(TOP + turn) * R
        glow(hx, hy, (21 + 2.5 * sin(s.time * 11)) * k, ink, 0.95)
        dot(hx, hy, 4.3 * k, hot, 1)
        dot(hx, hy, 2.4 * k, 0xFFFFFF, 1)
    end
    center(s)
end

-- s.spot(угол, радиус, высота) -> x, y на экране: в игре это настоящая земля вокруг персонажа, в меню нарисованная.
function draw.ground(s)
    local k, ink, t = s.k, s.ink, s.time
    local hot, STEPS = theme.mix(ink, 0xFFFFFF, 0.6), 72
    local _, mid = s.spot(0, 0, 0)
    if not mid then return false end
    local low, left, right = -1e9, 1e9, -1e9
    -- то, что за персонажем, бледнее: рисуем поверх него, а казаться должно, что позади
    local function far(y) return y < mid and 0.5 or 1 end
    local function sheet(from, to, points) -- points(k) -> ряд { радиус, высота, цвет, прозрачность }
        local steps, before = max(2, math.ceil(abs(to - from) / (2 * pi) * STEPS)), nil
        for i = 0, steps do
            local c = i / steps
            local a, list = from + (to - from) * c, points(c)
            local first, whole = nv, true
            for _, p in ipairs(list) do
                local px, py = s.spot(a, p[1], p[2])
                if not px then whole = false break end
                put(px, py, tint(p[3], p[4] * far(py)))
            end
            if whole then
                if before then weave(before, first, #list) end
                before = first
            else before = nil end
        end
    end
    for i = 0, 24 do
        local px, py = s.spot(i / 24 * 2 * pi, 1.34, 0)
        if px then low, left, right = max(low, py), min(left, px), max(right, px) end
    end
    if low < 0 then return false end
    sheet(0, 2 * pi, function() return { { 0.2, 0, 0x000000, 0 }, { 0.75, 0, 0x04101A, 0.3 }, { 1.15, 0, 0x04101A, 0.42 }, { 1.45, 0, 0x000000, 0 } } end)
    sheet(0, 2 * pi, function() return { { 1.08, 0, 0xFFFFFF, 0 }, { 1.1, 0, 0xFFFFFF, 0.3 }, { 1.12, 0, 0xFFFFFF, 0.3 }, { 1.14, 0, 0xFFFFFF, 0 } } end)
    local function dash(a, r1, r2, wide, color, alpha)
        sheet(a - wide, a + wide, function(c) local on = alpha * sin(c * pi) return { { r1, 0, color, on }, { r2, 0, color, on } } end)
    end
    for i = 0, 23 do dash(i / 24 * 2 * pi + t * 0.35, 1.25, i % 6 == 0 and 1.36 or 1.3, 0.05, i % 6 == 0 and hot or 0xFFFFFF, i % 6 == 0 and 0.9 or 0.4) end
    local from, turn = TOP, s.part * 2 * pi
    local flare = s.done and 1 - s.done or 0
    if turn > 0.01 then
        sheet(from, from + turn, function(c) return { { 0.35, 0, ink, 0 }, { 1.05, 0, ink, 0.1 + 0.3 * c * c + 0.3 * flare } } end)
        sheet(from, from + turn, function(c)
            local on = 0.4 + 0.5 * c
            return { { 0.95, 0, ink, 0 }, { 1.07, 0, ink, on }, { 1.11, 0, hot, 1 }, { 1.15, 0, ink, on }, { 1.3, 0, ink, 0 } }
        end)
        sheet(from, from + turn, function(c) -- стена света
            local high = 0.28 + 0.34 * c ^ 3 + 0.05 * sin(c * turn * 7 - t * 5) + 0.7 * flare
            return { { 1.11, 0, ink, 0.5 + 0.2 * c }, { 1.11, high * 0.45, ink, 0.18 + 0.12 * c }, { 1.11, high, ink, 0 } }
        end)
    end
    if not s.done then
        local hx, hy = s.spot(from + turn, 1.11, 0)
        local tx, ty = s.spot(from + turn, 1.11, 1.15)
        if hx and tx then
            path({ { hx, hy }, { hx + (tx - hx) * 0.5, hy + (ty - hy) * 0.5 }, { tx, ty } }, 1.3 * k, function(c) return hot, (1 - c) * far(hy), 1 - 0.5 * c end, 4 * k)
            glow(hx, hy, 15 * k, ink, 0.9 * far(hy))
            dot(hx, hy, 2.6 * k, 0xFFFFFF, far(hy))
        end
    end
    local x = (left + right) / 2
    local high = s.write(x, nil, s.number, 'big')
    local y = min(low + 6 * k, s.floor - high * 1.7)
    glow(x, y + high * 0.62, 46 * k, 0x000000, 0.55)
    if s.done then tick(s, x, y + high * 0.55, 26 * k) end
    flush(s.list)
    if not s.done then
        s.write(x, y, s.number, 'big', 0xFFFFFF, 1)
        if s.name and s.name ~= '' then s.write(x, y + high * 0.94, s.name, 'small', 0xFFFFFF, 0.82) end
    end
end

function draw.line(s)
    local k, ink = s.k, s.ink
    local wide, h = s.wide or 236 * k, 3.4 * k
    local x, y = s.x - wide / 2, s.y
    local hot, deep = theme.mix(ink, 0xFFFFFF, 0.55), theme.mix(ink, 0x301000, 0.35)
    local function bar(from, to, half, paint, soft) -- со скруглёнными концами
        if to - from < 0.5 then return end
        local points = {}
        for i = 0, 24 do points[i + 1] = { from + (to - from) * i / 24, y } end
        path(points, half, paint, soft)
    end
    path({ { x - 34 * k, y - 7 * k }, { x + wide * 0.2, y - 7 * k }, { x + wide * 0.8, y - 7 * k }, { x + wide + 34 * k, y - 7 * k } }, 8 * k,
        function(c) return 0x05070B, (c == 0 or c == 1) and 0 or 0.5 end, 15 * k)
    bar(x, x + wide, h, plain(0x0A0D12, 0.85)) dot(x, y, h, 0x0A0D12, 0.85) dot(x + wide, y, h, 0x0A0D12, 0.85)
    local to, thin = x + wide * s.part, h - 1 * k
    local shine = s.lively and (s.time * 0.55) % 1.5 - 0.25 or -1
    bar(x, to, thin, function(c) return ink, 0.25 + 0.3 * c end, 6 * k)
    dot(x, y, thin, deep, 1)
    bar(x, to, thin, function(c)
        local near = max(0, 1 - abs(c - shine) * 7)
        return theme.mix(theme.mix(deep, ink, min(c * 1.6, 1)), 0xFFFFFF, 0.65 * near), 1
    end)
    if s.done then
        bar(x, x + wide, h * (1 + 1.6 * ui.ease(s.done)), function(c) return hot, 0.8 * (1 - s.done) * min(1, c * 8, (1 - c) * 8) end, 8 * k)
        tick(s, x + wide - 8 * k, y - 15 * k, 15 * k)
    else
        glow(to, y, 15 * k, ink, 0.95)
        dot(to, y, 3.6 * k, hot, 1)
    end
    flush(s.list)
    local named = s.name and s.name ~= ''
    local small = s.write(s.x, nil, 'А', 'small')
    if named then s.write(x, y - h - small - 5 * k, s.name, 'small', 0xFFFFFF, 0.92, 0) end
    if not s.done then s.write(x + wide, y - h - small - 5 * k, s.number .. ' сек', 'small', hot, 1, 1) end
end

-- s: list, x, y, R, k (пиксель при 100%), part, left, total, time, done, number, name, write, spot, floor, ink, own, lively, alpha.
-- Круг под ногами не вышел (камера смотрит мимо, земли не видно): рисуем комету.
function look.draw(id, s)
    start(s.alpha or 1)
    if draw[id](s) == false then
        nv, ni = 0, 0
        draw.comet(s)
    end
end

return look
