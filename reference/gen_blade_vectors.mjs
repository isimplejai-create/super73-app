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
