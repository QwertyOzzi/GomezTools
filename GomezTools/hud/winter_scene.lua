-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Спидометр «Зима»: ледяная приборка, внутри едет твоя машина, а навстречу летит снег. Что происходит и что где нарисовано.
-- Скорость, кнопки и показатели приходят из cosmo.lua, рисует всё cosmo_draw.lua, картинку машины делает carshot.lua.
-- Места приборки в её единицах, 1800 x 780.
local G = ...
local U = G.util
local ffi = require 'ffi'
local draw = G.load('hud/cosmo_draw', { file = 'winter.bin', flakes = 3000,
    order = { 'dash', 'mask', 'far', 'mid', 'near', 'bank', 'fins', 'finlight', 'powder', 'rime', 'text', 'sedan', 'flakes' },
    round = { mid = 'across', near = 'across', bank = 'across', powder = 'all' } })
local shot = G.load('hud/carshot', draw)
local floor, max, min, abs, exp, pow = math.floor, math.max, math.min, math.abs, math.exp, math.pow
local sin, cos, atan2, PI = math.sin, math.cos, math.atan2, math.pi

local scene = { draw = draw, shot = shot }

-- Сила снега и ветра: снежинок, облаков, их сила, струй ветра, сколько инея
local POWER = {
    light  = { flakes = 420,  clouds = 4,  sheet = 0.22, wisp = 0.25, frost = 0,    side = 0.6, bright = 0.85 },
    mid    = { flakes = 1300, clouds = 7,  sheet = 0.55, wisp = 0.6,  frost = 0.55, side = 1.1, bright = 1 },
    strong = { flakes = 3000, clouds = 11, sheet = 1,    wisp = 1,    frost = 1,    side = 1.6, bright = 1 },
}

-- k скорость в долях предела этой машины, wind сила ветра, heat близко к пределу, red тормоз, flash вспышка, bend поворот,
-- left и right лампы поворотников, cap сколько снега на крыше, fin насколько раскрыты плавники, way путь для пейзажа,
-- far путь навстречу, wheel сколько накрутили колёса, show насколько появилась машина, top предел машины
local S
function scene.reset()
    S = { t = S and S.t or 0, v = 0, k = 0, acc = 0, wind = 0, heat = 0, red = 0, flash = 0, bend = 0, left = 0, right = 0, blink = 0,
        cap = 1, fin = 0, show = 0, top = S and S.top or 650, way = S and S.way or 0, far = S and S.far or 0, wheel = 0, lean = 0, gust = 0.5, fly = S and S.fly or { 0, 0, 0 }, speed = { 0, 0, 0 } }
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

----------------------------------------------------------------------- время

-- car: { speed, top предел этой машины, known знаем ли его, left, right, view снимок машины, spare какую запасную картинку
-- показать без него }, keys: { gas, brake, steer }
function scene.step(dt, car, keys, fx, look)
    dt = min(dt, 0.05)
    if dt <= 0 then return end
    local function toward(speed) return min(1, dt * speed) end
    local before, was, target = S.v, S.k, max(0, car.speed)
    local power = POWER[look and look.power] or POWER.mid
    S.t = S.t + dt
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
    if car.known and k > 0.9 and was <= 0.9 then S.flash = 1 end
    S.red = S.red + ((brake and S.v > 2 and 1 or 0) - S.red) * toward(7)
    S.bend = S.bend + (keys.steer * part(S.v / 90) - S.bend) * toward(1.5)
    local pass = S.v < 1 and 0 or 0.06 + 0.94 * k
    S.way, S.wheel = S.way + dt * pass, S.wheel + dt * pass * 34
    S.cap = S.cap + ((S.v > 8 and -0.05 or 1.02) - S.cap) * toward(S.v > 8 and 0.5 + 1.6 * k or 0.35)
    S.fin = S.fin + ((0.10 + 0.62 * smooth(0.05, 0.75, k) + 0.28 * S.heat + (gas and 0.06 or 0)) * (S.v < 1 and 0.3 or 1) - S.fin) * toward(3.2)
    S.lean = S.lean + (clamp(S.acc, -1.6, 1.2) - S.lean) * toward(7)
    S.blink = (turn ~= 0 or both) and S.blink + dt * 1.35 or 0
    local lamp = (turn ~= 0 or both) and 0.5 - 0.5 * cos(S.blink * PI * 2) or 0
    S.left = S.left + (((turn < 0 or both) and lamp or 0) - S.left) * toward(16)
    S.right = S.right + (((turn > 0 or both) and lamp or 0) - S.right) * toward(16)
    -- стоя снег падает и кружит, на ходу несётся навстречу; порывы идут волнами
    S.gust = 0.5 + 0.5 * sin(S.t * 0.9) * sin(S.t * 0.37 + 1.3) + 0.35 * sin(S.t * 2.3)
    local V = S.v < 1 and 0 or 2.5 + 27 * pow(k, 0.85)
    S.speed[1], S.speed[2], S.speed[3] = (0.5 + 0.6 * S.gust) * power.side + S.bend * V * 0.35, -1.15 - 0.25 * S.gust, -V * (1 + 0.10 * S.gust) - 0.35
    for i = 1, 3 do S.fly[i] = S.fly[i] + S.speed[i] * dt end
    S.far = S.far + dt * V / 27
