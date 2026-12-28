-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Вкладка «Жалобы»: новая жалоба, очередь, шаблоны и настройки.
local G, forum = ...
local U, ui, theme = G.util, G.ui, G.theme
local raw = require 'mimgui'
local Vec2 = raw.ImVec2
local cfg, draft, link, queue = forum.cfg, forum.draft, forum.link, forum.queue
local d = cfg.draft

local page = {}

-------------------------------------------------------------------------- мелочи

-- Подпись над полем, справа может быть пояснение.
local function label(text, more, color)
    local S = ui.S
    local x, y, w = ui.place()
    ui.text(x, y, text, 'text2', 'small')
    if more then ui.text(x + w - ui.measure(more, 'small'), y, more, color or 'text2', 'small') end
    ui.finish(x, y, w, 21 * S)
end

-- Поле или список во всю ширину колонки. button: { надпись, ширина } справа от него.
local function control(h, fn)
    local x, y, w = ui.place()
    fn(x, y, w)
    ui.finish(x, y, w, h * ui.S)
    ui.gap(11)
end

-- Ряд кнопок-вариантов с переносом: { значение, надпись }. Ответ: на что нажали.
local function chips(id, items, current)
    local S, picked = ui.S, nil
    local x, y, w = ui.place()
    local at, h = x, 24 * S
    for i, item in ipairs(items) do
        local tw, th = ui.measure(item[2], 'small')
        local cw = tw + 16 * S
        if at > x and at + cw > x + w then at, y = x, y + h + 6 * S end
        local pressed, hovered = ui.zone(id .. i, at, y, cw, h)
        local on, hot = item[1] == current, ui.hot(id .. i, hovered)
        ui.box(at, y, cw, h, theme.mix('surface', 'raised', hot))
        ui.frame(at, y, cw, h, on and 'accent' or theme.mix('line', 'text3', hot))
        ui.text(at + 8 * S, y + (h - th) / 2, item[2], on and 'text' or theme.mix('text2', 'text', hot), 'small')
        if pressed then picked = item[1] end
        at = at + cw + 6 * S
    end
    ui.finish(x, y, w, h)
    return picked
end

-- Текст по словам с переносом. {метки}, которые ещё нечем заполнить, выделены. Без draw только считает высоту.
local function flow(x, y, room, text, font, draw)
    local S = ui.S
    local space = ui.measure('а а', font) - 2 * ui.measure('а', font)
    local _, line = ui.measure('А', font)
    local top = 0
    for row in (text .. '\n'):gmatch('(.-)\n') do
        local at = 0
        for word in row:gmatch('%S+') do
            local w = ui.measure(word, font)
            if at > 0 and at + w > room then at, top = 0, top + line + 1 * S end
            if draw then ui.text(x + at, y + top, word, word:find('{[^{}]+}') and 'warn' or 'text', font) end
            at = at + w + space
        end
        top = top + line + 3 * S
    end
    return top
end

local function dot(x, y, h, color) ui.list():AddCircleFilled(Vec2(x + 3.5 * ui.S, y + h / 2 + 0.5 * ui.S), 3.5 * ui.S, ui.c(color), 16) end

-- Обрезать строку, чтобы влезла в ширину.
local function fit(text, font, room)
    if ui.measure(text, font) <= room then return text end
    local count = U.len(text)
    while count > 1 and ui.measure(U.cut(text, count), font) > room do count = count - math.max(1, math.floor(count / 20)) end
    return U.cut(text, count)
end

------------------------------------------------------------------------- новая

local function sectionName(item) return item.server and item.server ~= '' and item.name .. ', ' .. item.server or item.name end

local function proofs()
    local obs = G.byId.obs
    return obs and G.events.alive('obs') and obs.proof or nil
end

