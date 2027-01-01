-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Раздел «Настройки тулса»: вид меню, чат и реклама, горячие клавиши, обновление, сторож, состояние проекта.
local G = ...
local U, ui, theme = G.util, G.ui, G.theme
local raw = require 'mimgui'
local Vec2 = raw.ImVec2

local general = {}
local config = theme.config

-- Блоки, которые не загрузились вовсе: в панели слева их нет, поэтому говорим о них здесь.
local function drawProblems()
    if #G.problems == 0 then return end
    ui.section('Не загрузилось')
    for _, item in ipairs(G.problems) do ui.row(item.id, U.cut(item.text, 300), 0, 0, nil, 'err') end
end

local SNOW = { { 'off', 'Выкл' }, { 'winter', 'Зимой' }, { 'always', 'Всегда' } }

local function drawLook()
    ui.gap(6)
    local follow = config.accent == 'hud'
    ui.row('Цвет как в HUD', 'Тот же, что выбран в разделе HUD', 32 * ui.S, 18 * ui.S, function(x, y)
        if ui.switchAt('##follow', x, y, follow) then
            config.accent = follow and theme.current.id or 'hud'
            G.store.save()
        end
    end)
    if not follow then
        local picked = ui.swatches('Цвет акцента', theme.current.name, theme.ACCENTS, config.accent)
        if picked then config.accent = picked; G.store.save() end
    end
    ui.slide('Размер меню', 'Вместе с текстом. Тащи ползунок: покажу, каким оно станет', config, 'menu', 70, 200, 5, '%d%%')
    ui.slide('Размер окон поверх игры', 'Остров OBS, баннер, уведомления. Тоже с примеркой', config, 'scale', 70, 160, 5, '%d%%')
    ui.bool('Анимации меню', 'Плавные вкладки, страницы и прокрутка. Рисует их сам скрипт, браузер игры (CEF) не нагружается', config, 'motion')
    ui.choice('Размытие игры за меню', G.blur.why and 'Не вышло: ' .. G.blur.why or 'Пока меню открыто. Делает видеокарта, браузер игры не нагружается', G.blur.LEVELS, config, 'blur')
    ui.choice('Снег', 'Сугроб на верхнем краю меню: катай комки, ставь снеговика, кидайся. «Зимой» это с декабря по февраль', SNOW, config, 'snow')
end

-- Образцы сразу объясняют, что значит цвет.
local SAMPLES = { { 'info', 'Просто сообщение' }, { 'ok', 'Включилось или готово' }, { 'warn', 'Выключилось' }, { 'err', 'Ошибка' } }

local function drawChat()
    ui.section('Сообщения в чате')
    ui.bool('Сообщения плашками', 'Всё, что пишет GomezTools, лежит в чате на своей плашке, цвет говорит, что случилось', config, 'plates')
    if config.plates then
        local S = ui.S
        ui.gap(6)
        for i = 1, #SAMPLES, 2 do
            local x, y, w = ui.place()
            for n = 0, 1 do
                local item = SAMPLES[i + n]
                G.plates.sample(x + n * w / 2, y, 22 * S, item[1], 'Пример', item[2])
            end
            ui.finish(x, y, w, 30 * S)
        end
        local why = G.plates.why()
        if why then ui.note(why, 'warn') end
        ui.gap(4)
    elseif config.platesFell then
        ui.note('Я выключил их сам: игра два раза подряд оборвалась сразу после них', 'warn')
    end
    ui.bool('Блок при входе', 'Одно сообщение после авторизации: что запустилось и как открыть меню. Если что-то не запустилось, придёт в любом случае', config, 'greeting')
    if ui.action('Как выглядит блок', 'Напишет его в чат прямо сейчас', 'Показать') then G.hello.show() end
end

local ADVERT = { { 'window', 'Цветная' }, { 'ticket', 'Билет' }, { 'strip', 'Одна строка' } }

