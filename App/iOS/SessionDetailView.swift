import SwiftUI

/// One saved session: what it was, how it went, the settings it used, and a way to do it again.
struct SessionDetailView: View {
    let record: SessionRecord
    @State private var repeating: SessionSetup?
    private var store: OrbitStore { OrbitStore.shared }

    private var start: SessionSetup? { SessionSetup(json: record.setupStart) }
    private var end: SessionSetup? { SessionSetup(json: record.setupEnd) }
    /// Sessions saved before settings were kept: what the record itself says.
    private var older: SessionSetup? {
        SessionSetup.fromOlder(title: record.practiceTitle, sleep: record.sleep, pathStage: record.pathStage,
                               guidance: record.guidance, sound: record.sound, lyingDown: record.lyingDown,
                               setSeconds: record.setSeconds)
    }
    private var settings: SessionSetup? { end ?? start ?? older }
    private var changes: [String] {
        guard let start, let end else { return [] }
        return SessionSetup.changes(from: start, to: end)
    }

    var body: some View {
        List {
            Section {
                LabeledContent("When", value: record.date.formatted(date: .abbreviated, time: .shortened))
                LabeledContent("Time", value: minutes(record.seconds))
                if record.extraSeconds >= 60 {
                    LabeledContent("Past the set time", value: minutes(record.extraSeconds))
                }
                if record.rating > 0 { LabeledContent("How settled", value: "\(record.rating) of 5") }
                if let still = record.stillShare { LabeledContent("Still", value: "\(Int(still * 100))%") }
                if let bpm = record.breathsPerMinute {
                    LabeledContent("Breathing", value: String(format: "%.1f a minute", bpm))
                }
                if let a = record.startHeartRate, let b = record.endHeartRate {
                    LabeledContent("Heart rate", value: "\(Int(a)) to \(Int(b))")
                }
                if !record.note.isEmpty { Text(record.note) }
            } header: {
                Text(record.practiceTitle)
            }

            Section {
                if record.tapsCounted {
                    LabeledContent("Taps on the phone", value: "\(record.phoneTaps)")
                    if record.stayAwakeSent > 0 || start?.stayAwake == true || end?.stayAwake == true {
                        LabeledContent("Stay-awake taps sent", value: "\(record.stayAwakeSent)")
                        LabeledContent("Reached your Watch", value: "\(record.stayAwakeReached)")
                    }
                } else {
                    Text("Taps weren't counted for sessions saved before this update.")
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text("Taps")
            } footer: {
                if record.tapsCounted && record.stayAwakeSent > 0 {
                    Text("A stay-awake tap counts as reached when the Watch says it played it. Orbit can't tell whether you felt it.")
                }
            }

            if let settings {
                Section {
                    ForEach(settings.rows, id: \.label) { row in
                        LabeledContent(row.label, value: row.value)
                    }
                } header: {
                    Text(end != nil && !changes.isEmpty ? "Settings at the end" : "Settings")
                } footer: {
                    if start == nil && end == nil {
                        Text("Only some settings were saved for sessions before this update. Repeat uses your current settings for the rest.")
                    }
                }
                if !changes.isEmpty {
                    Section("Changed during the session") {
                        ForEach(changes, id: \.self) { Text($0) }
                    }
                }
                Section {
                    repeatButton(settings, title: "Repeat this session")
                    if !changes.isEmpty, let start {
                        repeatButton(start, title: "Repeat as it started")
                    }
                } footer: {
                    Text(!changes.isEmpty
                         ? "Repeat this session uses the settings you ended with. Repeat as it started uses the ones you began with. Either opens the practice so you can check them, then tap Begin."
                         : "Opens the practice set up the same way, so you can check it, then tap Begin.")
                }
            }
        }
        .navigationTitle(record.practiceTitle)
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(item: $repeating) { setup in
            // The Deepening path is part of Orbit Plus, here as everywhere.
            if setup.kind == .path && !store.isPlus {
                PlusView()
            } else {
                PracticeSetupView(kind: setup.kind, stage: PathStage(rawValue: setup.pathStage) ?? .setDown,
                                  pathMinutes: setup.pathMinutes)
            }
        }
    }

    private func repeatButton(_ setup: SessionSetup, title: String) -> some View {
        Button {
            setup.apply()
            repeating = setup
        } label: {
            Label(title, systemImage: "arrow.counterclockwise")
        }
    }

    private func minutes(_ seconds: Double) -> String {
        let m = Int((seconds / 60).rounded())
        return m >= 60 ? SessionSetup.hours(m) : "\(m) min"
    }
}
