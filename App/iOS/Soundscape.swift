import AVFoundation

/// One layer of the background sound. Each can be turned on or off on its own, and they mix together.
enum SoundLayer: String, CaseIterable, Codable, Identifiable {
    case chord, heartbeat, swell, beat, waves, rain, drops, bowls, wind, hum, breath
    var id: String { rawValue }

    var label: String {
        switch self {
        case .chord: return "Chord"
        case .heartbeat: return "Heartbeat pulse in the chord"
        case .swell: return "Breath swell"
        case .beat: return "6 Hz beat (headphones or speaker)"
        case .waves: return "Waves"
        case .rain: return "Light rain"
        case .drops: return "Drops in a bucket"
        case .bowls: return "Distant bowls"
        case .wind: return "Wind"
        case .hum: return "Low hum"
        case .breath: return "Breath pacer"
        }
    }

    var note: String {
        switch self {
        case .chord: return "A soft, warm chord of four notes that swell slowly."
        case .heartbeat: return "The chord's notes are tuned a hair apart, so it pulses gently, about 72 times a minute. With your Apple Watch on, it settles slowly a little below your own heart rate, never above 72. Off, the chord holds steady. With the chord off, it plays as a soft, low pulse of its own."
        case .swell: return "The chord grows a little louder and softer at a slow breathing pace, 6 times a minute to start. When Orbit can follow your breathing, it starts a bit slower than you breathe and eases toward 6. It never runs faster than you breathe. With the chord off, it swells the other steady sounds instead."
        case .beat: return "A very quiet tone far underneath, pulsing six times a second: binaural in headphones, a version for speakers without them. Not the heartbeat pulse."
        case .waves: return "Slow waves about every ten seconds."
        case .rain: return "Very light rain, heard from outdoors."
        case .drops: return "A single drop landing in a bucket every 13 to 20 seconds."
        case .bowls: return "A faint singing bowl every half minute or so, kept away from the app's bells."
        case .wind: return "Soft wind that rises and falls."
        case .hum: return "A low, steady hum under everything."
        case .breath: return "A soft tone that swells as you breathe in and fades as you breathe out."
        }
    }

    /// The layers a new or updated app starts with: the chord with its heartbeat pulse, and the quiet beat under it.
    static let defaults: Set<SoundLayer> = [.chord, .heartbeat, .swell, .beat]

    /// Every layer can play on its own (the heartbeat and swell have their own sound without the chord).
    var needsChord: Bool { false }
}

extension Set where Element == SoundLayer {
    /// Saved form, like "chord+heartbeat+beat", in a fixed order.
    var saved: String { SoundLayer.allCases.filter(contains).map(\.rawValue).joined(separator: "+") }

    init(saved: String) {
        self = Set(saved.split(separator: "+").compactMap { SoundLayer(rawValue: String($0)) })
    }
}

/// Plays the session's background sound through an audio engine that stays running for the
/// whole session, even with every layer off, so the clock, bells and voice keep going
/// with the screen locked.
final class Soundscape {
    private let engine = AVAudioEngine()
    private let state = SynthState()
    private var source: AVAudioSourceNode?
    private var routeObserver: NSObjectProtocol?

    /// True while the beat plays as binaural beats (headphones), false on the speaker.
    var usesHeadphones: Bool { state.binaural }

    init(layers: Set<SoundLayer>, level: Double, inhale: Double = 4, exhale: Double = 6) {
        state.layers = layers
        baseLevel = max(0, min(1, level))
        state.targetGain = Float(baseLevel) * 2.5
        state.inhale = inhale
        state.exhale = exhale
        state.binaural = Self.headphonesConnected()
    }

    func start() {
        guard source == nil else { return }
        let rate = engine.outputNode.outputFormat(forBus: 0).sampleRate
        let sampleRate = rate > 0 ? rate : 44_100
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2) else { return }
        state.configure(sampleRate: sampleRate)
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

    /// Called every tick: no bowl in the half minute before the end bell, so the two can't be confused.
    /// The heartbeat pulse and breath swell rates, a minute, from the followers.
    func follow(pulse: Double, swell: Double) {
        state.pulseRate = pulse
        state.swellRate = swell
    }

    /// While a step guides the breath on screen, the swell and pacer keep in step with it:
    /// `phase` is where in the breath the guide is now, from 0 to 1, breathing in for the first `share`.
    func lockBreath(rate: Double, share: Double, phase: Double) {
        state.lockRate = rate
        state.lockShare = share
        state.lockPhase = phase
        state.locked = true
    }

