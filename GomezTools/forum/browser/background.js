// GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
// Фон расширения: хранит очередь, следит за временем, говорит с игрой. Отправляет вкладка форума (sender.js).
// Менять очередь может только этот файл и только по одному изменению за раз, поэтому вкладки ничего не затирают.
importScripts('core.js', 'queue.js', 'link.js');
const C = globalThis.GomezForum, Q = globalThis.GomezQueue, link = globalThis.GomezLink;
const FORUM = `${C.HOST}/*`;
const VERSION = chrome.runtime.getManifest().version;
const MISSES = 5; // столько раз подряд форум может не открыться
const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

// ------------------------------------------------------------------- хранилище

let state = null;
const ready = chrome.storage.local.get('state').then((saved) => {
    const empty = Q.empty(), old = saved.state || {};
    state = { ...empty, ...old, cfg: { ...empty.cfg, ...old.cfg }, game: empty.game };
    return chrome.storage.local.set({ state });
});

let line = ready;
// Изменить очередь. fn(state, now, events) меняет её и сразу возвращает ответ, events: о чём сказать.
function change(fn) {
    const job = line.then(async () => {
        const copy = structuredClone(state), events = [];
        const answer = fn(copy, Date.now(), events);
        Q.tidy(copy);
        if (JSON.stringify(copy) !== JSON.stringify(state)) {
            await chrome.storage.local.set({ state: copy });
            state = copy;
            await plan();
            tellState();
        }
        for (const event of events) tellEvent(event);
        return answer;
    });
    line = job.catch(() => {});
    return job;
}

// Скриншоты лежат отдельно: в очереди им тесно.
const shots = {
    base: null,
    open: () => (shots.base = shots.base || new Promise((resolve, reject) => {
        const ask = indexedDB.open('gomeztools', 1);
        ask.onupgradeneeded = () => ask.result.createObjectStore('shots');
        ask.onsuccess = () => resolve(ask.result);
        ask.onerror = () => { shots.base = null; reject(ask.error); };
    })),
    async run(mode, fn) {
        const store = (await shots.open()).transaction('shots', mode).objectStore('shots');
        return new Promise((resolve, reject) => {
            const ask = fn(store);
            ask.onsuccess = () => resolve(ask.result);
            ask.onerror = () => reject(ask.error);
        });
    },
    put: (id, blob) => shots.run('readwrite', (s) => s.put(blob, id)),
    get: (id) => shots.run('readonly', (s) => s.get(id)),
    landing: new Set(), // уже сохранены, а жалоба ещё не в очереди
    async sweep() { // лишние: жалоба уже ушла или её забрали
        const keep = new Set([...state.queue.map((x) => x.id), ...shots.landing]);
        for (const id of await shots.run('readonly', (s) => s.getAllKeys())) if (!keep.has(id)) await shots.run('readwrite', (s) => s.delete(id));
    },
};

// Скриншот игры это PNG на несколько мегабайт. JPEG в разы легче, а время на часах видно так же.
async function shrink(blob, side, quality) {
    const image = await createImageBitmap(blob);
    const k = Math.min(1, side / Math.max(image.width, image.height));
    const canvas = new OffscreenCanvas(Math.max(1, Math.round(image.width * k)), Math.max(1, Math.round(image.height * k)));
    canvas.getContext('2d').drawImage(image, 0, 0, canvas.width, canvas.height);
    image.close();
    return canvas.convertToBlob({ type: 'image/jpeg', quality });
}

async function shotText(id, small) {
    let blob = await shots.get(id);
    if (!blob) return null;
    if (small) blob = await shrink(blob, 1280, 0.8);
    const bytes = new Uint8Array(await blob.arrayBuffer());
    let text = '';
    for (let i = 0; i < bytes.length; i += 32768) text += String.fromCharCode(...bytes.subarray(i, i + 32768));
    return btoa(text);
}

// ----------------------------------------------------------------------- игра

const forGame = (item) => ({ id: item.id, state: item.state, error: item.error, title: item.title, text: item.text, name: item.name, server: item.server, shot: item.shot });
const report = () => ({
    t: 'state', running: state.running, paused: state.paused, left: Math.max(0, state.nextRun - Date.now()),
    kind: state.status.kind, text: state.status.text, user: state.me, items: state.queue.map(forGame),
    history: state.history.slice(0, 30).map((h) => ({ id: h.id, title: h.title, url: h.url, pending: h.pending, name: h.name, server: h.server, at: Math.round(h.at / 1000) })),
});
const tellState = () => link.send(report());

