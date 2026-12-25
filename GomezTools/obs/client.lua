-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Связь с OBS Studio: протокол obs-websocket v5 (OBS 28 и новее) поверх сокета Windows.
-- Ничего не ждёт: каждый кадр забирает то, что уже пришло, поэтому игра не подвисает.
local G, obs = ...
local U = G.util
local json = U.json
local crypto = G.load('obs/crypto')
local net = G.net

local cfg = obs.cfg

-- state: off -> connect -> http -> hello -> identify -> ready
local client = {
    state = 'off', error = '', ping = nil, attempt = 0,
    record = {}, stream = {}, replay = {}, vcam = {}, scenes = {}, stats = {}, version = {},
    mic  = { name = '', muted = false, volume = 1 },
    desk = { name = '', muted = false, volume = 1 },
    inputs = {},        -- все источники звука OBS, для выбора в меню
    mediaChanged = 0,   -- растёт, когда OBS дописал файл: медиатеке пора обновиться
}

local conn -- соединение, пока оно есть
local pending, sequence = {}, 0
local deadline, nextPoll, nextTry, forcePoll = 0, 0, 0, false

local function resetStatus()
    client.record = { active = false, paused = false, status = 'off', seconds = 0, at = 0, folder = client.record.folder, path = client.record.path }
    client.stream = { active = false, status = 'off', seconds = 0, at = 0, congestion = 0, skipped = 0, total = 0, kbps = 0 }
    client.replay = { active = false, since = nil, path = client.replay.path }
    client.vcam   = { active = false }
    client.scenes = { list = {}, current = '', preview = '', studio = false }
    client.stats  = { cpu = 0, fps = 0, memory = 0, disk = 0 }
    client.mic.muted, client.desk.muted = false, false
    client.ping = nil
end
resetStatus()

function client.ready() return client.state == 'ready' end

---------------------------------------------------------------------- сокет

local function drop()
    if conn then conn:close() end
    conn, pending = nil, {}
    client.state = 'off'
    resetStatus()
end

-- Сообщение для OBS. Мы подключались сами, поэтому кадры всегда с маской.
local function frame(opcode, payload)
    if conn and not conn:send(opcode, payload, true) then client.lost('ошибка отправки') end
end

---------------------------------------------------------------- подключение

local function address()
    local host = U.trim(cfg.main.host)
    if host == '' or host:lower() == 'localhost' then return '127.0.0.1' end
    local parts = { host:match('^(%d+)%.(%d+)%.(%d+)%.(%d+)$') }
    if #parts ~= 4 then return nil end
    for _, part in ipairs(parts) do if tonumber(part) > 255 then return nil end end
    return host
end

-- Пока ты не вошёл на сервер, о связи, которую скрипт поднимает сам, молчим: об этом скажет блок при входе.
local function tell(kind, text)
    if client.quiet and G.hello.pending then obs.log(text, kind) else obs.say(kind, text) end
end

-- quiet: скрипт пробует сам, без сообщений о каждой неудаче
function client.connect(quiet)
    if client.state ~= 'off' then
        if not quiet then obs.say('info', client.ready() and 'Уже подключён к OBS' or 'Уже подключаюсь, подожди пару секунд') end
        return
    end
    client.quiet = quiet or false
    client.wrongPassword = false
    if not quiet then client.attempt = 0 end

    local host = address()
    if not host then
        client.error = 'Адрес должен быть IP, например 192.168.0.10, или localhost'
        return tell('err', client.error)
    end
    conn = net.connect(host, cfg.main.port)
    if not conn then
        client.error = 'Windows не дала открыть соединение'
        return tell('err', client.error)
    end
    pending = {}
    client.state, client.error = 'connect', ''
    deadline = os.clock() + 3
    obs.log(('Подключаюсь к %s:%d%s'):format(host, cfg.main.port, obs.secret.password == '' and ' без пароля' or ''))
    if not quiet then obs.say('warn', ('Подключаюсь к %s:%d…'):format(host, cfg.main.port)) end
end

