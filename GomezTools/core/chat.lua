-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Чат: свои сообщения одним видом и общая очередь отправки на сервер.
local G = ...
local U = G.util
local theme = G.theme

local chat = {}

-- В строку чата влезает 143 знака вместе с кодами цветов, остальное SA-MP молча отрезает.
-- Длинное сообщение продолжаем следующей строкой тем же цветом.
local LINE = 143
local function show(text)
    while #text > LINE do
        local head = text:sub(1, LINE)
        local stop = head:match('^.*()%s') -- последний пробел
        if not stop or stop < LINE / 2 then stop = head:match('()%{%x*$') or LINE + 1 end -- код цвета не рвём
        head = text:sub(1, stop - 1)
        sampAddChatMessage(head, theme.accent)
        text = (head:match('^.*(%{%x%x%x%x%x%x%})') or '{FFFFFF}') .. text:sub(stop):gsub('^%s+', '')
    end
    sampAddChatMessage(text, theme.accent)
end

-- Плашка в стиле проекта, см. core\plates.lua. false, если сейчас нужен обычный текст.
local function plate(...)
    local ok, shown = pcall(G.plates.say, ...)
    if not ok then U.log('плашка сообщения: ' .. tostring(shown)) end
    return ok and shown
end

local TAG = { ok = '{5BBE7A}', warn = '{D9A84E}', err = '{FF6B6B}' }

-- Локальное сообщение, его видишь только ты. source: имя блока, если нужно уточнить.
-- kind: что случилось. ok, warn и err красят и обычный текст, on, off и info только плашку.
-- Без него плашка решит сама по словам и цветам.
function chat.say(text, source, kind)
    if plate(text, source, kind) then return end
    show(U.cp('[GomezTools]' .. (source and ' {8B909A}' .. source .. ':' or '') .. '{FFFFFF} ' .. (TAG[kind] or '') .. text))
end

-- Строка без подписи: продолжение только что сказанного, например таблица.
function chat.line(text)
    if not plate(text, nil, nil, true) then show(U.cp('{FFFFFF}' .. text)) end
end

function chat.warn(text, source) chat.say(text, source, 'err') end

----------------------------------------------------------------- очередь отправки

-- Всё, что скрипт пишет на сервер, идёт отсюда по одной строке: /id, строки гос. волны.
-- Между строками держим паузу, в том числе после того, что ты отправил сам.
local queue = {}
local lastOut, waiting = -10, nil
local DEFAULT_GAP = 0.8
local MAX_WAIT = 4 -- дольше чужих сообщений не ждём, у гос. волны счёт на секунды

function chat.send(text, options)
    local item = { text = text, gap = DEFAULT_GAP }
    for k, v in pairs(options or {}) do item[k] = v end
    queue[#queue + 1] = item
    return item
end

-- Убрать из очереди всё, что поставил блок (например, отменили собеседование).
function chat.drop(owner)
    for i = #queue, 1, -1 do if queue[i].owner == owner then table.remove(queue, i) end end
end

function chat.pending(owner)
    local count = 0
    for _, item in ipairs(queue) do if not owner or item.owner == owner then count = count + 1 end end
    return count
end

local sending = false
local function noteOut() if not sending then lastOut = os.clock() end end
G.events.samp(nil, 'onSendChat', noteOut)
G.events.samp(nil, 'onSendCommand', noteOut)

local gap = 0
G.events.tick(function(now)
    local item = queue[1]
    if not item then waiting = nil; return end
    waiting = waiting or now
    if now - lastOut < gap and now - waiting < MAX_WAIT then return end
    if item.ready and not item.ready() then table.remove(queue, 1); waiting = nil; return end

    table.remove(queue, 1)
    waiting, lastOut, gap = nil, now, item.gap
    sending = true
    local ok, reason = pcall(item.send or sampSendChat, U.cp(item.text))
    sending = false
    if not ok then error(reason, 0) end
    if item.sent then item.sent() end
end)

return chat
