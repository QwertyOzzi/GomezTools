// GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
// ============================================================================
// GomezTools: time played today, on the screen. Three looks:
//   full   a banner of 256x72: today, active / AFK, the week, the goal of the day
//   mini   the same in one line
//   hud    a row under "total" in the HUD itself (hud.js, #hud-daily-box)
// The numbers come from lib\ArzOnline.lua through __arzOnline.update(), what the
// menu decides comes from hud\init.lua through __arzOnline.setState().
// On the left sits the bot of the project logo: awake while you play, asleep in AFK.
// Plain ASCII on purpose: Cyrillic is written as \uXXXX.
// ============================================================================
(function () {
    'use strict';

    if (typeof window.__arzOnlineDispose === 'function') {
        try { window.__arzOnlineDispose(); } catch (e) {}
    }

    const BANNER_ID = 'arz-online-banner';
    const ROW_ID = 'hud-online-box';
    const STYLE_ID = 'arz-online-css';
    const SIZE = { full: [256, 72], mini: [140, 26] }; // the same numbers are in hud\online.lua
    const CHART = 26;           // height of the week chart, px
    const FRAME = 26;           // the window frame (widgets.js) sticks out of the banner by up to 21 px
    const FLY_IN = 450;         // ms
    const FLY_OUT = 350;        // ms
    const LINGER = 800;         // ms on the screen after the chat is closed
    const BLINK = 130;          // ms, the bot blinks once in 6 s
    const MAX_GUESS = 75;       // s: if Lua is silent for longer, we stop adding seconds ourselves

    // the same ids and colours as in widgets.js
    const THEMES = {
        amethyst: ['#b18cff', '177,140,255'],
        blood: ['#ff3b55', '255,59,85'],
        ice: ['#00e5ff', '0,229,255'],
        gold: ['#f2c46b', '242,196,107'],
        toxic: ['#7dff9a', '125,255,154'],
        neon: ['#ff2bd6', '255,43,214']
    };
    const STATES = { active: '\u0430\u043a\u0442\u0438\u0432\u0435\u043d', afk: 'AFK', pause: '\u043f\u0430\u0443\u0437\u0430' };

    const st = {
        raw: null, fix: null,                               // the numbers of the library and what it has lost
        data: null, at: 0,                                  // the two together and when the numbers came
        view: '', hide: false, edit: false, chat: false,    // setState()
        shown: false, away: false,                          // what is on the screen now
        timer: 0, linger: 0, flight: 0, blink: 0, ticks: 0, echoId: 0
    };

    // ---------------------------------------------------------------- numbers
    // The values now: the last packet plus the seconds that have passed since
    function live() {
        const d = st.data, t = d && d.today;
        if (!t) return null;
        const past = d.counting ? Math.max(0, Math.min(MAX_GUESS, Math.floor((Date.now() - st.at) / 1000))) : 0;
        const pc = (Number(t.pc) || 0) + past;
        const afk = Math.min(pc, (Number(t.afk) || 0) + (d.afk ? past : 0));
        return { pc: pc, afk: afk, active: pc - afk, elapsed: past };
    }

    // The library stands still in the pause menu, in a minimized game and loses the tail in a crash.
    // The script counts that time itself (core\playtime.lua) and sends it here to be added
    function fixed(d) {
        const f = st.fix;
        if (!f || !d || !d.today) return d;
        const plus = function (value, more) { return (Number(value) || 0) + (Number(more) || 0); };
        const days = f.days || {};
        return Object.assign({}, d, {
            today: Object.assign({}, d.today, { pc: plus(d.today.pc, f.pc), afk: plus(d.today.afk, f.afk) }),
            week: (Array.isArray(d.week) ? d.week : []).map(function (day) {
                return Object.assign({}, day, { pc: plus(day.pc, days[day.d]) });
            }),
            weekPc: plus(d.weekPc, f.week)
        });
    }

    function two(n) { return (n < 10 ? '0' : '') + n; }
    function clock(sec) { // 1:03:14
        sec = Math.max(0, Math.floor(Number(sec) || 0));
        return Math.floor(sec / 3600) + ':' + two(Math.floor(sec / 60) % 60) + ':' + two(sec % 60);
    }
    function hm(min) { return Math.floor(min / 60) + ':' + two(min % 60); } // 0:45
    function long(sec) {
        const min = Math.floor(sec / 60), h = Math.floor(min / 60);
        return h > 99 ? h + '\u0447' : h > 0 ? h + '\u0447 ' + two(min % 60) + '\u043c' : min + '\u043c';
    }

    function numbers() {
        const d = st.data, v = live();
        // whole minutes, so that active + AFK is always the time above them
        const all = Math.floor(v.pc / 60), active = Math.min(all, Math.floor(v.active / 60));
        const goal = d.goalOn !== false ? (Number(d.settings.goalMin) || 0) * 60 : 0;
        const week = (Array.isArray(d.week) ? d.week : []).slice(-7).map(function (day) {
            return { today: !!day.today, value: day.today ? v.pc : Number(day.pc) || 0 };
        });
        return {
            time: clock(v.pc), active: hm(active), afk: hm(all - active),
            state: !d.counting ? 'pause' : d.afk ? 'afk' : 'active',
            goal: goal > 0 ? Math.min(100, Math.floor(v.pc / goal * 100)) : -1,
            share: v.pc > 0 ? Math.round(v.active / v.pc * 100) : 100,
            week: week, weekSum: long((Number(d.weekPc) || 0) + v.elapsed)
        };
    }

    // ------------------------------------------------------------------- page
    function injectStyles() {
        const style = document.createElement('style');
        style.id = STYLE_ID;
        const B = '#' + BANNER_ID, R = '#' + ROW_ID;
        style.textContent = `
            ${B} {
                --acc: #b18cff; --acc-rgb: 177,140,255; --state: #5bbe7a;
                position: fixed; left: 0; top: 0; z-index: 9990; box-sizing: border-box;
                font-family: 'Segoe UI', Roboto, Arial, sans-serif;
                font-variant-numeric: tabular-nums; white-space: nowrap; color: #e4e6ea;
                background: rgba(21, 23, 28, 0.86);
                border: 1px solid rgba(255, 255, 255, 0.08); border-radius: 4px;
                box-shadow: 0 4px 12px rgba(0, 0, 0, 0.35);
                pointer-events: none; user-select: none;
                transform-origin: 0 0; opacity: 0; visibility: hidden;
                transition: opacity 0.25s ease, visibility 0s linear 0.25s;
            }
            ${B}.arzon-show { opacity: 1; visibility: visible; transition: opacity 0.25s ease, visibility 0s; }
            /* !important: the light mode of hud.js cuts every other transition on the page to 1 ms */
            html ${B}.arzon-show.arzon-fly {
                transition: transform ${FLY_IN}ms cubic-bezier(0.2, 0.85, 0.3, 1), opacity 0.25s ease, visibility 0s !important;
            }
            html ${B}.arzon-show.arzon-away {
                visibility: hidden;
                transition: transform ${FLY_OUT}ms cubic-bezier(0.5, 0, 0.9, 0.5), opacity 0.25s ease, visibility 0s linear ${FLY_OUT}ms !important;
            }
            ${B}.arzon-away .arzf * { animation-play-state: paused !important; }
            body[data-arz-hud-view="dim"] ${B}.arzon-show { opacity: 0.4; }
            body[data-arz-hud-view="hidden"] ${B}:not(.arzon-edit) { opacity: 0; visibility: hidden; }
            ${B}::before { /* without the window frames: a line of the theme colour on the left */
                content: ''; position: absolute; left: -1px; top: -1px; bottom: -1px; width: 2px;
                border-radius: 4px 0 0 4px; background: var(--acc);
            }
            ${B}.arzon-afk, ${R}.arzon-afk { --state: #d9a84e; }
            ${B}.arzon-pause, ${R}.arzon-pause { --state: #8b909a; }
            ${B} .arzon-time { font-weight: 700; color: #fff; text-shadow: 0 1px 2px rgba(0, 0, 0, 0.6); }
            ${B}.arzon-afk .arzon-time, ${B}.arzon-pause .arzon-time { color: #c4c8cf; }

            ${B} .arzon-bot, ${R} .arzon-bot { flex: none; display: block; }
            ${B} .arzon-bot { color: #fff; }
            ${B}.arzon-afk .arzon-bot, ${B}.arzon-pause .arzon-bot { color: #c4c8cf; }
            .arzon-bot .arzon-eyes { stroke: var(--state); }
            .arzon-bot .arzon-shut, .arzon-sleep .arzon-open, .arzon-blink .arzon-open { display: none; }
            .arzon-sleep .arzon-shut, .arzon-blink .arzon-shut { display: inline; }

            ${B} .arzon-full { display: none; padding: 8px 13px; }
            ${B}:not(.arzon-mini) { width: ${SIZE.full[0]}px; height: ${SIZE.full[1]}px; }
            ${B}:not(.arzon-mini) .arzon-full { display: block; }
            ${B} .arzon-line { display: flex; align-items: center; justify-content: space-between; }
            ${B} .arzon-full .arzon-bot { margin-right: 8px; }
            ${B} .arzon-full .arzon-time { font-size: 21px; line-height: 27px; letter-spacing: 0.2px; }
            ${B}.arzon-long .arzon-full .arzon-time { font-size: 18px; } /* ten hours and more */
            ${B} .arzon-tag { flex: 1 1 auto; margin-left: 8px; font-size: 10px; line-height: 12px; color: #8b909a; }
            ${B} .arzon-tag b { display: block; font-weight: 600; color: var(--state); }
            ${B} .arzon-week { display: flex; align-items: flex-end; gap: 3px; height: ${CHART}px; }
            ${B} .arzon-week i { width: 6px; height: 2px; border-radius: 1px; background: #565c67; }
            ${B} .arzon-week i.arzon-today { background: var(--acc); }
            ${B} .arzon-sub { margin-top: 2px; font-size: 11px; line-height: 15px; color: #a3a8b1; }
            ${B} .arzon-track { height: 3px; margin-top: 6px; border-radius: 2px; overflow: hidden; background: rgba(217, 168, 78, 0.55); }
            ${B} .arzon-track i { display: block; height: 100%; background: var(--acc); }
            ${B}.arzon-goal .arzon-track { background: rgba(255, 255, 255, 0.12); }
            ${B}.arzon-done .arzon-track i, ${B}.arzon-done .arzon-part { background: #5bbe7a; }
            ${B}.arzon-done .arzon-note { color: #5bbe7a; }

            ${B} .arzon-mini-line { display: none; }
            ${B}.arzon-mini { min-width: ${SIZE.mini[0]}px; height: ${SIZE.mini[1]}px; }
            ${B}.arzon-mini .arzon-mini-line { display: flex; align-items: center; justify-content: space-between; gap: 7px; height: 100%; padding: 0 8px; }
            ${B}.arzon-mini .arzf { display: none; }
            ${B}.arzon-mini.arzon-framed {
                border-color: var(--acc) !important;
                box-shadow: 0 0 5px rgba(var(--acc-rgb), 0.35), 0 4px 12px rgba(0, 0, 0, 0.35);
            }
            ${B} .arzon-mini-line .arzon-time { flex: 1 1 auto; font-size: 14px; letter-spacing: 0.2px; }
            ${B} .arzon-mini-line .arzon-afk-time { font-size: 11px; color: #a3a8b1; }
            ${B} .arzon-part { display: none; position: absolute; left: 0; bottom: 0; height: 2px; border-radius: 2px; background: var(--acc); }
            ${B}.arzon-goal .arzon-part { display: block; }

            ${B}.arzon-edit { outline: 1px dashed rgba(var(--acc-rgb), 0.9); outline-offset: 3px; }
            ${B} .arzon-hint { /* over the banner, or under it at the very top of the screen */
                display: none; position: absolute; left: 0; bottom: calc(100% + 6px);
                font-size: 11px; line-height: 16px; color: #e4e6ea; background: rgba(21, 23, 28, 0.92);
                border: 1px solid rgba(255, 255, 255, 0.08); border-radius: 4px; padding: 2px 8px;
            }
            ${B}.arzon-hint-below .arzon-hint { bottom: auto; top: calc(100% + 6px); }
            ${B}.arzon-hint-right .arzon-hint { left: auto; right: 0; }
            ${B}.arzon-edit .arzon-hint { display: block; }

            ${R} { --state: #72f5ae; }
            ${R} .arzon-face { line-height: 0; margin: -3px 0; } /* taller than the letters, but the row stays as it was */
            ${R} .arzon-bot { color: #f3fcff; filter: drop-shadow(0 0 1px #000); }
            ${R}.arzon-sleep .arzon-bot { color: #c4c8cf; }
            ${R} .arzon-time { color: #f3fcff; }
            ${R} .arzon-time i { display: inline-block; font-style: normal; text-align: center; }
            ${R}.arzon-afk .arzon-time, ${R}.arzon-pause .arzon-time { color: #c4c8cf; }
        `;
        document.head.appendChild(style);
    }

    // The bot of the logo, the letter G with two eyes: the same drawing as in core\logo.lua.
    // Straight lines sit exactly on pixels, below 21 px the line is thicker.
    function bot(size) {
        const mini = size < 21, wide = Math.max(1, Math.round(size * (mini ? 0.15 : 0.107)));
        const half = wide / 2, inner = size - wide, r = inner * 0.3733, far = inner - r;
        const at = function (part) { return half + Math.round(inner * part); };
        const arm = at(mini ? 0.636 : 0.576), tall = Math.max(wide, Math.round(inner * (mini ? 0.273 : 0.242)));
        const top = Math.round(inner * 0.273), eyes = [at(mini ? 0.364 : 0.333), at(mini ? 0.727 : 0.636)];
        const arc = function (x, y) { return 'A' + [r, r, 0, 0, 0, half + x, half + y].join(' '); };
        const each = function (draw) { return eyes.map(draw).join(''); };
        return '<svg class="arzon-bot" width="' + size + '" height="' + size + '" fill="none" stroke="currentColor" stroke-width="' + wide +
            '" stroke-linecap="round" stroke-linejoin="round"><path d="M' + (half + inner * 0.7867) + ' ' + half + 'H' + (half + r) + arc(0, r) +
            'V' + (half + far) + arc(r, inner) + 'H' + (half + far) + arc(inner, far) + 'V' + Math.min(arm, half + far) + 'M' + (size - half) + ' ' + arm + 'H' + (half + inner * 0.6133) + '"/>' +
            '<path class="arzon-eyes arzon-open" d="' + each(function (x) { return 'M' + x + ' ' + (top + half) + 'V' + (top + tall - half); }) + '"/>' +
            '<path class="arzon-eyes arzon-shut" stroke-width="' + half + '" d="' + each(function (x) { return 'M' + (x - half) + ' ' + (top + tall / 2) + 'h' + wide; }) + '"/></svg>';
    }

    function createBanner() {
        const el = document.createElement('div');
        el.id = BANNER_ID;
        el.innerHTML =
            '<div class="arzon-full">' +
                '<div class="arzon-line">' + bot(20) + '<span class="arzon-time"></span>' +
                    '<span class="arzon-tag"><span class="arzon-note"></span><b></b></span>' +
                    '<span class="arzon-week">' + '<i></i>'.repeat(7) + '</span></div>' +
                '<div class="arzon-line arzon-sub"><span class="arzon-split"></span><span class="arzon-sum"></span></div>' +
                '<div class="arzon-track"><i></i></div>' +
            '</div>' +
            '<div class="arzon-mini-line">' + bot(14) + '<span class="arzon-time"></span>' +
                '<span class="arzon-afk-time"></span><i class="arzon-part"></i></div>' +
            '<div class="arzon-hint">\u041f\u0435\u0440\u0435\u0442\u0430\u0449\u0438 \u0431\u0430\u043d\u043d\u0435\u0440 \u043c\u044b\u0448\u043a\u043e\u0439</div>';
        document.body.appendChild(el);
        return el;
    }

    // The row lives inside the HUD. The HUD can be loaded again at any moment, so its place is checked every time.
    function placeRow(on) {
        let el = document.getElementById(ROW_ID);
        const total = document.getElementById('hud-daily-box');
        if (!on || !total) {
            if (el) el.remove();
            return null;
        }
        if (!el) {
            el = document.createElement('div');
            el.id = ROW_ID;
            el.className = 'hud-daily-money stroke-medium';
            el.innerHTML = '<span class="arzon-face">' + bot(18) + '</span><span class="daily-label">online:</span>' +
                '<span class="daily-val arzon-time"></span>';
        }
        if (total.nextElementSibling !== el) total.parentNode.insertBefore(el, total.nextSibling);
        return el;
    }

    // Touch the page only when something has changed: every change makes the browser repaint
    const known = new WeakMap();
    function put(node, key, value) {
        let last = known.get(node);
        if (!last) known.set(node, last = {});
        if (last[key] === value) return;
        last[key] = value;
        if (key === 'text') node.textContent = value;
        else node.style[key] = value;
    }

    // Digits of the HUD font are of different width ("1" is narrow). Each one gets its own cell,
    // otherwise the whole row would twitch every second.
    function putClock(node, text) {
        while (node.children.length > text.length) node.lastElementChild.remove();
        while (node.children.length < text.length) node.appendChild(document.createElement('i'));
        for (let i = 0; i < text.length; i++) {
            put(node.children[i], 'text', text[i]);
            put(node.children[i], 'width', text[i] === ':' ? '0.3em' : '0.68em');
        }
    }

    function paintState(el, n) {
        el.classList.toggle('arzon-afk', n.state === 'afk');
        el.classList.toggle('arzon-pause', n.state === 'pause');
        el.classList.toggle('arzon-sleep', n.state !== 'active');
    }

    // Two small repaints instead of an endless animation, which would keep the browser drawing every frame.
    // That is why the eco mode of the HUD leaves it alone
    function blink() {
        const el = st.view === 'hud' ? document.getElementById(ROW_ID) : banner;
        if (!el || st.away) return;
        el.classList.add('arzon-blink');
        window.clearTimeout(st.blink);
        st.blink = window.setTimeout(function () { el.classList.remove('arzon-blink'); }, BLINK);
    }

    function render() {
        if (!st.shown || st.away || !live()) return;
        const n = numbers();
        if (st.view === 'hud') {
            const row = placeRow(true);
            if (!row) return;
            paintState(row, n);
            putClock(row.querySelector('.arzon-time'), n.time);
            return;
        }
        paintState(banner, n);
        banner.classList.toggle('arzon-goal', n.goal >= 0);
        banner.classList.toggle('arzon-done', n.goal >= 100);
        banner.classList.toggle('arzon-long', n.time.length > 7);
        if (st.view === 'mini') {
            put(banner.querySelector('.arzon-mini-line .arzon-time'), 'text', n.time);
            put(banner.querySelector('.arzon-afk-time'), 'text', 'AFK ' + n.afk);
            put(banner.querySelector('.arzon-part'), 'width', Math.max(0, n.goal) + '%');
            return;
        }
        put(banner.querySelector('.arzon-full .arzon-time'), 'text', n.time);
        put(banner.querySelector('.arzon-note'), 'text', n.goal >= 0 ? n.goal + '% \u0446\u0435\u043b\u0438' : '\u0441\u0435\u0433\u043e\u0434\u043d\u044f');
        put(banner.querySelector('.arzon-tag b'), 'text', STATES[n.state]);
        put(banner.querySelector('.arzon-split'), 'text', '\u0430\u043a\u0442\u0438\u0432 ' + n.active + ' \u00b7 AFK ' + n.afk);
        put(banner.querySelector('.arzon-sum'), 'text', '\u043d\u0435\u0434\u0435\u043b\u044f ' + n.weekSum);
        put(banner.querySelector('.arzon-track i'), 'width', (n.goal >= 0 ? n.goal : n.share) + '%');
        const top = n.week.reduce(function (a, day) { return Math.max(a, day.value); }, 1);
        const bars = banner.querySelectorAll('.arzon-week i');
        for (let i = 0; i < bars.length; i++) {
            const day = n.week[i];
            put(bars[i], 'display', day ? 'block' : 'none');
            if (!day) continue;
            bars[i].classList.toggle('arzon-today', day.today);
            put(bars[i], 'height', Math.max(2, Math.round(day.value / top * CHART)) + 'px');
        }
    }

    // ------------------------------------------------------------------ place
    function getScale() { return Math.max(0.75, Math.min(1.5, (window.innerHeight || 1080) / 1080)); }

    // The hidden banner waits straight beyond the nearest edge of the screen
    function beyond(x, y, w, h, k) {
        const W = window.innerWidth, H = window.innerHeight, out = FRAME * k;
        return [[H - y - h, x, H + out], [y, x, -h - out], [x, -w - out, y], [W - x - w, W + out, y]]
            .sort(function (a, b) { return a[0] - b[0]; })[0].slice(1);
    }

    // The place is the top left corner in parts of the screen. Until it is chosen: on the right, under the HUD
    function place() {
        const s = (st.data && st.data.settings) || {}, k = getScale();
        const w = banner.offsetWidth * k, h = banner.offsetHeight * k;
        const own = s.bannerX >= 0 && s.bannerY >= 0;
        const x = Math.max(0, Math.min(window.innerWidth - w, own ? s.bannerX * window.innerWidth : window.innerWidth - w - 20));
        const y = Math.max(0, Math.min(window.innerHeight - h, own ? s.bannerY * window.innerHeight : window.innerHeight * 0.27));
        const at = st.away ? beyond(x, y, w, h, k) : [x, y];
        banner.classList.toggle('arzon-hint-below', y < 30 * k);
        banner.classList.toggle('arzon-hint-right', x + w / 2 > window.innerWidth / 2);
        put(banner, 'transform', 'translate(' + Math.round(at[0]) + 'px,' + Math.round(at[1]) + 'px) scale(' + k.toFixed(3) + ')');
    }

    // ------------------------------------------------------------------- what is on the screen
    function enabled() {
        const d = st.data;
        return !!(st.view && d && !d.passive && d.settings && d.settings.bannerEnabled && (d.online || st.edit));
    }
    function wanted() {
        if (!enabled()) return false;
        const hud = document.getElementById('my-custom-hud');
        return st.edit || !(hud && hud.style.display === 'none'); // the server may hide the HUD
    }

    function land() { banner.classList.remove('arzon-fly'); } // from now on it moves without a delay

    function sync() {
        const shown = wanted(), asRow = st.view === 'hud', on = shown && !asRow;
        const was = banner.classList.contains('arzon-show');
        const away = on && st.hide && !st.edit && !st.chat && !st.linger;
        const lands = on && was && st.away && !away;
        st.shown = shown;
        st.away = away;
        banner.classList.toggle('arzon-mini', st.view === 'mini');
        banner.classList.toggle('arzon-show', on);
        banner.classList.toggle('arzon-edit', on && st.edit);
        banner.classList.toggle('arzon-away', away);
        if (lands) {
            banner.classList.add('arzon-fly');
            window.clearTimeout(st.flight);
            st.flight = window.setTimeout(land, FLY_IN + 50);
        } else if (away || !on) land();
        placeRow(shown && asRow);
        render();
        if (on) place();

        const run = enabled() && !away; // hidden behind the edge there is nothing to count
        if (run && !st.timer) st.timer = window.setInterval(tick, 1000);
        else if (!run && st.timer) st.timer = window.clearInterval(st.timer) || 0;
    }

    function tick() {
        if (wanted() !== st.shown) sync(); else render();
        if (++st.ticks % 6 === 0) blink();
    }

    function applyTheme() {
        const t = THEMES[st.data && st.data.theme] || THEMES.amethyst;
        banner.style.setProperty('--acc', t[0]);
        banner.style.setProperty('--acc-rgb', t[1]);
    }

    // -------------------------------------------------------------------- API
    function uplink(name, data) {
        const b = window.__arzBridge;
        if (!b || typeof b.sendUplink !== 'function' || !b.currentSession) return false;
        return b.sendUplink({ session: b.currentSession, type: 'EVENT', name: name, data: data });
    }

    window.__arzOnline = {
        update: function (d) {
            if (!d || typeof d !== 'object') return;
            st.raw = d;
            st.data = fixed(d);
            st.at = Date.now();
            applyTheme();
            sync();
        },
        // { view: full | mini | hud, hide: wait behind the edge, edit: the menu is open on its tab, chat: the chat is open,
        //   fix: { pc, afk, week, days: { '24.12': seconds } } what to add to the numbers of the library }
        setState: function (s) {
            if (!s || typeof s !== 'object') return;
            const before = st.view;
            if (s.view === 'hud' || SIZE[s.view]) st.view = s.view;
            st.hide = !!s.hide;
            st.edit = !!s.edit;
            if (s.fix !== undefined) {
                st.fix = s.fix;
                st.data = fixed(st.raw);
            }
            if (!!s.chat !== st.chat) {
                st.chat = !!s.chat;
                st.linger = window.clearTimeout(st.linger) || 0;
                if (!st.chat) st.linger = window.setTimeout(function () { st.linger = 0; sync(); }, LINGER);
            }
            sync();
            // the window frame looks at the width of the banner
            if (st.view !== before && typeof window.setWidgetConfig === 'function') window.setWidgetConfig();
        },
        setPosition: function (x, y) {
            if (!st.data || !st.data.settings) return;
            st.data.settings.bannerX = x;
            st.data.settings.bannerY = y;
            land(); // it is being dragged
            sync();
        },
        // The same numbers for the menu, if it could not read them from the code of update().
        // In ASCII pieces: the script does not see packets longer than 4096 bytes.
        echo: function () {
            const b = window.__arzBridge;
            if (!st.raw || !b || !b.currentSession || typeof b.sendUplink !== 'function') return;
            const text = JSON.stringify({ age: Math.round((Date.now() - st.at) / 1000), data: st.raw })
                .replace(/[\u007f-\uffff]/g, function (c) { return '\\u' + ('000' + c.charCodeAt(0).toString(16)).slice(-4); });
            const n = Math.ceil(text.length / 1500);
            st.echoId++;
            for (let i = 0; i < n; i++) {
                b.sendUplink({ session: b.currentSession, type: 'EVENT', name: 'set_cef_mode', data: {
                    key: 'online', id: st.echoId, i: i + 1, n: n, text: text.slice(i * 1500, (i + 1) * 1500) } });
            }
        },
        getData: function () { return st.data; },
        live: live,
        action: function (name, payload) { return uplink('online_action', Object.assign({ action: String(name) }, payload || {})); },
        syncTime: function () { return false; }
    };

    window.__arzOnlineDispose = function () {
        window.clearInterval(st.timer);
        window.clearTimeout(st.linger);
        window.clearTimeout(st.flight);
        window.clearTimeout(st.blink);
        window.removeEventListener('resize', sync);
        [BANNER_ID, ROW_ID, STYLE_ID].forEach(function (id) {
            const el = document.getElementById(id);
            if (el) el.remove();
        });
        delete window.__arzOnline;
        delete window.__arzOnlineDispose;
    };

    injectStyles();
    const banner = createBanner();
    window.addEventListener('resize', sync);
    uplink('online_action', { action: 'hello' }); // ask Lua for fresh numbers
    console.log('[Arizona HUD] Online banner loaded.');
})();
