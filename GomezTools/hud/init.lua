-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Блок «HUD». Двигатель Arizona HUD (hud\ArizonaHUD.lua) писался как отдельный скрипт и остался
-- почти без изменений. Здесь для него собрано окружение: вместо moonloader он видит папки проекта,
-- а его события, команды и потоки идут через общее ядро, как у остальных блоков.
local G = ...
local U, E, win = G.util, G.events, G.win
local ffi = require 'ffi'

local cfg = G.store.section('hud', { moved = false, theme = 'ice', flash = true, hosts = {},
    banner = { view = 'full', hide = false, corner = 'full' }, -- вид онлайна на экране; corner: чей угол записан в месте баннера
    smooth = true, size = 100, speedo = 100, -- гладкие рамки, размер HUD и спидометра в процентах
    speedoKind = 'usual', cosmo = { fx = 100, dense = 35, trial = false, proven = '' }, -- какой спидометр: usual, cosmo, winter или sakura, см. cosmo.lua
    winter = { power = 'mid', car = true, trial = false, proven = '', shooting = '', tested = '', skip = {} }, -- car, shooting, tested и skip: съёмка машины
    sakura = { power = 'mid', trial = false, proven = '' }, speedoFx = true, carNotice = true, effects = true }) -- effects: сколько ещё действует эликсир; carNotice: своя плашка о прочности и бензине, иначе старое окно
local hud = { cfg = cfg, title = 'HUD', about = 'Свой HUD, рамки окон, радар и спидометры' }
hud.handling = G.load('hud/handling') -- хендлинг игры: сток каждой модели
hud.carbase = G.load('hud/carbase', hud) -- общая база машин с GitHub
hud.cars = G.load('hud/cars', hud)     -- книжка машин: предел скорости, HP и имя каждой
hud.mode = G.load('hud/mode', hud)     -- какой стиль езды включён
local cosmo = G.load('hud/cosmo', hud) -- спидометры «Космос», «Зима» и «Сакура»
hud.cosmo = cosmo
hud.strip = G.load('hud/strip', hud) -- полоска показателей над HUD: ФПС, видеокарта, память, пинг
hud.elixir = G.load('hud/elixir', hud) -- сколько ещё действует эликсир, из окна /stats
hud.weapons = G.load('hud/weapons', hud) -- картинки оружия: как они сейчас называются в файлах игры

local OLD   = getWorkingDirectory()   -- moonloader: здесь лежал отдельный Arizona HUD
local FILES = G.root .. '\\hud'       -- программа: двигатель, страница cef\*.js, его библиотеки arz\*.lua
local DATA  = G.root .. '\\data\\hud' -- накопленное: cef\daily_money.json, настройки, onlineUA

local LIBS = { 'ArzBridge', 'ArzOnline', 'ArzHudDevTools' }
hud.missing = {} -- каких библиотек нет
local libs = {}   -- имя -> где лежит

-- Работающий двигатель: env его глобальные переменные, commands и events то, на что он подписался,
-- later действия из общего меню. nil, пока блок выключен.
local run

----------------------------------------------------------- переезд со старого места

local MOVED = {
    'daily_money.json', 'daily_money.json.bak', 'daily_money.json.bak.1',
    'widget_config.json', 'widget_config.json.bak', 'widget_config.json.bak.1',
    'hud_style.txt', 'speedo_compact.txt', 'snow_level.txt', 'stamina_hidden.txt',
    'number_format.txt', 'eco_mode.txt', 'lite_mode.txt', 'last_money.txt',
}

local function bring(from, to)
    if not U.fs.exists(from) then return false end
    local ok, copied = U.fs.copy(from, to)
    -- с пустыми данными не запускаемся: рядом со старым счётчиком пошёл бы новый, с нуля
    if not ok then error('не удалось перенести ' .. win.ansiToUtf8(from) .. '. Старый файл цел, проверь доступ к папке GomezTools\\data.', 0) end
    return copied
end

local function bringFolder(from, to, depth)
    local nextEntry = win.scan(win.ansiToUtf8(from))
    if not nextEntry then return false end
    U.fs.folder(to)
    local any = false
    for entry in nextEntry do
        local name = win.utf8ToAnsi(entry.name)
        if not entry.folder then
            any = bring(from .. '\\' .. name, to .. '\\' .. name) or any
        elseif depth > 0 and entry.name ~= '.' and entry.name ~= '..' then
            any = bringFolder(from .. '\\' .. name, to .. '\\' .. name, depth - 1) or any
        end
    end
    return any
end

