-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Блок «Автонастройка»: сел за руль, и машина сама встаёт в нужный стиль езды, дрифт, гидравлику и стробоскопы.
-- Идея и названия пунктов из мода AutoTT (автор soqwerty), код свой.
--
-- Как это делается: нажимаем клавишу меню транспорта, окно от игрока прячем, читаем, что включено, и отвечаем только там,
-- где не так, как просили. Потом смотрим меню ещё раз: изменилось ли на самом деле. На ходу сервер не переключает, поэтому
-- нажимаем, только когда машина стоит, а поехала посреди настройки: закрываем меню и доделываем на остановке.
local G = ...
local U, E, window = G.util, G.events, G.window
local menu = G.load 'core/carmenu'

local KEY = 0x32         -- «2»: меню транспорта на Аризоне
local SERVICE = 0x33     -- «3»: оно же в служебной машине и с мигалкой, там на «2» бортовой компьютер
local START   = 0.6      -- столько ждём после посадки
local SETTLE  = 0.25     -- меню приходит несколькими кусками, берём последний
local ANSWER  = 3.5      -- столько ждём, пока меню откроется
local NEXT    = 1.5      -- и столько следующего окна после нажатого пункта. Опоздавшее тоже поймём
local BACK    = 0.5      -- а после закрытого внутреннего окна столько: чаще всего главное надо открывать заново
local PATIENT = 15       -- столько ждём, пока игрок допишет в чат или закроет окно
local WHOLE   = 45       -- дольше этого не возимся, что бы ни было
local STILL   = 1        -- км/ч: медленнее машина стоит
local CALM    = 0.5      -- и простоять она должна столько
local KMH     = 179.28625 / 50 -- как у спидометра
local MOST    = 24       -- и не отвечаем больше стольких раз

local M = {}

-- text: как пункт или вариант написан в меню сервера, маленькими буквами
M.ITEMS = {
    { id = 'sport', name = 'Стиль езды', text = menu.STYLE, list = { { 'keep', 'Не менять' }, { 'sport', 'Sport' }, { 'comfort', 'Comfort' } } },
    { id = 'drift', name = 'Дрифт-режим', text = menu.DRIFT, list = { { 'keep', 'Не менять' }, { 'on', 'Включать' }, { 'off', 'Выключать' } } },
    { id = 'hydro', name = 'Гидравлика', text = 'гидравлическая система', title = 'настройка гидравлики', list = { { 'keep', 'Не менять' }, { 'high2', 'Выше 2', 'сделать подвеску выше 2' },
        { 'high1', 'Выше 1', 'сделать подвеску выше 1' }, { 'standard', 'Обычная', 'вернуть стандартное значение' }, { 'low', 'Ниже', 'сделать подвеску ниже' } } },
    { id = 'strobe', name = 'Стробоскопы', text = 'стробоскопы', title = 'выбор режима', list = { { 'keep', 'Не менять' }, { 'off', 'Выключены', 'выключено' }, { 'chase1', 'Погоня 1', 'погоня 1' },
        { 'chase2', 'Погоня 2', 'погоня 2' }, { 'chase3', 'Погоня 3', 'погоня 3' }, { 'escort', 'Сопровождение', 'сопровождение' }, { 'patrol1', 'Патруль 1', 'патрулирование 1' }, { 'patrol2', 'Патруль 2', 'патрулирование 2' } } },
}
local byId = {}
for _, item in ipairs(M.ITEMS) do
    byId[item.id], item.byId = item, {}
    for _, one in ipairs(item.list) do item.byId[one[1]] = one end
end

G.legacy.import('tune', 'AutoTT', function()
    local text = U.fs.read(getWorkingDirectory() .. '\\config\\AutoTT.json')
    local old = text and U.json.decode(text)
    if type(old) ~= 'table' then return end
    local result = { auto = old.enabled ~= false }
    for _, item in ipairs(M.ITEMS) do if item.byId[old[item.id]] then result[item.id] = old[item.id] end end
    return result
end)

-- Сначала всё «Не менять»: пока игрок ничего не выбрал, скрипт сам ничего не нажимает.
local cfg = G.store.section('tune', { auto = true, sport = 'keep', drift = 'keep', hydro = 'keep', strobe = 'keep', panel = true, open = true, say = true })
M.cfg = cfg
for _, item in ipairs(M.ITEMS) do if not item.byId[cfg[item.id]] then cfg[item.id] = 'keep' end end

M.status, M.state = 'Ещё не настраивал', nil

function M.any()
    for _, item in ipairs(M.ITEMS) do if cfg[item.id] ~= 'keep' then return true end end
    return false
end

