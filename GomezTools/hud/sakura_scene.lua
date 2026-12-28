-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Спидометр «Сакура»: приборка под крышей тории с ветками в цвету, внутри едет твоя машина, а навстречу летят лепестки.
-- Скорость, кнопки и показатели приходят из cosmo.lua, рисует всё cosmo_draw.lua, картинку машины делает carshot.lua,
-- цифры dials.lua. Места приборки в её единицах, 1800 x 780.
local G = ...
local ffi = require 'ffi'
local draw = G.load('hud/cosmo_draw', { file = 'sakura.bin', more = 'dials.bin', flakes = 6000,
    order = { 'frame', 'mask', 'back', 'mid', 'near', 'bank', 'ripple', 'fan', 'lamp', 'petals', 'boughs', 'powder', 'text', 'sedan' },
    round = { mid = 'across', near = 'across', bank = 'across', ripple = 'across', powder = 'all' } })
local shot = G.load('hud/carshot', draw)
local lens = G.load('hud/lens')
local springs = G.load('hud/springs')
local body = G.load('hud/carbody', draw)
local dials = G.load('hud/dials', draw, { ink = { 0.17, 0.03, 0.13 }, word = { 1, 0.88, 0.93 }, mark = { 1, 0.80, 0.88 }, off = { 0.95, 0.84, 0.90 },
    glow = { 1, 0.42, 0.66, 0.42 }, glowHot = { 1, 0.18, 0.16 }, low = { 1, 0.66, 0.80 }, amber = { 1, 0.72, 0.42 }, hot = { 1, 0.20, 0.22 },
    car = { 1, 0.72, 0.82 }, pump = { 1, 0.84, 0.70 }, door = { 0.62, 1, 0.82 }, lamp = { 0.72, 0.90, 1 }, engine = { 1, 0.78, 0.45 },
    rim = { 1, 0.82, 0.72, 0.45 }, bed = { 0.17, 0.04, 0.13 }, plate = { 0.24, 0.07, 0.18, 0.78 }, hp = { 1, 0.55, 0.72 }, fuel = { 1, 0.78, 0.56 } })
local floor, max, min, abs, exp, pow, log, sqrt = math.floor, math.max, math.min, math.abs, math.exp, math.pow, math.log, math.sqrt
local sin, cos, atan2, PI = math.sin, math.cos, math.atan2, math.pi

local scene = { draw = draw, shot = shot }

-- Сила лепестков и ветра: сколько лепестков (они вокруг камеры со всех сторон, на экране примерно каждый четвёртый), ветвей у краёв, облаков пыльцы, сила дымки, струй ветра, бокового ветра
local POWER = {
    light  = { petals = 750,  boughs = 0,  clouds = 5,  sheet = 0.35, wisp = 0.25, side = 0.9 },
    mid    = { petals = 2500, boughs = 10, clouds = 9,  sheet = 0.70, wisp = 0.60, side = 1.6 },
    strong = { petals = 6000, boughs = 16, clouds = 14, sheet = 1,    wisp = 1,    side = 2.3 },
}

-- k скорость в долях предела этой машины, wind сила ветра, heat близко к пределу, red тормоз, flash вспышка и burst сколько
-- секунд назад она была, bend поворот, left и right поворотники, cap сколько лепестков на крыше, fan насколько раскрыты веера,
-- way путь для пейзажа, road путь навстречу в метрах, lens камера игры, springs подвеска, wheel сколько накрутили колёса, show насколько появилась машина, top её предел,
-- swing фонарики: { угол, скорость } слева и справа.
-- spin, turn, fall, wave, breeze: своё время у того, что на ходу идёт иначе, без него фаза прыгала бы от каждого км/ч
local S
function scene.reset()
    local old = S or {}
    S = { t = old.t or 0, v = 0, k = 0, acc = 0, wind = 0, heat = 0, red = 0, flash = 0, burst = 9, bend = 0, left = 0, right = 0, blink = 0,
        cap = 1, fan = 0, show = 0, top = old.top or 650, way = old.way or 0, road = old.road or 0, wheel = 0, lean = 0, gust = 0.5,
        swing = { { 0, 0 }, { 0, 0 } }, spin = old.spin or 0, turn = old.turn or 0, fall = old.fall or 0, wave = old.wave or 0, breeze = old.breeze or 0,
        fly = old.fly or { 0, 0, 0 }, speed = { 0, 0, 0 }, lens = old.lens or lens.new(), springs = springs.new() }
    scene.S = S
end

local function clamp(x, a, b) return x < a and a or x > b and b or x end
local function part(x) return x < 0 and 0 or x > 1 and 1 or x end
local function smooth(a, b, x)
    x = part((x - a) / (b - a))
    return x * x * (3 - 2 * x)
