-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Вкладка «HUD»: оформление, радар и браузер. Здесь всё, что раньше было в меню самого
-- HUD и в его командах. Настройки живут в двигателе: страница их показывает и просит поменять.
local G, hud = ...
local U, ui, theme = G.util, G.ui, G.theme
local raw = require 'mimgui'
local Vec2 = raw.ImVec2
local frames = G.load('hud/frames')
local drawCars = G.load('hud/cars_page', hud)
local monitor = G.load('hud/strip_page', hud)

local STYLES  = { { 1, 'Классический' }, { 2, 'Кибер' }, { 3, 'Зимний' } }
local NUMBERS = { { 1, '$125.6кк' }, { 2, '$125.603.946' } }
local FRAMES  = { { 'alt', 'Альтушный' }, { 'winter', 'Зимний' }, { 'tactical', 'Тактический' }, { 'none', 'Без рамок' } }
local RADAR   = { { 'follow', 'Как у окон' }, unpack(FRAMES) }
local INSIDE  = 0x0E1014 -- фон окон HUD на экране

local STATE = {
    NOT_READY         = { 'HUD появится после входа в игру.', 'text3' },
    INSTALLING        = { 'HUD загружается…', 'warn' },
    WAITING_FOR_READY = { 'HUD загружается…', 'warn' },
    RECOVERY_PENDING  = { 'HUD перезагружается…', 'warn' },
    FAILED            = { 'HUD не загрузился. Нажми «Перезагрузить» внизу страницы.', 'err' },
    DISCONNECTED      = { 'HUD появится после входа в игру.', 'text3' },
}

------------------------------------------------------------------ строки настроек

local function apply(fn, value)
    G.blur.clear() -- видно, что меняется на экране
    hud.call(function(env) fn(env, value) end, true)
end
local function widget(field) return function(env, value) env.HudApi.setWidgets { [field] = value } end end

local function pick(label, hint, items, value, fn)
    local t = { value = value }
    if ui.choice(label, hint, items, t, 'value') then apply(fn, t.value) end
end

local function switch(label, hint, value, fn)
    local t = { value = value and true or false }
    if ui.bool(label, hint, t, 'value') then apply(fn, t.value) end
end

-- Ползунок. Пока его держат, новое число видно в меню (moved), а HUD получит его и запишет на
-- диск, когда отпустят. tune добавляет кнопки − и +: ими можно попасть ровно в точку.
local moved, repeatAt = {}, 0
local function step(id, x, y, icon, by)
    ui.iconAt(id, x, y, icon)
    local now = os.clock()
    if raw.IsItemActivated() then repeatAt = now + 0.4 return by end
    if raw.IsItemActive() and now >= repeatAt then repeatAt = now + 0.05 return by end
    return 0
end

local function slide(label, hint, value, low, high, by, format, fn, tune)
    local S, before = ui.S, moved[label] or value
    local track, valueW, button = (tune and 220 or 268) * S, 64 * S, tune and 36 * S or 0
    ui.row(label, hint, track + valueW + button * 2, 28 * S, function(x, y, w)
        local now = ui.sliderAt('##' .. label, x + button, y + 4 * S, track, before, low, high, by)
        if tune then
            now = now + step('##less' .. label, x, y, 'minus', -by) + step('##more' .. label, x + button + track + 8 * S, y, 'plus', by)
        end
        if now ~= before then moved[label] = U.clamp(now, low, high) end
        if moved[label] then G.blur.clear(0.8) end
        local text = type(format) == 'function' and format(now) or format:format(now)
        local tw, th = ui.measure(text, 'mono')
        ui.text(x + w - tw, y + (28 * S - th) / 2, text, 'text', 'mono', ui.dim())
    end)
    if moved[label] and not raw.IsMouseDown(0) then
        apply(fn, moved[label])
        moved[label] = nil
    end
    return moved[label] or value
end

local function waiting(state)
    if state then return false end
    ui.gap(16)
    ui.card('HUD запускается…', 'text3')
    return true
