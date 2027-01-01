-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Мелочи, которыми пользуются все блоки: кодировки, строки, время, файлы, JSON.
local G = ...
local win = G.win
local ffi = require 'ffi'
local encoding = require 'encoding'
encoding.default = 'CP1251'
local u8 = encoding.UTF8

local U = { u8 = u8 }

------------------------------------------------------------------- кодировки

-- Игра и чат живут в cp1251, файлы проекта и меню в UTF-8.
function U.cp(text) return u8:decode(tostring(text)) end
function U.utf(text) return u8:encode(tostring(text)) end

-- Слова самой игры (getGxtText) записаны её собственным шрифтом, а не cp1251: «Гора Чиллиад» через U.utf выходит кракозябрами.
-- Буквы, похожие на латинские, латинскими там и стоят.
local GAME = {}
for code, letter in ('80Б 81Ф 82Г 83Д 84Ж 85И 86Й 87Л 88З 89Ц 8AЩ 8BВ 8CП 8DЧ 8EШ 8FТ 90Ъ 91Ы 92Ь 93Э 94Ю 95Я 96М 97б 98ф 99г 9Aд 9Bж 9Cи 9Dй 9Eл 9Fз '
    .. 'A0ц A1щ A2в A3п A4ч A5ш A6т A7ъ A8ы A9ь AAэ ABю ACя ADН AEн AFм'):gmatch('(%x%x)(%S+)') do GAME[string.char(tonumber(code, 16))] = letter end
local TWINS = { A = 'А', B = 'В', C = 'С', E = 'Е', H = 'Н', K = 'К', M = 'М', O = 'О', P = 'Р', T = 'Т', X = 'Х', Y = 'У',
    a = 'а', c = 'с', e = 'е', k = 'к', o = 'о', p = 'р', x = 'х', y = 'у' }
function U.gxt(text)
    if not text:find('[\128-\255]') then return U.trim(text) end
    if text:find('[\192-\255]') then return U.trim(U.utf(text)) end -- другая русификация, в ней обычная cp1251
    return U.trim((text:gsub('[%a\128-\255]+', function(word)
        for letter in word:gmatch('%a') do if not TWINS[letter] then return end end -- слово и правда латинское
        return (word:gsub('.', function(c) return TWINS[c] or GAME[c] or '' end))
    end)))
end

-- moonloader.log тоже в кодировке игры.
function U.log(text) print(U.cp(text)) end

-- Регистр: string.lower кириллицу в UTF-8 не понимает.
local LOWER, UPPER = {}, {}
local function pair(big, small) LOWER[big], UPPER[small] = small, big end
for i = 0, 31 do -- А-Я / а-я
    local big = '\208' .. string.char(0x90 + i)
    local small = i < 16 and '\208' .. string.char(0xB0 + i) or '\209' .. string.char(0x80 + i - 16)
    pair(big, small)
end
pair('Ё', 'ё') pair('І', 'і') pair('Ї', 'ї') pair('Є', 'є') pair('Ґ', 'ґ')

function U.lower(text) return (tostring(text):lower():gsub('[\208-\210][\128-\191]', LOWER)) end
function U.upper(text) return (tostring(text):upper():gsub('[\208-\210][\128-\191]', UPPER)) end

-- Сколько символов (не байтов) в строке UTF-8 и первые n символов.
function U.len(text) local _, extra = text:gsub('[\128-\191]', ''); return #text - extra end
function U.cut(text, count)
    if U.len(text) <= count then return text end
    local at, seen = 1, 0
    while at <= #text do
        local byte = text:byte(at)
        local size = byte >= 0xF0 and 4 or byte >= 0xE0 and 3 or byte >= 0xC0 and 2 or 1
        if seen == count - 1 then return text:sub(1, at - 1):gsub('%s+$', '') .. '…' end
        at, seen = at + size, seen + 1
    end
    return text
end

---------------------------------------------------------------- строки и числа

function U.trim(text) return (tostring(text or ''):match('^%s*(.-)%s*$')) end
function U.clamp(value, low, high) return math.max(low, math.min(value, high)) end
function U.round(value) return math.floor(value + 0.5) end
function U.plain(text) return (text:gsub('%p', '%%%0')) end          -- текст как есть внутри шаблона
function U.noColors(text) return (text:gsub('{%x%x%x%x%x%x}', '')) end

