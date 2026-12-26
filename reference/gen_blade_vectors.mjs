// Writes Tests/Core/vectors from the approved mockup's own code, copied into reference/blade,
// so the Swift in Sources/Core is checked against what was approved and not against itself.
// Usage: node reference/gen_blade_vectors.mjs
import { readFileSync, writeFileSync } from 'node:fs';

const load = (file, name) =>
  new Function(readFileSync(new URL(`blade/${file}`, import.meta.url), 'utf8') + `\nreturn ${name};`)();
const save = (name, data) =>
  writeFileSync(new URL(`../Tests/Core/vectors/${name}`, import.meta.url), JSON.stringify(data) + '\n');

const Spring = load('engine.js', 'Spring');
save('springs.json', [[0, 1, 120, 20], [0, 1, 26, 2.2], [4, 2, 210, 20]].map(([v0, target, k, d]) => {
  const spring = new Spring(v0, k, d);
  spring.t = target;
  return { v0, target, k, d, values: Array.from({ length: 120 }, () => spring.step(1 / 60)) };
}));

// Rows of [seconds, mph, volts, amps]. No date and no place.
save('recording.json', load('data.js', 'REC'));

const { B, WIRE, mmul, xf } = load('engine.js', '{ B, WIRE, mmul, xf }');
const base64 = floats => Buffer.from(new Float32Array(floats).buffer).toString('base64');
// The same float order as the two vertex buffers in engine.js (class GL, constructor).
save('bike.json', {
  lineCount: B.lines.length,
  triangleCount: B.tri.length,
  lines: base64(B.lines.flatMap(([a, b, part, width, light, kind]) => [...a, ...b, part, width, light, kind, 1, 1, 1, 1, 1, 1])),
  triangles: base64(B.tri.flatMap(([a, b, c, part, kind]) => [a, b, c].flatMap(([at, normal]) => [...at, ...normal, part, kind]))),
  sweeps: B.sweeps.map(({ pts, r, p, w, l, k, closed }) => ({
    points: pts, radii: [0, .5, 1].map(t => typeof r === 'function' ? r(t) : r),
    part: p, width: w, light: l, kind: k, closed,
  })),
  wire: WIRE,
});

// Matrices go in as the 16 floats of a Float32Array, column by column.
const a = new Float32Array([.9, .1, -.2, 0, -.15, 1.1, .3, 0, .25, -.35, .8, 0, 1.5, -2, 3.25, 1]);
const b = new Float32Array([1.2, 0, .4, -.1, .05, -.7, .6, -.2, -.45, .55, .65, -1, .3, .2, -4, 2]);
save('matrices.json', { a: [...a], b: [...b], product: [...mmul(a, b)], point: [.3, -1.7, 2.9], moved: xf(a, [.3, -1.7, 2.9]) });

