import Foundation

/// Learns, on the phone, how long you usually take to settle in the sleep practice, so the sound can
/// ease toward sleep at your pace. Nothing here leaves the phone.
///
/// It watches the readings it already has: how still the phone (and the Watch, if worn) has been, and
/// the heart rate from the Watch. From four minutes in, you count as settled once you've been very still
/// for five minutes running and, when the Watch gives a heart rate, it has eased below where it was in
/// the first four minutes. That can happen during the meditation; the sound then follows you there and
/// doesn't wait. The minute it happened is kept, and later nights ease over about as long as yours do.
struct SleepLearner {
    /// How still counts as very still (0 to 1).
    static let stillEnough = 0.9
    /// How long you must stay that still, in seconds.
    static let stillFor: Double = 300
    /// Stillness before this point doesn't count, in seconds: it takes a while to arrive.
    static let countFrom: Double = 240
    /// How far the heart rate must ease below the first minutes', beats a minute.
    static let heartEase = 3.0
    /// The easing takes at least this long and at most this long, in minutes.
    static let shortest = 10.0
    static let longest = 60.0
    /// Once you've settled, the easing finishes over this long, in seconds.
    static let finishOver: Double = 300

    private(set) var settledAt: Double?
    private var stillSince: Double?
    private var openingHeart: [Double] = []
    private var recentHeart: [(t: Double, bpm: Double)] = []

    /// Feed one reading a second, `t` seconds from the start of the practice.
    mutating func update(seconds t: Double, stillness: Double?, heartRate: Double?) {
        if let bpm = heartRate, (35...200).contains(bpm) {
            if t < Self.countFrom {
                openingHeart.append(bpm)
            } else {
                recentHeart.append((t, bpm))
                recentHeart.removeAll { $0.t < t - 120 }
            }
        }
        guard t >= Self.countFrom, settledAt == nil else { return }
        guard let still = stillness, still >= Self.stillEnough else {
            stillSince = nil
            return
        }
        if stillSince == nil { stillSince = t }
        guard let since = stillSince, t - since >= Self.stillFor else { return }
        if !heartHasEased { return }
        settledAt = since
    }

    /// True when there's no heart rate to go by, or it has eased below the first minutes'.
    var heartHasEased: Bool {
        guard openingHeart.count >= 30, recentHeart.count >= 30,
              let now = recentHeart.map({ $0.bpm }).median, let before = openingHeart.median else { return true }
        return now <= before - Self.heartEase
    }

    /// Minutes from the start when you settled tonight, if you did.
    var settledMinutes: Double? { settledAt.map { $0 / 60 } }

    // MARK: - Across nights

    /// How long the easing should take, in minutes: from your last five nights (newest last) once there
    /// are two to go by, the middle one kept between 10 and 60 minutes; before that, nil, so the
    /// meditation's length sets it.
    static func rampMinutes(from nights: [Double]) -> Double? {
        let recent = Array(nights.suffix(5))
        guard recent.count >= 2, let middle = recent.median else { return nil }
        return min(longest, max(shortest, middle))
    }

    /// The nights as they're kept on the phone, like "12.5,18,9".
    static func nights(from saved: String) -> [Double] {
        saved.split(separator: ",").compactMap { Double($0) }.filter { $0 >= 0 && $0 < 600 }
    }

    static func saving(_ minutes: Double, to saved: String) -> String {
        let all = (nights(from: saved) + [minutes]).suffix(20)
        return all.map { String(format: "%.1f", $0) }.joined(separator: ",")
    }

    // MARK: - Deep sleep pulses

    /// The pulses wait until the sound has eased almost all the way down and you're at least 20 minutes in.
    static let pulsesFromDepth = 0.95
    static let pulsesNotBefore: Double = 1200
    /// They fade in over ten minutes, pause for two minutes after you move, and are gone before the last
    /// few minutes, so the end fades out with nothing in it.
    static let pulsesFadeIn: Double = 600
    static let pulsesPauseAfterStir: Double = 120
    static let pulsesStopBeforeEnd: Double = 420

    /// How loud the deep sleep pulses should be, 0 to 1. `eligibleSince` is when the depth and time
    /// first allowed them, `lastStir` when you last moved, `remaining` the seconds left.
    static func pulseLevel(seconds t: Double, eligibleSince: Double?, lastStir: Double?, remaining: Double) -> Double {
        guard let since = eligibleSince, t >= since, remaining > pulsesStopBeforeEnd else { return 0 }
        var level = min(1, (t - since) / pulsesFadeIn)
        if let stir = lastStir, t >= stir {
            let quiet = t - stir - pulsesPauseAfterStir
            guard quiet > 0 else { return 0 }
            level = min(level, quiet / 60)
        }
        return level
    }

    /// How deep into the sleep sound to be (0 is the usual sound, 1 the full sleep sound), `t` seconds
    /// from the start. It eases in from `start` over `ramp` seconds, flat at both ends so no moment stands
    /// out, and once you've settled it finishes over the next five minutes, without ever jumping.
    static func depth(seconds t: Double, start: Double, ramp: Double, settledAt: Double?) -> Double {
        func ease(_ x: Double) -> Double {
            let c = min(1, max(0, x))
            return 0.5 - 0.5 * cos(.pi * c)
        }
        let r = max(ramp, 60)
        var d = ease((t - start) / r)
        if let s = settledAt, t > s {
            // Finish from wherever the clock had got to when you settled, so the change stays smooth.
            let from = ease((s - start) / r)
            d = max(d, from + (1 - from) * ease((t - s) / finishOver))
        }
        return d
    }
}
