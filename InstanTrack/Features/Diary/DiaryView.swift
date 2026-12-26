import SwiftUI
import InstanTrackKit

/// Left tab: the day at a glance – how much is left, what was eaten. Everything else is one line each under "Mehr vom Tag"
/// and unfolds on tap (one at a time), so nobody faces all numbers at once.
struct DiaryView: View {
    @Environment(AppModel.self) private var model
    @State private var day: LocalDay?
    @State private var showCalendar = UIPreview.name == "calendar"
    @State private var editingMeal: Meal?

    private var selected: LocalDay { day ?? model.today }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    WeekStrip(selected: Binding(get: { selected }, set: { day = $0 }))
                    if model.data.profile != nil && !model.hasFlexibleGoal { FlexibleGoalCard() }
                    DaySummaryCard(day: selected)
                    mealsCard
                    DayExtrasCard(day: selected)
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
            }
            .background(Theme.background)
            .navigationTitle(selected == model.today ? "Heute" : selected.date(calendar: model.calendar).formatted(.dateTime.weekday(.wide).day().month(.wide)))
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                KeyToolbarItem(placement: .topBarLeading) {
                    StreakKey(count: model.diaryStreak, todayDone: !model.meals(on: model.today).isEmpty) { showCalendar = true }
                }
                ProfileToolbarItem(needsAttention: !model.openPoints.isEmpty)
            }
            .task(id: selected) { await model.refreshMovement(from: selected) }
            .sheet(isPresented: $showCalendar) {
                CalendarSheet { day = $0 }
            }
            .onAppear { if UIPreview.name == "diary-past" { day = model.today.adding(days: -12) } }
            .onAppear { if UIPreview.name == "diary-meal" { editingMeal = model.meals(on: model.today).first } }
            .sheet(item: $editingMeal) { meal in MealDetailSheet(meal: meal) }
        }
    }

    private var mealsCard: some View {
        let meals = model.meals(on: selected)
        return CardSection("Mahlzeiten") {
            // Always all three with a "+": the way to add something later is the same as for today.
            ForEach(DaySlot.allCases, id: \.self) { slot in
                let inSlot = meals.filter { $0.slot == slot }
                if inSlot.isEmpty {
                    Button { model.startMeal(slot, on: selected) } label: {
                        HStack(spacing: 12) {
                            Image(systemName: slot.symbol).font(.headline.weight(.bold)).foregroundStyle(.secondary).frame(width: 28)
                            Text(slot.title).font(.headline)
                            Spacer()
                            Image(systemName: "plus").font(.headline.weight(.heavy)).foregroundStyle(Theme.accent)
                        }
                        .padding(.horizontal, 14).frame(maxWidth: .infinity, minHeight: 52)
                    }
                    .buttonStyle(.tile(selected: false, corner: 14))
                    .accessibilityLabel(selected == model.today ? "\(slot.title) eintragen" : "\(slot.title) nachtragen")
                } else {
                    HStack {
                        Label(slot.title, systemImage: slot.symbol).font(.subheadline.weight(.heavy)).foregroundStyle(.secondary)
                        Spacer()
                        Button { model.startMeal(slot, on: selected) } label: {
                            Image(systemName: "plus").font(.subheadline.weight(.heavy)).foregroundStyle(Theme.accent)
                                .frame(width: 34, height: 34).background(Circle().fill(Theme.accentSoft))
                                .frame(width: 44, height: 44).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Mehr zu \(slot.title) eintragen")
                    }
                    ForEach(inSlot) { meal in
                        Button { editingMeal = meal } label: { MealRow(meal: meal) }.buttonStyle(.plain)
                    }
                }
            }
        }
    }
}

extension Meal {
    /// The time it was logged; for something added later that would be the wrong time.
    var whenText: String { isAddedLater() ? "nachgetragen" : date.formatted(date: .omitted, time: .shortened) }
}

struct MealRow: View {
    let meal: Meal

