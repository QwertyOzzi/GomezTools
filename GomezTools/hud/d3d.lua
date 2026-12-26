-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Direct3D 9 из Lua: номера функций и как их звать. Общее для рисования спидометров (cosmo_draw.lua) и снимка машины (carshot.lua).
local ffi = require 'ffi'

-- Номера функций в таблицах Direct3D 9. Меняться они не могут, на них держатся все программы.
local function kind(text) return ffi.typeof('long (__stdcall *)(void *' .. text .. ')') end
local DEVICE = {
    state        = { 3,   kind '' },
    backBuffer   = { 18,  kind ', unsigned int, unsigned int, int, void **' },
    texture      = { 23,  kind ', unsigned int, unsigned int, unsigned int, unsigned long, int, int, void **, void *' },
    vertices     = { 26,  kind ', unsigned int, unsigned long, unsigned long, int, void **, void *' },
    surface      = { 28,  kind ', unsigned int, unsigned int, int, int, unsigned long, int, void **, void *' },
    depthSurface = { 29,  kind ', unsigned int, unsigned int, int, int, unsigned long, int, void **, void *' },
    readBack     = { 32,  kind ', void *, void *' },
    stretch      = { 34,  kind ', void *, const void *, void *, const void *, int' },
    clear        = { 43,  kind ', unsigned long, const void *, unsigned long, unsigned long, float, unsigned long' },
    primitives   = { 81,  kind ', int, unsigned int, unsigned int' },
    indexed      = { 84,  kind ', int, unsigned int, unsigned int, unsigned int, const void *, int, const void *, unsigned int' },
    vertexConstants = { 94, kind ', unsigned int, const float *, unsigned int' },
    stream       = { 100, kind ', unsigned int, void *, unsigned int, unsigned int' },
    plain        = { 36,  kind ', unsigned int, unsigned int, int, int, void **, void *' },
    setTarget    = { 37,  kind ', unsigned long, void *' },
    getTarget    = { 38,  kind ', unsigned long, void **' },
    setDepth     = { 39,  kind ', void *' },
    getDepth     = { 40,  kind ', void **' },
    begin        = { 41,  kind '' },
    finish       = { 42,  kind '' },
    setView      = { 47,  kind ', const void *' },
    render       = { 57,  kind ', int, unsigned long' },
    block        = { 59,  kind ', int, void **' },
    setTexture   = { 65,  kind ', unsigned long, void *' },
    sampler      = { 69,  kind ', unsigned long, int, unsigned long' },
    triangles    = { 83,  kind ', int, unsigned int, const void *, unsigned int' },
    layout       = { 86,  kind ', const void *, void **' },
    setLayout    = { 87,  kind ', void *' },
    vertex       = { 91,  kind ', const void *, void **' },
    setVertex    = { 92,  kind ', void *' },
    pixel        = { 106, kind ', const void *, void **' },
    setPixel     = { 107, kind ', void *' },
    constants    = { 109, kind ', unsigned int, const float *, unsigned int' },
}
local ADD, RELEASE = { 1, kind '' }, { 2, kind '' }

local pointers = ffi.typeof('void ***')
local function method(object, about) return ffi.cast(about[2], ffi.cast(pointers, object)[0][about[1]]) end
local function release(object) if object ~= nil then method(object, RELEASE)(object) end end

local box = ffi.new('void *[1]')
local function taken(result) -- что вернула функция создания
    if result < 0 or box[0] == nil then return nil end
    local object = box[0]
    box[0] = nil
    return object
end

local d3d = { DEVICE = DEVICE, method = method, release = release, box = box, taken = taken }
function d3d.keep(object) method(object, ADD)(object) end -- ещё одна ссылка: пока держим, никто не удалит
-- у отдельных вещей: снимок настроек, поверхность, картинка, вершины
d3d.APPLY = { 5, kind '' }
d3d.ABOUT = { 12, kind ', void *' }
d3d.LOCK, d3d.UNLOCK = { 19, kind ', unsigned int, void *, const void *, unsigned long' }, { 20, kind ', unsigned int' }
d3d.LOCK_SURFACE, d3d.UNLOCK_SURFACE = { 13, kind ', void *, const void *, unsigned long' }, { 14, kind '' }
d3d.BIND, d3d.UNBIND = { 11, kind ', unsigned int, unsigned int, void **, unsigned long' }, { 12, kind '' }
for _, fn in ipairs { method, release, taken, d3d.keep } do jit.off(fn, true) end
return d3d
