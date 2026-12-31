-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Спидометры «Космос», «Зима» и «Сакура»: когда показывать, откуда взять числа и что делать, если не вышло. Рисует их игра,
-- видеокартой: что где находится, решает своя сцена (cosmo_scene.lua, winter_scene.lua, sakura_scene.lua), Direct3D её отдаёт
-- cosmo_draw.lua. Браузер Аризоны рисует процессором и такое не потянет, поэтому страница (cef\cosmo.js) только говорит, что
-- знает о машине, и прячет обычный спидометр.
-- Пока выбран обычный, ничего из этого не загружено.
local G, hud = ...
local U = G.util
local raw = require 'mimgui'
local cfg = hud.cfg

local cosmo = {}
local LIFT = { cosmo = 0.23, winter = 0.24, sakura = 0.275 } -- насколько приборка выше своей середины, в её ширинах
local look -- размер и сила эффектов, ниже
local KINDS = { -- виды, которые рисует видеокарта. Настройки каждого лежат в cfg под тем же именем
    cosmo  = { scene = 'hud/cosmo_scene',  file = 'cosmo.bin',  name = 'Космический спидометр', at = 'космическом спидометре' },
    winter = { scene = 'hud/winter_scene', file = 'winter.bin', name = 'Зимний спидометр',      at = 'зимнем спидометре' },
    sakura = { scene = 'hud/sakura_scene', file = 'sakura.bin', name = 'Спидометр «Сакура»',    at = 'спидометре «Сакура»' },
}
local scene, sceneKind -- появляется, когда такой вид выбрали
local told = {}       -- последнее, что сказала страница о машине
local car = { speed = 0 } -- что показываем сейчас
local seen, clear = 0, 1 -- насколько видно приборку и насколько эффекты, 0..1
local last -- когда рисовали прошлый кадр
local drawnFor, tries = 0, 0
-- Поездка для снимка машины. number которая она, look как машина выглядит и lookAt с каких пор, taken какой её сняли и takenAt
-- когда, left когда вышел, blind сколько раз машину не удалось прочитать
local ride = { number = 0 }
local state = 'idle'  -- idle картинки ещё не загружены, draw всё готово, off не вышло
local shots = 0          -- сколько машин сняли за этот запуск
local PROOF = 20      -- сек за рулём, после которых новая сборка проверена

local WHY = {
    file    = 'нет файла %s или он испорчен, обнови тулс ещё раз',
    shader  = 'видеокарта не приняла шейдеры',
    memory  = 'видеокарта не взяла картинки',
    room    = 'игре не хватило памяти. Перезайди в игру и включи снова',
    refused = 'видеокарта отказалась рисовать',
    later   = 'видеокарта всё время занята',
}

------------------------------------------------------------- проба и ошибки

-- Настройки выбранного вида. nil: выбран обычный.
local function mine() return KINDS[cfg.speedoKind] and cfg[cfg.speedoKind] end

local function write() G.store.save() G.store.flush() end -- записать на диск сразу: при вылете будет поздно

-- Первые секунды каждой новой версии пробные. Если игра за это время оборвётся два раза подряд, при следующем запуске
-- вернётся обычный спидометр: один раз это мог быть и обычный выход, игра часто закрывается сразу, не предупредив скрипты.
-- Отметка стоит, только пока мы занимаем видеокарту: пешком её нет, и чужой вылет на спидометр не спишется.
local STRIKES = 2
local function trial(on)
    local my = mine()
    if not my or on and (my.proven == G.version or G.events.left()) or my.trial == on then return end
    my.trial = on
    write()
end

G.events.atLeave(function() trial(false) end)

function cosmo.start()
    local broken = cfg.winter.shooting
    if broken ~= '' then -- оборвалось, пока снимали машину: спидометр ни при чём, больше не снимаем только эту модель
        cfg.winter.shooting, cfg.winter.skip[broken] = '', true
        for id in pairs(KINDS) do cfg[id].trial, cfg[id].strikes = false, nil end
        G.store.save()
        G.hello.later('прошлый запуск игры оборвался, когда я снимал машину с ID ' .. broken .. ' для спидометра. Больше её не снимаю, вместо неё будет картинка.', 'HUD', 'warn')
    end
    for id, kind in pairs(KINDS) do
        if cfg[id].trial then
            local strikes = (tonumber(cfg[id].strikes) or 0) + 1
            cfg[id].trial, cfg[id].strikes = false, strikes < STRIKES and strikes or nil
            G.store.save()
            U.log(('%s: прошлый запуск игры оборвался на пробе, раз подряд: %d'):format(kind.name, strikes))
            if strikes >= STRIKES and cfg.speedoKind == id then
                cfg.speedoKind = 'usual'
                G.hello.later(('игра два раза подряд оборвалась на %s, поэтому я вернул обычный. Включить снова: /gomez, «HUD», «Вид спидометра».'):format(kind.at), 'HUD', 'warn')
            end
        end
    end
