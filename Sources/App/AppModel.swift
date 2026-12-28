import Foundation
import SwiftUI
import CoreLocation
import UIKit

struct RecordSeen: Identifiable, Equatable {
    let id: UInt16
    var hex: String
    var kind: String
    var at: Date
}

/// UI model. Lives on the main thread; BikeLink and WheelieController post events to it on the main queue.
final class AppModel: NSObject, ObservableObject {
    let link: BikeLink
    let wheelie: WheelieController

    @Published var phase: LinkPhase = .starting
    @Published var devices: [DiscoveredDisplay] = []
    @Published var control: ControlState? = nil
    @Published var displaySpeedKmh: Double? = nil
    @Published var batteryPct: Int? = nil
    /// Metres. It stays after a disconnect, like the display's build, and then it says so.
    @Published private(set) var odometer = Kept<Int>()
    @Published var displayRangeKm: Int? = nil
    /// The display's build. What an earlier connection said must not let a code start.
    @Published private(set) var build = Kept<String>()
    var firmwareRevision: String? { build.value }
    @Published var controllerVersionRaw: UInt32? = nil
    @Published var controllerVariant: Int? = nil
    @Published var versionStatus: ControllerVersionStatus? = nil
    @Published var records: [UInt16: RecordSeen] = [:]
    @Published var gpsSpeedMps: Double? = nil
    @Published var locationStatus: CLAuthorizationStatus = .notDetermined
    @Published var energy = EnergyEstimator()
    @Published var trips: [Trip] = []
    @Published var currentTrip: Trip? = nil
    @Published var wheelieSnap = WheelieSnapshot()
    @Published var rememberedName: String? = nil
    @Published var ackMedianMs: Double? = nil
    @Published var ackLastMs: Double? = nil
    @Published var logLines: [String] = []
    /// What came back from the last steps of the level.
    @Published private(set) var notices = Notices()
    /// Why the last step did nothing.
    var assistNotice: String? { notices.words }

    /// A ride that ended by itself because nobody ended it. Rides says so once.
    @Published var endedByItself: UUID? = nil
    /// All rides that ended by themselves. Their files go on after their end, and their pages do not (`PastRide`). trips.json has no
    /// room for that, because build 8 reads it too.
    private(set) var selfEnded: Set<UUID> = []
    /// When the first version that keeps this date was started on this phone. No app that was given to anybody recorded paths before.
    private(set) var pathsSince: Date?
    /// When the bike was last ridden in the running ride.
    private var rest: ForgottenRide?

    /// Deleted rides that can still come back. They are in `trips` and on disk until then.
    @Published private(set) var bin = RideBin()
    /// The rides whose battery readings were kept.
    @Published var ridesWithPower: Set<UUID> = []
    /// The rides that have a file for their path. It can be empty; `RidePath.note` has the words for all cases.
    @Published var ridesWithPath: Set<UUID> = []

    // For the map. All of it comes from the location updates that GPS speed uses, and none of it is ever logged.
    /// The path of the running ride so far, in the colours of its amps. Empty without a ride.
    @Published var path = PathLine()
    /// Where the phone was last. It has no age limit here: `t` is on `clock`.
    @Published var position: GPSFix? = nil
    /// Nothing new for 5 s: it is shown as where the bike was.
    @Published private(set) var isPositionOld = false
    /// The way to a destination. While there is one, the riding page stays.
    @Published var guide: RoadGuide? = nil {
        didSet { if (guide == nil) != (oldValue == nil) { look() } }
    }
    /// Picking a place, and the way there. It keeps `guide` up to date.
    let way = RoadWay()
    /// Runs only while the riding page shows in front.
    let compass = Compass()
    private var isCompassOn = false

