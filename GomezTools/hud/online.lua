-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Вкладка «Онлайн»: сколько времени проведено в игре, по дням и аккаунтам. Считает его
-- hud\lib\ArzOnline.lua, а то, что он теряет, прибавляет core\playtime.lua. Сюда приходят готовые
-- данные (hud.online, те же, что у баннера), обратно уходят просьбы: { action = 'set', key = 'goalMin', value = 180 }.
local G, hud = ...
local U, ui = G.util, G.ui
local raw = require 'mimgui'
local im, Vec2 = ui.im, raw.ImVec2
local floor, max, min = math.floor, math.max, math.min

local GUESS = 75 -- между данными время досчитываем сами, но не дольше стольких секунд

-- Онлайн на экране: баннер двух размеров или строка в самом HUD. Рисует его cef\online.js, размеры там те же.
local banner = hud.cfg.banner
local VIEWS = { { 'full', 'Полный' }, { 'mini', 'Мини' }, { 'hud', 'В HUD' } }
local SIZE = { full = { 256, 72 }, mini = { 140, 26 } }
if not SIZE[banner.view] and banner.view ~= 'hud' then banner.view = 'full' end
if not SIZE[banner.corner] then banner.corner = 'full' end

local function act(data)
    hud.askAt = os.clock() + 1 -- пусть учёт сначала запомнит новое
    hud.call(function(env) env.HudApi.online(data) end, true)
end
local function number(value) return max(0, floor(tonumber(value) or 0)) end

-- Ник и сервер приходят из учёта: в меню годится только UTF-8.
local function text(value)
    value = tostring(value or '')
    local rest = value:gsub('[\194-\223][\128-\191]', ''):gsub('[\224-\239][\128-\191][\128-\191]', '')
    return rest:find('[\128-\255]') and U.utf(value) or value
end

-- «Server» учёт записывал, когда не мог узнать имя сервера.
local function serverOf(item)
    local name = text(item.server)
    return (name == '' or name == 'Server') and 'сервер не определился' or name
end

local function clock(seconds) -- 0:05:09
    seconds = number(seconds)
    return ('%d:%02d:%02d'):format(floor(seconds / 3600), floor(seconds / 60) % 60, seconds % 60)
end

local function short(seconds) -- 2ч 05м
    seconds = number(seconds)
    local h, m = floor(seconds / 3600), floor(seconds / 60) % 60
    return h > 0 and ('%dч %02dм'):format(h, m) or ('%dм'):format(m)
end

local function goalText(minutes)
    if minutes <= 0 then return 'Без цели' end
    local h, m = floor(minutes / 60), minutes % 60
    return h == 0 and ('%d мин'):format(m) or m == 0 and ('%d ч'):format(h) or ('%d ч %d м'):format(h, m)
end

-- Время за сегодня и сколько из него AFK, с секундами, прошедшими после последних данных.
local function today(d, item)
    local pc, afk = number(item.today and item.today.pc), number(item.today and item.today.afk)
    if item == d and d.counting then
        local extra = U.clamp(floor(os.clock() - hud.onlineAt), 0, GUESS)
        pc, afk = pc + extra, afk + (d.afk and extra or 0)
    end
    return pc, afk
end

-- Сводка для чата, /gomez online stats.
function hud.onlineText()
    local d = hud.online
    if not d then return end
    local pc, afk = today(d, d)
    return ('сегодня %s, из них AFK %s. Неделя %s, месяц %s.'):format(clock(pc), clock(afk), short(d.weekPc), short(d.monthPc))
end

-------------------------------------------------------------------------- сегодня

