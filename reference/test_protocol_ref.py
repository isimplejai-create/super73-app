#!/usr/bin/env python3
"""Tests for the Python reference: documented packets, the r341 controller rule, the r341 page's own answers
(page_trace.json, written by page_trace.mjs), and that vectors.json is what the reference produces today.

Run:  python3 reference/test_protocol_ref.py
"""
import hashlib
import json
import math
import os
import random
import re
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

    def test_control_fields(self):
        for light in (None, 0, 1):
            for a in (None, 0, 1, 2, 3, 4):
                for m in [None] + list(range(12)):
                    p = P.control_packet(light, a, m)
                    self.assertEqual(p[:2], b"\x00\xd1")
                    self.assertEqual([p[2], p[3], p[4]], [0xFF if v is None else v for v in (light, a, m)])
                    self.assertEqual(p[5:], b"\x01\x00\x00\x00\x00")

    def test_control_rejects(self):
        for args in [(0, 5, 0), (0, 0, 12), (2, 0, 0), (0, -1, 0), (0, 0xFF, 0), (0, 0, 0xFF)]:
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
        self.assertEqual(P.controller_version_status(341), ("accepted", 341))
        self.assertEqual(P.controller_version_status(345), ("accepted", 345))
        self.assertEqual(P.controller_version_status(346), ("accepted", 346))
        for v in (350, 351, 352, 353, 354):                 # r350: Full, 30 A, 20 A, 15 A, 10 A
            self.assertEqual(P.controller_version_status(v), ("accepted", v))
        for v in (339, 340, 342, 343, 344, 347, 348, 349, 355):
            self.assertEqual(P.controller_version_status(v), ("other", v))
        self.assertEqual(P.controller_version_status(833), ("unknown", 833))    # r342d after a recorded run
        for other in (339, 340, 342):
            self.assertEqual(P.controller_version_status(other), ("other", other))
        self.assertEqual(P.controller_version_status(0)[0], "unknown")
        self.assertEqual(P.controller_version_status(0x5501)[0], "unknown")   # only the page's reading counts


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


class AssistButtons(unittest.TestCase):
    def test_one_level_per_tap(self):
        for level in range(5):
            for up in (True, False):
                r = P.AssistStepper().step(level, up, 10.0)
                self.assertIn(r, ("ignore", "refuse", level + 1 if up else level - 1))
        self.assertEqual(P.AssistStepper().step(4, True, 0.0), "ignore")
        self.assertEqual(P.AssistStepper().step(0, False, 0.0), "ignore")

    def test_fast_taps_never_make_the_lock_gesture(self):
        s, level, now, at_zero = P.AssistStepper(), 0, 0.0, 0.0
        for _ in range(200):
            now += 0.12
            if level == 0:
                at_zero = now
            r = s.step(level, True, now)
            if isinstance(r, int):
                self.assertEqual(r, level + 1)
                level = r
                s.finished(now + 0.03)
            if level == 4:
                break
        self.assertEqual(level, 4)
        self.assertGreater(now - at_zero, 4.5)

    def test_gap(self):
        s = P.AssistStepper()
        self.assertEqual(s.step(1, True, 1.0), 2)
        s.finished(1.03)
        self.assertEqual(s.step(2, True, 1.05), "ignore")
        self.assertEqual(s.step(2, True, 1.22), "ignore")
        self.assertEqual(s.step(2, True, 1.24), 3)        # the ignored taps did not start the gap again
        s.finished(1.27)
        self.assertEqual(s.step(3, True, 1.48), 4)        # not from 0: no wait

    def test_gap_counts_from_the_end_of_the_write(self):
        s = P.AssistStepper()
        self.assertEqual(s.step(1, True, 2.0), 2)
        self.assertEqual(s.step(1, True, 2.15), "ignore")  # still being written
        s.finished(2.19)
        self.assertEqual(s.step(2, True, 2.2), "ignore")   # 0.2 s after its start, 0.01 s after its end
        self.assertEqual(s.step(2, True, 2.38), "ignore")
        self.assertEqual(s.step(2, True, 2.4), 3)
        self.assertEqual(s.step(2, True, 5.6), "ignore")   # no answer after 3 s: still blocked
        s.finished(6.0)                                    # the late answer, or the end of the connection
        self.assertEqual(s.step(3, True, 6.1), "ignore")
        self.assertEqual(s.step(3, True, 6.21), 4)

    def test_wait_before_4_counts_from_leaving_0(self):
        s = P.AssistStepper()                              # the write from 0 to +1 takes 1.5 s
        self.assertEqual(s.step(0, True, 0.0), 1)
        s.note(1, 1.5)
        s.finished(1.5)
        self.assertEqual(s.step(1, True, 1.8), 2)
        s.finished(1.85)
        self.assertEqual(s.step(2, True, 2.1), 3)
        s.finished(2.15)
        self.assertEqual(s.step(3, True, 5.0), "refuse")   # 5 s after the tap, 3.5 s after the bike left 0
        self.assertEqual(s.step(3, True, 6.4), "refuse")
        self.assertEqual(s.step(3, True, 6.6), 4)

    def test_wait_before_4_after_a_write_from_0_without_an_answer(self):
        s = P.AssistStepper()
        self.assertEqual(s.step(0, True, 0.0), 1)
        s.note(1, 0.2)                                     # the bike reports +1, but the write is not over yet
        s.finished(1.5)
        self.assertEqual(s.step(3, True, 5.3), "refuse")
        self.assertEqual(s.step(3, True, 6.6), 4)

    def test_wait_before_4_when_the_display_leaves_0(self):
        s = P.AssistStepper()
        s.note(0, 0.0)                                     # at 0 for a minute, then the rider uses the display
        s.note(1, 60.0)
        self.assertEqual(s.step(3, True, 64.9), "refuse")
        self.assertEqual(s.step(3, True, 65.1), 4)


