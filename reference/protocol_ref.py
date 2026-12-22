#!/usr/bin/env python3
"""Python reference for the app's protocol logic (a 1:1 port of Sources/Protocol/*.swift).

Pure Python 3 standard library. Every function here has a Swift twin with the same name in camelCase.
gen_vectors.py writes vectors.json from these functions; the Swift XCTests read the same file, so the
two implementations are checked against one set of numbers.

Sources of truth:
  docs/ble_protocol.md (protocol v1, display build 221122), control-test.html (proven 00D1 shape),
  wheelie_design.md section 4 (r340 encoding and page control law), wheelie_sim.py class Page340.
"""
import hashlib
import math

# ---------------------------------------------------------------------------------------------------
# BLE identifiers and packets

UUID_BASE = "-1212-EFDE-1523-785FEABCD123"
def full_uuid(short):
    return "0000" + short.upper() + UUID_BASE

MARKER = 1                       # byte 5: "app config sent this power cycle" (SuperDuper)
DEFAULT_KEY = bytes([0xFF] * 20)

def control_packet(light, assist, mode):
    """00D1, protocol v1. Always all fields valid; written with response by the app."""
    if light not in (0, 1, False, True):
        raise ValueError("light")
    if not (0 <= assist <= 4):
        raise ValueError("assist")
    if not (0 <= mode <= 11):
        raise ValueError("mode")
    return bytes([0x00, 0xD1, 1 if light else 0, assist, mode, MARKER, 0, 0, 0, 0])

def auth_response(challenge, key):
    if len(challenge) != 20 or len(key) != 20:
        raise ValueError("length")
    return hashlib.sha1(bytes(challenge) + bytes(key)).digest()

def parse_hex_key(text):
    """40 hex digits; spaces, colons, dashes and a leading 0x are ignored. Empty -> default key."""
    s = text.strip()
    if s.lower().startswith("0x"):
        s = s[2:]
    s = "".join(ch for ch in s if ch not in " :-\t\n")
    if s == "":
        return DEFAULT_KEY
    if len(s) != 40 or any(ch not in "0123456789abcdefABCDEF" for ch in s):
        return None
    return bytes.fromhex(s)

def selector(record_id):
    return bytes([(record_id >> 8) & 0xFF, record_id & 0xFF])

def packet_id(p):
    return (p[0] << 8) | p[1] if len(p) >= 2 else None

def u_le(p, off, n):
    v = 0
    for i in range(off + n - 1, off - 1, -1):
        v = (v << 8) | p[i]
    return v

def u_be(p, off, n):
    v = 0
    for i in range(off, off + n):
        v = (v << 8) | p[i]
    return v

def decode_record(p):
    """Decode one 10-byte v1 record (notification on 155E or history read from 155F).

    Confirmed (ble_protocol.md / SuperDuper): 0300 state, 0202 odometer, 0203 range, FAFA, FCFC.
    Inferred (controller CAN builders, record = CAN ID + data bytes): 0200 charge %, 0201 speed.
    Returns a dict with 'kind'; values that fail a plausibility check give kind 'invalid'.
    """
    if len(p) != 10:
        return {"kind": "invalid"}
    rid = packet_id(p)
    if rid == 0x0300:
        assist, light, mode = p[2], p[4], p[5]
        if assist > 4 or light > 1:
            return {"kind": "invalid"}
        return {"kind": "state", "assist": assist, "light": light == 1, "mode": mode}
    if rid == 0x0202:
        return {"kind": "odometer", "meters": u_le(p, 6, 4) * 100}
    if rid == 0x0203:
        return {"kind": "range", "km": p[8] | ((p[9] & 0x0F) << 8)}
    if rid == 0x0201:
        raw = u_le(p, 2, 2)                    # CAN 0x201 data[0..1] = speed word x 10 = 0.01 km/h
        kmh = raw / 100.0
        if kmh > 99.0:
            return {"kind": "invalid"}
        return {"kind": "speed", "kmh": kmh}
    if rid == 0x0200:
        pct = p[2]                             # CAN 0x200 data[0] = charge % (BMS 0x402)
        if pct > 100:
            return {"kind": "invalid"}
        return {"kind": "battery", "percent": pct}
    if rid == 0xFAFA:
        return {"kind": "versions", "controller": u_be(p, 2, 4), "bms": u_be(p, 6, 4)}
    if rid == 0xFCFC:
        return {"kind": "display", "stm": u_be(p, 2, 3), "variant": p[5] | (p[6] << 8)}
    return {"kind": "unknown", "id": rid}

