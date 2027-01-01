-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Чтобы новое находили сами: страница «Что нового», метки «новое» в панели и у самой строки, плашка с кнопкой
-- «Обновить» над разделами.
-- Вышла заметная функция: допиши её в LIST, самое интересное сверху. Метка гаснет, как только страницу открыли. Кто
-- пропустил несколько версий, увидит всё, что появилось после его прежней.
local G = ...
local U, ui, theme = G.util, G.ui, G.theme
local raw = require 'mimgui'
local Vec2 = raw.ImVec2
local floor, max, min, sin = math.floor, math.max, math.min, math.sin

local fresh = { row = nil, tall = 0 } -- row: какая строка на открытой странице новая, tall: сколько места занимает плашка
local newer = G.updater.newer

local OLDEST = '1.19' -- сам раздел появился в 1.20: первый раз показываем и то, что вышло чуть раньше, его не находили
local cfg = G.store.section('fresh', { version = '', from = '', left = '', open = false })

------------------------------------------------------------------- картинки новинок

local pics = {}

-- Стили окон сменяют друг друга, вокруг падают лепестки.
function pics.dialogs(x, y, w, h)
    local S, now, M = ui.S, ui.lively() and os.clock() or 1, G.byId.dialogs
    local list, SHOW = M.looks.list, 2.4
    local n, part = floor(now / SHOW), now / SHOW % 1
    local bw, bh = 122 * S, 74 * S
    local bx, by = floor(x + (w - bw) / 2), floor(y + (h - bh) / 2)
    local before = theme.alpha
    M.preview(M.looks.tuned(list[n % #list + 1]), bx, by, bw, bh, 0)
    if part > 0.85 then
        theme.alpha = before * (part - 0.85) / 0.15
        M.preview(M.looks.tuned(list[(n + 1) % #list + 1]), bx, by, bw, bh, 0)
        theme.alpha = before
    end
    for i = 0, 8 do
        local at = (now * (0.11 + i % 3 * 0.025) + i * 0.37) % 1
        local px = x + ((i * 0.137 + 0.06) % 1) * w + sin(now * 1.3 + i * 2) * 7 * S
        ui.list():AddCircleFilled(Vec2(px, y + at * h), (1.6 + i % 3 * 0.5) * S, ui.c(i % 2 == 0 and 0xFFC9DE or 0xFF9FC6, 0.9 * min(1, at * 6, (1 - at) * 6)), 10)
    end
end

-- Сел в машину, и настройки встали сами.
function pics.tune(x, y, w, h)
    local S = ui.S
    local at = ui.lively() and os.clock() % 5 or 3
    local bw, line = 164 * S, 19 * S
    local bx, by = floor(x + (w - bw) / 2), floor(y + h / 2 - 41 * S)
    local lit = U.clamp((at - 0.9) * 4, 0, 1)
    G.load('core/icons').draw('tune', bx + bw / 2 - 17 * S, by - (at < 0.5 and ui.lively() and sin(at * 40) * 1.2 * S or 0), 34 * S, theme.mix('text3', 'accent', lit))
    for i, row in ipairs { { 'Стиль езды', 'Sport' }, { 'Дрифт', 'включён' } } do
        local on = U.clamp((at - 0.5 - i * 0.55) * 5, 0, 1) * U.clamp((5 - at) * 4, 0, 1)
        local text = on > 0.5 and row[2] or 'обычный'
        local ty = by + 42 * S + (i - 1) * line
        ui.text(bx, ty, row[1], 'text2', 'small')
        ui.text(bx + bw - ui.measure(text, 'small'), ty, text, theme.mix('text3', 'accent', on), 'small')
    end
end

-- Кусочек полоски. ФПС настоящий, остальное тоже, если полоска уже включена, а пока она выключена, это пример.
function pics.strip(x, y, w, h)
    local S, strip = ui.S, G.byId.hud.strip
    local parts, wide = { { 'ФПС', ('%d'):format(raw.GetIO().Framerate + 0.5) } }, 22 * S
    for _, one in ipairs { { 'gpu', 'Видео', '64%' }, { 'ping', 'Пинг', '38' } } do
        local value = one[3]
        for _, item in ipairs(strip.ITEMS) do if item.id == one[1] then value = strip.says(item) or value end end
        parts[#parts + 1] = { one[2], value }
    end
    for _, part in ipairs(parts) do wide = wide + ui.measure(part[1], 'small') + ui.measure(part[2], 'small') + 5 * S end
    wide = wide + (#parts - 1) * 12 * S
    local _, th = ui.measure('А', 'small')
    local bh = th + 12 * S
    local at, by = floor(x + (w - wide) / 2), floor(y + (h - bh) / 2)
    ui.box(at, by, wide, bh, 'bg', 0.95, 4)
    ui.frame(at, by, wide, bh, 'line')
    at = at + 11 * S
    for _, part in ipairs(parts) do
        ui.text(at, by + 6 * S, part[1], 'text2', 'small')
        at = at + ui.measure(part[1], 'small') + 5 * S
        ui.text(at, by + 6 * S, part[2], 'ok', 'small')
        at = at + ui.measure(part[2], 'small') + 12 * S
    end
end

-------------------------------------------------------------------------- новинки

-- v: в какой версии появилось, tab и page: где лежит, row: какую строку там подсветить, pic: чем показать.
-- on и turn: переключатель прямо на карточке. Первая в списке большая, у неё title в две строки.
local LIST = {
    { id = 'ring', v = '1.19.2', tab = 'dialogs', page = 'ring', row = 'Аура', title = { 'Таймер действия', 'и аура «Аниме»' },
        text = 'Вместо белого кольца: комета, круг света под ногами или полоса. Вид выбираешь сам' },
    { id = 'dialogs', v = '1.19.1', tab = 'dialogs', page = 'look', title = 'Диалоги в своём стиле', text = 'Девять видов окон Аризоны, вокруг идёт снег или летит сакура', pic = pics.dialogs },
    { id = 'tune', v = '1.19.1', tab = 'tune', page = 'main', row = 'Стиль езды', title = 'Автонастройка машины', text = 'Сел за руль, и она сама ставит стиль езды и дрифт', pic = pics.tune },
    { id = 'strip', v = '1.19.1', tab = 'hud', page = 'strip', title = 'Мониторинг над HUD', text = 'ФПС, видеокарта и пинг всегда на виду', pic = pics.strip,
        on = function() return G.byId.hud.strip.cfg.on end, turn = function() G.byId.hud.strip.toggle() end },
}

-- Что ещё не смотрели: имена через запятую, чтобы настройки читались и прежней версией.
local left = {}
for id in cfg.left:gmatch('%w+') do left[id] = true end
local function keep()
    local names = {}
    for _, item in ipairs(LIST) do if left[item.id] then names[#names + 1] = item.id end end
    cfg.left = table.concat(names, ',')
    G.store.save()
end

if cfg.version ~= G.version then
    local since, added = cfg.version, false
    if since == '' then since = G.store.firstRun and G.version or OLDEST end -- поставил впервые: для него всё одинаково новое
    for _, item in ipairs(LIST) do
        if newer(item.v, since) then left[item.id], added = true, true end
    end
    cfg.version, cfg.from = G.version, G.updater.was or ''
    if added then cfg.open = true end
    keep()
end

local function here(item) return G.byId[item.tab] ~= nil end -- раздел мог не загрузиться

function fresh.count()
    local n = 0
    for _, item in ipairs(LIST) do if left[item.id] and here(item) then n = n + 1 end end
    return n
end

-- Снова отметить всё новым: для раздела «Проверка» у автора.
function fresh.again()
    for _, item in ipairs(LIST) do left[item.id] = true end
    cfg.open = true
    keep()
end

-- Есть ли новое в разделе tab, а с page на этой его странице.
function fresh.has(tab, page)
    for _, item in ipairs(LIST) do
        if left[item.id] and item.tab == tab and (not page or item.page == page) then return true end
    end
    return false
end

-- Меню рисует эту страницу. Только что открылась: новое на ней увидели, метка в панели гаснет, а у строки остаётся,
-- пока со страницы не уйдут.
local place, frame
function fresh.visit(tab, page)
    local now, key = raw.GetFrameCount(), tab .. '/' .. tostring(page)
    if place ~= key or frame ~= now - 1 then
        place, fresh.row = key, nil
        local changed = false
        for _, item in ipairs(LIST) do
            if left[item.id] and item.tab == tab and item.page == page then
                fresh.row, left[item.id], changed = item.row, nil, true
            end
        end
        if changed then keep() end
    end
    if key == 'general/update' then fresh.told = G.updater.failed end -- там причина уже написана
    frame = now
end

-- После обновления меню один раз само открывается здесь.
function fresh.wants() return cfg.open and fresh.count() > 0 end
function fresh.opened()
    if not cfg.open then return end
    cfg.open = false
    G.store.save()
end

function fresh.about()
    if cfg.from ~= '' and newer(G.version, cfg.from) then return ('Обновился с %s до %s'):format(cfg.from, G.version) end
    return 'Что появилось в тулсе в последних версиях'
end

------------------------------------------------------------------- плашка в панели

local STEPS = { 'Скачиваю %s', 'Сохраняю старую', 'Ставлю %s', 'Запускаю %s' }

-- Что написать на плашке: заголовок, пояснение, кнопка и что она делает. nil: сказать нечего.
local function news()
    local updater = G.updater
    local found = updater.found
    if updater.step then
        local first = updater.from == 'github' and STEPS[1] or 'Проверяю %s'
        return (updater.step == 1 and first or STEPS[updater.step]):format(updater.target or ''), 'Из игры выходить не надо'
    elseif updater.waiting then
        return updater.waiting .. ' на месте', 'Включится, когда перезайдёшь в игру', 'Включить сейчас', updater.restart
    elseif updater.failed and fresh.told ~= updater.failed then
        return 'Не обновилось', 'Старая версия на месте', 'Что случилось', function() end
    elseif found and found.whole then
        return (found.branch == 'beta' and 'Вышла бета %s' or 'Вышла %s'):format(found.version), found.lead or 'У тебя стоит ' .. G.version, 'Обновить', updater.install
    end
end

local last -- плашка уезжает вместе с тем, что на ней было написано
function fresh.plate(x, y, w)
    local S = ui.S
    local title, hint, button, act = news()
    if title then last = { title, hint, button } end
    local grown = ui.anim('##plate', title and 1 or 0, 14)
    fresh.tall = 0
    if grown <= 0.01 or not last then return end
    title, hint, button = last[1], last[2], last[3]
    local pad, _, th = 10 * S, ui.measure('А', 'semi')
    local _, hh = ui.measure(hint, 'small', w - 2 * pad)
    local h = floor(pad + th + hh + (button and 8 * S + 28 * S or 10 * S) + pad)
    fresh.tall = floor((h + 8 * S) * grown)
    ui.im.PushClipRect(Vec2(x - 1, y), Vec2(x + w + 1, y + fresh.tall), true)
    local before = theme.alpha
    theme.alpha = before * grown
    local calm = ui.lively() and 0.5 + 0.5 * sin(os.clock() * 2.6) or 0.5
    ui.box(x, y, w, h, theme.mix('bg', 'accent', 0.13), 1, 5)
    ui.frame(x, y, w, h, theme.mix('line', 'accent', button and 0.3 + 0.35 * calm or 0.3), 1, 5)
    ui.list():PushClipRect(Vec2(x, y), Vec2(x + w - 4 * S, y + h), true)
    ui.text(x + pad, y + pad, title, 'text', 'semi')
    ui.text(x + pad, y + pad + th, hint, 'text2', 'small', nil, w - 2 * pad)
    ui.list():PopClipRect()
    local top = y + pad + th + hh + 8 * S
    if button then
        if ui.buttonAt('##plate' .. button, x + pad, top, w - 2 * pad, button, 'main') and act then
            act()
            G.menu.show('general/update')
        end
    else
        local wide, part = w - 2 * pad, ui.anim('##plateshare', G.updater.share(), 6)
        ui.box(x + pad, top, wide, 3 * S, 'line', 1, 1.5)
        ui.box(x + pad, top, max(wide * part, 3 * S), 3 * S, 'accent', 1, 1.5)
    end
    theme.alpha = before
    ui.im.PopClipRect()
end

------------------------------------------------------------------------- страница

local function open(item)
    G.menu.show(item.tab .. '/' .. item.page)
    ui.mark = item.row and { label = item.row, at = os.clock(), fresh = true } or nil
end

-- Картинка не нарисовалась: остаётся тёмное место, а страница работает дальше.
local sick = {}
local function show(item, fn, ...)
    if sick[item.id] then return end
    local alpha = theme.alpha
    sick[item.id] = not ui.protect(nil, 'картинка «' .. item.id .. '»', fn, ...)
    theme.alpha = alpha
end

local DARK = 0x0B0E13
local function hero(item)
    local S = ui.S
    local x, y, w = ui.place()
    local h, pad = 210 * S, 18 * S
    ui.box(x, y, w, h, DARK, 1, 6)
    ui.list():PushClipRect(Vec2(x, y), Vec2(x + w, y + h), true)
    show(item, G.byId.dialogs.ring.show, x + w * 0.72, y + h / 2 - 9 * S, w * 0.56, h + 18 * S)
    ui.list():PopClipRect()
    ui.frame(x, y, w, h, 'line', 1, 6)
    local _, line = ui.measureAt('А', 'big', 21 / 24)
    local room = w * 0.44 - pad
    local _, hh = ui.measure(item.text, 'small', room)
    local top = y + (h - (2 * line + 5 * S + hh + 14 * S + 28 * S)) / 2
    if left[item.id] then ui.pill('новое', x + pad, y + 20 * S) top = max(top, y + 36 * S) end
    for i, text in ipairs(item.title) do ui.textAt(x + pad, top + (i - 1) * line, text, 'text', 'big', 21 / 24) end
    top = top + 2 * line + 5 * S
    ui.text(x + pad, top, item.text, 'text2', 'small', nil, room)
    if ui.buttonAt('##new' .. item.id, x + pad, top + hh + 14 * S, ui.measure('Показать') + 32 * S, 'Показать', 'main') then open(item) end
    ui.finish(x, y, w, h)
end

local function cards(list)
    local S = ui.S
    local x, y, w = ui.place()
    local gap, pad, high = 12 * S, 12 * S, 104 * S
    local cw = floor((w - gap * (#list - 1)) / #list)
    local _, th = ui.measure('А', 'semi')
    local words = 0
    for _, item in ipairs(list) do
        local _, hh = ui.measure(item.text, 'small', cw - 2 * pad)
        words = max(words, hh)
    end
    local h = floor(high + 10 * S + th + 3 * S + words + 12 * S + 28 * S + pad)
    for i, item in ipairs(list) do
        local cx = x + (i - 1) * (cw + gap)
        ui.box(cx, y, cw, h, 'surface', 1, 6)
        ui.box(cx, y, cw, high, DARK, 1, 6)
        ui.list():PushClipRect(Vec2(cx, y), Vec2(cx + cw, y + high), true)
        show(item, item.pic, cx, y, cw, high)
        ui.list():PopClipRect()
        ui.frame(cx, y, cw, h, 'line', 1, 6)
        if left[item.id] then ui.pill('новое', cx + cw - ui.pill('новое') - 8 * S, y + 16 * S) end
        local top = y + high + 10 * S
        ui.list():PushClipRect(Vec2(cx, top), Vec2(cx + cw - 4 * S, y + h), true)
        ui.text(cx + pad, top, item.title, 'text', 'semi')
        ui.list():PopClipRect()
        ui.text(cx + pad, top + th + 3 * S, item.text, 'text2', 'small', nil, cw - 2 * pad)
        local by = y + h - pad - 28 * S
        if ui.buttonAt('##new' .. item.id, cx + pad, by, nil, 'Показать') then open(item) end
        if item.turn and G.byId[item.tab].running then
            if ui.switchAt('##newon' .. item.id, cx + cw - pad - 32 * S, by + 5 * S, item.on() == true) then item.turn() end
            ui.tip(item.on() and 'Выключить' or 'Включить прямо отсюда')
        elseif not left[item.id] then
            local tw, sh = ui.measure('посмотрел', 'small')
            ui.text(cx + cw - pad - tw, by + (28 * S - sh) / 2, 'посмотрел', 'text3', 'small')
        end
    end
    ui.finish(x, y, w, h)
end

function fresh.draw()
    if ui.sift then return end -- идёт поиск: настроек здесь нет
    local first, rest = nil, {}
    for _, item in ipairs(LIST) do
        if here(item) then if type(item.title) == 'table' then first = item else rest[#rest + 1] = item end end
    end
    ui.gap(14)
    if first then hero(first) ui.gap(12) end
    if #rest > 0 then cards(rest) end
    if fresh.count() > 0 then
        ui.gap(12)
        if ui.buttons('newall', { { 'Всё посмотрел' } }) then left = {} keep() end
    end
    for i, one in ipairs(G.updater.history()) do -- своя версия и все, что пропустил
        if i == 1 or cfg.from ~= '' and newer(one.version, cfg.from) then
            ui.section('В версии ' .. one.version)
            local x, y, w = ui.place()
            ui.finish(x, y, w, G.general.bullets(x, y, w, one.list, true))
        end
    end
    ui.gap(8)
    if ui.action('Прошлые версии', 'Весь список, что и когда появилось', 'Открыть') then G.win.open(G.updater.site .. '/blob/main/GomezTools/NEWS.md') end
end

return fresh
