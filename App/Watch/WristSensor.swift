import CoreMotion
import HealthKit
import Observation
import WatchConnectivity
import WatchKit

/// Runs a Mind and Body session on the Watch for live heart rate, measures wrist stillness,
/// and sends both to the iPhone every few seconds.
@MainActor
@Observable
final class WristSensor: NSObject {
    /// The one sensor the Watch app and its app delegate share, so a session the phone
    /// starts (through HealthKit's startWatchApp) runs on the same sensor the screen shows.
    static let shared = WristSensor()
    private(set) var isRunning = false
    private(set) var heartRate: Double?
    private(set) var stillness: Double?
    private(set) var errorMessage: String?
    /// Breathing estimated from the wrist's tiny tilts, when the hand rests on the belly or lap.
    private(set) var breathsPerMinute: Double?
    /// The session running on the iPhone, as the phone last described it, and when that arrived.
    private(set) var phone: SessionStatus?
    private(set) var phoneUpdatedAt: Date?
    /// Shown when the phone couldn't be reached for a control.
    private(set) var phoneMessage: String?
    /// The phone's session is paused, so heart rate and motion are paused too.
    private(set) var isPaused = false

    @ObservationIgnored private let store = HKHealthStore()
    @ObservationIgnored private var session: HKWorkoutSession?
    @ObservationIgnored private var builder: HKLiveWorkoutBuilder?
    @ObservationIgnored private let motion = CMMotionManager()
    @ObservationIgnored private var meter = StillnessMeter()
    @ObservationIgnored private var breath = BellyBreathTracker()
    @ObservationIgnored private var sendTimer: Timer?
    @ObservationIgnored private var slumps = SlumpDetector()
    @ObservationIgnored private var startedAt: Date?
    @ObservationIgnored private var pausedSince: Date?
    @ObservationIgnored private var lastPhoneStatus: Date?
    @ObservationIgnored private var idleTimer: Timer?
    /// The firmest tap's second buzz, waiting to play, so switching taps off can call it off.
    @ObservationIgnored private var pendingBuzz: DispatchWorkItem?

    override init() {
        super.init()
        if WCSession.isSupported() {
            WCSession.default.delegate = self
            WCSession.default.activate()
        }
    }

    func start() {
        guard !isRunning else { return }
        guard HKHealthStore.isHealthDataAvailable() else {
            errorMessage = "Health data isn't available on this Watch."
            return
        }
        let heartRateType = HKQuantityType(.heartRate)
        let share: Set<HKSampleType> = [HKObjectType.workoutType()]
        let read: Set<HKObjectType> = [heartRateType, HKObjectType.workoutType()]
        store.requestAuthorization(toShare: share, read: read) { [weak self] granted, error in
            Task { @MainActor in
                guard let self else { return }
                if granted {
                    self.beginSession()
                } else {
                    self.errorMessage = error?.localizedDescription ?? "Heart rate permission wasn't given."
                }
            }
        }
    }

    func stopIfRunning() {
        if isRunning { stop() }
    }

    func stop() {
        session?.end()
        motion.stopDeviceMotionUpdates()
        sendTimer?.invalidate()
        sendTimer = nil
        idleTimer?.invalidate()
        idleTimer = nil
        isRunning = false
        isPaused = false
        pausedSince = nil
        startedAt = nil
        send()
    }

    /// The phone's session paused: pause the workout (no heart rate collected), stop motion and
    /// sending. A long pause ends the Watch's session altogether; the phone starts it again on resume.
    private func pauseMeasuring() {
        guard isRunning, !isPaused else { return }
        isPaused = true
        pausedSince = .now
        session?.pause()
        motion.stopDeviceMotionUpdates()
        sendTimer?.invalidate()
        sendTimer = nil
        send()
    }

    private func resumeMeasuring() {
        guard isRunning, isPaused else { return }
        isPaused = false
        pausedSince = nil
        session?.resume()
        slumps.restart()
        startMotion()
        startSending()
    }

