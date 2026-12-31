-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Полоска показателей над HUD: кадры, видеокарта, процессор, память, пинг. Числа меряет sensors.lua, настраивают
-- на странице strip_page.lua. Рисует её видеокарта, а не браузер Аризоны, поэтому кадров она почти не стоит.
local G, hud = ...
local U, ui, theme = G.util, G.ui, G.theme
local raw = require 'mimgui'
local Vec2 = raw.ImVec2
local floor, max, min = math.floor, math.max, math.min
local sensors = G.load('hud/sensors')

local cfg = G.store.section('strip', {
    on = false,
    order = 'fps,ms,low,graph,gpu,gputemp,gpufan,vram,cpu,cpugame,ram,gameram,ping,clock',
    show = { fps = true, ms = true, low = false, graph = false, gpu = true, gputemp = false, gpufan = false, vram = false,
        cpu = true, cpugame = false, ram = true, gameram = false, ping = true, clock = false },
    names = {}, tints = {}, limits = {}, -- своё у показателя: подпись, цвет 'RRGGBB', { жёлтый, красный }
    view = 'line', labels = 'ru', units = true, memory = 'percent', -- line, tiles, column; ru, en, none; percent, gb, both
    colors = 'white', alarm = true, bars = true,                    -- white или accent; подсветка перегрузки; линии нагрузки
    size = 100, font = 'semi', back = 60, shadow = true, gap = 10,
    place = 'hud', x = 1, y = 0, margin = 8, push = true,           -- push: сдвинуть HUD вниз, если полоска на него заходит
    every = 1, follow = true,                                       -- follow: прятаться вместе с HUD по F7
})
local strip = { cfg = cfg, sensors = sensors, push = 0 }

-- HUD на странице стоит в 14 пикселях от верха и в 20 от правого края, см. #my-custom-hud в hud.js.
local HUD_TOP, HUD_RIGHT = 14, 20

---------------------------------------------------------------------- показатели

local function whole(value) return ('%d'):format(value + 0.5) end
local function percent(value) return ('%d'):format(value + 0.5) .. (cfg.units and '%' or '') end
local function unit(text) return cfg.units and text or '' end

-- Память: доля, гигабайты или «8.1 / 15.9».
local function memory(share, used, most)
    if cfg.memory == 'percent' or not used then return share and percent(share) end
    if cfg.memory == 'gb' or not most then return ('%.1f'):format(used) .. unit(' ГБ') end
    return ('%.1f / %.1f'):format(used, most) .. unit(' ГБ')
end
local MEMORY_SLOT = { percent = function() return '100' .. unit('%') end, gb = function() return '88.8' .. unit(' ГБ') end,
    both = function() return '88.8 / 88.8' .. unit(' ГБ') end }
local function memorySlot() return (MEMORY_SLOT[cfg.memory] or MEMORY_SLOT.percent)() end

