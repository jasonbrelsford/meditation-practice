import AVFoundation
import Observation
import Speech

/// Listens for spoken commands during a sit.
///
/// The microphone stays open, but only a light loudness check runs all the time. Speech
/// recognition starts only when someone actually speaks above the room's own level, runs on the
/// phone (never sent anywhere), and stops a moment after they stop. No audio is kept.
@MainActor
@Observable
final class VoiceListener {
    private(set) var isListening = false
    private(set) var problem: String?
    /// The words last heard, for the screen.
    private(set) var lastHeard: String?

    /// Called with each command recognised.
    @ObservationIgnored var onCommand: ((VoiceCommand) -> Void)?
    /// True while Orbit itself is speaking or chiming, so it doesn't hear itself.
    @ObservationIgnored var isOrbitSpeaking: () -> Bool = { false }

    @ObservationIgnored private let engine = AVAudioEngine()
    @ObservationIgnored private let gate = SpeechGate()
    @ObservationIgnored private var recognizer: SFSpeechRecognizer?
    @ObservationIgnored private var request: SFSpeechAudioBufferRecognitionRequest?
    @ObservationIgnored private var task: SFSpeechRecognitionTask?
    @ObservationIgnored private var stopWork: DispatchWorkItem?

    static func requestPermission() async -> Bool {
        let speech = await withCheckedContinuation { c in
            SFSpeechRecognizer.requestAuthorization { c.resume(returning: $0 == .authorized) }
        }
        let mic = await AVAudioApplication.requestRecordPermission()
        return speech && mic
    }

    func start() {
        guard !isListening else { return }
        let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
        guard let recognizer, recognizer.supportsOnDeviceRecognition else {
            problem = "This phone can't recognise speech on the device, so voice commands are off."
            return
        }
        guard SFSpeechRecognizer.authorizationStatus() == .authorized,
              AVAudioApplication.shared.recordPermission == .granted else {
            problem = "Voice commands need the microphone and speech recognition. You can allow them in Settings."
            return
        }
        self.recognizer = recognizer
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0 else { problem = "No microphone is available."; return }
        input.installTap(onBus: 0, bufferSize: 1024, format: format,
                         block: Self.tapBlock(gate: gate, listener: WeakListener(self)))
        engine.prepare()
        do {
            try engine.start()
            isListening = true
            problem = nil
        } catch {
            input.removeTap(onBus: 0)
            problem = "The microphone couldn't start."
        }
    }

    func stop() {
        task?.cancel()
        task = nil
        request = nil
        gate.target = nil
        if isListening {
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
        }
        isListening = false
    }

    private func beginRecognition(preRoll: [AVAudioPCMBuffer]) {
        guard task == nil, !isOrbitSpeaking(), let recognizer else { gate.reset(); return }
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = true
        request.contextualStrings = VoiceCommand.vocabulary
        request.taskHint = .search
        preRoll.forEach(request.append)
        self.request = request
        gate.target = request
        task = recognizer.recognitionTask(with: request, resultHandler: Self.resultHandler(listener: WeakListener(self)))
        // Never run longer than a short phrase needs.
        let work = DispatchWorkItem { [weak self] in self?.endRecognition() }
        stopWork?.cancel()
        stopWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 6, execute: work)
    }

    /// Made outside the main actor, because the microphone calls it on its own thread.
    nonisolated private static func tapBlock(gate: SpeechGate, listener: WeakListener) -> AVAudioNodeTapBlock {
        { buffer, _ in
            switch gate.feed(buffer) {
            case .started(let preRoll):
                let rolled = UncheckedBuffers(buffers: preRoll)
                Task { @MainActor in listener.value?.beginRecognition(preRoll: rolled.buffers) }
            case .speaking:
                gate.forward(buffer)
            case .ended:
                Task { @MainActor in listener.value?.finishSoon() }
            case .quiet:
                break
            }
        }
    }

    /// Made outside the main actor, because speech results arrive on another thread.
    nonisolated private static func resultHandler(listener: WeakListener) -> (SFSpeechRecognitionResult?, Error?) -> Void {
        let once = Once()
        return { result, error in
            guard let result else {
                if error != nil { Task { @MainActor in listener.value?.endRecognition() } }
                return
            }
            let text = result.bestTranscription.formattedString
            // Act as soon as a phrase reads clearly as a command, once per utterance.
            if let command = VoiceCommand.parse(text), once.first() {
                Task { @MainActor in
                    listener.value?.lastHeard = text
                    listener.value?.onCommand?(command)
                }
            }
            if result.isFinal { Task { @MainActor in listener.value?.endRecognition() } }
        }
    }

    private func finishSoon() {
        request?.endAudio()
        gate.target = nil
    }

    private func endRecognition() {
        stopWork?.cancel()
        request?.endAudio()
        task?.cancel()
        task = nil
        request = nil
        gate.target = nil
        gate.reset()
    }
}

