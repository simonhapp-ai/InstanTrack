import SwiftUI
import InstanTrackKit

/// A chat with a friend or a group.
struct ChatView: View {
    @Environment(AppModel.self) private var model
    let partner: ChatPartner
    @State private var draft = ""
    @State private var confirmBlock = false
    @State private var confirmRemove = false
    @State private var showGroup = UIPreview.name == "group-info"
    /// The message that was pressed long: reactions and saving show up right there, the rest steps back.
    @State private var focused: UUID?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    var body: some View {
        let messages = model.messages(with: partner.id)
        ScrollViewReader { proxy in
            ScrollView {
                // Not lazy: chats are short (messages vanish), and a lazy stack sometimes opened blank at the bottom.
                VStack(spacing: 10) {
                    Group {
                        switch partner {
                        case .friend(let friend): FlameStatusCard(friend: friend, flame: model.flame(for: friend))
                        case .group(let group): GroupTodayCard(group: group)
                        }
                        Label("Gesehenes verschwindet, wenn du den Chat schließt. Lang drücken = reagieren oder speichern.", systemImage: "eye.slash")
                            .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.bottom, 6)
                    }
                    .opacity(focused == nil ? 1 : 0.25)
                    ForEach(Array(messages.enumerated()), id: \.element.id) { index, message in
                        let previous = index > 0 ? messages[index - 1] : nil
                        if previous.map({ !model.calendar.isDate($0.date, inSameDayAs: message.date) }) ?? true {
                            Text(message.date.formatted(.relative(presentation: .named, unitsStyle: .wide)).capitalized)
                                .font(.caption.weight(.heavy)).foregroundStyle(.secondary).padding(.top, 8)
                                .opacity(focused == nil ? 1 : 0.25)
                        }
                        row(message, previous: previous, proxy: proxy).id(message.id)
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
                .onTapGesture { focus(nil) }
            }
            .defaultScrollAnchor(.bottom)
            .background(Theme.background)
            .safeAreaInset(edge: .bottom) { composer(proxy: proxy, lastID: messages.last?.id) }
            .task {
                // The cards get their final height a moment later than the scroll view its position.
                try? await Task.sleep(for: .milliseconds(50))
                if let last = messages.last { proxy.scrollTo(last.id, anchor: .bottom) }
            }
            .onChange(of: messages.last?.id) { _, last in
                if let last, messages.last?.fromMe == true { withAnimation(Theme.Motion.standard) { proxy.scrollTo(last, anchor: .bottom) } }
            }
            .onAppear {
                if UIPreview.name == "chat-react" { focused = messages.last { !$0.fromMe && !$0.isUnopened && $0.photoFile != nil }?.id }
            }
        }
        .navigationTitle(partner.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .toolbar { toolbar }
        .sheet(isPresented: $showGroup) {
            if let group = model.group(partner.id) { GroupInfoSheet(group: group) }
        }
        .confirmationDialog("\(partner.name) blockieren?", isPresented: $confirmBlock, titleVisibility: .visible) {
            Button("Blockieren", role: .destructive) {
                dismiss()
                Task { await model.block(partner.id) }
            }
        } message: {
            Text("Eure Freundschaft und euer Chat enden, eure Flamme geht verloren. \(partner.name) kann dich mit deinem Code nicht mehr hinzufügen und erfährt nichts davon.")
        }
        .confirmationDialog("\(partner.name) entfernen?", isPresented: $confirmRemove, titleVisibility: .visible) {
            Button("Entfernen", role: .destructive) {
                dismiss()
                Task { await model.removeFriend(partner.id) }
            }
        } message: {
            Text("Euer Chat und eure Flamme verschwinden. Ihr könnt euch später wieder über euren Code hinzufügen.")
        }
        // Left the group, or removed from it: nothing to show here any more.
        .onChange(of: model.partner(partner.id) == nil) { _, gone in if gone { dismiss() } }
        .onAppear { model.markSentSeen(with: partner.id) }
        .onChange(of: messages.count) { model.markSentSeen(with: partner.id) }
        .onDisappear { model.closeChat(with: partner.id) }
        // New messages arrive while the chat is open (no push yet – a quiet poll).
        .task {
            while !Task.isCancelled {
                await model.syncSocial()
                try? await Task.sleep(for: .seconds(15))
            }
        }
    }

    // MARK: Messages

    @ViewBuilder
    private func row(_ message: ChatMessage, previous: ChatMessage?, proxy: ScrollViewProxy) -> some View {
        let sender = model.sender(of: message)
        if case .reacted(let emoji, let slot) = message.kind {
            Text("\(sender?.firstName ?? "Jemand") hat mit \(emoji) auf \(slot.map { "deinen \($0.title)s-Check-in" } ?? "deine Nachricht") reagiert")
                .font(.caption.weight(.bold)).foregroundStyle(.secondary).multilineTextAlignment(.center)
                .padding(.vertical, 4)
                .opacity(focused == nil ? 1 : 0.25)
        } else {
            let isFocused = focused == message.id
            // In a group the name stands above the first message of a run.
            let showsName = isGroup && !message.fromMe && (previous?.isNotice != false || previous?.fromMe != false || previous?.senderID != message.senderID)
            VStack(alignment: message.fromMe ? .trailing : .leading, spacing: 8) {
                if isFocused {
                    ReactionBar(message: message) { emoji in
                        model.react(to: message.id, with: emoji)
                        focus(nil)
                    } save: {
                        model.toggleSaved(message.id)
                        focus(nil)
                    }
                    .transition(.scale(scale: 0.7, anchor: message.fromMe ? .bottomTrailing : .bottomLeading).combined(with: .opacity))
                }
                MessageBubble(message: message, sender: sender, name: showsName ? sender?.name : nil,
                              personName: { model.person($0, in: model.group(partner.id)).firstName }) { model.open(message.id) }
                    .onLongPressGesture(minimumDuration: 0.3) {
                        guard !message.isUnopened else { return }
                        focus(message.id)
                        withAnimation(Theme.Motion.standard) { proxy.scrollTo(message.id, anchor: .top) }
                    }
                    .accessibilityActions { accessibilityActions(message) }
            }
            .frame(maxWidth: .infinity, alignment: message.fromMe ? .trailing : .leading)
            .opacity(focused == nil || isFocused ? 1 : 0.25)
            .sensoryFeedback(.impact(weight: .medium), trigger: isFocused) { _, new in new }
        }
    }

    @ViewBuilder
    private func accessibilityActions(_ message: ChatMessage) -> some View {
        if !message.isUnopened {
            if !message.fromMe {
                ForEach(MessageReaction.choices, id: \.self) { emoji in
                    Button("Mit \(emoji) reagieren") { model.react(to: message.id, with: emoji) }
                }
            }
            Button(message.saved ? "Nicht mehr speichern" : "Im Chat speichern") { model.toggleSaved(message.id) }
        }
    }

    private var isGroup: Bool {
        if case .group = partner { return true }
        return false
    }

    private func focus(_ id: UUID?) {
        guard focused != id else { return }
        withAnimation(Theme.Motion.standard) { focused = id }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        switch partner {
        case .friend(let friend):
            ToolbarItem(placement: .topBarTrailing) {
                let flame = model.flame(for: friend)
                FlameBadge(count: flame.count, atRisk: flame.atRisk)
            }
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
        case .group:
            ToolbarItem(placement: .topBarTrailing) {
                Button { showGroup = true } label: {
                    Image(systemName: "person.2.fill").font(.headline.weight(.heavy)).frame(width: 44, height: 44)
                }
                .accessibilityLabel("Gruppe verwalten")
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
                model.sendText(draft, to: partner.id)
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
            side(friend.firstName, day: flame.todayFriend,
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
    /// nil = me.
    let sender: Friend?
    /// Shown above the message in a group.
    var name: String?
    var personName: (UUID) -> String = { _ in "Freund:in" }
    var open: () -> Void = {}

    var body: some View {
        HStack(alignment: .bottom, spacing: 8) {
            if message.fromMe { Spacer(minLength: 20) } else if let sender { Avatar(friend: sender, size: 28) }
            VStack(alignment: message.fromMe ? .trailing : .leading, spacing: 4) {
                if let name { Text(name).font(.caption.weight(.heavy)).foregroundStyle(.secondary).padding(.leading, 4) }
                if message.isUnopened { unopened } else { content }
                if !message.reactions.isEmpty {
                    ReactionPills(reactions: message.reactions, name: personName)
                        .padding(.top, -14).padding(.horizontal, 10)
                }
                if message.saved {
                    Label("Gespeichert", systemImage: "bookmark.fill")
                        .font(.caption2.weight(.heavy)).foregroundStyle(.secondary)
                        .accessibilityLabel("Im Chat gespeichert")
                }
            }
            if !message.fromMe { Spacer(minLength: 20) }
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
        case .goalReached, .reacted: "Neuigkeit"
        }
    }

    private var icon: String {
        switch message.kind {
        case .text: "bubble.left.fill"
        case .checkIn(let snapshot): snapshot.photoFile == nil ? snapshot.slot.symbol : "photo.fill"
        case .goalReached, .reacted: "checkmark.seal.fill"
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
        case .reacted: EmptyView()
        }
    }
}

extension Friend {
    var firstName: String { name.split(separator: " ").first.map(String.init) ?? name }
}
