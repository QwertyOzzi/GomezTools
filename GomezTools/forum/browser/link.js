// GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
// Связь с игрой. GomezTools слушает порт этого компьютера, а расширение само подключается к нему и держит связь.
// Наружу этот порт не виден, и пускает он только это расширение.
(function (root) {
    'use strict';
    const PORTS = [47811, 47812, 47813]; // несколько на случай второго окна игры
    const PATH = '/gomeztools';
    const PING = 20000; // Chrome усыпляет фон расширения после 30 секунд тишины, поэтому отзываемся чаще

    const link = { games: new Map(), onOpen: () => {}, onMessage: () => {}, onFile: () => {}, onClose: () => {} };
    const trying = new Set();

    // Сообщения разбираем строго по порядку: скриншот приходит следом за своей жалобой.
    let line = Promise.resolve();
    const inOrder = (fn) => { line = line.then(fn).catch(() => {}); };

    function connect(port) {
        const socket = new WebSocket(`ws://127.0.0.1:${port}${PATH}`);
        socket.binaryType = 'arraybuffer';
        const game = { port, socket, send: (message) => { if (socket.readyState === 1) socket.send(JSON.stringify(message)); } };
        const beat = setInterval(() => game.send({ t: 'ping' }), PING);
        socket.onopen = () => { link.games.set(port, game); trying.delete(port); link.onOpen(game); };
        socket.onclose = () => {
            clearInterval(beat);
            trying.delete(port);
            if (link.games.delete(port)) link.onClose(game);
        };
        socket.onmessage = (event) => {
            if (typeof event.data === 'string') {
                let message = null;
                try { message = JSON.parse(event.data); } catch { return; }
                inOrder(() => link.onMessage(message, game));
            } else { // файл: сначала строка с описанием, потом сам файл
                const bytes = new Uint8Array(event.data);
                const end = bytes.indexOf(10);
                if (end > 0) inOrder(() => link.onFile(JSON.parse(new TextDecoder().decode(bytes.subarray(0, end))), bytes.slice(end + 1), game));
            }
        };
    }

    // Есть ли там игра, сначала спрашиваем обычным запросом: неудачный WebSocket Chrome пишет в ошибки расширения.
    link.look = () => Promise.all(PORTS.map(async (port) => {
        if (link.games.has(port) || trying.has(port)) return;
        trying.add(port);
        try {
            await fetch(`http://127.0.0.1:${port}${PATH}`, { mode: 'no-cors', cache: 'no-store', signal: AbortSignal.timeout(5000) });
        } catch {
            trying.delete(port);
            return;
        }
        connect(port);
    }));

    link.send = (message) => { for (const game of link.games.values()) game.send(message); };

    root.GomezLink = link;
})(globalThis);
