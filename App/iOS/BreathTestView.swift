import AVFoundation
import Combine
import SwiftUI
import UIKit

/// Where the phone sits during a breathing test.
enum BreathTestPosition: String, CaseIterable, Codable, Identifiable {
    case belly, lap, pocket, microphone, watchBelly, watchLap
    var id: String { rawValue }

    var label: String {
        switch self {
        case .belly: return "On my belly (lying)"
        case .lap: return "On my lap (sitting)"
        case .pocket: return "In a pocket (sitting)"
        case .microphone: return "By my head, listening (lying)"
        case .watchBelly: return "Watch hand on my belly (lying)"
        case .watchLap: return "Watch hand on my lap (sitting)"
        }
    }

    var short: String {
        switch self {
        case .belly: return "belly"
        case .lap: return "lap"
        case .pocket: return "pocket"
        case .microphone: return "microphone"
        case .watchBelly: return "Watch on belly"
        case .watchLap: return "Watch on lap"
        }
    }

    var setUp: String {
        switch self {
        case .belly: return "Lie on your back. Lay the phone flat on your belly, screen up, just below the ribs."
        case .lap: return "Sit upright. Lay the phone flat on your lap, screen up, and rest your hands beside it."
        case .pocket: return "Sit upright with the phone in a front trouser pocket."
        case .microphone: return "Lie on your back with the phone beside your head, screen up, about a hand's width from your nose. Breathe through your nose and keep the room quiet."
        case .watchBelly: return "Open Orbit on your Watch and tap Start. Lie on your back and rest the hand with the Watch flat on your belly, just below the ribs. Put the phone down nearby."
        case .watchLap: return "Open Orbit on your Watch and tap Start. Sit upright and rest the hand with the Watch on your lap, palm down. Put the phone down nearby."
        }
    }

    var placement: BodySensor.Placement {
        switch self {
        case .belly, .microphone, .watchBelly: return .belly
        case .lap, .watchLap: return .lap
        case .pocket: return .pocket
        }
    }

    var usesMicrophone: Bool { self == .microphone }
    var usesWatch: Bool { self == .watchBelly || self == .watchLap }
}

/// One finished test, kept on the phone so positions can be compared.
struct BreathTestResult: Codable, Identifiable {
    var id: Date { date }
    var date: Date
    var position: BreathTestPosition
    var yours: Int
    var phone: Int
    var moves: Int

    var difference: Int { abs(phone - yours) }
}

/// A two-minute check of whether the phone can follow your breathing in a given position:
/// the phone counts while you count in your head, then you compare.
struct BreathTestView: View {
    @Environment(WatchLink.self) private var watch

    private enum Stage { case ready, gettingReady, counting, enterCount, done }

    private static let countSeconds: Double = 120
    private static let getReadySeconds: Double = 15

    @AppStorage("breathTestPosition") private var position: BreathTestPosition = .belly
    @AppStorage("breathTestResultsV2") private var savedResults = ""
    /// Learned from this person's tests: the microphone hears both the in- and the out-breath.
    @AppStorage("micHearsBothBreaths") private var micHearsBoth = false

    @State private var stage: Stage = .ready
    @State private var sensor = BodySensor(placement: .belly, tracksBreath: true)
    @State private var mic = MicBreathSensor()
    @State private var bell: Bell?
    @State private var stageStart = Date()
    @State private var now = Date()
    @State private var phoneStartCount = 0
    @State private var phoneCount = 0
    @State private var phoneRate: Double?
    @State private var micSoundsPerMinute: Double?
    @State private var movesAtStart = 0
    @State private var watchBreathsAtStart: Int?
    @State private var moves = 0
    @State private var startHeartRate: Double?
    @State private var endHeartRate: Double?
    @State private var yourCount = 12
    @State private var learnedNote: String?

    private let clock = Timer.publish(every: 0.25, on: .main, in: .common).autoconnect()

    var body: some View {
        Form {
            switch stage {
            case .ready: readySection
            case .gettingReady, .counting: liveSection
            case .enterCount: enterCountSection
            case .done: resultSection
            }
            if !results.isEmpty {
                comparisonSection
            }
        }
        .navigationTitle("Breathing test")
        .onReceive(clock) { tick($0) }
        .onDisappear { finishSensors() }
    }