end

------------------------------------------------------------------ снег навстречу

-- Где стоит приборка, в долях экрана: правый нижний угол. size: сколько процентов выбрали в меню.
function scene.place(w, h, size)
    local width = min(h * 0.6 * size, w * 0.6)
    return { x = 1 - (width * 0.47 + h * 0.012) / w, y = 1 - (width * 0.205 / h + 0.012), w = width / w }
end

-- Места, где снег уступает: мини-карта, чат, HUD. { слева, сверху, справа, снизу, сколько остаётся }
local MAP, CHAT, HUD = { 0.02, 0.74, 0.21, 0.96, 0.10 }, { 0, 0, 0.33, 0.27, 0.30 }, { 0.87, 0, 1, 0.16, 0.25 }

local AIR = { 0, 0, 0, 0 }
local function piece(x, y, w, h) AIR[1], AIR[2], AIR[3], AIR[4] = x, y, w, h return AIR end
local swarm = ffi.new('float[36]')

local function weather(w, h, power, seen, zones)
    local k, W = S.k, S.wind
    local vx, vy, go = w * (0.5 - S.bend * 0.05), h * 0.44, 0.7 + 0.5 * S.gust + 0.8 * S.flash
    draw.partX, draw.partY = 1 / w, 1 / h
    for i = 0, power.clouds - 1 do -- облака снежной пыли
        local run = i / power.clouds + S.far * 0.55 + S.t * 0.012
        local p, id = fract(run), floor(run) % 5000 * power.clouds + i
        local r0, r1 = chance(id, 127.1), chance(id, 269.5)
        local a, z = r0 * 6.283, 1 / (1.04 - p)
        local R, size = (0.10 + 0.10 * r1) * z * h * 0.55, h * (0.42 + 0.3 * r1) * pow(z, 0.72)
        local alpha = min(0.75, sin(p * PI) * power.sheet * (0.10 + 0.42 * W) * go) * (a > 3.4 and a < 6 and 0.75 or 1)
        draw.bit(0, vx + cos(a) * R * 1.5, vy + sin(a) * R * 0.9 + h * 0.10 * p, size * 1.7, size, a * 0.3, piece(r0, r1, 0.62, 0.42), 0.84, 0.92, 1, alpha)
    end
    local count = floor(26 * power.wisp + 0.5)
    for i = 0, count - 1 do -- струи ветра от точки схода к краям
        local run = i * 0.37 + S.far * 1.25 * (0.9 + 0.7 * fract(i * 0.618)) + S.t * 0.02
        local p, id = fract(run), floor(run) % 5000 * 31 + i
        local r0, r1 = chance(id, 91.7), chance(id, 47.3)
        local a, e = (r0 * 2 - 1) * PI, p * p
        local R, long = (0.16 + 1.05 * e) * w * 0.62, (0.10 + 0.62 * e) * w * 0.55 * (0.4 + W)
        draw.bit(1, vx + cos(a) * R, vy + sin(a) * R * 0.72, long, h * (0.018 + 0.085 * e) * (0.6 + 0.8 * r1), atan2(sin(a) * 0.72, cos(a)),
            piece(r1, r0 * 7, 0.10, 0.42), 0.90, 0.96, 1, smooth(0, 0.25, p) * smooth(1, 0.8, p) * power.wisp * W * (0.40 + 0.5 * S.flash) * go)
    end
    draw.flush('AIR')

    local n = swarm
    n[0], n[1], n[2], n[3] = w, h, S.t % 900, k
    -- путь большой, а шейдеру нужны доли: у каждого слоя свой размер комнаты, поэтому держим общий кратный им остаток
    n[4], n[5], n[6], n[7] = S.fly[1] % 15180, S.fly[2] % 8075, S.fly[3] % 234, S.red
    n[8], n[9], n[10], n[11] = S.speed[1], S.speed[2], S.speed[3], power.bright * seen
    n[12], n[13], n[14], n[15] = 0.5 - S.bend * 0.05, 0.44, 0, 0
    for i = 1, 4 do
        local z = zones[i]
        local at = 12 + i * 4
        if z then n[at], n[at + 1], n[at + 2], n[at + 3] = (z[1] + z[3]) / 2, 1 - (z[2] + z[4]) / 2, (z[3] - z[1]) / 2, (z[4] - z[2]) / 2
        else n[at], n[at + 1], n[at + 2], n[at + 3] = -9, -9, 0, 0 end
        n[31 + i] = z and (z[5] or MAP[5]) or 1
    end
    draw.swarm('SNOW', power.flakes, n)

    if power.frost > 0 then
        draw.const(3, power.frost * (0.34 + 0.32 * W) + 0.02 * sin(S.t * 0.6), 0.55 + 0.45 * power.frost, 0, 0)
        draw.sheet(0, 0, w, h, true)
        draw.flush('FROST')
    end
