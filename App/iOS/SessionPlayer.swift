import AVFoundation
import Observation
import UIKit

/// Runs a guided practice: moves through the steps on a clock, plays the voice and rings the bell.
@MainActor
@Observable
final class SessionPlayer {
    private(set) var practice: Practice
    var voiceOn: Bool
    var bellOn: Bool
    /// The phone's soft taps at each point and when the time is up.
    private(set) var tapsOn: Bool
    /// How many times the phone tapped in this session.
    private(set) var phoneTaps = 0

    private(set) var stepIndex = 0
    private(set) var stepElapsed: Double = 0
    private(set) var totalElapsed: Double = 0
    private(set) var isPaused = false
    private(set) var isFinished = false
    /// An open-ended practice past its set time: the person keeps sitting until they finish.
    private(set) var isOvertime = false
    /// Seconds sat past the set time.
    private(set) var overtime: Double = 0
    private(set) var hasStarted = false
    /// The point the ball is leaving, so the diagram can slide it to the new one.
    private(set) var previousFocus: FocusPoint?

    @ObservationIgnored private var timer: Timer?
    /// When the clock last moved, so long sessions keep real time even if the timer fires late
    /// (iOS can bunch up timers while the screen is locked).
    @ObservationIgnored private var lastTick: Date?
    @ObservationIgnored private let voice: VoicePlayer
    @ObservationIgnored private let soundscape: Soundscape
    @ObservationIgnored private let bell = Bell()
    @ObservationIgnored private let haptics = UIImpactFeedbackGenerator(style: .soft)
    @ObservationIgnored private var heartFollower = HeartbeatFollower()
    @ObservationIgnored private var breathFollower = BreathSwellFollower()
    /// The background sounds playing now, and how long each has played, for the sit's record.
    private(set) var layers: Set<SoundLayer>
    @ObservationIgnored private var layerSeconds: [SoundLayer: Double] = [:]
    @ObservationIgnored private var playedSeconds: Double = 0
    /// The heartbeat pulse and breath swell rates now, a minute.
    private(set) var pulseRate = HeartbeatFollower.defaultRate
    private(set) var swellRate = BreathSwellFollower.defaultRate

    static let tick: Double = 0.1

    /// True while voice commands listen, which needs the microphone open beside the sound.
    let listens: Bool
    /// Changes from voice commands: the swell's rate offset (breaths a minute) and depth.
    private(set) var swellOffset: Double = 0
    private(set) var swellDepth: Double = 0.37

    init(practice: Practice, voiceOn: Bool, bellOn: Bool, guideVoice: String? = nil,
         layers: Set<SoundLayer> = [], soundLevel: Double = 0.35, listens: Bool = false, tapsOn: Bool = true) {
        self.listens = listens
        self.tapsOn = tapsOn && !practice.isSleep
        self.practice = practice
        self.voiceOn = voiceOn
        self.bellOn = bellOn
        self.voice = VoicePlayer(voice: guideVoice)
        let pace = practice.steps.first(where: { $0.pace != nil })?.pace ?? .settling
        self.soundscape = Soundscape(layers: layers, level: soundLevel, inhale: pace.inhale, exhale: pace.exhale)
        self.layers = layers
        // Sleep has no bells. Its guide voice is a switch on the setup screen, off unless turned on.
        if practice.isSleep { self.bellOn = false }
        soundscape.setBellsOff(!self.bellOn)
    }

    /// Swap in the practice rebuilt from changed settings, without stopping: the clock, sound and
    /// sensors carry on, and the session picks up at the same moment in the new one. Nothing is
    /// announced again. Returns why it can't, or nil once it's done.
    func replacePractice(_ new: Practice) -> String? {
        guard !isFinished else { return "The session has ended." }
        guard !isOvertime else {
            return "You're already past your set time, so there's no length left to change. Keep going as long as you like."
        }
        let t = totalElapsed
        guard new.totalSeconds >= t + 60 else {
            return "That's shorter than the time you've already spent, so it can't be set now."
        }
        var start: Double = 0
        var index = new.steps.count - 1
        for (i, step) in new.steps.enumerated() {
            if t < start + step.seconds { index = i; break }
            start += step.seconds
        }
        var updated = new
        if practice.isSleep, new.isSleep {
            // Keep the sound exactly as deep as it is now, so a new length changes only what's ahead.
            updated.sleepRampStart = SleepLearner.rampStart(keeping: sleepDepth, at: t, ramp: new.sleepRampSeconds)
        }
        practice = updated
        stepIndex = index
        stepElapsed = max(0, t - start)
        return nil
    }

