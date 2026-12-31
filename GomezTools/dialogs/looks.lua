-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Стили окон Аризоны. Каждый это набор цветов и узор, из них собирается CSS для страницы, а меню рисует по ним образцы.
-- Узоры строятся здесь же, картинок нет. Движения в стилях нет нарочно: браузер игры рисует процессором, и вечная анимация
-- стоила бы кадров. Снег и листья рисует игра, см. season.lua.
local G = ...
local U = G.util
local floor, sin, cos, rad = math.floor, math.sin, math.cos, math.rad

local looks = {}

----------------------------------------------------------------------- мелочи для CSS

local function hex(rgb, alpha)
    if not alpha or alpha >= 1 then return ('#%06x'):format(rgb) end
    return ('#%06x%02x'):format(rgb, floor(U.clamp(alpha, 0, 1) * 255 + 0.5))
end
local function px(n) return ('calc(%g*var(--u))'):format(n) end -- пиксель самой Аризоны: растёт вместе с окном

local CODES = { ['%'] = '%25', ['#'] = '%23', ['<'] = '%3C', ['>'] = '%3E', ['"'] = "'" }
local function svg(w, h, body)
    local text = ("<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 %g %g'>%s</svg>"):format(w, h, body)
    return 'url("data:image/svg+xml,' .. text:gsub('[%%#<>"]', CODES) .. '")'
end
local function n(value) return (('%.1f'):format(value):gsub('%.0$', '')) end

-- Узор в углу окна. at: 'top:..;right:..', z: под содержимым окна, но над его фоном.
local function sticker(which, at, w, h, picture, more)
    return ('.dialog::%s{content:"";position:absolute;pointer-events:none;z-index:-1;%s;width:%s;height:%s;background:%s center/100%% 100%% no-repeat;%s}')
        :format(which, at, px(w), px(h), picture, more or '')
end

------------------------------------------------------------------------------- узоры

-- Случайность одна и та же каждый раз: узор не должен меняться от запуска к запуску.
local function dice(seed)
    return function(low, high)
        seed = (seed * 16807) % 2147483647
        return low + (high - low) * (seed / 2147483647)
    end
end