    var body: some View {
        HStack(spacing: 12) {
            if let image = PhotoStore.thumbnail(meal.photoFile) {
                Image(uiImage: image).resizable().scaledToFill().frame(width: 48, height: 48)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            } else {
                FoodIcon(emoji: meal.items.first?.food.emoji ?? "", name: meal.items.first?.food.name ?? "?", size: 22).frame(width: 48, height: 48)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Theme.background))
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(meal.title).font(.headline).lineLimit(1)
                HStack(spacing: 6) {
                    Text(meal.whenText).font(.caption).foregroundStyle(.secondary)
                    if !meal.sentTo.isEmpty {
                        Label("\(meal.sentTo.count)", systemImage: "paperplane.fill").font(.caption.weight(.bold)).foregroundStyle(Theme.accent)
                    }
                }
            }
            Spacer()
            Text("\(meal.nutrients.kcal?.kcalText ?? "–") kcal").font(.subheadline.weight(.heavy)).monospacedDigit()
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// The last seven days – tap to switch (diary, and the day of a meal when sending).
struct WeekStrip: View {
    @Environment(AppModel.self) private var model
    @Binding var selected: LocalDay

    var body: some View {
        let days = (-6...0).map { model.today.adding(days: $0, calendar: model.calendar) }
        HStack(spacing: 6) {
            ForEach(days, id: \.self) { day in
                let isSelected = day == selected
                let logged = !model.meals(on: day).isEmpty
                let met = model.goalMet(on: day)
                Button { withAnimation(Theme.Motion.standard) { selected = day } } label: {
                    VStack(spacing: 4) {
                        Text(day.date(calendar: model.calendar).formatted(.dateTime.weekday(.narrow)))
                            .font(.caption2.weight(.heavy)).foregroundStyle(isSelected ? Theme.accent : .secondary)
                        Text("\(day.day)").font(.subheadline.weight(.heavy)).monospacedDigit()
                        Circle().fill(met ? Theme.teal : logged ? Theme.accent.opacity(0.5) : Theme.track).frame(width: 7, height: 7)
                    }
                    .frame(maxWidth: .infinity, minHeight: 64)
                }
                .buttonStyle(.tile(selected: isSelected, corner: 14))
                .accessibilityLabel(day.date(calendar: model.calendar).formatted(date: .complete, time: .omitted) + (met ? ", Ziel erreicht" : logged ? ", eingetragen" : ""))
            }
        }
    }
}

/// The one card that matters: what is left today, eaten of goal, the three macros. How the goal comes about unfolds.
struct DaySummaryCard: View {
    @Environment(AppModel.self) private var model
    let day: LocalDay
    @State private var showsGoal = false

