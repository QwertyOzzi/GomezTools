-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Общее меню: шапка с вкладками блоков, внутри вкладки страницы блока.
local G = ...
local U, theme, ui = G.util, G.theme, G.ui
local raw = require 'mimgui'
local im, Vec2 = ui.im, raw.ImVec2

local menu = { open = false, page = {} }

local WIDTH, HEIGHT = 900, 700
local HEADER = 48
local LAST = 0x2000000 -- флаг подсказок ImGui: такое окно всегда поверх остальных
local SHOW, HIDE, TURN = 0.2, 0.13, 0.22 -- сек: меню проявляется, гаснет, сменилась страница

local state = G.store.section('menu', { tab = 'general', x = -1, y = -1 })

------------------------------------------------------------ открытие и закрытие

-- target: вкладка 'obs' или страница 'obs/media'. Без него меню открывается там, где его закрыли.
function menu.show(target)
    if target then
        local tab, page = target:match('^([^/]+)/?(.*)$')
        state.tab = tab
        if page ~= '' then menu.page[tab] = page end
    end
    if not menu.open then
        local now, part = os.clock(), menu.seen()
        if part == 0 then menu.since = now end -- с этого времени рисуется лого
        menu.open, menu.from = true, now - part * SHOW
        for _, block in ipairs(G.blocks) do
            if block.running and block.opened then G.events.guard(block.id, 'открытие меню', block.opened) end
        end
    end
end

-- atOnce: убрать без затухания, например перед скриншотом.
function menu.hide(atOnce)
    if not menu.open then return end
    menu.from = os.clock() - (atOnce and HIDE or (1 - menu.seen()) * HIDE)
    menu.open = false
    G.snow.drop()
    G.hotkeys.capture = nil
    G.store.flush()
end

-- Насколько меню видно, от 0 до 1. Закрытое ещё гаснет, но мышь уже отдана игре.
function menu.seen()
    if not menu.from then return 0 end
    if not ui.lively() then return menu.open and 1 or 0 end
    local passed = os.clock() - menu.from
    return U.clamp(menu.open and passed / SHOW or 1 - passed / HIDE, 0, 1)
end

-- Повторная команда закрывает меню, если открыто то же самое место.
function menu.toggle(target)
    local tab, page = (target or ''):match('^([^/]*)/?(.*)$')
    local same = not target or tab == state.tab and (page == '' or page == menu.page[tab])
    if menu.open and same then menu.hide() else menu.show(target) end
end

G.hotkeys.add { id = 'menu', title = 'Открыть и закрыть меню', default = { key = 122 }, fn = function() menu.toggle() end }

-- Esc закрывает меню, а не открывает паузу. Сначала отдаём его полю ввода или списку.
local escHeld = false
addEventHandler('onWindowMessage', function(message, key)
    if key ~= 27 or (message ~= 0x100 and message ~= 0x101) then return end
    if message == 0x101 then
        if escHeld then
            escHeld = false
            consumeWindowMessage(true, false)
        end
        return
    end
    if not menu.open or G.hotkeys.capture or sampIsChatInputActive() or sampIsDialogActive() then return end
    escHeld = true
    consumeWindowMessage(true, false)
    if ui.popup then ui.closePopup = true elseif not menu.busy then menu.hide() end
end)

--------------------------------------------------------------------- вкладки

