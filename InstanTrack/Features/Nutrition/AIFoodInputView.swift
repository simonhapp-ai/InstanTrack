import SwiftUI
import InstanTrackKit

/// "250 g Skyr and a banana" → structured items → resolved against real food data → confirm.
/// AI (or the deterministic fallback) only extracts names and amounts. Nutrition values
/// always come from local products or Open Food Facts – never from the model.
struct AIFoodInputView: View {
    let onSaved: () -> Void
    @Environment(SessionServices.self) private var session
    @State private var text = ""
    @State private var items: [ResolvedFoodItem] = []
    @State private var isWorking = false
    @State private var notice: String?

    var body: some View {
        Form {
            Section {
                TextField("e.g. 250 g Skyr, a banana and 30 g whey", text: $text, axis: .vertical)
                    .lineLimit(2...4)
                Button {
                    Task { await interpret() }
                } label: {
                    if isWorking { ProgressView() } else { Label("Interpret", systemImage: "sparkles") }
                }
                .disabled(text.trimmingCharacters(in: .whitespaces).count < 2 || isWorking)
            } footer: {
                Text(session.gemini.isAvailable
                     ? "AI only reads names and amounts. Nutrition values come from real food data."
                     : "AI isn't available in this mode – simple inputs like “250 g Skyr, 1 banana” still work.")
            }

            if let notice {
                Section { Text(notice).font(.footnote).foregroundStyle(.secondary) }
            }

            if !items.isEmpty {
                Section("Confirm") {
                    ForEach($items) { $item in
                        ResolvedFoodRow(item: $item)
                    }
                }
                Section {
                    Button("Save \(items.filter(\.canSave).count) item(s)") { save() }
                        .buttonStyle(.primary)
                        .disabled(!items.contains(where: \.canSave))
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                }
            }
        }
        .navigationTitle("Describe your food")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func interpret() async {
        isWorking = true
        notice = nil
        defer { isWorking = false }
        var parsed: [FoodParseItem] = []
        if session.gemini.isAvailable {
            do {
                parsed = try await session.gemini.parseFood(text)
            } catch {
                notice = "AI input isn't available right now. Using simple parsing instead."
            }
        }
        if parsed.isEmpty { parsed = SimpleFoodTextParser.parse(text) }
        guard !parsed.isEmpty else {
            notice = "Couldn't read that. Try “250 g Skyr, 1 banana” or enter foods manually."
            items = []
            return
        }
        var resolved: [ResolvedFoodItem] = []
        for item in parsed.prefix(10) {
            resolved.append(await resolve(item))
        }
        items = resolved
    }

    /// Resolution order: your foods → recent foods → Open Food Facts → manual.
    private func resolve(_ item: FoodParseItem) async -> ResolvedFoodItem {
        if let local = session.nutrition.products(matching: item.name).first {
            return ResolvedFoodItem(parsed: item, match: .product(local))
        }
        if let lookup = try? await session.foodLookup.search(item.name).first(where: { $0.per100g.calories != nil }) {
            return ResolvedFoodItem(parsed: item, match: .lookup(lookup))
        }
        return ResolvedFoodItem(parsed: item, match: nil)
    }

    private func save() {
        for item in items where item.canSave {
            guard let grams = item.gramsValue, let match = item.match else { continue }
            let product: FoodProduct
            switch match {
            case .product(let existing):
                product = existing
            case .lookup(let lookup):
                product = session.nutrition.product(barcode: lookup.barcode ?? "") ?? session.nutrition.saveProduct(FoodProduct(
                    userId: session.user.id, barcode: lookup.barcode, name: lookup.name, brand: lookup.brand,
                    per100g: lookup.per100g, servingSize: lookup.servingSize, source: .openFoodFacts,
                    imageURL: lookup.imageURL
                ))
            }
            session.nutrition.addEntry(product: product, amount: grams, unit: "g", at: .now)
            session.analytics.track(.foodAdded, ["source": "ai_input"])
        }
        onSaved()
    }
}

struct ResolvedFoodItem: Identifiable {
    enum Match {
        case product(FoodProduct)
        case lookup(FoodLookupResult)

        var name: String {
            switch self {
            case .product(let product): product.name
            case .lookup(let lookup): [lookup.brand, lookup.name].compactMap { $0 }.joined(separator: " · ")
            }
        }

        var per100g: NutritionValues {
            switch self {
            case .product(let product): product.per100g
            case .lookup(let lookup): lookup.per100g
            }
        }

        var servingGrams: Double? {
            switch self {
            case .product(let product): product.servingGrams
            case .lookup(let lookup): lookup.servingSize.flatMap(FoodProduct.parseGrams)
            }
        }
    }

    let id = UUID()
    var parsed: FoodParseItem
    var match: Match?
    var grams: String
    var include = true

    init(parsed: FoodParseItem, match: Match?) {
        self.parsed = parsed
        self.match = match
        if let grams = parsed.grams {
            self.grams = FoodAmountView.text(grams)
        } else if parsed.unit == .serving, let serving = match?.servingGrams {
            self.grams = FoodAmountView.text(serving * parsed.quantity)
        } else {
            // Pieces and slices have no reliable weight – ask instead of guessing.
            self.grams = ""
        }
    }

    var gramsValue: Double? { FoodAmountView.number(grams).flatMap { $0 > 0 ? $0 : nil } }
    var canSave: Bool { include && match != nil && gramsValue != nil }
}

struct ResolvedFoodRow: View {
    @Binding var item: ResolvedFoodItem

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Toggle(isOn: $item.include) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(item.parsed.quantity.formatted()) \(item.parsed.unit.rawValue) \(item.parsed.name)")
                            .font(.subheadline.weight(.semibold))
                        Text(item.match?.name ?? "No food data found – add it manually later.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            if item.match != nil {
                HStack {
                    TextField("grams?", text: $item.grams).keyboardType(.decimalPad).frame(maxWidth: 90)
                        .textFieldStyle(.roundedBorder)
                    Text("g").foregroundStyle(.secondary)
                    Spacer()
                    if let grams = item.gramsValue, let match = item.match {
                        let values = NutritionCalculator.values(per100g: match.per100g, amount: grams)
                        Text(values.calories.map { "\($0.roundedText) kcal" } ?? "kcal unknown")
                            .font(.subheadline).monospacedDigit()
                    } else {
                        Text("Enter grams").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }
}
