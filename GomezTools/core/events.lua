-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Сердце проекта: события игры, потоки и общий цикл.
-- В MoonLoader необработанная ошибка убивает весь скрипт. Поэтому каждый вызов блока идёт
-- через guard: ошибка останавливает только свой блок, остальные продолжают работать, а сам блок
-- через пару секунд запускается снова.
local G = ...
local U = G.util
local sampev = require 'samp.events'

local E = { errors = {}, now = 0 }

local handlers   = {}  -- события MoonLoader:   имя -> { { id, fn }, ... }
local sampHooks  = {}  -- события SAMP.Lua:     имя -> { { id, fn }, ... }
local tickers    = {}  -- фоновая работа ядра:  { fn, ... }
local threads    = {}  -- живые потоки, чтобы их не собрал мусорщик: поток -> id
local strikes    = {}  -- ошибки в общей части:  место -> сколько раз

-- Упавший блок поднимаем сами, через AGAIN секунд и не чаще LIMIT раз за SPAN секунд. Дальше он остаётся
-- выключенным, чтобы не падать по кругу.
local AGAIN, LIMIT, SPAN = 3, 2, 600

local function trace(text) return debug.traceback(tostring(text), 2) end

------------------------------------------------------------ ошибки и изоляция

local function titleOf(id)
    local block = G.byId[id]
    return block and block.title or 'Общая часть'
end

-- В журнал и в список на странице «О проекте».
local function note(id, place, reason)
    reason = tostring(reason)
    U.log(('[%s] %s: %s'):format(id or 'core', place, reason))
    table.insert(E.errors, 1, { at = os.time(), id = id, place = place, text = reason })
    E.errors[21] = nil
    if G.letters then G.letters.heard() end
    return reason
end

