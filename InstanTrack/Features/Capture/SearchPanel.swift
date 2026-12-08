import SwiftUI
import InstanTrackKit

/// "Suchen": the library on the device first (instant, offline), then products from Open Food Facts.
struct SearchPanel: View {
    @Environment(AppModel.self) private var model
    let lookup: ProductLookup
    let pick: (FoodItem) -> Void

    @State private var query = UIPreview.name == "capture-search" ? "Joghurt" : ""
    @State private var products: [FoodItem] = []
    @State private var loadingProducts = false
    @State private var productError: String?
    @FocusState private var focused: Bool

    private var local: [FoodItem] { query.isEmpty ? [] : model.searchLocal(query) }

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").foregroundStyle(.white.opacity(0.7))
                TextField("Was hast du gegessen?", text: $query)
                    .focused($focused)
                    .submitLabel(.search)
                    .autocorrectionDisabled()
                if !query.isEmpty {
                    Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.white.opacity(0.6)) }
                        .accessibilityLabel("Suche leeren")
                }
            }
            .font(.title3.weight(.semibold))
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 16).fill(.white.opacity(0.14)))

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                    if query.isEmpty {
                        if !model.recentFoods.isEmpty {
                            header("Zuletzt")
                            ForEach(model.recentFoods) { row($0) }
                        }
                        header("Beliebt")
                        ForEach(popular) { row($0) }
                    } else {
                        if !local.isEmpty {
                            header("Lebensmittel")
                            ForEach(local) { row($0) }
                        }
                        if loadingProducts {
                            ProgressView().tint(.white).frame(maxWidth: .infinity).padding()
                        } else if !products.isEmpty {
                            header("Produkte")
                            ForEach(products) { row($0) }
                        } else if let productError, local.isEmpty {
                            Text(productError).font(.footnote).foregroundStyle(.white.opacity(0.7)).padding(.top, 8)
                        }
                        if local.isEmpty && products.isEmpty && !loadingProducts && productError == nil && query.count >= 3 {
                            Text("Nichts gefunden. Versuch es mit einem einfacheren Wort – oder sprich es ein.")
                                .font(.footnote).foregroundStyle(.white.opacity(0.7)).padding(.top, 8)
                        }
                    }
                }
            }
            .scrollDismissesKeyboard(.immediately)
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 26, style: .continuous).fill(.black.opacity(0.6)))
        .padding(.horizontal, 14)
        .foregroundStyle(.white)
        .task(id: query) { await searchProducts() }
    }

    private var popular: [FoodItem] {
        ["banane", "haferflocken", "ei", "skyr", "vollkornbrot", "haehnchen", "reis", "apfel", "cappuccino", "pizza"]
            .compactMap { FoodLibrary.food(id: "lib:\($0)") }
    }

    private func header(_ text: String) -> some View {
        Text(text.uppercased()).font(.caption.weight(.heavy)).tracking(0.8).foregroundStyle(.white.opacity(0.6)).padding(.top, 6)
    }

    private func row(_ food: FoodItem) -> some View {
        Button { pick(food) } label: {
            HStack(spacing: 12) {
                Text(food.emoji).font(.title2).frame(width: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text(food.name).font(.headline).lineLimit(1)
                    Text([food.brand, food.portions.first.map { "1 \($0.name) = \(Int($0.amount)) \(food.unit.rawValue)" }]
                        .compactMap { $0 }.joined(separator: " · "))
                        .font(.caption).foregroundStyle(.white.opacity(0.65)).lineLimit(1)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 0) {
                    Text(food.per100.kcal.map { $0.kcalText } ?? "–").font(.headline.weight(.heavy)).monospacedDigit()
                    Text("kcal/100 \(food.unit.rawValue)").font(.caption2).foregroundStyle(.white.opacity(0.6))
                }
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 14).fill(.white.opacity(0.08)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func searchProducts() async {
        products = []
        productError = nil
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        guard trimmed.count >= 3, UIPreview.name == nil else { return }
        try? await Task.sleep(for: .milliseconds(450))
        guard !Task.isCancelled else { return }
        loadingProducts = true
        defer { loadingProducts = false }
        do {
            let found = try await lookup.search(trimmed)
            guard !Task.isCancelled else { return }
            products = Array(found.prefix(15))
        } catch {
            if !Task.isCancelled { productError = (error as? LocalizedError)?.errorDescription }
        }
    }
}
