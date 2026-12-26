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

    init(
        date: Date = .now,
        practiceTitle: String,
        seconds: Double,
        extraSeconds: Double = 0,
        stillShare: Double? = nil,
        breathsPerMinute: Double? = nil,
        startHeartRate: Double? = nil,
        endHeartRate: Double? = nil,
        note: String = ""
    ) {
        self.date = date
        self.practiceTitle = practiceTitle
        self.seconds = seconds
        self.extraSeconds = extraSeconds
        self.stillShare = stillShare
        self.breathsPerMinute = breathsPerMinute
        self.startHeartRate = startHeartRate
        self.endHeartRate = endHeartRate
        self.note = note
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
    static let guideVoice = "guideVoice"
    static let sitMinutes = "sitMinutes"
    static let guidance = "guidance"
    static let sound = "sound"
    static let soundLevel = "soundLevel"
    static let lyingDown = "lyingDown"
}

enum GuideVoice {
    static let phone = "phone"
}