end

----------------------------------------------------------- «Сбросить» и «Вернуть как было»

local FIELDS = { 'enabled', 'theme', 'frameStyle', 'frameAnim', 'glow', 'damage.enabled', 'payday.enabled', 'time.enabled',
    'radar.enabled', 'radar.frameStyle', 'radar.scale', 'radar.offsetX', 'radar.offsetY' }
local LOOK  = { theme = 'amethyst', frameStyle = 'tactical', frameAnim = true, glow = 60, numbers = 1, smooth = true, size = 100, speedo = 100,
    speedoKind = 'usual', speedoFx = true, cosmoFx = 100, cosmoDense = 35, winterPower = 'mid', sakuraPower = 'mid', myCar = true, carNotice = true, effects = true }
local PLACE = { ['radar.frameStyle'] = 'follow', ['radar.scale'] = 100, ['radar.offsetX'] = 0, ['radar.offsetY'] = 0 }

local SETTERS = { -- то, что хранится не вместе с рамками окон
    style         = function(env, value) env.setHudStyleCmd(value) end,
    numbers       = function(env, value) env.setNumberFormatCmd(value) end,
    snow          = function(env, value) env.HudApi.setSnow(value) end,
    staminaHidden = function(env) env.HudApi.toggleStamina() end,
    speedoCompact = function(env) env.toggleSpeedoCompactCmd() end,
    smooth        = function(_, value) hud.setLook('smooth', value) end,
    size          = function(_, value) hud.setLook('size', value) end,
    carNotice     = function(_, value) hud.setLook('carNotice', value) end,
    effects       = function(_, value) hud.setLook('effects', value) end,
    speedo        = function(_, value) hud.setLook('speedo', value) end,
    speedoKind    = function(_, value) hud.cosmo.pick(value) end,
    speedoFx      = function(_, value) hud.cosmo.setAround(value) end,
    cosmoFx       = function(_, value) hud.cosmo.set('fx', value) end,
    cosmoDense    = function(_, value) hud.cosmo.set('dense', value) end,
    winterPower   = function(_, value) hud.cosmo.setPower('winter', value) end,
    sakuraPower   = function(_, value) hud.cosmo.setPower('sakura', value) end,
    myCar         = function(_, value) hud.cosmo.setCar(value) end,
}

local function read(state)
    local all = {}
    for _, field in ipairs(FIELDS) do
        local group, name = field:match('^(%w+)%.(%w+)$')
        if group then all[field] = state.config[group][name] else all[field] = state.config[field] end
    end
    for name in pairs(SETTERS) do all[name] = state[name] end
    return all
end

local function different(now, target)
    for field, value in pairs(target) do if now[field] ~= value then return true end end
    return false
end

local function put(now, target)
    local widgets = {}
    for field, value in pairs(target) do
        if now[field] ~= value then
            if SETTERS[field] then apply(SETTERS[field], value) else widgets[field] = value end
        end
    end
    if next(widgets) then hud.call(function(env) env.HudApi.setWidgets(widgets) end, true) end
end

local before -- всё, что было при открытии меню
function hud.opened() before, hud.calibrating = nil, false end

local function footer(defaults)
    return function()
        local state = hud.state()
        if not state then return end
        local now = read(state)
        before = before or now
        local x, y = ui.place()
        local w
        ui.disabled(not different(now, defaults), function()
            local pressed
            pressed, w = ui.buttonAt('##reset', x, y, nil, 'Сбросить')
            if pressed then put(now, defaults) end
        end)
        ui.disabled(not different(now, before), function()
            if ui.buttonAt('##revert', x + w + 8 * ui.S, y, nil, 'Вернуть как было') then put(now, before) end
        end)
    end
end

--------------------------------------------------------------------- предпросмотр

local function windowStyle(config) return config.enabled and config.frameStyle or 'none' end
local function radarStyle(config)
    if not (config.enabled and config.radar.enabled) then return 'none' end
    return config.radar.frameStyle == 'follow' and config.frameStyle or config.radar.frameStyle
