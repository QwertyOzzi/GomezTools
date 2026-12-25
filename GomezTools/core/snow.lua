-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Снег на верхнем краю меню. Падает, пока меню открыто, ложится сугробом, а с сугробом можно играть:
-- катать комки, ставить снеговика, кидаться, сметать снег с края. Меню закрыто: не считается ничего.
-- Где что лежит: x вправо от левого края окна, y вверх от верхнего. Размеры в единицах меню,
-- то есть в пикселях при размере 100%.
local G = ...
local ffi = require 'ffi'
local raw = require 'mimgui'
local U, ui, theme = G.util, G.ui, G.theme
local Vec2 = raw.ImVec2
local abs, floor, ceil, sqrt, exp = math.abs, math.floor, math.ceil, math.sqrt, math.exp
local sin, cos, atan2, pi = math.sin, math.cos, math.atan2, math.pi
local min, max, random, clamp = math.min, math.max, math.random, U.clamp

local snow = {}

local COLUMN = 3       -- ширина столбика, из которых сложен сугроб
local THIN   = 1.3     -- сколько снега остаётся после комка
local STEEP  = 0.85    -- круче этого снег осыпается
local PACK   = 0.36    -- в комке снег плотнее, чем в сугробе
local BIG    = 34      -- примерно до такого радиуса растёт комок
local FALL   = 1500    -- тяжесть, единиц в секунду за секунду
local FILL   = 0.42    -- на столько за секунду нарастает сугроб
local THAW   = 0.03    -- а лишнее так тает, иначе за час открытого меню намело бы гору
local SPLAT  = 760     -- с такой скорости комок о сугроб разбивается
local HIT    = 520     -- с такой скорости комок сбивает другой комок
local MELT   = 0.26    -- за столько секунд снеговик оседает в кучу
local BALLS, CRUMBS = 9, 170

local LIGHT, SHADE = 0xECEEF1, 0xBFC7D2

---------------------------------------------------------------------- сугроб

local MOST = 420
local high = ffi.new('double[?]', MOST) -- высота снега
local goal = ffi.new('double[?]', MOST) -- до какой высоты он нарастает сам
local hang = ffi.new('double[?]', MOST) -- насколько свисает с края, доля
local dark = ffi.new('double[?]', MOST) -- тень на скате
local count, gap, width = 0, COLUMN, 0
local balls, crumbs, heaps, flakes, grain = {}, {}, {}, {}, {}
local hold, over          -- что в руке и что под курсором
local clock = 0

local function lay(wide)
    width, count = wide, min(MOST, floor(wide / COLUMN + 0.5) + 1)
    gap = wide / (count - 1)
    local a, b, c, d = random() * 6, random() * 6, random() * 6, random() * 6
    for i = 0, count - 1 do
        local x = i * gap
        goal[i] = 12.5 + 2.6 * sin(x / 88 + a) + 1.6 * sin(x / 41 + b) + 0.6 * sin(x / 19 + c)
        hang[i] = 0.58 + 0.27 * sin(x / 67 + d) + 0.15 * sin(x / 31 + a)
        high[i], dark[i] = goal[i], 0
    end
    balls, crumbs, heaps, hold, over = {}, {}, {}, nil, nil
    grain = {}
    for i = 1, 460 do grain[i] = { x = random() * wide, at = random(), size = 0.4 + random() * 0.4, ink = random() } end
end

-- Холмик: area площадь, half половина ширины.
local function pile(x, area, half)
    for i = max(0, ceil((x - half) / gap)), min(count - 1, floor((x + half) / gap)) do
        local c = cos((i * gap - x) / half * pi / 2)
        high[i] = high[i] + area / half * c * c
    end
end

local function weather(dt) -- сугроб сам приходит к своему обычному виду
    for i = 0, count - 1 do
        if high[i] < goal[i] then high[i] = min(goal[i], high[i] + FILL * dt) else high[i] = max(goal[i], high[i] - THAW * dt) end
    end
end

local function settle(dt)
    weather(dt)
    local limit = STEEP * gap
    for _ = 1, 3 do
        for i = 0, count - 2 do
            local extra = high[i] - high[i + 1]
            if extra > limit then
                extra = (extra - limit) * 0.3
                high[i], high[i + 1] = high[i] - extra, high[i + 1] + extra
            elseif extra < -limit then
                extra = (-extra - limit) * 0.3
                high[i], high[i + 1] = high[i] + extra, high[i + 1] - extra
            end
        end
    end
    -- острые края скруглятся сами
    local before = high[0]
    for i = 1, count - 2 do
        local now = high[i]
        local bend = (before + high[i + 1]) / 2 - now
        if abs(bend) > 0.12 then high[i] = now + bend * min(1, dt * 9) end
        before = now
    end
end