function tellEvent(event) {
    if (link.games.size > 0) return link.send({ t: 'event', ...event }); // скажет игра
    if (event.kind === 'done' || event.kind === 'stopped') {
        chrome.notifications.create('gomeztools', { type: 'basic', iconUrl: 'icon128.png', title: 'Жалобы из GomezTools', message: event.text });
    }
    return undefined;
}

const arriving = new Map(); // жалобы, к которым ещё едет скриншот

async function accept(item, game) {
    await change((s, now) => Q.add(s, item, now));
    game.send({ t: 'got', id: item.id });
    wake();
}

const NAME = (navigator.userAgentData && navigator.userAgentData.brands.map((b) => b.brand).find((b) => !/not|chromium/i.test(b))) || 'Chrome';
link.onClose = () => { if (link.games.size === 0) change((s) => { s.game = { on: false, nick: '' }; }); };

// Игра обновилась вместе с папкой расширения: перечитываем её сами. Один раз на версию, иначе при чужой папке
// перезапускались бы без конца.
async function renew(version) {
    if (!version || version === VERSION || state.queue.some((x) => x.state === 'sending')) return;
    const { renewed } = await chrome.storage.local.get('renewed');
    if (renewed === version) return;
    await chrome.storage.local.set({ renewed: version });
    chrome.runtime.reload();
}

const ACTS = {
    run: (s, id, now) => Q.start(s, now),
    stop: (s) => Q.pause(s),
    remove: (s, id) => !!Q.take(s, id),
    retry: Q.retry,
    arrived: Q.arrived,
    up: (s, id) => Q.up(s, id),
};

// Настройки приходят из игры.
function settle(s, message) {
    if (Number(message.delay) >= 15) s.cfg.delay = Number(message.delay);
    s.cfg.open = message.open !== false;
    if (message.sections) s.known = Array.isArray(message.sections) ? message.sections : [];
}

link.onMessage = async (message, game) => {
    await ready;
    if (message.t === 'hello') {
        await change((s) => {
            s.game = { on: true, nick: String(message.nick || '') };
            s.off = false;
            settle(s, message);
        });
        game.send({ t: 'hello', ext: VERSION, browser: NAME });
        game.send(report());
        for (const section of state.fresh) game.send({ t: 'section', ok: true, added: true, ...section });
        await change((s) => { s.fresh = []; });
        renew(message.ext);
    } else if (message.t === 'add' && message.item && message.item.id) {
        const { item } = message;
        if (!item.shot || state.seen.includes(item.id)) return accept(item, game);
        arriving.set(item.id, item);
    } else if (message.t === 'take') {
        const item = await change((s) => Q.take(s, message.id));
        game.send({ t: 'taken', id: message.id, item: item && { id: item.id, title: item.title, text: item.text, prefix: item.prefix, url: item.url, name: item.name, server: item.server, draft: item.draft, place: item.place } });
    } else if (message.t === 'do' && ACTS[message.act]) {
        await change((s, now) => ACTS[message.act](s, message.id, now));
        wake();
    } else if (message.t === 'cfg') {
        await change((s) => settle(s, message));
    } else if (message.t === 'bye') { // в игре выключили рубильник: здесь тоже всё стоит, и на форуме нас не видно
        await change((s) => { Q.pause(s); s.off = true; });
    } else if (message.t === 'section') {
        sectionInfo(message.url).then((answer) => game.send({ t: 'section', asked: message.url, ...answer })); // это надолго, остальное не ждёт
    }
    return undefined;
};

link.onFile = async (about, bytes, game) => {
    const item = arriving.get(about.id);
    if (about.t !== 'shot' || !item) return;
    arriving.delete(about.id);
    shots.landing.add(item.id);
    try {
        await shots.put(item.id, await shrink(new Blob([bytes]), 1920, 0.9));
        await accept(item, game);
    } catch {
        item.shot = false; // файл не картинка: пусть решает человек
        await change((s, now) => { if (Q.add(s, item, now)) Object.assign(s.queue.find((x) => x.id === item.id), { state: 'failed', error: 'Скриншот не открылся, приложи его заново' }); });
        game.send({ t: 'got', id: item.id });
    } finally {
        shots.landing.delete(item.id);
    }
};