-- Иней растёт из угла (0, 0) вправо и вниз. В окне он стоит справа сверху и слева снизу: слева сверху заголовок.
local function frost(size, seed)
    local roll, main, thin = dice(seed), {}, {}
    local function line(to, x, y, turn, long)
        to[#to + 1] = ('M%s %sL%s %s'):format(n(x), n(y), n(x + cos(turn) * long), n(y + sin(turn) * long))
    end
    for _, one in ipairs { { 5, 0.97 }, { 24, 0.62 }, { 45, 0.8 }, { 66, 0.55 }, { 85, 0.9 } } do
        local turn, long = rad(one[1] + roll(-2, 2)), size * one[2]
        line(main, 0, 0, turn, long)
        local at = long * 0.24
        while at < long * 0.95 do -- перья, как у настоящего инея: у корня длиннее, к концу короче
            local feather = (long - at) * 0.34 + 3
            for side = -1, 1, 2 do line(thin, cos(turn) * at, sin(turn) * at, turn + side * rad(38), feather * roll(0.75, 1.1)) end
            at = at + roll(6, 8.5)
        end
    end
    return ("<g fill='none' stroke='#e6f6ff' stroke-linecap='round'><path stroke-width='1.5' stroke-opacity='.5' d='%s'/><path stroke-width='1' stroke-opacity='.3' d='%s'/></g>")
        :format(table.concat(main), table.concat(thin))
end

local PETAL = 'M0 0C-6 -3 -7.5 -10 -3.2 -13.6L0 -11.2L3.2 -13.6C7.5 -10 6 -3 0 0Z'
local function blossom(x, y, k, turn, tint, heart)
    local out = {}
    for i = 0, 4 do out[#out + 1] = ("<path transform='rotate(%d)' d='%s'/>"):format(i * 72, PETAL) end
    local rays = {}
    for i = 0, 4 do
        local a = rad(i * 72 + 36)
        rays[#rays + 1] = ('M0 0L%s %s'):format(n(sin(a) * 5), n(-cos(a) * 5))
    end
    return ("<g transform='translate(%s %s) rotate(%d) scale(%s)'><g fill='%s' stroke='%s' stroke-opacity='.35' stroke-width='.6'>%s</g><path d='%s' stroke='%s' stroke-width='.9' stroke-linecap='round'/><circle r='1.7' fill='%s'/></g>")
        :format(n(x), n(y), turn, ('%.2f'):format(k), tint, heart, table.concat(out), table.concat(rays), heart, heart)
end

-- Ветка сакуры: тянется справа налево вдоль верхнего края и немного свисает за него.
local function branch()
    local wood = "<g fill='none' stroke='#5b3340' stroke-linecap='round'><path stroke-width='5' d='M232 30C204 24 184 34 158 27'/><path stroke-width='3.2' d='M158 27C132 20 112 30 84 24'/>" ..
        "<path stroke-width='2' d='M84 24C66 20 50 26 32 21M186 31C180 44 166 50 156 62M124 25C116 14 104 11 96 5M206 26C202 14 192 10 188 3'/></g>"
    local flowers = { { 212, 30, 1.05, 10, 1 }, { 186, 20, 0.9, 40, 2 }, { 160, 34, 1.12, 5, 1 }, { 156, 62, 0.8, 60, 2 }, { 128, 20, 0.95, 25, 2 }, { 97, 7, 0.72, 0, 1 },
        { 106, 30, 0.86, 50, 1 }, { 76, 20, 0.92, 15, 2 }, { 50, 26, 0.72, 35, 1 }, { 30, 20, 0.58, 0, 2 }, { 188, 5, 0.62, 20, 1 }, { 176, 47, 0.66, 30, 1 } }
    local out = { wood }
    for _, f in ipairs(flowers) do out[#out + 1] = blossom(f[1], f[2], f[3], f[4], f[5] == 1 and '#ffc9de' or '#ff9fc6', '#c2386f') end
    return svg(232, 78, table.concat(out))
end

local LEAF = 'M0 0C5 -4 7 -12 0 -22C-7 -12 -5 -4 0 0Z'
local function vine()
    local out = { "<path d='M226 14C196 6 176 26 146 18S96 8 70 20S30 24 8 14' fill='none' stroke='#5f8f45' stroke-width='2.4' stroke-linecap='round'/>" }
    local leaves = { { 214, 11, 150, 0.92, 1 }, { 204, 9, 20, 0.8, 2 }, { 186, 15, 200, 1, 3 }, { 172, 20, -10, 0.9, 1 }, { 156, 20, 165, 1.05, 2 }, { 140, 17, 25, 0.86, 3 }, { 124, 14, 205, 0.95, 1 },
        { 108, 13, -20, 0.8, 2 }, { 92, 14, 160, 0.98, 3 }, { 76, 18, 15, 0.8, 1 }, { 60, 21, 195, 0.86, 2 }, { 42, 21, -25, 0.7, 3 }, { 26, 19, 150, 0.72, 1 }, { 10, 14, -80, 0.7, 2 } }
    local tints = { '#8fd15a', '#6bb544', '#b6e87a' }
    for _, l in ipairs(leaves) do
        out[#out + 1] = ("<g transform='translate(%d %d) rotate(%d) scale(%g)'><path d='%s' fill='%s'/><path d='M0 -1V-18M0 -7L3 -10M0 -7L-3 -10M0 -12L2.4 -14.6M0 -12L-2.4 -14.6' stroke='#24481c' stroke-opacity='.55' stroke-width='.9' fill='none'/></g>")
            :format(l[1], l[2], l[3], l[4], LEAF, tints[l[5]])
    end
    return svg(228, 46, table.concat(out))
end

-- Бот проекта, буква «G» с глазами: форма та же, что в core\logo.lua.
local function bot(ink, inkAlpha, eye, eyeAlpha)
    return svg(33, 33, ("<g fill='none' stroke-width='3.4' stroke-linecap='round' stroke-linejoin='round'><path stroke='%s' stroke-opacity='%g' d='M25 1.7H12.8A11 11 0 0 0 1.7 12.8V20.2A11 11 0 0 0 12.8 31.3H20.2A11 11 0 0 0 31.3 20.2V18.8M31.3 18.8H20'/>" ..
        "<path stroke='%s' stroke-opacity='%g' d='M11.8 11.4V15M20.6 11.4V15'/></g>"):format(ink, inkAlpha, eye, eyeAlpha))
end

local function corner(turn) -- ступенчатый уголок в духе ар-деко
    return svg(40, 40, ("<g transform='rotate(%d 20 20)' fill='none' stroke='#e7bf66'><path stroke-width='1.6' d='M1 38V12L12 1H38'/><path stroke-width='1' stroke-opacity='.6' d='M6 30V15L15 6H30M11 22V18L18 11H22'/></g>"):format(turn))
end

------------------------------------------------------------------------------- стили

-- back, title, item, active, accent, main, on, second: цвета, из них же рисуется образец в меню.
-- bg, primary: то же градиентом. edge: рамка и её прозрачность. more(look): узор и всё особенное.
looks.list = {
    { id = 'gomez', name = 'Гомез', about = 'Фирменный: цвет берёт у HUD, в углу бот', back = 0x15171C, title = 0xFFFFFF, item = 0x1F2229, active = 0x1B3A42, accent = 0x00E5FF, main = 0x00E5FF, on = 0x15171C, second = 0x2A2E36, live = true,
        bg = 'linear-gradient(160deg,#1c1f26f5,#101216f7)', edge = { 0xFFFFFF, 0.10 }, round = 10,
        more = function(l)
            return ('.dialog::before{content:"";position:absolute;pointer-events:none;z-index:-1;left:0;right:0;top:0;height:%s;border-radius:%s %s 0 0;background:linear-gradient(90deg,%s,%s 70%%)}'):format(px(2.5), px(10), px(10), hex(l.accent), hex(l.accent, 0))
                .. sticker('after', 'right:' .. px(14) .. ';bottom:' .. px(12), 118, 118, bot('#ffffff', 0.055, hex(l.accent), 0.3))
                .. ('.dialog-list-loop__list-item--active,.dialog-list-loop__list-item--active:hover{box-shadow:inset %s 0 0 %s}'):format(px(3), hex(l.accent))
        end },
    { id = 'frost', name = 'Иней', about = 'Лёд и морозный узор по углам', back = 0x0E2438, title = 0xEAF7FF, item = 0x173450, active = 0x2F5F86, accent = 0x9FDCFF, main = 0xC9EAFF, on = 0x0A2036, second = 0x1D3D5A,
        bg = 'linear-gradient(165deg,#081626f7,#102b45f5 60%,#1c4568f5)', primary = 'linear-gradient(180deg,#f6fcff,#a3d9ff)', edge = { 0xBFE6FF, 0.42 }, round = 12,
        more = function()
            return '.dialog{--gt-ice:' .. svg(120, 120, frost(118, 7)) .. '}' .. sticker('before', 'right:0;top:0', 150, 150, 'var(--gt-ice)', 'transform:scaleX(-1);border-radius:' .. px(12) .. ' 0 0 0;') ..
                sticker('after', 'left:0;bottom:0', 150, 150, 'var(--gt-ice)', 'transform:scaleY(-1);border-radius:' .. px(12) .. ' 0 0 0;')
        end },
    { id = 'sakura', name = 'Сакура', about = 'Ветка в цвету над окном', back = 0x2A1322, title = 0xFFE3EF, item = 0x3B1C30, active = 0x6B2F50, accent = 0xFF9CC6, main = 0xFFB2D2, on = 0x3A0F25, second = 0x47233A,
        bg = 'linear-gradient(160deg,#1b0c17f7,#331428f5 65%,#481b36f5)', primary = 'linear-gradient(180deg,#ffdbe9,#ff8fbe)', edge = { 0xFFB7D5, 0.32 }, round = 14,
        more = function() return sticker('after', 'right:' .. px(26) .. ';top:' .. px(-24), 196, 66, branch()) end },
    { id = 'leaves', name = 'Листва', about = 'Летний лес и лоза по верхнему краю', back = 0x10241A, title = 0xEEFBE4, item = 0x1A3524, active = 0x3A6B35, accent = 0xA8E063, main = 0xA9DF66, on = 0x10240F, second = 0x23442F,
        bg = 'linear-gradient(165deg,#0a1610f7,#122b1cf5 60%,#1d4229f5)', primary = 'linear-gradient(180deg,#d4f792,#7cc94a)', edge = { 0xA5E07A, 0.28 }, round = 12,
        more = function() return sticker('after', 'right:' .. px(30) .. ';top:' .. px(-19), 190, 38, vine()) end },
    { id = 'neon', name = 'Неон', about = 'Срезанные углы и две краски', back = 0x0C0818, title = 0xFFFFFF, item = 0x170F2C, active = 0x3D1457, accent = 0xFF2BD6, main = 0xC32CF0, on = 0xFFFFFF, second = 0x1B1535,
        bg = 'repeating-linear-gradient(0deg,#ffffff06 0 1px,#0000 1px 5px),linear-gradient(150deg,#0a0716f9,#140a2af9)', primary = 'linear-gradient(90deg,#ff2bd6,#8a3cff 55%,#00a8ff)', edge = { 0xFF2BD6, 0.5 }, round = 3, bare = true,
        more = function(l)
            local cut = ('clip-path:polygon(0 0,calc(100%% - %s) 0,100%% %s,100%% 100%%,%s 100%%,0 calc(100%% - %s))'):format(px(18), px(18), px(18), px(18))
            return ('.dialog::before,.dialog::after{content:"";position:absolute;pointer-events:none;z-index:-1;%s}.dialog::before{inset:0;background:linear-gradient(120deg,#ff2bd6,#7a3cff 50%%,#00e5ff)}.dialog::after{inset:1.5px;background:%s}')
                    :format(cut, l.bg)
                .. '.dialog__header-text{text-shadow:1.5px 0 #00e5ffcc,-1.5px 0 #ff2bd6cc}'
                .. ('.dialog-list-loop__list-item--active,.dialog-list-loop__list-item--active:hover{background:linear-gradient(90deg,#ff2bd666,#7a3cff26);box-shadow:inset %s 0 0 #00e5ff}'):format(px(3))
        end },
    { id = 'gold', name = 'Золото', about = 'Чёрный с золотом и двойной рамкой', back = 0x15110B, title = 0xF3D58F, item = 0x221C12, active = 0x55431F, accent = 0xE7BF66, main = 0xE3BC64, on = 0x241A08, second = 0x2C2417,
        bg = 'radial-gradient(120% 90% at 50% 0,#2a2113f7,#0d0b08f9 70%)', primary = 'linear-gradient(180deg,#fae7ae,#c99a40)', edge = { 0xE7BF66, 0.65 }, round = 4,
        more = function()
            -- четыре уголка одним рисунком не повернуть: два по диагонали и их отражение
            local one, back = corner(0), corner(180)
            return ('.dialog::before,.dialog::after{content:"";position:absolute;pointer-events:none;z-index:-1;inset:%s;background:%s 0 0/%s %s no-repeat,%s 100%% 100%%/%s %s no-repeat}.dialog::after{transform:scaleX(-1)}')
                :format(px(4), one, px(30), px(30), back, px(30), px(30))
        end },
    { id = 'classic', name = 'Классика', about = 'Как старые диалоги SA-MP', back = 0x0A0A0A, title = 0xFFFFFF, item = 0x111111, active = 0x7A2020, accent = 0xC8C8C8, main = 0x3A3A3A, on = 0xFFFFFF, second = 0x2B2B2B, flat = true,
        bg = '#000000c9', edge = { 0xFFFFFF, 0.16 }, round = 0,
        more = function()
            return ('.dialog,.dialog *{border-radius:0!important}.dialog__header{background:#000000d9;padding:%s %s;margin-bottom:%s}'):format(px(7), px(10), px(10))
                .. '.dialog__header-text,.dialog-list-loop__list-item,.dialog-info__description,.dialog-text__description,.dialog-password__description,.dialog__button,.dialog-tab-list-headers__header,.dialog-tab-list-headers__header-item,.dialog-input__field{font-family:Arial,sans-serif;text-transform:none;font-weight:700;color:#fff}'
                .. ('.dialog__header-text{font-size:%s}'):format(px(14))
                .. '.dialog-tab-list-headers__header,.dialog-tab-list-headers__header-item{color:#a9c4e4}'
                .. '.dialog-list-loop__list-item{background:none;box-shadow:none}.dialog-list-loop__list{gap:0}'
                .. ('.dialog__button{height:%s}'):format(px(32))
        end },
    { id = 'reborn', name = 'Reborn', about = 'Синий с красным, как в моде elyrin', back = 0x111111, title = 0xFFFFFF, item = 0x1A1A1A, active = 0x002E53, accent = 0x3D8FD1, main = 0x004C8A, on = 0xFAF9F6, second = 0x800000, secondInk = 0xFAF9F6, hover = 0x001322, flat = true,
        bg = '#111111', edge = { 0xFFFFFF, 0.08 }, round = 10 },
}

looks.byId = {}
for _, look in ipairs(looks.list) do looks.byId[look.id] = look end

-- Свои цвета: какие есть и какими были сначала.
looks.OWN = { back = '15171C', solid = 95, title = 'FFFFFF', item = '1F2229', active = '1B3A42', hover = '262A33', main = '00E5FF', on = '15171C', second = '2A2E36', secondInk = 'FFFFFF', accent = '00E5FF', round = 10 }
looks.COLORS = { { 'back', 'Фон окна' }, { 'title', 'Заголовок' }, { 'item', 'Строка списка' }, { 'hover', 'Строка под курсором' }, { 'active', 'Выбранная строка' }, { 'main', 'Первая кнопка' }, { 'on', 'Текст первой кнопки' },
    { 'second', 'Вторая кнопка' }, { 'secondInk', 'Текст второй кнопки' }, { 'accent', 'Рамка полей и панель сбоку' } }

local function number(text, fallback) return tonumber(tostring(text):match('^%x%x%x%x%x%x$') or '', 16) or fallback end

-- Стиль, готовый к рисованию: свой собран из настроек, у «Гомеза» цвет HUD.
function looks.get(cfg)
    if cfg.look == 'own' then
        local look = { id = 'own', round = U.clamp(tonumber(cfg.own.round) or 10, 0, 30), flat = true }
        for _, one in ipairs(looks.COLORS) do look[one[1]] = number(cfg.own[one[1]], tonumber(looks.OWN[one[1]], 16)) end
        look.bg = hex(look.back, U.clamp(tonumber(cfg.own.solid) or 95, 30, 100) / 100)
        look.edge = { 0xFFFFFF, 0.1 }
        return look
    end
    local base = looks.byId[cfg.look]
    return base and looks.tuned(base)
end

function looks.tuned(base)
    if not base.live then return base end
    local accent = G.theme.accent
    return setmetatable({ accent = accent, main = accent, on = G.theme.onaccent, active = G.theme.mix(0x1C1F26, accent, 0.2) }, { __index = base })
end

-- Взять готовый стиль за основу своего.
function looks.copy(base, own)
    local look = looks.tuned(base)
    for _, one in ipairs(looks.COLORS) do
        local value = look[one[1]]
        if one[1] == 'hover' then value = value or G.theme.mix(look.item, look.active, 0.4) end
        own[one[1]] = ('%06X'):format(value or 0xFFFFFF)
    end
    own.round = look.round
end

-------------------------------------------------------------------------------- CSS

local function rule(out, selector, ...) out[#out + 1] = selector .. '{' .. table.concat({ ... }, ';') .. '}' end

local TEXT  = '.dialog-info__description,.dialog-text__description,.dialog-password__description,.dialog-text__additional-label,.dialog-pay-tax__description,.dialog-money__title,.dialog-money__input-title'
local INPUT = '.dialog-input__field:not([type=password]),.dialog-textarea__field,.dialog-list__search-field,.dialog-player-select__input'
local HEADS = '.dialog-tab-list-headers__header,.dialog-tab-list-headers__header-item'
local FIELD = '.dialog-input,.dialog-textarea,.dialog-list__search,.dialog-player-select__input-wrap'

-- Размер текста игрок уже выбрал в настройках игры, здесь проценты от него.
local function sized(out, selector, less, percent)
    if percent == 100 then return end
    rule(out, selector, ('font-size:calc((var(--dialog-font-size) - %d)*.0520833vw*%g)'):format(less, percent / 100))
end

function looks.css(cfg)
    local out, look = {}, looks.get(cfg)
    if look then
        local line = hex(look.edge[1], look.edge[2])
        local soft = hex(look.accent, 0.16)
        rule(out, '.dialog', look.bare and 'background:none' or 'background:' .. look.bg, 'border-radius:' .. px(look.round),
            look.bare and 'box-shadow:none' or 'box-shadow:inset 0 0 0 1px ' .. line .. ',0 ' .. px(10) .. ' ' .. px(34) .. ' #0006',
            '--gt-back:' .. look.bg, '--gt-edge:' .. line, '--gt-accent:' .. hex(look.accent), '--gt-main:' .. (look.primary or hex(look.main)), '--gt-on:' .. hex(look.on),
            '--gt-item:' .. hex(look.item, 0.8), '--gt-line:' .. soft)
        rule(out, '.dialog__header-text', 'color:' .. hex(look.title))
        rule(out, '.dialog-list-loop__list-item', 'background:' .. hex(look.item, look.flat and 1 or 0.72), 'box-shadow:inset 0 0 0 1px ' .. soft, 'border-radius:' .. px(math.min(look.round, 7)))
        rule(out, '.dialog-list-loop__list-item:hover', 'background:' .. (look.hover and hex(look.hover) or hex(look.active, 0.45)))
        rule(out, '.dialog-list-loop__list-item--active,.dialog-list-loop__list-item--active:hover,.dialog-list-loop__list-item--hovered', 'background:' .. hex(look.active, look.flat and 1 or 0.85), 'box-shadow:inset 0 0 0 1px ' .. hex(look.accent, 0.55))
        rule(out, '.dialog__button', 'border-radius:' .. px(math.min(look.round, 9)))
        rule(out, '.dialog__button--primary:not(.dialog__button--disabled)', 'background:' .. (look.primary or hex(look.main)), 'color:' .. hex(look.on))
        rule(out, '.dialog__button--secondary:not(.dialog__button--disabled)', 'background:' .. hex(look.second, look.flat and 1 or 0.85), 'color:' .. hex(look.secondInk or 0xFFFFFF), 'box-shadow:inset 0 0 0 1px ' .. soft)
        rule(out, FIELD, 'background:' .. hex(look.item, 0.85), 'box-shadow:inset 0 0 0 1px ' .. hex(look.accent, 0.28))
        rule(out, '.dialog-input:focus-within,.dialog-textarea:focus-within,.dialog-list__search:focus-within,.dialog-player-select__input-wrap:focus-within,.dialog-player-select__input-wrap--open', 'box-shadow:inset 0 0 0 1px ' .. hex(look.accent))
        rule(out, '.dialog-list__search:focus-within .dialog-list__search-icon', 'color:' .. hex(look.accent))
        rule(out, '.dialog-widget-tabs-tab--active,.dialog-history__tab--active,.dialog-pay-tax__multi-content-checkbox--checked', 'background:' .. hex(look.main), 'color:' .. hex(look.on))
        rule(out, '.dialog-list-loop__list::-webkit-scrollbar-thumb,.dialog-info__description::-webkit-scrollbar-thumb,.dialog-text__description::-webkit-scrollbar-thumb', 'background:' .. hex(look.accent, 0.7))
        if look.more then out[#out + 1] = look.more(look) end
    end
    sized(out, TEXT, 0, cfg.size.text)
    sized(out, INPUT, 0, cfg.size.input)
    sized(out, HEADS, 3, cfg.size.heads)
    if cfg.size.list ~= 100 then
        sized(out, '.dialog-list-loop__list-item', 2, cfg.size.list)
        rule(out, '.dialog-list-loop__list-item', 'min-height:' .. px(30 * math.max(cfg.size.list / 100, 0.8)))
    end
    if not cfg.icons then rule(out, '.dialog__button-icon', 'display:none') end
    return table.concat(out)
end

return looks
