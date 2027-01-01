import Foundation

/// What the iPhone tells the Watch about the session that's running, every few seconds and
/// after every change, so the Watch can show it and offer its few controls. The phone stays
/// in charge: the Watch only asks it to change something and then shows what it says back.
struct SessionStatus: Equatable, Sendable {
    var title: String
    /// Seconds left of the set time (0 once past it).
    var remaining: Double
    /// Seconds past the set time, in a sit that keeps going.
    var overtime: Double
    var isOvertime: Bool
    var isPaused: Bool
    /// The one length the Watch can change, as the phone words it ("30 min", "6 rounds").
    var lengthLabel: String
    var canLonger: Bool
    var canShorter: Bool
    /// The background sound's level, 0 to 1.
    var soundLevel: Double
    var isSleep: Bool
    var stayAwake: Bool
    /// Why the last change couldn't be made, if it couldn't.
    var note: String?

    var dictionary: [String: Any] {
        var d: [String: Any] = [
            "title": title, "remaining": remaining, "overtime": overtime, "isOvertime": isOvertime,
            "paused": isPaused, "length": lengthLabel, "longer": canLonger, "shorter": canShorter,
            "level": soundLevel, "sleep": isSleep, "awake": stayAwake,
        ]
        if let note { d["note"] = note }
        return d
    }

    init(title: String, remaining: Double, overtime: Double, isOvertime: Bool, isPaused: Bool,
         lengthLabel: String, canLonger: Bool, canShorter: Bool, soundLevel: Double,
         isSleep: Bool, stayAwake: Bool, note: String? = nil) {
        self.title = title
        self.remaining = remaining
        self.overtime = overtime
        self.isOvertime = isOvertime
        self.isPaused = isPaused
        self.lengthLabel = lengthLabel
        self.canLonger = canLonger
        self.canShorter = canShorter
        self.soundLevel = soundLevel
        self.isSleep = isSleep
        self.stayAwake = stayAwake
        self.note = note
    }

    init?(_ d: [String: Any]) {
        guard let title = d["title"] as? String, let remaining = d["remaining"] as? Double else { return nil }
        self.title = title
        self.remaining = remaining
        overtime = d["overtime"] as? Double ?? 0
        isOvertime = d["isOvertime"] as? Bool ?? false
        isPaused = d["paused"] as? Bool ?? false
        lengthLabel = d["length"] as? String ?? ""
        canLonger = d["longer"] as? Bool ?? false
        canShorter = d["shorter"] as? Bool ?? false
        soundLevel = d["level"] as? Double ?? 0.35
        isSleep = d["sleep"] as? Bool ?? false
        stayAwake = d["awake"] as? Bool ?? false
        note = d["note"] as? String
    }

    /// The clock as it should read `seconds` after this status arrived, counting on between updates.
    func clock(after seconds: Double) -> (overtime: Bool, seconds: Double) {
        let passed = isPaused ? 0 : max(0, seconds)
        if isOvertime { return (true, overtime + passed) }
        let left = remaining - passed
        return left >= 0 ? (false, left) : (true, -left)
    }
}

/// What the Watch can ask the phone to do during a session.
enum WatchCommand: String, CaseIterable, Sendable {
    case pause, resume, longer, shorter, louder, quieter, awakeOn, awakeOff, end
}

/// Notices the wrist suddenly slumping after a long spell of stillness: the hand turning sharply
/// within a moment, then lying still again. That's the way a hand drops when someone nods off
/// sitting up. It doesn't know whether anyone is asleep; it reports the movement, nothing more.
/// A wrist raised to look at the Watch is left out by the caller (the screen is in use then).
struct SlumpDetector {
    /// How far the wrist has to turn, in degrees, and how quickly.
    var turnDegrees = 35.0
    var within = 1.5
    /// How long the wrist has to have been still before, and how still it has to lie after.
    var stillBefore = 30.0
    var settleAfter = 4.0
    var settledAcceleration = 0.03

    private(set) var count = 0
    private var history: [(t: Double, g: (Double, Double, Double))] = []
    private var restlessTimes: [Double] = []
    private var pending: (at: Double, sum: Double, n: Int)?
    private var lastSlump = -Double.infinity
    private var firstSample: Double?

    /// Feed one motion sample. `still` is the stillness score (0 to 1), `acceleration` the
    /// movement with gravity removed (in g). Returns true when a slump is confirmed.
    mutating func add(gravity g: (Double, Double, Double), acceleration: Double, still: Double?,
                      screenInUse: Bool, at t: Double) -> Bool {
        if firstSample == nil { firstSample = t }
        if let still, still < 0.6 { restlessTimes.append(t) }
        restlessTimes.removeAll { t - $0 > stillBefore + within + 5 }
        history.append((t, g))
        history.removeAll { t - $0.t > within }

        if var p = pending {
            if screenInUse { pending = nil; return false }
            // Let the drop itself finish before judging whether the hand lies still again.
            if t - p.at >= 0.5 {
                p.sum += acceleration
                p.n += 1
                pending = p
            }
            if t - p.at >= settleAfter {
                pending = nil
                if p.n > 0, p.sum / Double(p.n) < settledAcceleration {
                    count += 1
                    lastSlump = t
                    history.removeAll()
                    return true
                }
            }
            return false
        }

        guard !screenInUse, t - lastSlump > 10, let first = history.first, t - first.t >= within * 0.8 else { return false }
        guard Self.angle(first.g, g) >= turnDegrees else { return false }
        // Still for the half minute before the turn began; the turn itself may already read as movement.
        let turnStart = first.t
        guard let firstSample, turnStart - firstSample >= stillBefore,
              !restlessTimes.contains(where: { $0 >= turnStart - stillBefore && $0 < turnStart }) else { return false }
        pending = (t, 0, 0)
        return false
    }

