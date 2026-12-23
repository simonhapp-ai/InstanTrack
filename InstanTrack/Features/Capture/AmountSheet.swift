import SwiftUI
import InstanTrackKit

/// Choose how much: portion chips, ± steps or an exact number – with live nutrition.
struct AmountSheet: View {
    @Environment(\.dismiss) private var dismiss
    let food: FoodItem
    let origin: CaptureOrigin
    var existing: LoggedFood?
    let save: (LoggedFood) -> Void

    @State private var amount: Double
    @State private var text: String
    @FocusState private var editing: Bool

    init(food: FoodItem, origin: CaptureOrigin, existing: LoggedFood? = nil, save: @escaping (LoggedFood) -> Void) {
        self.food = food
        self.origin = origin
        self.existing = existing
        self.save = save
        let start = existing?.amount ?? food.defaultAmount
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
                        Text(food.emoji).font(.system(size: 44))
                        VStack(alignment: .leading, spacing: 4) {
                            Text(food.name).font(.title2.weight(.heavy)).lineLimit(2)
                            HStack(spacing: 6) {
                                if let brand = food.brand { Text(brand).font(.subheadline).foregroundStyle(.secondary) }
                                SourceTag(text: food.source.label, color: food.source == .aiEstimate ? Theme.gold : Theme.teal)
                            }
                        }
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
                        if let kcal = nutrients.kcal {
                            HStack(alignment: .firstTextBaseline) {
                                Text(kcal.kcalText).font(.system(size: 34, weight: .heavy, design: .rounded)).foregroundStyle(Theme.kcal)
                                Text("kcal").font(.headline).foregroundStyle(.secondary)
                            }
                        } else {
                            Text("Für dieses Produkt sind keine Kalorien bekannt.").font(.subheadline).foregroundStyle(.secondary)
                        }
                        HStack {
                            MacroColumn(title: "Eiweiß", value: nutrients.protein, goal: nil, color: Theme.protein)
                            MacroColumn(title: "Kohlenh.", value: nutrients.carbs, goal: nil, color: Theme.carbs)
                            MacroColumn(title: "Fett", value: nutrients.fat, goal: nil, color: Theme.fat)
                        }
                        if food.source == .aiEstimate {
                            Text("Von der KI geschätzt – passe die Menge an, wenn du es genauer weißt.").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(20)
            }
            .background(Theme.background)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(existing == nil ? "Hinzufügen" : "Sichern", action: commit).fontWeight(.bold) }
                ToolbarItemGroup(placement: .keyboard) { Spacer(); Button("Fertig") { editing = false } }
            }
            .safeAreaInset(edge: .bottom) {
                Button(existing == nil ? "Hinzufügen" : "Sichern", action: commit)
                    .buttonStyle(.primary)
                    .disabled(amount <= 0)
                    .padding(.horizontal, 20).padding(.bottom, 8)
            }
        }
        .presentationDetents([.large])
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
            list.append((label: "2 \(first.name)", amount: first.amount * 2))
        }
        list.append((label: "100 \(food.unit.rawValue)", amount: 100))
        var seen = Set<Double>()
        return list.filter { seen.insert($0.amount.rounded()).inserted }
    }

    private func set(_ value: Double) {
        amount = max(1, min(5000, value.rounded()))
        text = String(Int(amount))
    }

    private func commit() {
        var item = existing ?? LoggedFood(food: food, amount: amount, origin: origin)
        item.amount = amount
        item.amountIsEstimate = false
        save(item)
        dismiss()
    }
}
