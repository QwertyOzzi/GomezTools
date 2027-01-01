-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Набор элементов меню в стиле Arizona HUD 3.0 поверх mimgui: строки, переключатели,
-- ползунки, списки. Все вкладки собраны из них, поэтому выглядят одинаково.
local G = ...
local U, theme = G.util, G.theme
local ffi = require 'ffi'
local raw = require 'mimgui'

local ui = { S = 1, font = {}, ready = false, wantText = false }
local disabled = 0 -- больше нуля: элементы приглушены и не нажимаются
local Vec2, Vec4 = raw.ImVec2, raw.ImVec4
local floor, max, min, abs = math.floor, math.max, math.min, math.abs
local c = theme.u32
ui.c = c

-- Масштабом управляем сами: он идёт от высоты экрана и ползунка в настройках.
if rawget(raw, 'SetDpiScalingMode') then raw.SetDpiScalingMode(0) end

---------------------------------------------------- mimgui, который помнит открытое

-- Ошибка между Begin и End ломает весь следующий кадр. Поэтому запоминаем, что открыто,
-- и после ошибки закрываем за блок сами. Блоки работают только через ui.im.
local im = setmetatable({}, { __index = raw })
ui.im = im
local opened = {}

local function scope(open, close, onlyIfTrue)
    im[open] = function(...)
        local a, b = raw[open](...)
        if not onlyIfTrue or a then opened[#opened + 1] = close end
        return a, b
    end
    im[close] = function(...)
        local count = ... -- у PopStyleColor и PopStyleVar это число
        for _ = 1, type(count) == 'number' and count or 1 do
            for i = #opened, 1, -1 do
                if opened[i] == close then table.remove(opened, i) break end
            end
        end
        return raw[close](...)
    end
end

scope('Begin', 'End')               scope('BeginChild', 'EndChild')
scope('BeginGroup', 'EndGroup')     scope('BeginTooltip', 'EndTooltip')
scope('BeginPopup', 'EndPopup', true)
do  -- открытый список запоминаем: по Esc сначала закрывается он, потом меню
    local begin = im.BeginPopup
    im.BeginPopup = function(...)
        local shown = begin(...)
        if shown then
            ui.popup = true
            if ui.closePopup then ui.closePopup = nil; raw.CloseCurrentPopup() end
        end
        return shown
    end
end
scope('BeginCombo', 'EndCombo', true)
scope('PushFont', 'PopFont')        scope('PushItemWidth', 'PopItemWidth')
scope('PushTextWrapPos', 'PopTextWrapPos') scope('PushClipRect', 'PopClipRect')
scope('PushStyleColor', 'PopStyleColor')
for _, name in ipairs { 'PushIDStr', 'PushIDInt' } do scope(name, 'PopID') end
for _, name in ipairs { 'PushStyleVarFloat', 'PushStyleVarVec2' } do scope(name, 'PopStyleVar') end

local ONE = { PopStyleColor = true, PopStyleVar = true }
local function unwind(depth)
    while #opened > depth do
        local close = table.remove(opened)
        if ONE[close] then raw[close](1) else raw[close]() end
    end
end

function ui.depth() return #opened end
ui.unwind = unwind

-- Рисование блока. Что бы внутри ни случилось, окно останется целым.
function ui.protect(id, place, fn, ...)
    local depth, width = #opened, ui.width
    local ok = G.events.guard(id, place, fn, ...)
    unwind(depth)
    ui.width, disabled = width, 0
    return ok
end

------------------------------------------------------------------------- шрифты

local WINDOWS_FONTS = getFolderPath(0x14) .. '\\'
local FACES = {
    normal = { 'segoeui.ttf', 'tahoma.ttf', 'arial.ttf', 'trebucbd.ttf' },
    semi   = { 'seguisb.ttf', 'segoeuib.ttf', 'tahomabd.ttf', 'arialbd.ttf', 'trebucbd.ttf' },
    mono   = { 'consola.ttf', 'cour.ttf', 'segoeui.ttf', 'arial.ttf', 'trebucbd.ttf' },
}
-- Два набора: у меню свой размер, у того, что висит поверх игры (остров OBS, баннер, уведомления), свой. ui.S и ui.font
-- всегда от того, что рисуется сейчас, переключает их ui.use. px: размер в пикселях при 100%.
-- dense: насколько плотнее сделать мелкие буквы, светлые на тёмном без этого кажутся тоньше, чем есть.
local SETS = {
    menu = { S = 0, font = {}, fonts = {
        { id = 'normal',  face = 'normal', px = 15, dense = 1.15 },
        { id = 'small',   face = 'normal', px = 13, dense = 1.25 },
        { id = 'semi',    face = 'semi',   px = 15, dense = 1.1 },
        { id = 'caption', face = 'semi',   px = 13, dense = 1.1 },
        { id = 'big',     face = 'semi',   px = 24 },
        { id = 'mono',    face = 'mono',   px = 14, dense = 1.15 },
    } },
    over = { S = 0, font = {}, fonts = {
        { id = 'normal', face = 'normal', px = 14 },
        { id = 'small',  face = 'normal', px = 12 },
        { id = 'semi',   face = 'semi',   px = 14 },
        { id = 'caption', face = 'semi',  px = 12 },
        { id = 'big',    face = 'semi',   px = 24 },
    } },
}
-- Шрифта нет в наборе: лучше обычный, чем упавшее окно.
for _, set in pairs(SETS) do setmetatable(set.font, { __index = function(font) return rawget(font, 'normal') end }) end
function ui.use(name) ui.S, ui.font = SETS[name].S, SETS[name].font end

-- Свой шрифт для того, что висит поверх игры. ask отдаёт вид букв (normal, semi, mono) и размер в пикселях, спрашиваем его
-- перед каждым кадром: поменялся ответ, и шрифты соберутся заново, как только отпустят ползунок. px: каким он собран.
local stale = false
function ui.ownFont(id, ask)
    local face, px = ask()
    table.insert(SETS.over.fonts, { id = id, face = face, px = px, dense = 1.1, ask = ask })
    stale = true
end

-- Примерка: пока тащат ползунок размера, рядом рисуется кусочек меню в новом размере. Шрифты такого размера ещё не
-- собраны, поэтому уменьшаем крупные (large), их всего два и в них только буквы из примерки, см. menu.sample.
local LARGE = { { id = 'normal', face = 'normal', px = 15, dense = 1.1 }, { id = 'small', face = 'normal', px = 13, dense = 1.15 } }
local large, sampleRanges = {}, nil
local ranges -- таблица символов должна жить, пока жив атлас

-- Что говорит о себе файл шрифта. line: высота строки к кеглю, ImGui меряет шрифт по ней, а CSS по кеглю.
-- low: высота строчной буквы к кеглю.
local known = {}
local function metrics(path)
    if known[path] then return known[path] end
    local result = { line = 1.33, low = 0.5 }
    local file = io.open(path, 'rb')
    if file then
        local function number(at, signed)
            file:seek('set', at)
            local a, b = (file:read(2) or '\0\0'):byte(1, 2)
            local value = (a or 0) * 256 + (b or 0)
            return signed and value >= 32768 and value - 65536 or value
        end
        local place = {}
        for i = 0, min(number(4), 64) - 1 do
            file:seek('set', 12 + i * 16)
            local tag = file:read(4)
            place[tag or ''] = number(12 + i * 16 + 8) * 65536 + number(12 + i * 16 + 10)
        end
        if place.head and place.hhea then
            local em, up, down = number(place.head + 18), number(place.hhea + 4, true), number(place.hhea + 6, true)
            if em > 0 and up - down > em * 0.7 and up - down < em * 2 then result.line = (up - down) / em end
            local os2 = place['OS/2']
            local low = os2 and number(os2) >= 2 and number(os2 + 86, true) or 0 -- в старых файлах этого поля нет
            if em > 0 and low > em * 0.3 and low < em * 0.8 then result.low = low / em end
        end
        file:close()
    end
    known[path] = result
    return result
end

local function pickFace(list)
    for _, name in ipairs(list) do
        if doesFileExist(WINDOWS_FONTS .. name) then return WINDOWS_FONTS .. name end
    end
end

-- Высота строки в целых пикселях. Берём ту из соседних, при которой строчная буква ложится на пиксели ровно: иначе её верх
-- размазан на два ряда, и мелкий текст выглядит мутным.
local function wholeSize(path, px)
    local face = metrics(path)
    local want = px * face.line
    local best, worst = floor(want + 0.5), 9
    for size = floor(want), floor(want) + 2 do
        local high = size / face.line * face.low
        local off = abs(high - floor(high + 0.5)) * 2 + abs(size - want) * 0.6
        if off < worst then best, worst = size, off end
    end
    return best
end

local MOST = { menu = 200, over = 160 }
local function wantedScale(percent, most)
    local _, height = getScreenResolution()
    local scale = U.clamp((height or 1080) / 1080, 0.8, 2.5) * U.clamp(percent, 70, most) / 100
    return floor(scale * 20 + 0.5) / 20
end

-- Сменился размер экрана или настройка: true, если шрифты надо собрать заново.
local function rescale()
    local config, changed = theme.config, false
    for name, set in pairs(SETS) do
        local scale = wantedScale(name == 'menu' and config.menu or config.scale, MOST[name])
        if scale ~= set.S then set.S, changed = scale, true end
    end
    for _, item in ipairs(SETS.over.fonts) do
        local face, px = item.face, item.px
        if item.ask then face, px = item.ask() end
        if face ~= item.face or px ~= item.px then item.face, item.px, changed = face, px, true end
    end
    if stale then stale, changed = false, true end
    return changed
end

local function sizeOf(name, item, path, S)
    return name == 'menu' and wholeSize(path, item.px * S) or floor(item.px * S * metrics(path).line + 0.5)
end

-- Включить набор name таким, каким он станет при percent. Как и ui.use, действует до следующего ui.use.
function ui.tryOn(name, percent)
    local S, font = wantedScale(percent, MOST[name]), {}
    for _, item in ipairs(SETS[name].fonts) do
        local mine = SETS.menu.font[item.id] or SETS.menu.font.normal
        local path = pickFace(FACES[item.face])
        local size = path and sizeOf(name, item, path, S) or mine.size * S / SETS.menu.S
        local big = large[item.id]
        font[item.id] = { ptr = big and size > mine.size * 1.08 and big or mine.ptr, size = size }
    end
    ui.S, ui.font = S, font
end

local function buildFonts()
    local fonts = raw.GetIO().Fonts
    if not ranges then
        -- латиница с добавкой, кириллица с украинскими и белорусскими буквами, знаки: этого хватает и чату игры, и журналам
        local builder = raw.ImFontGlyphRangesBuilder()
        local function span(from, to) for code = from, to do builder:AddChar(code) end end
        span(0x20, 0x7E) span(0xA0, 0xFF) span(0x400, 0x45F) span(0x490, 0x491)
        builder:AddText('‚„…†‡€‰‹‘’“”•–—™›№×')
        ranges = raw.ImVector_ImWchar()
        builder:BuildRanges(ranges)
        local few = raw.ImFontGlyphRangesBuilder()
        few:AddText('0123456789 %.,?' .. G.menu.sample())
        sampleRanges = raw.ImVector_ImWchar()
        few:BuildRanges(sampleRanges)
    end
    fonts:Clear()
    for name, set in pairs(SETS) do
        for _, item in ipairs(set.fonts) do
            local path = pickFace(FACES[item.face])
            local size = path and sizeOf(name, item, path, set.S)
            local config = raw.ImFontConfig()
            config.RasterizerMultiply = item.dense or 1
            local font = path and fonts:AddFontFromFileTTF(path, size, config, ranges[0].Data)
            if font == nil then font, size = fonts:AddFontDefault(), 13 end
            set.font[item.id] = { ptr = font, size = size, px = item.px * set.S } -- font.FontSize до сборки атласа ещё 0
        end
    end
    large = {}
    local most = wantedScale(MOST.menu, MOST.menu)
    for _, item in ipairs(most > SETS.menu.S * 1.08 and LARGE or {}) do
        local path = pickFace(FACES[item.face])
        local config = raw.ImFontConfig()
        config.RasterizerMultiply = item.dense
        local font = path and fonts:AddFontFromFileTTF(path, wholeSize(path, item.px * most), config, sampleRanges[0].Data)
        if font ~= nil then large[item.id] = font end
    end
    raw.GetIO().FontDefault = SETS.menu.font.normal.ptr
end

local function applyStyle()
    local S, style = SETS.menu.S, raw.GetStyle() -- стандартные элементы бывают только в меню
    local function v(color, alpha) return Vec4(theme.vec(color, alpha)) end
    style.WindowPadding, style.FramePadding = Vec2(0, 0), Vec2(floor(10 * S), floor(4 * S))
    style.ItemSpacing, style.ItemInnerSpacing = Vec2(floor(8 * S), floor(8 * S)), Vec2(floor(6 * S), floor(6 * S))
    style.WindowRounding, style.ChildRounding, style.PopupRounding = 4 * S, 4 * S, 4 * S
    style.FrameRounding, style.GrabRounding, style.ScrollbarRounding = 4 * S, 4 * S, 4 * S
    style.WindowBorderSize, style.PopupBorderSize, style.FrameBorderSize, style.ChildBorderSize = 1, 1, 1, 0
    style.ScrollbarSize, style.GrabMinSize = floor(8 * S), floor(24 * S)
    style.WindowMinSize = Vec2(8, 8)
    local set = {
        Text = v 'text', TextDisabled = v 'text2', WindowBg = v 'bg', ChildBg = v('bg', 0), PopupBg = v 'bg',
        Border = v 'line', BorderShadow = v('bg', 0), FrameBg = v 'surface', FrameBgHovered = v 'raised', FrameBgActive = v 'raised',
        Button = v 'surface', ButtonHovered = v 'raised', ButtonActive = v 'raised', Header = v 'surface',
        HeaderHovered = v 'raised', HeaderActive = v 'raised', ScrollbarBg = v('bg', 0), ScrollbarGrab = v 'line',
        ScrollbarGrabHovered = v 'text3', ScrollbarGrabActive = v 'text3', SliderGrab = v 'accent', SliderGrabActive = v 'accent',
        CheckMark = v 'accent', TextSelectedBg = v('accent', 0.35), NavHighlight = v('accent', 0), Separator = v 'line',
    }
    for name, value in pairs(set) do style.Colors[raw.Col[name]] = value end
end

raw.OnInitialize(function()
    raw.GetIO().IniFilename = nil -- места окон храним в своих настройках
    rescale()
    buildFonts()
    ui.use('over')
    ui.ready = true
    theme.changed = true
end)

-- Вызывается перед кадром: сменился масштаб или цвет.
local function before()
    if not raw.IsAnyItemActive() and rescale() then
        buildFonts()
        ui.use('over')
        raw.InvalidateFontsTexture() -- новую текстуру mimgui соберёт сама
        theme.changed = true
    end
    if theme.changed then
        theme.changed = false
        applyStyle()
    end
end
function ui.before() G.events.guard(nil, 'шрифты и цвета', before) end

function ui.after() ui.wantText, ui.wantAt = raw.GetIO().WantTextInput, os.clock() end
function ui.typing() return ui.wantText and os.clock() - ui.wantAt < 0.5 end -- меню закрыли, не дописав: не считается

------------------------------------------------------------------ рисование руками

function ui.list() return raw.GetWindowDrawList() end

function ui.measure(text, font, wrap)
    local f = ui.font[font or 'normal']
    local size = f.ptr:CalcTextSizeA(f.size, 100000, wrap or 0, text)
    return size.x, size.y
end

-- Текст в точке экрана. color: имя из theme или 0xRRGGBB.
function ui.text(x, y, text, color, font, alpha, wrap)
    local f = ui.font[font or 'normal']
    ui.list():AddTextFontPtr(f.ptr, f.size, Vec2(floor(x), floor(y)), c(color or 'text', alpha), text, nil, wrap or 0)
end

-- То же с размером шрифта k от обычного: для окон поверх игры, которые можно увеличить.
function ui.textAt(x, y, text, color, font, k, alpha)
    local f = ui.font[font or 'normal']
    ui.list():AddTextFontPtr(f.ptr, floor(f.size * k + 0.5), Vec2(floor(x), floor(y)), c(color or 'text', alpha), text, nil, 0)
end

function ui.measureAt(text, font, k)
    local f = ui.font[font or 'normal']
    local size = f.ptr:CalcTextSizeA(floor(f.size * k + 0.5), 100000, 0, text)
    return size.x, size.y
end

-- Края кладём ровно на пиксели, между ними они размазаны на два. Совсем узкое (столбики графиков) не трогаем: сбилась бы ширина.
local function snap(at, size)
    if size < 6 then return at, at + size end
    return floor(at + 0.5), floor(at + size + 0.5)
end

function ui.box(x, y, w, h, color, alpha, radius)
    local x2, y2
    x, x2 = snap(x, w)
    y, y2 = snap(y, h)
    ui.list():AddRectFilled(Vec2(x, y), Vec2(x2, y2), c(color, alpha), (radius or 4) * ui.S, 15)
end

function ui.frame(x, y, w, h, color, alpha, radius, thickness)
    local x2, y2
    x, x2 = snap(x, w)
    y, y2 = snap(y, h)
    ui.list():AddRect(Vec2(x + 0.5, y + 0.5), Vec2(x2 - 0.5, y2 - 0.5), c(color, alpha), (radius or 4) * ui.S, 15, thickness or 1)
end

function ui.line(x1, y1, x2, y2, color, alpha, thickness)
    if y1 == y2 then y1 = floor(y1 + 0.5) y2 = y1 elseif x1 == x2 then x1 = floor(x1 + 0.5) x2 = x1 end
    ui.list():AddLine(Vec2(x1, y1), Vec2(x2, y2), c(color, alpha), thickness or 1)
end

-- Движение меню. Все значения плавно идут к цели, как transition в CSS, и считаются только для того,
-- что сейчас на экране. Рисует это ImGui, браузер игры не участвует. Выключается в «Виде меню».
local values, seen = {}, {}
local frame, delta, softs = 0, 0, {}
function ui.lively() return theme.config.motion end
-- Вид курсора меняем, только когда он наш: открыто меню или его попросил остров. Иначе ImGui и игра
-- ставят его по очереди.
local ours
local function ownCursor(io)
    local own, keep = G.menu.open or G.overlay.asked, raw.ConfigFlags.NoMouseCursorChange
    if own == ours then return end
    ours = own
    io.ConfigFlags = own and bit.band(io.ConfigFlags, bit.bnot(keep)) or bit.bor(io.ConfigFlags, keep)
    -- mimgui меняет курсор, только если просят другой, чем в прошлый раз. Один кадр просим «никакой», чтобы стрелка точно встала.
    if own then raw.SetMouseCursor(raw.MouseCursor.None) end
end
-- Начало рисования кадра: номер и длину кадра спрашиваем один раз на всех.
function ui.tick()
    local now = raw.GetFrameCount()
    if now == frame then return end
    local io = raw.GetIO()
    frame, delta = now, io.DeltaTime
    for speed in pairs(softs) do softs[speed] = nil end
    ownCursor(io)
end
local function soft(speed) -- какую долю пути пройти за этот кадр
    local part = softs[speed]
    if not part then part = 1 - math.exp(-delta * speed) softs[speed] = part end
    return part
end
function ui.ease(part) part = 1 - U.clamp(part, 0, 1) return 1 - part * part * part end

-- Элемента не было в прошлом кадре: он сразу стоит на месте, а не доезжает.
function ui.anim(id, target, speed)
    local value = values[id]
    if value ~= target then
        if value == nil or seen[id] < frame - 1 or not theme.config.motion then
            value = target
        else
            value = value + (target - value) * soft(speed or 16)
            if math.abs(target - value) < 0.004 then value = target end
        end
        values[id] = value
    end
    seen[id] = frame
    return value
end

-- Насколько элемент подсвечен: 0 обычный, 1 под курсором. key: имя элемента или число из GetIDStr.
function ui.hot(key, hovered)
    if type(key) == 'string' then key = raw.GetIDStr(key) end
    return ui.anim(key + 0.5, hovered and 1 or 0, 20)
end

-- Подсветка выбранного переезжает на новое место, передний край чуть быстрее заднего.
-- from и to считаем от края окна или ряда: само окно могут тащить.
function ui.travel(key, from, to)
    if type(key) == 'string' then key = raw.GetIDStr(key) end
    local ahead = from > (values[key + 0.25] or from)
    return ui.anim(key + 0.25, from, ahead and 15 or 24), ui.anim(key + 0.75, to, ahead and 24 or 15)
end

-- Страница открылась: от 0 до 1 за seconds. Для того, что вырастает вместе с ней.
ui.arrived = 0
function ui.arrive(seconds) return theme.config.motion and ui.ease((os.clock() - ui.arrived) / seconds) or 1 end

-- Невидимая зона нажатия: нажали, навели, держат.
function ui.zone(id, x, y, w, h)
    raw.SetCursorScreenPos(Vec2(x, y))
    if disabled > 0 then
        raw.Dummy(Vec2(max(w, 1), max(h, 1)))
        return false, false, false
    end
    local pressed = raw.InvisibleButton(id, Vec2(max(w, 1), max(h, 1)))
    return pressed, raw.IsItemHovered(), raw.IsItemActive()
end

-- Окно поверх игры тащат мышкой: сдвиг за этот кадр или nil.
function ui.drag(id, x, y, w, h)
    local _, _, held = ui.zone(id, x, y, w, h)
    if not held then return end
    local delta = raw.GetIO().MouseDelta
    if delta.x ~= 0 or delta.y ~= 0 then return delta.x, delta.y end
end

-- Всё внутри fn рисуется приглушённым и не нажимается.
function ui.disabled(on, fn)
    if not on then return fn() end
    disabled = disabled + 1
    im.PushStyleVarFloat(raw.StyleVar.Alpha, 0.45 * theme.alpha)
    local ok, reason = pcall(fn)
    disabled = disabled - 1
    if not ok then error(reason, 0) end
    im.PopStyleVar(1)
end
local function dim(alpha) return (alpha or 1) * (disabled > 0 and 0.45 or 1) end
ui.dim = dim -- прозрачность для своих рисунков внутри ui.disabled

-- Подсказка у курсора: tip проверяет, что мышь над последним элементом, hover показывает всегда.
function ui.tip(text) if raw.IsItemHovered() then ui.hover(text) end end
function ui.hover(text)
    im.PushStyleVarVec2(raw.StyleVar.WindowPadding, Vec2(10 * ui.S, 7 * ui.S))
    im.BeginTooltip()
    im.PushFont(ui.font.small.ptr)
    im.PushTextWrapPos(320 * ui.S)
    raw.TextUnformatted(text)
    im.PopTextWrapPos()
    im.PopFont()
    im.EndTooltip()
    im.PopStyleVar(1)
end

--------------------------------------------------------------- элементы в точке x, y

local HEIGHT = 28 -- высота полей и кнопок

function ui.switchAt(id, x, y, on)
    local S = ui.S
    local w, h = 32 * S, 18 * S
    local pressed, hovered = ui.zone(id, x, y, w, h)
    local key = raw.GetIDStr(id)
    local part = ui.anim(key, on and 1 or 0, 20)
    ui.box(x, y, w, h, theme.mix(theme.mix('surface', 'raised', ui.hot(key, hovered)), 'accent', part), dim())
    ui.frame(x, y, w, h, theme.mix('line', 'accent', part), dim())
    local knob = 14 * S
    ui.box(x + 2 * S + (w - knob - 4 * S) * part, y + 2 * S, knob, knob, theme.mix('text2', 'onaccent', part), dim(), 3)
    return pressed
end

function ui.sliderAt(id, x, y, w, value, low, high, step)
    local S = ui.S
    local h, knob = 20 * S, 12 * S
    local _, hovered, active = ui.zone(id, x, y, w, h)
    if active then ui.held = { id = id, y = y, h = h, frame = raw.GetFrameCount() } end -- какой ползунок сейчас тащат и где он
    if active and high > low then
        local part = U.clamp((raw.GetIO().MousePos.x - x - knob / 2) / (w - knob), 0, 1)
        step = step or 1
        value = U.clamp(floor((low + part * (high - low)) / step + 0.5) * step, low, high)
    end
    local key = raw.GetIDStr(id)
    local part = high > low and U.clamp((value - low) / (high - low), 0, 1) or 0
    part = ui.anim(key, part, active and 45 or 18) -- щёлкнули по дорожке: ручка доезжает
    local middle, at = y + h / 2, x + knob / 2 + (w - knob) * part
    ui.box(x, middle - 2 * S, w, 4 * S, 'line', dim(), 2)
    local from = x
    if low < 0 and high > 0 then from = x + knob / 2 + (w - knob) * (-low / (high - low)) end -- от нуля в обе стороны
    if at ~= from then ui.box(min(at, from), middle - 2 * S, math.abs(at - from), 4 * S, 'accent', dim(), 2) end
    local hot = ui.hot(key, hovered or active)
    if hot > 0 then ui.list():AddCircleFilled(Vec2(at, middle), (6 + 3 * hot) * S, c('accent', 0.18 * hot), 24) end
    ui.list():AddCircleFilled(Vec2(at, middle), knob / 2, c('accent', dim()), 24)
    return value, active
end

-- kind: nil обычная, 'main' акцентная, 'danger' красный текст, 'ghost' без рамки
function ui.buttonAt(id, x, y, w, text, kind, font)
    local S = ui.S
    local h = HEIGHT * S
    local tw, th = ui.measure(text, font)
    w = w or tw + 24 * S
    local pressed, hovered, active = ui.zone(id, x, y, w, h)
    local key, ink = raw.GetIDStr(id), 'text'
    local hot, down = ui.hot(key, hovered), ui.anim(key + 0.25, active and 1 or 0, 30) * S -- нажатая чуть меньше
    if kind == 'main' then
        ui.box(x + down, y + down, w - 2 * down, h - 2 * down, 'accent', dim(1 - 0.1 * hot - (active and 0.1 or 0)))
        ink = 'onaccent'
    else
        if kind ~= 'ghost' then
            ui.box(x + down, y + down, w - 2 * down, h - 2 * down, theme.mix('surface', 'raised', hot), dim())
            ui.frame(x + down, y + down, w - 2 * down, h - 2 * down, theme.mix('line', 'text3', hot), dim())
        end
        ink = kind == 'danger' and 'err' or kind == 'ghost' and theme.mix('text2', 'text', hot) or 'text'
    end
    ui.list():PushClipRect(Vec2(x, y), Vec2(x + w, y + h), true)
    ui.text(max(x + 4 * S, x + (w - tw) / 2), y + (h - th) / 2, text, ink, font, dim())
    ui.list():PopClipRect()
    return pressed, w
end

-- Квадратная кнопка со значком: up, down, left, right, close, plus, minus.
local ICONS = {
    up    = { { -1, 0.5, 0, -0.5 }, { 0, -0.5, 1, 0.5 } },
    down  = { { -1, -0.5, 0, 0.5 }, { 0, 0.5, 1, -0.5 } },
    left  = { { 0.5, -1, -0.5, 0 }, { -0.5, 0, 0.5, 1 } },
    right = { { -0.5, -1, 0.5, 0 }, { 0.5, 0, -0.5, 1 } },
    close = { { -0.8, -0.8, 0.8, 0.8 }, { -0.8, 0.8, 0.8, -0.8 } },
    plus  = { { -1, 0, 1, 0 }, { 0, -1, 0, 1 } },
    minus = { { -1, 0, 1, 0 } },
}
function ui.iconAt(id, x, y, icon, kind)
    local S = ui.S
    local size, r = HEIGHT * S, 4.5 * S
    local pressed, hovered, active = ui.zone(id, x, y, size, size)
    local key = raw.GetIDStr(id)
    local hot, down, ghost = ui.hot(key, hovered), ui.anim(key + 0.25, active and 1 or 0, 30) * S, kind == 'ghost'
    if not ghost or hot > 0 then
        local bx, by, side = x + down, y + down, size - 2 * down
        ui.box(bx, by, side, side, ghost and 'raised' or theme.mix('surface', 'raised', hot), dim(ghost and hot or 1))
        if not ghost then ui.frame(bx, by, side, side, theme.mix('line', 'text3', hot), dim()) end
    end
    local cx, cy, ink = floor(x + size / 2) + 0.5, floor(y + size / 2) + 0.5, ghost and theme.mix('text2', 'text', hot) or 'text'
    for _, l in ipairs(ICONS[icon]) do
        ui.line(cx + l[1] * r, cy + l[2] * r, cx + l[3] * r, cy + l[4] * r, ink, dim(), 1.4 * S)
    end
    return pressed
end

-- Ряд вариантов. items: { { id, name }, ... }
function ui.choiceAt(id, x, y, items, current, width)
    local S = ui.S
    local h, picked = HEIGHT * S, nil
    local sizes, total = {}, 0
    for i, item in ipairs(items) do
        sizes[i] = ui.measure(item[2], 'small') + 24 * S
        total = total + sizes[i]
    end
    if width then
        local extra = (width - total) / #items
        for i in ipairs(sizes) do sizes[i] = sizes[i] + extra end
        total = width
    end
    ui.box(x, y, total, h, 'bg', dim())
    local from, to = 0, nil
    for i, item in ipairs(items) do
        if item[1] == current then to = from + sizes[i] break end
        from = from + sizes[i]
    end
    if to then
        from, to = ui.travel(id, from, to)
        ui.box(x + from, y, to - from, h, 'surface', dim())
    end
    local at = x
    for i, item in ipairs(items) do
        local w, name = sizes[i], id .. i
        local pressed, hovered = ui.zone(name, at, y, w, h)
        local on = item[1] == current
        if i > 1 then ui.line(at, y, at, y + h, 'line', dim()) end
        local tw, th = ui.measure(item[2], 'small')
        ui.text(at + (w - tw) / 2, y + (h - th) / 2, item[2], theme.mix('text2', 'text', ui.hot(name, on or hovered)), 'small', dim())
        if pressed and not on then picked = item[1] end
        at = at + w
    end
    ui.frame(x, y, total, h, 'line', dim())
    if to then ui.list():AddRectFilled(Vec2(x + from, y + h - 2 * S), Vec2(x + to, y + h), c('accent', dim())) end
    return picked, total
end

-- Поле ввода. Возвращает новый текст или nil. options: hint, password, max, lines, chars, width
local buffers = {}
function ui.inputAt(id, x, y, w, value, options)
    options = options or {}
    local S = ui.S
    local size = options.max and options.max * 2 + 1 or 512
    local key = raw.GetIDStr(id)
    local box = buffers[key]
    if not box or box.size ~= size then
        box = { data = raw.new.char[size](), size = size }
        buffers[key] = box
    end
    value = tostring(value or '')
    if box.last ~= value and not box.active then
        raw.StrCopy(box.data, value)
        box.last = value
    end

    raw.SetCursorScreenPos(Vec2(x, y))
    local flags = 0
    if options.password then flags = flags + raw.InputTextFlags.Password end
    if options.digits then flags = flags + raw.InputTextFlags.CharsDecimal end
    if options.enter then flags = flags + raw.InputTextFlags.EnterReturnsTrue end
    if disabled > 0 then flags = flags + raw.InputTextFlags.ReadOnly end

    local font = ui.font[options.font or 'normal']
    im.PushFont(font.ptr)
    im.PushStyleColor(raw.Col.FrameBg, Vec4(theme.vec('surface', disabled > 0 and 0.4 or 1)))
    im.PushStyleColor(raw.Col.Border, Vec4(theme.vec(options.bad and 'err' or box.active and 'accent' or 'line')))
    im.PushStyleVarVec2(raw.StyleVar.FramePadding, Vec2(10 * S, floor((HEIGHT * S - font.size) / 2)))
    im.PushItemWidth(w)
    local entered
    if options.lines then
        entered = raw.InputTextMultiline(id, box.data, size, Vec2(w, options.lines * font.size + 14 * S), flags)
    elseif options.hint then
        entered = raw.InputTextWithHint(id, options.hint, box.data, size, flags)
    else
        entered = raw.InputText(id, box.data, size, flags)
    end
    local edited = raw.IsItemEdited()
    box.active = raw.IsItemActive()
    ui.itemDone = raw.IsItemDeactivatedAfterEdit()
    im.PopItemWidth()
    im.PopStyleVar(1)
    im.PopStyleColor(2)
    im.PopFont()

    if edited then
        box.last = ffi.string(box.data)
        return box.last, entered
    end
    return nil, options.enter and entered or false
end

-- Список и палитра проявляются за 0.14 сек и чуть съезжают на место.
local unfolded = {}
local function unfold(key, fn)
    local part, before = ui.lively() and ui.ease((os.clock() - (unfolded[key] or 0)) / 0.14) or 1, theme.alpha
    theme.alpha = before * part
    im.PushStyleVarFloat(raw.StyleVar.Alpha, max(theme.alpha, 0.05))
    fn(part)
    im.PopStyleVar(1)
    theme.alpha = before
end

-- Выпадающий список. items: { { id, name }, ... }
function ui.selectAt(id, x, y, w, items, current)
    local S = ui.S
    local h, name, picked = HEIGHT * S, '', nil
    for _, item in ipairs(items) do if item[1] == current then name = item[2] end end
    local pressed, hovered = ui.zone(id, x, y, w, h)
    local key = raw.GetIDStr(id)
    local hot = ui.hot(key, hovered)
    ui.box(x, y, w, h, theme.mix('surface', 'raised', hot), dim())
    ui.frame(x, y, w, h, theme.mix('line', 'text3', hot), dim())
    local _, th = ui.measure('А')
    ui.list():PushClipRect(Vec2(x, y), Vec2(x + w - 24 * S, y + h), true)
    ui.text(x + 10 * S, y + (h - th) / 2, name ~= '' and name or 'Не выбрано', name ~= '' and 'text' or 'text3', nil, dim())
    ui.list():PopClipRect()
    local cx, cy = x + w - 14 * S, y + h / 2
    local list = id .. 'list'
    local up = 2 * S * (1 - 2 * ui.anim(key + 0.25, raw.IsPopupOpen(list) and 1 or 0, 18)) -- стрелка переворачивается
    ui.line(cx - 4 * S, cy - up, cx, cy + up, 'text2', dim(), 1.5)
    ui.line(cx, cy + up, cx + 4 * S, cy - up, 'text2', dim(), 1.5)
    if pressed then raw.OpenPopup(list) unfolded[key] = os.clock() end
    if not raw.IsPopupOpen(list) then return end

    unfold(key, function(part)
        raw.SetNextWindowPos(Vec2(x, floor(y + h + (4 - 6 * (1 - part)) * S)))
        raw.SetNextWindowSizeConstraints(Vec2(w, 0), Vec2(max(w, 420 * S), 280 * S))
        im.PushStyleVarVec2(raw.StyleVar.WindowPadding, Vec2(4 * S, 4 * S))
        im.PushStyleVarVec2(raw.StyleVar.ItemSpacing, Vec2(0, 0))
        if im.BeginPopup(list) then
            if #items == 0 then ui.note('Пусто') end
            for i, item in ipairs(items) do
                local p, name = raw.GetCursorScreenPos(), 'item' .. i
                local wide = max(raw.GetContentRegionAvail().x, ui.measure(item[2]) + 20 * S)
                local hit, over = ui.zone(name, p.x, p.y, wide, 26 * S)
                local lit = ui.hot(name, over)
                if lit > 0 then ui.box(p.x, p.y, wide, 26 * S, 'raised', lit, 3) end
                ui.text(p.x + 8 * S, p.y + (26 * S - th) / 2, item[2], item[1] == current and 'accent' or 'text')
                if hit then
                    picked = item[1]
                    raw.CloseCurrentPopup()
                end
            end
            im.EndPopup()
        end
        im.PopStyleVar(2)
    end)
    return picked
end

-- Квадрат цвета с выбором по щелчку. Вернёт новый цвет 'RRGGBB' или nil.
local picking = ffi.new('float[3]')
function ui.colorAt(id, x, y, size, hex)
    local S, picked = ui.S, nil
    local rgb = tonumber(hex, 16) or 0xFFFFFF
    local pressed, hovered = ui.zone(id, x, y, size, size)
    ui.box(x, y, size, size, rgb, dim())
    local key = raw.GetIDStr(id)
    ui.frame(x, y, size, size, theme.mix('line', 'text', ui.hot(key, hovered)), dim())
    if pressed then
        local r, g, b = theme.parts(rgb)
        picking[0], picking[1], picking[2] = r / 255, g / 255, b / 255
        raw.OpenPopup(id .. 'picker')
        unfolded[key] = os.clock()
    end
    if not raw.IsPopupOpen(id .. 'picker') then return end
    unfold(key, function()
        im.PushStyleVarVec2(raw.StyleVar.WindowPadding, Vec2(10 * S, 10 * S))
        if im.BeginPopup(id .. 'picker') then
            local F = raw.ColorEditFlags
            im.PushItemWidth(200 * S)
            if raw.ColorPicker3('##color', picking, F.NoSidePreview + F.NoSmallPreview + F.DisplayHex) then
                picked = ('%02X%02X%02X'):format(picking[0] * 255 + 0.5, picking[1] * 255 + 0.5, picking[2] * 255 + 0.5)
            end
            im.PopItemWidth()
            im.EndPopup()
        end
        im.PopStyleVar(1)
    end)
    return picked
end

------------------------------------------------------------------ строки на всю ширину

local function place()
    local p = raw.GetCursorScreenPos()
    return p.x, p.y, ui.width or raw.GetContentRegionAvail().x
end

-- Закончить строку высотой h: курсор ниже, отступов между строками нет.
local function finish(x, y, w, h)
    raw.SetCursorScreenPos(Vec2(x, y))
    raw.Dummy(Vec2(w, max(h, 1)))
    raw.SetCursorScreenPos(Vec2(x, y + h))
end
ui.place, ui.finish = place, finish

function ui.gap(h)
    local x, y, w = place()
    finish(x, y, w, (h or 8) * ui.S)
end

-- Строка настройки: подпись слева, под ней пояснение, справа элемент шириной controlW.
-- control(x, y, w) рисует элемент, y уже выровнен по середине.
-- ui.sift: идёт поиск, на экран попадают только подходящие строки, см. nav.lua. ui.mark: строку открыли из поиска.
local section
function ui.row(label, hint, controlW, controlH, control, labelColor, hintColor)
    local S, sift = ui.S, ui.sift
    if sift then
        if not sift.wants(label, hint, section) then return end
        ui.sift = nil
        sift.enter(label)
        ui.marked = sift.words
        ui.row(label, hint, controlW, controlH, control, labelColor, hintColor)
        ui.marked = nil
        sift.leave(label)
        ui.sift = sift
        return
    end
    local x, y, w = place()
    local room = w - (controlW > 0 and controlW + 16 * S or 0)
    local _, lineH = ui.measure('А')
    local hintH = 0
    if hint and hint ~= '' then local _, hh = ui.measure(hint, 'small', room); hintH = hh end
    local textH = lineH + hintH
    local h = max(44 * S, textH + 14 * S, controlH + 12 * S)
    local mark = ui.mark
    if mark and mark.label == label then
        if mark.fresh then
            mark.fresh, mark.at = nil, os.clock()
            raw.SetScrollFromPosY(y + h / 2 - raw.GetWindowPos().y, 0.3)
        end
        local left = 1 - (os.clock() - mark.at) / 1.8
        if left <= 0 then ui.mark = nil else ui.box(x - 8 * S, y + 1, w + 16 * S, h - 1, 'accent', 0.16 * min(left * 2, 1), 5) end
    end
    if raw.IsRectVisibleVec2(Vec2(x, y), Vec2(x + w, y + h)) then
        if raw.GetCursorPosY() > 20 * S then ui.line(x, y, x + w, y, 'line') end -- у первой строки линия уже есть, под шапкой
        local top = y + (h - textH) / 2
        if ui.marked then ui.glow(x, top, lineH, label, ui.marked) end
        ui.text(x, top, label, labelColor or 'text', nil, dim())
        if G.fresh and G.fresh.row == label then ui.pill('новое', x + ui.measure(label) + 8 * S, top + lineH / 2) end
        if hintH > 0 then ui.text(x, top + lineH, hint, hintColor or 'text2', 'small', dim(), room) end
    end
    if control then control(x + w - controlW, y + (h - controlH) / 2, controlW) end
    finish(x, y, w, h)
end

-- Метка «новое» или число: x левый край, y середина. Без x только ширина.
function ui.pill(text, x, y)
    local S = ui.S
    local tw, th = ui.measure(text, 'small')
    local w = max(floor(tw + 12 * S), floor(th))
    if x then
        ui.box(x, y - th / 2, w, th, 'accent', dim(), 9)
        ui.text(x + (w - tw) / 2, y - th / 2, text, 'onaccent', 'small', dim())
    end
    return w
end

-- Подсветить в подписи то, что искали.
function ui.glow(x, y, h, label, words)
    local low = U.lower(label):gsub('ё', 'е')
    for _, one in ipairs(words) do
        for _, word in ipairs(one) do
            local from, to = low:find(word, 1, true)
            if from then
                ui.box(x + ui.measure(label:sub(1, from - 1)) - 1.5 * ui.S, y, ui.measure(label:sub(from, to)) + 3 * ui.S, h, 'accent', 0.2, 3)
                break
            end
        end
    end
end

function ui.section(title)
    section = title
    local S = ui.S
    local x, y, w = place()
    ui.text(x, y + 16 * S, title, 'text2', 'caption')
    finish(x, y, w, 42 * S)
end

-- Пояснение серым на всю ширину. Возвращает высоту.
function ui.note(text, color, font)
    local x, y, w = place()
    local _, h = ui.measure(text, font or 'small', w)
    ui.text(x, y, text, color or 'text2', font or 'small', nil, w)
    finish(x, y, w, h + 6 * ui.S)
    return h
end

-- Карточка с цветной полосой слева: важное сообщение прямо в меню. Ответ: нажали ли кнопку и навели ли на неё.
function ui.card(text, color, button)
    local S = ui.S
    local x, y, w = place()
    local bw = button and ui.measure(button) + 24 * S or 0
    local room = w - 28 * S - (button and bw + 12 * S or 0)
    local _, th = ui.measure(text, 'small', room)
    local h = max(th + 20 * S, button and 44 * S or 0)
    ui.box(x, y, w, h, 'surface')
    ui.list():AddRectFilled(Vec2(x, y), Vec2(x + 2 * S, y + h), c(color or 'warn'))
    ui.text(x + 14 * S, y + (h - th) / 2, text, 'text', 'small', nil, room)
    local pressed, hovered = false, false
    if button then
        pressed = ui.buttonAt('card' .. text, x + w - bw - 8 * S, y + (h - HEIGHT * S) / 2, bw, button)
        hovered = raw.IsItemHovered()
    end
    finish(x, y, w, h + 8 * S)
    return pressed, hovered
end

local function changed() G.store.save() return true end

-- Ниже: элемент сразу читает и меняет поле таблицы настроек. true, если поменялось.

function ui.bool(label, hint, t, key)
    local result = false
    ui.row(label, hint, 32 * ui.S, 18 * ui.S, function(x, y)
        if ui.switchAt('##' .. label .. key, x, y, t[key]) then
            t[key] = not t[key]
            result = changed()
        end
    end)
    return result
end

function ui.choice(label, hint, items, t, key)
    local width = 0
    for _, item in ipairs(items) do width = width + ui.measure(item[2], 'small') + 24 * ui.S end
    local result = false
    ui.row(label, hint, width, HEIGHT * ui.S, function(x, y)
        local picked = ui.choiceAt('##' .. label .. key, x, y, items, t[key])
        if picked ~= nil then
            t[key] = picked
            result = changed()
        end
    end)
    return result
end

-- format: функция или строка для значения справа ('%d%%')
function ui.slide(label, hint, t, key, low, high, step, format, width)
    local S = ui.S
    local result = false
    local track, valueW = (width or 268) * S, 64 * S
    ui.row(label, hint, track + valueW, 20 * S, function(x, y)
        local value = ui.sliderAt('##' .. label .. key, x, y, track, t[key], low, high, step)
        if value ~= t[key] then
            t[key] = value
            result = changed()
        end
        local text = type(format) == 'function' and format(value) or (format or '%d'):format(value)
        local font = text:find('[А-Яа-я]') and 'small' or 'mono'
        local tw, th = ui.measure(text, font)
        ui.text(x + track + valueW - tw, y + (20 * S - th) / 2, text, 'text', font, dim())
    end)
    return result
end

-- Счётчик «минус, значение, плюс».
function ui.stepper(label, hint, t, key, low, high, step, format)
    local S = ui.S
    local result = false
    ui.row(label, hint, 132 * S, HEIGHT * S, function(x, y)
        step = step or 1
        local value = t[key]
        if ui.iconAt('##minus' .. label, x, y, 'minus') then value = value - step end
        if ui.iconAt('##plus' .. label, x + 104 * S, y, 'plus') then value = value + step end
        value = U.clamp(value, low, high)
        if value ~= t[key] then
            t[key] = value
            result = changed()
        end
        local text = type(format) == 'function' and format(value) or (format or '%d'):format(value)
        local font = text:find('[А-Яа-я]') and 'small' or 'mono'
        local tw, th = ui.measure(text, font)
        ui.text(x + (132 * S - tw) / 2, y + (28 * S - th) / 2, text, 'text', font, dim())
    end)
    return result
end

function ui.field(label, hint, t, key, options)
    options = options or {}
    local S = ui.S
    local result = false
    ui.row(label, hint, (options.width or 268) * S, HEIGHT * S, function(x, y, w)
        local text = ui.inputAt('##' .. label .. key, x, y, w, t[key], options)
        if text then
            if options.digits then
                local number = tonumber((text:gsub('%D', '')))
                if number then t[key] = U.clamp(number, options.low or 0, options.high or 2147483647) end
            else
                t[key] = options.trim and U.trim(text) or text
            end
            result = changed()
        end
    end)
    return result
end

function ui.select(label, hint, items, t, key, width)
    local S = ui.S
    local result = false
    ui.row(label, hint, (width or 268) * S, HEIGHT * S, function(x, y, w)
        local picked = ui.selectAt('##' .. label .. key, x, y, w, items, t[key])
        if picked ~= nil then
            t[key] = picked
            result = changed()
        end
    end)
    return result
end

-- Строка с кнопкой справа.
function ui.action(label, hint, button, kind)
    if ui.sift and kind == 'danger' then return end -- из поиска такое не нажимают: там не видно, к чему оно относится
    local result = false
    local w = ui.measure(button) + 24 * ui.S
    ui.row(label, hint, w, HEIGHT * ui.S, function(x, y)
        result = ui.buttonAt('##' .. label .. button, x, y, w, button, kind)
    end)
    return result
end

function ui.value(label, hint, text, color, font)
    local tw, th = ui.measure(text, font)
    ui.row(label, hint, tw, th, function(x, y) ui.text(x, y, text, color or 'text', font) end)
end

-- Кнопки в ряд слева. items: { { text, kind }, ... }, вернёт номер нажатой.
function ui.buttons(id, items)
    local x, y, w = place()
    local at, pressed = x, nil
    for i, item in ipairs(items) do
        local bw = ui.measure(item[1]) + 24 * ui.S
        if at > x and at + bw > x + w then at, y = x, y + (HEIGHT + 8) * ui.S end
        if ui.buttonAt('##' .. id .. i, at, y, bw, item[1], item[2]) then pressed = i end
        at = at + bw + 8 * ui.S
    end
    finish(x, y, w, (HEIGHT + 8) * ui.S)
    return pressed
end

function ui.swatches(label, hint, items, current)
    local S = ui.S
    local picked
    local width = #items * 28 * S - 8 * S
    ui.row(label, hint, width, 20 * S, function(x, y)
        for i, item in ipairs(items) do
            local cx, cy = x + 10 * S + (i - 1) * 28 * S, y + 10 * S
            local name = '##swatch' .. label .. i
            local pressed, hovered = ui.zone(name, cx - 12 * S, cy - 12 * S, 24 * S, 24 * S)
            ui.tip(item.name)
            ui.list():AddCircleFilled(Vec2(cx, cy), 10 * S, c(item.rgb, dim()), 32)
            local key = raw.GetIDStr(name)
            local on, hot = ui.anim(key, item.id == current and 1 or 0, 18), ui.hot(key, hovered)
            if on > 0 then
                ui.list():AddCircle(Vec2(cx, cy), (10 + 3 * on) * S, c(item.rgb, on), 32, 2 * S)
            elseif hot > 0 then
                ui.list():AddCircle(Vec2(cx, cy), (11 + 2 * hot) * S, c('text3', hot), 32, 1.5 * S)
            end
            if pressed then picked = item.id end
        end
    end)
    return picked
end

-- Назначение клавиши: нажал и набрал новую комбинацию.
function ui.hotkey(id)
    local hk = G.hotkeys
    local item = hk.byId[id]
    if not item then return end
    local S = ui.S
    local other = hk.conflict(id)
    local waiting = hk.capture == id
    ui.row(item.title, other and 'Та же кнопка у функции «' .. other .. '»' or item.hint, 180 * S, HEIGHT * S, function(x, y, w)
        local pressed, hovered = ui.zone('##hk' .. id, x, y, w, HEIGHT * S)
        local hot = ui.hot('##hk' .. id, hovered)
        ui.box(x, y, w, HEIGHT * S, theme.mix('surface', 'raised', hot))
        ui.frame(x, y, w, HEIGHT * S, waiting and 'accent' or other and 'warn' or theme.mix('line', 'text3', hot),
            waiting and ui.lively() and 0.65 + 0.35 * math.sin(os.clock() * 6) or 1) -- ждёт кнопку: рамка дышит
        local text = waiting and 'Нажми кнопку…' or hk.text(id)
        local font = waiting and 'small' or 'mono'
        local tw, th = ui.measure(text, font)
        ui.text(x + (w - tw) / 2, y + (HEIGHT * S - th) / 2, text, waiting and 'accent' or text == 'Нет' and 'text3' or 'text', font)
        ui.tip('Нажми и набери новую комбинацию.\nEsc: оставить как было, Backspace: убрать.')
        if pressed then hk.capture = not waiting and id or nil end
    end)
end

-- Несколько колонок рядом. columns: { { ширина, функция }, ... }, курсор встанет под самой высокой.
function ui.columns(gap, columns)
    local x, y, w = place()
    local at, bottom, before = x, y, ui.width
    for _, column in ipairs(columns) do
        raw.SetCursorScreenPos(Vec2(at, y))
        ui.width = column[1]
        column[2](column[1])
        bottom = max(bottom, raw.GetCursorScreenPos().y)
        at = at + column[1] + gap
    end
    ui.width = before
    finish(x, y, w, bottom - y)
end

-- Колесо крутит страницу плавно: оно задаёт место, а страница к нему доезжает. Шаг тот же, что у ImGui.
local rolls = {}
local function roll(key)
    local one, io = rolls[key], raw.GetIO()
    if not one then one = {} rolls[key] = one end
    local now, most = raw.GetScrollY(), raw.GetScrollMaxY()
    if one.last and math.abs(now - one.last) > 1.5 then one.to = nil end -- потянули за полосу сбоку
    if io.MouseWheel ~= 0 and most > 0 and not io.KeyCtrl and raw.IsWindowHovered(raw.HoveredFlags.AllowWhenBlockedByActiveItem) then
        one.to = U.clamp(floor((one.to or now) - io.MouseWheel * floor(min(5 * raw.GetFontSize(), raw.GetWindowHeight() * 0.67)) + 0.5), 0, most)
    end
    one.last = nil
    if not one.to then return end
    local left = min(one.to, most) - now
    local step = left * soft(20)
    if math.abs(step) < 1 then step = math.abs(left) <= 1 and left or left > 0 and 1 or -1 end
    one.last = floor(now + step + 0.5)
    raw.SetScrollY(one.last)
    if math.abs(left - step) < 0.5 then one.to = nil end
end

local scaled = {} -- область -> размер, при котором её рисовали
-- Область с прокруткой на всю высоту, кроме нижних bottom пикселей.
ui.PAD = 16
ui.shift = 0 -- новая страница подъезжает сбоку, см. menu.lua
function ui.scroll(id, bottom, fn, height)
    if ui.sift then return fn() end
    local S, before, shift = ui.S, ui.width, ui.shift
    local x, y = place()
    local flags = raw.WindowFlags.AlwaysUseWindowPadding
    if ui.lively() then flags = flags + raw.WindowFlags.NoScrollWithMouse end
    if ui.leaving then flags = flags + raw.WindowFlags.NoInputs end -- меню уже закрыли, оно только гаснет
    local key = raw.GetIDStr(id)
    im.PushStyleVarVec2(raw.StyleVar.WindowPadding, Vec2(ui.PAD * S, 0))
    im.BeginChild(id, Vec2(before or 0, height or -(bottom or 0) * S), false, flags)
    im.PopStyleVar(1)
    if scaled[key] and scaled[key] ~= S then -- меню стало другого размера: на экране остаётся то же место страницы
        raw.SetScrollY(raw.GetScrollY() * S / scaled[key])
        rolls[key] = nil
    elseif ui.lively() then roll(key) end
    scaled[key] = S
    ui.width = raw.GetWindowWidth() - 2 * ui.PAD * S -- полоса прокрутки живёт в правом поле
    if shift ~= 0 then
        raw.SetCursorPosX(raw.GetCursorPosX() + shift)
        ui.shift = 0
    end
    fn()
    ui.width = before
    im.EndChild()
    raw.SetCursorScreenPos(Vec2(x, y + raw.GetItemRectSize().y))
end

return ui
