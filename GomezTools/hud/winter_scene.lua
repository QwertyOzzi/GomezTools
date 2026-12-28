-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Спидометр «Зима»: ледяная приборка, внутри едет твоя машина, а навстречу летит снег. Что происходит и что где нарисовано.
-- Скорость, кнопки и показатели приходят из cosmo.lua, рисует всё cosmo_draw.lua, картинку машины делает carshot.lua.
-- Места приборки в её единицах, 1800 x 780.
local G = ...
local U = G.util
local ffi = require 'ffi'
local draw = G.load('hud/cosmo_draw', { file = 'winter.bin', more = 'dials.bin', flakes = 9000,
    order = { 'dash', 'mask', 'far', 'mid', 'near', 'bank', 'fins', 'finlight', 'powder', 'rime', 'text', 'sedan', 'flakes' },
    round = { mid = 'across', near = 'across', bank = 'across', powder = 'all' } })
local shot = G.load('hud/carshot', draw)
local lens = G.load('hud/lens')
local springs = G.load('hud/springs')
local body = G.load('hud/carbody', draw)
local floor, max, min, abs, exp, pow, sqrt = math.floor, math.max, math.min, math.abs, math.exp, math.pow, math.sqrt
local sin, cos, atan2, PI = math.sin, math.cos, math.atan2, math.pi

local scene = { draw = draw, shot = shot }

-- Сила снега и ветра: снежинок (они вокруг камеры со всех сторон, на экране примерно каждая четвёртая), облаков, их сила,
-- струй ветра, сколько инея, боковой ветер
local POWER = {
    light  = { flakes = 1400, clouds = 6,  sheet = 0.22, wisp = 0.25, frost = 0,    side = 1.1, bright = 0.85 },
    mid    = { flakes = 4200, clouds = 11, sheet = 0.55, wisp = 0.6,  frost = 0.55, side = 2,   bright = 1 },
    strong = { flakes = 9000, clouds = 17, sheet = 1,    wisp = 1,    frost = 1,    side = 2.9, bright = 1 },
}

-- k скорость в долях предела этой машины, wind сила ветра, heat близко к пределу, red тормоз, flash вспышка, bend поворот,
-- left и right лампы поворотников, cap сколько снега на крыше, fin насколько раскрыты плавники, way путь для пейзажа,
-- road путь навстречу в метрах, lens камера игры, springs подвеска, wheel сколько накрутили колёса, show насколько появилась машина, top предел машины,
-- wave и fall время огоньков и снега за стеклом: на ходу они идут иначе
local S
function scene.reset()
    S = { t = S and S.t or 0, v = 0, k = 0, acc = 0, wind = 0, heat = 0, red = 0, flash = 0, bend = 0, left = 0, right = 0, blink = 0,
        cap = 1, fin = 0, show = 0, wave = S and S.wave or 0, fall = S and S.fall or 0, top = S and S.top or 650, way = S and S.way or 0, road = S and S.road or 0, wheel = 0, lean = 0, gust = 0.5, fly = S and S.fly or { 0, 0, 0 }, speed = { 0, 0, 0 }, lens = S and S.lens or lens.new(), springs = springs.new() }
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
-- показать без него, sight камера игры, back едет ли назад }, keys: { gas, brake, steer }, w и h экран
function scene.step(dt, car, keys, fx, look, w, h)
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
    S.wave, S.fall = S.wave + dt * (3 + 9 * k), S.fall + dt * (1 - 0.8 * k)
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
    if car.back then pass = -pass end
    S.way = S.way + dt * pass
    S.cap = S.cap + ((S.v > 8 and -0.05 or 1.02) - S.cap) * toward(S.v > 8 and 0.5 + 1.6 * k or 0.35)
    S.fin = S.fin + ((0.10 + 0.62 * smooth(0.05, 0.75, k) + 0.28 * S.heat + (gas and 0.06 or 0)) * (S.v < 1 and 0.3 or 1) - S.fin) * toward(3.2)
    S.lean = S.lean + (clamp(S.acc, -1.6, 1.2) - S.lean) * toward(7)
    S.blink = (turn ~= 0 or both) and S.blink + dt * 1.35 or 0
    local lamp = (turn ~= 0 or both) and 0.5 - 0.5 * cos(S.blink * PI * 2) or 0
    S.left = S.left + (((turn < 0 or both) and lamp or 0) - S.left) * toward(16)
    S.right = S.right + (((turn > 0 or both) and lamp or 0) - S.right) * toward(16)
    -- стоя снег падает и кружит, на ходу несётся навстречу; порывы идут волнами
    S.gust = 0.5 + 0.5 * sin(S.t * 0.9) * sin(S.t * 0.37 + 1.3) + 0.35 * sin(S.t * 2.3)
    local V, L, side = 4.5 * smooth(0, 15, S.v) + 48 * pow(k, 0.85), S.lens, (0.5 + 0.6 * S.gust) * power.side
    lens.step(L, dt, car.sight, w or 16, h or 9)
    local along = V * (1 + 0.10 * S.gust)
    S.speed[1], S.speed[2], S.speed[3] = 0.8 * side - L.way[1] * along, 0.6 * side - L.way[2] * along, -2 - 0.45 * S.gust - L.way[3] * along
    for i = 1, 3 do S.fly[i] = S.fly[i] + S.speed[i] * dt - L.moved[i] end
    S.road = S.road + dt * V
    springs.step(S.springs, dt, S, car, keys, gas, brake)
    S.wheel = S.wheel + dt * (pass * 34 + S.springs.spin * 16)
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
local swarm = ffi.new('float[60]')

