-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Вкладка «OBS».
local G, obs = ...
local U, ui, theme, win = G.util, G.ui, G.theme, G.win
local cfg, client, media, island, proof = obs.cfg, obs.client, obs.media, obs.island, obs.proof
local raw = require 'mimgui'
local Vec2 = raw.ImVec2

local STATE = { off = 'Не подключён', connect = 'Подключаюсь…', http = 'Подключаюсь…', hello = 'Вхожу…', identify = 'Вхожу…', ready = 'Подключён' }

------------------------------------------------------------------ управление

local function tile(id, x, y, w, h, title, note, color, run)
    local S = ui.S
    local pressed, hovered = ui.zone('##tile' .. id, x, y, w, h)
    local hot = ui.hot('##tile' .. id, hovered)
    ui.box(x, y, w, h, theme.mix('surface', 'raised', hot))
    ui.frame(x, y, w, h, theme.mix('line', 'text3', hot))
    if color then ui.list():AddRectFilled(Vec2(x, y + h - 2 * S), Vec2(x + w, y + h), ui.c(color)) end
    ui.text(x + 14 * S, y + 11 * S, title, 'text')
    ui.text(x + 14 * S, y + 32 * S, note, color or 'text2', 'small')
    if pressed then run() end
end

local function tiles(list)
    local S = ui.S
    local x, y, w = ui.place()
    local gap, h = 8 * S, 60 * S
    local tw = (w - gap * 3) / 4
    for i, item in ipairs(list) do
        local column, line = (i - 1) % 4, math.floor((i - 1) / 4)
        tile(i, x + column * (tw + gap), y + line * (h + gap), tw, h, unpack(item, 1, 4))
    end
    ui.finish(x, y, w, math.ceil(#list / 4) * (h + gap))
end

local function sound(which, title)
    local input = client[which]
    local S = ui.S
    ui.row(title, input.name ~= '' and input.name or 'Источник не найден, выбери его на странице «Подключение»', 330 * S, 28 * S, function(x, y, w)
        local value, held = ui.sliderAt('##volume' .. which, x, y + 4 * S, 220 * S, U.clamp(input.volume, 0, 1) * 100, 0, 100, 1)
        if held then client.setVolume(which, value / 100, false)
        elseif raw.IsItemDeactivated() then client.setVolume(which, input.volume, true) end
        local text = input.muted and 'выкл' or ('%d%%'):format(value)
        local tw, th = ui.measure(text, 'mono')
        ui.text(x + 280 * S - tw, y + (28 * S - th) / 2, text, input.muted and 'err' or 'text', 'mono')
        if ui.switchAt('##mute' .. which, x + w - 32 * S, y + 5 * S, not input.muted) then client.toggleMute(which) end
    end)
end

local chapter = { name = '' }

local function drawControl()
    local ready = client.ready()
    local record, stream, replay, vcam = client.record, client.stream, client.replay, client.vcam
    ui.gap(16)
    if not ready then
        if ui.card(client.error ~= '' and ('OBS: ' .. client.error) or 'OBS не подключён.', 'err', client.state == 'off' and 'Подключиться' or STATE[client.state]) then client.connect() end
    end
    ui.disabled(not ready, function()
        tiles {
            { 'Запись', record.active and client.time('record') or 'не идёт', record.active and (record.paused and 'warn' or 'err') or nil, client.toggleRecord },
            { 'Пауза', record.paused and 'на паузе' or 'записи', record.paused and 'warn' or nil, client.togglePause },
            { 'Буфер повтора', replay.active and client.time('replay') or 'выключен', replay.active and 'warn' or nil, client.toggleReplay },
            { 'Сохранить повтор', 'последние секунды', nil, client.saveReplay },
            { 'Стрим', stream.active and (stream.status == 'reconnect' and 'переподключение' or client.time('stream')) or 'не идёт', stream.active and 'ok' or nil, client.toggleStream },
            { 'Виртуальная камера', vcam.active and 'включена' or 'выключена', vcam.active and 'accent' or nil, client.toggleVcam },
            { 'Скриншот OBS', 'в data\\screenshots', nil, client.screenshot },
            { 'Режим студии', client.scenes.studio and 'включён' or 'выключен', client.scenes.studio and 'accent' or nil, client.toggleStudio },
        }
        ui.section('Звук')
        sound('mic', 'Микрофон')
        sound('desk', 'Звуки ПК')

        if #client.scenes.list > 0 then
            ui.section('Сцены')
            local items = {}
            for i, name in ipairs(client.scenes.list) do items[i] = { name, name == client.scenes.current and 'main' or nil } end
            local pressed = ui.buttons('scene', items)
            if pressed then client.setScene(items[pressed][1]) end
        end

        ui.section('Во время записи')
        local S = ui.S
        ui.row('Метка главы', 'Нужен формат Hybrid MP4', 330 * S, 28 * S, function(x, y, w)
            local text = ui.inputAt('##chapter', x, y, w - 100 * S, chapter.name, { hint = 'Название, можно пусто', max = 64 })
            if text then chapter.name = text end
            if ui.buttonAt('##addchapter', x + w - 92 * S, y, 92 * S, 'Поставить') then
                client.chapter(U.trim(chapter.name) ~= '' and U.trim(chapter.name) or nil)
                chapter.name = ''
            end
        end)
        if ui.action('Начать новый файл', 'В OBS должно быть включено разделение файлов', 'Разделить') then client.split() end
        if client.scenes.studio and ui.action('Переход студии', 'Показать сцену из предпросмотра', 'Переход') then client.transition() end
    end)
    if stream.active then
        ui.section('Стрим')
        ui.value('Битрейт', nil, ('%.0f кбит/с'):format(stream.kbps), nil, 'mono')
        local lost = stream.total > 0 and stream.skipped / stream.total * 100 or 0
        ui.value('Потеряно кадров', nil, ('%d (%.1f%%)'):format(stream.skipped, lost), lost > 1 and 'err' or 'text', 'mono')
    end
    if obs.last then
        ui.gap(8)
        ui.note(obs.last.time .. '   ' .. obs.last.text, obs.last.kind ~= 'info' and obs.last.kind or 'text2')
    end
end

----------------------------------------------------------------- подключение

local showPassword = false
local resetAt -- когда нажали «Сбросить» в первый раз

local function inputs(current)
    local list = { { '', 'Как назначено в OBS' } }
    local known = current == ''
    for _, name in ipairs(client.inputs) do
        list[#list + 1] = { name, name }
        known = known or name == current
    end
    if not known then list[#list + 1] = { current, current } end
    return list
end

local function drawLink()
    local S, state = ui.S, client.state
    ui.gap(16)
    local text = STATE[state]
    if state == 'ready' then
        text = ('Подключён к OBS %s, задержка %s мс'):format(client.version.obs or '', client.ping or '–')
    elseif client.error ~= '' then
        text = 'Не подключён: ' .. client.error
    end
    if ui.card(text, state == 'ready' and 'ok' or client.error ~= '' and 'err' or 'text3', state == 'off' and 'Подключиться' or 'Отключиться') then
        if state == 'off' then client.attempt = 0 client.connect() else client.close() end
    end
    ui.field('Адрес', 'OBS на этом же компьютере: 127.0.0.1. На другом: его IP', cfg.main, 'host', { max = 64, trim = true })
    ui.field('Порт', 'По умолчанию 4455', cfg.main, 'port', { digits = true, max = 5, low = 1, high = 65535, font = 'mono' })
    ui.row('Пароль', 'Хранится в data\\secrets.json, этот файл никому не отправляй', 268 * S, 28 * S, function(x, y, w)
        local new = ui.inputAt('##password', x, y, w - 100 * S, obs.secret.password, { max = 128, password = not showPassword })
        if new then
            obs.secret.password = new
            client.wrongPassword = false
            G.store.save('secrets')
        end
        if ui.buttonAt('##show', x + w - 92 * S, y, 92 * S, showPassword and 'Скрыть' or 'Показать') then showPassword = not showPassword end
    end)
    ui.bool('Подключаться самому', 'При входе в игру и после обрыва связи', cfg.main, 'autoconnect')

    ui.section('Источники звука')
    if ui.select('Микрофон', nil, inputs(cfg.audio.mic_name), cfg.audio, 'mic_name') then client.findAudio() end
    if ui.select('Звуки ПК', nil, inputs(cfg.audio.desktop_name), cfg.audio, 'desktop_name') then client.findAudio() end

    ui.section('Если не подключается')
    ui.note('1. Нужен OBS Studio 28 или новее.')
    ui.note('2. В OBS: Сервис, Настройки сервера WebSocket, галочка «Включить сервер WebSocket».')
    ui.note('3. Там же кнопка «Показать сведения о подключении»: порт и пароль должны совпадать с тем, что здесь.')

    ui.section('Сброс')
    local sure = resetAt and os.clock() - resetAt < 4
    if ui.action('Сбросить настройки OBS', sure and 'Нажми ещё раз, чтобы сбросить' or 'Остров, камера, автоматика и клавиши станут как сразу после установки. Адрес, порт и пароль останутся',
        sure and 'Точно сбросить' or 'Сбросить', 'danger') then
        if sure then
            resetAt = nil
            G.store.reset('obs', { main = true })
            G.hotkeys.reset('obs')
            client.findAudio()
            obs.say('ok', 'Настройки OBS сброшены')
        else
            resetAt = os.clock()
        end
    end
end

---------------------------------------------------------------------- остров

local PLACES = {
    { 0, 'Снизу по центру' }, { 1, 'Сверху по центру' }, { 2, 'Сверху слева' }, { 3, 'Сверху справа' },
    { 4, 'Снизу слева' }, { 5, 'Снизу справа' }, { 6, 'Своё место' },
}
local adding = { id = nil }
local unfolded = false -- показать остров развёрнутым, пока открыта страница

local function drawButtonsList()
    local S = ui.S
    ui.section('Кнопки в развёрнутом острове')
    local list = island.layout()
    local used = {}
    for i, id in ipairs(list) do
        used[id] = true
        ui.row(island.byId[id].name, nil, 100 * S, 28 * S, function(x, y)
            local move
            if ui.iconAt('##up' .. i, x, y, 'up') and i > 1 then move = -1 end
            if ui.iconAt('##down' .. i, x + 32 * S, y, 'down') and i < #list then move = 1 end
            if ui.iconAt('##remove' .. i, x + 72 * S, y, 'close', 'ghost') and #list > 1 then
                table.remove(list, i)
                island.setLayout(list)
            elseif move then
                list[i], list[i + move] = list[i + move], list[i]
                island.setLayout(list)
            end
        end)
    end
    local free = {}
    for _, item in ipairs(island.BUTTONS) do if not used[item.id] then free[#free + 1] = { item.id, item.name } end end
    if #free > 0 then
        if used[adding.id] or not adding.id then adding.id = free[1][1] end
        ui.row('Добавить кнопку', nil, 330 * S, 28 * S, function(x, y, w)
            local picked = ui.selectAt('##addisland', x, y, w - 100 * S, free, adding.id)
            if picked then adding.id = picked end
            if ui.buttonAt('##addislandbutton', x + w - 92 * S, y, 92 * S, 'Добавить') then
                list[#list + 1] = adding.id
                island.setLayout(list)
            end
        end)
    end
end

local function drawIsland()
    local hud, glow = cfg.hud, cfg.glow
    ui.gap(16)
    ui.note('Остров сейчас на экране: все изменения видны сразу, и его можно перетащить мышкой, пока открыто меню.')
    ui.bool('Показывать остров', nil, hud, 'enabled')
    ui.bool('Экономия FPS', 'Без подсветки и анимаций, рядом с таймером часы', hud, 'eco_fps')
    ui.slide('Размер', nil, hud, 'width', 50, 250, 5, '%d', 200)
    ui.slide('Прозрачность', nil, hud, 'opacity', 0.25, 1, 0.05, function(v) return ('%.0f%%'):format(v * 100) end, 200)
    ui.select('Место на экране', nil, PLACES, hud, 'pos_preset', 200)
    if hud.pos_preset ~= 6 then ui.slide('Отступ от края', nil, hud, 'margin', 0, 300, 2, '%d', 200) end
    ui.bool('Вторая строка', 'Стрим, повтор и камера, если идёт запись', hud, 'show_sub')

    ui.section('Разворачивание')
    ui.bool('Разворачивать в чате', 'Появляются кнопки, громкость и состояние OBS', hud, 'expanded')
    ui.disabled(not hud.expanded, function()
        ui.choice('Когда', nil, { { 0, 'Чат и окна' }, { 1, 'Только чат' }, { 2, 'Только окна' } }, hud, 'expand_trigger')
        ui.bool('Только по щелчку', 'Остров сам не раскрывается, пока на него не нажмёшь', hud, 'passive_mode')
        ui.bool('Громкость прямо в кнопках звука', 'Щелчок по значку выключает, колесо меняет на 5%', hud, 'audio_sliders')
        ui.row('Показать развёрнутым', 'Чтобы настроить кнопки, не открывая чат', 32 * ui.S, 18 * ui.S, function(x, y)
            if ui.switchAt('##previewopen', x, y, unfolded) then unfolded = not unfolded end
        end)
        if unfolded then island.openTill = os.clock() + 0.3 end
        drawButtonsList()
        ui.section('Состояние OBS в острове')
        ui.bool('Показывать строку состояния', nil, hud, 'show_diag')
        ui.disabled(not hud.show_diag, function()
            ui.bool('Кадры в секунду', nil, hud, 'diag_fps')
            ui.bool('Загрузка процессора', nil, hud, 'diag_cpu')
            ui.bool('Место на диске', nil, hud, 'diag_disk')
            ui.bool('Задержка связи', nil, hud, 'diag_ping')
        end)
    end)

    ui.section('Подсветка')
    ui.choice('Режим', nil, { { 0, 'Нет' }, { 1, 'Цвет' }, { 2, 'Радуга' } }, glow, 'mode')
    if glow.mode ~= 0 then
        ui.slide('Яркость', nil, glow, 'intensity', 0.05, 1, 0.05, function(v) return ('%.0f%%'):format(v * 100) end, 200)
        ui.slide('Радиус', nil, glow, 'radius', 0.5, 3, 0.1, function(v) return ('%.1f'):format(v) end, 200)
    end
    if glow.mode == 1 then
        ui.bool('Свой цвет', 'Иначе цвет акцента, как в HUD', glow, 'own')
        if glow.own then
            if glow.color == 'accent' then glow.color = ('%06X'):format(theme.accent) end
            ui.row('Цвет подсветки', nil, 28 * ui.S, 28 * ui.S, function(x, y)
                local picked = ui.colorAt('##glow', x, y, 28 * ui.S, glow.color)
                if picked then glow.color = picked; G.store.save() end
            end)
        end
    end

    ui.section('Уведомления')
    ui.choice('Где показывать', nil, { { 0, 'Чат' }, { 1, 'Возле острова' }, { 2, 'И там, и там' } }, cfg.notify, 'mode')
    ui.slide('Сколько держать', nil, cfg.notify, 'duration', 1, 8, 0.5, function(v) return ('%.1f с'):format(v) end, 200)
    if ui.action('Пример', nil, 'Показать') then obs.say('ok', 'Так выглядит уведомление') end
end

----------------------------------------------------------------- боди-камера

local function drawCam()
    local cam = cfg.bodycam
    ui.gap(16)
    ui.bool('Боди-камера', 'Плашка с номером, таймером и датой, пока идёт запись, стрим или буфер', cam, 'enabled')
    ui.disabled(not cam.enabled, function()
        ui.field('Номер', cam.uid == '' and 'Пусто: твой UID, скрипт узнаёт его сам. Сейчас #' .. island.uid() or 'Пусто: твой UID', cam, 'uid', { max = 16, trim = true, font = 'mono', hint = island.uid() })
        ui.slide('Размер', nil, cam, 'scale', 0.7, 1.5, 0.05, function(v) return ('%.0f%%'):format(v * 100) end, 200)
        ui.slide('По ширине экрана', nil, cam, 'custom_x', 0, 1, 0.01, function(v) return ('%.0f%%'):format(v * 100) end, 200)
        ui.slide('По высоте экрана', nil, cam, 'custom_y', 0, 1, 0.01, function(v) return ('%.0f%%'):format(v * 100) end, 200)
        ui.gap(8)
        ui.note('Пока открыта эта страница, плашка видна на экране, её можно перетащить мышкой.')
    end)
    if not ui.sift then island.previewTill = os.clock() + 0.3 end
end

------------------------------------------------------------------ автоматика

local function drawAuto()
    local auto = cfg.auto
    ui.gap(16)
    ui.bool('Сохранять повтор при смерти', 'Буфер повтора должен быть запущен' .. (cfg.proof.death and '. Вместе с чатом и скриншотом, см. «Доказательства»' or ''), auto, 'save_on_death')
    ui.disabled(not auto.save_on_death, function()
        ui.slide('Не чаще, чем раз в', nil, auto, 'cooldown_death', 5, 120, 5, '%d с', 200)
    end)
    ui.bool('Запись при низком здоровье', 'Включится, когда здоровье упадёт через порог', auto, 'rec_on_low_hp')
    ui.disabled(not auto.rec_on_low_hp, function()
        ui.slide('Порог здоровья', nil, auto, 'low_hp_threshold', 5, 95, 5, '%d', 200)
    end)
    ui.bool('Запись при посадке в машину', nil, auto, 'rec_in_vehicle')
    ui.bool('Сообщать о срабатывании', nil, auto, 'notify_triggers')
    ui.section('Горячие клавиши')
    for _, item in ipairs(G.hotkeys.list) do if item.block == 'obs' then ui.hotkey(item.id) end end
end

------------------------------------------------------------------- медиатека

local SORT = { { 0, 'Сначала новые' }, { 1, 'Сначала старые' }, { 2, 'Имя А-Я' }, { 3, 'Имя Я-А' }, { 4, 'Сначала большие' }, { 5, 'Сначала маленькие' } }
local folder

local function drawTile(item, x, y, w, h)
    local S = ui.S
    local picture = w * 9 / 16
    local pressed, hovered = ui.zone('##video' .. item.name, x, y, w, h)
    local chosen = media.selected == item
    local hot = ui.hot('##video' .. item.name, hovered)
    ui.box(x, y, w, h, chosen and 'raised' or theme.mix('surface', 'raised', hot))
    local texture = obs.thumbs.texture(item)
    if texture then
        ui.list():AddImageRounded(texture, Vec2(x + 1, y + 1), Vec2(x + w - 1, y + picture), Vec2(0, 0), Vec2(1, 1), ui.c('white'), 4 * S, 3)
    else
        ui.list():AddTriangleFilled(Vec2(x + w / 2 - 7 * S, y + picture / 2 - 10 * S), Vec2(x + w / 2 - 7 * S, y + picture / 2 + 10 * S),
            Vec2(x + w / 2 + 11 * S, y + picture / 2), ui.c('text3'))
    end
    if item.replay then
        local tw, th = ui.measure('повтор', 'small')
        ui.box(x + 6 * S, y + 6 * S, tw + 12 * S, th + 4 * S, 'bg', 0.85, 3)
        ui.text(x + 12 * S, y + 8 * S, 'повтор', 'warn', 'small')
    end
    ui.list():PushClipRect(Vec2(x, y), Vec2(x + w - 6 * S, y + h), true)
    ui.text(x + 8 * S, y + picture + 6 * S, item.name, 'text', 'small')
    ui.text(x + 8 * S, y + picture + 23 * S, U.bytes(item.size) .. '   ' .. item.date, 'text2', 'small')
    ui.list():PopClipRect()
    ui.frame(x, y, w, h, chosen and 'accent' or theme.mix('line', 'text3', hot))
    if pressed then
        if chosen and raw.GetIO().MouseDoubleClicked[0] then media.play(item) end
        media.selected = item
    end
    if hovered then
        raw.SetCursorScreenPos(Vec2(x, y))
        if ui.measure(item.name, 'small') > w - 14 * S then ui.hover(item.name) end
    end
end

local function drawLine(item)
    local S = ui.S
    local x, y, w = ui.place()
    local h = 30 * S
    local pressed, hovered = ui.zone('##videoline' .. item.name, x, y, w, h)
    local chosen = media.selected == item
    local hot = ui.hot('##videoline' .. item.name, hovered)
    if chosen or hot > 0 then ui.box(x, y, w, h, chosen and 'raised' or 'surface', chosen and 1 or hot) end
    if chosen then ui.list():AddRectFilled(Vec2(x, y + 4 * S), Vec2(x + 2 * S, y + h - 4 * S), ui.c('accent')) end
    local _, th = ui.measure('А')
    ui.list():PushClipRect(Vec2(x, y), Vec2(x + w - 230 * S, y + h), true)
    ui.text(x + 10 * S, y + (h - th) / 2, item.name, 'text')
    ui.list():PopClipRect()
    local size = U.bytes(item.size)
    local tw = ui.measure(item.date, 'small')
    local sw, sh = ui.measure(size, 'small')
    ui.text(x + w - tw - 8 * S, y + (h - sh) / 2, item.date, 'text2', 'small')
    ui.text(x + w - 130 * S - sw, y + (h - sh) / 2, size, 'text2', 'small')
    if pressed then media.selected = item end
    ui.finish(x, y, w, h)
end

local function drawMedia()
    local S = ui.S
    if not ui.sift then media.seenAt = os.clock() end
    media.refresh()
    local wx, wy, ww = ui.place()
    local x, y, w = wx + 16 * S, wy + 4 * S, ww - 32 * S

    if folder == nil or (folder == '' and media.folder ~= '') then folder = media.folder end
    local text, entered = ui.inputAt('##folder', x, y, w - 316 * S, folder, { hint = 'Папка с видео, например D:\\Видео', max = 260, enter = true })
    if text then folder = text end
    local at = x + w - 308 * S
    if ui.buttonAt('##openfolder', at, y, 92 * S, 'Показать') or entered then
        cfg.media.folder = U.trim(folder)
        G.store.save()
        media.open(cfg.media.folder ~= '' and cfg.media.folder or media.obsFolder())
        folder = media.folder
    end
    if ui.buttonAt('##obsfolder', at + 100 * S, y, 108 * S, 'Папка OBS') then
        local path = media.obsFolder()
        if path == '' then
            media.note = 'OBS ещё не сказал, куда пишет: подключись к нему'
        else
            cfg.media.folder = ''
            G.store.save()
            media.open(path)
            folder = media.folder
        end
    end
    if ui.buttonAt('##refresh', at + 216 * S, y, 92 * S, 'Обновить') then media.open(media.folder) end

    y = y + 36 * S
    local query = ui.inputAt('##search', x, y, 208 * S, media.search, { hint = 'Поиск по имени', max = 64 })
    if query then media.setSearch(query) end
    local kind, kindW = ui.choiceAt('##kind', x + 216 * S, y, { { 0, 'Все' }, { 1, 'Записи' }, { 2, 'Повторы' } }, cfg.media.kind)
    if kind then cfg.media.kind = kind; G.store.save(); media.touch() end
    local view, viewW = ui.choiceAt('##view', x + w - 134 * S, y, { { 0, 'Плитки' }, { 1, 'Список' } }, cfg.media.view, 134 * S)
    if view then cfg.media.view = view; G.store.save(); media.touch() end
    local sortX = x + 224 * S + kindW
    local sort = ui.selectAt('##sort', sortX, y, x + w - viewW - 8 * S - sortX, SORT, cfg.media.sort)
    if sort then cfg.media.sort = sort; G.store.save(); media.touch() end

    y = y + 40 * S
    local bottom = raw.GetWindowPos().y + raw.GetWindowHeight() - 96 * S
    raw.SetCursorScreenPos(Vec2(wx, y))
    ui.scroll('##gallery' .. media.page .. cfg.media.view, 0, function()
        if media.error ~= '' then return ui.note(media.error, 'warn') end
        if #media.shown == 0 then return ui.note(media.scanning and 'Читаю папку…' or 'Видео по этим условиям нет') end
        local size = media.pageSize()
        local gx, gy, gw = ui.place()
        local gap = 8 * S
        local tw = (gw - gap * 3) / 4
        local th = tw * 9 / 16 + 44 * S
        for i = (media.page - 1) * size + 1, math.min(media.page * size, #media.shown) do
            local k = (i - 1) % size
            if cfg.media.view == 1 then
                drawLine(media.shown[i])
            else
                drawTile(media.shown[i], gx + k % 4 * (tw + gap), gy + math.floor(k / 4) * (th + gap), tw, th)
            end
        end
        if cfg.media.view == 0 then ui.finish(gx, gy, gw, math.ceil(size / 4) * (th + gap)) end
    end, bottom - y)

    -- низ: выбранное видео и страницы
    y = bottom + 8 * S
    ui.line(wx, y, wx + ww, y, 'line')
    y = y + 12 * S
    local item = media.selected
    if item then
        ui.list():PushClipRect(Vec2(x, y), Vec2(x + w - 190 * S, y + 20 * S), true)
        ui.text(x, y, item.name, 'text')
        ui.list():PopClipRect()
        if ui.buttonAt('##play', x, y + 28 * S, 92 * S, 'Открыть', 'main') then media.play(item) end
        if ui.buttonAt('##reveal', x + 100 * S, y + 28 * S, 140 * S, 'Показать в папке') then
            G.menu.hide()
            win.showInFolder(item.path)
        end
        if ui.buttonAt('##copy', x + 248 * S, y + 28 * S, 148 * S, 'Скопировать путь') then
            setClipboardText(U.cp(item.path))
            media.note = 'Путь скопирован'
        end
    else
        ui.text(x, y, 'Выбери видео, чтобы открыть его. Двойной щелчок открывает сразу.', 'text2', 'small')
        if cfg.media.view == 0 then
            if ui.buttonAt('##thumbs', x, y + 28 * S, 124 * S, 'Сделать кадры') then media.makeThumbs(true) end
            if ui.switchAt('##autothumbs', x + 136 * S, y + 33 * S, cfg.media.auto) then cfg.media.auto = not cfg.media.auto; G.store.save() end
            ui.text(x + 176 * S, y + 35 * S, 'сами', 'text2', 'small')
        end
    end
    local note = media.note ~= '' and media.note or media.status
    local nw = ui.measure(note, 'small')
    ui.text(x + w - math.min(nw, 380 * S), y + 2 * S, U.cut(note, 60), 'text2', 'small')
    local pages = ('%d из %d'):format(media.page, media.pages())
    local pw, ph = ui.measure(pages, 'small')
    if ui.iconAt('##prev', x + w - 150 * S, y + 28 * S, 'left') then media.setPage(media.page - 1) end
    ui.text(x + w - 75 * S - pw / 2, y + 28 * S + (28 * S - ph) / 2, pages, 'text', 'small')
    if ui.iconAt('##next', x + w - 28 * S, y + 28 * S, 'right') then media.setPage(media.page + 1) end
end

--------------------------------------------------------------- доказательства

-- Точка состояния и подпись: видео, скриншот, чат, кто рядом. Возвращает, где кончилась.
local function chip(x, y, color, name, more)
    local S = ui.S
    local _, th = ui.measure('А', 'small')
    ui.list():AddCircleFilled(Vec2(x + 3.5 * S, y + th / 2 + 0.5 * S), 3.5 * S, ui.c(color), 16)
    x = x + 13 * S
    ui.text(x, y, name, 'text', 'small')
    x = x + ui.measure(name, 'small') + 5 * S
    ui.text(x, y, more, 'text2', 'small')
    return x + ui.measure(more, 'small') + 20 * S
end

local function drawProofItem(item)
    local S = ui.S
    local x, y, w = ui.place()
    local h, pw, ph = 92 * S, 128 * S, 72 * S
    ui.line(x, y, x + w, y, 'line')
    if not raw.IsRectVisibleVec2(Vec2(x, y), Vec2(x + w, y + h)) then return ui.finish(x, y, w, h) end
    local top = y + 10 * S
    ui.box(x, top, pw, ph, 'surface')
    local texture = item.picture and obs.thumbs.texture(item.picture)
    if texture then ui.list():AddImageRounded(texture, Vec2(x, top), Vec2(x + pw, top + ph), Vec2(0, 0), Vec2(1, 1), ui.c('white'), 4 * S, 15) end
    local label = item.movie and (item.length or 'видео') or item.ready and 'без видео' or ''
    if label ~= '' then
        local lw, lh = ui.measure(label, 'small')
        ui.box(x + pw - lw - 14 * S, top + ph - lh - 8 * S, lw + 8 * S, lh + 2 * S, 'bg', 0.85, 3)
        ui.text(x + pw - lw - 10 * S, top + ph - lh - 7 * S, label, 'text', 'small')
    end
    local pressed, hovered = ui.zone('##proofopen' .. item.path, x, top, pw, ph)
    local hot = ui.hot('##proofopen' .. item.path, hovered and item.picture)
    if hot > 0 then ui.frame(x, top, pw, ph, 'text3', hot) end
    if hovered and item.picture then ui.hover('Открыть скриншот или видео') end
    if pressed and item.picture then media.play(item.picture) end

    local bw = 150 * S
    local tx, room = x + pw + 14 * S, w - pw - 14 * S - bw - 16 * S
    local fw = G.byId.forum and G.events.alive('forum') and ui.measure('Жалоба') + 24 * S or 0 -- жалоба по этому доказательству
    local _, th = ui.measure('А', 'semi')
    ui.list():PushClipRect(Vec2(tx, y), Vec2(tx + room - (fw > 0 and fw + 8 * S or 0), y + h), true)
    ui.text(tx, top - 1 * S, item.place or '', 'text', 'semi')
    ui.text(tx + (item.place and ui.measure(item.place, 'semi') + 10 * S or 0), top + 1.5 * S,
        item.when .. (item.reason and ', ' .. item.reason or ''), 'text2', 'small')
    ui.text(tx, top + th + 1 * S, item.near or 'Читаю…', 'text2', 'small')
    ui.list():PopClipRect()
    if item.ready then
        local text = ui.inputAt('##proofnote' .. item.path, tx, top + 44 * S, room, item.note, { hint = 'Подпись: кто и за что', max = 120 })
        if text then proof.setNote(item, text) end
    end
    if fw > 0 and item.ready and ui.buttonAt('##proofforum' .. item.path, x + w - bw - 8 * S - fw, top, fw, 'Жалоба') then
        G.byId.forum.forum.draft.from(item)
        G.menu.show('forum/new')
    end
    if ui.buttonAt('##prooffolder' .. item.path, x + w - bw, top, bw, 'Открыть папку') then
        G.menu.hide()
        win.open(item.path)
    end
    if ui.buttonAt('##proofchat' .. item.path, x + w - bw, top + 44 * S, bw, 'Скопировать чат') then
        setClipboardText(U.cp(proof.text(item)))
        G.toast.show('Чат и ники скопированы', 'ok')
    end
    ui.finish(x, y, w, h)
end

local function drawProof()
    local S, set = ui.S, cfg.proof
    if not ui.sift then proof.seenAt = os.clock() end
    local video, videoText = 'ok', proof.seconds and proof.seconds .. ' с' or ''
    if not set.video then video, videoText = 'text3', 'не берём'
    elseif not client.ready() then video, videoText = 'warn', 'OBS не подключён'
    elseif not client.replay.active then video, videoText = 'warn', 'буфер не запущен' end

    ui.gap(12)
    local x, y, w = ui.place()
    local h = 84 * S
    ui.box(x, y, w, h, 'surface')
    ui.frame(x, y, w, h, 'line')
    ui.text(x + 16 * S, y + 14 * S, 'Сохранить доказательство', 'text', 'semi')
    ui.text(x + 16 * S, y + 32 * S, 'Всё сразу и в одной папке с датой, местом и твоим ником', 'text2', 'small')
    local at = chip(x + 16 * S, y + 57 * S, video, 'Видео', videoText)
    at = chip(at, y + 57 * S, set.shot and 'ok' or 'text3', 'Скриншот', not set.shot and 'не берём' or set.time and 'после /time' or '')
    at = chip(at, y + 57 * S, 'ok', 'Чат', set.lines .. ' строк')
    chip(at, y + 57 * S, 'ok', 'Кто рядом', ('до %d м'):format(set.near))
    local bw = ui.measure('Сохранить сейчас') + 24 * S
    if ui.buttonAt('##proofnow', x + w - bw - 16 * S, y + 14 * S, bw, 'Сохранить сейчас', 'main') then proof.make() end
    local key = G.hotkeys.text('obs_proof')
    local kw = ui.measure(key, 'mono')
    ui.text(x + w - 28 * S - bw - kw, y + 20 * S, key, 'text2', 'mono')
    ui.finish(x, y, w, h)
    if video == 'warn' and client.ready() then
        ui.gap(8)
        if ui.card('Буфер повтора в OBS не запущен, поэтому видео в доказательство не попадёт.', 'warn', 'Запустить буфер') then client.toggleReplay() end
    end

    ui.section('Сохранённые')
    if #proof.list == 0 then ui.note('Пока пусто.') end
    local count = proof.shown()
    for i = 1, count do drawProofItem(proof.list[i]) end
    if count < #proof.list then
        ui.gap(8)
        if ui.buttons('proofall', { { ('Показать ещё %d'):format(#proof.list - count) } }) then proof.all = true end
    elseif proof.more > 0 then
        ui.note(('Здесь последние %d, ещё %d лежат в папке.'):format(#proof.list, proof.more))
    end

    ui.section('Что сохранять')
    ui.hotkey('obs_proof')
    ui.bool('Видео из буфера повтора', 'Буфер в OBS должен быть запущен' .. (proof.seconds and ('. Сейчас в нём последние %d %s')
        :format(proof.seconds, U.plural(proof.seconds, 'секунда', 'секунды', 'секунд')) or ''), set, 'video')
    ui.bool('Скриншот', 'Тот же, что по F8. Копия ляжет в папку доказательства', set, 'shot')
    ui.disabled(not set.shot, function()
        ui.bool('Сначала /time', 'Скрипт пишет /time, ждёт, пока откроются часы, и только потом жмёт F8', set, 'time')
        ui.slide('Пауза после /time', 'Если часы не успевают открыться, поставь больше', set, 'pause', 300, 4000, 100,
            function(ms) return (('%.1f с'):format(ms / 1000):gsub('%.', ',')) end, 200)
    end)
    ui.stepper('Строк чата', nil, set, 'lines', 10, 200, 10)
    ui.slide('Кто рядом', 'Ники, ID и расстояние до каждого', set, 'near', 10, 150, 10, '%d м', 200)
    ui.bool('Сохранять и при смерти', 'Вместо одного повтора. Как и повтор, только при запущенном буфере', set, 'death')
    if ui.action('Папка', proof.folder(), 'Открыть') then
        win.makeFolders(proof.folder())
        G.menu.hide()
        win.open(proof.folder())
    end
end

---------------------------------------------------------------------- журнал

local function drawLog()
    local colors = { ok = 'ok', warn = 'warn', err = 'err', info = 'text' }
    ui.section('Что происходило')
    if #obs.journal == 0 then ui.note('Пока пусто.') end
    for i = #obs.journal, math.max(1, #obs.journal - 24), -1 do
        local item = obs.journal[i]
        ui.note(item.time .. '   ' .. item.text, colors[item.kind] or 'text2')
    end
    if #obs.journal > 0 and ui.buttons('log', { { 'Очистить' } }) then obs.journal = {} end

    ui.section('Проверка')
    local folder8 = win.ansiToUtf8(G.store.folder)
    local trouble = client.error ~= '' and client.error or 'Страница «Подключение» подскажет, что включить'
    if client.ready() then trouble = nil end
    ui.value('Связь с OBS', trouble, STATE[client.state], client.ready() and 'ok' or 'err')
    ui.value('OBS и WebSocket', nil, client.version.obs and ('%s, %s'):format(client.version.obs, client.version.socket or '') or '–', nil, 'mono')
    ui.value('Настройки сохраняются', folder8, G.store.failed and 'нет' or 'да', G.store.failed and 'err' or 'ok')
    local helper = doesFileExist(G.root .. '\\obs\\thumbs.ps1')
    ui.value('Кадры для медиатеки', 'Файл obs\\thumbs.ps1', helper and 'на месте' or 'нет файла', helper and 'ok' or 'err')
    ui.gap(8)
    local pressed = ui.buttons('logfolder', { { 'Папка с настройками' }, { 'Папка скриншотов' } })
    if pressed == 1 then
        win.open(folder8)
    elseif pressed == 2 then
        win.makeFolder(folder8 .. '\\screenshots')
        win.open(folder8 .. '\\screenshots')
    end
    ui.gap(8)
    ui.note('Блок вырос из cOBS Studio 2.7 того же автора')
end

return {
    pages = {
        { id = 'control', title = 'Управление', about = 'Запись, стрим и повтор прямо из игры',  draw = drawControl },
        { id = 'link',    title = 'Подключение', about = 'Адрес, пароль и источники звука', draw = drawLink },
        { id = 'view',    title = 'Остров', about = 'Полоска с записью поверх игры',      draw = drawIsland },
        { id = 'cam',     title = 'Боди-камера', about = 'Рамка с ником, временем и сервером', draw = drawCam },
        { id = 'auto',    title = 'Автоматика', about = 'Что включать и сохранять самому',  draw = drawAuto },
        { id = 'proof',   title = 'Доказательства', about = 'Повтор, /time и скрин одной кнопкой', draw = drawProof },
        { id = 'media',   title = 'Медиатека', about = 'Записи и скриншоты, не выходя из игры',   draw = drawMedia, free = true },
        { id = 'log',     title = 'Журнал', about = 'Что происходило с OBS',      draw = drawLog },
    },
}