def controller_version_status(v):
    """('r340', 340) | ('other', n) | ('unknown', v). The exact v1 encoding of FAFA is not established,
    so several plausible readings of the 32-bit value are tried; any reading of 340 counts as r340."""
    cands = [v & 0xFFFFFFFF, v & 0xFFFF, (v >> 16) & 0xFFFF,
             int.from_bytes((v & 0xFFFFFFFF).to_bytes(4, "big"), "little"),
             int.from_bytes((v & 0xFFFF).to_bytes(2, "big"), "little")]
    if 340 in cands:
        return ("r340", 340)
    for c in cands:
        if 300 <= c <= 399:
            return ("other", c)
    return ("unknown", v)

# ---------------------------------------------------------------------------------------------------
# Units and distance

METERS_PER_MILE = 1609.344

def kmh_to_mph(kmh): return kmh * 1000.0 / METERS_PER_MILE
def mps_to_kmh(mps): return mps * 3.6
def mps_to_mph(mps): return mps * 3600.0 / METERS_PER_MILE
def meters_to_miles(m): return m / METERS_PER_MILE
def meters_to_km(m): return m / 1000.0

def haversine_m(lat1, lon1, lat2, lon2):
    r = 6371008.8
    p1, p2 = math.radians(lat1), math.radians(lat2)
    dp, dl = p2 - p1, math.radians(lon2 - lon1)
    a = math.sin(dp / 2) ** 2 + math.cos(p1) * math.cos(p2) * math.sin(dl / 2) ** 2
    return 2 * r * math.asin(min(1.0, math.sqrt(a)))

class DistanceAccumulator:
    """GPS trip distance: fixes worse than 25 m are skipped; steps under 3 m are held until they add up."""
    MAX_ACC = 25.0
    MIN_STEP = 3.0
    def __init__(self):
        self.total = 0.0
        self.anchor = None
    def add(self, lat, lon, accuracy):
        if accuracy < 0 or accuracy > self.MAX_ACC:
            return 0.0
        if self.anchor is None:
            self.anchor = (lat, lon)
            return 0.0
        d = haversine_m(self.anchor[0], self.anchor[1], lat, lon)
        if d < self.MIN_STEP:
            return 0.0
        self.total += d
        self.anchor = (lat, lon)
        return d

class EnergyEstimator:
    """Wh per mile per assist level from battery % drops over GPS distance. 1 % = 8.5 Wh (estimate).
    The first drop only sets the baseline (the starting fraction of a percent is unknown). A rise in %
    re-bases. Distance travelled between two drops is shared out by assist level."""
    WH_PER_PCT = 8.5
    MIN_MILES = 0.5
    MIN_WH = 17.0                # two percent
    def __init__(self):
        self.wh = [0.0] * 5
        self.mi = [0.0] * 5
        self.seg = [0.0] * 5
        self.last = None
        self.primed = False
    def add_distance(self, level, miles):
        if 0 <= level <= 4 and miles > 0:
            self.seg[level] += miles
    def soc(self, pct):
        if self.last is None:
            self.last = pct
            return
        if pct < self.last:
            if self.primed:
                total = sum(self.seg)
                if total > 0:
                    e = (self.last - pct) * self.WH_PER_PCT
                    for i in range(5):
                        self.wh[i] += e * self.seg[i] / total
                        self.mi[i] += self.seg[i]
            self.primed = True
            self.seg = [0.0] * 5
            self.last = pct
        elif pct > self.last:
            self.seg = [0.0] * 5
            self.last = pct
            self.primed = False
    def wh_per_mile(self, level):
        if self.mi[level] >= self.MIN_MILES and self.wh[level] >= self.MIN_WH:
            return self.wh[level] / self.mi[level]
        return None
    def overall_wh_per_mile(self):
        w, m = sum(self.wh), sum(self.mi)
        if m >= self.MIN_MILES and w >= self.MIN_WH:
            return w / m
        return None
    def range_miles(self, level, pct):
        w = self.wh_per_mile(level)
        if w is None:
            w = self.overall_wh_per_mile()
        if w is None or w <= 0:
            return None
        return pct * self.WH_PER_PCT / w

