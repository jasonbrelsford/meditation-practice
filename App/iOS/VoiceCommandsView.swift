import SwiftUI

/// Turn voice commands on or off, see what you can say, and review what you told Orbit you liked
/// or didn't want.
struct VoiceCommandsView: View {
    @AppStorage(Prefs.voiceCommands) private var enabled = false
    @AppStorage(Prefs.voiceFeedback) private var feedbackJSON = ""
    @State private var problem: String?

    private var feedback: [VoiceFeedback] { VoiceFeedbackStore.load(feedbackJSON) }

    var body: some View {
        Form {
            Section {
                Toggle("Listen for voice commands", isOn: Binding(
                    get: { enabled },
                    set: { on in
                        if on {
                            Task {
                                let ok = await VoiceListener.requestPermission()
                                enabled = ok
                                problem = ok ? nil : "Orbit needs the microphone and speech recognition. You can allow them in Settings > Orbit."
                            }
                        } else {
                            enabled = false
                        }
                    }
                ))
                if let problem { Text(problem).font(.footnote).foregroundStyle(.orange) }
            } footer: {
                Text("During a sit, Orbit listens for a few short commands. Speech is recognised on this iPhone only. No audio is saved or sent. A soft tone tells you a command was heard. Speak toward the phone: with Bluetooth headphones, Orbit uses the phone's microphone so the headphones keep their full sound.")
            }
            Section("What you can say") {
                ForEach(VoiceCommand.help, id: \.say) { item in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.say)
                        Text(item.does).font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }
            Section {
                if feedback.isEmpty {
                    Text("Nothing yet.").foregroundStyle(.secondary)
                }
                ForEach(feedback.reversed()) { item in
                    LabeledContent(item.change, value: item.liked ? "Liked" : "Didn't want")
                }
                if !feedback.isEmpty {
                    Button("Clear all", role: .destructive) { feedbackJSON = "" }
                }
            } header: {
                Text("What you told Orbit")
            } footer: {
                Text("Orbit doesn't repeat a guide line you said you didn't want. Clear this list to start fresh.")
            }
        }
        .navigationTitle("Voice commands")
    }
}

enum VoiceFeedbackStore {
    static func load(_ json: String) -> [VoiceFeedback] {
        guard let data = json.data(using: .utf8),
              let list = try? JSONDecoder().decode([VoiceFeedback].self, from: data) else { return [] }
        return list
    }

    static func adding(_ item: VoiceFeedback, to json: String) -> String {
        let list = Array((load(json) + [item]).suffix(100))
        guard let data = try? JSONEncoder().encode(list), let text = String(data: data, encoding: .utf8) else { return json }
        return text
    }

    /// Guide lines this person said they didn't want, unless they liked them later.
    static func mutedCoachKinds(_ json: String) -> Set<String> {
        var muted: Set<String> = []
        for item in load(json) where item.kind.hasPrefix("coach:") {
            let key = String(item.kind.dropFirst(6))
            if item.liked { muted.remove(key) } else { muted.insert(key) }
        }
        return muted
    }
}
