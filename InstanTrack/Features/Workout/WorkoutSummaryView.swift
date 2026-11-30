import SwiftUI
import InstanTrackKit

/// Calm summary – the progress itself is the reward. No badges, no fireworks.
struct WorkoutSummaryView: View {
    let summary: WorkoutSummary
    let onDone: () -> Void
    @Environment(SessionServices.self) private var session

    var body: some View {
        let display = session.weightDisplay
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Training geschafft").font(.largeTitle.bold())
                        Text(summary.focus.displayName).font(.title3).foregroundStyle(.secondary)
                    }
                    Card {
                        HStack {
                            StatTile(value: DateText.duration(summary.duration), label: "Dauer")
                            StatTile(value: "\(summary.exerciseCount)", label: "Übungen")
                        }
                        HStack {
                            StatTile(value: "\(summary.setCount)", label: "Sätze")
                            StatTile(value: "\(summary.totalReps)", label: "Wiederholungen")
                        }
                        StatTile(value: "\(Int(display.unit.fromKilograms(summary.volume)).formatted()) \(display.unit.symbol)",
                                 label: "Volumen (Gewicht × Wdh.)")
                    }

                    Card {
                        SectionLabel("Fortschritt")
                        ForEach(summary.lines) { line in
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text(line.exerciseName).font(.headline)
                                    Spacer()
                                    if let delta = line.delta {
                                        Text(delta.text(unit: display.unit))
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(delta.isImprovement ? Theme.positive : .secondary)
                                    } else {
                                        Text("Zum ersten Mal").font(.subheadline).foregroundStyle(.secondary)
                                    }
                                }
                                HStack {
                                    Text("Bester Satz \(line.topSet)").font(.subheadline).monospacedDigit()
                                    Spacer()
                                    if let next = line.nextTime {
                                        Text("Nächstes Mal: \(next)").font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
                                    }
                                }
                            }
                            .accessibilityElement(children: .combine)
                            if line.id != summary.lines.last?.id { Divider() }
                        }
                    }

                    SyncStatusLabel(status: session.sync.status).frame(maxWidth: .infinity)

                    Button("Fertig", action: onDone).buttonStyle(.primary)
                }
                .padding()
            }
            .background(Theme.background)
        }
    }
}
