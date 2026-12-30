import AVFoundation
import Observation
import SwiftUI

/// Pick the guide's voice. Each recorded voice has a play button for a short sample;
/// the phone's own voice is always the last choice.
struct VoicePickerView: View {
    @AppStorage(Prefs.guideVoice) private var guideVoice = ""
    @State private var sampler = VoiceSampler()
    @State private var showPlus = false
    private var store: OrbitStore { OrbitStore.shared }

    /// What the setup screen shows for the saved choice.
    static func label(for saved: String) -> String {
        guard let id = VoicePlayer.resolve(saved) else { return "Phone voice" }
        return VoiceLines.voices.first { $0.id == id }?.name ?? "Phone voice"
    }

    private var selected: String {
        VoicePlayer.resolve(guideVoice) ?? GuideVoice.phone
    }

    var body: some View {
        List {
            Section {
                ForEach(VoicePlayer.installedVoices) { voice in
                    row(id: voice.id, name: voice.name, note: voice.note)
                }
                row(id: GuideVoice.phone, name: "Phone voice", note: "The best voice installed on this iPhone")
            } footer: {
                Text((store.isPlus ? "" : "Pandora and the phone voice are free; the others come with Orbit Plus. You can play a sample of any voice. ") + "The guide voices are computer-generated. For a better phone voice, download an Enhanced or Premium English voice in Settings > Accessibility > Spoken Content > Voices.")
            }
        }
        .navigationTitle("Guide voice")
        .sheet(isPresented: $showPlus) { NavigationStack { PlusView() } }
        .onDisappear { sampler.stop() }
    }

    private func row(id: String, name: String, note: String) -> some View {
        HStack(spacing: 12) {
            Button {
                if id == GuideVoice.phone || Plus.allows(voice: id, plus: store.isPlus) {
                    guideVoice = id
                } else {
                    showPlus = true
                }
            } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(name).foregroundStyle(.primary)
                        Text(note).font(.footnote).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if id != GuideVoice.phone && !Plus.allows(voice: id, plus: store.isPlus) {
                        Image(systemName: "lock.fill").font(.footnote).foregroundStyle(.secondary)
                            .accessibilityLabel("Orbit Plus")
                    }
                    if selected == id {
                        Image(systemName: "checkmark").foregroundStyle(.tint)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(selected == id ? .isSelected : [])

            Button {
                sampler.toggle(id)
            } label: {
                Image(systemName: sampler.playing == id ? "stop.circle.fill" : "play.circle.fill")
                    .font(.title2)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(sampler.playing == id ? "Stop sample of \(name)" : "Play sample of \(name)")
        }
    }
}

/// Plays a short sample of a voice: the first line of a session.
@MainActor
@Observable
final class VoiceSampler {
    private(set) var playing: String?
    @ObservationIgnored private var player: VoicePlayer?
    @ObservationIgnored private var watch: Task<Void, Never>?

    static let sampleClip = "intro_settle"

    nonisolated init() {}

    func toggle(_ id: String) {
        if playing == id {
            stop()
            return
        }
        stop()
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
        try? AVAudioSession.sharedInstance().setActive(true)
        let player = VoicePlayer(voice: id == GuideVoice.phone ? nil : id)
        self.player = player
        playing = id
        player.play([Self.sampleClip], after: 0)
        watch = Task { @MainActor [weak self] in
            // Clear the play button once the sample ends.
            try? await Task.sleep(for: .milliseconds(400))
            while !Task.isCancelled, player.isPlaying {
                try? await Task.sleep(for: .milliseconds(250))
            }
            guard let self, !Task.isCancelled, self.playing == id else { return }
            self.playing = nil
        }
    }

    func stop() {
        watch?.cancel()
        watch = nil
        player?.stop()
        player = nil
        playing = nil
    }
}
