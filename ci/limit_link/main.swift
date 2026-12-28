// The amp limit with the real link and the real wheelie controller (ci/limit_link.sh). Wired up as in AppModel.
import Foundation

var bad = 0
func check(_ ok: Bool, _ what: String) { print(ok ? "ok   " : "WRONG", what); if !ok { bad += 1 } }
func spin(_ s: Double) { RunLoop.main.run(until: Date(timeIntervalSinceNow: s)) }
@discardableResult func spin(atMost s: Double, until isDone: () -> Bool) -> Bool {
    let end = RideClock.now + s
    while !isDone() && RideClock.now < end { spin(0.01) }
    return isDone()
}

let bike = CBPeripheral.bike, link = BikeLink(), wheelie = WheelieController(link: link), limit = LimitRunner()
var phase = LinkPhase.starting, snap = WheelieSnapshot(), state = AmpLimit.State(), isSendingCode = false, isAway = false
/// Reads what belongs to the link's queue.
func on<T>(_ what: () -> T) -> T { link.queue.sync(execute: what) }
func codes(from i: Int) -> [Int] { on { bike.written[i...].map(\.code) } }
func count() -> Int { on { bike.written.count } }

limit.bike = {
    var b = LimitKnock.Bike(isReady: phase.isReady, isLockRunning: isSendingCode, isAway: isAway)
    if snap.mode.isActive { b.assist = .on } else if case .linkLost = snap.mode { b.assist = .lost }
    return b
}
limit.send = { link.writeLimitCode($0, done: $1) }
limit.ask = { LimitRunner.readVersion(link) }
limit.onState = { state = $0 }
link.onQueueDisconnect = { [weak wheelie] in wheelie?.linkDropped() }
wheelie.onSnapshot = { s in
    let isNew = s.mode != snap.mode
    snap = s
    if isNew { limit.look() }
}
link.onEvent = { e in
    switch e {
    case let .phase(p):
        phase = p
        if !p.isReady { limit.heard(version: nil) }
        limit.look()
    case let .record(.versions(controller, _), _): limit.heard(version: controller == 0 ? nil : Int(controller))
    default: break
    }
}
let look = Timer(timeInterval: 1, repeats: true) { _ in limit.look() }
RunLoop.main.add(look, forMode: .common)

for n in 350...354 { check(BikeProtocol.controllerVersionStatus(UInt32(n)) == .accepted(n), "\(n) is accepted") }
for n in [340, 342, 344, 347, 349, 355] { check(BikeProtocol.controllerVersionStatus(UInt32(n)) == .other(n), "\(n) is not") }

link.start(rememberedID: UUID(), key: BikeProtocol.defaultKey)
spin(0.05)
bike.switchOn()
check(!state.isOn, "grey before the version is read")
check(spin(atMost: 10) { state.isOn && state.step == 4 }, "the version is read, and the slider is live at Full")
check(count() == 0, "nothing was written by itself")

// What writeLimitCode refuses.
for code in [-1, 2, 12] {
    var got: LimitKnock.Answer?
    link.writeLimitCode(code) { got = $0 }
    spin(0.3)
    check(got == .notSent && count() == 0, "code \(code) does not leave")
}
var got: LimitKnock.Answer?
link.queue.async { link.beginWheelie() }
link.writeLimitCode(3) { got = $0 }
spin(0.2)
link.queue.async { link.endWheelie() }
check(got == .notSent && count() == 0, "nothing while the assist has the byte")

// A whole knock, down and up.
limit.choose(1)
check(state.wanted == 1 && state.step == 4 && state.note == "Sending.", "sending, and Full is still what is in force")
check(spin(atMost: 10) { state.step == 1 }, "15 A is reported")
check(codes(from: 0) == [0, 1, 6, 1, 10, 1] && on { bike.knocks } == [1], "by one knock")
check(state.note.hasPrefix("On."), "on")
on { bike.isThrottleOpen = true }
limit.choose(3)
spin(9)
check(state.step == 1 && state.note == AmpLimit.waits, "30 A waits for the throttle")
on { bike.isThrottleOpen = false }
check(spin(atMost: 5) { state.step == 3 }, "and comes when it is closed")

