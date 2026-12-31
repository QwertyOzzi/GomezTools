-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Картинка в памяти: прямоугольники, контуры и текст рисует сама Windows (GDI+), на выходе байты PNG.
-- Экрана и видеокарты не касается. Загружается, только когда понадобилась: G.load('core/picture').
--   local pic = picture.new(ширина, высота, увеличение, фон) размеры в своих единицах, увеличение даёт пиксели
--   pic.box(x, y, w, h, цвет, скругление) pic.text(...) pic.shape(...)
--   local bytes = pic.png()
--   pic.free()                                               обязательно, и после ошибки тоже
local G = ...
local win = G.win
local ffi = require 'ffi'

ffi.cdef [[
    typedef struct { unsigned int version; void* debug; int noThread, noCodecs; } gt_drawStart;
    typedef struct { float x, y, w, h; } gt_drawBox;
    int __stdcall gt_drawOpen(size_t* token, const gt_drawStart* input, void* output) __asm__("GdiplusStartup");
    int __stdcall gt_drawBitmap(int w, int h, int stride, int format, void* bytes, void** bitmap) __asm__("GdipCreateBitmapFromScan0");
    int __stdcall gt_drawOn(void* image, void** canvas) __asm__("GdipGetImageGraphicsContext");
    int __stdcall gt_drawSmooth(void* canvas, int mode) __asm__("GdipSetSmoothingMode");
    int __stdcall gt_drawLetters(void* canvas, int mode) __asm__("GdipSetTextRenderingHint");
    int __stdcall gt_drawHalf(void* canvas, int mode) __asm__("GdipSetPixelOffsetMode");
    int __stdcall gt_drawScale(void* canvas, float x, float y, int order) __asm__("GdipScaleWorldTransform");
    int __stdcall gt_drawClear(void* canvas, unsigned int color) __asm__("GdipGraphicsClear");
    int __stdcall gt_drawBrush(unsigned int color, void** brush) __asm__("GdipCreateSolidFill");
    int __stdcall gt_dropBrush(void* brush) __asm__("GdipDeleteBrush");
    int __stdcall gt_drawPath(int fill, void** path) __asm__("GdipCreatePath");
    int __stdcall gt_dropPath(void* path) __asm__("GdipDeletePath");
    int __stdcall gt_pathArc(void* path, float x, float y, float w, float h, float from, float sweep) __asm__("GdipAddPathArc");
    int __stdcall gt_pathLine(void* path, float x1, float y1, float x2, float y2) __asm__("GdipAddPathLine");
    int __stdcall gt_pathClose(void* path) __asm__("GdipClosePathFigure");
    int __stdcall gt_fillPath(void* canvas, void* brush, void* path) __asm__("GdipFillPath");
    int __stdcall gt_fillBox(void* canvas, void* brush, float x, float y, float w, float h) __asm__("GdipFillRectangle");
    int __stdcall gt_drawFamily(const unsigned short* name, void* list, void** family) __asm__("GdipCreateFontFamilyFromName");
    int __stdcall gt_dropFamily(void* family) __asm__("GdipDeleteFontFamily");
    int __stdcall gt_drawFont(void* family, float size, int style, int unit, void** font) __asm__("GdipCreateFont");
    int __stdcall gt_dropFont(void* font) __asm__("GdipDeleteFont");
    int __stdcall gt_drawPlain(void** format) __asm__("GdipStringFormatGetGenericTypographic");
    int __stdcall gt_drawCopy(void* format, void** copy) __asm__("GdipCloneStringFormat");
    int __stdcall gt_dropFormat(void* format) __asm__("GdipDeleteStringFormat");
    int __stdcall gt_formatFlags(void* format, int flags) __asm__("GdipSetStringFormatFlags");
    int __stdcall gt_formatAlign(void* format, int align) __asm__("GdipSetStringFormatAlign");
    int __stdcall gt_formatTrim(void* format, int trim) __asm__("GdipSetStringFormatTrimming");
    int __stdcall gt_drawText(void* canvas, const unsigned short* text, int length, void* font, const gt_drawBox* box, void* format, void* brush) __asm__("GdipDrawString");
    int __stdcall gt_textSize(void* canvas, const unsigned short* text, int length, void* font, const gt_drawBox* box, void* format,
        gt_drawBox* size, int* letters, int* lines) __asm__("GdipMeasureString");
    int __stdcall gt_drawSave(void* image, void* stream, const gt_guid* kind, void* options) __asm__("GdipSaveImageToStream");
    int __stdcall gt_dropImage(void* image) __asm__("GdipDisposeImage");
    int __stdcall gt_dropCanvas(void* canvas) __asm__("GdipDeleteGraphics");

    long __stdcall gt_streamNew(void* memory, int own, void** stream) __asm__("CreateStreamOnHGlobal");
    long __stdcall gt_streamMemory(void* stream, void** memory) __asm__("GetHGlobalFromStream");
    size_t __stdcall gt_memorySize(void* memory) __asm__("GlobalSize");
    void* __stdcall gt_memoryLock(void* memory) __asm__("GlobalLock");
    int __stdcall gt_memoryUnlock(void* memory) __asm__("GlobalUnlock");
    void* __stdcall gt_drawKeep(const char* name) __asm__("LoadLibraryA");
    typedef unsigned long (__stdcall *gt_release)(void* object);
]]