end

--------------------------------------------------------------------- приборка

local SIZES = { big = 186, mid = 78, small = 40 } -- какого размера буквы в атласе

-- pass(cell, x, scale) зовётся на каждую букву
local function letters(text, set, x, size, align, pass)
    local width = 0
    for char in text:gmatch('.') do width = width + (char == ' ' and 0.22 * size or draw.glyphs[set][char][9] * size / SIZES[set]) end
    if align == 'center' then x = x - width / 2 end
    for char in text:gmatch('.') do
        if char == ' ' then x = x + 0.22 * size else
            local cell = draw.glyphs[set][char]
            pass(cell, x, size / SIZES[set])
            x = x + cell[9] * size / SIZES[set]
        end
    end
    return width
end

local function write(text, set, x, y, size, align, r, g, b)
    letters(text, set, x, size, align, function(cell, at, scale) draw.glyph(cell, at, y, scale, 0.01, 0.04, 0.09, 0.95, 0.01, 0.04, 0.09, 0.95, 0, 1, 1.5) end)
    return letters(text, set, x, size, align, function(cell, at, scale) draw.glyph(cell, at, y, scale, r, g, b, 1, r, g, b, 1, 0, 1) end)
end

local function icon(name, x, y, r, g, b, a)
    local cell = draw.glyphs.icon[name]
    draw.glyph(cell, x, y, 1, 0.01, 0.04, 0.09, 0.9 * a, 0.01, 0.04, 0.09, 0.9 * a, 0, 1, 1.4)
    draw.glyph(cell, x, y, 1, r, g, b, a, r, g, b, a, 0, 1)
end

local function bar(x, y, w, value, unit, c)
    draw.bar(x - 1, y - 1, w + 2, 13, 6.5, unit, 0.72, 0.88, 0.97, 0.38, 0.72, 0.88, 0.97, 0.38)
    draw.bar(x, y, w, 11, 5.5, unit, 0.02, 0.06, 0.11, 0.95, 0.02, 0.06, 0.11, 0.95)
    draw.bar(x + 1.5, y + 1.5, max(9, (w - 3) * value), 8, 4, unit, c[1] * 0.7, c[2] * 0.7, c[3] * 0.7, 1, c[1], c[2], c[3], 1)
end

local GREEN, BLUE, BAD = { 0.50, 0.95, 0.85 }, { 0.62, 0.88, 1 }, { 1, 0.48, 0.47 }

