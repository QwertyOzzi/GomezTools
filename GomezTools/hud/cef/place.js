// GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
// ============================================================================
// GomezTools: the caption above the radar, "Los Santos, Hospital (Floor 1)".
// Lua runs this once when a proof is saved (obs\proof.lua) and gets the text back.
// Plain ASCII on purpose: the answer travels to Lua as a packet.
// ============================================================================
(function () {
    'use strict';

    var bridge = window.__arzBridge;
    if (!bridge || !bridge.currentSession || typeof bridge.sendUplink !== 'function') return;

    // Texts of one element belong together, texts of different elements go through a comma
    function read(plate) {
        var parts = [], last = null, node;
        var walker = document.createTreeWalker(plate, NodeFilter.SHOW_TEXT, null);
        while ((node = walker.nextNode())) {
            var box = node.parentElement, text = node.nodeValue.replace(/\s+/g, ' ');
            if (!box || !text.trim() || /^(style|script|title)$/i.test(box.tagName)) continue;
            if (box === last) parts[parts.length - 1] += text; else parts.push(text);
            last = box;
        }
        return parts.map(function (t) { return t.replace(/\s+/g, ' ').trim(); })
            .filter(function (t, n, all) { return t && all.indexOf(t) === n; }).join(', ').slice(0, 120);
    }

    var plates = document.querySelectorAll('.hud-geo-position, .hud__geo-position');
    for (var i = 0; i < plates.length; i++) {
        var rect = plates[i].getBoundingClientRect();
        var text = rect.width > 0 && rect.height > 0 ? read(plates[i]) : '';
        if (!text) continue;
        bridge.sendUplink({ session: bridge.currentSession, type: 'EVENT', name: 'set_cef_mode', data: {
            key: 'place',
            value: JSON.stringify([text]).replace(/[\u007f-\uffff]/g, function (c) {
                return '\\u' + ('000' + c.charCodeAt(0).toString(16)).slice(-4);
            })
        } });
        return;
    }
})();
