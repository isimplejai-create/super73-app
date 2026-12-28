// Pictures for the build machine. This file is empty on a phone: the demo cannot be reached there.
#if targetEnvironment(simulator)
import SwiftUI

/// `-demo bike` on the command line shows the real screens with fixed readings (ci/demo_states.txt). The clock stands
/// still, and nothing is sent, read or looked for.
enum Demo: String {
    case bike, plus4, power, battery, apart, opening
    case disconnected, connecting, noReading, lowBattery, charging, under
    case link, locationOff
    /// The riding page: opened standing, riding, with a turn ahead, from above, without a network, without location, with a
    /// finger on the numbers, and in a tunnel.
    case roadParked, roadMoving, roadGoing, roadSatellite, roadNoSignal, roadDenied, roadTouched, roadOld
    /// A destination that is set while standing, a map that was dragged away, and a bike that says nothing.
    case roadRoute, roadCentre, roadNoReading
    /// A route that begins further on, and one that never came.
    case roadJoin, roadNoRoute
    /// The amp limit: 15 A in force, being sent, not reported yet, a higher one that waits for the throttle, and no word from the bike.
    /// Grey it is on every other picture of the page.
    case roadLimit, roadLimitSending, roadLimitWaiting, roadLimitThrottle, roadLimitUnsure
    /// A picked spot, and a search with made-up answers.
    case spot, search
    /// A ride from the list: with its path, from before there were paths, with a finger in a tunnel, and with a finger on its amps.
    case ridePath, ridePathOld, ridePathGap, ridePathDot
    /// The last ride ended by itself.
    case rideEnded
    /// No picture: what Apple answers to real questions about ways, in words. RouteCheck runs.
    case routeCheck
    /// A long answer from the bike.
    case notice
    case controller, rides, wheelie
    /// After a disconnect: what stays says where it is from.
    case oldRides, oldController
    /// The wheelie screen itself, with ARM and STOP, and a connection that failed with a long reason from iOS.
    case wheelieMain, failed
    /// As it looks while the assist runs, and after a fault. Nothing is armed: there is no bike and no sensor here.
    case wheelieArmed, wheelieFaulted
    /// Armed, with the firmware that has the amp limit.
    case wheelieFull
    /// No picture: LoopTiming runs, on the wheelie screen, on the bike, and on the riding page.
    case timing
    case noRides, underway, ridesList, undo, energy
    case settings, locationDenied, key, wheelieSettings, parkLock, diagnostics
    case connect, signInRefused, bluetoothOff
    /// The buttons for the lock and the cap: ready, in the middle of a code, after it, after a stop, and not possible.
    case lockReady, lockRunning, lockSent, lockStopped, lockRefused
    /// The link was lost at +4 and came back by itself.
    case lockLost

    static let asked = UserDefaults.standard.string(forKey: "demo").flatMap(Demo.init)

    /// Where the clock stands: the latest reading is 25.7 A at 49.27 V, as in the mockup's picture.
    private static let now = 117.6

