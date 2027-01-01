-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Замеры для полоски показателей: кадры, видеокарта, процессор, память, пинг. Только читает, рисует strip.lua.
-- Всё это знает сама Windows, поэтому ни драйверов, ни чужих программ не нужно. Спрашиваем лишь то, что показано.
local G = ...
local U, win = G.util, G.win
local ffi = require 'ffi'
local floor, max, min = math.floor, math.max, math.min

ffi.cdef [[
    typedef struct { unsigned long size, load; unsigned long long all, free, pageAll, pageFree, mine, mineFree, extra; } gt_ram;
    int __stdcall gt_ramStatus(gt_ram* status) __asm__("GlobalMemoryStatusEx");
    int __stdcall gt_cpuTimes(unsigned long long* idle, unsigned long long* kernel, unsigned long long* user) __asm__("GetSystemTimes");
    int __stdcall gt_ownTimes(void* process, unsigned long long* created, unsigned long long* gone,
        unsigned long long* kernel, unsigned long long* user) __asm__("GetProcessTimes");
    int __stdcall gt_counter(long long* value) __asm__("QueryPerformanceCounter");
    int __stdcall gt_counterRate(long long* value) __asm__("QueryPerformanceFrequency");

    typedef struct { unsigned int handle, luid[2], sources; int precise; } gt_gpu;
    typedef struct { unsigned int count; gt_gpu* list; } gt_gpus;
    typedef struct { unsigned int handle; int kind; void* data; unsigned int size; } gt_cardAsk;
    typedef struct { unsigned int index; unsigned long long freq, freqMax, freqOver, memory, bus; unsigned int fan, power, heat; unsigned char state; } gt_cardPerf;
    int __stdcall gt_cardList(gt_gpus* list) __asm__("D3DKMTEnumAdapters2");
    int __stdcall gt_cardStats(void* ask) __asm__("D3DKMTQueryStatistics");
    int __stdcall gt_cardAbout(gt_cardAsk* ask) __asm__("D3DKMTQueryAdapterInfo");
    int __stdcall gt_cardClose(unsigned int* handle) __asm__("D3DKMTCloseAdapter");
]]

local kernel = ffi.load('kernel32')
local SELF = ffi.cast('void*', -1) -- так Windows называет саму программу, которая спрашивает
local sensors = { now = {}, why = {} } -- now: показатель -> число, why: почему его нет

------------------------------------------------------------------------- кадры

-- os.clock в игре ходит шагами по миллисекунде, для длины кадра это грубо.
local tick, rate = ffi.new('long long[1]'), ffi.new('long long[1]')
kernel.gt_counterRate(rate)
local perMs = tonumber(rate[0]) / 1000
local function clock() kernel.gt_counter(tick) return tonumber(tick[0]) / perMs end
sensors.clock = clock

-- Длины последних кадров по корзинам в четверть миллисекунды: худший процент находим, ничего не сортируя.
local COUNT, STEP, LAST = 1000, 0.25, 1000
local ring, baskets = ffi.new('unsigned short[?]', COUNT), ffi.new('unsigned short[?]', LAST + 1)
local at, filled, before = 0, 0, nil
local span, frames = 0, 0

-- График: самый долгий кадр за каждую десятую секунды.
sensors.COLUMNS = 40
local columns = {}
for i = 1, sensors.COLUMNS do columns[i] = 0 end
local column, columnTime = 1, 0

function sensors.frame()
    local now = clock()
    local ms = before and now - before
    before = now
    if not ms or ms <= 0 or ms > 1000 then return end -- пауза, загрузка, свёрнутая игра: это не кадр
    span, frames = span + ms, frames + 1
    local basket = min(floor(ms / STEP), LAST)
    if filled == COUNT then baskets[ring[at]] = baskets[ring[at]] - 1 else filled = filled + 1 end
    ring[at], baskets[basket] = basket, baskets[basket] + 1
    at = (at + 1) % COUNT
    columnTime = columnTime + ms
    if columnTime >= 100 then
        columnTime, column = 0, column % sensors.COLUMNS + 1
        columns[column] = ms
    elseif ms > columns[column] then
        columns[column] = ms
    end
end

-- i-й столбик графика, 1 самый старый.
function sensors.column(i) return columns[(column + i - 1) % sensors.COLUMNS + 1] end

local function readFrames(now)
    if frames > 0 and span >= 200 then
        now.ms = span / frames
        now.fps = 1000 / now.ms
        span, frames = 0, 0
    end
    if filled < 100 then now.low = nil return end
    local need, left, sum = floor(filled / 100), floor(filled / 100), 0
    for i = LAST, 0, -1 do
        local take = min(baskets[i], left)
        sum, left = sum + take * (i + 0.5) * STEP, left - take
        if left == 0 then break end
    end
    now.low = 1000 * need / sum
end

