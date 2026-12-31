import CoreMotion
import HealthKit
import Observation
import WatchConnectivity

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

    @ObservationIgnored private let store = HKHealthStore()
    @ObservationIgnored private var session: HKWorkoutSession?
    @ObservationIgnored private var builder: HKLiveWorkoutBuilder?
    @ObservationIgnored private let motion = CMMotionManager()
    @ObservationIgnored private var meter = StillnessMeter()
    @ObservationIgnored private var breath = BellyBreathTracker()
    @ObservationIgnored private var sendTimer: Timer?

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
        isRunning = false
        send()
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
            errorMessage = nil
            startMotion()
            breath = BellyBreathTracker()
            sendTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
                Task { @MainActor in self?.send() }
            }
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
        WCSession.default.sendMessage(message, replyHandler: nil, errorHandler: nil)
    }

    fileprivate func update(heartRate bpm: Double) {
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

    // The phone asks the Watch to end its session (a sleep sit ending by itself). No sound, no tap.
    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        if message[WatchKeys.command] as? String == "stop" { Task { @MainActor in self.stopIfRunning() } }
    }

    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        if userInfo[WatchKeys.command] as? String == "stop" { Task { @MainActor in self.stopIfRunning() } }
    }
}