local function drawToday(d, item, own)
    local S = ui.S
    local x, y, w = ui.place()
    local pc, afk = today(d, item)
    ui.text(x, y, 'Сегодня' .. (item.today and item.today.date and ', ' .. text(item.today.date) or ''), 'text2', 'small')
    ui.text(x, y + 18 * S, clock(pc), 'text', 'big')
    ui.text(x, y + 54 * S, ('актив %s · AFK %s'):format(clock(pc - afk), clock(afk)), 'text2', 'small')

    local who = text(item.nick)
    for _, part in ipairs { serverOf(item), (item.uid and item.uid ~= '' and item.uid ~= 0) and 'UID ' .. text(item.uid) or '' } do
        if part ~= '' then who = who .. ' · ' .. part end
    end
    ui.text(x, y + 72 * S, who, 'text3', 'small')
    local doubt = item.unconfirmed
    if own then doubt = d.online and not d.confirmed end
    if doubt then ui.text(x + ui.measure(who, 'small') + 10 * S, y + 72 * S, 'не подтверждён', 'warn', 'small') end

    if own then
        local color, state = 'text3', 'Не считается'
        if d.counting then color, state = d.afk and 'warn' or 'ok', d.afk and 'AFK' or 'Активен' end
        local tw, th = ui.measure(state, 'small')
        ui.text(x + w - tw, y, state, 'text2', 'small')
        ui.list():AddCircleFilled(Vec2(x + w - tw - 10 * S, y + th / 2 + 1 * S), 3 * S, ui.c(color), 12)
    end
    local goal = number(d.settings.goalMin)
    if goal > 0 and item.goalOn ~= false then
        local part = min(1, pc / (goal * 60))
        local label = ('Цель %s: %d%%'):format(goalText(goal), floor(part * 100))
        local tw = ui.measure(label, 'small')
        ui.text(x + w - tw, y + 34 * S, label, 'text2', 'small')
        ui.box(x + w - 200 * S, y + 56 * S, 200 * S, 4 * S, 'line', 1, 2)
        if part > 0 then ui.box(x + w - 200 * S, y + 56 * S, max(4 * S, 200 * S * part * ui.arrive(0.5)), 4 * S, part >= 1 and 'ok' or 'accent', 1, 2) end
    end
    ui.finish(x, y, w, 92 * S)
end

------------------------------------------------------------------ последние семь дней