// A refused write, and a lost link.
on { bike.refuse = 2 }
limit.choose(0)
check(spin(atMost: 14) { state.step == 0 }, "10 A although two writes were refused")
var from = count()
limit.choose(1)
spin(atMost: 3) { count() == from + 2 }
spin(0.02)
CBCentralManager.last.drop()
check(spin(atMost: 2) { !state.isOn && state.step == 4 }, "link lost: grey, and no limit is claimed")
from = count()
check(spin(atMost: 10) { state.isOn }, "it comes back")
check(state.step == 4 && state.note.hasPrefix("Can't confirm"), "a knock was under way, so the first version it reads is not believed")
check(spin(atMost: 9) { state.step == 0 && state.note.hasPrefix("On.") }, "the app reads it again, and the bike still has its 10 A")
spin(2)
check(codes(from: from) == [0], "a 0 clears what was cut off, and nothing else is sent")

// The display says yes to the 1 between X and X + 4, and does not take it: the controller takes X, X + 4 for the assist's codes.
from = count()
limit.choose(1)
spin(atMost: 5) { count() == from + 3 }
on { bike.losesOne = true }
check(spin(atMost: 5) { on { bike.assist } == .locked }, "a lost 1: the assist is locked, and +4 would give no drive")
check(spin(atMost: 14) { on { bike.assist } == .idle }, "the app hears nothing of its limit and ends that with a 0")
check(state.step == 4 && !state.note.hasPrefix("On."), "no limit is claimed: \(state.note)")
from = count()
limit.choose(1)
check(spin(atMost: 10) { state.step == 1 } && codes(from: from) == [0, 1, 6, 1, 10, 1], "and the next choice works")

// The same on the way to Full: the bike says Full, as was asked for, and is locked all the same.
from = count()
limit.choose(4)
spin(atMost: 5) { count() == from + 2 }
on { bike.losesOne = true }
check(spin(atMost: 5) { on { bike.assist } == .locked }, "a lost 1 on the way to Full")
check(spin(atMost: 8) { on { bike.assist } == .idle } && codes(from: from).last == 0, "the 0 comes although the bike says what was asked for")

// MARK: The assist

wheelie.setVersionOK(true)
wheelie.setScreenAwake(true)
wheelie.setForeground(true)
wheelie.startMotion()
spin(0.3)
wheelie.beginCalibration()
spin(atMost: 3) { snap.calibrationStep?.hasPrefix("Now lift") == true }
CMMotionManager.turn = 30
spin(0.8)
CMMotionManager.turn = 0
spin(atMost: 3) { snap.calibrationDate != nil }
CMMotionManager.turn = -30
spin(0.8)
CMMotionManager.turn = 0
check(snap.calibrationDate != nil, "calibrated")

/// What a write waited for: codes of the knock, or build 8's own reading of a record, which it does every few seconds with or without a
/// limit and which STOP has always had to wait for.
struct Wait { var all = 0.0, reading = 0.0, readings = 0, codes = 0; var own: Double { all - reading } }
func wait(from: Double, to: Double) -> Wait {
    var w = Wait(all: to - from)
    for op in on({ bike.ops }) where op.to > from && op.from < to {
        if op.isByte { w.codes += 1 } else {
            w.readings += 1
            w.reading += min(op.to, to) - max(op.from, from)
        }
    }
    return w
}
func words(_ w: Wait) -> String { "\(Int(w.all * 1000)) ms, of them \(Int(w.reading * 1000)) for \(w.readings) steps of build 8's own reading" }

