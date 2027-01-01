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
    static let breathRate = "br"
    static let breaths = "breaths"
    static let breathMoves = "breathMoves"
    /// Phone to Watch: "stop" ends the Watch's session, "tap" plays a stay-awake tap (strength in
    /// `tapLevel`), "ended" says the phone's session is over. Watch to phone: a WatchCommand.
    static let command = "command"
    /// Phone to Watch: the running session, as SessionStatus.dictionary.
    static let status = "status"
    static let tapLevel = "tapLevel"
    /// Watch to phone: how many wrist slumps the Watch has noticed this session.
    static let slumps = "slumps"
}

/// Follows breathing from a phone lying on the belly.
///
/// The belly rising and falling tilts the phone very slightly. This takes the gravity vector
/// (from the phone's motion sensors), removes its slow drift, finds the direction it rocks in,
/// and counts one breath per full rock. The threshold adapts to how big the rocking is, so it
/// works for shallow and deep breathing, and the sign of the rock doesn't matter.
struct BellyBreathTracker {
    enum Quality: Equatable { case settling, good, weak, moving }

    /// Shortest gap between two breaths, in seconds (40 breaths a minute).
    var minimumGap: Double = 1.5
    /// Smallest rock, in radians, that can count as breathing.
    var floor: Double = 0.0004

    private(set) var quality: Quality = .settling
    private(set) var breathTimes: [Double] = []
    /// The cleaned breathing signal, for drawing: (time, value in radians).
    private(set) var trace: [(t: Double, v: Double)] = []
    /// How many times the phone moved or slipped enough to restart tracking.
    private(set) var moves = 0
    /// Every breath counted since the start.
    private(set) var totalBreaths = 0

    private var baseline: (x: Double, y: Double, z: Double)?
    private var cov = [Double](repeating: 0, count: 6) // xx, yy, zz, xy, xz, yz
    private var axis: (x: Double, y: Double, z: Double) = (1, 0, 0)
    private var smoothed: Double = 0
    private var power: Double = 0
    private var armed = false
    private var lastBreath = -Double.infinity
    private var lastTime: Double?
    private var start: Double?
    private var quietUntil: Double = 0

    init() {}

    /// Add one motion sample. `acceleration` is the size of the phone's own movement, in g.
    mutating func add(gravity g: (x: Double, y: Double, z: Double), acceleration: Double, at t: Double) {
        let dt = min(0.5, max(0.001, t - (lastTime ?? t - 0.05)))
        lastTime = t
        if start == nil { start = t }

        guard var b = baseline else {
            baseline = g
            return
        }
        var d = (x: g.x - b.x, y: g.y - b.y, z: g.z - b.z)
        let tilt = (d.x * d.x + d.y * d.y + d.z * d.z).squareRoot()

        // A bump or a slip: start again from where the phone now lies.
        if acceleration > 0.06 || tilt > 0.12 {
            if quality != .moving { moves += 1 }
            quality = .moving
            baseline = g
            cov = [Double](repeating: 0, count: 6)
            smoothed = 0
            power = 0
            armed = false
            quietUntil = t + 4
            return
        }
        // While it settles after a move, follow the phone's new resting tilt exactly.
        if t < quietUntil {
            baseline = g
            return
        }

        // Slow baseline: about 15 seconds, much slower than a breath.
        let k = dt / 15
        b = (b.x + k * d.x, b.y + k * d.y, b.z + k * d.z)
        baseline = b
        d = (g.x - b.x, g.y - b.y, g.z - b.z)

        // Which way does the phone rock? Track the covariance and its main direction.
        let c = dt / 20
        let terms = [d.x * d.x, d.y * d.y, d.z * d.z, d.x * d.y, d.x * d.z, d.y * d.z]
        for i in 0..<6 { cov[i] += c * (terms[i] - cov[i]) }
        var v = axis
        for _ in 0..<2 {
            let nx = cov[0] * v.x + cov[3] * v.y + cov[4] * v.z
            let ny = cov[3] * v.x + cov[1] * v.y + cov[5] * v.z
            let nz = cov[4] * v.x + cov[5] * v.y + cov[2] * v.z
            let n = (nx * nx + ny * ny + nz * nz).squareRoot()
            if n > 1e-12 { v = (nx / n, ny / n, nz / n) }
        }
        // Keep the axis pointing the same way so the signal doesn't flip.
        if v.x * axis.x + v.y * axis.y + v.z * axis.z < 0 { v = (-v.x, -v.y, -v.z) }
        axis = v

        let s = d.x * v.x + d.y * v.y + d.z * v.z
        // Smooth out anything faster than about one swing a second.
        smoothed += min(1, dt / 0.25) * (s - smoothed)
        power += (dt / 12) * (smoothed * smoothed - power)
        let rms = power.squareRoot()

        trace.append((t, smoothed))
        trace.removeAll { t - $0.t > 30 }
        breathTimes.removeAll { t - $0 > 90 }

        guard t - (start ?? t) > 8 else {
            quality = .settling
            return
        }
        guard rms >= floor else {
            quality = .weak
            armed = false
            return
        }
        quality = .good
        let threshold = 0.6 * rms
        if smoothed < -threshold { armed = true }
        if armed, smoothed > threshold, t - lastBreath >= minimumGap {
            breathTimes.append(t)
            totalBreaths += 1
            lastBreath = t
            armed = false
        }
    }

