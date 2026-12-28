/* GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt */
/* Сообщения GomezTools в чате Аризоны целой плашкой: фон с медленным переливом, цветные части, знак проекта
   там, где его просит разметка, ник внутри своей плашкой, плавное появление. Несколько строк подряд могут быть
   одним блоком: общая плашка, большой знак слева и строки текста со своим шагом. Каждая строка чата рисует
   в своих границах ту часть, которая в них попала. Работает поверх кода плашек ников (plashka_native.c):
   тот правит чат в четырёх местах и зовёт отсюда rect, label, find и extra вместо своих функций,
   а мы для чужих строк зовём его.

   Какие сообщения наши, решает Lua: перед отправкой она кладёт в record отпечаток текста и разметку.
   Заодно запоминаем всё, что чат разбирает (said): отсюда Lua слышит строки, до которых событие SA-MP не доходит.
   Собранные байты лежат в core\native.lua, таблицы PLATE и PLATE_CODE. Сам этот файл скрипту не нужен,
   он для правок. Код не зависит от места в памяти, а сразу после него идут данные (S).

   gcc -m32 -march=pentium4 -mfpmath=sse -O2 -fPIC -ffreestanding -fno-builtin -fno-stack-protector
       -fno-asynchronous-unwind-tables -fvisibility=hidden -fno-tree-loop-distribute-patterns
       -mincoming-stack-boundary=2 -mstackrealign -fno-plt -fcf-protection=none -c gomez_plate.c -o plate.o
   ld -m elf_i386 -T plate.ld -o plate.elf plate.o && objcopy -O binary -j .text plate.elf plate.bin
   plate.ld: SECTIONS { . = 0; .text : { *(.text*) *(.rodata*) *(.got*) *(.data*) . = ALIGN(16); } S = .;
             /DISCARD/ : { *(.comment) *(.note*) *(.eh_frame*) *(.bss*) } }
   Поменял поля shared, record или card: поправь и описание gt_plates в core\native.lua. */

typedef unsigned char u8;
typedef unsigned short u16;
typedef unsigned int u32;
#define THISCALL __attribute__((thiscall))
#define STDCALL __attribute__((stdcall))
#define EXPORT __attribute__((used))

typedef struct { float x, y; } vec2;
typedef struct { float x, y, u, v; u32 color; } vertex;

/* кусок строки чата, который рисуется плашкой: std::string лежит с четвёртого байта */
typedef struct { char* far; u32 rest[3]; u32 size, room; } string;
typedef struct { void* table; string text; } item;

/* ImDrawList, до нужных полей */
typedef struct { u8 skip[0x28]; u32 first; vec2* uv; void* name; vertex* vertices; u16* indices; } list;

/* из plashka_native.c */
typedef struct { char name[28]; u32 on; u32 effect, count, color[6]; float speed; u32 text, outline; u32 stamp, grid[100]; } nick;
typedef void (THISCALL *text_fn)(void* self, void* font, float size, const vec2* at, u32 color, const char* from, const char* to,
    float wrap, void* clip, u32 extra1, u32 extra2);
typedef void (THISCALL *reserve_fn)(list* self, int indices, int vertices);
typedef struct { text_fn text; reserve_fn reserve; u32 (STDCALL *tick)(void); float round, pad, x, y; u32 count; nick nick[64]; } nicks;

typedef struct { void* font; float size; vec2* at; u32 color; const char* from; const char* to; float wrap; void* clip; u32 extra1, extra2; } label_args;
typedef struct { void* skip[2]; void* font; void* outline; } fonts;

enum { PIECES = 16, RECORDS = 256, SEEN = 64, MARK = 12, LONGEST = 320, CARDS = 8, LINES = 8 };
enum { SAID = 32768, SAID_LONG = 112, SAID_PARTS = 16 }; /* места под последние куски чужих строк, буквы в одном месте, мест на кусок */
enum { CORNER = 5, MIDDLE = 62, COLUMNS = CORNER * 2 + MIDDLE, ROWS = 6 };
enum { VERTICES = COLUMNS * ROWS, INDICES = (COLUMNS - 1) * (ROWS - 1) * 6 + 12 };
enum { SIDES = 16 };                               /* точка состояния: сколько углов у круга */
/* piece.kind, младший байт: черта перед частью, ник, точка перед частью (полная или кольцом), вместо букв
   знак проекта. Остальное: цвет точки */
enum { LINE = 1, NICK = 2, DOT = 4, RING = 8, BOT = 16 };
/* и только в рекламе: слово на цветной подложке, кнопка, буквы без тени. Цвет подложки там же, где цвет точки */
enum { PILL = 32, BUTTON = 64, FLAT = 128 };
/* Вид плашки, четвёртый бит record.kind и дальше: своя, а у рекламы окно, билет и одна строка */
enum { OWN, WINDOW, TICKET, STRIP };
enum { SLIDE = 260, SHINE_FROM = 200, SHINE = 900, FRESH = 1500, LATE = 4000, NEVER = 1000000, CYCLE = 14000 }; /* мс */
enum { LIGHT_FROM = 180, LIGHT_EACH = 150, LIGHT = 240 };  /* мс: точки загораются по очереди */
enum { DRAW_FROM = 60, DRAW = 560, WAKE = 160, BLINK = 200, AGAIN = 300, EACH = 5600 }; /* мс: знак рисуется линией, бот открывает глаза и моргает */
enum { POINTS = 32, CAP = 4, RIBS = POINTS + 2 * CAP };

typedef struct { u16 from, to; float before; u32 color, kind; } piece;
/* tick: когда отправили, shown: когда впервые нарисовали, card: номер блока с единицы, line: какая в нём строка */
/* Только у рекламы. skin: три цвета перелива и цвет кнопки, hot: над плашкой мышь (ставит Lua),
   drawn, box: когда и где чат нарисовал эту строку, по ним Lua узнаёт, что нажали на неё. */
typedef struct {
    u32 hash, size, kind, tick, shown, hits, count, card, line, hot, drawn, skin[4]; float box[4];
    piece piece[PIECES];
} record;
/* Блок. Строк текста в нём на одну меньше, чем строк чата, чтобы сверху и снизу был воздух. У последней строки
   чата текст свой, его видно, только если блок развалился: между строками влезла чужая.
   row, text: разметка и буквы каждой строки, их оставляет find. at, size, wide: где стоят части и какой ширины
   строка, measured, now: при каком вызове rect и в какое время это меряли. y, turn: где и когда чат рисовал
   строку, gap: сколько от неё до следующей, step: последнее измеренное из них. knob: у рекламы левый край кнопки
   (у билета линия отрыва), правый её край и место букв. */
typedef struct {
    u32 lines, shown, measured, now; float step;
    record* row[LINES];
    float wide[LINES], y[LINES], gap[LINES]; u32 turn[LINES];
    float at[LINES][PIECES], size[LINES][PIECES];
    char text[LINES][LONGEST];
    float knob[3];
} card;

typedef struct { const char* at; u32 size, tick, part; char text[SAID_LONG]; } slot;

