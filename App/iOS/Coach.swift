import Foundation

/// Decides when to say something during a session, based on what the sensors notice.
///
/// It only coaches the body (stillness, breath, posture, effort). It can't know where
/// attention is, so it never comments on the meditation itself.
struct Coach {
    var enabled = true
    /// Shortest time between two coaching lines.
    var minimumGap: TimeInterval = 90
    /// Nothing is said in the first part of a session.
    var quietStart: TimeInterval = 60

    private var lastCue: Date = .distantPast
    private var restlessSince: Date?
    private var headDriftSince: Date?
    private var fastBreathSince: Date?
    private var heartRiseSince: Date?
    private var startHeartRate: Double?
    private var used: [String: Int] = [:]

    /// A coaching line: the recorded clip to play, and its text for the screen.
    struct Line: Equatable {
        var clip: String
        var text: String
    }

    struct Reading {
        var sessionElapsed: TimeInterval
        var phase: Step.Phase
        var stillness: Double?
        var headDriftDegrees: Double?
        var breathsPerMinute: Double?
        var heartRate: Double?
    }

    mutating func evaluate(_ r: Reading, now: Date = .now) -> Line? {
        if startHeartRate == nil, let hr = r.heartRate, r.sessionElapsed > 20 { startHeartRate = hr }

        restlessSince = track(restlessSince, (r.stillness ?? 1) < 0.4, now)
        headDriftSince = track(headDriftSince, (r.headDriftDegrees ?? 0) > 14, now)
        let fast = r.phase != .settle && (r.breathsPerMinute ?? 0) > 12
        fastBreathSince = track(fastBreathSince, fast, now)
        var rising = false
        if let start = startHeartRate, let hr = r.heartRate { rising = hr - start > 10 }
        heartRiseSince = track(heartRiseSince, rising, now)

        guard enabled, r.sessionElapsed > quietStart, now.timeIntervalSince(lastCue) > minimumGap else {
            return nil
        }

        let candidates: [(key: String, since: Date?, hold: TimeInterval, lines: [String])] = [
            ("heart", heartRiseSince, 60, [
                "Soften the effort. Let your attention rest lower, in the belly.",
                "Nothing needs to be made to happen. Let the breath sink, and the effort go.",
            ]),
            ("breath", fastBreathSince, 45, [
                "Let the breath slow down. Make the out-breath long, and let it sink.",
                "Breathe lower. Let the belly do the breathing.",
            ]),
            ("head", headDriftSince, 20, [
                "Let the crown float up, and tuck the chin in slightly.",
                "Lengthen the back of the neck. Let the head rest on top of the spine.",
            ]),
            ("still", restlessSince, 30, [
                "Let the body settle. Nothing needs to move.",
                "Let the shoulders drop, and let the body be still.",
            ]),
        ]

        for c in candidates {
            guard let since = c.since, now.timeIntervalSince(since) > c.hold else { continue }
            let count = used[c.key, default: 0]
            used[c.key] = count + 1
            lastCue = now
            let n = count % c.lines.count
            return Line(clip: "coach_\(c.key)_\(n + 1)", text: c.lines[n])
        }
        return nil
    }

    private func track(_ since: Date?, _ condition: Bool, _ now: Date) -> Date? {
        condition ? (since ?? now) : nil
    }
}
