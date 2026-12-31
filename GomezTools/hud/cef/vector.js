// GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
// ============================================================================
// GomezTools: smooth frames and sharp drawing of the HUD. Goes to the page together with hud.js, before it.
// Plain ASCII on purpose, like the other files of the page.
//
// The slanted plates used to be ordinary blocks with a border of one pixel and a CSS slant. On a slanted
// side such a border goes in steps. Now plates() draws every plate itself: an SVG outline with a slant of
// exactly 1 to 5, straight sides sit exactly on pixels.
//
// One line is not enough, however smooth it is: the browser mixes its edge by numbers, not by light, so
// a bright line on a dark background still shows a step every five pixels, even from afar. Four lines
// on top of each other, the wider the fainter, give an edge that fades evenly. Their widths and strengths
// (LINES) were fitted so that the brightness along the edge stays the same: steps are 4-5 times weaker than
// with one line of the same weight. Wider lines hide them even better, but the frame gets heavy.
// Weapon pictures and the logo of the server are not touched: hud.js takes them from the game as before.
// No such file, or it has failed: the HUD works the old way.
// ============================================================================
(function () {
    'use strict';
    try {
    const TILT = 0.2;   // slant: one pixel to the side for every five down
    const CORE = 1;     // the middle of the line in screen pixels, grows together with the HUD
    const LINES = [[1.9, 0.2], [1.25, 0.21], [0.6, 0.33], [0, 0.5]]; // how much wider than the middle, strength
    const BASE = 0.67;  // hud.js makes the HUD this much smaller

    // Plates by preset: 2 Cyber, 3 Winter. Classic has no slanted sides, its frames are drawn by CSS.
    // q: rounding, fill: colour, place, colour, place..., line, top: upper edge, shade: shadow
    const ICE = ['#426477', 0, '#183448', 0.35, '#101e32', 0.78, '#233646', 1];
    const PLATES = {
        2: {
            '.hud-stats-text':  { q: 5, fill: ['#141a26cc', 0, '#0a0e16cc', 1], line: '#28c4de', top: '#7eebf9', shade: '0 3px 6px #0009' },
            '.hud-mult-badge':  { q: 5, fill: ['#181d28', 0, '#0d1017', 1], line: '#ffca28', top: '#ffe48a', shade: '0 0 7px #ffca2859' },
            '.hud-weapon-box':  { q: 7, fill: ['#151a26f2', 0, '#080a0ffa', 1], line: '#23bed7', top: '#8aeefb', shade: '0 5px 10px #000b' },
            '.hud-daily-money': { q: 4, fill: ['#131924e6', 0, '#0a0d14e6', 1], line: '#23adc5', top: '#6cdeee', shade: '0 2px 5px #0009' },
            '.bar-wrapper':     { q: 2.6, line: '#657283', top: '#8f9bab', shade: '0 2px 3px #0008' },
            '.gt-fx-icon':      { q: 3.4, line: '#657283', top: '#8f9bab', shade: '0 2px 3px #0008' }
        },
        3: {
            '.hud-stats-text':  { q: 5, fill: ICE, line: '#aed8e8', top: '#f0fdff', shade: '0 2px 5px #07122188' },
            '.hud-mult-badge':  { q: 5, fill: ICE, line: '#aed8e8', top: '#f0fdff', shade: '0 2px 5px #07122188' },
            '.hud-weapon-box':  { q: 7, fill: ICE, line: '#aed8e8', top: '#f0fdff', shade: '0 3px 6px #07122199' },
            '.hud-daily-money': { q: 4, fill: ICE, line: '#aed8e8', top: '#f0fdff', shade: '0 2px 4px #07122188' },
            '.bar-wrapper':     { q: 2.6, line: '#9fc5d8', top: '#c2e0ed', shade: '0 2px 3px #07122180' },
            '.gt-fx-icon':      { q: 3.4, line: '#9fc5d8', top: '#c2e0ed', shade: '0 2px 3px #07122180' }
        }
    };
    const NS = 'http://www.w3.org/2000/svg';
    const num = v => +v.toFixed(3);

    // The outline in screen pixels. x0,y0 and x1,y1 are the corners of the rectangle before the slant
    function outline(x0, y0, x1, y1, q) {
        const s = TILT * (y1 - y0) / 2, c = [[x0 + s, y0], [x1 + s, y0], [x1 - s, y1], [x0 - s, y1]];
        q = Math.min(q, (y1 - y0) / 2, (x1 - x0) / 2);
        const near = (p, n) => {
            const l = Math.hypot(n[0] - p[0], n[1] - p[1]) || 1;
            return num(p[0] + (n[0] - p[0]) * q / l) + ' ' + num(p[1] + (n[1] - p[1]) * q / l);
        };
        return c.map((p, i) => (i ? 'L' : 'M') + near(p, c[(i + 3) % 4]) + 'Q' + num(p[0]) + ' ' + num(p[1]) + ' ' + near(p, c[(i + 1) % 4])).join('') + 'Z';
    }

    const alpha = color => color.length > 7 ? num(parseInt(color.slice(7), 16) / 255) : 1;
    function stops(fill) {
        let text = '';
        for (let i = 0; i < fill.length; i += 2) text += `<stop offset="${fill[i + 1]}" stop-color="${fill[i].slice(0, 7)}" stop-opacity="${alpha(fill[i])}"/>`;
        return text;
    }

    // root: the HUD itself. look() answers { on, style }. Gives back draw() and stop().
    function plates(root, look) {
        const items = new Map(); // element -> { svg, id, key }
        let count = 0, frame = 0;
        const later = () => { if (!frame) frame = window.requestAnimationFrame(() => { frame = 0; draw(); }); };
        // A plate or the whole HUD has changed its size (the online row was added): draw again. Idle otherwise.
        const watch = typeof ResizeObserver === 'function' ? new ResizeObserver(later) : null;

        function take(el) {
            let item = items.get(el);
            if (!item) {
                const svg = document.createElementNS(NS, 'svg');
                svg.setAttribute('class', 'gt-plate');
                svg.setAttribute('aria-hidden', 'true');
                items.set(el, item = { svg, id: 'gt-plate-' + (++count), key: '' });
                if (watch) watch.observe(el);
            }
            return item;
        }

        function paint(el, item, p, m, dpr, style) {
            const box = el.getBoundingClientRect(), left = box.left * dpr, top = box.top * dpr;
            const x0 = Math.round(left) - left, y0 = Math.round(top) - top; // up to a whole pixel of the screen
            const w = Math.round(box.right * dpr) - Math.round(left), h = Math.round(box.bottom * dpr) - Math.round(top);
            const key = [style, num(m), num(x0), num(y0), w, h].join();
            if (key === item.key) return;
            item.key = key;
            const core = Math.max(CORE * m / BASE, 0.8), half = Math.max(1, Math.round(core)) / 2; // the middle is in the middle of a pixel
            const y1 = y0 + half, y2 = y0 + h - half, d = outline(x0 + half, y1, x0 + w - half, y2, p.q * m / BASE);
            // after url(#...) goes a spare colour: if the browser does not find the gradient, the plate is still there
            item.svg.innerHTML = `<defs><linearGradient id="${item.id}l" gradientUnits="userSpaceOnUse" x1="0" y1="${num(y1)}" x2="0" y2="${num(y2)}">`
                + `<stop offset="0" stop-color="${p.top}"/><stop offset="${num(Math.min(0.5, 5 * m / BASE / Math.max(y2 - y1, 1)))}" stop-color="${p.line}"/><stop offset="1" stop-color="${p.line}"/></linearGradient>`
                + (p.fill ? `<linearGradient id="${item.id}f" x1="0.1" y1="0" x2="0.75" y2="1">${stops(p.fill)}</linearGradient>` : '') + '</defs>'
                + `<g transform="scale(${1 / m})">` + (p.fill ? `<path d="${d}" fill="url(#${item.id}f) ${p.fill[2].slice(0, 7)}"/>` : '')
                + `<g fill="none" stroke="url(#${item.id}l) ${p.line}">` + LINES.map(l => `<path d="${d}" stroke-width="${num(core + l[0])}" stroke-opacity="${l[1]}"/>`).join('') + '</g></g>';
            // the place is counted from inside the border, the outline from outside of it: blocks keep a transparent border
            item.svg.style.left = -el.clientLeft + 'px';
            item.svg.style.top = -el.clientTop + 'px';
            item.svg.style.filter = `drop-shadow(${p.shade.replace(/(-?[\d.]+)px/g, (_, v) => num(v / BASE) + 'px')})`;
        }

        function draw() {
            const now = look(), set = now.on ? PLATES[now.style] : null;
            const width = root.offsetWidth;
            if (!width) return; // the HUD is hidden, ResizeObserver will call again
            const dpr = window.devicePixelRatio || 1;
            const m = root.getBoundingClientRect().width / width * dpr; // screen pixels in one unit of the HUD
            const seen = new Set();
            if (set) Object.keys(set).forEach(sel => root.querySelectorAll(sel).forEach(el => {
                seen.add(el);
                const item = take(el);
                if (!el.offsetWidth || el.offsetHeight < 4) { if (item.svg.parentNode) item.svg.remove(); return; }
                if (item.svg.parentNode !== el) el.insertBefore(item.svg, el.firstChild);
                paint(el, item, set[sel], m, dpr, now.style);
            }));
            items.forEach((item, el) => { // another preset, switched off, or the element is gone
                if (seen.has(el)) return;
                item.svg.remove();
                if (watch) watch.unobserve(el);
                items.delete(el);
            });
        }

        if (watch) watch.observe(root);
        window.addEventListener('resize', later);
        return {
            draw,
            stop() {
                if (watch) watch.disconnect();
                window.removeEventListener('resize', later);
                window.cancelAnimationFrame(frame);
                items.forEach(item => item.svg.remove());
                items.clear();
            }
        };
    }

    // Small icons instead of emoji: those look different in every Windows
    const icon = (cls, inner) => `<svg class="gt-ico${cls}" viewBox="0 0 24 24" aria-hidden="true">${inner}</svg>`;
    const icons = {
        coin: icon(' gt-coin', '<circle cx="12" cy="12" r="10.5"/><path d="M15.8 8.2C15 7 13.7 6.5 12 6.5c-2.2 0-3.7 1.1-3.7 2.7 0 3.9 7.6 1.7 7.6 5.6 0 1.7-1.6 2.8-3.9 2.8-1.9 0-3.3-.7-4-2M12 4.3v15.4"/>'),
        car: icon('', '<path d="M5.2 10.5 7 5.8A2.7 2.7 0 0 1 9.5 4h5A2.7 2.7 0 0 1 17 5.8l1.8 4.7A3 3 0 0 1 21 13.4V19a1.5 1.5 0 0 1-1.5 1.5h-1A1.5 1.5 0 0 1 17 19v-1H7v1a1.5 1.5 0 0 1-1.5 1.5h-1A1.5 1.5 0 0 1 3 19v-5.6a3 3 0 0 1 2.2-2.9zM8 10.3h8l-1.2-3.5a.8.8 0 0 0-.8-.5h-4a.8.8 0 0 0-.8.5zM6.8 15.8a1.4 1.4 0 1 0 0-2.8 1.4 1.4 0 0 0 0 2.8zM17.2 15.8a1.4 1.4 0 1 0 0-2.8 1.4 1.4 0 0 0 0 2.8z"/>'),
        fuel: icon('', '<path d="M5 3h8a2 2 0 0 1 2 2v7h.5a2.5 2.5 0 0 1 2.5 2.5V17a1 1 0 0 0 2 0v-6.5l-2.7-2.7 1.4-1.4 3 3a1 1 0 0 1 .3.7V17a3 3 0 0 1-6 0v-2.5a.5.5 0 0 0-.5-.5H15v7H3V5a2 2 0 0 1 2-2zM5.5 5.5v5h7v-5z"/>')
    };
    const FLAKE = 'data:image/svg+xml,' + encodeURIComponent('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24"><path d="M12 1.5v21M2.9 6.75l18.2 10.5M2.9 17.25l18.2-10.5M9 3.5l3 2.8 3-2.8M9 20.5l3-2.8 3 2.8M3 10.3l3.9-1.2-.9-4M21 13.7l-3.9 1.2.9 4M21 10.3l-3.9-1.2.9-4M3 13.7l3.9 1.2-.9 4" fill="none" stroke="#b8eaff" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"/></svg>');

    // --gt-size: the size, 1 is the usual one. will-change is only about opacity: with transform the browser drew
    // the HUD larger and squeezed the ready picture, that made it blurry. A layer of its own is still needed,
    // otherwise every change of a number would repaint the page of the server.
    const V = 'body.gt-vector #my-custom-hud#my-custom-hud', W = V + '.hud-style-2', S = 'body.gt-vector #my-custom-speedo#my-custom-speedo#my-custom-speedo';
    const css = `
        .gt-ico { display: none; }
        body.gt-vector .gt-ico { display: inline-block; width: 1em; height: 1em; fill: currentColor; }
        ${V} .gt-old, ${S} .gt-old { display: none; }

        ${V} {
            will-change: opacity; backface-visibility: visible; text-rendering: geometricPrecision;
            transform: scale(calc(${BASE} * var(--gt-size, 1)));
            animation: gtHudIn 0.4s cubic-bezier(0.2, 0.8, 0.2, 1) backwards;
        }
        @keyframes gtHudIn { from { opacity: 0; } }
        ${S} {
            will-change: opacity; backface-visibility: visible; text-rendering: geometricPrecision;
            transform: scale(calc(0.8 * var(--gt-size, 1))) !important;
        }
        ${S}.speedo-hidden { transform: translateY(16px) scale(calc(0.76 * var(--gt-size, 1))) !important; }

        /* slanted plates are drawn by plates(), only the sizes of the old ones are left */
        ${V} .gt-plate { position: absolute; left: 0; top: 0; width: 1px; height: 1px; overflow: visible; pointer-events: none; z-index: 0; }
        ${W} .hud-stats-text, ${W} .hud-mult-badge, ${W} .hud-weapon-box, ${W} .hud-daily-money {
            position: relative; transform: none; background: none !important; border-color: transparent !important;
            box-shadow: none !important; overflow: visible;
        }
        ${W} .hud-stats-text > div, ${W} .hud-weapon-box > img, ${W} .hud-daily-money > span { position: relative; z-index: 1; }
        ${W} .hud-mult-badge { z-index: 0; }
        ${W} .hud-mult-badge > .gt-plate { z-index: -1; } /* its text has no block of its own, the plate must lie under it */
        ${W} .hud-stat-row, ${W} .hud-daily-money span { transform: none; }
        ${W} .hud-stat-row:nth-of-type(1) { transform: translateX(2.2px); }
        ${W} .hud-stat-row:nth-of-type(2) { transform: translateX(-2.2px); }
        ${W} .hud-weapon-box > .ammo-text { transform: translateX(-8px); }

        /* the weapon picture: same place and size, only the plate under it does not slant it any more */
        ${W} .hud-weapon-box img { transform: translate(3px, 1px); }
        ${W} .hud-weapon-box.avatar-breathe img { animation-name: avatarBreatheAnim; }
        ${W} .weapon-pop { animation-name: weaponPopIn !important; }
        ${W} .weapon-shoot { animation-name: weaponShootRecoil !important; }

        ${V} .hud-top { width: auto; } /* with X2 the row is longer: grows to the left instead of running into the number */
        ${V} .hud-brand-group { flex: none; }

        ${W} .bar-wrapper { transform: none; }
        ${W} .bar-wrapper.bar-hidden { transform: translateY(-6px) scaleY(0.3) !important; }
        ${W} .bar-container { top: 1px; left: 1px; right: 1px; bottom: 1px; border: 0; border-radius: 3px; box-shadow: none; transform: skewX(-11.31deg); }
        ${V} .bar-wrapper > .gt-plate { z-index: 2; }
        body.gt-vector:not(.arz-eco) #my-custom-hud#my-custom-hud.hud-style-2 .low-hp-heartbeat .bar-container { animation-name: gtBeat !important; }
        @keyframes gtBeat { /* hpHeartbeat, but the slant stays */
            0%, 40%, 100% { box-shadow: 0 0 0 rgba(253, 0, 0, 0); transform: skewX(-11.31deg); }
            20%, 60% { box-shadow: 0 0 13px rgba(253, 0, 0, 0.9); transform: skewX(-11.31deg) scale(1.03); }
        }

        /* numbers: the outline goes around a letter, not over it, small digits used to be eaten by it */
        ${V} .stroke-medium, ${V} .stroke-heavy { -webkit-text-stroke: 0; }
        ${V} .bar-text {
            font-size: 15.5px; letter-spacing: 0.6px; color: #fff; transform: translateY(-50%);
            text-shadow: 1.5px 0 #000a, -1.5px 0 #000a, 0 1.5px #000a, 0 -1.5px #000a, 1.1px 1.1px #000a, -1.1px 1.1px #000a, 1.1px -1.1px #000a, -1.1px -1.1px #000a;
        }

        ${V} .hud-daily-money { line-height: 1.25; }
        ${W} .hud-daily-money { padding: 4px 10px 2px; } /* letters of this font sit a bit above the middle */
        ${V} .daily-label { display: inline-flex; align-items: center; }
        ${V} .hud-stars-area.stars-hidden { display: none; }
        ${V} #hud-green-zone { margin: 7px 5px 0 0; }
        body.gt-vector .gt-coin { width: 1.15em; height: 1.15em; margin-right: 0.35em; fill: none; stroke: #2fd06b; stroke-width: 2.2; stroke-linecap: round; }
        ${S} .speedo-stat-icon { color: #8fb6cf; display: inline-flex; font-size: 16px; }
        ${S}.speedo-compact .speedo-stat-icon { font-size: 12px !important; }
        ${S} .speedo-warning .speedo-stat-icon { color: #ff7b78; }
        ${V}.arz-winter .hud-server-name .title::before {
            content: ''; display: inline-block; width: 0.9em; height: 0.9em; vertical-align: -0.08em; background: no-repeat center/contain url("${FLAKE}");
        }
    `;
    window.__gtVector = { plates, icons, css };
    } catch (e) {
        window.__gtVector = null;
        console.error('[GomezTools] vector.js:', e);
    }
})();
