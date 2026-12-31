-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Узнаёт твоё имя в сообщении, даже если его написали с ошибкой: «Хорпер», «хопер», «Хопперу», «hoper»,
-- «Рщззук» (Hopper не в той раскладке). Русские написания ника придумывает сам, слова из меню добавляются к ним.
--
-- Как решает. Каждое слово сообщения сравнивается с каждым именем: во сколько ошибок обойдётся превратить одно
-- в другое. Ошибки стоят по-разному: сдвоенная буква почти ничего, соседняя клавиша или похожий звук дешевле, чем
-- совсем другая буква, а первая буква дороже остальных: в ней ошибаются редко, зато «опер» это не «Хоппер».
-- Чем длиннее имя, тем больше ему прощается. Обычные слова (words.bin знает 72 тысячи) за опечатку не считаются:
-- на «диктор» имя «доктор» не отзовётся.
local G = ...
local U = G.util
local bit = require 'bit'

local names = {}
local min, max, abs = math.min, math.max, math.abs

------------------------------------------------------------------------- буквы

-- Русские буквы 1..32, латинские 41..66. Слово дальше это список таких номеров.
local CODE, CHAR = {}, {}
do
    local at = 0
    for letter in ('абвгдежзийклмнопрстуфхцчшщъыьэюя'):gmatch('[\208\209][\128-\191]') do
        at = at + 1
        CODE[letter], CHAR[at] = at, letter
    end
    for i = 1, 26 do CODE[string.char(96 + i)], CHAR[40 + i] = 40 + i, string.char(96 + i) end
end
CODE['ё'], CODE['є'], CODE['і'], CODE['ї'], CODE['ґ'] = CODE['е'], CODE['е'], CODE['и'], CODE['и'], CODE['г']

local LETTER = '[%z\1-\127\194-\244][\128-\191]*'
local function isLatin(code) return code > 40 end

