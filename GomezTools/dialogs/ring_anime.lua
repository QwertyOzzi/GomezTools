-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Аура «Аниме» для таймера под ногами: персонаж копит силу, аура растёт, сжимается, вырывается наружу и сворачивается в галочку.
-- Своего отсчёта здесь нет: сколько осталось и сделано ли дело, говорит ring.lua. Он же берёт у игры место ног и грузит этот
-- файл, только когда выбрали «Аниме». Рисует видеокарта, всё из треугольников, время настоящее, а не по числу кадров.
local G = ...
local ffi = require 'ffi'
local bit = require 'bit'
local raw = require 'mimgui'
local theme = G.theme
local sin, cos, floor, abs, min, max, sqrt, exp, atan2, pi = math.sin, math.cos, math.floor, math.abs, math.min, math.max, math.sqrt, math.exp, math.atan2, math.pi

local anime = {}

------------------------------------------------------------------------------ числа

local CHARGE  = { part = 0.4, least = 1.2, most = 6 }                     -- заряд вместе со сжатием: доля времени и пределы, сек
local SQUEEZE = { part = 0.15, least = 0.2, most = 0.45, share = 0.5 }    -- сжатие: доля заряда и пределы, сек, и не больше половины заряда
local GROWTH  = { from = 3, span = 17, power = 0.6, morePower = 0.4, tail = 2.6, moreTail = 1.7 } -- от 3 до 20 секунд сцена растёт
anime.FORCE   = { calm = 0.6, medium = 0.8, most = 1 }                    -- «Сила» из настроек: множитель размаха
local BLAST, HUGE, FOLD, CHECK = 0.07, 0.35, 0.55, 0.5                    -- после нуля, в долях tail: конец взрыва, огромной ауры, сворачивания и начало галочки
local FLASH   = 0.15   -- сек: вспышка не дольше
local CHANGE  = 0.3    -- сек: продлили, отменили, начали новое дело
local CALM_SPIN = 0.3  -- до заряда кольцо ускоряется не больше чем на столько

local BLUE, VIOLET, GOLD, MINT, WHITE = 0x33BFFF, 0x8040FF, 0xFFB847, 0x59FFAD, 0xFFFFFF
local RING, WIDER, PED = 1.11, 1.5, 1.78 -- метры: радиус кольца, во сколько раз шире к концу заряда, рост персонажа
local TOP = -pi / 2

local function clamp(x, a, b) return min(max(x, a), b) end
local function smooth(x) x = clamp(x, 0, 1) return x * x * (3 - 2 * x) end
local function out(x) x = 1 - clamp(x, 0, 1) return 1 - x * x * x end
local function lerp(a, b, t) return a + (b - a) * t end

-- Все длительности от одной: total это сколько идёт дело, force множитель силы.
function anime.phases(total, force)
    local charge = min(total, clamp(total * CHARGE.part, CHARGE.least, CHARGE.most))
    local k = clamp((total - GROWTH.from) / GROWTH.span, 0, 1)
    return {
        charge = charge, squeeze = min(charge * SQUEEZE.share, clamp(charge * SQUEEZE.part, SQUEEZE.least, SQUEEZE.most)),
        power = (GROWTH.power + GROWTH.morePower * k) * (force or 1), tail = GROWTH.tail + GROWTH.moreTail * k,
    }
end

-- Где сцена, когда осталось left: заряд 0..1, сжатие 0..1, разгорание до заряда 0..1, остаток 0..1.
function anime.stage(plan, total, left)
    local quiet = total - plan.charge
    return clamp(1 - (left - plan.squeeze) / (plan.charge - plan.squeeze), 0, 1), clamp(1 - left / plan.squeeze, 0, 1),
        quiet > 0 and clamp((total - left) / quiet, 0, 1) or 1, clamp(left / total, 0, 1)
end

------------------------------------------------------------------------ треугольники

local MOST_V, MOST_I = 32000, 120000
local V, I = ffi.new('ImDrawVert[?]', MOST_V), ffi.new('unsigned short[?]', MOST_I)
local nv, ni, ux, uy, shown = 0, 0, 0, 0, 1

local function tint(rgb, alpha)
    alpha = min(max(alpha, 0), 1) * shown
    return floor(alpha * 255 + 0.5) * 16777216 + bit.lshift(bit.band(rgb, 255), 16) + bit.band(rgb, 0xFF00) + bit.rshift(rgb, 16)
end
local function mix(a, b, t)
    t = clamp(t, 0, 1)
    local r, g, l = bit.rshift(a, 16), bit.band(bit.rshift(a, 8), 255), bit.band(a, 255)
    return floor(r + (bit.rshift(b, 16) - r) * t + 0.5) * 65536 + floor(g + (bit.band(bit.rshift(b, 8), 255) - g) * t + 0.5) * 256 + floor(l + (bit.band(b, 255) - l) * t + 0.5)
end
local function put(x, y, color)
    if nv >= MOST_V then return nv - 1 end
    local p = V[nv]
    p.pos.x, p.pos.y, p.uv.x, p.uv.y, p.col = min(max(x, -9000), 9000), min(max(y, -9000), 9000), ux, uy, color
    nv = nv + 1
    return nv - 1
end
local function tri(a, b, c)
    if ni + 3 > MOST_I then return end
    I[ni], I[ni + 1], I[ni + 2] = a, b, c
    ni = ni + 3
end
local function weave(before, now, wide) -- полоса между двумя соседними рядами точек
    for i = 0, wide - 2 do
        tri(before + i, before + i + 1, now + i + 1)
        tri(before + i, now + i + 1, now + i)
    end
end
local function flush(list)
    if ni > 0 then
        list:PrimReserve(ni, nv)
        local first, id = list._VtxCurrentIdx, list._IdxWritePtr
        ffi.copy(list._VtxWritePtr, V, nv * ffi.sizeof('ImDrawVert'))
        if first == 0 then ffi.copy(id, I, ni * 2) else for i = 0, ni - 1 do id[i] = first + I[i] end end
        list._VtxWritePtr, list._IdxWritePtr, list._VtxCurrentIdx = list._VtxWritePtr + nv, id + ni, first + nv
    end
    nv, ni = 0, 0
end
function anime.size() return nv, ni end

-------------------------------------------------------------------------------- шум

-- Готовая таблица 128 на 128, края сходятся. Из неё и языки пламени, и случайные числа для искр.
local SIDE = 128
local CLOUD, DICE = ffi.new('float[?]', SIDE * SIDE), ffi.new('float[?]', SIDE * SIDE)
do
    local seed = 20270101
    for i = 0, SIDE * SIDE - 1 do
        seed = (seed * 16807) % 2147483647
        DICE[i] = seed / 2147483647
    end
    local low, high = 1e9, -1e9
    for y = 0, SIDE - 1 do for x = 0, SIDE - 1 do
        local sum = 0
        for n, step in ipairs { 8, 4, 2 } do
            local cells = SIDE / step
            local cx, cy = floor(x / step), floor(y / step)
            local fx, fy = smooth(x / step - cx), smooth(y / step - cy)
            local function at(i, j) return DICE[(j % cells) * SIDE + (i % cells) + n * 31] end
            sum = sum + lerp(lerp(at(cx, cy), at(cx + 1, cy), fx), lerp(at(cx, cy + 1), at(cx + 1, cy + 1), fx), fy) * (n == 1 and 1 or n == 2 and 0.42 or 0.16)
        end
        CLOUD[y * SIDE + x] = sum
        low, high = min(low, sum), max(high, sum)
    end end
    for i = 0, SIDE * SIDE - 1 do CLOUD[i] = (CLOUD[i] - low) / (high - low) * 2 - 1 end
