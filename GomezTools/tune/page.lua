-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Страница «Автонастройка»: те же настройки, что в панели у меню транспорта, и всё остальное.
local G, M = ...
local ui = G.ui
local cfg = M.cfg

local HINTS = {
    sport  = nil,
    drift  = nil,
    hydro  = 'Только если гидравлика стоит в машине',
    strobe = 'Включаются на заведённой машине. Заглушена: дождусь, пока заведёшь',
}

return function()
    ui.gap(16)
    if ui.bool('Настраивать, когда сел за руль', 'Скрипт сам открывает меню транспорта клавишей 2, прячет его и нажимает нужное. В служебной машине и с мигалкой берёт 3. Поехал: подождёт, пока остановишься', cfg, 'auto') then M.changed() end

    ui.section('Что ставить')
    for _, item in ipairs(M.ITEMS) do
        local changed
        if #item.list > 3 then changed = ui.select(item.name, HINTS[item.id], item.list, cfg, item.id, 200)
        else changed = ui.choice(item.name, HINTS[item.id], item.list, cfg, item.id) end
        if changed then M.changed() end
    end
    if ui.action('Применить к этой машине', M.status, M.working() and 'Настраиваю' or 'Применить') and not M.working() then
        G.menu.hide() -- клавиша меню транспорта при открытом меню не сработает
        M.apply()
    end

    ui.section('Панель у меню транспорта')
    if ui.bool('Показывать', 'Выезжает из-под левого края окна. Щёлкни по её краю, и она спрячется, останется узкая полоска', cfg, 'panel') then M.panel() end
    if cfg.panel and ui.bool('Развёрнута', nil, cfg, 'open') then M.panel() end

    ui.section('Ещё')
    ui.bool('Говорить, что поменял', 'Короткое уведомление. Если всё уже стояло как надо, молчит', cfg, 'say')
    ui.hotkey('tune')
    ui.gap(8)
    ui.note('Скрипт нажимает пункты меню за тебя. Не всем серверам такое нравится, загляни в правила. Без верхней строки он работает только по кнопке.', 'text3')
    ui.note('Идея из мода AutoTT, автор soqwerty.', 'text3')
    ui.gap(16)
end
