-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Обновление из меню: новая версия берётся из архива в «Загрузках» или с GitHub, проверяется, прежняя ложится в
-- data\versions, новая ставится на её место, скрипт перезапускается. Без кнопки сам ничего не ставит.
-- Если новая версия не запустится, прежнюю вернёт GomezTools.lua по записке data\update.txt, а если она совсем
-- не поднимется, её запустит core\restart.lua: на время перезапуска он работает отдельным скриптом.
local G = ...
local U, win, zip, ui = G.util, G.win, G.zip, G.ui
local ffi = require 'ffi'

local cfg = G.store.section('update', { watch = true, github = true, restart = true, told = '', day = '', version = '', since = 0, asked = 0, latest = '', weight = 9000000, reopen = 0, beta = false })

-- found: версия новее, чем стоит { version, news, when } и path архива либо github, если её надо скачать.
-- same: в «Загрузках» та же версия. net: как дела с GitHub { state = 'asking' или 'loading', trouble, last, at }.
-- step: какой шаг установки идёт, 1..4, part: сколько его сделано, от 0 до 1. waiting: эта версия уже на месте и ждёт перезапуска. trouble: что не так.
local updater = { cfg = cfg, found = nil, same = nil, trouble = nil, step = nil, versions = {}, net = {} }

local HOME = win.ansiToUtf8(getWorkingDirectory()) -- папка moonloader
local DATA = win.ansiToUtf8(G.store.folder)
local STORE = DATA .. '\\versions'
local FRESH = STORE .. '\\new' -- сюда распаковываем новую версию, прежде чем трогать старую
local NOTE = G.store.folder .. '\\update.txt'
local LOADER = 'GomezTools.lua'
local KEEP = 3
local EVERY = 20 -- сек, как часто смотреть в «Загрузки»
local PACE = 550 -- мс между шагами установки: иначе их не разглядеть

-- Репозиторий проекта. Новая версия там, как только она появилась в ветке main: номер и список нового читаем из
-- NEWS.md, а сам проект берём обычным архивом ветки.
local REPO = 'QwertyOzzi/GomezTools'
updater.site = 'https://github.com/' .. REPO
-- Бета-версии лежат в ветке beta, оттуда их берут те, кто сам включил «Бета-версии». Номера общие: проверенная бета
-- попадает в main под тем же номером.
local NEWS_URL = 'https://raw.githubusercontent.com/' .. REPO .. '/%s/GomezTools/NEWS.md?t=%d' -- ?t=: иначе Windows отдаст прошлый ответ
local ZIP_URL = 'https://codeload.github.com/' .. REPO .. '/zip/refs/heads/%s?t=%d'
local ASK, ASK_OPEN = 6 * 3600, 600 -- сек между вопросами: сам по себе и когда открыта страница
local MOST = 134217728 -- больше столько распакованного не берём. До 1.13 включительно было 32 МБ, см. PROJECT_MAP.md
local TYPES = { lua = true, js = true, md = true, txt = true, ps1 = true, c = true, bin = true }

if cfg.version ~= G.version then
    updater.was = cfg.version ~= '' and cfg.version or nil -- какая версия стояла до этой
    cfg.version, cfg.since = G.version, os.time()
    G.store.save()
end

-------------------------------------------------------------------- номера версий

