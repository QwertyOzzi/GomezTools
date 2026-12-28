-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Картинки оружия для HUD. Они не наши, а самой игры: лежат в её frontend.zip, и страница берёт их оттуда по имени файла.
-- С обновлением интерфейса Аризона может дать им другие имена, поэтому при запуске смотрим, тот ли там код страницы, что в
-- прошлый раз. Если другой, заново читаем из него таблицу «номер оружия -> картинка», ту же, по которой рисует HUD игры.
-- Сам архив только читаем. Пока таблица не прочитана или прочитать не вышло, страница берёт имена из cef\hud.js.
local G, hud = ...
local U, win, zip = G.util, G.win, G.zip
local ffi = require 'ffi'
local weapons = {}

local ARCHIVE = win.ansiToUtf8(getGameDirectory()) .. '\\frontend.zip'
local SAVED   = G.root .. '\\data\\hud\\weapons.json'
local PLACE   = 'frontend/svelte_js/'
local PAGE    = '-936783415/8555952' -- код страницы, по которому составлена таблица в cef\hud.js: сумма и размер
local LIMIT   = 40000000
local PIECE, OVERLAP, STEP = 524288, 256, 65536 -- по сколько байт читать код страницы: он большой, а кадр короткий

-- weapons.icons: { ['0'] = 'fist-DWaJydUE.webp', ... } или nil: хватает имён из cef\hud.js

-- text: указатель на код страницы. Таблица в нём записана так:
--   p2={fist:0,brassknuckle:1,...}, m2={[p2.fist]:{default:i6e},[p2.brassknuckle]:{default:axe,future:q3e},...}
--   i6e=new URL(`assets/fist-DWaJydUE.webp`,...)
-- Короткие имена (p2, m2, i6e) при каждой сборке другие, поэтому ищем по словам, которые остаются.
function weapons.parse(text, size, rest)
    local files, numbers, table_ = {}, {}, nil
    local function cut(at, count)
        at = math.max(at, 0)
        return ffi.string(text + at, math.min(count, size - at))
    end
    for from = 0, size - 1, PIECE do
        local piece = cut(from, PIECE + OVERLAP)
        local at = 1
        while true do
            at = piece:find('=new URL(', at, true)
            if not at or at > PIECE then break end
            local file = piece:match('^=new URL%([`"\']%.?/?assets/([%w%._%-]+)[`"\']', at)
            local name = file and cut(from + at - 41, 40):match('[%w_$]+$')
            if name then files[name] = file end
            at = at + 9
        end
        at = piece:find('={fist:0,', 1, true)
        if at then
            local name, list = cut(from + at - 41, 40):match('[%w_$]+$'), cut(from + at, 30000):match('^%b{}')
            if name and list then
                local one = {}
                for word, number in list:gmatch('([%w_$]+):(%d+)') do one[word] = number end
                numbers[name] = one
            end
        end
        at = not table_ and piece:find('.fist]:{default:', 1, true)
        if at then table_ = cut(from + at - 41, 60000) end
        if rest then rest() end
    end
    local owner = table_ and table_:match('([%w_$]+)%.fist%]:{default:')
    local list = owner and numbers[owner]
    if not list then return end
    local icons, count = {}, 0
    local body = table_:sub((table_:find(owner .. '.fist]:{default:', 1, true)) - 1)
    local at = 1
    while true do
        local from, to, word, name = body:find('^,?%[[%w_$]+%.([%w_$]+)%]:{default:([%w_$]+)[^{}]*}', at)
        if not from then break end
        if list[word] and files[name] then icons[list[word]], count = files[name], count + 1 end
        at = to + 1
    end
    if icons['0'] and count >= 50 then return icons, count end
end

-- Запасной путь, если код страницы стал другим и таблицу в нём не найти: названия у картинок прежние, меняется хвост.
-- Одинаковых названий бывает два, для HUD рисуют картинку побольше.
function weapons.byName(known, list)
    local best = {}
    for name, item in pairs(list) do
        local base = name:match('^(.+)%-[%w_%-][%w_%-][%w_%-][%w_%-][%w_%-][%w_%-][%w_%-][%w_%-]%.webp$')
        if base and (not best[base] or item.size > list[best[base]].size) then best[base] = name end
    end
    local icons, count = {}, 0
    for id, name in pairs(known) do
        local base = name:match('^(.+)%-[%w_%-][%w_%-][%w_%-][%w_%-][%w_%-][%w_%-][%w_%-][%w_%-]%.webp$')
        local file = list[name] and name or base and best[base]
        if file then icons[id], count = file, count + 1 end
    end
    if icons['0'] then return icons, count end