    func fill(_ model: AppModel) {
        let silence = self == .noReading || self == .roadNoReading ? 5.0 : 0
        var time = 0.0
        model.clock = { time }
        model.settings.acknowledgedR341 = [.wheelieMain, .wheelieArmed, .wheelieFaulted, .wheelieFull, .wheelieSettings, .timing].contains(self)
        model.settings.keyHex = ""
        fillRides(model)
        let phases: [Demo: LinkPhase] = [.connect: .idle, .key: .signInRefused, .signInRefused: .signInRefused, .bluetoothOff: .poweredOff]
        if let phase = phases[self] {
            time = Self.now
            // A name as long as they come, and numbers that belong to no display.
            model.rememberedName = self == .connect ? nil : "SUPER73 RX display"
            model.handle(.phase(phase))
            model.heardGPS(mps: 0)
            if self == .connect {
                model.handle(.devices([
                    DiscoveredDisplay(id: UUID(), name: "SUPER73 RX display", rssi: -52, looksLikeDisplay: true, serial: "00000000"),
                    DiscoveredDisplay(id: UUID(), name: "RX", rssi: -81, looksLikeDisplay: true, serial: nil),
                ]))
            }
            return
        }
        guard self != .disconnected && self != .connecting && self != .locationOff && self != .failed else {
            time = Self.now
            model.rememberedName = "RX display"
            model.handle(.phase(self == .disconnected ? .idle : self != .failed ? .connecting
                : .failed("Service discovery failed: The connection has timed out unexpectedly.")))
            if self != .locationOff { model.heardGPS(mps: 0) }
            if self == .locationOff { model.locationStatus = .denied }
            return
        }
        model.rememberedName = "RX display"
        model.handle(.phase(.ready))
        model.handle(.firmwareRevision("221122"))
        let version = self == .roadLimit ? 353 : self == .roadLimitThrottle ? 354 : isLimit || self == .wheelieFull ? 350 : 346
        model.handle(.record(.versions(controller: UInt32(version), bms: 0), raw: [0xFA, 0xFA, 0, 0, 1, UInt8(version & 255), 0, 0, 0, 0]))
        if isLimit { showLimit(model) }
        model.handle(.record(.display(stm: 310, variant: 230), raw: [0xFC, 0xFC, 0, 1, 0x36, 0xE6, 0, 0, 0, 0]))
        model.handle(.record(.odometer(meters: 663_000), raw: []))
        model.handle(.ackStats(medianMs: 41, lastMs: 38))
        for line in ["connected", "signed in", "telemetry on", "history 0200: 1 try"] { model.handle(.log(line)) }
        for (t, mV, mA) in Self.recording {
            time = t
            // A hole of 6 s, to see the line end and begin again.
            if self == .noReading && t > 84 && t < 89 { continue }
            var given = mA
            if (self == .under || isRoad && !rides) && t > 113 { given = 0 }
            // What a limit of 15 A leaves of it.
            if self == .roadLimit { given = min(given, 14_800) }
            if self == .charging { given = t > 70 ? -2100 : 0 }
            model.handle(.record(.unknown(id: 0x0401), raw: Self.record(0x0401, mV, -given)))
        }
        time = Self.now + silence
        if self == .roadNoReading {
            model.handle(.phase(.connecting))
            fillRoad(model, now: time)
            return
        }
        if self != .noReading {
            let percent = self == .lowBattery ? 12 : self == .charging ? 71 : 96
            model.handle(.record(.battery(percent: percent), raw: []))
            model.handle(.record(.range(km: self == .lowBattery ? 6 : 50), raw: []))
        }
        let level = self == .plus4 ? 4 : rides ? 3 : self == .lowBattery ? 3 : self == .charging ? 0 : 2
        model.handle(.control(ControlState(light: self == .lowBattery, assist: level, mode: 1)))
        let mps = rides ? 12.4 : self == .bike || self == .plus4 ? 1.2 : 0
        if isRoad { fillRoad(model, now: time) }
        model.handle(.record(.speed(kmh: mps * 3.6 + 0.2), raw: []))
        // Without GPS the speed is the display's.
        if self != .roadDenied && self != .roadOld {
            // One alone is not riding for everything on the page.
            if rides { model.heardGPS(mps: mps, age: 1.2) }
            model.heardGPS(mps: mps)
        }
        // The clock stands still, so the second of the hold is never over.
        if self == .roadTouched { model.touchRiding(isDown: true) }
        if self != .under && self != .noReading {
            model.energy.wh = [0, 40, 60, 60, 80]
            model.energy.mi = [0, 2.6, 2.7, 2.2, 2.1]
        } else {
            model.energy = EnergyEstimator()
        }
        model.currentTrip = nil
        if self == .underway || isRoad && self != .roadDenied {
            model.currentTrip = Trip(start: Date(timeIntervalSinceNow: -768), meters: 5310, maxSpeedMps: 11.2, socStart: 99, socEnd: 96,
                                     secondsByAssist: [0, 60, 700, 0, 0])
        }
        if [.lockReady, .lockRunning, .lockSent, .lockStopped, .lockRefused, .lockLost].contains(self) { showLock(model) { time = $0 } }
        if self == .locationDenied { model.locationStatus = .denied }
        if self == .rideEnded { model.endedByItself = model.trips[0].id }
        if self == .undo { model.deleteTrip(model.trips[1].id) }
        if let snap = running {
            // What the controller has said so far, "not armed", is still on its way to the main queue. It says no more
            // from here on, and this takes the same way behind it, so it is the last word.
            model.wheelie.onSnapshot = nil
            model.link.queue.async { DispatchQueue.main.async { model.wheelieSnap = snap } }
        }
        if self == .lowBattery {
            model.currentTrip = Trip(start: Date(timeIntervalSinceNow: -768), meters: 5310, maxSpeedMps: 12, socStart: 99, socEnd: 96)
        }
        if self == .oldRides || self == .oldController { model.handle(.phase(.idle)) }
        if self == .notice {
            model.handle(.notice("The bike has not confirmed the new assist level. The assist buttons stay off until it answers. "
                + "To get them back sooner, tap Disconnect, then Reconnect."))
        }
    }

