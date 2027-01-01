-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Шутка над тем, кто правит файлы тулса. Сверяет их не Lua, а DLL (gomez_check.bin, исходник gomez_check.c): у каждого
-- файла есть подпись автора в seal.txt. Нашёлся чужой: бот обижается. Один раз пугает в меню «удалением» игры и сразу
-- признаётся, дальше слово tools висит на одном гвозде, пока не вернут оригинал.
-- Только шутка: ничего не удаляем, не выключаем, на сервер и автору не шлём. Файл мог испортиться и сам, поэтому
-- пропавшие и пустые не считаются, а рядом всегда есть кнопка «Вернуть оригинал».
local G = ...
local U, win, ui, theme = G.util, G.win, G.ui, G.theme
local raw = require 'mimgui'
local ffi = require 'ffi'
local Vec2 = raw.ImVec2

ffi.cdef [[
    int gomez_check_begin(const unsigned short* folder, const char* version);
    int gomez_check_state(void);
    int gomez_check_count(void);
    const char* gomez_check_name(int i);
]]
local CLEAN, CHANGED, UNSURE = 2, 3, 4 -- ответы gomez_check_state

local cfg = G.store.section('prank', { told = '' }) -- told: про какие файлы уже шутили

-- on: нашлись чужие файлы, files: какие
local prank = { on = false, files = {} }

local NAME = 'GomezTools/core/gomez_check.bin'
local HOME = win.ansiToUtf8(getWorkingDirectory())
local key

local function short(name) return (name:gsub('^GomezTools/', '')) end
local function what() -- «money/init.lua» или «money/init.lua и ещё 2 файла»
    local more = #prank.files - 1
    return short(prank.files[1]) .. (more > 0 and (' и ещё %d %s'):format(more, U.plural(more, 'файл', 'файла', 'файлов')) or '')
end

function prank.show(files)
    prank.on, prank.files = true, files
    key = G.version .. ' ' .. table.concat(files, ' ')
    U.log('изменённые файлы: ' .. table.concat(files, ', '))
    G.hello.later(('Кто-то ковырялся в тулсе: %s. Бот обиделся, загляни в меню'):format(what()), nil, 'warn')
end

-------------------------------------------------------------------------- проверка

-- DLL из папки проекта не запускаем: игра держала бы файл, и обновление не смогло бы его заменить. Берём копию из data.
local function start()
    if doesFileExist(G.root .. '\\test\\init.lua') then return end -- у автора файлы меняются весь день
    local code = win.readFile(HOME .. '\\' .. NAME:gsub('/', '\\'))
    if not code or #code == 0 then return end -- убрал антивирус: работаем без проверки
    local seal = G.seal.open(win.readFile(HOME .. '\\' .. G.seal.file:gsub('/', '\\')))
    if not seal then return nil, { G.seal.file } end
    if seal.version ~= G.version then return end -- архив распаковали не целиком, об этом скажет GomezTools.lua
    local hash = G.seal.hash(code)
    if seal.files[NAME] ~= hash then return nil, { NAME } end -- чужую DLL в игру не пускаем
    local folder = G.store.folder .. '\\native'
    local path = ('%s\\check-%s.dll'):format(folder, hash:sub(1, 12))
    local place = win.ansiToUtf8(path)
    if win.readFile(place) ~= code then
        win.makeFolders(win.ansiToUtf8(folder))
        if not win.putFile(place, code) then return end
    end
    local dll = ffi.load(path)
    dll.gomez_check_begin((win.wide(HOME)), G.version)
    return dll
end

