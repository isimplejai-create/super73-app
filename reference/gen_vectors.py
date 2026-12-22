#!/usr/bin/env python3
"""Writes vectors.json next to this file from protocol_ref.py. The Swift tests (Tests/VectorTests.swift)
read the same file, so Swift and Python are checked against one set of numbers.

Run:  python3 reference/gen_vectors.py
"""
import json
import math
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
        "fafa00000154000000a1",          # controller 340
        "fafa00000153000000a1",          # controller 339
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
    vals = [340, 339, 338, 310, 0, 0x01540000, 0x5401, 0x00005401, 0x0000FFFF, 0x12345678, 0x0153, 399, 400, 299]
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


def rot(v, axis, deg):
    """Rodrigues rotation of v about unit axis by deg."""
    a = math.radians(deg)
    k = P.normalized(axis)
    c, s = math.cos(a), math.sin(a)
    kx = P.cross(k, v)
    kd = P.dot(k, v)
    return tuple(v[i] * c + kx[i] * s + k[i] * kd * (1 - c) for i in range(3))


def calibration_vectors():
    out = []
    mounts = [((0.0, -1.0, 0.0), (1.0, 0.0, 0.0)),        # portrait, upright
              ((0.0, 0.0, -1.0), (0.0, 1.0, 0.0)),        # flat
              ((-1.0, 0.0, 0.0), (0.0, 0.0, 1.0)),        # landscape
              (P.normalized((0.3, -0.8, -0.5)), P.normalized((0.9, 0.1, 0.4)))]
    for g0, ax in mounts:
        ax = P.normalized(P.cross(P.cross(g0, ax), g0))   # make the pitch axis perpendicular to gravity
        for lift, gyro_scale, noise in [(20.0, 1.0, (0, 0, 0)), (14.0, 1.0, (0.5, -0.3, 0.2)),
                                         (8.0, 1.0, (0, 0, 0)), (20.0, 0.1, (0, 0, 0)),
                                         (20.0, 1.0, (12.0, 9.0, -10.0))]:
            # The device rotates by +lift about ax; gravity seen in the device frame turns by -lift.
            g_lift = rot(g0, ax, -lift)
            gyro = tuple(ax[i] * lift * gyro_scale + noise[i] for i in range(3))
            axis, sign = P.learn_axis(g0, g_lift, gyro)
            v = {"g0": list(g0), "gLift": list(g_lift), "gyro": list(gyro), "ok": axis is not None}
            if axis is not None:
                v["axis"] = list(axis)
                v["sign"] = sign
                v["reason"] = ""
                probe = []
                for ang in (-10.0, 0.0, 5.0, 15.0, 30.0):
                    g = rot(g0, ax, -ang)
                    probe.append({"g": list(g), "pitch": P.accel_pitch(g0, axis, g), "lean": P.lean_angle(axis, g)})
                side = rot(g0, P.normalized(P.cross(ax, g0)), 60.0)
                probe.append({"g": list(side), "pitch": P.accel_pitch(g0, axis, side), "lean": P.lean_angle(axis, side)})
                v["probe"] = probe
                w = tuple(ax[i] * 30.0 for i in range(3))
                v["omega"] = list(w)
                v["rate"] = P.pitch_rate(axis, sign, w)
            else:
                v["reason"] = sign
            out.append(v)
    return out


def pitch_filter_vector():
    rng = random.Random(5)
    f = P.PitchFilter()
    f.reset(1.0)
    steps, pitch, rate = [], [], []
    true = 0.0
    for i in range(300):
        dt = rng.choice([0.01, 0.01, 0.011, 0.009, 0.02, 0.0, 0.6])
        r = 40.0 * math.sin(i * 0.05) + rng.uniform(-3, 3)
        true += r * max(0.0, min(dt, 0.5))
        acc = true + rng.uniform(-8, 8) + (15.0 if 100 < i < 150 else 0.0)   # acceleration error burst
        steps.append({"dt": dt, "rate": r, "acc": acc})
        f.update(dt, r, acc)
        pitch.append(f.pitch)
        rate.append(f.rate)
    return {"start": 1.0, "steps": steps, "pitch": pitch, "rate": rate}


