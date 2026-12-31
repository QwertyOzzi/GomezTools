-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Переезд со старых отдельных скриптов: выключить их копии и один раз забрать настройки.
-- Старые файлы только читаем, сами они остаются на месте.
local G = ...
local U = G.util

local legacy = { found = {}, imported = {} }

-- name: script_name старого скрипта, file: кусок имени файла, если script_name не задан
local OLD = {
    { name = 'NickHighlight' },
    { name = 'ArzAntiAFK Auto' },
    { name = 'cOBS Studio' },
    { name = 'GovScheduler' },
    { file = 'arizonahud' },
    { name = 'AutoTT' },
    { file = 'arizona-dialog-reborn' },
}

function legacy.unload()
    for _, scr in ipairs(script.list and script.list() or {}) do
        if scr ~= thisScript() and scr.id ~= thisScript().id and not scr.dead then
            for _, old in ipairs(OLD) do
                local file = tostring(scr.filename or '')
                if (old.name and scr.name == old.name) or (old.file and file:lower():find(old.file, 1, true)) then
                    legacy.found[#legacy.found + 1] = file
                    scr:unload()
                    break
                end
            end
        end
    end
end

function legacy.report()
    if #legacy.found > 0 then
        G.hello.later('Отключил старые копии: ' .. U.utf(table.concat(legacy.found, ', ')) .. '. Их файлы можно удалить из moonloader.', nil, 'ok')
    end
    if #legacy.imported > 0 then
        G.hello.later('Перенёс прежние настройки: ' .. table.concat(legacy.imported, ', ') .. '.', nil, 'ok')
    end
end

-- Настройки блока при самом первом запуске. read() возвращает таблицу или nil.
function legacy.import(id, title, read)
    if G.store.has(id) then return end
    local ok, result = G.events.guard(nil, 'перенос настроек: ' .. title, read)
    if ok and type(result) == 'table' then
        local section = G.store.section(id)
        for key, value in pairs(result) do section[key] = value end
        legacy.imported[#legacy.imported + 1] = title
        G.store.save()
    end
end

-- Старый ini как есть: значения строками. inicfg превратил бы пароль 0012 в число 12.
function legacy.ini(...)
    for _, path in ipairs { ... } do
        local text = U.fs.read(getWorkingDirectory() .. '\\' .. path)
        if text then
            local data, section = {}, nil
            for line in text:gsub('^\239\187\191', ''):gmatch('[^\r\n]+') do
                local head = line:match('^%s*%[([^%]]+)%]%s*$')
                if head then
                    section = head
                    data[section] = data[section] or {}
                elseif section and not line:match('^%s*;') then
                    local key, value = line:match('^%s*([^=]-)%s*=%s?(.*)$')
                    if key and key ~= '' then data[section][key] = value end
                end
            end
            return data
        end
    end
end

return legacy