end
local function cloud(x, y) -- -1..1
    local cx, cy = bit.tobit(x - 0.5), bit.tobit(y - 0.5) -- это floor, только быстрый
    local fx, fy = x - cx, y - cy
    local x0, x1, y0, y1 = bit.band(cx, 127), bit.band(cx + 1, 127), bit.band(cy, 127) * SIDE, bit.band(cy + 1, 127) * SIDE
    local a, b = CLOUD[y0 + x0], CLOUD[y1 + x0]
    a, b = a + (CLOUD[y0 + x1] - a) * fx, b + (CLOUD[y1 + x1] - b) * fx
    return a + (b - a) * fy
end
local function dice(one, lap, salt) return DICE[bit.band(one * 131 + lap * 577 + salt * 2399, SIDE * SIDE - 1)] end

------------------------------------------------------------------------------- место

-- Метры от ног персонажа -> точка экрана. Числа присылает ring.lua: он спросил игру о нескольких точках, остальное умножение.
local a0, a1, a2, a3, b0, b1, b2, b3, c0, c1, c2, c3 = 0, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0
local ox, oy = 0, 0                     -- дрожь: сдвигается только рисунок, камера игры стоит
local fx, fy, px, upx, upy, up = 0, 0, 1, 0, -1, 1 -- ноги, пикселей в метре поперёк, куда на экране «вверх» и сколько там пикселей в метре
local car = false                       -- персонаж в машине: не закрашиваем и её
-- То же место для силуэта: его середина с дрожью и множители «пиксели -> метры». Машина вдвое с лишним больше персонажа.
local atX, atY, sideX, sideY, highX, highY = 0, 0, 1, 0, 0, 1
local function nudge(x, y) ox, oy, atX, atY = x, y, fx + x, fy + y end
local view                              -- { слева, сверху, справа, снизу }

local function spot(x, y, z)
    local d = c0 + c1 * x + c2 * y + c3 * z
    if d < 0.4 then return end
    return (a0 + a1 * x + a2 * y + a3 * z) / d + ox, (b0 + b1 * x + b2 * y + b3 * z) / d + oy, d
end

local function stand(s)
    local m = s.space
    a0, a1, a2, a3, b0, b1, b2, b3, c0, c1, c2, c3 = m[1], m[2], m[3], m[4], m[5], m[6], m[7], m[8], m[9], m[10], m[11], m[12]
    px, car = m.px, m.car
    ox, oy = 0, 0
    local hx, hy = spot(0, 0, 1)
    fx, fy = spot(0, 0, 0)
    if not hx or not fx then return false end
    nudge(0, 0)
    local long = sqrt((hx - fx) ^ 2 + (hy - fy) ^ 2)
    if long > 1 then upx, upy = (hx - fx) / long, (hy - fy) / long else upx, upy = 0, -1 end
    up = max(long, px * 0.6) -- камера смотрит сверху: пламя короче, но не плоское
    local big = car and 4.2 or 1
    sideX, sideY, highX, highY = upy / px / big, -upx / px / big, upx / up / (car and 1.15 or 1), upy / up / (car and 1.15 or 1)
    local w, h = (view[3] - view[1]) * 0.04, (view[4] - view[2]) * 0.04
    return hx > view[1] - w and hx < view[3] + w and hy > view[2] - h and hy < view[4] + h
end

-- Сколько ауры оставить в точке экрана: на самом персонаже почти ничего, рядом с ним всё. Ширина силуэта по высоте лежит в
-- таблице, шаг 1/16 метра: ноги уже плеч, голова уже всего. Машину закрываем целиком, вниз без края.
local BODY = ffi.new('float[64]')
for i = 0, 63 do
    local high = i / 16
    BODY[i] = high < 0.7 and 0.2 or high < 1 and 0.2 + (high - 0.7) * 0.4 or high < 1.35 and 0.32 or max(0.32 - (high - 1.35) * 0.55, 0.13)
end
local function clear(x, y)
    local dx, dy = x - atX, y - atY
    local side, high = abs(dx * sideX + dy * sideY), dx * highX + dy * highY
    if side > 0.75 or high > 2.2 or high < -0.4 then return 1 end
    local off = max(high - 1.66, -high, 0)
    local d = (sqrt(side * side + off * off) - BODY[max(high, 0) * 16]) * 5.9
    if d >= 1 then return 1 elseif d <= 0 then return 0.05 end
    return 0.05 + 0.95 * d * d * (3 - 2 * d)
end

------------------------------------------------------------------------------ фигуры

local function arc(x, y, r, half, from, to, rgb, alpha, soft)
    local steps, before = max(3, math.ceil(abs(to - from) * clamp(r / 5, 3, 14))), nil
    local on, off = tint(rgb, alpha), tint(rgb, 0)
    for i = 0, steps do
        local a = from + (to - from) * i / steps
        local c, s, inner = cos(a), sin(a), max(r - half, 0)
        local now = put(x + c * max(inner - soft, 0), y + s * max(inner - soft, 0), off)
        put(x + c * inner, y + s * inner, on)
        put(x + c * (r + half), y + s * (r + half), on)
        put(x + c * (r + half + soft), y + s * (r + half + soft), off)
        if before then weave(before, now, 4) end
        before = now
    end
end

local function stroke(x1, y1, x2, y2, half, rgb, alpha) -- отрезок с круглыми концами
    local a = atan2(y2 - y1, x2 - x1)
    local on, off = tint(rgb, alpha), tint(rgb, 0)
    local first, rim
    for i = 0, 13 do
        local b, cx, cy = a + pi / 2 + (i < 7 and i or i - 1) / 6 * pi, i < 7 and x1 or x2, i < 7 and y1 or y2
        if i >= 7 then b = a - pi / 2 + (i - 7) / 6 * pi end
        local n = put(cx + cos(b) * half, cy + sin(b) * half, on)
        put(cx + cos(b) * (half + 1.1), cy + sin(b) * (half + 1.1), off)
        first = first or n
        if rim then weave(rim, n, 2) if i > 1 then tri(first, rim, n) end end
        rim = n
    end
    weave(rim, first, 2)
end

-- Пятно вокруг точки: rings = { { радиус 0..1, прозрачность 0..1 }, ... } от середины к краю. open: не закрашивать персонажа.
local function blot(x, y, rx, ry, rgb, alpha, rings, open)
    local STEPS = 40
    local before, middle = nil, put(x, y, tint(rgb, alpha * rings[1][2] * (open and clear(x, y) or 1)))
    for n = 2, #rings do
        local one, now = rings[n], nv
        for i = 0, STEPS do
            local a = i / STEPS * 2 * pi
            local sx, sy = x + cos(a) * rx * one[1], y + sin(a) * ry * one[1]
            put(sx, sy, tint(rgb, alpha * one[2] * (open and one[2] > 0 and clear(sx, sy) or 1)))
        end
        if before then weave(before, now, STEPS + 1) else for i = 0, STEPS - 1 do tri(middle, now + i, now + i + 1) end end
        before = now
    end
