-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Анкета для автора: ник, сервер, компьютер и средний FPS, чтобы видеть, где тулсу тяжело. Только с разрешения: пока
-- человек не нажал «Разрешить», ничего не меряем и не шлём. Отправляет core\letters.lua, не чаще раза в неделю.
-- Меняешь, что уходит: поправь QUESTION и PRIVACY.md и подними TERMS, тогда тулс спросит заново.
local G = ...
local U, win, ui, account, report = G.util, G.win, G.ui, G.account, G.report
local ffi = require 'ffi'
local floor, min, max = math.floor, math.min, math.max

local TERMS = 1              -- на какой список согласились
local WEEK = 7 * 86400
local ENOUGH = 600           -- сек игры, чтобы средний FPS что-то значил
local COPY = G.store.folder .. '\\survey.txt'
local LIST = 'ник и сервер, процессор, видеокарта, память, версия Windows, экран, средний FPS и какие разделы тулса включены'
local QUESTION = 'Можно автору узнать, на чём ты играешь? Так видно, на каких компьютерах тулсу тяжело. Раз в неделю уйдут: ' .. LIST
    .. '. Чата, денег и паролей там нет. Откажешься, и тулс будет работать так же. Передумать можно в любой момент: «Настройки тулса», «О проекте».'

local cfg = G.store.section('survey', { on = false, terms = 0, sent = 0 })
if cfg.terms ~= TERMS then cfg.on = false end -- список поменялся: прежнее согласие не в счёт
local survey = { cfg = cfg, LIST = LIST }

local function allowed() return cfg.on == true and cfg.terms == TERMS end
function survey.waiting() return G.letters.ready and cfg.terms ~= TERMS end -- ещё не ответил

-------------------------------------------------------------------------- кадры

-- Считаем, только пока игра на экране: в паузе и свёрнутой она рисует иначе.
local STEP, LAST = 0.0005, 1000 -- корзины по полмиллисекунды: худший процент находим без сортировки
local baskets, time, frames, before = {}, 0, 0, nil

local function forget() baskets, time, frames, before = {}, 0, 0, nil end

G.events.tick(function()
    if not allowed() or not account.spawned or isPauseMenuActive() or not G.win.front() then before = nil return end
    local now = report.clock()
    local gap = before and now - before
    before = now
    if not gap or gap <= 0 or gap > 1 then return end
    time, frames = time + gap, frames + 1
    local basket = min(floor(gap / STEP), LAST)
    baskets[basket] = (baskets[basket] or 0) + 1
end)

-- Худший процент кадров: сколько FPS в самые тяжёлые моменты.
local function low()
    local need = max(1, floor(frames / 100))
    local left, sum = need, 0
    for i = LAST, 0, -1 do
        local take = min(baskets[i] or 0, left)
        sum, left = sum + take * (i + 0.5) * STEP, left - take
        if left == 0 then break end
    end
    return need / sum
end

---------------------------------------------------------------------- компьютер

pcall(ffi.cdef, [[
    typedef struct { unsigned long size, major, minor, build, platform; unsigned short note[128]; } gt_windows;
    long __stdcall gt_windowsVersion(gt_windows* version) __asm__("RtlGetVersion");
    long __stdcall gt_registry(void* root, const char* key, const char* name, unsigned long flags, unsigned long* kind, void* data, unsigned long* size) __asm__("RegGetValueA");
    unsigned long __stdcall gt_threads(unsigned short group) __asm__("GetActiveProcessorCount");
    void* __stdcall gt_screen(void* window) __asm__("GetDC");
    int __stdcall gt_screenFree(void* window, void* screen) __asm__("ReleaseDC");
    int __stdcall gt_screenAbout(void* screen, int index) __asm__("GetDeviceCaps");
]])

local function processor()
    local data, size = ffi.new('char[256]'), ffi.new('unsigned long[1]', 256)
    local root = ffi.cast('void*', ffi.cast('intptr_t', -2147483646)) -- HKEY_LOCAL_MACHINE, 0x80000002
    local bad = ffi.load('advapi32').gt_registry(root, 'HARDWARE\\DESCRIPTION\\System\\CentralProcessor\\0', 'ProcessorNameString', 2, nil, data, size)
    if bad ~= 0 then return end
    return ('%s, потоков %d'):format(U.trim((ffi.string(data):gsub('%s+', ' '))), tonumber(ffi.load('kernel32').gt_threads(0xFFFF)))
