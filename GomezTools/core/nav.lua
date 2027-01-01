-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Панель слева: лого, поиск, разделы по группам, страницы открытого раздела. И шапка страницы справа.
local G, menu, state = ...
local U, ui, theme = G.util, G.ui, G.theme
local raw = require 'mimgui'
local im, Vec2 = ui.im, raw.ImVec2
local icons = G.load('core/icons')
local floor = math.floor

local nav = { query = '', WIDE = 218, HEAD = 62 }

-- Раздел, которого здесь нет (новый блок), встанет в последнюю группу.
local GROUPS = {
    { 'На экране', { 'hud', 'dialogs', 'online', 'nicks' } },
    { 'В игре', { 'money', 'tune', 'call', 'afk', 'obs' } },
    { 'Фракция', { 'gov', 'forum' } },
    { 'Ещё', {} },
}
local ITEM, SUB, CAPTION = 31, 24, 25

local groups
local function grouped(list)
    if groups then return groups end
    local place, by = {}, {}
    for g, group in ipairs(GROUPS) do for i, id in ipairs(group[2]) do place[id] = { g, i } end end
    groups = {}
    for g, group in ipairs(GROUPS) do groups[g] = { title = group[1], tabs = {} } end
    for _, tab in ipairs(list) do
        if tab.id == 'general' then groups.last = tab elseif tab.id == 'news' then groups.first = tab else
            local at = place[tab.id] or { #GROUPS, 100 }
            table.insert(groups[at[1]].tabs, tab)
            by[tab] = at[2]
        end
    end
    for _, group in ipairs(groups) do table.sort(group.tabs, function(a, b) return by[a] < by[b] end) end
    return groups
end

------------------------------------------------------------------- как дела у раздела

local states, asked = {}, {}
local DOT = { on = 'ok', bad = 'err', slow = 'warn', look = 'warn', off = 'text3' }
local function dotOf(tab)
    local block = tab.block
    if tab.id == 'news' then return end
    if not block then -- «Настройки тулса»: точка, только если есть о чём сказать
        if #G.problems > 0 then return 'err', 1, 'не всё загрузилось, см. «О проекте»' end
        if G.updater.found then return 'accent', 1, 'есть новая версия, см. «Обновление»' end
        return
    end
    if block.broken then return 'err', 1, 'остановлен из-за ошибки' end
    if not block.running then return 'text3', 0.55, 'выключен' end
    local now = os.clock()
    if not asked[block.id] or now - asked[block.id] > 1 or now < asked[block.id] then
        asked[block.id] = now
        local ok, item = pcall(block.status or function() end)
        item = ok and item or {}
        local state, text = item.state, item.text
        if block.light then state, text = block.light() end -- точка точнее, чем строка в блоке при входе
        states[block.id] = { DOT[state] or 'ok', text or 'работает' }
    end
    return states[block.id][1], state == 'off' and 0.55 or 1, states[block.id][2]
end

----------------------------------------------------------------------------- строки

local function pick(tab, page)
    if state.tab ~= tab.id then state.tab = tab.id G.store.save() end
    if page then menu.page[tab.id] = page.id end
    nav.query = ''
end

local function item(tab, x, y, w)
    local S = ui.S
    local h, on, name = ITEM * S, nav.query == '' and tab.id == state.tab, '##nav' .. tab.id
    local pressed, hovered = ui.zone(name, x, y, w, h)
    local hot, lit = ui.hot(name, hovered), ui.anim(name .. 'on', on and 1 or 0, 18)
    if hot > 0 then ui.box(x, y + 1 * S, w, h - 2 * S, 'raised', 0.55 * hot * (1 - lit), 5) end
    if lit > 0 then ui.box(x, y + 1 * S, w, h - 2 * S, theme.mix('raised', 'accent', 0.07), lit, 5) end
    local off = tab.block and not tab.block.running and not tab.block.broken
    local ink = theme.mix(off and 'text3' or theme.mix('text2', 'text', 0.45), 'text', math.max(hot, lit))
    icons.draw(tab.id, x + 9 * S, floor(y + (h - 18 * S) / 2), 18 * S, theme.mix(theme.mix(off and 'text3' or 'text2', 'text', 0.4 * hot), 'accent', lit))
    local _, th = ui.measure('А')
    ui.text(x + 37 * S, y + (h - th) / 2, tab.title, ink)
    local dot, alpha, text = dotOf(tab)
    -- метка «новое» вместо точки, если раздел жив. Не влезла рядом с длинным названием: точка в цвет меню
    local fresh = tab.id == 'news' and G.fresh.count() or 0
    local mark = fresh > 0 and tostring(fresh) or G.fresh.has(tab.id) and 'новое'
    if mark and dot ~= 'err' then
        local wide, from = ui.pill(mark), x + 37 * S + ui.measure(tab.title) + 5 * S
        if from + wide <= x + w - 3 * S then
            ui.pill(mark, math.max(from, x + w - 7 * S - wide), y + h / 2)
            dot = nil
        else
            dot, alpha, text = 'accent', 1, 'здесь появилось новое'
        end
    end
    if hovered and dot and raw.GetIO().MousePos.x > x + w - 24 * S then ui.hover(tab.title .. ': ' .. text) end
    if dot then ui.list():AddCircleFilled(Vec2(floor(x + w - 12 * S) + 0.5, floor(y + h / 2) + 0.5), 3.2 * S, ui.c(dot, alpha), 16) end
    if pressed then pick(tab) end
    return y + h
end

-- Страницы раздела выезжают под ним.
local function pages(tab, x, y, w)
    local S, list = ui.S, tab.pages
    if not list or #list < 2 or tab.block and not tab.block.running then return y end
    local grown = ui.anim('##grow' .. tab.id, nav.query == '' and tab.id == state.tab and 1 or 0, 16)
    if grown <= 0.01 then return y end
    local full = (#list * SUB + 7) * S
    local h = floor(full * grown + 0.5)
    im.PushClipRect(Vec2(x - 4 * S, y), Vec2(x + w + 4 * S, y + h), true)
    local before = theme.alpha
    theme.alpha = before * grown
    local left, top = x + 18 * S, y + 2 * S - (full - h)
    ui.line(left, top, left, top + #list * SUB * S, 'line')
    local current
    for i, page in ipairs(list) do if page.id == menu.page[tab.id] then current = i end end
    current = current or 1
    for i, page in ipairs(list) do
        local at, name = top + (i - 1) * SUB * S, '##sub' .. tab.id .. page.id
        local pressed, hovered = ui.zone(name, left + 2 * S, at, x + w - left - 2 * S, SUB * S)
        local hot, lit = ui.hot(name, hovered), ui.anim(name .. 'on', i == current and 1 or 0, 18)
        local _, th = ui.measure('А', 'small')
        ui.text(left + 19 * S, at + (SUB * S - th) / 2, page.title, theme.mix(theme.mix('text2', 'text', 0.6 * hot), 'text', lit), 'small')
        if G.fresh.has(tab.id, page.id) then ui.pill('новое', x + w - 7 * S - ui.pill('новое'), at + SUB * S / 2) end
        if pressed then pick(tab, page) end
    end
    local from, to = ui.travel('##subs' .. tab.id, (current - 1) * SUB + 4, current * SUB - 4)
    ui.list():AddRectFilled(Vec2(left - 1 * S, top + from * S), Vec2(left + 1.5 * S, top + to * S), ui.c('accent'), 1 * S, 15)
    theme.alpha = before
    im.PopClipRect()
    return y + h
end

----------------------------------------------------------------------------- панель

local LATIN, CYRILLIC = "`qwertyuiop[]asdfghjkl;'zxcvbnm,.", 'ёйцукенгшщзхъфывапролджэячсмитьбю'
local swap = {}
do
    local i = 0
    for letter in CYRILLIC:gmatch('[\208\209][\128-\191]') do i = i + 1 swap[LATIN:sub(i, i)] = letter end
end

function nav.side(x, y, h, list)
    local S = ui.S
    local w = nav.WIDE * S
    ui.list():AddRectFilled(Vec2(x + 1, y + 1), Vec2(x + w, y + h - 1), ui.c(theme.mix('bg', 'black', 0.16)), 4 * S, 5)
    ui.line(x + w, y, x + w, y + h, 'line')
    G.logo.word(x + 18 * S, y + 17 * S, 18.7 * S, os.clock() - (menu.since or 0))

    -- поиск
    local fx, fy, fw = x + 11 * S, y + 50 * S, w - 22 * S
    if nav.focus then raw.SetKeyboardFocusHere(0) nav.focus = nil end
    local typed = ui.inputAt('##find', fx, fy, fw, nav.query, { max = 60, hint = 'Найти настройку' })
    if typed then nav.query = typed end
    if nav.query == '' then
        icons.draw('find', fx + fw - 24 * S, fy + 6 * S, 16 * S, 'text3')
    else
        local cx, cy, r = fx + fw - 15 * S, fy + 14 * S, 3.6 * S
        local pressed, hovered = ui.zone('##findoff', cx - 11 * S, cy - 11 * S, 22 * S, 22 * S)
        local ink = theme.mix('text2', 'text', ui.hot('##findoff', hovered))
        ui.line(cx - r, cy - r, cx + r, cy + r, ink, 1, 1.4 * S)
        ui.line(cx - r, cy + r, cx + r, cy - r, ink, 1, 1.4 * S)
        if pressed then nav.query = '' end
    end

    local all = grouped(list)
    -- «Настройки тулса» стоят внизу, их страницы раскрываются вверх
    local last = all.last
    local grown = ui.anim('##growgeneral', nav.query == '' and state.tab == last.id and 1 or 0, 16)
    local low = (ITEM + 14) * S + floor((#last.pages * SUB + 7) * S * grown + 0.5)
    ui.protect(nil, 'плашка обновления', G.fresh.plate, fx, fy + 36 * S, fw)
    local top, bottom = y + 86 * S + G.fresh.tall, y + h - low

    raw.SetCursorScreenPos(Vec2(x, top))
    ui.width = w
    ui.scroll('##side', 0, function()
        local px, py, pw = ui.place()
        px, pw = px - 6 * S, pw + 12 * S
        if nav.last ~= state.tab then nav.last, nav.reveal = state.tab, os.clock() + 0.6 end
        local at, _, th = py, ui.measure('А', 'small')
        if all.first then at = item(all.first, px, at + 2 * S, pw) end
        for _, group in ipairs(all) do
            if #group.tabs > 0 then
                ui.text(px + 8 * S, at + CAPTION * S - th - 3 * S, group.title, 'text3', 'small')
                at = at + CAPTION * S
                for _, tab in ipairs(group.tabs) do
                    local from = at
                    at = item(tab, px, at, pw)
                    at = pages(tab, px, at, pw)
                    if tab.id == state.tab and nav.reveal then -- раздел открыли: его страницы должны быть видны целиком
                        local over, under = at - bottom, top - from
                        if over > 0 and at - from < bottom - top then raw.SetScrollY(raw.GetScrollY() + math.min(math.ceil(over), 14 * S))
                        elseif under > 0 then raw.SetScrollY(raw.GetScrollY() - math.min(math.ceil(under), 14 * S)) end
                        if os.clock() > nav.reveal then nav.reveal = nil end
                    end
                end
            end
        end
        ui.finish(px + 6 * S, py, pw - 12 * S, at - py)
    end, bottom - top)
    ui.width = nil

    ui.line(x + 11 * S, bottom, x + w - 11 * S, bottom, 'line')
    local px, pw = x + (ui.PAD - 6) * S, w - 2 * (ui.PAD - 6) * S
    local at = item(last, px, bottom + 7 * S, pw)
    pages(last, px, at, pw)
end

------------------------------------------------------------------------------ шапка

function nav.head(x, y, w, title, page, about, block)
    local S = ui.S
    if ui.mark and os.clock() - ui.mark.at > 3 then ui.mark = nil end -- такой строки на странице не оказалось
    local size = 20 / 24
    local right = x + w - 14 * S
    local close = 28 * S
    local cx, cy = right - close / 2, y + 28 * S
    local pressed, hovered = ui.zone('##close', cx - close / 2, cy - close / 2, close, close)
    local hot = ui.hot('##close', hovered)
    if hot > 0 then ui.box(cx - close / 2, cy - close / 2, close, close, 'surface', hot) end
    local r, ink = 4.8 * S, theme.mix('text2', 'text', hot)
    ui.line(cx - r, cy - r, cx + r, cy + r, ink, 1, 1.5 * S)
    ui.line(cx - r, cy + r, cx + r, cy - r, ink, 1, 1.5 * S)
    if pressed then menu.hide() end
    right = right - close - 12 * S
    if block then
        if ui.switchAt('##power' .. block.id, right - 32 * S, cy - 9 * S, block.running == true) then G.events.toggle(block, not block.running) end
        ui.tip(block.running and 'Выключить раздел целиком' or 'Включить раздел')
        right = right - 48 * S
    end
    local at, tw, th = x + ui.PAD * S, ui.measureAt(title, 'big', size)
    ui.list():PushClipRect(Vec2(x, y), Vec2(right, y + nav.HEAD * S), true)
    ui.textAt(at, y + 9 * S, title, 'text', 'big', size)
    if page then
        local mx, my = at + tw + 11 * S, y + 9 * S + th / 2 + 1 * S
        ui.line(mx - 2 * S, my - 4.500 * S, mx + 2 * S, my, 'text3', 1, 1.6 * S)
        ui.line(mx + 2 * S, my, mx - 2 * S, my + 4.500 * S, 'text3', 1, 1.6 * S)
        ui.textAt(at + tw + 22 * S, y + 9 * S, page, 'text2', 'big', size)
    end
    if about then ui.text(at, y + 9 * S + th + 1 * S, about, 'text2', 'small') end
    ui.list():PopClipRect()
    ui.line(x + ui.PAD * S, y + nav.HEAD * S, x + w - ui.PAD * S, y + nav.HEAD * S, 'line')
end

------------------------------------------------------------------------------ поиск

-- Чтобы искать по самим настройкам, страницу один раз прогоняем вхолостую: ui.row вместо рисования говорит, что за строка.
-- Потом на экран попадают настоящие строки страниц, поэтому переключать их можно прямо из списка.
local index, collected = nil, 0
local function build(list)
    index, collected = {}, 0
    for _, tab in ipairs(list) do
        for _, page in ipairs(tab.pages or { { draw = tab.draw } }) do
            index[#index + 1] = { tab = tab, page = page.id and page or nil, draw = page.draw, about = page.about or tab.about or tab.block and tab.block.about, rows = {},
                name = page.title and #tab.pages > 1 and page.title or nil }
        end
    end
end

local function norm(text) return (U.lower(tostring(text or '')):gsub('ё', 'е')) end

local function quiet(entry, sift)
    local depth = ui.depth()
    local x, y = ui.place()
    im.PushClipRect(Vec2(-9000, -9000), Vec2(-8999, -8999), false)
    raw.SetCursorScreenPos(Vec2(x, y - 30000)) -- выше окна: место на странице спрятанное не занимает
    ui.sift = sift
    local width = ui.width
    local ok, reason = pcall(entry.draw)
    ui.sift = nil
    ui.unwind(depth)
    ui.width = width
    raw.SetCursorScreenPos(Vec2(x, y))
    if not ok then
        entry.draw = nil
        U.log(('поиск: %s: %s'):format(entry.tab.title .. (entry.name and ', ' .. entry.name or ''), tostring(reason)))
    end
    return ok
end

local function collect()
    local start = os.clock()
    while os.clock() - start < 0.002 do -- по чуть-чуть за кадр, чтобы игра не дёрнулась
        collected = collected + 1
        local entry = index[collected]
        if not entry then return end
        if entry.draw and (not entry.tab.block or entry.tab.block.running) then
            local rows = entry.rows
            quiet(entry, { wants = function(label, hint, section)
                rows[#rows + 1] = { label = label, name = norm(label), text = norm(hint), section = norm(section) }
            end })
        end
    end
end

-- Слово запроса: как есть, без окончания («плашка» найдёт «плашками») и набранное не в той раскладке.
local function words(query)
    local list = {}
    for word in norm(query):gmatch('%S+') do
        local other = word:gsub('[%z\1-\127]', swap)
        local one = { word, other ~= word and other or nil }
        for i = 1, #one do
            local size = U.len(one[i])
            if size >= 5 then one[#one + 1] = one[i]:gsub('[\208\209][\128-\191]$', '') end
        end
        list[#list + 1] = one
    end
    return list
end
local function has(text, list)
    for _, one in ipairs(list) do
        local found = false
        for _, word in ipairs(one) do if text:find(word, 1, true) then found = true break end end
        if not found then return false end
    end
    return #list > 0
end

local found = { query = nil }
local function search()
    if found.query == nav.query and found.collected == collected then return found end
    local list = words(nav.query)
    found = { query = nav.query, collected = collected, words = list, count = 0 }
    for i, entry in ipairs(index) do
        local title = norm(entry.tab.title .. ' ' .. (entry.name or ''))
        local want, count, best = {}, 0, 9
        for _, row in ipairs(entry.rows) do
            local rank = has(row.name, list) and 1 or has(row.name .. ' ' .. row.section, list) and 2 or has(row.name .. ' ' .. row.text .. ' ' .. row.section .. ' ' .. title, list) and has(row.name .. ' ' .. row.text, { list[1] }) and 3
            if rank and not want[row.label] then
                want[row.label], count = true, count + 1
                best = math.min(best, rank)
            end
        end
        local named = has(title, list)
        if count > 0 or named or has(norm(entry.about), list) then
            found[#found + 1] = { entry = entry, want = want, count = count, rank = (named and 0 or best) * 100 + i }
            found.count = found.count + math.max(count, 1)
        end
    end
    table.sort(found, function(a, b) return a.rank < b.rank end)
    return found
end

local function openAt(result)
    local entry, first = result.entry, nil
    for _, row in ipairs(entry.rows) do if result.want[row.label] then first = row.label break end end
    pick(entry.tab, entry.page)
    ui.mark = first and { label = first, at = os.clock(), fresh = true } or nil
end

local function groupHead(result)
    local S, entry = ui.S, result.entry
    local x, y, w = ui.place()
    local alone = result.count == 0
    local h = (alone and 48 or 34) * S
    local name = '##hit' .. entry.tab.id .. (entry.page and entry.page.id or '')
    y = y + 8 * S
    local pressed, hovered = ui.zone(name, x, y, w, h)
    local hot = ui.hot(name, hovered)
    ui.box(x, y, w, h, theme.mix('surface', 'raised', hot))
    icons.draw(entry.tab.id, x + 10 * S, floor(y + (h - 17 * S) / 2), 17 * S, theme.mix('text2', 'accent', hot))
    local _, th = ui.measure('А', 'semi')
    local ty = alone and y + 6 * S or y + (h - th) / 2
    ui.text(x + 36 * S, ty, entry.tab.title, 'text', 'semi')
    if entry.name then
        local at = x + 36 * S + ui.measure(entry.tab.title, 'semi')
        ui.text(at + 7 * S, ty, '›', 'text3', 'semi')
        ui.text(at + 20 * S, ty, entry.name, 'text2', 'semi')
    end
    if alone and entry.about then ui.text(x + 36 * S, ty + th, entry.about, 'text2', 'small') end
    local label = 'Открыть'
    local lw, lh = ui.measure(label, 'small')
    ui.text(x + w - lw - 12 * S, y + (h - lh) / 2, label, theme.mix('text3', 'accent', hot), 'small')
    ui.finish(x, y, w, h)
    if pressed then openAt(result) end
end

local ENDS = { 'настройка', 'настройки', 'настроек' }
function nav.count()
    local n = index and search().count or 0
    if not index then return 'Ищу' end
    if collected < #index and n == 0 then return 'Ищу' end
    if n == 0 then return 'Ничего не нашлось' end
    local ten, one = n % 100, n % 10
    local form = (ten > 10 and ten < 20 or one == 0 or one > 4) and 3 or one == 1 and 1 or 2
    return (form == 1 and 'Нашлась ' or 'Нашлось ') .. n .. ' ' .. ENDS[form]
end

function nav.prepare(list)
    if nav.query == '' then index = nil return end
    if not index then build(list) end
end

function nav.results()
    if collected < #index then collect() end
    local results = search()
    if #results == 0 then
        ui.gap(10)
        ui.note(collected < #index and 'Смотрю все страницы...' or 'Попробуй короче или другим словом: «звук», «снег», «радар», «клавиша».')
        return
    end
    for _, result in ipairs(results) do
        groupHead(result)
        local x, y, w = ui.place()
        if result.tall and not raw.IsRectVisibleVec2(Vec2(x, y), Vec2(x + w, y + result.tall)) then
            ui.finish(x, y, w, result.tall) -- не на экране: место держим, страницу не гоняем
        elseif result.count > 0 and result.entry.draw then
            local at, before, shown = y, ui.width, {}
            local hidden
            quiet(result.entry, {
                words = results.words,
                wants = function(label) return result.want[label] and not shown[label] end,
                enter = function(label)
                    shown[label] = true
                    im.PopClipRect()
                    hidden = raw.GetCursorScreenPos()
                    before, ui.width = ui.width, w
                    raw.SetCursorScreenPos(Vec2(x, at))
                end,
                leave = function()
                    at = raw.GetCursorScreenPos().y
                    ui.width = before
                    im.PushClipRect(Vec2(-9000, -9000), Vec2(-8999, -8999), false)
                    raw.SetCursorScreenPos(hidden)
                end,
            })
            result.tall = at - y
            ui.finish(x, y, w, at - y)
        end
    end
end

return nav