-- Соединение оборвалось само.
function client.lost(reason)
    local was = client.state
    client.error = reason
    drop()
    nextTry = os.clock() + 4
    obs.log('Соединение закрыто: ' .. reason)
    if was == 'ready' or not client.quiet or client.wrongPassword then tell('err', 'OBS: ' .. reason) end
end

function client.close()
    if client.state ~= 'off' then drop() end
    client.error = ''
end

function client.reconnect()
    client.close()
    client.attempt = 0
    client.connect()
end

-- Сам пробует дважды подряд, потом тихо раз в 30 секунд: OBS могли открыть позже игры.
local function autoConnect(now)
    if client.state ~= 'off' or not cfg.main.autoconnect or client.wrongPassword or now < nextTry then return end
    client.attempt = client.attempt + 1
    nextTry = now + (client.attempt < 2 and 4 or 30)
    if client.attempt == 3 and G.hello.told.obs == 'on' then -- при входе то же самое сказал общий блок
        obs.say('warn', 'OBS не отвечает. Буду тихо пробовать раз в 30 секунд.')
    end
    client.connect(true)
end

--------------------------------------------------------------------- запросы

local function sendMessage(op, data) frame(1, json.encode { op = op, d = data }) end

-- done(ok, ответ, текст ошибки, код). false, если связи нет.
function client.request(kind, data, done)
    if client.state ~= 'ready' then return false end
    sequence = sequence + 1
    local id = 'gt' .. sequence
    pending[id] = { kind = kind, done = done, at = os.clock() }
    sendMessage(6, { requestType = kind, requestId = id, requestData = data or {} })
    return true
end

local function busy(kind)
    for _, item in pairs(pending) do if item.kind == kind and item.manual then return true end end
end

-- Почему OBS отказал, понятным языком.
local function explain(kind, code, comment)
    comment = comment or ''
    if comment:find('file splitting', 1, true) then
        return 'включи разделение файлов в OBS: Настройки, Вывод, Запись'
    elseif kind == 'CreateRecordChapter' then
        return 'метки глав работают только в формате Hybrid MP4 (OBS 30.2 и новее)'
    elseif kind:find('ReplayBuffer') then
        return code == 501 and 'буфер повтора не запущен' or 'буфер повтора не включён в OBS: Настройки, Вывод, Буфер повтора'
    elseif kind:find('VirtualCam') then
        return 'виртуальная камера недоступна в этом OBS'
    elseif code == 501 then
        return 'запись или стрим не активны'
    elseif code == 600 then
        return 'в OBS нет такого источника или сцены'
    elseif code == 204 then
        return 'этот OBS слишком старый, нужна версия 28 или новее'
    end
    return comment ~= '' and comment or 'OBS отказал, код ' .. tostring(code)
end

-- Действие по кнопке: ошибка всегда видна, повтор того же до ответа не отправляется.
function client.act(kind, data, success)
    if client.state ~= 'ready' then
        obs.say('err', 'Нет связи с OBS. Открой /gomez obs и нажми «Подключиться».')
        return false
    end
    if busy(kind) then return false end
    client.request(kind, data, function(ok, _, comment, code)
        forcePoll = true
        if ok then
            if success then obs.say('ok', success) end
        else
            obs.say('warn', 'OBS: ' .. explain(kind, code, comment))
        end
    end)
    pending['gt' .. sequence].manual = true
    return true
end

------------------------------------------------------------------- состояние

local function setTimer(target, data)
    local ms = tonumber(data.outputDuration)
    if ms then target.seconds, target.at = ms / 1000, os.clock() end
end

local function onRecord(data)
    local record = client.record
    record.active, record.paused = data.outputActive == true, data.outputPaused == true
    record.status = record.paused and 'paused' or record.active and 'on' or 'off'
    setTimer(record, data)
end

