-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Рамки окон HUD, нарисованные самим меню: для предпросмотра и карточек выбора.
-- Узор и размеры те же, что в hud\cef\widgets.js. Там он собран из SVG, здесь из отрезков
-- и многоугольников. Координаты в точках CSS, k переводит их в пиксели экрана.
local G = ...
local ui, theme = G.ui, G.theme
local ffi = require 'ffi'
local raw = require 'mimgui'
local Vec2 = raw.ImVec2
local floor, max, min, sin, cos, pi = math.floor, math.max, math.min, math.sin, math.cos, math.pi

local PAD   = 8   -- на столько слой рамки выходит за окно
local L     = 4.6 -- место линии внутри этой полосы
local WIDTH = 1.5 -- толщина линии

local frames = {}

-- Цвет рамки по теме. У «Неона» он не совпадает с цветом меню, так задумано в HUD.
local MAIN = { neon = 0x00F0FF }
function frames.color(id) return MAIN[id] or (theme.byName(id) or theme.byName('amethyst')).rgb end

------------------------------------------------------------------------ кисть

local P = {}
P.__index = P

local points = ffi.new('ImVec2[?]', 40)

-- mx, my: считать от правого и от нижнего края. Так один угол превращается в четыре.
function P:at(x, y, mx, my)
    return Vec2(self.x + (mx and self.w - x or x) * self.k, self.y + (my and self.h - y or y) * self.k)
end

function P:color(alpha) return theme.u32(self.rgb, (alpha or 1) * self.alpha) end

function P:line(x1, y1, x2, y2, mx, my, alpha, width)
    local a, b = self:at(x1, y1, mx, my), self:at(x2, y2, mx, my)
    self.list:AddLine(a, b, self:color(alpha), (width or WIDTH) * self.k)
end

-- Главная линия: со свечением.
function P:beam(x1, y1, x2, y2, mx, my)
    if self.glow > 0 then
        local a, b = self:at(x1, y1, mx, my), self:at(x2, y2, mx, my)
        for i = 3, 1, -1 do self.list:AddLine(a, b, self:color(0.10 * self.glow), (WIDTH + i * 3 * self.glow) * self.k) end
    end
    self:line(x1, y1, x2, y2, mx, my)
end

-- Выпуклый многоугольник { x1, y1, x2, y2, ... }, сдвинутый на ox, oy.
function P:poly(list, ox, oy, mx, my, alpha)
    local count = #list / 2
    for i = 0, count - 1 do points[i] = self:at(list[i * 2 + 1] + ox, list[i * 2 + 2] + oy, mx, my) end
    -- сглаживание ImGui ждёт обход по часовой стрелке, а в зеркале он обратный
    local area = 0
    for i = 0, count - 1 do
        local a, b = points[i], points[(i + 1) % count]
        area = area + a.x * b.y - b.x * a.y
    end
    if area < 0 then
        for i = 0, floor(count / 2) - 1 do
            local a, b = points[i], points[count - 1 - i]
            local ax, ay, bx, by = a.x, a.y, b.x, b.y
            points[i], points[count - 1 - i] = Vec2(bx, by), Vec2(ax, ay)
        end
    end
    self.list:AddConvexPolyFilled(points, count, self:color(alpha))
end

function P:path(list, closed, mx, my, width, alpha)
    local count = #list / 2
    for i = 0, count - 1 do points[i] = self:at(list[i * 2 + 1], list[i * 2 + 2], mx, my) end
    self.list:AddPolyline(points, count, self:color(alpha), closed, (width or WIDTH) * self.k)
end

