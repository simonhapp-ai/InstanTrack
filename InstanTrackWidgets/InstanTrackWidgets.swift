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

/// Brand colours of the app (the widget has no access to the app's Theme).
enum WidgetColors {
    static let accent = Color(red: 1.0, green: 0.45, blue: 0.1)
    static let accentEdge = Color(red: 0.78, green: 0.31, blue: 0.0)
    static let training = Color(red: 0.25, green: 0.75, blue: 1.0)
    static let ready = Color(red: 0.40, green: 0.82, blue: 0.12)
    static let key = Color.white.opacity(0.14)
}

struct WorkoutLiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: WorkoutActivityAttributes.self) { context in
            LockScreenWorkoutView(state: context.state, isStale: context.isStale)
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .activityBackgroundTint(Color.black.opacity(0.8))
                .activitySystemActionForegroundColor(.white)
                .widgetURL(SharedConfiguration.workoutURL)
        } dynamicIsland: { context in
            let state = context.state
            let resting = state.isResting() && !context.isStale
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(state.exerciseName).font(.headline).lineLimit(1)
                        Text(state.setProgressText).font(.caption).foregroundStyle(.secondary)
                    }
                    .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    VStack(alignment: .trailing, spacing: 2) {
                        WorkoutTimerText(state: state).font(.headline.monospacedDigit())
                        Text("Training").font(.caption2).foregroundStyle(.secondary)
                    }
                    .padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 8) {
                        if state.setNumber > 0 {
                            RestRow(state: state, isStale: context.isStale)
                            SetSteppers(state: state)
                            SetActions(state: state)
                        }
                    }
                }
            } compactLeading: {
                Text(state.setNumber > 0 ? "\(state.setNumber)/\(state.plannedSets)" : "–")
                    .font(.caption.weight(.semibold)).monospacedDigit()
                    .foregroundStyle(WidgetColors.accent)
            } compactTrailing: {
                if resting, let start = state.restStartedAt, let end = state.restEndsAt {
                    Text(timerInterval: start...end, countsDown: true)
                        .font(.caption.monospacedDigit()).foregroundStyle(WidgetColors.training)
                        .frame(maxWidth: 44)
                } else {
                    Text(state.todayText).font(.caption.monospacedDigit()).lineLimit(1)
                }
            } minimal: {
                if resting, let start = state.restStartedAt, let end = state.restEndsAt {
                    ProgressView(timerInterval: start...end, countsDown: true) { EmptyView() } currentValueLabel: { EmptyView() }
                        .progressViewStyle(.circular).tint(WidgetColors.training)
                } else {
                    Image(systemName: "figure.strengthtraining.traditional")
                }
            }
            .widgetURL(SharedConfiguration.workoutURL)
            .keylineTint(WidgetColors.accent)
        }
    }
}

/// Lock screen (max. ~160 pt): exercise + set, weight and reps steppers, workout timer + rest
/// timer, "Satz fertig" and "Ändern" (opens the app at the set).
struct LockScreenWorkoutView: View {
    let state: WorkoutActivityState
    var isStale = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(state.exerciseName).font(.headline.weight(.heavy)).lineLimit(1)
                Spacer(minLength: 4)
                if state.setNumber > 0 {
                    Text(state.setProgressText).font(.subheadline.weight(.bold)).monospacedDigit()
                        .foregroundStyle(WidgetColors.accent)
                }
            }
            if state.setNumber > 0 {
                SetSteppers(state: state)
                RestRow(state: state, isStale: isStale)
                SetActions(state: state)
            } else {
                HStack {
                    Label { WorkoutTimerText(state: state) } icon: { Image(systemName: "stopwatch") }
                        .font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                    Spacer()
                }
                Link(destination: SharedConfiguration.workoutURL) {
                    Label("Erste Übung wählen", systemImage: "plus")
                        .font(.subheadline.weight(.bold))
                        .frame(maxWidth: .infinity, minHeight: 34)
                        .background(WidgetColors.accent, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                }
            }
        }
        .foregroundStyle(.white)
    }
}

/// Workout timer always; rest countdown with a bar while resting, "Bereit" afterwards.
struct RestRow: View {
    let state: WorkoutActivityState
    let isStale: Bool

