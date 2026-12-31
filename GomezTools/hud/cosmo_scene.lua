-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Спидометр «Космос»: что происходит и что где нарисовано. Скорость, кнопки и показатели приходят из cosmo.lua,
-- рисует всё cosmo_draw.lua. Места приборки в её единицах, 1800 x 780.
local G = ...
local draw = G.load('hud/cosmo_draw', { file = 'cosmo.bin', round = { nebula = 'all' },
    order = { 'nebula', 'galaxy', 'dash', 'light', 'mask', 'rocks', 'ship', 'fire', 'text' } })
local lens = G.load('hud/lens')
local springs = G.load('hud/springs')
local dials = G.load('hud/dials', draw, { ink = { 0, 0, 0 }, word = { 0.87, 0.91, 1 } }) -- отсюда только плашка стиля езды
local floor, max, min, abs, exp, pow = math.floor, math.max, math.min, math.abs, math.exp, math.pow
local sin, cos, atan2, sqrt, random, PI = math.sin, math.cos, math.atan2, math.sqrt, math.random, math.pi

local scene = { draw = draw }

-- Шкала сцены: здесь кончается светящаяся лента и эффекты на пределе. Предел у каждой машины свой, поэтому её скорость
-- сначала растягиваем на эту шкалу (S.u), а цифры показывают настоящую (S.v).
local TOP = 650
local CALM = 480 -- выше не поднимаемся, пока предел машины не известен: вдруг она едет вдвое быстрее

-- roll и tumble сколько накувыркались камни, top предел машины, warp 0..1 сила эффектов, hyper 0..1 предел, flash короткая вспышка, red тормоз, bend и bank поворот, thrust двигатели,
-- lens камера игры, springs толчки, left и right лампы поворотников, escort сколько секунд назад стартовала пара истребителей, way пройденный путь
local S
function scene.reset()
    S = { t = S and S.t or 0, roll = S and S.roll or 0, tumble = S and S.tumble or 0, v = 0, u = 0, top = S and S.top or TOP, acc = 0, way = S and S.way or 0, warp = 0, hyper = 0, flash = 0, red = 0, bend = 0, bank = 0,
        thrust = 0.12, left = 0, right = 0, blink = 0, zone = 0, escort = 99, k = 0, lean = 0, lens = S and S.lens or lens.new(), springs = springs.new(true) }
    scene.S, scene.debris = S, {}
end

local function clamp(x, a, b) return x < a and a or x > b and b or x end
local function part(x) return x < 0 and 0 or x > 1 and 1 or x end
local function smooth(a, b, x)
    x = part((x - a) / (b - a))
    return x * x * (3 - 2 * x)
end
local function mix(a, b, t) return a + (b - a) * t end
local function fract(x) return x - floor(x) end
local function between(a, b) return a + random() * (b - a) end

-- Палитра: меняется со скоростью и медленно плывёт сама. Та же, что pal в cosmo_shaders.txt.
local COLORS = { { 0.10, 0.22, 0.95 }, { 0.55, 0.10, 0.95 }, { 1, 0.13, 0.52 }, { 1, 0.42, 0.08 }, { 0.05, 0.85, 0.95 } }
local function pal(x)
    local q = fract((part(S.u / TOP) * 1.15 + S.t % 900 * 0.012) * 0.55 + x * 0.45) * 5
    local i = min(floor(q), 4)
    local a, b, t = COLORS[i + 1], COLORS[(i + 1) % 5 + 1], smooth(i, i + 1, q)
    return mix(a[1], b[1], t), mix(a[2], b[2], t), mix(a[3], b[3], t)
end

----------------------------------------------------------------------- время