    func unlockBreath() { state.locked = false }

    /// Change the sounds while playing: each one fades in or out over about three seconds.
    func setLayers(_ layers: Set<SoundLayer>) { state.layers = layers }

    func setLevel(_ level: Double) {
        baseLevel = max(0, min(1, level))
        state.targetGain = Float(baseLevel * levelScale) * 2.5
    }

    private var baseLevel: Double = 0.35
    private var levelScale: Double = 1

    /// Turns everything down by `scale` (0 to 1) on top of the chosen level, for a slow fade at the end.
    func setLevelScale(_ scale: Double) {
        levelScale = max(0, min(1, scale))
        state.targetGain = Float(baseLevel * levelScale) * 2.5
    }

    /// With bells off, the distant bowls stay silent even if their switch is on.
    func setBellsOff(_ off: Bool) { state.bellsOff = off }

    /// How much the breath swell takes off at the bottom of the breath, 0 to 0.6 (0.37 is about 4 dB).
    func setSwellDepth(_ depth: Double) { state.swellDepth = Float(max(0, min(0.6, depth))) }

    /// How far toward the sleep sound to be, 0 (the usual sound) to 1. The synth glides there over
    /// half a minute or more, so no change is ever sudden. Deeper in: the beat slows from 6 to 3 a second
    /// at half its level, the breath pacer and drops fade away, the chord loses its upper notes, the swell softens, everything comes down
    /// about 6 dB, and a soft, steady, low rumble comes up underneath to cover sudden noises in the room.
    func setSleepDepth(_ depth: Double) { state.sleepDepthTarget = Float(max(0, min(1, depth))) }

    /// How loud the deep sleep pulses are, 0 (silent) to 1. Soft swells of low pink noise, 0.8 a second,
    /// in groups of about 10 seconds on and 5 off. The synth glides to a new level over half a minute
    /// or more, so they never start or stop all at once.
    func setPulses(_ level: Double) { state.pulsesTarget = Float(max(0, min(1, level))) }

    /// A soft two-note tone to say a voice command was heard: rising for yes, falling for undo.
    func chime(rising: Bool) { state.chimeRising = rising; state.chimeRequests &+= 1 }

    func setTimeLeft(_ secondsLeft: Double) {
        if secondsLeft > 0 && secondsLeft < 30 { state.holdBowls(seconds: 2) }
    }

    /// Keep bowls quiet for a while, for example around the app's own bell.
    func holdBowls(seconds: Double) { state.holdBowls(seconds: seconds) }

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

/// A value that drifts slowly and smoothly between two limits, picking a new target every so often.
struct Wander {
    let low: Float
    let high: Float
    let every: Double
    private var from: Float
    private var to: Float
    private var t: Double = 0

    init(_ low: Float, _ high: Float, every: Double, seed: inout UInt32) {
        self.low = low; self.high = high; self.every = every
        from = Wander.pick(low, high, &seed)
        to = Wander.pick(low, high, &seed)
    }

    static func pick(_ low: Float, _ high: Float, _ seed: inout UInt32) -> Float {
        seed ^= seed << 13; seed ^= seed >> 17; seed ^= seed << 5
        return low + (high - low) * Float(seed) / Float(UInt32.max)
    }