end
local function mix(a, b, t) return a + (b - a) * t end
local function fract(x) return x - floor(x) end
local function chance(i, seed) return fract(sin(i * seed) * 43758.5) end -- у каждой вещи своё, но всегда одно и то же

local CELL = { 0, 0, 0, 0 }
local function piece(x, y, w, h) CELL[1], CELL[2], CELL[3], CELL[4] = x, y, w, h return CELL end
local function petalCell(frame) return piece(frame % 8 / 8, floor(frame / 8) % 4 / 4, 1 / 8, 1 / 4) end -- 4 лепестка по 8 кадров

----------------------------------------------------------------------- время

-- car: { speed, top предел этой машины, known знаем ли его, left, right, view снимок машины, spare какую запасную картинку
-- показать без него, sight камера игры, back едет ли назад }, keys: { gas, brake, steer }, w и h экран
function scene.step(dt, car, keys, fx, look, w, h)
    dt = min(dt, 0.05)
    if dt <= 0 then return end
    local function toward(speed) return min(1, dt * speed) end
    local before, was, target = S.v, S.k, max(0, car.speed)
    local power = POWER[look and look.power] or POWER.mid
    S.t, S.burst = S.t + dt, S.burst + dt
    S.v = S.v + (target - S.v) * (1 - exp(-dt * 14))
    if abs(target - S.v) < 0.3 then S.v = target end
    local top = max(30, car.top or 650)
    S.top = S.v < 5 and top or S.top + (top - S.top) * toward(1.5)
    S.k = part(S.v / S.top)
    local k = S.k
    S.show = (car.view or car.spare) and min(1, S.show + dt * 1.6) or 0
    S.acc = S.acc + (clamp((S.v - before) / dt / 75, -2, 1) - S.acc) * toward(5)
    local gas, brake = keys.gas, keys.brake and S.acc < 0.03 -- задний ход это не торможение
    local both = car.left and car.right
    local turn = both and 0 or car.right and 1 or car.left and -1 or 0
    local wind = 0.34 * smooth(0, 0.12, k) + 0.30 * smooth(0.10, 0.5, k) + 0.36 * smooth(0.45, 0.92, k)
    S.wind = S.wind + (max(wind, gas and 0.08 or 0) - S.wind) * toward(3)
    S.heat = S.heat + ((car.known and smooth(0.80, 0.985, k) or 0) - S.heat) * toward(5)
    S.flash = S.flash * exp(-dt * 1.6)
    if car.known and k > 0.9 and was <= 0.9 and S.burst > 4 then S.flash, S.burst = 1, 0 end
    S.red = S.red + ((brake and S.v > 2 and 1 or 0) - S.red) * toward(7)
    S.bend = S.bend + (keys.steer * part(S.v / 90) - S.bend) * toward(1.5)
    local pass = S.v < 1 and 0 or 0.06 + 0.94 * k
    if car.back then pass = -pass end
    S.way = S.way + dt * pass
    S.spin, S.turn, S.fall = S.spin + dt * (1 + 1.6 * k), S.turn + dt * (1 + k), S.fall + dt * (1 - 0.8 * k)
    S.wave, S.breeze = S.wave + dt * (2.5 + 8 * k), S.breeze + dt * (1.7 + 3 * k)
    S.cap = S.cap + ((S.v > 8 and -0.35 or 1.02) - S.cap) * toward(S.v > 8 and 0.5 + 1.6 * k or 0.35)
    S.fan = S.fan + (0.04 + 0.70 * smooth(0.03, 0.70, k) + 0.24 * S.heat + (gas and 0.05 or 0) - S.fan) * toward(2.6)
    S.lean = S.lean + (clamp(S.acc, -1.6, 1.2) - S.lean) * toward(7)
    S.blink = (turn ~= 0 or both) and S.blink + dt * 1.35 or 0
    local lamp = (turn ~= 0 or both) and 0.5 - 0.5 * cos(S.blink * PI * 2) or 0
    S.left = S.left + (((turn < 0 or both) and lamp or 0) - S.left) * toward(16)
    S.right = S.right + (((turn > 0 or both) and lamp or 0) - S.right) * toward(16)
    S.gust = 0.5 + 0.5 * sin(S.t * 0.9) * sin(S.t * 0.37 + 1.3) + 0.35 * sin(S.t * 2.3)
    -- фонарики висят на верёвочке: разгон, тормоз, поворот и ветер их качают
    for i, one in ipairs(S.swing) do
        local push = -S.bend * 1.6 - clamp(S.acc, -1.5, 1) * 0.55 + (0.10 + 0.30 * k) * sin(S.breeze + (i - 1) * 1.7) * (0.6 + 0.4 * S.gust)
        one[2] = one[2] + (push * 9 - one[1] * 26 - one[2] * 2.6) * dt
        one[1] = clamp(one[1] + one[2] * dt, -0.9, 0.9)
    end
    -- стоя лепестки падают и кружат, на ходу несутся навстречу
    local V, L, side = 4 * smooth(0, 15, S.v) + 41 * pow(k, 0.85), S.lens, (0.35 + 0.55 * S.gust) * power.side
    lens.step(L, dt, car.sight, w or 16, h or 9)
    local along = V * (1 + 0.10 * S.gust)
    S.speed[1], S.speed[2], S.speed[3] = 0.8 * side - L.way[1] * along, 0.6 * side - L.way[2] * along, -1.1 - 0.32 * S.gust - L.way[3] * along
    for i = 1, 3 do S.fly[i] = S.fly[i] + S.speed[i] * dt - L.moved[i] end
    S.road = S.road + dt * V
    if S.burst - dt <= 0 then S.burstX, S.burstY = L.turnX, L.turnY end -- откуда считать, на сколько вихрь отстал от камеры
    springs.step(S.springs, dt, S, car, keys, gas, brake)
    S.wheel = S.wheel + dt * (pass * 34 + S.springs.spin * 16)
