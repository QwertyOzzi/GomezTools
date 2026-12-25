-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Сокеты Windows и кадры WebSocket. Через них проект говорит с OBS и с твоим браузером.
-- Ничего не ждёт: берёт то, что уже пришло, и отдаёт сколько примут, поэтому игра не подвисает.
local ffi, bit = require 'ffi', require 'bit'

ffi.cdef [[
    typedef struct { unsigned int count; uintptr_t list[64]; } gt_fdset;
    typedef struct { short family; unsigned short port; unsigned long address; char zero[8]; } gt_sockaddr;
    typedef struct { long sec, usec; } gt_timeval;
    int __stdcall WSAStartup(unsigned short version, void* data);
    int __stdcall WSAGetLastError(void);
    uintptr_t __stdcall socket(int family, int kind, int protocol);
    int __stdcall closesocket(uintptr_t s);
    int __stdcall connect(uintptr_t s, const void* address, int length);
    int __stdcall bind(uintptr_t s, const void* address, int length);
    int __stdcall listen(uintptr_t s, int backlog);
    uintptr_t __stdcall accept(uintptr_t s, void* address, int* length);
    int __stdcall ioctlsocket(uintptr_t s, long command, unsigned long* argument);
    int __stdcall select(int count, void* read, void* write, void* except, const void* timeout);
    int __stdcall send(uintptr_t s, const char* data, int length, int flags);
    int __stdcall recv(uintptr_t s, char* data, int length, int flags);
    unsigned short __stdcall htons(unsigned short port);
    unsigned long __stdcall inet_addr(const char* text);
]]
local ws2 = ffi.load('ws2_32')
ws2.WSAStartup(0x0202, ffi.new('char[1024]'))

local WOULD_BLOCK = 10035
local FIONBIO = -2147195266 -- 0x8004667E
local INVALID = ffi.cast('uintptr_t', -1)

local net = {}

local function address(host, port)
    local target = ffi.new('gt_sockaddr')
    target.family, target.port, target.address = 2, ws2.htons(port), ws2.inet_addr(host)
    return target
end

---------------------------------------------------------------------- соединение

local Stream = {}
Stream.__index = Stream

local function stream(s)
    ws2.ioctlsocket(s, FIONBIO, ffi.new('unsigned long[1]', 1))
    return setmetatable({ sock = s, inbox = '', out = {}, at = 0 }, Stream)
end

-- Начать подключаться. Дождаться ответа: reached().
function net.connect(host, port)
    local s = ws2.socket(2, 1, 6)
    if s == INVALID then return end
    local conn = stream(s)
    ws2.connect(s, address(host, port), ffi.sizeof('gt_sockaddr'))
    return conn
end

local none = ffi.new('gt_timeval', 0, 0)
local writeSet, errorSet = ffi.new('gt_fdset'), ffi.new('gt_fdset')
function Stream:reached() -- true, false (не вышло) или nil, пока непонятно
    writeSet.count, writeSet.list[0] = 1, self.sock
    errorSet.count, errorSet.list[0] = 1, self.sock
    if ws2.select(0, nil, writeSet, errorSet, none) > 0 then return errorSet.count == 0 end
end

function Stream:close()
    if self.sock then ws2.closesocket(self.sock) end
    self.sock, self.out = nil, {}
end

