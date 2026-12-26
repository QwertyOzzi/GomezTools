-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Снимок твоей машины для спидометра. Модель берём прямо у игры, поэтому подходит любая, и машины Аризоны тоже: вершины,
-- цвета и картинки один раз читаем из памяти, рисуем сбоку в свою картинку и дальше показываем только её. Колесо лежит
-- отдельно, оно крутится. Работа разложена по кадрам, чтобы игра не дёрнулась.
-- Память игры только читаем. Одно исключение: просим её саму покрасить материалы в цвета машины и тут же вернуть как было,
-- так она делает каждый кадр перед рисованием. Всё, что здесь записано числами, верно для gta_sa.exe 1.0 US, другую не трогаем.
local G, draw, place = ...
local U = G.util
local ffi = require 'ffi'
local d3d = G.load('hud/d3d')
local floor, min, max, abs, sqrt = math.floor, math.min, math.max, math.abs, math.sqrt

place = place or { -- в проверке на стенде здесь другие адреса
    version = 0x401000, versions = { [0x53EC8B55] = true, [0x16197BE9] = true },
    paint = 0x4C8430, unpaint = 0x4C8460, -- CVehicleModelInfo: SetEditableMaterials и ResetEditableMaterials
    colors = 0xB4E3F0, remap = 0xB4E47C,  -- какими цветами и какой раскраской они красят
    raster = 0xB4E9E0,                    -- где у картинки игры лежит картинка Direct3D
    name = 0x72FB30,                      -- GetFrameNodeName
}
local CLUMP, COLORS, REMAP = 0x18, 0x434, 0x59C -- в самой машине: модель, четыре цвета, раскраска

local shot = { state = 'none' } -- none снимка нет, work делаем, ready готов, off не вышло
local job, texture
local misses = 0 -- сколько машин подряд не вышло

-- Размер снимка: кузов 900 x 440 и колесо 120 x 120 рядом. Рисуем вчетверо подробнее и уменьшаем, края выходят гладкими.
local WIDE, HIGH, BIG = 1024, 512, 2
local LONG, TALL, GROUND = 860, 385, 424 -- сколько места под машину и где у неё земля
local TILT = 0.075 -- смотрим чуть сверху
local COLUMNS = 48 -- сколько точек в контуре крыши

------------------------------------------------------------- чтение памяти игры

local bytes, dwords = ffi.typeof('const uint8_t *'), ffi.typeof('const uint32_t *')
local floats = ffi.typeof('const float *')

local function safe(at, size)
    if at < 0x10000 or not G.win.readable(at, size) then error('память', 0) end
    return at
end
local function pointer(ctype, at) return ffi.cast(ctype, ffi.cast('uintptr_t', at)) end -- адреса бывают и выше двух гигабайт
local function u8(at) return pointer(bytes, at)[0] end
local function u32(at) return tonumber(pointer(dwords, at)[0]) end
local function own(ctype, count, at, size) -- своя копия куска памяти
    local copy = ffi.new(ctype, count)
    ffi.copy(copy, pointer(bytes, safe(at, size)), size)
    return copy
end

local function matrix(frame) -- строки: вправо, вперёд, вверх, место
    local m = pointer(floats, safe(frame + 0x50, 64))
    return { m[0], m[1], m[2], m[4], m[5], m[6], m[8], m[9], m[10], m[12], m[13], m[14] }
end

local nameOf = ffi.typeof('const char *(__cdecl *)(uint32_t)')
local function name(frame)
    local text = ffi.cast(nameOf, place.name)(frame)
    if text == nil or not G.win.readable(tonumber(ffi.cast('uint32_t', text)), 24) then return '' end
    return ffi.string(text, 23):match('^[%w_%- ]*'):lower()
end

-- Колесо узнаём по имени: wheel_rf_dummy, wheel_lb_dummy, у мотоциклов wheel_front и wheel_rear. Само оно часто висит ниже.
local function wheelName(frame)
    for _ = 1, 3 do
        if frame == 0 or not G.win.readable(frame, 0xA4) then return end
        local text = name(frame)
        if text:find('^wheel_') then return text end
        frame = u32(frame + 4)
    end
