/* GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt */
/* Проверка самого тулса: те ли в нём файлы, что подписал автор. Собранная DLL лежит рядом, gomez_check.bin: с таким
   окончанием её берёт обновление у тех, у кого стоит 1.19.2 и старше. Зовёт её core\prank.lua.

   Только читает: папку GomezTools и GomezTools.lua. Ничего не меняет, не удаляет, в интернет не ходит, в игру не лезет.
   Подпись сверяет сама, своим ключом, поэтому поправить заодно seal.txt или seal.lua не поможет.

   cl /nologo /utf-8 /O1 /GS- /Gs9999999 /W3 /LD gomez_check.c /Fe:gomez_check.bin /link /NODEFAULTLIB /NOENTRY /Brepro
      /SAFESEH:NO kernel32.lib bcrypt.lib        (x86: игра 32-битная) */
#include <windows.h>
#include <bcrypt.h>

#define EXPORT __declspec(dllexport)
#define MOST 400           /* файлов в списке */
#define BIG (64 << 20)     /* больше такого файла в проекте не бывает */

enum { IDLE, BUSY, CLEAN, CHANGED, UNSURE };

/* Открытый ключ автора, тот же, что в core\seal.lua: ECDSA P-256, X и Y подряд */
static const char KEY[] = "a2a17b2abb899d3c176eeb2d28a147f67afe868337432eaa4f380455037ae0aefbe612211f6836b7be878aa1b81bdc9f240897e27b7d9661ff317a2a3e4d0650";

static volatile LONG state = IDLE;
static WCHAR root[1024];
static char version[32];
static char* changed[MOST];  /* имена лежат в прочитанном seal.txt, его не освобождаем */
static int count, lost;

#pragma function(memset, memcpy)
void* __cdecl memset(void* to, int value, size_t size) { volatile char* p = to; while (size--) *p++ = (char)value; return to; }
void* __cdecl memcpy(void* to, const void* from, size_t size) { volatile char* p = to; const char* q = from; while (size--) *p++ = *q++; return to; }

static int same(const char* a, const char* b, int size) { while (size--) if (*a++ != *b++) return 0; return 1; }
static int digit(char c) { return c >= '0' && c <= '9' ? c - '0' : c >= 'a' && c <= 'f' ? c - 'a' + 10 : c >= 'A' && c <= 'F' ? c - 'A' + 10 : -1; }
static int unhex(const char* text, UCHAR* out, int size)
{
    for (int i = 0; i < size; i++) {
        int a = digit(text[i * 2]), b = a < 0 ? -1 : digit(text[i * 2 + 1]);
        if (b < 0) return 0;
        out[i] = (UCHAR)(a * 16 + b);
    }
    return 1;
}

/* Файл целиком, имя от папки moonloader. Ответ: 1 прочитан, 0 его нет или он пустой, -1 занят. */
static int load(const char* name, char** data, DWORD* size)
{
    WCHAR path[1400];
    int n = lstrlenW(root);
    HANDLE file;
    LARGE_INTEGER length;
    DWORD got = 0;
    memcpy(path, root, n * sizeof(WCHAR));
    path[n++] = L'\\';
    if (!MultiByteToWideChar(CP_UTF8, 0, name, -1, path + n, 1400 - n)) return -1;
    for (; path[n]; n++) if (path[n] == L'/') path[n] = L'\\';
    file = CreateFileW(path, GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, 0, OPEN_EXISTING, FILE_FLAG_SEQUENTIAL_SCAN, 0);
    if (file == INVALID_HANDLE_VALUE) {
        DWORD why = GetLastError();
        return why == ERROR_FILE_NOT_FOUND || why == ERROR_PATH_NOT_FOUND ? 0 : -1;
    }
    *data = 0;
    if (!GetFileSizeEx(file, &length) || length.QuadPart > BIG) { CloseHandle(file); return -1; }
    *size = (DWORD)length.QuadPart;
    if (*size) *data = HeapAlloc(GetProcessHeap(), 0, *size + 1);
    if (*data && (!ReadFile(file, *data, *size, &got, 0) || got != *size)) { HeapFree(GetProcessHeap(), 0, *data); *data = 0; got = 1; }
    CloseHandle(file);
    if (!*data) return *size ? -1 : 0;
    (*data)[*size] = 0;
    return 1;
}

static int sha256(BCRYPT_ALG_HANDLE sha, const char* a, DWORD an, const char* b, DWORD bn, UCHAR* out)
{
    BCRYPT_HASH_HANDLE hash;
    int ok;
    if (BCryptCreateHash(sha, &hash, 0, 0, 0, 0, 0)) return 0;
    ok = !BCryptHashData(hash, (PUCHAR)a, an, 0) && (!bn || !BCryptHashData(hash, (PUCHAR)b, bn, 0)) && !BCryptFinishHash(hash, out, 32, 0);
    BCryptDestroyHash(hash);
    return ok;
}

