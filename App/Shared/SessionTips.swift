import Foundation

/// One short suggestion for next time, drawn from a person's own rated sits.
struct SessionTip: Equatable, Sendable {
    enum Change: Equatable, Sendable {
        case layer(id: String, on: Bool)
        case lyingDown(Bool)
        case guidance(String)
    }
    /// Names the one thing the tip is about, so it isn't shown again too soon.
    let id: String
    let text: String
    let change: Change
    /// How sure the comparison is that the better side really rated higher (0 to 1).
    let confidence: Double
}

/// Learns, on the phone, which of a person's own settings went with sits they rated higher, and
/// suggests at most one change for next time. It works with the handful of sits one person has:
/// each side of a comparison is pulled toward the person's overall average (so two lucky sits
/// don't count for much), and a tip shows only when the higher side is well ahead and the
/// comparison is fairly sure. It speaks of what the person rated higher, never of causes, and it
/// never suggests sitting longer. Over time, each tip tried adds sits to one side, so a tip that
/// doesn't hold up stops showing by itself.
struct SessionTips {
    /// Rated sits needed before any tip, and on each side of a comparison.
    static let minimumSits = 6
    static let minimumSide = 3
    /// How far each side is pulled toward the overall average, in sits' worth.
    static let shrink = 2.0
    /// The gap in average rating, after pulling in, that's worth a tip, and how sure it must be.
    /// Set so that, in tests with simulated people who rate at random, a tip shows for only a few
    /// of them even after 40 sits, across every comparison together.
    static let minimumGap = 0.6
    static let minimumConfidence = 0.995

    struct Now: Equatable {
        var layers: Set<String>
        var lyingDown: Bool
        var guidance: String
    }

    let sits: [SitFeatures]

    /// The one tip worth giving after a sit set up like `now`, or nil when there's nothing useful
    /// to say (too few sits, no clear difference, or this sit already did the better thing).
    /// `recentlyShown` holds tip ids to leave out for now.
    func tip(after now: Now, recentlyShown: Set<String> = []) -> SessionTip? {
        let rated = sits.filter { (1...5).contains($0.rating) }
        guard rated.count >= Self.minimumSits else { return nil }
        let overall = Self.mean(rated.map { Double($0.rating) })
        var spread = Self.variance(rated.map { Double($0.rating) }, around: overall)
        spread = max(spread, 0.5)
        var best: SessionTip?

        func consider(id: String, with: [SitFeatures], without: [SitFeatures], nowHas: Bool, onlyIfOnIsBetter: Bool = false,
                      text: (_ better: Bool, _ hi: Double, _ hiN: Int, _ lo: Double, _ loN: Int) -> String,
                      change: (_ toOn: Bool) -> SessionTip.Change) {
            guard !recentlyShown.contains(id), with.count >= Self.minimumSide, without.count >= Self.minimumSide else { return }
            let a = Self.pulled(with, toward: overall), b = Self.pulled(without, toward: overall)
            let gap = a - b
            let se = (spread / Double(with.count) + spread / Double(without.count)).squareRoot()
            let sure = Self.normalCDF(abs(gap) / se)
            guard abs(gap) >= Self.minimumGap, sure >= Self.minimumConfidence else { return }
            let onIsBetter = gap > 0
            if onlyIfOnIsBetter && !onIsBetter { return }
            // Only worth saying when this sit did the other thing.
            guard nowHas != onIsBetter else { return }
            let (hi, lo) = onIsBetter ? (with, without) : (without, with)
            let tip = SessionTip(id: id,
                                 text: text(onIsBetter, Self.mean(hi.map { Double($0.rating) }), hi.count,
                                            Self.mean(lo.map { Double($0.rating) }), lo.count),
                                 change: change(onIsBetter), confidence: sure)
            if best.map({ tip.confidence > $0.confidence }) ?? true { best = tip }
        }

        // Each background sound on its own.
        let layered = rated.filter { PracticePatterns.isLayered($0.sound) }
        for (id, name) in PracticePatterns.layerNames {
            let with = layered.filter { PracticePatterns.layers($0.sound).contains(id) }
            let without = layered.filter { !PracticePatterns.layers($0.sound).contains(id) }
            consider(id: "layer:\(id)", with: with, without: without, nowHas: now.layers.contains(id),
                     text: { better, hi, hiN, lo, loN in
                         String(format: "You rated sits with the %@ %@ higher: %.1f on average over %d sits, against %.1f over %d. Try it %@ next time?",
                                name, better ? "on" : "off", hi, hiN, lo, loN, better ? "on" : "off")
                     }, change: { .layer(id: id, on: $0) })
        }

        // Lying down or sitting, among the sits that offer both.
        let sitKinds = rated.filter { $0.practice == "Open Sit" || !$0.guidance.isEmpty }
        consider(id: "position", with: sitKinds.filter(\.lyingDown), without: sitKinds.filter { !$0.lyingDown },
                 nowHas: now.lyingDown,
                 text: { better, hi, hiN, lo, loN in
                     String(format: "You rated sits %@ higher: %.1f on average over %d sits, against %.1f over %d. Try %@ next time?",
                            better ? "lying down" : "sitting up", hi, hiN, lo, loN, better ? "lying down" : "sitting up")
                 }, change: { .lyingDown($0) })

        // A guidance level against the others.
        let guided = rated.filter { !$0.guidance.isEmpty }
        for level in Set(guided.map(\.guidance)) {
            let name = PracticePatterns.guidanceName(level)
            consider(id: "guidance:\(level)", with: guided.filter { $0.guidance == level },
                     without: guided.filter { $0.guidance != level }, nowHas: now.guidance == level,
                     onlyIfOnIsBetter: true,
                     text: { _, hi, hiN, lo, loN in
                         String(format: "You rated sits with %@ guidance higher: %.1f on average over %d sits, against %.1f over %d with the others. Try it next time?",
                                name, hi, hiN, lo, loN)
                     }, change: { _ in .guidance(level) })
        }
        return best
    }

    static func mean(_ v: [Double]) -> Double { v.isEmpty ? 0 : v.reduce(0, +) / Double(v.count) }

    static func variance(_ v: [Double], around m: Double) -> Double {
        guard v.count > 1 else { return 1 }
        return v.reduce(0) { $0 + ($1 - m) * ($1 - m) } / Double(v.count - 1)
    }

    /// A side's average rating, pulled toward the overall average by `shrink` sits' worth.
    static func pulled(_ sits: [SitFeatures], toward overall: Double) -> Double {
        let n = Double(sits.count)
        return (mean(sits.map { Double($0.rating) }) * n + overall * shrink) / (n + shrink)
    }

    static func normalCDF(_ z: Double) -> Double { 0.5 * (1 + erf(z / 2.squareRoot())) }
}
