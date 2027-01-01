-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Письма автору: один раз «тулс запустили у нового человека» и дальше только о поломках. Сначала говорим об этом
-- в чате и ждём минуту, выключатель в «О проекте». Ника, чата, денег и токенов в письме нет: текст проходит через
-- report.clean, последнее письмо лежит в data\letter.txt. Уходит на страницу автора в Google (её код: docs\letters.gs),
-- адреса почты в проекте нет. Кто разрешил, у того раз в неделю уходит ещё анкета с ником: core\survey.lua.
local G = ...
local U, win, account = G.util, G.win, G.account
local fs = U.fs

local DOOR = 'https://script.google.com/macros/s/AKfycbyI8cOI27codWBvsmmX_cCJ5ch7oEPTQZNYlDXsl4FPQrVume3Q-e-9oQ980ZH1-1A9GA/exec' -- адрес страницы, https://script.google.com/macros/s/.../exec. Пусто: никому ничего не шлём

-- id: случайный номер установки, чтобы отличить одного человека с десятью ошибками от десяти. known: о чём уже писали
local cfg = G.store.section('letters', { on = true, told = false, started = false, id = '', version = '', day = '', count = 0, fell = '', known = {}, fresh = false })
local letters = { cfg = cfg, ready = DOOR ~= '', at = nil }

local GRACE = 60       -- сек после предупреждения: успеть выключить
local GATHER = 20      -- сек ждём, не посыплются ли ошибки следом: лучше одно письмо, чем пять
local A_DAY = 5        -- писем в день, не больше
local BEAT = 60        -- сек между отметками «ещё работаю»
local AGAIN = 600      -- сек до новой попытки, если письмо не ушло
local TRIES = 3        -- попыток подряд, дальше ждём следующего запуска
local LONGEST = 7000   -- знаков в письме

local ALIVE = G.store.folder .. '\\alive.txt'   -- есть, пока игра идёт. Остался с прошлого раза: она оборвалась
local BROKEN = G.store.folder .. '\\broken.txt' -- пишет GomezTools.lua, если тулс не загрузился совсем
local COPY = G.store.folder .. '\\letter.txt'

if #cfg.id ~= 16 then
    cfg.id = G.seal.hash(('%s %s %s %s'):format(os.time(), os.clock(), win.processId(), tostring({}))):sub(1, 16)
    cfg.fresh = G.store.firstRun
    G.store.save()
end
if cfg.version ~= G.version then cfg.version, cfg.known = G.version, {} G.store.save() end

local function author() return G.byId.test ~= nil end -- у автора есть раздел «Проверка», сам себе он не пишет

---------------------------------------------------------------------- отправка

local sending, notBefore, tries = false, os.clock() + 30, 0 -- первые полминуты тулс ещё запускается

-- done(ok): дошло или нет. Ушло, а ответа не дождались: считаем, что дошло, второй такой же не нужен.
-- head: то, что чистить нельзя, ник в анкете.
local function send(kind, sign, text, done, head)
    sending, tries = true, tries + 1
    text = U.cut((head or '') .. G.report.clean(text), LONGEST)
    fs.write(COPY, '\239\187\191' .. text)
    local body = U.json.encode({ kind = kind, version = G.version, id = cfg.id, sign = sign, text = text })
    G.web.post(nil, DOOR, 'application/json; charset=utf-8', body, function(answer, gone)
        sending = false
        local ok = answer and answer:find('^ok') ~= nil or not answer and gone
        if ok then letters.at, tries = os.time(), 0 else notBefore = os.clock() + AGAIN end
        done(ok, answer)
    end, 30)
end

local function room()
    local day = os.date('%Y-%m-%d')
    if cfg.day ~= day then cfg.day, cfg.count = day, 0 end
    return cfg.count < A_DAY
end

--------------------------------------------------------------------- что случилось

-- Одна и та же ошибка у одного человека приходит один раз на версию. Числа не в счёт: они каждый раз другие,
-- кроме номера строки после двоеточия.
local function signOf(place, text)
    local line = G.report.clean(tostring(text)):match('^[^\r\n]*'):gsub('0x%x+', '#'):gsub('([^:%w])%d%d%d+', '%1#')
    return G.seal.hash(tostring(place) .. '|' .. line):sub(1, 12)
end

local fresh -- когда услышали первую новую ошибку

-- Зовёт core\events.lua из самой обработки ошибки, поэтому здесь только отметка.
function letters.heard() fresh = fresh or os.clock() end

