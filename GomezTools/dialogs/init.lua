-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Блок «Диалоги»: стиль окон Аризоны, размер текста в них и снег, сакура или листья вокруг. И свой таймер действия.
-- Мысль перекрашивать диалоги из мода Arizona Dialog Reborn (автор elyrin), код и стили свои.
local G = ...
local U, E, window = G.util, G.events, G.window

local M = {}
M.looks = G.load('dialogs/looks')
local looks = M.looks

-- Настройки прежнего мода: его цвета становятся своим стилем.
G.legacy.import('dialogs', 'Arizona Dialog Reborn', function()
    local old = G.legacy.ini('config\\Arizona-Dialog-Reborn.ini')
    local main = old and old.main
    if not main then return end
    local function color(key, fallback)
        local hex = tostring(main[key] or ''):match('^#?(%x+)%s*$') or ''
        if #hex == 3 then hex = hex:gsub('%x', '%0%0') end
        return #hex == 6 and hex:upper() or fallback
    end
    local function percent(key) return U.clamp(U.round((tonumber(main[key]) or 13) / 13 * 20) * 5, 70, 200) end
    local own = U.copy(looks.OWN)
    own.back, own.solid = color('dialog_background_color', '111111'), 100
    own.main, own.on = color('button_primary_color_background', '004C8A'), color('button_primary_color', 'FAF9F6')
    own.second, own.secondInk = color('button_secondary_color_background', '800000'), color('button_secondary_color', 'FAF9F6')
    own.active, own.hover, own.item = color('button_dialog_color', '002E53'), color('button_dialog_color_hover', '001322'), '1A1A1A'
    own.accent = own.main
    return { look = 'own', own = own, icons = false, size = { text = percent('font_size'), list = percent('font_size'), heads = percent('dialog_header_items'), input = percent('font_size_dialog_input') } }
end)

local cfg = G.store.section('dialogs', {
    look = 'gomez', own = looks.OWN, size = { text = 100, list = 100, heads = 100, input = 100 }, icons = true,
    effect = 'auto', power = 'light', place = 'window', settle = true,
    ring = { look = 'comet', size = 100, place = 'center', ink = 'own', name = true, aura = 'usual', force = 'most', flash = true, shake = true },
})
M.cfg = cfg
if cfg.look ~= 'off' and cfg.look ~= 'own' and not looks.byId[cfg.look] then cfg.look = 'gomez' end

M.season = G.load('dialogs/season', M)
M.ring = G.load('dialogs/ring', M)
if cfg.ring.look ~= 'off' and not M.ring.look.byId[cfg.ring.look] then cfg.ring.look = 'comet' end

------------------------------------------------------------------------- на страницу

local due, accent = 0, nil
-- Ползунок шлёт правки десятками, странице хватит последней.
function M.changed() due = os.clock() + 0.35 end

local function send()
    accent = G.theme.accent
    local css = looks.css(cfg)
    window.set('dialogs', 'css', css ~= '' and css or nil)
    window.set('dialogs', 'place', M.season.current(cfg) ~= 'off' or nil)
    window.set('ring', 'css', M.ring.css())
end

local function tick(now)
    if due and now >= due then due = nil send() end
    if accent ~= G.theme.accent and cfg.look == 'gomez' then M.changed() accent = G.theme.accent end -- цвет HUD сменили
end

G.overlay.add('dialogs', 'снег у диалога', M.season.when, M.season.frame)
G.overlay.add('dialogs', 'таймер действия', M.ring.when, M.ring.frame)

--------------------------------------------------------------------------- пример окна

local SAMPLE = 32651 -- у сервера таких номеров нет. Ответ на это окно дальше нас не уходит
local TEXT = '{FFFFFF}Название\t{FFFFFF}Количество\t{FFFFFF}Цена\nАптечка\t{7DFF9A}12 шт.\t{9ACD32}$15.000\nЛарец организации\t{FFD700}3 шт.\t{9ACD32}$240.000\nТочильный камень\t{7DFF9A}48 шт.\t{9ACD32}$9.500\nСемейный талон\t{FF6347}нет\t{9ACD32}$31.000\nСеребряная рулетка\t{7DFF9A}7 шт.\t{9ACD32}$87.500'

local sample = 0
function M.sample()
    if window.busy() or window.at then G.toast.show('Сначала закрой открытый диалог', 'warn') return end
    G.menu.hide()
    sample = os.clock() + 0.35
end

local function show()
    local bs = raknetNewBitStream()
    local function text(value)
        value = U.cp(value)
        raknetBitStreamWriteInt8(bs, #value)
        raknetBitStreamWriteString(bs, value)
    end
    raknetBitStreamWriteInt16(bs, SAMPLE)
    raknetBitStreamWriteInt8(bs, 5)
    text('Пример окна') text('Выбрать') text('Закрыть')
    raknetBitStreamEncodeString(bs, U.cp(TEXT))
    raknetEmulRpcReceiveBitStream(61, bs)
    raknetDeleteBitStream(bs)
end

E.samp('dialogs', 'onSendDialogResponse', function(id) if id == SAMPLE then return false end end)

------------------------------------------------------------------------------- блок

return {
    title    = 'Диалоги',
    about    = 'Стили окон Аризоны, снег вокруг них и таймер действия',
    pages    = G.load('dialogs/page', M),
    words    = { test = M.sample, timer = M.ring.sample, ['таймер'] = M.ring.sample },
    usage    = 'test, таймер',
    interval = 0.1,
    tick     = function(now)
        tick(now)
        M.ring.tick(now)
        if sample > 0 and now >= sample then sample = 0 show() end
    end,
    light    = function() return 'on', cfg.look == 'off' and 'работает, вид окон не меняет' or 'работает' end,
    start    = function() due = 0 end,
    ring     = M.ring,
    looks    = looks, -- стили и образец показывает ещё и страница «Что нового»
    preview  = function(...) return M.preview(...) end,
    stop     = function()
        window.drop('dialogs')
        window.drop('ring')
        M.season.stop()
        M.ring.stop()
    end,
}
