import SwiftUI
import InstanTrackKit

/// Right tab: chats with friends and the flames you build together.
struct SocialView: View {
    @Environment(AppModel.self) private var model
    @State private var path: [UUID] = []
    @State private var showRules = false
    @State private var showSignIn = false
    /// The new check-ins of one chat as big cards, before the chat itself.
    @State private var viewing: SnapSession?
    @State private var profile: ChatPartner?
    @State private var didPreview = false
    @State private var showNewGroup = UIPreview.name == "group-new"

    var body: some View {
        let chats = model.chats
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if model.account == nil { AccountCard(wasSignedIn: model.data.formerAccountID != nil) { showSignIn = true } }
                    if chats.isEmpty {
                        emptyState
                    } else {
                        Card(padding: 8) {
                            ForEach(Array(chats.enumerated()), id: \.element.id) { index, partner in
                                ChatRow(partner: partner, openProfile: { profile = partner }, openNews: { openNews(partner) },
                                        openChat: { path = [partner.id] })
                                if index < chats.count - 1 { Rectangle().fill(Theme.border).frame(height: 1.5).padding(.horizontal, 8) }
                            }
                        }
                        if !model.friends.isEmpty {
                            Button { showNewGroup = true } label: { Label("Neue Gruppe", systemImage: "person.2.fill").frame(maxWidth: .infinity) }
                                .buttonStyle(.secondary)
                        }
                        if model.friends.contains(where: \.isDemo) {
                            Text(model.account == nil ? "Demo-Chats – echte Freunde kommen mit dem Instan-Konto."
                                                      : "Demo-Chats – sie verschwinden, sobald du deinen ersten Freund hinzufügst.")
                                .font(.caption).foregroundStyle(.secondary)
                            Button("Demo-Freunde entfernen") { model.removeDemoFriends() }.font(.caption.weight(.bold))
                        }
                    }
                    FlameRulesCard(expanded: $showRules)
                }
                .padding(20)
            }
            .background(Theme.background)
            .refreshable { await model.syncSocial() }
            .task { await model.syncSocial() }
            .navigationTitle("Freunde")
            .toolbar {
                KeyToolbarItem(placement: .topBarTrailing) {
                    Button(action: addFriend) {
                        Image(systemName: "person.badge.plus").font(.system(size: 16, weight: .heavy)).foregroundStyle(Theme.teal)
                    }
                    .buttonStyle(.toolbarKey)
                    .accessibilityLabel("Freund hinzufügen")
                }
                ProfileToolbarItem(needsAttention: !model.openPoints.isEmpty)
            }
            .navigationDestination(for: UUID.self) { id in
                if let partner = model.partner(id) { ChatView(partner: partner) }
            }
            .onAppear {
                // Once: coming back from the chat must not open it again in the middle of the animation.
                guard path.isEmpty, !didPreview else { return }
                didPreview = true
                switch UIPreview.name {
                case "chat", "friend": path = model.friends.prefix(1).map(\.id)
                case "group", "group-info", "chat-react": path = model.groups.prefix(1).map(\.id)
                case let name? where name.hasPrefix("snap"): model.partner(model.groups.first?.id ?? UUID()).map(openNews)
                default: break
                }
            }
            .fullScreenCover(item: $viewing) { session in
                SnapViewer(snaps: session.snaps, partner: session.partner) {
                    // The chat is already there when the last card goes away.
                    var quietly = Transaction()
                    quietly.disablesAnimations = true
                    withTransaction(quietly) { path = [session.partner.id] }
                }
            }
            .sheet(item: $profile) { PartnerSheet(partner: $0) }
            .sheet(isPresented: $showNewGroup) { NewGroupSheet { path = [$0] } }
            .sheet(isPresented: $showSignIn) { SignInSheet() }
            .alert("Datenschutz aktualisiert", isPresented: Binding(get: { model.needsPrivacyConsent && UIPreview.name == nil },
                                                                     set: { _ in })) {
                Button("Zustimmen") { model.acceptPrivacyPolicy() }
                Button("Abmelden", role: .cancel) { Task { await model.signOut() } }
            } message: {
                Text("Für Freunde und Chat gilt jetzt die Datenschutzerklärung \(PrivacyPolicy.version) vom \(PrivacyPolicy.date). Du findest sie im Profil unter Rechtliches. Meldest du dich ab, verschwinden deine Chats von diesem iPhone.")
            }
            .sheet(isPresented: Binding(get: { model.pendingFriendCode != nil && model.account != nil },
                                        set: { if !$0 { model.pendingFriendCode = nil } })) {
                AddFriendSheet(initialCode: model.pendingFriendCode ?? "")
            }
            // An invite link opened before signing in: ask for the account first, the code waits.
            .onChange(of: model.pendingFriendCode) { _, code in
                if code != nil, model.account == nil { showSignIn = true }
            }
        }
    }

    /// The middle of a row: first the new check-ins, then the chat. Without any it is simply the chat.
    private func openNews(_ partner: ChatPartner) {
        let snaps = model.newSnaps(with: partner.id)
        if snaps.isEmpty { path = [partner.id] } else { viewing = SnapSession(partner: partner, snaps: snaps) }
    }

    private func addFriend() {
        if model.account == nil { showSignIn = true } else { model.pendingFriendCode = "" }
    }

    private var emptyState: some View {
        Card {
            EmptyHint(symbol: "flame.fill", title: "Zusammen macht's mehr Spaß",
                      message: "Schickt euch Frühstück, Mittag und Abend. Wenn ihr beide alle drei habt, wächst die Flamme.")
            Button(action: addFriend) {
                Label("Freund hinzufügen", systemImage: "person.badge.plus").frame(maxWidth: .infinity)
            }
            .buttonStyle(.primary)
            Button("Demo-Chats ansehen") { model.addDemoFriends() }.buttonStyle(.secondary).frame(maxWidth: .infinity)
        }
    }
}

