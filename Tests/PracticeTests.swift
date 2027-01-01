import XCTest
@testable import MeditationPractice

final class PracticeTests: XCTestCase {

    func testOrbitTravelsUpTheBackAndDownTheFront() {
        XCTAssertEqual(FocusPoint.orbit.first, .xiaDantian)
        XCTAssertEqual(FocusPoint.orbit.count, 9)
        XCTAssertEqual(FocusPoint.zhongDantian.nextOnOrbit, .xiaDantian)
        XCTAssertEqual(FocusPoint.weilu.nextOnOrbit, .mingmen)
        XCTAssertFalse(FocusPoint.yongquan.isOnOrbit)
    }

    func testSmallCirculationHasEveryPointEachRound() {
        let practice = PracticeLibrary.smallCirculation(rounds: 3, pace: .steady)
        let orbitSteps = practice.steps.filter { $0.phase == .orbit && $0.title != "The ball" }
        XCTAssertEqual(orbitSteps.count, 3 * FocusPoint.orbit.count)
        XCTAssertEqual(orbitSteps.map(\.focus), Array(repeating: FocusPoint.orbit.map(Optional.some), count: 3).flatMap { $0 })
    }

    func testEveryPracticeEndsByGroundingAtTheSoles() {
        for practice in [PracticeLibrary.smallCirculation(), PracticeLibrary.standingRoot()] {
            XCTAssertTrue(practice.steps.contains { $0.focus == .yongquan && $0.phase == .close },
                          "\(practice.title) should sink attention to the soles before it ends")
            XCTAssertEqual(practice.steps.last?.title, "Finish")
        }
    }

    func testLengthsAreSensible() {
        let small = PracticeLibrary.smallCirculation(rounds: 6, pace: .steady)
        XCTAssertGreaterThan(small.minutes, 8)
        XCTAssertLessThan(small.minutes, 20)
        let standing = PracticeLibrary.standingRoot(minutes: 10)
        XCTAssertEqual(Double(standing.minutes), 10, accuracy: 1)
    }

    func testBreathEstimatorCountsSlowBreathing() {
        // Six breaths a minute: a 10-second wobble, sampled 20 times a second, with a little noise.
        var estimator = BreathEstimator(threshold: 0.002)
        var rng = SystemRandomNumberGenerator()
        for i in 0..<(20 * 120) {
            let t = Double(i) / 20
            let noise = Double.random(in: -0.0005...0.0005, using: &rng)
            estimator.add(0.01 * sin(2 * .pi * t / 10) + noise, at: t)
        }
        let bpm = estimator.breathsPerMinute(now: 120)
        XCTAssertNotNil(bpm)
        XCTAssertEqual(bpm ?? 0, 6, accuracy: 1)
    }

    func testStillnessMeter() {
        var still = StillnessMeter()
        for i in 0..<100 { still.add(acceleration: 0.002, at: Double(i) / 20) }
        XCTAssertGreaterThan(still.score ?? 0, 0.9)

        var restless = StillnessMeter()
        for i in 0..<100 { restless.add(acceleration: 0.08, at: Double(i) / 20) }
        XCTAssertEqual(restless.score ?? 1, 0, accuracy: 0.01)
    }

    func testCoachStaysQuietAtTheStartAndSpacesItsLines() {
        var coach = Coach()
        let start = Date()
        let restless = Coach.Reading(sessionElapsed: 10, phase: .orbit, stillness: 0.1)
        XCTAssertNil(coach.evaluate(restless, now: start))

        var reading = restless
        reading.sessionElapsed = 120
        XCTAssertNotNil(coach.evaluate(reading, now: start.addingTimeInterval(100)))
        XCTAssertNil(coach.evaluate(reading, now: start.addingTimeInterval(160)), "Lines should be at least 90 seconds apart")
        XCTAssertNotNil(coach.evaluate(reading, now: start.addingTimeInterval(200)))

        var disabled = Coach()
        disabled.enabled = false
        _ = disabled.evaluate(restless, now: start)
        XCTAssertNil(disabled.evaluate(reading, now: start.addingTimeInterval(100)))
    }

    func testRecordingMapFollowsMarks() {
        var map = RecordingMap(fileName: "test.mp3")
        XCTAssertEqual(map.nextPoint, .xiaDantian)
        map.marks.append(PointMark(time: 10, point: .xiaDantian))
        map.marks.append(PointMark(time: 20, point: .huiyin))
        XCTAssertEqual(map.nextPoint, .weilu)
        XCTAssertNil(map.focus(at: 5))
        XCTAssertEqual(map.focus(at: 15)?.current, .xiaDantian)
        XCTAssertEqual(map.focus(at: 25)?.previous, .xiaDantian)
    }

    func testEveryClipTheSessionsUseHasAScriptLine() {
        var practices: [Practice] = []
        for naming in PointNaming.allCases {
            practices.append(PracticeLibrary.smallCirculation(rounds: 20, pace: .steady, naming: naming))
            practices.append(PracticeLibrary.standingRoot(minutes: 10, naming: naming))
        }
        for practice in practices {
            for step in practice.steps where !step.cue.isEmpty {
                XCTAssertFalse(step.clips.isEmpty, "\(practice.title) step \(step.title) has no voice clip")
                for clip in step.clips {
                    XCTAssertNotNil(VoiceLines.text[clip], "No script line for clip \(clip)")
                }
            }
        }
        for key in ["heart", "breath", "head", "still"] {
            for n in 1...2 {
                XCTAssertNotNil(VoiceLines.text["coach_\(key)_\(n)"])
            }
        }
    }

    func testCoachLinesNameTheirClip() {
        var coach = Coach()
        let start = Date()
        let reading = Coach.Reading(sessionElapsed: 120, phase: .orbit, stillness: 0.1)
        _ = coach.evaluate(reading, now: start)
        let line = coach.evaluate(reading, now: start.addingTimeInterval(100))
        XCTAssertEqual(line?.clip, "coach_still_1")
        XCTAssertEqual(line.map { VoiceLines.text[$0.clip] }, line?.text)
    }

    @MainActor
    func testPhoneVoiceIsAlwaysAChoice() {
        XCTAssertNil(VoicePlayer.resolve(GuideVoice.phone))
        XCTAssertEqual(Set(VoiceLines.voices.map(\.id)).count, VoiceLines.voices.count, "Voice ids must be unique")
        // An unknown saved voice falls back to the first recorded voice, or the phone.
        XCTAssertEqual(VoicePlayer.resolve("not-a-voice"), VoicePlayer.installedVoices.first?.id)
    }

    func testOpenSitLastsTheChosenTime() {
        for guidance in Guidance.allCases {
            for minutes in [5, 20, 30, 60, 90, 120] {
                let sit = PracticeLibrary.openSit(minutes: minutes, guidance: guidance)
                XCTAssertEqual(sit.totalSeconds, Double(minutes * 60), accuracy: 0.01, "\(guidance) \(minutes) min")
                XCTAssertTrue(sit.openEnded)
                XCTAssertTrue(sit.steps.allSatisfy { $0.seconds > 0 })
                for clip in sit.steps.flatMap(\.clips) + sit.endClips {
                    XCTAssertNotNil(VoiceLines.text[clip], "No script line for clip \(clip)")
                }
            }
        }
    }