end

local function drop() -- картинки видеокарте больше не нужны
    if not scene then return end
    if scene.shot then pcall(scene.shot.free) end
    pcall(scene.draw.free)
    scene.reset()
    scene, sceneKind, car.view = nil, nil, nil
    ride = { number = ride.number }
end

function cosmo.pick(kind)
    if cfg.speedoKind == kind then return end
    trial(false)
    cfg.speedoKind = kind
    state, tries, seen, last, drawnFor = 'idle', 0, 0, nil, 0
    G.store.save()
end

-- Не вышло: возвращаем обычный и в настройках, иначе всё это повторялось бы при каждой поездке.
local function fail(why)
    local kind = KINDS[cfg.speedoKind] or KINDS.cosmo
    local known, all, most = pcall(G.win.room) -- в журнал всегда: по этой строке видно, хватило ли игре места
    U.log(('%s: %s. Свободно памяти %s МБ, самый большой кусок %s МБ'):format(kind.name, tostring(why), known and all or '?', known and most or '?'))
    if not WHY[why] and tostring(why):find('not enough memory', 1, true) then why = 'room' end
    if WHY[why] then
        G.chat.warn(('%s не включился: %s. Вернул обычный'):format(kind.name, WHY[why]:format(kind.file)), 'HUD')
    else
        G.chat.warn(kind.name .. ' не сработал, ошибка записана в moonloader.log. Вернул обычный', 'HUD')
    end
    cosmo.pick('usual')
    state = 'off'
end

------------------------------------------------------------------- страница

local page -- { run, on, pingAt }: какой странице уже отдан cosmo.js. nil: никакой

-- Мы внутри события игры, поэтому только запоминаем.
function cosmo.caught(value)
    if type(value) ~= 'table' or not page then return end
    if type(value.map) ~= 'table' or #value.map ~= 4 then value.map = nil end
    if value.map then value.map[5] = 0.10 end -- сколько эффектов остаётся над мини-картой
    told = value
end

local function tick(r, now)
    local js, wanted = r.env.HudApi.js, KINDS[cfg.speedoKind] ~= nil
    if page and (page.run ~= r or not r.env.HudApi.ready()) then page = nil end -- страницу или двигатель перезагрузили
    if not wanted then
        if page then
            page = nil
            js('if(window.__gtCosmoDispose)window.__gtCosmoDispose();')
        end
        drop()
        return
    end
    if scene and sceneKind ~= cfg.speedoKind then drop() end -- выбрали другой вид, прошлый отдаём
    if not r.env.HudApi.ready() then return end
    if not page then
        local code = U.fs.read(G.root .. '\\hud\\cef\\cosmo.js')
        if not code then return fail('file') end
        page = { run = r, pingAt = 0 }
        js(code)
    end
    -- Обычный прячем, только когда наш уже готов. Повторяем раз в две секунды: замолчим, и страница вернёт обычный.
    local on = state == 'draw'
    if page.on ~= on or now >= page.pingAt then
        page.on, page.pingAt = on, now + 2
        local place = 'null' -- над чем вставать плашке о машине: середина и верх приборки в долях экрана
        if on and scene and scene.place then
            local w, h = getScreenResolution()
            local at = scene.place(w, h, look().size)
            place = ("{kind:'%s',x:%.4f,y:%.4f}"):format(cfg.speedoKind, at.x, at.y - (LIFT[cfg.speedoKind] or 0.24) * at.w * w / h)
        end
        js(('window.__gtSpeedoPlace=%s;if(window.__gtCosmo)window.__gtCosmo.hide(%s);'):format(place, tostring(on)))
    end
end

local function safely(fn, ...)
    local ok, why = pcall(fn, ...)
    if not ok then fail(why) end
    return ok
end

-- Зовётся каждый кадр из hud.tick, вне событий игры: отсюда странице писать можно.
function cosmo.tick(r, now) safely(tick, r, now) end

---------------------------------------------------------------- машина и кнопки

local GAS, BRAKE, STEER = 16, 14, 0
local keys = { gas = false, brake = false, steer = 0 }

local driven = hud.cars.driven

