import Foundation

/// Decides when the guide says something during an open sit.
///
/// The rule (Jason's): the guide speaks only when you need something, never to fill a pattern
/// or a schedule. So it stays silent unless a real reading (heart rate from the Watch, or breathing
/// the phone or Watch can follow) shows something worth a gentle word, waits several minutes between
/// lines, and backs off rather than repeating a line that didn't change anything. With no readings
/// it says nothing at all. Lines are kind suggestions, never a verdict on how the sit is going.
struct Coach {
    var enabled = true
    /// Shortest time between any two lines.
    var minimumGap: TimeInterval = 300
    /// Nothing is said in the first part of a sit.
    var quietStart: TimeInterval = 120
    /// The heart-rate check waits this long before asking whether it has eased.
    var easeAfter: TimeInterval = 600
    /// Resting heart rate from this person's past sits (their usual end-of-sit rate), if known.
    var restingHeartRate: Double?
    /// Kinds of line this person said they didn't want ("I don't want that"), kept across sits.
    var muted: Set<String> = []

    private var lastCue: Date = .distantPast
    private var started: Date?
    private var heartReadings: [(Date, Double)] = []
    private var breathReadings: [(Date, Double)] = []
    private var startHeartRate: Double?
    private var since: [String: Date] = [:]
    private var used: [String: Int] = [:]
    private var nextAllowed: [String: Date] = [:]

    /// A coaching line: the recorded clip to play, and its text for the screen.
    struct Line: Equatable {
        var clip: String
        var text: String
        var kind: String = ""
    }

    struct Reading {
        var sessionElapsed: TimeInterval
        var phase: Step.Phase
        var stillness: Double?
        var breathsPerMinute: Double?
        var heartRate: Double?
    }

    static let lines: [String: [String]] = [
        "heart": [
            "Soften the effort. Let your attention rest lower, in the belly.",
            "Nothing needs to be made to happen. Let the breath sink, and the effort go.",
        ],
        "breath": [
            "Let the breath slow down. Make the out-breath long, and let it sink.",
            "Breathe lower. Let the belly do the breathing.",
        ],
    ]

    mutating func evaluate(_ r: Reading, now: Date = .now) -> Line? {
        // Readings: plausible values only, smoothed by the median of the last half minute,
        // so a dropped or wild sample from the Watch can't set anything off.
        let moving = (r.stillness ?? 1) < 0.4
        if let hr = r.heartRate, hr.isFinite, (35...200).contains(hr) { heartReadings.append((now, hr)) }
        // Breathing counted while moving isn't trustworthy.
        if let b = r.breathsPerMinute, b.isFinite, (2...30).contains(b), !moving { breathReadings.append((now, b)) }
        heartReadings.removeAll { now.timeIntervalSince($0.0) > 30 }
        breathReadings.removeAll { now.timeIntervalSince($0.0) > 30 }
        let heart = heartReadings.count >= 5 ? heartReadings.map { $0.1 }.median : nil
        let breath = breathReadings.count >= 5 ? breathReadings.map { $0.1 }.median : nil
        if startHeartRate == nil, let heart, r.sessionElapsed > 30 { startHeartRate = heart }

        // Rising heart: well above where this sit started.
        var heartNeedsHelp = false
        if let start = startHeartRate, let heart {
            let rising = heart - start > 10
            // Not easing: after about ten minutes, still at or above the start, when the start was
            // clearly above this person's resting rate. A sit that began calm never sets this off.
            let resting = restingHeartRate ?? 62
            let startedHigh = start > max(resting + 8, 64)
            let notEasing = r.sessionElapsed > easeAfter && startedHigh && heart > start - 2
            heartNeedsHelp = rising || notEasing
        }
        let breathNeedsHelp = r.phase != .settle && (breath ?? 0) > 12

        track("heart", heartNeedsHelp, now)
        track("breath", breathNeedsHelp, now)

        guard enabled, r.sessionElapsed > quietStart, now.timeIntervalSince(lastCue) >= minimumGap else {
            return nil
        }

        for (key, hold) in [("heart", 120.0), ("breath", 90.0)] {
            guard !muted.contains(key), let s = since[key], now.timeIntervalSince(s) >= hold else { continue }
            if let next = nextAllowed[key], now < next { continue }
            let count = used[key, default: 0]
            used[key] = count + 1
            // If it's still the same after this line, wait twice as long before the next one.
            nextAllowed[key] = now.addingTimeInterval(minimumGap * pow(2, Double(count + 1)))
            lastCue = now
            let options = Self.lines[key]!
            let n = count % options.count
            return Line(clip: "coach_\(key)_\(n + 1)", text: options[n], kind: key)
        }
        return nil
    }

    private mutating func track(_ key: String, _ condition: Bool, _ now: Date) {
        if condition {
            if since[key] == nil { since[key] = now }
        } else if since[key] != nil {
            // The reading settled: forget the back-off for next time.
            since[key] = nil
            used[key] = 0
            nextAllowed[key] = nil
        }
    }
}
