import SwiftUI
import InstanTrackKit

/// One search for the whole app: what is on the device at once (offline), then products from Open Food Facts.
@MainActor @Observable
final class FoodSearch {
    private(set) var local: [FoodItem] = []
    private(set) var products: [FoodItem] = []
    private(set) var isLoadingProducts = false
    private(set) var productError: String?
    /// The text that `local` belongs to: nothing is "not found" while it is still looked for.
    private var searched = ""
    private let lookup: ProductLookup

    init(lookup: ProductLookup = OpenFoodFactsClient()) { self.lookup = lookup }

    /// Nothing anywhere – then the food can be created.
    func isEmpty(for text: String) -> Bool { !text.isEmpty && searched == text && local.isEmpty && products.isEmpty && !isLoadingProducts }

    /// Runs inside `.task(id: text)`: the next letter cancels it.
    func run(_ text: String, model: AppModel) async {
        let name = FoodPhrase(text).name
        let found = name.isEmpty ? [] : await model.searchLocal(name)
        guard !Task.isCancelled else { return }
        (local, searched, products, productError) = (found, text, [], nil)
        guard name.count >= 3, UIPreview.name == nil else { return }
        try? await Task.sleep(for: .milliseconds(450))
        guard !Task.isCancelled else { return }
        isLoadingProducts = true
        defer { isLoadingProducts = false }
        do {
            // The text as typed: "7 Up" is a name, not seven pieces.
            let found = try await lookup.search(text.trimmingCharacters(in: .whitespaces))
            guard !Task.isCancelled else { return }
            // Already listed above, because you had it before.
            let shown = Set(local.map(\.id))
            products = Array(found.filter { !shown.contains($0.id) }.prefix(15))
        } catch {
            if !Task.isCancelled { productError = (error as? LocalizedError)?.errorDescription }
        }
    }
}

/// "Fehlt etwas?" right below the foods: type, tap, done – the page stays. The usual amount is taken, or the typed one ("200 g Reis").
struct FoodAddCard: View {
    static let anchor = "food-add"

    @Environment(AppModel.self) private var model
    let title: String
    /// Already there: not offered again under "Zuletzt gegessen".
    let present: [LoggedFood]
    var showsRecent = true
    /// The page hides its main key meanwhile and brings the card to the top.
    @Binding var isSearching: Bool
    let add: (LoggedFood) -> Void
    /// Opens the amount of what was just added (or of a new food, whose values are still missing).
    let edit: (LoggedFood) -> Void

    @State private var query = UIPreview.name == "photo-add" ? "2 Äpfel" : ""
    @State private var search = FoodSearch()
    @State private var added: UUID?
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 0) {
            CardSection(title) {
                HStack(spacing: 10) {
                    FoodSearchField(prompt: "z. B. Apfel oder 200 g Reis", text: $query).focused($focused)
                    if focused {
                        Button("Fertig") { focused = false }.font(.subheadline.weight(.heavy)).foregroundStyle(Theme.accent).frame(minHeight: 44)
                    }
                }
                if query.isEmpty {
                    if let item = present.first(where: { $0.id == added }) { confirmation(item) }
                    if showsRecent, !recent.isEmpty {
                        Text("Zuletzt gegessen").font(.caption.weight(.heavy)).foregroundStyle(.secondary)
                        FlowLayout(spacing: 8) { ForEach(recent) { chip($0) } }
                    }
                } else {
                    FoodSearchResults(text: query, search: search, limit: 8, pick: pick) { edit(model.entry(for: .own(name: $0), typed: query)); finish() }
                }
            }
            .id(Self.anchor)
            // Room to scroll the card above the keyboard.
            if focused { Color.clear.frame(height: 320) }
        }
        .task(id: query) { await search.run(query, model: model) }
        .onChange(of: focused) { _, now in isSearching = now }
        .sensoryFeedback(.success, trigger: added) { _, new in new != nil }
    }

    private var recent: [FoodItem] {
        Array(model.recentFoods.filter { food in !present.contains { $0.food.id == food.id } }.prefix(5))
    }

    private func chip(_ food: FoodItem) -> some View {
        Button { pick(food) } label: {
            HStack(spacing: 6) {
                FoodIcon(food, size: 15)
                Text(food.name).font(.subheadline.weight(.bold)).lineLimit(1)
                Image(systemName: "plus").font(.caption.weight(.heavy)).foregroundStyle(Theme.accent)
            }
            .padding(.horizontal, 12).frame(minHeight: 41)
        }
        .buttonStyle(.tile(selected: false, corner: 14))
        .accessibilityLabel("\(food.name) hinzufügen")
    }

    private func confirmation(_ item: LoggedFood) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark.circle.fill").font(.title3).foregroundStyle(Theme.positive)
            VStack(alignment: .leading, spacing: 1) {
                Text("\(item.food.name) ist dabei").font(.subheadline.weight(.bold)).lineLimit(1)
                Text(item.amountText).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 6)
            Button("Menge") { edit(item) }.font(.subheadline.weight(.heavy)).foregroundStyle(Theme.accent).frame(minHeight: 44)
                .accessibilityLabel("Menge ändern")
        }
        .transition(.opacity)
    }

    private func pick(_ food: FoodItem) {
        let item = model.entry(for: food, typed: query)
        withAnimation(Theme.Motion.standard) {
            add(item)
            added = item.id
            finish()
        }
    }

    private func finish() {
        query = ""
        focused = false
    }
}

