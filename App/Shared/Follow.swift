import Foundation

/// Sets the chord's heartbeat pulse from the wearer's heart rate: a little below it, never above 72 a minute,
/// changing too slowly to notice. With no heart reading it stays at 72.
struct HeartbeatFollower {
    static let defaultRate = 72.0
    static let calmRange = 50.0...72.0
    /// Readings outside this are treated as a bad reading and ignored.
    static let plausible = 35.0...200.0
    /// How far below the heart rate the pulse settles.
    static let share = 0.93
    /// Largest change, in pulses a minute, per second.
    static let maxChange = 0.05
    /// After this long without a good reading, drift back to the default.
    static let holdSeconds = 60.0

    private(set) var rate = HeartbeatFollower.defaultRate
    private var recent: [Double] = []
    private var lastGood: Double?
    private var lastUpdate: Double?

    /// The pulse the follower is heading for, from the median of recent good readings.
    var target: Double {
        guard let median = recent.median else { return Self.defaultRate }
        return min(Self.calmRange.upperBound, max(Self.calmRange.lowerBound, median * Self.share))
    }

    /// Feed one heart reading (or nil) at time `now`, in seconds.
    mutating func update(heartRate: Double?, now: Double) {
        let dt = min(5, max(0, now - (lastUpdate ?? now)))
        lastUpdate = now
        if let hr = heartRate, hr.isFinite, Self.plausible.contains(hr) {
            recent.append(hr)
            if recent.count > 15 { recent.removeFirst() }
            lastGood = now
        } else if let lastGood, now - lastGood > Self.holdSeconds {
            recent.removeAll()
        }
        rate = step(rate, toward: target, by: Self.maxChange * dt)
    }
}

/// Sets the pace of the chord's breath swell. It starts a little slower than the wearer breathes (three quarters
/// of their rate) and eases toward 6 a minute as they slow. It never asks for faster breathing than theirs.
/// With no breath reading it uses their last breathing test, or 6 a minute.
struct BreathSwellFollower {
    static let defaultRate = 6.0
    static let slowest = 3.0
    static let plausible = 2.0...30.0
    static let lead = 0.75
    /// Largest change, in breaths a minute, per second (about one a minute, every minute).
    static let maxChange = 0.02
    static let holdSeconds = 60.0

    /// The swell rate for someone breathing `breaths` times a minute.
    static func target(for breaths: Double) -> Double {
        if breaths <= defaultRate { return max(slowest, breaths) }
        return max(defaultRate, breaths * lead)
    }

    private(set) var rate: Double
    private let fallback: Double
    private var recent: [Double] = []
    private var lastGood: Double?
    private var lastUpdate: Double?

    /// - Parameter baseline: the wearer's own counted breathing rate from their last breathing test, if any.
    init(baseline: Double? = nil) {
        if let baseline, Self.plausible.contains(baseline) {
            fallback = Self.target(for: baseline)
        } else {
            fallback = Self.defaultRate
        }
        rate = fallback
    }

    var target: Double {
        guard let median = recent.median else { return fallback }
        return Self.target(for: median)
    }

    mutating func update(breathsPerMinute: Double?, now: Double) {
        let dt = min(5, max(0, now - (lastUpdate ?? now)))
        lastUpdate = now
        if let b = breathsPerMinute, b.isFinite, Self.plausible.contains(b) {
            recent.append(b)
            if recent.count > 30 { recent.removeFirst() }
            lastGood = now
        } else if let lastGood, now - lastGood > Self.holdSeconds {
            recent.removeAll()
        }
        rate = step(rate, toward: target, by: Self.maxChange * dt)
    }
}

private func step(_ value: Double, toward target: Double, by limit: Double) -> Double {
    value + max(-limit, min(limit, target - value))
}

extension Array where Element == Double {
    var median: Double? {
        guard !isEmpty else { return nil }
        let s = sorted()
        return s.count % 2 == 1 ? s[s.count / 2] : (s[s.count / 2 - 1] + s[s.count / 2]) / 2
    }
}