    mutating func next(_ dt: Double, _ seed: inout UInt32) -> Float {
        t += dt / every
        if t >= 1 {
            t -= 1
            from = to
            to = Wander.pick(low, high, &seed)
        }
        let f = Float(0.5 - 0.5 * cos(Double.pi * t))
        return from + (to - from) * f
    }
}

/// The synthesizer's state. The audio thread reads it; the main thread only flips a few
/// flags, which is safe enough for these values and keeps the audio thread lock-free.
final class SynthState: @unchecked Sendable {
    /// Which layers are on, as bits (one word, so the main thread can change it while the audio plays).
    var mask: UInt32 = SynthState.mask(SoundLayer.defaults)
    var layers: Set<SoundLayer> {
        get { Set(SoundLayer.allCases.enumerated().filter { mask & (1 << $0.offset) != 0 }.map(\.element)) }
        set { mask = Self.mask(newValue) }
    }
    static func mask(_ layers: Set<SoundLayer>) -> UInt32 {
        SoundLayer.allCases.enumerated().reduce(0) { layers.contains($1.element) ? $0 | (1 << $1.offset) : $0 }
    }
    private static func bit(_ layer: SoundLayer) -> Int { SoundLayer.allCases.firstIndex(of: layer)! }
    private static let iChord = bit(.chord), iHeart = bit(.heartbeat), iSwell = bit(.swell), iBeat = bit(.beat)
    private static let iWaves = bit(.waves), iRain = bit(.rain), iDrops = bit(.drops), iBowls = bit(.bowls)
    private static let iWind = bit(.wind), iHum = bit(.hum), iBreath = bit(.breath)
    /// How far each layer has faded in, 0 to 1. Each fades over about three seconds when switched.
    private var fade = [Float](repeating: 0, count: SoundLayer.allCases.count)
    private var want = [Float](repeating: 0, count: SoundLayer.allCases.count)
    private var heartPhase: Double = 0
    var targetGain: Float = 0.9
    var paused = false
    var binaural = false
    var inhale: Double = 4
    var exhale: Double = 6
    /// Heartbeat pulses a minute (the chord's partials sit pulse/120 Hz either side of each note).
    var pulseRate: Double = 72
    /// Breath swells a minute.
    var swellRate: Double = 6
    // A guided breath on screen, which the swell follows when set.
    var locked = false
    var lockRate: Double = 6
    var lockShare: Double = 0.4
    var lockPhase: Double = 0

    var swellDepth: Float = 0.37
    var bellsOff = false
    var sleepDepthTarget: Float = 0
    private var sleepDepth: Float = 0
    private var bedLow: [Float] = [0, 0]
    private var bedPower: Float = 0.1
    var pulsesTarget: Float = 0
    private var pulsesLevel: Float = 0
    private var pulseClock: Double = 0
    private var pulsePink = [Float](repeating: 0, count: 7)
    private var pulseLow: Float = 0
    private var pulsePower: Float = 0.01
    var chimeRequests: UInt32 = 0
    var chimeRising = true
    private var chimesPlayed: UInt32 = 0
    private var chimeAge: Double = 1

    private var breathPhase: Double = 0
    private var detune: Double = 0.6

    private var sampleRate: Double = 44_100
    private var dt: Double = 1 / 44_100
    private var gain: Float = 0
    private var time: Double = 0
    private var seed: UInt32 = 22_222

    // Which layers are on, read once per buffer.
    private var dropsOn = false

    // Noise state, per channel.
    private var brown: [Float] = [0, 0]
    private var pink: [[Float]] = [[Float](repeating: 0, count: 7), [Float](repeating: 0, count: 7)]
    private var waveLow1: [Float] = [0, 0]
    private var waveLow2: [Float] = [0, 0]
    private var rainHigh: [Float] = [0, 0]
    private var rainLow1: [Float] = [0, 0]
    private var rainLow2: [Float] = [0, 0]
    private var windLow1: [Float] = [0, 0]
    private var windLow2: [Float] = [0, 0]
    private var windHigh1: [Float] = [0, 0]
    private var windHigh2: [Float] = [0, 0]

    // Slow movement.
    private var wavePhase: [Double] = [0, 0.04]
    private var wavePeriod: Wander
    private var gust: Wander
    private var cutoff: Wander
    private var rainSwell: Wander

    // Chord: four notes, each with two partials. With the heartbeat on they are tuned
    // 1.2 Hz apart, so the chord pulses about 72 times a minute; off, they match and it holds steady.
    private let chordNotes: [Double] = [110, 164.8, 220, 277.2]
    private var chordPhases = [Double](repeating: 0, count: 8)
    private let humNotes: [Double] = [55, 82.4, 110]
    private var humPhases = [Double](repeating: 0, count: 3)

    // Each layer held at a fixed loudness, measured over about 20 seconds.
    private var chordPower: Float = 1e-4
    private var humPower: Float = 1e-4
    private var wavePower: Float = 1e-4
    private var rainPower: Float = 1e-4
    private var windPower: Float = 1e-4

    // Bowl strikes.
    private struct Voice { var freq: Double; var phase: Double; var amp: Float; var decay: Float; var pan: Float }
    private var bowlPartials: [Voice] = []
    private var nextBowl: Double = 20
    private var bowlAge: Double = 0
    private var bowlHoldUntil: Double = 0

    // A drop landing in a bucket of water.
    private var nextDrop: Double = .infinity
    private var lastDrop: Double = -.infinity
    private var dropAge: Double = 1
    private var dropBase: Double = 800
    private var dropAmp: Float = 0
    private var dropPhase: Double = 0
    private var dropBodyPhase: (Double, Double) = (0, 0)

