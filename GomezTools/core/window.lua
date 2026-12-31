-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Окно диалога на странице Аризоны: вид, место на экране и выдвижная панель сбоку. Сама работа на странице в core\window.js,
-- здесь связь с ней. Своя, а не через HUD: диалоги должны работать и с выключенным HUD.
--
-- Блок говорит, что ему нужно: G.window.set('dialogs', 'css', текст), G.window.set('tune', 'panel', таблица), nil убирает.
-- Нужно ли сообщать место окна: G.window.set('dialogs', 'place', true). Тогда window.at это { x, y, w, h, side = { ... } } в пикселях
-- экрана, пока окно открыто. Ответы панели слушают через G.window.on('tune', 'set', fn).
local G = ...
local U, E = G.util, G.events
local floor = math.floor

local window = { at = nil, opened = 0, closed = 0 }

local SIGN  = 'GTW|'
local PING  = 8    -- раз в столько секунд говорим странице, что мы живы. Замолчим на 30, и она снимет всё наше сама
local PIECE = 7000 -- байт кода страницы в одном пакете

local parts = {}   -- что просят блоки: имя блока -> { css =, panel =, place = }
local heard = {}   -- кто слушает ответы
local queue = {}   -- пакеты странице, по одному за кадр
local rev, stamp = 0, os.time() % 100000 -- номер того, что должно быть на странице
local pingAt, asked, shown = 0, false, false

--------------------------------------------------------------------- что просят блоки

local function wanted()
    for _, part in pairs(parts) do if next(part) then return true end end
    return false
end

function window.set(id, field, value)
    parts[id] = parts[id] or {}
    if parts[id][field] == value and type(value) ~= 'table' then return end
    local before = wanted()
    parts[id][field] = value
    rev, asked = rev + 1, false
    pingAt = 0
    if before and not wanted() then
        queue = { 'if(window.__gtWindow)window.__gtWindow.stop();' }
        window.at = nil
    end
end

-- То же, но на странице это уже есть: игрок сам нажал там кнопку.
function window.quiet(id, field, value)
    parts[id] = parts[id] or {}
    parts[id][field] = value
end

function window.drop(id)
    for field in pairs(parts[id] or {}) do window.set(id, field, nil) end
end

function window.on(id, name, fn)
    heard[name] = heard[name] or {}
    table.insert(heard[name], { id = id, fn = fn })
end

local function shout(name, ...)
    for _, item in ipairs(heard[name] or {}) do
        if E.alive(item.id) then E.guard(item.id, 'окно диалога', item.fn, ...) end
    end
end

------------------------------------------------------------------------- на страницу

-- Не латиницу пишем как \u0434: в другой кодировке страница её не прочитает.
local function ascii(text)
    return (text:gsub('[\194-\223][\128-\191]', function(c)
        return ('\\u%04x'):format((c:byte(1) - 0xC0) * 64 + c:byte(2) - 0x80)
    end):gsub('[\224-\239][\128-\191][\128-\191]', function(c)
        return ('\\u%04x'):format((c:byte(1) - 0xE0) * 4096 + (c:byte(2) - 0x80) * 64 + c:byte(3) - 0x80)
    end))
end
window.ascii = ascii

