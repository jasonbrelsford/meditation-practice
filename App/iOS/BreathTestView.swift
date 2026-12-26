import AVFoundation
import Combine
import SwiftUI
import UIKit

/// A two-minute check of whether the phone can follow your breathing lying down:
/// the phone counts while you count in your head, then you compare.
struct BreathTestView: View {
    @Environment(WatchLink.self) private var watch

    private enum Stage { case ready, lyingDown, counting, enterCount, done }

    private static let countSeconds: Double = 120
    private static let getReadySeconds: Double = 15

    @State private var stage: Stage = .ready
    @State private var sensor = BodySensor(placement: .belly)
    @State private var bell: Bell?
    @State private var stageStart = Date()
    @State private var now = Date()
    @State private var phoneStartCount = 0
    @State private var phoneCount = 0
    @State private var phoneRate: Double?
    @State private var movesAtStart = 0
    @State private var moves = 0
    @State private var startHeartRate: Double?
    @State private var endHeartRate: Double?
    @State private var yourCount = 12
    @AppStorage("breathTestResults") private var savedResults = ""

    private let clock = Timer.publish(every: 0.25, on: .main, in: .common).autoconnect()

    var body: some View {
        Form {
            switch stage {
            case .ready: readySection
            case .lyingDown, .counting: liveSection
            case .enterCount: enterCountSection
            case .done: resultSection
            }
            if !pastResults.isEmpty {
                Section("Earlier tests") {
                    ForEach(pastResults.indices, id: \.self) { i in
                        Text(pastResults[i]).font(.footnote)
                    }
                }
            }
        }
        .navigationTitle("Breathing test")
        .onReceive(clock) { tick($0) }
        .onDisappear { finishSensors() }
    }

    // MARK: - Stages

    private var readySection: some View {
        Section {
            Text("This checks whether the phone can follow your breathing while you lie down. It takes about two and a half minutes.")
            VStack(alignment: .leading, spacing: 6) {
                Text("1. Lie on your back on a bed or the floor.")
                Text("2. Lay the phone flat on your belly, screen up, just below the ribs.")
                Text("3. If you wear your Apple Watch, open Orbit on it for heart rate.")
                Text("4. A bell rings to start. Breathe normally and count your out-breaths in your head. Don't touch the phone.")
                Text("5. A second bell rings after two minutes. Then type in your count.")
            }
            .font(.subheadline)
            Button("Start") { begin() }
                .frame(maxWidth: .infinity)
        } footer: {
            Text("Breathing is estimated from tiny tilts of the phone. Heart rate comes from the Watch. Nothing leaves your phone.")
        }
    }

    private var liveSection: some View {
        Section {
            BreathTrace(trace: sensor.belly.trace, version: sensor.traceVersion)
                .frame(height: 140)
                .listRowInsets(EdgeInsets())
            LabeledContent("Breathing", value: sensor.breathsPerMinute.map { String(format: "%.1f a minute", $0) } ?? "finding it…")
            LabeledContent("Signal", value: qualityText)
            if watch.isLive, let hr = watch.heartRate {
                LabeledContent("Heart rate", value: "\(Int(hr))")
            } else {
                LabeledContent("Heart rate", value: "open Orbit on the Watch")
            }
            if stage == .lyingDown {
                Text("Lie back and get settled. The bell rings in \(Int(max(0, Self.getReadySeconds - elapsed).rounded(.up))) s.")
                    .foregroundStyle(.secondary)
            } else {
                Text("Count your out-breaths. \(Int(max(0, Self.countSeconds - elapsed).rounded(.up))) s left.")
                    .foregroundStyle(.secondary)
            }
            Button("Stop", role: .cancel) { reset() }
        } footer: {
            Text("The line rises and falls with your belly. If it goes flat or jumps, the phone may have slipped.")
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
            LabeledContent("You counted", value: "\(yourCount)")
            LabeledContent("The phone counted", value: "\(phoneCount)")
            if let phoneRate {
                LabeledContent("Phone's breathing rate", value: String(format: "%.1f a minute", phoneRate))
            }
            if moves > 0 {
                LabeledContent("Phone moved or slipped", value: "\(moves) time\(moves == 1 ? "" : "s")")
            }
            if let startHeartRate, let endHeartRate {
                LabeledContent("Heart rate", value: "\(Int(startHeartRate)) → \(Int(endHeartRate))")
            }
            Button("Try again") { reset() }
                .frame(maxWidth: .infinity)
        } footer: {
            Text("A match within a breath or two means the phone can follow you lying down. Try it a few times, and also with slow, deep breaths.")
        }
    }