    private var beatPhase: (Double, Double) = (0, 0)

    init() {
        var s: UInt32 = 1_234_567
        wavePeriod = Wander(8, 12, every: 30, seed: &s)
        gust = Wander(0.35, 1, every: 12, seed: &s)
        cutoff = Wander(0, 1, every: 9, seed: &s)
        rainSwell = Wander(0.75, 1, every: 20, seed: &s)
        seed = s
        bowlPartials.reserveCapacity(4)
    }

    func configure(sampleRate: Double) {
        // Layers on at the start come in with the master fade, not on top of it.
        for k in fade.indices { fade[k] = mask & (1 << k) != 0 ? 1 : 0 }
        self.sampleRate = sampleRate
        dt = 1 / sampleRate
        for i in chordPhases.indices { chordPhases[i] = Double(random()) * .pi * 2 }
        for i in humPhases.indices { humPhases[i] = Double(random()) * .pi * 2 }
    }

    func holdBowls(seconds: Double) {
        bowlHoldUntil = max(bowlHoldUntil, time + seconds)
        if nextBowl < bowlHoldUntil { nextBowl = bowlHoldUntil + 5 }
    }

    // MARK: - Building blocks

    private func random() -> Float {
        seed ^= seed << 13; seed ^= seed >> 17; seed ^= seed << 5
        return Float(seed) / Float(UInt32.max)
    }

    private func white() -> Float { random() * 2 - 1 }

    private func pinkNoise(_ c: Int) -> Float {
        let x = white()
        pink[c][0] = 0.99886 * pink[c][0] + x * 0.0555179
        pink[c][1] = 0.99332 * pink[c][1] + x * 0.0750759
        pink[c][2] = 0.96900 * pink[c][2] + x * 0.1538520
        pink[c][3] = 0.86650 * pink[c][3] + x * 0.3104856
        pink[c][4] = 0.55000 * pink[c][4] + x * 0.5329522
        pink[c][5] = -0.7616 * pink[c][5] - x * 0.0168980
        let y = pink[c][0] + pink[c][1] + pink[c][2] + pink[c][3] + pink[c][4] + pink[c][5] + pink[c][6] + x * 0.5362
        pink[c][6] = x * 0.115926
        return y * 0.11
    }

    private func brownNoise(_ c: Int) -> Float {
        brown[c] = 0.998 * brown[c] + white() * 0.02
        return brown[c]
    }

    /// One-pole low-pass coefficient for a cutoff in Hz.
    private func coefficient(_ hz: Double) -> Float { Float(1 - exp(-2 * .pi * hz / sampleRate)) }

    // MARK: - Layers

    private func wave(_ c: Int) -> Float {
        let x = brownNoise(c) * 0.8 + pinkNoise(c)
        let k = coefficient(1800)
        waveLow1[c] += k * (x - waveLow1[c]); waveLow2[c] += k * (waveLow1[c] - waveLow2[c])
        let p = wavePhase[c].truncatingRemainder(dividingBy: 1)
        let swell = Float(pow(0.5 - 0.5 * cos(2 * .pi * p), 1.6))
        return waveLow2[c] * (0.25 + 0.75 * swell)
    }

    private func rain(_ c: Int) -> Float {
        let x = pinkNoise(c)
        rainHigh[c] += coefficient(300) * (x - rainHigh[c])
        let band = x - rainHigh[c]
        let k = coefficient(2500)
        rainLow1[c] += k * (band - rainLow1[c]); rainLow2[c] += k * (rainLow1[c] - rainLow2[c])
        return rainLow2[c]
    }

    private func wind(_ c: Int, gust: Float, cutoff: Float) -> Float {
        let x = pinkNoise(c)
        let kLow = coefficient(500), kHigh = coefficient(1400)
        windLow1[c] += kLow * (x - windLow1[c]); windLow2[c] += kLow * (windLow1[c] - windLow2[c])
        windHigh1[c] += kHigh * (x - windHigh1[c]); windHigh2[c] += kHigh * (windHigh1[c] - windHigh2[c])
        return (windLow2[c] + (windHigh2[c] - windLow2[c]) * cutoff) * gust
    }

