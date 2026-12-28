-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Рисование «Космоса», «Зимы» и «Сакуры» видеокартой игры: Direct3D 9 напрямую, без браузера и без mimgui.
-- Картинки, готовые шейдеры и цифры лежат в cosmo.bin, winter.bin и sakura.bin, исходники шейдеров рядом, в *_shaders.txt.
-- Что и где рисовать, решают cosmo_scene.lua, winter_scene.lua и sakura_scene.lua, здесь только доставка на видеокарту: загрузить, собрать
-- вершины, отдать, вернуть всё как было. kit говорит, с чем работать:
--   file имя файла, more ещё один, общий для нескольких видов, order картинки по порядку register(s0), s1 и дальше, round какие повторяются по кругу,
--   flakes сколько вещей в общем рое (их места считает шейдер FLY)
local G, kit = ...
local U = G.util
local ffi = require 'ffi'

local draw = { ready = false } -- ready: картинки и шейдеры уже у видеокарты

local d3d = G.load('hud/d3d')
local DEVICE, method, release, box, taken = d3d.DEVICE, d3d.method, d3d.release, d3d.box, d3d.taken
local APPLY, ABOUT, LOCK, UNLOCK, BIND = d3d.APPLY, d3d.ABOUT, d3d.LOCK, d3d.UNLOCK, d3d.BIND

------------------------------------------------------------------- загрузка

local FORMATS = { DXT1 = 0x31545844, DXT5 = 0x35545844, A8 = 21, X8 = 22, A8L8 = 51 }
local BLOCK = { DXT1 = 8, DXT5 = 16 }        -- байт на квадрат 4x4
local POINT = { A8 = 4, X8 = 4, A8L8 = 2 }           -- байт на точку
local MANAGED, DEFAULT, DYNAMIC = 1, 0, 0x200

local ORDER, ROUND = kit.order, kit.round
local VERTEX = { VS = true, FLY = true, SHOTV = true } -- эти шейдеры для вершин, остальные для точек
local set -- всё, что лежит на видеокарте: { device, textures, shaders, layout, fragile, swarm, swarmLayout }
local left -- что ещё загрузить: шаги по порядку, по одному на кадр

function draw.free()
    if left then left.close() end
    left, draw.ready = nil, false
    if not set then return end
    for _, object in pairs(set.textures) do release(object) end
    for _, object in pairs(set.shaders) do release(object) end
    release(set.layout) release(set.swarm) release(set.swarmLayout)
    set = nil
end

-- Перед сбросом устройства держать можно не всё. Обычные картинки его переживают сами.
function draw.lost() if set and set.fragile then draw.free() end end

local locked = ffi.new('struct { int pitch; void *bits; }')
local function blank(device, about) -- пустая картинка нужного размера
    local create, format = method(device, DEVICE.texture), FORMATS[about.f]
    local object = taken(create(device, about.w, about.h, about.levels, 0, format, MANAGED, box, nil))
    if not object then -- устройство нового образца так не умеет, тогда по-другому
        object = taken(create(device, about.w, about.h, about.levels, DYNAMIC, format, DEFAULT, box, nil))
        set.fragile = object and true
    end
    return object
end

-- В .bin первая строка JSON, дальше кусочки: сначала код шейдеров, потом картинки, каждый сжат отдельно и не больше 128 КБ.
-- Читаем и распаковываем их по одному прямо в видеокарту. Держать файл в памяти целиком нельзя: игра 32-битная, свободное место
-- в ней раздроблено, и сплошного куска даже на 13 МБ может не найтись. Заодно игра не дёргается: за кадр один шаг.
-- Под конец каждый шейдер один раз рисует пустоту: видеокарта собирает его, когда он нужен впервые, и лучше сейчас,
-- чем на ходу. Шаг отвечает true, 'again' (ещё не всё, зови снова) или nil и причину.
local PORTION = 131072 -- сколько распакованного отдаём за кадр, это пара миллисекунд
local warm -- ниже, рядом с рисованием