typedef struct {
    /* код плашек ников */
    int (*old_rect)(list*, vec2** args, item*);
    void (*old_label)(void*, label_args*, fonts*);
    int (*old_find)(const char*, u32, u32, u32*);
    float (*old_extra)(item*);
    float (THISCALL *width)(item*);                /* сам чат: ширина текста куска */
    void (*colors)(nick*, u32 now);
    void (*fill)(const nick*, vertex*, u16*, u32 first, const vec2* uv, float x0, float y0, float x1, float y1, float round, u32 swap);
    nicks* names;
    /* ставит Lua */
    u32 on, motion;
    u32 ramp[4][3];                                /* три цвета перелива для каждого вида событий, 0xRRGGBB */
    u32 eye[4];                                    /* цвет глаз бота для каждого вида */
    u32 index[RECORDS];                            /* отпечатки подряд, чтобы искать быстро */
    record record[RECORDS];
    card card[CARDS];
    /* для проверки, что чат нас слышит */
    u32 calls, missed, miss_size;
    char miss[256];
    /* между фоном и текстом одной строки */
    u32 now_look;
    record* now;
    vec2 tail;                                     /* где последняя часть, её дописывает сам чат */
    float x, y0, y1, k, alpha, at[PIECES], wide[PIECES];
    u32 age, turn;                                 /* turn: который это вызов rect */
    card* block;                                   /* строка рисует часть блока, иначе ноль */
    float top, bottom, low, high;                  /* края всей плашки блока и границы этой строки */
    struct { item* who; u32 hash, born; } seen[SEEN];
    u32 next_seen;
    record plain;                                  /* разметка для строк, о которых Lua уже не помнит */
    /* Что чат разбирал, по кругу. listen ставит Lua, heard: сколько мест занято всего. Строка с несколькими
       цветами или значками приходит несколькими кусками. at: где кусок лежал в памяти чата, part: который это
       по счёту отрезок длинного куска, size: сколько букв от него и до конца. Мест много: если игра спала
       свёрнутой, при возврате чат разбирает сразу всё, что за это время пришло. */
    u32 listen, heard, last_size;
    const char* last;
    slot* said;                                    /* SAID мест, память под них выделяет и освобождает Lua */
} shared;

__attribute__((visibility("hidden"))) extern shared S;

static const char mark[MARK] = { '[', 'G', 'o', 'm', 'e', 'z', 'T', 'o', 'o', 'l', 's', ']' };

/* ---------------------------------------------------------------- чья строка */

static int ours(const char* text, u32 size) {
    if (size < MARK || size > LONGEST) return 0;
    for (u32 i = 0; i < MARK; i++) if (text[i] != mark[i]) return 0;
    return 1;
}

EXPORT u32 hash(const char* text, u32 size) {
    u32 h = 2166136261u;
    for (u32 i = 0; i < size; i++) h = (h ^ (u8)text[i]) * 16777619u;
    return h;
}

static record* known(const char* text, u32 size) {
    while (size > MARK && (u8)text[size - 1] <= ' ') size--;            /* чат мог дописать в конец пробел */
    u32 h = hash(text, size);
    for (u32 i = 0; i < RECORDS; i++) if (S.index[i] == h && S.record[i].size == size) return &S.record[i];
    return 0;
}

/* Скрипт перезапустили, а строка в чате осталась: разметки уже нет, пишем всё после подписи белым. */
static record* record_of(const char* text, u32 size) {
    record* r = known(text, size);
    if (r) return r;
    r = &S.plain;
    r->hash = hash(text, size); r->size = size; r->kind = 0; r->tick = 0; r->shown = 0; r->count = 1; r->card = 0;
    r->piece[0].from = size > MARK + 1 ? MARK + 1 : MARK; r->piece[0].to = size; r->piece[0].before = 0; r->piece[0].color = 0xFFFFFF; r->piece[0].kind = 0;
    return r;
}

static const char* text_of(const item* it) { return it->text.room > 15 ? it->text.far : (const char*)&it->text; }

/* Строка блока: её буквы нужны и соседям, ведь рисуют её вместе. */
static void keep(record* r, const char* text) {
    card* c = &S.card[r->card - 1];
    if (r->line >= LINES) return;
    for (u32 i = 0; i < r->size; i++) c->text[r->line][i] = text[i];
    c->row[r->line] = r;
}

/* Запомнить кусок. Если в нём есть упоминания, чат ищет в одном и том же куске несколько раз подряд, каждый раз
   дальше от начала: считаем только первый. */
static void listen(const char* text, u32 from, u32 size) {
    if (!S.listen || !S.said || from >= size || (from && text == S.last && size == S.last_size)) return;
    S.last = text;
    S.last_size = size;
    u32 tick = S.names->tick();
    for (u32 part = 0; from < size && part < SAID_PARTS; part++) {
        slot* s = &S.said[S.heard % SAID];
        s->at = text + from;
        s->size = size - from;
        s->tick = tick;
        s->part = part;
        for (u32 i = 0; from < size && i < SAID_LONG; i++) s->text[i] = text[from++];
        S.heard++;
    }
}

/* Чат разбирает новую строку. Ответ как у прежней функции: 0 ничего, 1 упоминание с '@', 2 плашка, в out её место и длина. */
EXPORT int find(const char* text, u32 from, u32 size, u32* out) {
    listen(text, from, size);
    int kind = S.old_find(text, from, size, out);
    if (!S.on) return kind;
    S.calls++;
    u32 last = kind ? out[0] : size;
    for (u32 i = from; i + MARK <= size && i <= last; i++) {
        if (text[i] != '[' || !ours(text + i, size - i)) continue;
        record* r = known(text + i, size - i);
        if (r) {
            r->hits++;
            if (r->card) keep(r, text + i);
            out[0] = i;
            out[1] = size - i;
            return 2;
        }
        S.missed++;                                /* запомним, что пришло: пригодится для журнала */
        S.miss_size = size;
        for (u32 c = 0; c < sizeof S.miss; c++) S.miss[c] = c < size ? text[c] : 0;
        break;
    }
    return kind;
}

/* --------------------------------------------------------------------- размеры */

/* Ширину меряет сам чат: на время подставляем ему в кусок нужную часть строки. */
static float width(item* it, const char* text, u32 size) {
    char part[LONGEST + 1];
    if (!size || size > LONGEST) return 0;
    for (u32 i = 0; i < size; i++) part[i] = text[i];
    part[size] = 0;
    string keep = it->text;
    it->text.far = part; it->text.size = size; it->text.room = LONGEST;
    float wide = S.width(it);
    it->text = keep;
    return wide;
}

/* Чат меряет упоминание с полями: к ширине любого куска прибавляет одно и то же (в игре 6 пикселей).
   Сколько именно, узнаём сами: у строки из 16 нулей поле одно, а текста вдвое больше, чем у восьми. */
static float margin(item* it) {
    static const char zeros[] = "0000000000000000";
    float one = width(it, zeros, 8), two = width(it, zeros, 16), pad = 2 * one - two;
    return pad > 0 && pad < one ? pad : 0;
}

static float snap(float y) { return (float)(int)(y + .501f); }
static float clamp(float v, float low, float high) { return v < low ? low : v > high ? high : v; }
static u32 look_of(const record* r) { return r->kind >> 4 & 7; }

/* Размеры блока заданы в пикселях для обычного чата, где строка высотой 17 и шаг 19. */
enum { TALL = 17, STEP = 19, AIR = 4, ROW = 18, SIDE = 12, BIG = 42, AFTER = 13 };
static float px(float k, float n) { return n * 18 / TALL * k; }

/* Сторона знака. В обычном сообщении он чуть ниже плашки, а у блока один на всю высоту. */
static float small(float k) { return snap(13.76f * k); }
static float large(float k, u32 lines) {
    float fit = (float)(lines - 1) * STEP + TALL - 2 * AIR - 18;
    return snap(px(k, clamp(fit, 18, BIG)));
}

/* Где стоит каждая часть строки. Возвращает ширину всей плашки. */
static float layout(item* it, const char* text, u32 size, const record* r, float k, float* at, float* wide) {
    float x = (look_of(r) == STRIP ? 8 : 9) * k, after = x, extra = margin(it);
    if (r->card) { after = px(k, SIDE); x = after + large(k, S.card[r->card - 1].lines) + px(k, AFTER); }
    for (u32 i = 0; i < r->count && i < PIECES; i++) {
        const piece* p = &r->piece[i];
        if (p->kind & BOT) {
            at[i] = 7 * k;
            wide[i] = small(k);
            x = at[i] + wide[i];
            continue;
        }
        float pad = p->kind & NICK ? S.names->pad + 1 : 0;
        x += p->before * k + pad + (p->kind & (DOT | RING) ? 11 * k : 0);
        at[i] = x;
        wide[i] = p->to <= size && p->from < p->to ? width(it, text + p->from, p->to - p->from) - extra : 0;
        x += wide[i] + pad;
    }
    return x + after;
}