-- Снег не может лежать внутри комка. Возвращает, сколько его там было.
local function carve(ball)
    local x, y, r, got = ball.x, ball.y, ball.r, 0
    for i = max(0, ceil((x - r) / gap)), min(count - 1, floor((x + r) / gap)) do
        local dx = i * gap - x
        local low = max(THIN, y - sqrt(r * r - dx * dx))
        if high[i] > low then
            got = got + (high[i] - low) * gap
            high[i] = low
        end
    end
    return got
end

-- На какой высоте комок лежит в этом месте и где касается снега. Мимо сугроба: nil.
local function support(x, r)
    local best, at
    for i = max(0, ceil((x - r) / gap)), min(count - 1, floor((x + r) / gap)) do
        local dx = i * gap - x
        local y = high[i] + sqrt(r * r - dx * dx)
        if not best or y > best then best, at = y, i * gap end
    end
    return best, at
end

---------------------------------------------------------------------- крошки

local function crumb(x, y, vx, vy, r)
    if #crumbs >= CRUMBS then table.remove(crumbs, 1) end
    crumbs[#crumbs + 1] = { x = x, y = y, vx = vx, vy = vy, r = r, turn = random() * 6, spin = random() * 12 - 6 }
end

-- Комок разлетается: крошки берутся со всей его площади и летят от удара.
local function burst(ball, vx, vy)
    for _ = 1, clamp(floor(ball.r * 1.3), 9, 34) do
        local a, part = random() * 2 * pi, sqrt(random())
        local push = 60 + random() * 190
        crumb(ball.x + cos(a) * part * ball.r, ball.y + sin(a) * part * ball.r,
            vx * (0.15 + random() * 0.3) + cos(a) * push, vy * 0.2 + sin(a) * push + 70, 0.9 + random() * random() * 3)
    end
end

---------------------------------------------------------------------- комки

-- Кто на ком стоит: root самый нижний, tower все снизу вверх. Счётчики на случай ошибки: игра не должна зависнуть.
local function root(ball)
    for _ = 1, BALLS + 3 do if not ball.base then break end ball = ball.base end
    return ball
end
local function tower(ball)
    local list = { ball }
    while list[#list].top and #list < BALLS + 3 do list[#list + 1] = list[#list].top end
    return list
end
local function radius(area) return sqrt(area / pi) end

local function remove(ball)
    for i, one in ipairs(balls) do if one == ball then table.remove(balls, i) break end end
    if ball.base then ball.base.top = nil end
    if ball.top then ball.top.base = nil end
    ball.base, ball.top, ball.gone = nil, nil, true
    if hold and hold.ball == ball then hold.ball = nil end
end

-- Всё, что стоит на этом комке, вместе с ним оседает в кучу.
local function crumble(ball)
    ball = root(ball)
    local x, area, top = ball.x, 0, ball
    for _, one in ipairs(tower(ball)) do
        one.melt, one.from = 0, one.y
        area = area + pi * one.r * one.r
        top = one
    end
    heaps[#heaps + 1] = { x = x, area = area * 1.05, half = sqrt(area) * 1.25, t = 0 }
    for i = 1, 18 do
        local side = i % 2 * 2 - 1
        crumb(x + side * (6 + random() * 14), top.from * (0.3 + random() * 0.7), side * (70 + random() * 230), 60 + random() * 200,
            0.9 + random() * 2.2)
    end
end

local function grown(ball, got)
    ball.area = ball.area + got * PACK * max(0, 1 - (ball.r / BIG) ^ 3)
end

-- Рука зачерпнула снег из сугроба.
local function scoop(x)
    local got, half = 0, 8
    for i = max(0, ceil((x - half) / gap)), min(count - 1, floor((x + half) / gap)) do
        local take = max(0, high[i] - THIN) * cos((i * gap - x) / half * pi / 2)
        high[i] = high[i] - take
        got = got + take * gap
    end
    if #balls >= BALLS then -- самый старый одиночный комок вернётся в сугроб
        for _, old in ipairs(balls) do if not old.base and not old.top and not old.melt then crumble(old) break end end
    end
    local ball = { x = x, y = THIN + 3, r = 3, area = max(40, got * PACK), vx = 0, vy = 0, turn = random() * 6,
        a = random() * 6, b = random() * 6, c = random() * 6 }
    balls[#balls + 1] = ball
    for _ = 1, 4 do crumb(x + random() * 10 - 5, high[floor(x / gap)] + 4, random() * 120 - 60, 60 + random() * 90, 0.8 + random()) end
    return ball
end

-- a лёг на b. Большой на маленьком не устоит, и выше трёх не построить.
local function sit(a, b)
    a.base, b.top, a.vx, a.vy = b, a, 0, 0
    local low = root(b)
    local all = tower(low)
    if a.r > b.r * 1.12 or #all > 3 then low.doom = 0.2 else all[#all].born = clock end
end

local function smash(a, b)
    local vx, vy = a.vx, a.vy
    remove(a)
    burst(a, vx, vy)
    if a.r < b.r * 0.5 then root(b).shake = clock return end -- мелкий только встряхнёт
    for _, one in ipairs(tower(b)) do
        remove(one)
        burst(one, vx, vy)
    end
end

-- Встреча с другими комками. Вернёт true, если этот комок уже не летит.
local function meet(a, held)
    for i = #balls, 1, -1 do
        local b = balls[i]
        if b and not b.melt and root(b) ~= a then -- своего снеговика не трогаем, иначе он встанет сам на себя
            local dx, dy, need = a.x - b.x, a.y - b.y, (a.r + b.r) * 0.92
            local far = sqrt(dx * dx + dy * dy) + 1e-6
            if far < need then
                local vx, vy = a.vx - b.vx, a.vy - b.vy
                if not held and vx * vx + vy * vy > HIT * HIT then smash(a, b) return true end
                if not held and dy > 0 and abs(dx) < need * 0.55 and not b.top and not (hold and hold.ball == b) then
                    sit(a, b)
                    return true
                end
                local push = (need - far) * (dx < 0 and -1 or 1)
                if b.base or b.top then
                    a.x, a.vx = a.x + push, -a.vx * 0.2
                    if held and abs(hold.x + hold.dx - a.x) > a.r * 1.1 then crumble(b) end -- продавили насквозь
                elseif held then
                    b.x, b.vx = b.x - push, a.vx * 0.9
                else
                    a.x, b.x = a.x + push / 2, b.x - push / 2
                    a.vx, b.vx = b.vx * 0.7, a.vx * 0.7
                end
            end
        end
    end
end

local function free(ball, dt, bottom)
    ball.vy = ball.vy - FALL * dt
    ball.x, ball.y = ball.x + ball.vx * dt, ball.y + ball.vy * dt
    if meet(ball) then return end
    local rest, at = support(ball.x, ball.r)
    if rest and ball.y <= rest then
        local hit = -ball.vy
        if hit > SPLAT and not ball.top then
            burst(ball, ball.vx, 0)
            crumble(ball)
            return
        end
        ball.y = rest
        ball.vy = hit > 150 and hit * 0.2 or 0
        if hit > 60 then
            ball.y = rest - min(ball.r * 0.12, hit * 0.01)
            carve(ball)
        end
        local lean = (ball.x - at) / ball.r
        local calm = abs(lean) < 0.14
        if ball.top then ball.vx = 0 else ball.vx = (ball.vx + (calm and 0 or lean * 1100 * dt)) * exp(-dt * (calm and 7 or 1.4)) end
        ball.turn = ball.turn + ball.vx * dt / ball.r
    else
        ball.turn = ball.turn + ball.vx * dt / ball.r * 0.5
    end
    if ball.y < bottom then remove(ball) end
end

-- Комок в руке идёт за курсором. По снегу он катится и растёт, поднять его тоже можно.
local function follow(ball, dt)
    local x, y = hold.x + hold.dx, hold.y + hold.dy
    local on = x > -ball.r * 0.4 and x < width + ball.r * 0.4
    local low = THIN + ball.r
    if on then y = max(y, low) end
    -- поднесли сверху к другому комку: встаёт ровно на него, отпустишь, и останется там
    local b = hold.on
    if not b and ball.vx * ball.vx + ball.vy * ball.vy < 490000 then
        for _, one in ipairs(balls) do
            local need = (ball.r + one.r) * 0.84
            if one ~= ball and not one.melt and not one.top and abs(x - one.x) < need * 0.55
                and y > one.y + need * 0.3 and y < one.y + need + 12 then b = one end
        end
    end
    if b then
        local need = (ball.r + b.r) * 0.84
        if b.gone or b.melt or b.top or abs(x - b.x) > need * 0.75 or y > b.y + need + 18 or y < b.y then b = nil else x, y = b.x, b.y + need end
    end
    hold.on = b
    local k = 1 - exp(-dt * (y > low + 1 and 26 or 18))
    local dx, dy = (x - ball.x) * k, (y - ball.y) * k
    local step = max(abs(dx), abs(dy))
    local limit = 2600 * dt
    if step > limit then dx, dy = dx * limit / step, dy * limit / step end
    local parts = max(1, ceil(abs(dx) / 3))
    local got = 0
    for _ = 1, parts do
        ball.x, ball.y = ball.x + dx / parts, ball.y + dy / parts
        if on and ball.y < THIN + ball.r then ball.y = THIN + ball.r end
        local taken = carve(ball)
        if taken > 0 then grown(ball, taken) got = got + taken end
    end
    if on and ball.y < THIN + ball.r + 2 then ball.turn = ball.turn + dx / ball.r end
    if dt > 0 then
        local soft = 1 - exp(-dt * 24)
        ball.vx, ball.vy = ball.vx + (dx / dt - ball.vx) * soft, ball.vy + (dy / dt - ball.vy) * soft
    end
    ball.dust = (ball.dust or 0) + got
    if ball.dust > 90 then
        ball.dust = 0
        local side = dx < 0 and -1 or 1
        crumb(ball.x + side * ball.r * 0.9, ball.y + random() * ball.r * 0.4, side * (40 + random() * 120), 80 + random() * 130, 0.8 + random() * 1.5)
    end
    if not hold.on then meet(ball, true) end
end

local function release()
    local ball = hold.ball
    if ball and hold.on and not hold.on.gone and not hold.on.melt and not hold.on.top then
        sit(ball, hold.on)
    elseif ball then
        local speed = sqrt(ball.vx * ball.vx + ball.vy * ball.vy)
        if speed > 2200 then ball.vx, ball.vy = ball.vx * 2200 / speed, ball.vy * 2200 / speed end
    end
    hold = nil
end

---------------------------------------------------------------------- мышь

local function under(x, y)
    for i = #balls, 1, -1 do
        local ball = balls[i]
        local dx, dy = x - ball.x, y - ball.y
        if not ball.melt and dx * dx + dy * dy < (ball.r + 2) ^ 2 then return ball end
    end
    if x > 0 and x < width then
        local i = floor(x / gap + 0.5)
        if high[i] > 2.8 and y < high[i] + 2 and y > -5 then return 'drift' end
    end
end

-- foreign: под курсором чужое окно, например остров OBS поверх снега.
local function mouse(x, y, foreign)
    if hold then
        hold.x, hold.y = x, y
        if hold.stack then
            if (x - hold.fromX) ^ 2 + (y - hold.fromY) ^ 2 > 80 then
                if not hold.stack.gone and not hold.stack.melt then crumble(hold.stack) end
                hold.stack = nil
            end
        end
        if not raw.IsMouseDown(0) then release() end
    else
        local busy = raw.IsMouseDown(0) and not raw.IsMouseClicked(0) or raw.IsAnyItemActive() and not snow.pressed
        over = not busy and not foreign and under(x, y) or nil
        if over and raw.IsMouseClicked(0) then
            hold = { x = x, y = y, dx = 0, dy = 0 }
            if over == 'drift' then
                hold.ball = scoop(x)
            elseif over.top then
                hold.stack, hold.fromX, hold.fromY = over, x, y
            else
                hold.ball, hold.dx, hold.dy = over, over.x - x, over.y - y
                if over.base then over.base.top, over.base = nil, nil end
                over.born, over.vx, over.vy = nil, 0, 0
                for i, ball in ipairs(balls) do if ball == over then table.remove(balls, i) balls[#balls + 1] = ball break end end
            end
        end
    end
    if hold or over then
        raw.CaptureMouseFromApp(true)  -- щелчок по снегу не должен уйти в игру
        raw.SetMouseCursor(raw.MouseCursor.None)
    end
end

-- «Зимой» проверяем раз в минуту: месяц чаще не сменится.
local season, seen = false, -1
function snow.on()
    local when = theme.config.snow
    if when ~= 'winter' then return when == 'always' end
    local minute = floor(os.time() / 60)
    if minute ~= seen then
        local month = tonumber(os.date '%m')
        season, seen = month == 12 or month < 3, minute
    end
    return season
end

-- Зовётся первым внутри окна меню: снег свисает на шапку, и щелчок по нему не должен попасть во вкладку.
function snow.block()
    snow.pressed = false
    snow.inside = raw.IsWindowHovered(raw.HoveredFlags.RootAndChildWindows + raw.HoveredFlags.AllowWhenBlockedByActiveItem)
    if not (hold or over) or not snow.on() then return end
    local at = raw.GetIO().MousePos
    ui.zone('##snow', at.x - 14, at.y - 14, 28, 28)
    snow.pressed = raw.IsItemActive()
end

---------------------------------------------------------------------- рисование

local tones, tonesFor = {}, -1
local function shades()
    if tonesFor == theme.alpha then return end
    tonesFor = theme.alpha
    for i = 0, 32 do tones[i] = theme.u32(theme.mix(LIGHT, SHADE, i / 32)) end
end
local function tone(k) return tones[floor(clamp(k, 0, 1) * 32 + 0.5)] end
local function clear(color) return color % 16777216 end -- тот же цвет, но прозрачный

local OVER, ROUND = 2.5, 13 -- снег чуть шире окна, концы скруглены
local function drift(list, X, Y, S)
    local spots = #grain
    local vertices, indices = count * 6 + spots * 4, (count - 1) * 24 + spots * 6
    list:PrimReserve(indices, vertices)
    local v, id, first, uv = list._VtxWritePtr, list._IdxWritePtr, list._VtxCurrentIdx, raw.GetFontTexUvWhitePixel()
    local ux, uy, n = uv.x, uv.y, 0
    local black, none = theme.u32('black', 0.24), theme.u32('black', 0)
    local stretch = (width + 2 * OVER) / width
    local function put(x, y, color)
        local p = v[n]
        p.pos.x, p.pos.y, p.uv.x, p.uv.y, p.col = x, y, ux, uy, color
        n = n + 1
    end
    for i = 0, count - 1 do
        local x = i * gap
        local edge = min(x, width - x) / ROUND
        local cap = edge < 1 and sqrt(max(0, 1 - (1 - edge) ^ 2)) or 1
        local h = high[i]
        local before, after = high[max(0, i - 2)], high[min(count - 1, i + 2)]
        local slope = (after - before) / (4 * gap)
        dark[i] = dark[i] + (clamp(-slope * 1.5 - 0.04, 0, 1) - dark[i]) * 0.25
        local px, base = X + (x * stretch - OVER) * S, Y + (1 - cap) * 4 * S
        local top = base - h * cap * S
        local low = base + (0.4 + min(h, 13) * 0.42 * hang[i]) * cap * S
        local soft = 0.5 * min(3, sqrt(1 + slope * slope))
        local ahead = max(dark[min(count - 1, i + 3)], dark[min(count - 1, i + 6)] * 0.9)
        local up, down = tone(dark[i] * 0.6), tone(0.1 + max(dark[i], min(ahead, h / 26)) * 0.95)
        put(px, low, black) put(px, low + min(5, h * 0.5) * S, none)
        put(px, top - soft, clear(up)) put(px, top + soft, up)
        put(px, max(low - 0.5, top + soft), down) put(px, max(low + 0.5, top + soft), clear(down))
    end
    local m = 0
    local function quad(a, b, c, d)
        id[m], id[m + 1], id[m + 2], id[m + 3], id[m + 4], id[m + 5] = a, b, c, a, c, d
        m = m + 6
    end
    for i = 0, count - 2 do local a = first + i * 6 quad(a, a + 6, a + 7, a + 1) end
    for i = 0, count - 2 do
        local a = first + i * 6
        quad(a + 2, a + 8, a + 9, a + 3) quad(a + 3, a + 9, a + 10, a + 4) quad(a + 4, a + 10, a + 11, a + 5)
    end
    -- зерно: точки посветлее в тени и потемнее на свету, видны только в толстом снегу
    for _, spot in ipairs(grain) do
        local i = min(count - 1, floor(spot.x / gap))
        local top, low = v[i * 6 + 3].pos.y, v[i * 6 + 4].pos.y
        local a, x, y, r = first + n, 0, 0, 0
        if low - top > 5 * S then
            x, y, r = v[i * 6 + 3].pos.x + (spot.x - i * gap) * S, top + (low - top) * (0.12 + 0.8 * spot.at), spot.size * S
        end
        local ink = tone(dark[i] > 0.3 and dark[i] - 0.4 * spot.ink or 0.2 + 0.3 * spot.ink)
        put(x - r, y - r, ink) put(x + r, y - r, ink) put(x + r, y + r, ink) put(x - r, y + r, ink)
        quad(a, a + 1, a + 2, a + 3)
    end
    list._VtxWritePtr, list._IdxWritePtr, list._VtxCurrentIdx = v + vertices, id + indices, first + vertices
end

local SIDES = 30
local ring = ffi.new('ImVec2[?]', SIDES)
local COS, SIN = {}, {}
for i = 0, SIDES - 1 do COS[i], SIN[i] = cos(i / SIDES * 2 * pi), sin(i / SIDES * 2 * pi) end

-- Комок: неровный круг, тень снизу справа. Неровность крутится вместе с ним, тень стоит на месте.
local function blob(list, ball, px, py, S, squash)
    local r = ball.r * S
    local rough = 0.05 - 0.028 * min(1, ball.r / 26)
    local function edge(i)
        local a = i / SIDES * 2 * pi + ball.turn
        return r * (1 + rough * (0.55 * sin(2 * a + ball.a) + 0.4 * sin(3 * a + ball.b) + 0.3 * sin(5 * a + ball.c)))
    end
    for i = 0, SIDES - 1 do
        local e = edge(i)
        ring[i].x, ring[i].y = px + COS[i] * e, py + SIN[i] * e * squash
    end
    list:AddConvexPolyFilled(ring, SIDES, tone(0.72))
    local cx, cy, lit = -0.15 * r, -0.17 * r, 0.985 * r -- круг света
    for i = 0, SIDES - 1 do
        local along = COS[i] * cx + SIN[i] * cy
        local e = min(edge(i), along + sqrt(lit * lit - cx * cx - cy * cy + along * along))
        ring[i].x, ring[i].y = px + COS[i] * e, py + SIN[i] * e * squash
    end
    list:AddConvexPolyFilled(ring, SIDES, tone(0))
    if ball.r > 7 then -- пятнышки: по ним видно, что комок катится
        for i = 1, 5 do
            local a, far = i * 2.4 + ball.a - ball.turn, r * (0.25 + 0.11 * i)
            list:AddCircleFilled(Vec2(px + cos(a) * far, py + sin(a) * far * squash), (0.7 + i % 3 * 0.25) * S, tone(0.42), 6)
        end
    end
end

local COAL, CARROT, TWIG = 0x262B33, 0xE58136, 0x8A6A50

local function arms(list, body, px, py, S, age)
    local grow = clamp(age / 0.3, 0, 1)
    grow = grow * (2 - grow)
    for side = -1, 1, 2 do
        local wave = side > 0 and sin(age * 13) * 0.4 * exp(-age * 1.1) or 0
        local a = 0.5 + wave + sin(clock * 1.7 + side) * 0.03
        local r, long = body.r * S, body.r * (0.72 * grow) * S
        local x1, y1 = px + side * r * 0.86, py - r * 0.2
        local x2, y2 = x1 + side * cos(a) * long, y1 - sin(a) * long
        local ink, thick = theme.u32(TWIG), max(1.4, body.r * 0.085) * S
        list:AddLine(Vec2(x1, y1), Vec2(x2, y2), ink, thick)
        if grow > 0.6 then
            local fx, fy, f = x1 + (x2 - x1) * 0.68, y1 + (y2 - y1) * 0.68, long * 0.34
            list:AddLine(Vec2(fx, fy), Vec2(fx + side * cos(a + 0.9) * f, fy - sin(a + 0.9) * f), ink, thick * 0.8)
            list:AddLine(Vec2(fx, fy), Vec2(fx + side * cos(a - 0.7) * f, fy - sin(a - 0.7) * f), ink, thick * 0.8)
        end
    end
end

local function face(list, head, px, py, S, age)
    local r = head.r * S
    local pop = clamp(age / 0.35, 0, 1)
    pop = 1 + 2.7 * (pop - 1) ^ 3 + 1.7 * (pop - 1) ^ 2 -- выскакивает чуть больше и возвращается
    if pop <= 0 then return end
    local lx, ly = head.lookX or 0, head.lookY or 0
    local hurt = clock - (root(head).shake or -9) < 0.5
    local closed = hurt or clock % 4.3 < 0.11
    for side = -1, 1, 2 do
        local ex = px + (side * 0.3 * (1 - abs(lx) * 0.18) + lx * 0.32) * r
        local ey = py - (0.17 + ly * 0.24) * r
        local e = max(0.1 * r, 1.1 * S) * pop
        if closed then list:AddLine(Vec2(ex - e * 1.2, ey), Vec2(ex + e * 1.2, ey), theme.u32(COAL), max(1, 0.07 * r))
        else list:AddCircleFilled(Vec2(ex, ey), e, theme.u32(COAL), 14) end
    end
    local nx, ny = px + lx * 0.36 * r, py + (0.09 - ly * 0.28) * r
    local tx, ty = nx + lx * 0.62 * r * pop, ny + (0.05 - ly * 0.4) * r * pop
    local wide = 0.105 * r * pop
    local long = sqrt((tx - nx) ^ 2 + (ty - ny) ^ 2) + 1e-6
    local ox, oy = -(ty - ny) / long * wide, (tx - nx) / long * wide
    list:AddCircleFilled(Vec2(nx, ny), wide, theme.u32(CARROT), 14)
    list:AddTriangleFilled(Vec2(nx + ox, ny + oy), Vec2(nx - ox, ny - oy), Vec2(tx, ty), theme.u32(CARROT))
end

-- Вместо стрелки над снегом варежка. Сжата, когда держит.
local function mitten(list, x, y, S, shut)
    local function box(x1, y1, x2, y2, color, round, grow)
        grow = grow or 0
        list:AddRectFilled(Vec2(x + (x1 - grow) * S, y + (y1 - grow) * S), Vec2(x + (x2 + grow) * S, y + (y2 + grow) * S), color, (round + grow) * S)
    end
    local function thumb(grow, color)
        if shut then box(-7.5, -1.5, 1.5, 3.5, color, 2.5, grow) return end
        list:AddLine(Vec2(x - 5 * S, y + 3 * S), Vec2(x - 9 * S, y - 2.5 * S), color, (5 + 2 * grow) * S)
        list:AddCircleFilled(Vec2(x - 9 * S, y - 2.5 * S), (2.5 + grow) * S, color, 14)
        list:AddCircleFilled(Vec2(x - 5 * S, y + 3 * S), (2.5 + grow) * S, color, 14)
    end
    local wool, rim, line = theme.u32(theme.mix('accent', 'white', 0.12)), theme.u32 'white', theme.u32 'bg'
    local top = shut and -5 or -10
    box(-6, top, 6, 8, line, 5.5, 1.4) thumb(1.4, line) box(-6.5, 6.5, 6.5, 11, line, 2, 1.4)
    box(-6, top, 6, 8, wool, 5.5)
    if shut then thumb(1, line) end
    thumb(0, wool)
    box(-6.5, 6.5, 6.5, 11, rim, 2)
end

---------------------------------------------------------------------- хлопья

local function fall(list, X, Y, S, dt, screen)
    local many = clamp(floor(screen.x * screen.y / (S * S) / 21000), 24, 150)
    while #flakes < many do
        flakes[#flakes + 1] = { x = random() * screen.x, y = random() * screen.y, near = random(), way = random() * 6 }
    end
    while #flakes > many do table.remove(flakes) end
    for _, one in ipairs(flakes) do
        local speed = (34 + 42 * one.near) * S
        local y = one.y + speed * dt
        one.x = one.x + (sin(clock * 0.9 + one.way) * 14 + 5) * S * dt
        local x = (one.x - X) / S
        if x > 0 and x < width then -- над меню: ложится на сугроб
            local ground = Y - high[floor(x / gap)] * S
            if one.y <= ground and y > ground then
                pile(x, 2.4 + 3 * one.near, 7)
                y = screen.y + 99
            end
        end
        one.y = y
        if y > screen.y + 4 or one.x > screen.x + 6 or one.x < -6 then
            one.x, one.y = random() * screen.x, y > screen.y and -4 or random() * screen.y
        end
        list:AddCircleFilled(Vec2(one.x, one.y), (0.9 + 1.1 * one.near) * S, theme.u32(LIGHT, 0.45 + 0.5 * one.near), 7)
    end
end

---------------------------------------------------------------------- кадр

local function live(dt, bottom)
    clock = clock + dt
    settle(dt)
    local held = hold and hold.ball
    -- снег нарастает вокруг лежащего комка, а не под ним
    for _, ball in ipairs(balls) do if not ball.melt and not ball.base and ball ~= held then carve(ball) end end
    for i = #heaps, 1, -1 do
        local heap = heaps[i]
        local part = min(dt, MELT - heap.t)
        pile(heap.x, heap.area * part / MELT, heap.half)
        heap.t = heap.t + dt
        if heap.t >= MELT then table.remove(heaps, i) end
    end
    if held then follow(held, dt) end
    for n = 1, 4 do -- брошенный комок быстрый, считаем его четвертями кадра
        for i = #balls, 1, -1 do
            local ball = balls[i]
            if ball and not ball.melt and not ball.base and ball ~= held then free(ball, dt / 4, bottom) end
        end
    end
    for i = #balls, 1, -1 do
        local ball = balls[i]
        if ball.melt then
            ball.melt = ball.melt + dt
            ball.y = ball.from - (ball.from + ball.r) * min(1, ball.melt / MELT) ^ 1.6
            if ball.melt > MELT then remove(ball) end
        else
            ball.r = ball.r + (radius(ball.area) - ball.r) * (1 - exp(-dt * 14))
            if ball.doom then
                ball.doom = ball.doom - dt
                if ball.doom <= 0 then crumble(ball) end
            end
        end
    end
    -- кто стоит на другом, держится за него
    for _, ball in ipairs(balls) do
        local on = ball.base
        if on and not ball.melt then
            local k = 1 - exp(-dt * 20)
            ball.x = ball.x + (on.x - ball.x) * k
            ball.y = ball.y + (on.y + (on.r + ball.r) * 0.84 - ball.y) * k
        end
    end
    for i = #crumbs, 1, -1 do
        local one = crumbs[i]
        one.vy = one.vy - FALL * 0.62 * dt
        one.x, one.y, one.turn = one.x + one.vx * dt, one.y + one.vy * dt, one.turn + one.spin * dt
        local inside = one.x > 0 and one.x < width
        if inside and one.y < high[floor(one.x / gap)] and one.vy < 0 then
            pile(one.x, one.r * one.r * 2.2, 6)
            table.remove(crumbs, i)
        elseif one.y < bottom then
            table.remove(crumbs, i)
        end
    end
end

local function draw(list, X, Y, S)
    shades()
    local function spot(ball) return X + ball.x * S, Y - ball.y * S end
    list:PushClipRect(Vec2(0, 0), Vec2(raw.GetIO().DisplaySize.x, Y + S), true) -- оседающие комки не вылезают на окно
    for _, ball in ipairs(balls) do
        if ball.melt then
            local px, py = spot(ball)
            blob(list, ball, px, py, S, 1 - 0.3 * min(1, ball.melt / MELT))
        end
    end
    list:PopClipRect()
    drift(list, X, Y, S)
    local eyeX, eyeY = snow.x, snow.y
    for _, ball in ipairs(balls) do -- снеговик следит за летящим комком, иначе за варежкой
        if not ball.base and not ball.top and not ball.melt and ball.vx * ball.vx + ball.vy * ball.vy > 40000 then eyeX, eyeY = ball.x, ball.y end
    end
    for _, low in ipairs(balls) do
        if not low.base and not low.melt then
            local all = tower(low)
            local head = all[#all]
            local age = clock - (head.born or clock)
            local jolt = clock - (low.shake or -9)
            local side = jolt < 0.6 and sin(jolt * 42) * 2.2 * (1 - jolt / 0.6) or 0
            if head ~= low and head.born then
                local body = head.base
                local px, py = spot(body)
                arms(list, body, px + side * S, py, S, age)
            end
            for _, ball in ipairs(all) do
                local px, py = spot(ball)
                px = px + side * S * (ball == low and 0.5 or 1)
                blob(list, ball, px, py, S, 1)
                if ball.top and not low.doom then -- тень от верхнего на нижнем
                    local top = ball.top
                    local far, r = max(1, top.y - ball.y), top.r + 0.9
                    local c = (far * far + r * r - ball.r * ball.r) / (2 * far * r)
                    if c > -1 and c < 1 then
                        local half = math.acos(c) * 0.92
                        list:PathClear()
                        list:PathArcTo(Vec2(px, Y - top.y * S), r * S, pi / 2 - half, pi / 2 + half, 18)
                        list:PathStroke(tone(0.8), false, 2.2 * S)
                    end
                end
            end
            if head ~= low and head.born then
                local k = 0.14
                head.lookX = (head.lookX or 0) + (clamp((eyeX - head.x) / 150, -1, 1) - (head.lookX or 0)) * k
                head.lookY = (head.lookY or 0) + (clamp((eyeY - head.y) / 150, -1, 1) - (head.lookY or 0)) * k
                local px, py = spot(head)
                face(list, head, px + side * S, py, S, age)
            end
        end
    end
    for _, one in ipairs(crumbs) do
        local px, py, r = X + one.x * S, Y - one.y * S, one.r * S
        for i = 0, 5 do
            local a = one.turn + i * pi / 3
            local e = r * (1 + 0.28 * sin(i * 2.6 + one.spin))
            ring[i].x, ring[i].y = px + cos(a) * e, py + sin(a) * e
        end
        list:AddConvexPolyFilled(ring, 6, tone(one.r < 1.6 and 0.3 or 0.08))
    end
    if hold or over then
        local at = raw.GetIO().MousePos
        mitten(list, at.x, at.y, S, hold ~= nil)
    end
end

-- X, Y: левый верхний угол окна меню в пикселях экрана.
function snow.frame(X, Y, wide)
    local on, before = snow.on(), theme.alpha
    local part = ui.anim('снег', on and 1 or 0, 9) -- включили или выключили при открытом меню: проявляется и тает
    if not on then hold, over = nil, nil end
    if part == 0 then width, balls, crumbs, heaps, flakes = 0, {}, {}, {}, {} return end
    theme.alpha = before * part
    local S, io = ui.S, raw.GetIO()
    local dt = min(io.DeltaTime, 0.05)
    if abs(wide / S - width) > 1 then lay(wide / S) end
    snow.x, snow.y = (io.MousePos.x - X) / S, (Y - io.MousePos.y) / S
    if on and G.menu.open then
        local any = raw.HoveredFlags.AnyWindow + raw.HoveredFlags.AllowWhenBlockedByActiveItem
        mouse(snow.x, snow.y, not snow.inside and raw.IsWindowHovered(any))
    end
    -- пока меню было закрыто, снег успел насыпать
    local now = os.clock()
    local away = now - (snow.last or now)
    if away > 1 then weather(away) end
    snow.last = now
    fall(raw.GetBackgroundDrawList(), X, Y, S, dt, io.DisplaySize)
    live(dt, (Y - io.DisplaySize.y) / S - 60)
    draw(raw.GetForegroundDrawList(), X, Y, S)
    theme.alpha = before
end

-- Меню закрыли с комком в руке: он упадёт, когда меню откроют снова.
function snow.drop() if hold then release() end over = nil end

snow.state = function() return balls, crumbs, high, count, hold, over, gap end -- для проверок
return snow
