-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Машина в приборке «Зимы» и «Сакуры»: из плоского снимка делаем живую. Кузов качается отдельно от колёс, из трубы дым
-- и хлопки. Боком она не разворачивается: плоский снимок от этого выглядел некрасиво. Сами движения считает springs.lua, картинку рисует cosmo_draw.lua.
local draw = select(2, ...)
local floor, max, min, sin, cos, atan2, PI = math.floor, math.max, math.min, math.sin, math.cos, math.atan2, math.pi

local body = {}
local WHEEL = { 902 / 1024, 2 / 512, 120 / 1024, 120 / 512 }

local P, view, gx, gy, SIZE -- подвеска, снимок, где машина стоит, во сколько раз снимок меньше
local pc, ps, lift, trim = 1, 0, 0, 0

-- pitch и height: дрожь мотора и дороги, наклон и высота.
function body.set(springs, picture, x, y, size, pitch, height)
    P, view, SIZE = springs, picture, size
    local shake = P.shake * 4
    gx, gy = x + P.x + shake * sin(P.shake * 90), y + P.up
    pitch = P.pitch + pitch
    pc, ps = cos(pitch), sin(pitch)
    lift, trim = P.lift + height + shake * cos(P.shake * 70), pitch
end

-- Точка кузова: из мест снимка в места приборки.
function body.at(x, y)
    x, y = (x - 450) * SIZE, (y - view.ground) * SIZE
    return gx + x * pc - y * ps, gy + x * ps + y * pc + lift
end
local at = body.at

local function mirror(y, flat) return gy - P.up * (1 + flat) + 3 + (gy - P.up - y) * flat end -- та же точка в воде
local function spot(x, y, dx, flat)
    local X, Y = at(x, y)
    return X + dx, flat and mirror(Y, flat) or Y
end

-- Снимок целиком. what и остальное как в draw.bit; dx: сдвиг, flat: отражение в воде, во сколько раз оно ниже.
local WHOLE = { 4 / 1024, 1 / 512, 892 / 1024, 438 / 512 }
function body.skin(what, r, g, b, a, b1, b2, dx, flat)
    dx = dx or 0
    local x1, y1 = spot(4, 1, dx, flat)
    local x2, y2 = spot(896, 1, dx, flat)
    local x3, y3 = spot(4, 439, dx, flat)
    local x4, y4 = spot(896, 439, dx, flat)
    draw.patch(what, x1, y1, x2, y2, x3, y3, x4, y4, WHOLE, r, g, b, a, b1, b2)
end

-- Где середина колеса номер i.
function body.wheel(i)
    local w = view.wheels[i]
    local hop = i == 1 and P.hop[1] or i == #view.wheels and P.hop[2] or (P.hop[1] + P.hop[2]) / 2
    return gx + (w[1] - 450) * SIZE, gy + (w[2] - view.ground) * SIZE + hop
end

-- Колёса крутятся, на скорости смазываются. angle: сколько уже накрутили.
function body.wheels(angle, blur, r, g, b, a, flat)
    for i, w in ipairs(view.wheels) do
        local x, y = body.wheel(i)
        local size = w[3] * 2 * SIZE * 120 / 110.4
        if flat then
            draw.bit(25, x, mirror(y, flat), size, size * flat, 0, WHEEL, r, g, b, a, 0, 962 / 1024, 62 / 512, 60 / 1024, 0)
        else
            draw.bit(25, x, y, size, size, 0, WHEEL, r, g, b, a, min(3.4, blur + (i == 1 and P.spin * 1.6 or 0)), 962 / 1024, 62 / 512, 60 / 1024,
                angle * 79 / max(w[3], 20) % (PI * 2))
        end
    end
end

-- Откуда вылетает клуб.
local function source(from)
    if from == 'pipe' then return at(view.tail[1] + 4, view.ground - 50) end
    if from == 'hood' then return at(view.x0 + (view.x1 - view.x0) * 0.82, view.top[floor(#view.top * 0.82)] + 14) end
    local x = body.wheel(from == 'back' and 1 or #view.wheels)
    return x - 16, gy - P.up - 5
end

local KIND = { -- цвет и сила клубов, какой вид что переопределяет
    fume  = { 0.80, 0.87, 0.95, 0.8 },
    smoke = { 0.94, 0.97, 1, 0.9 },
    burn  = { 0.20, 0.21, 0.24, 4.5 },
}
-- Дым, искры и пламя из трубы. colors: свои цвета клубов.
local CLOUD = { 0, 0, 0.40, 0.30 }
function body.bits(show, colors)
    for _, b in ipairs(P.bits) do
        if #view.wheels > 0 or b.from == 'pipe' or b.from == 'hood' then
            local x, y = source(b.from)
            local u = b.age / b.life
            if b.kind == 'spark' then
                local v = math.sqrt(b.vx * b.vx + b.vy * b.vy)
                draw.bit(21, x + b.x, min(y + b.y, gy + 6), 12 + v * 0.14, b.size * 2.4, atan2(b.vy, b.vx), nil, 1, 0.72, 0.30, (1 - u * u) * show, 0)
            else
                local c = colors and colors[b.kind] or KIND[b.kind]
                CLOUD[1], CLOUD[2] = b.seed, b.seed * 7 % 1
                local size = b.size + b.grow * u ^ 0.7
                draw.bit(22, x + b.x, y + b.y - size * 0.18, size * 1.7, size, 0, CLOUD, c[1], c[2], c[3], c[4] * min(1, u * 9) * (1 - u) ^ 1.3 * show)
            end
        end
    end
end

function body.flame(show, heat, t)
    local f = max(P.pop, heat * (0.55 + 0.25 * sin(t * 47) + 0.2 * sin(t * 83)))
    if f < 0.03 then return end
    local x, y = at(view.tail[1] + 4, view.ground - 50)
    local long = 30 + 84 * f
    draw.bit(21, x - long * 0.42, y, long * 1.5, 34 + 30 * f, trim, nil, 1, 0.42, 0.10, 0.75 * f * show, 0)
    draw.bit(21, x - long * 0.3, gy + 4, long * 1.9, 22, 0, nil, 1, 0.45, 0.14, 0.32 * f * show, 0) -- отсвет на дороге
    draw.bit(21, x - long * 0.26, y, long * 0.95, 20 + 14 * f, trim, nil, 0.55, 0.75, 1, 0.75 * f * show, 0)
    draw.bit(21, x - 6, y, 36 + 20 * f, 22 + 12 * f, 0, nil, 1, 0.96, 0.88, 0.75 * f * show, 0)
end

return body