struct SnapSession: Identifiable {
    let id = UUID()
    let partner: ChatPartner
    let snaps: [ChatMessage]
}

/// The profile of a friend, or the page of a group.
struct PartnerSheet: View {
    @Environment(AppModel.self) private var model
    let partner: ChatPartner

    var body: some View {
        switch model.partner(partner.id) {
        case .friend(let friend): FriendProfileSheet(friend: friend)
        case .group(let group): GroupInfoSheet(group: group)
        case nil: EmptyView()
        }
    }
}

/// One chat with three areas, divided by thin lines: picture → profile, middle → the new check-ins (then the chat), arrow →
/// straight to the chat. In the middle two calm lines and a thin bar for how far today is.
private struct ChatRow: View {
    @Environment(AppModel.self) private var model
    let partner: ChatPartner
    let openProfile: () -> Void
    let openNews: () -> Void
    let openChat: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            Button(action: openProfile) {
                picture.padding(.horizontal, 10).frame(maxHeight: .infinity).contentShape(Rectangle())
            }
            .accessibilityLabel(isGroup ? "Gruppe \(partner.name)" : "Profil von \(partner.name)")
            line
            Button(action: openNews) { middle }
                .accessibilityHint(news.snaps > 0 ? "Zeigt die neuen Check-ins" : "Öffnet den Chat")
            line
            Button(action: openChat) {
                Image(systemName: "chevron.right").font(.subheadline.weight(.heavy)).foregroundStyle(.secondary)
                    .frame(width: 48).frame(maxHeight: .infinity).contentShape(Rectangle())
            }
            .accessibilityLabel("Chat mit \(partner.name)")
        }
        .buttonStyle(.plain)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var news: ChatNews { model.news(with: partner.id) }
    private var isGroup: Bool { if case .group = partner { true } else { false } }
    private var line: some View { Rectangle().fill(Theme.border).frame(width: 1.5).padding(.vertical, 14) }

    @ViewBuilder
    private var picture: some View {
        switch partner {
        case .friend(let friend): Avatar(friend: friend, size: 52)
        case .group(let group): GroupAvatar(group: group, size: 52)
        }
    }

    private var middle: some View {
        let today = progress
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(partner.name).font(.headline).lineLimit(1)
                if let flame = today.flame, flame.count > 0 {
                    FlameBadge(count: flame.count, lit: flame.todayComplete, compact: true).layoutPriority(1)
                }
            }
            ChatPreviewLine(partnerID: partner.id, news: news)
            GeometryReader { proxy in
                Capsule().fill(Theme.track)
                Capsule().fill(Theme.flame).frame(width: proxy.size.width * today.value)
            }
            .frame(width: 120, height: 5)
            .padding(.top, 3)
            .accessibilityElement()
            .accessibilityLabel(today.text)
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var progress: (value: Double, text: String, flame: FlameState?) {
        switch partner {
        case .friend(let friend):
            let flame = model.flame(for: friend)
            return (flame.progressToday, "Heute \(flame.stepsToday) von \(FlameState.stepsPerDay) Mahlzeiten für eure Flamme", flame)
        case .group(let group):
            let people: [UUID?] = [nil] + group.members.map(\.id)
            let sent = people.reduce(0) { $0 + model.groupDay(group.id, person: $1).sentSlots.count }
            let all = people.count * DaySlot.allCases.count
            return (Double(sent) / Double(all), "Heute \(sent) von \(all) Check-ins in der Gruppe", nil)
        }
    }
}

