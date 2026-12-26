-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Размытие игры за открытым меню. Видеокарта несколько раз уменьшает кадр вдвое и так же по шагам растягивает
-- обратно: картинка становится мягкой. Шейдеров нет, в память процессора ничего не читаем, браузер игры не участвует.
-- Текстуры живут, только пока меню видно. Это важно: пока хоть одна занята, игра не сможет восстановить
-- экран после сворачивания, поэтому отдаём их и при потере устройства, и при выключении скрипта.
local G = ...
local ffi = require 'ffi'
local raw = require 'mimgui'
local U, ui, theme = G.util, G.ui, G.theme
local Vec2 = raw.ImVec2
local floor, max = math.floor, math.max

local blur = { why = nil } -- why: почему не вышло, для страницы настроек

blur.LEVELS = { { 'off', 'Выкл' }, { 'light', 'Лёгкое' }, { 'strong', 'Сильнее' } }
local HALVES = { light = 2, strong = 3 } -- сколько раз делим кадр пополам при высоте экрана 1080
local ROUNDS = 4                         -- туда-обратно на самом мелком шаге: убирает сетку от уменьшения
local SHADE = 0xEFEFEF                   -- чуть приглушаем, чтобы меню отделялось от игры

-- Номера функций в таблицах Direct3D 9. Меняться они не могут, на них держатся все программы.
local DEVICE  = { state = 3, backBuffer = 18, texture = 23, target = 28, stretch = 34 }
local TEXTURE = { surface = 18 }
local SURFACE = { about = 12 }
local X8R8G8B8, TARGET, NONE, LINEAR = 22, 1, 0, 2

ffi.cdef [[
typedef struct { unsigned int format, type, usage, pool, samples, quality, width, height; } gomez_surface;
typedef long (__stdcall *gomez_state)(void *);
typedef unsigned long (__stdcall *gomez_release)(void *);
typedef long (__stdcall *gomez_backbuffer)(void *, unsigned int, unsigned int, int, void **);
typedef long (__stdcall *gomez_texture)(void *, unsigned int, unsigned int, unsigned int, unsigned long, int, int, void **, void *);
typedef long (__stdcall *gomez_target)(void *, unsigned int, unsigned int, int, int, unsigned long, int, void **, void *);
typedef long (__stdcall *gomez_stretch)(void *, void *, const void *, void *, const void *, int);
typedef long (__stdcall *gomez_level)(void *, unsigned int, void **);
typedef long (__stdcall *gomez_about)(void *, gomez_surface *);
]]
local box, about = ffi.new('void *[1]'), ffi.new('gomez_surface')

local function call(object, number, kind) return ffi.cast(kind, ffi.cast('void ***', object)[0][number]) end
local function release(object) if object ~= nil then call(object, 2, 'gomez_release')(object) end end
local function taken(result) -- что вернула функция создания
    if result < 0 or box[0] == nil then return nil end
    local object = box[0]
    box[0] = nil
    return object
end

local set -- текстуры на этот размер экрана: { device, w, h, halves, steps = { { texture, surface, w, h } }, whole }

function blur.free()
    if not set then return end
    for _, step in ipairs(set.steps) do release(step.surface) release(step.texture) end
    release(set.whole)
    set = nil
end

local function prepare(device, w, h, halves, samples)
    if set and set.device == device and set.w == w and set.h == h and set.halves == halves and (set.whole ~= nil) == samples then return true end
    blur.free()
    set = { device = device, w = w, h = h, halves = halves, steps = {} }
    if samples then -- сглаживание включено: сначала кадр надо собрать в обычную картинку того же размера
        set.whole = taken(call(device, DEVICE.target, 'gomez_target')(device, w, h, X8R8G8B8, 0, 0, 0, box, nil))
        if not set.whole then return false end
    end
    for i = 1, halves do
        local step = { w = max(1, floor(w / 2 ^ i + 0.5)), h = max(1, floor(h / 2 ^ i + 0.5)) }
        step.texture = taken(call(device, DEVICE.texture, 'gomez_texture')(device, step.w, step.h, 1, TARGET, X8R8G8B8, 0, box, nil))
        if not step.texture then return false end
        set.steps[i] = step
        step.surface = taken(call(step.texture, TEXTURE.surface, 'gomez_level')(step.texture, 0, box))
        if not step.surface then return false end
    end
    return true
