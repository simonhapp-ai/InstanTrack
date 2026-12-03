import Charts
import SwiftUI
import InstanTrackKit

/// Home: coach, today's workout (one tap on LOS – not on rest days, the coach says "Heute ist
/// Pause"), "Deine Ernährung" (kcal ring + protein/carbs/fat), setup, strength, sleep.
/// Toolbar left: food streak + 7-day trend; right: profile.
struct HomeView: View {
    @Environment(AppModel.self) private var model
    @Environment(SessionServices.self) private var session
    @Environment(WorkoutService.self) private var workout
    @State private var sleep: [SleepNight] = []
    @State private var steps: Double?
    @State private var isSettingUpPlan = false
    @State private var setupSheet: SetupSheet?
    @AppStorage("home.setupCard.dismissed") private var isSetupDismissed = false

    enum SetupSheet: String, Identifiable {
        case personal, strength
        var id: String { rawValue }
    }

    var body: some View {
        let _ = session.store.revision
        let stats = WeekStats.compute(repository: session.workoutRepository, catalog: workout.catalog)
        // This week as it will be trained (an adapted holiday week included).
        let plan = session.plans.currentPlan()?.forWeek(of: .now)
        let weeklyGoal = max(1, plan?.days.count ?? 3)
        let trend = stats.trend(history: workout.history, plannedPerWeek: plan?.days.count)
        let foodStreak = session.foodStreak()

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    CoachCard(message: CoachEngine.home(coachContext(plan: plan, stats: stats, goal: weeklyGoal, trend: trend.trend)))

                    let openSteps = session.openFirstSteps(photos: model.photos)
                    if !openSteps.isEmpty {
                        FirstStepsCard(open: openSteps, onSelect: open)
                    }

                    if HomeLayout.showsTrainingCard(plan: plan, isWorkoutActive: workout.isActive) {
                        TodayHeroCard(plan: plan, stats: stats, onSetup: { isSettingUpPlan = true })
                    }

                    nutritionCard

                    if !isSetupDismissed, let missing = missingSetup {
                        SetupCard(missing: missing, onOpen: { setupSheet = $0 }) {
                            withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { isSetupDismissed = true }
                        }
                    }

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
                if #available(iOS 26, *) {
                    // Own capsules instead of the shared glass pill, so nothing gets clipped.
                    ToolbarItem(placement: .topBarLeading) {
                        FoodStreakBadge(streak: foodStreak) { model.isActivityCalendarPresented = true }
                    }
                    .sharedBackgroundVisibility(.hidden)
                    ToolbarItem(placement: .topBarLeading) {
                        WeekTrendBadge(result: trend) { model.isWeekProgressPresented = true }
                    }
                    .sharedBackgroundVisibility(.hidden)
                } else {
                    ToolbarItemGroup(placement: .topBarLeading) {
                        FoodStreakBadge(streak: foodStreak) { model.isActivityCalendarPresented = true }
                        WeekTrendBadge(result: trend) { model.isWeekProgressPresented = true }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { model.isProfilePresented = true } label: {
                        ProfileAvatar(image: model.photos.image(for: session.user.id), name: session.profile.displayName, size: 34)
                            .firstStepBadge(!session.isDone(.photo, photos: model.photos))
                    }
                    .buttonStyle(.plain)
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
            .sheet(item: $setupSheet) { sheet in
                switch sheet {
                case .personal:
                    NavigationStack {
                        PersonalDataView()
                            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fertig") { setupSheet = nil } } }
                    }
                    .environment(session)
                case .strength:
                    StrengthEditorView().environment(session).environment(workout)
                }
            }
        }
    }

    /// A first step from the checklist: go where it happens.
    private func open(_ step: FirstStep) {
        switch step {
        case .workout: model.startTodaysWorkout()
        case .food: model.isNutritionPresented = true
        case .bodyMap, .article: model.selectedTab = .understand
        case .photo: model.isProfilePresented = true
        }
    }

    private var greeting: String {
        if let name = session.profile.displayName, !name.isEmpty { return "Hi \(name)" }
        return DateText.greeting()
    }

    private func coachContext(plan: TrainingPlan?, stats: WeekStats, goal: Int, trend: WeekTrend) -> CoachEngine.HomeContext {
        let today = TrainingPlan.weekday(of: .now)
        let next = plan?.days.first { $0.weekday > today } ?? plan?.days.first
        return CoachEngine.HomeContext(
            isWorkoutActive: workout.isActive,
            trainedToday: stats.completedWeekdays.contains(today),
            plannedTodayTitle: plan?.day(for: today)?.workout.title,
            nextPlanned: next.map { "\(PlanDay.longName($0.weekday)) – \($0.workout.title)" },
            sessionsThisWeek: stats.sessionsThisWeek,
            weeklyGoal: plan == nil ? 0 : goal,
            trend: trend
        )
    }

