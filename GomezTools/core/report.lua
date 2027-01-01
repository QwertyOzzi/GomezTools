-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Отчёт для автора: версия, что включено, последние ошибки и сколько тулс берёт у игры. По кнопке ложится в буфер
-- обмена и в data\report.txt, отправляешь ты. Тот же текст без замеров берёт core\letters.lua для писем о поломках.
-- Ников, чата, денег, UID, адресов и токенов в нём быть не должно, поэтому весь текст в конце проходит через clean.
local G = ...
local U, win = G.util, G.win
local ffi = require 'ffi'
local report = {} -- busy: до какого времени меряем. text: готовый отчёт, at: когда собран

local LAST = 4 -- сек замера
local FILE = G.store.folder .. '\\report.txt'

pcall(ffi.cdef, [[
    int __stdcall gt_perfNow(long long* value) __asm__("QueryPerformanceCounter");
    int __stdcall gt_perfRate(long long* value) __asm__("QueryPerformanceFrequency");
]])
local kernel = ffi.load('kernel32')
local value = ffi.new('long long[1]')
kernel.gt_perfRate(value)
local rate = tonumber(value[0]) -- у os.clock в игре шаг целая миллисекунда, для таких чисел мало
local function clock() kernel.gt_perfNow(value) return tonumber(value[0]) / rate end
report.clock = clock

------------------------------------------------------------------ чистка

-- Всё, по чему можно узнать человека или войти вместо него. Порядок важен: сначала то, что знаем точно.
function report.clean(text)
    local function hide(word, name)
        word = tostring(word or '')
        if #word < 3 then return end
        text = text:gsub(word:gsub('%W', '%%%0'), name)
    end
    local function secrets(list)
        for _, item in pairs(list) do
            if type(item) == 'table' then secrets(item) elseif type(item) == 'string' and #item > 3 then hide(item, '<скрыто>') end
        end
    end
    secrets(G.store.secrets)
    text = text:gsub('%d%d%d%d%d+:[%w_%-]+', '<токен>'):gsub('vk1%.a%.[%w_%-]+', '<токен>')
    hide(G.account.nick, '<ник>')
    hide(G.account.uid, '<uid>')
    text = text:gsub('%a:[\\/][^\r\n:*?"<>|]-[\\/]moonloader[\\/]', 'moonloader\\') -- дальше только наши папки
    text = text:gsub('%a:[\\/][^\r\n:*?"<>|]*[\\/]', '…\\')                          -- а в чужих бывает имя из Windows
    text = text:gsub('%u%l+_%u%a+', '<ник>'):gsub('%d+%.%d+%.%d+%.%d+:?%d*', function(found)
        return found:find('^%d+%.%d+%.%d+%.%d+$') and tonumber(found:match('^%d+')) == 0 and found or '<адрес>'
    end)
    return (text:gsub('[%w%._%-]+@[%w%-]+%.%a+', '<почта>'))
end

------------------------------------------------------------------- замер

local run -- идущий замер
local function measure()
    local real = G.events.guard
    run = { from = clock(), frames = 0, worst = 0, places = {}, own = 0, ownWorst = 0, guard = real }
    local depth, now = 0, 0
    G.events.guard = function(id, place, fn, ...)
        local at = clock()
        depth = depth + 1
        local result = { real(id, place, fn, ...) }
        depth = depth - 1
        if depth == 0 and run and place ~= 'поток' then -- поток ждёт между своими шагами, это время не наше
            local spent = clock() - at
            local name = id or 'core'
            run.places[name] = (run.places[name] or 0) + spent
            run.frame = (run.frame or 0) + spent
        end
        return unpack(result, 1, table.maxn(result))
    end
end

local function stop()
    G.events.guard = run.guard
    local done = run
    run = nil
    return done
end

G.events.tick(function()
    if not report.busy then return end
    local now = clock()
    if run.last then
        local gap = now - run.last
        run.frames, run.worst = run.frames + 1, math.max(run.worst, gap)
        run.own, run.ownWorst = run.own + (run.frame or 0), math.max(run.ownWorst, run.frame or 0)
    end
    run.last, run.frame = now, 0
    local hud = G.byId.hud
    if hud and hud.running then hud.hold('stats') end -- пусть и браузер померяет себя
    if now - run.from < LAST then return end
    local done = stop()
    report.busy = nil
    report.make(done)
    G.menu.show('general/about')
end)

-- Кнопка в меню. Меню на время замера закрываем: иначе померили бы его, а не игру.
function report.collect()
    if report.busy then return end
    report.busy, report.text = true, nil
    G.menu.hide()
    G.toast.show('Собираю отчёт, четыре секунды', nil, LAST)
    measure()
end

------------------------------------------------------------------- текст

