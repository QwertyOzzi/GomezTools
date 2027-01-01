-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Экран установки на странице «Обновление». Бот ловит файлы новой версии, откладывает старую в копию, ставит новую и
-- засыпает на время перезапуска. Сколько сделано, говорит updater.share(), здесь только рисунок.
local G = ...
local U, ui, theme = G.util, G.ui, G.theme
local raw = require 'mimgui'
local Vec2 = raw.ImVec2
local floor, max, min, sin, cos, pi = math.floor, math.max, math.min, math.sin, math.cos, math.pi

local setup = {}

local buffer = raw.new.ImVec2[130]()
-- Дуга от from до to, доли круга, 0 наверху.
local function arc(cx, cy, r, from, to, wide, color, alpha)
    local n = max(2, math.ceil((to - from) * 96))
    for i = 0, n do
        local a = (from + (to - from) * i / n) * 2 * pi - pi / 2
        buffer[i].x, buffer[i].y = cx + cos(a) * r, cy + sin(a) * r
    end
    ui.list():AddPolyline(buffer, n + 1, ui.c(color, alpha), false, wide)
end
local function on(cx, cy, r, at) -- точка на круге
    local a = at * 2 * pi - pi / 2
    return cx + cos(a) * r, cy + sin(a) * r
end
local function dot(x, y, r, color, alpha) ui.list():AddCircleFilled(Vec2(x, y), r, ui.c(color, alpha), 20) end

-- Значки по краям: откуда берём файлы и куда кладём копию. lit: светится ли.
local function source(x, y, lit) -- стрелка вниз в лоток
    local S, ink = ui.S, theme.mix('text3', 'accent', lit)
    local push = lit * 2 * sin(os.clock() * 5) * S
    ui.line(x, y - 13 * S, x, y + 3 * S + push, ink, 1, 2 * S)
    ui.line(x - 6 * S, y - 3 * S + push, x, y + 3.5 * S + push, ink, 1, 2 * S)
    ui.line(x + 6 * S, y - 3 * S + push, x, y + 3.5 * S + push, ink, 1, 2 * S)
    ui.line(x - 13 * S, y + 4 * S, x - 13 * S, y + 12 * S, ink, 1, 2 * S)
    ui.line(x + 13 * S, y + 4 * S, x + 13 * S, y + 12 * S, ink, 1, 2 * S)
    ui.line(x - 13 * S, y + 12 * S, x + 13 * S, y + 12 * S, ink, 1, 2 * S)
end
local function box(x, y, lit) -- коробка, крышка приподнимается, пока в неё складывают
    local S, ink = ui.S, theme.mix('text3', 'accent', lit)
    local lid = lit * (2 + 1.5 * sin(os.clock() * 6)) * S
    ui.frame(x - 12 * S, y - 5 * S, 24 * S, 18 * S, ink, 1, 2, 2 * S)
    ui.frame(x - 14 * S, y - 12 * S - lid, 28 * S, 7 * S, ink, 1, 1.5, 2 * S)
    ui.line(x - 4 * S, y + 1 * S, x + 4 * S, y + 1 * S, ink, 1, 2 * S)
end

-- Файлы летят по дуге из одного места в другое, по очереди сверху и снизу.
local MANY = 9
local function stream(x1, x2, y, alpha)
    local S, now = ui.S, os.clock()
    for i = 0, MANY - 1 do
        local at = (now * 0.62 + i / MANY) % 1
        local go = at * at * (3 - 2 * at)
        local side = (5 + i % 3 * 2) * S
        local px = x1 + (x2 - x1) * go
        local py = y + sin(at * pi) * (10 + i % 3 * 9) * S * (i % 2 == 0 and -1 or 1)
        local seen = alpha * min(1, at * 5, (1 - at) * 5)
        ui.box(px - side / 2, py - side / 2, side, side * 1.2, i % 3 == 0 and 'accent' or theme.mix('text2', 'accent', 0.45), seen, 1.5)
    end
end

local function middle(cx, y, text, color, font, alpha) ui.text(cx - ui.measure(text, font) / 2, y, text, color, font, alpha) end

local step, since, began, frame = nil, 0, 0, 0 -- какой шаг на экране, с какого времени он и весь экран

-- Шаги с подписями: линия доезжает вместе с делом, галочка рисуется, текущий шаг дышит.
local function rail(x, y, w, names, now, lively)
    local S = ui.S
    local part, cy, r = w / #names, y + 11 * S, 11 * S
    for i, name in ipairs(names) do
        local cx = x + part * (i - 0.5)
        local done, mine = i < step, i == step
        if i > 1 then
            local from, to = cx - part + 17 * S, cx - 17 * S
            local full = i <= step and 1 or i == step + 1 and ui.anim('##setup part', G.updater.part or 0, 8) or 0
            ui.line(from, cy, to, cy, 'line', 1, 2 * S)
            if full > 0 then ui.line(from, cy, from + (to - from) * full, cy, 'accent', 1, 2 * S) end
        end
        local pop = i == step - 1 and lively and ui.ease((now - since) / 0.45) or 1 -- этот шаг только что закончился
        if mine and lively then
            local wave = (now - since) / 1.5 % 1
            ui.list():AddCircle(Vec2(cx, cy), r + 9 * S * wave, ui.c('accent', 0.5 * (1 - wave)), 32, 1.5 * S)
        end
        ui.list():AddCircleFilled(Vec2(cx, cy), done and r * (0.7 + 0.3 * pop) or r, ui.c(done and 'accent' or 'surface'), 32)
        if not done then ui.list():AddCircle(Vec2(cx, cy), r, ui.c(mine and 'accent' or 'line'), 32, 1.5 * S) end
        if done then
            local a, b = min(pop * 2.5, 1), U.clamp(pop * 2.5 - 1, 0, 1)
            ui.line(cx - 4 * S, cy, cx + (3 * a - 4) * S, cy + 3.5 * a * S, 'onaccent', 1, 1.8 * S)
            if b > 0 then ui.line(cx - 1 * S, cy + 3.5 * S, cx + (5.5 * b - 1) * S, cy + (3.5 - 6.5 * b) * S, 'onaccent', 1, 1.8 * S) end
        else
            local tw, th = ui.measure(tostring(i), 'small')
            ui.text(cx - tw / 2, cy - th / 2, tostring(i), mine and 'accent' or 'text3', 'small')
        end
        middle(cx, cy + 17 * S, name, (done or mine) and 'text' or 'text2', 'small')
    end