------------------------------------------------------------- процессор и память

local idle, core, user, gone = ffi.new('unsigned long long[1]'), ffi.new('unsigned long long[1]'), ffi.new('unsigned long long[1]'), ffi.new('unsigned long long[1]')
local cpu = {}

local function readCpu(now, want)
    if kernel.gt_cpuTimes(idle, core, user) == 0 then return end
    local rest, all = tonumber(idle[0]), tonumber(core[0] + user[0]) -- в core уже сидит и простой
    local passed = cpu.all and all - cpu.all or 0
    if passed > 0 then now.cpu = U.clamp((1 - (rest - cpu.rest) / passed) * 100, 0, 100) end
    local mine
    if want.cpugame and kernel.gt_ownTimes(SELF, idle, gone, core, user) ~= 0 then
        mine = tonumber(core[0] + user[0])
        if cpu.mine and passed > 0 then now.cpugame = U.clamp((mine - cpu.mine) / passed * 100, 0, 100) end
    end
    cpu.rest, cpu.all, cpu.mine = rest, all, mine
end

local ram = ffi.new('gt_ram')
local GB = 1073741824
local function readRam(now)
    ram.size = ffi.sizeof(ram)
    if kernel.gt_ramStatus(ram) == 0 then return end
    now.ramMax, now.ramUsed = tonumber(ram.all) / GB, tonumber(ram.all - ram.free) / GB
    now.ram = now.ramUsed / now.ramMax * 100
    -- у 32-битной игры своих адресов только 4 ГБ, сколько бы памяти ни стояло. Кончились, и она вылетает
    now.gameMax, now.gameUsed = tonumber(ram.mine) / GB, tonumber(ram.mine - ram.mineFree) / GB
    now.gameram = now.gameUsed / now.gameMax * 100
end

---------------------------------------------------------------------- видеокарта

-- Те же счётчики, что в Диспетчере задач: gdi32.dll пускает к ним любую программу. Устройство запроса:
-- вид (4 байта), номер карты (8), программа (указатель), ответ (0x308), номер узла или памяти.
local ASK = ffi.new('unsigned long long[256]')
local bytes = ffi.cast('unsigned char*', ASK)
local OWNER = ffi.abi('64bit') and 16 or 12
local ANSWER = OWNER + ffi.sizeof('void*')
local WHICH = ANSWER + 0x308
local CARD, MEMORY, NODE, OWN_NODE = 0, 3, 5, 6
local ABOUT_NAME, ABOUT_NODE, ABOUT_PERF = 8, 25, 62

local gdi, card
local perf = ffi.new('gt_cardPerf')
local wideAnswer, answer = ffi.cast('unsigned long long*', bytes + ANSWER), ffi.cast('unsigned int*', bytes + ANSWER)

local function ask(kind, luid, which, own)
    ffi.fill(ASK, ffi.sizeof(ASK))
    ffi.cast('int*', bytes)[0] = kind
    ffi.copy(bytes + 4, luid, 8)
    if own then ffi.cast('void**', bytes + OWNER)[0] = SELF end
    ffi.cast('unsigned int*', bytes + WHICH)[0] = which or 0
    return gdi.gt_cardStats(ASK) == 0
end

local function about(handle, kind, data, size)
    return gdi.gt_cardAbout(ffi.new('gt_cardAsk', { handle, kind, data, size })) == 0
end

local function nameOf(handle)
    local text = ffi.new('unsigned short[1040]')
    if not about(handle, ABOUT_NAME, text, 2080) then return end
    local length = 0
    while length < 259 and text[length] ~= 0 do length = length + 1 end
    return length > 0 and win.narrow(text, win.UTF8, length) or nil
end

