import SwiftUI
import InstanTrackKit

/// The most important screen: what you did last time, and one tap to log today's set.
/// Order: exercise → last time + suggestion → today's set → one big "done" button.
/// Everything else (switching, quick input, history) sits below and never blocks logging.
struct ExerciseLogView: View {
    let entry: WorkoutExerciseEntry
    let exercise: ExerciseDefinition

    @Environment(WorkoutService.self) private var workout
    @Environment(SessionServices.self) private var session
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isShowingAlternatives = false
    @State private var isShowingAllAlternatives = false
    @State private var isShowingHistory = false
    @State private var quickInput = ""
    @State private var quickInputFailed = false
    @State private var isConfirmingRemove = false

    private var display: WeightDisplay { workout.weightDisplay }
    private var done: [SetLog] { workout.completedSets(for: entry.id) }
    private var draft: SetDraft { workout.draft(for: entry.id) ?? SetDraft(weight: 0, reps: exercise.targetReps, origin: .empty) }
    private var currentSetNumber: Int { done.count + 1 }
    private var plannedSets: Int { max(entry.plannedSets, currentSetNumber) }
    private var record: PersonalRecord? { workout.records[entry.id]?.last }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                header
                if isShowingAlternatives {
                    InlineAlternativesStrip(current: exercise) { isShowingAllAlternatives = true }
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
                if let suggestion = workout.startingSuggestions[entry.id], suggestion.isEstimate, done.isEmpty {
                    ConversionBanner(suggestion: suggestion, exercise: exercise)
                }
                LastPerformanceCard(exercise: exercise, currentSetNumber: currentSetNumber)
                todayCard
                if !done.isEmpty { completedSetsCard }
                quickTools
                secondaryActions
            }
            .padding()
        }
        .scrollDismissesKeyboard(.interactively)
        .sensoryFeedback(.success, trigger: done.count)
        .sensoryFeedback(.impact(weight: .heavy, intensity: 1), trigger: workout.latestRecordSetId) { _, new in new != nil }
        .onChange(of: entry.id) { _, _ in isShowingAlternatives = false }
        .sheet(isPresented: $isShowingAllAlternatives) {
            SwitchExerciseView(current: exercise)
        }
        .sheet(isPresented: $isShowingHistory) {
            NavigationStack { ExerciseHistoryView(exercise: exercise).doneButton() }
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
                HStack(spacing: 8) {
                    Text("\(exercise.muscleGroup.displayName) · \(exercise.equipment.displayName)")
                        .font(.subheadline).foregroundStyle(.secondary)
                    if let record {
                        PRBadge(record: record)
                            .id(workout.latestRecordSetId)
                            .transition(reduceMotion ? .opacity : .scale(scale: 0.4).combined(with: .opacity))
                    }
                }
                .animation(reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 0.55), value: workout.latestRecordSetId)
            }
            Spacer()
            Button {
                withAnimation(reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 0.85)) {
                    isShowingAlternatives.toggle()
                }
            } label: {
                Label("Wechseln", systemImage: isShowingAlternatives ? "xmark" : "arrow.left.arrow.right")
            }
            .buttonStyle(.secondary)
            .accessibilityHint("Zeigt Alternativen mit umgerechnetem Startgewicht")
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

            // One tap: the prepared set is exactly what the button says.
            Button {
                hideKeyboard()
                workout.completeSet()
            } label: {
                HStack {
                    Image(systemName: "checkmark")
                    Text("Satz \(currentSetNumber)")
                    Text("·").foregroundStyle(.white.opacity(0.7))
                    Text(draftText).monospacedDigit()
                }
            }
            .buttonStyle(.primary)
            .disabled(!workout.canComplete(entryId: entry.id))
            .accessibilityLabel("Satz \(currentSetNumber) fertig: \(draftText)")
            .accessibilityHint("Speichert den Satz auf diesem Gerät")

            if !workout.canComplete(entryId: entry.id), exercise.usesWeight, draft.weight == 0 {
                Text("Trag ein Gewicht ein, um den Satz zu speichern.").font(.caption).foregroundStyle(.secondary)
            }

            if workout.needsCalibration(entryId: entry.id) {
                CalibrationKeys { reserve in
                    withAnimation(reduceMotion ? nil : Theme.Motion.standard) { workout.calibrate(entryId: entry.id, reserve: reserve) }
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }

            if let lastSet = done.last {
                RestTimerLabel(since: lastSet.performedAt, target: workout.restSeconds(for: exercise),
                               nextSet: currentSetNumber)
            }
        }
    }

    /// Repeat, small weight steps and free text – below the main action, never in the way.
    private var quickTools: some View {
        VStack(alignment: .leading, spacing: 8) {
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
            .padding(12)
            .cardSurface(corner: 14)
            if quickInputFailed {
                Text("Versuch es mit z. B. 80 x 10.").font(.caption).foregroundStyle(.secondary)
            }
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
                    if set.id == workout.latestRecordSetId, let record {
                        PRBadge(record: record, compact: true)
                    }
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

            Button("Übung aus dem Training entfernen", role: .destructive) {
                if done.isEmpty { workout.removeEntry(entry.id) } else { isConfirmingRemove = true }
            }
            .font(.footnote)
            .confirmationDialog("\(exercise.title) entfernen?", isPresented: $isConfirmingRemove, titleVisibility: .visible) {
                Button("Entfernen", role: .destructive) { workout.removeEntry(entry.id) }
            } message: {
                Text("\(done.count) eingetragene Sätze werden aus diesem Training entfernt.")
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

    private var draftText: String {
        if exercise.unitType == .duration { return "\(draft.reps) s" }
        if exercise.usesWeight, draft.weight > 0 { return "\(display.load(draft.weight, exercise: exercise)) × \(draft.reps)" }
        return "\(draft.reps) Wdh."
    }

    private func valueStepper(label: String, field: EditableNumber, minus: @escaping () -> Void,
                              plus: @escaping () -> Void, stepLabel: String) -> some View {
        VStack(spacing: 4) {
            HStack(spacing: 4) {
                Button(action: minus) {
                    Image(systemName: "minus").font(.headline.weight(.heavy)).foregroundStyle(Theme.accent).frame(width: 40, height: 40)
                }
                .buttonStyle(.tile(corner: 12))
                .accessibilityLabel("\(label) um \(stepLabel) verringern")
                field.frame(maxWidth: .infinity)
                Button(action: plus) {
                    Image(systemName: "plus").font(.headline.weight(.heavy)).foregroundStyle(Theme.accent).frame(width: 40, height: 40)
                }
                .buttonStyle(.tile(corner: 12))
                .accessibilityLabel("\(label) um \(stepLabel) erhöhen")
            }
            Text(label).font(.caption.weight(.bold)).foregroundStyle(.secondary)
        }
        .padding(.vertical, 8).padding(.horizontal, 6)
        .frame(maxWidth: .infinity)
        .background(Theme.background, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func hideKeyboard() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }
}

/// Small gold/orange "PR" capsule – appears inline, never blocks.
struct PRBadge: View {
    let record: PersonalRecord
    var compact = false

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "trophy.fill")
            Text(compact ? "PR" : "PR · \(record.kind == .weight ? "Bestgewicht" : "Bestleistung")")
        }
        .font(.caption.weight(.heavy))
        .padding(.horizontal, 8).padding(.vertical, 3)
        .chunky(.gold, shape: Capsule(), lip: 2)
        .accessibilityLabel(record.title)
    }
}