end

local function windows()
    local version = ffi.new('gt_windows')
    version.size = ffi.sizeof(version)
    if ffi.load('ntdll').gt_windowsVersion(version) ~= 0 then return end
    local major, build = tonumber(version.major), tonumber(version.build)
    return ('%s, сборка %d'):format(major == 10 and (build >= 22000 and '11' or '10') or major .. '.' .. tonumber(version.minor), build)
end

local function hertz()
    local user = ffi.load('user32')
    local screen = user.gt_screen(nil)
    if screen == nil then return end
    local value = ffi.load('gdi32').gt_screenAbout(screen, 116)
    user.gt_screenFree(nil, screen)
    return value > 1 and value .. ' Гц' or nil
end

local parts -- компьютер за игру не меняется, спрашиваем один раз
local function computer()
    if parts then return parts end
    local hud = G.byId.hud
    local about = hud and hud.strip and hud.strip.sensors and hud.strip.sensors.about
    parts = about and about() or {}
    return parts
end

-------------------------------------------------------------------------- текст

local function memory()
    local about = computer()
    return about.ram and ('%.0f ГБ, игра заняла %.1f из %.0f'):format(about.ram, about.game, about.gameMax)
end

local function card()
    local about = computer()
    return about.card and about.card .. (about.cardMemory and (', %.0f ГБ'):format(about.cardMemory) or '')
end

local function speed()
    if frames == 0 then return 'ещё не измерен' end
    return ('в среднем %.0f, в тяжёлые моменты %.0f, за %.0f мин игры'):format(frames / time, low(), time / 60)
end

local function sections()
    local list = {}
    for _, block in ipairs(G.blocks) do if block.running and block.id ~= 'test' and block.id ~= 'claude' then list[#list + 1] = block.title end end
    return #list > 0 and table.concat(list, ', ') or 'ничего'
end

-- Ник и сервер отдельно: весь остальной текст проходит через report.clean, а она ники убирает.
function survey.head()
    local server = account.server and account.server ~= '' and account.server or account.knownServer() or '?'
    return ('Ник: %s\r\nСервер: %s\r\n\r\n'):format((tostring(account.nick or '?'):gsub('[^%w_%[%]%.]', '')), (server:gsub('%c', ' ')))
end

function survey.text()
    local out = { report.game() }
    local line = report.writer(out)
    line('Частота экрана', hertz)
    line('Процессор', processor)
    line('Видеокарта', card)
    line('Память', memory)
    line('Windows', windows)
    line('FPS', speed)
    line('Включено', sections)
    return table.concat(out, '\r\n')
end

------------------------------------------------------------------------- решение

-- Пора ли слать: разрешил, в игре, прошла неделя и наиграно достаточно, чтобы посчитать FPS.
function survey.due()
    return allowed() and account.spawned and account.nick ~= nil and time >= ENOUGH and math.abs(os.time() - cfg.sent) >= WEEK
end
function survey.sent() cfg.sent = os.time() G.store.save() end

-- Ответил на вопрос или щёлкнул переключатель. Отказ сразу стирает всё, что намерили.
function survey.decide(on)
    cfg.on, cfg.terms = on, TERMS
    if not on then
        forget()
        os.remove(COPY)
    end
    G.store.save()
end

-- Показать анкету, какой она ушла бы сейчас.
function survey.preview()
    U.fs.write(COPY, '\239\187\191' .. survey.head() .. report.clean(survey.text()) .. '\r\n\r\nНомер установки: ' .. G.letters.cfg.id)
    win.open(win.ansiToUtf8(COPY))
end

-- Вопрос вверху страницы меню, пока на него не ответили.
function survey.ask()
    if not survey.waiting() then return end
    ui.gap(12)
    ui.card(QUESTION, 'accent')
    local pressed = ui.buttons('survey', { { 'Разрешить' }, { 'Не надо' }, { 'Что уйдёт', 'ghost' } })
    if pressed == 3 then return survey.preview() end
    if not pressed then return end
    survey.decide(pressed == 1)
    G.toast.show(pressed == 1 and 'Спасибо, это помогает' or 'Хорошо, ничего не отправляю', nil, 3)
end

return survey
