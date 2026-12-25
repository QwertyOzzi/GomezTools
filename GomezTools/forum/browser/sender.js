// GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
// Работает на странице форума: открывает раздел, прикладывает скриншот и создаёт тему так же, как если бы
// форму отправил ты сам. Что отправлять и когда, решает фон расширения, здесь только руки.
(function () {
    'use strict';
    const C = globalThis.GomezForum;
    const sender = {};
    const TIMEOUT = 45000; // мс, сколько ждать форум

    // Фон расширения мог обновиться, пока страница открыта: тогда ответа не будет, а эта копия уже лишняя.
    sender.ask = async (message) => {
        const answer = await chrome.runtime.sendMessage(message);
        if (answer && answer.fail) throw new Error(answer.fail);
        return answer ? answer.value : undefined;
    };

    const load = async (url, options = {}) => {
        const response = await fetch(url, { credentials: 'same-origin', cache: 'no-store', signal: AbortSignal.timeout(TIMEOUT), ...options });
        const skew = Date.parse(response.headers.get('date')) - Date.now() || 0; // на сколько часы форума впереди наших
        return { status: response.status, raw: await response.text(), skew };
    };

    sender.isForumPage = (doc) => doc.documentElement.id === 'XF' || doc.documentElement.hasAttribute('data-csrf');
    const textOf = (node) => (node ? node.textContent.replace(/\s+/g, ' ').trim() : '');
    sender.userOf = (doc) => textOf(doc.querySelector('.p-navgroup-link--user .p-navgroup-linkText'));

    // Кнопка «Прикрепить файлы» в форме: куда загружать и какие файлы берут. Нет её: вложения запрещены.
    function attachOf(form) {
        const button = form.querySelector('.js-attachmentUpload[href], a[href*="attachments/upload"]');
        const value = (name) => (form.querySelector(`[name="${name}"]`) || {}).value || '';
        if (!button || !value('attachment_hash')) return null;
        const accept = (button.getAttribute('data-accept') || '').toLowerCase().split(',').map((x) => x.trim().replace(/^\./, '')).filter(Boolean);
        if (accept.length && !accept.includes('jpg') && !accept.includes('jpeg')) return null;
        return { url: new URL(button.getAttribute('href'), C.HOST).href, hash: value('attachment_hash'), combined: value('attachment_hash_combined') };
    }

    // Страница «Создать тему»: свежий ключ, префиксы, путь к разделу. Или причина, почему формы нет.
    sender.openForm = async (postUrl) => {
        let answer;
        try { answer = await load(postUrl); } catch { return { kind: 'server', text: 'Нет связи с форумом' }; }
        const doc = new DOMParser().parseFromString(answer.raw, 'text/html');
        if (!sender.isForumPage(doc)) {
            return answer.status === 429 || answer.status >= 500 ? { kind: 'server', text: `Форум не отвечает (код ${answer.status})` }
                : { kind: 'robot', text: 'Форум вместо раздела показал страницу проверки' };
        }
        if (doc.documentElement.getAttribute('data-logged-in') === 'false') return { kind: 'login', text: 'Ты не вошёл на форум' };
        const form = [...doc.querySelectorAll('form[action*="post-thread"]')].find((f) => f.querySelector('[name="title"]'));
        if (!form) {
            const why = textOf(doc.querySelector('.p-body-pageContent .blockMessage, .blockMessage--error, .p-body-content .blockMessage'));
            return { kind: 'rejected', text: why || 'В этом разделе нельзя создать тему: проверь ссылку и права' };
        }
        const crumbs = [...doc.querySelectorAll('.p-breadcrumbs li')].map(textOf).filter(Boolean);
        const seen = new Set();
        const path = crumbs.filter((c) => !seen.has(c) && seen.add(c)); // форум печатает путь дважды, сверху и снизу
        const prefixes = [...form.querySelectorAll('select[name="prefix_id"] option')]
            .filter((o) => o.value && o.value !== '0').map((o) => ({ id: o.value, name: textOf(o) }));
        return {
            kind: 'form', prefixes, crumbs: path, name: path[path.length - 1] || '', attach: attachOf(form), user: sender.userOf(doc),
            csrf: doc.documentElement.getAttribute('data-csrf') || (form.querySelector('[name="_xfToken"]') || {}).value || '',
        };
    };

    // Раздел для списка в игре.
    sender.section = async (url) => {
        const postUrl = C.forumUrl(url);
        if (!postUrl) return { ok: false, url, error: 'Это не ссылка на раздел форума' };
        const form = await sender.openForm(postUrl);
        if (form.kind !== 'form') return { ok: false, url, error: form.text };
        const number = C.findServer(form.crumbs, form.prefixes, '0');
        return { ok: true, url: postUrl, name: form.name, number: number ? Number(number) : null, server: C.SERVERS[number] || '',
            prefixes: form.prefixes, attach: form.attach !== null, user: form.user };
    };

    // Загрузить скриншот. Ответ { id } или то, чем закончилось. Темы ещё нет, поэтому ошибка здесь ничего не дублирует.
    async function upload(item, form) {
        if (!form.attach) return { kind: 'rejected', text: 'В этом разделе форум не даёт прикладывать файлы, вставь ссылку на скриншот' };
        for (const small of [false, true]) {
            const picture = await sender.ask({ type: 'shot', id: item.id, small });
            if (!picture) return { kind: 'rejected', text: 'Скриншот к этой жалобе потерялся, приложи его заново' };
            const body = new FormData();
            body.append('_xfToken', form.csrf);
            body.append('_xfResponseType', 'json');
            body.append('_xfWithData', '1');
            body.append('upload', new Blob([Uint8Array.from(atob(picture), (c) => c.charCodeAt(0))], { type: 'image/jpeg' }), 'screenshot.jpg');
            let answer;
            try { answer = await load(form.attach.url, { method: 'POST', body }); } catch { return { kind: 'server', text: 'Скриншот не загрузился: нет связи' }; }
            let data = null;
            try { data = JSON.parse(answer.raw); } catch { /* пришла страница */ }
            if (data && data.attachment && data.attachment.attachment_id) return { id: data.attachment.attachment_id };
            const result = C.verdict(answer.status, answer.raw);
            if (result.kind === 'sent') return { kind: 'rejected', text: 'Форум принял скриншот, но не сказал его номер. Вставь ссылку на него' };
            if (result.kind !== 'rejected') return result;
            if (small || !/больш|велик|размер|large|size/i.test(result.text)) return { kind: 'rejected', text: `Скриншот не приложился: ${result.text}` };
        }
        return { kind: 'rejected', text: 'Скриншот не приложился' };
    }

    async function post(item, form, picture) {
        const body = new FormData();
        body.append('_xfToken', form.csrf);
        body.append('_xfResponseType', 'json');
        if (item.prefix && item.prefix !== '0') body.append('prefix_id', item.prefix);
        body.append('title', item.title);
        body.append('message_html', C.toHtml(picture ? `${item.text}\n[ATTACH=full]${picture}[/ATTACH]` : item.text));
        if (picture) {
            body.append('attachment_hash', form.attach.hash);
            body.append('attachment_hash_combined', form.attach.combined);
        }
        const answer = await load(item.url, { method: 'POST', body });
        const result = C.verdict(answer.status, answer.raw);
        // Вместо ответа XenForo пришла страница ошибки. Тема при этом могла и создаться: например, шлюз не
        // дождался форума и ответил 504. Поэтому такую жалобу сначала ищем на форуме, а не шлём заново.
        if (result.kind === 'server' && !result.json) return { kind: 'unknown', text: result.text };
        if (result.kind === 'robot') return { ...result, unsure: true };
        return result;
    }

    // Есть ли на форуме моя тема с таким заголовком, созданная не раньше, чем мы её отправляли.
    // Ответ: ссылка, false (точно нет) или null (узнать не вышло).
    async function findOnForum(item) {
        const pages = [`${C.HOST}/find-threads/started`, item.url.replace(/\/post-thread$/, '/?order=post_date&direction=desc')];
        let looked = false;
        for (const url of pages) {
            let answer;
            try { answer = await load(url); } catch { continue; }
            const doc = new DOMParser().parseFromString(answer.raw, 'text/html');
            const rows = [...doc.querySelectorAll('.structItem--thread')];
            if (!sender.isForumPage(doc) || answer.status !== 200 || (rows.length === 0 && url !== pages[0])) continue;
            const mine = url === pages[0];
            const me = sender.userOf(doc);
            looked = looked || mine || me !== '';
            for (const row of rows) {
                const links = [...row.querySelectorAll('.structItem-title a[href*="/threads/"]')];
                const link = links[links.length - 1];
                const time = row.querySelector('.structItem-startDate time, time');
                const at = Number(time && (time.getAttribute('data-time') || time.getAttribute('data-timestamp'))) * 1000;
                if (!link || !C.sameTitle(link.textContent, item.title)) continue;
                if (!mine && row.getAttribute('data-author') !== me) continue;
                if (at && item.sentAt && at < item.sentAt + answer.skew - 120000) continue; // такая же, но давняя
                return new URL(link.getAttribute('href'), C.HOST).href.replace(/\/(unread|latest)$/, '/');
            }
        }
        return looked ? false : null;
    }

    async function work() {
        const item = await sender.ask({ type: 'next' });
        if (!item) return;
        const done = (result) => sender.ask({ type: 'result', id: item.id, result });

        if (item.state === 'sending' || item.unsure) { // прошлая отправка оборвалась: вкладку закрыли или пропала связь
            const url = await findOnForum(item);
            if (url) return done({ kind: 'sent', url, at: item.sentAt });
            if (item.state === 'sending') return done(url === false ? { kind: 'absent', text: 'Прошлая отправка не дошла' } : { kind: 'lost' });
        }

        const form = await sender.openForm(item.url);
        if (form.kind !== 'form') return done(form);
        let picture = null;
        if (item.shot) {
            const answer = await upload(item, form);
            if (!answer.id) return done(answer);
            picture = answer.id;
        }
        const go = await sender.ask({ type: 'claim', id: item.id, user: form.user });
        if (!go) return undefined;
        let result;
        try { result = await post(go, form, picture); } catch { result = { kind: 'unknown' }; } // нет связи или долго нет ответа
        return done(result);
    }

    // Один шаг. Из всех вкладок его делает та, что первой взяла замок, остальные сразу уходят.
    sender.step = () => navigator.locks.request('gomeztools-send', { ifAvailable: true }, async (lock) => {
        if (lock) await work();
        return lock !== null;
    });

    globalThis.GomezSender = sender;
})();
