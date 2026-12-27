import SwiftUI

struct PracticeSetupView: View {
    let kind: Practice.Kind
    var stage: PathStage = .setDown

    @AppStorage(Prefs.rounds) private var rounds = 6
    @AppStorage(Prefs.pace) private var pace: OrbitPace = .steady
    @AppStorage(Prefs.naming) private var naming: PointNaming = .traditional
    @AppStorage(Prefs.voice) private var voiceOn = true
    @AppStorage(Prefs.bell) private var bellOn = true
    @AppStorage(Prefs.coach) private var coachOn = true
    @AppStorage(Prefs.placement) private var placement: BodySensor.Placement = .lap
    @AppStorage(Prefs.standMinutes) private var standMinutes = 8
    @AppStorage(Prefs.guideVoice) private var guideVoice = ""
    @AppStorage(Prefs.sitMinutes) private var sitMinutes = 30
    @AppStorage(Prefs.guidance) private var guidance: Guidance = .asNeeded
    @AppStorage(Prefs.soundLayers) private var soundLayers = SoundLayer.defaults.saved
    @AppStorage(Prefs.soundLevel) private var soundLevel = 0.35
    @AppStorage(Prefs.lyingDown) private var lyingDown = false
    @AppStorage(Prefs.sleepMode) private var sleepMode = false

    @State private var running: Practice?

    private var practice: Practice {
        switch kind {
        case .smallCirculation:
            return PracticeLibrary.smallCirculation(rounds: rounds, pace: pace, naming: naming)
        case .standingRoot:
            return PracticeLibrary.standingRoot(minutes: standMinutes, naming: naming)
        case .openSit:
            if sleepMode { return PracticeLibrary.sleepSit(lyingDown: lyingDown) }
            return PracticeLibrary.openSit(minutes: sitMinutes, guidance: guidance, lyingDown: lyingDown)
        case .path:
            return PracticeLibrary.pathStage(stage, minutes: pathMinutes ?? stage.defaultMinutes,
                                             guidance: guidance, lyingDown: lyingDown)
        }
    }

    @State private var pathMinutes: Int?
    private var isSitKind: Bool { kind == .openSit || kind == .path }
    private var minutesBinding: Binding<Int> {
        kind == .path
            ? Binding(get: { pathMinutes ?? stage.defaultMinutes }, set: { pathMinutes = $0 })
            : $sitMinutes
    }

    /// In an open sit the guidance choice decides whether the voice speaks, and bells always ring.
    private var speaks: Bool { isSitKind ? guidance != .silent : voiceOn }
    private var rings: Bool { bellOn }
    private var sleeping: Bool { kind == .openSit && sleepMode }
    /// Lying down, the phone goes on the belly to follow the breath.
    private var lying: Bool { isSitKind && lyingDown }

    var body: some View {
        Form {
            Section {
                Text(practice.subtitle)
                LabeledContent("Length", value: "About \(practice.minutes) min")
            }

            Section("Session") {
                if kind == .openSit {
                    Toggle("Drift off to sleep", isOn: $sleepMode)
                    if sleepMode {
                        Text("For falling asleep. No bells, no voice, no taps, and the screen can go dark. The sound fades away over the last 3 minutes, and the sit ends by itself after 1 hour.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                if isSitKind {
                    Picker("Position", selection: $lyingDown) {
                        Text("Sitting").tag(false)
                        Text("Lying down").tag(true)
                    }
                    .pickerStyle(.segmented)
                    if lyingDown {
                        Text("Lay the phone flat on your belly, screen up, just below the ribs, so it can follow your breathing. Wear your Apple Watch and open Orbit on it for heart rate.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        NavigationLink("Try the 2-minute breathing test first") { BreathTestView() }
                    }
                    if sleeping {
                        LabeledContent("Length", value: "1 hour, then it stops")
                    } else {
                    Stepper(value: minutesBinding, in: 5...120, step: 5) {
                        Text("Length: \(minutesBinding.wrappedValue) min")
                    }
                    Picker("Guidance", selection: $guidance) {
                        ForEach(Guidance.allCases) { Text($0.label).tag($0) }
                    }
                    Text(guidance.note(bells: bellOn)).font(.footnote).foregroundStyle(.secondary)
                    }
                    if guidance != .silent && !sleeping {
                        NavigationLink {
                            VoicePickerView()
                        } label: {
                            LabeledContent("Guide voice", value: VoicePickerView.label(for: guideVoice))
                        }
                    }
                } else if kind == .smallCirculation {
                    Stepper("Rounds: \(rounds)", value: $rounds, in: 1...20)
                    Picker("Pace", selection: $pace) {
                        ForEach(OrbitPace.allCases) { Text($0.label).tag($0) }
                    }
                } else {
                    Stepper("Minutes: \(standMinutes)", value: $standMinutes, in: 5...30)
                }
                if !isSitKind {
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
                }
                if !sleeping {
                    Toggle("Bells", isOn: $bellOn)
                }
            }

            Section {
                NavigationLink {
                    SoundSettingsView()
                } label: {
                    LabeledContent("Background sound", value: SoundSettingsView.summary(soundLayers))
                }
            } footer: {
                Text("Keep the volume low. Don't use it while driving. If you have epilepsy, a hearing condition or a heart condition, check with your doctor first.")
            }

            Section {
                if !lying {
                    Picker("Where's your phone?", selection: $placement) {
                        ForEach(BodySensor.Placement.allCases) { Text($0.label).tag($0) }
                    }
                }
                Toggle("Gentle coaching", isOn: $coachOn)
            } header: {
                Text("Noticing")
            } footer: {
                Text("The phone feels how still you are, and counts your breaths when it rests on your belly. AirPods notice your head drifting. An Apple Watch adds heart rate. Coaching speaks only when a reading calls for it, at most once every 5 minutes. Nothing leaves your phone.")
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
                    voiceOn: speaks && !sleeping,
                    bellOn: rings && !sleeping,
                    coachOn: coachOn && !sleeping,
                    placement: lying ? .belly : placement,
                    lyingDown: lying,
                    guidance: isSitKind ? guidance : nil,
                    guideVoice: guideVoice,
                    layers: Set(saved: soundLayers),
                    soundLevel: soundLevel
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
    var lyingDown = false
    var guidance: Guidance?
    var guideVoice: String = ""
    var layers: Set<SoundLayer> = []
    var soundLevel: Double = 0.35
}