    // MARK: - Stages

    private var readySection: some View {
        Section {
            Text("This checks whether the phone can follow your breathing. It takes about two and a half minutes. Try each position to see which works best for you.")
            Picker("Phone", selection: $position) {
                ForEach(BreathTestPosition.allCases) { Text($0.label).tag($0) }
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("1. \(position.setUp)")
                Text("2. If you wear your Apple Watch, open Orbit on it for heart rate.")
                Text("3. A bell rings to start. Breathe normally and count your out-breaths in your head. Don't touch the phone.")
                Text("4. A second bell rings after two minutes. Then type in your count.")
            }
            .font(.subheadline)
            Button("Start") { begin() }
                .frame(maxWidth: .infinity)
        } footer: {
            Text(position.usesMicrophone
                 ? "The microphone listens for breath sounds on this phone only. Nothing is recorded, saved or sent. Heart rate comes from the Watch."
                 : "Breathing is estimated from tiny tilts and movements of the phone. Heart rate comes from the Watch. Nothing leaves your phone.")
        }
    }

    private var liveSection: some View {
        Section {
            if position.usesMicrophone {
                Label(mic.permissionDenied
                      ? "Microphone access is off. Turn it on for Orbit in Settings, or pick another position."
                      : "Microphone on. Listening on this phone only; nothing is recorded.",
                      systemImage: mic.permissionDenied ? "mic.slash" : "mic.fill")
                    .foregroundStyle(mic.permissionDenied ? .orange : .red)
                LiveTrace(trace: mic.trace, fixedScale: false)
                    .frame(height: 140)
                    .listRowInsets(EdgeInsets())
                LabeledContent("Breathing", value: micRateText)
            } else if position.usesWatch {
                if watch.isLive {
                    LabeledContent("Breathing", value: watch.wristBreathsPerMinute.map { String(format: "%.1f a minute", $0) } ?? "finding it…")
                    LabeledContent("Breaths so far", value: watch.wristBreaths.map { "\($0)" } ?? "–")
                } else {
                    Label("Open Orbit on your Watch and tap Start.", systemImage: "applewatch")
                        .foregroundStyle(.orange)
                }
            } else {
                LiveTrace(trace: sensor.belly.trace, fixedScale: true)
                    .frame(height: 140)
                    .listRowInsets(EdgeInsets())
                    .id(sensor.traceVersion)
                LabeledContent("Breathing", value: sensor.breathsPerMinute.map { String(format: "%.1f a minute", $0) } ?? "finding it…")
                LabeledContent("Signal", value: qualityText)
            }
            if watch.isLive, let hr = watch.heartRate {
                LabeledContent("Heart rate", value: "\(Int(hr))")
            } else {
                LabeledContent("Heart rate", value: "open Orbit on the Watch")
            }
            if stage == .gettingReady {
                Text("Get settled. The bell rings in \(Int(max(0, Self.getReadySeconds - elapsed).rounded(.up))) s.")
                    .foregroundStyle(.secondary)
            } else {
                Text("Count your out-breaths. \(Int(max(0, Self.countSeconds - elapsed).rounded(.up))) s left.")
                    .foregroundStyle(.secondary)
            }
            Button("Stop", role: .cancel) { reset() }
        } footer: {
            Text(position.usesMicrophone
                 ? "The line shows how loud your breath sounds. The rate appears after about 40 seconds."
                 : position.usesWatch
                 ? "The Watch follows the tiny tilts of your wrist as you breathe and sends its count every couple of seconds."
                 : "The line rises and falls with your breathing. If it goes flat or jumps, the phone may have moved.")
        }
    }

    private var enterCountSection: some View {
        Section {
            Text("How many out-breaths did you count?")
            Stepper(value: $yourCount, in: 0...80) {
                Text("\(yourCount) breaths").font(.title3.monospacedDigit())
            }
            Button("Compare") { compare() }
                .frame(maxWidth: .infinity)
        }
    }

