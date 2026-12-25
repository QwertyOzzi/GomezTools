-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Кадры к видео и картинкам для медиатеки и доказательств. Их делает Windows в отдельном скрытом процессе
-- (thumbs.ps1), внутри игры чужие файлы не открываются. Готовые лежат в data\thumbs.
local G, obs = ...
local U, win = G.util, G.win
local crypto = G.load('obs/crypto')
local ffi = require 'ffi'
local raw = require 'mimgui'

local thumbs = { seenAt = -10 }  -- страница с кадрами отмечается здесь, пока открыта
function thumbs.tell() end       -- сюда говорим, как идут дела; медиатека подставляет своё

local FOLDER = G.store.folder .. '\\thumbs' -- путь в системной кодировке, как любит игра
local FOLDER8 = win.ansiToUtf8(FOLDER)

-- ImGui хранит ссылку на картинку до конца кадра. Освободить её сразу значит уронить игру,
-- поэтому старые картинки полторы секунды ждут в очереди и освобождаются вне рисования.
local loaded, retired, lastLoad = {}, {}, 0
local failed = {}

function thumbs.release()
    for _, texture in pairs(loaded) do retired[#retired + 1] = { texture = texture, at = os.clock() + 1.5 } end
    loaded = {}
end

-- Есть ли ещё неосвобождённые картинки. И попробовать заново то, что раньше не вышло.
function thumbs.pending() return #retired > 0 end
function thumbs.retry() failed = {} end

local function collect(now)
    for i = #retired, 1, -1 do
        if now >= retired[i].at then
            pcall(raw.ReleaseTexture, retired[i].texture)
            table.remove(retired, i)
        end
    end
end

local function nameOf(file)
    if not file.thumb then
        file.thumb = crypto.sha256(('%s|%d|%d:%d'):format(file.path, file.size, file.high, file.low)):sub(1, 24) .. '.png'
    end
    return file.thumb
end

-- Картинка к файлу { path, size, low, high } или nil, если её ещё нет. За кадр грузим не больше одной, чтобы список не дёргался.
function thumbs.texture(file)
    local name = nameOf(file)
    if loaded[name] then return loaded[name] end
    local now = os.clock()
    if now - lastLoad < 0.1 or now < (file.nextCheck or 0) then return end
    file.nextCheck = now + 1.5
    if not doesFileExist(FOLDER .. '\\' .. name) then return end
    lastLoad = now
    local ok, texture = pcall(raw.CreateTextureFromFile, FOLDER .. '\\' .. name)
    if ok and texture ~= nil then loaded[name] = texture else failed[name] = true end
    return loaded[name]
end

local worker
local nextBatch = 0
local MANIFEST = FOLDER .. '\\batch.txt'

local function powershell()
    local buffer = ffi.new('unsigned short[512]')
    local size = win.kernel.GetWindowsDirectoryW(buffer, 512)
    local windows = size > 0 and win.narrow(buffer) or 'C:\\Windows'
    -- игра 32-битная; через Sysnative запускается 64-битный PowerShell, у него полный набор кодеков
    for _, folder in ipairs { 'Sysnative', 'System32', 'SysWOW64' } do
        local path = windows .. '\\' .. folder .. '\\WindowsPowerShell\\v1.0\\powershell.exe'
        if win.kind(path) == 'file' then return path end
    end
end

-- Заказать кадры к файлам, которые сейчас на экране. force: заново попробовать и те, что не вышли.
function thumbs.make(files, force)
    if worker then return end
    local now = os.clock()
    if not force and now < nextBatch then return end
    nextBatch = now + 1.5
    local jobs = {}
    for _, file in ipairs(files) do
        local name = nameOf(file)
        if #jobs < 6 and (force or not failed[name]) and not doesFileExist(FOLDER .. '\\' .. name) then
            jobs[#jobs + 1] = { file = file, name = name }
        end
    end
    if #jobs == 0 then
        if force then thumbs.tell('Кадры для этой страницы уже готовы') end
        return
    end

    local exe = powershell()
    if not exe then return thumbs.tell('В Windows нет PowerShell, поэтому кадров не будет') end
    U.fs.folder(FOLDER)
    local lines = {}
    for i, job in ipairs(jobs) do
        lines[i] = crypto.base64(job.file.path) .. '\t' .. crypto.base64(FOLDER8 .. '\\' .. job.name) .. '\n'
    end
    local file = io.open(MANIFEST, 'wb')
    if not file then return thumbs.tell('Не удалось записать задание в data\\thumbs') end
    file:write(table.concat(lines))
    file:close()
    os.remove(FOLDER .. '\\cobs_batch.status')

    local command = ('"%s" -Sta -NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "%s" -Manifest "%s"')
        :format(exe, win.ansiToUtf8(G.root) .. '\\obs\\thumbs.ps1', win.ansiToUtf8(MANIFEST))
    local start, info = ffi.new('gt_startupinfo'), ffi.new('gt_processinfo')
    start.cb = ffi.sizeof(start)
    -- без окна и с пониженным приоритетом, чтобы не отбирать кадры у игры
    if win.kernel.CreateProcessW((win.wide(exe)), (win.wide(command)), nil, nil, 0, 0x08004000, nil, nil, start, info) == 0 then
        thumbs.tell('Windows не дала запустить создание кадров')
        for _, job in ipairs(jobs) do failed[job.name] = true end
        return
    end
    win.kernel.CloseHandle(info.thread)
    worker = { process = info.process, at = now, jobs = jobs }
    thumbs.tell(('Делаю кадры: %d…'):format(#jobs))
end

local function stopWorker(kill)
    if not worker then return end
    if kill then win.kernel.TerminateProcess(worker.process, 1) end
    win.kernel.CloseHandle(worker.process)
    worker = nil
end

local code = ffi.new('unsigned long[1]')
local function checkWorker(now)
    if not worker then return end
    code[0] = 0
    local running = win.kernel.GetExitCodeProcess(worker.process, code) ~= 0 and code[0] == 259
    if running and now - worker.at < 45 then return end
    local jobs = worker.jobs
    stopWorker(running)
    local ready = 0
    for _, job in ipairs(jobs) do
        if doesFileExist(FOLDER .. '\\' .. job.name) then
            ready, job.file.nextCheck = ready + 1, 0
        else
            failed[job.name] = true -- сами повторять не будем, только по кнопке
        end
    end
    thumbs.tell(('Кадры готовы: %d из %d'):format(ready, #jobs))
    if ready == 0 then
        local report = U.fs.read(FOLDER .. '\\cobs_batch.status') or ''
        local reason = report:match('^[^\r\n]*[\r\n]+Reason: ([^\r\n]+)')
        local text = running and 'Windows слишком долго делала кадры' or 'Кадры не вышли' .. (reason and ': ' .. U.cut(reason, 90) or '')
        thumbs.tell(text)
        U.log('obs thumbs: ' .. text)
    end
end

-------------------------------------------------------------------------- работа

function thumbs.tick(now)
    if now - thumbs.seenAt > 0.5 then
        if next(loaded) then thumbs.release() end
        stopWorker(true)
    else
        checkWorker(now)
    end
    collect(now)
end

function thumbs.close()
    stopWorker(true)
    -- картинки при выгрузке не трогаем: их заберёт сама видеокарта вместе с mimgui
end

return thumbs
