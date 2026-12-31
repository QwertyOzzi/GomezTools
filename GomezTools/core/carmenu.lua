-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- «Меню транспорта» Аризоны: как читать его строки. Общее для автонастройки (tune) и спидометра (hud/mode.lua).
local G = ...
local U = G.util

local menu = { TITLE = 'меню транспорта', STYLE = 'стиль езды', DRIFT = 'дрифт-режим' }

function menu.clean(text) return U.lower(U.noColors(U.utf(text)):gsub('{%x%x%x%x%x%x%x%x}', ''):gsub('\r', '')) end

-- Строки окна со списком. Номер строки сервер ждёт с нуля, у вида 5 первая строка это заголовки столбцов.
function menu.rows(text, style)
    local list, number = {}, style == 5 and -1 or 0
    if style ~= 2 and style ~= 4 and style ~= 5 then return list end
    for line in (text .. '\n'):gmatch('(.-)\n') do
        if number >= 0 and line:find('%S') then
            local whole = menu.clean(line)
            local label = whole:match('^[^\t]*'):gsub('^%s*%[%d+%]%s*', ''):gsub('^%s*%d+[%.%)]%s*', '')
            list[#list + 1] = { row = number, input = U.noColors(line):gsub('\r', ''):match('^[^\t]*'), label = U.trim(label), state = whole:match('\t(.*)') or '', whole = whole }
        end
        number = number + 1
    end
    return list
end

-- Строка с таким названием, если она одна: в похожих наугад не выбираем.
function menu.find(list, label)
    local found
    for _, item in ipairs(list) do
        if item.label == label then
            if found then return end
            found = item
        end
    end
    return found
end

function menu.drift(row) -- true, false или nil: не написано
    local s = row.state
    if s:find('выключ', 1, true) or s:find('отключ', 1, true) then return false end
    if s:find('включ', 1, true) then return true end
end

return menu
