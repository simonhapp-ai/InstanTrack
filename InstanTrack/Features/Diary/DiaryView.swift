import SwiftUI
import InstanTrackKit

/// Left tab: the logbook – streak, calendar, the day's full summary, water, activity, InstanTrain.
struct DiaryView: View {
    @Environment(AppModel.self) private var model
    @State private var day: LocalDay?
    @State private var showCalendar = UIPreview.name == "calendar"
    @State private var microsExpanded = false
    @State private var editingMeal: Meal?

    private var selected: LocalDay { day ?? model.today }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    WeekStrip(selected: Binding(get: { selected }, set: { day = $0 }))
                    if model.data.profile != nil && !model.hasFlexibleGoal { FlexibleGoalCard() }
                    DaySummaryCard(day: selected)
                    MicrosCard(nutrients: model.nutrients(on: selected), expanded: $microsExpanded)
                    mealsCard
                    WaterCard(day: selected)
                    ActivityCard(day: selected)
                    InstanTrainCard()
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
            }
            .background(Theme.background)
            .navigationTitle(selected == model.today ? "Heute" : selected.date(calendar: model.calendar).formatted(.dateTime.weekday(.wide).day().month(.wide)))
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                // Calendar and your own flame side by side, profile top right – each its own key.
                KeyToolbarItem(placement: .topBarLeading) {
                    IconKey(symbol: "calendar", label: "Kalender", tint: Theme.accent) { showCalendar = true }
                }
                KeyToolbarItem(placement: .topBarLeading) {
                    StreakKey(count: model.diaryStreak, todayDone: !model.meals(on: model.today).isEmpty) { showCalendar = true }
                }
                KeyToolbarItem(placement: .topBarTrailing) { ProfileKey() }
            }
            .task(id: selected) { await model.refreshMovement(from: selected) }
            .sheet(isPresented: $showCalendar) {
                CalendarSheet { day = $0 }
            }
            .sheet(item: $editingMeal) { meal in MealDetailSheet(meal: meal) }
        }
    }

    private var mealsCard: some View {
        let meals = model.meals(on: selected)
        return CardSection("Mahlzeiten") {
            if meals.isEmpty {
                EmptyHint(symbol: "camera.fill", title: "Noch nichts eingetragen", message: "Tippe unten auf Erfassen – ein Foto reicht.")
            }
            ForEach(DaySlot.allCases, id: \.self) { slot in
                let inSlot = meals.filter { $0.slot == slot }
                if !inSlot.isEmpty {
                    Label(slot.title, systemImage: slot.symbol).font(.caption.weight(.heavy)).foregroundStyle(.secondary)
                    ForEach(inSlot) { meal in
                        Button { editingMeal = meal } label: { MealRow(meal: meal) }.buttonStyle(.plain)
                    }
                }
            }
        }
    }
}

struct MealRow: View {
    let meal: Meal

    var body: some View {
        HStack(spacing: 12) {
            if let image = PhotoStore.image(meal.photoFile) {
                Image(uiImage: image).resizable().scaledToFill().frame(width: 48, height: 48)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            } else {
                Text(meal.items.first?.food.emoji ?? "🍽️").font(.title2).frame(width: 48, height: 48)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Theme.background))
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(meal.title).font(.headline).lineLimit(1)
                HStack(spacing: 6) {
                    Text(meal.date.formatted(date: .omitted, time: .shortened)).font(.caption).foregroundStyle(.secondary)
                    if !meal.sentTo.isEmpty {
                        Label("\(meal.sentTo.count)", systemImage: "paperplane.fill").font(.caption.weight(.bold)).foregroundStyle(Theme.accent)
                    }
                }
            }
            Spacer()
            Text("\((meal.nutrients.kcal ?? 0).kcalText) kcal").font(.subheadline.weight(.heavy)).monospacedDigit()
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// Seven days around the selected one – tap to switch.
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

/// The day's whole summary table: kcal ring, remaining, macros vs goal, burned.
struct DaySummaryCard: View {
    @Environment(AppModel.self) private var model
    let day: LocalDay