end
local GLOW   = { { 0, 1 }, { 0.12, 0.9 }, { 0.25, 0.68 }, { 0.4, 0.42 }, { 0.6, 0.18 }, { 0.8, 0.05 }, { 1, 0 } }
local NIGHT  = { { 0, 0 }, { 0.06, 0.12 }, { 0.14, 0.45 }, { 0.28, 0.8 }, { 0.5, 1 }, { 1, 1 } } -- темнеет вокруг, у персонажа светло
local SHADOW = { { 0, 1 }, { 0.5, 0.8 }, { 0.75, 0.35 }, { 1, 0 } }
local function everywhere() return max(view[3] - view[1], view[4] - view[2]) * 1.6 end

-- Искра: вытянутый ромб, яркий в середине.
local function spark(x, y, dx, dy, half, rgb, alpha)
    local long = sqrt(dx * dx + dy * dy)
    if long < half then dx, dy, long = 0, -half, half end
    local wx, wy, off = -dy / long * half, dx / long * half, tint(rgb, 0)
    local m = put(x, y, tint(mix(rgb, WHITE, 0.55), alpha))
    put(x + dx, y + dy, off) put(x + wx, y + wy, off) put(x - dx, y - dy, off) put(x - wx, y - wy, off)
    tri(m, m + 1, m + 2) tri(m, m + 2, m + 3) tri(m, m + 3, m + 4) tri(m, m + 4, m + 1)
end

-- Полоса по кругу на земле. rows: { радиус, высота, цвет, прозрачность } подряд, paint(c) меняет их по ходу дуги, c от 0 до 1.
local rows = {}
for i = 1, 6 do rows[i] = { 0, 0, WHITE, 0 } end
local function row(i, r, z, rgb, alpha) local one = rows[i] one[1], one[2], one[3], one[4] = r, z, rgb, alpha end
local function sheet(from, to, steps, count, paint)
    steps = max(2, math.ceil(abs(to - from) / (2 * pi) * steps))
    local before
    for i = 0, steps do
        local a = from + (to - from) * i / steps
        local ca, sa = cos(a), sin(a)
        paint(i / steps)
        local first, whole = nv, true
        for n = 1, count do
            local one = rows[n]
            local x, y, d = spot(ca * one[1], sa * one[1], one[2])
            if not x then whole = false break end
            put(x, y, tint(one[3], one[4] > 0 and d > c0 and one[4] * clear(x, y) or one[4]))
        end
        if whole and before then weave(before, first, count) end
        before = whole and first or nil
    end
end

------------------------------------------------------------------------------ пламя

-- Сетка, в каждой точке которой считается «насколько здесь пламя». Где ноль, там край: по нему режем треугольники и ведём
-- тонкую яркую кромку. Поэтому языки рваные и отрываются, а край остаётся чётким при любом размере.
local NX, NY, CLOSE = 46, 44, 15 -- клеток поперёк, вверх и из них рядом с персонажем
local WIDE = NX + 1
local NODES = WIDE * (NY + 1)
local F, A, L = ffi.new('float[?]', NODES), ffi.new('float[?]', NODES), ffi.new('float[?]', NODES) -- где пламя, прозрачность, насколько отошли от земли
local X, Y = ffi.new('float[?]', WIDE), ffi.new('float[?]', NY + 1)
local nodes, flat, steep = ffi.new('int[?]', NODES), ffi.new('int[?]', NODES), ffi.new('int[?]', NODES) -- уже поставленные точки: узлы и края на двух сторонах клетки
local inks = ffi.new('int[?]', NY + 1)
local poly = ffi.new('int[8]')
local edge = { thin = 1, halo = 8, rgb = WHITE, alpha = 1 }

local function node(n)
    if nodes[n] < 0 then
        local i, j = n % WIDE, floor(n / WIDE)
        nodes[n] = put(X[i], Y[j], tint(inks[j], A[n]))
    end
    return nodes[n]
end
local function slopeAt(n)
    local i, j = n % WIDE, floor(n / WIDE)
    local l, r, t, b = max(i - 1, 0), min(i + 1, NX), max(j - 1, 0), min(j + 1, NY)
    return (F[j * WIDE + r] - F[j * WIDE + l]) / (X[r] - X[l]), (F[b * WIDE + i] - F[t * WIDE + i]) / (Y[b] - Y[t])
end
local function crossing(seen, slot, n, m) -- край между узлами n и m: одна точка заливки и пять точек кромки
    if seen[slot] >= 0 then return seen[slot] end
    local t = F[n] / (F[n] - F[m])
    local i, j, k, l = n % WIDE, floor(n / WIDE), m % WIDE, floor(m / WIDE)
    local x, y, alpha = lerp(X[i], X[k], t), lerp(Y[j], Y[l], t), max(A[n], A[m])
    local gx, gy = slopeAt(n)
    local hx, hy = slopeAt(m)
    gx, gy = lerp(gx, hx, t), lerp(gy, hy, t)
    local long = sqrt(gx * gx + gy * gy)
    if long > 0 then gx, gy = -gx / long, -gy / long end -- наружу
    local first = put(x, y, tint(inks[j], alpha))
    local bright = edge.alpha * lerp(L[n], L[m], t) * clear(x, y)
    local thin, off = edge.thin, tint(edge.rgb, 0)
    put(x - gx * (thin + 1.2), y - gy * (thin + 1.2), off)
    put(x - gx * thin, y - gy * thin, tint(edge.rgb, bright))
    put(x + gx * thin, y + gy * thin, tint(edge.rgb, bright))
    put(x + gx * (thin + 1.4), y + gy * (thin + 1.4), tint(edge.glow, bright * 0.42))
    put(x + gx * (thin + edge.halo), y + gy * (thin + edge.halo), tint(edge.glow, 0))
    seen[slot] = first
    return first
end

-- Узлы сетки по одной стороне: n клеток от low до high. Вокруг персонажа (from..to) клетки мелкие, иначе его силуэт будет рваным.
local function split(line, n, low, high, from, to)
    from, to = clamp(from, low, high), clamp(to, low, high)
    local left, right = from - low, high - to
    if (high - low) / n <= (to - from) / CLOSE or left + right <= 0 then
        for i = 0, n do line[i] = low + (high - low) * i / n end
        return
    end
    local before = floor((n - CLOSE) * left / (left + right) + 0.5)
    if left > 0 then before = max(before, 1) end
    if right > 0 then before = min(before, n - CLOSE - 1) end
    for i = 0, before do line[i] = low + left * (before > 0 and i / before or 1) end
    for i = 1, CLOSE do line[before + i] = from + (to - from) * i / CLOSE end
    local rest = n - CLOSE - before
    for i = 1, rest do line[before + CLOSE + i] = to + right * i / rest end
end

-- Проходы по одной строке сетки: координаты шума, сам шум, пламя, прозрачность.
local U1, R1, P1, Q1, N1, N2 = ffi.new('float[?]', WIDE), ffi.new('float[?]', WIDE), ffi.new('double[?]', WIDE), ffi.new('double[?]', WIDE), ffi.new('float[?]', WIDE), ffi.new('float[?]', WIDE)
local function upright(across, sway, p, q) for i = 0, NX do P1[i], Q1[i] = (U1[i] + sway) * across + p, q end end
local function fanned(ty, x, long, many, p, q)
    for i = 0, NX do
        local tx = X[i] - x
        P1[i], Q1[i] = tx / (abs(tx) + ty) * many * 1.2 + p, sqrt(tx * tx + ty * ty) * 8 / long + q -- дробь вместо арктангенса: веер почти тот же
    end
