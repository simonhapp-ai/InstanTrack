import SwiftUI
import InstanTrackKit

/// The most important screen: what you did last time, and one tap to log today's set.
struct ExerciseLogView: View {
    let entry: WorkoutExerciseEntry
    let exercise: ExerciseDefinition

    @Environment(WorkoutService.self) private var workout
    @Environment(SessionServices.self) private var session
    @State private var isSwitching = false
    @State private var isShowingHistory = false
    @State private var quickInput = ""
    @State private var quickInputFailed = false
    @State private var isConfirmingRemove = false

    private var display: WeightDisplay { workout.weightDisplay }
    private var done: [SetLog] { workout.completedSets(for: entry.id) }
    private var draft: SetDraft { workout.draft(for: entry.id) ?? SetDraft(weight: 0, reps: exercise.targetReps, origin: .empty) }
    private var currentSetNumber: Int { done.count + 1 }
    private var plannedSets: Int { max(entry.plannedSets, currentSetNumber) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                header
                if let suggestion = workout.startingSuggestions[entry.id], suggestion.isEstimate, done.isEmpty {
                    ConversionBanner(suggestion: suggestion, exercise: exercise)
                }
                LastPerformanceCard(exercise: exercise, currentSetNumber: currentSetNumber)
                todayCard
                if !done.isEmpty { completedSetsCard }
                secondaryActions
            }
            .padding()
        }
        .scrollDismissesKeyboard(.interactively)
        .sensoryFeedback(.success, trigger: done.count)
        .sheet(isPresented: $isSwitching) {
            SwitchExerciseView(current: exercise)
        }
        .sheet(isPresented: $isShowingHistory) {
            NavigationStack { ExerciseHistoryView(exercise: exercise) }
        }
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Fertig") { hideKeyboard() }
            }
        }
    }

    // MARK: Sections

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                Text(exercise.title).font(.title.bold())
                Text("\(exercise.muscleGroup.displayName) · \(exercise.equipment.displayName)")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                isSwitching = true
            } label: {
                Label("Wechseln", systemImage: "arrow.left.arrow.right")
            }
            .buttonStyle(.secondary)
            .accessibilityHint("Alternative Übung mit vorgeschlagenem Startgewicht wählen")
        }
    }

    private var todayCard: some View {
        Card {
            HStack {
                SectionLabel("Heute")
                Spacer()
                Text("Satz \(currentSetNumber) von \(plannedSets)")
                    .font(.subheadline.weight(.semibold)).monospacedDigit()
            }

            HStack(spacing: 12) {
                if exercise.usesWeight {
                    valueStepper(
                        label: weightLabel,
                        field: EditableNumber(
                            value: display.unit.fromKilograms(draft.weight),
                            format: { SetFormatter.weight(display.unit.toKilograms($0), unit: display.unit) },
                            parse: { Double($0.replacingOccurrences(of: ",", with: ".")) },
                            onCommit: { workout.setWeight(display.unit.toKilograms($0)) },
                            keyboard: .decimalPad,
                            accessibilityLabel: "Gewicht in \(display.unit.symbol)"
                        ),
                        minus: { workout.adjustWeight(steps: -1) },
                        plus: { workout.adjustWeight(steps: 1) },
                        stepLabel: display.stepLabel(for: exercise)
                    )
                }
                valueStepper(
                    label: exercise.unitType == .duration ? "Sekunden" : "Wdh.",
                    field: EditableNumber(
                        value: Double(draft.reps),
                        format: { String(Int($0)) },
                        parse: { Int($0).map(Double.init) },
                        onCommit: { workout.setReps(Int($0)) },
                        keyboard: .numberPad,
                        accessibilityLabel: exercise.unitType == .duration ? "Sekunden" : "Wiederholungen"
                    ),
                    minus: { workout.adjustReps(by: exercise.unitType == .duration ? -5 : -1) },
                    plus: { workout.adjustReps(by: exercise.unitType == .duration ? 5 : 1) },
                    stepLabel: exercise.unitType == .duration ? "5" : "1"
                )
            }

            quickActions

            Button {
                hideKeyboard()
                workout.completeSet()
            } label: {
                Label("Satz \(currentSetNumber) fertig", systemImage: "checkmark")
            }
            .buttonStyle(.primary)
            .disabled(!workout.canComplete(entryId: entry.id))
            .accessibilityHint("Speichert \(draftDescription) auf diesem Gerät")

            if !workout.canComplete(entryId: entry.id), exercise.usesWeight, draft.weight == 0 {
                Text("Trag ein Gewicht ein, um den Satz zu speichern.").font(.caption).foregroundStyle(.secondary)
            }

            if let lastSet = done.last {
                RestTimerLabel(since: lastSet.performedAt)
            }

            HStack {
                Image(systemName: "keyboard").foregroundStyle(.secondary).accessibilityHidden(true)
                TextField("Tippen, z. B. 80 x 10", text: $quickInput)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.done)
                    .onSubmit {
                        quickInputFailed = !workout.applyQuickInput(quickInput)
                        if !quickInputFailed { quickInput = "" }
                    }
                    .accessibilityLabel("Schnelleingabe, Gewicht mal Wiederholungen")
            }
            .font(.subheadline)
            .padding(10)
            .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 10))
            if quickInputFailed {
                Text("Versuch es mit z. B. 80 x 10.").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private var quickActions: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Button("Wiederholen", systemImage: "arrow.counterclockwise") { workout.repeatLastSet() }
                    .accessibilityHint("Übernimmt den vorherigen Satz")
                if exercise.usesWeight && exercise.incrementKg > 0 {
                    Button("−\(display.stepLabel(for: exercise))") { workout.adjustWeight(steps: -1) }
                        .accessibilityLabel("Minus \(display.stepLabel(for: exercise)) \(display.unit.symbol)")
                    Button("+\(display.stepLabel(for: exercise))") { workout.adjustWeight(steps: 1) }
                        .accessibilityLabel("Plus \(display.stepLabel(for: exercise)) \(display.unit.symbol)")
                    if display.unit == .kg && exercise.incrementKg > 1 {
                        Button("−1") { workout.adjustWeight(byKilograms: -1) }
                            .accessibilityLabel("Minus 1 kg")
                        Button("+1") { workout.adjustWeight(byKilograms: 1) }
                            .accessibilityLabel("Plus 1 kg")
                    }
                }
            }
            .buttonStyle(.secondary)
        }
    }

    private var completedSetsCard: some View {
        Card {
            SectionLabel("Heute erledigt")
            ForEach(done) { set in
                HStack {
                    Text("\(set.setNumber)").font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                        .frame(width: 24, alignment: .leading)
                    Text(display.set(set.asLoggedSet, exercise: exercise)).font(.body.weight(.medium)).monospacedDigit()
                    Spacer()
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.positive).accessibilityHidden(true)
                    Menu {
                        Button("Satz löschen", systemImage: "trash", role: .destructive) { workout.deleteSet(set.id) }
                    } label: {
                        Image(systemName: "ellipsis").frame(width: 44, height: 32)
                    }
                    .accessibilityLabel("Optionen für Satz \(set.setNumber)")
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Satz \(set.setNumber): \(display.set(set.asLoggedSet, exercise: exercise)), erledigt")
            }
        }
    }

    private var secondaryActions: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Button("Satz dazu", systemImage: "plus") { workout.addPlannedSet() }
                Button("Satz weg", systemImage: "minus") {
                    if done.count >= entry.plannedSets { workout.removeLastSet() } else { workout.removePlannedSet() }
                }
                .disabled(done.isEmpty && entry.plannedSets <= 1)
                Button("Verlauf", systemImage: "clock") { isShowingHistory = true }
            }
            .buttonStyle(.secondary)

            Button("Übung aus dem Training entfernen", role: .destructive) { isConfirmingRemove = true }
                .font(.footnote)
                .confirmationDialog("\(exercise.title) entfernen?", isPresented: $isConfirmingRemove, titleVisibility: .visible) {
                    Button("Entfernen", role: .destructive) { workout.removeEntry(entry.id) }
                } message: {
                    Text(done.isEmpty ? "Es wurden keine Sätze eingetragen." : "\(done.count) eingetragene Sätze werden aus diesem Training entfernt.")
                }

            if !exercise.instructions.isEmpty {
                DisclosureGroup("So geht's") {
                    Text(exercise.instructions).font(.subheadline).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .font(.subheadline)
            }
        }
    }

    // MARK: Helpers

    private var weightLabel: String {
        switch exercise.loadType {
        case .perHand: "\(display.unit.symbol) / Hand"
        case .bodyweight: "+\(display.unit.symbol)"
        case .assistance: "\(display.unit.symbol) Hilfe"
        case .total: display.unit.symbol
        }
    }

    private var draftDescription: String {
        exercise.usesWeight ? "\(display.load(draft.weight, exercise: exercise)) für \(draft.reps)" : "\(draft.reps)"
    }

    private func valueStepper(label: String, field: EditableNumber, minus: @escaping () -> Void,
                              plus: @escaping () -> Void, stepLabel: String) -> some View {
        VStack(spacing: 4) {
            HStack(spacing: 4) {
                Button(action: minus) {
                    Image(systemName: "minus").frame(width: 44, height: 44)
                }
                .accessibilityLabel("\(label) um \(stepLabel) verringern")
                field.frame(maxWidth: .infinity)
                Button(action: plus) {
                    Image(systemName: "plus").frame(width: 44, height: 44)
                }
                .accessibilityLabel("\(label) um \(stepLabel) erhöhen")
            }
            .buttonStyle(.plain)
            .foregroundStyle(Theme.accent)
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func hideKeyboard() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }
}

