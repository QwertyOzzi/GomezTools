-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Черновик жалобы: что уже известно, что подставить в шаблон и чего ещё не хватает.
local G, forum = ...
local U, win, account = G.util, G.win, G.account
local cfg = forum.cfg

local draft = { TITLE = 150 } -- длиннее заголовок форум не примет

-- Номера серверов: с них на форуме начинают заголовок жалобы.
local SERVERS = { 'Phoenix', 'Tucson', 'Scottdale', 'Chandler', 'Brainburg', 'Saint-Rose', 'Mesa', 'Red-Rock', 'Yuma', 'Surprise', 'Prescott',
    'Glendale', 'Kingman', 'Winslow', 'Payson', 'Gilbert', 'Show-Low', 'Casa-Grande', 'Page', 'Sun-City', 'Queen-Creek', 'Sedona', 'Holiday',
    'Wednesday', 'Yava', 'Faraway', 'Bumble Bee', 'Christmas', 'Mirage', 'Love', 'Drake', 'Space', 'Home' }
local NUMBER = {}
for number, name in ipairs(SERVERS) do NUMBER[name:lower():gsub('%A', '')] = number end
function draft.number(server) return NUMBER[(server or ''):lower():gsub('%A', '')] end

------------------------------------------------------------------------ шаблоны

local TEXT = 'Мой ник: {я}\nНик нарушителя: {ник}\nДата и время: {дата}, {время} МСК\nСуть жалобы: {суть}\nДоказательства: {док}'
local FIRST = {
    { name = 'DM', title = '{номер} x {ник} DM', reason = 'Убил меня без причины', text = TEXT },
    { name = 'Оскорбление', title = '{номер} x {ник} оскорбление', reason = 'Оскорбил меня в чате', text = TEXT },
    { name = 'Обман', title = '{номер} x {ник} обман', reason = 'Обманул при сделке', text = TEXT },
    { name = 'Читы', title = '{номер} x {ник} читы', reason = 'Играет с читами', text = TEXT },
}
draft.TEXT = TEXT
function draft.reset() cfg.templates, cfg.template, cfg.seeded = U.copy(FIRST), 1, true G.store.save() end
if not cfg.seeded then draft.reset() end

function draft.template() return cfg.templates[cfg.template] or cfg.templates[1] end

------------------------------------------------------------------- что подставить

-- proof папка доказательства, at когда было, place где, near кто был рядом, me и server кто и где его снял,
-- nick на кого, reason что случилось, link ссылка.
-- title и text есть, только если их правил сам. back: жалоба, которую забрали из очереди на правку, как она была.
local d = cfg.draft

-- Вместо ника можно написать ID: пока игрок на сервере, ник возьмём по нему.
function draft.nick()
    local text = U.trim(d.nick or '')
    local id = tonumber(text:match('^%d+$'))
    if not id then return text end
    return account.online and id <= 1004 and sampIsPlayerConnected(id) and sampGetPlayerNickname(id) or ''
end

local function filled(value) value = U.trim(value or '') return value ~= '' and value or nil end

-- Скриншот из папки доказательства или nil. Меню спрашивает каждый кадр, поэтому ответ помним две секунды.
local shots = {}
function draft.shot(folder)
    folder = folder or d.proof
    if not folder then return end
    local known = shots[folder]
    if known and os.clock() - known.at < 2 then return known.path end
    known = { at = os.clock() }
    shots[folder] = known
    local list = win.scan(folder)
    local file = list and list()
    while file do
        if not file.folder and file.size > 0 and file.name:find('^Скриншот%.') then known.path = folder .. '\\' .. file.name end
        file = list()
    end
    return known.path
end

-- Приложится ли он к этой жалобе.
function draft.attached()
    local section = forum.section()
    return cfg.attach and not (section and section.attach == false) and draft.shot() or nil
end

local function proof(address, shot)
    if address and shot then return address .. ' и скриншот ниже' end
    return address or shot and 'скриншот ниже' or nil
