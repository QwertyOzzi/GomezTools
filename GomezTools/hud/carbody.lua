-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Машина в приборке «Зимы» и «Сакуры»: из плоского снимка делаем живую. Кузов качается отдельно от колёс, на повороте машина
-- разворачивается к тебе носом или кормой, из трубы дым и хлопки. Сами движения считает springs.lua, картинку рисует cosmo_draw.lua.
local draw = select(2, ...)
local floor, max, min, abs, sin, cos, atan2, PI = math.floor, math.max, math.min, math.abs, math.sin, math.cos, math.atan2, math.pi

local body = {}
local EYE, FAR = 74, 560 -- с какой высоты и издалека ли смотрим: от этого зависит, насколько ближний край крупнее
local STRIPS = 14        -- из скольких полос сложен повёрнутый кузов
local WHEEL = { 902 / 1024, 2 / 512, 120 / 1024, 120 / 512 }

local P, view, gx, gy, SIZE -- подвеска, снимок, где машина стоит, во сколько раз снимок меньше
local pc, ps, yc, ys, lift, trim = 1, 0, 1, 0, 0, 0

local function turned(x, y) -- из мест рядом с машиной на приборку, с поворотом боком
    local m = 1 / (1 - x * ys / FAR)
    return gx + x * yc * m, gy + (y + EYE) * m - EYE, m
end

-- tremble: дрожь мотора и дороги { наклон, высота }.
function body.set(springs, picture, x, y, size, pitch, height)
    P, view, SIZE = springs, picture, size
    local shake = P.shake * 5
    gx, gy = x + P.x + shake * sin(P.shake * 90), y + P.up
    pitch = P.pitch + pitch
    pc, ps, yc, ys = cos(pitch), sin(pitch), cos(P.yaw), sin(P.yaw)
    lift, trim = P.lift + height + shake * cos(P.shake * 70), pitch
end

-- Точка кузова: из мест снимка в места приборки.
function body.at(x, y)
    x, y = (x - 450) * SIZE, (y - view.ground) * SIZE
    return turned(x * pc - y * ps, x * ps + y * pc + lift)
end
local at = body.at
function body.tilt() return trim end

local function mirror(y, flat) return gy - P.up * (1 + flat) + 3 + (gy - P.up - y) * flat end -- та же точка в воде
local function spot(x, y, dx, flat)
    local X, Y = at(x, y)
    return X + dx, flat and mirror(Y, flat) or Y
end

-- Снимок целиком. what и остальное как в draw.bit; dx: сдвиг, flat: отражение в воде, во сколько раз оно ниже.
local PART = { 0, 0, 0, 0 }
function body.skin(what, r, g, b, a, b1, b2, dx, flat)
    local n = abs(P.yaw) > 0.012 and STRIPS or 1
    dx = dx or 0
    local step = 892 / n
    local ax, ay = spot(4, 1, dx, flat)
    local bx, by = spot(4, 439, dx, flat)
    PART[2], PART[4] = 1 / 512, 438 / 512
    for i = 1, n do
        local x = 4 + i * step
        local cx, cy = spot(x, 1, dx, flat)
        local ex, ey = spot(x, 439, dx, flat)
        PART[1], PART[3] = (x - step) / 1024, step / 1024
        draw.patch(what, ax, ay, cx, cy, bx, by, ex, ey, PART, r, g, b, a, b1, b2)
        ax, ay, bx, by = cx, cy, ex, ey
    end
end

-- Где колесо номер i: середина, во сколько раз крупнее из-за поворота.
function body.wheel(i)
    local w = view.wheels[i]
    local hop = i == 1 and P.hop[1] or i == #view.wheels and P.hop[2] or (P.hop[1] + P.hop[2]) / 2
    return turned((w[1] - 450) * SIZE, (w[2] - view.ground) * SIZE + hop)
end

-- Колёса крутятся, на скорости смазываются, передние поворачиваются вместе с рулём. angle: сколько уже накрутили.
function body.wheels(angle, blur, r, g, b, a, flat)
    for i, w in ipairs(view.wheels) do
        local x, y, m = body.wheel(i)
        local size = w[3] * 2 * SIZE * 120 / 110.4 * m
        local wide = i == #view.wheels and #view.wheels > 1 and cos(P.yaw * 1.8) or yc
        if flat then
            draw.bit(25, x, mirror(y, flat), size * wide, size * flat, 0, WHEEL, r, g, b, a, 0, 962 / 1024, 62 / 512, 60 / 1024, 0)
        else
            draw.bit(25, x, y, size * wide, size, 0, WHEEL, r, g, b, a, min(3.4, blur + (i == 1 and P.spin * 1.6 or 0)), 962 / 1024, 62 / 512, 60 / 1024,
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
    fume  = { 0.80, 0.87, 0.95, 1.1 },
    smoke = { 0.94, 0.97, 1, 1.25 },
    burn  = { 0.20, 0.21, 0.24, 6 },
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
    local long = 34 + 120 * f
    draw.bit(21, x - long * 0.42, y, long * 1.5, 34 + 30 * f, trim, nil, 1, 0.42, 0.10, f * show, 0)
    draw.bit(21, x - long * 0.3, gy + 4, long * 1.9, 22, 0, nil, 1, 0.45, 0.14, 0.45 * f * show, 0) -- отсвет на дороге
    draw.bit(21, x - long * 0.26, y, long * 0.95, 20 + 14 * f, trim, nil, 0.55, 0.75, 1, f * show, 0)
    draw.bit(21, x - 6, y, 36 + 20 * f, 22 + 12 * f, 0, nil, 1, 0.96, 0.88, f * show, 0)
end

return body
