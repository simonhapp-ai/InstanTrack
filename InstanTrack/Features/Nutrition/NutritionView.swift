import SwiftUI
import InstanTrackKit

/// Food logging with the fastest paths on top: type what you ate, scan, or re-log a recent
/// food with one tap. The streak and rings show right away that today counts.
struct NutritionView: View {
    /// Opens the history right away (debug screenshots).
    var opensHistory = false
    @Environment(SessionServices.self) private var session
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isAddingFood = false
    @State private var quickText = ""
    @State private var destination: Destination?
    @State private var route: AddFoodView.Route?
    @State private var lastRelogged: String?
    @State private var isShowingHistory = false
    @State private var isEditingActivity = false
    @FocusState private var isTyping: Bool

    enum Destination: Hashable {
        case describe(String), barcode, search
    }

    var body: some View {
        let _ = session.store.revision
        let totals = session.nutrition.dailyTotals(on: .now)
        let entries = session.nutrition.entries(on: .now)
        let goal = session.energyGoal()
        let streak = session.foodStreak()

        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                CoachCard(message: CoachEngine.nutrition(.init(
                    calories: totals.calories, calorieTarget: Double(goal.calories),
                    protein: totals.protein, proteinTarget: Double(goal.protein),
                    streak: streak, hour: Calendar.current.component(.hour, from: .now)
                )))

                CardSection(title: "Heute") {
                    Label(streak.isCurrentDone ? "Tag gezählt · \(streak.count)" : "Serie \(streak.count)",
                          systemImage: streak.isCurrentDone ? "flame.fill" : "flame")
                        .font(.caption.weight(.heavy))
                        .foregroundStyle(Theme.accent)
                        .contentTransition(.numericText())
                        .animation(reduceMotion ? nil : .spring(response: 0.4, dampingFraction: 0.7), value: streak)
                } content: {
                    Button { isShowingHistory = true } label: {
                        TodayNutritionHero(totals: totals, goal: goal, entryCount: entries.count)
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Zeigt, was du gegessen hast")
                }

                CardSection("Schnell eintragen") {
                    HStack(spacing: 8) {
                        Image(systemName: "text.bubble").foregroundStyle(.secondary).accessibilityHidden(true)
                        TextField("z. B. 250 g Magerquark und 1 Banane", text: $quickText, axis: .vertical)
                            .lineLimit(1...3)
                            .focused($isTyping)
                            .submitLabel(.go)
                            .onSubmit(describe)
                            .accessibilityLabel("Beschreiben, was du gegessen hast")
                        if !quickText.trimmingCharacters(in: .whitespaces).isEmpty {
                            Button("Eintragen", action: describe).buttonStyle(.chunky(.primary, size: .compact))
                        }
                    }
                    .padding(12)
                    .background(Theme.background, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    HStack(spacing: 10) {
                        quickButton("Scannen", "barcode.viewfinder") { destination = .barcode }
                        quickButton("Suchen", "magnifyingglass") { destination = .search }
                        quickButton("Mehr", "plus") { isAddingFood = true }
                    }
                }

                let recent = session.nutrition.recentFoods(limit: 10)
                if !recent.isEmpty {
                    CardSection("Zuletzt gegessen · 1 Tipp zum Eintragen") {
                        FlowLayout(spacing: 8) {
                            ForEach(recent) { food in
                                RecentFoodTile(food: food) { relog(food) } onEdit: { route = .product(food.product) }
                            }
                        }
                        .padding(.vertical, 4)
                        if let lastRelogged {
                            Label("\(lastRelogged) eingetragen", systemImage: "checkmark.circle.fill")
                                .font(.footnote).foregroundStyle(Theme.positive)
                                .transition(.opacity)
                        }
                    }
                }

                CardSection("Dein Bedarf heute") {
                    EnergyBreakdownCard { isEditingActivity = true }
                }
            }
            .padding()
        }
        .background(Theme.background)
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("Ernährung")
        .sensoryFeedback(.success, trigger: lastRelogged)
        .task { await session.energy.refreshHealthSteps(from: session.health) }
        .onAppear { if opensHistory { isShowingHistory = true } }
        .sheet(isPresented: $isAddingFood) { AddFoodView() }
        .sheet(isPresented: $isEditingActivity) { ActivityEntrySheet().environment(session) }
        .navigationDestination(isPresented: $isShowingHistory) { FoodHistoryView() }
        .navigationDestination(item: $destination) { destination in
            switch destination {
            case .describe(let text):
                AIFoodInputView(initialText: text) { self.destination = nil }
            case .barcode:
                BarcodeLookupView { result in self.destination = nil; route = result }
            case .search:
                FoodSearchView { result in self.destination = nil; route = result }
            }
        }
        .navigationDestination(item: $route) { route in
            switch route {
            case .product(let product): FoodAmountView(product: product) { self.route = nil }
            case .lookup(let result): FoodAmountView(lookup: result) { self.route = nil }
            case .manual(let barcode): FoodAmountView(manualBarcode: barcode) { self.route = nil }
            }
        }
    }

