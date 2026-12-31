-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Что пишет Аризона про деньги: разбор строк сервера и виды операций. Сам счёт в init.lua.
-- Строка приходит уже без цветов и значков, а вместо значка денег в ней стоит $ или VC$, см. core\lines.lua.
local G = ...
local U = G.util
local abs, max = math.abs, math.max

local words = {}

-- Виды: имя для файла, название, цвет точки. В таком порядке они стоят в списке выбора.
words.KINDS = {
    { 'shop',     'Лавка',          0x00E5FF },
    { 'trade',    'Обмен',          0xB18CFF },
    { 'pawn',     'Ломбард',        0xA6D854 },
    { 'transfer', 'Переводы',       0x5AA9FF },
    { 'rent',     'Аренда',         0x7DFF9A },
    { 'payday',   'PayDay',         0xF2C46B },
    { 'faction',  'Фракция',        0x5BBE7A },
    { 'family',   'Семья',          0x4FC3B5 },
    { 'work',     'Работа',         0x9AD1D4 },
    { 'prize',    'Награды',        0xFF9FF3 },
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
-- part: подробности сервер написал соседней строкой, см. words.part.
local RULES = {}
local function compile(pattern)
    local names = {}
    pattern = pattern:gsub('<(%w+)(%$?)>', function(name, last) -- <who$>: до конца строки
        names[#names + 1] = name
        return last == '' and '()(.-)()' or '()(.+)()$'
    end)
    return pattern, names
end
local function rule(kind, sign, pattern, fill, part)
    local names
    pattern, names = compile(pattern)
    RULES[#RULES + 1] = { kind = kind, sign = sign, pattern = pattern, names = names, fill = fill, part = part }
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
-- ломбард: что именно сдал, написано строкой выше
rule('pawn', 1, 'ломбард выплатил вам', function() return 'Сдал в ломбард', '' end, 'pawn')
-- награды
rule('prize', 1, "вы успешно забрали %- '.-' в количестве v?c?%$", function() return 'Награда BattlePass', '' end)
rule('prize', 1, 'вы открыли пачку с деньгами', function() return 'Пачка с деньгами', '' end)
rule('prize', 1, 'вам начислено v?c?%$', function() return 'Начислено', '' end, 'box')
rule('payday', 1, 'вы получили %+?v?c?%$[%d%., ]+ за дивид%S+ договор', function() return 'Дивидендный договор', '' end)
rule('trade', 1, "вы успешно приобрели '.-' за <az> az coins в количестве", function(f) return 'Обменял AZ на деньги', f.az .. ' AZ' end)
-- медицина и пункт выдачи
rule('work', 1, 'вы вылечили <who> за', function(f) return 'Вылечил ' .. f.who, '' end)
rule('buy', -1, 'вас вылечил медик <who> за', function(f) return 'Лечение', 'медик ' .. f.who end)
for _, start in ipairs { 'вот ваши вещи%. с вас', 'стоимость услуги составила' } do
    rule('buy', -1, start, function() return 'Пункт выдачи', 'забрал вещи' end)
end

local ACCOUNT = { ['вам поступил перевод'] = true, ['вы перевели'] = true } -- это всегда мимо наличных

-- Без пометки [Информация] или [Подсказка] и палочки в начале строки.
local function bare(text)
    text = text:gsub('^[%s|]+', ''):gsub('[%s|]+$', '')
    return U.trim((text:gsub('^%[[^%[%]]-%]%s*', '', 1)))
end
words.bare = bare

-- Без кавычек по краям. Ёлочки двухбайтные, в [ ] их нельзя: у «Металл» отрезало бы половину последней буквы.
local function tidy(text)
    text = text:gsub('%s+', ' '):gsub('^"+', ''):gsub('"+$', '')
    return U.trim((text:gsub('^«', ''):gsub('»$', '')))
end

-- Достать из строки то, что стояло на месте <who> и <what>. found: ответ find вместе с местами.
local function pick(line, names, found)
    local fields = {}
    for i, name in ipairs(names) do
        fields[name] = tidy(line:sub(found[3 * i], found[3 * i + 2] - 1))
        if fields[name] == '' or #fields[name] > 160 then return end
    end
    return fields
end

-- Точно известная строка: { kind, sign, title, detail, amount, acc, tax } или nil.
function words.read(text, loose)
    text = text:gsub('%(а%)', '') -- «передал(а) вам»
    for _, line in ipairs { bare(text), text } do
        local low = U.lower(line)
        for _, item in ipairs(RULES) do
            local found = { low:find('^' .. item.pattern) }
            if found[1] then
                local fields = pick(line, item.names, found)
                if fields then
                    local sums = words.amounts(line, loose)
                    local after = found[2] - 1
                    local sum
                    for _, one in ipairs(sums) do if one.at >= after then sum = sum or one end end -- сумма после шаблона
                    sum = sum or sums[#sums]
                    local title, detail = item.fill(fields, low)
                    local acc = false
                    for start in pairs(ACCOUNT) do if low:find(start, 1, true) == 1 then acc = true end end
                    return { kind = item.kind, sign = item.sign, title = title, detail = detail, who = fields.who, sums = sums, part = item.part,
                        amount = sum and sum.value, vc = sum and sum.vc, acc = acc, tax = item.kind == 'tax' }
                end
            end
        end
        if line == text then break end
    end
end

-- Соседняя строка с подробностями: «Вы сдали предмет 'Подарок' (количество: 3) в залог ломбарду на срок: 2 дня», а сумма
-- уже в следующей. id: к какому правилу она относится, many: одна на несколько выплат.
function words.part(text)
    local line = bare(text)
    local low = U.lower(line)
    if low:find('ломбард', 1, true) then
        local what, count = line:match("'(.+)' %(количество: ([%d%.]+)%)")
        if not what then return end
        what = ('%s (%s шт.)'):format(tidy(what), count)
        if low:find('^вы сдали предмет ') then
            local term = low:match('на срок: (.+)$')
            return { id = 'pawn', title = 'Сдал ' .. what, detail = term and 'залог на ' .. U.trim(term) or 'в залог' }
        elseif low:find('^вы безвозвратно продали ') then
            return { id = 'pawn', title = 'Продал ' .. what, detail = 'без выкупа' }
        end
    elseif low:find('^вы использовали ') then
        local what = line:match("'(.-)'!")
        return what and { id = 'box', title = 'Деньги из ларца', detail = tidy(what), many = true } or nil
    end
end

------------------------------------------------------------------------ приметы

-- Строки, по которым ясно, за что деньги, хотя самой суммы в них нет: «Вы изготовили: Механизм x1.» Ищем в любом месте.
-- before: за сколько секунд до денег она бывает, many: одна на несколько операций, own: только если это твой ник.
local CUES = {}
local function cue(kind, sign, pattern, fill, more)
    local item, names = U.copy(more or {}), nil
    item.pattern, names = compile(pattern)
    item.kind, item.sign, item.names, item.fill = kind, sign, names, fill
    CUES[#CUES + 1] = item
end
cue('car', -1, 'чтобы получить скидку %d+ процент%S* на топливо', function() return 'Заправка', '' end, { before = 10 })
cue('car', -1, 'вы переместили авто к себе', function() return 'Доставка авто', 'переместил к себе' end)
cue('buy', -1, 'вы изготовили: <what$>', function(f) return 'Изготовил ' .. f.what:gsub('%.$', ''), 'в мастерской' end)
cue('buy', -1, 'держи свой укроп', function() return 'Купил укроп', '' end)
cue('buy', -1, '^ты купил <what$>', function(f) return 'Купил ' .. f.what:gsub('%.$', ''), '' end)
cue('buy', -1, 'вы забрали предмет .- из хранилища', function() return 'Пункт выдачи', 'забрал вещи' end, { many = true })
cue('buy', -1, 'аннулировал мед%.карту', function() return 'Мед. карта', '' end)
cue('tax', -1, 'заявлени%S+ на страхование', function() return 'Страховка', '' end)
cue('game', -1, 'ты ничего не выиграл', function() return 'Сыграл', 'без выигрыша' end)
cue('other', -1, '<who>%[%d+%] дал деньги бомжу', function() return 'Дал бомжу', '' end, { own = true })
cue('work', 1, 'вы начали лечение <who> от', function(f) return 'Вылечил ' .. f.who, '' end)
cue('work', 1, "вы выдали <who> 'мед%. карта", function(f) return 'Выдал мед. карту', f.who end)
cue('prize', 1, 'вы открыли .-и получили %d+ наград', function() return 'Открыл подарок', '' end, { many = true })

-- { kind, sign, title, detail, before, many, who } или nil.
function words.cue(text)
    text = text:gsub('%(а%)', '')
    local line = bare(text)
    local low = U.lower(line)
    for _, item in ipairs(CUES) do
        local found = { low:find(item.pattern) }
        local fields = found[1] and pick(line, item.names, found)
        if fields then
            local title, detail = item.fill(fields)
            return { kind = item.kind, sign = item.sign, title = title, detail = detail, before = item.before, many = item.many, who = item.own and fields.who or nil }
        end
    end
end

-- Твоё платное объявление в VIP-чате: сервер дописывает в конец номер, а сколько снял, не говорит.
function words.advert(text)
    local from = U.lower(text):find('%s*тел: ?%S+%s*$')
    if not from then return end
    return { kind = 'ad', sign = -1, title = 'Реклама в VIP-чате', detail = U.cut(U.trim(text:sub(1, from - 1)), 80) }
end

-- «Для вашей семьи в этом бизнесе установлена скидка 90% (это $891.000 от суммы покупки)»: заплатил остальные 10%.
-- Возвращает процент, если сошлось.
function words.discount(text, sum)
    local percent = tonumber(text:match('скидка (%d+) ?%% %(это'))
    if not percent or percent < 1 or percent > 99 then return end
    local ratio = percent / (100 - percent)
    for _, one in ipairs(words.amounts(text)) do
        if abs(abs(sum) * ratio - one.value) <= max(1, ratio) then return percent end
    end
end

------------------------------------------------------------------- по словам

-- В какую сторону идут деньги этого вида, если он ходит только в одну: покупка не приносит, награда не забирает.
local WAY = { buy = -1, tax = -1, ad = -1, sale = 1, work = 1, payday = 1, prize = 1 }

-- Строка без точного шаблона: вид по словам. Первое подходящее. Третьим стоит короткое имя операции, четвёртым сторона,
-- если для прихода и ухода слово значит разное.
local HINTS = {
    { 'other', { 'пожертвов' }, 'Пожертвование', -1 },
    { 'faction', { 'счет организации', 'счёт организации' }, 'Счёт организации' },
    { 'buy',  { 'депозитный лимит' }, 'Улучшение банка' },
    { 'bank', { 'на свой сч', 'на банковский сч', 'с банковского сч', 'со своего сч', 'вы сняли', 'вы положили', 'депозит', 'личный сч', 'личного сч', 'пополнили сч' } },
    { 'pawn', { 'ломбард' }, 'Ломбард' },
    { 'car',  { 'эвакуа', 'штрафстоян' }, 'Эвакуатор' },
    { 'tax',  { 'штраф' }, 'Штраф' },
    { 'tax',  { 'страхов' }, 'Страховка' },
    { 'tax',  { 'все долги' }, 'Долги' },
    { 'tax',  { 'налог', 'квартплат', 'коммунал', 'электроэнерг', 'лиценз' } },
    { 'work', { 'доставк' }, 'Доставка' }, -- раньше казино: «доставка» и «ставка»
    { 'buy',  { 'доставк' }, 'Доставка' },
    { 'work', { 'такси' }, 'Такси' },
    { 'buy',  { 'такси' }, 'Такси' },
    { 'work', { 'инкассатор' }, 'Инкассация' },
    { 'car',  { 'заправ', 'бензин', 'топлив' }, 'Заправка' },
    { 'car',  { 'ремонт', 'почин' }, 'Ремонт' },
    { 'car',  { 'транспорт', 'автомобил', 'автосалон', 'тюнинг', 'номерн' } },
    { 'biz',  { 'аукцион' }, 'Аукцион' },
    { 'game', { 'лотере' }, 'Лотерея' },
    { 'game', { 'казино', 'ставк', 'выигр', 'проигр', 'рулет', 'фишк' } },
    { 'rent', { 'аренд' } },
    { 'trade', { 'обмен', 'сделк', 'трейд' }, 'Обмен' },
    { 'ad',   { 'объявлен', 'реклам' }, 'Объявление' },
    { 'family', { 'семь', 'семей' } },
    { 'faction', { 'взятк' }, 'Взятка' },
    { 'faction', { 'арест', 'поимк' }, 'Арест', 1 },
    { 'faction', { 'улик' }, 'Улики', 1 },
    { 'faction', { 'преми' }, 'Премия' },
    { 'work', { 'лечени', 'вылечил', 'прививк', 'мед. карт', 'мед.карт', 'сдали кровь', 'проведение процедуры' }, 'Медицина' },
    { 'buy',  { 'лечени', 'вылечил', 'реабилитац', 'мед. карт', 'мед.карт' }, 'Лечение' },
    { 'payday', { 'дивиде' }, 'Дивиденды' },
    { 'faction', { 'зарплат', 'заработн', 'организаци', 'казн', 'фракц' } },
    { 'biz',  { 'бизнес', 'прибыл', 'касс', 'видеокарт', 'майнинг', 'ферм', 'btc', 'bitcoin', 'криптовалют' } },
    { 'work', { 'задани', 'квест', 'груз', 'контракт', 'рейс', 'за работу', 'клад', 'расследован', 'вы заработали', 'медикамент', 'бочк' } },
    { 'transfer', { 'передал', 'перев' } },
    { 'shop', { 'лавк', 'прилав' }, 'Лавка' },
    { 'buy',  { 'купил', 'приобрел', 'оплатил', 'заплатил', 'магазин', 'аптеч', 'покупк' } },
    { 'prize', { 'убил ' }, 'За убийство' },
    { 'prize', { 'приз', 'наград' }, 'Награда' },
}
-- sum: сколько пришло или ушло. С ней виды, которые в эту сторону не ходят, пропускаем.
function words.guess(text, sum)
    local low = U.lower(text)
    for _, hint in ipairs(HINTS) do
        local way = hint[4] or WAY[hint[1]]
        if not sum or not way or (way > 0) == (sum > 0) then
            for _, word in ipairs(hint[2]) do
                if low:find(word, 1, true) then return hint[1], hint[3] end
            end
        end
    end
end

-- Советы, ошибки и объявления деньги не объясняют. Чужие объявления узнаём по номеру в конце.
local NOISE = { 'подсказк', 'ошибк', 'объявлен', 'реклам', 'новост', 'совет' }
local PROMO = { 'тел: ', 'гос.новости', 'получите возможность', 'вы будете получать' }
function words.noise(text)
    local low = U.lower(text)
    for _, word in ipairs(PROMO) do if low:find(word, 1, true) then return true end end
    local tag = low:match('^%s*%[([^%]]*)%]')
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

-- «Вы получили», «вы забрали»: за такое денег не берут. Если только это не покупка: «Вы купили ларец и получили приз».
local GAIN = { ' получили ', ' забрали ', ' выполнили ' }
function words.against(text, sum) return sum < 0 and anyOf(text, GAIN) and WAY[words.guess(text) or ''] ~= -1 end

-- Может ли строка без суммы объяснить перемену: вид узнали, это не отказ, и сторона та же.
function words.tells(text, sum)
    local kind = words.guess(text)
    if anyOf(text, DENIED) or words.against(text, sum) then return false end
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
