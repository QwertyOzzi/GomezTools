-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Блок «OBS»: управление OBS Studio из игры. Вырос из cOBS Studio 2.7 того же автора.
--   /gomez obs rec | pause    запись, пауза       /gomez obs replay      сохранить повтор
--   /gomez obs proof          доказательство      /gomez obs shot        скриншот OBS
--   /gomez obs scene Имя      сменить сцену       /gomez obs conn | reconn  подключиться, переподключиться
local G = ...
local U = G.util

local DEFAULTS = {
    main = { host = '127.0.0.1', port = 4455, autoconnect = false },
    audio = { mic_name = '', desktop_name = '' }, -- пусто: берём то, что назначено в OBS
    hud = {
        enabled = true, width = 130, margin = 28, opacity = 1, show_sub = true,
        expanded = true, passive_mode = false, expand_trigger = 0, -- 0 чат и окна, 1 только чат, 2 только окна
        pos_preset = 0, custom_x = 0.5, custom_y = 0.9, -- 0..5 углы и края, 6 своё место
        show_diag = true, diag_fps = true, diag_cpu = true, diag_disk = true, diag_ping = true,
        audio_sliders = true, eco_fps = false,
        buttons_layout = 'rec,pause,mic,desk,replay,settings',
    },
    glow = { mode = 1, intensity = 0.35, radius = 1.6, own = false, color = 'accent' }, -- 0 нет, 1 цветом, 2 радуга
    notify = { mode = 1, duration = 3 }, -- 0 чат, 1 уведомления, 2 и там, и там
    bodycam = { enabled = true, uid = '', custom_x = 0.82, custom_y = 0.05, scale = 1 }, -- uid пусто: свой
    media = { folder = '', sort = 0, kind = 0, view = 0, auto = true },
    auto = {
        save_on_death = true, rec_on_low_hp = false, low_hp_threshold = 25,
        rec_in_vehicle = false, cooldown_death = 20, notify_triggers = true,
    },
    proof = {
        video = true, shot = true, time = true, pause = 1000, -- мс между /time и F8
        lines = 50, near = 50, death = true, base = '',       -- base: папка видео OBS, запоминается сама
    },
}

local HOTKEYS = {
    { id = 'obs_record', title = 'OBS: запись',            key = 117, run = 'toggleRecord' },
    { id = 'obs_mic',    title = 'OBS: микрофон',          key = 116, run = 'toggleMute', arg = 'mic' },
    { id = 'obs_replay', title = 'OBS: буфер повтора',     key = 118, shift = true, run = 'toggleReplay' }, -- F7 без Shift занят HUD
    { id = 'obs_save',   title = 'OBS: сохранить повтор',  key = 119, run = 'saveReplay' },
    { id = 'obs_stream', title = 'OBS: стрим',             key = 120, run = 'toggleStream' },
    { id = 'obs_vcam',   title = 'OBS: виртуальная камера', key = 121, run = 'toggleVcam' },
}

------------------------------------------------------- настройки прежнего cOBS

local function convert(old, defaults)
    local result = {}
    for key, value in pairs(defaults) do
        local text = old and old[key]
        if text ~= nil then
            if type(value) == 'number' then result[key] = tonumber(text)
            elseif type(value) == 'boolean' then result[key] = text == 'true' or text == '1'
            else result[key] = text end
        end
    end
    return result
end

G.legacy.import('obs', 'OBS', function()
    local old = G.legacy.ini('config\\config\\cobs.ini', 'config\\cobs.ini')
    if not old then return end
    local result = {}
    for section, defaults in pairs(DEFAULTS) do result[section] = convert(old[section], defaults) end

    -- свой цвет подсветки переносим, если он был не стандартным синим
    local glow = old.glow or {}
    local r, g, b = tonumber(glow.r), tonumber(glow.g), tonumber(glow.b)
    if r and g and b and (math.abs(r - 0.35) > 0.02 or math.abs(g - 0.65) > 0.02 or math.abs(b - 1) > 0.02) then
        result.glow.own = true
        result.glow.color = ('%02X%02X%02X'):format(U.round(r * 255), U.round(g * 255), U.round(b * 255))
    end
    if result.bodycam.uid == '773528' then result.bodycam.uid = '' end -- был вписан в самом скрипте, теперь свой узнаётся сам

    local main = old.main or {}
    if main.password and main.password ~= '' then
        G.store.secrets.obs = { password = main.password }
        G.store.save('secrets')
    end

    local keys, saved = old.hotkeys or {}, G.store.section('hotkeys')
    for id, name in pairs { obs_record = 'record', obs_mic = 'mic', obs_replay = 'replay', obs_save = 'save',
        obs_stream = 'stream', obs_vcam = 'vcam', menu = 'menu' } do
        local key = tonumber(keys[name .. '_key'])
        if key then
            local function held(mod) return keys[name .. '_' .. mod] == 'true' end
            saved[id] = { key = key, ctrl = held 'ctrl', alt = held 'alt', shift = held 'shift' }
            -- F7 уже переключает вид HUD, поэтому прежний F7 становится Shift + F7
            if id == 'obs_replay' and key == 118 and not (saved[id].ctrl or saved[id].alt) then saved[id].shift = true end
        end
    end
    return result
end)

