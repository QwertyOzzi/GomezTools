-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Значки разделов. Каждый это линии на поле 24 на 24, рисует их ImGui, поэтому они чёткие при любом размере меню.
-- l: ломаная, c: круг, d: закрашенный круг, r: скруглённая рамка, a: дуга в градусах (0 справа, дальше вниз).
local G = ...
local U, ui, theme = G.util, G.ui, G.theme
local raw = require 'mimgui'
local Vec2 = raw.ImVec2

local SET = {
    hud     = { { 'r', 3, 4, 18, 13, 2 }, { 'l', 8.5, 21, 15.5, 21 }, { 'l', 12, 17, 12, 21 }, { 'l', 7.5, 13, 7.5, 10.5 }, { 'l', 12, 13, 12, 8 }, { 'l', 16.5, 13, 16.5, 11.5 } },
    online  = { { 'c', 12, 12, 9 }, { 'l', 12, 7, 12, 12.3, 15.4, 14.3 } },
    nicks   = { { 'r', 2.5, 6.5, 19, 11, 5.5 }, { 'd', 8, 12, 2 }, { 'l', 12.5, 12, 18, 12 } },
    money   = { { 'r', 3.5, 7, 17, 12.5, 2 }, { 'l', 3.5, 9, 3.5, 6.5, 5.5, 4.5, 17, 4.5 }, { 'd', 16.3, 13.3, 1.4 } },
    afk     = { { 'a', 11.5, 13, 8, 5, 262 }, { 'a', 17.5, 7.5, 7, 98, 192 }, { 'l', 15.5, 4, 20, 4, 15.5, 9, 20, 9 } },
    call    = { { 'l', 6, 17, 6, 11 }, { 'a', 12, 11, 6, 180, 360 }, { 'l', 18, 11, 18, 17 }, { 'l', 4.2, 17.5, 19.8, 17.5 }, { 'l', 10.2, 21, 13.8, 21 } },
    obs     = { { 'c', 12, 12, 9 }, { 'd', 12, 12, 4 } },
    gov     = { { 'l', 4, 9.7, 4, 14.8, 7.6, 14.8, 16, 19.3, 16, 5.2, 7.6, 9.7, 4, 9.7 }, { 'a', 17.6, 12.2, 3.4, 305, 415 } },
    forum   = { { 'l', 6, 3.5, 14.5, 3.5, 19, 8, 19, 20.5, 6, 20.5, 6, 3.5 }, { 'l', 12.5, 9.7, 12.5, 14 }, { 'd', 12.5, 17, 1 } },
    dialogs = { { 'r', 3, 4.5, 18, 15, 2 }, { 'l', 6.5, 8.5, 12, 8.5 }, { 'l', 6.5, 12, 17.5, 12 }, { 'l', 6.5, 16, 10.5, 16 }, { 'l', 13.5, 16, 17.5, 16 } },
    tune    = { { 'l', 3.5, 16.5, 3.5, 12.5, 5.5, 11, 7.5, 6.5, 16.5, 6.5, 18.5, 11, 20.5, 12.5, 20.5, 16.5, 3.5, 16.5 }, { 'l', 5.5, 11, 18.5, 11 }, { 'l', 6, 16.5, 6, 18.8 }, { 'l', 18, 16.5, 18, 18.8 }, { 'd', 7.3, 13.8, 1.1 }, { 'd', 16.7, 13.8, 1.1 } },
    general = { { 'l', 4, 7, 12.7, 7 }, { 'c', 15.2, 7, 2.3 }, { 'l', 17.7, 7, 20, 7 }, { 'l', 4, 17, 6.3, 17 }, { 'c', 8.8, 17, 2.3 }, { 'l', 11.3, 17, 20, 17 } },
    news    = { { 'l', 12, 3.5, 14.3, 9.2, 20.5, 9.7, 15.8, 13.6, 17.3, 19.7, 12, 16.4, 6.7, 19.7, 8.2, 13.6, 3.5, 9.7, 9.7, 9.2, 12, 3.5 } },
    find    = { { 'c', 10.5, 10.5, 6.5 }, { 'l', 15.4, 15.4, 20.5, 20.5 } },
    other   = { { 'r', 4, 4, 7, 7, 1.5 }, { 'r', 13, 4, 7, 7, 1.5 }, { 'r', 4, 13, 7, 7, 1.5 }, { 'r', 13, 13, 7, 7, 1.5 } },
}

local icons = {}
local buffer = raw.new.ImVec2[64]()

-- name: раздел или find. x, y: левый верхний угол, size: сторона.
function icons.draw(name, x, y, size, color, alpha)
    local list, ink = ui.list(), theme.u32(color, alpha)
    local k, wide = size / 24, math.max(1.7 * size / 24, 1.2)
    local function at(a, b) return Vec2(x + a * k, y + b * k) end
    for _, item in ipairs(SET[name] or SET.other) do
        local kind = item[1]
        if kind == 'c' then list:AddCircle(at(item[2], item[3]), item[4] * k, ink, 32, wide)
        elseif kind == 'd' then list:AddCircleFilled(at(item[2], item[3]), item[4] * k, ink, 20)
        elseif kind == 'r' then list:AddRect(at(item[2], item[3]), at(item[2] + item[4], item[3] + item[5]), ink, item[6] * k, 15, wide)
        else
            local count = 0
            local function add(a, b) buffer[count].x, buffer[count].y = x + a * k, y + b * k count = count + 1 end
            if kind == 'l' then for i = 2, #item, 2 do add(item[i], item[i + 1]) end
            else
                for i = 0, 20 do
                    local turn = math.rad(item[5] + (item[6] - item[5]) * i / 20)
                    add(item[2] + item[4] * math.cos(turn), item[3] + item[4] * math.sin(turn))
                end
            end
            list:AddPolyline(buffer, count, ink, false, wide)
            for _, i in ipairs { 0, count - 1 } do list:AddCircleFilled(Vec2(buffer[i].x, buffer[i].y), wide / 2, ink, 8) end
        end
    end
end

return icons