local picture = {}

local FORMAT = 0x21808 -- 24 бита на точку: прозрачность не нужна, а памяти на четверть меньше
local PNG = ffi.new('gt_guid', { 0x557CF406, 0x1A04, 0x11D3, { 0x9A, 0x73, 0x00, 0x00, 0xF8, 0x1E, 0xF3, 0x2E } })
local ALIGN = { left = 0, center = 1, right = 2 }
-- Первый шрифт, который есть в Windows. Полужирного отдельным шрифтом в старых нет: тогда обычный жирным.
local FONTS = {
    plain = { { 'Segoe UI', 0 }, { 'Tahoma', 0 }, { 'Arial', 0 } },
    bold  = { { 'Segoe UI Semibold', 0 }, { 'Segoe UI', 1 }, { 'Tahoma', 1 }, { 'Arial', 1 } },
}

local gdi, ole
local function check(status, what) if status ~= 0 then error(('картинка: %s, код %d'):format(what, tonumber(status)), 3) end end

-- Один раз на запуск. Библиотеку не отпускаем: её поток может пережить перезагрузку скрипта.
local function open()
    if gdi then return end
    local library = ffi.load('gdiplus')
    win.kernel.gt_drawKeep('gdiplus.dll')
    ole = ffi.load('ole32')
    check(library.gt_drawOpen(ffi.new('size_t[1]'), ffi.new('gt_drawStart', { 1, nil, 0, 0 }), nil), 'GDI+ не запустился')
    gdi = library
end

local function paint(color, alpha) return math.floor((alpha or 1) * 255 + 0.5) * 16777216 + color end