static int signedByAuthor(const UCHAR* digest, const char* sign)
{
    struct { ULONG magic, size; UCHAR point[64]; } blob;
    UCHAR raw[64];
    BCRYPT_ALG_HANDLE ecdsa;
    BCRYPT_KEY_HANDLE key;
    int good = -1;
    blob.magic = BCRYPT_ECDSA_PUBLIC_P256_MAGIC;
    blob.size = 32;
    if (!unhex(sign, raw, 64) || !unhex(KEY, blob.point, 64)) return 0;
    if (BCryptOpenAlgorithmProvider(&ecdsa, BCRYPT_ECDSA_P256_ALGORITHM, 0, 0)) return -1;
    if (!BCryptImportKeyPair(ecdsa, 0, BCRYPT_ECCPUBLIC_BLOB, &key, (PUCHAR)&blob, sizeof blob, 0)) {
        good = !BCryptVerifySignature(key, 0, (PUCHAR)digest, 32, raw, 64, 0);
        BCryptDestroyKey(key);
    }
    BCryptCloseAlgorithmProvider(ecdsa, 0);
    return good;
}

/* Тот ли файл: 1 тот, 0 другой, 2 его нет или он пустой, -1 не прочитать */
static int whole(BCRYPT_ALG_HANDLE sha, const char* name, const char* hash)
{
    char* data;
    DWORD size;
    UCHAR have[32], want[32];
    int got = load(name, &data, &size), ok;
    if (got <= 0) return got ? -1 : 2;
    ok = sha256(sha, data, size, 0, 0, have);
    HeapFree(GetProcessHeap(), 0, data);
    return ok ? unhex(hash, want, 32) && same((char*)have, (char*)want, 32) : -1;
}

static int check(BCRYPT_ALG_HANDLE sha)
{
    static char self[] = "GomezTools/seal.txt";
    char *text, *from, *to, *sign, *list;
    DWORD size;
    UCHAR digest[32];
    int got = load(self, &text, &size), good, n = lstrlenA(version), last = 0;
    if (got < 0) return UNSURE;
    changed[0] = self;
    if (!got) { count = 1; return CHANGED; }
    for (from = to = text; from < text + size; from++) if (*from != '\r') *to++ = *from;
    *to = 0;
    size = (DWORD)(to - text);

    /* «# версия», «sign подпись», дальше строки «SHA-256 имя». Подписаны первая строка и список. */
    for (sign = text; *sign && *sign != '\n'; sign++);
    if (!*sign || size < 200 || !same(text, "# ", 2) || !same(++sign, "sign ", 5)) { count = 1; return CHANGED; }
    for (list = sign; *list && *list != '\n'; list++);
    if (!*list++ || list - sign != 5 + 128 + 1) { count = 1; return CHANGED; }
    if (!sha256(sha, text, (DWORD)(sign - text), list, (DWORD)(text + size - list), digest)) return UNSURE;
    good = signedByAuthor(digest, sign + 5);
    if (good < 0) return UNSURE;
    if (!good) { count = 1; return CHANGED; }
    if (sign - text != n + 3 || !same(text + 2, version, n)) return UNSURE; /* архив распаковали не целиком */

    /* Файл мог попасться, пока его пишут: другой он, только если через три секунды всё ещё другой */
    for (int pass = 0; pass < 2; pass++) {
        count = lost = 0;
        for (from = list; *from && count < MOST; from = to + 1) {
            for (to = from; *to && *to != '\n'; to++);
            last = !*to;
            *to = 0;
            if (to - from > 65) {
                good = whole(sha, from + 65, from);
                if (!good) changed[count++] = from + 65;
                if (good == 2) lost++;
            }
            if (!last) *to = '\n';
            if (last) break;
            if (!pass) Sleep(1);
        }
        if (!count) return lost ? UNSURE : CLEAN;
        if (!pass) Sleep(3000);
    }
    for (int i = 0; i < count; i++) { for (to = changed[i]; *to && *to != '\n'; to++); *to = 0; }
    return CHANGED;
}

static DWORD WINAPI work(void* unused)
{
    BCRYPT_ALG_HANDLE sha;
    LONG result = UNSURE;
    SetThreadPriority(GetCurrentThread(), THREAD_PRIORITY_LOWEST);
    if (!BCryptOpenAlgorithmProvider(&sha, BCRYPT_SHA256_ALGORITHM, 0, 0)) {
        result = check(sha);
        BCryptCloseAlgorithmProvider(sha, 0);
    }
    InterlockedExchange(&state, result);
    return 0;
}

/* Начать проверку. folder: папка moonloader, now: версия тулса. Ответ сразу, считает отдельный поток. */
EXPORT int __cdecl gomez_check_begin(const WCHAR* folder, const char* now)
{
    HMODULE module;
    HANDLE thread;
    if (InterlockedExchange(&state, BUSY) == BUSY) return 1;
    count = lost = 0;
    /* скрипт могут перезагрузить, пока поток работает: DLL остаётся в игре до её закрытия */
    if (lstrlenW(folder) < 1024 && lstrlenA(now) < 32 && GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_PIN | GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS, (LPCWSTR)&state, &module)) {
        lstrcpyW(root, folder);
        lstrcpyA(version, now);
        thread = CreateThread(0, 0, work, 0, 0, 0);
        if (thread) { CloseHandle(thread); return 1; }
    }
    InterlockedExchange(&state, UNSURE);
    return 0;
}

EXPORT int __cdecl gomez_check_state(void) { return state; }
EXPORT int __cdecl gomez_check_count(void) { return state == CHANGED ? count : 0; }
EXPORT const char* __cdecl gomez_check_name(int i) { return state == CHANGED && i >= 0 && i < count ? changed[i] : 0; }