/* Насколько плашка шире простого текста: чат прибавит это сам. */
EXPORT float extra(item* it) {
    const char* text = text_of(it);
    u32 size = it->text.size;
    if (!ours(text, size)) return S.old_extra(it);
    float at[PIECES], wide[PIECES];
    return layout(it, text, size, record_of(text, size), S.k > 0 ? S.k : 1, at, wide) - S.width(it);
}

/* ------------------------------------------------------------------------- фон */

static const u8 stops[4] = { 0, 90, 180, 255 };    /* места трёх цветов на круге: 0, 0.35, 0.7, снова первый */
static const float turn[CORNER][2] = { { 1, 0 }, { .92388f, .38268f }, { .70711f, .70711f }, { .38268f, .92388f }, { 0, 1 } };

/* Цвет перелива в точке круга place (0..1), white сколько подмешать белого (меньше нуля: затемнить), alpha 0..1. */
static u32 paint(const u32* ramp, float place, float white, float alpha, u32 swap) {
    place -= (float)(int)place;
    if (place < 0) place += 1;
    float at = place * 255;
    u32 i = at < stops[1] ? 0 : at < stops[2] ? 1 : 2;
    float part = (at - stops[i]) / (stops[i + 1] - stops[i]);
    part = part * part * (3 - 2 * part);
    u32 from = ramp[i], to = ramp[(i + 1) % 3], color = 0;
    for (int shift = 16; shift >= 0; shift -= 8) {
        float a = (float)(from >> shift & 255), b = (float)(to >> shift & 255);
        float v = a + (b - a) * part;
        v += white > 0 ? (255 - v) * white : v * white;
        color |= (u32)clamp(v, 0, 255) << (swap ? 16 - shift : shift);
    }
    return color | (u32)(clamp(alpha, 0, 1) * 255) << 24;
}

/* Скруглённый прямоугольник сеткой COLUMNS на ROWS с мягкими краями. age: сколько мс плашка на экране.
   above и below: сколько блока ещё выше и ниже этой строки. С той стороны край ровный, без скругления
   и сглаживания, а цвет зависит только от места в блоке, поэтому на стыке строк шва нет. */
EXPORT void plate(vertex* v, u16* n, u32 first, const vec2* uv, float x0, float y0, float x1, float y1,
                  float k, u32 kind, u32 now, u32 age, u32 swap, float above, float below) {
    const u32* ramp = S.ramp[kind & 3];
    float round = 4 * k, half = (y1 - y0) / 2, high = above + y1 - y0 + below;
    int block = above > 0 || below > 0;            /* у блока перелив идёт чуть наискось, сверху он светлее */
    if (round > half) round = half;
    if (round > (x1 - x0) / 2) round = (x1 - x0) / 2;
    float phase = S.motion ? (float)(now % CYCLE) / CYCLE : 0;
    float alpha = S.motion && age < SLIDE ? (float)age / SLIDE : 1;
    alpha *= .95f;
    /* блик: один раз проходит слева направо */
    int shines = S.motion && age > SHINE_FROM && age < SHINE_FROM + SHINE;
    float reach = 90 * k, slope = block ? .7f : 0;
    float shine = shines ? x0 - reach + (x1 - x0 + 2 * reach + slope * high) * (float)(age - SHINE_FROM) / SHINE : 0;

    for (u32 c = 0; c < COLUMNS; c++) {
        float cx, nx = 0, ny = 1;                  /* центр дуги и направление от него */
        if (c < CORNER) { nx = -turn[c][0]; ny = turn[c][1]; cx = x0 + round; }
        else if (c >= COLUMNS - CORNER) { u32 i = COLUMNS - 1 - c; nx = turn[i][0]; ny = turn[i][1]; cx = x1 - round; }
        else cx = x0 + round + (x1 - x0 - 2 * round) * (float)(c - CORNER + 1) / (MIDDLE + 1);
        float in = round - .5f, out = round + .5f;
        float xi = cx + nx * in, xo = cx + nx * out;
        float top = y0 + round - ny * in, bottom = y1 - round + ny * in;
        float ys[ROWS] = { y0 + round - ny * out, top, top + 1, bottom - 1, bottom, y1 - round + ny * out };
        if (above > 0) ys[0] = ys[1] = ys[2] = y0;
        if (below > 0) ys[3] = ys[4] = ys[5] = y1;
        if (ys[2] > ys[3]) ys[2] = ys[3] = (top + bottom) / 2;
        u32 colors[ROWS];
        for (u32 r = 1; r < ROWS - 1; r++) {
            float down = above + ys[r] - y0, white = block ? .05f - .11f * down / high : 0;
            if (shines) {
                float d = (xi + slope * down - shine) / reach;
                if (d > -1 && d < 1) { d = 1 - d * d; white += .2f * d * d; }
            }
            if (r == 1 && above <= 0) white += .15f;       /* светлая кромка сверху */
            if (r == ROWS - 2 && below <= 0) white += .07f;
            colors[r] = paint(ramp, (xi - x0 + slope * down) / (520 * k) - phase + 1, white, alpha, swap);
        }
        colors[0] = colors[1] & 0xFFFFFF;
        colors[ROWS - 1] = colors[ROWS - 2] & 0xFFFFFF;
        for (u32 r = 0; r < ROWS; r++) {
            v->x = r == 0 || r == ROWS - 1 ? xo : xi;
            v->y = ys[r];
            v->u = uv->x; v->v = uv->y;
            v->color = colors[r];
            v++;
        }
    }
    for (u32 c = 0; c + 1 < COLUMNS; c++) for (u32 r = 0; r + 1 < ROWS; r++) {
        u32 a = first + c * ROWS + r, b = a + ROWS;
        n[0] = a; n[1] = b; n[2] = b + 1; n[3] = a; n[4] = b + 1; n[5] = a + 1;
        n += 6;
    }
    for (u32 side = 0; side < 2; side++) {         /* левый и правый край между скруглениями */
        u32 a = first + (side ? (COLUMNS - 1) * ROWS : 0);
        n[0] = a; n[1] = a + 1; n[2] = a + ROWS - 2; n[3] = a; n[4] = a + ROWS - 2; n[5] = a + ROWS - 1;
        n += 6;
    }
}

/* ------------------------------------------------------------- рисование в чате */

static void took(list* l, u32 vertices, u32 indices) {
    l->vertices += vertices;
    l->indices += indices;
    l->first += vertices;
}

/* Сколько мс сообщение на экране. Отсчёт общий на текст, поэтому появление не собьётся, даже если чат
   пересобирает строки. А строку с тем же текстом, которая уже была на экране, узнаём по адресу. */
static u32 age_of(item* it, record* r, u32 now) {
    u32 i = 0, * shown = r->card ? &S.card[r->card - 1].shown : &r->shown; /* строки блока появляются вместе */
    while (i < SEEN && !(S.seen[i].who == it && S.seen[i].hash == r->hash)) i++;
    if (i == SEEN) {
        i = S.next_seen++ % SEEN;
        S.seen[i].who = it;
        S.seen[i].hash = r->hash;
        S.seen[i].born = now;
    }
    if (!r->tick || now - r->tick > LATE || (int)(S.seen[i].born - r->tick) < 0) return NEVER;
    if (!*shown) *shown = now - r->tick < FRESH ? now : now - NEVER;
    return now - *shown;
}

/* Строки блока меряем все сразу и раз за кадр, на первой, до которой дошёл чат: остальных он с тех пор ещё не
   рисовал. Время у них тоже общее, иначе часы могут перескочить посреди блока. */
/* У рекламы кнопка стоит справа от всех строк, поэтому место ей находим, когда они уже измерены. */
static void knob(card* c) {
    float most = 0, k = S.k;
    u32 push = PIECES, ticket = look_of(c->row[0]) == TICKET;
    for (u32 i = 0; i + 1 < c->lines; i++) {
        const record* r = c->row[i];
        for (u32 n = 0; r && n < r->count && n < PIECES; n++) {
            if (r->piece[n].kind & BUTTON) { if (!i) push = n; continue; }
            float end = c->at[i][n] + c->size[i][n] + (r->piece[n].kind & PILL ? 7 * k : 0);
            if (end > most) most = end;
        }
        c->wide[i] = 0;
    }
    c->knob[0] = c->knob[1] = 0;
    c->wide[0] = most + px(k, SIDE);
    if (push == PIECES) return;
    c->knob[0] = snap(most + (ticket ? 18 : 16) * k);
    c->knob[2] = c->knob[0] + (ticket ? 15 : 12) * k;
    c->knob[1] = c->knob[2] + c->size[0][push] + (ticket ? 15 : 12) * k;
    c->wide[0] = c->knob[1] + (ticket ? 0 : 10 * k);
}

