-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Чтение архивов .zip без чужих программ: список файлов, распаковка (deflate) и сверка контрольной суммы.
local G = ...
local bit = require 'bit'
local ffi = require 'ffi'
local band, bor, bxor, shl, shr = bit.band, bit.bor, bit.bxor, bit.lshift, bit.rshift

local zip = {}

-------------------------------------------------------------- контрольная сумма

local CRC = ffi.new('int32_t[256]')
for i = 0, 255 do
    local value = i
    for _ = 1, 8 do value = band(value, 1) == 1 and bxor(shr(value, 1), 0xEDB88320) or shr(value, 1) end
    CRC[i] = value
end

-- Сумма куска: data указатель или строка. before: сумма предыдущих кусков, чтобы считать большой файл частями.
function zip.crc(data, size, before)
    local source, value = ffi.cast('const uint8_t*', data), bit.bnot(before or 0)
    for i = 0, size - 1 do value = bxor(shr(value, 8), CRC[band(bxor(value, source[i]), 255)]) end
    return bit.bnot(value)
end

--------------------------------------------------------------------- распаковка

-- Большой файл распаковывается заметно дольше кадра. Кому это важно, даёт rest: чем передохнуть (wait). Зовём его раз в столько байт
-- или в step байт, если дали и его.
local REST = 262144

-- Коды Хаффмана в виде «сколько кодов каждой длины» и «символы по порядку».
local function codes(lengths, from, count)
    local amount, first, symbols = ffi.new('uint16_t[16]'), ffi.new('uint16_t[16]'), ffi.new('uint16_t[?]', math.max(count, 1))
    for i = 0, count - 1 do amount[lengths[from + i]] = amount[lengths[from + i]] + 1 end
    amount[0] = 0
    for i = 1, 15 do first[i] = first[i - 1] + amount[i - 1] end
    for i = 0, count - 1 do
        local length = lengths[from + i]
        if length ~= 0 then symbols[first[length]] = i; first[length] = first[length] + 1 end
    end
    return { amount = amount, symbols = symbols }
end

