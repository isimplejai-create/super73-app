#!/usr/bin/env python3
"""Writes vectors.json next to this file from protocol_ref.py (packets, sign-in, records, units, energy, buttons).
The wheelie logic is checked against page_trace.json instead, which holds the reference page's own answers. The Swift tests (Tests/VectorTests.swift)
read the same file, so Swift and Python are checked against one set of numbers.

Run:  python3 reference/gen_vectors.py
"""
import json
import os
import random
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import protocol_ref as P  # noqa: E402

HERE = os.path.dirname(os.path.abspath(__file__))


def hx(b):
    return bytes(b).hex()


def control_vectors():
    good, bad = [], []
    for light in (0, 1):
        for assist in range(5):
            for mode in (0, 1, 2, 7, 11):
                good.append({"light": light, "assist": assist, "mode": mode,
                             "hex": hx(P.control_packet(light, assist, mode))})
    for light, assist, mode in [(1, None, None), (0, None, None), (None, 0, None), (None, 3, None), (None, None, 0),
                                (None, None, 5), (1, None, 6)]:
        good.append({"light": light, "assist": assist, "mode": mode, "hex": hx(P.control_packet(light, assist, mode))})
    for light, assist, mode in [(0, 5, 0), (0, 255, 1), (1, 4, 12), (0, 0, 255), (0, -1, 0), (0, 0, -1)]:
        bad.append({"light": light, "assist": assist, "mode": mode})
    return good, bad


def auth_vectors():
    rng = random.Random(7)
    out = []
    keys = [P.DEFAULT_KEY, bytes(range(20)), bytes(rng.randrange(256) for _ in range(20))]
    challenges = [bytes(20), bytes([0xFF] * 20), bytes(range(20, 40)),
                  bytes(rng.randrange(256) for _ in range(20)), bytes(rng.randrange(256) for _ in range(20))]
    for k in keys:
        for c in challenges:
            out.append({"challenge": hx(c), "key": hx(k), "response": hx(P.auth_response(c, k))})
    return out


def hexkey_vectors():
    texts = ["", "   ", "ff" * 20, "FF" * 20, "0x" + "00" * 20, ":".join(["a5"] * 20),
             " ".join(["01 23 45 67 89 ab cd ef 01 23 45 67 89 ab cd ef 01 23 45 67"]),
             "ff" * 19, "ff" * 21, "zz" * 20, "f" * 39]
    out = []
    for t in texts:
        k = P.parse_hex_key(t)
        out.append({"text": t, "key": None if k is None else hx(k)})
    return out


def record_vectors():
    raw = [
        "0202004200004735 0000",          # physical V1 validation: 13,639 x 100 m
        "02030000000000003900",          # range 57 km
        "02030000000000003902",          # range with high nibble
        "03000301010100000000",          # assist 3, light 1, mode 1
        "03000400000500000000",          # assist 4, light 0, mode 5 (wheelie code echoed)
        "03000500000000000000",          # assist 5: invalid
        "03000102010000000000",          # light 2: invalid
        "0201c409000000000000",          # 0x09c4 = 2500 -> 25.00 km/h (inferred)
        "02010000000000000000",          # standing
        "0201ffff000000000000",          # 655.35 km/h: implausible -> invalid
        "02005a00000000000000",          # 90 %
        "02006500000000000000",          # 101 %: invalid
        "fafa00000155000000a1",          # controller 341
        "fafa00000159000000a1",          # controller 345
        "fafa0000015a000000a1",          # controller 346
        "fafa00000154000000a1",          # controller 340
        "fafa00000000 00000000",         # nothing yet
        "fcfc000136e600080001",          # stm 0x000136, variant 0x00e6 = 230
        "00d0030001500a000000",          # v2 record: unknown on v1
        "0300030101",                    # short: invalid
    ]
    out = []
    for r in raw:
        b = bytes.fromhex(r.replace(" ", ""))
        d = P.decode_record(b)
        v = {"hex": hx(b)}
        v.update(d)
        out.append(v)
    return out


def version_vectors():
    vals = [341, 345, 346, 344, 347, 833, 340, 339, 342, 338, 310, 0, 0x01550000, 0x5501, 0x00005501, 0x0000FFFF, 0x12345678, 0x0153, 399, 400, 299]
    out = []
    for v in vals:
        s, n = P.controller_version_status(v)
        out.append({"value": v, "status": s, "number": n})
    return out


def unit_vectors():
    out = []
    for kmh in (0.0, 1.0, 25.0, 32.18688, 50.0, 80.0):
        out.append({"kmh": kmh, "mph": P.kmh_to_mph(kmh)})
    mps = []
    for v in (0.0, 1.0, 4.4704, 13.4112):
        mps.append({"mps": v, "kmh": P.mps_to_kmh(v), "mph": P.mps_to_mph(v)})
    meters = [{"m": m, "mi": P.meters_to_miles(m), "km": P.meters_to_km(m)} for m in (0.0, 1609.344, 1363900.0, 500.0)]
    return out, mps, meters