// --------------------------------------------------------------------- вкладки

const ask = (tabId, message, ms) => Promise.race([
    chrome.tabs.sendMessage(tabId, message),
    new Promise((_, reject) => setTimeout(() => reject(new Error('вкладка молчит')), ms)),
]);

// Вкладка, которую открыли мы сами. Как только её посмотрели, она уже не наша.
const helper = {
    get: async () => (await chrome.storage.session.get('helper')).helper ?? null,
    set: (id) => chrome.storage.session.set({ helper: id }),
    alive: async () => { const id = await helper.get(); return id !== null && chrome.tabs.get(id).then(() => true, () => false); },
    async open() {
        const url = `${C.HOST}/`;
        let tab;
        try {
            tab = await chrome.tabs.create({ url, active: false });
        } catch { // у браузера нет ни одного окна
            const window = await chrome.windows.create({ url, focused: false, state: 'minimized' });
            [tab] = window.tabs;
        }
        await helper.set(tab.id);
        return tab.id;
    },
    async close() {
        const id = await helper.get();
        if (id === null) return;
        await helper.set(null);
        await chrome.tabs.remove(id).catch(() => {});
    },
};
chrome.tabs.onActivated.addListener(async ({ tabId }) => { if (tabId === await helper.get()) helper.set(null); });

async function forumTabs() {
    const tabs = (await chrome.tabs.query({ url: FORUM })).filter((t) => !t.discarded);
    return tabs.sort((a, b) => (b.active - a.active) || ((b.lastAccessed || 0) - (a.lastAccessed || 0)));
}

// Спросить любую вкладку форума. undefined: ни одна не ответила.
async function askForum(message, ms) {
    for (const tab of await forumTabs()) {
        try { return await ask(tab.id, message, ms); } catch { /* грузится, спит, открыта до установки или показывает не форум */ }
    }
    return undefined;
}

// Есть ли вкладка, которая отвечает. Нет: открываем одну свою в фоне (или обновляем её) и ждём, пока загрузится.
async function needForum() {
    if (await askForum({ type: 'hi' }, 3000) !== undefined) return true;
    if (!state.cfg.open) return false;
    if (await helper.alive()) await chrome.tabs.reload(await helper.get()).catch(() => {});
    else await helper.open();
    for (const till = Date.now() + 25000; Date.now() < till;) {
        await sleep(700);
        if (await askForum({ type: 'hi' }, 3000) !== undefined) return true;
    }
    return false;
}

let sections = 0; // сколько разделов сейчас узнаём: своя вкладка ещё нужна
async function sectionInfo(url) {
    sections += 1;
    try {
        const answer = await needForum() ? await askForum({ type: 'section', url }, 60000) : undefined;
        if (answer && answer.user) await change((s) => { s.me = answer.user; });
        return answer || { ok: false, url, error: state.cfg.open ? 'Форум не открывается' : 'Открой форум в браузере и попробуй ещё раз' };
    } finally {
        sections -= 1;
        await plan();
    }
}

// ----------------------------------------------------------------------- время

const SEND = 'send', LOOK = 'look';

async function plan() {
    const waiting = state.queue.filter(Q.isActive).length;
    const trouble = state.queue.length > waiting || state.status.kind === 'err';
    chrome.action.setBadgeText({ text: state.queue.length ? String(state.queue.length) : '' });
    chrome.action.setBadgeBackgroundColor({ color: trouble ? '#d9534f' : '#0b7f8c' });
    // своя вкладка больше не нужна; если в ней ещё идёт отправка, дождёмся ответа
    if (!state.running && sections === 0 && !state.queue.some((x) => x.state === 'sending')) await helper.close();
    if (!state.running || waiting === 0) return chrome.alarms.clear(SEND);
    return chrome.alarms.create(SEND, { when: Math.max(state.nextRun, Date.now()) + 1000 });
}

