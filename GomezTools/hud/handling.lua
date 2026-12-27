-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Хендлинг самой игры: сколько каждая модель едет в стоке. Лежит в папке игры, arizona\handling.cfg, лаунчер меняет его с
-- обновлениями, поэтому читаем заново при каждом запуске и ничего в нём не правим. Какая модель каким хендлингом едет,
-- написано рядом, в vehicles.ide. Это только сток: с тюнингом машина едет быстрее, пределом это число не бывает.
local G = ...
local U, win = G.util, G.win
local bit = require 'bit'
local handling = { models = {}, lines = 0, count = 0 }
handling.TUNED = 1.42 -- во столько раз быстрее стока машина с TT2

local GAME = getGameDirectory()
local LIMIT = 8000000
local MAXSPEED = 0x1000000 -- флаг хендлинга: машину держит ограничитель, а не воздух
local BIKE = 0x1000000     -- флаг модели
local NOTCAR = 0xE000000   -- вертолёт, самолёт, лодка: у них скорость считается иначе

local function text(place, file)
    local data = U.fs.read(GAME .. place .. file)
    return data and #data <= LIMIT and data or nil
end

-- Сколько машина едет на самом деле. Число max в файле не каждая набирает: на скорости мотор упирается в воздух.
-- Сверено по измеренным скоростям 12 машин Аризоны, расходится меньше чем на процент.
function handling.stock(max, force, drag, model, flags)
    if bit.band(model, NOTCAR) ~= 0 or max <= 0 then return end
    local r = drag > 0 and math.min(force / drag, 60) or 60
    local top
    if bit.band(flags, MAXSPEED) ~= 0 then top = (65 - 0.118 * r) * math.sqrt(r)
    else top = 49.5 * math.sqrt(r) * (bit.band(model, BIKE) ~= 0 and 0.92 or 1) end
    return math.floor(math.min(max, top) + 0.5)
end

-- handling.cfg -> { ИМЯ -> { stock, sign } }. Знаки ; % ! $ ^ в начале строки: пояснения, лодки, мотоциклы, самолёты, анимации.
function handling.parse(data)
    local list, count = {}, 0
    for line in data:gmatch('[^\r\n]+') do
        if line:find('^%s*[%w_]') then
            local p = {}
            for word in line:gmatch('%S+') do p[#p + 1] = word end
            local drag, max, force = tonumber(p[4]), tonumber(p[13]), tonumber(p[14])
            local model, flags = tonumber(p[32] or '', 16), tonumber(p[33] or '', 16)
            if drag and max and force and model and flags and #p >= 36 then
                local stock = handling.stock(max, force, drag, model, flags)
                local name = p[1]:upper()
                if not list[name] then count = count + 1 end
                list[name] = { stock = stock and stock >= 20 and stock <= 1500 and stock or nil, sign = ('%g/%g/%g/%x'):format(max, force, drag, flags) }
            end
        end
    end
    return list, count
end

-- vehicles.ide -> { номер модели -> { file, handling } }: 411, infernus, infernus, car, INFERNUS, ...
function handling.ide(data, list)
    for line in data:gmatch('[^\r\n]+') do
        local id, file, kind, name = line:match('^%s*(%d+)[%s,]+([%w_%-]+)[%s,]+[%w_%-]+[%s,]+([%a_]+)[%s,]+([%w_%-]+)')
        id = tonumber(id)
        if id and id >= 400 and id <= 30000 and kind then list[id] = { file = file, handling = name:upper() } end
    end
end

function handling.load()
    local cars, count, at
    for _, place in ipairs { '\\arizona\\', '\\data\\' } do
        local data = text(place, 'handling.cfg')
        if data then
            cars, count = handling.parse(data)
            if count > 0 then
                local item = win.scan(win.ansiToUtf8(GAME .. place), 'handling.cfg')
                item = item and item()
                at = item and win.unixTime(item.time)
                break
            end
        end
    end
    local ide = {}
    for _, place in ipairs { '\\data\\', '\\core_game\\', '\\arizona\\' } do
        local data = text(place, 'vehicles.ide')
        if data then handling.ide(data, ide) end
    end
    local models, known = {}, 0
    for id, one in pairs(ide) do
        local car = cars and (cars[one.handling] or cars[one.file:upper()])
        models[id] = { file = one.file:upper(), stock = car and car.stock, sign = car and car.sign }
        if car and car.stock then known = known + 1 end
    end
    handling.models, handling.lines, handling.count, handling.at = models, count or 0, known, at
end

local NOTHING = {}
function handling.about(model) return handling.models[model] or NOTHING end

local ok, why = pcall(handling.load)
if not ok then U.log('хендлинг: ' .. tostring(why)) end
return handling
