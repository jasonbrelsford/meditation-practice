import Foundation

/// The guided practices. All script text here is original to this app.
enum PracticeLibrary {

    // MARK: - Small circulation

    /// The small circulation: settle, carry attention around the loop of points
    /// like a ping-pong ball sliding from one to the next, then gather and sink.
    static func smallCirculation(
        rounds: Int = 6,
        pace: OrbitPace = .steady,
        naming: PointNaming = .traditional
    ) -> Practice {
        var steps: [Step] = []

        steps.append(Step(
            phase: .settle,
            title: "Settle",
            cue: "Welcome. Sit near the front of your seat with your feet flat, or stand with your knees soft. Let your shoulders drop, and let your hands rest.",
            detail: "Feet flat. Spine tall but easy. Shoulders heavy. Eyes open or closed, whichever is easier.",
            seconds: 40,
            bell: true,
            clips: ["intro_settle"]
        ))
        steps.append(Step(
            phase: .settle,
            title: "Tongue to the palate",
            cue: "Rest the tip of your tongue lightly on the roof of your mouth, just behind the front teeth. Keep it there for the whole practice.",
            detail: "Tongue tip resting just behind the upper teeth. This joins the front and back of the loop.",
            seconds: 20,
            clips: ["intro_tongue"]
        ))
        steps.append(Step(
            phase: .settle,
            title: "Breathe into the belly",
            cue: "Let the breath move the belly, not the chest. Breathe in for four, and out for six. Each out-breath settles downward, like sand sinking in still water.",
            detail: "In for 4, out for 6. The belly moves, the chest stays quiet.",
            seconds: 60,
            pace: .settling,
            clips: ["intro_belly"]
        ))
        steps.append(Step(
            phase: .settle,
            title: "Palms over the lower belly",
            cue: "Place your palms over your lower belly, one over the other. Feel the warmth of your hands. This is \(naming.spoken(.xiaDantian)), where every round begins and ends.",
            detail: "Laogong, the center of the palms, rests over Xia Dantian. Notice warmth, weight, the breath under your hands.",
            seconds: 40,
            focus: .xiaDantian,
            pace: .settling,
            clips: ["intro_palms"]
        ))
        steps.append(Step(
            phase: .orbit,
            title: "The ball",
            cue: "Now picture a small ball of light, like a ping-pong ball, resting in your lower belly. As each point is called, let the ball slide along to it. Don't push it. If you lose track, just start again from the last point you heard.",
            detail: "Picture a light ball at the lower belly. It slides to each point as it's named. Lost track? Start from the last point called.",
            seconds: 25,
            focus: .xiaDantian,
            clips: ["intro_ball"]
        ))

        let perPoint = pace.secondsPerPoint
        for round in 1...max(1, rounds) {
            for (index, point) in FocusPoint.orbit.enumerated() {
                let firstRound = round == 1
                let spoken = naming.spoken(point)
                var cue = spoken
                var clips = naming.clips(point)
                if firstRound {
                    cue = "\(spoken). \(point.location)"
                    clips.append("where_\(point.rawValue)")
                }
                if index == 0 && round > 1 {
                    cue = "\(spoken). Round \(round)."
                    if round <= 20 { clips.append("round_\(round)") }
                }
                steps.append(Step(
                    phase: .orbit,
                    title: point.name,
                    cue: cue,
                    detail: "\(point.plainName). \(point.location)",
                    seconds: firstRound ? max(perPoint, 12) : perPoint,
                    focus: point,
                    clips: clips
                ))
            }
        }

        steps.append(contentsOf: closing(naming: naming))
        return Practice(
            kind: .smallCirculation,
            title: "Small Circulation",
            subtitle: "Guide a ball of attention around the loop of points, then gather and sink.",
            steps: steps
        )
    }

    // MARK: - Standing root

