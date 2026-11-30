import SwiftUI
import InstanTrackKit

/// "Mein Trainingsplan": locations, week path Mo–So, big LOS button, plan days.
struct PlanView: View {
    @Environment(AppModel.self) private var model
    @Environment(SessionServices.self) private var session
    @Environment(WorkoutService.self) private var workout
    @State private var selectedPlanId: UUID?
    @State private var setup: SetupTarget?
    @State private var expandedDay: Int?

    enum SetupTarget: Identifiable {
        case new, edit(TrainingPlan)
        var id: String {
            switch self {
            case .new: "new"
            case .edit(let plan): plan.id.uuidString
            }
        }
    }

    var body: some View {
        let _ = session.store.revision
        let plans = session.plans.plans().filter(\.isActive)
        let plan = plans.first { $0.id == selectedPlanId } ?? session.plans.currentPlan() ?? plans.first
        let stats = WeekStats.compute(repository: session.workoutRepository, catalog: workout.catalog)

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(plans) { item in
                                ChoiceChip(title: item.location.displayName, symbol: item.location.symbol,
                                           isSelected: item.id == plan?.id) { selectedPlanId = item.id }
                            }
                            Button { setup = .new } label: {
                                Image(systemName: "plus").frame(width: 44, height: 44)
                                    .background(Color(.tertiarySystemFill), in: Circle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Weiteren Plan erstellen")
                        }
                    }

                    if let plan {
                        WeekPathView(plan: plan, completed: stats.completedWeekdays)
                        LosButton(plan: plan, completed: stats.completedWeekdays)
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Deine Woche").font(.title3.weight(.semibold))
                            ForEach(plan.days) { day in
                                PlanDayCard(day: day, isExpanded: expandedDay == day.weekday,
                                            isDone: stats.completedWeekdays.contains(day.weekday)) {
                                    withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                                        expandedDay = expandedDay == day.weekday ? nil : day.weekday
                                    }
                                }
                            }
                        }
                        Button { setup = .edit(plan) } label: { Label("Plan anpassen", systemImage: "slider.horizontal.3") }
                            .buttonStyle(.secondary)
                            .frame(maxWidth: .infinity)
                    } else {
                        Card {
                            EmptyHint(symbol: "calendar.badge.plus", title: "Noch kein Plan",
                                      message: "Sag uns, wo und wie oft du trainierst – die App baut daraus deinen Plan mit passenden Startgewichten.")
                            Button("Plan erstellen") { setup = .new }.buttonStyle(.primary)
                        }
                    }
                }
                .padding()
            }
            .background(Theme.background)
            .navigationTitle("Mein Trainingsplan")
            .sheet(item: $setup) { target in
                switch target {
                case .new: PlanSetupFlow(existing: nil).environment(session).environment(workout)
                case .edit(let plan): PlanSetupFlow(existing: plan).environment(session).environment(workout)
                }
            }
        }
    }
}

/// Mo–So as connected nodes: ✓ done, planned, Pause; today highlighted.
struct WeekPathView: View {
    let plan: TrainingPlan
    let completed: Set<Int>