function U.lines(text)
    local list = {}
    for raw in (tostring(text or '') .. '\n'):gmatch('(.-)\r?\n') do
        local line = U.trim(raw)
        if line ~= '' then list[#list + 1] = line end
    end
    return list
end

-- plural(3, 'ник', 'ника', 'ников')
function U.plural(n, one, few, many)
    local d, h = n % 10, n % 100
    if d == 1 and h ~= 11 then return one end
    if d >= 2 and d <= 4 and (h < 12 or h > 14) then return few end
    return many
end

function U.dots(n) -- 1234567 -> 1.234.567
    local sign = n < 0 and '-' or ''
    local text = ('%d'):format(math.abs(n)):reverse():gsub('(%d%d%d)', '%1.'):reverse():gsub('^%.', '')
    return sign .. text
end

function U.clock(seconds) -- 75 -> 01:15, 3675 -> 1:01:15
    seconds = math.max(0, math.floor(seconds))
    local h, m, s = math.floor(seconds / 3600), math.floor(seconds / 60) % 60, seconds % 60
    if h > 0 then return ('%d:%02d:%02d'):format(h, m, s) end
    return ('%02d:%02d'):format(m, s)
end

function U.bytes(n)
    if n >= 1099511627776 then return ('%.2f ТБ'):format(n / 1099511627776) end
    if n >= 1073741824 then return ('%.1f ГБ'):format(n / 1073741824) end
    if n >= 1048576 then return ('%.0f МБ'):format(n / 1048576) end
    if n >= 1024 then return ('%.0f КБ'):format(n / 1024) end
    return ('%d Б'):format(n)
end

-- Слияние: чего нет в target, берётся из defaults. Лишнее не трогаем.
function U.merge(target, defaults)
    for key, value in pairs(defaults) do
        if type(value) == 'table' then
            if type(target[key]) ~= 'table' then target[key] = {} end
            U.merge(target[key], value)
        elseif type(target[key]) ~= type(value) then
            target[key] = value
        end
    end
    return target
end

function U.copy(value)
    if type(value) ~= 'table' then return value end
    local result = {}
    for k, v in pairs(value) do result[k] = U.copy(v) end
    return result
end

-- Список отдельно от исходного: по нему можно идти, даже если исходный по ходу меняется.
function U.copyList(list)
    local result = {}
    for i, item in ipairs(list) do result[i] = item end
    return result
end

------------------------------------------------------------------------ JSON

-- Свой разбор, а не decodeJson: битый файл не роняет скрипт, порядок ключей постоянный.
local json = {}
U.json = json

local ESCAPE = { ['"'] = '\\"', ['\\'] = '\\\\', ['\n'] = '\\n', ['\r'] = '\\r', ['\t'] = '\\t' }
local function quote(text)
    return '"' .. text:gsub('[%c"\\]', function(c) return ESCAPE[c] or ('\\u%04x'):format(c:byte()) end) .. '"'
end

local function encode(value, indent, step)
    local kind = type(value)
    if kind == 'string' then return quote(value) end
    if kind == 'boolean' then return tostring(value) end
    if kind == 'number' then
        if value ~= value or value == math.huge or value == -math.huge then return '0' end
        if value == math.floor(value) and math.abs(value) < 1e15 then return ('%d'):format(value) end
        return (('%.10g'):format(value):gsub(',', '.'))
    end
    if kind ~= 'table' then return 'null' end

    local inner = step and indent .. step or ''
    local open, separator, close = '', ',', ''
    if step then open, separator, close = '\n' .. inner, ',\n' .. inner, '\n' .. indent end

    local parts = {}
    if #value > 0 then
        for i, item in ipairs(value) do parts[i] = encode(item, inner, step) end
        return '[' .. open .. table.concat(parts, separator) .. close .. ']'
    end
    local keys = {}
    for key in pairs(value) do keys[#keys + 1] = key end
    if #keys == 0 then return '{}' end
    table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
    for i, key in ipairs(keys) do
        parts[i] = quote(tostring(key)) .. (step and ': ' or ':') .. encode(value[key], inner, step)
    end
    return '{' .. open .. table.concat(parts, separator) .. close .. '}'
end

function json.encode(value, pretty) return encode(value, '', pretty and '  ' or nil) end

local UNESCAPE = { n = '\n', r = '\r', t = '\t', b = '\b', f = '\f' }
local function utf8char(code)
    if code < 0x80 then return string.char(code) end
    if code < 0x800 then return string.char(0xC0 + math.floor(code / 64), 0x80 + code % 64) end
    if code < 0x10000 then
        return string.char(0xE0 + math.floor(code / 4096), 0x80 + math.floor(code / 64) % 64, 0x80 + code % 64)
    end
    return string.char(0xF0 + math.floor(code / 262144), 0x80 + math.floor(code / 4096) % 64,
        0x80 + math.floor(code / 64) % 64, 0x80 + code % 64)
end

local function parse(text)
    local at = 1
    local value

    local function skip() at = text:find('[^ \t\r\n]', at) or #text + 1 end

    local function str()
        local parts, from = {}, at + 1
        while true do
            local stop = text:find('["\\]', from)
            if not stop then error('незакрытая строка') end
            parts[#parts + 1] = text:sub(from, stop - 1)
            if text:byte(stop) == 34 then
                at = stop + 1
                return table.concat(parts)
            end
            local kind = text:sub(stop + 1, stop + 1)
            if kind == 'u' then
                local code = tonumber(text:sub(stop + 2, stop + 5), 16) or error('плохой \\u')
                from = stop + 6
                if code >= 0xD800 and code < 0xDC00 then -- эмодзи приходят парой
                    local low = tonumber(text:match('^\\u(%x%x%x%x)', from) or '', 16)
                    if low then code, from = 0x10000 + (code - 0xD800) * 1024 + (low - 0xDC00), from + 6 end
                end
                parts[#parts + 1] = utf8char(code)
            else
                parts[#parts + 1] = UNESCAPE[kind] or kind
                from = stop + 2
            end
        end
    end

    function value(depth)
        if depth > 100 then error('слишком глубоко') end
        skip()
        local c = text:sub(at, at)
        if c == '{' then
            local result = {}
            at = at + 1
            skip()
            if text:sub(at, at) == '}' then at = at + 1; return result end
            while true do
                skip()
                if text:sub(at, at) ~= '"' then error('нет ключа') end
                local key = str()
                skip()
                if text:sub(at, at) ~= ':' then error('нет двоеточия') end
                at = at + 1
                result[key] = value(depth + 1)
                skip()
                local mark = text:sub(at, at)
                at = at + 1
                if mark == '}' then return result end
                if mark ~= ',' then error('нет запятой') end
            end
        elseif c == '[' then
            local result, i = {}, 0
            at = at + 1
            skip()
            if text:sub(at, at) == ']' then at = at + 1; return result end
            while true do
                i = i + 1
                result[i] = value(depth + 1)
                skip()
                local mark = text:sub(at, at)
                at = at + 1
                if mark == ']' then return result end
                if mark ~= ',' then error('нет запятой') end
            end
        elseif c == '"' then
            return str()
        end
        for word, result in pairs { ['true'] = true, ['false'] = false } do
            if text:sub(at, at + #word - 1) == word then at = at + #word; return result end
        end
        if text:sub(at, at + 3) == 'null' then at = at + 4; return nil end
        local number = text:match('^-?%d+%.?%d*[eE]?[+-]?%d*', at)
        if not number then error('непонятный символ') end
        at = at + #number
        return tonumber(number)
    end

    local result = value(0)
    skip()
    if at <= #text then error('лишнее в конце') end
    return result
end

function json.decode(text)
    if type(text) ~= 'string' then return nil, 'пусто' end
    local ok, result = pcall(parse, (text:gsub('^\239\187\191', '')))
    if ok then return result end
    return nil, tostring(result):gsub('^.-:%d+: ', '')
end

--------------------------------------------------------------------- base64

local ABC = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/'
function U.base64(data)
    local out = {}
    for i = 1, #data, 3 do
        local a, b, c = data:byte(i, i + 2)
        local n = a * 65536 + (b or 0) * 256 + (c or 0)
        local one, two = math.floor(n / 262144), math.floor(n / 4096) % 64
        local three, four = math.floor(n / 64) % 64, n % 64
        out[#out + 1] = ABC:sub(one + 1, one + 1) .. ABC:sub(two + 1, two + 1)
            .. (b and ABC:sub(three + 1, three + 1) or '=') .. (c and ABC:sub(four + 1, four + 1) or '=')
    end
    return table.concat(out)
end

local CODE = {}
for i = 1, 64 do CODE[ABC:byte(i)] = i - 1 end
function U.unbase64(text)
    local out, value, bits = {}, 0, 0
    for i = 1, #text do
        local six = CODE[text:byte(i)]
        if six then
            value, bits = value * 64 + six, bits + 6
            if bits >= 8 then
                bits = bits - 8
                out[#out + 1] = string.char(math.floor(value / 2 ^ bits))
                value = value % 2 ^ bits
            end
        end
    end
    return table.concat(out)
end

----------------------------------------------------------------------- файлы

-- Пути здесь в системной кодировке, как их отдаёт getWorkingDirectory().
local fs = {}
U.fs = fs

function fs.read(path)
    local file = io.open(path, 'rb')
    if not file then return end
    local data = file:read('*a')
    file:close()
    return data
end

-- Пишем рядом и подменяем: если игра упадёт посреди записи, старый файл уцелеет.
function fs.write(path, data)
    local temp = path .. '.tmp'
    local file = io.open(temp, 'wb')
    if not file then return false end
    local ok = file:write(data)
    ok = file:close() and ok
    if not ok or fs.read(temp) ~= data then os.remove(temp); return false end
    if win.replaceFile(temp, path, win.ANSI) then return true end
    os.remove(temp)
    -- подменить не дали: только что созданный файл держит антивирус. Тогда пишем прямо в сам файл
    file = io.open(path, 'wb')
    return file ~= nil and file:write(data) and file:close() and true or false
end

function fs.exists(path) return doesFileExist(path) end
function fs.folder(path) return doesDirectoryExist(path) or createDirectory(path) end

-- Копия с проверкой. Существующий файл не трогаем, если не сказано replace.
function fs.copy(from, to, replace)
    if not replace and fs.exists(to) then return true, false end
    local data = fs.read(from)
    if not data then return false end
    return fs.write(to, data), true
end

return U