-- Обычно у блока одна вкладка. Если нужно несколько, он перечисляет их в tabs.
local list
function menu.tabs()
    if list then return list end
    list = {}
    for _, block in ipairs(G.blocks) do
        for _, tab in ipairs(block.tabs or { block }) do
            list[#list + 1] = { id = tab.id, title = tab.tabTitle or tab.title, block = block, pages = tab.pages, draw = tab.draw,
                words = tab.words, anyWord = tab.anyWord, usage = tab.usage }
        end
    end
    list[#list + 1] = { id = 'general', title = 'Общее', pages = G.general.pages }
    return list
end

local function drawHeader(x, y, w, list)
    local S = ui.S
    local h = HEADER * S
    local _, th = ui.measure('А')
    local ty = y + (h - th) / 2
    local from, to

    local high = 18.7 * S
    local at = x + 16 * S + G.logo.word(x + 16 * S, y + (h - high) / 2, high, os.clock() - (menu.since or 0)) + 20 * S

    for _, tab in ipairs(list) do
        local on = tab.id == state.tab
        if tab.block and tab.block.hideOff and not tab.block.running and not tab.block.broken and not on then goto next end
        local tw = ui.measure(tab.title)
        local name = '##tab' .. tab.id
        local pressed, hovered = ui.zone(name, at - 6 * S, y, tw + 12 * S, h)
        local off = tab.block and not tab.block.running
        ui.text(at, ty, tab.title, theme.mix(off and 'text3' or 'text2', 'text', ui.hot(name, on or hovered)))
        if tab.block and tab.block.broken then
            ui.list():AddCircleFilled(Vec2(at + tw + 4 * S, ty + 4 * S), 2.5 * S, ui.c('err'), 12)
        end
        if on then from, to = at - x, at - x + tw end
        if pressed then state.tab = tab.id; G.store.save() end
        at = at + tw + 12 * S
        ::next::
    end
    if from then
        from, to = ui.travel('##tabs', from, to)
        ui.list():AddRectFilled(Vec2(x + from, y + h - 2 * S), Vec2(x + to, y + h), ui.c('accent'))
    end

    local close = 28 * S
    local cx, cy = x + w - 16 * S - close / 2, y + h / 2
    local pressed, hovered = ui.zone('##close', cx - close / 2, cy - close / 2, close, close)
    local hot = ui.hot('##close', hovered)
    if hot > 0 then ui.box(cx - close / 2, cy - close / 2, close, close, 'surface', hot) end
    local r, ink = 4.5 * S, theme.mix('text2', 'text', hot)
    ui.line(cx - r, cy - r, cx + r, cy + r, ink, 1, 1.5 * S)
    ui.line(cx - r, cy + r, cx + r, cy - r, ink, 1, 1.5 * S)
    if pressed then menu.hide() end
    ui.line(x, y + h, x + w, y + h, 'line')
end

-- Блок не работает: на пустой странице спит бот, а наведёшь на «Включить», он откроет глаза.
-- Если блок упал с ошибкой, у бота глаза крестиками.
local function drawStopped(block)
    ui.gap(16)
    if block.broken then
        if ui.card(('Блок «%s» остановлен из-за ошибки, остальные работают. Текст ошибки есть и в moonloader.log.'):format(block.title), 'err', 'Запустить снова') then
            G.events.toggle(block, true)
        end
        ui.note(U.cut(block.broken, 900), 'text2')
        ui.gap(32)
        G.logo.rest(true)
        return
    end
    local text = ('Блок «%s» выключен.'):format(block.title) .. (block.hideOff and ' Вкладка спрячется, вернуть её можно в «Общем».' or '')
    local pressed, hovered = ui.card(text, 'text3', 'Включить')
    ui.gap(104)
    G.logo.rest(false, hovered)
    if pressed then G.events.toggle(block, true) end
end

local function drawPages(tab)
    local S, pages = ui.S, tab.pages
    if not pages then return nil end
    local current, items = nil, {}
    for i, page in ipairs(pages) do
        items[i] = { page.id, page.title }
        if page.id == menu.page[tab.id] then current = page end
    end
    current = current or pages[1]
    menu.page[tab.id] = current.id
    if #pages > 1 then
        local x, y, w = ui.place()
        local picked = ui.choiceAt('##pages' .. tab.id, x + 16 * S, y + 12 * S, items, current.id, w - 32 * S)
        ui.finish(x, y, w, 52 * S)
        if picked then menu.page[tab.id] = picked end
    end
    return current
end

-- Страницу сменили: новая проявляется и подъезжает с той стороны, где её вкладка.
local shown = { place = 0 }
local function turn(key, place, whole)
    local frame, now = raw.GetFrameCount(), os.clock()
    local opened = shown.frame ~= frame - 1 -- само меню только что открыли, странице подъезжать не надо
    if opened or shown.key ~= key then
        shown.at, shown.side, ui.arrived = not opened and now or nil, place < shown.place and -1 or 1, now
        shown.key, shown.place = key, place
    end
    shown.frame = frame
    if not shown.at or not ui.lively() then return 1 end
    local part = ui.ease((now - shown.at) / TURN)
    if part >= 1 then shown.at = nil elseif not whole then ui.shift = shown.side * (1 - part) * 10 * ui.S end
    return part
end

local function drawBody(list)
    local tab, place = nil, 0
    for i, item in ipairs(list) do if item.id == state.tab then tab, place = item, i end end
    if not tab then tab, place = list[#list], #list end
    if tab.block and not tab.block.running then
        turn(tab.id .. ' off', place)
        ui.scroll('##body' .. tab.id, 0, function() drawStopped(tab.block) end)
        return
    end
    local id = tab.block and tab.id or nil
    local page = drawPages(tab)
    local draw = page and page.draw or tab.draw
    local footer = page and page.footer
    if page then for i, one in ipairs(tab.pages) do if one == page then place = place + i / 100 end end end
    local before = theme.alpha
    theme.alpha = before * (0.3 + 0.7 * turn(tab.id .. (page and '/' .. page.id or ''), place, page and page.free)) -- не с нуля, чтобы не мигало
    im.PushStyleVarFloat(raw.StyleVar.Alpha, math.max(theme.alpha, 0.05))
    if page and page.free then
        ui.protect(id, 'меню', draw) -- страница сама делит окно
    else
        ui.scroll('##body' .. tab.id .. (page and page.id or ''), footer and 60 or 0, function()
            ui.protect(id, 'меню', draw)
            ui.gap(16)
        end)
    end
    if footer then
        local x, y, w = ui.place()
        ui.line(x, y, x + w, y, 'line')
        raw.SetCursorScreenPos(Vec2(x + 16 * ui.S, y + 16 * ui.S))
        ui.width = w - 32 * ui.S
        ui.protect(id, 'меню', footer)
        ui.width = nil
    end
    im.PopStyleVar(1)
    theme.alpha = before
end

------------------------------------------------------------------- примерка размера

-- Пока тащат ползунок размера, над ним видно, каким всё станет. Кусочек меню рисует тот же код, что и само меню,
-- только в новом размере: на него смотрят, а нажать нельзя.
local ROWS = { { 'Анти-АФК', 'Включается сам на нужных аккаунтах', true }, { 'Плашки ников', 'Цветные плашки на никах прямо в чате Аризоны', false } }
local TOASTS = { { 'OBS: запись пошла', 'ok' }, { 'Бензина мало: 9 л', 'warn' } }
local look = {} -- what: menu или scale, percent, y и h ползунка

function menu.sample() -- все буквы примерки, для неё собирается свой крупный шрифт
    local text = {}
    for _, tab in ipairs(menu.tabs()) do text[#text + 1] = tab.title end
    for _, list in ipairs { ROWS, TOASTS } do for _, row in ipairs(list) do text[#text + 1] = row[1] text[#text + 1] = row[2] end end
    return table.concat(text, ' ')
end

local function lookMenu(x, y, w, list)
    local S = ui.S
    ui.protect(nil, 'примерка', drawHeader, x, y, w, list)
    raw.SetCursorScreenPos(Vec2(x + ui.PAD * S, y + HEADER * S + 8 * S))
    ui.width = w - 2 * ui.PAD * S
    for i, row in ipairs(ROWS) do
        ui.row(row[1], row[2], 32 * S, 18 * S, function(at, top) ui.switchAt('##look' .. i, at, top, row[3]) end)
    end
    ui.width = nil
end

local function lookToasts(x, y, w)
    local S = ui.S
    y = y + 10 * S
    for _, item in ipairs(TOASTS) do
        local tw, th = ui.measure(item[1])
        local left, h = math.floor(x + (w - tw - 28 * S) / 2), th + 16 * S
        ui.box(left, y, tw + 28 * S, h, 'surface')
        ui.frame(left, y, tw + 28 * S, h, 'line')
        ui.list():AddRectFilled(Vec2(left, y), Vec2(left + 2 * S, y + h), ui.c(item[2]))
        ui.text(left + 14 * S, y + 8 * S, item[1])
        y = y + h + 6 * S
    end
end

local LOOKS = {
    ['##Размер менюmenu'] = { set = 'menu', key = 'menu', height = 48 + 8 + 2 * 54 + 6 },
    ['##Размер окон поверх игрыscale'] = { set = 'over', key = 'scale', height = 2 * 42 + 14 },
}

local function drawLook(list)
    local held = ui.held
    local kind = held and held.frame == raw.GetFrameCount() and LOOKS[held.id]
    if kind then look.kind, look.y, look.h, look.percent = kind, held.y, held.h, theme.config[kind.key] end
    local part = ui.anim(-7.25, kind and 1 or 0, 14)
    if part <= 0 or not look.kind then return end
    kind = look.kind

    local screen, S = raw.GetIO().DisplaySize, ui.S
    local text = ('%s %d%%'):format(kind.set == 'menu' and 'Таким будет меню:' or 'Такими будут уведомления:', look.percent)
    local tw, th = ui.measure(text, 'small')
    local caption = math.floor(th + 12 * S)
    ui.tryOn(kind.set, look.percent)
    local w = math.min(kind.set == 'menu' and WIDTH * ui.S or 420 * ui.S, screen.x - 16)
    if kind.set == 'menu' and w > screen.x - 17 then text = text .. ', во всю ширину экрана' end
    -- над ползунком, а если там тесно, под ним
    local h, gap = math.floor(kind.height * ui.S) + caption, 14 * S
    local above, below = look.y - gap - 8, screen.y - 8 - look.y - look.h - gap
    local up = above >= h or above >= below
    h = math.min(h, math.floor(up and above or below))
    local x = U.clamp(menu.x + (WIDTH * S - w) / 2, 8, math.max(8, screen.x - w - 8))
    local y = up and look.y - gap - h or look.y + look.h + gap
    x, y, w = math.floor(x), math.floor(y), math.floor(w)

    local F, before = raw.WindowFlags, theme.alpha
    theme.alpha = before * part
    im.PushStyleVarFloat(raw.StyleVar.Alpha, math.max(theme.alpha, 0.05))
    raw.SetNextWindowPos(Vec2(x, y), raw.Cond.Always)
    raw.SetNextWindowSize(Vec2(w, h), raw.Cond.Always)
    im.Begin('##look', nil, F.NoTitleBar + F.NoResize + F.NoMove + F.NoScrollbar + F.NoSavedSettings + F.NoInputs + F.NoFocusOnAppearing + LAST)
    im.PushClipRect(Vec2(x, y), Vec2(x + w, y + h - caption), true)
    if kind.set == 'menu' then lookMenu(x, y, w, list) else lookToasts(x, y, w) end
    im.PopClipRect()
    ui.use('menu')
    ui.box(x, y + h - caption, w, caption, 'surface', 1, 0)
    ui.text(x + (w - ui.measure(text, 'small')) / 2, y + h - caption + (caption - th) / 2, text, 'text', 'small')
    ui.frame(x, y, w, h, 'accent', 0.7)
    im.End()
    im.PopStyleVar(1)
    theme.alpha = before
end

local function drawWindow()
    local S = ui.S
    local screen = raw.GetIO().DisplaySize
    local w, h = math.min(WIDTH * S, screen.x - 16), math.min(HEIGHT * S, screen.y - 16)
    if menu.placed ~= S then
        menu.placed = S
        local x = state.x >= 0 and state.x or (screen.x - w) / 2
        local y = state.y >= 0 and state.y or (screen.y - h) / 2
        if menu.w then x, y = menu.x + (menu.w - w) / 2, menu.y + (menu.h - h) / 2 end -- сменили размер: середина на месте
        menu.x, menu.y = U.clamp(x, 0, math.max(0, screen.x - w)), U.clamp(y, 0, math.max(0, screen.y - h))
        menu.moving = true
    end
    -- меню всплывает на своё место и так же уходит
    local part = menu.seen()
    if part < 1 or menu.moving then
        raw.SetNextWindowPos(Vec2(menu.x, menu.y + math.floor((1 - ui.ease(part)) * (menu.open and 12 or 6) * S + 0.5)), raw.Cond.Always)
        menu.moving = part < 1
    end
    menu.w, menu.h = w, h
    raw.SetNextWindowSize(Vec2(w, h), raw.Cond.Always)

    theme.alpha = ui.ease(part)
    im.PushStyleVarFloat(raw.StyleVar.Alpha, math.max(theme.alpha, 0.05))
    local F = raw.WindowFlags
    im.Begin('##gomeztools', nil, F.NoTitleBar + F.NoResize + F.NoScrollbar + F.NoScrollWithMouse + F.NoCollapse + F.NoSavedSettings
        + (menu.open and 0 or F.NoInputs))
    ui.width, ui.popup = nil, false
    local list = menu.tabs()
    local p = raw.GetWindowPos()
    ui.protect(nil, 'снег', G.snow.block)
    ui.protect(nil, 'шапка меню', drawHeader, p.x, p.y, w, list)
    raw.SetCursorScreenPos(Vec2(p.x, p.y + HEADER * S + 1))
    ui.protect(nil, 'окно меню', drawBody, list)
    menu.busy = raw.GetIO().WantTextInput or ui.popup -- Esc сначала для них

    if part == 1 and not menu.moving then
        menu.x, menu.y = p.x, p.y
        if not raw.IsMouseDown(0) and (math.floor(p.x) ~= state.x or math.floor(p.y) ~= state.y) then
            state.x, state.y = math.floor(p.x), math.floor(p.y)
            G.store.save()
        end
    end
    im.End()
    im.PopStyleVar(1)
    ui.protect(nil, 'снег', G.snow.frame, p.x, p.y, w)
    ui.protect(nil, 'примерка размера', drawLook, list)
    ui.use('menu')
end

local sub
sub = raw.OnFrame(function()
    sub.HideCursor = not menu.open
    return (menu.open or menu.seen() > 0) and not isPauseMenuActive() and isSampAvailable()
end, ui.before, function()
    ui.tick()
    ui.shift, ui.leaving = 0, not menu.open
    ui.use('menu')
    ui.protect(nil, 'меню', drawWindow)
    ui.use('over')
    ui.leaving = false
    theme.alpha = 1
    ui.after()
end)

-- цвет HUD могли сменить
G.events.tick(function() theme.refresh() end)

return menu
