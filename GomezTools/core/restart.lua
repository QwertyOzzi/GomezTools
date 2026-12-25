-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Присмотр за перезапуском после обновления. Работает не внутри GomezTools, а рядом: core\updater.lua кладёт копию
-- этого файла в data и запускает её отдельным скриптом. Не поднялся GomezTools сам, она запустит его ещё раз.
-- Живёт, пока на месте записка data\update.txt: новая версия убирает её, проработав пять секунд.
script_name('GomezTools restart')
script_author('Zagomez')
script_properties('work-in-pause', 'forced-reloading-only')

local HOME = getWorkingDirectory()
local LOADER, NOTE = HOME .. '\\GomezTools.lua', HOME .. '\\GomezTools\\data\\update.txt'

local function noted()
    local file = io.open(NOTE, 'rb')
    if file then file:close() end
    return file ~= nil
end

local function alive()
    for _, other in ipairs(script.list()) do
        if tostring(other.filename):lower() == 'gomeztools.lua' and not other.dead then return true end
    end
    return false
end

function main()
    os.remove(thisScript().path) -- MoonLoader его уже прочитал
    local missing, loads = 0, 0
    for _ = 1, 160 do -- сорок секунд
        wait(250)
        if not noted() then break end
        missing = alive() and 0 or missing + 1
        if missing >= 6 and loads < 5 then -- полторы секунды никого
            missing, loads = 0, loads + 1
            print('GomezTools is not running after the update, loading it again')
            script.load(LOADER)
        end
    end
end