end

-------------------------------------------------------------- вокруг экрана

-- Где стоит приборка, в долях экрана: правый нижний угол. size: сколько процентов выбрали в меню.
function scene.place(w, h, size)
    local width = min(h * 0.6 * size, w * 0.6)
    return { x = 1 - (width * 0.540 + h * 0.004) / w, y = 1 - (width * 0.205 / h + 0.010), w = width / w }
end

-- Места, где лепестки уступают: мини-карта, чат, HUD. { слева, сверху, справа, снизу, сколько остаётся }
local MAP, CHAT, HUD = { 0.02, 0.74, 0.21, 0.96, 0.10 }, { 0, 0, 0.33, 0.27, 0.25 }, { 0.80, 0, 1, 0.20, 0.25 }

local swarm = ffi.new('float[64]')
-- откуда выносит ветви: над головой и по бокам, на саму дорогу никогда
local SIDES = { -1.12, -0.10, -2.02, -3.04, -1.44, -0.34, -1.70, -2.80, -0.62, -2.52 }

local function weather(w, h, power, bright, zones, at)
    local k, W, L = S.k, S.wind, S.lens
    local go, zoom = 0.7 + 0.5 * S.gust + 0.8 * S.flash, L.focal * h / 2
    draw.partX, draw.partY = 1 / w, 1 / h
    for i = 0, 5 do -- розовая дымка понизу: спокойная, почти не меняется, но на повороте уезжает вместе с миром
        local x = fract((i / 6 * 1.4 + S.t * 0.005 + chance(i + 1, 3.3) * 0.1 + L.turnX * 0.8) / 1.4) * 1.4 - 0.2
        local y, violet = 0.93 + 0.05 * sin(S.t * 0.21 + i * 2.1) + lens.soft(L.swayY * 0.5, 0.10), i % 3 == 1
        draw.bit(0, x * w, y * h, w * 0.62, h * 0.34, 0, piece(chance(i + 1, 7.7) + S.t * 0.004, 0.2, 0.55, 0.4), violet and 0.93 or 1, violet and 0.80 or 0.74, violet and 1 or 0.84,
            0.34 * power.sheet * (0.55 + 0.45 * W) * (0.9 + 0.1 * sin(S.t * 0.6 + i)) * smooth(-0.2, 0.05, x) * smooth(1.2, 0.95, x))
    end
    local far = 34
    for i = 0, power.clouds - 1 do -- лёгкая пыльца стоит вдоль дороги, мы едем сквозь неё
        local run = i / power.clouds + S.road / (2 * far) + S.t * 0.008
        local p, id = fract(run), floor(run) % 5000 * power.clouds + i
        local r0, r1 = chance(id, 127.1), chance(id, 269.5)
        local a = r0 * 6.283
        local x, y, z = lens.near(L, far * (1 - 2 * p), 3.6 + 3.6 * r1, cos(a) * 1.3, sin(a) * 0.9)
        if z > 1 then
            local size = h * (0.40 + 0.3 * r1) * pow(min(far / z, 15), 0.72)
            local X, Y = w / 2 + x / z * zoom, h / 2 - y / z * zoom
            if X > -size and X < w + size and Y > -size * 0.6 and Y < h + size * 0.6 then
                draw.bit(0, X, Y, size * 1.7, size, a * 0.3, piece(r0, r1, 0.62, 0.42), 1, 0.84, 0.90,
                    min(0.45, smooth(1, 6, z) * smooth(1, 0.55, abs(1 - 2 * p)) * power.sheet * (0.05 + 0.26 * W) * go))
            end
        end
    end
    far = 24
    for i = 0, floor(44 * power.wisp + 0.5) - 1 do -- струи ветра тянутся вдоль дороги: вперёд расходятся лучами, вбок летят полосами
        local run = i * 0.37 + S.road / (2 * far) * (0.9 + 0.7 * fract(i * 0.618)) + S.t * 0.02
        local p, id = fract(run), floor(run) % 5000 * 47 + i
        local r0, r1 = chance(id, 91.7), chance(id, 47.3)
        local a, s, long, pink = (r0 * 2 - 1) * PI, far * (1 - 2 * p), 2.5 + 9 * W, r1 > 0.6
        local ca, sa, r = cos(a), sin(a) * 0.72, 1.7 + 4 * r1
        local x1, y1, z1 = lens.near(L, s, r, ca, sa)
        local x2, y2, z2 = lens.near(L, s + long, r, ca, sa)
        if z1 > 0.8 or z2 > 0.8 then
            if z1 < 0.8 then local u = (0.8 - z1) / (z2 - z1) x1, y1, z1 = x1 + (x2 - x1) * u, y1 + (y2 - y1) * u, 0.8
            elseif z2 < 0.8 then local u = (0.8 - z2) / (z1 - z2) x2, y2, z2 = x2 + (x1 - x2) * u, y2 + (y1 - y2) * u, 0.8 end
            x1, y1, x2, y2 = w / 2 + x1 / z1 * zoom, h / 2 - y1 / z1 * zoom, w / 2 + x2 / z2 * zoom, h / 2 - y2 / z2 * zoom
            local dx, dy, z = x2 - x1, y2 - y1, 2 * z1 * z2 / (z1 + z2)
            local X, Y, wide = (x1 + x2) / 2, (y1 + y2) / 2, min(sqrt(dx * dx + dy * dy), w * 1.5)
            if X > -wide / 2 and X < w + wide / 2 and Y > -h * 0.2 and Y < h * 1.2 then
                draw.bit(1, X, Y, wide, min(h * 0.13, (0.18 + 0.26 * r1) / z * zoom), atan2(dy, dx), piece(r1, r0 * 7, 0.10, 0.42), 1, pink and 0.82 or 0.97, pink and 0.90 or 0.98,
                    smooth(1, 0.7, abs(1 - 2 * p)) * smooth(0.8, 2.6, z) * (0.6 + 0.4 * L.clear) * power.wisp * W * (0.62 + 0.5 * S.flash) * go)
            end
        end
    end
    far = 26
    for i = 0, power.boughs - 1 do -- цветущие ветви растут по бокам дороги и над ней, мы проезжаем под ними
        local run = i / power.boughs + S.road / (2 * far) * 0.8
        local p, id = fract(run), floor(run) % 5000 * power.boughs + i
        local r0, r1 = chance(id, 33.7), chance(id, 71.9)
        local a = SIDES[(i + floor(run) % 5000 * 3) % 10 + 1] + (r0 - 0.5) * 0.35
        local x, y, z = lens.near(L, far * (1 - 2 * p), 3.3 + 0.8 * r1, cos(a) * 1.25, -sin(a) * 0.95)
        if z > 1.2 then
            local X, Y, size = w / 2 + x / z * zoom, h / 2 - y / z * zoom, (1.5 + 0.9 * r1) / z * zoom
            -- ветвь растёт из-за края экрана: пока до него не дотянулась, её не видно, и посреди неба она не висит
            local alpha = smooth(18, 9, z) * smooth(1.2, 2, z) * smooth(0.62, 0.30, min(X, w - X, Y) / size) * 0.97
            if alpha > 0.01 and X > -size and X < w + size and Y > -size and Y < h + size then
                local mirror, which, close = X > w / 2, floor(r0 * 3), smooth(9, 2.5, z)
                local sway, soft = sin(S.t * 1.3 + i * 2) * 0.05 * (1 - k), clamp(log(512 / size) / log(2), 0, 5) + 1.1 * k + 2.2 * close -- чем ближе, тем мягче
                local lean = atan2(Y - h * 0.5, (X - w * 0.5) * 0.7)
                draw.bit(2, X, Y, size * (1 + 0.12 * k * close), size, lean - (mirror and 0.70 or 2.44) + sway + (r1 - 0.5) * 0.5,
                    mirror and piece((which + 1) / 3 - 0.002, 0, -0.329, 1) or piece(which / 3 + 0.002, 0, 0.329, 1), 1, 0.98, 0.99, alpha, 0, soft)
            end
        end
    end
    draw.flush('AIR')

    local n = swarm
    n[0], n[1], n[2], n[3] = w, h, S.t % 900, k
    -- путь большой, а шейдеру нужны доли: у каждого слоя свой размер комнаты, поэтому держим общий кратный им остаток
    n[4], n[5], n[6], n[7] = S.fly[1] % 63, S.fly[2] % 63, S.fly[3] % 63, S.red
    n[8], n[9], n[10], n[11] = S.speed[1], S.speed[2], S.speed[3], bright
    n[12], n[13], n[14], n[15] = L.x, L.y, L.clear, L.focal
    zones[4] = { at.x - at.w * 0.40, at.y - at.w * w / h * 0.15, at.x + at.w * 0.40, at.y + at.w * w / h * 0.15, 0.12 } -- на саму приборку почти не летят
    for i = 1, 4 do
        local z, to = zones[i], 12 + i * 4
        n[to], n[to + 1], n[to + 2], n[to + 3] = (z[1] + z[3]) / 2, 1 - (z[2] + z[4]) / 2, (z[3] - z[1]) / 2, (z[4] - z[2]) / 2
        n[31 + i] = z[5] or MAP[5]
    end
    lens.fill(L, n, 36)
    n[60], n[61] = S.spin % 900, S.turn % 900
    draw.swarm('PETAL', power.petals, n)
