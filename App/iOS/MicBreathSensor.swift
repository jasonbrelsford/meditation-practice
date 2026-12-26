import AVFoundation
import Observation

/// Listens for breath sounds with the phone's microphone. The sound is turned into a loudness
/// number 20 times a second and thrown away straight after; nothing is recorded, saved or sent.
@MainActor
@Observable
final class MicBreathSensor {
    private(set) var isListening = false
    private(set) var permissionDenied = false
    /// Breath sounds per minute (may be twice the breathing rate if in and out both make sound).
    private(set) var soundsPerMinute: Double?
    /// Recent loudness, for drawing: (time, decibels).
    private(set) var trace: [(t: Double, v: Double)] = []

    @ObservationIgnored private let engine = AVAudioEngine()
    @ObservationIgnored private var tracker = SoundBreathTracker()
    @ObservationIgnored private var lastEstimate: Double = 0
    @ObservationIgnored private let start = Date()

    var confidence: Double { tracker.confidence }

    func startListening() {
        guard !isListening else { return }
        AVAudioApplication.requestRecordPermission { granted in
            Task { @MainActor in
                if granted {
                    self.beginEngine()
                } else {
                    self.permissionDenied = true
                }
            }
        }
    }

    /// Ignore sound for a few seconds, for example while the bell rings.
    func mute(seconds: Double) {
        tracker.mute(until: now + seconds)
    }

    func stop() {
        guard isListening else { return }
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        isListening = false
    }

    private var now: Double { Date().timeIntervalSince(start) }

    private func beginEngine() {
        let audio = AVAudioSession.sharedInstance()
        // Measurement mode turns off the phone's automatic loudness adjustments.
        try? audio.setCategory(.playAndRecord, mode: .measurement, options: [.defaultToSpeaker, .mixWithOthers])
        try? audio.setActive(true)
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { return }
        let meter = LoudnessMeter(sampleRate: format.sampleRate, frameSeconds: 1 / SoundBreathTracker.rate)
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
            guard let samples = buffer.floatChannelData?[0] else { return }
            let levels = meter.add(samples, count: Int(buffer.frameLength))
            guard !levels.isEmpty else { return }
            Task { @MainActor in self?.receive(levels) }
        }
        engine.prepare()
        do {
            try engine.start()
            isListening = true
        } catch {
            input.removeTap(onBus: 0)
        }
    }

    private func receive(_ levels: [Double]) {
        let t = now
        for (i, level) in levels.enumerated() {
            let time = t - Double(levels.count - 1 - i) / SoundBreathTracker.rate
            tracker.add(level: level, at: time)
            trace.append((time, level))
        }
        trace.removeAll { t - $0.t > 30 }
        if t - lastEstimate >= 2 {
            lastEstimate = t
            soundsPerMinute = tracker.soundsPerMinute()
        }
    }
}

/// Turns raw microphone samples into one loudness reading per short frame, after removing
/// low rumble so breath hiss stands out. Runs on the audio thread and keeps no audio.
private final class LoudnessMeter: @unchecked Sendable {
    private let frameLength: Int
    private let alpha: Float
    private var previousInput: Float = 0
    private var previousOutput: Float = 0
    private var sum: Float = 0
    private var count = 0

    init(sampleRate: Double, frameSeconds: Double) {
        frameLength = max(1, Int(sampleRate * frameSeconds))
        // High-pass at about 150 Hz.
        let rc = 1 / (2 * Double.pi * 150)
        alpha = Float(rc / (rc + 1 / sampleRate))
    }

    func add(_ samples: UnsafePointer<Float>, count n: Int) -> [Double] {
        var out: [Double] = []
        for i in 0..<n {
            let x = samples[i]
            let y = alpha * (previousOutput + x - previousInput)
            previousInput = x
            previousOutput = y
            sum += y * y
            count += 1
            if count >= frameLength {
                let meanSquare = Double(sum / Float(count))
                out.append(10 * log10(meanSquare + 1e-12))
                sum = 0
                count = 0
            }
        }
        return out
    }
}
