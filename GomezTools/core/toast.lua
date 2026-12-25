-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Всплывающие уведомления в одном стиле для всех блоков.
local G = ...
local U, theme, ui = G.util, G.theme, G.ui
local raw = require 'mimgui'
local Vec2 = raw.ImVec2

local toast = { list = {} }
local MAX = 4
local SLIDE = 0.16 -- появление и уход, сек

-- kind: 'ok', 'warn', 'err' или nil. Повтор того же текста продлевает прежнее.
function toast.show(text, kind, seconds)
    text = U.noColors(text)
    local now = os.clock()
    for _, item in ipairs(toast.list) do
        if item.text == text and now < item.till then
            item.till = now + (seconds or 3)
            return
        end
    end
    while #toast.list >= MAX do table.remove(toast.list, 1) end
    table.insert(toast.list, { text = text, kind = kind, from = now, till = now + (seconds or 3) })
end

-- Место возле острова кто-то занял на этот кадр: уведомления встанут следом.
local taken, takenAt = 0, -10
function toast.shift(height) taken, takenAt = height, os.clock() end

-- Где показывать: по умолчанию сверху по центру, рядом с островом OBS, если он там.
function toast.anchor()
    local obs = G.byId.obs
    local place = obs and G.events.alive('obs') and obs.toastPlace and obs.toastPlace()
    if place then return place.x, place.y, place.up end
    return raw.GetIO().DisplaySize.x / 2, 48 * ui.S, false
end

G.overlay.add(nil, 'уведомления', function()
    local now = os.clock()
    for i = #toast.list, 1, -1 do
        if now > toast.list[i].till + SLIDE then table.remove(toast.list, i) end
    end
    return #toast.list > 0
end, function()
    local S, now = ui.S, os.clock()
    local x, y, up = toast.anchor()
    if now - takenAt < 0.1 then y = up and y - taken or y + taken end
    for i = #toast.list, 1, -1 do -- свежее ближе к месту появления
        local item = toast.list[i]
        local tw, th = ui.measure(item.text, 'normal', 420 * S)
        local w, h = tw + 28 * S, th + 16 * S
        local alpha = math.min(1, (now - item.from) / SLIDE, (item.till + SLIDE - now) / SLIDE)
        alpha = math.max(alpha, 0)
        local left = U.clamp(x - w / 2, 8, raw.GetIO().DisplaySize.x - w - 8)
        local top = up and y - h or y
        top = top + (1 - alpha) * (up and 6 or -6) * S

        raw.SetNextWindowPos(Vec2(math.floor(left), math.floor(top)))
        raw.SetNextWindowSize(Vec2(w, h))
        ui.im.PushStyleVarFloat(raw.StyleVar.WindowBorderSize, 0)
        ui.im.Begin('##toast' .. i, nil, G.overlay.FLAGS + G.overlay.PASSIVE + raw.WindowFlags.NoBackground)
        theme.alpha = alpha
        ui.box(left, top, w, h, 'surface', 0.97)
        ui.frame(left, top, w, h, 'line')
        ui.list():AddRectFilled(Vec2(left, top), Vec2(left + 2 * S, top + h), ui.c(item.kind or 'accent'))
        ui.text(left + 14 * S, top + 8 * S, item.text, 'text', 'normal', nil, 420 * S)
        theme.alpha = 1
        ui.im.End()
        ui.im.PopStyleVar(1)

        local step = (h + 6 * S) * alpha
        y = up and y - step or y + step
    end
end)

return toast