local function digits(car, unit)
    local X, Y, speed = 476, 480, ('%d'):format(floor(S.v + 0.5))
    local h = max(S.heat, S.red)
    local gr, gg, gb, ga = mix(0.20, 1, part(h * 2)), mix(0.62, 0.14, h), mix(1, 0.10, part(h * 1.5)), 0.55 + 0.35 * S.wind
    letters(speed, 'big', X, 186, 'center', function(cell, at, scale) draw.glyph(cell, at, Y, scale, 0.01, 0.05, 0.11, 0.95, 0.01, 0.05, 0.11, 0.95, 0, 1, 1.3) end)
    letters(speed, 'big', X, 186, 'center', function(cell, at, scale) draw.glyph(cell, at, Y, scale, gr, gg, gb, ga, gr, gg, gb, ga, 0, 1, 1, true) end)
    -- низ цифр теплеет: лёд, янтарь, красный
    local a, b = part(h * 2), part(h * 2 - 1)
    local r2, g2, b2 = mix(0.52, 1, a), mix(mix(0.82, 0.70, a), 0.16, b), mix(mix(0.98, 0.34, a), 0.12, b)
    letters(speed, 'big', X, 186, 'center', function(cell, at, scale) draw.glyph(cell, at, Y, scale, 1, mix(1, 0.86, h), mix(1, 0.80, h), 1, r2, g2, b2, 1, 385, Y) end)
    write('KM/H', 'small', X, 530, 38, 'center', 0.84, 0.93, 0.98)
    if car.mileage then write(('%d KM'):format(floor(car.mileage + 0.5)), 'small', 900, 547, 34, 'center', 1, 1, 1) end

    -- те же пороги, что в hud.js
    local pulse = 0.55 + 0.45 * sin(S.t * 6)
    local hp, most, fuel, tank = car.hp or 0, max(car.maxHp or 1, 1), car.fuel or 0, max(car.maxFuel or 1, 1)
    local badHp, badFuel = hp <= (most >= 4000 and 3000 or 500), car.fuel ~= nil and fuel <= 15
    local width = write(('%d'):format(floor(hp + 0.5)), 'mid', 1192, 402, 78, 'left', 1, 1, 1)
    write('HP', 'small', 1204 + width, 402, 40, 'left', 0.74, 0.86, 0.94)
    if badHp then icon('car', 1156, 375, 1, 0.47, 0.45, pulse) else icon('car', 1156, 375, 0.62, 1, 0.90, 1) end
    bar(1130, 420, 316, part(hp / most), unit, badHp and BAD or GREEN)
    if car.fuel then -- без моста страница о бензине не знает, и «0 L» было бы неправдой
        width = write(('%d'):format(floor(fuel + 0.5)), 'mid', 1192, 508, 78, 'left', 1, 1, 1)
        write('L', 'small', 1204 + width, 508, 40, 'left', 0.74, 0.86, 0.94)
        if badFuel then icon('pump', 1152, 481, 1, 0.47, 0.45, pulse) else icon('pump', 1152, 481, 0.75, 0.90, 1, 1) end
        bar(1130, 526, 352, part(fuel / tank), unit, badFuel and BAD or BLUE)
    end
    if car.doors then icon('door', 820, 270, 0.45, 1, 0.80, 1) else icon('door', 820, 270, 0.75, 0.84, 0.92, 0.34) end
    if car.lights then icon('lamp', 900, 270, 0.60, 0.88, 1, 1) else icon('lamp', 900, 270, 0.75, 0.84, 0.92, 0.34) end
    if car.engine then icon('engine', 980, 270, 1, 0.75, 0.42, 1) else icon('engine', 980, 270, 0.75, 0.84, 0.92, 0.34) end
end

--------------------------------------------------------------- машина за стеклом

local BY, SIZE = 511, 0.485 -- где земля и во сколько раз снимок меньше
local COUNT = 48 -- точек в контуре крыши

-- Снег на крыше: толщина у каждой точки контура. Лежит там, где не круто.
local function snowed(view)
    if view.snow then return view.snow end
    local list, step = {}, (view.x1 - view.x0) / (COUNT - 1)
    for i = 1, COUNT do
        local a, b = view.top[max(1, i - 1)], view.top[min(COUNT, i + 1)]
        list[i] = part(1.15 - abs(b - a) / step / 2 * 1.35)
    end
    local out = {}
    for i = 1, COUNT do
        local flat = (list[max(1, i - 1)] + list[i] * 2 + list[min(COUNT, i + 1)]) / 4
        local u = (i - 1) * step
        flat = flat * part(min(u, view.x1 - view.x0 - u) / 26) ^ 0.5
        out[i] = { flat * (0.74 + 0.20 * sin(u * 0.019 + 1) + 0.08 * sin(u * 0.047 + 2.2)) * 21, flat * (5 + 1.6 * sin(u * 0.06)) }
    end
    view.snow = out
    return out
end