    var isRoad: Bool { rawValue.hasPrefix("road") || self == .spot || self == .search }
    private var isLimit: Bool { rawValue.hasPrefix("roadLimit") }
    /// It moves, so the riding page comes by itself.
    private var rides: Bool { isRoad && ![.roadParked, .roadSatellite, .roadRoute, .roadNoReading, .roadJoin, .spot, .search].contains(self) }
    private var isPath: Bool { [.ridePath, .ridePathGap, .ridePathDot].contains(self) }
    /// There is a map to wait for.
    var drawsMap: Bool { isRoad && self != .roadDenied || isPath }

    /// From the Wellington Monument in Phoenix Park in Dublin along the straight avenue, around the roundabout in the middle, and down
    /// Acres Road. A large public park, where nobody lives along the way. It is the line that Apple itself gave for this way
    /// (RouteCheck), so it lies on the drawn road.
    private static let line: [(Double, Double)] = [
        (53.351602, -6.305381), (53.355640, -6.315068), (53.359609, -6.324573), (53.359739, -6.324903), (53.359752, -6.325020),
        (53.359896, -6.325368), (53.359940, -6.325516), (53.359957, -6.325660), (53.359984, -6.325895), (53.360005, -6.325960),
        (53.359957, -6.326007), (53.359827, -6.326096), (53.359673, -6.326152), (53.359484, -6.326154), (53.359358, -6.326115),
        (53.358351, -6.325709), (53.357135, -6.325176), (53.356228, -6.324713), (53.356108, -6.324713), (53.355945, -6.324766),
        (53.355226, -6.325299), (53.354871, -6.325599),
    ]
    private static let road: [Spot] = line.map { Spot(lat: $0.0, lon: $0.1) }
    /// Metres along it to the roundabout, and the course of the avenue.
    private static let circle = 1600.0
    static let course = 304.96
    /// For LoopTiming, which rides here: a place so many metres along the road, and one battery reading after the other.
    static func onTheRoad(_ meters: Double) -> Spot { bends.spot(meters) }
    static func reading(_ i: Int) -> [UInt8] {
        let r = recording[i % recording.count]
        return record(0x0401, r.1, -r.2)
    }
    private static let bends = RouteBends(road)