static void measure(item* it, card* c, u32 number, u32 line) {
    if ((int)(c->measured - c->turn[line]) > 0) return;
    c->measured = S.turn;
    c->now = S.names->tick();
    for (u32 i = 0; i < c->lines; i++) {
        record* r = c->row[i];
        if (r && (r->card != number || r->line != i)) r = c->row[i] = 0;    /* место заняло другое сообщение */
        c->wide[i] = r ? layout(it, c->text[i], r->size, r, S.k, c->at[i], c->size[i]) : 0;
    }
    if (c->row[0] && look_of(c->row[0])) knob(c);
}

/* Целый пиксель. При прокрутке чат часто стоит ровно на половине, поэтому граница округления сдвинута: иначе из-за
   погрешности соседние строки округлили бы одно и то же место в разные стороны. */
static float even(float y) { return (float)(int)(y + .53f); }

/* Место строки в блоке. Шаг чата берём у самих строк: чат рисует их подряд, и две соседние видно по номеру
   вызова. Ответ 0: между строками влезла чужая, и каждая теперь сама по себе. Все края считаем от верха блока
   в целых пикселях, у соседних строк они получаются одинаковыми, и щели между ними нет. */
static int join(card* c, u32 i) {
    float own = S.y1 - S.y0;
    c->y[i] = S.y0; c->turn[i] = S.turn;
    for (u32 n = i ? i - 1 : 1; n <= i + 1 && n < c->lines; n += 2) {
        if (S.turn - c->turn[n] != 1) continue;
        c->gap[n < i ? n : i] = c->step = n < i ? S.y0 - c->y[n] : c->y[n] - S.y0;
    }
    for (u32 n = 0; n + 1 < c->lines; n++) if (c->gap[n] && (c->gap[n] < own * .8f || c->gap[n] > own * 1.8f)) return 0;
    float step = c->step ? c->step : own * STEP / TALL, gap = (step - own) / 2;
    float base = even(S.y0 - step * i), air = even(own * (c->row[i] && look_of(c->row[i]) ? 2 : AIR) / TALL);
    S.top = base + air;
    S.bottom = base + even(step * (c->lines - 1) + own) - air;
    if (i) S.low = base + even(step * i - gap);
    if (i + 1 < c->lines) S.high = base + even(step * (i + 1) - gap);
    return 1;
}

static u32 fade(u32 rgb, float alpha) { return (rgb & 0xFFFFFF) | (u32)(alpha * S.alpha * 255) << 24; }

/* -------------------------------------------------------------- границы строки */

static vertex between(const vertex* a, const vertex* b, float t) {
    vertex m = { a->x + (b->x - a->x) * t, a->y + (b->y - a->y) * t, a->u + (b->u - a->u) * t, a->v + (b->v - a->v) * t, 0 };
    if (a->color == b->color) { m.color = a->color; return m; }
    for (u32 shift = 0; shift < 32; shift += 8) {
        float from = (float)(a->color >> shift & 255), to = (float)(b->color >> shift & 255);
        m.color |= (u32)(from + (to - from) * t + .5f) << shift;
    }
    return m;
}

/* Часть треугольника между S.low и S.high. В v место на 8 вершин. */
static __attribute__((noinline)) u32 slice(vertex* v) {
    u32 count = 3;
    for (u32 side = 0; side < 2; side++) {
        vertex out[8];
        u32 n = 0;
        for (u32 i = 0; i < count; i++) {
            const vertex* a = &v[i], * b = &v[i + 1 < count ? i + 1 : 0];
            float from = side ? S.high - a->y : a->y - S.low, to = side ? S.high - b->y : b->y - S.low;
            if (from >= 0) out[n++] = *a;
            if ((from >= 0) != (to >= 0)) out[n++] = between(a, b, from / (from - to));
        }
        for (u32 i = 0; i < n; i++) v[i] = out[i];
        count = n;
    }
    return count < 3 ? 0 : count;
}

/* Последнее, что нарисовано, обрезать по границам строки: остальное дорисует соседняя строка блока.
   Треугольники снаружи схлопываем, а от тех, что на границе, оставляем нужную часть. */
static __attribute__((noinline)) void trim(list* l, u32 vertices, u32 indices) {
    if (!S.block) return;
    u32 first = l->first - vertices, more = 0, many = 0;
    for (u32 pass = 0; pass < 2; pass++) {         /* сначала считаем, сколько места нужно, потом пишем */
        if (pass) {
            if (!many) return;
            S.names->reserve(l, many, more);       /* список мог переехать, но старое стоит прямо перед новым */
        }
        const vertex* old = l->vertices - vertices;
        u16* n = l->indices - indices;
        u32 v = 0, i = 0;
        for (u32 t = 0; t < indices; t += 3, n += 3) {
            u32 a = n[0] - first, b = n[1] - first, c = n[2] - first;
            if (a >= vertices || b >= vertices || c >= vertices) continue;
            float top = old[a].y, bottom = top;
            if (old[b].y < top) top = old[b].y; else bottom = old[b].y;
            if (old[c].y < top) top = old[c].y;
            if (old[c].y > bottom) bottom = old[c].y;
            if (top >= S.low && bottom <= S.high) continue;
            u32 some = 0;
            vertex part[8];
            if (bottom > S.low && top < S.high) {
                part[0] = old[a]; part[1] = old[b]; part[2] = old[c];
                some = slice(part);
            }
            if (some && pass) {
                for (u32 p = 0; p < some; p++) l->vertices[v + p] = part[p];
                for (u32 p = 0; p + 2 < some; p++) {
                    u16* to = &l->indices[i + p * 3];
                    to[0] = l->first + v; to[1] = l->first + v + p + 1; to[2] = l->first + v + p + 2;
                }
            }
            if (some) { v += some; i += (some - 2) * 3; }
            if (!some || pass) n[1] = n[2] = n[0];
        }
        more = v;
        many = i;
    }
    took(l, more, many);
}

/* Буквы. У каждой четыре угла подряд: два верхних и два нижних, поэтому режем их на месте вместе с картинкой. */
static __attribute__((noinline)) void write(list* l, void* font, float size, const vec2* at, u32 color, const char* from, const char* to, void* clip, u32 extra1, u32 extra2) {
    u32 before = l->first;
    S.names->text(l, font, size, at, color, from, to, 0, S.block ? 0 : clip, extra1, extra2); /* в блоке границы свои */
    if (!S.block) return;
    u32 count = l->first >= before ? l->first - before : l->first;
    vertex* v = l->vertices - count;
    for (u32 i = 0; i + 3 < count; i += 4) {
        const vertex* q = v + i;
        if (q[0].y == q[1].y && q[2].y == q[3].y && q[0].x == q[3].x && q[1].x == q[2].x && q[3].y > q[0].y) continue;
        trim(l, count, count / 4 * 6);             /* в этом чате буквы устроены иначе */
        return;
    }
    for (vertex* q = v; q + 3 < v + count; q += 4) {
        float high = q[3].y - q[0].y, a = clamp((S.low - q[0].y) / high, 0, 1), b = clamp((S.high - q[0].y) / high, 0, 1);
        if (a <= 0 && b >= 1) continue;
        vertex left = q[0], right = q[1];
        q[0] = between(&left, &q[3], a); q[1] = between(&right, &q[2], a);
        q[3] = between(&left, &q[3], b); q[2] = between(&right, &q[2], b);
    }
}

/* ------------------------------------------------------------------------ знак */

