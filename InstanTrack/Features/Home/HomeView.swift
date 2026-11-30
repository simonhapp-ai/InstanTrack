import SwiftUI
import InstanTrackKit

struct HomeView: View {
    @Environment(AppModel.self) private var model
    @Environment(SessionServices.self) private var session
    @Environment(WorkoutService.self) private var workout
    @State private var steps: Double?
    @State private var activeEnergy: Double?
    @State private var isLoggingWeight = false

    var body: some View {
        let _ = session.store.revision
        let display = session.weightDisplay
        let lastWorkout = session.workoutRepository.completedWorkouts().first

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    header
                    startButton

                    if let lastWorkout {
                        lastWorkoutCard(lastWorkout)
                    } else {
                        Card {
                            EmptyHint(symbol: "figure.strengthtraining.traditional",
                                      title: "No workouts yet",
                                      message: "Start your first workout. We'll remember every set for next time.")
                        }
                    }

                    if let improvement = WorkoutInsights.latestImprovement(
                        repository: session.workoutRepository, catalog: workout.catalog,
                        history: workout.history, unit: display.unit
                    ) {
                        Card {
                            SectionLabel("Progress")
                            HStack {
                                Text(improvement.exerciseName).font(.headline)
                                Spacer()
                                Text(improvement.delta?.text(unit: display.unit) ?? "")
                                    .font(.headline).foregroundStyle(Theme.positive)
                            }
                            .accessibilityElement(children: .combine)
                        }
                    }

                    bodyWeightCard(display: display)
                    nutritionCard
                    healthCard

                    SyncStatusLabel(status: session.sync.status)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 4)
                }
                .padding()
            }
            .background(Theme.background)
            .navigationTitle(DateText.greeting())
            .task { await loadHealth() }
            .refreshable {
                await session.sync.syncNow()
                await loadHealth()
            }
            .sheet(isPresented: $isLoggingWeight) {
                LogBodyWeightView().presentationDetents([.height(280)])
            }
        }
    }

    private var header: some View {
        Group {
            if let name = session.profile.displayName, !name.isEmpty {
                Text("Ready when you are, \(name).")
            } else {
                Text("Ready when you are.")
            }
        }
        .font(.subheadline)
        .foregroundStyle(.secondary)
    }

    @ViewBuilder
    private var startButton: some View {
        if workout.isActive {
            Button {
                model.isWorkoutPresented = true
            } label: {
                VStack(spacing: 2) {
                    Text("Continue workout")
                    if let name = workout.currentExercise?.name {
                        Text("\(name) · \(workout.totalCompletedSets) sets done").font(.caption).opacity(0.9)
                    }
                }
            }
            .buttonStyle(.primary)
        } else {
            Button("Start workout") { model.isStartWorkoutPresented = true }
                .buttonStyle(.primary)
        }
    }

    private func lastWorkoutCard(_ last: WorkoutSession) -> some View {
        let entries = session.workoutRepository.performances(for: last)
        let setCount = entries.reduce(0) { $0 + $1.sets.count }
        return NavigationLink {
            WorkoutDetailView(workoutSession: last)
        } label: {
            Card {
                SectionLabel("Last workout")
                HStack(alignment: .firstTextBaseline) {
                    Text(last.focus.displayName).font(.title3.weight(.semibold))
                    Spacer()
                    Text(DateText.relativeDay(last.startedAt)).font(.subheadline).foregroundStyle(.secondary)
                }
                HStack {
                    StatTile(value: DateText.duration(last.elapsed()), label: "Duration")
                    StatTile(value: "\(setCount)", label: "Sets")
                    StatTile(value: "\(entries.filter { !$0.sets.isEmpty }.count)", label: "Exercises")
                }
            }
        }
        .buttonStyle(.plain)
    }

    private func bodyWeightCard(display: WeightDisplay) -> some View {
        let points = session.profiles.bodyWeights().map { WeightPoint(date: $0.measuredAt, value: $0.weightKg) }
        let summary = RollingAverage.summary(points)
        return Card {
            HStack {
                SectionLabel("Body weight")
                Spacer()
                Button {
                    isLoggingWeight = true
                } label: {
                    Label("Log", systemImage: "plus")
                }
                .font(.subheadline.weight(.semibold))
                .accessibilityLabel("Log body weight")
            }
            if let summary {
                HStack {
                    StatTile(value: display.bodyWeight(summary.current), label: "Current")
                    StatTile(value: summary.sevenDayAverage.map(display.bodyWeight) ?? "–", label: "7-day average")
                    StatTile(value: summary.weeklyTrend.map { ($0 >= 0 ? "+" : "−") + display.bodyWeight(abs($0)) } ?? "–",
                             label: "Weekly trend")
                }
            } else {
                Text("Log your weight to see a 7-day average.").font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }

    private var nutritionCard: some View {
        let totals = session.nutrition.dailyTotals(on: .now)
        let profile = session.profile
        return Button {
            model.selectedTab = .nutrition
        } label: {
            Card {
                SectionLabel("Today")
                HStack(alignment: .firstTextBaseline) {
                    Text("\(totals.calories.roundedText) kcal").font(.title3.weight(.semibold)).monospacedDigit()
                    if let target = profile.calorieTarget {
                        Text("of \(target.formatted())").font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                HStack {
                    StatTile(value: "\(totals.protein.roundedText) g", label: "Protein")
                    StatTile(value: "\(totals.carbs.roundedText) g", label: "Carbs")
                    StatTile(value: "\(totals.fat.roundedText) g", label: "Fat")
                }
                if !totals.isComplete {
                    Text("Some foods have unknown values – totals are a minimum.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var healthCard: some View {
        if session.health.hasRequestedAuthorization, steps != nil || activeEnergy != nil {
            Card {
                SectionLabel("Activity")
                HStack {
                    StatTile(value: steps.map { Int($0).formatted() } ?? "–", label: "Steps")
                    StatTile(value: activeEnergy.map { "\(Int($0)) kcal" } ?? "–", label: "Active energy")
                }
                Text("From Apple Health. Not added to your calorie target.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func loadHealth() async {
        guard session.health.hasRequestedAuthorization else { return }
        steps = await session.health.todaySteps()
        activeEnergy = await session.health.todayActiveEnergy()
    }
}

struct LogBodyWeightView: View {
    @Environment(SessionServices.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                HStack(alignment: .firstTextBaseline) {
                    TextField("80.5", text: $text)
                        .keyboardType(.decimalPad)
                        .font(.system(size: 44, weight: .semibold, design: .rounded))
                        .multilineTextAlignment(.trailing)
                        .focused($focused)
                        .accessibilityLabel("Body weight")
                    Text(session.profile.units.symbol).font(.title2).foregroundStyle(.secondary)
                }
                Button("Save") {
                    if let kg = session.weightDisplay.kilograms(from: text), kg > 20 {
                        session.profiles.logBodyWeight(kg)
                        dismiss()
                    }
                }
                .buttonStyle(.primary)
                .disabled((session.weightDisplay.kilograms(from: text) ?? 0) <= 20)
            }
            .padding()
            .navigationTitle("Body weight")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .onAppear { focused = true }
        }
    }
}
