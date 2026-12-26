-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Спидометр «Космос»: когда показывать, откуда взять числа и что делать, если не вышло. Рисует его игра, видеокартой:
-- cosmo_scene.lua решает, что где находится, cosmo_draw.lua отдаёт это Direct3D. Браузер Аризоны рисует процессором и такое
-- не потянет, поэтому страница (cef\cosmo.js) только говорит, что знает о машине, и прячет обычный спидометр.
-- Пока выбран обычный, ничего из этого не загружено.
local G, hud = ...
local U = G.util
local raw = require 'mimgui'
local cfg = hud.cfg

local cosmo = {}
local scene           -- появляется, когда «Космос» выбрали
local told = {}       -- последнее, что сказала страница о машине
local car = {}        -- что показываем сейчас
local seen, clear = 0, 1 -- насколько видно приборку и насколько эффекты, 0..1
local last -- когда рисовали прошлый кадр
local drawnFor, tries = 0, 0
local state = 'idle'  -- idle картинки ещё не загружены, draw всё готово, off не вышло
local KMH = 179.28625 / 50 -- та же скорость, что считает hud.js
local PROOF = 20      -- сек за рулём, после которых новая сборка проверена

local WHY = {
    file    = 'нет файла cosmo.bin или он испорчен, обнови тулс ещё раз',
    shader  = 'видеокарта не приняла шейдеры',
    memory  = 'видеокарта не взяла картинки',
    refused = 'видеокарта отказалась рисовать',
    later   = 'видеокарта всё время занята',
}

------------------------------------------------------------- проба и ошибки

-- Первые секунды каждой новой версии пробные. Если игра за это время оборвётся, при следующем запуске вернётся обычный
-- спидометр. Отметка стоит, только пока мы занимаем видеокарту: пешком её нет, и чужой вылет на спидометр не спишется.
-- На диск пишем сразу: при вылете будет поздно.
local function trial(on)
    if on and cfg.cosmo.proven == G.version or cfg.cosmo.trial == on then return end
    cfg.cosmo.trial = on
    G.store.save()
    G.store.flush()
end

function cosmo.start()
    if not cfg.cosmo.trial then return end
    cfg.cosmo.trial = false
    G.store.save()
    if cfg.speedoKind ~= 'cosmo' then return end
    cfg.speedoKind = 'usual'
    G.hello.later('прошлый запуск игры оборвался на космическом спидометре, поэтому я вернул обычный. Включить снова: /gomez, «HUD», «Вид спидометра».', 'HUD', 'warn')
end

function cosmo.pick(kind)
    if cfg.speedoKind == kind then return end
    cfg.speedoKind = kind
    state, tries, seen, last = 'idle', 0, 0, nil
    trial(false)
    G.store.save()
end

-- Не вышло: возвращаем обычный и в настройках, иначе всё это повторялось бы при каждой поездке.
local function fail(why)
    if WHY[why] then
        G.chat.warn('Космический спидометр не включился: ' .. WHY[why] .. '. Вернул обычный', 'HUD')
    else
        U.log('космический спидометр: ' .. tostring(why))
        G.chat.warn('Ошибка в космическом спидометре, она записана в moonloader.log. Вернул обычный', 'HUD')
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
    local js, wanted = r.env.HudApi.js, cfg.speedoKind == 'cosmo'
    if page and (page.run ~= r or not r.env.HudApi.ready()) then page = nil end -- страницу или двигатель перезагрузили
    if not wanted then
        if page then
            page = nil
            js('if(window.__gtCosmoDispose)window.__gtCosmoDispose();')
        end
        if scene then -- картинки видеокарте больше не нужны
            scene.draw.free()
            scene = nil
        end
        return
    end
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
        js(('if(window.__gtCosmo)window.__gtCosmo.hide(%s);'):format(tostring(on)))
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

