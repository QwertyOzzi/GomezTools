// GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
// "Space" speedometer: a 3D-rendered cluster in the corner and flight effects along the edges of the screen (WebGL 2).
// Sent by hud\cosmo.lua after its pictures (cef\cosmo.bin -> window.__gtCosmoPack). Car data comes from hud.js
// (window.__gtSpeedoState), keys from Lua (window.__gtDrive), the choice made in the menu is window.__gtCosmoLook.
// If anything goes wrong it removes itself and the usual speedometer of hud.js is back. Keep this file ASCII.
(function () {
    'use strict';
    if (window.__gtCosmoDispose) window.__gtCosmoDispose();
    const PACK = window.__gtCosmoPack;
    if (!PACK) return;

    // ------------------------------------------------------------------ helpers
    const clamp = (x, a = 0, b = 1) => (x < a ? a : x > b ? b : x);
    const smooth = (a, b, x) => {
        x = clamp((x - a) / (b - a));
        return x * x * (3 - 2 * x);
    };
    const mix = (a, b, t) => a + (b - a) * t;
    const mix3 = (a, b, t) => [mix(a[0], b[0], t), mix(a[1], b[1], t), mix(a[2], b[2], t)];
    const fract = x => x - Math.floor(x);
    const random = (a, b) => a + Math.random() * (b - a);

    // ------------------------------------------------------------------ state
    const TOP = 650; // km/h: where the light strip ends and the effects reach their peak
    // v speed, gas brk keys, turn blinkers (-1 left, 1 right), haz both; acc acceleration, dist way flown, warp 0..1 how
    // strong the effects are, hyper 0..1 the limit, flash a short burst, red brake light, bend and bank turning, thrust
    // engines, left right blinker lamps, escort seconds since the two fighters started, fx and dense from the menu
    const S = {
        t: 0, v: 0, gas: 0, brk: 0, turn: 0, haz: false, acc: 0, dist: 0, warp: 0, hyper: 0, flash: 0, red: 0, bend: 0, bank: 0,
        thrust: 0.12, left: 0, right: 0, blink: 0, zone: 0, escort: 9, fx: 1, dense: 0.35,
        hp: 0, hpMax: 1, fuel: 0, fuelMax: 1, odo: 0, door: false, lights: false, engine: false
    };

    // Palette of the whole scene: it follows the speed and slowly drifts by itself. pal() in the shaders is the same one.
    const COLORS = [[0.1, 0.22, 0.95], [0.55, 0.1, 0.95], [1, 0.13, 0.52], [1, 0.42, 0.08], [0.05, 0.85, 0.95]];
    function pal(x) {
        const q = fract((clamp(S.v / TOP) * 1.15 + (S.t % 900) * 0.012) * 0.55 + x * 0.45) * 5;
        let r = COLORS[0];
        for (let i = 0; i < 5; i++) r = mix3(r, COLORS[(i + 1) % 5], smooth(i, i + 1, q));
        return r;
    }

    // What flies out of the cluster: sparks and rocks. Each has its own curve that ends beyond the edge of the screen.
    const debris = [];
    let emit = 0;
    function launch() {
        const r = Math.random();
        let end, c1, c2;
        if (r < 0.32) {
            end = [1.22, random(0.38, 1.02)];
            c1 = [0.95, 0.8];
            c2 = [1.04, end[1]];
        } else if (r < 0.64) {
            const x = random(0.42, 1.05);
            end = [x, 1.28];
            c1 = [mix(0.86, x, 0.4), 0.92];
            c2 = [x, 1.04];
        } else if (r < 0.84) {
            const x = random(0.86, 1.1);
            end = [x, -0.28];
            c1 = [0.93, 0.66];
            c2 = [mix(0.97, x, 0.5), 0.3];
        } else {
            const y = random(0.93, 1.03);
            end = [-0.25, y];
            c1 = [0.7, 0.95];
            c2 = [0.3, y];
        }
        debris.push({
            end, c1, c2, rock: Math.random() < 0.17, from: [random(-0.07, 0.07), random(-0.035, 0.035)], u: 0, speed: random(0.75, 1.25),
            kind: Math.random() < 0.45 ? 0 : Math.random() < 0.6 ? 1 : 2, size: random(0.55, 1.25), frame: random(0, 16),
            spin: random(-1.5, 1.5), angle: random(0, 6), hue: Math.random()
        });
    }

    // One step of time. car: the object kept by hud.js, keys: { gas, brake, steer } from Lua or nothing.
    function step(dt, car, keys) {
        if (!(dt > 0)) return;
        dt = Math.min(dt, 0.05);
        const toward = speed => Math.min(1, dt * speed);
        const before = S.v, target = Math.max(0, Number(car.speed) || 0);
        S.t += dt;
        S.v += (target - S.v) * (1 - Math.exp(-dt * 14));
        if (Math.abs(target - S.v) < 0.3) S.v = target;
        S.acc += (clamp((S.v - before) / dt / 75, -2, 1) - S.acc) * toward(5);
        const known = keys && typeof keys === 'object';
        S.gas = known ? !!keys.gas : S.acc > 0.06;
        S.brk = known ? !!keys.brake && S.acc < 0.03 : S.acc < -0.75; // reversing is not braking
        const steer = known ? clamp(Number(keys.steer) || 0, -1, 1) : 0;
        S.haz = !!(car.turnLeft && car.turnRight);
        S.turn = S.haz ? 0 : car.turnRight ? 1 : car.turnLeft ? -1 : 0;
        S.hp = Number(car.hp) || 0;
        S.hpMax = Math.max(Number(car.maxHp) || 1, 1);
        S.fuel = Number(car.fuel) || 0;
        S.fuelMax = Math.max(Number(car.maxFuel) || 1, 1);
        S.odo = Number(car.mileage) || 0;
        S.door = !!car.doors;
        S.lights = !!car.lights;
        S.engine = !!car.engine;

        const k = clamp(S.v / TOP);
        S.dist += dt * (k > 0 ? (0.03 + 0.5 * Math.pow(k, 1.05)) * clamp(S.v / 18) : 0);
        S.red += ((S.brk && S.v > 2 ? 1 : 0) - S.red) * toward(7);
        S.bend += (steer * clamp(S.v / 90) - S.bend) * toward(1.4);
        S.bank += ((steer || S.turn * 0.6) * clamp(S.v / 60) * 34 - S.bank) * toward(2.2);
        S.thrust += ((S.gas ? 1 : 0.1 + 0.35 * k) - S.thrust) * toward(S.gas ? 7 : 3);
        // effects start with the first press of gas and grow evenly up to the limit
        const warp = 0.3 * smooth(2, 70, S.v) + 0.3 * smooth(60, 300, S.v) + 0.4 * smooth(280, 590, S.v);
        S.warp += (Math.max(warp, S.gas ? 0.1 : 0) - S.warp) * toward(3.5);
        S.hyper += (smooth(515, 590, S.v) - S.hyper) * toward(3);
        S.flash *= Math.exp(-dt * 2.4);
        const zone = Math.floor(S.v / 100);
        if (zone > S.zone && zone < 5) S.flash = Math.max(S.flash, 0.28);
        if (S.gas && before < 3 && S.v >= 3) S.flash = Math.max(S.flash, 0.45);
        S.escort += dt;
        if (S.v > 540 && before <= 540 && S.escort > 12) {
            S.flash = 1;
            S.escort = 0;
        }
        S.zone = zone;
        S.blink = S.turn || S.haz ? S.blink + dt * 1.35 : 0;
        const lamp = S.turn || S.haz ? 0.5 - 0.5 * Math.cos(S.blink * Math.PI * 2) : 0;
        S.left += ((S.turn < 0 || S.haz ? lamp : 0) - S.left) * toward(16);
        S.right += ((S.turn > 0 || S.haz ? lamp : 0) - S.right) * toward(16);

        if (S.v > 4) emit += dt * S.fx * (7 + 58 * k + 40 * Math.max(0, S.acc));
        for (; emit > 1; emit--) if (debris.length < 160) launch();
        for (let i = debris.length; i--;) {
            const d = debris[i];
            d.u += dt * d.speed * (0.34 + 0.85 * k);
            if (d.u >= 1) debris.splice(i, 1);
        }
    }

    // ------------------------------------------------------------------ shaders
    // R size, T time, D way, K speed 0..1, W warp, HY limit, FL flash, AC acceleration, RD brake, BN turn, TL TR blinkers, FX effects, TH thrust, DN how solid light is
    const GL_COMMON = `#version 300 es
precision highp float;
precision highp int;
uniform vec2 R;
uniform float T, D, K, W, HY, FL, AC, RD, BN, TL, TR, FX, TH, DN;
uniform sampler2D tN, tG;
out vec4 o;
float h1(float n) { return fract(sin(n * 127.1) * 43758.5453); }
float h2(vec2 p) {
    vec3 q = fract(vec3(p.xyx) * .1031);
    q += dot(q, q.yzx + 33.33);
    return fract((q.x + q.y) * q.z);
}
vec3 aces(vec3 x) { return clamp((x * (2.51 * x + .03)) / (x * (2.43 * x + .59) + .14), 0., 1.); }
vec3 lin(vec3 c) { return c * c * (.6 + .4 * c); }
// stars that fly past the camera: dots when slow, long trails at speed
vec3 stars(vec2 q, float L, float px, float dens, float base) {
    float m = length(q) + 1e-4, a = atan(q.y, q.x) / 6.2831853 + .5, lr = log(m);
    vec3 c = vec3(0.);
    for (int i = 0; i < 4; i++) {
        float fi = float(i), n = floor(base * (1. + .55 * fi)), x = a * n, id = floor(x), fa = fract(x) - .5;
        float s0 = h2(vec2(id, fi * 7. + 3.)), fq = 1.15 + .4 * fi;
        float s = (lr - D * (3.2 + 1.3 * s0)) * fq + s0 * 53.;
        float cell = floor(s), f = fract(s);
        float hh = h2(vec2(id + cell * 17.3, cell + fi * 31.));
        if (hh > dens) continue;
        float mg = pow(h2(vec2(cell * 3.1 + id, fi + 5.)), 3.);
        float off = (h2(vec2(id * 1.7, cell * 2.3 + fi)) - .5) * .7;
        float lat = abs(fa - off) * 6.2831853 / n * m;
        float dl = f - .72;
        float near = clamp(m * 1.1, .35, 2.2);
        float w = px * (.42 + .85 * mg) * mix(1., near, .45);
        float head = dl > 0. ? exp(-dl / fq * m / w * 1.6) : 1.;
        float tail = dl < 0. ? exp(dl / (L * fq + w / m * .8)) : 1.;
        float g = exp(-lat * lat / (w * w));
        vec3 tint = mix(vec3(.62, .80, 1.), vec3(1., .80, .60), smoothstep(.45, 1., h2(vec2(hh * 91., id))));
        c += tint * g * head * tail * smoothstep(0., .42, f) * smoothstep(1., .86, f) * (.22 + 2.6 * mg) * smoothstep(.0, .12, m);
    }
    return c;
}
// still stars
vec3 stat(vec2 p, float px) {
    vec3 c = vec3(0.);
    for (int i = 0; i < 3; i++) {
        float s = 7. + 13. * float(i);
        vec2 g = p * s, id = floor(g), f = fract(g) - .5;
        float h = h2(id + float(i) * 71.);
        if (h > .24) continue;
        vec2 of = (vec2(h2(id + 3.7), h2(id + 9.1)) - .5) * .8;
        vec2 d = (f - of) / s;
        float mg = pow(h2(id + 21.), 6.);
        float r = length(d) / px;
        float tw = .8 + .2 * sin(T * (1. + 3. * h) + h * 40.);
        float g1 = exp(-r * r * .9) * (.05 + .35 * mg * mg + 2.6 * mg * mg * mg + .22 * h2(id + 44.)) + mg * mg * .55 / (1. + r * r * .4);
        if (mg > .35) g1 += mg * (exp(-abs(d.x) / px * 2.2) * exp(-abs(d.y) / px * .13) + exp(-abs(d.y) / px * 2.2) * exp(-abs(d.x) / px * .13)) * .8;
        c += mix(vec3(.65, .80, 1.), vec3(1., .82, .62), h * 6.) * g1 * tw;
    }
    return c;
}
// flight through the nebula: the texture flows around the camera
vec3 tun(vec2 q, float nu, float sp, float blur, float ph) {
    float m = length(q) + 1e-3, lr = log(m), a = atan(q.y, q.x) / 6.2831853 + .5 + lr * .035 + ph;
    vec3 c = vec3(0.);
    float d = fract(52.98 * fract(dot(gl_FragCoord.xy, vec2(.0671, .00584))));
    vec2 dx = vec2(length(dFdx(q)), length(dFdy(q))) / m * nu / 6.2831853;
    float gv = max(dx.x * 2., blur / 9. / 6.2831853 * nu * 2. * 1.1);
    for (int i = 0; i < 9; i++) {
        float l = lr - blur * (float(i) + d) / 9.;
        c += lin(textureGrad(tN, vec2(a * nu, (l - D * sp) / 6.2831853 * nu * 2. + ph * 3.), vec2(dx.x, 0.), vec2(0., gv)).rgb);
    }
    return c / 9.;
}
// spiral galaxy
vec3 gala(vec2 q, vec2 c, float g, float tilt, float rot, float al) {
    vec2 p = q - c;
    float cs = cos(rot), sn = sin(rot);
    p = mat2(cs, -sn, sn, cs) * p / g;
    p /= (1. + p.y * .16);
    p.y /= tilt;
    float sp = T * .022;
    cs = cos(sp);
    sn = sin(sp);
    vec2 u = mat2(cs, -sn, sn, cs) * p;
    float r = length(p);
    if (r > 1.) return vec3(0.);
    vec3 t = lin(texture(tG, u * .5 + .5).rgb) * 1.5;
    t += vec3(1., .80, .55) * .55 * exp(-length(p * vec2(1., tilt * 1.5)) * 11.);
    return t * al * smoothstep(1., .75, r);
}

// palette of the scene, the same as pal() in the script
vec3 pal(float x) {
    float s = K * 1.15 + T * .012;
    vec3 a = vec3(.10, .22, .95), b = vec3(.55, .10, .95), c = vec3(1., .13, .52), d = vec3(1., .42, .08), e = vec3(.05, .85, .95);
    float q = fract(s * .55 + x * .45) * 5.;
    vec3 r = mix(a, b, smoothstep(0., 1., q));
    r = mix(r, c, smoothstep(1., 2., q));
    r = mix(r, d, smoothstep(2., 3., q));
    r = mix(r, e, smoothstep(3., 4., q));
    return mix(r, a, smoothstep(4., 5., q));
}`;
    // everything along the edges of the screen
    const FS_EFFECTS = GL_COMMON + `
uniform vec4 HB, MP; // boxes of the cluster and of the minimap: center and half size
float box(vec2 uv, vec4 b, float as) {
    vec2 d = abs(uv - b.xy) - b.zw;
    d.x *= as;
    return length(max(d, 0.)) + min(max(d.x, d.y), 0.);
}
void main() {
    vec2 uv = gl_FragCoord.xy / R;
    float as = R.x / R.y;
    vec2 p = (uv - .5) * vec2(as, 1.);
    p.y = -p.y;
    vec2 q = p - vec2(BN * .10, -.03);
    float px = 1.1 / R.y;
    float M = pow(pow(abs(p.x) / (as * .5), 2.6) + pow(abs(p.y) / .5, 2.6), 1. / 2.6);
    float r0 = mix(1.02, .55, W) - .05 * FL - .05 * max(AC, 0.);
    float e = smoothstep(r0, r0 + .60, M);
    float L = .03 + .34 * W + .32 * HY + .35 * FL + .10 * max(AC, 0.);
    float hm = mix(.45, 1., smoothstep(-.03, .10, box(uv, HB, as)));
    float mm = mix(.10, 1., smoothstep(-.01, .06, box(uv, MP, as)));
    vec3 s1 = stars(q, L, px * 1.0, .26, 58.), s2 = stars(q * 1.31 + .017, L * .7, px * .75, .22, 97.) * .6;
    float an = atan(q.y, q.x);
    vec3 tint = mix(vec3(.75, .88, 1.), pal(an * .16 + .5) * 1.9, .55);
    vec3 st = (s1 + s2) * tint * (.75 + .45 * HY + .7 * FL);
    float w1 = smoothstep(.02, .30, K) * .6 + W * .5;
    vec3 nb = tun(q, 2., 3.4, .06 + .12 * W, .13) * .75 + tun(q, 3., 6.2, .08 + .14 * W, .57) * .45;
    float nl = dot(nb, vec3(.33));
    nb = mix(nb, nl * pal(an * .16) * 2.6, .5);
    vec3 c = (st * e * (.35 + .65 * e) * (.25 * smoothstep(.0, .06, K) + W) + nb * pow(e, 2.4) * w1 * (.80 + .35 * HY + .5 * FL)) * hm;
    // lower third: lively colors, a monitor backlight that watches this part of the screen picks them up
    float yb = uv.y;
    vec2 fu = vec2(uv.x * 1.6 + T * .018 * (1. + 3. * K), yb * 1.5 - T * .05 - D * .6);
    float f1 = lin(texture(tN, fu * vec2(.55, .35) + .2).rgb).r + lin(texture(tN, fu * vec2(.9, .6) + vec2(.5, .1)).rgb).b;
    f1 = .35 + 1.5 * smoothstep(.0, .55, f1);
    float wave = .5 + .5 * sin(uv.x * 9. + T * .7 + D * 7.);
    float bh = .050 + .022 * wave + .022 * K + .02 * max(AC, 0.);
    float bm = (exp(-yb / bh) + .16 * smoothstep(.30, .0, yb)) * (1. - .70 * exp(-pow((uv.x - .5) / .16, 2.)) * smoothstep(.0, .06, yb));
    vec3 bc = mix(pal(uv.x * .95), pal(uv.x * .95 + .22), wave);
    bc = mix(bc, vec3(1., .42, .04), clamp(TL * smoothstep(.55, .0, uv.x) + TR * smoothstep(.45, 1., uv.x), 0., 1.) * .95);
    bc = mix(bc, vec3(1., .03, .05), RD * .92);
    float ba = bm * f1 * (.42 + .42 * K + .25 * max(AC, 0.) + .40 * max(max(TL, TR), RD));
    c += bc * ba * .80 * hm;
    float vy = smoothstep(.75, .1, uv.y);
    c += vec3(1., .44, .05) * (TL * exp(-uv.x * as / .045) + TR * exp(-(1. - uv.x) * as / .045)) * vy * .5;
    // discharges along the edge at the limit
    if (HY > .01) {
        float md = min(min(uv.x * as, (1. - uv.x) * as), min(uv.y, 1. - uv.y));
        float ar = 0.;
        for (int i = 0; i < 3; i++) {
            float fi = float(i);
            float nn = texture(tN, vec2(an * .31 + fi * .37 + floor(T * 11. + fi * 3.) * .173, .2 + fi * .21)).g * .5 +
                       texture(tN, vec2(an * 1.3 + fi * .7 + floor(T * 11.) * .31, .6)).b * .25;
            float dd = abs(md - .012 - nn * .10);
            ar += .0006 / (dd + .0012) * smoothstep(.12, .0, md) * smoothstep(.55, .95, M) * step(.62, h1(floor(T * 7. + fi * 5.) + fi));
        }
        c += mix(pal(.2), vec3(.8, .95, 1.), .6) * ar * HY * .55 * hm;
    }
    c *= mix(1., .72, smoothstep(.55, 1., uv.y));
    c = aces(c * 1.08 * FX * mm);
    float l = max(c.r, max(c.g, c.b));
    float dark = .42 * W * e * e * FX * mm;
    float a = clamp(l * DN + dark * (1. - l), 0., .92);
    vec3 g = pow(c, vec3(1. / 2.2)) * smoothstep(0., .05, l + .002);
    g += (h2(gl_FragCoord.xy + fract(T) * 37.) - .5) / 255. * step(.01, l);
    o = vec4(max(g, 0.) * .93, a);
}`;
    // space behind the glass of the cluster
    const FS_WINDOW = GL_COMMON + `
void main() {
    vec2 uv = gl_FragCoord.xy / R;
    uv.y = 1. - uv.y;
    vec2 q = (uv - vec2(.5 + BN * .045, .47)) * vec2(1800. / 780., 1.) * 2.6;
    float px = 2.6 / R.y;
    float fly = smoothstep(.02, .40, K);
    float L = .02 + .12 * fly * K + .45 * W * W;
    vec2 pl = q * vec2(.10, .20) + vec2(.36 + T * .002 + BN * .02, .30);
    vec3 n0 = lin(texture(tN, pl).rgb) * .95 + lin(texture(tN, pl * 2.1 + vec2(.3, .6)).rgb) * .18;
    vec3 n1 = tun(q, 1., 3.4, .08 + .25 * W, .13) * 1.15 + tun(q, 2., 5.6, .08 + .35 * W, .57) * .5;
    n1 *= smoothstep(.05, .8, length(q * vec2(.6, 1.)));
    vec3 c = vec3(.002, .003, .010) + mix(n0, n1, fly);
    float l = dot(c, vec3(.33));
    c = mix(c, l * pal(q.x * .12) * 2.4, .35);
    float s = fract(D * .62 + .56), g = .115 * exp(4.05 * s), ga = smoothstep(.02, .2, s) * smoothstep(1., .82, s);
    c += gala(q, vec2(.95, -.22) * g + vec2(BN * .1, 0.), g * .9, .40, .42, ga * (1. - .45 * W));
    c += stat(q + vec2(3., 2.), px) * (1. - .85 * fly) * .9;
    c += stars(q, L, px, mix(.12, .26, fly), 46.) * smoothstep(.0, .12, K) * .75 * smoothstep(.10, .75, length(q * vec2(.8, 1.1)));
    c *= 1. + FL * .6;
    float sl = smoothstep(.06, .17, uv.x) * smoothstep(.43, .33, uv.x), sr = smoothstep(.58, .68, uv.x);
    float sy = smoothstep(.22, .40, uv.y);
    c *= 1. - .86 * max(sl, sr) * sy;
    c *= 1. - .55 * exp(-dot(q * vec2(1.0, 1.5), q * vec2(1.0, 1.5)) * 2.2);
    c *= 1. - .55 * smoothstep(.68, .80, uv.y);
    o = vec4(pow(aces(c * 1.2), vec3(1. / 2.2)), 1.);
}`;
    // alpha of the glass
    const FS_CUT = GL_COMMON + `
uniform sampler2D tDM;
void main() {
    vec2 uv = gl_FragCoord.xy / R;
    uv.y = 1. - uv.y;
    vec2 u = (uv * vec2(1800., 780.) - 90.) / vec2(1620., 600.);
    float m = 0.;
    if (u.x > 0. && u.x < 1. && u.y > 0. && u.y < 1.) m = smoothstep(.3, .7, texture(tDM, u).b);
    o = vec4(0., 0., 0., m);
}`;
    // the rendered body: light passes are put together live, so the strip, blinkers and reflections change
    const FS_BODY = GL_COMMON + `
uniform sampler2D tDB, tDL, tDM;
void main() {
    vec2 uv = gl_FragCoord.xy / R;
    uv.y = 1. - uv.y;
    vec2 P = uv * vec2(1800., 780.) - 90.;
    vec2 u = P / vec2(1620., 600.);
    bool in_ = u.x > 0. && u.x < 1. && u.y > 0. && u.y < 1.;
    vec4 B = vec4(0.);
    vec3 G = vec3(0.), M = vec3(0.);
    float am2 = 0.;
    if (in_) {
        B = texture(tDB, u);
        G = texture(tDL, u).rgb;
        G *= G;
        M = texture(tDM, u).rgb;
        am2 = texture(tDL, vec2(1. - u.x, u.y)).b;
        am2 *= am2;
    }
    float t = M.r, lit = smoothstep(K + .006, K - .006, t) * step(.002, K);
    vec3 lc = mix(pal(.05), pal(.35), t) * 1.05 + vec3(.015, .03, .05);
    lc = mix(lc, vec3(1., .20, .06), smoothstep(.84, .95, t));
    lc = mix(lc, vec3(1., .04, .05), RD);
    float hd = exp(-abs(t - K) * 60.) * step(.002, K);
    float tk = .30 + .70 * smoothstep(.06, .16, abs(fract(t * 13. + .5) - .5));
    vec3 bs = lin(B.rgb);
    bs = mix(bs, vec3(dot(bs, vec3(.33))), .45) * 1.55;
    vec3 env = mix(pal(.0), pal(.4), u.x);
    bs += bs * env * (.45 + .6 * TH);
    float run = pow(max(0., cos((abs(u.x - .5) * 7. + u.y * 1.2) - D * 38.)), 24.) * smoothstep(.02, .4, K);
    bs += bs * run * vec3(2.2, 2.6, 3.4);
    vec3 c = bs + G.r * (lc * lit + vec3(.8) * hd) * .85 + G.g * (env * (.30 + .45 * TH) + vec3(.03)) * .75 +
             vec3(1., .36, .03) * (G.b * TL + am2 * TR) * 2.6;
    c += M.g * (lc * lit * tk * 1.25 + vec3(1.4) * hd + vec3(.018, .022, .032) * tk);
    vec3 co = pow(aces(c), vec3(1. / 2.2));
    float a = B.a * (1. - M.b);
    // reflection on the glass
    float gl = (smoothstep(1., 0., abs(u.x * 2.7 + u.y - 1.55) / .30) * .050 + smoothstep(1., 0., abs(u.x * 2.7 + u.y - 2.15) / .10) * .035) * M.b *
               smoothstep(.75, .2, u.y);
    vec3 oc = co * a + vec3(.75, .88, 1.) * gl;
    o = vec4(oc, max(a, 0.));
}`;
    // sprites
    const VS_SPRITE = `#version 300 es
uniform vec2 R, C, Z;
uniform float A;
out vec2 q;
void main() {
    q = vec2(gl_VertexID & 1, (gl_VertexID >> 1) & 1);
    vec2 p = (q - .5) * Z;
    float c = cos(A), s = sin(A);
    p = C + vec2(p.x * c - p.y * s, p.x * s + p.y * c);
    gl_Position = vec4(p.x / R.x * 2. - 1., 1. - p.y / R.y * 2., 0., 1.);
}`;
    const FS_SPRITE = `#version 300 es
precision highp float;
in vec2 q;
uniform sampler2D tS;
uniform vec4 U, I, HZ;
uniform vec2 MB;
uniform float MD, DN;
out vec4 o;
void main() {
    if (MD < .5) { // a picture, blurred along its way
        vec4 c = vec4(0.);
        float n = dot(abs(MB), vec2(1.)) > .0005 ? 9. : 1.;
        float j = fract(52.98 * fract(dot(gl_FragCoord.xy, vec2(.0671, .00584))));
        for (float i = 0.; i < n; i++) {
            vec2 k = q + MB * (n > 1. ? (i + j) / n - .5 : 0.);
            if (k.x < 0. || k.x > 1. || k.y < 0. || k.y > 1.) continue;
            vec4 s = texture(tS, U.xy + k * U.zw);
            s.rgb *= s.a;
            c += s;
        }
        c /= n;
        c.rgb *= I.rgb;
        c.rgb = mix(c.rgb, HZ.rgb * c.a, HZ.a);
        o = c * I.a;
    } else if (MD < 1.5) { // a picture made of light
        o = vec4(texture(tS, U.xy + q * U.zw).rgb * I.rgb * I.a, 0.);
    } else if (MD < 2.5) { // a streak
        float y = abs(q.y - .5) * 2., x = q.x;
        float hd = smoothstep(1., .965, x) * pow(x, 1.7);
        float w = mix(.10, 1., pow(x, .7));
        float b = exp(-y * y / (w * w) * 7.);
        float co = exp(-y * y / (w * w) * 60.);
        vec3 c = (I.rgb * b * .75 + vec3(1.) * co * .9) * hd * I.a;
        o = vec4(c, min(1., max(c.r, max(c.g, c.b))) * DN);
    } else { // a glow
        float r = length(q - .5) * 2.;
        float g = pow(max(0., 1. - r), 2.4);
        vec3 c = (I.rgb * g + vec3(1.) * pow(max(0., 1. - r * 1.9), 3.)) * I.a;
        o = vec4(c, min(1., max(c.r, max(c.g, c.b))) * DN);
    }
}`;
    const FULL = '#version 300 es\nvoid main(){vec2 v=vec2(gl_VertexID==1?3.:-1.,gl_VertexID==2?3.:-1.);gl_Position=vec4(v,0.,1.);}';

    // ------------------------------------------------------------------ WebGL
    // One canvas with its own context: full-screen passes and sprites from the atlases.
    function surface(canvas, images, names) {
        const g = canvas.getContext('webgl2', { alpha: true, premultipliedAlpha: true, antialias: false, powerPreference: 'high-performance' });
        if (!g) return null;
        const shader = (type, source) => {
            const s = g.createShader(type);
            g.shaderSource(s, source);
            g.compileShader(s);
            if (!g.getShaderParameter(s, g.COMPILE_STATUS)) throw Error('shader: ' + g.getShaderInfoLog(s));
            return s;
        };
        const program = (vertex, fragment) => {
            const p = g.createProgram(), places = {};
            g.attachShader(p, shader(g.VERTEX_SHADER, vertex));
            g.attachShader(p, shader(g.FRAGMENT_SHADER, fragment));
            g.linkProgram(p);
            if (!g.getProgramParameter(p, g.LINK_STATUS)) throw Error('program: ' + g.getProgramInfoLog(p));
            return { p, at: name => (name in places ? places[name] : (places[name] = g.getUniformLocation(p, name))) };
        };
        g.bindVertexArray(g.createVertexArray());
        g.enable(g.BLEND);
        const sharp = g.getExtension('EXT_texture_filter_anisotropic'), units = {};
        names.forEach((name, i) => {
            const atlas = name === 'rocks' || name === 'ship' || name === 'shipE', wrap = name === 'nebula' ? g.REPEAT : g.CLAMP_TO_EDGE;
            g.activeTexture(g.TEXTURE0 + i);
            g.bindTexture(g.TEXTURE_2D, g.createTexture());
            g.pixelStorei(g.UNPACK_COLORSPACE_CONVERSION_WEBGL, g.NONE);
            g.pixelStorei(g.UNPACK_PREMULTIPLY_ALPHA_WEBGL, false);
            g.texImage2D(g.TEXTURE_2D, 0, g.RGBA8, g.RGBA, g.UNSIGNED_BYTE, images[name]);
            g.texParameteri(g.TEXTURE_2D, g.TEXTURE_WRAP_S, wrap);
            g.texParameteri(g.TEXTURE_2D, g.TEXTURE_WRAP_T, wrap);
            g.texParameteri(g.TEXTURE_2D, g.TEXTURE_MAG_FILTER, g.LINEAR);
            g.texParameteri(g.TEXTURE_2D, g.TEXTURE_MIN_FILTER, g.LINEAR_MIPMAP_LINEAR);
            if (atlas) g.texParameteri(g.TEXTURE_2D, g.TEXTURE_MAX_LEVEL, 3); // smaller levels would mix neighbour frames
            else if (sharp) g.texParameterf(g.TEXTURE_2D, sharp.TEXTURE_MAX_ANISOTROPY_EXT, 4);
            g.generateMipmap(g.TEXTURE_2D);
            units[name] = i;
        });
        const sprite = program(VS_SPRITE, FS_SPRITE);
        return {
            g,
            canvas,
            begin(w, h) {
                if (canvas.width !== w || canvas.height !== h) {
                    canvas.width = w;
                    canvas.height = h;
                }
                g.viewport(0, 0, w, h);
                g.clearColor(0, 0, 0, 0);
                g.clear(g.COLOR_BUFFER_BIT);
                g.blendFunc(g.ONE, g.ONE_MINUS_SRC_ALPHA);
            },
            pass(fragment) {
                const { p, at } = program(FULL, fragment);
                return more => {
                    g.useProgram(p);
                    g.uniform2f(at('R'), canvas.width, canvas.height);
                    const values = {
                        T: S.t % 900, D: S.dist, K: clamp(S.v / TOP), W: S.warp, HY: S.hyper, FL: S.flash, AC: S.acc, RD: S.red, BN: S.bend,
                        TL: S.left, TR: S.right, FX: S.fx, TH: S.thrust, DN: S.dense
                    };
                    for (const name in values) if (at(name)) g.uniform1f(at(name), values[name]);
                    const pictures = { tN: 'nebula', tG: 'galaxy', tDB: 'dash', tDL: 'dashL', tDM: 'dashM' };
                    for (const name in pictures) if (pictures[name] in units && at(name)) g.uniform1i(at(name), units[pictures[name]]);
                    if (more) more(at);
                    g.drawArrays(g.TRIANGLES, 0, 3);
                };
            },
            // o: uv cell of the atlas, r angle, a alpha, c color, mode 0 picture, 1 picture as light, 2 streak, 3 glow, blur, haze
            sprite(name, x, y, w, h, o) {
                if (!(o.a > 0.004)) return;
                const at = sprite.at, c = o.c || [1, 1, 1];
                g.useProgram(sprite.p);
                g.uniform2f(at('R'), canvas.width, canvas.height);
                g.uniform2f(at('C'), x, y);
                g.uniform2f(at('Z'), w, h);
                g.uniform1f(at('A'), o.r || 0);
                g.uniform4fv(at('U'), o.uv || [0, 0, 1, 1]);
                g.uniform4f(at('I'), c[0], c[1], c[2], o.a);
                g.uniform4fv(at('HZ'), o.haze || [0, 0, 0, 0]);
                g.uniform2fv(at('MB'), o.blur || [0, 0]);
                g.uniform1f(at('MD'), o.mode || 0);
                g.uniform1f(at('DN'), o.dense || 0);
                if (name) g.uniform1i(at('tS'), units[name]);
                g.drawArrays(g.TRIANGLE_STRIP, 0, 4);
            }
        };
    }

    // ------------------------------------------------------------------ flying things
    const NOTHING = [0, 0, 0, 0];
    const cell = (i, columns, rows) => {
        const e = 0.004;
        return [((i % columns) + e) / columns, (Math.floor(i / columns) + e) / rows, (1 - 2 * e) / columns, (1 - 2 * e) / rows];
    };
    // rocks: three kinds (stone, lava, ice), 16 frames of rotation each
    const rockCell = (kind, frame) => cell(kind * 16 + (((Math.floor(frame) % 16) + 16) % 16), 8, 6);
    const seeded = n => {
        let s = n * 7919 + 13;
        return () => (s = (s * 16807) % 2147483647) / 2147483647;
    };
    const field = (count, seed, place) =>
        Array.from({ length: count }, (_, i) => {
            const r = seeded(i + seed), [x, y] = place(r, i);
            return { x, y, z: r(), size: r() * r(), kind: r() < 0.55 ? 0 : r() < 0.55 ? 1 : 2, frame: r() * 16, spin: r() * 2 - 1, angle: r() * 6.28 };
        });
    const near = field(20, 301, (r, i) => [(i % 2 ? 1 : -1) * (0.62 + r() * 0.75), -0.62 + r() * 1.25]); // by the edges of the screen
    const inside = field(22, 701, r => {
        const a = r() * 6.28;
        return [Math.cos(a) * (0.5 + r() * 1.2), Math.sin(a) * (0.3 + r() * 0.5)];
    }); // in the window of the cluster

    function drawShip(on, x, y, w, bank, thrust, alpha, dense) {
        const i = clamp(Math.round((bank + 40) / 8), 0, 10), uv = cell(i, 4, 3), h = w * 0.625;
        const r = ((bank - (i * 8 - 40)) * Math.PI) / 180, flicker = 1 + 0.1 * Math.sin(S.t * 61) + 0.07 * Math.sin(S.t * 97);
        const c = S.red > 0.5 ? [1, 0.25, 0.12] : [0.25, 0.55, 1];
        on.sprite('ship', x, y, w, h, { uv, r, a: alpha, c: [1.12, 1.12, 1.16] });
        on.sprite('shipE', x, y, w, h, { uv, r, mode: 1, a: alpha * (0.35 + 1.2 * thrust) });
        for (const [nx, ny] of PACK.nozzles[i]) {
            const px = x + (nx - 0.5) * w, py = y + (ny - 0.5) * h, glow = w * (0.15 + 0.17 * thrust) * flicker;
            on.sprite(0, px, py, glow, glow, { mode: 3, c, a: alpha * (0.3 + 0.45 * thrust), dense });
            on.sprite(0, px, py + w * 0.02, w * (0.3 + 0.42 * thrust) * flicker, w * 0.022, { mode: 3, c, a: alpha * 0.55 * thrust, dense });
            on.sprite(0, px + (nx - 0.5) * w * 0.1, py + w * (0.05 + 0.13 * thrust) * flicker, w * (0.1 + 0.22 * thrust) * flicker, w * 0.06,
                { mode: 2, r: -Math.PI / 2 - (nx - 0.5) * 0.35, c, a: alpha * 0.6 * thrust, dense });
        }
    }

    // ------------------------------------------------------------------ numbers and signs of the cluster (1800 x 780 units)
    const ICON = {
        door: 'M-3.6,-5h7.2v8.6h1.2v1.4h-9.6v-1.4h1.2ZM1.2,-1v1.8h1.2v-1.8Z',
        lamp: 'M.6,-4H1.4C4,-4 5.4,-2 5.4,0S4,4 1.4,4H.6Q-.4,0 .6,-4Z',
        rays: 'M-1,-3L-5.2,-2.2M-1.3,-1L-5.4,-.4M-1.3,1L-5.4,1.6M-1,3L-5.2,3.6',
        engine: 'M-2.2,-4.6h4.2v1.2h-1.4v1h2l1.4,1.5v.9h1v-1.2h1.2v4.7h-1.2v-1.2h-1v1.7h-4.7l-1.5,-1.5h-1.3v1.3h-1.2v-4.7h1.2v1.3h1v-1.5q0,-1.3 1.3,-1.3h1.3v-1h-1.3Z',
        car: 'M-3,-3.4h6l1.4,3q.9,.3 .9,1.3v2.5h-1.7v-1.2h-7.2v1.2h-1.7v-2.5q0,-1 .9,-1.3ZM-2.2,-2.3l-.9,2h6.2l-.9,-2Z',
        pump: 'M-4,-4h5.4v7.8h-5.4ZM-2.9,-2.9v2.3h3.2v-2.3Z',
        hose: 'M1.4,0h1.1v2.3q.9,1.2 1.7,0v-4l-1.5,-1.5'
    };
    for (const name in ICON) ICON[name] = new Path2D(ICON[name]);
    const rgba = (c, a) => `rgba(${(c[0] * 255) | 0},${(c[1] * 255) | 0},${(c[2] * 255) | 0},${a})`;

    function gauges(c, w, h) {
        const s = w / 1800, shake = S.warp * S.warp * 2.2;
        c.setTransform(1, 0, 0, 1, 0, 0);
        c.clearRect(0, 0, w, h);
        c.setTransform(s, 0, 0, s, Math.sin(S.t * 47) * shake * s, (Math.cos(S.t * 39) * shake + S.acc * 5) * s);
        c.lineJoin = 'round';
        const glow = (color, size) => {
            c.shadowColor = color;
            c.shadowBlur = size * s;
        };
        const text = (value, x, y, size, color, align = 'left', font = '600') => {
            c.font = `${font} ${size}px GomezSaira, sans-serif`;
            c.textAlign = align;
            c.fillStyle = color;
            c.fillText(value, x, y);
            return c.measureText(value).width;
        };
        const round = (x, y, width, height, r) => {
            c.beginPath();
            c.moveTo(x + r, y);
            c.arcTo(x + width, y, x + width, y + height, r);
            c.arcTo(x + width, y + height, x, y + height, r);
            c.arcTo(x, y + height, x, y, r);
            c.arcTo(x, y, x + width, y, r);
            c.closePath();
        };
        const sign = (name, x, y, size, color, line) => {
            c.save();
            c.translate(x, y);
            c.scale(size, size);
            c.lineWidth = 1.15;
            c.strokeStyle = c.fillStyle = color;
            if (line) c.stroke(ICON[name]);
            else c.fill(ICON[name], 'evenodd');
            c.restore();
        };
        const bar = (x, y, width, part, from, to) => {
            glow('transparent', 0);
            round(x, y, width, 11, 5);
            c.fillStyle = 'rgba(6,10,22,.78)';
            c.fill();
            c.strokeStyle = 'rgba(200,215,255,.30)';
            c.lineWidth = 1.6;
            c.stroke();
            const fill = c.createLinearGradient(x, 0, x + width, 0);
            fill.addColorStop(0, from);
            fill.addColorStop(1, to);
            c.fillStyle = fill;
            glow(to, 16);
            round(x + 1.5, y + 1.5, Math.max(8, (width - 3) * part), 8, 4);
            c.fill();
            glow('transparent', 0);
            c.fillStyle = 'rgba(255,255,255,.8)';
            c.fillRect(x + 4, y + 3, Math.max(0, (width - 8) * part), 1.6);
        };

        const speed = String(Math.round(S.v)), X = 505, Y = 486, BIG = 'italic 800', main = pal(0.05), other = pal(0.35), braking = S.red > 0.5;
        const paint = c.createLinearGradient(0, 350, 0, Y);
        paint.addColorStop(0, '#fff');
        paint.addColorStop(0.5, '#f3f6ff');
        paint.addColorStop(1, braking ? '#ff9d94' : rgba(mix3(main, [0.8, 0.9, 1], 0.55), 1));
        const kick = clamp(clamp(S.v / TOP) * 0.5 + Math.max(0, S.acc) * 0.7 + S.flash * 0.6);
        if (kick > 0.05) { // colored trail behind the digits
            c.save();
            c.globalCompositeOperation = 'lighter';
            for (let i = 5; i; i--) {
                const z = 1 + i * 0.03 * kick;
                c.save();
                c.translate(X, 430);
                c.scale(z, z);
                c.translate(-X, -430);
                c.globalAlpha = 0.11 * kick * (1 - i / 6.5);
                text(speed, X - i * 2.2 * kick, Y, 186, rgba(main, 1), 'center', BIG);
                text(speed, X + i * 2.2 * kick, Y, 186, rgba(other, 1), 'center', BIG);
                c.restore();
            }
            c.restore();
        }
        glow('rgba(1,3,10,.95)', 16);
        text(speed, X, Y, 186, '#060a18', 'center', BIG);
        glow(braking ? 'rgba(255,60,50,.8)' : rgba(main, 0.55 + 0.4 * S.warp), 34 + 22 * S.warp);
        text(speed, X, Y, 186, paint, 'center', BIG);
        glow('rgba(0,0,0,.95)', 9);
        text('KM/H', X, 538, 38, '#dfe9ff', 'center');
        text(Math.round(S.odo) + ' KM', 900, 551, 34, '#fff', 'center');

        // the same limits as in hud.js
        const pulse = `rgba(255,120,115,${0.55 + 0.45 * Math.sin(S.t * 6)})`, badHp = S.hp <= (S.hpMax >= 4000 ? 3000 : 500), badFuel = S.fuel <= 15;
        let width = text(String(Math.round(S.hp)), 1192, 404, 78, '#fff', 'left', '700');
        text('HP', 1204 + width, 404, 40, '#c4d2f0');
        sign('car', 1156, 377, 5.4, badHp ? pulse : '#9dffd6');
        bar(1130, 422, 316, clamp(S.hp / S.hpMax), badHp ? '#8f1d22' : '#12805a', badHp ? '#ff7b78' : '#7dffcb');
        glow('rgba(0,0,0,.95)', 9);
        width = text(String(Math.round(S.fuel)), 1192, 512, 78, '#fff', 'left', '700');
        text('L', 1204 + width, 512, 40, '#c4d2f0');
        sign('pump', 1152, 485, 5.4, badFuel ? pulse : '#cfe2ff');
        sign('hose', 1152, 485, 5.4, badFuel ? pulse : '#cfe2ff', true);
        bar(1130, 530, 352, clamp(S.fuel / S.fuelMax), badFuel ? '#8f1d22' : '#2456c9', badFuel ? '#ff7b78' : '#8fdcff');
        glow('rgba(0,0,0,.9)', 6);
        const dim = 'rgba(190,205,235,.34)';
        sign('door', 820, 272, 4, S.door ? '#58e8ab' : dim);
        sign('lamp', 900, 272, 4, S.lights ? '#8fdcff' : dim);
        sign('rays', 900, 272, 4, S.lights ? '#8fdcff' : dim, true);
        sign('engine', 980, 272, 4, S.engine ? '#ffb35c' : dim);
        glow('transparent', 0);
    }

    // ------------------------------------------------------------------ the picture
    const picture = url =>
        new Promise((done, fail) => {
            const image = new Image();
            image.onload = () => (image.decode ? image.decode().then(() => done(image), () => done(image)) : done(image));
            image.onerror = () => fail(Error('picture'));
            image.src = url;
        });
    let images; // pictures from the pack, decoded once
    async function prepare() {
        if (images) return;
        const list = {};
        await Promise.all(Object.keys(PACK.tex).map(async name => (list[name] = await picture(PACK.tex[name]))));
        for (const [name, url] of Object.entries(PACK.font)) {
            const face = new FontFace('GomezSaira', 'url(' + url + ')', { weight: name.slice(0, 3), style: name.length > 3 ? 'italic' : 'normal' });
            document.fonts.add(await face.load());
        }
        images = list;
    }

    // Where the cluster stands, in parts of the screen: the lower right corner, like the usual speedometer.
    function place(w, h) {
        const look = window.__gtLook || {}, small = document.body.classList.contains('speedo-compact') ? 0.72 : 1;
        const size = look.on === false ? 1 : clamp((Number(look.speedo) || 100) / 100, 0.5, 2);
        const width = Math.min(h * 0.6 * size * small, w * 0.6);
        return { x: 1 - (width * 0.47 + h * 0.01) / w, y: 1 - ((width * 0.2) / h + 0.012), w: width / w };
    }

    // The minimap has to stay readable: effects step aside there. The box comes from our radar frame or is the usual place.
    let map = [0.02, 0.74, 0.21, 0.96], mapAt = -10;
    function findMap(w, h) {
        if (S.t - mapAt < 1) return;
        mapAt = S.t;
        const frame = document.getElementById('arizona-radar-frame'), box = frame && frame.getBoundingClientRect();
        map = box && box.width > 40 && box.width < w * 0.5 ? [box.left / w, box.top / h, box.right / w, box.bottom / h] : [0.02, 0.74, 0.21, 0.96];
    }
    const overMap = (x, y, r) => x + r > map[0] && x - r < map[2] && y + r > map[1] && y - r < map[3];

    function scene(stage, back, front) {
        const cluster = document.createElement('canvas'), digits = document.createElement('canvas');
        const A = surface(back, images, ['nebula', 'rocks', 'ship', 'shipE']);
        const B = surface(cluster, images, ['nebula', 'galaxy', 'dash', 'dashL', 'dashM', 'rocks', 'ship', 'shipE']);
        if (!A || !B) throw Error('webgl');
        const effects = A.pass(FS_EFFECTS), space = B.pass(FS_WINDOW), cut = B.pass(FS_CUT), body = B.pass(FS_BODY);
        const pen = digits.getContext('2d'), top = front.getContext('2d'), info = A.g.getExtension('WEBGL_debug_renderer_info');
        let box = '';

        function drawEffects(w, h, at) {
            const k = clamp(S.v / TOP), seen = smooth(3, 60, S.v) * S.fx, dense = S.dense;
            A.begin(w, h);
            effects(u => {
                A.g.uniform4f(u('HB'), at.x, 1 - at.y, at.w * 0.418, ((at.w * w) / h) * 0.1495);
                A.g.uniform4f(u('MP'), (map[0] + map[2]) / 2, 1 - (map[1] + map[3]) / 2, (map[2] - map[0]) / 2, (map[3] - map[1]) / 2);
            });
            for (const o of near) {
                const z = 1 - fract(o.z + S.dist * 0.95), d = 0.2 + z * 2.4, dx = o.x / d, dy = o.y / d;
                const x = w * 0.5 + dx * h * 0.5, y = h * 0.47 + dy * h * 0.5, r = Math.min(0.4, ((0.07 + 0.13 * o.size) / d) * (0.8 + 0.5 * k)) * h;
                const edge = Math.max(Math.abs(x / w - 0.5), Math.abs(y / h - 0.5)) * 2;
                const apart = smooth(0.16, 0.3, Math.hypot((x / w - at.x) * 1.1, y / h - at.y));
                const a = smooth(0.66, 0.92, edge) * seen * (0.15 + 0.85 * apart) * (overMap(x / w, y / h, r / h / 2) ? 0.15 : 1);
                if (a < 0.02 || x < -r || x > w + r || y < -r || y > h + r) continue;
                const angle = o.angle + S.t * 0.3 * o.spin, way = Math.atan2(dy, dx) - angle;
                const L = Math.min(0.45, ((0.04 + 0.42 * k) * Math.hypot(dx, dy) * h * 0.03) / r);
                A.sprite('rocks', x, y, r * 2, r * 2, {
                    uv: rockCell(o.kind, o.frame + S.t * (3 + 5 * k) * o.spin), r: angle, a, c: [1.2, 1.2, 1.25], blur: [Math.cos(way) * L, Math.sin(way) * L]
                });
                if (o.kind) A.sprite(0, x, y, r * 3.2, r * 3.2, { mode: 3, c: o.kind === 1 ? [1, 0.3, 0.05] : [0.1, 0.55, 1], a: a * 0.28, dense });
            }
            // two fighters overtake when you break 540 km/h
            if (S.escort < 3.2)
                for (const side of [-1, 1]) {
                    const u = S.escort / 3 - (side > 0 ? 0.07 : 0);
                    if (u <= 0 || u >= 1) continue;
                    const e = 1 - Math.pow(1 - u, 2.6), x = w * (0.5 + side * (mix(0.74, 0.215, e) + 0.05 * Math.sin(u * 5)));
                    drawShip(A, x, h * mix(1.02, 0.235, Math.pow(e, 0.85)), w * mix(0.62, 0.01, e), side * mix(-34, 8, smooth(0.1, 0.7, u)), 1,
                        smooth(1, 0.86, u) * S.fx, dense);
                }
            for (const d of debris) {
                const e = Math.pow(d.u, 1.75), i = 1 - e, x0 = at.x + d.from[0], y0 = at.y + d.from[1];
                const point = (p, j) => i * i * i * p + 3 * i * i * e * d.c1[j] + 3 * i * e * e * d.c2[j] + e * e * e * d.end[j];
                const slope = (p, j) => 3 * i * i * (d.c1[j] - p) + 6 * i * e * (d.c2[j] - d.c1[j]) + 3 * e * e * (d.end[j] - d.c2[j]);
                const x = point(x0, 0) * w, y = point(y0, 1) * h, vx = slope(x0, 0) * w, vy = slope(y0, 1) * h, way = Math.atan2(vy, vx);
                const fast = Math.hypot(vx, vy) * 1.75 * Math.pow(d.u, 0.75) * d.speed * (0.34 + 0.85 * k);
                const a = smooth(0, 0.12, d.u) * S.fx * (overMap(x / w, y / h, 0) ? 0.3 : 1);
                if (d.rock) {
                    const r = h * (0.008 + 0.072 * Math.pow(e, 1.15)) * d.size, angle = d.angle + S.t * d.spin, L = Math.min(0.4, (fast * 0.016) / r);
                    A.sprite('rocks', x, y, r * 2, r * 2, {
                        uv: rockCell(d.kind, d.frame + S.t * 9 * d.spin), r: angle, a, c: [1.25, 1.25, 1.3], blur: [Math.cos(way - angle) * L, Math.sin(way - angle) * L]
                    });
                } else {
                    const L = Math.max(h * 0.012, fast * (0.055 + 0.075 * k));
                    A.sprite(0, x - Math.cos(way) * L * 0.5, y - Math.sin(way) * L * 0.5, L, h * (0.007 + 0.028 * e) * d.size,
                        { mode: 2, r: way, c: mix3(pal(d.hue * 0.7), [0.7, 0.85, 1], 0.25), a: a * 0.95, dense });
                }
            }
        }

        function drawCluster(w) {
            const h = Math.round((w * 780) / 1800), s = w / 1800, k = clamp(S.v / TOP), g = B.g, haze = mix3(pal(0.2), [0, 0, 0], 0.75);
            B.begin(w, h);
            space();
            for (const o of inside) {
                const z = 1 - fract(o.z + S.dist * 0.8 + S.t * 0.006), d = 0.16 + z * 2.6, r = ((0.05 + 0.11 * o.size) / d) * h * 0.5;
                const x = w * (0.5 - S.bend * 0.04) + (o.x / d) * h * 0.42, y = h * 0.47 + (o.y / d) * h * 0.42;
                if (r < 1 || x < -r || x > w + r) continue;
                B.sprite('rocks', x, y, r * 2, r * 2, {
                    uv: rockCell(o.kind, o.frame + S.t * (1.5 + 4 * k) * o.spin), r: o.angle, a: smooth(1, 0.88, z), c: [1.2, 1.2, 1.25],
                    haze: [haze[0], haze[1], haze[2], clamp(d * 0.22 - 0.05)]
                });
            }
            g.blendFunc(g.ZERO, g.SRC_ALPHA); // keep only what is behind the glass
            cut();
            g.blendFunc(g.ONE, g.ONE_MINUS_SRC_ALPHA);
            body();
            drawShip(B, (900 + S.bank * 1.5 + Math.sin(S.t * 0.7) * 6) * s,
                (404 - S.acc * 10 + Math.sin(S.t * 1.3) * 5 + Math.sin(S.t * 43) * S.warp * 1.5) * s, (610 - 40 * S.acc - 30 * k) * s,
                S.bank + Math.sin(S.t * 0.9) * 2.4, S.thrust, 1, 0);
        }

        return {
            quality: 1,
            gpu: info ? String(A.g.getParameter(info.UNMASKED_RENDERER_WEBGL)) : '',
            contexts: [back, cluster],
            free() {
                for (const on of [A, B]) {
                    const lose = on.g.getExtension('WEBGL_lose_context');
                    if (lose) lose.loseContext();
                }
            },
            paint() {
                const ratio = Math.min(2, window.devicePixelRatio || 1), w = stage.clientWidth * ratio, h = stage.clientHeight * ratio;
                if (!(w > 100 && h > 100)) return;
                const at = place(w, h), cw = at.w * w, ch = (cw * 780) / 1800, cx = at.x * w, cy = at.y * h, R = Math.round, q = this.quality;
                findMap(w, h);
                if (S.fx > 0.01) drawEffects(R(w * q * 0.85), R(h * q * 0.85), at);
                else if (back.width > 1) back.width = back.height = 1;
                drawCluster(R(Math.min(1800, cw * Math.max(0.6, q))));
                if (digits.width !== R(cw)) {
                    digits.width = R(cw);
                    digits.height = R(ch);
                }
                gauges(pen, digits.width, digits.height);

                // the front canvas covers only the cluster: the browser copies less
                const x = Math.floor(cx - cw * 0.54), y = Math.floor(cy - ch * 0.6), fw = Math.ceil(cw * 1.08), fh = Math.ceil(ch * 1.2);
                const now = [x, y, fw, fh].join();
                if (box !== now) {
                    box = now;
                    front.width = fw;
                    front.height = fh;
                    front.style.cssText = `left:${x / ratio}px;top:${y / ratio}px;width:${fw / ratio}px;height:${fh / ratio}px`;
                }
                top.setTransform(1, 0, 0, 1, 0, 0);
                top.clearRect(0, 0, fw, fh);
                top.imageSmoothingQuality = 'high';
                top.translate(cx - x, cy - y);
                top.rotate(S.bend * 0.012 + Math.sin(S.t * 31) * S.warp * S.warp * 0.0012);
                top.scale(1 + S.acc * 0.012, 1 + S.acc * 0.012);
                top.drawImage(cluster, -cw / 2, -ch / 2, cw, ch);
                top.drawImage(digits, -cw / 2, -ch / 2, cw, ch);
            }
        };
    }

    // ------------------------------------------------------------------ life on the page
    const root = document.createElement('div');
    root.id = 'gt-cosmo';
    let dead = false, view = null, raf = 0, poll = 0, last = 0, painted = 0, drawn = 0, tries = 0, watch = 0;
    let sum = 0, count = 0, heavy = 0, light = 0, raises = 0;
    const info = { state: 'loading', why: '', gpu: '', fps: 0, limit: 0, quality: 1, fx: 1 };

    // Lua hears about every change of state. Later than now: this code may run inside a packet from Lua.
    const report = () =>
        setTimeout(() => {
            const bridge = window.__arzBridge;
            if (dead || !bridge || !bridge.currentSession || typeof bridge.sendUplink !== 'function') return;
            if (view) info.quality = view.quality;
            info.fx = S.fx;
            bridge.sendUplink({ session: bridge.currentSession, type: 'EVENT', name: 'set_cef_mode', data: { key: 'cosmo', value: info } });
        }, 0);
    const enter = state => {
        if (info.state === state) return;
        info.state = state;
        report();
    };

    // The first child of the page: windows of Arizona and our own HUD stay above.
    const under = () => {
        if (document.body.firstElementChild !== root) document.body.insertBefore(root, document.body.firstElementChild);
    };
    const show = on => {
        root.classList.toggle('on', on);
        document.body.classList.toggle('gt-cosmo', on); // hides the usual speedometer, see CSS below
    };
    const rest = () => {
        cancelAnimationFrame(raf);
        raf = last = 0;
        show(false);
    };
    // Something went wrong: the usual speedometer is back, nothing of ours is drawn any more.
    function off(why, detail) {
        rest();
        clearInterval(poll);
        poll = 0;
        if (view) view.free();
        view = null;
        root.textContent = '';
        info.why = why;
        if (detail) console.error('[GomezTools] cosmo: ' + detail);
        enter('off');
    }

    const wanted = () => {
        const car = window.__gtSpeedoState;
        return car && car.visible && car.isDriver && document.body.getAttribute('data-arz-hud-view') !== 'hidden' ? car : null;
    };
    const look = () => window.__gtCosmoLook || {};
    function applyLook() {
        S.fx = clamp((look().fx === undefined ? 100 : Number(look().fx) || 0) / 100);
        S.dense = clamp((look().dense === undefined ? 35 : Number(look().dense) || 0) / 100);
        heavy = light = raises = 0;
        if (view) view.quality = 1;
    }

    // Too heavy: first a coarser picture, then weaker effects. Easy again for long enough: one step back.
    function balance(dt) {
        sum += dt;
        if (++count < 45) return;
        const ms = (sum / count) * 1000, limit = Math.max(24, (1000 / (info.limit || 60)) * 1.4);
        sum = count = 0;
        info.fps = Math.round(1000 / ms);
        if (ms > limit) {
            light = 0;
            if (view.quality > 0.45) view.quality *= 0.82;
            else if (++heavy > 2) S.fx = Math.max(0, S.fx - 0.25);
        } else if (view.quality < 1 && raises < 3 && ++light > 12) {
            light = 0;
            raises++;
            view.quality = Math.min(1, view.quality / 0.82);
        }
    }

    function frame(now) {
        raf = 0;
        if (dead || !view) return;
        const car = wanted();
        if (!car) { // out of the car: fade away and sleep, not a single frame is drawn on foot
            rest();
            debris.length = 0;
            S.v = S.warp = S.hyper = S.flash = S.zone = S.acc = 0;
            enter(drawn > 20 ? 'steady' : 'ready');
            return;
        }
        const dt = last ? Math.min((now - last) / 1000, 1) : 0;
        last = now;
        step(dt, car, window.__gtDrive);
        if (Number(look().fps) !== 30 || now - painted > 28) {
            painted = now;
            try {
                view.paint();
            } catch (e) {
                off('paint', e && e.message);
                return;
            }
        }
        show(true);
        if (dt && dt < 0.5) {
            drawn += dt;
            balance(dt);
        }
        enter(drawn > 20 ? 'steady' : 'draw');
        if (watch > now && now - (info.at || 0) > 1000) {
            info.at = Math.round(now);
            report();
        }
        raf = requestAnimationFrame(frame);
    }

    // How often this browser draws at all: 30 is as normal for a game overlay as 60.
    const measure = () =>
        new Promise(done => {
            const gaps = [];
            let from = 0;
            const next = now => {
                if (from) gaps.push(now - from);
                from = now;
                if (gaps.length < 30) return requestAnimationFrame(next);
                gaps.sort((a, b) => a - b);
                done(Math.round(1000 / Math.max(1, gaps[15])));
            };
            requestAnimationFrame(next);
        });

    async function start() {
        try {
            await prepare();
            if (dead) return;
            root.innerHTML = `<style>
                #gt-cosmo { position: fixed; inset: 0; z-index: 0; pointer-events: none; opacity: 0; transition: opacity .35s ease; overflow: hidden; }
                #gt-cosmo.on { opacity: 1; }
                body[data-arz-hud-view="dim"] #gt-cosmo.on { opacity: .4; }
                #gt-cosmo canvas { position: absolute; display: block; }
                #gt-cosmo canvas:first-of-type { left: 0; top: 0; width: 100%; height: 100%; }
                body.gt-cosmo #my-custom-speedo#my-custom-speedo { visibility: hidden !important; }
            </style><canvas></canvas><canvas></canvas>`;
            under();
            const [back, front] = root.querySelectorAll('canvas');
            view = scene(root, back, front);
        } catch (e) {
            const why = e && e.message === 'webgl' ? 'webgl' : 'start';
            return off(why, e && e.message);
        }
        info.gpu = view.gpu.slice(0, 90);
        if (/swiftshader|basic render|llvmpipe|software/i.test(view.gpu) && !window.__gtCosmoForce) return off('soft');
        for (const canvas of view.contexts)
            canvas.addEventListener('webglcontextlost', () => {
                if (dead || !view || !view.contexts.includes(canvas)) return;
                off('lost');
                if (++tries <= 2) setTimeout(() => dead || start(), 3000); // the video driver was reset: try again
            });
        applyLook();
        info.limit = await measure();
        if (dead || !view) return;
        info.why = '';
        enter(drawn > 20 ? 'steady' : 'ready');
        poll = setInterval(() => {
            if (raf || !wanted()) return;
            under();
            raf = requestAnimationFrame(frame);
        }, 120);
    }

    window.__gtCosmo = {
        build: window.__gtCosmoBuild,
        look: applyLook,
        report,
        // the menu is open on our page: numbers once a second
        watch: () => {
            watch = performance.now() + 3000;
            if (!raf) report();
        }
    };
    window.__gtCosmoDispose = () => {
        dead = true;
        rest();
        clearInterval(poll);
        if (view) view.free();
        view = null;
        root.remove();
        delete window.__gtCosmo;
        delete window.__gtCosmoDispose;
    };
    if (window.__gtCosmoForce) window.__gtCosmoTest = { S, step, get view() { return view; }, info, debris };
    start();
})();