    /// A ride that nobody rode, on that avenue.
    private func fillRoad(_ model: AppModel, now: Double) {
        UserDefaults.standard.set(self == .roadSatellite, forKey: RoadKeys.satellite)
        model.locationStatus = self == .roadDenied ? .denied : .authorizedWhenInUse
        MapProof.hasNoNetwork = self == .roadNoSignal
        MapProof.isDragged = self == .roadCentre
        guard self != .roadDenied else { return }
        let course = Self.course, mps = 12.4
        let road = RouteBends(Self.road), spot = road.spot(Self.circle - 300)
        let readings = Self.recording.map { PowerSample(t: $0.0, mV: $0.1, mA: -$0.2) }
        for i in 0...140 where self != .roadNoReading {
            // The avenue goes on straight before the monument.
            let t = now - Double(140 - i), back = Double(140 - i) * mps, along = Self.circle - 300 - back
            let at = along >= 0 ? road.spot(along) : Self.road[0].moved(-along, toward: course + 180)
            let amps = readings.last { $0.t <= t && t - $0.t <= PowerLog.gap }?.amps
            model.path.add(PathPoint(t: t, lat: at.lat, lon: at.lon, mps: mps), amps: amps)
        }
        // Standing, somebody has turned the bike around, so the way it came is in sight. Only the compass knows that.
        model.position = GPSFix(t: self == .roadOld ? now - 12 : now, spot: spot, accuracy: 5, mps: rides ? mps : 0, course: rides ? course : nil)
        if !rides { model.compass.heard(course - 180) }
        let there = Destination(name: "Acres Road Gate", address: "Phoenix Park, Dublin", spot: Self.road[Self.road.count - 1])
        // From where the bike is, or from a place that it has to get to first.
        let first = self == .roadJoin ? road.spot(Self.circle - 130) : spot
        model.way.askRoute = { ask, answer in
            if self == .roadNoRoute { return answer(.noSignal) }
            answer(.found(.init(kind: ask.kind, steps: [.init(words: "At the roundabout, turn left onto Acres Road", at: road.spot(Self.circle + 57)),
                                                        .init(words: "The destination is on your left", at: there.spot)],
                                 line: [first] + Self.road.dropFirst(2))))
        }
        model.way.askPlaces = { _, _, answer in
            // Names and streets that do not exist, around the made-up place.
            let places: [(String, String, Double, Double)] = [("Made-up Tea Rooms", "2 Long Avenue, Dublin", 420.0, 90.0), ("Tea and Tyres, bicycle workshop", "11 Mill Way, Dublin", 1350, 200),
                           ("The Tea House at the Pond", "Pond Walk, Dublin", 2600, 20), ("Teapot Lane", "Dublin", 5200, 260)]
            answer(.found(places.map { Destination(name: $0.0, address: $0.1, spot: spot.moved($0.2, toward: $0.3)) }))
        }
        if !rides { model.openRoad() }
        switch self {
        // Set while standing. The bike rides off with it after that.
        case .roadGoing, .roadRoute, .roadNoRoute:
            model.openRoad()
            model.way.go(to: there)
        case .roadJoin:
            model.way.go(to: there)
            model.way.putAway()
        case .spot: model.way.choose(Destination(spot: spot.moved(150, toward: course + 180).moved(110, toward: course - 90)), isInSight: true)
        case .search:
            model.way.openSearch()
            model.way.find("tea")
        default: break
        }
    }

    /// What WheelieController would say while the assist runs.
    private var running: WheelieSnapshot? {
        guard self == .wheelieArmed || self == .wheelieFaulted || self == .wheelieFull else { return nil }
        var snap = WheelieSnapshot()
        snap.mode = .armed
        snap.canStop = true
        snap.calibrationDate = Date()
        snap.pitch = 3
        snap.level = 4
        snap.motionHz = 100
        snap.medianAckMs = 41
        if self == .wheelieFaulted {
            // Its longest message while armed, word for word, with the longer of the two reasons.
            let reason = "motion sensor stopped"
            snap.mode = .faulted(reason)
            snap.message = "Fault: \(reason). Close the throttle. The app is asking for zero power. If the limit had started, +4 may give no throttle power. If it had not started, +4 is not limited until the throttle has been closed for a moment. Tap STOP, then calibrate and ARM again."
            snap.level = 0
            snap.motionHz = 0
        }
        return snap
    }

    /// The assist is shown as running exactly where this demo says so. Otherwise the picture would be of something else.
    func isTrue(of model: AppModel) -> Bool { model.wheelieSnap.mode == running?.mode ?? .idle }

    var place: Place {
        switch self {
        case .power, .noReading, .under: return .power
        case .battery, .charging: return .battery
        case .controller, .oldController, .key, .wheelieSettings, .parkLock, .diagnostics, .lockReady, .lockRunning, .lockSent, .lockStopped,
             .lockRefused, .lockLost: return .controller
        case .rides, .oldRides, .noRides, .underway, .rideEnded: return .rides
        case .wheelie, .wheelieMain, .wheelieArmed, .wheelieFaulted, .wheelieFull, .timing: return .wheelie
        default: return .bike
        }
    }

