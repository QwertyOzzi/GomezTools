-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
--[[
    GomezTools: всё для Arizona RP в одном скрипте.
    Этот файл только собирает проект, сам код лежит рядом в папке GomezTools.
    Карта проекта и описание блоков: GomezTools\PROJECT_MAP.md

    Команда одна: /gomez открывает и закрывает меню (или F3), в нём есть всё.
    Быстрые действия пишутся после неё: /gomez obs rec, /gomez afk on, /gomez rehud.

    Файлы проекта сохранены в UTF-8. Не пересохраняй их в Windows-1251.
]]

script_name('GomezTools')
script_author('Zagomez')
script_version('1.20')
script_description('HUD, журнал денег, плашки ников, анти-АФК, OBS, гос. волна, «Тебя зовут» и жалобы на форум в одном скрипте')

-- Папка проекта и порядок загрузки. Общие части идут первыми, блоки после них.
local FOLDER = 'GomezTools'
local CORE   = { 'roots', 'win', 'util', 'seal', 'store', 'theme', 'events', 'net', 'web', 'zip', 'native', 'plates', 'chat', 'lines', 'account', 'playtime',
                 'hotkeys', 'ui', 'logo', 'blur', 'overlay', 'toast', 'snow', 'menu', 'command', 'hello', 'advert', 'updater', 'fresh', 'guard', 'report', 'survey', 'prank', 'letters', 'general', 'legacy', 'window' }
