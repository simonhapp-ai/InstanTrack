import SwiftUI
import InstanTrackKit

/// Choose how much: portion chips, ± steps or an exact number – with live nutrition. Something already on the plate can also
/// become another food (the AI took the wrong one): the amount stays.
struct AmountSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var food: FoodItem
    /// The food without your own values (`OwnValuesCard`).
    @State private var original: FoodItem
    let origin: CaptureOrigin
    var existing: LoggedFood?
    let save: (LoggedFood) -> Void

    @State private var amount: Double
    @State private var text: String
    @FocusState private var editing: Bool

    init(food: FoodItem, origin: CaptureOrigin, amount: Double? = nil, existing: LoggedFood? = nil, save: @escaping (LoggedFood) -> Void) {
        _food = State(initialValue: food)
        _original = State(initialValue: food)
        self.origin = origin
        self.existing = existing
        self.save = save
        let start = existing?.amount ?? amount ?? food.defaultAmount
        _amount = State(initialValue: start)
        _text = State(initialValue: String(Int(start.rounded())))
    }

    private var step: Double { food.unit == .milliliter ? 50 : 10 }
    private var nutrients: Nutrients { food.nutrients(for: amount) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack(spacing: 14) {
                        FoodIcon(food, size: 44)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(food.name).font(.title2.weight(.heavy)).lineLimit(2)
                            HStack(spacing: 6) {
                                if let brand = food.brand { Text(brand).font(.subheadline).foregroundStyle(.secondary) }
                                SourceTag(text: food.source.label, color: food.source == .aiEstimate ? Theme.gold : Theme.teal)
                            }
                        }
                    }

                    // On top: a wrong name is the more common mistake than a wrong amount.
                    if existing != nil {
                        FoodSwapCard(current: food) { other in withAnimation(Theme.Motion.standard) { (food, original) = (other, other) } }
                    }

                    Card {
                        HStack(spacing: 12) {
                            Button { set(amount - step) } label: { Image(systemName: "minus").frame(width: 44, height: 30) }
                                .buttonStyle(.secondary)
                                .accessibilityLabel("Weniger")
                            HStack(alignment: .firstTextBaseline, spacing: 4) {
                                TextField("0", text: $text)
                                    .keyboardType(.numberPad)
                                    .focused($editing)
                                    .multilineTextAlignment(.trailing)
                                    .font(.system(size: 40, weight: .heavy, design: .rounded))
                                    .monospacedDigit()
                                    .frame(maxWidth: 140)
                                    .onChange(of: text) { _, new in
                                        if let value = Double(new.replacingOccurrences(of: ",", with: ".")), value != amount { amount = min(5000, value) }
                                    }
                                Text(food.unit.rawValue).font(.title3.weight(.bold)).foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity)
                            Button { set(amount + step) } label: { Image(systemName: "plus").frame(width: 44, height: 30) }
                                .buttonStyle(.secondary)
                                .accessibilityLabel("Mehr")
                        }
                        FlowLayout(spacing: 8) {
                            ForEach(chips, id: \.label) { chip in
                                ChoiceChip(title: chip.label, isSelected: abs(chip.amount - amount) < 0.5) { set(chip.amount) }
                            }
                        }
                    }

                    Card {
                        EnergySplitView(nutrients)
                        if nutrients.kcal == nil {
                            Text("Die Kalorien sind nicht bekannt. Trag sie unten ein, wenn du sie kennst.").font(.subheadline).foregroundStyle(.secondary)
                        }
                        if food.source == .aiEstimate {
                            Text("Dieses Essen steht nicht in der Nährwerttabelle, die Werte hat die KI geschätzt.").font(.caption).foregroundStyle(.secondary)
                        }
                    }

                    OwnValuesCard(original: original, food: $food).id(original.id)
                }
                .padding(20)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Theme.background)
            .navigationTitle(existing == nil ? "Wie viel?" : "Ändern")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItemGroup(placement: .keyboard) { Spacer(); Button("Fertig", action: hideKeyboard) }
            }
            .safeAreaInset(edge: .bottom) {
                Button(existing == nil ? "Hinzufügen" : "Sichern", action: commit)
                    .buttonStyle(.primary)
                    .disabled(amount <= 0)
                    .padding(.horizontal, 20).padding(.bottom, 8)
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    private var chips: [(label: String, amount: Double)] {
        var list: [(label: String, amount: Double)] = []
        // The photo left room: three taps instead of typing.
        if let existing, existing.isUnsure, let low = existing.estimate?.low, let high = existing.estimate?.high {
            list = [("Wenig", low), ("Mittel", existing.amount), ("Viel", high)].map { ("\($0.0) · \(Int($0.1.rounded())) \(food.unit.rawValue)", $0.1.rounded()) }
        }
        list += food.portions.map { (label: "1 \($0.name) · \(Int($0.amount)) \(food.unit.rawValue)", amount: $0.amount) }
        if let first = food.portions.first {
            list.append((label: "½ \(first.name)", amount: (first.amount / 2).rounded()))
            list.append((label: "2 \(first.plural)", amount: first.amount * 2))
        }
        list.append((label: "100 \(food.unit.rawValue)", amount: 100))
        var seen = Set<Double>()
        return list.filter { seen.insert($0.amount.rounded()).inserted }
    }

    private func set(_ value: Double) {
        amount = max(1, min(5000, value.rounded()))
        text = String(Int(amount))
    }

    /// The amount, the search and your own values each have their field.
    private func hideKeyboard() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }

    private func commit() {
        var item = existing ?? LoggedFood(food: food, amount: amount, origin: origin)
        // Only another food picked: the amount is still the AI's guess and teaches nothing.
        let onlySwapped = item.food != food && item.amount == amount
        item.food = food
        item.amount = amount
        if !onlySwapped { item.amountIsEstimate = false }
        save(item)
        dismiss()
    }
}

/// "Doch etwas anderes?": similar foods with one tap, everything else by searching or as your own food.
private struct FoodSwapCard: View {
    @Environment(AppModel.self) private var model
    let current: FoodItem
    let pick: (FoodItem) -> Void

    @State private var isOpen = UIPreview.name == "review-swap"
    @State private var query = ""
    @State private var search = FoodSearch()
    @State private var similar: [FoodItem] = []

    var body: some View {
        Card {
            FoldHeader(symbol: "arrow.left.arrow.right", tint: Theme.teal, title: "Doch etwas anderes?", detail: "Lebensmittel austauschen", isOpen: isOpen) { isOpen.toggle() }
            if isOpen {
                FoodSearchField(prompt: "Was ist es wirklich?", text: $query)
                if query.isEmpty {
                    ForEach(similar) { FoodPickRow(food: $0, pick: take) }
                } else {
                    FoodSearchResults(text: query, search: search, limit: 8, pick: take) { take(.own(name: $0)) }
                }
            }
        }
        .task(id: query) { await search.run(query, model: model) }
        .task(id: current.id) {
            // Similar = the first word of the name, without its addition: "Hähnchen, frittiert" → "Hähnchen".
            let found = await model.searchLocal(String(current.name.prefix { !",(/ ".contains($0) }), limit: 12)
            guard !Task.isCancelled else { return }
            similar = Array(found.filter { $0.id != current.id }.prefix(4))
        }
    }

    private func take(_ food: FoodItem) {
        query = ""
        isOpen = false
        pick(food)
    }
}