    func testOpenSitGuidanceLevels() {
        let needed = PracticeLibrary.openSit(minutes: 60, guidance: .asNeeded)
        let light = PracticeLibrary.openSit(minutes: 60, guidance: .light)
        let silent = PracticeLibrary.openSit(minutes: 60, guidance: .silent)
        // Only when needed: no voice of its own at all, start to end, overtime included.
        XCTAssertTrue(needed.steps.allSatisfy { $0.clips.isEmpty && $0.cue.isEmpty })
        XCTAssertTrue(needed.endClips.isEmpty)
        XCTAssertTrue(needed.allowsCoaching)
        XCTAssertTrue(needed.steps[0].bell, "A bell starts the sit")
        XCTAssertFalse(needed.steps[0].detail.isEmpty, "The settling words are on screen instead")
        for lying in [true, false] {
            let sit = PracticeLibrary.openSit(minutes: 30, guidance: .asNeeded, lyingDown: lying)
            XCTAssertTrue(sit.steps.flatMap(\.clips).isEmpty && sit.endClips.isEmpty)
        }
        // Light voice speaks only to settle at the start, then to ground at the end.
        XCTAssertEqual(light.steps.flatMap(\.clips), ["intro_settle"])
        XCTAssertEqual(light.endClips, ["close_sink"])
        XCTAssertFalse(light.allowsCoaching)
        // Silent has no voice at all, and a bell every 15 minutes.
        XCTAssertTrue(silent.steps.allSatisfy { $0.clips.isEmpty && $0.cue.isEmpty })
        XCTAssertTrue(silent.endClips.isEmpty)
        XCTAssertEqual(silent.steps.filter(\.bell).count, 4)
    }

    func testPathRestHasNoTimedReminders() {
        for stage in PathStage.allCases {
            let practice = PracticeLibrary.pathStage(stage, minutes: 60, guidance: .asNeeded)
            XCTAssertTrue(practice.steps.filter { $0.phase == .rest }.allSatisfy { $0.clips.isEmpty }, "\(stage)")
        }
    }

    // MARK: - Simulated sits for the guide that speaks only when needed

    /// Runs a sit second by second and returns when each line was said.
    private func simulateSit(seconds: Int = 4200, resting: Double? = 62,
                             heart: (Int) -> Double?, breath: (Int) -> Double?,
                             stillness: (Int) -> Double? = { _ in 0.9 }) -> [(Int, Coach.Line)] {
        var coach = Coach()
        coach.restingHeartRate = resting
        let start = Date(timeIntervalSinceReferenceDate: 0)
        var said: [(Int, Coach.Line)] = []
        for t in 0..<seconds {
            let reading = Coach.Reading(sessionElapsed: Double(t), phase: t < 40 ? .settle : .rest,
                                        stillness: stillness(t), breathsPerMinute: breath(t), heartRate: heart(t))
            if let line = coach.evaluate(reading, now: start.addingTimeInterval(Double(t))) { said.append((t, line)) }
        }
        return said
    }

    func testCalmSitHearsNothing() {
        let said = simulateSit(heart: { 68 - 6 * min(1, Double($0) / 900) }, breath: { 11 - 5 * min(1, Double($0) / 900) })
        XCTAssertTrue(said.isEmpty, "\(said.map { $0.1.clip })")
    }

    func testSitThatStartedAtRestNeverHearsTheNotEasingLine() {
        // Already at his resting rate when he began, and it stays there: nothing to ease.
        let said = simulateSit(heart: { _ in 61 }, breath: { _ in 8 })
        XCTAssertTrue(said.isEmpty)
    }

    func testNoReadingsMeansSilence() {
        let said = simulateSit(heart: { _ in nil }, breath: { _ in nil }, stillness: { $0 % 300 < 60 ? 0.2 : 0.9 })
        XCTAssertTrue(said.isEmpty, "No Watch and no breath reading: it doesn't guess")
    }

    func testNoisyWatchOnACalmSitHearsNothing() {
        var generator = SystemRandomNumberGenerator()
        let noise = (0..<4200).map { _ in Double.random(in: -4...4, using: &generator) }
        let said = simulateSit(
            heart: { t in
                if (1200..<1500).contains(t) { return nil }                 // the Watch drops out
                if t % 37 == 0 { return [0, 250, .nan, 140][(t / 37) % 4] } // wild samples
                return 67 - 5 * min(1, Double(t) / 900) + noise[t]
            },
            breath: { t in t % 41 == 0 ? 60 : 9 })
        XCTAssertTrue(said.isEmpty, "\(said.map { $0.1.clip })")
    }

    func testTenseSitGetsAFewSpacedLinesThatBackOff() {
        let said = simulateSit(seconds: 3600, heart: { _ in 84 }, breath: { _ in 15 })
        XCTAssertFalse(said.isEmpty)
        XCTAssertLessThanOrEqual(said.count, 6, "\(said.map { $0.0 })")
        let gaps = zip(said.dropFirst(), said).map { $0.0 - $1.0 }
        XCTAssertTrue(gaps.allSatisfy { $0 >= 300 }, "\(gaps)")
        // The same line isn't said again on the same schedule: it backs off.
        let heartTimes = said.filter { $0.1.clip.hasPrefix("coach_heart") }.map { $0.0 }
        let heartGaps = zip(heartTimes.dropFirst(), heartTimes).map { $0.0 - $1.0 }
        XCTAssertEqual(heartGaps, heartGaps.sorted(), "Each repeat waits longer")
        for (_, line) in said { XCTAssertNotNil(VoiceLines.text[line.clip]) }
    }

    func testRisingHeartGetsOneKindLine() {
        let said = simulateSit(seconds: 2400, heart: { $0 < 1200 ? 64 : 80 }, breath: { _ in 8 })
        XCTAssertEqual(said.first?.1.clip, "coach_heart_1")
        XCTAssertGreaterThan(said.first?.0 ?? 0, 1200)
    }

    /// A phone flat on the belly, tilting by `amplitude` radians with each breath.
    private func bellyTrack(rate: Double, amplitude: Double, seconds: Double = 180, phase: Double = 0,
                            bumpAt: Double? = nil) -> (BellyBreathTracker, Double) {
        var tracker = BellyBreathTracker()
        var rng = SystemRandomNumberGenerator()
        var t = 0.0
        let axis = 0.7
        while t < seconds {
            var theta = amplitude * sin(2 * .pi * rate / 60 * t + phase)
            theta += Double.random(in: -0.0004...0.0004, using: &rng)
            var acceleration = 0.002
            if let bumpAt, t >= bumpAt {
                theta += t < bumpAt + 0.5 ? 0.05 : 0.03
                if t < bumpAt + 0.5 { acceleration = 0.2 }
            }
            let g = (x: sin(theta) * cos(axis), y: sin(theta) * sin(axis), z: -cos(theta))
            tracker.add(gravity: g, acceleration: acceleration, at: t)
            t += 0.05
        }
        return (tracker, t)
    }

