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
}