end

-- Снять кадр игры и размыть его. Ответ: текстура и её размер.
local function capture(halves)
    local device = ffi.cast('void *', getD3DDevicePtr())
    if device == nil or call(device, DEVICE.state, 'gomez_state')(device) ~= 0 then return nil, 'устройство не готово' end
    local screen = taken(call(device, DEVICE.backBuffer, 'gomez_backbuffer')(device, 0, 0, 0, box))
    if not screen then return nil, 'кадр не отдают' end
    local ok = call(screen, SURFACE.about, 'gomez_about')(screen, about) >= 0 and about.width > 0
        and prepare(device, tonumber(about.width), tonumber(about.height), halves, about.samples > 0)
    if ok then
        local stretch, steps, from = call(device, DEVICE.stretch, 'gomez_stretch'), set.steps, screen
        local function copy(a, b, filter) ok = ok and stretch(device, a, nil, b, nil, filter) >= 0 end
        if set.whole then copy(screen, set.whole, NONE) from = set.whole end
        for i = 1, halves do copy(i == 1 and from or steps[i - 1].surface, steps[i].surface, LINEAR) end
        for _ = 1, halves > 1 and ROUNDS or 0 do
            copy(steps[halves].surface, steps[halves - 1].surface, LINEAR)
            copy(steps[halves - 1].surface, steps[halves].surface, LINEAR)
        end
        for i = halves, 2, -1 do copy(steps[i].surface, steps[i - 1].surface, LINEAR) end
    end
    release(screen)
    if not ok then blur.free() return nil, 'видеокарта не дала уменьшить кадр' end
    return set.steps[1]
end
jit.off(capture, true) -- вызовов единицы, а чужие перехватчики внутри них могут звать Lua

-- Меняешь в меню то, что видно на экране (рамку радара, баннер, плашки): фон на это время резкий.
-- seconds: сколько он ещё такой после последнего изменения.
local clearTill = 0
function blur.clear(seconds) clearTill = max(clearTill, os.clock() + (seconds or 1.5)) end

-- Рисуется раньше всего остального, поэтому снег, остров и само меню остаются резкими.
local misses = 0
local shot -- сколько раз делили этот кадр: фон в нём уже размыт
local function draw()
    shot = nil
    ui.tick()
    local halves = HALVES[theme.config.blur]
    if not halves or misses >= 3 then blur.free() return end
    local part = ui.ease(G.menu.seen()) * ui.anim('размытие', os.clock() < clearTill and 0 or 1, 13)
    if part < 0.01 then return end
    local size = raw.GetIO().DisplaySize
    halves = halves + max(0, floor(math.log(max(size.y, 1) / 1080) / math.log(2) + 0.5)) -- на 4K столько же на глаз
    local step, why = capture(halves)
    if not step then
        misses = misses + 1
        blur.why = why
        if misses == 3 then U.log('размытие фона: ' .. why) end
        return
    end
    misses, blur.why, shot = 0, nil, halves
    local x, y = 0.5 / step.w, 0.5 / step.h -- край на полточки внутрь, чтобы не подмешать противоположный
    raw.GetBackgroundDrawList():AddImage(ffi.cast('void *', step.texture), Vec2(0, 0), size, Vec2(x, y), Vec2(1 - x, 1 - y), theme.u32(SHADE, part))
end

-- «Космос» и «Зима» рисуются прямо в кадр игры, уже после нашего снимка, и размытый фон закрыл бы их. Поэтому они просят
-- снять кадр ещё раз: текстура та же, и на экран попадёт то, что в ней окажется к концу кадра.
function blur.again() if shot then capture(shot) end end

local sub
sub = raw.OnFrame(function()
    local wanted = theme.config.blur ~= 'off' and G.menu ~= nil and G.menu.seen() > 0
    if not wanted then
        blur.free()
        misses, shot = 0, nil
    end
    return wanted and not isPauseMenuActive() and isSampAvailable()
end, ui.before, function() G.events.guard(nil, 'размытие фона', draw) end)
sub.HideCursor = true

addEventHandler('onD3DDeviceLost', blur.free)
addEventHandler('onScriptTerminate', function(which) if which == script.this then blur.free() end end)

return blur