/// "Gerät besetzt?" – the closest alternatives with their converted start, one tap to switch.
struct InlineAlternativesStrip: View {
    let current: ExerciseDefinition
    let onMore: () -> Void
    @Environment(WorkoutService.self) private var workout

    var body: some View {
        let display = workout.weightDisplay
        VStack(alignment: .leading, spacing: 6) {
            Text("Gerät besetzt? Tippe auf eine Alternative.").font(.caption).foregroundStyle(.secondary)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(workout.alternatives(for: current).prefix(5)) { alternative in
                        let suggestion = workout.startingSuggestion(forSwitchTo: alternative)
                        Button {
                            withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                                _ = workout.switchExercise(to: alternative)
                            }
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(alternative.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                                Text(StartText.text(suggestion, exercise: alternative, display: display))
                                    .font(.caption.weight(.semibold)).monospacedDigit()
                                    .foregroundStyle(suggestion.isEstimate ? Theme.accent : Theme.positive)
                            }
                            .padding(.horizontal, 12).padding(.vertical, 8)
                            .frame(minHeight: 41)
                        }
                        .buttonStyle(.tile())
                        .accessibilityLabel("Zu \(alternative.title) wechseln, Start \(StartText.text(suggestion, exercise: alternative, display: display))")
                    }
                    Button(action: onMore) {
                        Label("Mehr", systemImage: "ellipsis").font(.subheadline.weight(.bold))
                            .padding(.horizontal, 12).frame(minHeight: 41)
                    }
                    .buttonStyle(.tile())
                }
            }
        }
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
            .font(.system(size: 36, weight: .heavy, design: .rounded))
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