local function drawWeek(d, item, own)
    local S, list = ui.S, item.week or {}
    if #list == 0 then return end
    local goal = item.goalOn ~= false and number(d.settings.goalMin) * 60 or 0
    local top, best = max(1, goal), 0
    local values = {}
    for i, day in ipairs(list) do
        values[i] = day.today and own and (today(d, item)) or number(day.pc)
        top, best = max(top, values[i]), max(best, values[i])
    end
    local x, y, w = ui.place()
    local track, bottom, column = 86 * S, y + 106 * S, w / #list
    local bar = min(44 * S, column - 12 * S)
    if goal > 0 then -- пунктир цели
        local gy = bottom - goal / top * track
        for at = x, x + w - 6 * S, 8 * S do ui.line(at, gy, at + 4 * S, gy, 'text3', 0.8) end
    end
    for i, day in ipairs(list) do
        local middle, value = x + column * (i - 0.5), values[i]
        ui.zone('##day' .. i, middle - column / 2, y, column, 126 * S)
        if value > 0 then ui.tip(('%s: %s'):format(text(day.d), clock(value))) end
        ui.line(middle - bar / 2, bottom, middle + bar / 2, bottom, 'line')
        if value > 0 then
            local h = max(2 * S, value / top * track * ui.arrive(0.35 + i * 0.05)) -- столбики вырастают по очереди
            ui.list():AddRectFilled(Vec2(middle - bar / 2, bottom - h), Vec2(middle + bar / 2, bottom), ui.c(day.today and 'accent' or 'text3'))
            if day.today or value == best then
                local label = short(value)
                ui.text(middle - ui.measure(label, 'small') / 2, bottom - h - 18 * S, label, day.today and 'text' or 'text2', 'small')
            end
        end
        local date = text(day.d)
        ui.text(middle - ui.measure(date, 'small') / 2, bottom + 5 * S, date, day.today and 'text' or 'text3', 'small')
    end
    ui.finish(x, y, w, 134 * S)

    -- неделя, месяц, всё время; одинаковые числа говорим один раз
    local sums = {}
    for _, part in ipairs { { 'Неделя', item.weekPc }, { 'Месяц', item.monthPc }, { 'Всё время', item.totalPc } } do
        local last = sums[#sums]
        if last and last.value == number(part[2]) then
            last.title = part[1] == 'Всё время' and #sums == 1 and 'Всего' or last.title .. ' и ' .. U.lower(part[1])
        else
            sums[#sums + 1] = { title = part[1], value = number(part[2]) }
        end
    end
    x, y, w = ui.place()
    local at = x
    for _, part in ipairs(sums) do
        ui.text(at, y, part.title, 'text2', 'small')
        at = at + ui.measure(part.title, 'small') + 8 * S
        ui.text(at, y, clock(part.value), 'text', 'small')
        at = at + ui.measure(clock(part.value), 'small') + 24 * S
    end
    ui.finish(x, y, w, 28 * S)
end

------------------------------------------------------------------------ аккаунты

local viewed -- ключ чужого аккаунта, который сейчас смотрят

-- Пока вход не закончен, вместо ника стоят цифры или адрес. Строки с парой секунд такого входа не нужны.
local function worth(item) return item.current or text(item.nick):find('%a') or number(item.totalPc) >= 300 end

local function drawAccounts(d)
    local S = ui.S
    ui.section('Аккаунты')
    local x, y, w = ui.place()
    local columns = { 200 * S, 100 * S, 0 } -- сегодня, неделя, вход: отступ от правого края
    local function cell(i, y, value, color) ui.text(x + w - columns[i] - ui.measure(value, 'small'), y, value, color, 'small') end
    for i, title in ipairs { 'Сегодня', 'Неделя', 'Вход' } do cell(i, y, title, 'text3') end
    ui.finish(x, y, w, 20 * S)
    local any = false
    for i, item in ipairs(d.accounts or {}) do
        if worth(item) then
            any = true
            local h = 34 * S
            x, y, w = ui.place()
            local pressed, hovered = ui.zone('##account' .. i, x, y, w, h)
            local hot = ui.hot('##account' .. i, hovered)
            if hot > 0 then ui.box(x - 6 * S, y, w + 12 * S, h, 'surface', hot) end
            ui.line(x, y, x + w, y, 'line')
            local ty = y + (h - select(2, ui.measure('А'))) / 2
            if item.current then ui.list():AddCircleFilled(Vec2(x + 3 * S, y + h / 2), 3 * S, ui.c('accent'), 12) end
            local nick = text(item.nick)
            ui.text(x + 14 * S, ty, nick, 'text')
            local at = x + 14 * S + ui.measure(nick) + 8 * S
            local small = ty + 2 * S
            ui.text(at, small, serverOf(item), 'text2', 'small')
            if item.unconfirmed then ui.text(at + ui.measure(serverOf(item), 'small') + 10 * S, small, 'не подтверждён', 'warn', 'small') end
            local pc = item.current and (today(d, d)) or number(item.today and item.today.pc)
            cell(1, small, pc > 0 and short(pc) or '—', item.current and 'text' or 'text2')
            cell(2, small, number(item.weekPc) > 0 and short(item.weekPc) or '—', 'text2')
            cell(3, small, item.current and 'сейчас' or item.lastToday and 'сегодня' or item.last and text(item.last) or '—', 'text2')
            if pressed then viewed = not item.current and item.key or nil end
            ui.finish(x, y, w, h)
        end
    end
    if not any then ui.note('Появятся после первого входа.', 'text3') end
end

----------------------------------------------------------------------- настройки

local function set(d, key, value)
    d.settings[key] = value -- сразу в меню, а учёт подтвердит следующими данными
    act { action = 'set', key = key, value = value }
end

local function switch(d, label, hint, key)
    local t = { value = d.settings[key] and true or false }
    if ui.bool(label, hint, t, 'value') then set(d, key, t.value) end
end

local function stepper(d, label, hint, key, high, by, format)
    local t = { value = number(d.settings[key]) }
    if ui.stepper(label, hint, t, 'value', 0, high, by, format) then set(d, key, t.value) end
end

local function goalSwitch(d, item, key)
    if not key or key == '' then return end
    local t = { value = item.goalOn ~= false }
    if ui.bool('Учитывать цель на этом аккаунте', text(item.nick), t, 'value') then
        item.goalOn = t.value
        if key == d.accKey then d.goalOn = t.value end
        act { action = 'goal', key = key, on = t.value }
    end
end

-- Место баннера: левый верхний угол в долях экрана, -1 это обычное место справа под HUD.
local function placed(s) return (tonumber(s.bannerX) or -1) >= 0 and (tonumber(s.bannerY) or -1) >= 0 end
local function showPlace(s) -- на экране сразу, не дожидаясь ответа учёта
    local code = ('if (window.__arzOnline && window.__arzOnline.setPosition) window.__arzOnline.setPosition(%.5f, %.5f);'):format(s.bannerX, s.bannerY)
    hud.call(function(env) env.HudApi.js(code) end, true)
end
local function savePlace(s)
    act { action = 'banner_pos', x = floor(s.bannerX * 10000 + 0.5) / 10000, y = floor(s.bannerY * 10000 + 0.5) / 10000 }
end
local function screenScale(screen) return U.clamp(screen.y / 1080, 0.75, 1.5) end

-- Угол у полного и мини общий, но прижатый к правому или нижнему краю баннер остаётся прижатым.
local function viewChanged(s)
    local from, to = SIZE[banner.corner], SIZE[banner.view]
    if to and from ~= to then
        banner.corner = banner.view
        local screen = raw.GetIO().DisplaySize
        local k, near = screenScale(screen), 40
        if placed(s) then
            local x, y = s.bannerX * screen.x, s.bannerY * screen.y
            if screen.x - x - from[1] * k < near * k then s.bannerX = max(0, x + (from[1] - to[1]) * k) / screen.x end
            if screen.y - y - from[2] * k < near * k then s.bannerY = max(0, y + (from[2] - to[2]) * k) / screen.y end
            showPlace(s)
            savePlace(s)
        end
    end
    hud.showBanner()
end

local function drawSettings(d)
    local on, inHud = d.settings.bannerEnabled, banner.view == 'hud'
    ui.section('Баннер на экране')
    switch(d, 'Показывать баннер онлайна', nil, 'bannerEnabled')
    ui.disabled(not on, function()
        if ui.choice('Вид', inHud and 'Строка online под total, в стиле HUD' or nil, VIEWS, banner, 'view') then viewChanged(d.settings) end
    end)
    ui.disabled(not on or inHud, function()
        if ui.bool('Прятать за край экрана', inHud and 'Для полного и мини' or 'Вылетает, когда открываешь чат', banner, 'hide') then hud.showBanner() end
    end)
    stepper(d, 'Цель на день', inHud and 'Черта на графике' or 'Полоска внизу баннера и черта на графике', 'goalMin', 720, 30, goalText)
    ui.disabled(not on or inHud, function()
        if ui.action('Место баннера', inHud and 'Для полного и мини' or 'Пока открыта эта вкладка, баннер можно перетащить мышью', 'Вернуть на место') then
            d.settings.bannerX, d.settings.bannerY = -1, -1
            showPlace(d.settings)
            act { action = 'reset_banner' }
        end
    end)

    ui.section('Учёт времени')
    stepper(d, 'AFK при бездействии', 'Через сколько минут без нажатий время считается как AFK', 'idleMin', 30, 1,
        function(value) return value == 0 and 'Выкл' or ('%d мин'):format(value) end)
    switch(d, 'Сообщения в чат', nil, 'chatNotify')
    switch(d, 'Скрывать ответ фонового /id', 'Учёт сам узнаёт по нему, чей это аккаунт', 'hideIdReply')
    local back, added, playing = G.playtime.today()
    ui.value('Вернули сегодня', 'Пауза, свёрнутая игра, вылеты: раньше это время пропадало', playing and clock(back) or '—', back > 0 and 'ok' or 'text2')
    if playing then
        local t = { value = floor(added / 60 + 0.5) }
        if ui.stepper('Добавить к сегодня', 'Если что-то всё же пропало, прибавь минуты сам', t, 'value', 0, 600, 5,
            function(value) return value == 0 and 'Нет' or ('+%d мин'):format(value) end) then
            G.playtime.setAdd(t.value * 60)
            G.playtime.apply(d)
            hud.showBanner()
        end
    end
    ui.gap(12)
    ui.note('Считается всё время от входа на сервер до выхода, по часам. Пока игра свёрнута или на паузе, время идёт как AFK. Сверка с /time временно отключена. Данные лежат в GomezTools\\data, папки hud\\onlineUA и playtime.', 'text3')
end

------------------------------------------------------------------- баннер мышкой

-- Баннер рисует страница. Поверх него прозрачное окошко: его тащат, а страница едет следом.
local drag

G.overlay.add('hud', 'место баннера', function()
    return G.menu.open and hud.isLive('banner') and hud.online ~= nil and SIZE[banner.view] ~= nil
end, function()
    local screen, settings = raw.GetIO().DisplaySize, hud.online.settings
    local k = screenScale(screen)
    local w, h = SIZE[banner.view][1] * k, SIZE[banner.view][2] * k
    local x, y = screen.x - w - 20, screen.y * 0.27
    if drag then x, y = drag.x, drag.y elseif placed(settings) then x, y = settings.bannerX * screen.x, settings.bannerY * screen.y end
    x, y = U.clamp(x, 0, max(0, screen.x - w)), U.clamp(y, 0, max(0, screen.y - h))

    raw.SetNextWindowPos(Vec2(x, y), raw.Cond.Always)
    raw.SetNextWindowSize(Vec2(w, h), raw.Cond.Always)
    im.Begin('##bannerplace', nil, G.overlay.FLAGS + raw.WindowFlags.NoBackground + raw.WindowFlags.NoMove)
    local dx, dy = ui.drag('##banner', x, y, w, h)
    if drag or raw.IsItemHovered() then G.blur.clear(0.5) end
    if dx then
        drag = drag or { sent = 0 }
        drag.x, drag.y = U.clamp(x + dx, 0, max(0, screen.x - w)), U.clamp(y + dy, 0, max(0, screen.y - h))
        drag.fresh = true
        settings.bannerX, settings.bannerY = drag.x / screen.x, drag.y / screen.y
    end
    local dropped = drag and not raw.IsMouseDown(0)
    if drag and (dropped or drag.fresh and os.clock() - drag.sent > 0.03) then
        drag.fresh, drag.sent = false, os.clock()
        showPlace(settings)
    end
    if dropped then
        drag = nil
        savePlace(settings)
    end
    im.End()
end)

------------------------------------------------------------------------- вкладка

local function whyEmpty()
    local state = hud.state()
    if hud.missing.ArzOnline then
        return 'Нет библиотеки ArzOnline.lua. Положи файл в moonloader\\GomezTools\\hud\\lib и перезапусти скрипт.', 'err'
    end
    if not state then return 'Учёт онлайна запускается…', 'text3' end
    if not state.online then return 'Учёт онлайна не запустился, причина записана в moonloader.log.', 'err' end
    return 'Жду данные учёта…', 'text3'
end

return function()
    ui.gap(16)
    hud.hold('online')
    local d = hud.online
    if not d then return ui.card(whyEmpty()) end
    if d.passive then
        ui.card('Запущен старый onl.lua, поэтому здесь время не считается. Убери onl.lua из moonloader и перезапусти игру.', 'warn')
    elseif not d.online then
        ui.card('Ты не на сервере: счётчик пойдёт после входа в аккаунт.', 'text3')
    end

    local item
    for _, account in ipairs(d.accounts or {}) do if viewed and account.key == viewed and not account.current then item = account end end
    if not item then viewed = nil end
    if d.settings.bannerEnabled and not item and SIZE[banner.view] then hud.hold('banner') end

    if item then
        local x, y, w = ui.place()
        if ui.buttonAt('##back', x, y, nil, 'Назад к текущему') then viewed = nil end
        local label = 'Только просмотр'
        ui.text(x + w - ui.measure(label, 'small'), y + 6 * ui.S, label, 'text3', 'small')
        ui.finish(x, y, w, 44 * ui.S)
    end
    drawToday(d, item or d, not item)
    ui.section('Последние семь дней')
    drawWeek(d, item or d, not item)
    goalSwitch(d, item or d, item and item.key or d.accKey)
    if item then return end
    drawAccounts(d)
    drawSettings(d)
end