/// Large inline number field: tap to type, no extra screen.
struct EditableNumber: View {
    let value: Double
    let format: (Double) -> String
    let parse: (String) -> Double?
    let onCommit: (Double) -> Void
    let keyboard: UIKeyboardType
    let accessibilityLabel: String

    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        TextField("0", text: $text)
            .keyboardType(keyboard)
            .multilineTextAlignment(.center)
            .font(.system(size: 36, weight: .semibold, design: .rounded))
            .monospacedDigit()
            .minimumScaleFactor(0.5)
            .focused($focused)
            .accessibilityLabel(accessibilityLabel)
            .accessibilityValue(format(value))
            .onAppear { text = format(value) }
            .onChange(of: value) { _, newValue in
                if !focused { text = format(newValue) }
            }
            .onChange(of: focused) { _, isFocused in
                if isFocused {
                    text = format(value)
                } else if let parsed = parse(text), parsed >= 0 {
                    onCommit(parsed)
                } else {
                    text = format(value)
                }
            }
    }
}

struct RestTimerLabel: View {
    let since: Date

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            Label("Pause \(DateText.clock(context.date.timeIntervalSince(since)))", systemImage: "timer")
                .font(.footnote.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
        }
        .accessibilityLabel("Zeit seit dem letzten Satz")
    }
}