local function weather(w, h, power, seen, zones)
    local k, W, L = S.k, S.wind, S.lens
    local go, zoom = 0.7 + 0.5 * S.gust + 0.8 * S.flash, L.focal * h / 2
    draw.partX, draw.partY = 1 / w, 1 / h
    local far = 34
    for i = 0, power.clouds - 1 do -- облака снежной пыли стоят вдоль дороги, мы едем сквозь них
        local run = i / power.clouds + S.road / (2 * far) + S.t * 0.008
        local p, id = fract(run), floor(run) % 5000 * power.clouds + i
        local r0, r1 = chance(id, 127.1), chance(id, 269.5)
        local a = r0 * 6.283
        local x, y, z = lens.near(L, far * (1 - 2 * p), 3.4 + 3.6 * r1, cos(a) * 1.3, sin(a) * 0.9)
        if z > 1 then
            local size = h * (0.42 + 0.3 * r1) * pow(min(far / z, 15), 0.72)
            local X, Y = w / 2 + x / z * zoom, h / 2 - y / z * zoom
            if X > -size and X < w + size and Y > -size * 0.6 and Y < h + size * 0.6 then
                draw.bit(0, X, Y, size * 1.7, size, a * 0.3, piece(r0, r1, 0.62, 0.42), 0.84, 0.92, 1,
                    min(0.55, smooth(1, 6, z) * smooth(1, 0.55, abs(1 - 2 * p)) * power.sheet * (0.10 + 0.42 * W) * go) * (Y > h * 0.55 and 0.75 or 1))
            end
        end
    end
    far = 24
    for i = 0, floor(44 * power.wisp + 0.5) - 1 do -- струи ветра тянутся вдоль дороги: вперёд расходятся лучами, вбок летят полосами
        local run = i * 0.37 + S.road / (2 * far) * (0.9 + 0.7 * fract(i * 0.618)) + S.t * 0.02
        local p, id = fract(run), floor(run) % 5000 * 47 + i
        local r0, r1 = chance(id, 91.7), chance(id, 47.3)
        local a, s, long = (r0 * 2 - 1) * PI, far * (1 - 2 * p), 2.5 + 9 * W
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
                draw.bit(1, X, Y, wide, min(h * 0.14, (0.20 + 0.28 * r1) / z * zoom), atan2(dy, dx), piece(r1, r0 * 7, 0.10, 0.42), 0.90, 0.96, 1,
                    smooth(1, 0.7, abs(1 - 2 * p)) * smooth(0.8, 2.6, z) * (0.6 + 0.4 * L.clear) * power.wisp * W * (0.55 + 0.5 * S.flash) * go)
            end
        end
    end
    draw.flush('AIR')

    local n = swarm
    n[0], n[1], n[2], n[3] = w, h, S.t % 900, k
    -- путь большой, а шейдеру нужны доли: у каждого слоя свой размер комнаты, поэтому держим общий кратный им остаток
    n[4], n[5], n[6], n[7] = S.fly[1] % 58.5, S.fly[2] % 58.5, S.fly[3] % 58.5, S.red * max(0, L.ahead)
    n[8], n[9], n[10], n[11] = S.speed[1], S.speed[2], S.speed[3], power.bright * seen
    n[12], n[13], n[14], n[15] = L.x, L.y, L.clear, L.focal
    for i = 1, 4 do
        local z = zones[i]
        local at = 12 + i * 4
        if z then n[at], n[at + 1], n[at + 2], n[at + 3] = (z[1] + z[3]) / 2, 1 - (z[2] + z[4]) / 2, (z[3] - z[1]) / 2, (z[4] - z[2]) / 2
        else n[at], n[at + 1], n[at + 2], n[at + 3] = -9, -9, 0, 0 end
        n[31 + i] = z and (z[5] or MAP[5]) or 1
    end
    lens.fill(L, n, 36)
    draw.swarm('SNOW', power.flakes, n)

    if power.frost > 0 then -- иней на стекле: стекло перед камерой, и на повороте он отстаёт от неё
        draw.const(3, power.frost * (0.34 + 0.32 * W) + 0.02 * sin(S.t * 0.6), 0.55 + 0.45 * power.frost, -lens.soft(L.swayX * 0.45, 0.07), -lens.soft(L.swayY * 0.45, 0.07))
        draw.const(11, (L.turnX * 0.9 + L.turnY * 0.5) % 1, 0, 0, 0)
        draw.sheet(0, 0, w, h, true)
        draw.flush('FROST')
    end
