// GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
// ============================================================================
// GomezTools: keeps the game's own page alive, so its windows do not get stuck on the screen.
// Two things go wrong there, with or without us:
//  1. One error in any window stops the page for good. It is drawn by Svelte: after an error its update queue is never started
//     again, so whatever is open stays open and new windows are dead. We remember the queues and start them again.
//  2. While the Esc menu is open the page has no HUD, and "hide this" sent by the server at that moment is lost: the page only
//     says 'Unknown event'. We keep such events and repeat them as soon as the HUD is back.
// What happened goes to moonloader.log and to the report (hud\init.lua, key 'alive').
// Nothing here depends on short names in the game's code, they change with every update: the queues are recognised by what they
// are. Not recognised: then only the second part works. Plain ASCII on purpose, like everything that goes to the page.
// ============================================================================
(function () {
    'use strict';

    const TOAST = 'event.itemsNotification.initialize', TOAST_EL = '.items-notification'; // "you have got new items"
    const TOAST_MAX = 40000;  // ms: it has no button, and the server takes it away much sooner
    const MANY = 25;          // restarts a minute, then a pause: an error that comes back every frame must not eat the processor
    const QUIET = /NotSupportedError|NotAllowedError|AbortError|Network Error|play\(\)|supported source|status code|ResizeObserver/;

    const before = window.__gtAlive;
    if (before) before.stop();
    const parts = before && before.parts || { touched: new Set() }; // { flush, queue, stores, loop, run, touched }
    const push = Array.prototype.push;
    const lost = new Map();   // name -> data of a "hide" that nobody has heard
    const told = new Map();   // text -> when it was told
    const said = [];          // not sent to Lua yet
    let stopped = false, timer = 0, fast = 0, planned = 0, minute = 0, times = 0, toastAt = 0, deaf = 0, frameWas = null;

    const call = (name, data) => { const f = window.__origExecuteEvent || window.executeEvent; if (typeof f === 'function') f.call(window, name, data); };

    function tell(kind, text) {
        const now = Date.now(), key = kind + text;
        if (told.size > 60 || now - (told.get(key) || 0) < 60000) return;
        told.set(key, now);
        text = String(text).slice(0, 300).replace(/[^\x20-\x7e]/g, c => '\\u' + ('000' + c.charCodeAt(0).toString(16)).slice(-4));
        said.push({ kind: kind, text: text });
        send();
    }
    function send() { // no connection with Lua yet: wait for it
        const bridge = window.__arzBridge;
        while (said.length && bridge && bridge.currentSession && typeof bridge.sendUplink === 'function') {
            bridge.sendUplink({ session: bridge.currentSession, type: 'EVENT', name: 'set_cef_mode', data: { key: 'alive', value: said.shift() } });
        }
    }

    // ------------------------------------------------------------------ what the page works with
    const source = f => { try { return Function.prototype.toString.call(f); } catch (e) { return ''; } };
    const isFlush = f => { const s = source(f); return s.length < 1500 && /\$\$/.test(s) && /catch/.test(s) && /\.length\s*=\s*0/.test(s) && /\bwhile\b/.test(s); };
    const isLoop = f => { const s = source(f); return s.length < 400 && /\.forEach\(/.test(s) && /\.delete\(/.test(s) && /\.size/.test(s); };
    const isDirty = c => !!(c && c.$$ && c.$$.fragment !== null && Array.isArray(c.$$.dirty) && c.$$.dirty[0] !== -1);

    // The page is asked to hide a notification that is not there. While it does that, look at the arrays it fills and at the
    // function it plans. All of it happens inside this one call, then the usual push and then are back.
    function learn() {
        if (parts.flush || document.querySelector(TOAST_EL) || !document.querySelector('.hud')) return;
        const then = Promise.prototype.then, got = {};
        Array.prototype.push = function (a, b) {
            if (!got.stores && arguments.length === 2 && Array.isArray(a) && a.length === 2 && typeof a[0] === 'function' && typeof a[1] === 'function') got.stores = this;
            else if (!got.queue && a && a.$$ && Array.isArray(a.$$.dirty)) got.queue = this;
            return push.apply(this, arguments);
        };
        Promise.prototype.then = function (f) {
            if (!got.flush && typeof f === 'function' && isFlush(f)) got.flush = f;
            return then.apply(this, arguments);
        };
        try { call(TOAST, '[{}]'); } catch (e) { /* it will be said by the listener below if it matters */ }
        finally { Array.prototype.push = push; Promise.prototype.then = then; }
        if (!got.flush && got.queue && isDirty(got.queue[got.queue.length - 1]) && ++deaf === 3) tell('dead', ''); // stuck before we came
        if (!got.flush || !got.queue) return;
        parts.flush = got.flush; parts.queue = got.queue; parts.stores = got.stores;
        watchQueue();
    }

    // An error throws away the rest of the queue, and those left there would never be updated again: remember who was in it.
    function watchQueue() {
        const queue = parts.queue, touched = parts.touched;
        if (!queue) return;
        queue.push = function (c) {
            if (!queue.length) touched.forEach(x => { if (!isDirty(x)) touched.delete(x); });
            touched.add(c);
            return push.apply(queue, arguments);
        };
    }

    // The loop that moves windows away stops after an error too, and a window that is leaving never leaves.
    function watchLoop() {
        if (parts.loop) return;
        const real = window.requestAnimationFrame;
        const own = function (f) {
            if (!parts.loop && typeof f === 'function' && isLoop(f)) {
                parts.loop = f;
                if (window.requestAnimationFrame === own) window.requestAnimationFrame = real;
            }
            return real.call(window, f);
        };
        window.requestAnimationFrame = own;
        frameWas = () => { if (window.requestAnimationFrame === own) window.requestAnimationFrame = real; };
    }

    // A window that is closing calls a list of small functions one after another. An error in one of them, and the rest is not
    // called: the window counts as open for ever, and no other can be opened. So one bad function must not stop the others.
    const each = Array.prototype.forEach;
    const isRun = f => /^\(?\s*(\w+)\s*\)?\s*=>\s*\1\(\)$|^function\s*\w*\s*\((\w+)\)\s*\{\s*return \2\(\);?\s*\}$/.test(source(f));
    const ownEach = function (f, self) {
        if (f !== parts.run) {
            if (parts.run || !this.length || typeof this[0] !== 'function' || !isRun(f)) return each.call(this, f, self);
            parts.run = f;
        }
        for (let i = 0, n = this.length; i < n; i++) try { this[i](); } catch (e) { onError({ type: 'error', error: e }); }
    };

    // ------------------------------------------------------------------ start it again
    function revive() {
        planned = 0;
        if (!parts.flush) return;
        const now = Date.now();
        if (now - minute > 60000) { minute = now; times = 0; }
        if (++times > MANY) return;
        const stores = parts.stores, queue = parts.queue;
        if (stores && stores.length) {
            for (let i = 0; i < stores.length && i < 4000; i += 2) try { stores[i][0](stores[i + 1]); } catch (e) { /* the others still have to hear it */ }
            stores.length = 0;
        }
        for (let n = 0; n < 30; n++) {
            parts.touched.forEach(c => { if (isDirty(c) && queue.indexOf(c) < 0) push.call(queue, c); });
            try { parts.flush(); break; } catch (e) { tell('error', describe(e)); }
        }
        if (parts.loop) window.requestAnimationFrame(parts.loop);
    }
    // Later, not at once: an error can be reported from the middle of the page's own work.
    function plan() { if (!planned && !stopped) planned = window.setTimeout(revive, 60); }

    function describe(e) {
        const place = String(e && e.stack || '').split('\n').filter(s => /:\d+:\d+/.test(s)).slice(0, 3)
            .map(s => s.replace(/^\s*at\s+/, '').replace(/\(?\S*\/([\w.-]+:\d+:\d+)\)?/, '$1')).join(' < ');
        return String(e && e.message || e) + (place ? ' | ' + place : '');
    }
    function onError(event) {
        const e = event.type === 'unhandledrejection' ? event.reason : event.error || event.message;
        const text = describe(e);
        if (!e || QUIET.test((e.name || '') + ' ' + text) || e.isAxiosError) return;
        tell('error', text);
        plan();
    }
    window.addEventListener('error', onError);
    window.addEventListener('unhandledrejection', onError);

    // ------------------------------------------------------------------ lost "hide"
    const isEmpty = data => typeof data === 'string' && /^\s*\[\s*(\{\s*\}|\[\s*\]|null|false|0|""|'')?\s*\]\s*$/.test(data);

    function repeat() {
        if (!document.querySelector('.hud')) return;
        const list = Array.from(lost);
        lost.clear();
        window.clearInterval(fast); fast = 0;
        list.forEach(x => { try { call(x[0], x[1]); } catch (e) { tell('error', describe(e)); plan(); } });
        tell('late', list.map(x => x[0]).join(', '));
    }

    // Every event of the game goes through here, see installEventHook in hud.js.
    function pass(original, self, args) {
        const name = args[0], data = args[1], log = console.log;
        let unknown = false;
        if (name === TOAST) toastAt = isEmpty(data) ? 0 : Date.now();
        console.log = function (text) {
            if (typeof text === 'string' && text.indexOf('Unknown event') >= 0) unknown = true;
            return log.apply(console, arguments);
        };
        try { return original.apply(self, args); }
        finally {
            console.log = log;
            if (!unknown || !isEmpty(data) || document.querySelector('.hud')) lost.delete(name);
            else if (lost.size < 40) {
                lost.delete(name); // the last one goes last
                lost.set(name, data);
                if (!fast && !stopped) fast = window.setInterval(repeat, 200);
            }
        }
    }

    function look() {
        learn();
        send();
        if (!document.querySelector(TOAST_EL)) return;
        const now = Date.now();
        if (!toastAt) toastAt = now;
        if (now - toastAt < TOAST_MAX) return;
        toastAt = now - TOAST_MAX + 5000; // did not help: once more in 5 s
        tell('toast', '');
        try { call(TOAST, '[{}]'); } catch (e) { /* the listener has it */ }
        plan();
    }

    watchQueue();
    watchLoop();
    Array.prototype.forEach = ownEach;
    timer = window.setInterval(look, 1000);
    look();

    window.__gtAlive = {
        parts: parts, pass: pass, revive: revive,
        stop() {
            stopped = true;
            window.removeEventListener('error', onError);
            window.removeEventListener('unhandledrejection', onError);
            window.clearInterval(timer); window.clearInterval(fast); window.clearTimeout(planned);
            if (parts.queue) delete parts.queue.push;
            if (frameWas) frameWas();
            if (Array.prototype.forEach === ownEach) Array.prototype.forEach = each;
            this.pass = (original, self, args) => original.apply(self, args);
        }
    };
    if (parts.flush) revive(); // the page was already known: /gomez rehud helps when it is stuck
})();
