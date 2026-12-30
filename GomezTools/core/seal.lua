-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Две вещи, где нужна криптография Windows:
--   подпись сборки: обновление ставится, только если его подписал автор. Кто украдёт аккаунт GitHub или подсунет
--     архив в «Загрузки», тот ничего через кнопку «Обновить» не поставит;
--   тайник: пароль OBS и токены шифрует сама Windows (DPAPI), на другом компьютере файл не открыть.
-- Подпись лежит в seal.txt: версия, подпись и SHA-256 каждого файла. Закрытого ключа в проекте нет, он у автора.
local G = ...
local U, win = G.util, G.win
local ffi = require 'ffi'

ffi.cdef [[
    long __stdcall gt_cryptOpen(void** algorithm, const unsigned short* id, const unsigned short* provider, unsigned long flags) __asm__("BCryptOpenAlgorithmProvider");
    long __stdcall gt_cryptClose(void* algorithm, unsigned long flags) __asm__("BCryptCloseAlgorithmProvider");
    long __stdcall gt_hashOpen(void* algorithm, void** hash, void* object, unsigned long size, const void* secret, unsigned long length, unsigned long flags) __asm__("BCryptCreateHash");
    long __stdcall gt_hashAdd(void* hash, const void* data, unsigned long size, unsigned long flags) __asm__("BCryptHashData");
    long __stdcall gt_hashEnd(void* hash, void* out, unsigned long size, unsigned long flags) __asm__("BCryptFinishHash");
    long __stdcall gt_hashClose(void* hash) __asm__("BCryptDestroyHash");
    long __stdcall gt_keyOpen(void* algorithm, void* import, const unsigned short* kind, void** key, const void* blob, unsigned long size, unsigned long flags) __asm__("BCryptImportKeyPair");
    long __stdcall gt_keyCheck(void* key, void* padding, const void* hash, unsigned long size, const void* sign, unsigned long length, unsigned long flags) __asm__("BCryptVerifySignature");
    long __stdcall gt_keyClose(void* key) __asm__("BCryptDestroyKey");
    typedef struct { unsigned long size; const char* data; } gt_blob;
    int __stdcall gt_protect(const gt_blob* data, const unsigned short* about, const gt_blob* extra, void* zero, void* window, unsigned long flags, gt_blob* out) __asm__("CryptProtectData");
    int __stdcall gt_unprotect(const gt_blob* data, unsigned short** about, const gt_blob* extra, void* zero, void* window, unsigned long flags, gt_blob* out) __asm__("CryptUnprotectData");
    void* __stdcall gt_localFree(void* memory) __asm__("LocalFree");
]]

local seal = { file = 'GomezTools/seal.txt' }

-- Открытые ключи автора (ECDSA P-256, X и Y подряд). Новый ключ сначала добавляем сюда версией, подписанной прежним.
local KEYS = {
    'a2a17b2abb899d3c176eeb2d28a147f67afe868337432eaa4f380455037ae0aefbe612211f6836b7be878aa1b81bdc9f240897e27b7d9661ff317a2a3e4d0650',
}

-------------------------------------------------------------------------- SHA-256

local crypt, sha

local function algorithm(name)
    crypt = crypt or ffi.load('bcrypt')
    local out = ffi.new('void*[1]')
    if crypt.gt_cryptOpen(out, (win.wide(name)), nil, 0) ~= 0 then error('Windows не даёт ' .. name, 0) end
    return out[0]
end

-- data: строка или память, для памяти нужен size. raw: 32 байта вместо 64 знаков.
function seal.hash(data, size, raw)
    sha = sha or algorithm('SHA256')
    local handle, out = ffi.new('void*[1]'), ffi.new('uint8_t[32]')
    if crypt.gt_hashOpen(sha, handle, nil, 0, nil, 0, 0) ~= 0 then error('SHA-256 не считается', 0) end
    local ok = crypt.gt_hashAdd(handle[0], ffi.cast('const void*', data), size or #data, 0) == 0 and crypt.gt_hashEnd(handle[0], out, 32, 0) == 0
    crypt.gt_hashClose(handle[0])
    if not ok then error('SHA-256 не считается', 0) end
    if raw then return out end
    local text = {}
    for i = 0, 31 do text[i + 1] = ('%02x'):format(out[i]) end
    return table.concat(text)
end

-------------------------------------------------------------------------- подпись

local function bytes(hex) return (hex:gsub('%x%x', function(pair) return string.char(tonumber(pair, 16)) end)) end

local function signedBy(key, digest, sign)
    local ecdsa, handle, good = algorithm('ECDSA_P256'), ffi.new('void*[1]'), false
    local blob = 'ECS1\32\0\0\0' .. bytes(key) -- BCRYPT_ECDSA_PUBLIC_P256_MAGIC, длина числа, X, Y
    if crypt.gt_keyOpen(ecdsa, nil, (win.wide('ECCPUBLICBLOB')), handle, blob, #blob, 0) == 0 then
        good = crypt.gt_keyCheck(handle[0], nil, digest, 32, sign, #sign, 0) == 0
        crypt.gt_keyClose(handle[0])
    end
    crypt.gt_cryptClose(ecdsa, 0)
    return good
end

-- Разобрать seal.txt. Ответ { version, files = { имя = SHA-256 }, count } или nil и причина.
function seal.open(text)
    local version, sign, list = tostring(text or ''):gsub('\r', ''):match('^# ([%d%.]+)\nsign (%x+)\n(.+)$')
    if not version or #sign ~= 128 then return nil, 'подпись автора испорчена' end
    local digest, good = seal.hash('# ' .. version .. '\n' .. list, nil, true), false
    for _, key in ipairs(KEYS) do good = good or signedBy(key, digest, bytes(sign)) end
    if not good then return nil, 'подпись не автора' end
    local out = { version = version, files = {}, count = 0 }
    for hash, name in list:gmatch('(%x+) ([^\n]+)\n') do
        if #hash == 64 and not out.files[name] then out.files[name], out.count = hash:lower(), out.count + 1 end
    end
    return out
end

--------------------------------------------------------------------------- тайник

local QUIET = 1 -- CRYPTPROTECT_UI_FORBIDDEN: никаких окон посреди игры
local safe

local function turn(name, text)
    local ok, result = pcall(function()
        safe = safe or ffi.load('crypt32')
        local from, to = ffi.new('gt_blob', #text, text), ffi.new('gt_blob')
        if safe[name](from, nil, nil, nil, nil, QUIET, to) == 0 then return end
        local out = ffi.string(to.data, to.size)
        win.kernel.gt_localFree(ffi.cast('void*', to.data))
        return out
    end)
    return ok and result or nil
end

-- Зашифровать строку. Сразу проверяем, что она открывается обратно, иначе nil: лучше открытый файл, чем потерянный токен.
function seal.hide(text)
    local out = turn('gt_protect', text)
    return out and turn('gt_unprotect', out) == text and U.base64(out) or nil
end

-- Открыть. На другом компьютере или под другим пользователем Windows будет nil.
function seal.show(text)
    local ok, data = pcall(U.unbase64, text)
    return ok and data and turn('gt_unprotect', data) or nil
end

return seal
