// GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
// The page side of the "Space", "Winter" and "Sakura" speedometers. The game itself draws them (hud\cosmo.lua, Direct3D), the page only tells what it
// knows about the car and hides the usual speedometer meanwhile. No word from Lua for a few seconds: the usual one is back.
(function () {
    'use strict';
    if (window.__gtCosmoDispose) window.__gtCosmoDispose();
    const style = document.createElement('style');
    style.textContent = 'body.gt-cosmo #my-custom-speedo#my-custom-speedo { visibility: hidden !important; }';
    document.head.appendChild(style);
    const ON_FOOT = '{"on":false}'; // said once, then silence until the next ride
    let heard = 0, said = '', saidAt = 0;

    // Where the minimap is, in parts of the screen: effects step aside there.
    function map() {
        const frame = document.getElementById('arizona-radar-frame'), box = frame && frame.getBoundingClientRect();
        if (!box || box.width < 40 || box.width > innerWidth / 2) return null;
        return [box.left / innerWidth, box.top / innerHeight, box.right / innerWidth, box.bottom / innerHeight].map(x => Math.round(x * 1000) / 1000);
    }

    // The usual speedometer rests while it is hidden, so tell hud.js when that changes.
    function cover(on) {
        if (document.body.classList.contains('gt-cosmo') === on) return;
        document.body.classList.toggle('gt-cosmo', on);
        if (window.__gtSpeedoSync) window.__gtSpeedoSync();
    }

    function look() {
        const now = performance.now();
        if (now - heard > 6000) cover(false);
        const s = window.__gtSpeedoState, bridge = window.__arzBridge, on = !!(s && s.visible && s.isDriver);
        if (!s || !on && said === ON_FOOT || !bridge || !bridge.currentSession || typeof bridge.sendUplink !== 'function') return;
        const value = on ? {
            on: true, hp: Math.round(s.hp), maxHp: Math.round(s.maxHp), fuel: Math.round(s.fuel), maxFuel: Math.round(s.maxFuel),
            mileage: Math.round(s.mileage), doors: !!s.doors, lights: !!s.lights, engine: !!s.engine, left: !!s.turnLeft, right: !!s.turnRight,
            view: document.body.getAttribute('data-arz-hud-view') || '', compact: document.body.classList.contains('speedo-compact'), map: map()
        } : { on: false };
        const text = JSON.stringify(value);
        if (text === said && now - saidAt < 5000) return;
        said = text;
        saidAt = now;
        bridge.sendUplink({ session: bridge.currentSession, type: 'EVENT', name: 'set_cef_mode', data: { key: 'cosmo', value: value } });
    }
    const timer = setInterval(look, 100);

    window.__gtCosmo = {
        // on: the game draws its own speedometer now
        hide(on) {
            heard = performance.now();
            cover(!!on);
        }
    };
    window.__gtCosmoDispose = () => {
        clearInterval(timer);
        style.remove();
        cover(false);
        delete window.__gtCosmo;
        delete window.__gtCosmoDispose;
    };
})();