def law_scenarios():
    rng = random.Random(9)
    scen = []

    def run(settings, traj):
        law = P.ControlLaw(limit=settings["limit"], band=settings["band"], look_up=settings["lookUp"],
                           look_dn=settings["lookDown"], cmax=settings["cmax"])
        levels, cs = [], []
        for s in traj:
            levels.append(law.step(s["t"], s["pitch"], s["rate"]))
            cs.append(law.c)
        return {"settings": settings, "steps": traj, "levels": levels, "c": cs}

    def traj_pull(peak_rate, dur=3.0, noise=0.0):
        t, th, w = 0.0, 0.0, peak_rate
        out = []
        while t < dur:
            out.append({"t": round(t, 6), "pitch": th + rng.uniform(-noise, noise), "rate": w + rng.uniform(-noise, noise)})
            w -= 90.0 * 0.05
            th = max(0.0, th + w * 0.05)
            if th == 0.0:
                w = 0.0
            t += 0.05
        return out

    def traj_over():
        out, t = [], 0.0
        for p in [0, 5, 10, 16, 22, 28, 30, 25, 18, 12, 7, 5, 4, 3, 3, 3, 3, 3, 3, 3, 3, 2, 0, 0, 0]:
            out.append({"t": round(t, 6), "pitch": float(p), "rate": 0.0 if p in (3, 0) else 40.0})
            t += 0.05
        return out

    def traj_hold():
        out, t = [], 0.0
        for i in range(80):
            p = 10.0 + 6.0 * math.sin(i * 0.15)
            out.append({"t": round(t, 6), "pitch": p, "rate": 6.0 * 0.15 / 0.05 * math.cos(i * 0.15)})
            t += 0.05
        return out

    base = {"limit": 16.0, "band": 12.0, "lookUp": 0.30, "lookDown": 0.15, "cmax": 0.5}
    scen.append(run(base, traj_pull(70.0)))
    scen.append(run(base, traj_over()))
    scen.append(run(base, traj_hold()))
    for cmax in (0.62, 0.75, 0.88, 1.0):
        s = dict(base, cmax=cmax, limit=22.0)
        scen.append(run(s, traj_pull(90.0, noise=2.0)))
        scen.append(run(s, traj_hold()))
    scen.append(run({"limit": 26.0, "band": 8.0, "lookUp": 0.45, "lookDown": 0.05, "cmax": 1.0}, traj_pull(110.0, noise=4.0)))
    return scen


def encoder_vector():
    rng = random.Random(13)
    enc = P.CodeEncoder()
    steps, codes = [], []
    t, k = 0.0, 8
    for i in range(400):
        t += rng.choice([0.05, 0.05, 0.05, 0.1, 0.049, 0.051])
        if rng.random() < 0.12:
            k = rng.randrange(9)
        steps.append({"t": round(t, 6), "k": k})
        codes.append(enc.next(round(t, 6), k))
    return {"steps": steps, "codes": codes}


def safety_vector():
    m = P.SafetyMonitor()
    steps, results = [], []
    seq = [(0.00, 0.00, 0, 0), (0.05, 0.04, 5, 3), (0.10, 0.05, 5, 3), (0.20, 0.05, 5, 3), (0.25, 0.24, 5, 55),
           (0.45, 0.44, 5, 55), (0.66, 0.65, 5, 55), (0.70, 0.69, 5, 10), (0.75, 0.74, 61, 10),
           (0.80, 0.79, -21, 10), (0.85, 0.84, 5, 10), (1.30, 0.84, 5, 10), (1.35, 1.34, 5, 51), (1.80, 1.79, 5, 51)]
    for now, last, pitch, lean in seq:
        r = m.evaluate(now, last, float(pitch), float(lean))
        steps.append({"now": now, "lastMotion": last, "pitch": float(pitch), "lean": float(lean)})
        results.append(r if isinstance(r, str) else r[0])
    return {"steps": steps, "results": results}


def main():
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
        "calibration": calibration_vectors(),
        "pitchFilter": pitch_filter_vector(),
        "controlLaw": law_scenarios(),
        "encoder": encoder_vector(),
        "safety": safety_vector(),
    }
    path = os.path.join(HERE, "vectors.json")
    with open(path, "w") as f:
        json.dump(v, f, indent=1, sort_keys=True)
    print("wrote", path, "(%d bytes)" % os.path.getsize(path))


if __name__ == "__main__":
    main()
