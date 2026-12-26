-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Спидометр «Космос». Рисует его страница HUD (cef\cosmo.js, картинки в cef\cosmo.bin), а здесь всё остальное:
-- доставить их на страницу, передавать газ, тормоз и руль, следить, что игра это выдержала.
-- Пока выбран обычный спидометр, на страницу не уходит ничего и работает тот, что в hud.js.
local G, hud = ...
local U, E = G.util, G.events
local cfg = hud.cfg

-- info: последний ответ страницы { state, why, gpu, fps, limit, quality, fx }. state: loading загружается, ready ждёт
-- машину, draw рисует первые секунды, steady проверен, off не вышло. sent: сколько уже доставлено, 0..1.
local cosmo = { info = nil, sent = nil }

local FILES = G.root .. '\\hud\\cef\\'
local PIECE = 10000    -- столько за раз: длиннее 12 КБ двигатель тоже не шлёт, см. MAX_FINAL_PAYLOAD
local FULL = 11800
local PATIENCE = 4     -- сек, сколько ждать ответа страницы
local LOST = 10        -- сек, сколько терпеть off: после сброса видеокарты страница пробует ещё раз сама

local WHY = {
    webgl = 'браузер игры не умеет 3D (WebGL 2)',
    soft  = 'браузер игры рисует без видеокарты, было бы слишком медленно',
    lost  = 'видеокарта сбросила картинку',
    paint = 'ошибка рисования',
    start = 'не загрузились картинки или шейдеры',
    file  = 'нет файла cosmo.js или cosmo.bin, обнови тулс ещё раз',
}
function cosmo.why(info) return WHY[info.why] or 'неизвестная причина' end

local page -- что сейчас на странице: { run, stage = 'asking', 'sending' или 'there', at, have }. nil: ничего нашего
local pack, code, build -- картинки, код и метка сборки

----------------------------------------------------------------------- проба

-- Первые секунды каждой новой сборки пробные. Если игра за это время оборвётся, при следующем запуске вернётся обычный
-- спидометр. Отметку ставим до того, как видеокарта получит работу, и сразу пишем на диск: при вылете будет поздно.
local function trial(on)
    if on and cfg.cosmo.proven == build then return end
    if cfg.cosmo.trial == on then return end
    cfg.cosmo.trial = on
    G.store.save()
    if on then G.store.flush() end
end

function cosmo.start()
    if not cfg.cosmo.trial then return end
    cfg.cosmo.trial = false
    G.store.save()
    if cfg.speedoKind ~= 'cosmo' then return end
    cfg.speedoKind = 'usual'
    G.hello.later('прошлый запуск игры оборвался на космическом спидометре, поэтому я вернул обычный. Включить снова: /gomez, «HUD», «Вид спидометра».', 'HUD', 'warn')
end

-------------------------------------------------------------------- доставка

