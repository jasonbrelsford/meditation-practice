import HealthKit
import SwiftUI
import WatchKit

/// Receives the workout configuration the iPhone sends when a session begins there
/// (HealthKit's startWatchApp) and starts the sensor, so nobody has to tap Start
/// on the Watch first.
final class WatchAppDelegate: NSObject, WKApplicationDelegate {
    func handle(_ workoutConfiguration: HKWorkoutConfiguration) {
        Task { @MainActor in WristSensor.shared.start() }
    }
}

@main
struct MeditationPracticeWatchApp: App {
    @WKApplicationDelegateAdaptor(WatchAppDelegate.self) private var delegate
    @State private var sensor = WristSensor.shared

    var body: some Scene {
        WindowGroup {
            WatchHomeView()
                .environment(sensor)
        }
    }
}

struct WatchHomeView: View {
    @Environment(WristSensor.self) private var sensor

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            if let live = sensor.livePhone(at: context.date) {
                SessionControls(status: live.status, age: live.age)
            } else {
                readingsOnly
            }
        }
    }

    /// Before a session starts on the phone, or when the Watch was started by itself.
    private var readingsOnly: some View {
        VStack(spacing: 10) {
            if sensor.isRunning {
                heartRate
                if let still = sensor.stillness {
                    Text("Still \(Int(still * 100))%")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                if let bpm = sensor.breathsPerMinute {
                    Text(String(format: "Breathing %.0f a minute", bpm))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Button(role: .destructive) {
                    sensor.stop()
                } label: {
                    Label("Stop readings", systemImage: "stop.fill")
                }
            } else {
                Text("Begin on your iPhone and this starts by itself, or start here first. Heart rate and stillness go to the phone. If no session starts there within 15 minutes, this stops by itself.")
                    .font(.footnote)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
                Button {
                    sensor.start()
                } label: {
                    Label("Start", systemImage: "play.fill")
                }
                .tint(.teal)
            }
            if let error = sensor.errorMessage {
                Text(error).font(.caption2).foregroundStyle(.orange)
            }
        }
        .padding(.horizontal, 4)
    }

    @ViewBuilder
    private var heartRate: some View {
        if let hr = sensor.heartRate {
            Label("\(Int(hr))", systemImage: "heart.fill")
                .font(.title2.monospacedDigit())
                .foregroundStyle(.red)
        } else {
            Text("Reading heart rate…").font(.footnote).foregroundStyle(.secondary)
        }
    }
}

/// The session running on the iPhone, with the few things worth changing from the wrist.
/// The phone stays in charge: each button asks it, and what shows here is what it says back.
struct SessionControls: View {
    @Environment(WristSensor.self) private var sensor
    let status: SessionStatus
    let age: Double
    @State private var confirmEnd = false

    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
                Text(status.title)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                if status.isPaused {
                    Text("Paused. Heart rate isn't being measured.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                // Sleep shows no clock on the phone either, so nothing changes on screen.
                if !status.isSleep {
                    let clock = status.clock(after: age)
                    Text((clock.overtime ? "+" : "") + Self.time(clock.seconds))
                        .font(.system(.title, design: .rounded).monospacedDigit())
                        .accessibilityLabel(clock.overtime ? "Past your set time" : "Time left")
                }
                if let hr = sensor.heartRate, !status.isPaused {
                    Label("\(Int(hr))", systemImage: "heart.fill")
                        .font(.footnote.monospacedDigit())
                        .foregroundStyle(.red)
                }

                Button {
                    sensor.send(status.isPaused ? .resume : .pause)
                } label: {
                    Label(status.isPaused ? "Resume" : "Pause",
                          systemImage: status.isPaused ? "play.fill" : "pause.fill")
                }

                stepper(title: status.isSleep ? "Sleep sound" : "Length", value: status.lengthLabel,
                        canDown: status.canShorter, canUp: status.canLonger,
                        down: .shorter, up: .longer, downLabel: "Shorter", upLabel: "Longer")
                stepper(title: "Sound", value: "\(Int((status.soundLevel * 100).rounded()))%",
                        canDown: status.soundLevel > 0.06, canUp: status.soundLevel < 0.99,
                        down: .quieter, up: .louder, downLabel: "Quieter", upLabel: "Louder")

                if status.isSleep {
                    Text("Sleep never taps you.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                } else {
                    Toggle("Stay-awake taps", isOn: Binding(
                        get: { status.stayAwake },
                        set: { sensor.send($0 ? .awakeOn : .awakeOff) }))
                        .font(.footnote)
                }

                if let note = status.note ?? sensor.phoneMessage {
                    Text(note).font(.caption2).foregroundStyle(.orange).multilineTextAlignment(.center)
                }

                Button(role: .destructive) {
                    confirmEnd = true
                } label: {
                    Label("End", systemImage: "stop.fill")
                }
                .confirmationDialog("End this session on your iPhone too?", isPresented: $confirmEnd) {
                    Button("End session", role: .destructive) {
                        sensor.send(.end)
                        sensor.stop()
                    }
                }
            }
            .padding(.horizontal, 4)
        }
    }

    private func stepper(title: String, value: String, canDown: Bool, canUp: Bool,
                         down: WatchCommand, up: WatchCommand, downLabel: String, upLabel: String) -> some View {
        VStack(spacing: 2) {
            Text(title).font(.caption2).foregroundStyle(.secondary)
            HStack {
                Button { sensor.send(down) } label: { Image(systemName: "minus") }
                    .disabled(!canDown)
                    .accessibilityLabel(downLabel)
                Text(value)
                    .font(.footnote.monospacedDigit())
                    .frame(minWidth: 56)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Button { sensor.send(up) } label: { Image(systemName: "plus") }
                    .disabled(!canUp)
                    .accessibilityLabel(upLabel)
            }
        }
    }

    static func time(_ seconds: Double) -> String {
        let s = max(0, Int(seconds.rounded()))
        let h = s / 3600, m = (s % 3600) / 60, sec = s % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%d:%02d", m, sec)
    }
}
