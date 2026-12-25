-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Последние строки чата с временем и разбор «кто, где и что сказал». Отсюда берут чат доказательства
-- и блок «Тебя зовут».
--
-- Слушаем двумя путями. Обычный это событие SA-MP: там строка целиком, и складываем мы её до того, как её
-- перекрасят другие блоки. Но рация до него доходит не всегда: такую строку может забрать себе другой скрипт
-- или сервер шлёт её мимо SA-MP. Поэтому второй путь это сам чат Аризоны: машинный код из core\native.lua
-- запоминает всё, что чат разбирает, от кого бы оно ни пришло. Там строка лежит кусками, новый кусок на каждом
-- цвете и значке. Склеиваем их обратно, а то, что уже слышали обычным путём, пропускаем.
local G = ...
local U, native, win = G.util, G.native, G.win

-- last: кто писал последним, people: сколько строк было от людей, aside: сколько из них мимо события SA-MP
local lines = { people = 0, aside = 0 }
local KEEP = 300
local ring, last = {}, 0 -- по кругу, чтобы не сдвигать таблицу на каждой строке
local listeners = {}

-- fn(text, color, item): каждая новая строка, уже в UTF-8, без цветов и значков. item: кто это сказал и где,
-- см. lines.speaker, у строк самой игры его нет. item.source: 'samp' или 'chat', каким путём пришла.
function lines.on(id, fn) listeners[#listeners + 1] = { id = id, fn = fn } end

-- Без цветов {FFFFFF} и значков. От сервера значок приходит кодом :uf23c:, :u1fc0a:, :item1234: или :slot1_2:,
-- а чат мог уже поставить на его место сам символ.
local ICON = { ':u%x%x%x%x+:', ':item%d+:', ':slot%d+_%d+:', '[\240-\244][\128-\191]+', '\238[\128-\191]+', '\239[\128-\163][\128-\191]', '\239\184\143' }
local MONEY = { [':CASH:'] = '$', [':CASHV:'] = 'VC$' } -- значки денег: обычные и Вайс-Сити
local function strip(text)
    text = U.noColors(text):gsub(':CASHV?:', MONEY)
    for _, icon in ipairs(ICON) do text = text:gsub(icon, '') end
    return U.trim(text)
end
function lines.clean(text) return strip(U.utf(text)) end

local function icon(text) -- начинается ли кусок со значка
    for _, one in ipairs(ICON) do if text:find('^%s*' .. one) then return true end end
    return false
end

-- Одни буквы и цифры: по ним узнаём ту же строку, как бы её ни порезали и что бы ни стояло на месте значков.
local function key(text) return (strip(U.lower(text)):gsub('[%s%p]+', ''):gsub('[\194-\207\211-\244][\128-\191]+', '')) end
lines.key = key

local function put(text, color, item)
    last = last + 1
    ring[last % KEEP] = { at = os.time(), text = text }
    if item then
        lines.people = lines.people + 1
        if item.source == 'chat' then lines.aside = lines.aside + 1 end
        lines.last = { nick = item.nick, where = item.where, at = os.time() }
    end
    for _, one in ipairs(listeners) do
        if G.events.alive(one.id) then G.events.guard(one.id, 'строка чата', one.fn, text, color, item) end
    end
end

-- fn(text): строка самой игры или другого скрипта, как её показал чат. Нужно там, где обычным путём она могла не
-- дойти. То, что дошло, приходит сюда ещё раз: сравнивать по lines.key.
local shown = {}
function lines.onShown(id, fn) shown[#shown + 1] = { id = id, fn = fn } end

-- Последние count строк, старые первыми: { at, text }.
function lines.recent(count)
    local list = {}
    for i = math.max(1, last - math.min(count, KEEP) + 1), last do list[#list + 1] = ring[i % KEEP] end
    return list
end

------------------------------------------------------------------ кто это сказал

-- Эти строки пишет сама игра, а не человек.
local SYSTEM = { 'информаци', 'ошибк', 'подсказк', 'розыск', 'объявлени', 'реклам', 'новост', 'аукцион', 'лотере' }
local HEAD = 240 -- байт до ника: тег, отдел и длинная должность

local function has(text, word) return text:find(word, 1, true) ~= nil end

-- Откуда сообщение: вид для настроек (say, radio, sms, other) и подпись.
local function channel(head, tail, tag)
    if has(tail, 'говорит') then return 'say', 'рядом' end
    if has(tail, 'крич') then return 'say', 'рядом, крик' end
    if has(tail, 'шеп') then return 'say', 'рядом, шёпотом' end
    if head:find('^%s*%(%(') and not tag then return 'say', 'рядом, НРП' end
    if tag == 'r' or tag == 'р' or tag == 'f' or tag == 'ф' or has(head, 'рация') then return 'radio', 'рация' end
    if tag == 'd' or tag == 'д' or has(head, 'департамент') then return 'radio', 'департамент' end
    if has(head, 'vip') or has(head, 'вип') or has(head, 'premium') then return 'other', 'VIP чат' end
    if has(head, 'семь') or has(head, 'family') or has(head, 'фам') then return 'other', 'семья' end
    if has(head, 'админ') then return 'other', 'администратор' end
    return 'other', 'чат'
end

-- Разбор строки чата. Ответ nil, если это не чьи-то слова, иначе
-- { nick, id, kind, where, rank, text, direct }: direct значит, что написали лично тебе.
function lines.speaker(line)
    local low = U.lower(line)

    -- смс и звонки: они всегда тебе
    local sms = low:find('^%p*%s*sms') or low:find('^%p*%s*смс')
    local call = has(low, 'вам звонит') or has(low, 'входящий звонок')
    if sms or call then
        if has(low, 'получател') or has(low, 'отправлен') then return end -- это твоё смс
        local nick, id = line:match('([%w_]+_[%w_]+)%[(%d+)%]')
        nick = nick or line:match('%f[%w]%u%l+_%u%a+')
        local text = sms and U.trim((line:gsub('^%p*%s*[^%s%p]+%p*%s*', '', 1))) or line
        return { nick = nick or 'Неизвестный', id = tonumber(id), kind = 'sms', where = sms and 'СМС' or 'звонок', text = text, direct = true }
    end

    -- «Хоппер, подойди», - сказал Nick_Name[12], улыбнувшись
    local said, nick, id = line:match('^(.-)%s*%-%s*сказал%S*%s+([%w_]+)%[(%d+)%]')
    if said and said ~= '' then return { nick = nick, id = tonumber(id), kind = 'say', where = 'рядом', text = said } end

    -- всё остальное: [R] Должность Nick_Name[12]: текст
    local from, to
    from, to, nick, id = line:find('([%w_]+)%[(%d+)%]')
    if not from or from > HEAD then return end
    local tail, body = line:sub(to + 1):match('^([^:]*):%s*(.+)$')
    if not tail or #tail > 60 then return end
    local head = line:sub(1, from - 1)
    local headLow, tailLow = U.lower(head), U.lower(tail)
    local tag = headLow:match('^%s*%[([^%]]+)%]')
    local kind, where = channel(headLow, tailLow, tag)
    -- в рации «розыск» это отдел в должности, а не строка игры
    if kind ~= 'radio' then for _, word in ipairs(SYSTEM) do if has(headLow, word) then return end end end
    if headLow:find(':%s') and not headLow:find('%d:%d') then return end -- до ника уже был чей-то текст

    local rank = U.trim((head:gsub('%b[]', ''):gsub('[%(%){}]', '')))
    if kind ~= 'radio' then rank = '' end
    return {
        nick = nick, id = tonumber(id), kind = kind, where = where, rank = rank, text = body,
        direct = has(tailLow, 'вам') or has(tailLow, 'для вас') or nil,
    }
end

---------------------------------------------------------- обычный путь: событие SA-MP

-- Что пришло обычным путём за последние секунды: { said, tick, used }. heard ищет по всей строке, spoke по нику.
-- used: чат эту строку уже разобрал.
local heard, spoke, swept = {}, {}, 0
local FRESH, SAME = 5000, 1000 -- мс: сколько это помним, и за сколько другой скрипт успеет написать строку по-своему

local function remember(id, item, now)
    if math.abs(now - swept) > 4 * FRESH then
        for known, one in pairs(heard) do if now - one.tick > FRESH then heard[known] = nil end end
        for nick, list in pairs(spoke) do if now - list[#list].tick > FRESH then spoke[nick] = nil end end
        swept = now
    end
    if not item then return end
    local list, one = spoke[item.nick] or {}, { said = key(item.text), tick = now }
    list[#list + 1] = one
    heard[id], spoke[item.nick] = one, list
end

-- Приходила ли уже обычным путём строка, которую разобрал чат: слово в слово.
local function came(line)
    local one = heard[line.id]
    if not one or math.abs(line.tick - one.tick) > FRESH then return false end
    one.used = true
    return true
end

-- Другой скрипт мог забрать строку уже после нас и тут же написать её по-своему. Тогда в чате её самой нет,
-- зато есть почти те же слова того же человека в ту же секунду.
local function rewritten(line)
    local said = key(line.item.text)
    for _, one in ipairs(spoke[line.item.nick] or {}) do
        if not one.used and math.abs(line.tick - one.tick) < SAME then
            local short, long = said, one.said
            if #short > #long then short, long = long, short end
            if #short * 2 >= #long and long:find(short, 1, true) then
                one.used = true
                return true
            end
        end
    end
    return false
end

local function fromServer(color, raw)
    local text = lines.clean(raw)
    if text == '' then return end
    local now, item = win.ticks(), lines.speaker(text)
    if item then
        item.source = 'samp'
        if item.where == 'чат' and icon(U.noColors(raw)) then item.where = 'VIP чат' end -- вместо слова VIP там теперь значок
    end
    remember(key(text), item, now)
    put(text, color, item)
end

G.events.samp(nil, 'onServerMessage', fromServer)
G.events.samp(nil, 'onChatMessage', function(id, text)
    if type(id) == 'number' and type(text) == 'string' and sampIsPlayerConnected(id) then
        fromServer(-1, ('%s[%d]: %s'):format(sampGetPlayerNickname(id), id, text))
    end
end)

------------------------------------------------------------- второй путь: сам чат

-- Чат держит строки в UTF-8 или в кодировке игры. Обрезанный кусок может кончаться половиной буквы.
local function readable(text)
    local rest = text:gsub('[\194-\223][\128-\191]', ''):gsub('[\224-\239][\128-\191][\128-\191]', '')
        :gsub('[\240-\244][\128-\191][\128-\191][\128-\191]', '')
    if not rest:find('[\128-\255]') then return text end
    if #text >= 500 and #rest:gsub('[%z\1-\127]+', '') <= 3 then return (text:gsub('[\192-\255][\128-\191]*$', '')) end
    return U.utf(text)
end

local function radio(text) return text:find('^%s*%[%a%]') or text:find('^%s*%[[\208\209][\128-\191]%]') end -- [R], [D]
local function capital(text) return text:find('^[%u%[_=]') or text:find('^\208[\129\134\135\144-\175]') end -- большая буква, рамка из ____

-- Начинается ли с куска text новая строка, если до него уже набралось done. gap: прошлый кусок был пустой, так
-- выглядит место сразу за значком VIP. near: лежал в памяти чата сразу за прошлым куском.
local function opens(done, text, gap, near)
    if text:find('^%s*%[%d%d:%d%d') or radio(text) then return true end -- время, [R]
    done = done:find('%s$') and strip(done) .. ' ' or strip(done)
    if not done:gsub('%b[]', ''):find('%S') then return false end -- пока одни теги: [R] [HRB | Маверик]
    if text:find('^%[%d+%]') and done:find('[%w_]$') then return false end -- ник отдельно, его ID отдельно
    if text:find('^%s*%[[^%[%]]+%]') then return true end         -- [Ошибка] ...
    if icon(text) then return not done:find('[%w_]%[%d+%][^:]*:?%s*$') end -- значок VIP, а сразу после ника это уровень
    local said = done:find('[%w_]%[%d+%][^:]*:%s*%S') ~= nil      -- кто говорит, известно, и слова уже пошли
    if text:find('^%s*[%w_]+%[%d+%]') or text:find('^%s*%u%w*_%u[%w_]*%s*$') then
        return said or not radio(done) and (gap or text:find('^%s') ~= nil or not done:find('%s$'))
    end
    if near or done:find('%s$') then return false end
    if said then return not text:find('^[%s%)%.,!%?:;]') end
    -- строки самой игры, несколько подряд в одну миллисекунду. Nick и _Name рядом: это одно слово
    return capital(text) ~= nil and not (done:find('[%a_]$') and text:find('^[%a_]'))
end

-- Куски -> строки. Чат разбирает строку слева направо за один заход и не говорит, где она кончилась, поэтому
-- смотрим, похож ли кусок на начало следующей.
local function join(pieces)
    local list, line, before, blank = {}, nil, nil, false
    for _, piece in ipairs(pieces) do
        local text = readable(piece.text)
        local gap = before and piece.at - before.at - before.size
        local near = gap ~= nil and gap >= 6 and gap <= 64
        if not line or piece.tick ~= before.tick and not near or opens(line.text, text, blank, near) then
            line = { text = text:gsub('^%s*%[%d%d:%d%d:?%d*%]%s*', ''), tick = piece.tick }
            list[#list + 1] = line
        else
            line.text = line.text .. text
        end
        before, blank = piece, not text:find('%S')
    end
    return list
end

local known, order, turn = {}, {}, 0 -- какие строки чат уже разбирал: key -> когда
local REMEMBER, BURST = 600, 20

-- Без анти-АФК свёрнутая игра спит, а когда проснётся, весь чат за это время приходит разом.
local SLEEP = 3 -- сек без единого кадра
local before, woke = nil, -10
function lines.slept()
    local now = os.clock()
    return before ~= nil and now - before > SLEEP or now - woke < 1
end

local function note(id, now)
    if not known[id] then
        turn = turn % REMEMBER + 1
        if order[turn] then known[order[turn]] = nil end
        order[turn] = id
    end
    known[id] = now
end

-- Строки самой игры и смс приходят обычным путём, а здесь ловим только чужие слова.
local told = false
local function fromChat(line, quiet)
    local item = line.item
    if not item or not item.id or item.direct or line.came or rewritten(line) then return end
    item.source, item.old = 'chat', quiet or nil
    if not told then
        told = true
        U.log(('чат: строка из канала «%s» до события SA-MP не дошла, такие беру прямо из чата'):format(item.where))
    end
    put(line.text, -1, item)
end

local function take(list, now)
    local count, familiar, people, till = 0, 0, 0, 0
    for _, line in ipairs(list) do
        line.text = strip(line.text)
        line.id = key(line.text)
        if line.id ~= '' and line.text:sub(1, 12) ~= '[GomezTools]' then
            count = count + 1
            list[count] = line
            line.item = lines.speaker(line.text)
            line.came = line.item ~= nil and came(line)
            local at = known[line.id]
            if at then
                familiar, till = familiar + 1, count
                if line.item then people = people + 1 end
                line.again = now - at < 1
            end
        end
    end
    -- Чат может перебрать заново всё, что в нём лежит, например если поменяли размер букв. Тогда разом приходит
    -- много знакомых строк подряд, и новое среди них только то, что стоит после последней знакомой.
    local over = familiar >= 3 and (people >= 2 or familiar >= till * 0.8) and till or 0
    for i = 1, count do
        local line = list[i]
        note(line.id, now)
        if i > over and not line.again then
            if line.item then
                fromChat(line, over == 0 and count > BURST and not lines.slept())
            else
                for _, one in ipairs(shown) do
                    if G.events.alive(one.id) then G.events.guard(one.id, 'строка в чате', one.fn, line.text) end
                end
            end
        end
    end
end

-- Правка в чате нужна и тогда, когда плашки выключены: через неё слышно рацию.
local held, tries, nextTry = false, 0, 0
local function hold(now)
    nextTry = now + 2
    if not native.chatModule() then return end
    if not native.patched then
        local config = G.theme.config
        if config.plates or config.platesFell or tries >= 3 then return end -- первыми её ставят плашки, у них и проба
        tries = tries + 1
        G.plates.trial()
    end
    held = native.hold('lines')
end

-- Запасной путь, если правка в новый чат не встала: что нового лежит в чате SA-MP.
local seen
local function peek(now)
    local list, newest = {}, nil
    for i = 99, 80, -1 do
        local text, prefix = sampGetChatString(i)
        if type(text) ~= 'string' or text == '' then break end
        if type(prefix) == 'string' and prefix ~= '' then text = prefix .. ': ' .. text end
        if text == seen then break end
        newest = newest or text
        table.insert(list, 1, { text = U.utf(text), tick = win.ticks() })
    end
    if not newest then return end
    local first = seen == nil
    seen = newest
    if not first then take(list, now) end
end

local nextPeek = 0
G.events.tick(function(now)
    if before and now - before > SLEEP then woke = now end
    before = now
    if not held and now >= nextTry then hold(now) end
    if native.patched then
        local pieces = native.heard()
        if pieces then take(join(pieces), now) end
    elseif sampGetChatString and now >= nextPeek and G.account.online then
        nextPeek = now + 0.2
        peek(now)
    end
end)

-- Слышно ли сам чат, а не только событие SA-MP. Для меню.
function lines.direct() return native.patched end

return lines
