-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Записная книжка машин: сколько каждая едет на пределе, сколько у неё HP и как её зовут. По этим числам спидометр понимает,
-- где у этой машины конец шкалы: у одной 520, у другой 180. Учится сама: держишь газ, а скорость больше не растёт, значит,
-- это предел. Читаем только то, что игра и так знает о твоей машине, серверу ничего не шлём.
local G, hud = ...
local U = G.util
local base = hud.carbase -- общая база с GitHub: названия и пределы для начала
local max, min, floor, ceil = math.max, math.min, math.floor, math.ceil

local cars = {}
-- list: { model, plate, name, title, top, sure, seen, hp, used }
--   name как машину зовёт игра, title как назвал ты; sure: предел измерили на ней самой, а не взяли у такой же
--   sign, stock: каким был хендлинг модели, когда мерили. Обновление его поменяло: предел пересчитаем и проверим
local book = G.store.section('cars', { list = {} })

cars.KMH = 179.28625 / 50 -- та же скорость, что считает hud.js
local MOST = 80           -- сколько машин помним
local FIRST = 220         -- шкала, пока о машине ничего не известно
local LOWEST = 30         -- медленнее предел не бывает: это затор или стена
local GAS, BRAKE, STEER = 16, 14, 0

-------------------------------------------------------------------- кто это

-- Машина, которую ты ведёшь, или nil.
function cars.driven()
    if isPauseMenuActive() or not isSampAvailable() or not isCharInAnyCar(PLAYER_PED) then return end
    local id = storeCarCharIsInNoSave(PLAYER_PED)
    return getDriverOfCar(id) == PLAYER_PED and id or nil
end

-- Номерной знак сервер присылает, когда машина появляется рядом. По нему отличаем две одинаковые модели.
local plates = {}
G.events.samp('hud', 'onSetVehicleNumberPlate', function(id, text)
    text = U.trim(U.noColors(U.utf(text)):gsub('%c', ''))
    plates[id] = text ~= '' and U.cut(text, 16) or nil
end)
G.events.samp('hud', 'onVehicleStreamOut', function(id) plates[id] = nil end)

local function plateOf(car)
    local ok, id = sampGetVehicleIdByCarHandle(car)
    return ok and plates[id] or nil
end

local function nameOf(model)
    local ok, key = pcall(getNameOfVehicleModel, model)
    local text = ok and type(key) == 'string' and key ~= '' and getGxtText(key) or ''
    text = U.gxt((text:gsub('~.-~', '')))
    return text ~= '' and not text:find('%c') and not text:lower():find('missing') and U.cut(text, 24) or nil
end

local function usual(one) return base.about(one.model).name or one.name end -- название, пока ты не дал своё
function cars.title(one) return one.title or usual(one) or hud.handling.about(one.model).file or 'ID ' .. one.model end

-- Запись об этой машине. Второе: такая же модель, у которой можно взять числа для начала.
local function find(model, plate)
    local own, same
    for _, one in ipairs(book.list) do
        if one.model == model then
            if plate and one.plate == plate then return one end
            if not (plate and one.plate) and (not own or one.used > own.used) then own = one end
            if one.top and (not same or one.used > same.used) then same = one end
        end
    end
    return own, same
end

local function add(model, plate)
    local own, same = find(model, plate)
    if own then
        own.plate = own.plate or plate
        own.name = nameOf(model) or own.name -- до 1.19.2 русские названия записывались кракозябрами
        return own
    end
    if #book.list >= MOST then -- уходит та, на которой не ездили дольше всех
        local old = 1
        for i, one in ipairs(book.list) do if one.used < book.list[old].used then old = i end end
        table.remove(book.list, old)
    end
    own = { model = model, plate = plate, name = nameOf(model), top = same and same.top, sure = false, seen = 0, hp = 0, used = os.time() }
    table.insert(book.list, own)
    return own
end

-- Предела ещё нет, а в общей базе он есть: начинаем с него и проверим на ходу. Уже ехал быстрее: база не поможет.
local function begin(one)
    local file = hud.handling.about(one.model)
    if one.top and one.sign and file.sign and one.sign ~= file.sign then
        if one.stock and file.stock then one.top = floor(one.top * file.stock / one.stock + 0.5) end
        one.sure, one.seen, one.changed = false, min(one.seen or 0, one.top), true
    end
    one.sign, one.stock = file.sign or one.sign, file.stock or one.stock
    local top = not one.top and base.top(one.model)
    if top and top >= (one.seen or 0) then one.top, one.sure = top, false end
end

---------------------------------------------------------------------- поездка

-- ride: { id, model, one запись, since, last } и окно в полсекунды: { time, way, bad, steer }, means средние скорости окон
local ride
cars.now = nil -- что знаем о машине, которую ты ведёшь: { top конец шкалы, known, hp, one }

local function settle(one, mean)
    one.top, one.sure, one.changed = floor(mean + 0.5), true, nil
    one.seen = one.top
    G.store.save()
    G.toast.show(('Запомнил машину «%s»: до %d км/ч'):format(cars.title(one), one.top), 'ok', 4)
end