/// Shows that a starting weight is an estimate – never a fact.
struct ConversionBanner: View {
    let suggestion: StartingSuggestion
    let exercise: ExerciseDefinition
    @Environment(WorkoutService.self) private var workout

    var body: some View {
        let display = workout.weightDisplay
        if let text = explanation(display: display) {
            VStack(alignment: .leading, spacing: 6) {
                Label(headline(display: display), systemImage: "wand.and.stars")
                    .font(.subheadline.weight(.semibold))
                Text(text).font(.footnote).foregroundStyle(.secondary)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.accent.opacity(0.1), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .accessibilityElement(children: .combine)
        }
    }

    private func headline(display: WeightDisplay) -> String {
        if let weight = suggestion.weight, weight > 0 {
            return "Vorgeschlagener Start: \(display.load(weight, exercise: exercise))"
        }
        return "Vorgeschlagen: \(suggestion.reps ?? exercise.targetReps)\(exercise.unitType == .duration ? " s" : " Wdh.")"
    }

    private func explanation(display: WeightDisplay) -> String? {
        switch suggestion.basis {
        case .conversion(let sourceId, let sourceSet, let factor):
            guard let source = workout.catalog.exercise(id: sourceId) else { return nil }
            let factorText = factor.value.formatted(.number.precision(.fractionLength(2)))
            return "Geschätzt aus \(source.title) \(display.set(sourceSet, exercise: source)) (≈ ×\(factorText)). Ein Startpunkt – tippe aufs Gewicht, um es zu ändern."
        case .strengthProfile(let oneRepMax, let source):
            guard let oneRepMax else {
                return "Aus deiner Ausdauer abgeleitet. Ein Startpunkt – passe die Wiederholungen an."
            }
            let reference = ExerciseLibrary.exercises.first { $0.conversionGroup == exercise.conversionGroup && $0.relativeLoad == 1.0 }
            let level = display.withUnit(WorkoutMath.roundNearest(oneRepMax, step: 0.5))
            return "Noch kein Verlauf für diese Übung – geschätzt aus deinem Kraftprofil (\(reference?.title ?? "Referenz")-Niveau ≈ \(level), \(source.displayName)). Tippe aufs Gewicht, um es zu ändern."
        case .ownHistory, .none:
            return nil
        }
    }
}

/// "LAST TIME" – visible without any navigation.
struct LastPerformanceCard: View {
    let exercise: ExerciseDefinition
    let currentSetNumber: Int
    @Environment(WorkoutService.self) private var workout

