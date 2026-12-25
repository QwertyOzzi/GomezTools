-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Блок «Жалобы»: жалоба на форум прямо из игры.
--   /gomez жалоба 150 DM в больнице     новая жалоба: на кого (ID или ник) и что случилось
-- Пишешь и следишь за очередью здесь, отправляет твой браузер: там ты уже вошёл на форум, поэтому ни пароль,
-- ни куки скрипту не нужны. Связь с ним в forum\link.lua, само расширение в forum\browser.
--
-- Очередь живёт в браузере и идёт дальше, даже если игру закрыть. Пока он не забрал жалобу, она лежит в cfg.outbox.
-- Рубильник это обычный выключатель блока: порт закрыт, вкладки и кнопок нет, очередь в браузере стоит.
local G = ...
local U, win, account = G.util, G.win, G.account

local cfg = G.store.section('forum', {
    section = '', prefix = '0',   -- куда писать: адрес раздела и префикс темы
    template = 1, attach = true,  -- шаблон и прикладывать ли скриншот
    delay = 65, open = true,      -- пауза между темами и открывать ли форум самому
    show = true,                  -- говорить об отправке в игре
    known = false,                -- браузер уже хоть раз подключался
    sections = {}, templates = {}, seeded = false, draft = {}, stash = {}, outbox = {}, history = {},
})

-- queue: что рассказал браузер. browser: что за браузер и под каким ником ты на форуме.
local forum = { cfg = cfg, queue = { items = {}, running = false, paused = false, nextAt = 0, text = '', kind = '' }, browser = {} }
local queue, outbox = forum.queue, cfg.outbox

-- Выбранный раздел или nil.
function forum.section()
    for _, item in ipairs(cfg.sections) do if item.url == cfg.section then return item end end
end

local draft = G.load('forum/draft', forum)
local link = G.load('forum/link', forum)
local files = G.load('forum/browser', forum)
forum.draft, forum.link, forum.files = draft, link, files

------------------------------------------------------------------- сказать в игре