end

-- У предела из приборки вырывается вихрь лепестков и улетает за экран.
local function burst(w, h, at)
    local t = S.burst
    if t > 2.1 then return end
    draw.partX, draw.partY = 1 / w, 1 / h
    local cx, cy, width = at.x * w, at.y * h, at.w * w
    local late, lateY = (S.lens.turnX - (S.burstX or S.lens.turnX)) * w, (S.lens.turnY - (S.burstY or S.lens.turnY)) * h
    for i = 3, 72 do
        local r0, r1, r2 = chance(i, 91.7), chance(i, 47.3), chance(i, 13.7)
        local a, e = -PI * (0.02 + 0.96 * r0) - 0.25 - t * (0.5 + 0.9 * r1) * 0.35, 1 - exp(-t * (1.3 + 1.1 * r1))
        local R, size = width * 0.30 + e * h * (1 + 0.9 * r2), h * (0.018 + 0.05 * r2) * (0.5 + e)
        draw.bit(3, cx + cos(a) * R * 1.15 + late * e, cy + sin(a) * R * 0.92 + t * t * h * 0.05 + lateY * e, size, size, r0 * 6 + t * (r1 - 0.5) * 8,
            petalCell(i % 4 * 8 + floor(fract(t * (1 + r1) + r0) * 8)), 1, 1, 1, smooth(0, 0.12, t) * smooth(2.1, 1.2, t))
    end
    draw.flush('AIR')
