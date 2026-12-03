import SwiftUI
import InstanTrackKit

// MARK: - Daily need ("Dein Bedarf heute")

/// Where today's calorie goal comes from: resting energy, steps, training and the weight goal.
/// Steps come from Apple Health or are typed in; training minutes from finished workouts.
struct EnergyBreakdownCard: View {
    let onEditActivity: () -> Void
    @Environment(SessionServices.self) private var session

    var body: some View {
        let goal = session.energyGoal()
        let targets = goal.targets
        let steps = session.energy.steps(on: .now)
        let minutes = session.trainingMinutes(on: .now)
        let extra = session.energy.extraMinutes(on: .now)

        VStack(alignment: .leading, spacing: 12) {
            row("flame.fill", "Grundumsatz & Alltag", detail: "Ruhe-Energie plus normaler Alltag",
                value: Self.kcal(targets.baselineKcal))
            Button(action: onEditActivity) {
                row("figure.walk", "Schritte", detail: stepsDetail(steps),
                    value: Self.signed(targets.stepsKcal), editable: true)
            }
            .buttonStyle(.plain)
            Button(action: onEditActivity) {
                row("dumbbell.fill", "Training", detail: trainingDetail(minutes: minutes, extra: extra),
                    value: Self.signed(targets.trainingKcal), editable: true, tint: Theme.training)
            }
            .buttonStyle(.plain)
            row(directionSymbol(targets.direction), "Ziel: \(targets.direction.displayName)",
                detail: goalDetail(targets), value: targets.direction == .maintain ? "±0" : Self.signed(targets.goalKcal),
                tint: targets.direction == .lose ? Theme.positive : Theme.accent)

            Divider()

            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(goal.isManual ? "Dein eigenes Ziel" : "Dein Tagesziel").font(.subheadline.weight(.heavy))
                    Text("Eiweiß \(goal.protein) g · Kohlenhydrate \(goal.carbs) g · Fett \(goal.fat) g")
                        .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                }
                Spacer()
                Text("\(goal.calories.formatted()) kcal").font(.title3.weight(.heavy)).monospacedDigit()
                    .foregroundStyle(Theme.accent)
            }
            .accessibilityElement(children: .combine)

            if goal.isManual {
                Text("Du hast im Profil eigene Zahlen festgelegt. Berechnet wären heute \(targets.calories.formatted()) kcal.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if session.profile.targetWeightKg == nil {
                NavigationLink { GoalEditView() } label: {
                    Label("Wunschgewicht festlegen", systemImage: "target")
                }
                .buttonStyle(.chunky(.primary, size: .compact, fullWidth: true))
            }
            Text(footnote(targets))
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(.vertical, 6)
    }