local function drawAdverts()
    ui.section('Реклама Аризоны при входе')
    ui.bool('Реклама плашкой в чат', 'Окно с рекламой не выскакивает, вместо него плашка в чате. Открой чат и нажми на неё, чтобы посмотреть само окно', config, 'adverts')
    if not config.adverts then return end
    ui.choice('Вид рекламы', 'Название, срок, призы и цвет берутся из самой рекламы', ADVERT, config, 'advertStyle')
    if ui.action('Как выглядит реклама', 'Напишет образец в чат', 'Показать') then
        if not G.advert.sample() then G.chat.warn((G.plates.why() or 'Плашек в чате сейчас нет') .. '. Пока их нет, реклама остаётся окном.') end
    end
    ui.note('Бывает, что в рекламе подарок. Чтобы забрать его, выключи «Реклама плашкой в чат» и перезайди: окно откроется как обычно')
    if not config.plates then ui.note('Плашки в чате выключены, поэтому реклама пока открывается окном', 'warn') end
end

local function drawKeys()
    ui.section('Горячие клавиши')
    for _, item in ipairs(G.hotkeys.list) do
        if G.events.alive(item.block) then ui.hotkey(item.id) end
    end
    if ui.action('Вернуть клавиши по умолчанию', nil, 'Сбросить') then G.hotkeys.reset() end
end

local function drawCommand()
    local name = '/' .. G.command.NAME
    ui.section('Команда ' .. name)
    ui.note(name .. ' открывает и закрывает меню. Чтобы сделать что-то сразу, без меню, допиши слова: удобно для биндера.')
    ui.gap(4)
    for _, tab in ipairs(G.menu.tabs()) do
        if tab.usage then ui.value(('%s %s'):format(name, tab.id), tab.title, tab.usage, 'text2', 'small') end
    end
end

local function drawState()
    local account = G.account
    ui.section('Сейчас')
    ui.value('Аккаунт', nil, account.online and ('%s, id %d'):format(account.nick, account.id) or 'не в игре', account.online and 'text' or 'text2')
    ui.value('Сервер', nil, account.server and account.server ~= '' and account.server or '—')
    ui.value('UID', 'Скрипт сам узнаёт его командой /id после спавна', account.uid and tostring(account.uid) or '—', nil, 'mono')
    if ui.action('Папка проекта', 'Папку data никому не отправляй: в ней журнал денег, чат и твои настройки', 'Открыть') then
        G.win.open(G.win.ansiToUtf8(G.root))
    end
    ui.section('Сообщить о проблеме')
    local letters = G.letters
    if letters.ready then
        ui.bool('Сообщать автору о поломках', 'Ошибка тулса или вылет игры уйдут автору сами, до пяти раз в день. И один раз, что тулс у тебя запустился. Ника, чата, денег и паролей там нет', letters.cfg, 'on')
        if letters.written() and ui.action('Что ушло автору', letters.at and 'Последнее письмо сегодня в ' .. os.date('%H:%M', letters.at) or 'Последнее письмо целиком', 'Посмотреть') then letters.open() end
    end
    local report, survey = G.report, G.survey
    if letters.ready then
        if ui.bool('Делиться данными о компьютере', 'Раз в неделю автору уйдут ' .. survey.LIST .. '. Чата, денег и паролей там нет', survey.cfg, 'on') then
            survey.decide(survey.cfg.on)
        end
        if ui.action('Что уйдёт в этой анкете', 'Покажу её целиком, отправлять не буду', 'Посмотреть') then survey.preview() end
        if ui.action('Политика конфиденциальности', 'Что тулс хранит, что и куда отправляет. Хочешь, чтобы автор удалил твои письма: напиши ему и назови номер ' .. letters.cfg.id, 'Открыть') then
            G.win.open(G.updater.site .. '/blob/main/PRIVACY.md')
        end
    end
    if not report.text then
        if ui.action('Отчёт для автора', 'Версия, что включено, ошибки и замеры. Ника, чата, денег и токенов в нём нет. Меню закроется на 4 секунды: померю игру без него', 'Собрать') then
            report.collect()
        end
    else
        local S = ui.S
        local names = { { 'GitHub', nil }, { 'Телеграм', nil }, { 'Посмотреть', 'ghost' } }
        local room = -8 * S
        for _, item in ipairs(names) do room = room + ui.measure(item[1]) + 32 * S end
        ui.row(('Отчёт от %s готов'):format(os.date('%H:%M', report.at)), 'Он уже скопирован. Открой, где удобнее, вставь через Ctrl+V и допиши своими словами, что случилось', room, 28 * S, function(rx, ry)
            for i = #names, 1, -1 do
                local bw = ui.measure(names[i][1]) + 24 * S
                if ui.buttonAt('##report' .. i, rx, ry, bw, names[i][1], names[i][2]) then
                    if i == 3 then report.open() else
                        report.copy()
                        G.win.open(i == 1 and G.updater.site .. '/issues/new?template=bug.yml' or 'https://t.me/attackpharse')
                    end
                end
                rx = rx + bw + 8 * S
            end
        end)
        if ui.action('Собрать ещё раз', nil, 'Собрать') then report.collect() end
    end
    if #G.events.errors > 0 then
        ui.section('Последние ошибки')
        for i, item in ipairs(G.events.errors) do
            if i > 5 then break end
            ui.row(('%s, %s'):format(os.date('%H:%M:%S', item.at), item.place), U.cut(item.text:match('^[^\n]*'), 220), 0, 0, nil, 'err')
        end
    end