end

--------------------------------------------------------------- машина за стеклом

local BY, SIZE = 511, 0.485 -- где земля и во сколько раз снимок меньше
local COUNT = 48            -- точек в контуре крыши

-- Лепестки, что лежат на крыше, пока стоишь.
local REST = {}
for i = 0, 33 do
    REST[i + 1] = { u = 0.05 + 0.90 * fract(i * 0.618 + 0.1), frame = floor(chance(i + 1, 91.3) * 32), angle = chance(i + 1, 17.7) * 6.28,
        size = 0.8 + 0.5 * chance(i + 1, 53.1), late = chance(i + 1, 29.9) }
end

local SMOKE = { fume = { 0.98, 0.88, 0.94, 1.1 }, smoke = { 1, 0.92, 0.95, 1.2 }, burn = { 0.22, 0.17, 0.21, 6 } } -- цвет клубов

local function drive(car)
    local k, HR, P = S.k, max(S.heat, S.red), S.springs
    local view, show = car.view or car.spare and draw.cars and draw.cars[car.spare], S.show
    draw.partX, draw.partY = 1 / 1800, 1 / 780
    local idle = car.engine ~= false and 0.35 or 0
    if view then body.set(P, view, 904, BY, SIZE, sin(S.t * 41) * 0.0016 * k, sin(S.t * 23) * 0.8 * k + sin(S.t * 88) * idle * (1 - k)) end
    local at, gx, gy = body.at, 904 + P.x, BY
    local pitch = P.pitch
    local function warm(r, g, b, r2, g2, b2) return mix(r, r2, HR), mix(g, g2, HR), mix(b, b2, HR) end
    local function light(x, y, w, h, r, g, b, a, dark) draw.bit(21, x, y, w, h, 0, nil, r, g, b, a * show, dark or 0) end

    if view then -- отражение в воде
        local flat = 0.46
        body.skin(23, 0.62, 0.50, 0.64, 0.55 * show, 0, 0, sin(S.t * 2.1) * 0.8, flat)
        body.wheels(0, 0, 0.60, 0.50, 0.62, 0.55 * show, flat)
    end
    -- рябь в два слоя
    draw.bit(27, 900, 535, 1500, 54, 0, piece((S.way * 2.2 + S.t * 0.012) % 1, 0, 1.6, 0.55), 1, 0.86, 0.88, 0.38 + 0.25 * S.wind)
    draw.bit(27, 900, 535, 1500, 54, 0, piece((S.way * 1.5 - S.t * 0.018 + 0.3) % 1, 0.4, 1.1, 0.42), 1, 0.80, 0.84, 0.26)

    -- лепестки летят мимо машины
    local function flying(from, till, size, speed)
        for i = from, till do
            local r0, r1, d = chance(i, 127.1), chance(i, 311.7), 0.5 + 0.8 * fract(i * 0.618)
            local x = 1640 - fract(r0 + S.way * speed * d + S.t * 0.014 * d) * 1480
            local y = 222 + fract(r1 + S.fall * (0.045 + 0.04 * r0) + S.way * 0.10 + 0.02 * sin(S.t * 1.4 + i)) * 330
            local side = y < 400 and (400 - y) * 0.45 or 0
            local a, z = smooth(0, 50, min(y - 218, 556 - y)) * smooth(0, 120, min(x - 250 - side, 1550 - side - x)), size * d
            draw.bit(26, x, y, z * (1 + 2.6 * k * S.wind), z * (1 - 0.25 * k), (1 - S.wind * k) * (r1 * 6.28 + sin(S.t * (0.4 + r0) + i) * 1.4),
                petalCell(i % 4 * 8 + floor(fract((S.spin * (1.2 + r0) + i) * 0.35) * 8)), 1, 1, 1, (0.75 + 0.25 * r1) * (1 - 0.35 * k) * a)
        end
    end
    flying(1, 22, 19, 1.1)

    if view then
        local hx, hy = at(view.head[1], view.head[2])
        local tx, ty = at(view.tail[1], view.tail[2])
        light(gx, gy + 3, 470 * (1 + P.up * 0.010) * cos(P.yaw), 30, 0.10, 0.03, 0.10, 0.75 * (1 + P.up * 0.018), 1) -- тень
        if car.lights then light(hx + 90, hy + 16, 240, 70, 1, 0.93, 0.86, 0.30) end
        local r, g, b = warm(1, 0.45, 0.62, 1, 0.16, 0.10)
        for i = 3, 1, -1 do -- рванула вперёд: за ней тянется след
            body.skin(24, r, g, b, max(0, S.lean) * k * 0.55 * (1 - i * 0.26) * show, 0, 2, -i * 26 * max(0, S.lean))
        end
        body.skin(24, r, g, b, (0.38 + 0.30 * S.wind + 0.5 * S.flash + 0.5 * HR) * show, 0, 3)
        body.skin(23, 1.03, 0.96, 1, show)
        body.wheels(S.wheel, k * 13, 1, 1, 1, show)
        if S.red > 0.05 and k > 0.08 then -- тормозные диски накаляются
            for i = 1, #view.wheels do
                local x, y = body.wheel(i)
                light(x, y, 44, 44, 1, 0.30, 0.08, S.red * smooth(0.08, 0.5, k) * 0.8)
            end
        end
        if car.lights then light(hx, hy, 46, 30, 1, 0.97, 0.92, 0.95) end
        light(tx, ty, 50 + 100 * S.red, 34 + 60 * S.red, 1, 0.12, 0.10, (car.lights and 0.55 or 0.20) + 0.60 * S.red)
        if car.back then light(tx + 6, ty + 12, 60, 40, 1, 0.98, 0.96, 0.8) end
        body.flame(show, k > 0.93 and S.heat * 0.6 or 0, S.t)
        for side = -1, 1, 2 do
            local lamp = side < 0 and S.left or S.right
            if lamp > 0.02 and (side > 0 or S.right < 0.02) then -- машина стоит боком, видно один борт: огни общие
                light(hx - 18, hy + 14, 64, 46, 1, 0.60, 0.12, lamp)
                light(tx + 4, ty + 16, 64, 46, 1, 0.60, 0.12, lamp)
            end
        end

        local function roof(u)
            local p = part(u) * (COUNT - 1)
            local i = min(COUNT - 2, floor(p))
            return mix(view.top[i + 1], view.top[i + 2], p - i)
        end
        for _, one in ipairs(REST) do -- лежат на крыше; поехал, и их сдувает по очереди
            local gone = part((one.u * 0.9 + one.late * 0.1 - S.cap) / 0.22)
            if gone < 1 and abs(roof(one.u + 0.03) - roof(one.u - 0.03)) < 46 then
                local px, py = at(view.x0 + one.u * (view.x1 - view.x0), roof(one.u) - 3)
                local size = (17 + 5 * gone) * one.size
                local frame = gone > 0 and floor(one.frame / 8) * 8 + (one.frame + floor(gone * 14)) % 8 or one.frame
                draw.bit(26, px - gone * gone * (150 + 90 * one.late), py - 2 - sin(gone * 2.6) * (26 + 34 * one.late), size, size, one.angle + gone * 5, petalCell(frame),
                    1, 1, 1, smooth(1, 0.7, gone) * show)
            end
        end
        -- воздух обтекает крышу: струйки идут по контуру машины
        if k > 0.015 then
            local ar, ag, ab = warm(1, 0.93, 0.96, 1, 0.86, 0.76)
            for i = 0, 29 do
                local r0, r1 = chance(i, 91.7), chance(i, 47.3)
                local p = fract(r0 + S.way * (1.9 + 0.8 * r1))
                local u = 1.16 - p * 1.55
                local above = (7 + 62 * r1 * r1) * (1 + 0.5 * max(0, -u))
                local line = u > 1 and mix(roof(1) - (u - 1) * 120, roof(0.9), 0.55) or u < 0 and roof(0) - u * 40 or roof(u)
                local px, py = at(view.x0 + u * (view.x1 - view.x0), line - above * 2)
                local slope = u > 0 and u < 1 and atan2((roof(u + 0.05) - roof(u - 0.05)) / 0.1 * part(1 - above / 70), view.x1 - view.x0) or 0
                draw.bit(21, px, py, (30 + 150 * k) * (0.6 + 0.7 * r0), 5 + 3 * r0, slope + pitch, nil, ar, ag, ab,
                    smooth(0, 0.16, p) * smooth(1, 0.68, p) * (0.26 + 0.60 * S.wind) * smooth(0.015, 0.12, k) * show, 0.3)
            end
        end
        if show < 1 then -- снимок готов: машина выезжает из вихря лепестков
            for i = 0, 27 do
                local r0, r1 = chance(i + 5, 71.3), chance(i + 5, 37.7)
                draw.bit(26, gx + (r0 - 0.5) * 430 - show * 60 * r1, gy - 8 - 110 * r1 - show * 26, 26 + 12 * r0, 26 + 12 * r0, r0 * 6 + show * 4,
                    petalCell(i % 4 * 8 + floor(fract(show * 1.5 + r1) * 8)), 1, 1, 1, sin(show * PI))
            end
        end
        -- брызги и лепестки из-под колёс
        local wheel = view.wheels[1]
        if wheel and (k > 0.01 or S.wind > 0.03) then
            local from = body.wheel(1)
            for i = 0, 7 do
                local run = i / 8 + S.way * 2.1 + (S.v < 30 and S.t * 0.8 or 0)
                local p, r1 = fract(run), chance(floor(run) % 5000 * 8 + i, 71.3)
                draw.bit(22, from - 20 - p * 220 * (0.35 + 0.65 * k), gy - 4 - p * (10 + 30 * r1), 70 + 130 * p, 26 + 52 * p, 0, piece(r1, fract(r1 * 7), 0.40, 0.30),
                    1, 0.86, 0.90, sin(p * PI) * (0.14 + 0.38 * S.wind) * smooth(0, 0.06, S.wind))
            end
            for i = 0, 8 do
                local run = i / 9 + S.way * (1.5 + chance(i, 13.1))
                local p, id = fract(run), floor(run) % 5000 * 9 + i
                local r0, r1 = chance(id, 71.3), chance(id, 37.7)
                draw.bit(26, from - 10 - p * (120 + 170 * r0) * (0.4 + 0.6 * k), gy - 3 - sin(p * 2.7) * (18 + 52 * r1), 11 + 9 * r0, 11 + 9 * r0, p * 7 + r0 * 6,
                    petalCell(i % 4 * 8 + floor(fract(p * 2.2 + r1) * 8)), 1, 1, 1, smooth(0, 0.1, p) * smooth(1, 0.75, p) * smooth(0.02, 0.1, k))
            end
        end
    end
    if view then body.bits(show, SMOKE) end
    draw.bit(28, 900, 552, 1800, 120, 0, piece(S.way % 1, 0, 1, 1), 0.90, 0.84, 0.90, 1) -- кусты у самой воды
    flying(23, 32, 40, 1.9)
    local r, g, b = warm(1, 0.70, 0.80, 1, 0.40, 0.36)
    draw.bit(21, 900, 540, 1300, 40, 0, nil, r, g, b, 0.20)