    var body: some View {
        // Nothing logged is really zero, not unknown.
        let eaten = model.meals(on: day).isEmpty ? Nutrients(kcal: 0, protein: 0, carbs: 0, fat: 0) : model.nutrients(on: day)
        let budget = model.budget(on: day)
        let goals = budget.goals
        let kcal = eaten.kcal ?? 0
        Card {
            HStack(spacing: 20) {
                ProgressRing(value: kcal / goals.kcal, color: Theme.kcal, lineWidth: 13) {
                    VStack(spacing: 0) {
                        Text(abs(goals.kcal - kcal).kcalText).font(.title.weight(.heavy)).monospacedDigit()
                        Text(kcal <= goals.kcal ? "kcal übrig" : "kcal drüber").font(.caption.weight(.bold)).foregroundStyle(.secondary)
                    }
                }
                .frame(width: 128, height: 128)
                VStack(alignment: .leading, spacing: 10) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text("Gegessen").font(.subheadline).foregroundStyle(.secondary)
                        Text("\(kcal.kcalText) kcal").font(.title3.weight(.heavy)).monospacedDigit()
                    }
                    VStack(alignment: .leading, spacing: 0) {
                        Text("Tagesziel").font(.subheadline).foregroundStyle(.secondary)
                        Text("\(goals.kcal.kcalText) kcal").font(.title3.weight(.heavy)).monospacedDigit()
                    }
                }
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .combine)
            if model.goalMet(on: day) {
                Label("Tagesziel erreicht", systemImage: "checkmark.seal.fill").font(.subheadline.weight(.heavy)).foregroundStyle(Theme.teal)
            }
            HStack(spacing: 12) {
                MacroColumn(title: "Eiweiß", value: eaten.protein, goal: goals.protein, color: Theme.protein)
                MacroColumn(title: "Kohlenh.", value: eaten.carbs, goal: goals.carbs, color: Theme.carbs)
                MacroColumn(title: "Fett", value: eaten.fat, goal: goals.fat, color: Theme.fat)
            }
            if model.hasFlexibleGoal {
                Rectangle().fill(Theme.border).frame(height: 1.5)
                FoldHeader(symbol: "target", tint: Theme.accent, title: "So entsteht dein Ziel",
                           detail: budget.stepKcal + budget.sportKcal > 0 ? "+ \((budget.stepKcal + budget.sportKcal).kcalText) kcal durch Bewegung" : "Grundziel, wächst mit Bewegung",
                           isOpen: showsGoal) { showsGoal.toggle() }
                if showsGoal {
                    summaryLine("Grundziel", budget.base.kcal, symbol: "person.fill", tint: Theme.accent)
                    summaryLine(budget.stepsAreEstimate ? "Schritte, geschätzt" : "Schritte", budget.stepKcal, symbol: "figure.walk", tint: Theme.activity, prefix: "+ ")
                    summaryLine("Sport", budget.sportKcal, symbol: "dumbbell.fill", tint: Theme.activity, prefix: "+ ")
                    summaryLine("Tagesziel", goals.kcal, symbol: "target", tint: Theme.accent, prefix: "= ")
                }
            }
        }
    }

    private func summaryLine(_ title: String, _ value: Double, symbol: String, tint: Color, prefix: String = "") -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).font(.caption.weight(.heavy)).foregroundStyle(tint).frame(width: 18)
            Text(title).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
            Spacer(minLength: 4)
            Text("\(prefix)\(value.kcalText) kcal").font(.subheadline.weight(.heavy)).monospacedDigit().lineLimit(1)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Water, movement and micronutrients: one line each with the value that counts; a tap unfolds one of them.
struct DayExtrasCard: View {
    private enum Extra { case water, movement, micros }

    @Environment(AppModel.self) private var model
    let day: LocalDay
    @State private var open: Extra? = UIPreview.name == "diary-water" ? .water : UIPreview.name == "diary-movement" ? .movement : nil

    var body: some View {
        let nutrients = model.nutrients(on: day)
        let micros = MicroRanking.all(nutrients)
        let budget = model.budget(on: day)
        CardSection("Mehr vom Tag") {
            HStack(spacing: 10) {
                FoldHeader(symbol: "drop.fill", tint: Theme.water, title: "Wasser",
                           detail: "\(liters(model.water(on: day))) von \(liters(model.goals.waterMl)) l", isOpen: open == .water) { toggle(.water) }
                Button { withAnimation(Theme.Motion.standard) { model.addWater(WaterGlasses.glass, on: day) } } label: { Label("Glas", systemImage: "plus") }
                    .buttonStyle(.chunky(.water))
                    .accessibilityLabel("Ein Glas Wasser hinzufügen")
            }
            if open == .water { WaterGlasses(day: day) }
            divider
            FoldHeader(symbol: "figure.walk", tint: Theme.activity, title: "Bewegung",
                       detail: movement(budget), isOpen: open == .movement) { toggle(.movement) }
            if open == .movement { MovementDetails(day: day) }
            divider
            FoldHeader(symbol: "pills.fill", tint: Theme.fat, title: "Vitamine & Mineralstoffe",
                       detail: micros.isEmpty ? "Noch keine Werte" : "\(micros.count { $0.fraction >= 1 }) von \(micros.count) gedeckt",
                       isOpen: open == .micros, canOpen: !micros.isEmpty) { toggle(.micros) }
            if open == .micros, !micros.isEmpty { MicroList(nutrients: nutrients) }
        }
    }

