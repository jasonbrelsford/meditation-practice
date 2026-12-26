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
}