    /// The chord, with its partials `detune` Hz either side of each note (0 holds it steady).
    private func chord(detune: Double, upper: Double = 1) -> (Float, Float) {
        var l: Double = 0, r: Double = 0
        for (k, f) in chordNotes.enumerated() {
            // The two upper notes (`upper` 0 to 1) thin away toward sleep, leaving the warm low ones.
            let swell = (0.55 + 0.45 * sin(2 * .pi * time / (23 + 7 * Double(k)) + Double(k))) * (k >= 2 ? upper : 1)
            for j in 0..<2 {
                let i = k * 2 + j
                chordPhases[i] += 2 * .pi * (f + (j == 0 ? -detune : detune)) * dt
                if chordPhases[i] > 2 * .pi { chordPhases[i] -= 2 * .pi }
                let ph = chordPhases[i]
                let s = (sin(ph) + 0.18 * sin(2 * ph)) * swell
                if j == 0 { l += s * 0.65; r += s * 0.35 } else { l += s * 0.35; r += s * 0.65 }
            }
        }
        return (Float(l / 4), Float(r / 4))
    }

    private func hum() -> Float {
        var s: Double = 0
        for (k, f) in humNotes.enumerated() {
            humPhases[k] += 2 * .pi * f * dt
            if humPhases[k] > 2 * .pi { humPhases[k] -= 2 * .pi }
            s += sin(humPhases[k]) / Double(k + 1)
        }
        return Float(s * (0.85 + 0.15 * sin(2 * .pi * time / 31)))
    }

    private func bowl() -> (Float, Float) {
        if time >= nextBowl && time >= bowlHoldUntil {
            // Never let a bowl and a drop land together.
            if dropsOn && (abs(nextDrop - time) < 3 || time - lastDrop < 3) {
                nextBowl = time + 3.5
            } else {
                let bases: [Double] = [220, 277.2, 329.6]
                let base = bases[min(2, Int(random() * 3))]
                let pan = 0.3 + 0.4 * random()
                bowlPartials = [
                    Voice(freq: base, phase: 0, amp: 0.03, decay: Float(exp(-0.35 * dt)), pan: pan),
                    Voice(freq: base * 2.76, phase: 0, amp: 0.009, decay: Float(exp(-0.8 * dt)), pan: pan),
                ]
                nextBowl = time + 30 + 20 * Double(random())
                bowlAge = 0
            }
        }
        // A bowl swells in over 0.4 s rather than striking, so it never sounds like the app's bell.
        bowlAge += dt
        let swellIn = Float(min(1, bowlAge / 0.4))
        var l: Float = 0, r: Float = 0
        for i in bowlPartials.indices {
            bowlPartials[i].phase += 2 * .pi * bowlPartials[i].freq * dt
            let s = Float(sin(bowlPartials[i].phase)) * bowlPartials[i].amp * swellIn
            l += s * (1 - bowlPartials[i].pan); r += s * bowlPartials[i].pan
            bowlPartials[i].amp *= bowlPartials[i].decay
        }
        bowlPartials.removeAll { $0.amp < 0.00005 }
        return (l, r)
    }

    /// A drop landing in a bucket of water: a soft rising plink with a hollow body.
    private func bucketDrop() -> (Float, Float) {
        if nextDrop == .infinity { nextDrop = time + 8 + 6 * Double(random()) }
        if time >= nextDrop {
            dropAge = 0
            dropBase = 700 + 250 * Double(random())
            dropAmp = 0.035 + 0.02 * random()
            dropPhase = 0
            dropBodyPhase = (0, 0)
            lastDrop = time
            nextDrop = time + 13 + 7 * Double(random())
        }
        guard dropAge < 0.6 else { return (0, 0) }
        let t = dropAge
        dropAge += dt
        let freq = dropBase * (1 + 0.45 * (1 - exp(-t / 0.012)))
        dropPhase += 2 * .pi * freq * dt
        dropBodyPhase.0 += 2 * .pi * dropBase * 0.42 * dt
        dropBodyPhase.1 += 2 * .pi * dropBase * 1.27 * dt
        let plink = sin(dropPhase) * exp(-t / 0.05)
        let body = 0.35 * sin(dropBodyPhase.0) * exp(-t / 0.22) + 0.2 * sin(dropBodyPhase.1) * exp(-t / 0.12)
        let attack = 1 - exp(-t / 0.002)
        let s = Float((plink + body) * attack) * dropAmp
        // One bucket, in one place: a little to the right.
        return (s * 0.4, s * 0.6)
    }

