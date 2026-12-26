import SwiftUI
import InstanTrackKit

/// Today's check-ins of both as a small battery: top row you, bottom row your friend – morning, midday, evening.
struct DayBattery: View {
    let mine: Set<DaySlot>
    let friend: Set<DaySlot>
    var cell = CGSize(width: 9, height: 7)

    var body: some View {
        VStack(spacing: 3) {
            row(mine)
            row(friend)
        }
        .accessibilityHidden(true)
    }

    private func row(_ sent: Set<DaySlot>) -> some View {
        HStack(spacing: 2) {
            ForEach(DaySlot.allCases, id: \.self) { slot in
                Capsule().fill(sent.contains(slot) ? Theme.flame : Theme.idle).frame(width: cell.width, height: cell.height)
            }
        }
    }
}

/// Next to the back button: who you are talking to, as one wide key that opens the profile (or the group).
struct ChatTitleKey: View {
    let partner: ChatPartner
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                switch partner {
                case .friend(let friend): Avatar(friend: friend, size: 28)
                case .group(let group): GroupAvatar(group: group, size: 28)
                }
                Text(partner.name).font(.subheadline.weight(.heavy)).foregroundStyle(.primary).lineLimit(1)
                    .frame(maxWidth: 130, alignment: .leading).fixedSize(horizontal: true, vertical: false)
                Image(systemName: "chevron.right").font(.caption2.weight(.heavy)).foregroundStyle(.secondary)
            }
        }
        .buttonStyle(.toolbarKey)
        .accessibilityLabel(partner.name)
        .accessibilityHint(isGroup ? "Öffnet die Gruppe" : "Öffnet das Profil")
    }

    private var isGroup: Bool {
        if case .group = partner { return true }
        return false
    }
}

/// Your flame together: grey while today is open, lit once you are both done. The battery shows what is still missing.
struct FlameKey: View {
    let flame: FlameState
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                FlameBadge(count: flame.count, lit: flame.todayComplete)
                DayBattery(mine: flame.todayMine.sentSlots, friend: flame.todayFriend.sentSlots)
            }
        }
        .buttonStyle(.toolbarKey)
        .accessibilityLabel("Flamme: \(flame.count) \(flame.count == 1 ? "Tag" : "Tage")")
        .accessibilityValue(flame.todayComplete ? "Heute geschafft" : "Heute \(flame.todayMine.sentSlots.count + flame.todayFriend.sentSlots.count) von 6 Check-ins")
        .accessibilityHint("Zeigt den heutigen Stand")
    }
}

/// Three numbers in a row (profile headers).
struct ProfileNumber: View {
    let value: String
    let label: String
    let symbol: String
    let color: Color

    var body: some View {
        VStack(spacing: 4) {
            Group {
                if symbol == "flame.fill" { Flame3D(size: 28, lit: color == Theme.flame) } else {
                    Image(systemName: symbol).font(.headline.weight(.bold)).foregroundStyle(color)
                }
            }
            .frame(height: 28)
            Text(value).font(.title3.weight(.heavy)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
            Text(label).font(.caption2.weight(.semibold)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .cardSurface(corner: 16)
        .accessibilityElement(children: .combine)
    }
}

/// A friend: picture, Track Score, your flame with today's state, and everything about the friendship itself.
struct FriendProfileSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    let friend: Friend
    @State private var confirmRemove = false
    @State private var confirmBlock = false

    var body: some View {
        let flame = model.flame(for: friend)
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    VStack(spacing: 10) {
                        Avatar(friend: friend, size: 112)
                        Text(friend.name).font(.title2.weight(.heavy)).multilineTextAlignment(.center)
                        Text(friend.isDemo ? "Demo-Freund" : "Befreundet seit \(friend.since.date(calendar: model.calendar).formatted(.dateTime.day().month(.wide).year()))")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    .padding(.top, 8)
                    HStack(spacing: 10) {
                        ProfileNumber(value: friend.score.map { $0.formatted() } ?? "–", label: "Track Score", symbol: "camera.fill", color: Theme.accent)
                        ProfileNumber(value: "\(flame.count)", label: "Eure Flamme", symbol: "flame.fill", color: flame.todayComplete ? Theme.flame : .secondary)
                    }
                    today(flame)
                    Text("Track Score: 1 Punkt für jedes Foto und jede Person, die es bekommt.")
                        .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    actions
                }
                .padding(20)
            }
            .background(Theme.background)
            .navigationTitle("Profil")
            .navigationBarTitleDisplayMode(.inline)
            .doneButton { dismiss() }
            .confirmationDialog("\(friend.name) entfernen?", isPresented: $confirmRemove, titleVisibility: .visible) {
                Button("Entfernen", role: .destructive) { end { try await model.removeFriend(friend.id) } }
            } message: {
                Text("Euer Chat und eure Flamme verschwinden. Ihr könnt euch später wieder über euren Code hinzufügen.")
            }
            .confirmationDialog("\(friend.name) blockieren?", isPresented: $confirmBlock, titleVisibility: .visible) {
                Button("Blockieren", role: .destructive) { end { try await model.block(friend.id) } }
            } message: {
                Text("Eure Freundschaft und euer Chat enden, eure Flamme geht verloren. \(friend.name) kann dich mit deinem Code nicht mehr hinzufügen und erfährt nichts davon.")
            }
        }
    }

