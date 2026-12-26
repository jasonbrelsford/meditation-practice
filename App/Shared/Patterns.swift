import Foundation

/// What the app keeps about one rated sit, for finding patterns. Everything stays on the phone.
struct SitFeatures: Equatable {
    var date: Date
    var practice: String
    var minutes: Double
    var extraMinutes: Double = 0
    var rating: Int
    var guidance: String = ""
    var sound: String = ""
    var lyingDown = false
    var stillShare: Double?
    var breathsPerMinute: Double?
    var heartRateDrop: Double?
}

/// Simple comparisons across a person's own rated sits: which conditions went with higher ratings.
/// This is the first, plain step of learning each person's practice; it shows counts and averages
/// and never claims one thing caused another.
struct PracticePatterns {
    /// Rated sits needed before patterns show.
    static let minimumSits = 5
    /// Sits needed on each side of a comparison.
    static let minimumGroup = 2

    struct Finding: Equatable, Identifiable {
        var id: String { topic }
        let topic: String
        let better: String
        let betterAverage: Double
        let betterCount: Int
        let other: String
        let otherAverage: Double
        let otherCount: Int

        var sentence: String {
            String(format: "%@: %@ rated %.1f (%d sits), %@ %.1f (%d sits).",
                   topic, better, betterAverage, betterCount, other, otherAverage, otherCount)
        }
    }

    let sits: [SitFeatures]
    var calendar = Calendar.current

    var rated: [SitFeatures] { sits.filter { (1...5).contains($0.rating) } }
    var isReady: Bool { rated.count >= Self.minimumSits }

    var averageRating: Double? {
        let r = rated
        guard !r.isEmpty else { return nil }
        return Double(r.map(\.rating).reduce(0, +)) / Double(r.count)
    }

    /// Comparisons worth showing, largest difference first. Small differences (under a third of a point) are left out.
    var findings: [Finding] {
        guard isReady else { return [] }
        let r = rated
        var found: [Finding] = []

        func compare(_ topic: String, _ groups: [(String, [SitFeatures])]) {
            let usable = groups.filter { $0.1.count >= Self.minimumGroup }
            guard usable.count >= 2 else { return }
            let scored = usable.map { (name: $0.0, avg: Self.mean($0.1.map(\.rating)), count: $0.1.count) }
                .sorted { $0.avg > $1.avg }
            guard let best = scored.first, let worst = scored.last, best.avg - worst.avg >= 0.34 else { return }
            found.append(Finding(topic: topic, better: best.name, betterAverage: best.avg, betterCount: best.count,
                                 other: worst.name, otherAverage: worst.avg, otherCount: worst.count))
        }

        compare("Time of day", [
            ("mornings", r.filter { hour($0) < 12 }),
            ("afternoons", r.filter { (12..<17).contains(hour($0)) }),
            ("evenings", r.filter { hour($0) >= 17 }),
        ])
        compare("Position", [("lying down", r.filter(\.lyingDown)), ("sitting", r.filter { !$0.lyingDown })])
        // Each background sound on its own: sits with it on against sits with it off.
        let layered = r.filter { Self.isLayered($0.sound) }
        for (id, name) in Self.layerNames {
            let with = layered.filter { Self.layers($0.sound).contains(id) }
            let without = layered.filter { !Self.layers($0.sound).contains(id) }
            compare(name.prefix(1).uppercased() + name.dropFirst(), [("on", with), ("off", without)])
        }
        compare("Guidance", Dictionary(grouping: r.filter { !$0.guidance.isEmpty }, by: \.guidance)
            .map { (Self.guidanceName($0.key), $0.value) })
        let lengths = r.map(\.minutes).sorted()
        if let median = lengths.isEmpty ? nil : lengths[lengths.count / 2], lengths.first != lengths.last {
            compare("Length", [
                (String(format: "%.0f min or more", median), r.filter { $0.minutes >= median }),
                (String(format: "under %.0f min", median), r.filter { $0.minutes < median }),
            ])
        }
        compare("Kept going past the bell", [
            ("kept going", r.filter { $0.extraMinutes >= 1 }),
            ("stopped at the bell", r.filter { $0.extraMinutes < 1 }),
        ])
        compare("Heart rate", [
            ("fell 3 or more", r.filter { ($0.heartRateDrop ?? -.infinity) >= 3 }),
            ("fell less", r.filter { $0.heartRateDrop.map { $0 < 3 } ?? false }),
        ])
        compare("Stillness", [
            ("still most of the time", r.filter { ($0.stillShare ?? -1) >= 0.8 }),
            ("moved more", r.filter { $0.stillShare.map { $0 < 0.8 } ?? false }),
        ])

        return found.sorted { ($0.betterAverage - $0.otherAverage) > ($1.betterAverage - $1.otherAverage) }
    }

    private func hour(_ sit: SitFeatures) -> Int { calendar.component(.hour, from: sit.date) }

    private static func mean(_ values: [Int]) -> Double {
        Double(values.reduce(0, +)) / Double(max(values.count, 1))
    }

    static func soundName(_ raw: String) -> String {
        SoundChoiceName.label(raw)
    }

    /// The background sound layers, as saved with each sit (like "chord+heartbeat+beat").
    static let layerNames: [(String, String)] = [
        ("chord", "chord"), ("heartbeat", "heartbeat pulse"), ("swell", "breath swell"), ("beat", "6 Hz beat"), ("waves", "waves"),
        ("rain", "light rain"), ("drops", "drops in a bucket"), ("bowls", "bowls"), ("wind", "wind"),
        ("hum", "low hum"), ("breath", "breath pacer"),
    ]

    static func layers(_ saved: String) -> Set<String> { Set(saved.split(separator: "+").map(String.init)) }

    /// Sits saved since sounds became separate layers (older sits stored one sound name).
    static func isLayered(_ saved: String) -> Bool {
        let known = Set(layerNames.map(\.0))
        return !saved.isEmpty && layers(saved).isSubset(of: known)
    }

    static func guidanceName(_ raw: String) -> String {
        Guidance(rawValue: raw)?.label.lowercased() ?? raw
    }
}

/// Names for saved sound choices, kept here so the Watch and tests don't need the audio code.
enum SoundChoiceName {
    static func label(_ raw: String) -> String {
        switch raw {
        case "", "none": return "no sound"
        case "steady": return "steady noise"
        case "breath": return "breath pacer"
        case "journey": return "surf, rain and bowls"
        case "surf": return "surf"
        case "rain": return "rain"
        case "drone": return "warm drone"
        case "bowls": return "bowls"
        case "slowBeat": return "6 Hz beat"
        case "alphaBeat": return "10 Hz beat"
        default: return raw
        }
    }
}