end

function draft.values()
    local at = d.at or os.time()
    local template = draft.template()
    local nick = filled(draft.nick())
    local server = filled(d.server) or filled(account.server)
    local number = draft.number(server)
    return {
        ['я'] = d.me or account.nick, ['ник'] = nick, ['суть'] = filled(d.reason) or template and filled(template.reason),
        ['дата'] = os.date('!%d.%m.%Y', at + 3 * 3600), ['время'] = os.date('!%H:%M', at + 3 * 3600), ['место'] = filled(d.place),
        ['сервер'] = server, ['номер'] = number and tostring(number),
        ['док'] = proof(filled(d.link), draft.attached()),
    }
end

draft.TAGS = { { 'я', 'твой ник' }, { 'ник', 'ник нарушителя' }, { 'суть', 'что случилось' }, { 'дата', '24.12.2026' }, { 'время', 'по Москве' }, { 'место', 'где это было' },
    { 'сервер', 'Gilbert' }, { 'номер', '16' }, { 'док', 'ссылка или скриншот' } }

-- Чего не знаем, оставляем меткой: в меню она выделена, и отправить с ней не выйдет.
function draft.fill(text, values)
    return ((text or ''):gsub('{([^{}]+)}', function(tag) return values[U.lower(tag)] end))
end

function draft.compose()
    local values, template = draft.values(), draft.template() or {}
    return d.title or draft.fill(template.title, values), d.text or draft.fill(template.text, values)
end

-- Почему отправить ещё нельзя. nil: всё на месте.
local ASK = { ['ник'] = 'Впиши ник или ID нарушителя', ['суть'] = 'Напиши, что случилось', ['док'] = 'Вставь ссылку на доказательства или приложи скриншот',
    ['номер'] = 'Не знаю номер сервера, впиши его в заголовок', ['я'] = 'Зайди на сервер: нужен твой ник', ['место'] = 'Впиши, где это было' }
function draft.trouble()
    if #cfg.sections == 0 then return 'Сначала добавь раздел форума на странице «Настройки»' end
    if not forum.section() then return 'Выбери раздел форума' end
    local title, text = draft.compose()
    for _, tag in ipairs { 'ник', 'суть', 'док', 'номер', 'я', 'место' } do
        if (title .. text):find('{' .. tag .. '}', 1, true) then return ASK[tag] end
    end
    local other = (title .. text):match('{[^{}]+}')
    if other and not d.title and not d.text then return 'Не знаю, что такое ' .. other end -- в своём тексте скобки могут быть любые
    if U.trim(title) == '' then return 'Напиши заголовок' end
    if U.trim(text) == '' then return 'Напиши текст' end
    if U.len(title) > draft.TITLE then return ('Заголовок длиннее %d знаков, форум его не примет'):format(draft.TITLE) end
end

function draft.empty()
    for _, key in ipairs { 'nick', 'reason', 'link', 'title', 'text', 'proof' } do if filled(d[key]) then return false end end
    return true
end

local function put(fields)
    for key in pairs(d) do d[key] = nil end
    for key, value in pairs(fields or {}) do d[key] = value end
    G.store.save()
end

-- Очистить. Если ради правки отложили недописанную, она вернётся на место.
function draft.clear() put(table.remove(cfg.stash)) end

-- Открыть чужие поля: жалобу из очереди. Недописанную откладываем.
function draft.open(fields)
    if not draft.empty() then cfg.stash[#cfg.stash + 1] = U.copy(d) end
    put(fields)
end

-- Жалоба по доказательству: время, место и кто был рядом берём из его папки.
function draft.from(item)
    d.proof, d.at, d.place, d.near, d.me, d.server = item.path, item.at, item.place, U.copyList(item.names or {}), item.nick, item.server
    if d.nick and not d.nick:find('%S') then d.nick = nil end
    G.store.save()
end

return draft
