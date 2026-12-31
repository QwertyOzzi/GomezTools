-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Какой стиль езды включён в машине: Sport, Comfort, и включён ли дрифт. Показывают это спидометры.
-- Сервер говорит об этом только в «Меню транспорта», поэтому запоминаем оттуда, кто бы его ни открыл: ты или автонастройка.
-- Сами ничего не нажимаем и не спрашиваем. Пока меню этой машины никто не открывал, стиль неизвестен.
local G, hud = ...
local U, E = G.util, G.events
local menu = G.load 'core/carmenu'

local mode = {}
local known = {} -- номер машины на сервере -> { style 'SPORT', drift true }
local open       -- меню, которое сейчас открыто: { id окна, car номер машины, style и drift номера их строк }

local OTHER = { SPORT = 'COMFORT', COMFORT = 'SPORT' }

local function number(car)
    if not car then return end
    local ok, id = sampGetVehicleIdByCarHandle(car)
    return ok and id or nil
end

-- [ COMFORT ] -> COMFORT. Другое слово сервера покажем как есть, лишь бы оно было короткое и латиницей: других букв в приборках нет.
local function word(row)
    local text = row and U.trim(row.state:gsub('[%[%]|]', ''))
    return text and #text <= 8 and text:find('^%a+$') and text:upper() or nil
end

E.samp('hud', 'onShowDialog', function(id, style, title, _, _, text)
    if id == 65535 then return end -- это не окно, а просьба закрыть прежнее
    open = nil
    if not menu.clean(title):find(menu.TITLE, 1, true) then return end
    local car = number(hud.cars.driven())
    if not car then return end
    local list = menu.rows(text, style)
    local own, drift = menu.find(list, menu.STYLE), menu.find(list, menu.DRIFT)
    known[car] = { style = word(own), drift = drift and menu.drift(drift) or false }
    open = { id = id, car = car, style = own and own.row, drift = drift and drift.row }
end)

-- Пункт нажали, и меню обычно закрывается без ответа. Переключатель на два положения: значит, теперь другое.
-- Откроется ещё раз, и поправимся по нему.
E.samp('hud', 'onSendDialogResponse', function(id, button, row)
    local was = open
    if not was or was.id ~= id then return end
    open = nil
    local now = known[was.car]
    if button ~= 1 or not now then return end
    if row == was.style then now.style = OTHER[now.style] elseif row == was.drift then now.drift = not now.drift end
end)

E.samp('hud', 'onVehicleStreamOut', function(id) known[id] = nil end)

local NOTHING = {}
-- car: машина, которую ты ведёшь. Ответ: { style, drift }, пусто, если не знаем.
function mode.of(car) return known[number(car) or -1] or NOTHING end

return mode
