import SwiftUI
import InstanTrackKit

struct HistoryView: View {
    @Environment(SessionServices.self) private var session
    @Environment(WorkoutService.self) private var workout

    var body: some View {
        let _ = session.store.revision
        let workouts = session.workoutRepository.completedWorkouts()
        let trained = WorkoutInsights.trainedExercises(history: workout.history, catalog: workout.catalog)

        NavigationStack {
            List {
                if workouts.isEmpty {
                    EmptyHint(symbol: "clock", title: "No history yet",
                              message: "Finished workouts show up here automatically.")
                        .listRowBackground(Color.clear)
                } else {
                    Section("Exercises") {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(trained.prefix(12)) { exercise in
                                    NavigationLink(value: exercise) {
                                        Text(exercise.name).font(.subheadline)
                                            .padding(.horizontal, 12).frame(minHeight: 36)
                                            .background(Color(.tertiarySystemFill), in: Capsule())
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                        .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                    }
                    Section("Workouts") {
                        ForEach(workouts) { item in
                            NavigationLink(value: item) { WorkoutRow(workoutSession: item) }
                        }
                    }
                }
            }
            .navigationTitle("History")
            .navigationDestination(for: WorkoutSession.self) { WorkoutDetailView(workoutSession: $0) }
            .navigationDestination(for: ExerciseDefinition.self) { ExerciseHistoryView(exercise: $0) }
        }
    }
}

struct WorkoutRow: View {
    let workoutSession: WorkoutSession
    @Environment(SessionServices.self) private var session
    @Environment(WorkoutService.self) private var workout

    var body: some View {
        let items = session.workoutRepository.performances(for: workoutSession).filter { !$0.sets.isEmpty }
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(workoutSession.focus.displayName).font(.headline)
                Spacer()
                Text(DateText.dayWithWeekday(workoutSession.startedAt)).font(.subheadline).foregroundStyle(.secondary)
            }
            Text(items.compactMap { workout.catalog.exercise(id: $0.entry.resolvedExerciseId)?.name }.joined(separator: " · "))
                .font(.caption).foregroundStyle(.secondary).lineLimit(2)
            Text("\(DateText.duration(workoutSession.elapsed())) · \(items.reduce(0) { $0 + $1.sets.count }) sets")
                .font(.caption).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

struct WorkoutDetailView: View {
    let workoutSession: WorkoutSession
    @Environment(SessionServices.self) private var session
    @Environment(WorkoutService.self) private var workout

    var body: some View {
        let display = session.weightDisplay
        let summary = WorkoutInsights.summary(for: workoutSession, repository: session.workoutRepository,
                                              catalog: workout.catalog, history: workout.history, unit: display.unit)
        let items = session.workoutRepository.performances(for: workoutSession).filter { !$0.sets.isEmpty }
        List {
            Section {
                HStack {
                    StatTile(value: DateText.duration(summary.duration), label: "Duration")
                    StatTile(value: "\(summary.setCount)", label: "Sets")
                    StatTile(value: "\(Int(display.unit.fromKilograms(summary.volume)).formatted())", label: "Volume \(display.unit.symbol)")
                }
            }
            ForEach(items, id: \.entry.id) { item in
                if let exercise = workout.catalog.exercise(id: item.entry.resolvedExerciseId) {
                    Section {
                        ForEach(item.sets) { set in
                            HStack {
                                Text("Set \(set.setNumber)").foregroundStyle(.secondary)
                                Spacer()
                                Text(display.set(set.asLoggedSet, exercise: exercise)).monospacedDigit()
                            }
                        }
                        if item.entry.conversionUsed, let source = item.entry.sourceExerciseId.flatMap(workout.catalog.exercise(id:)) {
                            Text("Switched from \(source.name) – start weight was estimated.")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        NavigationLink("\(exercise.name) history") { ExerciseHistoryView(exercise: exercise) }
                            .font(.subheadline)
                    } header: {
                        Text(exercise.name)
                    }
                }
            }
        }
        .navigationTitle("\(workoutSession.focus.displayName) · \(DateText.day(workoutSession.startedAt))")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct ExerciseHistoryView: View {
    let exercise: ExerciseDefinition
    @Environment(SessionServices.self) private var session
    @Environment(WorkoutService.self) private var workout

    var body: some View {
        let display = session.weightDisplay
        let history = HistoryEngine.history(for: exercise.id, in: workout.history)
            .filter { $0.workoutId != workout.session?.id }
        let bests = HistoryEngine.personalBests(for: exercise.id, in: history)
        List {
            if history.isEmpty {
                EmptyHint(symbol: "clock", title: "No history yet", message: "We'll remember this one for next time.")
                    .listRowBackground(Color.clear)
            } else {
                Section {
                    HStack {
                        StatTile(value: "\(history.count)", label: "Workouts")
                        StatTile(value: history.first?.topSet.map { display.set($0, exercise: exercise) } ?? "–", label: "Last")
                    }
                    HStack {
                        StatTile(value: bests.heaviestSet.map { display.set($0, exercise: exercise) } ?? "–", label: "Heaviest")
                        StatTile(value: bests.estimatedOneRepMax.map { display.withUnit($0) } ?? "–", label: "Est. 1RM")
                    }
                } footer: {
                    Text("Estimated 1RM uses the Epley formula and is only an estimate.")
                }
                ForEach(history) { performance in
                    Section(DateText.dayWithWeekday(performance.date)) {
                        FlowSets(sets: performance.sets, exercise: exercise, display: display)
                            .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                    }
                }
            }
        }
        .navigationTitle(exercise.name)
        .navigationBarTitleDisplayMode(.inline)
    }
}
