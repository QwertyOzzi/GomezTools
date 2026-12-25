-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Связь с твоим браузером. Игра слушает порт этого компьютера, а расширение в браузере подключается к нему
-- само. Вход на форум и защита сайта остаются в браузере: ни пароль, ни куки сюда не попадают.
-- Пускаем только своё расширение. Кто открывает соединение, пишет сам браузер, странице в интернете это не подделать.
local G, forum = ...
local U, net = G.util, G.net
local json, bit = U.json, require 'bit'
local base64 = G.load('obs/crypto').base64

local OURS = 'chrome-extension://aagohhjfjpfkejneiokccgmdgkmjmccl'
local PORTS = { 47811, 47812, 47813 } -- второй порт нужен второму окну игры
local PATH = '/gomeztools'
local QUIET = 50        -- сек молчания, после которых связь считаем оборванной: браузер отзывается каждые 20
local LIMIT = 4194304   -- длиннее сообщений от расширения не бывает

-- guest: браузер, с которым говорим. Их может быть несколько, жалобы отдаём только первому.
local link = { guest = nil, trouble = nil, port = nil }

local server
local guests, nextLook = {}, 0

------------------------------------------------------------------- рукопожатие

local function sha1(text)
    local band, bor, bxor, bnot, rol, tobit = bit.band, bit.bor, bit.bxor, bit.bnot, bit.rol, bit.tobit
    local bits = #text * 8
    text = text .. '\128' .. ('\0'):rep((55 - #text) % 64) .. '\0\0\0\0'
        .. string.char(math.floor(bits / 16777216) % 256, math.floor(bits / 65536) % 256, math.floor(bits / 256) % 256, bits % 256)
    local h0, h1, h2, h3, h4 = 0x67452301, 0xEFCDAB89, 0x98BADCFE, 0x10325476, 0xC3D2E1F0
    local w = {}
    for from = 1, #text, 64 do
        for i = 0, 15 do
            local a, b, c, d = text:byte(from + i * 4, from + i * 4 + 3)
            w[i] = bor(bit.lshift(a, 24), bit.lshift(b, 16), bit.lshift(c, 8), d)
        end
        for i = 16, 79 do w[i] = rol(bxor(w[i - 3], w[i - 8], w[i - 14], w[i - 16]), 1) end
        local a, b, c, d, e = h0, h1, h2, h3, h4
        for i = 0, 79 do
            local f, k
            if i < 20 then f, k = bor(band(b, c), band(bnot(b), d)), 0x5A827999
            elseif i < 40 then f, k = bxor(b, c, d), 0x6ED9EBA1
            elseif i < 60 then f, k = bor(band(b, c), band(b, d), band(c, d)), 0x8F1BBCDC
            else f, k = bxor(b, c, d), 0xCA62C1D6 end
            a, b, c, d, e = tobit(rol(a, 5) + f + e + k + w[i]), a, rol(b, 30), c, d
        end
        h0, h1, h2, h3, h4 = tobit(h0 + a), tobit(h1 + b), tobit(h2 + c), tobit(h3 + d), tobit(h4 + e)
    end
    local out = {}
    for _, h in ipairs { h0, h1, h2, h3, h4 } do
        for shift = 24, 0, -8 do out[#out + 1] = string.char(band(bit.rshift(h, shift), 255)) end
    end
    return table.concat(out)
end
link.sha1 = sha1

local function answer(code, text)
    return ('HTTP/1.1 %s\r\nContent-Type: text/plain; charset=utf-8\r\nContent-Length: %d\r\nConnection: close\r\n\r\n%s'):format(code, #text, text)
end

-- Первый запрос гостя. true: свой, дальше говорим сообщениями. false: не свой или просто спросил, на месте ли игра.
local function greet(guest)
    local head, stop = guest.conn.inbox:match('^(.-\r\n)\r\n()')
    if not head then return #guest.conn.inbox < 8192 and nil end
    guest.conn.inbox = guest.conn.inbox:sub(stop)
    local path = head:match('^GET (%S+) HTTP/1%.1\r\n')
    local fields = {}
    for name, value in head:gmatch('\r\n([%w%-]+):%s*([^\r\n]*)') do fields[name:lower()] = value end
    if path ~= PATH then guest.conn:write(answer('404 Not Found', '')) return false end
    if (fields.upgrade or ''):lower() ~= 'websocket' then guest.conn:write(answer('200 OK', 'GomezTools')) return false end
    local key = fields['sec-websocket-key']
    if fields.origin ~= OURS or not key then guest.conn:write(answer('403 Forbidden', '')) return false end
    guest.conn:write(('HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: %s\r\n\r\n')
        :format(base64(sha1(key .. '258EAFA5-E914-47DA-95CA-C5AB0DC85B11'))))
    return true
end

----------------------------------------------------------------------- гости

local drop
function drop(guest, why)
    guest.conn:close()
    for i, item in ipairs(guests) do if item == guest then table.remove(guests, i) break end end
    if link.guest ~= guest then return end
    link.guest = nil
    for _, item in ipairs(guests) do if item.ready and not link.guest then link.guest = item end end -- есть ещё один браузер
    forum.onLink(link.guest ~= nil, why)
    if link.guest then link.send(forum.hello()) end
end

-- Сообщение браузеру. false, если его сейчас нет.
function link.send(message, guest)
    guest = guest or link.guest
    if not guest then return false end
    if guest.conn:send(1, json.encode(message)) then return true end
    drop(guest, 'связь оборвалась')
    return false
end

-- Файл к жалобе одним двоичным сообщением: сначала строка с его описанием, потом сам файл.
function link.sendFile(about, bytes)
    local guest = link.guest
    if not guest then return false end
    if guest.conn:send(2, json.encode(about) .. '\n' .. bytes) then return true end
    drop(guest, 'связь оборвалась')
    return false
end

local function listen(guest, now)
    local ok = guest.conn:flush()
    local alive = ok and guest.conn:read()
    if not guest.ready then
        local own = greet(guest)
        if own == nil and alive and now - guest.since < 3 then return end
        if not own then guest.leaving = guest.leaving or now return end
        guest.ready, guest.heard = true, now
        if not link.guest then link.guest = guest end
        link.send(forum.hello(), guest)
        if link.guest == guest then forum.onLink(true) end
    end
    while guests and guest.conn.sock do
        local opcode, payload = guest.conn:message()
        if not opcode then break end
        guest.heard = now
        if opcode == 1 then
            local message = json.decode(payload)
            if type(message) == 'table' and guest == link.guest then forum.receive(message) end
        elseif opcode == 9 then
            guest.conn:send(10, payload)
        elseif opcode == 8 then
            return drop(guest, 'браузер закрылся')
        end
    end
    if not alive then return drop(guest, 'браузер закрылся') end
    if #guest.conn.inbox > LIMIT or now - guest.heard > QUIET then drop(guest, 'браузер молчит') end
end

------------------------------------------------------------------------ работа

function link.start()
    if server then return end
    for _, port in ipairs(PORTS) do
        server = net.listen(port)
        if server then link.port, link.trouble = port, nil return end
    end
    link.trouble = 'Windows не дала открыть порт для связи с браузером'
end

function link.stop()
    for _, guest in ipairs(guests) do guest.conn:close() end
    guests, link.guest = {}, nil
    if server then server.close() end
    server = nil
end

function link.tick(now)
    if not server then return end
    if now >= nextLook then -- новых гостей ждём без спешки, старых слушаем каждый кадр
        nextLook = now + 0.1
        for _ = 1, 4 do
            local conn = #guests < 12 and server.accept()
            if not conn then break end
            guests[#guests + 1] = { conn = conn, since = now }
        end
    end
    if not guests[1] then return end
    for _, guest in ipairs(U.copyList(guests)) do
        if guest.leaving then -- ответ отдан, прощаемся
            guest.conn:flush()
            if not guest.conn.out[1] or now - guest.leaving > 2 then drop(guest) end
        else
            listen(guest, now)
        end
    end
end

return link
