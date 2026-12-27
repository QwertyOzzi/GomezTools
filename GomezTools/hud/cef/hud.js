// GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
// ============================================================================
// Arizona RP - Custom HUD Engine 3.0 (Direct Icons + Daily Money Counter)
// ============================================================================
(function() {
    'use strict';

    // Dispose the previous instance before installing new callbacks/timers.
    if (window.__arizonaHudDispose) window.__arizonaHudDispose();
    const intervals = new Set(), timeouts = new Set(), frames = new Set();
    const setInterval = (fn, ms) => { const id = window.setInterval(fn, ms); intervals.add(id); return id; };
    const setTimeout = (fn, ms) => {
        const id = window.setTimeout(() => { timeouts.delete(id); fn(); }, ms);
        timeouts.add(id); return id;
    };
    const clearTimeout = id => { timeouts.delete(id); window.clearTimeout(id); };
    const requestAnimationFrame = fn => {
        const id = window.requestAnimationFrame(t => { frames.delete(id); fn(t); });
        frames.add(id); return id;
    };
    const cancelAnimationFrame = id => { frames.delete(id); window.cancelAnimationFrame(id); };
    const cefBefore = Object.assign({}, window.cef || {});
    let cefInstalled = {};
    let installedExecuteEvent;
    let disposed = false;
    window.__arizonaHudDispose = () => {
        disposed = true;
        window.__gtSpeedoState = null; // [GomezTools] cef\cosmo.js waits for the next one
        document.body.removeAttribute('data-arz-hud-view');
        document.body.classList.remove('arz-winter');
        if (window.__arizonaWidgetsDispose) {
            try { window.__arizonaWidgetsDispose(); } catch(e) {}
        }
        const oldWidgetsCss = document.getElementById('arizona-custom-widgets-css');
        if (oldWidgetsCss) oldWidgetsCss.remove();
        if (window.__arizonaRadarDispose) {
            try { window.__arizonaRadarDispose(); } catch(e) {}
        }
        const oldRadar = document.getElementById('arizona-radar-frame');
        if (oldRadar) oldRadar.remove();
        const oldNotice = document.getElementById('arizona-vehicle-notice');
        if (oldNotice) oldNotice.remove();
        const oldCarAlert = document.getElementById('gt-car-alert');
        if (oldCarAlert) oldCarAlert.remove();
        if (hudPlates) hudPlates.stop(); // [GomezTools]
        document.body.classList.remove('gt-vector');
        intervals.forEach(id => window.clearInterval(id));
        timeouts.forEach(id => window.clearTimeout(id));
        frames.forEach(id => window.cancelAnimationFrame(id));
        intervals.clear(); timeouts.clear(); frames.clear();
        if (window.cef) Object.keys(cefInstalled).forEach(key => {
            if (window.cef[key] === cefInstalled[key]) {
                if (Object.prototype.hasOwnProperty.call(cefBefore, key)) window.cef[key] = cefBefore[key];
                else delete window.cef[key];
            }
        });
        if (window.executeEvent === installedExecuteEvent) window.executeEvent = window.__origExecuteEvent;
        delete window.__origExecuteEvent;
        // FIX 2: Do NOT unconditionally kill CEF cursor on HUD dispose/re-injection!
        // The persistent HUD does not own the cursor; foreign game interfaces (inventory, phone, dialogs)
        // must retain their active cursor across HUD refreshes and /rehud.
        if (window.__arzBridge) {
            try {
                window.__arzBridge.currentSession = null;
                window.__arzBridge.processedSeqs.clear();
                window.__arzBridge.componentReady = { widgets: false, radar: false };
            } catch(e) {}
        }
    };


    const oldHud = document.getElementById('my-custom-hud');
    if (oldHud) oldHud.remove();
    const oldSpeedo = document.getElementById('my-custom-speedo');
    if (oldSpeedo) oldSpeedo.remove();
    const oldOverlay = document.getElementById('hud-editor-overlay');
    if (oldOverlay) oldOverlay.remove();
    const oldEditorCss = document.getElementById('hud-ingame-editor-css');
    if (oldEditorCss) oldEditorCss.remove();
    try { localStorage.removeItem('arizona_hud_ingame_config'); } catch(e) {}
    document.body.classList.remove('hud-editing-hud', 'hud-editing-elements', 'hud-editor-active');

    // [GomezTools] Smooth frames and the size of the HUD: cef\vector.js, loaded right before this file.
    // Its settings come from the menu: window.__gtLook = { on, size, speedo }, sizes in percent.
    const smooth = window.__gtVector || null;
    const gtLook = Object.assign({ on: true, size: 100, speedo: 100 }, window.__gtLook);
    const gtIcon = name => (smooth && smooth.icons[name]) || '';
    // The numbers use the font of Arizona's own interface. It has its owners, so the project does not carry it: we take
    // the copy the user keeps in data\hud\font.woff (see hud\init.lua) or the one this page has already declared.
    const gtFont = window.__gtFont ? `@font-face { font-family: 'ArizonaEuropa'; font-weight: 400; font-style: normal; font-display: swap;
            src: url('${window.__gtFont}') format('woff'); }` : '';
    const gtFontNames = (() => {
        const names = window.__gtFont ? ["'ArizonaEuropa'"] : [];
        try {
            document.fonts.forEach(face => {
                const name = "'" + String(face.family).replace(/["']/g, '') + "'";
                if (/europa/i.test(name) && !names.includes(name)) names.push(name);
            });
        } catch (e) {}
        return names.concat("'Montserrat'", 'sans-serif').join(', ');
    })();
    let hudStyleNum = 1, hudPlates = null;

    const container = document.createElement('div');
    container.id = 'my-custom-hud';
    container.className = 'hud-style-1';
    container.innerHTML = `
        <style>
            @import url('https://fonts.googleapis.com/css2?family=Montserrat:wght@700;800;900&family=Russo+One&display=swap');

            #my-custom-hud {
                position: fixed;
                top: 14px;
                right: 20px;
                width: 420px;
                transform: scale(0.67);
                transform-origin: top right;
                font-family: 'Montserrat', sans-serif;
                font-style: normal;
                color: #ffffff;
                user-select: none;
                z-index: 0;
                pointer-events: none;
                display: flex;
                flex-direction: column;
                align-items: flex-end;
                animation: hudFadeIn 0.4s cubic-bezier(0.2, 0.8, 0.2, 1) both;
            }

            @keyframes hudFadeIn {
                from { opacity: 0; transform: scale(0.62) translateY(-10px); }
                to { opacity: 1; transform: scale(0.67) translateY(0); }
            }

            .stroke-heavy {
                font-family: 'Russo One', 'Montserrat', sans-serif;
                font-weight: 400;
                letter-spacing: 0.5px;
                -webkit-text-stroke: 1.2px #000;
                text-shadow:
                    -1px -1px 0 #000,
                     1px -1px 0 #000,
                    -1px  1px 0 #000,
                     1px  1px 0 #000;
            }

            .stroke-medium {
                font-family: 'Russo One', 'Montserrat', sans-serif;
                font-weight: 400;
                -webkit-text-stroke: 1px #000;
                text-shadow:
                    -1px -1px 0 #000,
                     1px -1px 0 #000,
                    -1px  1px 0 #000,
                     1px  1px 0 #000;
            }

            /* Hardware compositing layer hints for silky-smooth 60+ FPS */
            #my-custom-hud, #my-custom-speedo {
                will-change: transform, opacity;
                transform: translateZ(0);
                backface-visibility: hidden;
            }

            /* Declarative instant suppression of native Arizona HUD (0 CPU cost) */
            .arizona-hud,
            .arizona-hud__player-info,
            [class*="arizona-hud-"],
            .vice-city-hud,
            .vice-city-hud__player-info,
            .hud__speedometer,
            .speedometer,
            .speedometer-advanced,
            .speedometer-simplified {
                display: none !important;
                opacity: 0 !important;
                pointer-events: none !important;
                visibility: hidden !important;
            }
            #my-custom-hud, #my-custom-speedo {
                display: flex !important;
                opacity: 1 !important;
                visibility: visible !important;
            }

            /* Elevate native game modals, views and menus above HUD layer */
            .main-menu,
            .phone,
            .horizontal-phone {
                z-index: 50 !important;
            }
            .modals-root,
            .dialog {
                z-index: 100 !important;
            }

            /* ������� ������ */
            .hud-top {
                display: flex;
                align-items: center;
                justify-content: flex-end;
                width: 396px;
                height: 48px;
                margin-bottom: 5px;
                gap: 12px; /* 12px * 0.67 = 8px on screen */
            }

            .hud-mult-badge {
                width: 45px;
                height: 44px;
                box-sizing: border-box;
                background: linear-gradient(180deg, #585446 0%, #655f49 60%, #5c572b 100%);
                border: 3px solid #f2e032;
                outline: 1.5px solid rgba(15, 25, 35, 0.55);
                border-radius: 11px;
                display: flex;
                align-items: center;
                justify-content: center;
                color: #fefef5;
                font-family: 'Russo One', sans-serif;
                font-size: 18px;
                line-height: 1;
                text-shadow: 0 1px 2px rgba(0, 0, 0, 0.65);
                box-shadow: inset 0 0 6px rgba(0, 0, 0, 0.45), 0 0 8px rgba(242, 224, 50, 0.25);
                flex-shrink: 0;
                animation: badgeShimmer 2.8s infinite alternate ease-in-out;
            }
            @keyframes badgeShimmer {
                from { transform: scale(1); filter: brightness(1); }
                to { transform: scale(1.04); filter: brightness(1.18); box-shadow: inset 0 0 6px rgba(0, 0, 0, 0.45), 0 0 14px rgba(242, 224, 50, 0.55); }
            }

            .hud-stats-text {
                display: flex;
                flex-direction: column;
                justify-content: center;
                gap: 2px;
                min-width: 64px;
                flex-shrink: 0;
            }
            .hud-stat-row {
                display: flex;
                align-items: center;
                gap: 6px;
                height: 20px;
            }
            .hud-stat-icon {
                width: 14px;
                height: 14px;
                display: flex;
                align-items: center;
                justify-content: center;
                flex-shrink: 0;
            }
            .hud-stat-icon svg {
                width: 14px;
                height: 14px;
                fill: #000000;
                display: block;
            }
            .hud-stat-val {
                font-family: 'Russo One', sans-serif;
                font-size: 19px;
                line-height: 1;
                color: #ffffff;
                text-shadow:
                    -1px -1px 0 rgba(0,0,0,0.45),
                     1px -1px 0 rgba(0,0,0,0.45),
                    -1px  1px 0 rgba(0,0,0,0.45),
                     1px  1px 0 rgba(0,0,0,0.45);
            }

            .hud-brand-group {
                display: flex;
                align-items: center;
                gap: 12px;
                margin-left: 0;
                flex: 0 1 auto;
                min-width: 0;
            }
            .hud-logo-icon {
                width: 52px;
                height: 50px;
                flex-shrink: 0;
                display: flex;
                align-items: center;
                justify-content: center;
                filter: drop-shadow(0 2px 3px rgba(0,0,0,0.5));
                animation: logoPulse 3.5s ease-in-out infinite alternate;
            }
            @keyframes logoPulse {
                from { transform: scale(1); filter: drop-shadow(0 2px 3px rgba(0,0,0,0.5)); }
                to { transform: scale(1.04); filter: drop-shadow(0 2px 8px rgba(41, 169, 255, 0.55)); }
            }
            .hud-logo-icon svg, .hud-logo-icon img {
                width: 100%;
                height: 100%;
                object-fit: contain;
                display: block;
            }
            .hud-server-name {
                display: flex;
                flex-direction: column;
                align-items: flex-start;
                justify-content: center;
                line-height: 1.05;
                min-width: 0;
                white-space: nowrap;
            }
            .hud-server-name .title {
                font-family: 'Montserrat', sans-serif;
                font-size: 20px;
                font-weight: 900;
                letter-spacing: 1.6px;
                color: #ffffff;
                text-transform: uppercase;
                text-shadow: 0 1px 2px rgba(0, 0, 0, 0.25);
            }
            .hud-server-name .subtitle {
                font-family: 'Montserrat', sans-serif;
                font-size: 20px; /* 20px * 0.67 = ~13.4px on screen, same as ARIZONA */
                font-weight: 800;
                letter-spacing: 0.4px;
                color: #ffffff;
                margin-top: 1px;
                max-width: 190px;
                overflow: hidden;
                text-overflow: ellipsis;
                text-shadow: 0 1px 2px rgba(0, 0, 0, 0.25);
            }

            .hud-level {
                font-family: 'Montserrat', sans-serif;
                font-size: 46px;
                font-weight: 800;
                line-height: 1;
                color: #ffffff;
                margin-left: 0;
                flex-shrink: 0;
                padding-right: 6px;
                text-shadow: 0 1px 3px rgba(0, 0, 0, 0.25);
            }

            .hud-danger-badge {
                background: #fe191f;
                color: #fff;
                padding: 2px 6px;
                border: 2px solid #000;
                border-radius: 6px;
                font-size: 10px;
                font-weight: 900;
                animation: dangerBlink 0.8s infinite alternate;
            }
            @keyframes dangerBlink {
                from { opacity: 0.75; transform: scale(0.96); }
                to { opacity: 1; transform: scale(1.05); box-shadow: 0 0 10px rgba(254, 25, 31, 0.7); }
            }

            /* ������� ����: ������ � ������� */
            .hud-middle {
                display: flex;
                align-items: center;
                justify-content: flex-end;
                gap: 8px;
                width: 284px;
                min-height: 108px;
                margin-right: 2px;
                flex-shrink: 0;
            }

            .hud-weapon-box {
                width: 108px;
                height: 108px;
                box-sizing: border-box;
                background: rgba(0, 0, 0, 0.2);
                border: 4px solid #000000;
                border-radius: 18px;
                position: relative;
                display: flex;
                align-items: center;
                justify-content: center;
                overflow: hidden;
                flex-shrink: 0;
            }
            .hud-weapon-box img {
                width: 86%;
                height: 86%;
                object-fit: contain;
                display: block;
                transform: translate(3px, 1px);
                transition: transform 0.2s;
            }
            .avatar-breathe img {
                animation: avatarBreatheAnim 3.2s ease-in-out infinite alternate;
            }
            @keyframes avatarBreatheAnim {
                0% { transform: translate(3px, 1px) scale(1); }
                100% { transform: translate(3px, 1px) scale(1.05); }
            }
            .weapon-pop {
                animation: weaponPopIn 0.28s cubic-bezier(0.175, 0.885, 0.32, 1.275) both !important;
            }
            @keyframes weaponPopIn {
                0% { transform: scale(0.7) rotate(-5deg); opacity: 0.4; }
                65% { transform: scale(1.1) rotate(2deg); opacity: 1; }
                100% { transform: scale(1) rotate(0deg); opacity: 1; }
            }
            .weapon-shoot {
                animation: weaponShootRecoil 0.16s ease-out both !important;
            }
            @keyframes weaponShootRecoil {
                0% { transform: scale(1) rotate(0deg); }
                35% { transform: scale(1.08) translate(3px, -4px) rotate(4deg); }
                100% { transform: scale(1) rotate(0deg); }
            }

            .ammo-text {
                position: absolute;
                bottom: 6px;
                left: 0;
                right: 0;
                text-align: center;
                font-size: 17px;
                line-height: 1;
                color: #ffffff;
                z-index: 5;
                transition: transform 0.12s ease;
            }
            .ammo-pop {
                animation: ammoPopAnim 0.16s ease-out;
            }
            @keyframes ammoPopAnim {
                0% { transform: scale(1); }
                40% { transform: scale(1.16); color: #ffe666; }
                100% { transform: scale(1); color: #ffffff; }
            }

            /* ������� ������� */
            .hud-bars {
                display: flex;
                flex-direction: column;
                justify-content: center;
                width: 168px;
                flex-shrink: 0;
                position: relative;
            }
            .bar-wrapper {
                position: relative;
                width: 168px;
                height: 19px;
                max-height: 19px;
                margin-bottom: 8px;
                opacity: 1;
                transform: translateY(0) scaleY(1);
                transform-origin: top center;
                transition:
                    max-height 0.38s cubic-bezier(0.4, 0, 0.2, 1),
                    height 0.38s cubic-bezier(0.4, 0, 0.2, 1),
                    margin-bottom 0.38s cubic-bezier(0.4, 0, 0.2, 1),
                    opacity 0.26s ease,
                    transform 0.34s cubic-bezier(0.4, 0, 0.2, 1);
            }
            .bar-wrapper:last-child {
                margin-bottom: 0px;
            }
            .bar-wrapper.bar-hidden {
                max-height: 0px !important;
                height: 0px !important;
                margin-bottom: 0px !important;
                opacity: 0 !important;
                transform: translateY(-6px) scaleY(0.3) !important;
                pointer-events: none;
            }

            .bar-container {
                position: absolute;
                top: 0; left: 0; right: 0; bottom: 0;
                background: #1a1a1a;
                border: 3.5px solid #000000;
                border-radius: 8px;
                overflow: hidden;
                box-sizing: border-box;
            }
            .bar-container::after {
                content: "";
                position: absolute;
                top: 0; left: -110%;
                width: 55%;
                height: 100%;
                background: linear-gradient(90deg, transparent 0%, rgba(255, 255, 255, 0.38) 50%, transparent 100%);
                animation: barShine 3.4s infinite linear;
                pointer-events: none;
            }
            @keyframes barShine {
                0% { left: -110%; }
                28% { left: 200%; }
                100% { left: 200%; }
            }

            .bar-fill {
                height: 100%;
                width: 100%;
                transition: width 0.35s cubic-bezier(0.4, 0, 0.2, 1);
            }
            .bar-hp-fill { background: #fd0000; }
            .bar-ar-fill { background: #fefefe; }
            .bar-hu-fill { background: #feb800; }
            .bar-st-fill { background: #01f4fe; }

            .bar-text {
                position: absolute;
                top: 50%;
                left: 0;
                right: 0;
                transform: translateY(-52%);
                width: 100%;
                font-size: 14px;
                line-height: 1;
                text-align: center;
                color: #ffffff;
                z-index: 3;
            }

            .hp-damage-flinch {
                animation: hpFlinch 0.28s cubic-bezier(.36,.07,.19,.97) both !important;
            }
            @keyframes hpFlinch {
                15%, 85% { transform: translate3d(-3px, 0, 0); }
                30%, 70% { transform: translate3d(3px, 0, 0); filter: brightness(1.55); }
                50% { transform: translate3d(-2px, 0, 0); }
            }

            .low-hp-heartbeat .bar-container {
                animation: hpHeartbeat 1s infinite ease-in-out !important;
            }
            @keyframes hpHeartbeat {
                0%, 100% { box-shadow: 0 0 0px rgba(253, 0, 0, 0); transform: scale(1); }
                20% { box-shadow: 0 0 12px rgba(253, 0, 0, 0.85); transform: scale(1.025); }
                40% { box-shadow: 0 0 4px rgba(253, 0, 0, 0.4); transform: scale(1); }
                60% { box-shadow: 0 0 14px rgba(253, 0, 0, 0.95); transform: scale(1.03); }
            }

            .low-hu-pulse .bar-container {
                animation: lowHungerPulse 1.4s infinite alternate ease-in-out;
            }
            @keyframes lowHungerPulse {
                from { filter: brightness(0.85); }
                to { filter: brightness(1.25); box-shadow: 0 0 8px rgba(254, 184, 0, 0.6); }
            }

            /* ���� ����� */
            .hud-money-area {
                display: flex;
                justify-content: flex-end;
                align-items: baseline;
                width: 100%;
                height: 30px;
                margin-top: 5px;
                margin-right: 4px;
                position: relative;
                white-space: nowrap;
                flex-shrink: 0;
            }
            .hud-money-diff {
                font-size: 27px;
                line-height: 1;
                margin-right: 16px;
                pointer-events: none;
                white-space: nowrap;
            }
            .hud-money-plus {
                display: inline-flex;
                align-items: baseline;
                font-size: 27px;
                line-height: 1;
                transition: transform 0.2s, filter 0.2s;
            }
            .money-sym {
                color: #01fc08;
                margin-right: 8px;
            }
            .money-zeros {
                color: #a2a2a2;
            }
            .money-val {
                color: #fefefe;
            }

            .money-gain-pulse {
                animation: moneyGainPulse 0.55s ease-out;
            }
            @keyframes moneyGainPulse {
                0% { transform: scale(1); }
                30% { transform: scale(1.06); filter: drop-shadow(0 0 10px rgba(1, 252, 8, 0.65)); }
                100% { transform: scale(1); }
            }

            .money-loss-pulse {
                animation: moneyLossPulse 0.55s ease-out;
            }
            @keyframes moneyLossPulse {
                0% { transform: scale(1); }
                30% { transform: scale(0.96); filter: drop-shadow(0 0 10px rgba(254, 25, 31, 0.65)); }
                100% { transform: scale(1); }
            }

            .diff-float-up {
                animation: floatDiffUp 1.6s cubic-bezier(0.2, 0.8, 0.2, 1) forwards;
            }
            @keyframes floatDiffUp {
                0% { opacity: 0; transform: translateY(8px) scale(0.9); }
                15% { opacity: 1; transform: translateY(0px) scale(1.04); }
                75% { opacity: 1; transform: translateY(-2px) scale(1); }
                100% { opacity: 0; transform: translateY(-10px) scale(0.96); }
            }
            .diff-float-down {
                animation: floatDiffDown 1.6s cubic-bezier(0.2, 0.8, 0.2, 1) forwards;
            }
            @keyframes floatDiffDown {
                0% { opacity: 0; transform: translateY(-8px) scale(0.9); }
                15% { opacity: 1; transform: translateY(0px) scale(1.04); }
                75% { opacity: 1; transform: translateY(2px) scale(1); }
                100% { opacity: 0; transform: translateY(10px) scale(0.96); }
            }

            /* �������� ������� ����� (total: +500�� / total: -200��) */
            .hud-daily-money {
                display: flex;
                justify-content: flex-end;
                align-items: center;
                gap: 5px;
                margin-top: 2px;
                margin-right: 5px;
                font-size: 16px;
                line-height: 1.1;
                flex-shrink: 0;
                transition: transform 0.2s ease;
            }
            .daily-label {
                color: #e0e0e0;
                letter-spacing: 0.4px;
            }
            .daily-val {
                color: #a2a2a2;
                transition: color 0.2s ease;
            }
            .daily-val.daily-pos {
                color: #01fc08;
            }
            .daily-val.daily-neg {
                color: #fe191f;
            }
            .daily-pop {
                animation: dailyPopAnim 0.35s cubic-bezier(0.175, 0.885, 0.32, 1.275);
            }
            @keyframes dailyPopAnim {
                0% { transform: scale(1); }
                45% { transform: scale(1.1); }
                100% { transform: scale(1); }
            }

            /* ���� ����� ������� */
            .hud-stars-area {
                display: flex;
                justify-content: space-between;
                align-items: center;
                width: 274px;
                height: 30px;
                margin-top: 3px;
                margin-right: 4px;
                flex-shrink: 0;
                opacity: 1;
                visibility: visible;
                transform: translateY(0) scale(1);
                transition: opacity 0.28s ease, transform 0.28s cubic-bezier(0.2, 0.8, 0.2, 1), visibility 0.28s;
            }
            .hud-stars-area.stars-hidden {
                opacity: 0 !important;
                visibility: hidden !important;
                transform: translateY(-6px) scale(0.95) !important;
                pointer-events: none;
            }
            .hud-star-svg {
                width: 30px;
                height: 29px;
                display: block;
                overflow: visible;
            }
            .hud-star-svg polygon {
                stroke: #000000;
                stroke-width: 2.3px;
                stroke-linejoin: round;
            }
            .star-active polygon {
                fill: #feb702;
            }
            .star-active {
                filter: drop-shadow(0 0 5px rgba(254, 183, 2, 0.45));
            }
            .star-inactive polygon {
                fill: #a4a4a2;
            }
            .star-pop {
                animation: starPopIn 0.38s cubic-bezier(0.175, 0.885, 0.32, 1.275) both !important;
            }
            @keyframes starPopIn {
                0% { transform: scale(0) rotate(-35deg); }
                70% { transform: scale(1.3) rotate(8deg); }
                100% { transform: scale(1) rotate(0deg); }
            }

            /* ======================================================================== */
            /* STYLE 2: Sleek Dark / Cyber Angular Gaming Theme                         */
            /* ======================================================================== */
            #my-custom-hud.hud-style-2 .hud-mult-badge {
                background: linear-gradient(135deg, #181d28 0%, #0d1017 100%);
                border: 2px solid #ffca28;
                outline: none;
                border-radius: 7px;
                box-shadow: 0 0 12px rgba(255, 202, 40, 0.35), inset 0 0 8px rgba(0,0,0,0.85);
                color: #fff9d2;
                transform: skewX(-12deg);
            }

            #my-custom-hud.hud-style-2 .hud-stats-text {
                background: rgba(12, 16, 24, 0.78);
                border: 1px solid rgba(0, 229, 255, 0.22);
                border-radius: 7px;
                padding: 4px 8px;
                box-shadow: 0 4px 14px rgba(0, 0, 0, 0.6);
                transform: skewX(-12deg);
            }
            /* skewX(-12deg) widens the box corners: keep the visible gap to the logo at 8px */
            #my-custom-hud.hud-style-2 .hud-stats-text { margin-right: 6px; }
            #my-custom-hud.hud-style-2 .hud-stat-row {
                transform: skewX(12deg);
            }
            #my-custom-hud.hud-style-2 .hud-stat-icon svg {
                fill: #00e5ff;
                filter: drop-shadow(0 0 4px rgba(0, 229, 255, 0.6));
            }
            #my-custom-hud.hud-style-2 .hud-stat-val {
                color: #e6f1ff;
                font-size: 18px;
                text-shadow: 0 0 8px rgba(0, 229, 255, 0.35), -1px -1px 0 #000, 1px 1px 0 #000;
            }

            #my-custom-hud.hud-style-2 .hud-server-name .title {
                color: #00e5ff;
                text-shadow: 0 0 12px rgba(0, 229, 255, 0.5), 0 2px 4px rgba(0, 0, 0, 0.9);
                letter-spacing: 2px;
            }
            #my-custom-hud.hud-style-2 .hud-server-name .subtitle {
                color: #cbd5e1;
                text-shadow: 0 2px 4px rgba(0,0,0,0.85);
            }
            #my-custom-hud.hud-style-2 .hud-level {
                color: #ffffff;
                text-shadow: 0 0 14px rgba(0, 229, 255, 0.4), 0 2px 6px rgba(0,0,0,0.85);
            }

            #my-custom-hud.hud-style-2 .hud-middle {
                gap: 12px;
            }
            #my-custom-hud.hud-style-2 .hud-weapon-box {
                background: linear-gradient(145deg, rgba(16, 20, 29, 0.94) 0%, rgba(8, 10, 15, 0.98) 100%);
                border: 2px solid rgba(0, 229, 255, 0.35);
                border-radius: 10px;
                transform: skewX(-12deg);
                box-shadow: 0 10px 28px rgba(0, 0, 0, 0.85), inset 0 0 14px rgba(0, 229, 255, 0.08), inset 0 1px 0 rgba(255, 255, 255, 0.15);
            }
            #my-custom-hud.hud-style-2 .hud-weapon-box img {
                transform: skewX(12deg) translate(3px, 1px);
                filter: drop-shadow(0 6px 12px rgba(0,0,0,0.85));
            }
            #my-custom-hud.hud-style-2 .hud-weapon-box.avatar-breathe img {
                animation: avatarBreatheAnim2 3.2s ease-in-out infinite alternate;
            }
            @keyframes avatarBreatheAnim2 {
                0% { transform: skewX(12deg) translate(3px, 1px) scale(1); }
                100% { transform: skewX(12deg) translate(3px, 1px) scale(1.05); }
            }
            #my-custom-hud.hud-style-2 .weapon-pop {
                animation: weaponPopIn2 0.28s cubic-bezier(0.175, 0.885, 0.32, 1.275) both !important;
            }
            @keyframes weaponPopIn2 {
                0% { transform: skewX(12deg) scale(0.7) rotate(-5deg); opacity: 0.4; }
                65% { transform: skewX(12deg) scale(1.1) rotate(2deg); opacity: 1; }
                100% { transform: skewX(12deg) scale(1) rotate(0deg); opacity: 1; }
            }
            #my-custom-hud.hud-style-2 .weapon-shoot {
                animation: weaponShootRecoil2 0.16s ease-out both !important;
            }
            @keyframes weaponShootRecoil2 {
                0% { transform: skewX(12deg) scale(1) rotate(0deg); }
                35% { transform: skewX(12deg) scale(1.08) translate(3px, -4px) rotate(4deg); }
                100% { transform: skewX(12deg) scale(1) rotate(0deg); }
            }
            #my-custom-hud.hud-style-2 .ammo-text {
                transform: skewX(12deg);
                bottom: 5px;
                font-size: 16px;
                font-family: 'Russo One', sans-serif;
                color: #e6f6ff;
                text-shadow: 0 0 8px rgba(0, 229, 255, 0.6), -1.5px -1.5px 0 #000, 1.5px -1.5px 0 #000, -1.5px 1.5px 0 #000, 1.5px 1.5px 0 #000;
            }

            #my-custom-hud.hud-style-2 .hud-bars {
                width: 172px;
            }
            #my-custom-hud.hud-style-2 .bar-wrapper {
                width: 172px;
                height: 20px;
                max-height: 20px;
                margin-bottom: 7px;
                transform: skewX(-12deg);
                transform-origin: center;
            }
            #my-custom-hud.hud-style-2 .bar-wrapper:last-child {
                margin-bottom: 0px;
            }
            #my-custom-hud.hud-style-2 .bar-wrapper.bar-hidden {
                max-height: 0px !important;
                height: 0px !important;
                margin-bottom: 0px !important;
                opacity: 0 !important;
                transform: skewX(-12deg) translateY(-6px) scaleY(0.3) !important;
            }
            #my-custom-hud.hud-style-2 .bar-container {
                background: rgba(9, 12, 18, 0.94);
                border: 1.5px solid rgba(255, 255, 255, 0.12);
                border-radius: 4px;
                box-shadow: inset 0 2px 6px rgba(0, 0, 0, 0.9), 0 4px 10px rgba(0,0,0,0.5);
            }
            #my-custom-hud.hud-style-2 .bar-hp-fill {
                background: linear-gradient(90deg, #00c853 0%, #00e676 50%, #76ff03 100%);
                box-shadow: 0 0 10px rgba(0, 230, 118, 0.45);
            }
            #my-custom-hud.hud-style-2 .bar-ar-fill {
                background: linear-gradient(90deg, #0070f3 0%, #00b4d8 50%, #90e0ef 100%);
                box-shadow: 0 0 10px rgba(0, 180, 216, 0.45);
            }
            #my-custom-hud.hud-style-2 .bar-hu-fill {
                background: linear-gradient(90deg, #ff6d00 0%, #ff9100 50%, #ffd600 100%);
                box-shadow: 0 0 10px rgba(255, 145, 0, 0.45);
            }
            #my-custom-hud.hud-style-2 .bar-st-fill {
                background: linear-gradient(90deg, #7c4dff 0%, #b388ff 50%, #ea80fc 100%);
                box-shadow: 0 0 10px rgba(179, 136, 255, 0.45);
            }
            #my-custom-hud.hud-style-2 .bar-text {
                transform: skewX(12deg) translateY(-52%);
                font-size: 13.5px;
                letter-spacing: 0.5px;
                color: #ffffff;
                text-shadow:
                    -1.5px -1.5px 0 #000,
                     1.5px -1.5px 0 #000,
                    -1.5px  1.5px 0 #000,
                     1.5px  1.5px 0 #000,
                     0 0 6px rgba(0,0,0,0.95);
            }

            #my-custom-hud.hud-style-2 .hud-money-area {
                margin-top: 7px;
            }
            #my-custom-hud.hud-style-2 .money-sym {
                color: #00e676;
                text-shadow: 0 0 10px rgba(0, 230, 118, 0.45);
            }
            #my-custom-hud.hud-style-2 .money-zeros {
                color: #4b5568;
            }
            #my-custom-hud.hud-style-2 .money-val {
                color: #ffffff;
                text-shadow: 0 0 10px rgba(0, 230, 118, 0.35);
            }
            #my-custom-hud.hud-style-2 .hud-daily-money {
                background: rgba(11, 15, 23, 0.88);
                border: 1px solid rgba(0, 229, 255, 0.25);
                border-radius: 5px;
                padding: 3px 10px;
                transform: skewX(-12deg);
                box-shadow: 0 4px 12px rgba(0,0,0,0.6);
                margin-top: 4px;
                align-self: flex-end;
            }
            #my-custom-hud.hud-style-2 .hud-daily-money span {
                transform: skewX(12deg);
                display: inline-block;
            }
            #my-custom-hud.hud-style-2 .daily-label {
                color: #94a3b8;
            }
            #my-custom-hud.hud-style-2 .daily-val.daily-pos {
                color: #00e676;
                text-shadow: 0 0 8px rgba(0, 230, 118, 0.5);
            }
            #my-custom-hud.hud-style-2 .daily-val.daily-neg {
                color: #ff334b;
                text-shadow: 0 0 8px rgba(255, 51, 75, 0.5);
            }

            #my-custom-hud.hud-style-2 .hud-stars-area {
                width: 260px;
                margin-top: 5px;
                margin-right: 6px;
            }
            #my-custom-hud.hud-style-2 .hud-star-svg {
                filter: drop-shadow(0 2px 5px rgba(0,0,0,0.8));
            }
            #my-custom-hud.hud-style-2 .hud-star-svg polygon {
                stroke: #0a0e17;
                stroke-width: 2px;
            }
            #my-custom-hud.hud-style-2 .star-active polygon {
                fill: #ffd700;
            }
            #my-custom-hud.hud-style-2 .star-active {
                filter: drop-shadow(0 0 10px rgba(255, 215, 0, 0.75));
            }
            #my-custom-hud.hud-style-2 .star-inactive polygon {
                fill: #1a2233;
            }


            
        /* ======================================================================== */
        /* HIDE DEFAULT ROUND SPEEDOMETER COMPLETELY                                */
        /* ======================================================================== */
        /* ======================================================================== */
        /* ENSURE NATIVE CEF MENUS (TAB / TIME / DIALOGS / NOTIFICATIONS) REMAIN VISIBLE */
        /* ======================================================================== */
        .hud,
        .hud__player-list,
        .hud__time,
        .hud-time-widget,
        .hud__payday,
        .hud__damage,
        .hud__item-notification,
        .main-menu,
        .modals-root {
            visibility: visible;
        }

        /* ======================================================================== */
        /* CUSTOM RECTANGULAR CYBER SPEEDOMETER CLUSTER                             */
        /* ======================================================================== */
        #my-custom-speedo {
            position: fixed;
            bottom: 30px;
            right: 35px;
            width: 330px;
            background: linear-gradient(145deg, rgba(14, 18, 28, 0.95) 0%, rgba(8, 10, 16, 0.98) 100%);
            border: 2px solid rgba(0, 229, 255, 0.35);
            border-radius: 12px;
            box-shadow: 0 14px 40px rgba(0, 0, 0, 0.88), inset 0 0 20px rgba(0, 229, 255, 0.08), inset 0 1px 0 rgba(255,255,255,0.18);
            transform: skewX(-10deg);
            transform-origin: bottom right;
            padding: 12px 16px 10px 16px;
            box-sizing: border-box;
            user-select: none;
            pointer-events: none;
            z-index: 0;
            font-family: 'Montserrat', sans-serif;
            color: #ffffff;
            display: flex;
            flex-direction: column;
            gap: 8px;
            transition: opacity 0.28s ease, transform 0.28s cubic-bezier(0.2, 0.8, 0.2, 1);
        }

        #my-custom-speedo.speedo-hidden {
            opacity: 0 !important;
            transform: skewX(-10deg) translateY(25px) scale(0.92) !important;
            pointer-events: none !important;
            visibility: hidden !important;
        }

        /* Top RPM / Acceleration Track */
        .speedo-top-bar {
            width: 100%;
            height: 6px;
            background: rgba(0, 0, 0, 0.7);
            border-radius: 3px;
            overflow: hidden;
            border: 1px solid rgba(255, 255, 255, 0.12);
        }
        .speedo-rpm-fill {
            height: 100%;
            width: 0%;
            background: linear-gradient(90deg, #00e5ff 0%, #00ff88 60%, #ff334b 100%);
            box-shadow: 0 0 10px rgba(0, 229, 255, 0.85);
        }

        /* Main Center Speed Area */
        .speedo-center {
            display: flex;
            align-items: center;
            justify-content: space-between;
            width: 100%;
            padding: 2px 4px;
            box-sizing: border-box;
        }

        .speedo-turn-left, .speedo-turn-right {
            font-size: 18px;
            color: rgba(255, 255, 255, 0.18);
            transform: skewX(10deg);
            transition: color 0.12s, filter 0.12s;
        }
        .speedo-turn-active {
            color: #ffd700 !important;
            filter: drop-shadow(0 0 8px #ffd700) !important;
        }

        .speedo-main-speed {
            display: flex;
            align-items: baseline;
            justify-content: center;
            gap: 10px;
            transform: skewX(10deg);
        }
        .speedo-speed-digits {
            font-family: 'Russo One', sans-serif;
            font-size: 58px;
            line-height: 0.95;
            color: #ffffff;
            font-style: italic;
            text-shadow:
                0 0 20px rgba(0, 229, 255, 0.65),
                -2px -2px 0 #000,
                 2px -2px 0 #000,
                -2px  2px 0 #000,
                 2px  2px 0 #000;
            letter-spacing: 1px;
            min-width: 110px;
            text-align: right;
        }

        .speedo-unit-group {
            display: flex;
            flex-direction: column;
            align-items: flex-start;
            line-height: 1.05;
        }
        .speedo-unit-text {
            font-family: 'Montserrat', sans-serif;
            font-weight: 900;
            font-size: 16px;
            color: #00e5ff;
            letter-spacing: 1.2px;
            text-shadow: 0 0 8px rgba(0, 229, 255, 0.6);
        }
        .speedo-mileage-text {
            font-family: 'Montserrat', sans-serif;
            font-weight: 700;
            font-size: 12px;
            color: #94a3b8;
            margin-top: 2px;
            letter-spacing: 0.5px;
        }

        /* Bottom Status Bars (HP & Fuel) */
        .speedo-bottom-bars {
            display: flex;
            justify-content: space-between;
            gap: 12px;
            width: 100%;
        }
        .speedo-stat-block {
            flex: 1;
            display: flex;
            flex-direction: column;
            gap: 3px;
            transform: skewX(10deg);
        }
        .speedo-stat-label {
            display: flex;
            align-items: center;
            gap: 5px;
            font-size: 13px;
            line-height: 1;
        }
        .speedo-stat-icon {
            font-size: 13px;
        }
        .speedo-stat-num {
            font-family: 'Russo One', sans-serif;
            font-size: 14px;
            color: #ffffff;
            text-shadow: -1px -1px 0 #000, 1px 1px 0 #000;
        }
        .speedo-stat-tag {
            font-size: 10px;
            font-weight: 800;
            color: #94a3b8;
        }

        .speedo-bar-track {
            width: 100%;
            height: 7px;
            background: rgba(0, 0, 0, 0.7);
            border: 1px solid rgba(255, 255, 255, 0.12);
            border-radius: 3px;
            overflow: hidden;
        }
        .speedo-bar-fill {
            height: 100%;
            width: 100%;
            transition: width 0.25s cubic-bezier(0.4, 0, 0.2, 1);
        }
        .speedo-hp-fill {
            background: linear-gradient(90deg, #00c853 0%, #00e676 60%, #76ff03 100%);
            box-shadow: 0 0 8px rgba(0, 230, 118, 0.5);
        }
        .speedo-fuel-fill {
            background: linear-gradient(90deg, #0070f3 0%, #00b4d8 60%, #90e0ef 100%);
            box-shadow: 0 0 8px rgba(0, 180, 216, 0.5);
        }

        /* Indicators Panel */
        .speedo-indicators {
            display: flex;
            justify-content: space-around;
            align-items: center;
            background: rgba(10, 14, 22, 0.75);
            border: 1px solid rgba(0, 229, 255, 0.2);
            border-radius: 6px;
            padding: 4px 8px;
            width: 100%;
            box-sizing: border-box;
            transform: skewX(10deg);
        }
        .speedo-ind-item {
            display: flex;
            align-items: center;
            gap: 4px;
            color: rgba(255, 255, 255, 0.25);
            font-size: 10px;
            font-weight: 800;
            letter-spacing: 0.5px;
            transition: color 0.18s, filter 0.18s;
        }
        .speedo-ind-item svg {
            width: 13px;
            height: 13px;
            fill: currentColor;
            display: block;
        }
        .speedo-ind-active-door {
            color: #00e676 !important;
            filter: drop-shadow(0 0 6px rgba(0, 230, 118, 0.8)) !important;
        }
        .speedo-ind-active-lights {
            color: #00b4d8 !important;
            filter: drop-shadow(0 0 6px rgba(0, 180, 216, 0.8)) !important;
        }
        .speedo-ind-active-engine {
            color: #ff334b !important;
            filter: drop-shadow(0 0 6px rgba(255, 51, 75, 0.8)) !important;
        }


        /* ======================================================================== */
        /* SPEEDOMETER: STYLE 1 (GT SPORT DASHBOARD / MINIMAL INSTRUMENT CLUSTER)   */
        /* ======================================================================== */
        #my-custom-speedo.speedo-style-1,
        body.hud-style-1 #my-custom-speedo {
            transform: none !important;
            border-radius: 8px !important;
            border: 2px solid #2e384d !important;
            background: linear-gradient(180deg, #151922 0%, #0c0e14 100%) !important;
            box-shadow: 0 10px 28px rgba(0, 0, 0, 0.85), inset 0 1px 0 rgba(255, 255, 255, 0.1) !important;
            width: 320px !important;
            padding: 10px 14px 10px 14px !important;
            gap: 7px !important;
        }

        #my-custom-speedo.speedo-style-1.speedo-hidden,
        body.hud-style-1 #my-custom-speedo.speedo-hidden {
            transform: translateY(20px) scale(0.95) !important;
            opacity: 0 !important;
            visibility: hidden !important;
        }

        /* Style 1: Segmented LED Tachometer Bar */
        #my-custom-speedo.speedo-style-1 .speedo-top-bar,
        body.hud-style-1 #my-custom-speedo .speedo-top-bar {
            height: 7px !important;
            background: #090c12 !important;
            border: 1px solid #222938 !important;
            border-radius: 2px !important;
        }
        #my-custom-speedo.speedo-style-1 .speedo-rpm-fill,
        body.hud-style-1 #my-custom-speedo .speedo-rpm-fill {
            background: repeating-linear-gradient(90deg, #f59e0b 0px, #f59e0b 8px, #0b0e14 8px, #0b0e14 11px) !important;
            box-shadow: 0 0 8px rgba(245, 158, 11, 0.5) !important;
        }

        /* Style 1: Upright, Non-skewed Center Speed */
        #my-custom-speedo.speedo-style-1 .speedo-center,
        body.hud-style-1 #my-custom-speedo .speedo-center {
            padding: 0 2px !important;
        }
        #my-custom-speedo.speedo-style-1 .speedo-main-speed,
        body.hud-style-1 #my-custom-speedo .speedo-main-speed {
            transform: none !important;
            gap: 8px !important;
        }
        #my-custom-speedo.speedo-style-1 .speedo-speed-digits,
        body.hud-style-1 #my-custom-speedo .speedo-speed-digits {
            font-style: normal !important;
            font-family: 'Montserrat', sans-serif !important;
            font-weight: 900 !important;
            font-size: 54px !important;
            color: #ffffff !important;
            text-shadow:
                -2px -2px 0 #000,
                 2px -2px 0 #000,
                -2px  2px 0 #000,
                 2px  2px 0 #000,
                 0 2px 6px rgba(0, 0, 0, 0.9) !important;
            min-width: 95px !important;
        }
        #my-custom-speedo.speedo-style-1 .speedo-turn-left,
        #my-custom-speedo.speedo-style-1 .speedo-turn-right,
        body.hud-style-1 #my-custom-speedo .speedo-turn-left,
        body.hud-style-1 #my-custom-speedo .speedo-turn-right {
            transform: none !important;
            font-size: 16px !important;
            color: rgba(255, 255, 255, 0.2) !important;
        }
        #my-custom-speedo.speedo-style-1 .speedo-turn-active,
        body.hud-style-1 #my-custom-speedo .speedo-turn-active {
            color: #f59e0b !important;
            filter: drop-shadow(0 0 6px #f59e0b) !important;
        }

        #my-custom-speedo.speedo-style-1 .speedo-unit-text,
        body.hud-style-1 #my-custom-speedo .speedo-unit-text {
            color: #cbd5e1 !important;
            font-size: 14px !important;
            font-weight: 800 !important;
            text-shadow: 0 1px 2px rgba(0, 0, 0, 0.6) !important;
        }
        #my-custom-speedo.speedo-style-1 .speedo-mileage-text,
        body.hud-style-1 #my-custom-speedo .speedo-mileage-text {
            color: #718096 !important;
            font-size: 11px !important;
        }

        /* Style 1: Bottom Bars (Straight, Golden Amber HP & Emerald Fuel) */
        #my-custom-speedo.speedo-style-1 .speedo-stat-block,
        body.hud-style-1 #my-custom-speedo .speedo-stat-block {
            transform: none !important;
        }
        #my-custom-speedo.speedo-style-1 .speedo-bar-track,
        body.hud-style-1 #my-custom-speedo .speedo-bar-track {
            height: 6px !important;
            background: #090c12 !important;
            border: 1px solid #222938 !important;
            border-radius: 2px !important;
        }
        #my-custom-speedo.speedo-style-1 .speedo-hp-fill,
        body.hud-style-1 #my-custom-speedo .speedo-hp-fill {
            background: linear-gradient(90deg, #d97706 0%, #f59e0b 100%) !important;
            box-shadow: 0 0 6px rgba(245, 158, 11, 0.4) !important;
        }
        #my-custom-speedo.speedo-style-1 .speedo-fuel-fill,
        body.hud-style-1 #my-custom-speedo .speedo-fuel-fill {
            background: linear-gradient(90deg, #15803d 0%, #22c55e 100%) !important;
            box-shadow: 0 0 6px rgba(34, 197, 94, 0.4) !important;
        }
        #my-custom-speedo.speedo-style-1 .speedo-stat-label,
        body.hud-style-1 #my-custom-speedo .speedo-stat-label {
            font-size: 12px !important;
        }
        #my-custom-speedo.speedo-style-1 .speedo-stat-num,
        body.hud-style-1 #my-custom-speedo .speedo-stat-num {
            font-family: 'Montserrat', sans-serif !important;
            font-weight: 800 !important;
            font-size: 13px !important;
        }

        /* Style 1: Indicators Rack (Flat Clean Cockpit) */
        #my-custom-speedo.speedo-style-1 .speedo-indicators,
        body.hud-style-1 #my-custom-speedo .speedo-indicators {
            transform: none !important;
            background: #090b10 !important;
            border: 1px solid #1f2737 !important;
            border-radius: 4px !important;
            padding: 3px 6px !important;
        }
        #my-custom-speedo.speedo-style-1 .speedo-ind-item,
        body.hud-style-1 #my-custom-speedo .speedo-ind-item {
            font-size: 9px !important;
            font-weight: 700 !important;
            letter-spacing: 0.3px !important;
            color: rgba(255, 255, 255, 0.2) !important;
        }
        #my-custom-speedo.speedo-style-1 .speedo-ind-active-door,
        body.hud-style-1 #my-custom-speedo .speedo-ind-active-door {
            color: #22c55e !important;
            filter: drop-shadow(0 0 5px rgba(34, 197, 94, 0.7)) !important;
        }
        #my-custom-speedo.speedo-style-1 .speedo-ind-active-lights,
        body.hud-style-1 #my-custom-speedo .speedo-ind-active-lights {
            color: #38bdf8 !important;
            filter: drop-shadow(0 0 5px rgba(56, 189, 248, 0.7)) !important;
        }
        #my-custom-speedo.speedo-style-1 .speedo-ind-active-engine,
        body.hud-style-1 #my-custom-speedo .speedo-ind-active-engine {
            color: #ef4444 !important;
            filter: drop-shadow(0 0 5px rgba(239, 68, 68, 0.7)) !important;
        }


        /* ======================================================================== */
        /* COMPACT SPEEDOMETER MODE (/shud command)                                 */
        /* Rearranged horizontal layout: -65% height reduction                      */
        /* ======================================================================== */
        #my-custom-speedo.speedo-compact {
            display: grid !important;
            grid-template-columns: 82px 1fr 58px !important;
            grid-template-rows: auto auto !important;
            grid-template-areas:
                "top top top"
                "left center right" !important;
            width: 310px !important;
            padding: 6px 10px 8px 10px !important;
            gap: 4px 6px !important;
            height: auto !important;
            bottom: 20px !important;
            right: 25px !important;
        }

        #my-custom-speedo.speedo-compact .speedo-top-bar {
            grid-area: top !important;
            height: 4px !important;
            margin-bottom: 2px !important;
        }

        /* Left: Stacked micro HP & Fuel bars */
        #my-custom-speedo.speedo-compact .speedo-bottom-bars {
            grid-area: left !important;
            flex-direction: column !important;
            justify-content: center !important;
            gap: 4px !important;
            width: 82px !important;
        }
        #my-custom-speedo.speedo-compact .speedo-stat-block {
            gap: 1px !important;
        }
        #my-custom-speedo.speedo-compact .speedo-stat-label {
            font-size: 10px !important;
            gap: 3px !important;
        }
        #my-custom-speedo.speedo-compact .speedo-stat-icon {
            font-size: 10px !important;
        }
        #my-custom-speedo.speedo-compact .speedo-stat-num {
            font-size: 11px !important;
        }
        #my-custom-speedo.speedo-compact .speedo-stat-tag {
            font-size: 8.5px !important;
        }
        #my-custom-speedo.speedo-compact .speedo-bar-track {
            height: 4px !important;
            border-radius: 2px !important;
        }

        /* Center: Compact speed digits + KM/H + Mileage */
        #my-custom-speedo.speedo-compact .speedo-center {
            grid-area: center !important;
            padding: 0 !important;
            justify-content: center !important;
            gap: 4px !important;
        }
        #my-custom-speedo.speedo-compact .speedo-main-speed {
            gap: 6px !important;
        }
        #my-custom-speedo.speedo-compact .speedo-speed-digits {
            font-size: 42px !important;
            line-height: 0.9 !important;
            min-width: 65px !important;
        }
        #my-custom-speedo.speedo-compact .speedo-unit-text {
            font-size: 12px !important;
            letter-spacing: 0.8px !important;
        }
        #my-custom-speedo.speedo-compact .speedo-mileage-text {
            font-size: 9.5px !important;
            margin-top: 1px !important;
        }
        #my-custom-speedo.speedo-compact .speedo-turn-left,
        #my-custom-speedo.speedo-compact .speedo-turn-right {
            font-size: 13px !important;
        }


        /* Five sequential LED sections, tail to arrowhead. */
        #my-custom-speedo .speedo-turn-left,
        #my-custom-speedo .speedo-turn-right {
            width: 30px; height: 20px; flex: 0 0 30px;
            display: flex; align-items: center; justify-content: center;
        }
        #my-custom-speedo .speedo-turn-left svg,
        #my-custom-speedo .speedo-turn-right svg {
            width: 100%; height: 100%; overflow: visible;
        }
        #my-custom-speedo .speedo-turn-left svg { transform: rotate(180deg); }
        #my-custom-speedo.speedo-compact .speedo-turn-left,
        #my-custom-speedo.speedo-compact .speedo-turn-right {
            width: 26px; height: 18px; flex-basis: 26px;
        }
        #my-custom-speedo .turn-section { opacity: .22; }
        #my-custom-speedo .speedo-turn-active .turn-section-1 {
            animation: turn-sequence-1 1.8s ease-in-out infinite !important;
        }
        @keyframes turn-sequence-1 {
            0%, 5% { opacity: .12; }
            15%, 76% { opacity: 1; }
            92%, 100% { opacity: .12; }
        }
        #my-custom-speedo .speedo-turn-active .turn-section-2 {
            animation: turn-sequence-2 1.8s ease-in-out infinite !important;
        }
        @keyframes turn-sequence-2 {
            0%, 17% { opacity: .12; }
            27%, 76% { opacity: 1; }
            92%, 100% { opacity: .12; }
        }
        #my-custom-speedo .speedo-turn-active .turn-section-3 {
            animation: turn-sequence-3 1.8s ease-in-out infinite !important;
        }
        @keyframes turn-sequence-3 {
            0%, 29% { opacity: .12; }
            39%, 76% { opacity: 1; }
            92%, 100% { opacity: .12; }
        }
        #my-custom-speedo .speedo-turn-active .turn-section-4 {
            animation: turn-sequence-4 1.8s ease-in-out infinite !important;
        }
        @keyframes turn-sequence-4 {
            0%, 41% { opacity: .12; }
            51%, 76% { opacity: 1; }
            92%, 100% { opacity: .12; }
        }
        #my-custom-speedo .speedo-turn-active .turn-section-5 {
            animation: turn-sequence-5 1.8s ease-in-out infinite !important;
        }
        @keyframes turn-sequence-5 {
            0%, 53% { opacity: .12; }
            63%, 76% { opacity: 1; }
            92%, 100% { opacity: .12; }
        }
        #my-custom-speedo.speedo-hidden .speedo-turn-active .turn-section {
            animation: none !important;
        }

        /* Right: Compact vertical indicators column */
        #my-custom-speedo.speedo-compact .speedo-indicators {
            grid-area: right !important;
            flex-direction: column !important;
            justify-content: space-evenly !important;
            align-items: center !important;
            gap: 2px !important;
            padding: 2px 4px !important;
            width: 58px !important;
            background: rgba(8, 11, 16, 0.6) !important;
            border: 1px solid rgba(255, 255, 255, 0.08) !important;
            border-radius: 4px !important;
        }
        #my-custom-speedo.speedo-compact .speedo-ind-item {
            font-size: 7.5px !important;
            gap: 2px !important;
        }
        #my-custom-speedo.speedo-compact .speedo-ind-item span {
            display: none !important;
        }
        #my-custom-speedo.speedo-compact .speedo-ind-item svg {
            width: 13px !important;
            height: 13px !important;
        }

        /* Compact Style 1 overrides */
        #my-custom-speedo.speedo-style-1.speedo-compact,
        body.hud-style-1 #my-custom-speedo.speedo-compact {
            transform: none !important;
            width: 300px !important;
            border: 1.5px solid #2e384d !important;
            border-radius: 6px !important;
        }
        #my-custom-speedo.speedo-style-1.speedo-compact .speedo-indicators,
        body.hud-style-1 #my-custom-speedo.speedo-compact .speedo-indicators {
            border: 1px solid #1a2230 !important;
            background: #090b10 !important;
        }

        /* Compact Style 2 overrides */
        #my-custom-speedo.speedo-style-2.speedo-compact,
        body.hud-style-2 #my-custom-speedo.speedo-compact {
            transform: skewX(-10deg) !important;
            width: 310px !important;
            border: 1.5px solid rgba(0, 229, 255, 0.35) !important;
            border-radius: 8px !important;
        }
        #my-custom-speedo.speedo-style-2.speedo-compact .speedo-indicators {
            border: 1px solid rgba(0, 229, 255, 0.18) !important;
            background: rgba(10, 14, 22, 0.6) !important;
        }


        /* Bounded cluster layout: grid tracks may shrink, content cannot widen them. */
        #my-custom-speedo#my-custom-speedo {
            width: 350px !important;
            max-width: calc(100vw - 50px);
            padding: 10px 12px !important;
            overflow: hidden;
            box-sizing: border-box;
        }
        #my-custom-speedo#my-custom-speedo * { box-sizing: border-box; min-width: 0; }
        #my-custom-speedo#my-custom-speedo .speedo-top-bar {
            width: 100% !important; min-width: 0; max-width: 100%;
            height: 5px !important; margin: 0 !important; overflow: hidden;
        }
        #my-custom-speedo#my-custom-speedo .speedo-rpm-fill {
            max-width: 100%; min-width: 0; border-radius: inherit;
        }
        #my-custom-speedo#my-custom-speedo .speedo-center {
            display: grid !important;
            grid-template-columns: 24px minmax(0, 1fr) 24px;
            gap: 4px !important; padding: 0 !important;
            width: 100%; align-items: center;
        }
        #my-custom-speedo#my-custom-speedo .speedo-main-speed {
            min-width: 0 !important; width: 100%; gap: 5px !important;
            transform: none !important;
        }
        #my-custom-speedo#my-custom-speedo .speedo-speed-digits {
            min-width: 0 !important; font-size: 50px !important;
            letter-spacing: 0 !important; line-height: 1 !important;
            text-align: center; white-space: nowrap;
            font-variant-numeric: tabular-nums;
        }
        #my-custom-speedo#my-custom-speedo .speedo-turn-left,
        #my-custom-speedo#my-custom-speedo .speedo-turn-right {
            width: 24px; height: 18px; transform: none !important;
        }
        #my-custom-speedo#my-custom-speedo .speedo-mileage-text {
            white-space: nowrap; font-size: 9px !important; letter-spacing: 0 !important;
        }
        #my-custom-speedo#my-custom-speedo .speedo-bottom-bars {
            width: 100% !important; min-width: 0;
        }
        #my-custom-speedo#my-custom-speedo .speedo-stat-block { transform: none !important; }
        #my-custom-speedo#my-custom-speedo .speedo-indicators {
            width: 100% !important; min-width: 0; transform: none !important;
        }
        #my-custom-speedo#my-custom-speedo.speedo-compact {
            display: grid !important;
            grid-template-columns: 72px minmax(0, 1fr) 28px !important;
            grid-template-rows: 5px minmax(76px, auto) !important;
            grid-template-areas: "top top top" "left center right" !important;
            gap: 7px 8px !important;
        }
        #my-custom-speedo#my-custom-speedo.speedo-compact .speedo-main-speed {
            flex-direction: column; align-items: center; justify-content: center;
            gap: 1px !important;
        }
        #my-custom-speedo#my-custom-speedo.speedo-compact .speedo-speed-digits {
            font-size: 52px !important;
        }
        #my-custom-speedo#my-custom-speedo.speedo-compact .speedo-unit-group {
            align-items: center; gap: 2px;
        }
        #my-custom-speedo#my-custom-speedo.speedo-compact .speedo-unit-text {
            font-size: 10px !important; letter-spacing: 1px !important;
        }
        #my-custom-speedo#my-custom-speedo.speedo-compact .speedo-bottom-bars {
            gap: 8px !important; align-self: center;
        }
        #my-custom-speedo#my-custom-speedo.speedo-compact .speedo-stat-label {
            gap: 2px !important; white-space: nowrap;
        }
        #my-custom-speedo#my-custom-speedo.speedo-compact .speedo-indicators {
            height: 62px; padding: 5px 3px !important; gap: 4px !important;
            align-self: center; justify-content: space-between !important;
        }
        #my-custom-speedo#my-custom-speedo.speedo-compact .speedo-ind-item svg {
            width: 14px !important; height: 14px !important; flex-shrink: 0;
        }


        ${gtFont}
        #my-custom-hud#my-custom-hud .hud-top,
        #my-custom-hud#my-custom-hud .hud-top *,
        #my-custom-hud#my-custom-hud .hud-middle,
        #my-custom-hud#my-custom-hud .hud-middle *,
        #my-custom-hud#my-custom-hud .hud-stars-area,
        #my-custom-hud#my-custom-hud .hud-stars-area * {
            font-family: ${gtFontNames} !important;
            font-weight: 400 !important;
        }


        #my-custom-speedo#my-custom-speedo {
            right: 24px !important; bottom: 24px !important;
        }
        @media (max-height: 800px) {
            #my-custom-speedo#my-custom-speedo { right: 18px !important; bottom: 18px !important; }
        }
        #my-custom-speedo#my-custom-speedo.speedo-style-2 { right: 44px !important; }
        @media (max-height: 800px) {
            #my-custom-speedo#my-custom-speedo.speedo-style-2 { right: 38px !important; }
        }


        /* Compact visual footprint, preserving the tested internal layout. */
        #my-custom-speedo#my-custom-speedo {
            transform-origin: bottom right !important;
            transform: scale(.8) !important;
        }
        #my-custom-speedo#my-custom-speedo.speedo-style-2 {
            transform: scale(.8) skewX(-10deg) !important;
        }
        #my-custom-speedo#my-custom-speedo.speedo-hidden {
            transform: translateY(20px) scale(.76) !important;
        }
        #my-custom-speedo#my-custom-speedo.speedo-style-2.speedo-hidden {
            transform: translateY(16px) scale(.76) !important;
        }


        /* Soft compact dashboard: straight frame, rounded details, subdued glow. */
        #my-custom-speedo#my-custom-speedo,
        #my-custom-speedo#my-custom-speedo.speedo-style-1,
        #my-custom-speedo#my-custom-speedo.speedo-style-2 {
            transform: scale(.8) !important;
            border-radius: 16px !important;
            border: 1px solid rgba(96, 177, 188, .3) !important;
            background: linear-gradient(145deg, rgba(17,23,30,.94), rgba(9,14,20,.96)) !important;
            box-shadow: 0 5px 18px rgba(0,0,0,.32), inset 0 1px 0 rgba(255,255,255,.045) !important;
            right: 24px !important;
            padding: 12px 14px !important;
        }
        #my-custom-speedo#my-custom-speedo.speedo-hidden {
            transform: translateY(16px) scale(.76) !important;
        }
        #my-custom-speedo#my-custom-speedo .speedo-top-bar {
            height: 3px !important; border: 0 !important;
            border-radius: 8px !important; background: rgba(255,255,255,.07) !important;
        }
        #my-custom-speedo#my-custom-speedo .speedo-rpm-fill { box-shadow: none !important; }
        #my-custom-speedo#my-custom-speedo .speedo-indicators {
            border-radius: 9px !important; border: 0 !important;
            background: rgba(255,255,255,.035) !important; box-shadow: none !important;
        }
        #my-custom-speedo#my-custom-speedo .speedo-bar-track {
            border-radius: 6px !important; border: 0 !important;
        }
        #my-custom-speedo#my-custom-speedo .speedo-bar-fill { border-radius: 6px; box-shadow: none !important; }
        #my-custom-speedo#my-custom-speedo .speedo-turn-active { filter: drop-shadow(0 0 3px rgba(255,196,70,.45)) !important; }
        #my-custom-speedo#my-custom-speedo .speedo-ind-item { filter: none !important; }


        #my-custom-speedo#my-custom-speedo .speedo-stat-block.speedo-warning {
            background: rgba(255, 65, 65, .12); border-radius: 5px;
            animation: speedo-warning-breathe 2s ease-in-out infinite !important;
        }
        #my-custom-speedo#my-custom-speedo .speedo-warning .speedo-stat-num,
        #my-custom-speedo#my-custom-speedo .speedo-warning .speedo-stat-tag { color: #ff7b78 !important; }
        #my-custom-speedo#my-custom-speedo .speedo-warning .speedo-bar-fill {
            background: #ff5656 !important;
        }
        #my-custom-speedo#my-custom-speedo .speedo-warning .speedo-stat-icon {
            color: #ff7777; font-family: sans-serif !important;
        }
        @keyframes speedo-warning-breathe { 0%,100% { opacity: 1; } 50% { opacity: .65; } }
        #my-custom-speedo#my-custom-speedo.speedo-hidden .speedo-warning { animation: none !important; }
        @media (prefers-reduced-motion: reduce) {
            #my-custom-speedo#my-custom-speedo .speedo-stat-block.speedo-warning { animation: none !important; }
        }


        #arizona-vehicle-notice {
            position: fixed; left: 62%; top: 43%; transform: translate(-50%, -40%);
            width: 300px; max-width: 34vw; box-sizing: border-box;
            padding: 16px 18px; border-radius: 12px;
            border: 1px solid rgba(255,150,100,.35); border-left: 4px solid #ff9c54;
            background: rgba(18,22,29,.94); box-shadow: 0 8px 28px rgba(0,0,0,.35);
            color: #fff; font: 700 14px/1.5 'Montserrat', sans-serif;
            pointer-events: none; z-index: 0; opacity: 0; visibility: hidden;
            transition: opacity .25s ease, transform .25s ease, visibility .25s;
        }
        #arizona-vehicle-notice.notice-visible {
            opacity: 1; visibility: visible; transform: translate(-50%, -50%);
        }
        #arizona-vehicle-notice .notice-title { color: #ffb570; font-size: 17px; margin-bottom: 6px; }
        #arizona-vehicle-notice .notice-line { margin-top: 3px; }
        @media (prefers-reduced-motion: reduce) { #arizona-vehicle-notice { transition: none; } }


        /* GomezTools: compact vehicle-health card. */
        #gt-car-alert {
            --gt-ca-accent: #69b8c1;
            --gt-ca-border: rgba(105,184,193,.34);
            --gt-ca-glow: rgba(105,184,193,.13);
            position: fixed; right: 24px; bottom: 220px; z-index: 0;
            display: flex; align-items: center; gap: 13px;
            width: 320px; max-width: calc(100vw - 32px); min-height: 76px;
            box-sizing: border-box; padding: 13px 16px;
            border: 1px solid var(--gt-ca-border); border-radius: 14px;
            background: linear-gradient(145deg, rgba(24,29,37,.97), rgba(12,16,23,.97));
            box-shadow: 0 8px 24px rgba(0,0,0,.34), 0 0 18px var(--gt-ca-glow), inset 0 1px 0 rgba(255,255,255,.045);
            color: #f0f2f5; font: 600 14px/1.35 'Montserrat', sans-serif;
            pointer-events: none; opacity: 0; visibility: hidden;
            transform: translateY(8px) scale(.985);
            transition: opacity .22s ease, transform .28s cubic-bezier(.2,.8,.2,1), visibility .22s;
        }
        #gt-car-alert.gt-visible { opacity: 1; visibility: visible; transform: translateY(0) scale(1); }
        #gt-car-alert .gt-car-alert-icon {
            display: flex; align-items: center; justify-content: center; flex: 0 0 42px; height: 42px;
            border: 1px solid var(--gt-ca-border); border-radius: 12px;
            color: var(--gt-ca-accent); background: var(--gt-ca-glow);
        }
        #gt-car-alert .gt-car-alert-icon svg { width: 25px; height: 25px; fill: none; stroke: currentColor; stroke-width: 1.7; stroke-linecap: round; stroke-linejoin: round; }
        #gt-car-alert .gt-car-alert-body { flex: 1; min-width: 0; }
        #gt-car-alert .gt-car-alert-top { display: flex; align-items: center; justify-content: space-between; gap: 12px; margin-bottom: 9px; }
        #gt-car-alert .gt-car-alert-title { color: #f0f2f5; font-size: 14px; font-weight: 700; white-space: nowrap; }
        #gt-car-alert .gt-car-alert-value { color: var(--gt-ca-accent); font: 700 13px/1 'Montserrat', sans-serif; white-space: nowrap; }
        #gt-car-alert .gt-car-alert-track { height: 5px; width: 100%; overflow: hidden; border-radius: 8px; background: rgba(255,255,255,.09); }
        #gt-car-alert .gt-car-alert-fill { display: block; height: 100%; width: 100%; border-radius: inherit; background: linear-gradient(90deg, var(--gt-ca-accent), rgba(255,255,255,.82)); transition: width .22s ease; }
        @media (prefers-reduced-motion: reduce) { #gt-car-alert { transition: none; } }


        /* Match the rounded dashboard, with a vivid red warning accent. */
        #arizona-vehicle-notice {
            padding: 24px 18px 17px; border-radius: 16px;
            border: 1px solid rgba(255,37,74,.7);
            background: linear-gradient(145deg, rgba(24,18,27,.97), rgba(9,14,20,.97));
            box-shadow: 0 8px 24px rgba(0,0,0,.4), 0 0 18px rgba(255,20,65,.3);
            transform: translate(-50%, -35%) scale(.96);
            transition: opacity .32s ease, transform .36s cubic-bezier(.2,.8,.2,1), visibility .32s;
        }
        #arizona-vehicle-notice::before {
            content: ''; position: absolute; top: 10px; left: 14px; right: 14px;
            height: 3px; border-radius: 6px;
            background: linear-gradient(90deg,#ff1249,#ff5168 65%,rgba(255,18,73,.15));
            box-shadow: 0 0 10px rgba(255,18,73,.8);
        }
        #arizona-vehicle-notice .notice-title {
            color: #ff5279; font-size: 16px;
            text-shadow: 0 0 12px rgba(255,18,73,.6);
        }
        #arizona-vehicle-notice .notice-line { color: #f3e9ed; font-size: 13px; line-height: 1.55; }
        #arizona-vehicle-notice.notice-visible {
            transform: translate(-50%, -50%) scale(1);
            animation: vehicle-notice-glow 2.2s ease-in-out infinite;
        }
        @keyframes vehicle-notice-glow {
            0%,100% { box-shadow: 0 8px 24px rgba(0,0,0,.4), 0 0 14px rgba(255,18,73,.35), inset 0 0 10px rgba(255,18,73,.035); }
            50% { box-shadow: 0 8px 24px rgba(0,0,0,.4), 0 0 28px rgba(255,18,73,.65), inset 0 0 18px rgba(255,18,73,.09); }
        }
        @media (prefers-reduced-motion: reduce) {
            #arizona-vehicle-notice { transition: none; }
            #arizona-vehicle-notice.notice-visible { animation: none; }
        }

        #my-custom-hud #hud-green-zone {
            display: none; align-self: flex-end; margin-top: 4px;
            padding: 4px 9px; border-radius: 6px; border: 1px solid rgba(72,235,144,.4);
            color: #72f5ae; background: rgba(10,28,23,.9);
            font: 700 12px/1.3 'Montserrat', sans-serif;
            box-shadow: 0 0 10px rgba(40,220,120,.12);
        }
        canvas.arz-snow { display: none; }
        #my-custom-hud.arz-winter > canvas.arz-snow.snow-on,
        #my-custom-speedo.arz-winter:not(.speedo-hidden) > canvas.arz-snow.snow-on {
            display: block; position: absolute; left: 0; top: 0; width: 100%; height: 100%;
            border-radius: inherit; pointer-events: none; z-index: 8;
        }
        #my-custom-hud.arz-winter .hud-stats-text,
        #my-custom-hud.arz-winter .hud-mult-badge,
        #my-custom-hud.arz-winter .hud-weapon-box,
        #my-custom-hud.arz-winter .hud-daily-money,
        #my-custom-speedo#my-custom-speedo.arz-winter {
            background: linear-gradient(153deg, #426477, #183448 35%, #101e32 78%, #233646) !important;
            border-color: #90becf !important; border-top-color: #e2fbff !important;
            box-shadow: inset 0 2px 0 #c9f2ff55, 0 4px 12px #07122188 !important;
        }
        #my-custom-hud.arz-winter .hud-server-name .title,
        #my-custom-hud.arz-winter .money-val, #my-custom-hud.arz-winter .hud-level,
        #my-custom-speedo.arz-winter .speedo-speed-digits {
            color: #f3fcff; text-shadow: 0 2px 3px #0a2032, 0 0 7px #a5deff77;
        }
        #my-custom-hud.arz-winter .hud-server-name .title::before {
            content: '\\2744'; color: #b8eaff; margin-right: .22em; font-family: sans-serif;
        }
        #my-custom-hud.arz-winter .hud-server-name .subtitle,
        #my-custom-hud.arz-winter .daily-label, #my-custom-hud.arz-winter .money-sym,
        #my-custom-hud.arz-winter .ammo-text, #my-custom-speedo.arz-winter .speedo-unit-text,
        #my-custom-speedo.arz-winter .speedo-mileage-text { color: #b5e4f5; }
        #my-custom-hud.arz-winter .money-zeros { color: #7194a9; }
        #my-custom-hud.arz-winter .wanted-star { color: #ffe5a8; text-shadow: 0 2px 3px #273147; }
        #my-custom-hud.arz-winter .hud-stat-icon svg { fill: #cdf3ff; filter: none; }
        #my-custom-hud.arz-winter .bar-container { border-color: #84a9bf; background: #142939; }
        #my-custom-hud.arz-winter .bar-fill { box-shadow: inset 0 1px 0 #ffffff66; }
        #my-custom-hud.arz-winter .bar-hp-fill { background: linear-gradient(90deg,#328c82,#9deaca); }
        #my-custom-hud.arz-winter .bar-ar-fill { background: linear-gradient(90deg,#3f83b4,#b7eaff); }
        #my-custom-hud.arz-winter .bar-hu-fill { background: linear-gradient(90deg,#b27c48,#ffe3a5); }
        #my-custom-hud.arz-winter .bar-st-fill { background: linear-gradient(90deg,#786baf,#d8d2ff); }
        #my-custom-speedo.arz-winter .speedo-rpm-fill {
            background: linear-gradient(90deg,#6297c0,#a2e6ee 70%,#fff3cf);
        }
        #my-custom-speedo.arz-winter .speedo-fuel-fill { background: linear-gradient(90deg,#5079a3,#aadfff); }
        #my-custom-speedo#my-custom-speedo.arz-winter .speedo-indicators { background: #8ccbe514 !important; }
        body.arz-winter #arizona-vehicle-notice {
            background: linear-gradient(140deg,#233e51,#112033);
            border-color: #94c7dc; box-shadow: 0 6px 20px #08131f99; animation: none;
        }
        body.arz-winter #arizona-vehicle-notice::before { background: linear-gradient(90deg,#ffad91,#abdff2); box-shadow: none; }
        body.arz-winter #arizona-vehicle-notice .notice-title { color: #ffd0b4; text-shadow: none; }

        #my-custom-hud.stamina-hidden #wrap-st { display: none !important; }
        body[data-arz-hud-view="dim"] #my-custom-hud,
        body[data-arz-hud-view="dim"] #my-custom-speedo,
        body[data-arz-hud-view="dim"] #arizona-radar-frame,
        body[data-arz-hud-view="dim"] #arizona-vehicle-notice,
        body[data-arz-hud-view="dim"] .hud-geo-position,
        body[data-arz-hud-view="dim"] .hud__geo-position,
        body[data-arz-hud-view="dim"] .hud-damage-informer__info-item,
        body[data-arz-hud-view="dim"] .hud-payday-widget,
        body[data-arz-hud-view="dim"] .hud-time-widget {
            filter: opacity(.4) !important;
        }
        body[data-arz-hud-view="hidden"] #my-custom-hud,
        body[data-arz-hud-view="hidden"] #my-custom-speedo,
        body[data-arz-hud-view="hidden"] #arizona-radar-frame,
        body[data-arz-hud-view="hidden"] #arizona-vehicle-notice,
        body[data-arz-hud-view="hidden"] .hud-geo-position,
        body[data-arz-hud-view="hidden"] .hud__geo-position,
        body[data-arz-hud-view="hidden"] .hud-damage-informer__info-item,
        body[data-arz-hud-view="hidden"] .hud-payday-widget,
        body[data-arz-hud-view="hidden"] .hud-time-widget {
            visibility: hidden !important; opacity: 0 !important; pointer-events: none !important;
        }
        /* [PERF 2026-12-18] Eco mode (/hudeco). Off-screen CEF has to repaint and copy the whole
           frame into the game for every animation tick, so endless decorative animations kept the
           browser busy 100% of the time. Eco mode drops them and makes warning pulses opacity-only. */
        body.arz-eco #my-custom-hud .hud-mult-badge,
        body.arz-eco #my-custom-hud .hud-logo-icon,
        body.arz-eco #my-custom-hud .avatar-breathe img,
        body.arz-eco #my-custom-hud.hud-style-2 .hud-weapon-box.avatar-breathe img,
        body.arz-eco #arizona-vehicle-notice.notice-visible {
            animation: none !important;
        }
        body.arz-eco #my-custom-hud .bar-container::after { animation: none !important; display: none !important; }
        body.arz-eco #my-custom-hud .low-hp-heartbeat .bar-container,
        body.arz-eco #my-custom-hud.low-hp-heartbeat .bar-container {
            animation: arzEcoPulse .5s 10 alternate ease-in-out !important; /* [PERF 2026-12-21] ~5 s, then static */
        }
        body.arz-eco #my-custom-hud .low-hu-pulse .bar-container,
        body.arz-eco #my-custom-hud.low-hu-pulse .bar-container {
            animation: arzEcoPulse .7s 8 alternate ease-in-out !important; /* [PERF 2026-12-21] ~5.6 s, then static */
        }
        body.arz-eco #my-custom-hud .hud-danger-badge {
            animation: arzEcoPulse .8s 8 alternate !important; /* [PERF 2026-12-21] ~6.4 s, then static */
        }
        @keyframes arzEcoPulse { from { opacity: 1; } to { opacity: .55; } }
        </style>
        <canvas class="arz-snow" width="420" height="220" aria-hidden="true"></canvas>

        <!-- ������� ������ -->
        <div class="hud-top" id="hud-top-bar">
            <div class="hud-mult-badge" id="hud-mult" style="display:none"></div>

            <div class="hud-stats-text">
                <div class="hud-stat-row">
                    <span class="hud-stat-icon">
                        <svg viewBox="0 0 24 24"><circle cx="12" cy="7.5" r="4.5"/><path d="M4 21c0-4.2 3.6-7.5 8-7.5s8 3.3 8 7.5H4z"/></svg>
                    </span>
                    <span id="hud-online" class="hud-stat-val">0</span>
                </div>
                <div class="hud-stat-row">
                    <span class="hud-stat-icon">
                        <svg viewBox="0 0 24 24"><polygon points="12,2 15.1,8.3 22,9.3 17,14.1 18.2,21 12,17.7 5.8,21 7,14.1 2,9.3 8.9,8.3"/></svg>
                    </span>
                    <span id="hud-id" class="hud-stat-val">0</span>
                </div>
            </div>

            <div class="hud-brand-group">
                <div class="hud-logo-icon" id="hud-logo-box">
                    <img id="hud-seasonal-logo" alt="Arizona" ${window.__gtLogo ? `src="${window.__gtLogo}"` : 'style="visibility:hidden"'}>
                </div>
                <div class="hud-server-name">
                    <span class="title">ARIZONA</span>
                    <span class="subtitle" id="hud-server-name">SaintRose</span>
                </div>
                <div class="hud-danger-badge" id="hud-danger-zone" style="display:none;">DANGER</div>
            </div>

            <div class="hud-level" id="hud-server-number">6</div>
        </div>

        <!-- ������ � ������� -->
        <div class="hud-middle">
            <div class="hud-weapon-box avatar-breathe" id="hud-weapon-box-el">
                <img id="hud-weapon-img" src="" alt="" style="display:none;">
                <div id="hud-ammo" class="ammo-text stroke-medium">0/0</div>
            </div>

            <div class="hud-bars">
                <div class="bar-wrapper" id="wrap-hp">
                    <div class="bar-container"><div id="bar-hp" class="bar-fill bar-hp-fill"></div></div>
                    <div id="text-hp" class="bar-text stroke-medium">100</div>
                </div>
                <div class="bar-wrapper bar-hidden" id="wrap-ar">
                    <div class="bar-container"><div id="bar-ar" class="bar-fill bar-ar-fill"></div></div>
                    <div id="text-ar" class="bar-text stroke-medium">0</div>
                </div>
                <div class="bar-wrapper" id="wrap-hu">
                    <div class="bar-container"><div id="bar-hu" class="bar-fill bar-hu-fill"></div></div>
                    <div id="text-hu" class="bar-text stroke-medium">100</div>
                </div>
                <div class="bar-wrapper" id="wrap-st">
                    <div class="bar-container"><div id="bar-st" class="bar-fill bar-st-fill"></div></div>
                    <div id="text-st" class="bar-text stroke-medium">100</div>
                </div>
            </div>
        </div>

        <!-- HUD Block -->
        <div class="hud-money-area stroke-heavy">
            <div class="hud-money-diff" id="hud-money-diff"></div>
            <div class="hud-money-plus" id="hud-money-plus-el">
                <span class="money-sym">$</span>
                <span id="hud-money-zeros" class="money-zeros">000 000 000 00</span><span id="hud-money" class="money-val">0</span>
            </div>
        </div>

        <!-- �������� ������� (total: +500��) -->
        <div class="hud-daily-money stroke-medium" id="hud-daily-box">
            <span class="daily-label"><i class="gt-old" style="font-style:normal">&#128178;</i>${gtIcon('coin')}<span id="hud-daily-name">total:</span></span>
            <span class="daily-val" id="hud-daily-total">0$</span>
        </div>

        <!-- ������ ������� -->
        <div class="hud-stars-area stars-hidden" id="hud-stars"></div>

    `;
    const greenZoneBadge = document.createElement('div');
    greenZoneBadge.id = 'hud-green-zone';
    greenZoneBadge.textContent = '\u0417\u0435\u043b\u0451\u043d\u0430\u044f \u0437\u043e\u043d\u0430';
    container.appendChild(greenZoneBadge);
    window.setHudGreenZone = value => {
        if (Array.isArray(value)) value = value[0];
        if (![true, false, 0, 1, '0', '1', 'true', 'false'].includes(value)) return;
        const active = value === true || value === 1 || value === '1' || value === 'true';
        greenZoneBadge.style.display = active ? 'block' : 'none';
    };
    document.body.appendChild(container);
    // The server logo has its owners too: the user's own copy (data\hud\logo.png) first, then the live seasonal one.
    // One request per HUD load; never poll during gameplay.
    const seasonalLogo = new Image();
    seasonalLogo.onload = () => {
        if (disposed) return;
        const target = document.getElementById('hud-seasonal-logo');
        if (target && container.contains(target)) { target.src = seasonalLogo.src; target.style.visibility = 'visible'; }
        seasonalLogo.onload = seasonalLogo.onerror = null;
    };
    seasonalLogo.onerror = () => { seasonalLogo.onload = seasonalLogo.onerror = null; };
    seasonalLogo.src = 'https://pc.rod-ins.com/resource/pc-launcher/theme/arizona-logo.png?v=' + new Date().toISOString().slice(0, 10);


    const speedo = document.createElement('div');
    speedo.id = 'my-custom-speedo';
    speedo.className = 'speedo-hidden';
    speedo.innerHTML = `
        <canvas class="arz-snow" width="300" height="150" aria-hidden="true"></canvas>
        <!-- CUSTOM RECTANGULAR CYBER SPEEDOMETER -->
        <div class="speedo-top-bar">
                <div id="speedo-rpm-fill" class="speedo-rpm-fill"></div>
            </div>
            <div class="speedo-center">
                <div class="speedo-turn-left" id="speedo-turn-left"><svg viewBox="0 0 42 24" aria-hidden="true" focusable="false"><rect class="turn-section turn-section-1" x="2" y="8" width="4.5" height="8" rx="1" fill="currentColor"/><rect class="turn-section turn-section-2" x="8" y="8" width="4.5" height="8" rx="1" fill="currentColor"/><rect class="turn-section turn-section-3" x="14" y="8" width="4.5" height="8" rx="1" fill="currentColor"/><rect class="turn-section turn-section-4" x="20" y="8" width="4.5" height="8" rx="1" fill="currentColor"/><path class="turn-section turn-section-5" d="M27 3 40 12 27 21Z" fill="currentColor" stroke-linejoin="round"/></svg></div>
                <div class="speedo-main-speed">
                    <span id="speedo-speed-val" class="speedo-speed-digits">0</span>
                    <div class="speedo-unit-group">
                        <span class="speedo-unit-text">KM/H</span>
                        <span id="speedo-mileage" class="speedo-mileage-text">0 KM</span>
                    </div>
                </div>
                <div class="speedo-turn-right" id="speedo-turn-right"><svg viewBox="0 0 42 24" aria-hidden="true" focusable="false"><rect class="turn-section turn-section-1" x="2" y="8" width="4.5" height="8" rx="1" fill="currentColor"/><rect class="turn-section turn-section-2" x="8" y="8" width="4.5" height="8" rx="1" fill="currentColor"/><rect class="turn-section turn-section-3" x="14" y="8" width="4.5" height="8" rx="1" fill="currentColor"/><rect class="turn-section turn-section-4" x="20" y="8" width="4.5" height="8" rx="1" fill="currentColor"/><path class="turn-section turn-section-5" d="M27 3 40 12 27 21Z" fill="currentColor" stroke-linejoin="round"/></svg></div>
            </div>
            <div class="speedo-bottom-bars">
                <div class="speedo-stat-block">
                    <div class="speedo-stat-label">
                        <span class="speedo-stat-icon"><i class="gt-old" style="font-style:normal">&#128663;</i>${gtIcon('car')}</span>
                        <span id="speedo-hp-val" class="speedo-stat-num">1000</span>
                        <span class="speedo-stat-tag">HP</span>
                    </div>
                    <div class="speedo-bar-track">
                        <div id="speedo-hp-fill" class="speedo-bar-fill speedo-hp-fill"></div>
                    </div>
                </div>
                <div class="speedo-stat-block">
                    <div class="speedo-stat-label">
                        <span class="speedo-stat-icon"><i class="gt-old" style="font-style:normal">&#9981;</i>${gtIcon('fuel')}</span>
                        <span id="speedo-fuel-val" class="speedo-stat-num">100</span>
                        <span class="speedo-stat-tag">L</span>
                    </div>
                    <div class="speedo-bar-track">
                        <div id="speedo-fuel-fill" class="speedo-bar-fill speedo-fuel-fill"></div>
                    </div>
                </div>
            </div>
            <div class="speedo-indicators">
                <div class="speedo-ind-item" id="speedo-ind-door">
                    <svg viewBox="0 0 24 24"><path d="M19 19V5c0-1.1-.9-2-2-2H7c-1.1 0-2 .9-2 2v14H3v2h18v-2h-2zm-4-6h-2v-2h2v2z"/></svg>
                    <span>DOOR</span>
                </div>
                <div class="speedo-ind-item" id="speedo-ind-lights">
                    <svg viewBox="0 0 24 24"><path d="M12 4C7.03 4 3 8.03 3 13s4.03 9 9 9 9-4.03 9-9-4.03-9-9-9zm1 14.93V17h-2v1.93c-3.95-.49-7-3.85-7-7.93 0-.62.08-1.21.21-1.79L9 15v-2l-4.79-4.79C5.35 6.7 7.5 5.5 10 5.1V7h2V5.1c2.5.4 4.65 1.6 5.79 3.11L13 13v2l4.79-4.79c.13.58.21 1.17.21 1.79 0 4.08-3.05 7.44-7 7.93z"/></svg>
                    <span>LIGHTS</span>
                </div>
                <div class="speedo-ind-item" id="speedo-ind-engine">
                    <svg viewBox="0 0 24 24"><path d="M20 10V8h-4V4H8v4H4v2H2v8h2v2h4v-2h8v2h4v-2h2v-8h-2zm-6 6H10v-6h4v6z"/></svg>
                    <span>ENGINE</span>
                </div>
            </div>
    `;
    document.body.appendChild(speedo);

    const hudSnow = container.querySelector('canvas.arz-snow');
    const speedoSnow = speedo.querySelector('canvas.arz-snow');
    const hudSnowContext = hudSnow.getContext('2d');
    const speedoSnowContext = speedoSnow.getContext('2d');
    const gentleMotion = window.matchMedia('(prefers-reduced-motion: reduce)');
    let hudViewMode = 0;
    let snowLevel = 0;
    let snowFrame = null;
    let snowTime = 0;
    let lastSnowFrame = null;

    // Rasterize one crystal once. Moving the soft sprite avoids subpixel text hinting.
    const crystal = document.createElement('canvas');
    crystal.width = crystal.height = 32;
    const brush = crystal.getContext('2d');
    if (brush) {
        brush.translate(16, 16);
        brush.strokeStyle = '#eefaff';
        brush.lineWidth = 2.7;
        brush.lineCap = 'round';
        brush.beginPath();
        for (let arm = 0; arm < 6; arm++) {
            brush.moveTo(0, 0); brush.lineTo(0, -13);
            brush.moveTo(-3.5, -9); brush.lineTo(0, -6); brush.lineTo(3.5, -9);
            brush.rotate(Math.PI / 3);
        }
        brush.stroke();
    }

    function paintSnow(ctx, count, seed) {
        const w = ctx.canvas.width, h = ctx.canvas.height;
        ctx.clearRect(0, 0, w, h);
        for (let i = 0; i < count; i++) {
            const k = i + seed;
            const size = 8 + (k * 3 % 7);
            const path = h + 2 * size;
            const y = ((k * .618034 % 1) * path + snowTime * (8 + k % 7)) % path - size;
            const x = (k * .381966 % 1) * (w - 20) + 10 + 4 * Math.sin(k + snowTime * .28);
            const fade = Math.max(0, Math.min(1, (y + size) / 20, (h - y) / 20));
            ctx.globalAlpha = (.56 + .07 * (k % 4)) * fade;
            ctx.drawImage(crystal, x - size / 2, y, size, size);
        }
    }

    // [GomezTools] the "Space" speedometer is drawn by the game itself, the usual one rests under it (cef\cosmo.js)
    const speedoIsCovered = () => document.body.classList.contains('gt-cosmo');
    const speedoIsShown = () => !speedo.classList.contains('speedo-hidden') && !speedoIsCovered();

    function snowIsVisible() {
        return !disposed && hudViewMode !== 2 && brush && snowLevel > 0 && container.classList.contains('arz-winter') &&
            !document.body.classList.contains('arzhud-menu-open') && // [PERF 2026-12-14] snow paused while settings menu is open
            ((hudSnowContext && container.style.display !== 'none') ||
             (speedoSnowContext && speedoIsShown()));
    }

    function drawSnow(now) {
        snowFrame = null;
        if (!snowIsVisible()) { lastSnowFrame = null; return; }
        // [PERF 2026-12-18] eco mode: ~30 fps is plenty for drifting flakes and halves the repaints.
        if (ecoMode && lastSnowFrame !== null && now - lastSnowFrame < 32) {
            snowFrame = requestAnimationFrame(drawSnow);
            return;
        }
        // In off-screen CEF a late frame must not teleport the flakes to catch up.
        const elapsed = lastSnowFrame === null ? 0 : Math.min(40, Math.max(0, now - lastSnowFrame));
        snowTime += elapsed * (gentleMotion.matches ? .00065 : .001);
        lastSnowFrame = now;
        if (hudSnowContext && container.style.display !== 'none') paintSnow(hudSnowContext, snowLevel * 2, 1);
        if (speedoSnowContext && speedoIsShown()) paintSnow(speedoSnowContext, snowLevel, 23);
        snowFrame = requestAnimationFrame(drawSnow);
    }

    function syncSnow() {
        if (snowIsVisible()) {
            if (snowFrame === null) snowFrame = requestAnimationFrame(drawSnow);
        } else {
            if (snowFrame !== null) cancelAnimationFrame(snowFrame);
            snowFrame = lastSnowFrame = null;
        }
    }

    window.__arzHudSyncSnow = syncSnow; // [PERF 2026-12-14] called by menu.js on open/close

    // [PERF 2026-12-18] Eco mode: on by default, Lua sends the saved choice after inject (/hudeco).
    let ecoMode = true;
    window.setHudEco = function(value) {
        const on = !(value === false || value === 0 || value === '0' || value === 'false');
        const changed = on !== document.body.classList.contains('arz-eco');
        ecoMode = on;
        document.body.classList.toggle('arz-eco', on);
        // widget frames (widgets.js) read the class to drop their endless scan/glint animation
        if (changed && typeof window.setWidgetConfig === 'function') window.setWidgetConfig();
        // [PERF 2026-12-21] the radar frame has the same scan/glint animation
        if (changed && typeof window.setRadarConfig === 'function') window.setRadarConfig();
    };
    window.setHudEco(true);

    // [PERF 2026-12-21] Lite mode (/hudlite): the same idea as eco mode, but for Arizona's own UI.
    // Off-screen CEF repaints and copies the whole frame into the game on every animation or
    // transition tick, so we make every animation/transition finish in 1 ms (end state is kept,
    // animationend/transitionend still fire, so UI logic is unaffected) and drop backdrop-filter,
    // the most expensive effect to composite. Our own HUD/menu keep their look (eco mode covers them).
    const LITE_KEEP = '#my-custom-hud, #my-custom-speedo, #arizona-radar-frame, #arizona-vehicle-notice, #arizona-hud-settings-menu, [class^="arzhud"], [id^="arzhud"]';
    const LITE_CSS = `
        html.arz-lite *:not(:is(${LITE_KEEP}), :is(${LITE_KEEP}) *),
        html.arz-lite *:not(:is(${LITE_KEEP}), :is(${LITE_KEEP}) *)::before,
        html.arz-lite *:not(:is(${LITE_KEEP}), :is(${LITE_KEEP}) *)::after {
            animation-duration: 1ms !important;
            animation-delay: 0s !important;
            animation-iteration-count: 1 !important;
            transition-duration: 1ms !important;
            transition-delay: 0s !important;
            backdrop-filter: none !important;
            -webkit-backdrop-filter: none !important;
            scroll-behavior: auto !important;
        }`;
    window.setArzLite = function(value) {
        const on = !(value === false || value === 0 || value === '0' || value === 'false');
        let style = document.getElementById('arz-lite-style');
        if (!style) {
            style = document.createElement('style');
            style.id = 'arz-lite-style';
            (document.head || document.documentElement).appendChild(style);
        }
        style.textContent = LITE_CSS; // refresh on re-inject so a new hud.js always wins
        document.documentElement.classList.toggle('arz-lite', on);
        if (on && liteSweepTimer === null) {
            liteSweepTimer = setInterval(liteSweep, 2000);
            liteSweep();
        } else if (!on && liteSweepTimer !== null) {
            window.clearInterval(liteSweepTimer);
            intervals.delete(liteSweepTimer);
            liteSweepTimer = null;
        }
    };
    // CSS can't reach two kinds of animation: inline `animation: ... !important` and JS-driven
    // element.animate(). Every 2 s, endless (iterations = Infinity) animations outside our own
    // elements are cut to one 1 ms iteration, so they finish on their end frame. Finite ones (window
    // open/close transitions) are left alone, so UI timing is unchanged.
    const LITE_OWN = LITE_KEEP + ', #hud-green-zone, [class*="arzf"]';
    let liteSweepTimer = null;
    function liteSweep() {
        if (!document.documentElement.classList.contains('arz-lite') || typeof document.getAnimations !== 'function') return;
        let list;
        try { list = document.getAnimations(); } catch (e) { return; }
        for (let i = 0; i < list.length; i++) {
            const a = list[i];
            if (a.playState !== 'running') continue;
            const target = a.effect && a.effect.target;
            if (!target || !target.closest || target.closest(LITE_OWN)) continue;
            let timing;
            try { timing = a.effect.getComputedTiming(); } catch (e) { continue; }
            if (timing.iterations !== Infinity) continue;
            try {
                a.effect.updateTiming({ iterations: 1, duration: 1, delay: 0 });
            } catch (e) {
                try { a.pause(); } catch (e2) {}
            }
        }
    }
    window.setArzLite(true);

    // [DIAG 2026-12-21] /huddump: write the page's layer layout to the CEF log (cef/!CEFHOST.txt) so we
    // can see how Arizona's windows sit relative to our overlays (radar frame, online banner, speedo).
    window.__arzDumpLayers = function() {
        const own = '#my-custom-hud, #my-custom-speedo, #arizona-radar-frame, #arizona-vehicle-notice, #arizona-hud-settings-menu, [id^="arzhud"], [id^="arzon"], #arz-online-banner, [class*="arzf"]';
        const desc = (el) => {
            let s = el.tagName.toLowerCase();
            if (el.id) s += '#' + el.id;
            const c = typeof el.className === 'string' ? el.className.trim().split(/\s+/).filter(Boolean).slice(0, 3) : [];
            if (c.length) s += '.' + c.join('.');
            return s;
        };
        const info = (el) => {
            const cs = getComputedStyle(el), r = el.getBoundingClientRect();
            return desc(el) + ' pos=' + cs.position + ' z=' + cs.zIndex + ' rect=' + Math.round(r.left) + ',' + Math.round(r.top) + ',' + Math.round(r.width) + 'x' + Math.round(r.height)
                + (cs.visibility !== 'visible' ? ' vis=' + cs.visibility : '') + (cs.opacity !== '1' ? ' op=' + cs.opacity : '') + (el.closest(own) ? ' [OWN]' : '');
        };
        const lines = [];
        const walk = (el, depth) => {
            for (const ch of el.children) {
                if (ch.tagName === 'SCRIPT' || ch.tagName === 'STYLE' || ch.tagName === 'LINK') continue;
                const cs = getComputedStyle(ch);
                if (cs.display === 'none') continue;
                const r = ch.getBoundingClientRect();
                if (r.width < 40 || r.height < 40) { if (depth < 2) lines.push('  '.repeat(depth) + info(ch)); continue; }
                lines.push('  '.repeat(depth) + info(ch));
                if (depth < 5 && !ch.closest(own)) walk(ch, depth + 1);
            }
        };
        walk(document.body, 0);
        const probes = ['arizona-radar-frame', 'my-custom-speedo', 'arz-online-banner', 'my-custom-hud'];
        for (const id of probes) {
            const el = document.getElementById(id) || document.querySelector('[id^="' + id + '"]');
            if (!el) continue;
            const r = el.getBoundingClientRect();
            if (!r.width) continue;
            const stack = document.elementsFromPoint(r.left + r.width / 2, r.top + r.height / 2).slice(0, 12).map(desc);
            lines.push('STACK@' + id + ': ' + stack.join(' > '));
        }
        const out = lines.join('\n');
        for (let i = 0; i < out.length; i += 6000) console.warn('[ARZDUMP ' + (i / 6000 + 1) + '] ' + out.slice(i, i + 6000));
        return lines.length;
    };

    window.setHudViewMode = function(value) {
        const mode = Number(value);
        if (!Number.isInteger(mode) || mode < 0 || mode > 2) return;
        hudViewMode = mode;
        if (mode === 0) document.body.removeAttribute('data-arz-hud-view');
        else document.body.setAttribute('data-arz-hud-view', mode === 1 ? 'dim' : 'hidden');
        syncSnow();
    };

    window.setHudSnowLevel = function(value) {
        const level = Number(value);
        if (!Number.isInteger(level) || level < 0 || level > 10 || level === snowLevel) return;
        snowLevel = level;
        hudSnow.classList.toggle('snow-on', level > 0);
        speedoSnow.classList.toggle('snow-on', level > 0);
        syncSnow();
    };
    window.setHudSnowLevel(3);
    window.getHudSnowLevel = () => snowLevel; // [2026-12-21] for the "CEF browser" tab in /hudmenu

    window.setHudStyle = function(num) {
        const wasWinter = document.body.classList.contains('arz-winter');
        const winter = num === 3 || num === '3';
        const styleNum = winter ? 3 : (Number(num) === 2 ? 2 : 1);
        hudStyleNum = styleNum; // [GomezTools]
        const layout = winter ? 2 : styleNum;
        container.classList.remove('hud-style-1', 'hud-style-2');
        container.classList.add('hud-style-' + layout);
        container.classList.toggle('arz-winter', winter);
        const speedoEl = document.getElementById('my-custom-speedo');
        if (speedoEl) {
            speedoEl.classList.remove('speedo-style-1', 'speedo-style-2');
            speedoEl.classList.add('speedo-style-' + layout);
            speedoEl.classList.toggle('arz-winter', winter);
        }
        if (document.body) {
            document.body.classList.remove('hud-style-1', 'hud-style-2');
            document.body.classList.add('hud-style-' + layout);
            document.body.classList.toggle('arz-winter', winter);
        }
        syncSnow();
        if (winter !== wasWinter) {
            if (typeof window.setWidgetConfig === 'function') window.setWidgetConfig();
            if (typeof window.setRadarConfig === 'function') window.setRadarConfig();
        }
        try {
            localStorage.setItem('arizona_hud_style', String(styleNum));
        } catch(e) {}
        if (hudPlates) hudPlates.draw(); // [GomezTools]
    };

    let initialStyle = 1;
    try {
        const saved = localStorage.getItem('arizona_hud_style');
        if (saved === '2' || saved === '3') initialStyle = Number(saved);
    } catch(e) {}
    window.setHudStyle(initialStyle);

    // Periodic guard to ensure native Arizona HUD stays hidden (lightweight fallback)
    setInterval(() => {
        try {
            const els = document.querySelectorAll('.arizona-hud, .vice-city-hud, .hud__speedometer');
            for (let i = 0; i < els.length; i++) {
                if (els[i] && els[i].id !== 'my-custom-hud' && els[i].id !== 'my-custom-speedo' && els[i].style.display !== 'none') {
                    els[i].style.display = 'none';
                    els[i].style.opacity = '0';
                    els[i].style.pointerEvents = 'none';
                }
            }
        } catch(e) {}
    }, 3000);

        let numberFormatMode = 1;
    window.setNumberFormat = function(mode) {
        numberFormatMode = (mode === 2 || mode === '2') ? 2 : 1;
        try {
            localStorage.setItem('arizona_hud_number_format', String(numberFormatMode));
        } catch(e) {}
        if (typeof updateUI === 'function') updateUI();
        if (typeof window.__arizonaMenuSetNumberFormat === 'function') {
            try { window.__arizonaMenuSetNumberFormat(numberFormatMode); } catch(e) {}
        }
    };

    try {
        const savedFmt = localStorage.getItem('arizona_hud_number_format');
        if (savedFmt === '2') numberFormatMode = 2;
    } catch(e) {}

    window.setStaminaHidden = function(value) {
        container.classList.toggle('stamina-hidden', Number(value) === 1);
    };

    window.setSpeedoCompact = function(isCompact) {
        const compact = (isCompact === true || isCompact === 'true' || isCompact === 1 || isCompact === '1');
        const speedoEl = document.getElementById('my-custom-speedo');
        if (speedoEl) {
            if (compact) speedoEl.classList.add('speedo-compact');
            else speedoEl.classList.remove('speedo-compact');
        }
        if (document.body) {
            if (compact) document.body.classList.add('speedo-compact');
            else document.body.classList.remove('speedo-compact');
        }
        try {
            localStorage.setItem('arizona_speedo_compact', compact ? '1' : '0');
        } catch(e) {}
    };

    let initialSpeedoCompact = false;
    try {
        const savedCompact = localStorage.getItem('arizona_speedo_compact');
        if (savedCompact === '1' || savedCompact === 'true') initialSpeedoCompact = true;
    } catch(e) {}
    window.setSpeedoCompact(initialSpeedoCompact);



    let state = {
        hp: 100,
        maxHp: 100,
        armour: 0,
        maxArmour: 100,
        hunger: 100,
        stamina: 100,
        money: 0,
        dailyTotal: 0,
        wanted: 0,
        online: 0,
        id: 0,
        weaponId: 0,
        ammoClip: 0,
        ammoTotal: 0,
        serverName: 'SaintRose',
        multiplier: 1,
        inDanger: false
    };

    let prevHp = 100;
    let prevArmour = 0;
    let prevWeaponId = -1;
    let prevAmmoClip = 0;
    let prevWanted = 0;
    let prevDailyTotal = 0;
    let displayedMoney = 0;
    let moneyAnimFrame = null;
    let moneyDiffTimer = null;

    const serverMap = {
        "Phoenix":1,"Tucson":2,"Scottdale":3,"Chandler":4,"BrainBurg":5,
        "Saint Rose":6,"SaintRose":6,"Mesa":7,"Red-Rock":8,"RedRock":8,
        "Yuma":9,"Surprise":10,"Prescott":11,"Glendale":12,"Kingman":13,
        "Winslow":14,"Payson":15,"Gilbert":16,"Show-Low":17,"ShowLow":17,
        "Casa-Grande":18,"CasaGrande":18,"Page":19,"Sun-City":20,"SunCity":20,
        "Queen-Creek":21,"QueenCreek":21,"Sedona":22,"Holiday":23,"Wednesday":24,
        "Yava":25,"Faraway":26,"Bumble Bee":27,"BumbleBee":27,"Christmas":28,
        "Mirage":29,"Love":30,"Drake":31,"Space":32,"Home":33,"Vice City":"VC"
    };

    // ========================================================================
    // ОФИЦИАЛЬНЫЕ ОРИГИНАЛЬНЫЕ ИКОНКИ ОРУЖИЯ АРИЗОНЫ (100% CEF WEBP ПАК)
    // ========================================================================
    const weaponAssets = {
        "0": "./assets/cb631acc499b0b242834.webp",
        "1": "./assets/611cc43024310b50a279.webp",
        "2": "./assets/8f160efb7166f4b423b9.webp",
        "3": "./assets/44531ff6fc1c490bd830.webp",
        "4": "./assets/2efaa5f9622b6a1c1b72.webp",
        "5": "./assets/2f912024675162600458.webp",
        "6": "./assets/b856f9f275a13986626b.webp",
        "7": "./assets/ee9a36ef952fcf040421.webp",
        "8": "./assets/399652072e5fefacfc1d.webp",
        "9": "./assets/f638e97db06d29e967e3.webp",
        "10": "./assets/8802eb3098f163845b39.webp",
        "11": "./assets/3d593ca2613a9f4f635f.webp",
        "12": "./assets/dd23db4b39f32f1fc99c.webp",
        "13": "./assets/9f4f4bde72dbe612ae14.webp",
        "14": "./assets/f4b0216aa22d0a98fb54.webp",
        "15": "./assets/e190166f64ea28bdc69e.webp",
        "16": "./assets/4b6deb3eac9b339ede75.webp",
        "17": "./assets/f02d26da841cddd873db.webp",
        "18": "./assets/83dffb9be18c7cdef6ba.webp",
        "22": "./assets/9841e72f6c3cc608e891.webp",
        "23": "./assets/f930737de0c2e7969ebf.webp",
        "24": "./assets/a41e572c27717f533900.webp",
        "25": "./assets/de4f2f0e3b6d74cffef3.webp",
        "26": "./assets/762929c275d4a3237fc0.webp",
        "27": "./assets/c6b1cc97ad578ab1f7e5.webp",
        "28": "./assets/fd6594ebfd457ffa0d5d.webp",
        "29": "./assets/56eb384ce2e9be7b9ffd.webp",
        "30": "./assets/b8bbd1cef3893e162d76.webp",
        "31": "./assets/b5fea1dd78b19f0777d6.webp",
        "32": "./assets/63298563df40e3b37a9c.webp",
        "33": "./assets/643c4e1d918d5f8eb1ba.webp",
        "34": "./assets/32f5acf289cca3269d56.webp",
        "35": "./assets/e7d71273ee1b9ea33698.webp",
        "36": "./assets/b7d849c2d32864a9943e.webp",
        "37": "./assets/0a4878bb940d5173d26d.webp",
        "38": "./assets/71028066b964d0cb029e.webp",
        "39": "./assets/3c1a750f3fe50d21c3b5.webp",
        "40": "./assets/23f8dfec645a915716a7.webp",
        "41": "./assets/b769f539c88a2c1bc346.webp",
        "42": "./assets/a94b75f19a88fa74844c.webp",
        "43": "./assets/d27bce8410914b4c53cd.webp",
        "44": "./assets/f7255fde4efb7426a175.webp",
        "45": "./assets/f7255fde4efb7426a175.webp",
        "46": "./assets/dc310df83c84bb25469c.webp",
        "71": "./assets/0d253c96568b8c95a5a2.webp",
        "72": "./assets/0ed69e214c786e9e6f14.webp",
        "73": "./assets/040b726b13d7e88298ce.webp",
        "74": "./assets/de3ee22881171e97d069.webp",
        "75": "./assets/0737109059011363af28.webp",
        "76": "./assets/a61fddccf3dacb7047b5.webp",
        "77": "./assets/84a219476b973f47743c.webp",
        "78": "./assets/4910000ab373f7219a51.webp",
        "79": "./assets/0acb61df2e6d176639c2.webp",
        "80": "./assets/9c81d8d90888c964bc23.webp",
        "81": "./assets/d0e66c09b3c01f1ebf0e.webp",
        "82": "./assets/a9c52322e123886a8ca7.webp",
        "83": "./assets/6add203379c7f092da4c.webp",
        "84": "./assets/905c77d3ad513e2e87e2.webp",
        "85": "./assets/4ca535ec1c8603e3568c.webp",
        "86": "./assets/a1069601950ca6391d9a.webp",
        "87": "./assets/a1069601950ca6391d9a.webp",
        "88": "./assets/65b0845853d8f7848af6.webp",
        "89": "./assets/526f2593c93f980a5808.webp",
        "90": "./assets/e531b4d71bbcce13ee9a.webp",
        "91": "./assets/ec6e64be3bc041239a9d.webp",
        "92": "./assets/8cc6b2bd03dac6bf0f48.webp",
        "93": "./assets/97a802da808a857c1457.webp",
        "94": "./assets/a910e76ff52bc97f124e.webp",
        "95": "./assets/9c2849442ad4b52e3ea7.webp",
        "96": "./assets/33625d85a8d2f3ad43ee.webp",
        "97": "./assets/a351582b27e594c8698f.webp",
        "98": "./assets/27dbb0280a00f7af19cc.webp",
        "99": "./assets/8b7a86e47bdded66bcca.webp",
        "100": "./assets/4568f06e04df920e59ea.webp",
        "101": "./assets/99389300fbaeab5f1d52.webp",
        "102": "./assets/832f842e8fbaca95c6bf.webp",
        "103": "./assets/547ce435bdf4b3985f92.webp",
        "104": "./assets/e673af80bc612521752c.webp",
        "105": "./assets/66a81f464f2f8cce0687.webp",
        "106": "./assets/d659fe9fb396f545e298.webp",
        "107": "./assets/f1d3b0ac9d187a83c8e5.webp",
        "108": "./assets/2efaa5f9622b6a1c1b72.webp",
        "109": "./assets/c4b93335a6d7994abddf.webp",
        "110": "./assets/ee5f3ac242fb9257ecd6.webp",
        "111": "./assets/ba312362024d18571e3c.webp",
        "112": "./assets/10967f9a1c02fcfcbee2.webp",
        "113": "./assets/ba312362024d18571e3c.webp",
        "114": "./assets/3fc6495ae7df1a87a22c.webp",
        "115": "./assets/d1342a2fc416d871ccc4.webp",
        "116": "./assets/5aca9848bc3d99e63d25.webp",
        "117": "./assets/2889852e6ff55b906c53.webp",
        "118": "./assets/a7c43f87acbaba7b6edf.webp",
        "119": "./assets/ad938c1f4239752e6564.webp",
        "120": "./assets/90e2ddb99c8b0d520d38.webp",
        "121": "./assets/bd5d33f3aadcc283922c.webp",
        "122": "./assets/bd0dc0236a703763cdf5.webp",
        "123": "./assets/4b338ad52783cd89b634.webp",
        "124": "./assets/f09dc6fa8b7a79341368.webp",
        "125": "./assets/08f43ec29049af85452e.webp",
        "126": "./assets/bd16ce07b3d5bec31448.webp",
        "127": "./assets/1e2a2c007058f2a4d926.webp",
        "128": "./assets/843414825d8c90ba1008.webp",
        "129": "./assets/97b04fa17f4a3011b9fe.webp",
        "130": "./assets/afe41fe272424048c7f0.webp",
        "131": "./assets/e28d6da854228ae8abd0.webp",
        "132": "./assets/e7142bbe60135299ed54.webp",
        "133": "./assets/5504166f2301e03e44e6.webp",
        "134": "./assets/553f108013a9f8331478.webp",
        "135": "./assets/41983389e3776e42236a.webp",
        "136": "./assets/80bb42af8866a0399fd0.webp",
        "137": "./assets/d81d1399807560f69380.webp",
        "138": "./assets/0b80e7ceaa12cc2fa9be.webp",
        "139": "./assets/e600b7db8acc8f337da6.webp",
        "140": "./assets/e2db380afc2398c01681.webp",
        "141": "./assets/c55417a4fb90d788d6f8.webp",
        "142": "./assets/42c5b97259dc59cc8f8b.webp",
        "143": "./assets/348733749227291c611a.webp",
        "144": "./assets/9facbe43c0a574ab9484.webp",
        "153": "./assets/845dcd64780bddaf9bad.webp",
        "154": "./assets/7cb03b7d80f1a03411a5.webp",
        "155": "./assets/c55a6c7a59f3e12de7d0.webp",
        "156": "./assets/e8800975dfbd416ce8f5.webp",
        "157": "./assets/94abe63a239f23404f2c.webp",
        "158": "./assets/4d4ee11071bac01c5f76.webp"
};

    const meleeWeapons = new Set([
        0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 40, 44, 45, 46,
        88, 104, 106, 107, 108, 110, 111, 130, 131, 133, 134, 135
    ]);

    // Форматирование суточного счетчика в формат +500кк / -200кк / +1.25ккк
    function formatDailyShort(val) {
        const num = Math.trunc(Number(val) || 0);
        if (num === 0) return '0$';
        const sign = num > 0 ? '+' : '-';
        const abs = Math.abs(num);
        const cleanNum = (n, precision = 2) => {
            const fixed = n.toFixed(precision);
            return fixed.replace(/\.0+$/, '').replace(/(\.\d*?[1-9])0+$/, '$1');
        };
        if (abs >= 1000000000000) {
            return sign + cleanNum(abs / 1000000000000, 3) + '\u043A\u043A\u043A\u043A';
        } else if (abs >= 1000000000) {
            return sign + cleanNum(abs / 1000000000, 3) + '\u043A\u043A\u043A';
        } else if (abs >= 1000000) {
            return sign + cleanNum(abs / 1000000, 2) + '\u043A\u043A';
        } else if (abs >= 1000) {
            return sign + cleanNum(abs / 1000, 2) + '\u043A';
        }
        return sign + abs + '$';
    }

    function formatMainCompact(clean) {
        if (clean === 0) return '0';
        const cleanNum = (n, precision = 2) => {
            const fixed = n.toFixed(precision);
            return fixed.replace(/\.0+$/, '').replace(/(\.\d*?[1-9])0+$/, '$1');
        };
        if (clean >= 1000000000000) {
            return cleanNum(clean / 1000000000000, 3) + '\u043A\u043A\u043A\u043A';
        } else if (clean >= 1000000000) {
            return cleanNum(clean / 1000000000, 3) + '\u043A\u043A\u043A';
        } else if (clean >= 1000000) {
            return cleanNum(clean / 1000000, 2) + '\u043A\u043A';
        } else if (clean >= 1000) {
            return cleanNum(clean / 1000, 2) + '\u043A';
        }
        return String(clean);
    }

    function renderFormattedMoney(val) {
        const zerosEl = document.getElementById('hud-money-zeros');
        const valEl = document.getElementById('hud-money');
        if (!zerosEl || !valEl) return;

        const clean = Math.max(0, Math.floor(Number(val) || 0));

        if (numberFormatMode === 1) {
            // Режим 1: Сокращённый формат основного баланса
            zerosEl.textContent = '';
            valEl.textContent = formatMainCompact(clean);
            return;
        }

        // Режим 2: Полный 12-значный формат с точками и ведущими нулями
        if (clean === 0) {
            zerosEl.textContent = '000.000.000.00';
            valEl.textContent = '0';
            return;
        }

        if (clean >= 1000000000000) {
            zerosEl.textContent = '';
            valEl.textContent = String(clean).replace(/\B(?=(\d{3})+(?!\d))/g, '.');
            return;
        }

        const padded = String(clean).padStart(12, '0');
        const formatted = padded.replace(/(\d{3})(?=\d)/g, '$1.');

        let firstDigitIdx = -1;
        for (let i = 0; i < formatted.length; i++) {
            const ch = formatted[i];
            if (ch >= '1' && ch <= '9') {
                firstDigitIdx = i;
                break;
            }
        }

        if (firstDigitIdx === -1) {
            zerosEl.textContent = formatted.slice(0, -1);
            valEl.textContent = '0';
        } else {
            zerosEl.textContent = formatted.slice(0, firstDigitIdx);
            valEl.textContent = formatted.slice(firstDigitIdx);
        }
    }

    function formatSpacedNumber(num) {
        const sep = (numberFormatMode === 2) ? '.' : ' ';
        return Math.abs(Math.floor(num)).toString().replace(/\B(?=(\d{3})+(?!\d))/g, sep);
    }

    function animateMoneyRoll(targetMoney, duration = 650) {
        if (moneyAnimFrame) cancelAnimationFrame(moneyAnimFrame);
        const startVal = displayedMoney;
        const diff = targetMoney - startVal;
        const startTime = performance.now();

        function step(now) {
            const elapsed = now - startTime;
            const progress = Math.min(elapsed / duration, 1);
            const ease = 1 - Math.pow(1 - progress, 3);
            const current = Math.floor(startVal + diff * ease);
            displayedMoney = current;
            renderFormattedMoney(current);

            if (progress < 1) {
                moneyAnimFrame = requestAnimationFrame(step);
            } else {
                displayedMoney = targetMoney;
                renderFormattedMoney(targetMoney);
                moneyAnimFrame = null;
            }
        }
        moneyAnimFrame = requestAnimationFrame(step);
    }

    function handleMoneyUpdate(newMoney) {
        const parsed = typeof newMoney === 'number' ? newMoney : parseInt(newMoney, 10);
        if (isNaN(parsed) || parsed < 0) return;

        if (state.money > 0 && parsed !== state.money) {
            const diff = parsed - state.money;
            animateMoneyRoll(parsed);

            const plusEl = document.getElementById('hud-money-plus-el');
            if (plusEl) {
                plusEl.classList.remove('money-gain-pulse', 'money-loss-pulse');
                void plusEl.offsetWidth;
                if (diff > 0) plusEl.classList.add('money-gain-pulse');
                else plusEl.classList.add('money-loss-pulse');
            }

            const diffEl = document.getElementById('hud-money-diff');
            if (diffEl) {
                diffEl.classList.remove('diff-float-up', 'diff-float-down');
                void diffEl.offsetWidth;
                if (diff > 0) {
                    diffEl.textContent = '+$ ' + formatSpacedNumber(diff);
                    diffEl.style.color = '#01fc08';
                    diffEl.classList.add('diff-float-up');
                } else {
                    diffEl.textContent = '-$ ' + formatSpacedNumber(Math.abs(diff));
                    diffEl.style.color = '#fe191f';
                    diffEl.classList.add('diff-float-down');
                }
                clearTimeout(moneyDiffTimer);
                moneyDiffTimer = setTimeout(() => {
                    if (diffEl) diffEl.textContent = '';
                }, 1650);
            }
        } else {
            displayedMoney = parsed;
            renderFormattedMoney(parsed);
        }

        state.money = parsed;
    }

    // ========================================================================
    // HIGH-PERFORMANCE DOM CACHE (Zero document.getElementById at runtime)
    // ========================================================================
    const dom = {};
    function initDOMCache() {
        dom.hud = document.getElementById('my-custom-hud');
        dom.wrapHp = document.getElementById('wrap-hp');
        dom.barHp = document.getElementById('bar-hp');
        dom.textHp = document.getElementById('text-hp');

        dom.wrapAr = document.getElementById('wrap-ar');
        dom.barAr = document.getElementById('bar-ar');
        dom.textAr = document.getElementById('text-ar');

        dom.wrapHu = document.getElementById('wrap-hu');
        dom.barHu = document.getElementById('bar-hu');
        dom.textHu = document.getElementById('text-hu');

        dom.barSt = document.getElementById('bar-st');
        dom.textSt = document.getElementById('text-st');

        dom.moneyVal = document.getElementById('hud-money-val');
        dom.moneyZeros = document.getElementById('hud-money-zeros');
        dom.moneyDiff = document.getElementById('hud-money-diff');
        dom.moneyPlus = document.getElementById('hud-money-plus-el');

        dom.dailyBox = document.getElementById('hud-daily-box');
        dom.dailyTotal = document.getElementById('hud-daily-total');

        dom.online = document.getElementById('hud-online');
        dom.id = document.getElementById('hud-id');
        dom.serverName = document.getElementById('hud-server-name');
        dom.serverNumber = document.getElementById('hud-server-number');
        dom.mult = document.getElementById('hud-mult');
        dom.dangerZone = document.getElementById('hud-danger-zone');

        dom.weaponImg = document.getElementById('hud-weapon-img');
        dom.ammo = document.getElementById('hud-ammo');
        dom.wantedStars = document.getElementById('hud-stars'); // [GomezTools] there was no block with the old id

        dom.speedo = document.getElementById('my-custom-speedo');
        dom.speedVal = document.getElementById('speedo-speed-val');
        dom.rpmFill = document.getElementById('speedo-rpm-fill');
        dom.hpVal = document.getElementById('speedo-hp-val');
        dom.hpFill = document.getElementById('speedo-hp-fill');
        dom.fuelVal = document.getElementById('speedo-fuel-val');
        dom.fuelFill = document.getElementById('speedo-fuel-fill');
        dom.mileage = document.getElementById('speedo-mileage');
        dom.indDoor = document.getElementById('speedo-ind-door');
        dom.indLights = document.getElementById('speedo-ind-lights');
        dom.indEngine = document.getElementById('speedo-ind-engine');
        dom.turnLeft = document.getElementById('speedo-turn-left');
        dom.turnRight = document.getElementById('speedo-turn-right');
    }
    initDOMCache();

    let hudFeedback = true;
    try { hudFeedback = localStorage.getItem('arizona_hud_feedback') !== '0'; } catch(e) {}
    window.toggleHudFeedback = () => {
        hudFeedback = !hudFeedback;
        try { localStorage.setItem('arizona_hud_feedback', hudFeedback ? '1' : '0'); } catch(e) {}
    };
    window.setHudFeedback = (on) => { if (!!on !== hudFeedback) window.toggleHudFeedback(); }; // [GomezTools]
    const feedbackStyle = document.createElement('style');
    feedbackStyle.textContent = `
        #my-custom-hud, #my-custom-speedo { font-variant-numeric: tabular-nums; }
        @keyframes hud-status-feedback { 50% { filter: brightness(1.6); } }
        .hud-status-feedback { animation: hud-status-feedback .35s ease-out; }
        #speedo-fuel-fill { transition: width .25s ease, background-color .25s ease; }
        @media (prefers-reduced-motion: reduce) {
            #my-custom-hud *, #my-custom-speedo * { animation-duration: .01ms !important; }

        }
    `;
    container.appendChild(feedbackStyle);
    const pendingAnimations = new WeakMap();
    // Zero-reflow animation trigger (No layout thrashing / void offsetWidth)
    function restartAnimation(el, animClass) {
        if (!el) return;
        let pending = pendingAnimations.get(el);
        if (!pending) { pending = new Map(); pendingAnimations.set(el, pending); }
        if (pending.has(animClass)) cancelAnimationFrame(pending.get(animClass));
        el.classList.remove(animClass);
        pending.set(animClass, requestAnimationFrame(() => {
            pending.set(animClass, requestAnimationFrame(() => {
                pending.delete(animClass);
                el.classList.add(animClass);
            }));
        }));
    }

    // ========================================================================
    // GRANULAR TARGETED UPDATERS (Only update exactly what changed)
    // ========================================================================
    const renderedValues = Object.create(null);
    function changed(key, value) {
        if (renderedValues[key] === value) return false;
        renderedValues[key] = value; return true;
    }
    function updateHP() {
        if (!changed("hp", state.hp + ":" + state.maxHp)) return;
        const hp = state.hp;
        if (dom.wrapHp) {
            if (hp < prevHp) restartAnimation(dom.wrapHp, 'hp-damage-flinch');
            if (hp > 0 && hp < 25) dom.wrapHp.classList.add('low-hp-heartbeat');
            else dom.wrapHp.classList.remove('low-hp-heartbeat');
        }
        prevHp = hp;
        const maxHpVal = state.maxHp > 100 ? state.maxHp : Math.max(100, hp);
        if (dom.barHp) dom.barHp.style.width = Math.max(0, Math.min((hp / maxHpVal) * 100, 100)) + '%';
        if (dom.textHp) dom.textHp.textContent = Math.round(hp);
    }

    function updateArmour() {
        if (!changed("armour", state.armour + ":" + state.maxArmour)) return;
        const rounded = Math.round(state.armour || 0);
        if (dom.wrapAr) {
            if (rounded > 0) {
                dom.wrapAr.classList.remove('bar-hidden');
                if (state.armour < prevArmour) restartAnimation(dom.wrapAr, 'hp-damage-flinch');
            } else {
                dom.wrapAr.classList.add('bar-hidden');
            }
        }
        prevArmour = state.armour;
        const maxArVal = state.maxArmour > 100 ? state.maxArmour : Math.max(100, state.armour);
        if (dom.barAr) dom.barAr.style.width = Math.max(0, Math.min((state.armour / maxArVal) * 100, 100)) + '%';
        if (dom.textAr) dom.textAr.textContent = rounded;
    }

    function updateHunger() {
        if (!changed("hunger", state.hunger)) return;
        if (dom.barHu) dom.barHu.style.width = Math.min(Math.max(state.hunger, 0), 100) + '%';
        if (dom.textHu) dom.textHu.textContent = Math.round(state.hunger);
        if (dom.wrapHu) {
            if (state.hunger < 20) dom.wrapHu.classList.add('low-hu-pulse');
            else dom.wrapHu.classList.remove('low-hu-pulse');
        }
    }

    function updateStamina() {
        if (!changed("stamina", state.stamina)) return;
        if (dom.barSt) dom.barSt.style.width = Math.min(Math.max(state.stamina, 0), 100) + '%';
        if (dom.textSt) dom.textSt.textContent = Math.round(state.stamina);
    }

    function updateDailyMoney() {
        if (!dom.dailyTotal) return;
        const totalNum = Math.trunc(Number(state.dailyTotal) || 0);
        // What the row shows is chosen in the menu: net, income only or per hour
        const nameEl = document.getElementById('hud-daily-name');
        if (nameEl) nameEl.textContent = window.__gtDaily || 'total:';
        const sign = totalNum > 0 ? '+' : (totalNum < 0 ? '-' : '');
        const abs = Math.abs(totalNum);

        if (numberFormatMode === 2) {
            // Режим 2: Полный формат с точками
            if (totalNum === 0) {
                dom.dailyTotal.textContent = '0$';
            } else {
                const formattedDots = String(abs).replace(/\B(?=(\d{3})+(?!\d))/g, '.');
                dom.dailyTotal.textContent = sign + formattedDots + '$';
            }
        } else {
            // Режим 1: Сокращённый формат
            dom.dailyTotal.textContent = formatDailyShort(totalNum);
        }

        const sep = (numberFormatMode === 2) ? '.' : ' ';
        const formattedFull = sign + String(abs).replace(/\B(?=(\d{3})+(?!\d))/g, sep) + ' $';
        const tooltip = '\u0414\u043D\u0435\u0432\u043D\u043E\u0439 \u0438\u0442\u043E\u0433: ' + formattedFull;
        dom.dailyTotal.title = tooltip;
        if (dom.dailyBox) {
            dom.dailyBox.title = tooltip;
        }

        dom.dailyTotal.classList.remove('daily-pos', 'daily-neg');
        if (state.dailyTotal > 0) dom.dailyTotal.classList.add('daily-pos');
        else if (state.dailyTotal < 0) dom.dailyTotal.classList.add('daily-neg');

        if (state.dailyTotal !== prevDailyTotal && dom.dailyBox) {
            restartAnimation(dom.dailyBox, 'daily-pop');
        }
        prevDailyTotal = state.dailyTotal;
    }

    let prevServerOnline = -1;
    let prevServerId = -1;
    let prevServerName = '';
    let prevServerMult = -1;

    function updateMultiplier() {
        if (!dom.mult) return;
        const value = Number(state.multiplier);
        const m = [2, 3, 4].includes(value) ? value : 1;
        dom.mult.style.display = m > 1 ? 'flex' : 'none';
        dom.mult.textContent = m > 1 ? 'X' + m : '';
        if (hudPlates) hudPlates.draw(); // [GomezTools] textContent has wiped its frame as well
        prevServerMult = m;
    }

    function updateServerTitleAndNumber() {
        const clean = (state.serverName || 'Gilbert').replace(/\s+/g, '');
        if (dom.serverName) dom.serverName.textContent = clean;
        if (dom.serverNumber) {
            const num = serverMap[state.serverName] || serverMap[clean] || 16;
            dom.serverNumber.textContent = num;
        }
        prevServerName = state.serverName;
    }

    function updateServerInfo() {
        if (state.online !== prevServerOnline && dom.online) {
            dom.online.textContent = state.online;
            prevServerOnline = state.online;
        }
        if (state.id !== prevServerId && dom.id) {
            dom.id.textContent = state.id;
            prevServerId = state.id;
        }
        if (state.serverName !== prevServerName) {
            updateServerTitleAndNumber();
        }
        if (state.multiplier !== prevServerMult) {
            updateMultiplier();
        }
    }

    function updateWeapon() {
        if (!dom.weaponImg) return;
        if (state.weaponId !== prevWeaponId) {
            const wIdStr = String(state.weaponId);
            const src = weaponAssets[wIdStr] || weaponAssets["0"];
            if (src) {
                dom.weaponImg.src = src;
                dom.weaponImg.style.display = 'block';
                restartAnimation(dom.weaponImg, 'weapon-pop');
            } else {
                dom.weaponImg.style.display = 'none';
            }
            prevWeaponId = state.weaponId;
        }
    }

    let prevAmmoTotal = -1;
    let prevAmmoWeapon = -1;
    function updateAmmo() {
        if (!dom.ammo) return;
        if (!meleeWeapons.has(state.weaponId)) {
            if (state.ammoClip !== prevAmmoClip || state.ammoTotal !== prevAmmoTotal || state.weaponId !== prevAmmoWeapon) {
                dom.ammo.textContent = state.ammoClip + '/' + state.ammoTotal;
                dom.ammo.style.display = 'block';
                if (state.ammoClip < prevAmmoClip) {
                    if (dom.weaponImg) restartAnimation(dom.weaponImg, 'weapon-shoot');
                }
                if (state.ammoClip !== prevAmmoClip) restartAnimation(dom.ammo, 'ammo-pop');
                prevAmmoClip = state.ammoClip;
                prevAmmoTotal = state.ammoTotal;
            }
        } else {
            dom.ammo.style.display = 'none';
        }
        prevAmmoWeapon = state.weaponId;
    }

    function updateWanted() {
        if (!dom.wantedStars || state.wanted === prevWanted) return;
        // [GomezTools] The stars were never shown. Six of them, lit from right to left like in the game
        const count = Math.min(Math.max(state.wanted || 0, 0), 6);
        dom.wantedStars.innerHTML = Array.from({ length: 6 }, (_, i) => {
            const lit = i >= 6 - count;
            return `<svg class="hud-star-svg ${lit ? 'star-active' : 'star-inactive'}${lit && i === 6 - count ? ' star-pop' : ''}" viewBox="0 0 24 24"><polygon points="12,1.8 15.1,8.3 22.2,9.3 17,14.3 18.3,21.4 12,18 5.7,21.4 7,14.3 1.8,9.3 8.9,8.3"/></svg>`;
        }).join('');
        dom.wantedStars.classList.toggle('stars-hidden', !count);
        prevWanted = state.wanted;
    }

    let prevDanger = null;
    function updateDanger() {
        if (!dom.dangerZone || state.inDanger === prevDanger) return;
        dom.dangerZone.style.display = state.inDanger ? 'block' : 'none';
        prevDanger = state.inDanger;
    }

    function updateUI() {
        updateHP();
        updateArmour();
        updateHunger();
        updateStamina();
        updateDailyMoney();
        updateServerInfo();
        updateWeapon();
        updateAmmo();
        updateWanted();
        updateDanger();
        if (!moneyAnimFrame) {
            renderFormattedMoney(displayedMoney || state.money);
        }
    }

    // [GomezTools] Smooth frames on and off, sizes in percent. Called by the menu, hud\init.lua
    if (smooth) {
        const rules = document.createElement('style');
        rules.textContent = smooth.css;
        container.appendChild(rules);
        hudPlates = smooth.plates(container, () => ({ on: gtLook.on, style: hudStyleNum }));
    }
    window.setHudLook = cfg => {
        if (cfg && typeof cfg === 'object') Object.assign(gtLook, cfg);
        const size = value => String(Math.min(Math.max(Number(value) || 100, 50), 200) / 100);
        document.body.classList.toggle('gt-vector', !!(smooth && gtLook.on));
        container.style.setProperty('--gt-size', size(gtLook.size));
        speedo.style.setProperty('--gt-size', size(gtLook.speedo));
        if (hudPlates) hudPlates.draw();
    };
    window.setHudLook();

    // ========================================================================
    // FAST RAKNET & EVENT DISPATCHING (Granular invocation)
    // ========================================================================
    // Suppress native Arizona HUD permanently inside CEF
    let identityUpdatedAt = -Infinity;
    function installEventHook() {
    if (window.executeEvent !== installedExecuteEvent && typeof window.executeEvent === 'function') {
        window.__origExecuteEvent = window.executeEvent;
        const original = window.executeEvent;
        window.executeEvent = function(eventName, data) {
            if (eventName === 'event.hudSA.updateSanAndreasHudVisible' || eventName === 'event.hudViceCity.updateViceCityHudVisible') {
                try {
                    const parsed = typeof data === 'string' ? JSON.parse(data) : data;
                    const isVis = Array.isArray(parsed) ? !!parsed[0] : !!parsed;
                    if (window.executeCustomEvent) {
                        window.executeCustomEvent('event.customhud.showHud', isVis);
                    }
                } catch(e) {}
                return original.call(this, eventName, '[false]');
            }
            if (window.executeCustomEvent) {
                try {
                    window.executeCustomEvent(eventName, data);
                } catch(e) {}
            }
            return original.apply(this, arguments);
        };
    }

        installedExecuteEvent = window.executeEvent;
    }
    installEventHook();

    window.executeCustomEvent = function(eventName, data) {
        try {
            let val = data;
            if (typeof data === 'string') {
                try {
                    const parsed = JSON.parse(data);
                    val = Array.isArray(parsed) ? (parsed.length > 0 ? parsed[0] : null) : parsed;
                } catch(e) {
                    val = data;
                }
            } else if (Array.isArray(data)) {
                val = data[0];
            }

            if (['event.arizonahud.playerGreenZone', 'event.arizonahud.greenZone', 'event.hudViceCity.updateGreenZone'].includes(eventName)) {
                window.setHudGreenZone(val);
                return;
            }
            if (eventName === 'event.arizonahud.vehicleLiters') {
                const liters = Number(val);
                if (!isNaN(liters)) {
                    speedoState.fuel = liters;
                    if (liters > speedoState.maxFuel) speedoState.maxFuel = liters;
                    updateSpeedoFuel();
                }
            } else if (eventName === 'event.arizonahud.vehicleMileage') {
                const m = Number(val);
                if (!isNaN(m)) {
                    speedoState.mileage = m;
                    updateSpeedoMileage();
                }
            } else if (eventName === 'event.arizonahud.vehicleDoor') {
                speedoState.doors = Boolean(val);
                updateSpeedoIndicators();
            } else if (eventName === 'event.customhud.speedoVisible') {
                const isDrv = Boolean(val);
                speedoState.isDriver = isDrv;
                speedoState.visible = isDrv;
                updateSpeedoVisibility();
            } else if (eventName === 'event.player.updateMoney') {
                handleMoneyUpdate(val);
            } else if (eventName === 'event.customhud.numberFormat') {
                window.setNumberFormat(val);
            } else if (eventName === 'event.customhud.dailyMoney') {
                const parsedDaily = Number(val);
                if (!isNaN(parsedDaily)) {
                    state.dailyTotal = parsedDaily;
                    updateDailyMoney();
                }
            } else if (eventName === 'event.arizonahud.serverInfo') {
                if (val) {
                    if (!hasFreshIdentity() && validHudInteger(val.online)) {
                        state.online = Number(val.online);
                        updateServerInfo();
                    }
                    if (val.title) {
                        state.serverName = val.title;
                        updateServerTitleAndNumber();
                    } else if (val.serverNumber !== undefined) {
                        if (dom.serverNumber) dom.serverNumber.textContent = val.serverNumber;
                    }
                    if (val.multiplier !== undefined) {
                        const m = Number(val.multiplier);
                        state.multiplier = [2, 3, 4].includes(m) ? m : 1;
                    }
                    // NEVER read val.flag as multiplier (val.flag is server logo index)!
                    // NEVER overwrite player ID state.id with val.id (val.id in serverInfo is server index)!
                    updateMultiplier();
                }
            } else if (eventName === 'event.arizonahud.playerSatiety' || eventName === 'event.hudViceCity.updateSatiety') {
                if (typeof val === 'number') { state.hunger = val; updateHunger(); }
            } else if (eventName === 'event.arizonahud.playerPower') {
                if (typeof val === 'number') { state.stamina = val; updateStamina(); }
            } else if (eventName === 'event.arizonahud.playerWanted' || eventName === 'event.hudViceCity.updateWanted' || eventName === 'event.hudViceCity.updateWantedLevel') {
                if (typeof val === 'number') { state.wanted = val; updateWanted(); }
            } else if (eventName === 'event.customhud.playerInfo') {
                if (val) {
                    if (val.hp !== undefined) state.hp = val.hp;
                    if (val.maxHp !== undefined) state.maxHp = val.maxHp;
                    if (val.armour !== undefined) state.armour = val.armour;
                    if (val.maxArmour !== undefined) state.maxArmour = val.maxArmour;
                    if (!hasFreshIdentity() && validHudInteger(val.playerId)) state.id = Number(val.playerId);
                    updateHP();
                    updateArmour();
                }
            } else if (eventName === 'event.customhud.showHud' || eventName === 'event.customhud.showViceCityHud') {
                if (dom.hud) dom.hud.style.display = val ? 'flex' : 'none';
                syncSnow();
            }
        } catch (e) {
            console.error('[Arizona HUD] Error parsing event:', eventName, e);
        }
    };

    window.cef = window.cef || {};
    window.cef.onPedHitpoints = (e, val) => { state.hp = val; updateHP(); };
    window.cef.onPedArmor = (e, val) => { state.armour = val; updateArmour(); };
    function validHudInteger(value) {
        const n = Number(value);
        return value !== null && value !== '' && Number.isInteger(n) && n >= 0 && n < 65535;
    }
    function hasFreshIdentity() { return performance.now() - identityUpdatedAt < 5000; }
    window.setHudIdentity = (id, online) => {
        if (!validHudInteger(id) || !validHudInteger(online)) return;
        identityUpdatedAt = performance.now();
        state.id = Number(id);
        state.online = Number(online);
        updateServerInfo();
    };
    window.cef.onLocalPedId = (id) => {
        if (!hasFreshIdentity() && validHudInteger(id)) { state.id = Number(id); updateServerInfo(); }
    };
    window.cef.onGetPlayersCount = (count) => {
        if (!hasFreshIdentity() && validHudInteger(count)) { state.online = Number(count); updateServerInfo(); }
    };
    window.cef.onLocalPedWanted = (wanted) => { state.wanted = wanted; updateWanted(); };
    window.cef.onPedWeaponId = (e, id) => { state.weaponId = id; updateWeapon(); updateAmmo(); };
    window.cef.onPedWeaponAmmoClip = (e, clip) => { state.ammoClip = clip; updateAmmo(); };
    window.cef.onPedWeaponAmmoTotal = (e, total) => { state.ammoTotal = total; updateAmmo(); };
    ['onIsPlayerGreenZone', 'onIsPlayerInGreenZone'].forEach(name => {
        const original = window.cef[name];
        window.cef[name] = value => {
            if (typeof original === 'function') original.call(window.cef, value);
            window.setHudGreenZone(value);
        };
    });
    window.cef.onIsPlayerDangerZone = (inDanger) => { state.inDanger = inDanger; updateDanger(); };

    // ========================================================================
    // SLEEP-CAPABLE SPEEDOMETER (0 animation frames when steady or on foot)
    // ========================================================================
    let speedoState = {
        visible: false,
        isDriver: false,
        speed: 0,
        displayedSpeed: 0,
        hp: 1000,
        maxHp: 1000,
        fuel: 100,
        maxFuel: 100,
        mileage: 0,
        doors: false,
        lights: false,
        engine: false,
        turnLeft: false,
        turnRight: false
    };

    window.__gtSpeedoState = speedoState; // [GomezTools] cef\cosmo.js reads the car from here

    // [GomezTools] hud\cars.lua knows how fast this very car goes and its best HP: the colours and the bar follow that.
    let carTop = 650, carKnown = true, carHp = 0;
    window.__gtCar = (top, known, hp) => {
        carTop = top > 0 ? top : 650;
        carKnown = !!known;
        carHp = hp > 0 ? hp : 0;
        if (!speedoState.visible) return;
        renderSpeedDynamics(speedoState.displayedSpeed);
        if (dom.rpmFill) dom.rpmFill.style.width = Math.min(Math.max((speedoState.displayedSpeed / carTop) * 100, 0), 100).toFixed(1) + '%';
        prevSpeedoHp = -1;
        updateSpeedoHP();
    };
    if (window.__gtCarNow) window.__gtCar.apply(null, window.__gtCarNow); // told before this page part was here

    let speedoAnimFrame = null;
    let lastSpeedoTime = performance.now();
    let lastRenderedSpeed = -1;
    let speedSample = null;
    let speedChangeRate = 0;

    function renderSpeedDynamics(speed) {
        if (!dom.speedVal) return;
        const ratio = Math.max(0, Math.min(speed / carTop, 1));
        const heat = Math.min(Math.max(0, (ratio - 0.55) / 0.45), carKnown ? 1 : 0.25); // no red until the top speed is known
        const hue = Math.round(185 * (1 - heat));
        dom.speedVal.style.setProperty('color', heat > 0 ? 'hsl(' + hue + ', 100%, 88%)' : '#ffffff', 'important');
        dom.speedVal.style.setProperty('text-shadow', '0 0 ' + (4 + ratio * 5).toFixed(1) + 'px hsla(' + hue + ',100%,65%,.38), 0 1px 2px #000', 'important');
        // Bounded lean responds to acceleration without changing layout width.
        const delta = Math.max(-1, Math.min((speedoState.speed - speed) / 50, 1));
        dom.speedVal.style.transform = 'skewX(' + (-delta * 4).toFixed(1) + 'deg)';
    }

    function stepSpeedoAnimation(now) {
        if (!speedoState.visible || speedoIsCovered()) {
            speedoAnimFrame = null;
            return;
        }
        if (!now) now = performance.now();
        const dt = Math.min((now - lastSpeedoTime) / 1000, 0.05);
        lastSpeedoTime = now;

        const diff = speedoState.speed - speedoState.displayedSpeed;
        if (Math.abs(diff) < 0.25) {
            speedoState.displayedSpeed = speedoState.speed;
            const finalInt = Math.round(speedoState.speed);
            if (finalInt !== lastRenderedSpeed) {
                lastRenderedSpeed = finalInt;
                if (dom.speedVal) dom.speedVal.textContent = finalInt;
                if (dom.rpmFill) {
                    const pct = Math.min(Math.max((finalInt / carTop) * 100, 0), 100);
                    dom.rpmFill.style.width = pct.toFixed(1) + '%';
                }
            }
            renderSpeedDynamics(speedoState.speed);
            speedoAnimFrame = null; // SLEEP! Zero CPU/GPU usage when speed stabilizes!
            return;
        }

        // Standard smoothing at gentle acceleration; up to 3.5x faster
        // when telemetry changes rapidly or the display is far behind.
        speedChangeRate *= Math.exp(-dt * 2);
        const accelerationBoost = Math.max(0, Math.min((speedChangeRate - 15) / 120, 1));
        const lagBoost = Math.max(0, Math.min((Math.abs(diff) - 8) / 90, 1));
        const highSpeedBoost = Math.max(0, Math.min((speedoState.speed - 250) / 400, 1)) * 0.35;
        const decay = 12 + 30 * Math.max(accelerationBoost, lagBoost, highSpeedBoost);
        const factor = 1 - Math.exp(-decay * dt);
        speedoState.displayedSpeed += diff * factor;

        const dispInt = Math.round(speedoState.displayedSpeed);
        if (dispInt !== lastRenderedSpeed) {
            lastRenderedSpeed = dispInt;
            renderSpeedDynamics(speedoState.displayedSpeed);
            if (dom.speedVal) dom.speedVal.textContent = dispInt;
            if (dom.rpmFill) {
                const pct = Math.min(Math.max((dispInt / carTop) * 100, 0), 100);
                dom.rpmFill.style.width = pct.toFixed(1) + '%';
            }
        }

        speedoAnimFrame = requestAnimationFrame(stepSpeedoAnimation);
    }

    function startSpeedoAnimIfNeeded() {
        if (speedoState.visible && !speedoAnimFrame && !speedoIsCovered()) {
            if (Math.abs(speedoState.speed - speedoState.displayedSpeed) >= 0.25) {
                lastSpeedoTime = performance.now();
                speedoAnimFrame = requestAnimationFrame(stepSpeedoAnimation);
            }
        }
    }

    window.__gtSpeedoSync = () => { startSpeedoAnimIfNeeded(); syncSnow(); }; // [GomezTools] covered or shown again

    function updateSpeedoVisibility() {
        if (!dom.speedo) return;
        if (speedoState.visible) {
            dom.speedo.classList.remove('speedo-hidden');
            startSpeedoAnimIfNeeded();
        } else {
            dom.speedo.classList.add('speedo-hidden');
            if (speedoAnimFrame) {
                cancelAnimationFrame(speedoAnimFrame);
                speedoAnimFrame = null;
            }
            speedSample = null;
            speedChangeRate = 0;
            speedoState.speed = 0;
            speedoState.displayedSpeed = 0;
            lastRenderedSpeed = 0;
            if (dom.speedVal) dom.speedVal.textContent = '0';
            renderSpeedDynamics(0);
            if (dom.rpmFill) dom.rpmFill.style.width = '0%';
        }
        syncSnow();
    }

    const vehicleNotice = document.createElement('div');
    vehicleNotice.id = 'arizona-vehicle-notice';
    vehicleNotice.innerHTML = '<div class="notice-title">\u0421\u043e\u0441\u0442\u043e\u044f\u043d\u0438\u0435 \u0430\u0432\u0442\u043e\u043c\u043e\u0431\u0438\u043b\u044f</div><div class="notice-line notice-hp"></div><div class="notice-line notice-fuel"></div>';
    document.body.appendChild(vehicleNotice);
    const noticeHp = vehicleNotice.querySelector('.notice-hp');
    const noticeFuel = vehicleNotice.querySelector('.notice-fuel');
    const activeWarnings = {hp: false, fuel: false};

    // HP gets the GomezTools card; fuel keeps the original Arizona notice.
    const gtCarAlert = document.createElement('div');
    gtCarAlert.id = 'gt-car-alert';
    gtCarAlert.innerHTML = '<div class="gt-car-alert-icon"><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M4 13.5 5.7 8a2 2 0 0 1 1.9-1.4h8.8A2 2 0 0 1 18.3 8l1.7 5.5v4a.8.8 0 0 1-.8.8h-1.1a.8.8 0 0 1-.8-.8v-1H6.7v1a.8.8 0 0 1-.8.8H4.8a.8.8 0 0 1-.8-.8z"/><path d="M4.5 13.5h15M7 10.5h.01M17 10.5h.01M7 16.5h.01M17 16.5h.01"/></svg></div><div class="gt-car-alert-body"><div class="gt-car-alert-top"><span class="gt-car-alert-title"></span><b class="gt-car-alert-value"></b></div><div class="gt-car-alert-track"><i class="gt-car-alert-fill"></i></div></div>';
    document.body.appendChild(gtCarAlert);
    const gtCarAlertTitle = gtCarAlert.querySelector('.gt-car-alert-title');
    const gtCarAlertValue = gtCarAlert.querySelector('.gt-car-alert-value');
    const gtCarAlertFill = gtCarAlert.querySelector('.gt-car-alert-fill');

    let carAlertEnabled = window.__gtCarAlertInitialEnabled !== false;
    let carAlertHideTimer = null;
    let carAlertVehicleId = null, carAlertLowShown = false, carAlertCriticalShown = false;
    let hpVehicleId = null, pedVehicleId = null;
    let vehicleExitUntil = 0;
    let noticeKey = '', noticeLastShown = -Infinity, noticeUntil = 0;

    function hideCarAlert() {
        if (carAlertHideTimer !== null) clearTimeout(carAlertHideTimer);
        carAlertHideTimer = null;
        gtCarAlert.classList.remove('gt-visible');
        gtCarAlert.setAttribute('aria-hidden', 'true');
    }

    function positionCarAlert() {
        const width = gtCarAlert.offsetWidth || 320;
        const height = gtCarAlert.offsetHeight || 76;
        const speedoEl = document.getElementById('my-custom-speedo');
        if (speedoEl && speedoState.visible && !speedoEl.classList.contains('speedo-hidden') && !speedoIsCovered()) {
            const rect = speedoEl.getBoundingClientRect();
            const left = Math.max(12, Math.min(window.innerWidth - width - 12, rect.right - width));
            const top = Math.max(12, rect.top - height - 12);
            gtCarAlert.style.left = left + 'px';
            gtCarAlert.style.top = top + 'px';
            gtCarAlert.style.right = 'auto';
            gtCarAlert.style.bottom = 'auto';
        } else {
            gtCarAlert.style.left = 'auto';
            gtCarAlert.style.top = 'auto';
            gtCarAlert.style.right = '24px';
            gtCarAlert.style.bottom = '220px';
        }
    }

    function showCarAlert(level, hp, maxHp) {
        if (!carAlertEnabled) return;
        gtCarAlertTitle.textContent = level === 'critical' ? 'Срочно в сервис' : 'Пора в сервис';
        gtCarAlertValue.textContent = Math.round(hp) + ' HP';
        gtCarAlertFill.style.width = Math.max(0, Math.min(100, hp / maxHp * 100)).toFixed(1) + '%';
        positionCarAlert();
        gtCarAlert.setAttribute('aria-hidden', 'false');
        gtCarAlert.classList.add('gt-visible');
        if (carAlertHideTimer !== null) clearTimeout(carAlertHideTimer);
        carAlertHideTimer = setTimeout(() => {
            carAlertHideTimer = null;
            hideCarAlert();
        }, 4000);
    }

    function checkCarAlert(now) {
        if (!carAlertEnabled || now < vehicleExitUntil || !speedoState.visible || !speedoState.isDriver ||
            pedVehicleId === null || hpVehicleId === null || hpVehicleId !== pedVehicleId) return;
        const hp = Number(speedoState.hp);
        if (!Number.isFinite(hp) || hp < 0) return;
        const maxHp = Math.max(1000, Number(speedoState.maxHp) || 0, Number(carHp) || 0);
        if (carAlertVehicleId !== hpVehicleId) {
            carAlertVehicleId = hpVehicleId;
            carAlertLowShown = false;
            carAlertCriticalShown = false;
        }
        const lowThreshold = maxHp >= 4000 ? 3000 : 500;
        const criticalThreshold = Math.min(lowThreshold * .5, maxHp * .25);
        if (hp > lowThreshold * 1.12) {
            carAlertLowShown = false;
            carAlertCriticalShown = false;
            return;
        }
        if (hp <= criticalThreshold && !carAlertCriticalShown) {
            carAlertCriticalShown = true;
            carAlertLowShown = true;
            showCarAlert('critical', hp, maxHp);
        } else if (hp <= lowThreshold && !carAlertLowShown) {
            carAlertLowShown = true;
            showCarAlert('low', hp, maxHp);
        }
    }

    function updateVehicleNotice() {
        const now = performance.now();
        if (carAlertEnabled) checkCarAlert(now);
        const canWarn = speedoState.visible && speedoState.isDriver && now >= vehicleExitUntil;
        const showOldHp = activeWarnings.hp && !carAlertEnabled;
        const key = canWarn ? (showOldHp ? 'hp' : '') + (activeWarnings.fuel ? 'fuel' : '') : '';
        if (!key) {
            vehicleNotice.classList.remove('notice-visible');
            noticeKey = ''; noticeUntil = 0;
            return;
        }
        noticeHp.textContent = showOldHp ? 'Пора в сервис — прочность ' + Math.round(speedoState.hp) + ' HP.' : '';
        noticeFuel.textContent = activeWarnings.fuel ? 'Пора заправиться — осталось ' + Math.round(speedoState.fuel) + ' л.' : '';
        if (key !== noticeKey || now - noticeLastShown >= 45000) {
            noticeLastShown = now; noticeUntil = now + 6000;
        }
        noticeKey = key;
        vehicleNotice.classList.toggle('notice-visible', now < noticeUntil);
    }

    window.__gtCarAlertSet = function(value) {
        const next = Boolean(value);
        if (next === carAlertEnabled) return;
        carAlertEnabled = next;
        if (next) {
            carAlertVehicleId = null;
            carAlertLowShown = false;
            carAlertCriticalShown = false;
        } else {
            hideCarAlert();
        }
        updateVehicleNotice();
    };

    window.__gtCarAlertTheme = function(kind) {
        const palettes = {
            usual:  { accent: '#69b8c1', border: 'rgba(105,184,193,.34)', glow: 'rgba(105,184,193,.13)' },
            winter: { accent: '#a9dff2', border: 'rgba(169,223,242,.38)', glow: 'rgba(169,223,242,.15)' },
            sakura: { accent: '#ee9fc2', border: 'rgba(238,159,194,.38)', glow: 'rgba(238,159,194,.15)' },
            cosmo:  { accent: '#a99bff', border: 'rgba(169,155,255,.38)', glow: 'rgba(169,155,255,.16)' }
        };
        const palette = palettes[kind] || palettes.usual;
        gtCarAlert.style.setProperty('--gt-ca-accent', palette.accent);
        gtCarAlert.style.setProperty('--gt-ca-border', palette.border);
        gtCarAlert.style.setProperty('--gt-ca-glow', palette.glow);
    };

    window.__gtCarAlertTheme(window.__gtCarAlertInitialTheme || 'usual');
    setInterval(updateVehicleNotice, 1000);

    const warningIcons = new WeakMap();
    function setVehicleWarning(valueEl, active) {
        if (!valueEl) return;
        activeWarnings[valueEl === dom.hpVal ? 'hp' : 'fuel'] = active;
        updateVehicleNotice();
        const block = valueEl.closest('.speedo-stat-block');
        if (!block) return;
        block.classList.toggle('speedo-warning', active);
        const icon = block.querySelector('.speedo-stat-icon');
        const old = icon && icon.querySelector('.gt-old'); // [GomezTools] a drawn icon lies next to it
        if (old) {
            if (!warningIcons.has(old)) warningIcons.set(old, old.textContent);
            old.textContent = active ? '\u26a0' : warningIcons.get(old);
        }
    }
    let prevSpeedoHp = -1;
    function updateSpeedoHP() {
        if (!dom.hpVal || (speedoState.hp + ":" + speedoState.maxHp) === prevSpeedoHp) return;
        dom.hpVal.textContent = Math.round(speedoState.hp);
        const most = Math.max(speedoState.maxHp || 1000, carHp);
        const warningThreshold = most >= 4000 ? 3000 : 500;
        setVehicleWarning(dom.hpVal, speedoState.hp <= warningThreshold);
        if (dom.hpFill) {
            const hpPct = Math.min(Math.max((speedoState.hp / most) * 100, 0), 100);
            dom.hpFill.style.width = hpPct.toFixed(1) + '%';
            if (hpPct < 25) {
                dom.hpFill.style.background = 'linear-gradient(90deg, #ff1744, #ff5252)';
            } else if (hpPct < 50) {
                dom.hpFill.style.background = 'linear-gradient(90deg, #ff9100, #ffd600)';
            } else {
                dom.hpFill.style.background = 'linear-gradient(90deg, #00c853, #76ff03)';
            }
        }
        prevSpeedoHp = speedoState.hp + ":" + speedoState.maxHp;
    }

    let prevSpeedoFuel = -1;
    function updateSpeedoFuel() {
        if (!dom.fuelVal || (speedoState.fuel + ":" + speedoState.maxFuel) === prevSpeedoFuel) return;
        dom.fuelVal.textContent = Math.round(speedoState.fuel);
        setVehicleWarning(dom.fuelVal, speedoState.fuel <= 15);
        if (dom.fuelFill) {
            const fuelPct = Math.min(Math.max((speedoState.fuel / (speedoState.maxFuel || 100)) * 100, 0), 100);
            dom.fuelFill.style.width = fuelPct.toFixed(1) + '%';
            dom.fuelFill.style.background = speedoState.fuel <= 15 ? '#ff5252' : '';
        }
        prevSpeedoFuel = speedoState.fuel + ":" + speedoState.maxFuel;
    }

    let prevSpeedoMileage = -1;
    function updateSpeedoMileage() {
        if (!dom.mileage) return;
        const rounded = Math.round(speedoState.mileage);
        if (rounded === prevSpeedoMileage) return;
        dom.mileage.textContent = rounded + ' KM';
        prevSpeedoMileage = rounded;
    }

    function updateSpeedoIndicators() {
        const values = [speedoState.doors, speedoState.lights, speedoState.engine, speedoState.turnLeft, speedoState.turnRight];
        const key = values.join(':');
        if (!changed('indicators', key)) return;
        const elements = [dom.indDoor, dom.indLights, dom.indEngine];
        elements.forEach((el, i) => {
            if (hudFeedback && renderedValues['indicator' + i] !== undefined && renderedValues['indicator' + i] !== values[i]) restartAnimation(el, 'hud-status-feedback');
            renderedValues['indicator' + i] = values[i];
        });
        if (dom.indDoor) {
            if (speedoState.doors) dom.indDoor.classList.add('speedo-ind-active-door');
            else dom.indDoor.classList.remove('speedo-ind-active-door');
        }
        if (dom.indLights) {
            if (speedoState.lights) dom.indLights.classList.add('speedo-ind-active-lights');
            else dom.indLights.classList.remove('speedo-ind-active-lights');
        }
        if (dom.indEngine) {
            if (speedoState.engine) dom.indEngine.classList.add('speedo-ind-active-engine');
            else dom.indEngine.classList.remove('speedo-ind-active-engine');
        }
        if (dom.turnLeft) {
            if (speedoState.turnLeft) dom.turnLeft.classList.add('speedo-turn-active');
            else dom.turnLeft.classList.remove('speedo-turn-active');
        }
        if (dom.turnRight) {
            if (speedoState.turnRight) dom.turnRight.classList.add('speedo-turn-active');
            else dom.turnRight.classList.remove('speedo-turn-active');
        }
    }

    function updateSpeedoUI() {
        updateSpeedoVisibility();
        updateSpeedoHP();
        updateSpeedoFuel();
        updateSpeedoMileage();
        updateSpeedoIndicators();
    }

    const SPEED_COEFFICIENT = 179.28625;
    const origOnVehSpeed = window.cef.onVehSpeed;
    window.cef.onVehSpeed = (vehId, speed) => {
        if (origOnVehSpeed) try { origOnVehSpeed(vehId, speed); } catch(e) {}
        const raw = Number(speed) || 0;
        const sampleSpeed = Math.max(0, raw * SPEED_COEFFICIENT);
        if (!Number.isFinite(sampleSpeed)) return;
        const sampleTime = performance.now();
        if (speedSample && speedSample.vehicle === vehId) {
            const elapsed = (sampleTime - speedSample.time) / 1000;
            if (elapsed >= 0.016 && elapsed < 1) {
                const rate = Math.min(Math.abs(sampleSpeed - speedSample.speed) / elapsed, 500);
                const blend = 1 - Math.exp(-elapsed * 10);
                speedChangeRate += (rate - speedChangeRate) * blend;
                speedSample = {vehicle: vehId, speed: sampleSpeed, time: sampleTime};
            } else if (elapsed >= 1) {
                speedChangeRate = 0;
                speedSample = {vehicle: vehId, speed: sampleSpeed, time: sampleTime};
            }
        } else {
            speedChangeRate = 0;
            speedSample = {vehicle: vehId, speed: sampleSpeed, time: sampleTime};
        }
        const kmh = Math.round(sampleSpeed);
        speedoState.speed = Math.max(0, kmh);
        if (speedoState.isDriver) {
            if (!speedoState.visible) {
                speedoState.visible = true;
                updateSpeedoVisibility();
            }
            startSpeedoAnimIfNeeded();
        } else if (speedoState.visible) {
            speedoState.visible = false;
            updateSpeedoVisibility();
        }
    };

    const origOnVehHitpoints = window.cef.onVehHitpoints;
    window.cef.onVehHitpoints = (vehId, hp) => {
        if (origOnVehHitpoints) try { origOnVehHitpoints(vehId, hp); } catch(e) {}
        const val = Number(hp);
        if (!Number.isFinite(val) || val < 0) return;
        if (hpVehicleId !== vehId) {
            hpVehicleId = vehId;
            speedoState.maxHp = Math.max(1000, val);
            prevSpeedoHp = -1;
        }
        speedoState.hp = val;
        if (val > speedoState.maxHp) speedoState.maxHp = val;
        updateSpeedoHP();
        checkCarAlert(performance.now());
    };

    const origOnVehLights = window.cef.onVehLights;
    window.cef.onVehLights = (vehId, lights) => {
        if (origOnVehLights) try { origOnVehLights(vehId, lights); } catch(e) {}
        speedoState.lights = Boolean(lights);
        updateSpeedoIndicators();
    };

    const origOnVehClosed = window.cef.onVehClosed;
    window.cef.onVehClosed = (vehId, closed) => {
        if (origOnVehClosed) try { origOnVehClosed(vehId, closed); } catch(e) {}
        speedoState.doors = Boolean(closed);
        updateSpeedoIndicators();
    };

    const origOnVehEngine = window.cef.onVehEngine;
    window.cef.onVehEngine = (vehId, engine) => {
        if (origOnVehEngine) try { origOnVehEngine(vehId, engine); } catch(e) {}
        speedoState.engine = Boolean(engine);
        updateSpeedoIndicators();
    };

    const origOnPedDriver = window.cef.onPedDriver;
    window.cef.onPedDriver = (pedId, isDriver) => {
        if (origOnPedDriver) try { origOnPedDriver(pedId, isDriver); } catch(e) {}
        const now = performance.now();
        const drv = Boolean(isDriver);
        if (!drv && speedoState.isDriver) vehicleExitUntil = now + 1100;
        speedoState.isDriver = drv;
        speedoState.visible = drv;
        updateSpeedoVisibility();
        if (!drv) {
            hpVehicleId = null;
            hideCarAlert();
        }
        updateVehicleNotice();
    };

    const origOnPedVehicle = window.cef.onPedVehicle;
    window.cef.onPedVehicle = (vehId, inVehicle) => {
        if (origOnPedVehicle) try { origOnPedVehicle(vehId, inVehicle); } catch(e) {}
        if (!inVehicle) {
            vehicleExitUntil = performance.now() + 1100;
            pedVehicleId = null;
            hpVehicleId = null;
            speedoState.isDriver = false;
            speedoState.visible = false;
            updateSpeedoVisibility();
            hideCarAlert();
            updateVehicleNotice();
        } else {
            pedVehicleId = vehId;
            hpVehicleId = null; // wait for this vehicle's fresh HP event
        }
    };

    const origOnTurnState = window.cef.onTurnState;
    window.cef.onTurnState = (state) => {
        if (origOnTurnState) try { origOnTurnState(state); } catch(e) {}
        speedoState.turnLeft = (state === 1 || state === 3);
        speedoState.turnRight = (state === 2 || state === 3);
        updateSpeedoIndicators();
    };

    updateUI();
    // Force native Arizona HUD off immediately
    try {
        const fn = window.__origExecuteEvent || window.executeEvent;
        if (typeof fn === 'function') {
            fn.call(window, 'event.hudSA.updateSanAndreasHudVisible', '[false]');
            fn.call(window, 'event.hudViceCity.updateViceCityHudVisible', '[false]');
        }
    } catch(e) {}
    cefInstalled = Object.assign({}, window.cef);
    // ========================================================================
    // ARIZONAHUD 3.0 RELIABLE LUA <-> CEF BRIDGE CLIENT (P1.2 INTEGRATION)
    // ========================================================================
    (function initBridge() {
        const PROTOCOL_PREFIX = 'ARZHUD|';
        const DEDUP_CACHE_SIZE = 64;

        const BridgeClient = {
            currentSession: null,
            processedSeqs: new Set(),
            processedSeqOrder: [],
            handlers: {},
            isReady: true,
            componentReady: { widgets: false, radar: false },

            sendUplink: function (payloadObj) {
                try {
                    if (typeof cef !== 'undefined' && typeof cef.SendMessage === 'function') {
                        const jsonStr = JSON.stringify(payloadObj);
                        cef.SendMessage(PROTOCOL_PREFIX + jsonStr, 0);
                        return true;
                    }
                } catch (e) {
                    console.warn('[ArzBridgeClient] Uplink send error:', e);
                }
                return false;
            },

            registerCommand: function (cmdName, fn) {
                this.handlers[cmdName] = fn;
            },

            receiveHandshake: function (msg) {
                if (!msg || !msg.session) return;
                this.currentSession = String(msg.session);
                this.processedSeqs.clear();
                this.processedSeqOrder = [];
                this.componentReady = { widgets: false, radar: false };

                this.sendUplink({
                    session: this.currentSession,
                    type: 'READY',
                    ts: Date.now()
                });

                if (typeof window.setWidgetConfig === 'function') {
                    this.notifyComponentReady('widgets');
                }
                if (typeof window.setRadarConfig === 'function') {
                    this.notifyComponentReady('radar');
                }
            },

            notifyReady: function () {
                this.isReady = true;
                if (this.currentSession) {
                    this.sendUplink({
                        session: this.currentSession,
                        type: 'READY',
                        ts: Date.now()
                    });
                    if (typeof window.setWidgetConfig === 'function') {
                        this.notifyComponentReady('widgets');
                    }
                    if (typeof window.setRadarConfig === 'function') {
                        this.notifyComponentReady('radar');
                    }
                }
            },

            notifyComponentReady: function (name) {
                if (!name || typeof name !== 'string') return;
                if (name === 'widgets' && typeof window.setWidgetConfig !== 'function') return;
                if (name === 'radar' && typeof window.setRadarConfig !== 'function') return;

                if (this.currentSession) {
                    if (!this.componentReady[name]) {
                        this.componentReady[name] = true;
                        this.sendUplink({
                            session: this.currentSession,
                            type: 'EVENT',
                            name: 'component_ready',
                            data: { component: name, ts: Date.now() }
                        });
                    }
                }
            },

            receiveStream: function (eventName, data) {
                if (typeof window.executeCustomEvent === 'function') {
                    try {
                        window.executeCustomEvent(eventName, data);
                    } catch (e) {
                        console.error('[ArzBridgeClient] Stream dispatch error:', eventName, e);
                    }
                }
            },

            receiveCommand: function (msg) {
                if (!msg || typeof msg !== 'object') return;

                // 1. Mandatory Session check: drop commands from invalid or mismatched sessions
                if (!msg.session || String(msg.session) !== String(this.currentSession)) {
                    console.warn('[ArzBridgeClient] Dropping command from invalid/mismatched session:', msg ? msg.session : null, 'current:', this.currentSession);
                    return;
                }

                const seq = Number(msg.seq);
                if (!Number.isInteger(seq) || seq <= 0) {
                    console.warn('[ArzBridgeClient] Dropping command with invalid seq:', msg.seq);
                    return;
                }

                // 2. Deduplication check: if previously succeeded, acknowledge DUPLICATE_OK without re-running
                if (this.processedSeqs.has(seq)) {
                    this.sendUplink({
                        session: this.currentSession,
                        type: 'ACK',
                        seq: seq,
                        status: 'DUPLICATE_OK'
                    });
                    return;
                }

                // 3. Execute registered command handler BEFORE adding to processedSeqs
                let execOk = true;
                let execErr = null;
                const handler = this.handlers[msg.cmd];

                if (typeof handler === 'function') {
                    try {
                        handler(msg.payload);
                    } catch (e) {
                        execOk = false;
                        execErr = String(e);
                        console.error('[ArzBridgeClient] Command execution failed:', msg.cmd, e);
                    }
                } else if (typeof window[msg.cmd] === 'function') {
                    try {
                        window[msg.cmd](msg.payload);
                    } catch (e) {
                        execOk = false;
                        execErr = String(e);
                        console.error('[ArzBridgeClient] Window function execution failed:', msg.cmd, e);
                    }
                } else {
                    execOk = false;
                    execErr = 'COMMAND_NOT_FOUND: ' + msg.cmd;
                }

                // 4. CRITICAL FIX: Only record in processedSeqs if execution was successful!
                if (execOk) {
                    this.processedSeqs.add(seq);
                    this.processedSeqOrder.push(seq);
                    if (this.processedSeqOrder.length > DEDUP_CACHE_SIZE) {
                        const oldest = this.processedSeqOrder.shift();
                        this.processedSeqs.delete(oldest);
                    }
                }

                // 5. Send ACK back to Lua
                this.sendUplink({
                    session: this.currentSession,
                    type: 'ACK',
                    seq: seq,
                    status: execOk ? 'OK' : 'ERROR',
                    error: execErr
                });
            },

            receiveCommandDirect: function (cmdName, payload) {
                const handler = this.handlers[cmdName] || window[cmdName];
                if (typeof handler === 'function') {
                    try {
                        handler(payload);
                    } catch (e) {
                        console.error('[ArzBridgeClient] Direct command execution failed:', cmdName, e);
                    }
                }
            }
        };

        // Register core HUD commands with explicit error reporting
        BridgeClient.registerCommand('setWidgetConfig', function (payload) {
            if (typeof window.setWidgetConfig === 'function') {
                window.setWidgetConfig(payload);
            } else {
                window.__pendingWidgetConfig = payload;
                throw new Error('PENDING_BUFFERED: window.setWidgetConfig not ready');
            }
        });

        BridgeClient.registerCommand('setRadarConfig', function (payload) {
            if (typeof window.setRadarConfig === 'function') {
                window.setRadarConfig(payload);
            } else {
                window.__pendingRadarConfig = payload;
                throw new Error('PENDING_BUFFERED: window.setRadarConfig not ready');
            }
        });

        BridgeClient.registerCommand('setHudStyle', function (payload) {
            if (typeof window.setHudStyle === 'function') {
                window.setHudStyle(payload);
            } else {
                throw new Error('HANDLER_UNAVAILABLE: window.setHudStyle not found');
            }
        });

        BridgeClient.registerCommand('setHudViewMode', window.setHudViewMode);
        BridgeClient.registerCommand('setHudSnowLevel', window.setHudSnowLevel);
        BridgeClient.registerCommand('setStaminaHidden', window.setStaminaHidden);

        BridgeClient.registerCommand('setSpeedoCompact', function (payload) {
            if (typeof window.setSpeedoCompact === 'function') {
                window.setSpeedoCompact(payload);
            } else {
                throw new Error('HANDLER_UNAVAILABLE: window.setSpeedoCompact not found');
            }
        });

        BridgeClient.registerCommand('setNumberFormat', function (payload) {
            if (typeof window.setNumberFormat === 'function') {
                window.setNumberFormat(payload);
            } else {
                throw new Error('HANDLER_UNAVAILABLE: window.setNumberFormat not found');
            }
        });

        BridgeClient.registerCommand('setHudIdentity', function (payload) {
            if (typeof window.setHudIdentity === 'function') {
                const id = (payload && payload.id !== undefined) ? payload.id : 0;
                const online = (payload && payload.online !== undefined) ? payload.online : 0;
                window.setHudIdentity(id, online);
            } else {
                throw new Error('HANDLER_UNAVAILABLE: window.setHudIdentity not found');
            }
        });

        window.__arzBridge = BridgeClient;
    })();

    // [FIX 2026-12-21] Our overlays must never cover Arizona's own windows (inventory, vehicle menu,
    // /time, phone...). Arizona sets almost no z-index on its windows: their order comes from DOM
    // order. So our layers get z-index 0 and are kept as the FIRST children of <body>: then every
    // Arizona element that comes later in the page (all its windows) paints above them.
    // The settings menu and toasts are not touched: they stay on top.
    const BOTTOM_LAYER_IDS = ['my-custom-hud', 'my-custom-speedo', 'arizona-radar-frame', 'arz-online-banner', 'arizona-vehicle-notice', 'gt-car-alert', 'hud-green-zone'];
    (function installBottomLayers() {
        let style = document.getElementById('arz-bottom-layers-style');
        if (!style) {
            style = document.createElement('style');
            style.id = 'arz-bottom-layers-style';
            (document.head || document.documentElement).appendChild(style);
        }
        style.textContent = BOTTOM_LAYER_IDS.map(id => '#' + id).join(', ') + ' { z-index: 0 !important; }';
        const isBottom = el => !!el && BOTTOM_LAYER_IDS.indexOf(el.id) !== -1;
        const sink = () => {
            const body = document.body;
            if (!body) return;
            for (let i = BOTTOM_LAYER_IDS.length - 1; i >= 0; i--) {
                const el = document.getElementById(BOTTOM_LAYER_IDS[i]);
                if (!el || el.parentNode !== body) continue;
                // already inside the leading run of our layers: leave it (no needless DOM moves)
                let prev = el.previousElementSibling, inRun = true;
                while (prev) { if (!isBottom(prev)) { inRun = false; break; } prev = prev.previousElementSibling; }
                if (!inRun) body.insertBefore(el, body.firstChild);
            }
        };
        if (window.__arzBottomLayerObserver) window.__arzBottomLayerObserver.disconnect();
        const observer = new MutationObserver((records) => {
            if (disposed) { observer.disconnect(); return; }
            for (let i = 0; i < records.length; i++) {
                const added = records[i].addedNodes;
                for (let j = 0; j < added.length; j++) {
                    if (added[j].nodeType === 1 && isBottom(added[j])) { sink(); return; }
                }
            }
        });
        if (document.body) observer.observe(document.body, { childList: true }); // direct children only: cheap
        window.__arzBottomLayerObserver = observer;
        sink();
    })();

    setInterval(() => {
        if (disposed || !document.body) return;
        if (!document.body.contains(container)) document.body.appendChild(container);
        if (!document.body.contains(speedo)) document.body.appendChild(speedo);
        installEventHook();
    }, 3000);
    console.log('[Arizona HUD] Studio 3.0 Daily Money Tracker Active!');
})();