/// How many new ones: a pink box for check-ins, a light blue one for messages.
struct NewsBox: View {
    let count: Int
    let color: Color

    var body: some View {
        Text(ChatNews.label(count)).font(.footnote.weight(.black)).monospacedDigit().foregroundStyle(.white)
            .padding(.horizontal, 5).frame(minWidth: 22, minHeight: 22)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(color))
    }
}

/// Second line of a chat in the list: what is new, or the last message with its reactions.
struct ChatPreviewLine: View {
    @Environment(AppModel.self) private var model
    let partnerID: UUID
    let news: ChatNews

    var body: some View {
        if news.total > 0 {
            HStack(spacing: 5) {
                if news.snaps > 0 { NewsBox(count: news.snaps, color: Theme.accent) }
                if news.texts > 0 { NewsBox(count: news.texts, color: Theme.message) }
                Text(news.total == 1 ? "Neuigkeit" : "Neuigkeiten").font(.subheadline.weight(.heavy)).lineLimit(1).padding(.leading, 2)
            }
            .foregroundStyle(news.snaps > 0 ? Theme.accent : Theme.message)
            .accessibilityElement()
            .accessibilityLabel(spoken)
        } else {
            Text(text).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
        }
    }

    private var spoken: String {
        [news.snaps > 0 ? "\(news.snaps) \(news.snaps == 1 ? "neuer Check-in" : "neue Check-ins")" : nil,
         news.texts > 0 ? "\(news.texts) \(news.texts == 1 ? "neue Nachricht" : "neue Nachrichten")" : nil]
            .compactMap { $0 }.joined(separator: ", ")
    }

    private var text: String {
        guard let message = model.messages(with: partnerID).last else { return "Schick deinen nächsten Check-in 📸" }
        let prefix = message.fromMe ? "Du: " : message.senderID == nil ? "" : "\(model.sender(of: message)?.firstName ?? ""): "
        let reactions = message.reactions.isEmpty ? "" : "  " + message.reactions.map(\.emoji).joined()
        switch message.kind {
        case .text(let text): return prefix + text + reactions
        case .checkIn(let snapshot): return prefix + "\(snapshot.slot.checkInTitle) \(snapshot.emojis)" + reactions
        case .goalReached: return prefix + "Tagesziel geschafft ✅" + reactions
        case .reacted(let emoji, _): return prefix + "\(emoji) auf deine Nachricht"
        }
    }
}

/// Signed out: friends and chat need the Instan account (the same as in InstanTrain).
struct AccountCard: View {
    var wasSignedIn = false
    var action: () -> Void

    var body: some View {
        Card {
            HStack(spacing: 12) {
                IconTile(symbol: "person.crop.circle.badge.checkmark", tint: Theme.teal, size: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text(wasSignedIn ? "Du bist abgemeldet" : "Echte Freunde, echte Flammen").font(.headline)
                    Text(wasSignedIn ? "Melde dich wieder an, dann sind deine Freunde und Flammen zurück." : "Mit deinem Instan-Konto – dasselbe wie in InstanTrain.").font(.subheadline).foregroundStyle(.secondary)
                }
            }
            Button(action: action) { Text("Anmelden oder Konto erstellen").frame(maxWidth: .infinity) }
                .buttonStyle(.primary)
        }
    }
}

/// How flames work – short, expandable.
struct FlameRulesCard: View {
    @Binding var expanded: Bool

    var body: some View {
        Button { withAnimation(Theme.Motion.focus) { expanded.toggle() } } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    IconTile(symbol: "flame.fill", tint: Theme.flame, size: 40)
                    Text("So wachsen eure Flammen").font(.headline)
                    Spacer()
                    Image(systemName: expanded ? "chevron.up" : "chevron.down").font(.caption.weight(.heavy)).foregroundStyle(.secondary)
                }
                if expanded {
                    rule("sunrise.fill", "Schickt euch jeden Tag Frühstück, Mittag und Abend. Eine gemeinsame Gruppe zählt auch.")
                    rule("fork.knife", "Wie viel ihr esst, ist egal. Auch Nachtragen ändert nichts.")
                    rule("flame.fill", "Dann wächst die Flamme um 1. Heute zählt erst, wenn ihr beide fertig seid.")
                    rule("snowflake", "Jede:r hat 1 Freeze pro Woche – er rettet automatisch einen verpassten Tag.")
                }
            }
            .padding(14)
            .cardSurface()
        }
        .buttonStyle(.plain)
    }

    private func rule(_ symbol: String, _ text: String) -> some View {
        Label { Text(text).font(.subheadline) } icon: { Image(systemName: symbol).foregroundStyle(Theme.flame) }
    }
}
