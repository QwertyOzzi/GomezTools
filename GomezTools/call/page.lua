-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- «Тебя зовут»: окно на экране и вкладка меню.
local G, call = ...
local U, ui, theme = G.util, G.ui, G.theme
local raw = require 'mimgui'
local Vec2 = raw.ImVec2
local cfg, telegram = call.cfg, call.telegram

local page = {}

-- Текст с переносом, твоё имя в нём выделено. Без draw только считает высоту.
local function words(x, y, room, item, font, draw)
    local S = ui.S
    local space = ui.measure('а а', font) - 2 * ui.measure('а', font)
    local _, line = ui.measure('А', font)
    local at, top = 0, 0
    for from, word in item.text:gmatch('()(%S+)') do
        local mine = item.from ~= nil and from <= item.to and from + #word - 1 >= item.from
        local face = not mine and font or font == 'small' and 'caption' or 'semi'
        local w = ui.measure(word, face)
        if at > 0 and at + w > room then at, top = 0, top + line + 1 * S end
        if draw then ui.text(x + at, y + top, word, mine and 'accent' or 'text', face) end
        at = at + w + space
    end
    return top + line
end

-------------------------------------------------------------------- окно поверх игры

G.overlay.add('call', 'оклик', function() return call.shown ~= nil and os.clock() < call.shown.till end, function()
    local S, shown, now = ui.S, call.shown, os.clock()
    local item = shown.item
    local x, y, up = G.toast.anchor()
    local w, pad = 400 * S, 14 * S
    local _, small = ui.measure('А', 'caption')
    local _, semi = ui.measure('А', 'semi')
    local th = words(0, 0, w - 2 * pad, item, 'normal')
    local h = math.floor(11 * S + small + 6 * S + semi + 2 * S + th + 14 * S)
    local alpha = U.clamp(math.min((now - shown.from) / 0.2, (shown.till - now) / 0.2), 0, 1)
    local left = math.floor(U.clamp(x - w / 2, 8, raw.GetIO().DisplaySize.x - w - 8))
    local top = math.floor((up and y - h or y) + (1 - alpha) * (up and 8 or -8) * S)
    G.toast.shift(h + 6 * S) -- уведомления встанут следом, а не поверх

    raw.SetNextWindowPos(Vec2(left, top))
    raw.SetNextWindowSize(Vec2(w, h))
    ui.im.PushStyleVarFloat(raw.StyleVar.WindowBorderSize, 0)
    ui.im.Begin('##call', nil, G.overlay.FLAGS + G.overlay.PASSIVE + raw.WindowFlags.NoBackground)
    theme.alpha = alpha
    ui.box(left, top, w, h, 'surface', 0.98)
    ui.frame(left, top, w, h, 'line')
    ui.list():AddRectFilled(Vec2(left, top), Vec2(left + 2 * S, top + h), ui.c('accent'))
    local ty = top + 11 * S
    ui.text(left + pad, ty, 'Тебя зовут', 'accent', 'caption')
    local at = left + pad + ui.measure('Тебя зовут', 'caption') + 8 * S
    ui.text(at, ty, item.where, 'text2', 'caption')
    if shown.more > 0 then ui.text(at + ui.measure(item.where, 'caption') + 8 * S, ty, ('и ещё %d'):format(shown.more), 'text2', 'caption') end
    local tw = ui.measure(item.time, 'small')
    ui.text(left + w - pad - tw, ty, item.time, 'text2', 'small')
    ty = ty + small + 6 * S
    ui.text(left + pad, ty, item.nick, 'text', 'semi')
    if item.rank and item.rank ~= '' then
        local rx = left + pad + ui.measure(item.nick, 'semi') + 8 * S
        ui.list():PushClipRect(Vec2(rx, ty), Vec2(left + w - pad, ty + semi + 2), true)
        ui.text(rx, ty, item.rank, 'text2')
        ui.list():PopClipRect()
    end
    words(left + pad, ty + semi + 2 * S, w - 2 * pad, item, 'normal', true)
    local part = U.clamp((shown.till - now) / (shown.till - shown.from), 0, 1)
    ui.list():AddRectFilled(Vec2(left + 2 * S, top + h - 2 * S), Vec2(left + 2 * S + (w - 2 * S) * part, top + h), ui.c('accent', 0.55))
    theme.alpha = 1
    ui.im.End()
    ui.im.PopStyleVar(1)
end)

