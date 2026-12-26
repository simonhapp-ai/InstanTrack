import SwiftUI
import InstanTrackKit

/// Month calendar: turquoise = goal reached, pink = logged, empty = nothing. Plus the streak.
struct CalendarSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let pick: (LocalDay) -> Void
    @State private var monthOffset = 0

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    HStack(spacing: 12) {
                        streakTile(value: model.diaryStreak, title: "Aktuelle Serie") { Flame3D(size: 52, lit: model.diaryStreak > 0) }
                        streakTile(value: DiaryStreak.longest(loggedDays: model.streakDays, calendar: model.calendar),
                                   title: "Längste Serie") { Trophy3D(size: 52) }
                    }
                    Card {
                        HStack {
                            Button { monthOffset -= 1 } label: { Image(systemName: "chevron.left").frame(width: 40, height: 30) }
                                .buttonStyle(.secondary).accessibilityLabel("Voriger Monat")
                            Spacer()
                            Text(monthStart.formatted(.dateTime.month(.wide).year())).font(.headline.weight(.heavy))
                            Spacer()
                            Button { monthOffset += 1 } label: { Image(systemName: "chevron.right").frame(width: 40, height: 30) }
                                .buttonStyle(.secondary).disabled(monthOffset >= 0).accessibilityLabel("Nächster Monat")
                        }
                        grid
                        HStack(spacing: 14) {
                            legend(Theme.teal, "Ziel erreicht")
                            legend(Theme.accent.opacity(0.45), "Eingetragen")
                        }
                        .font(.caption)
                    }
                }
                .padding(20)
            }
            .background(Theme.background)
            .navigationTitle("Serie & Kalender")
            .navigationBarTitleDisplayMode(.inline)
            .doneButton { dismiss() }
        }
    }

    private var monthStart: Date {
        let cal = model.calendar
        let start = cal.date(from: cal.dateComponents([.year, .month], from: model.now())) ?? model.now()
        return cal.date(byAdding: .month, value: monthOffset, to: start) ?? start
    }

    private var grid: some View {
        let cal = model.calendar
        let days = cal.range(of: .day, in: .month, for: monthStart)?.count ?? 30
        let weekday = cal.component(.weekday, from: monthStart)
        let leading = (weekday - cal.firstWeekday + 7) % 7
        let symbols = Array(cal.veryShortStandaloneWeekdaySymbols[(cal.firstWeekday - 1)...] + cal.veryShortStandaloneWeekdaySymbols[..<(cal.firstWeekday - 1)])
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 7), spacing: 6) {
            // Distinct ids per cell kind – shared Int ids made the grid drop days.
            ForEach(Array(symbols.enumerated()), id: \.offset) { index, symbol in
                Text(symbol).font(.caption.weight(.heavy)).foregroundStyle(.secondary).id("h\(index)")
            }
            ForEach(0..<leading, id: \.self) { index in Color.clear.frame(height: 40).id("b\(index)") }
            ForEach(1...days, id: \.self) { number in
                let date = cal.date(byAdding: .day, value: number - 1, to: monthStart) ?? monthStart
                let day = LocalDay(date, calendar: cal)
                let met = model.goalMet(on: day)
                let logged = !model.meals(on: day).isEmpty
                let future = day > model.today
                Button { pick(day); dismiss() } label: {
                    Text("\(number)")
                        .font(.subheadline.weight(.heavy)).monospacedDigit()
                        .foregroundStyle(met ? Color.white : future ? Color.secondary : Color.primary)
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .background(Circle().fill(met ? Theme.teal : logged ? Theme.accent.opacity(0.45) : Color.clear))
                        .overlay(Circle().strokeBorder(day == model.today ? Theme.accent : .clear, lineWidth: 2))
                }
                .buttonStyle(.plain)
                .disabled(future)
                .id("d\(number)")
                .accessibilityLabel(date.formatted(date: .complete, time: .omitted) + (met ? ", Ziel erreicht" : logged ? ", eingetragen" : ""))
            }
        }
    }

    private func streakTile(value: Int, title: String, @ViewBuilder icon: () -> some View) -> some View {
        Card {
            icon()
            Text("\(value) \(value == 1 ? "Tag" : "Tage")").font(.title2.weight(.heavy)).monospacedDigit()
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    private func legend(_ color: Color, _ text: String) -> some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 12, height: 12)
            Text(text).foregroundStyle(.secondary)
        }
    }
}

/// A logged meal: photo, foods (amounts editable), nutrition, delete.
struct MealDetailSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State var meal: Meal
    @State private var editing: LoggedFood?
    @State private var microsExpanded = false
    @State private var isSearching = false

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let image = PhotoStore.thumbnail(meal.photoFile) {
                        Image(uiImage: image).resizable().scaledToFill().frame(maxWidth: .infinity).frame(height: 200)
                            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                    }
                    MealSummaryCard(meal: meal.nutrients, dayBefore: restOfDay, goals: model.goals(on: day), dayTitle: "Dein ganzer Tag")
                    CardSection("Lebensmittel") {
                        EditableFoodList(items: meal.items, edit: { editing = $0 },
                                         remove: meal.items.count > 1 ? { item in change { $0.removeAll { $0.id == item.id } } } : nil)
                    }
                    FoodAddCard(title: "Etwas vergessen?", present: meal.items, showsRecent: false, isSearching: $isSearching, add: { item in change { $0.append(item) } }) { editing = $0 }
                    CardSection("Welche Mahlzeit?") {
                        SlotTiles(selection: Binding(get: { meal.slot }, set: { meal.slot = $0; model.updateMeal(meal) }), tracked: [])
                        if !meal.sentTo.isEmpty {
                            Text("Ändert nur dein Tagebuch – gesendet bleibt, wie es war.").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    MicrosCard(nutrients: meal.nutrients, expanded: $microsExpanded)
                    Button("Mahlzeit löschen", role: .destructive) { model.deleteMeal(meal.id); dismiss() }
                        .buttonStyle(.chunky(.destructive, size: .large))
                }
                .padding(20)
            }
            .scrollDismissesKeyboard(.interactively)
            .foodAddScroll(isSearching, proxy)
            }
            .background(Theme.background)
            .navigationTitle("\(meal.slot.title) · \(meal.whenText)")
            .navigationBarTitleDisplayMode(.inline)
            .doneButton { dismiss() }
            .sheet(item: $editing) { item in
                AmountSheet(food: item.food, origin: item.origin, existing: item) { updated in
                    change { items in
                        if let index = items.firstIndex(where: { $0.id == updated.id }) { items[index] = updated } else { items.append(updated) }
                    }
                }
            }
        }
    }

    private var day: LocalDay { meal.day(calendar: model.calendar) }
    private var restOfDay: Nutrients { Nutrients.sum(model.meals(on: day).filter { $0.id != meal.id }.map(\.nutrients)) }

    private func change(_ edit: (inout [LoggedFood]) -> Void) {
        edit(&meal.items)
        model.updateMeal(meal)
    }
}
