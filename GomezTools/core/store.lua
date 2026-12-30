-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Настройки всех блоков в одном файле data\settings.json. Пароль OBS и токены лежат отдельно, в data\secrets.json.
-- Он зашифрован Windows (core\seal.lua) и открывается только на этом компьютере. До 1.19 лежал открытым текстом.
local G = ...
local U = G.util
local fs, json = U.fs, U.json

local store = { folder = G.root .. '\\data' }
local FILES = { settings = store.folder .. '\\settings.json', secrets = store.folder .. '\\secrets.json' }

fs.folder(store.folder)

local data, dirty, fresh = {}, {}, {}

-- hidden: secrets.json уже зашифрован. Прежний открытый файл шифруем не сразу: если новая версия не запустится и
-- загрузчик вернёт прежнюю, та должна его прочитать.
local hidden, born, SETTLE = false, os.clock(), 30

local function filled(part)
    if type(part) ~= 'table' then return part ~= nil and part ~= '' end
    for _, value in pairs(part) do if value ~= '' and value ~= 0 then return true end end
    return false
end

local function unlock(result)
    if type(result.sealed) ~= 'string' then return result end
    local text = G.seal.show(result.sealed)
    local inside = text and json.decode(text)
    result.sealed, result.note, hidden = nil, nil, true
    if type(inside) ~= 'table' then
        store.foreign = true
        return result
    end
    -- прежняя версия тайник не понимает и могла дописать рядом своё: заполненное там новее
    for key, value in pairs(inside) do if not filled(result[key]) then result[key] = value end end
    return result
end

local function read(name)
    local path = FILES[name]
    for _, file in ipairs { path, path .. '.bak' } do
        local text = fs.read(file)
        if text then
            local result, reason = json.decode(text)
            if type(result) == 'table' then
                store.restored = store.restored or file ~= path
                return result
            end
            U.log(('%s: %s'):format(file:match('[^\\]+$'), tostring(reason)))
        end
    end
    fresh[name] = true
    return {}
end

for name in pairs(FILES) do data[name] = read(name) end
data.secrets = unlock(data.secrets)
if fresh.secrets then hidden = true end -- файла ещё нет: сразу пишем зашифрованный

store.firstRun = fresh.settings == true

-- Раздел блока. Недостающее дополняется значениями по умолчанию, чужие ключи остаются.
local standard = {}
function store.section(id, defaults)
    if type(data.settings[id]) ~= 'table' then data.settings[id] = {} end
    standard[id] = defaults or standard[id]
    return U.merge(data.settings[id], U.copy(defaults or {}))
end

-- Вернуть раздел к значениям по умолчанию. keep: что не трогать, { main = true }.
-- Меняем содержимое, а не сами таблицы: на них уже ссылаются блоки.
function store.reset(id, keep)
    local function restore(t, d)
        for key in pairs(t) do if d[key] == nil then t[key] = nil end end
        for key, value in pairs(d) do
            if type(value) == 'table' and type(t[key]) == 'table' then restore(t[key], value) else t[key] = U.copy(value) end
        end
    end
    for key, value in pairs(standard[id] or {}) do
        if not (keep and keep[key]) then
            if type(value) == 'table' then restore(data.settings[id][key], value) else data.settings[id][key] = value end
        end
    end
    store.save()
end

function store.has(id) return type(data.settings[id]) == 'table' and next(data.settings[id]) ~= nil end

store.secrets = data.secrets

-- Сохраняем не сразу, а когда правки закончились: ползунок шлёт их десятками.
function store.save(name) dirty[name or 'settings'] = os.clock() end

local function packed(name)
    local text = json.encode(data[name], true)
    local out = name == 'secrets' and hidden and G.seal.hide(text)
    return out and json.encode({ note = 'Зашифровано Windows, на другом компьютере не откроется', sealed = out }, true) or text
end

local misses, wrote = 0, nil
local function flush(name)
    dirty[name] = nil
    local path, text = FILES[name], packed(name)
    local old = fs.read(path)
    if old == text then return true end
    if name == 'secrets' then -- шифр каждый раз другой, поэтому сравниваем само содержимое
        local plain = json.encode(data.secrets, true)
        if wrote == plain and old then return true end
        if text ~= plain and not (old or ''):find('"sealed"', 1, true) then old = text end -- открытой копии рядом не оставляем
        wrote = plain
    end
    if old and json.decode(old) then fs.write(path .. '.bak', old) end
    if fs.write(path, text) then misses = 0 return true end
    wrote = nil
    dirty[name] = os.clock() -- попробуем ещё раз
    misses = misses + 1
    if misses >= 5 and not store.failed then
        store.failed = true
        G.chat.warn('Не удалось сохранить настройки: проверь, что папка GomezTools\\data доступна для записи.')
    end
    return false
end

-- Перед возвратом к версии старше 1.19: она умеет читать только открытый файл.
function store.unseal()
    hidden, born, wrote = false, math.huge, nil
    flush('secrets')
    fs.write(FILES.secrets .. '.bak', json.encode(data.secrets, true))
end

function store.tick()
    if not hidden and os.clock() - born > SETTLE then
        hidden, wrote = true, nil
        flush('secrets')
    end
    if store.foreign and G.hello then
        store.foreign = nil
        G.hello.later('Пароль OBS и токены зашифрованы на другом компьютере, здесь их не открыть. Впиши заново', nil, 'warn')
    end
    for name, at in pairs(dirty) do
        if os.clock() - at > 0.7 then flush(name) end
    end
end

function store.flush()
    for name in pairs(U.copy(dirty)) do flush(name) end
end

return store
