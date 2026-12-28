#!/usr/bin/env python3
"""Python reference for the app's protocol logic (a 1:1 port of Sources/Protocol/*.swift).

Pure Python 3 standard library. Every function here has a Swift twin with the same name in camelCase.
gen_vectors.py writes vectors.json from these functions; the Swift XCTests read the same file, so the
two implementations are checked against one set of numbers.

Sources of truth:
  docs/ble_protocol.md (protocol v1, display build 221122) and the r341 page wheelie-assist.html. page_trace.json
  holds the page's own answers (written by page_trace.mjs); test_protocol_ref.py replays them here.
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

LEAVE_ALONE = 0xFF               # the display skips a field with this value

def control_packet(light, assist, mode):
    """00D1, protocol v1, written with response. None leaves that field alone (0xFF)."""
    if light not in (None, 0, 1, False, True):
        raise ValueError("light")
    if assist is not None and not (0 <= assist <= 4):
        raise ValueError("assist")
    if mode is not None and not (0 <= mode <= 11):
        raise ValueError("mode")
    return bytes([0x00, 0xD1, LEAVE_ALONE if light is None else (1 if light else 0),
                  LEAVE_ALONE if assist is None else assist, LEAVE_ALONE if mode is None else mode, MARKER, 0, 0, 0, 0])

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
    """('accepted', 341, 345, 346 or 350 to 354) | ('other', n) | ('unknown', v). FAFA bytes 2..5 big-endian, as the reference page reads it."""
    if v in (341, 345, 346, 350, 351, 352, 353, 354):   # the last five are r350 with its five amp limits
        return ("accepted", v)
    if 300 <= v <= 399:
        return ("other", v)
    return ("unknown", v)

class AssistStepper:
    """The ride screen's assist buttons: one level per tap, no write within 200 ms after the last one was over, no
    step to +4 within 5 s after the bike left level 0 (at a standstill 0 to +4 within 4 s is the lock gesture). Why
    200 ms: see AssistStepper in BikeProtocol.swift."""
    MIN_GAP = 0.2
    LOCK_GUARD = 5.0
    def __init__(self):
        self.writing = False
        self.from_zero = False                             # the open write started at level 0
        self.last_end = None
        self.last_level = None
        self.last_at_zero = None
    def note(self, level, now):
        """For every level the bike reports."""
        if level == 0 or self.last_level == 0:             # at 0, or left it at some time since the last report
            self.last_at_zero = now
        self.last_level = level
    def finished(self, now):
        """The write of the level that step() gave is over: acknowledged, failed, or the connection has ended."""
        if self.from_zero:                                 # the bike left 0 during the write, so no later than now
            self.last_at_zero = now
        self.writing, self.from_zero, self.last_end = False, False, now
    def step(self, current, up, now):
        """The level to send, "ignore" or "refuse". After a level, taps are ignored until finished()."""
        self.note(current, now)
        target = current + 1 if up else current - 1
        if not (0 <= current <= 4 and 0 <= target <= 4):
            return "ignore"
        if self.writing or (self.last_end is not None and now - self.last_end < self.MIN_GAP):
            return "ignore"
        if target == 4 and self.last_at_zero is not None and now - self.last_at_zero < self.LOCK_GUARD:
            return "refuse"
        self.writing, self.from_zero = True, current == 0
        return target

class UnansweredWrites:
    """Writes that got no answer in time. The answer can still come. The display answers writes in the order it got
    them, so the next answer on a characteristic belongs to the oldest of these, not to a newer write."""
    def __init__(self):
        self.waiting = []
    def add(self, write, characteristic):
        self.waiting.append((characteristic, write))
    def answered(self, characteristic):
        """The late write this answer belongs to. None: the answer is for the write that is open now."""
        for i, (c, _) in enumerate(self.waiting):
            if c == characteristic:
                return self.waiting.pop(i)[1]
        return None
    def end(self):
        """The connection is over, so no answer will come any more. The writes that never got one."""
        writes, self.waiting = [w for _, w in self.waiting], []
        return writes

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

LIFT_TILT = 12.0          # degrees the front must be up before the lift is judged
CAL_MIN_TILT = 6.0
CAL_MIN_GYRO = 6.0        # degrees the gyro must have turned
CAL_MAX_AXIS_ERR = 20.0   # gravity axis and gyro axis must agree within this
CAL_SCALE = (0.5, 2.0)    # gyro angle / tilt angle of the lift

def accel_pitch(g0, axis, g):
    """Front-up angle of measured acceleration g relative to level g0, about the learned axis (degrees)."""
    a, n = normalized(g0), normalized(g)
    return math.atan2(dot(cross(a, n), axis), dot(a, n)) * DEG

def pitch_rate(axis, sign, omega_deg):
    return sign * dot(omega_deg, axis)

def lean_angle(axis, g):
    return math.asin(max(0.0, min(1.0, abs(dot(normalized(g), axis))))) * DEG

def calibrate(g0, g1, gyro, samples):
    """g0/g1: gravity at rest and with the front up; gyro: integrated deg over the lift; samples: [(acc, omega, dt)].
    Returns (calibration dict, None) or (None, reason)."""
    a, b = normalized(g0), normalized(g1)
    if math.acos(max(-1.0, min(1.0, dot(a, b)))) * DEG < CAL_MIN_TILT:
        return None, "tilt"
    axis = normalized(cross(a, b))
    turned = length(gyro)
    if turned < CAL_MIN_GYRO:
        return None, "gyro"
    about = dot(gyro, axis)
    err = math.acos(max(0.0, min(1.0, abs(about / turned)))) * DEG
    if err > CAL_MAX_AXIS_ERR:
        return None, "axis"
    sign = 1.0 if about >= 0 else -1.0
    lift = accel_pitch(a, axis, b)
    if not (CAL_SCALE[0] <= abs(about) / lift <= CAL_SCALE[1]):
        return None, "scale"
    f = PitchFilter()
    for acc, omega, dt in samples:
        f.update(dt, pitch_rate(axis, sign, omega), accel_pitch(a, axis, acc))
    if samples and not f.pitch > 0:
        return None, "negative"
    return {"axis": axis, "sign": sign, "lift": lift, "axisErr": err, "pitch": f.pitch if samples else lift}, None

# ---------------------------------------------------------------------------------------------------
# Port of wheelie-assist.html (r341): pitch filter, level rule, control law, code sender. Times in ms.

class PitchFilter:
    TAU_RATE, TRIM_TAU, TRIM_MAX = 0.05, 1.0, 1.5
    def __init__(self):
        self.pitch = 0.0
        self.rate = 0.0
    def reset(self, pitch):
        self.pitch = pitch
        self.rate = 0.0
    def update(self, dt, raw_rate, acc_angle):
        if not 0 < dt < 0.5:
            return
        self.rate += dt / (self.TAU_RATE + dt) * (raw_rate - self.rate)
        trim = max(-self.TRIM_MAX, min(self.TRIM_MAX, (acc_angle - self.pitch) / self.TRIM_TAU))
        self.pitch += (raw_rate + trim) * dt

PERCENT = [0, 12, 25, 38, 50, 62, 75, 88, 100]
MAX_LEVEL = 8

def level_rule(c, prev, full):
    if not c > 0:
        c = 0.0
    if c > 1:
        c = 1.0
    x = c * MAX_LEVEL
    f = math.floor(x)
    if prev is None or not prev >= 0:
        return min(MAX_LEVEL, f)
    if f < prev:
        return f
    if full and f > prev:
        return min(MAX_LEVEL, f)
    if x >= prev + 1.35:
        return min(MAX_LEVEL, math.floor(x - 0.35))
    return min(MAX_LEVEL, prev)

class ControlLaw:
    BAND, LOOK_UP, LOOK_DN, HARD, REARM_BELOW = 12.0, 0.30, 0.15, 6.0, 8.0
    REARM_MS, RISE_MS, STALL_MS, LOST_MS = 300.0, 500.0, 100.0, 300.0
    PITCH_MIN, PITCH_MAX, SIDE_DEG, SIDE_MS = -20.0, 60.0, 50.0, 400.0
    def __init__(self, limit=10.0, max_eighths=4):
        self.limit, self.max_eighths = limit, max_eighths
        self.k = None
        self.latch = self.fault = self.full = False
        self.fault_reason = ""
        self.low_since = self.side_since = self.rise_since = None
    def command(self, pitch, rate, now):
        pred = pitch + (self.LOOK_UP if rate > 0 else self.LOOK_DN) * rate
        margin = (self.limit - pred) / self.BAND
        x = max(0.0, min(1.0, margin)) * (self.max_eighths / 8.0)
        self.full = margin >= 1
        if pitch >= self.limit:
            x, self.full = 0.0, False
        if pitch >= self.limit + self.HARD:
            self.latch = True
        if self.latch:
            if pitch < self.REARM_BELOW:
                if self.low_since is None:
                    self.low_since = now
                if now - self.low_since >= self.REARM_MS:
                    self.latch, self.low_since = False, None
            else:
                self.low_since = None
            if self.latch:
                x, self.full = 0.0, False
        return x
    def set_level(self, x, now):
        k = level_rule(x, self.k, self.full)
        if self.k is not None and k <= self.k and x * 8 >= self.k + 1:
            if self.rise_since is None:
                self.rise_since = now
            if now - self.rise_since >= self.RISE_MS:
                k, self.rise_since = min(8, math.floor(x * 8)), None
        else:
            self.rise_since = None
        self.k = k
        return k
    def step(self, now, last_motion, pitch, rate, lean):
        """(level, stop)"""
        gap = math.inf if last_motion is None else now - last_motion
        if lean > self.SIDE_DEG and gap < self.STALL_MS:
            if self.side_since is None:
                self.side_since = now
            if now - self.side_since >= self.SIDE_MS:
                self.k = 0
                return 0, True
        else:
            self.side_since = None
        if self.fault:
            self.k, self.rise_since = 0, None
            return 0, False
        if gap >= self.LOST_MS:
            self.fault, self.fault_reason, self.k = True, "motion sensor stopped", 0
            return 0, False
        if not self.PITCH_MIN <= pitch <= self.PITCH_MAX:
            self.fault, self.fault_reason, self.k = True, "angle out of range", 0
            return 0, False
        if gap >= self.STALL_MS:
            self.k, self.rise_since = 0, None
            return 0, False
        return self.set_level(self.command(pitch, rate, now), now), False
    def preview(self, pitch, rate, now):
        return self.set_level(self.command(pitch, rate, now), now)
    @classmethod
    def ground_percent(cls, limit, max_eighths):
        return PERCENT[cls(limit, max_eighths).preview(0.0, 0.0, 0.0)]

class CodeSender:
    """Level k goes out as the codes k+2 and k+3, alternating; the controller uses the lower of the last two."""
    SLOT_MS, HOLD_MS = 50.0, 150.0
    def __init__(self):
        self.k = self.code = self.undo = None
        self.since = self.last = -1e12
        self.pending = False
    def ready(self, now):
        return not self.pending and now - self.last >= self.SLOT_MS
    def next(self, k, now):
        if not self.ready(now):
            return None
        k = min(max(k, 0), MAX_LEVEL)
        low, high = k + 2, k + 3
        code, level = low, k
        if self.code is not None and self.k is not None and k >= self.k:
            code, level = self.code, self.k
            if now - self.since >= self.HOLD_MS:
                code, level = (high if self.code == low else low), k
        self.undo = (self.k, self.code, self.since)
        if code != self.code:
            self.since = now
        self.k, self.code, self.last, self.pending = level, code, now, True
        return code
    def acknowledged(self):
        self.pending, self.undo = False, None
    def failed(self):
        if self.undo is not None:
            self.k, self.code, self.since = self.undo
            self.undo = None
        self.pending = False

def controller_view(codes):
    """What r341 does with a stream of codes: level = lower of the last two different codes - 2."""
    cur = prev = None
    out = []
    for c in codes:
        if c != cur:
            prev, cur = cur, c
        ok = cur is not None and prev is not None and 2 <= cur <= 11 and 2 <= prev <= 11
        out.append(min(cur, prev) - 2 if ok else None)
    return out

def median(xs):
    s = sorted(xs)
    n = len(s)
    if n == 0:
        return None
    return s[n // 2] if n % 2 else (s[n // 2 - 1] + s[n // 2]) / 2.0