    private var divider: some View { Rectangle().fill(Theme.border).frame(height: 1.5) }

    private func toggle(_ extra: Extra) { open = open == extra ? nil : extra }

    private func movement(_ budget: EnergyBudget) -> String {
        let steps = model.steps(on: day).map { "\(Int($0).formatted()) Schritte" }
        let sport = model.activities(on: day).reduce(0) { $0 + $1.minutes }
        let parts = [steps, sport > 0 ? "\(sport) min Sport" : nil].compactMap { $0 }
        return parts.isEmpty ? "Schritte und Sport" : parts.joined(separator: " · ")
    }

    private func liters(_ ml: Double) -> String { (ml / 1000).formatted(.number.precision(.fractionLength(0...2)).locale(Locale(identifier: "de_DE"))) }
}

/// One drop per glass: tap an empty one = drunk, the last full one = take it back.
struct WaterGlasses: View {
    @Environment(AppModel.self) private var model
    let day: LocalDay
    static let glass: Double = 250

    var body: some View {
        let glasses = Int((model.goals.waterMl / Self.glass).rounded(.up))
        let filled = Int((model.water(on: day) / Self.glass).rounded(.down))
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 5), spacing: 10) {
            ForEach(0..<max(glasses, filled + 1), id: \.self) { index in
                let full = index < filled
                Button {
                    withAnimation(Theme.Motion.standard) { model.addWater(full && index == filled - 1 ? -Self.glass : Self.glass, on: day) }
                } label: {
                    Image(systemName: full ? "drop.fill" : "drop")
                        .font(.system(size: 22, weight: .bold))
                        .foregroundStyle(full ? Color.white : Theme.water)
                        .frame(maxWidth: .infinity, minHeight: 46)
                }
                .buttonStyle(.chunky(full ? .water : .neutral))
                .accessibilityLabel(full ? "Glas \(index + 1) getrunken" : "Glas Wasser hinzufügen")
            }
        }
        Text("Ein Tropfen ist ein Glas mit 250 ml. Tippe das letzte volle an, um es wieder wegzunehmen.").font(.caption).foregroundStyle(.secondary)
    }
}

/// Steps (Apple Health), sports (manual or InstanTrain) and burned energy.
struct MovementDetails: View {
    @Environment(AppModel.self) private var model
    let day: LocalDay
    @State private var showAdd = false

    var body: some View {
        let activities = model.activities(on: day)
        let steps = model.steps(on: day)
        let sportSteps = model.budget(on: day).sportSteps
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(steps.map { Int($0).formatted() } ?? "–").font(.headline.weight(.heavy)).monospacedDigit()
                        Text("Schritte").font(.subheadline).foregroundStyle(.secondary)
                        Spacer()
                        Text("Ziel \(Int(model.data.stepsGoal).formatted())").font(.caption).foregroundStyle(.secondary)
                    }
                    ChunkyProgressBar(value: (steps ?? 0) / model.data.stepsGoal, color: Theme.activity, height: 9)
                    if model.hasFlexibleGoal && sportSteps > 0 {
                        Text("Davon ca. \(Int(sportSteps).formatted()) beim Sport – sie zählen dort.").font(.caption2).foregroundStyle(.secondary)
                    }
                    if steps == nil {
                        Text(model.budget(on: day).stepsAreEstimate
                             ? "Apple Health liefert keine Schritte. Dein Ziel rechnet deshalb mit rund \(Int(EnergyBudget.typicalSteps).formatted()) am Tag."
                             : "Aus Apple Health – wenn erlaubt.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            ForEach(activities) { activity in
                Rectangle().fill(Theme.border).frame(height: 1.5)
                HStack(spacing: 12) {
                    IconTile(symbol: activity.kind.symbol, tint: activity.source == .instanTrain ? Theme.water : Theme.activity, size: 40)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(activity.kind.title).font(.headline)
                        Text("\(activity.minutes) min · \(sourceText(activity))").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text("+ \(activity.extraKcal.kcalText) kcal").font(.subheadline.weight(.heavy)).monospacedDigit()
                    if activity.source != .appleHealth {
                        Button { withAnimation(Theme.Motion.standard) { model.deleteActivity(activity.id) } } label: {
                            Image(systemName: "trash").font(.subheadline.weight(.bold)).foregroundStyle(Theme.negative).frame(width: 36, height: 44)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(activity.kind.title) löschen")
                    }
                }
            }
            Button { showAdd = true } label: { Label("Sport eintragen", systemImage: "plus").frame(maxWidth: .infinity) }
                .buttonStyle(.secondary)
        }
        .sheet(isPresented: $showAdd) { AddActivitySheet(day: day) }
    }