    private func row(_ symbol: String, _ title: String, detail: String, value: String,
                     editable: Bool = false, tint: Color = Theme.accent) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).font(.subheadline.weight(.bold)).foregroundStyle(tint)
                .frame(width: 32, height: 32)
                .background(tint.opacity(0.15), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer(minLength: 8)
            Text(value).font(.subheadline.weight(.bold)).monospacedDigit()
            if editable {
                Image(systemName: "pencil.circle.fill").font(.title3).foregroundStyle(Theme.accent)
                    .accessibilityHidden(true)
            }
        }
        .frame(minHeight: 44)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityHint(editable ? "Bewegung eintragen" : "")
    }

    private func stepsDetail(_ steps: (value: Double, source: EnergyService.StepsSource)?) -> String {
        guard let steps else { return "Noch keine – tippen zum Eintragen" }
        let source = steps.source == .health ? "Apple Health" : "eingetragen"
        return "\(Int(steps.value).formatted()) · \(source)"
    }

    private func trainingDetail(minutes: Double, extra: Double) -> String {
        var parts: [String] = []
        if minutes > 0 { parts.append("\(Int(minutes)) min Workout") }
        if extra > 0 { parts.append("\(Int(extra)) min Extra") }
        return parts.isEmpty ? "Zählt automatisch, sobald du trainierst" : parts.joined(separator: " · ")
    }

    private func goalDetail(_ targets: EnergyTargets) -> String {
        let display = session.weightDisplay
        guard let target = session.profile.targetWeightKg else {
            return targets.direction == .maintain ? "Gewicht halten" : "aus deiner Trainingsphase"
        }
        let weight = display.bodyWeight(target)
        if let weeks = targets.weeksToTarget { return "auf \(weight) · ca. \(weeks) Wochen" }
        return "bei \(weight) bleiben"
    }

    private func directionSymbol(_ direction: WeightDirection) -> String {
        switch direction {
        case .lose: "arrow.down.right"
        case .gain: "arrow.up.right"
        case .maintain: "equal"
        }
    }

    private func footnote(_ targets: EnergyTargets) -> String {
        var text = "Geschätzt – steigt automatisch mit deinen Schritten und deinem Training."
        if targets.usesDefaults {
            text += " Mit Gewicht, Größe, Alter und Geschlecht im Profil wird es genauer."
        }
        return text
    }

    static func kcal(_ value: Double) -> String { "\(Int(value.rounded()).formatted()) kcal" }

    static func signed(_ value: Double) -> String {
        let rounded = Int(value.rounded())
        return rounded >= 0 ? "+\(rounded.formatted())" : "−\(abs(rounded).formatted())"
    }
}

