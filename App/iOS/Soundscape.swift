import AVFoundation

/// A background sound for a session, made live by code so it never loops.
enum SoundChoice: String, CaseIterable, Codable, Identifiable {
    case none, journey, surf, rain, drone, bowls, steady, breath
    var id: String { rawValue }

    var label: String {
        switch self {
        case .none: return "None"
        case .journey: return "Chord, rain, surf and bowls"
        case .surf: return "Surf and pad"
        case .rain: return "Soft rain"
        case .drone: return "Warm drone"
        case .bowls: return "Distant bowls"
        case .steady: return "Steady low noise"
        case .breath: return "Breath pacer"
        }
    }

    var note: String {
        switch self {
        case .none: return "Silence."
        case .journey: return "Starts with a soft chord on its own. Very light rain comes in, with a drop landing in a bucket every so often, then gentle surf, and late in the sit a faint singing bowl now and then. It follows the length of your sit."
        case .surf: return "Slow waves with a gentle chord underneath."
        case .rain: return "Light rain with scattered drops and a soft chord."
        case .drone: return "Soft wind with a warm, low hum."
        case .bowls: return "Soft wind with a faint singing bowl now and then."
        case .steady: return "A soft, even sound like distant surf."
        case .breath: return "A soft tone that swells as you breathe in and fades as you breathe out."
        }
    }

    /// The four layered soundscapes can carry a quiet beat underneath.
    var canHaveBeat: Bool { self == .journey || self == .surf || self == .rain || self == .drone || self == .bowls }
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