/// The search field on light pages.
struct FoodSearchField: View {
    let prompt: String
    @Binding var text: String

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField(prompt, text: $text).autocorrectionDisabled().submitLabel(.search)
            if !text.isEmpty {
                Button { text = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary).frame(width: 30, height: 44) }
                    .buttonStyle(.plain).accessibilityLabel("Suche leeren")
            }
        }
        .padding(.horizontal, 12).frame(minHeight: 46)
        .background(RoundedRectangle(cornerRadius: 14).fill(Theme.background))
    }
}

/// Found foods as lines; the last line creates the food yourself, so the search never ends in a dead end.
struct FoodSearchResults: View {
    let text: String
    let search: FoodSearch
    let limit: Int
    let pick: (FoodItem) -> Void
    let create: (String) -> Void

    private var name: String { FoodPhrase(text).name }

    var body: some View {
        ForEach(search.local.prefix(limit)) { FoodPickRow(food: $0, pick: pick) }
        if !search.products.isEmpty {
            Text("Produkte").font(.caption.weight(.heavy)).foregroundStyle(.secondary)
            ForEach(search.products.prefix(limit)) { FoodPickRow(food: $0, pick: pick) }
        }
        if search.isLoadingProducts { ProgressView().frame(maxWidth: .infinity) }
        if search.isEmpty(for: text) { Text("Nichts gefunden.").font(.subheadline).foregroundStyle(.secondary) }
        if name.count >= 2, name.contains(where: \.isLetter) {
            Button { create(name) } label: {
                Label("„\(name)“ selbst anlegen", systemImage: "square.and.pencil").font(.subheadline.weight(.bold)).foregroundStyle(Theme.accent)
                    .multilineTextAlignment(.leading).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }
}

struct FoodPickRow: View {
    let food: FoodItem
    let pick: (FoodItem) -> Void

    var body: some View {
        Button { pick(food) } label: {
            HStack(spacing: 10) {
                FoodIcon(food, size: 18).frame(width: 26)
                VStack(alignment: .leading, spacing: 1) {
                    Text(food.name).font(.subheadline.weight(.semibold)).foregroundStyle(.primary).multilineTextAlignment(.leading).lineLimit(2)
                    if let brand = food.brand { Text(brand).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                }
                Spacer(minLength: 8)
                Text(food.per100.kcal.map { "\($0.kcalText) kcal/100 \(food.unit.rawValue)" } ?? "? kcal")
                    .font(.caption).foregroundStyle(.secondary).monospacedDigit().fixedSize()
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

extension View {
    /// Typing starts: the card goes to the top, so the hits stand above the keyboard.
    func foodAddScroll(_ isSearching: Bool, _ proxy: ScrollViewProxy) -> some View {
        onChange(of: isSearching) { _, now in
            guard now else { return }
            Task {
                // After the keyboard took its room.
                try? await Task.sleep(for: .milliseconds(350))
                withAnimation(Theme.Motion.standard) { proxy.scrollTo(FoodAddCard.anchor, anchor: .top) }
            }
        }
    }
}
