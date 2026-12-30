import Foundation

/// Learns, on the phone, how long you usually take to settle once the sleep part starts, so the sound
/// can ease toward sleep at your pace. Nothing here leaves the phone.
///
/// During a night it watches the readings it already has: how still the phone (and the Watch, if worn)
/// has been, and the heart rate from the Watch. You count as settled once you've been very still for
/// three minutes running and, when the Watch gives a heart rate, it has eased below where it was in the
/// opening meditation. The minute that happened is kept, and the next night's easing takes about as long
/// as your recent nights did.
struct SleepLearner {
    /// How still counts as very still (0 to 1).
    static let stillEnough = 0.9
    /// How long you must stay that still, in seconds.
    static let stillFor: Double = 180
    /// How far the heart rate must ease below the opening's, beats a minute.
    static let heartEase = 3.0
    /// The easing takes at least this long and at most this long, in minutes.
    static let shortest = 10.0
    static let longest = 40.0
    /// Until there are two nights to go by, the easing takes this long.
    static let usual = 15.0

    private(set) var settledAt: Double?
    private var stillSince: Double?
    private var openingHeart: [Double] = []
    private var recentHeart: [(t: Double, bpm: Double)] = []

    /// Feed one reading a second. `secondsIntoSleep` is negative during the opening meditation.
    mutating func update(secondsIntoSleep t: Double, stillness: Double?, heartRate: Double?) {
        if let bpm = heartRate, (35...200).contains(bpm) {
            if t < 0 {
                openingHeart.append(bpm)
                if openingHeart.count > 600 { openingHeart.removeFirst() }
            } else {
                recentHeart.append((t, bpm))
                recentHeart.removeAll { $0.t < t - 120 }
            }
        }
        guard t >= 0, settledAt == nil else { return }
        guard let still = stillness, still >= Self.stillEnough else {
            stillSince = nil
            return
        }
        if stillSince == nil { stillSince = t }
        guard let since = stillSince, t - since >= Self.stillFor else { return }
        if !heartHasEased { return }
        settledAt = since
    }

    /// True when there's no heart rate to go by, or it has eased below the opening's.
    var heartHasEased: Bool {
        guard openingHeart.count >= 30, recentHeart.count >= 30,
              let now = recentHeart.map({ $0.bpm }).median, let before = openingHeart.median else { return true }
        return now <= before - Self.heartEase
    }

    /// Minutes into the sleep part when you settled tonight, if you did.
    var settledMinutes: Double? { settledAt.map { $0 / 60 } }

    // MARK: - Across nights

    /// How long the easing should take, in minutes, from the minutes you settled on past nights
    /// (newest last): the middle of your last five, kept between 10 and 40 minutes.
    static func descentMinutes(from nights: [Double]) -> Double {
        let recent = Array(nights.suffix(5))
        guard recent.count >= 2, let middle = recent.median else { return usual }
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

    /// How deep into the sleep sound to be (0 is the opening sound, 1 the full sleep sound), at
    /// `t` seconds into the sleep part. It eases in over `descent` seconds, and once you've settled
    /// it finishes over the next three minutes if it hadn't already, without ever jumping.
    static func depth(secondsIntoSleep t: Double, descent: Double, settledAt: Double?) -> Double {
        guard t > 0 else { return 0 }
        func ease(_ x: Double) -> Double {
            let c = min(1, max(0, x))
            return 0.5 - 0.5 * cos(.pi * c)
        }
        var d = ease(t / max(descent, 60))
        if let s = settledAt, t > s {
            // Finish from wherever the clock had got to when you settled, so the change stays smooth.
            let start = ease(s / max(descent, 60))
            d = max(d, start + (1 - start) * ease((t - s) / 180))
        }
        return d
    }
}
