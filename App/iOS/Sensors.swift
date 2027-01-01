import CoreMotion
import HealthKit
import Observation
import WatchConnectivity

/// Uses the iPhone's motion sensors to notice stillness, and breathing when the phone rests on the belly.
@MainActor
@Observable
final class BodySensor {
    enum Placement: String, CaseIterable, Identifiable {
        case lap, belly, pocket, away
        var id: String { rawValue }

        var label: String {
            switch self {
            case .lap: return "In my lap or hands"
            case .belly: return "On my belly (lying down)"
            case .pocket: return "In a pocket (standing)"
            case .away: return "Not on me"
            }
        }
    }

    let placement: Placement
    private(set) var stillness: Double?
    private(set) var breathsPerMinute: Double?
    /// How well the phone can follow breathing right now (belly placement only).
    private(set) var breathQuality: BellyBreathTracker.Quality = .settling
    /// Changes with every new motion sample, so a live trace can redraw.
    private(set) var traceVersion = 0
    /// Breaths the phone has counted (belly placement only).
    var breathCount: Int { belly.totalBreaths }
    private(set) var isAvailable = true

    /// Share of samples (after the first 30 seconds) where the body was still.
    var stillShare: Double? {
        guard countedSamples > 40 else { return nil }
        return Double(stillSamples) / Double(countedSamples)
    }

    @ObservationIgnored private let manager = CMMotionManager()
    @ObservationIgnored private var meter = StillnessMeter()
    @ObservationIgnored private(set) var belly = BellyBreathTracker()
    @ObservationIgnored private var startTime: Double?
    @ObservationIgnored private var stillSamples = 0
    @ObservationIgnored private var countedSamples = 0
    @ObservationIgnored private var breathRates: [Double] = []
    @ObservationIgnored private var lastBreathRecord: Double = 0

    /// Whether to follow breathing from the phone's tilt. On by default only on the belly,
    /// where it works best; the breathing test turns it on for the lap and pocket too.
    let tracksBreath: Bool

    init(placement: Placement, tracksBreath: Bool? = nil) {
        self.placement = placement
        self.tracksBreath = tracksBreath ?? (placement == .belly)
        // Standing sways more than sitting, so allow more movement before calling it restless.
        if placement == .pocket { meter.restlessRMS = 0.05 }
    }

    /// Average breathing rate across the session, when the phone could count it.
    var averageBreathsPerMinute: Double? {
        guard !breathRates.isEmpty else { return nil }
        return breathRates.reduce(0, +) / Double(breathRates.count)
    }

    func start() {
        guard placement != .away else { return }
        guard manager.isDeviceMotionAvailable else {
            isAvailable = false
            return
        }
        manager.deviceMotionUpdateInterval = 1.0 / 20.0
        manager.startDeviceMotionUpdates(to: .main) { [weak self] motion, _ in
            guard let motion else { return }
            MainActor.assumeIsolated {
                self?.handle(motion)
            }
        }
    }

    func stop() {
        manager.stopDeviceMotionUpdates()
    }

    private func handle(_ motion: CMDeviceMotion) {
        let t = motion.timestamp
        if startTime == nil { startTime = t }
        let elapsed = t - (startTime ?? t)

        let a = motion.userAcceleration
        let magnitude = (a.x * a.x + a.y * a.y + a.z * a.z).squareRoot()
        meter.add(acceleration: magnitude, at: t)
        stillness = meter.score

        if elapsed > 30, let score = meter.score {
            countedSamples += 1
            if score > 0.7 { stillSamples += 1 }
        }

        guard tracksBreath else { return }
        // The belly rising and falling rocks the phone very slightly.
        let g = motion.gravity
        belly.add(gravity: (g.x, g.y, g.z), acceleration: magnitude, at: t)
        breathQuality = belly.quality
        breathsPerMinute = belly.breathsPerMinute(now: t)
        traceVersion &+= 1
        if let bpm = breathsPerMinute, t - lastBreathRecord >= 10 {
            breathRates.append(bpm)
            lastBreathRecord = t
        }
    }
}

/// Uses AirPods head tracking to notice the head drifting from where it started.
@MainActor
@Observable
final class HeadSensor {
    private(set) var isConnected = false
    /// How far the head has tilted from its starting position, in degrees.
    private(set) var driftDegrees: Double?

    @ObservationIgnored private let manager = CMHeadphoneMotionManager()
    @ObservationIgnored private var reference: (pitch: Double, roll: Double)?
    @ObservationIgnored private var firstSample: Double?

    func start() {
        guard manager.isDeviceMotionAvailable else { return }
        manager.startDeviceMotionUpdates(to: .main) { [weak self] motion, _ in
            guard let motion else { return }
            MainActor.assumeIsolated {
                self?.handle(motion)
            }
        }
    }

    func stop() {
        manager.stopDeviceMotionUpdates()
    }

    /// Take the current position as upright.
    func recenter() {
        reference = nil
        firstSample = nil
    }

    private func handle(_ motion: CMDeviceMotion) {
        isConnected = true
        let t = motion.timestamp
        if firstSample == nil { firstSample = t }
        let pitch = motion.attitude.pitch
        let roll = motion.attitude.roll
        // Give people a few seconds to settle before taking their upright position.
        guard t - (firstSample ?? t) > 8 else { return }
        if reference == nil { reference = (pitch, roll) }
        guard let ref = reference else { return }
        let dp = pitch - ref.pitch
        let dr = roll - ref.roll
        driftDegrees = (dp * dp + dr * dr).squareRoot() * 180 / .pi
    }
}

