-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Большой запрос в интернет. MoonLoader умеет только спросить адрес, а длинное сообщение в адрес не влезает.
-- Отправляет сама Windows (WinHTTP) в своих потоках, игра её не ждёт. Чужой поток не может звать Lua, поэтому
-- Windows зовёт десяток машинных команд ниже: они записывают в память, что случилось, а мы смотрим туда каждый кадр.
local G, web = ...
local U, win = G.util, G.win
local ffi = require 'ffi'
local bit = require 'bit'

ffi.cdef [[
    typedef struct { volatile unsigned int flags, got, error; } gt_posted;
    void* __stdcall gt_httpOpen(const unsigned short* agent, unsigned long access, const unsigned short* proxy, const unsigned short* bypass, unsigned long flags) __asm__("WinHttpOpen");
    int __stdcall gt_httpOption(void* handle, unsigned long option, void* value, unsigned long size) __asm__("WinHttpSetOption");
    int __stdcall gt_httpTimeouts(void* handle, int resolve, int connect, int send, int receive) __asm__("WinHttpSetTimeouts");
    void* __stdcall gt_httpCallback(void* handle, void* code, unsigned long flags, size_t zero) __asm__("WinHttpSetStatusCallback");
    void* __stdcall gt_httpConnect(void* session, const unsigned short* host, unsigned short port, unsigned long zero) __asm__("WinHttpConnect");
    void* __stdcall gt_httpRequest(void* connect, const unsigned short* verb, const unsigned short* path, const unsigned short* version, const unsigned short* from, const unsigned short** accept, unsigned long flags) __asm__("WinHttpOpenRequest");
    int __stdcall gt_httpSend(void* request, const unsigned short* headers, unsigned long length, void* body, unsigned long size, unsigned long total, size_t context) __asm__("WinHttpSendRequest");
    int __stdcall gt_httpReceive(void* request, void* zero) __asm__("WinHttpReceiveResponse");
    int __stdcall gt_httpRead(void* request, void* buffer, unsigned long size, unsigned long* got) __asm__("WinHttpReadData");
    int __stdcall gt_httpClose(void* handle) __asm__("WinHttpCloseHandle");
    void* __stdcall gt_keepLibrary(const char* name) __asm__("LoadLibraryA");
    int __stdcall gt_freeMemory(void* memory, unsigned long size, unsigned long kind) __asm__("VirtualFree");
]]

-- void __stdcall (handle, context, status, info, length): context это наша gt_posted
local CODE = [[
    8B 4C 24 08            mov ecx, context
    85 C9                  test ecx, ecx
    74 26                  jz выход
    8B 44 24 0C            mov eax, status
    A9 00 00 08 00         test eax, READ
    74 07                  jz дальше
    8B 54 24 14            mov edx, length
    89 51 04               mov [ecx + got], edx
    A9 00 00 20 00         test eax, ERROR
    74 0A                  jz дальше
    8B 54 24 10            mov edx, info
    8B 52 04               mov edx, [edx + 4]
    89 51 08               mov [ecx + error], edx
    F0 09 01               lock or [ecx + flags], eax
    C2 14 00               ret 20
]]
local SENT, HEADERS, READ, ERROR, CLOSING = 0x00400000, 0x00020000, 0x00080000, 0x00200000, 0x00000800
local NOTIFY = 0x007F0C00     -- всё, что закончилось, ошибки и закрытие
local HEAD, PIECE = 16, 16384 -- в начале памяти запроса gt_posted, в конце место под ответ
local MOST = 1048576          -- длиннее ответов не бывает

local http, session, code
local alive = {} -- запросы, которые Windows ещё не отпустила: { memory, request, connect }

