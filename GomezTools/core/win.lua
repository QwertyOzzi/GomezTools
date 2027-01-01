-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- Всё, что проект берёт из Windows API. Объявления собраны в одном месте, чтобы блоки
-- не объявляли одно и то же по-разному: в одном скрипте это ошибка ffi.cdef.
local ffi = require 'ffi'

ffi.cdef [[
    int __stdcall MultiByteToWideChar(unsigned int cp, unsigned long flags, const char* source, int sourceLength,
        unsigned short* dest, int destLength);
    int __stdcall WideCharToMultiByte(unsigned int cp, unsigned long flags, const unsigned short* source, int sourceLength,
        char* dest, int destLength, const char* defaultChar, int* usedDefault);
    int __stdcall MoveFileExW(const unsigned short* from, const unsigned short* to, unsigned long flags);
    int __stdcall DeleteFileW(const unsigned short* path);
    int __stdcall CreateDirectoryW(const unsigned short* path, void* security);
    unsigned long __stdcall GetFileAttributesW(const unsigned short* path);
    unsigned long __stdcall GetLastError(void);
    unsigned long __stdcall GetTickCount(void);
    void* __stdcall ShellExecuteW(void* window, const unsigned short* verb, const unsigned short* file,
        const unsigned short* params, const unsigned short* folder, int show);

    typedef struct { unsigned long low, high; } gt_filetime;
    typedef struct {
        unsigned long attr;
        gt_filetime created, accessed, modified;
        unsigned long sizeHigh, sizeLow, reserved0, reserved1;
        unsigned short name[260], alternate[14];
    } gt_finddata;
    typedef struct { unsigned short year, month, weekday, day, hour, minute, second, ms; } gt_systemtime;
    void* __stdcall FindFirstFileW(const unsigned short* pattern, gt_finddata* data);
    int __stdcall FindNextFileW(void* handle, gt_finddata* data);
    int __stdcall FindClose(void* handle);
    int __stdcall FileTimeToLocalFileTime(const gt_filetime* source, gt_filetime* dest);
    int __stdcall FileTimeToSystemTime(const gt_filetime* source, gt_systemtime* dest);

    typedef struct {
        unsigned long cb; unsigned short *reserved, *desktop, *title;
        unsigned long x, y, xSize, ySize, xCount, yCount, fill, flags;
        unsigned short showWindow, reserved2Size; unsigned char* reserved2;
        void *stdIn, *stdOut, *stdErr;
    } gt_startupinfo;
    typedef struct { void *process, *thread; unsigned long processId, threadId; } gt_processinfo;
    int __stdcall CreateProcessW(const unsigned short* app, unsigned short* command, void* processAttr, void* threadAttr,
        int inherit, unsigned long flags, void* environment, const unsigned short* folder, gt_startupinfo* start, gt_processinfo* info);
    int __stdcall GetExitCodeProcess(void* process, unsigned long* code);
    int __stdcall TerminateProcess(void* process, unsigned int code);
    int __stdcall CloseHandle(void* handle);
    unsigned long __stdcall GetWindowsDirectoryW(unsigned short* buffer, unsigned long size);

    // Эти же функции объявляет двигатель HUD, но с другими типами. Поэтому у нас они под своими именами.
    int __stdcall gt_copyFile(const unsigned short* from, const unsigned short* to, int keepExisting) __asm__("CopyFileW");
    void* __stdcall gt_openFile(const unsigned short* name, unsigned long access, unsigned long share, void* security,
        unsigned long mode, unsigned long flags, void* sample) __asm__("CreateFileW");
    int __stdcall gt_readFile(void* handle, void* buffer, unsigned long size, unsigned long* done, void* overlapped) __asm__("ReadFile");
    int __stdcall gt_writeFile(void* handle, const void* buffer, unsigned long size, unsigned long* done, void* overlapped) __asm__("WriteFile");
    int __stdcall gt_seekFile(void* handle, long long to, long long* now, unsigned long from) __asm__("SetFilePointerEx");
    int __stdcall gt_fileSize(void* handle, long long* size) __asm__("GetFileSizeEx");
    int __stdcall gt_getTimes(void* handle, gt_filetime* created, gt_filetime* accessed, gt_filetime* modified) __asm__("GetFileTime");
    int __stdcall gt_setTimes(void* handle, const gt_filetime* created, const gt_filetime* accessed, const gt_filetime* modified) __asm__("SetFileTime");
    int __stdcall gt_removeFolder(const unsigned short* path) __asm__("RemoveDirectoryW");
    unsigned long __stdcall gt_processId(void) __asm__("GetCurrentProcessId");

    typedef struct { void *base, *whole; unsigned long first, size, state, access, kind; } gt_memory;
    size_t __stdcall gt_memoryAbout(const void* address, gt_memory* about, size_t size) __asm__("VirtualQuery");

    typedef struct { unsigned int size; void* window; unsigned long flags; unsigned int count; unsigned long pause; } gt_flash;
    int __stdcall gt_flashWindow(gt_flash* info) __asm__("FlashWindowEx");
    typedef struct { unsigned int size, flags; void* shape; long x, y; } gt_cursor;
    int __stdcall gt_cursorInfo(gt_cursor* info) __asm__("GetCursorInfo");
    void* gt_frontWindow(void) __asm__("GetForegroundWindow");
    int __stdcall gt_playSound(const char* sound, void* module, unsigned long flags) __asm__("PlaySoundA");

    typedef struct { unsigned long a; unsigned short b, c; unsigned char d[8]; } gt_guid;
    long __stdcall gt_knownFolder(const gt_guid* id, unsigned long flags, void* user, unsigned short** path) __asm__("SHGetKnownFolderPath");
    void __stdcall gt_freeText(void* memory) __asm__("CoTaskMemFree");
]]