    var body: some View {
        let display = workout.weightDisplay
        Card {
            if let last = workout.lastPerformance(for: exercise.id) {
                HStack {
                    SectionLabel("Letztes Mal")
                    Spacer()
                    Text(DateText.day(last.date)).font(.subheadline).foregroundStyle(.secondary)
                }
                FlowSets(sets: last.sets, exercise: exercise, highlight: currentSetNumber, display: display)
                HStack(spacing: 16) {
                    if let best = workout.bestRecentSet(for: exercise.id) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Bester Satz zuletzt").font(.caption).foregroundStyle(.secondary)
                            Text(display.set(best, exercise: exercise)).font(.subheadline.weight(.semibold)).monospacedDigit()
                        }
                    }
                    if let suggestion = workout.progression(for: exercise) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Vorschlag").font(.caption).foregroundStyle(.secondary)
                            Text(suggestion.text(unit: display.unit, exercise: exercise))
                                .font(.subheadline.weight(.semibold)).monospacedDigit()
                                .foregroundStyle(Theme.accent)
                        }
                    }
                }
                .accessibilityElement(children: .combine)
            } else {
                SectionLabel("Letztes Mal")
                Text("Noch keine frühere Leistung.").font(.headline)
                Text("Wir merken uns diese Übung fürs nächste Mal.").font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }
}

struct FlowSets: View {
    let sets: [LoggedSet]
    let exercise: ExerciseDefinition
    var highlight: Int?
    let display: WeightDisplay

    var body: some View {
        HStack(spacing: 8) {
            ForEach(sets, id: \.setNumber) { set in
                let isHighlighted = set.setNumber == highlight
                Text(display.set(set, exercise: exercise))
                    .font(.title3.weight(isHighlighted ? .bold : .medium))
                    .monospacedDigit()
                    .minimumScaleFactor(0.7)
                    .lineLimit(1)
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(isHighlighted ? Theme.accent.opacity(0.15) : Color(.tertiarySystemFill),
                                in: RoundedRectangle(cornerRadius: 10))
                    .accessibilityLabel("Satz \(set.setNumber): \(display.set(set, exercise: exercise))")
            }
        }
    }
}
