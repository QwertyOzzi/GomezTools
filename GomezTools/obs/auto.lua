-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Автоматика: сохранить повтор при смерти, начать запись при низком здоровье или в машине.
local G, obs = ...
local cfg, client = obs.cfg, obs.client

local auto = {}
local SETTLE = 5 -- первые секунды после спавна не считаются: здоровье и состояние ещё скачут

local since, lastHp, wasDead, inCar
local lastDeath, lastLow, nextTick = -1000, -1000, 0

local function tell(text) if cfg.auto.notify_triggers then obs.say('warn', text) end end

local function died()
    local now = os.clock()
    if not cfg.auto.save_on_death or now - lastDeath < cfg.auto.cooldown_death then return end
    if not client.ready() or not client.replay.active then return end
    lastDeath = now
    if obs.cfg.proof.death then
        obs.proof.make('смерть')
        return
    end
    client.saveReplay()
    tell('Смерть: сохраняю повтор')
end

-- Точный момент смерти: игра сама сообщает о нём серверу.
G.events.samp('obs', 'onSendDeathNotification', died)

function auto.tick(now)
    if now < nextTick then return end
    nextTick = now + 0.125
    if not client.ready() or not G.account.spawned or not doesCharExist(PLAYER_PED) then since = nil return end

    local hp, car = getCharHealth(PLAYER_PED), isCharInAnyCar(PLAYER_PED)
    if not since then since, wasDead, inCar = now, false, car end
    if now - since < SETTLE then lastHp, inCar = hp, car return end

    -- запасной путь для смерти: здоровье кончилось, а сообщение серверу не ушло
    local dead = isCharDead(PLAYER_PED) or hp <= 0
    if dead and not wasDead then died() end
    wasDead = dead

    -- только если здоровье именно упало через порог, а не было низким с самого начала
    local limit = cfg.auto.low_hp_threshold
    if cfg.auto.rec_on_low_hp and hp > 0 and hp <= limit and (lastHp or hp) > limit
        and not client.record.active and now - lastLow > 30 then
        lastLow = now
        client.startRecord()
        tell(('Здоровье %d: включаю запись'):format(hp))
    end
    lastHp = hp

    if cfg.auto.rec_in_vehicle and car and not inCar and not client.record.active then
        client.startRecord()
        tell('Посадка в машину: включаю запись')
    end
    inCar = car
end

return auto