# ---------------------------------------------------------------------------------------------------
# Vector maths and calibration (learns how the phone is mounted)

DEG = 180.0 / math.pi

def dot(a, b): return a[0] * b[0] + a[1] * b[1] + a[2] * b[2]
def cross(a, b): return (a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0])
def length(a): return math.sqrt(dot(a, a))
def normalized(a):
    n = length(a)
    return (a[0] / n, a[1] / n, a[2] / n) if n > 0 else (0.0, 0.0, 0.0)

CAL_MIN_TILT = 12.0       # degrees the front must be lifted in step 2
CAL_MIN_GYRO = 4.0        # degrees the gyro must have seen about the axis
CAL_MAX_AXIS_ERR = 20.0   # gravity axis and gyro axis must agree within this

def learn_axis(g0, g_lift, gyro_int):
    """g0: gravity direction with the bike level; g_lift: with the front lifted; gyro_int: integrated
    gyro vector (deg) over the lift. Returns (axis, sign) or (None, reason)."""
    a, b = normalized(g0), normalized(g_lift)
    tilt = math.acos(max(-1.0, min(1.0, dot(a, b)))) * DEG
    if tilt < CAL_MIN_TILT:
        return (None, "tilt")
    axis = normalized(cross(a, b))
    about = dot(gyro_int, axis)
    if abs(about) < CAL_MIN_GYRO:
        return (None, "gyro")
    gdir = normalized(gyro_int)
    err = math.acos(max(-1.0, min(1.0, abs(dot(gdir, axis))))) * DEG
    if err > CAL_MAX_AXIS_ERR:
        return (None, "axis")
    return (axis, 1.0 if about > 0 else -1.0)

def accel_pitch(g0, axis, g):
    """Front-up angle of measured gravity g relative to level g0, about the learned axis (degrees)."""
    a, n = normalized(g0), normalized(g)
    return math.atan2(dot(cross(a, n), axis), dot(a, n)) * DEG

def pitch_rate(axis, sign, omega_deg):
    return sign * dot(omega_deg, axis)

def lean_angle(axis, g):
    n = normalized(g)
    return math.asin(max(0.0, min(1.0, abs(dot(n, axis))))) * DEG

# ---------------------------------------------------------------------------------------------------
# r340 page: pitch filter, control law, code encoder (wheelie_design.md 4.1 and 4.3; Page340)

class PitchFilter:
    def __init__(self, tau_rate=0.05, trim_tau=1.0, trim_max=1.5):
        self.tau_rate, self.trim_tau, self.trim_max = tau_rate, trim_tau, trim_max
        self.pitch = 0.0
        self.rate = 0.0
    def reset(self, pitch):
        self.pitch = pitch
        self.rate = 0.0
    def update(self, dt, raw_rate, acc_angle):
        if dt <= 0 or dt > 0.5:
            return
        a = dt / (self.tau_rate + dt)
        self.rate += a * (raw_rate - self.rate)                 # 50 ms low-pass for the control law
        trim = (acc_angle - self.pitch) / self.trim_tau
        trim = max(-self.trim_max, min(self.trim_max, trim))    # accelerometer moves the angle <= 1.5 deg/s
        self.pitch += (raw_rate + trim) * dt                    # gyro-led