local function onStream(data)
    local stream, now = client.stream, os.clock()
    stream.active = data.outputActive == true
    stream.status = data.outputReconnecting and 'reconnect' or stream.active and 'on' or 'off'
    stream.congestion = tonumber(data.outputCongestion) or 0
    stream.skipped, stream.total = tonumber(data.outputSkippedFrames) or 0, tonumber(data.outputTotalFrames) or 0
    local bytes = tonumber(data.outputBytes)
    if bytes and stream.bytes and now - stream.bytesAt > 0.5 and bytes >= stream.bytes then
        local kbps = (bytes - stream.bytes) * 8 / (now - stream.bytesAt) / 1000
        stream.kbps = stream.kbps == 0 and kbps or stream.kbps * 0.7 + kbps * 0.3
    end
    if bytes and (not stream.bytes or now - stream.bytesAt > 0.5) then stream.bytes, stream.bytesAt = bytes, now end
    setTimer(stream, data)
end

local function setReplay(active)
    local replay = client.replay
    if active and not replay.active then replay.since = os.clock() end
    if not active then replay.since = nil end
    replay.active = active
end

function client.time(what)
    local item = client[what]
    if what == 'replay' then return U.clock(item.since and os.clock() - item.since or 0) end
    local seconds = item.seconds
    if item.active and not item.paused and item.at > 0 then seconds = seconds + os.clock() - item.at end
    return ('%02d:%02d:%02d'):format(math.floor(seconds / 3600), math.floor(seconds / 60) % 60, math.floor(seconds) % 60)
end

local function store(target, field, key)
    return function(ok, data) if ok and data[key] ~= nil then target[field] = data[key] end end
end

local function askAudio(input)
    if input.name == '' then return end
    client.request('GetInputMute', { inputName = input.name }, store(input, 'muted', 'inputMuted'))
    client.request('GetInputVolume', { inputName = input.name }, store(input, 'volume', 'inputVolumeMul'))
end

-- Микрофон и звуки ПК: выбранный в меню источник, иначе тот, что назначен в самом OBS.
function client.findAudio()
    client.mic.name, client.desk.name = cfg.audio.mic_name, cfg.audio.desktop_name
    client.request('GetSpecialInputs', nil, function(ok, data)
        local function first(...)
            for _, key in ipairs { ... } do
                if ok and type(data[key]) == 'string' and data[key] ~= '' then return data[key] end
            end
            return ''
        end
        if client.mic.name == '' then client.mic.name = first('mic1', 'mic2', 'mic3', 'mic4') end
        if client.desk.name == '' then client.desk.name = first('desktop1', 'desktop2') end
        askAudio(client.mic)
        askAudio(client.desk)
    end)
end