end
local function sample(into, kp, p, kq, q) for i = 0, NX do into[i] = cloud(P1[i] * kp + p, Q1[i] * kq + q) end end
local function join(row, base, deep, small, sway)
    for i = 0, NX do
        local f = base - abs(U1[i] + sway) - deep * abs(N1[i]) + small * N2[i]
        F[row + i] = f ~= 0 and f or 1e-6
    end
end
local function fade(row, v, soft, fill)
    for i = 0, NX do
        local low, f = min(max((v - R1[i]) * soft, 0), 1), F[row + i]
        low = low * low * (3 - 2 * low)
        L[row + i] = low
        A[row + i] = f > 0 and fill * low * (0.5 + 0.5 / (1 + 4 * f + 5 * f * f)) or 0 -- у края плотнее, внутри видно игру
    end
end

-- half, high: размер в пикселях, sink: на сколько ниже ног начинается. tongue, tall: ширина и длина языка в долях размера,
-- wild: насколько глубоко они рвут край. fan: языки не вверх, а веером от земли, сколько их на полкруга. ink, top: цвет внизу и наверху.
local function flame(half, high, sink, tongue, tall, wild, fan, seed, flow, ink, top, fill, rim, bright, thin, halo)
    if half < 4 or high < 4 then return end
    local x, y = fx + ox, fy + oy + sink
    local left, right, upper, lower = max(x - 1.3 * half, view[1] - 30), min(x + 1.3 * half, view[3] + 30), max(y - 1.3 * high, view[2] - 30), min(y, view[4] + 30)
    if right - left < 4 or lower - upper < 4 then return end
    split(X, NX, left, right, x - 0.72 * px, x + 0.72 * px)
    split(Y, NY, upper, lower, fy + oy - 2 * up, fy + oy + 0.1 * up)
    local soft, round = high / (0.35 * up + sink * 0.6), sink / high * 1.15
    local across, along = 8 / tongue, 8 / tall
    local root, long = 0.3 * high, tall * high -- откуда расходится веер и какой длины язык
    -- Строку считаем в несколько простых проходов: один большой LuaJIT в 32-битной игре собрать не может, не хватает регистров.
    for i = 0, NX do
        local u = (X[i] - x) / half
        U1[i] = u
        R1[i] = round * (1 - sqrt(1 - min(u * u * 1.25, 1))) -- низ круглый, как след на земле
    end
    local p1, q1, p2, q2 = seed * 19, seed * 7 - flow * (fan and 9 or 7), seed * 5, -flow * (fan and 25 or 21)
    local near, far = x - 0.8 * px, x + 0.8 * px
    if car then near, far = x - 3.2 * px, x + 3.2 * px end
    for j = 0, NY do
        local v = (y - Y[j]) / high
        local body = v < 1 and (1 - v) ^ 0.8 * (0.58 + 1.05 * v) or (1 - v) * 4 -- выше 1,3 уже пусто: там кончается сетка
        local deep, small, sway = wild * (0.17 + v), 0.05 + 0.16 * v, 0.1 * v * sin(v * 4.2 - flow * 2.1 + seed)
        inks[j] = mix(ink, top, v * 1.15)
        -- где брать шум: языки вверх или веером от земли. Гребни шума острые: это и есть языки
        if fan then
            fanned(v * high + root, x, long, fan * 2.55, p1 + 0.9 * sin(v * 3 - flow * 3), q1)
            sample(N1, 1, 0, 1, 0)
            sample(N2, 2.4, p2 - p1 * 2.4, 2.5, q2 - q1 * 2.5)
            join(j * WIDE, 0.8 * body + 0.72 * deep, 2.2 * deep, small, 0)
        else
            upright(across, sway, p1, v * along + q1)
            sample(N1, 1, 0, 1, 0)
            sample(N2, 2.6, p2 - p1 * 2.6, 2.6, q2 - q1 * 2.6)
            join(j * WIDE, body + 0.62 * deep, 1.9 * deep, small, sway)
        end
        fade(j * WIDE, v, soft, fill)
        local sy = Y[j]
        for i = 0, NX do
            if A[j * WIDE + i] > 0 and X[i] > near and X[i] < far then A[j * WIDE + i] = A[j * WIDE + i] * clear(X[i], sy) end
        end
    end
    ffi.fill(nodes, NODES * 4, 255) ffi.fill(flat, NODES * 4, 255) ffi.fill(steep, NODES * 4, 255)
    edge.thin, edge.halo, edge.rgb, edge.glow, edge.alpha = thin, halo, rim, ink, bright
    for j = 0, NY - 1 do for i = 0, NX - 1 do
        local n = j * WIDE + i
        local p, q, r, t = n, n + 1, n + WIDE + 1, n + WIDE
        local ip, iq, ir, it = F[p] > 0, F[q] > 0, F[r] > 0, F[t] > 0
        if ip and iq and ir and it then
            local a, b, c, d = node(p), node(q), node(r), node(t)
            tri(a, b, c) tri(a, c, d)
        elseif ip or iq or ir or it then
            local count, first, last = 0, -1, -1
            for side = 0, 3 do
                local inside, next, slot, seen, from, to
                if side == 0 then inside, next, seen, slot, from, to = ip, iq, flat, p, p, q
                elseif side == 1 then inside, next, seen, slot, from, to = iq, ir, steep, q, q, r
                elseif side == 2 then inside, next, seen, slot, from, to = ir, it, flat, t, r, t
                else inside, next, seen, slot, from, to = it, ip, steep, p, t, p end
                if inside then poly[count] = node(from) count = count + 1 end
                if inside ~= next then
                    local at = crossing(seen, slot, from, to)
                    poly[count] = at count = count + 1
                    if inside then last = at
                    elseif last >= 0 then weave(last + 1, at + 1, 5) last = -1
                    else first = at end
                end
            end
            if last >= 0 and first >= 0 then weave(last + 1, first + 1, 5) end
            for k = 1, count - 2 do tri(poly[0], poly[k], poly[k + 1]) end
        end
    end end
end

-------------------------------------------------------------- готовые искры, камни и трещины

local SPARKS, STONES = 170, 30
local SX, SY, SZ, SS, DX = ffi.new('float[?]', SPARKS + 1), ffi.new('float[?]', SPARKS + 1), ffi.new('float[?]', SPARKS + 1), ffi.new('float[?]', SPARKS + 1), ffi.new('float[?]', SPARKS + 1) -- искры: место в метрах, размер, яркость
local stones = {}
for n = 1, STONES do
    local one = { a = dice(n, 0, 1) * 2 * pi, r = 0.55 + 1.9 * dice(n, 0, 2), size = 0.022 + 0.05 * dice(n, 0, 3) ^ 2, wait = 0.12 + 0.6 * dice(n, 0, 4),
        lift = 0.7 + 1.5 * dice(n, 0, 5), turn = (dice(n, 0, 6) - 0.5) * 9, out = 5 + 9 * dice(n, 0, 7), high = 2.5 + 5 * dice(n, 0, 8), shape = {} }
    for i = 0, 5 do one.shape[i] = 0.7 + 0.5 * dice(n, i, 9) end
    stones[n] = one
