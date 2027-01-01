-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Блок «Заработок»: журнал денег. Сервер присылает сумму на руках при каждой перемене, а за что она поменялась,
-- пишет в чат. Здесь одно сводим с другим: перемена ждёт пару секунд строку, которая её объяснит.
--   /gomez money            открыть вкладку
--   /gomez money stats      итог дня в чат
--   /gomez money reset      обнулить сегодняшний счётчик
-- Банк виден только по чату: переводы, банковский чек раз в полчаса и окно статистики.
local G = ...
local U, E, account, lines = G.util, G.events, G.account, G.lines
local floor, abs, max, min = math.floor, math.abs, math.max, math.min

-- count: что считать, 'all' каждую перемену денег на руках или 'earn' только заработок, см. stats.lua.
-- goal: цель на день и save: накопить, обе в миллионах. taught: чему научили кнопкой «Назвать».
-- report: итог дня в Телеграм, look: карточкой ('card') или текстом, live и cards: карточка «Сегодня», см. card.lua.
-- check: сумма в банковском чеке уже вместе с прибавкой ('after') или ещё без неё ('before'), узнаём сами.
local cfg = G.store.section('money', { count = 'all', own = true, small = 1000, hud = 'net', goal = 0, save = 0,
    report = true, reported = '', look = 'card', live = true, cards = {}, drawn = false, keep = 'year', taught = {}, imported = false, check = '' })
cfg.bank = nil -- настройка из 1.11, вместо неё count
local M = { cfg = cfg, title = 'Заработок', about = 'Журнал денег: откуда пришли, куда ушли и сколько в час', interval = 0.1 }

M.names = G.load('money/words') -- виды операций и разбор строк
M.book = G.load('money/book')   -- журнал на диске
local words, book = M.names, M.book

local WAIT = 2.5   -- сек: столько ждём строку, которая объяснит перемену
local NEAR = 1.2   -- сек: насколько близко должна быть строка без суммы
local HOLD = 6     -- сек: столько помним строки сервера
local AGAIN = 120  -- сек: такая же операция подряд пишется в ту же строку журнала
local ZERO = 10    -- сек: ноль сразу после входа может быть временным
local DAYS = { quarter = 92, year = 366 }

local cur          -- { book, fresh, zero, since } кто сейчас в игре. fresh: первой суммы после входа ещё не было, since: когда был до этого
local early        -- сумма, которая пришла раньше, чем стало известно, кто в игре
local pending = {} -- перемены, которые ждут объяснения
local heard = {}   -- последние строки сервера
local tip          -- последняя примета, которая бывает раньше денег: колонка на заправке
local missed = {}  -- строки про твои деньги, а на руках ничего не поменялось: видимо, платил со счёта
local seq = 0      -- порядковый номер события: когда игра спала, время у всех одно, а порядок верный

function M.current() return cur and cur.book end
function M.cash() return cur and not cur.fresh and cur.book.cash or nil end

----------------------------------------------------------------------- кто в игре

local function plain(nick) return (tostring(nick or ''):gsub('^%[%d+%]', '')) end -- на Vice City перед ником номер сервера

local spawned -- когда вышли в игру: имени сервера ждём не вечно
local function who()
    local nick = plain(account.nick)
    if not nick:find('^%a%w*_%a[%w_]*$') then return end -- до входа вместо ника бывают цифры и адрес
    local server = account.server ~= '' and account.server or account.knownServer() or ''
    if server == '' or server:find('^Server') then
        if os.clock() - (spawned or os.clock()) < 30 then return end
        server = '?' .. tostring(account.address)
    end
    return nick, server
end

local function boot() return floor(os.time() - os.clock() + 0.5) end -- когда запустили игру: у каждого запуска своё

-- Свой ли это аккаунт: перевод ему не заработок и не трата.
local function mine(nick)
    if not nick or not cur then return false end
    for _, one in pairs(book.books) do if one ~= cur.book and one.nick == plain(nick) then return true end end
    return false
end

------------------------------------------------------------------------- журнал

local function money(value, vc) return U.dots(value) .. (vc and ' VC$' or '$') end
function M.sum(value, vc) return (value > 0 and '+' or '') .. money(value, vc) end

-- «Назвать»: такую же строку в следующий раз узнаём сами.
local function lesson(text, sum) return text and cfg.taught[words.shape(text) .. (sum > 0 and '|+' or '|-')] end

local check -- банковский чек, который сейчас читаем
local shown -- что сейчас написано в HUD
local function refresh() shown = nil end

-- Сколько лежит на счёте, помним сами: сервер говорит это только в банковском чеке и в статистике. Ушло больше, чем мы
-- знали, значит знали неточно (known), и до следующего чека разницу не считаем.
local function pocket(one, place, sum)
    if not one[place] then return end
    if one[place] + sum < 0 then one.known = nil end
    one[place] = max(0, one[place] + sum)
end

