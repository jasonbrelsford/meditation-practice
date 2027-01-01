import Combine
import SwiftUI
import SwiftData

struct SessionView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(WatchLink.self) private var watch
    @AppStorage(Prefs.naming) private var naming: PointNaming = .traditional
    @AppStorage(Prefs.soundLayers) private var soundLayers = SoundLayer.defaults.saved
    @AppStorage(Prefs.soundLevel) private var soundLevel = 0.35
    @AppStorage("breathTestResultsV2") private var breathTests = ""
    @State private var showSounds = false
    @AppStorage(Prefs.voiceCommands) private var voiceCommandsOn = false
    @AppStorage(Prefs.voiceFeedback) private var voiceFeedback = ""
    @State private var listener = VoiceListener()
    /// The last change Orbit made, and how to undo it, for "I don't want that".
    @State private var lastChange: (words: String, kind: String, undo: (() -> Void)?)?
    @State private var batteryStart: Double?
    @AppStorage(Prefs.bell) private var bellsOn = true
    @AppStorage(Prefs.sleepSettles) private var sleepSettles = ""
    @State private var sleepLearner = SleepLearner()
    /// In Sleep, when the screen was last touched, in seconds from the start; it dims soon after.
    @State private var sleepTouchedAt: Double = 0
    @AppStorage(Prefs.stayAwake) private var stayAwake = false
    @AppStorage(Prefs.phoneTaps) private var tapsOn = true
    @State private var tapper = StayAwakeTapper()
    /// The Deepening path's length, which isn't saved, so the Watch can change it.
    @State private var pathMinutes: Int
    /// Why the last change asked from the Watch couldn't be made.
    @State private var watchNote: String?
    @State private var statusTick = 0
    /// The settings this session started with, for its record.
    @State private var startSetup: SessionSetup
    @State private var stayAwakeSent = 0
    @State private var stayAwakeReached = 0
    @AppStorage(Prefs.tips) private var tipsOn = true
    /// Worked out once, when the end screen opens.
    @State private var summaryTip: SessionTip?
    /// When the session was paused, to know whether the Watch ended its session meanwhile.
    @State private var pausedAt: Date?

    @State private var player: SessionPlayer
    @State private var body_: BodySensor
    @State private var head = HeadSensor()
    @State private var coach: Coach
    @State private var lastCoachLine: String?
    @State private var startHeartRate: Double?
    @State private var showSummary = false
    @State private var saved = false

    private let options: SessionOptions
    private let coachClock = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    init(practice: Practice, options: SessionOptions) {
        self.options = options
        _player = State(initialValue: SessionPlayer(practice: practice, voiceOn: options.voiceOn, bellOn: options.bellOn,
                                                  guideVoice: VoicePlayer.resolve(options.guideVoice),
                                                  layers: options.layers, soundLevel: options.soundLevel,
                                                  listens: UserDefaults.standard.bool(forKey: Prefs.voiceCommands) && Plus.isActive && !practice.isSleep,
                                                  tapsOn: options.tapsOn))
        _body_ = State(initialValue: BodySensor(placement: options.placement))
        _pathMinutes = State(initialValue: max(5, practice.minutes))
        _startSetup = State(initialValue: SessionSetup.current(
            kind: practice.kind, pathStage: practice.pathStage,
            pathMinutes: practice.kind == .path ? practice.minutes : nil,
            lyingDown: options.lyingDown, placement: options.placement.rawValue))
        var coach = Coach()
        coach.enabled = options.coachOn
        _coach = State(initialValue: coach)
    }

    var body: some View {
        VStack(spacing: 16) {
            header
            if player.practice.isSleep {
                SleepFace(player: player)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .layoutPriority(1)
            } else if player.practice.isSit {
                SitClock(player: player, showsBeat: player.layers.contains(.beat))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .layoutPriority(1)
            } else {
                OrbitDiagramView(
                    focus: player.step.focus,
                    previous: player.previousFocus,
                    progress: player.stepProgress,
                    naming: naming
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.horizontal, 8)
                .layoutPriority(1)
            }

            VStack(spacing: 8) {
                Text(player.isOvertime ? "Keep sitting" : player.step.title)
                    .font(.title2.weight(.semibold))
                // In Sleep the words show only at the start, and nothing on screen changes after.
                Text(player.isOvertime ? "Your time is up. Stay as long as you like, and tap Finish when you're done."
                     : (player.practice.isSleep && player.totalElapsed > 150 ? " " : player.step.detail))
                    .font(.body)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if let breath = player.breath {
                    BreathBar(inhaling: breath.inhaling, fraction: breath.fraction)
                        .frame(height: 22)
                        .padding(.horizontal, 40)
                }
            }
            .padding(.horizontal)
            .animation(.easeInOut(duration: 0.4), value: player.stepIndex)

            if !player.practice.isSleep {
                SensorStrip(body_: body_, head: head, watch: watch, coachLine: lastCoachLine)
            }
            controls
        }
        .padding(.vertical)
        .overlay {
            // In Sleep the screen goes nearly black soon after the start; a tap brings it back for a while.
            if player.practice.isSleep {
                Color.black
                    .opacity(sleepDimmed ? 0.94 : 0)
                    .ignoresSafeArea()
                    .allowsHitTesting(sleepDimmed)
                    .onTapGesture { sleepTouchedAt = player.totalElapsed }
                    .animation(.easeInOut(duration: sleepDimmed ? 20 : 0.4), value: sleepDimmed)
            }
        }
        .onAppear {
            player.setBreathBaseline(lastCountedBreathing)
            coach.restingHeartRate = pastRestingHeartRate()
            coach.muted = VoiceFeedbackStore.mutedCoachKinds(voiceFeedback)
            UIDevice.current.isBatteryMonitoringEnabled = true
            batteryStart = Self.battery()
            if player.listens {
                listener.isOrbitSpeaking = { [player] in player.isSpeaking }
                listener.onCommand = { handle($0) }
                listener.start()
            }
            player.start()
            watch.requestWatchStart()
            watch.onCommand = { handleWatch($0) }
            sendWatchStatus()
            body_.start()
            head.start()
        }
        .onDisappear {
            watch.onCommand = nil
            watch.sendSessionEnded()
            // The Watch's readings end with the session.
            if watch.isLive { watch.requestWatchStop() }
            listener.stop()
            player.stop()
            body_.stop()
            head.stop()
        }
        .onReceive(coachClock) { _ in
            followBody()
            checkCoach()
            learnSleep()
            checkStayAwake()
            statusTick += 1
            if statusTick % 5 == 0 { sendWatchStatus() }
        }
        .onChange(of: soundLayers) { _, saved in player.setLayers(Plus.allowedLayers(Set(saved: saved))) }
        .onChange(of: soundLevel) { _, level in
            player.setSoundLevel(level)
            sendWatchStatus()
        }
        .onChange(of: player.isPaused) { _, paused in
            sendWatchStatus()
            // Paused: the phone's and AirPods' motion readings stop too, so nothing counts while paused.
            if paused {
                pausedAt = .now
                body_.stop()
                head.stop()
            } else {
                body_.start()
                head.start()
                // A long pause ended the Watch's session; start it again. A short one only paused it,
                // and it picks up by itself from the status just sent.
                if let pausedAt, Date.now.timeIntervalSince(pausedAt) >= WatchIdleRule.endPausedAfter - 15 {
                    watch.requestWatchStart()
                }
                pausedAt = nil
            }
        }
        .onChange(of: player.isOvertime) { _, _ in sendWatchStatus() }
        .onChange(of: stayAwake) { _, on in
            // Switched off: any tap already on its way to the Watch is called off too.
            if !on { watch.sendTapCancel() }
            sendWatchStatus()
        }
        .onChange(of: tapsOn) { _, on in player.setTapsOn(on) }
        .onChange(of: showSummary) { _, showing in if showing { summaryTip = makeTip() } }
        .onChange(of: player.isFinished) { _, finished in
            guard finished else { return }
            watch.sendSessionEnded()
            if player.practice.isSleep { endSleep() }
            showSummary = true
        }
        .onChange(of: bellsOn) { _, on in player.setBellsOn(on) }
        .sheet(isPresented: $showSummary) {
            SummaryView(
                practiceTitle: player.practice.title,
                seconds: player.totalElapsed + player.overtime,
                extraSeconds: player.overtime,
                stillShare: body_.stillShare,
                breathsPerMinute: body_.averageBreathsPerMinute,
                startHeartRate: startHeartRate,
                endHeartRate: watch.isLive ? watch.heartRate : nil,
                alreadySaved: player.practice.isSleep && saved,
                battery: batteryStart.flatMap { start in Self.battery().map { (start: start, end: $0) } },
                tip: summaryTip,
                onTryTip: { TipMemory.apply($0.change) },
                onTipsOff: { tipsOn = false },
                onSave: { note, rating in save(note: note, rating: rating) },
                onClose: { dismiss() }
            )
            .interactiveDismissDisabled()
        }
    }

    private var header: some View {
        HStack {
            Button {
                endEarly()
            } label: {
                Image(systemName: "xmark")
                    .font(.headline)
                    .padding(10)
            }
            .accessibilityLabel("End session")
            Spacer()
            if !player.practice.isSleep {
                Text(player.isOvertime ? "+" + timeString(player.overtime) : timeString(player.remaining))
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                showSounds = true
            } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.headline)
                    .foregroundStyle(.secondary)
                    .padding(10)
            }
            .accessibilityLabel("Settings")
            .sheet(isPresented: $showSounds, onDismiss: { sleepTouchedAt = player.totalElapsed }) {
                // Every setting of this practice; the session keeps running underneath.
                NavigationStack {
                    SessionSettingsView(player: player, options: options, coachOn: $coach.enabled) {
                        showSounds = false
                    }
                }
                .presentationDetents([.medium, .large])
            }
        }
        .overlay(alignment: .bottom) {
            if !player.practice.isSleep {
                ProgressView(value: player.totalProgress)
                    .padding(.horizontal)
                    .offset(y: 10)
            }
        }
        .padding(.horizontal)
    }

    @ViewBuilder
    private var controls: some View {
        if player.isOvertime {
            Button {
                player.finishOvertime()
            } label: {
                Text("Finish")
                    .font(.headline)
                    .frame(maxWidth: 220)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .padding(.bottom, 8)
        } else if player.practice.isSit {
            Button { player.togglePause() } label: {
                Image(systemName: player.isPaused ? "play.circle.fill" : "pause.circle.fill")
                    .font(.system(size: 56))
            }
            .accessibilityLabel(player.isPaused ? "Resume" : "Pause")
            .padding(.bottom, 8)
        } else {
            stepControls
        }
    }

    private var stepControls: some View {
        HStack(spacing: 48) {
            Button { player.back() } label: {
                Image(systemName: "backward.end.fill").font(.title2)
            }
            .accessibilityLabel("Back")
            Button { player.togglePause() } label: {
                Image(systemName: player.isPaused ? "play.circle.fill" : "pause.circle.fill")
                    .font(.system(size: 56))
            }
            .accessibilityLabel(player.isPaused ? "Resume" : "Pause")
            Button { player.skip() } label: {
                Image(systemName: "forward.end.fill").font(.title2)
            }
            .accessibilityLabel("Next")
        }
        .padding(.bottom, 8)
    }

    /// Your own breathing rate from your last breathing test (the breaths you counted in two minutes).
    private var lastCountedBreathing: Double? {
        guard let data = breathTests.data(using: .utf8),
              let last = try? JSONDecoder().decode([BreathTestResult].self, from: data).last,
              last.yours > 0 else { return nil }
        return Double(last.yours) / 2
    }

    /// Let the heartbeat pulse and breath swell follow the body: the Watch for heart rate, and the
    /// phone on the belly (or the Watch) for breathing.
    private func followBody() {
        player.follow(heartRate: watch.isLive ? watch.heartRate : nil, breathsPerMinute: currentBreathing)
    }

    /// Breathing from the phone on the belly when it can follow it well, else from the Watch.
    private var currentBreathing: Double? {
        if body_.breathQuality == .good, let b = body_.breathsPerMinute { return b }
        return watch.isLive ? watch.wristBreathsPerMinute : nil
    }

    /// Your usual heart rate at the end of past sits, so the guide knows when you started already calm.
    private func pastRestingHeartRate() -> Double? {
        var descriptor = FetchDescriptor<SessionRecord>(sortBy: [SortDescriptor(\.date, order: .reverse)])
        descriptor.fetchLimit = 30
        let rates = ((try? modelContext.fetch(descriptor)) ?? []).filter { !$0.sleep }.compactMap(\.endHeartRate)
        return rates.count >= 3 ? rates.median : nil
    }

    private func checkCoach() {
        guard player.hasStarted, !player.isPaused, !player.isFinished else { return }
        if startHeartRate == nil, watch.isLive, player.totalElapsed > 20 {
            startHeartRate = watch.heartRate
        }
        // Coaching speaks only where the practice allows it, and not past the set time.
        guard player.practice.allowsCoaching, !player.isOvertime else { return }
        let reading = Coach.Reading(
            sessionElapsed: player.totalElapsed,
            phase: player.step.phase,
            stillness: watch.isLive ? min(body_.stillness ?? 1, watch.wristStillness ?? 1) : body_.stillness,
            breathsPerMinute: currentBreathing,
            heartRate: watch.isLive ? watch.heartRate : nil
        )
        if let line = coach.evaluate(reading) {
            lastCoachLine = line.text
            player.say(clip: line.clip)
            lastChange = ("Guide line: \(line.text)", "coach:\(line.kind)", nil)
        }
    }

    private static func battery() -> Double? {
        let level = UIDevice.current.batteryLevel
        return level >= 0 ? Double(level) : nil
    }

    /// Acts on a voice command, confirming with a soft tone rather than words.
    private func handle(_ command: VoiceCommand) {
        func changed(_ words: String, _ kind: String, undo: @escaping () -> Void) {
            lastChange = (words, kind, undo)
            player.chime(rising: true)
        }
        switch command {
        case .slower, .faster:
            let step: Double = command == .slower ? -1 : 1
            if player.nudgeSwell(by: step) {
                changed(command == .slower ? "Breath swell slowed" : "Breath swell quickened",
                        command == .slower ? "slower" : "faster") { _ = player.nudgeSwell(by: -step) }
            } else { player.chime(rising: false) }
        case .deeper:
            let before = player.swellDepth
            player.setSwellDepth(before + 0.1)
            changed("Breath swell deepened", "deeper") { player.setSwellDepth(before) }
        case .quieter, .louder:
            let before = soundLevel
            soundLevel = max(0.05, min(1, soundLevel * (command == .quieter ? 0.75 : 1.33)))
            changed(command == .quieter ? "Sound turned down" : "Sound turned up",
                    command == .quieter ? "quieter" : "louder") { soundLevel = before }
        case .more(let id), .less(let id):
            guard let layer = SoundLayer(rawValue: id) else { return }
            let on = { if case .more = command { return true }; return false }()
            var set = Set<SoundLayer>(saved: soundLayers)
            let before = soundLayers
            if on { set.insert(layer) } else { set.remove(layer) }
            soundLayers = set.saved
            changed("\(layer.label) \(on ? "on" : "off")", "\(on ? "more" : "less"):\(id)") { soundLayers = before }
        case .stopTalking:
            coach.enabled = false
            player.hush()
            changed("Guide quiet for this sit", "quiet") { coach.enabled = player.practice.allowsCoaching }
        case .dislike:
            guard let last = lastChange else { player.chime(rising: false); return }
            last.undo?()
            voiceFeedback = VoiceFeedbackStore.adding(
                VoiceFeedback(date: .now, change: last.words, kind: last.kind, liked: false), to: voiceFeedback)
            if last.kind.hasPrefix("coach:") { coach.muted.insert(String(last.kind.dropFirst(6))) }
            lastChange = nil
            player.chime(rising: false)
        case .like:
            guard let last = lastChange else { return }
            voiceFeedback = VoiceFeedbackStore.adding(
                VoiceFeedback(date: .now, change: last.words, kind: last.kind, liked: true), to: voiceFeedback)
            player.chime(rising: true)
        case .end:
            endEarly()
        }
    }

    /// In the sleep practice, notice when you've settled, so tonight's sound finishes easing toward
    /// sleep and the next night's easing takes about as long as yours does. It stays on the phone.
    private func learnSleep() {
        guard player.practice.isSleep, player.hasStarted, !player.isPaused, !player.isFinished else { return }
        let stillness = watch.isLive ? min(body_.stillness ?? 1, watch.wristStillness ?? 1) : body_.stillness
        sleepLearner.update(seconds: player.totalElapsed, stillness: stillness,
                            heartRate: watch.isLive ? watch.heartRate : nil)
        if let at = sleepLearner.settledAt { player.markSettled(at: at) }
    }

    // MARK: - A tip after the session

    /// One tip from past rated sits, never in Sleep. Marked as shown so it doesn't repeat for a few days.
    private func makeTip() -> SessionTip? {
        guard tipsOn, !player.practice.isSleep else { return nil }
        var descriptor = FetchDescriptor<SessionRecord>(sortBy: [SortDescriptor(\.date, order: .reverse)])
        descriptor.fetchLimit = 200
        let sits = ((try? modelContext.fetch(descriptor)) ?? []).filter { !$0.sleep }.map(\.features)
        let now = SessionTips.Now(layers: Set(player.layersPlayed.map(\.rawValue)), lyingDown: options.lyingDown,
                                  guidance: options.guidance?.rawValue ?? "")
        let tip = SessionTips(sits: sits).tip(after: now, recentlyShown: TipMemory.recentlyShown())
        if let tip { TipMemory.markShown(tip.id) }
        return tip
    }

    // MARK: - The Watch during a session

    /// Tell the Watch how the session stands, for its controls.
    private func sendWatchStatus() {
        guard player.hasStarted, !player.isFinished else { return }
        let length = PracticeBuilder.watchLength(kind: player.practice.kind, pathMinutes: pathMinutes)
        watch.send(status: SessionStatus(
            title: player.practice.title, remaining: player.remaining, overtime: player.overtime,
            isOvertime: player.isOvertime, isPaused: player.isPaused, lengthLabel: length.label,
            canLonger: length.value < length.range.upperBound && !player.isOvertime,
            canShorter: length.value > length.range.lowerBound && !player.isOvertime,
            soundLevel: soundLevel, isSleep: player.practice.isSleep,
            stayAwake: stayAwake && !player.practice.isSleep, note: watchNote))
    }

    /// Something asked for from the Watch. The phone does it exactly as its own controls would.
    private func handleWatch(_ command: WatchCommand) {
        guard player.hasStarted, !player.isFinished else { return }
        watchNote = nil
        switch command {
        case .pause: if !player.isPaused { player.togglePause() }
        case .resume: if player.isPaused { player.togglePause() }
        case .longer, .shorter: changeLength(longer: command == .longer)
        case .louder, .quieter:
            soundLevel = max(0.05, min(1, soundLevel * (command == .quieter ? 0.75 : 1.33)))
        case .awakeOn: if !player.practice.isSleep { stayAwake = true }
        case .awakeOff: stayAwake = false
        case .end:
            endEarly()
            return
        }
        sendWatchStatus()
    }

    /// One step longer or shorter, with the same limits as the settings on the phone: a length
    /// shorter than the time already spent is put back, and the Watch says why.
    private func changeLength(longer: Bool) {
        let length = PracticeBuilder.watchLength(kind: player.practice.kind, pathMinutes: pathMinutes)
        let new = min(length.range.upperBound, max(length.range.lowerBound, length.value + (longer ? length.step : -length.step)))
        guard new != length.value else { return }
        let d = UserDefaults.standard
        func setLength(_ value: Int) {
            if let key = length.key { d.set(value, forKey: key) } else { pathMinutes = value }
        }
        setLength(new)
        let stage = PathStage(rawValue: player.practice.pathStage) ?? .setDown
        let built = PracticeBuilder.saved(kind: player.practice.kind, stage: stage, pathMinutes: pathMinutes,
                                          lyingDown: options.lyingDown).practice
        if let reason = player.replacePractice(built) {
            setLength(length.value)
            watchNote = reason
        }
    }

    /// Stay-awake taps: only when switched on, never in Sleep, and only on a real sign of drifting
    /// off (the head dropping with AirPods in, or the Watch feeling the wrist slump). A tap needs the
    /// Watch, since that's where it's felt.
    private func checkStayAwake() {
        let active = stayAwake && !player.practice.isSleep && player.hasStarted && !player.isPaused
            && !player.isFinished && player.totalElapsed > 120 && watch.isLive
        let level = tapper.update(at: Date.now.timeIntervalSinceReferenceDate,
                                  headDrift: head.isConnected ? head.driftDegrees : nil,
                                  wristSlumps: watch.wristSlumps, active: active)
        if let level, watch.sendTap(level: level, reached: { stayAwakeReached += 1 }) {
            stayAwakeSent += 1
        }
    }

    /// Sleep dims the screen two minutes after the start, or 30 seconds after a tap.
    private var sleepDimmed: Bool {
        player.hasStarted && !player.isFinished && !player.isPaused && !showSounds
            && player.totalElapsed > max(120, sleepTouchedAt + 30)
    }

    /// A sleep sit has ended by itself: close everything quietly and keep the record, so nothing
    /// waits on a tap from someone who's asleep.
    private func endSleep() {
        listener.stop()
        body_.stop()
        head.stop()
        if watch.isLive { watch.requestWatchStop() }
        save(note: "", rating: 0)
        player.stop()
    }

    private func endEarly() {
        watch.sendSessionEnded()
        player.stop()
        if player.totalElapsed + player.overtime > 60 {
            showSummary = true
        } else {
            dismiss()
        }
    }

    private func save(note: String, rating: Int) {
        guard !saved else { return }
        saved = true
        if player.practice.isSleep, let minutes = sleepLearner.settledMinutes {
            sleepSettles = SleepLearner.saving(minutes, to: sleepSettles)
        }
        modelContext.insert(SessionRecord(
            practiceTitle: player.practice.title,
            seconds: player.totalElapsed + player.overtime,
            extraSeconds: player.overtime,
            stillShare: body_.stillShare,
            breathsPerMinute: body_.averageBreathsPerMinute,
            startHeartRate: startHeartRate,
            endHeartRate: watch.isLive ? watch.heartRate : nil,
            note: note,
            rating: rating,
            guidance: options.guidance?.rawValue ?? "",
            sound: player.layersPlayed.saved,
            lyingDown: options.lyingDown,
            pathStage: player.practice.pathStage,
            setSeconds: player.practice.totalSeconds,
            batteryStart: batteryStart,
            batteryEnd: Self.battery(),
            sleep: player.practice.isSleep,
            setupStart: startSetup.json,
            setupEnd: SessionSetup.current(
                kind: player.practice.kind, pathStage: player.practice.pathStage,
                pathMinutes: player.practice.kind == .path ? pathMinutes : nil,
                lyingDown: options.lyingDown, placement: options.placement.rawValue).json,
            tapsCounted: true,
            phoneTaps: player.phoneTaps,
            stayAwakeSent: stayAwakeSent,
            stayAwakeReached: stayAwakeReached
        ))
    }

    private func timeString(_ seconds: Double) -> String {
        let s = Int(seconds.rounded())
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}

/// Fills while breathing in, empties while breathing out.
struct BreathBar: View {
    var inhaling: Bool
    var fraction: Double

    var body: some View {
        GeometryReader { geo in
            let level = inhaling ? fraction : 1 - fraction
            ZStack(alignment: .leading) {
                Capsule().fill(Color.secondary.opacity(0.15))
                Capsule()
                    .fill(Color.accentColor.opacity(0.7))
                    .frame(width: max(12, geo.size.width * level))
                Text(inhaling ? "In" : "Out")
                    .font(.caption.weight(.semibold))
                    .frame(maxWidth: .infinity)
            }
        }
        .animation(.linear(duration: SessionPlayer.tick), value: fraction)
        .accessibilityLabel(inhaling ? "Breathe in" : "Breathe out")
    }
}

/// What the sensors are noticing, kept small so it doesn't pull attention.
struct SensorStrip: View {
    let body_: BodySensor
    let head: HeadSensor
    let watch: WatchLink
    let coachLine: String?

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 18) {
                if let still = body_.stillness {
                    metric("Still", "\(Int(still * 100))%", "figure.mind.and.body")
                }
                if let bpm = body_.breathsPerMinute {
                    metric("Breath", String(format: "%.0f/min", bpm), "lungs")
                }
                if watch.isLive, let hr = watch.heartRate {
                    metric("Heart", "\(Int(hr))", "heart")
                }
                if let drift = head.driftDegrees {
                    metric("Head", "\(Int(drift))°", "airpods")
                }
            }
            if let coachLine {
                Text(coachLine)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal)
            }
        }
        .frame(minHeight: 30)
    }

    private func metric(_ title: String, _ value: String, _ symbol: String) -> some View {
        Label {
            Text(value).monospacedDigit()
        } icon: {
            Image(systemName: symbol)
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .accessibilityLabel("\(title) \(value)")
    }
}