// ---------------------------------------------------------------- the moving scene
// The mockup's page itself runs here, frame by frame: engine.js, app.js and dirs.js as one script, as on its page.
// The browser around it is faked: canvases and WebGL take every call and draw nothing, and the clock is ours.
const nothing = new Proxy(function () {}, {
  get: (_, key) => key === Symbol.toPrimitive ? () => 0 : nothing, set: () => true, apply: () => nothing,
});
// Two things in the approved page did not do what they were written to do. The app does, so the expected motion comes
// from corrected formulas. They are changed here, on the way in, and reference/blade stays exactly what was approved.
const corrected = source => {
  const change = (from, to) => {
    if (source.split(from).length !== 2) throw Error('reference/blade no longer has: ' + from);
    source = source.replace(from, () => to);
  };
  // Take apart: the delay of a late part was longer than the way it had to go, so the controller's lid, its board and the
  // swingarm never moved. Now one driver, S.E, runs from 0 to 1 in 0.35 s (or follows a pinch), and every part's share of
  // it ends at exactly 1.
  change('const E=S.ePinch??S.e;for(let i=0;i<G;i++){const d=D().order[i]||0;eIn[i].t=clamp(E*1.45-d*.45,0,1);',
    'S.E=S.E??0;S.E=S.ePinch??S.E+clamp(S.e-S.E,-dt/.35,dt/.35);const E=S.E;' +
    'for(let i=0;i<G;i++){const d=D().order[i]||0;eIn[i].t=clamp(E*(1+.16*5)-.16*d,0,1);');
  // With every part off, the front wheel reached over the ruler, so the camera stands further back.
  change('span:W/this.k*1.2', 'span:W/this.k*1.4');
  // With the bike apart, a place aimed the camera where its part had been. It now follows the part, and is aimed again
  // when the bike comes apart in any place, not only in Bike.
  change('return{z:0,roll:-z,fov:.34,...v}},', 'const o=S.e&&{battery:P.shell,controller:P.lid,power:P.hub,rides:P.front,' +
    'wheelie:P.bars}[p];const a=o?this.out[o]:[0,0,0];return{roll:-z,fov:.34,...v,x:v.x+a[0],y:v.y+a[1],z:a[2]}},');
  change("if(S.place==='bike')placeCam(D().view('bike'))", 'placeCam(D().view(S.place))');
  // The motor's rings stayed at the axle when the hub came off. They now go with it.
  change('const L=lv();[[.128,24,.30]', 'const L=lv(),O=partAt([0,0,0],P.hub);[[.128,24,.30]');
  change('q=[Math.cos(a)*r,.318+Math.sin(a)*r,z]', 'q=add(O,[Math.cos(a)*r,.318+Math.sin(a)*r,z])');
  change('gl.put([c*r,.318+q*r,.02],[c*(r-d),.318+q*(r-d),.02],', 'gl.put(add(O,[c*r,.318+q*r,.02]),add(O,[c*(r-d),.318+q*(r-d),.02]),');
  // Opening: enter('bike') sent the cut to its place right after start() had put it away, so the scan drew a bike that was
  // already open. The cut now waits for scan(), which lets it in at 92 %. A skip shows the finished picture at once.
  change('enter(p){this.bx.t={bike:.76,battery', 'enter(p){if(!S.scan)this.bx.t={bike:.76,battery');
  change('skip(){this.bx.t=.76;this.dims=1}', 'skip(){this.bx.set(.76);this.dims=1}');
  return source;
};
const page = (width, height) => {
  const clock = { ms: 0 };
  const element = () => ({
    style: {}, dataset: {}, width: 0, height: 0, setAttribute() {}, setPointerCapture() {},
    getBoundingClientRect: () => ({ width, height }), getContext: () => nothing,
  });
  const document = {
    hidden: false, documentElement: element(), querySelector: element, querySelectorAll: () => [], createElement: element,
  };
  const source = corrected(['data.js', 'engine.js', 'app.js', 'dirs.js']
    .map(file => readFileSync(new URL(`blade/${file}`, import.meta.url), 'utf8')).join('\n'));
  const start = new Function('nothing', 'document', 'matchMedia', 'performance', 'requestAnimationFrame', 'devicePixelRatio', source + `
    gl = Object.create(GL.prototype);
    Object.assign(gl, { g: nothing, cv: {}, cap: 7000, dyn: new Float32Array(7000 * 16), nD: 0,
      M: new Float32Array(17 * 16), dim: new Float32Array(17).fill(1), line: { u: {} }, mesh: { u: {} }, tex: { u: {} } });
    cx = nothing;
    prime(54); // full throttle, up to the 52.9 A peak, so the light on the wire is tested where it changes most
    resize();
    // Where outlines end is a local variable in draw(), so it is noted on the way past.
    const drawOutlines = outlines; let outlineCount = 0;
    outlines = colour => { drawOutlines(colour); outlineCount = gl.nD };
    return { S, B, RA, frame, go, apart, open, setLevel, preview, down, move, up, proj, view: p => D().view(p),
      now: () => now, state: () => ({ VP, eye, M: gl.M, dim: gl.dim, cut: Blade.cut(), outlineCount,
        lines: gl.dyn.subarray(0, gl.nD * 16) }) };`);
  return { clock, ...start(nothing, document, () => ({ matches: false }), { now: () => clock.ms }, () => 0, 2) };
};

const actions = {
  go: (m, a) => m.go(a.place),
  apart: (m, a) => m.apart(a.on ? 1 : 0),
  open: m => m.open(),
  slide: (m, a) => m.preview(a.value),
  level: (m, a) => { m.S.preview = null; m.setLevel(a.value); },
  tiltX: (m, a) => { m.S.tx.t = a.value; },
  tiltY: (m, a) => { m.S.ty.t = a.value; },
  began: (m, a) => m.down({ pointerId: a.id, offsetX: a.x, offsetY: a.y }),
  moved: (m, a) => m.move({ pointerId: a.id, offsetX: a.x, offsetY: a.y, buttons: 1 }),
  ended: (m, a) => m.up({ pointerId: a.id }),
};