    // MARK: - Logic

    private var elapsed: Double { now.timeIntervalSince(stageStart) }

    private var qualityText: String {
        switch sensor.breathQuality {
        case .settling: return "settling…"
        case .good: return "good"
        case .weak: return "too faint: move the phone a little lower"
        case .moving: return "moving: lie still"
        }
    }

    private var verdict: String {
        let difference = abs(phoneCount - yourCount)
        if yourCount == 0 { return "No breaths counted" }
        if difference <= 2 { return "Close match: off by \(difference)" }
        return "Off by \(difference) breaths"
    }

    private var pastResults: [String] {
        Array(savedResults.split(separator: "\n").map(String.init).suffix(5).reversed())
    }

    private func begin() {
        let audio = AVAudioSession.sharedInstance()
        try? audio.setCategory(.playback, mode: .default, options: [.mixWithOthers])
        try? audio.setActive(true)
        if bell == nil { bell = Bell() }
        UIApplication.shared.isIdleTimerDisabled = true
        sensor = BodySensor(placement: .belly)
        sensor.start()
        stage = .lyingDown
        stageStart = .now
        now = .now
    }

    private func tick(_ date: Date) {
        now = date
        switch stage {
        case .lyingDown where elapsed >= Self.getReadySeconds:
            bell?.ring()
            phoneStartCount = sensor.breathCount
            movesAtStart = sensor.belly.moves
            startHeartRate = watch.isLive ? watch.heartRate : nil
            stage = .counting
            stageStart = date
        case .counting where elapsed >= Self.countSeconds:
            bell?.ring()
            phoneCount = sensor.breathCount - phoneStartCount
            phoneRate = sensor.breathsPerMinute
            moves = sensor.belly.moves - movesAtStart
            endHeartRate = watch.isLive ? watch.heartRate : nil
            yourCount = max(1, phoneCount)
            finishSensors()
            stage = .enterCount
        default:
            break
        }
    }

    private func compare() {
        stage = .done
        let day = Date.now.formatted(date: .abbreviated, time: .shortened)
        let line = "\(day): you \(yourCount), phone \(phoneCount)" + (moves > 0 ? ", moved \(moves)" : "")
        savedResults = (savedResults.isEmpty ? "" : savedResults + "\n") + line
    }

    private func reset() {
        finishSensors()
        stage = .ready
    }

    private func finishSensors() {
        sensor.stop()
        UIApplication.shared.isIdleTimerDisabled = false
    }
}

/// The live breathing line: the last 30 seconds of the phone's tilt.
private struct BreathTrace: View {
    let trace: [(t: Double, v: Double)]
    let version: Int

    var body: some View {
        Canvas { context, size in
            guard let last = trace.last?.t, trace.count > 2 else { return }
            let peak = max(trace.map { abs($0.v) }.max() ?? 0, 0.0005)
            var path = Path()
            for (i, point) in trace.enumerated() {
                let x = size.width * CGFloat(1 - (last - point.t) / 30)
                let y = size.height / 2 - CGFloat(point.v / peak) * size.height * 0.42
                if i == 0 { path.move(to: CGPoint(x: x, y: y)) } else { path.addLine(to: CGPoint(x: x, y: y)) }
            }
            context.stroke(path, with: .color(.accentColor), lineWidth: 2)
        }
        .padding(.vertical, 8)
        .accessibilityLabel("Live breathing line")
        .id(version)
    }
}
