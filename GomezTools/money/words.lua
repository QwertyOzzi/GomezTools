-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Что пишет Аризона про деньги: разбор строк сервера и виды операций. Сам счёт в init.lua.
-- Строка приходит уже без цветов и значков, а вместо значка денег в ней стоит $ или VC$, см. core\lines.lua.
local G = ...
local U = G.util

local words = {}

-- Виды: имя для файла, название, цвет точки. В таком порядке они стоят в списке выбора.
words.KINDS = {
    { 'shop',     'Лавка',          0x00E5FF },
    { 'trade',    'Обмен',          0xB18CFF },
    { 'transfer', 'Переводы',       0x5AA9FF },
    { 'rent',     'Аренда',         0x7DFF9A },
    { 'payday',   'PayDay',         0xF2C46B },
    { 'faction',  'Фракция',        0x5BBE7A },
    { 'family',   'Семья',          0x4FC3B5 },
    { 'work',     'Работа',         0x9AD1D4 },
    { 'biz',      'Бизнес и дом',   0xD7A5FF },
    { 'sale',     'Продажи',        0x8FD694 },
    { 'buy',      'Покупки',        0xFF8A5C },
    { 'car',      'Транспорт',      0xFF6B9A },
    { 'tax',      'Налоги и счета', 0xD9534F },
    { 'ad',       'Объявления',     0xE0C36A },
    { 'game',     'Игры и казино',  0xFFD166 },
    { 'bank',     'Банк',           0xC4CCD6 },
    { 'other',    'Другое',         0x8B909A },
    -- эти вид выбрать нельзя, их ставит сам счёт
    { 'small',    'Мелочь',         0x6F747E, true },
    { 'away',     'Без тулса',      0xB8A98A, true },
    { 'old',      'До журнала',     0x6F747E, true },
}
words.byId = {}
for _, kind in ipairs(words.KINDS) do words.byId[kind[1]] = { id = kind[1], name = kind[2], color = kind[3], own = kind[4] } end
function words.kind(id) return words.byId[id] or words.byId.other end

------------------------------------------------------------------------- суммы