--------------------------------------------------------------------- список последних

local function drawItem(item, index)
    local S = ui.S
    local x, y, w = ui.place()
    local _, th = ui.measure('А')
    local _, small = ui.measure('А', 'small')
    local guess = item.word and not item.exact -- имя узнал с ошибкой: можно сказать, что это не ты
    local room = w - (guess and 92 * S or 0)
    local h = th + words(0, 0, room, item, 'small') + 16 * S
    ui.line(x, y, x + w, y, 'line')
    local ty = y + 8 * S
    ui.text(x, ty, item.id and ('%s [%d]'):format(item.nick, item.id) or item.nick, 'text', 'semi')
    local at = x + ui.measure(item.id and ('%s [%d]'):format(item.nick, item.id) or item.nick, 'semi') + 8 * S
    local note = item.where .. (guess and (', похоже на «%s»'):format(item.as) or '') .. (item.quiet and ', без звука: вы уже говорили' or '')
        .. (item.slept and ', пока игра спала' or '')
    ui.text(at, ty + (th - small) / 2, note, 'text2', 'small')
    local tw = ui.measure(item.time, 'small')
    ui.text(x + w - tw, ty + (th - small) / 2, item.time, 'text2', 'small')
    if item.sent then
        local sw = ui.measure(item.sent, 'small')
        ui.text(x + w - tw - sw - 16 * S, ty + (th - small) / 2, item.sent, item.failed and 'warn' or 'ok', 'small')
    end
    words(x, ty + th, room, item, 'small', true)
    if guess then
        if item.excluded then
            ui.text(x + w - ui.measure('запомнил', 'small'), ty + th, 'запомнил', 'text2', 'small')
        else
            local bw = ui.measure('Не меня', 'small') + 12 * S
            local pressed, hovered = ui.zone('##notme' .. index, x + w - bw + 6 * S, ty + th - 1 * S, bw, small + 4 * S)
            ui.text(x + w - bw + 12 * S, ty + th, 'Не меня', hovered and 'text' or 'text2', 'small')
            if hovered then ui.hover(('Больше не отзываться на «%s»'):format(item.word)) end
            if pressed then call.exclude(item) end
        end
    end
    ui.finish(x, y, w, h)
end

-------------------------------------------------------------------------- вкладка

local LEVELS = { { 0, 'Точно' }, { 1, 'С опечатками' }, { 2, 'Всё похожее' } }
local LEVEL_HINT = { [0] = 'Только без ошибок, окончания не важны', 'Поймёт «Хорпер», «хопер», «Рщззук»: одна ошибка, другая раскладка', 'Ещё и две ошибки в слове. Чаще ошибается сам' }