local function array(kind, text)
    local list = {}
    for number in text:gmatch('%d+') do list[#list + 1] = tonumber(number) end
    return ffi.new(kind .. '[?]', #list, list)
end
local LENGTH = array('uint16_t', '3 4 5 6 7 8 9 10 11 13 15 17 19 23 27 31 35 43 51 59 67 83 99 115 131 163 195 227 258')
local LENGTH_MORE = array('uint8_t', '0 0 0 0 0 0 0 0 1 1 1 1 2 2 2 2 3 3 3 3 4 4 4 4 5 5 5 5 0')
local FAR = array('uint16_t', '1 2 3 4 5 7 9 13 17 25 33 49 65 97 129 193 257 385 513 769 1025 1537 2049 3073 4097 6145 8193 12289 16385 24577')
local FAR_MORE = array('uint8_t', '0 0 0 0 1 1 2 2 3 3 4 4 5 5 6 6 7 7 8 8 9 9 10 10 11 11 12 12 13 13')
local ORDER = array('uint8_t', '16 17 18 0 8 7 9 6 10 5 11 4 12 3 13 2 14 1 15')

local usualLetters, usualFar
do
    local lengths = ffi.new('uint8_t[320]')
    for i = 0, 287 do lengths[i] = i < 144 and 8 or i < 256 and 9 or i < 280 and 7 or 8 end
    for i = 288, 317 do lengths[i] = 5 end
    usualLetters, usualFar = codes(lengths, 0, 288), codes(lengths, 288, 30)
end

-- Состояние чтения: битовый поток source[at..stop) и готовый текст out[0..done).
local function need(s, count)
    local value = s.bits
    while s.have < count do
        if s.at >= s.stop then error('архив оборван', 0) end
        value = bor(value, shl(s.source[s.at], s.have))
        s.at, s.have = s.at + 1, s.have + 8
    end
    s.bits, s.have = shr(value, count), s.have - count
    return band(value, shl(1, count) - 1)
end

local function symbol(s, tree)
    local code, first, index = 0, 0, 0
    local value, have, amount = s.bits, s.have, tree.amount
    for length = 1, 15 do
        if have == 0 then
            if s.at >= s.stop then error('архив оборван', 0) end
            value, have = s.source[s.at], 8
            s.at = s.at + 1
        end
        code, value, have = bor(code, band(value, 1)), shr(value, 1), have - 1
        local count = amount[length]
        if code - count < first then
            s.bits, s.have = value, have
            return tree.symbols[index + code - first]
        end
        index, first = index + count, shl(first + count, 1)
        code = shl(code, 1)
    end
    error('архив повреждён', 0)
end

local function block(s, letters, far)
    local out, size = s.out, s.size
    while true do
        if s.done >= s.pause then
            s.pause = s.done + s.step
            s.rest()
        end
        local value = symbol(s, letters)
        if value < 256 then
            if s.done >= size then error('архив повреждён', 0) end
            out[s.done] = value
            s.done = s.done + 1
        elseif value == 256 then
            return
        else
            value = value - 257
            if value > 28 then error('архив повреждён', 0) end
            local length = LENGTH[value] + need(s, LENGTH_MORE[value])
            local back = symbol(s, far)
            if back > 29 then error('архив повреждён', 0) end
            back = FAR[back] + need(s, FAR_MORE[back])
            local at = s.done
            if back > at or at + length > size then error('архив повреждён', 0) end
            for i = at, at + length - 1 do out[i] = out[i - back] end
            s.done = at + length
        end
    end
end

local function dynamic(s)
    local letters, far, count = need(s, 5) + 257, need(s, 5) + 1, need(s, 4) + 4
    local lengths = ffi.new('uint8_t[320]')
    for i = 0, count - 1 do lengths[ORDER[i]] = need(s, 3) end
    local tree = codes(lengths, 0, 19)
    ffi.fill(lengths, 320)
    local i = 0
    while i < letters + far do
        local value = symbol(s, tree)
        if value < 16 then
            lengths[i] = value
            i = i + 1
        else
            local last, times = 0, 0
            if value == 16 then
                if i == 0 then error('архив повреждён', 0) end
                last, times = lengths[i - 1], 3 + need(s, 2)
            elseif value == 17 then times = 3 + need(s, 3) else times = 11 + need(s, 7) end
            if i + times > letters + far then error('архив повреждён', 0) end
            for _ = 1, times do lengths[i] = last; i = i + 1 end
        end
    end
    block(s, codes(lengths, 0, letters), codes(lengths, letters, far))
end

-- out: куда распаковать, без него место найдём сами. Ошибка в данных это error, лови её через pcall.
local function inflate(source, at, packed, size, rest, out, step)
    local s = { rest = rest, step = step or REST, pause = rest and (step or REST) or math.huge, source = source, at = at, stop = at + packed, bits = 0, have = 0, out = out or ffi.new('uint8_t[?]', math.max(size, 1)), done = 0, size = size }
    repeat
        local final, kind = need(s, 1), need(s, 2)
        if kind == 0 then
            s.bits, s.have = 0, 0 -- кусок без сжатия начинается с целого байта
            local length = need(s, 16)
            need(s, 16)
            if s.at + length > s.stop or s.done + length > size then error('архив повреждён', 0) end
            ffi.copy(s.out + s.done, source + s.at, length)
            s.at, s.done = s.at + length, s.done + length
        elseif kind == 1 then block(s, usualLetters, usualFar)
        elseif kind == 2 then dynamic(s)
        else error('архив повреждён', 0) end
    until final == 1
    return s.out, s.done
end
zip.inflate = inflate

------------------------------------------------------------------------- архив

-- source: откуда читать, см. win.reader. Архив целиком в память не берём: игра 32-битная, и места одним куском может не быть.

local function number(data, at, bytes) -- at считается с нуля
    local value = 0
    for i = bytes, 1, -1 do value = value * 256 + data:byte(at + i) end
    return value
end

local function text(source, at, count)
    local bytes = source.read(at, count)
    return bytes and ffi.string(bytes, count)
end

-- Список файлов { name, size, crc, ... } или nil и причина.
function zip.list(source)
    local last = math.min(source.size, 65557)
    local data, tail = text(source, source.size - last, last) or '', nil
    for at = #data - 22, 0, -1 do
        if data:sub(at + 1, at + 4) == 'PK\5\6' then tail = at break end
    end
    if not tail then return nil, 'это не архив или он не докачался' end
    local count, size = number(data, tail + 10, 2), number(data, tail + 12, 4)
    data = text(source, number(data, tail + 16, 4), size)
    if not data then return nil, 'архив повреждён' end
    local list, at = {}, 0
    for _ = 1, count do
        if data:sub(at + 1, at + 4) ~= 'PK\1\2' or at + 46 > #data then return nil, 'архив повреждён' end
        local nameSize, extraSize, noteSize = number(data, at + 28, 2), number(data, at + 30, 2), number(data, at + 32, 2)
        list[#list + 1] = {
            name = data:sub(at + 47, at + 46 + nameSize), locked = band(number(data, at + 8, 2), 1) == 1, method = number(data, at + 10, 2),
            crc = bit.tobit(number(data, at + 16, 4)), packed = number(data, at + 20, 4), size = number(data, at + 24, 4), at = number(data, at + 42, 4),
        }
        at = at + 46 + nameSize + extraSize + noteSize
    end
    return list
end

-- Сумма всех байтов, большого файла тоже по частям.
local function sum(bytes, size, rest, step)
    local value = 0
    step = step or REST
    for at = 0, size - 1, step do
        value = zip.crc(bytes + at, math.min(step, size - at), value)
        if rest and at > 0 then rest() end
    end
    return value
end

-- Содержимое файла из списка: байты и сколько их, или nil и причина.
function zip.unpack(source, item, rest, step)
    if item.locked then return nil, 'архив под паролем' end
    local head = text(source, item.at, 30)
    if not head or head:sub(1, 4) ~= 'PK\3\4' then return nil, 'архив повреждён' end
    local data = source.read(item.at + 30 + number(head, 26, 2) + number(head, 28, 2), item.packed)
    if not data then return nil, 'архив не докачался' end
    local out, size
    if item.method == 0 then
        out, size = data, item.packed
    elseif item.method == 8 then
        local ok
        ok, out, size = pcall(inflate, data, 0, item.packed, item.size, rest, nil, step)
        if not ok then return nil, tostring(out) end
    else
        return nil, 'архив сжат незнакомым способом'
    end
    if size ~= item.size or sum(out, size, rest, step) ~= item.crc then return nil, 'файл ' .. item.name .. ' повреждён' end
    return out, size
end

function zip.read(source, item, rest) -- то же строкой
    local out, size = zip.unpack(source, item, rest)
    if not out then return nil, size end
    return ffi.string(out, size)
end

return zip