class ControlLaw:
    """Progressive fade with rate damping. Levels 0..8 (12.5 % each).
    limit: power is zero at and above it; band: the fade starts band degrees below it.
    top_snap: app deviation from Page340 - once the fade is fully released (c == max power) the level
    returns to the top level for that max power. Without it the 0.35 hysteresis can never climb back to
    an integer top (for example 4 at 50 %), so the rider would silently lose one level after the first fade."""
    HYST = 0.35
    HARD = 6.0
    REARM_BELOW = 8.0
    REARM_HOLD = 0.3
    def __init__(self, limit=16.0, band=12.0, look_up=0.30, look_dn=0.15, cmax=0.5, top_snap=True):
        self.limit, self.band, self.look_up, self.look_dn, self.cmax = limit, band, look_up, look_dn, cmax
        self.top_snap = top_snap
        self.k = 8
        self.c = cmax
        self.latch = False
        self.low_since = None
    def reset(self):
        self.k = 8
        self.latch = False
        self.low_since = None
    def top(self):
        return min(8, int(math.floor(self.cmax * 8.0 + 1e-9)))
    def step(self, t, pitch, rate):
        cut = self.limit
        look = self.look_up if rate > 0 else self.look_dn
        pred = pitch + look * rate
        c = (cut - pred) / self.band
        if pitch >= cut:
            c = 0.0
        if pitch >= cut + self.HARD:
            self.latch = True
        if self.latch:
            if pitch < self.REARM_BELOW:
                if self.low_since is None:
                    self.low_since = t
                if t - self.low_since > self.REARM_HOLD:
                    self.latch = False
            else:
                self.low_since = None
            c = 0.0
        self.c = max(0.0, min(1.0, c)) * self.cmax
        x = self.c * 8.0
        if x < self.k:
            self.k = int(math.floor(x))
        else:
            if x >= self.k + 1 + self.HYST:
                self.k = min(8, int(math.floor(x - self.HYST)))
            if self.top_snap and x >= self.cmax * 8.0 - 1e-9 and self.k < self.top():
                self.k = self.top()
        return self.k

class CodeEncoder:
    """Level k (0..8) goes out as codes k+2 and k+3, alternating every >= 150 ms; the lower code first
    after a level change. The controller uses the lower of the last two distinct codes."""
    HB = 0.150
    def __init__(self, fast_fall=True):
        self.fast_fall = fast_fall
        self.last_code = None
        self.last_flip = -1.0
        self.k_sent = None
    def reset(self):
        self.__init__(self.fast_fall)
    def next(self, t, k):
        """fast_fall: app deviation from Page340. When the level falls and the last code is the upper code
        of the new pair, Page340 keeps it until the next 150 ms flip, so a one-level fall can wait 150 ms.
        The app sends the new lower code at once; the controller then sees min(new, old) = the new level.
        Skipping the hold on a fall cannot raise power (the new code is lower than everything recent)."""
        base = k + 2
        last = self.last_code
        falling = self.k_sent is not None and k < self.k_sent
        if last is None or last < base or last > base + 1 or (self.fast_fall and falling and last != base):
            code = base
        elif t - self.last_flip >= self.HB - 1e-9:
            code = base + 1 if last == base else base
        elif self.k_sent is not None and k > self.k_sent and last == base:
            code = base + 1
        else:
            code = last
        if code != last:
            self.last_flip = t
        self.last_code = code
        self.k_sent = k
        return code

def controller_view(codes):
    """What r340 does with a stream of distinct codes: level = lower of the last two distinct codes - 2."""
    cur = prev = None
    out = []
    for c in codes:
        if c != cur:
            prev, cur = cur, c
        if cur is not None and prev is not None and 2 <= cur <= 11 and 2 <= prev <= 11:
            out.append(min(cur, prev) - 2)
        else:
            out.append(None)
    return out

class SafetyMonitor:
    """Per 50 ms tick. Returns 'ok', 'zero' (send level 0 this tick) or ('latch', reason)."""
    STALL_ZERO = 0.10
    STALL_LATCH = 0.30
    LEAN_LIMIT = 50.0
    LEAN_HOLD = 0.4
    PITCH_MIN = -20.0
    PITCH_MAX = 60.0
    def __init__(self):
        self.lean_since = None
    def reset(self):
        self.lean_since = None
    def evaluate(self, now, last_motion, pitch, lean):
        age = now - last_motion
        if age > self.STALL_LATCH:
            return ("latch", "motion sensor stalled")
        if pitch < self.PITCH_MIN or pitch > self.PITCH_MAX:
            return ("latch", "pitch out of range")
        if lean > self.LEAN_LIMIT:
            if self.lean_since is None:
                self.lean_since = now
            if now - self.lean_since >= self.LEAN_HOLD:
                return ("latch", "bike on its side")
        else:
            self.lean_since = None
        if age > self.STALL_ZERO:
            return "zero"
        return "ok"

def median(xs):
    s = sorted(xs)
    n = len(s)
    if n == 0:
        return None
    return s[n // 2] if n % 2 else (s[n // 2 - 1] + s[n // 2]) / 2.0