end
local cracks = {}
do
    local LONG = 3.1
    local function grow(a, r, steps, wide, lap)
        local line, x, y = { wide = wide }, cos(a) * r, sin(a) * r
        for i = 0, steps do
            line[#line + 1] = { x, y, sqrt(x * x + y * y) / LONG }
            local step = 0.17 + 0.14 * dice(lap, i, 11)
            a = a + (dice(lap, i, 12) - 0.5) * 1.15
            x, y = x + cos(a) * step, y + sin(a) * step
            if wide > 0.7 and i > 1 and i < steps - 2 and dice(lap, i, 13) < 0.33 then
                cracks[#cracks + 1] = grow(a + (dice(lap, i, 14) < 0.5 and -1 or 1) * (0.6 + 0.5 * dice(lap, i, 15)), 0, 3, 0.55, lap * 7 + i)
                local twig = cracks[#cracks]
                for _, p in ipairs(twig) do p[1], p[2] = p[1] + x, p[2] + y p[3] = sqrt(p[1] ^ 2 + p[2] ^ 2) / LONG end
            end
        end
        return line
    end
    for n = 1, 10 do cracks[#cracks + 1] = grow((n + 0.7 * dice(n, 1, 10)) / 10 * 2 * pi, 0.34, 11, 1, n) end
end

local function fissures(reach, size, ink, alpha)
    for _, line in ipairs(cracks) do
        local wideBefore, thinBefore
        for i, p in ipairs(line) do
            local left = reach - p[3]
            if left <= 0 then break end
            local to, from = line[min(i + 1, #line)], line[max(i - 1, 1)]
            local dx, dy = to[1] - from[1], to[2] - from[2]
            local long = max(sqrt(dx * dx + dy * dy), 0.001)
            dx, dy = -dy / long * size, dx / long * size
            local seen, w = alpha * min(left * 5, 1) * (1 - 0.55 * p[3]), line.wide * (0.012 + 0.03 * (1 - p[3])) * min(left * 4, 1)
            local x, y = p[1] * size, p[2] * size
            local x1, y1, d = spot(x - dx * (w + 0.11), y - dy * (w + 0.11), 0.01)
            local x2, y2 = spot(x - dx * w, y - dy * w, 0.01)
            local x3, y3 = spot(x + dx * w, y + dy * w, 0.01)
            local x4, y4 = spot(x + dx * (w + 0.11), y + dy * (w + 0.11), 0.01)
            if not (x1 and x2 and x3 and x4) then break end
            if d > c0 then seen = seen * clear(x2, y2) end
            if car then seen = seen * smooth((p[3] * 3.1 * size - 0.85) / 0.25) end -- под кузовом их не видно
            local now = put(x1, y1, tint(ink, 0))
            put(x2, y2, tint(ink, seen * 0.75)) put(x3, y3, tint(ink, seen * 0.75)) put(x4, y4, tint(ink, 0))
            local hot, mx, my = mix(ink, WHITE, 0.8), (x2 + x3) / 2, (y2 + y3) / 2
            local core = put(lerp(mx, x2, 0.9), lerp(my, y2, 0.9), tint(hot, 0))
            put(mx, my, tint(hot, seen)) put(lerp(mx, x3, 0.9), lerp(my, y3, 0.9), tint(hot, 0))
            if wideBefore then weave(wideBefore, now, 4) weave(thinBefore, core, 3) end
            wideBefore, thinBefore = now, core
        end
    end
end

local function stone(one, x, y, z, turn, ink, alpha)
    if alpha <= 0 then return end
    local sx, sy, d = spot(x, y, z)
    if not sx then return end
    alpha = alpha * (d > c0 and clear(sx, sy) or smooth((d - 0.35 * c0) / (0.3 * c0))) -- летящие прямо в камеру тают
    local r = max(one.size * px * c0 / d, 1.3)
    local m = put(sx, sy, tint(0x332D3C, alpha))
    for i = 0, 5 do
        local a = turn + i / 6 * 2 * pi
        put(sx + cos(a) * r * one.shape[i], sy + sin(a) * r * one.shape[i], tint(mix(0x16131C, ink, 0.25 + 0.55 * max(0, sin(a))), alpha)) -- светится снизу, от ауры
    end
    for i = 1, 6 do tri(m, m + i, m + i % 6 + 1) end
end

------------------------------------------------------------------------------ кольцо

local function ring(size, angle, left, ink, alpha, warm)
    local r, hot = RING * size, mix(ink, WHITE, 0.6)
    local thin = 0.5 + 0.5 / size
    sheet(0, 2 * pi, 48, 4, function()
        row(1, r * 0.2, 0, 0, 0) row(2, r * 0.7, 0, 0x04101A, 0.26 * alpha) row(3, r * 1.06, 0, 0x04101A, 0.4 * alpha) row(4, r * 1.32, 0, 0, 0)
    end)
    sheet(0, 2 * pi, 72, 4, function()
        row(1, r * 0.975, 0, ink, 0) row(2, r * 0.99, 0, hot, 0.34 * alpha) row(3, r * 1.01, 0, hot, 0.34 * alpha) row(4, r * 1.025, 0, ink, 0)
    end)
    local function dash(a, r1, r2, half, rgb, seen)
        sheet(a - half, a + half, 40, 2, function(c) local on = seen * alpha * sin(c * pi) row(1, r * r1, 0, rgb, on) row(2, r * r2, 0, rgb, on) end)
    end
    for i = 0, 17 do dash(i / 18 * 2 * pi + angle, 0.83, 0.865, 0.11, ink, 0.5 + 0.2 * warm) end           -- внутренний пунктир
    for i = 0, 2 do dash(i / 3 * 2 * pi - angle * 0.7, 1.15, 1.18, 0.55, hot, 0.5 + 0.25 * warm) end        -- наружные дужки навстречу
    for i = 0, 2 do dash((i + 0.5) / 3 * 2 * pi - angle * 0.7, 1.14, 1.24, 0.045, WHITE, 0.85) end
    if left > 0.002 then
        local turn = left * 2 * pi
        sheet(TOP, TOP + turn, 84, 5, function(c)
            local on = (0.5 + 0.35 * c) * alpha
            row(1, r * (1 - 0.13 * thin), 0, ink, 0) row(2, r * (1 - 0.022 * thin), 0, ink, on) row(3, r, 0, hot, alpha) row(4, r * (1 + 0.022 * thin), 0, ink, on) row(5, r * (1 + 0.17 * thin), 0, ink, 0)
        end)
        sheet(TOP, TOP + turn, 84, 3, function(c) -- над остатком невысокий свет
            local high = (0.16 + 0.1 * warm) * (0.7 + 0.5 * cloud(c * turn * 9 + 40, angle * 5))
            row(1, r, 0, ink, 0.42 * alpha) row(2, r, high * 0.5, ink, 0.15 * alpha) row(3, r, high, ink, 0)
        end)
        local x, y, d = spot(cos(TOP + turn) * r, sin(TOP + turn) * r, 0.02)
        if x then
            local seen = alpha * (d > c0 and clear(x, y) or 1)
            blot(x, y, 0.2 * px, 0.2 * px, ink, 0.85 * seen, GLOW)
            blot(x, y, 0.045 * px, 0.045 * px, WHITE, seen, SHADOW)
        end
    end
end

------------------------------------------------------------------------ до нуля и после

-- Три слоя пламени. heads: высота в ростах, half: полуширина в метрах, tone: цвет среднего слоя, huge: вырвалась, 1 во весь рост.
local function aura(heads, half, sink, tone, alpha, flow, huge, k)
    local high, wide = heads * PED * up + sink, half * px
    local deep = mix(tone, VIOLET, 0.75)
    local function layer(w, h, fan, seed, ...)
        -- у огромной ауры языки не растут вместе с ней: иначе на экран попадёт одна гладкая середина
        local tall = huge and lerp(0.6, min(3.4 * up / (high * h), 0.6), huge) or 1
        flame(wide * w, high * h, sink * (0.4 + 0.6 * w), 0.68, tall, huge and 0.78 or 0.72, huge and fan, seed, flow, ...)
    end
    layer(1, 1, 15, 1.3, deep, VIOLET, 0.36 * alpha, mix(VIOLET, WHITE, 0.45), 0.85 * alpha, 0.9 * k, 11 * k)
    layer(huge and 0.62 or 0.74, huge and 0.68 or 0.78, 13, 4.1, tone, mix(tone, VIOLET, 0.5), 0.4 * alpha, mix(tone, WHITE, 0.7), 0.95 * alpha, 0.9 * k, 9 * k)
    layer(huge and 0.33 or 0.5, huge and 0.4 or 0.5, 11, 7.7, mix(tone, WHITE, 0.82), mix(tone, WHITE, 0.6), 0.44 * alpha, WHITE, 0.9 * alpha, 0.7 * k, 7 * k)
end

local function before(scene, s, plan, c, q, warm, left)
    local k, now, power = s.k, s.now, plan.power
    local domain = s.domain == true
    local pull = q * q                                     -- сжатие: сначала медленно, потом рывком
    local rise = c ^ 2.3                                   -- растёт всё быстрее
    local tone = mix(BLUE, VIOLET, smooth(c * 1.05) * 0.85)
    local most = 2 + (power - 0.6) * 2.5                   -- при размахе 1 три роста, при 0,6 два
    local far = view[4] - view[2]
    local domainHeads = domain and max(most, far * 0.92 / max(PED * up, 1)) or most
    local heads = lerp(0.6, domainHeads, rise) * (1 - 0.72 * pull)
    local lit = smooth(c / 0.14) * (1 - 0.55 * q ^ 3)
    if s.shake and c > 0 then
        local much = 2.6 * k * c * c * power * (1 - min(q * 3, 1)) -- перед ударом всё замирает
        nudge(much * cloud(now * 31, 3.3), much * cloud(now * 27, 47.7))
    end
    local dark = 0.12 * smooth(c) + 0.5 * out(q)
    if dark > 0.01 and c > 0 then
        local r = everywhere()
        blot(fx, fy - 0.9 * up, r, r, 0x05030C, dark, NIGHT)
    end
    if c > 0 then fissures(out(c) * 1.05 * (1 - 0.35 * pull), 0.55 + 0.45 * power, mix(tone, WHITE, 0.1), min(c * 6, 1) * (1 - 0.5 * pull)) end
    ring((1 + (WIDER - 1) * smooth(c) * c ^ 0.4) * (1 - 0.86 * pull), scene.angle, left, tone, (0.82 + 0.18 * warm) * (1 - 0.6 * q ^ 4), max(warm * 0.5, c))
    for n = 0, 2 do -- кольца сходятся к центру
        local p = q * 1.7 - n * 0.3
        if q > 0 and p > 0 and p < 1 then
            local r, seen = 3.4 * (1 - p ^ 1.6) + 0.2, sin(p * pi)
            sheet(0, 2 * pi, 64, 4, function() row(1, r * 0.95, 0, tone, 0) row(2, r, 0, mix(tone, WHITE, 0.5), 0.8 * seen) row(3, r + 0.04, 0, tone, 0.5 * seen) row(4, r * 1.14 + 0.05, 0, tone, 0) end)
        end
    end
    if c > 0 then
        blot(fx + ox, fy - (0.5 + 0.35 * heads) * up + oy, (1.1 + 0.9 * rise) * px, (0.9 + 0.75 * heads) * up, tone, 0.3 * lit, GLOW, true)
        local normalHalf = lerp(0.62, 1.05 + 0.25 * power, rise)
        local domainHalf = domain and max(normalHalf, (view[3] - view[1]) * 0.56 / max(px, 1)) or normalHalf
        aura(heads, domainHalf * (s.space.car and 2 or 1) * (1 - 0.5 * pull), 0.12 * up, tone, lit, scene.flow, domain and smooth(c) or nil, k)
    end
    local stoneCount = domain and 12 or STONES
    for n = 1, stoneCount do -- отрываются от земли и висят, при сжатии летят к персонажу
        local one = stones[n]
        local age = (c - one.wait) / (1 - one.wait)
        if age > 0 and n <= STONES * power * 1.1 then
            local z = one.lift * age ^ 1.4 * (0.6 + 0.6 * power) + 0.05 * sin(now * 3 + n)
            local r = one.r * (1 - 0.85 * pull)
            stone(one, cos(one.a) * r, sin(one.a) * r, lerp(max(z, 0.02), 1, pull * 0.85), now * one.turn, tone, min(age * 8, 1) * (1 - q ^ 5))
        end
    end
    if c > 0 then
        -- где каждая, потом рисуем: в одном цикле для LuaJIT это слишком длинно
        local sparkCount = domain and 64 or SPARKS
        for n = 1, sparkCount do
            local life = 0.5 + 0.7 * dice(n, 0, 21)
            local clock = now / life + dice(n, 0, 22)
            local lap = floor(clock)
            DX[n] = 0
            if dice(n, lap, 23) < (0.15 + 0.85 * c) * power then
                local age, a = clock - lap, dice(n, lap, 24) * 2 * pi
                local r = (0.25 + 1.5 * dice(n, lap, 25)) * (1 - 0.9 * pull)
                a = a + age * 1.1
                SX[n], SY[n], SZ[n] = cos(a) * r, sin(a) * r, lerp(age * (0.8 + heads * PED * (0.35 + 0.6 * dice(n, lap, 26))), 1, pull)
                SS[n], DX[n] = (1 + 1.8 * dice(n, lap, 27)) * k, sin(age * pi) * (1 - q ^ 4)
            end
        end
        for n = 1, sparkCount do
            if DX[n] > 0.01 then
                local x, y, d = spot(SX[n], SY[n], SZ[n])
                if x then spark(x, y, 0, -SS[n] * (2 + 4 * c), SS[n], n % 3 == 0 and WHITE or tone, DX[n] * (d > c0 and clear(x, y) or 1)) end
            end
        end
    end
end

local WAVES = { { 0, GOLD }, { 0.055, BLUE }, { 0.11, VIOLET } }
local function after(scene, s, plan, t, since, alone)
    local k, power = s.k, plan.power
    local seed = scene.zeroSeed
    local open = 0.3 + 0.7 * (1 - 2 ^ (-10 * min(t / BLAST, 1)))                   -- рывок
    local fold = smooth((t - HUGE) / (FOLD - HUGE))
    local cool = smooth(t / (HUGE * 0.95))
    local tone = mix(GOLD, VIOLET, cool)
    local far = (view[4] - view[2])
    if s.shake and not alone then
        local much = 15 * k * power * exp(-since * 7)
        nudge(much * cloud(since * 46, 11.5 + seed), much * cloud(since * 41, 80.2 + seed) - much * 0.5)
    end
    if t < FOLD then
        fissures(1.15, 0.55 + 0.45 * power, mix(GOLD, VIOLET, cool), (1 - smooth(t / FOLD)) * 0.95)
        for _, wave in ipairs(WAVES) do
            local p = (t - wave[1]) / 0.24
            if p > 0 and p < 1 then
                local r = 0.4 + 13 * power * out(p)
                local seen, trail = (1 - p) ^ 1.3, 0.5 + 1.5 * p
                local hot = mix(wave[2], WHITE, 0.55)
                sheet(0, 2 * pi, 110, 5, function()
                    row(1, max(r - trail, 0), 0, wave[2], 0) row(2, max(r - 0.16, 0), 0, wave[2], 0.5 * seen) row(3, r, 0, hot, seen) row(4, r + 0.05, 0.05, hot, seen) row(5, r + 0.3, 0, wave[2], 0)
                end)
                sheet(0, 2 * pi, 110, 3, function(c) -- стенка света
                    local high = (0.9 - 0.5 * p) * (0.75 + 0.45 * cloud(c * 90, since * 20))
                    row(1, r, 0, wave[2], 0.6 * seen) row(2, r, high * 0.4, wave[2], 0.22 * seen) row(3, r, high, wave[2], 0)
                end)
            end
        end
        local live = (1 - fold) ^ 1.3
        local chest = fy - 1.05 * up
        blot(fx + ox, chest + oy, far * 0.95 * power * open, far * 0.95 * power * open, tone, 0.42 * live * (1 - 0.4 * cool), GLOW, true)
        -- тонкие лучи
        for n = 1, 18 do
            local a = (n + 0.8 * dice(n, seed, 31)) / 18 * 2 * pi + since * 0.12 * (n % 2 * 2 - 1)
            local from, to = 0.62 * px, far * (0.55 + 0.9 * dice(n, seed, 32)) * power * open
            local seen = live * (0.3 + 0.35 * dice(n, seed, 33)) * (0.7 + 0.3 * sin(since * 9 + n * 2)) * (1 - smooth(t / 0.42)) * 1.5
            if seen > 0.01 and to > from then
                local ca, sa, w1, w2 = cos(a), sin(a), 0.5 * k, (1.5 + 4.5 * dice(n, seed, 34)) * k
                local x1, y1, x2, y2, hot = fx + ox + ca * from, chest + oy + sa * from, fx + ox + ca * to, chest + oy + sa * to, mix(tone, WHITE, 0.6)
                local m = put(x1, y1, tint(hot, seen))
                put(x1 - sa * w1 * 2, y1 + ca * w1 * 2, tint(tone, 0)) put(x1 + sa * w1 * 2, y1 - ca * w1 * 2, tint(tone, 0))
                put(lerp(x1, x2, 0.35), lerp(y1, y2, 0.35), tint(hot, seen * 0.7))
                put(x2 - sa * w2 * 2, y2 + ca * w2 * 2, tint(tone, 0)) put(x2 + sa * w2 * 2, y2 - ca * w2 * 2, tint(tone, 0)) put(x2, y2, tint(tone, 0))
                tri(m, m + 1, m + 3) tri(m, m + 3, m + 2) tri(m + 3, m + 1, m + 4) tri(m + 3, m + 4, m + 6) tri(m + 3, m + 6, m + 5) tri(m + 3, m + 5, m + 2)
            end
        end
        -- Огромная аура: при размахе 1 шире и выше экрана. Размер считаем от экрана и переводим в росты и метры.
        local grown = open * (1 + 0.14 * out(t / HUGE)) * power
        local heads = 1.75 * far * grown * (1 - 0.72 * fold) / (PED * up)
        local half = 1.05 * max(view[3] - view[1], far * 1.3) * grown * (1 - 0.86 * fold) / px
        aura(heads, half, (0.12 + 1.1 * power * open * (1 - fold)) * up, tone, live * (1 - 0.25 * cool), scene.flow, 1 - fold, k * (1 + 0.6 * (1 - fold)))
        local stoneCount = s.domain and 12 or STONES
        for n = 1, stoneCount do
            local one = stones[n]
            local speed = one.out * power
            local run = speed * (1 - exp(-1.9 * since)) / 1.9
            local z = 0.9 + one.high * power * since - 4.9 * since * since
            stone(one, cos(one.a) * (0.3 + run), sin(one.a) * (0.3 + run), max(z, 0.02), z > 0.02 and since * one.turn * 2 or one.turn, tone, 1 - smooth((t - 0.25) / 0.28))
        end
    end
    if t < 0.62 then -- искры: разлетаются, тормозят и оседают
        local rest = exp(-2.7 * since)
        local slow = (1 - rest) / 2.7
        local many = floor((s.domain and 64 or SPARKS) * (0.45 + 0.55 * power))
        for n = 1, many do
            local a, push = dice(n, seed, 41) * 2 * pi + since * 0.2, (2.5 + 11 * dice(n, seed, 42)) * power
            local r = 0.35 + push * slow
            SX[n], SY[n] = cos(a) * r, sin(a) * r
            SZ[n] = max(1 + (dice(n, seed, 43) * 7.5 - 1.2) * power * slow * 1.5 - 0.42 * since * since, 0.03)
            SS[n] = (1.1 + 2 * dice(n, seed, 45)) * k
            DX[n] = (1 - smooth((t - 0.22 - 0.15 * dice(n, seed, 44)) / 0.24)) * (0.65 + 0.35 * sin(since * 14 + n))
        end
        local cooler = mix(tone, GOLD, 0.35)
        for n = 1, many do
            if DX[n] > 0.01 then
                local x, y, d = spot(SX[n], SY[n], SZ[n])
                if x then spark(x, y, (x - fx) * 0.22 * rest, (y - fy + up) * 0.22 * rest - SS[n] * 1.5, SS[n], n % 4 == 0 and WHITE or cooler, DX[n] * (d > c0 and clear(x, y) or 1)) end
            end
        end
    end
    local flash = min(FLASH, BLAST * plan.tail)
    if s.flash and not alone and since < flash then
        local r = everywhere()
        blot(fx, fy - 0.9 * up, r, r, WHITE, 0.94 * (1 - since / flash) ^ 1.4, { { 0, 0.72 }, { 0.05, 0.8 }, { 0.14, 1 }, { 1, 1 } })
    end
end

-- Круг, галочка с отскоком, одна волна. p: 0..1 по всей этой части.
local function done(x, y, k, p)
    if p <= 0 or p >= 1 then return end
    local seen = smooth((1 - p) / 0.28) * smooth(p / 0.05)
    local R = 36 * k
    local z = clamp((p - 0.26) / 0.4, 0, 1)
    local jump = 1 + 0.3 * sin(z * 11) * exp(-4.5 * z) * (1 - z)
    local hot = mix(MINT, WHITE, 0.35)
    blot(x, y, R * 1.9, R * 1.9, 0x04120C, 0.6 * seen, SHADOW)
    blot(x, y, R * 2.3, R * 2.3, MINT, 0.3 * seen * smooth(p / 0.3), GLOW)
    local wave = (p - 0.4) / 0.32
    if wave > 0 and wave < 1 then arc(x, y, R * (1 + 1.25 * out(wave)), 1.7 * k * (1 - wave), 0, 2 * pi, MINT, 0.85 * (1 - wave) * seen, 1.6 * k) end
    local turn = smooth(p / 0.27) * 2 * pi
    if turn > 0.02 then
        arc(x, y, R, 1.2 * k, TOP, TOP + turn, MINT, 0.3 * seen, 6 * k)
        arc(x, y, R, 2.1 * k, TOP, TOP + turn, hot, seen, 1.1)
    end
    local grow = out((p - 0.24) / 0.2)
    if grow > 0 then
        local r = R * 0.95 * jump
        local x1, y1, x2, y2, x3, y3 = x - r * 0.46, y + r * 0.03, x - r * 0.11, y + r * 0.37, x + r * 0.5, y - r * 0.35
        local a, b = min(grow / 0.35, 1), clamp((grow - 0.35) / 0.65, 0, 1)
        stroke(x1, y1, lerp(x1, x2, a), lerp(y1, y2, a), 3.2 * k * jump, hot, seen)
        if b > 0 then stroke(x2, y2, lerp(x2, x3, b), lerp(y2, y3, b), 3.2 * k * jump, hot, seen) end
    end
end

------------------------------------------------------------------------------- сцена

-- Компьютер не тянет: сетка вчетверо реже, языки грубее, зато кадры целы. os.clock считает миллисекундами, поэтому берём среднее.
-- Первые кадры медленные у всех, пока LuaJIT собирает код, поэтому верим только трём медленным отрезкам подряд.
local SLOW, FRAMES, TIMES = 4, 50, 3
local spent, counted, slow = 0, 0, 0
local function weigh(seconds)
    spent, counted = spent + seconds * 1000, counted + 1
    if counted < FRAMES then return end
    slow = spent / counted > SLOW and slow + 1 or 0
    if slow >= TIMES and NX > 24 then
        NX, NY, CLOSE = 24, 22, 9
        G.util.log(('таймер действия: «Аниме» рисуется %.0f мс, упрощаю пламя'):format(spent / counted))
    end
    spent, counted = 0, 0
end
function anime.cells() return NX, NY end

function anime.new() return { angle = 0, flow = 0, zeroSeed = 1 } end

-- Кончилась ли сцена. run.good: дело сделано, тогда после нуля идёт ещё tail.
function anime.over(run, now)
    if not run.off then return false end
    if run.good then return now > run.from + run.total + anime.phases(run.total).tail end
    return now - run.off > CHANGE
end

-- s: list, now, run { from, total, off, good }, force, flash, shake, k (пиксель при 100%), view, space { 12 чисел, px, car } или nil, если персонажа
-- не видно, hidden: открыто окно на весь экран, number, name, write, floor, alone: образец в меню.
function anime.draw(scene, s)
    local begun, now, run, k = os.clock(), s.now, s.run, s.k
    local plan, zero = anime.phases(run.total, s.force), run.from + run.total
    local uv = raw.GetFontTexUvWhitePixel()
    nv, ni, ux, uy, view = 0, 0, uv.x, uv.y, s.view
    local step = clamp(now - (scene.last or now), 0, 0.1)
    if scene.run ~= run then -- другое дело или сервер поменял время
        local fresh = not scene.last or now - scene.last > 0.5
        scene.ghost, scene.from = nil, nil
        if not fresh and scene.blown then scene.ghost = { zero = scene.zero, plan = scene.plan, at = now, seed = scene.zeroSeed } end
        if not fresh and not scene.blown then scene.from = { scene.c, scene.q, scene.warm, scene.left, scene.seen } end
        scene.run, scene.changed = run, now
        scene.zeroSeed = floor(zero * 10) % 97 + 1
    end
    scene.last, scene.zero, scene.plan = now, zero, plan
    local still = run.off and not run.good and min(run.off, zero) or now -- отменили: замерло и гаснет
    local c, q, warm, left = anime.stage(plan, run.total, zero - still)
    local seen = run.off and not run.good and clamp(1 - (now - run.off) / CHANGE, 0, 1) or 1
    local part = (now - scene.changed) / CHANGE
    if scene.from then
        if part < 1 then
            local f, e = scene.from, smooth(part)
            c, q, warm, left, seen = lerp(f[1], c, e), lerp(f[2], q, e), lerp(f[3], warm, e), lerp(f[4], left, e), seen * lerp(f[5], 1, e)
        else scene.from = nil end
    elseif not s.alone then seen = seen * out(part) end
    local boom = still >= zero
    scene.blown, scene.c, scene.q, scene.warm, scene.left, scene.seen = boom, c, q, warm, left, seen
    scene.angle = (scene.angle + step * (0.55 * (1 + CALM_SPIN * warm) + 8.5 * c ^ 2.2 + 9 * q)) % (200 * pi)
    scene.flow = (scene.flow + step * (boom and 1.05 or 0.7 + 1.1 * c + 1.6 * q)) % 4096

    shown = theme.alpha
    local t = (now - zero) / plan.tail
    local seenBody = s.space and stand(s) and not s.hidden
    if seenBody then
        if scene.ghost then
            local g = scene.ghost
            local fade = 1 - (now - g.at) / CHANGE
            if fade > 0 then
                shown = theme.alpha * fade
                local keep = scene.zeroSeed
                scene.zeroSeed = g.seed
                after(scene, s, g.plan, (now - g.zero) / g.plan.tail, now - g.zero, true)
                local x, y = spot(0, 0, 2.5)
                if x then done(x, y, k, ((now - g.zero) / g.plan.tail - CHECK) / (1 - CHECK)) end
                scene.zeroSeed = keep
                nudge(0, 0)
            else scene.ghost = nil end
        end
        shown = theme.alpha * seen
        if boom then after(scene, s, plan, t, now - zero, s.alone) else before(scene, s, plan, c, q, warm, left) end
        nudge(0, 0)
    end
    if boom then
        shown = theme.alpha
        local x, y
        if seenBody then x, y = spot(0, 0, 2.5) end
        if x then y = max(y, view[2] + 80 * k) else x, y = (view[1] + view[3]) / 2, lerp(view[2], view[4], 0.4) end
        done(x, y, k, (t - CHECK) / (1 - CHECK))
    end
    -- секунды и название дела под кольцом, как у «Обычной»
    local words
    if seenBody and not boom and s.number then
        local low, from, to = -1e9, 1e9, -1e9
        local r = RING * 1.22 * (1 + (WIDER - 1) * smooth(c))
        for i = 0, 15 do
            local x, y = spot(cos(i / 8 * pi) * r, sin(i / 8 * pi) * r, 0)
            if x then low, from, to = max(low, y), min(from, x), max(to, x) end
        end
        if low > -1e9 then
            local high = s.write(0, nil, s.number, 'big')
            words = { x = (from + to) / 2, high = high, y = min(low + 6 * k, s.floor - high * 1.7) }
            shown = theme.alpha * seen
            blot(words.x, words.y + high * 0.62, 46 * k, 40 * k, 0, 0.55, GLOW)
        end
    end
    flush(s.list)
    if not s.alone and (c > 0 or boom) then weigh(os.clock() - begun) end
    if words then
        s.write(words.x, words.y, s.number, 'big', WHITE, seen)
        if s.name and s.name ~= '' then s.write(words.x, words.y + words.high * 0.94, s.name, 'small', WHITE, 0.82 * seen) end
    end
end

return anime
