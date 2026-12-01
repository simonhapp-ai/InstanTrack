import SwiftUI
import InstanTrackKit

// Plan setup steps, shared by the onboarding and the "Plan erstellen/anpassen" sheet.

struct StepHeader: View {
    let eyebrow: String
    let title: String
    var message: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(eyebrow.uppercased()).font(.caption.weight(.semibold)).tracking(0.8).foregroundStyle(Theme.accent)
            Text(title).font(.largeTitle.bold()).tracking(-0.5).fixedSize(horizontal: false, vertical: true)
            if let message {
                Text(message).font(.body).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

struct PlanLocationStep: View {
    @Binding var draft: OnboardingDraft

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            StepHeader(eyebrow: "Trainingsplan", title: "Wo trainierst du?",
                       message: "Die App wählt nur Übungen, die du dort auch machen kannst.")
            HStack(spacing: 10) {
                ForEach(TrainingLocation.allCases) { location in
                    Button {
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                            draft.location = location
                            draft.equipment = location.defaultEquipment
                        }
                    } label: {
                        VStack(spacing: 8) {
                            Image(systemName: location.symbol).font(.title2)
                            Text(location.displayName).font(.subheadline.weight(.semibold))
                        }
                        .frame(maxWidth: .infinity, minHeight: 88)
                        .foregroundStyle(draft.location == location ? Color.white : Color.primary)
                        .background(draft.location == location ? Theme.accent : Theme.cardBackground,
                                    in: RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(draft.location == location ? .isSelected : [])
                }
            }
            VStack(alignment: .leading, spacing: 10) {
                Text("Was hast du dort?").font(.headline)
                FlowLayout {
                    ForEach(AvailableEquipment.allCases) { item in
                        ChoiceChip(title: item.displayName, isSelected: draft.equipment.contains(item)) {
                            if draft.equipment.contains(item) { draft.equipment.remove(item) } else { draft.equipment.insert(item) }
                        }
                    }
                }
                Text("Ohne Ausstattung nutzt der Plan Körpergewichtsübungen.").font(.footnote).foregroundStyle(.secondary)
            }
        }
    }
}

struct PlanScheduleStep: View {
    @Binding var draft: OnboardingDraft

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            StepHeader(eyebrow: "Trainingsplan", title: "Wie viel willst du trainieren?",
                       message: "Wähle deine Trainingstage. Pausentage dazwischen helfen bei der Erholung.")
            VStack(alignment: .leading, spacing: 10) {
                Text("Tage").font(.headline)
                HStack(spacing: 6) {
                    ForEach(1...7, id: \.self) { weekday in
                        let selected = draft.weekdays.contains(weekday)
                        Button {
                            if selected { draft.weekdays.removeAll { $0 == weekday } }
                            else if draft.weekdays.count < 6 { draft.weekdays = (draft.weekdays + [weekday]).sorted() }
                        } label: {
                            Text(PlanDay.shortName(weekday)).font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity, minHeight: 48)
                                .foregroundStyle(selected ? Color.white : Color.primary)
                                .background(selected ? Theme.accent : Color(.tertiarySystemFill), in: Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(PlanDay.longName(weekday))
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
                HStack {
                    Text("\(draft.weekdays.count)× pro Woche").font(.subheadline.weight(.semibold))
                    Spacer()
                    Menu("Vorschlag") {
                        ForEach(2...6, id: \.self) { count in
                            Button("\(count) Tage") { draft.weekdays = PlanGenerator.suggestedWeekdays(count: count) }
                        }
                    }
                    .font(.subheadline)
                }
            }
            MinutesPicker(minutes: $draft.sessionMinutes)
            SplitPicker(split: $draft.split, days: draft.weekdays.count)
        }
    }
}

struct PlanPreferencesStep: View {
    @Binding var draft: OnboardingDraft
    @State private var query = ""