end

local PRESET = { 0xFD0000, 0x00E676, 0x6CC4B0 } -- цвет здоровья в пресетах

local function preview(state, glow)
    local S, config = ui.S, state.config
    local x, y, w = ui.place()
    local h = 112 * S
    local o = { k = S, rgb = frames.color(config.theme), glow = glow / 100, anim = config.frameAnim }
    ui.box(x, y, w, h, 'surface')
    ui.frame(x, y, w, h, 'line')

    -- деньги, здоровье, сытость
    local left, top = x + 32 * S, y + h / 2 - 20 * S
    ui.text(left, top, state.numbers == 2 and '$125.603.946' or '$125.6кк', 'text', 'mono')
    for i, bar in ipairs { { 0.78, PRESET[state.style] or PRESET[1] }, { 0.54, 0xFEB800 } } do
        local by = top + 14 * S + i * 10 * S
        ui.box(left, by, 152 * S, 6 * S, 'bg', 1, 2)
        ui.box(left, by, 152 * S * bar[1], 6 * S, bar[2], 1, 2)
    end

    local ww, wh = 132 * S, 54 * S
    local wx, wy = x + (w - ww) / 2, y + (h - wh) / 2
    ui.box(wx, wy, ww, wh, INSIDE, 1, 0)
    ui.text(wx + 12 * S, wy + 8 * S, 'До зарплаты', 'text2', 'small')
    ui.text(wx + 12 * S, wy + 26 * S, '24:16', 'text', 'mono')
    frames.draw(windowStyle(config), wx, wy, ww, wh, o)

    local size = 64 * S
    local rx, ry = x + w - 32 * S - size, y + (h - size) / 2
    local tw, th = ui.measure('Радар', 'small')
    ui.box(rx, ry, size, size, INSIDE, 1, 0)
    ui.text(rx + (size - tw) / 2, ry + (size - th) / 2, 'Радар', 'text3', 'small')
    frames.draw(radarStyle(config), rx, ry, size, size, o)
    ui.finish(x, y, w, h + 8 * S)
end