local function move()
    U.fs.folder(DATA)
    U.fs.folder(DATA .. '\\cef')

    -- До 1.16 библиотеки приходилось класть руками в hud\lib. Теперь они свои, а та папка нужна прошлым версиям:
    -- на неё вернётся тот, кто откатит обновление.
    hud.missing, libs = {}, {}
    for _, name in ipairs(LIBS) do
        for _, place in ipairs { '\\arz\\', '\\lib\\' } do
            local path = FILES .. place .. name .. '.lua'
            if not libs[name] and U.fs.exists(path) then libs[name] = path end
        end
        if not libs[name] then hud.missing[name] = true end
    end

    if cfg.moved then return end
    local any = false
    for _, name in ipairs(MOVED) do any = bring(OLD .. '\\cef\\' .. name, DATA .. '\\cef\\' .. name) or any end
    any = bringFolder(OLD .. '\\onlineUA', DATA .. '\\onlineUA', 2) or any
    cfg.moved = true
    G.store.save()
    if any then G.hello.later('перенёс заработок, настройки и учёт онлайна в GomezTools\\data\\hud. Старые файлы на месте.', 'HUD', 'ok') end
end

-- Шрифт цифр и лого сервера в HUD чужие, поэтому в самом проекте их нет, а лежат они у тебя: data\hud\font.woff и
-- data\hud\logo.png. Раньше они были вшиты в cef\hud.js, оттуда один раз и достаём: из копии прошлой версии или из
-- старого Arizona HUD. Нет их, HUD возьмёт шрифт самой страницы Аризоны или похожий, а лого придёт с сайта сервера.
local THEIRS = {
    { file = DATA .. '\\font.woff', head = 'wOFF', name = '__gtFont', kind = 'data:font/woff;base64,',
        code = "font%-family: 'ArizonaEuropa';%s*src: url%('data:font/woff;base64,([%w%+/=]+)'%)" },
    { file = DATA .. '\\logo.png', head = '\137PNG', name = '__gtLogo', kind = 'data:image/png;base64,',
        code = 'id="hud%-seasonal%-logo"[^>]-src="data:image/png;base64,([%w%+/=]+)"' },
}

