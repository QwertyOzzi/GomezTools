-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Запрос в интернет из игры. MoonLoader умеет только скачать ответ в файл, поэтому читаем его и сразу удаляем.
local G = ...
local U = G.util

local web = {}

local found, moonloader = pcall(require, 'moonloader')
local status = found and type(moonloader) == 'table' and moonloader.download_status or {}
local SAVED, OVER = status.STATUS_ENDDOWNLOADDATA or 6, status.STATUSEX_ENDDOWNLOAD or 58
local LOADING = status.STATUS_DOWNLOADINGDATA or 5

-- Ответы, которые не успели дочитать в прошлый раз: в них могут быть чужие сообщения.
do
    local list = G.win.scan(G.win.ansiToUtf8(G.store.folder))
    local item = list and list()
    while item do
        if item.name:find('^web_%d+%.tmp$') or item.name:find('^vk_%d+%.tmp$') then os.remove(G.store.folder .. '\\' .. item.name) end
        item = list()
    end
end

local count = 0
web.active = 0 -- сколько скачиваний MoonLoader ещё не закончил

-- owner: чей запрос. done(body): текст ответа или nil, если ответа нет. Приходит ровно один раз и всегда позже,
-- на одном из следующих кадров. big: ответ большой, в память его не берём: done получит путь к файлу и сам его удалит. most: больше
-- стольких байт не бывает, такой ответ обрываем и не читаем.
function web.get(owner, url, done, seconds, big, most, heard)
    if web.closed then return end
    count, web.active = count + 1, web.active + 1
    local path = ('%s\\web_%d.tmp'):format(G.store.folder, count)
    local body, ready, over, late, huge
    -- Пока MoonLoader зовёт эту функцию, он держит свой замок: новый запрос прямо отсюда падает с «device or
    -- resource busy». Поэтому здесь только забираем ответ, а отдаём его ниже, из своего потока.
    local ok, why = pcall(downloadUrlToFile, url, path, function(_, state, got, total)
        if most and state == LOADING and (tonumber(got) or 0) > most then huge = true end
        if heard and state == LOADING and tonumber(got) then heard(tonumber(got), tonumber(total) or 0) end
        if not ready and (state == SAVED and not big or state == OVER) then
            if huge then body = nil
            elseif big then
                local file = io.open(path, 'rb')
                body = file and file:seek('end') > 0 and path or nil
                if file then file:close() end
            else
                -- не хватит памяти, и ошибка прямо здесь, внутри MoonLoader, выгрузила бы весь тулс
                local fine, text = pcall(U.fs.read, path)
                body = fine and text or nil
            end
            if body == '' or body and most and #body > most then body = nil end
            ready = body ~= nil or state == OVER
        end
        if state == OVER and not over then
            over, web.active = true, web.active - 1
            if late or not big or not body then os.remove(path) end
        end
        if late or huge or web.closed then return false end -- ответ больше не нужен: false обрывает скачивание
    end)
    if not ok then
        ready, web.active = true, web.active - 1
        U.log('запрос в интернет не начался: ' .. tostring(why))
    end
    G.events.thread(owner, function()
        local till = os.clock() + (seconds or 15)
        repeat wait(0) until ready or os.clock() >= till
        late = not ready
        if late or not big then os.remove(path) end
        G.events.soft(owner, 'ответ из интернета', done, body)
    end)
end

-- Перед перезапуском: новых запросов не начинать, начатые оборвать.
function web.close() web.closed = true end

-- Текст для адреса: %D0%A5%D0%BE...
function web.escape(text)
    return (tostring(text):gsub('[^%w%-%._~]', function(c) return ('%%%02X'):format(c:byte()) end))
end

-- web.post: большие запросы. Не вышло завести, значит, их просто нет, и Телеграм пишет по-старому.
local ok, why = pcall(G.load, 'core/post', web)
if not ok then U.log('большие запросы: ' .. tostring(why)) end

return web
