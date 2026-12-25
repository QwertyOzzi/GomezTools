-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Настройки всех блоков в одном файле data\settings.json. Пароль OBS и токен ВК лежат
-- отдельно, в data\secrets.json: его никому нельзя отправлять.
local G = ...
local U = G.util
local fs, json = U.fs, U.json

local store = { folder = G.root .. '\\data' }
local FILES = { settings = store.folder .. '\\settings.json', secrets = store.folder .. '\\secrets.json' }

fs.folder(store.folder)

local data, dirty, fresh = {}, {}, {}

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

local misses = 0
local function flush(name)
    dirty[name] = nil
    local path, text = FILES[name], json.encode(data[name], true)
    local old = fs.read(path)
    if old == text then return true end
    if old and json.decode(old) then fs.write(path .. '.bak', old) end
    if fs.write(path, text) then misses = 0 return true end
    dirty[name] = os.clock() -- попробуем ещё раз
    misses = misses + 1
    if misses >= 5 and not store.failed then
        store.failed = true
        G.chat.warn('Не удалось сохранить настройки: проверь, что папка GomezTools\\data доступна для записи.')
    end
    return false
end

function store.tick()
    for name, at in pairs(dirty) do
        if os.clock() - at > 0.7 then flush(name) end
    end
end

function store.flush()
    for name in pairs(U.copy(dirty)) do flush(name) end
end

return store