end

-- Последнее на странице: значок, название и версия.
local since -- когда страница показалась: бот просыпается вместе с ней
local seen = 0
local function drawAbout()
    local S, now = ui.S, os.clock()
    if not since or now - seen > 0.3 then since = now end
    seen = now
    ui.gap(16)
    local x, y, w = ui.place()
    local side = math.floor(44 * S)
    ui.line(x, y, x + w, y, 'line')
    y = math.floor(y + 16 * S)
    G.logo.tile(x, y, side, G.logo.awake(now - since - 0.4))
    local _, th = ui.measure('А', 'semi')
    local _, small = ui.measure('А', 'small')
    local top = y + (side - th - small) / 2
    ui.text(x + side + 14 * S, top, 'GomezTools ' .. G.version, 'text', 'semi')
    ui.text(x + side + 14 * S, top + th, 'HUD, журнал денег, плашки ников, анти-АФК, OBS, гос. волна и «Тебя зовут» в одном скрипте', 'text2', 'small')
    ui.finish(x, y, w, side)
    ui.gap(12)
    ui.row('Автор Zagomez', 'Телеграм @attackpharse, почта goponos12@proton.me. Выдавать тулс за свой и перезаливать без разрешения нельзя',
        ui.measure('Написать') + ui.measure('Лицензия') + 56 * S, 28 * S, function(rx, ry)
        local bw = ui.measure('Лицензия') + 24 * S
        if ui.buttonAt('##license', rx, ry, bw, 'Лицензия', 'ghost') then G.win.open(G.win.ansiToUtf8(G.root) .. '\\LICENSE.txt') end
        if ui.buttonAt('##author', rx + bw + 8 * S, ry, ui.measure('Написать') + 24 * S, 'Написать') then G.win.open('https://t.me/attackpharse') end
    end)
end

-- Список пунктов с точками. Возвращает высоту.
local function bullets(x, y, room, lines, draw)
    local S = ui.S
    local _, line = ui.measure('А', 'small')
    local top = 0
    for _, text in ipairs(lines) do
        local _, h = ui.measure(text, 'small', room - 14 * S)
        if draw then
            ui.list():AddCircleFilled(Vec2(x + 3 * S, y + top + line / 2 + 0.5 * S), 2 * S, ui.c('text3'), 12)
            ui.text(x + 14 * S, y + top, text, 'text', 'small', nil, room - 14 * S)
        end
        top = top + h + 3 * S
    end
    return top
end

local function drawNews()
    local news = G.updater.current()
    if #news == 0 then return end
    ui.section('Что нового в ' .. G.version)
    local x, y, w = ui.place()
    ui.finish(x, y, w, bullets(x, y, w, news, true))
end

---------------------------------------------------------------------- обновление

local STEPS = { 'Проверить архив', 'Сохранить старую', 'Поставить новую', 'Запустить' }
local function drawSteps(x, y, w, step)
    local S = ui.S
    STEPS[1] = G.updater.from == 'github' and 'Скачать с GitHub' or 'Проверить архив'
    local part, cy = w / #STEPS, y + 11 * S
    for i, name in ipairs(STEPS) do
        local cx = x + part * (i - 0.5)
        local done, now = i < step, i == step
        if i > 1 then ui.line(cx - part + 16 * S, cy, cx - 16 * S, cy, i <= step and 'accent' or 'line', 1, 2 * S) end
        ui.list():AddCircleFilled(Vec2(cx, cy), 11 * S, ui.c(done and 'accent' or 'surface'), 32)
        ui.list():AddCircle(Vec2(cx, cy), 11 * S, ui.c((done or now) and 'accent' or 'line'), 32, 1.5 * S)
        if done then
            ui.line(cx - 4 * S, cy, cx - 1 * S, cy + 3.5 * S, 'onaccent', 1, 1.8 * S)
            ui.line(cx - 1 * S, cy + 3.5 * S, cx + 4.5 * S, cy - 3 * S, 'onaccent', 1, 1.8 * S)
        else
            local tw, th = ui.measure(tostring(i), 'small')
            ui.text(cx - tw / 2, cy - th / 2, tostring(i), now and 'accent' or 'text3', 'small')
        end
        local tw = ui.measure(name, 'small')
        ui.text(cx - tw / 2, cy + 17 * S, name, (done or now) and 'text' or 'text2', 'small')
    end
