// GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
// ============================================================================
// Arizona RP - Radar / Minimap Decorative Frame Customizer (Phase 2A)
// ============================================================================
(function() {
    'use strict';

    if (window.__arizonaRadarDispose) {
        try { window.__arizonaRadarDispose(); } catch (e) {}
    }

    var FRAME_ELEMENT_ID = 'arizona-radar-frame';

    var THEMES = {
        amethyst: { main: '#b18cff', acc: '#ff6ad5', glow: 'rgba(177, 140, 255, 0.45)' },
        blood:    { main: '#ff3b55', acc: '#ff6a7f', glow: 'rgba(255, 59, 85, 0.45)' },
        ice:      { main: '#00e5ff', acc: '#8fd3ff', glow: 'rgba(0, 229, 255, 0.45)' },
        gold:     { main: '#f2c46b', acc: '#fff1c2', glow: 'rgba(242, 196, 107, 0.45)' },
        toxic:    { main: '#7dff9a', acc: '#d4ff3b', glow: 'rgba(125, 255, 154, 0.45)' },
        neon:     { main: '#00f0ff', acc: '#ff2bd6', glow: 'rgba(255, 43, 214, 0.45)' }
    };

    var currentConfig = {
        enabled: false,
        theme: 'amethyst',
        frameStyle: 'follow',
        frameAnim: true,
        glow: 60,
        offsetX: 0,
        offsetY: 0,
        scale: 100,
        calibrating: false
    };

    var anchorElement = null;
    var lastGeometry = null;
    var layoutTimer = null;
    var roomTick = 0;

    // [2026-12-14] The district plate is lifted (translateY) so the radar frame keeps its full top ornaments.
    // The radar position is still computed from the plate's ORIGINAL place (rect + current lift), so no feedback loop.
    function setPlateShift(px) {
        var p = anchorElement;
        if (!p) return;
        px = Math.max(0, Math.round(px || 0));
        if ((p.__arzShift || 0) === px) return;
        if (!p.__arzShiftInit) {
            p.__arzShiftInit = true;
            p.__arzOrigTf = p.style.transform || '';
        }
        p.style.transform = px ? ('translateY(' + (-px) + 'px)' + (p.__arzOrigTf ? ' ' + p.__arzOrigTf : '')) : p.__arzOrigTf;
        p.__arzShift = px;
    }

    function stopTracking() {
        setPlateShift(0);
        if (layoutTimer !== null) clearInterval(layoutTimer);
        layoutTimer = null;
        anchorElement = null;
        lastGeometry = null;
    }

    function hexToRgb(hex) {
        var clean = hex.replace('#', '');
        if (clean.length === 3) {
            clean = clean[0] + clean[0] + clean[1] + clean[1] + clean[2] + clean[2];
        }
        var num = parseInt(clean, 16);
        return [ (num >> 16) & 255, (num >> 8) & 255, num & 255 ];
    }

    function visibleRect(el) {
        if (!el || !document.body.contains(el)) return null;
        var rect = el.getBoundingClientRect();
        if (!(rect.width > 0 && rect.height > 0 && rect.bottom > 0 && rect.right > 0 &&
              rect.left < window.innerWidth && rect.top < window.innerHeight)) return null;
        var style = window.getComputedStyle(el);
        return style.visibility === 'visible' && style.opacity !== '0' ? rect : null;
    }

    function getReadyGeoRect() {
        var rect = anchorElement && anchorElement.matches('.hud-geo-position, .hud__geo-position')
            ? visibleRect(anchorElement) : null;
        if (rect) return rect;
        anchorElement = null;
        var candidates = document.querySelectorAll('.hud-geo-position, .hud__geo-position');
        for (var i = 0; i < candidates.length; i++) {
            rect = visibleRect(candidates[i]);
            if (rect) {
                anchorElement = candidates[i];
                return rect;
            }
        }
        return null;
    }

    function calculateGeometry(cfg) {
        var s = typeof cfg.scale === 'number' ? Math.max(40, Math.min(200, cfg.scale)) / 100 : 1.0;
        var ox = typeof cfg.offsetX === 'number' ? cfg.offsetX : 0;
        var oy = typeof cfg.offsetY === 'number' ? cfg.offsetY : 0;

        var vh = window.innerHeight || 1080;
        var vw = window.innerWidth || 1920;

        // Try to anchor to .hud-geo-position banner
        var rect = getReadyGeoRect();
        if (rect) {
            var ms = Math.round(vh * 0.26 * s);
            var mx = Math.round(rect.left + ox);
            var plateBottom = rect.bottom + ((anchorElement && anchorElement.__arzShift) || 0); // original place
            var my = Math.round(plateBottom + 4 + oy);
            return { left: mx, top: my, size: ms, anchored: true, plateBottom: plateBottom };
        }

        // Safe fallback based on native GTA SA radar viewport coordinates
        var fallbackSize = Math.round(vh * 0.26 * s);
        var fallbackLeft = Math.round(vw * 0.038 + ox);
        var fallbackTop = Math.round(vh * 0.70 + oy);
        return { left: fallbackLeft, top: fallbackTop, size: fallbackSize, anchored: false };
    }

    var RADAR_FRAME_K = 1.5;
    // Free screen px under the map before the first visible game text (TAG / nick / PING); null = nothing found.
    // Scans the DOM, so it runs only on geometry changes and every ~5 s.
    function measureBottomRoom(geom, self) {
        var top = geom.top + geom.size, x0 = geom.left, x1 = geom.left + geom.size, best = null;
        var all = document.body.getElementsByTagName('*');
        for (var i = 0; i < all.length; i++) {
            var e = all[i];
            if (e === self || (self && self.contains(e)) || e.id === 'my-custom-hud' || (e.closest && e.closest('#my-custom-hud, #arizona-hud-settings-menu'))) continue;
            var hasText = false;
            for (var c = e.firstChild; c; c = c.nextSibling) {
                if (c.nodeType === 3 && /\S/.test(c.nodeValue)) { hasText = true; break; }
            }
            if (!hasText) continue; // text only: map icons at the edge must not count
            var r = e.getBoundingClientRect();
            if (r.height <= 0 || r.height > 80 || r.right < x0 || r.left > x1 || r.top < top - 2 || r.top > top + 40) continue;
            var cs = window.getComputedStyle(e);
            if (cs.visibility !== 'visible' || cs.opacity === '0') continue;
            var room = Math.max(0, r.top - top);
            if (best === null || room < best) best = room;
        }
        return best;
    }

    function applyFrameStyling(el, cfg, geom) {
        var theme = cfg.theme; // [FIX 2026-12-14] menu theme applies in winter style too (was forced to 'ice')
        var t = THEMES[theme] || THEMES.amethyst;
        var style = cfg.frameStyle || 'follow';
        if (style === 'follow') style = window.__arzWidgetFrameStyle || 'tactical'; // [2026-12-14] "as windows"
        var engine = window.__arzFrames;
        if (engine) style = engine.normalize(style);
        var glowStrength = typeof cfg.glow === 'number' ? Math.max(0, Math.min(100, cfg.glow)) / 100 : 0.6;
        var glowPx = Math.round(2 + glowStrength * 12);
        var glowColor = t.glow;
        var rgbMain = hexToRgb(t.main).join(',');

        el.style.position = 'fixed';
        el.style.left = geom.left + 'px';
        el.style.top = geom.top + 'px';
        el.style.width = geom.size + 'px';
        el.style.height = geom.size + 'px';
        el.style.zIndex = '9000'; // [2026-12-14] above the game's CEF HUD elements (our menu/toasts are 9990+)
        el.style.pointerEvents = 'none';
        el.style.boxSizing = 'border-box';
        el.style.display = 'block';

        if (cfg.calibrating) {
            setPlateShift(0);
            if (window.__arzFrames) window.__arzFrames.remove(el);
            el.__arzCal = true;
            el.style.border = '2px dashed #ffffff';
            el.style.boxShadow = '0 0 10px rgba(0,0,0,0.8), inset 0 0 10px rgba(255,255,255,0.3)';
            el.style.borderRadius = '4px';
            el.innerHTML = '<div style="position: absolute; bottom: -24px; left: 0; white-space: nowrap; font: 700 11px/1.4 \'Montserrat\', sans-serif; color: #fff; background: rgba(10,14,20,0.92); border: 1px solid rgba(255,255,255,0.4); border-radius: 3px; padding: 1px 7px; pointer-events: none;">' +
                '\u0420\u0410\u0414\u0410\u0420: ' + geom.size + 'x' + geom.size + ' | \u0421\u0434\u0432\u0438\u0433: ' + cfg.offsetX + ', ' + cfg.offsetY + ' | \u041c\u0430\u0441\u0448\u0442\u0430\u0431: ' + cfg.scale + '%' + (geom.anchored ? '' : ' [fallback]') +
                '</div>';
            return;
        }

        if (el.__arzCal) { el.innerHTML = ''; el.__arzCal = false; }
        el.style.border = 'none';
        el.style.outline = 'none';
        el.style.boxShadow = 'none';
        el.style.borderRadius = '0';
        // [2026-12-14] SVG frame layer (shared engine from widgets.js)
        // lift the plate by what the full top ornaments need beyond the current gap (offsetY included)
        var plateGap = geom.anchored ? Math.max(0, geom.top - geom.plateBottom) : 0;
        var lift = 0;
        if (engine && geom.anchored && style !== 'none') {
            lift = Math.max(0, Math.ceil(engine.FULL_TOP * RADAR_FRAME_K + 2 - plateGap));
        }
        setPlateShift(lift);
        if (engine) {
            // radar is big and in real screen px: whole frame x1.5 (line ~2.25px), dark halo for light map areas,
            // line ~4px outside the map; top/bottom shrink to the free room (district plate / game text under the map)
            engine.apply(el, { style: style, color: t.main, bg: 'rgba(10,14,20,0.9)', glowPx: Math.round(glowStrength * 6),
                glowColor: glowColor, k: RADAR_FRAME_K,
                // [PERF 2026-12-21] eco mode (/hudeco) drops the endless glint, same as the widget frames
                anim: cfg.frameAnim !== false && !(document.body && document.body.classList.contains('arz-eco')), halo: true,
                topRoom: geom.anchored ? plateGap + lift : null,
                bottomRoom: geom.bottomRoom });
        }
    }

    // The banner can move without resizing (login transitions), or be replaced by CEF.
    // Sample its viewport position even after the first successful measurement.
    function renderRadar(forceStyle) {
        var el = document.getElementById(FRAME_ELEMENT_ID);
        if (!currentConfig.enabled && !currentConfig.calibrating) {
            stopTracking();
            if (el && el.parentNode) el.parentNode.removeChild(el);
            return;
        }
        if (layoutTimer === null) layoutTimer = setInterval(renderRadar, 500);
        if (document.body.getAttribute('data-arz-hud-view') === 'hidden') {
            lastGeometry = null;
            return;
        }

        var geom = calculateGeometry(currentConfig);
        var same = el && lastGeometry && geom.left === lastGeometry.left &&
            geom.top === lastGeometry.top && geom.size === lastGeometry.size &&
            geom.anchored === lastGeometry.anchored && geom.plateBottom === lastGeometry.plateBottom;
        roomTick = (roomTick + 1) % 10;
        if (same && !forceStyle && roomTick !== 0) return;
        geom.bottomRoom = measureBottomRoom(geom, el);
        if (same && !forceStyle && geom.bottomRoom === lastGeometry.bottomRoom) return;

        if (!el) {
            el = document.createElement('div');
            el.id = FRAME_ELEMENT_ID;
            document.body.appendChild(el);
        }
        applyFrameStyling(el, currentConfig, geom);
        lastGeometry = geom;
    }

    function onResize() {
        if (currentConfig.enabled || currentConfig.calibrating) {
            renderRadar();
        }
    }

    window.addEventListener('resize', onResize);

    window.setRadarConfig = function(cfg) {
        try {
            if (cfg) {
                currentConfig = Object.assign({}, currentConfig, cfg);
            }
            renderRadar(true);
        } catch (err) {
            console.error('[Arizona HUD] Error applying radar config:', err);
        }
    };

    window.__arzRadarFrameChanged = function(engineReady) {
        if ((engineReady || currentConfig.frameStyle === 'follow') && (currentConfig.enabled || currentConfig.calibrating)) renderRadar(true);
    };

    window.__arizonaRadarDispose = function() {
        stopTracking();
        window.removeEventListener('resize', onResize);
        var el = document.getElementById(FRAME_ELEMENT_ID);
        if (el && el.parentNode) {
            el.parentNode.removeChild(el);
        }
        delete window.__pendingRadarConfig;
        delete window.setRadarConfig;
        delete window.__arzRadarFrameChanged;
        delete window.__arizonaRadarDispose;
    };

    if (window.__pendingRadarConfig) {
        window.setRadarConfig(window.__pendingRadarConfig);
        delete window.__pendingRadarConfig;
    }

    if (window.__arzBridge && typeof window.__arzBridge.notifyComponentReady === 'function') {
        window.__arzBridge.notifyComponentReady('radar');
    }

    console.log('[Arizona HUD] Radar Decorative Frame Module v1.2 (SVG frames) Loaded.');
})();
