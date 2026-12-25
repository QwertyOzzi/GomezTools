-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Блок «Гос. волна»: планировщик собеседований. Сам пишет начало, два напоминания и конец,
-- сверяется с забивами в КФ и предупреждает рацию. Меню в page.lua, чтение КФ в kf.lua.
local G = ...
local U = G.util

local DEFAULTS = {
    tag       = 'ЛСМЦ',
    org       = 'Больница ЛС',
    utcOffset = 3,        -- часовой пояс сервера (Arizona = МСК, UTC+3)
    lineDelay = 1200,     -- пауза между строками, мс (антифлуд)
    dryRun    = true,     -- тестовый режим: ничего не отправляет, только пишет в локальный чат
    remDelay  = 0,        -- задержка напоминаний и концовки, сек
    dNotice   = true,     -- писать в /d перед каждым вещанием
    dLead     = 20,       -- за сколько секунд до вещания писать в /d
    dText     = '/d [{tag}] - [Всем] Через несколько секунд вещание в гос. волну, просьба не перебивать.',
    binds = {
        start  = '/gov [{tag}] Уважаемые жители штата, минуточку внимания!\n' ..
                 '/gov [{tag}] Сейчас проходит собеседование в организацию {org}.\n' ..
                 '/gov [{tag}] Ждём вас в холле. Требования: от 3 лет в штате, паспорт, мед. карта.',
        mid    = '/gov [{tag}] Напоминаю, на данный момент проходит собеседование в организацию {org}.',
        finish = '/gov [{tag}] Собеседование в {org} окончено. Благодарю за внимание!',
    },
    bannerX = -1,         -- середина баннера по ширине, -1 = по центру экрана
    bannerY = 60,
    vkEnabled  = false,
    vkSource   = 'browser', -- 'browser' = через расширение Chrome, 'direct' = игра сама ходит в ВК
    bridgePath = '',      -- путь к kf.json (пусто = Загрузки\GovScheduler\kf.json)
    vkPeer     = 0,       -- peer_id беседы КФ
    vkTitle    = '',
    vkInterval = 60,      -- как часто читать беседу, сек
    autoDelay  = 25,      -- пауза напоминания, если на эту минуту забита другая орга, сек
}

-- Прежний GovScheduler хранил всё в одном файле вместе с токеном ВК, токен уносим в secrets.json.
G.legacy.import('gov', 'гос. волна', function()
    local old = U.json.decode(U.fs.read(getWorkingDirectory() .. '\\config\\GovScheduler.json'))
    if type(old) ~= 'table' then return end
    if type(old.vkToken) == 'string' and old.vkToken ~= '' then
        G.store.secrets.vk = { token = old.vkToken, expires = tonumber(old.vkExpires) or 0 }
        G.store.save('secrets')
    end
    old.vkToken, old.vkExpires, old.session = nil, nil, nil
    return old
end)

local cfg = G.store.section('gov', DEFAULTS)
local gov = { cfg = cfg, session = nil }

------------------------------------------------------------------------- время

local clock = {}
gov.clock = clock
function clock.shift() return cfg.utcOffset * 3600 end
function clock.full(t) return os.date('!%H:%M:%S', t + clock.shift()) end
function clock.short(t) return os.date('!%H:%M', t + clock.shift()) end

local kf = G.load('gov/kf', gov)
gov.kf = kf

-- '15:35' -> время начала либо nil и текст ошибки. Третьим идёт предупреждение.
function gov.parseTime(text)
    local h, m = text:match('^%s*(%d%d?)[:%.%s](%d%d)%s*$')
    if not h then h, m = text:match('^%s*(%d%d)(%d%d)%s*$') end
    h, m = tonumber(h), tonumber(m)
    if not h or h > 23 or m > 59 then return nil, 'Формат времени: ЧЧ:ММ, например 15:35' end
    if m % 10 ~= 5 then return nil, 'Подавать можно только в :05 :15 :25 :35 :45 :55 (п.2)' end
    local now = os.time()
    local here = now + clock.shift()
    local target = (here - here % 86400) + h * 3600 + m * 60 - clock.shift()
    if target < now - 30 then target = target + 86400 end -- уже прошло, значит завтра
    local warning
    if target - now > 3600 then warning = 'Это больше чем за час, а забивать можно максимум за час (п.17).' end
    return target, nil, warning