    /// Standing practice (zhan zhuang): sink the weight, root through the soles.
    static func standingRoot(minutes: Int = 8, naming: PointNaming = .traditional) -> Practice {
        var steps: [Step] = []
        steps.append(Step(
            phase: .settle,
            title: "Find your stance",
            cue: "Stand with your feet shoulder-width apart, toes forward. Unlock your knees and let them bend a little, as if you were about to sit on a high stool.",
            detail: "Feet shoulder-width. Knees soft and slightly bent. Weight even between both feet.",
            seconds: 30,
            bell: true,
            clips: ["stand_stance"]
        ))
        steps.append(Step(
            phase: .settle,
            title: "Embrace the tree",
            cue: "Raise your arms to chest height in a loose circle, as if hugging a large tree. Let the elbows hang. Let the shoulders drop away from the ears.",
            detail: "Arms in a loose circle at chest height. Elbows heavy. Fingers apart. Shoulders down.",
            seconds: 30,
            clips: ["stand_tree"]
        ))
        steps.append(Step(
            phase: .root,
            title: "Weight into the soles",
            cue: "Feel your weight pour down through your legs into \(naming.spoken(.yongquan)), the soles of the feet. Let the ground hold you.",
            detail: "Yongquan, behind the ball of each foot. Let the weight pour down into it.",
            seconds: 45,
            focus: .yongquan,
            pace: .sinking,
            clips: ["stand_soles"]
        ))
        steps.append(Step(
            phase: .root,
            title: "Sink on the out-breath",
            cue: "Each out-breath sinks a little lower. Breathe in for four, and out for eight. Nothing to lift, nothing to hold up.",
            detail: "In for 4, out for 8. Every exhale drops the weight a little more.",
            seconds: 60,
            focus: .xiaDantian,
            pace: .sinking,
            clips: ["stand_sink"]
        ))
        steps.append(Step(
            phase: .root,
            title: "Heavy tailbone",
            cue: "Let the tailbone hang heavy, like a plumb line. The lower back lengthens by itself. Relax rather than push.",
            detail: "Weilu hangs heavy. Lower back long. If you're forcing anything, let it go.",
            seconds: 45,
            focus: .weilu,
            pace: .sinking,
            clips: ["stand_tailbone"]
        ))

        // 210 s of setup before, 150 s of lowering the arms and closing after.
        let holdSeconds = max(60, Double(minutes) * 60 - 210 - 150)
        let reminders = [
            "Soften the knees. Let the weight drop into the feet.",
            "Shoulders heavy. Elbows heavy.",
            "If the head feels busy, bring attention down to the belly and the soles.",
            "Nothing to do. Just stand, and let the ground hold you.",
        ]
        let chunk = holdSeconds / Double(reminders.count)
        for (n, reminder) in reminders.enumerated() {
            steps.append(Step(
                phase: .root,
                title: "Stand",
                cue: reminder,
                detail: "Stay. Breathe low and slow. Weight in the soles.",
                seconds: chunk,
                focus: .yongquan,
                clips: ["stand_r\(n + 1)"]
            ))
        }
        steps.append(Step(
            phase: .close,
            title: "Lower the arms",
            cue: "Slowly lower your arms and rest your palms over your lower belly.",
            detail: "Palms over Xia Dantian.",
            seconds: 30,
            focus: .laogong,
            clips: ["stand_lower"]
        ))
        steps.append(contentsOf: closing(naming: naming, includeGather: false))
        return Practice(
            kind: .standingRoot,
            title: "Standing Root",
            subtitle: "Stand like a tree. Pour the weight into your soles and let the breath sink.",
            steps: steps
        )
    }

    // MARK: - Open sit