-- Показания: чего страница не знает (нет моста или её только что перезагрузили), то берём у игры или не показываем.
local READINGS = { 'fuel', 'maxFuel', 'mileage', 'doors', 'lights', 'engine', 'left', 'right' }
local NOTHING = {}
local function read(id)
    local known = told.on and told or NOTHING
    for _, name in ipairs(READINGS) do car[name] = known[name] end
    car.speed = getCarSpeed(id) * hud.cars.KMH
    local own = hud.cars.now or NOTHING -- что записано об этой машине, см. cars.lua
    car.top, car.known = own.top, own.known
    car.mode = own.mode or NOTHING -- стиль езды, см. mode.lua
    car.hp, car.maxHp = known.hp or getCarHealth(id), math.max(known.maxHp or 1000, own.hp or 0)
end

-- Камера игры: снег, лепестки и космос вокруг экрана живут в мире, см. lens.lua. Чего игра не говорит, без того обойдёмся:
-- тогда камера как будто всё время сзади машины.
local sight = { at = { 0, 0, 0 }, front = { 0, 1, 0 }, car = { 0, 0, 0 }, move = { 0, 0, 0 }, focal = 1.9 }
local blind, misses, focalAt = false, 0, 0 -- blind: камеру прочитать нельзя, больше не пробуем
local function put(to, x, y, z)
    x, y, z = tonumber(x), tonumber(y), tonumber(z)
    if not (x and y and z and math.abs(x) < 1e6 and math.abs(y) < 1e6 and math.abs(z) < 1e6) then error('не числа', 0) end -- сюда же и nan
    to[1], to[2], to[3] = x, y, z
end

-- Насколько картинка игры крупнее, чем при угле в 90 градусов: меряем по точке впереди и точке чуть выше неё.
local function measure(h, clock)
    if clock < focalAt or not convert3DCoordsToScreen then return end
    focalAt = clock + 0.4
    local at, to = sight.at, sight.front
    local x, y, z = at[1] + to[1] * 20, at[2] + to[2] * 20, at[3] + to[3] * 20
    local flat = math.sqrt(to[1] * to[1] + to[2] * to[2])
    if flat < 0.5 then return end
    local _, y1 = convert3DCoordsToScreen(x, y, z) -- вверх от взгляда камеры, а не вверх вообще
    local _, y2 = convert3DCoordsToScreen(x - to[1] * to[3] / flat * 3, y - to[2] * to[3] / flat * 3, z + flat * 3)
    local focal = tonumber(y1) and tonumber(y2) and (y1 - y2) / (h / 2) / (3 / 20)
    if focal and focal > 0.8 and focal < 6 then sight.focal = focal end
end

local function watch(id, h, clock)
    put(sight.car, getCarCoordinates(id))
    if car.speed > 4 then put(sight.move, getCarSpeedVector(id)) else put(sight.move, 0, 0, 0) end -- стоя она дрожит и направления не имеет
    put(sight.at, getActiveCameraCoordinates())
    local x, y, z = getActiveCameraPointAt()
    x, y, z = x - sight.at[1], y - sight.at[2], z - sight.at[3]
    local n = math.sqrt(x * x + y * y + z * z)
    if not (n > 0.001) then error('никуда не смотрит', 0) end
    put(sight.front, x / n, y / n, z / n)
    measure(h, clock)
end

-- Всё, что о машине знает только сама игра.
local function feel(id, h, clock)
    car.air = isCarInAirProper and isCarInAirProper(id) or false
    if not blind then -- не вышло в одном кадре: остаётся то, что было в прошлом
        local ok, why = pcall(watch, id, h, clock)
        misses = ok and 0 or misses + 1
        if ok then car.sight = sight elseif misses >= 60 then
            blind, car.sight = true, nil
            U.log('спидометр: камеру игры не прочитать, эффекты без неё: ' .. tostring(why))
        end
    end
    local heading = getCarHeading and math.rad(tonumber(getCarHeading(id)) or 0)
    local move = sight.move
    local along = heading and -math.sin(heading) * move[1] + math.cos(heading) * move[2] or 0
    car.back = car.sight and along < -0.3 * math.sqrt(move[1] * move[1] + move[2] * move[2]) or false
end

local function press()
    keys.gas, keys.brake = isButtonPressed(PLAYER_HANDLE, GAS), isButtonPressed(PLAYER_HANDLE, BRAKE)
    keys.steer = U.clamp((tonumber((getPadState(PLAYER_HANDLE, STEER))) or 0) / 128, -1, 1)
end

-------------------------------------------------------- снимок твоей машины

