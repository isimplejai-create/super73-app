#!/usr/bin/env python3
"""Tests for the Python reference. Checks the reference against independent facts (documented packets,
hashlib, the r340 controller rule) and checks that vectors.json is what the reference produces today.

Run:  python3 reference/test_protocol_ref.py
Optional: SIM_DIR=/path/to/wheelie340 also cross-checks ControlLaw + CodeEncoder against the design's
simulation class Page340 (wheelie_sim.py).
"""
import hashlib
import json
import math
import os
import random
import sys
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import protocol_ref as P  # noqa: E402


class Packets(unittest.TestCase):
    def test_control_example_from_doc(self):
        # ble_protocol.md: 00 D1 01 03 01 ... = lights on, assist 3, mode 1 (bytes 5..9 zero in the doc;
        # the app sets the session marker byte 5 = 1 like SuperDuper and control-test.html)
        self.assertEqual(P.control_packet(1, 3, 1).hex(), "00d10103010100000000")

    def test_control_always_ten_bytes_and_valid(self):
        for light in (0, 1):
            for a in range(5):
                for m in range(12):
                    p = P.control_packet(light, a, m)
                    self.assertEqual(len(p), 10)
                    self.assertNotIn(0xFF, p)
                    self.assertEqual(p[:2], b"\x00\xd1")
                    self.assertEqual(p[5], 1)
                    self.assertEqual(p[6:], b"\x00\x00\x00\x00")

    def test_control_rejects(self):
        for args in [(0, 5, 0), (0, 0, 12), (2, 0, 0), (0, -1, 0)]:
            with self.assertRaises(ValueError):
                P.control_packet(*args)

    def test_auth(self):
        c = bytes(range(20))
        self.assertEqual(P.auth_response(c, P.DEFAULT_KEY), hashlib.sha1(c + b"\xff" * 20).digest())
        self.assertEqual(len(P.auth_response(c, P.DEFAULT_KEY)), 20)
        with self.assertRaises(ValueError):
            P.auth_response(c[:19], P.DEFAULT_KEY)

    def test_hex_key(self):
        self.assertEqual(P.parse_hex_key(""), P.DEFAULT_KEY)
        self.assertEqual(P.parse_hex_key("0x" + "ab" * 20), bytes([0xAB] * 20))
        self.assertIsNone(P.parse_hex_key("ab" * 19))
        self.assertIsNone(P.parse_hex_key("gg" * 20))

    def test_documented_records(self):
        odo = P.decode_record(bytes.fromhex("02020042000047350000"))
        self.assertEqual(odo, {"kind": "odometer", "meters": 1363900})
        rng = P.decode_record(bytes.fromhex("02030000000000003900"))
        self.assertEqual(rng, {"kind": "range", "km": 57})
        st = P.decode_record(bytes.fromhex("03000301010100000000"))
        self.assertEqual(st, {"kind": "state", "assist": 3, "light": True, "mode": 1})
        self.assertEqual(P.decode_record(bytes.fromhex("0300"))["kind"], "invalid")

    def test_versions(self):
        self.assertEqual(P.controller_version_status(340)[0], "r340")
        self.assertEqual(P.controller_version_status(339), ("other", 339))
        self.assertEqual(P.controller_version_status(0)[0], "unknown")
        self.assertEqual(P.controller_version_status(0x5401)[0], "r340")   # byte-swapped 16-bit


