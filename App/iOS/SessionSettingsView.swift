import SwiftUI

/// Every setting of the practice that's running, opened from the settings button during a session.
/// The session, its clock, sound and sensors keep going while this is open, and each change takes
/// effect at once. The few that can't change midway are shown too, with the reason.
struct SessionSettingsView: View {
    let player: SessionPlayer
    let options: SessionOptions
    @Binding var coachOn: Bool
    var onDone: () -> Void

    @AppStorage(Prefs.rounds) private var rounds = 6
    @AppStorage(Prefs.pace) private var pace: OrbitPace = .steady
    @AppStorage(Prefs.naming) private var naming: PointNaming = .traditional
    @AppStorage(Prefs.voice) private var voiceOn = true
    @AppStorage(Prefs.bell) private var bellOn = true
    @AppStorage(Prefs.standMinutes) private var standMinutes = 8
    @AppStorage(Prefs.guideVoice) private var guideVoice = ""
    @AppStorage(Prefs.sitMinutes) private var sitMinutes = 30
    @AppStorage(Prefs.guidance) private var guidance: Guidance = .asNeeded
    @AppStorage(Prefs.soundLayers) private var soundLayers = SoundLayer.defaults.saved
    @AppStorage(Prefs.sleepOpening) private var sleepOpening = 10
    @AppStorage(Prefs.sleepLength) private var sleepLength = 60
    @AppStorage(Prefs.sleepSettles) private var sleepSettles = ""
    @AppStorage(Prefs.sleepVoice) private var sleepVoice = false

    @AppStorage(Prefs.stayAwake) private var stayAwake = false
    @AppStorage(Prefs.phoneTaps) private var tapsOn = true
    @Environment(WatchLink.self) private var watch

    @State private var pathMinutes: Int
    @State private var message: String?
    /// Set while a refused change is put back, so putting it back isn't taken as a new change.
    @State private var reverting = false

    init(player: SessionPlayer, options: SessionOptions, coachOn: Binding<Bool>, onDone: @escaping () -> Void) {
        self.player = player
        self.options = options
        self._coachOn = coachOn
        self.onDone = onDone
        _pathMinutes = State(initialValue: max(5, player.practice.minutes))
    }

    private var kind: Practice.Kind { player.practice.kind }
    private var sleeping: Bool { kind == .sleep }
    private var isSitKind: Bool { kind == .openSit || kind == .path || kind == .sleep }