end

local painter = ffi.typeof('void (__cdecl *)(uint32_t)')

-- Все видимые части машины со своими материалами. Копируем, потому что рисовать будем в следующих кадрах.
local function parts(car)
    if not place.versions[u32(safe(place.version, 4))] then error('другая игра', 0) end
    local vehicle = safe(car, 0x5A0)
    local clump = safe(u32(vehicle + CLUMP), 0x2C)
    if u8(clump) ~= 2 then error('не модель', 0) end
    local root = matrix(u32(clump + 4))
    local list, materials = {}, {}
    local first, link = clump + 8, u32(clump + 8)
    while link ~= first and #list < 200 do
        local atomic = safe(link, 8) - 0x40
        safe(atomic, 0x70)
        local geometry, frame = u32(atomic + 0x18), u32(atomic + 4)
        if u8(atomic) == 1 and u8(atomic + 2) % 8 >= 4 and geometry ~= 0 and frame ~= 0 then -- видна ли, говорит бит 4
            safe(geometry, 0x60)
            safe(frame, 0xA4)
            local triangles, points, sheets, count = u32(geometry + 0x10), u32(geometry + 0x14), u32(geometry + 0x1C), u32(geometry + 0x24)
            local faces, uv, morph = u32(geometry + 0x2C), u32(geometry + 0x34), u32(geometry + 0x5C)
            local title = name(frame)
            if triangles > 0 and triangles < 100000 and points > 0 and points <= 65536 and count > 0 and count < 256 and faces ~= 0 and morph ~= 0
                and not title:find('_vlo') and not title:find('shadow') then
                safe(morph, 0x1C)
                local verts, normals = u32(morph + 0x14), u32(morph + 0x18)
                if verts ~= 0 then
                    local part = {
                        frame = matrix(frame), wheel = wheelName(frame), count = points, triangles = triangles, materials = {},
                        verts = own('float[?]', points * 3, verts, points * 12), faces = own('uint16_t[?]', triangles * 4, faces, triangles * 8),
                        normals = normals ~= 0 and own('float[?]', points * 3, normals, points * 12) or nil,
                        uv = sheets > 0 and uv ~= 0 and own('float[?]', points * 2, uv, points * 8) or nil,
                    }
                    local pointers = safe(u32(geometry + 0x20), count * 4)
                    for i = 0, count - 1 do
                        local at = safe(u32(pointers + i * 4), 0x1C)
                        materials[at] = materials[at] or { at = at, before = u32(at + 4) }
                        part.materials[i] = materials[at]
                    end
                    list[#list + 1] = part
                end
            end
        end
        link = u32(link)
    end
    if #list == 0 then error('пустая модель', 0) end

    -- Игра держит в модели условные цвета и меняет их на настоящие только на время рисования.
    local colors, remap = ffi.cast('uint32_t *', safe(place.colors, 4)), ffi.cast('uint32_t *', safe(place.remap, 4))
    local oldColors, oldRemap = colors[0], remap[0]
    colors[0], remap[0] = u32(vehicle + COLORS), u32(vehicle + REMAP)
    ffi.cast(painter, place.paint)(clump)
    local shift = u32(safe(place.raster, 4))
    for at, material in pairs(materials) do
        local color, picture = u32(at + 4), u32(at)
        material.color = { color % 256 / 255, floor(color / 256) % 256 / 255, floor(color / 65536) % 256 / 255, floor(color / 16777216) / 255 }
        material.paint = color % 16777216 ~= material.before % 16777216
        if picture ~= 0 and G.win.readable(picture, 0x54) then
            material.light = ffi.string(pointer('const char *', picture + 0x10), 14):lower():find('^vehiclelights') ~= nil
            local raster = u32(picture)
            if raster ~= 0 and G.win.readable(raster + shift, 4) then
                local direct = u32(raster + shift)
                if direct ~= 0 and G.win.readable(direct, 4) then
                    material.texture = pointer('void *', direct)
                    d3d.keep(material.texture)
                end
            end
        end
    end
    ffi.cast(painter, place.unpaint)(clump)
    colors[0], remap[0] = oldColors, oldRemap
    return list, materials, root
end

------------------------------------------------------------- вершины снимка

-- Одна матрица из модели сразу в оси машины: x вправо, y вперёд, z вверх.
local function relative(m, root)
    local out = {}
    for row = 0, 3 do
        local x, y, z = m[row * 3 + 1], m[row * 3 + 2], m[row * 3 + 3]
        if row == 3 then x, y, z = x - root[10], y - root[11], z - root[12] end
        for axis = 0, 2 do out[row * 3 + axis + 1] = x * root[axis * 3 + 1] + y * root[axis * 3 + 2] + z * root[axis * 3 + 3] end
    end
    return out
end

-- Место и нормаль каждой вершины в осях машины. Восемь чисел на вершину: место, нормаль, картинка.
local function turn(part, root)
    local m, v, n, uv, out = relative(part.frame, root), part.verts, part.normals, part.uv, ffi.new('float[?]', part.count * 8)
    local a, b, c, d, e, f, g, h, i, x0, y0, z0 = unpack(m)
    local low, high = { math.huge, math.huge, math.huge }, { -math.huge, -math.huge, -math.huge }
    local lx, ly, lz, hx, hy, hz = low[1], low[2], low[3], high[1], high[2], high[3]
    for k = 0, part.count - 1 do
        local x, y, z = v[k * 3], v[k * 3 + 1], v[k * 3 + 2]
        local X, Y, Z = x * a + y * d + z * g + x0, x * b + y * e + z * h + y0, x * c + y * f + z * i + z0
        local o = k * 8
        out[o], out[o + 1], out[o + 2] = X, Y, Z
        lx, ly, lz, hx, hy, hz = min(lx, X), min(ly, Y), min(lz, Z), max(hx, X), max(hy, Y), max(hz, Z)
        if n ~= nil then
            x, y, z = n[k * 3], n[k * 3 + 1], n[k * 3 + 2]
            out[o + 3], out[o + 4], out[o + 5] = x * a + y * d + z * g, x * b + y * e + z * h, x * c + y * f + z * i
        end
        if uv ~= nil then out[o + 6], out[o + 7] = uv[k * 2], uv[k * 2 + 1] end
    end
    part.box = { lx, ly, lz, hx, hy, hz }
    part.points = out
    if n == nil then -- нормалей нет, считаем по граням
        local faces = part.faces
        for t = 0, part.triangles - 1 do
            local p, q, r = faces[t * 4] * 8, faces[t * 4 + 1] * 8, faces[t * 4 + 2] * 8
            local ux, uy, uz, wx, wy, wz = out[q] - out[p], out[q + 1] - out[p + 1], out[q + 2] - out[p + 2], out[r] - out[p], out[r + 1] - out[p + 1], out[r + 2] - out[p + 2]
            local nx, ny, nz = uy * wz - uz * wy, uz * wx - ux * wz, ux * wy - uy * wx
            out[p + 3], out[p + 4], out[p + 5] = out[p + 3] + nx, out[p + 4] + ny, out[p + 5] + nz
            out[q + 3], out[q + 4], out[q + 5] = out[q + 3] + nx, out[q + 4] + ny, out[q + 5] + nz
            out[r + 3], out[r + 4], out[r + 5] = out[r + 3] + nx, out[r + 4] + ny, out[r + 5] + nz
        end
    end
end

local function join(list) -- общие границы
    local all = { math.huge, math.huge, math.huge, -math.huge, -math.huge, -math.huge }
    for _, part in ipairs(list) do
        for k = 1, 3 do all[k], all[k + 3] = min(all[k], part.box[k]), max(all[k + 3], part.box[k + 3]) end
    end
    return all
end

-- Сортируем грани по материалам: на каждый свой вызов.
local function faces(part)
    local first, sizes, f = {}, {}, part.faces
    for t = 0, part.triangles - 1 do sizes[f[t * 4 + 3]] = (sizes[f[t * 4 + 3]] or 0) + 1 end
    local at, groups = 0, {}
    for index, count in pairs(sizes) do
        first[index] = at
        groups[#groups + 1] = { material = part.materials[index], from = at, count = count }
        at = at + count * 3
    end
    local out = ffi.new('uint16_t[?]', part.triangles * 3)
    for t = 0, part.triangles - 1 do
        local index = f[t * 4 + 3]
        local to = first[index]
        out[to], out[to + 1], out[to + 2] = f[t * 4], f[t * 4 + 1], f[t * 4 + 2]
        first[index] = to + 3
    end
    part.index, part.groups = out, groups
end

-- Из осей машины в место на снимке: x вправо по длине, y вниз. Глубина 0..1, ближе меньше.
local function flatten(part, view)
    local p, s = part.points, view.scale
    for k = 0, part.count - 1 do
        local o = k * 8
        local x, y, z, nx, ny, nz = p[o], p[o + 1], p[o + 2], p[o + 3], p[o + 4], p[o + 5]
        p[o], p[o + 1] = (y - view.middle) * s + view.x, view.y - (z - view.low - (x - view.near) * TILT) * s
        p[o + 2] = 0.5 - (x - view.near) * 0.02
        p[o + 3], p[o + 4], p[o + 5] = ny, nz, nx
    end
end

-- Контур крыши: самая высокая точка в каждом столбике.
local function outline(part, top, from, step)
    local p, f = part.points, part.faces
    for t = 0, part.triangles - 1 do
        for k = 0, 2 do
            local a, b = f[t * 4 + k] * 8, f[t * 4 + (k + 1) % 3] * 8
            local x1, y1, x2, y2 = p[a], p[a + 1], p[b], p[b + 1]
            if x1 > x2 then x1, y1, x2, y2 = x2, y2, x1, y1 end
            local i1, i2 = max(0, math.ceil((x1 - from) / step)), min(COLUMNS - 1, floor((x2 - from) / step))
            for i = i1, i2 do
                local u = x2 > x1 and (from + i * step - x1) / (x2 - x1) or 0
                local y = y1 + (y2 - y1) * u
                if y < top[i] then top[i] = y end
            end
        end
    end
end

------------------------------------------------------------------- рисование

local numbers = ffi.new('float[4]')
local screen = ffi.new('struct { uint32_t x, y, width, height; float near, far; }')

-- Место на снимке в -1..1 для окна рисования x, y, w, h (в единицах 1024 x 512).
local function toClip(part, x, y, w, h)
    local out = ffi.new('float[?]', part.count * 8)
    ffi.copy(out, part.points, part.count * 32)
    for k = 0, part.count - 1 do
        local o = k * 8
        out[o], out[o + 1] = (out[o] - x - 0.25) / w * 2 - 1, 1 - (out[o + 1] - y - 0.25) / h * 2
    end
    return out
end

local TRIANGLES, INDEX16 = 4, 101
local function paint(device, call, list, x, y, w, h, atX, atY, ground)
    screen.x, screen.y, screen.width, screen.height, screen.near, screen.far = atX * BIG, atY * BIG, w * BIG, h * BIG, 0, 1
    call.setView(device, screen)
    for _, part in ipairs(list) do part.clip = toClip(part, x, y, w, h) end
    for pass = 1, 2 do -- сначала всё непрозрачное, потом стёкла
        call.render(device, 14, pass == 1 and 1 or 0)
        for _, part in ipairs(list) do
            for _, group in ipairs(part.groups) do
                local m = group.material
                local color = m.color
                local glass = color[4] < 0.97 and not m.light
                if glass == (pass == 2) then
                    numbers[0], numbers[1], numbers[2], numbers[3] = color[1], color[2], color[3], glass and max(color[4], 0.35) or 1
                    call.constants(device, 0, numbers, 1)
                    numbers[0], numbers[1], numbers[2], numbers[3] = glass and 2 or m.light and 3 or m.paint and 1 or 0, m.texture and part.uv ~= nil and 1 or 0, ground, 0
                    call.constants(device, 1, numbers, 1)
                    call.setTexture(device, 0, m.texture)
                    call.indexed(device, TRIANGLES, 0, part.count, group.count, part.index + group.from, INDEX16, part.clip, 32)
                end
            end
        end
    end
end

local FORMAT, DEPTH = 21, 75 -- A8R8G8B8 и D24S8
local locked = ffi.new('struct { int pitch; void *bits; }')

-- Снимок целиком: рисуем вдвое крупнее, уменьшаем видеокартой, забираем к себе. Всё временное тут же отдаём.
local function expose(device, call, shaders)
    local made = {}
    local function new(result)
        local object = d3d.taken(result)
        if not object then error('memory', 0) end
        made[#made + 1] = object
        return object
    end
    local ok, why = pcall(function()
        local big = new(call.surface(device, WIDE * BIG, HIGH * BIG, FORMAT, 0, 0, 0, d3d.box, nil))
        local depth = new(call.depthSurface(device, WIDE * BIG, HIGH * BIG, DEPTH, 0, 0, 0, d3d.box, nil))
        local small = new(call.surface(device, WIDE, HIGH, FORMAT, 0, 0, 0, d3d.box, nil))
        local mine = new(call.plain(device, WIDE, HIGH, FORMAT, 2, d3d.box, nil))
        local kinds = ffi.new('struct { uint16_t stream, offset; uint8_t type, method, usage, index; }[4]')
        kinds[0], kinds[1], kinds[2], kinds[3] = { 0, 0, 2, 0, 0, 0 }, { 0, 12, 2, 0, 5, 0 }, { 0, 24, 1, 0, 5, 1 }, { 255, 0, 17, 0, 0, 0 }
        local layout = new(call.layout(device, kinds, d3d.box))
        if call.setTarget(device, 0, big) < 0 or call.setDepth(device, depth) < 0 then error('refused', 0) end
        call.clear(device, 0, nil, 3, 0, 1, 0)
        call.setLayout(device, layout)
        call.setVertex(device, shaders.SHOTV)
        call.setPixel(device, shaders.SHOT)
        call.render(device, 7, 1)  -- глубина
        call.render(device, 23, 4)
        call.render(device, 168, 15) -- писать и прозрачность
        call.sampler(device, 0, 1, 1)
        call.sampler(device, 0, 2, 1)
        paint(device, call, job.body, 0, 0, 900, 440, 0, 0, 1 - GROUND / 440 * 2)
        if #job.wheel > 0 then paint(device, call, job.wheel, job.wheelX - 60, job.wheelY - 60, 120, 120, 902, 2, -1) end
        if call.stretch(device, big, nil, small, nil, 2) < 0 or call.readBack(device, small, mine) < 0 then error('refused', 0) end
        if d3d.method(mine, d3d.LOCK_SURFACE)(mine, locked, nil, 0x10) < 0 then error('refused', 0) end
        job.pixels = ffi.new('uint8_t[?]', WIDE * HIGH * 4)
        for y = 0, HIGH - 1 do ffi.copy(job.pixels + y * WIDE * 4, ffi.cast(bytes, locked.bits) + y * locked.pitch, WIDE * 4) end
        d3d.method(mine, d3d.UNLOCK_SURFACE)(mine)
    end)
    call.setTexture(device, 0, nil)
    for i = #made, 1, -1 do d3d.release(made[i]) end
    if not ok then error(why, 0) end
end

local function smaller(from, w, h) -- вдвое меньше, среднее из четырёх
    local W, H = max(1, w / 2), max(1, h / 2)
    local out = ffi.new('uint8_t[?]', W * H * 4)
    for y = 0, H - 1 do
        for x = 0, W - 1 do
            local a = (y * 2 * w + x * 2) * 4
            local b = h > 1 and a + w * 4 or a
            for k = 0, 3 do out[(y * W + x) * 4 + k] = (from[a + k] + from[a + 4 + k] + from[b + k] + from[b + 4 + k] + 2) / 4 end
        end
    end
    return out, W, H
end

------------------------------------------------------------------- по шагам

local STEPS = {}

local function forget() -- отпустить картинки игры
    if not job then return end
    for _, material in pairs(job.materials or {}) do
        if material.texture then d3d.release(material.texture) end
    end
    job = nil
end

function STEPS.read()
    job.list, job.materials, job.root = parts(job.car())
    job.step, job.at = 'turn', 1
end

function STEPS.turn() -- по одной крупной части за кадр
    local done = 0
    while job.at <= #job.list and done < 6000 do
        local part = job.list[job.at]
        turn(part, job.root)
        faces(part)
        done, job.at = done + part.count, job.at + 1
    end
    if job.at > #job.list then job.step = 'look' end
end

local ORDER = { 'wheel_rb', 'wheel_rear', 'wheel_rm', 'wheel_rf', 'wheel_front' } -- какое колесо снимать
function STEPS.look() -- как машина встанет на снимке
    local body, wheels = {}, {}
    for _, part in ipairs(job.list) do
        local id = part.wheel and (part.wheel:match('^wheel_r[bfm]') or part.wheel:match('^wheel_rear') or part.wheel:match('^wheel_front'))
        if id then
            wheels[id] = wheels[id] or {}
            table.insert(wheels[id], part)
        else body[#body + 1] = part end
    end
    if #body == 0 then body, wheels = job.list, {} end
    local all = join(job.list)
    local long, tall = all[5] - all[2], all[6] - all[3]
    if long < 0.3 or tall < 0.1 or long > 200 then error('странный размер', 0) end
    local low = all[3]
    for _, list in pairs(wheels) do low = min(low, join(list)[3]) end
    local view = { scale = min(LONG / long, TALL / tall), middle = (all[2] + all[5]) / 2, low = low, near = all[4], x = 450, y = GROUND }
    local places = {}
    for id, list in pairs(wheels) do
        local b = join(list)
        local r = max(b[5] - b[2], b[6] - b[3]) / 2
        places[#places + 1] = { id = id, (b[2] + b[5]) / 2, (b[3] + b[6]) / 2, r }
    end
    table.sort(places, function(a, b) return a[1] < b[1] end) -- от задних к передним
    shot.next = { wheels = {} }
    for i, p in ipairs(places) do
        shot.next.wheels[i] = { (p[1] - view.middle) * view.scale + view.x, view.y - (p[2] - view.low) * view.scale, p[3] * view.scale }
    end
    job.body, job.wheel, job.view = body, {}, view
    for _, id in ipairs(ORDER) do
        if wheels[id] then
            job.wheel = wheels[id]
            break
        end
    end
    job.step, job.at, job.top = 'flat', 1, {}
    for i = 0, COLUMNS - 1 do job.top[i] = math.huge end
    local b = join(body)
    job.from, job.till = (b[2] - view.middle) * view.scale + view.x, (b[5] - view.middle) * view.scale + view.x
end

function STEPS.flat()
    local done, bodies = 0, #job.body
    while job.at <= bodies + (#job.wheel > 0 and 1 or 0) and done < 6000 do
        if job.at <= bodies then
            local part = job.body[job.at]
            flatten(part, job.view)
            outline(part, job.top, job.from, (job.till - job.from) / (COLUMNS - 1))
            done = done + part.count
        else -- колесо снимаем крупно, на весь свой квадрат
            local b = join(job.wheel)
            local r = max(b[5] - b[2], b[6] - b[3]) / 2
            local view = { scale = 55.2 / r, middle = (b[2] + b[5]) / 2, low = (b[3] + b[6]) / 2, near = b[4], x = 60, y = 60 }
            for _, part in ipairs(job.wheel) do flatten(part, view) end
            job.wheelX, job.wheelY = 60, 60
        end
        job.at = job.at + 1
    end
    if job.at > bodies + (#job.wheel > 0 and 1 or 0) then job.step = 'expose' end
end

function STEPS.expose()
    local ok, why = draw.aside(expose)
    if not ok then
        if why == 'lost' or why == 'later' then return end -- игра свёрнута или видеокарта занята: попробуем в другой кадр
        error(why, 0)
    end
    job.levels, job.size, job.step = { { job.pixels, WIDE, HIGH } }, { WIDE, HIGH }, 'shrink'
end

function STEPS.shrink() -- уменьшенные копии, по одной за кадр
    local last = job.levels[#job.levels]
    if last[2] > 1 and #job.levels < 10 then
        job.levels[#job.levels + 1] = { smaller(last[1], last[2], last[3]) }
        return
    end
    local made = draw.picture('A8', job.levels)
    if not made then error('memory', 0) end
    d3d.release(texture)
    texture = made
    -- контур: столбики, где машины нет, берут высоту соседа; одинокий выступ вроде антенны срезаем
    local next_, top = shot.next, {}
    for i = 0, COLUMNS - 1 do
        local y = job.top[i]
        if y == math.huge then y = i > 0 and top[i] or GROUND - 60 end
        local left, right = job.top[max(0, i - 1)], job.top[min(COLUMNS - 1, i + 1)]
        if left ~= math.huge and right ~= math.huge and y < min(left, right) - 25 then y = (left + right) / 2 end
        top[i + 1] = y
    end
    next_.top, next_.x0, next_.x1, next_.ground, next_.texture = top, job.from, job.till, GROUND, texture
    local function edge(u) return top[max(1, min(COLUMNS, floor(u * COLUMNS)))] end
    next_.head = { job.till - 26, GROUND + (edge(0.93) - GROUND) * 0.62 }
    next_.tail = { job.from + 20, GROUND + (edge(0.09) - GROUND) * 0.66 }
    shot.now, shot.next, shot.state, misses = next_, nil, 'ready', 0
    forget()
end

-- owner: чья это машина, car: функция, что вернёт её адрес. Прошлый снимок той же машины остаётся, пока не готов новый.
function shot.take(owner, car)
    if misses >= 3 then return end
    forget()
    job = { car = car, step = 'read' }
    if shot.owner ~= owner then shot.now = nil end
    shot.owner, shot.state = owner, 'work'
end

-- Один шаг за кадр. Не вышло: спидометр покажет запасную картинку, а причина будет в журнале.
function shot.step()
    if not job then return end
    local ok, why = pcall(STEPS[job.step])
    if ok then return end
    U.log('снимок машины: ' .. tostring(why))
    misses = why == 'другая игра' and 3 or misses + 1
    shot.now, shot.next, shot.state = nil, nil, 'off' -- эту машину больше не трогаем
    forget()
end

-- Как машина сейчас выглядит: модель и краска одной строкой. Перекрасили, и строка другая. nil: не прочитать.
function shot.look(car)
    if car < 0x10000 or not G.win.readable(car, 0x5A0) then return end
    return ('%x %x %x'):format(u32(car + CLUMP), u32(car + COLORS), u32(car + REMAP))
end

function shot.busy() return job ~= nil end
function shot.tired() return misses >= 3 end -- не выходит раз за разом: больше не пробуем
function shot.free()
    forget()
    d3d.release(texture)
    texture, shot.now, shot.next, shot.owner, shot.state = nil, nil, nil, nil, 'none'
end

for _, fn in ipairs { parts, name, wheelName, paint, forget, shot.step, shot.free, STEPS.read, STEPS.expose, STEPS.shrink } do jit.off(fn) end
jit.off(expose, true)
return shot