struct SummaryView: View {
    let practiceTitle: String
    let seconds: Double
    var extraSeconds: Double = 0
    let stillShare: Double?
    let breathsPerMinute: Double?
    let startHeartRate: Double?
    let endHeartRate: Double?
    var alreadySaved = false
    var battery: (start: Double, end: Double)?
    /// One tip for next time from your own rated sits, when there's something worth saying.
    var tip: SessionTip?
    /// A tip from what people who share do. Empty until sharing has real data behind it.
    var communityTip: String?
    var onTryTip: (SessionTip) -> Void = { _ in }
    var onTipsOff: () -> Void = {}
    let onSave: (String, Int) -> Void
    let onClose: () -> Void

    @State private var note = ""
    @State private var rating = 0
    @State private var tipTried = false
    @State private var tipsHidden = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Practice", value: practiceTitle)
                    LabeledContent("Time", value: "\(max(1, Int(seconds / 60))) min")
                    if extraSeconds >= 30 {
                        LabeledContent("Past your set time", value: "\(max(1, Int((extraSeconds / 60).rounded()))) min")
                    }
                    if let stillShare {
                        LabeledContent("Still", value: "\(Int(stillShare * 100))% of the time")
                    }
                    if let breathsPerMinute {
                        LabeledContent("Breathing", value: String(format: "%.1f breaths a minute", breathsPerMinute))
                    }
                    if let startHeartRate, let endHeartRate {
                        LabeledContent("Heart rate", value: "\(Int(startHeartRate)) → \(Int(endHeartRate))")
                    }
                    if let battery {
                        LabeledContent("Battery", value: "\(Int((battery.start * 100).rounded()))% → \(Int((battery.end * 100).rounded()))%")
                    }
                } footer: {
                    Text("These describe the body, not the meditation. A restless day still counts.")
                }
                if alreadySaved {
                    Section {
                        Text("Saved. Sleep sits stay in your history but aren't rated or used in Your patterns.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                } else {
                Section {
                    Picker("Rating", selection: $rating) {
                        Text("–").tag(0)
                        ForEach(1...5, id: \.self) { Text("\($0)").tag($0) }
                    }
                    .pickerStyle(.segmented)
                    TextField("Anything you noticed", text: $note, axis: .vertical)
                        .lineLimit(3...6)
                } header: {
                    Text("How settled did it feel?")
                } footer: {
                    Text("1 is restless, 5 is very settled. After five rated sits, Your patterns compares what went with your better sits. It all stays on this phone.")
                }
                }
                if !alreadySaved, !tipsHidden, let tip {
                    Section {
                        Text(tip.text)
                        if tipTried {
                            Label("Set for next time", systemImage: "checkmark")
                                .foregroundStyle(.secondary)
                        } else {
                            Button("Try it next time") {
                                onTryTip(tip)
                                tipTried = true
                            }
                        }
                        Button("Turn off tips", role: .destructive) {
                            onTipsOff()
                            tipsHidden = true
                        }
                        .font(.footnote)
                    } header: {
                        Text("A tip for next time")
                    } footer: {
                        Text("From your own rated sits, on this phone. It shows what you rated higher, not what caused it. You can turn tips back on at the bottom of the home screen.")
                    }
                }
                if !alreadySaved, !tipsHidden, let communityTip {
                    Section("What others do") { Text(communityTip) }
                }
            }
            .navigationTitle("Well done")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if alreadySaved {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { onClose() }
                    }
                } else {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") {
                            onSave(note, rating)
                            onClose()
                        }
                    }
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Don't save") { onClose() }
                    }
                }
            }
        }
    }
}