/* Знак проекта рисуется линиями: круглые концы, мягкие края. Линия это цепочка срезов: место на линии
   и направления к двум её краям. */
typedef struct { float x, y, lx, ly, rx, ry; } rib;

static const float quarter[9] = { 1, .98079f, .92388f, .83147f, .70711f, .55557f, .38268f, .19509f, 0 }; /* косинус через 11.25 градуса */

static float root(float v) { __asm__("sqrtss %0, %0" : "+x"(v)); return v; }

/* Срезы в треугольники. У среза четыре точки: край с прозрачностью 0, тело, тело, край. */
static __attribute__((noinline)) void ribbon(list* l, const rib* r, u32 count, float half, u32 rgb) {
    float top = 1e9f, bottom = -1e9f;
    for (u32 c = 0; c < count; c++) {
        float a = r[c].y + r[c].ly * (half + .5f), b = r[c].y + r[c].ry * (half + .5f);
        if (a < top) top = a;
        if (b < top) top = b;
        if (a > bottom) bottom = a;
        if (b > bottom) bottom = b;
    }
    if (count < 2 || bottom <= S.low || top >= S.high) return;
    u32 vertices = count * 4, indices = (count - 1) * 18;
    S.names->reserve(l, indices, vertices);
    vertex* v = l->vertices; u16* i = l->indices;
    for (u32 c = 0; c < count; c++) for (u32 n = 0; n < 4; n++) {
        float out = n == 0 || n == 3 ? half + .5f : half - .5f;
        v->x = r[c].x + (n < 2 ? r[c].lx : r[c].rx) * out; v->y = r[c].y + (n < 2 ? r[c].ly : r[c].ry) * out;
        v->u = l->uv->x; v->v = l->uv->y;
        v->color = fade(rgb, n == 1 || n == 2 ? 1 : 0);
        v++;
    }
    for (u32 c = 0; c + 1 < count; c++) for (u32 n = 0; n < 3; n++) {
        u32 a = l->first + c * 4 + n, b = a + 4;
        i[0] = a; i[1] = b; i[2] = b + 1; i[3] = a; i[4] = b + 1; i[5] = a + 1;
        i += 6;
    }
    took(l, vertices, indices);
    trim(l, vertices, indices);
}

/* Линия толщиной wide через точки p, но не длиннее length. Ответ: сколько длины осталось. */
static __attribute__((noinline)) float stroke(list* l, const vec2* p, u32 count, float wide, float length, u32 rgb) {
    rib r[RIBS];
    vec2 at = p[0], d = { 1, 0 };
    u32 n = CAP;
    float bx = 0, by = 0;                          /* направление прошлого отрезка */
    for (u32 i = 1; i < count && length > 0 && n < RIBS - CAP - 1; i++) {
        float x = p[i].x - at.x, y = p[i].y - at.y, far = root(x * x + y * y);
        if (far < .01f) continue;
        d.x = x / far; d.y = y / far;
        /* срез в начале отрезка: на повороте посередине между двумя направлениями */
        float mx = n > CAP ? (d.x + bx) / 2 : d.x, my = n > CAP ? (d.y + by) / 2 : d.y, m = mx * mx + my * my;
        if (m < .1f) m = .1f;
        rib* s = &r[n++];
        s->x = at.x; s->y = at.y;
        s->lx = my / m; s->ly = -mx / m; s->rx = -s->lx; s->ry = -s->ly;
        if (far > length) { at.x += d.x * length; at.y += d.y * length; } else at = p[i];
        length -= far;
        bx = d.x; by = d.y;
    }
    if (n == CAP) return length;
    rib end = { at.x, at.y, d.y, -d.x, -d.y, d.x };
    r[n++] = end;
    vec2 start = { -r[CAP].ly, r[CAP].lx };        /* первый срез стоит поперёк начала линии */
    for (u32 i = 0; i < CAP; i++) {                /* круглые концы: направления краёв сходятся к кончику */
        float c = quarter[i * 2], q = quarter[8 - i * 2];
        rib* s = &r[i], * e = &r[n + CAP - 1 - i];
        s->x = r[CAP].x; s->y = r[CAP].y;
        s->lx = -start.x * c + start.y * q; s->ly = -start.y * c - start.x * q;
        s->rx = -start.x * c - start.y * q; s->ry = -start.y * c + start.x * q;
        e->x = at.x; e->y = at.y;
        e->lx = d.x * c + d.y * q; e->ly = d.y * c - d.x * q;
        e->rx = d.x * c - d.y * q; e->ry = d.y * c + d.x * q;
    }
    ribbon(l, r, n + CAP, wide / 2, rgb);
    return length;
}

/* Глаз: стоячая капсула, а закрытый это лежачая чёрточка. */
static void eye(list* l, float x, float y, float wide, float tall, float open, u32 rgb) {
    float a = wide * (.75f - .25f * open), b = wide * .25f + (tall * .5f - wide * .25f) * open;
    float less = a < b ? a : b, more = (a < b ? b : a) - less;
    if (more < .05f) more = .05f;
    vec2 p[2] = { { x, y }, { x, y } };
    if (b > a) { p[0].y -= more; p[1].y += more; } else { p[0].x -= more; p[1].x += more; }
    stroke(l, p, 2, less * 2, 1e9f, rgb);
}

/* Буква G с глазами в квадрате side на side. Все прямые линии стоят точно в пикселях, поэтому знак чёткий
   и в 13 пикселей. bold: линия толще, под жирные буквы чата. grow: какая часть линии уже нарисована,
   open: насколько открыты глаза. */
static __attribute__((noinline)) void sign(list* l, float x, float y, float side, int bold, u32 kind, float grow, float open) {
    float wide = snap(side * (bold ? .15f : .107f));
    if (wide < 1) wide = 1;
    float in = side - wide, c = wide / 2, round = in * .3733f, far = in - round;
    x += c; y += c;                                /* дальше считаем по центру линии */
    vec2 p[POINTS];
    u32 n = 0, step = side < 21 ? 2 : 1;
    p[n].x = x + in * .7867f; p[n++].y = y;
    for (u32 i = 0; i <= 8; i += step) { p[n].x = x + round - round * quarter[8 - i]; p[n++].y = y + round - round * quarter[i]; }
    for (u32 i = 0; i <= 8; i += step) { p[n].x = x + round - round * quarter[i]; p[n++].y = y + far + round * quarter[8 - i]; }
    for (u32 i = 0; i <= 8; i += step) { p[n].x = x + far + round * quarter[8 - i]; p[n++].y = y + far + round * quarter[i]; }
    float arm = y + snap(in * (bold ? .636f : .576f));
    if (arm < y + far - .5f) { p[n].x = x + in; p[n++].y = arm; }
    vec2 bar[2] = { { x + in, arm }, { x + in * .6133f, arm } };
    float length = in * 3.13f * grow;              /* вся линия вместе с чертой */
    length = stroke(l, p, n, wide, grow < 1 ? length : 1e9f, 0xF2F5F8);
    if (length > 0) stroke(l, bar, 2, wide, length, 0xF2F5F8);
    if (grow < 1) return;
    float tall = snap(in * (bold ? .273f : .242f));
    if (tall < wide) tall = wide;
    float middle = y - c + snap(in * .273f) + tall / 2;
    eye(l, x + snap(in * (bold ? .364f : .333f)), middle, wide, tall, open, S.eye[kind & 3]);
    eye(l, x + snap(in * (bold ? .727f : .636f)), middle, wide, tall, open, S.eye[kind & 3]);
}

/* Насколько открыты глаза. beat: сколько мс знак на экране, wake: когда бот просыпается. В блоке при входе
   он и дальше изредка моргает, а в обычном сообщении моргнёт один раз. */
static float awake(u32 beat, u32 wake, int always) {
    if (!S.motion) return 1;
    if (beat < wake) return 0;
    beat -= wake;
    float open = beat < WAKE ? (float)beat / WAKE : 1;
    if (!always && beat > EACH) return 1;
    u32 at = beat % EACH, twice = beat / EACH % 3 == 1;
    for (u32 i = 0; i <= twice; i++) {
        u32 from = (always ? 2200 : 900) + i * AGAIN;
        if (at < from || at >= from + BLINK) continue;
        float t = (float)(at - from) / (BLINK / 2);
        open = t < 1 ? 1 - t : t - 1;
    }
    return open * (2 - open);
}

