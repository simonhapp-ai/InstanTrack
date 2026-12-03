import SwiftUI
import InstanTrackKit

/// Confirm a product, choose the amount, fix nutrients. Unknown values stay unknown.
struct FoodAmountView: View {
    private let existingProduct: FoodProduct?
    private let barcode: String?
    private let onSaved: () -> Void

    @Environment(SessionServices.self) private var session
    @State private var name: String
    @State private var brand: String
    @State private var calories: String
    @State private var protein: String
    @State private var carbs: String
    @State private var fat: String
    @State private var amount: String
    @State private var servingSize: String?
    @State private var source: FoodSource

    init(product: FoodProduct, onSaved: @escaping () -> Void) {
        existingProduct = product
        barcode = product.barcode
        self.onSaved = onSaved
        _name = State(initialValue: product.name)
        _brand = State(initialValue: product.brand ?? "")
        _calories = State(initialValue: Self.text(product.caloriesPer100g))
        _protein = State(initialValue: Self.text(product.proteinPer100g))
        _carbs = State(initialValue: Self.text(product.carbsPer100g))
        _fat = State(initialValue: Self.text(product.fatPer100g))
        _amount = State(initialValue: Self.text(product.servingGrams ?? 100))
        _servingSize = State(initialValue: product.servingSize)
        _source = State(initialValue: product.source)
    }

    init(lookup: FoodLookupResult, amount: Double? = nil, onSaved: @escaping () -> Void) {
        existingProduct = nil
        barcode = lookup.barcode
        self.onSaved = onSaved
        _name = State(initialValue: lookup.name)
        _brand = State(initialValue: lookup.brand ?? "")
        _calories = State(initialValue: Self.text(lookup.per100g.calories))
        _protein = State(initialValue: Self.text(lookup.per100g.protein))
        _carbs = State(initialValue: Self.text(lookup.per100g.carbs))
        _fat = State(initialValue: Self.text(lookup.per100g.fat))
        _amount = State(initialValue: Self.text(amount ?? lookup.servingSize.flatMap(FoodProduct.parseGrams) ?? 100))
        _servingSize = State(initialValue: lookup.servingSize)
        _source = State(initialValue: .openFoodFacts)
    }

    init(manualBarcode: String?, name: String = "", onSaved: @escaping () -> Void) {
        existingProduct = nil
        barcode = manualBarcode
        self.onSaved = onSaved
        _name = State(initialValue: name)
        _brand = State(initialValue: "")
        _calories = State(initialValue: "")
        _protein = State(initialValue: "")
        _carbs = State(initialValue: "")
        _fat = State(initialValue: "")
        _amount = State(initialValue: "100")
        _servingSize = State(initialValue: nil)
        _source = State(initialValue: .manual)
    }

    private var per100g: NutritionValues {
        NutritionValues(calories: Self.number(calories), protein: Self.number(protein),
                        carbs: Self.number(carbs), fat: Self.number(fat))
    }

    private var amountValue: Double? { Self.number(amount).flatMap { $0 > 0 ? $0 : nil } }

    var body: some View {
        Form {
            Section("Produkt") {
                TextField("Name", text: $name)
                TextField("Marke (optional)", text: $brand)
                if let barcode { LabeledContent("Barcode", value: barcode) }
            }
            Section {
                HStack {
                    TextField("Menge", text: $amount).keyboardType(.decimalPad)
                        .font(.title2.weight(.semibold)).monospacedDigit()
                    Text("g").foregroundStyle(.secondary)
                }
                if let servingGrams = servingSize.flatMap(FoodProduct.parseGrams) {
                    Button("1 Portion (\(servingGrams.formatted()) g)") { amount = Self.text(servingGrams) }
                }
            } header: {
                Text("Menge")
            }
            Section {
                nutrientField("Kalorien", text: $calories, unit: "kcal")
                nutrientField("Eiweiß", text: $protein, unit: "g")
                nutrientField("Kohlenhydrate", text: $carbs, unit: "g")
                nutrientField("Fett", text: $fat, unit: "g")
            } header: {
                Text("Pro 100 g")
            } footer: {
                Text(per100g.isComplete ? "Werte lassen sich bearbeiten." : "Fehlende Werte bleiben unbekannt – trag sie ein, wenn du sie kennst.")
            }
            if let amountValue {
                let values = NutritionCalculator.values(per100g: per100g, amount: amountValue)
                Section("Du fügst hinzu") {
                    LabeledContent("Kalorien", value: values.calories.map { "\($0.roundedText) kcal" } ?? "unbekannt")
                    LabeledContent("Eiweiß", value: values.protein.map { "\($0.formatted()) g" } ?? "unbekannt")
                    LabeledContent("Kohlenhydrate", value: values.carbs.map { "\($0.formatted()) g" } ?? "unbekannt")
                    LabeledContent("Fett", value: values.fat.map { "\($0.formatted()) g" } ?? "unbekannt")
                }
            }
            Section {
                Button("Hinzufügen") { save() }
                    .buttonStyle(.primary)
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || amountValue == nil)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
            }
        }
        .themedList()
        .navigationTitle("Essen hinzufügen")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func nutrientField(_ label: String, text: Binding<String>, unit: String) -> some View {
        HStack {
            Text(label)
            Spacer()
            TextField("unbekannt", text: text)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .frame(maxWidth: 110)
            Text(unit).foregroundStyle(.secondary).frame(width: 34, alignment: .leading)
        }
    }