    // What the Blade screens show. The battery reading is nil after 3 s and a speed after 5 s. Battery, level, lights and
    // the display's range have no age limit: they are what the bike said last on this connection, and go with it.
    /// The last minute and a half of battery readings.
    @Published private(set) var power = PowerLog()
    @Published private(set) var reading: PowerSample? = nil
    /// There is something in the last minute to draw.
    @Published private(set) var hasRecentPower = false
    /// The battery percentage of this connection. `batteryPct` also remembers the one before, for the ride log.
    @Published private(set) var liveBatteryPct: Int? = nil
    @Published private(set) var speed: RideWatch.Speed? = nil
    /// The bike moves, as far as the riding page is concerned.
    @Published private(set) var isRiding = false
    /// The riding page: by itself while riding, or because somebody opened it.
    @Published private(set) var road = RoadPageRule.Shown()
    private var page = RoadPageRule()
    /// A finger is down on its numbers, and it moves.
    @Published private(set) var isRidingTouched = false
    /// The bike has moved since it connected, so it is not locked.
    @Published private(set) var hasRidden = false
    /// The wheelie screen is open: nothing may cover it.
    var isWheelieOpen = false {
        didSet { if isWheelieOpen != oldValue { look() } }
    }
    /// The one clock for readings, chart and riding page. Replaced only by the simulator's demo.
    var clock: () -> Double = { RideClock.now }
    /// Sends the codes for the park lock and the 20 mph cap, when a button for them was held.
    let lock = LockRunner()
    /// While it runs, nothing else changes the level or the lights, and the wheelie screen stays shut.
    @Published private(set) var isSendingCode = false
    /// Sets the most battery amps, on a bike with firmware r350.
    let limit = LimitRunner()
    /// How its slider looks: the step that the bike reports, and what there is to say about it.
    @Published private(set) var limitState = AmpLimit.State()
    private var watch = RideWatch()
    private var lookTimer: Timer?

    /// Arm although the display has not reported a readable controller version. Holds for this connection only.
    @Published var allowUnreadableVersion = false {
        didSet { if oldValue != allowUnreadableVersion { pushVersionGate() } }
    }
    @Published var settings: AppSettings {
        didSet { settingsChanged(from: oldValue) }
    }

    /// Why the connection, the key and the display must stay as they are now.
    var linkHold: String? { LinkHold.reason(isAssistActive: wheelieSnap.mode.isActive, isSendingCode: isSendingCode) }