/* --------------------------------------------------------------------- реклама */

static u32 mix(u32 a, u32 b, float t) {
    u32 color = 0;
    for (u32 shift = 0; shift < 24; shift += 8) {
        float from = (float)(a >> shift & 255), to = (float)(b >> shift & 255);
        color |= (u32)(from + (to - from) * t + .5f) << shift;
    }
    return color;
}

/* Край фигуры: скруглённый, выгрызенный (половинка дырки билета), наклонный или просто ровный, встык с соседней. */
enum { ROUND, BITE, SLANT, PLAIN };
enum { ACROSS = 14, MOST = ACROSS + 2 * CORNER, LEAN = 4 };
typedef struct { float x, down, nx, ny, lean, alpha; } column;    /* down: на сколько край ниже верха фигуры, nx, ny: куда смотрит */
/* ramp: три цвета слева направо на отрезке from, wide. shine: где сейчас блик, alpha: непрозрачность */
typedef struct { const u32* ramp; float from, wide, lift, shine, alpha; } dye;

static u32 side(column* c, float x, float round, u32 kind, float way) {
    if (kind == PLAIN) { c->x = x; c->down = c->nx = c->lean = 0; c->ny = c->alpha = 1; return 1; }
    if (kind == SLANT) {
        for (u32 i = 0; i < 2; i++) {              /* второй столбик в пикселе от первого, прозрачный */
            c[i].x = x + way * ((float)i - .5f); c[i].down = c[i].nx = 0; c[i].ny = 1; c[i].lean = LEAN; c[i].alpha = i ? 0 : 1;
        }
        return 2;
    }
    for (u32 i = 0; i < CORNER; i++) {
        float a = turn[i][0], b = turn[i][1];
        c[i].lean = 0; c[i].alpha = 1; c[i].ny = b; c[i].nx = way * a;
        if (kind == ROUND) { c[i].x = x - way * round * (1 - a); c[i].down = round * (1 - b); }
        else { c[i].x = x - way * round * a; c[i].down = round * b; }
    }
    return CORNER;
}

static __attribute__((noinline)) void panel(list* l, float x0, float y0, float x1, float y1, u32 left, u32 right, float round, const dye* d) {
    column all[MOST], end[CORNER];
    u32 count = 0, n;
    if (round > (y1 - y0) / 2) round = (y1 - y0) / 2;
    if (S.block && (y1 <= S.low || y0 >= S.high)) return;
    n = side(end, x0, round, left, -1);
    for (u32 i = 0; i < n; i++) all[count++] = left == ROUND ? end[i] : end[n - 1 - i];
    float from = left == ROUND || left == BITE ? x0 + round : x0 + 1, to = right == ROUND || right == BITE ? x1 - round : x1 - 1;
    if (left == SLANT) from += LEAN * S.k;
    if (right == SLANT) to -= LEAN * S.k;
    for (u32 i = 1; i <= ACROSS && to > from; i++) {
        column* c = &all[count++];
        c->x = from + (to - from) * (float)i / (ACROSS + 1); c->down = c->nx = c->lean = 0; c->ny = c->alpha = 1;
    }
    n = side(end, x1, round, right, 1);
    for (u32 i = 0; i < n; i++) all[count++] = right == ROUND ? end[n - 1 - i] : end[i];
    u32 vertices = count * ROWS, indices = (count - 1) * (ROWS - 1) * 6 + 12;
    S.names->reserve(l, indices, vertices);
    vertex* v = l->vertices; u16* to16 = l->indices;
    for (u32 i = 0; i < count; i++) {
        const column* c = &all[i];
        float in = c->down + c->ny * .5f, out = c->down - c->ny * .5f, xi = c->x - c->nx * .5f, xo = c->x + c->nx * .5f;
        float ys[ROWS] = { y0 + out, y0 + in, y0 + in + 1, y1 - in - 1, y1 - in, y1 - out };
        if (ys[2] > ys[3]) ys[2] = ys[3] = (y0 + y1) / 2;
        float place = clamp((c->x - d->from) / d->wide, 0, 1) * 2;
        u32 color = place < 1 ? mix(d->ramp[0], d->ramp[1], place) : mix(d->ramp[1], d->ramp[2], place - 1);
        for (u32 r = 0; r < ROWS; r++) {
            float white = r == 1 ? d->lift : 0, far = (xi + .7f * (ys[r] - y0) - d->shine) / (90 * S.k);
            if (far > -1 && far < 1) { far = 1 - far * far; white += .3f * far * far; }
            v->x = (r == 0 || r == ROWS - 1 ? xo : xi) + c->lean * S.k * (r < ROWS / 2 ? 1 : -1);
            v->y = ys[r];
            v->u = l->uv->x; v->v = l->uv->y;
            v->color = fade(white > 0 ? mix(color, 0xFFFFFF, white) : color, r == 0 || r == ROWS - 1 ? 0 : c->alpha * d->alpha);
            v++;
        }
    }
    u32 f = l->first;
    for (u32 c = 0; c + 1 < count; c++) for (u32 r = 0; r + 1 < ROWS; r++) {
        u32 a = f + c * ROWS + r, b = a + ROWS;
        to16[0] = a; to16[1] = b; to16[2] = b + 1; to16[3] = a; to16[4] = b + 1; to16[5] = a + 1;
        to16 += 6;
    }
    for (u32 i = 0; i < 2; i++) {                  /* боковой край между скруглениями */
        u32 a = f + (i ? (count - 1) * ROWS : 0), is = (i ? right : left) == ROUND;
        to16[0] = a; to16[1] = a + is; to16[2] = is ? a + ROWS - 2 : a; to16[3] = a; to16[4] = is ? a + ROWS - 2 : a; to16[5] = is ? a + ROWS - 1 : a;
        to16 += 6;
    }
    took(l, vertices, indices);
    trim(l, vertices, indices);
}

static void solid(list* l, float x0, float y0, float x1, float y1, u32 left, u32 right, float round, u32 rgb, float alpha) {
    u32 ramp[3] = { rgb, rgb, rgb };
    dye d = { ramp, x0, x1 - x0, 0, -1e9f, alpha };
    panel(l, x0, y0, x1, y1, left, right, round, &d);
}

/* Подарок линиями в квадрате size на size. Прямые стоят в целых пикселях. */
static __attribute__((noinline)) void gift(list* l, float x, float y, float size, u32 rgb) {
    float wide = snap(size * .085f), c;
    if (wide < 1) wide = 1;
    c = wide / 2;
    float x0 = x + c, x1 = x + size - c, lid = y + snap(size * .3f) + c, box = y + snap(size * .52f) + c, end = y + size - c, in = snap(size * .09f);
    float middle = x + snap((size - wide) / 2) + c;
    vec2 top[5] = { { x0, lid }, { x1, lid }, { x1, box }, { x0, box }, { x0, lid - c } };
    vec2 low[4] = { { x0 + in, box }, { x0 + in, end }, { x1 - in, end }, { x1 - in, box } };
    vec2 tape[2] = { { middle, lid }, { middle, end } };
    stroke(l, top, 5, wide, 1e9f, rgb);
    stroke(l, low, 4, wide, 1e9f, rgb);
    stroke(l, tape, 2, wide, 1e9f, rgb);
    static const float bow[8][2] = { { 0, 0 }, { -.06f, -.11f }, { -.13f, -.21f }, { -.21f, -.26f }, { -.29f, -.24f }, { -.33f, -.16f }, { -.3f, -.06f }, { -.22f, 0 } };
    for (u32 way = 0; way < 2; way++) {
        vec2 p[8];
        for (u32 i = 0; i < 8; i++) { p[i].x = middle + (way ? -bow[i][0] : bow[i][0]) * size; p[i].y = lid + bow[i][1] * size; }
        stroke(l, p, 8, wide, 1e9f, rgb);
    }
}

