// GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
// Маленькая панель на форуме: что с очередью и «Добавить раздел». Жалобы пишутся в игре, здесь их только видно.
// Живёт в своём Shadow DOM: стили форума её не портят, а она их. Когда показать нечего, на странице её нет.
(function () {
    'use strict';
    const C = globalThis.GomezForum, sender = globalThis.GomezSender;
    // Страница проверки или ошибки сайта это ещё не форум: ждём, пока вместо неё откроется настоящая
    if (document.getElementById('gomeztools-forum') || !sender.isForumPage(document)) return;

    const host = document.createElement('div');
    host.id = 'gomeztools-forum';
    const root = host.attachShadow({ mode: 'open' });
    const $ = (id) => root.getElementById(id);
    const esc = C.escapeHtml;
    root.innerHTML = `
    <style>
        :host { all: initial; }
        #all { --bg: #15171c; --surface: #1c1f25; --raised: #23272f; --line: #2a2e36; --text: #e4e6ea; --text2: #8b909a; --ok: #5bbe7a; --warn: #d9a84e; --err: #e0645f; --accent: #00e5ff;
            color-scheme: dark; color: var(--text); font: 13px/18px 'Segoe UI', system-ui, sans-serif; }
        * { box-sizing: border-box; margin: 0; }
        [hidden] { display: none !important; }
        button { all: unset; box-sizing: border-box; cursor: pointer; white-space: nowrap; font: 13px/18px 'Segoe UI', system-ui, sans-serif; }
        button:focus-visible { outline: 2px solid var(--accent); outline-offset: 1px; }
        #toggle { position: fixed; right: 18px; bottom: 18px; z-index: 99998; height: 38px; padding: 0 16px; border-radius: 6px; background: var(--bg); border: 1px solid var(--line);
            display: inline-flex; align-items: center; gap: 9px; overflow: hidden; box-shadow: 0 8px 22px rgba(0, 0, 0, .45); }
        #toggle:hover { background: var(--surface); }
        #left { position: absolute; left: 0; bottom: 0; height: 2px; background: var(--accent); }
        .num { font-size: 11px; line-height: 16px; color: var(--text2); background: var(--surface); border: 1px solid var(--line); border-radius: 4px; padding: 0 5px; }
        .dot { width: 7px; height: 7px; border-radius: 50%; background: var(--text2); flex: none; }
        #panel { position: fixed; right: 18px; bottom: 66px; z-index: 99999; width: 400px; max-width: calc(100vw - 36px); max-height: calc(100vh - 100px); display: flex; flex-direction: column;
            background: var(--bg); border: 1px solid var(--line); border-radius: 8px; box-shadow: 0 14px 40px rgba(0, 0, 0, .6); overflow: hidden; }
        #top { display: flex; align-items: center; gap: 9px; padding: 13px 10px 13px 16px; border-bottom: 1px solid var(--line); }
        #top b { font-weight: 600; }
        #body { padding: 14px 16px 16px; overflow-y: auto; scrollbar-width: thin; }
        .muted { color: var(--text2); font-size: 12px; line-height: 17px; }
        .card { background: var(--surface); border: 1px solid var(--line); border-radius: 4px; padding: 10px 12px; display: flex; align-items: center; gap: 12px; }
        .grow { flex: 1; min-width: 0; }
        .btn { height: 28px; padding: 0 12px; line-height: 26px; border: 1px solid var(--line); background: var(--surface); border-radius: 4px; flex: none; }
        .btn:hover { background: var(--raised); }
        .btn.main { background: var(--accent); border-color: var(--accent); color: #15171c; font-weight: 600; }
        .x { width: 28px; height: 28px; display: grid; place-items: center; border-radius: 4px; color: var(--text2); flex: none; margin-left: auto; }
        .x:hover { background: var(--surface); color: var(--text); }
        .x::before { content: ''; width: 11px; height: 11px; background: linear-gradient(45deg, transparent 44%, currentColor 44% 56%, transparent 56%), linear-gradient(-45deg, transparent 44%, currentColor 44% 56%, transparent 56%); }
        .cap { color: var(--text2); font-size: 12px; font-weight: 600; margin-top: 16px; padding-bottom: 7px; border-bottom: 1px solid var(--line); }
        .item { display: flex; align-items: center; gap: 8px; padding: 9px 0; border-bottom: 1px solid var(--line); }
        .item:last-child { border-bottom: 0; padding-bottom: 0; }
        .item b, .item a { font-weight: 600; display: block; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; color: var(--text); text-decoration: none; }
        .item a:hover { color: var(--accent); }
        .ok { color: var(--ok); } .warn { color: var(--warn); } .err { color: var(--err); }
        #old { margin-bottom: 12px; font-size: 12px; line-height: 17px; }
        #section { margin-top: 14px; }
    </style>
    <div id="all">
        <button id="toggle" type="button" hidden></button>
        <div id="panel" hidden>
            <div id="top"><i class="dot" id="live"></i><b>Жалобы</b><span class="muted" id="game"></span><button class="x" id="close" type="button" title="Закрыть"></button></div>
            <div id="body">
                <div id="old" class="warn" hidden>Прошлая очередь жалоб ещё включена, её кнопку я спрятал. Удали её на странице chrome://extensions</div>
                <div class="card"><div class="grow"><div id="head"></div><div class="muted" id="note"></div></div><button class="btn" id="run" type="button" hidden></button></div>
                <div class="card" id="section" hidden><div class="grow"><div id="sectionName"></div><div class="muted" id="sectionNote"></div></div><button class="btn main" id="sectionAdd" type="button">Добавить</button></div>
                <div id="list"></div>
            </div>
        </div>
    </div>`;
    document.body.appendChild(host);

    let state = null, open = false, section = null, added = false;
    const isActive = (item) => item.state === 'wait' || item.state === 'sending';
    const clock = (ms) => { const s = Math.max(0, Math.ceil(ms / 1000)); return `${Math.floor(s / 60)}:${String(s % 60).padStart(2, '0')}`; };
    const when = (at) => new Date(at).toLocaleString('ru-RU', { day: '2-digit', month: '2-digit', hour: '2-digit', minute: '2-digit' });
    const put = (id, text, kind) => { if ($(id).textContent !== text) $(id).textContent = text; if (kind !== undefined) $(id).className = kind; };

    function drawClock() {
        if (!state) return;
        const { queue, running, status } = state;
        const waiting = queue.filter(isActive).length, bad = queue.length - waiting;
        const left = state.nextRun - Date.now();
        const stopped = !running && waiting > 0;
        const trouble = stopped && status.kind === 'err';
        const word = running && waiting ? (left > 0 ? clock(left) : 'отправляю') : trouble ? 'нужна твоя помощь' : stopped ? 'остановлена' : bad ? 'форум не принял' : '';
        const canAdd = section !== null && !added && !state.off && !state.known.includes(section.url);
        $('toggle').hidden = !open && (state.off || (queue.length === 0 && !(canAdd && section.fits))); // рубильник в игре выключен: нас не видно
        const text = queue.length ? `<i class="dot" style="background:var(--${trouble || bad ? 'err' : 'ok'})"></i>Жалобы <span class="num">${queue.length}</span><span class="${trouble || bad && !waiting ? 'err' : 'muted'}" style="font-size:13px">${word}</span>`
            : canAdd ? 'Добавить раздел в GomezTools' : 'Жалобы';
        const part = running && waiting && left > 0 ? Math.min(1, Math.max(0, 1 - left / (state.cfg.delay * 1000))) : 0;
        const html = `${text}${part ? `<i id="left" style="width:${Math.round(part * 100)}%"></i>` : ''}`;
        if ($('toggle').dataset.html !== html) { $('toggle').dataset.html = html; $('toggle').innerHTML = html; }

        put('head', running && waiting ? (left > 0 ? `Следующая через ${clock(left)}` : 'Отправляю…') : stopped ? 'Остановлена' : bad ? 'Форум не принял' : 'Очередь пуста');
        put('note', status.text || (waiting ? `Ждут отправки: ${waiting}` : 'Жалобы пишутся в игре: /gomez, вкладка «Жалобы»'), `muted ${status.kind === 'err' ? 'err' : ''}`);
        $('run').hidden = waiting === 0;
        put('run', running ? 'Остановить' : 'Запустить', `btn ${running ? '' : 'main'}`);
    }

    function draw() {
        if (!state) return;
        $('panel').hidden = !open;
        $('live').style.background = state.game.on ? 'var(--ok)' : '';
        put('game', state.game.on ? `игра на связи${state.game.nick ? `, ${state.game.nick}` : ''}` : 'игра закрыта, очередь идёт сама');
        $('section').hidden = section === null;
        if (section) {
            const known = added || state.known.includes(section.url);
            put('sectionName', section.name);
            put('sectionNote', known && !added ? 'Уже есть в игре' : added ? (state.game.on ? 'Добавлен, теперь его можно выбрать в игре' : 'Добавлю, как только запустишь игру') : 'Чтобы отправлять жалобы сюда из игры', `muted ${added ? 'ok' : ''}`);
            $('sectionAdd').hidden = known;
        }
        const rows = state.queue.map((x) => {
            const bad = !isActive(x);
            const note = bad ? x.error : x.state === 'sending' ? 'Отправляю…' : [x.name, x.server].filter(Boolean).join(', ');
            const buttons = x.state === 'sending' ? '' : `${x.state === 'check' ? `<button class="btn" data-act="arrived" data-id="${esc(x.id)}">Дошла</button>` : ''}${bad ? `<button class="btn" data-act="retry" data-id="${esc(x.id)}">Повторить</button>` : ''}<button class="x" style="margin:0" data-act="remove" data-id="${esc(x.id)}" title="Удалить"></button>`;
            return `<div class="item"><div class="grow"><b title="${esc(x.title)}">${esc(x.title)}</b><div class="muted ${bad ? 'err' : ''}">${esc(note)}</div></div>${buttons}</div>`;
        }).join('');
        const sent = state.history.slice(0, 5).map((h) => `<div class="item"><div class="grow">${h.url ? `<a href="${esc(h.url)}">${esc(h.title)}</a>` : `<b>${esc(h.title)}</b>`}
            <div class="muted ${h.pending ? 'warn' : ''}">${h.pending ? 'Ждёт проверки модератором' : esc([h.name, h.server].filter(Boolean).join(', '))}</div></div><span class="muted">${when(h.at)}</span></div>`).join('');
        const html = `${rows ? `<div class="cap">В очереди</div>${rows}` : ''}${sent ? `<div class="cap">Отправленные</div>${sent}` : ''}`;
        if ($('list').dataset.html !== html) { $('list').dataset.html = html; $('list').innerHTML = html; }
        drawClock();
    }

    // Открыт раздел, где можно создать тему: предлагаем добавить его в игру.
    function lookSection() {
        const url = C.forumUrl(location.href);
        const button = document.querySelector('a[href*="/post-thread"]');
        if (!url || !button || /\/post-thread/.test(location.pathname)) return;
        const crumbs = [...document.querySelectorAll('.p-breadcrumbs li')].map((x) => x.textContent.replace(/\s+/g, ' ').trim()).filter(Boolean);
        const title = document.querySelector('.p-title-value, h1');
        const number = C.findServer([...crumbs, title ? title.textContent : ''], [], '0');
        const name = title ? title.textContent.trim() : 'Раздел';
        // Сами предлагаем только разделы жалоб, остальные добавляются через значок расширения
        section = { url, name: [name, C.SERVERS[number]].filter(Boolean).join(', '), fits: /жалоб/i.test(name) };
    }

    const act = (name, id) => sender.ask({ type: 'act', act: name, id }).catch(() => {});
    $('toggle').addEventListener('click', () => { open = !open; draw(); });
    $('close').addEventListener('click', () => { open = false; draw(); });
    $('run').addEventListener('click', () => act(state.running ? 'stop' : 'run'));
    $('list').addEventListener('click', (event) => {
        const button = event.target.closest('[data-act]');
        if (button) act(button.dataset.act, button.dataset.id);
    });
    $('sectionAdd').addEventListener('click', async () => {
        put('sectionNote', 'Узнаю раздел…', 'muted');
        const info = await sender.section(section.url);
        if (!info.ok) return put('sectionNote', info.error, 'muted err');
        const { ok, user, ...data } = info;
        try { await sender.ask({ type: 'section', section: data }); } catch { return put('sectionNote', 'Расширение обновилось: обнови страницу', 'muted err'); }
        added = true;
        return draw();
    });

    chrome.runtime.onMessage.addListener((message, from, reply) => {
        if (message.type === 'hi') { reply(true); return false; }
        if (message.type === 'show') { open = message.toggle ? !open : true; draw(); reply(true); return false; }
        if (message.type === 'step') { sender.step().then(reply, () => reply(false)); return true; }
        if (message.type === 'section') { sender.section(message.url).then(reply, () => reply({ ok: false, url: message.url, error: 'Раздел не открылся' })); return true; }
        return false;
    });

    chrome.storage.onChanged.addListener((changes, area) => {
        if (area === 'local' && changes.state && changes.state.newValue) { state = changes.state.newValue; draw(); }
    });
    chrome.storage.local.get('state').then((saved) => {
        if (!saved.state) return;
        state = saved.state;
        lookSection();
        draw();
    });
    const timer = setInterval(() => {
        if (!chrome.runtime || !chrome.runtime.id) { // расширение обновили или удалили: эта копия больше не нужна
            clearInterval(timer);
            host.remove();
            return;
        }
        // Отдельные очереди жалоб, с которых всё началось: две копии отправляли бы каждая своё
        const old = ['arz-auto-jb-root', 'arz-queue-root'].map((id) => document.getElementById(id)).filter(Boolean);
        for (const node of old) node.style.display = 'none';
        $('old').hidden = old.length === 0;
        drawClock();
    }, 1000);
})();
