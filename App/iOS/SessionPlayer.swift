import AVFoundation
import Observation
import UIKit

/// Runs a guided practice: moves through the steps on a clock, speaks the cues and rings the bell.
@MainActor
@Observable
final class SessionPlayer {
    let practice: Practice
    var voiceOn: Bool
    var bellOn: Bool

    private(set) var stepIndex = 0
    private(set) var stepElapsed: Double = 0
    private(set) var totalElapsed: Double = 0
    private(set) var isPaused = false
    private(set) var isFinished = false
    private(set) var hasStarted = false
    /// The point the ball is leaving, so the diagram can slide it to the new one.
    private(set) var previousFocus: FocusPoint?

    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private let speech = AVSpeechSynthesizer()
    @ObservationIgnored private let bell = Bell()
    @ObservationIgnored private let haptics = UIImpactFeedbackGenerator(style: .soft)
    @ObservationIgnored private lazy var voice: AVSpeechSynthesisVoice? = Self.bestVoice()

    static let tick: Double = 0.1

    init(practice: Practice, voiceOn: Bool, bellOn: Bool) {
        self.practice = practice
        self.voiceOn = voiceOn
        self.bellOn = bellOn
    }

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
        try? audio.setCategory(.playback, mode: .spokenAudio, options: [.mixWithOthers, .duckOthers])
        try? audio.setActive(true)
        UIApplication.shared.isIdleTimerDisabled = true
        haptics.prepare()
        announce()
        timer = Timer.scheduledTimer(withTimeInterval: Self.tick, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.advanceClock() }
        }
    }

    func togglePause() {
        isPaused.toggle()
        if isPaused {
            speech.pauseSpeaking(at: .word)
        } else {
            speech.continueSpeaking()
        }
    }

    func skip() {
        moveTo(stepIndex + 1)
    }

    func back() {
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
        speech.stopSpeaking(at: .immediate)
        bell.stop()
        UIApplication.shared.isIdleTimerDisabled = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    /// Speak an extra line (a coaching cue) without moving the session on.
    func say(_ text: String) {
        guard voiceOn, !isPaused, !isFinished else { return }
        if speech.isSpeaking { return }
        speak(text)
    }

    private func advanceClock() {
        guard hasStarted, !isPaused, !isFinished else { return }
        stepElapsed += Self.tick
        totalElapsed += Self.tick
        if stepElapsed >= step.seconds {
            moveTo(stepIndex + 1)
        }
    }

    private func moveTo(_ index: Int) {
        guard index >= 0 else { return }
        guard index < practice.steps.count else {
            finish()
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

    private func finish() {
        isFinished = true
        totalElapsed = practice.totalSeconds
        timer?.invalidate()
        timer = nil
        UIApplication.shared.isIdleTimerDisabled = false
    }

    private func announce() {
        if bellOn && step.bell {
            bell.ring()
        }
        if step.focus != nil {
            haptics.impactOccurred(intensity: 0.5)
        }
        guard voiceOn, !step.cue.isEmpty else { return }
        speech.stopSpeaking(at: .word)
        speak(step.cue)
    }

    private func speak(_ text: String) {
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = voice
        utterance.rate = 0.43
        utterance.pitchMultiplier = 0.92
        utterance.preUtteranceDelay = bellOn && step.bell ? 1.2 : 0.1
        speech.speak(utterance)
    }

    private static func bestVoice() -> AVSpeechSynthesisVoice? {
        let english = AVSpeechSynthesisVoice.speechVoices().filter { $0.language.hasPrefix("en") }
        if let premium = english.first(where: { $0.quality == .premium }) { return premium }
        if let enhanced = english.first(where: { $0.quality == .enhanced }) { return enhanced }
        return AVSpeechSynthesisVoice(language: "en-US")
    }
}

/// A soft, synthesized singing-bowl tone, so the app ships no recorded audio.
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