local function askInputs()
    client.request('GetInputList', nil, function(ok, data)
        if not ok then return end
        client.inputs = {}
        for _, item in ipairs(data.inputs or {}) do
            local kind = tostring(item.inputKind or '')
            if kind:find('wasapi') or kind:find('audio') or kind:find('pulse') or kind:find('coreaudio') then
                client.inputs[#client.inputs + 1] = item.inputName
            end
        end
        table.sort(client.inputs)
    end)
end

local function askScenes()
    client.request('GetSceneList', nil, function(ok, data)
        if not ok then return end
        local scenes = client.scenes
        scenes.current, scenes.preview = data.currentProgramSceneName or '', data.currentPreviewSceneName or ''
        scenes.list = {}
        for _, item in ipairs(data.scenes or {}) do table.insert(scenes.list, 1, item.sceneName) end -- в OBS список снизу вверх
    end)
end

local function onReady()
    client.state, client.error, client.attempt = 'ready', '', 0
    client.wrongPassword = false
    tell('ok', 'OBS подключён')
    client.quiet = false
    if not G.hello.pending then G.hello.told.obs = 'on' end
    client.request('GetVersion', nil, function(ok, data)
        if ok then client.version = { obs = data.obsVersion, socket = data.obsWebSocketVersion } end
    end)
    client.request('GetRecordDirectory', nil, function(ok, data) if ok then client.record.folder = data.recordDirectory end end)
    client.request('GetStudioModeEnabled', nil, function(ok, data) if ok then client.scenes.studio = data.studioModeEnabled == true end end)
    client.findAudio()
    askInputs()
    askScenes()
    forcePoll = true
end

local function poll()
    client.request('GetRecordStatus', nil, function(ok, data) if ok then onRecord(data) end end)
    client.request('GetStreamStatus', nil, function(ok, data) if ok then onStream(data) end end)
    client.request('GetReplayBufferStatus', nil, function(ok, data) if ok then setReplay(data.outputActive == true) end end)
    client.request('GetVirtualCamStatus', nil, function(ok, data) if ok then client.vcam.active = data.outputActive == true end end)
    client.request('GetStats', nil, function(ok, data)
        if not ok then return end
        client.stats = {
            cpu = tonumber(data.cpuUsage) or 0, fps = tonumber(data.activeFps) or 0,
            memory = tonumber(data.memoryUsage) or 0, disk = tonumber(data.availableDiskSpace) or 0, -- в мегабайтах
        }
    end)
end

------------------------------------------------------------------- сообщения

local PREFIX = 'OBS_WEBSOCKET_OUTPUT_'
local function outputState(data) return tostring(data.outputState or ''):gsub(PREFIX, '') end

local EVENTS = {}

function EVENTS.RecordStateChanged(data)
    local record, state = client.record, outputState(data)
    record.active = data.outputActive == true
    if state == 'STARTING' then record.status = 'starting'
    elseif state == 'STARTED' then
        record.status, record.paused, record.seconds, record.at = 'on', false, 0, os.clock()
        obs.say('ok', 'Запись начата')
    elseif state == 'STOPPING' then record.status = 'stopping'
    elseif state == 'STOPPED' then
        record.status, record.paused, record.seconds, record.at = 'off', false, 0, 0
        obs.say('warn', 'Запись остановлена')
    elseif state == 'PAUSED' then
        record.seconds, record.at = record.seconds + (record.at > 0 and os.clock() - record.at or 0), os.clock()
        record.status, record.paused = 'paused', true
        obs.say('warn', 'Запись на паузе')
    elseif state == 'RESUMED' then
        record.status, record.paused, record.at = 'on', false, os.clock()
        obs.say('ok', 'Запись продолжается')
    end
    if type(data.outputPath) == 'string' and data.outputPath ~= '' then
        record.path = data.outputPath
        if state == 'STOPPED' then client.mediaChanged = client.mediaChanged + 1 end
    end
    forcePoll = true
end

function EVENTS.StreamStateChanged(data)
    local stream, state = client.stream, outputState(data)
    stream.active = data.outputActive == true
    if state == 'STARTING' then stream.status = 'starting'
    elseif state == 'STARTED' then
        stream.status, stream.seconds, stream.at = 'on', 0, os.clock()
        obs.say('ok', 'Стрим запущен')
    elseif state == 'STOPPING' then stream.status = 'stopping'
    elseif state == 'STOPPED' then
        stream.status, stream.seconds, stream.at, stream.bytes, stream.kbps = 'off', 0, 0, nil, 0
        obs.say('warn', 'Стрим остановлен')
    elseif state == 'RECONNECTING' then
        stream.status = 'reconnect'
        obs.say('warn', 'Стрим переподключается…')
    elseif state == 'RECONNECTED' then
        stream.status = 'on'
        obs.say('ok', 'Стрим снова в эфире')
    end
    forcePoll = true
end

function EVENTS.ReplayBufferStateChanged(data)
    local state = outputState(data)
    if state == 'STARTING' or state == 'STOPPING' then return end
    setReplay(data.outputActive == true)
    obs.say(client.replay.active and 'ok' or 'warn', client.replay.active and 'Буфер повтора запущен' or 'Буфер повтора остановлен')
end

function EVENTS.ReplayBufferSaved(data)
    if type(data.savedReplayPath) == 'string' then client.replay.path = data.savedReplayPath end
    client.mediaChanged = client.mediaChanged + 1
    if client.onReplay and client.replay.path and client.onReplay(client.replay.path) then return end -- повтор попросило доказательство
    obs.say('ok', 'Повтор сохранён')
end

function EVENTS.VirtualcamStateChanged(data)
    local active = data.outputActive == true
    if active == client.vcam.active then return end
    client.vcam.active = active
    obs.say(active and 'ok' or 'warn', active and 'Виртуальная камера включена' or 'Виртуальная камера выключена')
end

function EVENTS.CurrentProgramSceneChanged(data)
    client.scenes.current = data.sceneName or ''
    obs.say('info', 'Сцена: ' .. client.scenes.current)
end

function EVENTS.CurrentPreviewSceneChanged(data) client.scenes.preview = data.sceneName or '' end
function EVENTS.StudioModeStateChanged(data) client.scenes.studio = data.studioModeEnabled == true end
EVENTS.SceneListChanged, EVENTS.SceneNameChanged = askScenes, askScenes
function EVENTS.CurrentSceneCollectionChanged() askScenes() askInputs() client.findAudio() end
function EVENTS.InputCreated() askInputs() end
EVENTS.InputRemoved, EVENTS.InputNameChanged = EVENTS.InputCreated, EVENTS.InputCreated

function EVENTS.InputVolumeChanged(data)
    for _, input in ipairs { client.mic, client.desk } do
        if input.name == data.inputName then input.volume = tonumber(data.inputVolumeMul) or input.volume end
    end
end

function EVENTS.InputMuteStateChanged(data)
    local muted = data.inputMuted == true
    if data.inputName == client.mic.name then
        client.mic.muted = muted
        obs.say(muted and 'warn' or 'ok', muted and 'Микрофон выключен' or 'Микрофон включён')
    elseif data.inputName == client.desk.name then
        client.desk.muted = muted
        obs.say(muted and 'warn' or 'ok', muted and 'Звуки ПК выключены' or 'Звуки ПК включены')
    end
end

-- Нужны события сцен, звука, записи, общие и режим студии. Остальные только шумят.
local SUBSCRIBE = 1 + 2 + 4 + 8 + 64 + 1024

local function onMessage(text)
    local message = json.decode(text)
    if type(message) ~= 'table' or type(message.d) ~= 'table' then return end
    local op, data = message.op, message.d
    if op == 0 then
        local answer = { rpcVersion = 1, eventSubscriptions = SUBSCRIBE }
        local auth = data.authentication
        if type(auth) == 'table' then
            if obs.secret.password == '' then
                client.wrongPassword = true
                return client.lost('OBS просит пароль. Впиши его: /gomez obs, «Подключение»')
            end
            answer.authentication = crypto.auth(obs.secret.password, auth.salt or '', auth.challenge or '')
        end
        client.state = 'identify'
        sendMessage(1, answer)
    elseif op == 2 then
        onReady()
    elseif op == 5 then
        local handler = EVENTS[data.eventType]
        if handler then handler(type(data.eventData) == 'table' and data.eventData or {}) end
    elseif op == 7 then
        local item = pending[data.requestId]
        if not item then return end
        pending[data.requestId] = nil
        client.ping = math.floor((os.clock() - item.at) * 1000 + 0.5)
        local status = type(data.requestStatus) == 'table' and data.requestStatus or {}
        if item.done then item.done(status.result == true, data.responseData or {}, status.comment, tonumber(status.code)) end
    end
end

local CLOSE = {
    [4006] = 'сервер не понял запрос', [4007] = 'сервер не дождался входа', [4009] = 'неверный пароль',
    [4010] = 'несовместимая версия OBS, нужна 28 или новее', [4011] = 'тебя отключили в самом OBS',
}

local function readFrames()
    while conn do
        local opcode, payload = conn:message()
        if not opcode then return end
        if opcode == 1 then
            onMessage(payload)
        elseif opcode == 8 then
            local code = #payload >= 2 and payload:byte(1) * 256 + payload:byte(2) or 0
            if code == 4009 then client.wrongPassword = true end
            client.lost(CLOSE[code] or (code == 1001 and 'OBS закрыт' or 'соединение закрыто, код ' .. code))
        elseif opcode == 9 then
            frame(10, payload)
        end
    end
end

---------------------------------------------------------------------- работа

local function receive()
    if not conn:flush() then return client.lost('ошибка отправки') end
    local ok, why = conn:read()
    if not ok then client.lost(why == 'closed' and 'OBS закрыт' or 'связь оборвалась') end
end

function client.tick(now)
    autoConnect(now)
    if not conn then return end

    if client.state == 'connect' then
        local reached = conn:reached()
        if reached == false then return client.lost('OBS выключен или другой порт') end
        if reached then
            client.state, deadline = 'http', now + 3
            conn:write(('GET / HTTP/1.1\r\nHost: %s:%d\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n'
                .. 'Sec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==\r\nSec-WebSocket-Version: 13\r\n'
                .. 'Sec-WebSocket-Protocol: obswebsocket.json\r\n\r\n'):format(address() or '127.0.0.1', cfg.main.port))
        elseif now > deadline then
            client.lost('нет ответа: OBS выключен или другой порт')
        end
        return
    end

    receive()
    if not conn then return end

    if client.state == 'http' then
        local head, stop = conn.inbox:match('^(.-\r\n\r\n)()')
        if head then
            if not head:find('^HTTP/1%.1 101') then return client.lost('на этом порту отвечает не OBS') end
            conn.inbox = conn.inbox:sub(stop)
            client.state, deadline = 'hello', now + 3
        elseif now > deadline then
            return client.lost('OBS не ответил вовремя')
        end
    end
    if client.state ~= 'http' then readFrames() end
    if not conn then return end
    if client.state ~= 'ready' then
        if now > deadline then client.lost('OBS не завершил вход') end
        return
    end

    for id, item in pairs(pending) do
        if now - item.at > 5 then
            pending[id] = nil
            if item.manual then obs.log('OBS не ответил на ' .. item.kind) end
        end
    end
    if forcePoll or now >= nextPoll then
        forcePoll = false
        nextPoll = now + (client.record.active and 2 or 5)
        poll()
    end
end

------------------------------------------------------------- команды для блока

local act = client.act

function client.toggleRecord() return act('ToggleRecord') end
function client.startRecord() return act('StartRecord') end
function client.stopRecord() return act('StopRecord') end
function client.togglePause()
    if client.ready() and not client.record.active then return obs.say('warn', 'Запись не идёт') end
    act('ToggleRecordPause')
end
function client.split()
    if client.ready() and not client.record.active then return obs.say('warn', 'Запись не идёт') end
    act('SplitRecordFile', nil, 'Файл записи разделён')
end
function client.chapter(name)
    if client.ready() and not client.record.active then return obs.say('warn', 'Запись не идёт') end
    act('CreateRecordChapter', name and { chapterName = name } or nil, 'Метка главы поставлена')
end
function client.toggleReplay() act('ToggleReplayBuffer') end
function client.saveReplay() act('SaveReplayBuffer') end
function client.toggleStream() act('ToggleStream') end
function client.toggleVcam() act('ToggleVirtualCam') end
function client.toggleStudio() act('SetStudioModeEnabled', { studioModeEnabled = not client.scenes.studio }) end
function client.transition() act('TriggerStudioModeTransition') end

function client.setScene(name)
    if name == '' or name == client.scenes.current then return end
    act('SetCurrentProgramScene', { sceneName = name })
end

function client.toggleMute(which)
    local input = client[which]
    if client.ready() and input.name == '' then
        return obs.say('warn', (which == 'mic' and 'Микрофон' or 'Звук ПК') .. ' не найден. Выбери источник: /gomez obs, «Подключение»')
    end
    act('ToggleInputMute', { inputName = input.name })
end

-- Ползунок шлёт изменения десятками, поэтому не чаще 25 раз в секунду, последнее всегда.
local volumeAt = { mic = 0, desk = 0 }
function client.setVolume(which, value, last)
    local input, now = client[which], os.clock()
    input.volume = U.clamp(value, 0, 1)
    if input.name == '' or not client.ready() then return end
    if not last and now - volumeAt[which] < 0.04 then return end
    volumeAt[which] = now
    client.request('SetInputVolume', { inputName = input.name, inputVolumeMul = input.volume })
end

function client.screenshot()
    if not client.ready() then return act('GetVersion') end
    local folder = G.win.ansiToUtf8(G.store.folder) .. '\\screenshots'
    G.win.makeFolder(folder)
    local file = ('%s\\obs_%s.png'):format(folder, os.date('%Y%m%d_%H%M%S'))
    act('SaveSourceScreenshot', { sourceName = client.scenes.current, imageFormat = 'png', imageFilePath = file },
        'Скриншот сохранён в data\\screenshots')
end

return client