local function send(code)
    local bs = raknetNewBitStream()
    raknetBitStreamWriteInt8(bs, 17)
    raknetBitStreamWriteInt32(bs, 0)
    raknetBitStreamWriteInt16(bs, #code)
    raknetBitStreamWriteInt8(bs, 0)
    raknetBitStreamWriteString(bs, code)
    local ok, reason = pcall(raknetEmulPacketReceiveBitStream, 220, bs)
    raknetDeleteBitStream(bs)
    if not ok then error(reason, 0) end
end

-- Длинный код едет кусками. Чужая перезагрузка страницы посреди пути его обрывает: тогда хвост ничего не выполнит,
-- а на следующий вопрос страница снова ответит, что у неё пусто.
local function post(code)
    if #code <= PIECE then queue[#queue + 1] = code return end
    local count, id = 0, ('%d.%d'):format(stamp, rev)
    for from = 1, #code, PIECE do
        count = count + 1
        local piece = U.json.encode(code:sub(from, from + PIECE - 1))
        queue[#queue + 1] = count == 1 and ('window.__gtw={id:"%s",n:1,t:%s};'):format(id, piece)
            or ('if(window.__gtw&&window.__gtw.id==="%s"&&window.__gtw.n===%d){window.__gtw.n=%d;window.__gtw.t+=%s;}'):format(id, count - 1, count, piece)
    end
    queue[#queue + 1] = ('if(window.__gtw&&window.__gtw.id==="%s"&&window.__gtw.n===%d){try{(0,eval)(window.__gtw.t);}finally{delete window.__gtw;}}'):format(id, count)
end

local function name() return ('%d.%d'):format(stamp, rev) end

local function content()
    local css, panel = {}, nil
    for _, part in pairs(parts) do
        css[#css + 1] = part.css
        panel = panel or part.panel
    end
    return ('window.__gtWindow&&window.__gtWindow.set({rev:"%s",css:%s,panel:%s});')
        :format(name(), ascii(U.json.encode(table.concat(css))), panel and ascii(U.json.encode(panel)) or 'null')
end

local program
local function answerNeed(all)
    if asked then return end -- уже едет
    asked = true
    if all then
        program = program or U.fs.read(G.root .. '\\core\\window.js')
        if not program then
            if not window.lost then window.lost = true U.log('нет файла GomezTools\\core\\window.js, вид диалогов не поменять') end
            return
        end
        post(program)
    end
    post(content())
end

-- Вопрос вместо отправки вслепую: страница могла перезагрузиться, а в начале её может ещё не быть.
local function ping()
    queue[#queue + 1] = ('(function(){var w=window.__gtWindow;if(!w||!w.live("%s"))window.cef.SendMessage("%sneed|"+(w?1:0),0);})();'):format(name(), SIGN)
end

---------------------------------------------------------------------- что она ответила

local function onPlace(text)
    local v = {}
    for number in text:gmatch('%-?%d+') do v[#v + 1] = tonumber(number) end
    if #v ~= 10 or v[9] < 100 or v[10] < 100 or v[3] < 1 or v[4] < 1 then return end
    local sx, sy = getScreenResolution()
    local kx, ky = sx / v[9], sy / v[10]
    if not window.at then window.opened = os.clock() end
    shown = true
    window.at = { x = v[1] * kx, y = v[2] * ky, w = v[3] * kx, h = v[4] * ky,
        side = v[7] > 0 and { x = v[5] * kx, y = v[6] * ky, w = v[7] * kx, h = v[8] * ky } or nil }
end

local later = {} -- ответы разбираем в обычном потоке, а не внутри события сети
local function onText(text)
    local what, rest = text:match('^(%a+)|?(.*)$')
    if what == 'need' then later[#later + 1] = function() answerNeed(rest ~= '1') end
    elseif what == 'at' then onPlace(rest)
    elseif what == 'close' then window.at, window.closed, shown = nil, os.clock(), false
    elseif what == 'set' or what == 'fold' or what == 'auto' or what == 'apply' then
        local a, b = rest:match('^([%w_]*)|?([%w_]*)$')
        if a then later[#later + 1] = function() shout(what, a, b) end end
    end
end

-- Ответ может прийти и прямо посреди нашего send: поэтому здесь только запоминаем, а страницу не трогаем.
E.on(nil, 'onSendPacket', function(id, bs)
    if id ~= 220 then return end
    local text
    raknetBitStreamResetReadPointer(bs)
    if raknetBitStreamGetNumberOfUnreadBits(bs) >= 64 then
        raknetBitStreamReadInt8(bs)
        if raknetBitStreamReadInt8(bs) == 18 then
            local length = raknetBitStreamReadInt16(bs)
            if length >= #SIGN and length <= 200 and floor(raknetBitStreamGetNumberOfUnreadBits(bs) / 8) >= length then
                text = raknetBitStreamReadString(bs, length)
            end
        end
    end
    raknetBitStreamResetReadPointer(bs)
    if not text or text:sub(1, #SIGN) ~= SIGN then return end
    onText(text:sub(#SIGN + 1))
    return false -- это нам, на сервер не уходит
end)

---------------------------------------------------------------- открыт ли диалог сервера

-- Сервер прислал окно, а ответа ещё не было. Кто прячет окно от игрока и отвечает сам, говорит window.hidden().
function window.busy() return shown end
function window.hidden() shown = false end

E.samp(nil, 'onShowDialog', function(id)
    shown = id ~= 65535 -- 65535 это -1: сервер убирает окно
    pingAt = 0          -- заодно узнаем, жива ли страница: окно должно открыться уже в нужном виде
    window.seen = true
end)
E.samp(nil, 'onSendDialogResponse', function() shown = false end)
E.on(nil, 'onWindowMessage', function(message, key) if message == 0x100 and key == 0x1B then shown = false end end)

------------------------------------------------------------------------------- ход

E.tick(function(now)
    if #later > 0 then
        local list = later
        later = {}
        for _, fn in ipairs(list) do fn() end
    end
    if #queue > 0 then return send(table.remove(queue, 1)) end
    if now < pingAt or not wanted() then return end
    pingAt = now + 1
    if not (window.seen or sampIsLocalPlayerSpawned()) then return end -- до входа страницы может ещё не быть
    pingAt, asked = now + PING, false
    ping()
end)

return window
