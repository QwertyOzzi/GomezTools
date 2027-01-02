-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Страницы раздела «Диалоги»: выбор стиля по образцам, свои цвета, размеры текста и сезонный эффект.
local G, M = ...
local U, ui, theme = G.util, G.ui, G.theme
local raw = require 'mimgui'
local Vec2 = raw.ImVec2
local cfg, looks, season, ring = M.cfg, M.looks, M.season, M.ring

local COLUMNS, CARD = 4, 104

-- Окошко в красках стиля. Образец небольшой, узор на нём только намечен.
local function preview(look, x, y, w, h, lit)
    local S = ui.S
    if not look then
        ui.box(x, y, w, h, 0x2E3B3D, 1, 6)
        ui.box(x, y, w * 0.45, h, 0x101314, 1, 6)
        look = { title = 0xFFFFFF, item = 0x1B2A2D, active = 0x33585C, main = 0xFFF600, second = 0x46605F, accent = 0xFFF600, round = 6 }
    else
        ui.box(x, y, w, h, look.back, 1, math.min(look.round or 6, 8))
    end
    local round = math.min(look.round or 4, 4)
    local pad = 8 * S
    ui.box(x + pad, y + 8 * S, w * 0.42, 4 * S, look.title, 0.95, 2)
    for i = 0, 2 do
        local ry = y + (18 + i * 11) * S
        ui.box(x + pad, ry, w - 2 * pad, 9 * S, i == 0 and look.active or look.item, 1, math.min(round, 3))
        ui.box(x + pad + 4 * S, ry + 3.5 * S, (w - 2 * pad) * (0.5 - i * 0.08), 2 * S, i == 0 and look.accent or look.title, i == 0 and 1 or 0.6, 1)
    end
    local by, half = y + 55 * S, (w - 2 * pad - 5 * S) / 2
    ui.box(x + pad, by, half, 11 * S, look.main, 1, round)
    ui.box(x + pad + half + 5 * S, by, half, 11 * S, look.second, 1, round)
    if look.edge then ui.frame(x, y, w, h, look.edge[1], look.edge[2], math.min(look.round, 8)) end
    local list = ui.list()
    if look.id == 'sakura' or look.id == 'leaves' then
        local tints = look.id == 'sakura' and { 0xFFC9DE, 0xFF9FC6 } or { 0x8FD15A, 0xB6E87A }
        for i = 0, 6 do list:AddCircleFilled(Vec2(x + w - (12 + i * 7) * S, y + (i % 3 - 0.6) * 2 * S), (3.2 - i * 0.25) * S, ui.c(tints[i % 2 + 1]), 12) end
    elseif look.id == 'frost' then
        for i = 1, 4 do
            ui.line(x + w - 2 * S, y + 2 * S, x + w - (4 + i * 5) * S, y + (26 - i * 5) * S, 0xE6F6FF, 0.55)
            ui.line(x + 2 * S, y + h - 2 * S, x + (4 + i * 5) * S, y + h - (26 - i * 5) * S, 0xE6F6FF, 0.55)
        end
    elseif look.id == 'neon' then
        ui.frame(x, y, w, h, 0x00E5FF, 0.8, 3)
    elseif look.id == 'gomez' then
        ui.box(x + 1 * S, y, w * 0.6, 2 * S, look.accent, 1, 2)
    end
    if lit > 0 then ui.frame(x - 3 * S, y - 3 * S, w + 6 * S, h + 6 * S, 'accent', lit, 9, 1.5 * S) end
end

M.preview = preview -- его же показывает страница «Что нового»

local function choose(id)
    if cfg.look == id then return end
    cfg.look = id
    G.store.save()
    M.changed()
end