    private var resultSection: some View {
        Section {
            Text(verdict).font(.headline)
            LabeledContent("Position", value: position.short.capitalized)
            LabeledContent("You counted", value: "\(yourCount)")
            LabeledContent(position.usesWatch ? "The Watch counted" : "The phone counted", value: "\(phoneCount)")
            if let phoneRate {
                LabeledContent("Measured breathing rate", value: String(format: "%.1f a minute", phoneRate))
            }
            if moves > 0 {
                LabeledContent("Moved or slipped", value: "\(moves) time\(moves == 1 ? "" : "s")")
            }
            if let startHeartRate, let endHeartRate {
                LabeledContent("Heart rate", value: "\(Int(startHeartRate)) → \(Int(endHeartRate))")
            }
            if let learnedNote {
                Text(learnedNote).font(.footnote).foregroundStyle(.secondary)
            }
            Button("Try again") { reset() }
                .frame(maxWidth: .infinity)
        } footer: {
            Text("A match within a breath or two means the phone can follow you in this position. Try it a few times, and with slow, deep breaths too.")
        }
    }

    private var comparisonSection: some View {
        Section {
            ForEach(BreathTestPosition.allCases) { place in
                let tests = results.filter { $0.position == place }
                if !tests.isEmpty {
                    let average = Double(tests.map(\.difference).reduce(0, +)) / Double(tests.count)
                    LabeledContent(place.short.capitalized,
                                   value: String(format: "off by %.1f on average, %d test%@", average, tests.count, tests.count == 1 ? "" : "s"))
                }
            }
            if let best = bestPosition {
                Text("Closest so far: \(best.short).").font(.footnote)
            }
        } header: {
            Text("Positions so far")
        }
    }

    // MARK: - Logic

    private var elapsed: Double { now.timeIntervalSince(stageStart) }

    private var micRateText: String {
        guard let sounds = mic.soundsPerMinute else { return "listening…" }
        return String(format: "%.1f a minute", micHearsBoth ? sounds / 2 : sounds)
    }

    private var qualityText: String {
        switch sensor.breathQuality {
        case .settling: return "settling…"
        case .good: return "good"
        case .weak: return "too faint: try another spot"
        case .moving: return "moving: keep still"
        }
    }

    private var verdict: String {
        let difference = abs(phoneCount - yourCount)
        if yourCount == 0 { return "No breaths counted" }
        if difference <= 2 { return "Close match: off by \(difference)" }
        return "Off by \(difference) breaths"
    }

    private var results: [BreathTestResult] {
        guard let data = savedResults.data(using: .utf8),
              let list = try? JSONDecoder().decode([BreathTestResult].self, from: data) else { return [] }
        return list
    }

    private var bestPosition: BreathTestPosition? {
        let grouped = Dictionary(grouping: results, by: \.position)
        guard grouped.count >= 2 else { return nil }
        return grouped.min { a, b in
            Double(a.value.map(\.difference).reduce(0, +)) / Double(a.value.count)
                < Double(b.value.map(\.difference).reduce(0, +)) / Double(b.value.count)
        }?.key
    }

    private func begin() {
        let audio = AVAudioSession.sharedInstance()
        try? audio.setCategory(.playback, mode: .default, options: [.mixWithOthers])
        try? audio.setActive(true)
        if bell == nil { bell = Bell() }
        UIApplication.shared.isIdleTimerDisabled = true
        learnedNote = nil
        if position.usesMicrophone {
            mic = MicBreathSensor()
            mic.startListening()
        } else if position.usesWatch {
            // The Watch does the sensing; the phone only listens for its messages.
        } else {
            sensor = BodySensor(placement: position.placement, tracksBreath: true)
            sensor.start()
        }
        stage = .gettingReady
        stageStart = .now
        now = .now
    }