-- Искра или камень из приборки. У каждого своя дуга, и кончается она за краем экрана.
local function launch()
    local r, x, y = random(), nil, nil
    local d = { u = 0, rock = random() < 0.17, fx = between(-0.07, 0.07), fy = between(-0.035, 0.035), speed = between(0.75, 1.25),
        kind = random() < 0.45 and 0 or random() < 0.6 and 1 or 2, size = between(0.55, 1.25), frame = between(0, 16),
        spin = between(-1.5, 1.5), angle = between(0, 6), hue = random(), fromX = S.lens.turnX, fromY = S.lens.turnY }
    if r < 0.32 then
        y = between(0.38, 1.02)
        d.x1, d.y1, d.x2, d.y2, d.x3, d.y3 = 0.95, 0.80, 1.04, y, 1.22, y
    elseif r < 0.64 then
        x = between(0.42, 1.05)
        d.x1, d.y1, d.x2, d.y2, d.x3, d.y3 = mix(0.86, x, 0.4), 0.92, x, 1.04, x, 1.28
    elseif r < 0.84 then
        x = between(0.86, 1.10)
        d.x1, d.y1, d.x2, d.y2, d.x3, d.y3 = 0.93, 0.66, mix(0.97, x, 0.5), 0.30, x, -0.28
    else
        y = between(0.93, 1.03)
        d.x1, d.y1, d.x2, d.y2, d.x3, d.y3 = 0.70, 0.95, 0.30, y, -0.25, y
    end
    scene.debris[#scene.debris + 1] = d
end

local emit = 0
-- car: { speed, top предел этой машины, known знаем ли его, left, right, sight камера игры } и показатели для цифр, keys: { gas, brake, steer },
-- fx: сила эффектов 0..1, w и h экран.
function scene.step(dt, car, keys, fx, _, w, h)
    dt = min(dt, 0.05)
    if dt <= 0 then return end
    local function toward(speed) return min(1, dt * speed) end
    local before, was, target = S.v, S.u, max(0, car.speed)
    S.t = S.t + dt
    S.v = S.v + (target - S.v) * (1 - exp(-dt * 14))
    if abs(target - S.v) < 0.3 then S.v = target end
    local top = max(30, car.top or TOP)
    S.top = S.v < 5 and top or S.top + (top - S.top) * toward(1.5)
    S.u = S.v * TOP / S.top
    if not car.known then S.u = min(S.u, CALM) end
    S.acc = S.acc + (clamp((S.v - before) / dt / 75, -2, 1) - S.acc) * toward(5)
    local gas, brake = keys.gas, keys.brake and S.acc < 0.03 -- задний ход это не торможение
    local both = car.left and car.right
    local turn = both and 0 or car.right and 1 or car.left and -1 or 0
    local k = part(S.u / TOP)
    lens.step(S.lens, dt, car.sight, w or 16, h or 9)
    S.k, S.lean = k, S.lean + (clamp(S.acc, -1.6, 1.2) - S.lean) * toward(7)
    springs.step(S.springs, dt, S, car, gas, brake)
    S.roll, S.tumble = S.roll + dt * (3 + 5 * k), S.tumble + dt * (1.5 + 4 * k)
    if k > 0 then S.way = S.way + dt * (0.03 + 0.5 * pow(k, 1.05)) * part(S.v / 18) end
    S.red = S.red + ((brake and S.v > 2 and 1 or 0) - S.red) * toward(7)
    S.bend = S.bend + (keys.steer * part(S.v / 90) - S.bend) * toward(1.4)
    S.bank = S.bank + ((keys.steer ~= 0 and keys.steer or turn * 0.6) * part(S.v / 60) * 34 - S.bank) * toward(2.2)
    S.thrust = S.thrust + ((gas and 1 or 0.1 + 0.35 * k) - S.thrust) * toward(gas and 7 or 3)
    -- эффекты начинаются с первого нажатия газа и ровно растут до предела
    local warp = 0.3 * smooth(2, 70, S.u) + 0.3 * smooth(60, 300, S.u) + 0.4 * smooth(280, 590, S.u)
    S.warp = S.warp + (max(warp, gas and 0.1 or 0) - S.warp) * toward(3.5)
    S.hyper = S.hyper + (smooth(515, 590, S.u) - S.hyper) * toward(3)
    S.flash = S.flash * exp(-dt * 2.4)
    local zone = floor(S.u / 100)
    if zone > S.zone and zone < 5 then S.flash = max(S.flash, 0.28) end
    if gas and before < 3 and S.v >= 3 then S.flash = max(S.flash, 0.45) end
    S.escort = S.escort + dt
    if S.u > 540 and was <= 540 and S.escort > 12 then S.flash, S.escort, S.escortX, S.escortY = 1, 0, S.lens.turnX, S.lens.turnY end
    S.zone = zone
    S.blink = (turn ~= 0 or both) and S.blink + dt * 1.35 or 0
    local lamp = (turn ~= 0 or both) and 0.5 - 0.5 * cos(S.blink * PI * 2) or 0
    S.left = S.left + (((turn < 0 or both) and lamp or 0) - S.left) * toward(16)
    S.right = S.right + (((turn > 0 or both) and lamp or 0) - S.right) * toward(16)

    local debris = scene.debris
    if S.v > 4 then emit = emit + dt * fx * (7 + 58 * k + 40 * max(0, S.acc)) end
    while emit > 1 do
        emit = emit - 1
        if #debris < 110 then launch() end
    end
    for i = #debris, 1, -1 do
        local d = debris[i]
        d.u = d.u + dt * d.speed * (0.34 + 0.85 * k)
        if d.u >= 1 then
            debris[i] = debris[#debris]
            debris[#debris] = nil
        end
    end
end

----------------------------------------------------------------- летящие вещи

local function cells(columns, rows, count)
    local list, e = {}, 0.004
    for i = 0, count - 1 do
        list[i] = { (i % columns + e) / columns, (floor(i / columns) + e) / rows, (1 - 2 * e) / columns, (1 - 2 * e) / rows }
    end
    return list
end
local ROCKS, SHIPS = cells(8, 6, 48), cells(4, 3, 11) -- три вида камней по 16 кадров вращения; корабль: 11 наклонов
local function rockCell(kind, frame) return ROCKS[kind * 16 + floor(frame) % 16] end

local function field(count, seed, place)
    local list = {}
    for i = 0, count - 1 do
        local s = (i + seed) * 7919 + 13
        local function r()
            s = s * 16807 % 2147483647
            return s / 2147483647
        end
        local x, y = place(r, i)
        local z, size = r(), r() * r()
        local kind = r() < 0.55 and 0 or r() < 0.55 and 1 or 2
        list[#list + 1] = { x = x, y = y, z = z, size = size, kind = kind, frame = r() * 16, spin = r() * 2 - 1, angle = r() * 6.28 }
    end
    return list
end
local near = field(34, 301, function(r, i) return (i % 2 == 1 and 1 or -1) * (0.62 + r() * 0.75), -0.62 + r() * 1.25 end) -- по краям экрана
local inside = field(22, 701, function(r) -- за стеклом приборки
    local a = r() * 6.28
    return cos(a) * (0.5 + r() * 1.2), sin(a) * (0.3 + r() * 0.5)
end)

local function ship(x, y, w, bank, thrust, alpha, dense)
    local i = clamp(floor((bank + 40) / 8 + 0.5), 0, 10)
    local cell, h, angle = SHIPS[i], w * 0.625, (bank - (i * 8 - 40)) * PI / 180
    local flicker = 1 + 0.1 * sin(S.t * 61) + 0.07 * sin(S.t * 97)
    local r, g, b = 0.25, 0.55, 1
    if S.red > 0.5 then r, g, b = 1, 0.25, 0.12 end
    draw.sprite(1, x, y, w, h, angle, cell, 1.12, 1.12, 1.16, alpha)
    draw.sprite(2, x, y, w, h, angle, cell, 1, 1, 1, alpha * (0.35 + 1.2 * thrust))
    for _, nozzle in ipairs(draw.nozzles[i + 1]) do
        local nx, ny = nozzle[1] - 0.5, nozzle[2] - 0.5
        local px, py, glow = x + nx * w, y + ny * h, w * (0.15 + 0.17 * thrust) * flicker
        draw.sprite(4, px, py, glow, glow, 0, nil, r, g, b, alpha * (0.3 + 0.45 * thrust), 0, 0, dense)
        draw.sprite(4, px, py + w * 0.02, w * (0.3 + 0.42 * thrust) * flicker, w * 0.022, 0, nil, r, g, b, alpha * 0.55 * thrust, 0, 0, dense)
        draw.sprite(3, px + nx * w * 0.1, py + w * (0.05 + 0.13 * thrust) * flicker, w * (0.1 + 0.22 * thrust) * flicker, w * 0.06,
            -PI / 2 - nx * 0.35, nil, r, g, b, alpha * 0.6 * thrust, 0, 0, dense)
    end
end

-- Где стоит приборка, в долях экрана: правый нижний угол. size: сколько процентов выбрали в меню.
function scene.place(w, h, size)
    local width = min(h * 0.6 * size, w * 0.6)
    return { x = 1 - (width * 0.47 + h * 0.01) / w, y = 1 - (width * 0.2 / h + 0.012), w = width / w }
end

-- Места, где эффекты уступают: мини-карта, чат, HUD. { слева, сверху, справа, снизу, сколько остаётся }
local MAP, CHAT, HUD = { 0.02, 0.74, 0.21, 0.96, 0.10 }, { 0, 0, 0.33, 0.27, 0.30 }, { 0.87, 0, 1, 0.16, 0.25 }

local function effects(w, h, at, fx, dense, zones)
    local k, seen, map = part(S.u / TOP), smooth(3, 60, S.v) * fx, zones[1]
    draw.sheet(0, 0, w, h, true)
    draw.flush('EFFECTS')
    -- над картой, чатом и HUD летящее почти прозрачное
    local function over(x, y, r)
        local rest = 1
        for _, z in ipairs(zones) do if x + r > z[1] and x - r < z[3] and y + r > z[2] and y - r < z[4] then rest = min(rest, z == map and 0.15 or 0.4) end end
        return rest
    end
    local L, zoom = S.lens, S.lens.focal * h / 2
    for _, o in ipairs(near) do -- камни висят вдоль дороги, спереди и сзади: повернул камеру, и они уезжают вбок
        local X, Y, depth = lens.near(L, (1 - 2 * fract(o.z + S.way * 0.55)) * 3, 1, o.x, -o.y)
        if depth > 0.22 then
            local dx, dy = X / depth * zoom, -Y / depth * zoom
            local x, y, r = w * 0.5 + dx, h * 0.5 + dy, min(0.4, (0.07 + 0.13 * o.size) / depth * L.focal * (0.8 + 0.5 * k)) * h * 0.5
            if x > -r and x < w + r and y > -r and y < h + r then
                local edge = max(abs(x / w - 0.5), abs(y / h - 0.5)) * 2
                local ax, ay = (x / w - at.x) * 1.1, y / h - at.y
                local a = smooth(0.66, 0.92, edge) * smooth(0.22, 0.34, depth) * smooth(3, 2.4, depth) * seen * (0.15 + 0.85 * smooth(0.16, 0.3, sqrt(ax * ax + ay * ay)))
                a = a * over(x / w, y / h, r / h / 2)
                local angle = o.angle + S.t * 0.3 * o.spin
                local vx, vy = x - L.x * w, y - L.y * h -- вперёд разлетаются от точки, куда едем, а вбок летят все в одну сторону
                local far = sqrt(vx * vx + vy * vy)
                if L.clear < 0.5 then vx, vy, far = 1, 0, h end
                local way, long = atan2(vy, vx) - angle, min(0.45, (0.04 + 0.42 * k) * min(far, h * 2) * 0.045 / r)
                draw.sprite(0, x, y, r * 2, r * 2, angle, rockCell(o.kind, o.frame + S.roll * o.spin), 1.2, 1.2, 1.25, a, cos(way) * long, sin(way) * long)
                if o.kind == 1 then draw.sprite(4, x, y, r * 3.2, r * 3.2, 0, nil, 1, 0.3, 0.05, a * 0.28, 0, 0, dense)
                elseif o.kind == 2 then draw.sprite(4, x, y, r * 3.2, r * 3.2, 0, nil, 0.1, 0.55, 1, a * 0.28, 0, 0, dense) end
            end
        end
    end
    -- пара истребителей обгоняет, когда до предела машины остаётся совсем немного
    for side = -1, 1, 2 do
        local u = S.escort / 3 - (side > 0 and 0.07 or 0)
        if u > 0 and u < 1 then
            local e = 1 - pow(1 - u, 2.6)
            local sideways, lower = L.turnX - (S.escortX or L.turnX), L.turnY - (S.escortY or L.turnY)
            ship(w * (0.5 + sideways * e + side * (mix(0.74, 0.215, e) + 0.05 * sin(u * 5))), h * (mix(1.02, 0.235, pow(e, 0.85)) + lower * e), w * mix(0.62, 0.01, e),
                side * mix(-34, 8, smooth(0.1, 0.7, u)), 1, smooth(1, 0.86, u) * fx, dense)
        end
    end
    for _, d in ipairs(scene.debris) do
        local e = pow(d.u, 1.75)
        local i, x0, y0 = 1 - e, at.x + d.fx, at.y + d.fy
        local a, b, c = i * i * i, 3 * i * i * e, 3 * i * e * e
        -- улетая от приборки, искра всё больше остаётся в мире, а не на экране
        local x, y = a * x0 + b * d.x1 + c * d.x2 + e * e * e * d.x3 + (L.turnX - d.fromX) * e, a * y0 + b * d.y1 + c * d.y2 + e * e * e * d.y3 + (L.turnY - d.fromY) * e
        a, b, c = 3 * i * i, 6 * i * e, 3 * e * e
        local vx, vy = (a * (d.x1 - x0) + b * (d.x2 - d.x1) + c * (d.x3 - d.x2)) * w, (a * (d.y1 - y0) + b * (d.y2 - d.y1) + c * (d.y3 - d.y2)) * h
        local way, fast = atan2(vy, vx), sqrt(vx * vx + vy * vy) * 1.75 * pow(d.u, 0.75) * d.speed * (0.34 + 0.85 * k)
        local alpha = smooth(0, 0.12, d.u) * fx * over(x, y, 0)
        if d.rock then
            local r, angle = h * (0.008 + 0.072 * pow(e, 1.15)) * d.size, d.angle + S.t * d.spin
            local L = min(0.4, fast * 0.016 / r)
            draw.sprite(0, x * w, y * h, r * 2, r * 2, angle, rockCell(d.kind, d.frame + S.t * 9 * d.spin), 1.25, 1.25, 1.3, alpha,
                cos(way - angle) * L, sin(way - angle) * L)
        else
            local L, r, g, bl = max(h * 0.012, fast * (0.055 + 0.075 * k)), pal(d.hue * 0.7)
            draw.sprite(3, x * w - cos(way) * L * 0.5, y * h - sin(way) * L * 0.5, L, h * (0.007 + 0.028 * e) * d.size, way, nil,
                mix(r, 0.7, 0.25), mix(g, 0.85, 0.25), mix(bl, 1, 0.25), alpha * 0.95, 0, 0, dense)
        end
    end
    draw.flush('SPRITE')
end

--------------------------------------------------------------------- приборка

local SIZES = { big = 186, mid = 78, small = 40 } -- какого размера буквы в атласе

local function measure(text, set, size)
    local width = 0
    for char in text:gmatch('.') do width = width + (char == ' ' and 0.22 * size or draw.glyphs[set][char][9] * size / SIZES[set]) end
    return width
end

-- pass(cell, x, scale) зовётся на каждую букву
local function letters(text, set, x, size, align, pass)
    local width = measure(text, set, size)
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
    letters(text, set, x, size, align, function(cell, at, scale) draw.glyph(cell, at, y, scale, 0, 0, 0, 0.95, 0, 0, 0, 0.95, 0, 1, 1.5) end)
    return letters(text, set, x, size, align, function(cell, at, scale) draw.glyph(cell, at, y, scale, r, g, b, 1, r, g, b, 1, 0, 1) end)
end

local function icon(name, x, y, r, g, b, a)
    local cell = draw.glyphs.icon[name]
    draw.glyph(cell, x, y, 1, 0, 0, 0, 0.9 * a, 0, 0, 0, 0.9 * a, 0, 1, 1.4)
    draw.glyph(cell, x, y, 1, r, g, b, a, r, g, b, a, 0, 1)
end

local function bar(x, y, w, value, unit, from, to)
    draw.bar(x - 1, y - 1, w + 2, 13, 6, unit, 0.78, 0.84, 1, 0.30, 0.78, 0.84, 1, 0.30)
    draw.bar(x, y, w, 11, 5.5, unit, 0.03, 0.045, 0.09, 0.92, 0.03, 0.045, 0.09, 0.92)
    draw.bar(x + 1.5, y + 1.5, max(8, (w - 3) * value), 8, 4, unit, from[1], from[2], from[3], 1, to[1], to[2], to[3], 1)
    draw.bar(x + 4, y + 3, max(0.1, (w - 8) * value), 1.6, 0.8, unit, 1, 1, 1, 0.75, 1, 1, 1, 0.75)
end

local GREEN, BLUE, BAD = { { 0.07, 0.50, 0.35 }, { 0.49, 1, 0.80 } }, { { 0.14, 0.34, 0.79 }, { 0.56, 0.86, 1 } }, { { 0.56, 0.11, 0.13 }, { 1, 0.48, 0.47 } }

local function digits(car, unit)
    local X, Y, speed = 505, 486, ('%d'):format(floor(S.v + 0.5))
    local r, g, b = pal(0.05)
    local braking = S.red > 0.5
    local kick = part(part(S.u / TOP) * 0.5 + max(0, S.acc) * 0.7 + S.flash * 0.6)
    if kick > 0.05 then -- цветной след за цифрами
        local r2, g2, b2 = pal(0.35)
        for i = 5, 1, -1 do
            local z, a, shift = 1 + i * 0.03 * kick, 0.11 * kick * (1 - i / 6.5), i * 2.2 * kick
            letters(speed, 'big', X - shift, 186 * z, 'center', function(cell, at, scale) draw.glyph(cell, at, 430 + (Y - 430) * z, scale, r, g, b, a, r, g, b, a, 0, 1, nil, true) end)
            letters(speed, 'big', X + shift, 186 * z, 'center', function(cell, at, scale) draw.glyph(cell, at, 430 + (Y - 430) * z, scale, r2, g2, b2, a, r2, g2, b2, a, 0, 1, nil, true) end)
        end
    end
    local gr, gg, gb, ga = r, g, b, 0.5 + 0.35 * S.warp
    if braking then gr, gg, gb, ga = 1, 0.24, 0.20, 0.75 end
    letters(speed, 'big', X, 186, 'center', function(cell, at, scale) draw.glyph(cell, at, Y, scale, 0.005, 0.01, 0.04, 0.9, 0.005, 0.01, 0.04, 0.9, 0, 1, 1.3) end)
    letters(speed, 'big', X, 186, 'center', function(cell, at, scale) draw.glyph(cell, at, Y, scale, gr, gg, gb, ga, gr, gg, gb, ga, 0, 1, 1, true) end)
    local br, bg, bb = mix(r, 0.8, 0.55), mix(g, 0.9, 0.55), mix(b, 1, 0.55)
    if braking then br, bg, bb = 1, 0.62, 0.58 end
    letters(speed, 'big', X, 186, 'center', function(cell, at, scale) draw.glyph(cell, at, Y, scale, 1, 1, 1, 1, br, bg, bb, 1, 390, Y) end)
    write('KM/H', 'small', X, 538, 38, 'center', 0.87, 0.91, 1)
    if car.mileage then write(('%d KM'):format(floor(car.mileage + 0.5)), 'small', 900, 551, 34, 'center', 1, 1, 1) end

    -- те же пороги, что в hud.js
    local pulse = 0.55 + 0.45 * sin(S.t * 6)
    local hp, most, fuel, tank = car.hp or 0, max(car.maxHp or 1, 1), car.fuel or 0, max(car.maxFuel or 1, 1)
    local badHp, badFuel = hp <= (most >= 4000 and 3000 or 500), car.fuel ~= nil and fuel <= 15
    local width = write(('%d'):format(floor(hp + 0.5)), 'mid', 1192, 404, 78, 'left', 1, 1, 1)
    write('HP', 'small', 1204 + width, 404, 40, 'left', 0.77, 0.82, 0.94)
    if badHp then icon('car', 1156, 377, 1, 0.47, 0.45, pulse) else icon('car', 1156, 377, 0.62, 1, 0.84, 1) end
    local color = badHp and BAD or GREEN
    bar(1130, 422, 316, part(hp / most), unit, color[1], color[2])
    if car.fuel then -- без моста страница о бензине не знает, и «0 L» было бы неправдой
        width = write(('%d'):format(floor(fuel + 0.5)), 'mid', 1192, 512, 78, 'left', 1, 1, 1)
        write('L', 'small', 1204 + width, 512, 40, 'left', 0.77, 0.82, 0.94)
        if badFuel then icon('pump', 1152, 485, 1, 0.47, 0.45, pulse) else icon('pump', 1152, 485, 0.81, 0.89, 1, 1) end
        color = badFuel and BAD or BLUE
        bar(1130, 530, 352, part(fuel / tank), unit, color[1], color[2])
    end
    dials.mode(car.mode, unit)
    if car.doors then icon('door', 820, 272, 0.35, 0.91, 0.67, 1) else icon('door', 820, 272, 0.75, 0.80, 0.92, 0.34) end
    if car.lights then icon('lamp', 900, 272, 0.56, 0.86, 1, 1) else icon('lamp', 900, 272, 0.75, 0.80, 0.92, 0.34) end
    if car.engine then icon('engine', 980, 272, 1, 0.70, 0.36, 1) else icon('engine', 980, 272, 0.75, 0.80, 0.92, 0.34) end
end

local function cluster(w, h, at, car)
    local width, k = at.w * w, part(S.u / TOP)
    local unit = width / 1800
    local shake = S.warp * S.warp
    draw.turned(at.x * w, at.y * h, 900, 390, S.bend * 0.012 + sin(S.t * 31) * shake * 0.0012, unit * (1 + S.acc * 0.012))
    draw.sheet(0, 0, 1800, 780)
    draw.flush('SPACE')
    local hr, hg, hb = pal(0.2)
    for _, o in ipairs(inside) do
        local z = 1 - fract(o.z + S.way * 0.8 + S.t * 0.006)
        local d = 0.16 + z * 2.6
        local r = (0.05 + 0.11 * o.size) / d * 390
        local x, y = 1800 * (0.5 - S.bend * 0.04) + o.x / d * 780 * 0.42, 780 * 0.47 + o.y / d * 780 * 0.42
        if r > 3 and x > -r and x < 1800 + r then
            draw.sprite(10, x, y, r * 2, r * 2, o.angle, rockCell(o.kind, o.frame + S.tumble * o.spin), 1.2, 1.2, 1.25, smooth(1, 0.88, z), 0, 0, 0,
                hr * 0.25, hg * 0.25, hb * 0.25, part(d * 0.22 - 0.05))
        end
    end
    draw.flush('SPRITE')
    draw.sheet(0, 0, 1800, 780)
    draw.flush('BODY')
    local P = S.springs
    ship(900 + S.bank * 2.2 + P.x * 0.5 + sin(S.t * 0.7) * 7 + sin(P.shake * 90) * P.shake * 11, 404 - S.acc * 16 + P.lift * 2.2 + P.up * 0.7 + sin(S.t * 1.3) * 6 + sin(S.t * 43) * S.warp * 1.4,
        610 - 55 * S.acc - 30 * k, clamp(S.bank * 0.85 + P.pitch * 34 + sin(S.t * 0.9) * 2.6, -40, 40), min(1.5, S.thrust + P.pop * 0.45), 1, 0)
    draw.flush('SPRITE')
    digits(car, unit)
    draw.flush('TEXT')
    draw.plain()
end

-- look: { size, fx, dense, seen, clear, map }. seen: насколько видно всё, clear: насколько видно эффекты.
function scene.paint(w, h, car, look)
    local at = scene.place(w, h, look.size)
    local zones = { look.map or MAP, CHAT, HUD }
    draw.const(0, w, h, S.t % 900, S.way)
    draw.const(1, part(S.u / TOP), S.warp, S.hyper, S.flash)
    draw.const(2, S.acc, S.red, S.bend, S.left)
    draw.const(3, S.right, look.fx, S.thrust, look.dense)
    draw.const(4, at.x, 1 - at.y, at.w * 0.418, at.w * w / h * 0.1495)
    for i = 1, 4 do
        local z = zones[i]
        if z then draw.const(4 + i, (z[1] + z[3]) / 2, 1 - (z[2] + z[4]) / 2, (z[3] - z[1]) / 2, (z[4] - z[2]) / 2) else draw.const(4 + i, -9, -9, 0, 0) end
    end
    draw.const(9, zones[1][5] or MAP[5], CHAT[5], HUD[5], 1)
    if look.fx > 0.01 and look.clear > 0.01 then
        draw.const(10, 1, look.seen * look.clear, 0, 0)
        local L = S.lens
        local a, b, way, side, up, front = L.across, L.over, L.way, L.right, L.up, L.front
        local function dot(x, y) return x[1] * y[1] + x[2] * y[2] + x[3] * y[3] end
        draw.const(11, dot(side, a), -dot(side, b), dot(side, way), L.turnX % 1000)
        draw.const(12, -dot(up, a), dot(up, b), -dot(up, way), 0)
        draw.const(13, dot(front, a), -dot(front, b), dot(front, way), L.focal)
        effects(w, h, at, look.fx, look.dense, zones)
    end
    draw.const(10, at.w * w * 780 / 1800, look.seen, 0, 0)
    cluster(w, h, at, car)
end

scene.reset()
return scene
