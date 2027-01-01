-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Единственная команда проекта, /gomez. Сама по себе открывает и закрывает меню, а слова после неё:
--   /gomez obs          вкладка                 /gomez hud радар    страница вкладки
--   /gomez obs rec      действие                /gomez rehud        действие без вкладки
-- Действия блок описывает рядом со вкладкой: words (слово -> функция), anyWord (всё остальное),
-- usage (подсказка, что бывает).
local G = ...
local U, menu = G.util, G.menu

local command = { NAME = 'gomez' }

-- Как ещё называют вкладку: по-русски и прежней командой блока.
local ALSO = {
    hud = { 'худ', 'hudmenu' }, online = { 'онлайн', 'onl' }, money = { 'заработок', 'деньги' }, nicks = { 'плашки', 'ники', 'plashka' }, afk = { 'афк', 'aafk' },
    obs = { 'обс', 'co' }, gov = { 'гос', 'госволна', 'govs' }, call = { 'зовут', 'оклик' }, forum = { 'жалобы', 'жалоба', 'жб' }, dialogs = { 'диалоги', 'диалог', 'окна' }, tune = { 'авто', 'машина', 'тт', 'tt' }, general = { 'общее', 'настройки', 'тулс' }, news = { 'новое', 'новости', 'нового' },
}

local function findTab(word)
    for _, tab in ipairs(menu.tabs()) do
        if tab.id == word then return tab end
        for _, name in ipairs(ALSO[tab.id] or {}) do if name == word then return tab end end
    end
end

local function findPage(tab, word)
    for _, page in ipairs(tab.pages or {}) do
        if page.id == word or U.lower(page.title) == word then return page end
    end
    for _, page in ipairs(tab.pages or {}) do -- хватит и начала: /gomez общее сторож
        if #word >= 4 and U.lower(page.title):sub(1, #word) == word then return page end
    end
end

-- Блок выключен или упал: вместо действия покажем его вкладку с кнопкой «Включить».
local function act(tab, fn, arg)
    if not tab.block.running then return menu.show(tab.id) end
    G.events.guard(tab.block.id, '/' .. command.NAME, fn, arg)
end

local function names()
    local list = {}
    for _, tab in ipairs(menu.tabs()) do list[#list + 1] = tab.id end
    return table.concat(list, ', ')
end

function command.run(text)
    text = U.trim(U.utf(text or ''))
    if text == '' then return menu.toggle() end
    local first, rest = text:match('^(%S+)%s*(.-)$')
    first = U.lower(first)

    local tab = findTab(first)
    if not tab then
        local id, page = first:match('^([^/]+)/(.+)$') -- вкладка/страница одним словом
        if id and rest == '' then tab, rest = findTab(id), page end
    end
    if not tab then
        for _, item in ipairs(menu.tabs()) do
            if item.words and item.words[first] then return act(item, item.words[first], rest) end
        end
        return G.chat.say(('не знаю слова «%s». Вкладки: %s. Просто /%s открывает меню.'):format(first, names(), command.NAME), nil, 'warn')
    end

    if rest == '' then return menu.toggle(tab.id) end
    local page = findPage(tab, U.lower(rest))
    if page then return menu.toggle(tab.id .. '/' .. page.id) end
    local word, more = rest:match('^(%S+)%s*(.-)$')
    local fn = tab.words and tab.words[U.lower(word)]
    if fn then return act(tab, fn, more) end
    if tab.anyWord then return act(tab, tab.anyWord, rest) end
    local other = findTab(U.lower(rest)) -- страница переехала в свою вкладку: /gomez hud заработок
    if other then return menu.toggle(other.id) end
    local can = { tab.usage }
    for _, item in ipairs(tab.pages and #tab.pages > 1 and tab.pages or {}) do can[#can + 1] = U.lower(item.title) end
    if #can == 0 then return menu.show(tab.id) end
    G.chat.say(('не знаю слова «%s». После /%s %s бывает: %s.'):format(word, command.NAME, tab.id, table.concat(can, ', ')), nil, 'warn')
end

function command.start()
    if sampUnregisterChatCommand and sampIsChatCommandDefined and sampIsChatCommandDefined(command.NAME) then
        sampUnregisterChatCommand(command.NAME) -- осталась от старой копии
    end
    if sampRegisterChatCommand(command.NAME, function(arg) G.events.guard(nil, 'команда', command.run, arg) end) == false then
        command.taken = true
        G.hello.later(('команду /%s уже занял другой скрипт, меню открывается на %s.'):format(command.NAME, G.hotkeys.text('menu')), nil, 'err')
    end
end

return command