-- Все суммы строки: { { value, vc, at }, ... }. $95.000.000, $95,000,000, $ 95 000 000, 5000$, VC$1.200.
-- loose: значок денег мог потеряться, тогда годится и просто большое число.
function words.amounts(text, loose)
    local list, from = {}, 1
    while true do
        local start, stop, digits = text:find('(%d[%d%.,]*)', from)
        if not start then break end
        while start and #text:match('^%d+', start) <= 3 do -- пробел внутри числа: за ним всегда ровно три цифры
            local more = text:match('^ (%d%d%d)%f[%D]', stop + 1)
            if not more then break end
            digits, stop = digits .. more, stop + 4
        end
        local before, after = text:sub(math.max(1, start - 4), start - 1), text:sub(stop + 1, stop + 5)
        local sign = before:match('([VS]?[CA]?)%$ ?$') or after:match('^ ?([VS]?[CA]?)%$')
        local value = tonumber((digits:gsub('%D', '')))
        if value and value < 1e15 and (sign or loose and value >= 1000 and not after:find('^%)') ) then
            list[#list + 1] = { value = value, vc = sign == 'VC', at = start }
        end
        from = stop + 1
    end
    return list
end

------------------------------------------------------------------- точные строки

-- Шаблоны на строке маленькими буквами. <who>, <what> и другие имена достаём из самой строки, с её буквами.
local RULES = {}
local function rule(kind, sign, pattern, fill)
    local names = {}
    pattern = pattern:gsub('<(%w+)(%$?)>', function(name, last) -- <who$>: до конца строки
        names[#names + 1] = name
        return last == '' and '()(.-)()' or '()(.+)()$'
    end)
    RULES[#RULES + 1] = { kind = kind, sign = sign, pattern = pattern, names = names, fill = fill }
end

local function fee(low) -- (комиссия 5 процент(а))
    local percent = low:match('комиссия (%d+)')
    return percent and percent ~= '0' and (', комиссия %s%%'):format(percent) or ''
end

-- своя лавка: купили у тебя и скупил ты
rule('shop', 1, '<who> купил у вас <what>, вы получили', function(f, low) return 'Продал ' .. f.what, 'покупатель ' .. f.who .. fee(low) end)
rule('shop', -1, 'вы купили <what> у игрока <who> за', function(f) return 'Скупил ' .. f.what, 'у ' .. f.who end)
-- чужая лавка
rule('shop', 1, 'вы успешно продали <what> торговцу <who>, с продажи получили', function(f, low) return 'Продал ' .. f.what, 'торговцу ' .. f.who .. fee(low) end)
rule('shop', 1, '%[чужая лавка%] <who> купил "<what>" за', function(f) return 'Продал ' .. f.what, 'торговцу ' .. f.who end)
rule('shop', -1, '%[чужая лавка%] <who> продал "<what>" за', function(f) return 'Купил ' .. f.what, 'у ' .. f.who end)
-- транспорт с рук
rule('car', -1, 'вы успешно купили транспорт <what> у игрока <who> за', function(f) return 'Купил ' .. f.what, 'у ' .. f.who end)
rule('car', 1, 'вы продали транспорт <what> игроку <who> за', function(f) return 'Продал ' .. f.what, 'игроку ' .. f.who end)
rule('car', 1, 'вы продали свой транспорт государству за', function() return 'Продал транспорт', 'государству' end)
rule('shop', -1, 'вы успешно купили <what> у <who> за', function(f) return 'Купил ' .. f.what, 'у ' .. f.who end)
-- банковские переводы: приходят на счёт, наличные при этом не меняются
rule('transfer', 1, 'вам поступил перевод на ваш сч.-от жителя <who>%(%d+%)', function(f) return 'Перевод от ' .. f.who, 'пришёл в банк' end)
rule('transfer', -1, 'вы перевели .- игроку <who>%(%d+%) на сч', function(f) return 'Перевёл ' .. f.who, 'со счёта в банке' end)
-- из рук в руки
rule('transfer', -1, 'вы передали %$ ?[%d%.,]+%$? <who$>', function(f) return 'Передал ' .. f.who, 'из рук в руки' end)
rule('transfer', -1, 'вы передали vc%$ ?[%d%.,]+ <who$>', function(f) return 'Передал ' .. f.who, 'из рук в руки' end)
rule('transfer', 1, '<who> передал вам ', function(f) return 'Получил от ' .. f.who, 'из рук в руки' end)
-- аренда
rule('rent', 1, 'вы успешно сдали охранника <what> в аренду на <hours> ч', function(f) return 'Сдал охранника ' .. f.what, ('на %s ч'):format(f.hours) end)
rule('rent', 1, 'вы успешно сдали предмет <what> в аренду на <hours> ч', function(f) return 'Сдал ' .. f.what, ('на %s ч'):format(f.hours) end)
-- магазин, скупщик и всё остальное без ника
for _, start in ipairs { 'вы купили ', 'вы успешно купили ', 'вы приобрели ', 'вы успешно приобрели ' } do
    rule('buy', -1, start .. '<what> за %$', function(f) return 'Купил ' .. f.what, '' end)
    rule('buy', -1, start .. '<what> за vc%$', function(f) return 'Купил ' .. f.what, '' end)
end
for _, start in ipairs { 'вы продали ', 'вы успешно продали ' } do
    rule('sale', 1, start .. '<what> за %$', function(f) return 'Продал ' .. f.what, '' end)
    rule('sale', 1, start .. '<what> за vc%$', function(f) return 'Продал ' .. f.what, '' end)
end
rule('tax', -1, 'вы оплатили все налоги на сумму', function() return 'Оплатил налоги', 'все разом' end)

local ACCOUNT = { ['вам поступил перевод'] = true, ['вы перевели'] = true } -- это всегда мимо наличных

-- Без пометки [Информация] или [Подсказка] и палочки в начале строки.
local function bare(text)
    text = text:gsub('^[%s|]+', ''):gsub('[%s|]+$', '')
    return U.trim((text:gsub('^%[[^%[%]]-%]%s*', '', 1)))
end
words.bare = bare

local function tidy(text) return U.trim((text:gsub('%s+', ' '):gsub('^["«]+', ''):gsub('["»]+$', ''))) end

-- Точно известная строка: { kind, sign, title, detail, amount, acc, tax } или nil.
function words.read(text, loose)
    text = text:gsub('%(а%)', '') -- «передал(а) вам»
    for _, line in ipairs { bare(text), text } do
        local low = U.lower(line)
        for _, item in ipairs(RULES) do
            local found = { low:find('^' .. item.pattern) }
            if found[1] then
                local fields, good = {}, true
                for i, name in ipairs(item.names) do
                    fields[name] = tidy(line:sub(found[3 * i], found[3 * i + 2] - 1))
                    if fields[name] == '' or #fields[name] > 160 then good = false end
                end
                if good then
                    local sums = words.amounts(line, loose)
                    local after = found[2] - 1
                    local sum
                    for _, one in ipairs(sums) do if one.at >= after then sum = sum or one end end -- сумма после шаблона
                    sum = sum or sums[#sums]
                    local title, detail = item.fill(fields, low)
                    local acc = false
                    for start in pairs(ACCOUNT) do if low:find(start, 1, true) == 1 then acc = true end end
                    return { kind = item.kind, sign = item.sign, title = title, detail = detail, who = fields.who, sums = sums,
                        amount = sum and sum.value, vc = sum and sum.vc, acc = acc, tax = item.kind == 'tax' }
                end
            end
        end
        if line == text then break end
    end
end

------------------------------------------------------------------- по словам

-- Строка без точного шаблона: вид по словам. Первое подходящее. Третьим стоит короткое имя операции.
local HINTS = {
    { 'bank', { 'на свой сч', 'на банковский сч', 'с банковского сч', 'со своего сч', 'вы сняли', 'вы положили', 'депозит', 'личный сч', 'личного сч', 'пополнили сч' } },
    { 'tax',  { 'штраф' }, 'Штраф' },
    { 'tax',  { 'налог', 'квартплат', 'коммунал', 'электроэнерг', 'страховк', 'лиценз' } },
    { 'car',  { 'заправ', 'бензин', 'топлив' }, 'Заправка' },
    { 'car',  { 'ремонт', 'почин' }, 'Ремонт' },
    { 'car',  { 'эвакуа', 'штрафстоян' }, 'Эвакуатор' },
    { 'car',  { 'транспорт', 'автомобил', 'автосалон', 'тюнинг', 'номерн' } },
    { 'game', { 'лотере' }, 'Лотерея' },
    { 'game', { 'казино', 'ставк', 'выигр', 'проигр', 'рулет', 'фишк' } },
    { 'rent', { 'аренд' } },
    { 'trade', { 'обмен', 'сделк', 'трейд' }, 'Обмен' },
    { 'ad',   { 'объявлен', 'реклам' }, 'Объявление' },
    { 'family', { 'семь', 'семей' } },
    { 'faction', { 'преми' }, 'Премия' },
    { 'faction', { 'зарплат', 'заработн', 'организаци', 'казн', 'фракц' } },
    { 'biz',  { 'бизнес', 'прибыл', 'касс', 'аукцион', 'видеокарт', 'майнинг', 'ферм', 'btc', 'bitcoin', 'криптовалют' } },
    { 'work', { 'задани', 'квест', 'груз', 'доставк', 'контракт', 'рейс', 'за работу', 'клад' } },
    { 'transfer', { 'передал', 'перев' } },
    { 'shop', { 'лавк', 'прилав' }, 'Лавка' },
    { 'buy',  { 'купил', 'приобрел', 'оплатил', 'заплатил', 'магазин', 'аптеч', 'покупк' } },
}
function words.guess(text)
    local low = U.lower(text)
    for _, hint in ipairs(HINTS) do
        for _, word in ipairs(hint[2]) do
            if low:find(word, 1, true) then return hint[1], hint[3] end
        end
    end
end

-- Советы, ошибки и объявления деньги не объясняют.
local NOISE = { 'подсказк', 'ошибк', 'объявлен', 'реклам', 'новост', 'совет' }
function words.noise(text)
    local tag = U.lower(text):match('^%s*%[([^%]]*)%]')
    for _, word in ipairs(tag and NOISE or {}) do if tag:find(word, 1, true) then return true end end
    return false
end

local function anyOf(text, list)
    local low = ' ' .. U.lower(text):gsub('[%p%s]+', ' ') .. ' '
    for _, word in ipairs(list) do if low:find(word, 1, true) then return true end end
    return false
end

-- Про тебя ли строка: «вы», «вам», «ваш».
local YOU = { ' вы ', ' вам ', ' вас ', ' ваш' }
function words.mine(text) return anyOf(text, YOU) end

-- Отказ денег не объясняет: «Прогресс квеста не засчитан», «У вас недостаточно средств».
local DENIED = { ' не ', ' нет ', ' нельзя ', ' недостаточно ', ' невозможно ', ' отказ', ' отмен', ' запрещ' }

-- В какую сторону идут деньги этого вида, если он ходит только в одну: покупка не приносит, награда не забирает.
local WAY = { buy = -1, tax = -1, ad = -1, sale = 1, work = 1, payday = 1 }

-- Может ли строка без суммы объяснить перемену: вид узнали, это не отказ, и сторона та же.
function words.tells(text, sum)
    local kind = words.guess(text)
    if anyOf(text, DENIED) then return false end
    return not (kind and WAY[kind]) or (WAY[kind] > 0) == (sum > 0)
end

-- Надбавка к награде: «ваш бонус +115 процентов, $304.290», а пришло 568.890, то есть вместе с самой наградой.
function words.bonus(text, sum)
    local low = U.lower(text)
    local percent = tonumber(low:match('(%d+) ?процент') or low:match('(%d+) ?%%'))
    if not percent or percent == 0 or percent > 1000 then return false end
    for _, one in ipairs(words.amounts(text)) do
        if math.abs(one.value * (1 + 100 / percent) - sum) <= 1 or math.abs(one.value * (1 + percent / 100) - sum) <= 1 then return true end
    end
    return false
end

-- Что сделал с банком и сколько взяли сверху: «Вы сняли деньги с депозитного счета $10.000.000. Комиссия: $300.000».
-- Возвращает имя операции, комиссию и где лежат деньги: bank, deposit или personal.
function words.bank(text, sum)
    local low, took = U.lower(text), sum > 0
    local place, name = 'bank', took and 'со счёта' or 'на счёт'
    if low:find('депозит', 1, true) then place, name = 'deposit', took and 'с депозита' or 'на депозит'
    elseif low:find('личн%S+ сч') and not low:find('наличн%S+ сч') then place, name = 'personal', took and 'с личного счёта' or 'на личный счёт' end
    local from, fee = low:find('комисси', 1, true), nil
    for _, one in ipairs(from and words.amounts(text) or {}) do if one.at > from then fee = fee or one.value end end
    return (took and 'Снял ' or 'Положил ') .. name, fee, place
end

-------------------------------------------------------------------- PayDay и банк

local CHECK = {
    { 'salary',  { 'общая заработ', 'зарплата организации', 'начислена зарплата', 'ваша зарплата', 'сумма к выплате' } },
    { 'deposit', { 'сумма на депозите', 'депозитный сч', 'баланс депозита' } },
    { 'bank',    { 'сумма в банке', 'банковский сч', 'сумма на банковском сч' } },
}
local function checkPart(field, text) -- «: $ 44.466.721 (+$ 904.545)»
    local plus = text:match('%(%s*%+(.-)%)')
    local rest = text:gsub('%(.-%)', '')
    local first = words.amounts(rest, true)[1]
    local more = plus and words.amounts(plus, true)[1]
    local value = first and first.value or tonumber((rest:gsub('%D', ''))) -- «: 0» короткая, большим числом её не считаем
    if not value then return end
    return { field = field, value = value, plus = plus and (more and more.value or tonumber((plus:gsub('%D', ''))) or 0), vc = first and first.vc }
end

-- Строки банковского чека: { { field, value, plus }, ... } или nil. «Текущая сумма в банке: $ 44.466.721 (+$ 904.545)»
-- Из чата несколько строк могут прийти одной, поэтому ищем все подписи сразу.
function words.check(text)
    local low, marks = U.lower(text), {}
    for _, item in ipairs(CHECK) do
        for _, word in ipairs(item[2]) do
            local from = low:find(word, 1, true)
            local colon = from and text:find(':', from, true)
            if colon and colon - from < #word + 24 then
                marks[#marks + 1] = { from = from, at = colon, field = item[1] }
                break
            end
        end
    end
    if #marks == 0 then return end
    table.sort(marks, function(a, b) return a.from < b.from end)
    if marks[1].from > 40 then return end -- подпись в середине чужой фразы
    local list = {}
    for i, mark in ipairs(marks) do
        local part = checkPart(mark.field, text:sub(mark.at + 1, marks[i + 1] and marks[i + 1].from - 1 or #text))
        if part then list[#list + 1] = part end
    end
    return #list > 0 and list or nil
end

-- Окно статистики: сколько в банке, на депозите и на личных счетах. vc: какие деньги нужны.
function words.stats(text, vc)
    local found
    for _, line in ipairs(U.lines(text)) do
        local low = U.lower(line)
        local field = low:find('на депозите', 1, true) and 'deposit' or low:find('личного сч', 1, true) and 'personal'
            or low:find('в банке', 1, true) and 'bank'
        local sum = field and words.amounts(line)[1]
        if sum and sum.vc == (vc or false) then
            found = found or {}
            found[field] = (field == 'personal' and found.personal or 0) + sum.value
        end
    end
    return found
end

--------------------------------------------------------------------- чему научили

-- Строка без ников, чисел и названий в кавычках: по ней узнаём такую же в следующий раз.
function words.shape(text)
    local low = U.lower(bare(text):gsub('[%w_]+%[%d+%]', '#'):gsub('%f[%w]%u%l+_%u%a+%(?%d*%)?', '#'))
    low = low:gsub('"[^"]*"', '"'):gsub('«[^»]*»', '"'):gsub('v?s?c?a?%$', '$'):gsub('%d[%d%.,]*', '0'):gsub('%s+', ' ')
    return U.trim(U.cut(low, 110))
end

return words