    private func save() {
        guard let amountValue else { return }
        var product = existingProduct ?? session.nutrition.product(barcode: barcode ?? "") ?? FoodProduct(
            userId: session.user.id, barcode: barcode, name: name, per100g: per100g,
            servingSize: servingSize, source: source
        )
        product.name = name.trimmingCharacters(in: .whitespaces)
        product.brand = brand.isEmpty ? nil : brand
        product.per100g = per100g
        if product.servingSize == nil { product.servingSize = servingSize }
        let saved = session.nutrition.saveProduct(product)
        session.nutrition.addEntry(product: saved, amount: amountValue, unit: "g", at: .now)
        session.analytics.track(.foodAdded, ["source": source.rawValue])
        onSaved()
    }

    static func text(_ value: Double?) -> String {
        guard let value else { return "" }
        return value == value.rounded() ? String(Int(value)) : String(format: "%.1f", value)
    }

    static func number(_ text: String) -> Double? {
        let trimmed = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        guard !trimmed.isEmpty, let value = Double(trimmed), value >= 0, value < 100_000 else { return nil }
        return value
    }
}

/// Barcode → Open Food Facts. Falls back to manual entry on any problem.
struct BarcodeLookupView: View {
    let onResult: (AddFoodView.Route) -> Void
    @Environment(SessionServices.self) private var session
    @State private var manualCode = ""
    @State private var isLoading = false
    @State private var error: FoodLookupError?
    @State private var lastCode: String?

    var body: some View {
        VStack(spacing: 16) {
            if BarcodeScannerView.isSupported {
                BarcodeScannerView { code in
                    guard !isLoading, code != lastCode else { return }
                    Task { await lookup(code) }
                }
                .frame(maxWidth: .infinity)
                .frame(height: 280)
                .clipShape(RoundedRectangle(cornerRadius: Theme.corner))
                .accessibilityLabel("Barcode-Scanner")
            } else {
                Card {
                    Label("Scannen ist auf diesem Gerät nicht verfügbar.", systemImage: "camera.metering.unknown")
                    Text("Tipp stattdessen die Barcode-Nummer ein.").font(.footnote).foregroundStyle(.secondary)
                }
            }

            HStack {
                TextField("Barcode-Nummer", text: $manualCode)
                    .keyboardType(.numberPad)
                    .padding(12)
                    .background(Theme.cardBackground, in: RoundedRectangle(cornerRadius: 12))
                Button("Suchen") { Task { await lookup(manualCode) } }
                    .buttonStyle(.secondary)
                    .disabled(manualCode.count < 8 || isLoading)
            }

            if isLoading { ProgressView("Suche …") }

            if let error {
                Card {
                    Text(error.localizedDescription).font(.headline)
                    Button("Manuell eintragen") { onResult(.manual(barcode: lastCode)) }
                        .buttonStyle(.primary)
                }
            }
            Spacer()
            Text("Produktdaten von Open Food Facts (ODbL).").font(.caption2).foregroundStyle(.secondary)
        }
        .padding()
        .background(Theme.background)
        .navigationTitle("Barcode scannen")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func lookup(_ raw: String) async {
        let code = raw.trimmingCharacters(in: .whitespaces)
        lastCode = code
        error = nil
        session.analytics.track(.barcodeScanned)
        if let local = session.nutrition.product(barcode: code) {
            session.analytics.track(.barcodeFound, ["source": "local"])
            onResult(.product(local))
            return
        }
        isLoading = true
        defer { isLoading = false }
        do {
            let result = try await session.foodLookup.product(barcode: code)
            session.analytics.track(.barcodeFound, ["source": "open_food_facts"])
            onResult(.lookup(result))
        } catch let lookupError as FoodLookupError {
            if lookupError == .notFound { session.analytics.track(.barcodeMissing) }
            error = lookupError
        } catch {
            self.error = .unavailable
        }
    }
}

struct FoodSearchView: View {
    let onResult: (AddFoodView.Route) -> Void
    @Environment(SessionServices.self) private var session
    @State private var query = ""
    @State private var results: [FoodLookupResult] = []
    @State private var message: String?
    @State private var isLoading = false
    @State private var opening: FoodLookupResult?

