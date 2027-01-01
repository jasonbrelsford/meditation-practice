import SwiftUI
import SwiftData

struct HomeView: View {
    @Query(sort: \SessionRecord.date, order: .reverse) private var records: [SessionRecord]

    var body: some View {
        NavigationStack {
            List {
                SharingOffer(sessions: records.count)
                Section {
                    NavigationLink {
                        PracticeSetupView(kind: .smallCirculation)
                    } label: {
                        PracticeRow(
                            title: "Small Circulation",
                            subtitle: "A guided loop around the points, then gather and sink.",
                            symbol: "circle.dotted.circle"
                        )
                    }
                    NavigationLink {
                        PracticeSetupView(kind: .openSit)
                    } label: {
                        PracticeRow(
                            title: "Open Sit",
                            subtitle: "Sit up to two hours, with full, light or no voice, and keep going after.",
                            symbol: "timer"
                        )
                    }
                    NavigationLink {
                        PracticeSetupView(kind: .sleep)
                    } label: {
                        PracticeRow(
                            title: "Sleep",
                            subtitle: "A short meditation, then sound that eases toward sleep for 15 minutes to 3 hours. Nothing in it will wake you.",
                            symbol: "moon.zzz"
                        )
                    }
                    PlusLink {
                        PathView()
                    } label: {
                        PracticeRow(
                            title: "The Deepening path",
                            subtitle: "Seven guided sits that build on each other, from setting worries down to picturing a day ahead.",
                            symbol: "stairs"
                        )
                    }
                    NavigationLink {
                        PracticeSetupView(kind: .standingRoot)
                    } label: {
                        PracticeRow(
                            title: "Standing Root",
                            subtitle: "Stand like a tree and pour your weight into the soles.",
                            symbol: "figure.stand"
                        )
                    }
                } header: {
                    Text("Practices")
                }

                Section {
                    NavigationLink {
                        FollowAlongView()
                    } label: {
                        PracticeRow(
                            title: "Follow your own recording",
                            subtitle: "Play a teacher's recording you own and the ball follows the points.",
                            symbol: "waveform"
                        )
                    }
                } header: {
                    Text("Your audio")
                }

                Section {
                    NavigationLink {
                        BreathTestView()
                    } label: {
                        PracticeRow(
                            title: "Breathing test",
                            subtitle: "Lie down with the phone on your belly for two minutes and see if it counts your breaths.",
                            symbol: "lungs"
                        )
                    }
                } header: {
                    Text("Try it")
                }

                Section {
                    if records.isEmpty {
                        Text("Your sessions will show here.")
                            .foregroundStyle(.secondary)
                    } else {
                        StreakRow(records: records)
                        PlusLink { PatternsView() } label: { Text("Your patterns") }
                        ForEach(records.prefix(20)) { record in
                            HistoryRow(record: record)
                        }
                    }
                } header: {
                    Text("History")
                }

                Section {
                    NavigationLink("Background sound") { SoundSettingsView() }
                    PlusLink { VoiceCommandsView() } label: { Text("Voice commands") }
                    NavigationLink {
                        PlusView()
                    } label: {
                        LabeledContent("Orbit Plus", value: OrbitStore.shared.isPlus ? "On" : "")
                    }
                    if OrbitSharing.isOpen {
                        NavigationLink {
                            SharingView()
                        } label: {
                            LabeledContent("Help improve Orbit", value: OrbitSharing.learnings.isSharing ? "Sharing" : "Off")
                        }
                    }
                    NavigationLink("About this practice and safety") { AboutView() }
                }
            }
            .navigationTitle("Practice")
        }
    }
}

private struct PracticeRow: View {
    let title: String
    let subtitle: String
    let symbol: String

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: symbol)
                .font(.title2)
                .foregroundStyle(.tint)
                .frame(width: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(subtitle).font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }
}

private struct StreakRow: View {
    let records: [SessionRecord]

    var body: some View {
        let days = Set(records.map { Calendar.current.startOfDay(for: $0.date) })
        let minutes = Int(records.reduce(0) { $0 + $1.seconds } / 60)
        HStack {
            Label("\(streak(days)) day streak", systemImage: "flame")
            Spacer()
            Text("\(minutes) min total").foregroundStyle(.secondary)
        }
    }

    private func streak(_ days: Set<Date>) -> Int {
        var count = 0
        var day = Calendar.current.startOfDay(for: .now)
        if !days.contains(day) {
            guard let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: day) else { return 0 }
            day = yesterday
        }
        while days.contains(day) {
            count += 1
            guard let previous = Calendar.current.date(byAdding: .day, value: -1, to: day) else { break }
            day = previous
        }
        return count
    }
}

private struct HistoryRow: View {
    let record: SessionRecord

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(record.practiceTitle).font(.subheadline.weight(.semibold))
                Spacer()
                Text(record.date, format: .dateTime.month().day().hour().minute())
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 12) {
                Text("\(Int(record.seconds / 60)) min")
                if let still = record.stillShare {
                    Text("Still \(Int(still * 100))%")
                }
                if let bpm = record.breathsPerMinute {
                    Text(String(format: "%.1f breaths/min", bpm))
                }
                if let start = record.startHeartRate, let end = record.endHeartRate {
                    Text("HR \(Int(start))→\(Int(end))")
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }
}