-- Карточки со стилями рамок: в каждой настоящая рамка в миниатюре.
local function cards(id, items, current, config, glow, hostW, field)
    local S = ui.S
    local x, y, w = ui.place()
    local gap, h, host = 8 * S, 108 * S, hostW * S
    local cw = (w - gap * (#items - 1)) / #items
    for i, item in ipairs(items) do
        local at, on = x + (i - 1) * (cw + gap), item[1] == current
        local pressed, hovered = ui.zone('##' .. id .. i, at, y, cw, h)
        local key = raw.GetIDStr('##' .. id .. i)
        local hot, chosen = ui.hot(key, hovered), ui.anim(key, on and 1 or 0, 18)
        if hot + chosen > 0 then ui.box(at, y, cw, h, 'surface', ui.dim(math.max(hot, chosen))) end
        ui.frame(at, y, cw, h, theme.mix('line', 'text3', hot), ui.dim())
        local bx, by = at + (cw - host) / 2, y + 20 * S
        ui.box(bx, by, host, 44 * S, INSIDE, ui.dim(), 0)
        frames.draw(item[1] == 'follow' and config.frameStyle or item[1], bx, by, host, 44 * S,
            { k = S, rgb = frames.color(config.theme), glow = glow / 100, alpha = ui.dim() })
        local tw = ui.measure(item[2], 'small')
        ui.text(at + (cw - tw) / 2, y + h - 25 * S, item[2], theme.mix('text2', 'text', math.max(hot, chosen)), 'small', ui.dim())
        if chosen > 0 then -- полоска выбранного раскрывается от середины
            local half = cw / 2 * chosen
            ui.list():AddRectFilled(Vec2(at + cw / 2 - half, y + h - 2 * S), Vec2(at + cw / 2 + half, y + h), ui.c('accent', ui.dim(chosen)))
        end
        if pressed and not on then apply(widget(field), item[1]) end
    end
    ui.finish(x, y, w, h + 12 * S)
end

--------------------------------------------------------------------- оформление

local sized, sizedAt = nil, 0 -- какие размеры показаны на экране, пока держат ползунок
local function drawSize(state)
    ui.section('Прорисовка и размер')
    switch('Гладкие рамки', 'Косые края без лесенки, цифры чётче. Без них размер всегда обычный', state.smooth, SETTERS.smooth)
    ui.disabled(not state.smooth, function()
        local size = slide('Размер HUD', nil, state.size, 50, 200, 1, '%d%%', SETTERS.size, true)
        local speedo = slide('Размер спидометра', nil, state.speedo, 50, 200, 1, '%d%%', SETTERS.speedo, true)
        local now, key = os.clock(), size .. ' ' .. speedo
        if not (moved['Размер HUD'] or moved['Размер спидометра']) then
            sized = nil
        elseif sized ~= key and now - sizedAt > 0.05 then
            sized, sizedAt = key, now
            hud.showLook(size, speedo)
        end
    end)
end

local ABOUT_KIND = {
    usual  = '«Космос», «Зима» и «Сакура»: большая приборка и эффекты вокруг экрана, их рисует видеокарта',
    cosmo  = '3D-приборка и эффекты полёта по краям экрана, пока ты за рулём',
    winter = 'Ледяная приборка, внутри едет твоя машина, а навстречу летит снег',
    sakura = 'Приборка под крышей японских ворот, внутри едет твоя машина, а навстречу летят лепестки',
}

-- Спидометр: обычный из hud.js или те, что рисует видеокарта (hud\cosmo.lua). Пока держат ползунок, на экране уже новое число.
local tried, triedAt = nil, 0
local AROUND = { cosmo = 'Звёзды, камни и цвета по краям', winter = 'Снег, ветер и иней', sakura = 'Лепестки, ветви и ветер' }
local function drawSpeedo(state)
    ui.section('Спидометр')
    local kind = state.speedoKind
    pick('Вид спидометра', ABOUT_KIND[kind] or ABOUT_KIND.usual, hud.cosmo.KINDS, kind, SETTERS.speedoKind)
    if kind == 'usual' then return end
    switch('Эффекты вокруг экрана', AROUND[kind] .. '. Выключи, и останется только сама приборка, это легче всего для видеокарты', state.speedoFx, SETTERS.speedoFx)
    if kind == 'winter' or kind == 'sakura' then
        local winter = kind == 'winter'
        if state.speedoFx then pick(winter and 'Сила снега' or 'Сила лепестков', (winter and 'Сколько снега и ветра летит навстречу' or 'Сколько лепестков и веток летит навстречу') .. '. «Лёгкая» легче всего и для видеокарты',
            hud.cosmo.POWERS, winter and state.winterPower or state.sakuraPower, winter and SETTERS.winterPower or SETTERS.sakuraPower) end
        switch('Моя машина в приборке', 'Берёт модель прямо из игры, со своим цветом. Выключи, и будет обычный седан', state.myCar, SETTERS.myCar)
        local text, color = hud.cosmo.status()
        ui.value('Сейчас', nil, text, color)
        text, color = hud.cosmo.carStatus()
        ui.value('Твоя машина', nil, text, color)
        return
    end
    if not state.speedoFx then
        local text, color = hud.cosmo.status()
        ui.value('Сейчас', nil, text, color)
        return
    end
    local fx = slide('Сила эффектов', 'Насколько яркие полосы, камни и цвета вокруг экрана', state.cosmoFx, 0, 100, 5, '%d%%', SETTERS.cosmoFx)
    local dense = slide('Плотность эффектов', 'Меньше: прозрачные и светятся. Больше: яркие, но сильнее закрывают игру', state.cosmoDense, 0, 100, 5, '%d%%', SETTERS.cosmoDense)
    local text, color = hud.cosmo.status()
    ui.value('Сейчас', nil, text, color)
    local now, field = os.clock(), moved['Сила эффектов'] and 'fx' or moved['Плотность эффектов'] and 'dense'
    local value = field == 'fx' and fx or dense
    if not field then
        tried = nil
    elseif tried ~= value and now - triedAt > 0.05 then
        tried, triedAt = value, now
        hud.cosmo.set(field, value, true)
    end
end

local function drawLook()
    local state = hud.state()
    if waiting(state) then return end
    local config = state.config
    local glow = moved['Свечение'] or config.glow
    ui.gap(16)
    if hud.missing.ArzBridge then
        ui.card('Потерялся файл hud\\arz\\ArzBridge.lua, часть настроек не дойдёт до экрана. Поставь GomezTools заново.', 'err')
    end
    local problem = STATE[state.state]
    if problem then ui.card(problem[1], problem[2]) end
    preview(state, glow)

    pick('Пресет', 'Вид самого HUD: деньги, здоровье, сытость', STYLES, state.style, SETTERS.style)
    local colors = theme.byName(config.theme)
    local color = ui.swatches('Цвет акцента', (colors and colors.name .. '. ' or '') .. 'Рамки, баннер онлайна, это меню и остров OBS', theme.ACCENTS, config.theme)
    if color then apply(widget 'theme', color) end

    drawSize(state)
    drawSpeedo(state)

    ui.section('Состояние машины')
    switch('Плашка над спидометром', 'Скажет, когда пора в сервис или на заправку. Выключишь, вернётся старое окно', state.carNotice, SETTERS.carNotice)
    if state.carNotice and ui.action('Как это выглядит', 'Покажет плашку на пару секунд', 'Показать') then hud.showNotice() end

    ui.section('Рамки окон')
    switch('Рамки в стиле HUD', state.style == 3 and config.frameStyle ~= 'winter' and 'К пресету «Зимний» подходит рамка «Зимний»'
        or 'Урон, PayDay, время и радар', config.enabled, widget 'enabled')
    ui.disabled(not config.enabled, function()
        cards('frame', FRAMES, config.frameStyle, config, glow, 86, 'frameStyle')
        switch('Анимация рамок', 'Искры, блик по льду, скан: тихо, раз в 5–7 секунд', config.frameAnim, widget 'frameAnim')
        slide('Свечение', nil, config.glow, 0, 100, 1, '%d%%', widget 'glow')
        switch('Окно урона', nil, config.damage.enabled, widget 'damage.enabled')
        switch('Окно PayDay', nil, config.payday.enabled, widget 'payday.enabled')
        switch('Окно времени', 'Команда /time', config.time.enabled, widget 'time.enabled')
    end)

    ui.section('Показатели')
    pick('Формат чисел', nil, NUMBERS, state.numbers, SETTERS.numbers)
    slide('Снег', 'Только в пресете «Зимний»', state.snow, 0, 10, 1, '%d', SETTERS.snow)
    switch('Полоска выносливости', nil, not state.staminaHidden, SETTERS.staminaHidden)
    switch('Время эликсиров', 'Слева от оружия. Выпил, и тулс один раз сам смотрит /stats, окно не появится', state.effects, SETTERS.effects)
    if state.effects and ui.action('Пример эликсиров', 'Полоски появятся на несколько секунд, пить ничего не нужно', 'Показать') then hud.showEffects() end
    switch('Компактный спидометр', nil, state.speedoCompact, SETTERS.speedoCompact)
    local flash = { on = hud.cfg.flash }
    if ui.bool('Вспышка при изменении', 'Значок показателя коротко загорается, когда меняется', flash, 'on') then hud.setFlash(flash.on) end
    ui.hotkey('hud_view')
    if ui.action('HUD на экране', 'Если пропал или сломался', 'Перезагрузить') then
        hud.call(function(env) env.injectCustomHud(true, 'manual_rehud') end)
    end
end

-------------------------------------------------------------------------- радар

local shown, shownAt = nil, 0 -- что показано на странице, пока держат ползунок
local function drawRadar()
    local state = hud.state()
    if waiting(state) then return end
    local config, radar = state.config, state.config.radar
    ui.gap(16)
    if not config.enabled and ui.card('Рамки окон выключены, поэтому рамки радара тоже нет.', 'warn', 'Включить рамки') then
        apply(widget 'enabled', true)
    end
    ui.disabled(not config.enabled, function()
        switch('Рамка радара', nil, radar.enabled, widget 'radar.enabled')
        ui.disabled(not radar.enabled, function()
            cards('radar', RADAR, radar.frameStyle, config, config.glow, 64, 'radar.frameStyle')

            ui.section('Место и размер')
            local scale = slide('Размер', nil, radar.scale, 40, 200, 1, '%d%%', widget 'radar.scale', true)
            local x = slide('Сдвиг по горизонтали', nil, radar.offsetX, -300, 300, 1, '%d px', widget 'radar.offsetX', true)
            local y = slide('Сдвиг по вертикали', nil, radar.offsetY, -300, 300, 1, '%d px', widget 'radar.offsetY', true)
            local now = os.clock()
            local key = ('%d %d %d'):format(scale, x, y)
            if next(moved) and shown ~= key and now - shownAt > 0.03 then
                shown, shownAt = key, now
                hud.call(function(env) env.HudApi.previewRadar(scale, x, y) end, true)
            elseif not next(moved) then
                shown = nil
            end
            ui.bool('Калибровочная рамка', 'Показывает точные границы, пока открыта эта страница', hud, 'calibrating')
        end)
    end)
    if hud.calibrating and config.enabled and radar.enabled then hud.hold('calibrate') G.blur.clear(0.3) end
    ui.gap(8)
end

----------------------------------------------------------------------- браузер

-- Показатель: до good зелёный, до bad жёлтый, дальше красный.
local function level(value, good, bad) return value < good and 'ok' or value < bad and 'warn' or 'err' end

local function drawAnimations(data)
    local S = ui.S
    for _, item in ipairs(data.anims or {}) do
        local x, y, w = ui.place()
        local kind = item.kind == 'css' and 'CSS' or item.kind == 'transition' and 'переход' or 'JS'
        local name = ('%s %s%s'):format(kind, tostring(item.name), (item.n or 1) > 1 and (' ×%d'):format(item.n) or '')
        local time = (item.loop and 'по кругу' or 'один раз') .. ((item.dur or 0) > 0 and (', %d мс'):format(item.dur) or '')
        local tw = ui.measure(time, 'small')
        ui.text(x, y, item.own and 'наша' or 'Аризона', item.own and 'text3' or 'warn', 'small')
        ui.text(x + 64 * S, y, U.cut(name, 44), 'text', 'small')
        ui.text(x + 340 * S, y, U.cut(tostring(item.el), 40), 'text3', 'small')
        ui.text(x + w - tw, y, time, 'text3', 'small')
        ui.finish(x, y, w, 19 * S)
    end
    if (data.animMore or 0) > 0 then ui.note(('и ещё %d'):format(data.animMore), 'text3') end
    if #(data.anims or {}) > 0 then ui.gap(8) end
end

local function drawBrowser()
    local state = hud.state()
    if waiting(state) then return end
    ui.section('Разгрузка')
    switch('Лайт-режим Аризоны', 'Окна самой Аризоны без анимаций и размытия фона', state.lite, function(env, value) env.ArzHudLite.set(value, true) end)
    switch('Эко-режим HUD', 'Без бесконечных декоративных анимаций в HUD', state.eco, function(env, value) env.ArzHudEco.set(value, true) end)

    hud.hold('stats')
    local data = hud.stats and os.clock() - hud.statsAt < 5 and hud.stats or nil
    ui.section(data and 'Сейчас' or state.state == 'READY' and 'Сейчас: измеряю…' or 'Сейчас: HUD ещё не загружен')
    local function show(label, hint, value, color) ui.value(label, hint, data and value() or '—', data and color and color() or data and 'text' or 'text3') end
    show('Кадров в секунду', 'Потолок браузера: пока открыта эта страница, замер сам рисует каждый кадр',
        function() return ('%d'):format(data.fps) end, function() return data.fps >= 50 and 'ok' or data.fps >= 25 and 'warn' or 'err' end)
    show('Задержка', 'Насколько опаздывают таймеры, среднее и самое большое за 5 секунд',
        function() return ('%.1f / %d мс'):format(data.lagAvg, data.lagMax) end, function() return level(data.lagMax, 30, 100) end)
    show('Подвисания за минуту', 'Дольше 50 мс, самое долгое в скобках',
        function() return data.long < 0 and 'нет данных' or data.long == 0 and '0' or ('%d (%d мс)'):format(data.long, data.longest) end,
        function() return data.long < 0 and 'text3' or data.long == 0 and 'ok' or data.long < 10 and data.longest < 200 and 'warn' or 'err' end)
    show('Память', 'Занято скриптами страницы из доступного',
        function() return data.memLimit and ('%d из %d МБ'):format(data.memUsed, data.memLimit) or 'нет данных' end,
        function() return data.memLimit and level(data.memUsed / data.memLimit, 0.6, 0.85) or 'text3' end)
    show('Анимации', 'Каждая заставляет браузер перерисовывать кадр',
        function() return ('Аризона %d, HUD %d'):format(data.animGame, data.animOwn) end,
        function() return data.animGame > 0 and 'err' or data.animOwn > 0 and 'warn' or 'ok' end)
    if data then drawAnimations(data) end
    show('Видео играет', nil, function() return ('%d из %d'):format(data.playing, data.videos) end, function() return data.playing > 0 and 'warn' or 'ok' end)
    show('Элементов на странице', nil, function() return U.dots(data.dom) end, function() return level(data.dom, 3000, 8000) end)
    show('Браузер', nil, function()
        return ('Chromium %s, %d×%d%s, ядер %s'):format(data.engine ~= '' and data.engine or '?', data.w, data.h,
            data.dpr ~= 1 and (' @%gx'):format(data.dpr) or '', data.cpu > 0 and tostring(data.cpu) or '?')
    end)

    ui.section('Если что-то не так')
    local debug, link = hud.details()
    switch('Подробный журнал', 'Больше записей HUD в moonloader.log', debug, function(env, value) env.HudApi.debug(value) end)
    local good = link.bridgeState == 'CONNECTED' and link.widgetsReady and link.radarReady
    ui.value('Связь со страницей', ('Мост %s, окна %s, радар %s, повторов %d, ошибок %d'):format(link.bridgeState, link.widgetsReady and 'готовы' or 'ждут',
        link.radarReady and 'готов' or 'ждёт', link.retries, link.errors), good and 'есть' or 'нет', good and 'ok' or 'warn')
    if ui.action('Снимок слоёв страницы', 'Через 5 секунд запишется в cef\\!CEFHOST.txt, успей открыть нужное окно Аризоны', 'Снять') then
        G.menu.hide()
        hud.command('huddump')
    end
    if state.devtools and ui.action('Панель разработчика', nil, 'Открыть') then
        G.menu.hide()
        hud.call(function(env) env.cmdDevToolsToggle() end)
    end
end

return {
    { id = 'look',    title = 'Оформление', about = 'Вид, рамки, шрифт и размер HUD', draw = drawLook,  footer = footer(LOOK) },
    { id = 'strip',   title = 'Мониторинг', about = 'ФПС, видеокарта, процессор, память и пинг над HUD', draw = monitor.draw, footer = monitor.footer },
    { id = 'cars',    title = 'Машины', about = 'Скорость, тюнинг и база машин',     draw = drawCars },
    { id = 'radar',   title = 'Радар', about = 'Рамка вокруг карты и её место',      draw = drawRadar, footer = footer(PLACE) },
    { id = 'browser', title = 'Браузер', about = 'Как дела у страницы HUD внутри игры',    draw = drawBrowser },
}