local function news()
    local list, seen = {}, {}
    local function add(place, text)
        local sign = signOf(place, text)
        if not cfg.known[sign] and not seen[sign] then seen[sign], list[#list + 1] = true, sign end
    end
    for _, item in ipairs(G.problems) do add('загрузка ' .. item.id, item.text) end
    for _, item in ipairs(G.events.errors) do add((item.id or 'core') .. ' ' .. item.place, item.text) end
    return list
end

local fell, broken = fs.read(ALIVE), fs.read(BROKEN) -- что осталось от прошлого раза
if fell then os.remove(ALIVE) end

local function fellText()
    local from, last = tonumber(fell:match('from=(%d+)')), tonumber(fell:match('last=(%d+)'))
    if not from or not last then return end
    return ('Игра закрылась без предупреждения: вылет, диспетчер задач или выключили компьютер. Причиной мог быть и не тулс.\r\n'
        .. 'Версия %s, проработала %d мин, последняя отметка в %s.\r\n%s'):format(fell:match('version=([%d%.]+)') or '?', (last - from) / 60,
        os.date('%d.%m %H:%M', last), fell:match('\n\n(.+)$') or 'Ошибок тулса перед этим не было.')
end

local function next_()
    if not cfg.started then
        return send('start', '', ('%s\r\n%s'):format(cfg.fresh and 'Тулс запустили у нового человека.'
            or 'Тулс обновил человек, который уже им пользовался.', G.report.game()), function(ok)
            if ok then cfg.started = true G.store.save() end
        end)
    end
    if not room() then return end
    local function count() cfg.count = cfg.count + 1 G.store.save() end
    if broken then
        return send('broken', signOf('broken', broken), 'В прошлый раз тулс не загрузился совсем.\r\n' .. broken .. '\r\n\r\n' .. G.report.game(), function(ok)
            if ok then broken = nil os.remove(BROKEN) count() end
        end)
    end
    if fell then
        local text = cfg.fell ~= cfg.day and fellText()
        if not text then fell = nil return end
        return send('fell', '', text .. '\r\n\r\n' .. G.report.build(), function(ok)
            if ok then fell, cfg.fell = nil, cfg.day count() end
        end)
    end
    if not fresh or os.clock() - fresh < GATHER then return end
    local list = news()
    if #list == 0 then fresh = nil return end
    send('error', list[1], G.report.build(), function(ok)
        if not ok then return end
        fresh = nil
        for _, sign in ipairs(list) do cfg.known[sign] = true end
        count()
    end)
end

-- Анкета: одна попытка за запуск. Не дошла, уйдёт в следующий раз, а письма о поломках из-за неё не ждут.
local formed = false
local function form()
    formed = true
    send('survey', '', G.survey.text(), function(ok)
        tries = 0
        if ok then G.survey.sent() end
    end, G.survey.head())
end

-- Для раздела «Проверка» у автора
function letters.probeForm(done)
    if not letters.ready then return done(false, 'адрес страницы ещё не вписан') end
    send('survey', '', G.survey.text(), done, G.survey.head())
end
function letters.probe(done)
    if not letters.ready then return done(false, 'адрес страницы ещё не вписан') end
    send('test', '', 'Пробное письмо: если ты его читаешь, всё работает.\r\n\r\n' .. G.report.build(), done)
end

function letters.open() win.open(win.ansiToUtf8(COPY)) end
function letters.written() return win.kind(win.ansiToUtf8(COPY)) ~= nil end

----------------------------------------------------------------------- отметки

local from, beat = os.time(), 0
local function mark()
    beat = os.clock()
    local list = {}
    for i = 1, math.min(#G.events.errors, 3) do
        local item = G.events.errors[i]
        list[i] = ('%s [%s] %s: %s'):format(os.date('%H:%M:%S', item.at), item.id or 'core', item.place, U.cut(item.text, 900))
    end
    fs.write(ALIVE, ('version=%s\nfrom=%d\nlast=%d\n%s'):format(G.version, from, os.time(),
        #list > 0 and '\nОшибки тулса перед этим:\n' .. G.report.clean(table.concat(list, '\n')) or ''))
end

function letters.stop() os.remove(ALIVE) end
G.events.atLeave(letters.stop)

------------------------------------------------------------------------- цикл

local grace, look, checked = nil, 0, false

G.events.tick(function(now)
    if not letters.ready or now < look then return end
    look = now + 1
    if now - beat > BEAT and not G.events.left() then mark() end
    if not checked then -- блоки загружаются после нас
        checked = true
        if #G.problems > 0 then letters.heard() end
    end
    if author() then return end
    if not formed and not sending and now >= notBefore and G.survey.due() then return form() end
    if not cfg.on then return end
    if not cfg.told then
        if not account.spawned or G.hello.pending then return end
        cfg.told, grace = true, now + GRACE
        G.store.save()
        G.chat.say('Автор один раз узнает, что тулс у тебя запустился, и будет получать отчёты о поломках. Ника, чата и паролей там нет. '
            .. 'Не хочешь: /gomez, «Настройки тулса», «О проекте».')
    end
    if grace and now < grace or sending or tries >= TRIES or now < notBefore then return end
    next_()
end)

return letters
