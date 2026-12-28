-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Как живёт машина в приборке: подвеска, кочки, передачи, дым и искры. Одно на все виды, рисует каждый вид сам.
-- Здесь только числа. Длины в единицах приборки, вверх это минус, углы в радианах, нос машины смотрит вправо.
local floor, max, min, abs, random = math.floor, math.max, math.min, math.abs, math.random

local springs = {}
local GEARS = { 0.10, 0.23, 0.38, 0.56, 0.76 } -- на какой доле предела включается следующая передача
local MOST = 60 -- сколько клубов и искр сразу

-- pitch наклон кузова (плюс это нос вниз), lift кузов выше или ниже, yaw поворот боком, x сдвиг, hop подскок колёс { заднее, переднее },
-- pop вспышка в выхлопе, shift толчок от передачи, spin пробуксовка, fly машина в воздухе, hurt насколько побита, bits клубы и искры,
-- clean: клубов и искр не надо
function springs.new(clean)
    return { clean = clean, pitch = 0, vPitch = 0, lift = 0, vLift = 0, yaw = 0, vYaw = 0, x = 0, vX = 0, hop = { 0, 0 }, vHop = { 0, 0 },
        gear = 0, pop = 0, spin = 0, fly = 0, up = 0, vUp = 0, hurt = 0, bump = 0.3, rear = 0, bits = {}, puff = 0, tyre = 0, fume = 0, shake = 0 }
end

local function clamp(x, a, b) return x < a and a or x > b and b or x end
local function part(x) return x < 0 and 0 or x > 1 and 1 or x end
local function between(a, b) return a + random() * (b - a) end

