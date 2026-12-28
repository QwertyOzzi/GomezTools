-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Общая база машин: как называется модель, сколько едет в стоке и с тюнингом, сколько у неё HP. Лежит на GitHub, ветка
-- cars, файл base.txt; копия на случай без интернета рядом, hud\cars.txt. Внутри только числа и названия: каждую строку
-- проверяет read(), негодная выбрасывается, и как код этот файл никто не запускает.
-- Сам тулс ничего не отправляет: share() открывает GitHub в браузере с готовым текстом, отправляет его человек.
local G, hud = ...
local U = G.util

-- told: чем уже поделился { номер модели -> { what, at } }. asked: когда последний раз спрашивали GitHub, at: когда он ответил.
local cfg = G.store.section('carbase', { github = true, asked = 0, at = 0, told = {} })
local base = { cfg = cfg, list = {}, count = 0, at = 0 }

local REPO = 'QwertyOzzi/GomezTools'
local URL = 'https://raw.githubusercontent.com/' .. REPO .. '/cars/base.txt'
local ISSUE = 'https://github.com/' .. REPO .. '/issues/new'
local FILE = G.store.folder .. '\\cars.txt' -- что скачали в последний раз
local LIMIT, MOST = 400000, 5000 -- байт и строк, больше в базе не бывает
local DAY, HOUR = 86400, 3600
local LINK = 1900                -- длиннее Windows адрес не откроет

--------------------------------------------------------------------- чтение базы

-- Пустое поле значит «не знаем». Второй ответ: годится ли поле.
local function number(text, low, high)
    if text == '' then return nil, true end
    local value = #text <= 5 and text:find('^%d+$') and tonumber(text)
    if value and value >= low and value <= high then return value, true end
    return nil, false
end

-- В названии только буквы, цифры, пробел и . , - + ( ). Разметке страницы, цветам чата и ссылкам взяться неоткуда.
function base.plain(name)
    local rest = name:gsub('[\208\209][\128-\191]', ''):gsub('[A-Za-z0-9 %.,%-%+%(%)]', '')
    return rest == '' and U.len(name) <= 40 and name == U.trim(name)
end

-- Строка «ID;название;сток;с тюнингом;HP» -> номер и { name, stock, best, hp } или nil.
function base.row(line)
    local id, name, stock, best, hp = line:match('^(%d+);([^;]*);(%d*);(%d*);(%d*)$')
    if not id or not base.plain(name) then return end
    local model, a = number(id, 400, 30000)
    local slow, b = number(stock, 20, 1500)
    local fast, c = number(best, 20, 1500)
    local health, d = number(hp, 100, 60000)
    if not (model and a and b and c and d) or slow and fast and slow > fast then return end
    return model, { name = name ~= '' and name or nil, stock = slow, best = fast, hp = health }
end

-- Весь файл -> { номер -> запись } и сколько их. Нет последней строки «# конец»: он недокачан, такой не берём.
function base.read(text)
    if type(text) ~= 'string' or #text > LIMIT or not text:find('\n# конец%s*$') then return end
    local list, count = {}, 0
    for _, line in ipairs(U.lines(text)) do
        local model, one = base.row(line)
        if model and not list[model] and count < MOST then
            list[model] = one
            count = count + 1
        end
    end
    if count == 0 then return end
    return list, count
end

local function take(text, at)
    local list, count = base.read(text)
    if not list then return false end
    base.list, base.count, base.at = list, count, at
    base.version = (base.version or 0) + 1
    return true
end
if not (cfg.github and take(U.fs.read(FILE), cfg.at)) then take(U.fs.read(G.root .. '\\hud\\cars.txt'), 0) end

-- Что в базе про эту модель: { name, stock, best, hp }, пустая таблица, если ничего.
local NOTHING = {}
function base.about(model) return base.list[model] or NOTHING end

-- Предел для начала, пока своего не намерили: лучшее, что видели с тюнингом. Сток пределом не бывает.
function base.top(model) return base.about(model).best end

-- Сток модели: из хендлинга игры, он всегда свежий, а если модели там нет, то измеренный из базы.
function base.stock(model) return hud.handling.about(model).stock or base.about(model).stock end

------------------------------------------------------------------------- скачать