end

function gov.nextSlots(count)
    local now = os.time()
    local t, list = now - now % 60 + 60, {}
    while #list < count do
        local minute = math.floor((t + clock.shift()) / 60) % 60
        if minute % 10 == 5 and t - now >= 60 then list[#list + 1] = t end
        t = t + 60
    end
    return list
end

---------------------------------------------------------------------- отправка

local function say(text, kind) G.chat.say(text, 'Гос. волна', kind) end
gov.say = say

local function fill(line, start)
    local values = { tag = cfg.tag, org = cfg.org, time = start and clock.short(start) or '--:--' }
    return (line:gsub('{(%a+)}', values))
end
gov.fill = fill

-- Строки уходят через общую очередь. Если собеседование отменили, остаток не отправится.
local function broadcast(text, session)
    for _, line in ipairs(U.lines(text)) do
        local ready = fill(line, session.start)
        G.chat.send(ready, {
            owner = 'gov', gap = cfg.lineDelay / 1000,
            ready = function() return gov.session == session end,
            send = cfg.dryRun and function()
                G.chat.say(('{D9A84E}[ТЕСТ %s]{FFFFFF} %s'):format(clock.full(os.time()), ready), 'Гос. волна', 'info')
            end or nil,
        })
    end
end

---------------------------------------------------------------- собеседование

local STEP = 600 -- между вещаниями 10 минут

local function build(start)
    local late = cfg.remDelay
    return {
        start = start, nick = G.account.nick, server = G.account.server, address = G.account.address,
        events = {
            { at = start,                   key = 'start',  name = 'Начало собеседования' },
            { at = start + STEP + late,     key = 'mid',    name = 'Напоминание 1' },
            { at = start + STEP * 2 + late, key = 'mid',    name = 'Напоминание 2' },
            { at = start + STEP * 3 + late, key = 'finish', name = 'Окончание собеседования' },
        },
    }
end

-- До какой секунды ещё можно отправить вещание i: строка должна уйти в свою минуту.
function gov.deadline(i)
    local session = gov.session
    return math.max(session.start + (i - 1) * STEP + 50, session.events[i].at + 20)
end

local function remember()
    cfg.session = gov.session and not gov.session.finishedAt and gov.session or nil
    G.store.save()
end

function gov.nextEvent()
    if not gov.session then return end
    for i, event in ipairs(gov.session.events) do
        if not event.done then return event, i end
    end
end

-- Собеседование принадлежит нику и серверу, на которых его запланировали:
-- с другого аккаунта гос. волну не отправляем.
function gov.foreign()
    local session, account = gov.session, G.account
    if not session or not session.nick or not account.online then return false end
    return session.nick ~= account.nick or not account.sameServer(session)
end

function gov.cancel(silent)
    gov.session = nil
    G.chat.drop('gov')
    remember()
    if not silent then say('собеседование отменено.', 'warn') end
end

function gov.fire(event)
    event.done, event.warned = true, true
    remember()
    if #U.lines(cfg.binds[event.key]) == 0 then
        if event.key == 'start' then
            say('время начала! Подай вещание через /lmenu.', 'warn')
            G.toast.show('Время начала собеседования: подай вещание через /lmenu', 'warn', 8)
        else
            say(event.name .. ': бинд пустой, ничего не отправлено.', 'warn')
        end
        return
    end
    broadcast(cfg.binds[event.key], gov.session)
end

-- Вернёт true и список предупреждений либо false и причину.
function gov.schedule(start)
    local session = gov.session
    if session and not session.finishedAt and session.events[1].done then
        return false, 'Собеседование уже идёт. Сначала отмени его.'
    end
    if not G.account.online then return false, 'Сначала зайди на сервер: собеседование привязывается к нику.' end
    local reason, warnings = kf.check(start)
    if reason then return false, reason end
    gov.session = build(start)
    remember()
    say(('собеседование запланировано на %s%s{FFFFFF}.'):format(G.theme.tag('accent'), clock.short(start)), 'ok')
    for _, text in ipairs(warnings) do say(text, 'warn') end
    return true, warnings
end

-- После перезапуска игры или скрипта продолжаем с того же места.
local function restore()
    local saved = cfg.session
    if type(saved) ~= 'table' or type(saved.events) ~= 'table' or #saved.events ~= 4 then cfg.session = nil return end
    local now = os.time()
    if now > saved.events[4].at + 60 then
        cfg.session = nil
        G.store.save()
        return
    end
    gov.session = saved
    for i, event in ipairs(saved.events) do
        if now > gov.deadline(i) then event.done, event.warned = true, true end
    end
    if not G.hello.pending then say('восстановлено собеседование на ' .. clock.short(saved.start) .. '.', 'ok') end
end

local function tick()
    kf.tick()
    local session = gov.session
    if not session then return end
    local now = os.time()

    if session.finishedAt then
        if now - session.finishedAt > 15 then gov.session = nil end
        return
    end

    local event, i = gov.nextEvent()
    if not event then
        session.finishedAt = now
        remember()
        say('собеседование завершено.', 'ok')
        return
    end

    -- на минуту напоминания забита другая орга: пишем после их строк
    if i > 1 and not event.checked and cfg.autoDelay > 0 then
        local slot = session.start + (i - 1) * STEP
        if now >= slot - (cfg.dLead + 20) and kf.fresh() then
            event.checked = true
            local other = kf.at(slot, false)
            if other and event.at < slot + cfg.autoDelay then
                event.at = slot + cfg.autoDelay
                remember()
                say(('%s в %s забито у %s, отправлю на %d сек позже.'):format(event.name, clock.short(slot), other.org, cfg.autoDelay), 'warn')
            end
        end
    end

    local allowed = G.account.spawned and not gov.foreign()

    -- предупреждение в /d перед вещанием
    if cfg.dNotice and not event.warned and allowed and now >= event.at - cfg.dLead and now < event.at then
        event.warned = true
        if #U.lines(cfg.binds[event.key]) > 0 then broadcast(cfg.dText, session) end
    end

    if now < event.at then return end
    if now <= gov.deadline(i) then
        if allowed then return gov.fire(event) end
        if not session.told then
            session.told = true
            say(gov.foreign() and ('это собеседование запланировано на %s, с этого аккаунта ничего не отправляю.'):format(session.nick)
                or 'жду входа на сервер, чтобы отправить: ' .. event.name, 'warn')
        end
        return
    end
    event.done, event.warned = true, true
    session.told = nil
    remember()
    if event.key == 'start' then
        say('время начала пропущено, собеседование отменено (п.10 правил).', 'err')
        gov.cancel(true)
    else
        say(('%s НЕ отправлено, опоздание %d сек. Кинь вручную, если нужно.'):format(event.name, now - event.at), 'err')
    end
end

------------------------------------------------------------------------- блок

local page = G.load('gov/page', gov)

-- Строка в блоке при входе: только если собеседование уже запланировано.
local function status()
    local session = gov.session
    if not session or session.finishedAt then return end
    local foreign = gov.foreign()
    return { name = 'Гос. волна', text = clock.short(session.start) .. (foreign and ' на ' .. session.nick or ''), state = foreign and 'off' or 'on' }
end

return {
    title    = 'Гос. волна',
    about    = 'Планировщик собеседований и забивы КФ',
    interval = 0.2,
    pages    = page.pages,
    start    = restore,
    status   = status,
    tick     = tick,
    opened   = function() if kf.ready() and os.time() - kf.lastTry > 15 then kf.sync(false) end end,
    stop     = function(quit)
        G.chat.drop('gov')
        gov.session = nil -- само собеседование остаётся в настройках и вернётся при включении
    end,
}