    /// After a gap in the samples (measuring paused), start judging afresh, so moving to resume
    /// isn't taken for a slump after a "still" spell that was really no readings at all.
    mutating func restart() {
        history.removeAll()
        restlessTimes.removeAll()
        pending = nil
        firstSample = nil
    }

    static func angle(_ a: (Double, Double, Double), _ b: (Double, Double, Double)) -> Double {
        let dot = a.0 * b.0 + a.1 * b.1 + a.2 * b.2
        let la = (a.0 * a.0 + a.1 * a.1 + a.2 * a.2).squareRoot()
        let lb = (b.0 * b.0 + b.1 * b.1 + b.2 * b.2).squareRoot()
        guard la > 0, lb > 0 else { return 0 }
        return acos(max(-1, min(1, dot / (la * lb)))) * 180 / .pi
    }
}

/// Decides when to give a stay-awake tap on the Watch. It acts only on a real sign: the head
/// dropping suddenly (from AirPods) after a settled spell, or the Watch reporting a wrist slump.
/// It never taps on a timer, and stillness or a falling heart rate alone never count, since both
/// come with good meditation too. The first tap is soft; if the head stays down or another sign
/// comes, the next is firmer, then firmer again, and after the third it backs off for a while.
struct StayAwakeTapper {
    private var head: [(t: Double, d: Double)] = []
    private var slumpsSeen: Int?
    private(set) var level = 0
    private var lastTap = -Double.infinity
    private var quietUntil = -Double.infinity
    private(set) var taps = 0

    /// Call once a second. `active` is false when taps shouldn't happen at all (switched off,
    /// Sleep, paused, the first two minutes, no Watch); the readings are still followed so nothing
    /// that happened meanwhile counts later. Returns a tap strength (1 to 3) when it's time for one.
    mutating func update(at t: Double, headDrift: Double?, wristSlumps: Int?, active: Bool) -> Int? {
        var sign = false
        if let d = headDrift {
            head.append((t, d))
            head.removeAll { t - $0.t > 40 }
            sign = headDropped(at: t, now: d)
        } else {
            head.removeAll()
        }
        if let s = wristSlumps {
            if let seen = slumpsSeen, s > seen { sign = true }
            slumpsSeen = s
        }
        guard active else {
            level = 0
            return nil
        }
        let headDown = (headDrift ?? 0) >= 18
        if level > 0 {
            let recovered = headDrift.map { $0 <= 10 } ?? false
            if recovered, t - lastTap >= 3 {
                level = 0
                quietUntil = t + 60
                return nil
            }
            if level >= 3 {
                if t - lastTap >= 30 {
                    level = 0
                    quietUntil = t + 300
                }
                return nil
            }
            if t - lastTap >= 8, sign || (headDown && t - lastTap >= 20) {
                level += 1
                lastTap = t
                taps += 1
                return level
            }
            if t - lastTap >= 90 {
                level = 0
                quietUntil = t + 60
            }
            return nil
        }
        guard sign, t >= quietUntil else { return nil }
        level = 1
        lastTap = t
        taps += 1
        return 1
    }

    /// The head has just dropped: well down now, nearly upright three seconds ago, and upright
    /// through the half minute before that.
    private func headDropped(at t: Double, now d: Double) -> Bool {
        guard d >= 22, let before = head.last(where: { t - $0.t >= 3 }), before.d <= 10 else { return false }
        let settled = head.filter { t - $0.t >= 3 && t - $0.t <= 33 }
        guard settled.count >= 20, let oldest = settled.first, t - oldest.t >= 25 else { return false }
        return settled.allSatisfy { $0.d <= 12 }
    }
}

/// When the Watch should stop measuring by itself, so heart rate and motion don't run for nothing.
/// A session that keeps playing on the phone, locked or in Sleep, keeps the Watch going: the phone
/// sends its status every few seconds the whole time.
enum WatchIdleRule {
    /// A pause this long ends the Watch's session; the phone starts it again when you resume.
    static let endPausedAfter: Double = 300
    /// No word from the phone for this long during a session: it was closed, crashed or went out of reach.
    static let phoneQuietAfter: Double = 180
    /// Started on the Watch and no session began on the phone (a breathing test is well under this).
    static let aloneAfter: Double = 900

    /// Times are seconds on one clock. `lastPhoneStatus` is when the phone last described a running
    /// session; one from well before this Watch session started doesn't count.
    static func shouldStop(now: Double, startedAt: Double, lastPhoneStatus: Double?, pausedSince: Double?) -> Bool {
        if let pausedSince, now - pausedSince >= endPausedAfter { return true }
        if let heard = lastPhoneStatus, heard >= startedAt - 60 {
            return now - heard >= phoneQuietAfter
        }
        return now - startedAt >= aloneAfter
    }
}