-- Отправить, сколько примут, остальное подождёт. false: связь оборвана.
function Stream:flush()
    while self.sock and self.out[1] do
        local text = self.out[1]
        local sent = ws2.send(self.sock, ffi.cast('const char*', text) + self.at, #text - self.at, 0)
        if sent <= 0 then return sent == 0 or ws2.WSAGetLastError() == WOULD_BLOCK end
        self.at = self.at + sent
        if self.at >= #text then table.remove(self.out, 1) self.at = 0 end
    end
    return self.sock ~= nil
end

function Stream:write(text)
    if #text > 0 then self.out[#self.out + 1] = text end
    return self:flush()
end

-- Забрать пришедшее в inbox. Ответ: true, или false и 'closed' | 'broken'.
local SIZE = 16384
local chunk = ffi.new('char[?]', SIZE)
function Stream:read()
    while self.sock do
        local n = ws2.recv(self.sock, chunk, SIZE, 0)
        if n > 0 then
            self.inbox = self.inbox .. ffi.string(chunk, n)
            if n < SIZE then return true end
        elseif n == 0 then
            return false, 'closed'
        else
            if ws2.WSAGetLastError() == WOULD_BLOCK then return true end
            return false, 'broken'
        end
    end
    return false, 'closed'
end

---------------------------------------------------------------- кадры WebSocket

-- masked: так обязан писать тот, кто подключался. Кто принимал, пишет без маски.
function net.frame(opcode, payload, masked)
    local size, more = #payload, masked and 0x80 or 0
    local head = string.char(bit.bor(0x80, opcode))
    if size <= 125 then
        head = head .. string.char(more + size)
    elseif size <= 0xFFFF then
        head = head .. string.char(more + 126, math.floor(size / 256), size % 256)
    else
        local bytes, rest = {}, size
        for i = 8, 1, -1 do bytes[i], rest = string.char(rest % 256), math.floor(rest / 256) end
        head = head .. string.char(more + 127) .. table.concat(bytes)
    end
    if not masked then return head .. payload end
    local mask, body = ffi.new('uint8_t[4]'), ffi.new('uint8_t[?]', size + 1)
    for i = 0, 3 do mask[i] = math.random(0, 255) end
    ffi.copy(body, payload, size)
    for i = 0, size - 1 do body[i] = bit.bxor(body[i], mask[i % 4]) end
    return head .. ffi.string(mask, 4) .. ffi.string(body, size)
end

function Stream:send(opcode, payload, masked) return self:write(net.frame(opcode, payload, masked)) end

-- Одно целое сообщение из inbox: код и содержимое, либо nil, если оно ещё не всё.
function Stream:message()
    while true do
        local inbox = self.inbox
        if #inbox < 2 then return end
        local b0, b1 = inbox:byte(1, 2)
        local size, at = bit.band(b1, 0x7F), 3
        if size == 126 then
            if #inbox < 4 then return end
            local a, b = inbox:byte(3, 4)
            size, at = a * 256 + b, 5
        elseif size == 127 then
            if #inbox < 10 then return end
            size = 0
            for i = 3, 10 do size = size * 256 + inbox:byte(i) end
            at = 11
        end
        local masked = b1 >= 0x80
        local from = masked and at + 4 or at
        if #inbox < from + size - 1 then return end
        local payload = inbox:sub(from, from + size - 1)
        if masked and size > 0 then
            local mask, body = ffi.new('uint8_t[4]'), ffi.new('uint8_t[?]', size)
            ffi.copy(mask, inbox:sub(at, at + 3), 4)
            ffi.copy(body, payload, size)
            for i = 0, size - 1 do body[i] = bit.bxor(body[i], mask[i % 4]) end
            payload = ffi.string(body, size)
        end
        self.inbox = inbox:sub(from + size)
        local opcode, last = bit.band(b0, 0x0F), b0 >= 0x80
        if opcode >= 8 then return opcode, payload end -- служебные приходят и между кусками
        if opcode == 0 then opcode, payload = self.kind, (self.part or '') .. payload end
        if last then
            self.kind, self.part = nil, nil
            return opcode, payload
        end
        self.kind, self.part = opcode, payload
    end
end

------------------------------------------------------------------ принимать самим

-- Слушать порт этого компьютера. Из сети сюда не достучаться: адрес 127.0.0.1 виден только своим программам.
function net.listen(port)
    local s = ws2.socket(2, 1, 6)
    if s == INVALID then return end
    ws2.ioctlsocket(s, FIONBIO, ffi.new('unsigned long[1]', 1))
    if ws2.bind(s, address('127.0.0.1', port), ffi.sizeof('gt_sockaddr')) ~= 0 or ws2.listen(s, 8) ~= 0 then
        ws2.closesocket(s)
        return
    end
    return {
        accept = function()
            local guest = ws2.accept(s, nil, nil)
            if guest ~= INVALID then return stream(guest) end
        end,
        close = function() if s then ws2.closesocket(s) s = nil end end,
    }
end

return net
