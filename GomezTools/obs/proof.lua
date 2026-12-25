-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Доказательство одной кнопкой: видео из буфера повтора, скриншот, чат и кто рядом лежат в одной папке.
-- Сразу берём видео, чат, ники и место, потом пишем /time, ждём, пока откроются часы, и жмём F8: на
-- скриншоте видно время сервера. Нажатие забирает себе hotkeys, поэтому SA-MP не снимет лишний кадр без /time.
--
-- Список доказательств нигде отдельно не хранится: это сами папки. Подпись, место и ники читаем из
-- «Чат и люди.txt», поэтому папки можно спокойно удалять и переносить руками.
local G, obs = ...
local U, win, account = G.util, G.win, G.account
local cfg, client = obs.cfg.proof, obs.client

local proof = { list = {}, busy = nil, more = 0 }

local F8 = 119
local FOLDER, TEXT, VIDEO, SHOT = 'Доказательства', 'Чат и люди.txt', 'Видео', 'Скриншот'
local SHOWN = 30 -- сколько последних показывать в меню
local MONTHS = { 'января', 'февраля', 'марта', 'апреля', 'мая', 'июня', 'июля', 'августа', 'сентября', 'октября', 'ноября', 'декабря' }

local DOCUMENTS = win.ansiToUtf8(getFolderPath(5)) .. '\\GTA San Andreas User Files'
local SCREENS = { DOCUMENTS .. '\\SAMP\\screens', win.ansiToUtf8(getGameDirectory()) .. '\\SAMP\\screens', win.ansiToUtf8(getGameDirectory()) .. '\\screens' }

-- Где лежат доказательства: в папке видео OBS, а пока она неизвестна, рядом со скриншотами игры.
local home, homeAt = nil, -10
function proof.folder()
    if home and os.clock() - homeAt < 2 then return home end -- меню спрашивает каждый кадр
    local folder = obs.media.obsFolder():gsub('/', '\\'):gsub('\\+$', '')
    if folder ~= '' and folder ~= cfg.base then
        cfg.base = folder
        G.store.save()
    end
    home = (cfg.base ~= '' and win.kind(cfg.base) == 'folder' and cfg.base or DOCUMENTS) .. '\\' .. FOLDER
    homeAt = os.clock()
    return home
end

------------------------------------------------------------------ что было вокруг