local function about(block)
    if G.events.config[block.id] == false then return 'выключен' end
    if block.broken then return 'остановлен из-за ошибки' end
    local ok, status = pcall(function() return block.status and block.status() end)
    return ok and type(status) == 'table' and type(status.text) == 'string' and status.text or block.running and 'работает' or 'не запущен'
end

local function writer(out)
    return function(name, fn) -- одна поломка не должна оставить без всего отчёта
        local ok, text = pcall(fn)
        if ok and not text then return end
        out[#out + 1] = (name and name .. ': ' or '') .. (ok and tostring(text) or 'не узнал')
    end
end

report.writer = writer

local function game(line)
    line(nil, function() return ('GomezTools %s%s, отчёт от %s'):format(G.version, G.updater.cfg.beta and ', бета-канал' or '', os.date('%d.%m.%Y %H:%M')) end)
    line('Игра', function()
        local chat = G.native.chatModule() and G.native.chatVersion() or 'нет'
        return ('MoonLoader %s, чат Аризоны %s, интерфейс %s'):format(tostring(getMoonloaderVersion()), chat, G.byId.hud and G.byId.hud.weapons and G.byId.hud.weapons.sign or '?')
    end)
    line('Экран', function() local w, h = getScreenResolution() return ('%dx%d, размер меню %d%%'):format(w, h, G.theme.config.menu) end)
end

-- Только про игру, без блоков и ошибок
function report.game()
    local out = {}
    game(writer(out))
    return report.clean(table.concat(out, '\r\n'))
end

-- done: замер, его может и не быть
function report.build(done)
    local out = {}
    local line = writer(out)
    game(line)
    line('Плашки в чате', function() local why = G.plates.why() return why or 'есть' end)
    if done and done.frames > 0 then
        local time = done.last - done.from
        line('Кадры', function() return ('%.0f в секунду, самый долгий %.0f мс'):format(done.frames / time, done.worst * 1000) end)
        line('Тулс берёт', function()
            local list = {}
            for name, spent in pairs(done.places) do list[#list + 1] = { name, spent * 1000 / done.frames } end
            table.sort(list, function(a, b) return a[2] > b[2] end)
            local top = {}
            for i = 1, math.min(3, #list) do top[i] = ('%s %.2f'):format(list[i][1], list[i][2]) end
            return ('%.2f мс за кадр, самое большое %.1f мс (%s), память %.1f МБ'):format(done.own * 1000 / done.frames, done.ownWorst * 1000,
                table.concat(top, ', '), collectgarbage('count') / 1024)
        end)
    end
    local hud = G.byId.hud
    if hud and hud.running then
        line('HUD', function()
            local state, missing = hud.state() or {}, {}
            for name in pairs(hud.missing) do missing[#missing + 1] = name end
            table.sort(missing)
            return ('%s, вид %s, спидометр %s%s%s'):format(tostring(state.stage), tostring(state.style), tostring(hud.cfg.speedoKind),
                state.lost and ', не запустилось: ' .. state.lost or '', #missing > 0 and ', нет библиотек: ' .. table.concat(missing, ', ') or '')
        end)
        line('Браузер игры', function()
            local data = hud.stats and os.clock() - hud.statsAt < 6 and hud.stats
            if not data then return end
            return ('Chromium %s, %dx%d, %d кадров, задержка до %d мс, подвисаний за минуту %d'):format(tostring(data.engine), data.w, data.h, data.fps, data.lagMax, data.long)
        end)
    end
    out[#out + 1] = ''
    for _, block in ipairs(G.blocks) do line(block.title, function() return about(block) end) end
    for _, item in ipairs(G.problems) do out[#out + 1] = ('Не загрузилось %s: %s'):format(item.id, item.text) end
    local errors = G.events.errors
    out[#out + 1] = ''
    out[#out + 1] = #errors == 0 and 'Ошибок с начала игры нет' or 'Последние ошибки:'
    for i = 1, math.min(#errors, 5) do
        out[#out + 1] = ('%s [%s] %s: %s'):format(os.date('%H:%M:%S', errors[i].at), errors[i].id or 'core', errors[i].place, U.cut(errors[i].text, 900))
    end
    if hud and hud.pageLog then
        out[#out + 1] = ''
        out[#out + 1] = 'Страница игры:'
        for _, text in ipairs(hud.pageLog) do out[#out + 1] = text end
    end
    if #G.advert.log > 0 then
        out[#out + 1] = ''
        out[#out + 1] = 'Реклама Аризоны:'
        for _, text in ipairs(G.advert.log) do out[#out + 1] = text end
    end
    return report.clean(table.concat(out, '\r\n'))
end

function report.make(done)
    report.text = report.build(done)
    report.at = os.time()
    U.fs.write(FILE, '\239\187\191' .. report.text)
    report.copy()
end

function report.copy() setClipboardText(U.cp(report.text)) end
function report.open() win.open(win.ansiToUtf8(FILE)) end

return report