class Units(unittest.TestCase):
    def test_conversions(self):
        self.assertAlmostEqual(P.kmh_to_mph(32.18688), 20.0, places=9)
        self.assertAlmostEqual(P.mps_to_mph(4.4704), 10.0, places=9)
        self.assertAlmostEqual(P.meters_to_miles(1363900), 847.4882, places=3)   # doc: about 847.5 miles

    def test_haversine(self):
        d = P.haversine_m(0, 0, 0, 1)
        self.assertAlmostEqual(d, 111195.08, delta=0.5)
        self.assertEqual(P.haversine_m(10, 10, 10, 10), 0.0)

    def test_distance_filter(self):
        a = P.DistanceAccumulator()
        self.assertEqual(a.add(0, 0, 50), 0.0)        # too inaccurate
        self.assertEqual(a.add(0, 0, 5), 0.0)         # anchor
        self.assertEqual(a.add(0, 0.00001, 5), 0.0)   # 1.1 m: held
        self.assertGreater(a.add(0, 0.0001, 5), 10)   # 11 m: counted from the anchor
        self.assertAlmostEqual(a.total, P.haversine_m(0, 0, 0, 0.0001))

    def test_energy(self):
        e = P.EnergyEstimator()
        e.soc(80)
        e.add_distance(2, 0.3)
        e.soc(79)                          # first drop: baseline only
        self.assertEqual(e.wh[2], 0.0)
        e.add_distance(2, 0.5)
        e.add_distance(4, 0.5)
        e.soc(77)                          # 2 % = 17 Wh over 1 mile, half each
        self.assertAlmostEqual(e.wh[2], 8.5)
        self.assertAlmostEqual(e.mi[4], 0.5)
        self.assertIsNone(e.wh_per_mile(2))                 # 8.5 Wh < 17 Wh minimum
        self.assertAlmostEqual(e.overall_wh_per_mile(), 17.0)
        self.assertAlmostEqual(e.range_miles(2, 50), 50 * 8.5 / 17.0)
        e.soc(78)                          # rise: re-base, next drop is a baseline again
        e.add_distance(1, 1.0)
        e.soc(77)
        self.assertEqual(e.mi[1], 0.0)


def rot(v, axis, deg):
    a = math.radians(deg)
    k = P.normalized(axis)
    c, s = math.cos(a), math.sin(a)
    kx = P.cross(k, v)
    kd = P.dot(k, v)
    return tuple(v[i] * c + kx[i] * s + k[i] * kd * (1 - c) for i in range(3))


class Calibration(unittest.TestCase):
    def test_any_mounting_gives_positive_front_up(self):
        rng = random.Random(1)
        for _ in range(200):
            g0 = P.normalized((rng.uniform(-1, 1), rng.uniform(-1, 1), rng.uniform(-1, 1)))
            ax = P.normalized(P.cross(g0, P.normalized((rng.uniform(-1, 1), rng.uniform(-1, 1), rng.uniform(-1, 1)))))
            # device rotates +20 deg about ax: gravity in the device frame turns -20 deg, gyro reads +ax
            g_lift = rot(g0, ax, -20.0)
            gyro = tuple(a * 20.0 for a in ax)
            axis, sign = P.learn_axis(g0, g_lift, gyro)
            self.assertIsNotNone(axis)
            self.assertAlmostEqual(P.accel_pitch(g0, axis, g_lift), 20.0, places=6)
            self.assertAlmostEqual(P.accel_pitch(g0, axis, rot(g0, ax, 10.0)), -10.0, places=6)
            self.assertAlmostEqual(P.pitch_rate(axis, sign, tuple(a * 30.0 for a in ax)), 30.0, places=6)
            self.assertAlmostEqual(P.lean_angle(axis, g0), 0.0, places=6)

    def test_rejects(self):
        g0 = (0.0, -1.0, 0.0)
        ax = (1.0, 0.0, 0.0)
        self.assertEqual(P.learn_axis(g0, rot(g0, ax, -8), (8, 0, 0))[1], "tilt")
        self.assertEqual(P.learn_axis(g0, rot(g0, ax, -20), (2, 0, 0))[1], "gyro")
        self.assertEqual(P.learn_axis(g0, rot(g0, ax, -20), (20, 15, 0))[1], "axis")