local cfg = G.store.section('obs', DEFAULTS)
cfg.main.port = U.clamp(cfg.main.port, 1, 65535)

local secrets = G.store.secrets
secrets.obs = type(secrets.obs) == 'table' and secrets.obs or { password = '' }
secrets.obs.password = tostring(secrets.obs.password or '')

local obs = { cfg = cfg, secret = secrets.obs, journal = {} }

------------------------------------------------------------------ уведомления

function obs.log(text, kind)
    table.insert(obs.journal, { time = os.date('%H:%M:%S'), text = text, kind = kind })
    if #obs.journal > 80 then table.remove(obs.journal, 1) end
end

-- kind: ok, warn, err, info
function obs.say(kind, text)
    obs.log(text, kind)
    obs.last = { text = text, kind = kind, time = os.date('%H:%M:%S') }
    if cfg.notify.mode ~= 1 then G.chat.say(text, 'OBS', kind) end
    if cfg.notify.mode ~= 0 then G.toast.show(text, kind ~= 'info' and kind or nil, cfg.notify.duration) end
end

local client = G.load('obs/client', obs)
obs.client = client
obs.thumbs = G.load('obs/thumbs', obs)
obs.media = G.load('obs/media', obs)
obs.proof = G.load('obs/proof', obs)
obs.auto = G.load('obs/auto', obs)
obs.island = G.load('obs/island', obs)
local page = G.load('obs/page', obs)

------------------------------------------------ слова после /gomez obs и клавиши

local WORDS = {
    rec = function() client.toggleRecord() end, pause = function() client.togglePause() end,
    replay = function() client.saveReplay() end, proof = function() obs.proof.make() end, shot = function() client.screenshot() end,
    conn = function() client.attempt = 0 client.connect() end, reconn = function() client.reconnect() end,
    scene = function(name) if name ~= '' then client.setScene(name) else G.menu.show('obs/control') end end,
}
WORDS.screen, WORDS.connect, WORDS.reconnect = WORDS.shot, WORDS.conn, WORDS.reconn

for _, item in ipairs(HOTKEYS) do
    G.hotkeys.add {
        id = item.id, title = item.title, block = 'obs', default = { key = item.key, shift = item.shift },
        fn = function() client[item.run](item.arg) end,
    }
end

G.hotkeys.add {
    id = 'obs_proof', title = 'OBS: доказательство', block = 'obs', default = { key = 119, shift = true }, consume = true,
    fn = function() obs.proof.make() end,
}

-- Строка в блоке при входе. Если подключаться самому не просили и связи нет, сказать нечего.
local function status()
    if client.ready() then return { name = 'OBS', text = 'подключён', state = 'on' } end
    if not cfg.main.autoconnect then return end
    if client.wrongPassword then return { name = 'OBS', text = obs.secret.password == '' and 'просит пароль' or 'не принял пароль', state = 'bad' } end
    if client.error ~= '' or client.attempt >= 2 then return { name = 'OBS', text = 'не отвечает', state = 'bad' } end
    return { name = 'OBS', text = 'ещё подключается', state = 'slow', wait = true }
end

return {
    title    = 'OBS',
    about    = 'Запись, повтор, стрим, доказательства, боди-камера и медиатека',
    pages    = page.pages,
    words    = WORDS,
    usage    = 'rec, pause, replay, proof, shot, scene Имя, conn, reconn',
    status   = status,
    light    = function() return client.ready() and 'on' or client.error ~= '' and 'bad' or 'off', client.ready() and 'подключён' or 'не подключён' end,
    toastPlace = obs.island.toastPlace,
    proof    = obs.proof,  -- доказательства и их картинки нужны и блоку «Жалобы»
    thumbs   = obs.thumbs,

    start = function()
        math.randomseed(os.time())
        if cfg.bodycam.uid == '' then G.account.needUid() end
        if cfg.main.autoconnect then client.connect(true) end
    end,

    tick = function(now)
        client.tick(now)
        obs.auto.tick(now)
        obs.media.tick(now)
        obs.proof.tick(now)
        obs.thumbs.tick(now)
    end,

    stop = function()
        obs.media.close()
        obs.proof.close()
        obs.thumbs.close()
        client.close()
    end,
}
