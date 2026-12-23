import SwiftUI
import InstanTrackKit

/// A check-in in the chat. With a photo: the picture with the nutrition values attached below (tap = the foods).
/// Without: the list of foods with the values as its sum line.
struct CheckInCard: View {
    let snapshot: CheckInSnapshot
    let fromMe: Bool
    @State private var showsFoods = false

    static let width: CGFloat = 268

    var body: some View {
        let photo = PhotoStore.thumbnail(snapshot.photoFile)
        VStack(alignment: .leading, spacing: 0) {
            if let photo {
                photoHeader(photo)
            } else {
                listHeader
            }
            VStack(alignment: .leading, spacing: 10) {
                if photo != nil {
                    photoTitle
                    if showsFoods { foods }
                } else if items.isEmpty {
                    Text(snapshot.title).font(.subheadline.weight(.bold)).lineLimit(3)
                } else {
                    foods
                }
                if photo == nil || showsFoods { Rectangle().fill(Theme.border).frame(height: 1.5) }
                NutritionStrip(snapshot: snapshot, color: tint)
            }
            .padding(12)
        }
        .frame(width: Self.width)
        .background(Theme.cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(fromMe ? Theme.accent : Theme.border, lineWidth: 2))
        .accessibilityElement(children: .combine)
    }

    private var tint: Color { fromMe ? Theme.accent : Theme.teal }
    private var items: [CheckInSnapshot.Item] { snapshot.items ?? [] }

    // MARK: Photo

    private func photoHeader(_ photo: UIImage) -> some View {
        Image(uiImage: photo).resizable().scaledToFill()
            .frame(width: Self.width, height: Self.width * 0.92)
            .clipped()
            .overlay(alignment: .topLeading) {
                Label(snapshot.slot.title, systemImage: snapshot.slot.symbol)
                    .font(.caption.weight(.heavy)).foregroundStyle(tint)
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(Capsule().fill(Theme.cardBackground))
                    .padding(12)
            }
            .accessibilityLabel("Foto, \(snapshot.slot.title)s-Check-in")
    }

    @ViewBuilder
    private var photoTitle: some View {
        if items.count > 1 {
            Button { withAnimation(Theme.Motion.standard) { showsFoods.toggle() } } label: {
                HStack(spacing: 6) {
                    Text(snapshot.title).font(.subheadline.weight(.bold)).lineLimit(showsFoods ? 3 : 1)
                    Spacer(minLength: 4)
                    Image(systemName: showsFoods ? "chevron.up" : "chevron.down").font(.caption.weight(.heavy)).foregroundStyle(.secondary)
                }
                .frame(minHeight: 30)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(showsFoods ? "Lebensmittel ausblenden" : "Lebensmittel zeigen")
        } else {
            Text(snapshot.title).font(.subheadline.weight(.bold)).lineLimit(2)
        }
    }

    // MARK: List

    private var listHeader: some View {
        HStack(spacing: 10) {
            Image(systemName: snapshot.slot.symbol).font(.headline.weight(.heavy))
            Text("\(snapshot.slot.title)s-Check-in").font(.subheadline.weight(.heavy))
            Spacer()
            if items.isEmpty { Text(snapshot.emojis).font(.title3) }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(tint)
    }

    private var foods: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                HStack(spacing: 8) {
                    Text(item.emoji).font(.title3).frame(width: 28)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(item.name).font(.subheadline.weight(.bold)).lineLimit(1)
                        Text(item.amount).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 4)
                    Text(item.kcal.map(\.kcalText) ?? "?").font(.subheadline.weight(.heavy)).monospacedDigit()
                        .accessibilityLabel(item.kcal.map { "\($0.kcalText) Kilokalorien" } ?? "Kalorien unbekannt")
                }
            }
            if let more = snapshot.moreItems {
                Text("+ \(more) weitere").font(.caption.weight(.bold)).foregroundStyle(.secondary).padding(.leading, 36)
            }
        }
    }
}

/// kcal · protein · carbs · fat, and how far the day is – the part every check-in has.
struct NutritionStrip: View {
    let snapshot: CheckInSnapshot
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .bottom, spacing: 8) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(snapshot.kcal?.kcalText ?? "–").font(.title2.weight(.heavy)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                    Text("kcal").font(.caption2.weight(.bold)).foregroundStyle(.secondary)
                }
                .frame(width: 66, alignment: .leading)
                macro("Eiweiß", snapshot.protein, Theme.protein)
                macro("Kohlenh.", snapshot.carbs, Theme.carbs)
                macro("Fett", snapshot.fat, Theme.fat)
            }
            HStack(spacing: 8) {
                ChunkyProgressBar(value: snapshot.dayProgress, color: color, height: 8)
                Text("\(Int((snapshot.dayProgress * 100).rounded())) % vom Tag")
                    .font(.caption2.weight(.bold)).foregroundStyle(.secondary).monospacedDigit().fixedSize()
            }
        }
    }

    private func macro(_ title: String, _ value: Double?, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Capsule().fill(color).frame(width: 18, height: 5)
            Text(value.map { "\(Int($0.rounded())) g" } ?? "–").font(.subheadline.weight(.heavy)).monospacedDigit()
            Text(title).font(.caption2.weight(.bold)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
