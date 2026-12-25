-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- SHA-256 и base64 для входа в OBS по паролю. Код из cOBS Studio 2.7, проверен
-- тест-векторами NIST. Больше нигде пароль не используется и в сеть открытым не уходит.
local bit = require 'bit'

local SHA256_K = {
    0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
    0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
    0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
    0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
    0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
    0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
    0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
    0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
}

local HEXCHARS = "0123456789abcdef"
local function u32hex(v)
    if v < 0 then v = v + 4294967296 end
    local o = {}
    for i = 1, 8 do
        local d = v % 16
        o[9 - i] = HEXCHARS:sub(d + 1, d + 1)
        v = math.floor(v / 16)
    end
    return table.concat(o)
end

-- возвращает hex-строку SHA-256 от msg (байтовая строка)
local function sha256(msg)
    local band, bor, bxor, bnot = bit.band, bit.bor, bit.bxor, bit.bnot
    local lshift, rshift, ror    = bit.lshift, bit.rshift, bit.ror
    local tobit                  = bit.tobit

    local H = {
        0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a,
        0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19,
    }

    local len = #msg
    local s = msg .. "\128"
    while #s % 64 ~= 56 do s = s .. "\0" end

    local bits = len * 8
    local hi = math.floor(bits / 4294967296)
    local lo = bits % 4294967296
    for i = 3, 0, -1 do s = s .. string.char(math.floor(hi / 256 ^ i) % 256) end
    for i = 3, 0, -1 do s = s .. string.char(math.floor(lo / 256 ^ i) % 256) end

    local w = {}
    for pos = 1, #s, 64 do
        for i = 0, 15 do
            local j = pos + i * 4
            w[i + 1] = s:byte(j) * 16777216 + s:byte(j + 1) * 65536 + s:byte(j + 2) * 256 + s:byte(j + 3)
        end
        for i = 17, 64 do
            local x = w[i - 15]
            local y = w[i - 2]
            local s0 = bxor(bxor(ror(x, 7), ror(x, 18)), rshift(x, 3))
            local s1 = bxor(bxor(ror(y, 17), ror(y, 19)), rshift(y, 10))
            w[i] = tobit(w[i - 16] + s0 + w[i - 7] + s1)
        end

        local a, b, c, d, e, f, g, h = H[1], H[2], H[3], H[4], H[5], H[6], H[7], H[8]
        for i = 1, 64 do
            local S1 = bxor(bxor(ror(e, 6), ror(e, 11)), ror(e, 25))
            local ch = bxor(band(e, f), band(bnot(e), g))
            local t1 = tobit(h + S1 + ch + SHA256_K[i] + w[i])
            local S0 = bxor(bxor(ror(a, 2), ror(a, 13)), ror(a, 22))
            local maj = bxor(bxor(band(a, b), band(a, c)), band(b, c))
            local t2 = tobit(S0 + maj)
            h, g, f, e, d, c, b, a = g, f, e, tobit(d + t1), c, b, a, tobit(t1 + t2)
        end
        H[1] = tobit(H[1] + a) H[2] = tobit(H[2] + b) H[3] = tobit(H[3] + c) H[4] = tobit(H[4] + d)
        H[5] = tobit(H[5] + e) H[6] = tobit(H[6] + f) H[7] = tobit(H[7] + g) H[8] = tobit(H[8] + h)
    end

    local out = {}
    for i = 1, 8 do out[i] = u32hex(H[i]) end
    return table.concat(out)
end

----------------------------------------------------------------
-- Base64 (проверено векторами RFC 4648)
----------------------------------------------------------------
local B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local function base64_encode(data)
    local out = {}
    local n = #data
    local i = 1
    while i <= n do
        local a = data:byte(i)
        local b = data:byte(i + 1)
        local c = data:byte(i + 2)
        local v = a * 65536 + (b or 0) * 256 + (c or 0)
        out[#out + 1] = B64:sub(math.floor(v / 262144) % 64 + 1, math.floor(v / 262144) % 64 + 1)
        out[#out + 1] = B64:sub(math.floor(v / 4096) % 64 + 1, math.floor(v / 4096) % 64 + 1)
        if b then
            out[#out + 1] = B64:sub(math.floor(v / 64) % 64 + 1, math.floor(v / 64) % 64 + 1)
        else
            out[#out + 1] = "="
        end
        if c then
            out[#out + 1] = B64:sub(v % 64 + 1, v % 64 + 1)
        else
            out[#out + 1] = "="
        end
        i = i + 3
    end
    return table.concat(out)
end

local function hex_to_bin(hex)
    local out = {}
    for i = 1, #hex, 2 do
        out[#out + 1] = string.char(tonumber(hex:sub(i, i + 1), 16))
    end
    return table.concat(out)
end

return {
    sha256 = sha256,
    base64 = base64_encode,
    -- Ответ на запрос пароля по правилам obs-websocket v5:
    --   secret = base64(sha256(password + salt)), auth = base64(sha256(secret + challenge))
    auth = function(password, salt, challenge)
        local secret = base64_encode(hex_to_bin(sha256(password .. salt)))
        return base64_encode(hex_to_bin(sha256(secret .. challenge)))
    end,
}