local function bringTheirs()
    local need = {}
    for _, item in ipairs(THEIRS) do if not U.fs.exists(item.file) then need[#need + 1] = item end end
    if #need == 0 then return end
    local places = { OLD .. '\\cef\\hud.js' }
    for entry in win.scan(win.ansiToUtf8(G.store.folder) .. '\\versions') or function() end do
        if entry.folder and entry.name:find('^%d') then
            table.insert(places, 1, ('%s\\versions\\%s\\GomezTools\\hud\\cef\\hud.js'):format(G.store.folder, entry.name))
        end
    end
    for _, path in ipairs(places) do
        local text = U.fs.read(path)
        for i = #need, 1, -1 do
            local item = need[i]
            local code = text and text:match(item.code)
            local data = code and U.unbase64(code)
            if data and data:sub(1, 4) == item.head and U.fs.write(item.file, data) then table.remove(need, i) end
        end
        if #need == 0 then return U.log('HUD: шрифт цифр и лого сервера теперь лежат в data\\hud') end
    end
end

local function theirsCode()
    local out = {}
    for _, item in ipairs(THEIRS) do
        local data = U.fs.read(item.file)
        local good = data and data:sub(1, 4) == item.head and #data < 400000
        out[#out + 1] = good and ("window.%s='%s%s';\n"):format(item.name, item.kind, U.base64(data)) or ('window.%s=null;\n'):format(item.name)
    end
    return table.concat(out)
end

------------------------------------------------------------------ вызовы двигателя

-- Внутри событий игры пакеты в CEF слать нельзя, поэтому пока идёт такой вызов, двигатель
-- складывает их в очередь (ArzHudCefQueue), а tick ниже отправляет в ближайшем кадре.
local function inside(r, fn, ...)
    local queue = r.env.ArzHudCefQueue
    queue.depth = queue.depth + 1
    local result = { xpcall(fn, debug.traceback, ...) }
    queue.depth = queue.depth - 1
    if not result[1] then error(result[2], 0) end
    return unpack(result, 2, table.maxn(result))
end

-- Подписка переживает перезапуск двигателя: в ядре она одна, а список обработчиков берётся
-- у того двигателя, который работает сейчас.
local subscribed = {}
local function subscribe(kind, name)
    if subscribed[kind .. name] then return end
    subscribed[kind .. name] = true
    E[kind]('hud', name, function(first, ...)
        local list = run and run[kind][name]
        if not list then return end
        -- двигателю нужен один вид пакетов, остальные сотни в секунду не трогаем
        if (name == 'onReceivePacket' or name == 'onSendPacket') and first ~= 220 and not list.all then return end
        local answer
        for _, fn in ipairs(list) do
            local result = inside(run, fn, first, ...)
            if result ~= nil and answer ~= false then answer = result end
        end
        return answer
    end)
end

-- Слово после /gomez, которое двигатель понимает сам: rehud, hud2, hudwidgets theme ice.
function hud.command(name, arg)
    local fn = run and run.commands[name]
    if fn then
        run.askedAt = os.clock()
        return inside(run, fn, arg)
    end
    local loaded = run and run.commands.hudmenu
    G.chat.say(loaded and 'для этого нужна библиотека из GomezTools\\hud\\arz, её нет. Поставь GomezTools заново.' or 'ещё загружается, попробуй через секунду.', 'HUD', loaded and 'err' or 'info')
end

-- Сделать что-то с двигателем из меню: fn(env) выполнится в ближайшем кадре в обычном потоке.
-- quiet: без сообщений в чат, в меню и так видно, что поменялось.
function hud.call(fn, quiet) if run then run.later[#run.later + 1] = { fn = fn, quiet = quiet } end end

------------------------------------------------------------------ окружение двигателя

-- Объявления Win32: при повторном запуске они уже сделаны, и это не ошибка.
local function declare(text)
    if pcall(ffi.cdef, text) then return end
    text = text:gsub('/%*.-%*/', ' '):gsub('//[^\n]*', ' ')
    local depth, from = 0, 1
    for at, mark in text:gmatch('()([{};])') do
        depth = depth + (mark == '{' and 1 or mark == '}' and -1 or 0)
        if mark == ';' and depth == 0 then
            local ok, reason = pcall(ffi.cdef, text:sub(from, at))
            if not ok and not tostring(reason):find('redefine', 1, true) then error(reason, 0) end
            from = at + 1
        end
    end
end

-- У панели разработчика свои шрифты и цвета, поэтому ей отдельный экземпляр mimgui.
local function ownMimgui(r)
    local chunk = loadfile(OLD .. '\\lib\\mimgui\\init.lua')
    if not chunk then return require 'mimgui' end
    local lib = chunk('mimgui')
    local function safe(fn)
        return fn and function(...)
            if run ~= r or not E.alive('hud') then return false end
            local ok, answer = E.guard('hud', 'панель разработчика', inside, r, fn, ...)
            return ok and answer
        end
    end
    local onFrame, onInitialize = lib.OnFrame, lib.OnInitialize
    lib.OnFrame = function(when, before, draw) return onFrame(safe(when), safe(before), safe(draw)) end
    lib.OnInitialize = function(fn) return onInitialize(safe(fn)) end
    return lib
end

-- Учёт онлайна шлёт странице баннера код window.__arzOnline.update({...}). Вкладке «Онлайн» нужны
-- те же данные, поэтому достаём их из этого кода.
local function isOnline(data)
    return type(data) == 'table' and type(data.settings) == 'table' and type(data.today) == 'table' and type(data.week) == 'table'
end
local function findOnline(code, depth)
    if type(code) ~= 'string' or depth > 5 then return end
    for part in code:gmatch('%b{}') do
        local data = U.json.decode(part)
        if not isOnline(data) then data = findOnline(part:sub(2, -2), depth + 1) end
        if data then return data end
    end
end

-- Как показывать онлайн: вид и «прятать» из настроек, тащат ли баннер сейчас, открыт ли чат и сколько
-- прибавить к числам учёта (core\playtime.lua). Страница получает это и при каждой перемене, и перед
-- каждыми данными учёта: перезагрузилась она или нет, баннер сразу появится в нужном виде.
local function bannerCode(r)
    local fix = hud.online and G.playtime.page(hud.online)
    return ("if (window.__arzOnline && window.__arzOnline.setState) window.__arzOnline.setState({view:'%s',hide:%s,edit:%s,chat:%s,fix:%s});\n")
        :format(cfg.banner.view, tostring(cfg.banner.hide), tostring(r.live.banner == true), tostring(r.live.chat == true),
            fix and U.json.encode(fix) or 'null')
end

-- Свежие данные учёта. age: сколько секунд назад они были верны. Сразу прибавляем то, что учёт потерял.
local function take(data, age)
    hud.online, hud.onlineAt = data, os.clock() - age
    G.playtime.compare(data, age)
    G.playtime.apply(data)
end

-- Русские буквы внутри кода страницы пишем как \u0434: в другой кодировке он их не прочитает.
local function jsText(text)
    return "'" .. text:gsub('[\208\209][\128-\191]', function(c)
        return ('\\u%04x'):format((c:byte(1) - 0xC0) * 64 + c:byte(2) - 0x80)
    end) .. "'"
end

-- Строка под деньгами. Её считает блок «Заработок», см. money\init.lua. daily: { сумма, подпись }, nil: считает двигатель.
local daily
local function dailyCode() return ('window.__gtDaily=%s;\n'):format(jsText(daily and daily[2] or 'total:')) end

-- Гладкие рамки и размеры для страницы, их понимает cef\hud.js. Числа могли поправить в файле руками.
local function lookCode(size, speedo)
    local function percent(value) return math.floor(U.clamp(tonumber(value) or 100, 50, 200)) end
    return ('window.__gtLook={on:%s,size:%d,speedo:%d,oldNotice:%s,push:%d,fx:%s};if(window.setHudLook)window.setHudLook(window.__gtLook);\n')
        :format(tostring(cfg.smooth ~= false), percent(size or cfg.size), percent(speedo or cfg.speedo), tostring(cfg.carNotice == false), hud.strip.push, tostring(cfg.effects ~= false))
end

-- Просьба странице прислать данные учёта, если из его кода их не прочитать. Ответ ловит catchFromPage.
local ECHO = '\nif (window.__arzOnline && window.__arzOnline.echo) window.__arzOnline.echo();'

local function build()
    local text = U.fs.read(FILES .. '\\ArizonaHUD.lua')
    if not text then error('нет файла GomezTools\\hud\\ArizonaHUD.lua', 0) end
    -- внутри двигателя строки в кодировке игры, как было в отдельном скрипте
    local chunk, reason = loadstring(U.cp((text:gsub('^\239\187\191', ''))), '@ArizonaHUD.lua')
    if not chunk then error(reason, 0) end

    local r = { commands = {}, on = {}, samp = {}, later = {}, live = {} }
    local env = setmetatable({}, { __index = _G })
    r.env = env
    env._G = env
    env.HUD_FILES = FILES
    env.ArzHudCefQueue = { depth = 0 } -- настоящую очередь двигатель поставит сам

    function env.getWorkingDirectory() return DATA end
    function env.hudSay(message, plain)
        if r.quiet then return end
        if plain then return G.chat.line(U.utf(message)) end
        -- ответ на команду или меню пишем сразу, а то, что двигатель сказал сам при запуске, после блока при входе
        local asked = os.clock() - (r.askedAt or -10) < 3
        local tell = asked and G.chat.say or G.hello.later
        tell(U.utf(message), 'HUD')
    end

    -- HUD на экране. При входе об этом скажет общий блок, а после /gomez rehud пишем сами.
    function env.hudStarted(reason, lost)
        if G.hello.pending then return end
        if lost then return G.chat.warn('Запустился ' .. hud.without(lost), 'HUD') end
        G.chat.say((reason == 'startup' or reason == 'reconnect') and 'Запущен' or 'Перезапущен', 'HUD', 'ok')
    end

    -- Это страница получает перед hud.js: рисование гладких рамок (cef\vector.js), время эликсиров (cef\effects.js) и размеры.
    -- HUD сразу появляется в нужном виде. Нет файла или он упал, HUD работает со старыми рамками и без времени.
    function env.pageBefore() return (U.fs.read(FILES .. '\\cef\\vector.js') or '') .. '\n' .. (U.fs.read(FILES .. '\\cef\\effects.js') or '') .. '\n' .. hud.elixir.code() .. lookCode() .. dailyCode() .. (hud.cars.code(true) or '') .. hud.weapons.code() .. theirsCode() end
    function env.hudDaily() return daily and daily[1] end
    function env.hudCash() return G.byId.money and G.byId.money.cash() end

    function env.sampRegisterChatCommand(name, fn)
        r.commands[name] = fn
        return true
    end

    -- меню у проекта одно, поэтому двигатель вместо своего открывает вкладку общего
    function env.openCommonMenu(tab) G.menu.toggle(tab) end
    function env.encodeJson(value)
        local text = encodeJson(value)
        if isOnline(value) then r.onlineText = text end
        return text
    end
    function env.catchOnline(code)
        local data = findOnline(code, 1) or r.onlineText and U.json.decode(r.onlineText)
        r.onlineText = nil
        if isOnline(data) then
            take(data, 0)
            r.direct = true
            return bannerCode(r) .. code
        end
        -- данных в коде не видно: пусть страница пришлёт их сразу, пока они свежие
        local now = os.clock()
        if r.direct or now < (r.echoAt or 0) then return bannerCode(r) .. code end
        r.echoAt = now + 5
        return bannerCode(r) .. code .. ECHO
    end

    -- Сторож страницы (cef\alive.js) починил её: в журнал и в отчёт автору, иначе причину зависания не узнать.
    local SAID = { error = 'ошибка на странице игры, перезапустил ей окна: %s', late = 'пока было открыто меню Esc, страница игры пропустила: %s. Повторил',
        toast = 'окно с наградой висело на экране, убрал', dead = 'страница игры зависла ещё до загрузки HUD, отсюда её не починить. Поможет перезаход' }
    local function pageSaid(value)
        local text = type(value) == 'table' and SAID[value.kind]
        if not text then return end
        text = text:format(U.cut(tostring(value.text or ''), 300))
        U.log(text)
        hud.pageLog = hud.pageLog or {}
        table.insert(hud.pageLog, os.date('%H:%M:%S ') .. text)
        if #hud.pageLog > 30 then table.remove(hud.pageLog, 1) end
    end

    -- Ответы страницы: замеры браузера (cef\stats.js), подпись места (cef\place.js), спидометр от видеокарты (cef\cosmo.js)
    -- и данные учёта (echo в cef\online.js). Данные
    -- учёта идут кусками: пакет длиннее 4096 байт двигатель не увидит.
    function env.catchFromPage(data)
        if data.key == 'stats' then
            if type(data.value) == 'table' then hud.stats, hud.statsAt = data.value, os.clock() end
            return
        end
        if data.key == 'cosmo' then return cosmo.caught(data.value) end
        if data.key == 'alive' then return pageSaid(data.value) end
        if data.key == 'place' then
            local list, done = U.json.decode(data.value), hud.onPlace
            hud.onPlace = nil
            if done and type(list) == 'table' and type(list[1]) == 'string' and list[1] ~= '' then done(list[1]) end
            return
        end
        local at, count = tonumber(data.i), tonumber(data.n)
        if type(data.text) ~= 'string' or not at or not count then return end
        if not r.parts or r.parts.id ~= data.id then r.parts = { id = data.id, count = 0 } end
        if not r.parts[at] then r.parts[at], r.parts.count = data.text, r.parts.count + 1 end
        if r.parts.count < count then return end
        local all = U.json.decode(table.concat(r.parts))
        r.parts = nil
        if type(all) == 'table' and isOnline(all.data) then
            take(all.data, tonumber(all.age) or 0)
        end
    end

    -- Пока сервер перезапускается, вместо имени он называет себя «Arizona RP | Server ...», и учёт
    -- онлайна заводил отдельный аккаунт [Server]. В это время отдаём последнее настоящее название.
    function env.sampGetCurrentServerName()
        local name = sampGetCurrentServerName()
        local ip, port = sampGetCurrentServerAddress()
        local address = tostring(ip) .. ':' .. tostring(port)
        if env.isKnownServerName(name) then
            if cfg.hosts[address] ~= U.utf(name) then
                cfg.hosts[address] = U.utf(name)
                G.store.save()
            end
            return name
        end
        return cfg.hosts[address] and U.cp(cfg.hosts[address]) or name
    end

    function env.addEventHandler(name, fn)
        r.on[name] = r.on[name] or {}
        table.insert(r.on[name], fn)
        if name == 'onReceivePacket' or name == 'onSendPacket' then r.on[name].all = true end
        if name ~= 'onScriptTerminate' then subscribe('on', name) end
    end

    -- в меню паузы HUD, как и раньше, стоит: рисовать там нечего
    env.lua_thread = setmetatable({
        create = function(fn, ...)
            local thread = E.thread('hud', fn, ...)
            thread.work_in_pause = false
            return thread
        end,
        create_suspended = function(fn)
            local thread = E.suspended('hud', fn)
            thread.work_in_pause = false
            return thread
        end,
    }, { __index = lua_thread })

    local events = require 'samp.events'
    local sampev = setmetatable({}, {
        __index = function(_, name) return r.samp[name] and r.samp[name][1] or events[name] end,
        __newindex = function(_, name, fn)
            r.samp[name] = { fn }
            subscribe('samp', name)
        end,
    })

    function env.loadfile(path)
        local loaded, why = loadfile(path)
        if not loaded then return nil, why end
        return setfenv(loaded, env)
    end

    local loaded = {
        ffi = setmetatable({ cdef = declare }, { __index = ffi }),
        ['samp.events'] = sampev, ['lib.samp.events'] = sampev,
    }
    function env.require(name)
        if loaded[name] ~= nil then return loaded[name] end
        local short = name:match('[^.\\/]+$')
        for _, lib in ipairs(LIBS) do
            if lib == short and libs[lib] then
                local part, why = env.loadfile(libs[lib])
                if not part then error(why, 0) end
                loaded[name] = part(name) or true
                return loaded[name]
            end
        end
        if name == 'mimgui' then
            loaded[name] = ownMimgui(r)
            return loaded[name]
        end
        return require(name)
    end

    setfenv(chunk, env)()

    -- события, которые MoonLoader сам нашёл бы по имени функции
    for _, name in ipairs { 'onWindowMessage', 'onReceivePacket', 'onSendPacket' } do
        if rawget(env, name) then
            r.on[name] = r.on[name] or {}
            table.insert(r.on[name], 1, env[name])
            subscribe('on', name)
        end
    end
    return r
end

-------------------------------------------------------------------- для других блоков

-- Цвет из меню HUD: им красится весь проект. Пока HUD выключен, помним последний.
function hud.theme()
    if run and run.commands.hudmenu then -- настройки двигателя уже прочитаны
        local id = run.env.getWidgetConfig().theme
        if id ~= cfg.theme then
            cfg.theme = id
            G.store.save()
        end
    end
    return cfg.theme
end

-- Подпись места над радаром, её пишет сервер: «Los Santos, Больница (Этаж 1)». done вызовется, если страница ответит.
function hud.askPlace(done)
    if not run then return end
    hud.onPlace = done
    hud.call(function(env)
        local code = env.HudApi.ready() and U.fs.read(FILES .. '\\cef\\place.js')
        if code then env.HudApi.js(code) end
    end, true)
end

function hud.state()
    local state = run and run.commands.hudmenu and run.env.HudApiState() or nil
    if state then -- это храним мы, а не двигатель
        state.smooth, state.size, state.speedo = cfg.smooth, cfg.size, cfg.speedo
        state.carNotice, state.effects = cfg.carNotice ~= false, cfg.effects ~= false
        state.speedoKind, state.speedoFx, state.cosmoFx, state.cosmoDense = cfg.speedoKind, cfg.speedoFx ~= false, cfg.cosmo.fx, cfg.cosmo.dense
        state.winterPower, state.sakuraPower, state.myCar = cfg.winter.power, cfg.sakura.power, cfg.winter.car
    end
    return state
end

-- Размер HUD, спидометра и гладкие рамки. show: только показать, пока держат ползунок, без записи.
function hud.setLook(field, value)
    cfg[field], hud.shownSpeedo = value, nil
    G.store.save()
    hud.call(function(env) env.HudApi.js(lookCode()) end, true)
end
function hud.sendLook() hud.call(function(env) env.HudApi.js(lookCode()) end, true) end
function hud.showLook(size, speedo)
    hud.shownSpeedo = speedo -- «Космос», «Зиму» и «Сакуру» рисует не страница, им число нужно здесь
    hud.call(function(env) env.HudApi.js(lookCode(size, speedo)) end, true)
end

-- Показать время эликсиров на несколько секунд, чтобы не пить их ради проверки.
function hud.showEffects() hud.call(function(env) env.HudApi.js('if(window.__gtEffects)window.__gtEffects.show();') end, true) end

-- Показать плашку о машине на пару секунд, чтобы не разбивать машину ради проверки.
function hud.showNotice()
    hud.call(function(env) env.HudApi.js('if(window.__gtCarNoticeDemo)window.__gtCarNoticeDemo();') end, true)
end

-- Новое число для строки под деньгами. value nil: пусть двигатель считает сам, как до блока «Заработок».
function hud.setDaily(value, label)
    daily = value and { value, label } or nil
    hud.call(function(env) env.HudApi.daily(dailyCode()) end, true)
end

-- Какие части не запустились: 'radar, widgets.js' -> 'без рамки радара и рамок окон'
local PARTS = { widgets = 'рамок окон', radar = 'рамки радара' }
function hud.without(lost)
    local names = {}
    for name in lost:gmatch('[^,%s]+') do names[#names + 1] = PARTS[(name:gsub('%.js$', ''))] or name end
    return 'без ' .. table.concat(names, ' и ')
end

-- Строка в блоке при входе, см. core\hello.lua.
function hud.status()
    local state = hud.state() or {}
    if state.stage == 'READY' then return { name = 'HUD', text = 'запущен', state = 'on' } end
    if state.stage == 'READY_DEGRADED' and state.lost then return { name = 'HUD', text = 'запущен ' .. hud.without(state.lost), state = 'bad' } end
    if state.state == 'FAILED' then return { name = 'HUD', text = 'не запустился', state = 'bad' } end
    return { name = 'HUD', text = 'ещё загружается', state = 'slow', wait = true }
end

-- Для страницы «Браузер»: подробный ли журнал и как дела у связи со страницей.
-- Вид HUD по F7: 0 обычный, 1 приглушённый, 2 скрытый.
function hud.view() return run and run.commands.hudmenu and run.env.HudApi.view() or 0 end

function hud.details() return run.env.HudApi.debug(), run.env.HudApi.status() end

------------------------------------------------------ то, что идёт, пока открыта вкладка

-- Рамка для подгонки радара, баннер, который можно тащить, замеры браузера. Рисование вкладки
-- каждый кадр продлевает срок через hud.hold, а закрылась вкладка, и всё само выключается.
-- Так же держится и открытый чат.
local held = {}
function hud.hold(name) if not G.ui.sift then held[name] = 10 end end -- кадров. Во время поиска страницу не открывали, см. nav.lua

local function showBanner(env) env.HudApi.js(bannerCode(run)) end
function hud.showBanner()
    if G.menu.open then G.blur.clear() end -- баннер меняют из меню: пусть его будет хорошо видно
    hud.call(showBanner, true)
end

local LIVE = {
    calibrate = function(env, on) env.HudApi.setCalibrating(on) end,
    online = function(env, on) if on then env.HudApi.online { action = 'hello' } end end, -- свежие данные учёта
    banner = showBanner, -- открыта вкладка: баннер на месте и с пунктиром, его можно тащить
    chat = showBanner,   -- открыт чат: спрятанный баннер прилетает
    stats = function() end,
}
local ON_PAGE = { banner = true, chat = true, stats = true } -- живёт на странице: перезагрузили её, включаем заново

function hud.isLive(name) return run ~= nil and run.live[name] == true end

local function keepLive(r, now)
    local ready = r.env.HudApi.ready()
    for name, switch in pairs(LIVE) do
        local left = held[name] or 0
        held[name] = left > 0 and left - 1 or nil
        if ON_PAGE[name] and not ready then
            r.live[name] = nil
        elseif (left > 0) ~= (r.live[name] == true) then
            r.live[name] = left > 0
            switch(r.env, left > 0)
        end
    end
    -- Обычно данные учёта видно в коде, который он шлёт баннеру. Если нет, просим их у баннера.
    if r.live.online and ready and not r.direct and now >= (hud.askAt or 0) then
        hud.askAt = now + 2
        r.env.HudApi.js(ECHO)
    end
    if r.live.stats and now >= (r.statsNext or 0) then
        r.statsNext = now + 1
        local code = 'if (window.__arzStats) window.__arzStats.keep();'
        if now - (hud.statsAt or -10) > 4 and now - (r.statsLoaded or -10) > 5 then
            r.statsLoaded = now
            code = (U.fs.read(FILES .. '\\cef\\stats.js') or '') .. '\n' .. code
        end
        r.env.HudApi.js(code)
    end
end

G.hotkeys.add { id = 'hud_view', block = 'hud', title = 'Вид HUD', hint = 'По кругу: обычный, приглушённый, скрытый',
    default = { key = 118 }, fn = function() hud.call(function(env) env.cycleHudViewMode() end) end }

------------------------------------------------------------------------- блок

-- Вспышка при изменении показателей. Помнит её страница, здесь только то, что выбрали в меню.
function hud.setFlash(on)
    cfg.flash = on
    G.store.save()
    hud.call(function(env) env.HudApi.js(('if (window.setHudFeedback) window.setHudFeedback(%s);'):format(tostring(on))) end)
end

-- Слова после /gomez. Список постоянный, чтобы они были известны и пока двигатель загружается.
local WORDS = { hudfx = function() hud.setFlash(not cfg.flash) end, fps = hud.strip.toggle, ['фпс'] = hud.strip.toggle }
for _, name in ipairs { 'rehud', 'hud1', 'hud2', 'hud3', 'huds', 'huds1', 'huds2', 'hudstamina', 'hudeco', 'hudlite', 'shud',
    'resetmoney', 'hudwidgets', 'huddebug', 'huddump', 'huddev', 'ahdev',
    'hudsnow0', 'hudsnow1', 'hudsnow2', 'hudsnow3', 'hudsnow4', 'hudsnow5', 'hudsnow6', 'hudsnow7', 'hudsnow8', 'hudsnow9', 'hudsnow10' } do
    WORDS[name] = function(arg) return hud.command(name, arg) end
end
-- итог дня и обнуление теперь у блока «Заработок»
for old, name in pairs { huds = 'say', resetmoney = 'sayReset' } do
    local before = WORDS[old]
    WORDS[old] = function(arg)
        local money = G.byId.money
        if money and money.running then return money[name]() end
        return before(arg)
    end
end
setmetatable(WORDS, { __index = function(_, name) -- отладочные, их двигатель добавляет не всегда
    if run and run.commands[name] and name ~= 'hud' then return function(arg) return hud.command(name, arg) end end
end })

function hud.start()
    if #G.legacy.found > 0 then wait(700) end -- старый HUD дописывает свои файлы при выгрузке
    move()
    bringTheirs()
    if hud.missing.ArzBridge then
        G.hello.later('потерялся файл hud\\arz\\ArzBridge.lua, часть настроек не дойдёт до экрана. Поставь GomezTools заново.', 'HUD', 'err')
    end
    cosmo.start()
    run = build()
    run.env.lua_thread.create(run.env.main)
    hud.weapons.start()
end

local farewell -- что осталось отправить на страницу после выключения

local function carBook(now)
    hud.carbase.tick(now)
    hud.cars.tick(now)
end

function hud.tick(now)
    local r = run
    if not r then return end
    r.env.ArzHudCefQueue.flush()
    if #r.later > 0 then
        local list = r.later
        r.later = {}
        for _, item in ipairs(list) do
            r.quiet = item.quiet
            if not item.quiet then r.askedAt = now end
            item.fn(r.env)
            r.quiet = nil
        end
    end
    hud.strip.tick(now)
    if not r.commands.hudmenu then return end
    if cfg.banner.hide and cfg.banner.view ~= 'hud' and sampIsChatInputActive() then hud.hold('chat') end
    keepLive(r, now)
    if not hud.carsBroken then -- без книжки машин HUD обойдётся, поэтому её ошибка его не роняет
        local ok, why = pcall(carBook, now)
        if not ok then
            hud.carsBroken, hud.cars.now = true, nil
            U.log('книжка машин: ' .. tostring(why))
        end
        local scale = ok and r.env.HudApi.ready() and hud.cars.code()
        if scale then r.env.HudApi.js(scale) end
    end
    hud.elixir.tick()
    if hud.elixir.fresh and r.env.HudApi.ready() then
        hud.elixir.fresh = false
        r.env.HudApi.js(hud.elixir.code())
    end
    if hud.weapons.fresh and r.env.HudApi.ready() then
        hud.weapons.fresh = nil
        r.env.HudApi.js(hud.weapons.code())
    end
    cosmo.tick(r, now)
    if hud.online and now >= (r.compareAt or 0) and not isPauseMenuActive() then
        r.compareAt = now + 2
        if G.playtime.compare(hud.online, now - hud.onlineAt) then
            G.playtime.apply(hud.online)
            hud.showBanner()
        end
    end
end

E.tick(function()
    if not farewell then return end
    local queue = farewell
    farewell = nil
    queue.depth = 0
    queue.flush()
end)

-- quit: nil, если блок выключили в меню или он упал; иначе завершается весь скрипт.
function hud.stop(quit)
    local old = run
    run = nil
    cosmo.stop()
    hud.cars.stop()
    hud.strip.stop()
    hud.elixir.stop()
    if not old then return end
    local env, queue = old.env, old.env.ArzHudCefQueue
    local state = old.commands.hudmenu and env.HudApiState()
    -- выключают нас из события рисования, поэтому последние пакеты уйдут в следующем кадре
    if quit == nil then queue.depth = queue.depth + 1 end
    local last = { env.onScriptTerminate }
    for _, fn in ipairs(old.on.onScriptTerminate or {}) do last[#last + 1] = fn end
    for _, fn in ipairs(last) do
        local ok, reason = pcall(fn, thisScript(), quit == true)
        if not ok then U.log('[hud] stop: ' .. tostring(reason)) end
    end
    hud.online, hud.stats, hud.statsAt = nil, nil, nil
    if quit == nil then
        -- вернуть стандартный интерфейс Аризоны
        if state and (state.injected or state.installing) then env.HudApi.remove() end
        farewell = queue
    end
end

-- /gomez online stats: сводка словами, числа те же, что в меню и на баннере. На остальное отвечает сам учёт.
function hud.sayOnline(arg)
    local text = arg == '' and hud.onlineText()
    if not text then return hud.command('onl', U.trim('stats ' .. arg)) end
    G.chat.say(text, 'Онлайн', 'info')
end

-- у этого блока две вкладки
hud.tabs = {
    { id = 'hud', title = 'HUD', pages = G.load('hud/page', hud), words = WORDS,
        usage = 'rehud, hud1, hud2, hud3, huds, fps' },
    { id = 'online', title = 'Онлайн', about = 'Сколько отыграл сегодня и за месяц, баннер на экране', draw = G.load('hud/online', hud), usage = 'stats, uid',
        words = { stats = hud.sayOnline }, anyWord = function(arg) hud.command('onl', arg) end },
}
return hud