/* Фон рекламы. whole: блок целый, S.top..S.bottom вся плашка, иначе строка сама по себе. */
static __attribute__((noinline)) void advert(list* l, const record* r, float x, float wide, int whole, u32 age) {
    u32 look = look_of(r);
    float k = S.k, y0 = whole ? S.top : S.y0, y1 = whole ? S.bottom : S.y1, end = x + wide;
    float shine = S.motion && age > SHINE_FROM && age < SHINE_FROM + SHINE ? x - 90 * k + (wide + 220 * k) * (float)(age - SHINE_FROM) / SHINE : -1e9f;
    dye d = { r->skin, x, wide, 0, shine, .97f };
    if (whole && look == TICKET) {
        const card* c = S.block;
        float tear = c->knob[0] > 0 ? x + c->knob[0] : 0, hole = snap(5 * k);
        d.lift = .4f;
        if (!tear) panel(l, x, y0, end, y1, ROUND, ROUND, 6 * k, &d);
        else {
            panel(l, x, y0, tear, y1, ROUND, BITE, hole, &d);
            u32 warm[3] = { mix(r->skin[0], 0xFFFFFF, .35f), mix(r->skin[1], 0xFFFFFF, .35f), mix(r->skin[2], 0xFFFFFF, .35f) };
            if (r->hot) d.ramp = warm;
            panel(l, tear, y0, end, y1, BITE, ROUND, hole, &d);
            float dash = snap(4 * k), w = snap(2 * k), room = y1 - y0 - 2 * hole - 4 * k;
            u32 count = (u32)((room + dash) / (2 * dash));
            float y = snap(y0 + (y1 - y0 - (float)(2 * count - 1) * dash) / 2);
            for (u32 i = 0; i < count; i++, y += 2 * dash) solid(l, tear - w / 2, y, tear + w / 2, y + dash, PLAIN, PLAIN, 0, r->skin[3], .7f);
        }
    } else if (whole) {
        u32 edge[3] = { mix(r->skin[0], r->skin[3], .45f), mix(r->skin[1], r->skin[3], .45f), mix(r->skin[2], r->skin[3], .45f) };
        float thin = k < 1.5f ? 1 : snap(k);
        dye rim = d;
        rim.ramp = edge;
        panel(l, x, y0, end, y1, ROUND, ROUND, 6 * k, &rim);
        d.alpha = 1;
        panel(l, x + thin, y0 + thin, end - thin, y1 - thin, ROUND, ROUND, 6 * k - thin, &d);
    } else {
        panel(l, x, y0, end, y1, ROUND, ROUND, 5 * k, &d);
        if (look == STRIP) for (u32 i = 0; i < r->count && i < PIECES; i++) {
            const piece* p = &r->piece[i];
            float from = x + S.at[i], to = from + S.wide[i];
            if (p->kind & PILL) solid(l, x, y0, to + 9 * k, y1, ROUND, SLANT, 5 * k, p->kind >> 8, 1);
            if (p->kind & BUTTON) solid(l, from - 12 * k, y0, end, y1, SLANT, ROUND, 5 * k, r->hot ? mix(p->kind >> 8, r->skin[0], .25f) : p->kind >> 8, 1);
        }
    }
    if (whole) {
        float side = large(k, S.block->lines);
        gift(l, snap(x + px(k, SIDE)), y0 + snap((y1 - y0 - side) / 2), side, S.block->row[0] ? S.block->row[0]->piece[0].color : 0xFFFFFF);
    }
}

EXPORT int rect(list* l, vec2** args, item* it) {
    const char* text = text_of(it);
    u32 size = it->text.size;
    S.now = 0;
    S.block = 0;
    S.turn++;
    if (!ours(text, size)) return S.old_rect(l, args, it);
    record* r = record_of(text, size);
    card* c = r->card ? &S.card[r->card - 1] : 0;
    float x = args[0]->x, y0 = args[0]->y, y1 = args[1]->y, wide = 0, above = 0, below = 0;
    S.k = clamp((y1 - y0) / 18, .5f, 3);
    S.y0 = y0; S.y1 = y1; S.low = -1e9f; S.high = 1e9f;
    u32 now;
    if (c) {
        if (!c->row[r->line]) keep(r, text);
        measure(it, c, r->card, r->line);
        now = c->now;
    } else now = S.names->tick();
    u32 age = age_of(it, r, now), whole = c && join(c, r->line);
    S.alpha = S.motion && age < SLIDE ? (float)age / SLIDE : 1;
    if (S.motion && age < SLIDE) x -= 10 * S.k * (1 - S.alpha) * (1 - S.alpha);
    S.x = x; S.now = r; S.age = age;
    if (c) for (u32 i = 0; i + whole < c->lines; i++) if (c->wide[i] > wide) wide = c->wide[i];
    if (whole) {
        S.block = c;
        y0 = r->line ? S.low : S.top;
        y1 = r->line + 1 < c->lines ? S.high : S.bottom;
        above = y0 - S.top; below = S.bottom - y1;
    } else {
        float own = layout(it, text, size, r, S.k, S.at, S.wide);
        if (own > wide) wide = own;
    }
    args[1]->x = args[0]->x + wide;
    if (look_of(r)) {
        r->box[0] = x; r->box[1] = y0; r->box[2] = x + wide; r->box[3] = y1;
        r->drawn = S.names->tick();
        advert(l, r, x, wide, (int)whole, age);
        return 1;
    }
    S.names->reserve(l, INDICES, VERTICES);
    plate(l->vertices, l->indices, l->first, l->uv, x, y0, x + wide, y1, S.k, r->kind, now, age, 0, above, below);
    took(l, VERTICES, INDICES);
    if (whole) {
        u32 beat = c->shown ? now - c->shown : now;
        float side = large(S.k, c->lines), grow = S.motion && beat < DRAW_FROM + DRAW ? clamp((float)((int)beat - DRAW_FROM) / DRAW, 0, 1) : 1;
        sign(l, snap(x + px(S.k, SIDE)), S.top + snap((S.bottom - S.top - side) / 2), side, side < 21, r->kind,
             grow * (2 - grow), awake(beat, DRAW_FROM + DRAW, 1));
    } else if (c ? !r->line : r->count && r->piece[0].kind & BOT) {
        float side = small(S.k), left = c ? px(S.k, SIDE) + (large(S.k, c->lines) - side) / 2 : 7 * S.k;
        sign(l, snap(x + left), y0 + snap((y1 - y0 - side) / 2), side, 1, r->kind, 1, awake(age, SLIDE, 0));
    }
    return 1;
}

/* тонкая черта между частями */
static void line(list* l, float x) {
    float middle = (S.y0 + S.y1) / 2, h = 5 * S.k, w = S.k < 1.5f ? 1 : S.k;
    S.names->reserve(l, 6, 4);
    vertex* v = l->vertices; u16* n = l->indices; u32 f = l->first, color = fade(0xFFFFFF, .24f);
    x = (float)(int)x;
    for (u32 i = 0; i < 4; i++) {
        v[i].x = i == 1 || i == 2 ? x + w : x;
        v[i].y = i < 2 ? middle - h : middle + h;
        v[i].u = l->uv->x; v[i].v = l->uv->y; v[i].color = color;
    }
    n[0] = f; n[1] = f + 1; n[2] = f + 2; n[3] = f; n[4] = f + 2; n[5] = f + 3;
    took(l, 4, 6);
    trim(l, 4, 6);
}

/* Точка состояния: полная светится, пустая кольцом. number: которая в строке, загораются они по очереди.
   Ответ: насколько она уже горит, вместе с ней проявляется и текст после неё. */