-- Узлов у карты больше десятка: рисование, видео, копирование. Нам нужны те, что рисуют (вид 1).
local function drawing(handle, count)
    local list, node = {}, ffi.new('unsigned int[20]')
    for i = 0, count - 1 do
        ffi.fill(node, 80)
        node[0] = i
        if about(handle, ABOUT_NODE, node, 80) and node[1] == 1 then list[#list + 1] = i end
    end
    return #list > 0 and list or { 0 }
end

local function closeCard()
    if card then gdi.gt_cardClose(ffi.new('unsigned int[1]', card.handle)) end
    card = nil
end

-- Карт бывает две, встроенная и большая. Берём ту, на которой рисует игра, а не нашлась такая, у которой больше памяти.
local function findCard()
    gdi = gdi or ffi.load('gdi32')
    local list = ffi.new('gt_gpu[16]')
    local all = ffi.new('gt_gpus', { 16, list })
    if gdi.gt_cardList(all) ~= 0 then return nil, 'Windows не отдаёт список видеокарт' end
    local best
    for i = 0, min(all.count, 16) - 1 do
        local one = list[i]
        local found
        if ask(CARD, one.luid) then
            local parts, count = tonumber(answer[0]), tonumber(answer[1])
            if count > 0 and count <= 64 and ask(NODE, one.luid, 0) then
                found = { handle = one.handle, luid = ffi.new('unsigned int[2]', one.luid[0], one.luid[1]), nodes = drawing(one.handle, count),
                    own = {}, shared = {}, size = 0, used = 0, last = {} }
                for _, node in ipairs(found.nodes) do
                    if ask(OWN_NODE, one.luid, node, true) then found.used = found.used + tonumber(wideAnswer[0]) end
                end
                for part = 0, min(parts, 32) - 1 do
                    if ask(MEMORY, one.luid, part) then
                        local size = tonumber(wideAnswer[0])
                        if answer[10] ~= 0 then
                            found.shared[#found.shared + 1] = part
                        elseif size > 0 and size < 1024 * GB then -- у выдуманной памяти предел в миллиарды гигабайт
                            found.own[#found.own + 1], found.size = part, found.size + size
                        end
                    end
                end
            end
        end
        if found and (not best or found.used > best.used or found.used == best.used and found.size > best.size) then
            best, found = found, best
        end
        local extra = found and found.handle or best and best.handle ~= one.handle and one.handle or not best and one.handle
        if extra then gdi.gt_cardClose(ffi.new('unsigned int[1]', extra)) end
    end
    if not best then return nil, 'Windows не отдаёт счётчики видеокарты' end
    best.name = nameOf(best.handle)
    return best
end

local function readCard(now, want)
    if not card then
        card, sensors.why.gpu = findCard()
        sensors.card = card and card.name
        if not card then return false end
    end
    if want.gpu then
        local time, most = clock(), nil
        for i, node in ipairs(card.nodes) do
            if not ask(NODE, card.luid, node) then return false end
            local work = tonumber(wideAnswer[0]) / 10000
            if card.last[i] and time > card.time then most = max(most or 0, (work - card.last[i]) / (time - card.time) * 100) end
            card.last[i] = work
        end
        card.time = time
        now.gpu = most and U.clamp(most, 0, 100)
    else
        card.last = {}
    end
    if want.vram then
        -- у встроенной карты своей памяти нет, она берёт обычную
        local list, size, used = #card.own > 0 and card.own or card.shared, 0, 0
        for _, part in ipairs(list) do
            if not ask(MEMORY, card.luid, part) then return false end
            size, used = size + tonumber(wideAnswer[0]), used + tonumber(wideAnswer[2])
        end
        now.vramUsed, now.vramMax = used / GB, size > 0 and size < 1024 * GB and size / GB or nil
        now.vram = now.vramMax and U.clamp(used / size * 100, 0, 100)
    end
    if want.gputemp or want.gpufan then
        ffi.fill(perf, ffi.sizeof(perf))
        local good = about(card.handle, ABOUT_PERF, perf, ffi.sizeof(perf))
        now.gputemp = good and perf.heat > 0 and perf.heat / 10 or nil
        now.gpufan = good and perf.fan > 0 and perf.fan or nil
        sensors.why.heat = not (now.gputemp or now.gpufan) and 'драйвер видеокарты этого не сообщает' or nil
    end
    return true
end

--------------------------------------------------------------------------- пинг

-- Пинг, который показывает TAB, сервер присылает, только пока TAB открыт. Поэтому меряем сами тем, что для этого есть в сетевой
-- части SA-MP: просим её послать короткое «ты тут?» и берём время ответа. Это вызов чужого кода по адресу, и ошибиться в нём
-- нельзя: сначала сверяем начало обеих функций с известными. Незнакомые не трогаем, тогда пинг берём из таблицы игроков.
local ASK_PING, LAST_PING = 11, 13 -- места в таблице RakClientInterface
local ANY = -1
local KNOWN = {
    { -- сам samp.dll
        [ASK_PING]  = { 0x8B, 0x81, ANY, ANY, 0xFF, 0xFF, 0x85, 0xC0, 0x56, 0x74 },
        [LAST_PING] = { 0x8B, 0x81, ANY, ANY, 0xFF, 0xFF, 0x85, 0xC0, 0x56, 0x75, 0x05, 0x83, 0xC8, 0xFF, 0x5E, 0xC3 },
    },
    { -- обёртка SAMPFUNCS
        [ASK_PING]  = { 0x55, 0x8B, 0xEC, 0x83, 0xEC, 0x18, 0xA1, ANY, ANY, ANY, ANY, 0x53, 0x56, 0xC7, 0x45, 0xF0, 0x09, 0, 0, 0 },
        [LAST_PING] = { 0x55, 0x8B, 0xEC, 0x83, 0xEC, 0x18, 0xA1, ANY, ANY, ANY, ANY, 0x53, 0x56, 0xC7, 0x45, 0xF0, 0x0C, 0, 0, 0 },
    },
}

local function looks(address, list)
    if not win.readable(address, #list) then return false end
    local code = ffi.cast('unsigned char*', address)
    for i, byte in ipairs(list) do if byte ~= ANY and code[i - 1] ~= byte then return false end end
    return true
end

-- Объект и две его функции, если это точно они.
local function pinger()
    local object = tonumber(sampGetRakclientInterface()) or 0
    if object < 0 then object = object + 4294967296 end
    if object == 0 or not win.readable(object, 4) then return end
    local list = tonumber(ffi.cast('unsigned int*', object)[0])
    if not win.readable(list, 60) then return end
    local place = ffi.cast('unsigned int*', list)
    for _, known in ipairs(KNOWN) do
        if looks(tonumber(place[ASK_PING]), known[ASK_PING]) and looks(tonumber(place[LAST_PING]), known[LAST_PING]) then
            return ffi.cast('void*', object), ffi.cast('void (__thiscall*)(void*)', place[ASK_PING]), ffi.cast('int (__thiscall*)(void*)', place[LAST_PING])
        end
    end
end

local askedAt, tableAt = -10, -10
local function readPing(now, time)
    now.ping = nil
    if sampGetGamestate() ~= 3 then return end
    local ok, object, send, last = false, nil, nil, nil
    if ffi.abi('32bit') then ok, object, send, last = pcall(pinger) end
    if ok and object then
        local value = last(object)
        if value > 0 and value < 10000 then now.ping = value end
        if time - askedAt >= 2 then
            askedAt = time
            send(object)
        end
        sensors.pingFrom = 'own'
        return
    end
    -- из таблицы игроков: её запрашивает сам SA-MP, когда открыт TAB, мы делаем то же, но раз в 6 секунд
    sensors.pingFrom = 'table'
    if time - tableAt >= 6 then
        tableAt = time
        local bs = raknetNewBitStream()
        raknetSendRpc(155, bs)
        raknetDeleteBitStream(bs)
    end
    local known, me = sampGetPlayerIdByCharHandle(PLAYER_PED)
    local value = known and sampGetPlayerPing(me)
    if value and value > 0 and value < 10000 then now.ping = value end
end

--------------------------------------------------------------------- всё вместе

local GROUPS = {
    { ids = { 'fps', 'ms', 'low' }, read = readFrames },
    { ids = { 'cpu', 'cpugame' }, read = readCpu },
    { ids = { 'ram', 'gameram' }, read = readRam },
    { ids = { 'gpu', 'vram', 'gputemp', 'gpufan' }, read = function(now, want, time, group)
        if readCard(now, want) then return end
        now.gpu, now.vram, now.vramUsed, now.gputemp, now.gpufan = nil, nil, nil, nil, nil
        closeCard() -- карту могли перезапустить: через десять секунд ищем заново
        group.at = time + 10
    end },
    { ids = { 'ping' }, read = function(now, _, time) readPing(now, time) end },
}

-- Что за компьютер, в гигабайтах: для анкеты автору, см. core\survey.lua.
function sensors.about()
    local found = {}
    pcall(function()
        local now = {}
        readRam(now)
        found.ram, found.game, found.gameMax = now.ramMax and floor(now.ramMax + 0.5), now.gameUsed, now.gameMax
    end)
    pcall(function()
        local one = card or findCard()
        if not one then return end
        found.card, found.cardMemory = one.name, one.size >= GB / 2 and floor(one.size / GB + 0.5) or nil
        if one ~= card then gdi.gt_cardClose(ffi.new('unsigned int[1]', one.handle)) end
    end)
    return found
end

-- want: какие показатели нужны, every: как часто их обновлять. true, если что-то обновилось.
function sensors.update(time, every, want)
    local fresh = false
    for _, group in ipairs(GROUPS) do
        local needed = false
        for _, id in ipairs(group.ids) do needed = needed or want[id] end
        if needed and not group.broken and time >= (group.at or 0) then
            local from = clock()
            group.at = 0
            local ok, why = pcall(group.read, sensors.now, want, time, group)
            if not ok then
                group.broken = true
                for _, id in ipairs(group.ids) do sensors.now[id], sensors.why[id] = nil, 'не измерить на этом компьютере' end
                U.log('показатели, ' .. group.ids[1] .. ': ' .. tostring(why))
            end
            -- замер вышел долгим, например драйвер задумался: реже спрашиваем, чтобы на него уходило не больше полпроцента времени
            group.at = max(group.at, time + max(every, (clock() - from) / 5))
            fresh = true
        end
    end
    return fresh
end

function sensors.stop()
    if gdi then closeCard() end
    cpu, before, sensors.now = {}, nil, {}
    for _, group in ipairs(GROUPS) do group.at, group.broken = nil, nil end
end

return sensors