    /// The beat, `beat` Hz: 6 normally, gliding down to 3 toward sleep.
    private func beatSample(beat: Double = 6) -> (Float, Float) {
        let carrier = 180.0
        // About 12 dB under the chord: there if you listen for it, not otherwise.
        let amplitude: Float = 0.0071
        if binaural {
            beatPhase.0 += 2 * .pi * carrier * dt
            beatPhase.1 += 2 * .pi * (carrier + beat) * dt
        } else {
            // On a speaker both ears hear the same, so two close tones make the beat in the air.
            beatPhase.0 += 2 * .pi * (carrier - beat / 2) * dt
            beatPhase.1 += 2 * .pi * (carrier + beat / 2) * dt
        }
        if beatPhase.0 > 2 * .pi { beatPhase.0 -= 2 * .pi }
        if beatPhase.1 > 2 * .pi { beatPhase.1 -= 2 * .pi }
        if binaural {
            return (Float(sin(beatPhase.0)) * amplitude, Float(sin(beatPhase.1)) * amplitude)
        }
        let s = Float(sin(beatPhase.0) + sin(beatPhase.1)) * amplitude * 0.5
        return (s, s)
    }

    /// How far into the breath, 0 at empty, 1 at full: up over the in-breath share, down over the rest.
    private func breathEnvelope(share: Double) -> Double {
        let p = breathPhase
        return p < share
            ? 0.5 - 0.5 * cos(.pi * p / share)
            : 0.5 + 0.5 * cos(.pi * (p - share) / (1 - share))
    }

    private func breathPacer(share: Double) -> Float {
        let env = breathEnvelope(share: share)
        let tone = (sin(2 * .pi * 110 * time) + 0.4 * sin(2 * .pi * 165 * time)) / 1.4
        return Float(tone * env) * 0.03
    }

    /// One deep sleep pulse sample: pink noise, softened above about 1 kHz, shaped into slow swells.
    /// Each swell rises and falls over half a second, one every 1.25 seconds (0.8 a second), in groups
    /// of 10 seconds with 5 quiet seconds between, and each group eases in and out over a second.
    private func pulse() -> Float {
        let x = white()
        pulsePink[0] = 0.99886 * pulsePink[0] + x * 0.0555179
        pulsePink[1] = 0.99332 * pulsePink[1] + x * 0.0750759
        pulsePink[2] = 0.96900 * pulsePink[2] + x * 0.1538520
        pulsePink[3] = 0.86650 * pulsePink[3] + x * 0.3104856
        pulsePink[4] = 0.55000 * pulsePink[4] + x * 0.5329522
        pulsePink[5] = -0.7616 * pulsePink[5] - x * 0.0168980
        let y = pulsePink[0] + pulsePink[1] + pulsePink[2] + pulsePink[3] + pulsePink[4] + pulsePink[5]
            + pulsePink[6] + x * 0.5362
        pulsePink[6] = x * 0.115926
        pulseLow += coefficient(1000) * (y - pulseLow)
        pulsePower += Float(dt / 20) * (pulseLow * pulseLow - pulsePower)
        let noise = pulseLow / max(pulsePower, 1e-8).squareRoot()
        pulseClock += dt
        if pulseClock >= 15 { pulseClock -= 15 }
        let group = min(1, max(0, min(pulseClock, 10 - pulseClock)))
        let groupGate = 0.5 - 0.5 * cos(.pi * group)
        let p = pulseClock.truncatingRemainder(dividingBy: 1.25)
        let swell = p < 0.5 ? pow(sin(.pi * p / 0.5), 2) : 0
        return noise * Float(swell * groupGate)
    }

    /// The sleep bed: brown noise, low-passed to a soft rumble, the same in both ears.
    private func sleepBed(_ c: Int) -> Float {
        let x = brownNoise(c)
        bedLow[c] += coefficient(300) * (x - bedLow[c])
        return bedLow[c]
    }

    /// The heartbeat on its own, for when the chord is off: a soft, low, warm swell once a beat.
    private func heartbeatAlone() -> Float {
        heartPhase += dt * pulseRate / 60
        if heartPhase >= 1 { heartPhase -= 1 }
        guard heartPhase < 0.45 else { return 0 }
        let e = sin(.pi * heartPhase / 0.45)
        let tone = sin(2 * .pi * 98 * time) + 0.5 * sin(2 * .pi * 196 * time) + 0.25 * sin(2 * .pi * 294 * time)
        // About as loud as the low hum: 0.036 brings the average level to about 0.012.
        return Float(tone * e * e) * 0.036
    }

    // MARK: - Render