local function machine()
    local bytes = {}
    for line in CODE:gmatch('[^\n]+') do
        for hex in line:match('^%s*([%x ]-)%s%s'):gmatch('%x%x') do bytes[#bytes + 1] = string.char(tonumber(hex, 16)) end
    end
    return table.concat(bytes)
end

-- Один раз на запуск. Библиотеку и машинные команды не отпускаем: её потоки могут пережить перезагрузку скрипта.
local function open()
    if session then return true end
    http = http or ffi.load('winhttp')
    win.kernel.gt_keepLibrary('winhttp.dll')
    if not code then
        local body = machine()
        local memory = win.kernel.VirtualAlloc(nil, 4096, 0x3000, 0x40)
        if memory == nil then return false end
        ffi.copy(memory, body, #body)
        code = memory
    end
    local agent = (win.wide('GomezTools/' .. G.version))
    -- 4: прокси как во всей Windows, старые Windows такого не знают. 0x10000000: не ждать ответа, позовут
    session = http.gt_httpOpen(agent, 4, nil, nil, 0x10000000)
    if session == nil then session = http.gt_httpOpen(agent, 0, nil, nil, 0x10000000) end
    if session == nil then session = nil return false end
    http.gt_httpOption(session, 84, ffi.new('unsigned long[1]', 0x800), 4) -- только TLS 1.2: семёрка сама берёт старый
    http.gt_httpTimeouts(session, 10000, 10000, 15000, 15000)
    http.gt_httpCallback(session, code, NOTIFY, 0)
    return true
end

local function shut(one)
    if one.closed then return end
    one.closed = true
    http.gt_httpClose(one.request)
    http.gt_httpClose(one.connect)
end

-- Память запроса можно отдать, только когда Windows сказала, что закрыла его.
local function sweep()
    for i = #alive, 1, -1 do
        local one = alive[i]
        if os.clock() > one.till then shut(one) end -- блок выключили посреди запроса, и закрыть его было некому
        if one.closed and bit.band(ffi.cast('gt_posted*', one.memory).flags, CLOSING) ~= 0 then
            win.kernel.gt_freeMemory(one.memory, 0, 0x8000)
            table.remove(alive, i)
        end
    end
end

local function start(host, path, headers, body, seconds)
    if not open() then return nil end
    sweep()
    local connect = http.gt_httpConnect(session, (win.wide(host)), 443, 0)
    if connect == nil then return nil end
    local request = http.gt_httpRequest(connect, (win.wide('POST')), (win.wide(path)), nil, nil, nil, 0x00800000) -- по https
    if request == nil then http.gt_httpClose(connect) return nil end
    local memory = win.kernel.VirtualAlloc(nil, HEAD + #body + PIECE, 0x3000, 0x04)
    if memory == nil then http.gt_httpClose(request) http.gt_httpClose(connect) return nil end
    local bytes = ffi.cast('uint8_t*', memory)
    ffi.copy(bytes + HEAD, body, #body)
    http.gt_httpOption(request, 45, ffi.new('size_t[1]', ffi.cast('size_t', memory)), ffi.sizeof('size_t')) -- куда записывать
    local one = { memory = memory, request = request, connect = connect, state = ffi.cast('gt_posted*', memory), till = os.clock() + seconds + 5, piece = bytes + HEAD + #body }
    alive[#alive + 1] = one
    local wide, length = win.wide(headers)
    one.headers = wide
    if http.gt_httpSend(request, wide, length, bytes + HEAD, #body, #body, ffi.cast('size_t', memory)) == 0 then shut(one) return nil end
    return one
end

-- Ждать одного из событий. Ответ false: не дождались или ошибка.
local function await(one, what, till)
    while true do
        local flags = one.state.flags
        if bit.band(flags, ERROR) ~= 0 then return false end
        if bit.band(flags, what) ~= 0 then return true end
        if os.clock() >= till or web.closed then return false end
        wait(0)
    end
end

-- owner: чей запрос. done(body, gone): текст ответа или nil. gone: запрос ушёл, а ответа нет, значит, там его
-- могли и выполнить, второй раз то же самое не шлём. Зовём ровно один раз и всегда позже, на одном из следующих кадров.
function web.post(owner, url, kind, body, done, seconds)
    if web.closed then return end
    local host, path = url:match('^https://([%w%.%-]+)(/%S*)$')
    if not host then error('отправляем только по https: ' .. url:gsub('%d+:[%w_%-]+', '…')) end
    G.events.thread(owner, function()
        wait(0)
        local ok, one = pcall(start, host, path, 'Content-Type: ' .. kind .. '\r\n', body, seconds or 20)
        if not ok then U.log('запрос в интернет не начался: ' .. tostring(one)) one = nil end
        local text, gone
        if one then
            local till = os.clock() + (seconds or 20)
            gone = await(one, SENT, till)
            if not gone then gone = bit.band(one.state.flags, ERROR) == 0 -- время вышло, а ошибки нет: вдруг дошло
            else
                one.state.flags = 0
                local parts, size, whole = {}, 0, false
                local good = http.gt_httpReceive(one.request, nil) ~= 0 and await(one, HEADERS, till)
                while good do
                    one.state.flags, one.state.got = 0, 0
                    good = http.gt_httpRead(one.request, one.piece, PIECE, nil) ~= 0 and await(one, READ, till)
                    local got = good and one.state.got or 0
                    if good and got == 0 then whole = true break end
                    size = size + got
                    if size > MOST then break end
                    parts[#parts + 1] = ffi.string(one.piece, got)
                end
                text = whole and size > 0 and table.concat(parts) or nil
            end
            if not text then U.log(('запрос на %s без ответа, ошибка Windows %d'):format(host, one.state.error)) end
            shut(one)
        end
        G.events.soft(owner, 'ответ из интернета', done, text, gone or false)
    end)
end

-- Перед выходом: закрыть всё начатое. Память и команды остаются, Windows ещё может в них записать.
function web.drop()
    if not session then return end
    for _, one in ipairs(alive) do shut(one) end
    http.gt_httpClose(session)
    session = nil
end