    var body: some View {
        let available = ExerciseLibrary.exercises.filter { exercise in
            exercise.isAvailable(with: draft.equipment) && !draft.injuries.contains { $0.excludes(exercise) }
        }
        VStack(alignment: .leading, spacing: 20) {
            StepHeader(eyebrow: "Trainingsplan", title: "Lieblingsübungen?",
                       message: "Was du gerne machst, kommt bevorzugt in deinen Plan. Optional.")
            TextField("Übung suchen", text: $query)
                .padding(12)
                .background(Theme.cardBackground, in: RoundedRectangle(cornerRadius: 12))
            ForEach(MuscleGroup.allCases) { group in
                let exercises = available.filter { $0.muscleGroup == group && (query.isEmpty || $0.matches(query)) }
                if !exercises.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(group.displayName).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                        FlowLayout {
                            ForEach(exercises) { exercise in
                                ChoiceChip(title: exercise.title, isSelected: draft.preferredExerciseIds.contains(exercise.id)) {
                                    if let index = draft.preferredExerciseIds.firstIndex(of: exercise.id) {
                                        draft.preferredExerciseIds.remove(at: index)
                                    } else {
                                        draft.preferredExerciseIds.append(exercise.id)
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

struct PlanGoalsStep: View {
    @Binding var draft: OnboardingDraft

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            StepHeader(eyebrow: "Trainingsplan", title: "Worauf legst du Wert?",
                       message: "Unterziele formen deinen Plan – z. B. mehr Core oder Ausgleich für Haltung.")
            VStack(spacing: 10) {
                ForEach(SubGoal.allCases) { goal in
                    let selected = draft.subGoals.contains(goal)
                    Button {
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                            if selected { draft.subGoals.removeAll { $0 == goal } } else { draft.subGoals.append(goal) }
                        }
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: goal.symbol).font(.title3).foregroundStyle(Theme.accent).frame(width: 32)
                            Text(goal.displayName).font(.body.weight(.medium))
                            Spacer()
                            Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                                .font(.title3).foregroundStyle(selected ? Theme.accent : Color.secondary.opacity(0.4))
                        }
                        .padding(14)
                        .background(Theme.cardBackground, in: RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: Theme.corner).stroke(selected ? Theme.accent : .clear, lineWidth: 2))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
        }
    }
}

/// Generated plan with the starting weights the app would suggest today.
struct PlanPreview: View {
    let plan: TrainingPlan
    var profile: StrengthProfile?
    @Environment(WorkoutService.self) private var workout
    @Environment(SessionServices.self) private var session

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(plan.days) { day in
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(PlanDay.longName(day.weekday)).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        Spacer()
                        Text("ca. \(day.workout.estimatedMinutes(exercise: workout.catalog.exercise(id:))) min")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Text(day.workout.title).font(.headline)
                    ForEach(day.workout.exercises) { planned in
                        if let exercise = workout.catalog.exercise(id: planned.exerciseId) {
                            PlannedExerciseRow(planned: planned, exercise: exercise, profile: profile)
                        }
                    }
                }
                .padding(14)
                .background(Theme.cardBackground, in: RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
            }
        }
    }
}

struct PlannedExerciseRow: View {
    let planned: PlannedExercise
    let exercise: ExerciseDefinition
    var profile: StrengthProfile?
    @Environment(WorkoutService.self) private var workout
    @Environment(SessionServices.self) private var session

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 1) {
                Text(exercise.title).font(.subheadline)
                Text("\(planned.sets) × \(planned.repMin)–\(planned.repMax)\(exercise.unitType == .duration ? " s" : "")")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Text(target).font(.subheadline.weight(.semibold)).monospacedDigit().foregroundStyle(Theme.accent)
        }
        .accessibilityElement(children: .combine)
    }

    private var target: String {
        let display = session.weightDisplay
        if let profile, workout.lastPerformance(for: exercise.id) == nil {
            if let weight = profile.workingWeight(for: exercise, reps: planned.repMax) {
                return "≈ \(display.load(weight, exercise: exercise))"
            }
            if let reps = profile.targetReps(for: exercise) {
                return exercise.unitType == .duration ? "≈ \(reps) s" : "≈ \(reps) Wdh."
            }
            return ""
        }
        let suggestion = workout.suggestedStart(for: exercise, reps: planned.repMax)
        guard let weight = suggestion.weight, weight > 0 else {
            return suggestion.reps.map { exercise.unitType == .duration ? "\($0) s" : "\($0) Wdh." } ?? ""
        }
        return "\(suggestion.isEstimate ? "≈ " : "")\(display.load(weight, exercise: exercise))"
    }
}

// MARK: - Shared pickers (onboarding + plan setup)

/// Minutes per session as 3D keys.
struct MinutesPicker: View {
    @Binding var minutes: Int
    static let choices = [30, 45, 60, 75, 90]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Zeit pro Training").font(.headline)
            HStack(spacing: 6) {
                ForEach(Self.choices, id: \.self) { value in
                    Button { minutes = value } label: {
                        VStack(spacing: 0) {
                            Text("\(value)").font(.headline.weight(.heavy)).monospacedDigit()
                            Text("min").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, minHeight: 46)
                    }
                    .buttonStyle(.tile(selected: minutes == value, corner: 12))
                    .accessibilityLabel("\(value) Minuten")
                    .accessibilityAddTraits(minutes == value ? .isSelected : [])
                }
            }
        }
    }
}

/// How the week is divided – only splits that suit the number of days; "Automatisch" explains
/// what the app picks.
struct SplitPicker: View {
    @Binding var split: PlanSplit?
    let days: Int

