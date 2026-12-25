-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Расширение для браузера. Его файлы приходят вместе с проектом (forum\browser), а браузеру нужна обычная папка:
-- собираем её в data\browser. После обновления проекта папка обновляется, и расширение перечитывает её само.
local G = ...
local win = G.win

local HERE = win.ansiToUtf8(G.root) .. '\\forum\\browser'
local browser = { folder = win.ansiToUtf8(G.store.folder) .. '\\browser' }

-- Описание расширения ставим последним: пока его нет, браузер папку не примет.
local FILES = { 'core.js', 'queue.js', 'link.js', 'background.js', 'sender.js', 'page.js', 'icon16.bin', 'icon32.bin', 'icon48.bin', 'icon128.bin', 'manifest.txt' }
local function nameOf(file) return (file:gsub('%.bin$', '.png'):gsub('^manifest%.txt$', 'manifest.json')) end

browser.version = (win.readFile(HERE .. '\\manifest.txt') or ''):match('"version":%s*"([%d%.]+)"')

-- Собрать папку. true или nil и причина.
function browser.install()
    if not win.makeFolders(browser.folder) then return nil, 'не создаётся папка ' .. browser.folder end
    for _, file in ipairs(FILES) do
        local data = win.readFile(HERE .. '\\' .. file)
        if not data then return nil, 'нет файла forum\\browser\\' .. file end
        local target = browser.folder .. '\\' .. nameOf(file)
        if win.readFile(target) ~= data and not win.writeFile(target, data) then return nil, 'не записывается ' .. target end
    end
    return true
end

return browser