class LateAnswers(unittest.TestCase):
    def test_a_late_answer_belongs_to_the_older_write(self):
        w = P.UnansweredWrites()
        self.assertIsNone(w.answered("155F"))              # nothing is late: the answer is for the open write
        w.add("level", "155F")                             # no answer in time; STOP is written next
        self.assertIsNone(w.answered("1564"))              # another characteristic
        self.assertEqual(w.answered("155F"), "level")      # not STOP's answer
        self.assertIsNone(w.answered("155F"))              # this one is

    def test_several_late_answers_and_the_end_of_the_connection(self):
        w = P.UnansweredWrites()
        for name, char in (("level", "155F"), ("selector", "1564"), ("STOP", "155F")):
            w.add(name, char)
        self.assertEqual(w.answered("155F"), "level")      # oldest first
        self.assertEqual(w.end(), ["selector", "STOP"])
        self.assertIsNone(w.answered("155F"))              # a new connection starts with none
        self.assertEqual(w.end(), [])


class AppTexts(unittest.TestCase):
    """The app cannot know whether +4 has power, nor whether a write arrived when only its answer is missing."""
    def test_no_such_thing_is_stated_as_a_fact(self):
        root, power = os.path.join(HERE, "..", "Sources"), 0
        for folder, _, names in os.walk(root):
            for name in names:
                with open(os.path.join(folder, name), encoding="utf-8") as f:
                    text = "".join(line for line in f if not line.lstrip().startswith("//"))
                for m in re.finditer(r".{0,13}no throttle power", text):
                    power += 1
                    self.assertTrue(m.group().endswith("+4 may give no throttle power"), (name, m.group()))
                bad = re.findall(r"did not get|did not take|could not be sent|writes? failed|writes sent|No \+4 power", text)
                self.assertEqual(bad, [], name)
        self.assertEqual(power, 7)   # the seventh is the demo picture of a faulted assist, in the same words

    def test_park_lock_texts_keep_the_throttle_closed_at_4(self):
        """The lock gesture and the unlock code both end at +4. Opening the throttle there is full power, on the ground."""
        with open(os.path.join(HERE, "..", "Sources", "Views", "Blade", "SettingsPages.swift"), encoding="utf-8") as f:
            unlock = [line for line in f if '"To unlock,' in line]
        self.assertEqual(len(unlock), 1)
        self.assertIn("The code ends at +4, where the throttle has full power, so go down to the level you want to ride before you open it.", unlock[0])
        opens = []
        for folder, _, names in os.walk(os.path.join(HERE, "..", "Sources")):
            for name in names:
                with open(os.path.join(folder, name), encoding="utf-8") as f:
                    opens += [line.strip() for line in f if re.search(r"\bopen the throttle", line, re.I) and not line.lstrip().startswith("//")]
        # The only advice to open it is the lock check: the long one on the page, and the one after a code was sent.
        short = [line for line in opens if line.endswith('"Check at level 0, on level ground: open the throttle slowly."')]
        self.assertEqual(len(short), 1, opens)
        opens.remove(short[0])
        self.assertEqual(len(opens), 1, opens)
        for part in ("on level ground", "until the display shows level 0. Then open the throttle slowly.", "Never check at +4"):
            self.assertIn(part, opens[0])

    def test_the_build_number_is_the_one_in_the_name_of_the_release(self):
        with open(os.path.join(HERE, "..", ".github", "workflows", "build.yml"), encoding="utf-8") as f:
            ci = f.read()
        with open(os.path.join(HERE, "..", "Sources", "Protocol", "AppSettings.swift"), encoding="utf-8") as f:
            app = f.read()
        run = '"${{ github.run_number }}"'
        self.assertIn("CURRENT_PROJECT_VERSION=" + run, ci[ci.index("Build for iPhone"):ci.index("Package the IPA")])
        self.assertIn("N=" + run, ci[ci.index("Package the IPA"):ci.index("Upload the IPA")])   # read back from the app
        self.assertIn("N=" + run, ci[ci.index("Create the release"):])
        self.assertIn('--title "RX Ride build $N"', ci)
        self.assertIn('"RX Ride build "', app)