-- Он один на «Зиму» и «Сакуру», поэтому и настройки у него общие, в cfg.winter: car, shooting, tested, skip.
-- Отметка на диске, какую модель снимаем: оборвётся игра, и в следующий раз её обойдём, см. cosmo.start. Когда машины одна
-- за другой снимаются без вылета, отметка до следующей версии больше не нужна.
local function mark(name)
    local my = cfg.winter
    if my.shooting == name or name ~= '' and my.tested == G.version then return end
    my.shooting = name
    if name ~= '' then write() else G.store.save() end
end

local function photo(id, clock)
    local shot, my = scene.shot, cfg.winter
    if not shot then return end
    if not id then
        ride.left = ride.left or clock
        return mark('')
    end
    local model = getCarModel(id)
    if ride.id ~= id or ride.model ~= model or ride.left and clock - ride.left > 60 then -- за минуту её могли поменять, снимаем снова
        ride = { id = id, model = model, since = clock, number = ride.number + 1, askAt = clock + 1.5 } -- тюнинг и краска доходят не сразу
    end
    ride.left = nil
    local name = tostring(model)
    local wanted = my.car and not my.skip[name]
    if wanted and clock >= ride.askAt then
        ride.askAt = clock + 1
        local look = shot.look(getCarPointer(id))
        if not look then ride.blind = (ride.blind or 0) + 1 end -- не читается: чуть подождём и покажем запасную
        if look ~= ride.look then ride.look, ride.lookAt = look, clock end
        -- перекрасили по дороге: ждём, пока цвет устоится. Есть машины, что переливаются всё время
        if look and look ~= ride.taken and (not ride.taken or clock - ride.lookAt > 2 and clock - ride.takenAt > 20) then
            ride.taken, ride.takenAt = look, clock
            shot.take(ride.number, function() return doesVehicleExist(id) and getCarPointer(id) or 0 end)
        end
    end
    if shot.busy() then
        mark(name)
        shot.step()
        if not shot.busy() then
            shots = shots + 1
            if shots >= 5 then my.tested = G.version end
            mark('')
        end
    end
    local own = shot.owner == ride.number
    car.view = wanted and own and shot.now or nil
    -- снимать не просили или не вышло: запасная картинка. Быстрой машине спорткар, остальным седан
    if car.view or wanted and not (own and shot.state == 'off') and not shot.tired() and (ride.blind or 0) < 3 then car.spare = nil else
        ride.spare = ride.spare or ((car.top or 0) > 260 and 'sport' or 'sedan')
        car.spare = ride.spare
    end
end

-------------------------------------------------------------------- рисование

local gap = 1 / 60
local cursorFor = 0 -- сколько секунд курсор виден, пока ты давишь на газ
local held -- число с ползунка, пока его держат: { поле, значение }

function look()
    local function value(field, usual)
        return U.clamp(tonumber(held and held[1] == field and held[2] or cfg.cosmo[field]) or usual, 0, 100) / 100
    end
    local my = mine()
    local around = cfg.speedoFx ~= false -- без эффектов остаётся одна приборка
    local size = cfg.smooth ~= false and U.clamp(tonumber(hud.shownSpeedo or cfg.speedo) or 100, 50, 200) / 100 or 1
    return { size = size * (told.compact and 0.72 or 1), fx = around and value('fx', 100) or 0, dense = value('dense', 35), power = my and my.power, seen = seen, clear = around and clear or 0, map = told.map }
end

-- Что ответила видеокарта. Игра свёрнута или картинки ещё грузятся: это не отказ, просто ждём.
local function settle(ok, why)
    if ok then
        tries = 0
    elseif why == 'later' and tries < 300 then
        tries = tries + 1
    elseif why ~= 'lost' and why ~= 'loading' then
        fail(why)
    end
    return ok
end

