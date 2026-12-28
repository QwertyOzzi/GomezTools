-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Сторож: замечает, что в папке moonloader или рядом с игрой появился чужой файл или изменился твой.
-- Первый запуск только запоминает, что есть. Дальше сравнивает: сначала размер и время, потом содержимое.
-- Читает понемногу каждый кадр, чтобы не просаживать FPS. Сам ничего не удаляет и не выключает.
local G = ...
local U, win, zip = G.util, G.win, G.zip
local ffi = require 'ffi'

local cfg = G.store.section('guard', { auto = true, skip = '' })

-- items: новые и изменившиеся файлы. off: выключенные кнопкой. counts: сколько файлов под присмотром.
local guard = { cfg = cfg, items = {}, off = {}, counts = { lua = 0, asi = 0 }, checkedAt = nil, busy = false }

local SCRIPTS = win.ansiToUtf8(getWorkingDirectory())
local GAME = win.ansiToUtf8(getGameDirectory())
local MEMORY = win.ansiToUtf8(G.store.folder) .. '\\guard.json'
local EVERY = 300         -- сек между проверками
local PIECE = 262144      -- байт за кадр
local OFF = '.off'        -- с таким окончанием файл не запускается

-- Где смотреть: папка, вид, какие окончания, заходить ли внутрь, как назвать в списке.
local PLACES = {
    { path = SCRIPTS, kind = 'lua', types = { lua = true, luac = true }, title = 'moonloader' },
    { path = SCRIPTS .. '\\lib', kind = 'lua', types = { lua = true, luac = true, dll = true }, deep = 4, title = 'moonloader\\lib' },
    { path = GAME, kind = 'asi', types = { asi = true }, title = 'папка игры' },
    { path = GAME .. '\\cleo', kind = 'asi', types = { cs = true, cleo = true, asi = true }, title = 'cleo' },
    { path = GAME .. '\\SAMPFUNCS', kind = 'asi', types = { sf = true }, title = 'SAMPFUNCS' },
    { path = GAME .. '\\scripts', kind = 'asi', types = { asi = true }, title = 'scripts' },
}

local memory = U.json.decode(win.readFile(MEMORY) or '')
if type(memory) ~= 'table' or type(memory.files) ~= 'table' then memory = { files = {}, off = {}, first = true } end
if type(memory.off) ~= 'table' then memory.off = {} end

local dirty
local function remember() dirty = os.clock() end
local function flush()
    dirty = nil
    win.writeFile(MEMORY, U.json.encode({ files = memory.files, off = memory.off }, true))
end

--------------------------------------------------------------- что настораживает

-- Слова, по которым видно, что скрипт умеет. Большие файлы читаем кусками и ищем только их.
local WORDS = {
    fetch = { 'downloadurltofile', 'urldownloadtofile', 'http.request', 'requests.get', 'requests.request' }, -- качает
    net = { 'http://', 'https://' },
    run = { 'loadstring', 'loadfile', 'dofile', 'script.load' },                              -- запускает код
    start = { 'os.execute', 'io.popen', 'shellexecute', 'createprocess', 'winexec' },         -- запускает программы
    messenger = { 'api.telegram.org', 'discord.com/api/webhooks', 'discordapp.com/api/webhooks' },
    input = { 'onsenddialogresponse', 'sampgetcurrentdialogeditboxtext' },                    -- видит пароли в окнах
    fresh = { ':reload()' },
}
local ESCAPES = ('\\%d%d?%d?'):rep(24) -- код, записанный числами

local function look(text, found)
    local low = text:lower()
    for kind, words in pairs(WORDS) do
        for _, word in ipairs(words) do if not found[kind] and low:find(word, 1, true) then found[kind] = true end end
    end
    if low:find('[^%w_%.:]load%s*%(') then found.run = true end
    if text:find(ESCAPES) then found.hidden = true end
    return found
end