/// Steps (Apple Health or by hand) and extra activity for today.
struct ActivityEntrySheet: View {
    @Environment(SessionServices.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var stepsText = ""
    @State private var extraMinutes = 0.0
    @State private var didLoad = false
    @FocusState private var isTyping: Bool

    var body: some View {
        let steps = session.energy.steps(on: .now)
        NavigationStack {
            Form {
                Section {
                    if let steps, steps.source == .health {
                        Label("\(Int(steps.value).formatted()) Schritte aus Apple Health", systemImage: "heart.fill")
                            .foregroundStyle(Theme.positive)
                    }
                    HStack {
                        Text(steps?.source == .health ? "Selbst eintragen" : "Schritte heute")
                        Spacer()
                        TextField("z. B. 8000", text: $stepsText)
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                            .focused($isTyping)
                            .frame(maxWidth: 120)
                            .accessibilityLabel("Schritte heute")
                    }
                    if steps?.source == .manual, session.health.hasRequestedAuthorization {
                        Button("Wieder Apple Health verwenden") {
                            session.energy.setManualSteps(nil)
                            stepsText = ""
                        }
                    }
                    if !session.health.hasRequestedAuthorization {
                        Button {
                            Task {
                                try? await session.health.requestAuthorization()
                                session.analytics.track(.healthkitConnected)
                                await session.energy.refreshHealthSteps(from: session.health)
                            }
                        } label: {
                            Label("Schritte automatisch aus Apple Health", systemImage: "heart.fill")
                        }
                    }
                } header: {
                    Text("Schritte")
                } footer: {
                    Text("Jeder Schritt über ca. 3 000 am Tag erhöht dein Kalorienziel. Schrittzahlen bleiben auf deinem iPhone.")
                }

                Section {
                    Stepper(value: $extraMinutes, in: 0...600, step: 10) {
                        HStack {
                            Text("Extra-Aktivität")
                            Spacer()
                            Text("\(Int(extraMinutes)) min").monospacedDigit().foregroundStyle(.secondary)
                        }
                    }
                    let workoutMinutes = session.trainingMinutes(on: .now)
                    if workoutMinutes > 0 {
                        Label("\(Int(workoutMinutes)) min Krafttraining aus der App zählen schon", systemImage: "checkmark.circle.fill")
                            .font(.subheadline).foregroundStyle(Theme.training)
                    }
                } header: {
                    Text("Weiteres Training")
                } footer: {
                    Text("Zum Beispiel Radfahren, Laufen oder Fußball. Workouts aus der App zählen automatisch.")
                }
            }
            .themedList()
            .navigationTitle("Bewegung heute")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Fertig", action: save) }
            }
            .onAppear {
                guard !didLoad else { return }
                didLoad = true
                if let steps, steps.source == .manual { stepsText = String(Int(steps.value)) }
                extraMinutes = session.energy.extraMinutes(on: .now)
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func save() {
        let digits = stepsText.filter(\.isNumber)
        if !digits.isEmpty, let value = Double(digits) { session.energy.setManualSteps(value) }
        session.energy.setExtraMinutes(extraMinutes)
        dismiss()
    }
}

// MARK: - Food history (tap on the "Heute" hero)

/// What you ate, day by day: a week strip on top, entries grouped by meal.
struct FoodHistoryView: View {
    @Environment(SessionServices.self) private var session
    @State private var day = Calendar.current.startOfDay(for: .now)
    @State private var weekOffset = 0

    private enum Meal: Int, CaseIterable {
        case breakfast, lunch, snack, dinner

        var title: String {
            switch self {
            case .breakfast: "Frühstück"
            case .lunch: "Mittagessen"
            case .snack: "Snacks"
            case .dinner: "Abendessen"
            }
        }

        static func of(_ date: Date) -> Meal {
            switch Calendar.current.component(.hour, from: date) {
            case ..<11: .breakfast
            case ..<15: .lunch
            case ..<18: .snack
            default: .dinner
            }
        }
    }

    var body: some View {
        let _ = session.store.revision
        let entries = session.nutrition.entries(on: day).sorted { $0.consumedAt < $1.consumedAt }
        let totals = session.nutrition.dailyTotals(on: day)
        let goal = session.energyGoal(on: day)
        let grouped = Dictionary(grouping: entries, by: { Meal.of($0.consumedAt) })

        List {
            Section {
                weekStrip
                    .listRowInsets(EdgeInsets(top: 8, leading: 10, bottom: 8, trailing: 10))
            }

            Section {
                HStack(alignment: .firstTextBaseline) {
                    Text("\(Int(totals.calories.rounded()).formatted())").font(.title.weight(.heavy)).monospacedDigit()
                    Text("von \(goal.calories.formatted()) kcal").font(.subheadline).foregroundStyle(.secondary)
                    Spacer()
                    Text("\(entries.count) \(entries.count == 1 ? "Eintrag" : "Einträge")")
                        .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                }
                ChunkyProgressBar(value: totals.calories / Double(max(goal.calories, 1)), height: 12)
                MacroBar(label: "Eiweiß", grams: totals.protein, target: Double(goal.protein), color: MacroTag.protein.color)
                MacroBar(label: "Kohlenhydrate", grams: totals.carbs, target: Double(goal.carbs), color: MacroTag.carbs.color)
                MacroBar(label: "Fett", grams: totals.fat, target: Double(goal.fat), color: MacroTag.fat.color)
            } header: {
                Text(DateText.relativeDay(day))
            }

            if entries.isEmpty {
                Section {
                    Text(Calendar.current.isDateInToday(day) ? "Heute noch nichts eingetragen." : "An diesem Tag nichts eingetragen.")
                        .foregroundStyle(.secondary)
                }
            }
            ForEach(Meal.allCases, id: \.self) { meal in
                if let items = grouped[meal], !items.isEmpty {
                    Section {
                        ForEach(items) { entry in
                            FoodEntryRow(entry: entry)
                                .swipeActions {
                                    Button("Löschen", role: .destructive) { session.nutrition.deleteEntry(entry) }
                                }
                        }
                    } header: {
                        HStack {
                            Text(meal.title)
                            Spacer()
                            Text("\(Int(items.compactMap(\.calories).reduce(0, +).rounded()).formatted()) kcal")
                                .monospacedDigit().textCase(nil)
                        }
                    }
                }
            }
        }
        .themedList()
        .navigationTitle("Verlauf")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var weekStrip: some View {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        let end = calendar.date(byAdding: .day, value: -7 * weekOffset, to: today) ?? today
        let days = (0..<7).reversed().compactMap { calendar.date(byAdding: .day, value: -$0, to: end) }
        let logged = Set(session.nutrition.loggedDays(since: days.first ?? today).map { calendar.startOfDay(for: $0) })

        return HStack(spacing: 4) {
            Button { withAnimation(Theme.Motion.standard) { weekOffset += 1 } } label: {
                Image(systemName: "chevron.left").font(.subheadline.weight(.heavy)).frame(width: 28, height: 44)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Vorherige Woche")
            ForEach(days, id: \.self) { date in
                let isSelected = date == day
                Button { withAnimation(Theme.Motion.standard) { day = date } } label: {
                    VStack(spacing: 3) {
                        Text(DateText.weekdayShort(date).prefix(2)).font(.caption2.weight(.heavy))
                        Text("\(calendar.component(.day, from: date))").font(.subheadline.weight(.heavy)).monospacedDigit()
                        Circle().fill(logged.contains(date) ? Theme.accent : .clear).frame(width: 5, height: 5)
                    }
                    .frame(maxWidth: .infinity, minHeight: 52)
                }
                .buttonStyle(.tile(selected: isSelected, corner: 12))
                .accessibilityLabel(DateText.dayWithWeekday(date))
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
            Button { withAnimation(Theme.Motion.standard) { weekOffset = max(0, weekOffset - 1) } } label: {
                Image(systemName: "chevron.right").font(.subheadline.weight(.heavy)).frame(width: 28, height: 44)
            }
            .buttonStyle(.plain)
            .disabled(weekOffset == 0)
            .accessibilityLabel("Nächste Woche")
        }
    }
}

// MARK: - Recent foods as tiles with macro tags

/// A recent food as a 3D tile: tap logs the same amount again; macro tags hang from the bottom edge.
struct RecentFoodTile: View {
    let food: RecentFood
    let onLog: () -> Void
    let onEdit: () -> Void

    var body: some View {
        let tags = MacroTag.tags(for: food.product.per100g)
        VStack(alignment: .leading, spacing: -9) {
            Button(action: onLog) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        Image(systemName: "plus.circle.fill").foregroundStyle(Theme.accent)
                        Text(food.product.name).font(.subheadline.weight(.bold)).lineLimit(1)
                    }
                    Text("\(food.amount.formatted()) \(food.unit)\(food.calories.map { " · \($0.roundedText) kcal" } ?? "")")
                        .font(.caption).foregroundStyle(.secondary).monospacedDigit().lineLimit(1)
                }
                .padding(.horizontal, 12)
                .padding(.top, 9)
                .padding(.bottom, tags.isEmpty ? 9 : 16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.tile())
            .contextMenu {
                Button("Menge ändern", systemImage: "slider.horizontal.3", action: onEdit)
            }
            if !tags.isEmpty {
                HStack(spacing: 4) {
                    ForEach(tags, id: \.self) { MacroTagPill(tag: $0) }
                }
                .padding(.leading, 10)
                .allowsHitTesting(false)
            }
        }
        .frame(maxWidth: 240, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(food.product.name), \(food.amount.formatted()) \(food.unit) eintragen"
                            + (tags.isEmpty ? "" : ", " + tags.map(\.label).joined(separator: ", ")))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default, onLog)
        .accessibilityAction(named: "Menge ändern", onEdit)
    }
}

/// "proteinreich" / "kohlenhydratreich" / "fettreich" – a small tag in the macro's colour.
struct MacroTagPill: View {
    let tag: MacroTag

    var body: some View {
        HStack(spacing: 4) {
            Circle().fill(tag.color).frame(width: 6, height: 6)
            Text(tag.label).font(.caption2.weight(.heavy))
        }
        .foregroundStyle(.primary)
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(Capsule().fill(Theme.cardBackground))
        .overlay(Capsule().strokeBorder(tag.color, lineWidth: 1.5))
    }
}