end

-- Таблица из cef\hud.js: имена, с которыми вышла эта версия.
function weapons.known()
    local text = U.fs.read(G.root .. '\\hud\\cef\\hud.js') or ''
    local from = text:find('const weaponAssets = {', 1, true)
    local icons = {}
    for id, name in (from and text:sub(from):match('%b{}') or ''):gmatch('"(%d+)": "([%w%._%-]+)"') do icons[id] = name end
    return icons
end

local function good(icons)
    if type(icons) ~= 'table' then return false end
    for id, name in pairs(icons) do
        if type(id) ~= 'string' or not id:find('^%d+$') or type(name) ~= 'string' or not name:find('^[%w%._%-]+$') then return false end
    end
    return icons['0'] ~= nil
end

local function saved()
    local text = U.fs.read(SAVED)
    local data = text and U.json.decode(text)
    if type(data) == 'table' and type(data.page) == 'string' and good(data.icons) then return data end
end

local function look(source, rest)
    local list, why = zip.list(source)
    if not list then return why end
    local files, page = {}, nil
    for _, item in ipairs(list) do
        local name = item.name:gsub('\\', '/')
        if name:sub(1, #PLACE) == PLACE then
            name = name:sub(#PLACE + 1)
            if name:sub(1, 7) == 'assets/' then files[name:sub(8)] = item
            elseif name == 'main.bundle.js' then page = item end
        end
    end
    if not page or not next(files) then return 'в frontend.zip нет страницы игры' end
    local sign = page.crc .. '/' .. page.size
    weapons.sign = sign -- по нему в отчёте видно, какой у человека интерфейс
    local before = saved()
    if sign == PAGE then return weapons.icons and weapons.set(nil) or nil end -- имена из cef\hud.js как раз от него
    if before and before.page == sign then return end -- его уже читали, таблица взята из SAVED
    rest()

    local known = weapons.known()
    local icons, count, how
    if page.size <= LIMIT then
        -- на такой кусок игре может не хватить памяти, это тоже ошибка
        local ok, text, size = pcall(zip.unpack, source, page, rest, STEP)
        if ok and text then
            icons, count = weapons.parse(text, size, rest)
            how = 'из кода игры'
        else
            why = tostring(ok and size or text)
        end
    end
    if icons then
        for id, name in pairs(icons) do if not files[name] then icons[id] = nil end end
    end
    if not good(icons) then
        icons, count = weapons.byName(known, files)
        how = 'по названиям'
    end
    if not good(icons) then return why or 'не нашёл картинки оружия' end
    U.fs.write(SAVED, U.json.encode { page = sign, icons = icons })
    weapons.set(icons)
    U.log(('картинки оружия: интерфейс игры обновился, взял имена %s, %d'):format(how, count))
end

-- fresh: страница этого ещё не получила. Отправит hud.tick, когда HUD на экране.
function weapons.set(icons) weapons.icons, weapons.fresh = icons, true end

-- Для страницы, её понимает cef\hud.js.
function weapons.code()
    return ('window.__gtWeapons=%s;if(window.setHudWeapons)window.setHudWeapons(window.__gtWeapons);\n')
        :format(weapons.icons and U.json.encode(weapons.icons) or 'null')
end

-- Ошибка здесь HUD не роняет: останутся прежние имена, а чего нет, того страница не покажет.
function weapons.start()
    local source = win.reader(ARCHIVE)
    if not source then return U.log('картинки оружия: нет файла frontend.zip') end
    local ok, why = pcall(look, source, function() wait(0) end)
    source.close()
    if why then U.log('картинки оружия: ' .. tostring(why)) end
    return ok
end

local before = saved()
weapons.icons = before and before.icons -- с этими страница начнёт, а start проверит, не устарели ли
return weapons