    /// Breaths per minute from the gaps between recent breaths (median, so one missed or
    /// extra breath doesn't swing it), once there are enough to tell.
    func breathsPerMinute(now: Double) -> Double? {
        let recent = breathTimes.filter { now - $0 <= 60 }
        guard recent.count >= 3 else { return nil }
        let gaps = zip(recent.dropFirst(), recent).map { $0 - $1 }.sorted()
        let median = gaps[gaps.count / 2]
        return median > 0 ? 60 / median : nil
    }
}

/// Estimates breathing rate from the loudness of breath sounds near the microphone.
///
/// It keeps the last minute of loudness (about 20 readings a second) and looks for the
/// repeat time that best matches the loudness with itself (autocorrelation). Breathing in
/// and out can both make sound, so the rate it finds may be twice the breathing rate; the
/// breathing test checks this against the person's own count. The sound itself is never kept.
struct SoundBreathTracker {
    static let rate: Double = 20
    private(set) var levels: [Double] = []
    private var mutedUntil = -Double.infinity
    private var lastTime: Double?

    /// How sure the last estimate was, 0...1.
    private(set) var confidence: Double = 0

    init() {}

    /// Ignore sound until `time`, for example while the app's own bell rings.
    mutating func mute(until time: Double) { mutedUntil = time }

    /// Add one loudness reading, in decibels.
    mutating func add(level: Double, at time: Double) {
        lastTime = time
        let value = time < mutedUntil ? (levels.last ?? level) : level
        levels.append(value)
        let keep = Int(Self.rate * 60)
        if levels.count > keep { levels.removeFirst(levels.count - keep) }
    }

    /// Breath sounds per minute, once there are at least 40 seconds to go on.
    mutating func soundsPerMinute() -> Double? {
        let n = levels.count
        guard n >= Int(Self.rate * 40) else { return nil }
        let mean = levels.reduce(0, +) / Double(n)
        let y = levels.map { $0 - mean }
        let energy = y.reduce(0) { $0 + $1 * $1 }
        guard energy > 1e-9 else { confidence = 0; return nil }
        let low = Int(1.5 * Self.rate)
        let high = min(Int(15 * Self.rate), Int(Double(n) * 0.6))
        guard high > low + 2 else { return nil }
        var ac = [Double](repeating: 0, count: high + 2)
        for lag in low...(high + 1) where lag < n {
            var sum = 0.0
            for i in 0..<(n - lag) { sum += y[i] * y[i + lag] }
            ac[lag] = sum / energy
        }
        let best = ac[low...high].max() ?? 0
        confidence = max(0, best)
        guard best >= 0.3 else { return nil }
        // The shortest repeat that is nearly as strong as the best one.
        for lag in (low + 1)..<high where ac[lag] >= ac[lag - 1] && ac[lag] >= ac[lag + 1] && ac[lag] >= 0.85 * best {
            return 60 * Self.rate / Double(lag)
        }
        guard let lag = (low...high).max(by: { ac[$0] < ac[$1] }) else { return nil }
        return 60 * Self.rate / Double(lag)
    }
}