-- Клуб или искра. from: 'pipe' выхлоп, 'back' и 'fore' заднее и переднее колесо, 'hood' капот; x, y сдвиг оттуда.
local function throw(P, kind, from, x, y, vx, vy, life, size, grow)
    if P.clean or #P.bits >= MOST then return end
    P.bits[#P.bits + 1] = { kind = kind, from = from, x = x, y = y, vx = vx, vy = vy, life = life, age = 0, size = size, grow = grow or 0, seed = random() }
end

local function pull(value, speed, target, w, z, dt) -- пружина: w как часто качается, z как быстро успокаивается
    speed = speed + ((target - value) * w * w - speed * 2 * z * w) * dt
    return value + speed * dt, speed
end

-- S: скорость v и её доля k, lean разгон; car: hp, maxHp, air; keys: steer.
function springs.step(P, dt, S, car, keys, gas, brake)
    local k, lean = S.k, clamp(S.lean, -1.6, 1.2)
    local moving = S.v >= 1

    -- передачи: переключился, и машина клюёт носом, а из трубы хлопок
    local gear = 0
    for i, from in ipairs(GEARS) do if k > from + (P.gear >= i and -0.03 or 0) then gear = i end end
    if gear > P.gear and gas and moving then
        P.pop, P.vPitch, P.vX = 1, P.vPitch + 0.85, P.vX - 60
        for _ = 1, 4 do throw(P, 'fume', 'pipe', 0, 0, between(-150, -60), between(-34, -6), between(0.5, 0.9), 20, 76) end
    elseif gear < P.gear and brake then
        P.pop, P.vPitch = max(P.pop, 0.55), P.vPitch + 0.16
    end
    P.gear = gear
    P.pop = max(0, P.pop - dt * 3.6)

    -- сорвался с места: колёса буксуют
    P.spin = P.spin + ((gas and S.v < 45 and S.acc > 0.12 and 1 or 0) - P.spin) * min(1, dt * 7)

    -- кочки: сначала переднее колесо, чуть позже заднее
    if moving and P.fly < 0.5 then
        P.bump = P.bump - dt * (0.6 + 3.4 * k)
        if P.bump <= 0 then
            P.bump, P.power = between(0.5, 1.7), between(0.35, 1) * (0.35 + 0.65 * k)
            P.vHop[2], P.vPitch, P.vLift = P.vHop[2] - 330 * P.power, P.vPitch - 0.38 * P.power, P.vLift - 40 * P.power
            P.rear = 0.05 + 0.10 / (0.4 + k)
        end
    end
    if P.rear > 0 then
        P.rear = P.rear - dt
        if P.rear <= 0 then P.vHop[1], P.vPitch, P.vLift = P.vHop[1] - 330 * P.power, P.vPitch + 0.38 * P.power, P.vLift - 32 * P.power end
    end

    -- в воздухе: колёса провисают, на земле кузов проседает
    local air = car.air and moving
    if P.air and not air and P.up < -5 then
        P.vLift, P.vPitch = P.vLift + 170, P.vPitch + between(0.2, 0.7)
        for i = 1, 8 do throw(P, 'smoke', i % 2 == 0 and 'back' or 'fore', 0, 0, between(-150, 70), between(-40, -8), between(0.5, 0.9), 26, 70) end
    end
    P.air = air
    P.fly = P.fly + ((air and 1 or 0) - P.fly) * min(1, dt * 6)

    -- удар: здоровье резко упало
    local hp, most = tonumber(car.hp) or 0, max(tonumber(car.maxHp) or 1000, 1)
    if P.hp and P.hp - hp > most * 0.012 and P.hp - hp < most * 0.9 then
        local hard = part((P.hp - hp) / most * 7) * 0.7 + 0.3
        P.vPitch, P.vLift, P.vX, P.shake = P.vPitch + between(-1.2, 1.2) * hard, P.vLift - 120 * hard, P.vX - 150 * hard, hard
        for _ = 1, floor(6 + 12 * hard) do throw(P, 'spark', random() < 0.5 and 'fore' or 'hood', 0, 0, between(-190, 130), between(-220, -40), between(0.3, 0.7), between(3, 6)) end
    end
    P.hp = hp
    P.shake = max(0, P.shake - dt * 2.2)
    P.hurt = P.hurt + (part((0.42 - hp / most) / 0.30) * (hp > 0 and 1 or 0) - P.hurt) * min(1, dt * 2)

    -- пружины считаем мелкими шагами, иначе при низком FPS они разболтаются
    local steer = clamp(tonumber(keys.steer) or 0, -1, 1) * part(S.v / 60)
    local count = max(1, math.ceil(dt / 0.008))
    local h = dt / count
    for _ = 1, count do
        P.pitch, P.vPitch = pull(P.pitch, P.vPitch, -lean * 0.052 - P.spin * 0.030, 11, 0.22, h)
        P.lift, P.vLift = pull(P.lift, P.vLift, abs(lean) * 1.2 - abs(steer) * 2.5 - P.fly * 5, 13, 0.22, h)
        P.yaw, P.vYaw = pull(P.yaw, P.vYaw, steer * 0.46, 6.5, 0.5, h)
        P.x, P.vX = pull(P.x, P.vX, lean * 22 - 8 * k, 5, 0.5, h)
        P.up, P.vUp = pull(P.up, P.vUp, P.air and -34 or 0, P.air and 7 or 15, P.air and 0.7 or 1, h)
        for i = 1, 2 do P.hop[i], P.vHop[i] = pull(P.hop[i], P.vHop[i], P.fly * 7, 42, 0.38, h) end
    end
    P.pitch, P.lift, P.yaw, P.x = clamp(P.pitch, -0.14, 0.14), clamp(P.lift, -18, 12), clamp(P.yaw, -0.56, 0.56), clamp(P.x, -52, 14)
    for i = 1, 2 do P.hop[i] = clamp(P.hop[i], -9, 9) end

    -- дым: выхлоп на разгоне, из-под колёс при пробуксовке и резком тормозе, из-под капота, когда побита
    P.puff = P.puff + dt * (gas and 7 + 9 * max(0, lean) or (car.engine == false and 0 or 2.2))
    while P.puff > 1 do
        P.puff = P.puff - 1
        throw(P, 'fume', 'pipe', 0, 0, between(-50, -26) - 130 * k, between(-16, -4), between(0.6, 1.1), gas and 14 or 10, gas and 46 or 26)
    end
    local skid = brake and moving and part((-S.acc - 0.45) / 0.6) * part(S.v / 40) or 0
    P.tyre = P.tyre + dt * (P.spin * 30 + skid * 34)
    while P.tyre > 1 do
        P.tyre = P.tyre - 1
        throw(P, 'smoke', skid > P.spin and random() < 0.5 and 'fore' or 'back', 0, 0, between(-120, -40) - 80 * k, between(-44, -6), between(0.5, 1), 28, 96)
    end
    P.fume = P.fume + dt * P.hurt * 17
    while P.fume > 1 do
        P.fume = P.fume - 1
        throw(P, 'burn', 'hood', between(-14, 14), 0, between(-60, -20) - 230 * k, between(-74, -40), between(0.8, 1.4), 40, 120)
    end
    for i = #P.bits, 1, -1 do
        local b = P.bits[i]
        b.age = b.age + dt
        if b.kind == 'spark' then b.vy = b.vy + 520 * dt end
        b.x, b.y = b.x + b.vx * dt, b.y + b.vy * dt
        if b.age >= b.life then
            P.bits[i] = P.bits[#P.bits]
            P.bits[#P.bits] = nil
        end
    end
end

return springs
