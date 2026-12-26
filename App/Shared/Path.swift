import Foundation

/// The Deepening path: seven guided sits that build on each other, each one opening after
/// some practice with the one before. The order of steps is adapted from a 1983 US Army
/// paper on meditation training; the words and exercises are Orbit's own. They are inner
/// exercises for attention and imagination, with no claims beyond your own experience.
enum PathStage: Int, CaseIterable, Identifiable, Codable {
    case setDown = 1, hum, soften, restingAwake, wide, remember, ahead
    var id: Int { rawValue }

    var title: String {
        switch self {
        case .setDown: return "Set it down"
        case .hum: return "Hum"
        case .soften: return "Soften the body"
        case .restingAwake: return "Body resting, mind awake"
        case .wide: return "Wide awareness"
        case .remember: return "A calm memory"
        case .ahead: return "A day ahead"
        }
    }

    var summary: String {
        switch self {
        case .setDown: return "Put what's on your mind into an imagined box and close the lid."
        case .hum: return "Add one long, low hum on the out-breath and feel it in the chest and head."
        case .soften: return "Add a quiet intention and let the body soften from the feet up."
        case .restingAwake: return "Let the body rest heavy and still while the mind stays clear and watching."
        case .wide: return "Widen your attention to fill the room; rest a question or a picture of a goal there."
        case .remember: return "From that wide, quiet place, let a calm memory become vivid."
        case .ahead: return "From the same place, picture a day ahead going the way you'd like."
        }
    }

    var defaultMinutes: Int {
        switch self {
        case .setDown, .hum: return 15
        case .soften, .restingAwake: return 20
        case .wide, .remember: return 25
        case .ahead: return 30
        }
    }
}

/// How far someone has come along the path, from their own sits.
struct PathProgress {
    /// Sits of a stage that count toward opening the next one.
    static let sitsToOpenNext = 3
    /// Of those, how many must be rated 3 or more (or left unrated).
    static let settledToOpenNext = 2

    struct Sit {
        var stage: Int
        /// Share of the set time actually sat, 0...1 or more.
        var completed: Double
        /// 1 to 5, or 0 if not rated.
        var rating: Int
    }

    let sits: [Sit]
    /// The person chose to open every stage.
    var allOpen = false

    func countingSits(for stage: PathStage) -> [Sit] {
        sits.filter { $0.stage == stage.rawValue && $0.completed >= 0.8 }
    }

    /// Whether a stage's own practice is enough to open the next one.
    func isPractised(_ stage: PathStage) -> Bool {
        let done = countingSits(for: stage)
        let settled = done.filter { $0.rating == 0 || $0.rating >= 3 }
        return done.count >= Self.sitsToOpenNext && settled.count >= Self.settledToOpenNext
    }

    func isOpen(_ stage: PathStage) -> Bool {
        if allOpen || stage == .setDown { return true }
        guard let previous = PathStage(rawValue: stage.rawValue - 1) else { return true }
        return isOpen(previous) && isPractised(previous)
    }

    /// The furthest stage that's open.
    var current: PathStage {
        PathStage.allCases.last { isOpen($0) } ?? .setDown
    }
}