class Filter(unittest.TestCase):
    def test_gyro_led_and_trim_limit(self):
        f = P.PitchFilter()
        f.reset(0.0)
        for _ in range(50):                 # 0.5 s of a 17 degree accelerometer error, no rotation
            f.update(0.01, 0.0, 17.0)
        self.assertLessEqual(f.pitch, 0.75 + 1e-9)   # design: at most 0.75 degrees
        f.reset(0.0)
        for _ in range(100):                # 1 s at 20 deg/s, accelerometer agrees
            f.update(0.01, 20.0, f.pitch)
        self.assertAlmostEqual(f.pitch, 20.0, places=6)
        self.assertGreater(f.rate, 19.9)

    def test_ignores_bad_dt(self):
        f = P.PitchFilter()
        f.update(0.0, 100.0, 50.0)
        f.update(0.6, 100.0, 50.0)
        self.assertEqual((f.pitch, f.rate), (0.0, 0.0))


class Law(unittest.TestCase):
    def test_level_ground_gives_top(self):
        for cmax, top in [(0.5, 4), (0.62, 4), (0.75, 6), (0.88, 7), (1.0, 8)]:
            law = P.ControlLaw(limit=16, cmax=cmax)
            self.assertEqual(law.step(0.0, 0.0, 0.0), top)

    def test_zero_at_limit_and_fade(self):
        law = P.ControlLaw(limit=16, band=12, cmax=1.0)
        self.assertEqual(law.step(0, 16.0, 0.0), 0)
        law = P.ControlLaw(limit=16, band=12, cmax=1.0)
        self.assertEqual(law.step(0, 10.0, 0.0), 4)            # half way through the band -> 50 %
        law = P.ControlLaw(limit=16, band=12, cmax=1.0)
        self.assertEqual(law.step(0, 4.0, 40.0), 0)            # 4 + 0.3 * 40 = 16 predicted: no power

    def test_rate_damping_rising_only(self):
        up = P.ControlLaw(limit=22, cmax=1.0)
        dn = P.ControlLaw(limit=22, cmax=1.0)
        self.assertLess(up.step(0, 10, 20), dn.step(0, 10, -20) + 1)
        self.assertEqual(up.c, (22 - (10 + 0.3 * 20)) / 12)
        self.assertEqual(dn.c, min(1.0, (22 - (10 - 0.15 * 20)) / 12))

    def test_hard_latch(self):
        law = P.ControlLaw(limit=16, cmax=1.0)
        law.step(0.0, 23.0, 0.0)                               # 16 + 6 + 1: latch
        self.assertTrue(law.latch)
        self.assertEqual(law.step(0.05, 5.0, 0.0), 0)
        self.assertEqual(law.step(0.30, 5.0, 0.0), 0)
        law.step(0.40, 5.0, 0.0)                               # 0.35 s below 8 degrees: clears, still 0
        self.assertFalse(law.latch)
        self.assertEqual(law.step(0.45, 0.0, 0.0), 8)

    def test_top_snap(self):
        law = P.ControlLaw(limit=16, cmax=0.5)
        self.assertEqual(law.step(0.0, 0.0, 0.0), 4)
        self.assertEqual(law.step(0.05, 12.0, 0.0), 1)
        self.assertEqual(law.step(0.10, 0.0, 0.0), 4)          # back to 50 %, not stuck at 37.5 %
        old = P.ControlLaw(limit=16, cmax=0.5, top_snap=False)
        old.step(0.0, 0.0, 0.0)
        old.step(0.05, 12.0, 0.0)
        self.assertEqual(old.step(0.10, 0.0, 0.0), 3)          # what Page340 would do


class Encoder(unittest.TestCase):
    def test_absolute_levels_through_controller_rule(self):
        rng = random.Random(2)
        enc = P.CodeEncoder()
        t, k = 0.0, 5
        codes, ks = [], []
        for _ in range(3000):
            t += 0.05
            if rng.random() < 0.1:
                k = rng.randrange(9)
            codes.append(enc.next(t, k))
            ks.append(k)
        seen = P.controller_view(codes)
        for i, (c, k) in enumerate(zip(codes, ks)):
            self.assertIn(c, (k + 2, k + 3))
            if seen[i] is not None:
                self.assertLessEqual(seen[i], max(ks[max(0, i - 4):i + 1]))   # never above a recent request
            if seen[i] is not None and i > 0 and ks[i] < ks[i - 1]:
                self.assertEqual(seen[i], ks[i])                              # a fall acts at once

    def test_heartbeat_150ms(self):
        enc = P.CodeEncoder()
        codes = [enc.next(i * 0.05, 3) for i in range(20)]
        changes = [i for i in range(1, 20) if codes[i] != codes[i - 1]]
        self.assertEqual(codes[0], 5)
        self.assertTrue(all(b - a == 3 for a, b in zip(changes, changes[1:])))
        self.assertEqual(set(codes), {5, 6})

    def test_codes_never_zero_or_one(self):
        enc = P.CodeEncoder()
        for i in range(200):
            self.assertGreaterEqual(enc.next(i * 0.05, i % 9), 2)


