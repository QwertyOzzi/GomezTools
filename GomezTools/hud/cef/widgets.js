// GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
// ============================================================================
// Arizona RP — External CEF Widgets Customizer (Phase 1: Damage, PayDay, Time)
// ============================================================================
(function() {
    'use strict';

    if (window.__arizonaWidgetsDispose) {
        try { window.__arizonaWidgetsDispose(); } catch (e) {}
    }

    var STYLE_ELEMENT_ID = 'arizona-custom-widgets-css';

    var THEMES = {
        amethyst: {
            main: '#b18cff',
            acc: '#ff6ad5',
            bg: 'rgba(17, 13, 24, 0.94)',
            glow: 'rgba(177, 140, 255, 0.45)',
            text: '#f3eaff'
        },
        blood: {
            main: '#ff3b55',
            acc: '#ff6a7f',
            bg: 'rgba(24, 10, 14, 0.94)',
            glow: 'rgba(255, 59, 85, 0.45)',
            text: '#ffebee'
        },
        ice: {
            main: '#00e5ff',
            acc: '#8fd3ff',
            bg: 'rgba(10, 20, 28, 0.94)',
            glow: 'rgba(0, 229, 255, 0.45)',
            text: '#e6faff'
        },
        gold: {
            main: '#f2c46b',
            acc: '#fff1c2',
            bg: 'rgba(24, 20, 10, 0.94)',
            glow: 'rgba(242, 196, 107, 0.45)',
            text: '#fffdf5'
        },
        toxic: {
            main: '#7dff9a',
            acc: '#d4ff3b',
            bg: 'rgba(10, 24, 14, 0.94)',
            glow: 'rgba(125, 255, 154, 0.45)',
            text: '#edffef'
        },
        neon: {
            main: '#00f0ff',
            acc: '#ff2bd6',
            bg: 'rgba(16, 10, 26, 0.94)',
            glow: 'rgba(255, 43, 214, 0.45)',
            text: '#ffffff'
        }
    };

    var currentConfig = {
        enabled: false,
        theme: 'amethyst',
        frameStyle: 'tactical',
        frameAnim: true,
        glow: 60,
        damage: { enabled: true },
        payday: { enabled: true },
        time: { enabled: true }
    };

    function hexToRgb(hex) {
        var clean = hex.replace('#', '');
        if (clean.length === 3) {
            clean = clean[0] + clean[0] + clean[1] + clean[1] + clean[2] + clean[2];
        }
        var num = parseInt(clean, 16);
        return [ (num >> 16) & 255, (num >> 8) & 255, num & 255 ];
    }

    // ========================================================================
    // [2026-12-14] SVG frame engine: styles alt / winter / tactical / none.
    // A frame is a layer (.arzf) laid over the widget with inset -8px. Inside it two groups:
    //   .arzf-l  the frame line (corners, edges, animated scan/glint)  -> full glow
    //   .arzf-g  ornaments (sparks, thorns, chain, frost, icicles, labels) -> weak glow,
    //            so thin details stay sharp at high glow values.
    // Parts are divs painted with currentColor (theme accent) through SVG masks;
    // edges repeat an SVG tile, so a frame fits any widget size.
    // Overhang outside the widget box (CSS px of the widget): 8px band on every side;
    //   alt corner sparks reach 16.9px up/down and 12.9px sideways, winter icicles 20.4px down.
    // Animations touch only transform/opacity and stop when the HUD is hidden or disabled.
    // ========================================================================
    var FRAME_PAD = 8;          // px the frame layer sticks out of the widget box
    var FRAME_LINE = 4.6;       // main line position inside the 8px band (= ~3.4px outside the box)
    var SW = 1.5;               // the single stroke width (1.0px on screen at HUD scale 0.67, 1.5px on the radar)
    var FRAME_NARROW = 200;     // screen px: narrower widgets get no text labels (REC / 01)
    var ORN_GLOW = 0.35;        // ornament glow = line glow * this

    var FRAME_ALIASES = { bracket: 'tactical', minimal: 'tactical', solid: 'tactical', cyber: 'alt', none: 'none',
        alt: 'alt', winter: 'winter', tactical: 'tactical' };
    function normalizeFrameStyle(v) {
        return FRAME_ALIASES[String(v || '')] || 'tactical';
    }

    function svgUrl(w, h, body) {
        var svg = '<svg xmlns="http://www.w3.org/2000/svg" width="' + w + '" height="' + h + '" viewBox="0 0 ' + w + ' ' + h +
            '" fill="none" stroke="#000" stroke-width="' + SW + '" stroke-linecap="round" stroke-linejoin="round">' + body + '</svg>';
        return "url('data:image/svg+xml," + encodeURIComponent(svg) + "')"; // single quotes: lives inside style="..."
    }
    // a part: div painted with currentColor through an SVG mask
    function part(cls, css, w, h, body, repeat, inner) {
        var url = svgUrl(w, h, body);
        var rep = repeat || 'no-repeat';
        return '<div class="arzf-p ' + cls + '" style="' + css +
            '-webkit-mask-image:' + url + ';mask-image:' + url + ';' +
            '-webkit-mask-size:' + w + 'px ' + h + 'px;mask-size:' + w + 'px ' + h + 'px;' +
            '-webkit-mask-repeat:' + rep + ';mask-repeat:' + rep + ';">' + (inner || '') + '</div>';
    }
    // the same corner drawing in 4 corners (top-left drawn, others mirrored)
    function corners(size, body, cls) {
        cls = cls || 'arzf-c';
        var s = 'width:' + size + 'px;height:' + size + 'px;';
        return part(cls, 'left:0;top:0;' + s, size, size, body) +
            part(cls, 'right:0;top:0;' + s + 'transform:scaleX(-1);', size, size, body) +
            part(cls, 'left:0;bottom:0;' + s + 'transform:scaleY(-1);', size, size, body) +
            part(cls, 'right:0;bottom:0;' + s + 'transform:scale(-1,-1);', size, size, body);
    }
    // one horizontal edge between the corners; pos 'top' | 'bottom'; mirror flips the tile vertically
    function hEdge(pos, c, tw, body, mirror, inner) {
        var B = FRAME_PAD;
        return part('arzf-e', 'left:' + c + 'px;right:' + c + 'px;' + pos + ':0;height:' + B + 'px;' + (mirror ? 'transform:scaleY(-1);' : ''),
            tw, B, body, 'round no-repeat', inner);
    }
    // vertical edges: tile drawn for the LEFT edge; right is mirrored
    function vEdges(c, th, leftBody) {
        var B = FRAME_PAD;
        return part('arzf-e', 'top:' + c + 'px;bottom:' + c + 'px;left:0;width:' + B + 'px;', B, th, leftBody, 'no-repeat round') +
            part('arzf-e', 'top:' + c + 'px;bottom:' + c + 'px;right:0;width:' + B + 'px;transform:scaleX(-1);', B, th, leftBody, 'no-repeat round');
    }

    // straight line between corners as a plain div (no mask tiles -> no seams at fractional HUD scale)
    // side: 'top' | 'bottom' | 'left' | 'right'; at: line centre from the layer edge
    function solid(side, c, at, inner) {
        var h = side === 'top' || side === 'bottom';
        var pos = f2(at - SW / 2);
        return '<div class="arzf-p arzf-e" style="' + (h
            ? 'left:' + c + 'px;right:' + c + 'px;' + side + ':' + pos + 'px;height:' + SW + 'px;'
            : 'top:' + c + 'px;bottom:' + c + 'px;' + side + ':' + pos + 'px;width:' + SW + 'px;') + '">' + (inner || '') + '</div>';
    }
    function f2(n) { return Math.round(n * 100) / 100; }

    var L = FRAME_LINE;
    // four-ray sparkle with independent ray lengths (up, right, down, left), thin waist, filled
    function SPARK(cx, cy, u, r, d, l, k) {
        k = k || 0.7;
        return '<path fill="#000" stroke="none" d="M' + f2(cx) + ',' + f2(cy - u) +
            ' Q' + f2(cx + k) + ',' + f2(cy - k) + ' ' + f2(cx + r) + ',' + f2(cy) +
            ' Q' + f2(cx + k) + ',' + f2(cy + k) + ' ' + f2(cx) + ',' + f2(cy + d) +
            ' Q' + f2(cx - k) + ',' + f2(cy + k) + ' ' + f2(cx - l) + ',' + f2(cy) +
            ' Q' + f2(cx - k) + ',' + f2(cy - k) + ' ' + f2(cx) + ',' + f2(cy - u) + 'Z"/>';
    }
    // sharp thorns on a horizontal line y=L: [x, height, dir(-1 out/up, +1 in/down), lean]
    function THORNS_H(list) {
        var d = '';
        list.forEach(function (t) {
            d += 'M' + f2(t[0] - 1) + ',' + L + ' L' + f2(t[0] + t[3]) + ',' + f2(L + t[2] * t[1]) + ' L' + f2(t[0] + 1) + ',' + L + 'Z';
        });
        return '<path fill="#000" stroke="none" d="' + d + '"/>';
    }
    // the same thorns on the vertical line x=L (coordinates swapped)
    function THORNS_V(list) {
        var d = '';
        list.forEach(function (t) {
            d += 'M' + L + ',' + f2(t[0] - 1) + ' L' + f2(L + t[2] * t[1]) + ',' + f2(t[0] + t[3]) + ' L' + L + ',' + f2(t[0] + 1) + 'Z';
        });
        return '<path fill="#000" stroke="none" d="' + d + '"/>';
    }
    var FLAKE = function (cx, cy, r) { // six-arm snowflake, thin
        var d = '';
        for (var i = 0; i < 6; i++) {
            var a = Math.PI / 3 * i - Math.PI / 2, ca = Math.cos(a), sa = Math.sin(a);
            var ex = cx + ca * r, ey = cy + sa * r, mx = cx + ca * r * 0.55, my = cy + sa * r * 0.55;
            var b = r * 0.3, a1 = a + 0.75, a2 = a - 0.75;
            d += 'M' + cx.toFixed(2) + ',' + cy.toFixed(2) + 'L' + ex.toFixed(2) + ',' + ey.toFixed(2) +
                'M' + mx.toFixed(2) + ',' + my.toFixed(2) + 'l' + (Math.cos(a1) * b).toFixed(2) + ',' + (Math.sin(a1) * b).toFixed(2) +
                'M' + mx.toFixed(2) + ',' + my.toFixed(2) + 'l' + (Math.cos(a2) * b).toFixed(2) + ',' + (Math.sin(a2) * b).toFixed(2);
        }
        return '<path stroke-width="1.1" d="' + d + '"/>';
    };

    // Each builder returns { l: frame-line parts, o: ornament parts }
    var FRAME_BUILDERS = {
        // ---------------------------------------------------------- Тактический
        tactical: function () {
            var C = 18;
            var corner = '<path d="M' + L + ',16 V' + L + ' H16"/><path d="M16,' + (L - 2) + ' v4 M' + (L - 2) + ',16 h4"/>';
            var ticks = '<path stroke-opacity=".35" d="M0,' + L + ' H48"/>';
            for (var x = 0; x < 48; x += 12) ticks += '<path d="M' + (x + 6) + ',' + f2(L - (x === 12 ? 3.2 : 1.8)) + ' V' + L + '"/>';
            var vt = '<path stroke-opacity=".35" d="M' + L + ',0 V30"/><path d="M' + f2(L - 1.8) + ',15 H' + L + '"/>';
            var cross = part('arzf-o', 'right:-1px;top:50%;width:11px;height:11px;margin-top:-5.5px;', 11, 11,
                '<circle cx="5.5" cy="5.5" r="2.5"/><path d="M5.5,0.7 v1.7 M5.5,8.6 v1.7 M0.7,5.5 h1.7 M8.6,5.5 h1.7"/>');
            var scan = '<div class="arzf-track"><div class="arzf-scan"></div></div>';
            return {
                l: corners(C, corner) + hEdge('top', C, 48, ticks) + hEdge('bottom', C, 48, ticks, true) + vEdges(C, 30, vt) + scan,
                o: cross + '<span class="arzf-lbl arzf-lbl-tr"><i></i>REC</span><span class="arzf-lbl arzf-lbl-bl">01</span>'
            };
        },
        // ---------------------------------------------------------- Альтушный
        alt: function () {
            var C = 30;
            // line legs start a little away from the corner point, the spark sits in the gap
            var legs = '<path d="M' + L + ',' + C + ' V' + f2(L + 3.4) + ' M' + f2(L + 3.4) + ',' + L + ' H' + C + '"/>';
            // short sharp thorns from the corner along both legs: out (-1) long, in (+1) short, leaning away from the corner
            var th = [[10.5, 4.4, -1, 1.6], [14, 2.6, 1, 1], [17.8, 3.4, -1, 1.3], [21.6, 2, 1, 0.8], [25.2, 2.3, -1, 0.9]];
            var thorns = THORNS_H(th) + THORNS_V(th);
            // bottom: a real chain - flat open links alternating with edge-on (solid, thin) links, tile 12px
            var chain = '<ellipse cx="0" cy="' + L + '" rx="3.5" ry="2.1"/><ellipse cx="12" cy="' + L + '" rx="3.5" ry="2.1"/>' +
                '<ellipse fill="#000" stroke="none" cx="6" cy="' + L + '" rx="3.7" ry=".75"/>';
            // corner sparks: long thin four-ray stars on the corner point, rays leave the corner (vertical ray longest)
            var su = 12.5, sr = 6, sd = 7, sl = 8.5;           // up / right / down / left for the top-left corner
            var bw = sl + sr + 2, bh = su + sd + 2, cx = sl + 1, cy = su + 1;
            var sp = SPARK(cx, cy, su, sr, sd, sl, 0.75);
            var sx = f2(L - cx), sy = f2(L - cy), box = 'width:' + bw + 'px;height:' + bh + 'px;';
            var sparks =
                part('arzf-s arzf-s1 arzf-to', 'left:' + sx + 'px;top:' + sy + 'px;' + box, bw, bh, sp) +
                part('arzf-s arzf-s2 arzf-to', 'right:' + sx + 'px;top:' + sy + 'px;' + box + 'transform:scaleX(-1);', bw, bh, sp) +
                part('arzf-s arzf-s3 arzf-hang', 'left:' + sx + 'px;bottom:' + sy + 'px;' + box + 'transform:scaleY(-1);', bw, bh, sp) +
                part('arzf-s arzf-s4 arzf-hang', 'right:' + sx + 'px;bottom:' + sy + 'px;' + box + 'transform:scale(-1,-1);', bw, bh, sp) +
                // compact bottom (radar: game text under the map): short downward ray
                part('arzf-s arzf-s3 arzf-tb', 'left:' + f2(L - 9.5) + 'px;bottom:' + f2(L - 5) + 'px;width:16.5px;height:15px;transform:scaleY(-1);', 16.5, 15, SPARK(9.5, 5, 3.5, 6, 9, 8.5, 0.7)) +
                part('arzf-s arzf-s4 arzf-tb', 'right:' + f2(L - 9.5) + 'px;bottom:' + f2(L - 5) + 'px;width:16.5px;height:15px;transform:scale(-1,-1);', 16.5, 15, SPARK(9.5, 5, 3.5, 6, 9, 8.5, 0.7)) +
                // tight top (radar under the plate): short upward ray
                part('arzf-s arzf-s1 arzf-tt', 'left:' + f2(L - 9.5) + 'px;top:' + f2(L - 5) + 'px;width:16.5px;height:15px;', 16.5, 15, SPARK(9.5, 5, 3.5, 6, 9, 8.5, 0.7)) +
                part('arzf-s arzf-s2 arzf-tt', 'right:' + f2(L - 9.5) + 'px;top:' + f2(L - 5) + 'px;width:16.5px;height:15px;transform:scaleX(-1);', 16.5, 15, SPARK(9.5, 5, 3.5, 6, 9, 8.5, 0.7)) +
                part('arzf-s arzf-s5 arzf-to', 'right:40px;top:-4px;width:9px;height:11px;', 9, 11, SPARK(4.5, 5.5, 5.5, 3, 5, 3, 0.5));
            // small pointed cross, top centre, on the line
            var cross = part('arzf-o arzf-to', 'left:50%;top:' + f2(L - 11.5) + 'px;width:10px;height:15px;margin-left:-5px;', 10, 15,
                '<path fill="#000" stroke="none" d="M5,0 L5.8,1.9 L5.8,3.7 L8.3,3.7 L10,4.5 L8.3,5.3 L5.8,5.3 L5.8,12.6 L5,15 L4.2,12.6 L4.2,5.3 L1.7,5.3 L0,4.5 L1.7,3.7 L4.2,3.7 L4.2,1.9 Z"/>');
            return {
                l: corners(C, legs) + solid('top', C, L) + solid('left', C, L) + solid('right', C, L) +
                    solid('bottom', C, L).replace('arzf-p arzf-e', 'arzf-p arzf-e arzf-tbl'), // plain bottom line when the chain has no room
                o: corners(C, thorns, 'arzf-c arzf-co') + hEdge('bottom', C - 4, 12, chain, true).replace('arzf-p arzf-e', 'arzf-p arzf-e arzf-chain') + cross + sparks
            };
        },
        // ---------------------------------------------------------- Зимний
        winter: function () {
            var C = 22;
            var cornerLine = '<path d="M' + L + ',21 V11 M11,' + L + ' H21"/>';
            var crystal = '<path fill="#000" fill-opacity=".28" d="M0.9,10.6 L2.9,2.9 L10.6,0.9 L8.2,5.2 L5.2,8.2 Z"/>' +
                '<path stroke-width="1.1" d="M2.9,2.9 L8.2,5.2 M2.9,2.9 L5.2,8.2 M10.6,0.9 L14.6,3.2 L11,' + L + ' M0.9,10.6 L3.2,14.6 L' + L + ',11"/>';
            var frost = '<path fill="#000" fill-opacity=".7" stroke="none" d="M3.4,' + L + ' L4.4,1.6 L5.4,' + L + 'Z M11.6,' + L + ' L12.2,2.9 L12.8,' + L + 'Z M15.2,' + L + ' L15.6,3.6 L16,' + L + 'Z"/>';
            var sideFrost = '<path fill="#000" fill-opacity=".7" stroke="none" d="M' + L + ',6 L1.9,7 L' + L + ',8Z"/><circle fill="#000" stroke="none" cx="1.9" cy="15" r=".7"/>';
            // icicles hang from the bottom line: tile 128, sparse, lengths 3.5..15
            var ic = [[12, 12, 1.9], [30, 4, 1.2], [66, 15, 2.2], [92, 6.5, 1.5], [113, 3.5, 1.1]];
            var icBody = '';
            ic.forEach(function (p) {
                icBody += '<path fill="#000" fill-opacity=".55" d="M' + f2(p[0] - p[2]) + ',0 L' + p[0] + ',' + p[1] + ' L' + f2(p[0] + p[2]) + ',0Z"/>';
            });
            var icicles = part('arzf-e arzf-ic arzf-hang', 'left:' + (C - 2) + 'px;right:' + (C - 2) + 'px;bottom:-12.4px;height:17px;', 128, 17, icBody, 'round no-repeat');
            var flakes = part('arzf-o arzf-to', 'right:32px;top:-4px;width:12px;height:12px;', 12, 12, FLAKE(6, 6, 5)) +
                part('arzf-o', 'left:-3px;top:46%;width:8px;height:8px;', 8, 8, FLAKE(4, 4, 3.2));
            var glint = '<div class="arzf-glint"></div>';
            return {
                l: corners(C, cornerLine) + solid('top', C, L, glint) + solid('bottom', C, L, glint) + solid('left', C, L) + solid('right', C, L),
                o: corners(C, crystal) + hEdge('top', C, 18, frost) + vEdges(C, 20, sideFrost) + icicles + flakes
            };
        },
        none: function () { return { l: '', o: '' }; }
    };
    var frameHtmlCache = {};
    function frameHtml(style) {
        style = normalizeFrameStyle(style);
        if (!(style in frameHtmlCache)) {
            var b = FRAME_BUILDERS[style]();
            frameHtmlCache[style] = b.l || b.o ? '<div class="arzf-l">' + b.l + '</div><div class="arzf-g">' + b.o + '</div>' : '';
        }
        return frameHtmlCache[style];
    }

    var FRAME_CSS_ID = 'arizona-frame-engine-css';
    function injectFrameCss() {
        if (document.getElementById(FRAME_CSS_ID)) return;
        var st = document.createElement('style');
        st.id = FRAME_CSS_ID;
        st.textContent = [
            '.arzf { position:absolute; left:-8px; top:-8px; right:-8px; bottom:-8px; pointer-events:none; z-index:3; contain:layout style; }',
            '.arzf-l, .arzf-g { position:absolute; left:0; top:0; right:0; bottom:0; }',
            '.arzf-p, .arzf-track, .arzf-lbl { position:absolute; }',
            '.arzf-p { background-color:currentColor; }',
            '.arzf-e { overflow:hidden; }',
            /* tight top (radar right under the district plate): band shifted down 4px, no top ornaments */
            '.arzf.arzf-tight { top:-4px; }',
            '.arzf-tight .arzf-to, .arzf-tt { display:none; } .arzf-tight .arzf-tt { display:block; }',
            '.arzf-tight .arzf-lbl-tr { top:auto; bottom:0; right:24px; } .arzf-tight .arzf-lbl-bl { left:24px; }',
            /* compact bottom (radar): no hanging parts (icicles, long sparks), short sparks instead */
            '.arzf-tb { display:none; } .arzf-tightb .arzf-hang { display:none; } .arzf-tightb .arzf-tb { display:block; }',
            '.arzf-tightb .arzf-lbl-bl, .arzf-tightb.arzf-tight .arzf-lbl-tr { display:none; }',
            '.arzf-tbl { display:none; } .arzf-tb0 .arzf-tbl { display:block; } .arzf-tb0 .arzf-chain { display:none; }',
            /* tactical labels: mono, in the band, cut the line with the widget background; hidden on narrow widgets */
            '.arzf-lbl { font:700 7px/8px Consolas,"Courier New",monospace; letter-spacing:.5px; color:currentColor; padding:0 2px; background:var(--arzf-bg, #0b0f14); white-space:nowrap; }',
            '.arzf-lbl i { display:inline-block; width:4px; height:4px; margin:0 2px 1px 0; border-radius:50%; background:currentColor; vertical-align:middle; }',
            '.arzf-lbl-tr { right:24px; top:0; }',
            '.arzf-lbl-bl { left:24px; bottom:0; }',
            '.arzf-narrow .arzf-lbl { display:none; }',
            /* animations (transform/opacity only) */
            '.arzf-track { left:18px; right:18px; top:3.4px; height:2.4px; overflow:hidden; }',
            '.arzf-scan { position:absolute; left:0; top:0; width:100%; height:100%; opacity:0; transform:translateX(-50%);',
            '  background:linear-gradient(90deg, transparent 42%, currentColor 50%, transparent 58%); }',
            '.arzf-glint { position:absolute; left:0; top:0; width:100%; height:100%; opacity:0; transform:translateX(-60%);',
            '  background:linear-gradient(100deg, transparent 40%, rgba(255,255,255,.95) 50%, transparent 60%); }',
            '.arzf-anim .arzf-scan { animation: arzfScan 5s linear infinite; }',
            '.arzf-anim .arzf-glint { animation: arzfGlint 6s ease-in-out infinite; }',
            '.arzf-anim .arzf-s { animation: arzfSpark 7s linear infinite; }',
            '.arzf-anim .arzf-s2 { animation-delay: -2.1s; } .arzf-anim .arzf-s3 { animation-delay: -4.4s; }',
            '.arzf-anim .arzf-s4 { animation-delay: -5.6s; } .arzf-anim .arzf-s5 { animation-delay: -3.3s; animation-duration: 9s; }',
            '@keyframes arzfScan { 0% { transform:translateX(-50%); opacity:0; } 3% { opacity:1; } 24% { transform:translateX(50%); opacity:1; } 27%, 100% { transform:translateX(50%); opacity:0; } }',
            '@keyframes arzfGlint { 0%, 70% { transform:translateX(-60%); opacity:0; } 73% { opacity:.9; } 92% { transform:translateX(60%); opacity:.9; } 95%, 100% { transform:translateX(60%); opacity:0; } }',
            '@keyframes arzfSpark { 0%, 86%, 100% { opacity:1; } 88% { opacity:.2; } 90% { opacity:.9; } 92% { opacity:.35; } 95% { opacity:1; } }',
            '#arz-online-banner.arzon-framed { border-color: transparent !important; }',
            '#arz-online-banner.arzon-framed::before { display: none !important; }',
            '#arz-online-banner:not(.arzon-show) .arzf * { animation-play-state: paused !important; }',
            /* paused when the HUD is hidden */
            'body[data-arz-hud-view="hidden"] .arzf, body[data-arz-hud-view="hidden"] .arzf * { animation-play-state:paused !important; }'
        ].join('\n');
        document.head.appendChild(st);
    }

    function glowFilter(px, color) {
        return px > 0.25 ? 'drop-shadow(0 0 ' + px + 'px ' + color + ')' : 'none';
    }
    var FULL_OUT_TOP = 17;      // unscaled px the full frame needs above the host (alt sparks)
    var FULL_OUT_BOTTOM = 21;   // ... below the host (winter icicles)
    // Build / update a frame layer inside host.
    // opts: { style, color, bg, glowPx, glowColor, anim, tightTop }
    // radar extras: k (scale of the whole frame: line, band, ornaments), topRoom / bottomRoom (free screen px
    // above / below the host; null = unknown), halo (dark outline under the line for light maps).
    // In k-mode the line sits (8-4.6)*k px outside the host; if a side has too little room, that side
    // drops its outer ornaments and the line moves to the middle of the free room.
    function applyFrame(host, opts) {
        if (!host) return null;
        injectFrameCss();
        var style = normalizeFrameStyle(opts.style);
        var layer = host.__arzf;
        if (style === 'none') {
            if (layer && layer.parentNode) layer.parentNode.removeChild(layer);
            host.__arzf = null;
            return null;
        }
        if (!layer || layer.parentNode !== host) {
            layer = document.createElement('div');
            layer.className = 'arzf';
            layer.setAttribute('aria-hidden', 'true');
            host.appendChild(layer);
            host.__arzf = layer;
        }
        if (layer.__style !== style) {
            layer.innerHTML = frameHtml(style);
            layer.__style = style;
        }
        var narrow = host.getBoundingClientRect().width < FRAME_NARROW; // screen px, includes HUD scale
        var tt = !!opts.tightTop, tb = false, extra = '';
        var ls = layer.style;
        if (opts.k) {
            var k = opts.k, out = (FRAME_PAD - L) * k, half = SW * k / 2;
            var outT = out, outB = out;
            var fit = function (room) { return Math.max(half + 0.5, Math.min(out, room / 2)); };
            if (opts.topRoom != null && opts.topRoom < FULL_OUT_TOP * k) {
                tt = true; outT = fit(opts.topRoom);
                if (opts.topRoom < outT + 3.5 * k + 1) extra += ' arzf-tt0';
            }
            if (opts.bottomRoom != null && opts.bottomRoom < FULL_OUT_BOTTOM * k) {
                tb = true;
                outB = fit(opts.bottomRoom);
                if (opts.bottomRoom < outB + 3.5 * k + 1) extra += ' arzf-tb0';
            }
            var w = host.offsetWidth, h = host.offsetHeight;
            ls.left = f2(-FRAME_PAD * k) + 'px';
            ls.top = f2(-(outT + L * k)) + 'px';
            ls.right = 'auto'; ls.bottom = 'auto';
            ls.width = f2((w + 2 * FRAME_PAD * k) / k) + 'px';
            ls.height = f2((h + outT + outB + 2 * L * k) / k) + 'px';
            ls.transform = 'scale(' + k + ')';
            ls.transformOrigin = '0 0';
            // hard limit: nothing (ornaments, glow) may reach the plate above / the game text below (1px margin)
            var lh = (h + outT + outB + 2 * L * k) / k;
            var yTop = opts.topRoom != null ? f2((outT + L * k - opts.topRoom + 1) / k) : -60;
            var yBot = opts.bottomRoom != null ? f2((outT + L * k + h + opts.bottomRoom - 1) / k) : f2(lh + 60);
            ls.clipPath = 'polygon(-60px ' + yTop + 'px, calc(100% + 60px) ' + yTop + 'px, calc(100% + 60px) ' + yBot + 'px, -60px ' + yBot + 'px)';
        } else if (ls.transform) {
            ls.left = ls.top = ls.right = ls.bottom = ls.width = ls.height = ls.transform = ls.transformOrigin = ls.clipPath = '';
        }
        layer.className = 'arzf arzf-' + style + (opts.anim !== false ? ' arzf-anim' : '') +
            (tt ? ' arzf-tight' : '') + (tb ? ' arzf-tightb' : '') + extra + (narrow ? ' arzf-narrow' : '');
        layer.style.color = opts.color;
        layer.style.setProperty('--arzf-bg', opts.bg || '#0b0f14');
        var g = opts.glowPx || 0;
        var halo = opts.halo ? 'drop-shadow(0 0 0.8px rgba(0,0,0,0.85)) ' : '';
        var gl = glowFilter(g, opts.glowColor), go = glowFilter(Math.round(g * ORN_GLOW * 2) / 2, opts.glowColor);
        if (layer.firstChild) layer.firstChild.style.filter = halo ? halo + (gl === 'none' ? '' : gl) : gl;
        if (layer.lastChild) layer.lastChild.style.filter = go;
        return layer;
    }
    function removeFrame(host) {
        if (host && host.__arzf) {
            if (host.__arzf.parentNode) host.__arzf.parentNode.removeChild(host.__arzf);
            host.__arzf = null;
        }
    }

    window.__arzFrames = {
        apply: applyFrame,
        remove: removeFrame,
        normalize: normalizeFrameStyle,
        html: frameHtml,
        injectCss: injectFrameCss,
        PAD: FRAME_PAD,
        FULL_TOP: FULL_OUT_TOP,
        styles: ['alt', 'winter', 'tactical', 'none']
    };

    function generateCss(cfg) {
        if (!cfg || !cfg.enabled) return '';

        var theme = cfg.theme; // [FIX 2026-12-14] menu theme applies in winter style too (was forced to 'ice')
        var t = THEMES[theme] || THEMES.amethyst;
        var style = cfg.frameStyle || 'bracket';
        var glowStrength = typeof cfg.glow === 'number' ? Math.max(0, Math.min(100, cfg.glow)) / 100 : 0.6;
        var glowPx = Math.round(2 + glowStrength * 10);
        var glowColor = t.glow;
        var rgbMain = hexToRgb(t.main).join(',');

        var cssRules = [];

        function getFrameRules(styleType) {
            styleType = normalizeFrameStyle(styleType);
            if (styleType !== 'none') {
                return 'border: none !important;' +
                       'outline: none !important;' +
                       'border-radius: 3px !important;' +
                       'overflow: visible !important;' +
                       'box-shadow: 0 4px 14px rgba(0,0,0,0.55) !important;';
            }
            if (styleType === 'solid') {
                return 'box-shadow: 0 0 0 1.5px ' + t.main + ', 0 4px 16px rgba(0,0,0,0.65), 0 0 ' + glowPx + 'px ' + glowColor + ' !important;' +
                       'border-radius: 4px !important;';
            } else if (styleType === 'cyber') {
                return 'border-left: 3.5px solid ' + t.acc + ' !important;' +
                       'border-radius: 2px !important;' +
                       'box-shadow: 0 4px 14px rgba(0,0,0,0.65), inset 0 0 ' + Math.round(glowPx * 0.7) + 'px ' + glowColor + ', 0 0 ' + glowPx + 'px ' + glowColor + ' !important;';
            } else if (styleType === 'bracket') {
                return 'border-left: 2.5px solid ' + t.main + ' !important;' +
                       'border-right: 2.5px solid ' + t.main + ' !important;' +
                       'border-radius: 4px !important;' +
                       'box-shadow: 0 4px 14px rgba(0,0,0,0.6), 0 0 ' + glowPx + 'px ' + glowColor + ' !important;';
            } else if (styleType === 'minimal') {
                return 'border-left: 2.5px solid ' + t.acc + ' !important;' +
                       'border-radius: 3px !important;' +
                       'box-shadow: 0 3px 10px rgba(0,0,0,0.5) !important;';
            } else { // 'none'
                return 'border: none !important;' +
                       'outline: none !important;' +
                       'box-shadow: none !important;';
            }
        }

        // 1. Уведомления об уроне и лечении (Damage Informer)
        if (cfg.damage && cfg.damage.enabled) {
            cssRules.push(
                '.hud-damage-informer__info-item {',
                '    background: ' + t.bg + ' !important;',
                '    ' + getFrameRules(style),
                '}',
                '.hud-damage-informer__info-item-damage-value {',
                '    color: ' + t.acc + ' !important;',
                '    font-weight: 800 !important;',
                '    text-shadow: 0 0 ' + Math.round(glowPx * 0.8) + 'px ' + t.acc + ', -1px -1px 0 #000, 1px 1px 0 #000 !important;',
                '}',
                '.hud-damage-informer__info-item-player-id-value {',
                '    color: ' + t.text + ' !important;',
                '    font-weight: 600 !important;',
                '    text-shadow: 0 1px 2px rgba(0,0,0,0.8) !important;',
                '}',
                '.hud-damage-informer__info-item-damage-gun-icon {',
                '    filter: drop-shadow(0 0 3px ' + t.main + ') !important;',
                '}'
            );
        }

        // 2. PayDay виджет
        if (cfg.payday && cfg.payday.enabled) {
            cssRules.push(
                '.hud-payday-widget {',
                '    background: ' + t.bg + ' !important;',
                '    ' + getFrameRules(style),
                '}',
                '.hud-payday-widget__title {',
                '    color: ' + t.acc + ' !important;',
                '    font-weight: 900 !important;',
                '    letter-spacing: 0.5px !important;',
                '    text-shadow: 0 0 ' + glowPx + 'px ' + t.acc + ', -1px -1px 0 #000, 1px 1px 0 #000 !important;',
                '}',
                '.hud-payday-widget__text {',
                '    color: ' + t.text + ' !important;',
                '}'
            );
        }

        // 3. Виджет времени (/time)
        if (cfg.time && cfg.time.enabled) {
            cssRules.push(
                '.hud-time-widget {',
                '    background: ' + t.bg + ' !important;',
                '    ' + getFrameRules(style),
                '}',
                '.hud-time-widget__time {',
                '    color: ' + t.main + ' !important;',
                '    font-weight: 900 !important;',
                '    font-variant-numeric: tabular-nums !important;',
                '    text-shadow: 0 0 ' + glowPx + 'px ' + t.main + ', -1px -1px 0 #000, 1px 1px 0 #000 !important;',
                '}',
                '.hud-time-widget__caption, .hud-time-widget__date {',
                '    color: ' + t.text + ' !important;',
                '}'
            );
        }

        return cssRules.join('\n');
    }

    function applyConfig(cfg) {
        if (cfg) {
            currentConfig = Object.assign({}, currentConfig, cfg);
        }
        // [2026-12-14] radar frame 'follow' copies the window frame style: publish it and notify radar.js
        var frameNow = normalizeFrameStyle(currentConfig.frameStyle);
        if (window.__arzWidgetFrameStyle !== frameNow) {
            window.__arzWidgetFrameStyle = frameNow;
            if (typeof window.__arzRadarFrameChanged === 'function') {
                try { window.__arzRadarFrameChanged(); } catch (e) {}
            }
        }

        var styleEl = document.getElementById(STYLE_ELEMENT_ID);

        if (!currentConfig.enabled) {
            if (styleEl && styleEl.parentNode) {
                styleEl.parentNode.removeChild(styleEl);
            }
            syncFrames();
            return;
        }

        var cssContent = generateCss(currentConfig);
        if (!cssContent) {
            if (styleEl && styleEl.parentNode) {
                styleEl.parentNode.removeChild(styleEl);
            }
            return;
        }

        if (!styleEl) {
            styleEl = document.createElement('style');
            styleEl.id = STYLE_ELEMENT_ID;
            document.head.appendChild(styleEl);
        }

        styleEl.textContent = cssContent;
        syncFrames();
    }

    // ---- frame layers on the game widgets (re-attached when CEF re-creates them)
    var FRAME_HOSTS = [
        { key: 'damage', sel: '.hud-damage-informer__info-item' },
        { key: 'payday', sel: '.hud-payday-widget' },
        { key: 'time', sel: '.hud-time-widget' },
        { key: null, sel: '#arz-online-banner' } // [2026-12-14] «Онлайн сегодня» banner (online.js): always framed with the windows' style
    ];
    var frameObserver = null;
    var frameSyncQueued = false;
    function frameOptions() {
        var t = THEMES[currentConfig.theme] || THEMES.amethyst;
        var g = typeof currentConfig.glow === 'number' ? Math.max(0, Math.min(100, currentConfig.glow)) / 100 : 0.6;
        return { style: currentConfig.frameStyle, color: t.main, bg: t.bg, glowPx: Math.round(g * 6), glowColor: t.glow,
            // [PERF 2026-12-18] eco mode (/hudeco) drops the endless scan/glint/spark animation
            anim: currentConfig.frameAnim !== false && !(document.body && document.body.classList.contains('arz-eco')) };
    }
    function syncFrames() {
        frameSyncQueued = false;
        var on = !!currentConfig.enabled;
        var opts = on ? frameOptions() : null;
        for (var i = 0; i < FRAME_HOSTS.length; i++) {
            var h = FRAME_HOSTS[i];
            var nodes = document.querySelectorAll(h.sel);
            var want = on && (h.key === null || (currentConfig[h.key] && currentConfig[h.key].enabled));
            for (var j = 0; j < nodes.length; j++) {
                var host = nodes[j];
                if (h.key === null) host.classList.toggle('arzon-framed', !!(want && normalizeFrameStyle(opts && opts.style) !== 'none'));
                if (!want) { removeFrame(host); continue; }
                if (!host.__arzfPos) {
                    host.__arzfPos = true;
                    if (window.getComputedStyle(host).position === 'static') host.style.position = 'relative';
                }
                applyFrame(host, opts);
            }
        }
        if (on && !frameObserver && typeof MutationObserver === 'function') {
            frameObserver = new MutationObserver(function (list) {
                if (frameSyncQueued) return;
                for (var i = 0; i < list.length; i++) {
                    var added = list[i].addedNodes;
                    for (var j = 0; j < added.length; j++) {
                        var n = added[j];
                        if (n.nodeType === 1 && !(n.classList && n.classList.contains('arzf')) &&
                            (n.matches('.hud-damage-informer__info-item, .hud-payday-widget, .hud-time-widget, #arz-online-banner') ||
                             n.querySelector('.hud-damage-informer__info-item, .hud-payday-widget, .hud-time-widget, #arz-online-banner'))) {
                            frameSyncQueued = true;
                            window.requestAnimationFrame(syncFrames);
                            return;
                        }
                    }
                }
            });
            frameObserver.observe(document.body, { childList: true, subtree: true });
        } else if (!on && frameObserver) {
            frameObserver.disconnect();
            frameObserver = null;
        }
    }

    window.setWidgetConfig = function(cfg) {
        try {
            applyConfig(cfg);
        } catch (err) {
            console.error('[Arizona HUD] Error applying widget config:', err);
        }
    };

    window.__arizonaWidgetsDispose = function() {
        if (frameObserver) { frameObserver.disconnect(); frameObserver = null; }
        var layers = document.querySelectorAll('.arzf');
        for (var i = 0; i < layers.length; i++) {
            if (layers[i].parentNode) {
                layers[i].parentNode.__arzf = null;
                layers[i].parentNode.removeChild(layers[i]);
            }
        }
        var fcss = document.getElementById(FRAME_CSS_ID);
        if (fcss && fcss.parentNode) fcss.parentNode.removeChild(fcss);
        delete window.__arzFrames;
        var styleEl = document.getElementById(STYLE_ELEMENT_ID);
        if (styleEl && styleEl.parentNode) {
            styleEl.parentNode.removeChild(styleEl);
        }
        delete window.__pendingWidgetConfig;
        delete window.setWidgetConfig;
        delete window.__arizonaWidgetsDispose;
    };

    if (window.__pendingWidgetConfig) {
        applyConfig(window.__pendingWidgetConfig);
        delete window.__pendingWidgetConfig;
    }

    if (window.__arzBridge && typeof window.__arzBridge.notifyComponentReady === 'function') {
        window.__arzBridge.notifyComponentReady('widgets');
    }

    if (typeof window.__arzRadarFrameChanged === 'function') {
        try { window.__arzRadarFrameChanged(true); } catch (e) {}
    }

    console.log('[Arizona HUD] External Widgets Customizer Module v1.2 (SVG frames) Loaded.');
})();