static float lamp(list* l, float x, u32 kind, u32 number) {
    float k = S.k, y = S.y0 + (S.y1 - S.y0) * .45f, on = 1, flash = 0;
    if (S.now_look) {                              /* у рекламы просто точка между призами */
        vec2 p[2] = { { x - .03f, y }, { x + .03f, y } };
        stroke(l, p, 2, 3.6f * k, 1e9f, kind >> 8);
        return 1;
    }
    if (S.motion && S.age < LATE) {
        float past = (float)S.age - LIGHT_FROM - (float)(LIGHT_EACH * number);
        on = clamp(past / LIGHT, 0, 1);
        flash = past < LIGHT ? on : clamp(1 - (past - LIGHT) / 600, 0, 1); /* вспыхнула и успокоилась */
        on = .12f + .88f * on * (2 - on);
    }
    float edge = 3 * k, hole = 1.7f * k;
    float far[4] = { 0, edge - .5f, edge + .5f, edge + (4 + 3 * flash) * k }, bright[4] = { 1, 1, .26f + .3f * flash, 0 };
    if (kind & RING) {
        far[0] = hole - .5f; far[1] = hole + .5f; far[2] = edge - .5f; far[3] = edge + .5f;
        bright[0] = 0; bright[2] = 1;
    }
    S.names->reserve(l, 3 * SIDES * 6, 4 * SIDES);
    vertex* v = l->vertices; u16* n = l->indices; u32 f = l->first;
    for (u32 r = 0; r < 4; r++) for (u32 s = 0; s < SIDES; s++) {
        float a = turn[s & 3][0], b = turn[s & 3][1], dx = s & 4 ? -b : a, dy = s & 4 ? a : b;
        if (s & 8) { dx = -dx; dy = -dy; }
        v->x = x + dx * far[r]; v->y = y + dy * far[r];
        v->u = l->uv->x; v->v = l->uv->y;
        v->color = fade(kind >> 8, bright[r] * on);
        v++;
    }
    for (u32 r = 0; r < 3; r++) for (u32 s = 0; s < SIDES; s++) {
        u32 a = f + r * SIDES + s, b = f + r * SIDES + (s + 1) % SIDES;
        n[0] = a; n[1] = b; n[2] = b + SIDES; n[3] = a; n[4] = b + SIDES; n[5] = a + SIDES;
        n += 6;
    }
    took(l, 4 * SIDES, 3 * SIDES * 6);
    trim(l, 4 * SIDES, 3 * SIDES * 6);
    return on;
}

static nick* nick_of(const char* text, u32 size) {
    for (u32 i = 0; i < S.names->count; i++) {
        nick* it = &S.names->nick[i];
        u32 c = 0;
        while (c < size && c < sizeof it->name && it->name[c] && it->name[c] == text[c]) c++;
        if (it->on && c == size && c < sizeof it->name && !it->name[c]) return it;
    }
    return 0;
}

/* Строка текста в границах S.y0..S.y1, y: на какой высоте буквы. last: последнюю часть допишет сам чат. */
static __attribute__((noinline)) void words(list* l, label_args* a, fonts* f, const record* r, const char* text, u32 size, const float* place, const float* wide, float y, int last) {
    float on = 1;
    u32 lamps = 0;
    for (u32 i = 0; i < r->count && i < PIECES; i++) {
        const piece* p = &r->piece[i];
        const char* from = text + p->from; const char* to = text + p->to;
        vec2 at = { S.x + place[i], y };
        if (p->to > size || p->from >= p->to || p->kind & BOT) continue;
        if (S.now_look && S.block && p->kind & BUTTON) continue;            /* её рисует button */
        if (S.now_look && S.now_look != STRIP && p->kind & PILL)
            solid(l, snap(at.x - 7 * S.k), S.y0, snap(at.x + wide[i] + 7 * S.k), S.y1 + (S.k < 1.5f ? 1 : S.k), ROUND, ROUND, 4 * S.k, p->kind >> 8, on);
        float spot = p->kind & (DOT | RING) ? 11 * S.k : 0;
        if (p->kind & LINE) line(l, at.x - spot - p->before * S.k / 2 - (p->kind & NICK ? S.names->pad + 1 : 0));
        if (spot > 0) on = lamp(l, at.x - spot + 3 * S.k, p->kind, lamps++);
        u32 color = fade(p->color, on);
        nick* who = p->kind & NICK ? nick_of(from, p->to - p->from) : 0;
        if (who) {
            float pad = S.names->pad + 1, inset = 2 * S.k;
            S.colors(who, S.block ? S.block->now : S.names->tick());
            S.names->reserve(l, 1080, 222);
            S.fill(who, l->vertices, l->indices, l->first, l->uv, at.x - pad, S.y0 + inset, at.x + wide[i] + pad, S.y1 - inset, S.names->round, 0);
            for (u32 v = 0; v < 222; v++) l->vertices[v].color = (l->vertices[v].color & 0xFFFFFF) | (u32)((float)(l->vertices[v].color >> 24) * S.alpha) << 24;
            took(l, 222, 1080);
            trim(l, 222, 1080);
            at.x += S.names->x;
            at.y += S.names->y + 2;
            if (who->outline) write(l, f->outline, a->size, &at, fade(0, 1), from, to, a->clip, 0, 1);
            color = fade(who->text, 1);
        } else if (!(p->kind & FLAT)) {
            vec2 under = { at.x, at.y + 1 };
            write(l, a->font, a->size, &under, fade(0, .6f * on), from, to, a->clip, a->extra1, a->extra2);
        }
        if (!last || i + 1 < r->count) {
            write(l, a->font, a->size, &at, color, from, to, a->clip, a->extra1, a->extra2);
        } else {
            S.tail = at;
            a->at = &S.tail;
            a->wrap = 0;
            a->color = color;
            a->from = from;
            a->to = to;
        }
    }
}

/* Кнопка рекламы: стоит посередине плашки, а не в строке. */
static __attribute__((noinline)) void button(list* l, label_args* a, card* c, float x, float own, float drop) {
    const record* r = c->row[0];
    if (!r || c->knob[0] <= 0) return;
    for (u32 i = 0; i < r->count && i < PIECES; i++) {
        const piece* p = &r->piece[i];
        if (!(p->kind & BUTTON) || p->to > r->size) continue;
        float middle = (S.top + S.bottom) / 2, half = px(S.k, 15), room = (S.bottom - S.top) / 2 - 5 * S.k;
        if (half > room) half = room;
        half = snap(half);
        if (S.now_look == WINDOW) {
            u32 rgb = r->hot ? mix(p->kind >> 8, r->skin[0], .22f) : p->kind >> 8;
            solid(l, x + c->knob[0], snap(middle - half), x + c->knob[1], snap(middle + half), ROUND, ROUND, 7 * S.k, rgb, 1);
        }
        vec2 at = { x + c->knob[2], (float)(int)(snap(middle - own / 2) + drop + .001f) };
        write(l, a->font, a->size, &at, fade(p->color, 1), c->text[0] + p->from, c->text[0] + p->to, a->clip, a->extra1, a->extra2);
    }
}

EXPORT void label(list* l, label_args* a, fonts* f) {
    record* r = S.now;
    if (!r || !ours(a->from, (u32)(a->to - a->from))) { S.old_label(l, a, f); return; }
    S.now = 0;
    S.now_look = look_of(r);
    const char* text = a->from;
    u32 size = (u32)(a->to - text);
    a->to = a->from;                               /* чату дописывать нечего, разве что последнюю часть */
    if (!S.block) { words(l, a, f, r, text, size, S.at, S.wide, a->at->y - 2, 1); return; } /* сам чат ставит буквы на 2 пикселя ниже середины плашки */
    a->color &= 0xFFFFFF;
    card* c = S.block;
    float own = S.y1 - S.y0, drop = a->at->y - S.y0 - 2, step = even(own * ROW / TALL), glow = 8 * S.k;
    float y = S.top + even((S.bottom - S.top - step * (c->lines - 2) - own) / 2);
    for (u32 i = 0; i + 1 < c->lines; i++, y += step) {
        if (!c->row[i] || y + own + glow <= S.low || y - glow >= S.high) continue;
        S.y0 = y; S.y1 = y + own;
        words(l, a, f, c->row[i], c->text[i], c->row[i]->size, c->at[i], c->size[i], (float)(int)(y + drop + .001f), 0);
    }
    if (S.now_look) button(l, a, c, S.x, own, drop);
    S.block = 0;
}