    private func tick(_ date: Date) {
        now = date
        switch stage {
        case .gettingReady where elapsed >= Self.getReadySeconds:
            mic.mute(seconds: 6)
            bell?.ring()
            phoneStartCount = sensor.breathCount
            movesAtStart = sensor.belly.moves
            watchBreathsAtStart = watch.isLive ? watch.wristBreaths : nil
            if position.usesWatch { movesAtStart = watch.wristMoves ?? 0 }
            startHeartRate = watch.isLive ? watch.heartRate : nil
            stage = .counting
            stageStart = date
        case .counting where elapsed >= Self.countSeconds:
            bell?.ring()
            if position.usesMicrophone {
                micSoundsPerMinute = mic.soundsPerMinute
                phoneRate = micSoundsPerMinute.map { micHearsBoth ? $0 / 2 : $0 }
                phoneCount = Int(((phoneRate ?? 0) * Self.countSeconds / 60).rounded())
                moves = 0
            } else if position.usesWatch {
                if let start = watchBreathsAtStart, let end = watch.wristBreaths, watch.isLive {
                    phoneCount = max(0, end - start)
                } else {
                    phoneCount = 0
                }
                phoneRate = watch.isLive ? watch.wristBreathsPerMinute : nil
                moves = max(0, (watch.wristMoves ?? 0) - movesAtStart)
            } else {
                phoneCount = sensor.breathCount - phoneStartCount
                phoneRate = sensor.breathsPerMinute
                moves = sensor.belly.moves - movesAtStart
            }
            endHeartRate = watch.isLive ? watch.heartRate : nil
            // Start from a neutral number so the phone's count doesn't sway yours.
            yourCount = 12
            finishSensors()
            stage = .enterCount
        default:
            break
        }
    }

    private func compare() {
        if position.usesMicrophone, let sounds = micSoundsPerMinute, yourCount > 0 {
            let yourRate = Double(yourCount) * 60 / Self.countSeconds
            let ratio = sounds / yourRate
            // If the microphone heard about two sounds per breath, count pairs from now on (and the reverse).
            if !micHearsBoth, (1.6...2.4).contains(ratio) {
                micHearsBoth = true
                learnedNote = "Orbit heard both your in- and out-breaths, so it will count them in pairs from now on."
            } else if micHearsBoth, (0.7...1.3).contains(ratio) {
                micHearsBoth = false
                learnedNote = "Orbit heard one sound per breath this time, so it will count each sound as a breath from now on."
            }
            phoneRate = micHearsBoth ? sounds / 2 : sounds
            phoneCount = Int(((phoneRate ?? 0) * Self.countSeconds / 60).rounded())
        }
        stage = .done
        var list = results
        list.append(BreathTestResult(date: .now, position: position, yours: yourCount, phone: phoneCount, moves: moves))
        if let data = try? JSONEncoder().encode(Array(list.suffix(50))), let text = String(data: data, encoding: .utf8) {
            savedResults = text
        }
    }

    private func reset() {
        finishSensors()
        stage = .ready
    }

    private func finishSensors() {
        sensor.stop()
        mic.stop()
        UIApplication.shared.isIdleTimerDisabled = false
    }
}

/// A live line of the last 30 seconds: the phone's tilt, or the loudness of breath sounds.
private struct LiveTrace: View {
    let trace: [(t: Double, v: Double)]
    /// Tilt is centred on zero; loudness is scaled between its own quietest and loudest.
    let fixedScale: Bool

    var body: some View {
        Canvas { context, size in
            guard let last = trace.last?.t, trace.count > 2 else { return }
            let values = trace.map(\.v)
            let low: Double
            let high: Double
            if fixedScale {
                let peak = max(values.map { abs($0) }.max() ?? 0, 0.0005)
                low = -peak
                high = peak
            } else {
                low = values.min() ?? 0
                high = max((values.max() ?? 1), low + 3)
            }
            var path = Path()
            for (i, point) in trace.enumerated() {
                let x = size.width * CGFloat(1 - (last - point.t) / 30)
                let fraction = (point.v - low) / (high - low)
                let y = size.height * CGFloat(0.92 - 0.84 * fraction)
                if i == 0 { path.move(to: CGPoint(x: x, y: y)) } else { path.addLine(to: CGPoint(x: x, y: y)) }
            }
            context.stroke(path, with: .color(.accentColor), lineWidth: 2)
        }
        .padding(.vertical, 8)
        .accessibilityLabel("Live breathing line")
    }
}