end

--------------------------------------------------------------------- приборка

local BLADES = 9
local function blade(side, i) -- лист веера: угол, место, кусок картинки
    local u = i / (BLADES - 1)
    local a = (-27 + u * (5 + 58 * smooth(0, 1, S.fan * 1.12)) + sin(S.t * 21 + i * 0.8) * 0.35 * S.k) * PI / 180
    local long = 200 * 0.97
    return side * a, 900 + side * 738 + side * sin(a) * long, 606 - cos(a) * long, side > 0 and piece(0, 0, 1, 1) or piece(1, 0, -1, 1), u
end

local function behind(car) -- веера и фонарики: они за рамой
    local HR = max(S.heat, S.red)
    draw.bit(1, 900, 420, 2150, 1000, 0, nil, 0.16, 0.04, 0.12, 0.42, 1)
    for pass = 1, 2 do
        for side = -1, 1, 2 do
            local turn = side < 0 and S.left or S.right
            for i = 0, BLADES - 1 do
                local a, x, y, cell, u = blade(side, i)
                if pass == 1 then draw.bit(9, x, y, 132 * 0.97, 432 * 0.97, a, cell, 1, mix(1, 0.90, HR), mix(1, 0.88, HR), 1) else
                    local glow = 0.05 + 0.26 * S.k * (0.5 + 0.5 * sin(S.wave - u * 5)) + 0.30 * S.flash
                    if turn > 0.02 then draw.bit(10, x, y, 132 * 0.97, 432 * 0.97, a, cell, 1, 0.52, 0.16, max(glow, turn * 0.75))
                    else draw.bit(10, x, y, 132 * 0.97, 432 * 0.97, a, cell, 1, mix(0.52, 0.20, HR), mix(0.72, 0.16, HR), glow) end
                end
            end
        end
    end
    for i = 1, 2 do -- бумажные фонарики: поворотник, при фарах тлеют
        local side, a, lamp = i == 1 and -1 or 1, S.swing[i][1], i == 1 and S.left or S.right
        local X, Y, scale = 900 + side * 668, 58, 0.94
        local x, y = X - sin(a) * 190 * scale, Y + cos(a) * 190 * scale
        draw.bit(11, x, y, 220 * scale, 380 * scale, a, piece(0, 0, 0.5, 1), 1, 1, 1, 1)
        draw.bit(11, x, y, 220 * scale, 380 * scale, a, piece(0.5, 0, 0.5, 1), 1, 1, 1, min(1, (car.lights and 0.16 or 0) + lamp * 1.05))
        draw.bit(1, X - sin(a) * 150 * scale, Y + cos(a) * 150 * scale, 330, 330, 0, nil, 1, 0.66, 0.32, (car.lights and 0.10 or 0.02) + 0.75 * lamp, 0)
    end
