// Runs the code blocks of the r341 page (wheelie-assist.html) and records what they answer in page_trace.json.
// The Python and Swift ports are replayed against that file, so both are checked against the page itself.
//
//   node reference/page_trace.mjs <wheelie-assist.html> <wz_codes.json>
import { createHash } from "node:crypto";
import { readFileSync, writeFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const [pagePath, codesPath] = process.argv.slice(2);
if (!pagePath || !codesPath) { console.error("usage: node page_trace.mjs <wheelie-assist.html> <wz_codes.json>"); process.exit(2); }
const html = readFileSync(pagePath, "utf8");
const block = id => html.match(new RegExp('<script id="' + id + '">([\\s\\S]*?)</script>'))[1];
const { WZ, WZC } = new Function(block("wz-enc") + "\n" + block("wz-ctl") + "\nreturn { WZ, WZC };")();
const payload = new Function("var LEAVE = 0xFF; " + html.match(/function payload\([^\n]*\n/)[0] + "return payload;")();

let seed = 20261222;
const rnd = () => (seed = (seed * 1103515245 + 12345) % 2147483648) / 2147483648;
const pick = a => a[Math.floor(rnd() * a.length)];
const uni = (a, b) => a + (b - a) * rnd();
const hex = b => [...b].map(x => x.toString(16).padStart(2, "0")).join("");

const out = { pageSha256: createHash("sha256").update(html).digest("hex"), wzCodes: JSON.parse(readFileSync(codesPath, "utf8")) };

out.frames = [];
for (const light of [null, 0, 1]) for (const code of [null, 0, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11])
  out.frames.push({ light, code, hex: hex(payload(code === null ? 0xFF : code, light === null ? 0xFF : light)) });

out.versions = [0, 1, 299, 300, 339, 340, 341, 342, 344, 345, 346, 399, 400, 833, 70000, 0x5501, 0x01550000].map(ver => {
  const g = WZC.versionGate({ ver, failed: false, confirmed: false });
  return { value: ver, gate: g.ok ? "ok" : (g.ask ? "ask" : "refuse") };
});

out.levels = [];
for (let i = 0; i < 400; i++) {
  const c = i < 200 ? Math.floor(uni(-1, 34)) / 32 : uni(-0.1, 1.1), prev = rnd() < 0.1 ? null : Math.floor(uni(0, 9)), full = rnd() < 0.3;
  out.levels.push({ c, prev, full, k: WZ.level(c, prev, full) });
}

out.ground = [];
for (let limit = 6; limit <= 34; limit += 2) for (let kmax = 4; kmax <= 8; kmax++)
  out.ground.push({ limit, kmax, percent: WZC.groundPower({ limit, kmax }) });

out.law = [];
for (const [limit, kmax] of [[10, 4], [10, 8], [6, 4], [16, 5], [22, 6], [28, 7], [34, 8]]) {
  const c = WZC.ctl({ limit, kmax }), steps = [];
  let now = 1000, last = 1000, pitch = 0, rate = 0, lean = 0, stop = 0;
  for (let i = 0; i < 500; i++) {
    now += pick([50, 50, 50, 60, 70]);
    if (i % 25 === 0) rate = uni(-60, 90);
    rate += uni(-15, 15) - 0.15 * pitch;
    pitch += rate * 0.05;
    if (pitch < -4) { pitch = -4 + uni(0, 6); rate = 0; }
    if (pitch > limit + 12 && i < 420) { pitch = limit + 12; rate = -20; }
    if (i > 300 && i < 360) { pitch = 1; rate = 0; }                       // the timed rise
    lean = i > 380 && i < 384 ? 55 : uni(0, 20);
    last = (i >= 120 && i < 122) ? now - 150 : now - pick([5, 10, 15]);    // short stall
    const ground = i > 440;
    const p = ground ? (i === 470 && limit !== 10 ? 61 : 2) : pitch;
    if (i > 485) lean = 60;
    if (limit === 10 && i > 460) last = now - 310;
    const r = WZC.step(c, { now, lastMotion: last, pitch: p, rate, lean });
    steps.push({ now, last, pitch: p, rate, lean, k: r.k, stop: !!r.stop, latch: c.latch, fault: c.fault });
  }
  out.law.push({ limit, kmax, steps });
}
{ // no motion sample has ever arrived
  const c = WZC.ctl({ limit: 10, kmax: 4 }), r = WZC.step(c, { now: 5, lastMotion: null, pitch: 0, rate: 0, lean: 0 });
  out.law.push({ limit: 10, kmax: 4, steps: [{ now: 5, last: null, pitch: 0, rate: 0, lean: 0, k: r.k, stop: !!r.stop, latch: c.latch, fault: c.fault }] });
}

// Polled every 10 ms like the page. event: what happened to the write in flight before this poll.
out.sender = [];
{
  let st = WZ.init(), k = 4, doneAt = null, fails = false;
  for (let t = 1000; t < 21000; t += 10) {
    let event = "";
    if (doneAt !== null && t >= doneAt) { if (fails) { WZ.fail(st); event = "fail"; } else { WZ.ack(st); event = "ack"; } doneAt = null; }
    if (rnd() < 0.03) k = Math.floor(uni(0, 9));
    const r = WZ.next(st, k, t); st = r.st;
    if (r.code !== null) { doneAt = t + 10 + Math.floor(rnd() * 9) * 10; fails = rnd() < 0.08; }
    out.sender.push({ t, k, event, code: r.code });
  }
}

const D = 180 / Math.PI, dot = (a, b) => a[0] * b[0] + a[1] * b[1] + a[2] * b[2];
const cross = (a, b) => [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]];
const norm = a => { const n = Math.sqrt(dot(a, a)); return a.map(v => v / n); };
const rot = (v, k, deg) => { const c = Math.cos(deg / D), s = Math.sin(deg / D), x = cross(k, v), d = dot(k, v); return v.map((q, i) => q * c + x[i] * s + k[i] * d * (1 - c)); };
const fields = w => ({ beta: w[0], gamma: w[1], alpha: w[2] });            // the standard order: x, y, z
const reason = why => /not lifted far/.test(why) ? "tilt" : /saw no turn/.test(why) ? "gyro" : /disagree by/.test(why) ? "axis"
  : /size of the lift/.test(why) ? "scale" : /negative/.test(why) ? "negative" : "?" + why;
out.calibration = [];
const want = { "": 10, tilt: 2, gyro: 2, axis: 3, scale: 3, negative: 2 }, have = {};
for (let i = 0; i < 4000; i++) {
  const g0 = norm([uni(-1, 1), uni(-1, 1), uni(-1, 1)]), side = norm([uni(-1, 1), uni(-1, 1), uni(-1, 1)]);
  const axis = norm(cross(g0, side));
  const lift = pick([4, 13, 16, 20]), scale = pick([1, 1, 1, 0.2, 0.4, 2.5]), yaw = pick([0, 0, 0.2, 0.6]), back = rnd() < 0.1;
  const n = 24, dt = 1 / 60, w = lift / (n * dt), samples = [], gyro = [0, 0, 0];
  for (let j = 1; j <= n; j++) {
    const acc = rot(g0, axis, -lift * j / n).map(v => v + uni(-0.01, 0.01));
    const om = axis.map((v, q) => v * w * scale + g0[q] * w * yaw);
    om.forEach((v, q) => { gyro[q] += v * dt; });
    samples.push({ acc: back ? rot(g0, axis, lift * j / n) : acc, omega: back ? om.map(v => -v) : om, dt });
  }
  const g1 = rot(g0, axis, -lift);
  const cal = WZC.calibrate(g0, g1, fields(gyro), samples.map(s => ({ acc: s.acc, rot: fields(s.omega), dt: s.dt })));
  if (cal.ok && cal.map !== "spec") continue;                               // CoreMotion has one axis order only
  const why = cal.ok ? "" : reason(cal.why);
  // Without the swapped order the page would name the axis, so only keep refusals that do not depend on it.
  if (!cal.ok && (why === "scale" || why === "negative")) {
    const err = Math.acos(Math.min(1, Math.abs(dot(norm(gyro), norm(cross(g0, g1)))))) * D;
    if (err > 20) continue;
  }
  have[why] = have[why] || 0;
  if (have[why] >= (want[why] || 0)) continue;
  have[why]++;
  const c = { g0, g1, gyro, samples, reason: why };
  if (cal.ok) {
    c.axis = cal.axis; c.sign = cal.gs; c.lift = cal.lift; c.axisErr = cal.axisErr; c.pitch = cal.replay;
    const f = WZC.filter(cal, cal.replay); c.ride = [];
    for (let j = 0; j < 40; j++) {
      const acc = rot(g0, axis, -uni(-5, 30)).map(v => v + uni(-0.3, 0.3)), omega = axis.map(v => v * uni(-90, 90));
      const d = pick([0.01, 0.01, 0.02, 0, 0.5, 0.499]);
      WZC.update(f, acc, fields(omega), d);
      c.ride.push({ acc, omega, dt: d, pitch: f.pitch, rate: f.rate, lean: f.lean });
    }
  }
  out.calibration.push(c);
}
for (const [w, n] of Object.entries(want)) if (have[w] !== n) throw new Error(`calibration case "${w}": ${have[w]} of ${n}`);

const path = join(dirname(fileURLToPath(import.meta.url)), "page_trace.json");
writeFileSync(path, "{\n" + Object.entries(out).map(([k, v]) => JSON.stringify(k) + ": " + JSON.stringify(v)).join(",\n") + "\n}\n");
const law = out.law.flatMap(l => l.steps);
console.log(`wrote ${path}: law ${law.length} steps (${law.filter(s => s.latch).length} latched, ${law.filter(s => s.fault).length} fault, ${law.filter(s => s.stop).length} stop), sender ${out.sender.length} polls, calibration`, have);
