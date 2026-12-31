// GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
// ============================================================================
// GomezTools: the dialog window of the game's own page. Lua side: core\window.lua.
//   - puts on it the look that Lua has chosen (one <style>, nothing is drawn by scripts)
//   - tells Lua where the window is: snow and leaves are drawn by the game around it, not by the browser
//   - the drawer that slides out from under the left side of one window, "Vehicle menu": quick settings of the car
// Everything lives on a lease: Lua prolongs it every few seconds. No Lua, no messages and no foreign look on the page.
// Messages go to Lua as cef.SendMessage('GTW|...') and are stopped there, the server never sees them.
// Plain ASCII on purpose: all words come from Lua.
// ============================================================================
(function () {
    'use strict';

    const LEASE = 30000, SIGN = 'GTW|';
    const old = window.__gtWindow;
    if (old) old.stop();

    let data = { rev: '', css: '', panel: null };
    let till = Date.now() + LEASE, asleep = false;
    let style = null, holder = null, dialog = null, drawer = null, drawn = '', last = '', frame = 0;

    function tell(text) {
        if (Date.now() > till) return;
        try { window.cef.SendMessage(SIGN + text, 0); } catch (e) { /* the page is closing */ }
    }

    // One pixel of the game's own layout, the same formula as in its stylesheet: every size in the window grows with it
    const BASE = '.dialog{--u:calc(var(--global-scale)*.05vw + var(--global-scale)*var(--global-scale)*.04px)}' +
        '.gtd{position:absolute;right:100%;bottom:calc(10*var(--u));min-height:calc(100% - 20*var(--u));max-height:calc(1000*var(--u));width:calc(206*var(--u));display:flex;overflow:hidden;pointer-events:none;text-shadow:none;' +
            'font-family:HeadingNowMedium,sans-serif;text-transform:uppercase;color:#fff;line-height:1}' +
        '.gtd *{box-sizing:border-box}' +
        '.gtd-card{flex:1;display:flex;pointer-events:auto;border-radius:calc(9*var(--u)) 0 0 calc(9*var(--u));background:var(--gt-back,linear-gradient(104deg,#000205f2,#111111f2));' +
            'box-shadow:inset 0 0 0 1px var(--gt-edge,#ffffff1a);transition:transform .22s cubic-bezier(.3,.8,.3,1);position:relative}' +
        '.gtd-card::after{content:"";position:absolute;top:0;right:0;bottom:0;width:calc(12*var(--u));background:linear-gradient(90deg,#0000,#0008);pointer-events:none}' +
        /* folded: only the tab is seen, it is never taller than the window. The height goes after the drawer has slid in */
        '.gtd--shut{max-height:calc(100% - 20*var(--u));transition:max-height 0s .22s}' +
        '.gtd--shut .gtd-card{transform:translateX(calc(100% - 20*var(--u)))}' +
        '.gtd-tab{width:calc(20*var(--u));flex:none;display:flex;flex-direction:column;align-items:center;justify-content:center;gap:calc(8*var(--u));color:#ffffff99}' +
        '.gtd-tab:hover{color:#fff}' +
        '.gtd-tab svg{width:calc(9*var(--u));height:calc(14*var(--u));transition:transform .22s}' +
        '.gtd--shut .gtd-tab svg{transform:rotate(180deg)}' +
        '.gtd-dot{width:calc(6*var(--u));height:calc(6*var(--u));border-radius:50%;background:#ffffff40}' +
        '.gtd--on .gtd-dot{background:var(--gt-accent,#fff600)}' +
        '.gtd-body{flex:1;min-width:0;display:flex;flex-direction:column;padding:calc(10*var(--u)) calc(14*var(--u)) calc(10*var(--u)) 0}' +
        '.gtd--shut .gtd-body{visibility:hidden;transition:visibility 0s .2s}' +
        '.gtd-head{display:flex;align-items:center;justify-content:space-between;height:calc(18*var(--u));margin-bottom:calc(6*var(--u));font-family:HeadingNowBold,sans-serif;font-size:calc(13*var(--u))}' +
        '.gtd-switch{width:calc(28*var(--u));height:calc(15*var(--u));border-radius:calc(8*var(--u));background:#ffffff26;position:relative;flex:none}' +
        '.gtd-switch::after{content:"";position:absolute;top:calc(2*var(--u));left:calc(2*var(--u));width:calc(11*var(--u));height:calc(11*var(--u));border-radius:50%;background:#ffffffb3;transition:transform .15s}' +
        '.gtd--on .gtd-switch{background:var(--gt-accent,#fff600)}' +
        '.gtd--on .gtd-switch::after{transform:translateX(calc(13*var(--u)));background:var(--gt-on,#000)}' +
        '.gtd-row{margin-bottom:calc(6*var(--u))}' +
        '.gtd-row--none{opacity:.45}' +
        '.gtd-name{display:flex;justify-content:space-between;font-size:calc(10*var(--u));letter-spacing:.045em;color:#ffffff99;margin-bottom:calc(4*var(--u))}' +
        '.gtd-pick{display:flex;align-items:center;height:calc(22*var(--u));border-radius:calc(5*var(--u));background:var(--gt-item,#ffffff12);box-shadow:inset 0 0 0 1px var(--gt-line,#ffffff1a)}' +
        '.gtd-pick--set{box-shadow:inset 0 0 0 1px var(--gt-accent,#fff600)}' +
        '.gtd-step{width:calc(22*var(--u));height:100%;display:flex;align-items:center;justify-content:center;flex:none;color:#ffffff80}' +
        '.gtd-step:hover{color:#fff}' +
        '.gtd-step svg{width:calc(6*var(--u));height:calc(10*var(--u))}' +
        '.gtd-value{flex:1;min-width:0;text-align:center;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;font-size:calc(11*var(--u));line-height:calc(22*var(--u));color:#ffffff99}' +
        '.gtd-pick--set .gtd-value{color:#fff}' +
        '.gtd-go{margin-top:auto;height:calc(26*var(--u));border-radius:calc(6*var(--u));display:flex;align-items:center;justify-content:center;font-family:HeadingNowBold,sans-serif;font-size:calc(11*var(--u));' +
            'background:var(--gt-main,#fff600);color:var(--gt-on,#000);transition:transform .1s;flex:none}' +
        '.gtd-go:hover{transform:translateY(-4%)}.gtd-go:active{transform:translateY(4%)}' +
        '.gtd-go--off{background:#ffffff1a;color:#ffffff59;pointer-events:none}' +
        /* a low window, three rows or so: the same drawer, packed closer */
        '.gtd--tight .gtd-body{padding-top:calc(7*var(--u));padding-bottom:calc(7*var(--u))}' +
        '.gtd--tight .gtd-head{margin-bottom:calc(3*var(--u))}' +
        '.gtd--tight .gtd-row{margin-bottom:calc(4*var(--u))}' +
        '.gtd--tight .gtd-name{margin-bottom:calc(2*var(--u))}' +
        '.gtd--tight .gtd-pick{height:calc(20*var(--u))}' +
        '.gtd--tight .gtd-value{line-height:calc(20*var(--u))}' +
        '.gtd--tight .gtd-go{height:calc(23*var(--u))}';

    // ------------------------------------------------------------------ the drawer
    const ARROW = '<svg viewBox="0 0 6 10" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="M1 1l4 4-4 4"/></svg>';
    const BACK = ARROW.replace('M1 1l4 4-4 4', 'M5 1L1 5l4 4');

    function make(name, parent, html) {
        const el = document.createElement('div');
        el.className = name;
        if (html) el.innerHTML = html;
        parent.appendChild(el);
        return el;
    }
    function press(el, fn) { el.addEventListener('click', function (e) { e.stopPropagation(); fn(); }); }

    const words = function () { const head = dialog && dialog.querySelector('.dialog__header-text'); return head ? head.textContent.toLowerCase() : ''; };
    const fits = function () { return !asleep && data.panel && words().indexOf(data.panel.match) !== -1; };

    function undress() { if (drawer) { size.unobserve(drawer); drawer.remove(); } drawer = null; drawn = ''; }

    function dress() {
        const p = data.panel;
        if (!drawer || drawer.parentNode !== dialog) { undress(); drawer = document.createElement('div'); size.observe(drawer); }
        drawer.className = 'gtd' + (p.open ? '' : ' gtd--shut') + (p.auto ? ' gtd--on' : '');
        const say = JSON.stringify([p.title, p.button, p.none, p.rows]);
        if (say !== drawn) {
            drawn = say;
            drawer.textContent = '';
            const card = make('gtd-card', drawer);
            const tab = make('gtd-tab', card, ARROW + '<div class="gtd-dot"></div>');
            press(tab, function () { p.open = data.panel.open = !data.panel.open; check(); tell('fold|' + (data.panel.open ? 1 : 0)); });
            const body = make('gtd-body', card);
            const head = make('gtd-head', body);
            make('', head).textContent = p.title;
            press(make('gtd-switch', head), function () { data.panel.auto = !data.panel.auto; check(); tell('auto|' + (data.panel.auto ? 1 : 0)); });
            let any = false;
            p.rows.forEach(function (row) {
                const at = Math.max(0, row.items.findIndex(function (i) { return i[0] === row.value; }));
                any = any || at > 0;
                const box = make('gtd-row' + (row.none ? ' gtd-row--none' : ''), body);
                const name = make('gtd-name', box);
                make('', name).textContent = row.name;
                if (row.none) make('', name).textContent = p.none;
                const pick = make('gtd-pick' + (at > 0 ? ' gtd-pick--set' : ''), box);
                const go = function (by) {
                    return function () {
                        row.value = row.items[(at + by + row.items.length) % row.items.length][0];
                        check();
                        tell('set|' + row.id + '|' + row.value);
                    };
                };
                press(make('gtd-step', pick, BACK), go(-1));
                const value = make('gtd-value', pick);
                value.textContent = row.items[at][1];
                press(value, go(1));
                press(make('gtd-step', pick, ARROW), go(1));
            });
            const go = make('gtd-go' + (any ? '' : ' gtd-go--off'), body);
            go.textContent = p.button;
            press(go, function () {
                const cross = dialog && dialog.querySelector('.dialog__header-close');
                if (cross) cross.click(); // the window is closed by the page itself, the server hears its usual answer
                tell('apply');
            });
        }
        if (drawer.parentNode !== dialog) dialog.appendChild(drawer);
        const w = dialog.getBoundingClientRect(), d = drawer.getBoundingClientRect();
        if (d.height > w.height - 2 * (w.bottom - d.bottom) + 1) drawer.classList.add('gtd--tight');
    }

    // ------------------------------------------------------------------ where the window is
    function measure() {
        const r = dialog.getBoundingClientRect();
        const at = [r.left, r.top, r.width, r.height];
        const p = drawer && data.panel ? drawer.getBoundingClientRect() : null;
        if (p) { // what sticks out from under the window: all of it or only the tab
            const w = data.panel.open ? p.width : p.width * 20 / 206;
            at.push(r.left - w, p.top, w, p.height);
        } else at.push(0, 0, 0, 0);
        at.push(window.innerWidth, window.innerHeight);
        const text = at.map(function (v) { return Math.round(v); }).join('|');
        if (text !== last) { last = text; tell('at|' + text); }
    }
    function soon() { if (!frame) frame = requestAnimationFrame(function () { frame = 0; if (dialog) measure(); }); }

    const size = new ResizeObserver(soon), place = new MutationObserver(soon);
    function leave() {
        size.disconnect();
        place.disconnect();
        undress();
        dialog = null;
        if (last) { last = ''; tell('close'); }
    }

    function check() {
        const now = holder && holder.isConnected ? holder.querySelector('.dialog') : null;
        if (now !== dialog) {
            if (dialog) leave();
            dialog = now;
            if (dialog) { size.observe(dialog); place.observe(dialog, { attributes: true, attributeFilter: ['style'] }); }
        }
        if (!dialog || asleep) return;
        if (fits()) dress(); else undress();
        measure();
    }

    const watch = new MutationObserver(check);
    function attach() {
        if (holder && holder.isConnected) return;
        watch.disconnect();
        holder = document.querySelector('.portals-container');
        if (holder) watch.observe(holder, { childList: true, subtree: true });
    }

    // ------------------------------------------------------------------ the lease
    function sleep(on) {
        if (asleep === on) return;
        asleep = on;
        if (style) style.disabled = on;
        if (on) { undress(); last = ''; }
    }
    const timer = setInterval(function () { if (Date.now() > till) sleep(true); }, 5000);

    const own = window.__gtWindow = {
        live: function (rev) { // Lua is here. false: it has something newer than we do
            till = Date.now() + LEASE;
            sleep(false);
            attach();
            if (rev !== data.rev) return false;
            check();
            return true;
        },
        set: function (next) {
            data = next;
            till = Date.now() + LEASE;
            if (!style) { style = document.createElement('style'); style.id = 'gt-window'; }
            style.textContent = BASE + data.css;
            if (!style.isConnected) document.head.appendChild(style);
            sleep(false);
            attach();
            check();
        },
        stop: function () {
            clearInterval(timer);
            watch.disconnect();
            if (dialog) leave();
            if (style) style.remove();
            holder = style = null;
            till = 0;
            if (window.__gtWindow === own) delete window.__gtWindow;
        }
    };
})();
