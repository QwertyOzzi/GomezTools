// GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
// ============================================================================
// GomezTools: elixirs and the like, how long they still work. Small bars to the left of the weapon.
// The server tells the game's own HUD about them, we listen to the same events (FROM). An elixir comes as
// { icon, currentTime, maxTime }, golden caviar as { seconds, total }, nothing or {} means it is over.
// Of most elixirs the server does not tell the HUD at all: those come from Lua, hud\elixir.lua, see own().
// Goes to the page before hud.js, like vector.js; hud.js calls take() for every event and mount() once.
// Plain ASCII on purpose, like everything that goes to the page.
// ============================================================================
(function () {
    'use strict';

    const FROM = {
        'event.arizonahud.playerPotionInfo': 'potion', 'event.hudViceCity.updatePotionInfo': 'potionVC',
        'event.arizonahud.playerThermoInfo': 'thermo', 'event.hudViceCity.updateThermoInfo': 'thermoVC',
        'event.arizonahud.setGoldenCaviar': 'caviar'
    };
    const ROWS = [['potion', 'potionVC', 'own'], ['thermo', 'thermoVC'], ['caviar']]; // one bar each, from top to bottom
    const LOW = 30;     // seconds: the icon starts to blink
    const LIVE = 3000;  // ms: numbers come more often than this, so the server counts by itself

    // Its own drawing where the font of the game has none
    const svg = inner => '<svg viewBox="0 0 24 24" aria-hidden="true">' + inner + '</svg>';
    const FLASK = svg('<path d="M8.5 2h7v2.2h-1.2v4.6l5 8.9A2.9 2.9 0 0 1 16.8 22H7.2a2.9 2.9 0 0 1-2.5-4.3l5-8.9V4.2H8.5z"/>');
    const ROE = svg('<circle cx="8" cy="9.5" r="2.9"/><circle cx="14" cy="8" r="2.9"/><circle cx="17.5" cy="11" r="2.2"/><path d="M2.5 13h19a9.5 8.5 0 0 1-19 0z"/>');

    const H = '#my-custom-hud#my-custom-hud', X = H + '.hud-style-2';
    const css = `
        ${H} .gt-fx { display: flex; flex-direction: column; justify-content: center; align-items: flex-end; gap: 8px; flex: none; }
        ${H} .gt-fx:empty, ${H}.gt-nofx .gt-fx { display: none; }
        ${H} .gt-fx-row { display: flex; align-items: center; height: 28px; animation: gtFxIn 0.3s ease-out backwards; }
        @keyframes gtFxIn { from { opacity: 0; transform: translateX(14px); } }
        ${H} .gt-fx-potion { --fx: #a43bf5; --fx2: #a43bf5; }
        ${H} .gt-fx-thermo { --fx: #f0442e; --fx2: #f0442e; }
        ${H} .gt-fx-caviar { --fx: #e39a00; --fx2: #e39a00; }
        ${X} .gt-fx-potion { --fx: #7a2be0; --fx2: #d07bff; }
        ${X} .gt-fx-thermo { --fx: #e0321f; --fx2: #ff8a5c; }
        ${X} .gt-fx-caviar { --fx: #d98200; --fx2: #ffd257; }
        ${X}.arz-winter .gt-fx-potion { --fx: #6a55ad; --fx2: #cdbcff; }
        ${X}.arz-winter .gt-fx-thermo { --fx: #a8584f; --fx2: #ffc3b0; }
        ${X}.arz-winter .gt-fx-caviar { --fx: #a57a3a; --fx2: #ffe3a5; }
        ${H} .gt-fx-icon {
            width: 28px; height: 28px; box-sizing: border-box; flex: none; margin-right: -5px; position: relative; z-index: 4;
            display: flex; align-items: center; justify-content: center; border: 3.5px solid #000; border-radius: 9px;
            background: var(--fx); color: #fff; font-size: 15px; line-height: 1;
        }
        ${H} .gt-fx .gt-fx-icon i { font: normal 400 15px/1 icon !important; } /* the HUD gives its own font to everything inside */
        ${H} .gt-fx-icon svg { width: 16px; height: 16px; fill: currentColor; display: block; }
        /* slanted: the colour lies on a plate of its own, the letter stays straight. The frame is drawn by vector.js */
        ${X} .gt-fx-icon { border: 0; background: none; margin-right: -4px; }
        ${X} .gt-fx-icon::before {
            content: ''; position: absolute; left: 1px; top: 1px; right: 1px; bottom: 1px; z-index: -1;
            background: linear-gradient(160deg, var(--fx2), var(--fx) 65%); border-radius: 4px; transform: skewX(-11.31deg);
        }
        body:not(.gt-vector) ${X} .gt-fx-icon::before { box-shadow: 0 0 0 1.5px #657283; }
        ${H} .gt-fx .bar-wrapper { width: 80px; margin: 0; flex: none; }
        ${H} .gt-fx .bar-container::after { display: none; }
        ${H} .gt-fx .bar-fill { background: linear-gradient(90deg, var(--fx), var(--fx2)); transition: none; }
        ${H} .gt-fx .bar-text { left: 3px; width: auto; font-variant-numeric: tabular-nums; }
        ${H} .gt-fx-low .bar-text { color: #ffc2b8; }
        ${H} .gt-fx-blink .gt-fx-icon { filter: brightness(1.7); }
    `;

    // What works now. Kept on the page: after /gomez rehud the bars are back at once.
    const now = window.__gtFx = window.__gtFx || {}; // name -> { icon, left, total, at, live }
    const rows = new Map(); // name -> its elements
    let box = null, changed = null, timer = 0, example = null;

    function take(event, value) {
        const name = FROM[event];
        if (!name) return false;
        const v = value && typeof value === 'object' ? value : {}, at = Date.now(), old = now[name];
        const left = Math.floor(Number(v.currentTime !== undefined ? v.currentTime : v.seconds)), total = Number(v.maxTime || v.total);
        if (!(left > 0)) delete now[name];
        else {
            const icon = /^[\w-]{1,40}$/.test(v.icon) ? String(v.icon) : '', same = !!old && old.icon === icon;
            now[name] = {
                icon: icon, left: left, at: at, total: total >= left ? total : Math.max(left, same ? old.total : 0),
                live: same && at - old.at < LIVE && (old.live || left < old.left)
            };
        }
        draw();
        return true;
    }

    // From Lua: { icon, till: when it ends, in seconds since 1970, total } or null
    function own(e) {
        const at = Date.now(), rest = e ? e.till - at / 1000 : 0;
        if (rest > 0) now.own = { icon: /^[\w-]{1,40}$/.test(e.icon) ? e.icon : '', left: rest, at: at, total: Math.max(e.total, rest), live: false };
        else delete now.own;
        draw();
    }

    // The server counts every second: show its number as it is. It has told only once or fell silent: count ourselves.
    function left(e) {
        const gone = Date.now() - e.at - (e.live ? LIVE : 0);
        return Math.max(0, Math.ceil(e.left - Math.max(gone, 0) / 1000));
    }

    const two = n => (n < 10 ? '0' : '') + n;
    const time = s => (s >= 3600 ? Math.floor(s / 3600) + ':' + two(Math.floor(s / 60) % 60) : Math.floor(s / 60)) + ':' + two(s % 60);

    function create(name, icon) {
        const el = document.createElement('div');
        el.className = 'gt-fx-row gt-fx-' + name;
        el.innerHTML = '<div class="gt-fx-icon"></div><div class="bar-wrapper"><div class="bar-container"><div class="bar-fill"></div></div><div class="bar-text stroke-medium"></div></div>';
        const row = { el: el, icon: icon, fill: el.querySelector('.bar-fill'), text: el.querySelector('.bar-text'), width: -1, said: '' };
        const place = el.querySelector('.gt-fx-icon'), i = document.createElement('i');
        box.appendChild(el);
        if (name !== 'caviar' && icon) { // a letter of the game's own font
            i.className = 'icon-potion-' + icon;
            place.appendChild(i);
            const letter = window.getComputedStyle(i, '::before').content;
            if (letter && letter !== 'none' && letter !== 'normal') {
                const own = () => { if (i.parentNode) i.outerHTML = FLASK; };
                try { document.fonts.load('15px icon', letter.replace(/["']/g, '')).then(found => { if (!found.length) own(); }, own); } catch (e) { own(); }
                return row;
            }
            i.remove();
        }
        place.innerHTML = name === 'caviar' ? ROE : FLASK;
        return row;
    }

    function draw() {
        window.clearTimeout(timer);
        timer = 0;
        if (!box) return;
        let moved = false, ticking = false;
        ROWS.forEach(names => {
            const name = names[0];
            let e = null, s = 0;
            names.forEach(n => {
                if (e || !now[n]) return;
                s = left(now[n]);
                if (s > 0) e = now[n]; else delete now[n];
            });
            if (!e && example && example[name] && Date.now() < example.until) { e = example[name]; s = left(e); }
            let row = rows.get(name);
            if (row && (!e || row.icon !== e.icon)) { row.el.remove(); rows.delete(name); row = null; moved = true; }
            if (!e) return;
            ticking = true;
            if (!row) { row = create(name, e.icon); rows.set(name, row); moved = true; }
            const text = time(s), width = Math.round(Math.min(s / e.total, 1) * 80); // whole pixels: no repaint without need
            if (row.said !== text) row.text.textContent = row.said = text;
            if (row.width !== width) { row.width = width; row.fill.style.width = width / 0.8 + '%'; }
            row.el.classList.toggle('gt-fx-low', s <= LOW);
            row.el.classList.toggle('gt-fx-blink', s <= LOW && s % 2 === 1);
        });
        if (moved) {
            ROWS.forEach(names => { const row = rows.get(names[0]); if (row && box.lastChild !== row.el) box.appendChild(row.el); });
            if (changed) changed();
        }
        if (ticking) timer = window.setTimeout(draw, 1000 - Date.now() % 1000 + 5);
    }

    // The button in the menu: what it looks like, for a few seconds. What really works stays as it is.
    function show() {
        const at = Date.now();
        example = {
            until: at + 8000, potion: { icon: 'pickaxe', left: 3440, total: 3600, at: at },
            thermo: { icon: 'shield', left: 312, total: 600, at: at }, caviar: { icon: '', left: 34, total: 120, at: at }
        };
        draw();
    }

    function stop() {
        window.clearTimeout(timer);
        rows.clear();
        if (box) box.remove();
        box = changed = null;
    }

    // hud: the HUD itself, redraw: called when a bar has come or gone, the slanted frames are drawn anew then
    function mount(hud, redraw) {
        stop();
        const middle = hud.querySelector('.hud-middle');
        if (!middle) return;
        const style = document.createElement('style');
        style.textContent = css;
        hud.appendChild(style);
        box = document.createElement('div');
        box.className = 'gt-fx';
        changed = redraw;
        middle.insertBefore(box, middle.firstChild);
        draw();
    }

    if (window.__gtEffects) window.__gtEffects.stop();
    window.__gtEffects = { take: take, own: own, mount: mount, stop: stop, show: show };
})();
