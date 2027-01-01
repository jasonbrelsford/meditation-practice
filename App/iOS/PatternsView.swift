import SwiftData
import SwiftUI

/// Compares a person's own rated sits: which conditions went with the sits they rated higher.
struct PatternsView: View {
    @Query(sort: \SessionRecord.date, order: .reverse) private var records: [SessionRecord]

    private var computed: PracticePatterns { PracticePatterns(sits: records.filter { !$0.sleep }.map(\.features)) }

    var body: some View {
        List {
            let patterns = computed
            if !patterns.isReady {
                Section {
                    Text("Rate \(PracticePatterns.minimumSits) sits to see patterns. You've rated \(patterns.rated.count) so far.")
                    Text("After each session, pick 1 to 5 for how settled it felt.")
                        .foregroundStyle(.secondary)
                }
            } else {
                Section {
                    if let average = patterns.averageRating {
                        LabeledContent("Average rating", value: String(format: "%.1f of 5", average))
                    }
                    LabeledContent("Rated sits", value: "\(patterns.rated.count)")
                }
                Section {
                    let findings = patterns.findings
                    if findings.isEmpty {
                        Text("No clear differences yet. Try varying the time, sound or position, and keep rating.")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(findings) { finding in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(finding.topic).font(.headline)
                                Text(String(format: "%@: %.1f (%d sits)", finding.better.capitalizedFirst,
                                            finding.betterAverage, finding.betterCount))
                                Text(String(format: "%@: %.1f (%d sits)", finding.other.capitalizedFirst,
                                            finding.otherAverage, finding.otherCount))
                                    .foregroundStyle(.secondary)
                            }
                            .accessibilityElement(children: .combine)
                        }
                    }
                } header: {
                    Text("What went with your better sits")
                } footer: {
                    Text("These compare your own ratings. With only a few sits they can be chance, and they show what went together, not what caused what. They get steadier the more you rate. They're worked out on this phone.")
                }
            }
        }
        .navigationTitle("Your patterns")
    }
}

private extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}