    var body: some View {
        let current = split ?? .automatic
        VStack(alignment: .leading, spacing: 10) {
            Text("Aufteilung").font(.headline)
            FlowLayout(spacing: 8) {
                ForEach(PlanSplit.allCases.filter { $0.suits(days: days) }) { item in
                    ChoiceChip(title: item.displayName, symbol: item == .automatic ? "sparkles" : nil, isSelected: current == item) {
                        split = item == .automatic ? nil : item
                    }
                }
            }
            Text(current == .automatic ? Self.recommendation(days: days) : current.detail)
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .onChange(of: days) { _, count in
            if let split, !split.suits(days: count) { self.split = nil }
        }
    }

    static func recommendation(days: Int) -> String {
        switch days {
        case ...3: "Empfohlen bei \(days) Tagen: Ganzkörper – jeder Muskel mehrmals pro Woche."
        case 4: "Empfohlen bei 4 Tagen: Ober-/Unterkörper im Wechsel."
        case 5: "Empfohlen bei 5 Tagen: Ober-/Unterkörper + Push/Pull/Beine."
        default: "Empfohlen bei 6 Tagen: Push/Pull/Beine zweimal."
        }
    }
}

/// Optional emphasis on top of the main goal (Oberkörper, Beine & Po, Core, Haltung).
struct FocusPicker: View {
    @Binding var subGoals: [SubGoal]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Schwerpunkt (optional)").font(.headline)
            FlowLayout(spacing: 8) {
                ForEach(OnboardingDraft.focusGoals) { goal in
                    ChoiceChip(title: goal.displayName, symbol: goal.symbol, isSelected: subGoals.contains(goal)) {
                        if subGoals.contains(goal) { subGoals.removeAll { $0 == goal } } else { subGoals.append(goal) }
                    }
                }
            }
            Text("Bekommt mehr Sätze und hat Vorrang, wenn eine Woche mal anders läuft.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}

/// Equipment at home / on the road as chips.
struct EquipmentPicker: View {
    @Binding var equipment: Set<AvailableEquipment>
    var title = "Was hast du dort?"

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.headline)
            FlowLayout(spacing: 8) {
                ForEach(AvailableEquipment.allCases) { item in
                    ChoiceChip(title: item.displayName, isSelected: equipment.contains(item)) {
                        if equipment.contains(item) { equipment.remove(item) } else { equipment.insert(item) }
                    }
                }
            }
            Text(equipment.isEmpty ? "Ohne Ausstattung baut die App einen Körpergewicht-Plan (Calisthenics)." : "Nur Übungen, die damit gehen.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}

/// The week the app builds from the answers: day, title and what it trains.
struct WeekPlanSummary: View {
    let plan: TrainingPlan
    var goals: [SubGoal] = []

    var body: some View {
        Card {
            HStack {
                SectionLabel("Dein Plan daraus")
                Spacer()
                Text("\(plan.days.count)× pro Woche · \(plan.sessionMinutes) min").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            }
            ForEach(plan.days) { day in
                HStack(spacing: 10) {
                    Text(PlanDay.shortName(day.weekday)).font(.subheadline.weight(.heavy)).foregroundStyle(.white)
                        .frame(width: 38, height: 38)
                        .background(Theme.training, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                    VStack(alignment: .leading, spacing: 1) {
                        Text(day.workout.title).font(.subheadline.weight(.bold))
                        Text(Self.muscles(day)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    Text("\(day.workout.exercises.count) Übungen").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
            }
            if !goals.isEmpty {
                Label(goals.map(\.displayName).joined(separator: " · "), systemImage: "target")
                    .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            }
        }
    }

    static func muscles(_ day: PlanDay) -> String {
        var seen: [MuscleGroup] = []
        for planned in day.workout.exercises {
            if let group = ExerciseLibrary.exercise(id: planned.exerciseId)?.muscleGroup, group != .core, !seen.contains(group) {
                seen.append(group)
            }
        }
        return seen.prefix(4).map(\.displayName).joined(separator: " · ")
    }
}