    var body: some View {
        HStack(spacing: 10) {
            Label { WorkoutTimerText(state: state) } icon: { Image(systemName: "stopwatch") }
                .font(.caption.weight(.semibold).monospacedDigit())
                .foregroundStyle(.secondary)
                .fixedSize()
            if let start = state.restStartedAt, let end = state.restEndsAt, end > .now, !isStale {
                HStack(spacing: 6) {
                    Image(systemName: "timer").font(.caption.weight(.bold)).foregroundStyle(WidgetColors.training)
                    ProgressView(timerInterval: start...end, countsDown: false) { EmptyView() } currentValueLabel: { EmptyView() }
                        .tint(WidgetColors.training)
                    Text(timerInterval: start...end, countsDown: true)
                        .font(.caption.weight(.bold).monospacedDigit())
                        .foregroundStyle(WidgetColors.training)
                        .frame(width: 38, alignment: .trailing)
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Pause läuft")
            } else if state.restSeconds != nil || isStale {
                Label("Bereit für Satz \(state.setNumber)", systemImage: "bolt.fill")
                    .font(.caption.weight(.heavy)).foregroundStyle(WidgetColors.ready)
                Spacer(minLength: 0)
            } else if !state.lastPerformance.isEmpty {
                Text("Zuletzt \(state.lastPerformance)").font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
            } else {
                Spacer(minLength: 0)
            }
        }
    }
}

/// − weight + · − reps + : the most common changes without opening the app.
struct SetSteppers: View {
    let state: WorkoutActivityState

    var body: some View {
        HStack(spacing: 8) {
            if !state.weightText.isEmpty {
                stepper(value: state.weightText, unit: state.unitSymbol,
                        minus: DecreaseWeightIntent(), plus: IncreaseWeightIntent(),
                        label: "Gewicht", step: "\(state.stepText) \(state.unitSymbol)")
            }
            stepper(value: "\(state.reps)", unit: state.repsLabel,
                    minus: DecreaseRepsIntent(), plus: IncreaseRepsIntent(), label: "Wiederholungen", step: "1")
        }
    }

    private func stepper(value: String, unit: String, minus: some AppIntent, plus: some AppIntent,
                         label: String, step: String) -> some View {
        HStack(spacing: 0) {
            Button(intent: minus) {
                Image(systemName: "minus").font(.subheadline.weight(.heavy)).frame(width: 34, height: 34)
            }
            .accessibilityLabel("\(label) minus \(step)")
            VStack(spacing: -1) {
                Text(value).font(.title3.weight(.heavy)).monospacedDigit().minimumScaleFactor(0.7)
                Text(unit).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .combine)
            Button(intent: plus) {
                Image(systemName: "plus").font(.subheadline.weight(.heavy)).frame(width: 34, height: 34)
            }
            .accessibilityLabel("\(label) plus \(step)")
        }
        .buttonStyle(.plain)
        .background(WidgetColors.key, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
    }
}

/// "Satz fertig" (logs the prepared set, starts the rest) and "Ändern" (opens the app).
struct SetActions: View {
    let state: WorkoutActivityState

    var body: some View {
        HStack(spacing: 8) {
            Button(intent: CompleteSetIntent()) {
                Label("Satz \(state.setNumber) fertig", systemImage: "checkmark")
                    .font(.subheadline.weight(.heavy))
                    .frame(maxWidth: .infinity, minHeight: 34)
                    .background(WidgetColors.accent, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                    .overlay(alignment: .bottom) {
                        RoundedRectangle(cornerRadius: 11, style: .continuous).fill(WidgetColors.accentEdge)
                            .frame(height: 3).mask(RoundedRectangle(cornerRadius: 11, style: .continuous))
                    }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Satz \(state.setNumber) fertig: \(state.todayText)")
            Button(intent: NextExerciseIntent()) {
                Image(systemName: "forward.end.fill").font(.subheadline.weight(.bold)).frame(width: 40, height: 34)
                    .background(WidgetColors.key, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Nächste Übung")
            Link(destination: SharedConfiguration.editSetURL) {
                Label("Ändern", systemImage: "square.and.pencil")
                    .font(.subheadline.weight(.bold))
                    .padding(.horizontal, 10)
                    .frame(minHeight: 34)
                    .background(WidgetColors.key, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            }
            .accessibilityHint("Öffnet die App beim aktuellen Satz")
        }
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
                .frame(maxWidth: 64, alignment: .leading)
        }
    }

    static func clock(_ interval: TimeInterval) -> String {
        let total = max(0, Int(interval))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
