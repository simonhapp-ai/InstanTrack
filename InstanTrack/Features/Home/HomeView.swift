import Charts
import SwiftUI
import InstanTrackKit

/// Home: training phase + today, overview (training, food), strength profile, sleep.
struct HomeView: View {
    @Environment(AppModel.self) private var model
    @Environment(SessionServices.self) private var session
    @Environment(WorkoutService.self) private var workout
    @State private var sleep: [SleepNight] = []
    @State private var steps: Double?
    @State private var isSettingUpPlan = false

    var body: some View {
        let _ = session.store.revision
        let stats = WeekStats.compute(repository: session.workoutRepository, catalog: workout.catalog)
        let plan = session.plans.currentPlan()

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    TrainingPhaseCard(plan: plan, stats: stats, onSetup: { isSettingUpPlan = true })

                    Text("Übersicht").font(.title3.weight(.semibold)).padding(.top, 4)
                    HStack(alignment: .top, spacing: 12) {
                        Button { model.selectedTab = .progress } label: { trainingCard(stats: stats, plan: plan) }
                            .buttonStyle(.plain)
                        Button { model.isNutritionPresented = true } label: { foodCard }
                            .buttonStyle(.plain)
                    }
                    .fixedSize(horizontal: false, vertical: true)

                    NavigationLink { StrengthProfileView() } label: { StrengthSummaryCard(plan: plan) }
                        .buttonStyle(.plain)

                    sleepCard

                    SyncStatusLabel(status: session.sync.status)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 4)
                }
                .padding()
            }
            .background(Theme.background)
            .navigationTitle(greeting)
            .toolbar {
                ToolbarItemGroup(placement: .topBarLeading) {
                    Button { model.isNutritionPresented = true } label: { Image(systemName: "fork.knife") }
                        .accessibilityLabel("Ernährung")
                    Button { model.isWeekProgressPresented = true } label: { Image(systemName: "chart.bar.xaxis") }
                        .accessibilityLabel("Fortschritt der letzten 7 Tage")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { model.isProfilePresented = true } label: {
                        Image(systemName: "person.crop.circle.fill").font(.title2)
                    }
                    .accessibilityLabel("Profil")
                }
            }
            .task { await loadHealth() }
            .refreshable {
                await session.sync.syncNow()
                await loadHealth()
            }
            .sheet(isPresented: $isSettingUpPlan) {
                PlanSetupFlow(existing: nil).environment(session).environment(workout)
            }
        }
    }

    private var greeting: String {
        if let name = session.profile.displayName, !name.isEmpty { return "Hi \(name)" }
        return DateText.greeting()
    }

    // MARK: Overview cards

    private func trainingCard(stats: WeekStats, plan: TrainingPlan?) -> some View {
        OverviewCard(title: "Training", symbol: "figure.strengthtraining.traditional") {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text("\(stats.sessionsThisWeek)").font(.title.weight(.bold)).monospacedDigit()
                Text("von \(plan?.days.count ?? 3)").font(.subheadline).foregroundStyle(.secondary)
            }
            Text("Einheiten diese Woche").font(.caption).foregroundStyle(.secondary)
            Chart(stats.days) { day in
                BarMark(x: .value("Tag", day.date, unit: .day), y: .value("Volumen", day.volume))
                    .foregroundStyle(Theme.accent.gradient)
                    .cornerRadius(3)
            }
            .chartXAxis(.hidden)
            .chartYAxis(.hidden)
            .frame(height: 36)
            .accessibilityHidden(true)
            if let trend = stats.volumeTrend {
                Label("\(trend >= 0 ? "+" : "")\(Int((trend * 100).rounded())) % Volumen",
                      systemImage: trend >= 0 ? "arrow.up.right" : "arrow.down.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(trend >= 0 ? Theme.positive : .secondary)
            }
        }
    }

    private var foodCard: some View {
        let totals = session.nutrition.dailyTotals(on: .now)
        let target = Double(session.profile.calorieTarget ?? 2_400)
        return OverviewCard(title: "Essen", symbol: "fork.knife") {
            Gauge(value: min(totals.calories, target), in: 0...target) {
                Text("kcal")
            } currentValueLabel: {
                Text(totals.calories.roundedText).font(.caption.weight(.bold)).monospacedDigit()
            }
            .gaugeStyle(.accessoryCircularCapacity)
            .tint(Theme.accent)
            .accessibilityLabel("\(totals.calories.roundedText) von \(Int(target)) Kilokalorien")
            HStack(spacing: 8) {
                macro("Eiweiß", totals.protein)
                macro("KH", totals.carbs)
                macro("Fett", totals.fat)
            }
        }
    }

    private func macro(_ label: String, _ grams: Double) -> some View {
        VStack(spacing: 0) {
            Text("\(grams.roundedText) g").font(.caption.weight(.semibold)).monospacedDigit()
            Text(label).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: Sleep

    private var sleepCard: some View {
        Card {
            HStack {
                Label("Schlaf", systemImage: "bed.double.fill").font(.subheadline.weight(.semibold))
                Spacer()
                if let steps {
                    Label("\(Int(steps).formatted()) Schritte", systemImage: "figure.walk")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            if !session.health.hasRequestedAuthorization {
                Text("Verbinde Apple Health, um Schlaf und Schritte neben deinem Training zu sehen.")
                    .font(.subheadline).foregroundStyle(.secondary)
                Button("Apple Health verbinden") {
                    Task {
                        try? await session.health.requestAuthorization()
                        session.analytics.track(.healthkitConnected)
                        await loadHealth()
                    }
                }
                .buttonStyle(.secondary)
            } else if sleep.isEmpty {
                Text("Noch keine Schlafdaten in Apple Health.").font(.subheadline).foregroundStyle(.secondary)
            } else {
                let average = sleep.map(\.hoursAsleep).reduce(0, +) / Double(sleep.count)
                Text("Ø \(average.formatted(.number.precision(.fractionLength(1)))) h pro Nacht").font(.headline)
                Chart(sleep) { night in
                    BarMark(x: .value("Nacht", night.date, unit: .day), y: .value("Stunden", night.hoursAsleep))
                        .foregroundStyle(Color.indigo.opacity(night.hoursAsleep >= 7 ? 1 : 0.5).gradient)
                        .cornerRadius(3)
                    RuleMark(y: .value("Ziel", 7)).foregroundStyle(.secondary.opacity(0.4)).lineStyle(StrokeStyle(dash: [4]))
                }
                .chartXAxis { AxisMarks(values: .stride(by: .day)) { _ in AxisValueLabel(format: .dateTime.weekday(.narrow)) } }
                .chartYAxis(.hidden)
                .frame(height: 90)
                .accessibilityLabel("Schlaf der letzten 7 Nächte, Durchschnitt \(average.formatted(.number.precision(.fractionLength(1)))) Stunden")
            }
        }
    }

    private func loadHealth() async {
        guard session.health.hasRequestedAuthorization else { return }
        steps = await session.health.todaySteps()
        sleep = await session.health.sleep(nights: 7)
    }
}

/// "Trainingsphase" with today's workout and the big start button.
struct TrainingPhaseCard: View {
    let plan: TrainingPlan?
    let stats: WeekStats
    let onSetup: () -> Void
    @Environment(AppModel.self) private var model
    @Environment(SessionServices.self) private var session
    @Environment(WorkoutService.self) private var workout

    var body: some View {
        Card {
            HStack {
                SectionLabel("Trainingsphase")
                Spacer()
                Text(phaseText).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            }
            if workout.isActive {
                Text(workout.currentExercise?.title ?? "Training läuft").font(.title3.weight(.semibold))
                Text("\(workout.totalCompletedSets) Sätze erledigt").font(.subheadline).foregroundStyle(.secondary)
                Button("Training fortsetzen") { model.isWorkoutPresented = true }.buttonStyle(.primary)
            } else if let plan {
                let today = TrainingPlan.weekday(of: .now)
                if let day = plan.day(for: today) {
                    Text("Heute: \(day.workout.title)").font(.title3.weight(.semibold))
                    Text("\(day.workout.exercises.count) Übungen · ca. \(day.workout.estimatedMinutes(exercise: workout.catalog.exercise(id:))) min")
                        .font(.subheadline).foregroundStyle(.secondary)
                    Button {
                        model.start(day.workout)
                    } label: {
                        Label(stats.completedWeekdays.contains(today) ? "Noch eine Einheit" : "Training starten", systemImage: "play.fill")
                    }
                    .buttonStyle(.primary)
                } else {
                    Text("Heute ist Pause").font(.title3.weight(.semibold))
                    if let next = plan.days.first(where: { $0.weekday > today }) ?? plan.days.first {
                        Text("Nächstes Training: \(PlanDay.longName(next.weekday)) – \(next.workout.title)")
                            .font(.subheadline).foregroundStyle(.secondary)
                        Button("Trotzdem trainieren") { model.start(next.workout) }.buttonStyle(.secondary)
                    }
                }
            } else {
                Text("Noch kein Trainingsplan").font(.title3.weight(.semibold))
                Text("Erstelle in einer Minute deinen Plan – oder trainiere heute frei.")
                    .font(.subheadline).foregroundStyle(.secondary)
                HStack {
                    Button { onSetup() } label: { Label("Plan erstellen", systemImage: "plus") }
                        .buttonStyle(.primary)
                    Button("Frei trainieren") { model.isStartWorkoutPresented = true }
                        .buttonStyle(.secondary)
                }
            }
        }
    }

    private var phaseText: String {
        let profile = session.profile
        var text = profile.goalPhase.displayName
        if let start = profile.goalPhaseStartedAt {
            let calendar = Calendar.current
            let week = max(1, (calendar.dateComponents([.weekOfYear], from: start, to: .now).weekOfYear ?? 0) + 1)
            if let end = profile.goalEndDate {
                let total = max(week, calendar.dateComponents([.weekOfYear], from: start, to: end).weekOfYear ?? week)
                text += " · Woche \(week) von \(total)"
            } else {
                text += " · Woche \(week)"
            }
        }
        return text
    }
}

/// "Deine Kraft": the profile the app uses for every exercise.
struct StrengthSummaryCard: View {
    let plan: TrainingPlan?
    @Environment(SessionServices.self) private var session
    @Environment(WorkoutService.self) private var workout

    var body: some View {
        let profile = workout.strengthProfile
        let display = session.weightDisplay
        Card {
            HStack {
                SectionLabel("Deine Kraft")
                Spacer()
                Text(profile.level.displayName).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.accent)
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
            }
            ForEach(StrengthRegion.allCases) { region in
                StrengthBar(label: region.displayName, symbol: region.symbol, index: profile.regionIndex(region))
            }
            if let cardio = profile.endurance.cardioLevel, let vo2 = profile.endurance.vo2max {
                Label("Ausdauer: \(cardio.displayName) · VO2max ≈ \(Int(vo2))", systemImage: "heart.fill")
                    .font(.subheadline)
            }
            Divider()
            Text("So wendet die App das an").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            ForEach(examples) { exercise in
                HStack {
                    Text(exercise.title).font(.subheadline)
                    Spacer()
                    Text(StartText.text(workout.suggestedStart(for: exercise), exercise: exercise, display: display))
                        .font(.subheadline.weight(.semibold)).monospacedDigit()
                }
            }
            if profile.measuredDomainCount == 0 {
                Text("Noch geschätzt aus deiner Erfahrung. Trag ein paar Bestwerte ein oder trainiere – dann wird es genauer.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    /// Exercises of the next planned workout, otherwise popular ones.
    private var examples: [ExerciseDefinition] {
        let planned = plan?.days.first?.workout.exercises.compactMap { workout.catalog.exercise(id: $0.exerciseId) } ?? []
        let fallback = ["Incline Dumbbell Press", "Lat Pulldown", "Leg Press"].compactMap(ExerciseLibrary.exercise(named:))
        return Array((planned.isEmpty ? fallback : planned).prefix(3))
    }
}

/// Formats a starting suggestion: "≈ 26 kg / hand × 10", "18 Wdh.", "45 s".
enum StartText {
    static func text(_ suggestion: StartingSuggestion, exercise: ExerciseDefinition, display: WeightDisplay) -> String {
        guard let reps = suggestion.reps else { return "–" }
        let prefix = suggestion.isEstimate ? "≈ " : ""
        if let weight = suggestion.weight, weight > 0 { return "\(prefix)\(display.load(weight, exercise: exercise)) × \(reps)" }
        return exercise.unitType == .duration ? "\(prefix)\(reps) s" : "\(prefix)\(reps) Wdh."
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
                    TextField("80,5", text: $text)
                        .keyboardType(.decimalPad)
                        .font(.system(size: 44, weight: .semibold, design: .rounded))
                        .multilineTextAlignment(.trailing)
                        .focused($focused)
                        .accessibilityLabel("Körpergewicht")
                    Text(session.profile.units.symbol).font(.title2).foregroundStyle(.secondary)
                }
                Button("Speichern") {
                    if let kg = session.weightDisplay.kilograms(from: text), kg > 20 {
                        session.logBodyWeight(kg)
                        dismiss()
                    }
                }
                .buttonStyle(.primary)
                .disabled((session.weightDisplay.kilograms(from: text) ?? 0) <= 20)
            }
            .padding()
            .navigationTitle("Körpergewicht")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } } }
            .onAppear { focused = true }
        }
    }
}
