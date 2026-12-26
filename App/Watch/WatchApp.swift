import SwiftUI

@main
struct MeditationPracticeWatchApp: App {
    @State private var sensor = WristSensor()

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
        VStack(spacing: 10) {
            if sensor.isRunning {
                if let hr = sensor.heartRate {
                    Label("\(Int(hr))", systemImage: "heart.fill")
                        .font(.title2.monospacedDigit())
                        .foregroundStyle(.red)
                } else {
                    Text("Reading heart rate…").font(.footnote).foregroundStyle(.secondary)
                }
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
                    Label("End", systemImage: "stop.fill")
                }
            } else {
                Text("Start here, then begin on your iPhone. Heart rate and stillness go to the phone.")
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
}