------------------------------------------------------------------ что написано в меню

local clean, rows, find = menu.clean, menu.rows, menu.find
M.rows = rows

local function missing(row)
    if not row then return true end
    for _, word in ipairs { 'не установлен', 'отсутств', 'недоступ', 'не доступ' } do if row.whole:find(word, 1, true) then return true end end
    return row.state:gsub('[%s|:%[%]]', '') == 'нет'
end

-- Что сейчас стоит по словам главного меню. nil: там этого не написано, надо смотреть внутри.
local function stateOf(id, row)
    local s = row.state
    if id == 'sport' then return s:find('%f[%a]sport%f[%A]') and 'sport' or s:find('%f[%a]comfort%f[%A]') and 'comfort' or nil end
    if id == 'drift' then
        local on = menu.drift(row)
        return on and 'on' or on == false and 'off' or nil
    end
    if id == 'hydro' then return s:find('стандарт', 1, true) and 'standard' or s:find('выше 2', 1, true) and 'high2' or s:find('выше 1', 1, true) and 'high1' or s:find('ниже', 1, true) and 'low' or nil end
    for value, one in pairs(byId.strobe.byId) do if one[3] and s:find(one[3], 1, true) then return value end end
end

local function chosen(row)
    local s = row.state
    if s:find('не выбран', 1, true) or s:find('неактив', 1, true) or s:find('не актив', 1, true) then return false end
    return s:find('выбран', 1, true) ~= nil or s:find('актив', 1, true) ~= nil
end

local function kindOf(title, list)
    title = clean(title)
    if title:find(menu.TITLE, 1, true) then return 'root' end
    if title:find('бортовой компьютер', 1, true) then return 'board' end
    if title:find(byId.hydro.title, 1, true) then return 'hydro' end
    if title:find(byId.strobe.title, 1, true) and find(list, 'выключено') then return 'strobe' end
end

------------------------------------------------------------------------------ машина

local function carNow()
    if not isSampAvailable() or not doesCharExist(PLAYER_PED) or not isCharInAnyCar(PLAYER_PED) then return end
    local car = storeCarCharIsInNoSave(PLAYER_PED)
    if doesVehicleExist(car) and getDriverOfCar(car) == PLAYER_PED then return car end
end

-- Вверх и вниз не считаем: после гидравлики машина качается на месте.
local function moving(car)
    local x, y
    if getCarSpeedVector then x, y = getCarSpeedVector(car) end
    return (x and math.sqrt(x * x + y * y) or getCarSpeed(car)) * KMH >= STILL
end

local engines = {} -- номер машины на сервере -> заведена ли
local function engineOf(car)
    local ok, id = sampGetVehicleIdByCarHandle(car)
    if ok then return engines[id] end
end
E.samp('tune', 'onSetVehicleParamsEx', function(id, params)
    if type(params) == 'table' and (params.engine == 0 or params.engine == 1) then engines[id] = params.engine == 1 end
end)
E.samp('tune', 'onVehicleStreamOut', function(id) engines[id] = nil end)

------------------------------------------------------------------------------- панель

-- Чего в этой машине нет: узнаём из любого открытого меню транспорта, своего или чужого.
local absent, absentCar = {}, nil