    private func today(_ flame: FlameState) -> some View {
        CardSection(flame.todayComplete ? "Heute geschafft" : "Heute für eure Flamme") {
            CheckInTable(people: [("Du", flame.todayMine), (friend.firstName, flame.todayFriend)])
            Rectangle().fill(Theme.border).frame(height: 1.5)
            HStack(spacing: 8) {
                Image(systemName: "snowflake").font(.subheadline.weight(.bold)).foregroundStyle(.secondary)
                Text("Freeze diese Woche").font(.subheadline)
                Spacer(minLength: 8)
                Text("Du \(flame.freezesLeftMe) · \(friend.firstName) \(flame.freezesLeftFriend)").font(.subheadline.weight(.bold)).monospacedDigit()
            }
            .accessibilityElement(children: .combine)
        }
    }

    private var actions: some View {
        Card {
            action("Freund entfernen", "person.badge.minus") { confirmRemove = true }
            if !friend.isDemo {
                action("Melden", "exclamationmark.bubble") { if let url = model.reportURL(for: friend) { openURL(url) } }
                action("Blockieren", "hand.raised", color: Theme.negative) { confirmBlock = true }
            }
        }
    }

    private func action(_ title: String, _ symbol: String, color: Color = .primary, perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            Label { Text(title).font(.body.weight(.semibold)) } icon: { Image(systemName: symbol).frame(width: 26) }
                .foregroundStyle(color)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// The chat below closes by itself once the friend is gone.
    private func end(_ change: @escaping () async throws -> Void) {
        dismiss()
        Task {
            do { try await change() } catch { model.warn("Das hat nicht geklappt. Bist du online?") }
        }
    }
}

/// Who already did what today – one quiet colour, ticks instead of coloured buttons.
struct CheckInTable: View {
    let people: [(name: String, day: PersonDay)]

    var body: some View {
        Grid(alignment: .center, horizontalSpacing: 6, verticalSpacing: 12) {
            GridRow {
                Color.clear.frame(height: 1).gridCellUnsizedAxes(.vertical)
                ForEach(DaySlot.allCases, id: \.self) { Text($0.title) }
            }
            .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            ForEach(Array(people.enumerated()), id: \.offset) { _, person in
                GridRow {
                    Text(person.name).font(.subheadline.weight(.heavy)).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                    ForEach(DaySlot.allCases, id: \.self) { mark(person.day.sentSlots.contains($0)) }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(person.name): " + DaySlot.allCases.map { "\($0.title) \(person.day.sentSlots.contains($0) ? "gesendet" : "offen")" }
                    .joined(separator: ", "))
            }
        }
    }

    private func mark(_ done: Bool) -> some View {
        Image(systemName: done ? "checkmark.circle.fill" : "circle")
            .font(.title3.weight(.semibold))
            .foregroundStyle(done ? Theme.flame : Theme.idle)
            .frame(minWidth: 46)
    }
}
