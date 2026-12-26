import AVFoundation

/// A background sound for a session, made live by code (no recordings).
enum SoundChoice: String, CaseIterable, Codable, Identifiable {
    case none, steady, breath, slowBeat, alphaBeat
    var id: String { rawValue }

    var label: String {
        switch self {
        case .none: return "None"
        case .steady: return "Steady low noise"
        case .breath: return "Breath pacer"
        case .slowBeat: return "Slow beat (6 Hz)"
        case .alphaBeat: return "Alpha beat (10 Hz)"
        }
    }

    var note: String {
        switch self {
        case .none: return "Silence."
        case .steady: return "A soft, even sound like distant surf."
        case .breath: return "Swells as you breathe in and fades as you breathe out."
        case .slowBeat, .alphaBeat:
            return "A gentle hum with a slow pulse. In headphones it plays as binaural beats; on the speaker it switches to a version that works without them."
        }
    }

    var isBeat: Bool { self == .slowBeat || self == .alphaBeat }
}

/// Plays the session's background sound through an audio engine that stays running for the
/// whole session, even when the sound is "None", so the clock, bells and voice keep going
/// with the screen locked.
final class Soundscape {
    private let engine = AVAudioEngine()
    private let state = SynthState()
    private var source: AVAudioSourceNode?
    private var routeObserver: NSObjectProtocol?

    /// True while the beat plays as binaural beats (headphones), false on the speaker.
    var usesHeadphones: Bool { state.binaural }

    init(choice: SoundChoice, level: Double, inhale: Double = 4, exhale: Double = 6) {
        state.choice = choice
        state.targetGain = Float(max(0, min(1, level))) * 0.12
        state.inhale = inhale
        state.exhale = exhale
        state.binaural = Self.headphonesConnected()
    }

    func start() {
        guard source == nil else { return }
        let rate = engine.outputNode.outputFormat(forBus: 0).sampleRate
        let sampleRate = rate > 0 ? rate : 44_100
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2) else { return }
        state.sampleRate = sampleRate
        let state = self.state
        let node = AVAudioSourceNode(format: format) { _, _, frameCount, bufferList -> OSStatus in
            state.render(frames: Int(frameCount), into: UnsafeMutableAudioBufferListPointer(bufferList))
            return noErr
        }
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: format)
        source = node
        routeObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main
        ) { [state] _ in
            state.binaural = Soundscape.headphonesConnected()
        }
        engine.prepare()
        try? engine.start()
    }

    /// Fade the sound out (paused) or back in.
    func setPaused(_ paused: Bool) {
        state.paused = paused
        if !paused, !engine.isRunning { try? engine.start() }
    }

    func stop() {
        if let routeObserver { NotificationCenter.default.removeObserver(routeObserver) }
        routeObserver = nil
        engine.stop()
        if let source { engine.detach(source) }
        source = nil
    }

    static func headphonesConnected() -> Bool {
        let wired: Set<AVAudioSession.Port> = [.headphones, .bluetoothA2DP, .bluetoothLE, .bluetoothHFP]
        return AVAudioSession.sharedInstance().currentRoute.outputs.contains { wired.contains($0.portType) }
    }
}

/// The synthesizer's state. The audio thread reads it; the main thread only flips a few
/// flags, which is safe enough for these values and keeps the audio thread lock-free.
final class SynthState: @unchecked Sendable {
    var choice: SoundChoice = .none
    var targetGain: Float = 0.04
    var paused = false
    var binaural = false
    var inhale: Double = 4
    var exhale: Double = 6
    var sampleRate: Double = 44_100

    private var gain: Float = 0
    private var time: Double = 0
    private var brown: Float = 0
    private var pink = [Float](repeating: 0, count: 7)
    private var seed: UInt32 = 22_222

    private func noise() -> Float {
        // xorshift: cheap, allocation-free white noise in -1...1.
        seed ^= seed << 13; seed ^= seed >> 17; seed ^= seed << 5
        return Float(seed) / Float(UInt32.max) * 2 - 1
    }

    private func pinkNoise() -> Float {
        let x = noise()
        pink[0] = 0.99886 * pink[0] + x * 0.0555179
        pink[1] = 0.99332 * pink[1] + x * 0.0750759
        pink[2] = 0.96900 * pink[2] + x * 0.1538520
        pink[3] = 0.86650 * pink[3] + x * 0.3104856
        pink[4] = 0.55000 * pink[4] + x * 0.5329522
        pink[5] = -0.7616 * pink[5] - x * 0.0168980
        let y = pink[0] + pink[1] + pink[2] + pink[3] + pink[4] + pink[5] + pink[6] + x * 0.5362
        pink[6] = x * 0.115926
        return y * 0.11
    }

    func render(frames: Int, into buffers: UnsafeMutableAudioBufferListPointer) {
        guard buffers.count >= 2,
              let left = buffers[0].mData?.assumingMemoryBound(to: Float.self),
              let right = buffers[1].mData?.assumingMemoryBound(to: Float.self) else {
            for buffer in buffers { if let data = buffer.mData { memset(data, 0, Int(buffer.mDataByteSize)) } }
            return
        }
        let dt = 1 / sampleRate
        let target: Float = (paused || choice == .none) ? 0 : targetGain
        let step: Float = Float(dt) / 2 // about two seconds to fade fully in or out
        let cycle = inhale + exhale
        for i in 0..<frames {
            if gain < target { gain = min(target, gain + step * max(targetGain, 0.001)) }
            else if gain > target { gain = max(target, gain - step * max(targetGain, 0.001)) }
            var l: Float = 0
            var r: Float = 0
            if gain > 0 {
                let t = time
                switch choice {
                case .none:
                    break
                case .steady:
                    brown = 0.998 * brown + noise() * 0.02
                    l = brown * 1.6; r = l
                case .breath:
                    let phase = t.truncatingRemainder(dividingBy: cycle)
                    let env = phase < inhale
                        ? 0.5 - 0.5 * cos(.pi * phase / inhale)
                        : 0.5 + 0.5 * cos(.pi * (phase - inhale) / exhale)
                    let tone = (sin(2 * .pi * 110 * t) + 0.5 * sin(2 * .pi * 165 * t) + 0.25 * sin(2 * .pi * 220 * t)) / 1.75
                    let bed = pinkNoise() * Float(0.6 + 0.4 * env)
                    l = Float(tone * (0.15 + 0.85 * env)) * 0.5 + bed; r = l
                case .slowBeat, .alphaBeat:
                    let beat: Double = choice == .slowBeat ? 6 : 10
                    let carrier: Double = choice == .slowBeat ? 180 : 200
                    let bed = pinkNoise()
                    if binaural {
                        l = Float(sin(2 * .pi * carrier * t)) * 0.5 + bed
                        r = Float(sin(2 * .pi * (carrier + beat) * t)) * 0.5 + bed
                    } else {
                        let mono = 0.25 * (sin(2 * .pi * (carrier - beat / 2) * t) + sin(2 * .pi * (carrier + beat / 2) * t))
                        l = Float(mono) + bed; r = l
                    }
                }
            }
            left[i] = l * gain
            right[i] = r * gain
            time += dt
            // Wrap the clock once an hour so sine phases stay precise in long sessions.
            if time >= 3600 { time -= 3600 }
        }
    }
}
