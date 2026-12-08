import SwiftUI
import InstanTrackKit

struct ChatView: View {
    @Environment(AppModel.self) private var model
    let friend: Friend
    @State private var draft = ""

    var body: some View {
        let messages = model.messages(with: friend.id)
        let flame = model.flame(for: friend)
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 10) {
                    FlameStatusCard(friend: friend, flame: flame)
                        .padding(.bottom, 6)
                    ForEach(Array(messages.enumerated()), id: \.element.id) { index, message in
                        if index == 0 || !model.calendar.isDate(messages[index - 1].date, inSameDayAs: message.date) {
                            Text(message.date.formatted(.relative(presentation: .named, unitsStyle: .wide)).capitalized)
                                .font(.caption.weight(.heavy)).foregroundStyle(.secondary).padding(.top, 8)
                        }
                        MessageBubble(message: message, friend: friend).id(message.id)
                    }
                }
                .padding(16)
            }
            .defaultScrollAnchor(.bottom)
            .background(Theme.background)
            .safeAreaInset(edge: .bottom) { composer(proxy: proxy, lastID: messages.last?.id) }
        }
        .navigationTitle(friend.name)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { model.hidesTabBar = true }
        .onDisappear { model.hidesTabBar = false }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { FlameBadge(count: flame.count, atRisk: flame.atRisk) }
        }
    }

    private func composer(proxy: ScrollViewProxy, lastID: UUID?) -> some View {
        HStack(spacing: 10) {
            Button { model.hidesTabBar = false; model.tab = .capture } label: {
                Image(systemName: "camera.fill").font(.headline).frame(width: 44, height: 40)
            }
            .buttonStyle(.chunky(.primary))
            .accessibilityLabel("Check-in aufnehmen")
            TextField("Nachricht", text: $draft, axis: .vertical)
                .lineLimit(1...4)
                .padding(.horizontal, 14).padding(.vertical, 10)
                .background(Capsule().fill(Theme.cardBackground))
                .overlay(Capsule().strokeBorder(Theme.border, lineWidth: 2))
            Button {
                model.sendText(draft, to: friend.id)
                draft = ""
            } label: {
                Image(systemName: "arrow.up").font(.headline.weight(.heavy)).frame(width: 40, height: 40)
            }
            .buttonStyle(.chunkyCircle(diameter: 44))
            .disabled(draft.trimmingCharacters(in: .whitespaces).isEmpty)
            .accessibilityLabel("Senden")
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(Theme.background)
    }
}

/// Today's state of the flame: both sides' check-ins, goals and freezes.
struct FlameStatusCard: View {
    let friend: Friend
    let flame: FlameState

    var body: some View {
        Card {
            HStack {
                FlameBadge(count: flame.count, atRisk: flame.atRisk)
                Text(flame.todayComplete ? "Heute geschafft!" : flame.count > 0 ? "Heute noch offen" : "Startet mit eurem ersten vollen Tag")
                    .font(.subheadline.weight(.bold)).foregroundStyle(flame.todayComplete ? Theme.teal : .secondary)
                Spacer()
            }
            side("Du", day: flame.todayMine, freezes: flame.freezesLeftMe, color: Theme.accent)
            side(friend.name.split(separator: " ").first.map(String.init) ?? friend.name, day: flame.todayFriend,
                 freezes: flame.freezesLeftFriend, color: Theme.teal)
        }
    }

    private func side(_ name: String, day: PersonDay, freezes: Int, color: Color) -> some View {
        HStack(spacing: 10) {
            Text(name).font(.subheadline.weight(.heavy)).frame(width: 64, alignment: .leading).lineLimit(1)
            SlotDots(sent: day.sentSlots, color: color)
            Image(systemName: day.goalMet ? "target" : "circle.dashed").foregroundStyle(day.goalMet ? Theme.teal : .secondary)
                .accessibilityLabel(day.goalMet ? "Ziel erreicht" : "Ziel offen")
            Spacer()
            Label("\(freezes)", systemImage: "snowflake").font(.caption.weight(.heavy))
                .foregroundStyle(freezes > 0 ? Theme.freeze : .secondary)
                .accessibilityLabel("\(freezes) Freeze übrig")
        }
    }
}

struct MessageBubble: View {
    let message: ChatMessage
    let friend: Friend

    var body: some View {
        HStack(alignment: .bottom, spacing: 8) {
            if message.fromMe { Spacer(minLength: 50) } else { Avatar(friend: friend, size: 28) }
            content
            if !message.fromMe { Spacer(minLength: 50) }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch message.kind {
        case .text(let text):
            Text(text)
                .font(.body)
                .foregroundStyle(message.fromMe ? .white : .primary)
                .padding(.horizontal, 14).padding(.vertical, 10)
                .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(message.fromMe ? Theme.accent : Theme.cardBackground))
                .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(message.fromMe ? .clear : Theme.border, lineWidth: 2))
        case .checkIn(let snapshot):
            CheckInCard(snapshot: snapshot, fromMe: message.fromMe)
        case .goalReached:
            Label("Tagesziel geschafft", systemImage: "checkmark.seal.fill")
                .font(.subheadline.weight(.heavy)).foregroundStyle(.white)
                .padding(.horizontal, 14).padding(.vertical, 10)
                .background(Capsule().fill(Theme.teal))
        }
    }
}

struct CheckInCard: View {
    let snapshot: CheckInSnapshot
    let fromMe: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let image = PhotoStore.image(snapshot.photoFile) {
                Image(uiImage: image).resizable().scaledToFill().frame(width: 220, height: 160)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            } else {
                Text(snapshot.emojis).font(.system(size: 40)).frame(width: 220, height: 70)
                    .background(RoundedRectangle(cornerRadius: 14).fill(Theme.background))
            }
            Label("\(snapshot.slot.title)s-Check-in", systemImage: snapshot.slot.symbol)
                .font(.caption.weight(.heavy)).foregroundStyle(fromMe ? Theme.accent : Theme.teal)
            Text(snapshot.title).font(.subheadline.weight(.bold)).lineLimit(2)
            HStack(spacing: 10) {
                Text("\((snapshot.kcal ?? 0).kcalText) kcal").font(.subheadline.weight(.heavy))
                Text("\(Int((snapshot.protein ?? 0).rounded())) g Eiweiß").font(.caption).foregroundStyle(.secondary)
            }
            ChunkyProgressBar(value: snapshot.dayProgress, color: fromMe ? Theme.accent : Theme.teal, height: 7)
            Text("\(Int((snapshot.dayProgress * 100).rounded())) % vom Tagesziel").font(.caption2).foregroundStyle(.secondary)
        }
        .frame(width: 220)
        .padding(12)
        .cardSurface(corner: 20, highlighted: fromMe)
        .accessibilityElement(children: .combine)
    }
}