/// Receives heart rate and wrist stillness from the Watch app, when it's running.
@MainActor
@Observable
final class WatchLink: NSObject, WCSessionDelegate {
    private(set) var heartRate: Double?
    private(set) var wristStillness: Double?
    /// Breathing the Watch estimates from the wrist, and its running count of breaths.
    private(set) var wristBreathsPerMinute: Double?
    private(set) var wristBreaths: Int?
    private(set) var wristMoves: Int?
    private(set) var lastUpdate: Date?
    /// Wrist slumps the Watch has noticed in its current session.
    private(set) var wristSlumps: Int?
    /// What to do when the Watch asks for a change during a session; set by the session screen.
    @ObservationIgnored var onCommand: ((WatchCommand) -> Void)?

    /// Watch data counts as live for 20 seconds after it arrives.
    var isLive: Bool {
        guard let lastUpdate else { return false }
        return Date.now.timeIntervalSince(lastUpdate) < 20
    }

    func activate() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    /// Ask the Watch app to start its session by itself: HealthKit wakes the Watch app with
    /// this workout configuration and it begins on its own, the way golf apps start a round
    /// from the phone. If the Watch app has never been opened, or its Health permission was
    /// never given, this quietly does nothing and the person can still start it by hand.
    func requestWatchStart() {
        guard HKHealthStore.isHealthDataAvailable() else { return }
        let config = HKWorkoutConfiguration()
        config.activityType = .mindAndBody
        config.locationType = .indoor
        HKHealthStore().startWatchApp(with: config) { _, _ in }
    }

    /// Ask the Watch to end its session quietly, for example when a sleep sit ends by itself.
    func requestWatchStop() {
        guard WCSession.isSupported(), WCSession.default.activationState == .activated else { return }
        let message = [WatchKeys.command: "stop"]
        if WCSession.default.isReachable {
            WCSession.default.sendMessage(message, replyHandler: nil) { _ in
                WCSession.default.transferUserInfo(message)
            }
        } else {
            WCSession.default.transferUserInfo(message)
        }
    }

    /// Tell the Watch how the session stands, so its controls show the same as the phone.
    func send(status: SessionStatus) {
        guard WCSession.isSupported(), WCSession.default.activationState == .activated,
              WCSession.default.isPaired, WCSession.default.isWatchAppInstalled else { return }
        let message: [String: Any] = [WatchKeys.status: status.dictionary]
        if WCSession.default.isReachable {
            WCSession.default.sendMessage(message, replyHandler: nil) { _ in
                try? WCSession.default.updateApplicationContext(message)
            }
        } else {
            try? WCSession.default.updateApplicationContext(message)
        }
    }

    /// A stay-awake tap on the wrist. Only sent while the Watch can be reached right now, so a tap
    /// never arrives late.
    /// `reached` runs when the Watch says it played the tap. Returns whether the tap was sent.
    @discardableResult
    func sendTap(level: Int, reached: @escaping @MainActor () -> Void = {}) -> Bool {
        guard WCSession.isSupported(), WCSession.default.activationState == .activated,
              WCSession.default.isReachable else { return false }
        WCSession.default.sendMessage([WatchKeys.command: "tap", WatchKeys.tapLevel: level],
                                      replyHandler: { reply in
                                          guard reply["played"] as? Bool == true else { return }
                                          Task { @MainActor in reached() }
                                      }, errorHandler: nil)
        return true
    }

    /// Stay-awake taps switched off: the Watch drops any tap still to come (the firmest tap's second buzz).
    func sendTapCancel() {
        guard WCSession.isSupported(), WCSession.default.activationState == .activated,
              WCSession.default.isReachable else { return }
        WCSession.default.sendMessage([WatchKeys.command: "tapCancel"], replyHandler: nil, errorHandler: nil)
    }

    /// The phone's session is over: the Watch goes back to its own screen.
    func sendSessionEnded() {
        guard WCSession.isSupported(), WCSession.default.activationState == .activated,
              WCSession.default.isPaired, WCSession.default.isWatchAppInstalled else { return }
        let message: [String: Any] = [WatchKeys.command: "ended"]
        try? WCSession.default.updateApplicationContext(message)
        if WCSession.default.isReachable {
            WCSession.default.sendMessage(message, replyHandler: nil, errorHandler: nil)
        }
    }

    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {}

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        if let raw = message[WatchKeys.command] as? String, let command = WatchCommand(rawValue: raw) {
            Task { @MainActor in self.onCommand?(command) }
            return
        }
        let slumps = message[WatchKeys.slumps] as? Int
        let hr = message[WatchKeys.heartRate] as? Double
        let still = message[WatchKeys.stillness] as? Double
        let breathRate = message[WatchKeys.breathRate] as? Double
        let breaths = message[WatchKeys.breaths] as? Int
        let moves = message[WatchKeys.breathMoves] as? Int
        Task { @MainActor in
            if let hr { self.heartRate = hr }
            if let still { self.wristStillness = still }
            self.wristBreathsPerMinute = breathRate
            if let breaths { self.wristBreaths = breaths }
            if let moves { self.wristMoves = moves }
            self.wristSlumps = slumps
            self.lastUpdate = .now
        }
    }
}
