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
    @AppStorage(Prefs.sleepOpening) private var sleepOpening = 10
    @AppStorage(Prefs.sleepLength) private var sleepLength = 60
    @AppStorage(Prefs.sleepSettles) private var sleepSettles = ""
    @AppStorage(Prefs.sleepVoice) private var sleepVoice = false
    @AppStorage(Prefs.sleepPulses) private var sleepPulses = true

    @State private var running: Practice?

    private var practice: Practice {
        switch kind {
        case .smallCirculation:
            return PracticeLibrary.smallCirculation(rounds: rounds, pace: pace, naming: naming)
        case .standingRoot:
            return PracticeLibrary.standingRoot(minutes: standMinutes, naming: naming)
        case .openSit:
            return PracticeLibrary.openSit(minutes: sitMinutes, guidance: guidance, lyingDown: lyingDown)
        case .path:
            return PracticeLibrary.pathStage(stage, minutes: pathMinutes ?? stage.defaultMinutes,
                                             guidance: guidance, lyingDown: lyingDown)
        case .sleep:
            return PracticeLibrary.sleepPractice(openingMinutes: sleepOpening, sleepMinutes: sleepLength,
                                                 lyingDown: lyingDown, rampMinutes: learnedRamp,
                                                 deepSleepPulses: sleepPulses)
        }
    }

    @State private var pathMinutes: Int?
    private var isSitKind: Bool { kind == .openSit || kind == .path || kind == .sleep }
    /// How long the sound takes to ease toward sleep, learned from recent nights on this phone (nil
    /// until there are two nights to go by).
    private var learnedRamp: Double? { SleepLearner.rampMinutes(from: SleepLearner.nights(from: sleepSettles)) }
    private var minutesBinding: Binding<Int> {
        kind == .path
            ? Binding(get: { pathMinutes ?? stage.defaultMinutes }, set: { pathMinutes = $0 })
            : $sitMinutes
    }

    /// In an open sit the guidance choice decides whether the voice speaks, and bells always ring.
    private var speaks: Bool { isSitKind ? guidance != .silent : voiceOn }
    private var rings: Bool { bellOn }
    private var sleeping: Bool { kind == .sleep }
    /// Lying down, the phone goes on the belly to follow the breath.
    private var lying: Bool { isSitKind && lyingDown }

    var body: some View {
        Form {
            Section {
                Text(practice.subtitle)
                LabeledContent("Length", value: sleeping ? Self.hours(practice.minutes) : "About \(practice.minutes) min")
            }

            Section("Session") {
                if isSitKind {
                    Picker("Position", selection: $lyingDown) {
                        Text("Sitting").tag(false)
                        Text("Lying down").tag(true)
                    }
                    .pickerStyle(.segmented)
                    if lyingDown {
                        Text("Lay the phone flat on your belly, screen up, just below the ribs, so it can follow your breathing. Wear your Apple Watch: Orbit starts on it by itself when you begin here, and brings heart rate with it.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        NavigationLink("Try the 2-minute breathing test first") { BreathTestView() }
                    }
                    if sleeping {
                        Stepper(value: $sleepOpening, in: PracticeLibrary.sleepOpeningRange, step: 5) {
                            Text("Meditation: about \(sleepOpening) min")
                        }
                        Stepper(value: $sleepLength, in: PracticeLibrary.sleepRange, step: 15) {
                            Text("Then sleep sound: \(Self.hours(sleepLength))")
                        }
                        Text(sleepNote).font(.footnote).foregroundStyle(.secondary)
                        Toggle("Deep sleep pulses", isOn: $sleepPulses)
                        Text("Made to encourage deep sleep. Once the sound has eased all the way down, soft, slow swells of low noise come and go under it, about one a second, in groups with short gaps between. They fade in over ten minutes, pause for a couple of minutes when you move, and stop before the end. They're quieter than the rest of the sound.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        Toggle("Guide voice", isOn: $sleepVoice)
                        Text("When it's on, the guide says a few quiet lines at the start about the breath sinking lower and the body going soft. Each comes later than the last, and then they stop. Nothing tells you the meditation is over.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        if sleepVoice {
                            NavigationLink {
                                VoicePickerView()
                            } label: {
                                LabeledContent("Voice", value: VoicePickerView.label(for: guideVoice))
                            }
                        }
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
                if !sleeping {
                    Toggle("Gentle coaching", isOn: $coachOn)
                }
            } header: {
                Text("Noticing")
            } footer: {
                if sleeping {
                    Text("The phone feels how still you are, and an Apple Watch adds heart rate. Orbit uses them only to notice when you've settled, so the sound can finish easing down, and to learn how long that usually takes you. Nothing leaves your phone.")
                } else {
                    Text("The phone feels how still you are, and counts your breaths when it rests on your belly. AirPods notice your head drifting. An Apple Watch adds heart rate. Coaching speaks only when a reading calls for it, at most once every 5 minutes. Nothing leaves your phone.")
                }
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
                    voiceOn: sleeping ? sleepVoice : speaks,
                    bellOn: rings && !sleeping,
                    coachOn: coachOn && !sleeping,
                    placement: lying ? .belly : placement,
                    lyingDown: lying,
                    guidance: isSitKind && !sleeping ? guidance : nil,
                    guideVoice: guideVoice,
                    layers: Plus.allowedLayers(Set(saved: soundLayers)),
                    soundLevel: soundLevel
                )
            )
        }
    }
}

extension PracticeSetupView {
    /// "45 min", "1 h", "1 h 15 min".
    static func hours(_ minutes: Int) -> String {
        let h = minutes / 60, m = minutes % 60
        if h == 0 { return "\(m) min" }
        return m == 0 ? "\(h) h" : "\(h) h \(m) min"
    }

    fileprivate var sleepNote: String {
        let pace = learnedRamp != nil
            ? "The meditation doesn't end: from the first minute the sound eases toward sleep, too slowly to notice, at about the pace you've settled on recent nights. If you fall asleep sooner, it follows you."
            : "The meditation doesn't end: from the first minute the sound eases toward sleep, too slowly to notice, taking about as long as the meditation plus 15 minutes. If you fall asleep sooner, it follows you. After a couple of nights, Orbit matches your own pace."
        return pace + " No bells and no taps, the screen goes dark, and the sound fades out over the last 3 minutes and stops by itself."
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
