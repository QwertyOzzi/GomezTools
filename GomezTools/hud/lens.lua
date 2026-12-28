-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Куда смотрит камера игры. Снег, лепестки и космос вокруг экрана живут в мире игры, а не на стекле монитора: повернул камеру,
-- и они уезжают вбок вместе с дорогой, посмотрел назад, и они улетают от тебя.
-- Места считаем от камеры, в метрах, оси мира игры: x восток, y север, z вверх.
local max, min, abs, exp, sqrt = math.max, math.min, math.abs, math.exp, math.sqrt

local lens = {}
local USUAL = 1.9 -- во сколько раз картинка игры крупнее, чем при угле в 90 градусов по высоте, если измерить не вышло

-- right, up, front оси камеры, late* они же мгновение назад (для смаза), way куда едет машина (drift до выравнивания длины), across и over вправо и вверх от этого пути,
-- focal увеличение, x и y точка экрана, откуда всё летит (или куда, если смотришь назад), clear насколько она вообще видна,
-- turnX и turnY сколько экранов прокрутила камера за всё время, swayX и swayY то же, но пружинит обратно в ноль,
-- moved на сколько камера сдвинулась за кадр сама, без машины, ahead 1 смотрит по ходу, -1 назад
function lens.new()
    return { right = { 1, 0, 0 }, up = { 0, 0, 1 }, front = { 0, 1, 0 }, lateRight = { 1, 0, 0 }, lateUp = { 0, 0, 1 }, lateFront = { 0, 1, 0 },
        way = { 0, 1, 0 }, drift = { 0, 1, 0 }, across = { 1, 0, 0 }, over = { 0, 0, 1 }, moved = { 0, 0, 0 }, focal = USUAL, x = 0.5, y = 0.5, clear = 1, ahead = 1,
        turnX = 0, turnY = 0, swayX = 0, swayY = 0, wide = 16 / 9 }
end

local function dot(a, b) return a[1] * b[1] + a[2] * b[2] + a[3] * b[3] end
local function unit(v)
    local n = sqrt(dot(v, v))
    if not (n > 1e-5) then return false end -- и не число тоже сюда
    v[1], v[2], v[3] = v[1] / n, v[2] / n, v[3] / n
    return true
end
local function copy(to, from) to[1], to[2], to[3] = from[1], from[2], from[3] end
local function closer(to, from, t) for i = 1, 3 do to[i] = to[i] + (from[i] - to[i]) * t end end

local seen, path, before = { 0, 1, 0 }, { 0, 1, 0 }, { 0, 1, 0 }

-- sight: { at где камера, front куда смотрит, car где машина, move её скорость по осям (стоит: нули), focal }. Без него камера как будто сзади машины.
function lens.step(L, dt, sight, w, h)
    L.wide = w / h
    copy(before, L.front)
    local first = not L.known
    -- путь машины. Стоит: каким был, таким и остаётся
    if sight then
        copy(path, sight.move)
        if not unit(path) and first then path[1], path[2], path[3] = sight.front[1], sight.front[2], 0 end
        if unit(path) then
            closer(L.drift, path, first and 1 or min(1, dt * 9)) -- плавно; поехал ровно назад, и она проходит через ноль
            copy(seen, L.drift)
            if unit(seen) then copy(L.way, seen) end
        end
    end
    copy(seen, sight and sight.front or L.way)
    if unit(seen) and seen[1] * seen[1] + seen[2] * seen[2] > 1e-4 then
        local front, right, up = L.front, L.right, L.up
        copy(front, seen)
        local n = sqrt(front[1] * front[1] + front[2] * front[2])
        right[1], right[2], right[3] = front[2] / n, -front[1] / n, 0
        up[1], up[2], up[3] = right[2] * front[3], -right[1] * front[3], right[1] * front[2] - right[2] * front[1]
    end
    local focal = sight and sight.focal or USUAL
    L.focal = L.focal + (max(0.9, min(5, focal)) - L.focal) * (first and 1 or min(1, dt * 6))

    -- сама камера: облетела машину, и ближние снежинки сдвинулись
    local moved, cut = L.moved, first or dot(before, L.front) < 0.75
    if sight then
        for i = 1, 3 do
            local now = sight.at[i] - sight.car[i]
            moved[i] = L.known and L.from and now - L.from[i] or 0
        end
        L.from = L.from or { 0, 0, 0 }
        for i = 1, 3 do L.from[i] = sight.at[i] - sight.car[i] end
        if dot(moved, moved) > 16 then cut = true end -- камеру переставили, а не повернули
    else moved[1], moved[2], moved[3] = 0, 0, 0 end
    if cut then
        moved[1], moved[2], moved[3] = 0, 0, 0
        copy(L.lateRight, L.right) copy(L.lateUp, L.up) copy(L.lateFront, L.front)
    else
        local x, y = dot(before, L.right) * L.focal / 2 / L.wide, -dot(before, L.up) * L.focal / 2
        L.turnX, L.turnY = L.turnX + x, L.turnY + y
        L.swayX, L.swayY = L.swayX + x, L.swayY + y
        local t = min(1, dt / 0.03)
        closer(L.lateRight, L.right, t) closer(L.lateUp, L.up, t) closer(L.lateFront, L.front, t)
    end
    local calm = exp(-dt * 5)
    L.swayX, L.swayY = L.swayX * calm, L.swayY * calm
    L.known = true

    -- оси вокруг пути
    local way, across, over = L.way, L.across, L.over
    local n = sqrt(way[1] * way[1] + way[2] * way[2])
    if n > 1e-3 then across[1], across[2], across[3] = way[2] / n, -way[1] / n, 0 end
    over[1], over[2], over[3] = across[2] * way[3], -across[1] * way[3], across[1] * way[2] - across[2] * way[1]
    local z = dot(way, L.front)
    local clear = max(0, min(1, (abs(z) - 0.05) / 0.3))
    L.ahead, L.clear = z, clear * clear * (3 - 2 * clear)
    if abs(z) > 0.05 then
        L.x, L.y = 0.5 + dot(way, L.right) / z * L.focal / 2 / L.wide, 0.5 - dot(way, L.up) / z * L.focal / 2
    end
end

-- Мягкий предел: пока мало, отдаём как есть, дальше упирается в most.
function lens.soft(x, most) return x / (1 + abs(x) / most) end

-- Точка рядом с дорогой: s метров вперёд по ходу, r вбок и на какой угол вокруг пути. Ответ: место на экране (0..1) и сколько до неё вглубь.
function lens.near(L, s, r, c, d)
    local way, across, over = L.way, L.across, L.over
    c, d = c * r, d * r
    local x, y, z = way[1] * s + across[1] * c + over[1] * d, way[2] * s + across[2] * c + over[2] * d, way[3] * s + across[3] * c + over[3] * d
    local right, up, front = L.right, L.up, L.front
    return x * right[1] + y * right[2] + z * right[3], x * up[1] + y * up[2] + z * up[3], x * front[1] + y * front[2] + z * front[3]
end

local function put(n, at, v) n[at], n[at + 1], n[at + 2], n[at + 3] = v[1], v[2], v[3], 0 end

-- Девять чисел камеры и девять прошлой камеры в список чисел для шейдера FLY, начиная с места at.
function lens.fill(L, n, at)
    put(n, at, L.right) put(n, at + 4, L.up) put(n, at + 8, L.front)
    put(n, at + 12, L.lateRight) put(n, at + 16, L.lateUp) put(n, at + 20, L.lateFront)
end

return lens
