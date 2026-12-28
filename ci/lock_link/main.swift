// Runs the real LockRunner, and the real addition to BikeLink.swift, against stand-ins (ci/lock_link.sh).
import Foundation
var bad = 0
func check(_ ok: Bool, _ what: String) { print(ok ? "ok   " : "WRONG", what); if !ok { bad += 1 } }
func spin(_ s: Double) { RunLoop.main.run(until: Date(timeIntervalSinceNow: s)) }
func ask(_ l: BikeLink, _ n: Int, _ wait: Double = 0.8) -> (LockCode.Answer?, Double, Int, Bool?) {
    var a: LockCode.Answer?, took = -1.0, count = 0, late: Bool?
    l.writeCodeLevel(n, done: { a = $0; took = $1; count += 1 }, late: { late = $0 }); spin(wait); return (a, took, count, late) }
// The link
var l = BikeLink(); var r = ask(l, 3); check(r.0 == .confirmed && abs(r.1 - 0.05) < 0.01 && r.2 == 1, "an idle link writes at once, and says how long the write took")
l = BikeLink(); l.isIdle = false; let t0 = l.now(); l.queue.asyncAfter(deadline: .now() + 0.2) { l.isIdle = true }
r = ask(l, 3); check(r.0 == .confirmed && l.writes[0].1 - t0 > 0.19 && r.1 < 0.07, "a busy link writes when it is free, and the wait is not counted")
l = BikeLink(); l.isIdle = false; r = ask(l, 3); check(r.0 == .notSent && l.writes.isEmpty && !l.stepper.writing && r.2 == 1, "busy for longer than 0.4 s: nothing is written, no write stays open")
l = BikeLink(); l.isIdle = false; l.queue.asyncAfter(deadline: .now() + 0.1) { l.wheelieActive = true; l.isIdle = true }
r = ask(l, 3); check(r.0 == .notSent && l.writes.isEmpty, "the wheelie assist began while it waited")
l = BikeLink(); l.isIdle = false; l.queue.asyncAfter(deadline: .now() + 0.1) { l.control.assist = 0; l.isIdle = true }
r = ask(l, 3); check(r.0 == .notSent && l.writes.isEmpty, "the level changed while it waited")
l = BikeLink(); r = ask(l, 4); check(r.0 == .notSent && l.writes.isEmpty, "two levels at once")
l = BikeLink(); l.end = .failed; r = ask(l, 3); check(r.0 == .failed && !l.stepper.writing, "failed")
l = BikeLink(); l.end = .noAnswer; r = ask(l, 3, 0.08); check(r.0 == .noAnswer && l.stepper.writing, "no answer: the write stays open"); spin(0.1); check(!l.stepper.writing, "until it comes late")
// The runner
var now = 100.0, level = 2, ready = true, sent: [Int] = []
func fresh() -> LockRunner { now = 100; level = 2; ready = true; sent = []
    let l = LockRunner(); l.clock = { now }; l.bike = { LockCode.Bike(isReady: ready, build: "221122", version: .accepted) }
    l.send = { n, d, _ in sent.append(n); level = n; l.heard(level: n); d(.confirmed, 0.05) }; l.heard(level: level); return l }
func pass(_ l: LockRunner, _ s: Double) { for i in 0..<Int(s/0.05) { now += 0.05; if i % 20 == 0 { l.heard(mph: 0, from: .display, at: now); if ready { l.heard(mA: -300, at: now) } }; l.look() } }
MainActor.assumeIsolated {
    var l = fresh(); l.openPage(l.newPage()); pass(l, 6); check(l.start(.unlock), "starts with the headlight on")
    while level != 4 { pass(l, 0.05) }
    ready = false; l.look(); check(l.report?.stop == .block(.notConnected), "link lost at +4")
    pass(l, 1); ready = true; l.look(); l.heard(level: 4); pass(l, 4)
    check(l.report?.lines.contains { $0.contains("may not be at level 0") } == true && l.report?.now(level: 4) != nil, "the warning is still there after it came back")
    check(l.start(.unlock) && l.report == nil, "a new start puts it away"); pass(l, 12); check(l.report?.stop == nil && level == 0, "and ends at 0")
    ready = false; l.look(); check(l.report == nil, "sent is forgotten with the link"); check(UIApplication.shared.open == 0, "no background task is left")
    l = fresh(); let a = l.newPage(), b = l.newPage(); l.openPage(a); pass(l, 6); l.leavePage(a); l.openPage(b); l.leavePage(a)
    _ = l.start(.unlock); pass(l, 0.7); l.leavePage(b); pass(l, 5); check(l.report?.stop == .cancelled && level == 0, "Back on the new page cancels, although the old one said goodbye late")
}
MainActor.assumeIsolated {
    let l = fresh(); var asked = 0; l.askLink = { asked += 1; $0(false) }
    l.openPage(l.newPage()); spin(0.6); check(asked > 1, "an open page asks the link again and again")
    l.isInFront = false; asked = 0; spin(0.6); check(asked == 0, "not in the background, where a ride keeps the app running")
    l.isInFront = true; spin(0.6); check(asked > 0, "and again in front")
}
print(bad == 0 ? "ALL OK" : "\(bad) WRONG"); exit(bad == 0 ? 0 : 1)