local function drive(car)
    local k, HR = S.k, max(S.heat, S.red)
    local view, show = car.view or car.spare and draw.cars and draw.cars[car.spare], S.show
    draw.partX, draw.partY = 1 / 1800, 1 / 780
    local gx, gy = 904 + S.lean * 7, BY
    local pitch, bob = -S.lean * 0.016 + sin(S.t * 41) * 0.0012 * k, sin(S.t * 23) * 0.8 * k + sin(S.t * 1.7) * 0.4
    local c, s = cos(pitch), sin(pitch)
    local function at(x, y) -- из мест снимка в места приборки
        x, y = (x - 450) * SIZE, (y - view.ground) * SIZE
        return gx + x * c - y * s, gy + x * s + y * c + bob
    end
    local function warm(r, g, b, r2, g2, b2) return mix(r, r2, HR), mix(g, g2, HR), mix(b, b2, HR) end
    local function light(x, y, w, h, r, g, b, a, dark) draw.bit(21, x, y, w, h, 0, nil, r, g, b, a * show, dark or 0) end

    -- метель за стеклом
    local function blizzard(from, till, size, speed)
        for i = from, till do
            local r0, r1, d = chance(i, 127.1), chance(i, 311.7), 0.5 + 0.8 * fract(i * 0.618)
            local x = 1640 - fract(r0 + S.way * speed * d + S.t * 0.012 * d) * 1480
            local y = 222 + fract(r1 + S.t * (0.05 + 0.05 * r0) * (1 - 0.8 * k) + S.way * 0.12) * 330
            local side = y < 400 and (400 - y) * 0.45 or 0
            local a = smooth(0, 50, min(y - 218, 556 - y)) * smooth(0, 120, min(x - 250 - side, 1550 - side - x))
            draw.bit(21, x, y, 4 + 150 * k * d * S.wind + size * 2 * d, size * 1.9 * d * (1 - 0.35 * k), 0, nil, 0.90, 0.97, 1, (0.5 + 0.4 * r1) * a, 0.6)
        end
    end
    blizzard(0, 33, 4, 1.1)

    if view then
        local hx, hy = at(view.head[1], view.head[2])
        local tx, ty = at(view.tail[1], view.tail[2])
        light(gx, gy + 3, 470, 34, 0.01, 0.03, 0.07, 0.85, 1) -- тень
        light(hx + 90, hy + 16, 240, 70, 0.80, 0.93, 1, car.lights and 0.34 or 0.12)
        local x, y = at(450, 220)
        local r, g, b = warm(0.20, 0.52, 0.80, 1, 0.10, 0.06)
        local WHOLE_CAR = { 4 / 1024, 1 / 512, 892 / 1024, 438 / 512 }
        draw.bit(24, x, y, 892 * SIZE, 438 * SIZE, pitch, WHOLE_CAR, r, g, b, (0.50 + 0.30 * S.wind + 0.5 * S.flash + 0.5 * HR) * show, 0, 3)
        draw.bit(23, x, y, 892 * SIZE, 438 * SIZE, pitch, WHOLE_CAR, 1, 1, 1, show)
        for _, w in ipairs(view.wheels) do -- колёса крутятся, на скорости смазываются
            local wx, wy = at(w[1], w[2])
            local size = w[3] * 2 * SIZE * 120 / 110.4
            draw.bit(25, wx, wy, size, size, 0, { 902 / 1024, 2 / 512, 120 / 1024, 120 / 512 }, 1, 1, 1, show, min(3.4, k * 13),
                962 / 1024, 62 / 512, 60 / 1024, S.wheel * 79 / max(w[3], 20) % (PI * 2))
        end
        if S.cap > -0.04 then
            local snow, step = snowed(view), (view.x1 - view.x0) / (COUNT - 1)
            for i = 1, COUNT - 1 do
                local x1, x2 = view.x0 + (i - 1) * step, view.x0 + i * step
                if snow[i][1] + snow[i + 1][1] > 1.5 then
                    local ax, a1 = at(x1, view.top[i] - snow[i][1]) local _, a2 = at(x1, view.top[i] + snow[i][2])
                    local bx, b1 = at(x2, view.top[i + 1] - snow[i + 1][1]) local _, b2 = at(x2, view.top[i + 1] + snow[i + 1][2])
                    draw.ribbon(26, ax, a1, a2, bx, b1, b2, (i - 1) / (COUNT - 1), i / (COUNT - 1), 1, 1, 1, show, S.cap * 1.25)
                end
            end
        end
        if car.lights then light(hx, hy, 46, 30, 0.95, 0.99, 1, 0.95) end
        light(tx, ty, 50 + 70 * S.red, 34 + 44 * S.red, 1, 0.12, 0.10, (car.lights and 0.55 or 0.20) + 0.55 * S.red)
        local lamp = max(S.left, S.right)
        if lamp > 0.02 then
            light(hx - 18, hy + 14, 64, 46, 1, 0.60, 0.12, lamp)
            light(tx + 4, ty + 16, 64, 46, 1, 0.60, 0.12, lamp)
        end

        -- воздух обтекает крышу: струйки идут по контуру машины
        local function roof(u)
            local p = part(u) * (COUNT - 1)
            local i = min(COUNT - 2, floor(p))
            return mix(view.top[i + 1], view.top[i + 2], p - i)
        end
        if k > 0.015 then
            local ar, ag, ab = warm(0.86, 0.96, 1, 1, 0.86, 0.80)
            for i = 0, 29 do
                local r0, r1 = chance(i, 91.7), chance(i, 47.3)
                local p = fract(r0 + S.way * (1.9 + 0.8 * r1))
                local u = 1.16 - p * 1.55
                local above = (7 + 62 * r1 * r1) * (1 + 0.5 * max(0, -u))
                local line = u > 1 and mix(roof(1) - (u - 1) * 120, roof(0.9), 0.55) or u < 0 and roof(0) - u * 40 or roof(u)
                local px, py = at(view.x0 + u * (view.x1 - view.x0), line - above * 2)
                local slope = u > 0 and u < 1 and atan2((roof(u + 0.05) - roof(u - 0.05)) / 0.1 * part(1 - above / 70), view.x1 - view.x0) or 0
                draw.bit(21, px, py, (30 + 150 * k) * (0.6 + 0.7 * r0), 5.5 + 3 * r0, slope + pitch, nil, ar, ag, ab,
                    smooth(0, 0.16, p) * smooth(1, 0.68, p) * (0.30 + 0.65 * S.wind) * smooth(0.015, 0.12, k) * show, 0.4)
            end
        end
        if show < 1 then -- снимок готов: машина выезжает из снежного облака
            for i = 0, 5 do
                local u = (i + 0.5) / 6
                draw.bit(22, gx + (u - 0.5) * 400, gy - 46 - 14 * sin(i * 2.1), 210, 130, 0, piece(chance(i, 71.3), S.t * 0.05 % 1, 0.45, 0.35), 0.92, 0.97, 1, sin(show * PI) * 0.8)
            end
        end
        -- снег из-под колёс и с крыши
        local wheel = view.wheels[1]
        if wheel and (k > 0.01 or S.wind > 0.03) then
            local from = gx + (wheel[1] - 450) * SIZE
            for i = 0, 8 do
                local run = i / 9 + S.way * 2.1 + (S.v < 30 and S.t * 0.8 or 0)
                local p, id = fract(run), floor(run) % 5000 * 9 + i
                local r1 = chance(id, 71.3)
                draw.bit(22, from - 20 - p * 230 * (0.35 + 0.65 * k), gy - 8 - p * (16 + 44 * r1), 70 + 150 * p, 34 + 72 * p, 0, piece(r1, fract(r1 * 7), 0.40, 0.30),
                    0.90, 0.96, 1, sin(p * PI) * (0.22 + 0.55 * S.wind) * smooth(0, 0.06, S.wind))
            end
        end
        if S.cap > 0.02 and S.cap < 0.97 and S.v > 8 then
            for i = 0, 3 do
                local u = part(S.cap + 0.05 - i * 0.10)
                local px, py = at(view.x0 + u * (view.x1 - view.x0), roof(u) - 26 - i * 12)
                draw.bit(22, px - 14 * i, py, 110 + 34 * i, 54 + 14 * i, 0, piece(fract(S.t * 0.4 + i * 0.3), i * 0.21, 0.35, 0.25), 0.95, 0.99, 1, (0.75 - 0.14 * i) * show)
            end
        end
    end
    draw.bit(28, 900, 560, 1800, 120, 0, piece(S.way * 0.95 % 1, 0, 1, 1), 1, 1, 1, 1) -- сугробы впереди
    blizzard(34, 47, 8, 1.9)
    -- иней в углах стекла
    for i = 1, 4 do
        local right, low = i % 2 == 0, i < 3
        local w, h = low and 330 or 300, low and 190 or 120
        draw.bit(27, (low and { 392, 1408 } or { 450, 1350 })[right and 2 or 1], low and 470 or 272, w, h, 0, piece(right and 0.76 or 0, low and 0.70 or 0, 0.24, 0.30 * h / 190),
            1, 1, 1, low and 0.8 or 0.6, 0, right and 1 or 0, low and 1 or 0)
    end