    private(set) var rememberedID: UUID?
    private let location = CLLocationManager()
    private var distance = DistanceAccumulator()
    private lazy var gps = RideGPS(usualPauses: location.pausesLocationUpdatesAutomatically)
    /// Only during a ride.
    private var filter: PathFilter?
    private var tripTimer: Timer?
    private var active = true
    private var tripFile = TripFile(folder: AppModel.documents)
    private var unsaved = UnsavedRides()
    let recorder = RideRecorder(folder: AppModel.documents)
    private static let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]

    private enum Keys {
        static let settings = "app.settings"
        static let deviceID = "device.id"
        static let deviceName = "device.name"
        static let energy = "energy.estimator"
        /// Beside build 8's keys, which stay as they are.
        static let rest = "trip.ridden", endedByItself = "trip.endedByItself", selfEnded = "trips.endedByItself", pathsSince = "path.since"
    }

    override init() {
        let link = BikeLink()
        self.link = link
        self.wheelie = WheelieController(link: link)
        let d = UserDefaults.standard
        var loaded = AppSettings()
        if let data = d.data(forKey: Keys.settings), let s = try? JSONDecoder().decode(AppSettings.self, from: data) {
            loaded = s
            loaded.wheelie = s.wheelie.validated()
        }
        _settings = Published(initialValue: loaded)
        if let s = d.string(forKey: Keys.deviceID) { rememberedID = UUID(uuidString: s) }
        super.init()
        rememberedName = d.string(forKey: Keys.deviceName)
        if let data = d.data(forKey: Keys.energy), let e = try? JSONDecoder().decode(EnergyEstimator.self, from: data) {
            energy = e
        }
        let atStart = RidesAtStart(saved: tripFile.load()) { d.data(forKey: $0) }
        trips = atStart.trips
        currentTrip = atStart.running
        unsaved = UnsavedRides(atStart.unsaved)

        link.onEvent = { [weak self] e in self?.handle(e) }
        let w = wheelie
        link.onQueueDisconnect = { [weak w] in w?.linkDropped() }
        wheelie.onSnapshot = { [weak self] s in
            guard let self else { return }
            let isNew = s.mode != self.wheelieSnap.mode
            self.wheelieSnap = s
            // The link itself refuses a code of the amp limit from ARM on. This tells the slider why.
            if isNew { self.limit.look() }
        }
        wheelie.update(settings: settings.wheelie)
        pushVersionGate()

        connectLock()
        connectLimit()
        way.onGuide = { [weak self] in self?.guide = $0 }
        endedByItself = d.string(forKey: Keys.endedByItself).flatMap { UUID(uuidString: $0) }
        selfEnded = Set((d.stringArray(forKey: Keys.selfEnded) ?? []).compactMap { UUID(uuidString: $0) })
        if d.object(forKey: Keys.pathsSince) == nil { d.set(Date(), forKey: Keys.pathsSince) }
        pathsSince = d.object(forKey: Keys.pathsSince) as? Date
        if let t = currentTrip {
            rest = ForgottenRide(t, saved: d.data(forKey: Keys.rest), now: clock(), wall: Date(), sinceBoot: RideClock.sinceBoot)
        }

        location.delegate = self
        location.desiredAccuracy = kCLLocationAccuracyBest
        location.activityType = .otherNavigation
        locationStatus = location.authorizationStatus
        if currentTrip != nil { startTripTimer() }
        startLooking()

        #if targetEnvironment(simulator)
        // The demo shows fixed readings. It neither looks for a bike nor asks for anything.
        if Demo.asked != nil {
            location.delegate = nil
            return
        }
        #endif

        recorder.onRides = { [weak self] power, path in
            self?.ridesWithPower = power
            self?.ridesWithPath = path
        }
        if let t = currentTrip { record(t) }
        recorder.look(known: tripFile.isWhole ? Set((trips + [currentTrip].compactMap { $0 }).map(\.id)) : nil)
        // One that was forgotten while the app was closed ends now, before GPS is asked for in front.
        endForgotten(now: clock())

        NotificationCenter.default.addObserver(self, selector: #selector(willResignActive),
                                               name: UIApplication.willResignActiveNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(willResignActive),
                                               name: UIApplication.protectedDataWillBecomeUnavailableNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(didBecomeActive),
                                               name: UIApplication.didBecomeActiveNotification, object: nil)

        link.start(rememberedID: rememberedID, key: currentKey())
    }

    // MARK: - Lifecycle

    @MainActor @objc private func willResignActive() {
        // Earliest signal for screen lock, app switch, Control Center: stop the assist first.
        let task = UIApplication.shared.beginBackgroundTask(withName: "wheelie-stop", expirationHandler: nil)
        wheelie.setForeground(false)
        lock.stop(.left)
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 5_000_000_000)   // STOP is retried for up to 4 s
            UIApplication.shared.endBackgroundTask(task)
        }
        persist()
    }

    /// For a ride from before, when the app starts and is in front before SwiftUI has a change to tell.
    @MainActor @objc private func didBecomeActive() {
        if currentTrip != nil { startLocationInFront() }
    }

    func scenePhaseChanged(_ p: ScenePhase) {
        switch p {
        case .active:
            active = true
            lock.isInFront = true
            limit.look()
            wheelie.setForeground(true)
            // Its sensor was put to rest in the background.
            if isWheelieOpen { wheelie.startMotion() }
            startLocationInFront()
            look()
            if !phase.isReady { link.reconnect() }
        case .inactive:
            wheelie.setForeground(false)
            lock.stop(.left)
        case .background:
            active = false
            way.rest()
            runCompass()
            emptyBin()
            wheelie.setForeground(false)
            lock.stop(.left)
            // A ride keeps the app running now. Nobody sees the angle, and STOP, which is on its way, does not need it.
            if isWheelieOpen { wheelie.leaveScreen() }
            lock.isInFront = false
            // Whatever it was doing ends here, with a 0. The bike keeps the limit it has.
            limit.look()
            if currentTrip == nil { location.stopUpdatingLocation() }
            persist()
        @unknown default:
            break
        }
    }

    private func persist() {
        let d = UserDefaults.standard
        if let data = try? JSONEncoder().encode(energy) { d.set(data, forKey: Keys.energy) }
        unsaved.write(running: currentTrip) { key, value in
            if let value { d.set(value, forKey: key) } else { d.removeObject(forKey: key) }
        }
        if let rest, let data = try? JSONEncoder().encode(rest) { d.set(data, forKey: Keys.rest) }
        recorder.save()
    }

    // MARK: - Settings

    private func currentKey() -> [UInt8] {
        BikeProtocol.parseHexKey(settings.keyHex) ?? BikeProtocol.defaultKey
    }

    var keyIsValid: Bool { BikeProtocol.parseHexKey(settings.keyHex) != nil }

    private func settingsChanged(from old: AppSettings) {
        if let data = try? JSONEncoder().encode(settings) { UserDefaults.standard.set(data, forKey: Keys.settings) }
        if old.keyHex != settings.keyHex, let k = BikeProtocol.parseHexKey(settings.keyHex) { link.setKey(k) }
        if old.wheelie != settings.wheelie { wheelie.update(settings: settings.wheelie) }
        if old.acknowledgedR341 != settings.acknowledgedR341 { pushVersionGate() }
    }

    /// Arming needs the firmware acknowledgement and, when the display reports a controller version, that it is an accepted one.
    var versionOK: Bool {
        guard settings.acknowledgedR341 else { return false }
        switch versionStatus {
        case .some(.accepted): return true
        case .some(.other): return false
        case .some(.unknown), .none: return allowUnreadableVersion
        }
    }

    private func pushVersionGate() { wheelie.setVersionOK(versionOK) }

    // MARK: - Commands

    // The buttons for these are off while something holds the link. This is the second lock.
    func choose(_ d: DiscoveredDisplay) {
        guard linkHold == nil else { return }
        rememberedID = d.id
        rememberedName = d.name
        UserDefaults.standard.set(d.id.uuidString, forKey: Keys.deviceID)
        UserDefaults.standard.set(d.name, forKey: Keys.deviceName)
        link.connect(to: d.id)
    }

    func forgetDevice() {
        guard linkHold == nil else { return }
        link.disconnect(forget: true)
        rememberedID = nil
        rememberedName = nil
        UserDefaults.standard.removeObject(forKey: Keys.deviceID)
        UserDefaults.standard.removeObject(forKey: Keys.deviceName)
    }

    /// Ends the connection and does not come back by itself.
    func disconnect() {
        guard linkHold == nil else { return }
        link.disconnect(forget: false)
    }

    /// The runner asks here and never keeps its own idea of the bike.
    private func connectLock() {
        lock.clock = { [weak self] in self?.clock() ?? RideClock.now }
        lock.bike = { [weak self] in self?.bikeForLock ?? LockCode.Bike() }
        lock.send = { [link] level, done, late in link.writeCodeLevel(level, done: done, late: late) }
        lock.askLink = { [link] reply in
            link.queue.async {
                let isOpen = link.levelWriteOpen
                DispatchQueue.main.async { reply(isOpen) }
            }
        }
        lock.onRunning = { [weak self] in
            self?.isSendingCode = $0
            // Before the first level: the two never stand between each other's writes.
            self?.limit.look()
        }
        lock.onEnd = { [weak self] report, isPageOpen in
            guard let self else { return }
            // Now the hint "It starts locked" is right again.
            if report.mayBeLocked { self.hasRidden = false }
            if !isPageOpen { self.notices.tell(report.short, lasts: report.stop != nil) }
        }
    }

    private func connectLimit() {
        limit.clock = { [weak self] in self?.clock() ?? RideClock.now }
        limit.bike = { [weak self] in self?.bikeForLimit ?? LimitKnock.Bike() }
        limit.send = { [link] code, done in link.writeLimitCode(code, done: done) }
        limit.ask = { [link] in LimitRunner.readVersion(link) }
        limit.onState = { [weak self] in self?.limitState = $0 }
    }

    private var bikeForLimit: LimitKnock.Bike {
        var bike = LimitKnock.Bike(isReady: phase.isReady && blockedBuild == nil, isLockRunning: isSendingCode, isAway: !active || isWheelieOpen || !page.isOpen)
        if wheelieSnap.mode.isActive { bike.assist = .on } else if case .linkLost = wheelieSnap.mode { bike.assist = .lost }
        return bike
    }

    /// The slider was let go at this step.
    func setLimit(_ step: Int) { limit.choose(step) }

    private var bikeForLock: LockCode.Bike {
        var bike = LockCode.Bike(isReady: phase.isReady, build: build.live, isAssistActive: wheelieSnap.mode.isActive,
                                 isWheelieOpen: isWheelieOpen)
        switch versionStatus {
        case .some(.accepted): bike.version = .accepted
        case .some(.other), .some(.unknown): bike.version = .other
        case .none: bike.version = .unread
        }
        return bike
    }

    func stepAssist(up: Bool) {
        guard !isSendingCode else { return }
        notices.stepped()
        link.stepAssist(up: up)
    }
    func putNoticeAway() { notices.putAway() }
    func setLight(_ on: Bool) {
        // It would stand between two levels of a code.
        guard !isSendingCode else { return }
        link.setLight(on)
    }

    func startTrip() {
        guard currentTrip == nil else { return }
        let ride = Trip(start: Date(), socStart: batteryPct)
        currentTrip = ride
        rest = ForgottenRide(ride, now: clock(), wall: ride.start, sinceBoot: RideClock.sinceBoot)
        record(ride)
        distance.reset()
        startTripTimer()
        // GPS runs already, because a ride is started in front. The new updates may begin with the last place once more. The distance
        // was just reset and counts from there, and an equal or older speed changes nothing.
        startLocationInFront()
        persist()
    }

    func endTrip() {
        guard var t = currentTrip else { return }
        t.end = Date()
        if let b = batteryPct { t.socEnd = b }
        end(t)
    }

    /// 24 hours after the bike was last ridden, a ride that nobody ended is over (`ForgottenRide`).
    private func endForgotten(now: Double) {
        guard let t = currentTrip, var rest else { return }
        let over = rest.update(t, now: now, wall: Date(), sinceBoot: RideClock.sinceBoot, isLinked: phase.isReady,
                               bikeMph: watch.displayKmh(at: now).map { $0 / 1.609344 }, gpsMph: watch.gpsKmh(at: now).map { $0 / 1.609344 },
                               isBusy: wheelieSnap.mode.isActive || isSendingCode)
        // A few bytes, twice a minute.
        if over == nil && rest.isDue(now: now), let data = try? JSONEncoder().encode(rest) { UserDefaults.standard.set(data, forKey: Keys.rest) }
        self.rest = rest
        guard let over else { return }
        endedByItself = over.id
        UserDefaults.standard.set(over.id.uuidString, forKey: Keys.endedByItself)
        selfEnded.insert(over.id)
        saveSelfEnded()
        end(over)
    }

    private func saveSelfEnded() { UserDefaults.standard.set(selfEnded.map(\.uuidString), forKey: Keys.selfEnded) }

    /// Somebody has read that it ended by itself.
    func putEndedAway() {
        guard endedByItself != nil else { return }
        endedByItself = nil
        UserDefaults.standard.removeObject(forKey: Keys.endedByItself)
    }

    private func end(_ t: Trip) {
        trips.insert(t, at: 0)
        unsaved.add(t)
        currentTrip = nil
        rest = nil
        UserDefaults.standard.removeObject(forKey: Keys.rest)
        saveTrips()
        recorder.end()
        filter = nil
        path = PathLine()
        followRide()
        // As it is when the app goes to the back without a ride.
        if !active { location.stopUpdatingLocation() }
        tripTimer?.invalidate()
        tripTimer = nil
        persist()
    }

    /// If it fails, the ride that just ended stays in `trip.current`, and `look` tries again. First the list, then the readings
    /// of deleted rides, so a crash in between leaves a file that nobody needs and never a ride without its file.
    @discardableResult
    private func saveTrips() -> Bool {
        let saved = tripFile.save(trips)
        if let saved, saved.count != trips.count { trips = saved }
        let gone = unsaved.tried(isSaved: saved != nil, now: clock())
        if !gone.isEmpty { recorder.delete(gone) }
        return saved != nil
    }

    /// The rides without those that were just deleted.
    var shownTrips: [Trip] { trips.filter { !bin.rides.contains($0.id) } }

    func deleteTrip(_ ride: UUID) { bin.put(ride, now: clock()) }
    func undoDelete() { bin.undo() }

    /// Deletes for good: 5 s after the last one, or when "Undo" is out of sight.
    func emptyBin() {
        guard !bin.rides.isEmpty else { return }
        let gone = bin.empty()
        trips.removeAll { gone.contains($0.id) }
        unsaved.forget(gone)
        if !selfEnded.isDisjoint(with: gone) {
            selfEnded.subtract(gone)
            saveSelfEnded()
        }
        saveTrips()
        persist()
    }

    func resetEnergy() {
        energy.clearHistory()
        persist()
    }

    private func startTripTimer() {
        tripTimer?.invalidate()
        var ticks = 0
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            guard let self = self, var t = self.currentTrip else { return }
            if self.phase.isReady, let a = self.control?.assist, (0...4).contains(a) { t.secondsByAssist[a] += 1 }
            if let b = self.batteryPct {
                if t.socStart == nil { t.socStart = b }
                t.socEnd = b
            }
            self.currentTrip = t
            // iOS can close the app in the background without a word, and the ride may have been there for an hour.
            ticks += 1
            if !self.active && ticks % 30 == 0 { self.persist() }
        }
        RunLoop.main.add(timer, forMode: .common)
        tripTimer = timer
    }

    // MARK: - What is fresh

    /// Readings get old when nothing happens, so somebody has to look. Once a second is enough.
    private func startLooking() {
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.look() }
        RunLoop.main.add(timer, forMode: .common)
        lookTimer = timer
    }

    /// Publishes only what is different, because every screen listens.
    func look() {
        let now = clock()
        // VoiceOver needs longer to get to "Undo".
        if bin.isOver(at: now, after: UIAccessibility.isVoiceOverRunning ? 20 : RideBin.seconds) { emptyBin() }
        if unsaved.isDue(at: now), saveTrips() { persist() }
        func set<T: Equatable>(_ path: ReferenceWritableKeyPath<AppModel, T>, _ value: T) {
            if self[keyPath: path] != value { self[keyPath: path] = value }
        }
        set(\.reading, power.latest(at: now))
        set(\.hasRecentPower, power.peak(from: now - PowerLog.lag - 61, to: now, series: .amps) != nil)
        set(\.gpsSpeedMps, watch.gpsKmh(at: now).map { $0 / 3.6 })
        set(\.displaySpeedKmh, phase.isReady ? watch.displayKmh(at: now) : nil)
        set(\.speed, watch.speed(at: now))
        set(\.isPositionOld, position?.isOld(at: now) ?? false)
        let isBlocked = isWheelieOpen || wheelieSnap.mode.isActive
        set(\.isRiding, watch.update(now: now, linked: phase.isReady, blocked: isBlocked))
        set(\.isRidingTouched, watch.isTouched)
        page.update(now: now, mph: watch.speed(at: now)?.mph, readAt: watch.readAt(now), isRiding: watch.isRiding, isLeft: watch.isLeft,
                    hasDestination: guide != nil, isBlocked: isBlocked, isSending: limit.isSending)
        set(\.road, page.shown)
        runCompass()
        way.look(clock: clock, isAwake: active && !isBlocked, isSeen: page.isOpen, isStill: page.isStill, position: position,
                 isMetric: settings.unit == .kmh)
        if isRiding && phase.isReady { set(\.hasRidden, true) }
        endForgotten(now: now)
        lock.look()
        limit.look()
        keepAwake()
    }

    /// The only owner of the idle timer, except for build 8's wheelie screen, which sets it when it comes and goes. That
    /// can be after the riding page came, so this is asked again with every look, once a second at least.
    private func keepAwake() {
        MainActor.assumeIsolated {
            let phone = UIApplication.shared
            // In the background the screen is not this app's.
            if let change = StayAwake.change(from: phone.isIdleTimerDisabled, isRiding: page.keepsAwake && active,
                                             isWheelieOpen: isWheelieOpen && active) {
                phone.isIdleTimerDisabled = change
            }
        }
    }

    /// The word "Map" on the ruler.
    func openRoad() {
        page.open()
        look()
    }

    /// "Back to the bike", and the way out for VoiceOver, which cannot hold.
    func leaveRoad() {
        watch.leave()
        page.leave()
        look()
    }

    private func runCompass() {
        let isWanted = page.isOpen && active && !isWheelieOpen && CLLocationManager.headingAvailable()
        guard isWanted != isCompassOn else { return }
        isCompassOn = isWanted
        if isWanted {
            // Less than that is a trembling hand.
            location.headingFilter = 3
            location.startUpdatingHeading()
        } else {
            location.stopUpdatingHeading()
            compass.heard(nil)
        }
    }

    /// A finger alone on the numbers of the riding page. If it stays, the next look leaves the page.
    func touchRiding(isDown: Bool) {
        watch.touch(isDown: isDown, at: clock())
        // A finger that left the screen, and lifts now, has nothing more to say.
        guard isDown || isRidingTouched else { return }
        look()
        guard isDown else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + RideWatch.hold + 0.02) { [weak self] in self?.look() }
    }

    /// `age` is how many seconds ago the phone measured it.
    func heardGPS(mps: Double, age: Double = 0) {
        watch.gps(mps: mps, at: clock(), age: age)
        lock.heard(mph: Units.kmhToMph(Units.mpsToKmh(mps)), from: .gps, at: clock() - max(0, age))
        look()
    }

    // MARK: - Link events

    /// Also the way in for the simulator's demo.
    func handle(_ e: LinkEvent) {
        switch e {
        case let .phase(p):
            phase = p
            if !p.isReady {
                liveBatteryPct = nil
                hasRidden = false
                displayRangeKm = nil
                control = nil
                notices.linkEnded()
                odometer.linkEnded()
                // The display says its build while the services are read, before the sign-in.
                if p != .signingIn { build.linkEnded() }
                controllerVariant = nil
                allowUnreadableVersion = false
                if controllerVersionRaw != nil || versionStatus != nil {
                    controllerVersionRaw = nil
                    versionStatus = nil
                    pushVersionGate()
                }
                limit.heard(version: nil)
            }
            look()
        case let .devices(d):
            devices = d
        case let .record(r, raw):
            if let id = BikeProtocol.packetID(raw) {
                records[id] = RecordSeen(id: id, hex: BikeProtocol.hex(raw), kind: r.kind, at: Date())
            }
            // Record 0401 is newer than build 8's decoder, which calls it unknown.
            if let sample = PowerLog.decode(raw, t: clock()) {
                if power.add(sample) && currentTrip != nil { recorder.add(sample) }
                lock.heard(mA: sample.mA, at: sample.t)
                look()
            }
            apply(r)
        case let .control(c):
            control = c
            lock.heard(level: c.assist)
        case let .firmwareRevision(s):
            build.heard(s)
        case let .connectedDevice(id, name):
            rememberedID = id
            if rememberedName == nil { rememberedName = name }
            UserDefaults.standard.set(id.uuidString, forKey: Keys.deviceID)
        case let .ackStats(median, last):
            ackMedianMs = median
            ackLastMs = last
        case let .notice(text):
            notices.heard(text)
        case let .log(m):
            let f = DateFormatter()
            f.dateFormat = "HH:mm:ss"
            logLines.append("[\(f.string(from: Date()))] \(m)")
            if logLines.count > 200 { logLines.removeFirst(logLines.count - 200) }
        }
    }

    private func apply(_ r: TelemetryRecord) {
        switch r {
        case let .battery(pct):
            if liveBatteryPct != pct { liveBatteryPct = pct }
            if batteryPct != pct {
                batteryPct = pct
                energy.soc(pct)
                persist()
            }
        case let .speed(kmh):
            watch.display(kmh: kmh, at: clock())
            lock.heard(mph: Units.kmhToMph(kmh), from: .display, at: clock())
            look()
        case let .odometer(m):
            odometer.heard(m)
        case let .range(km):
            displayRangeKm = km
        case let .display(_, variant):
            if controllerVariant != variant { controllerVariant = variant }
        case let .versions(controller, _):
            if controller != 0 || controllerVersionRaw == nil {
                controllerVersionRaw = controller
                versionStatus = controller == 0 ? nil : BikeProtocol.controllerVersionStatus(controller)
                pushVersionGate()
                limit.heard(version: controller == 0 ? nil : Int(controller))
            }
        default:
            break
        }
    }

    // MARK: - Derived values for the dashboard

    var currentAssist: Int? { phase.isReady ? control?.assist : nil }

    var whPerMileForCurrentMode: Double? {
        guard let a = currentAssist else { return energy.overallWhPerMile }
        return energy.whPerMile(level: a) ?? energy.overallWhPerMile
    }

    var estimatedRangeMiles: Double? {
        guard let pct = liveBatteryPct else { return nil }
        return energy.rangeMiles(level: currentAssist ?? 0, percent: pct)
    }

    // MARK: - Location

    func requestLocation() {
        location.requestWhenInUseAuthorization()
    }

    private static let declaresBackgroundLocation =
        (Bundle.main.object(forInfoDictionaryKey: "UIBackgroundModes") as? [String])?.contains("location") == true

    /// After every change of the ride, the permission, and front or back. True when background location was just switched on.
    @discardableResult
    private func followRide() -> Bool {
        let isAllowed = [.authorizedWhenInUse, .authorizedAlways].contains(location.authorizationStatus)
        let isInFront = active && MainActor.assumeIsolated { UIApplication.shared.applicationState != .background }
        let new = gps.update(hasRide: currentTrip != nil, isAllowed: isAllowed && Self.declaresBackgroundLocation, isInFront: isInFront)
        if location.pausesLocationUpdatesAutomatically != new.pauses { location.pausesLocationUpdatesAutomatically = new.pauses }
        guard location.allowsBackgroundLocationUpdates != new.isInBackground else { return false }
        location.allowsBackgroundLocationUpdates = new.isInBackground
        return new.isInBackground
    }

    /// Updates that go on in the background have to begin after that was switched on, and in front: a ride from before may have asked
    /// for them in the background, where iOS does not give them to an app with permission for its use only. So when it was just
    /// switched on, they are asked for again. The last speed counts for 5 s, so nothing is missing meanwhile.
    private func startLocationInFront() {
        if followRide() { location.stopUpdatingLocation() }
        startLocationIfAllowed()
    }

    private func record(_ ride: Trip) {
        let now = clock()
        filter = PathFilter(from: now)
        path = PathLine()
        recorder.begin(ride, clock: now) { [weak self] old, samples in
            guard let self, self.currentTrip?.id == old.tripID else { return }
            self.path.put(before: old, samples: samples)
        }
    }

    /// The place, for the map and for the path of a running ride. Speed, distance and energy have had this update already
    /// and know nothing of this.
    private func follow(_ loc: CLLocation, age: Double) {
        let now = clock()
        let fix = GPSFix(t: now - max(0, age), spot: Spot(lat: loc.coordinate.latitude, lon: loc.coordinate.longitude),
                         accuracy: loc.horizontalAccuracy, mps: loc.speed >= 0 ? loc.speed : nil,
                         course: loc.course >= 0 ? loc.course : nil)
        if fix.accuracy >= 0 && now - fix.t < RideWatch.fresh { position = fix }
        guard currentTrip != nil, let point = filter?.accept(fix, now: now) else { return }
        path.add(point, amps: power.nearest(to: point.t, from: point.t - PowerLog.gap, to: point.t)?.amps)
        recorder.add(point)
    }

    private func startLocationIfAllowed() {
        switch location.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways:
            location.startUpdatingLocation()
        case .notDetermined:
            location.requestWhenInUseAuthorization()
        default:
            break
        }
    }
}

extension AppModel: CLLocationManagerDelegate {
    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        locationStatus = manager.authorizationStatus
        followRide()
        if active { startLocationIfAllowed() }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        for loc in locations {
            // Negative is "not known". The first location after a start can be an old one that the phone kept.
            let age = -loc.timestamp.timeIntervalSinceNow
            if loc.speed >= 0 && abs(age) < RideWatch.fresh { heardGPS(mps: loc.speed, age: age) }
            let d = distance.add(lat: loc.coordinate.latitude, lon: loc.coordinate.longitude,
                                 accuracy: loc.horizontalAccuracy)
            if var t = currentTrip {
                t.meters += d
                if loc.speed > t.maxSpeedMps { t.maxSpeedMps = loc.speed }
                currentTrip = t
            }
            if d > 0, let a = currentAssist {
                energy.addDistance(level: a, miles: Units.metersToMiles(d))
            }
            follow(loc, age: age)
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateHeading new: CLHeading) {
        compass.heard(new.headingAccuracy < 0 ? nil : new.trueHeading >= 0 ? new.trueHeading : new.magneticHeading)
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        // One failure says little. The last speed goes when it is 5 s old.
        look()
    }
}
