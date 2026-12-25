-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Всё, что рисуется поверх игры без курсора: остров OBS, боди-камера, баннер, уведомления.
-- Один общий вызов mimgui на всех, у каждого рисунка своя защита от ошибок.
local G = ...
local ui, theme = G.ui, G.theme
local raw = require 'mimgui'

local overlay = { list = {} }

-- when(): показывать ли сейчас. draw(): рисование, внутри свои Begin и End.
-- cursor(): нужен ли курсор мыши, например чтобы нажать кнопку на острове при открытом чате.
function overlay.add(id, name, when, draw, cursor)
    overlay.list[#overlay.list + 1] = { id = id, name = name, when = when, draw = draw, cursor = cursor }
end

local function visible(item)
    if not G.events.alive(item.id) then return false end
    local ok, answer = G.events.guard(item.id, item.name, item.when)
    return ok and answer and true or false
end

-- Курсор просим, только если его правда нет. В чате Аризоны он уже есть, и второй хозяин только мешал:
-- курсор мигал и отставал. Попросили: держим, пока он нужен.
overlay.asked = false
local missing -- с какого времени курсора нет, хотя он нужен
local function needCursor(wanted)
    if not wanted then overlay.asked, missing = false, nil return false end
    if overlay.asked then return true end
    local known, mode = pcall(sampGetCursorMode) -- 2 и 3: SA-MP сам показывает курсор
    if G.win.cursorShown() or known and (mode == 2 or mode == 3) then missing = nil return false end
    missing = missing or os.clock()
    overlay.asked = os.clock() - missing > 0.2 -- чат открывается не в один кадр
    return overlay.asked
end

local sub
sub = raw.OnFrame(function()
    if isPauseMenuActive() or not isSampAvailable() then return false end
    local any, cursor = false, false
    for _, item in ipairs(overlay.list) do
        item.shown = visible(item)
        any = any or item.shown
        cursor = cursor or (item.shown and item.cursor and item.cursor() or false)
    end
    sub.HideCursor = not needCursor(cursor)
    return any
end, ui.before, function()
    ui.tick()
    for _, item in ipairs(overlay.list) do
        -- условие проверяем ещё раз: между ним и рисованием блок мог всё закрыть
        if item.shown and visible(item) then
            theme.alpha = 1
            ui.width = nil
            ui.protect(item.id, item.name, item.draw)
        end
    end
    theme.alpha = 1
    ui.after()
end)
sub.HideCursor = true

local FLAGS = raw.WindowFlags
overlay.FLAGS = FLAGS.NoTitleBar + FLAGS.NoResize + FLAGS.NoScrollbar + FLAGS.NoScrollWithMouse
    + FLAGS.NoCollapse + FLAGS.NoSavedSettings + FLAGS.NoFocusOnAppearing + FLAGS.NoBringToFrontOnFocus
overlay.PASSIVE = FLAGS.NoInputs + FLAGS.NoMove

return overlay