    func testBellyBreathingCountsSlowAndFastBreaths() {
        for (rate, amplitude) in [(4.0, 0.004), (6.0, 0.003), (12.0, 0.0015), (20.0, 0.0012)] {
            for phase in [0.0, 1.5] {
                let (tracker, end) = bellyTrack(rate: rate, amplitude: amplitude, phase: phase)
                let bpm = tracker.breathsPerMinute(now: end)
                XCTAssertNotNil(bpm, "\(rate) per minute")
                XCTAssertEqual(bpm ?? 0, rate, accuracy: rate * 0.1, "\(rate) per minute, phase \(phase)")
                XCTAssertEqual(tracker.quality, .good)
            }
        }
    }

    func testBellyBreathingRecoversAfterThePhoneMoves() {
        let (tracker, end) = bellyTrack(rate: 6, amplitude: 0.003, bumpAt: 90)
        XCTAssertEqual(tracker.moves, 1)
        XCTAssertEqual(tracker.breathsPerMinute(now: end) ?? 0, 6, accuracy: 0.6)
    }

    func testBellyBreathingSaysWhenTheSignalIsTooWeak() {
        let (tracker, end) = bellyTrack(rate: 6, amplitude: 0.0001)
        XCTAssertNil(tracker.breathsPerMinute(now: end))
        XCTAssertEqual(tracker.quality, .weak)
    }

    func testLyingDownSitSkipsSittingCues() {
        for guidance in Guidance.allCases {
            let sit = PracticeLibrary.openSit(minutes: 30, guidance: guidance, lyingDown: true)
            XCTAssertEqual(sit.totalSeconds, 1800, accuracy: 0.01)
            let clips = sit.steps.flatMap(\.clips)
            XCTAssertFalse(clips.contains("intro_settle"))
            XCTAssertFalse(clips.contains { $0.hasPrefix("coach_head") })
        }
    }

    private func sit(_ hour: Int, rating: Int, lying: Bool = false, sound: String = "none") -> SitFeatures {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let date = calendar.date(from: DateComponents(year: 2026, month: 12, day: 1, hour: hour))!
        return SitFeatures(date: date, practice: "Open Sit", minutes: 30, rating: rating, sound: sound, lyingDown: lying)
    }

    func testPatternsWaitForFiveRatedSits() {
        let few = PracticePatterns(sits: [sit(7, rating: 5), sit(7, rating: 4), sit(20, rating: 2), sit(20, rating: 0)])
        XCTAssertFalse(few.isReady)
        XCTAssertTrue(few.findings.isEmpty)
    }

