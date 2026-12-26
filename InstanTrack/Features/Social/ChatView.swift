import SwiftUI
import InstanTrackKit

/// A chat with a friend or a group.
struct ChatView: View {
    @Environment(AppModel.self) private var model
    let partner: ChatPartner
    @State private var draft = ""
    @State private var showProfile = UIPreview.name == "group-info" || UIPreview.name == "friend"
    /// The message that was pressed long: reactions and saving show up right there, the rest steps back.
    @State private var focused: UUID?
    /// New check-ins that were skipped with the arrow: a tap opens the big cards from here.
    @State private var viewing: SnapSession?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let messages = model.messages(with: partner.id)
        ScrollViewReader { proxy in
            ScrollView {
                // Not lazy: chats are short (messages vanish), and a lazy stack sometimes opened blank at the bottom.
                VStack(spacing: 10) {
                    Label("Gesehenes verschwindet, wenn du den Chat schließt. Lang drücken = reagieren oder speichern.", systemImage: "eye.slash")
                        .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.bottom, 6)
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
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .toolbar { toolbar }
        .sheet(isPresented: $showProfile) { PartnerSheet(partner: partner) }
        .fullScreenCover(item: $viewing) { session in SnapViewer(snaps: session.snaps, partner: partner) {} }
        // Left the group, or removed from it: nothing to show here any more.
        .onChange(of: model.partner(partner.id) == nil) { _, gone in if gone { dismiss() } }
        .onAppear { model.markChatSeen(with: partner.id) }
        .onChange(of: messages.count) { model.markChatSeen(with: partner.id) }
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
            Text("\(sender?.firstName ?? "Jemand") hat mit \(emoji) auf \(slot.map { "deinen \($0.checkInTitle)" } ?? "deine Nachricht") reagiert")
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
                              personName: { model.person($0, in: model.group(partner.id)).firstName }) { openSnaps(from: message.id) }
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

    /// The tapped one first, then what came after it.
    private func openSnaps(from id: UUID) {
        let snaps = Array(model.newSnaps(with: partner.id).drop { $0.id != id })
        if !snaps.isEmpty { viewing = SnapSession(partner: partner, snaps: snaps) }
    }

    private var isGroup: Bool {
        if case .group = partner { return true }
        return false
    }

    private func focus(_ id: UUID?) {
        guard focused != id else { return }
        withAnimation(Theme.Motion.standard) { focused = id }
    }

    /// The person as a wide key (→ profile), next to it your flame with today's battery.
    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        let current = model.partner(partner.id) ?? partner
        KeyToolbarItem(placement: .topBarLeading) { ChatTitleKey(partner: current) { showProfile = true } }
        if case .friend(let friend) = current {
            KeyToolbarItem(placement: .topBarTrailing) { FlameKey(flame: model.flame(for: friend)) { showProfile = true } }
        }
    }

    private func composer(proxy: ScrollViewProxy, lastID: UUID?) -> some View {
        HStack(spacing: 10) {
            Button { model.checkInFor = partner.id; model.tab = .capture } label: {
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
                if message.isUnopened, message.isSnap { unopened } else { content }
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

    /// A new check-in waits closed – tap to open (Snapchat-like). Then it is gone when the chat closes.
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
        .buttonStyle(.chunky(.primary))
        .accessibilityHint("Zeigt den Check-in groß. Nach dem Schließen des Chats ist er weg, außer du speicherst ihn.")
    }

    private var title: String {
        switch message.kind {
        case .text: "Neue Nachricht"
        case .checkIn(let snapshot): "\(snapshot.slot.checkInTitle)"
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