extension PracticeLibrary {
    /// One stage of the path as an open-ended sit: the stage's preparation and exercise,
    /// then quiet sitting until the set time, then a bell and you can keep going.
    static func pathStage(_ stage: PathStage, minutes: Int? = nil, guidance: Guidance = .full,
                          lyingDown: Bool = false) -> Practice {
        struct Segment {
            var group: String
            var title: String
            var seconds: Double
            var clips: [String]
            /// Spoken in light guidance too.
            var core = false
        }
        let n = stage.rawValue
        var segments: [Segment] = []
        // The preparation grows with the path and gets shorter as it becomes familiar.
        let brief = n >= 3
        segments.append(Segment(group: "settle", title: "Settle", seconds: lyingDown ? 60 : 40,
                                clips: [lyingDown ? "intro_belly" : "intro_settle"]))
        if brief {
            segments.append(Segment(group: "box", title: "Set it down", seconds: 45,
                                    clips: ["path_box_1", "path_box_2"], core: n == 1))
            segments.append(Segment(group: "box", title: "Close the lid", seconds: 15, clips: ["path_box_3"]))
        } else {
            segments.append(Segment(group: "box", title: "A box beside you", seconds: 20, clips: ["path_box_1"], core: true))
            segments.append(Segment(group: "box", title: "Set it down", seconds: 70, clips: ["path_box_2"], core: true))
            segments.append(Segment(group: "box", title: "Close the lid", seconds: 20, clips: ["path_box_3"], core: true))
        }
        if n >= 2 {
            if n == 2 {
                segments.append(Segment(group: "hum", title: "Hum", seconds: 40, clips: ["path_hum_1"], core: true))
                segments.append(Segment(group: "hum", title: "Feel the hum", seconds: 60, clips: ["path_hum_2"], core: true))
            } else {
                segments.append(Segment(group: "hum", title: "Hum", seconds: 50, clips: ["path_hum_1", "path_hum_2"]))
            }
        }
        if n >= 3 {
            segments.append(Segment(group: "intent", title: "Intention", seconds: 20, clips: ["path_intent"], core: n == 3))
            let each: Double = n == 3 ? 45 : 25
            for i in 1...4 {
                segments.append(Segment(group: "soften", title: "Soften", seconds: each, clips: ["path_relax_\(i)"], core: n == 3))
            }
        }
        if n >= 4 {
            segments.append(Segment(group: "awake", title: "Resting, awake", seconds: n == 4 ? 90 : 60,
                                    clips: ["path_awake_1"], core: n == 4))
        }
        if n >= 5 {
            segments.append(Segment(group: "wide", title: "Widen", seconds: 75, clips: ["path_wide_1"], core: n == 5))
        }
        switch stage {
        case .wide:
            segments.append(Segment(group: "question", title: "A question", seconds: 120, clips: ["path_wide_2"], core: true))
            segments.append(Segment(group: "picture", title: "A picture", seconds: 120, clips: ["path_wide_3"], core: true))
        case .remember:
            segments.append(Segment(group: "memory", title: "A calm memory", seconds: 60, clips: ["path_past_1"], core: true))
            segments.append(Segment(group: "memory", title: "Let it be vivid", seconds: 180, clips: ["path_past_2"], core: true))
        case .ahead:
            segments.append(Segment(group: "ahead", title: "A day ahead", seconds: 60, clips: ["path_ahead_1"], core: true))
            segments.append(Segment(group: "ahead", title: "Live it for a while", seconds: 180, clips: ["path_ahead_2"], core: true))
        default:
            break
        }

        let opening = segments.reduce(0) { $0 + $1.seconds }
        // Leave at least three quiet minutes after the exercise.
        let wanted = Double((minutes ?? stage.defaultMinutes) * 60)
        let total = max(wanted, opening + 180)

        var steps: [Step] = []
        var lastGroup = ""
        for segment in segments {
            let speak: Bool
            switch guidance {
            case .full: speak = true
            case .light: speak = segment.core
            case .silent: speak = false
            }
            let clips = speak ? segment.clips : []
            let text = segment.clips.compactMap { VoiceLines.text[$0] }.joined(separator: " ")
            // With no voice, a soft bell marks each new part so you can follow with eyes closed.
            let bell = steps.isEmpty || (!speak && segment.group != lastGroup)
            steps.append(Step(phase: .settle, title: segment.title, cue: speak ? text : "", detail: text,
                              seconds: segment.seconds, bell: bell, clips: clips))
            lastGroup = segment.group
        }

        // Quiet sitting for the rest of the time, with an occasional reminder in full guidance.
        let reminder = n >= 4 ? "path_awake_2" : "close_rest"
        let quietDetail = n >= 4
            ? "Body resting, mind awake. If you drift, one deeper breath brings you back."
            : "Rest here. When the mind wanders, come back to the breath."
        var left = total - opening
        var k = 0
        while left > 0.5 {
            let length = left < 450 ? left : 300
            let clips = guidance == .full && k > 0 ? [reminder] : []
            steps.append(Step(phase: .rest, title: "Rest", cue: clips.isEmpty ? "" : (VoiceLines.text[reminder] ?? ""),
                              detail: quietDetail, seconds: length, bell: guidance == .silent && k == 0, clips: clips))
            left -= length
            k += 1
        }

        var practice = Practice(kind: .path, title: stage.title, subtitle: stage.summary, steps: steps)
        practice.openEnded = true
        practice.endClips = guidance == .silent ? [] : ["path_return"]
        practice.allowsCoaching = false
        practice.pathStage = stage.rawValue
        return practice
    }
}