local probe = ''
local function drawNames()
    local S, account = ui.S, G.account
    ui.section('На что отзываться')
    local set = call.names()
    local also = {}
    for _, text in ipairs(set:examples(8)) do if text:find('[\208\209]') and not cfg.words:find(text, 1, true) then also[#also + 1] = '«' .. text .. '»' end end
    ui.value('Твой ник и ID', #also > 0 and 'По-русски тоже: ' .. table.concat(also, ', ') or 'Всегда, на любом твоём аккаунте',
        account.nick and ('%s [%d]'):format(account.nick, account.id or 0) or 'узнаю, когда войдёшь', 'text2', account.nick and 'mono' or 'small')
    ui.field('Другие имена', 'Через запятую. Окончания не важны: «главврачу» тоже подойдёт', cfg, 'words', { max = 200, width = 380, hint = 'Прозвище, должность' })
    ui.choice('Как понимать', LEVEL_HINT[cfg.level], LEVELS, cfg, 'level')
    ui.field('Не отзываться на', 'Через запятую. Сюда же попадает «Не меня»', cfg, 'skip', { max = 300, width = 380 })

    local hint, color = 'Впиши слово или целую фразу', nil
    if U.trim(probe) ~= '' then
        local hit = call.try(probe)
        if hit then
            hint, color = hit.exact and ('Отзовусь, это «%s»'):format(hit.as) or ('Отзовусь, «%s» похоже на «%s»'):format(hit.word, hit.as), 'ok'
        else
            hint, color = 'Не отзовусь', 'warn'
        end
    end
    ui.row('Проверить', hint, 380 * S, 28 * S, function(x, y, w)
        local text = ui.inputAt('##probe', x, y, w, probe, { max = 120, hint = 'Хорпер, зайди в холл' })
        if text then probe = text end
    end, nil, color)
end

local function drawTelegram()
    local S = ui.S
    ui.section('Телеграм')
    local secret = telegram.secret
    ui.row('Токен бота', 'Его даёт @BotFather. Хранится зашифрованным у тебя', 380 * S, 28 * S, function(x, y, w)
        local text = ui.inputAt('##tgtoken', x, y, w - 100 * S, secret.token, { password = true, max = 90 })
        if text then telegram.setToken(text) end
        if ui.buttonAt('##tgcheck', x + w - 92 * S, y, 92 * S, 'Проверить') then telegram.check() end
    end)
    local state, text = telegram.state, telegram.text
    if state == 'none' then text = 'нет токена' end
    ui.value('Куда писать', 'Напиши своему боту любое слово, и скрипт найдёт этот чат сам', text,
        state == 'ok' and 'ok' or state == 'bad' and 'warn' or 'text2', 'small')
end

-- Слышит ли блок чат: без этого не понять, никто не звал или он оглох.
local function drawHearing()
    local last, account = G.lines.last, G.account
    local hint = G.lines.direct() and 'Беру прямо из чата Аризоны, даже если строку забрал другой скрипт'
        or 'Чат Аризоны не поддался: рацию могу не услышать'
    if not account.online then return ui.value('Слышу чат', hint, 'ты не в игре', 'text2', 'small') end
    if not last then return ui.value('Слышу чат', hint, 'пока все молчат', 'text2', 'small') end
    local ago = math.max(0, os.time() - last.at)
    ui.value('Слышу чат', hint, ('%s, %s, %s'):format(last.nick, last.where,
        ago < 5 and 'только что' or ago < 60 and ago .. ' с назад' or math.floor(ago / 60) .. ' мин назад'), 'ok', 'small')
end

function page.draw()
    drawNames()
    ui.section('Где слушать')
    ui.bool('Обычный чат', 'Когда говорят рядом', cfg, 'say')
    ui.bool('Рация', 'Твоя организация и департамент', cfg, 'radio')
    ui.bool('СМС и звонки', 'Они всегда тебе, имя искать не нужно', cfg, 'sms')
    ui.bool('Остальные чаты', 'VIP, семья и другие, где видно, кто пишет', cfg, 'other')

    ui.section('Что делать')
    ui.bool('Показать на экране', 'Уведомление возле острова OBS, в чат ничего лишнего не пишет', cfg, 'show')
    if ui.slide('Звук', 'Ноль: без звука', cfg, 'volume', 0, 100, 5, '%d%%', 200) then page.play = os.clock() + 0.35 end
    if page.play and os.clock() > page.play then page.play = nil call.sound(cfg.volume) end -- дать послушать, когда ползунок встал
    ui.bool('Не шуметь в разговоре', 'Если ты сам только что писал туда же, окно будет без звука. На @тег отзовусь всегда', cfg, 'calm')
    ui.bool('Мигать на панели задач', 'Если игра свёрнута', cfg, 'blink')
    ui.bool('Писать в Телеграм', 'Если игра свёрнута', cfg, 'telegram')
    if cfg.telegram and not call.awake() then
        ui.note('Анти-АФК сейчас выключен: свёрнутая игра спит, ни мигания, ни Телеграма не будет. Кто звал, покажу сразу, как вернёшься.', 'warn')
    end
    if cfg.telegram then ui.bool('И когда игра открыта', 'Если отошёл от компьютера, а игру не свернул', cfg, 'always') end
    ui.bool('Писать, если кикнуло', cfg.telegram and cfg.always and 'Или пропала связь с сервером' or 'Или пропала связь с сервером, пока игра свёрнута', cfg, 'lost')
    if cfg.telegram then drawTelegram() end

    ui.section('Последние')
    drawHearing()
    if #call.log == 0 then ui.note('Пока никто не звал.') end
    for i, item in ipairs(call.log) do drawItem(item, i) end
end

return page
