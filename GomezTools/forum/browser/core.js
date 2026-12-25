// GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
// Как понимать форум: ссылки, серверы, кулдаун и ответы на отправку.
// Здесь нет ни страницы, ни хранилища, поэтому всё это проверяется отдельно от браузера.
(function (root) {
    'use strict';

    const HOST = 'https://forum.arizona-rp.com';

    const SERVERS = {
        1: 'Phoenix', 2: 'Tucson', 3: 'Scottdale', 4: 'Chandler', 5: 'Brainburg', 6: 'Saint-Rose', 7: 'Mesa', 8: 'Red-Rock',
        9: 'Yuma', 10: 'Surprise', 11: 'Prescott', 12: 'Glendale', 13: 'Kingman', 14: 'Winslow', 15: 'Payson', 16: 'Gilbert',
        17: 'Show-Low', 18: 'Casa-Grande', 19: 'Page', 20: 'Sun-City', 21: 'Queen-Creek', 22: 'Sedona', 23: 'Holiday',
        24: 'Wednesday', 25: 'Yava', 26: 'Faraway', 27: 'Bumble Bee', 28: 'Christmas', 29: 'Mirage', 30: 'Love', 31: 'Drake',
        32: 'Space', 33: 'Home'
    };

    // ---------------------------------------------------------------- серверы

    const letters = (text) => String(text || '').toLowerCase().replace(/[^a-z]/g, '');
    const NAMES = Object.entries(SERVERS).map(([num, name]) => [letters(name), num]);

    // Номер сервера в одной надписи: «Сервер №16 | Gilbert», «[16]», «Red-Rock», «Bumble Bee».
    function serverIn(text) {
        const s = String(text || '');
        const marked = s.match(/(?:сервер[а-я]*|server|srv)\s*[№#:]?\s*(\d{1,3})(?!\d)/i) || s.match(/[№#]\s*(\d{1,3})(?!\d)/)
            || s.match(/^\s*[\[(]?\s*(\d{1,3})\s*[\])|.:-]?(?:\s|$)/);
        if (marked && Number(marked[1]) > 0) return String(Number(marked[1]));
        // имя ищем целым словом: иначе «homepage» стал бы сервером Home, а «lovely» сервером Love
        const words = s.toLowerCase().match(/[a-z]+/g) || [];
        for (let i = 0; i < words.length; i++) {
            for (const [name, num] of NAMES) {
                if (words[i] === name || words[i] + (words[i + 1] || '') === name) return num;
            }
        }
        return null;
    }

    // crumbs: путь к разделу по порядку. Первая крошка это главная страница, она о сервере не говорит.
    function findServer(crumbs, prefixes, prefixId) {
        const chosen = prefixes.find((p) => p.id === prefixId);
        const byPrefix = chosen && serverIn(chosen.name);
        if (byPrefix) return byPrefix;
        for (let i = crumbs.length - 1; i > 0; i--) {
            const num = serverIn(crumbs[i]);
            if (num) return num;
        }
        // в разделе «жалобы всех серверов» префиксы называют разные серверы: угадывать нельзя
        const all = new Set(prefixes.map((p) => serverIn(p.name)).filter(Boolean));
        return all.size === 1 ? [...all][0] : null;
    }

    // ---------------------------------------------------------------- ссылки

    // Ссылка на раздел, на его страницу или просто номер -> адрес, куда отправлять темы.
    function forumUrl(input) {
        const raw = String(input || '').trim();
        if (/^\d+$/.test(raw)) return `${HOST}/forums/${raw}/post-thread`;
        const match = raw.match(/^(?:https?:\/\/)?forum\.arizona-rp\.com\/(?:index\.php\?)?forums\/([^/?#&\s]+)/i);
        return match ? `${HOST}/forums/${match[1]}/post-thread` : null;
    }

    // ------------------------------------------------------------------ текст

    const ENTITY = { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' };
    const escapeHtml = (text) => String(text ?? '').replace(/[&<>"']/g, (c) => ENTITY[c]);

    // Текст так, как его прислал бы редактор форума: каждая строка своим абзацем, BB-коды как есть.
    function toHtml(text) {
        return String(text).replace(/\r\n?/g, '\n').split('\n')
            .map((line) => `<p>${line.trim() ? escapeHtml(line) : '<br>'}</p>`).join('');
    }

    const sameTitle = (a, b) => String(a).replace(/\s+/g, ' ').trim().toLowerCase() === String(b).replace(/\s+/g, ' ').trim().toLowerCase();

    // ---------------------------------------------------------- ответы форума

    // «Вы должны подождать, по крайней мере, 1 минуту 5 секунд» -> 65. null, если это не про ожидание.
    function cooldown(text) {
        const s = String(text || '').toLowerCase();
        if (!/подожд|ждать|осталось|слишком часто|must wait|at least|try again in/.test(s)) return null;
        const pick = (re) => { const m = s.match(re); return m ? parseInt(m[1], 10) : 0; };
        const sec = pick(/(\d+)\s*час/) * 3600 + pick(/(\d+)\s*(?:мин|min)/) * 60 + pick(/(\d+)\s*(?:сек|sec)/);
        return sec > 0 && sec <= 86400 ? sec : null;
    }

    function errorsOf(data) {
        const list = data && data.errors ? Object.values(data.errors) : [];
        const text = list.map((x) => (typeof x === 'string' ? x : x && x.message) || '').filter(Boolean).join('; ');
        return text.replace(/<[^>]+>/g, ' ').replace(/\s+/g, ' ').trim();
    }

    // Что ответил форум на отправку. kind:
    //   sent      тема создана (url, pending: ждёт проверки модератором)
    //   wait      кулдаун, повторить через sec
    //   login     вышел из аккаунта
    //   robot     вместо ответа страница проверки «вы не робот» или защита сайта
    //   token     устарел ключ страницы
    //   server    форум недоступен, попробовать позже
    //   rejected  форум не принял именно эту жалобу
    function verdict(status, raw) {
        let data = null;
        try { data = JSON.parse(raw); } catch { /* пришла не JSON, а страница */ }
        if (!data || typeof data !== 'object') {
            if (status === 429 || status >= 500) return { kind: 'server', text: `Форум не отвечает (код ${status})` };
            return { kind: 'robot', text: 'Форум вместо ответа показал страницу проверки' };
        }
        if (data.status === 'ok') {
            const url = typeof data.redirect === 'string' ? data.redirect : '';
            const pending = /pending_approval/.test(url) || /одобрен|approval|провер/i.test(String(data.message || ''));
            return { kind: 'sent', url, pending };
        }
        const text = errorsOf(data) || `Форум ответил кодом ${status}`;
        const sec = cooldown(text);
        if (sec !== null) return { kind: 'wait', sec, text };
        if (/ошибка безопасности|security error|csrf/i.test(text)) return { kind: 'token', text };
        if (/должны войти|необходимо войти|авториз|зарегистрироваться, чтобы|must be logged/i.test(text)) return { kind: 'login', text };
        if (status === 429 || status >= 500) return { kind: 'server', text, json: true };
        return { kind: 'rejected', text };
    }

    // ------------------------------------------------------------------- прочее

    const plural = (n, one, few, many) => {
        const d = n % 10, h = n % 100;
        return d === 1 && h !== 11 ? one : d >= 2 && d <= 4 && (h < 12 || h > 14) ? few : many;
    };

    root.GomezForum = { HOST, SERVERS, serverIn, findServer, forumUrl, escapeHtml, toHtml, sameTitle, errorsOf, cooldown, verdict, plural };
})(typeof globalThis !== 'undefined' ? globalThis : self);