    var body: some View {
        let eaten = model.nutrients(on: day)
        let budget = model.budget(on: day)
        let goals = budget.goals
        let kcal = eaten.kcal ?? 0
        Card {
            HStack(spacing: 18) {
                ProgressRing(value: kcal / goals.kcal, color: Theme.kcal, lineWidth: 13) {
                    VStack(spacing: 0) {
                        Text(abs(goals.kcal - kcal).kcalText).font(.title.weight(.heavy)).monospacedDigit()
                        Text(kcal <= goals.kcal ? "kcal übrig" : "kcal drüber").font(.caption.weight(.bold)).foregroundStyle(.secondary)
                    }
                }
                .frame(width: 128, height: 128)
                VStack(alignment: .leading, spacing: 8) {
                    if model.hasFlexibleGoal {
                        summaryLine("Grundziel", budget.base.kcal, symbol: "person.fill", tint: Theme.accent)
                        summaryLine("Schritte", budget.stepKcal, symbol: "figure.walk", tint: Theme.activity, prefix: "+ ")
                        summaryLine("Sport", budget.sportKcal, symbol: "dumbbell.fill", tint: Theme.activity, prefix: "+ ")
                        Rectangle().fill(Theme.border).frame(height: 1.5)
                    }
                    summaryLine("Ziel", goals.kcal, symbol: "target", tint: Theme.accent)
                    summaryLine("Gegessen", kcal, symbol: "fork.knife", tint: Theme.kcal)
                }
            }
            if model.goalMet(on: day) {
                Label("Tagesziel erreicht", systemImage: "checkmark.seal.fill").font(.subheadline.weight(.heavy)).foregroundStyle(Theme.teal)
            }
            HStack(spacing: 12) {
                MacroColumn(title: "Eiweiß", value: eaten.protein, goal: goals.protein, color: Theme.protein)
                MacroColumn(title: "Kohlenh.", value: eaten.carbs, goal: goals.carbs, color: Theme.carbs)
                MacroColumn(title: "Fett", value: eaten.fat, goal: goals.fat, color: Theme.fat)
            }
        }
    }

    private func summaryLine(_ title: String, _ value: Double, symbol: String, tint: Color, prefix: String = "") -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).font(.caption.weight(.heavy)).foregroundStyle(tint).frame(width: 18)
            Text(title).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
            Spacer(minLength: 4)
            Text("\(prefix)\(value.kcalText)").font(.subheadline.weight(.heavy)).monospacedDigit().lineLimit(1)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Glasses of water: one tap per glass, long-press to remove one.
struct WaterCard: View {
    @Environment(AppModel.self) private var model
    let day: LocalDay
    private let glass: Double = 250

    var body: some View {
        let ml = model.water(on: day)
        let goal = model.goals.waterMl
        let glasses = Int((goal / glass).rounded(.up))
        let filled = Int((ml / glass).rounded(.down))
        CardSection(title: "Wasser") {
            Text("\(String(format: "%.2f", ml / 1000).replacingOccurrences(of: ".", with: ",")) / \(String(format: "%.1f", goal / 1000).replacingOccurrences(of: ".", with: ",")) l")
                .font(.subheadline.weight(.heavy)).monospacedDigit().foregroundStyle(Theme.water)
        } content: {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 5), spacing: 10) {
                ForEach(0..<max(glasses, filled + 1), id: \.self) { index in
                    let full = index < filled
                    Button {
                        withAnimation(Theme.Motion.standard) { model.addWater(full && index == filled - 1 ? -glass : glass, on: day) }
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
            Text("Tippe ein Glas pro 250 ml – das letzte volle Glas nimmt eins weg.").font(.caption2).foregroundStyle(.secondary)
        }
    }
}

/// Steps (Apple Health), sports (manual or InstanTrain) and burned energy.
struct ActivityCard: View {
    @Environment(AppModel.self) private var model
    let day: LocalDay
    @State private var showAdd = false

    var body: some View {
        let activities = model.activities(on: day)
        let steps = model.steps(on: day)
        let sportSteps = model.budget(on: day).sportSteps
        CardSection(title: "Aktivität") {
            Button { showAdd = true } label: { Label("Sport", systemImage: "plus").font(.subheadline.weight(.bold)) }
                .foregroundStyle(Theme.accent)
        } content: {
            HStack(spacing: 14) {
                IconTile(symbol: "figure.walk", tint: Theme.activity, size: 44)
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
                    if steps == nil { Text("Aus Apple Health – wenn erlaubt.").font(.caption2).foregroundStyle(.secondary) }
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
                }
                .contextMenu {
                    if activity.source != .appleHealth {
                        Button("Löschen", role: .destructive) { model.deleteActivity(activity.id) }
                    }
                }
                .accessibilityElement(children: .combine)
            }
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
    }
}

/// The box that connects the two Instan apps.
struct InstanTrainCard: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Card {
            HStack(spacing: 14) {
                IconTile(symbol: "dumbbell.fill", tint: Theme.water, size: 48)
                VStack(alignment: .leading, spacing: 3) {
                    Text("InstanTrain").font(.headline)
                    Text(model.data.instanTrainConnected ? "Verbunden – deine Trainings erscheinen hier automatisch."
                                                         : "Verbinde deine Trainings-App: Workouts und Kalorien kommen von selbst.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 4)
            }
            if model.data.instanTrainConnected {
                Button("Trennen") { model.setInstanTrainConnected(false) }.buttonStyle(.secondary)
            } else {
                Button("Verbinden") { model.setInstanTrainConnected(true) }.buttonStyle(.chunky(.water, size: .large))
                Text("Funktioniert, sobald beide Apps dasselbe Instan-Konto nutzen.").font(.caption2).foregroundStyle(.secondary)
            }
        }
    }
}