end

local HIGH, R = 262, 42
function setup.draw()
    local updater, S, now = G.updater, ui.S, os.clock()
    local lively = ui.lively()
    local count = raw.GetFrameCount()
    if frame ~= count - 1 then began, step = now, nil end -- страницу только что открыли
    frame = count
    if step ~= updater.step then step, since = updater.step, now end
    local github, back = updater.from == 'github', G.updater.newer(G.version, updater.target or G.version)

    local x, y, w = ui.place()
    local h = HIGH * S
    local cx, cy, r = floor(x + w / 2), floor(y + 78 * S), R * S
    ui.box(x, y, w, h, 'surface', 1, 6)
    ui.frame(x, y, w, h, 'line', 1, 6)
    ui.list():PushClipRect(Vec2(x, y), Vec2(x + w, y + h), true)
    for i = 1, 5 do dot(cx, cy, r + i * 13 * S, 'accent', 0.022) end

    -- откуда и куда
    local west, east = x + w * 0.2, x + w * 0.8
    local taking = ui.anim('##setup take', (step == 1 or step == 3) and 1 or 0, 9)
    local saving = ui.anim('##setup save', step == 2 and 1 or 0, 9)
    source(west, cy - 6 * S, lively and taking or taking * 0.9)
    box(east, cy - 6 * S, saving)
    middle(west, cy + 17 * S, back and 'Копия ' .. updater.target or github and 'GitHub' or 'Загрузки', theme.mix('text3', 'text', taking), 'small')
    middle(east, cy + 17 * S, 'Копия ' .. G.version, theme.mix('text3', 'text', saving), 'small')
    if lively then
        if taking > 0.02 then stream(west + 26 * S, cx - r - 8 * S, cy, taking) end
        if saving > 0.02 then stream(cx + r + 8 * S, east - 26 * S, cy, saving) end
    end

    -- кольцо: сколько сделано всего
    local share = ui.anim('##setup share', updater.share(), 5)
    local pulse = lively and step > 1 and now - since < 0.7 and (now - since) / 0.7 or nil
    if pulse then ui.list():AddCircle(Vec2(cx, cy), r + 30 * S * ui.ease(pulse), ui.c('accent', 0.45 * (1 - pulse)), 64, 2 * S) end
    ui.list():AddCircle(Vec2(cx, cy), r, ui.c('line'), 64, 4 * S)
    if share > 0.005 then arc(cx, cy, r, 0, share, 4 * S, 'accent') end
    local hx, hy = on(cx, cy, r, share)
    dot(hx, hy, 7 * S, 'accent', 0.22)
    dot(hx, hy, 3.6 * S, theme.mix('accent', 'white', 0.55))
    if lively then -- бегает, даже когда скачивание замерло: видно, что не зависло
        local head = now * 0.55 % 1
        for i = 0, 11 do arc(cx, cy, r + 8 * S, head - (i + 1) * 0.02, head - i * 0.02, 1.5 * S, 'accent', 0.55 * (1 - i / 12)) end
    end

    -- бот: ловит файлы, в конце закрывает глаза
    local side = floor(44 * S)
    local open = lively and G.logo.awake(now - began) or 1
    if step == 4 then open = open * (1 - ui.ease((now - since) / 0.5)) end
    local nod = lively and step < 4 and sin(now * 5.6) * 1.2 * S or 0
    G.logo.bot(cx - side / 2, cy - side / 2 + nod, side, { open = open })

    local come = lively and ui.ease((now - since) / 0.35) or 1
    local target = updater.target or ''
    local title = ({ github and 'Скачиваю ' .. target or 'Проверяю ' .. target, 'Откладываю ' .. G.version .. ' про запас', (back and 'Возвращаю ' or 'Ставлю ') .. target, 'Запускаю ' .. target })[step] or ''
    local _, th = ui.measure('А', 'semi')
    local ty = y + 142 * S
    middle(cx, ty + (1 - come) * 6 * S, title, 'text', 'semi', come)
    middle(cx, ty + th, step == 4 and 'Исчезну на пару секунд и вернусь уже новым' or ('%d%%. Из игры выходить не надо'):format(share * 100 + 0.5), 'text2', 'small')
    rail(x, y + 200 * S, w, { github and 'Скачать' or 'Проверить', 'Сохранить старую', 'Поставить новую', 'Запустить' }, now, lively)
    ui.list():PopClipRect()
    ui.finish(x, y, w, h)
end

return setup