-- Искра: четыре луча разной длины с тонкой талией.
function P:spark(cx, cy, up, right, down, left, waist, mx, my, alpha)
    local tips = { { 0, -up }, { right, 0 }, { 0, down }, { -left, 0 } }
    local bends = { { waist, -waist }, { waist, waist }, { -waist, waist }, { -waist, -waist } }
    for i = 1, 4 do
        local a, c, b = tips[i], bends[i], tips[i % 4 + 1]
        local px, py = a[1], a[2]
        for step = 1, 5 do
            local t = step / 5
            local x = (1 - t) * (1 - t) * a[1] + 2 * t * (1 - t) * c[1] + t * t * b[1]
            local y = (1 - t) * (1 - t) * a[2] + 2 * t * (1 - t) * c[2] + t * t * b[2]
            self:poly({ 0, 0, px, py, x, y }, cx, cy, mx, my, alpha)
            px, py = x, y
        end
    end
end

function P:flake(cx, cy, r)
    for i = 0, 5 do
        local a = pi / 3 * i - pi / 2
        local x, y = cx + cos(a) * r, cy + sin(a) * r
        self:line(cx, cy, x, y, false, false, 1, 1.1)
        local mx, my = cx + cos(a) * r * 0.55, cy + sin(a) * r * 0.55
        for _, turn in ipairs { 0.75, -0.75 } do
            self:line(mx, my, mx + cos(a + turn) * r * 0.3, my + sin(a + turn) * r * 0.3, false, false, 1, 1.1)
        end
    end
end

-- Сколько целых плиток узора ложится на отрезок и какой они длины (mask-repeat: round).
local function tiles(length, size)
    local count = max(1, floor(length / size + 0.5))
    return count, length / count
end

-- Блик, бегущий по отрезку: center от 0 до 1, half половина ширины в долях.
function P:shine(x1, x2, y, center, half, my, rgb, alpha)
    if alpha <= 0 then return end
    local wide = x2 - x1
    local c, h = x1 + wide * center, wide * half
    local edge, full = theme.u32(rgb, 0), theme.u32(rgb, alpha * self.alpha)
    for _, side in ipairs { { c - h, c, edge, full }, { c, c + h, full, edge } } do
        local a, b = max(x1, min(side[1], x2)), max(x1, min(side[2], x2))
        if b > a then
            local p, q = self:at(a, y - 1.2, false, my), self:at(b, y + 1.2, false, my)
            self.list:AddRectFilledMultiColor(Vec2(p.x, min(p.y, q.y)), Vec2(q.x, max(p.y, q.y)), side[3], side[4], side[4], side[3])
        end
    end
end

-- Мерцание искры раз в несколько секунд.
local FLICKER = { { 0, 1 }, { 0.86, 1 }, { 0.88, 0.2 }, { 0.90, 0.9 }, { 0.92, 0.35 }, { 0.95, 1 }, { 1, 1 } }
function P:flicker(shift, period)
    if not self.anim then return 1 end
    local t = (self.now + shift) % period / period
    for i = 2, #FLICKER do
        local a, b = FLICKER[i - 1], FLICKER[i]
        if t <= b[1] then return a[2] + (b[2] - a[2]) * (t - a[1]) / (b[1] - a[1]) end
    end
    return 1
end

------------------------------------------------------------------------ узоры

local draw = {}

