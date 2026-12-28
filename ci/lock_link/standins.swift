import Foundation

// Stand-ins for ci/lock_link.sh: what LockRunner uses of iOS, and what the addition to BikeLink.swift uses of build 8's part
// of that file. Only the behaviour that matters here: one operation at a time, and an answer after a while.

protocol ObservableObject: AnyObject {}
@propertyWrapper struct Published<T> {
    var wrappedValue: T
    init(wrappedValue: T) { self.wrappedValue = wrappedValue }
}
struct UIBackgroundTaskIdentifier: Equatable {
    var n: Int
    static let invalid = UIBackgroundTaskIdentifier(n: -1)
}
final class UIApplication {
    static let shared = UIApplication()
    var open = 0
    func beginBackgroundTask(withName: String, expirationHandler: (() -> Void)?) -> UIBackgroundTaskIdentifier {
        open += 1
        return .init(n: open)
    }
    func endBackgroundTask(_ t: UIBackgroundTaskIdentifier) { open -= 1 }
}
enum RideClock { static var now = 0.0 }

enum LinkEvent { case notice(String?) }
enum WriteEnd { case confirmed, failed, noAnswer }
struct ControlState { var assist: Int }

final class BikeLink {
    let queue = DispatchQueue(label: "link")
    var isReady = true, haveBikeState = true, telemetryOn = true, wheelieActive = false, isIdle = true
    var control = ControlState(assist: 2), stepper = AssistStepper()
    var writes: [(Int, Double)] = [], ack = 0.05, end = WriteEnd.confirmed
    var levelWriteOpen: Bool { stepper.writing }
    static let levelNotConfirmed = "The bike has not confirmed the new assist level."

    func now() -> Double { ProcessInfo.processInfo.systemUptime }
    func emit(_ e: LinkEvent) {}
    func levelWriteOver(_ ok: Bool) { stepper.finished(now: now()) }
    func writeControl(light: Bool?, assist: Int?, mode: Int?, done: @escaping (WriteEnd, Double) -> Void,
                      late: ((Bool) -> Void)? = nil) {
        precondition(isIdle && light == nil && mode == nil)
        writes.append((assist!, now()))
        isIdle = false
        let end = end
        queue.asyncAfter(deadline: .now() + ack) { [self] in
            isIdle = true
            if end == .confirmed { control.assist = assist! }
            done(end, ack * 1000)
            if end == .noAnswer { queue.asyncAfter(deadline: .now() + 0.05) { late?(true) } }
        }
    }
}
