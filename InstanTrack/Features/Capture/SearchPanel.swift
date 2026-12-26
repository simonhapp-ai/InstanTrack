import SwiftUI
import InstanTrackKit

/// "Suchen": the library and the food table on the device first (instant, offline), then products from Open Food Facts.
struct SearchPanel: View {
    @Environment(AppModel.self) private var model
    @Binding var query: String
    var focused: FocusState<Bool>.Binding
    /// With the typed amount ("200 g Reis").
    let pick: (FoodItem, Double?) -> Void

    @State private var search: FoodSearch

    init(lookup: ProductLookup, query: Binding<String>, focused: FocusState<Bool>.Binding, pick: @escaping (FoodItem, Double?) -> Void) {
        _search = State(initialValue: FoodSearch(lookup: lookup))
        _query = query
        self.focused = focused
        self.pick = pick
    }

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").foregroundStyle(.white.opacity(0.7))
                TextField("Was hast du gegessen?", text: $query)
                    .focused(focused)
                    .submitLabel(.search)
                    .autocorrectionDisabled()
                if !query.isEmpty {
                    Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.white.opacity(0.6)) }
                        .accessibilityLabel("Suche leeren")
                }
                if focused.wrappedValue {
                    Button("Fertig") { focused.wrappedValue = false }.font(.subheadline.weight(.heavy))
                }
            }
            .font(.title3.weight(.semibold))
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 16).fill(.white.opacity(0.14)))
            .onTapGesture { focused.wrappedValue = true }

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
                        if !search.local.isEmpty {
                            header("Lebensmittel")
                            ForEach(search.local) { row($0) }
                        }
                        if search.isLoadingProducts {
                            ProgressView().tint(.white).frame(maxWidth: .infinity).padding()
                        } else if !search.products.isEmpty {
                            header("Produkte")
                            ForEach(search.products) { row($0) }
                        } else if let error = search.productError, search.local.isEmpty {
                            Text(error).font(.footnote).foregroundStyle(.white.opacity(0.7)).padding(.top, 8)
                        }
                        let name = FoodPhrase(query).name
                        if search.isEmpty(for: query), name.count >= 2 {
                            if search.productError == nil { Text("Nichts gefunden.").font(.footnote).foregroundStyle(.white.opacity(0.7)).padding(.top, 8) }
                            Button { pick(.own(name: name), FoodPhrase(query).amount(for: .own(name: name))) } label: { Label("„\(name)“ selbst anlegen", systemImage: "square.and.pencil") }
                                .buttonStyle(.chunky(.glass))
                        }
                    }
                }
            }
            .scrollDismissesKeyboard(.immediately)
        }
        .padding(16)
        .background {
            RoundedRectangle(cornerRadius: 26, style: .continuous).fill(.white.opacity(0.07))
                .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(.white.opacity(0.12), lineWidth: 2))
        }
        .padding(.horizontal, 14)
        .foregroundStyle(.white)
        .task(id: query) {
            await search.run(query, model: model)
        }
    }

    /// Without what already stands under "Zuletzt": the same row twice leaves a gap in the list.
    private var popular: [FoodItem] {
        let recent = Set(model.recentFoods.map(\.id))
        return ["banane", "haferflocken", "ei", "skyr", "vollkornbrot", "haehnchen", "reis", "apfel", "cappuccino", "pizza"]
            .compactMap { FoodLibrary.food(id: "lib:\($0)") }
            .filter { !recent.contains($0.id) }
    }

    private func header(_ text: String) -> some View {
        Text(text.uppercased()).font(.caption.weight(.heavy)).tracking(0.8).foregroundStyle(.white.opacity(0.6)).padding(.top, 6)
    }

    private func row(_ food: FoodItem) -> some View {
        Button { pick(food, FoodPhrase(query).amount(for: food)) } label: {
            HStack(spacing: 12) {
                FoodIcon(food, size: 22).frame(width: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text(food.name).font(.headline).lineLimit(2).multilineTextAlignment(.leading)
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
}
