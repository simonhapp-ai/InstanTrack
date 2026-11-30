import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit
import InstanTrackKit

@main
struct InstanTrackWidgetsBundle: WidgetBundle {
    var body: some Widget {
        WorkoutStatusWidget()
        WorkoutLiveActivityWidget()
    }
}

// MARK: - Home screen widget (one small use case)

struct WorkoutStatusEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetWorkoutSnapshot
}

struct WorkoutStatusProvider: TimelineProvider {
    func placeholder(in context: Context) -> WorkoutStatusEntry {
        WorkoutStatusEntry(date: .now, snapshot: WidgetWorkoutSnapshot(isActive: true, state: .placeholder))
    }

    func getSnapshot(in context: Context, completion: @escaping (WorkoutStatusEntry) -> Void) {
        completion(WorkoutStatusEntry(date: .now, snapshot: context.isPreview
            ? WidgetWorkoutSnapshot(isActive: true, state: .placeholder)
            : WidgetWorkoutSnapshot.load(from: SharedConfiguration.sharedDefaults)))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<WorkoutStatusEntry>) -> Void) {
        let entry = WorkoutStatusEntry(date: .now, snapshot: WidgetWorkoutSnapshot.load(from: SharedConfiguration.sharedDefaults))
        // The app reloads timelines on every change; this is only a safety refresh.
        completion(Timeline(entries: [entry], policy: .after(.now.addingTimeInterval(30 * 60))))
    }
}

struct WorkoutStatusWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "WorkoutStatusWidget", provider: WorkoutStatusProvider()) { entry in
            WorkoutStatusWidgetView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Training")
        .description("Training starten oder aktuellen Satz sehen.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct WorkoutStatusWidgetView: View {
    let entry: WorkoutStatusEntry

    var body: some View {
        if entry.snapshot.isActive, let state = entry.snapshot.state, state.setNumber > 0 {
            VStack(alignment: .leading, spacing: 4) {
                Text(state.exerciseName.uppercased())
                    .font(.caption.weight(.bold)).foregroundStyle(.secondary).lineLimit(1)
                Text(state.todayText).font(.title2.weight(.semibold)).monospacedDigit().minimumScaleFactor(0.6)
                Text(state.setProgressText).font(.subheadline)
                Spacer(minLength: 0)
                if !state.lastPerformance.isEmpty {
                    Text("Zuletzt \(state.lastPerformance)").font(.caption).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .widgetURL(SharedConfiguration.workoutURL)
            .accessibilityElement(children: .combine)
        } else {
            VStack(alignment: .leading, spacing: 8) {
                Image(systemName: "figure.strengthtraining.traditional").font(.title2).foregroundStyle(.tint)
                Spacer(minLength: 0)
                Text("TRAINING\nSTARTEN").font(.headline.weight(.bold))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .widgetURL(SharedConfiguration.startWorkoutURL)
            .accessibilityLabel("Training starten")
        }
    }
}

// MARK: - Live Activity (Lock Screen + Dynamic Island)

struct WorkoutLiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: WorkoutActivityAttributes.self) { context in
            LockScreenWorkoutView(state: context.state)
                .padding(16)
                .activityBackgroundTint(Color.black.opacity(0.75))
                .activitySystemActionForegroundColor(.white)
                .widgetURL(SharedConfiguration.workoutURL)
        } dynamicIsland: { context in
            let state = context.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(state.exerciseName).font(.headline).lineLimit(1)
                        Text(state.setProgressText).font(.caption).foregroundStyle(.secondary)
                    }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    WorkoutTimerText(state: state).font(.headline.monospacedDigit())
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 8) {
                        HStack {
                            if !state.lastPerformance.isEmpty {
                                Text("Zuletzt \(state.lastPerformance)").foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text("Heute \(state.todayText)").fontWeight(.semibold)
                        }
                        .font(.subheadline.monospacedDigit())
                        QuickActionRow(state: state)
                    }
                }
            } compactLeading: {
                Text(state.setNumber > 0 ? "\(state.setNumber)/\(state.plannedSets)" : "–")
                    .font(.caption.weight(.semibold)).monospacedDigit()
            } compactTrailing: {
                Text(state.todayText).font(.caption.monospacedDigit()).lineLimit(1)
            } minimal: {
                Image(systemName: "figure.strengthtraining.traditional")
            }
            .widgetURL(SharedConfiguration.workoutURL)
        }
    }
}

struct LockScreenWorkoutView: View {
    let state: WorkoutActivityState

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(state.exerciseName.uppercased()).font(.headline.weight(.bold)).lineLimit(1)
                Spacer()
                WorkoutTimerText(state: state).font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
            }
            if state.setNumber > 0 {
                HStack(alignment: .lastTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(state.setProgressText).font(.caption).foregroundStyle(.secondary)
                        Text(state.todayText).font(.title.weight(.semibold)).monospacedDigit()
                    }
                    Spacer()
                    if !state.lastPerformance.isEmpty {
                        VStack(alignment: .trailing, spacing: 2) {
                            Text("Zuletzt").font(.caption).foregroundStyle(.secondary)
                            Text(state.lastPerformance).font(.headline).monospacedDigit()
                        }
                    }
                }
                .accessibilityElement(children: .combine)
                QuickActionRow(state: state)
            } else {
                Text("Öffne die App und wähle deine erste Übung.").font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .foregroundStyle(.white)
    }
}

/// Glanceable quick actions only – precise input happens in the app.
/// On a locked device the system may require authentication before buttons run.
struct QuickActionRow: View {
    let state: WorkoutActivityState

    var body: some View {
        HStack(spacing: 8) {
            Button(intent: CompleteSetIntent()) {
                Label("Fertig", systemImage: "checkmark").frame(maxWidth: .infinity)
            }
            .tint(.orange)
            .accessibilityLabel("Satz \(state.setNumber) fertig")
            if !state.weightText.isEmpty {
                Button(intent: IncreaseWeightIntent()) {
                    Text("+\(state.stepText)").frame(maxWidth: .infinity)
                }
                .accessibilityLabel("Plus \(state.stepText) \(state.unitSymbol)")
            }
            Button(intent: RepeatSetIntent()) {
                Image(systemName: "arrow.counterclockwise").frame(maxWidth: .infinity)
            }
            .accessibilityLabel("Letzten Satz wiederholen")
            Button(intent: NextExerciseIntent()) {
                Image(systemName: "forward.end").frame(maxWidth: .infinity)
            }
            .accessibilityLabel("Nächste Übung")
        }
        .buttonStyle(.bordered)
        .font(.subheadline.weight(.semibold))
    }
}

struct WorkoutTimerText: View {
    let state: WorkoutActivityState

    var body: some View {
        if state.isPaused {
            Text(Self.clock(state.pausedElapsed)).accessibilityLabel("Pausiert")
        } else {
            Text(timerInterval: state.timerStart...Date.distantFuture, countsDown: false)
                .multilineTextAlignment(.trailing)
                .frame(maxWidth: 80, alignment: .trailing)
        }
    }

    static func clock(_ interval: TimeInterval) -> String {
        let total = max(0, Int(interval))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