    /// A quiet sit of a set length, guided as much or as little as the person likes.
    /// When the time is up the bell rings and they can keep sitting for as long as they want.
    /// Lying down, the phone rests on the belly to follow the breath, and the guide skips the sitting cues.
    static func openSit(minutes: Int = 30, guidance: Guidance = .asNeeded, lyingDown: Bool = false) -> Practice {
        let total = Double(max(5, min(minutes, 180)) * 60)
        var steps: [Step] = []
        let sitDetail = lyingDown
            ? "Lie on your back, arms by your sides. Let the breath be low and slow. When the mind wanders, come back to the belly."
            : "Sit tall and easy. Let the breath be low and slow. When the mind wanders, come back to the belly."
        let settle = lyingDown
            ? Step(phase: .settle, title: "Settle", cue: VoiceLines.text["intro_belly"] ?? "",
                   detail: "Lie back. Let the floor hold you. In for 4, out for 6.", seconds: 60, pace: .settling,
                   bell: true, clips: ["intro_belly"])
            : Step(phase: .settle, title: "Settle", cue: VoiceLines.text["intro_settle"] ?? "",
                   detail: "Feet flat. Spine tall but easy. Shoulders heavy.", seconds: 40, bell: true,
                   clips: ["intro_settle"])

        func spoken(_ clips: [String]) -> String {
            clips.compactMap { VoiceLines.text[$0] }.joined(separator: " ")
        }

        func addSits(_ seconds: Double, chunk: Double, clips: (Int) -> [String], bell: Bool) {
            var left = seconds
            var n = 0
            while left > 0.5 {
                let length = left < chunk * 1.5 ? left : chunk
                steps.append(Step(phase: .rest, title: "Sit", cue: spoken(clips(n)),
                                  detail: sitDetail, seconds: length, bell: bell && n > 0, clips: clips(n)))
                left -= length
                n += 1
            }
        }

        switch guidance {
        case .asNeeded:
            // A bell, the settling words on screen only, then one long quiet sit.
            // The voice is heard only when a reading calls for help.
            var quietSettle = settle
            quietSettle.cue = ""
            quietSettle.clips = []
            quietSettle.detail = spoken(settle.clips)
            steps.append(quietSettle)
            addSits(total - settle.seconds, chunk: total, clips: { _ in [] }, bell: false)
        case .light:
            steps.append(settle)
            addSits(total - settle.seconds, chunk: total, clips: { _ in [] }, bell: false)
        case .silent:
            steps.append(Step(phase: .rest, title: "Sit", cue: "", detail: sitDetail,
                              seconds: min(900, total), bell: true))
            if total > 900 {
                addSits(total - 900, chunk: 900, clips: { _ in [] }, bell: true)
                // The first of these chunks follows the opening bell 15 minutes on, so it rings too.
                if let i = steps.indices.dropFirst().first { steps[i].bell = true }
            }
        }

        var practice = Practice(
            kind: .openSit,
            title: "Open Sit",
            subtitle: lyingDown
                ? "Lie down for as long as you choose, with the phone on your belly, then keep going if you want to."
                : "Sit for as long as you choose, then keep going if you want to.",
            steps: steps
        )
        practice.openEnded = true
        // Only Light grounds you in words at the end; the others end with the bell alone.
        practice.endClips = guidance == .light ? ["close_sink"] : []
        practice.allowsCoaching = guidance == .asNeeded
        return practice
    }

    // MARK: - Sleep

    /// The meditation in the sleep practice sets the pace of the easing, in minutes.
    static let sleepOpeningRange = 5...45
    /// The whole practice runs from 15 minutes to 3 hours past the meditation.
    static let sleepRange = 15...180

    /// The guide's lines in the sleep practice, when the voice is on: seconds from the start, and the clip.
    /// Each comes further after the last, and then they simply stop. They lean toward sinking lower and
    /// letting go; none of them mentions staying awake, bells or an ending, and nothing says the
    /// meditation is over. The second matches the slower 4-in, 8-out breath on screen.
    static let sleepLines: [(at: Double, clip: String)] = [
        (0, "intro_belly"),
        (60, "stand_sink"),
        (150, "path_relax_1"),
        (270, "path_relax_2"),
        (420, "path_relax_3"),
        (600, "path_relax_4"),
        (810, "coach_heart_2"),
    ]