def haversine_vectors():
    pts = [(33.8583, -118.0648, 33.8583, -118.0648), (33.8583, -118.0648, 33.8683, -118.0648),
           (33.8583, -118.0648, 33.8583, -118.0548), (0.0, 0.0, 0.0, 1.0), (51.5, -0.12, 48.85, 2.35)]
    return [{"lat1": a, "lon1": b, "lat2": c, "lon2": d, "meters": P.haversine_m(a, b, c, d)} for a, b, c, d in pts]


def distance_vector():
    rng = random.Random(3)
    lat, lon = 33.8583, -118.0648
    fixes = []
    for i in range(60):
        acc = rng.choice([5.0, 8.0, 12.0, 40.0, -1.0, 15.0])
        lat += rng.uniform(-0.00002, 0.00008)
        lon += rng.uniform(-0.00002, 0.00006)
        fixes.append([lat, lon, acc])
    acc = P.DistanceAccumulator()
    steps = [acc.add(a, b, c) for a, b, c in fixes]
    return {"fixes": fixes, "steps": steps, "total": acc.total}


def energy_vector():
    rng = random.Random(11)
    e = P.EnergyEstimator()
    events = []
    soc = 90
    level = 2
    for i in range(400):
        if rng.random() < 0.05:
            level = rng.choice([0, 1, 2, 3, 4])
        miles = rng.uniform(0.0, 0.02)
        events.append({"type": "dist", "level": level, "miles": miles})
        e.add_distance(level, miles)
        if rng.random() < 0.06:
            soc = soc - 1 if rng.random() < 0.9 else soc + 1
            events.append({"type": "soc", "pct": soc})
            e.soc(soc)
    ranges = [{"level": lv, "pct": p, "miles": e.range_miles(lv, p)} for lv in range(5) for p in (10, 50, 90)]
    return {"events": events, "whPerMile": [e.wh_per_mile(i) for i in range(5)],
            "overall": e.overall_wh_per_mile(), "range": ranges}


def stepper_vector():
    """Taps on the assist buttons: 300 random ones, then climbs from level 0 to +4. A write takes a while, one in ten
    fails, and the bike's level follows when the write is over, or for some writes already before that. "done" is when
    the write was over, on the first tap after it; "ok" says whether the bike took the level. All gaps are multiples of
    0.07 s, so no tap falls exactly on the 0.2 s or the 5 s limit, where rounding would decide."""
    rng = random.Random(17)
    st, events = P.AssistStepper(), []
    level, now, write = 0, 100.0, None

    def tap(gap, up, display=None, slow=False):
        nonlocal level, now, write
        now = round(now + gap, 3)
        done = ok = None
        if write is not None and write["end"] <= now:
            done, ok = write["end"], write["ok"]
            if ok:
                level = write["level"]
                st.note(level, done)
            st.finished(done)
            write = None
        elif write is not None and write["early"]:
            level = write["level"]                         # the bike reports the new level before the write is over
        if display is not None:
            level = display                                # the rider uses the display
        r = st.step(level, up, now)
        events.append({"now": now, "level": level, "up": up, "result": str(r), "done": done, "ok": ok})
        if isinstance(r, int):
            took = rng.choice([0.03, 0.06, 0.12, 0.19, 0.52, 1.53])
            ok = rng.random() < 0.9
            write = {"end": round(now + took, 3), "level": r, "ok": ok, "early": ok and rng.random() < 0.5}
            if slow:                                       # reported at once, over only much later
                write.update(end=round(now + 1.53, 3), ok=True, early=True)

    for _ in range(300):
        gap = rng.choice([0.07, 0.14, 0.28, 0.42, 1.05, 3.01])
        tap(gap, rng.random() < 0.65, rng.randrange(5) if rng.random() < 0.05 else None)
    for i in range(20):
        if i % 2 == 0:
            tap(10.01, True, display=0, slow=i % 4 == 0)   # leaves 0 with the button
        else:
            tap(10.01, False, display=0)
            tap(10.01, True, display=1)                    # leaves 0 on the display, 10 s after the app saw it there
        while level != 4:
            tap(rng.choice([0.28, 0.49, 0.7]), True)
    return events


def build():
    good, bad = control_vectors()
    units, mps, meters = unit_vectors()
    v = {
        "controlPackets": good,
        "controlRejects": bad,
        "auth": auth_vectors(),
        "hexKeys": hexkey_vectors(),
        "records": record_vectors(),
        "versions": version_vectors(),
        "units": units,
        "mps": mps,
        "meters": meters,
        "haversine": haversine_vectors(),
        "distance": distance_vector(),
        "energy": energy_vector(),
        "assistSteps": stepper_vector(),
    }
    return v


def main():
    v = build()
    path = os.path.join(HERE, "vectors.json")
    with open(path, "w") as f:
        json.dump(v, f, indent=1, sort_keys=True)
    print("wrote", path, "(%d bytes)" % os.path.getsize(path))


if __name__ == "__main__":
    main()
