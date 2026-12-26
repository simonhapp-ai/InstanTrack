import SwiftUI
import InstanTrackKit

/// Your own numbers per 100 g for any food – the AI's guess, a label with gaps or something home-made. Empty = unknown.
/// Back to the old numbers = the old food again.
struct OwnValuesCard: View {
    let original: FoodItem
    @Binding var food: FoodItem
    @State private var isOpen: Bool
    @State private var texts: [String]
    @FocusState private var focused: Int?

    private static let fields: [(title: String, unit: String, limit: Double, path: WritableKeyPath<Nutrients, Double?>)] = [
        ("Kalorien", "kcal", 900, \.kcal), ("Eiweiß", "g", 100, \.protein), ("Kohlenhydrate", "g", 100, \.carbs), ("Fett", "g", 100, \.fat),
    ]

    init(original: FoodItem, food: Binding<FoodItem>) {
        self.original = original
        _food = food
        // Nothing known: that is what is missing here.
        _isOpen = State(initialValue: original.per100.kcal == nil || UIPreview.name == "review-values")
        _texts = State(initialValue: Self.fields.map { original.per100[keyPath: $0.path].map(Self.text) ?? "" })
    }

    var body: some View {
        Card {
            FoldHeader(symbol: "pencil", tint: Theme.fat, title: "Eigene Werte", detail: "pro 100 \(food.unit.rawValue)", isOpen: isOpen) { isOpen.toggle() }
            if isOpen {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), spacing: 10)], spacing: 10) {
                    ForEach(Self.fields.indices, id: \.self) { index in
                        let field = Self.fields[index]
                        VStack(alignment: .leading, spacing: 4) {
                            Text(field.title).font(.caption.weight(.heavy)).foregroundStyle(.secondary)
                            HStack(spacing: 4) {
                                TextField("?", text: $texts[index]).keyboardType(.decimalPad).focused($focused, equals: index)
                                    .font(.title3.weight(.heavy)).monospacedDigit()
                                    .accessibilityLabel("\(field.title) pro 100 \(food.unit.rawValue)")
                                Text(field.unit).font(.subheadline.weight(.bold)).foregroundStyle(.secondary)
                            }
                        }
                        .padding(.horizontal, 12).padding(.vertical, 8)
                        .background(RoundedRectangle(cornerRadius: 14).fill(Theme.background))
                        .contentShape(Rectangle())
                        .onTapGesture { focused = index }
                    }
                }
                Text(isTooMuch ? "Zusammen sind das mehr als 100 g. Schau nochmal auf die Packung."
                               : "Steht auf der Packung. Die App merkt sich deine Werte für „\(food.name)“.")
                    .font(.caption).foregroundStyle(isTooMuch ? Theme.flame : .secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .onChange(of: texts) { _, new in apply(new) }
    }

    private var isTooMuch: Bool {
        food.unit == .gram && [food.per100.protein, food.per100.carbs, food.per100.fat].compactMap { $0 }.reduce(0, +) > 101
    }

    private func apply(_ texts: [String]) {
        // Untouched fields keep their exact number, only the shown one is rounded.
        var values = original.per100
        for (field, text) in zip(Self.fields, texts) where text != original.per100[keyPath: field.path].map(Self.text) ?? "" {
            values[keyPath: field.path] = Double(text.replacingOccurrences(of: ",", with: ".")).map { min(field.limit, max(0, $0)) }
        }
        food = values == original.per100 ? original : .own(name: original.name, per100: values, base: original)
    }

    private static func text(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...1)).grouping(.never).locale(Locale(identifier: "de_DE")))
    }
}