    var body: some View {
        Form {
            if let message {
                Section {
                    Label(message, systemImage: "info.circle")
                        .foregroundStyle(.secondary)
                }
            }

            Section {
                practiceRows
            } header: {
                Text(player.practice.title)
            } footer: {
                Text("Changes take effect at once. The session keeps running while this is open.")
            }

            Section("Voice") {
                voiceRows
            }

            Section("Sound") {
                NavigationLink {
                    SoundSettingsView()
                } label: {
                    LabeledContent("Background sound", value: SoundSettingsView.summary(soundLayers))
                }
                if sleeping {
                    fixed("Bells", value: "Off",
                          reason: "Sleep has no bells, so nothing in it can wake you.")
                    fixed("Taps on the phone", value: "Off",
                          reason: "Sleep never taps you, so nothing wakes you.")
                } else {
                    Toggle("Bells", isOn: $bellOn)
                    VStack(alignment: .leading, spacing: 4) {
                        Toggle("Taps on the phone", isOn: $tapsOn)
                        Text(!tapsOn && !bellOn && !player.voiceOn
                             ? "With bells, voice and taps all off, nothing marks the end. The clock on screen shows the time left."
                             : "A soft tap at each point and when your time is up.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }

            Section {
                if player.practice.allowsCoaching {
                    Toggle("Gentle coaching", isOn: $coachOn)
                } else {
                    fixed("Gentle coaching", value: "Off",
                          reason: sleeping ? "Sleep never speaks up from your readings, so nothing wakes you."
                                           : "This practice stays quiet, so coaching can't speak in it.")
                }
                if isSitKind {
                    fixed("Position", value: options.lyingDown ? "Lying down" : "Sitting",
                          reason: "Set when the session started: the phone has already learned how it lies and how you breathe this way. End the session to change it.")
                }
                if sleeping {
                    fixed("Stay-awake taps", value: "Off",
                          reason: "Sleep never taps you, so nothing wakes you.")
                } else {
                    VStack(alignment: .leading, spacing: 4) {
                        Toggle("Stay-awake taps", isOn: $stayAwake)
                        Text(watch.isLive
                             ? "If your head drops suddenly with AirPods in, or your wrist slumps after a long still spell, the Watch taps softly, then more firmly if nothing changes."
                             : "Taps come on the Apple Watch, and it isn't sending readings right now, so none can reach you.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
                fixed("Where's your phone", value: options.placement.label,
                      reason: "Set when the session started, because the phone's readings depend on where it is.")
                fixed("Voice commands", value: player.listens ? "On" : "Off",
                      reason: "Turn them on or off before a session starts, because the microphone is set up together with the sound.")
            } header: {
                Text("Noticing")
            }
        }
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") { onDone() }
            }
        }
        .onChange(of: rounds) { old, _ in rebuild { rounds = old } }
        .onChange(of: pace) { old, _ in rebuild { pace = old } }
        .onChange(of: naming) { old, _ in rebuild { naming = old } }
        .onChange(of: standMinutes) { old, _ in rebuild { standMinutes = old } }
        .onChange(of: sitMinutes) { old, _ in rebuild { sitMinutes = old } }
        .onChange(of: pathMinutes) { old, _ in rebuild { pathMinutes = old } }
        .onChange(of: sleepOpening) { old, _ in rebuild { sleepOpening = old } }
        .onChange(of: sleepLength) { old, _ in rebuild { sleepLength = old } }
        .onChange(of: guidance) { old, _ in
            rebuild { guidance = old }
            if kind == .openSit || kind == .path { player.voiceOn = guidance != .silent }
        }
        .onChange(of: voiceOn) { _, on in
            if !isSitKind { player.voiceOn = on }
        }
        .onChange(of: sleepVoice) { _, on in
            if sleeping { player.voiceOn = on }
        }
        .onChange(of: guideVoice) { _, saved in player.setGuideVoice(saved) }
    }

    @ViewBuilder
    private var practiceRows: some View {
        switch kind {
        case .smallCirculation:
            Stepper("Rounds: \(rounds)", value: $rounds, in: 1...20)
            Picker("Pace", selection: $pace) {
                ForEach(OrbitPace.allCases) { Text($0.label).tag($0) }
            }
            Picker("Point names", selection: $naming) {
                ForEach(PointNaming.allCases) { Text($0.label).tag($0) }
            }
        case .standingRoot:
            Stepper("Minutes: \(standMinutes)", value: $standMinutes, in: 5...30)
            Picker("Point names", selection: $naming) {
                ForEach(PointNaming.allCases) { Text($0.label).tag($0) }
            }
        case .openSit, .path:
            if kind == .path {
                Stepper(value: $pathMinutes, in: 5...120, step: 5) { Text("Length: \(pathMinutes) min") }
            } else {
                Stepper(value: $sitMinutes, in: 5...120, step: 5) { Text("Length: \(sitMinutes) min") }
            }
            Picker("Guidance", selection: $guidance) {
                ForEach(Guidance.allCases) { Text($0.label).tag($0) }
            }
            Text(guidance.note(bells: bellOn, taps: tapsOn)).font(.footnote).foregroundStyle(.secondary)
        case .sleep:
            Stepper(value: $sleepOpening, in: PracticeLibrary.sleepOpeningRange, step: 5) {
                Text("Meditation: about \(sleepOpening) min")
            }
            Stepper(value: $sleepLength, in: PracticeLibrary.sleepRange, step: 15) {
                Text("Then sleep sound: \(PracticeSetupView.hours(sleepLength))")
            }
            Text("A new length changes only what's ahead. The sound stays exactly where it is now and carries on easing from there.")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var voiceRows: some View {
        if sleeping {
            Toggle("Guide voice", isOn: $sleepVoice)
        } else if !isSitKind {
            Toggle("Voice", isOn: $voiceOn)
        }
        if (sleeping && sleepVoice) || (!sleeping && (isSitKind ? guidance != .silent : voiceOn)) {
            NavigationLink {
                VoicePickerView()
            } label: {
                LabeledContent("Guide voice", value: VoicePickerView.label(for: guideVoice))
            }
        }
        if isSitKind && !sleeping && guidance == .silent {
            Text("Silent has no voice. Pick another guidance above to hear the guide.")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }

    /// A setting that can't change midway: shown with its value and why.
    private func fixed(_ title: String, value: String, reason: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            LabeledContent(title, value: value)
            Text(reason).font(.footnote).foregroundStyle(.secondary)
        }
    }

    /// Rebuild the practice from the settings and swap it in. If it can't be (say a new length is
    /// shorter than the time already spent), put the setting back and say why.
    private func rebuild(revert: @escaping () -> Void) {
        if reverting {
            reverting = false
            return
        }
        let stage = PathStage(rawValue: player.practice.pathStage) ?? .setDown
        let built = PracticeBuilder(kind: kind, stage: stage, rounds: rounds, pace: pace, naming: naming,
                                    standMinutes: standMinutes, sitMinutes: sitMinutes, pathMinutes: pathMinutes,
                                    guidance: guidance, lyingDown: options.lyingDown, sleepOpening: sleepOpening,
                                    sleepLength: sleepLength, sleepSettles: sleepSettles).practice
        if let reason = player.replacePractice(built) {
            message = reason
            reverting = true
            revert()
        } else {
            message = nil
        }
    }
}