function draw.tactical(p)
    local C, W, H = 18, p.w, p.h
    for corner = 0, 3 do
        local mx, my = corner % 2 == 1, corner >= 2
        p:beam(L, 16, L, L, mx, my)
        p:beam(L, L, 16, L, mx, my)
        p:line(16, L - 2, 16, L + 2, mx, my)
        p:line(L - 2, 16, L + 2, 16, mx, my)
    end
    for side = 0, 1 do
        local far = side == 1
        p:line(C, L, W - C, L, false, far, 0.35)
        local count, step = tiles(W - 2 * C, 48)
        for i = 0, count * 4 - 1 do
            local x = C + (i + 0.5) * step / 4
            p:line(x, L - (i % 4 == 1 and 3.2 or 1.8), x, L, false, far)
        end
        p:line(L, C, L, H - C, far, false, 0.35)
        count, step = tiles(H - 2 * C, 30)
        for i = 0, count - 1 do
            local y = C + (i + 0.5) * step
            p:line(L - 1.8, y, L, y, far)
        end
    end
    local cx, cy = W - 4.5, H / 2 -- прицел на правой линии
    p.list:AddCircle(p:at(cx, cy), 2.5 * p.k, p:color(), 16, WIDTH * p.k)
    for _, s in ipairs { -1, 1 } do
        p:line(cx, cy + 3.1 * s, cx, cy + 4.8 * s)
        p:line(cx + 3.1 * s, cy, cx + 4.8 * s, cy)
    end
    if p.anim then
        local t = p.now % 5 / 5
        local alpha = t < 0.03 and t / 0.03 or t < 0.24 and 1 or max(0, (0.27 - t) / 0.03)
        p:shine(C, W - C, L, min(1, t / 0.24), 0.08, false, p.rgb, alpha)
    end
end

local THORNS = { { 10.5, 4.4, -1, 1.6 }, { 14, 2.6, 1, 1 }, { 17.8, 3.4, -1, 1.3 }, { 21.6, 2, 1, 0.8 }, { 25.2, 2.3, -1, 0.9 } }
function draw.alt(p)
    local C, W, H = 30, p.w, p.h
    p:beam(C, L, W - C, L)
    p:beam(L, C, L, H - C)
    p:beam(L, C, L, H - C, true)
    for corner = 0, 3 do
        local mx, my = corner % 2 == 1, corner >= 2
        p:beam(L, C, L, L + 3.4, mx, my)
        p:beam(L + 3.4, L, C, L, mx, my)
        for _, t in ipairs(THORNS) do
            p:poly({ t[1] - 1, L, t[1] + t[4], L + t[3] * t[2], t[1] + 1, L }, 0, 0, mx, my)
            p:poly({ L, t[1] - 1, L + t[3] * t[2], t[1] + t[4], L, t[1] + 1 }, 0, 0, mx, my)
        end
    end
    -- цепь снизу: плоские звенья через одно с повёрнутыми ребром
    local from, count, step = C - 4, tiles(W - 2 * (C - 4), 12)
    for i = 0, count do
        local ring = {}
        for a = 0, 11 do
            ring[a * 2 + 1] = from + i * step + cos(a * pi / 6) * 3.5
            ring[a * 2 + 2] = L + sin(a * pi / 6) * 2.1
        end
        p:path(ring, true, false, true)
        if i < count then
            local x = from + (i + 0.5) * step
            p:line(x - 3.7, L, x + 3.7, L, false, true)
        end
    end
    -- крестик сверху посередине
    local cx, cy = W / 2 - 5, L - 11.5
    p:poly({ 5, 0, 5.8, 1.9, 5.8, 12.6, 5, 15, 4.2, 12.6, 4.2, 1.9 }, cx, cy)
    p:poly({ 0, 4.5, 1.7, 3.7, 8.3, 3.7, 10, 4.5, 8.3, 5.3, 1.7, 5.3 }, cx, cy)
    for corner, shift in ipairs { 0, 2.1, 4.4, 5.6 } do
        p:spark(L, L, 12.5, 6, 7, 8.5, 0.75, corner % 2 == 0, corner > 2, p:flicker(shift, 7))
    end
    p:spark(44.5, 1.5, 5.5, 3, 5, 3, 0.5, true, false, p:flicker(3.3, 9))
end

