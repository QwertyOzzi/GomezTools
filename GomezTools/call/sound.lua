-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Звук оклика: две мягкие ноты. Файла нет, волна считается здесь и сразу с нужной громкостью.
local G = ...
local bit = require 'bit'

local RATE = 22050
local NOTES = { { at = 0, hz = 880 }, { at = 0.13, hz = 1174.66 } } -- ля и ре
local LENGTH = 0.85

local function number(value, bytes)
    local text = ''
    for i = 0, bytes - 1 do text = text .. string.char(bit.band(bit.rshift(value, 8 * i), 255)) end
    return text
end

local function wave(volume)
    local parts, sin = {}, math.sin
    for i = 0, math.floor(RATE * LENGTH) - 1 do
        local value = 0
        for _, note in ipairs(NOTES) do
            local t = i / RATE - note.at
            if t > 0 then
                local turn = 2 * math.pi * note.hz * t
                value = value + math.min(1, t / 0.006) * math.exp(-t * 7) * (sin(turn) + 0.22 * sin(2 * turn) + 0.06 * sin(3 * turn))
            end
        end
        value = value * math.min(1, (LENGTH - i / RATE) / 0.05) -- в самом конце до полной тишины, чтобы не щёлкнуло
        parts[i + 1] = number(math.floor(value * volume * 32767 * 0.5 + 0.5), 2)
    end
    local data = table.concat(parts)
    return 'RIFF' .. number(36 + #data, 4) .. 'WAVEfmt ' .. number(16, 4) .. number(1, 2) .. number(1, 2)
        .. number(RATE, 4) .. number(RATE * 2, 4) .. number(2, 2) .. number(16, 2) .. 'data' .. number(#data, 4) .. data
end

local ready, readyVolume -- последняя готовая волна
local lastAt = -10

-- percent: громкость из настроек, 0 без звука
return function(percent)
    local now = os.clock()
    if percent <= 0 or now - lastAt < 0.5 then return end
    lastAt = now
    if readyVolume ~= percent then ready, readyVolume = wave((percent / 100) ^ 1.6), percent end -- на слух громкость растёт ровно
    G.win.sound(ready)
end