end

local function shine() -- блики бегут по золоту, герб на крыше теплеет
    local HR, u = max(S.heat, S.red), fract(S.t * 0.11 + S.way * 0.15)
    local seen = smooth(0, 0.1, u) * smooth(1, 0.9, u)
    draw.bit(1, 250 + 1300 * u, 132, 160, 30, 0, nil, 1, 0.86, 0.70, 0.40 * seen)
    draw.bit(1, 1550 - 1300 * u, 641, 160, 26, 0, nil, 1, 0.86, 0.70, 0.34 * seen)
    draw.bit(1, 900, 100, 190, 190, 0, nil, 1, mix(0.60, 0.30, HR), mix(0.74, 0.22, HR), 0.10 + 0.30 * S.wind + 0.6 * S.flash + 0.3 * HR)
end

local function cluster(w, h, at, car)
    local width = at.w * w
    local unit = width / 1800
    draw.turned(at.x * w, at.y * h, 900, 390, S.bend * 0.012 + sin(S.t * 33) * S.heat * 0.0010, unit * (1 + S.acc * 0.010))
    draw.partX, draw.partY = 1 / 1800, 1 / 780
    behind(car)
    draw.flush('SPRITE')
    draw.sheet(0, 0, 1800, 780)
    draw.flush('WINDOW')
    drive(car)
    draw.flush('SPRITE')
    draw.sheet(-120, -160, 2120, 960)
    draw.flush('BODY')
    shine()
    draw.flush('SPRITE')
    dials.paint(car, S, unit)
    draw.flush('TEXT')
    draw.plain()
