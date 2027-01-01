import SwiftUI
import SwiftData

@main
struct MeditationPracticeApp: App {
    @State private var watch = WatchLink()

    var body: some Scene {
        WindowGroup {
            HomeView()
                .environment(watch)
                .onAppear { watch.activate() }
                // Check Orbit Plus with the App Store at launch, so a lapsed or refunded plan is noticed.
                .task { await OrbitStore.shared.load() }
        }
        .modelContainer(for: SessionRecord.self)
    }
}

/// One finished session, kept on the device.
@Model
final class SessionRecord {
    var date: Date
    var practiceTitle: String
    var seconds: Double
    /// Seconds sat past the set time in an open sit (already included in `seconds`).
    var extraSeconds: Double = 0
    /// Share of the session the body was still, 0...1.
    var stillShare: Double?
    var breathsPerMinute: Double?
    var startHeartRate: Double?
    var endHeartRate: Double?
    var note: String
    /// How settled the sit felt, 1 (restless) to 5 (very settled); 0 when not rated.
    var rating: Int = 0
    /// The Open Sit guidance level, sound and position, for finding patterns.
    var guidance: String = ""
    var sound: String = ""
    var lyingDown: Bool = false
    /// The Deepening path stage (0 for other practices) and the time that was set, for opening the next stage.
    var pathStage: Int = 0
    var setSeconds: Double = 0
    /// Battery at the start and end of the sit, 0 to 1, so you can see what listening costs.
    var batteryStart: Double?
    var batteryEnd: Double?
    /// A sleep sit: kept in the history, but left out of Your patterns and the resting heart rate.
    var sleep: Bool = false
    /// The settings the session started with and ended with, as SessionSetup JSON ("" for sessions
    /// saved before settings were kept).
    var setupStart: String = ""
    var setupEnd: String = ""
    /// Taps in the session: the phone's own (at each point and the end), and stay-awake taps sent
    /// to the Watch and how many the Watch said it played. Counted only since `tapsCounted`.
    var tapsCounted: Bool = false
    var phoneTaps: Int = 0
    var stayAwakeSent: Int = 0
    var stayAwakeReached: Int = 0

    /// What pattern-finding uses from this sit.
    var features: SitFeatures {
        SitFeatures(
            date: date,
            practice: practiceTitle,
            minutes: seconds / 60,
            extraMinutes: extraSeconds / 60,
            rating: rating,
            guidance: guidance,
            sound: sound,
            lyingDown: lyingDown,
            stillShare: stillShare,
            breathsPerMinute: breathsPerMinute,
            heartRateDrop: startHeartRate.flatMap { start in endHeartRate.map { start - $0 } }
        )
    }

    init(
        date: Date = .now,
        practiceTitle: String,
        seconds: Double,
        extraSeconds: Double = 0,
        stillShare: Double? = nil,
        breathsPerMinute: Double? = nil,
        startHeartRate: Double? = nil,
        endHeartRate: Double? = nil,
        note: String = "",
        rating: Int = 0,
        guidance: String = "",
        sound: String = "",
        lyingDown: Bool = false,
        pathStage: Int = 0,
        setSeconds: Double = 0,
        batteryStart: Double? = nil,
        batteryEnd: Double? = nil,
        sleep: Bool = false,
        setupStart: String = "",
        setupEnd: String = "",
        tapsCounted: Bool = false,
        phoneTaps: Int = 0,
        stayAwakeSent: Int = 0,
        stayAwakeReached: Int = 0
    ) {
        self.sleep = sleep
        self.setupStart = setupStart
        self.setupEnd = setupEnd
        self.tapsCounted = tapsCounted
        self.phoneTaps = phoneTaps
        self.stayAwakeSent = stayAwakeSent
        self.stayAwakeReached = stayAwakeReached
        self.batteryStart = batteryStart
        self.batteryEnd = batteryEnd
        self.date = date
        self.practiceTitle = practiceTitle
        self.seconds = seconds
        self.extraSeconds = extraSeconds
        self.stillShare = stillShare
        self.breathsPerMinute = breathsPerMinute
        self.startHeartRate = startHeartRate
        self.endHeartRate = endHeartRate
        self.note = note
        self.rating = rating
        self.guidance = guidance
        self.sound = sound
        self.lyingDown = lyingDown
        self.pathStage = pathStage
        self.setSeconds = setSeconds
    }
}

/// Choices that stay between sessions.
enum Prefs {
    static let rounds = "rounds"
    static let pace = "orbitPace"
    static let naming = "naming"
    static let voice = "voiceOn"
    static let bell = "bellOn"
    static let coach = "coachOn"
    static let placement = "placement"
    static let standMinutes = "standMinutes"
    /// A recorded voice's id, or GuideVoice.phone. Empty means the first recorded voice.
    /// A new key since the recorded voices arrived, so anyone who only had the phone voice
    /// to choose from starts on a recorded voice.
    static let guideVoice = "guideVoiceRecorded"
    static let sitMinutes = "sitMinutes"
    /// A new key since "Full voice" became "Only when needed", so everyone starts on it.
    static let guidance = "guidanceV2"
    /// Voice commands during a sit; off until turned on, since they need the microphone.
    static let voiceCommands = "voiceCommands"
    /// The sleep practice: how long the opening meditation and the sleep part last, in minutes.
    static let sleepOpening = "sleepOpeningMinutes"
    static let sleepLength = "sleepLengthMinutes"
    /// Minutes from the start of Sleep when you settled, on past nights, kept on the phone ("12.5,18").
    static let sleepSettles = "sleepSettlesV2"
    /// The guide's quiet lines at the start of Sleep: off unless switched on.
    static let sleepVoice = "sleepVoice"
    /// What was said about changes ("I like that", "I don't want that"), as JSON.
    static let voiceFeedback = "voiceFeedback"
    static let sound = "sound"
    static let soundLevel = "soundLevel"
    static let lyingDown = "lyingDown"
    static let pathAllOpen = "pathAllOpen"
    static let beat = "beatOn"
    /// The background sound's layers, like "chord+heartbeat+beat". A new key, so older single
    /// sound choices are left behind and everyone starts on the new default.
    static let soundLayers = "soundLayers"
    /// Stay-awake taps on the Watch: off unless switched on, and never in Sleep.
    static let stayAwake = "stayAwakeTaps"
    /// The phone's own soft taps, at each point and when the time is up: on unless switched off.
    static let phoneTaps = "phoneTaps"
    /// A short written tip after a sit, from your own rated sits: on unless switched off.
    static let tips = "tipsAfterSession"
    /// When each tip was last shown, as JSON ({"layer:rain": 1798800000}), so it isn't repeated soon.
    static let tipsShown = "tipsShown"
}

enum GuideVoice {
    static let phone = "phone"
}