end

--------------------------------------------------------------------- приборка

local dials = G.load('hud/dials', draw, { ink = { 0.01, 0.05, 0.10 }, word = { 0.84, 0.93, 0.98 }, mark = { 0.74, 0.86, 0.94 }, off = { 0.75, 0.84, 0.92 },
    glow = { 0.20, 0.62, 1, 0.55 }, glowHot = { 1, 0.14, 0.10 }, low = { 0.52, 0.82, 0.98 }, amber = { 1, 0.70, 0.34 }, hot = { 1, 0.16, 0.12 },
    car = { 0.62, 1, 0.90 }, pump = { 0.75, 0.90, 1 }, door = { 0.45, 1, 0.80 }, lamp = { 0.60, 0.88, 1 }, engine = { 1, 0.75, 0.42 },
    rim = { 0.72, 0.88, 0.97, 0.38 }, bed = { 0.02, 0.06, 0.11 }, hp = { 0.50, 0.95, 0.85 }, fuel = { 0.62, 0.88, 1 } })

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
    local k, HR, P = S.k, max(S.heat, S.red), S.springs
    local view, show = car.view or car.spare and draw.cars and draw.cars[car.spare], S.show
    draw.partX, draw.partY = 1 / 1800, 1 / 780
    local idle = car.engine ~= false and 0.35 or 0
    if view then body.set(P, view, 904, BY, SIZE, sin(S.t * 41) * 0.0018 * k, sin(S.t * 23) * 0.9 * k + sin(S.t * 88) * idle * (1 - k)) end
    local at, gx, gy = body.at, 904 + P.x, BY
    local pitch = P.pitch
    local function warm(r, g, b, r2, g2, b2) return mix(r, r2, HR), mix(g, g2, HR), mix(b, b2, HR) end
    local function light(x, y, w, h, r, g, b, a, dark) draw.bit(21, x, y, w, h, 0, nil, r, g, b, a * show, dark or 0) end

    -- метель за стеклом
    local function blizzard(from, till, size, speed)
        for i = from, till do
            local r0, r1, d = chance(i, 127.1), chance(i, 311.7), 0.5 + 0.8 * fract(i * 0.618)
            local x = 1640 - fract(r0 + S.way * speed * d + S.t * 0.012 * d) * 1480
            local y = 222 + fract(r1 + S.fall * (0.05 + 0.05 * r0) + S.way * 0.12) * 330
            local side = y < 400 and (400 - y) * 0.45 or 0
            local a = smooth(0, 50, min(y - 218, 556 - y)) * smooth(0, 120, min(x - 250 - side, 1550 - side - x))
            draw.bit(21, x, y, 4 + 150 * k * d * S.wind + size * 2 * d, size * 1.9 * d * (1 - 0.35 * k), 0, nil, 0.90, 0.97, 1, (0.5 + 0.4 * r1) * a, 0.6)
        end
    end
    blizzard(0, 33, 4, 1.1)

    if view then
        local hx, hy = at(view.head[1], view.head[2])
        local tx, ty = at(view.tail[1], view.tail[2])
        light(gx, gy + 3, 470 * (1 + P.up * 0.010) * cos(P.yaw), 34, 0.01, 0.03, 0.07, 0.85 * (1 + P.up * 0.018), 1) -- тень
        light(hx + 90, hy + 16, 240, 70, 0.80, 0.93, 1, car.lights and 0.34 or 0.12)
        local r, g, b = warm(0.20, 0.52, 0.80, 1, 0.10, 0.06)
        for i = 3, 1, -1 do -- рванула вперёд: за ней тянется след
            body.skin(24, r, g, b, max(0, S.lean) * k * 0.55 * (1 - i * 0.26) * show, 0, 2, -i * 26 * max(0, S.lean))
        end
        body.skin(24, r, g, b, (0.50 + 0.30 * S.wind + 0.5 * S.flash + 0.5 * HR) * show, 0, 3)
        body.skin(23, 1, 1, 1, show)
        body.wheels(S.wheel, k * 13, 1, 1, 1, show)
        if S.red > 0.05 and k > 0.08 then -- тормозные диски накаляются
            for i = 1, #view.wheels do
                local x, y = body.wheel(i)
                light(x, y, 44, 44, 1, 0.30, 0.08, S.red * smooth(0.08, 0.5, k) * 0.8)
            end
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
        light(tx, ty, 50 + 100 * S.red, 34 + 60 * S.red, 1, 0.12, 0.10, (car.lights and 0.55 or 0.20) + 0.65 * S.red)
        if car.back then light(tx + 6, ty + 12, 60, 40, 0.95, 0.98, 1, 0.8) end
        body.flame(show, k > 0.93 and S.heat * 0.6 or 0, S.t)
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
            local from = body.wheel(1)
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
    if view then body.bits(show) end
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
                    local wave = 0.5 + 0.5 * sin(S.wave - i * 1.1)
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
    dials.paint(car, S, unit)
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