function E.fail(id, place, reason)
    reason = note(id, place, reason)
    local block = id and G.byId[id]
    if not block then return end
    block.broken = reason
    E.stop(block)

    local now, falls = os.clock(), {}
    for _, at in ipairs(block.falls or {}) do if now - at < SPAN then falls[#falls + 1] = at end end
    falls[#falls + 1] = now
    block.falls, block.again = falls, #falls <= LIMIT and now + AGAIN or nil
    -- при входе об этом скажет или только что сказало сообщение GomezTools
    if G.hello.pending or block.told and now - block.told < 60 then return end
    if not block.again then
        G.chat.warn(('Блок «%s» остановлен из-за ошибки{FFFFFF}, остальное работает. Включить снова: /gomez, выключатель вверху раздела.')
            :format(titleOf(id)))
    elseif #falls == 1 then
        G.chat.warn(('Блок «%s» споткнулся об ошибку{FFFFFF}, сейчас запущу его снова. Текст ошибки: /gomez, «Настройки тулса», «О проекте».')
            :format(titleOf(id)))
    end
end

-- Разовый вызов, от которого работа блока не зависит, например ответ из интернета. Ошибку записываем, но блок
-- из-за неё не останавливаем.
function E.soft(id, place, fn, ...)
    local ok, reason = xpcall(fn, trace, ...)
    if not ok then note(id, place, reason) end
    return ok
end

-- Вызов кода блока. Возвращает true и результат либо false.
function E.guard(id, place, fn, ...)
    local result = { xpcall(fn, trace, ...) }
    if result[1] then return unpack(result, 1, table.maxn(result)) end
    if id then
        E.fail(id, place, result[2])
    else
        -- общая часть не отключается, но одну и ту же ошибку в журнал пишем три раза
        strikes[place] = (strikes[place] or 0) + 1
        if strikes[place] <= 3 then E.fail(nil, place, result[2]) end
    end
    return false
end

local function alive(id)
    return id == nil or (G.byId[id] ~= nil and G.byId[id].running == true)
end
E.alive = alive

--------------------------------------------------------------- события MoonLoader

-- Обработчик события игры. false в ответ означает «не пропускать дальше», но остальные
-- блоки событие всё равно увидят: один блок не должен отбирать данные у другого.
function E.on(id, name, fn)
    if not handlers[name] then
        handlers[name] = {}
        addEventHandler(name, function(...)
            local blocked = false
            for _, item in ipairs(handlers[name]) do
                if alive(item.id) then
                    local ok, answer = E.guard(item.id, name, item.fn, ...)
                    if ok and answer == false then blocked = true end
                end
            end
            if blocked then return false end
        end)
    end
    table.insert(handlers[name], { id = id, fn = fn })
end

----------------------------------------------------------------- события SAMP.Lua

-- После текста сервер может дописать ещё байты: чат Аризоны берёт из них номер вкладки.
-- SAMP.Lua о них не знает и при замене строки теряет, поэтому переносим их сами.
sampev.INTERFACE.BitStreamIO.tail = {
    read = function(bs)
        local bytes = {}
        while raknetBitStreamGetNumberOfUnreadBits(bs) >= 8 do
            bytes[#bytes + 1] = raknetBitStreamReadInt8(bs)
        end
        return bytes
    end,
    write = function(bs, bytes)
        for _, byte in ipairs(bytes) do raknetBitStreamWriteInt8(bs, byte) end
    end
}
sampev.INTERFACE.INCOMING_RPCS[93] = {
    'onServerMessage', { color = 'int32' }, { text = 'string32' }, { tail = 'tail' }
}

-- У SAMP.Lua на каждое событие ровно один обработчик, поэтому ставим свой и раздаём сами.
-- Ответ блока: ничего, false (не показывать) или таблица с новыми значениями.
function E.samp(id, name, fn)
    if not sampHooks[name] then
        sampHooks[name] = {}
        sampev[name] = function(...)
            local count, args = select('#', ...), { ... }
            local blocked, changed = false, false
            for _, item in ipairs(sampHooks[name]) do
                if alive(item.id) then
                    local ok, answer = E.guard(item.id, name, item.fn, unpack(args, 1, count))
                    if ok and answer == false then
                        blocked = true
                    elseif ok and type(answer) == 'table' then
                        for i = 1, count do if answer[i] ~= nil then args[i] = answer[i] end end
                        changed = true
                    end
                end
            end
            if blocked then return false end
            if changed then return args end
        end
    end
    table.insert(sampHooks[name], { id = id, fn = fn })
end

-------------------------------------------------------------------------- потоки

-- Поток блока: ошибка в нём не роняет скрипт, а при остановке блока он завершается.
-- suspended создаёт поток, но не запускает, thread сразу запускает.
function E.suspended(id, fn)
    local thread
    thread = lua_thread.create_suspended(function(...)
        E.guard(id, 'поток', fn, ...)
        threads[thread] = nil
    end)
    threads[thread] = id or 'core'
    thread.work_in_pause = true
    return thread
end

function E.thread(id, fn, ...)
    local thread = E.suspended(id, fn)
    thread:run(...)
    return thread
end

-- Фоновая работа общей части, вызывается каждый кадр.
function E.tick(fn) table.insert(tickers, fn) end
E.tick(G.store.tick)

---------------------------------------------------------------- запуск и остановка

E.config = G.store.section('blocks', { hud = true, dialogs = true, money = true, nicks = true, afk = true, tune = true, obs = true, gov = true, call = true, forum = true })

function E.start(block)
    if block.running then return end
    block.running, block.broken, block.again = true, nil, nil
    block.nextTick = 0
    if block.start then E.thread(block.id, block.start) end
end

function E.stop(block, quit)
    if not block.running then return end
    block.running = false
    if block.stop then
        local ok, reason = xpcall(block.stop, trace, quit)
        if not ok then U.log(('[%s] stop: %s'):format(block.id, tostring(reason))) end
    end
    if E.unloading then return end -- скрипт выгружает MoonLoader, потоки он уберёт сам
    for thread, id in pairs(threads) do
        if id == block.id then
            threads[thread] = nil
            -- поток, который сам вызвал остановку, просто дойдёт до конца
            if thread:status() ~= 'running' then thread:terminate() end
        end
    end
end

-- Выключатель блока в меню.
function E.toggle(block, on)
    E.config[block.id] = on
    G.store.save()
    block.again = nil
    if on then E.start(block) else E.stop(block) end
end

local function loop()
    local now = os.clock()
    E.now = now
    for i, fn in ipairs(tickers) do E.guard(nil, 'tick ' .. i, fn, now) end
    for _, block in ipairs(G.blocks) do
        if block.again and now >= block.again and not E.closed then E.start(block) end
        if block.running and block.tick and now >= (block.nextTick or 0) then
            block.nextTick = now + (block.interval or 0)
            E.guard(block.id, 'tick', block.tick, now)
        end
    end
end

function E.run()
    E.guard(nil, 'плашки сообщений', G.plates.start)
    for _, item in ipairs(G.blocks) do
        if E.config[item.id] ~= false then E.start(item) end
    end
    G.command.start()
    G.legacy.report()

    -- отдельный поток, чтобы работать и в меню паузы: гос. волна и OBS не должны вставать
    local worker = lua_thread.create(function()
        while true do
            wait(0)
            loop()
        end
    end)
    worker.work_in_pause = true
    threads[worker] = 'core'
    while true do wait(1000) end
end

-- Остановить всё. Перед перезапуском это делает core\updater.lua, в остальных случаях MoonLoader, выгружая скрипт.
function E.shutdown(quit)
    if E.closed then return end
    E.closed = true
    local function call(part, name, ...) -- в сломанной версии общая часть загружена не вся
        if G[part] and G[part][name] then pcall(G[part][name], ...) end
    end
    call('store', 'flush')
    for i = #G.blocks, 1, -1 do E.stop(G.blocks[i], quit) end
    call('plates', 'stop')
    call('playtime', 'stop')
    call('letters', 'stop')
    call('guard', 'stop')
    if not quit then -- вернуть чат Аризоны как было
        call('native', 'release', 'plates')
        call('native', 'release', 'lines')
    end
    call('store', 'flush')
    call('web', 'drop')
end

-- Игру закрывают. Она часто завершается сразу, и до onScriptTerminate дело не доходит, поэтому снимаем пробы
-- и пишем настройки уже здесь. Если окно спросит «точно?» и игра останется, ничего не случилось: проба начнётся заново.
local leavers, left = {}, nil
function E.atLeave(fn) leavers[#leavers + 1] = fn end
function E.left() return left ~= nil and os.clock() - left < 10 end -- только что закрывали: новых проб не начинаем
function E.leaving()
    left = os.clock()
    for _, fn in ipairs(leavers) do pcall(fn) end
    if G.store then pcall(G.store.flush) end
end
addEventHandler('onWindowMessage', function(message, wparam)
    if message == 0x10 or message == 0x02 or message == 0x16 -- WM_CLOSE, WM_DESTROY, WM_ENDSESSION
        or message == 0x112 and bit.band(wparam, 0xFFF0) == 0xF060 then E.leaving() end -- крестик и Alt+F4
end)
pcall(addEventHandler, 'onQuitGame', function() E.leaving() end)
E.samp(nil, 'onSendCommand', function(text)
    local word = tostring(text):lower():match('^/(%S+)')
    if word == 'q' or word == 'quit' then E.leaving() end
end)

addEventHandler('onScriptTerminate', function(scr, quit)
    if scr ~= thisScript() then return end
    E.unloading = true
    E.shutdown(quit)
end)

return E