local function scatter(v, count) -- отдельно, чтобы LuaJIT её ускорил: чужого здесь никто не зовёт
    local seed = 77
    for i = 0, count - 1 do
        local a = seed * 16807 % 2147483647
        local b = a * 16807 % 2147483647
        local c = b * 16807 % 2147483647
        seed = c * 16807 % 2147483647
        for k = 0, 5 do
            local p = v + (i * 6 + k) * 6
            p[0], p[1], p[2], p[3] = a / 2147483647, b / 2147483647, c / 2147483647, seed / 2147483647
            p[4], p[5] = (k == 1 or k > 3) and 1 or -1, (k == 2 or k == 3 or k == 5) and 1 or -1
        end
    end
end

-- Рой: по шесть вершин на вещь, в вершине четыре случайных числа и угол квадрата. Лежит на видеокарте, каждый кадр не меняется.
local function swarm(device)
    local size = kit.flakes * 6 * 24
    set.swarm = taken(method(device, DEVICE.vertices)(device, size, 8, 0, MANAGED, box, nil))
    if not set.swarm then
        set.swarm = taken(method(device, DEVICE.vertices)(device, size, 8 + DYNAMIC, 0, DEFAULT, box, nil))
        set.fragile = true
    end
    if not set.swarm or method(set.swarm, BIND)(set.swarm, 0, 0, box, 0) < 0 then return nil, 'memory' end
    scatter(ffi.cast('float *', box[0]), kit.flakes)
    box[0] = nil
    method(set.swarm, d3d.UNBIND)(set.swarm)
    local parts = ffi.new('struct { uint16_t stream, offset; uint8_t type, method, usage, index; }[3]')
    parts[0], parts[1], parts[2] = { 0, 0, 3, 0, 0, 0 }, { 0, 16, 1, 0, 5, 0 }, { 255, 0, 17, 0, 0, 0 }
    set.swarmLayout = taken(method(device, DEVICE.layout)(device, parts, box))
    if not set.swarmLayout then return nil, 'shader' end
    return true
end

local function open(name) -- { name, info что внутри, file }
    local file = io.open(G.root .. '\\hud\\' .. name, 'rb')
    local head = file and file:read('*l')
    local info = head and U.json.decode(head)
    if type(info) == 'table' and info.parts then return { name = name, info = info, file = file } end
    if file then file:close() end
end