    /// A list or a page over the place.
    @MainActor
    func open(_ pit: Cockpit) {
        switch self {
        case .ridesList, .undo: pit.openList(.rides)
        case .energy: pit.openList(.energy)
        case .ridePath, .ridePathOld, .ridePathGap, .ridePathDot: pit.openList(.rides)
        case .settings, .locationDenied: pit.openList(.settings)
        case .key: pit.open(.key)
        case .wheelieSettings: pit.open(.wheelieSettings)
        case .parkLock, .lockReady, .lockRunning, .lockSent, .lockStopped, .lockRefused, .lockLost: pit.open(.parkLock)
        case .diagnostics: pit.open(.diagnostics)
        case .connect: pit.open(.connect)
        default: break
        }
    }

    /// The real rules, with a bike that confirms every code at once and then says nothing more, and a clock of its own.
    private func showLimit(_ model: AppModel) {
        var time = 0.0
        model.limit.clock = { time }
        model.limit.send = { _, done in done(.confirmed) }
        model.limit.ask = {}
        // The page opens a little later.
        let bike = model.limit.bike
        model.limit.bike = {
            var now = bike()
            now.isAway = false
            return now
        }
        guard self != .roadLimit else { return }
        model.setLimit(self == .roadLimitThrottle ? 2 : 1)
        let seconds = self == .roadLimitSending ? 1.0 : self == .roadLimitUnsure ? 14 : 5
        for _ in 0..<Int(seconds / 0.05) {
            time += 0.05
            model.limit.look()
        }
    }

    /// The real rules, with a bike that confirms every level at once and a clock that this moves on. When it stands still
    /// again, nothing more is due.
    private func showLock(_ model: AppModel, setTime: (Double) -> Void) {
        var time = Self.now
        func pass(_ seconds: Double, amps: Int = 0) {
            for _ in 0..<Int((seconds / 0.05).rounded()) {
                time += 0.05
                setTime(time)
                guard Int((time / 0.05).rounded()) % 20 == 0 else {
                    model.lock.look()
                    continue
                }
                model.heardGPS(mps: 0)
                model.handle(.record(.speed(kmh: 0), raw: []))
                model.handle(.record(.unknown(id: 0x0401), raw: Self.record(0x0401, 52_300, -amps)))
            }
        }
        /// Gives up after a while, so that a mistake is a wrong picture and not a machine that waits for ever.
        func pass(until isDone: () -> Bool) {
            for _ in 0..<1000 where !isDone() { pass(0.05) }
        }
        model.lock.askLink = { $0(false) }
        model.lock.send = { level, done, _ in
            model.handle(.control(ControlState(light: false, assist: level, mode: 1)))
            done(.confirmed, 0)
        }
        pass(6)
        switch self {
        case .lockRefused: pass(2, amps: 3000)
        case .lockRunning:
            model.lock.start(.unlock)
            pass { model.control?.assist == 3 }
        case .lockSent:
            model.lock.start(.unlockCapped)
            pass { model.lock.report != nil }
        case .lockStopped:
            model.lock.start(.lock)
            pass { model.control?.assist == 0 }
            pass { model.control?.assist == 2 }
            model.lock.stop(.cancelled)
            pass { model.lock.report != nil }
        case .lockLost:
            model.lock.start(.unlock)
            pass { model.control?.assist == 4 }
            model.handle(.phase(.connecting))
            pass(1)
            model.handle(.phase(.ready))
            model.handle(.firmwareRevision("221122"))
            model.handle(.record(.versions(controller: 346, bms: 0), raw: []))
            model.handle(.control(ControlState(light: false, assist: 4, mode: 1)))
            pass(4)
        default: break
        }
    }