local TRIES = 5 -- новую DLL может держать антивирус: пробуем ещё
local dll, nextLook, tries = nil, nil, 0
G.events.tick(function(now)
    nextLook = nextLook or now + 5 -- сначала пусть всё запустится
    if prank.done or now < nextLook then return end
    nextLook = now + 0.5
    if not dll then
        local ok, result, files = pcall(start)
        if not ok then
            tries, nextLook = tries + 1, now + 3
            if tries < TRIES then return end
            U.log('проверка файлов: ' .. tostring(result))
        end
        dll = ok and result or nil
        if files then prank.show(files) end
        prank.done = not dll
        return
    end
    local state = dll.gomez_check_state()
    if state ~= CLEAN and state ~= CHANGED and state ~= UNSURE then return end
    prank.done = true
    if state ~= CHANGED then return end
    local files = {}
    for i = 0, dll.gomez_check_count() - 1 do files[#files + 1] = ffi.string(dll.gomez_check_name(i)) end
    if #files > 0 then prank.show(files) end
end)

------------------------------------------------------------------------------ шутка

local LOST = { 'gta_sa.exe', 'models\\gta3.img', 'samp.dll', 'твои скриншоты', 'машины из гаража', 'деньги из банка', 'последнюю надежду' }
local SCARE, LAUGH = 4, 0.35 -- сек: сколько пугаем и как быстро признаёмся
local since

-- Пора ли вместо меню показать шутку. Про одни и те же файлы шутим один раз.
function prank.busy() return prank.on and (since ~= nil or cfg.told ~= key) end

local function middle(x, w, y, text, color, font, alpha)
    local room = math.min(w - 80 * ui.S, 460 * ui.S)
    local tw, th = ui.measure(text, font)
    if tw <= room then
        ui.text(x + (w - tw) / 2, y, text, color, font, alpha)
    else
        tw, th = ui.measure(text, font, room)
        ui.text(x + (w - tw) / 2, y, text, color, font, alpha, room)
    end
    return y + th
end

function prank.draw(x, y, w, h)
    local S, now = ui.S, os.clock()
    if not since then
        since, cfg.told = now, key
        G.store.save()
    end
    local age = now - since
    local calm = U.clamp((age - SCARE) / LAUGH, 0, 1)
    local side = math.floor(104 * S)
    local top = math.floor(y + h / 2 - 150 * S)
    local shake = calm == 0 and math.floor(math.sin(now * 46) * 1.6 * S + 0.5) or 0
    G.logo.bot(x + (w - side) / 2 + shake, top, side, { eye = calm < 1 and 'err' or nil, angry = calm < 1, open = calm < 1 and 1 or G.logo.awake(age - SCARE - LAUGH) })
    local at = top + side + 26 * S
    if calm < 0.5 then
        local part = math.min(age / SCARE, 1)
        part = part < 0.7 and part / 0.7 * 0.93 or 0.93 + (part - 0.7) / 0.3 * 0.06 -- под конец замирает на 99%
        at = middle(x, w, at, 'Тулс взломан. Удаляю GTA San Andreas', 'text', 'semi') + 18 * S
        local bw, bh = 340 * S, 6 * S
        local bx = math.floor(x + (w - bw) / 2)
        ui.box(bx, at, bw, bh, 'line', 1, bh / 2)
        ui.box(bx, at, math.max(bh, bw * part), bh, 'err', 1, bh / 2)
        at = at + bh + 12 * S
        local name = LOST[math.min(#LOST, math.floor(part / 0.99 * #LOST) + 1)]
        middle(x, w, at, ('%d%%, стираю %s'):format(math.floor(part * 100), name), 'text2', 'small')
        return
    end
    local seen = (calm - 0.5) * 2
    at = middle(x, w, at, 'Шучу, ничего не удалено', 'text', 'semi', seen) + 10 * S
    at = middle(x, w, at, #prank.files > 1 and ('Но файлы не такие, какими их сделал автор: %s'):format(what())
        or ('Но файл %s не такой, каким его сделал автор'):format(what()), 'text2', 'small', seen) + 2 * S
    at = middle(x, w, at, 'Бот обиделся и будет дуться, пока не вернёшь оригинал', 'text2', 'small', seen) + 22 * S
    local first, second = 'Вернуть оригинал', 'Ладно'
    local one, two = ui.measure(first) + 28 * S, ui.measure(second) + 28 * S
    local bx = math.floor(x + (w - one - two - 8 * S) / 2)
    if ui.buttonAt('##prankback', bx, at, one, first) then since = nil prank.back() end
    if ui.buttonAt('##prankok', bx + one + 8 * S, at, two, second, 'ghost') then since = nil end
end

-- Меню закрыли посреди шутки и открыли снова: второй раз не показываем
function prank.closed() since = nil end

function prank.back()
    G.updater.install('github')
    G.menu.show('general/update')
end

-- На страницах «Обновление» и «О проекте»
function prank.card()
    if not prank.on or G.updater.step or G.updater.waiting then return end
    ui.gap(12)
    ui.card(('Это изменённый GomezTools. Другой файл: %s. Автор за такую версию не отвечает.'):format(what()), 'err')
    if ui.buttons('prank', { { 'Вернуть оригинал' } }) then prank.back() end
end

return prank