local function panelData()
    local list = {}
    for _, item in ipairs(M.ITEMS) do
        local items = {}
        for i, one in ipairs(item.list) do items[i] = { one[1], one[2] } end
        list[#list + 1] = { id = item.id, name = item.name, value = cfg[item.id], items = items, none = absent[item.id] or nil }
    end
    return { match = menu.TITLE, title = 'Автонастройка', button = 'Применить сейчас', none = 'нет в машине', open = cfg.open, auto = cfg.auto, rows = list }
end

local sentPanel
-- known: на странице это уже так, пересылать нечего.
function M.panel(known)
    local data = cfg.panel and panelData() or nil
    local text = data and U.json.encode(data)
    if text == sentPanel then return end
    sentPanel = text
    if known then window.quiet('tune', 'panel', data) else window.set('tune', 'panel', data) end
end

------------------------------------------------------------------------------ движок

local job, retry      -- что делаем сейчас, и чьи стробоскопы ждут двигателя
local down, held      -- до какого времени держим клавишу и какую
local menuKey = KEY   -- какой клавишей меню открывается в этой машине
local mine = false    -- этот ответ серверу отправили мы
local asked = false   -- просили применить прямо сейчас
local tail = 0        -- до этого времени окна меню ещё могут прийти вдогонку прерванной настройке
local shut            -- такое окно, его надо закрыть

local function release()
    if down then down = nil setVirtualKeyDown(held, false) end
end

local function reply(button, row)
    job.sends = job.sends + 1
    job.dialog = nil
    mine = true
    local ok, reason = pcall(sampSendDialogResponse, job.id, button, row and row.row or 0, row and U.cp(U.utf(row.input)) or '')
    mine = false
    if not ok then error(reason, 0) end
    job.till = os.clock() + NEXT
end

-- Прекратить. Если окно, которое мы спрятали, сервер ещё считает открытым, его надо закрыть.
local function drop(text, state)
    if not job then return end
    if job.dialog then pcall(reply, 0) elseif job.stage ~= 'wait' or job.parked and job.sends > 0 and os.clock() < job.quiet then tail = os.clock() + NEXT end
    release()
    job = nil
    if text then M.status, M.state = text, state end
end
M.drop = drop

local function start(car, only, before)
    local want, any = {}, false
    for _, item in ipairs(M.ITEMS) do
        if cfg[item.id] ~= 'keep' and (not only or only == item.id) then want[item.id], any = cfg[item.id], true end
    end
    retry = nil
    if not any then M.status, M.state = 'Всё стоит на «Не менять», поэтому ничего не нажимаю', nil return end
    local now = os.clock()
    job = { car = car, want = want, done = {}, changed = before and before.changed or {}, failed = before and before.failed or {}, only = only, entered = {},
        stage = 'wait', at = now + START, till = now + PATIENT, last = now + WHOLE, sends = 0, base = 0, tried = {}, key = menuKey, late = 0 }
    M.status, M.state = 'Настраиваю машину', nil
end

-- Едет: закрываем меню и ждём остановки. Сколько угодно, время настройки пока не идёт.
local function park(now)
    if job.dialog then reply(0) end
    if not job.parked then
        job.parked, job.quiet = true, now + NEXT -- до quiet сервер ещё может прислать окно на наш ответ, дальше их открывает игрок
        M.status, M.state = 'Жду, пока машина остановится', nil
    end
    job.stage, job.entered, job.base, job.again, job.back = 'wait', {}, job.sends, nil, nil
    job.at, job.till, job.last = math.max(job.at, now + CALM), now + PATIENT, now + WHOLE
end

-- Нажали, а машина поехала: сервер мог и отказать. Это не «не получилось», нажмём ещё раз.
local function forget()
    job.tried[job.touched] = true
    job.touched, job.pressed, job.looked = nil, nil, nil
end

local function title(id, value) return ('%s: %s'):format(byId[id].name, byId[id].byId[value][2]) end

local function finish()
    local changed, failed, later = job.changed, job.failed, job.later
    reply(0)
    if later then retry = { car = job.car, want = job.want.strobe, changed = changed, failed = failed } end
    job = nil
    if #failed > 0 then
        M.status, M.state = 'Не получилось: ' .. table.concat(failed, ', '), 'bad'
        if cfg.say then G.toast.show('Автонастройка: не получилось: ' .. table.concat(failed, ', '), 'warn', 5) end
    elseif later then M.status, M.state = 'Стробоскопы включу, когда заведёшь двигатель', nil
    elseif #changed > 0 then
        M.status, M.state = 'Готово. ' .. table.concat(changed, ', '), 'ok'
        if cfg.say then G.toast.show('Машина настроена. ' .. table.concat(changed, ', '), 'ok', 4) end
    else M.status, M.state = 'Всё уже стояло как надо', 'ok' end
end

-- С пунктом закончили. how: ok (стоит), fail, none (в машине такого нет), later (ждём двигатель)
local function close(id, how)
    job.done[id], job.again = true, nil
    if job.touched == id then job.touched = nil end
    if how == 'ok' and (job.pressed == id or job.tried[id]) then table.insert(job.changed, title(id, job.want[id]))
    elseif how == 'fail' then table.insert(job.failed, byId[id].name)
    elseif how == 'later' then job.later = true end
    job.pressed = nil
end

local function press(id, row)
    job.touched, job.pressed, job.drove = id, id, nil
    reply(1, row)
end

local function atRoot(list, rolling, now)
    local touched = job.touched
    if touched then -- нажимали: смотрим, что вышло. Внутренние окна проверяются сами, у них свои отметки
        local row = find(list, byId[touched].text)
        local state = row and stateOf(touched, row)
        if state == job.want[touched] then close(touched, 'ok')
        elseif job.drove then forget()
        elseif byId[touched].title and not state and job.pressed == touched and not job.looked then job.looked = true -- по главному меню не видно, заглянем внутрь ещё раз
        else close(touched, 'fail') end
    end
    if #list == 0 then for id in pairs(job.want) do if not job.done[id] then close(id, 'fail') end end end
    for _, item in ipairs(M.ITEMS) do
        local id, want = item.id, job.want[item.id]
        if want and not job.done[id] then
            local row = find(list, item.text)
            if missing(row) then close(id, 'none')
            elseif stateOf(id, row) == want then close(id, 'ok')
            elseif id == 'strobe' and not job.only and engineOf(job.car) == false then close(id, 'later')
            elseif rolling then return park(now)
            elseif item.title and (job.entered[id] or 0) >= 2 then close(id, 'fail') -- внутрь не пускает
            elseif item.title then
                job.stage, job.entered[id] = id, (job.entered[id] or 0) + 1
                return reply(1, row)
            elseif not stateOf(id, row) then close(id, 'fail') -- не поняли, что стоит: наугад не переключаем
            else
                return press(id, row)
            end
        end
    end
    finish()
end

local function atChild(list, id, rolling, now)
    if job.touched == id and job.drove then forget() end
    local row = find(list, byId[id].byId[job.want[id]][3])
    local how = missing(row) and 'fail' or chosen(row) and 'ok' or job.touched == id and 'fail'
    job.stage = 'root'
    if how then
        close(id, how)
        reply(0)
        job.till, job.back = os.clock() + BACK, true
        return
    end
    if rolling then return park(now) end
    job.looked = nil
    press(id, row)
end

local function safe()
    return not window.busy() and not window.at and not G.hotkeys.typing() and not sampIsCursorActive() and not G.win.cursorShown() and G.win.front()
end

E.samp('tune', 'onShowDialog', function(id, style, title, _, _, text)
    if id == 65535 then return end
    local list = rows(text, style)
    local kind = kindOf(title, list)
    if kind == 'root' then
        absent, absentCar = {}, carNow()
        for _, item in ipairs(M.ITEMS) do if missing(find(list, item.text)) then absent[item.id] = true end end
        M.panel()
    end
    if not job and kind and os.clock() < tail then
        window.hidden()
        shut = id
        return false
    end
    if not job or job.stage == 'wait' and (job.sends == 0 or job.parked and os.clock() > job.quiet) then return end
    local board = kind == 'board' and (job.key == KEY or os.clock() < job.late)
    if not kind or kind ~= 'root' and not board and kind ~= job.stage and kind ~= job.touched then
        if job.parked then return end
        job.dialog = nil
        drop('Сервер открыл другое окно, остановился', nil) -- чужое окно показываем игроку
        if kind then tail = 0 end -- бортовой показан: его следующие куски тоже не прячем
        return
    end
    window.hidden()
    job.parked = nil
    if kind == 'board' and job.key == SERVICE then return false end -- его последний кусок опоздал, мы это окно уже закрыли
    job.id, job.dialog, job.back = id, { list = list, kind = kind }, nil
    if job.stage == 'wait' then job.stage = kind end -- опоздало: клавишу нажимать уже не надо
    job.at, job.till = os.clock() + SETTLE, os.clock() + ANSWER
    return false
end)

E.samp('tune', 'onSendDialogResponse', function()
    if job and not mine and job.stage ~= 'wait' then
        job.dialog, job.stage = nil, 'wait'
        drop('Ты ответил в меню сам, остановился', nil)
    end
end)

E.samp('tune', 'onServerMessage', function(_, text)
    if job and job.touched == 'strobe' and clean(text):find('двигатель должен быть завед', 1, true) then job.cold = true end
end)

E.on('tune', 'onWindowMessage', function(message, key)
    if message == 0x100 and key == 0x1B and job and not job.parked then drop('Остановлено клавишей Esc', nil) end
end)

local function step(now)
    if down then
        if now < down then return end
        release()
    end
    if now > job.last or job.sends - job.base > MOST then return drop('Слишком долго, остановился', 'bad') end
    local rolling = moving(job.car)
    if rolling then job.drove = true end
    if job.cold then
        job.cold = nil
        close('strobe', job.only and 'fail' or 'later')
        job.stage, job.at, job.till = 'wait', now + 0.5, now + PATIENT
        return
    end
    if job.dialog then
        if now < job.at then return end
        local dialog = job.dialog
        if dialog.kind == 'board' then -- служебная машина: закрываем и открываем меню другой клавишей
            reply(0)
            menuKey, job.key, job.late = SERVICE, SERVICE, now + 1.5
            job.stage, job.at, job.till = 'wait', now + 0.4, now + PATIENT
            return
        end
        if dialog.kind == 'root' then job.stage = 'root' return atRoot(dialog.list, rolling, now) end
        return atChild(dialog.list, dialog.kind, rolling, now)
    end
    if job.stage == 'wait' then
        if rolling or job.parked and not safe() then return park(now) end
        if now > job.till then return drop('Не дождался, пока закроешь окно или чат', 'bad') end
        if now < job.at or not safe() then return end
        job.stage, job.till, down, held = 'root', now + ANSWER, now + 0.12, job.key
        if job.parked then job.parked, M.status = nil, 'Настраиваю машину' end
        G.hotkeys.mute(held, 0.5)
        setVirtualKeyDown(held, true)
    elseif now > job.till then
        -- После некоторых пунктов меню просто закрывается. Откроем его ещё раз и посмотрим, что получилось.
        if job.sends == 0 and job.key == SERVICE then -- раньше открывалось на «3», а теперь нет: мигалку сняли
            menuKey, job.key = KEY, KEY
            job.stage, job.at, job.till = 'wait', now, now + PATIENT
        elseif job.sends > 0 and (job.back or not job.again) then
            job.again, job.back = not job.back, nil
            job.stage, job.at, job.till = 'wait', now, now + PATIENT
        else drop(job.sends == 0 and 'Меню транспорта не открылось' or 'Сервер не ответил, остановился', 'bad') end
    end
end

function M.apply() asked = true end

local previous, first = nil, true
function M.tick(now)
    local car = carNow()
    if car ~= previous then
        previous, menuKey = car, KEY
        drop('Вышел из машины, остановился', nil)
        retry = nil
        if car ~= absentCar then absent, absentCar = {}, car M.panel() end
        if car and cfg.auto and not first and M.any() then start(car) end -- скрипт перезагрузили прямо за рулём: сами не лезем
    end
    first = false
    if asked then
        asked = false
        drop()
        if car then
            start(car)
            if job then job.hand = true end
            if job and moving(car) then G.toast.show('Остановись, и настрою: на ходу не переключается', nil, 4) end
        else M.status, M.state = 'Сначала сядь за руль', nil G.toast.show('Сначала сядь за руль', 'warn') end
    elseif retry and not job then
        if retry.car ~= car or cfg.strobe ~= retry.want then retry = nil
        elseif engineOf(car) then start(car, 'strobe', retry) end
    end
    if shut then
        local id = shut
        shut, mine = nil, true
        local ok, reason = pcall(sampSendDialogResponse, id, 0, 0, '')
        mine = false
        if not ok then error(reason, 0) end
    end
    if job then step(now) end
end

function M.working() return job ~= nil and not job.parked end -- пока едем, меню не трогаем
function M.waits() return retry ~= nil end

-- Настройку поменяли: недоделанное бросаем, оно уже по старым.
function M.changed(known)
    local parked = job and job.parked and job
    drop('Настройки поменялись, применю в следующий раз', nil)
    retry = nil
    M.panel(known)
    if parked and (cfg.auto or parked.hand) then -- ещё едем: остановимся и поставим уже новое
        start(parked.car)
        if job then job.hand = parked.hand end
    end
end

window.on('tune', 'set', function(id, value)
    if not byId[id] or not byId[id].byId[value] then return end
    cfg[id] = value
    G.store.save()
    M.changed(true)
end)
window.on('tune', 'auto', function(on) cfg.auto = on == '1' G.store.save() M.changed(true) end)
window.on('tune', 'fold', function(on) cfg.open = on == '1' G.store.save() M.panel(true) end)
window.on('tune', 'apply', M.apply)

G.hotkeys.add { id = 'tune', block = 'tune', title = 'Настроить машину', default = {}, fn = M.apply }

local function auto(on)
    return function()
        cfg.auto = on
        G.store.save()
        M.changed()
        G.toast.show(on and 'Автонастройка включена' or 'Автонастройка выключена', on and 'ok' or nil)
    end
end

return {
    title    = 'Автонастройка',
    about    = 'Стиль езды, дрифт, гидравлика и стробоскопы, как только сел за руль',
    pages    = { { id = 'main', title = 'Автонастройка', draw = G.load('tune/page', M) } },
    words    = { on = auto(true), off = auto(false), apply = M.apply },
    usage    = 'on, off, apply',
    interval = 0.03,
    tick     = M.tick,
    working  = M.working, -- сам листает меню: другим блокам в это время окна не открывать
    light    = function()
        if not cfg.auto then return 'off', 'сама не включается' end
        if not M.any() then return 'look', 'не выбрано, что ставить' end
        return 'on', 'работает'
    end,
    start    = function() first, sentPanel = true, nil M.panel() end,
    stop     = function()
        drop('Раздел выключен', nil)
        retry, previous = nil, nil
        window.drop('tune')
    end,
}