    /// Rides that nobody rode. The first one has the mockup's numbers.
    private func fillRides(_ model: AppModel) {
        model.trips = []
        guard self != .noRides else { return }
        typealias Made = (day: Int, start: Double, minutes: Double, meters: Double, speed: Double, from: Int, to: Int, level: Int)
        let made: [Made] = [
            (14, 34_000.0, 2.4, 1207.0, 13.858, 99, 96, 2), (13, 61_300, 74, 24_100, 14.6, 88, 31, 3),
            (9, 28_900, 41, 11_300, 11.9, 97, 74, 2), (2, 52_000, 6, 640, 0, 60, 59, 0), (1, 40_500, 185, 58_200, 14.1, 100, 12, 1),
        ]
        for (day, start, minutes, meters, speed, from, to, level) in made {
            var noon = DateComponents()
            (noon.year, noon.month, noon.day) = (2026, 6, day)
            let begin = Calendar.current.date(from: noon)!.addingTimeInterval(start)
            var ride = Trip(start: begin, end: begin.addingTimeInterval(minutes * 60), meters: meters, maxSpeedMps: speed,
                            socStart: from, socEnd: to)
            ride.secondsByAssist[level] = minutes * 60
            model.trips.append(ride)
        }
        model.ridesWithPower = Set(model.trips.prefix(3).map(\.id))
    }

    /// The ride whose page is shown, with files of its own like those of a real one. Then the page opens.
    @MainActor
    func openRide(_ model: AppModel, _ pit: Cockpit) {
        guard isPath || self == .ridePathOld else { return }
        let ride = model.trips[0]
        UserDefaults.standard.set(false, forKey: RoadKeys.satellite)
        // The file begins now: the made-up day of this ride is long ago, and would be in every time.
        var fresh = ride
        fresh.start = Date()
        model.recorder.begin(fresh, clock: 0)
        for (t, mV, mA) in Self.recording + Self.recording.map({ ($0.0 + 90, $0.1, $0.2) }) where t - 28 < 144 {
            model.recorder.add(PowerSample(t: t - 28, mV: mV, mA: -mA))
        }
        if self != .ridePathOld {
            // Along the made-up road, a point each second: slow at the start, at the roundabout and at the end.
            let bends = RouteBends(Self.road), begin = Self.circle - 650, long = 1240.0
            var gone = 0.0
            for i in 0...144 {
                let t = Double(i), toCircle: Double = abs(gone - 680) / 12 + 4, toEnd: Double = max(1, (144 - t) * 1.1)
                let mps: Double = min(13.4, min(2 + t * 0.8, min(toCircle, toEnd)))
                gone = min(long, gone + mps)
                let isTunnel = self == .ridePathGap && i > 36 && i < 58, spot = bends.spot(begin + gone)
                if !isTunnel { model.recorder.add(PathPoint(t: t, lat: spot.lat, lon: spot.lon, mps: mps, brk: i == 0 || self == .ridePathGap && i == 58)) }
            }
            model.ridesWithPath.insert(ride.id)
        }
        model.recorder.end()
        MapProof.finger = self == .ridePathDot ? 74.5 : self == .ridePathGap ? 47 : nil
        pit.open(ride: ride.id)
    }

    private static func record(_ id: UInt16, _ a: Int, _ b: Int) -> [UInt8] {
        [UInt8(id >> 8), UInt8(id & 255)] + [a, b].flatMap { v in (0..<4).map { UInt8(truncatingIfNeeded: v >> (8 * $0)) } }
    }