    init(choice: SoundChoice, level: Double, beat: Bool = true, inhale: Double = 4, exhale: Double = 6) {
        state.choice = choice
        state.beatOn = beat && choice.canHaveBeat
        state.targetGain = Float(max(0, min(1, level))) * 2.5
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

    /// How far through the sit it is (0 to 1, and 1 past the end bell), for the sound that changes as the sit goes on.
    func setProgress(_ progress: Double, secondsLeft: Double, elapsed: Double, total: Double) {
        state.progress = max(0, min(1, progress))
        state.sitElapsed = elapsed
        state.sitTotal = total
        // No bowl in the half minute before the end bell, so the two can't be confused.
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
    var choice: SoundChoice = .none
    var beatOn = true
    var targetGain: Float = 0.9
    var paused = false
    var binaural = false
    var inhale: Double = 4
    var exhale: Double = 6
    /// How far through the sit it is, 0...1, set from the session, and the same in seconds.
    var progress: Double = 0
    var sitElapsed: Double = 0
    var sitTotal: Double = 1800
    private var bowlHoldUntil: Double = 0

    func holdBowls(seconds: Double) {
        bowlHoldUntil = max(bowlHoldUntil, time + seconds)
        if nextBowl < bowlHoldUntil { nextBowl = bowlHoldUntil + 5 }
    }

    private var sampleRate: Double = 44_100
    private var dt: Double = 1 / 44_100
    private var gain: Float = 0
    private var time: Double = 0
    private var seed: UInt32 = 22_222

    // Noise state, per channel.
    private var brown: [Float] = [0, 0]
    private var pink: [[Float]] = [[Float](repeating: 0, count: 7), [Float](repeating: 0, count: 7)]
    private var low1: [Float] = [0, 0]
    private var low2: [Float] = [0, 0]
    private var lowB1: [Float] = [0, 0]
    private var lowB2: [Float] = [0, 0]
    private var high: [Float] = [0, 0]
    private var rainLow1: [Float] = [0, 0]
    private var rainLow2: [Float] = [0, 0]

    // Slow movement.
    private var wavePhase: [Double] = [0, 0.04]
    private var wavePeriod: Wander
    private var gust: Wander
    private var cutoff: Wander
    private var rainSwell: Wander

    // Pad: chord notes, each with two slightly detuned partials.
    private var padNotes: [Double] = []
    private var padPhases: [Double] = []

    // Layer loudness, measured slowly so each layer sits at its own fixed level.
    private var bedPower: Float = 1e-4
    private var rainPower: Float = 1e-4
    private var padPower: Float = 1e-4

    // Rain drops and bowl strikes.
    private struct Voice { var freq: Double; var phase: Double; var amp: Float; var decay: Float; var pan: Float }
    private var drops: [Voice] = []
    private var bowlPartials: [Voice] = []
    private var nextBowl: Double = 5
    private var bowlAge: Double = 0

    init() {
        var s: UInt32 = 1_234_567
        wavePeriod = Wander(8, 12, every: 30, seed: &s)
        gust = Wander(0.35, 1, every: 12, seed: &s)
        cutoff = Wander(0, 1, every: 9, seed: &s)
        rainSwell = Wander(0.75, 1, every: 20, seed: &s)
        seed = s
        drops.reserveCapacity(16)
        bowlPartials.reserveCapacity(4)
    }

    func configure(sampleRate: Double) {
        self.sampleRate = sampleRate
        dt = 1 / sampleRate
        switch choice {
        case .surf, .journey: padNotes = [110, 164.8, 220, 277.2]
        case .rain: padNotes = [98, 146.8, 196, 246.9]
        case .drone: padNotes = [55, 110, 165, 220]
        case .bowls: padNotes = [130.8, 196, 261.6]
        default: padNotes = []
        }
        padPhases = [Double](repeating: 0, count: padNotes.count * 2)
        for i in padPhases.indices { padPhases[i] = Double(random()) * .pi * 2 }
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

    private func surfBed(_ c: Int) -> Float {
        let x = brownNoise(c) * 0.8 + pinkNoise(c)
        let k = coefficient(1800)
        low1[c] += k * (x - low1[c]); low2[c] += k * (low1[c] - low2[c])
        let p = wavePhase[c].truncatingRemainder(dividingBy: 1)
        let swell = Float(pow(0.5 - 0.5 * cos(2 * .pi * p), 1.6))
        return low2[c] * (0.25 + 0.75 * swell)
    }

    private func rainBed(_ c: Int) -> Float {
        let x = pinkNoise(c)
        high[c] += coefficient(300) * (x - high[c])
        let band = x - high[c]
        let k = coefficient(2500)
        rainLow1[c] += k * (band - rainLow1[c]); rainLow2[c] += k * (rainLow1[c] - rainLow2[c])
        return rainLow2[c]
    }

    private func bed(_ c: Int) -> Float {
        switch choice {
        case .surf:
            return surfBed(c)
        case .rain:
            return rainBed(c)
        case .drone, .bowls:
            let x = pinkNoise(c)
            let kLow = coefficient(500), kHigh = coefficient(1400)
            low1[c] += kLow * (x - low1[c]); low2[c] += kLow * (low1[c] - low2[c])
            lowB1[c] += kHigh * (x - lowB1[c]); lowB2[c] += kHigh * (lowB1[c] - lowB2[c])
            return low2[c] + (lowB2[c] - low2[c]) * cutoffNow
        case .steady:
            return brownNoise(c) * 1.6
        default:
            return 0
        }
    }

    private var cutoffNow: Float = 0.5
    private var gustNow: Float = 1
    private var swellNow: Float = 1

    private func padSample() -> (Float, Float) {
        guard !padNotes.isEmpty else { return (0, 0) }
        var l: Double = 0, r: Double = 0
        for (k, f) in padNotes.enumerated() {
            let swell = 0.55 + 0.45 * sin(2 * .pi * time / (23 + 7 * Double(k)) + Double(k))
            for j in 0..<2 {
                let detune = j == 0 ? -0.6 : 0.6
                let i = k * 2 + j
                padPhases[i] += 2 * .pi * (f + detune) * dt
                if padPhases[i] > 2 * .pi { padPhases[i] -= 2 * .pi }
                let ph = padPhases[i]
                let s = (sin(ph) + 0.18 * sin(2 * ph)) * swell
                if j == 0 { l += s * 0.65; r += s * 0.35 } else { l += s * 0.35; r += s * 0.65 }
            }
        }
        let n = Double(padNotes.count)
        return (Float(l / n), Float(r / n))
    }

    private func rainDrops() -> (Float, Float) {
        if random() < Float(9 * dt), drops.count < 8 {
            drops.append(Voice(freq: Double(1500 + 1700 * random()), phase: 0, amp: 0.02 + 0.05 * random(),
                               decay: Float(exp(-(60 + 60 * Double(random())) * dt)), pan: 0.15 + 0.7 * random()))
        }
        var l: Float = 0, r: Float = 0
        for i in drops.indices {
            drops[i].phase += 2 * .pi * drops[i].freq * dt
            let s = Float(sin(drops[i].phase)) * drops[i].amp
            l += s * (1 - drops[i].pan); r += s * drops[i].pan
            drops[i].amp *= drops[i].decay
        }
        drops.removeAll { $0.amp < 0.0005 }
        return (l, r)
    }

    private func bowl() -> (Float, Float) {
        if time >= nextBowl && time >= bowlHoldUntil {
            // In the journey the bowls sit in the chord's key.
            let bases: [Double] = choice == .journey ? [220, 277.2, 329.6] : [220, 261.6, 293.7]
            let base = bases[min(2, Int(random() * 3))]
            let pan = 0.3 + 0.4 * random()
            bowlPartials = [
                Voice(freq: base, phase: 0, amp: 0.05, decay: Float(exp(-0.35 * dt)), pan: pan),
                Voice(freq: base * 2.76, phase: 0, amp: 0.018, decay: Float(exp(-0.8 * dt)), pan: pan),
                Voice(freq: base * 5.4, phase: 0, amp: 0.006, decay: Float(exp(-1.6 * dt)), pan: pan),
            ]
            nextBowl = time + (choice == .journey ? 30 : 25) + 20 * Double(random())
            bowlAge = 0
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

    private var beatPhase: (Double, Double) = (0, 0)

    private func beatSample() -> (Float, Float) {
        let carrier: Double
        let beat: Double
        switch choice {
        case .drone: carrier = 160; beat = 10
        case .rain: carrier = 170; beat = 6
        default: carrier = 180; beat = 6
        }
        // About 16 dB under the bed: there if you listen for it, not otherwise.
        let amplitude: Float = 0.0071
        if binaural {
            beatPhase.0 += 2 * .pi * carrier * dt
            beatPhase.1 += 2 * .pi * (carrier + beat) * dt
            if beatPhase.0 > 2 * .pi { beatPhase.0 -= 2 * .pi }
            if beatPhase.1 > 2 * .pi { beatPhase.1 -= 2 * .pi }
            return (Float(sin(beatPhase.0)) * amplitude, Float(sin(beatPhase.1)) * amplitude)
        } else {
            // On a speaker both ears hear the same, so two close tones make the beat in the air.
            beatPhase.0 += 2 * .pi * (carrier - beat / 2) * dt
            beatPhase.1 += 2 * .pi * (carrier + beat / 2) * dt
            if beatPhase.0 > 2 * .pi { beatPhase.0 -= 2 * .pi }
            if beatPhase.1 > 2 * .pi { beatPhase.1 -= 2 * .pi }
            let s = Float(sin(beatPhase.0) + sin(beatPhase.1)) * amplitude * 0.5
            return (s, s)
        }
    }

    private func breathPacer() -> Float {
        let cycle = inhale + exhale
        let phase = time.truncatingRemainder(dividingBy: cycle)
        let env = phase < inhale
            ? 0.5 - 0.5 * cos(.pi * phase / inhale)
            : 0.5 + 0.5 * cos(.pi * (phase - inhale) / exhale)
        // A soft, round tone: a low note with a quieter fifth, no bright overtones.
        let tone = (sin(2 * .pi * 110 * time) + 0.4 * sin(2 * .pi * 165 * time)) / 1.4
        return Float(tone * env) * 0.03
    }

    // MARK: - The journey

    struct JourneyWeights { var pad: Float = 0; var rain: Float = 0; var surf: Float = 0; var bowls = false }
    private var journeyWeights = JourneyWeights()

    /// When each layer comes in, in seconds of a sit `total` seconds long (mirrors tools/sound).
    static func arcTimes(total: Double) -> (rainIn: Double, rainLength: Double, surfIn: Double, surfLength: Double, bowlsIn: Double) {
        let rainIn = max(30, 0.05 * total)
        let rainLength = max(40, 0.08 * total)
        let surfIn = max(rainIn + rainLength + 30, 0.3 * total)
        let surfLength = max(60, 0.25 * total)
        let bowlsIn = max(surfIn + 60, 0.6 * total)
        return (rainIn, rainLength, surfIn, surfLength, bowlsIn)
    }

    static func weights(elapsed: Double, total: Double, sinceStart: Double) -> JourneyWeights {
        let a = arcTimes(total: max(total, 60))
        func step(_ x: Double, _ from: Double, _ length: Double) -> Double {
            let y = max(0, min(1, (x - from) / length))
            return y * y * (3 - 2 * y)
        }
        return JourneyWeights(
            pad: Float(step(sinceStart, 0, 20)),
            rain: Float(0.55 * step(elapsed, a.rainIn, a.rainLength)),
            surf: Float(0.6 * step(elapsed, a.surfIn, a.surfLength)),
            bowls: elapsed >= a.bowlsIn
        )
    }

    // A drop landing in a bucket of water: a soft rising plink with a hollow body.
    private var nextDrop: Double = .infinity
    private var lastDrop: Double = -.infinity
    private var dropAge: Double = 1
    private var dropBase: Double = 800
    private var dropAmp: Float = 0
    private var dropPhase: Double = 0
    private var dropBodyPhase: (Double, Double) = (0, 0)

    private func bucketDrop(rainIsIn: Bool) -> (Float, Float) {
        if !rainIsIn {
            nextDrop = .infinity
        } else if nextDrop == .infinity {
            nextDrop = time + 2 + 6 * Double(random())
        }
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

    private func smoothstep(_ x: Double, _ a: Double, _ b: Double) -> Double {
        let y = max(0, min(1, (x - a) / (b - a)))
        return y * y * (3 - 2 * y)
    }

    // MARK: - Render

    func render(frames: Int, into buffers: UnsafeMutableAudioBufferListPointer) {
        guard buffers.count >= 2,
              let left = buffers[0].mData?.assumingMemoryBound(to: Float.self),
              let right = buffers[1].mData?.assumingMemoryBound(to: Float.self) else {
            for buffer in buffers { if let data = buffer.mData { memset(data, 0, Int(buffer.mDataByteSize)) } }
            return
        }
        let target: Float = (paused || choice == .none) ? 0 : targetGain
        // Fade in over about six seconds and out over about two.
        let rise = Float(dt / 6) * max(targetGain, 0.01)
        let fall = Float(dt / 2) * max(targetGain, 0.01)
        // Each layer is held at a fixed loudness, measured over about 20 seconds.
        let slow = Float(dt / (time < 8 ? 1 : 20))
        let bedTarget: Float = choice == .steady ? 0.035 : 0.0316
        let padTarget: Float = (choice == .drone || choice == .bowls) ? 0.0224 : 0.0141

        if choice == .journey { journeyWeights = Self.weights(elapsed: sitElapsed, total: sitTotal, sinceStart: time) }
        for i in 0..<frames {
            if gain < target { gain = min(target, gain + rise) } else if gain > target { gain = max(target, gain - fall) }
            var l: Float = 0
            var r: Float = 0
            if gain > 0 {
                // Slow movement, updated every sample but changing over seconds.
                if choice == .surf || choice == .journey {
                    let period = Double(wavePeriod.next(dt, &seed))
                    wavePhase[0] += dt / period
                    wavePhase[1] += dt / period
                }
                if choice == .drone || choice == .bowls {
                    gustNow = gust.next(dt, &seed)
                    cutoffNow = cutoff.next(dt, &seed)
                }
                if choice == .rain || choice == .journey { swellNow = rainSwell.next(dt, &seed) }

                if choice == .breath {
                    l = breathPacer(); r = l
                } else if choice == .journey {
                    // The chord alone, then very light rain with a drop in a bucket every 13 to 20
                    // seconds, then soft surf, then sparse bowls late in the sit.
                    let w = journeyWeights
                    let (pl, pr) = padSample()
                    padPower += slow * ((pl * pl + pr * pr) / 2 - padPower)
                    let padGain = 0.02 / max(padPower, 1e-8).squareRoot() * w.pad
                    l = pl * padGain; r = pr * padGain
                    let rl = rainBed(0) * swellNow, rr = rainBed(1) * swellNow
                    rainPower += slow * ((rl * rl + rr * rr) / 2 - rainPower)
                    let rainGain = bedTarget / max(rainPower, 1e-8).squareRoot() * w.rain
                    l += rl * rainGain; r += rr * rainGain
                    let sl = surfBed(0), sr = surfBed(1)
                    bedPower += slow * ((sl * sl + sr * sr) / 2 - bedPower)
                    let surfGain = bedTarget / max(bedPower, 1e-8).squareRoot() * w.surf
                    l += sl * surfGain; r += sr * surfGain
                    let (dl, dr) = bucketDrop(rainIsIn: w.rain > 0.165)
                    l += dl; r += dr
                    if w.bowls {
                        // Never let a bowl and a drop land together.
                        if abs(nextBowl - nextDrop) < 3 || time - lastDrop < 3 { nextBowl = max(nextBowl, time + 3.5) }
                        let (bl, br) = bowl()
                        l += bl * 0.6; r += br * 0.6
                    } else {
                        nextBowl = max(nextBowl, time + 5)
                    }
                    if beatOn {
                        let (tl, tr) = beatSample()
                        l += tl; r += tr
                    }
                } else {
                    var bl = bed(0), br = bed(1)
                    if choice == .drone || choice == .bowls { bl *= gustNow; br *= gustNow }
                    if choice == .rain { bl *= swellNow; br *= swellNow }
                    bedPower += slow * ((bl * bl + br * br) / 2 - bedPower)
                    let bedGain = bedTarget / max(bedPower, 1e-8).squareRoot()
                    l = bl * bedGain
                    r = br * bedGain

                    if !padNotes.isEmpty {
                        let (pl, pr) = padSample()
                        padPower += slow * ((pl * pl + pr * pr) / 2 - padPower)
                        let padGain = padTarget / max(padPower, 1e-8).squareRoot()
                        l += pl * padGain
                        r += pr * padGain
                    }
                    if choice == .rain {
                        let (dl, dr) = rainDrops()
                        l += dl * 0.5; r += dr * 0.5
                    }
                    if choice == .bowls {
                        let (wl, wr) = bowl()
                        l += wl; r += wr
                    }
                    if beatOn && choice.canHaveBeat {
                        let (tl, tr) = beatSample()
                        l += tl; r += tr
                    }
                }
            }
            left[i] = max(-0.9, min(0.9, l * gain))
            right[i] = max(-0.9, min(0.9, r * gain))
            time += dt
        }
        // Keep the clock small in very long sessions so phases stay precise.
        if time > 7200 {
            time -= 3600; nextBowl -= 3600; bowlHoldUntil -= 3600; lastDrop -= 3600
            if nextDrop.isFinite { nextDrop -= 3600 }
        }
    }
}