    private func sourceText(_ activity: Activity) -> String {
        switch activity.source {
        case .manual: "geschätzt"
        case .appleHealth: activity.kcalIsEstimate ? "Apple Health, geschätzt" : "Apple Health"
        case .instanTrain: "aus InstanTrain"
        }
    }
}

struct AddActivitySheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let day: LocalDay
    @State private var kind: ActivityKind = .running
    @State private var minutes = 30

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
                        ForEach(ActivityKind.allCases, id: \.self) { option in
                            Button { kind = option } label: {
                                VStack(spacing: 6) {
                                    Image(systemName: option.symbol).font(.title2.weight(.bold))
                                    Text(option.title).font(.caption.weight(.bold)).lineLimit(1).minimumScaleFactor(0.8)
                                }
                                .frame(maxWidth: .infinity, minHeight: 74)
                            }
                            .buttonStyle(.tile(selected: kind == option))
                        }
                    }
                    Card {
                        CardRow(title: "Dauer", showsDivider: false) {
                            HStack(spacing: 10) {
                                Button { minutes = max(5, minutes - 5) } label: { Image(systemName: "minus").frame(width: 40) }.buttonStyle(.secondary)
                                Text("\(minutes) min").font(.headline.weight(.heavy)).monospacedDigit().frame(minWidth: 70)
                                Button { minutes = min(600, minutes + 5) } label: { Image(systemName: "plus").frame(width: 40) }.buttonStyle(.secondary)
                            }
                        }
                        let gross = Activity.estimatedKcal(kind: kind, minutes: minutes, weightKg: model.data.profile?.weightKg ?? 70)
                        let extra = Activity(date: .now, kind: kind, minutes: minutes, kcal: gross, kcalIsEstimate: true, source: .manual).extraKcal
                        Text("≈ + \(extra.kcalText) kcal für dein Tagesziel – geschätzt aus Dauer, Sportart und Gewicht. Was dein Körper in Ruhe verbraucht, steckt schon im Grundziel.").font(.caption).foregroundStyle(.secondary)
                    }
                }
                .padding(20)
            }
            .background(Theme.background)
            .navigationTitle("Sport eintragen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Sichern") { model.addActivity(kind: kind, minutes: minutes, on: day); dismiss() }.fontWeight(.bold)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}

/// The second Instan app. The connection does not exist yet, so nothing here pretends it does.
struct InstanTrainCard: View {
    var body: some View {
        Card {
            HStack(spacing: 14) {
                IconTile(symbol: "dumbbell.fill", tint: Theme.water, size: 48)
                VStack(alignment: .leading, spacing: 3) {
                    Text("InstanTrain").font(.headline)
                    Text("Bald kommen deine Trainings von dort ins Tagebuch. Bis dahin zählen Apple Health und was du selbst einträgst.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 4)
                SourceTag(text: "bald")
            }
            .accessibilityElement(children: .combine)
        }
    }
}
