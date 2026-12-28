-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Вкладка «Гос. волна» и баннер с отсчётом.
local G, gov = ...
local U, ui, theme = G.util, G.ui, G.theme
local cfg, clock, kf = gov.cfg, gov.clock, gov.kf
local raw = require 'mimgui'
local im, Vec2 = ui.im, raw.ImVec2

local typed, answer, answerKind = '', nil, nil

------------------------------------------------------------------------- план

local function plan()
    local t, reason, far = gov.parseTime(typed)
    if not t then answer, answerKind = reason, 'err' return end
    local ok, result = gov.schedule(t)
    if not ok then answer, answerKind = result, 'err' return end
    local text = 'Запланировано на ' .. clock.short(t) .. '.'
    for _, line in ipairs(far and { far, unpack(result) } or result) do text = text .. '\n' .. line end
    answer, answerKind, typed = text, (far or #result > 0) and 'warn' or 'ok', ''
end

local function drawSlots()
    local S = ui.S
    local slots = gov.nextSlots(5)
    local w = 62 * S
    ui.row('Ближайшие слоты', cfg.vkEnabled and 'Красная полоса: занято в КФ, зелёная: твой забив' or 'Нажми, чтобы подставить время',
        #slots * (w + 6 * S) - 6 * S, 28 * S, function(x, y)
        for i, t in ipairs(slots) do
            local px = x + (i - 1) * (w + 6 * S)
            local busy, mine = kf.at(t, false), kf.at(t, true)
            if ui.buttonAt('##slot' .. i, px, y, w, clock.short(t), nil, 'mono') then typed = clock.short(t) end
            if busy then ui.tip(('Занято: %s (%s)'):format(busy.org, busy.reason)) end
            if busy or mine then
                ui.list():AddRectFilled(Vec2(px, y + 26 * S), Vec2(px + w, y + 28 * S), ui.c(busy and 'err' or 'ok'))
            end
        end
    end)
end

local function drawSession()
    local session = gov.session
    local nextOne = gov.nextEvent()
    ui.section('Расписание')
    if gov.foreign() then
        ui.card(('Запланировано на %s, %s. С этого аккаунта ничего не отправится.'):format(session.nick, session.server or ''), 'warn')
    end
    for _, event in ipairs(session.events) do
        local text, color = 'ждёт', 'text2'
        if event.done then text, color = 'готово', 'ok'
        elseif event == nextOne then text, color = 'через ' .. U.clock(event.at - os.time()), 'accent' end
        ui.value(clock.full(event.at) .. '   ' .. event.name, nil, text, color)
    end
    ui.gap(8)
    local pressed = ui.buttons('session', nextOne and
        { { 'Отправить следующий шаг сейчас' }, { 'Скопировать забив для КФ' }, { 'Отменить', 'danger' } }
        or { { 'Отправлено всё', 'ghost' }, { 'Скопировать забив для КФ' } })
    if pressed == 1 and nextOne and not gov.foreign() then
        gov.fire(nextOne)
    elseif pressed == 2 then
        local text = ('%s || %s || Собеседование'):format(clock.short(session.start), cfg.tag)
        setClipboardText(U.cp(text))
        G.toast.show('Скопировано: ' .. text, 'ok')
    elseif pressed == 3 then
        gov.cancel()
        answer = nil
    end
end

local function drawBookings()
    ui.section('Забито в КФ')
    if ui.action(cfg.vkTitle ~= '' and cfg.vkTitle or 'Беседа КФ', kf.status, kf.busy and 'Обновляю…' or 'Обновить') then kf.sync(true) end
    local now, session, shown = os.time(), gov.session, 0
    for _, item in ipairs(kf.bookings) do
        if item.at >= now - 1800 then
            shown = shown + 1
            local text, color = item.reason, 'text'
            if item.canceled then text, color = 'отменено', 'text3'
            elseif item.mine then text, color = item.reason .. ' · ты', 'ok'
            elseif session then
                for k = 0, 3 do
                    if math.floor(item.at / 60) == math.floor((session.start + k * 600) / 60) then color = 'warn' end
                end
            end
            ui.value(clock.short(item.at) .. '   ' .. item.org, nil, U.cut(text, 44), color, 'small')
        end
    end
    if shown == 0 and kf.ok then ui.note('Ближайших забивов нет.') end
end

local function drawPlan()
    local S = ui.S
    ui.gap(16)
    if cfg.dryRun then
        if ui.card('Тестовый режим: строки видны только тебе, на сервер ничего не уходит.', 'warn', 'Выключить тест') then
            cfg.dryRun = false
            G.store.save()
        end
    end
    ui.value('Время сервера', ('UTC%+d, сверь с /time в игре'):format(cfg.utcOffset), clock.full(os.time()), nil, 'mono')
    if not gov.session or not gov.session.events[1].done then
        ui.row('Новое собеседование', 'Время начала по серверу, только :05 :15 :25 :35 :45 :55', 236 * S, 28 * S, function(x, y, w)
            local text, entered = ui.inputAt('##time', x, y, 92 * S, typed, { hint = '15:35', max = 8, enter = true, font = 'mono' })
            if text then typed, answer = text, nil end
            if ui.buttonAt('##plan', x + 100 * S, y, w - 100 * S, 'Запланировать', 'main') or entered then plan() end
        end)
        drawSlots()
    end
    if answer then ui.gap(8) ui.card(answer, answerKind) end
    if gov.session then drawSession() end
    ui.section('Задержки')
    ui.slide('Напоминания и концовка позже на', 'Если минуту напоминания забила другая орга, хватит 20-30 сек. Действует со следующего собеседования',
        cfg, 'remDelay', 0, 60, 1, '%d с', 200)
    if cfg.vkEnabled then
        ui.slide('Сдвиг при чужом забиве', 'Сам отложит напоминание, если эту минуту в КФ забил кто-то другой', cfg, 'autoDelay', 0, 60, 1, '%d с', 200)
        drawBookings()
    end
end

------------------------------------------------------------------------- бинды

local function editor(title, hint, key, lines)
    ui.gap(12)
    local S = ui.S
    local x, y, w = ui.place()
    ui.text(x, y, title, 'text')
    ui.text(x, y + 20 * S, hint, 'text2', 'small')
    ui.finish(x, y, w, 42 * S)
    local ix, iy = ui.place()
    local height = lines * ui.font.normal.size + 14 * S
    local text = ui.inputAt('##bind' .. key, ix, iy, w, cfg.binds[key], { lines = lines, max = 1024 })
    if text then cfg.binds[key] = text; G.store.save() end
    ui.finish(ix, iy, w, height + 6 * S)

    local count = #U.lines(cfg.binds[key])
    local x2, y2 = ui.place()
    local note, color = ('Строк: %d'):format(count), 'text2'
    if count == 2 or count > 3 then note, color = ('Строк: %d. Можно только 1 или 3 (п.5)'):format(count), 'err' end
    ui.text(x2, y2 + 6 * S, note, color, 'small')
    local bw = ui.measure('Предпросмотр в чат', 'small') + 24 * S
    if ui.buttonAt('##preview' .. key, x2 + w - bw, y2, bw, 'Предпросмотр в чат', nil, 'small') then
        for _, line in ipairs(U.lines(cfg.binds[key])) do
            G.chat.say('{8B909A}предпросмотр{FFFFFF} ' .. gov.fill(line, gov.session and gov.session.start), 'Гос. волна', 'info')
        end
        if count == 0 then gov.say('бинд пустой.', 'warn') end
    end
    ui.finish(x2, y2, w, 32 * S)
end

local function drawBinds()
    ui.gap(16)
    ui.field('Тег', 'Подставится вместо {tag}', cfg, 'tag', { max = 32 })
    ui.field('Организация', 'Подставится вместо {org}. Время начала: {time}', cfg, 'org', { max = 64 })
    editor('Начало', 'Пусто: подаёшь сам через /lmenu, скрипт только напомнит. Каждая строка отдельное сообщение', 'start', 4)
    editor('Середина', 'Отправляется дважды: через 10 и 20 минут', 'mid', 2)
    editor('Окончание', 'Через 30 минут после начала', 'finish', 2)
    ui.section('Рация')
    ui.bool('Предупреждать в /d перед вещанием', 'Правило 5, «Подробно»', cfg, 'dNotice')
    ui.disabled(not cfg.dNotice, function()
        ui.slide('За сколько секунд', nil, cfg, 'dLead', 1, 60, 1, '%d с', 200)
        local S = ui.S
        ui.gap(8)
        local x, y, w = ui.place()
        local text = ui.inputAt('##dtext', x, y, w, cfg.dText, { max = 256 })
        if text then cfg.dText = text; G.store.save() end
        ui.finish(x, y, w, 36 * S)
    end)
end

---------------------------------------------------------------------- ВК и КФ

local tokenText

local function drawBrowser()
    ui.note('Токен и беседа настраиваются в расширении GovScheduler Bridge. Раз в минуту оно сохраняет забивы в файл, скрипт читает его каждые 15 секунд.')
    ui.field('Файл от расширения', 'Пусто: Загрузки\\GovScheduler\\kf.json', cfg, 'bridgePath',
        { width = 380, max = 260, hint = U.cut(G.win.ansiToUtf8(kf.file()), 52), trim = true })
    if ui.action('Проверить сейчас', kf.status, 'Проверить') then kf.sync(true) end
    if kf.secret.token ~= '' and ui.action('Токен ВК в игре', 'В этом режиме он не нужен', 'Удалить', 'danger') then
        kf.secret.token, kf.secret.expires = '', 0
        G.store.save('secrets')
    end
end

local function drawDirect()
    local S, secret = ui.S, kf.secret
    tokenText = tokenText or secret.token
    ui.row('Токен', 'Можно вставить всю ссылку из адресной строки', 380 * S, 28 * S, function(x, y, w)
        local text = ui.inputAt('##token', x, y, w - 104 * S, tokenText, { max = 1024, password = true })
        if text then tokenText = text end
        if ui.buttonAt('##apply', x + w - 96 * S, y, 96 * S, 'Применить') then
            local expires = tonumber(tokenText:match('expires_in=(%d+)') or '')
            secret.token = tokenText:match('access_token=([^&%s]+)') or U.trim(tokenText)
            secret.expires = expires == 0 and -1 or expires and os.time() + expires or 0
            tokenText = secret.token
            kf.chats, kf.ok = nil, false
            kf.status = 'Токен сохранён. Нажми «Найти беседы».'
            G.store.save('secrets')
        end
    end)
    if secret.token ~= '' then
        local text, color = 'Срок неизвестен: вставлен без ссылки', 'text2'
        if secret.expires == -1 then
            text, color = 'Бессрочный', 'ok'
        elseif secret.expires > 0 then
            local left = secret.expires - os.time()
            text, color = left > 0 and 'Истекает через ' .. U.clock(left) or 'Истёк, получи новый', left > 3600 and 'text2' or left > 0 and 'warn' or 'err'
        end
        ui.value('Срок токена', nil, text, color)
    end
    ui.gap(8)
    local pressed = ui.buttons('vk', { { 'Открыть vkhost.github.io' }, { 'Найти беседы' }, { 'Удалить токен', 'danger' } })
    if pressed == 1 then
        G.win.open('https://vkhost.github.io/')
    elseif pressed == 2 then
        kf.findChats()
    elseif pressed == 3 then
        secret.token, secret.expires, tokenText = '', 0, ''
        kf.bookings, kf.ok, kf.status = {}, false, 'Токен удалён.'
        G.store.save('secrets')
    end
    if kf.chats then
        local before = cfg.vkPeer
        if ui.select('Беседа КФ', nil, kf.chats, cfg, 'vkPeer') and cfg.vkPeer ~= before then
            for _, item in ipairs(kf.chats) do if item[1] == cfg.vkPeer then cfg.vkTitle = item[2] end end
            kf.sync(true)
        end
    elseif cfg.vkPeer ~= 0 then
        ui.value('Беседа КФ', nil, cfg.vkTitle)
    end
    ui.slide('Обновлять раз в', nil, cfg, 'vkInterval', 30, 300, 10, '%d с', 200)
    ui.gap(8)
    ui.card('Токен даёт доступ к аккаунту. Он лежит в data\\secrets.json, этот файл никому не отправляй.', 'warn')
    ui.note(kf.status, kf.ok and 'text2' or 'err')
end

local function drawVk()
    ui.gap(16)
    if ui.bool('Читать забивы из беседы КФ', 'Скрипт только читает беседу и ничего туда не пишет', cfg, 'vkEnabled') then kf.lastTry = 0 end
    ui.disabled(not cfg.vkEnabled, function()
        if ui.choice('Откуда брать', cfg.vkSource == 'browser' and 'Нужно расширение Chrome' or 'Нужен VPN на весь компьютер',
            { { 'browser', 'Через браузер' }, { 'direct', 'Напрямую из игры' } }, cfg, 'vkSource') then
            kf.ok, kf.lastTry, kf.status = false, 0, 'Ещё не читал'
        end
        ui.gap(8)
        if cfg.vkSource == 'browser' then drawBrowser() else drawDirect() end
    end)
end

local function drawSettings()
    ui.gap(16)
    ui.bool('Тестовый режим', 'Строки видны только тебе, на сервер ничего не уходит', cfg, 'dryRun')
    ui.stepper('Часовой пояс сервера', 'Arizona живёт по МСК, это UTC+3', cfg, 'utcOffset', -12, 14, 1, '%+d')
    ui.slide('Пауза между строками', 'Слишком маленькая: сервер ответит «Не флуди»', cfg, 'lineDelay', 500, 3000, 100, function(v) return ('%.1f с'):format(v / 1000) end, 200)
    if ui.action('Место баннера', 'Пока меню открыто, баннер можно таскать мышкой', 'Вернуть в центр') then
        cfg.bannerX, cfg.bannerY = -1, 60
        G.store.save()
    end
end

----------------------------------------------------------------------- баннер

G.overlay.add('gov', 'баннер', function() return gov.session ~= nil end, function()
    local S, session, now = ui.S, gov.session, os.time()
    local event, i = gov.nextEvent()
    local title = ('Собеседование [%s] в %s'):format(cfg.tag, clock.short(session.start))
    if cfg.dryRun then title = 'ТЕСТ · ' .. title end
    local main, color = 'Собеседование окончено', 'ok'
    local note = 'Сервер ' .. clock.full(now)
    if event and not session.finishedAt then
        local left = event.at - now
        main = i == 1 and 'До начала ' .. U.clock(left) or event.name .. ' через ' .. U.clock(left)
        color = left <= 60 and 'warn' or 'text'
        note = ('Этап %d из 4 · сервер %s'):format(i, clock.full(now))
    end
    if gov.foreign() then note, color = 'Запланировано на ' .. session.nick .. ', здесь не отправляю', 'text3' end

    local w1, h1 = ui.measure(title, 'small')
    local w2, h2 = ui.measure(main, 'big')
    local w3, h3 = ui.measure(note, 'small')
    local w, h = math.max(w1, w2, w3, 220 * S) + 32 * S, h1 + h2 + h3 + 30 * S
    local screen = raw.GetIO().DisplaySize
    local x = (cfg.bannerX < 0 and screen.x / 2 or cfg.bannerX) - w / 2
    local y = U.clamp(cfg.bannerY, 0, screen.y - h)
    x = U.clamp(x, 0, screen.x - w)

    local moving = G.menu.open
    raw.SetNextWindowPos(Vec2(math.floor(x), math.floor(y)))
    raw.SetNextWindowSize(Vec2(w, h))
    im.PushStyleVarFloat(raw.StyleVar.WindowBorderSize, 0)
    im.Begin('##govbanner', nil, G.overlay.FLAGS + raw.WindowFlags.NoBackground + raw.WindowFlags.NoMove + (moving and 0 or G.overlay.PASSIVE))
    local p = raw.GetWindowPos()
    ui.box(p.x, p.y, w, h, 'bg', 0.92)
    ui.frame(p.x, p.y, w, h, moving and 'accent' or 'line', moving and 0.6 or 1)

    -- четыре деления снизу: сколько вещаний уже прошло
    local part = (w - 32 * S - 3 * 6 * S) / 4
    for k, item in ipairs(session.events) do
        local px = p.x + 16 * S + (k - 1) * (part + 6 * S)
        ui.box(px, p.y + h - 8 * S, part, 2 * S, item.done and 'ok' or item == event and 'accent' or 'line', nil, 1)
    end
    ui.text(p.x + (w - w1) / 2, p.y + 8 * S, title, cfg.dryRun and 'warn' or 'accent', 'small')
    ui.text(p.x + (w - w2) / 2, p.y + 8 * S + h1, main, color, 'big')
    ui.text(p.x + (w - w3) / 2, p.y + 8 * S + h1 + h2, note, 'text2', 'small')

    if moving then
        local dx, dy = ui.drag('##drag', p.x, p.y, w, h)
        if dx then
            cfg.bannerX, cfg.bannerY = p.x + w / 2 + dx, p.y + dy
            G.store.save()
        end
    end
    im.End()
    im.PopStyleVar(1)
end)

return {
    pages = {
        { id = 'plan',  title = 'Собеседование', about = 'Когда и что писать в гос. волну', draw = drawPlan },
        { id = 'binds', title = 'Бинды', about = 'Свои тексты на кнопки',         draw = drawBinds },
        { id = 'vk',    title = 'ВК и КФ', about = 'Забивы из беседы ВК',       draw = drawVk },
        { id = 'more',  title = 'Настройки', about = 'Проверка времени, пробный запуск',     draw = drawSettings },
    },
}
