// GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
// ============================================================================
// GomezTools: how busy the browser is. Shown in the common menu, HUD / Browser (hud\page.lua).
// Measures only while that page is open: Lua keeps calling __arzStats.keep().
// Plain ASCII on purpose: the answer travels to Lua as a packet.
// ============================================================================
(function () {
    'use strict';

    if (typeof window.__arzStatsDispose === 'function') {
        try { window.__arzStatsDispose(); } catch (e) {}
    }

    var LAG_STEP = 100;          // ms between timer checks
    var KEEP_FOR = 4000;         // ms to work after the last keep()
    var MAX_JSON = 3500;         // the packet with the answer must stay below 4096 bytes
    var OWN = '#my-custom-hud, #my-custom-speedo, #arizona-radar-frame, #arizona-vehicle-notice, #arz-online-banner, ' +
        '#hud-green-zone, [class*="arzf"]';

    var s = { timer: null, lagTimer: null, raf: 0, frames: 0, at: 0, expect: 0, lags: [], tasks: [], observer: null, till: 0 };

    function countFrame() {
        s.frames++;
        s.raf = window.requestAnimationFrame(countFrame);
    }

    function checkLag() {
        var now = performance.now();
        s.lags.push(Math.max(0, now - s.expect));
        if (s.lags.length > 50) s.lags.shift(); // about 5 s
        s.expect = now + LAG_STEP;
    }

    function watchLongTasks() {
        if (s.observer || typeof PerformanceObserver !== 'function') return;
        try {
            s.observer = new PerformanceObserver(function (list) {
                list.getEntries().forEach(function (e) { s.tasks.push({ t: e.startTime, d: e.duration }); });
                if (s.tasks.length > 500) s.tasks.splice(0, s.tasks.length - 500);
            });
            s.observer.observe({ type: 'longtask', buffered: true });
        } catch (e) {
            s.observer = null;
        }
    }

    function describe(el) {
        if (!el || !el.tagName) return '?';
        var text = el.tagName.toLowerCase() + (el.id ? '#' + el.id : '');
        var names = typeof el.className === 'string' ? el.className.trim().split(/\s+/).filter(Boolean) : [];
        if (names.length) text += '.' + names.slice(0, 2).join('.');
        return text.replace(/[^\x20-\x7e]/g, '?').slice(0, 48);
    }

    function animations(data) {
        if (typeof document.getAnimations !== 'function') return;
        var groups = {}, order = [];
        document.getAnimations().forEach(function (a) {
            if (a.playState !== 'running') return;
            var target = a.effect && a.effect.target;
            var own = !!(target && target.closest && target.closest(OWN));
            if (own) data.animOwn++; else data.animGame++;
            var kind = 'js', name = a.id || 'animate';
            if (typeof CSSAnimation !== 'undefined' && a instanceof CSSAnimation) { kind = 'css'; name = a.animationName; }
            else if (typeof CSSTransition !== 'undefined' && a instanceof CSSTransition) { kind = 'transition'; name = a.transitionProperty; }
            var timing = null;
            try { timing = a.effect.getComputedTiming(); } catch (e) {}
            var where = describe(target), key = own + kind + name + where;
            if (groups[key]) { groups[key].n++; return; }
            groups[key] = {
                n: 1, own: own, kind: kind, name: String(name).replace(/[^\x20-\x7e]/g, '?').slice(0, 32), el: where,
                loop: !!(timing && timing.iterations === Infinity),
                dur: timing && typeof timing.duration === 'number' ? Math.round(timing.duration) : 0
            };
            order.push(groups[key]);
        });
        order.sort(function (x, y) { return (x.own - y.own) || (y.n - x.n); });
        data.anims = order.slice(0, 12);
        data.animMore = Math.max(0, order.length - 12);
    }

    function report() {
        var now = performance.now();
        if (now > s.till) { stop(); return; }

        var data = { fps: 0, lagAvg: 0, lagMax: 0, long: -1, longest: 0, animOwn: 0, animGame: 0, anims: [], animMore: 0 };
        if (now > s.at) data.fps = Math.round(s.frames * 1000 / (now - s.at));
        s.frames = 0;
        s.at = now;

        if (s.lags.length) {
            data.lagAvg = Math.round(s.lags.reduce(function (a, b) { return a + b; }, 0) / s.lags.length * 10) / 10;
            data.lagMax = Math.round(Math.max.apply(null, s.lags));
        }
        if (s.observer) {
            while (s.tasks.length && s.tasks[0].t < now - 60000) s.tasks.shift();
            data.long = s.tasks.length;
            s.tasks.forEach(function (t) { data.longest = Math.max(data.longest, Math.round(t.d)); });
        }
        var mem = performance.memory;
        if (mem && mem.jsHeapSizeLimit) {
            data.memUsed = Math.round(mem.usedJSHeapSize / 1048576);
            data.memLimit = Math.round(mem.jsHeapSizeLimit / 1048576);
        }
        animations(data);

        var videos = document.getElementsByTagName('video');
        data.videos = videos.length;
        data.playing = Array.prototype.filter.call(videos, function (v) { return !v.paused && !v.ended; }).length;
        data.dom = document.getElementsByTagName('*').length;
        var engine = /Chrome\/([\d.]+)/.exec(navigator.userAgent || '');
        data.engine = engine ? engine[1] : '';
        data.w = window.innerWidth;
        data.h = window.innerHeight;
        data.dpr = window.devicePixelRatio || 1;
        data.cpu = navigator.hardwareConcurrency || 0;

        while (data.anims.length && JSON.stringify(data).length > MAX_JSON) { data.anims.pop(); data.animMore++; }
        var bridge = window.__arzBridge;
        if (bridge && bridge.currentSession && typeof bridge.sendUplink === 'function') {
            // the same event the old browser tab used for its switches (lite, eco, snow)
            bridge.sendUplink({ session: bridge.currentSession, type: 'EVENT', name: 'set_cef_mode', data: { key: 'stats', value: data } });
        }
    }

    function stop() {
        if (s.timer) { clearInterval(s.timer); s.timer = null; }
        if (s.lagTimer) { clearInterval(s.lagTimer); s.lagTimer = null; }
        if (s.raf) { window.cancelAnimationFrame(s.raf); s.raf = 0; }
    }

    window.__arzStats = {
        keep: function () {
            s.till = performance.now() + KEEP_FOR;
            if (s.timer) return;
            watchLongTasks();
            s.frames = 0;
            s.at = performance.now();
            s.lags = [];
            s.expect = s.at + LAG_STEP;
            s.raf = window.requestAnimationFrame(countFrame);
            s.lagTimer = setInterval(checkLag, LAG_STEP);
            s.timer = setInterval(report, 1000);
        }
    };

    window.__arzStatsDispose = function () {
        stop();
        if (s.observer) { try { s.observer.disconnect(); } catch (e) {} s.observer = null; }
        delete window.__arzStats;
        delete window.__arzStatsDispose;
    };
})();
