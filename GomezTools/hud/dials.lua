-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Цифры и полоски приборок «Зима» и «Сакура»: места у них одни, цвета у каждой свои, см. DIALS в их файлах.
-- draw: cosmo_draw.lua, look: цвета. paint(car, S, unit) рисует всё в единицах приборки, 1800 x 780.
local G, draw, look = ...
local floor, max, min = math.floor, math.max, math.min
local sin = math.sin

local dials = {}
local SIZES = { big = 186, mid = 78, small = 40 } -- какого размера буквы в атласе
local BAD = { 1, 0.48, 0.47 }
local ink = look.ink
local WHITE = { 1, 1, 1 }

local function part(x) return x < 0 and 0 or x > 1 and 1 or x end
local function mix(a, b, t) return a + (b - a) * t end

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

local function dark(cell, x, y, scale, a, soft) draw.glyph(cell, x, y, scale, ink[1], ink[2], ink[3], a, ink[1], ink[2], ink[3], a, 0, 1, soft) end

local function write(text, set, x, y, size, align, c)
    letters(text, set, x, size, align, function(cell, at, scale) dark(cell, at, y, scale, 0.95, 1.5) end)
    return letters(text, set, x, size, align, function(cell, at, scale) draw.glyph(cell, at, y, scale, c[1], c[2], c[3], 1, c[1], c[2], c[3], 1, 0, 1) end)
end

local function icon(name, x, y, c, a)
    local cell = draw.glyphs.icon[name]
    dark(cell, x, y, 1, 0.9 * a, 1.4)
    draw.glyph(cell, x, y, 1, c[1], c[2], c[3], a, c[1], c[2], c[3], a, 0, 1)
end

local function bar(x, y, w, value, unit, c)
    local rim, bed = look.rim, look.bed
    draw.bar(x - 1, y - 1, w + 2, 13, 6.5, unit, rim[1], rim[2], rim[3], rim[4], rim[1], rim[2], rim[3], rim[4])
    draw.bar(x, y, w, 11, 5.5, unit, bed[1], bed[2], bed[3], 0.95, bed[1], bed[2], bed[3], 0.95)
    draw.bar(x + 1.5, y + 1.5, max(9, (w - 3) * value), 8, 4, unit, c[1] * 0.7, c[2] * 0.7, c[3] * 0.7, 1, c[1], c[2], c[3], 1)
end

-- Стиль езды плашкой над скоростью, дрифт такой же справа. Цвета одни на все приборки, чтобы узнавать их не читая.
local STYLE = { SPORT = { 1, 0.45, 0.33 }, COMFORT = { 0.50, 0.95, 0.82 }, DRIFT = { 1, 0.80, 0.36 } }
function dials.badge(text, x, y, unit)
    for char in text:gmatch('.') do if not draw.glyphs.small[char] then return end end
    local c = STYLE[text] or look.word or WHITE
    local w = letters(text, 'small', 0, 34, 'left', function() end) + 40
    draw.bar(x - w / 2 - 2, y - 2, w + 4, 44, 22, unit, c[1], c[2], c[3], 0.85, c[1], c[2], c[3], 0.85)
    draw.bar(x - w / 2, y, w, 40, 20, unit, c[1] * 0.10, c[2] * 0.10, c[3] * 0.10, 1, c[1] * 0.22, c[2] * 0.22, c[3] * 0.22, 1)
    write(text, 'small', x, y + 32, 34, 'center', c)
end
function dials.mode(mode, unit)
    if not mode then return end
    if mode.style then dials.badge(mode.style, 600, 296, unit) end
    if mode.drift then dials.badge('DRIFT', 1210, 296, unit) end
end

function dials.paint(car, S, unit)
    local X, Y, speed = 476, 480, ('%d'):format(floor(S.v + 0.5))
    local h = max(S.heat, S.red)
    local cold, hot, warm = look.glow, look.glowHot, part(h * 1.5)
    local gr, gg, gb, ga = mix(cold[1], hot[1], warm), mix(cold[2], hot[2], warm), mix(cold[3], hot[3], warm), cold[4] + 0.35 * S.wind
    letters(speed, 'big', X, 186, 'center', function(cell, at, scale) dark(cell, at, Y, scale, 0.95, 1.3) end)
    letters(speed, 'big', X, 186, 'center', function(cell, at, scale) draw.glyph(cell, at, Y, scale, gr, gg, gb, ga, gr, gg, gb, ga, 0, 1, 1, true) end)
    -- низ цифр теплеет: свой цвет, янтарь, красный
    local a, b, low, amber, red = part(h * 2), part(h * 2 - 1), look.low, look.amber, look.hot
    local r2, g2, b2 = mix(mix(low[1], amber[1], a), red[1], b), mix(mix(low[2], amber[2], a), red[2], b), mix(mix(low[3], amber[3], a), red[3], b)
    letters(speed, 'big', X, 186, 'center', function(cell, at, scale) draw.glyph(cell, at, Y, scale, 1, mix(1, 0.88, h), mix(1, 0.82, h), 1, r2, g2, b2, 1, 385, Y) end)
    write('KM/H', 'small', X, 530, 38, 'center', look.word)
    if car.mileage then
        local text = ('%d KM'):format(floor(car.mileage + 0.5))
        local plate = look.plate -- на пёстрой раме цифрам нужна своя подложка
        if plate then
            local w = 62 + #text * 17
            draw.bar(900 - w / 2, 517, w, 38, 19, unit, plate[1], plate[2], plate[3], plate[4], plate[1], plate[2], plate[3], plate[4])
        end
        write(text, 'small', 900, 547, 34, 'center', WHITE)
    end

    -- те же пороги, что в hud.js
    local pulse = 0.55 + 0.45 * sin(S.t * 6)
    local hp, most, fuel, tank = car.hp or 0, max(car.maxHp or 1, 1), car.fuel or 0, max(car.maxFuel or 1, 1)
    local badHp, badFuel = hp <= (most >= 4000 and 3000 or 500), car.fuel ~= nil and fuel <= 15
    local width = write(('%d'):format(floor(hp + 0.5)), 'mid', 1192, 402, 78, 'left', WHITE)
    write('HP', 'small', 1204 + width, 402, 40, 'left', look.mark)
    icon('car', 1156, 375, badHp and BAD or look.car, badHp and pulse or 1)
    bar(1130, 420, 316, part(hp / most), unit, badHp and BAD or look.hp)
    if car.fuel then -- без моста страница о бензине не знает, и «0 L» было бы неправдой
        width = write(('%d'):format(floor(fuel + 0.5)), 'mid', 1192, 508, 78, 'left', WHITE)
        write('L', 'small', 1204 + width, 508, 40, 'left', look.mark)
        icon('pump', 1152, 481, badFuel and BAD or look.pump, badFuel and pulse or 1)
        bar(1130, 526, 352, part(fuel / tank), unit, badFuel and BAD or look.fuel)
    end
    dials.mode(car.mode, unit)
    icon('door', 820, 270, car.doors and look.door or look.off, car.doors and 1 or 0.34)
    icon('lamp', 900, 270, car.lights and look.lamp or look.off, car.lights and 1 or 0.34)
    icon('engine', 980, 270, car.engine and look.engine or look.off, car.engine and 1 or 0.34)
end

return dials