local function signs(name, found)
    local list = {}
    local function add(color, sign) list[#list + 1] = { color, sign } end
    local isScript = name:lower():find('%.luac?$')
    if isScript and found.input and found.messenger then add('err', 'видит, что ты вводишь, и пишет в мессенджер')
    elseif isScript and found.input and found.fetch then add('warn', 'видит, что ты вводишь в окна') end
    if isScript and found.fetch and found.run then add('err', 'качает код из интернета')
    elseif isScript and found.fetch and found.fresh then add('warn', 'сам себя обновляет')
    elseif found.fetch then add('warn', 'качает файлы из интернета') end
    if found.messenger and not (isScript and found.input) then add('warn', 'пишет в Телеграм или Дискорд') end
    if isScript and found.start then add('warn', 'запускает программы') end
    if found.compiled then add('warn', 'скомпилирован, код не прочитать') elseif isScript and found.hidden and found.run then add('warn', 'код спрятан') end
    return list
end

------------------------------------------------------------------------ список

local function when(time)
    local at = win.unixTime(time)
    local day, today = os.date('*t', at), os.date('*t')
    if day.year == today.year and day.yday == today.yday then return 'сегодня в ' .. os.date('%H:%M', at) end
    return os.date('%d.%m.%Y в %H:%M', at)
end

local function publish(file, what, found)
    for i, item in ipairs(guard.items) do if item.path == file.path then table.remove(guard.items, i) break end end
    local old = memory.files[file.path]
    local size = old and old.size and old.size ~= file.size and ('было %s, стало %s'):format(U.bytes(old.size), U.bytes(file.size)) or U.bytes(file.size)
    local item = {
        path = file.path, name = file.name, what = what, size = file.size, time = file.time, stamp = file.stamp, hash = file.hash, kind = file.kind,
        info = ('%s, %s, %s'):format(file.title, when(file.time), size), signs = signs(file.name, found),
    }
    table.insert(guard.items, item)
    table.sort(guard.items, function(a, b) return a.time > b.time end)
    return item
end

local function skipped(name)
    for piece in U.lower(cfg.skip):gmatch('[^,;]+') do if U.trim(piece) == U.lower(name) then return true end end
    return false
end

----------------------------------------------------------------------- проверка

-- Обход идёт потоком: список файлов, потом содержимое тех, кого надо сверить.
local function collect(place, folder, depth, list)
    local scan = win.scan(folder)
    local entry = scan and scan()
    while entry do
        local kind = entry.name:match('%.([^.]+)$')
        if entry.folder then
            if place.deep and depth < place.deep and entry.name ~= '.' and entry.name ~= '..' then
                wait(0)
                collect(place, folder .. '\\' .. entry.name, depth + 1, list)
            end
        elseif kind and place.types[kind:lower()] and not (folder == SCRIPTS and entry.name == 'GomezTools.lua') then
            local inner = folder:sub(#place.path + 2)
            list[#list + 1] = { path = folder .. '\\' .. entry.name, name = entry.name, size = entry.size, time = entry.time, stamp = ('%.0f'):format(entry.time), kind = place.kind,
                title = place.title .. (inner ~= '' and '\\' .. inner or '') }
        end
        entry = scan()
    end
end

-- Сумма содержимого и что файл умеет. need: искать ли признаки, для знакомых файлов это лишняя работа.
local function digest(path, need)
    local read = win.pieces(path, PIECE)
    if not read then return end
    local sum, found, first = 0, {}, true
    local buffer, count = read()
    while buffer do
        sum = zip.crc(buffer, count, sum)
        if need then
            local text = ffi.string(buffer, count)
            if first and (text:sub(1, 3) == '\27LJ' or text:sub(1, 4) == '\27Lua') then found.compiled = true end
            look(text, found)
        end
        first = false
        wait(0)
        buffer, count = read()
    end
    return ('%08x'):format(sum % 4294967296), found
end

local function check(deep)
    local list, first = {}, memory.first
    local counts = { lua = 0, asi = 0 }
    for _, place in ipairs(PLACES) do collect(place, place.path, 0, list) wait(0) end
    local present, fresh, changed = {}, {}, {}
    for _, file in ipairs(list) do
        present[file.path] = true
        counts[file.kind] = counts[file.kind] + 1
        local old = memory.files[file.path]
        local same = old and old.size == file.size and old.time == file.stamp
        if not same or deep or not old.hash then
            local found
            file.hash, found = digest(file.path, not same and not first)
            if same and old.hash and file.hash and file.hash ~= old.hash then -- размер и время те же, а внутри другое
                file.hash, found = digest(file.path, true)
            end
            if file.hash then
                if first or skipped(file.name) or old and old.hash == file.hash then
                    memory.files[file.path] = { size = file.size, time = file.stamp, hash = file.hash }
                    if not same then remember() end
                else
                    local shown
                    for _, item in ipairs(guard.items) do shown = shown or item.path == file.path and item.hash == file.hash end
                    if not shown then
                        local item = publish(file, old and 'изменился' or 'новый', found)
                        table.insert(old and changed or fresh, item)
                    end
                end
            end
        end
    end
    -- удалённые файлы забываем молча: появится снова, скажем
    for path in pairs(memory.files) do if not present[path] then memory.files[path] = nil remember() end end
    for i = #guard.items, 1, -1 do if not present[guard.items[i].path] then table.remove(guard.items, i) end end
    if first then memory.first = nil remember() end
    guard.counts, guard.checkedAt = counts, os.time()
    return fresh, changed
end

local function say(fresh, changed)
    local count = #fresh + #changed
    if count == 0 then return end
    local text
    if count == 1 then
        local item = fresh[1] or changed[1]
        text = (fresh[1] and 'Новый файл: ' or 'Изменился файл: ') .. item.name
    else
        local parts = {}
        if #fresh > 0 then parts[1] = 'новых ' .. #fresh end
        if #changed > 0 then parts[#parts + 1] = 'изменилось ' .. #changed end
        text = 'Файлы скриптов: ' .. table.concat(parts, ', ') .. '. Посмотри /gomez, «Настройки тулса», «Сторож папки»'
    end
    G.toast.show(text, 'warn', 7)
end

-- quiet: проверка по кнопке, на странице и так всё видно.
function guard.check(quiet, deep)
    if guard.busy then return end
    guard.busy = true
    G.events.thread(nil, function()
        local ok, fresh, changed = pcall(check, deep)
        guard.busy = false
        if not ok then error(fresh, 0) end
        if not quiet and not G.hello.pending then say(fresh, changed) end
    end)
end

------------------------------------------------------------------------- кнопки

local function forget(item)
    for i, one in ipairs(guard.items) do if one == item then table.remove(guard.items, i) return end end
end

-- «Это моё»: запомнить файл таким, какой он сейчас.
function guard.accept(item)
    memory.files[item.path] = { size = item.size, time = item.stamp, hash = item.hash }
    remember()
    forget(item)
end

-- «Выключить»: остановить скрипт и дописать к имени .off, чтобы он больше не запускался.
function guard.disable(item)
    local ansi = U.lower(win.utf8ToAnsi(item.path))
    for _, scr in ipairs(script.list()) do
        if scr ~= thisScript() and type(scr.path) == 'string' and U.lower(scr.path):gsub('/', '\\') == ansi then pcall(scr.unload, scr) end
    end
    if not win.replaceFile(item.path, item.path .. OFF) then
        G.toast.show('Не вышло выключить ' .. item.name .. ': файл занят. Закрой игру и переименуй его сам', 'err', 7)
        return
    end
    forget(item)
    memory.files[item.path] = nil
    memory.off[item.path] = { name = item.name, at = os.time(), restart = item.kind == 'asi' or nil, file = { size = item.size, time = item.stamp, hash = item.hash } }
    remember()
end

-- «Вернуть»: убрать .off. Скрипт запустится вместе с игрой.
function guard.enable(path)
    local info = memory.off[path]
    if not info then return end
    if win.kind(path .. OFF) == 'file' and not win.replaceFile(path .. OFF, path) then
        return G.toast.show('Не вышло вернуть ' .. info.name, 'err')
    end
    memory.files[path] = info.file -- сам вернул, значит, знаешь его: пока не изменится, молчим
    memory.off[path] = nil
    remember()
    guard.check(true)
end

-- Выключенные, которые ещё лежат рядом: { path, name, at, restart }.
function guard.disabled()
    local list = {}
    for path, info in pairs(memory.off) do list[#list + 1] = { path = path, name = info.name, at = info.at, restart = info.restart } end
    table.sort(list, function(a, b) return (a.at or 0) > (b.at or 0) end)
    return list
end

-------------------------------------------------------------------------- работа

local nextCheck, deepDone = 0, false
G.events.tick(function(now)
    if dirty and now - dirty > 1 then flush() end
    if not cfg.auto or guard.busy or now < nextCheck or isPauseMenuActive() then return end
    if not G.account.spawned and not deepDone then return end -- при загрузке игре и так есть чем заняться
    nextCheck = now + EVERY
    guard.check(false, not deepDone)
    deepDone = true
end)

-- Строка в блоке при входе: только если есть на что посмотреть.
function guard.status()
    if #guard.items == 0 then return end
    local first, count = guard.items[1], #guard.items
    if count == 1 then return { name = first.what == 'новый' and 'Новый файл' or 'Изменился файл', text = first.name, state = 'look' } end
    return { name = 'Сторож', text = ('просит взглянуть на %d %s'):format(count, U.plural(count, 'файл', 'файла', 'файлов')), state = 'look' }
end

function guard.stop() if dirty then flush() end end

return guard