def load(name):
    with open(os.path.join(HERE, name)) as f:
        return json.load(f)


class SameAsPage(unittest.TestCase):
    """Replays page_trace.json, the answers of wheelie-assist.html's own code."""
    @classmethod
    def setUpClass(cls):
        cls.t = load("page_trace.json")

    def test_page_is_the_shipped_one(self):
        self.assertEqual(self.t["pageSha256"], "a892ab108b51417789d7c95615bdc34687cf9eea5e6b8d7a3cfc7eec50833970")

    def test_frames(self):
        for f in self.t["frames"]:
            p = P.control_packet(f["light"], None, f["code"])
            self.assertEqual(p.hex(), f["hex"])
            self.assertEqual(p[3], 0xFF)                  # the page never writes a level

    def test_version_gate(self):
        for v in self.t["versions"]:
            self.assertEqual({"accepted": "ok", "other": "refuse", "unknown": "ask"}[P.controller_version_status(v["value"])[0]], v["gate"])

    def test_wz_codes(self):
        """wz_codes.json: 2 s at level 3, polled every 10 ms, writes acknowledged after 20 ms, one code per 50 ms."""
        s, slots, held, ack = P.CodeSender(), [], None, None
        for t in range(0, 2000, 10):
            if ack is not None and t >= ack:
                s.acknowledged()
                ack = None
            code = s.next(3, float(t))
            if code is not None:
                held, ack = code, t + 20
            if t % 50 == 0:
                slots.append(held)
        self.assertEqual(slots, self.t["wzCodes"])

    def test_level_rule(self):
        for v in self.t["levels"]:
            self.assertEqual(P.level_rule(v["c"], v["prev"], v["full"]), v["k"], v)

    def test_ground_power(self):
        for v in self.t["ground"]:
            self.assertEqual(P.ControlLaw.ground_percent(float(v["limit"]), v["kmax"]), v["percent"], v)

    def test_law(self):
        for run in self.t["law"]:
            law = P.ControlLaw(float(run["limit"]), run["kmax"])
            for i, s in enumerate(run["steps"]):
                got = law.step(s["now"], s["last"], s["pitch"], s["rate"], s["lean"]) + (law.latch, law.fault)
                self.assertEqual(got, (s["k"], s["stop"], s["latch"], s["fault"]), (run["limit"], run["kmax"], i))

    def test_sender(self):
        s = P.CodeSender()
        for e in self.t["sender"]:
            if e["event"] == "ack":
                s.acknowledged()
            elif e["event"] == "fail":
                s.failed()
            self.assertEqual(s.next(e["k"], e["t"]), e["code"], e)

    def test_calibration_and_filter(self):
        for i, c in enumerate(self.t["calibration"]):
            cal, why = P.calibrate(c["g0"], c["g1"], c["gyro"], [(s["acc"], s["omega"], s["dt"]) for s in c["samples"]])
            self.assertEqual(why or "", c["reason"], i)
            if cal is None:
                continue
            for a, b in zip(cal["axis"], c["axis"]):
                self.assertAlmostEqual(a, b, places=9)
            for k in ("sign", "lift", "axisErr", "pitch"):
                self.assertAlmostEqual(cal[k], c[k], places=6)
            f = P.PitchFilter()
            f.reset(cal["pitch"])
            for r in c["ride"]:
                f.update(r["dt"], P.pitch_rate(cal["axis"], cal["sign"], r["omega"]), P.accel_pitch(c["g0"], cal["axis"], r["acc"]))
                self.assertAlmostEqual(f.pitch, r["pitch"], places=6)
                self.assertAlmostEqual(f.rate, r["rate"], places=6)
                if r["dt"] > 0:
                    self.assertAlmostEqual(P.lean_angle(cal["axis"], r["acc"]), r["lean"], places=6)