    var body: some View {
        List {
            let local = query.count >= 2 ? session.nutrition.products(matching: query) : []
            if !local.isEmpty {
                Section("Deine Lebensmittel") {
                    ForEach(local) { product in
                        Button(product.name) { onResult(.product(product)) }
                    }
                }
            }
            Section("Open Food Facts") {
                if isLoading { ProgressView() }
                ForEach(results, id: \.self) { result in
                    Button {
                        Task { await open(result) }
                    } label: {
                        HStack {
                            VStack(alignment: .leading) {
                                Text(result.name).foregroundStyle(.primary)
                                Text([result.brand, result.per100g.calories.map { "\($0.roundedText) kcal/100 g" } ?? "Nährwerte laden …"]
                                    .compactMap { $0 }.joined(separator: " · "))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if opening == result { ProgressView() }
                        }
                    }
                    .disabled(opening != nil)
                }
                if let message { Text(message).foregroundStyle(.secondary) }
            }
            Section {
                Button("Manuell eintragen") { onResult(.manual(barcode: nil)) }
            }
        }
        .searchable(text: $query, prompt: "z. B. Skyr")
        .onSubmit(of: .search) { Task { await search() } }
        // Results while typing (short pause), like every search people know.
        .task(id: query) {
            guard query.trimmingCharacters(in: .whitespaces).count >= 3 else { return }
            try? await Task.sleep(for: .milliseconds(450))
            guard !Task.isCancelled else { return }
            await search()
        }
        .themedList()
        .navigationTitle("Lebensmittel suchen")
        .navigationBarTitleDisplayMode(.inline)
    }

    /// Search hits often come without nutrition values: load the product by its barcode first.
    private func open(_ result: FoodLookupResult) async {
        guard result.per100g.calories == nil, let barcode = result.barcode else {
            onResult(.lookup(result))
            return
        }
        opening = result
        defer { opening = nil }
        let full = (try? await session.foodLookup.product(barcode: barcode)) ?? result
        onResult(.lookup(full))
    }

    private func search() async {
        isLoading = true
        message = nil
        defer { isLoading = false }
        do {
            results = try await session.foodLookup.search(query)
            if results.isEmpty { message = "Produkt nicht gefunden." }
        } catch {
            results = []
            message = (error as? LocalizedError)?.errorDescription ?? "Die Suche ist gerade nicht verfügbar."
        }
    }
}

struct QuickAddView: View {
    let onSaved: () -> Void
    @Environment(SessionServices.self) private var session
    @State private var name = ""
    @State private var calories = ""
    @State private var protein = ""
    @State private var carbs = ""
    @State private var fat = ""

    var body: some View {
        Form {
            TextField("Was war es? (optional)", text: $name)
            Section {
                field("Kalorien", $calories, "kcal")
                field("Eiweiß", $protein, "g")
                field("Kohlenhydrate", $carbs, "g")
                field("Fett", $fat, "g")
            } footer: {
                Text("Lass einen Wert leer, wenn du ihn nicht kennst.")
            }
            Button("Hinzufügen") {
                session.nutrition.addQuickEntry(
                    name: name,
                    values: NutritionValues(calories: FoodAmountView.number(calories), protein: FoodAmountView.number(protein),
                                            carbs: FoodAmountView.number(carbs), fat: FoodAmountView.number(fat)),
                    at: .now
                )
                session.analytics.track(.foodAdded, ["source": FoodSource.quickAdd.rawValue])
                onSaved()
            }
            .disabled(FoodAmountView.number(calories) == nil && FoodAmountView.number(protein) == nil)
        }
        .themedList()
        .navigationTitle("Schnell hinzufügen")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func field(_ label: String, _ text: Binding<String>, _ unit: String) -> some View {
        HStack {
            Text(label)
            Spacer()
            TextField("–", text: text).keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(maxWidth: 110)
            Text(unit).foregroundStyle(.secondary).frame(width: 34, alignment: .leading)
        }
    }
}
