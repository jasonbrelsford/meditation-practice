import Foundation

/// Builds a practice from its settings. The setup screen and the settings you open during a
/// session both use it, so a change made midway builds exactly what setup would have built.
struct PracticeBuilder {
    var kind: Practice.Kind
    var stage: PathStage = .setDown
    var rounds = 6
    var pace: OrbitPace = .steady
    var naming: PointNaming = .traditional
    var standMinutes = 8
    var sitMinutes = 30
    var pathMinutes: Int?
    var guidance: Guidance = .asNeeded
    var lyingDown = false
    var sleepOpening = 10
    var sleepLength = 60
    var sleepSettles = ""

    /// How long Sleep's sound takes to ease down, learned from recent nights (nil until there are two).
    var learnedRamp: Double? { SleepLearner.rampMinutes(from: SleepLearner.nights(from: sleepSettles)) }

    var practice: Practice {
        switch kind {
        case .smallCirculation:
            return PracticeLibrary.smallCirculation(rounds: rounds, pace: pace, naming: naming)
        case .standingRoot:
            return PracticeLibrary.standingRoot(minutes: standMinutes, naming: naming)
        case .openSit:
            return PracticeLibrary.openSit(minutes: sitMinutes, guidance: guidance, lyingDown: lyingDown)
        case .path:
            return PracticeLibrary.pathStage(stage, minutes: pathMinutes ?? stage.defaultMinutes,
                                             guidance: guidance, lyingDown: lyingDown)
        case .sleep:
            return PracticeLibrary.sleepPractice(openingMinutes: sleepOpening, sleepMinutes: sleepLength,
                                                 lyingDown: lyingDown, rampMinutes: learnedRamp)
        }
    }

    /// The builder with the settings as saved, for a change made from the Watch.
    static func saved(kind: Practice.Kind, stage: PathStage, pathMinutes: Int?, lyingDown: Bool,
                      defaults d: UserDefaults = .standard) -> PracticeBuilder {
        func int(_ key: String, _ fallback: Int) -> Int { d.object(forKey: key) == nil ? fallback : d.integer(forKey: key) }
        func pick<T: RawRepresentable>(_ key: String, _ fallback: T) -> T where T.RawValue == String {
            d.string(forKey: key).flatMap(T.init(rawValue:)) ?? fallback
        }
        return PracticeBuilder(kind: kind, stage: stage, rounds: int(Prefs.rounds, 6),
                               pace: pick(Prefs.pace, OrbitPace.steady), naming: pick(Prefs.naming, PointNaming.traditional),
                               standMinutes: int(Prefs.standMinutes, 8), sitMinutes: int(Prefs.sitMinutes, 30),
                               pathMinutes: pathMinutes, guidance: pick(Prefs.guidance, Guidance.asNeeded),
                               lyingDown: lyingDown, sleepOpening: int(Prefs.sleepOpening, 10),
                               sleepLength: int(Prefs.sleepLength, 60), sleepSettles: d.string(forKey: Prefs.sleepSettles) ?? "")
    }

    /// The one length the Watch can change for each practice: its saved setting, range and step.
    static func watchLength(kind: Practice.Kind, pathMinutes: Int, defaults d: UserDefaults = .standard)
        -> (key: String?, value: Int, range: ClosedRange<Int>, step: Int, label: String) {
        func int(_ key: String, _ fallback: Int) -> Int { d.object(forKey: key) == nil ? fallback : d.integer(forKey: key) }
        switch kind {
        case .smallCirculation:
            let r = int(Prefs.rounds, 6)
            return (Prefs.rounds, r, 1...20, 1, r == 1 ? "1 round" : "\(r) rounds")
        case .standingRoot:
            let m = int(Prefs.standMinutes, 8)
            return (Prefs.standMinutes, m, 5...30, 1, "\(m) min")
        case .openSit:
            let m = int(Prefs.sitMinutes, 30)
            return (Prefs.sitMinutes, m, 5...120, 5, "\(m) min")
        case .path:
            return (nil, pathMinutes, 5...120, 5, "\(pathMinutes) min")
        case .sleep:
            let m = int(Prefs.sleepLength, 60)
            return (Prefs.sleepLength, m, PracticeLibrary.sleepRange, 15, PracticeSetupView.hours(m))
        }
    }
}