local function cards()
    local S = ui.S
    local x, y, w = ui.place()
    local items = {}
    for _, look in ipairs(looks.list) do items[#items + 1] = { id = look.id, name = look.name, about = look.about, look = looks.tuned(look) } end
    items[#items + 1] = { id = 'own', name = 'Свой', about = 'Любые цвета, настройка ниже', look = looks.get { look = 'own', own = cfg.own } }
    items[#items + 1] = { id = 'off', name = 'Как у Аризоны', about = 'Вид окон не трогать' }
    local gap = 14 * S
    local cw = math.floor((w - gap * (COLUMNS - 1)) / COLUMNS)
    for i, item in ipairs(items) do
        local cx, cy = x + (i - 1) % COLUMNS * (cw + gap), y + 6 * S + math.floor((i - 1) / COLUMNS) * CARD * S
        local name = '##look' .. item.id
        local pressed, hovered = ui.zone(name, cx - 3 * S, cy - 3 * S, cw + 6 * S, (CARD - 6) * S)
        local on = cfg.look == item.id
        local hot = ui.hot(name, hovered)
        preview(item.look, cx, cy, cw, 74 * S, math.max(on and 1 or 0, 0.4 * hot))
        local tw = ui.measure(item.name, 'small')
        ui.text(cx + (cw - tw) / 2, cy + 78 * S, item.name, theme.mix(on and 'text' or 'text2', 'text', hot), 'small')
        if hovered then ui.hover(item.about) end
        if pressed then choose(item.id) end
    end
    ui.finish(x, y, w, math.ceil(#items / COLUMNS) * CARD * S + 6 * S)
end

local function own()
    ui.section('Свой стиль')
    ui.row('Взять за основу', 'Цвета готового стиля лягут в свой, дальше меняй что хочешь', 200 * ui.S, 28 * ui.S, function(x, y, w)
        local items = { { '', 'Выбрать стиль' } }
        for _, look in ipairs(looks.list) do items[#items + 1] = { look.id, look.name } end
        local picked = ui.selectAt('##lookbase', x, y, w, items, '')
        if picked and looks.byId[picked] then
            looks.copy(looks.byId[picked], cfg.own)
            G.store.save()
            M.changed()
        end
    end)
    for _, one in ipairs(looks.COLORS) do
        ui.row(one[2], nil, 28 * ui.S, 28 * ui.S, function(x, y)
            local picked = ui.colorAt('##own' .. one[1], x, y, 28 * ui.S, cfg.own[one[1]])
            if picked then
                cfg.own[one[1]] = picked
                G.store.save()
                M.changed()
            end
        end)
    end
    local solid = ui.slide('Плотность фона', nil, cfg.own, 'solid', 30, 100, 1, '%d%%')
    local round = ui.slide('Скругление углов', nil, cfg.own, 'round', 0, 30, 1, '%d')
    if solid or round then M.changed() end
end

local function drawLook()
    ui.gap(14)
    cards()
    if cfg.look == 'own' then own() end

    ui.section('Текст')
    local touched = false
    for _, one in ipairs { { 'text', 'Обычный текст' }, { 'list', 'Строки списка' }, { 'heads', 'Заголовки столбцов' }, { 'input', 'Поле ввода' } } do
        touched = ui.slide(one[2], one[1] == 'text' and 'Проценты от размера, который выбран в настройках Аризоны' or nil, cfg.size, one[1], 70, 200, 5, '%d%%') or touched
    end
    touched = ui.bool('Значки Enter и Esc на кнопках', nil, cfg, 'icons') or touched
    if touched then M.changed() end
    ui.gap(8)
    ui.note('Мысль перекрасить диалоги из мода Arizona Dialog Reborn, автор elyrin. Его цвета здесь стоят стилем Reborn.', 'text3')
    ui.gap(16)
end

local NOW = { snow = 'снег', sakura = 'сакура', leaves = 'зелёные листья', autumn = 'листопад' }

local function drawSeason()
    ui.gap(16)
    local touched = ui.select('Что летит, когда открыт диалог', cfg.effect == 'auto' and 'Зимой снег, весной сакура, летом зелёные листья, осенью листопад. Сейчас ' .. NOW[season.current(cfg)] or nil, season.KINDS, cfg, 'effect', 170)
    if cfg.effect ~= 'off' then
        ui.choice('Сколько', 'Сильный ещё и с ветром', season.POWER, cfg, 'power')
        ui.choice('Где', nil, season.PLACE, cfg, 'place')
        ui.bool('Ложится на окно', 'На верхнем крае копится снег, лежат лепестки и листья', cfg, 'settle')
    end
    if touched then M.changed() end
    ui.gap(8)
    ui.note('Поверх самого окна ничего не летит, текст читать не мешает. Когда диалог закрыт, эффект не рисуется и кадров не берёт.', 'text3')
    ui.gap(16)
end

local WIDE, TALL = 4, 130
local function ringCards()
    if ui.sift then return end -- идёт поиск: образцам там не место
    local S = ui.S
    local x, y, w = ui.place()
    local items = { { id = 'off', name = 'Как у Аризоны', about = 'Белое кольцо самой игры' } }
    for i, one in ipairs(ring.look.list) do table.insert(items, i, one) end
    local gap = 14 * S
    local cw = math.floor((w - gap * (WIDE - 1)) / WIDE)
    for i, item in ipairs(items) do
        local cx, cy = x + (i - 1) % WIDE * (cw + gap), y + 6 * S + math.floor((i - 1) / WIDE) * TALL * S
        local name, h = '##ring' .. item.id, 100 * S
        local pressed, hovered = ui.zone(name, cx, cy, cw, (TALL - 8) * S)
        local on, hot = cfg.ring.look == item.id, ui.hot(name, hovered)
        ui.box(cx, cy, cw, h, 0x0B0E13, 1, 6)
        ui.list():PushClipRect(Vec2(cx, cy), Vec2(cx + cw, cy + h), true)
        ring.preview(item.id, cx + cw / 2, cy + h / 2, cw, h)
        ui.list():PopClipRect()
        ui.frame(cx, cy, cw, h, on and 'accent' or 'line', on and 1 or 0.6 + 0.4 * hot, 6, on and 1.5 * S or 1)
        local tw = ui.measure(item.name, 'small')
        ui.text(cx + (cw - tw) / 2, cy + h + 4 * S, item.name, theme.mix(on and 'text' or 'text2', 'text', hot), 'small')
        if item.id == 'ground' and not on and G.fresh.row == 'Аура' then ui.pill('новое', cx + cw - ui.pill('новое') - 6 * S, cy + 14 * S) end
        if hovered then ui.hover(item.about) end
        if pressed and not on then cfg.ring.look = item.id G.store.save() M.changed() end
    end
    ui.finish(x, y, w, math.ceil(#items / WIDE) * TALL * S + 6 * S)
end

local trial = { seconds = 3 }
local function drawAnime()
    ui.choice('Сила', 'Насколько широко вырывается аура', ring.FORCES, cfg.ring, 'force')
    ui.bool('Вспышка', 'Белая, в самом конце отсчёта', cfg.ring, 'flash')
    ui.bool('Дрожь', 'Дрожит сама аура, камера стоит на месте', cfg.ring, 'shake')
    local items, S, wide = { { 3, '3 сек' }, { 10, '10 сек' }, { 30, '30 сек' } }, ui.S, 0
    for _, item in ipairs(items) do wide = wide + ui.measure(item[2], 'small') + 24 * S end
    local button = ui.measure('Проверить') + 24 * S
    ui.row('Посмотреть в игре', 'Меню закроется, аура пойдёт вокруг персонажа', wide + 10 * S + button, 28 * S, function(x, y)
        trial.seconds = ui.choiceAt('##ringtrial', x, y, items, trial.seconds) or trial.seconds
        if ui.buttonAt('##ringtry', x + wide + 10 * S, y, button, 'Проверить', 'main') then ring.try(trial.seconds) end
    end)
end

local function drawRing()
    ui.gap(14)
    ringCards()
    if G.fresh.row == 'Аура' and cfg.ring.look ~= 'ground' then ui.note('Аура «Аниме» есть у вида «Под ногами»: выбери его, и ниже появится строка «Аура».') end
    if cfg.ring.look == 'off' then
        ui.note('Кольцо рисует сама Аризона, тулс его не трогает.', 'text3')
        return
    end
    ui.section('Как показывать')
    ui.slide('Размер', '100% как у Аризоны', cfg.ring, 'size', 60, 180, 5, '%d%%')
    if cfg.ring.look ~= 'ground' then ui.choice('Где', nil, ring.PLACES, cfg.ring, 'place') end
    local anime = cfg.ring.look == 'ground' and (cfg.ring.aura == 'anime' or cfg.ring.aura == 'domain')
    if cfg.ring.look == 'ground' then ui.choice('Аура', nil, ring.AURAS, cfg.ring, 'aura') end
    if not anime then ui.choice('Цвет', nil, ring.INKS, cfg.ring, 'ink') end -- у «Аниме» цвета свои
    ui.bool('Название дела', 'Что сейчас делаешь, так его называет сервер', cfg.ring, 'name')
    if anime then drawAnime() end
    ui.gap(8)
    ui.note('Рисует видеокарта, а не браузер игры. Ничего не делаешь, и таймер не рисуется, кадров не берёт.', 'text3')
    ui.gap(16)
end

local function ringFooter()
    local x, y = ui.place()
    if ui.buttonAt('##ringsample', x, y, 150 * ui.S, 'Показать пример', 'main') then ring.sample() end
    if ui.buttonAt('##ringreset', x + 160 * ui.S, y, nil, 'Сбросить') then
        local keep = {}
        for key in pairs(cfg) do keep[key] = key ~= 'ring' end
        G.store.reset('dialogs', keep)
        M.changed()
    end
end

local function footer()
    local x, y = ui.place()
    local w = ui.buttonAt('##dialogsample', x, y, 150 * ui.S, 'Показать пример', 'main')
    if w then M.sample() end
    if ui.buttonAt('##dialogreset', x + 160 * ui.S, y, nil, 'Сбросить') then
        G.store.reset('dialogs', { ring = true }) -- у таймера свой сброс
        M.changed()
    end
end

return {
    { id = 'look', title = 'Стиль', about = 'Как выглядят окна сервера: списки, ввод, сообщения', draw = drawLook, footer = footer },
    { id = 'season', title = 'Снег и листья', about = 'Что падает вокруг открытого диалога', draw = drawSeason, footer = footer },
    { id = 'ring', title = 'Таймер действия', about = 'Кольцо с секундами, которое идёт, пока что-то делаешь', draw = drawRing, footer = ringFooter },
}