class Safety(unittest.TestCase):
    def test_sequence(self):
        m = P.SafetyMonitor()
        self.assertEqual(m.evaluate(0.0, 0.0, 0, 0), "ok")
        self.assertEqual(m.evaluate(0.2, 0.05, 0, 0), "zero")
        self.assertEqual(m.evaluate(0.4, 0.05, 0, 0)[0], "latch")
        self.assertEqual(m.evaluate(1.0, 1.0, 0, 55), "ok")
        self.assertEqual(m.evaluate(1.39, 1.39, 0, 55), "ok")
        self.assertEqual(m.evaluate(1.41, 1.41, 0, 55), ("latch", "bike on its side"))
        self.assertEqual(m.evaluate(2.0, 2.0, 61, 0), ("latch", "pitch out of range"))


class VectorsUpToDate(unittest.TestCase):
    def test_vectors_match_reference(self):
        import gen_vectors
        path = os.path.join(HERE, "vectors.json")
        with open(path) as f:
            on_disk = json.load(f)
        fresh = json.loads(json.dumps({
            "controlLaw": gen_vectors.law_scenarios(),
            "encoder": gen_vectors.encoder_vector(),
            "energy": gen_vectors.energy_vector(),
            "records": gen_vectors.record_vectors(),
            "calibration": gen_vectors.calibration_vectors(),
            "pitchFilter": gen_vectors.pitch_filter_vector(),
        }, sort_keys=True))
        for k, v in fresh.items():
            self.assertEqual(on_disk[k], v, k + " in vectors.json is stale: run gen_vectors.py")


@unittest.skipUnless(os.environ.get("SIM_DIR"), "set SIM_DIR to the wheelie340 folder to cross-check Page340")
class CrossCheckPage340(unittest.TestCase):
    def test_same_levels_and_codes_as_design_sim(self):
        sys.path.insert(0, os.environ["SIM_DIR"])
        from wheelie_sim import Page340
        rng = random.Random(4)
        for run in range(40):
            limit = rng.choice([16.0, 22.0, 26.0])
            band = rng.choice([8.0, 12.0])
            sim = Page340(set_angle=limit - band / 2.0, band=band, cmax=1.0)
            law = P.ControlLaw(limit=limit, band=band, cmax=1.0, top_snap=False)
            enc = P.CodeEncoder(fast_fall=False)
            t = 0.0
            for i in range(400):
                t += 0.05
                pitch = rng.uniform(-5, limit + 10)
                rate = rng.uniform(-120, 120)
                sim.pitch, sim.rate = pitch, rate
                code_sim = sim.tick(t)
                k = law.step(t, pitch, rate)
                self.assertEqual(k, sim.k, (run, i))
                self.assertEqual(enc.next(t, k), code_sim, (run, i))
            # filter
            from wheelie_sim import Page340 as PP
            s2 = PP()
            f = P.PitchFilter()
            for i in range(200):
                dt, r, a = rng.choice([0.01, 0.017]), rng.uniform(-90, 90), rng.uniform(-20, 40)
                s2.motion(dt, r, a, 9.8)
                f.update(dt, r, a)
                self.assertAlmostEqual(f.pitch, s2.pitch, places=9)
                self.assertAlmostEqual(f.rate, s2.rate, places=9)


if __name__ == "__main__":
    unittest.main(verbosity=2)