    func render(frames: Int, into buffers: UnsafeMutableAudioBufferListPointer) {
        guard buffers.count >= 2,
              let left = buffers[0].mData?.assumingMemoryBound(to: Float.self),
              let right = buffers[1].mData?.assumingMemoryBound(to: Float.self) else {
            for buffer in buffers { if let data = buffer.mData { memset(data, 0, Int(buffer.mDataByteSize)) } }
            return
        }
        let bits = mask
        for k in want.indices { want[k] = bits & (1 << k) != 0 ? 1 : 0 }
        if bellsOff { want[Self.iBowls] = 0 }
        // The heartbeat and breath rates change slowly, so they're read once per buffer.
        detune = max(0.3, min(0.75, pulseRate / 120))
        let breathRate = locked ? lockRate : max(2, min(30, swellRate))
        let share = locked ? max(0.2, min(0.8, lockShare)) : inhale / max(inhale + exhale, 0.1)
        if locked {
            // Keep in step with the guide on screen: its phase moves on with time, and ours is
            // nudged toward it a little each buffer, so it catches up without a jump.
            lockPhase = (lockPhase + Double(frames) * dt * lockRate / 60).truncatingRemainder(dividingBy: 1)
            var error = lockPhase - breathPhase
            if error > 0.5 { error -= 1 } else if error < -0.5 { error += 1 }
            breathPhase = (breathPhase + error * 0.03 + 1).truncatingRemainder(dividingBy: 1)
        }
        // The swell takes about 4 dB off at the bottom of the breath.
        dropsOn = bits & (1 << Self.iDrops) != 0
        let target: Float = (paused || bits == 0) ? 0 : targetGain
        // Fade in over about six seconds and out over about two.
        let rise = Float(dt / 6) * max(targetGain, 0.01)
        let fall = Float(dt / 2) * max(targetGain, 0.01)
        let layerStep = Float(dt / 3)
        let slow = Float(dt / (time < 8 ? 1 : 20))

        if chimeRequests != chimesPlayed { chimesPlayed = chimeRequests; chimeAge = 0 }
        let chimeUp = chimeRising
        for i in 0..<frames {
            // The confirmation tone plays even with every sound off or the level low.
            if chimeAge < 0.7 {
                let first = chimeAge < 0.25
                let f = chimeUp == first ? 523.25 : 659.25
                let t = first ? chimeAge : chimeAge - 0.25
                let env = (1 - exp(-t / 0.01)) * exp(-t / 0.12)
                let c = Float(sin(2 * .pi * f * chimeAge) * env) * 0.05
                left[i] = c; right[i] = c
                chimeAge += dt
            } else {
                left[i] = 0; right[i] = 0
            }
            if gain < target { gain = min(target, gain + rise) } else if gain > target { gain = max(target, gain - fall) }
            for k in fade.indices where fade[k] != want[k] {
                fade[k] = want[k] > fade[k] ? min(want[k], fade[k] + layerStep) : max(want[k], fade[k] - layerStep)
            }
            // Glide toward the sleep depth: a full change takes at least half a minute.
            if sleepDepth != sleepDepthTarget {
                let step = Float(dt / 30)
                sleepDepth = sleepDepthTarget > sleepDepth ? min(sleepDepthTarget, sleepDepth + step)
                                                           : max(sleepDepthTarget, sleepDepth - step)
            }
            let sd = sleepDepth
            let awake = 1 - sd
            var l: Float = 0
            var r: Float = 0
            if gain > 0 {
                let fChord = fade[Self.iChord], fHeart = fade[Self.iHeart]
                // The swell: on the chord when it plays, and on the other steady sounds when it doesn't.
                // Toward sleep it softens to about 40% of its depth.
                let sg = 1 - fade[Self.iSwell] * swellDepth * (1 - 0.6 * sd) * Float(1 - breathEnvelope(share: share))
                let og = 1 - (1 - fChord) * (1 - sg)
                if fChord > 0 {
                    let (pl, pr) = chord(detune: detune * Double(fHeart), upper: Double(1 - 0.8 * sd))
                    chordPower += slow * ((pl * pl + pr * pr) / 2 - chordPower)
                    // After the level is held steady, so the steadying doesn't flatten the swell.
                    let g = 0.02 / max(chordPower, 1e-8).squareRoot() * sg * fChord
                    l += pl * g; r += pr * g
                }
                let alone = fHeart * (1 - fChord)
                if alone > 0 {
                    let h = heartbeatAlone() * alone * og
                    l += h; r += h
                } else {
                    heartPhase = 0
                }
                if fade[Self.iHum] > 0 {
                    let h = hum()
                    humPower += slow * (h * h - humPower)
                    let g = 0.012 / max(humPower, 1e-8).squareRoot() * fade[Self.iHum] * og
                    l += h * g; r += h * g
                }
                // Noise beds share the room: with more of them on, each is a little quieter.
                let fWaves = fade[Self.iWaves], fRain = fade[Self.iRain], fWind = fade[Self.iWind]
                let bedTarget = 0.0316 / max(1, fWaves + fRain + fWind).squareRoot() * og
                if fWaves > 0 {
                    let period = Double(wavePeriod.next(dt, &seed))
                    wavePhase[0] += dt / period
                    wavePhase[1] += dt / period
                    let wl = wave(0), wr = wave(1)
                    wavePower += slow * ((wl * wl + wr * wr) / 2 - wavePower)
                    let g = bedTarget / max(wavePower, 1e-8).squareRoot() * fWaves
                    l += wl * g; r += wr * g
                }
                if fRain > 0 {
                    let swell = rainSwell.next(dt, &seed)
                    let rl = rain(0) * swell, rr = rain(1) * swell
                    rainPower += slow * ((rl * rl + rr * rr) / 2 - rainPower)
                    let g = bedTarget * 0.7 / max(rainPower, 1e-8).squareRoot() * fRain
                    l += rl * g; r += rr * g
                }
                if fWind > 0 {
                    let gs = gust.next(dt, &seed), cut = cutoff.next(dt, &seed)
                    let wl = wind(0, gust: gs, cutoff: cut), wr = wind(1, gust: gs, cutoff: cut)
                    windPower += slow * ((wl * wl + wr * wr) / 2 - windPower)
                    let g = bedTarget / max(windPower, 1e-8).squareRoot() * fWind
                    l += wl * g; r += wr * g
                }
                if fade[Self.iDrops] > 0 {
                    let (dl, dr) = bucketDrop()
                    l += dl * fade[Self.iDrops] * awake; r += dr * fade[Self.iDrops] * awake
                }
                if fade[Self.iBowls] > 0 {
                    let (bl, br) = bowl()
                    l += bl * fade[Self.iBowls]; r += br * fade[Self.iBowls]
                }
                if fade[Self.iBreath] > 0 {
                    let b = breathPacer(share: share) * fade[Self.iBreath] * awake
                    l += b; r += b
                }
                if fade[Self.iBeat] > 0 {
                    // Toward sleep the beat slows from 6 to 3 a second and drops to half its level,
                    // rather than stopping, so nothing about it changes all at once.
                    let (tl, tr) = beatSample(beat: 6 - 3 * Double(sd))
                    let bg = fade[Self.iBeat] * (1 - 0.5 * sd)
                    l += tl * bg; r += tr * bg
                }
                // Toward sleep: everything comes down about 6 dB, and the low bed comes up beneath it,
                // a little under the hum. It has no rhythm and no changes, so there's nothing in it to notice.
                if sd > 0 {
                    let down = 1 - 0.5 * sd
                    l *= down; r *= down
                    let bl = sleepBed(0), br = sleepBed(1)
                    bedPower += slow * ((bl * bl + br * br) / 2 - bedPower)
                    let g = 0.008 / max(bedPower, 1e-8).squareRoot() * sd
                    l += bl * g; r += br * g
                }
                // The deep sleep pulses, the same in both ears, a little under the bed at their loudest.
                if pulsesLevel != pulsesTarget {
                    let step = Float(dt / 30)
                    pulsesLevel = pulsesTarget > pulsesLevel ? min(pulsesTarget, pulsesLevel + step)
                                                             : max(pulsesTarget, pulsesLevel - step)
                }
                if pulsesLevel > 0 {
                    let pv = pulse() * 0.007 * pulsesLevel
                    l += pv; r += pv
                }
            }
            left[i] = max(-0.9, min(0.9, left[i] + l * gain))
            right[i] = max(-0.9, min(0.9, right[i] + r * gain))
            time += dt
            breathPhase += dt * breathRate / 60
            if breathPhase >= 1 { breathPhase -= 1 }
        }
        // Keep the clock small in very long sessions so phases stay precise.
        if time > 7200 {
            time -= 3600; nextBowl -= 3600; bowlHoldUntil -= 3600; lastDrop -= 3600
            if nextDrop.isFinite { nextDrop -= 3600 }
        }
    }
}
