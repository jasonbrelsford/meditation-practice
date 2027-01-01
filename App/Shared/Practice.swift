import Foundation

/// A paced breath: seconds in, seconds out.
struct BreathPace: Codable, Hashable {
    var inhale: Double
    var exhale: Double

    var breathsPerMinute: Double { 60 / (inhale + exhale) }

    static let settling = BreathPace(inhale: 4, exhale: 6)
    static let sinking = BreathPace(inhale: 4, exhale: 8)
}

/// One step of a guided session.
struct Step: Identifiable, Hashable {
    enum Phase: String, Codable { case settle, orbit, root, close, rest }

    let id = UUID()
    var phase: Phase
    var title: String
    /// What the voice says when the step starts. Empty means silence.
    var cue: String
    /// What the screen shows during the step.
    var detail: String
    var seconds: Double
    var focus: FocusPoint?
    var pace: BreathPace?
    /// Ring the bell as the step starts.
    var bell: Bool = false
    /// Recorded voice clips to play, in order, when the step starts. See VoiceLines.
    var clips: [String] = []
}

/// A whole guided practice.
struct Practice: Identifiable, Hashable {
    enum Kind: String, Codable { case smallCirculation, standingRoot, openSit, path, sleep }

    var kind: Kind
    var title: String
    var subtitle: String
    var steps: [Step]
    /// When the set time is up, ring the bell and let the person keep sitting until they finish.
    var openEnded: Bool = false
    /// Played when the set time is up, in an open-ended practice.
    var endClips: [String] = []
    /// Whether coaching lines may be spoken. Off for quiet sits.
    var allowsCoaching = true
    /// A practice to fall asleep in: nothing may wake you, and it ends by itself.
    var isSleep = false
    /// In the sleep practice, when the sound starts easing toward sleep, in seconds from the start
    /// (just after the first paced breaths), and how long the easing takes. There's no point where the
    /// meditation ends and sleep begins: the sound just keeps easing, too slowly to notice.
    var sleepRampStart: Double = 60
    var sleepRampSeconds: Double = 1500
    /// The stage of the Deepening path, or 0 for other practices.
    var pathStage = 0
    /// Sits that show a clock instead of the points diagram.
    var isSit: Bool { kind == .openSit || kind == .path || kind == .sleep }

    var id: String { kind.rawValue }
    var totalSeconds: Double { steps.reduce(0) { $0 + $1.seconds } }
    var minutes: Int { Int((totalSeconds / 60).rounded()) }
}

/// How the voice names the points.
enum PointNaming: String, CaseIterable, Codable, Identifiable {
    case traditional, plain, both
    var id: String { rawValue }

    var label: String {
        switch self {
        case .traditional: return "Chinese names"
        case .plain: return "Plain names"
        case .both: return "Both"
        }
    }

    func spoken(_ point: FocusPoint) -> String {
        switch self {
        case .traditional: return point.spokenName
        case .plain: return point.plainName
        case .both: return "\(point.spokenName), \(point.plainName.lowercased())"
        }
    }

    /// The recorded clips that name a point this way.
    func clips(_ point: FocusPoint) -> [String] {
        switch self {
        case .traditional: return ["name_\(point.rawValue)"]
        case .plain: return ["plain_\(point.rawValue)"]
        case .both: return ["name_\(point.rawValue)", "plain_\(point.rawValue)"]
        }
    }
}

/// How much the guide speaks during an open sit.
enum Guidance: String, CaseIterable, Codable, Identifiable {
    /// "asNeeded" replaced "full" (a reminder every five minutes) on Dec 26: the guide speaks only when needed.
    case asNeeded, light, silent
    var id: String { rawValue }

    var label: String {
        switch self {
        case .asNeeded: return "Only when needed"
        case .light: return "Light voice"
        case .silent: return "Silent with bells"
        }
    }

    var note: String { note(bells: true) }

    /// What this choice does, worded for whether bells and the phone's taps are on.
    func note(bells: Bool, taps: Bool = true) -> String {
        switch self {
        case .asNeeded:
            return (bells ? "No voice unless you need it. A bell starts and ends the sit." : "No voice unless you need it. The sit starts and ends quietly.")
                + " The guide speaks only if your heart rate or breathing shows you could use a hand; with no Watch or breath reading, it stays silent."
        case .light: return "A few words to settle at the start and to ground at the end. Silence between."
        case .silent:
            return bells ? "No voice. A soft bell at the start, every 15 minutes, and at the end."
                : (taps ? "No voice and no bells. A soft tap on the phone at the end."
                        : "No voice, no bells and no taps, so nothing marks the end. The clock on screen shows the time left.")
        }
    }
}

/// Speed of the small circulation, in seconds per point.
enum OrbitPace: String, CaseIterable, Codable, Identifiable {
    case slow, steady, brisk
    var id: String { rawValue }

    var secondsPerPoint: Double {
        switch self {
        case .slow: return 12
        case .steady: return 8
        case .brisk: return 5
        }
    }

    var label: String {
        switch self {
        case .slow: return "Slow"
        case .steady: return "Steady"
        case .brisk: return "Brisk"
        }
    }
}