end

-- Карточка с полосой слева: заголовок, пояснение, список и кнопка. true, если нажали.
local function updateCard(title, hint, lines, button, kind)
    local S = ui.S
    local x, y, w = ui.place()
    local bw = button and ui.measure(button) + 40 * S or 0
    local room = w - 32 * S - (button and bw + 16 * S or 0)
    local _, th = ui.measure('А', 'semi')
    local _, hh = ui.measure(hint, 'small', room)
    local lh = #lines > 0 and bullets(0, 0, w - 32 * S, lines) + 6 * S or 0
    local h = 13 * S + th + hh + lh + 13 * S
    ui.box(x, y, w, h, 'surface')
    ui.frame(x, y, w, h, 'line')
    ui.list():AddRectFilled(Vec2(x, y), Vec2(x + 2 * S, y + h), ui.c(kind or 'accent'))
    ui.text(x + 16 * S, y + 13 * S, title, 'text', 'semi')
    ui.text(x + 16 * S, y + 13 * S + th, hint, 'text2', 'small', nil, room)
    if #lines > 0 then bullets(x + 16 * S, y + 13 * S + th + hh + 8 * S, w - 32 * S, lines, true) end
    local pressed = button and ui.buttonAt('##update' .. button, x + w - bw - 16 * S, y + 15 * S, bw, button, not kind and 'main' or nil)
    ui.finish(x, y, w, h)
    return pressed
end