    /// Change the guide's voice; the next line is spoken in it.
    func setGuideVoice(_ saved: String) {
        voice.voice = VoicePlayer.resolve(saved)
    }

    /// The bells switch, from settings or the speaker button during a sit. In a sleep sit they stay off.
    func setBellsOn(_ on: Bool) {
        bellOn = on && !practice.isSleep
        soundscape.setBellsOff(!bellOn)
        if !bellOn { bell.stop() }
    }

    /// The taps switch, from setup or the settings during a session; takes effect at the next tap.
    /// Sleep never taps.
    func setTapsOn(_ on: Bool) {
        tapsOn = on && !practice.isSleep
    }

    /// How long the sound takes to fade away at the end of a sleep sit.
    static let sleepFade: Double = 180

    /// In the sleep practice: how far the sound has eased toward sleep (0 to 1), and when, in seconds
    /// from the start, the phone found you settled tonight.
    private(set) var sleepDepth: Double = 0
    private(set) var sleepSettledAt: Double?

    /// In the sleep practice the guide speaks quietly, and not at all once you've settled or the
    /// sound is well on its way toward sleep.
    static let sleepVoiceLevel: Float = 0.6
    private var sleepVoiceAllowed: Bool { sleepSettledAt == nil && sleepDepth < 0.55 }

    /// The phone found you settled: the sound finishes easing toward sleep over the next few minutes.
    func markSettled(at seconds: Double) {
        guard practice.isSleep, sleepSettledAt == nil else { return }
        sleepSettledAt = seconds
    }

    /// Start the breath swell from the wearer's own breathing, counted in their last breathing test.
    func setBreathBaseline(_ breathsPerMinute: Double?) {
        breathFollower = BreathSwellFollower(baseline: breathsPerMinute)
        swellRate = breathFollower.rate
        soundscape.follow(pulse: pulseRate, swell: swellRate)
    }

    /// Feed the latest heart and breathing readings (nil when there are none); called every second.
    func follow(heartRate: Double?, breathsPerMinute: Double?) {
        let now = Date().timeIntervalSinceReferenceDate
        heartFollower.update(heartRate: heartRate, now: now)
        breathFollower.update(breathsPerMinute: breathsPerMinute, now: now)
        // Toward sleep the heartbeat pulse settles toward 56 a minute if it was faster.
        pulseRate = heartFollower.rate + sleepDepth * (min(heartFollower.rate, 56) - heartFollower.rate)
        swellRate = max(2, min(30, breathFollower.rate + swellOffset))
        soundscape.follow(pulse: pulseRate, swell: swellRate)
    }

    /// Voice command changes. Each returns false when it's already as far as it goes.
    func nudgeSwell(by breaths: Double) -> Bool {
        let next = max(-4, min(4, swellOffset + breaths))
        guard next != swellOffset, breathFollower.rate + next >= 2 else { return false }
        swellOffset = next
        return true
    }

    func setSwellDepth(_ depth: Double) {
        swellDepth = max(0, min(0.6, depth))
        soundscape.setSwellDepth(swellDepth)
    }

    func chime(rising: Bool) {
        guard !practice.isSleep else { return }
        soundscape.chime(rising: rising)
    }

    /// The guide stops speaking: anything playing now stops.
    func hush() { voice.stop() }

    var isSpeaking: Bool { voice.isPlaying }

    /// Change the background sounds during the sit; each fades in or out over a few seconds.
    func setLayers(_ layers: Set<SoundLayer>) {
        self.layers = layers
        soundscape.setLayers(layers)
    }

    func setSoundLevel(_ level: Double) { soundscape.setLevel(level) }

    /// The sounds that played for at least half of the sit, saved like "chord+heartbeat".
    var layersPlayed: Set<SoundLayer> {
        guard playedSeconds > 0 else { return layers }
        return Set(layerSeconds.filter { $0.value >= playedSeconds / 2 }.map(\.key))
    }

    /// Whether a beat sound is playing as binaural beats (headphones) rather than on the speaker.
    var soundUsesHeadphones: Bool { soundscape.usesHeadphones }

    var step: Step { practice.steps[stepIndex] }
    var stepCount: Int { practice.steps.count }
    var stepProgress: Double { min(1, stepElapsed / max(step.seconds, 0.1)) }
    var totalProgress: Double { min(1, totalElapsed / max(practice.totalSeconds, 1)) }
    var remaining: Double { max(0, practice.totalSeconds - totalElapsed) }