local function plan(device)
    local own, more = open(kit.file), kit.more and open(kit.more)
    local function close()
        for _, bin in ipairs { own or {}, more or {} } do
            if bin.file then bin.file:close() end
            bin.file = nil
        end
    end
    if not own or not own.info.code or kit.more and not more then
        close()
        return nil, 'file'
    end
    local info = own.info
    set = { device = device, textures = {}, shaders = {} }
    left = { at = 1, close = close }
    local function later(step) left[#left + 1] = step end

    local out = ffi.new('uint8_t[?]', math.max(info.most, more and more.info.most or 0, info.code[2])) -- место под один распакованный кусок
    local function unpacked(bin, packed, size)
        local text = bin.file:read(packed)
        if not text or #text < packed then return nil, 'file' end
        local ok, why, done = pcall(G.zip.inflate, ffi.cast('const uint8_t *', text), 0, #text, size, nil, out)
        if ok and done == size then return true end
        U.log(('%s: кусок не распаковался, %s'):format(bin.name, tostring(ok and done or why)))
        return nil, 'file'
    end

    local code
    later(function()
        local ok, why = unpacked(own, info.code[1], info.code[2])
        if not ok then return nil, why end
        code = ffi.new('uint32_t[?]', info.code[2] / 4) -- код должен лежать ровно, по четыре байта
        ffi.copy(code, out, info.code[2])
        return true
    end)
    for name, place in pairs(info.shaders) do
        later(function()
            local shader = taken(method(device, VERTEX[name] and DEVICE.vertex or DEVICE.pixel)(device, code + place[1] / 4, box))
            if not shader then return nil, 'shader' end
            set.shaders[name] = shader
            return true
        end)
    end
    later(function() -- шесть четвёрок чисел: место и пять TEXCOORD
        local parts = ffi.new('struct { uint16_t stream, offset; uint8_t type, method, usage, index; }[7]')
        for i = 0, 5 do parts[i] = { 0, i * 16, 3, 0, i == 0 and 0 or 5, math.max(0, i - 1) } end
        parts[6] = { 255, 0, 17, 0, 0, 0 }
        set.layout = taken(method(device, DEVICE.layout)(device, parts, box))
        if not set.layout then return nil, 'shader' end
        return true
    end)
    if kit.flakes then later(function() return swarm(device) end) end

    local function pour(bin) -- картинки одного файла
        local at, parts, given = bin.at or 0, bin.info.parts, 0
        while at < #parts and given < PORTION do
            at = at + 1
            local part = parts[at] -- { картинка, какая копия, с какого ряда, сколько рядов, байт в файле }
            local name, copy, from, rows = part[1], part[2], part[3], part[4]
            local about = bin.info.tex[name]
            local object = set.textures[name] or blank(device, about)
            if not object then return nil, 'memory' end
            set.textures[name] = object
            local w, block = math.max(1, math.floor(about.w / 2 ^ copy)), BLOCK[about.f]
            local row = block and math.ceil(w / 4) * block or w * POINT[about.f] -- у сжатых ряд это квадраты 4x4
            local ok, why = unpacked(bin, part[5], rows * row)
            if not ok then return nil, why end
            if method(object, LOCK)(object, copy, locked, nil, 0) < 0 then return nil, 'memory' end
            local to = ffi.cast('uint8_t *', locked.bits) + from * locked.pitch
            for y = 0, rows - 1 do ffi.copy(to + y * locked.pitch, out + y * row, row) end
            method(object, UNLOCK)(object, copy)
            given = given + rows * row
        end
        bin.at = at
        return at < #parts and 'again' or true
    end
    later(function() return pour(own) end)
    if more then later(function() return pour(more) end) end
    later(function() close() return true end)
    for name in pairs(info.shaders) do
        if not VERTEX[name] then later(function() return warm(device, name) end) end
    end
    draw.glyphs, draw.nozzles, draw.cars = info.glyphs, info.nozzles, info.cars
    return true
end

local function advance(device) -- один шаг
    if not left then return plan(device) end
    local ok, why = left[left.at]()
    if not ok then return nil, why end
    if ok ~= 'again' then left.at = left.at + 1 end
    if left.at > #left then left, draw.ready = nil, true end
    return true
end
jit.off(advance, true)
jit.off(plan, true)
jit.off(blank, true)
jit.off(swarm, true)

-------------------------------------------------------------------- вершины

local SIZE, MOST = 24, 400 * 6 -- чисел в вершине, вершин за один раз
local buffer = ffi.new('float[?]', SIZE * MOST)
local count = 0
local kx, ky = 0, 0 -- точка экрана в -1..1
-- куда ложатся места: по умолчанию точки экрана, для приборки её единицы 1800 x 780 с поворотом
local ox, oy, xx, xy, yx, yy = 0, 0, 1, 0, 0, 1

function draw.plain() ox, oy, xx, xy, yx, yy = 0, 0, 1, 0, 0, 1 end
function draw.turned(x, y, midX, midY, angle, scale)
    local c, s = math.cos(angle) * scale, math.sin(angle) * scale
    xx, xy, yx, yy = c, -s, s, c
    ox, oy = x - midX * xx - midY * xy, y - midX * yx - midY * yy
end

local function point(x, y, a1, a2, a3, a4, b1, b2, b3, b4, c1, c2, c3, c4, d1, d2, d3, d4, e1, e2, e3, e4)
    if count >= MOST then return end
    local v = buffer + count * SIZE
    -- у Direct3D 9 середина точки на целом числе, поэтому сдвиг на половину
    v[0], v[1], v[2], v[3] = (ox + x * xx + y * xy - 0.5) * kx - 1, 1 - (oy + x * yx + y * yy - 0.5) * ky, 0.5, 1
    v[4], v[5], v[6], v[7] = a1, a2, a3, a4
    v[8], v[9], v[10], v[11] = b1, b2, b3, b4
    v[12], v[13], v[14], v[15] = c1, c2, c3, c4
    v[16], v[17], v[18], v[19] = d1, d2, d3, d4
    v[20], v[21], v[22], v[23] = e1, e2, e3, e4
    count = count + 1
end

local QX, QY = { 0, 1, 0, 0, 1, 1 }, { 0, 0, 1, 1, 0, 1 }

-- Прямоугольник целиком под один шейдер: внутрь идёт место 0..1. up: снизу вверх.
function draw.sheet(x, y, w, h, up)
    for i = 1, 6 do
        local qx, qy = QX[i], QY[i]
        point(x + w * qx, y + h * qy, qx, up and 1 - qy or qy, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)
    end
end

-- Летящая вещь. what: 0 камень, 1 корабль, 2 свет сопел, 3 след, 4 огонёк, +10 видно только за стеклом приборки.
-- cell: кадр атласа, bx и by: смаз, last: плотность, hr..ha: дымка.
local WHOLE = { 0, 0, 1, 1 }
function draw.sprite(what, x, y, w, h, angle, cell, r, g, b, a, bx, by, last, hr, hg, hb, ha)
    if not (a > 0.004) then return end
    local c, s = math.cos(angle), math.sin(angle)
    cell = cell or WHOLE
    for i = 1, 6 do
        local qx, qy = QX[i], QY[i]
        local px, py = (qx - 0.5) * w, (qy - 0.5) * h
        local X, Y = x + px * c - py * s, y + px * s + py * c
        point(X, Y, qx, qy, bx or 0, by or 0, cell[1], cell[2], cell[3], cell[4], r, g, b, a,
            what, last or 0, X / 1800, Y / 780, hr or 0, hg or 0, hb or 0, ha or 0)
    end
end

-- То же для «Зимы»: what вид, from: левый верх и размер куска картинки, r..a цвет и сила, more: число для шейдера, b1..b4 ещё.
local ALL_OF = { 0, 0, 1, 1 }
function draw.bit(what, x, y, w, h, angle, from, r, g, b, a, more, b1, b2, b3, b4)
    if not (a > 0.004) then return end
    local c, s = math.cos(angle), math.sin(angle)
    from = from or ALL_OF
    for i = 1, 6 do
        local qx, qy = QX[i], QY[i]
        local px, py = (qx - 0.5) * w, (qy - 0.5) * h
        local X, Y = x + px * c - py * s, y + px * s + py * c
        point(X, Y, qx, qy, from[1] + from[3] * qx, from[2] + from[4] * qy, b1 or 0, b2 or 0, b3 or 0, b4 or 0, r, g, b, a,
            what, more or 0, X * draw.partX, Y * draw.partY, 0, 0, 0, 0)
    end
end
draw.partX, draw.partY = 1 / 1800, 1 / 780 -- во что переводить место для шейдера: доли приборки или экрана

-- Кусок картинки по четырём углам: слева сверху, справа сверху, слева снизу, справа снизу. from как в draw.bit.
function draw.patch(what, x1, y1, x2, y2, x3, y3, x4, y4, from, r, g, b, a, b1, b2)
    if not (a > 0.004) then return end
    local left, top, right, low, u, v = from[1], from[2], from[1] + from[3], from[2] + from[4], draw.partX, draw.partY
    b1, b2 = b1 or 0, b2 or 0
    point(x1, y1, 0, 0, left, top, b1, b2, 0, 0, r, g, b, a, what, 0, x1 * u, y1 * v, 0, 0, 0, 0)
    point(x2, y2, 1, 0, right, top, b1, b2, 0, 0, r, g, b, a, what, 0, x2 * u, y2 * v, 0, 0, 0, 0)
    point(x3, y3, 0, 1, left, low, b1, b2, 0, 0, r, g, b, a, what, 0, x3 * u, y3 * v, 0, 0, 0, 0)
    point(x3, y3, 0, 1, left, low, b1, b2, 0, 0, r, g, b, a, what, 0, x3 * u, y3 * v, 0, 0, 0, 0)
    point(x2, y2, 1, 0, right, top, b1, b2, 0, 0, r, g, b, a, what, 0, x2 * u, y2 * v, 0, 0, 0, 0)
    point(x4, y4, 1, 1, right, low, b1, b2, 0, 0, r, g, b, a, what, 0, x4 * u, y4 * v, 0, 0, 0, 0)
end

-- Кусок ленты между двумя столбиками: слева от y1 до y2, справа от y3 до y4. u1 и u2: где мы вдоль ленты, 0..1.
function draw.ribbon(what, x1, y1, y2, x2, y3, y4, u1, u2, r, g, b, a, b1)
    local function corner(x, y, u, v) point(x, y, u, v, 0, 0, b1 or 0, 0, 0, 0, r, g, b, a, what, 0, x * draw.partX, y * draw.partY, 0, 0, 0, 0) end
    corner(x1, y1, u1, 0) corner(x2, y3, u2, 0) corner(x1, y2, u1, 1)
    corner(x1, y2, u1, 1) corner(x2, y3, u2, 0) corner(x2, y4, u2, 1)
end

-- Буква или значок из атласа. soft: размытая (тень, свечение) с такой силой; light: прибавлять, а не класть поверх.
-- top и bottom: где по высоте начинается и кончается переход цвета.
function draw.glyph(cell, x, y, scale, r, g, b, a, r2, g2, b2, a2, top, bottom, soft, light)
    local left, up, w, h = x + cell[5] * scale, y + cell[6] * scale, cell[7] * scale, cell[8] * scale
    for i = 1, 6 do
        local qx, qy = QX[i], QY[i]
        local Y = up + h * qy
        point(left + w * qx, Y, cell[1] + cell[3] * qx, cell[2] + cell[4] * qy, qx, (Y - top) / (bottom - top),
            r, g, b, a, r2, g2, b2, a2, soft and 1 or 0, soft or 0, 0, light and -1 or 0, 0, 0, 0, 0)
    end
end

-- Полоска со скруглением, цвет меняется слева направо. unit: сколько точек экрана в единице приборки.
function draw.bar(x, y, w, h, radius, unit, r, g, b, a, r2, g2, b2, a2)
    for i = 1, 6 do
        local qx, qy = QX[i], QY[i]
        point(x + w * qx, y + h * qy, 0, 0, qx, qy, r, g, b, a, r2, g2, b2, a2, 2, w * unit, h * unit, radius * unit, 0, 0, 0, 0)
    end
end

----------------------------------------------------------------------- кадр

local TRIANGLES, ALL = 4, 1
-- прозрачность: цвет уже умножен на неё, поэтому ONE и INVSRCALPHA. Остальное выключаем, вдруг игра оставила.
local STATES = { { 7, 0 }, { 8, 3 }, { 9, 2 }, { 14, 0 }, { 15, 0 }, { 19, 2 }, { 20, 6 }, { 22, 1 }, { 27, 1 }, { 28, 0 }, { 52, 0 },
    { 128, 0 }, { 129, 0 }, { 130, 0 }, { 131, 0 }, { 132, 0 }, { 133, 0 }, { 152, 0 }, { 168, 7 }, { 171, 1 }, { 174, 0 }, { 194, 0 }, { 206, 0 } }
local WRAP, CLAMP, LINEAR = 1, 3, 2
local about = ffi.new('struct { unsigned int format, type, usage, pool, samples, quality, width, height; }')
local numbers = ffi.new('float[4]')
local view = ffi.new('struct { uint32_t x, y, width, height; float near, far; }', { 0, 0, 0, 0, 0, 1 })
local now -- кадр, который рисуется: { device, call, block, target, depth, screen, began }

-- Чужой перехватчик может подменить функцию устройства на ходу, поэтому её адрес сверяем каждый кадр.
local addresses = ffi.typeof('uintptr_t **')
local calls, places = {}, {}
local function methods(device)
    local list = ffi.cast(addresses, device)[0]
    for name, item in pairs(DEVICE) do
        local at = tonumber(list[item[1]])
        if places[name] ~= at then places[name], calls[name] = at, method(device, item) end
    end
    return calls
end

function draw.const(register, a, b, c, d)
    numbers[0], numbers[1], numbers[2], numbers[3] = a, b, c, d
    now.call.constants(now.device, register, numbers, 1)
end

-- Нарисовать всё накопленное одним шейдером.
function draw.flush(shader)
    if count > 0 then
        now.call.setPixel(now.device, set.shaders[shader])
        local result = now.call.triangles(now.device, TRIANGLES, count / 3, buffer, SIZE * 4)
        if result < 0 then now.failed = true end
    end
    count = 0
end

-- Рой одним вызовом: count вещей, numbers2 числа для шейдера FLY, по четыре.
function draw.swarm(shader, count2, numbers2)
    local n = math.min(count2, kit.flakes)
    if n < 1 then return end
    local d, call = now.device, now.call
    call.setVertex(d, set.shaders.FLY)
    call.setPixel(d, set.shaders[shader])
    call.setLayout(d, set.swarmLayout)
    call.vertexConstants(d, 0, numbers2, ffi.sizeof(numbers2) / 16)
    call.stream(d, 0, set.swarm, 0, 24)
    if call.primitives(d, TRIANGLES, 0, n * 2) < 0 then now.failed = true end
    call.setVertex(d, set.shaders.VS)
    call.setLayout(d, set.layout)
end

-- Картинка на место name на этот кадр: своя по имени или чужая, например снимок машины.
function draw.use(name, what)
    for i, own in ipairs(ORDER) do
        if own == name then now.call.setTexture(now.device, i - 1, type(what) == 'string' and set.textures[what] or what) end
    end
end

local function finish()
    local n = now
    now, count = nil, 0
    if n.began then n.call.finish(n.device) end
    if n.target then n.call.setTarget(n.device, 0, n.target) end
    if n.moved then n.call.setDepth(n.device, n.depth) end
    if n.block then method(n.block, APPLY)(n.block) end -- вернуть игре все её настройки
    release(n.block) release(n.target) release(n.depth) release(n.screen)
    return not n.failed
end

local function start(device)
    local call = methods(device)
    now = { device = device, call = call }
    now.screen = taken(call.backBuffer(device, 0, 0, 0, box))
    if not now.screen or method(now.screen, ABOUT)(now.screen, about) < 0 or about.width == 0 then return end
    -- Снимок настроек живёт один кадр: оставить его нельзя, с ним игра не вернётся из свёрнутого вида.
    now.block = taken(call.block(device, ALL, box))
    if not now.block then return end
    now.target = taken(call.getTarget(device, 0, box))
    if now.target ~= now.screen then
        now.depth, now.moved = taken(call.getDepth(device, box)), true
        call.setDepth(device, nil)
        if call.setTarget(device, 0, now.screen) < 0 then return end
    end
    now.began = call.begin(device) >= 0 -- отказ значит, что сцена уже открыта
    view.width, view.height = about.width, about.height
    call.setView(device, view) -- игра могла оставить окно рисования меньше экрана
    for _, item in ipairs(STATES) do call.render(device, item[1], item[2]) end
    call.setLayout(device, set.layout)
    call.setVertex(device, set.shaders.VS)
    for i, name in ipairs(ORDER) do
        local across = ROUND[name] and WRAP or CLAMP
        call.setTexture(device, i - 1, set.textures[name])
        call.sampler(device, i - 1, 1, across)
        call.sampler(device, i - 1, 2, ROUND[name] == 'all' and WRAP or CLAMP)
        for filter = 5, 7 do call.sampler(device, i - 1, filter, LINEAR) end
        call.sampler(device, i - 1, 8, 0)
        call.sampler(device, i - 1, 9, 0)
        call.sampler(device, i - 1, 11, 0)
    end
    local w, h = tonumber(about.width), tonumber(about.height)
    kx, ky = 2 / w, 2 / h
    draw.plain()
    return w, h
end

-- Первый раз каждым шейдером: крошечный квадрат, которого не видно.
local waits = 0
function warm(device, name)
    local w, h = start(device)
    if w then
        draw.const(0, w, h, 0, 0)
        for register = 1, 14 do draw.const(register, register == 10 and 1 or 0, 0, 0, 0) end
        draw.sheet(0, 0, 2, 2)
        draw.flush(name)
    end
    local fine = finish()
    if w then waits = 0 return fine or nil, 'refused' end
    waits = waits + 1
    if waits < 300 then return 'again' end
    waits = 0
    return nil, 'later'
end

-- Нарисовать что-то своё не на экран: fn(device, call, shaders). Настройки, экран и глубина после него вернутся.
function draw.aside(fn)
    local device = ffi.cast('void *', getD3DDevicePtr())
    if device == nil or method(device, DEVICE.state)(device) ~= 0 or not draw.ready or set.device ~= device then return nil, 'lost' end
    local ok, why = start(device) ~= nil, 'later'
    if ok then
        if not now.moved then now.depth, now.moved = taken(now.call.getDepth(device, box)), true end
        ok, why = pcall(fn, device, now.call, set.shaders)
    end
    finish()
    return ok or nil, why
end

-- Своя картинка из готовых копий { байты, ширина, высота }, от большой к маленькой.
function draw.picture(format, levels)
    local device = ffi.cast('void *', getD3DDevicePtr())
    if device == nil or method(device, DEVICE.state)(device) ~= 0 then return end
    local object = taken(method(device, DEVICE.texture)(device, levels[1][2], levels[1][3], #levels, 0, FORMATS[format], MANAGED, box, nil))
    if not object then return end
    for i, level in ipairs(levels) do
        if method(object, LOCK)(object, i - 1, locked, nil, 0) < 0 then release(object) return end
        local row = level[2] * POINT[format]
        for y = 0, level[3] - 1 do ffi.copy(ffi.cast('char *', locked.bits) + y * locked.pitch, level[1] + y * row, row) end
        method(object, UNLOCK)(object, i - 1)
    end
    return object
end

-- Один кадр: scene(w, h) рисует. Ответ: true или nil и причина. 'lost': игра свёрнута или меняет экран, это не отказ,
-- 'loading': ещё грузим, по шагу за кадр, 'later': сейчас нельзя, надо попробовать в другой раз.
function draw.frame(scene)
    local device = ffi.cast('void *', getD3DDevicePtr())
    if device == nil or method(device, DEVICE.state)(device) ~= 0 then return nil, 'lost' end
    if set and set.device ~= device then draw.free() end
    if not draw.ready then
        local ok, why = advance(device)
        if not ok then draw.free() end
        return nil, ok and 'loading' or why
    end
    local w, h = start(device)
    local ok, why = w ~= nil, 'later'
    if ok then ok, why = pcall(scene, w, h) end -- ошибка в сцене не должна оставить игру с нашими настройками
    if not finish() and ok then return nil, 'refused' end
    if not ok then return nil, why end
    return true
end
-- Вызовов немного, а чужие перехватчики внутри них могут звать Lua: такой код компилировать нельзя.
for _, fn in ipairs { methods, draw.const, draw.flush, draw.swarm, draw.use, finish, start, warm, draw.frame, draw.aside, draw.picture, draw.free } do jit.off(fn, true) end

return draw