    /// The sleep practice: attention on a slowing breath at first, then less and less to follow, while the
    /// background sound eases, too slowly to notice, toward a softer, darker sleep sound. It holds there and
    /// fades out at the end. There's no point where the meditation ends: one title, one screen, no bells,
    /// no taps, no coaching, and it never keeps going past the end. The guide's quiet lines play only if
    /// the voice is switched on.
    ///
    /// `rampMinutes` is how long the easing takes, from just after the first paced breaths.
    /// Left out, it's the meditation's length plus 15 minutes.
    static func sleepPractice(openingMinutes: Int, sleepMinutes: Int, lyingDown: Bool = true,
                              rampMinutes: Double? = nil, deepSleepPulses: Bool = false) -> Practice {
        let opening = Double(min(max(openingMinutes, sleepOpeningRange.lowerBound), sleepOpeningRange.upperBound)) * 60
        let sleep = Double(min(max(sleepMinutes, sleepRange.lowerBound), sleepRange.upperBound)) * 60
        let total = opening + sleep
        let detail = lyingDown
            ? "Lie back and let the bed hold you. Follow the breath for a while, then let even that go."
            : "Sit easy and follow the breath for a while, then let even that go. Lie down whenever you like; the sound carries on."
        var steps: [Step] = []
        let lines = sleepLines
        for (i, line) in lines.enumerated() {
            let end = i + 1 < lines.count ? lines[i + 1].at : total
            // The first two and a half minutes guide a slowing breath on screen; after that, nothing to follow.
            let pace: BreathPace? = line.at < 60 ? .settling : (line.at < 150 ? .sinking : nil)
            steps.append(Step(phase: i == 0 ? .settle : .rest, title: "Sleep", cue: "", detail: detail,
                              seconds: end - line.at, pace: pace, clips: [line.clip]))
        }
        var practice = Practice(
            kind: .sleep,
            title: "Sleep",
            subtitle: "A short meditation that thins out into sleep, with sound that eases down by itself and fades out at the end. Nothing in it will try to wake you.",
            steps: steps
        )
        practice.openEnded = false
        practice.endClips = []
        practice.allowsCoaching = false
        practice.isSleep = true
        practice.sleepRampStart = 60
        let ramp = rampMinutes ?? (opening / 60 + 15)
        practice.sleepRampSeconds = min(max(ramp, 10), 60) * 60
        practice.deepSleepPulses = deepSleepPulses
        return practice
    }

    // MARK: - Closing

    /// Every practice ends the same way: gather at the lower belly, sink to the soles, rest.
    static func closing(naming: PointNaming, includeGather: Bool = true) -> [Step] {
        var steps: [Step] = []
        if includeGather {
            steps.append(Step(
                phase: .close,
                title: "Gather",
                cue: "Let the ball come to rest in \(naming.spoken(.xiaDantian)), your lower belly. Place your palms there again. Let everything you've stirred up settle and collect there.",
                detail: "The ball rests at the lower belly. Palms over it. Let it collect and settle.",
                seconds: 45,
                focus: .xiaDantian,
                pace: .sinking,
                bell: true,
                clips: ["close_gather"]
            ))
        }
        steps.append(Step(
            phase: .close,
            title: "Sink",
            cue: "Now let your attention drop down through your legs to the soles of your feet. Feel the floor. Feel your weight.",
            detail: "Down through the legs to Yongquan. Feel the floor under you.",
            seconds: 40,
            focus: .yongquan,
            pace: .sinking,
            clips: ["close_sink"]
        ))
        steps.append(Step(
            phase: .rest,
            title: "Rest",
            cue: "Rest here. Nothing to do.",
            detail: "Just sit, or stand. Let whatever comes come and go.",
            seconds: 60,
            clips: ["close_rest"]
        ))
        steps.append(Step(
            phase: .close,
            title: "Finish",
            cue: "To finish, rub your palms together until they're warm, and gently wash your face with them. Take your time getting up.",
            detail: "Rub the palms warm. Wash the face with them. Move slowly.",
            seconds: 20,
            bell: true,
            clips: ["close_finish"]
        ))
        return steps
    }
}
