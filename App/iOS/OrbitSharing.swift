import SwiftUI

/// Opt-in sharing in Orbit: what a session's summary holds, and the screens that ask.
///
/// Off for everyone for now: nothing is shown, kept or sent while `isOpen` is false. Turn it on only
/// once Jason has approved the words in `SharingText` and the new privacy policy is published.
@MainActor
enum OrbitSharing {
    static let isOpen = false
    static let learnings = AppLearnings(app: "orbit", isOpen: isOpen)

    /// Ask once, after this many saved sessions, so people know Orbit before they're asked.
    static let sessionsBeforeAsking = 3

    /// The code word for a practice, like "open-sit" or "path-3".
    static func activity(_ practice: Practice) -> String {
        switch practice.kind {
        case .smallCirculation: return "small-circulation"
        case .standingRoot: return "standing-root"
        case .openSit: return "open-sit"
        case .sleep: return "sleep"
        case .path: return "path-\(practice.pathStage)"
        }
    }

    /// The settings a summary includes. No sensor readings, no notes, nothing typed or spoken.
    static func settings(practice: Practice, options: SessionOptions, bellsOn: Bool, watchOn: Bool,
                         sounds: Set<SoundLayer>) -> [String: AppLearnings.Option] {
        var settings: [String: AppLearnings.Option] = [
            "voice": .one(options.voiceOn ? (VoicePlayer.resolve(options.guideVoice) ?? GuideVoice.phone) : "off"),
            "bells": .one(bellsOn && !practice.isSleep ? "yes" : "no"),
            "watch": .one(watchOn ? "yes" : "no"),
            "sounds": .many(SoundLayer.allCases.filter(sounds.contains).map(\.rawValue)),
        ]
        if practice.isSit { settings["position"] = .one(options.lyingDown ? "lying" : "sitting") }
        if let guidance = options.guidance { settings["guidance"] = .one(guidance.rawValue) }
        return settings
    }
}

/// The words people agree to. Draft, waiting for Jason's approval. If a summary ever holds anything new,
/// change these and the privacy policy first, and ask people again.
enum SharingText {
    static let toggle = "Share how I use Orbit"
    static let why = "Help make the next version better. It's off unless you turn it on, and nothing in Orbit or its price depends on it."

    static let shared = [
        "Which practice you did, how long you set, and how long you stayed",
        "Whether you finished, kept going, stopped early or the app closed, and in which part",
        "Your 1 to 5 rating of how settled it felt, if you gave one",
        "The settings you used: sounds, guide voice, bells, guidance, position, and whether your Apple Watch was on",
        "Orbit's version, and whether it's an iPhone or iPad",
        "Whether it's your first session that week, so we can count people without following anyone",
    ]
    static let never = [
        "Your name, email, location, or anything that identifies you or your phone",
        "Heart rate, breathing, stillness or any other sensor reading",
        "Your notes, your voice, or your own recordings",
    ]
    static let how = "Each summary goes to Brelsford Software by itself. We can't tell who sent it, or that two came from the same person. We use them only to improve our apps, never for ads, and never sell them. They're deleted after six months."
    static let fromNow = "Only sessions you start after turning this on are shared."
    static let under18 = "Under 18? Ask a parent or guardian before you turn this on."

    static let delete = "Stop sharing and delete what I shared"
    static let deleteNote = "If you delete Orbit first, we can't find your summaries to delete them. They still go after six months."
    static let deleting = "Sharing is off. What you shared will be deleted as soon as you're online."
    static let deleted = "Sharing is off, and what you shared is deleted."

    static let offerTitle = "Help improve Orbit?"
    static let offer = "You can choose to share how you use Orbit, without your name. It's off unless you turn it on."
    static let offerYes = "See what's shared"
    static let offerNo = "No thanks"

    /// Under the rating, for people who share.
    static let ratingShared = "Your rating is shared without your name, because you turned on sharing. Your note stays on this phone."
}

/// The switch, exactly what it shares, and the delete button.
struct SharingView: View {
    private var learnings: AppLearnings { OrbitSharing.learnings }
    @State private var confirmDelete = false
    @State private var justDeleted = false

    var body: some View {
        Form {
            Section {
                Toggle(SharingText.toggle, isOn: Binding(
                    get: { learnings.isSharing },
                    set: { on in
                        justDeleted = false
                        learnings.setSharing(on)
                    }
                ))
            } footer: {
                Text(SharingText.why + " " + SharingText.fromNow + " " + SharingText.under18)
            }
            Section("What's shared") {
                ForEach(SharingText.shared, id: \.self) { Label($0, systemImage: "checkmark") }
            }
            Section {
                ForEach(SharingText.never, id: \.self) { Label($0, systemImage: "xmark") }
            } header: {
                Text("Never shared")
            } footer: {
                Text(SharingText.how)
            }
            if learnings.isSharing || learnings.hasShared || learnings.isDeleting || justDeleted {
                Section {
                    if learnings.isSharing || learnings.hasShared {
                        Button(SharingText.delete, role: .destructive) { confirmDelete = true }
                    }
                    if learnings.isDeleting {
                        Text(SharingText.deleting)
                    } else if justDeleted {
                        Text(SharingText.deleted)
                    }
                } footer: {
                    Text(SharingText.deleteNote)
                }
            }
            Section {
                Link("Privacy policy", destination: Plus.privacyURL)
            }
        }
        .navigationTitle("Help improve Orbit")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { learnings.markOffered() }
        .confirmationDialog("Delete everything you've shared from Orbit?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                justDeleted = true
                Task { await learnings.deleteShared() }
            }
        }
    }
}

/// The one time Orbit asks, as a card on the Home screen. Either answer puts it away for good.
struct SharingOffer: View {
    let sessions: Int
    private var learnings: AppLearnings { OrbitSharing.learnings }

    var body: some View {
        if learnings.shouldOffer, sessions >= OrbitSharing.sessionsBeforeAsking {
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text(SharingText.offerTitle).font(.headline)
                    Text(SharingText.offer).font(.subheadline).foregroundStyle(.secondary)
                }
                NavigationLink(SharingText.offerYes) { SharingView() }
                Button(SharingText.offerNo) { learnings.markOffered() }
            }
        }
    }
}