end

local function cluster(w, h, at, car)
    local width, k = at.w * w, S.k
    local unit = width / 1800
    draw.turned(at.x * w, at.y * h, 900, 390, S.bend * 0.012 + sin(S.t * 33) * S.heat * 0.0012, unit * (1 + S.acc * 0.010))
    draw.partX, draw.partY = 1 / 1800, 1 / 780
    -- плавники раскрываются со скоростью, по ним бежит огонёк, поворотник мигает на них же
    local HR = max(S.heat, S.red)
    for pass = 1, 2 do
        for i = 2, 0, -1 do
            for side = -1, 1, 2 do
                local x, y = 900 + side * (750 + S.fin * (5 + 9 * i) * 1.15 - 5 * (1 - S.fin) * (i + 1)), 485 - S.fin * i * 2
                local cell = side > 0 and piece(i / 3, 0, 1 / 3, 1) or piece((i + 1) / 3, 0, -1 / 3, 1)
                if pass == 1 then draw.bit(9, x, y, 300, 470, 0, cell, 1, 1, 1, 1) else
                    local turn = side < 0 and S.left or S.right
                    local wave = 0.5 + 0.5 * sin(S.t * (3 + 9 * k) - i * 1.1)
                    local a = (0.10 + 0.85 * smooth(i * 0.24, i * 0.24 + 0.3, k)) * (0.65 + 0.35 * wave)
                    if turn > 0.02 then draw.bit(10, x, y, 300, 470, 0, cell, 1, 0.55, 0.10, max(a, turn * 1.3 * smooth(i * 0.2, i * 0.2 + 0.4, turn)))
                    else draw.bit(10, x, y, 300, 470, 0, cell, mix(0.42, 1, HR), mix(0.82, 0.16, HR), mix(1, 0.10, HR), a) end
                end
            end
        end
    end
    draw.flush('SPRITE')
    draw.sheet(0, 0, 1800, 780)
    draw.flush('WINDOW')
    drive(car)
    draw.flush('SPRITE')
    draw.sheet(0, 0, 1800, 780)
    draw.flush('BODY')
    digits(car, unit)
    draw.flush('TEXT')
    draw.plain()