/// Counts the rest since the last set against the recommended rest. Never blocks:
/// you can log the next set at any time; at the target it turns green with one soft haptic.
struct RestTimerLabel: View {
    let since: Date
    var target: Int = 120
    var nextSet: Int = 2

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let elapsed = max(0, context.date.timeIntervalSince(since))
            let ready = elapsed >= Double(target)
            VStack(spacing: 6) {
                HStack {
                    Label(ready ? "Bereit für Satz \(nextSet)" : "Pause \(DateText.clock(elapsed))",
                          systemImage: ready ? "bolt.fill" : "timer")
                        .font(.footnote.weight(ready ? .semibold : .regular).monospacedDigit())
                        .foregroundStyle(ready ? Theme.positive : .secondary)
                    Spacer()
                    Text("Ziel \(DateText.clock(Double(target)))").font(.caption.monospacedDigit()).foregroundStyle(.tertiary)
                }
                ProgressView(value: min(elapsed, Double(target)), total: Double(target))
                    .tint(ready ? Theme.positive : Theme.accent.opacity(0.7))
            }
            .sensoryFeedback(.success, trigger: ready) { _, new in new }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Pause seit dem letzten Satz")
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
            .background(Theme.accentSoft, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.accent.opacity(0.5), lineWidth: 2))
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
                            Text("Heute empfohlen").font(.caption).foregroundStyle(.secondary)
                            Text(suggestion.text(unit: display.unit, exercise: exercise))
                                .font(.subheadline.weight(.semibold)).monospacedDigit()
                                .foregroundStyle(Theme.accent)
                        }
                    }
                }
                .accessibilityElement(children: .combine)
                if let suggestion = workout.progression(for: exercise) {
                    Label(suggestion.reasonText(unit: display.unit), systemImage: suggestion.reason == .increaseWeight ? "arrow.up.circle.fill" : "info.circle")
                        .font(.caption).foregroundStyle(suggestion.reason == .increaseWeight ? Theme.positive : .secondary)
                }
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
                    .background(isHighlighted ? Theme.accentSoft : Theme.background,
                                in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(isHighlighted ? Theme.accent : Theme.border, lineWidth: 2))
                    .accessibilityLabel("Satz \(set.setNumber): \(display.set(set, exercise: exercise))")
            }
        }
    }
}

/// "Wie viele hättest du noch geschafft?" – three keys under the first set of a new exercise.
/// Optional: ignoring it keeps the estimate, tapping turns it into a measurement.
struct CalibrationKeys: View {
    let onPick: (WorkoutService.Reserve) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Neue Übung: Wie viele hättest du noch geschafft?")
                .font(.subheadline.weight(.semibold))
            HStack(spacing: 8) {
                ForEach(WorkoutService.Reserve.allCases, id: \.self) { reserve in
                    Button { onPick(reserve) } label: {
                        Text(reserve.title).font(.headline.weight(.heavy)).monospacedDigit()
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.tile(corner: 12))
                    .accessibilityLabel(reserve == .none ? "Keine mehr" : "\(reserve.title) mehr")
                }
            }
            Text("Damit stimmt das Gewicht ab dem nächsten Satz – und für ähnliche Übungen.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(12)
        .background(Theme.accentSoft, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}
