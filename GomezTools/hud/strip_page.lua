-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Страница «Мониторинг»: что показывать в полоске над HUD, где и как. Сама полоска в strip.lua.
local G, hud = ...
local U, ui = G.util, G.ui
local raw = require 'mimgui'
local strip = hud.strip
local cfg, sensors = strip.cfg, strip.sensors

local VIEWS  = { { 'line', 'Полоса' }, { 'tiles', 'Плитки' }, { 'column', 'Столбик' } }
local LABELS = { { 'ru', 'Проц' }, { 'en', 'CPU' }, { 'none', 'Без подписей' } }
local COLORS = { { 'white', 'Белый' }, { 'accent', 'Цвет HUD' } }
local FONTS  = { { 'semi', 'Плотный' }, { 'normal', 'Обычный' }, { 'mono', 'Моно' } }
local MEMORY = { { 'percent', '%' }, { 'gb', 'ГБ' }, { 'both', 'Занято и всего' } }
local EVERY  = { { 0.25, '0.25 с' }, { 0.5, '0.5 с' }, { 1, '1 с' }, { 2, '2 с' }, { 5, '5 с' } }

local open -- какой показатель раскрыт
local GEAR = 86

-- Что написать под названием: пояснение и число прямо сейчас.
local function hintOf(item)
    local now = strip.says(item)
    local why = sensors.why[item.id]
    if not why and (item.id == 'gpu' or item.id == 'vram') then why = sensors.why.gpu end
    if not why and (item.id == 'gputemp' or item.id == 'gpufan') then why = sensors.why.gpu or sensors.why.heat end
    if item.graph then return item.about end
    return item.about .. (now and '. Сейчас ' .. now or why and '. Нет данных: ' .. why or '')
end

-- Подпись, цвет и пороги одного показателя.
local function details(item)
    local usual = strip.usual(item)
    ui.field('Своя подпись', usual ~= '' and ('Пусто: обычная, «%s»'):format(usual) or 'Пусто: без подписи', cfg.names, item.id, { max = 16, width = 180 })
    if not item.graph then
        local S, own = ui.S, cfg.tints[item.id]
        ui.row('Свой цвет', own and 'Щёлкни по квадрату, чтобы поменять' or 'Сейчас как у всех. Щёлкни по квадрату, чтобы выбрать', (own and 150 or 28) * S, 28 * S, function(x, y, w)
            if own and ui.buttonAt('##stripcolor' .. item.id, x, y, 112 * S, 'Как у всех') then
                cfg.tints[item.id] = nil
                G.store.save()
            end
            local picked = ui.colorAt('##striptint' .. item.id, x + w - 28 * S, y, 28 * S, own or 'E4E6EA')
            if picked then
                cfg.tints[item.id] = picked
                G.store.save()
            end
        end)
    end
    if item.limits then
        local now, range = strip.limits(item), item.range
        local t = { now[1], now[2] }
        local side = item.down and 'ниже' or 'от'
        local first = ui.slide('Жёлтый ' .. side, 'С какого числа предупреждать', t, 1, range[1], range[2], range[3], '%d')
        local second = ui.slide('Красный ' .. side, nil, t, 2, range[1], range[2], range[3], '%d')
        if first or second then
            -- красный всегда дальше жёлтого
            if item.down then
                if first then t[2] = math.min(t[2], t[1]) else t[1] = math.max(t[1], t[2]) end
            else
                if first then t[2] = math.max(t[2], t[1]) else t[1] = math.min(t[1], t[2]) end
            end
            cfg.limits[item.id] = t
            G.store.save()
        end
    end
end

local function drawItems()
    ui.section('Что показывать')
    local list = strip.order()
    for i, id in ipairs(list) do
        local item, S = strip.byId[id], ui.S
        ui.row(item.name, hintOf(item), (28 + 4 + 28 + 12 + GEAR + 12 + 32) * S, 28 * S, function(x, y)
            local move
            if ui.iconAt('##stripup' .. id, x, y, 'up') and i > 1 then move = -1 end
            if ui.iconAt('##stripdown' .. id, x + 32 * S, y, 'down') and i < #list then move = 1 end
            if ui.buttonAt('##stripmore' .. id, x + 72 * S, y, GEAR * S, open == id and 'Свернуть' or 'Изменить') then open = open ~= id and id or nil end
            if ui.switchAt('##stripshow' .. id, x + (72 + GEAR + 12) * S, y + 5 * S, cfg.show[id]) then
                cfg.show[id] = not cfg.show[id]
                G.store.save()
            end
            if move then
                local moved = U.copyList(list)
                moved[i], moved[i + move] = moved[i + move], moved[i]
                strip.setOrder(moved)
            end
        end)
        if open == id then
            details(item)
            ui.gap(8)
        end
    end