-- Операция понятна: в журнал. Мелочь и повторы не плодят строк, а складываются с такой же.
local function commit(op)
    local one, now = op.book, op.t
    op.book, op.seq, op.at = nil, nil, nil
    op.n = op.n or 1
    local learned = lesson(op.near, op.sum)
    if learned then op.kind, op.title = learned.kind, learned.title end
    if op.who and mine(op.who) then op.own = true end
    op.who = nil

    -- откуда сняли и куда положили
    if op.kind == 'bank' and not op.acc and op.near then
        pocket(one, select(3, words.bank(op.near, op.sum)), -op.sum)
    elseif op.acc and op.kind ~= 'payday' and not op.found then
        pocket(one, op.place or 'bank', op.sum)
    end
    op.place, op.found = nil, nil

    local tiny = abs(op.sum) < cfg.small and op.kind ~= 'away'
    local same = op.kind ~= 'away' and book.recent(one, now - (tiny and 3600 or AGAIN), function(old)
        if old.skip or old.named or (old.sum > 0) ~= (op.sum > 0) or book.day(old.t) ~= book.day(now) then return false end
        if tiny then return old.kind == 'small' end
        if op.kind == 'other' and not op.near then return false end -- неизвестно что с неизвестно чем не складываем
        return old.kind == op.kind and old.title == op.title and old.detail == op.detail and (old.near or '') == (op.near or '') and not old.acc == not op.acc
    end)
    if same then
        book.change(one, same, { sum = same.sum + op.sum, n = (same.n or 1) + 1, cash = op.cash, t = now })
    else
        if tiny then op.kind, op.title, op.detail, op.near = 'small', 'Мелочь', '', nil end
        book.add(one, op)
    end
    refresh()
end

-- Строка сервера, разобранная по мере надобности.
local function sumsOf(line)
    line.sums = line.sums or words.amounts(line.text, line.src == 'chat')
    return line.sums
end

local function use(line)
    line.used = true
    if line.twin then line.twin.used = true end
end

-- Строку слышно двумя путями. Нашли вторую такую же: дальше они одно целое.
local function pair(line)
    for _, other in ipairs(heard) do
        if other ~= line and not other.twin and other.src ~= line.src and other.key == line.key then
            line.twin, other.twin = other, line
            line.used = other.used
            return
        end
    end
end

-- Точно ли строка про эту перемену: сумма до доллара и знак.
local function fits(op, line)
    if line.used then return false end
    local sum = abs(op.sum)
    if line.found then
        if (line.found.sign > 0) ~= (op.sum > 0) then return false end
        for _, one in ipairs(line.found.sums) do if one.value == sum then return true end end
        return false
    end
    for _, one in ipairs(sumsOf(line)) do if one.value == sum then return true end end
    return false
end

local function short(text) return U.cut(words.bare(text), 110) end

local newOp

-- Строка перед этой, в которой сервер написал подробности: что именно сдал в ломбард.
local function partOf(line, id)
    for i = #heard, 1, -1 do
        local other = heard[i]
        if other.seq < line.seq and other.part and other.part.id == id and not other.used then
            if not other.part.many then use(other) end
            return other.part
        end
    end
end