end

-- look: { size, power, seen, clear, map }. seen: насколько видно всё, clear: насколько видно лепестки вокруг.
function scene.paint(w, h, car, look)
    local at, power = scene.place(w, h, look.size), POWER[look.power] or POWER.mid
    if car.view ~= shot.now then car.view = nil end -- прошлый снимок уже отдан видеокарте, рисовать его нельзя
    local zones, free = { look.map or MAP, CHAT, HUD }, look.seen * look.clear
    draw.use('sedan', car.view and car.view.texture or car.spare or 'sedan')
    draw.const(0, w, h, S.t % 900, S.way % 200)
    draw.const(1, S.k, S.wind, max(S.heat, S.red), S.flash)
    draw.const(2, S.red, S.bend, S.left, S.right)
    for i = 1, 4 do
        local z = zones[i]
        if z then draw.const(4 + i, (z[1] + z[3]) / 2, 1 - (z[2] + z[4]) / 2, (z[3] - z[1]) / 2, (z[4] - z[2]) / 2) else draw.const(4 + i, -9, -9, 0, 0) end
    end
    draw.const(9, zones[1][5] or MAP[5], CHAT[5], HUD[5], 1)
    draw.const(10, 1, free, 0, 0)
    if free > 0.01 then weather(w, h, power, free, zones, at) end
    draw.const(10, 1, look.seen, 0, 0)
    cluster(w, h, at, car)
    if free > 0.01 then
        draw.const(10, 1, free, 0, 0)
        burst(w, h, at)
    end
end

scene.reset()
return scene
