-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Блок «Плашки ников»: список ников и стили. Рисование в чате живёт в core\native.lua, меню в page.lua.
local G = ...
local U = G.util
local ffi = require 'ffi'

-- ===== НАСТРОЙКИ =====
-- Готовые стили для меню. Можно менять и дописывать свои, порядок такой:
-- эффект, скорость в процентах (0 = стоит на месте), буквы, от 1 до 6 цветов.
--   эффекты: flow = перелив, aurora = свечение, heat = волны, beam = блик
--   буквы:   outline = белые с обводкой, white = белые, black = чёрные
local PRESETS = {
    { 'Радуга', 'flow 100 outline FF0000 FF00FF 0000FF 00FFFF 00FF00 FFFF00' },
    { 'Неон',   'flow 80 outline FF2BD6 5B2BFF 00E5FF' },
    { 'Закат',  'flow 70 outline FF3D6E FF8A3D FFD23D' },
    { 'Призма', 'flow 60 outline 07070F 07070F FF4F9A FFD45A 4FFFE0 4F6BFF' },
    { 'Аврора', 'aurora 100 outline 0B1030 7B2BFF 00E5FF FF2BD6' },
    { 'Космос', 'aurora 90 outline 1A0024 FF2BD6 8A2BFF FF7A3D' },
    { 'Лайм',   'aurora 100 outline 0E1A00 C6FF00 7B2BFF 00FFA3' },
    { 'Луч',    'beam 100 outline 050A2A 16248F FFFFFF 5C7CFF' },
    { 'Термо',  'heat 100 outline 14104A 1B3BFF 19E3FF FFE14A FF6A00 FF1E1E' },
    { 'Лава',   'heat 90 outline 2A0400 A01400 FF3D00 FFB300 FFF0B0' },
    { 'Лёд',    'heat 90 outline 001A4D 0353A4 00B4D8 CAF0F8' },
    { 'Сталь',  'beam 70 outline 4A5462 A9B4C4 FFFFFF DDE6F5' },
    { 'Сакура', 'flow 0 black FBC2EB A6C1EE' },
    { 'Золото', 'beam 80 black E0A100 FFD95A FFFFFF FFF3B0' },
    { 'Мята',   'flow 60 black 43E97B 38F9D7' },
    { 'Небо',   'flow 60 outline 4F8CFE 00D2FE' },
}
-- =====================

-- speed: сколько кругов в секунду проходит эффект при скорости 100%
local EFFECTS = {
    { id = 'flow',   speed = 0.25, name = 'Перелив',  hint = 'Цвета бегут по кругу' },
    { id = 'aurora', speed = 0.16, name = 'Свечение', hint = 'Первый цвет фон, остальные светятся' },
    { id = 'heat',   speed = 0.15, name = 'Волны',    hint = 'От холодного цвета к горячему' },
    { id = 'beam',   speed = 0.35, name = 'Блик',     hint = 'Два цвета фона, луч и его ореол' },
}
local LETTERS = {
    { id = 'outline', name = 'С обводкой' },
    { id = 'white',   name = 'Белые' },
    { id = 'black',   name = 'Чёрные' },
}
local MAX_NICKS, MAX_COLORS = 64, 6

-- Форма у всех плашек общая, в пикселях: скругление, отступы по бокам от ника,
-- сдвиг ника вправо и вниз от середины. Минус значит влево и вверх.
local SHAPE = { round = 4, pad = 3, x = 0, y = 0 }
local LIMIT = { round = 10, pad = 20, y = 5 }
local CENTER = -2 -- сам чат ставит буквы на 2 пикселя ниже середины плашки

local native = G.native

local M = {
    EFFECTS = EFFECTS, LETTERS = LETTERS, MAX_COLORS = MAX_COLORS, SHAPE = SHAPE, LIMIT = LIMIT,
    native = native, nicks = {}, shape = {}, presets = {},
}
local shape = M.shape

---------------------------------------------------------------- стили и список

-- Дальше отступа ник не двигаем, иначе он вылезет за плашку.
function M.setShape(round, pad, x, y)
    shape.round, shape.pad = U.clamp(round, 0, LIMIT.round), U.clamp(pad, 0, LIMIT.pad)
    shape.x, shape.y = U.clamp(x, -shape.pad, shape.pad), U.clamp(y, -LIMIT.y, LIMIT.y)
end

local function byId(list, id)
    for i, item in ipairs(list) do if item.id == id then return i end end
end