    private func describe() {
        let text = quickText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count >= 2 else { return }
        isTyping = false
        quickText = ""
        destination = .describe(text)
    }

    private func relog(_ food: RecentFood) {
        session.nutrition.relog(food, at: .now)
        session.analytics.track(.foodAdded, ["source": "recent"])
        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { lastRelogged = food.product.name }
    }

    private func quickButton(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: symbol).font(.headline.weight(.heavy)).foregroundStyle(Theme.accent)
                Text(title).font(.caption.weight(.heavy))
            }
            .frame(maxWidth: .infinity, minHeight: 52)
        }
        .buttonStyle(.tile())
        .accessibilityLabel(title)
    }
}

/// Today's calories and macros against the computed goal; tapping it opens the history.
struct TodayNutritionHero: View {
    let totals: NutritionTotals
    let goal: EnergyService.Goal
    let entryCount: Int
    /// "N Einträge heute · Verlauf ansehen" (Nutrition); Home has its own button instead.
    var showsHistoryLink = true

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 18) {
                ProgressRing(value: totals.calories, total: Double(goal.calories), lineWidth: 12) {
                    VStack(spacing: 0) {
                        Text(totals.calories.roundedText).font(.title2.weight(.heavy)).monospacedDigit().minimumScaleFactor(0.6)
                        Text("von \(goal.calories.formatted()) kcal").font(.caption2).foregroundStyle(.secondary)
                            .minimumScaleFactor(0.7)
                    }
                    .padding(10)
                }
                .frame(width: 112, height: 112)
                VStack(alignment: .leading, spacing: 10) {
                    MacroBar(label: "Eiweiß", grams: totals.protein, target: Double(goal.protein), color: MacroTag.protein.color)
                    MacroBar(label: "Kohlenhydrate", grams: totals.carbs, target: Double(goal.carbs), color: MacroTag.carbs.color)
                    MacroBar(label: "Fett", grams: totals.fat, target: Double(goal.fat), color: MacroTag.fat.color)
                }
            }
            if !totals.isComplete {
                Text("\(totals.entriesWithUnknownValues) Einträge haben unbekannte Werte – die Summen sind ein Minimum.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if showsHistoryLink {
                HStack(spacing: 6) {
                    Image(systemName: "list.bullet").accessibilityHidden(true)
                    Text(entryCount == 0 ? "Noch nichts gegessen · Verlauf" : "\(entryCount) \(entryCount == 1 ? "Eintrag" : "Einträge") heute · Verlauf ansehen")
                    Spacer()
                    Image(systemName: "chevron.right").accessibilityHidden(true)
                }
                .font(.caption.weight(.bold))
                .foregroundStyle(Theme.accent)
            }
        }
        .padding(.vertical, 6)
        .contentShape(Rectangle())
    }
}

