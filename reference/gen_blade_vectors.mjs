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
