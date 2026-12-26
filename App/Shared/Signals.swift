import Foundation

/// Measures how still a device is from its acceleration (gravity removed).
/// Score is 1 when perfectly still, falling toward 0 with movement.
struct StillnessMeter {
    /// Seconds of samples to average over.
    var window: Double = 5
    /// RMS acceleration (in g) that counts as fully restless.
    var restlessRMS: Double = 0.03

    private var samples: [(t: Double, a: Double)] = []

    mutating func add(acceleration magnitude: Double, at time: Double) {
        samples.append((time, magnitude))
        while let first = samples.first, time - first.t > window {
            samples.removeFirst()
        }
    }

    var rms: Double? {
        guard samples.count >= 5 else { return nil }
        let sumSquares = samples.reduce(0) { $0 + $1.a * $1.a }
        return (sumSquares / Double(samples.count)).squareRoot()
    }

    var score: Double? {
        guard let rms else { return nil }
        return min(1, max(0, 1 - rms / restlessRMS))
    }
}

/// Counts breaths from a slow wobble in a signal (the tilt of a phone resting on the belly,
/// for example). It smooths the signal, removes the slow drift, and counts each rise
/// that follows a fall.
struct BreathEstimator {
    /// Smallest swing, in the signal's units, that counts as a breath.
    var threshold: Double
    /// Shortest gap between two breaths, in seconds.
    var minimumGap: Double = 2.0

    private(set) var breathTimes: [Double] = []
    private var smoothed: Double?
    private var baseline: Double?
    private var armed = false
    private var lastBreath = -Double.infinity

    init(threshold: Double = 0.003) {
        self.threshold = threshold
    }

    mutating func add(_ value: Double, at time: Double) {
        let s = smoothed.map { $0 + 0.25 * (value - $0) } ?? value
        smoothed = s
        let b = baseline.map { $0 + 0.004 * (s - $0) } ?? s
        baseline = b
        let x = s - b
        if x < -threshold { armed = true }
        if armed && x > threshold && time - lastBreath >= minimumGap {
            breathTimes.append(time)
            lastBreath = time
            armed = false
        }
        breathTimes.removeAll { time - $0 > 90 }
    }

    /// Breaths per minute over the last minute, once there are enough breaths to tell.
    func breathsPerMinute(now: Double) -> Double? {
        let recent = breathTimes.filter { now - $0 <= 60 }
        guard recent.count >= 3, let first = recent.first, let last = recent.last, last > first else {
            return nil
        }
        return Double(recent.count - 1) / (last - first) * 60
    }
}

/// Keys for messages between the Watch and the iPhone.
enum WatchKeys {
    static let heartRate = "hr"
    static let stillness = "still"
    static let state = "state"
}