    /// Where in the breath the guide is, when the step has a paced breath.
    var breath: (inhaling: Bool, fraction: Double)? {
        guard let pace = step.pace else { return nil }
        let cycle = pace.inhale + pace.exhale
        let t = stepElapsed.truncatingRemainder(dividingBy: cycle)
        if t < pace.inhale {
            return (true, t / pace.inhale)
        }
        return (false, (t - pace.inhale) / pace.exhale)
    }

    func start() {
        guard !hasStarted else { return }
        hasStarted = true
        let audio = AVAudioSession.sharedInstance()
        if listens {
            // Recording beside playback. A2DP keeps Bluetooth headphones on their good playback
            // route (the microphone is then the phone's own), and the speaker stays the speaker.
            try? audio.setCategory(.playAndRecord, mode: .default,
                                   options: [.mixWithOthers, .duckOthers, .defaultToSpeaker, .allowBluetoothA2DP])
        } else {
            try? audio.setCategory(.playback, mode: .spokenAudio, options: [.mixWithOthers, .duckOthers])
        }
        try? audio.setActive(true)
        // A sleep sit lets the screen go dark; the sound keeps playing with the phone locked.
        UIApplication.shared.isIdleTimerDisabled = !practice.isSleep
        soundscape.start()
        haptics.prepare()
        announce()
        timer = Timer.scheduledTimer(withTimeInterval: Self.tick, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.advanceClock() }
        }
    }

    func togglePause() {
        isPaused.toggle()
        // While paused the screen may turn off as usual; it stays on again once you resume.
        UIApplication.shared.isIdleTimerDisabled = !isPaused && !practice.isSleep
        if isPaused {
            voice.pause()
        } else {
            voice.resume()
        }
        soundscape.setPaused(isPaused)
    }

    func skip() {
        guard !isOvertime else { return }
        moveTo(stepIndex + 1)
    }

    /// End an open-ended sit that has gone past its set time.
    func finishOvertime() {
        guard isOvertime else { return }
        isOvertime = false
        finish()
    }

    func back() {
        guard !isOvertime else { return }
        if stepElapsed > 3 || stepIndex == 0 {
            totalElapsed -= stepElapsed
            stepElapsed = 0
            announce()
        } else {
            moveTo(stepIndex - 1)
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        voice.stop()
        bell.stop()
        soundscape.stop()
        UIApplication.shared.isIdleTimerDisabled = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    /// Play an extra line (a coaching cue) without moving the session on.
    /// It is skipped if the guide is already talking.
    func say(clip: String) {
        guard voiceOn, !practice.isSleep, !isPaused, !isFinished else { return }
        if voice.isPlaying { return }
        voice.play([clip])
    }

    private func advanceClock() {
        let now = Date()
        let dt = min(2, max(0, now.timeIntervalSince(lastTick ?? now)))
        lastTick = now
        guard hasStarted, !isPaused, !isFinished, dt > 0 else { return }
        if isOvertime {
            overtime += dt
            playedSeconds += dt
            for layer in layers { layerSeconds[layer, default: 0] += dt }
            return
        }
        stepElapsed += dt
        totalElapsed += dt
        playedSeconds += dt
        for layer in layers { layerSeconds[layer, default: 0] += dt }
        soundscape.setTimeLeft(remaining)
        if practice.isSleep {
            // After the opening, ease toward the sleep sound and hold there.
            sleepDepth = SleepLearner.depth(seconds: totalElapsed, start: practice.sleepRampStart,
                                            ramp: practice.sleepRampSeconds, settledAt: sleepSettledAt)
            soundscape.setSleepDepth(sleepDepth)
            // The guide's voice comes down with the sound, and stops if you've settled.
            voice.volume = Self.sleepVoiceLevel * Float(1 - sleepDepth)
            if !sleepVoiceAllowed, voice.isPlaying { voice.fadeOut() }
            // Fade away over the last few minutes, so the end can't wake anyone.
            soundscape.setLevelScale(min(1, remaining / Self.sleepFade))
        }
        // While a step guides the breath on screen, the swell and pacer keep in step with it.
        if let pace = step.pace {
            let cycle = pace.inhale + pace.exhale
            let phase = stepElapsed.truncatingRemainder(dividingBy: cycle) / cycle
            soundscape.lockBreath(rate: 60 / cycle, share: pace.inhale / cycle, phase: phase)
        } else {
            soundscape.unlockBreath()
        }
        if stepElapsed >= step.seconds {
            moveTo(stepIndex + 1)
        }
    }

    private func moveTo(_ index: Int) {
        guard index >= 0 else { return }
        guard index < practice.steps.count else {
            if practice.openEnded {
                beginOvertime()
            } else {
                finish()
            }
            return
        }
        previousFocus = step.focus
        // Keep the overall clock honest when skipping around.
        let before = practice.steps.prefix(index).reduce(0) { $0 + $1.seconds }
        totalElapsed = before
        stepIndex = index
        stepElapsed = 0
        announce()
    }

    /// The set time is up: ring the bell, say the closing words, and keep sitting.
    private func beginOvertime() {
        totalElapsed = practice.totalSeconds
        soundscape.holdBowls(seconds: 25)
        stepElapsed = step.seconds
        isOvertime = true
        // The end bell, unless bells are off, and a soft tap, unless taps are off.
        if bellOn { bell.ring() }
        if tapsOn {
            haptics.impactOccurred(intensity: bellOn ? 0.7 : 0.5)
            phoneTaps += 1
        }
        if voiceOn, !practice.endClips.isEmpty {
            voice.play(practice.endClips, after: 2.5)
        }
    }

    private func finish() {
        isFinished = true
        totalElapsed = practice.totalSeconds
        soundscape.setPaused(true)
        timer?.invalidate()
        timer = nil
        UIApplication.shared.isIdleTimerDisabled = false
    }

    private func announce() {
        if bellOn && step.bell {
            soundscape.holdBowls(seconds: 20)
            bell.ring()
        }
        if tapsOn, step.focus != nil, !practice.isSleep {
            haptics.impactOccurred(intensity: 0.5)
            phoneTaps += 1
        }
        guard voiceOn, !step.clips.isEmpty, !practice.isSleep || sleepVoiceAllowed else {
            voice.stop()
            return
        }
        voice.play(step.clips, after: bellOn && step.bell ? 1.2 : 0.1)
    }
}

/// Plays the guide's recorded voice clips (App/iOS/Voice/<voice>_<clip>.m4a) one after another.
///
/// A clip that isn't in the app is spoken by the phone's best voice instead, using the
/// same script line, so a session never goes silent.
@MainActor
final class VoicePlayer: NSObject {
    /// The recorded voice to use, by id. Nil means the phone's own voice.
    var voice: String?

    /// Pause between two clips of the same step.
    static let gap: TimeInterval = 0.35

    /// True from the start of a list of clips until its last clip ends.
    private(set) var isPlaying = false

    private var queue: [String] = []
    private var player: AVAudioPlayer?
    private var utterance: AVSpeechUtterance?
    private var fading = false

    /// How loud the clips play, 0 to 1.
    var volume: Float = 1 {
        didSet { if !fading { player?.volume = volume } }
    }

    /// Bring the clip playing now down to nothing over a few seconds, then stop.
    func fadeOut() {
        guard !fading else { return }
        fading = true
        if let player {
            player.setVolume(0, fadeDuration: 4)
        } else if speech.isSpeaking {
            speech.stopSpeaking(at: .word)
        }
        queue = []
        let current = generation
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(4.2))
            guard let self, current == self.generation else { return }
            self.stop()
        }
    }
    private let speech = AVSpeechSynthesizer()
    private lazy var fallbackVoice: AVSpeechSynthesisVoice? = Self.bestVoice()
    private var waitTask: Task<Void, Never>?
    private var isWaiting = false
    private var isPaused = false
    private var generation = 0

    init(voice: String?) {
        self.voice = voice
        super.init()
        speech.delegate = self
    }

    static func recordingURL(voice: String, clip: String) -> URL? {
        if let url = Bundle.main.url(forResource: "\(voice)_\(clip)", withExtension: "m4a") { return url }
        // A voice missing a point's traditional name says its plain name instead ("Crown."),
        // so a small gap never brings in the phone's voice.
        if clip.hasPrefix("name_") {
            return Bundle.main.url(forResource: "\(voice)_plain_\(clip.dropFirst(5))", withExtension: "m4a")
        }
        return nil
    }

    /// The recorded voices whose every line is in the app, in picker order.
    static let installedVoices: [RecordedVoice] = VoiceLines.voices.filter { v in
        VoiceLines.text.keys.allSatisfy { recordingURL(voice: v.id, clip: $0) != nil }
    }

    /// The voice to use for a saved choice: the saved voice if it's in the app,
    /// "phone" for the phone's voice, otherwise the first recorded voice.
    static func resolve(_ saved: String) -> String? {
        if saved == GuideVoice.phone { return nil }
        if installedVoices.contains(where: { $0.id == saved }), Plus.allows(voice: saved) { return saved }
        // Without Orbit Plus, a voice that needs it falls back to the first free one (Pandora).
        return installedVoices.first { Plus.allows(voice: $0.id) }?.id ?? installedVoices.first?.id
    }

    func play(_ clips: [String], after delay: TimeInterval = 0.1) {
        stop()
        guard !clips.isEmpty else { return }
        queue = clips
        isPlaying = true
        wait(delay)
    }

    func pause() {
        isPaused = true
        player?.pause()
        if speech.isSpeaking { speech.pauseSpeaking(at: .word) }
    }

    func resume() {
        guard isPaused else { return }
        isPaused = false
        if let player {
            player.play()
        } else if speech.isPaused {
            speech.continueSpeaking()
        } else if isWaiting && waitTask == nil {
            isWaiting = false
            next()
        }
    }

    func stop() {
        generation += 1
        fading = false
        waitTask?.cancel()
        waitTask = nil
        isWaiting = false
        isPaused = false
        queue = []
        player?.stop()
        player = nil
        utterance = nil
        if speech.isSpeaking || speech.isPaused { speech.stopSpeaking(at: .immediate) }
        isPlaying = false
    }

    private func wait(_ seconds: TimeInterval) {
        let current = generation
        isWaiting = true
        waitTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard let self, current == self.generation, !Task.isCancelled else { return }
            self.waitTask = nil
            // While paused, resume() picks up from here.
            guard !self.isPaused else { return }
            self.isWaiting = false
            self.next()
        }
    }

    private func next() {
        guard !queue.isEmpty else {
            isPlaying = false
            return
        }
        let clip = queue.removeFirst()
        if let voice, let url = Self.recordingURL(voice: voice, clip: clip),
           let clipPlayer = try? AVAudioPlayer(contentsOf: url) {
            clipPlayer.delegate = self
            clipPlayer.volume = volume
            player = clipPlayer
            clipPlayer.play()
        } else if let text = VoiceLines.text[clip] {
            let line = AVSpeechUtterance(string: text)
            line.voice = fallbackVoice
            line.rate = 0.43
            line.pitchMultiplier = 0.92
            line.volume = volume
            utterance = line
            speech.speak(line)
        } else {
            finishedClip()
        }
    }

    private func finishedClip() {
        player = nil
        utterance = nil
        if queue.isEmpty {
            isPlaying = false
        } else {
            wait(Self.gap)
        }
    }

    private static func bestVoice() -> AVSpeechSynthesisVoice? {
        let english = AVSpeechSynthesisVoice.speechVoices().filter { $0.language.hasPrefix("en") }
        if let premium = english.first(where: { $0.quality == .premium }) { return premium }
        if let enhanced = english.first(where: { $0.quality == .enhanced }) { return enhanced }
        return AVSpeechSynthesisVoice(language: "en-US")
    }
}