local function people()
    local list = {}
    local x, y, z = getCharCoordinates(PLAYER_PED)
    for _, ped in ipairs(getAllChars()) do
        local known, id = false, nil
        if ped ~= PLAYER_PED and doesCharExist(ped) then known, id = sampGetPlayerIdByCharHandle(ped) end
        if known and id ~= account.id then
            local px, py, pz = getCharCoordinates(ped)
            local far = math.sqrt((px - x) ^ 2 + (py - y) ^ 2 + (pz - z) ^ 2)
            if far <= cfg.near then list[#list + 1] = { name = ('%s [%d]'):format(sampGetPlayerNickname(id), id), far = far } end
        end
    end
    table.sort(list, function(a, b) return a.far < b.far end)
    return list
end

-- Название района самой игры. Точнее знает сервер, см. hud.askPlace.
local function zone()
    local ok, name = pcall(function()
        local x, y, z = getCharCoordinates(PLAYER_PED)
        return U.trim(U.utf(getGxtText(getNameOfZone(x, y, z))))
    end)
    return ok and name ~= '' and name or 'Место неизвестно'
end

local function describe(item)
    local text = {}
    local function add(line) text[#text + 1] = line end
    local here, moscow = os.date('%H:%M:%S', item.at), os.date('!%H:%M:%S', item.at + 3 * 3600)
    add(('%s %s%s%s'):format(os.date('%d.%m.%Y', item.at), here, here ~= moscow and (' (по Москве %s)'):format(moscow) or '',
        item.server ~= '' and ', ' .. item.server or ''))
    add(item.place)
    add(('Снял: %s [%d]%s'):format(item.nick, item.id, item.uid and ', UID ' .. item.uid or ''))
    if item.reason then add('Повод: ' .. item.reason) end
    if item.note and item.note ~= '' then add('Подпись: ' .. item.note) end
    if item.video then add('Видео: ' .. item.video) end
    add('')
    add(#item.near > 0 and 'Рядом:' or ('Рядом (до %d м): никого'):format(cfg.near))
    local wide = 0
    for _, one in ipairs(item.near) do wide = math.max(wide, U.len(one.name)) end
    for _, one in ipairs(item.near) do add(('  %s%s %4d м'):format(one.name, (' '):rep(wide - U.len(one.name)), U.round(one.far))) end
    add('')
    add('Чат:')
    for _, line in ipairs(item.chat) do add(('[%s] %s'):format(os.date('%H:%M:%S', line.at), line.text)) end
    return '\239\187\191' .. table.concat(text, '\r\n') .. '\r\n'
end

local function save(item) return win.writeFile(item.path .. '\\' .. TEXT, describe(item)) end

-------------------------------------------------------------------------- видео

-- Попросить OBS сохранить буфер. Файл он допишет сам и пришлёт событие с путём.
local function askVideo(item)
    if not cfg.video then return end
    if not client.ready() then item.noVideo = 'OBS не подключён' return end
    if not client.replay.active then item.noVideo = 'буфер повтора не запущен' return end
    item.waitVideo = true
    client.onReplay = function(path)
        item.saved = path:gsub('/', '\\')
        return true -- про повтор отдельно не говорим
    end
    client.request('SaveReplayBuffer', nil, function(ok)
        if not ok then item.noVideo, item.waitVideo, client.onReplay = 'OBS не сохранил повтор', nil, nil end
    end)
end

-- Перенести видео к остальному. OBS может ещё держать файл, поэтому пробуем несколько раз.
local function takeVideo(item)
    local till = os.clock() + 20
    while item.waitVideo and not item.saved and os.clock() < till do wait(50) end
    client.onReplay = nil
    if not item.saved then
        if item.waitVideo then item.noVideo = 'OBS не ответил' end
        return
    end
    local target = ('%s\\%s.%s'):format(item.path, VIDEO, item.saved:match('%.(%w+)$') or 'mkv')
    till = os.clock() + 15
    while os.clock() < till do
        if win.replaceFile(item.saved, target) then
            item.video = proof.seconds and ('последние %d %s'):format(proof.seconds, U.plural(proof.seconds, 'секунда', 'секунды', 'секунд')) or 'есть'
            client.mediaChanged = client.mediaChanged + 1
            return
        end
        wait(400)
    end
    item.video = 'осталось в ' .. item.saved
end

----------------------------------------------------------------------- скриншот

local function newestShot(since)
    for _, folder in ipairs(SCREENS) do
        local name, size = win.newest(folder, 'sa-mp-*', since)
        if name then return folder .. '\\' .. name, size end
    end
end

local function complete(path) -- PNG дописан до конца
    if not path:lower():find('%.png$') then return true end
    local data = win.readFile(path)
    return data ~= nil and data:sub(-8, -5) == 'IEND'
end

local function pressF8(item)
    if isPauseMenuActive() or not isGameWindowForeground() then return end
    local held = os.clock() + 1 -- твоё собственное нажатие должно закончиться
    while isKeyDown(F8) and os.clock() < held do wait(0) end
    local started = os.time()
    local old = newestShot(started - 10)
    G.hotkeys.mute(F8, 0.5)
    setVirtualKeyDown(F8, true)
    wait(50)
    setVirtualKeyDown(F8, false)
    local till = os.clock() + 8
    local last
    while os.clock() < till do
        wait(250)
        local path, size = newestShot(started - 2)
        if path and path ~= old and size > 0 then
            if last == size then
                local target = ('%s\\%s.%s'):format(item.path, SHOT, (path:match('%.(%w+)$') or 'png'):lower())
                if win.copyFile(path, target) and complete(target) then return true end
            end
            last = size
        end
    end
end

-- Запасной путь, если SA-MP снимок не сделал: кадр из OBS.
local function shotFromObs(item)
    if not client.ready() or client.scenes.current == '' then return end
    local answer
    client.request('SaveSourceScreenshot', { sourceName = client.scenes.current, imageFormat = 'png',
        imageFilePath = item.path .. '\\' .. SHOT .. '.png' }, function(ok) answer = ok end)
    local till = os.clock() + 5
    while answer == nil and os.clock() < till do wait(50) end
    return answer
end

local function takeShot(item)
    if not cfg.shot then return end
    wait(item.dead and 0 or 150) -- меню должно успеть исчезнуть, а нажатие закончиться
    if cfg.time and not item.dead and account.online then
        local sent, till = false, os.clock() + 6
        G.chat.send('/time', { owner = 'proof', ready = function() return os.clock() < till end, sent = function() sent = true end })
        while not sent and os.clock() < till do wait(0) end
        if sent then wait(cfg.pause) end
    end
    if pressF8(item) or shotFromObs(item) then return end
    item.noShot = 'SA-MP не сделал снимок'
end

------------------------------------------------------------------------- кнопка

-- reason: повод, если это не ты нажал, например 'смерть'.
function proof.make(reason)
    if proof.busy then
        if not reason then G.toast.show('Прошлое доказательство ещё сохраняется', 'warn') end
        return
    end
    if not account.nick then return G.toast.show('Доказательство можно сохранить только в игре', 'warn') end
    if not reason then G.menu.hide(true) end -- меню на скриншоте ни к чему

    local item = {
        at = os.time(), nick = account.nick, id = account.id or 0, uid = account.uid, server = account.server or '', reason = reason,
        dead = isCharDead(PLAYER_PED) or getCharHealth(PLAYER_PED) <= 0,
        chat = G.lines.recent(cfg.lines), place = zone(),
    }
    local seen, near = pcall(people)
    item.near = seen and near or {}
    item.name = os.date('%Y-%m-%d %H-%M-%S', item.at) .. ' ' .. item.nick
    item.path = proof.folder() .. '\\' .. item.name
    if not win.makeFolders(item.path) then
        return G.toast.show('Не вышло создать папку доказательства: ' .. item.path, 'err', 6)
    end
    proof.busy = item
    askVideo(item)
    save(item) -- сразу: даже если игра сейчас упадёт, чат и ники уже на диске
    local hud = G.byId.hud
    if hud and G.events.alive('hud') then hud.askPlace(function(place) item.place = place end) end

    G.events.thread('obs', function()
        local ok, why = pcall(function()
            takeShot(item)
            takeVideo(item)
        end)
        local saved = save(item)
        proof.busy = nil
        proof.stale = true
        if not ok then error(why, 0) end
        local missing = {}
        if item.noVideo then missing[#missing + 1] = 'видео: ' .. item.noVideo end
        if item.noShot then missing[#missing + 1] = 'скриншота: ' .. item.noShot end
        local near = #item.near
        local text = not saved and 'Доказательство не записалось, проверь место на диске'
            or #missing > 0 and 'Доказательство сохранено без ' .. table.concat(missing, ', без ')
            or 'Доказательство сохранено, рядом ' .. (near == 0 and 'никого' or ('%d %s'):format(near, U.plural(near, 'игрок', 'игрока', 'игроков')))
        local kind = not saved and 'err' or #missing > 0 and 'warn' or 'ok'
        obs.log(text, kind)
        G.toast.show(text, kind, #missing > 0 and 6 or 4)
    end)
end

------------------------------------------------------------------ список для меню

local queue = {} -- папки, которые ещё не прочитаны

local function dayName(at)
    local day, today = os.date('*t', at), os.date('*t')
    local noon = os.time { year = day.year, month = day.month, day = day.day, hour = 12 }
    local days = math.floor((os.time { year = today.year, month = today.month, day = today.day, hour = 12 } - noon) / 86400 + 0.5)
    if days == 0 then return 'сегодня' elseif days == 1 then return 'вчера' end
    return ('%d %s%s'):format(day.day, MONTHS[day.month], day.year ~= today.year and ' ' .. day.year or '')
end

local function read(item)
    local text = (win.readFile(item.path .. '\\' .. TEXT) or ''):gsub('^\239\187\191', ''):gsub('\r', '')
    local head, rest = text:match('^(.-)\n\n(.*)$')
    head = head or text
    item.place = head:match('^[^\n]*\n([^\n]+)') or 'Без описания'
    item.note = head:match('\nПодпись: ([^\n]*)') or ''
    item.reason = head:match('\nПовод: ([^\n]*)')
    item.nick, item.server = head:match('\nСнял: (%S+) %['), head:match('^[^\n]*, ([^,\n]+)\n')
    local seconds = tonumber(head:match('\nВидео: последние (%d+)'))
    item.length = seconds and ('%d:%02d'):format(math.floor(seconds / 60), seconds % 60)
    local names = {}
    for name in ((rest or ''):match('^Рядом:\n(.-)\n\n') or ''):gmatch('([^%s]+ %[%d+%])') do names[#names + 1] = name end
    item.names = names
    local extra = #names - 3
    item.near = #names == 0 and 'Рядом никого' or 'Рядом: ' .. table.concat(names, ', ', 1, math.min(3, #names)) .. (extra > 0 and ' и ещё ' .. extra or '')
    local files = win.scan(item.path)
    local file = files and files()
    while file do
        if not file.folder and file.size > 0 then
            file.path = item.path .. '\\' .. file.name
            if file.name:find('^' .. SHOT) then item.picture = file
            elseif file.name:find('^' .. VIDEO) then item.movie = file end
        end
        file = files()
    end
    item.picture = item.picture or item.movie
    item.ready = true
end

function proof.refresh()
    local base = proof.folder()
    local names, next_ = {}, win.scan(base)
    local entry = next_ and next_()
    while entry do
        local y, mo, d, h, mi, s = entry.name:match('^(%d%d%d%d)%-(%d%d)%-(%d%d) (%d%d)%-(%d%d)%-(%d%d)')
        if entry.folder and y then names[#names + 1] = { name = entry.name, y = y, mo = mo, d = d, h = h, mi = mi, s = s } end
        entry = next_()
    end
    table.sort(names, function(a, b) return a.name > b.name end)
    local before = {}
    for _, item in ipairs(proof.list) do before[item.path] = item end
    proof.list, queue, proof.more = {}, {}, math.max(0, #names - SHOWN)
    for i = 1, math.min(SHOWN, #names) do
        local one = names[i]
        local path = base .. '\\' .. one.name
        local at = os.time { year = one.y, month = one.mo, day = one.d, hour = one.h, min = one.mi, sec = one.s }
        local item = before[path] and before[path].editAt and before[path] or { path = path } -- подпись ещё не записана: не теряем
        item.at, item.when = at, ('%s, %s:%s:%s'):format(dayName(at), one.h, one.mi, one.s)
        proof.list[i], queue[i] = item, item
    end
    obs.thumbs.retry()
end

-- Подпись из меню: пишем в тот же файл, когда перестали печатать.
function proof.setNote(item, text) item.note, item.editAt = text, os.clock() end

local function writeNote(item)
    item.editAt = nil
    local path = item.path .. '\\' .. TEXT
    local text = win.readFile(path)
    if not text then return end
    local note = U.trim(item.note:gsub('[\r\n]', ' '))
    text = text:gsub('\r?\nПодпись: [^\r\n]*', '', 1)
    if note ~= '' then text = text:gsub('(Снял: [^\r\n]*)', function(line) return line .. '\r\nПодпись: ' .. note end, 1) end
    win.writeFile(path, text)
end

function proof.text(item) return ((win.readFile(item.path .. '\\' .. TEXT) or ''):gsub('^\239\187\191', '')) end

-- Длину буфера OBS хранит в настройках профиля. Без неё просто не напишем, сколько секунд.
local asked
local function askLength()
    client.request('GetProfileParameter', { parameterCategory = 'Output', parameterName = 'Mode' }, function(ok, data)
        local section = ok and data.parameterValue == 'Advanced' and 'AdvOut' or 'SimpleOutput'
        client.request('GetProfileParameter', { parameterCategory = section, parameterName = 'RecRBTime' }, function(good, value)
            proof.seconds = good and tonumber(value.parameterValue or value.defaultParameterValue) or nil
        end)
    end)
end

-- Сколько строк списка видно: пять, а по кнопке все.
function proof.shown() return math.min(#proof.list, proof.all and SHOWN or 5) end

proof.seenAt = -10 -- страница отмечается, пока открыта
local open = false
function proof.tick(now)
    if client.ready() and client.replay.active then
        if asked ~= client.replay.active then asked = client.replay.active askLength() end
    else
        asked = nil
    end
    for _, item in ipairs(proof.list) do
        if item.editAt and now - item.editAt > 0.8 then writeNote(item) end
    end
    if now - proof.seenAt > 0.5 then open, proof.all = false, nil return end
    obs.thumbs.seenAt = now
    if not open or proof.stale then
        open, proof.stale = true, nil
        proof.refresh()
    end
    local item = table.remove(queue, 1) -- по одной папке за кадр
    if item and not item.editAt then read(item) end
    if #queue == 0 then
        local files = {}
        for i = 1, proof.shown() do files[#files + 1] = proof.list[i].picture end
        obs.thumbs.make(files, false)
    end
end

function proof.close()
    for _, item in ipairs(proof.list) do if item.editAt then writeNote(item) end end
    proof.busy, client.onReplay = nil, nil
    G.chat.drop('proof')
end

return proof