local function drawForm()
    local S = ui.S
    local section = forum.section()
    local prefixes = section and section.prefixes or {}
    local here = draft.number(d.server or G.account.server)
    local other = section and section.number and here and section.number ~= here
    label('Куда', other and 'это другой сервер' or nil, 'warn')
    control(28, function(x, y, w)
        local items = {}
        for i, item in ipairs(cfg.sections) do items[i] = { item.url, sectionName(item) } end
        local half = #prefixes > 0 and math.floor(w * 0.6) or w
        local picked = ui.selectAt('##forumsection', x, y, half, items, cfg.section)
        if picked and picked ~= cfg.section then cfg.section, cfg.prefix = picked, '0' G.store.save() end
        if #prefixes > 0 then
            local list = { { '0', 'Без префикса' } }
            for _, item in ipairs(prefixes) do list[#list + 1] = { item.id, item.name } end
            local chosen = ui.selectAt('##forumprefix', x + half + 8 * S, y, w - half - 8 * S, list, cfg.prefix)
            if chosen then cfg.prefix = chosen G.store.save() end
        end
    end)

    local proof = proofs()
    if proof and not ui.sift then proof.seenAt = os.clock() end -- список доказательств читается, пока его кто-то смотрит
    label('Доказательство')
    control(28, function(x, y, w)
        local items, there = { { '', 'Без него, всё впишу сам' } }, d.proof == nil
        for _, item in ipairs(proof and proof.list or {}) do
            if item.ready then
                items[#items + 1] = { item.path, item.when:gsub(':%d%d$', '') .. ', ' .. (item.place or '') }
                there = there or item.path == d.proof
            end
        end
        if not there then items[#items + 1] = { d.proof, (d.at and os.date('%d.%m, %H:%M, ', d.at) or '') .. (d.place or '') } end -- старое, в списке его уже нет
        local picked = ui.selectAt('##forumproof', x, y, w, items, d.proof or '')
        if picked == '' then
            d.proof, d.at, d.place, d.near, d.me, d.server = nil, nil, nil, nil, nil, nil
            G.store.save()
        elseif picked then
            for _, item in ipairs(proof.list) do if item.path == picked then draft.from(item) end end
        end
    end)

    local typed = U.trim(d.nick or '')
    local found = typed:find('^%d+$') and draft.nick() or nil
    label('На кого', found and (found ~= '' and found or 'нет такого ID') or nil, found and (found ~= '' and 'ok' or 'warn'))
    control(28, function(x, y, w)
        local text = ui.inputAt('##forumnick', x, y, w, d.nick, { hint = 'Ник или ID', max = 24 })
        if text then d.nick = text G.store.save() end
    end)
    if d.near and #d.near > 0 then
        ui.gap(-5)
        local items = {}
        for i = 1, math.min(6, #d.near) do local name = d.near[i]:match('^%S+') items[i] = { name, name } end
        local picked = chips('##forumnear', items, typed)
        if picked then d.nick = picked G.store.save() end
        ui.gap(11)
    end

    label('Что случилось')
    do
        local items = {}
        for i, item in ipairs(cfg.templates) do items[i] = { i, item.name } end
        local picked = chips('##forumtemplate', items, cfg.template)
        if picked then cfg.template, d.title, d.text = picked, nil, nil G.store.save() end
        ui.gap(6)
    end
    control(28, function(x, y, w)
        local template = draft.template()
        local text = ui.inputAt('##forumreason', x, y, w, d.reason, { hint = template and template.reason or '', max = 300 })
        if text then d.reason = text G.store.save() end
    end)

    label('Ссылка на видео или скриншот')
    control(28, function(x, y, w)
        local bw = ui.measure('Вставить') + 24 * S
        local text = ui.inputAt('##forumlink', x, y, w - bw - 8 * S, d.link, { hint = 'https://', max = 500 })
        if text then d.link = text G.store.save() end
        if ui.buttonAt('##forumpaste', x + w - bw, y, bw, 'Вставить') then
            d.link = U.trim(U.utf(getClipboardText() or '')):gsub('%s+', ' ')
            G.store.save()
        end
    end)

    local allowed, shot = not section or section.attach ~= false, draft.shot()
    ui.disabled(not shot or not allowed, function()
        ui.bool('Приложить скриншот', not allowed and 'Здесь форум не даёт прикладывать файлы, нужна ссылка' or shot and 'Тот, что с /time, из этого доказательства'
            or d.proof and 'В этом доказательстве его нет' or 'Сначала выбери доказательство', cfg, 'attach')
    end)
end

-- Картинка скриншота, если он приложится. Второй ответ: приложится ли.
local function picture()
    if not draft.attached() then return end
    local proof = proofs()
    for _, item in ipairs(proof and proof.list or {}) do
        if item.path == d.proof then return item.picture and G.byId.obs.thumbs.texture(item.picture), true end
    end
    return nil, true
end

page.editing = false -- правишь текст сам
local function drawPreview()
    local S = ui.S
    local x, y, w = ui.place()
    local pad = 14 * S
    local title, text = draft.compose()
    local own = d.title ~= nil or d.text ~= nil
    local room = w - 2 * pad
    local h = page.formHeight or 420 * S
    ui.box(x, y, w, h, 'surface')
    ui.frame(x, y, w, h, 'line')
    ui.text(x + pad, y + 11 * S, own and 'Правил сам: поля слева его не меняют' or 'Так будет на форуме', 'text2', 'small')
    local size = U.len(title)
    if size > draft.TITLE - 30 then
        local note = ('%d из %d'):format(size, draft.TITLE)
        ui.text(x + w - pad - ui.measure(note, 'small'), y + 11 * S, note, size > draft.TITLE and 'err' or 'text2', 'small')
    end
    local at = y + 34 * S
    if page.editing then
        local line = ui.inputAt('##forumtitle', x + pad, at, room, title, { max = 200 })
        if line then d.title = line G.store.save() end
        at = at + 36 * S
        local body = ui.inputAt('##forumtext', x + pad, at, room, text, { max = 4000, lines = 12 })
        if body then d.text = body G.store.save() end
    else
        at = at + flow(x + pad, at, room, title, 'semi', true) + 4 * S
        ui.line(x + pad, at, x + w - pad, at, 'line')
        at = at + 10 * S
        ui.list():PushClipRect(Vec2(x, at), Vec2(x + w, y + h - 48 * S), true)
        at = at + flow(x + pad, at, room, text, 'normal', true) + 6 * S
        local texture, there = picture()
        if there then
            local pw, ph = 160 * S, 90 * S
            ui.box(x + pad, at, pw, ph, 'bg')
            if texture then
                ui.list():AddImageRounded(texture, Vec2(x + pad, at), Vec2(x + pad + pw, at + ph), Vec2(0, 0), Vec2(1, 1), ui.c('white'), 4 * S, 15)
            else
                local tw, th = ui.measure('Скриншот', 'small')
                ui.text(x + pad + (pw - tw) / 2, at + (ph - th) / 2, 'Скриншот', 'text2', 'small')
            end
        end
        ui.list():PopClipRect()
    end
    local by = y + h - 28 * S - 10 * S
    local word = page.editing and 'Готово' or 'Править текст'
    local bw = ui.measure(word) + 24 * S
    if ui.buttonAt('##forumedit', x + pad, by, bw, word) then page.editing = not page.editing end
    if own and ui.buttonAt('##forumauto', x + pad + bw + 8 * S, by, nil, 'Собрать заново', 'ghost') then
        d.title, d.text, page.editing = nil, nil, false
        G.store.save()
    end
    ui.finish(x, y, w, h)
end

-- Что с браузером: { цвет, текст }.
local function browserState()
    if link.guest then return 'ok', 'Браузер на связи' end
    return cfg.known and 'warn' or 'text3', cfg.known and 'Браузер закрыт, жалоба его подождёт' or 'Браузер ещё не подключён'
end

local function drawNew()
    local S = ui.S
    ui.gap(14)
    if not link.guest and not cfg.known then
        if ui.card('Отправляет жалобы твой браузер: там ты уже вошёл на форум, поэтому пароль скрипту не нужен. Подключи его один раз, это минута.', 'accent', 'Подключить') then G.menu.show('forum/setup') end
        ui.gap(6)
    elseif #cfg.sections == 0 then
        if ui.card('Осталось сказать, куда писать: добавь раздел форума с жалобами. Хватит ссылки на него.', 'accent', 'Добавить раздел') then G.menu.show('forum/setup') end
        ui.gap(6)
    end
    local _, _, w = ui.place()
    local left = math.floor(w * 0.46)
    ui.columns(20 * S, { { left, function()
        local _, y = ui.place()
        drawForm()
        local _, bottom = ui.place()
        page.formHeight = bottom - y
    end }, { w - left - 20 * S, drawPreview } })
end

local function drawSend()
    local S = ui.S
    local x, y, w = ui.place()
    local trouble = draft.trouble()
    local main = d.back and 'Вернуть в очередь' or 'Отправить жалобу'
    local bw = ui.measure(main) + 32 * S
    ui.disabled(trouble ~= nil, function()
        if ui.buttonAt('##forumsend', x, y, bw, main, 'main') then forum.send() end
    end)
    if d.back then
        if ui.buttonAt('##forumback', x + bw + 8 * S, y, nil, 'Отменить правку', 'ghost') then forum.giveBack() end
    elseif not draft.empty() and ui.buttonAt('##forumclear', x + bw + 8 * S, y, nil, 'Очистить', 'ghost') then
        draft.clear()
        page.editing = false
    end
    local color, text = browserState()
    if trouble then color, text = 'warn', trouble
    elseif link.guest then
        local waiting = forum.waiting()
        text = queue.paused and 'Очередь остановлена, жалоба подождёт в ней' or waiting == 0 and 'Браузер на связи, уйдёт сразу' or ('Браузер на связи, перед ней %d'):format(waiting)
    end
    local tw, th = ui.measure(text, 'small')
    ui.text(x + w - tw, y + (28 * S - th) / 2, text, 'text2', 'small')
    dot(x + w - tw - 14 * S, y, 28 * S, color)
end

------------------------------------------------------------------------- очередь

local function drawTimer()
    local S = ui.S
    local x, y, w = ui.place()
    local h, pad = 76 * S, 16 * S
    local waiting, all = forum.waiting(), #forum.items()
    local left = math.max(0, math.ceil(queue.nextAt - os.clock()))
    local head, first, second = nil, 'Очередь пуста', 'Напиши жалобу на странице «Новая», и она появится здесь'
    local button = waiting > 0 and (queue.running and 'Остановить' or 'Запустить')
    if not link.guest and waiting > 0 then
        first, second, button = 'Жду браузер', cfg.known and 'Как только откроешь его, очередь пойдёт сама' or 'Подключи его один раз: страница «Настройки»', nil
    elseif queue.running and waiting > 0 then
        head = left > 0 and ('%d:%02d'):format(math.floor(left / 60), left % 60) or nil
        first = left > 0 and 'до следующей жалобы' or 'Отправляю…'
        second = waiting == 1 and 'Она последняя' or ('Осталось %d, последняя уйдёт около %s'):format(waiting, os.date('%H:%M', os.time() + left + (waiting - 1) * cfg.delay))
    elseif waiting > 0 then
        first, second = 'Остановлена', queue.text ~= '' and queue.text or ('Ждут отправки: %d'):format(waiting)
    elseif all > 0 then
        first, second = 'Отправлять нечего', 'Форум не принял эти жалобы, поправь их'
    end
    local broken = link.guest and not queue.running and queue.kind == 'err' and waiting > 0
    local room = broken and w * 0.62 or nil -- причина бывает длинной, а справа две кнопки
    local _, sh = ui.measure(second, 'small', room)
    if sh > 20 * S then h = h + 14 * S end
    ui.box(x, y, w, h, 'surface')
    ui.frame(x, y, w, h, 'line')
    local at = x + pad
    if head then
        local tw, th = ui.measure(head, 'big')
        ui.text(at, y + (h - th) / 2 - 2 * S, head, 'text', 'big')
        at = at + math.max(tw, 58 * S) + 16 * S
        local part = U.clamp(1 - left / math.max(cfg.delay, 1), 0, 1)
        ui.list():AddRectFilled(Vec2(x, y + h - 2 * S), Vec2(x + w, y + h), ui.c('line'))
        ui.list():AddRectFilled(Vec2(x, y + h - 2 * S), Vec2(x + w * part, y + h), ui.c('accent'))
    end
    ui.text(at, y + 18 * S, first, 'text', 'semi')
    ui.text(at, y + 39 * S, second, broken and 'err' or 'text2', 'small', nil, room)
    if button then
        local bw = ui.measure(button) + 24 * S
        if ui.buttonAt('##forumrun', x + w - pad - bw, y + (h - 28 * S) / 2, bw, button, not queue.running and 'main' or nil) then forum.run(not queue.running) end
        if not queue.running and queue.kind == 'err' then -- войти или пройти проверку можно только в браузере
            local fw = ui.measure('Открыть форум') + 24 * S
            if ui.buttonAt('##forumsite', x + w - pad - bw - 8 * S - fw, y + (h - 28 * S) / 2, fw, 'Открыть форум') then G.win.open('https://forum.arizona-rp.com/') end
        end
    end
    ui.finish(x, y, w, h)
end

-- Строка списка: слева номер, название и пояснение, справа buttons { { действие, надпись | icon= } }.
-- key отличает строки друг от друга. Ответ: какое действие нажали.
local function when(at)
    if not at then return '' end
    return os.date(os.date('%d.%m.%Y', at) == os.date('%d.%m.%Y') and '%H:%M' or '%d.%m, %H:%M', at)
end

local function drawRow(key, number, title, note, color, buttons, time)
    local S = ui.S
    local x, y, w = ui.place()
    local _, th = ui.measure('А', 'semi')
    local _, sh = ui.measure('А', 'small')
    local at, taken, pressed = x, 0, nil
    for i = #buttons, 1, -1 do
        local item = buttons[i]
        taken = taken + (item.icon and 28 * S or ui.measure(item[2]) + 24 * S) + (i < #buttons and 8 * S or 0)
    end
    if time then taken = taken + ui.measure(time, 'small') + 14 * S end
    if number then at = x + 26 * S end
    local room = w - (at - x) - taken - 16 * S
    local _, nh = ui.measure(note, 'small', room)
    local h = math.max(th + nh + 20 * S, 48 * S)
    ui.line(x, y, x + w, y, 'line')
    if number then ui.text(x, y + (h - th - nh) / 2, number, 'text2', 'semi') end
    ui.text(at, y + (h - th - nh) / 2, fit(title, 'semi', room), 'text', 'semi')
    ui.text(at, y + (h - th - nh) / 2 + th, note, color or 'text2', 'small', nil, room)
    local bx = x + w - taken
    if time then
        ui.text(bx, y + (h - sh) / 2, time, 'text2', 'small')
        bx = bx + ui.measure(time, 'small') + 14 * S
    end
    for _, item in ipairs(buttons) do
        local bw = item.icon and 28 * S or ui.measure(item[2]) + 24 * S
        local by = y + (h - 28 * S) / 2
        local id, hit = '##' .. item[1] .. ':' .. key, nil
        if item.icon then hit = ui.iconAt(id, bx, by, item.icon, 'ghost') else hit = ui.buttonAt(id, bx, by, bw, item[2]) end
        if hit then pressed = item[1] end
        bx = bx + bw + 8 * S
    end
    ui.finish(x, y, w, h)
    return pressed
end

local function drawQueue()
    ui.gap(12)
    drawTimer()
    local waiting, bad = {}, {}
    for _, item in ipairs(forum.items()) do table.insert((item.state == 'failed' or item.state == 'check') and bad or waiting, item) end
    if #waiting > 0 then
        ui.section('На очереди')
        for i, item in ipairs(waiting) do
            local buttons = {}
            if item.state ~= 'sending' then
                if item.state == 'wait' and i > 1 and waiting[i - 1].state == 'wait' then buttons[1] = { 'up', icon = 'up' } end
                if item.state == 'browser' and not link.guest then buttons[1] = { 'hand', 'Вручную' } end
                buttons[#buttons + 1] = { 'edit', 'Изменить' }
                buttons[#buttons + 1] = { 'remove', icon = 'close' }
            end
            local note = item.state == 'sending' and 'Отправляю…' or item.state == 'browser' and (link.guest and 'Передаю браузеру…' or 'Ждёт браузер') or sectionName(item)
            local act = drawRow(item.id, tostring(i), item.title, note, item.state == 'sending' and 'accent' or nil, buttons)
            if act then forum.act(act, item) end
        end
    end
    local gone = forum.removed
    if gone and os.clock() - gone.at < 15 then
        ui.section('Удалена')
        if drawRow('gone', nil, gone.item.title, 'Ещё можно передумать', nil, { { 'back', 'Вернуть' } }) then forum.restore() end
    end
    if #bad > 0 then
        ui.section('Форум не принял')
        for _, item in ipairs(bad) do
            local act = drawRow(item.id, nil, item.title, item.error, 'err', item.state == 'check'
                and { { 'arrived', 'Дошла' }, { 'retry', 'Отправить снова' } }
                or { { 'edit', 'Исправить' }, { 'retry', 'Повторить' }, { 'remove', icon = 'close' } })
            if act then forum.act(act, item) end
        end
    end
    if #cfg.history > 0 then
        ui.section('Отправленные')
        for i, item in ipairs(cfg.history) do
            local act = drawRow('sent' .. i, nil, item.title, item.pending and 'Ждёт проверки модератором' or sectionName(item), item.pending and 'warn' or nil,
                item.url ~= '' and { { 'link', 'Ссылка' }, { 'open', 'Открыть' } } or {}, when(item.at))
            if act then forum.act(act, item) end
        end
    end
end

----------------------------------------------------------------------- настройки

local function step(number, text, note, button, id)
    local S = ui.S
    local x, y, w = ui.place()
    local h = 48 * S
    ui.line(x, y, x + w, y, 'line')
    local size = 22 * S
    ui.box(x, y + (h - size) / 2, size, size, 'surface')
    ui.frame(x, y + (h - size) / 2, size, size, 'line')
    local nw, nh = ui.measure(number, 'small')
    ui.text(x + (size - nw) / 2, y + (h - nh) / 2, number, 'accent', 'small')
    local _, th = ui.measure('А')
    local _, sh = ui.measure('А', 'small')
    local top = note and y + (h - th - sh) / 2 or y + (h - th) / 2
    ui.text(x + size + 12 * S, top, text)
    if note then ui.text(x + size + 12 * S, top + th, note, 'text2', 'small') end
    local pressed = false
    if button then
        local bw = ui.measure(button) + 24 * S
        pressed = ui.buttonAt(id, x + w - bw, y + (h - 28 * S) / 2, bw, button)
    end
    ui.finish(x, y, w, h)
    return pressed
end

local adding = ''
local function drawSetup()
    local S = ui.S
    ui.gap(4)
    ui.row('Рубильник', 'Выключишь, и жалоб в GomezTools не будет: ни кнопок, ни связи с браузером. Вернуть можно здесь же, выключателем сверху', 32 * S, 18 * S, function(x, y)
        if ui.switchAt('##forumoff', x, y, true) then G.events.toggle(G.byId.forum, false) end
    end)
    ui.gap(4)
    local color, text = browserState()
    local x, y, w = ui.place()
    local h = 56 * S
    ui.box(x, y, w, h, 'surface')
    ui.frame(x, y, w, h, 'line')
    ui.list():AddRectFilled(Vec2(x, y), Vec2(x + 2 * S, y + h), ui.c(color))
    ui.text(x + 16 * S, y + 11 * S, text, 'text', 'semi')
    local browser = forum.browser
    local about = 'Подойдёт Chrome или другой на его основе. Настраивается один раз, потом обновляется вместе с GomezTools'
    if link.guest then
        about = (browser.name or 'Браузер') .. (browser.user and browser.user ~= '' and ', на форуме ты ' .. browser.user or '')
        if browser.old then about = ('В браузере стоит прошлая версия расширения, %s. Перетащи папку browser ещё раз'):format(browser.version or '?') end
    end
    ui.text(x + 16 * S, y + 30 * S, link.trouble or about, (link.trouble or browser.old) and 'warn' or 'text2', 'small')
    if cfg.known then
        local more = page.steps and 'Скрыть' or 'Как подключить'
        local bw = ui.measure(more) + 24 * S
        if ui.buttonAt('##forumsteps', x + w - bw - 14 * S, y + (h - 28 * S) / 2, bw, more) then page.steps = not page.steps end
    end
    ui.finish(x, y, w, h)
    if not cfg.known or page.steps or browser.old then
        ui.section('Как подключить')
        if step('1', 'Открой в браузере страницу расширений', 'Адрес chrome://extensions вставь в строку браузера', 'Скопировать адрес', '##step1') then
            setClipboardText('chrome://extensions')
            G.toast.show('Адрес скопирован, вставь его в браузер', 'ok')
        end
        step('2', 'Включи «Режим разработчика» и не выключай', 'Переключатель справа сверху. Без него браузер отключит расширение')
        if step('3', 'Перетащи на эту страницу папку browser', 'В течение минуты здесь появится «Браузер на связи»', 'Показать папку', '##step3') then forum.showFolder() end
    end

    ui.section('Разделы форума')
    for i, item in ipairs(cfg.sections) do
        local count = #(item.prefixes or {})
        local note = (item.attach and 'Скриншот приложится сам' or 'Файлы прикладывать нельзя, нужна ссылка') .. (count > 0 and (', %d %s'):format(count, U.plural(count, 'префикс', 'префикса', 'префиксов')) or '')
        if drawRow('section' .. i, nil, sectionName(item), note, nil, { { 'remove', icon = 'close' } }) then
            table.remove(cfg.sections, i)
            if not forum.section() then cfg.section, cfg.prefix = cfg.sections[1] and cfg.sections[1].url or '', '0' end
            forum.settle()
            break
        end
    end
    ui.row('Добавить раздел', forum.asking and 'Узнаю раздел, это несколько секунд…' or 'Вставь ссылку на него. Или открой его в браузере и нажми «Добавить раздел в GomezTools»', 380 * S, 28 * S, function(x, y, w)
        local bw = ui.measure('Добавить') + 24 * S
        ui.disabled(forum.asking ~= nil, function()
            local typed = ui.inputAt('##forumadd', x, y, w - bw - 8 * S, adding, { hint = 'https://forum.arizona-rp.com/forums/', max = 200 })
            if typed then adding = typed end
            if ui.buttonAt('##forumaddgo', x + w - bw, y, bw, 'Добавить') then
                if U.trim(adding) == '' then adding = U.trim(U.utf(getClipboardText() or '')) end -- ссылка уже скопирована: хватит кнопки
                forum.addSection(adding)
                if forum.asking then adding = '' end
            end
        end)
    end, nil, forum.asking and 'accent' or nil)

    ui.section('Отправка')
    if ui.stepper('Пауза между жалобами', 'Если форум попросит ждать дольше, подстроюсь сам', cfg, 'delay', 15, 600, 5, '%d с') then forum.settle() end
    if ui.bool('Открывать форум самому', 'Если в браузере нет ни одной его вкладки. Откроется в фоне и потом закроется', cfg, 'open') then forum.settle() end
    ui.bool('Говорить в игре', 'Уведомление, когда жалоба ушла или форум её не принял', cfg, 'show')
end

----------------------------------------------------------------------- шаблоны

local function drawTemplates()
    local S = ui.S
    ui.gap(14)
    local items = {}
    for i, item in ipairs(cfg.templates) do items[i] = { i, item.name ~= '' and item.name or 'Без названия' } end
    items[#items + 1] = { 0, '+ Новый' }
    local picked = chips('##tpl', items, cfg.template)
    if picked == 0 then
        cfg.templates[#cfg.templates + 1] = { name = 'Новый', title = '{номер} x {ник}', reason = '', text = draft.TEXT }
        cfg.template = #cfg.templates
        G.store.save()
    elseif picked then
        cfg.template = picked
        G.store.save()
    end
    ui.gap(14)
    local item = draft.template()
    if not item then return ui.note('Шаблонов нет. Нажми «Новый» или верни стандартные.') end
    local _, _, w = ui.place()
    local left = math.floor(w * 0.6)
    local function field(caption, key, options)
        label(caption)
        control(options and options.lines and 190 or 28, function(x, y, room)
            local text = ui.inputAt('##tpl' .. key, x, y, room, item[key], options or { max = 200 })
            if text then item[key] = text G.store.save() end
        end)
    end
    ui.columns(20 * S, { { left, function()
        field('Название', 'name', { max = 30 })
        field('Заголовок темы', 'title')
        field('Что случилось, если сам не написал', 'reason', { max = 300 })
        field('Текст', 'text', { max = 4000, lines = 9 })
    end }, { w - left - 20 * S, function()
        label('Метки: нажми, и она встанет в текст')
        for _, tag in ipairs(draft.TAGS) do
            local x, y, room = ui.place()
            local tw, th = ui.measure('{' .. tag[1] .. '}', 'small')
            local pressed, hovered = ui.zone('##tag' .. tag[1], x, y, room, 26 * S)
            local hot = ui.hot('##tag' .. tag[1], hovered)
            if hot > 0 then ui.box(x, y, room, 26 * S, 'surface', hot) end
            ui.text(x + 6 * S, y + (26 * S - th) / 2, '{' .. tag[1] .. '}', 'accent', 'small')
            ui.text(x + math.max(74 * S, tw + 14 * S), y + (26 * S - th) / 2, tag[2], 'text2', 'small')
            if pressed then item.text = item.text .. '{' .. tag[1] .. '}' G.store.save() end
            ui.finish(x, y, room, 26 * S)
        end
    end } })
    local pressed = ui.buttons('tplactions', { { 'Удалить шаблон' }, { page.sure and 'Точно вернуть? Свои сотрутся' or 'Вернуть стандартные', 'ghost' } })
    if pressed == 1 then
        table.remove(cfg.templates, cfg.template)
        cfg.template = math.max(1, math.min(cfg.template, #cfg.templates))
        G.store.save()
    elseif pressed == 2 then
        if page.sure then draft.reset() end
        page.sure = not page.sure
    end
end

page.pages = {
    { id = 'new',       title = 'Новая', about = 'Напиши жалобу, отправит её твой браузер',     draw = drawNew, footer = drawSend },
    { id = 'queue',     title = 'Очередь', about = 'Что ждёт отправки и что уже ушло',   draw = drawQueue },
    { id = 'templates', title = 'Шаблоны', about = 'Заготовки, чтобы не писать одно и то же',   draw = drawTemplates },
    { id = 'setup',     title = 'Настройки', about = 'Раздел форума и связь с браузером', draw = drawSetup },
}

return page
