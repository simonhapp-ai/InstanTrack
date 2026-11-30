import SwiftUI
import InstanTrackKit

struct NutritionView: View {
    @Environment(SessionServices.self) private var session
    @State private var isAddingFood = false

    var body: some View {
        let _ = session.store.revision
        let totals = session.nutrition.dailyTotals(on: .now)
        let entries = session.nutrition.entries(on: .now)
        let profile = session.profile

        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(alignment: .firstTextBaseline) {
                            Text("\(totals.calories.roundedText)").font(.largeTitle.bold()).monospacedDigit()
                            Text("kcal").foregroundStyle(.secondary)
                            Spacer()
                            if let target = profile.calorieTarget {
                                Text("\(max(0, Double(target) - totals.calories).roundedText) left")
                                    .font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                        if let target = profile.calorieTarget, target > 0 {
                            ProgressView(value: min(totals.calories, Double(target)), total: Double(target))
                                .tint(Theme.accent)
                                .accessibilityLabel("Calories of target")
                        }
                        HStack {
                            macro("Protein", totals.protein, target: profile.proteinTarget)
                            macro("Carbs", totals.carbs, target: nil)
                            macro("Fat", totals.fat, target: nil)
                        }
                        if !totals.isComplete {
                            Text("\(totals.entriesWithUnknownValues) food(s) have unknown values – totals are a minimum.")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 4)
                } header: {
                    Text("Today")
                }

                Section {
                    Button {
                        isAddingFood = true
                    } label: {
                        Label("Add food", systemImage: "plus.circle.fill").font(.headline)
                    }
                }

                Section("Logged today") {
                    if entries.isEmpty {
                        Text("Nothing logged yet.").foregroundStyle(.secondary)
                    }
                    ForEach(entries) { entry in
                        FoodEntryRow(entry: entry)
                            .swipeActions {
                                Button("Delete", role: .destructive) { session.nutrition.deleteEntry(entry) }
                            }
                    }
                }
            }
            .navigationTitle("Nutrition")
            .sheet(isPresented: $isAddingFood) { AddFoodView() }
        }
    }

    private func macro(_ label: String, _ value: Double, target: Int?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(value.roundedText) g" + (target.map { " / \($0)" } ?? "")).font(.headline).monospacedDigit()
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

struct FoodEntryRow: View {
    let entry: FoodEntry

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.name).lineLimit(1)
                Text("\(entry.amount.formatted()) \(entry.unit) · \(entry.consumedAt.formatted(date: .omitted, time: .shortened))")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(entry.calories.map { "\($0.roundedText) kcal" } ?? "kcal unknown").monospacedDigit()
                Text(entry.protein.map { "\($0.roundedText) g protein" } ?? "protein unknown")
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
                    Section("Recent") {
                        ForEach(recent) { product in
                            Button { route = .product(product) } label: { productRow(product) }
                                .buttonStyle(.plain)
                        }
                    }
                }
                Section {
                    NavigationLink { BarcodeLookupView { route = $0 } } label: {
                        Label("Scan barcode", systemImage: "barcode.viewfinder")
                    }
                    NavigationLink { QuickAddView { dismiss() } } label: {
                        Label("Quick add", systemImage: "bolt")
                    }
                    NavigationLink { FoodSearchView { route = $0 } } label: {
                        Label("Search food", systemImage: "magnifyingglass")
                    }
                    NavigationLink { AIFoodInputView { dismiss() } } label: {
                        Label("Describe what you ate", systemImage: "sparkles")
                    }
                    Button { route = .manual(barcode: nil) } label: {
                        Label("Enter manually", systemImage: "square.and.pencil")
                    }
                }
            }
            .navigationTitle("Add food")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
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