-- Очередные полсекунды. clean: газ держат, руль почти прямо, машина на дороге и не катится с горы.
local function learn(one, mean, clean)
    local before = ride.mean or 0
    ride.mean = mean
    if not clean or one.top and mean > one.top and mean < before - 0.5 then ride.means = {} return end -- разогнался с горы и теперь замедляется
    one.seen, ride.best = max(one.seen, floor(mean)), max(ride.best or 0, mean)
    local means = ride.means
    means[#means + 1] = mean
    if one.sure and mean > one.top then -- быстрее, чем думали: чуть-чуть поправляем, заметно быстрее учим заново
        if mean > one.top * 1.03 then one.sure = false else one.top = floor(mean + 0.5) end
    end
    if one.sure and ride.best > one.top * 0.95 then return end
    -- на малой скорости ждём дольше: там чаще мешают горки и другие машины. Ещё дольше, если предел знали и он вдруг ниже
    local need = one.sure and 12 or mean > 150 and 6 or 8
    if mean < LOWEST or #means < need then return end
    local low, high, sum = math.huge, 0, 0
    for i = #means - need + 1, #means do low, high, sum = min(low, means[i]), max(high, means[i]), sum + means[i] end
    if high - low <= max(1, mean * 0.004) then settle(one, sum / need) end
end

local function sample(car, dt, speed)
    local window = ride.window
    window.time, window.way = window.time + dt, window.way + speed * dt
    if not isButtonPressed(PLAYER_HANDLE, GAS) or isButtonPressed(PLAYER_HANDLE, BRAKE) or isCarInAirProper and isCarInAirProper(car) then window.bad = true end
    if getCarSpeedVector then
        local x, y, z = getCarSpeedVector(car)
        local whole = math.sqrt(x * x + y * y + z * z)
        if whole > 1 and math.abs(z) > whole * 0.05 then window.bad = true end
    end
    if math.abs(tonumber((getPadState(PLAYER_HANDLE, STEER))) or 0) > 40 then window.steer = window.steer + dt end
    if window.time < 0.5 then return end
    if ride.one then learn(ride.one, window.way / window.time, not window.bad and window.steer < window.time * 0.5) end
    ride.window = { time = 0, way = 0, steer = 0 }
end

-- Конец шкалы. Пока предел не известен, он чуть впереди лучшей скорости и растёт ступеньками. Знаем сток: сразу даём
-- запас на тюнинг, но и это не потолок.
local function scale(one)
    if one and one.top and (one.sure or one.top >= one.seen) then return one.top, true end
    local stock = one and base.stock(one.model)
    return max(stock and floor(stock * hud.handling.TUNED) or FIRST, ceil((one and max(one.seen, one.top or 0) or 0) * 1.06 / 20) * 20), false
end

local function leave()
    if ride and ride.one then G.store.save() end
    ride, cars.now = nil, nil
end

-- Каждый кадр, какой бы спидометр ни был выбран.
function cars.tick(now)
    local car = cars.driven()
    if not car then
        if ride and not isPauseMenuActive() then leave() end
        return
    end
    local model = getCarModel(car)
    if not ride or ride.id ~= car or ride.model ~= model then
        leave()
        ride = { id = car, model = model, since = now, last = now, means = {}, window = { time = 0, way = 0, steer = 0 } }
    end
    local dt = U.clamp(now - ride.last, 0, 0.1)
    ride.last = now
    local speed, hp = getCarSpeed(car) * cars.KMH, getCarHealth(car)
    if not ride.one then
        local plate = plateOf(car)
        local own, same = find(model, plate)
        ride.hint = own or same
        if own or now - ride.since > 3 and speed > 20 then -- просто посидел в чужой: в книжку она не попадёт
            ride.one = own or add(model, plate)
            ride.one.plate = ride.one.plate or plate
            ride.one.used = os.time()
        elseif not same then
            ride.hint = { model = model, seen = 0 }
        end
        begin(ride.one or ride.hint)
    end
    sample(car, dt, speed)
    local one = ride.one
    if one and hp > (one.hp or 0) and hp < 100000 then one.hp = floor(hp) end
    local top, known = scale(one or ride.hint)
    if not known and speed * 1.02 > top then top = ceil(speed * 1.06 / 20) * 20 end
    local mine = cars.now or {}
    mine.top, mine.known, mine.hp, mine.one, mine.model, mine.speed = top, known, one and one.hp or 0, one, model, speed
    mine.mode = hud.mode.of(car)
    cars.now = mine
end

-- Конец шкалы и стиль езды для страницы: по шкале обычный спидометр красит цифры и заполняет полоску. nil: нового нет.
local said
function cars.code(always)
    local now = cars.now
    local text = now and ("[%d,%s,%d,'%s',%s]"):format(now.top, tostring(now.known), now.hp, now.mode.style or '', tostring(now.mode.drift or false)) or said
    if not text or text == said and not always then return end
    said = text
    return ('window.__gtCarNow=%s;if(window.__gtCar)window.__gtCar.apply(null,window.__gtCarNow);\n'):format(text)
end

function cars.stop() leave() end

---------------------------------------------------------------------- из меню

-- Последние сверху.
function cars.all()
    local list = U.copyList(book.list)
    table.sort(list, function(a, b)
        if a.used ~= b.used then return a.used > b.used end
        return a.model < b.model
    end)
    return list
end

function cars.rename(one, title)
    title = U.trim(title)
    one.title = title ~= '' and title ~= usual(one) and title or nil
    G.store.save()
end

function cars.again(one)
    one.top, one.sure, one.seen, one.hp, one.changed = nil, false, 0, 0, nil
    if ride then ride.means = {} end
    G.store.save()
end

function cars.forget(one)
    for i, item in ipairs(book.list) do
        if item == one then table.remove(book.list, i) break end
    end
    if ride and ride.one == one then ride.one, ride.hint, ride.since = nil, nil, os.clock() end
    G.store.save()
end

return cars