const round = v => Math.round(v * 1e6) / 1e6;
let watts;
/// `script` is [frame, action]: done just before that frame. `shots` are the frames to write down, `lines` those with lines.
const run = (name, script, { width = 402, height = 694, fps = 60, frames = 180, shots = [1, 12, 30, 60, 180], lines = [30] } = {}) => {
  const m = page(width, height), taken = [], used = [];
  const views = Object.fromEntries(['bike', 'power', 'controller', 'battery', 'wheelie', 'rides'].map(p => [p, m.view(p)]));
  m.S.e = 1;
  for (const p of Object.keys(views)) views[p + 'Apart'] = m.view(p);
  m.S.e = 0;
  for (let i = 1; i <= frames; i++) {
    for (const [, a] of script.filter(([at]) => at === i)) actions[a.do](m, a);
    m.clock.ms += 1000 / fps;
    m.frame(m.clock.ms);
    const reading = m.now();
    used.push(reading ? reading.A * reading.V : 0);
    if (!shots.includes(i)) continue;
    const s = m.state();
    taken.push({
      frame: i, viewProjection: base64(s.VP), parts: base64(s.M), dim: base64(s.dim), eye: s.eye.map(round),
      cut: round(s.cut[1]), scan: m.S.scan ? round(m.S.scan.pos) : 99, lineCount: s.lines.length / 16, overStart: s.outlineCount,
      points: [[0, .318, 0], [1.168, .308, .1], [.67, .79, -.2]].map(p => m.proj(p).map(round)),
      ...(lines.includes(i) ? { lines: base64(s.lines) } : {}),
    });
  }
  if (fps === 60 && frames === 180) watts ??= used.map(round);
  return { name, width, height, fps, frames, script: script.map(([at, a]) => ({ at, ...a })), views, shots: taken };
};

const drag = (from, id, points) => [
  [from, { do: 'began', id, x: points[0][0], y: points[0][1] }],
  ...points.slice(1).map(([x, y], i) => [from + 1 + i, { do: 'moved', id, x, y }]),
  [from + points.length, { do: 'ended', id }],
];
// Where things are on the 402 x 694 stage, for fingers to take hold of.
const still = page(402, 694);
still.frame(16);
const hub = still.proj(still.RA), cutLine = still.proj([.76, .5, 0])[1];
const roundTheHub = Array.from({ length: 12 }, (_, i) => [hub[0] + Math.cos(i * .25) * 62, hub[1] - Math.sin(i * .25) * 62]);
const pinch = (from, near, far, n) => Array.from({ length: n + 1 }, (_, i) => {
  const r = near + (far - near) * i / n, step = i === 0 ? 'began' : 'moved';
  return [[from + i, { do: step, id: 1, x: 160 - r, y: 300 }], [from + i, { do: step, id: 2, x: 160 + r, y: 300 }]];
}).flat().concat([[from + n + 1, { do: 'ended', id: 1 }], [from + n + 1, { do: 'ended', id: 2 }]]);

const runs = [
  run('bike', []),
  ...['power', 'controller', 'battery', 'wheelie', 'rides'].map(place => run(place, [[1, { do: 'go', place }]])),
  run('apart', [[1, { do: 'apart', on: true }]], { lines: [12, 180] }),
  run('apart, then into power, then back', [[1, { do: 'apart', on: true }], [40, { do: 'go', place: 'power' }], [110, { do: 'go', place: 'bike' }]],
    { shots: [1, 12, 30, 45, 60, 109, 180], lines: [45, 109] }),
  run('apart while in the controller', [[1, { do: 'go', place: 'controller' }], [60, { do: 'apart', on: true }]], { shots: [60, 75, 180], lines: [] }),
  // At 60 a second one frame falls exactly on the 92 %, and rounding would decide which side it is on.
  run('opening', [[1, { do: 'open' }]], { fps: 50, shots: [1, 20, 40, 57, 58, 65, 66, 180], lines: [40] }),
  run('opening, skipped', [[1, { do: 'open' }], [25, { do: 'began', id: 1, x: 200, y: 300 }], [27, { do: 'ended', id: 1 }]],
    { shots: [24, 25, 60], lines: [] }),
  run('together again', [[1, { do: 'apart', on: true }], [90, { do: 'apart', on: false }]], { shots: [89, 92, 100, 110, 180], lines: [] }),
  run('tilt on a small phone at 120 Hz', [[1, { do: 'tiltX', value: .8 }], [1, { do: 'tiltY', value: -.6 }]],
    { width: 375, height: 601, fps: 120, lines: [] }),
  run('level turns the rings', [[1, { do: 'go', place: 'power' }], [50, { do: 'slide', value: 2.4 }], [60, { do: 'slide', value: 2.7 }], [75, { do: 'level', value: 3 }]], { shots: [55, 66, 90, 180], lines: [66, 90] }),
  run('spin the bike, then home', [...drag(2, 7, Array.from({ length: 12 }, (_, i) => [180 + i * 9, 560 + i * 3])), [90, { do: 'go', place: 'battery' }]],
    { shots: [6, 13, 14, 60, 100, 180], lines: [] }),
  run('flick the wheel', drag(2, 3, roundTheHub), { shots: [6, 13, 14, 60, 180], lines: [] }),
  run('pull the cutting line', drag(3, 1, Array.from({ length: 10 }, (_, i) => [90, cutLine + 6 + i * 7])),
    { shots: [6, 12, 30, 180], lines: [] }),
  run('pinch out', pinch(2, 40, 90, 14), { shots: [8, 16, 17, 60, 180], lines: [] }),
];
save('scene.json', { watts, runs });
