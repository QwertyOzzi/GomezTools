-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Сколько ещё действует эликсир. Про рабочие эликсиры сервер сам говорит своему HUD, и мы слышим то же (cef\effects.js).
-- Про остальные он пишет только в окне /stats: «Эликсир крипатуры до 23:34 30.12.2026: [+20 макс. Брони]», время московское.
-- Поэтому читаем это окно, кто бы его ни открыл. А когда ты выпил эликсир, один раз спрашиваем /stats сами и окно не
-- показываем. Конец запоминаем для каждого аккаунта: после перезахода спрашивать уже не нужно.
local G, hud = ...
local U, E, account, lines, window = G.util, G.events, G.account, G.lines, G.window
local floor, max, abs = math.floor, math.max, math.abs

local elixir = { now = nil, fresh = false } -- now: { name, till, total }, fresh: странице пора сказать новое

local TITLE  = 'Основная статистика'
local HOUR   = 3600
local MOSCOW = 3 * HOUR
local FAR    = 30 * 24 * HOUR -- дальше не верим: это не срок эликсира
local STEP = 300              -- срок эликсира кратен пяти минутам
local PATIENT = 600           -- сек ждём удобного момента для /stats: эликсиры пьют прямо из инвентаря
local ANSWER  = 5             -- сек ждём окно после /stats

-- Значок из шрифта игры, icon-potion-<имя>. Не узнали: нарисуем колбу.
local ICONS = { { 'крипатур', 'muscle' }, { 'крепатур', 'muscle' }, { 'шахт', 'pickaxe' }, { 'рыб', 'fish' }, { 'лесоруб', 'axe' }, { 'дровосек', 'axe' }, { 'кузнец', 'anvil' },
    { 'дальнобой', 'truck' }, { 'автобус', 'bus' }, { 'развоз', 'deliver' }, { 'курьер', 'deliver' }, { 'защит', 'shield' } }
local function iconOf(name)
    name = U.lower(name)
    for _, item in ipairs(ICONS) do if name:find(item[1]) then return item[2] end end
    return ''
end

-- Московские дата и время -> секунды, какой бы часовой пояс ни стоял на компьютере
local function moscow(year, month, day, hour, minute)
    local y = month <= 2 and year - 1 or year
    local era = floor(y / 400)
    local yoe = y - era * 400
    local doy = floor((153 * (month + (month > 2 and -3 or 9)) + 2) / 5) + day - 1
    local days = era * 146097 + yoe * 365 + floor(yoe / 4) - floor(yoe / 100) + doy - 719468
    return days * 86400 + hour * HOUR + minute * 60 - MOSCOW
end

-- Текст окна -> { name, till }, где till это начало названной минуты. Их несколько: берём тот, что дольше.
local function read(text)
    local best
    for line in text:gmatch('[^\n]+') do
        line = lines.clean(line)
        local name, hour, minute, day, month, year = line:match('^(Эликсир.-)%s+до%s+(%d+):(%d+)%s+(%d+)%.(%d+)%.(%d%d%d%d)')
        if name then
            local till = moscow(tonumber(year), tonumber(month), tonumber(day), tonumber(hour), tonumber(minute))
            if not best or till > best.till then best = { name = name, till = till } end
        end
    end
    return best
end
elixir.read = read

------------------------------------------------------------------------- память

local function list() hud.cfg.elixirs = hud.cfg.elixirs or {} return hud.cfg.elixirs end
local function mine(item) return item.nick == account.nick and account.sameServer(item) end

local function keep(item)
    local all, now = list(), os.time()
    for i = #all, 1, -1 do if mine(all[i]) or all[i].till <= now then table.remove(all, i) end end
    if item and account.nick then
        all[#all + 1] = { nick = account.nick, server = account.server, address = account.address, name = item.name, till = item.till, total = item.total }
    end
    G.store.save()
end

local function put(item)
    elixir.now, elixir.fresh = item, true
end

account.on('hud', 'join', function()
    local found
    for _, item in ipairs(list()) do if mine(item) and item.till > os.time() then found = item end end
    put(found and { name = found.name, till = found.till, total = found.total } or nil)
end)

---------------------------------------------------------------------- что в окне

local drank -- когда выпил, если окна после этого ещё не видели

local function learn(text)
    local now, was, item = os.time(), elixir.now, read(text)
    if item and (item.till + 60 <= now or item.till - now > FAR) then item = nil end
    if not item then
        drank = nil
        if was then put(nil) keep(nil) end
        return
    end
    local lasts = drank and floor((item.till + 30 - drank) / STEP + 0.5) * STEP or 0
    if lasts > 0 then -- сервер показывает минуты без секунд, а когда ты выпил, мы знаем точно
        item.till, item.total = drank + lasts, lasts
    elseif was and was.name == item.name and abs(was.till - item.till) < 180 then
        return -- это мы уже знаем, и точнее
    else
        item.total = max(1, math.ceil((item.till - now) / HOUR)) * HOUR -- начало неизвестно, а длятся они часами
    end
    drank = nil
    put(item)
    keep(item)
end

account.on('hud', 'leave', function() drank = nil put(nil) end)

------------------------------------------------------------------ спросить самим

local want, waiting, shut -- до какого времени хотим спросить, до какого ждём ответ, какое окно закрыть

local function ask()
    if hud.cfg.effects ~= false then want = os.clock() + PATIENT end
end

local function safe()
    local tune = G.byId.tune
    return account.spawned and not isPauseMenuActive() and not window.busy() and not window.at
        and not sampIsCursorActive() and not G.win.cursorShown() and not (tune and tune.working and tune.working())
end

local heard = -10
local function hear(text)
    local good = text:find('использовали эликсир', 1, true)
    if not good and not (text:find('уже активен эликсир', 1, true) and not elixir.now) then return end
    if os.clock() - heard < 5 then return end -- одну строку слышно двумя путями
    heard = os.clock()
    if good then drank = os.time() end
    ask()
end
lines.on('hud', function(text, _, item) if not item then hear(text) end end)
lines.onShown('hud', hear)

E.samp('hud', 'onShowDialog', function(id, _, title, _, _, text)
    if id == 65535 or type(text) ~= 'string' or not lines.clean(tostring(title)):find(TITLE, 1, true) then return end
    learn(text)
    want = nil
    if not waiting then return end
    waiting = nil
    window.hidden()
    shut = id
    return false
end)

function elixir.tick()
    if shut then
        local id = shut
        shut = nil
        sampSendDialogResponse(id, 0, 0, '') -- на сервере окно открыто, хотя мы его не показали
    end
    local clock = os.clock()
    if waiting and clock > waiting then waiting = nil end
    if want and clock > want then want = nil end
    if want and not waiting and G.chat.pending('elixir') == 0 and safe() then
        G.chat.send('/stats', { owner = 'elixir', ready = function() return want ~= nil and safe() end,
            sent = function() want, waiting = nil, os.clock() + ANSWER end })
    end
    if elixir.now and os.time() >= elixir.now.till then elixir.now = nil end -- страница досчитает сама
end

function elixir.stop()
    G.chat.drop('elixir')
    want, waiting, shut = nil, nil, nil
end

-- Что сказать странице. Конец отдаём временем, а не остатком: код идёт до неё не сразу.
function elixir.code()
    local item = elixir.now
    return ('if(window.__gtEffects)window.__gtEffects.own(%s);\n'):format(item
        and ('{icon:"%s",till:%d,total:%d}'):format(iconOf(item.name), item.till, item.total) or 'null')
end

return elixir