/// The open sit's screen: a slow ring for the set time, the time sat, and the breath when paced.
/// What Sleep shows: a soft, still glow, with no clock, countdown or progress, so nothing marks
/// where the meditation stops and sleep begins.
struct SleepFace: View {
    let player: SessionPlayer

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height) * 0.6
            Circle()
                .fill(RadialGradient(colors: [Color.accentColor.opacity(0.35), Color.accentColor.opacity(0.0)],
                                     center: .center, startRadius: 0, endRadius: side / 2))
                .frame(width: side, height: side)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .accessibilityLabel("Sleep")
    }
}

struct SitClock: View {
    let player: SessionPlayer
    let showsBeat: Bool

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height) * 0.8
            VStack(spacing: 14) {
                ZStack {
                    Circle()
                        .stroke(Color.secondary.opacity(0.15), lineWidth: 10)
                    Circle()
                        .trim(from: 0, to: player.isOvertime ? 1 : player.totalProgress)
                        .stroke(Color.accentColor.opacity(player.isOvertime ? 0.35 : 0.7),
                                style: StrokeStyle(lineWidth: 10, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(.linear(duration: SessionPlayer.tick), value: player.totalProgress)
                    VStack(spacing: 4) {
                        Text(minutes(player.totalElapsed + player.overtime))
                            .font(.system(size: 44, weight: .light).monospacedDigit())
                        Text(player.isOvertime
                             ? "\(minutes(player.overtime)) past your time"
                             : "of \(Int((player.practice.totalSeconds / 60).rounded())) min")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(width: side, height: side)
                if showsBeat {
                    Label(player.soundUsesHeadphones ? "Headphones: 6 Hz beat plays binaural" : "Speaker: 6 Hz beat in its speaker version",
                          systemImage: player.soundUsesHeadphones ? "headphones" : "speaker.wave.2")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .accessibilityElement(children: .combine)
    }

    private func minutes(_ seconds: Double) -> String {
        let s = Int(seconds)
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60)
                         : String(format: "%d:%02d", s / 60, s % 60)
    }
}