extension VoicePlayer: AVAudioPlayerDelegate, AVSpeechSynthesizerDelegate {
    nonisolated func audioPlayerDidFinishPlaying(_ finished: AVAudioPlayer, successfully flag: Bool) {
        let id = ObjectIdentifier(finished)
        Task { @MainActor in
            guard let player = self.player, ObjectIdentifier(player) == id else { return }
            self.finishedClip()
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish finished: AVSpeechUtterance) {
        let id = ObjectIdentifier(finished)
        Task { @MainActor in
            guard let utterance = self.utterance, ObjectIdentifier(utterance) == id else { return }
            self.finishedClip()
        }
    }
}

/// A soft, synthesized singing-bowl tone, so the bell needs no recording.
final class Bell {
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private var buffer: AVAudioPCMBuffer?

    init() {
        let rate = 44_100.0
        guard let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1) else { return }
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: format)
        let frames = AVAudioFrameCount(rate * 5)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames),
              let channel = buffer.floatChannelData?[0] else { return }
        buffer.frameLength = frames
        let base = 432.0
        for i in 0..<Int(frames) {
            let t = Double(i) / rate
            let attack = min(1, t * 150)
            let tone = 0.55 * sin(2 * .pi * base * t) * exp(-t * 0.9)
                + 0.25 * sin(2 * .pi * base * 2.71 * t) * exp(-t * 1.8)
                + 0.12 * sin(2 * .pi * base * 5.2 * t) * exp(-t * 3.5)
            channel[i] = Float(tone * attack * 0.3)
        }
        self.buffer = buffer
    }

    func ring() {
        guard let buffer else { return }
        if !engine.isRunning {
            do { try engine.start() } catch { return }
        }
        player.scheduleBuffer(buffer, at: nil, options: .interrupts, completionHandler: nil)
        if !player.isPlaying { player.play() }
    }

    func stop() {
        player.stop()
        engine.stop()
    }
}