local kernel = ffi.load('kernel32')
local win = { kernel = kernel, ANSI = 0, UTF8 = 65001, CP1251 = 1251 }

local INVALID = ffi.cast('void*', -1)

-- Почему Windows отказала в последний раз. Только для записи файлов, по остальным вызовам причина не нужна.
local WHY = {
    [2] = 'файла нет', [3] = 'папки нет', [5] = 'Windows не пускает к файлу', [19] = 'диск защищён от записи', [32] = 'файл держит другая программа',
    [33] = 'файл держит другая программа', [39] = 'на диске кончилось место', [112] = 'на диске кончилось место', [1224] = 'файл держит другая программа',
}
local code = 0
kernel.GetLastError() -- найти функцию заранее: поиск сам меняет этот номер
local function refused() code = tonumber(kernel.GetLastError()) return false end
function win.why() return WHY[code] or ('ошибка Windows %d'):format(code) end

-- Строка в UTF-16 с нулём на конце. page: в какой кодировке пришёл текст.
function win.wide(text, page)
    text = tostring(text or '')
    page = page or win.UTF8
    local length = kernel.MultiByteToWideChar(page, 0, text, #text, nil, 0)
    local buffer = ffi.new('unsigned short[?]', length + 1)
    if length > 0 then kernel.MultiByteToWideChar(page, 0, text, #text, buffer, length) end
    buffer[length] = 0
    return buffer, length
end

function win.narrow(wide, page, length)
    page = page or win.UTF8
    length = length or -1
    local source = ffi.cast('const unsigned short*', wide)
    local size = kernel.WideCharToMultiByte(page, 0, source, length, nil, 0, nil, nil)
    if size <= 0 then return '' end
    local buffer = ffi.new('char[?]', size)
    kernel.WideCharToMultiByte(page, 0, source, length, buffer, size, nil, nil)
    return ffi.string(buffer, length < 0 and size - 1 or size)
end

-- Пути MoonLoader отдаёт в системной кодировке (ANSI), текст внутри проекта в UTF-8.
function win.utf8ToAnsi(text) local wide, n = win.wide(text, win.UTF8); return n > 0 and win.narrow(wide, win.ANSI, n) or '' end
function win.ansiToUtf8(text) local wide, n = win.wide(text, win.ANSI); return n > 0 and win.narrow(wide, win.UTF8, n) or '' end

-- Можно ли читать этот кусок памяти. at: число, адрес. Спрашиваем Windows, саму память не трогаем.
local memory
function win.readable(at, size)
    memory = memory or ffi.new('gt_memory')
    local till = at + size
    while at < till do
        if kernel.gt_memoryAbout(ffi.cast('void*', at), memory, ffi.sizeof(memory)) == 0 then return false end
        -- 0x1000: память выдана, 0xEE: любой доступ на чтение, 0x100: страница-ловушка
        if memory.state ~= 0x1000 or bit.band(memory.access, 0xEE) == 0 or bit.band(memory.access, 0x100) ~= 0 then return false end
        at = tonumber(ffi.cast('uintptr_t', memory.base)) + memory.size
    end
    return true
end

-- Сколько у игры свободной памяти: всего и самый большой сплошной кусок, в МБ. Игра 32-битная, место раздроблено.
function win.room()
    memory = memory or ffi.new('gt_memory')
    local at, all, most = 0x10000, 0, 0
    while at < 0xFFFF0000 and kernel.gt_memoryAbout(ffi.cast('void*', at), memory, ffi.sizeof(memory)) ~= 0 do
        if memory.state == 0x10000 then all, most = all + memory.size, math.max(most, memory.size) end
        at = tonumber(ffi.cast('uintptr_t', memory.base)) + memory.size
    end
    return math.floor(all / 1048576), math.floor(most / 1048576)
end

function win.ticks() return tonumber(kernel.GetTickCount()) end
function win.processId() return tonumber(kernel.gt_processId()) end -- свой у каждого запуска игры

-- Файл или папка по пути в UTF-8: 'file', 'folder' или nil.
function win.kind(path)
    local attr = tonumber(kernel.GetFileAttributesW((win.wide(path))))
    if attr == 0xFFFFFFFF or attr == -1 then return end
    return math.floor(attr / 16) % 2 == 1 and 'folder' or 'file'
end

-- Перенос с заменой: либо старый файл целиком, либо новый целиком.
function win.replaceFile(from, to, page)
    return kernel.MoveFileExW((win.wide(from, page)), (win.wide(to, page)), 0x1 + 0x8) ~= 0
end

-- Файл целиком по пути в UTF-8: io.open понимает только системную кодировку. Чужие программы файлу не мешают.
function win.readFile(path)
    local handle = kernel.gt_openFile((win.wide(path)), 0x80000000, 7, nil, 3, 0x80, nil)
    if handle == INVALID or handle == nil then return end
    local size, done, text = ffi.new('long long[1]'), ffi.new('unsigned long[1]'), nil
    if kernel.gt_fileSize(handle, size) ~= 0 and size[0] < 268435456 then
        local length = tonumber(size[0])
        local buffer = ffi.new('char[?]', length + 1)
        if length == 0 or kernel.gt_readFile(handle, buffer, length, done, nil) ~= 0 and done[0] == length then
            text = ffi.string(buffer, length)
        end
    end
    kernel.CloseHandle(handle)
    return text
end

-- Большой файл кусками. Возвращает функцию: каждый вызов отдаёт указатель и сколько байт, в конце nil.
function win.pieces(path, size)
    local handle = kernel.gt_openFile((win.wide(path)), 0x80000000, 7, nil, 3, 0x80, nil)
    if handle == INVALID or handle == nil then return end
    local buffer, done = ffi.new('char[?]', size), ffi.new('unsigned long[1]')
    return function()
        if handle == nil then return end
        if kernel.gt_readFile(handle, buffer, size, done, nil) == 0 or done[0] == 0 then
            kernel.CloseHandle(handle)
            handle = nil
            return
        end
        return buffer, tonumber(done[0])
    end
end

-- Читать файл с любого места, не забирая его в память. read(at, count): байты в своём буфере или nil, если их там нет.
function win.reader(path)
    local handle = kernel.gt_openFile((win.wide(path)), 0x80000000, 7, nil, 3, 0x80, nil)
    if handle == INVALID or handle == nil then return end
    local size, done = ffi.new('long long[1]'), ffi.new('unsigned long[1]')
    local source = { size = kernel.gt_fileSize(handle, size) ~= 0 and tonumber(size[0]) or 0 }
    function source.read(at, count)
        if not handle or at < 0 or count < 0 or at + count > source.size then return end
        local buffer = ffi.new('uint8_t[?]', count + 1)
        if count == 0 then return buffer end
        if kernel.gt_seekFile(handle, at, nil, 0) == 0 or kernel.gt_readFile(handle, buffer, count, done, nil) == 0 or done[0] ~= count then return end
        return buffer
    end
    function source.close()
        if handle then kernel.CloseHandle(handle) end
        handle = nil
    end
    return source
end

-- Одинаковые ли два файла. Сравниваем кусочками.
function win.same(one, two)
    local a, b = win.reader(one), win.reader(two)
    local same = a ~= nil and b ~= nil and a.size == b.size
    local at = 0
    while same and at < a.size do
        local count = math.min(65536, a.size - at)
        local x, y = a.read(at, count), b.read(at, count)
        same = x ~= nil and y ~= nil and ffi.string(x, count) == ffi.string(y, count)
        at = at + count
    end
    if a then a.close() end
    if b then b.close() end
    return same
end

-- Когда файл меняли в последний раз, с точностью до сотен наносекунд. nil, если его нет или он занят.
function win.modified(path)
    local handle = kernel.gt_openFile((win.wide(path)), 0x80000000, 7, nil, 3, 0x80, nil)
    if handle == INVALID or handle == nil then return end
    local time = ffi.new('gt_filetime')
    local ok = kernel.gt_getTimes(handle, nil, nil, time) ~= 0
    kernel.CloseHandle(handle)
    return ok and time or nil
end

-- Записать файл сразу на место. time: какое время изменения ему поставить, без него будет нынешнее. text: строка или
-- байты, тогда size говорит, сколько их.
function win.putFile(path, text, time, size)
    size = size or #text
    local handle = kernel.gt_openFile((win.wide(path)), 0x40000000, 0, nil, 2, 0x80, nil)
    if handle == INVALID or handle == nil then return refused() end
    local done = ffi.new('unsigned long[1]')
    local ok = size == 0 or kernel.gt_writeFile(handle, text, size, done, nil) ~= 0 and done[0] == size
    if not ok then refused() end
    if ok and time then kernel.gt_setTimes(handle, nil, nil, time) end
    kernel.CloseHandle(handle)
    return ok
end

-- Записать целиком: сначала рядом, потом подменить, чтобы при сбое уцелел старый файл.
function win.writeFile(path, text, time)
    local temp = path .. '.new'
    local whole = win.putFile(temp, text, time)
    if whole and win.replaceFile(temp, path) then return true end
    win.deleteFile(temp)
    -- Записалось, а подменить не дали: только что созданный файл держит антивирус. Место есть, пишем прямо в файл.
    return whole and win.putFile(path, text, time)
end

function win.copyFile(from, to)
    if kernel.gt_copyFile((win.wide(from)), (win.wide(to)), 0) ~= 0 then return true end
    return refused()
end

-- Поставить на место готовый файл: так же бережно, как writeFile, но без чтения в память.
function win.placeFile(from, to)
    local temp = to .. '.new'
    local whole = win.copyFile(from, temp)
    if whole and win.replaceFile(temp, to) then return true end
    win.deleteFile(temp)
    return whole and win.copyFile(from, to)
end
function win.deleteFile(path, page) return kernel.DeleteFileW((win.wide(path, page))) ~= 0 end
function win.dropFolder(path) return kernel.gt_removeFolder((win.wide(path))) ~= 0 end -- только пустую, полную Windows не отдаст
function win.makeFolder(path)
    if kernel.CreateDirectoryW((win.wide(path)), nil) ~= 0 then return true end
    refused()
    return win.kind(path) == 'folder'
end
function win.makeFolders(path) -- вместе с папками, в которых она лежит
    if win.kind(path) == 'folder' then return true end
    local parent = path:match('^(.+)\\[^\\]+$')
    return parent ~= nil and win.makeFolders(parent) and win.makeFolder(path)
end

-- Открыть файл, папку или ссылку так же, как двойным щелчком. params нужен для проводника.
function win.open(target, params)
    local ok, result = pcall(function()
        return ffi.load('shell32').ShellExecuteW(nil, (win.wide('open')), (win.wide(target)),
            params and (win.wide(params)) or nil, nil, 1)
    end)
    return ok and tonumber(ffi.cast('uintptr_t', result)) > 32
end

-- Проводник может прокачать оконные сообщения прямо внутри вызова, поэтому без JIT.
jit.off(win.open, true)

function win.showInFolder(path) return win.open('explorer.exe', '/select,"' .. path .. '"') end

-- Папка «Загрузки» в UTF-8. Её могли перенести на другой диск, поэтому спрашиваем Windows.
function win.downloads()
    local ok, folder = pcall(function()
        local id, path = ffi.new('gt_guid', { 0x374DE290, 0x123F, 0x4565, { 0x91, 0x64, 0x39, 0xC4, 0x92, 0x5E, 0x46, 0x7B } }), ffi.new('unsigned short*[1]')
        if ffi.load('shell32').gt_knownFolder(id, 0, nil, path) ~= 0 then return end
        local text = win.narrow(path[0])
        ffi.load('ole32').gt_freeText(path[0])
        return text
    end)
    if ok and folder and folder ~= '' then return folder end
    return win.ansiToUtf8(os.getenv('USERPROFILE') or 'C:\\Users\\Public') .. '\\Downloads'
end

-- Удалить папку со всем, что внутри. Только то, что проект сам и создал: путь обязан лежать в его data.
function win.removeTree(path)
    if not path:find('\\GomezTools\\data\\', 1, true) or path:find('..', 1, true) then return false end
    local list = win.scan(path)
    local item = list and list()
    while item do
        if item.name ~= '.' and item.name ~= '..' then
            if item.folder then win.removeTree(path .. '\\' .. item.name) else win.deleteFile(path .. '\\' .. item.name) end
        end
        item = list()
    end
    return kernel.gt_removeFolder((win.wide(path))) ~= 0
end

-- Перебор папки порциями, чтобы большая папка не подвешивала игру.
-- Возвращает функцию: каждый вызов отдаёт следующий файл или nil, 'end' | 'error'.
-- mask: какие имена нужны, например '*.zip'. Без неё все.
function win.scan(folder, mask)
    local data = ffi.new('gt_finddata')
    local handle = kernel.FindFirstFileW((win.wide(folder:gsub('[\\/]+$', '') .. '\\' .. (mask or '*'))), data)
    if handle == INVALID or handle == nil then return nil end
    local first, closed = true, false
    local function close()
        if not closed then closed = true; kernel.FindClose(handle) end
    end
    return function()
        if closed then return end
        if not first and kernel.FindNextFileW(handle, data) == 0 then return close() end
        first = false
        return {
            name   = win.narrow(data.name),
            folder = math.floor(tonumber(data.attr) / 16) % 2 == 1,
            size   = tonumber(data.sizeHigh) * 4294967296 + tonumber(data.sizeLow),
            time   = tonumber(data.modified.high) * 4294967296 + tonumber(data.modified.low),
            low    = tonumber(data.modified.low), high = tonumber(data.modified.high),
        }
    end, close
end

-- Самый свежий файл по маске, изменённый не раньше since (секунды UTC, как os.time). Папка может быть
-- большой, поэтому имя достаём только у подходящих.
function win.newest(folder, mask, since)
    local data = ffi.new('gt_finddata')
    local handle = kernel.FindFirstFileW((win.wide(folder .. '\\' .. mask)), data)
    if handle == INVALID or handle == nil then return end
    local name, size, best = nil, 0, win.fileTime(since)
    repeat
        local time = tonumber(data.modified.high) * 4294967296 + tonumber(data.modified.low)
        if time >= best then name, size, best = win.narrow(data.name), tonumber(data.sizeLow), time end
    until kernel.FindNextFileW(handle, data) == 0
    kernel.FindClose(handle)
    return name, size
end

-- os.time() в счёт файловой системы (сотни наносекунд с 1601 года) и обратно.
function win.fileTime(seconds) return (seconds + 11644473600) * 10000000 end
function win.unixTime(time) return math.floor(time / 10000000 - 11644473600) end

-- Время файла: 2026, 12, 23, 21, 30 по местному времени.
function win.fileDate(entry)
    local source, here, parts = ffi.new('gt_filetime'), ffi.new('gt_filetime'), ffi.new('gt_systemtime')
    source.low, source.high = entry.low, entry.high
    if kernel.FileTimeToLocalFileTime(source, here) == 0 or kernel.FileTimeToSystemTime(here, parts) == 0 then return end
    return parts.year, parts.month, parts.day, parts.hour, parts.minute
end

-------------------------------------------------------------------- окно и звук

-- Виден ли сейчас курсор мыши, кто бы его ни показал. Не узнали: false.
local cursor, user32
function win.cursorShown()
    local ok, shown = pcall(function()
        user32 = user32 or ffi.load('user32') -- спрашиваем каждый кадр, поэтому библиотеку ищем один раз
        cursor = cursor or ffi.new('gt_cursor')
        cursor.size = ffi.sizeof(cursor)
        return user32.gt_cursorInfo(cursor) ~= 0 and bit.band(cursor.flags, 1) ~= 0 and cursor.shape ~= nil
    end)
    return ok and shown
end

-- Игра сейчас перед глазами или свёрнута. isGameWindowForeground из MoonLoader с включённым Анти-АФК всегда отвечает «да»:
-- она смотрит на отметку в самой игре, а её Анти-АФК и подменяет. Поэтому спрашиваем Windows.
function win.front()
    local ok, front = pcall(function()
        user32 = user32 or ffi.load('user32')
        local own = readMemory(0xC8CF88, 4, false) % 2 ^ 32
        if own == 0 then error('окна ещё нет', 0) end
        return tonumber(ffi.cast('uintptr_t', user32.gt_frontWindow())) == own
    end)
    if ok then return front end
    return isGameWindowForeground()
end

-- Мигать значком на панели задач, пока игру не развернут.
function win.flash()
    return pcall(function()
        local info = ffi.new('gt_flash')
        info.size, info.window, info.flags = ffi.sizeof(info), ffi.cast('void*', readMemory(0xC8CF88, 4, false)), 3 + 12
        ffi.load('user32').gt_flashWindow(info)
    end)
end

-- Проиграть звук: содержимое файла wav. Слышно и в свёрнутой игре. nil останавливает.
local playing -- пока звучит, память должна жить
function win.sound(wav)
    return pcall(function()
        ffi.load('winmm').gt_playSound(wav, nil, wav and 0x1 + 0x2 + 0x4 or 0)
        playing = wav
    end)
end

-- Мигая окном, Windows сама вызывает обработчик сообщений игры, то есть снова нас: поэтому без JIT.
jit.off(win.flash, true)
jit.off(win.sound, true)

return win
