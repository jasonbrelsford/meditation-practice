import SwiftData
import SwiftUI

/// The Deepening path: seven guided sits, each opening after some practice with the one before.
struct PathView: View {
    @Query(sort: \SessionRecord.date, order: .reverse) private var records: [SessionRecord]
    @AppStorage(Prefs.pathAllOpen) private var allOpen = false

    private var progress: PathProgress {
        PathProgress(
            sits: records.filter { $0.pathStage > 0 }.map {
                PathProgress.Sit(stage: $0.pathStage,
                                 completed: $0.setSeconds > 0 ? $0.seconds / $0.setSeconds : 0,
                                 rating: $0.rating)
            },
            allOpen: allOpen
        )
    }

    var body: some View {
        List {
            Section {
                Text("Seven sits that build on each other. Each one adds a step to the one before. A stage opens after three sits of the previous one, at least two of them rated 3 or more.")
            }
            Section("Stages") {
                let progress = self.progress
                ForEach(PathStage.allCases) { stage in
                    if progress.isOpen(stage) {
                        NavigationLink {
                            PracticeSetupView(kind: .path, stage: stage)
                        } label: {
                            StageRow(stage: stage, sits: progress.countingSits(for: stage).count, open: true)
                        }
                    } else {
                        StageRow(stage: stage, sits: 0, open: false)
                    }
                }
            }
            Section {
                Toggle("Open every stage now", isOn: $allOpen)
            } footer: {
                Text("These are exercises for attention and imagination. Their order is adapted from a 1983 US Army paper on meditation training; the words are Orbit's own. They make no claims about the brain, health, or anything beyond your own experience.")
            }
        }
        .navigationTitle("The Deepening path")
    }
}

private struct StageRow: View {
    let stage: PathStage
    let sits: Int
    let open: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Text("\(stage.rawValue)")
                .font(.headline.monospacedDigit())
                .frame(width: 28, height: 28)
                .background(Circle().fill(open ? Color.accentColor.opacity(0.2) : Color.secondary.opacity(0.12)))
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(stage.title).font(.headline)
                    if !open { Image(systemName: "lock.fill").font(.caption).foregroundStyle(.secondary) }
                }
                Text(stage.summary).font(.subheadline).foregroundStyle(.secondary)
                if open {
                    Text(sits == 0 ? "\(stage.defaultMinutes) min" : "\(stage.defaultMinutes) min · \(sits) sit\(sits == 1 ? "" : "s")")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, 2)
        .opacity(open ? 1 : 0.6)
    }
}