local BLOCKS = { 'hud', 'dialogs', 'money', 'nicks', 'afk', 'tune', 'obs', 'gov', 'call', 'forum' }
if doesFileExist(getWorkingDirectory() .. '\\' .. FOLDER .. '\\test\\init.lua') then BLOCKS[#BLOCKS + 1] = 'test' end -- проверка для автора, в проект не входит

local G = {
    version = '1.20',
    root    = getWorkingDirectory() .. '\\' .. FOLDER,
    blocks  = {},   -- загруженные блоки по порядку
    byId    = {},   -- они же по имени
    problems = {},  -- что не загрузилось: { id, text }
}

------------------------------------------------------------ сразу после обновления

-- Перед перезапуском core\updater.lua оставляет записку data\update.txt: какую версию поставил и откуда
-- вернуть прежнюю. Не запустилась новая: возвращаем прежнюю прямо здесь, остальному проекту верить нельзя.
-- state=placing значит, что установку прервали, пока файлы менялись, trying: файлы на месте, новая версия на пробе.
local NOTE = G.root .. '\\data\\update.txt'
local TRIES = 2 -- столько раз игра может закрыться сразу после запуска новой версии

local function readAll(path)
    local file = io.open(path, 'rb')
    if not file then return end
    local text = file:read('*a')
    file:close()
    return text
end

local function writeAll(path, text)
    local file = io.open(path, 'wb')
    if not file then return false end
    local ok = file:write(text)
    return file:close() and ok and true or false
end

local note = readAll(NOTE)
local function field(name) return note and note:match(name .. '=([^\r\n]+)') end
local state, back = field 'state', field 'back'
local trial = state == 'trying' and { tries = tonumber(field 'tries') or 0, problems = tonumber(field 'problems') or 0 }
if trial then writeAll(NOTE, (note:gsub('tries=%d+', 'tries=' .. trial.tries + 1))) end

-- Время изменения у файла остаётся прежним: по нему ML-AutoReboot решает, что скрипт пора перезагрузить.
local function replace(path, text)
    local win = G.win
    local ok, done = pcall(function()
        local place = win.ansiToUtf8(path)
        return win.putFile(place, text, win.modified(place))
    end)
    if not (ok and done) then writeAll(path, text) end
end

-- Кусочками: в старых версиях есть файлы на 13 МБ, целиком в память игры они не лезут.
local function copyOver(from, to)
    local source = io.open(from, 'rb')
    local target = source and io.open(to, 'wb')
    if target then
        for piece in function() return source:read(65536) end do target:write(piece) end
        target:close()
    end
    if source then source:close() end
end

local function goBack(why)
    local list = back and readAll(back .. '\\files.txt')
    if not list then return false end
    for name in list:gmatch('[^\r\n]+') do
        name = name:gsub('/', '\\')
        local from, to = back .. '\\' .. name, getWorkingDirectory() .. '\\' .. name
        if name == FOLDER .. '.lua' then replace(to, readAll(from) or readAll(to)) else copyOver(from, to) end
    end
    writeAll(NOTE, ('state=returned\nversion=%s\nwhy=%s\n'):format(field 'version' or '?', tostring(why):match('^[^\r\n]*')))
    return true
end

if state == 'placing' then goBack('установку прервали на середине') end

-- Этот файл и папка должны быть от одной версии. Разные они, пока архив распаковывают поверх в запущенной игре:
-- ML-AutoReboot перезагружает нас сразу, как сменился GomezTools.lua, а остальные файлы ещё не легли.
local function folderVersion() return (readAll(G.root .. '\\files.txt') or ''):match('^# ([%d%.]+)') end

------------------------------------------------------------------------- загрузка

-- Каждый файл проекта получает общую таблицу G первым аргументом: local G = ...
function G.load(name, ...)
    local path = G.root .. '\\' .. name:gsub('/', '\\') .. '.lua'
    local chunk, reason = loadfile(path)
    if not chunk then error(reason, 0) end
    return chunk(G, ...)
end

local function trace(text)
    return debug.traceback(tostring(text), 2)
end

local broken -- ошибка в общей части: без неё не работает ничего
if trial and trial.tries >= TRIES then broken = 'не проработала и пяти секунд' end

local function loadAll()
    for _, name in ipairs(broken and {} or CORE) do
        local ok, result = xpcall(function() return G.load('core/' .. name) end, trace)
        if not ok then
            broken = ('core\\%s: %s'):format(name, result)
            print(broken)
            pcall(createDirectory, G.root .. '\\data')
            writeAll(G.root .. '\\data\\broken.txt', ('GomezTools %s, %s'):format(G.version, broken)) -- расскажет core\letters.lua, когда заработает
            break
        end
        G[name] = result
    end
    -- Блок с ошибкой пропускаем, остальные работают.
    for _, id in ipairs(broken and {} or BLOCKS) do
        local ok, block = xpcall(function() return G.load(id .. '/init') end, trace)
        if ok and type(block) == 'table' then
            block.id = id
            G.blocks[#G.blocks + 1] = block
            G.byId[id] = block
        else
            G.problems[#G.problems + 1] = { id = id, text = tostring(block) }
            G.util.log(('блок %s не загрузился: %s'):format(id, tostring(block)))
        end
    end
end

local torn = folderVersion() ~= G.version
if not torn then loadAll() end

function main()
    if not isSampLoaded() or not isSampfuncsLoaded() then
        if trial then writeAll(NOTE, note) end -- одиночная игра: этот запуск не считается
        return
    end
    if torn then
        print('GomezTools.lua ' .. G.version .. ', folder ' .. tostring(folderVersion()) .. ': waiting for the rest of the files')
        for _ = 1, 100 do -- до двадцати секунд
            wait(200)
            if folderVersion() == G.version then
                wait(700)
                thisScript():reload()
                return
            end
        end
        loadAll() -- так и осталось: работаем с тем, что есть
        if G.hello then
            G.hello.later(('GomezTools.lua от версии %s, а папка GomezTools от %s. Распакуй архив целиком ещё раз'):format(G.version, folderVersion() or 'прежней'), nil, 'warn')
        end
    end
    if trial and (broken or #G.problems > trial.problems) and goBack(broken or G.problems[1].text) then
        wait(0)
        thisScript():reload()
        return
    end
    -- старые отдельные скрипты: две копии мешали бы друг другу
    if not broken then G.events.guard(nil, 'старые скрипты', G.legacy.unload) end
    while not isSampAvailable() do wait(100) end

    if broken then
        local text = doesDirectoryExist(G.root) and 'Не запустился, текст ошибки в moonloader.log'
            or 'Не запустился: рядом с GomezTools.lua должна лежать папка GomezTools'
        local ok, encoding = pcall(require, 'encoding') -- своей перекодировки может ещё не быть
        if ok then
            encoding.default = 'CP1251'
            text = encoding.UTF8:decode(text)
        end
        sampAddChatMessage('[GomezTools] {FF6B6B}' .. (ok and text or 'moonloader.log'), -1)
        return
    end
    G.events.run() -- запускает блоки и крутит общий цикл, пока жив скрипт
end