-- Объяснить операцию строкой. exact: сумма в ней та же самая.
local function explain(op, line, exact)
    use(line)
    op.near = short(line.text)
    local found = line.found
    if found and found.salary and check then check.paid = true end -- зарплату выдали наличными
    if found and (exact or found.fee) then
        local part = found.part and partOf(line, found.part) or found
        op.kind, op.title, op.detail, op.who, op.near = found.kind, part.title, part.detail, found.who, nil
        return commit(op)
    end
    local kind, title = words.guess(line.text, op.sum)
    if kind and (exact or #sumsOf(line) == 0 and words.mine(line.text)) then -- другая сумма в строке: она не про это
        op.kind, op.title, op.detail = kind, title or words.kind(kind).name, op.near
    elseif exact then
        op.detail = op.near -- строка про эти самые деньги, просто такого вида у нас нет: «Вам начислено $9.151»
    end
    if op.kind ~= 'bank' or op.acc then return commit(op) end
    local name, fee, place = words.bank(line.text, op.sum)
    op.title = name
    commit(op)
    if fee and exact then -- на руки пришло всё, значит комиссию взяли с самого счёта
        commit(newOp(-fee, { kind = 'tax', title = 'Комиссия банка', detail = U.lower(name), acc = true, place = place }))
    end
end

-- Одна сумма на несколько строк сразу: сервер прислал итог после трёх продаж подряд.
local function split(op)
    local list = {}
    for _, line in ipairs(heard) do
        if not line.used and line.found and not line.found.salary and line.found.amount and line.src == 'samp' then list[#list + 1] = line end
    end
    for from = 1, #list do
        local total = 0
        for till = from, math.min(#list, from + 11) do
            total = total + list[till].found.amount * list[till].found.sign
            if till > from and total == op.sum then
                local cash = op.cash and op.cash - op.sum
                for i = from, till do
                    local found = list[i].found
                    local part = found.amount * found.sign
                    cash = cash and cash + part
                    explain({ book = op.book, t = op.t, sum = part, cash = cash, slept = op.slept, kind = 'other', title = '', detail = '' }, list[i], true)
                end
                return true
            end
        end
    end
end

-- Награда и надбавка к ней: две суммы, а деньги пришли одной. Складываем только то, что сошлось до доллара.
local function together(op)
    local sum = abs(op.sum)
    for _, src in ipairs { 'samp', 'chat' } do
        local list = {}
        for _, line in ipairs(heard) do
            if line.src == src and not line.used and not line.found and (abs(line.at - op.at) <= NEAR and not op.slept or abs(line.seq - op.seq) <= 3)
                and not words.noise(line.text) then
                if words.mine(line.text) and words.bonus(line.text, sum) then return explain(op, line, true) or true end
                for _, one in ipairs(sumsOf(line)) do list[#list + 1] = { line = line, value = one.value } end
            end
        end
        for i = 1, #list do
            for j = i + 1, #list do
                local a, b = list[i].line, list[j].line
                if list[i].value + list[j].value == sum and (words.mine(a.text) or words.mine(b.text)) then
                    use(b)
                    explain(op, words.guess(a.text) and a or words.guess(b.text) and b or a, true)
                    use(a)
                    return true
                end
            end
        end
    end
end

-- Суммы никто не назвал, но по строке и так ясно, за что деньги: реклама в VIP-чате, мастерская, колонка на заправке.
local function byCue(op)
    local best, bestFar, sale, percent
    for _, line in ipairs(heard) do
        local far, one = abs(line.at - op.at), line.cue
        if op.slept and abs(line.seq - op.seq) <= 3 or not op.slept and far <= NEAR then
            if one and not one.before and (not line.used or one.many) and (one.sign > 0) == (op.sum > 0) and (not best or far < bestFar) then
                best, bestFar = line, far
            end
            if not line.used and op.sum < 0 and not sale then
                percent = words.discount(line.text, op.sum)
                sale = percent and line
            end
        end
    end
    if not best and tip and not tip.used and (tip.cue.sign > 0) == (op.sum > 0) and op.at - tip.at <= tip.cue.before and tip.seq < op.seq then best = tip end
    if not best and not sale then return false end
    if best then use(best) end
    if sale then use(sale) end
    local one = best and best.cue or { kind = 'buy', title = 'Покупка' }
    op.kind, op.title, op.detail = one.kind, one.title, sale and ('скидка семьи %d%%'):format(percent) or one.detail
    commit(op)
    return true
end

-- Из суммы в строке могли ещё вычесть комиссию.
local function afterFee(op, line)
    local found = line.found
    if not found or not found.amount or (found.sign > 0) ~= (op.sum > 0) then return false end
    local part = abs(op.sum) / found.amount
    return part <= 1 and part >= 0.8 and U.lower(line.text):find('комисси', 1, true) ~= nil
end

-- Точной суммы никто не назвал: берём ближнюю строку сервера. Непохожа на причину: пишем в «Другое».
local function settle(op)
    if split(op) or together(op) or byCue(op) then return end
    local best, bestScore
    for _, line in ipairs(heard) do
        local far, apart = abs(line.at - op.at), abs(line.seq - op.seq)
        local astray = line.cue and (line.cue.sign > 0) ~= (op.sum > 0) -- ясно, что строка про другое
        if not line.used and not astray and (far <= NEAR and not op.slept or apart <= 2) and not words.noise(line.text) then
            local own, sums = words.mine(line.text), #sumsOf(line) > 0
            local score = apart + (line.src == 'chat' and 0.5 or 0)
            if afterFee(op, line) then
                line.found.fee, score = true, score - 100
            elseif own and not sums then
                score = score - (words.guess(line.text) and 20 or 10)
            elseif sums and not own then
                score = score + 10
            end
            local fair = sums and not words.against(line.text, op.sum) or words.tells(line.text, op.sum) -- отказ или трата, а деньги пришли: строка не про них
            if (own or sums) and fair and (not best or score < bestScore) then best, bestScore = line, score end
        end
    end
    if best then explain(op, best) else commit(op) end
end

function newOp(sum, fields)
    local op = { book = cur.book, t = os.time(), at = os.clock(), seq = seq, sum = sum, kind = 'other', title = 'Другое', detail = '',
        slept = lines.slept() or nil }
    for name, value in pairs(fields or {}) do op[name] = value end
    return op
end

----------------------------------------------------------------- деньги на руках

local function change(sum, cash)
    seq = seq + 1
    local op = newOp(sum, { cash = cash })
    for _, src in ipairs { 'samp', 'chat' } do
        for i = #heard, 1, -1 do
            if heard[i].src == src and fits(op, heard[i]) then return explain(op, heard[i], true) end
        end
    end
    pending[#pending + 1] = op
    refresh()
end

-- Первая сумма после входа: сравниваем с той, что была в прошлый раз.
local function baseline(value)
    local one, since = cur.book, cur.since
    local before = one.cash
    cur.fresh, cur.zero = nil, nil
    one.cash = value
    if before and before ~= value then
        commit(newOp(value - before, { kind = 'away', title = 'Без тулса', cash = value,
            detail = since and ('изменилось с %s'):format(os.date('%d.%m %H:%M', since)) or 'изменилось, пока тебя не было' }))
    end
    book.touch(one)
    refresh()
end

local function arrive(value)
    if not cur then early = value return end
    if cur.fresh then
        if value == 0 and (cur.book.cash or 0) > 0 then cur.zero = os.clock() return end
        return baseline(value)
    end
    local before = cur.book.cash
    cur.book.cash = value
    if before and before ~= value then change(value - before, value) else book.touch(cur.book) end
end

-- Пакет страницы: window.executeEvent('event.player.updateMoney', `[6493172886]`);
E.on('money', 'onReceivePacket', function(id, bs)
    if id ~= 220 then return end
    raknetBitStreamResetReadPointer(bs)
    if raknetBitStreamGetNumberOfUnreadBits(bs) >= 80 then
        raknetBitStreamReadInt8(bs)
        if raknetBitStreamReadInt8(bs) == 17 then
            raknetBitStreamReadInt32(bs)
            local length, packed = raknetBitStreamReadInt16(bs), raknetBitStreamReadInt8(bs)
            -- Текст длиннее 64 знаков сервер сжимает (packed), и байтов в пакете меньше, чем length. У денег так с 10 миллиардов
            -- на руках. Сверять с length можно только несжатый, за границей сжатого следит сам DecodeString.
            if length > 40 and length < 220 and floor(raknetBitStreamGetNumberOfUnreadBits(bs) / 8) >= (packed ~= 0 and 3 or length) then
                local text = packed ~= 0 and raknetBitStreamDecodeString(bs, length + packed) or packed == 0 and raknetBitStreamReadString(bs, length)
                local value = text and text:match("executeEvent%('event%.player%.updateMoney',[^%d%-]*(%d+)")
                if value then arrive(tonumber(value)) end
            end
        end
    end
    raknetBitStreamResetReadPointer(bs)
end)

---------------------------------------------------------------------- строки чата

-- Мимо наличных: переводы на счёт. Строку слышно двумя путями, поэтому считаем каждый путь отдельно и берём больший.
local asides = {}
local function aside(line)
    local found = line.found
    local id = ('%s%d %s %s'):format(found.kind, found.sign, tostring(found.amount), tostring(found.who))
    local one = asides[id]
    if not one or line.at - one.at > 10 then one = { samp = 0, chat = 0, done = 0 } asides[id] = one end
    one.at = line.at
    one[line.src] = one[line.src] + 1
    if max(one.samp, one.chat) <= one.done or not found.amount then return end
    one.done = one.done + 1
    commit(newOp(found.amount * found.sign, { kind = found.kind, title = found.title, detail = found.detail, who = found.who, acc = true }))
end

-- Банковский чек: зарплата, депозит и сколько всего. Строки идут подряд, ждём, пока кончатся.
local unseen
local function payday()
    local one = check
    check = nil
    if not cur or not one then return end
    if one.paid then one.bankPlus = nil else one.bankPlus = one.bankPlus or one.salary end -- выдали наличными: операция уже есть
    local salary, interest = one.bankPlus or 0, one.depositPlus or 0
    if salary + interest > 0 then
        local parts = {}
        if salary > 0 then parts[#parts + 1] = 'зарплата ' .. money(salary, cur.book.vc) end
        if interest > 0 then parts[#parts + 1] = 'депозит ' .. money(interest, cur.book.vc) end
        commit(newOp(salary + interest, { kind = 'payday', title = 'PayDay', detail = table.concat(parts, ', '), acc = true }))
    end
    unseen(one)
    cur.book.seen = os.time()
    book.touch(cur.book)
    refresh()
end

-- Строка с суммой так и не пригодилась.
function M.miss(line)
    if line.used or line.missed or line.twin and line.twin.missed then return end
    if #sumsOf(line) == 0 or words.noise(line.text) or not (line.found or words.mine(line.text)) then return end
    line.missed = true
    missed[#missed + 1] = line
    if #missed > 12 then table.remove(missed, 1) end
end

-- Какие из этих строк вместе дают ровно столько, на сколько изменился счёт: { { строка, сумма со знаком }, ... } или nil.
-- Сначала пробуем одну, потом две и так до четырёх.
local function paid(list, extra)
    local options = {}
    for i = #list, 1, -1 do
        local found = list[i].found
        local sum = found and found.amount and found.amount * found.sign or not found and sumsOf(list[i])[1].value * (extra > 0 and 1 or -1)
        if sum then options[#options + 1] = { list[i], sum } end
    end
    local function find(from, left, need)
        for i = from, #options do
            if left == 1 then
                if options[i][2] == need then return { options[i] } end
            else
                local rest = find(i + 1, left - 1, need - options[i][2])
                if rest then table.insert(rest, 1, options[i]) return rest end
            end
        end
    end
    for size = 1, min(4, #options) do
        local set = find(1, size, extra)
        if set then return set end
    end
end

-- Сервер назвал, сколько на счёте. Разошлось с тем, что насчитали мы: налог списали сами, перевёл с телефона. В чате об
-- этом не было, но в журнале быть должно.
-- one: { bank, deposit } и прибавка bankPlus, depositPlus, если это чек. Вошла ли она уже в сумму, заранее не известно:
-- смотрим, что сойдётся до доллара, а пока не сошлось, ничего не выдумываем. late: прибавка прошлого чека под вопросом.
function unseen(one)
    local mine = cur.book
    local plus, late = (one.bankPlus or 0) + (one.depositPlus or 0), mine.late or 0
    local before = mine.known and (mine.bank or 0) + (mine.deposit or 0)
    if not one.bank then
        mine.deposit, mine.known = one.deposit or mine.deposit, nil
        return
    end
    mine.bank, mine.deposit = one.bank, one.deposit or mine.deposit
    local extra = before and mine.bank + (mine.deposit or 0) - before
    for _, line in ipairs(heard) do M.miss(line) end
    local lines = missed
    missed = {}
    if extra and cfg.check == '' and plus ~= late then
        cfg.check = extra == plus and 'after' or extra == late and 'before' or ''
    end
    if extra then extra = extra - (cfg.check == 'before' and late or plus) end
    mine.late = nil
    if cfg.check == 'before' then -- прибавка ляжет на счёт сразу после чека
        mine.bank = mine.bank + (one.bankPlus or 0)
        if one.depositPlus then mine.deposit = (mine.deposit or 0) + one.depositPlus end
    elseif cfg.check == '' and plus > 0 then
        mine.late = plus
    end
    mine.known = true
    if extra and extra ~= 0 and cfg.check ~= '' then
        local why = paid(lines, extra)
        for _, one in ipairs(why or {}) do explain(newOp(one[2], { acc = true, found = true }), one[1], true) end
        if not why then
            local fields = { detail = 'изменился счёт в банке, в чате причины нет', acc = true, found = true }
            if (mine.seen or 0) < (mine.login and mine.login.at or 0) then -- прошлый раз счёт видели ещё до этого входа
                fields.kind, fields.title, fields.detail = 'away', 'Без тулса', 'счёт в банке изменился, пока тебя не было'
            elseif extra > 0 and extra <= plus * 1.1 then -- PayDay с каждым часом чуть больше, чем в чеке, или прошлый чек не видели
                fields.kind, fields.title, fields.detail = 'payday', 'Доплата к PayDay', 'пришла на счёт, в чате о ней ничего'
            end
            commit(newOp(extra, fields))
        end
    end
end

local function bankLine(line)
    local list = words.check(line.text)
    if not list then return false end
    for _, found in ipairs(list) do
        if found.vc == nil or found.vc == (cur.book.vc or false) then
            check = check or {}
            check.at = line.at
            if found.field == 'salary' then
                check.salary = found.value
                line.found = { kind = 'payday', sign = 1, title = 'PayDay', detail = 'зарплата наличными', amount = found.value, sums = { { value = found.value } }, salary = true }
            else
                check[found.field], check[found.field .. 'Plus'] = found.value, found.plus
            end
        end
    end
    if not line.found then line.used = true end
    return true
end

-- advert: это твоё объявление в VIP-чате, суммы в нём твои слова, а не деньги.
local function hear(text, src, advert)
    if not cur or text == '' then return end
    seq = seq + 1
    local now = os.clock()
    local line = { seq = seq, at = now, text = text, src = src, key = lines.key(text), cue = advert or words.cue(text), part = not advert and words.part(text) or nil }
    if line.cue and line.cue.who and line.cue.who ~= cur.book.nick then line.cue = nil end
    if line.cue and line.cue.before then tip = line end
    if advert then line.sums = {} end
    while heard[1] and (now - heard[1].at > HOLD or #heard >= 60) do M.miss(table.remove(heard, 1)) end
    heard[#heard + 1] = line
    pair(line)
    if advert or not text:find('%d') then return end
    if not bankLine(line) then
        line.found = words.read(text, src == 'chat')
        if line.found and line.found.acc then
            line.used = true
            return aside(line)
        end
    end
    if line.used then return end -- та же строка, только другим путём, а операция по ней уже есть
    for i, op in ipairs(pending) do
        if fits(op, line) then
            table.remove(pending, i)
            return explain(op, line, true)
        end
    end
end

lines.on('money', function(text, _, item)
    if not item then return hear(text, 'samp') end
    local advert = cur and item.nick == cur.book.nick and words.advert(item.text)
    if advert then hear(item.text, 'samp', advert) end
end)
lines.onShown('money', function(text) hear(text, 'chat') end)

-- Окно статистики /stats открыли сами: заодно узнаём про банк.
E.samp('money', 'onShowDialog', function(_, _, _, _, _, text)
    if not cur or type(text) ~= 'string' or #text > 8000 then return end
    local clean = lines.clean(text:gsub('\t', ' '):gsub('\n', '\1')):gsub('\1', '\n')
    local found = clean:find('в банке', 1, true) and words.stats(clean, cur.book.vc)
    if not found or not found.bank then return end
    if not found.deposit and (cur.book.deposit or 0) > 0 then cur.book.known = nil end -- строки про депозит нет: сравнивать не с чем
    unseen(found)
    cur.book.personal = found.personal
    cur.book.seen = os.time()
    book.touch(cur.book)
end)

-------------------------------------------------------------------- вход и выход

local first = true -- первый взгляд после загрузки скрипта

local function open(nick, server)
    local one = book.open(nick, server)
    local last, now = one.last, os.time()
    -- скрипт перезагрузили посреди игры: сервер сумму заново не пришлёт, но мы её помним
    local reloaded = first and last and abs((last.boot or 0) - boot()) <= 3 and now - (last.at or 0) < 1800
    cur = { book = one, fresh = not (reloaded and one.cash) or nil, since = last and last.at }
    if not reloaded then one.login = { at = now, boot = boot() } end
    if early then
        local value = early
        early = nil
        arrive(value)
    end
    refresh()
end

local function close()
    if not cur then return end
    for _, op in ipairs(pending) do settle(op) end
    pending = {}
    payday()
    if cur.fresh and cur.zero then baseline(0) end
    cur.book.last = { at = os.time(), boot = boot() }
    cur.book.dirty = true
    cur, early, tip, heard, missed = nil, nil, nil, {}, {}
    refresh()
end

account.on('money', 'leave', function()
    local one = M.current()
    close()
    M.card.left(one)
end)
account.on('money', 'spawn', function() spawned = os.clock() end)

-- «Считать» и «Не считать». Когда считаем только заработок, банк, переводы себе и «Без тулса» в него не идут сами по
-- себе: чтобы посчитать, меняем вид.
function M.setCounted(one, op, on)
    local fields = { skip = not on }
    if on and cfg.count == 'earn' then
        fields.own = false
        if op.kind == 'away' or op.kind == 'bank' then fields.kind, fields.named = 'other', true end
    end
    book.change(one, op, fields)
    refresh()
end

-- Итог дня до журнала: считать его заработком или нет.
function M.countOld(one, day, on)
    one.days[day].odd = not on or nil
    book.touch(one)
    refresh()
end

function M.changed() book.touch() refresh() end -- поменяли настройку, от которой зависят итоги
function M.trim() book.trim(DAYS[cfg.keep]) end

-- Вид и имя операции руками. remember: запомнить строку чата и применить ко всем таким же.
function M.rename(one, op, kind, title, remember)
    title = U.trim(title) ~= '' and U.trim(title) or words.kind(kind).name
    local near, plus = op.near, op.sum > 0
    book.change(one, op, { kind = kind, title = title, named = true })
    if remember and near then
        local shape = words.shape(near)
        cfg.taught[shape .. (plus and '|+' or '|-')] = { kind = kind, title = title }
        G.store.save()
        for _, month in pairs(one.months) do
            for _, other in ipairs(month.list) do
                if other ~= op and other.near and not other.named and (other.sum > 0) == plus and words.shape(other.near) == shape then
                    book.change(one, other, { kind = kind, title = title })
                end
            end
        end
    end
    refresh()
end

-- Обнулить сегодняшний счётчик: операции остаются в журнале, но больше не считаются.
function M.reset()
    local one = M.current()
    if not one then return false end
    local today = book.day()
    for _, op in ipairs(book.month(one, today:sub(1, 7)).list) do
        if book.day(op.t) == today and not op.skip then book.change(one, op, { skip = true }) end
    end
    if one.days[today] then one.days[today].old = nil end
    book.touch(one)
    refresh()
    return true
end

M.stats = G.load('money/stats', M)
local stats = M.stats

----------------------------------------------------------------------- строка в HUD

-- Что показывает строка под деньгами: число и подпись. nil: пусть HUD считает сам, как раньше.
function M.line()
    local one = M.current()
    if not one then return end
    local day, waiting, income = stats.period(one, 'day'), 0, 0
    for _, op in ipairs(pending) do waiting, income = waiting + op.sum, income + max(op.sum, 0) end -- причину ещё ищем, а сумму уже видно
    if cfg.hud == 'in' then return day.income + income, 'доход:' end
    if cfg.hud == 'earn' then return day.earned, 'чистыми:' end -- вдруг это банк: ждём причину
    if cfg.hud == 'hour' then return day.hourly and floor(day.hourly) or 0, 'в час:' end
    return day.net + waiting, 'total:'
end

local nextShow = 0
local function show(now)
    if shown and now < nextShow then return end
    nextShow = now + 20 -- «в час» меняется и сам по себе, а в полночь начинается новый день
    local value, label = M.line()
    local text = tostring(value) .. tostring(label)
    if text == shown then return end
    shown = text
    if G.byId.hud and G.byId.hud.setDaily then G.byId.hud.setDaily(value, label) end
end

---------------------------------------------------------------------- перенос старого

-- Старая запись, у которой осталась строка чата: читаем её заново нынешними правилами.
local function again(op)
    local near, whole = op.near, op.detail == op.near -- whole: в строке была эта самая сумма или она узнана по словам
    local found, one = whole and words.read(near), op.kind == 'other' and words.cue(near)
    if found and (found.sign > 0) == (op.sum > 0) and not found.acc then
        op.kind, op.title, op.detail, op.near = found.kind, found.title, found.detail, nil
    elseif one and not one.who and (one.sign > 0) == (op.sum > 0) then
        op.kind, op.title, op.detail, op.near = one.kind, one.title, one.detail, nil
    elseif op.kind == 'other' and words.discount(near, op.sum / (op.n or 1)) then
        op.kind, op.title, op.detail, op.near = 'buy', 'Покупка', ('скидка семьи %d%%'):format(words.discount(near, op.sum / (op.n or 1))), nil
    elseif op.kind == 'other' and words.noise(near) then
        op.near, op.detail = nil, whole and '' or op.detail
    elseif whole and op.kind ~= 'bank' or words.bonus(near, op.sum)
        or op.kind == 'other' and #words.amounts(near) == 0 and words.mine(near) and words.tells(near, op.sum) then
        local kind, title = words.guess(near, op.sum)
        if kind and kind ~= op.kind then op.kind, op.title, op.detail = kind, title or words.kind(kind).name, near end
    end
end

-- Записи из 1.11: «Не узнал, за что» теперь «Другое», а строка без суммы, которая не про деньги, причиной не считается.
function book.fix(op)
    local kind, title, detail, near = op.kind, op.title, op.detail, op.near
    if title == 'Не узнал, за что' then op.title = 'Другое' end
    op.detail = detail:gsub('^|%s*', '')
    op.near = near and near:gsub('^|%s*', '')
    if not op.named and op.near and op.kind == 'other' and op.detail == '' and fits(op, { text = op.near }) then op.detail = op.near end
    if not op.named and op.kind ~= 'other' and op.detail ~= '' and op.detail == op.near and #words.amounts(op.detail) == 0 and not words.tells(op.detail, op.sum) then
        op.kind, op.title, op.detail, op.near = 'other', 'Другое', '', nil
    end
    if not op.named and not op.acc and op.near then again(op) end
    if op.kind == 'bank' and op.title == 'Банк' and op.near and not op.acc then op.title = (words.bank(op.near, op.sum)) end
    return op.kind ~= kind or op.title ~= title or op.detail ~= detail or op.near ~= near
end

-- Сервер старого профиля. Верить надо его имени gilbert_gomez_addams: в поле server бывает и «Server», и чужой.
local function slug(text) return (U.lower(text):gsub('[^%w]+', '_')) end
local function serverOf(name, nick, title)
    if name:find('^.-_%d+%a[%w_]*$') then return 'Vice City' end -- vice_city_16gomez_addams: ник с номером сервера
    local tail = '_' .. nick:lower()
    local id = name:sub(-#tail) == tail and name:sub(1, -#tail - 1) or ''
    if id == '' or id == 'server' or id == 'arizona' then return end
    if slug(title) == id then return title end
    return (id:gsub('_', ' '):gsub('%f[%a]%a', string.upper))
end

-- Старый счётчик HUD помнил только итог дня. Переносим эти итоги один раз.
local function bring()
    if cfg.imported then return end
    local data = U.json.decode(U.fs.read(G.store.folder .. '\\hud\\cef\\daily_money.json') or '')
    local moved, best = 0, nil
    for name, profile in pairs(type(data) == 'table' and type(data.profiles) == 'table' and data.profiles or {}) do
        local days, any = type(profile.history) == 'table' and U.copy(profile.history) or {}, false
        if type(profile.date) == 'string' and tonumber(profile.total) then days[profile.date] = tonumber(profile.total) end
        for day, total in pairs(days) do
            local good = tostring(day):find('^%d%d%d%d%-%d%d%-%d%d$') and tonumber(total) and tonumber(total) ~= 0
            days[day] = good and tonumber(total) or nil
            any = any or good
        end
        local nick = plain(profile.nick)
        local server = any and nick:find('^%a%w*_%a[%w_]*$') and serverOf(tostring(name), nick, tostring(profile.server or ''))
        if server then
            local one = book.open(nick, server)
            for day, total in pairs(days) do
                one.days[day] = one.days[day] or { k = {} }
                one.days[day].old = (one.days[day].old or 0) + total
                moved = moved + 1
            end
            book.markOdd(one)
            book.touch(one)
            local pace = stats.pace(one)
            if not one.vc and (not best or pace > best) then best = pace end
        end
    end
    -- первая цель на день: ближайшее круглое число выше того, что выходит обычно
    if best and best >= 1e6 and cfg.goal == 0 then
        local step = 10 ^ floor(math.log10(best / 1e6))
        for _, k in ipairs { 1, 2, 5, 10 } do if best / 1e6 <= k * step then cfg.goal = k * step break end end
    end
    cfg.imported = true
    G.store.save()
    if moved > 0 then U.log(('заработок: перенёс итоги прошлых дней, всего %d'):format(moved)) end
end

---------------------------------------------------------------------- итог дня в Телеграм

local function hoursText(seconds)
    local minutes = floor(seconds / 60)
    return minutes >= 60 and ('%d ч %02d мин'):format(floor(minutes / 60), minutes % 60) or ('%d мин'):format(minutes)
end
M.hoursText = hoursText

function M.short(value) -- 497908630 -> 498 кк
    local a, text = abs(value), nil
    if a >= 1e9 then text = ('%.2f ккк'):format(a / 1e9)
    elseif a >= 999500 then text = (a < 9.95e6 and '%.1f кк' or '%.0f кк'):format(a / 1e6)
    elseif a >= 1e4 then text = ('%.0f к'):format(a / 1e3)
    else text = U.dots(floor(a + 0.5)) end
    if a >= 1e4 then text = text:gsub('%.', ',') end
    return (value < 0 and '-' or '') .. text
end

-- За один заход: для сообщения «Выкинуло с сервера». Строки таблицы { что, сколько }.
function M.visit(nick, server)
    local one = book.books[book.key(plain(nick), server)]
    if not one or not one.login then return {} end
    local r = stats.period(one, 'login')
    return { { 'Отыграл за заход', hoursText(r.played) }, { 'Заработал за заход', M.sum(r.net, one.vc) } }
end

M.card = G.load('money/card', M) -- итог дня и карточка «Сегодня»

------------------------------------------------------------------------- выгрузка

-- Таблица для Excel: точка с запятой и метка UTF-8, иначе русские буквы он покажет кракозябрами.
function M.export(one, list, name)
    local rows = { 'Дата;Время;Сумма;Валюта;Вид;Что;Подробности;На руках;Раз;Считается' }
    local function cell(text) text = tostring(text or '') return text:find('[;"\n]') and '"' .. text:gsub('"', '""') .. '"' or text end
    for i = #list, 1, -1 do
        local op = list[i]
        rows[#rows + 1] = table.concat({ os.date('%d.%m.%Y', op.t), os.date('%H:%M', op.t), ('%.0f'):format(op.sum), one.vc and 'VC$' or 'SA$',
            cell(words.kind(op.kind).name), cell(op.title), cell(op.detail ~= '' and op.detail or op.near), op.cash and ('%.0f'):format(op.cash) or '',
            op.n or 1, stats.countedOp(op) and 'да' or stats.asideOp(op) and 'на счёт' or 'нет' }, ';')
    end
    local folder = G.win.downloads()
    local path = ('%s\\GomezTools %s %s.csv'):format(folder, one.nick, name)
    if not G.win.writeFile(path, '\239\187\191' .. table.concat(rows, '\r\n') .. '\r\n') then return false, G.win.why() end
    return path
end

----------------------------------------------------------------------------- блок

function M.start()
    -- старый счётчик лежит в папке HUD, а тот при самом первом запуске ещё переносит свои файлы
    local hud = G.byId.hud
    for _ = 1, 100 do if not hud or not hud.running or hud.cfg.moved then break end wait(100) end
    book.load()
    bring()
    M.trim()
    M.ready = true
end

local day = nil
function M.tick(now)
    if not M.ready then return end
    if account.online and account.spawned then
        local nick, server = who()
        if nick and (not cur or cur.book.nick ~= nick or cur.book.server ~= server) then
            close()
            open(nick, server)
        end
        if cur then first = false end
    elseif sampGetGamestate() ~= 3 then
        first = false
    end
    if cur then
        while pending[1] and now - pending[1].at > WAIT do settle(table.remove(pending, 1)) end
        if check and now - check.at > WAIT then payday() end
        if cur.zero and now - cur.zero > ZERO then baseline(0) end
        if cur.book.last == nil or os.time() - cur.book.last.at >= 60 then cur.book.last = { at = os.time(), boot = boot() } cur.book.dirty = true end
    end
    if day ~= book.day() then day = book.day() refresh() book.touch() end
    show(now)
    M.card.tick(now)
    book.flush(now)
end

function M.stop()
    close()
    first = true -- включат снова посреди игры: сумма та же, что была
    book.flush()
    M.ready = false
    if G.byId.hud and G.byId.hud.setDaily then G.byId.hud.setDaily(nil) end
end

-- Итог дня словами: /gomez money stats и старое /gomez huds.
function M.say()
    local one = M.current()
    if not one then return G.chat.say('данные появятся, когда войдёшь в игру.', 'Заработок', 'info') end
    local r = stats.period(one, 'day')
    G.chat.say(('сегодня {FFFFFF}%s{B0B6C0}, пришло %s, ушло %s%s%s'):format(M.sum(r.net, one.vc), money(r.income, one.vc), money(r.spent, one.vc),
        r.earned ~= r.net and ', заработал ' .. M.sum(r.earned, one.vc) or '', r.hourly and ', в час ' .. M.short(r.hourly) or ''), 'Заработок', 'info')
end

function M.sayReset()
    G.chat.say(M.reset() and 'сегодняшний счётчик обнулён, операции остались в журнале.' or 'сначала войди в игру.', 'Заработок', 'info')
end

M.pages = G.load('money/page', M)
M.words = { stats = M.say, reset = M.sayReset }
M.usage = 'stats, reset'
return M
