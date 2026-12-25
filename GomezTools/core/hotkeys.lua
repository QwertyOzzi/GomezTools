-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Все горячие клавиши проекта в одном месте: видно, где две функции просят одну кнопку.
local G = ...
local vkeys = require 'vkeys'

local hk = { list = {}, byId = {}, capture = nil }
local saved = G.store.section('hotkeys')

local MODIFIERS = { [16] = true, [17] = true, [18] = true, [91] = true, [92] = true,
    [160] = true, [161] = true, [162] = true, [163] = true, [164] = true, [165] = true }
-- кнопки мыши приходят отдельными сообщениями: средняя и две боковые
local WM_KEYDOWN, WM_SYSKEYDOWN, WM_MBUTTONDOWN, WM_XBUTTONDOWN = 0x100, 0x104, 0x207, 0x20B
local WM_KEYUP, WM_SYSKEYUP = 0x101, 0x105

-- item: id, title, block, default = { key, ctrl, alt, shift }, fn, consume
-- consume: кнопка только наша, игра и SA-MP её не увидят
function hk.add(item)
    hk.list[#hk.list + 1] = item
    hk.byId[item.id] = item
    return item
end

function hk.get(id)
    local value = saved[id]
    if type(value) ~= 'table' then value = hk.byId[id] and hk.byId[id].default or {} end
    return { key = tonumber(value.key) or 0, ctrl = value.ctrl == true, alt = value.alt == true, shift = value.shift == true }
end

function hk.set(id, value)
    saved[id] = { key = value.key or 0, ctrl = value.ctrl == true, alt = value.alt == true, shift = value.shift == true }
    G.store.save()
end

function hk.reset(block)
    for _, item in ipairs(hk.list) do
        if not block or item.block == block then saved[item.id] = nil end
    end
    G.store.save()
end

local NAMES = { [4] = 'Колесо мыши', [5] = 'Мышь 4', [6] = 'Мышь 5', [32] = 'Пробел' }

function hk.text(id)
    local value = hk.get(id)
    if value.key == 0 then return 'Нет' end
    local parts = {}
    if value.ctrl then parts[#parts + 1] = 'Ctrl' end
    if value.alt then parts[#parts + 1] = 'Alt' end
    if value.shift then parts[#parts + 1] = 'Shift' end
    parts[#parts + 1] = NAMES[value.key] or vkeys.id_to_name(value.key) or ('Код ' .. value.key)
    return table.concat(parts, ' + ')
end

local function same(a, b)
    return a.key ~= 0 and a.key == b.key and a.ctrl == b.ctrl and a.alt == b.alt and a.shift == b.shift
end

-- Название другой функции на той же кнопке или nil.
function hk.conflict(id)
    local mine = hk.get(id)
    for _, item in ipairs(hk.list) do
        if item.id ~= id and G.events.alive(item.block) and same(mine, hk.get(item.id)) then return item.title end
    end
end

local function held()
    return { ctrl = isKeyDown(17), alt = isKeyDown(18), shift = isKeyDown(16) }
end

-- Во время набора текста кнопки молчат.
local function typing()
    return not isSampAvailable() or sampIsChatInputActive() or sampIsDialogActive()
        or (isSampfuncsConsoleActive and isSampfuncsConsoleActive())
        or isPauseMenuActive() or (G.ui and G.ui.typing())
end
hk.typing = typing

-- Кнопку сейчас нажмёт сам скрипт: свои функции на ней не срабатывают.
local muted, mutedTill = nil, 0
function hk.mute(key, seconds) muted, mutedTill = key, os.clock() + seconds end

local taken = {} -- эти нажатия мы забрали себе, отпускание тоже наше
local function press(key)
    if key == muted and os.clock() < mutedTill then return end
    local state = held()
    state.key = key

    if hk.capture then
        if MODIFIERS[key] then return end
        local id = hk.capture
        hk.capture = nil
        if key == 8 or key == 46 then       -- Backspace, Delete: убрать
            hk.set(id, { key = 0 })
        elseif key ~= 27 then               -- Esc: оставить как было
            hk.set(id, state)
        end
        return true
    end

    if typing() then return end
    for _, item in ipairs(hk.list) do
        if G.events.alive(item.block) and same(state, hk.get(item.id)) then
            G.events.guard(item.block, 'клавиша ' .. item.title, item.fn)
            if item.consume then
                taken[key] = true
                return true
            end
        end
    end
end

addEventHandler('onWindowMessage', function(message, wparam, lparam)
    local key
    if message == WM_KEYDOWN or message == WM_SYSKEYDOWN then
        if bit.band(lparam, 0x40000000) ~= 0 then return end -- автоповтор при удержании
        key = wparam
    elseif message == WM_MBUTTONDOWN then
        key = 4
    elseif message == WM_XBUTTONDOWN then
        key = bit.rshift(wparam, 16) == 1 and 5 or 6
    elseif (message == WM_KEYUP or message == WM_SYSKEYUP) and taken[wparam] then
        taken[wparam] = nil
        consumeWindowMessage(true, false)
        return
    end
    if not key then return end
    local ok, used = G.events.guard(nil, 'клавиши', press, key)
    if ok and used then consumeWindowMessage(true, true) end
end)

return hk