/// The longest time from ARM to the assist's first write, and from STOP to the 0.
var toArm = 0.0, toStop = 0.0
/// ARM at one moment of a knock. The wheelie screen would have ended the knock before; here ARM comes without any warning.
func arm(after seconds: Double) {
    spin(atMost: 15) { snap.blockers.isEmpty && snap.mode == .idle && state.isOn }
    limit.choose(state.step == 1 ? 0 : 1)
    spin(seconds)
    check(snap.blockers.isEmpty, "ARM is possible \(seconds) s into a knock")
    // On the queue, so that nothing can come between the mark and ARM.
    var mark = 0, t = 0.0
    wheelie.arm()
    on { (mark, t) = (bike.written.count, RideClock.now) }
    spin(1)
    let stream = on { Array(bike.written[mark...]) }
    let armed = wait(from: t, to: stream.first?.t ?? .infinity)
    toArm = max(toArm, armed.own)
    check(armed.codes <= 1, "ARM waited \(words(armed)), and for no more than the one code under way")
    check(stream.count > 4 && stream.first?.code == 5 && stream.allSatisfy { $0.code == 5 || $0.code == 6 },
          "from ARM on every write is the assist's: \(stream.map(\.code).prefix(6))")
    check(snap.mode == .armed && on { bike.assist } == .armed && !state.isOn && state.note == AmpLimit.assistRuns, "armed, and the slider is off")
    var stop = 0
    on { (stop, t) = (bike.written.count, RideClock.now) }
    wheelie.stop()
    spin(1)
    let end = on { Array(bike.written[stop...]) }
    toStop = max(toStop, wait(from: t, to: end.first { $0.code == 0 }?.t ?? .infinity).own)
    check(on { bike.assist } == .idle && on { bike.inForce } == 4, "stopped, and Full stays")
    check(!end.contains { $0.code == 1 } && !state.note.hasPrefix("On."), "nothing of the knock comes after it, and no limit is claimed")
}
for t in [0.0, 0.03, 0.3, 0.52, 0.8, 1.02, 1.3, 1.51, 1.8, 2.02, 2.3, 2.6] { arm(after: t) }
check(toArm < 0.09, "ARM never waited for the knock: \(Int(toArm * 1000)) ms at most, a write takes 40")
check(toStop < 0.09, "nor did STOP: \(Int(toStop * 1000)) ms at most")

// STOP can be tapped without ARM too. At the end twice with a reading of build 8's in its way, once without any knock.
for (t, reads) in [(0.02, false), (0.55, false), (1.03, false), (1.54, false), (0.55, true), (0, true)] {
    spin(atMost: 15) { snap.mode == .idle && state.isOn }
    if t > 0 { limit.choose(state.step == 1 ? 0 : 1) }
    spin(t)
    if reads { spin(atMost: 1) { on { link.isIdle } } }
    var mark = 0, began = 0.0
    on {
        if reads { link.readHistory(RecordID.state) { _ in } }
        (mark, began) = (bike.written.count, RideClock.now)
    }
    wheelie.stop()
    spin(1)
    let end = on { Array(bike.written[mark...]) }
    let zero = wait(from: began, to: end.first { $0.code == 0 }?.t ?? began + 9)
    check(zero.own < 0.09 && zero.codes <= 1 && !end.contains { $0.code == 1 || $0.code > 2 }, "STOP alone, \(t) s into a knock: 0 after \(words(zero)), and nothing after it")
    if reads { check(zero.readings > 1 && zero.reading > 0.09, "that is what makes STOP late, with a knock or without one") }
}
check(spin(atMost: 12) { state.isOn && state.note == "Full. No limit is on." }, "the app reads the version again and says Full")

// The page goes, or a lock code begins: a 0, at once or after it.
from = count()
limit.choose(2)
spin(atMost: 3) { count() == from + 3 }
isAway = true
limit.look()
spin(1)
check(codes(from: from) == [0, 1, 5, 0], "the page is left: a 0, and no more")
isAway = false
spin(1.5)
from = count()
limit.choose(2)
spin(atMost: 3) { count() == from + 3 }
isSendingCode = true
limit.look()
spin(1)
check(codes(from: from) == [0, 1, 5], "a lock code: nothing beside it")
isSendingCode = false
limit.look()
spin(1)
check(codes(from: from) == [0, 1, 5, 0], "and a 0 after it")

// Another firmware.
on { bike.version = { _ in 346 } }
CBCentralManager.last.drop()
spin(6)
from = count()
limit.choose(1)
spin(3)
check(phase.isReady && !state.isOn && state.note == AmpLimit.needsFirmware && count() == from, "r346: grey, and nothing is sent")

print(bad == 0 ? "ALL OK" : "\(bad) WRONG")
exit(bad == 0 ? 0 : 1)