function picture.new(w, h, scale, back)
    open()
    local pic, trash = { w = w, h = h }, {}
    local slot = ffi.new('void*[1]')
    local function made(status, what, drop) -- новая вещь GDI+: запомнить, чем её потом отпустить
        check(status, what)
        local thing = slot[0]
        trash[#trash + 1] = function() drop(thing) end
        return thing
    end

    function pic.free()
        for i = #trash, 1, -1 do trash[i]() trash[i] = nil end
    end

    local image, canvas
    local ok, why = pcall(function()
        check(gdi.gt_drawBitmap(math.floor(w * scale + 0.5), math.floor(h * scale + 0.5), 0, FORMAT, nil, slot), 'нет памяти под картинку')
        image = ffi.gc(slot[0], gdi.gt_dropImage) -- это мегабайты: блок выключили посреди рисования, и их заберёт мусорщик
        trash[1] = function() gdi.gt_dropImage(ffi.gc(image, nil)) end
        canvas = made(gdi.gt_drawOn(image, slot), 'нет холста', gdi.gt_dropCanvas)
        gdi.gt_drawSmooth(canvas, 4)
        gdi.gt_drawLetters(canvas, 4)
        gdi.gt_drawHalf(canvas, 4) -- края ровно по точкам
        gdi.gt_drawClear(canvas, paint(back))
        check(gdi.gt_drawScale(canvas, scale, scale, 0), 'масштаб')
    end)
    if not ok then pic.free() error(why, 0) end

    local brushes = {}
    local function brush(color, alpha)
        local key = paint(color, alpha)
        brushes[key] = brushes[key] or made(gdi.gt_drawBrush(key, slot), 'кисть', gdi.gt_dropBrush)
        return brushes[key]
    end

    -- corners: скругление каждого угла по кругу от левого верхнего, или одно число на все
    function pic.box(x, y, bw, bh, color, corners, alpha)
        if bw <= 0 or bh <= 0 then return end
        if not corners or corners == 0 then return check(gdi.gt_fillBox(canvas, brush(color, alpha), x, y, bw, bh), 'прямоугольник') end
        local r = type(corners) == 'table' and corners or { corners, corners, corners, corners }
        local most = math.min(bw, bh) / 2
        local path = slot
        check(gdi.gt_drawPath(0, path), 'контур')
        path = slot[0]
        for i, at in ipairs { { x, y, 0, 0, 180 }, { x + bw, y, -1, 0, 270 }, { x + bw, y + bh, -1, -1, 0 }, { x, y + bh, 0, -1, 90 } } do
            local d = math.min(r[i], most) * 2
            if d > 0 then gdi.gt_pathArc(path, at[1] + at[3] * d, at[2] + at[4] * d, d, d, at[5], 90)
            else gdi.gt_pathLine(path, at[1], at[2], at[1], at[2]) end
        end
        gdi.gt_pathClose(path)
        local status = gdi.gt_fillPath(canvas, brush(color, alpha), path)
        gdi.gt_dropPath(path)
        check(status, 'фигура')
    end

    -- Фигура из шагов { 'line', x1, y1, x2, y2 } и { 'arc', центр x, y, радиус, откуда, на сколько градусов }. zoom: во сколько раз уменьшить
    function pic.shape(x, y, zoom, steps, color)
        check(gdi.gt_drawPath(0, slot), 'контур')
        local path = slot[0]
        for _, s in ipairs(steps) do
            if s[1] == 'line' then gdi.gt_pathLine(path, x + s[2] * zoom, y + s[3] * zoom, x + s[4] * zoom, y + s[5] * zoom)
            else
                local r = s[4] * zoom
                gdi.gt_pathArc(path, x + s[2] * zoom - r, y + s[3] * zoom - r, r * 2, r * 2, s[5], s[6])
            end
        end
        gdi.gt_pathClose(path)
        local status = gdi.gt_fillPath(canvas, brush(color), path)
        gdi.gt_dropPath(path)
        check(status, 'фигура')
    end

    local fonts, formats = {}, {}
    local function font(size, weight)
        local key = weight .. size
        if fonts[key] then return fonts[key] end
        for _, one in ipairs(FONTS[weight]) do
            if gdi.gt_drawFamily((win.wide(one[1])), nil, slot) == 0 then
                local family = slot[0]
                local status = gdi.gt_drawFont(family, size, one[2], 2, slot)
                gdi.gt_dropFamily(family)
                if status == 0 then fonts[key] = made(0, nil, gdi.gt_dropFont) return fonts[key] end
            end
        end
        error('картинка: нет ни одного шрифта', 0)
    end
    local function format(align)
        if formats[align] then return formats[align] end
        check(gdi.gt_drawPlain(slot), 'вид текста')
        local copy = made(gdi.gt_drawCopy(slot[0], slot), 'вид текста', gdi.gt_dropFormat)
        gdi.gt_formatFlags(copy, 0x1000 + 0x0800 + 0x4000) -- одна строка, пробелы в конце считаем, за край рамки можно
        gdi.gt_formatTrim(copy, 3)                         -- не влезло: многоточие
        gdi.gt_formatAlign(copy, ALIGN[align])
        formats[align] = copy
        return copy
    end

    local box, size = ffi.new('gt_drawBox'), ffi.new('gt_drawBox')
    function pic.measure(text, points, weight) -- ширина строки
        local wide, length = win.wide(text)
        box.x, box.y, box.w, box.h = 0, 0, 10000, 1000
        check(gdi.gt_textSize(canvas, wide, length, font(points, weight or 'plain'), box, format('left'), size, nil, nil), 'ширина текста')
        return size.w
    end

    -- y: верх строки. width: сколько места, вправо от x при любом align
    function pic.text(x, y, width, text, points, color, weight, align)
        local wide, length = win.wide(text)
        if length == 0 then return end
        box.x, box.y, box.w, box.h = x, y, width, points * 1.6
        check(gdi.gt_drawText(canvas, wide, length, font(points, weight or 'plain'), box, format(align or 'left'), brush(color)), 'текст')
    end

    function pic.png()
        if ole.gt_streamNew(nil, 1, slot) ~= 0 then error('картинка: нет памяти под файл', 0) end
        local stream = slot[0]
        local status, bytes = gdi.gt_drawSave(image, stream, PNG, nil), nil
        if status == 0 and ole.gt_streamMemory(stream, slot) == 0 then
            local memory = slot[0]
            local from = win.kernel.gt_memoryLock(memory)
            if from ~= nil then
                bytes = ffi.string(from, win.kernel.gt_memorySize(memory))
                win.kernel.gt_memoryUnlock(memory)
            end
        end
        ffi.cast('gt_release**', stream)[0][2](stream)
        if not bytes then error(('картинка: не сохранилась, код %d'):format(status), 0) end
        -- память под файл Windows даёт с запасом, хвост после конца PNG отрезаем
        local _, last = bytes:find('IEND\174B`\130', 1, true)
        return last and bytes:sub(1, last) or bytes
    end

    return pic
end

return picture