-- text: что написать, slot: самое широкое, что тут бывает, под него держим место, иначе полоска дёргается.
-- limits: с какого числа жёлтый и красный, down: чем меньше, тем хуже. part: доля от 0 до 1 для линии нагрузки.
strip.ITEMS = {
    { id = 'fps', name = 'Кадры в секунду', about = 'Тот самый ФПС', ru = 'ФПС', en = 'FPS',
        text = whole, slot = function() return '888' end, limits = { 50, 30 }, down = true, range = { 10, 240, 5 } },
    { id = 'ms', name = 'Время кадра', about = 'Сколько миллисекунд игра рисует один кадр. Меньше лучше', ru = 'Кадр', en = 'FT',
        text = function(v) return ('%.1f'):format(v) .. unit(' мс') end, slot = function() return '88.8' .. unit(' мс') end, limits = { 20, 33 }, range = { 4, 100, 1 } },
    { id = 'low', name = 'Худший 1% кадров', about = 'ФПС в самые тяжёлые моменты. Сильно меньше обычного: игра дёргается', ru = '1%', en = '1%',
        text = whole, slot = function() return '888' end, limits = { 40, 20 }, down = true, range = { 5, 240, 5 } },
    { id = 'graph', name = 'График кадров', about = 'Последние четыре секунды. Столбик выше: кадр дольше', graph = true, ru = '', en = '' },
    { id = 'gpu', name = 'Видеокарта', about = 'Насколько занята, как в Диспетчере задач', ru = 'Видео', en = 'GPU',
        text = percent, slot = function() return '100' .. unit('%') end, limits = { 90, 98 }, range = { 10, 100, 1 }, part = true },
    { id = 'gputemp', name = 'Температура видеокарты', about = 'В градусах', ru = 'Темп.', en = 'GPU',
        text = function(v) return whole(v) .. '°' end, slot = function() return '88°' end, limits = { 78, 86 }, range = { 40, 110, 1 }, part = true },
    { id = 'gpufan', name = 'Вентилятор видеокарты', about = 'Оборотов в минуту', ru = 'Кулер', en = 'FAN',
        text = whole, slot = function() return '8888' end },
    { id = 'vram', name = 'Видеопамять', about = 'Сколько занято у видеокарты всеми программами', ru = 'Видеопамять', en = 'VRAM',
        text = function(v, now) return memory(v, now.vramUsed, now.vramMax) end, slot = memorySlot, limits = { 88, 96 }, range = { 10, 100, 1 }, part = true },
    { id = 'cpu', name = 'Процессор', about = 'Насколько занят всеми программами сразу', ru = 'Проц', en = 'CPU',
        text = percent, slot = function() return '100' .. unit('%') end, limits = { 80, 95 }, range = { 10, 100, 1 }, part = true },
    { id = 'cpugame', name = 'Процессор: только игра', about = 'Игра считает почти всё одним ядром, поэтому число небольшое', ru = 'Игра', en = 'GTA',
        text = percent, slot = function() return '100' .. unit('%') end, part = true },
    { id = 'ram', name = 'Оперативная память', about = 'Сколько занято на компьютере', ru = 'ОЗУ', en = 'RAM',
        text = function(v, now) return memory(v, now.ramUsed, now.ramMax) end, slot = memorySlot, limits = { 85, 95 }, range = { 10, 100, 1 }, part = true },
    { id = 'gameram', name = 'Память игры', about = 'Игре доступно только 4 ГБ, сколько бы ОЗУ ни стояло. Ближе к пределу она вылетает', ru = 'Память игры', en = 'GTA RAM',
        text = function(v, now) return memory(v, now.gameUsed, now.gameMax) end, slot = memorySlot, limits = { 85, 93 }, range = { 10, 100, 1 }, part = true },
    { id = 'ping', name = 'Пинг', about = 'За сколько миллисекунд отвечает сервер', ru = 'Пинг', en = 'PING',
        text = function(v) return whole(v) .. unit(' мс') end, slot = function() return '888' .. unit(' мс') end, limits = { 100, 200 }, range = { 20, 1000, 10 } },
    { id = 'clock', name = 'Часы', about = 'Время на компьютере', ru = '', en = '',
        text = function() return os.date('%H:%M') end, slot = function() return '88:88' end, always = true },
}
local byId = {}
for _, item in ipairs(strip.ITEMS) do byId[item.id] = item end
strip.byId = byId