class Law(unittest.TestCase):
    def test_first_ride_settings(self):
        self.assertEqual(P.ControlLaw.ground_percent(10.0, 4), 38)     # what the rider's documents say

    def test_no_power_at_or_above_the_limit(self):
        for eighths in range(4, 9):
            for limit in range(6, 35, 2):
                for over in (0.0, 0.5, 5.9):
                    self.assertEqual(P.ControlLaw(float(limit), eighths).step(0, 0, limit + over, -200.0, 0), (0, False))


class Sender(unittest.TestCase):
    def test_absolute_levels_through_controller_rule(self):
        rng = random.Random(2)
        s, k, codes, ks = P.CodeSender(), 5, [], []
        for i in range(3000):
            if rng.random() < 0.1:
                k = rng.randrange(9)
            c = s.next(k, i * 50.0)
            s.acknowledged()
            self.assertTrue(2 <= c <= 11)                 # never 0 or 1
            codes.append(c)
            ks.append(k)
        for i, seen in enumerate(P.controller_view(codes)):
            if seen is None:
                continue
            self.assertLessEqual(seen, max(ks[max(0, i - 4):i + 1]))      # never above a recent request
            if i > 0 and ks[i] < min(ks[max(0, i - 4):i]):
                self.assertEqual(seen, ks[i])                              # a fall acts at once


def same(a, b):
    """Equal, with room for the last bit of floating-point functions that differ between computers."""
    if isinstance(a, dict):
        return isinstance(b, dict) and a.keys() == b.keys() and all(same(a[k], b[k]) for k in a)
    if isinstance(a, list):
        return isinstance(b, list) and len(a) == len(b) and all(same(x, y) for x, y in zip(a, b))
    if isinstance(a, float) and isinstance(b, float):
        return math.isclose(a, b, rel_tol=1e-9, abs_tol=1e-9)
    return a == b


class VectorsUpToDate(unittest.TestCase):
    def test_vectors_match_reference(self):
        import gen_vectors
        on_disk, fresh = load("vectors.json"), json.loads(json.dumps(gen_vectors.build()))
        self.assertEqual(sorted(on_disk), sorted(fresh))
        for k, v in fresh.items():
            self.assertTrue(same(on_disk[k], v), k + " in vectors.json is stale: run gen_vectors.py")


if __name__ == "__main__":
    unittest.main(verbosity=2)
