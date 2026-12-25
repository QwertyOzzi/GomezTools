// GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
// Правила очереди: что бывает с жалобой и что делать дальше. Без браузера и форума, поэтому проверяется отдельно.
// Главное правило: одна жалоба не должна уйти дважды. Перед отправкой она помечается sending, а если ответ
// форума потерялся, следующий шаг сначала посмотрит, не появилась ли тема.
//
// Состояния: wait ждёт, sending отправляется, check непонятно, дошла ли, failed форум не принял.
(function (root) {
    'use strict';
    const C = root.GomezForum;
    const Q = {};

    const MAX_TRIES = 5;   // столько раз подряд форум может не ответить
    const QUICK = 2000;    // пауза после непринятой жалобы: темы нет, значит, и кулдауна нет
    const LOOK = 20000;    // раньше не смотрим, дошла ли жалоба без ответа: форум мог ещё не успеть создать тему
    const HISTORY = 50, SEEN = 300;

    Q.empty = () => ({
        queue: [], history: [], seen: [], fresh: [], known: [], me: '', off: false, game: { on: false, nick: '' },
        cfg: { delay: 65, open: true }, running: false, paused: false, nextRun: 0, lastSent: 0, sent: 0,
        status: { kind: '', text: '' },
    });
    Q.isActive = (item) => item.state === 'wait' || item.state === 'sending';
    const find = (s, id) => s.queue.find((x) => x.id === id);

    function stop(s, kind, text, events) {
        s.running = false;
        s.status = { kind, text };
        events.push({ kind: kind === 'ok' ? 'done' : 'stopped', text });
    }

    // Больше отправлять нечего.
    function finish(s, events) {
        const left = s.queue.length;
        const word = C.plural(s.sent, 'жалоба', 'жалобы', 'жалоб');
        const text = s.sent ? `Готово, отправлено ${s.sent} ${word}${left ? `, форум не принял ${left}` : ''}` : left ? 'Форум не принял жалобы, поправь их' : '';
        s.running = false;
        s.status = { kind: left ? 'warn' : 'ok', text };
        if (s.sent > 1 || left) events.push({ kind: 'done', text });
        s.sent = 0;
    }

    Q.start = (s, now) => {
        s.paused = false;
        if (!s.queue.some(Q.isActive)) return false;
        if (!s.running) s.sent = 0;
        s.running = true;
        s.nextRun = Math.max(now + 300, s.lastSent + s.cfg.delay * 1000);
        s.status = { kind: '', text: '' };
        return true;
    };

    Q.pause = (s) => {
        s.running = false;
        s.paused = true;
        s.status = { kind: '', text: '' };
    };

    // «Остановить» относится к тому, что сейчас в очереди. Опустела: следующая жалоба снова пойдёт сама.
    Q.tidy = (s) => { if (s.paused && !s.queue.some(Q.isActive)) s.paused = false; };

    // Жалоба из игры. Та же самая может прийти второй раз, если ответ до игры не дошёл: её уже знаем.
    Q.add = (s, item, now) => {
        if (s.seen.includes(item.id)) return false;
        s.seen = [...s.seen, item.id].slice(-SEEN);
        const place = Number.isInteger(item.place) ? Math.min(item.place, s.queue.length) : s.queue.length;
        s.queue.splice(place, 0, {
            id: item.id, state: 'wait', error: '', tries: 0, sentAt: 0, unsure: false, url: item.url, name: item.name || '', server: item.server || '',
            prefix: String(item.prefix || '0'), title: item.title, text: item.text, shot: !!item.shot, draft: item.draft || null,
        });
        if (!s.paused && !s.running) Q.start(s, now);
        return true;
    };

    // Забрать жалобу обратно в игру. Ту, что уже отправляется, не отдаём.
    Q.take = (s, id) => {
        const item = find(s, id);
        if (!item || item.state === 'sending') return null;
        const place = s.queue.indexOf(item);
        s.queue.splice(place, 1);
        return { ...item, place };
    };

    Q.retry = (s, id, now) => {
        const item = find(s, id);
        if (!item || Q.isActive(item)) return false;
        Object.assign(item, { state: 'wait', error: '', tries: 0 });
        if (!s.paused && !s.running) Q.start(s, now);
        return true;
    };

    // Сам посмотрел на форуме: дошла.
    Q.arrived = (s, id, now) => {
        const item = Q.take(s, id);
        if (item) remember(s, item, { url: '' }, item.sentAt || now);
        return !!item;
    };

    Q.up = (s, id) => {
        const at = s.queue.findIndex((x) => x.id === id);
        let to = at - 1;
        while (to >= 0 && s.queue[to].state !== 'wait') to--; // через непринятые перешагиваем
        if (at < 0 || to < 0 || s.queue[at].state !== 'wait') return false;
        s.queue.splice(to, 0, s.queue.splice(at, 1)[0]);
        return true;
    };

    // Что отправлять прямо сейчас. null: рано, стоим или нечего.
    Q.next = (s, now, events) => {
        if (!s.running || now < s.nextRun) return null;
        const item = s.queue.find(Q.isActive);
        if (!item) finish(s, events);
        if (item && item.state === 'sending' && now < item.sentAt + LOOK) {
            s.nextRun = item.sentAt + LOOK;
            return null;
        }
        return item ? { ...item } : null;
    };

    // Форма открыта, сейчас уйдёт. Пока открывали, жалобу могли забрать, а очередь остановить.
    Q.claim = (s, id, now) => {
        const item = find(s, id);
        if (!s.running || !item || item.state !== 'wait') return null;
        Object.assign(item, { state: 'sending', sentAt: now, unsure: false });
        return { ...item };
    };

    function remember(s, item, result, at) {
        s.history.unshift({ id: item.id, title: item.title, url: result.url || '', pending: !!result.pending, name: item.name, server: item.server, at });
        s.history.length = Math.min(s.history.length, HISTORY);
    }

    // Чем закончилась попытка. result это verdict из core.js или 'unknown', 'lost' от sender.js.
    Q.result = (s, id, result, now, events) => {
        const item = find(s, id);
        const back = (fields) => { if (item) Object.assign(item, { state: 'wait', error: '' }, fields); };
        const failed = (state, error) => {
            if (item) Object.assign(item, { state, error });
            s.nextRun = now + QUICK;
            if (item) events.push({ kind: 'failed', id, title: item.title, text: error });
        };
        switch (result.kind) {
        case 'sent':
            if (item) {
                s.queue.splice(s.queue.indexOf(item), 1);
                remember(s, item, result, result.at || now);
                events.push({ kind: 'sent', id, title: item.title, url: result.url || '', pending: !!result.pending });
            }
            s.sent += 1;
            s.lastSent = result.at || now;
            s.nextRun = s.lastSent + s.cfg.delay * 1000;
            s.status = { kind: 'ok', text: '' };
            break;
        case 'wait': {
            // настоящий кулдаун форума: сколько уже прошло после прошлой темы и сколько просят ещё
            const whole = s.lastSent ? Math.ceil((now - s.lastSent) / 1000) + result.sec + 2 : 0;
            if (whole > s.cfg.delay && whole <= 3600) {
                s.cfg.delay = whole;
                events.push({ kind: 'delay', delay: whole }); // игра запомнит у себя
            }
            s.nextRun = now + (result.sec + 2) * 1000;
            s.status = { kind: 'warn', text: `Форум просит подождать ещё ${result.sec} с, отправлю сам` };
            back({});
            return;
        }
        case 'login':
            back({});
            stop(s, 'err', 'Ты вышел из аккаунта на форуме. Войди в браузере и нажми «Запустить»', events);
            return;
        case 'robot':
            if (!result.unsure) back({}); // иначе остаётся sending: после «Запустить» сначала проверим, не дошла ли
            stop(s, 'err', 'Форум просит подтвердить, что ты не бот. Обнови его страницу в браузере, пройди проверку и нажми «Запустить»', events);
            return;
        case 'absent': // темы на форуме нет. Перед новой отправкой посмотрим ещё раз
        case 'server':
        case 'token': {
            const tries = ((item && item.tries) || 0) + 1;
            back(result.kind === 'absent' ? { tries, unsure: true } : { tries });
            if (tries >= MAX_TRIES) {
                back({ tries: 0 });
                stop(s, 'err', `${result.text}. Остановился после ${MAX_TRIES} попыток`, events);
            } else {
                const pause = Math.min(30 * 2 ** (tries - 1), 300);
                s.nextRun = now + pause * 1000;
                s.status = { kind: 'warn', text: `${result.text}. Попробую ещё раз через ${pause} с` };
            }
            return;
        }
        case 'unknown': // ушла или нет, непонятно: остаётся sending, следующий шаг посмотрит на форуме
            s.nextRun = (item ? item.sentAt : now) + LOOK;
            s.status = { kind: 'warn', text: `${result.text || 'Связь оборвалась на отправке'}. Сейчас проверю, появилась ли тема` };
            return;
        case 'lost':
            failed('check', 'Не знаю, дошла ли: посмотри на форуме');
            break;
        default: // rejected
            failed('failed', result.text);
        }
        if (!s.queue.some(Q.isActive)) finish(s, events);
    };

    root.GomezQueue = Q;
})(typeof globalThis !== 'undefined' ? globalThis : self);