-- Машина, которую ты ведёшь, или nil.
local function driven()
    if isPauseMenuActive() or not isSampAvailable() or not isCharInAnyCar(PLAYER_PED) then return end
    local id = storeCarCharIsInNoSave(PLAYER_PED)
    return getDriverOfCar(id) == PLAYER_PED and id or nil
end

-- Показания: чего страница не знает (нет моста или её только что перезагрузили), то берём у игры или не показываем.
local READINGS = { 'fuel', 'maxFuel', 'mileage', 'doors', 'lights', 'engine', 'left', 'right' }
local NOTHING = {}
local function read(id)
    local known = told.on and told or NOTHING
    for _, name in ipairs(READINGS) do car[name] = known[name] end
    car.speed = getCarSpeed(id) * KMH
    car.hp, car.maxHp = known.hp or getCarHealth(id), known.maxHp or 1000
end

local function press()
    keys.gas, keys.brake = isButtonPressed(PLAYER_HANDLE, GAS), isButtonPressed(PLAYER_HANDLE, BRAKE)
    keys.steer = U.clamp((tonumber((getPadState(PLAYER_HANDLE, STEER))) or 0) / 128, -1, 1)
end

-------------------------------------------------------------------- рисование

local gap = 1 / 60
local cursorFor = 0 -- сколько секунд курсор виден, пока ты давишь на газ
local held -- число с ползунка, пока его держат: { поле, значение }

local function look()
    local function value(field, usual)
        return U.clamp(tonumber(held and held[1] == field and held[2] or cfg.cosmo[field]) or usual, 0, 100) / 100
    end
    local size = cfg.smooth ~= false and U.clamp(tonumber(hud.shownSpeedo or cfg.speedo) or 100, 50, 200) / 100 or 1
    return { size = size * (told.compact and 0.72 or 1), fx = value('fx', 100), dense = value('dense', 35), seen = seen, clear = clear, map = told.map }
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
    local now = os.clock()
    local dt = last and U.clamp(now - last, 0, 0.1) or 0
    last = now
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
        scene.reset()
        return
    end
    if id then read(id) end
    local settings = look()
    scene.step(gap, car, keys, settings.fx)
    trial(true)
    if settle(scene.draw.frame(function(w, h) scene.paint(w, h, car, settings) end)) then
        G.blur.again() -- меню открыто: мы под его размытым фоном, как и вся игра
        drawnFor = drawnFor + dt
        if drawnFor > PROOF and cfg.cosmo.proven ~= G.version then
            cfg.cosmo.trial, cfg.cosmo.proven = false, G.version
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
    if cfg.speedoKind ~= 'cosmo' or not G.events.alive('hud') then return false end
    if seen > 0 then return true end
    local ok, need = pcall(needed)
    return ok and need
end, G.ui.before, function()
    if not safely(function()
        if not scene then scene = G.load('hud/cosmo_scene') end
        draw()
    end) then seen, last = 0, nil end
end)
sub.HideCursor = true

G.events.on('hud', 'onD3DDeviceLost', function() if scene then scene.draw.lost() end end)

-- Блок выключают или скрипт закрывается: это не вылет, проба засчитана. Видеокарте возвращаем всё.
function cosmo.stop()
    trial(false)
    if scene then
        pcall(scene.draw.free)
        scene.reset()
    end
    page, last, seen, state, drawnFor = nil, nil, 0, 'idle', 0
end

-------------------------------------------------------------------- из меню

cosmo.KINDS = { { 'usual', 'Обычный' }, { 'cosmo', 'Космос' } }

-- show: только показать, пока держат ползунок.
function cosmo.set(field, value, show)
    held = show and { field, value } or nil
    if show then return end
    cfg.cosmo[field] = value
    G.store.save()
end

-- Как дела одной строкой: текст и цвет.
function cosmo.status()
    if seen > 0 then return ('рисует видеокарта, в игре %d кадров/с'):format(U.round(raw.GetIO().Framerate)), 'ok' end
    if state == 'off' then return 'не вышло', 'err' end
    return 'готов, садись за руль', 'ok'
end

return cosmo