-- 'flow 100 outline FF0000 00FF00' <-> таблица
function M.parseStyle(text)
    local effect, speed, letters, rest = tostring(text):match('^%s*(%a+)%s+(%d+)%s+(%a+)%s+(.+)$')
    local style = { effect = byId(EFFECTS, effect), speed = tonumber(speed), letters = byId(LETTERS, letters), colors = {} }
    for hex in (rest or ''):gmatch('%f[%x]%x%x%x%x%x%x%f[^%x]') do
        if #style.colors < MAX_COLORS then table.insert(style.colors, hex:upper()) end
    end
    return style.effect and style.letters and #style.colors > 0 and style or nil
end

function M.styleText(style)
    return ('%s %d %s %s'):format(EFFECTS[style.effect].id, style.speed, LETTERS[style.letters].id,
        table.concat(style.colors, ' '))
end

-- Стиль с опечаткой пропускаем, остальные работают.
for i, item in ipairs(PRESETS) do
    local style = M.parseStyle(item[2])
    if style then
        table.insert(M.presets, { name = item[1], style = style })
    else
        print('nicks: preset ' .. i .. ' is written with a mistake and skipped')
    end
end

-- Копия готового стиля: её можно менять, не трогая сам пресет.
function M.presetStyle(i)
    return M.parseStyle(M.styleText(M.presets[(i - 1) % #M.presets + 1].style))
end

local function validNick(name)
    return #name >= 3 and #name <= 24 and name:find('^[%w_%.%[%]%(%)%$=]+$') ~= nil
end

function M.find(name)
    for i, nick in ipairs(M.nicks) do if nick.name == name then return i end end
end

-- Ник, @ник, ник[123] или просто ID игрока в сети. Вернёт ник либо nil и причину.
function M.readNick(text)
    local name = text:gsub('%s+', ''):gsub('^@', ''):gsub('%[%d+%]$', '')
    if name:find('^%d+$') then
        local id = tonumber(name)
        if id > 1003 or not sampIsPlayerConnected(id) then return nil, 'Игрока с таким ID нет в сети' end
        name = sampGetPlayerNickname(id)
    end
    if name == '' then return nil, 'Впиши ник или ID' end
    if not validNick(name) then return nil, 'В нике только латиница, цифры и _, от 3 до 24 символов' end
    if M.find(name) then return nil, 'Этот ник уже в списке' end
    if #M.nicks >= MAX_NICKS then return nil, 'Больше ' .. MAX_NICKS .. ' ников не поместится' end
    return name
end

------------------------------------------------------------------- настройки

-- Прежний файл NickHighlight: первая строка форма, дальше ники.
G.legacy.import('nicks', 'плашки', function()
    local text = U.fs.read(getWorkingDirectory() .. '\\config\\nick_highlight_list.txt')
    if not text then return end
    local result = { list = {} }
    for line in text:gmatch('[^\r\n]+') do
        local round, pad, x, y = line:match('^%s*shape%s+(%d+)%s+(%d+)%s+(%-?%d+)%s+(%-?%d+)')
        if round then
            result.shape = { round = tonumber(round), pad = tonumber(pad), x = tonumber(x), y = tonumber(y) }
        else
            local name, on, style = line:match('^%s*(%S+)%s+(%a+)%s+(.+)$')
            if name and validNick(name) then
                result.list[#result.list + 1] = { name = name, on = on == 'on', style = style }
            end
        end
    end
    return result
end)

local saved = G.store.section('nicks', { shape = SHAPE })
M.saved = saved

local function read()
    M.setShape(saved.shape.round, saved.shape.pad, saved.shape.x, saved.shape.y)
    M.fresh = type(saved.list) ~= 'table' -- первый запуск: свой ник добавится сам, как только станет известен
    for _, item in ipairs(saved.list or {}) do
        if type(item) == 'table' and validNick(tostring(item.name)) and not M.find(item.name) and #M.nicks < MAX_NICKS then
            table.insert(M.nicks, { name = item.name, on = item.on == true, style = M.parseStyle(item.style) or M.presetStyle(1) })
        end
    end
end

function M.save()
    saved.shape = { round = shape.round, pad = shape.pad, x = shape.x, y = shape.y }
    saved.list = {}
    for i, nick in ipairs(M.nicks) do
        saved.list[i] = { name = nick.name, on = nick.on, style = M.styleText(nick.style) }
    end
    G.store.save()
end

-- Передаёт чату форму и список. Плашки, которые уже в чате, меняются сразу.
function M.apply()
    if not native.shared then return end
    local shared = native.shared
    shared.round, shared.pad = shape.round, shape.pad
    shared.x, shared.y = shape.x, shape.y + CENTER
    for i, nick in ipairs(M.nicks) do
        local target = shared.nick[i - 1]
        ffi.copy(target.name, nick.name)
        target.on = nick.on and 1 or 0
        native.putStyle(target, nick.style, EFFECTS, LETTERS)
    end
    shared.count = #M.nicks
end

G.account.on('nicks', 'join', function()
    if not M.fresh then return end
    M.fresh = nil
    local mine = G.account.nick or ''
    if #M.nicks > 0 or not validNick(mine) then return end
    M.nicks[1] = { name = mine, on = true, style = M.presetStyle(1) }
    M.save()
    M.apply()
end)

------------------------------------------------- запасной путь: сообщения SA-MP

-- Нужен, только если правки чата не встали. Видит не все строки: рация, например,
-- может приходить отдельным пакетом Аризоны.

-- самый сочный цвет стиля: им красим ник, когда плашки нет
local function mainColor(style)
    local best, result = -1, nil
    for _, hex in ipairs(style.colors) do
        local r, g, b = hex:match('(%x%x)(%x%x)(%x%x)')
        r, g, b = tonumber(r, 16), tonumber(g, 16), tonumber(b, 16)
        local juice = math.max(r, g, b) - math.min(r, g, b)
        if juice > best then best, result = juice, hex end
    end
    return result
end

-- Ник целиком, а не кусок другого ника. Настоящее упоминание с '@' не трогаем.
-- Проверяем соседей вручную: ник может начинаться со скобки, как [16]Nick_Name.
local function findWord(text, name, from)
    while true do
        local first, last = text:find(name, from, true)
        if not first then return end
        local before, after = text:sub(first - 1, first - 1), text:sub(last + 1, last + 1)
        if first == 1 then before = '' end
        local left = before ~= '@' and not (name:find('^[%w_]') and before:find('[%w_]'))
        local right = not (name:find('[%w_]$') and after:find('[%w_]'))
        if left and right then return first, last end
        from = first + 1
    end
end

-- Все места, где в строке стоят ники из списка. Длинные раньше: [16]Nick_Name важнее Nick_Name.
local function matches(text)
    local names, found = {}, {}
    for _, nick in ipairs(M.nicks) do
        if nick.on and text:find(nick.name, 1, true) then names[#names + 1] = nick end
    end
    table.sort(names, function(a, b) return #a.name > #b.name end)
    for _, nick in ipairs(names) do
        local from, to = findWord(text, nick.name, 1)
        while from do
            local free = true
            for _, item in ipairs(found) do free = free and (to < item.from or from > item.to) end
            if free then found[#found + 1] = { from = from, to = to, nick = nick } end
            from, to = findWord(text, nick.name, to + 1)
        end
    end
    table.sort(found, function(a, b) return a.from < b.from end)
    return found
end

-- Красит ники тегами. Цвет до ника запоминаем и возвращаем после него.
local function paint(color, text, limit)
    local room = limit - #text -- сколько символов ещё влезет
    local current = ('%06X'):format(bit.rshift(color, 8)) -- цвет строки, RGBA -> RRGGBB
    local result, pos = '', 1

    for _, item in ipairs(matches(text)) do
        local before = text:sub(pos, item.from - 1)
        for hex in before:gmatch('{(%x%x%x%x%x%x)}') do current = hex end

        local tag, back = '{' .. mainColor(item.nick.style) .. '}', '{' .. current .. '}'
        if item.to == #text or text:find('^{%x%x%x%x%x%x}', item.to + 1) then back = '' end
        if #tag + #back > room then break end
        room = room - #tag - #back

        result = result .. before .. tag .. item.nick.name .. back
        pos = item.to + 1
    end
    return result .. text:sub(pos)
end

G.events.samp('nicks', 'onServerMessage', function(color, text)
    if native.patched then return end
    -- у обычного чата SA-MP строка не длиннее 143 символов, у Аризоны предела нет
    local result = paint(color, text, native.chatModule() and math.huge or 143)
    if result ~= text then return { color, result } end
end)

------------------------------------------------------------------------- блок

read()

local page = G.load('nicks/page', M)

return {
    title    = 'Плашки ников',
    tabTitle = 'Плашки',
    about    = 'Цветные плашки на никах прямо в чате Аризоны',
    pages    = { { id = 'main', title = 'Плашки', draw = page, free = true } },

    start = function()
        if not native.load() then error('не хватило памяти для машинного кода') end
        M.apply()
        while not native.chatModule() do wait(500) end
        local ok, reason
        for try = 1, 8 do -- прежний скрипт мог ещё не вернуть чат на место
            ok, reason = native.hold('nicks')
            if ok then break end
            if try < 8 then wait(500) end
        end
        M.problem = not ok and reason or nil
        if not ok then U.log('nicks: ' .. reason) end
    end,

    stop = function(quit)
        if quit then return end
        if native.shared then native.shared.count = 0 end
        native.release('nicks')
    end,
}
