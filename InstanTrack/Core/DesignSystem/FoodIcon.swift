import SwiftUI
import InstanTrackKit

/// The picture of a food: its emoji, or – when there is no fitting one – its first two letters on a coloured disc. Never a wrong picture.
struct FoodIcon: View {
    let emoji: String
    let name: String
    /// Font size of the emoji; the disc is as big as an emoji of that size.
    let size: CGFloat
    /// On the plate the size belongs to the plate, elsewhere to the text around it.
    var scalesWithText = true
    @ScaledMetric(relativeTo: .title3) private var scale: CGFloat = 1

    var body: some View {
        let size = scalesWithText ? size * min(scale, 1.6) : size
        if let shown = FoodEmoji.shown(emoji, name: name) {
            Text(shown).font(.system(size: size)).fixedSize()
        } else {
            Text(FoodEmoji.initials(name))
                .font(.system(size: size * 0.5, weight: .heavy, design: .rounded)).foregroundStyle(.white).lineLimit(1)
                .frame(width: size * 1.12, height: size * 1.12)
                .background(Circle().fill(color))
                .accessibilityHidden(true)
        }
    }

    /// Always the same colour for the same food, on every phone.
    private var color: Color {
        let colors = [Theme.accentEdge, Theme.tealEdge, Theme.fat, Theme.goldEdge, Theme.waterEdge]
        return colors[name.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xFFFF } % colors.count]
    }
}

extension FoodIcon {
    init(_ food: FoodItem, size: CGFloat) { self.init(emoji: food.emoji, name: food.name, size: size) }
}

/// Where the calories come from: the whole bar is this food (100 %), each colour is its share. Below it the exact grams.
struct EnergySplitView: View {
    let kcal: Double?
    let protein: Double?
    let carbs: Double?
    let fat: Double?
    /// Text on the right of the calories ("Tagesziel: 55 %").
    var note: String?

    var body: some View {
        let split = EnergySplit(kcal: kcal, protein: protein, carbs: carbs, fat: fat)
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(kcal?.kcalText ?? "?").font(.title2.weight(.heavy)).monospacedDigit()
                Text("kcal").font(.subheadline.weight(.bold)).foregroundStyle(.secondary)
                Spacer(minLength: 6)
                if let note { Text(note).font(.caption.weight(.bold)).foregroundStyle(.secondary).monospacedDigit() }
            }
            .lineLimit(1)
            if let split { bar(split) }
            HStack(alignment: .top, spacing: 8) {
                gram("Eiweiß", protein, Theme.protein)
                gram("Kohlenh.", carbs, Theme.carbs)
                gram("Fett", fat, Theme.fat)
                if let split, let rest = split.shares.first(where: { $0.part == .other }) {
                    legend(split.isIncomplete ? "unbekannt" : "Sonstiges", "\(rest.percent) %", Theme.idle)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken(split))
    }

    private func bar(_ split: EnergySplit) -> some View {
        let shares = split.shares.filter { $0.fraction > 0 }
        return GeometryReader { proxy in
            let width = proxy.size.width - CGFloat(shares.count - 1) * 2
            HStack(spacing: 2) {
                ForEach(shares, id: \.part) { share in
                    let part = max(3, width * share.fraction)
                    Rectangle().fill(color(share.part))
                        .frame(width: part)
                        .overlay {
                            if part > 32 {
                                Text("\(share.percent) %").font(.system(size: 12, weight: .heavy, design: .rounded)).monospacedDigit()
                                    .foregroundStyle(.black.opacity(0.75)).fixedSize()
                            }
                        }
                }
            }
        }
        .frame(height: 22)
        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
    }

    private func gram(_ title: String, _ value: Double?, _ color: Color) -> some View {
        legend(title, value.map { "\(Int($0.rounded())) g" } ?? "?", color)
    }

    private func legend(_ title: String, _ value: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(value).font(.subheadline.weight(.heavy)).monospacedDigit()
            HStack(spacing: 4) {
                RoundedRectangle(cornerRadius: 2.5, style: .continuous).fill(color).frame(width: 9, height: 9)
                Text(title).font(.caption2.weight(.bold)).foregroundStyle(.secondary).minimumScaleFactor(0.75)
            }
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func color(_ part: EnergySplit.Part) -> Color {
        switch part {
        case .protein: Theme.protein
        case .carbs: Theme.carbs
        case .fat: Theme.fat
        case .other: Theme.idle
        }
    }

    private func spoken(_ split: EnergySplit?) -> String {
        func text(_ title: String, _ grams: Double?, _ part: EnergySplit.Part) -> String {
            guard let grams else { return "\(title) unbekannt" }
            let percent = split?.shares.first { $0.part == part }?.percent
            return "\(title) \(Int(grams.rounded())) Gramm" + (percent.map { ", \($0) Prozent der Kalorien" } ?? "")
        }
        return ([kcal.map { "\($0.kcalText) Kilokalorien" } ?? "Kalorien unbekannt", text("Eiweiß", protein, .protein),
                 text("Kohlenhydrate", carbs, .carbs), text("Fett", fat, .fat)] + [note].compactMap { $0 }).joined(separator: ". ")
    }
}

extension EnergySplitView {
    init(_ nutrients: Nutrients, note: String? = nil) {
        self.init(kcal: nutrients.kcal, protein: nutrients.protein, carbs: nutrients.carbs, fat: nutrients.fat, note: note)
    }

    /// A check-in; the note is where the sender's day stands after it.
    init(_ snapshot: CheckInSnapshot) {
        self.init(kcal: snapshot.kcal, protein: snapshot.protein, carbs: snapshot.carbs, fat: snapshot.fat,
                  note: "Tagesziel: \(Int((snapshot.dayProgress * 100).rounded())) %")
    }
}