    var body: some View {
        let today = TrainingPlan.weekday(of: .now)
        HStack(spacing: 0) {
            ForEach(1...7, id: \.self) { weekday in
                let planned = plan.day(for: weekday)
                let done = completed.contains(weekday)
                VStack(spacing: 6) {
                    ZStack {
                        Circle()
                            .fill(done ? Theme.positive : (planned != nil ? Theme.accent.opacity(weekday < today ? 0.25 : 0.15) : Color(.tertiarySystemFill)))
                            .frame(width: weekday == today ? 44 : 36, height: weekday == today ? 44 : 36)
                        if weekday == today {
                            Circle().stroke(Theme.accent, lineWidth: 3).frame(width: 50, height: 50)
                        }
                        if done {
                            Image(systemName: "checkmark").font(.subheadline.weight(.bold)).foregroundStyle(.white)
                        } else if planned != nil {
                            Image(systemName: "dumbbell.fill").font(.caption).foregroundStyle(Theme.accent)
                        } else {
                            Text("P").font(.caption2.weight(.bold)).foregroundStyle(.secondary)
                        }
                    }
                    .frame(height: 52)
                    Text(PlanDay.shortName(weekday)).font(.caption.weight(weekday == today ? .bold : .regular))
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(PlanDay.longName(weekday)): \(done ? "erledigt" : (planned?.workout.title ?? "Pause"))\(weekday == today ? ", heute" : "")")
            }
        }
        .background(alignment: .top) {
            Rectangle().fill(Color(.separator)).frame(height: 2).padding(.horizontal, 24).offset(y: 25)
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 4)
        .background(Theme.cardBackground, in: RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
    }
}

/// The big round "LOS" button for today (or the next planned day).
struct LosButton: View {
    let plan: TrainingPlan
    let completed: Set<Int>
    @Environment(AppModel.self) private var model
    @Environment(WorkoutService.self) private var workout

    var body: some View {
        let today = TrainingPlan.weekday(of: .now)
        let day = plan.day(for: today) ?? plan.days.first { $0.weekday > today } ?? plan.days.first
        HStack(spacing: 18) {
            Button {
                if workout.isActive { model.isWorkoutPresented = true } else if let day { model.start(day.workout) }
            } label: {
                Text(workout.isActive ? "WEITER" : "LOS")
                    .font(.title2.weight(.black))
                    .foregroundStyle(.white)
                    .frame(width: 104, height: 104)
                    .background(Theme.accent.gradient, in: Circle())
                    .shadow(color: Theme.accent.opacity(0.35), radius: 12, y: 6)
            }
            .buttonStyle(.plain)
            .sensoryFeedback(.impact(weight: .medium), trigger: workout.isActive)
            .accessibilityLabel(workout.isActive ? "Training fortsetzen" : "Training starten")
            VStack(alignment: .leading, spacing: 4) {
                if workout.isActive {
                    Text("Training läuft").font(.headline)
                } else if let day {
                    Text(day.weekday == today ? "Heute" : (completed.contains(today) ? "Nächstes" : "Heute Pause · nächstes"))
                        .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    Text(day.workout.title).font(.title3.weight(.semibold))
                    Text("\(day.workout.exercises.count) Übungen · ca. \(day.workout.estimatedMinutes(exercise: workout.catalog.exercise(id:))) min")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
        }
    }
}

struct PlanDayCard: View {
    let day: PlanDay
    let isExpanded: Bool
    let isDone: Bool
    let onToggle: () -> Void
    @Environment(AppModel.self) private var model
    @Environment(WorkoutService.self) private var workout

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button(action: onToggle) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(PlanDay.longName(day.weekday)).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        Text(day.workout.title).font(.headline)
                    }
                    Spacer()
                    if isDone { Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.positive) }
                    Image(systemName: "chevron.down").rotationEffect(.degrees(isExpanded ? 180 : 0)).foregroundStyle(.secondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if isExpanded {
                ForEach(day.workout.exercises) { planned in
                    if let exercise = workout.catalog.exercise(id: planned.exerciseId) {
                        PlannedExerciseRow(planned: planned, exercise: exercise)
                    }
                }
                Button { model.start(day.workout) } label: { Label("Dieses Training starten", systemImage: "play.fill") }
                    .buttonStyle(.secondary)
                    .disabled(workout.isActive)
            }
        }
        .padding(14)
        .background(Theme.cardBackground, in: RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
    }
}

/// Create or adjust a plan in five short steps.
struct PlanSetupFlow: View {
    let existing: TrainingPlan?
    @Environment(SessionServices.self) private var session
    @Environment(WorkoutService.self) private var workout
    @Environment(\.dismiss) private var dismiss
    @State private var draft = OnboardingDraft()
    @State private var step = 0
    @State private var preview: TrainingPlan?
    private let steps = 5

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ProgressView(value: Double(step + 1), total: Double(steps)).tint(Theme.accent).padding(.horizontal)
                ScrollView {
                    Group {
                        switch step {
                        case 0: PlanLocationStep(draft: $draft)
                        case 1: PlanScheduleStep(draft: $draft)
                        case 2: PlanPreferencesStep(draft: $draft)
                        case 3: PlanGoalsStep(draft: $draft)
                        default:
                            VStack(alignment: .leading, spacing: 20) {
                                StepHeader(eyebrow: "Zusammenfassung", title: "Dein Plan",
                                           message: "Startgewichte kommen aus deinem Training und deinem Kraftprofil – du kannst jeden Wert im Training ändern.")
                                if let preview { PlanPreview(plan: preview) }
                            }
                        }
                    }
                    .padding()
                    .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .opacity))
                }
                HStack {
                    if step > 0 {
                        Button("Zurück") { withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) { step -= 1 } }
                            .buttonStyle(.secondary)
                    }
                    Button(step == steps - 1 ? "Plan speichern" : "Weiter") { next() }
                        .buttonStyle(.primary)
                        .disabled(step == 1 && draft.weekdays.isEmpty)
                }
                .padding()
            }
            .background(Theme.background)
            .navigationTitle(existing == nil ? "Plan erstellen" : "Plan anpassen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } } }
            .onAppear(perform: load)
        }
    }

    private func next() {
        if step == steps - 1 {
            session.createPlan(from: draft.planRequest, replacing: existing)
            dismiss()
            return
        }
        withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) {
            step += 1
            if step == steps - 1 {
                preview = PlanGenerator.generate(draft.planRequest, userId: session.user.id, library: workout.catalog.all, usage: workout.usage)
            }
        }
    }

    private func load() {
        let profile = session.profile
        draft.experience = profile.experience ?? .underOneYear
        draft.goal = profile.goalPhase
        draft.injuries = profile.injuries ?? []
        draft.subGoals = profile.subGoals ?? [.muscle]
        if let existing {
            draft.location = existing.location
            draft.equipment = Set(existing.equipment)
            draft.weekdays = existing.weekdays
            draft.sessionMinutes = existing.sessionMinutes
            draft.subGoals = existing.subGoals
            draft.preferredExerciseIds = existing.preferredExerciseIds
        } else if let current = session.plans.currentPlan() {
            // A second plan: probably another location.
            draft.location = current.location == .gym ? .home : .gym
            draft.equipment = draft.location.defaultEquipment
            draft.weekdays = current.weekdays
            draft.sessionMinutes = current.sessionMinutes
        }
    }
}