/// Yazio-style macro bar: grams, optional target, fills smoothly.
struct MacroBar: View {
    let label: String
    let grams: Double
    let target: Double?
    let color: Color
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let total = target ?? max(grams, 1)
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(label).font(.caption.weight(.bold))
                Spacer()
                Text("\(grams.roundedText)\(target.map { " / \($0.roundedText)" } ?? "") g")
                    .font(.caption).monospacedDigit().foregroundStyle(.secondary)
            }
            ChunkyProgressBar(value: grams / total, color: color, height: 10)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label): \(grams.roundedText) Gramm\(target.map { " von \($0.roundedText)" } ?? "")")
    }
}

struct FoodEntryRow: View {
    let entry: FoodEntry

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.name).lineLimit(1)
                Text("\(entry.amount.formatted()) \(entry.unit == "serving" ? "Portion" : entry.unit) · \(entry.consumedAt.formatted(date: .omitted, time: .shortened))")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(entry.calories.map { "\($0.roundedText) kcal" } ?? "kcal unbekannt").monospacedDigit()
                Text(entry.protein.map { "\($0.roundedText) g Eiweiß" } ?? "Eiweiß unbekannt")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Fastest paths first: recent foods, barcode, quick add, then search and AI.
struct AddFoodView: View {
    @Environment(SessionServices.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var route: Route?

    enum Route: Identifiable, Hashable {
        case product(FoodProduct)
        case lookup(FoodLookupResult)
        case manual(barcode: String?)
        var id: String {
            switch self {
            case .product(let product): "product-\(product.id)"
            case .lookup(let result): "lookup-\(result.barcode ?? result.name)"
            case .manual(let barcode): "manual-\(barcode ?? "")"
            }
        }
    }

    var body: some View {
        NavigationStack {
            List {
                let recent = session.nutrition.recentProducts(limit: 8)
                if !recent.isEmpty {
                    Section("Zuletzt gegessen") {
                        ForEach(recent) { product in
                            Button { route = .product(product) } label: { productRow(product) }
                                .buttonStyle(.plain)
                        }
                    }
                }
                Section {
                    NavigationLink { BarcodeLookupView { route = $0 } } label: {
                        Label("Barcode scannen", systemImage: "barcode.viewfinder")
                    }
                    NavigationLink { QuickAddView { dismiss() } } label: {
                        Label("Schnell hinzufügen", systemImage: "bolt")
                    }
                    NavigationLink { FoodSearchView { route = $0 } } label: {
                        Label("Lebensmittel suchen", systemImage: "magnifyingglass")
                    }
                    NavigationLink { AIFoodInputView { dismiss() } } label: {
                        Label("Beschreiben, was du gegessen hast", systemImage: "sparkles")
                    }
                    Button { route = .manual(barcode: nil) } label: {
                        Label("Manuell eintragen", systemImage: "square.and.pencil")
                    }
                }
            }
            .themedList()
            .navigationTitle("Essen hinzufügen")
            .navigationBarTitleDisplayMode(.inline)
            .doneButton()
            .navigationDestination(item: $route) { route in
                switch route {
                case .product(let product):
                    FoodAmountView(product: product) { dismiss() }
                case .lookup(let result):
                    FoodAmountView(lookup: result) { dismiss() }
                case .manual(let barcode):
                    FoodAmountView(manualBarcode: barcode) { dismiss() }
                }
            }
        }
    }

    private func productRow(_ product: FoodProduct) -> some View {
        HStack {
            VStack(alignment: .leading) {
                Text(product.name)
                if let brand = product.brand { Text(brand).font(.caption).foregroundStyle(.secondary) }
            }
            Spacer()
            Text(product.caloriesPer100g.map { "\($0.roundedText) kcal/100 g" } ?? "")
                .font(.caption).foregroundStyle(.secondary)
        }
        .contentShape(Rectangle())
    }
}
