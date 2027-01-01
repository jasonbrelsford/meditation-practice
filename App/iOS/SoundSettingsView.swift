import SwiftUI

/// Every background sound as its own switch, so people can layer what they like.
struct SoundSettingsView: View {
    @AppStorage(Prefs.soundLayers) private var saved = SoundLayer.defaults.saved
    @AppStorage(Prefs.soundLevel) private var soundLevel = 0.35
    @AppStorage(Prefs.bell) private var bellsOn = true
    @State private var showPlus = false
    private var store: OrbitStore { OrbitStore.shared }

    private var layers: Set<SoundLayer> { Set(saved: saved) }

    private func binding(_ layer: SoundLayer) -> Binding<Bool> {
        Binding(
            get: { layers.contains(layer) },
            set: { isOn in
                var set = layers
                if isOn { set.insert(layer) } else { set.remove(layer) }
                saved = set.saved
            }
        )
    }

    var body: some View {
        Form {
            Section {
                Toggle(isOn: $bellsOn) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Bells")
                        Text("The bell at the start and end of a sit, the bells every 15 minutes in Silent, the bells in the guided practices, and the distant bowls. Off, sits start and end quietly, with a soft tap on the phone at the end unless taps are off.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            } footer: {
                Text("The chord itself has no bell in it: it's held notes that swell, with no strike.")
            }
            Section {
                ForEach(SoundLayer.allCases) { layer in
                    if Plus.allows(layer, plus: store.isPlus) {
                        Toggle(isOn: binding(layer)) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(layer.label)
                                Text(layer.note).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .disabled((layer.needsChord && !layers.contains(.chord)) || (layer == .bowls && !bellsOn))
                    } else {
                        Button { showPlus = true } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(layer.label).foregroundStyle(.primary)
                                    Text(layer.note).font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: "lock.fill").font(.footnote).foregroundStyle(.secondary)
                                    .accessibilityLabel("Orbit Plus")
                            }
                        }
                    }
                }
            } header: {
                Text("Sounds")
            } footer: {
                Text((store.isPlus ? "" : "The default four are free; the others come with Orbit Plus. ") + "Turn on any mix, before or during a sit. The sounds are made live on the phone, so they never loop, and each one fades in or out over a few seconds.")
            }
            Section {
                LabeledContent("Level") {
                    Slider(value: $soundLevel, in: 0.05...1)
                        .frame(maxWidth: 200)
                        .accessibilityLabel("Sound level")
                }
                Button("Back to the default: chord, heartbeat, breath swell and 6 Hz beat") {
                    saved = SoundLayer.defaults.saved
                }
            } footer: {
                Text("Keep the volume low. Don't use the sounds while driving. If you have epilepsy, a hearing condition or a heart condition, check with your doctor first. Rate your sits, and Your patterns will show whether a sound goes with your better sits.")
            }
        }
        .navigationTitle("Background sound")
        .sheet(isPresented: $showPlus) { NavigationStack { PlusView() } }
    }

    /// A short summary for the setup screen, like "Chord, heartbeat, 6 Hz beat".
    static func summary(_ saved: String) -> String {
        let names = SoundLayer.allCases.filter { Set(saved: saved).contains($0) }.map { layer -> String in
            switch layer {
            case .heartbeat: return "heartbeat"
            case .swell: return "breath swell"
            case .beat: return "6 Hz beat"
            default: return layer.label.lowercased()
            }
        }
        guard let first = names.first else { return "None" }
        return ([first.prefix(1).uppercased() + first.dropFirst()] + names.dropFirst()).joined(separator: ", ")
    }
}
