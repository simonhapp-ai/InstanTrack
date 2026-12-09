import SwiftUI
import InstanTrackKit

struct ChatView: View {
    @Environment(AppModel.self) private var model
    let friend: Friend
    @State private var draft = ""
    @State private var confirmBlock = false
    @State private var confirmRemove = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    var body: some View {
        let messages = model.messages(with: friend.id)
        let flame = model.flame(for: friend)
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 10) {
                    FlameStatusCard(friend: friend, flame: flame)
                    Label("Gesehenes verschwindet, wenn du den Chat schließt. Lang drücken = speichern.", systemImage: "eye.slash")
                        .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.bottom, 6)
                    ForEach(Array(messages.enumerated()), id: \.element.id) { index, message in
                        if index == 0 || !model.calendar.isDate(messages[index - 1].date, inSameDayAs: message.date) {
                            Text(message.date.formatted(.relative(presentation: .named, unitsStyle: .wide)).capitalized)
                                .font(.caption.weight(.heavy)).foregroundStyle(.secondary).padding(.top, 8)
                        }
                        MessageBubble(message: message, friend: friend) { model.open(message.id) }
                            .contextMenu {
                                Button(message.saved ? "Nicht mehr speichern" : "Im Chat speichern",
                                       systemImage: message.saved ? "bookmark.slash" : "bookmark") {
                                    model.toggleSaved(message.id)
                                }
                            }
                            .id(message.id)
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
        .toolbar(.hidden, for: .tabBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { FlameBadge(count: flame.count, atRisk: flame.atRisk) }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("Freund entfernen", systemImage: "person.badge.minus") { confirmRemove = true }
                    if !friend.isDemo {
                        Button("Melden", systemImage: "exclamationmark.bubble") {
                            if let url = model.reportURL(for: friend) { openURL(url) }
                        }
                        Button("Blockieren", systemImage: "hand.raised", role: .destructive) { confirmBlock = true }
                    }
                } label: {
                    Image(systemName: "ellipsis").font(.headline.weight(.heavy)).frame(width: 44, height: 44)
                }
                .accessibilityLabel("Mehr")
            }
        }
        .confirmationDialog("\(friend.name) blockieren?", isPresented: $confirmBlock, titleVisibility: .visible) {
            Button("Blockieren", role: .destructive) {
                dismiss()
                Task { await model.block(friend.id) }
            }
        } message: {
            Text("Eure Freundschaft und euer Chat enden, eure Flamme geht verloren. \(friend.name) kann dich mit deinem Code nicht mehr hinzufügen und erfährt nichts davon.")
        }
        .confirmationDialog("\(friend.name) entfernen?", isPresented: $confirmRemove, titleVisibility: .visible) {
            Button("Entfernen", role: .destructive) {
                dismiss()
                Task { await model.removeFriend(friend.id) }
            }
        } message: {
            Text("Euer Chat und eure Flamme verschwinden. Ihr könnt euch später wieder über euren Code hinzufügen.")
        }
        .onAppear { model.markSentSeen(with: friend.id) }
        .onChange(of: messages.count) { model.markSentSeen(with: friend.id) }
        .onDisappear { model.closeChat(with: friend.id) }
        // New messages arrive while the chat is open (no push yet – a quiet poll).
        .task {
            while !Task.isCancelled {
                await model.syncSocial()
                try? await Task.sleep(for: .seconds(15))
            }
        }
    }

    private func composer(proxy: ScrollViewProxy, lastID: UUID?) -> some View {
        HStack(spacing: 10) {
            Button { model.tab = .capture } label: {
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
    var open: () -> Void = {}

    var body: some View {
        HStack(alignment: .bottom, spacing: 8) {
            if message.fromMe { Spacer(minLength: 50) } else { Avatar(friend: friend, size: 28) }
            VStack(alignment: message.fromMe ? .trailing : .leading, spacing: 4) {
                if message.isUnopened { unopened } else { content }
                if message.saved {
                    Label("Gespeichert", systemImage: "bookmark.fill")
                        .font(.caption2.weight(.heavy)).foregroundStyle(.secondary)
                        .accessibilityLabel("Im Chat gespeichert")
                }
            }
            if !message.fromMe { Spacer(minLength: 50) }
        }
    }

    /// A new message waits closed – tap to open (Snapchat-like). Then it is gone when the chat closes.
    private var unopened: some View {
        Button(action: open) {
            HStack(spacing: 10) {
                Image(systemName: icon).font(.headline.weight(.heavy))
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.subheadline.weight(.heavy))
                    Text("Tippen zum Öffnen").font(.caption.weight(.semibold)).opacity(0.85)
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
        }
        .buttonStyle(.chunky(.teal))
        .accessibilityHint("Öffnet die Nachricht. Nach dem Schließen des Chats ist sie weg, außer du speicherst sie.")
    }

    private var title: String {
        switch message.kind {
        case .text: "Neue Nachricht"
        case .checkIn(let snapshot): "\(snapshot.slot.title)s-Check-in"
        case .goalReached: "Neuigkeit"
        }
    }

    private var icon: String {
        switch message.kind {
        case .text: "bubble.left.fill"
        case .checkIn(let snapshot): snapshot.photoFile == nil ? snapshot.slot.symbol : "photo.fill"
        case .goalReached: "checkmark.seal.fill"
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
