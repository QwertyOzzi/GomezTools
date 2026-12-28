-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Единый вид всего проекта. Цвета и отступы взяты из меню Arizona HUD 3.0,
-- поэтому меню, остров OBS, баннер и уведомления выглядят как его часть.
local G = ...

local theme = {
    bg      = 0x15171C, -- фон окна
    surface = 0x1C1F25, -- поля, кнопки, карточки
    raised  = 0x23272F, -- то же под курсором
    line    = 0x2A2E36, -- разделители и рамки
    text    = 0xE4E6EA,
    text2   = 0xA9AFBA, -- подписи
    text3   = 0x747A85, -- выключенное
    ok      = 0x5BBE7A,
    warn    = 0xD9A84E,
    err     = 0xD9534F,
    accent  = 0x00E5FF, -- меняется вместе с цветом HUD
    onaccent = 0x15171C,
    white   = 0xFFFFFF,
    black   = 0x000000,
    alpha   = 1,        -- общая прозрачность того, что рисуется сейчас
}

-- Те же шесть цветов, что в меню HUD, под теми же именами.
theme.ACCENTS = {
    { id = 'amethyst', name = 'Аметист', rgb = 0xB18CFF },
    { id = 'blood',    name = 'Кровь',   rgb = 0xFF3B55 },
    { id = 'ice',      name = 'Лёд',     rgb = 0x00E5FF },
    { id = 'gold',     name = 'Золото',  rgb = 0xF2C46B },
    { id = 'toxic',    name = 'Токсик',  rgb = 0x7DFF9A },
    { id = 'neon',     name = 'Неон',    rgb = 0xFF2BD6 },
}

local floor = math.floor

local function parts(rgb)
    return floor(rgb / 65536) % 256, floor(rgb / 256) % 256, rgb % 256
end
theme.parts = parts

-- Имя цвета или число 0xRRGGBB -> число ImU32 (0xAABBGGRR).
function theme.u32(color, alpha)
    local r, g, b = parts(theme[color] or color)
    local a = floor(math.max(0, math.min((alpha or 1) * theme.alpha, 1)) * 255 + 0.5)
    return a * 16777216 + b * 65536 + g * 256 + r
end

function theme.vec(color, alpha)
    local r, g, b = parts(theme[color] or color)
    return r / 255, g / 255, b / 255, alpha or 1
end

function theme.mix(from, to, part)
    local r1, g1, b1 = parts(theme[from] or from)
    local r2, g2, b2 = parts(theme[to] or to)
    local function m(a, b) return floor(a + (b - a) * part + 0.5) end
    return m(r1, r2) * 65536 + m(g1, g2) * 256 + m(b1, b2)
end

-- Глаза бота: цвет проекта, но спокойнее. Нужен и меню, и плашкам в чате.
function theme.eye() return theme.mix(theme.mix('accent', 'white', 0.4), 0x8B98A5, 0.25) end

-- Цвет для чата: {00E5FF}
function theme.tag(color) return ('{%06X}'):format(theme[color] or color) end

local function light(rgb)
    local r, g, b = parts(rgb)
    return (0.299 * r + 0.587 * g + 0.114 * b) / 255
end

function theme.setAccent(rgb)
    if theme.accent == rgb then return end
    theme.accent = rgb
    theme.onaccent = light(rgb) > 0.45 and 0x15171C or 0xFFFFFF
    theme.changed = true -- меню перекрасит стандартные элементы
end

function theme.byName(id)
    for _, item in ipairs(theme.ACCENTS) do if item.id == id then return item end end
end

-- 'hud' в настройках: берём цвет, выбранный во вкладке HUD.
theme.config = G.store.section('common', { accent = 'hud', scale = 100, menu = 0, toasts = true, greeting = true, plates = true, adverts = true, advertStyle = 'window', snow = 'winter', motion = true, blur = 'light' })

-- Раньше размер был один на всё. Меню при нём мелкое, издалека не прочитать, поэтому своё оно начинает с четверти больше.
if theme.config.menu == 0 then theme.config.menu = math.min(200, floor(theme.config.scale * 1.25 / 5 + 0.5) * 5) end

function theme.refresh()
    local id = theme.config.accent
    if id == 'hud' then
        local hud = G.byId.hud
        id = hud and hud.theme and hud.theme() or 'ice'
    end
    local item = theme.byName(id) or theme.byName('ice')
    theme.setAccent(item.rgb)
    theme.current = item
end

return theme