    private func startSending() {
        sendTimer?.invalidate()
        sendTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.send() }
        }
    }

    /// Stop by itself when nothing needs the readings: a long pause, the phone gone quiet mid-session,
    /// or no session ever starting on the phone.
    private func checkIdle() {
        guard isRunning, let startedAt else { return }
        let now = Date.now.timeIntervalSinceReferenceDate
        if WatchIdleRule.shouldStop(now: now, startedAt: startedAt.timeIntervalSinceReferenceDate,
                                    lastPhoneStatus: lastPhoneStatus?.timeIntervalSinceReferenceDate,
                                    pausedSince: pausedSince?.timeIntervalSinceReferenceDate) {
            stop()
        }
    }

    private func beginSession() {
        let config = HKWorkoutConfiguration()
        config.activityType = .mindAndBody
        config.locationType = .indoor
        do {
            let session = try HKWorkoutSession(healthStore: store, configuration: config)
            let builder = session.associatedWorkoutBuilder()
            builder.dataSource = HKLiveWorkoutDataSource(healthStore: store, workoutConfiguration: config)
            session.delegate = self
            builder.delegate = self
            self.session = session
            self.builder = builder
            let start = Date()
            session.startActivity(with: start)
            builder.beginCollection(withStart: start) { _, _ in }
            isRunning = true
            isPaused = false
            pausedSince = nil
            startedAt = start
            errorMessage = nil
            startMotion()
            breath = BellyBreathTracker()
            slumps = SlumpDetector()
            startSending()
            idleTimer?.invalidate()
            idleTimer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in
                Task { @MainActor in self?.checkIdle() }
            }
            // Started while the phone's session is paused: wait, measuring nothing.
            if phone?.isPaused == true { pauseMeasuring() }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func startMotion() {
        guard motion.isDeviceMotionAvailable else { return }
        motion.deviceMotionUpdateInterval = 1.0 / 20.0
        motion.startDeviceMotionUpdates(to: .main) { [weak self] data, _ in
            guard let data else { return }
            MainActor.assumeIsolated {
                guard let self else { return }
                let a = data.userAcceleration
                let magnitude = (a.x * a.x + a.y * a.y + a.z * a.z).squareRoot()
                self.meter.add(acceleration: magnitude, at: data.timestamp)
                self.stillness = self.meter.score
                let g = data.gravity
                self.breath.add(gravity: (g.x, g.y, g.z), acceleration: magnitude, at: data.timestamp)
                self.breathsPerMinute = self.breath.breathsPerMinute(now: data.timestamp)
                // A wrist raised to look at the screen isn't a slump.
                let screenInUse = WKApplication.shared().applicationState == .active
                _ = self.slumps.add(gravity: (g.x, g.y, g.z), acceleration: magnitude, still: self.stillness,
                                    screenInUse: screenInUse, at: data.timestamp)
            }
        }
    }

    private func send() {
        guard WCSession.default.activationState == .activated, WCSession.default.isReachable else { return }
        var message: [String: Any] = [WatchKeys.state: isRunning ? "running" : "stopped"]
        if let heartRate { message[WatchKeys.heartRate] = heartRate }
        if let stillness { message[WatchKeys.stillness] = stillness }
        if let breathsPerMinute { message[WatchKeys.breathRate] = breathsPerMinute }
        message[WatchKeys.breaths] = breath.totalBreaths
        message[WatchKeys.breathMoves] = breath.moves
        message[WatchKeys.slumps] = slumps.count
        WCSession.default.sendMessage(message, replyHandler: nil, errorHandler: nil)
    }

    /// Ask the phone to change something in its session. Only sent while the phone can be reached
    /// right now, so a pause or an end never arrives late.
    func send(_ command: WatchCommand) {
        guard WCSession.default.activationState == .activated, WCSession.default.isReachable else {
            phoneMessage = "Can't reach your iPhone right now."
            return
        }
        phoneMessage = nil
        WCSession.default.sendMessage([WatchKeys.command: command.rawValue], replyHandler: nil) { [weak self] _ in
            Task { @MainActor in self?.phoneMessage = "Can't reach your iPhone right now." }
        }
    }

    /// The session on the phone, if it has been heard from in the last minute.
    func livePhone(at now: Date) -> (status: SessionStatus, age: Double)? {
        guard let phone, let at = phoneUpdatedAt else { return nil }
        let age = now.timeIntervalSince(at)
        return age < 60 ? (phone, age) : nil
    }

    fileprivate func receive(status: SessionStatus) {
        phone = status
        phoneUpdatedAt = .now
        lastPhoneStatus = .now
        phoneMessage = nil
        if !status.stayAwake || status.isPaused { cancelTaps() }
        if status.isPaused { pauseMeasuring() } else { resumeMeasuring() }
    }

    fileprivate func phoneEnded() {
        phone = nil
        phoneUpdatedAt = nil
    }

    /// A stay-awake tap: soft first, firmer if the phone asks again.
    fileprivate func tap(level: Int) {
        let device = WKInterfaceDevice.current()
        switch level {
        case ...1: device.play(.click)
        case 2: device.play(.directionUp)
        default:
            device.play(.notification)
            pendingBuzz?.cancel()
            let buzz = DispatchWorkItem { device.play(.notification) }
            pendingBuzz = buzz
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2, execute: buzz)
        }
    }

    fileprivate func cancelTaps() {
        pendingBuzz?.cancel()
        pendingBuzz = nil
    }

    fileprivate func update(heartRate bpm: Double) {
        guard !isPaused else { return }
        heartRate = bpm
    }

    fileprivate func finishWorkout(at date: Date) {
        guard let builder else { return }
        builder.endCollection(withEnd: date) { _, _ in
            builder.finishWorkout { _, _ in }
        }
        self.session = nil
        self.builder = nil
    }
}