end

-- look: { size, power, seen, clear, map }. seen: насколько видно всё, clear: насколько видно снег.
function scene.paint(w, h, car, look)
    local at, power = scene.place(w, h, look.size), POWER[look.power] or POWER.mid
    if car.view ~= shot.now then car.view = nil end -- прошлый снимок уже отдан видеокарте, рисовать его нельзя
    local zones = { look.map or MAP, CHAT, HUD }
    draw.use('sedan', car.view and car.view.texture or car.spare or 'sedan')
    draw.const(0, w, h, S.t % 900, S.way % 200)
    draw.const(1, S.k, S.wind, max(S.heat, S.red), S.flash)
    draw.const(2, S.red, S.bend, S.left, S.right)
    draw.const(3, 0, 0, S.gust, 0)
    draw.const(4, at.x, 1 - at.y, at.w * 0.42, at.w * w / h * 0.17)
    for i = 1, 4 do
        local z = zones[i]
        if z then draw.const(4 + i, (z[1] + z[3]) / 2, 1 - (z[2] + z[4]) / 2, (z[3] - z[1]) / 2, (z[4] - z[2]) / 2) else draw.const(4 + i, -9, -9, 0, 0) end
    end
    draw.const(9, zones[1][5] or MAP[5], CHAT[5], HUD[5], 1)
    if look.clear > 0.01 and look.power ~= 'none' then
        draw.const(10, 1, look.seen * look.clear, 0, 0)
        weather(w, h, power, look.seen * look.clear, zones)
    end
    draw.const(10, at.w * w * 780 / 1800, look.seen, 0, 0)
    cluster(w, h, at, car)
end

scene.reset()
return scene
