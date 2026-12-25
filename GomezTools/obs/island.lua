-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Остров OBS и боди-камера: то, что видно поверх игры.
local G, obs = ...
local U, ui, theme = G.util, G.ui, G.theme
local cfg, client = obs.cfg, obs.client
local raw = require 'mimgui'
local im, Vec2 = ui.im, raw.ImVec2
local floor, max, min = math.floor, math.max, math.min

local M = { previewTill = 0, openTill = 0 } -- до какого времени показывать для настройки

------------------------------------------------------------------ состояние OBS

-- Точка, главная строка и вторая строка: что сейчас важнее всего.
function M.status()
    if not client.ready() then
        -- тихие попытки раз в полминуты подпись не меняют, иначе она моргает
        local trying = client.state ~= 'off' and not (client.quiet and client.attempt > 2)
        return 'err', trying and 'OBS: подключаюсь' or 'OBS: нет связи', nil
    end
    local record, stream, replay, vcam = client.record, client.stream, client.replay, client.vcam
    local color, text, main = 'ok', 'OBS', nil
    if record.active then
        main, color = record, record.paused and 'warn' or 'err'
        text = (record.paused and 'ПАУЗА ' or 'REC ') .. client.time('record')
    elseif stream.active then
        main, color, text = stream, 'ok', 'LIVE ' .. client.time('stream')
    elseif replay.active then
        main, color, text = replay, 'warn', 'ПОВТОР'
    elseif vcam.active then
        main, color, text = vcam, 'accent', 'КАМЕРА'
    end
    local more = {}
    if stream.active and main ~= stream then more[#more + 1] = 'стрим' end
    if replay.active and main ~= replay then more[#more + 1] = 'повтор' end
    if vcam.active and main ~= vcam then more[#more + 1] = 'камера' end
    return color, text, #more > 0 and table.concat(more, ' · ') or nil
end

local function diagnostics()
    local parts, stats, hud = {}, client.stats, cfg.hud
    if hud.diag_fps and stats.fps > 0 then parts[#parts + 1] = ('%.0f FPS'):format(stats.fps) end
    if hud.diag_cpu then parts[#parts + 1] = ('CPU %.1f%%'):format(stats.cpu) end
    if hud.diag_disk and stats.disk > 0 then parts[#parts + 1] = U.bytes(stats.disk * 1048576) end
    if hud.diag_ping and client.ping then parts[#parts + 1] = client.ping .. ' мс' end
    return table.concat(parts, '  ')
end
M.diagnostics = diagnostics

------------------------------------------------------------------------ значки

local function micIcon(x, y, size, color, muted, alpha)
    local list, ink = ui.list(), ui.c(color, alpha)
    local bw, bh, aw, bottom = size * 0.44, size * 0.65, size * 0.72, y + size * 0.22
    list:AddRectFilled(Vec2(x - bw / 2, y - bh * 0.55), Vec2(x + bw / 2, y + bh * 0.15), ink, bw / 2, 15)
    list:AddLine(Vec2(x - aw / 2, y - size * 0.05), Vec2(x - aw / 2, bottom), ink, 1.5)
    list:AddLine(Vec2(x - aw / 2, bottom), Vec2(x + aw / 2, bottom), ink, 1.5)
    list:AddLine(Vec2(x + aw / 2, y - size * 0.05), Vec2(x + aw / 2, bottom), ink, 1.5)
    list:AddLine(Vec2(x, bottom), Vec2(x, y + size * 0.48), ink, 1.5)
    list:AddLine(Vec2(x - size * 0.26, y + size * 0.48), Vec2(x + size * 0.26, y + size * 0.48), ink, 1.5)
    if muted then ui.line(x - size * 0.52, y + size * 0.52, x + size * 0.52, y - size * 0.52, 'err', alpha, 2) end
end

local function speakerIcon(x, y, size, color, muted, alpha)
    local list, ink = ui.list(), ui.c(color, alpha)
    list:AddRectFilled(Vec2(x - size * 0.45, y - size * 0.2), Vec2(x - size * 0.18, y + size * 0.2), ink)
    list:AddQuadFilled(Vec2(x - size * 0.2, y - size * 0.2), Vec2(x + size * 0.12, y - size * 0.44),
        Vec2(x + size * 0.12, y + size * 0.44), Vec2(x - size * 0.2, y + size * 0.2), ink)
    if muted then
        ui.line(x + size * 0.22, y - size * 0.22, x + size * 0.5, y + size * 0.22, 'err', alpha, 2)
        ui.line(x + size * 0.5, y - size * 0.22, x + size * 0.22, y + size * 0.22, 'err', alpha, 2)
    else
        ui.line(x + size * 0.26, y - size * 0.18, x + size * 0.26, y + size * 0.18, color, alpha, 1.5)
        ui.line(x + size * 0.44, y - size * 0.32, x + size * 0.44, y + size * 0.32, color, alpha, 1.5)
    end
end

------------------------------------------------------------------------ кнопки

-- Кнопки развёрнутого острова. look() отдаёт подпись и цвет полосы снизу, если функция включена.
M.BUTTONS = {
    { id = 'rec', name = 'Запись: старт и стоп', run = client.toggleRecord,
        look = function() return client.record.active and 'Стоп' or 'Запись', client.record.active and 'err' end },
    { id = 'pause', name = 'Пауза записи', run = client.togglePause,
        look = function() return client.record.paused and 'Дальше' or 'Пауза', client.record.paused and 'warn' end },
    { id = 'mic', name = 'Микрофон', input = 'mic' },
    { id = 'mic_slider', name = 'Микрофон: громкость', input = 'mic', slider = true },
    { id = 'desk', name = 'Звуки ПК', input = 'desk' },
    { id = 'desk_slider', name = 'Звуки ПК: громкость', input = 'desk', slider = true },
    { id = 'replay', name = 'Сохранить повтор', run = client.saveReplay,
        look = function() return 'Сохр. повтор' end },
    { id = 'replay_toggle', name = 'Буфер повтора', run = client.toggleReplay,
        look = function() return 'Буфер', client.replay.active and 'warn' end },
    { id = 'shot', name = 'Скриншот OBS', run = client.screenshot, look = function() return 'Скриншот' end },
    { id = 'stream', name = 'Стрим', run = client.toggleStream,
        look = function() return client.stream.active and 'Стоп стрим' or 'Стрим', client.stream.active and 'ok' end },
    { id = 'vcam', name = 'Виртуальная камера', run = client.toggleVcam,
        look = function() return 'Камера', client.vcam.active and 'accent' end },
    { id = 'split', name = 'Разделить файл записи', run = client.split, look = function() return 'Новый файл' end },
    { id = 'chapter', name = 'Метка главы', run = function() client.chapter() end, look = function() return 'Метка' end },
    { id = 'studio', name = 'Режим студии', run = client.toggleStudio,
        look = function() return 'Студия', client.scenes.studio and 'accent' end },
    { id = 'settings', name = 'Меню OBS', run = function() G.menu.show('obs') end, look = function() return 'Меню' end },
}
local byId = {}
for _, item in ipairs(M.BUTTONS) do byId[item.id] = item end
M.byId = byId

function M.layout()
    local list = {}
    for id in cfg.hud.buttons_layout:gmatch('[%w_]+') do if byId[id] then list[#list + 1] = id end end
    return list
end

function M.setLayout(list)
    cfg.hud.buttons_layout = table.concat(list, ',')
    G.store.save()
end

local sliding = false -- тащат громкость: окно в это время не двигаем

local function drawVolume(button, x, y, w, h, live, alpha)
    local S, which = ui.S, button.input
    local input = client[which]
    local iconW = 26 * S
    local pressed = live and ui.zone('##mute' .. button.id, x, y, iconW, h)
    if pressed then client.toggleMute(which) end
    local tx, tw = x + iconW, w - iconW - 4 * S
    if live then
        local _, hovered, held = ui.zone('##volume' .. button.id, tx, y, tw, h)
        local wheel = raw.GetIO().MouseWheel
        if held then
            sliding = true
            client.setVolume(which, floor((raw.GetIO().MousePos.x - tx) / tw * 100 + 0.5) / 100, false)
        elseif raw.IsItemDeactivated() then
            client.setVolume(which, input.volume, true)
        elseif hovered and wheel ~= 0 then
            client.setVolume(which, floor((input.volume + (wheel > 0 and 0.05 or -0.05)) * 100 + 0.5) / 100, true)
        end
    end
    ui.box(x, y, w, h, 'surface', alpha)
    local volume = U.clamp(input.volume, 0, 1)
    ui.box(tx, y + 4 * S, tw, h - 8 * S, 'bg', alpha, 3)
    if volume > 0 then ui.box(tx, y + 4 * S, max(tw * volume, 3 * S), h - 8 * S, input.muted and 'err' or 'accent', 0.28 * alpha, 3) end
    ui.list():AddRectFilled(Vec2(tx + tw * volume - 1, y + 4 * S), Vec2(tx + tw * volume + 1, y + h - 4 * S), ui.c(input.muted and 'err' or 'accent', alpha))
    ui.frame(x, y, w, h, input.muted and 'err' or 'line', alpha * (input.muted and 0.6 or 1));
    (which == 'mic' and micIcon or speakerIcon)(x + iconW / 2, y + h / 2, 13 * S, input.muted and 'text2' or 'text', input.muted, alpha)
    local text = input.name == '' and 'не найден' or input.muted and 'выкл' or floor(volume * 100 + 0.5) .. '%'
    local lw, lh = ui.measure(text, 'small')
    ui.text(tx + (tw - lw) / 2, y + (h - lh) / 2, text, input.muted and 'text2' or 'text', 'small', alpha)
end

local function drawButton(id, x, y, w, h, live, alpha)
    local S, button = ui.S, byId[id]
    if button.input and (button.slider or cfg.hud.audio_sliders) then return drawVolume(button, x, y, w, h, live, alpha) end
    local text, color
    if button.input then
        local input = client[button.input]
        text = button.input == 'mic' and 'Микрофон' or 'Звуки ПК'
        color = input.muted and 'err' or 'ok'
    else
        text, color = button.look()
    end
    local pressed, hovered = false, false
    if live then pressed, hovered = ui.zone('##island' .. id, x, y, w, h) end
    ui.box(x, y, w, h, hovered and 'raised' or 'surface', alpha)
    ui.frame(x, y, w, h, hovered and 'text3' or 'line', alpha)
    if color then ui.list():AddRectFilled(Vec2(x, y + h - 2 * S), Vec2(x + w, y + h), ui.c(color, alpha)) end
    local tw, th = ui.measure(text, 'small')
    local at = x + (w - tw) / 2
    if button.input then
        at = at + 9 * S
        local icon = button.input == 'mic' and micIcon or speakerIcon
        icon(at - 12 * S, y + h / 2, 13 * S, 'text', client[button.input].muted, alpha)
    end
    ui.text(at, y + (h - th) / 2, text, 'text', 'small', alpha)
    if pressed then
        if button.input then client.toggleMute(button.input) else button.run() end
    end
end

------------------------------------------------------------------------- остров

local anim, manual, manualAt = 0, false, 0
local shift = { x = 0, y = 0, held = false, till = 0 } -- временный сдвиг, пока открыт чат
local place = { x = 0, y = 0, w = 0, h = 0 }

local function chatOpen() return sampIsChatInputActive() or sampIsDialogActive() end

-- Когда остров разворачивается: открыт чат, окно сервера или показан курсор.
local function interacting()
    if G.menu.open then return false end
    local mode = cfg.hud.expand_trigger
    local window = sampIsDialogActive() or sampIsCursorActive()
    if mode == 1 then return sampIsChatInputActive() end
    if mode == 2 then return window end
    return sampIsChatInputActive() or window
end

local function corner(sw, sh, w, h)
    local S, hud = ui.S, cfg.hud
    local pad, margin = 8 * S, U.clamp(hud.margin * S, 0, sh * 0.4)
    local mode, x, y = hud.pos_preset, (sw - w) / 2, sh - h - margin
    if mode == 6 then
        x = pad + (sw - w - pad * 2) * U.clamp(hud.custom_x, 0, 1)
        y = pad + (sh - h - pad * 2) * U.clamp(hud.custom_y, 0, 1)
    else
        if mode == 1 or mode == 2 or mode == 3 then y = margin end
        if mode == 2 or mode == 4 then x = margin elseif mode == 3 or mode == 5 then x = sw - w - margin end
    end
    return U.clamp(x, pad, sw - w - pad), U.clamp(y, pad, sh - h - pad)
end

local function glowColor()
    local glow = cfg.glow
    if glow.mode == 2 then
        local t = os.clock() * 0.8
        local function wave(k) return floor((math.sin(t + k * 2.0944) * 0.45 + 0.55) * 255) end
        return wave(0) * 65536 + wave(1) * 256 + wave(2)
    end
    return glow.own and tonumber(glow.color, 16) or theme.accent
end
M.glowColor = glowColor

local function drawGlow(x, y, w, h)
    local S, glow = ui.S, cfg.glow
    local power, color = U.clamp(glow.intensity, 0, 1), glowColor()
    if power <= 0.01 then return end
    local list = raw.GetBackgroundDrawList()
    local spread = U.clamp(glow.radius, 0.5, 3) * 14 * S
    for k = 6, 1, -1 do
        local t = k / 6
        local e = spread * t
        list:AddRectFilled(Vec2(x - e, y - e), Vec2(x + w + e, y + h + e), ui.c(color, power * 0.16 * (1 - t) + power * 0.02), 4 * S + e, 15)
    end
end

local function drawCompact(x, y, w, h, k, alpha)
    local S = ui.S
    local color, text, more = M.status()
    if cfg.hud.eco_fps then text, more = text .. '   ' .. os.date('%H:%M'), nil end
    local tw, th = ui.measureAt(text, 'semi', k)
    local badge = (client.mic.muted and 1 or 0) + (client.desk.muted and 1 or 0)
    local size = 14 * S * k
    local total = 8 * S * k + 8 * S + tw + badge * (size + 6 * S)
    local at = x + (w - total) / 2
    local double = more and cfg.hud.show_sub and h >= 34 * S
    local ty = y + (h - th) / 2 - (double and 7 * S * k or 0)
    ui.list():AddCircleFilled(Vec2(at + 4 * S * k, ty + th / 2), 4 * S * k, ui.c(color, alpha), 20)
    at = at + 8 * S * k + 8 * S
    ui.textAt(at, ty, text, 'text', 'semi', k, alpha)
    at = at + tw + 6 * S
    if client.mic.muted then micIcon(at + size / 2, ty + th / 2, size * 0.9, 'text2', true, alpha) at = at + size + 6 * S end
    if client.desk.muted then speakerIcon(at + size / 2, ty + th / 2, size * 0.9, 'text2', true, alpha) end
    if double then
        local sw = ui.measureAt(more, 'small', k)
        ui.textAt(x + (w - sw) / 2, ty + th - 1 * S, more, 'text2', 'small', k, alpha)
    end
end

local function compactSize(k)
    local S = ui.S
    local _, text = M.status()
    if cfg.hud.eco_fps then text = text .. '   00:00' end
    local badge = (client.mic.muted and 1 or 0) + (client.desk.muted and 1 or 0)
    local need = ui.measureAt(text, 'semi', k) + 40 * S * k + badge * (14 * S * k + 6 * S)
    return max(cfg.hud.width * S, need), max(20 * S, 36 * S * k)
end

local function hint()
    local hk = G.hotkeys
    return ('%s запись   %s микрофон   %s повтор'):format(hk.text('obs_record'), hk.text('obs_mic'), hk.text('obs_save'))
end

local ROW, GAP = 28, 6

local function draw()
    local S, hud, io = ui.S, cfg.hud, raw.GetIO()
    local sw, sh, eco = io.DisplaySize.x, io.DisplaySize.y, hud.eco_fps
    local active = interacting()

    -- пассивный режим: разворачиваем только по щелчку, и щелчок не должен закрывать чат
    if manual and not active then
        if os.clock() - manualAt > 0.4 then manual = false else sampSetChatInputEnabled(true) end
    end
    if wasKeyPressed(27) or wasKeyPressed(13) then manual = false end
    local target = hud.expanded and active and (not hud.passive_mode or manual) and client.ready() and 1 or 0
    if os.clock() < M.openTill then target = 1 end
    anim = eco and target or anim + (target - anim) * (1 - math.exp(-U.clamp(io.DeltaTime, 0.001, 0.1) * 14))
    if math.abs(target - anim) < 0.004 then anim = target end

    local k = U.clamp(hud.width, 50, 250) / 130
    local buttons = M.layout()
    local rows = math.ceil(#buttons / 2)
    local diag = hud.show_diag and diagnostics() or ''
    local w0, h0 = compactSize(k)
    local w1 = max(w0, 316 * S * max(0.85, min(k, 1.4)))
    local help = hint() -- клавиши внизу: если в ширину не помещаются, места под них не оставляем
    local hw = ui.measure(help, 'small')
    if hw >= w1 - 16 * S then help = nil end
    local h1 = (40 + rows * (ROW + GAP) + (diag ~= '' and 20 or 0) + (help and 24 or 6)) * S
    local w, h = floor(w0 + (w1 - w0) * anim), floor(h0 + (h1 - h0) * anim)

    local x, y = corner(sw, sh, w, h)
    x, y = floor(U.clamp(x + shift.x, 4, sw - w - 4)), floor(U.clamp(y + shift.y, 4, sh - h - 4))
    place.x, place.y, place.w, place.h = x, y, w, h

    local editing = G.menu.open
    local clickable = active and anim < 0.3 and (hud.passive_mode or not client.ready())
    local live = active and anim > 0.6
    if hud.eco_fps == false and cfg.glow.mode ~= 0 then drawGlow(x, y, w, h) end

    raw.SetNextWindowPos(Vec2(x, y))
    raw.SetNextWindowSize(Vec2(w, h))
    im.PushStyleVarFloat(raw.StyleVar.WindowBorderSize, 0)
    im.Begin('##island', nil, G.overlay.FLAGS + raw.WindowFlags.NoBackground + raw.WindowFlags.NoMove
        + ((editing or clickable or live) and 0 or raw.WindowFlags.NoInputs))
    ui.box(x, y, w, h, 'bg', 0.94 * hud.opacity)
    ui.frame(x, y, w, h, editing and 'accent' or 'line', editing and 0.6 or hud.opacity)

    if anim < 0.75 then drawCompact(x, y, w, h, k, (1 - anim / 0.75) * hud.opacity) end
    if anim > 0.2 then
        local alpha = (anim - 0.2) / 0.8
        local color, text, more = M.status()
        if more then text = text .. '  ·  ' .. more end
        local tw, th = ui.measure(text, 'semi')
        local at = x + (w - tw - 14 * S) / 2
        ui.list():AddCircleFilled(Vec2(at + 4 * S, y + 20 * S), 4 * S, ui.c(color, alpha), 20)
        ui.text(at + 14 * S, y + 20 * S - th / 2, text, 'text', 'semi', alpha)

        ui.list():PushClipRect(Vec2(x, y), Vec2(x + w, y + h), true)
        local bw = (w - 32 * S - 8 * S) / 2
        for i, id in ipairs(buttons) do
            local column, line = (i - 1) % 2, floor((i - 1) / 2)
            local wide = i == #buttons and column == 0
            drawButton(id, x + 16 * S + column * (bw + 8 * S), y + (40 + line * (ROW + GAP)) * S, wide and bw * 2 + 8 * S or bw, ROW * S, live, alpha)
        end
        local bottom = y + (40 + rows * (ROW + GAP) + 2) * S
        if diag ~= '' then
            local dw = ui.measure(diag, 'small')
            ui.text(x + (w - dw) / 2, bottom, diag, 'accent', 'small', 0.9 * alpha)
            bottom = bottom + 20 * S
        end
        if help and hw < w - 16 * S then ui.text(x + (w - hw) / 2, bottom, help, 'text2', 'small', 0.8 * alpha) end
        ui.list():PopClipRect()
    end

    if editing then
        -- меню открыто: остров можно поставить куда угодно, место запомнится
        local dx, dy = ui.drag('##islanddrag', x, y, w, h)
        if dx then
            local pad = 8 * S
            hud.pos_preset = 6
            hud.custom_x = U.clamp((x + dx - pad) / max(sw - w - pad * 2, 1), 0, 1)
            hud.custom_y = U.clamp((y + dy - pad) / max(sh - h - pad * 2, 1), 0, 1)
            G.store.save()
        end
    elseif clickable then
        if ui.zone('##islandopen', x, y, w, h) then
            if not client.ready() then
                G.menu.show('obs/link')
            else
                manual, manualAt = true, os.clock()
                sampSetChatInputEnabled(true)
            end
        end
        if raw.IsItemHovered() then ui.frame(x, y, w, h, client.ready() and 'accent' or 'err') end
    elseif live then
        -- за шапку остров можно отодвинуть, чтобы не мешал читать; через 20 секунд он вернётся
        local pressed, _, held = ui.zone('##islandhead', x, y, w, 36 * S)
        local delta = io.MouseDelta
        if held and not sliding and (delta.x ~= 0 or delta.y ~= 0) then
            shift.x, shift.y, shift.till, shift.moved = shift.x + delta.x, shift.y + delta.y, os.clock() + 20, true
        elseif pressed then
            if hud.passive_mode and not shift.moved then manual = false end
            shift.moved = false
        end
    end
    im.End()
    im.PopStyleVar(1)

    if not raw.IsMouseDown(0) then sliding = false end
    if (shift.x ~= 0 or shift.y ~= 0) and (not active or os.clock() > shift.till) and not raw.IsMouseDown(0) then
        local back = eco and 1 or 1 - math.exp(-U.clamp(io.DeltaTime, 0.001, 0.1) * 6)
        shift.x, shift.y = shift.x * (1 - back), shift.y * (1 - back)
        if math.abs(shift.x) < 0.5 and math.abs(shift.y) < 0.5 then shift.x, shift.y = 0, 0 end
    end
end

G.overlay.add('obs', 'остров OBS', function() return cfg.hud.enabled end, draw, function()
    if G.menu.open or not chatOpen() or not cfg.hud.expanded then return false end
    return cfg.hud.passive_mode or anim > 0.6
end)

-- Уведомления всплывают рядом с островом: под ним сверху экрана, над ним снизу.
function M.toastPlace()
    if not cfg.hud.enabled or place.w == 0 then return end
    local S, sh = ui.S, raw.GetIO().DisplaySize.y
    local up = place.y > sh * 0.45
    return { x = place.x + place.w / 2, y = up and place.y - 8 * S or place.y + place.h + 8 * S, up = up }
end

-------------------------------------------------------------------- боди-камера

function M.uid()
    if cfg.bodycam.uid ~= '' then return cfg.bodycam.uid end
    return G.account.uid and tostring(G.account.uid) or '000000'
end

local function bodycamShown()
    if not cfg.bodycam.enabled then return false end
    if os.clock() < M.previewTill then return true end
    return client.ready() and (client.record.active or client.stream.active or client.replay.active)
end

G.overlay.add('obs', 'боди-камера', bodycamShown, function()
    local S, cam = ui.S, cfg.bodycam
    local k = U.clamp(cam.scale, 0.7, 1.5)
    local uid = '#' .. M.uid()
    local what = client.record.active and 'record' or client.stream.active and 'stream' or client.replay.active and 'replay'
    local time = what and client.time(what) or '00:00:00'
    if #time == 5 then time = '00:' .. time end
    local date = os.date('%H:%M:%S %d-%m-%Y')

    local w1, th = ui.measureAt(uid, 'small', k)
    local w2 = ui.measureAt(time, 'small', k)
    local w3 = ui.measureAt(date, 'small', k)
    local gap, pad, dot = 7 * S * k, 10 * S * k, 4.5 * S * k
    local w, h = pad * 2 + w1 + gap + dot * 2 + gap + w2 + 12 * S * k + gap + w3, th + 15 * S * k
    local screen = raw.GetIO().DisplaySize
    local x = floor(U.clamp(cam.custom_x * (screen.x - w), 4, screen.x - w - 4))
    local y = floor(U.clamp(cam.custom_y * (screen.y - h), 4, screen.y - h - 4))

    local editing = G.menu.open
    raw.SetNextWindowPos(Vec2(x, y))
    raw.SetNextWindowSize(Vec2(w, h))
    im.PushStyleVarFloat(raw.StyleVar.WindowBorderSize, 0)
    im.Begin('##bodycam', nil, G.overlay.FLAGS + raw.WindowFlags.NoBackground + raw.WindowFlags.NoMove + (editing and 0 or raw.WindowFlags.NoInputs))
    ui.box(x, y, w, h, 'bg', 0.92)
    ui.frame(x, y, w, h, editing and 'accent' or 'line', editing and 0.6 or 1)
    local at, ty = x + pad, y + (h - th) / 2
    ui.textAt(at, ty, uid, 'text', 'small', k)
    at = at + w1 + gap
    ui.list():AddCircleFilled(Vec2(at + dot, y + h / 2), dot, ui.c('err', 0.8 + 0.2 * math.sin(os.clock() * 6)), 24)
    at = at + dot * 2 + gap
    ui.box(at, ty - 3 * S * k, w2 + 12 * S * k, th + 6 * S * k, 'err', 0.22, 3)
    ui.textAt(at + 6 * S * k, ty, time, 0xFF8A86, 'small', k)
    at = at + w2 + 12 * S * k + gap
    ui.textAt(at, ty, date, 'text2', 'small', k)
    if editing then
        local dx, dy = ui.drag('##bodycamdrag', x, y, w, h)
        if dx then
            cam.custom_x = U.clamp((x + dx) / max(screen.x - w, 1), 0, 1)
            cam.custom_y = U.clamp((y + dy) / max(screen.y - h, 1), 0, 1)
            G.store.save()
        end
    end
    im.End()
    im.PopStyleVar(1)
end)

return M