local function draw()
    local clock = os.clock()
    local dt = last and U.clamp(clock - last, 0, 0.1) or 0
    last = clock
    gap = gap + (dt - gap) * 0.2 -- часы игры идут рывками по миллисекунде, сглаживаем
    local id = driven()
    if not scene.draw.ready then -- шаг загрузки за кадр, обычный спидометр пока на месте
        trial(true)
        settle(scene.draw.frame())
        if scene and scene.draw.ready then
            state = 'draw'
            if not id then trial(false) end
        end
        return
    end
    if id then press() end
    local want = id and told.view ~= 'hidden' and (told.view == 'dim' and 0.4 or 1) or 0
    -- Открыто окно с курсором: оно рисуется под нами, поэтому уходим. Чат и наше меню не в счёт. А если курсор виден и
    -- на ходу с газом, Windows говорит о нём неправду, и дальше ему не верим.
    if want > 0 and cursorFor < 3 and not G.menu.open and G.win.cursorShown() and not sampIsChatInputActive() then
        if keys.gas then cursorFor = cursorFor + dt else want = 0 end
    end
    seen = seen + U.clamp(want - seen, -dt * 5, dt * 3)
    if seen <= 0 then
        if want == 0 then
            last = nil
            trial(false)
        end
        mark('')
        scene.reset()
        return
    end
    local w, h = getScreenResolution()
    if id then
        read(id)
        feel(id, h, clock)
    end
    photo(id, clock)
    local settings = look()
    scene.step(gap, car, keys, settings.fx, settings, w, h)
    trial(true)
    if settle(scene.draw.frame(function(w, h) scene.paint(w, h, car, settings) end)) then
        G.blur.again() -- меню открыто: мы под его размытым фоном, как и вся игра
        drawnFor = drawnFor + dt
        local my = mine()
        if my and drawnFor > PROOF and my.proven ~= G.version then
            my.trial, my.proven, my.strikes = false, G.version, nil
            G.store.save()
        end
    end
end
-- Внутри рисование зовёт Direct3D, а чужие перехватчики там могут звать Lua, см. cosmo_draw.lua.
jit.off(draw, true)

-- Картинки готовим заранее, пока ты ещё пешком: тогда первая поездка начинается без рывка.
local function early() return state == 'idle' and isSampAvailable() and sampIsLocalPlayerSpawned() and not isPauseMenuActive() end
local function needed() return driven() ~= nil or early() end

-- Рисуем раньше меню, острова и уведомлений: они остаются сверху.
local sub
sub = raw.OnFrame(function()
    if not KINDS[cfg.speedoKind] or scene and sceneKind ~= cfg.speedoKind or not G.events.alive('hud') then return false end
    if seen > 0 then return true end
    local ok, need = pcall(needed)
    return ok and need
end, G.ui.before, function()
    if not safely(function()
        if not scene then scene, sceneKind = G.load(KINDS[cfg.speedoKind].scene), cfg.speedoKind end
        draw()
    end) then seen, last = 0, nil end
end)
sub.HideCursor = true

G.events.on('hud', 'onD3DDeviceLost', function() if scene then scene.draw.lost() end end)

-- Блок выключают или скрипт закрывается: это не вылет, проба засчитана. Видеокарте возвращаем всё.
function cosmo.stop()
    trial(false)
    drop()
    mark('')
    page, last, seen, state, drawnFor = nil, nil, 0, 'idle', 0
end

-------------------------------------------------------------------- из меню

cosmo.KINDS = { { 'usual', 'Обычный' }, { 'cosmo', 'Космос' }, { 'winter', 'Зима' }, { 'sakura', 'Сакура' } }
cosmo.POWERS = { { 'light', 'Лёгкая' }, { 'mid', 'Средняя' }, { 'strong', 'Сильная' } }

-- Ползунки «Космоса». show: только показать, пока держат ползунок.
function cosmo.set(field, value, show)
    held = show and { field, value } or nil
    if show then return end
    cfg.cosmo[field] = value
    G.store.save()
end

-- Сила снега или лепестков.
function cosmo.setPower(kind, value)
    cfg[kind].power = value
    G.store.save()
end

-- Рисовать ли что-то вокруг приборки. Одно на все виды.
function cosmo.setAround(value)
    cfg.speedoFx = value
    G.store.save()
end

-- Показывать ли в приборке твою машину.
function cosmo.setCar(value)
    cfg.winter.car = value
    if value then cfg.winter.skip = {} end -- включили заново: пробуем и те, что не вышли
    G.store.save()
end

-- Как дела одной строкой: текст и цвет.
function cosmo.status()
    if seen > 0 then return ('рисует видеокарта, в игре %d кадров/с'):format(U.round(raw.GetIO().Framerate)), 'ok' end
    if state == 'off' then return 'не вышло', 'err' end
    if scene and not scene.draw.ready then return 'загружаю, это пара секунд', 'text3' end
    return 'готов, садись за руль', 'ok'
end

-- Что с твоей машиной в приборке: текст и цвет.
function cosmo.carStatus()
    if not cfg.winter.car then return 'выключена', 'text3' end
    if seen <= 0 or not scene or not scene.shot then return 'снимется, когда поедешь', 'text3' end
    if car.view then return 'снята из игры', 'ok' end
    if car.spare then return 'не вышло, показываю другую', 'warn' end
    return 'снимаю…', 'text2'
end

return cosmo