local ICE = { { 12, 12, 1.9 }, { 30, 4, 1.2 }, { 66, 15, 2.2 }, { 92, 6.5, 1.5 }, { 113, 3.5, 1.1 } }
function draw.winter(p)
    local C, W, H = 22, p.w, p.h
    p:beam(C, L, W - C, L)
    p:beam(C, L, W - C, L, false, true)
    p:beam(L, C, L, H - C)
    p:beam(L, C, L, H - C, true)
    for corner = 0, 3 do
        local mx, my = corner % 2 == 1, corner >= 2
        p:beam(L, 21, L, 11, mx, my)
        p:beam(11, L, 21, L, mx, my)
        local crystal = { 0.9, 10.6, 2.9, 2.9, 10.6, 0.9, 8.2, 5.2, 5.2, 8.2 }
        p:poly(crystal, 0, 0, mx, my, 0.28)
        p:path(crystal, true, mx, my, 1.2)
        p:line(2.9, 2.9, 8.2, 5.2, mx, my, 1, 1.1)
        p:line(2.9, 2.9, 5.2, 8.2, mx, my, 1, 1.1)
        p:path({ 10.6, 0.9, 14.6, 3.2, 11, L }, false, mx, my, 1.1)
        p:path({ 0.9, 10.6, 3.2, 14.6, L, 11 }, false, mx, my, 1.1)
    end
    -- иней сверху и по бокам
    local count, step = tiles(W - 2 * C, 18)
    for i = 0, count - 1 do
        local x, s = C + i * step, step / 18
        p:poly({ 3.4 * s, L, 4.4 * s, 1.6, 5.4 * s, L }, x, 0, false, false, 0.7)
        p:poly({ 11.6 * s, L, 12.2 * s, 2.9, 12.8 * s, L }, x, 0, false, false, 0.7)
        p:poly({ 15.2 * s, L, 15.6 * s, 3.6, 16 * s, L }, x, 0, false, false, 0.7)
    end
    count, step = tiles(H - 2 * C, 20)
    for i = 0, count - 1 do
        local y, s = C + i * step, step / 20
        for side = 0, 1 do
            p:poly({ L, 6 * s, 1.9, 7 * s, L, 8 * s }, 0, y, side == 1, false, 0.7)
            p.list:AddCircleFilled(p:at(1.9, y + 15 * s, side == 1), 0.7 * p.k, p:color(), 8)
        end
    end
    -- сосульки
    local from = C - 2
    count, step = tiles(W - 2 * from, 128)
    for i = 0, count - 1 do
        for _, ice in ipairs(ICE) do
            local x, s = from + i * step + ice[1] * step / 128, step / 128
            local shape = { -ice[3] * s, 0, 0, ice[2], ice[3] * s, 0 }
            p:poly(shape, x, H - L, false, false, 0.55)
            p:line(x - ice[3] * s, H - L, x, H - L + ice[2], false, false, 0.9, 0.9)
            p:line(x + ice[3] * s, H - L, x, H - L + ice[2], false, false, 0.9, 0.9)
        end
    end
    p:flake(W - 38, 2, 5)
    p:flake(1, H * 0.46 + 4, 3.2)
    if p.anim then
        local t = p.now % 6 / 6
        if t > 0.7 and t < 0.95 then
            local alpha = t < 0.73 and (t - 0.7) / 0.03 * 0.9 or t < 0.92 and 0.9 or (0.95 - t) / 0.03 * 0.9
            local at = -0.1 + 1.2 * min(1, (t - 0.7) / 0.22)
            p:shine(C, W - C, L, at, 0.1, false, 0xFFFFFF, alpha)
            p:shine(C, W - C, L, at, 0.1, true, 0xFFFFFF, alpha)
        end
    end
end

-- Рамка вокруг прямоугольника x, y, w, h.
-- o: k пикселей в точке CSS, rgb, glow от 0 до 1, anim, alpha.
function frames.draw(style, x, y, w, h, o)
    if not draw[style] then return end -- «Без рамок»
    draw[style](setmetatable({
        list = ui.list(), k = o.k, rgb = o.rgb, glow = o.glow or 0, anim = o.anim, alpha = o.alpha or 1, now = os.clock(),
        x = x - PAD * o.k, y = y - PAD * o.k, w = w / o.k + 2 * PAD, h = h / o.k + 2 * PAD,
    }, P))
end

return frames