-- Порядок хранится строкой. Появился новый показатель: он встаёт в конец.
function strip.order()
    local list, used = {}, {}
    for id in cfg.order:gmatch('%w+') do if byId[id] and not used[id] then list[#list + 1], used[id] = id, true end end
    for _, item in ipairs(strip.ITEMS) do if not used[item.id] then list[#list + 1] = item.id end end
    return list
end
function strip.setOrder(list) cfg.order = table.concat(list, ',') G.store.save() end

function strip.usual(item) return cfg.labels ~= 'none' and item[cfg.labels] or '' end -- подпись, пока своей нет
function strip.caption(item)
    local own = cfg.names[item.id]
    return own and own ~= '' and own or strip.usual(item)
end

function strip.limits(item)
    local own = cfg.limits[item.id]
    if type(own) == 'table' and tonumber(own[1]) and tonumber(own[2]) then return own end
    return item.limits
end

-- nil, 'warn' или 'err'
local function level(item, value)
    local limits = strip.limits(item)
    if not limits then return end
    if item.down then return value < limits[2] and 'err' or value < limits[1] and 'warn' or nil end
    return value >= limits[2] and 'err' or value >= limits[1] and 'warn' or nil
end

-- Показатель словами, для страницы настроек. nil: ещё не измерен.
function strip.says(item)
    if item.graph then return end
    local value = item.always or sensors.now[item.id]
    return value and item.text(value, sensors.now)
end

--------------------------------------------------------------- что сейчас показано

local shown, want = {}, {}
local lookTill = 0

-- Открыта страница настроек: на ней видны все числа, даже те, которых нет в полоске.
function strip.look() if not ui.sift then lookTill = os.clock() + 0.5 end end

local function collect(looking)
    shown, want = {}, {}
    for _, id in ipairs(strip.order()) do
        local item = byId[id]
        if cfg.show[id] then
            local value = item.always or sensors.now[id]
            shown[#shown + 1] = { item = item, id = id, caption = strip.caption(item), slot = item.slot and item.slot(),
                text = not item.graph and (value and item.text(value, sensors.now) or '—') or nil,
                level = value and value ~= true and level(item, value) or nil, tint = tonumber(cfg.tints[id] or '', 16),
                part = item.part and value and U.clamp(value / 100, 0, 1) or nil }
        end
        if looking or cfg.on and cfg.show[id] then want[id] = true end
    end
end

local counted
local function beat() -- раз в кадр, кто бы ни спросил
    local frame = raw.GetFrameCount()
    if frame ~= counted then counted = frame sensors.frame() end
end
strip.beat = beat

----------------------------------------------------------------------- рисование

local FACES = { normal = 'normal', semi = 'semi', mono = 'mono' }
local PX = 12
ui.ownFont('strip', function() return FACES[cfg.font] or 'semi', PX * U.clamp(cfg.size, 60, 250) / 100 end)

local ratio = 1 -- пока тащат ползунок размера, буквы ещё прежние: растягиваем их
local function measure(text) return (ui.measureAt(text, 'strip', ratio)) end
local function write(x, y, text, color, alpha)
    if cfg.shadow then ui.textAt(x + 1, y + 1, text, 'black', 'strip', ratio, (cfg.back >= 50 and 0.5 or 0.85) * alpha) end
    ui.textAt(x, y, text, color, 'strip', ratio, alpha)
end

-- Плашка с наклоном, как у значков HUD.
local function plate(x, y, w, h, alpha)
    if cfg.back <= 0 then return end
    local lean = min(h * 0.3, w / 4)
    ui.list():AddQuadFilled(Vec2(x + lean, y), Vec2(x + w, y), Vec2(x + w - lean, y + h), Vec2(x, y + h), ui.c(0x0B1018, cfg.back / 100 * alpha))
end

local function ink(one)
    if cfg.alarm and one.level then return one.level end
    return one.tint or (cfg.colors == 'accent' and 'accent' or 'text')
end

local function graph(x, y, w, h, alpha)
    local count, list = sensors.COLUMNS, ui.list()
    local most = 34 -- верх графика: кадр при 30 ФПС
    local wide = w / count
    for i = 1, count do
        local ms = sensors.column(i)
        if ms > 0 then
            local high = max(1, min(ms / most, 1) * h)
            local color = ms >= 50 and 'err' or ms >= 25 and 'warn' or cfg.colors == 'accent' and 'accent' or 'ok'
            list:AddRectFilled(Vec2(x + (i - 1) * wide, y + h - high), Vec2(x + i * wide - (wide > 2 and 1 or 0), y + h), ui.c(color, 0.9 * alpha))
        end
    end
end

-- Линия нагрузки под показателем: есть только у того, что меряется в долях.
local function bar(one, x, y, w, k, alpha)
    if not one.part then return end
    local h = max(1, floor(1.5 * k + 0.5))
    ui.list():AddRectFilled(Vec2(x, y), Vec2(x + w, y + h), ui.c('white', 0.16 * alpha))
    ui.list():AddRectFilled(Vec2(x, y), Vec2(x + max(w * one.part, 1), y + h), ui.c(one.level or one.tint or 'accent', alpha))
end

-- Сколько места чему нужно. Всё в пикселях экрана.
local function layout()
    local k = ui.S * U.clamp(cfg.size, 60, 250) / 100
    ratio = PX * k / ui.font.strip.px
    local _, line = ui.measureAt('А0', 'strip', ratio)
    local at = { k = k, line = line, bar = cfg.bars and floor(2.5 * k + 0.5) or 0, items = {} }
    at.row = line + at.bar
    local gap, side = floor(cfg.gap * k), floor(6 * k)
    local captions, values, wide = 0, 0, 0
    for i, one in ipairs(shown) do
        local place = { one = one }
        if one.item.graph then
            place.caption, place.value = one.caption ~= '' and measure(one.caption) or 0, floor(60 * k)
        else
            place.caption = one.caption ~= '' and measure(one.caption) or 0
            place.text = measure(one.text)
            place.value = max(place.text, measure(one.slot))
        end
        place.space = place.caption > 0 and floor(4 * k) or 0
        place.w = place.caption + place.space + place.value
        captions, values = max(captions, place.caption), max(values, place.value)
        wide = wide + place.w + (cfg.view == 'tiles' and side * 2 + (i > 1 and floor(2 * k) or 0) or i > 1 and gap or 0)
        at.items[i] = place
    end
    if cfg.view == 'column' then
        at.captions, at.values = captions, values
        at.w = side * 2 + captions + (captions > 0 and floor(8 * k) or 0) + values
        at.h = #at.items * at.row + (#at.items - 1) * floor(2 * k) + side
    else
        at.w, at.h = wide + (cfg.view == 'tiles' and 0 or side * 2), at.row
    end
    at.gap, at.side = gap, side
    return at
end

local CORNERS = { tl = { 0, 0 }, tc = { 0.5, 0 }, tr = { 1, 0 }, bl = { 0, 1 }, bc = { 0.5, 1 }, br = { 1, 1 } }
strip.PLACES = { { 'hud', 'Над HUD' }, { 'tl', 'Слева сверху' }, { 'tc', 'Сверху по центру' }, { 'tr', 'Справа сверху' },
    { 'bl', 'Слева снизу' }, { 'bc', 'Снизу по центру' }, { 'br', 'Справа снизу' }, { 'own', 'Своё место' } }

local function overHud(screen, w) return screen.x - HUD_RIGHT - w, 0 end
local function position(screen, w, h)
    local x, y
    local corner = CORNERS[cfg.place]
    if corner then
        local m = cfg.margin
        x, y = m + (screen.x - w - 2 * m) * corner[1], m + (screen.y - h - 2 * m) * corner[2]
    elseif cfg.place == 'own' then
        x, y = (screen.x - w) * U.clamp(cfg.x, 0, 1), (screen.y - h) * U.clamp(cfg.y, 0, 1)
    else
        x, y = overHud(screen, w)
    end
    return U.clamp(x, 0, max(0, screen.x - w)), U.clamp(y, 0, max(0, screen.y - h))
end

-- В полосе число стоит сразу за подписью, а запас места остаётся после него. В столбике числа ровно по правому краю.
local function drawOne(place, x, y, w, at, alpha)
    local one = place.one
    local left = cfg.view ~= 'column' and x + place.caption + place.space
    if place.caption > 0 then write(x, y, one.caption, 'text2', alpha) end
    if one.item.graph then
        graph(left or x + w - place.value, y + floor(2 * at.k), place.value, at.line - floor(3 * at.k), alpha)
    else
        write(left or x + w - place.text, y, one.text, ink(one), alpha)
        if cfg.bars then bar(one, x, y + at.line - floor(at.k * 0.5), w, at.k, alpha) end
    end
end

local drag
local function paint()
    beat()
    if #shown == 0 then strip.reach = 0 return end
    local screen, at = raw.GetIO().DisplaySize, layout()
    local x, y = position(screen, at.w, at.h)
    if drag then x, y = U.clamp(drag.x, 0, max(0, screen.x - at.w)), U.clamp(drag.y, 0, max(0, screen.y - at.h)) end
    x, y = floor(x), floor(y)
    strip.reach = cfg.place == 'hud' and at.h or 0
    local editing = G.menu.open
    local alpha = cfg.follow and strip.view == 1 and not editing and 0.35 or 1

    raw.SetNextWindowPos(Vec2(x, y))
    raw.SetNextWindowSize(Vec2(at.w + 2, at.h + 2)) -- на пиксель больше: туда ложится тень букв
    ui.im.PushStyleVarFloat(raw.StyleVar.WindowBorderSize, 0)
    ui.im.Begin('##strip', nil, G.overlay.FLAGS + raw.WindowFlags.NoBackground + raw.WindowFlags.NoMove + (editing and 0 or raw.WindowFlags.NoInputs))
    if cfg.view == 'column' then
        if cfg.back > 0 then ui.box(x, y, at.w, at.h, 0x0B1018, cfg.back / 100 * alpha, 3) end
        local top = y + floor(at.side / 2)
        for _, place in ipairs(at.items) do
            drawOne(place, x + at.side, top, at.w - 2 * at.side, at, alpha)
            top = top + at.row + floor(2 * at.k)
        end
    else
        local tiles, left = cfg.view == 'tiles', x + at.side
        if not tiles then plate(x, y, at.w, at.h, alpha) end
        for _, place in ipairs(at.items) do
            if tiles then plate(left - at.side, y, place.w + 2 * at.side, at.h, alpha) end
            drawOne(place, left, y, place.w, at, alpha)
            left = left + place.w + (tiles and at.side * 2 + floor(2 * at.k) or at.gap)
        end
    end
    if editing then
        local dx, dy = ui.drag('##stripdrag', x, y, at.w, at.h)
        local hot = drag or raw.IsItemHovered()
        ui.frame(x, y, at.w, at.h, 'accent', hot and 1 or 0.5, 2)
        if hot then G.blur.clear(0.5) end
        if dx then
            drag = drag or { x = x, y = y }
            drag.x, drag.y = drag.x + dx, drag.y + dy
        end
        if drag and not raw.IsMouseDown(0) then -- отпустили. Рядом с HUD полоска встаёт на своё место сама
            local hx, hy = overHud(screen, at.w)
            if math.abs(x - hx) < 14 and math.abs(y - hy) < 14 then
                cfg.place = 'hud'
            else
                cfg.place, cfg.x, cfg.y = 'own', x / max(screen.x - at.w, 1), y / max(screen.y - at.h, 1)
            end
            drag = nil
            G.store.save()
        end
    else
        drag = nil
    end
    ui.im.End()
    ui.im.PopStyleVar(1)
end

-- Ошибка здесь не должна уносить с собой весь HUD: полоска гаснет, причина в журнале и на странице.
local function broke(why)
    strip.broken = tostring(why)
    U.log('полоска показателей: ' .. strip.broken)
end

G.overlay.add('hud', 'полоска показателей', function()
    return cfg.on and not strip.broken and (strip.view ~= 2 or not cfg.follow or G.menu.open)
end, function()
    local depth = ui.depth()
    local ok, why = pcall(paint)
    if not ok then
        ui.unwind(depth)
        broke(why)
    end
end)

---------------------------------------------------------------------------- ход

local slowAt = 0
local function step(now)
    if now < slowAt then return end
    slowAt = now + 0.1
    strip.view = hud.view()
    local looking = os.clock() < lookTill
    if looking or cfg.on then
        collect(looking)
        sensors.update(now, cfg.every, want)
    end
    -- полоска выше, чем место над HUD: просим страницу опустить его
    local push = cfg.on and cfg.push and cfg.place == 'hud' and not strip.broken and strip.reach and strip.reach > 0
        and max(0, strip.reach + 2 - HUD_TOP) or 0
    if push ~= strip.push then
        strip.push = push
        hud.sendLook()
    end
end

function strip.tick(now)
    if strip.broken then return end
    local ok, why = pcall(step, now)
    if not ok then broke(why) end
end

function strip.toggle()
    cfg.on, strip.broken = not cfg.on, nil
    G.store.save()
    if cfg.on then G.toast.show('Показатели над HUD включены', 'ok') else G.toast.show('Показатели над HUD выключены') end
end

function strip.reset() strip.broken = nil G.store.reset('strip', { on = true }) end

function strip.stop()
    drag, strip.push, strip.reach = nil, 0, 0
    pcall(sensors.stop)
end

G.hotkeys.add { id = 'strip', block = 'hud', title = 'Показатели: показать и скрыть', default = {}, fn = function() strip.toggle() end }

return strip