    func testPatternsFindTheBetterTimeOfDay() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        var patterns = PracticePatterns(sits: [
            sit(7, rating: 5), sit(8, rating: 4), sit(9, rating: 5),
            sit(20, rating: 2), sit(21, rating: 3), sit(22, rating: 2),
        ])
        patterns.calendar = calendar
        let time = patterns.findings.first { $0.topic == "Time of day" }
        XCTAssertEqual(time?.better, "mornings")
        XCTAssertEqual(time?.other, "evenings")
        XCTAssertEqual(time?.betterCount, 3)
        XCTAssertEqual(time?.betterAverage ?? 0, 14.0 / 3, accuracy: 0.001)
    }

    func testPatternsSkipSmallOrOneSidedDifferences() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        var patterns = PracticePatterns(sits: [
            sit(7, rating: 4, lying: true), sit(8, rating: 4, lying: true), sit(9, rating: 4),
            sit(10, rating: 4), sit(11, rating: 4, sound: "steady"),
        ])
        patterns.calendar = calendar
        // All sits rated the same: nothing to report.
        XCTAssertTrue(patterns.findings.isEmpty)
    }

    /// Loudness of breath sounds: an in-breath and an out-breath per cycle, in decibels.
    private func soundTrack(rate: Double, inhale: Double, exhale: Double, seconds: Double = 60) -> SoundBreathTracker {
        var tracker = SoundBreathTracker()
        var phase = 0.0
        var t = 0.0
        let period = 60 / rate
        while t < seconds {
            phase += (1 / SoundBreathTracker.rate) / period
            let p = phase.truncatingRemainder(dividingBy: 1)
            var amplitude = 0.0
            if p < 0.35 { amplitude = inhale * sin(.pi * p / 0.35) }
            else if p > 0.42 && p < 0.85 { amplitude = exhale * sin(.pi * (p - 0.42) / 0.43) }
            let noise = 0.05 * Double.random(in: 0.7...1.3)
            tracker.add(level: 10 * log10(amplitude * amplitude + noise * noise), at: t)
            t += 1 / SoundBreathTracker.rate
        }
        return tracker
    }

    func testBreathSoundsGiveTheRate() {
        for rate in [4.0, 6.0, 12.0, 20.0] {
            var tracker = soundTrack(rate: rate, inhale: 0.5, exhale: 1)
            XCTAssertEqual(tracker.soundsPerMinute() ?? 0, rate, accuracy: rate * 0.08, "\(rate) a minute")
        }
    }

    func testEqualInAndOutSoundsCountTwicePerBreath() {
        // When the in- and out-breath sound the same, the tracker hears two sounds a breath;
        // the breathing test learns this from the person's own count.
        var tracker = soundTrack(rate: 6, inhale: 1, exhale: 1)
        XCTAssertEqual(tracker.soundsPerMinute() ?? 0, 12, accuracy: 1)
    }

    func testBreathSoundsNeedFortySeconds() {
        var tracker = soundTrack(rate: 6, inhale: 0.5, exhale: 1, seconds: 30)
        XCTAssertNil(tracker.soundsPerMinute())
    }

    func testEveryPathStageWorksInEveryGuidance() {
        for stage in PathStage.allCases {
            for guidance in Guidance.allCases {
                for lying in [false, true] {
                    let sit = PracticeLibrary.pathStage(stage, guidance: guidance, lyingDown: lying)
                    XCTAssertTrue(sit.openEnded)
                    XCTAssertEqual(sit.pathStage, stage.rawValue)
                    XCTAssertEqual(sit.totalSeconds, Double(stage.defaultMinutes * 60), accuracy: 0.01, "\(stage) \(guidance)")
                    for clip in sit.steps.flatMap(\.clips) + sit.endClips {
                        XCTAssertNotNil(VoiceLines.text[clip], "No script line for \(clip)")
                    }
                    // Every step shows its words on screen, so a silent sit can still be followed.
                    XCTAssertTrue(sit.steps.allSatisfy { !$0.detail.isEmpty })
                    if guidance == .silent {
                        XCTAssertTrue(sit.steps.allSatisfy { $0.clips.isEmpty })
                    }
                }
            }
        }
    }

    func testPathStagesBuildOnEachOther() {
        let clips = { (stage: PathStage) in Set(PracticeLibrary.pathStage(stage).steps.flatMap(\.clips)) }
        XCTAssertTrue(clips(.setDown).contains("path_box_2"))
        XCTAssertFalse(clips(.setDown).contains("path_hum_1"))
        XCTAssertTrue(clips(.hum).contains("path_hum_1"))
        XCTAssertTrue(clips(.soften).isSuperset(of: ["path_box_1", "path_hum_1", "path_relax_4"]))
        XCTAssertTrue(clips(.wide).contains("path_awake_1"))
        XCTAssertTrue(clips(.ahead).contains("path_ahead_2"))
        XCTAssertFalse(clips(.ahead).contains("path_past_2"))
        // Light guidance speaks the stage's own exercise but not the whole preparation.
        let light = PracticeLibrary.pathStage(.wide, guidance: .light).steps.flatMap(\.clips)
        XCTAssertTrue(light.contains("path_wide_2"))
        XCTAssertFalse(light.contains("path_relax_1"))
    }

    func testPathStageNeverShorterThanItsExercise() {
        let sit = PracticeLibrary.pathStage(.ahead, minutes: 5)
        XCTAssertGreaterThan(sit.totalSeconds, 5 * 60)
        XCTAssertEqual(sit.steps.last?.phase, .rest)
    }

    func testPathOpensAfterPractice() {
        typealias Sit = PathProgress.Sit
        var progress = PathProgress(sits: [])
        XCTAssertTrue(progress.isOpen(.setDown))
        XCTAssertFalse(progress.isOpen(.hum))
        progress = PathProgress(sits: [Sit(stage: 1, completed: 1, rating: 4), Sit(stage: 1, completed: 1, rating: 2),
                                       Sit(stage: 1, completed: 0.5, rating: 5)])
        XCTAssertFalse(progress.isOpen(.hum), "A half-finished sit doesn't count")
        progress = PathProgress(sits: progress.sits + [Sit(stage: 1, completed: 0.9, rating: 3)])
        XCTAssertTrue(progress.isOpen(.hum))
        XCTAssertFalse(progress.isOpen(.soften))
        XCTAssertEqual(progress.current, .hum)
        XCTAssertTrue(PathProgress(sits: [], allOpen: true).isOpen(.ahead))
    }

    func testJourneyStartsWithTheChordAlone() {
        for minutes in [10.0, 30, 60] {
            let total = minutes * 60
            let start = SynthState.weights(elapsed: 10, total: total, sinceStart: 10)
            XCTAssertEqual(start.rain, 0)
            XCTAssertEqual(start.surf, 0)
            XCTAssertFalse(start.bowls)
            let a = SynthState.arcTimes(total: total)
            XCTAssertLessThan(a.rainIn, a.surfIn)
            XCTAssertLessThan(a.surfIn, a.bowlsIn)
            XCTAssertLessThan(a.bowlsIn, total, "\(minutes) min")
            let end = SynthState.weights(elapsed: total, total: total, sinceStart: total)
            XCTAssertEqual(end.pad, 1)
            XCTAssertEqual(end.rain, 0.55, accuracy: 0.001)
            XCTAssertEqual(end.surf, 0.6, accuracy: 0.001)
            XCTAssertTrue(end.bowls)
        }
    }

    func testPatternsCompareEachSoundLayer() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        var patterns = PracticePatterns(sits: [
            sit(7, rating: 4, sound: "chord+heartbeat+beat"), sit(8, rating: 4, sound: "chord+heartbeat+beat"),
            sit(9, rating: 5, sound: "chord+heartbeat+beat"),
            sit(10, rating: 2, sound: "chord+heartbeat+beat+drops"), sit(11, rating: 3, sound: "chord+heartbeat+beat+drops"),
            sit(7, rating: 4, sound: "surf"),
        ])
        patterns.calendar = calendar
        let drops = patterns.findings.first { $0.topic == "Drops in a bucket" }
        XCTAssertEqual(drops?.better, "off")
        XCTAssertEqual(drops?.betterCount, 3)
        XCTAssertEqual(drops?.otherCount, 2, "Older single-sound sits are left out of layer comparisons")
    }

    func testSoundLayersSaveAndLoad() {
        XCTAssertEqual(SoundLayer.defaults.saved, "chord+heartbeat+swell+beat")
        XCTAssertEqual(Set<SoundLayer>(saved: "beat+chord+nonsense"), [.chord, .beat])
        XCTAssertTrue(Set<SoundLayer>(saved: "journey").isEmpty, "An older single sound choice isn't carried over")
    }

    func testRecordedVoicesAreInstalled() {
        let ids = VoicePlayer.installedVoices.map(\.id)
        for id in ["pandora", "athena", "pluto", "odysseus", "draco"] {
            XCTAssertTrue(ids.contains(id), "\(id) should have every line in the app")
        }
        XCTAssertEqual(VoicePlayer.resolve(""), "pandora", "Someone who never picked a voice gets Pandora")
        XCTAssertEqual(VoicePlayer.recordingURL(voice: "pandora", clip: "name_baihui")?.lastPathComponent,
                       "pandora_plain_baihui.m4a", "A missing name falls back to the plain name")
    }

    // MARK: - Heartbeat and breath swell following the body

    private func runHeart(_ follower: inout HeartbeatFollower, _ reading: Double?, from start: Double, seconds: Int) {
        for t in 0..<seconds { follower.update(heartRate: reading, now: start + Double(t)) }
    }

    func testHeartbeatStaysAt72WithNoReadings() {
        var f = HeartbeatFollower()
        runHeart(&f, nil, from: 0, seconds: 600)
        XCTAssertEqual(f.rate, 72, accuracy: 0.001)
    }

    func testHeartbeatSettlesSlowlyALittleBelowTheHeart() {
        var f = HeartbeatFollower()
        runHeart(&f, 66, from: 0, seconds: 30)
        XCTAssertGreaterThan(f.rate, 70, "It changes too slowly to notice")
        runHeart(&f, 66, from: 30, seconds: 600)
        XCTAssertEqual(f.rate, 66 * 0.93, accuracy: 0.1)
    }

    func testHeartbeatNeverSpeedsUpPast72() {
        var f = HeartbeatFollower()
        runHeart(&f, 130, from: 0, seconds: 600)
        XCTAssertEqual(f.rate, 72, accuracy: 0.001)
    }

    func testHeartbeatIgnoresBadAndNoisyReadings() {
        var f = HeartbeatFollower()
        for t in 0..<900 {
            // Mostly 62, with every fourth reading wild or impossible.
            let reading: Double? = t % 4 == 0 ? [0, 250, 140, .nan][(t / 4) % 4] : 62
            f.update(heartRate: reading, now: Double(t))
        }
        XCTAssertEqual(f.rate, 62 * 0.93, accuracy: 0.2)
    }

    func testHeartbeatHoldsThenDriftsBackWhenReadingsStop() {
        var f = HeartbeatFollower()
        runHeart(&f, 60, from: 0, seconds: 600)
        let settled = f.rate
        runHeart(&f, nil, from: 600, seconds: 50)
        XCTAssertEqual(f.rate, settled, accuracy: 0.001, "Holds the last value for a minute")
        runHeart(&f, nil, from: 650, seconds: 600)
        XCTAssertEqual(f.rate, 72, accuracy: 0.001)
    }

    func testBreathSwellDefaultsAndBaseline() {
        XCTAssertEqual(BreathSwellFollower().rate, 6)
        XCTAssertEqual(BreathSwellFollower(baseline: 12).rate, 9, "Three quarters of the counted rate")
        XCTAssertEqual(BreathSwellFollower(baseline: 5).rate, 5, "Never faster than someone already breathing slowly")
        XCTAssertEqual(BreathSwellFollower(baseline: 7).rate, 6)
        XCTAssertEqual(BreathSwellFollower(baseline: 90).rate, 6, "An impossible baseline is ignored")
    }

    func testBreathSwellFollowsAndEasesTowardSix() {
        var f = BreathSwellFollower()
        for t in 0..<600 { f.update(breathsPerMinute: 14, now: Double(t)) }
        XCTAssertEqual(f.rate, 10.5, accuracy: 0.01)
        // As the breathing slows, the swell follows it down, but no lower than 6.
        for t in 600..<1200 { f.update(breathsPerMinute: 7, now: Double(t)) }
        XCTAssertEqual(f.rate, 6, accuracy: 0.01)
        for t in 1200..<1800 { f.update(breathsPerMinute: 4.5, now: Double(t)) }
        XCTAssertEqual(f.rate, 4.5, accuracy: 0.01)
        for t in 1800..<2400 { f.update(breathsPerMinute: 0, now: Double(t)) }
        XCTAssertEqual(f.rate, 6, accuracy: 0.01, "Bad readings are ignored, then it drifts back to the default")
    }

    func testBreathSwellChangesSlowly() {
        var f = BreathSwellFollower()
        for t in 0..<10 { f.update(breathsPerMinute: 20, now: Double(t)) }
        XCTAssertLessThan(f.rate, 6.25)
    }

    func testEveryLayerCanPlayAlone() {
        XCTAssertTrue(SoundLayer.allCases.allSatisfy { !$0.needsChord })
    }

    // MARK: - Voice commands

    func testVoiceCommandsReadNaturalPhrases() {
        let cases: [(String, VoiceCommand?)] = [
            ("Slower", .slower), ("slow it down please", .slower), ("deeper", .deeper),
            ("quieter", .quieter), ("it's too loud", .quieter), ("louder", .louder),
            ("quiet", .stopTalking), ("stop talking", .stopTalking),
            ("I don't want that", .dislike), ("I don’t like that", .dislike), ("undo", .dislike),
            ("I like that", .like), ("that's nice", .like),
            ("more rain", .more("rain")), ("less of the chord", .less("chord")),
            ("turn off the drops", .less("drops")), ("heart beat off", .less("heartbeat")),
            ("end the sit", .end), ("I'm done", .end),
        ]
        for (phrase, expected) in cases {
            XCTAssertEqual(VoiceCommand.parse(phrase), expected, phrase)
        }
    }

    func testOrdinaryTalkAndMurmursDoNothing() {
        for phrase in ["", "mm", "hmm hmm", "okay", "what time is it", "I was thinking about work today",
                       "the dog wants to go out now really", "quieter now than before I think maybe yes"] {
            XCTAssertNil(VoiceCommand.parse(phrase), phrase)
        }
    }

    func testFeedbackMutesAGuideLineUntilLiked() {
        var json = ""
        json = VoiceFeedbackStore.adding(VoiceFeedback(date: .now, change: "Guide line", kind: "coach:breath", liked: false), to: json)
        XCTAssertEqual(VoiceFeedbackStore.mutedCoachKinds(json), ["breath"])
        json = VoiceFeedbackStore.adding(VoiceFeedback(date: .now.addingTimeInterval(1), change: "Guide line", kind: "coach:breath", liked: true), to: json)
        XCTAssertTrue(VoiceFeedbackStore.mutedCoachKinds(json).isEmpty)
    }

    func testMutedCoachLineIsNeverSaid() {
        var coach = Coach()
        coach.restingHeartRate = 62
        coach.muted = ["heart", "breath"]
        let start = Date(timeIntervalSinceReferenceDate: 0)
        for t in 0..<3600 {
            let r = Coach.Reading(sessionElapsed: Double(t), phase: .rest, stillness: 0.9, breathsPerMinute: 15, heartRate: 84)
            XCTAssertNil(coach.evaluate(r, now: start.addingTimeInterval(Double(t))))
        }
    }

    // MARK: - Bells off and drifting off to sleep

    func testSleepPracticeHasNoSeamAndNothingThatCouldWakeYou() {
        for lying in [true, false] {
            for (opening, sleep) in [(5, 15), (10, 60), (45, 180)] {
                let p = PracticeLibrary.sleepPractice(openingMinutes: opening, sleepMinutes: sleep, lyingDown: lying)
                XCTAssertEqual(p.kind, .sleep)
                XCTAssertTrue(p.isSit)
                XCTAssertEqual(p.totalSeconds, Double(opening + sleep) * 60, accuracy: 0.01)
                XCTAssertTrue(p.isSleep)
                XCTAssertFalse(p.openEnded, "It stops by itself instead of waiting past the end")
                XCTAssertFalse(p.allowsCoaching)
                XCTAssertTrue(p.endClips.isEmpty)
                // One title and one text all the way through: nothing on screen marks a change.
                XCTAssertEqual(Set(p.steps.map(\.title)), ["Sleep"])
                XCTAssertEqual(Set(p.steps.map(\.detail)).count, 1)
                XCTAssertTrue(p.steps.allSatisfy { !$0.bell && $0.cue.isEmpty && $0.focus == nil })
                // The easing starts just after the first paced breaths and takes the meditation plus 15 minutes.
                XCTAssertEqual(p.sleepRampStart, 60)
                XCTAssertEqual(p.sleepRampSeconds, min(60, Double(opening) + 15) * 60, accuracy: 0.01)
            }
        }
    }

    func testSleepStartsWithASlowingBreathThenNothingToFollow() {
        let p = PracticeLibrary.sleepPractice(openingMinutes: 10, sleepMinutes: 60)
        XCTAssertEqual(p.steps[0].pace, .settling)
        XCTAssertEqual(p.steps[1].pace, .sinking)
        XCTAssertTrue(p.steps.dropFirst(2).allSatisfy { $0.pace == nil })
    }

    func testSleepGuideLinesThinOutAndNeverMentionWakingOrAnEnding() {
        let lines = PracticeLibrary.sleepLines
        var gap = 0.0
        for i in 1 ..< lines.count {
            let next = lines[i].at - lines[i - 1].at
            XCTAssertGreaterThan(next, gap, "Each line comes later than the last")
            gap = next
        }
        XCTAssertLessThan(lines.last!.at, 15 * 60, "The lines stop early on")
        for line in lines {
            let text = (VoiceLines.text[line.clip] ?? "").lowercased()
            XCTAssertFalse(text.isEmpty, line.clip)
            let words = Set(text.split { !$0.isLetter }.map(String.init))
            for word in ["awake", "wake", "bell", "bells", "finish", "end", "ending", "sleep", "goodbye"] {
                XCTAssertFalse(words.contains(word), "\(line.clip) says \(word)")
            }
            for phrase in ["come back", "open your eyes"] {
                XCTAssertFalse(text.contains(phrase), "\(line.clip) says \(phrase)")
            }
            for v in VoicePlayer.installedVoices {
                XCTAssertNotNil(VoicePlayer.recordingURL(voice: v.id, clip: line.clip), "\(v.id) \(line.clip)")
            }
        }
        // Only the steps that carry a line have clips, one each.
        let p = PracticeLibrary.sleepPractice(openingMinutes: 5, sleepMinutes: 15)
        XCTAssertEqual(p.steps.flatMap(\.clips), lines.map(\.clip))
    }

    func testSleepLengthsStayInRange() {
        let short = PracticeLibrary.sleepPractice(openingMinutes: 1, sleepMinutes: 1)
        XCTAssertEqual(short.totalSeconds, 20 * 60, accuracy: 0.01)
        let long = PracticeLibrary.sleepPractice(openingMinutes: 90, sleepMinutes: 600)
        XCTAssertEqual(long.totalSeconds, 225 * 60, accuracy: 0.01)
        XCTAssertEqual(PracticeLibrary.sleepPractice(openingMinutes: 10, sleepMinutes: 60, rampMinutes: 22).sleepRampSeconds,
                       22 * 60, accuracy: 0.01)
    }

    func testSleepDepthEasesInSmoothlyAndHolds() {
        let start = 60.0, ramp = 1500.0
        XCTAssertEqual(SleepLearner.depth(seconds: 0, start: start, ramp: ramp, settledAt: nil), 0)
        XCTAssertEqual(SleepLearner.depth(seconds: 60, start: start, ramp: ramp, settledAt: nil), 0)
        XCTAssertEqual(SleepLearner.depth(seconds: 60 + 750, start: start, ramp: ramp, settledAt: nil), 0.5, accuracy: 0.01)
        XCTAssertEqual(SleepLearner.depth(seconds: 60 + 1500, start: start, ramp: ramp, settledAt: nil), 1, accuracy: 1e-9)
        XCTAssertEqual(SleepLearner.depth(seconds: 9000, start: start, ramp: ramp, settledAt: nil), 1, accuracy: 1e-9)
        // Still barely changed by the time a 10-minute meditation would have ended.
        XCTAssertLessThan(SleepLearner.depth(seconds: 600, start: start, ramp: ramp, settledAt: nil), 0.35)
        // No second changes it by more than a sliver, settled or not.
        for settled in [nil, 300.0] as [Double?] {
            var last = 0.0
            for t in stride(from: 0.0, through: 2400, by: 1) {
                let d = SleepLearner.depth(seconds: t, start: start, ramp: ramp, settledAt: settled)
                XCTAssertGreaterThanOrEqual(d, last - 1e-12)
                XCTAssertLessThan(d - last, 0.006)
                last = d
            }
        }
        // Settling early finishes the easing within five minutes of settling, during the meditation if need be.
        XCTAssertEqual(SleepLearner.depth(seconds: 600, start: start, ramp: ramp, settledAt: 300), 1, accuracy: 1e-9)
    }

    func testSleepLearnerFindsWhenYouSettledEvenDuringTheMeditation() {
        var learner = SleepLearner()
        // Heart around 70 at first. Still from minute 6, but the heart rate only eases at minute 12.
        for t in 0 ..< 3600 {
            let still = t >= 360 ? 0.95 : 0.6
            let heart = t >= 720 ? 64.0 : 70.0
            learner.update(seconds: Double(t), stillness: still, heartRate: heart)
        }
        XCTAssertNotNil(learner.settledMinutes)
        XCTAssertGreaterThanOrEqual(learner.settledMinutes ?? 0, 6)
        XCTAssertLessThan(learner.settledMinutes ?? 99, 12)

        // With no Watch, stillness alone decides, and lying still from the very start counts from minute 4.
        var noWatch = SleepLearner()
        for t in 0 ..< 1200 {
            noWatch.update(seconds: Double(t), stillness: 0.95, heartRate: nil)
        }
        XCTAssertEqual(noWatch.settledMinutes ?? 0, 4, accuracy: 0.02)

        // Stirring every few minutes never counts as settled.
        var stirring = SleepLearner()
        for t in 0 ..< 3600 {
            let still = (t / 240) % 2 == 0 ? 0.95 : 0.5
            stirring.update(seconds: Double(t), stillness: still, heartRate: nil)
        }
        XCTAssertNil(stirring.settledMinutes)
    }

    func testSleepEasingTimeIsLearnedFromRecentNights() {
        XCTAssertNil(SleepLearner.rampMinutes(from: []))
        XCTAssertNil(SleepLearner.rampMinutes(from: [22]), "One night isn't enough to go by")
        XCTAssertEqual(SleepLearner.rampMinutes(from: [20, 22, 24]), 22)
        XCTAssertEqual(SleepLearner.rampMinutes(from: [2, 3]), 10, "Never quicker than 10 minutes")
        XCTAssertEqual(SleepLearner.rampMinutes(from: [70, 80]), 60, "Never slower than an hour")
        XCTAssertEqual(SleepLearner.rampMinutes(from: [90, 90, 90, 12, 14, 16, 18, 20]), 16, "Only the last five nights count")
        var saved = ""
        for m in [12.0, 18.24] { saved = SleepLearner.saving(m, to: saved) }
        XCTAssertEqual(SleepLearner.nights(from: saved), [12, 18.2])
    }

    // MARK: - Orbit Plus

    func testFreeBasicsStayFree() {
        XCTAssertTrue(Plus.allows(voice: "pandora", plus: false))
        for id in ["athena", "pluto", "odysseus", "draco"] {
            XCTAssertFalse(Plus.allows(voice: id, plus: false), id)
            XCTAssertTrue(Plus.allows(voice: id, plus: true), id)
        }
        XCTAssertEqual(Plus.allowedLayers(SoundLayer.defaults, plus: false), SoundLayer.defaults)
        XCTAssertEqual(Plus.allowedLayers([.chord, .waves, .rain], plus: false), [.chord])
        XCTAssertEqual(Plus.allowedLayers([.chord, .waves, .rain], plus: true), [.chord, .waves, .rain])
        XCTAssertEqual(Plus.productIDs.count, 3)
    }

    @MainActor
    func testAVoiceThatNeedsPlusFallsBackToPandora() {
        let was = Plus.isActive
        defer { Plus.isActive = was }
        Plus.isActive = false
        XCTAssertEqual(VoicePlayer.resolve("draco"), "pandora")
        Plus.isActive = true
        XCTAssertEqual(VoicePlayer.resolve("draco"), "draco")
    }

    // MARK: - Settings during a session

    func testANewSleepLengthKeepsTheSoundWhereItIs() {
        for (t, ramp, newRamp) in [(600.0, 1500.0, 900.0), (900.0, 1500.0, 3600.0), (3000.0, 1500.0, 600.0)] {
            let d = SleepLearner.depth(seconds: t, start: 60, ramp: ramp, settledAt: nil)
            let start = SleepLearner.rampStart(keeping: d, at: t, ramp: newRamp)
            XCTAssertEqual(SleepLearner.depth(seconds: t, start: start, ramp: newRamp, settledAt: nil), d, accuracy: 1e-9)
        }
    }

    func testTheBuilderMakesWhatSetupMakes() {
        let open = PracticeBuilder(kind: .openSit, sitMinutes: 45, guidance: .light).practice
        XCTAssertEqual(open.totalSeconds, 45 * 60, accuracy: 0.01)
        XCTAssertEqual(open.endClips, ["close_sink"])
        let sleep = PracticeBuilder(kind: .sleep, sleepOpening: 15, sleepLength: 90).practice
        XCTAssertEqual(sleep.totalSeconds, 105 * 60, accuracy: 0.01)
        let rounds = PracticeBuilder(kind: .smallCirculation, rounds: 3).practice
        XCTAssertLessThan(rounds.totalSeconds, PracticeBuilder(kind: .smallCirculation, rounds: 9).practice.totalSeconds)
    }

    // MARK: - Stay-awake taps and the Watch

    func testAHeadThatDropsGetsASoftTapThenFirmerThenBacksOff() {
        var tapper = StayAwakeTapper()
        var taps: [(Double, Int)] = []
        for t in 0..<400 {
            let drift = t < 40 ? 2.0 : 25.0
            if let level = tapper.update(at: Double(t), headDrift: drift, wristSlumps: nil, active: true) {
                taps.append((Double(t), level))
            }
        }
        XCTAssertEqual(taps.map(\.1), [1, 2, 3])
        XCTAssertEqual(taps.first?.0, 40)
    }

    func testLiftingTheHeadEndsTheTaps() {
        var tapper = StayAwakeTapper()
        var levels: [Int] = []
        for t in 0..<200 {
            let drift = t < 40 ? 2.0 : (t < 45 ? 25.0 : 3.0)
            if let level = tapper.update(at: Double(t), headDrift: drift, wristSlumps: nil, active: true) {
                levels.append(level)
            }
        }
        XCTAssertEqual(levels, [1])
    }

    func testStillnessAloneNeverTaps() {
        var tapper = StayAwakeTapper()
        for t in 0..<3600 {
            XCTAssertNil(tapper.update(at: Double(t), headDrift: 1, wristSlumps: 0, active: true))
        }
    }

    func testAWristSlumpTapsButNotOneFromBeforeTapsWereOn() {
        var tapper = StayAwakeTapper()
        XCTAssertNil(tapper.update(at: 0, headDrift: nil, wristSlumps: 0, active: false))
        XCTAssertNil(tapper.update(at: 1, headDrift: nil, wristSlumps: 1, active: false))
        XCTAssertNil(tapper.update(at: 2, headDrift: nil, wristSlumps: 1, active: true))
        XCTAssertEqual(tapper.update(at: 3, headDrift: nil, wristSlumps: 2, active: true), 1)
    }

    func testAWristThatDropsAndLiesStillCountsAsASlump() {
        var detector = SlumpDetector()
        var found = 0
        var t = 0.0
        while t < 50 {
            let turning = t >= 40 && t < 41
            let f = min(1, max(0, t - 40))
            let g = (0.0, -sin(f * .pi / 2), -cos(f * .pi / 2))
            if detector.add(gravity: g, acceleration: turning ? 0.1 : 0.002,
                            still: t >= 40 && t < 46 ? 0.3 : 1, screenInUse: false, at: t) { found += 1 }
            t += 0.05
        }
        XCTAssertEqual(found, 1)
        XCTAssertEqual(detector.count, 1)
    }

    func testRaisingTheWristToLookIsntASlump() {
        var detector = SlumpDetector()
        var t = 0.0
        while t < 50 {
            let f = min(1, max(0, t - 40))
            let g = (0.0, -sin(f * .pi / 2), -cos(f * .pi / 2))
            XCTAssertFalse(detector.add(gravity: g, acceleration: t >= 40 && t < 41 ? 0.1 : 0.002,
                                        still: 1, screenInUse: t >= 40.5, at: t))
            t += 0.05
        }
    }

    func testTheWatchCountsTheClockOnBetweenUpdates() {
        let status = SessionStatus(title: "Open Sit", remaining: 30, overtime: 0, isOvertime: false, isPaused: false,
                                   lengthLabel: "30 min", canLonger: true, canShorter: true, soundLevel: 0.35,
                                   isSleep: false, stayAwake: true)
        XCTAssertEqual(SessionStatus(status.dictionary), status)
        XCTAssertEqual(status.clock(after: 10).seconds, 20, accuracy: 0.001)
        XCTAssertTrue(status.clock(after: 40).overtime)
        var paused = status
        paused.isPaused = true
        XCTAssertEqual(paused.clock(after: 10).seconds, 30, accuracy: 0.001)
    }

    // MARK: - The Watch stops when nothing needs it

    func testTheWatchStopsAfterAFiveMinutePauseNotBefore() {
        XCTAssertFalse(WatchIdleRule.shouldStop(now: 1299, startedAt: 0, lastPhoneStatus: 1298, pausedSince: 1000))
        XCTAssertTrue(WatchIdleRule.shouldStop(now: 1300, startedAt: 0, lastPhoneStatus: 1298, pausedSince: 1000))
    }

    func testAnHourLongSessionKeepsTheWatchGoingWhileThePhoneKeepsTalking() {
        for minute in 0..<60 {
            let now = Double(minute * 60)
            XCTAssertFalse(WatchIdleRule.shouldStop(now: now, startedAt: 0, lastPhoneStatus: now - 5, pausedSince: nil))
        }
    }

    func testTheWatchStopsWhenThePhoneGoesQuiet() {
        XCTAssertFalse(WatchIdleRule.shouldStop(now: 700, startedAt: 0, lastPhoneStatus: 600, pausedSince: nil))
        XCTAssertTrue(WatchIdleRule.shouldStop(now: 780, startedAt: 0, lastPhoneStatus: 600, pausedSince: nil))
    }

    func testAWatchStartedAloneStopsAfterFifteenMinutes() {
        XCTAssertFalse(WatchIdleRule.shouldStop(now: 899, startedAt: 0, lastPhoneStatus: nil, pausedSince: nil))
        XCTAssertTrue(WatchIdleRule.shouldStop(now: 900, startedAt: 0, lastPhoneStatus: nil, pausedSince: nil))
        // Word from an old session before this one started doesn't stop it early.
        XCTAssertFalse(WatchIdleRule.shouldStop(now: 5000, startedAt: 4900, lastPhoneStatus: 1000, pausedSince: nil))
    }

    func testMovingToResumeIsntASlump() {
        var detector = SlumpDetector()
        var t = 0.0
        while t < 40 {
            _ = detector.add(gravity: (0, 0, -1), acceleration: 0.002, still: 1, screenInUse: false, at: t)
            t += 0.05
        }
        // Paused for ten minutes with no samples, then the wrist turns as the person resumes.
        detector.restart()
        t = 640
        var found = false
        while t < 650 {
            let f = min(1, max(0, t - 641))
            let g = (0.0, -sin(f * .pi / 2), -cos(f * .pi / 2))
            if detector.add(gravity: g, acceleration: t >= 641 && t < 642 ? 0.1 : 0.002, still: 1,
                            screenInUse: false, at: t) { found = true }
            t += 0.05
        }
        XCTAssertFalse(found)
    }

    func testSilentNoteSaysWhenNothingMarksTheEnd() {
        XCTAssertTrue(Guidance.silent.note(bells: false, taps: true).contains("tap"))
        XCTAssertTrue(Guidance.silent.note(bells: false, taps: false).contains("nothing marks the end"))
    }

    // MARK: - Saved session settings and Repeat

    private func freshDefaults() -> UserDefaults {
        let name = "test-\(UUID().uuidString)"
        let d = UserDefaults(suiteName: name)!
        d.removePersistentDomain(forName: name)
        return d
    }

    func testASessionsSettingsRoundTripAndRepeatPutsThemBack() {
        let d = freshDefaults()
        d.set(45, forKey: Prefs.sitMinutes)
        d.set(Guidance.light.rawValue, forKey: Prefs.guidance)
        d.set(false, forKey: Prefs.bell)
        d.set(true, forKey: Prefs.stayAwake)
        let setup = SessionSetup.current(kind: .openSit, pathStage: 0, pathMinutes: nil, lyingDown: false,
                                         placement: "lap", defaults: d)
        XCTAssertEqual(SessionSetup(json: setup.json), setup)
        XCTAssertTrue(setup.rows.contains { $0.label == "Length" && $0.value == "45 min" })
        XCTAssertTrue(setup.rows.contains { $0.label == "Bells" && $0.value == "Off" })

        let other = freshDefaults()
        setup.apply(to: other)
        XCTAssertEqual(other.integer(forKey: Prefs.sitMinutes), 45)
        XCTAssertEqual(other.string(forKey: Prefs.guidance), Guidance.light.rawValue)
        XCTAssertEqual(other.object(forKey: Prefs.bell) as? Bool, false)
        XCTAssertEqual(SessionSetup.current(kind: .openSit, pathStage: 0, pathMinutes: nil, lyingDown: false,
                                            placement: "lap", defaults: other), setup)
    }

    func testChangesDuringASessionAreListed() {
        var start = SessionSetup(kind: .openSit)
        start.sitMinutes = 30
        start.bellOn = true
        var end = start
        end.sitMinutes = 45
        XCTAssertEqual(SessionSetup.changes(from: start, to: end), ["Length: 30 min to 45 min"])
        XCTAssertEqual(SessionSetup.changes(from: start, to: start), [])
    }

    func testOlderSessionsShowWhatTheySavedAndCanStillBeRepeated() {
        XCTAssertNil(SessionSetup(json: ""))
        let sit = SessionSetup.fromOlder(title: "Open Sit", sleep: false, pathStage: 0, guidance: Guidance.silent.rawValue,
                                         sound: "chord", lyingDown: true, setSeconds: 1800)
        XCTAssertEqual(sit?.kind, .openSit)
        XCTAssertEqual(sit?.sitMinutes, 30)
        XCTAssertEqual(sit?.lyingDown, true)
        XCTAssertNil(sit?.bellOn, "not saved, so Repeat leaves the current setting")
        XCTAssertEqual(SessionSetup.fromOlder(title: "Sleep", sleep: true, pathStage: 0, guidance: "", sound: "",
                                              lyingDown: true, setSeconds: 4200)?.kind, .sleep)
        XCTAssertEqual(SessionSetup.fromOlder(title: "Set it down", sleep: false, pathStage: 1, guidance: "", sound: "",
                                              lyingDown: false, setSeconds: 900)?.kind, .path)
        XCTAssertNil(SessionSetup.fromOlder(title: "Something else", sleep: false, pathStage: 0, guidance: "", sound: "",
                                            lyingDown: false, setSeconds: 0))
    }

    func testASettingAddedLaterReadsAsNotSaved() {
        // A record written by this build, missing a field a later build might add, still decodes.
        let json = #"{"kind":"openSit","pathStage":0,"sitMinutes":20}"#
        XCTAssertEqual(SessionSetup(json: json)?.sitMinutes, 20)
        XCTAssertNil(SessionSetup(json: json)?.tapsOn)
    }

    // MARK: - Tips after a session

    private func sit(_ rating: Int, sound: String, lying: Bool = false, guidance: String = "asNeeded") -> SitFeatures {
        SitFeatures(date: .now, practice: "Open Sit", minutes: 30, rating: rating, guidance: guidance,
                    sound: sound, lyingDown: lying)
    }

    func testSomeoneWhoDoesBetterWithRainOffGetsThatTip() {
        var sits: [SitFeatures] = []
        for r in [3, 2, 3, 3, 2, 3, 3, 2, 3, 3] { sits.append(sit(r, sound: "chord+rain")) }
        for r in [5, 4, 5, 4, 5, 4, 5, 5, 4, 5] { sits.append(sit(r, sound: "chord")) }
        let tip = SessionTips(sits: sits).tip(after: .init(layers: ["chord", "rain"], lyingDown: false, guidance: "asNeeded"))
        XCTAssertEqual(tip?.change, .layer(id: "rain", on: false))
        XCTAssertTrue(tip?.text.contains("light rain off higher") ?? false, tip?.text ?? "")
        XCTAssertFalse(tip?.text.lowercased().contains("because") ?? true)
        // Already had it off: nothing useful to say.
        XCTAssertNil(SessionTips(sits: sits).tip(after: .init(layers: ["chord"], lyingDown: false, guidance: "asNeeded")))
        // Shown lately: not again for now.
        XCTAssertNil(SessionTips(sits: sits).tip(after: .init(layers: ["chord", "rain"], lyingDown: false, guidance: "asNeeded"),
                                                 recentlyShown: ["layer:rain"]))
    }

    func testRandomRatingsRarelyGetAConfidentTip() {
        var generator = SeededGenerator(seed: 7)
        var tips = 0
        let people = 300
        for _ in 0..<people {
            let sits = (0..<20).map { _ in
                sit(Int.random(in: 1...5, using: &generator),
                    sound: ["chord", "rain", "waves", "bowls"].filter { _ in Bool.random(using: &generator) }.joined(separator: "+"),
                    lying: Bool.random(using: &generator),
                    guidance: ["asNeeded", "light", "silent"].randomElement(using: &generator)!)
            }
            let now = SessionTips.Now(layers: ["chord", "rain", "waves", "bowls"].filter { _ in Bool.random(using: &generator) }
                                        .reduce(into: Set<String>()) { $0.insert($1) },
                                      lyingDown: Bool.random(using: &generator), guidance: "light")
            if SessionTips(sits: sits).tip(after: now) != nil { tips += 1 }
        }
        XCTAssertLessThan(Double(tips) / Double(people), 0.05)
    }

    func testTooFewSitsGiveNoTip() {
        let sits = [sit(1, sound: "chord+rain"), sit(1, sound: "chord+rain"), sit(5, sound: "chord"),
                    sit(5, sound: "chord"), sit(5, sound: "chord")]
        XCTAssertNil(SessionTips(sits: sits).tip(after: .init(layers: ["chord", "rain"], lyingDown: false, guidance: "asNeeded")))
    }

    func testGuidanceNotesDontPromiseBellsWhenTheyreOff() {
        for g in Guidance.allCases {
            XCTAssertFalse(g.note(bells: false).lowercased().contains("a bell"), "\(g)")
            XCTAssertFalse(g.note(bells: false).lowercased().contains("soft bell"), "\(g)")
        }
        XCTAssertTrue(Guidance.silent.note(bells: true).contains("bell"))
    }
}

/// A repeatable random number source for the simulated people in the tip tests.
struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed &+ 0x9E3779B97F4A7C15 }
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}