    /// Seconds, millivolts and milliamps given: the recording that the mockup plays.
    private static let recording: [(Double, Int, Int)] = [
        (28.17, 48830, 33200), (29.33, 46900, 46300), (30.5, 47550, 41700), (31.67, 48400, 33200),
        (32.83, 48830, 28600), (34, 49050, 26800), (35.17, 52260, 500), (36.33, 52460, 5000), (37.5, 48690, 28400),
        (38.67, 47410, 41900), (39.83, 48270, 34400), (41, 48610, 25400), (42.17, 52210, 400), (43.33, 52380, 300),
        (44.5, 52490, 0), (45.67, 52550, 0), (46.83, 52600, 0), (48, 52640, 0), (49.17, 52290, 6700),
        (50.33, 52600, 0), (51.5, 48840, 34400), (52.67, 47240, 44200), (53.83, 46340, 52900), (55, 48660, 30300),
        (56.17, 51950, 500), (57.5, 52300, 400), (58.67, 52440, 0), (59.83, 52510, 0), (61, 52550, 0),
        (62.17, 52600, 0), (63.33, 49120, 28200), (64.5, 47180, 47000), (65.67, 48410, 32600),
        (66.83, 47240, 43600), (68, 47240, 43600), (69.17, 48420, 34100), (70.33, 47380, 41400),
        (71.5, 48070, 34300), (72.67, 50840, 18500), (73.83, 52000, 400), (75, 52120, 0), (76.17, 52240, 0),
        (77.33, 52330, 0), (78.5, 52400, 0), (79.67, 52450, 0), (80.83, 52480, 0), (82, 52510, 0),
        (83.17, 52230, 3500), (84.33, 52160, 4200), (85.5, 52000, 5300), (86.67, 51880, 6600),
        (87.83, 51780, 7600), (89, 51320, 10900), (90.17, 51160, 12800), (91.33, 50750, 15400),
        (92.5, 50120, 20100), (93.67, 49410, 26000), (94.83, 52290, 600), (96, 49540, 25400), (97.17, 52360, 400),
        (98.33, 52460, 0), (99.5, 52530, 0), (100.67, 52560, 0), (101.83, 48020, 43100), (103, 46770, 48100),
        (104.17, 46670, 49500), (105.33, 48460, 31200), (106.5, 47360, 43000), (107.67, 47990, 36100),
        (108.83, 51900, 400), (110, 51900, 400), (111.17, 52090, 300), (112.33, 52200, 0), (113.5, 52280, 0),
        (114.67, 52320, 0), (116, 47200, 49500), (117.17, 49270, 25700),
    ]
}

/// Shows a state, waits until it has been on the screen for a moment, and then writes the file that `-ready` names, so
/// that ci/screens.sh knows when to look.
struct DemoView: View {
    let demo: Demo
    @ObservedObject var model: AppModel
    let pit: Cockpit
    @State private var isFilled = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if isFilled {
                BladeRoot(pit: pit, isFrozen: demo == .opening).environmentObject(model)
            }
        }
        .preferredColorScheme(.dark)
        .onAppear {
            demo.fill(model)
            pit.showsLink = demo == .link
            if demo != .opening {
                pit.skipOpening()
                if demo.place != .bike { pit.go(demo.place) }
                demo.open(pit)
                demo.openRide(model, pit)
                if demo == .apart { pit.toggleApart() }
            }
            // The build machine's simulator is too slow to wait for a flight to end.
            for _ in 0..<(demo == .opening ? 80 : 400) {
                pit.engine.step(0.01, SceneInputs(watts: 1275, level: 2, previewLevel: nil, tiltX: 0, tiltY: 0, reduceMotion: false))
            }
            isFilled = true
            if let file = UserDefaults.standard.string(forKey: "ready") { report(to: file) }
        }
    }

    /// Frames are drawn while the app is still opening, or while the home screen is in front of it. Not ready until
    /// it has been the active app for a few seconds, and never if it shows something else than it was asked for.
    private func report(to file: String, active: Int = 0) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            let isActive = UIApplication.shared.applicationState == .active
            guard isActive && active >= 5 && demo.isTrue(of: model) else { return report(to: file, active: isActive ? active + 1 : 0) }
            // The tiles come over the network. After a while there is a picture without them, and somebody will see that.
            if demo.drawsMap && !MapProof.isDrawn && active < 45 { return report(to: file, active: active + 1) }
            if demo == .routeCheck {
                Task { @MainActor in
                    let text = await RouteCheck.run()
                    try? Data(text.utf8).write(to: URL(fileURLWithPath: file), options: .atomic)
                }
                return
            }
            guard demo == .timing else {
                try? Data().write(to: URL(fileURLWithPath: file))
                return
            }
            Task { @MainActor in
                // Whole or not at all, because somebody waits for it.
                if let text = await LoopTiming.run(pit, model) { try? Data(text.utf8).write(to: URL(fileURLWithPath: file), options: .atomic) }
            }
        }
    }
}
#endif