local late = {} -- случилось, пока игра была свёрнута
local function tell(text, kind, seconds)
    if not cfg.show then return end
    if isGameWindowForeground() then return G.toast.show(text, kind, seconds) end
    late[#late + 1] = { text, kind, 8 }
    if #late > 3 then table.remove(late, 1) end
end

------------------------------------------------------------------------- очередь

-- Всё, что ещё не ушло: сначала то, что ждёт браузер, потом его очередь.
function forum.items()
    local list = {}
    for _, item in ipairs(outbox) do
        list[#list + 1] = { id = item.id, state = item.error and 'failed' or 'browser', error = item.error, title = item.title, name = item.name, server = item.server, own = item }
    end
    for _, item in ipairs(queue.items) do list[#list + 1] = item end
    return list
end

function forum.waiting()
    local count = 0
    for _, item in ipairs(forum.items()) do if item.state ~= 'failed' and item.state ~= 'check' then count = count + 1 end end
    return count
end

local given = {} -- что уже отдали этому браузеру и ждём от него «принял»

local function give(item)
    local bytes
    if item.shot then
        bytes = win.readFile(item.shot)
        if not bytes then
            item.error = 'Скриншот пропал из папки доказательства'
            G.store.save()
            return
        end
    end
    given[item.id] = link.guest
    link.send { t = 'add', item = { id = item.id, url = item.url, name = item.name, server = item.server, prefix = item.prefix, title = item.title, text = item.text,
        shot = bytes ~= nil, place = item.place, draft = item.draft } }
    if bytes then link.sendFile({ t = 'shot', id = item.id }, bytes) end
end

local function deliver()
    if not link.guest then return end
    for _, item in ipairs(outbox) do
        if not item.error and given[item.id] ~= link.guest then give(item) end
    end
end

local function newId() return ('%x-%06x'):format(os.time(), math.random(0, 0xFFFFFF)) end

local function put(item)
    item.id = newId()
    outbox[#outbox + 1] = item
    G.store.save()
    deliver()
end

local doubt -- такую же жалобу отправляем только со второго нажатия
local function same(title)
    for _, item in ipairs(forum.items()) do if item.title == title then return 'уже в очереди' end end
    for _, item in ipairs(cfg.history) do
        if item.title == title and os.time() - (item.at or 0) < 86400 then return 'сегодня уже отправлена' end
    end
end

function forum.send()
    local why = draft.trouble()
    if why then return G.toast.show(why, 'warn') end
    local title, text = draft.compose()
    title, text = U.trim(title), U.trim(text)
    local again = same(title)
    if again and doubt ~= title then
        doubt = title
        return G.toast.show(('Такая жалоба %s. Нажми ещё раз, если так и надо'):format(again), 'warn', 5)
    end
    doubt = nil
    local section, fields = forum.section(), U.copy(cfg.draft)
    local back = fields.back
    fields.back = nil
    fields.section, fields.prefix, fields.template, fields.attach, fields.shot = cfg.section, cfg.prefix, cfg.template, cfg.attach, draft.attached()
    put { url = section.url, name = section.name, server = section.server, prefix = cfg.prefix, title = title, text = text, shot = fields.shot,
        place = back and back.place, draft = fields }
    draft.clear()
    forum.page.editing = false
    G.menu.show('forum/queue')
end

-- Жалобу забрали на правку: её поля в форму, а какой она была, запоминаем.
local function edit(item)
    local fields = U.copy(item.draft or {})
    if fields.section then cfg.section, cfg.prefix = fields.section, fields.prefix or '0' end
    if cfg.templates[fields.template] then cfg.template = fields.template end
    if fields.attach ~= nil then cfg.attach = fields.attach end
    local shot = fields.shot
    fields.section, fields.prefix, fields.template, fields.attach, fields.shot = nil, nil, nil, nil, nil
    fields.back = { url = item.url, name = item.name, server = item.server, prefix = item.prefix, title = item.title, text = item.text, shot = shot, place = item.place, draft = item.draft }
    draft.open(fields)
    forum.page.editing = false
    if not forum.section() then fields.title, fields.text = item.title, item.text end
    G.menu.show('forum/new')
end

-- «Отменить правку»: в очередь возвращается ровно то, что из неё взяли.
function forum.giveBack()
    local back = cfg.draft.back
    draft.clear()
    if back then put(back) end
    G.menu.show('forum/queue')
end

-- Удалённую ещё 15 секунд можно вернуть на то же место.
local function drop(item)
    forum.removed = { at = os.clock(), item = item }
end
function forum.restore()
    local item = forum.removed and forum.removed.item
    forum.removed = nil
    if not item then return end
    local shot = type(item.shot) == 'string' and item.shot or (item.draft or {}).shot
    put { url = item.url, name = item.name, server = item.server, prefix = item.prefix, title = item.title, text = item.text, shot = shot, place = item.place, draft = item.draft }
end

-- Забрать жалобу из очереди: из своей сразу, из браузера он отдаст её сообщением taken. then_ получит её целиком.
local taking = {}
local function take(item, then_)
    if item.own then
        for i, one in ipairs(outbox) do if one == item.own then table.remove(outbox, i) break end end
        item.own.error = nil
        G.store.save()
        return then_(item.own)
    end
    taking[item.id] = then_
    if not link.send { t = 'take', id = item.id } then G.toast.show('Сначала открой браузер: жалоба у него', 'warn') end
end

-- Кнопки в списке. item из forum.items().
local ACTS = {}
function ACTS.edit(item) take(item, edit) end
function ACTS.remove(item) take(item, drop) end
function ACTS.retry(item)
    if item.own then
        item.own.error, given[item.id] = nil, nil
        return deliver()
    end
    link.send { t = 'do', act = 'retry', id = item.id }
end
function ACTS.arrived(item) link.send { t = 'do', act = 'arrived', id = item.id } end
function ACTS.up(item) link.send { t = 'do', act = 'up', id = item.id } end
function ACTS.link(item)
    setClipboardText(U.cp(item.url))
    G.toast.show('Ссылка скопирована', 'ok')
end
function ACTS.open(item) win.open(item.url) end
-- Без расширения: откроет «Создать тему», а текст уже скопирован. Сам эту жалобу скрипт больше не шлёт, иначе вышло бы две.
function ACTS.hand(item)
    item.own.error = 'Отправляешь сам. Готово: удали её, передумал: нажми «Повторить»'
    G.store.save()
    setClipboardText(U.cp(item.own.title .. '\r\n\r\n' .. item.own.text:gsub('\n', '\r\n')))
    G.toast.show('Заголовок и текст скопированы, вставь их на форуме', 'ok', 6)
    win.open(item.own.url)
end
function forum.act(name, item) if ACTS[name] then ACTS[name](item) end end

function forum.run(on) link.send { t = 'do', act = on and 'run' or 'stop' } end

-- Папку расширения показываем в проводнике: её перетаскивают на страницу браузера.
function forum.showFolder()
    local ok, why = files.install()
    if not ok then return G.toast.show('Папка расширения не собралась: ' .. why, 'err', 8) end
    G.menu.hide()
    win.showInFolder(files.folder)
end

------------------------------------------------------------------------- разделы

local function urls()
    local list = {}
    for i, item in ipairs(cfg.sections) do list[i] = item.url end
    return list
end

-- Настройки поменялись в меню: браузеру их надо знать.
function forum.settle()
    G.store.save()
    link.send { t = 'cfg', delay = cfg.delay, open = cfg.open, sections = urls() }
end

function forum.addSection(text)
    text = U.trim(text)
    if text == '' then return G.toast.show('Вставь ссылку на раздел форума', 'warn') end
    if not link.send { t = 'section', url = text } then return G.toast.show('Сначала подключи браузер: он узнает, что это за раздел', 'warn', 5) end
    forum.asking = os.clock()
end

local function gotSection(message)
    if not message.added then forum.asking = nil end
    if not message.ok then return G.toast.show('Раздел не добавлен: ' .. tostring(message.error), 'warn', 6) end
    local item = { url = message.url, name = message.name or 'Раздел', server = message.server or '', number = message.number, attach = message.attach == true, prefixes = message.prefixes or {} }
    local at = #cfg.sections + 1
    for i, one in ipairs(cfg.sections) do if one.url == item.url then at = i end end
    local fresh = at > #cfg.sections
    cfg.sections[at] = item
    if not forum.section() or not message.added then cfg.section, cfg.prefix = item.url, '0' end
    forum.settle()
    G.toast.show(('Раздел «%s» %s'):format(item.server ~= '' and item.name .. ', ' .. item.server or item.name, fresh and 'добавлен' or 'обновлён'), 'ok')
end

------------------------------------------------------------------- что говорит браузер

function forum.hello()
    return { t = 'hello', version = G.version, ext = files.version, nick = account.nick or '', server = account.server or '', delay = cfg.delay, open = cfg.open, sections = urls() }
end

function forum.onLink(on)
    given, forum.asking = {}, nil
    if on then return end
    queue.running, forum.browser = false, {}
end

local HEAR = {}
function HEAR.hello(message)
    forum.browser = { name = message.browser, version = message.ext, old = message.ext ~= files.version }
    if not cfg.known then
        cfg.known = true
        G.store.save()
        tell(#cfg.sections == 0 and 'Браузер подключён. Осталось добавить раздел форума' or 'Браузер подключён, можно отправлять жалобы', 'ok', 6)
    end
    deliver()
end
function HEAR.got(message)
    for i, item in ipairs(outbox) do
        if item.id == message.id then
            table.remove(outbox, i)
            G.store.save()
            break
        end
    end
end
function HEAR.state(message)
    queue.running, queue.paused, queue.kind, queue.text = message.running == true, message.paused == true, message.kind or '', message.text or ''
    queue.nextAt = os.clock() + (tonumber(message.left) or 0) / 1000
    queue.items = message.items or {}
    forum.browser.user = message.user
    local first = message.history and message.history[1]
    local mine = cfg.history[1]
    if first and (not mine or mine.id ~= first.id or mine.url ~= first.url) then
        for i in pairs(cfg.history) do cfg.history[i] = nil end
        for i, item in ipairs(message.history) do cfg.history[i] = item end
        G.store.save()
    end
end
function HEAR.event(message)
    local title = '«' .. U.cut(message.title or '', 60) .. '»'
    if message.kind == 'sent' then
        tell(message.pending and ('Жалоба %s отправлена, ждёт проверки модератором'):format(title) or ('Жалоба %s на форуме'):format(title), 'ok', 5)
    elseif message.kind == 'failed' then
        tell(('Форум не принял жалобу %s: %s'):format(title, message.text or ''), 'warn', 8)
    elseif message.kind == 'stopped' then
        tell('Жалобы остановились. ' .. (message.text or ''), 'err', 10)
    elseif message.kind == 'delay' then -- форум просит ждать дольше, чем стоит в настройках
        cfg.delay = tonumber(message.delay) or cfg.delay
        G.store.save()
    elseif message.kind == 'done' then
        tell(message.text or '', #queue.items > 0 and 'warn' or 'ok', 5)
    end
end
function HEAR.taken(message)
    local then_ = taking[message.id]
    taking[message.id] = nil
    if message.item then return (then_ or drop)(message.item) end
    G.toast.show('Поздно: эта жалоба уже отправляется', 'warn')
end
HEAR.section = gotSection

function forum.receive(message)
    if HEAR[message.t] then HEAR[message.t](message) end
end

------------------------------------------------------------------------- команда

G.hotkeys.add { id = 'forum_new', title = 'Жалобы: новая жалоба', block = 'forum', default = {}, fn = function() G.menu.toggle('forum/new') end }

local function start()
    if cfg.known then -- проект мог обновиться: папка расширения тоже должна
        local ok, why = files.install()
        if not ok then U.log('[Жалобы] расширение не обновилось: ' .. why) end
    end
    link.start()
end

local page = G.load('forum/page', forum)
forum.page = page

return {
    title    = 'Жалобы',
    about    = 'Жалоба на форум прямо из игры: пишешь здесь, отправляет твой браузер',
    pages    = page.pages,
    hideOff  = true, -- выключили рубильником: вкладки в шапке нет
    usage    = 'ID или ник, потом что случилось',
    anyWord  = function(text)
        local who, what = text:match('^(%S+)%s*(.-)$')
        if not draft.empty() then draft.open {} end
        cfg.draft.nick, cfg.draft.reason = who, what ~= '' and what or nil
        G.store.save()
        G.menu.show('forum/new')
    end,
    start    = start,
    tick     = function(now)
        link.tick(now)
        if forum.asking and now - forum.asking > 95 then forum.asking = nil end
        if late[1] and isGameWindowForeground() then
            for _, item in ipairs(late) do G.toast.show(unpack(item)) end
            late = {}
        end
    end,
    interval = 0,
    stop     = function()
        if not G.events.closed then link.send { t = 'bye' } end -- рубильник, а не выход из игры
        link.stop()
        queue.running, queue.items, forum.browser = false, {}, {}
    end,
    forum    = forum,
}
