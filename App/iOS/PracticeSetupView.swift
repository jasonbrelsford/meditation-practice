import SwiftUI

struct PracticeSetupView: View {
    let kind: Practice.Kind

    @AppStorage(Prefs.rounds) private var rounds = 6
    @AppStorage(Prefs.pace) private var pace: OrbitPace = .steady
    @AppStorage(Prefs.naming) private var naming: PointNaming = .traditional
    @AppStorage(Prefs.voice) private var voiceOn = true
    @AppStorage(Prefs.bell) private var bellOn = true
    @AppStorage(Prefs.coach) private var coachOn = true
    @AppStorage(Prefs.placement) private var placement: BodySensor.Placement = .lap
    @AppStorage(Prefs.standMinutes) private var standMinutes = 8
    @AppStorage(Prefs.guideVoice) private var guideVoice = ""

    @State private var running: Practice?

    private var practice: Practice {
        switch kind {
        case .smallCirculation:
            return PracticeLibrary.smallCirculation(rounds: rounds, pace: pace, naming: naming)
        case .standingRoot:
            return PracticeLibrary.standingRoot(minutes: standMinutes, naming: naming)
        }
    }

    var body: some View {
        Form {
            Section {
                Text(practice.subtitle)
                LabeledContent("Length", value: "About \(practice.minutes) min")
            }

            Section("Session") {
                if kind == .smallCirculation {
                    Stepper("Rounds: \(rounds)", value: $rounds, in: 1...20)
                    Picker("Pace", selection: $pace) {
                        ForEach(OrbitPace.allCases) { Text($0.label).tag($0) }
                    }
                } else {
                    Stepper("Minutes: \(standMinutes)", value: $standMinutes, in: 5...30)
                }
                Picker("Point names", selection: $naming) {
                    ForEach(PointNaming.allCases) { Text($0.label).tag($0) }
                }
                Toggle("Voice", isOn: $voiceOn)
                if voiceOn {
                    NavigationLink {
                        VoicePickerView()
                    } label: {
                        LabeledContent("Guide voice", value: VoicePickerView.label(for: guideVoice))
                    }
                }
                Toggle("Bell", isOn: $bellOn)
            }

            Section {
                Picker("Where's your phone?", selection: $placement) {
                    ForEach(BodySensor.Placement.allCases) { Text($0.label).tag($0) }
                }
                Toggle("Gentle coaching", isOn: $coachOn)
            } header: {
                Text("Noticing")
            } footer: {
                Text("The phone feels how still you are, and counts your breaths when it rests on your belly. AirPods notice your head drifting. An Apple Watch adds heart rate. Coaching speaks up at most once every 90 seconds. Nothing leaves your phone.")
            }

            Section {
                Button {
                    running = practice
                } label: {
                    Label("Begin", systemImage: "play.fill")
                        .frame(maxWidth: .infinity)
                        .font(.headline)
                }
                .buttonStyle(.borderedProminent)
                .listRowInsets(EdgeInsets())
            }
        }
        .navigationTitle(practice.title)
        .fullScreenCover(item: $running) { practice in
            SessionView(
                practice: practice,
                options: SessionOptions(
                    voiceOn: voiceOn,
                    bellOn: bellOn,
                    coachOn: coachOn,
                    placement: placement,
                    guideVoice: guideVoice
                )
            )
        }
    }
}

struct SessionOptions {
    var voiceOn: Bool
    var bellOn: Bool
    var coachOn: Bool
    var placement: BodySensor.Placement
    var guideVoice: String = ""
}