local lookedAt = -100
local function drawUpdate()
    local S, updater, now = ui.S, G.updater, os.clock()
    if not ui.sift and now - lookedAt > 3 and not updater.step and not updater.waiting then updater.look() updater.refresh() updater.opened() lookedAt = now end -- страница открыта: смотрим чаще
    ui.gap(12)
    if updater.step then
        local x, y, w = ui.place()
        local h = 88 * S
        ui.box(x, y, w, h, 'surface')
        ui.frame(x, y, w, h, 'line')
        ui.list():AddRectFilled(Vec2(x, y), Vec2(x + 2 * S, y + h), ui.c('accent'))
        drawSteps(x, y + 20 * S, w, updater.step)
        ui.finish(x, y, w, h)
    elseif updater.waiting then
        if updateCard(('GomezTools %s на месте'):format(updater.waiting), 'Новая версия включится, когда перезайдёшь в игру', {}, 'Перезапустить сейчас', 'ok') then
            updater.restart()
        end
    elseif updater.found then
        local found = updater.found
        local lines = {}
        for i = 1, math.min(#found.news, 8) do lines[i] = found.news[i] end
        if #found.news > 8 then lines[9] = ('и ещё %d'):format(#found.news - 8) end
        local state = found.whole and 'цел, лишнего внутри нет' or 'проверяю, всё ли в нём цело…'
        local title, hint = 'В Загрузках лежит GomezTools ' .. found.version, ('У тебя стоит %s. %s, %s'):format(G.version, tostring(found.when), state)
        if found.github then title, hint = ('На GitHub вышла %s %s'):format(found.branch == 'beta' and 'бета-версия' or 'GomezTools', found.version), ('У тебя стоит %s. Скачаю, проверю и поставлю сам'):format(G.version) end
        if updateCard(title, hint, lines, found.whole and (found.github and 'Скачать и обновить' or 'Обновить') or nil) then
            updater.install()
        end
    elseif updater.same then
        if updateCard(('Стоит GomezTools %s, новее нет'):format(G.version), 'В Загрузках лежит архив этой же версии. Если какие-то файлы испортились, поставь её заново', {}, 'Поставить заново', 'text3') then
            updater.install(true)
        end
    else
        local newest = updater.net.last and not updater.net.trouble
        updateCard(('Стоит GomezTools %s'):format(G.version) .. (newest and ', новее нет' or ''),
            'Новая версия появится здесь сама: с GitHub или когда архив окажется в Загрузках. Распаковывать не нужно', {}, nil, newest and 'ok' or 'text3')
    end
    if updater.failed then
        ui.gap(8)
        ui.card('Не обновилось. ' .. updater.failed, 'err')
    end
    if updater.trouble and not updater.step then
        ui.gap(8)
        ui.card('Архив из Загрузок не подходит. ' .. updater.trouble, 'warn')
    end

    ui.section('GitHub')
    local net = updater.net
    local text = net.state == 'asking' and 'Спрашиваю…' or net.state == 'loading' and 'Качаю архив…' or net.trouble
        or net.at and ('Проверил в %s, там версия %s'):format(os.date('%H:%M', net.at), net.last) or 'Ещё не проверял'
    local room = ui.measure('Проверить') + ui.measure('Страница') + 56 * S
    ui.row('Проверить новую версию', text, room, 28 * S, function(rx, ry)
        local bw = ui.measure('Страница') + 24 * S
        if ui.buttonAt('##site', rx, ry, bw, 'Страница', 'ghost') then G.win.open(updater.site) end
        ui.disabled(net.state ~= nil or updater.step ~= nil, function()
            if ui.buttonAt('##ask', rx + bw + 8 * S, ry, ui.measure('Проверить') + 24 * S, 'Проверить') then updater.ask() end
        end)
    end, nil, net.trouble and 'warn' or nil)
    ui.bool('Следить за GitHub', 'Раз в несколько часов посмотрит, не вышла ли новая версия. Сам без спроса ничего не ставит', updater.cfg, 'github')
    if ui.bool('Бета-версии', 'Получать новое раньше остальных. В них бывают ошибки, прошлую версию всегда можно вернуть ниже', updater.cfg, 'beta') then updater.ask() end
    ui.bool('Следить за Загрузками', 'Скажет, когда архив с новой версией появится там', updater.cfg, 'watch')

    ui.section('Прошлые версии')
    if #updater.versions == 0 then ui.note('Пока пусто: первая копия появится, когда обновишься отсюда.') end
    ui.disabled(updater.step ~= nil or updater.waiting ~= nil, function()
        for _, info in ipairs(updater.versions) do
            if ui.action(info.version, info.text, 'Вернуть') then updater.back(info) end
        end
    end)
    ui.gap(4)
    ui.note('Храню три последние. Если новая не запустится, старая вернётся сама. Настройки не меняются ни там, ни там.')
    ui.gap(6)
    ui.bool('Перезапускаться сразу', 'Тулс исчезнет на пару секунд и вернётся уже новым. Выключишь, и новая версия включится, когда перезайдёшь в игру', updater.cfg, 'restart')
end

------------------------------------------------------------------------- сторож

-- Имя файла, пометка, где лежит, что настораживает и кнопки справа. Возвращает нажатую кнопку.
local function drawFile(id, name, mark, info, signs, buttons)
    local S = ui.S
    local x, y, w = ui.place()
    local _, th = ui.measure('А', 'semi')
    local _, small = ui.measure('А', 'small')
    local h = 12 * S + th + small + (#signs > 0 and 6 * S + small or 0) + 12 * S
    ui.line(x, y, x + w, y, 'line')
    local right, picked = x + w, nil
    for i = #buttons, 1, -1 do
        local text, kind = buttons[i][1], buttons[i][2]
        local bw = ui.measure(text) + (kind == 'ghost' and 16 or 24) * S
        right = right - bw
        if ui.buttonAt('##guard' .. id .. i, right, y + (h - 28 * S) / 2, bw, text, kind) then picked = i end
        right = right - 8 * S
    end
    local ty = y + 12 * S
    ui.list():PushClipRect(Vec2(x, y), Vec2(right, y + h), true)
    ui.text(x, ty, name, 'text', 'semi')
    local at = x + ui.measure(name, 'semi') + 10 * S
    local tw = ui.measure(mark, 'small')
    ui.box(at, ty + (th - small) / 2 - 1 * S, tw + 12 * S, small + 2 * S, 'warn', 0.16, 3)
    ui.text(at + 6 * S, ty + (th - small) / 2, mark, 'warn', 'small')
    ui.text(x, ty + th, info, 'text2', 'small')
    at = x
    local cy = ty + th + small + 6 * S
    for _, sign in ipairs(signs) do
        ui.list():AddCircleFilled(Vec2(at + 3.5 * S, cy + small / 2 + 0.5 * S), 3.5 * S, ui.c(sign[1]), 16)
        ui.text(at + 13 * S, cy, sign[2], 'text', 'small')
        at = at + 13 * S + ui.measure(sign[2], 'small') + 18 * S
    end
    ui.list():PopClipRect()
    ui.finish(x, y, w, h)
    return picked
end

local function files(n) return ('%d %s'):format(n, U.plural(n, 'файл', 'файла', 'файлов')) end

local function drawGuard()
    local guard = G.guard
    ui.gap(12)
    local fresh, changed = 0, 0
    for _, item in ipairs(guard.items) do if item.what == 'новый' then fresh = fresh + 1 else changed = changed + 1 end end
    local text, color
    if guard.busy then text, color = 'Проверяю файлы…', 'accent'
    elseif not guard.checkedAt then text, color = 'Ещё не проверял. Первая проверка только запоминает, что у тебя есть.', 'text3'
    elseif fresh + changed == 0 then text, color = 'Чужих и изменившихся файлов нет.', 'ok'
    else
        text = (fresh > 0 and ('Появилось: %s. '):format(files(fresh)) or '') .. (changed > 0 and ('Изменилось: %s. '):format(files(changed)) or '') .. 'Посмотри, твои ли они.'
        color = 'warn'
    end
    if ui.card(text, color, not guard.busy and 'Проверить снова' or nil) then guard.check(true, true) end

    for i, item in ipairs(U.copyList(guard.items)) do
        local picked = drawFile(i, item.name, item.what, item.info, item.signs, { { 'В папке', 'ghost' }, { 'Выключить', 'danger' }, { 'Это моё' } })
        if picked == 1 then G.menu.hide() G.win.showInFolder(item.path) elseif picked == 2 then guard.disable(item) elseif picked == 3 then guard.accept(item) end
    end
    local off = guard.disabled()
    if #off > 0 then
        ui.section('Выключенные')
        for i, item in ipairs(off) do
            local info = ('Файл на месте, к имени дописано .off%s'):format(item.restart and '. Перестанет работать после перезапуска игры' or '')
            if drawFile('off' .. i, item.name, 'выключен', info, {}, { { 'Вернуть' } }) then guard.enable(item.path) end
        end
    end

    ui.section('За чем слежу')
    ui.value('Скрипты', 'Папка moonloader вместе с lib', files(guard.counts.lua), 'text2', 'small')
    ui.value('Модули', '.asi в папке игры, cleo и SAMPFUNCS', files(guard.counts.asi), 'text2', 'small')
    ui.value('Последняя проверка', nil, guard.checkedAt and os.date('%H:%M:%S', guard.checkedAt) or '–', 'text2', 'mono')
    ui.bool('Проверять самому', 'При входе в игру и раз в 5 минут, понемногу, чтобы не просаживать FPS', guard.cfg, 'auto')
    ui.field('Не следить за', 'Имена файлов через запятую: например, скрипт, который сам сейчас пишешь', guard.cfg, 'skip', { max = 300, width = 340 })
    ui.gap(8)
    ui.note('Это не антивирус. Сторож замечает, что файл новый или изменился, и показывает, что в нём настораживает. Решаешь ты.')
end

general.pages = {
    { id = 'look',   title = 'Вид меню',       about = 'Цвет, размер, анимации, снег и размытие', draw = drawLook },
    { id = 'chat',   title = 'Чат и реклама',  about = 'Как тулс пишет в чат и что делать с рекламой при входе', draw = function() drawChat() drawAdverts() end },
    { id = 'keys',   title = 'Клавиши',        about = 'Все горячие клавиши в одном месте и команда /gomez', draw = function() drawKeys() drawCommand() end },
    { id = 'update', title = 'Обновление',     about = 'Новая версия с GitHub или из «Загрузок», возврат к прошлой', draw = function() G.prank.card() drawUpdate() end },
    { id = 'guard',  title = 'Сторож папки',   about = 'Следит за чужими скриптами в папке moonloader', draw = drawGuard },
    { id = 'about',  title = 'О проекте',      about = 'Аккаунт, отчёт об ошибке, что нового и лицензия', draw = function() G.prank.card() drawProblems() drawState() drawNews() drawAbout() end },
}

return general
