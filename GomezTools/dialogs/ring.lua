-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Таймер действия: вместо белого кольца Аризоны, которое идёт, пока что-то делаешь, свой вид. Рисуют его ring_look.lua.
-- На странице это ActionProgressBar. Сервер шлёт ей три события: имя дела, сколько миллисекунд и показать или убрать. Мы
-- слышим их же, а её кольцо прячем стилем. Поменяют события так, что мы не поймём, вернём её кольцо.
local G, M = ...
local raw = require 'mimgui'
local U, E, ui, theme, window = G.util, G.events, G.ui, G.theme, G.window
local Vec2, im = raw.ImVec2, G.ui.im
local floor, min, max = math.floor, math.min, math.max

local ring = { look = G.load('dialogs/ring_look') }
local look = ring.look

ring.PLACES = { { 'center', 'По центру' }, { 'low', 'Пониже' } }
ring.INKS = { { 'own', 'Свой у вида' }, { 'accent', 'Как у тулса' } }
ring.AURAS = { { 'usual', 'Обычная' }, { 'anime', 'Аниме' }, { 'domain', 'Аниме: Пространство' } } -- аура у вида «Под ногами»
ring.FORCES = { { 'calm', 'Спокойно' }, { 'medium', 'Средне' }, { 'most', 'Максимум' } }

local HIDE = '.progres-auction-bar{visibility:hidden!important}' -- так у Аризоны и написано, с одной s
local EVENT = 'event.actionProgressBar.'
local R = 62                       -- радиус при 100% на экране 1080, как у самой Аризоны
local IN, OUT, DONE = 0.18, 0.22, 0.7 -- сек: появиться, погаснуть, показать галочку
local NEAR = 0.6                   -- сек: убрали раньше срока не больше чем на столько, значит, дело сделано

local function cfg() return M.cfg.ring end

-- Аура «Аниме»: ring_anime.lua, грузим его, только когда её выбрали. Сломалась: пишем в журнал и рисуем «Обычную».
local anime, scene, broken
local function spoil(why)
    broken = true
    U.log('таймер действия: аура «Аниме» сломалась, показываю обычную. ' .. tostring(why))
end
local function fancy()
    local selected = cfg().aura
    if cfg().look ~= 'ground' or (selected ~= 'anime' and selected ~= 'domain') then broken = nil return end -- выбрали заново: пробуем ещё раз
    if broken then return end
    if not anime then
        local ok, got = pcall(G.load, 'dialogs/ring_anime')
        if not ok then return spoil(got) end
        anime, scene = got, got.new()
    end
    return anime
end

------------------------------------------------------------------------- что слышно

local run           -- { from, total, name, off = когда убрали, good, example }
local name, asked   -- имя дела и когда велели показать, а сколько секунд, ещё не сказали
local visible       -- велел ли сервер показать. nil: ещё не слышали, тулс мог запуститься посреди дела
local blind = false -- не понимаем, что шлют

local function open(seconds, title, example)
    run = { from = os.clock(), total = seconds, name = title or '', example = example }
end
local function close(now)
    if not run or run.off then return end
    run.good = run.from + run.total - now <= min(NEAR, run.total * 0.2)
    run.off = now
end

function ring.hear(event, value)
    local now = os.clock()
    if event == 'initializeActionName' then
        name = type(value) == 'string' and U.cut(U.trim((value:gsub('<[^<>]*>', ' '):gsub('{%x%x%x%x%x%x}', ''):gsub('%s+', ' '))), 40) or ''
        if run and not run.off and not run.example and now - run.from < 1 then run.name = name end -- имя пришло после секунд
    elseif event == 'initializeCountDown' then
        local ms = tonumber(value)
        if not ms or ms <= 0 or ms > 3600000 then return end
        open(ms / 1000, name)
        run.wait = visible == false -- сначала сказали сколько, а показать велят следом
        asked = nil
        if blind then blind = false M.changed() end
    elseif event == 'updateActionProgressBarVisible' then
        visible = value == true
        if visible then
            if run and run.wait then run.wait = nil
            elseif not run or run.off or run.example then asked = now end
        else
            asked = nil
            if run and not run.example then close(now) end
        end
    end
