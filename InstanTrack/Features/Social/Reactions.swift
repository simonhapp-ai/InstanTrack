import SwiftUI
import InstanTrackKit

/// Shown above a message after a long press: reactions (not on my own messages) and saving.
/// The same emoji again takes the reaction back.
struct ReactionBar: View {
    let message: ChatMessage
    let react: (String) -> Void
    let save: () -> Void

    var body: some View {
        HStack(spacing: 2) {
            if !message.fromMe {
                emojis
                Capsule().fill(Theme.border).frame(width: 2, height: 26).padding(.horizontal, 3)
            }
            Button(action: save) {
                HStack(spacing: 6) {
                    Image(systemName: message.saved ? "bookmark.slash.fill" : "bookmark.fill").font(.headline.weight(.heavy))
                    if message.fromMe { Text(message.saved ? "Nicht mehr speichern" : "Im Chat speichern").font(.subheadline.weight(.bold)) }
                }
                .foregroundStyle(message.fromMe ? AnyShapeStyle(.primary) : AnyShapeStyle(Theme.accent))
                .padding(.horizontal, message.fromMe ? 12 : 0)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(message.saved ? "Nicht mehr speichern" : "Im Chat speichern")
        }
        .padding(.horizontal, 6).padding(.vertical, 4)
        .chunky(.neutral, shape: Capsule(), lip: 3)
    }

    private var emojis: some View {
        ForEach(MessageReaction.choices, id: \.self) { emoji in
            let selected = message.myReaction
            Button { react(emoji) } label: {
                Text(emoji).font(.system(size: 27))
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(selected == emoji ? Theme.accentSoft : .clear))
                    .overlay(Circle().strokeBorder(selected == emoji ? Theme.accent : .clear, lineWidth: 2))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Mit \(emoji) reagieren")
            .accessibilityAddTraits(selected == emoji ? .isSelected : [])
        }
    }
}

/// The reactions on a message, one pill per emoji (mine is outlined in pink).
struct ReactionPills: View {
    let reactions: [MessageReaction]
    let name: (UUID) -> String

    var body: some View {
        HStack(spacing: 4) {
            ForEach(emojis, id: \.self) { emoji in
                let people = reactions.filter { $0.emoji == emoji }
                let mine = people.contains { $0.personID == nil }
                HStack(spacing: 3) {
                    Text(emoji).font(.system(size: 15))
                    if people.count > 1 { Text("\(people.count)").font(.caption.weight(.heavy)).monospacedDigit() }
                }
                .padding(.horizontal, 8).frame(height: 28)
                .background(Capsule().fill(mine ? Theme.accentSoft : Theme.cardBackground))
                .overlay(Capsule().strokeBorder(mine ? Theme.accent : Theme.border, lineWidth: 2))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Reaktionen: " + reactions.map { "\($0.emoji) von \($0.personID.map(name) ?? "dir")" }.joined(separator: ", "))
    }

    private var emojis: [String] {
        reactions.reduce(into: []) { list, reaction in if !list.contains(reaction.emoji) { list.append(reaction.emoji) } }
    }
}