extension WristSensor: HKWorkoutSessionDelegate {
    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didChangeTo toState: HKWorkoutSessionState, from fromState: HKWorkoutSessionState, date: Date) {
        if toState == .ended {
            Task { @MainActor in self.finishWorkout(at: date) }
        }
    }

    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: Error) {
        let message = error.localizedDescription
        Task { @MainActor in
            self.errorMessage = message
            self.isRunning = false
        }
    }
}

extension WristSensor: HKLiveWorkoutBuilderDelegate {
    nonisolated func workoutBuilderDidCollectEvent(_ workoutBuilder: HKLiveWorkoutBuilder) {}

    nonisolated func workoutBuilder(_ workoutBuilder: HKLiveWorkoutBuilder, didCollectDataOf collectedTypes: Set<HKSampleType>) {
        let type = HKQuantityType(.heartRate)
        guard collectedTypes.contains(type),
              let quantity = workoutBuilder.statistics(for: type)?.mostRecentQuantity() else { return }
        let bpm = quantity.doubleValue(for: HKUnit.count().unitDivided(by: .minute()))
        Task { @MainActor in self.update(heartRate: bpm) }
    }
}

extension WristSensor: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {}

    // From the phone: its session's status, a stay-awake tap, the session ending, or a request
    // to end the Watch's session (a sit ending, or a sleep sit ending by itself with no sound or tap).
    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        handle(message)
    }

    // A stay-awake tap asks for an answer, so the phone can count the taps that reached the Watch.
    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any],
                             replyHandler: @escaping ([String: Any]) -> Void) {
        if message[WatchKeys.command] as? String == "tap" {
            let level = message[WatchKeys.tapLevel] as? Int ?? 1
            Task { @MainActor in
                self.tap(level: level)
                replyHandler(["played": true])
            }
        } else {
            handle(message)
            replyHandler([:])
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        if userInfo[WatchKeys.command] as? String == "stop" { Task { @MainActor in self.stopIfRunning() } }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        handle(applicationContext)
    }

    private nonisolated func handle(_ message: [String: Any]) {
        if let d = message[WatchKeys.status] as? [String: Any], let status = SessionStatus(d) {
            Task { @MainActor in self.receive(status: status) }
        }
        switch message[WatchKeys.command] as? String {
        case "stop": Task { @MainActor in self.stopIfRunning() }
        case "ended": Task { @MainActor in self.phoneEnded(); self.cancelTaps() }
        case "tapCancel": Task { @MainActor in self.cancelTaps() }
        case "tap":
            let level = message[WatchKeys.tapLevel] as? Int ?? 1
            Task { @MainActor in self.tap(level: level) }
        default: break
        }
    }
}