let soon = 0, waking = false;
function wake() { // точное время, пока фон не спит; если уснёт, разбудит будильник
    clearTimeout(soon);
    if (!state.running) return;
    soon = setTimeout(run, Math.max(0, state.nextRun - Date.now()) + 50);
}

async function run() {
    if (waking) return;
    waking = true;
    try { await go(); } finally { waking = false; }
    wake();
}

async function go() {
    await ready;
    if (!state.running || Date.now() < state.nextRun) return undefined;
    if (await needForum()) {
        await chrome.storage.session.set({ misses: 0 });
        // шаг сделан: время следующего уже записано. Не вышло: другая вкладка ещё занята прошлым
        if (await askForum({ type: 'step' }, 200000) !== true) await sleep(1000);
        return undefined;
    }
    if (!state.running) return undefined;
    if (!state.cfg.open) return change((s, now) => { s.nextRun = now + 15000; s.status = { kind: 'warn', text: WAIT_FORUM }; });
    const { misses = 0 } = await chrome.storage.session.get('misses');
    if (misses >= MISSES) {
        await chrome.storage.session.set({ misses: 0 });
        const text = 'Форум не открывается или просит проверку. Открой его в браузере сам и нажми «Запустить»';
        return change((s, now, events) => {
            s.running = false;
            s.status = { kind: 'err', text };
            events.push({ kind: 'stopped', text });
        });
    }
    await chrome.storage.session.set({ misses: misses + 1 });
    const pause = Math.min(15 * 2 ** misses, 300);
    return change((s, now) => {
        s.nextRun = now + pause * 1000;
        s.status = { kind: 'warn', text: `Форум не открывается. Попробую ещё раз через ${pause} с` };
    });
}
const WAIT_FORUM = 'Открой форум в браузере: свою вкладку открывать нельзя, так стоит в настройках';

chrome.alarms.onAlarm.addListener(async (alarm) => {
    await ready;
    if (alarm.name === LOOK) link.look();
    if (alarm.name === SEND) run();
});
chrome.alarms.create(LOOK, { periodInMinutes: 0.5 });
chrome.runtime.onStartup.addListener(() => {}); // разбудить фон вместе с браузером
ready.then(async () => {
    link.look();
    await plan();
    wake();
    shots.sweep().catch(() => {});
});

// ----------------------------------------------------------- вкладки спрашивают

const ASKS = {
    next: () => change((s, now, events) => Q.next(s, now, events)),
    claim: (m) => change((s, now) => {
        if (m.user) s.me = m.user;
        return Q.claim(s, m.id, now);
    }),
    result: (m) => change((s, now, events) => { Q.result(s, m.id, m.result, now, events); }).then(() => { wake(); shots.sweep().catch(() => {}); }),
    shot: (m) => shotText(m.id, m.small),
    act: (m) => change((s, now) => ACTS[m.act](s, m.id, now)).then(wake),
    // «Добавить раздел»: игра узнает о нём сразу или когда запустится
    section: (m) => {
        if (link.games.size > 0) return link.send({ t: 'section', ok: true, added: true, ...m.section });
        return change((s) => { s.fresh = [...s.fresh.filter((x) => x.url !== m.section.url), m.section]; });
    },
};
chrome.runtime.onMessage.addListener((message, from, reply) => {
    if (!ASKS[message.type]) return false;
    ready.then(() => ASKS[message.type](message)).then((value) => reply({ value }), (error) => reply({ fail: String(error && error.message) }));
    return true;
});

// Значок расширения и уведомление открывают форум с очередью.
async function showForum() {
    const [tab] = await forumTabs();
    if (!tab) return chrome.tabs.create({ url: `${C.HOST}/` });
    await chrome.tabs.update(tab.id, { active: true });
    await chrome.windows.update(tab.windowId, { focused: true });
    return ask(tab.id, { type: 'show' }, 3000).catch(() => chrome.tabs.reload(tab.id));
}
chrome.action.onClicked.addListener(async (tab) => {
    if (!tab.url || !tab.url.startsWith(C.HOST)) return showForum();
    return ask(tab.id, { type: 'show', toggle: true }, 3000).catch(() => chrome.tabs.reload(tab.id));
});
chrome.notifications.onClicked.addListener((id) => { chrome.notifications.clear(id); showForum(); });