function base.ask()
    if not cfg.github or base.asking and os.clock() - base.asking < 30 then return end
    base.asking = os.clock()
    G.web.get('hud', URL, function(path) -- большой ответ приходит файлом, удалить его надо самим
        local body = path and U.fs.read(path)
        if path then os.remove(path) end
        base.asking = nil
        cfg.asked = os.time()
        base.trouble = nil
        if not body then
            base.trouble = 'GitHub не ответил, работает прежняя'
        elseif take(body, cfg.asked) then
            cfg.at = cfg.asked
            U.fs.write(FILE, body)
        else
            base.trouble = 'Файл с GitHub не прошёл проверку, работает прежняя'
            U.log('база машин: файл с GitHub не подошёл, байт: ' .. #body)
        end
        G.store.save()
    end, 20, true, LIMIT)
end

-- Пора ли снова. Прошлый раз не вышло: пробуем раньше.
local function due(good, bad) return math.abs(os.time() - cfg.asked) > (cfg.at == cfg.asked and good or bad) end
local nextLook = 0
function base.tick(now) -- раз в день, уже на сервере
    if now < nextLook or not cfg.github or not G.account.spawned or G.hello.pending then return end
    nextLook = now + 60
    if due(DAY, HOUR) then base.ask() end
end
function base.opened() if due(HOUR, 600) then base.ask() end end -- открыли страницу «Машины»: можно и пораньше

-- Переключатель «Брать базу с GitHub». Выключили: остаётся та, что пришла вместе с тулсом.
function base.switched()
    base.trouble = nil
    if cfg.github then
        if not take(U.fs.read(FILE), cfg.at) or due(600, 60) then base.ask() end
    else
        take(U.fs.read(G.root .. '\\hud\\cars.txt'), 0)
    end
end

----------------------------------------------------------------------- поделиться

-- list: записи книжки (cars.lua). Ответ: чего в базе нет или где она отстала, по строке на модель:
-- { model, name, stock, best, hp, what }. what: подпись, по ней помним, что этим уже делились.
function base.fresh(list)
    local models = {}
    for _, one in ipairs(list) do
        if one.sure and one.top then
            local m = models[one.model] or { model = one.model, low = one.top, high = one.top, hp = 0, own = one.name or one.title }
            models[one.model] = m
            m.low, m.high, m.hp = math.min(m.low, one.top), math.max(m.high, one.top), math.max(m.hp, one.hp or 0)
        end
    end
    local rows = {}
    for model, m in pairs(models) do
        local common = base.about(model)
        local known = common.best or common.stock
        local factory = hud.handling.about(model).stock
        local fast, slow
        if factory then -- хендлинг подсказывает, где сток, а где уже тюнинг
            slow = m.low <= factory * 1.04 and (not common.stock or math.abs(m.low - common.stock) > common.stock * 0.04) and m.low or nil
            fast = m.high > factory * 1.04 and m.high > (common.best or 0) * 1.02 and m.high or nil
        else
            fast = (not known or m.high > known * 1.02) and m.high or nil
            slow = known and m.low < (common.stock or known) * 0.92 and m.low or nil -- такая же, но медленнее: похоже на сток
        end
        local hp = m.hp >= 100 and m.hp <= 60000 and m.hp or nil
        local name = common.name or m.own and base.plain(U.trim(m.own)) and U.trim(m.own) or ''
        local row = { model = model, name = name, stock = slow, best = fast, hp = hp, new = not known, faster = known and fast ~= nil }
        if (fast or slow or hp and hp > (common.hp or 0) * 1.02) and base.row(base.line(row)) then
            row.what = ('%s/%s/%s'):format(slow or '', fast or '', row.hp or '')
            local told = cfg.told[tostring(model)]
            row.told = told ~= nil and told.what == row.what and math.abs(os.time() - told.at) < 3 * DAY
            rows[#rows + 1] = row
        end
    end
    table.sort(rows, function(a, b) return a.model < b.model end)
    return rows
end

function base.line(row) return ('%d;%s;%s;%s;%s'):format(row.model, row.name, row.stock or '', row.best or '', row.hp or '') end

-- Открыть заявку в браузере. Сколько строк влезло в адрес, столько и отдаём, остальные в следующий раз. Ответ: сколько.
function base.share(rows)
    local text, sent = 'Машины для базы. ID;название;сток;с тюнингом;HP\n', {}
    local function link(body, n) return ('%s?title=%s&body=%s'):format(ISSUE, G.web.escape('Машины: ' .. n), G.web.escape(body)) end
    for _, row in ipairs(rows) do
        local more = text .. base.line(row) .. '\n'
        if not row.told then
            if #link(more, #sent + 1) > LINK then break end
            text, sent[#sent + 1] = more, row
        end
    end
    if #sent == 0 or not G.win.open(link(text, #sent)) then return 0 end
    for _, row in ipairs(sent) do cfg.told[tostring(row.model)] = { what = row.what, at = os.time() } end
    G.store.save()
    return #sent
end

return base