end

-- window.executeEvent('event.actionProgressBar.initializeCountDown', `[5000]`); Такой текст длиннее 64 знаков, и сервер его
-- сжимает (packed): байтов в пакете меньше, чем length, сверять их можно только у несжатого.
E.on('dialogs', 'onReceivePacket', function(id, bs)
    if id ~= 220 then return end
    local text
    raknetBitStreamResetReadPointer(bs)
    if raknetBitStreamGetNumberOfUnreadBits(bs) >= 80 then
        raknetBitStreamReadInt8(bs)
        if raknetBitStreamReadInt8(bs) == 17 then
            raknetBitStreamReadInt32(bs)
            local length, packed = raknetBitStreamReadInt16(bs), raknetBitStreamReadInt8(bs)
            if length > 60 and length < 400 and floor(raknetBitStreamGetNumberOfUnreadBits(bs) / 8) >= (packed ~= 0 and 3 or length) then
                text = packed ~= 0 and raknetBitStreamDecodeString(bs, length + packed) or packed == 0 and raknetBitStreamReadString(bs, length)
            end
        end
    end
    raknetBitStreamResetReadPointer(bs)
    if not text or not text:sub(1, 80):find(EVENT, 1, true) then return end
    local event, args = G.advert.parse(text)
    if event and event:sub(1, #EVENT) == EVENT then ring.hear(event:sub(#EVENT + 1), type(args) == 'table' and args[1]) end
end)

-- Открыла страница окно на весь экран (сумку, банк, игру) или закрыла, она говорит серверу: onActiveViewChanged|Inventory, закрыто: null.
local page
local VIEW = 'onActiveViewChanged|'
E.on('dialogs', 'onSendPacket', function(id, bs)
    if id ~= 220 then return end
    raknetBitStreamResetReadPointer(bs)
    if raknetBitStreamGetNumberOfUnreadBits(bs) >= 200 then
        raknetBitStreamReadInt8(bs)
        if raknetBitStreamReadInt8(bs) == 18 then
            local length = raknetBitStreamReadInt16(bs)
            if length >= #VIEW and length <= 80 and floor(raknetBitStreamGetNumberOfUnreadBits(bs) / 8) >= length then
                local text = raknetBitStreamReadString(bs, length)
                if text:sub(1, #VIEW) == VIEW then
                    page = text:sub(#VIEW + 1)
                    if page == '' or page == 'null' then page = nil end
                end
            end
        end
    end
    raknetBitStreamResetReadPointer(bs)
end)
local function covered() return page ~= nil and (sampIsCursorActive() or G.win.cursorShown()) and true or false end

function ring.css() return cfg().look ~= 'off' and not blind and HIDE or nil end

local sample, trial = 0, nil
function ring.tick(now)
    fancy() -- выбрана «Аниме»: грузим её заранее, а не посреди дела
    if asked and now - asked > 1.5 then -- показать велели, а секунд нет
        asked = nil
        if not blind then
            blind = true
            U.log('таймер действия: сервер шлёт его по-новому, возвращаю кольцо Аризоны')
            M.changed()
        end
    end
    if sample > 0 and now >= sample then
        sample = 0
        if not run or run.off or run.example then open(trial or 6, 'Добыча', true) end
    end
end

function ring.sample()
    if cfg().look == 'off' then G.toast.show('Выбран вид Аризоны: его покажет сама игра', nil, 3) return end
    G.menu.hide()
    sample, trial = os.clock() + 0.3, nil
end
function ring.try(seconds) -- «Проверить» у «Аниме»
    ring.sample()
    trial = seconds
end

-- Тулс перезагружают посреди дела: «Аниме» продолжит с того же места. os.clock идёт от запуска игры, поэтому по нему и по
-- обычным часам видно, что игра та же самая.
local function keep()
    cfg().kept = fancy() and run and not run.wait and (run.good or not run.off)
        and { from = run.from, total = run.total, name = run.name, example = run.example, clock = os.clock(), at = os.time() } or nil
    if cfg().kept then G.store.save() end
end
local function restore()
    local old = cfg().kept
    if old == nil then return end
    cfg().kept = nil
    G.store.save()
    if type(old) ~= 'table' or not fancy() then return end
    local from, total, clock, at = tonumber(old.from), tonumber(old.total), tonumber(old.clock), tonumber(old.at)
    if not (from and total and clock and at) or total <= 0 or os.clock() < clock or math.abs(os.time() - at - (os.clock() - clock)) > 3 then return end
    if os.clock() > from + total + 5 then return end
    open(total, type(old.name) == 'string' and old.name or '', old.example == true or nil)
    run.from, visible = from, not run.example or nil
end
function ring.stop()
    keep()
    run, name, asked, visible, blind, sample = nil, nil, nil, nil, false, 0
end

----------------------------------------------------------------------------- рисование

-- Пока выбран вид Аризоны, своих букв не держим: место в памяти игры дорогое.
local function px(size) return function() return 'semi', cfg().look == 'off' and 8 or floor(size * U.clamp(cfg().size, 60, 180) / 100 + 0.5) end end
ui.ownFont('ring', px(31))
ui.ownFont('ringname', px(13))

local FONTS = { big = 'ring', small = 'ringname' }
-- at: 0.5 по середине, 0 слева от x, 1 справа. y нет: только померить.
local function writer(fonts, scale, alpha)
    return function(x, y, text, font, color, seen, at)
        local one, k = fonts[font], scale
        local w, h = ui.measureAt(text, one, k)
        if y then
            x = x - w * (at or 0.5)
            ui.textAt(x + 1, y + 1, text, 'black', one, k, 0.75 * seen * alpha)
            ui.textAt(x, y, text, color, one, k, seen * alpha)
        end
        return h
    end
end

-- Где стоит персонаж: x, y, z, во сколько раз шире место (в машине) и высота ног.
local function stand()
    local x, y, z = getCharCoordinates(PLAYER_PED)
    local wide = isCharInAnyCar(PLAYER_PED) and 2.6 or 1
    return x, y, z, wide, z - (wide > 1 and 0.6 or 1)
end

-- Земля вокруг персонажа. Высоту под каждой точкой спрашиваем у игры, но не верим, если она далеко от ног: карта
-- Аризоны собрана из объектов, и под ними бывает настоящая земля или пустота.
local ground = { at = -1, high = {} }
local STEPS = 24
local function spots(now)
    if not doesCharExist(PLAYER_PED) or not convert3DCoordsToScreenEx then return end
    local x, y, z, wide, foot = stand()
    if now - ground.at > 0.25 or now < ground.at then
        ground.at = now
        for i = 0, STEPS - 1 do
            local a = i / STEPS * 2 * math.pi
            local ok, h = pcall(getGroundZFor3dCoord, x + math.cos(a) * 1.1 * wide, y + math.sin(a) * 1.1 * wide, foot + 0.6)
            ground.high[i] = ok and tonumber(h) and math.abs(h - foot) < 0.5 and h - foot or 0
        end
    end
    return function(a, radius, up)
        local place = a / (2 * math.pi) % 1 * STEPS
        local i = floor(place)
        local h = ground.high[i % STEPS] + (ground.high[(i + 1) % STEPS] - ground.high[i % STEPS]) * (place - i)
        local ok, sx, sy = convert3DCoordsToScreenEx(x + math.cos(a) * radius * wide, y + math.sin(a) * radius * wide, foot + h * min(radius, 1) + 0.03 + up)
        if ok then return sx, sy end
    end
end

-- То же место для «Аниме», но числами: метры от ног -> точка экрана. Игра отдаёт и глубину, с ней всё это одно умножение,
-- поэтому спрашиваем её о пяти точках, а не о тысячах. Пятая для проверки. nil: персонаж за камерой.
local space, lean = {}, { 0, 0, at = 0 }
local function metres(now)
    if not spots(now) then return end -- заодно обновил высоты земли
    local x, y, z, wide, foot = stand()
    local STEP = 0.5
    local function at(dx, dy, dz)
        local ok, sx, sy, depth = convert3DCoordsToScreenEx(x + dx, y + dy, foot + dz)
        if ok and depth and depth > 0 then return sx * depth, sy * depth, depth end
    end
    local a0, b0, c0 = at(0, 0, 0)
    local a1, b1, c1 = at(STEP, 0, 0)
    local a2, b2, c2 = at(0, STEP, 0)
    local a3, b3, c3 = at(0, 0, STEP)
    local a4, b4, c4 = at(-STEP, STEP, 2 * STEP)
    if not (a0 and a1 and a2 and a3 and a4) then return end
    a1, a2, a3, b1, b2, b3, c1, c2, c3 = (a1 - a0) / STEP, (a2 - a0) / STEP, (a3 - a0) / STEP, (b1 - b0) / STEP, (b2 - b0) / STEP, (b3 - b0) / STEP,
        (c1 - c0) / STEP, (c2 - c0) / STEP, (c3 - c0) / STEP
    local d = c0 + STEP * (c2 - c1 + 2 * c3)
    local wrong = max(math.abs((a0 + STEP * (a2 - a1 + 2 * a3)) / d - a4 / c4), math.abs((b0 + STEP * (b2 - b1 + 2 * b3)) / d - b4 / c4))
    if not (wrong < 3) then error(('игра считает место на экране иначе, разница %.1f'):format(wrong), 0) end
    -- наклон земли, сглаженный: кольцо и волны лежат на склоне, а не режут его
    local sx, sy = 0, 0
    for i = 0, STEPS - 1 do
        local a = i / STEPS * 2 * math.pi
        sx, sy = sx + ground.high[i] * math.cos(a), sy + ground.high[i] * math.sin(a)
    end
    local part = now - lean.at > 0.5 and 1 or 1 - math.exp(-10 * max(now - lean.at, 0))
    lean.at = now
    lean[1], lean[2] = lean[1] + (sx * 2 / STEPS / 1.1 - lean[1]) * part, lean[2] + (sy * 2 / STEPS / 1.1 - lean[2]) * part
    -- сколько пикселей в метре поперёк взгляда там, где стоит персонаж
    local long = c1 * c1 + c2 * c2 + c3 * c3
    local along = (a1 * c1 + a2 * c2 + a3 * c3) / long
    space.px = math.sqrt((a1 - along * c1) ^ 2 + (a2 - along * c2) ^ 2 + (a3 - along * c3) ^ 2) / math.sqrt(long) / c0
    space.car = wide > 1
    space[1], space[2], space[3], space[4] = a0 + a3 * 0.03, a1 * wide + a3 * lean[1], a2 * wide + a3 * lean[2], a3
    space[5], space[6], space[7], space[8] = b0 + b3 * 0.03, b1 * wide + b3 * lean[1], b2 * wide + b3 * lean[2], b3
    space[9], space[10], space[11], space[12] = c0 + c3 * 0.03, c1 * wide + c3 * lean[1], c2 * wide + c3 * lean[2], c3
    return space
end

local function inkOf(id) return cfg().ink == 'accent' and theme.accent or look.byId[id] and look.byId[id].ink or 0xFFFFFF end

function ring.when()
    if not run or cfg().look == 'off' or blind and not run.example then return false end
    local now = os.clock()
    if not run.off and now >= run.from + run.total then run.off, run.good = run.from + run.total, true end
    local own = fancy()
    if own then
        if own.over(run, now) then run = nil return false end
    elseif run.off and now - run.off > (run.good and DONE or OUT) then run = nil return false end
    return not run.wait
end

local function paint(now, screen) -- «Аниме»
    local size = U.clamp(cfg().size, 60, 180) / 100
    local left = max(0, run.from + run.total - (run.off and not run.good and run.off or now))
    anime.draw(scene, {
        list = ui.list(), now = now, run = run, k = ui.S * size, view = { 0, 0, screen.x, screen.y }, floor = screen.y - 62 * ui.S, -- ниже плашка OBS
        space = metres(now), hidden = covered(), force = anime.FORCE[cfg().force], flash = cfg().flash, shake = cfg().shake,
        number = tostring(math.ceil(left)), name = cfg().name and run.name or nil, write = writer(FONTS, 31 * size / ui.font.ring.px * ui.S, 1),
        domain = cfg().aura == 'domain',
    })
end

function ring.frame()
    local now, id, screen = os.clock(), cfg().look, raw.GetIO().DisplaySize
    if fancy() then
        raw.SetNextWindowPos(Vec2(0, 0), raw.Cond.Always)
        raw.SetNextWindowSize(Vec2(screen.x, screen.y), raw.Cond.Always)
        im.PushStyleVarFloat(raw.StyleVar.WindowBorderSize, 0)
        im.Begin('##actionaura', nil, G.overlay.FLAGS + G.overlay.PASSIVE + raw.WindowFlags.NoBackground)
        local ok, why = pcall(paint, now, screen)
        im.End()
        im.PopStyleVar(1)
        if ok then return end
        spoil(why)
    end
    local till = run.off or now
    local S, size = ui.S, U.clamp(cfg().size, 60, 180) / 100
    local k = S * size
    local done = run.good and U.clamp((now - run.off) / DONE, 0, 1) or nil
    local alpha = ui.ease((now - run.from) / IN)
    if done then alpha = min(alpha, U.clamp((1 - done) / 0.4, 0, 1)) elseif run.off then alpha = alpha * U.clamp(1 - (now - run.off) / OUT, 0, 1) end
    local left = max(0, run.from + run.total - till)
    raw.SetNextWindowPos(Vec2(0, 0), raw.Cond.Always)
    raw.SetNextWindowSize(Vec2(screen.x, screen.y), raw.Cond.Always)
    im.PushStyleVarFloat(raw.StyleVar.WindowBorderSize, 0)
    im.Begin('##actionring', nil, G.overlay.FLAGS + G.overlay.PASSIVE + raw.WindowFlags.NoBackground)
    look.draw(id, {
        list = ui.list(), x = screen.x / 2, y = screen.y * (cfg().place == 'low' and 0.74 or 0.5), R = R * k, k = k,
        part = done and 1 or 1 - left / run.total, left = left, total = run.total, time = now, done = done, alpha = alpha,
        number = tostring(math.ceil(left)), name = cfg().name and run.name or nil, floor = screen.y,
        -- пока тащат ползунок размера, буквы ещё прежние: растягиваем
        write = writer(FONTS, 31 * size / ui.font.ring.px * S, alpha), spot = id == 'ground' and spots(now) or function() end,
        ink = inkOf(id), own = cfg().ink == 'own', lively = ui.lively(),
    })
    im.End()
    im.PopStyleVar(1)
end

local function puppet(x, cy, k) -- человечек в образце
    local list, grey = ui.list(), ui.c(0x5A6472)
    list:AddCircleFilled(Vec2(x, cy - 74 * k), 8 * k, grey, 16)
    list:AddRectFilled(Vec2(x - 11 * k, cy - 63 * k), Vec2(x + 11 * k, cy - 30 * k), grey, 5 * k, 15)
    list:AddRectFilled(Vec2(x - 9 * k, cy - 34 * k), Vec2(x - 1 * k, cy + 2 * k), grey, 2 * k, 15)
    list:AddRectFilled(Vec2(x + 1 * k, cy - 34 * k), Vec2(x + 9 * k, cy + 2 * k), grey, 2 * k, 15)
end

-- Живой образец в меню: пять секунд по кругу. Середина в x, y, высота места h.
local LAP, REST = 5, 0.9
local mini, lap -- образец «Аниме» живёт своей сценой
local function preview(x, y, w, h, big)
    local now, TOTAL = os.clock(), 3
    local long = TOTAL + anime.phases(TOTAL).tail + 0.3
    if not ui.lively() then now = TOTAL - 0.25 end
    local k = h / 2 / 88 * 0.62 * (big or 1)
    local cy = y + h * 0.36
    if not mini then mini = anime.new() end
    if not lap or now - lap.from >= long or now < lap.from then lap = { from = now - now % long, total = TOTAL } end
    lap.off, lap.good = now >= lap.from + TOTAL and lap.from + TOTAL or nil, now >= lap.from + TOTAL
    anime.draw(mini, {
        list = ui.list(), now = now, run = lap, k = k * 0.8, view = { x - w / 2, y - h / 2, x + w / 2, y + h / 2 }, floor = y + h / 2, alone = true,
        space = { x, 62 * k, 0, 0, cy, 0, 23 * k, -46 * k, 1, 0, 0, 0, px = 46 * k }, flash = true, domain = cfg().aura == 'domain',
    })
end
function ring.preview(id, x, y, w, h)
    local now = os.clock()
    if id == 'ground' and fancy() then
        local k, cy = h / 2 / 88 * 0.62, y + h * 0.36
        puppet(x, cy, k)
        local ok, why = pcall(preview, x, y, w, h)
        if not ok then spoil(why) end
        return
    end
    local at = ui.lively() and now % (LAP + REST) or LAP * 0.62
    local done = at > LAP and (at - LAP) / REST or nil
    local left = max(0, LAP - at)
    local k = h / 2 / 88
    local list = ui.list()
    if id == 'ground' then k = k * 1.15 end
    local cy = id == 'ground' and y + 12 * k or id == 'line' and y + 8 * k or y
    if id == 'ground' then puppet(x, cy, k) end
    look.draw(id, {
        list = list, x = x, y = cy, R = R * k, k = k, wide = id == 'line' and w * 0.74 or nil, part = done and 1 or at / LAP, left = left, total = LAP, time = now,
        done = done, alpha = done and min(1, (1 - done) / 0.35) or min(1, at / 0.2 + 0.2), number = tostring(math.ceil(left)), name = id == 'line' and 'Добыча' or nil, floor = y + h / 2,
        write = writer({ big = 'big', small = 'small' }, id == 'ground' and 0.66 or id == 'line' and 0.92 or 1, 1),
        spot = function(a, radius, up) return x + math.cos(a) * radius * 62 * k, cy + math.sin(a) * radius * 23 * k - up * 46 * k end,
        ink = inkOf(id), own = cfg().ink == 'own', lively = ui.lively(),
    })
end

-- «Аниме» для страницы «Что нового», какой бы вид ни был выбран. Не вышло: там покрутится комета.
local sick
local BIG = 1.55 -- место там шире, чем у образца на странице
function ring.show(x, y, w, h)
    if not sick then
        local ok, why = pcall(function()
            if not anime then
                anime = G.load('dialogs/ring_anime')
                scene = anime.new()
            end
            puppet(x, y + h * 0.36, h / 2 / 88 * 0.62 * BIG)
            preview(x, y, w, h, BIG)
        end)
        if ok then return end
        sick = true
        U.log('образец ауры «Аниме»: ' .. tostring(why))
    end
    ring.preview('comet', x, y, w, h)
end

restore()
return ring