/// Decides, buffer by buffer on the audio thread, whether someone is speaking. It follows the
/// room's own level (including Orbit's sounds through the speaker) and opens only for sound well
/// above it that lasts longer than a breath or a murmur. Cheap enough to run all sit long.
final class SpeechGate: @unchecked Sendable {
    enum Result { case quiet, started([AVAudioPCMBuffer]), speaking, ended }

    private var floor: Float = 0.002
    private var loudFor: Double = 0
    private var quietFor: Double = 0
    private var open = false
    private var preRoll: [AVAudioPCMBuffer] = []
    private var wantsReset = false
    private let lock = NSLock()
    private var _target: SFSpeechAudioBufferRecognitionRequest?
    /// Where speech goes while the gate is open (set from the main thread, read on the audio thread).
    var target: SFSpeechAudioBufferRecognitionRequest? {
        get { lock.lock(); defer { lock.unlock() }; return _target }
        set { lock.lock(); _target = newValue; lock.unlock() }
    }

    /// How far above the room's level speech must be (about 12 dB), and for how long.
    static let ratio: Float = 4
    static let minimumSpeech = 0.25
    static let endAfterQuiet = 1.0

    func feed(_ buffer: AVAudioPCMBuffer) -> Result {
        guard let data = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return .quiet }
        lock.lock()
        let resetNow = wantsReset
        wantsReset = false
        lock.unlock()
        if resetNow {
            open = false
            loudFor = 0
            preRoll.removeAll()
        }
        let n = Int(buffer.frameLength)
        var sum: Float = 0
        for i in 0..<n { sum += data[i] * data[i] }
        let rms = (sum / Float(n)).squareRoot()
        let seconds = Double(n) / buffer.format.sampleRate
        let loud = rms > floor * Self.ratio
        // The floor follows the room slowly, and never learns from speech itself.
        if !loud { floor += (rms - floor) * Float(min(1, seconds / 4)) }
        floor = max(floor, 0.0005)

        if !open {
            preRoll.append(buffer.copy() as! AVAudioPCMBuffer)
            if preRoll.count > 12 { preRoll.removeFirst() }
            loudFor = loud ? loudFor + seconds : 0
            if loudFor >= Self.minimumSpeech {
                open = true
                quietFor = 0
                return .started(preRoll)
            }
            return .quiet
        }
        quietFor = loud ? 0 : quietFor + seconds
        if quietFor >= Self.endAfterQuiet {
            open = false
            loudFor = 0
            preRoll.removeAll()
            return .ended
        }
        return .speaking
    }

    func forward(_ buffer: AVAudioPCMBuffer) { target?.append(buffer) }

    /// Called from the main thread; the audio thread applies it on the next buffer.
    func reset() {
        lock.lock(); wantsReset = true; lock.unlock()
    }
}

/// A weak link back to the listener that can cross threads.
final class WeakListener: @unchecked Sendable {
    weak var value: VoiceListener?
    init(_ value: VoiceListener) { self.value = value }
}

/// Buffers handed from the microphone thread to the main thread, which then only reads them.
struct UncheckedBuffers: @unchecked Sendable { let buffers: [AVAudioPCMBuffer] }

/// True the first time only.
final class Once: @unchecked Sendable {
    private let lock = NSLock()
    private var done = false
    func first() -> Bool {
        lock.lock(); defer { lock.unlock() }
        if done { return false }
        done = true
        return true
    }
}
