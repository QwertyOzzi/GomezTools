-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Чтобы Ctrl+R не убивал MoonLoader. Он запоминает, из какого потока его позвали, когда создавали поток, ставили обработчик, команду или
-- загрузку, и обращается к этому потоку снова, когда вещь больше не нужна: чаще всего при выгрузке скрипта. А короткий поток к тому времени
-- давно закончился, и мусорщик его убрал: MoonLoader лезет в чужую память и гибнет вместе со всеми скриптами или роняет игру.
-- Поэтому держим того, кто создал, пока жива сама вещь. Подменяем функции MoonLoader только у себя, у каждого скрипта они свои.
-- Грузится самым первым: библиотеки тоже создают потоки и ставят обработчики.
local running = coroutine.running

local makers = setmetatable({}, { __mode = 'k' }) -- поток или функция -> кто создал. Вещи не стало, и держать некого

local function hold(what)
    local maker = running() -- nil: позвал сам скрипт, он живёт до конца
    if not maker or what == nil then return end
    local before = makers[what]
    if before == maker then return end
    makers[what] = before and { before, maker } or maker
end

local threads = lua_thread
if type(threads) == 'table' or type(threads) == 'userdata' then
    lua_thread = setmetatable({
        create = function(...)
            local thread = threads.create(...)
            hold(thread)
            return thread
        end,
        create_suspended = function(...)
            local thread = threads.create_suspended(...)
            hold(thread)
            return thread
        end,
    }, { __index = threads })
end

-- at: которым по счёту идёт функция
for name, at in pairs { addEventHandler = 2, sampRegisterChatCommand = 2, sampfuncsRegisterConsoleCommand = 2, downloadUrlToFile = 3 } do
    local real = _G[name]
    if type(real) == 'function' then
        _G[name] = function(...)
            local fn = select(at, ...)
            if type(fn) == 'function' then hold(fn) end
            return real(...)
        end
    end
end

return { hold = hold }