end

local function drawLook()
    ui.section('Вид')
    ui.choice('Как выглядит', nil, VIEWS, cfg, 'view')
    ui.slide('Размер', nil, cfg, 'size', 60, 250, 5, '%d%%')
    ui.choice('Подписи', 'Свою подпись любому показателю можно дать выше, кнопкой «Изменить»', LABELS, cfg, 'labels')
    ui.bool('Знаки после чисел', 'Проценты, «мс» и «ГБ»', cfg, 'units')
    ui.choice('Память показывать', nil, MEMORY, cfg, 'memory')
    ui.choice('Шрифт', nil, FONTS, cfg, 'font')
    ui.choice('Цвет чисел', nil, COLORS, cfg, 'colors')
    ui.bool('Подсвечивать перегрузку', 'Число желтеет и краснеет. С какого места, решаешь сам: «Изменить» у показателя', cfg, 'alarm')
    ui.bool('Линии нагрузки', 'Тонкая линия под числом: видно, сколько осталось до предела', cfg, 'bars')
    ui.slide('Фон', nil, cfg, 'back', 0, 100, 5, function(v) return v == 0 and 'нет' or ('%d%%'):format(v) end)
    ui.bool('Тень у букв', 'Без неё на светлом небе не прочитать', cfg, 'shadow')
    ui.slide('Расстояние между показателями', nil, cfg, 'gap', 2, 40, 1, '%d')
end

local function drawPlace()
    ui.section('Место')
    ui.note('Пока открыто меню, полоску можно тащить мышкой куда угодно. Поднесёшь к HUD, и она встанет над ним сама.')
    ui.select('Где', nil, strip.PLACES, cfg, 'place', 200)
    if cfg.place == 'hud' then
        ui.bool('Опускать HUD, если тесно', 'Над HUD всего 14 пикселей. Крупная полоска сдвинет его ниже, а не закроет', cfg, 'push')
    elseif cfg.place ~= 'own' then
        ui.slide('Отступ от края', nil, cfg, 'margin', 0, 200, 1, '%d')
    end
    ui.bool('Прятать вместе с HUD', 'Клавиша ' .. G.hotkeys.text('hud_view') .. ' приглушает и прячет её вместе с остальным', cfg, 'follow')
    ui.hotkey('strip')
end

local function drawSource()
    ui.section('Замеры')
    ui.choice('Обновлять раз в', 'Чаще: числа живее, но прыгают', EVERY, cfg, 'every')
    ui.value('Видеокарта', nil, sensors.card or sensors.why.gpu or 'ещё не смотрел', sensors.card and 'text' or 'text3')
    if sensors.pingFrom then
        ui.value('Пинг', sensors.pingFrom == 'own' and 'Свой замер, раз в две секунды' or 'Из таблицы игроков, как в TAB, раз в шесть секунд',
            strip.says(strip.byId.ping) or 'жду ответа', sensors.now.ping and 'text' or 'text3')
    end
    ui.gap(8)
    ui.note('Числа берутся у самой Windows, драйверы и чужие программы не нужны. Температуру процессора она программам не отдаёт, поэтому её здесь нет.', 'text3')
end

local function draw()
    strip.look()
    strip.beat()
    ui.gap(16)
    if strip.broken then
        if ui.card('Полоска остановилась из-за ошибки, остальной HUD работает. Текст ошибки есть в moonloader.log.', 'err', 'Включить снова') then strip.broken = nil end
        ui.note(U.cut(strip.broken or '', 400), 'text3')
    end
    ui.bool('Показывать полоску', 'ФПС, видеокарта, процессор, память и пинг над HUD. Быстро: /gomez fps', cfg, 'on')
    drawItems()
    drawLook()
    drawPlace()
    drawSource()
    ui.gap(16)
end

local function footer()
    local x, y = ui.place()
    if ui.buttonAt('##stripreset', x, y, nil, 'Сбросить') then
        open = nil
        strip.reset()
    end
end

return { draw = draw, footer = footer }