local function read()
    if code then return true end
    pack, code = U.fs.read(FILES .. 'cosmo.bin'), U.fs.read(FILES .. 'cosmo.js')
    if not (pack and code) then
        pack, code = nil, nil
        return false
    end
    build = ('%s-%d'):format(G.version, #code)
    return true
end

-- field, value: показать это число вместо сохранённого, пока держат ползунок.
local function lookCode(field, value)
    local look = { fx = cfg.cosmo.fx, dense = cfg.cosmo.dense, fps = cfg.cosmo.fps }
    if field then look[field] = value end
    return ('window.__gtCosmoLook={fx:%d,dense:%d,fps:%d};if(window.__gtCosmo)window.__gtCosmo.look();')
        :format(U.clamp(tonumber(look.fx) or 100, 0, 100), U.clamp(tonumber(look.dense) or 35, 0, 100), look.fps == 30 and 30 or 60)
end

-- Ответ страницы уходит чуть позже, а не прямо сейчас: этот код она выполняет внутри нашего же пакета.
local TELL = [[setTimeout(function(){var b=window.__arzBridge;if(b&&b.currentSession&&typeof b.sendUplink==='function')
b.sendUplink({session:b.currentSession,type:'EVENT',name:'set_cef_mode',data:{key:'cosmo',value:%s}});},0);]]

-- Есть ли там уже что-то: страница живёт дольше скрипта, второй раз везти картинки незачем.
local function ask(env)
    env.HudApi.js(('var c=window.__gtCosmo,p=window.__gtCosmoPack;var have=c&&c.build===%q?"all":p&&p.version===%q?"pack":"none";')
        :format(build, pack:match('^{"version":"([^"]+)"') or '') .. TELL:format('{have:have}'))
end

-- Длинный текст кусками, по одному за 20 мс. Страница складывает их в список и проверяет, все ли дошли.
-- done: что сделать с целым текстом (переменная text). Ответ: false, если везти больше некуда.
local function ship(env, mine, text, done, from, to)
    env.HudApi.js('window.__gtCosmoIn=[];')
    local at, count = 1, 0
    while at <= #text do
        local size = PIECE
        local piece = U.json.encode(text:sub(at, at + size - 1))
        while #piece > FULL do
            size = math.floor(size * 0.8)
            piece = U.json.encode(text:sub(at, at + size - 1))
        end
        env.HudApi.js(('if(window.__gtCosmoIn)window.__gtCosmoIn[%d]=%s;'):format(count, piece))
        at, count = at + size, count + 1
        cosmo.sent = from + (to - from) * math.min(1, at / #text)
        wait(20)
        if page ~= mine then return false end
    end
    env.HudApi.js(([[var list=window.__gtCosmoIn||[],text=list.join('');window.__gtCosmoIn=null;
if(list.length!==%d||text.length!==%d){%s return;}
try{%s}catch(e){console.error('[GomezTools] cosmo',e);%s}]]):format(count, #text, TELL:format('{lost:true}'), done,
        TELL:format("{state:'off',why:'start'}")))
    return true
end

-- Ошибка здесь не должна останавливать весь HUD: выключаем только «Космос».
local function broken(reason)
    U.log('космический спидометр: ' .. tostring(reason))
    cosmo.pick('usual')
    G.chat.warn('Ошибка в космическом спидометре, она записана в moonloader.log. Вернул обычный', 'HUD')
end
local function safely(fn, ...)
    local ok, reason = pcall(fn, ...)
    if not ok then broken(reason) end
end

local function send(r, mine)
    mine.stage = 'sending'
    cosmo.sent = 0
    E.thread('hud', safely, function()
        local env = r.env
        local good = mine.have == 'pack' or ship(env, mine, pack, 'window.__gtCosmoPack=JSON.parse(text);', 0, 0.94)
        if good then
            wait(100)
            good = page == mine
        end
        if good then
            trial(true)
            env.HudApi.js(lookCode() .. ('window.__gtCosmoBuild=%q;'):format(build))
            good = ship(env, mine, code, '(0,eval)(text);', 0.94, 1)
        end
        cosmo.sent = nil
        if good then mine.stage, mine.at = 'there', os.clock() end
    end)
end

-- Ответ страницы. Мы внутри события игры, поэтому только запоминаем, разбирает его tick.
function cosmo.caught(value)
    if type(value) ~= 'table' or not page then return end
    if value.have then page.have = value.have
    elseif value.lost then page.lost = true
    elseif value.state then cosmo.info, page.news = value, true end
end

---------------------------------------------------------------- газ, тормоз, руль

-- Скорость странице говорит сама игра, а нажатия знаем только мы. С ними эффекты начинаются сразу, а кораблик
-- ложится в поворот. Шлём, только когда что-то поменялось, и не чаще десяти раз в секунду.
local GAS, BRAKE, STEER = 16, 14, 0
local keys = { text = '', at = 0 }

local function pressed()
    if isPauseMenuActive() or not isCharInAnyCar(PLAYER_PED) then return 0, 0, 0 end
    if getDriverOfCar(storeCarCharIsInNoSave(PLAYER_PED)) ~= PLAYER_PED then return 0, 0, 0 end
    local steer = U.clamp((tonumber((getPadState(PLAYER_HANDLE, STEER))) or 0) / 128, -1, 1)
    return isButtonPressed(PLAYER_HANDLE, GAS) and 1 or 0, isButtonPressed(PLAYER_HANDLE, BRAKE) and 1 or 0, U.round(steer * 4) / 4
end

local function drive(env, now)
    if keys.broken or now - keys.at < 0.1 then return end
    keys.at = now
    local ok, gas, brake, steer = pcall(pressed)
    if not ok then -- без нажатий страница справится: поймёт всё по скорости
        keys.broken = true
        U.log('космический спидометр: не вижу нажатий, ' .. tostring(gas))
        return env.HudApi.js('window.__gtDrive=null;')
    end
    local text = ('{gas:%d,brake:%d,steer:%.2f}'):format(gas, brake, steer)
    if text == keys.text then return end
    keys.text = text
    env.HudApi.js('window.__gtDrive=' .. text .. ';')
end

------------------------------------------------------------------------ жизнь

function cosmo.pick(kind)
    if cfg.speedoKind == kind then return end
    cfg.speedoKind = kind
    G.store.save()
end

-- Не вышло: возвращаем обычный и в настройках, иначе всё это повторялось бы при каждом входе.
local function fail(why)
    cosmo.pick('usual')
    G.chat.warn('Космический спидометр не включился: ' .. cosmo.why { why = why } .. '. Вернул обычный', 'HUD')
end

local function tick(r, now)
    local env = r.env
    local ready = env.HudApi.ready()
    if page and (page.run ~= r or not ready) then -- страницу или двигатель перезагрузили
        page, cosmo.info, cosmo.sent = nil, nil, nil
    end
    if cfg.speedoKind ~= 'cosmo' then
        if page then
            page, cosmo.info, cosmo.sent = nil, nil, nil
            env.HudApi.js('if(window.__gtCosmoDispose)window.__gtCosmoDispose();window.__gtCosmoPack=null;window.__gtCosmoIn=null;')
            trial(false)
        end
        return
    end
    if not ready then return end

    if not page then
        page = { run = r, stage = 'asking', at = now }
        keys.text = ''
        if not read() then
            page.stage = 'there'
            return fail('file')
        end
        ask(env)
    elseif page.stage == 'asking' then
        if page.have == 'all' then
            page.stage, page.at = 'there', now
            env.HudApi.js(lookCode() .. 'window.__gtCosmo.report();')
        elseif page.have or now - page.at > PATIENCE then
            send(r, page)
        end
    elseif page.stage == 'there' then
        local info = cosmo.info
        if page.lost then
            page.lost = nil
            if page.again then return fail('start') end
            page = { run = r, stage = 'asking', at = now, again = true } -- кусок потерялся по дороге: ещё раз, но только один
            return ask(env)
        end
        if page.news then
            page.news = nil
            if info.state == 'steady' and cfg.cosmo.proven ~= build then
                cfg.cosmo.trial, cfg.cosmo.proven = false, build
                G.store.save()
            else
                trial(info.state == 'loading' or info.state == 'draw')
            end
            page.offAt = info.state == 'off' and (page.offAt or now) or nil
        end
        if page.offAt and (info.why ~= 'lost' or now - page.offAt > LOST) and not page.told then
            page.told = true
            fail(info.why)
        end
        if not info or info.state == 'off' then return end
        drive(env, now)
        if now - (cosmo.watched or -10) < 0.5 and now >= (page.watchAt or 0) then
            page.watchAt = now + 2
            env.HudApi.js('if(window.__gtCosmo)window.__gtCosmo.watch();')
        end
    end
end

-- Зовётся каждый кадр из hud.tick, вне событий игры: отсюда странице писать можно.
function cosmo.tick(r, now) safely(tick, r, now) end

-- Блок выключают или скрипт закрывается: это не вылет, проба засчитана.
function cosmo.stop()
    trial(false)
    page, cosmo.info, cosmo.sent = nil, nil, nil
end

-------------------------------------------------------------------- из меню

cosmo.KINDS = { { 'usual', 'Обычный' }, { 'cosmo', 'Космос' } }

-- show: только показать, пока держат ползунок.
function cosmo.set(field, value, show)
    if not show then
        cfg.cosmo[field] = value
        G.store.save()
    end
    hud.call(function(env) if page and page.stage == 'there' then env.HudApi.js(lookCode(field, value)) end end, true)
end

-- Как дела одной строкой: текст и цвет. Зовут её, пока открыто меню, и тогда страница раз в секунду шлёт числа.
function cosmo.status()
    local info = cosmo.info
    cosmo.watched = os.clock()
    if cosmo.sent then return ('загружаю, %d%%'):format(cosmo.sent * 100), 'warn' end
    if not page or not info or info.state == 'loading' then return page and 'запускается…' or 'появится после входа в игру', 'text3' end
    if info.state == 'off' then return cosmo.why(info), 'err' end
    if info.state == 'ready' or (info.fps or 0) == 0 then return 'готов, садись в машину', 'ok' end
    local text = ('%d кадров/с, картинка %d%%'):format(info.fps, U.round((info.quality or 1) * 100))
    if (info.fx or 1) * 100 < (tonumber(cfg.cosmo.fx) or 100) - 1 then text = text .. ', эффекты ослаблены' end
    return text, (info.quality or 1) > 0.8 and 'ok' or 'warn'
end

return cosmo