local function word(text) -- 'хоппер' -> { 22, 15, ... }, прочие знаки пропускаются
    local list = {}
    for letter in text:gmatch(LETTER) do list[#list + 1] = CODE[letter] end
    return list
end

local function spell(list)
    local text = {}
    for i, code in ipairs(list) do text[i] = CHAR[code] end
    return table.concat(text)
end

-- Слова текста по порядку: { from, to, text }. Кавычки, значки и знаки препинания в них не входят.
local function pieces(text)
    local list, open = {}, nil
    for at, letter in text:gmatch('()(' .. LETTER .. ')') do
        if not letter:find('^[%w\208-\210]') then
            open = nil
        elseif open then
            open.to = at + #letter - 1
        else
            open = { from = at, to = at + #letter - 1 }
            list[#list + 1] = open
        end
    end
    for _, one in ipairs(list) do one.text = text:sub(one.from, one.to) end
    return list
end

---------------------------------------------------------------- обычные слова

-- words.bin: строка-заголовок и поле битов, по восемь на слово. Собирает mkwords.py, счёт должен совпадать.
local field = (U.fs.read(G.root .. '\\call\\words.bin') or ''):match('^[^\n]*\n(.*)$') or ''
local SIZE = #field * 8

local function common(list)
    if #list < 3 or SIZE == 0 then return false end
    local a, b = 0, 0
    for _, code in ipairs(list) do
        a = (a * 67 + code) % 2147483629
        b = (b * 71 + code + 1) % 2147483587
    end
    for i = 1, 8 do
        local place = (a + i * b) % SIZE
        if bit.band(field:byte(math.floor(place / 8) + 1), bit.lshift(1, place % 8)) == 0 then return false end
    end
    return true
end

--------------------------------------------------------------------- цена ошибок

-- Соседние клавиши: буквы рядом стоящих клавиш в обеих раскладках.
local NEAR = {}
do
    local function near(a, b) if a and b then NEAR[a * 100 + b], NEAR[b * 100 + a] = true, true end end
    for _, keyboard in ipairs { { 'йцукенгшщзхъ', 'фывапролджэ', 'ячсмитьбю' }, { 'qwertyuiop', 'asdfghjkl', 'zxcvbnm' } } do
        local grid = {}
        for y, row in ipairs(keyboard) do
            grid[y] = word(row)
            for x, code in ipairs(grid[y]) do
                near(code, grid[y][x - 1])
                if y > 1 then near(code, grid[y - 1][x]); near(code, grid[y - 1][x + 1]) end -- ряд ниже сдвинут вправо
            end
        end
    end
end

-- Похожие на слух и на вид.
local LIKE, DEAF = {}, {}
local function like(into, cost, text)
    for a, b in text:gmatch('([^%s=]+)=([^%s=]+)') do
        into[CODE[a] * 100 + CODE[b]], into[CODE[b] * 100 + CODE[a]] = cost, cost
    end
end
like(LIKE, 0.4, 'о=а е=и е=э и=ы и=й е=я ю=у э=и a=e i=y i=e o=u o=a c=k s=z y=j')
like(LIKE, 0.5, 'б=п в=ф г=к д=т ж=ш з=с щ=ш ц=с г=х ч=щ ь=ъ g=j b=p d=t v=w v=f q=k x=h c=s g=k')
like(DEAF, 0.2, 'б=п в=ф г=к д=т ж=ш з=с s=z') -- на конце слова слышно одинаково: Гомез и гомес

local SOFT = { [CODE['ь']] = true, [CODE['ъ']] = true }

local function swap(a, b, first, last)
    if a == b then return 0 end
    local key = a * 100 + b
    if last and DEAF[key] then return DEAF[key] end
    local cost = LIKE[key] or NEAR[key] and 0.6
    if first then return cost and cost * 1.2 or 1.4 end
    return cost or 1
end

local function extra(list, i) -- буква i лишняя или пропущена
    local code = list[i]
    if list[i - 1] == code then return 0.2 end
    if SOFT[code] then return 0.3 end
    return i == 1 and 1.4 or 0.8
end

-- Во сколько обойдётся a -> b (от a берутся первые n букв). Дороже limit не считаем.
local spare = { {}, {}, {} }
local function distance(a, n, b, limit)
    local m = #b
    if abs(n - m) * 0.2 > limit then return 99 end
    local before, last, now = spare[1], spare[2], spare[3]
    last[0] = 0
    for j = 1, m do last[j] = last[j - 1] + extra(b, j) end
    local lowest = 0
    for i = 1, n do
        now[0] = last[0] + extra(a, i)
        local best = now[0]
        for j = 1, m do
            local value = min(last[j - 1] + swap(a[i], b[j], i == 1 and j == 1, i == n and j == m),
                last[j] + extra(a, i), now[j - 1] + extra(b, j))
            if i > 1 and j > 1 and a[i] == b[j - 1] and a[i - 1] == b[j] and a[i] ~= a[i - 1] then
                value = min(value, before[j - 2] + (i == 2 and j == 2 and 0.8 or 0.6)) -- две буквы поменялись местами
            end
            now[j] = value
            if value < best then best = value end
        end
        if best > limit and lowest > limit then return 99 end
        lowest = best
        before, last, now = last, now, before
    end
    return last[m]
end

-- Сколько прощаем имени из n букв. level: 0 только окончания, 1 с опечатками, 2 всё похожее,
-- CALLED: с опечатками, но к слову явно обращаются.
local ALLOW = { 0, 0, 0.25, 0.65, 1.0, 1.05, 1.3, 1.6, 1.8 }
local CALLED = 1.5
local MORE = { [1] = 1, [CALLED] = 1.25, [2] = 1.45 }
local function allowed(n, level)
    if level == 0 then return 0.13 end
    return (ALLOW[n] or 2) * MORE[level]
end

--------------------------------------------------------------------- окончания

local ENDINGS = {}
for text in ('а у е ы и я ю о й ь ом ем ой ей ою ею ов ев ам ям ами ями ах ях ого его ому ему ым им ый ий ая яя ое ее ую юю ые ие ых их ыми ими'):gmatch('%S+') do
    ENDINGS[text] = true
end
local VOWEL = {}
for letter in ('а е и о у ы э ю я й ь'):gmatch('%S+') do VOWEL[CODE[letter]] = true end

local function ending(list, from) -- буквы с from до последней: окончание ли это
    if #list - from > 2 then return false end
    local text = ''
    for i = from, #list do text = text .. CHAR[list[i]] end
    return ENDINGS[text] == true
end

-- Во сколько обойдётся слово token вместо имени form, или nil.
local function compare(token, form, level, common)
    local n, m = #token, #form.list
    local limit = allowed(m, level)
    if form.most and form.most < limit then limit = form.most end
    if limit > 0.3 and common then limit = m >= 5 and 0.3 or 0.13 end -- обычное слово: верим почти точному
    local best = distance(token, n, form.list, limit)
    if not form.latin and best > 0.13 then
        for cut = 1, 3 do -- «Хопперу», «главврачом»: окончание почти бесплатно
            if n - cut >= 3 and n - cut >= #form.stem - 2 and ending(token, n - cut + 1) then
                best = min(best, distance(token, n - cut, form.stem, limit) + 0.12)
            end
        end
    end
    if best <= max(limit, 0.13) then return best end
end

--------------------------------------------------------- ник русскими буквами

-- Как читается латинский кусок. Первый вариант самый вероятный.
local SOUNDS = {
    { 'shch', 'щ' }, { 'sch', 'ш' }, { 'sh', 'ш' }, { 'ch', 'ч', 'к' }, { 'zh', 'ж' }, { 'kh', 'х' }, { 'ts', 'ц' }, { 'tz', 'ц' },
    { 'ph', 'ф' }, { 'th', 'т' }, { 'ck', 'к' }, { 'qu', 'кв' }, { 'wh', 'в', 'у' }, { 'gh', 'г' }, { 'dg', 'дж' },
    { 'oo', 'у' }, { 'ee', 'и' }, { 'ea', 'и', 'е' }, { 'ai', 'ай', 'ей' }, { 'ay', 'ей', 'ай' }, { 'ei', 'ей', 'ай' }, { 'ey', 'и', 'ей' },
    { 'ou', 'у', 'ау' }, { 'ow', 'оу', 'ау' }, { 'ie', 'и' }, { 'ew', 'ью' }, { 'yu', 'ю' }, { 'ya', 'я' }, { 'yo', 'йо' }, { 'ye', 'е' },
    { 'ju', 'джу', 'ю' }, { 'ja', 'джа', 'я' }, { 'jo', 'джо', 'йо' },
    { 'j', 'дж' }, { 'x', 'кс' }, { 'w', 'в', 'у' }, { 'h', 'х', 'г' }, { 'q', 'к' }, { 'y', 'и', 'й' },
    { 'a', 'а', 'э' }, { 'b', 'б' }, { 'd', 'д' }, { 'e', 'е' }, { 'f', 'ф' }, { 'i', 'и' }, { 'k', 'к' }, { 'l', 'л' }, { 'm', 'м' },
    { 'n', 'н' }, { 'o', 'о' }, { 'p', 'п' }, { 'r', 'р' }, { 's', 'с' }, { 't', 'т' }, { 'u', 'у', 'а' }, { 'v', 'в' }, { 'z', 'з' },
}
local LONG = { a = 'ей', i = 'ай', o = 'оу', u = 'ю', e = 'и' } -- Mike, Kate, Cole: перед немой e на конце

-- Имена, которые по буквам не читаются.
local KNOWN = {}
for latin, text in ([[adam=адам alan=алан albert=альберт alex=алекс alexander=александр alice=элис,алиса andrew=эндрю angel=энджел,ангел
    anthony=энтони arthur=артур ashley=эшли benjamin=бенджамин brandon=брэндон brian=брайан bruce=брюс bryan=брайан charles=чарльз
    charlie=чарли chris=крис christian=кристиан christopher=кристофер daniel=дэниел,даниэль david=дэвид,давид eric=эрик ethan=итан
    george=джордж harry=гарри,харри henry=генри,хенри jack=джек jackson=джексон jacob=джейкоб jake=джейк james=джеймс jason=джейсон
    jeffrey=джеффри jesse=джесси jessica=джессика john=джон johnny=джонни johnson=джонсон jonathan=джонатан joseph=джозеф
    joshua=джошуа justin=джастин kate=кейт kevin=кевин kyle=кайл logan=логан lucas=лукас luke=люк martin=мартин matt=мэтт
    matthew=мэтью max=макс michael=майкл,михаэль mike=майк nicholas=николас nick=ник oliver=оливер patrick=патрик paul=пол peter=питер
    philip=филип richard=ричард robert=роберт ryan=райан sam=сэм samuel=сэмюэл scott=скотт sean=шон simon=саймон stephen=стивен
    steve=стив steven=стивен taylor=тейлор thomas=томас tony=тони tyler=тайлер victor=виктор vincent=винсент walker=уокер
    walter=уолтер,вальтер white=уайт william=уильям,вильям wilson=уилсон,вилсон wolf=вольф]]):gmatch('(%a+)=(%S+)') do
    KNOWN[latin] = text
end

local function russian(text, most)
    most = most or 12
    local found, at = { '' }, 1
    if KNOWN[text] then
        found = {}
        for item in KNOWN[text]:gmatch('[^,]+') do found[#found + 1] = item end
        return found
    end
    while at <= #text do
        local tail, options, size = text:sub(at), nil, 1
        local vowel = #text > 3 and tail:match('^([aiouey])[^aiouyew]e$')
        if vowel and LONG[vowel] then
            local consonant = russian(tail:sub(2, 2), 1)[1]
            options, size = { LONG[vowel] .. consonant, russian(vowel, 1)[1] .. consonant .. 'е' }, 3
        elseif tail:find('^c[eiy]') then options = { 'с' }
        elseif tail:find('^c[^hk]') or tail == 'c' then options = { 'к' }
        elseif tail:find('^g[eiy]') then options = { 'дж', 'г' }
        elseif tail:find('^g[^h]') or tail == 'g' then options = { 'г' }
        else
            for _, sound in ipairs(SOUNDS) do
                if tail:sub(1, #sound[1]) == sound[1] then
                    options, size = { unpack(sound, 2) }, #sound[1]
                    break
                end
            end
        end
        local grown = {}
        for i, head in ipairs(found) do
            for k, sound in ipairs(options or { '' }) do
                if #grown < most and (k == 1 or i <= 4) then grown[#grown + 1] = head .. sound end
            end
        end
        found, at = grown, at + size
    end
    return found
end

---------------------------------------------------------------- чужая раскладка

local TO_RU, TO_EN = {}, {}
do
    local keys, at = "qwertyuiop[]asdfghjkl;'zxcvbnm,.`", 0
    for letter in ('йцукенгшщзхъфывапролджэячсмитьбюё'):gmatch('[\208\209][\128-\191]') do
        at = at + 1
        local key = keys:sub(at, at)
        TO_RU[key], TO_EN[letter] = letter, key
    end
end
local function otherLayout(piece) -- строчными, без пробелов
    if piece:find('[a-z]') then return (piece:gsub('.', TO_RU)) end
    return (piece:gsub('[\208\209][\128-\191]', TO_EN))
end

-- Латинские буквы и цифры, которыми притворяются русские: «Xoппep», «Х0ппер».
local TWINS = { a = 'а', b = 'в', c = 'с', e = 'е', h = 'н', k = 'к', m = 'м', n = 'п', o = 'о', p = 'р', r = 'г', t = 'т', u = 'и', x = 'х', y = 'у' }
local DIGITS = { ['0'] = 'о', ['3'] = 'з', ['4'] = 'ч', ['6'] = 'б', ['1'] = 'и' }

--------------------------------------------------------------------- набор имён

local function addForm(set, text, show, extraCost)
    local list = word(text)
    if #list < 2 then return end
    local latin = isLatin(list[1])
    for _, code in ipairs(list) do if isLatin(code) ~= latin then return end end
    local key = spell(list)
    if set.byKey[key] then return end
    local stem = { unpack(list) }
    -- «главный» -> «главн», «Миша» -> «миш»: у самого имени окончание тоже меняется
    if not latin and #stem > 4 and ending(stem, #stem - 1) and VOWEL[stem[#stem - 1]] then
        stem[#stem] = nil
        stem[#stem] = nil
    elseif not latin and #stem > 3 and VOWEL[stem[#stem]] and stem[#stem] ~= CODE['и'] then
        stem[#stem] = nil
    end
    local form = { list = list, stem = stem, latin = latin, show = show, cost = extraCost or 0 }
    set.byKey[key] = form
    set.forms[#set.forms + 1] = form
    return form
end

local function title(text) -- хоппер -> Хоппер
    local first = text:match(LETTER)
    return U.upper(first) .. text:sub(#first + 1)
end

-- options: nick, id, words (через запятую), level 0..2, skip (через запятую: на что не отзываться)
function names.build(options)
    local set = { forms = {}, byKey = {}, phrases = {}, skip = {}, level = options.level or 1, id = options.id, seen = {}, count = 0 }
    for item in U.lower(options.skip or ''):gmatch('[^,;\n]+') do
        local list = pieces(item) -- «/gomp» и «gomp» это одно и то же
        if #list > 0 then set.skip[#set.skip + 1] = list end
    end

    for item in (options.words or ''):gmatch('[^,;\n]+') do
        item = U.trim(item)
        local phrase = {}
        for piece in U.lower(item):gmatch('[^%s%-_%.]+') do
            if #word(piece) > 0 then phrase[#phrase + 1] = piece end
        end
        if #phrase == 1 then
            addForm(set, phrase[1], item)
        elseif #phrase > 1 then
            local forms = { show = item }
            for i, piece in ipairs(phrase) do forms[i] = addForm({ forms = {}, byKey = {} }, piece, piece) end
            if #forms == #phrase then set.phrases[#set.phrases + 1] = forms end
            addForm(set, table.concat(phrase), item) -- «глав врач» пишут и слитно
        end
    end

    local parts = {}
    for part in (options.nick or ''):gsub('^%[%d+%]', ''):gmatch('%a+') do parts[#parts + 1] = part end
    for i, part in ipairs(parts) do
        local low = part:lower()
        local texts = #low > 1 and russian(low) or {}
        table.insert(texts, 1, low)
        for n, text in ipairs(texts) do
            local form = addForm(set, text, n == 1 and part or title(text), n > 2 and 0.1 or 0)
            if form then
                form.nick = true
                -- имя из трёх букв или обычное слово («Стоун», «Black»): отзываемся, только когда к нему обращаются
                form.weak = #form.list <= 3 or common(form.list)
                if n > 2 then form.most = 0.35 elseif i < #parts then form.most = 0.65 end
            end
        end
    end
    set.nick = options.nick
    return setmetatable(set, { __index = names })
end

----------------------------------------------------------------- поиск в тексте

-- Слова сообщения: { from, to, text, variants = { слово, ... } }. turned: слово, прочитанное в другой раскладке.
local function tokens(text)
    local low, result = U.lower(text), {}
    for from, chunk in low:gmatch('()(%S+)') do
        for _, one in ipairs(pieces(chunk)) do
            local at, piece = one.from, one.text
            local ru, en = piece:find('[\208-\210]') ~= nil, piece:find('%a') ~= nil
            if ru or en then
                local token = { from = from + at - 1, to = from + at + #piece - 2, text = piece, variants = {}, latin = en and not ru }
                local function add(form)
                    local list = word(form)
                    if #list < 2 then return end
                    token.common = token.common or common(list)
                    token.variants[#token.variants + 1] = list
                end
                if ru and not en then
                    add(piece:gsub('%d', DIGITS))
                elseif ru then -- часть букв латинские: или похожие на вид, или по звуку
                    add(piece:gsub('%d', DIGITS):gsub('%a', TWINS))
                    add((piece:gsub('%a+', function(part) return russian(part, 1)[1] end)))
                else
                    add(piece)
                    for _, other in ipairs(russian(piece, 3)) do add(other) end
                    local twin = piece:gsub('%d', DIGITS):gsub('%a', TWINS)
                    if not twin:find('%a') then add(twin) end
                end
                if #token.variants > 0 then result[#result + 1] = token end
            end
        end
        -- весь кусок в другой раскладке: там х, ъ, ж, э, б, ю стоят на знаках препинания
        local open = #chunk:match('^[%("«]*')
        local body = chunk:sub(open + 1):gsub('[!%?:%)»"]+$', '')
        for _, piece in ipairs { body, (body:gsub('[,%.]+$', '')) } do
            local list = #piece >= 4 and word(otherLayout(piece)) or {}
            if #list >= 4 and isLatin(list[1]) == isLatin(list[#list]) then
                result[#result + 1] = { from = from + open, to = from + open + #piece - 1, text = piece, variants = { list }, turned = true }
            end
            if piece == body and not body:find('[,%.]$') then break end
        end
    end
    return result
end

local HAIL = {}
for piece in ('эй ей ау ало алло слышь слыш мистер мисс миссис мр сэр сер агент док доктор господин шеф босс офицер товарищ mr mister sir agent'):gmatch('%S+') do
    HAIL[piece] = true
end

-- Обращаются ли к этому слову: 2 явно («эй Хоппер», «Хоппер, ...»), 1 похоже (первое в сообщении), 0 нет.
local function called(text, token)
    local before, after = text:sub(1, token.from - 1), text:sub(token.to + 1)
    if after:find('^%s*[,!%?]') or before:find('[,@]%s*$') then return 2 end
    if HAIL[U.lower(before):match('([%w\208-\210\128-\191]+)%s*$') or ''] then return 2 end
    return before:find('^[%s%("«]*$') and 1 or 0
end

-- Самое похожее имя: цена и имя. Слова в чате повторяются, поэтому ответы запоминаем.
local function closest(set, token, level)
    local key = token.text .. (token.turned and '\1' or '\2') .. level
    local known = set.seen[key]
    if known then return known.cost, known.form end
    local cost, form
    for _, list in ipairs(token.variants) do
        for _, one in ipairs(set.forms) do
            if one.latin == isLatin(list[1]) and abs(#list - #one.list) <= 5 then
                local value = compare(list, one, level, token.common)
                if value and token.turned and value > 0.3 then value = nil end -- чужой раскладке верим, только если почти точно
                if value and (not cost or value + one.cost < cost) then cost, form = value + one.cost, one end
            end
        end
    end
    if set.count > 3000 then set.seen, set.count = {}, 0 end
    set.seen[key], set.count = { cost = cost, form = form }, set.count + 1
    return cost, form
end

local function match(set, text, token)
    local call = called(text, token)
    local cost, form = closest(set, token, set.level)
    if not cost and set.level == 1 and call == 2 then cost, form = closest(set, token, CALLED) end
    if cost and form.weak and (call == 0 or cost > 0.13) then return end
    return cost, form
end

-- [57], @57, id 57, ид 57
local function findId(set, text)
    if not set.id then return end
    local id = tostring(set.id)
    for from, number, to in text:gmatch('()(%d+)()') do
        if number == id then
            local before = U.lower(text:sub(1, from - 1))
            local name = before:match('([%w\208-\210\128-\191]+)[%s:]*$')
            if before:find('[%[@#]$') or name == 'id' or name == 'ид' or name == 'айди' then
                return { from = from, to = to - 1, word = text:sub(from, to - 1), as = 'ID ' .. id, cost = 0 }
            end
        end
    end
end

-- Какие слова текста стоят в списке «Не отзываться на». Ответ: функция, которая скажет это про кусок текста.
local function skipped(set, text)
    local list = #set.skip > 0 and pieces(U.lower(text)) or {}
    for _, phrase in ipairs(set.skip) do
        for i = 1, #list - #phrase + 1 do
            local same = true
            for k, one in ipairs(phrase) do same = same and list[i + k - 1].text == one.text end
            if same then for k = 1, #phrase do list[i + k - 1].skip = true end end
        end
    end
    return function(from, to)
        local found = false
        for _, one in ipairs(list) do
            if one.from <= to and one.to >= from then
                if not one.skip then return false end
                found = true
            end
        end
        return found
    end
end

-- Есть ли в тексте твоё имя. Ответ nil или { from, to, word, as, cost, exact }: где стоит, что написано, на что
-- похоже и написано ли без ошибок.
function names.find(set, text)
    local list, hits = tokens(text), {}
    for i, token in ipairs(list) do
        local cost, form = match(set, text, token)
        if cost then hits[#hits + 1] = { from = token.from, to = token.to, as = form.show, cost = cost, form = form } end
        -- «глав врач», «Хоп пер»: два слова подряд как одно, но почти без ошибок
        local after = list[i + 1]
        if after and not token.turned and not after.turned and token.latin == after.latin and not (cost and form.nick) then
            local joined = { unpack(token.variants[1]) }
            for _, code in ipairs(after.variants[1]) do joined[#joined + 1] = code end
            if #joined >= 6 then
                cost, form = closest(set, { text = token.text .. ' ' .. after.text, variants = { joined } }, min(set.level, 1))
                if cost and cost <= 0.35 and not form.weak then
                    hits[#hits + 1] = { from = token.from, to = after.to, as = form.show, cost = cost, form = form }
                end
            end
        end
    end
    -- имена из нескольких слов: «главного врача»
    local plain = {}
    for _, token in ipairs(list) do if not token.turned then plain[#plain + 1] = token end end
    for _, phrase in ipairs(set.phrases) do
        for i = 1, #plain - #phrase + 1 do
            local sum = 0
            for k, form in ipairs(phrase) do
                local one = plain[i + k - 1].variants[1]
                local cost = sum and form.latin == isLatin(one[1]) and compare(one, form, set.level, plain[i + k - 1].common)
                sum = cost and sum + cost or nil
            end
            if sum then hits[#hits + 1] = { from = plain[i].from, to = plain[i + #phrase - 1].to, as = phrase.show, cost = sum, words = #phrase, form = phrase } end
        end
    end
    hits[#hits + 1] = findId(set, text)

    local best
    local skip = skipped(set, text)
    for i = #hits, 1, -1 do
        local hit = hits[i]
        if skip(hit.from, hit.to) then table.remove(hits, i)
        elseif not best or hit.cost <= best.cost then best = hit end
    end
    if not best then return end
    -- «Джон Смит», «John_Smith[57]»: соседние совпадения выделяем вместе
    for _ = 1, 3 do
        for _, hit in ipairs(hits) do
            local left, right = math.min(best.from, hit.from), math.max(best.to, hit.to)
            local gap = hit.from > best.to and text:sub(best.to + 1, hit.from - 1) or best.from > hit.to and text:sub(hit.to + 1, best.from - 1) or ''
            if hit ~= best and gap:find('^[%s_%[%-]*$') then best.from, best.to = left, right end
        end
    end
    best.word, best.form = text:sub(best.from, best.to), nil
    best.exact = best.cost <= 0.13 * (best.words or 1)
    return best
end

-- Какими словами отзывается без всяких ошибок: для подсказки в меню.
function names.examples(set, most)
    local result = {}
    for _, form in ipairs(set.forms) do
        if form.cost == 0 and #result < (most or 6) then result[#result + 1] = form.show end
    end
    return result
end

return names