    /// Progressive disclosure: details the short onboarding skipped.
    private var missingSetup: Set<SetupSheet>? {
        let profile = session.profile
        var missing = Set<SetupSheet>()
        if profile.sex == nil || profile.birthYear == nil || session.profiles.bodyWeights().isEmpty { missing.insert(.personal) }
        if (profile.strengthBenchmarks ?? []).isEmpty && workout.history.isEmpty { missing.insert(.strength) }
        return missing.isEmpty ? nil : missing
    }

    // MARK: Deine Ernährung

    /// Today's food only (training lives in its own card): kcal ring + protein, carbs, fat.
    private var nutritionCard: some View {
        let totals = session.nutrition.dailyTotals(on: .now)
        let goal = session.energyGoal()
        return Card {
            HStack {
                SectionLabel("Deine Ernährung")
                Spacer()
                Button { model.isNutritionPresented = true } label: {
                    HStack(spacing: 4) {
                        Text("Essen eintragen")
                        Image(systemName: "chevron.right").font(.caption.weight(.heavy))
                    }
                }
                .buttonStyle(.chunky(.primary, size: .compact))
                .firstStepBadge(!session.isDone(.food, photos: model.photos))
            }
            Button { model.isNutritionPresented = true } label: {
                TodayNutritionHero(totals: totals, goal: goal, entryCount: totals.entryCount, showsHistoryLink: false)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Öffnet die Ernährung")
        }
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
                        .foregroundStyle(Color.indigo.opacity(night.hoursAsleep >= 7 ? 1 : 0.5))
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
        await session.energy.refreshHealthSteps(from: session.health)
        steps = await session.health.todaySteps()
        sleep = await session.health.sleep(nights: 7)
    }
}

/// Today's workout with the big LOS button – one tap starts it with prefilled weights.
struct TodayHeroCard: View {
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
            if let plan {
                LosButton(plan: plan, completed: stats.completedWeekdays)
                if !workout.isActive {
                    Button { model.isEntryPresented = true } label: {
                        Label("Eigenes Training eintragen oder diktieren", systemImage: "mic.fill")
                    }
                    .buttonStyle(.chunky(.neutral, size: .compact, fullWidth: true))
                }
            } else if workout.isActive {
                Button("Training fortsetzen") { model.isWorkoutPresented = true }.buttonStyle(.primary)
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
                Button { model.isEntryPresented = true } label: {
                    Label("Training eintragen oder diktieren", systemImage: "mic.fill")
                }
                .buttonStyle(.chunky(.neutral, size: .compact, fullWidth: true))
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

/// "Mach die App genauer": the details the short onboarding skipped, one tap each, dismissable.
struct SetupCard: View {
    let missing: Set<HomeView.SetupSheet>
    let onOpen: (HomeView.SetupSheet) -> Void
    let onDismiss: () -> Void

    var body: some View {
        Card {
            HStack {
                SectionLabel("Genauere Startgewichte")
                Spacer()
                Button("Später", action: onDismiss).font(.subheadline).foregroundStyle(.secondary)
            }
            Text("Zwei Minuten, die jede Gewichtsempfehlung genauer machen. Alles optional.")
                .font(.subheadline).foregroundStyle(.secondary)
            if missing.contains(.personal) {
                setupRow("person.fill", "Über dich", "Geschlecht, Alter, Körpergewicht") { onOpen(.personal) }
            }
            if missing.contains(.strength) {
                setupRow("bolt.heart.fill", "Kraft & Ausdauer", "2–3 Bestwerte, z. B. Bankdrücken") { onOpen(.strength) }
            }
        }
    }

    private func setupRow(_ symbol: String, _ title: String, _ detail: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: symbol).font(.subheadline.weight(.bold)).foregroundStyle(Theme.accent).frame(width: 32, height: 32)
                    .background(Theme.accentSoft, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.subheadline.weight(.semibold))
                    Text(detail).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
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

/// Which training card Home shows.
enum HomeLayout {
    /// The "Trainingsphase" card with LOS: not on a rest day of the plan (the coach bubble says
    /// "Heute ist Pause" there). Without a plan it invites to create one; a running workout always shows.
    static func showsTrainingCard(plan: TrainingPlan?, isWorkoutActive: Bool, now: Date = .now) -> Bool {
        guard let plan, !isWorkoutActive else { return true }
        return plan.day(for: TrainingPlan.weekday(of: now)) != nil
    }
}
