-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Медиатека: список видео из папки OBS. Сами видео только читаются, кадры к ним делает obs\thumbs.lua.
local G, obs = ...
local U, win = G.util, G.win
local cfg, client, thumbs = obs.cfg, obs.client, obs.thumbs

local M = {
    folder = '', list = {}, shown = {}, scanning = false, status = '', error = '',
    page = 1, selected = nil, search = '', seenAt = -10, note = '',
}

local EXTENSIONS = { mp4 = true, mkv = true, mov = true, flv = true, ts = true, m4v = true, avi = true, webm = true }
local PER_FRAME, MAX_FILES, MAX_VIDEOS = 64, 20000, 3000

thumbs.tell = function(text) M.note = text end

-------------------------------------------------------------------- список

local nextFile, closeScan, seen
local dirty, sequence = true, nil

local function folderOf(path) return path and path:match('^(.*)[/\\][^/\\]+$') or '' end

-- Папка, куда пишет OBS: из его настроек или по последнему файлу.
function M.obsFolder()
    local folder = client.record.folder or ''
    if folder == '' then folder = folderOf(client.record.path) end
    if folder == '' then folder = folderOf(client.replay.path) end
    return folder
end

local function stopScan()
    if closeScan then closeScan() end
    nextFile, closeScan, M.scanning = nil, nil, false
end

function M.open(folder)
    stopScan()
    thumbs.release()
    folder = U.trim(folder):gsub('^"(.*)"$', '%1'):gsub('/', '\\')
    if #folder > 3 then folder = folder:gsub('\\+$', '') end
    M.folder, M.list, M.shown, M.selected, M.page = folder, {}, {}, nil, 1
    M.error, M.status, M.started, dirty = '', '', true, true
    thumbs.retry()
    sequence = client.mediaChanged
    if folder == '' then M.error = 'Папка неизвестна. Подключись к OBS или впиши путь.' return end
    if not folder:match('^%a:\\') then M.error = 'Нужна папка на этом компьютере, например D:\\Видео.' return end
    if win.kind(folder) ~= 'folder' then M.error = 'Такой папки нет: ' .. folder return end
    seen = 0
    nextFile, closeScan = win.scan(folder)
    if not nextFile then M.status = 'Папка пуста или недоступна' return end
    M.scanning, M.status = true, 'Читаю папку…'
end

local function scan()
    for _ = 1, PER_FRAME do
        local item = nextFile()
        if not item or seen >= MAX_FILES or #M.list >= MAX_VIDEOS then
            stopScan()
            dirty = true
            M.status = ('%d %s'):format(#M.list, U.plural(#M.list, 'видео', 'видео', 'видео'))
                .. (item and ', показаны не все: файлов слишком много' or '')
            return
        end
        seen = seen + 1
        local extension = item.name:match('%.([^.]+)$')
        if not item.folder and extension and EXTENSIONS[extension:lower()] then
            local y, mo, d, h, mi = win.fileDate(item)
            item.date = y and ('%02d.%02d.%04d %02d:%02d'):format(d, mo, y, h, mi) or ''
            item.lower, item.path = U.lower(item.name), M.path(item)
            item.replay = item.lower:find('replay', 1, true) or item.lower:find('откат', 1, true) or item.lower:find('повтор', 1, true)
            M.list[#M.list + 1] = item
        end
    end
    M.status = 'Читаю папку: ' .. seen
end

local SORT = {
    [0] = function(a, b) return a.time > b.time end, function(a, b) return a.time < b.time end,
    function(a, b) return a.lower < b.lower end, function(a, b) return a.lower > b.lower end,
    function(a, b) return a.size > b.size end, function(a, b) return a.size < b.size end,
}

function M.setSearch(text) M.search, dirty = text, true end
function M.touch() dirty = true end

function M.refresh()
    if not dirty then return end
    dirty = false
    local query, kind = U.lower(U.trim(M.search)), cfg.media.kind
    M.shown = {}
    for _, item in ipairs(M.list) do
        local fits = kind == 0 or (kind == 2) == (item.replay ~= nil and item.replay ~= false)
        if fits and (query == '' or item.lower:find(query, 1, true)) then M.shown[#M.shown + 1] = item end
    end
    table.sort(M.shown, SORT[cfg.media.sort] or SORT[0])
    M.page = 1
    thumbs.release()
    local still = false
    for _, item in ipairs(M.shown) do still = still or item == M.selected end
    if not still then M.selected = nil end
end

function M.pageSize() return cfg.media.view == 1 and 14 or 12 end
function M.pages() return math.max(1, math.ceil(#M.shown / M.pageSize())) end
function M.setPage(page)
    page = U.clamp(page, 1, M.pages())
    if page ~= M.page then M.page = page; thumbs.release() end
end
function M.path(item) return M.folder .. (M.folder:sub(-1) == '\\' and '' or '\\') .. item.name end

-- Кадры для видимой страницы. force: заново попробовать и те, что не вышли.
function M.makeThumbs(force)
    if M.scanning or M.folder == '' then return end
    local files, size = {}, M.pageSize()
    for i = (M.page - 1) * size + 1, math.min(M.page * size, #M.shown) do files[#files + 1] = M.shown[i] end
    thumbs.make(files, force)
end

------------------------------------------------------------------ проигрыватель

-- Чужая программа забирает у игры экран. Сначала закрываем меню и отдаём картинки,
-- и только потом открываем видео: иначе игра может упасть при возврате.
local waiting
function M.play(item)
    if win.kind(item.path) ~= 'file' then M.note = 'Файла уже нет, обнови список' return end
    thumbs.release()
    waiting = { path = item.path, at = os.clock() + 2 }
    G.menu.hide()
    G.toast.show('Открываю видео…')
end

local function checkPlay(now)
    if not waiting or G.menu.open or now < waiting.at or thumbs.pending() then return end
    local path = waiting.path
    waiting = nil
    if not win.open(path) then obs.say('err', 'Windows не смогла открыть видео') end
end

-------------------------------------------------------------------------- работа

function M.tick(now)
    if now - M.seenAt > 0.5 then -- страница отмечается каждый кадр, пока открыта
        if M.scanning then stopScan(); M.started = false end
    else
        if M.scanning then scan() end
        if not M.started then
            M.open(cfg.media.folder ~= '' and cfg.media.folder or M.obsFolder())
        elseif M.folder == '' and cfg.media.folder == '' and M.obsFolder() ~= '' then
            M.open(M.obsFolder())
        elseif sequence ~= client.mediaChanged and not M.scanning then
            M.open(M.folder) -- OBS дописал новый файл
        end
        thumbs.seenAt = now
        if cfg.media.auto and cfg.media.view == 0 then M.makeThumbs(false) end
    end
    checkPlay(now)
end

function M.close()
    stopScan()
    M.started = false
end

return M