-- 1.10 новее, чем 1.9: сравниваем по частям
local function newer(a, b)
    local x, y = {}, {}
    for part in a:gmatch('%d+') do x[#x + 1] = tonumber(part) end
    for part in b:gmatch('%d+') do y[#y + 1] = tonumber(part) end
    for i = 1, math.max(#x, #y) do
        if (x[i] or 0) ~= (y[i] or 0) then return (x[i] or 0) > (y[i] or 0) end
    end
    return false
end
updater.newer = newer

local function versionOf(loader) return loader:match("script_version%s*%(?%s*['\"]([%d%.]+)['\"]") end

-- Что нового: строки «- ...» под заголовками «# версия», которые новее since.
local function newsAfter(text, since)
    local list, version = {}, nil
    for _, line in ipairs(U.lines(text or '')) do
        version = line:match('^#%s*([%d%.]+)') or version
        local item = line:match('^%-%s+(.+)$')
        if item and version and newer(version, since) then list[#list + 1] = item end
    end
    return list
end

-- О чём версия одной строкой, для плашки в меню: в NEWS.md это «> ...» сразу под её заголовком.
local function leadOf(text)
    local first = true
    for _, line in ipairs(U.lines(text or '')) do
        if line:find('^#') then
            if not first then return end
            first = false
        end
        local lead = line:match('^>%s*(.-)%s*$')
        if lead and lead ~= '' then return U.cut(lead, 80) end
    end
end

---------------------------------------------------------------------- архив

local function inside(root, name) return root .. '\\' .. name:gsub('/', '\\') end

-- Только что записанный файл первым делом открывает антивирус, и Windows пару мгновений не даёт его трогать.
-- Поэтому после отказа ждём и пробуем снова, всего до трёх секунд.
local function patient(fn, ...)
    for _ = 1, 30 do
        if fn(...) then return true end
        wait(100)
    end
    return fn(...)
end

-- В архиве с GitHub всё лежит в одной папке GomezTools-main, а рядом с проектом описание и лицензия. Ответ: имя
-- этой папки или пусто, если архив обычный.
local function rootOf(list)
    for _, item in ipairs(list) do
        local root = item.name:match('^([%w_%-%.]+/)GomezTools/files%.txt$')
        if root and root ~= 'GomezTools/' then return root end
    end
    return ''
end

-- Подпись автора и ровно те файлы, что в ней перечислены. Сами файлы сверяем в unpackAll, когда распаковали.
local function sealed(pack)
    if not pack.sealItem then return nil, 'на нём нет подписи автора. Качай только с ' .. updater.site:gsub('^https://', '') end
    local text, broken = zip.read(pack.source, pack.sealItem)
    if not text then return nil, broken end
    local seal, why = G.seal.open(text)
    if not seal then return nil, why .. '. Качай только с ' .. updater.site:gsub('^https://', '') end
    if seal.version ~= pack.version then return nil, 'подпись от версии ' .. seal.version end
    for _, item in ipairs(pack.files) do
        if item ~= pack.sealItem and not seal.files[item.name] then return nil, 'автор не подписывал ' .. item.name end
    end
    if #pack.files ~= seal.count + 1 then return nil, 'в нём не хватает файлов' end
    pack.seal = seal
    return true
end

-- Убедиться, что внутри только проект. Ответ { version, files, news, source, seal } или nil и причина.
local function inspect(source)
    local list, why = zip.list(source)
    if not list then return nil, why end
    local pack, total, root = { files = {}, source = source }, 0, rootOf(list)
    for _, item in ipairs(list) do
        local aside = false
        if root ~= '' then
            if item.name:sub(1, #root) ~= root then return nil, 'внутри есть лишнее: ' .. item.name end
            item.name = item.name:sub(#root + 1)
            aside = item.name ~= LOADER and item.name:sub(1, 11) ~= 'GomezTools/' -- описание для GitHub, в игру его не ставим
        end
        if item.name:sub(-1) ~= '/' and not aside then
            local known = item.name == LOADER or item.name:find('^GomezTools/[%w_%-%./]+$') and not item.name:find('^GomezTools/data/')
            if not known or item.name:find('..', 1, true) or not TYPES[item.name:match('%.(%w+)$') or ''] then
                return nil, 'внутри есть лишнее: ' .. item.name
            end
            total = total + item.size
            if #pack.files >= 400 or total > MOST then return nil, 'он слишком большой' end
            pack.files[#pack.files + 1] = item
            if item.name == LOADER then pack.loader = item end
            if item.name == 'GomezTools/NEWS.md' then pack.newsItem = item end
            if item.name == G.seal.file then pack.sealItem = item end
        end
    end
    if not pack.loader then return nil, 'в нём нет GomezTools.lua' end
    local loader, reason = zip.read(source, pack.loader)
    if not loader then return nil, reason end
    pack.version = versionOf(loader)
    if not pack.version then return nil, 'не видно номера версии' end
    local good, trouble = sealed(pack)
    if not good then return nil, trouble end
    local text = pack.newsItem and zip.read(source, pack.newsItem)
    pack.news, pack.lead = newsAfter(text, G.version), leadOf(text)
    return pack
end

-- Открыть архив. Открылся: файл занят, пока не закроешь pack.source.
local function open(path)
    local source = win.reader(path)
    if not source then return nil, 'не открывается' end
    local ok, pack, why = pcall(inspect, source)
    if ok and pack then return pack end
    source.close()
    return nil, tostring(ok and why or pack)
end

-- Проверка без запуска: каждый файл Lua читается без ошибок.
local function compiles(name, text)
    if not name:find('%.lua$') then return true end
    local chunk, why = loadstring((text:gsub('^\239\187\191', '')), '@' .. name)
    return chunk ~= nil, ('в %s ошибка: %s'):format(name, tostring(why))
end

local function rest() wait(0) end

-- Распаковать и сверить все файлы архива. Ответ: список имён или nil и причина. По файлу за кадр, а большой ещё и по частям.
-- folder: куда их положить, без него только проверяем. from: с какой доли шага начали, раньше шло скачивание. В памяти всегда лежит один файл, не больше.
local function unpackAll(pack, folder, from)
    local names = {}
    for i, item in ipairs(pack.files) do
        if folder then updater.part = from + (1 - from) * i / #pack.files end
        local data, size = zip.unpack(pack.source, item, rest)
        if not data then return nil, size end
        if item ~= pack.sealItem and G.seal.hash(data, size) ~= pack.seal.files[item.name] then
            return nil, ('Файл %s не такой, какой подписал автор'):format(item.name)
        end
        if item.name:find('%.lua$') then
            local good, reason = compiles(item.name, ffi.string(data, size))
            if not good then return nil, reason end
        end
        if folder then
            local target = inside(folder, item.name)
            if not (patient(win.makeFolders, target:match('^(.+)\\')) and patient(win.putFile, target, data, nil, size)) then
                return nil, ('Не распаковался %s: %s'):format(item.name, win.why())
            end
        end
        names[#names + 1] = item.name
        data = nil
        if size > 1048576 then collectgarbage() end
        wait(0)
    end
    return names
end

------------------------------------------------------------------- «Загрузки»

local MONTHS = { 'января', 'февраля', 'марта', 'апреля', 'мая', 'июня', 'июля', 'августа', 'сентября', 'октября', 'ноября', 'декабря' }
local function dayOf(time)
    local day, today = os.date('*t', time), os.date('*t')
    if day.year == today.year and day.yday == today.yday then return 'сегодня' end
    return ('%d %s'):format(day.day, MONTHS[day.month])
end

local known = {} -- уже разобранные архивы: путь -> { time, size, version, ... }

-- Прежде чем предлагать архив, распаковываем его целиком и сверяем суммы. whole: всё цело.
local checking
local function verify(entry)
    if entry.whole or checking then return end
    checking = entry
    G.events.thread(nil, function()
        local pack, why = open(entry.path)
        local names, reason
        if pack then
            local ok
            ok, names, reason = pcall(unpackAll, pack)
            if not ok then names, reason = nil, tostring(names) end
            pack.source.close()
        end
        checking = nil
        if names then entry.whole = true else entry.version, entry.why = nil, why or reason end
        updater.look()
    end)
end

function updater.look()
    local folder = win.downloads()
    local best, same, trouble
    for _, place in ipairs { folder, folder .. '\\Telegram Desktop' } do
        local list = win.scan(place, 'GomezTools*.zip')
        local item = list and list()
        while item do
            local path = place .. '\\' .. item.name
            local entry = known[path]
            if not item.folder and (not entry or entry.time ~= item.time or entry.size ~= item.size) then
                local pack, why = open(path)
                entry = { path = path, name = item.name, time = item.time, size = item.size, why = why }
                if pack then
                    entry.version, entry.news, entry.lead, entry.at = pack.version, pack.news, pack.lead, win.unixTime(item.time)
                    pack.source.close()
                end
                known[path] = entry
            end
            if entry and entry.version then
                if newer(entry.version, G.version) then
                    if not best or newer(entry.version, best.version) or entry.version == best.version and entry.time > best.time then best = entry end
                elseif entry.version == G.version and (not same or entry.time > same.time) then same = entry end
            elseif entry and (not trouble or entry.time > trouble.time) then trouble = entry end
            item = list()
        end
    end
    if best then best.when = 'Архив от ' .. dayOf(best.at) if dayOf(best.at) == 'сегодня' then best.when = 'Архив сегодняшний' end end
    local remote = updater.remote
    if remote and not newer(remote.version, G.version) then remote, updater.remote = nil, nil end
    if remote and (not best or newer(remote.version, best.version)) then best = remote end
    updater.found, updater.same = best, same
    if best and best.path then verify(best) end
    updater.trouble = not best and trouble and ('%s: %s'):format(trouble.name, trouble.why) or nil
end

-------------------------------------------------------------------------- GitHub

-- Спросить, какая версия на GitHub. Наружу уходит обычный запрос страницы, о тебе в нём ничего нет.
-- Включены бета-версии: спрашиваем обе ветки и берём ту, где новее. При равных номерах это main.
function updater.ask()
    local net = updater.net
    if net.state or updater.step then return end
    net.state, net.trouble = 'asking', nil
    cfg.asked = os.time()
    G.store.save()
    local branches, best, answered = cfg.beta and { 'main', 'beta' } or { 'main' }, nil, false
    local function finish()
        net.state, net.at = nil, os.time()
        if not best then
            if not answered then cfg.asked = os.time() - ASK + 600 end -- интернет пропал: ещё раз через десять минут
            net.trouble = answered and 'На GitHub пока нет версий' or 'GitHub не ответил, проверь интернет'
            return
        end
        net.last, cfg.latest = best.version, best.version
        G.store.save()
        updater.remote = newer(best.version, G.version) and best or nil
        updater.look()
    end
    local function one(i)
        local branch = branches[i]
        if not branch then return finish() end
        G.web.get(nil, NEWS_URL:format(branch, os.time()), function(body)
            local version = body and body:gsub('^\239\187\191', ''):match('^#%s*(%d+%.[%d%.]*%d)%s*[\r\n]')
            answered = answered or body ~= nil
            if version and (not best or newer(version, best.version)) then
                best = { version = version, news = newsAfter(body, G.version), lead = leadOf(body), github = true, whole = true, branch = branch }
            end
            one(i + 1)
        end, 20)
    end
    one(1)
end

-- Скачать архив ветки. Зовём из потока установки: ждёт, пока докачается. Ответ: где он лежит, удалить его надо самим.
local LOAD = 0.6 -- такую долю первого шага занимает скачивание, дальше распаковка
local function download(branch)
    local net, body, over = updater.net, nil, false
    net.state = 'loading'
    G.web.get(nil, ZIP_URL:format(branch or 'main', os.time()), function(path) body, over = path and win.ansiToUtf8(path), true end, 180, true, nil, function(got, total)
        -- GitHub размер архива не говорит, поэтому меряем по прошлому разу
        updater.part = LOAD * math.min(0.97, got / math.max(total, cfg.weight, 1))
        if got > 1000000 then updater.heavy = got end
    end)
    while not over do wait(50) end
    net.state = nil
    if body and updater.heavy then cfg.weight = updater.heavy end
    return body
end

------------------------------------------------------------------ прошлые версии

-- Какие файлы относятся к проекту. Список приходит вместе с ним, всё остальное в папке твоё.
local function projectFiles(root)
    local text = win.readFile(root .. '\\GomezTools\\files.txt')
    local list = {}
    for _, name in ipairs(U.lines(text or '')) do
        if name == LOADER or name:find('^GomezTools/') and not name:find('^GomezTools/data/') and not name:find('..', 1, true) then list[#list + 1] = name end
    end
    return list
end

-- Всё, что лежит в data\versions: { path, name, info }. У недописанной копии info нет.
local function copies()
    local list, scan = {}, win.scan(STORE)
    local item = scan and scan()
    while item do
        if item.folder and item.name:find('^%d') then
            local info = U.json.decode(win.readFile(('%s\\%s\\info.json'):format(STORE, item.name)) or '')
            list[#list + 1] = { path = STORE .. '\\' .. item.name, name = item.name, info = type(info) == 'table' and info.version and info or nil }
        end
        item = scan()
    end
    return list
end

function updater.refresh()
    local list = {}
    for _, copy in ipairs(copies()) do
        local info = copy.info
        if info and info.version ~= G.version then
            info.path, info.name = copy.path, copy.name
            local from, till = dayOf(info.from or 0), dayOf(info.till or 0)
            info.text = from == till and 'Стояла ' .. till or ('Стояла с %s по %s'):format(from, till)
            if (info.from or 0) == 0 then info.text = 'Стояла до ' .. till end
            list[#list + 1] = info
        end
    end
    table.sort(list, function(a, b) return (a.till or 0) > (b.till or 0) end)
    updater.versions = list
end

-- Копия того, что стоит сейчас. Ответ: папка копии или nil и причина. Прежняя копия этой же версии остаётся,
-- пока новая не готова, поэтому у папки бывает номер: 1.10-2. needed: копия, из которой сейчас возвращаемся, её не трогаем.
local function backup(needed)
    local names = projectFiles(HOME)
    if #names == 0 then return nil, 'В проекте нет списка файлов files.txt' end
    local folder, count = STORE .. '\\' .. G.version, 1
    while win.kind(folder) do count = count + 1 folder = ('%s\\%s-%d'):format(STORE, G.version, count) end
    local function save(name, text)
        local target = inside(folder, name)
        return patient(win.makeFolders, target:match('^(.+)\\')) and patient(win.putFile, target, text)
    end
    local copied, trouble = {}, nil
    for i, name in ipairs(names) do
        updater.part = i / #names
        local source, target = inside(HOME, name), inside(folder, name)
        if win.kind(source) == 'file' then
            if not (patient(win.makeFolders, target:match('^(.+)\\')) and patient(win.copyFile, source, target)) then trouble = ('Не записалась копия %s: %s'):format(name, win.why()) break end
            copied[#copied + 1] = name
            wait(0)
        end
    end
    -- info.json последним: пока его нет, копия не считается
    if not trouble and not (save('files.txt', table.concat(copied, '\n'))
        and save('info.json', U.json.encode({ version = G.version, from = cfg.since, till = os.time() }, true))) then
        trouble = 'Не записалась копия: ' .. win.why()
    end
    if trouble then
        win.removeTree(folder)
        return nil, trouble .. '. Ничего не менял, попробуй ещё раз'
    end
    for _, copy in ipairs(copies()) do -- недописанные и прежние копии этой же версии больше не нужны
        if copy.path ~= folder and (not copy.info or copy.info.version == G.version) then win.removeTree(copy.path) end
    end
    updater.refresh()
    for i = KEEP, #updater.versions do
        if updater.versions[i].path ~= needed then win.removeTree(updater.versions[i].path) end
    end -- вместе с новой копией останется KEEP
    updater.refresh()
    return folder
end

--------------------------------------------------------------------- установка

-- Файл проекта из папки root на своё место. time: какое время изменения оставить, это нужно только загрузчику.
local function put(name, root, time)
    local source, target = inside(root, name), inside(HOME, name)
    if win.same(source, target) then return true end
    if not win.makeFolders(target:match('^(.+)\\')) then return false end
    if not time then return win.placeFile(source, target) end
    local text = win.readFile(source)
    return text ~= nil and win.writeFile(target, text, time)
end

-- Записка для GomezTools.lua. placing: файлы как раз меняются, trying: всё на месте, новая версия на пробе.
-- game: в каком запуске игры это было, restart: собирались ли перезапуститься сразу.
local function leave(state, version, folder)
    return U.fs.write(NOTE, ('state=%s\nversion=%s\nfrom=%s\nback=%s\nproblems=%d\ntries=0\ngame=%d\nrestart=%s\n')
        :format(state, version, G.version, win.utf8ToAnsi(folder), #G.problems, win.processId(), cfg.restart and 'yes' or 'no'))
end

-- Присмотр за перезапуском. Сами мы его уже не увидим, поэтому запускаем рядом отдельный скрипт. Он ждёт, пока
-- исчезнет записка, и сам стирает свой файл.
local helper = win.readFile(HOME .. '\\GomezTools\\core\\restart.lua')
local function watchOver()
    local path = G.store.folder .. '\\restart.lua'
    local ok, why = pcall(function()
        if not helper or not patient(U.fs.write, path, helper) then error('файл не записался', 0) end
        script.load(path)
    end)
    if not ok then U.log('обновление: присмотр не запустился: ' .. tostring(why)) end
end

-- names: файлы новой версии, root: папка, где они лежат. Загрузчик ставим последним: пока его не
-- подменили, при сбое запустится старая версия.
local function place(names, root, version, folder)
    local fresh, old = {}, projectFiles(HOME)
    for _, name in ipairs(names) do fresh[name] = true end
    if not patient(leave, 'placing', version, folder) then return nil, 'Папка data закрыта для записи' end
    for i, name in ipairs(names) do
        updater.part = i / #names
        if name ~= LOADER then
            if not patient(put, name, root) then return nil, ('Не записался %s: %s'):format(name, win.why()) end
            wait(0)
        end
    end
    -- у новой версии этих файлов больше нет, а в копии они есть
    for _, name in ipairs(old) do
        if not fresh[name] then
            win.deleteFile(inside(HOME, name))
            win.dropFolder(inside(HOME, name):match('^(.+)\\')) -- последний файл ушёл: пустую папку убираем
        end
    end
    if not patient(leave, 'trying', version, folder) then return nil, 'Папка data закрыта для записи' end
    if cfg.restart then watchOver() end
    -- Время изменения у него оставляем прежним. За ним следит ML-AutoReboot: заметит новое и выгрузит нас сам,
    -- посреди последнего шага. Так и пропал тулс при обновлении с 1.10 на 1.10.1.
    if not patient(put, LOADER, root, win.modified(inside(HOME, LOADER))) then
        return nil, 'Не записался GomezTools.lua: ' .. win.why()
    end
    return true
end

-- Вернуть всё из копии, пока ничего не перезапустилось. Не вышло: записка placing скажет загрузчику
-- закончить это при следующем запуске игры.
local function undo(version, folder)
    local whole = true
    for _, name in ipairs(projectFiles(folder)) do
        if not patient(put, name, folder, name == LOADER and win.modified(inside(HOME, LOADER)) or nil) then whole = false end
    end
    if whole then os.remove(NOTE) else patient(leave, 'placing', version, folder) end
    return whole
end

-- Последний шаг. Сначала всё останавливаем сами: меню закрыто, запросы в интернет закончились, в чате и в
-- видеопамяти ничего нашего нет. MoonLoader остаётся выгрузить пустой скрипт.
local function restart()
    local quiet = 0
    cfg.reopen = G.menu.open and win.processId() or 0 -- меню было открыто: новая версия его вернёт
    G.store.save()
    G.menu.hide()
    G.web.close()
    for _ = 1, 100 do -- ждём не дольше пяти секунд, и чтобы GomezTools.lua уже давали читать
        quiet = G.menu.seen() == 0 and G.web.active == 0 and win.readFile(inside(HOME, LOADER)) and quiet + 1 or 0
        if quiet >= 6 then break end
        wait(50)
    end
    U.log('обновление: перезапускаюсь')
    G.events.shutdown(false)
    wait(100)
    thisScript():reload()
    wait(2000)
    U.log('обновление: MoonLoader не перезапустил, выгружаюсь сам') -- поднимет нас core\restart.lua
    thisScript():unload()
end

-- version: что ставим. collect(): список имён, папка с файлами и, если версия оказалась другой, её номер. Или nil и причина.
-- needed: копия, которую нельзя удалить, пока ставим.
local function run(version, collect, needed)
    if updater.step or updater.waiting then return end
    updater.step, updater.part, updater.failed, updater.target = 1, 0, nil, version
    G.events.thread(nil, function()
        local ok, why = pcall(function()
            local names, root, actual = collect()
            if not names then error(root, 0) end
            if actual then version, updater.target = actual, actual end
            U.log(('обновление: ставлю %s вместо %s, файлов %d'):format(version, G.version, #names))
            wait(PACE)
            updater.step, updater.part = 2, 0
            local folder, reason = backup(needed)
            if not folder then error(reason, 0) end
            wait(PACE)
            updater.step, updater.part = 3, 0
            local done, trouble = place(names, root, version, folder)
            if not done then
                error(trouble .. (undo(version, folder) and '. Старая версия на месте' or '. Старую верну при следующем запуске игры'), 0)
            end
            U.log('обновление: файлы на месте')
            wait(PACE)
        end)
        win.removeTree(FRESH)
        if not ok then
            if tostring(why):find('not enough memory', 1, true) then why = 'Игре не хватило памяти. Ничего не сломалось: перезайди в игру и попробуй сразу после входа' end
            updater.step, updater.failed = nil, tostring(why)
            U.log('обновление: ' .. tostring(why))
        elseif cfg.restart then
            updater.step, updater.part = 4, 0
            wait(1100) -- бот успеет закрыть глаза
            restart()
        else
            updater.step, updater.waiting = nil, version
        end
    end)
end

-- Сколько сделано всего, от 0 до 1. Дольше всего идёт первый шаг.
local ENDS = { 0.55, 0.75, 0.95, 1 }
function updater.share()
    local step = updater.step
    if not step then return 0 end
    local from = ENDS[step - 1] or 0
    return step == 4 and 1 or from + (ENDS[step] - from) * U.clamp(updater.part or 0, 0, 1)
end

-- Кнопка «Перезапустить сейчас», когда новая версия уже на месте и ждёт.
function updater.restart()
    if updater.step or not updater.waiting then return end
    updater.step, updater.part = 4, 0
    G.events.thread(nil, function()
        watchOver()
        wait(1100)
        restart()
    end)
end

-- Кнопка «Обновить». again: поставить заново ту же версию из «Загрузок», 'github': оттуда.
function updater.install(again)
    local entry = again and updater.same or updater.found
    if again == 'github' then entry = { version = G.version, github = true, branch = 'main' } end
    if not entry then return end
    updater.from = entry.github and 'github' or 'folder'
    run(entry.version, function()
        local path = entry.path
        if entry.github then
            path = download(entry.branch)
            if not path then return nil, 'GitHub не отдал архив. Проверь интернет и попробуй ещё раз' end
        end
        win.removeTree(FRESH)
        local pack, why = open(path)
        local ok, names, reason = true, nil, nil
        if not pack then
            reason = 'Архив не подошёл: ' .. why
        elseif pack.version ~= entry.version and not entry.github then
            reason = 'Архив успели подменить, посмотри на него ещё раз'
        elseif pack.version ~= entry.version and not newer(pack.version, G.version) then
            -- пока читали новости, на GitHub могла выйти версия ещё новее: она и нужна
            reason = ('На GitHub сейчас версия %s, она не новее твоей'):format(pack.version)
        else
            ok, names, reason = pcall(unpackAll, pack, FRESH, entry.github and LOAD or 0)
        end
        if pack then pack.source.close() end
        if entry.github then win.deleteFile(path) end
        if not ok then error(names, 0) end
        if not names then return nil, reason end
        return names, FRESH, pack.version
    end)
end

-- Кнопка «Вернуть».
function updater.back(info)
    updater.from = 'folder'
    run(info.version, function()
        local names, whole = {}, false
        for _, name in ipairs(projectFiles(info.path)) do
            if win.kind(inside(info.path, name)) == 'file' then
                names[#names + 1] = name
                whole = whole or name == LOADER
            end
        end
        if not whole then return nil, 'В копии нет GomezTools.lua' end
        if newer('1.19', info.version) then G.store.unseal() end
        return names, info.path
    end, info.path)
end

---------------------------------------------------------------------- после запуска

-- Записка от прошлого запуска: обновились, вернулись назад или ничего не было. Убираем её через пять секунд:
-- проработала столько, значит, запустилась.
local note = U.fs.read(NOTE)
local started
if win.kind(FRESH) then win.removeTree(FRESH) end -- прошлая установка оборвалась на середине
if note then
    local function field(name) return note:match(name .. '=([^\r\n]+)') end
    local version, state = field 'version' or '?', field 'state'
    if state == 'returned' then
        local why = field 'why' or 'неизвестна'
        started = { text = ('Версия %s не запустилась, вернул %s. Причина: %s'):format(version, G.version, why:match('[^\\/]+%.lua:%d+: .*$') or why), look = 'err' }
    elseif version == G.version then
        local from = field 'from' or '?'
        started = { look = 'ok', text = (newer(G.version, from) and 'Обновился до ' or G.version == from and 'Поставлен заново, версия ' or 'Вернулся к версии ') .. G.version }
        -- собирались перезапуститься прямо в игре, а запустились только вместе с новой: больше так не рискуем
        if field 'restart' == 'yes' and field 'game' ~= tostring(win.processId()) then
            cfg.restart = false
            G.store.save()
            started.text = started.text .. '. Прямо в игре перезапуститься не вышло, поэтому дальше новая версия будет включаться после перезахода'
        else
            started.fresh = true
        end
        U.log('обновление: запустилась ' .. G.version)
    else
        os.remove(NOTE) -- файлы заменили руками
    end
end

-- Как открыть меню прямо сейчас: клавишу могли сменить или убрать.
local function door() return G.hotkeys.get('menu').key ~= 0 and 'Нажми ' .. G.hotkeys.text('menu') or 'Напиши /' .. G.command.NAME end

-- Обновлялись из открытого меню: вернуть его. Человек уже пишет в чат или открыл диалог: не мешаем.
local comeback = note and cfg.reopen ~= 0 and cfg.reopen == win.processId() and os.clock() or nil
if cfg.reopen ~= 0 then cfg.reopen = 0 G.store.save() end
local function back()
    if not comeback or not ui.ready or isPauseMenuActive() then return end
    if os.clock() - comeback < 0.6 then return end
    if os.clock() - comeback < 15 and not (sampIsChatInputActive() or sampIsDialogActive() or G.menu.open) then
        G.menu.show(not G.fresh.wants() and 'general/update' or nil)
    end
    comeback = nil
end

local nextLook, said = 0, nil
-- При входе в игру, но не чаще раза в день, пока не обновится.
local function tell(found)
    local day = os.date('%Y-%m-%d')
    if not found or not found.whole or said == found.version or cfg.told == found.version and cfg.day == day or not G.account.spawned or G.hello.pending then return end
    if not found.github and not cfg.watch then return end
    cfg.told, cfg.day, said = found.version, day, found.version
    G.store.save()
    local text = found.branch == 'beta' and 'Вышла бета GomezTools %s' or found.github and 'Вышла новая версия GomezTools %s' or 'GomezTools %s уже в Загрузках'
    G.toast.show(text:format(found.version) .. ('. %s, там кнопка «Обновить»'):format(door()), nil, 10)
end

-- В прошлый раз уже видели, что вышла новее: не ждём шесть часов, спрашиваем сразу, иначе плашка в меню пропадала бы после перезахода.
local eager = cfg.latest ~= '' and newer(cfg.latest, G.version)

G.events.tick(function(now)
    back()
    if started then
        started.at = started.at or now
        if now - started.at > 5 then
            os.remove(NOTE)
            if started.fresh then
                started.text = started.text .. (G.fresh.wants() and ('. %s, покажу, что нового'):format(door()) or '. Что нового: /gomez новое')
            end
            G.hello.later(started.text, nil, started.look)
            started = nil
        end
    end
    if updater.step or updater.waiting or now < nextLook or isPauseMenuActive() then return end
    nextLook = now + EVERY
    if cfg.github and G.account.spawned and not G.hello.pending and (eager or math.abs(os.time() - cfg.asked) > ASK) then
        eager = false
        updater.ask()
    end
    if cfg.watch then updater.look() end
    tell(updater.found)
end)

-- Страница «Обновление» открыта: на GitHub заглядываем чаще.
function updater.opened()
    if cfg.github and math.abs(os.time() - (updater.net.at or 0)) > ASK_OPEN and math.abs(os.time() - cfg.asked) > 60 then updater.ask() end
end

-- Что нового по версиям, свежая первой: { version, list }. Для страницы «Что нового».
function updater.history()
    if not updater.mine then
        updater.mine = {}
        for _, line in ipairs(U.lines(U.fs.read(G.root .. '\\NEWS.md') or '')) do
            local version, item = line:match('^#%s*([%d%.]+)'), line:match('^%-%s+(.+)$')
            if version then table.insert(updater.mine, { version = version, list = {} })
            elseif item and #updater.mine > 0 then table.insert(updater.mine[#updater.mine].list, item) end
        end
    end
    return updater.mine
end

return updater
